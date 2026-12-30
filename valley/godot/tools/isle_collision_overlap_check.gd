extends SceneTree
## Permanent headless regression gate for character-vs-building/furniture collision
## AND outdoor/indoor furniture-vs-building overlap prevention across MaiValley.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")

var _passed: int = 0
var _failed: int = 0
var _errors: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		_errors.append(msg)
		printerr("[FAIL] %s" % msg)


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := abs_dir.path_join(fn)
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _collect_ground_xz_aabb(root_space: Node3D, node: Node, rel_xf: Transform3D, out_st: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.visible and mi.mesh != null:
			var bb := mi.mesh.get_aabb()
			if bb.size.length_squared() > 0.00001:
				var p0 := bb.position
				var s0 := bb.size
				var lmin := Vector3(INF, INF, INF)
				var lmax := Vector3(-INF, -INF, -INF)
				for ix in [0.0, 1.0]:
					for iy in [0.0, 1.0]:
						for iz in [0.0, 1.0]:
							var pt := rel_xf * Vector3(p0.x + s0.x * ix, p0.y + s0.y * iy, p0.z + s0.z * iz)
							lmin = lmin.min(pt)
							lmax = lmax.max(pt)
				if lmin.y <= 2.35 and lmax.y >= 0.04:
					out_st["min_x"] = minf(float(out_st["min_x"]), lmin.x)
					out_st["max_x"] = maxf(float(out_st["max_x"]), lmax.x)
					out_st["min_z"] = minf(float(out_st["min_z"]), lmin.z)
					out_st["max_z"] = maxf(float(out_st["max_z"]), lmax.z)
					out_st["found"] = true
	for ch in node.get_children():
		if ch is Node3D:
			_collect_ground_xz_aabb(root_space, ch, rel_xf * (ch as Node3D).transform, out_st)
		else:
			_collect_ground_xz_aabb(root_space, ch, rel_xf, out_st)


func _run() -> void:
	var tmp_root := OS.get_user_data_dir().path_join("tmp_collision_overlap_%d_%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(tmp_root)

	var packed := load("res://scenes/main.tscn") as PackedScene
	var game := packed.instantiate()
	game.set("_isle_custom_save_root", tmp_root)
	root.add_child(game)
	await _wait_frames(4)
	var boot_res: Dictionary = game.call(
		"boot_isle_kernel",
		PackedStringArray(["--volatile-world", "--isle-seed=20260501", "--isle-layout=0", "--isle-sim-utc=1781488800", "--no-resident-gateway"]),
		tmp_root
	)
	_check(bool(boot_res.get("ok", false)), "isolated_isle_kernel_booted: %s" % str(boot_res))
	await _wait_frames(8)

	var k: Node = game.get("isle_kernel")
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog
	var tm: IsleTileMapScript = k.get("tile_map") as IsleTileMapScript
	var nav: IsleTileNavScript = k.get("tile_nav") as IsleTileNavScript
	var wp: Node3D = k.get("world_props") as Node3D
	var db: Object = k.get("db")
	var act: ValleyResidentActor = k.get("player_actor") as ValleyResidentActor
	var pc: Node = k.get("player_controller")
	var motor: Object = pc.get("motor")

	_check(tm != null and nav != null and wp != null and cat != null and act != null and motor != null, "kernel_ready")
	if k.onboarding != null and k.onboarding.phase == "checkin":
		k._on_checkin_completed("小满", "clover", "north", 0)
		if k.ui_root != null and k.ui_root.dialogue != null:
			k.ui_root.dialogue.close_dialogue()
		act = k.get("player_actor") as ValleyResidentActor
		if k.villagers != null and k.villagers.cabin_pending:
			k._do_place_partner_cabin(tm.get_plaza_cabin_cell(), false)
		if k.onboarding.tent_pending:
			var base_c: Vector2i = k.get_player_cell()
			for r in range(1, 28):
				var pitched := false
				for dx in range(-r, r + 1):
					var cand := base_c + Vector2i(dx, -r)
					if IsleOnboardingScript.can_pitch_tent_at(tm, cand.x, cand.y):
						k._do_pitch_tent(cand)
						pitched = true
						break
				if pitched:
					break

	# 1. Plaza landmark core blocked in tile_map & nav; forecourt reachable; click-to-walk routes around plaza building
	var po := tm.get_plaza_origin()
	var is_movable_plaza := bool(tm.landmarks.get("plaza_props_movable", false))
	var blocked_core := 0
	var expected_core := 4 if is_movable_plaza else 8
	var dx_range: Array = [2, 3] if is_movable_plaza else [1, 2, 3, 4]
	for dz in range(0, 2):
		for dx in dx_range:
			if not tm.get_walkable_land(po.x + int(dx), po.y + dz) and not nav.is_walkable(po.x + int(dx), po.y + dz):
				blocked_core += 1
	_check(blocked_core == expected_core, "plaza_core_blocked_in_map_and_nav (%d/%d)" % [blocked_core, expected_core])
	_check(tm.get_walkable_land(po.x + 2, po.y + 4) and nav.is_walkable(po.x + 2, po.y + 4), "plaza_forecourt_arrival_tile_walkable")
	var around_path := nav.find_path_cells(Vector2i(po.x + 3, po.y + 4), Vector2i(po.x + 3, po.y - 1))
	var crossed_tent := false
	for cv in (around_path.get("cells", []) as Array):
		var c: Vector2i = cv as Vector2i
		if tm.is_plaza_landmark_cell(c.x, c.y) or not tm.get_walkable_land(c.x, c.y):
			crossed_tent = true
	_check(bool(around_path.get("ok", false)) and not crossed_tent, "click_to_walk_routes_around_resident_services_tent")

	# 2. Live 3D StaticBody3D colliders exist on tents, plaza props & outdoor furniture; IsleMotor cannot clip into plaza building
	var cam_ac := IsleTileMapScript.cell_to_acre(po.x + 3, po.y + 2)
	k.terrain_chunks.set_active_window(cam_ac, 2, true)
	wp.call("set_camera_view_acre", cam_ac, 2, true)
	await _wait_frames(5)
	var active_static_bodies := wp.find_children("*", "StaticBody3D", true, false)
	_check(active_static_bodies.size() > 0, "live_3d_static_body_colliders_mounted (%d)" % active_static_bodies.size())
	var tent_center_w := tm.cell_center_world(po.x + 3, po.y + 1)
	var start_south := tm.cell_center_world(po.x + 3, po.y + 3)
	act.current_anchor_pos = start_south
	act.position = start_south
	motor.reset()
	var clipped_tent := false
	for _s in range(60):
		motor.step(act, tm, Vector2(0.0, -1.0), true, 0.05)
		var cc := IsleTileMapScript.world_to_cell(act.current_anchor_pos.x, act.current_anchor_pos.z)
		if tm.is_plaza_landmark_cell(cc.x, cc.y) or (is_movable_plaza and Rect2i(po.x + 2, po.y, 2, 2).has_point(cc)):
			clipped_tent = true
	_check(not clipped_tent, "motor_blocked_by_resident_services_tent (end=%s vs center=%s)" % [str(act.current_anchor_pos), str(tent_center_w)])

	# 3. Dynamic placement auto-syncs IsleTileNav via nav_revision & blocks outdoor furniture walking
	var furn_cell := Vector2i(-1, -1)
	for cz in range(po.y - 6, po.y + 12):
		for cx in range(po.x - 10, po.x + 12):
			if tm.can_place_footprint(cx, cz, 2, 2, false, false) and tm.get_walkable_land(cx, cz + 2) and tm.get_walkable_land(cx, cz + 3):
				furn_cell = Vector2i(cx, cz)
				break
		if furn_cell.x >= 0:
			break
	_check(furn_cell.x >= 0, "found_outdoor_furniture_test_spot")
	if furn_cell.x >= 0:
		k.pockets.add_item("furn_wooden_table", 1)
		var slot_i := -1
		for si in range(k.pockets.capacity):
			if String(k.pockets.get_slot(si).get("id", "")) == "furn_wooden_table":
				slot_i = si
				break
		_check(slot_i >= 0, "found_outdoor_wooden_table_slot")
		var pr: Dictionary = k.trees.place_furniture_from_pocket(slot_i, Vector2i(furn_cell.x, furn_cell.y + 3), Vector2i(0, -1), 0, furn_cell, [])
		_check(bool(pr.get("ok", false)), "placed_outdoor_wooden_table")
		# WITHOUT manually calling nav.rebuild_all(), nav.is_walkable MUST immediately reflect the new obstacle!
		_check(not nav.is_walkable(furn_cell.x, furn_cell.y), "nav_auto_synced_on_furniture_placement")
		wp.call("sync_active_props", cam_ac, 2, true)
		await _wait_frames(3)
		var start_f := tm.cell_center_world(furn_cell.x, furn_cell.y + 2)
		act.current_anchor_pos = start_f
		act.position = start_f
		motor.reset()
		var clipped_furn := false
		var frect := Rect2i(furn_cell.x, furn_cell.y, 2, 2)
		for _s in range(50):
			motor.step(act, tm, Vector2(0.0, -1.0), true, 0.05)
			var cc := IsleTileMapScript.world_to_cell(act.current_anchor_pos.x, act.current_anchor_pos.z)
			if frect.has_point(cc):
				clipped_furn = true
		_check(not clipped_furn, "motor_blocked_by_outdoor_furniture")
	else:
		_check(false, "skipped_outdoor_furniture_collision_checks")

	# 4. House-furniture doorway/apron & plaza-curb clearance parity
	var sample_house_p := {}
	for pv in tm.placements.values():
		var pd := pv as Dictionary
		if String(pd.get("kind", "")) in ["player_tent", "player_house", "villager_house"]:
			sample_house_p = pd
			break
	_check(not sample_house_p.is_empty(), "found_sample_building_for_apron_check")
	if not sample_house_p.is_empty():
		var hcx := int(sample_house_p.get("cx", 0))
		var hcz := int(sample_house_p.get("cz", 0))
		var hw := int(sample_house_p.get("w", 3))
		var hh := int(sample_house_p.get("h", 3))
		_check(tm.is_building_doorway_or_apron_cell(hcx + 1, hcz + hh), "building_front_apron_detected")
		_check(not tm.can_place_footprint(hcx + 1, hcz + hh, 1, 1, true, false), "cannot_place_furniture_on_building_doorway_apron")
		if is_movable_plaza:
			_check(tm.can_place_footprint(po.x + 2, po.y + 3, 1, 1, true, false, "", true), "can_place_furniture_on_movable_plaza")
		else:
			_check(not tm.can_place_footprint(po.x + 2, po.y - 1, 1, 1, true, false), "cannot_place_furniture_on_plaza_north_curb")
	else:
		_check(false, "skipped_building_apron_and_curb_checks")

	# 5. All outdoor building types' ground-level visual geometry fits inside logical tile bounds (<= 0.12m)
	var bldg_specs: Array[Dictionary] = [
		{"kind": "player_tent", "w": 3, "h": 3},
		{"kind": "villager_house", "w": 3, "h": 3, "house_style_idx": 0},
		{"kind": "shop_t1", "w": 4, "h": 3},
		{"kind": "shop_t2", "w": 4, "h": 3},
		{"kind": "tailor_shop", "w": 4, "h": 3},
		{"kind": "cafe_cabin", "w": 4, "h": 3},
		{"kind": "campsite", "w": 4, "h": 4},
	]
	for hs_i in [1, 3, 5, 7]:
		var bp_h := IsleHouseBlueprintScript.default_blueprint_for_stage(hs_i, "terracotta")
		bldg_specs.append({"kind": "player_house", "w": int(bp_h["footprint_w"]), "h": int(bp_h["footprint_h"]), "house_stage": hs_i, "blueprint": bp_h})
	var bad_bldgs: Array[String] = []
	for bs in bldg_specs:
		var mock_p := bs.duplicate(true)
		mock_p["id"] = "mock_" + String(bs["kind"])
		mock_p["cx"] = 50
		mock_p["cz"] = 50
		var nd: Node3D = wp.call("_spawn_prop_node", mock_p) as Node3D
		if nd != null:
			var st := {"found": false, "min_x": INF, "max_x": -INF, "min_z": INF, "max_z": -INF}
			_collect_ground_xz_aabb(nd, nd, Transform3D.IDENTITY, st)
			var half_w := float(int(bs["w"]))
			var half_h := float(int(bs["h"]))
			if bool(st["found"]):
				var ov := maxf(maxf(-float(st["min_x"]) - half_w, float(st["max_x"]) - half_w), maxf(-float(st["min_z"]) - half_h, float(st["max_z"]) - half_h))
				if ov > 0.12:
					bad_bldgs.append("%s(ov=%.2fm)" % [String(bs["kind"]), ov])
			nd.free()
	_check(bad_bldgs.is_empty(), "all_outdoor_buildings_within_tile_footprint: %s" % str(bad_bldgs))

	# 6. Check the actual world scale: landscape pieces are authored in metres.
	var bad_furn: Array[String] = []
	var items_dict: Dictionary = db.get("items") as Dictionary
	for iid_k in items_dict.keys():
		var iid := String(iid_k)
		var idef: Dictionary = items_dict[iid_k] as Dictionary
		if String(idef.get("category", "")) != "furniture":
			continue
		var pl := String(idef.get("place", "floor"))
		if pl in ["rug", "wall"]:
			continue
		var tfp := IsleTreesScript.compute_outdoor_tile_footprint(iid, db, 0)
		var landscape: bool = db.item_has_tag(iid, "landscape")
		var m: Node3D
		if landscape:
			m = wp.call("_spawn_prop_node", {"id": "probe_" + iid, "kind": "furniture", "item_id": iid, "cx": 50, "cz": 50, "w": tfp.x, "h": tfp.y})
			_check(m != null and m.get_child_count() > 0, "spawn landscape " + iid)
		else:
			m = IsleItemModelForgeScript.build_item_model(iid, db, cat)
		if m == null or m.has_meta("critter_2d_billboard"):
			if m != null: m.free()
			continue
		if not landscape:
			m.scale = Vector3.ONE * IsleWorldPropsScript.WORLD_OUTDOOR_FURN_SCALE
		var st := {"found": false, "min_x": INF, "max_x": -INF, "min_z": INF, "max_z": -INF}
		_collect_ground_xz_aabb(m, m, Transform3D(m.basis, Vector3.ZERO), st)
		if bool(st["found"]):
			var sx := float(st["max_x"]) - float(st["min_x"])
			var sz := float(st["max_z"]) - float(st["min_z"])
			var alloc_x := float(tfp.x) * 2.0
			var alloc_z := float(tfp.y) * 2.0
			if sx - alloc_x > 0.12 or sz - alloc_z > 0.12:
				bad_furn.append("%s(%.2fx%.2f vs %.0fx%.0f)" % [iid, sx, sz, alloc_x, alloc_z])
		m.free()
	_check(bad_furn.is_empty(), "all_outdoor_furniture_within_tile_footprint: %s" % str(bad_furn))

	# 7. NPC autonomy NEVER straight-line clips when A* fails and stops if furniture blocks its route
	var aut: Object = k.get("autonomy")
	var ros: Dictionary = k.get("villagers").get("roster") as Dictionary
	_check(aut != null and not ros.is_empty(), "autonomy_and_villager_roster_present")
	if aut != null and not ros.is_empty():
		var vid := String(ros.keys()[0])
		var vact: ValleyResidentActor = wp.call("get_npc_actor", vid) as ValleyResidentActor
		_check(vact != null and not sample_house_p.is_empty(), "villager_actor_and_house_ready_for_clip_check")
		if vact != null and not sample_house_p.is_empty():
			aut.call("tick", 0.05, k.get("villagers"), wp, tm, 10, 1, 2026, nav, act, db, cat)
			var hcx := int(sample_house_p.get("cx", 0))
			var hcz := int(sample_house_p.get("cz", 0))
			var hw := int(sample_house_p.get("w", 3))
			var hh := int(sample_house_p.get("h", 3))
			vact.current_anchor_pos = tm.cell_center_world(hcx + 1, hcz + hh + 1)
			vact.position = vact.current_anchor_pos
			var plans_d: Dictionary = aut.get("plans") as Dictionary
			var p_v: Dictionary = plans_d[vid] as Dictionary
			p_v["mode"] = "walk"
			p_v["target_cell"] = Vector2i(hcx + 1, hcz + 1) # unreachable inside house
			p_v["path_dirty"] = true
			plans_d[vid] = p_v
			var npc_clipped := false
			var hrect := Rect2i(hcx, hcz, hw, hh)
			for _t in range(45):
				aut.call("tick", 0.05, k.get("villagers"), wp, tm, 10, 1, 2026, nav, act, db, cat)
				var vc := IsleTileMapScript.world_to_cell(vact.current_anchor_pos.x, vact.current_anchor_pos.z)
				if hrect.has_point(vc):
					npc_clipped = true
			_check(not npc_clipped, "npc_autonomy_never_clips_house_on_failed_path")
		else:
			_check(false, "skipped_npc_house_clip_check_missing_actor_or_house")
	else:
		_check(false, "skipped_npc_house_clip_check_missing_autonomy_or_roster")

	# 8. Indoor collision blocks floor AND floor-placed surface items + oversized facility fixtures
	var istage: Node = k.get("interior_stage")
	var cafe_room := {
		"width_m": 13.2,
		"depth_m": 9.2,
		"items": [
			{"uid": "cf_counter", "id": "furn_cafe_curved_counter", "x2": -1, "z2": -2, "rot": 0, "variant": "", "meta": {}},
			{"uid": "cf_back", "id": "furn_cafe_back_shelf", "x2": -3, "z2": -8, "rot": 0, "variant": "", "meta": {}},
		],
	}
	var c_res: Dictionary = istage.call("enter_custom_room", "cafe_shop", "云畔咖啡屋", cafe_room, false)
	await _wait_frames(4)
	_check(bool(c_res.get("ok", false)), "entered_cafe_shop_interior")
	if bool(c_res.get("ok", false)):
		var iwalk: Object = istage.get("walk")
		var fnodes: Dictionary = istage.get("_furniture_nodes")
		var counter_blocked := false
		var fn: Node3D = fnodes.get("cf_counter", null) as Node3D
		_check(fn != null, "cafe_curved_counter_node_present")
		if fn != null:
			# Check center & wing of curved counter (5.04m wide!)
			counter_blocked = not bool(iwalk.call("is_point_walkable", fn.position.x, fn.position.z, 0.24)) and not bool(iwalk.call("is_point_walkable", fn.position.x + 1.6, fn.position.z, 0.24))
		_check(counter_blocked, "indoor_cafe_curved_counter_full_width_blocked")
		istage.call("exit")
		await _wait_frames(3)
	else:
		_check(false, "skipped_indoor_cafe_curved_counter_check")

	var r_room := {
		"width_m": 10.0,
		"depth_m": 8.0,
		"items": [
			{"uid": "t_lamp", "id": "camp_lantern", "x2": 0, "z2": -2, "rot": 0, "variant": "", "meta": {}},
			{"uid": "t_vase", "id": "furn_mermaid_lamp", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {}},
		],
	}
	var m_res: Dictionary = istage.call("enter_custom_room", "test:surface_block", "表面件测试", r_room, false)
	await _wait_frames(4)
	_check(bool(m_res.get("ok", false)), "entered_surface_block_test_interior: %s" % str(m_res))
	if bool(m_res.get("ok", false)):
		var iwalk2: Object = istage.get("walk")
		var p_lamp := IsleRoomLayoutScript.cell_to_world_center(0, -2, IsleRoomLayoutScript.get_item_footprint("camp_lantern", db, 0))
		var p_mlamp := IsleRoomLayoutScript.cell_to_world_center(-4, -2, IsleRoomLayoutScript.get_item_footprint("furn_mermaid_lamp", db, 0))
		_check(not bool(iwalk2.call("is_point_walkable", p_lamp.x, p_lamp.z, 0.24)), "indoor_floor_placed_camp_lantern_blocked")
		_check(not bool(iwalk2.call("is_point_walkable", p_mlamp.x, p_mlamp.z, 0.24)), "indoor_floor_placed_mermaid_lamp_blocked")
		istage.call("exit")
		await _wait_frames(2)
	else:
		_check(false, "skipped_indoor_surface_block_checks")

	if game != null and is_instance_valid(game):
		var gk: Variant = game.get("isle_kernel")
		if gk != null and is_instance_valid(gk) and gk.has_method("shutdown_kernel"):
			gk.call("shutdown_kernel")
		root.remove_child(game)
		game.free()
	_rm_tree(tmp_root)

	print("=== ISLE_COLLISION_OVERLAP_CHECK passed=%d failed=%d ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
