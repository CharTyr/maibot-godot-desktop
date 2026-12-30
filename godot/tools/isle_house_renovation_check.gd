extends SceneTree
## Comprehensive isolated headless regression suite for MaiValley House Renovation &
## Procedural Exterior/Interior Remodeling (strictly uses isolated temp save dir!).

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const BlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

var _passed: int = 0
var _failed: int = 0
var _tmp_root: String = ""


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % msg)
	else:
		_failed += 1
		push_error("  [FAIL] %s" % msg)
		print("  [FAIL] %s" % msg)


func _remove_dir_recursive(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var d := DirAccess.open(abs_path)
	if d == null:
		return
	d.list_dir_begin()
	var nm := d.get_next()
	while not nm.is_empty():
		if nm != "." and nm != "..":
			var full := abs_path.path_join(nm)
			if d.current_is_dir():
				_remove_dir_recursive(full)
			else:
				DirAccess.remove_absolute(full)
		nm = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(abs_path)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_tmp_root = OS.get_user_data_dir().path_join("tmp_house_renov_check_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_tmp_root)
	print("=== MaiValley House Renovation Regression Check (isolated: %s) ===" % _tmp_root)

	_test_starter_site()
	_test_legacy_save_migration()
	_test_procedural_exterior_and_locks()
	_test_nintendo_indoor_expansion_and_camera()
	_test_end_to_end_renovation_lifecycle()

	_remove_dir_recursive(_tmp_root)
	print("=== House Renovation Check Done: passed=%d failed=%d ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_starter_site() -> void:
	const Arrival = preload("res://scripts/isle/facilities/isle_onboarding.gd")
	var tm := IsleTileMapScript.new()
	# Reproduce the southern beach at the original island tent (45, 77).
	for x in range(45, 48):
		for z in range(77, 80):
			tm.set_ground(x, z, IsleTileMapScript.Ground.GRASS)
			tm.set_height(x, z, 1)
		tm.set_ground(x, 80, IsleTileMapScript.Ground.BEACH)
	_assert(Arrival.can_pitch_tent_at(tm, 45, 77), "walkable sand in front of a grass foundation")
	_assert(BlueprintScript.check_outdoor_footprint_site(tm, 45, 77, 45, 77, 3, 3, 3, 3).ok, "coastal tent upgrades in place")
	_assert(not BlueprintScript.check_outdoor_footprint_site(tm, 45, 78, 45, 77, 3, 3, 3, 3).ok, "no building on sand")
	tm.add_placement({"id":"nearby", "kind":"villager_house", "cx":48, "cz":77, "w":3, "h":3, "blocking":true})
	_assert(not Arrival.can_pitch_tent_at(tm, 45, 77), "reserve the first house clearance when pitching")
	tm.remove_placement("nearby")
	for x in range(45, 48):
		tm.set_ground(x, 80, IsleTileMapScript.Ground.SEA)
	_assert(not Arrival.can_pitch_tent_at(tm, 45, 77) and not BlueprintScript.check_outdoor_footprint_site(tm, 45, 77, 45, 77, 3, 3, 3, 3).ok, "neither entrance opens onto water")


func _test_legacy_save_migration() -> void:
	print("[1/9] Legacy v2 Save Migration & 6 Roof Colors")
	var hm := IsleHomeScript.new()
	hm.from_dict({
		"_v": 2,
		"stage": 3,
		"loan_balance": 50000,
		"roof_color": "berry_red",
		"rooms": {
			"main": {"theme": "oak_warm", "items": [{"uid": "rf_0001", "id": "furn_wooden_table", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}}]},
			"back": {"theme": "butter_moss", "items": []},
		},
	})
	var bp := hm.get_effective_blueprint()
	_assert(hm.validate_state().is_empty(), "legacy v2 save validates cleanly")
	_assert(hm.get_unlocked_rooms() == ["main", "back"], "legacy stage 3 unlocks main + back")
	_assert(String((bp["exterior"] as Dictionary)["roof_color"]) == "berry_red", "legacy berry_red roof preserved in blueprint")
	var plan := BlueprintScript.build_outdoor_render_plan(bp)
	_assert(String((plan["b_spec"] as Dictionary)["roof_ramp"]) == "roof_berry_red", "berry_red maps to roof_berry_red (not terracotta)")
	_assert(BlueprintScript.roof_color_to_ramp("honey_ochre") == "roof_honey_thatch", "honey_ochre maps to roof_honey_thatch")
	# Ensure legacy stage-based tamper guard still catches tampered storage_upgrade_tier
	var bad_hm := IsleHomeScript.new()
	bad_hm.from_dict({"_v": 2, "stage": 1, "storage_upgrade_tier": 4, "pending_upgrade_stage": 7, "loan_balance": 0})
	_assert(not bad_hm.validate_state().is_empty(), "legacy storage_upgrade_tier tamper still rejected")


func _test_procedural_exterior_and_locks() -> void:
	print("[2/9] Procedural Exterior Generator, Partial Locks & Render Plan Geometry")
	var base := BlueprintScript.default_blueprint_for_stage(1, "terracotta")
	base["footprint_w"] = 5
	base["footprint_h"] = 4
	base["floors"] = 2
	base["rooms"]["upstairs"] = {}
	base["exterior"]["recessed_porch"] = true
	base["exterior"]["roof_color"] = "honey_ochre"
	base["exterior"]["door_style"] = "french_oak"
	var locks := {"roof_color": true, "door_style": true}
	var all_preserved := true
	var unique_sigs := {}
	for fam in BlueprintScript.STYLE_FAMILIES:
		var props := BlueprintScript.generate_style_proposals(base, String(fam["id"]), 404, locks, 3)
		for p in props:
			var ext := p["exterior"] as Dictionary
			if String(ext["roof_color"]) != "honey_ochre" or String(ext["door_style"]) != "french_oak":
				all_preserved = false
			unique_sigs[JSON.stringify(ext)] = true
			var rplan := BlueprintScript.build_outdoor_render_plan(p)
			var bs := rplan["b_spec"] as Dictionary
			var half_w := float(bs["width_m"]) * 0.5
			var has_awning := false
			var w1_count := 0
			var w2_count := 0
			for pc_v in (rplan["pieces"] as Array):
				var pc := pc_v as Dictionary
				var role := String(pc["role"])
				var px := (pc["pos"] as Vector3).x
				if role == "awning":
					has_awning = true
				elif role == "window_1f":
					w1_count += 1
					if absf(px) >= half_w:
						all_preserved = false
				elif role == "window_2f":
					w2_count += 1
					if absf(px) >= half_w:
						all_preserved = false
			if has_awning or w1_count < 2 or w2_count < 2:
				all_preserved = false
	_assert(all_preserved, "all 6 style families respect locks, suppress porch awning, and keep 1F/2F windows inside wall span")
	_assert(unique_sigs.size() >= 10, "style generator produces rich distinct exterior proposals (%d)" % unique_sigs.size())

	# Wide 5x4 without recessed porch should have 4 1F windows!
	var wide_bp := BlueprintScript.default_blueprint_for_stage(6, "lavender")
	wide_bp["footprint_w"] = 5
	wide_bp["footprint_h"] = 4
	wide_bp["exterior"]["recessed_porch"] = false
	wide_bp["exterior"]["wing_mode"] = "none"
	var wide_plan := BlueprintScript.build_outdoor_render_plan(wide_bp)
	var w1_wide := 0
	for pc_v in (wide_plan["pieces"] as Array):
		if String((pc_v as Dictionary)["role"]) == "window_1f":
			w1_wide += 1
	_assert(w1_wide == 4, "5x4 wide facade scales up to 4 front windows (got %d)" % w1_wide)

	# Roof edge accent (镶边色): outermost eave tier + ridge cap must follow the blueprint's
	# `roof_alt_color` when set, and stay on the theme's built-in accent when left at default!
	var cat_ra := ValleyCatalog.new()
	cat_ra.load_all()
	var row_honey := cat_ra.get_ramp_row("roof_honey_thatch")
	var row_slate := cat_ra.get_ramp_row("roof_slate_blue")
	var ra_bp := BlueprintScript.default_blueprint_for_stage(1, "moss_green")
	var ra_ext: Dictionary = ra_bp["exterior"] as Dictionary
	ra_ext["theme"] = "butter_bakery"
	var ra_def_node: Node3D = BlueprintScript.build_exterior_preview_node(ra_bp, cat_ra)
	var ra_def_rows := _roof_ramp_row_counts(ra_def_node)
	if ra_def_node != null:
		ra_def_node.free()
	_assert(String((ra_bp["exterior"] as Dictionary).get("roof_alt_color", "")) == "" and int(ra_def_rows.get(row_honey, 0)) > 0, "theme-default roof edge keeps the theme's built-in accent (existing look unchanged)")
	var ra_custom_ok := true
	var ra_roof_types: Array = ["gable", "gable_wide", "gambrel", "mansard", "hip_pavilion", "shed", "flat_parapet"]
	for rt in ra_roof_types:
		ra_bp["exterior"]["roof_type"] = rt
		ra_bp["exterior"]["roof_alt_color"] = "slate_blue"
		var ra_rt_node: Node3D = BlueprintScript.build_exterior_preview_node(ra_bp, cat_ra)
		var ra_rows := _roof_ramp_row_counts(ra_rt_node)
		if ra_rt_node != null:
			ra_rt_node.free()
		if int(ra_rows.get(row_honey, 0)) != 0 or int(ra_rows.get(row_slate, 0)) <= 0:
			ra_custom_ok = false
			print("    roof_type=%s rows=%s" % [String(rt), str(ra_rows)])
	_assert(ra_custom_ok, "all 7 roof types recolour the edge tier + ridge cap to 镶边色 (theme accent row fully gone)")
	# Winged stage-4 house (butter_bakery + left_l wing ridge) must honour it too
	var ra_wing_bp := BlueprintScript.default_blueprint_for_stage(4, "moss_green")
	ra_wing_bp["exterior"]["roof_alt_color"] = "slate_blue"
	var ra_wing_node: Node3D = BlueprintScript.build_exterior_preview_node(ra_wing_bp, cat_ra)
	var ra_wing_rows := _roof_ramp_row_counts(ra_wing_node)
	if ra_wing_node != null:
		ra_wing_node.free()
	_assert(int(ra_wing_rows.get(row_honey, 0)) == 0 and int(ra_wing_rows.get(row_slate, 0)) > 0, "wing ridge cap also recolours to 镶边色")
	# Normalization keeps unknown values out & equality with the roof color is legal
	var ra_norm := BlueprintScript.normalize_blueprint(ra_bp)
	_assert(String((ra_norm["exterior"] as Dictionary)["roof_alt_color"]) == "slate_blue", "roof_alt_color survives normalization")
	var ra_bad := BlueprintScript.normalize_blueprint({"exterior": {"roof_alt_color": "neon_pink"}})
	_assert(String((ra_bad["exterior"] as Dictionary)["roof_alt_color"]) == "", "unknown roof_alt_color falls back to theme default")
	var ra_same := BlueprintScript.normalize_blueprint(ra_bp)
	ra_same["exterior"]["roof_alt_color"] = "moss_green"
	var ra_same_spec: Dictionary = (BlueprintScript.build_outdoor_render_plan(ra_same)["b_spec"] as Dictionary)
	_assert(String(ra_same_spec.get("roof_alt_ramp", "")) == "roof_moss_green", "镶边色 may be set to the same color as the roof")
	var ra_diff := BlueprintScript.classify_changes(ra_bp, ra_same)
	_assert((ra_diff["cosmetic_diffs"] as Array).has("roof_alt_color") and String(ra_diff["kind"]) == "cosmetic", "changing only 镶边色 is a pure cosmetic change")


func _roof_ramp_row_counts(node: Node) -> Dictionary:
	## Palette row (floor(uv.y * 64)) -> vertex count across every mesh surface under `node`.
	var out := {}
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var m: Mesh = (n as MeshInstance3D).mesh
			for si in range(m.get_surface_count()):
				var arr: Array = m.surface_get_arrays(si)
				var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
				for uv in uvs:
					var r := int(floor(uv.y * 64.0))
					out[r] = int(out.get(r, 0)) + 1
		for c in n.get_children():
			stack.append(c)
	return out


func _boot_isolated_kernel(slot: String, now_utc: int, skip_onboarding: bool = false) -> IsleKernelScript:
	var k := IsleKernelScript.new()
	root.add_child(k)
	var argv := PackedStringArray(["--isle", "--isle-slot=" + slot, "--isle-sim-utc=%d" % now_utc, "--no-resident-gateway"])
	if skip_onboarding:
		argv.append("--isle-skip-onboarding")
	k.boot(null, argv, _tmp_root)
	k.clock.sim_now_utc_override = now_utc
	return k


func _teardown_kernel(k: Node) -> void:
	if k != null and is_instance_valid(k):
		if k.has_method("shutdown_kernel"):
			k.call("shutdown_kernel")
		if k.get_parent() != null:
			k.get_parent().remove_child(k)
		k.free()




func _test_nintendo_indoor_expansion_and_camera() -> void:
	print("[2b/9] Nintendo-Style Indoor Room Growth, Legacy v1 Upgrade & Constant-Scale Camera Framing")
	const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
	const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
	var db := preload("res://scripts/isle/core/isle_content_db.gd").new()
	db.load_all()

	# 1. Tent -> 3x3 -> 4x3 -> 4x4 -> 5x4 progressive room area & window bay expansion via UI selection
	var bp := BlueprintScript.default_blueprint_for_stage(0)
	var a_tent := BlueprintScript.compute_total_indoor_area_m2(bp)
	_assert(bool(bp["is_tent"]) and is_equal_approx(a_tent, 10.4 * 8.0), "Tent starts at cozy 10.4x8.0m (83.2 m²)")

	var prev_area := a_tent
	var tier_pairs := [[3, 3, 13.2, 9.8, 2], [4, 3, 16.0, 11.6, 2], [4, 4, 18.4, 13.0, 4], [5, 4, 21.0, 14.6, 4]]
	for tp in tier_pairs:
		bp = BlueprintScript.apply_interactive_footprint_selection(bp, int(tp[0]), int(tp[1]))
		var mr := (bp["rooms"] as Dictionary)["main"] as Dictionary
		var cur_a := BlueprintScript.compute_total_indoor_area_m2(bp)
		var wins := mr.get("windows", []) as Array
		_assert(
			is_equal_approx(float(mr["width_m"]), float(tp[2])) and is_equal_approx(float(mr["depth_m"]), float(tp[3])) and cur_a > prev_area and wins.size() == int(tp[4]),
			"Footprint %dx%d auto-expands main hall to %.1fx%.1fm (%.1f m², %d sunlit windows)" % [int(tp[0]), int(tp[1]), float(mr["width_m"]), float(mr["depth_m"]), cur_a, wins.size()]
		)
		prev_area = cur_a

	# 2. Legacy v1 save stuck at 10.4x8.0m + empty windows=[] on a 5x4 house auto-heals & re-anchors wall decor!
	var legacy_hm := IsleHomeScript.new()
	legacy_hm.from_dict({
		"_v": 2,
		"stage": 1,
		"roof_color": "slate_blue",
		"rooms": {
			"main": {
				"theme": "oak_warm",
				"items": [
					{"uid": "wc_old", "id": "furn_wall_clock", "x2": -2, "z2": -8, "rot": 0, "variant": "", "meta": {}},
					{"uid": "tb_old", "id": "furn_wooden_table", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
				],
			},
		},
		"renovation": {
			"blueprint_rev": 3,
			"current_blueprint": {
				"version": 1,
				"is_tent": false,
				"footprint_w": 5,
				"footprint_h": 4,
				"floors": 1,
				"rooms": {
					"main": {"id": "main", "floor": 1, "width_m": 10.4, "depth_m": 8.0, "windows": []},
				},
			},
		},
	})
	var healed_spec := legacy_hm.get_room_spec("main")
	var healed_mask := legacy_hm.get_room_mask_info("main")
	var healed_items: Array = (legacy_hm.rooms["main"] as Dictionary)["items"] as Array
	var clock_it: Dictionary = {}
	for hit_v in healed_items:
		if String((hit_v as Dictionary).get("uid", "")) == "wc_old":
			clock_it = hit_v as Dictionary
	var fp_clk := IsleRoomLayoutScript.get_item_footprint("furn_wall_clock", db, 0)
	var clk_anchored := (not clock_it.is_empty()) and IsleRoomLayoutScript.is_wall_item_anchored(int(clock_it["x2"]), int(clock_it["z2"]), fp_clk, healed_mask)
	_assert(
		is_equal_approx(float(healed_spec["width_m"]), 21.0) and is_equal_approx(float(healed_spec["depth_m"]), 14.6) and (healed_spec["windows"] as Array).size() == 4 and healed_items.size() == 2 and clk_anchored,
		"Legacy v1 5x4 save stuck at 10.4x8.0m auto-expands to 21.0x14.6m (4 windows) and re-anchors wall clock onto expanded back wall"
	)

	# 3. Nintendo Constant-Scale Camera Framing: pixel_scale_step NEVER shrinks Clover when room grows!
	var mock_game_scr := GDScript.new()
	mock_game_scr.source_code = "extends Node\nvar ws := Vector2(1920.0, 1080.0)\nfunc _get_active_window_size() -> Vector2: return ws\nfunc get_base_pixel_scale(_w := Vector2.ZERO) -> int:\n\tif ws.y <= 390.0: return 2\n\tif ws.y <= 620.0: return 3\n\tif ws.y <= 960.0: return 4\n\tif ws.y <= 1240.0: return 5\n\treturn 6\n"
	mock_game_scr.reload()
	var mock_game: Node = mock_game_scr.new()
	var rig := IsleCameraRigScript.new()
	rig.game = mock_game

	for res_case in [[Vector2(1320.0, 828.0), 4], [Vector2(1920.0, 1080.0), 5], [Vector2(2560.0, 1440.0), 6]]:
		mock_game.set("ws", res_case[0])
		var expected_s := int(res_case[1])
		var scales_ok := true
		var prev_screen_px := 0.0
		var monotonic_screen_growth := true
		for st_bp in [
			BlueprintScript.default_blueprint_for_stage(0),
			BlueprintScript.apply_interactive_footprint_selection(BlueprintScript.default_blueprint_for_stage(0), 3, 3),
			BlueprintScript.apply_interactive_footprint_selection(BlueprintScript.default_blueprint_for_stage(0), 4, 3),
			BlueprintScript.apply_interactive_footprint_selection(BlueprintScript.default_blueprint_for_stage(0), 4, 4),
			BlueprintScript.apply_interactive_footprint_selection(BlueprintScript.default_blueprint_for_stage(0), 5, 4),
		]:
			var sp := IsleInteriorSpecsScript.room_spec_from_blueprint(st_bp, "main")
			var rw := float(sp["width_m"]); var rd := float(sp["depth_m"]); var wh := float(sp["wall_height_m"])
			var pitch_d := -30.0 if bool(st_bp["is_tent"]) else -28.5
			var prad := absf(deg_to_rad(pitch_d))
			var fit_w := (rw + 2.2) * 16.0
			var fit_h := ((rd + (0.0 if bool(st_bp["is_tent"]) else 1.4)) * sin(prad) + wh * cos(prad) + 1.8) * 16.0
			rig.set_indoor_constraints(Rect2(-rw * 0.5, -rd * 0.5, rw, rd), 14.0, float(sp["camera_zoom"]), pitch_d, 1.4, false, 496.0, fit_w, fit_h)
			if rig.pixel_scale_step != expected_s:
				scales_ok = false
			var on_screen_w_px := rw * 16.0 * float(rig.pixel_scale_step)
			if on_screen_w_px <= prev_screen_px:
				monotonic_screen_growth = false
			prev_screen_px = on_screen_w_px
		_assert(
			scales_ok and monotonic_screen_growth,
			"At %dx%d indoor pixel_scale stays locked at %dx from Tent to 5x4 Manor while on-screen room width grows monotonically (up to %.0fpx)" % [int((res_case[0] as Vector2).x), int((res_case[0] as Vector2).y), expected_s, prev_screen_px]
		)
	rig.free()
	mock_game.free()


func _test_end_to_end_renovation_lifecycle() -> void:
	var slot := "renov_e2e"
	var t0 := 1780000000 # Fixed deterministic UTC timestamp
	var k := _boot_isolated_kernel(slot, t0, false)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	# Pitch starter tent on a guaranteed clear flat 3x3 grass site with clear east+west neighbors (for expansion & shift test!)
	var pitched := false
	for cz in range(28, 56):
		for cx in range(24, 68):
			if k.onboarding.can_pitch_tent_at(k.tile_map, cx, cz) and k.onboarding.can_pitch_tent_at(k.tile_map, cx + 1, cz) and k.onboarding.can_pitch_tent_at(k.tile_map, cx - 1, cz):
				var pr_t := k.session.commit_op("player", "pitch_tent", func() -> Dictionary:
					return k.onboarding.pitch_player_tent(k.tile_map, k.pockets, k.nook_miles, cx, cz)
				)
				if bool(pr_t.get("ok", false)):
					pitched = true
					break
		if pitched:
			break
	_assert(k != null and k.onboarding.phase == "active" and pitched, "isolated manager_only kernel booted & tent pitched")

	# Prepare starting house (Stage 1) with wallet & test furniture in main room
	var seed_res := k.session.commit_op("system", "seed_test_house", func() -> Dictionary:
		k.wallet.credit_bells(250000, true)
		var up1 := k.home.request_house_upgrade(k.onboarding, true, k.tile_map)
		if not bool(up1.get("ok", false)):
			return up1
		k.home.loan_balance = 0
		k.pockets.upgrade_capacity(40)
		k.pockets.add_item("furn_wooden_table", 1)
		k.pockets.add_item("furn_desk_lamp", 1, -1, "warm_gold", {"keepsake_note": "grandma"})
		k.pockets.add_item("furn_wall_clock", 1)
		k.pockets.add_item("wood_normal", 30)
		k.pockets.add_item("wood_normal", 30)
		k.pockets.add_item("wood_soft", 30)
		k.pockets.add_item("wood_soft", 30)
		k.pockets.add_item("wood_hard", 30)
		k.pockets.add_item("wood_hard", 30)
		k.pockets.add_item("stone", 30)
		k.pockets.add_item("stone", 30)
		k.pockets.add_item("clay", 30)
		k.pockets.add_item("iron_nugget", 20)
		var find_slot := func(iid: String) -> int:
			for si in range(k.pockets.slots.size()):
				if String((k.pockets.slots[si] as Dictionary).get("id", "")) == iid:
					return si
			return -1
		var r1 := k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": int(find_slot.call("furn_wooden_table")), "x2": 2, "z2": 0, "rot": 0}, k.pockets, k.db)
		var r2 := k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": int(find_slot.call("furn_desk_lamp")), "x2": 2, "z2": 0, "rot": 0}, k.pockets, k.db)
		if bool(r2.get("ok", false)):
			k.home.set_lamp_state("main", String((r2["placed"] as Dictionary)["uid"]), false)
		var r3 := k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": int(find_slot.call("furn_wall_clock")), "x2": -4, "z2": -9, "rot": 0}, k.pockets, k.db)
		return {"ok": bool(r1.get("ok", false)) and bool(r2.get("ok", false)) and bool(r3.get("ok", false)), "r1": r1, "r2": r2, "r3": r3}
	)
	_assert(bool(seed_res.get("ok", false)) and k.home.stage == 1 and (k.home.rooms["main"]["items"] as Array).size() >= 3, "Stage 1 house seeded with 3 indoor items incl. tabletop lamp switch: %s" % str(seed_res.get("reason", "ok")))

	# [3/9] Pure Cosmetic Change vs Structural Guard
	print("[3/9] Pure Cosmetic Remodel vs Structural Guard")
	var cos_bp := k.home.get_effective_blueprint()
	cos_bp["exterior"]["roof_color"] = "berry_red"
	cos_bp["exterior"]["roof_type"] = "gambrel"
	cos_bp["exterior"]["theme"] = "blush_townhouse"
	cos_bp["exterior"]["door_style"] = "oak_teal"
	var w_before_cos := k.wallet.pocket_bells + k.wallet.abd_bells
	var cos_res: Dictionary = k.renovation_apply_cosmetic_op(cos_bp)
	_assert(bool(cos_res.get("ok", false)), "player pure cosmetic remodel succeeds")
	_assert((k.wallet.pocket_bells + k.wallet.abd_bells) == w_before_cos - int(cos_res["fee_bells"]), "cosmetic remodel deducts exact G fee")
	_assert(k.home.roof_color == "berry_red" and k.home.renovation.blueprint_rev == 1, "cosmetic remodel updates roof_color & bumps blueprint_rev")
	_assert((k.home.rooms["main"]["items"] as Array).size() >= 3, "cosmetic remodel leaves all indoor furniture untouched")

	# Reject structural change via cosmetic API!
	var bad_cos := k.home.get_effective_blueprint()
	bad_cos["footprint_w"] = 4
	var bad_cos_res: Dictionary = k.renovation_apply_cosmetic_op(bad_cos)
	_assert(not bool(bad_cos_res.get("ok", false)) and String(bad_cos_res.get("reason", "")) == "structural_change_requires_project", "structural change rejected by pure cosmetic API")
	# Reject Hero Agent calling apply_cosmetic directly!
	var agent_cos := k.home.renovation.apply_cosmetic("clover", cos_bp, k.home, k.wallet, k.tile_map, k.onboarding, k.db)
	_assert(not bool(agent_cos.get("ok", false)) and String(agent_cos.get("reason", "")) == "player_only", "Agent forbidden from applying cosmetic directly")

	# [4/9] Site Conflict Protection + Suggested Origin + Multi-Hop Rooms + Carved Doors + Partition
	print("[4/9] Site Conflict Detection, Suggested Shift & Multi-Hop Room Graph")
	var h_cell := k.onboarding.player_tent_cell
	# Place a player-owned flower directly at east expansion cell (h_cell.x + 3, h_cell.y)
	var fl_res: Dictionary = k.session.commit_op("player", "plant_blocking_flower", func() -> Dictionary:
		var guard_n := 0
		while guard_n < 8:
			var existing_f := k.tile_map.get_any_placement_at(h_cell.x + 3, h_cell.y)
			if existing_f.is_empty():
				break
			k.tile_map.remove_placement(String(existing_f.get("id", "")))
			guard_n += 1
		var added := k.tile_map.add_placement({"id": "test_player_flower", "kind": "flower", "item_id": "flower_rose_red", "cx": h_cell.x + 3, "cz": h_cell.y, "w": 1, "h": 1, "blocking": false, "meta": {"player_planted": true}})
		if added and k.flora_genetics != null:
			k.flora_genetics.backfill_legacy_flowers(k.tile_map, k.db)
		return {"ok": added}
	)
	_assert(bool(fl_res.get("ok", false)), "test_player_flower planted on east expansion cell: %s" % str(fl_res))
	var exp_bp := k.home.get_effective_blueprint()
	exp_bp["footprint_w"] = 4
	exp_bp["footprint_h"] = 3
	exp_bp["floors"] = 2
	exp_bp["rooms"]["left"] = {"width_m": 11.0, "depth_m": 9.0, "garden_door": true}
	exp_bp["rooms"]["upstairs"] = {"width_m": 15.0, "depth_m": 10.0}
	exp_bp["rooms"]["upstairs_left"] = {"width_m": 10.0, "depth_m": 8.0}
	exp_bp["rooms"]["main"]["width_m"] = 16.0
	exp_bp["rooms"]["main"]["depth_m"] = 11.0
	exp_bp["rooms"]["main"]["partition"] = {"enabled": true, "x": -3.0, "end_z": -1.5, "return_m": 1.5}
	exp_bp["connections"] = BlueprintScript.build_default_connections(exp_bp["rooms"].keys())

	var q_conflict: Dictionary = k.renovation_quote(exp_bp)
	_assert(not bool(q_conflict.get("ok", false)) and (q_conflict["errors"] as Array).has("outdoor_site_conflict"), "player-planted flower triggers outdoor_site_conflict")
	var sug_arr: Array = q_conflict.get("suggested_origin", []) as Array
	_assert(sug_arr.size() == 2, "validator suggests conflict-free shifted origin: %s" % str(sug_arr))
	var sug_v: Vector2i = Vector2i(int(sug_arr[0]), int(sug_arr[1])) if sug_arr.size() == 2 else h_cell
	var q_shifted: Dictionary = k.renovation_quote(exp_bp, sug_v)
	_assert(bool(q_shifted.get("ok", false)), "shifted origin passes full validation")

	# Verify carved room_doors, partition mask blocking & garden_door exit
	var main_spec := IsleInteriorSpecsScript.room_spec_from_blueprint(q_shifted["normalized_blueprint"] as Dictionary, "main")
	var main_mask := IsleInteriorSpecsScript.build_mask_info(main_spec)
	var left_spec := IsleInteriorSpecsScript.room_spec_from_blueprint(q_shifted["normalized_blueprint"] as Dictionary, "left")
	var left_mask := IsleInteriorSpecsScript.build_mask_info(left_spec)
	_assert((main_spec.get("room_doors", []) as Array).size() >= 1, "player house main room generates real carved room_doors")
	_assert((left_mask["exit_rect"] as Rect2).has_area(), "left room with garden_door=true gets walkable outdoor exit_rect")
	# Partition cell at (-3.0, -3.5) should be non-walkable!
	var p_c2 := Vector2i(int(floor(-3.0 / 0.5)), int(floor(-3.5 / 0.5)))
	var p_ix := p_c2.x - int(main_mask["ox"])
	var p_iz := p_c2.y - int(main_mask["oz"])
	var p_blocked := (main_mask["walkable_mask"] as PackedByteArray)[p_iz * int(main_mask["w"]) + p_ix] == 0
	_assert(p_blocked, "interior partition blocks walkable_mask cleanly")

	# [5/9] Connected AI Agent Drafts, Review & Strict Permission Boundaries
	print("[5/9] Hero Agent Drafts, Review & Permission Boundaries")
	var w_before_draft := k.wallet.pocket_bells + k.wallet.abd_bells
	var d_agent: Dictionary = k.session.commit_op("clover", "agent_propose_renovation", func() -> Dictionary:
		return k.home.renovation.save_draft("clover", "", "二楼画室扩建", "想要二楼左室画画", exp_bp, k.home, k.tile_map, k.onboarding, k.db, k.clock, sug_v)
	)
	_assert(bool(d_agent.get("ok", false)), "Hero Agent submits validated renovation draft")
	_assert((k.wallet.pocket_bells + k.wallet.abd_bells) == w_before_draft, "Hero Agent draft consumes 0 G")
	var draft_id := String((d_agent["draft"] as Dictionary)["id"])

	# Agent CANNOT approve, review, procure, start, or contribute before approval!
	_assert(String(k.home.renovation.approve_draft_to_project("clover", draft_id, k.home, k.tile_map, k.onboarding, k.db, k.clock).get("reason", "")) == "player_only", "Agent forbidden from approving draft")
	_assert(String(k.home.renovation.review_draft("clover", draft_id, "park").get("reason", "")) == "player_only", "Agent forbidden from reviewing draft")
	_assert(String(k.home.renovation.deposit_funds("clover", 1000, k.wallet, k.clock).get("reason", "")) == "no_preparing_project", "Agent cannot contribute before player approval")

	# Player reviews -> requests revision -> Hero revises -> Player approves!
	var rev_r: Dictionary = k.renovation_review_draft_op(draft_id, "request_revision", "把屋顶换成石青")
	_assert(bool(rev_r.get("ok", false)) and String((rev_r["draft"] as Dictionary)["status"]) == "revision_requested", "Player requests draft revision")
	exp_bp["exterior"]["roof_color"] = "slate_blue"
	var d_rev2: Dictionary = k.session.commit_op("clover", "agent_propose_renovation", func() -> Dictionary:
		return k.home.renovation.save_draft("clover", draft_id, "二楼画室扩建v2", "已改石青屋顶", exp_bp, k.home, k.tile_map, k.onboarding, k.db, k.clock, sug_v)
	)
	_assert(bool(d_rev2.get("ok", false)) and String((d_rev2["draft"] as Dictionary)["status"]) == "draft", "Hero Agent revises own draft in place")
	var appr: Dictionary = k.renovation_approve_draft_op(draft_id)
	_assert(bool(appr.get("ok", false)) and k.home.renovation.is_preparing(), "Player approves draft -> enters preparing project")

	# Agent voluntary contribution AFTER player approval (and respects protected item lock!)
	var contrib_g := k.home.renovation.deposit_funds("clover", 5000, k.wallet, k.clock)
	_assert(bool(contrib_g.get("ok", false)) and int(k.home.renovation.active_project["reserve_bells"]) == 5000, "Hero Agent voluntarily deposits funds after approval")
	# Test protected material guard: temporarily lock all clay in pockets/storage except protected stack
	var prot_res: Dictionary = k.session.commit_op("system", "test_protected_mat", func() -> Dictionary:
		# Clear unprotected clay and add ONLY a locked/gift clay stack
		for si in range(k.pockets.slots.size()):
			if String((k.pockets.slots[si] as Dictionary).get("id", "")) == "clay":
				k.pockets.slots[si] = {}
		k.pockets.add_item("clay", 10, -1, "", {"locked": true, "gift_from": "friend"})
		var res_prot := k.home.renovation.deposit_materials("clover", "clay", 4, k.pockets, k.home, k.db, k.clock)
		var ok_prot := (not bool(res_prot.get("ok", false))) and (k.pockets.count_item("clay") == 10)
		# Restore unprotected clay
		k.pockets.add_item("clay", 20)
		return {"ok": true, "prot_ok": ok_prot}
	)
	_assert(bool(prot_res.get("prot_ok", false)), "Protected/locked/gift materials strictly excluded from renovation deposits")

	# [6/9] Procurement, Boat Batching, Revise & Cancel (ZERO Double-Refund Conservation!)
	print("[6/9] Procurement, Boat Delivery, Revise & Cancel (Zero Double-Refund)")
	var w_start_econ := k.wallet.pocket_bells + k.wallet.abd_bells + int(k.home.renovation.active_project["reserve_bells"])
	var storage_before_proc := k.home.get_storage_used_count()
	var proc_res: Dictionary = k.renovation_commission_procurement_op("wood_hard", 12)
	_assert(bool(proc_res.get("ok", false)), "Player commissions manager procurement for 12 wood_hard")
	_assert(k.home.get_storage_used_count() == storage_before_proc, "Procured bulk building materials do NOT occupy personal storage")
	# Agent forbidden from commissioning procurement!
	_assert(String(k.home.renovation.commission_procurement("clover", "stone", 4, k.wallet, k.clock).get("reason", "")) == "player_only", "Agent forbidden from commissioning procurement")

	# Settle 1 morning boat (day + 1) -> delivers <= 8 units (leaving boat headroom!)
	var next_day := k.clock.high_water_day_key + 1
	var boat1 := k.home.renovation.settle_boat_deliveries(next_day, k.villagers.cabin)
	var deliv1 := int(boat1["delivered_total"])
	_assert(deliv1 > 0 and deliv1 <= BlueprintScript.PROCUREMENT_BOAT_MAX_PER_DAY and deliv1 < 12, "Morning boat delivers partial batch (%d/12) leaving shop headroom" % deliv1)
	# Replay SAME day settlement -> MUST be idempotent (0 delivered!)
	var boat_dup := k.home.renovation.settle_boat_deliveries(next_day, k.villagers.cabin)
	_assert(int(boat_dup["delivered_total"]) == 0, "Re-running same day boat settlement is idempotent (0 delivered)")

	# Revise project to smaller scope -> refunds ONLY excess reserve G + UNDELIVERED procurement, moves delivered wood_hard to owned_building_materials!
	var smaller_bp := k.home.get_effective_blueprint()
	smaller_bp["rooms"]["back"] = {"width_m": 12.0, "depth_m": 9.0}
	smaller_bp["connections"] = BlueprintScript.build_default_connections(smaller_bp["rooms"].keys())
	var rev_proj: Dictionary = k.renovation_revise_project_op(smaller_bp)
	_assert(bool(rev_proj.get("ok", false)), "Preparing project revised to smaller scope cleanly")
	var expected_deliv_cost := deliv1 * int(BlueprintScript.MATERIAL_UNIT_PRICE_G["wood_hard"])
	var w_after_rev := k.wallet.pocket_bells + k.wallet.abd_bells + int(k.home.renovation.active_project["reserve_bells"])
	_assert(w_after_rev == w_start_econ - expected_deliv_cost, "Revise refunds ONLY undelivered procurement (zero double-refund on delivered %d wood_hard!)" % deliv1)
	_assert(int(k.home.renovation.owned_building_materials.get("wood_hard", 0)) == deliv1, "Delivered wood_hard preserved in hero-owned building materials stash")

	# Test wallet + ABD cap protection on cancel & revise refunds (NEVER silently drop refunded G!)
	var w_p_bak := k.wallet.pocket_bells
	var w_a_bak := k.wallet.abd_bells
	k.wallet.pocket_bells = k.wallet.POCKET_BELLS_CAP
	k.wallet.abd_bells = k.wallet.ABD_CAP
	var canc_cap: Dictionary = k.renovation_cancel_project_op()
	_assert(not bool(canc_cap.get("ok", false)) and String(canc_cap.get("reason", "")) == "wallet_and_abd_full" and k.home.renovation.is_preparing(), "Cancel blocked cleanly when wallet+ABD full (preserves reserve G & project!)")
	k.wallet.pocket_bells = w_p_bak
	k.wallet.abd_bells = w_a_bak

	# Cancel active project -> refunds remaining reserve G, keeps owned_building_materials without double-refund!
	var canc_res: Dictionary = k.renovation_cancel_project_op()
	_assert(bool(canc_res.get("ok", false)) and not k.home.renovation.has_active_project(), "Cancel preparing project clears active_project")
	var w_after_canc := k.wallet.pocket_bells + k.wallet.abd_bells
	_assert(w_after_canc == w_start_econ - expected_deliv_cost, "Cancel total G conservation exact (zero double-refund!)")

	# Verify shared 24-slot boat capacity (cabin full=24 => 0 material delivered on day+1) AND multi-day catch-up!
	var boat_test_bp := k.home.get_effective_blueprint()
	boat_test_bp["footprint_w"] = 5
	boat_test_bp["footprint_h"] = 4
	boat_test_bp["floors"] = 2
	boat_test_bp["rooms"]["upstairs"] = {}
	boat_test_bp["rooms"]["back"] = {}
	boat_test_bp["connections"] = BlueprintScript.build_default_connections(boat_test_bp["rooms"].keys())
	var bt_orig_v := sug_v
	var q_bt: Dictionary = k.renovation_quote(boat_test_bp, bt_orig_v)
	if not bool(q_bt.get("ok", false)) and (q_bt.get("suggested_origin", []) as Array).size() == 2:
		var sa_bt: Array = q_bt["suggested_origin"] as Array
		bt_orig_v = Vector2i(int(sa_bt[0]), int(sa_bt[1]))
		q_bt = k.renovation_quote(boat_test_bp, bt_orig_v)
	_assert(bool(q_bt.get("ok", false)), "Quoted 5x4 shared 24-slot boat test blueprint cleanly: %s" % str(q_bt.get("errors", [])))
	if bool(q_bt.get("ok", false)):
		var b_p: Dictionary = k.renovation_create_project_op("船位共享测试", boat_test_bp, bt_orig_v)
		_assert(bool(b_p.get("ok", false)), "Created project for shared 24-slot boat & multi-day catchup test")
		var d_now := k.clock.high_water_day_key
		k.villagers.cabin.warehouse.clear()
		k.villagers.cabin.inbound.clear()
		k.villagers.cabin.quantities.clear()
		k.villagers.cabin.orders.clear()
		var cab_full := k.villagers.cabin.request_stock("tool_flimsy_rod", d_now, 24)
		var mat_need_n := mini(16, int((k.home.renovation.active_project["required_materials"] as Dictionary).get("wood_normal", 0)))
		var proc_bt: Dictionary = k.renovation_commission_procurement_op("wood_normal", mat_need_n)
		_assert(bool(cab_full.get("ok", false)) and bool(proc_bt.get("ok", false)), "Booked full 24 cabin slots + %d wood_normal on same day" % mat_need_n)
		var d_full_res := k.home.renovation.settle_boat_deliveries(d_now + 1, k.villagers.cabin, {d_now + 1: 24})
		_assert(int(d_full_res.get("delivered_total", -1)) == 0, "Shared 24-slot boat delivers 0 wood when cabin booked all 24 slots")
		# Jump 3 more days -> catches up all remaining wood_normal cleanly (8/day)!
		var d_multi := k.home.renovation.settle_boat_deliveries(d_now + 4, k.villagers.cabin, {})
		_assert(int(d_multi.get("delivered_total", 0)) == mat_need_n, "Multi-day offline boat catch-up delivers full %d wood_normal across elapsed days" % mat_need_n)
		# Clean up boat test project & restore clock/materials
		k.renovation_cancel_project_op()
		k.villagers.cabin.inbound.clear()
		k.villagers.cabin.quantities.clear()
		k.home.renovation.owned_building_materials.erase("wood_normal")
		k.home.renovation.last_boat_settled_day = -1
	else:
		_assert(false, "Skipped shared 24-slot boat & multi-day catch-up assertions because q_bt failed")

	# [7/9] Optional >=30% No-Interest Loan + Stale-Quote Reconfirmation + Active Construction Locks
	print("[7/9] Optional 30%+ No-Interest Loan & Stale-Quote Reconfirmation")
	var cp2: Dictionary = k.renovation_create_project_op("二楼全景扩建", exp_bp, sug_v)
	_assert(bool(cp2.get("ok", false)), "Re-created structural project for full build")
	# Supply ALL required materials (auto-reuses owned_building_materials first!)
	var req_m2: Dictionary = (k.home.renovation.active_project["required_materials"] as Dictionary).duplicate(true)
	var used_owned := false
	for mk in req_m2.keys():
		var dm: Dictionary = k.renovation_deposit_materials_op(String(mk), int(req_m2[mk]))
		if String(mk) == "wood_hard" and int(dm.get("from_owned", 0)) == deliv1:
			used_owned = true
	_assert(used_owned, "Re-supplying materials automatically reuses hero-owned building materials first!")

	# Trigger stale quote by changing roof color cosmetically before starting construction!
	var stale_hash := String(k.home.renovation.active_project["quote_hash"])
	var cos_stale := k.home.get_effective_blueprint()
	cos_stale["exterior"]["roof_color"] = "moss_green"
	k.renovation_apply_cosmetic_op(cos_stale)
	var stale_try: Dictionary = k.renovation_start_construction_op(stale_hash, true)
	_assert(not bool(stale_try.get("ok", false)) and String(stale_try.get("reason", "")) == "reconfirmation_required", "Stale quote triggers reconfirmation_required")
	var fresh_hash := String((stale_try["latest_quote"] as Dictionary)["quote_hash"])

	# Test <30% down payment rejection when wallet is empty
	var saved_p_g := k.wallet.pocket_bells
	var saved_a_g := k.wallet.abd_bells
	k.wallet.pocket_bells = 0
	k.wallet.abd_bells = 0
	var low_down: Dictionary = k.renovation_start_construction_op(fresh_hash, true)
	_assert(not bool(low_down.get("ok", false)) and String(low_down.get("reason", "")) == "insufficient_down_payment", "Loan rejected when down payment < 30%")
	k.wallet.pocket_bells = saved_p_g
	k.wallet.abd_bells = saved_a_g

	# Start with >=30% no-interest loan!
	var fee_proj := int(k.home.renovation.active_project["fee_bells"])
	var min_down := int(k.home.renovation.active_project["min_loan_down_payment"])
	var start_ok: Dictionary = k.renovation_start_construction_op(fresh_hash, true)
	_assert(bool(start_ok.get("ok", false)) and k.home.renovation.is_under_construction(), "Start construction with 30% down payment + no-interest loan succeeds")
	_assert(k.home.loan_balance == fee_proj - min_down, "Loan balance equals exact fee - down payment (0 interest)")
	# Locked during construction, original house untouched!
	_assert(String(k.renovation_cancel_project_op().get("reason", "")) == "project_locked_under_construction", "Cancel locked during construction")
	_assert(int(k.home.get_effective_blueprint()["footprint_w"]) == 3, "Original 3x3 house remains live & unchanged during construction")

	# [8/9] Save/Reload Mid-Construction, Rollback Guard, Offline Elapsed Auto-Delivery, Anti-Double-Settlement & Free Escrow
	print("[8/9] Save/Reload Mid-Construction, Offline Elapsed Delivery, Escrow & Unpaid-Loan Full-Pay")
	var finish_utc := int(k.home.renovation.active_project["finish_utc"])
	_teardown_kernel(k)

	# Reload mid-construction (before finish_utc)
	var k2 := _boot_isolated_kernel(slot, t0 + 300)
	_assert(k2.home.renovation.is_under_construction(), "Mid-construction state persisted across save/reload")
	_assert(int(k2.home.get_effective_blueprint()["footprint_w"]) == 3, "Original house still live after mid-construction reload")
	# Rollback guard: move clock backward behind high-water UTC
	k2.clock.sim_now_utc_override = t0 - 5000
	var rb_deliv: Dictionary = k2.check_and_deliver_house_renovation()
	_assert(not bool(rb_deliv.get("delivered", false)), "Clock rollback cannot trigger construction delivery")
	_teardown_kernel(k2)

	# Advance real UTC past finish_utc (simulating game closed while building!)
	# FIRST test delivery-site obstruction during construction: place an outdoor lantern on the new approved cell!
	var k3 := _boot_isolated_kernel(slot, finish_utc + 60, false)
	var k3_pre := k3.home.renovation.can_deliver_construction_now(k3.home, k3.tile_map, k3.onboarding, k3.clock)
	_assert(not k3.home.renovation.has_active_project(), "Offline elapsed construction auto-delivered on boot (pre=%s, clk_rb=%s, now=%d, fin=%d)" % [str(k3_pre), str(k3.clock.is_clock_rolled_back()), k3.clock.get_effective_utc_sec(), finish_utc])
	var bp_done := k3.home.get_effective_blueprint()
	_assert(int(bp_done["footprint_w"]) == 4 and int(bp_done["floors"]) == 2, "Delivered footprint 4x3 & 2 floors persisted")
	_assert(k3.home.get_unlocked_rooms().has("upstairs_left"), "Non-main-hub 2F side room upstairs_left unlocked")
	_assert(k3.home.find_room_path("main", "upstairs_left") == ["main", "upstairs", "upstairs_left"], "Multi-hop BFS room path main -> upstairs -> upstairs_left works")
	_assert(k3._validate_cross_module_consistency().is_empty(), "Post-delivery cross-module save integrity 100% clean")
	# Player-planted flower was preserved because we shifted origin!
	_assert(k3.tile_map.placements.has("test_player_flower"), "Player-planted flower preserved untouched after shifted renovation")
	# Re-calling delivery is strictly idempotent (zero double-settlement)
	var dup_d := k3.home.renovation.check_and_deliver_construction(k3.home, k3.tile_map, k3.onboarding, k3.db, k3.clock, k3.mailbox)
	_assert(not bool(dup_d.get("delivered", false)), "Repeat delivery call strictly idempotent")

	# Test delivery site obstruction guard (zero unapproved fallback, zero redundant save writes, recovers after clearing!)
	var blk_bp := k3.home.get_effective_blueprint()
	blk_bp["footprint_w"] = 5
	blk_bp["footprint_h"] = 4
	var q_blk: Dictionary = k3.renovation_quote(blk_bp)
	var blk_orig_v := Vector2i(-1, -1)
	if not bool(q_blk.get("ok", false)) and (q_blk.get("suggested_origin", []) as Array).size() == 2:
		var sa: Array = q_blk["suggested_origin"] as Array
		blk_orig_v = Vector2i(int(sa[0]), int(sa[1]))
		q_blk = k3.renovation_quote(blk_bp, blk_orig_v)
	_assert(bool(q_blk.get("ok", false)), "Quoted 5x4 delivery obstruction guard blueprint cleanly: %s" % str(q_blk.get("errors", [])))
	if bool(q_blk.get("ok", false)):
		var blk_orig: Array = q_blk["target_origin"] as Array
		var b_ox := int(blk_orig[0]); var b_oz := int(blk_orig[1])
		var cp_blk: Dictionary = k3.renovation_create_project_op("扩建遇阻保护测试", blk_bp, Vector2i(b_ox, b_oz))
		_assert(bool(cp_blk.get("ok", false)), "Created 5x4 project for delivery obstruction guard")
		if bool(cp_blk.get("ok", false)):
			var st_mat_ok := k3.session.commit_op("system", "seed_blk_mats", func() -> Dictionary:
				for mk_b in (q_blk["materials"] as Dictionary).keys():
					k3.home.renovation.owned_building_materials[String(mk_b)] = int((q_blk["materials"] as Dictionary)[mk_b])
				return {"ok": true}
			)
			for mk_b in (q_blk["materials"] as Dictionary).keys():
				k3.renovation_deposit_materials_op(String(mk_b), int((q_blk["materials"] as Dictionary)[mk_b]))
			var st_blk: Dictionary = k3.renovation_start_construction_op(String(q_blk["quote_hash"]), false)
			_assert(bool(st_mat_ok.get("ok", false)) and bool(st_blk.get("ok", false)), "Started 5x4 project (%s)" % String(st_blk.get("reason", "ok")))
			if bool(st_blk.get("ok", false)):
				# Place player obstacle on newly expanded south-east cell (b_ox + 4, b_oz + 3)
				var obs_cx := b_ox + 4; var obs_cz := b_oz + 3
				var obs_res: Dictionary = k3.session.commit_op("player", "place_block_obs", func() -> Dictionary:
					var guard_o := 0
					while guard_o < 8:
						var ex_o := k3.tile_map.get_any_placement_at(obs_cx, obs_cz)
						if ex_o.is_empty():
							break
						k3.tile_map.remove_placement(String(ex_o.get("id", "")))
						guard_o += 1
					return {"ok": k3.tile_map.add_placement({"id": "test_block_lantern", "kind": "furniture", "item_id": "camp_lantern", "cx": obs_cx, "cz": obs_cz, "w": 1, "h": 1, "blocking": true})}
				)
				_assert(bool(obs_res.get("ok", false)), "Placed camp_lantern obstacle on newly approved 5x4 cell")
				k3.clock.sim_now_utc_override = int(k3.home.renovation.active_project["finish_utc"]) + 10
				var seq_before_blk: int = k3.session.world_revision
				var deliv_blk: Dictionary = k3.check_and_deliver_house_renovation()
				_assert(not bool(deliv_blk.get("delivered", false)) and String(deliv_blk.get("reason", "")) == "delivery_site_blocked", "Blocked expansion site halts delivery safely")
				_assert(k3.home.renovation.is_under_construction() and k3.session.world_revision == seq_before_blk, "Blocked delivery keeps project under_construction with ZERO redundant save writes")
				# Clear obstacle -> now delivers cleanly at approved 5x4 origin!
				k3.session.commit_op("player", "clear_block_obs", func() -> Dictionary:
					k3.tile_map.remove_placement("test_block_lantern")
					return {"ok": true}
				)
				var deliv_clr: Dictionary = k3.check_and_deliver_house_renovation()
				_assert(bool(deliv_clr.get("delivered", false)) and int(k3.home.get_effective_blueprint()["footprint_w"]) == 5, "Clearing obstacle allows approved 5x4 delivery cleanly")
			else:
				k3.renovation_cancel_project_op()
		else:
			_assert(false, "Skipped 5x4 delivery obstruction guard assertions because cp_blk failed")
	else:
		_assert(false, "Skipped 5x4 delivery obstruction guard assertions because q_blk failed")

	# Test UI modal: 6-draft pagination + selected draft quote parity + 2-step procurement confirmation!
	k3.ui_root.setup_renovation(k3, null)
	var modal: IsleHouseRenovationModal = k3.ui_root.renovation_modal
	modal.size = Vector2(660, 414)
	var shrink_ui_bp := BlueprintScript.default_blueprint_for_stage(1)
	var q_ui_exp: Dictionary = k3.renovation_quote(shrink_ui_bp)
	for di in range(6):
		k3.renovation_save_draft_op("", "草案%d" % di, "说明%d" % di, shrink_ui_bp)
	k3.ui_root.open_renovation("drafts")
	modal._compute_layout_and_buttons()
	modal._handle_button("select_draft", String((k3.home.renovation.drafts[1] as Dictionary)["id"]))
	modal._compute_layout_and_buttons()
	var ui_disp_cnt := (modal._quote_cache.get("displaced_furniture", []) as Array).size()
	var has_page_btn := modal._buttons.any(func(b: Dictionary) -> bool: return String(b.get("action", "")) == "draft_page")
	modal._handle_button("draft_page", 1)
	modal._compute_layout_and_buttons()
	var page2_ids: Array[String] = []
	for b in modal._buttons:
		if String(b.get("action", "")) == "select_draft":
			page2_ids.append(String(b.get("payload", "")))
	_assert(ui_disp_cnt == (q_ui_exp["displaced_furniture"] as Array).size(), "UI selected draft preview matches real displaced furniture count (%d)" % ui_disp_cnt)
	_assert(has_page_btn and page2_ids.size() >= 2, "UI drafts tab paginates so all 6+ drafts are reachable")

	# Verify 2-step UI procurement confirmation (clicking procure_begin spends 0 G; procure_confirm spends exact qty * price)
	var p_ui_bp := k3.home.get_effective_blueprint()
	p_ui_bp["rooms"]["back"] = {"width_m": 12.0, "depth_m": 9.0}
	p_ui_bp["connections"] = BlueprintScript.build_default_connections((p_ui_bp["rooms"] as Dictionary).keys())
	var cp_ui: Dictionary = k3.renovation_create_project_op("代购确认UI测试", p_ui_bp)
	_assert(bool(cp_ui.get("ok", false)), "Created project for 2-step UI procurement confirmation test: %s" % str(cp_ui.get("reason", "ok")))
	if bool(cp_ui.get("ok", false)):
		modal.open_modal("project")
		modal.size = Vector2(660, 414)
		modal._compute_layout_and_buttons()
		var w_pre_begin := k3.wallet.pocket_bells + k3.wallet.abd_bells
		modal._handle_button("procure_begin", ["wood_normal", 8])
		var w_post_begin := k3.wallet.pocket_bells + k3.wallet.abd_bells
		_assert(w_pre_begin == w_post_begin and String(modal._pending_procure.get("item_id", "")) == "wood_normal", "UI procure_begin shows qty/cost confirmation without charging G")
		modal._handle_button("procure_qty", -100) # clamps to 1
		modal._handle_button("procure_qty", 2) # qty = 3
		var expected_ui_cost: int = int(modal._pending_procure.get("qty", 0)) * int(BlueprintScript.MATERIAL_UNIT_PRICE_G["wood_normal"])
		modal._handle_button("procure_confirm", null)
		_assert((k3.wallet.pocket_bells + k3.wallet.abd_bells) == w_pre_begin - expected_ui_cost, "UI procure_confirm deducts exact confirmed qty*unit_price (%d G)" % expected_ui_cost)
		# Verify accurate loan settlement preview & zero cross-project loan toggle leakage
		var saved_loan_ui: int = k3.home.loan_balance
		k3.home.loan_balance = 0
		var fee_u: int = int(k3.home.renovation.active_project["fee_bells"])
		var min_d_u: int = int(k3.home.renovation.active_project["min_loan_down_payment"])
		var dep_u: int = mini(fee_u - 1000, min_d_u + 1500)
		if dep_u > 0:
			k3.renovation_deposit_funds_op(dep_u)
		modal._compute_layout_and_buttons()
		var has_old_30_lbl: bool = bool(modal._buttons.any(func(b: Dictionary) -> bool: return String(b.get("label", "")) == "贷款3成"))
		var sp_full: Dictionary = modal.get_start_settlement_preview()
		modal._handle_button("toggle_loan", null)
		var sp_loan: Dictionary = modal.get_start_settlement_preview()
		_assert(not has_old_30_lbl and int(sp_full.get("pay_now", -1)) == fee_u - dep_u and int(sp_full.get("borrow_amount", -1)) == 0 and int(sp_loan.get("pay_now", -1)) == 0 and int(sp_loan.get("borrow_amount", -1)) == fee_u - dep_u, "UI settlement preview matches exact pay_now & remainder borrow_amount (no misleading 贷款3成)")
		# Cancel & create a new project -> MUST NOT inherit previous project's _use_loan=true!
		k3.renovation_cancel_project_op()
		var cp_ui2: Dictionary = k3.renovation_create_project_op("新工程不沿用贷款测试", p_ui_bp)
		var sp_new: Dictionary = modal.get_start_settlement_preview()
		_assert(bool(cp_ui2.get("ok", false)) and not bool(modal._use_loan) and not bool(sp_new.get("use_loan", true)), "New project never inherits previous project's loan toggle")
		k3.renovation_cancel_project_op()
		k3.home.loan_balance = saved_loan_ui
	else:
		_assert(false, "Skipped 2-step UI procurement & loan settlement assertions because cp_ui failed")

	# Roof edge accent (镶边色) swatch row on the exterior tab: theme default + 6 independent colors
	modal.open_modal("exterior")
	modal.size = Vector2(660, 414)
	modal._compute_layout_and_buttons()
	var ra_cols: Array[String] = []
	for b in modal._buttons:
		if String(b.get("action", "")) == "set_roof_alt_color":
			ra_cols.append(String(b.get("payload", "")))
	_assert(ra_cols.size() == 7 and ra_cols.has("") and ra_cols.has("slate_blue"), "Exterior tab exposes 镶边色 swatch row (theme default + 6 colors)")
	modal._handle_button("set_roof_alt_color", "slate_blue")
	modal._compute_layout_and_buttons()
	var ra_q: Dictionary = modal._quote_cache
	var ra_diffs: Array = (ra_q.get("diff", {}) as Dictionary).get("cosmetic_diffs", []) as Array
	var ra_spec: Dictionary = (BlueprintScript.build_outdoor_render_plan(modal._get_preview_blueprint())["b_spec"] as Dictionary)
	_assert(String(((modal._working_bp["exterior"] as Dictionary).get("roof_alt_color", ""))) == "slate_blue" and String(ra_spec.get("roof_alt_ramp", "")) == "roof_slate_blue" and ra_diffs.has("roof_alt_color"), "Clicking a 镶边色 swatch recolours the roof edge in the live 3D preview & quote")
	modal._handle_button("set_roof_alt_color", "")
	modal._compute_layout_and_buttons()
	var ra_diffs2: Array = (modal._quote_cache.get("diff", {}) as Dictionary).get("cosmetic_diffs", []) as Array
	_assert(String(((modal._working_bp["exterior"] as Dictionary).get("roof_alt_color", ""))) == "" and not ra_diffs2.has("roof_alt_color"), "Picking 主题 restores the theme's built-in roof edge accent")
	modal.close_modal()

	# Verify unified IsleHomeModal 'upgrade' tab has no legacy linear 98k/满级 copy and routes to Renovation Studio
	var hm_ui: IsleHomeModal = k3.ui_root.home_modal
	hm_ui.size = Vector2(660, 414)
	k3.ui_root.open_home("upgrade")
	hm_ui._compute_layout()
	var has_open_renov_cta: bool = hm_ui._cta_rect.has_area() and hm_ui._storage_upg_rect.has_area()
	var has_legacy_roof_btn: bool = not hm_ui._roof_rects.is_empty()
	_assert(has_open_renov_cta and not has_legacy_roof_btn, "IsleHomeModal unified '改建' tab opens Renovation Studio and removed free roof bypass")
	hm_ui.close_modal()

	# Independent personal storage upgrade works EVEN WITH unpaid loan & stage == 1!
	_assert(k3.home.loan_balance > 0 and k3.home.stage == 1, "Confirming stage 1 + unpaid loan before independent storage & full-pay checks")
	var cap_before := k3.home.get_storage_capacity()
	var st_upg: Dictionary = k3.renovation_upgrade_storage_op()
	_assert(bool(st_upg.get("ok", false)) and k3.home.get_storage_capacity() > cap_before, "Independent personal storage expansion succeeds even at stage 1 with unpaid loan (%d -> %d)" % [cap_before, k3.home.get_storage_capacity()])

	# Test furniture protection into FREE temp_escrow_items + active bed reconciliation (removed bed wakes sleeper; unaffected bed preserved!)
	# Place a bed + special lamp in upstairs_left AND a preserved bed in main; put hero to sleep in upstairs_left bed!
	var bed_seed: Dictionary = k3.session.commit_op("system", "seed_beds_and_lamp", func() -> Dictionary:
		k3.pockets.add_item("furn_desk_lamp", 1, -1, "brass_antique", {"gift_from": "mom", "locked": true})
		k3.pockets.add_item("furn_hay_bed", 1)
		k3.pockets.add_item("furn_hay_bed", 1)
		var find_sl := func(iid: String) -> int:
			for i in range(k3.pockets.slots.size()):
				var sd := k3.pockets.get_slot(i)
				if String(sd.get("id", "")) == iid:
					return i
			return -1
		var pr_l := k3.home.apply_interior_op({"kind": "place", "room_id": "upstairs_left", "source": "pocket", "source_idx": int(find_sl.call("furn_desk_lamp")), "x2": 4, "z2": 2, "rot": 0}, k3.pockets, k3.db)
		if bool(pr_l.get("ok", false)):
			k3.home.set_lamp_state("upstairs_left", String((pr_l["placed"] as Dictionary)["uid"]), false)
		var pr_b1 := k3.home.apply_interior_op({"kind": "place", "room_id": "upstairs_left", "source": "pocket", "source_idx": int(find_sl.call("furn_hay_bed")), "x2": -2, "z2": -2, "rot": 0}, k3.pockets, k3.db)
		var pr_b2 := k3.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": int(find_sl.call("furn_hay_bed")), "x2": 6, "z2": 2, "rot": 0}, k3.pockets, k3.db)
		var u1 := String((pr_b1.get("placed", {}) as Dictionary).get("uid", ""))
		var u2 := String((pr_b2.get("placed", {}) as Dictionary).get("uid", ""))
		# Put hero sleeping in upstairs_left bed via real change_rest API!
		k3.villagers.life.change_rest(k3, "sleep", true, {"room": "upstairs_left", "uid": u1, "slot": 0})
		k3._indoor_seated = true
		k3._indoor_seat_room = "upstairs_left"
		k3._indoor_seat_uid = u1
		return {"ok": bool(pr_l.get("ok", false)) and bool(pr_b1.get("ok", false)) and bool(pr_b2.get("ok", false)), "u1": u1, "u2": u2, "pr_l": pr_l, "pr_b1": pr_b1, "pr_b2": pr_b2}
	)
	_assert(bool(bed_seed.get("ok", false)), "Seeded lamp + active sleeping bed in upstairs_left and backup bed in main: %s" % str(bed_seed))
	var main_bed_uid := String(bed_seed.get("u2", ""))
	# Ensure test wallet has ample funds after earlier 5x4 & storage tests
	k3.session.commit_op("system", "topup_wallet_for_full_pay_test", func() -> Dictionary:
		k3.wallet.credit_bells(200000, true)
		return {"ok": true}
	)
	var shrink_bp := k3.home.get_effective_blueprint()
	(shrink_bp["rooms"] as Dictionary).erase("upstairs_left")
	shrink_bp["connections"] = BlueprintScript.build_default_connections((shrink_bp["rooms"] as Dictionary).keys())
	var cp3: Dictionary = k3.renovation_create_project_op("拆除二楼左室", shrink_bp)
	_assert(bool(cp3.get("ok", false)), "Created 2nd project while loan still unpaid (%s)" % String(cp3.get("reason", "ok")))
	var h3 := String(k3.home.renovation.active_project["quote_hash"])
	# Deposit any required materials for cp3
	var req3: Dictionary = (k3.home.renovation.active_project["required_materials"] as Dictionary).duplicate(true)
	if not req3.is_empty():
		k3.session.commit_op("system", "seed_cp3_mats", func() -> Dictionary:
			for mk3 in req3.keys():
				k3.home.renovation.owned_building_materials[String(mk3)] = int(req3[mk3])
			return {"ok": true}
		)
		for mk3 in req3.keys():
			k3.renovation_deposit_materials_op(String(mk3), int(req3[mk3]))
	# Trying 2nd LOAN while loan unpaid MUST fail!
	var loan2_fail: Dictionary = k3.renovation_start_construction_op(h3, true)
	_assert(not bool(loan2_fail.get("ok", false)) and String(loan2_fail.get("reason", "")) == "existing_loan_unpaid", "Second simultaneous loan strictly rejected")
	# Full-payment project while loan unpaid MUST SUCCEED!
	var full_ok: Dictionary = k3.renovation_start_construction_op(h3, false)
	_assert(bool(full_ok.get("ok", false)), "Full-payment structural renovation succeeds even while loan unpaid (%s)" % String(full_ok.get("reason", "ok")))
	# Deliver 2nd project & check free temp escrow preservation + active sleeper wakeup!
	var t_d3 := int(k3.home.renovation.active_project["finish_utc"]) + 10
	k3.clock.sim_now_utc_override = t_d3
	var d3: Dictionary = k3.check_and_deliver_house_renovation()
	_assert(bool(d3.get("delivered", false)) and int(d3.get("displaced_count", 0)) == 2, "Removed room furniture moved to free temp escrow (count=2: lamp + bed)")
	_assert(k3.villagers.life.mode == "awake" and k3.villagers.life.bed.is_empty() and not k3._indoor_seated, "Removing occupied bed wakes sleeper & clears dangling bed/seat refs")
	var found_lamp_esc := false
	for esc_v in k3.home.renovation.temp_escrow_items:
		var esc_item := esc_v as Dictionary
		if String(esc_item.get("id", "")) == "furn_desk_lamp":
			var esc_meta: Dictionary = esc_item.get("meta", {}) as Dictionary
			found_lamp_esc = String(esc_item.get("variant", "")) == "brass_antique" and String(esc_meta.get("gift_from", "")) == "mom" and bool(esc_meta.get("lamp_on", true)) == false
	_assert(found_lamp_esc, "Temp escrow preserves exact variant, gift_from meta, and lamp_on=false switch!")
	var wd_esc: Dictionary = k3.renovation_withdraw_escrow_op(0, true)
	_assert(bool(wd_esc.get("ok", false)) and k3.home.renovation.temp_escrow_items.size() == 1, "Temp escrow item withdraws cleanly into storage")

	# Verify UNAFFECTED active bed in main is PRESERVED across a cosmetic/other-room structural renovation!
	k3.session.commit_op("system", "sleep_main_bed", func() -> Dictionary:
		k3.villagers.life.change_rest(k3, "sleep", true, {"room": "main", "uid": main_bed_uid, "slot": 0})
		k3._indoor_seated = true
		k3._indoor_seat_room = "main"
		k3._indoor_seat_uid = main_bed_uid
		return {"ok": true}
	)
	var add_back_bp := k3.home.get_effective_blueprint()
	add_back_bp["rooms"]["back"] = {"width_m": 12.0, "depth_m": 9.0}
	add_back_bp["connections"] = BlueprintScript.build_default_connections((add_back_bp["rooms"] as Dictionary).keys())
	var cp4: Dictionary = k3.renovation_create_project_op("保留主厅床铺加后室", add_back_bp)
	_assert(bool(cp4.get("ok", false)), "Created project for unaffected-bed preservation check: %s" % str(cp4.get("reason", "ok")))
	if bool(cp4.get("ok", false)):
		var q4 := k3.home.renovation.active_project
		k3.session.commit_op("system", "seed_cp4_mats", func() -> Dictionary:
			for mk4 in (q4["required_materials"] as Dictionary).keys():
				k3.home.renovation.owned_building_materials[String(mk4)] = int((q4["required_materials"] as Dictionary)[mk4])
			return {"ok": true}
		)
		for mk4 in (q4["required_materials"] as Dictionary).keys():
			k3.renovation_deposit_materials_op(String(mk4), int((q4["required_materials"] as Dictionary)[mk4]))
		var st4: Dictionary = k3.renovation_start_construction_op(String(q4["quote_hash"]), false)
		_assert(bool(st4.get("ok", false)), "Started project for unaffected-bed preservation check: %s" % str(st4.get("reason", "ok")))
		if bool(st4.get("ok", false)):
			k3.clock.sim_now_utc_override = int(k3.home.renovation.active_project["finish_utc"]) + 10
			var d4: Dictionary = k3.check_and_deliver_house_renovation()
			_assert(bool(d4.get("delivered", false)) and k3.villagers.life.mode == "sleep" and String(k3.villagers.life.bed.get("uid", "")) == main_bed_uid and k3._indoor_seated, "Unaffected active bed & sleeper in main room preserved across unrelated room renovation")
			# Wake back up cleanly for remaining checks
			k3.session.commit_op("system", "wake_after_test", func() -> Dictionary:
				k3.villagers.life.change_rest(k3, "awake")
				k3._indoor_seated = false; k3._indoor_seat_room = ""; k3._indoor_seat_uid = ""
				return {"ok": true}
			)
		else:
			_assert(false, "Skipped unaffected-bed preservation delivery assertion because st4 failed")
	else:
		_assert(false, "Skipped unaffected-bed preservation assertions because cp4 failed")

	# [9/9] Gateway Verbs (preview_renovation / propose_renovation + request_id replay / observe)
	print("[9/9] Gateway Verbs, Replay Idempotency & Observe Snapshot")
	var gw_obs: Dictionary = k3.resident_gateway._handle_observe("clover")
	var ren_obs: Dictionary = (gw_obs.get("isle", {}) as Dictionary).get("renovation", {}) as Dictionary
	_assert(not ren_obs.is_empty() and ren_obs.has("current_blueprint") and ren_obs.has("footprint_tiers") and ren_obs.has("style_families"), "Gateway observe exposes live renovation state & options")
	var gw_prev: Dictionary = k3.resident_gateway._household_verb("clover", "preview_renovation", {"style_family": "coastal", "count": 2})
	_assert(bool(gw_prev.get("ok", false)) and (gw_prev.get("proposals", []) as Array).size() == 2, "Gateway preview_renovation generates coastal proposals read-only")
	var draft_cnt_before := k3.home.renovation.drafts.size()
	var prop_bp := k3.home.get_effective_blueprint()
	prop_bp["rooms"]["right"] = {"width_m": 12.0, "depth_m": 9.0}
	prop_bp["connections"] = BlueprintScript.build_default_connections((prop_bp["rooms"] as Dictionary).keys())
	var req_ctx := {"request_id": "req_renov_replay_001", "actor": "clover"}
	var gw_prop1: Dictionary = k3.resident_gateway._household_verb("clover", "propose_renovation", {"blueprint": prop_bp, "title": "右室花房", "note": "想种室内盆栽", "__req_ctx": req_ctx})
	var gw_prop2: Dictionary = k3.resident_gateway._household_verb("clover", "propose_renovation", {"blueprint": prop_bp, "title": "右室花房", "note": "想种室内盆栽", "__req_ctx": req_ctx})
	_assert(bool(gw_prop1.get("ok", false)) and bool(gw_prop2.get("ok", false)) and k3.home.renovation.drafts.size() == draft_cnt_before + 1, "Gateway propose_renovation is request_id replay-idempotent (no duplicate draft: p1=%s p2=%s)" % [str(gw_prop1.get("reason", "ok")), str(gw_prop2.get("reason", "ok"))])

	_teardown_kernel(k3)
