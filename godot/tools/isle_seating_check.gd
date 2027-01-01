extends "res://tools/isle_household_check.gd"
## Exercise asset selection, picking, arrival, idle motor ticks and release together.
const Seating = preload("res://scripts/isle/world/isle_seating.gd")
const HEIGHTS := {
	"furn_cafe_barstool": 0.72,
	"furn_plush_sofa": 0.922, "furn_armchair_coral": 0.922, "furn_pumpkin_throne": 0.922,
	"furn_piano_bench_velvet": 0.72, "camp_cot": 0.71, "furn_window_daybed_bench": 0.71,
	"furn_garden_bench": 0.777,
	"furn_south_wood_gazebo": 0.55, "furn_plaza_stone_fountain": 0.55,
	"furn_wooden_chair": 0.838, "furn_harvest_chair": 0.838, "furn_camp_stool": 0.88,
	"furn_stone_stool": 0.62, "furn_crescent_chair": 0.60, "furn_driftwood_bench": 0.48,
	"farm_bench": 0.708,
	"furn_bed_wide": 0.994, "furn_mermaid_bed": 0.994, "furn_hay_bed": 0.46,
}


# Compare socket data to the rendered mesh, independently of the height table.
func _check_seat_surface(catalog: ValleyCatalog, bid: String) -> void:
	var model := Seating.Forge.instantiate_catalog_block(catalog, bid)
	if model == null:
		check(false, "load seat " + bid)
		return
	var meshes := []
	ValleyCatalog._collect_mesh_instances_recursive(model, Transform3D.IDENTITY, meshes)
	for socket in catalog.get_block(bid).sockets:
		var xyz: Array = socket.offset
		var ray := Vector3(xyz[0], catalog.get_block_size_vec(bid).y + 1.0, xyz[2])
		var top := -INF
		for part in meshes:
			var faces: PackedVector3Array = part.transform * part.mesh.get_faces()
			for i in range(0, faces.size(), 3):
				var hit = Geometry3D.ray_intersects_triangle(ray, Vector3.DOWN, faces[i], faces[i + 1], faces[i + 2])
				if hit != null:
					top = maxf(top, hit.y)
		check(absf(top - xyz[1]) < 0.001, "seat on mesh " + bid, [xyz, top])
	model.free()


func _run() -> void:
	k = Kernel.new()
	root.add_child(k)
	var args := PackedStringArray(["--volatile-world", "--isle-seed=20260404", "--isle-sim-utc=1781488800", "--no-resident-gateway"])
	check(k.boot(null, args, OS.get_user_data_dir()).ok and k.session.volatile_mode, "isolated home")
	k.set_process(false)
	k.player_controller.set_process(false)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	_pitch_near_spawn()
	check(k.home.request_house_upgrade(k.onboarding, true, k.tile_map).ok, "house")
	var catalog := ValleyCatalog.new()
	catalog.load_all()
	k.interior_stage.catalog = catalog
	k.world_props.catalog = catalog
	for bid in ["in_sofa_plush", "in_armchair_coral", "in_chair_wood"]:
		_check_seat_surface(catalog, bid)
	for degree in range(0, 360, 45):
		var center := Vector3(1, 0, -3)
		var axis := Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(degree))
		var entry := {"id":"camp_cot", "uid":"test", "world_pos":center, "rot":degree}
		for side in [-1, 1]:
			var bed := k._bed_seat(entry, center + side * axis)
			var feet := Vector3.BACK.rotated(Vector3.UP, deg_to_rad(bed.facing_deg))
			check((bed.anchor_pos - center).is_equal_approx(Vector3.UP * bed.anchor_pos.y) and feet.is_equal_approx(-side * axis), "cot centered, head toward pillow %d at %d" % [side, degree])
		entry.id = "furn_bed_wide"
		var wide := k._bed_seat(entry, center)
		check(is_equal_approx(wide.facing_deg, degree) and (wide.anchor_pos - center).is_equal_approx(Vector3.UP * wide.anchor_pos.y), "wide bed follows headboard at %d" % degree)
	for iid in k.db.items:
		if not (k.db.item_has_tag(iid, "seat") or k.db.item_has_tag(iid, "bed")):
			continue
		var valid := HEIGHTS.has(iid)
		var origin := Vector3(3, 2, -4)
		for rot in range(0, 360, 45):
			var yaw := deg_to_rad(rot)
			var hint := origin + Vector3.RIGHT.rotated(Vector3.UP, yaw)
			var seat := Seating.resolve(k.db, catalog, iid, "probe", origin, rot, hint)
			var local := (Vector3(seat.anchor_pos) - origin).rotated(Vector3.UP, -yaw)
			valid = valid and is_equal_approx(local.y, HEIGHTS[iid]) and is_equal_approx(seat.facing_deg, rot)
			if iid in ["camp_cot", "furn_window_daybed_bench", "furn_plush_sofa"]:
				valid = valid and local.x > 0.8
			if iid in ["furn_south_wood_gazebo", "furn_plaza_stone_fountain"]:
				var other := Seating.resolve(k.db, catalog, iid, "probe", origin, rot, origin - Vector3.RIGHT.rotated(Vector3.UP, yaw))
				valid = valid and local.x > 0 and local.z > 0 and other.socket_uid != seat.socket_uid
			if iid in ["furn_bed_wide", "furn_mermaid_bed"]:
				valid = valid and local.z > 1.3
			if iid == "furn_hay_bed":
				valid = valid and local.z > 0.25
		check(valid, "surface and facing in eight rotations " + iid)
	k.pockets.add_item("furn_plush_sofa", 1)
	for i in k.pockets.capacity:
		var id: String = k.pockets.get_slot(i).get("id", "")
		if id in ["furn_plush_sofa", "camp_cot"]:
			check(k.home.place_furniture_in_room("main", i, 2 if id == "furn_plush_sofa" else 5, 2 if id == "furn_plush_sofa" else 4, k.pockets, k.db).ok, "place " + id)
	var choices := k.hero_life.routine.options(k, k.hero_life.targets(k))
	check(k.enter_player_home().ok, "enter home")
	await physics_frame
	var actor := k.player_actor
	for item in k.interior_stage.get_room_items():
		var entry = k.interior_stage.get_furniture_entry(item.uid)
		var model_scale = k.interior_stage.get_furniture_node(item.uid).scale
		if item.id == "furn_plush_sofa":
			for side in [-1, 1]:
				_click(entry.world_pos + Vector3(side, 0, 0), "sit")
				var expected: Vector3 = entry.world_pos + Vector3(side * 0.962, HEIGHTS.furn_plush_sofa, 0.154) * model_scale
				check(actor.current_anchor_pos.is_equal_approx(expected) and actor.is_seated_or_seating() and not actor.shadow_mi.visible, "clicked cushion %d" % side, actor.current_anchor_pos)
				var floor_pos := k._indoor_stand_pos
				k._stand_up_if_seated(false)
				_step(5)
				check(actor.is_getting_up() and actor.position.y > floor_pos.y, "in flight before landing")
				_step(20)
				check(actor.current_anchor_pos == floor_pos and actor.shadow_mi.visible and actor.occupied_socket_uid.is_empty(), "release to approach floor")
			# A second tap within interaction reach must not skip the landing.
			var command := {"kind": "indoor_furniture", "sub": "sit", "uid": item.uid,
				"stand_pos": actor.current_anchor_pos, "face_pos": entry.world_pos}
			k._dispatch_rimworld_action(command)
			_step(22)
			k._dispatch_rimworld_action(command)
			_step(5)
			check(actor.is_getting_up() and not k._indoor_seated, "nearby action waits for landing")
			_step(13)
			check(actor.get_state_name() == "hopping_to_seat", "queued action plays once")
			k._dispatch_rimworld_action({"kind": "walk", "stand_pos": k._indoor_stand_pos})
			_step(25)
			check(not actor.is_seated_or_seating() and actor.occupied_socket_uid.is_empty() and actor.shadow_mi.visible, "walk cancels mid-hop")
			for option in choices:
				if option.kind == "read":
					k.hero_life._at_furniture(k, option)
			k.hero_life.tick(k, 1.0)
			check(k.hero_life.activity == "read" and actor.is_seated_or_seating(), "reading survives next decision")
			k.hero_life.interrupt(k, true)
			check(not actor.is_seated_or_seating() and actor.active_activity_posture.is_empty(), "player interrupts reading")
		elif item.id == "camp_cot":
			_click(entry.world_pos + Vector3(0.8, 0, 0), "rest")
			check(k.villagers.life.mode == "rest" and actor.is_seated_or_seating() and is_equal_approx(actor.position.y, HEIGHTS.camp_cot * model_scale.y), "rest at daybed height")
			k._stand_up_if_seated()
			k.interior_stage.exit()
			k.hero_life.resume(k)
			check(k._indoor_seated and actor.is_seated_or_seating() and is_equal_approx(actor.position.y, HEIGHTS.camp_cot * model_scale.y), "resume home rest on a bed")
			check(is_equal_approx(actor.seat_facing_deg, -90.0) and actor.current_anchor_pos.is_equal_approx(entry.world_pos + Vector3.UP * HEIGHTS.camp_cot * model_scale.y), "right pillow and mattress center on resume")
			check(k.hero_life.request_rest(k, "awake").ok and not actor.is_seated_or_seating(), "wake and release bed")
	k.exit_interior()
	_check_outdoor()
	print("[SUMMARY] seating passed=%d failed=%d" % [passed, failed])
	k.queue_free()
	await process_frame
	quit(1 if failed else 0)


func _click(point: Vector3, sub: String) -> void:
	var actions := k.resolve_world_actions({"ok": true, "indoor": true, "pos": point, "ray_origin": point + Vector3.UP * 5, "ray_dir": Vector3.DOWN})
	for act in actions:
		if act.get("sub") == sub:
			k._dispatch_rimworld_action(act)
			for frame in 400:
				_step(1)
				if k.player_actor.get_state_name() == "hopping_to_seat":
					break
			_step(6)
			check(k.player_actor.get_state_name() == "hopping_to_seat" and k.player_actor.position.y > 0, "visible approach hop")
			_step(20)
			return
	check(false, "resolve " + sub, actions)


func _step(frames: int) -> void:
	for frame in frames:
		k.player_controller._process(1.0 / 60)
		k.player_actor._process(1.0 / 60)


func _check_outdoor() -> void:
	var map := k.tile_map
	k.teleport_player_to_cell(k._get_initial_spawn_cell())
	var cell := k.get_player_cell()
	for dx in [2, -2, 3, -3, 4, -4]:
		for dz in range(-4, 5):
			var c := cell + Vector2i(dx, dz)
			if not map.can_place_footprint(c.x, c.y, 1, 2):
				continue
			var item := {"id": "seat_test", "kind": "furniture", "item_id": "furn_plush_sofa", "cx": c.x, "cz": c.y, "w": 1, "h": 2, "rot": 90}
			if not map.add_placement(item):
				continue
			var origin := map.cell_center_world(c.x, c.y) + Vector3.BACK * Map.TILE_SIZE_M * 0.5
			origin.y = map.world_surface_y(origin.x, origin.z)
			var floor_pos := k.player_actor.current_anchor_pos
			k._handle_outdoor_furniture_interact({"kind": "outdoor_sit", "pid": item.id, "item_id": item.item_id, "seat_hint": origin + Vector3.FORWARD})
			_step(20)
			check(k.player_actor.position.is_equal_approx(origin + Vector3(0.154, HEIGHTS.furn_plush_sofa, -0.962) * Seating.IsleWorldPropsScript.WORLD_OUTDOOR_FURN_SCALE) and k.autonomy.is_furniture_occupied(item.id), "outdoor rotated sofa and occupancy", k.player_actor.position)
			k._stand_up_if_seated()
			check(k.player_actor.position == floor_pos and not k.autonomy.is_furniture_occupied(item.id), "outdoor release")
			map.remove_placement(item.id)
			return
	check(false, "place outdoor sofa", cell)
