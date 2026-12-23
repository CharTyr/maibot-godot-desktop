extends SceneTree
## Exercise the live doorway, floor collision and exit navigation for every stock entrance.
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(passed: bool, label: String) -> void:
	checks += 1
	if not passed:
		failures += 1
		print("FAIL ", label)


func _has_floor(world: World3D, p: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN, 4)
	return not world.direct_space_state.intersect_ray(ray).is_empty()


func click_door(game, point: Vector3, path: String) -> void:
	var pixel: Vector2 = game.pixel_cam.unproject_position(point)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = pixel * game.get_viewport_rect().size / Vector2(game.VP_W, game.VP_H)
	check(game._raycast_portal(click.position) == path, path + " portal hit")
	game._unhandled_input(click)
	check(game.scene_loader.current_scene_path == path, path + " entered by click")
	await physics_frame
	await physics_frame


func check_rooms(game, origin: Vector3) -> void:
	var loader: ValleySceneLoader = game.scene_loader
	var world: World3D = game.sub_viewport.find_world_3d()
	var parent := loader.current_scene_path
	var parent_id: String = loader.raw_scene_header.scene_id
	var floor_number: int = loader.raw_scene_header.get("floor_number", 1)
	var doors := RoomShellBuilder.doors(loader.room_spec)
	check(not doors.is_empty(), parent + " adjoining room")
	for door in doors:
		game.ensure_nav_graph_baked_now()
		var info: Dictionary = game.nav_graph.find_portal_leading_to_target(loader, origin, door.target, "")
		check(info.get("portal_uid") == "room_door_" + door.side, door.target + " registered doorway")
		if info.has("approach_pos"):
			var route: Dictionary = game.nav_graph.find_path_world(world, origin, info.approach_pos)
			check(route.ok and not route.partial, door.target + " reachable door")
		var first: Dictionary = game.prepare_destination(door.target)
		check(not first.is_empty() and first == game.prepare_destination(door.target), door.target + " deterministic")
		var p := RoomShellBuilder.room_door_center(loader.room_spec, door.side)
		await click_door(game, p + Vector3(0, 1.65, 0.4), door.target)
		if loader.current_scene_path != door.target:
			continue
		check(loader.raw_scene_header.scene_id != parent_id and loader.raw_scene_header.room_name == door.name, door.target + " distinct scene")
		check(loader.raw_scene_header.floor_number == floor_number and loader.room_spec.exit_portal_to == parent, door.target + " returns to same floor")
		check(loader.spawned_records.size() == first.blocks.size() and first.blocks.size() >= 5, door.target + " furnishings loaded")
		check(not loader.room_spec.has("stairs"), door.target + " no inherited stairs")
		game.ensure_nav_graph_baked_now()
		var back: String = {"left": "right", "right": "left", "back": "front"}[door.side]
		var via_mat := back == "front"
		var uid := "exit_mat_portal" if via_mat else "room_door_" + back
		var portals: Array = game.nav_graph.collect_active_scene_portals(loader, Vector3.ZERO)
		check(portals.size() == 1 and portals[0].portal_uid == uid and portals[0].portal_to == parent, door.target + " single opposite exit")
		var mat := Vector3(0, 0.2, RoomShellBuilder.front_z(loader.room_spec) - 0.55)
		var pixel: Vector2 = game.pixel_cam.unproject_position(mat)
		var screen: Vector2 = pixel * game.get_viewport_rect().size / Vector2(game.VP_W, game.VP_H)
		check(game._raycast_portal(screen) == (parent if via_mat else ""), door.target + " bottom hit area")
		var floor_mat: ShaderMaterial = loader.room_shell_node.get_node("IndoorArtisanFloor").material_override
		check(floor_mat.get_shader_parameter("has_front_exit") == via_mat, door.target + " floor trim and light")
		var exit := mat
		if not via_mat:
			exit = RoomShellBuilder.room_door_center(loader.room_spec, back) + Vector3(0, 1.65, 0.4)
			check(loader.room_shell_node.has_node("FrontWall"), door.target + " closed front")
		if not portals.is_empty():
			check_seats(game, portals[0].approach_pos)
		await click_door(game, exit, parent)
		check(loader.raw_scene_header.scene_id == parent_id, parent + " restored hall")
		if not via_mat:
			# A pre-directional save has only exit_portal_to. Keep its edited layout.
			var old: Dictionary = game.world_session.scenes[door.target]
			old.room_spec.erase("room_doors")
			old.room_spec.erase("exit_side")
			var restored: Dictionary = game.prepare_destination(door.target)
			var restored_doors := RoomShellBuilder.doors(restored.room_spec)
			check(restored_doors.size() == 1 and restored_doors[0].side == back and restored.blocks == old.blocks, door.target + " old save retains furniture and gets reverse door")
			game.world_session.scenes[door.target] = restored


func check_seats(game, origin: Vector3) -> void:
	var loader: ValleySceneLoader = game.scene_loader
	var world: World3D = game.sub_viewport.find_world_3d()
	var seats := loader.get_world_sockets("seat")
	check(not seats.is_empty(), loader.current_scene_path + " furnished seating")
	for seat in seats:
		var rec: Dictionary = seat.node.get_meta("record_ref")
		var ap: Dictionary = game.nav_graph.compute_asset_approach_point(loader, rec, origin)
		var label: String = loader.current_scene_path + " reachable " + rec.data.inst_uid
		if not ap.ok:
			check(false, label)
			continue
		var route: Dictionary = game.nav_graph.find_path_world(world, origin, ap.approach_pos)
		check(route.ok and not route.partial, label)


func check_stairs(game, target: String) -> void:
	var loader: ValleySceneLoader = game.scene_loader
	var room := loader.room_spec
	var rect := RoomShellBuilder.stair_rect(room)
	check(rect.has_area() and room.get("stairs", {}).get("target") == target, target + " staircase destination")
	var center := rect.get_center()
	check(not loader.contains_floor_point(Vector3(center.x, 0, center.y)), target + " stairs reserved")
	game.ensure_nav_graph_baked_now()
	var stair: Dictionary = game.nav_graph.find_portal_leading_to_target(loader, Vector3.ZERO, target, "")
	check(stair.get("portal_uid") == "floor_stairs", target + " stair route")
	if not stair.is_empty():
		var world: World3D = game.sub_viewport.find_world_3d()
		var route: Dictionary = game.nav_graph.find_path_world(world, Vector3.ZERO, stair.approach_pos)
		check(route.ok and not route.partial, target + " reachable landing")
	var height := 0.4 if room.stairs.down else 1.0
	var pixel: Vector2 = game.pixel_cam.unproject_position(Vector3(center.x, height, center.y))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = pixel * game.get_viewport_rect().size / Vector2(game.VP_W, game.VP_H)
	check(game._portal_hit(click.position).get("uid") == "floor_stairs", target + " clickable steps")
	game._unhandled_input(click)
	check(loader.current_scene_path == target, target + " switched by click")
	await physics_frame
	await physics_frame


func check_floors(game) -> void:
	var loader: ValleySceneLoader = game.scene_loader
	var topology: ValleyWorldTopology = game.world_topology
	check(topology.upper_floors.size() == 3, "three two-storey exteriors")
	var ids := {}
	for upper in topology.upper_floors:
		var lower: String = topology.upper_floors[upper]
		var first: Dictionary = game.prepare_destination(upper)
		check(not first.is_empty() and first == game.prepare_destination(upper), upper + " deterministic direct visit")
		if first.is_empty():
			continue
		check(not ids.has(first.scene_id), upper + " unique floor")
		ids[first.scene_id] = true
		check(game.load_scene_by_path(lower), lower + " ground floor")
		await physics_frame
		await physics_frame
		await check_stairs(game, upper)
		check(loader.raw_scene_header.get("interior_key") == topology.home_keys[lower] and loader.raw_scene_header.get("floor_number") == 2, upper + " same house")
		check(RoomShellBuilder.front_wing(loader.room_spec).has_area(), upper + " stair landing")
		check(loader.spawned_records.size() == first.blocks.size(), upper + " loaded assets")
		game.ensure_nav_graph_baked_now()
		check_seats(game, RoomShellBuilder.stair_foot(loader.room_spec))
		await check_rooms(game, RoomShellBuilder.stair_foot(loader.room_spec))
		await check_stairs(game, lower)
		check(loader.raw_scene_header.get("floor_number") == 1, lower + " back downstairs")


func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	game.set("force_legacy_world", true)
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	var loader: ValleySceneLoader = game.scene_loader
	var plans := {}
	var targets := {}
	var signatures := {}
	var rotated := {"width_m": 16.0, "depth_m": 10.0}
	var host := {"width_m": 4.0, "depth_m": 3.0, "pos": [4.0, 0, 1.0], "rot_y": 90.0}
	ValleyWorldTopology.fit_entrance(rotated, host, {"pos": [5.5, 0, 0.5]})
	check(is_equal_approx(rotated.door_x, 2.0), "rotated door in building coordinates")
	for mode in ["left_l", "right_l", "rear_t"]:
		host.wing_mode = mode
		ValleyWorldTopology.fit_entrance(rotated, host, {})
		var side := signf(RoomShellBuilder.front_wing(rotated).get_center().x)
		check(side == {"left_l": -1, "right_l": 1, "rear_t": 0}[mode], mode + " aligned")

	for route in [
		[0, "door_oak_entry_15", 1], [0, "bldg_main_gable", 2], [0, "greenhouse_bas_20", 3],
		[4, "door_oak_entry_14", 1], [4, "bldg_stone_annex", 2], [4, "door_oak_entry_23", 3],
		[5, "door_oak_entry_16", 3], [6, "door_oak_entry_01", 1],
		[7, "door_patisserie_entry_01", 8], [9, "door_guild_01", 8],
	]:
		var uid: String = route[1]
		game.load_standalone_scene(route[0])
		var source := loader.current_scene_path
		var record := loader.find_record_by_uid(uid)
		var target := ""
		if record.is_empty():
			for b in loader.outdoor_buildings:
				if b.id == uid:
					target = b.portal_to
		else:
			target = record.data.portal_to
		check(not targets.values().has(target), uid + " owns a unique scene")
		targets[uid] = target
		var first: Dictionary = game.prepare_destination(target)
		var second: Dictionary = game.prepare_destination(target)
		check(first == second and first.has("interior_seed"), uid + " deterministic first visit")
		var ids := {}
		var kinds := []
		for block in first.blocks:
			check(not ids.has(block.inst_uid), uid + " unique " + block.inst_uid)
			ids[block.inst_uid] = true
			kinds.append(block.id)
		for link in first.get("asset_links", []):
			check(ids.has(link.source_uid) and ids.has(link.target_uid), uid + " linked endpoints")
		kinds.sort()
		var signature := JSON.stringify(kinds)
		check(not signatures.has(signature), uid + " distinct furniture selection")
		signatures[signature] = uid
		check(loader.capability_bus.can_use_portal(loader, uid, target), uid + " unlocked")
		check(game.load_scene_by_path(target, false, uid), uid + " enter")
		await physics_frame
		await physics_frame
		check(loader.spawned_records.size() == first.blocks.size(), uid + " all assets materialized")
		for block in first.blocks:
			if block.has("surface_binding"):
				var bound := loader.find_record_by_uid(block.inst_uid)
				check(bound.data.has("surface_binding"), uid + " supported " + block.inst_uid)
		var room := loader.room_spec
		var wing := RoomShellBuilder.front_wing(room)
		check(wing.has_area(), uid + " has wing")
		check(room.exit_portal_to == source, uid + " returns to source")
		var door := Vector3(room.door_x, 0.0, RoomShellBuilder.front_z(room) - 0.25)
		var outside := Vector3(float(room.width_m) * (0.47 if wing.position.x < -wing.end.x else -0.47), 0.0, wing.get_center().y)
		var world: World3D = game.sub_viewport.find_world_3d()
		check(loader.contains_floor_point(door) and _has_floor(world, door), uid + " floor at door")
		check(not loader.contains_floor_point(outside) and not _has_floor(world, outside), uid + " empty corner")
		var pixel: Vector2 = game.pixel_cam.unproject_position(door + Vector3.UP * 0.2)
		var screen: Vector2 = pixel * game.get_viewport_rect().size / Vector2(game.VP_W, game.VP_H)
		check(game._raycast_portal(screen) == source, uid + " clickable exit")
		game.ensure_nav_graph_baked_now()
		var exits: Array = game.nav_graph.collect_active_scene_portals(loader, Vector3.ZERO)
		check(exits.size() == RoomShellBuilder.doors(room).size() + (2 if room.has("stairs") else 1) and exits[0].portal_to == source and exits[0].approach_pos.z > wing.position.y, uid + " exit inside wing")
		if not exits.is_empty():
			var path: Dictionary = game.nav_graph.find_path_world(world, Vector3.ZERO, exits[0].approach_pos)
			check(path.ok and not path.partial, uid + " connected to main floor")
		check_seats(game, door)
		await check_rooms(game, door)
		game.ensure_nav_graph_baked_now()
		var nooks := {
			1: Vector3(5.0, 0, -2.9), 2: Vector3(3.45, 0, -2.8),
			3: Vector3(-6.4, 0, -3.4), 8: Vector3(-5.8, 0, -3.3),
		}
		var nook: Vector3 = nooks[route[2]]
		if target.begins_with("interior://"):
			var lamp := loader.find_record_by_uid("floor_lamp_01")
			var point: Dictionary = game.nav_graph.compute_asset_approach_point(loader, lamp, Vector3.ZERO)
			check(point.get("ok", false), uid + " lamp approach")
			if point.get("ok", false):
				nook = point.approach_pos
		var route_to_nook: Dictionary = game.nav_graph.find_path_world(world, Vector3.ZERO, nook)
		check(route_to_nook.ok and not route_to_nook.partial and route_to_nook.waypoints.back().distance_to(nook) < 0.5, uid + " accessible behind partition")
		var rejected: Dictionary = game.rpc_daemon._execute_method({}, "asset.spawn", {
			"id": "in_floor_lamp", "pos": [outside.x, 0.0, outside.z],
		})
		check(rejected.get("reason") == "outside_room", uid + " rejects furniture in missing corner")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = screen
		game._unhandled_input(click)
		check(loader.current_scene_path == source, uid + " click takes player back outdoors")
		plans[uid] = wing
		print(uid, " ", wing, " door ", room.door_x)
	check(plans.door_oak_entry_14 != plans.door_oak_entry_01, "bakery and cottage have distinct plans")
	check(plans.bldg_stone_annex != plans.bldg_main_gable, "annex and main house have distinct plans")
	check(plans.greenhouse_bas_20 != plans.door_oak_entry_16, "greenhouse and tea house have distinct plans")
	game.load_standalone_scene(4)
	var parlor: String = game.world_topology.get_path_at(1)
	var shop: String = targets.door_oak_entry_14
	check(loader.capability_bus.can_use_portal(loader, "bldg_bakery_2f", shop), "shop proxy shares door target")
	game.load_scene_by_path(shop, false, "bldg_bakery_2f")
	check(RoomShellBuilder.front_wing(loader.room_spec) == plans.door_oak_entry_14, "building proxy matches its door")
	var wb: SummerhouseWorkbench = game.workbench
	var bakery: Rect2 = plans.door_oak_entry_14
	var shell := loader.room_shell_node
	var painted := wb.paint_indoor_floor_zone(4.0, 6.0, 6.0, 7.5, "sage_teal")
	check(painted.ok and painted.floor_zones.any(func(z): return z.max_z > 7.0), "paint extends onto gallery")
	var atlas: Image = loader.catalog._floor_zone_img
	var sample_x := int(atlas.get_width() * (0.5 + 5.0 / float(loader.room_spec.width_m)))
	var sample_z := int(atlas.get_height() * (6.5 + bakery.position.y) / (bakery.end.y + bakery.position.y))
	check(roundi(atlas.get_pixel(sample_x, sample_z).r * 255) == RoomShellBuilder.get_theme_index_1based("sage_teal"), "paint visible immediately")
	check(loader.room_shell_node == shell, "paint keeps existing shell")
	game.load_standalone_scene(6)
	game.load_scene_by_path(targets.door_oak_entry_01, false, "door_oak_entry_01")
	check(RoomShellBuilder.front_wing(loader.room_spec) == plans.door_oak_entry_01, "bakery edits do not move cottage floor")
	check(wb.get_history_counts().undo_count == 0, "separate editor histories")
	game.load_scene_by_path(shop)
	check(RoomShellBuilder.front_wing(loader.room_spec) == bakery, "painted gallery retained")
	wb.perform_undo()
	check(loader.room_spec.exit_portal_to == game.world_topology.get_path_at(4), "undo keeps shop exit")
	wb._resize_active_arch(-1.0, 0.0)
	check(RoomShellBuilder.front_wing(loader.room_spec).has_area(), "resize keeps gallery")
	wb.perform_undo()
	check(RoomShellBuilder.front_wing(loader.room_spec) == bakery, "undo restores gallery dimensions")
	game.load_standalone_scene(0)
	var legacy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(parlor))
	legacy.room_spec.erase("front_wing")
	legacy.room_spec.erase("partition")
	legacy.room_spec.erase("floor_zones")
	legacy.room_spec.door_x = 0.0
	legacy.blocks[0].pos[0] += 0.1
	game.world_session.scenes[parlor] = legacy
	game.load_standalone_scene(1)
	check(RoomShellBuilder.front_wing(loader.room_spec).has_area(), "legacy room receives template wing")
	check(is_equal_approx(loader.spawned_records[0].data.pos[0], legacy.blocks[0].pos[0]), "legacy furnishing retained")
	await check_floors(game)
	game.world_session.capture(loader, game.solar_hour)
	var store = preload("res://scripts/valley_world_store.gd").new()
	var total := 0
	for path in game.world_session.scenes:
		var scene: Dictionary = game.world_session.scenes[path]
		if scene.get("type") == "indoor":
			total += 1
			check(store._is_pure_json(scene, 0), path + " serializable")
	check(total == 31, "all 31 indoor spaces visited")
	print("INTERIOR_PLAN_CHECK %d checks, %d failures" % [checks, failures])
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
