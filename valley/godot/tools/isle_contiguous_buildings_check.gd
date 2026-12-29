extends SceneTree
## Comprehensive isolated headless verification suite for MaiValley Contiguous Building System:
##   - Phase 4 multi-home forward-compatible signatures & personal yard Manhattan partitioning
##   - Approach 1: anisotropic setbacks, road-cell friendliness, side-door mutual exclusion & -28.5° N/S terracing
##   - Approach 1 + 2: shared stone street plinth, eave-seam shrub joiner, prop micro-insets,
##     all-8 roof party-wall clipping (zero lot overflow) & localized neighbor 3D hot-refresh
##   - Renovation modal rowhouse toggle & zero text truncation (660x414 + compact 440x276)
##   - Approach 3: furn_arcade_breezeway recipe, compound arch collision, IsleTileNav A* pass-through
##     & IsleYardActions shared-street anti-blocking guard.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleHouseRenovationScript = preload("res://scripts/isle/facilities/isle_house_renovation.gd")
const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IslePersonalYardScript = preload("res://scripts/isle/world/isle_personal_yard.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleLandscapeScript = preload("res://scripts/isle/world/isle_landscape.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleYardActionsScript = preload("res://scripts/isle/agents/isle_yard_actions.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleVoxelBlocksScript = preload("res://scripts/isle/world/isle_voxel_blocks.gd")
const IsleHomeSnapshotScript = preload("res://scripts/isle/social/isle_home_snapshot.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleUiRootScript = preload("res://scripts/isle/ui/isle_ui_root.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

var _passed: int = 0
var _failed: int = 0
var _tmp_root: String = ""


func _assert(cond: bool, msg: String, detail: Variant = null) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % msg)
	else:
		_failed += 1
		var suffix := "" if detail == null else (" | detail=%s" % str(detail))
		push_error("  [FAIL] %s%s" % [msg, suffix])
		print("  [FAIL] %s%s" % [msg, suffix])


func _remove_dir_recursive(abs_path: String) -> void:
	if abs_path.is_empty() or not DirAccess.dir_exists_absolute(abs_path):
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


func _make_flat_tm(level: int = 1) -> IsleTileMapScript:
	var tm := IsleTileMapScript.new()
	tm.ground_arr.fill(IsleTileMapScript.Ground.GRASS)
	tm.height_arr.fill(level)
	return tm


func _measure_mesh_x_bounds(root_node: Node3D) -> Vector2:
	var min_x := INF
	var max_x := -INF
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				var rel_xf := _relative_transform(mi, root_node)
				for s in range(mi.mesh.get_surface_count()):
					var arrs := mi.mesh.surface_get_arrays(s)
					if arrs.is_empty():
						continue
					var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
					for v in verts:
						var p := rel_xf * v
						if p.x < min_x:
							min_x = p.x
						if p.x > max_x:
							max_x = p.x
		for ch in cur.get_children():
			stack.append(ch)
	return Vector2(min_x, max_x)


func _relative_transform(node: Node3D, ancestor: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_tmp_root = OS.get_user_data_dir().path_join("tmp_contiguous_bldg_check_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_tmp_root)
	print("=== MaiValley Contiguous Building System Check (isolated: %s) ===" % _tmp_root)

	_test_phase4_multi_home_and_yard_partition()
	_test_anisotropic_setbacks_and_terracing()
	_test_party_wall_geometry_all_roofs()
	_test_world_props_plinth_seam_and_hot_refresh()
	_test_breezeway_recipe_collision_and_nav()
	await _test_modal_ui_and_yard_actions_guard()
	await _test_street_rowhouse_remodel_and_signboards()
	await _test_indoor_party_wall_alignment_and_alcoves()

	_remove_dir_recursive(_tmp_root)
	print("=== Contiguous Building Check Done: passed=%d failed=%d ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_phase4_multi_home_and_yard_partition() -> void:
	print("[1/6] Phase 4 Multi-Home Forward Compatibility & Yard Manhattan Partitioning")
	var tm := _make_flat_tm(1)
	tm.add_placement({"id": "ph_clover", "kind": "player_house", "home_id": "home_clover", "cx": 20, "cz": 20, "w": 3, "h": 3, "blocking": true})
	tm.add_placement({"id": "ph_alpha", "kind": "player_house", "cx": 26, "cz": 20, "w": 3, "h": 3, "blocking": true})
	tm.add_placement({"id": "ph_beta", "kind": "player_house", "home_id": "home_beta", "cx": 32, "cz": 20, "w": 3, "h": 3, "blocking": true})
	tm.add_placement({"id": "vc_partner", "kind": "villager_house", "villager_id": "starter_uchi", "cx": 23, "cz": 20, "w": 3, "h": 3, "blocking": true})

	# extract_building_rects with exclude_placement_id excludes ONLY that placement
	var rects_ex_clover := IsleBuildingSitesScript.extract_building_rects(tm, false, "ph_clover")
	_assert(rects_ex_clover.size() == 3, "extract_building_rects(exclude_placement_id) excludes only target house (got %d)" % rects_ex_clover.size())
	var rects_ex_all_player := IsleBuildingSitesScript.extract_building_rects(tm, true, "")
	_assert(rects_ex_all_player.size() == 1, "extract_building_rects(exclude_player_home=true) retains legacy semantics (got %d)" % rects_ex_all_player.size())
	var entries := IsleBuildingSitesScript.extract_building_entries(tm, false, "ph_alpha")
	var has_keys := entries.size() == 3 and entries[0].has("id") and entries[0].has("kind") and entries[0].has("rect") and entries[0].has("cx") and entries[0].has("cz") and entries[0].has("w") and entries[0].has("h")
	_assert(has_keys, "extract_building_entries exposes full id/kind/rect/cx/cz/w/h metadata")

	# HomesStore find_home_id_by_placement + IslePersonalYard multi-home Manhattan partition
	var store := IsleHomesStoreScript.new()
	store.reset_fresh(0)
	store.set_home_placement("home_clover", "ph_clover")
	store.ensure_home("home_alpha", "player_home", "ph_alpha")
	store.ensure_home("home_beta", "player_home", "ph_beta")
	_assert(store.find_home_id_by_placement("ph_alpha") == "home_alpha", "IsleHomesStore.find_home_id_by_placement resolves ph_alpha")

	# Place 4 homes on a horizontal row with overlapping yards:
	#   hero (home_clover): x=20..22, door=(21,23)
	#   partner:            x=26..28, door=(27,23)  -> equidistant x=24 ties hero vs partner => hero wins!
	#   home_alpha:         x=32..34, door=(33,23)  -> equidistant x=30 ties partner vs home_alpha => partner wins!
	#   home_beta:          x=38..40, door=(39,23)  -> equidistant x=36 ties home_alpha vs home_beta => home_alpha wins!
	var tm2 := _make_flat_tm(1)
	tm2.add_placement({"id": "ph_clover", "kind": "player_house", "home_id": "home_clover", "cx": 20, "cz": 20, "w": 3, "h": 3, "blocking": true})
	tm2.add_placement({"id": "vhouse_starter_uchi", "kind": "villager_house", "villager_id": "starter_uchi", "cx": 26, "cz": 20, "w": 3, "h": 3, "blocking": true})
	tm2.add_placement({"id": "ph_alpha", "kind": "player_house", "cx": 32, "cz": 20, "w": 3, "h": 3, "blocking": true})
	tm2.add_placement({"id": "ph_beta", "kind": "player_house", "home_id": "home_beta", "cx": 38, "cz": 20, "w": 3, "h": 3, "blocking": true})

	var yards := IslePersonalYardScript.derive(tm2, store)
	_assert(yards.has("hero") and yards.has("partner") and yards.has("home_alpha") and yards.has("home_beta"), "IslePersonalYard.derive supports hero + partner + multiple player homes", yards.keys())
	var tie_hp := Vector2i(24, 21)
	var tie_pa := Vector2i(30, 21)
	var tie_ab := Vector2i(36, 21)
	_assert(yards["hero"]["cells"].has(tie_hp) and not yards["partner"]["cells"].has(tie_hp), "equidistant tie hero > partner")
	_assert(yards["partner"]["cells"].has(tie_pa) and not yards["home_alpha"]["cells"].has(tie_pa), "equidistant tie partner > home_alpha")
	_assert(yards["home_alpha"]["cells"].has(tie_ab) and not yards["home_beta"]["cells"].has(tie_ab), "equidistant tie home_alpha > home_beta (lexicographical)")
	# Verify strict Manhattan proximity (x=35 is dist 2+2=4 to home_alpha door (33,23) vs dist 4+2=6 to home_beta door (39,23);
	# x=37 is dist 4+2=6 to home_alpha vs dist 2+2=4 to home_beta)
	_assert(yards["home_beta"]["cells"].has(Vector2i(37, 21)) and not yards["home_alpha"]["cells"].has(Vector2i(37, 21)), "strict Manhattan proximity assigns cell (37,21) to home_beta")


func _test_anisotropic_setbacks_and_terracing() -> void:
	print("[2/6] Anisotropic Setbacks, Road Friendliness, Side-Door Exclusion & -28.5° N/S Terracing")
	var tm := _make_flat_tm(1)
	var db := IsleContentDBScript.new()
	db.load_all()
	var vil := IsleVillagersScript.new()

	var bp_west := IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	tm.add_placement({
		"id": "house_west",
		"kind": "player_house",
		"cx": 20,
		"cz": 20,
		"w": 3,
		"h": 3,
		"blocking": true,
		"blueprint": bp_west,
	})

	# 1. E/W 0-tile flush & 1-tile Z-stagger between two player houses
	var bp_east := IsleHouseBlueprintScript.default_blueprint_for_stage(1, "cobalt_blue")
	var chk_flush := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 23, 20, 23, 20, 3, 3, 3, 3, true, bp_east, "house_east")
	_assert(bool(chk_flush.get("ok", false)), "two player_houses allow E/W 0-tile flush placement", chk_flush)
	var chk_stagger := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 23, 21, 23, 21, 3, 3, 3, 3, true, bp_east, "house_east")
	_assert(bool(chk_stagger.get("ok", false)), "two player_houses allow E/W 0-tile flush with 1-tile Z-stagger", chk_stagger)

	# 2. Player house vs grass 3x3 partner cabin E/W 0-tile flush & 1-tile Z-stagger
	var cab_flush := vil.can_place_partner_cabin_at(tm, 23, 20)
	_assert(bool(cab_flush.get("ok", false)), "grass 3x3 partner cabin allows E/W 0-tile flush next to player_house", cab_flush)
	var cab_stagger := vil.can_place_partner_cabin_at(tm, 23, 21)
	_assert(bool(cab_stagger.get("ok", false)), "grass 3x3 partner cabin allows E/W 0-tile flush with 1-tile Z-stagger", cab_stagger)

	# 3. Bidirectional south porch 1-tile protection
	var chk_block_nb_porch := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 20, 23, 20, 23, 3, 3, 3, 3, true, bp_east, "house_south")
	_assert(not bool(chk_block_nb_porch.get("ok", false)) and String((chk_block_nb_porch["conflicts"] as Array)[0].get("label", "")).contains("门前通道"), "rejects blocking neighbor south porch", chk_block_nb_porch)
	var chk_own_porch_blocked := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 20, 17, 20, 17, 3, 3, 3, 3, true, bp_east, "house_north")
	_assert(not bool(chk_own_porch_blocked.get("ok", false)) and String((chk_own_porch_blocked["conflicts"] as Array)[0].get("label", "")).contains("门前通道"), "rejects own south porch blocked by neighbor", chk_own_porch_blocked)

	# 4. Road-cell friendliness vs starter site preference
	for x in range(30, 36):
		for z in range(20, 25):
			tm.set_path(x, z, IsleTileMapScript.PathKind.STONE)
	_assert(IsleOnboardingScript.can_pitch_tent_at(tm, 30, 20), "manual tent placement allowed on paved grass road")
	_assert(bool(IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 30, 20, 30, 20, 3, 3, 3, 3, true, bp_east, "road_house").get("ok", false)), "manual house placement allowed on paved grass road")
	_assert(bool(vil.can_place_partner_cabin_at(tm, 30, 20).get("ok", false)), "grass partner cabin allowed on paved grass road")

	var tm_start := _make_flat_tm(1)
	# Pave the entire island EXCEPT a clean unpaved 5x5 patch well clear of the plaza at (42..46, 42..46)
	tm_start.path_arr.fill(IsleTileMapScript.PathKind.STONE)
	for x in range(42, 47):
		for z in range(42, 47):
			tm_start.set_path(x, z, IsleTileMapScript.PathKind.NONE)
	var start_c := IsleOnboardingScript.find_starter_site(tm_start)
	_assert(tm_start.get_path(start_c.x, start_c.y) == IsleTileMapScript.PathKind.NONE, "find_starter_site still prefers unpaved PathKind.NONE grass", start_c)

	# 5. Bidirectional garden_door mutual exclusion
	var bp_west_gdoor := IsleHouseBlueprintScript.default_blueprint_for_stage(6, "terracotta")
	bp_west_gdoor["footprint_w"] = 3
	bp_west_gdoor["footprint_h"] = 3
	(bp_west_gdoor["rooms"] as Dictionary)["right"] = {"garden_door": true}
	var p_west := (tm.placements["house_west"] as Dictionary).duplicate(true)
	p_west["blueprint"] = bp_west_gdoor
	tm.update_placement("house_west", p_west)

	var chk_block_nb_sdoor := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 23, 20, 23, 20, 3, 3, 3, 3, true, bp_east, "house_east")
	_assert(not bool(chk_block_nb_sdoor.get("ok", false)) and String((chk_block_nb_sdoor["conflicts"] as Array)[0].get("label", "")).contains("邻屋侧院门"), "blocks 0-tile flush against neighbor open garden_door", chk_block_nb_sdoor)
	# [P1-1] New tent / second house site check (cur_cx=-1, exclude_placement_id="") MUST NOT ignore existing player_house!
	_assert(not IsleOnboardingScript.can_pitch_tent_at(tm, 20, 23), "[P1-1] can_pitch_tent_at rejects south porch of existing player_house")
	_assert(not IsleOnboardingScript.can_pitch_tent_at(tm, 23, 20), "[P1-1] can_pitch_tent_at rejects 0-tile flush against existing player_house right garden_door")
	var chk_new_porch := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 20, 23, -1, -1, 0, 0, 3, 3, false)
	var chk_new_sdoor := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 23, 20, -1, -1, 0, 0, 3, 3, false)
	_assert(not bool(chk_new_porch.get("ok", false)) and not bool(chk_new_sdoor.get("ok", false)), "[P1-1] new-home check (cur_cx=-1, exclude='') enforces porch & side-door against existing player_house", [chk_new_porch, chk_new_sdoor])
	_assert(IsleOnboardingScript.can_pitch_tent_at(tm, 24, 20), "[P1-1] can_pitch_tent_at allows 1-tile alley next to existing player_house right garden_door")
	var cab_block_sdoor := vil.can_place_partner_cabin_at(tm, 23, 20)
	_assert(not bool(cab_block_sdoor.get("ok", false)) and String(cab_block_sdoor.get("reason", "")) == "neighbor_side_door_blocked", "partner cabin blocked at 0-tile flush against neighbor garden_door", cab_block_sdoor)
	var chk_alley_1 := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 24, 20, 24, 20, 3, 3, 3, 3, true, bp_east, "house_east")
	_assert(bool(chk_alley_1.get("ok", false)), "leaving 1-tile alley next to neighbor garden_door passes", chk_alley_1)

	# Restore west without garden_door; now test target's own left garden_door
	p_west["blueprint"] = bp_west
	tm.update_placement("house_west", p_west)
	var bp_east_ldoor := IsleHouseBlueprintScript.default_blueprint_for_stage(6, "cobalt_blue")
	bp_east_ldoor["footprint_w"] = 3
	bp_east_ldoor["footprint_h"] = 3
	(bp_east_ldoor["rooms"] as Dictionary)["left"] = {"garden_door": true}
	var chk_own_sdoor := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 23, 20, 23, 20, 3, 3, 3, 3, true, bp_east_ldoor, "house_east")
	_assert(not bool(chk_own_sdoor.get("ok", false)) and String((chk_own_sdoor["conflicts"] as Array)[0].get("label", "")).contains("侧院门需预留"), "own open left garden_door blocks 0-tile flush against west neighbor", chk_own_sdoor)
	var chk_own_sdoor_alley := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, 24, 20, 24, 20, 3, 3, 3, 3, true, bp_east_ldoor, "house_east")
	_assert(bool(chk_own_sdoor_alley.get("ok", false)), "own open left garden_door passes with 1-tile alley", chk_own_sdoor_alley)

	# Connected rowhouse_join=true forbids enabling garden_door or matching side wing on connected side
	# Use a 4x3 house (stage 6 unlocks left_l/right_l wings at footprint_w >= 4)
	var bp_east_join := IsleHouseBlueprintScript.default_blueprint_for_stage(6, "cobalt_blue")
	bp_east_join["footprint_w"] = 4
	bp_east_join["footprint_h"] = 3
	bp_east_join["floors"] = 2
	bp_east_join["rooms"] = {"main": {}, "left": {}, "upstairs": {}}
	(bp_east_join["exterior"] as Dictionary)["rowhouse_join"] = true
	bp_east_join = IsleHouseBlueprintScript.normalize_blueprint(bp_east_join)
	tm.add_placement({
		"id": "house_east",
		"kind": "player_house",
		"cx": 23,
		"cz": 20,
		"w": 4,
		"h": 3,
		"blocking": true,
		"blueprint": bp_east_join,
	})
	var bp_bad_gdoor := bp_east_join.duplicate(true)
	(bp_bad_gdoor["rooms"] as Dictionary)["left"] = {"garden_door": true}
	var q_bad_gdoor := IsleHouseBlueprintScript.validate_and_quote(bp_east_join, bp_bad_gdoor, 1, {}, tm, Vector2i(23, 20), 4, 3, db, Vector2i(23, 20), "house_east")
	_assert(not bool(q_bad_gdoor.get("ok", false)) and (q_bad_gdoor["errors"] as Array).has("rowhouse_party_wall_conflict"), "validate_and_quote rejects garden_door on connected party-wall side", q_bad_gdoor)
	var bp_bad_wing := bp_east_join.duplicate(true)
	(bp_bad_wing["exterior"] as Dictionary)["wing_mode"] = "left_l"
	var q_bad_wing := IsleHouseBlueprintScript.validate_and_quote(bp_east_join, bp_bad_wing, 1, {}, tm, Vector2i(23, 20), 4, 3, db, Vector2i(23, 20), "house_east")
	_assert(not bool(q_bad_wing.get("ok", false)) and (q_bad_wing["errors"] as Array).has("rowhouse_party_wall_conflict"), "validate_and_quote rejects left_l wing protruding into connected party-wall side", q_bad_wing)
	# Also verify apply_cosmetic enforces validation when switching rowhouse_join=true on a house that already has left_l wing!
	var tm_cos := _make_flat_tm(1)
	tm_cos.add_placement({"id": "nb_west", "kind": "villager_house", "cx": 20, "cz": 20, "w": 3, "h": 3, "blocking": true})
	var home_c := IsleHomeScript.new()
	home_c.stage = 6
	var bp_with_wing := bp_east_join.duplicate(true)
	(bp_with_wing["exterior"] as Dictionary)["wing_mode"] = "left_l"
	(bp_with_wing["exterior"] as Dictionary)["rowhouse_join"] = false
	home_c.renovation.current_blueprint = bp_with_wing
	home_c.renovation.blueprint_rev = 1
	tm_cos.add_placement({"id": "player_house", "kind": "player_house", "cx": 23, "cz": 20, "w": 4, "h": 3, "blocking": true, "blueprint": bp_with_wing})
	var wallet := IsleWalletScript.new()
	wallet.credit_bells(50000)
	var onb := IsleOnboardingScript.new()
	var bp_cos_bad := bp_with_wing.duplicate(true)
	(bp_cos_bad["exterior"] as Dictionary)["rowhouse_join"] = true
	var res_cos := home_c.renovation.apply_cosmetic("player", bp_cos_bad, home_c, wallet, tm_cos, onb, db)
	_assert(not bool(res_cos.get("ok", false)) and String(res_cos.get("reason", "")) == "blueprint_invalid", "apply_cosmetic blocks enabling rowhouse_join when left_l wing conflicts with party wall", res_cos)
	tm.remove_placement("house_east")

	# 6. [P1-3] -28.5° N/S 6-tier front_floors (1F/2F) x elevation diff (dlv = 0/1/2) sightline matrix!
	# house_west is front-row at cx=20..22, cz=26..28 (L1). Back-row placed north at cz_back = 26 - 3 - gap_z = 23 - gap_z.
	var tm_ns := _make_flat_tm(1)
	var bp_front_1f := IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	var bp_front_2f := IsleHouseBlueprintScript.default_blueprint_for_stage(6, "slate_blue")
	bp_front_2f["footprint_w"] = 3
	bp_front_2f["footprint_h"] = 3
	bp_front_2f["floors"] = 2
	bp_front_2f["rooms"] = {"main": {}, "upstairs": {}}
	bp_front_2f = IsleHouseBlueprintScript.normalize_blueprint(bp_front_2f)
	tm_ns.add_placement({"id": "front_h", "kind": "player_house", "cx": 20, "cz": 26, "w": 3, "h": 3, "blocking": true, "blueprint": bp_front_1f})

	var ns_matrix := [
		{"dlv": 0, "floors": 1, "min_gap": 3},
		{"dlv": 0, "floors": 2, "min_gap": 4},
		{"dlv": 1, "floors": 1, "min_gap": 2},
		{"dlv": 1, "floors": 2, "min_gap": 3},
		{"dlv": 2, "floors": 1, "min_gap": 1},
		{"dlv": 2, "floors": 2, "min_gap": 2},
	]
	for mc in ns_matrix:
		var dlv := int(mc["dlv"])
		var fl := int(mc["floors"])
		var mg := int(mc["min_gap"])
		var pf := (tm_ns.placements["front_h"] as Dictionary).duplicate(true)
		pf["blueprint"] = bp_front_1f if fl == 1 else bp_front_2f
		tm_ns.update_placement("front_h", pf)
		# Set back-row terrace [cz=14..25] to elevation 1 + dlv (front row at cz=26..28 stays L1!)
		for x in range(18, 25):
			for z in range(14, 26):
				tm_ns.set_height(x, z, 1 + dlv)
		var cz_ok := 23 - mg
		var chk_pass := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm_ns, 20, cz_ok, -1, -1, 0, 0, 3, 3, true, bp_east, "back_h")
		_assert(bool(chk_pass.get("ok", false)), "[P1-3] N/S dlv=%d front=%dF allows gap_z=%d" % [dlv, fl, mg], chk_pass)
		if mg > 1:
			var cz_bad := 23 - (mg - 1)
			var chk_fail := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm_ns, 20, cz_bad, -1, -1, 0, 0, 3, 3, true, bp_east, "back_h")
			var lbl_bad := String(((chk_fail.get("conflicts", []) as Array)[0] as Dictionary).get("label", "")) if not (chk_fail.get("conflicts", []) as Array).is_empty() else ""
			_assert(not bool(chk_fail.get("ok", false)) and lbl_bad.contains("留 %d 格街巷" % mg), "[P1-3] N/S dlv=%d front=%dF rejects gap_z=%d (needs %d)" % [dlv, fl, mg - 1, mg], chk_fail)
		else:
			# dlv=2, 1F: gap_z=0 is still blocked by south porch protection!
			var chk_porch0 := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm_ns, 20, 23, -1, -1, 0, 0, 3, 3, true, bp_east, "back_h")
			_assert(not bool(chk_porch0.get("ok", false)), "[P1-3] N/S dlv=2 front=1F still blocks gap_z=0 south porch", chk_porch0)

	# Verify partner cabin enforces the same tiered terrace rules (dlv=1/1F -> gap_z=1 rejected, gap_z=2 allowed; dlv=2/1F -> gap_z=1 allowed)
	var pf1 := (tm_ns.placements["front_h"] as Dictionary).duplicate(true)
	pf1["blueprint"] = bp_front_1f
	tm_ns.update_placement("front_h", pf1)
	for x in range(18, 25):
		for z in range(14, 26):
			tm_ns.set_height(x, z, 2)
	_assert(not bool(vil.can_place_partner_cabin_at(tm_ns, 20, 22).get("ok", false)) and bool(vil.can_place_partner_cabin_at(tm_ns, 20, 21).get("ok", false)), "[P1-3] partner cabin enforces L1->L2 1F front min_gap_z=2")
	for x in range(18, 25):
		for z in range(14, 26):
			tm_ns.set_height(x, z, 3)
	_assert(bool(vil.can_place_partner_cabin_at(tm_ns, 20, 22).get("ok", false)), "[P1-3] partner cabin allows L1->L3 1F front gap_z=1")


func _test_party_wall_geometry_all_roofs() -> void:
	print("[3/6] OutdoorBuildingBuilder All-8 Roof Types Party-Wall Clipping & Zero Boundary Overflow")
	var catalog := ValleyCatalog.new()
	catalog.load_all()
	var roof_types := ["gable", "gable_wide", "shed", "mansard", "gambrel", "hip_pavilion", "flat_parapet", "dome_kasbah"]
	var all_clean := true
	var bad_details: Array[String] = []

	for rt in roof_types:
		for fl in [1, 2]:
			var bp := IsleHouseBlueprintScript.default_blueprint_for_stage(6 if fl == 2 else 1, "terracotta")
			bp["footprint_w"] = 3
			bp["footprint_h"] = 3
			bp["floors"] = fl
			if fl == 2:
				(bp["rooms"] as Dictionary)["upstairs"] = {}
				(bp["exterior"] as Dictionary)["jetty_2f"] = true
			(bp["exterior"] as Dictionary)["roof_type"] = rt
			(bp["exterior"] as Dictionary)["rowhouse_join"] = true
			(bp["exterior"] as Dictionary)["wing_mode"] = "none"

			# Half plot width for 3x3 lot = 3.0 m
			var half_plot := 3.0
			var n_solo := IsleHouseBlueprintScript.build_exterior_preview_node(bp, catalog, {})
			var bx_solo := _measure_mesh_x_bounds(n_solo)
			n_solo.free()
			# Case 1: Both sides connected -> must touch both -3.0 and +3.0 with zero overflow (> 3.02)
			var adj_both := {
				"connect_left": true,
				"connect_right": true,
				"touch_left": true,
				"touch_right": true,
				"close_left": true,
				"close_right": true,
			}
			var n_both := IsleHouseBlueprintScript.build_exterior_preview_node(bp, catalog, adj_both)
			var bx_both := _measure_mesh_x_bounds(n_both)
			n_both.free()
			if bx_both.x < -(half_plot + 0.02) or bx_both.y > (half_plot + 0.02) or bx_both.x > -(half_plot - 0.06) or bx_both.y < (half_plot - 0.06):
				all_clean = false
				bad_details.append("%s/%dF both=(%.3f, %.3f)" % [rt, fl, bx_both.x, bx_both.y])

			# Case 2: Only right connected -> right flush to +3.0 (zero overflow), left preserves standalone overhang!
			var adj_right := {
				"connect_left": false,
				"connect_right": true,
				"touch_left": false,
				"touch_right": true,
				"close_left": false,
				"close_right": true,
			}
			var n_right := IsleHouseBlueprintScript.build_exterior_preview_node(bp, catalog, adj_right)
			var bx_right := _measure_mesh_x_bounds(n_right)
			n_right.free()
			if bx_right.y > (half_plot + 0.02) or bx_right.y < (half_plot - 0.06) or absf(bx_right.x - bx_solo.x) > 0.03:
				all_clean = false
				bad_details.append("%s/%dF right=(%.3f, %.3f) solo_l=%.3f" % [rt, fl, bx_right.x, bx_right.y, bx_solo.x])

	_assert(all_clean, "all 8 roof types x (1F, 2F) reach party-wall boundary with zero lot overflow", bad_details)


func _test_world_props_plinth_seam_and_hot_refresh() -> void:
	print("[4/6] Real 3D World Nodes in IsleWorldProps (Plinth, Seam Shrub, Insets, Rowhouse & Hot-Refresh)")
	var tm := _make_flat_tm(1)
	var db := IsleContentDBScript.new()
	db.load_all()
	var catalog := ValleyCatalog.new()
	catalog.load_all()

	var wp := IsleWorldPropsScript.new()
	root.add_child(wp)
	wp.setup(tm, catalog, db, "summer", false)

	# Baseline standalone house at (20, 20)
	var bp_west := IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	(bp_west["exterior"] as Dictionary)["rowhouse_join"] = false
	(bp_west["exterior"] as Dictionary)["lantern_style"] = "pole_wood"
	(bp_west["exterior"] as Dictionary)["yard_decor"] = "flowerpots"
	tm.add_placement({"id": "h_west", "kind": "player_house", "cx": 20, "cz": 20, "w": 3, "h": 3, "blocking": true, "blueprint": bp_west})
	var acre := IsleTileMapScript.cell_to_acre(20, 20)
	wp.sync_active_props(acre, 2, true)

	var node_w0: Node3D = wp._prop_nodes.get("h_west", null)
	_assert(node_w0 != null, "standalone west house spawned in IsleWorldProps")
	_assert(node_w0.get_node_or_null("SharedStreetPlinth") == null, "standalone house on plain grass has no SharedStreetPlinth")
	_assert(node_w0.get_node_or_null("EaveSeamJoiner") == null, "standalone house has no EaveSeamJoiner")
	var solo_bx := _measure_mesh_x_bounds(node_w0)
	var solo_plan := IsleHouseBlueprintScript.build_outdoor_render_plan(bp_west, {})
	var solo_mb_x := (solo_plan["mailbox_pos"] as Vector3).x

	# Phase A: Add east house 0-tile flush at (23, 20), both rowhouse_join=false -> Approach 1 cluster!
	var bp_east := IsleHouseBlueprintScript.default_blueprint_for_stage(1, "sage_green")
	(bp_east["exterior"] as Dictionary)["rowhouse_join"] = false
	tm.add_placement({"id": "h_east", "kind": "player_house", "cx": 23, "cz": 20, "w": 3, "h": 3, "blocking": true, "blueprint": bp_east})
	wp.sync_active_props(acre, 2, false)

	var node_w1: Node3D = wp._prop_nodes.get("h_west", null)
	var node_e1: Node3D = wp._prop_nodes.get("h_east", null)
	_assert(node_w1 != null and node_e1 != null, "both clustered houses rendered")
	var plinth_w := node_w1.get_node_or_null("SharedStreetPlinth")
	var plinth_e := node_e1.get_node_or_null("SharedStreetPlinth")
	_assert(plinth_w != null and plinth_e != null, "0-tile clustered houses both spawn SharedStreetPlinth")
	_assert(plinth_w != null and plinth_w.find_children("*", "StaticBody3D", true, false).is_empty(), "SharedStreetPlinth is non-blocking (0 StaticBody3D)")
	_assert(node_w1.get_node_or_null("EaveSeamJoiner") != null and node_e1.get_node_or_null("EaveSeamJoiner") == null, "only west house spawns EaveSeamJoiner in non-joined seam")

	# Verify mailbox micro-inset on east house (touch_left) & right lantern/yard prop micro-inset on west house (touch_right)
	var adj_e := IsleHouseBlueprintScript.compute_building_adjacency(tm, "h_east", 23, 20, 3, 3, bp_east)
	var plan_e := IsleHouseBlueprintScript.build_outdoor_render_plan(bp_east, adj_e)
	_assert(is_equal_approx((plan_e["mailbox_pos"] as Vector3).x, solo_mb_x + 0.24), "east house mailbox micro-insets +0.24m away from shared seam", [(plan_e["mailbox_pos"] as Vector3).x, solo_mb_x])
	var adj_w := IsleHouseBlueprintScript.compute_building_adjacency(tm, "h_west", 20, 20, 3, 3, bp_west)
	var plan_w := IsleHouseBlueprintScript.build_outdoor_render_plan(bp_west, adj_w)
	var solo_yd_x := -999.0
	var adj_yd_x := -999.0
	for pc_v in (solo_plan["pieces"] as Array):
		var pc := pc_v as Dictionary
		if String(pc.get("block", "")) == "lantern_pole_wood":
			solo_yd_x = (pc["pos"] as Vector3).x
	for pc_v in (plan_w["pieces"] as Array):
		var pc := pc_v as Dictionary
		if String(pc.get("block", "")) == "lantern_pole_wood":
			adj_yd_x = (pc["pos"] as Vector3).x
	_assert(solo_yd_x > -900.0 and is_equal_approx(adj_yd_x, solo_yd_x - 0.24), "west house right lantern micro-insets -0.24m away from shared seam", [adj_yd_x, solo_yd_x])

	# Phase B: Enable rowhouse_join=true on both -> seamless party wall + parapet coping, no EaveSeamJoiner!
	var bp_west_j := bp_west.duplicate(true)
	(bp_west_j["exterior"] as Dictionary)["rowhouse_join"] = true
	var bp_east_j := bp_east.duplicate(true)
	(bp_east_j["exterior"] as Dictionary)["rowhouse_join"] = true
	var pw_d := (tm.placements["h_west"] as Dictionary).duplicate(true)
	pw_d["blueprint"] = bp_west_j
	tm.update_placement("h_west", pw_d)
	var pe_d := (tm.placements["h_east"] as Dictionary).duplicate(true)
	pe_d["blueprint"] = bp_east_j
	tm.update_placement("h_east", pe_d)
	wp.sync_active_props(acre, 2, false)

	var node_w2: Node3D = wp._prop_nodes.get("h_west", null)
	var node_e2: Node3D = wp._prop_nodes.get("h_east", null)
	_assert(node_w2.get_node_or_null("EaveSeamJoiner") == null and node_e2.get_node_or_null("EaveSeamJoiner") == null, "dual rowhouse_join suppresses EaveSeamJoiner")
	var piv_w2: Node3D = node_w2.get_node_or_null("HousePlotPivot") as Node3D
	var piv_e2: Node3D = node_e2.get_node_or_null("HousePlotPivot") as Node3D
	var bx_w2 := _measure_mesh_x_bounds(piv_w2) + Vector2(piv_w2.position.x, piv_w2.position.x)
	var bx_e2 := _measure_mesh_x_bounds(piv_e2) + Vector2(piv_e2.position.x, piv_e2.position.x)
	_assert(bx_w2.y >= 2.94 and bx_w2.y <= 3.02 and bx_e2.x <= -2.94 and bx_e2.x >= -3.02, "dual rowhouse_join walls meet flush at ±3.0m lot seam with zero overflow", [bx_w2, bx_e2])

	# Phase C: Remove east house -> west house immediately hot-refreshes back to standalone!
	tm.remove_placement("h_east")
	wp.sync_active_props(acre, 2, false)
	var node_w3: Node3D = wp._prop_nodes.get("h_west", null)
	_assert(node_w3 != null and node_w3.get_node_or_null("SharedStreetPlinth") == null, "removing neighbor hot-refreshes west house and clears SharedStreetPlinth")
	var bx_w3 := _measure_mesh_x_bounds(node_w3)
	_assert(is_equal_approx(bx_w3.y, solo_bx.y), "removing neighbor restores exact independent standalone eave width", [bx_w3, solo_bx])

	# Phase D [P2-1]: Painting / erasing crafted road in front immediately refreshes SharedStreetPlinth!
	tm.set_path(21, 23, IsleTileMapScript.PathKind.STONE)
	wp.refresh_adjacent_buildings(Rect2i(21, 22, 1, 2))
	var node_w_road: Node3D = wp._prop_nodes.get("h_west", null)
	_assert(node_w_road != null and node_w_road.get_node_or_null("SharedStreetPlinth") != null, "[P2-1] painting crafted road immediately spawns SharedStreetPlinth on same frame")
	tm.set_path(21, 23, IsleTileMapScript.PathKind.NONE)
	wp.refresh_adjacent_buildings(Rect2i(21, 22, 1, 2))
	var node_w_clear: Node3D = wp._prop_nodes.get("h_west", null)
	_assert(node_w_clear != null and node_w_clear.get_node_or_null("SharedStreetPlinth") == null, "[P2-1] erasing crafted road immediately clears SharedStreetPlinth on same frame")

	# Phase E [P2-1]: show_home_ghost live party-wall snap preview as cursor enters/exits 0-tile flush!
	wp.show_home_ghost(Vector2i(26, 20), bp_east_j, true, "h_ghost_self")
	var sig_far := wp._home_ghost_sig
	var bx_g_far := _measure_mesh_x_bounds(wp._home_ghost)
	wp.show_home_ghost(Vector2i(23, 20), bp_east_j, true, "h_ghost_self")
	var sig_snap := wp._home_ghost_sig
	var bx_g_snap := _measure_mesh_x_bounds(wp._home_ghost)
	_assert(sig_snap != sig_far and is_equal_approx(bx_g_snap.x, -3.0) and bx_g_far.x < -3.02, "[P2-1] show_home_ghost snaps flush party-wall geometry immediately on 0-tile hover", [bx_g_far, bx_g_snap])
	wp.show_home_ghost(Vector2i(26, 20), bp_east_j, true, "h_ghost_self")
	var bx_g_back := _measure_mesh_x_bounds(wp._home_ghost)
	_assert(is_equal_approx(bx_g_back.x, bx_g_far.x), "[P2-1] show_home_ghost restores standalone eaves when moving away from neighbor", [bx_g_back, bx_g_far])
	wp.hide_home_ghost()

	# Phase F [P1-2]: IsleHomesStore authoritative blueprint passthrough & hero mailbox non-hijack!
	var tm_mh := _make_flat_tm(1)
	var store_mh := IsleHomesStoreScript.new()
	store_mh.reset_fresh(0)
	var hero_h := store_mh.get_hero_home()
	hero_h.stage = 1
	var bp_hero_j := IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	(bp_hero_j["exterior"] as Dictionary)["rowhouse_join"] = true
	hero_h.renovation.current_blueprint = bp_hero_j
	hero_h.renovation.blueprint_rev = 2
	store_mh.set_home_placement("home_clover", "ph_hero")
	store_mh.ensure_home("home_beta", "player_home", "ph_beta")
	var beta_h := store_mh.get_home("home_beta")
	beta_h.stage = 6
	var bp_beta_auth := IsleHouseBlueprintScript.default_blueprint_for_stage(6, "slate_blue")
	bp_beta_auth["footprint_w"] = 3
	bp_beta_auth["footprint_h"] = 3
	bp_beta_auth["floors"] = 2
	bp_beta_auth["rooms"] = {"main": {}, "right": {"garden_door": true}, "upstairs": {}}
	(bp_beta_auth["exterior"] as Dictionary)["rowhouse_join"] = true
	bp_beta_auth = IsleHouseBlueprintScript.normalize_blueprint(bp_beta_auth)
	beta_h.renovation.current_blueprint = bp_beta_auth
	beta_h.renovation.blueprint_rev = 3
	# Deliberately omit top-level "blueprint" on placements so ONLY IsleHomesStore is authoritative!
	tm_mh.add_placement({"id": "ph_hero", "kind": "player_house", "home_id": "home_clover", "cx": 20, "cz": 20, "w": 3, "h": 3, "blocking": true})
	tm_mh.add_placement({"id": "ph_beta", "kind": "player_house", "home_id": "home_beta", "cx": 23, "cz": 20, "w": 3, "h": 3, "blocking": true})

	var adj_mh := IsleHouseBlueprintScript.compute_building_adjacency(tm_mh, "ph_hero", 20, 20, 3, 3, bp_hero_j, store_mh)
	_assert(bool(adj_mh.get("right_nb_rowhouse", false)) and bool(adj_mh.get("connect_right", false)), "[P1-2] compute_building_adjacency reads neighbor rowhouse_join from IsleHomesStore", adj_mh)
	var chk_mh_sdoor := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm_mh, 26, 20, -1, -1, 0, 0, 3, 3, false, {}, "", store_mh)
	_assert(not bool(chk_mh_sdoor.get("ok", false)) and String((chk_mh_sdoor["conflicts"] as Array)[0].get("label", "")).contains("邻屋侧院门"), "[P1-2] check_outdoor_footprint_site reads multi-home garden_door from IsleHomesStore", chk_mh_sdoor)
	var chk_mh_2f := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm_mh, 23, 14, -1, -1, 0, 0, 3, 3, false, {}, "", store_mh)
	_assert(not bool(chk_mh_2f.get("ok", false)) and String((chk_mh_2f["conflicts"] as Array)[0].get("label", "")).contains("留 4 格街巷"), "[P1-2] N/S sightline reads multi-home 2F floor count from IsleHomesStore (gap_z=3 rejected)", chk_mh_2f)

	var wp_mh := IsleWorldPropsScript.new()
	root.add_child(wp_mh)
	wp_mh.setup(tm_mh, catalog, db, "summer", false)
	wp_mh._homes_ref = store_mh
	wp_mh.sync_active_props(IsleTileMapScript.cell_to_acre(20, 20), 2, true)
	var n_hero_mh: Node3D = wp_mh._prop_nodes.get("ph_hero", null)
	var n_beta_mh: Node3D = wp_mh._prop_nodes.get("ph_beta", null)
	_assert(n_hero_mh != null and n_beta_mh != null and n_hero_mh.get_node_or_null("EaveSeamJoiner") == null, "[P1-2] IsleWorldProps resolves authoritative IsleHomesStore blueprints for multi-home rendering")
	var beta_piv: Node3D = n_beta_mh.get_node_or_null("HousePlotPivot") as Node3D
	var bx_beta := _measure_mesh_x_bounds(beta_piv) + Vector2(beta_piv.position.x, beta_piv.position.x)
	_assert(bx_beta.x <= -2.94 and bx_beta.x >= -3.02, "[P1-2] second player house renders rowhouse party wall from IsleHomesStore", bx_beta)
	var hero_mb_node := n_hero_mh.find_child("PlayerMailboxRig", true, false)
	_assert(wp_mh._mailbox_holder != null and wp_mh._mailbox_holder == hero_mb_node, "[P1-2] non-hero house does NOT hijack hero _mailbox_holder")
	wp_mh.free()

	wp.free()


func _test_breezeway_recipe_collision_and_nav() -> void:
	print("[5/6] Approach 3: furn_arcade_breezeway Recipe, Compound Arch Collision & IsleTileNav A* Pass-Through")
	var db := IsleContentDBScript.new()
	db.load_all()
	var item := db.get_item("furn_arcade_breezeway")
	_assert(not item.is_empty(), "furn_arcade_breezeway exists in items_core.json")
	_assert(int(item.get("buy_price", -1)) == 0 and int(item.get("sell_price", -1)) == 2400 and int(item.get("durability_max", -1)) == 0, "furn_arcade_breezeway pricing & durability_max==0 match contract", item)
	_assert((item.get("tags", []) as Array).has("arch"), "furn_arcade_breezeway carries arch tag")

	var recipe := db.get_recipe("diy_arcade_breezeway")
	_assert(not recipe.is_empty() and bool(recipe.get("starter", false)) and String(recipe.get("category", "")) == "fences", "diy_arcade_breezeway starter recipe in fences tab", recipe)
	var ing := recipe.get("ingredients", {}) as Dictionary
	_assert(int(ing.get("stone", 0)) == 10 and int(ing.get("wood_hard", 0)) == 8 and int(ing.get("clay", 0)) == 4, "diy_arcade_breezeway ingredients stone:10 wood_hard:8 clay:4", ing)

	# Craft via IsleDiy and place via IsleTrees
	var tm := _make_flat_tm(1)
	var bag := IslePocketsScript.new()
	bag.setup(db, 20)
	bag.add_item("stone", 10)
	bag.add_item("wood_hard", 8)
	bag.add_item("clay", 4)
	var diy := IsleDiyScript.new()
	diy.setup(db)
	diy.reset_fresh()
	_assert(diy.is_learned("diy_arcade_breezeway"), "diy_arcade_breezeway learned by default on fresh island")
	var crafted := diy.craft("diy_arcade_breezeway", bag)
	_assert(bool(crafted.get("ok", false)) and bag.count_item("furn_arcade_breezeway") == 1, "crafting diy_arcade_breezeway produces furn_arcade_breezeway", crafted)

	var wallet := IsleWalletScript.new()
	var energy := IsleStaminaScript.new()
	var trees := IsleTreesScript.new()
	trees.setup(db, tm, bag, wallet, energy, null)
	var slot_i := bag.slots.find_custom(func(it): return it is Dictionary and String(it.get("id", "")) == "furn_arcade_breezeway")
	var placed := trees.place_furniture_from_pocket(slot_i, Vector2i.ZERO, Vector2i.ZERO, 0, Vector2i(30, 30))
	_assert(bool(placed.get("ok", false)) and not bool((placed.get("entry", {}) as Dictionary).get("blocking", true)), "placed furn_arcade_breezeway is non-blocking pass-through", placed)

	# 3-part compound arch collision & depth <= 1.5m & lintel height > 2.55m
	var model := IsleLandscapeScript.new()
	model.build("furn_arcade_breezeway", true)
	var shapes := model.find_children("*", "CollisionShape3D", true, false)
	var s0_ok := shapes.size() == 3
	if s0_ok:
		var c0 := shapes[0] as CollisionShape3D
		var c1 := shapes[1] as CollisionShape3D
		var c2 := shapes[2] as CollisionShape3D
		var b0 := c0.shape as BoxShape3D
		s0_ok = c0.position.x < -0.5 and c1.position.x > 0.5 and c2.position.y > 2.55 and b0.size.z <= 1.5
	_assert(s0_ok, "furn_arcade_breezeway 3-part compound collision has dual piers, headroom > 2.55m & depth <= 1.5m")
	model.free()

	# Force A* to go through the breezeway arch by walling off left & right flanks at z=30
	for wx in range(20, 42):
		if wx == 30 or wx == 31:
			continue
		tm.add_placement({"id": "wall_%d" % wx, "kind": "fence", "item_id": "fence_stone", "cx": wx, "cz": 30, "w": 1, "h": 1, "blocking": true})
	var nav := IsleTileNavScript.new()
	nav.setup(tm)
	_assert(nav.is_walkable(30, 30) and nav.is_walkable(31, 30), "IsleTileNav marks breezeway cells walkable")
	var path_res := nav.find_path_cells(Vector2i(30, 28), Vector2i(30, 32))
	var cells: Array = path_res.get("cells", []) as Array
	var passes_arch := bool(path_res.get("ok", false)) and (cells.has(Vector2i(30, 30)) or cells.has(Vector2i(31, 30)))
	_assert(passes_arch, "IsleTileNav A* routes directly through furn_arcade_breezeway arch", path_res)


func _test_modal_ui_and_yard_actions_guard() -> void:
	print("[6/6] Renovation Modal Rowhouse UI (Zero Truncation) & IsleYardActions Shared-Street Guard")
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_res := k.boot(null, PackedStringArray(["--isle-slot=contig", "--isle-seed=20260404", "--isle-sim-utc=1781488800", "--no-resident-gateway"]), _tmp_root)
	_assert(bool(boot_res.get("ok", false)), "isolated kernel booted for modal + yard guard check")
	k.player_controller.set_process(false)
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()

	var tm: IsleTileMapScript = k.tile_map
	var po := tm.get_plaza_origin()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(tm.get_plaza_cabin_cell())
	# Clear a deterministic flat meadow north of plaza
	var h := po - Vector2i(6, 12)
	var b := h + Vector2i(3, 0) # 0-tile flush east neighbor!
	for x in range(h.x - 4, h.x + 12):
		for z in range(h.y - 3, h.y + 8):
			for _guard in range(4):
				var p := tm.get_any_placement_at(x, z)
				if p.is_empty() or IsleTileMapScript.is_building_placement_kind(String(p.get("kind", ""))):
					break
				tm.remove_placement(String(p.get("id", "")))
			tm.set_ground(x, z, IsleTileMapScript.Ground.GRASS)
			tm.set_height(x, z, 1)
			tm.set_path(x, z, IsleTileMapScript.PathKind.NONE)
	k.tile_nav.setup(tm)
	_assert(k._do_pitch_tent(h), "pitched hero tent at meadow origin")
	# Upgrade hero tent to Stage 1 house so rowhouse_join & renovation modal are active
	k.home.stage = 1
	k.home.renovation.current_blueprint = IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	k.home.renovation.sync_tile_map_house_meta(tm, k.home.stage, k.home.roof_color)
	var cab_ok := k._do_place_partner_cabin(b, true)
	_assert(bool(cab_ok.get("ok", false)), "placed 0-tile contiguous partner cabin east of hero house", cab_ok)
	k.ui_root.close_all_modals(true)

	# 1. Renovation modal: verify toggle_rowhouse_join pill & zero text truncation at 660x414 (both tabs) and compact 440x276 (structure tab)
	var rm = k.ui_root.renovation_modal
	rm.open_modal("structure")
	var trunc_ok := true
	var trunc_hits: Array[String] = []
	var audit_cases := [
		{"sz": Vector2(660, 414), "tab": "structure"},
		{"sz": Vector2(660, 414), "tab": "exterior"},
		{"sz": Vector2(440, 276), "tab": "structure"},
	]
	for ac in audit_cases:
		var sz: Vector2 = ac["sz"] as Vector2
		var tab := String(ac["tab"])
		rm._tab = tab
		rm.size = sz
		rm._compute_layout_and_buttons()
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "RenovModal_%dx%d_%s" % [int(sz.x), int(sz.y), tab]
		M.truncation_audit_enabled = true
		rm.queue_redraw()
		await process_frame
		await process_frame
		M.truncation_audit_enabled = false
		if not M.truncation_audit_hits.is_empty():
			trunc_ok = false
			for hit in M.truncation_audit_hits:
				trunc_hits.append(str(hit))
		M.truncation_audit_hits.clear()
	_assert(trunc_ok, "IsleHouseRenovationModal zero text truncation at 660x414 (structure+exterior) and compact 440x276 (structure)", trunc_hits)
	rm._tab = "structure"
	rm.size = Vector2(660, 414)
	rm._compute_layout_and_buttons()
	var has_join_btn: bool = rm._buttons.any(func(btn): return String(btn.get("action", "")) == "toggle_rowhouse_join")
	_assert(has_join_btn, "IsleHouseRenovationModal structure band exposes toggle_rowhouse_join pill")
	var before_join := bool((rm._working_bp.get("exterior", {}) as Dictionary).get("rowhouse_join", false))
	rm._handle_button("toggle_rowhouse_join", null)
	var after_join := bool((rm._working_bp.get("exterior", {}) as Dictionary).get("rowhouse_join", false))
	_assert(after_join != before_join, "clicking toggle_rowhouse_join flips _working_bp.exterior.rowhouse_join")
	rm.close_modal()

	# 2. IsleYardActions shared-street anti-blocking guard
	# Paint crafted stone street on rows 1..3 south of contiguous houses (z = h.y + 3 .. h.y + 5)
	for sx in range(h.x - 1, h.x + 7):
		for sz_i in range(h.y + 3, h.y + 6):
			tm.set_path(sx, sz_i, IsleTileMapScript.PathKind.STONE)
	k.tile_nav.rebuild_all()

	var chair_id := "furn_wooden_chair"
	var arch_id := "furn_arcade_breezeway"
	k.pockets.add_item(chair_id, 2)
	k.pockets.add_item(arch_id, 1)
	var chair_slot := k.pockets.slots.find_custom(func(it): return it is Dictionary and String(it.get("id", "")) == chair_id)
	var arch_slot := k.pockets.slots.find_custom(func(it): return it is Dictionary and String(it.get("id", "")) == arch_id)

	# Row 2 (z = h.y + 4 = house_rect.end.y + 1) on crafted street -> blocking chair REJECTED with blocks_shared_street!
	var op_street := {"room": "yard:hero", "kind": "place", "cx": h.x, "cz": h.y + 4, "slot": chair_slot, "item": chair_id, "rot": 0}
	var res_plan_street := IsleYardActionsScript.plan(k, "clover", [op_street])
	_assert(not bool(res_plan_street.get("ok", false)) and String(res_plan_street.get("reason", "")) == "blocks_shared_street", "Agent place blocking furniture on shared street row 2 returns blocks_shared_street", res_plan_street)
	var res_prop_street := IsleYardActionsScript.propose(k, "clover", {"ops": [op_street], "note": "test"})
	_assert(not bool(res_prop_street.get("ok", false)) and String(res_prop_street.get("reason", "")) == "blocks_shared_street", "Agent draft proposal on shared street row 2 returns blocks_shared_street", res_prop_street)

	# Row 1 non-doorway wall-side tile (cx = h.x - 1, cz = h.y + 3 = house_rect.end.y, on paved street) -> ALLOWED for Agent decor!
	var op_row1 := {"room": "yard:hero", "kind": "place", "cx": h.x - 1, "cz": h.y + 3, "slot": chair_slot, "item": chair_id, "rot": 0}
	var res_row1 := IsleYardActionsScript.apply(k, "clover", [op_row1])
	k.session.world_revision += 1
	_assert(bool(res_row1.get("ok", false)), "Agent place wall-side row 1 non-doorway decor succeeds", res_row1)

	# Moving row 1 chair out onto shared street row 2 -> REJECTED with blocks_shared_street!
	var placed_row1 := tm.get_any_placement_at(h.x - 1, h.y + 3)
	var op_move_street := {"room": "yard:hero", "kind": "move", "uid": String(placed_row1.get("id", "")), "cx": h.x, "cz": h.y + 4, "rot": 0}
	var res_move_street := IsleYardActionsScript.plan(k, "clover", [op_move_street])
	_assert(not bool(res_move_street.get("ok", false)) and String(res_move_street.get("reason", "")) == "blocks_shared_street", "Agent move blocking furniture onto shared street row 2 returns blocks_shared_street", res_move_street)

	# Non-blocking arch on shared street row 2 -> ALLOWED!
	var op_arch_street := {"room": "yard:hero", "kind": "place", "cx": h.x, "cz": h.y + 4, "slot": arch_slot, "item": arch_id, "rot": 0}
	var res_arch_street := IsleYardActionsScript.plan(k, "clover", [op_arch_street])
	_assert(bool(res_arch_street.get("ok", false)), "Agent place non-blocking furn_arcade_breezeway on shared street row 2 succeeds", res_arch_street)

	# Player direct placement via IsleTrees on shared street row 2 -> ALLOWED (unrestricted)!
	var chair_slot2 := k.pockets.slots.find_custom(func(it): return it is Dictionary and String(it.get("id", "")) == chair_id)
	var player_street := k.trees.place_furniture_from_pocket(chair_slot2, Vector2i.ZERO, Vector2i.ZERO, 0, Vector2i(h.x, h.y + 4))
	_assert(bool(player_street.get("ok", false)), "Player manual placement on shared street row 2 stays unrestricted", player_street)

	k.queue_free()
	await process_frame


func _test_street_rowhouse_remodel_and_signboards() -> void:
	print("[7/8] Batch B Item 5: Street Buildings Rowhouse Join, Signboard Clearance, Modal 5-Viewport Audit & Snapshot")
	_assert(IsleUiRootScript.MODAL_DEFS.size() == 34, "MODAL_DEFS stays strictly at 34 (zero new modals)", IsleUiRootScript.MODAL_DEFS.size())

	var tm := _make_flat_tm(1)
	var catalog := ValleyCatalog.new()
	catalog.load_all()
	var db := IsleContentDBScript.new()
	db.load_all()

	# Place contiguous 6-building commercial street: player_house(3x3) + cafe_cabin(4x3) + tailor_shop(4x3) + shop_t2(4x3) + shop_t1(4x3) + villager_house(3x3)
	var bp_ph := IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	(bp_ph["exterior"] as Dictionary)["rowhouse_join"] = true
	tm.add_placement({"id": "ph_st", "kind": "player_house", "cx": 20, "cz": 20, "w": 3, "h": 3, "blocking": true, "house_stage": 1, "blueprint": bp_ph})
	tm.add_placement({"id": "cafe_st", "kind": "cafe_cabin", "cx": 23, "cz": 20, "w": 4, "h": 3, "blocking": true})
	tm.add_placement({"id": "tailor_st", "kind": "tailor_shop", "cx": 27, "cz": 20, "w": 4, "h": 3, "blocking": true})
	tm.add_placement({"id": "shop2_st", "kind": "shop_t2", "cx": 31, "cz": 20, "w": 4, "h": 3, "blocking": true})
	tm.add_placement({"id": "shop1_st", "kind": "shop_t1", "cx": 35, "cz": 20, "w": 4, "h": 3, "blocking": true})
	tm.add_placement({"id": "vh_st", "kind": "villager_house", "npc_id": "v_pip", "house_style_idx": 2, "cx": 39, "cz": 20, "w": 3, "h": 3, "blocking": true})

	for spid in ["cafe_st", "tailor_st", "shop2_st", "shop1_st", "vh_st"]:
		var r_set := IsleHouseBlueprintScript.set_street_facade_override(tm, spid, {
			"rowhouse_join": true,
			"theme": "red_brick_guild" if spid == "vh_st" else ("harbor_navy_inn" if spid == "cafe_st" else "timber_cream"),
			"roof_type": "gable_wide" if spid != "shop2_st" else "mansard",
			"roof_color": "slate_blue" if spid == "cafe_st" else "terracotta",
			"crown_style": "skylight_glass",
			"awning_style": "cafe_teal",
		})
		_assert(bool(r_set.get("ok", false)), "set_street_facade_override succeeds for %s" % spid, r_set)
	var errs_v := tm.validate_state()
	var has_sf_err: bool = errs_v.any(func(e): return String(e).find("street_facade") >= 0)
	_assert(not has_sf_err, "IsleTileMap.validate_state reports zero street_facades_v1 errors", errs_v)

	# Adjacency & Voxel wall insets verify 0.00m party-wall flush across all 5 street kinds!
	var adj_cafe := IsleHouseBlueprintScript.compute_building_adjacency(tm, "cafe_st", 23, 20, 4, 3)
	var adj_tailor := IsleHouseBlueprintScript.compute_building_adjacency(tm, "tailor_st", 27, 20, 4, 3)
	var adj_shop2 := IsleHouseBlueprintScript.compute_building_adjacency(tm, "shop2_st", 31, 20, 4, 3)
	var adj_shop1 := IsleHouseBlueprintScript.compute_building_adjacency(tm, "shop1_st", 35, 20, 4, 3)
	var adj_vh := IsleHouseBlueprintScript.compute_building_adjacency(tm, "vh_st", 39, 20, 3, 3)
	_assert(bool(adj_cafe["connect_left"]) and bool(adj_cafe["connect_right"]), "cafe_cabin triggers bilateral connect_left & connect_right", adj_cafe)
	_assert(bool(adj_tailor["connect_left"]) and bool(adj_tailor["connect_right"]), "tailor_shop triggers bilateral connect_left & connect_right", adj_tailor)
	_assert(bool(adj_shop2["connect_left"]) and bool(adj_shop2["connect_right"]), "shop_t2 triggers bilateral connect_left & connect_right", adj_shop2)
	_assert(bool(adj_shop1["connect_left"]) and bool(adj_shop1["connect_right"]), "shop_t1 triggers bilateral connect_left & connect_right", adj_shop1)
	_assert(bool(adj_vh["connect_left"]) and not bool(adj_vh["connect_right"]), "villager_house triggers connect_left only at row east end", adj_vh)

	for chk_id in ["cafe_st", "tailor_st", "shop2_st", "shop1_st", "vh_st"]:
		var ins := IsleVoxelBlocksScript._building_wall_insets(tm, tm.placements[chk_id] as Dictionary, null)
		_assert(absf(float(ins["w"])) <= 0.01, "IsleVoxelBlocks wall inset west == 0.0m for rowhouse %s" % chk_id, ins)
		if chk_id != "vh_st":
			_assert(absf(float(ins["e"])) <= 0.01, "IsleVoxelBlocks wall inset east == 0.0m for rowhouse %s" % chk_id, ins)

	# Spawn in IsleWorldProps: check SharedStreetPlinth, party-wall bounds & south-relocated signboards (zero piercing!)
	var wp := IsleWorldPropsScript.new()
	root.add_child(wp)
	wp.setup(tm, catalog, db, "summer", false)
	wp.sync_active_props(IsleTileMapScript.cell_to_acre(30, 20), 2, true)
	for sp_chk in [
		{"pid": "cafe_st", "piv": "CafeCabinPivot", "sign": "CafeHangingCupPivot", "hw": 4.0},
		{"pid": "tailor_st", "piv": "TailorShopPivot", "sign": "ShopSignboard", "hw": 4.0},
		{"pid": "shop2_st", "piv": "ShopT2Pivot", "sign": "ShopSignboard", "hw": 4.0},
		{"pid": "shop1_st", "piv": "ShopT1Pivot", "sign": "ShopSignboard", "hw": 4.0},
		{"pid": "vh_st", "piv": "VillagerHousePivot", "sign": "", "hw": 3.0},
	]:
		var spid := String(sp_chk["pid"])
		var rn: Node3D = wp._prop_nodes.get(spid, null) as Node3D
		_assert(rn != null and rn.get_node_or_null("SharedStreetPlinth") != null, "%s spawns SharedStreetPlinth in rowhouse street" % spid)
		var piv_n: Node3D = rn.get_node_or_null(String(sp_chk["piv"])) as Node3D
		_assert(piv_n != null, "%s has expected pivot %s" % [spid, sp_chk["piv"]])
		var xb := _measure_mesh_x_bounds(piv_n) + Vector2(piv_n.position.x, piv_n.position.x)
		var hw := float(sp_chk["hw"])
		_assert(xb.x <= -hw + 0.08 and xb.x >= -hw - 0.05, "%s west wall reaches plot edge -%.1fm cleanly" % [spid, hw], xb)
		if spid != "vh_st":
			_assert(xb.y >= hw - 0.08 and xb.y <= hw + 0.05, "%s east wall reaches plot edge +%.1fm with zero overflow" % [spid, hw], xb)
		var sign_nm := String(sp_chk["sign"])
		if not sign_nm.is_empty():
			var sn := piv_n.find_child(sign_nm, true, false) as Node3D
			var sign_root_x := (piv_n.position.x + sn.position.x) if sn != null else 99.0
			_assert(sn != null and bool(sn.get_meta("signboard_relocated", false)) and sign_root_x <= hw - 0.20, "%s hanging sign relocated south inside plot X<=%.1f" % [spid, hw], sign_root_x)
	# Verify snapshot whitelist sanitization preserves valid street_facades_v1 & strips garbage
	var raw_snap := {
		"cafe_st": {"rowhouse_join": true, "theme": "harbor_navy_inn", "roof_type": "gable_wide", "roof_color": "slate_blue", "crown_style": "skylight_glass", "awning_style": "cafe_teal", "evil_key": 123},
		"bad_entry": "not_a_dict",
	}
	var clean_snap := IsleHomeSnapshotScript._sanitize_street_facades(raw_snap)
	_assert(clean_snap.has("cafe_st") and not clean_snap.has("bad_entry") and not (clean_snap["cafe_st"] as Dictionary).has("evil_key") and bool((clean_snap["cafe_st"] as Dictionary)["rowhouse_join"]), "IsleHomeSnapshot._sanitize_street_facades preserves valid fields & strips unknown keys", clean_snap)
	# Verify remove_placement cleans up street_facades_v1[pid]
	tm.remove_placement("shop1_st")
	_assert(not (tm.landmarks.get("street_facades_v1", {}) as Dictionary).has("shop1_st"), "remove_placement automatically cleans street_facades_v1[pid]")
	wp.free()

	# Kernel integration: world actions, hosting_home guard, and 5-viewport modal truncation/bounds audit!
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_res := k.boot(null, PackedStringArray(["--isle-slot=streetb", "--isle-seed=20260405", "--isle-sim-utc=1781488800", "--no-resident-gateway"]), _tmp_root)
	_assert(bool(boot_res.get("ok", false)), "isolated kernel booted for street facade modal & guard check")
	k.player_controller.set_process(false)
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()

	var ktm: IsleTileMapScript = k.tile_map
	var po := ktm.get_plaza_origin()
	var base_c := po - Vector2i(8, 12)
	for x in range(base_c.x - 2, base_c.x + 12):
		for z in range(base_c.y - 2, base_c.y + 6):
			for _g in range(4):
				var p_rm := ktm.get_any_placement_at(x, z)
				if p_rm.is_empty() or IsleTileMapScript.is_building_placement_kind(String(p_rm.get("kind", ""))):
					break
				ktm.remove_placement(String(p_rm.get("id", "")))
			ktm.set_ground(x, z, IsleTileMapScript.Ground.GRASS)
			ktm.set_height(x, z, 1)
	k.tile_nav.setup(ktm)
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(ktm.get_plaza_cabin_cell())
	var cab_k := k._do_place_partner_cabin(base_c + Vector2i(4, 0), true)
	_assert(bool(cab_k.get("ok", false)), "placed real grass partner cabin cleanly for street remodel check", cab_k)
	var vh_pid := String(ktm.get_placement_at(base_c.x + 4, base_c.y).get("id", ""))
	ktm.add_placement({"id": "test_cafe_k", "kind": "cafe_cabin", "cx": base_c.x, "cz": base_c.y, "w": 4, "h": 3, "blocking": true})
	k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(base_c.x, base_c.y), 2, true)

	# World actions expose remodel_street_facade on street buildings!
	var act_vh := k._build_outdoor_placement_actions(ktm, ktm.placements[vh_pid] as Dictionary, base_c + Vector2i(4, 0), false, Vector3.ZERO, false)
	var has_remodel_vh: bool = act_vh.any(func(a): return String(a.get("kind", "")) == "remodel_street_facade")
	_assert(has_remodel_vh, "resolve_world_actions exposes remodel_street_facade on grass villager_house", act_vh)
	var act_cf := k._build_outdoor_placement_actions(ktm, ktm.placements["test_cafe_k"] as Dictionary, base_c, false, Vector3.ZERO, false)
	var has_remodel_cf: bool = act_cf.any(func(a): return String(a.get("kind", "")) == "remodel_street_facade")
	_assert(has_remodel_cf, "resolve_world_actions exposes remodel_street_facade on cafe_cabin", act_cf)

	# hosting_home blocks street_facade_remodel!
	k.session.hosting_home = true
	var res_host_blk := k.remodel_street_facade_op("test_cafe_k", {"rowhouse_join": true})
	_assert(not bool(res_host_blk.get("ok", false)) and String(res_host_blk.get("reason", "")) == "home_construction_paused", "hosting_home write guard blocks street_facade_remodel", res_host_blk)
	k.session.hosting_home = false

	# Modal 5-viewport truncation & bounds audit!
	var rm = k.ui_root.renovation_modal
	rm.open_for_street_building(k, "test_cafe_k")
	_assert(rm.is_open and rm.is_street_mode(), "open_for_street_building activates street remodel mode")
	var viewports := [Vector2(1320, 828), Vector2(660, 414), Vector2(640, 360), Vector2(540, 360), Vector2(440, 276)]
	var street_ui_ok := true
	var street_ui_errs: Array[String] = []
	for vp_sz in viewports:
		rm.size = vp_sz
		rm._compute_layout_and_buttons()
		for b in rm._buttons:
			var br: Rect2 = b["rect"] as Rect2
			if not rm._panel_rect.encloses(br):
				street_ui_ok = false
				street_ui_errs.append("overflow_%dx%d:%s" % [int(vp_sz.x), int(vp_sz.y), String(b.get("action", ""))])
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "StreetModal_%dx%d" % [int(vp_sz.x), int(vp_sz.y)]
		M.truncation_audit_enabled = true
		rm.queue_redraw()
		await process_frame
		await process_frame
		M.truncation_audit_enabled = false
		if not M.truncation_audit_hits.is_empty():
			street_ui_ok = false
			for h_t in M.truncation_audit_hits:
				street_ui_errs.append(str(h_t))
		M.truncation_audit_hits.clear()
	_assert(street_ui_ok, "Street Facade Remodel modal zero truncation & zero button overflow across all 5 viewports", street_ui_errs)

	# Apply + Reset round-trip via modal buttons
	rm._handle_button("street_toggle_join", null)
	rm._handle_button("street_theme", "red_brick_guild")
	rm._handle_button("street_apply", null)
	var applied_cfg := IsleHouseBlueprintScript.get_street_facade_config(ktm, ktm.placements["test_cafe_k"] as Dictionary)
	_assert(bool(applied_cfg["rowhouse_join"]) and String(applied_cfg["theme"]) == "red_brick_guild", "street_apply persists street_facades_v1 override", applied_cfg)
	_assert(ktm.validate_state().is_empty(), "Real booted IsleTileMap.validate_state() passes with street_facades_v1 populated", ktm.validate_state())
	rm._handle_button("street_reset", null)
	_assert(not (ktm.landmarks.get("street_facades_v1", {}) as Dictionary).has("test_cafe_k"), "street_reset restores default & erases street_facades_v1 override")
	rm.close_modal()

	k.queue_free()
	await process_frame


func _test_indoor_party_wall_alignment_and_alcoves() -> void:
	print("[8/8] Batch B Item 6: Indoor-Outdoor Party-Wall Window Stripping & Recessed Warm-Lit Arched Alcoves")
	# 1. Pure spec attribution across room graph (main, left, right, upstairs, upstairs_left, upstairs_right, basement, villager)
	var bp_single := IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	(bp_single["rooms"]["main"] as Dictionary)["windows"] = [
		{"wall": "back", "offset": 0.0, "y": 2.82},
		{"wall": "left", "offset": 0.0, "y": 2.82},
		{"wall": "right", "offset": 0.0, "y": 2.82},
	]
	var spec_s_both := IsleInteriorSpecsScript.room_spec_from_blueprint(bp_single, "main", {}, "", {"left": true, "right": true})
	var s_sides: Array = spec_s_both.get("party_wall_sides", []) as Array
	var s_wins: Array = spec_s_both.get("windows", []) as Array
	_assert(s_sides.has("left") and s_sides.has("right") and s_wins.size() == 1 and String((s_wins[0] as Dictionary)["wall"]) == "back", "Single-room main strips left+right exterior windows on bilateral party walls & preserves back window", spec_s_both)

	var bp_multi := IsleHouseBlueprintScript.default_blueprint_for_stage(6, "terracotta")
	(bp_multi["rooms"] as Dictionary)["upstairs_left"] = {"width_m": 11.5, "depth_m": 9.0, "windows": [{"wall": "left", "offset": 0.0, "y": 2.82}, {"wall": "back", "offset": 0.0, "y": 2.82}]}
	(bp_multi["rooms"] as Dictionary)["upstairs_right"] = {"width_m": 11.5, "depth_m": 9.0, "windows": [{"wall": "right", "offset": 0.0, "y": 2.82}, {"wall": "back", "offset": 0.0, "y": 2.82}]}
	(bp_multi["rooms"]["left"] as Dictionary)["windows"] = [{"wall": "left", "offset": 0.0, "y": 2.82}, {"wall": "back", "offset": 0.0, "y": 2.82}]
	(bp_multi["rooms"]["right"] as Dictionary)["windows"] = [{"wall": "right", "offset": 0.0, "y": 2.82}, {"wall": "back", "offset": 0.0, "y": 2.82}]
	var pw_both := {"left": true, "right": true}
	_assert((IsleInteriorSpecsScript.room_spec_from_blueprint(bp_multi, "main", {}, "", pw_both).get("party_wall_sides", []) as Array).is_empty(), "Multi-room main has NO party_wall_sides when left+right annexes exist")
	var sp_l := IsleInteriorSpecsScript.room_spec_from_blueprint(bp_multi, "left", {}, "", pw_both)
	var sp_r := IsleInteriorSpecsScript.room_spec_from_blueprint(bp_multi, "right", {}, "", pw_both)
	var sp_u := IsleInteriorSpecsScript.room_spec_from_blueprint(bp_multi, "upstairs", {}, "", pw_both)
	var sp_ul := IsleInteriorSpecsScript.room_spec_from_blueprint(bp_multi, "upstairs_left", {}, "", pw_both)
	var sp_ur := IsleInteriorSpecsScript.room_spec_from_blueprint(bp_multi, "upstairs_right", {}, "", pw_both)
	var sp_base := IsleInteriorSpecsScript.room_spec_from_blueprint(bp_multi, "basement", {}, "", pw_both)
	_assert((sp_l.get("party_wall_sides", []) as Array) == ["left"] and (sp_l["windows"] as Array).size() == 1, "Left annex inherits left party wall & strips left exterior window", sp_l)
	_assert((sp_r.get("party_wall_sides", []) as Array) == ["right"] and (sp_r["windows"] as Array).size() == 1, "Right annex inherits right party wall & strips right exterior window", sp_r)
	_assert((sp_u.get("party_wall_sides", []) as Array).is_empty(), "Upstairs hall has NO party_wall_sides when upstairs_left+upstairs_right exist")
	_assert((sp_ul.get("party_wall_sides", []) as Array) == ["left"] and (sp_ul["windows"] as Array).size() == 1, "upstairs_left inherits left party wall & strips left window", sp_ul)
	_assert((sp_ur.get("party_wall_sides", []) as Array) == ["right"] and (sp_ur["windows"] as Array).size() == 1, "upstairs_right inherits right party wall & strips right window", sp_ur)
	_assert((sp_base.get("party_wall_sides", []) as Array).is_empty(), "Basement is underground and NEVER gets party_wall_sides")

	var sp_vil := IsleInteriorSpecsScript.site_room_spec("villager:v_pip", "main", {
		"title_zh": "皮皮的家",
		"theme": "oak_warm",
		"party_wall_left": true,
		"windows": [{"wall": "back", "offset": 0.0, "y": 2.82}, {"wall": "left", "offset": 0.0, "y": 2.82}],
	})
	_assert((sp_vil.get("party_wall_sides", []) as Array) == ["left"] and (sp_vil["windows"] as Array).size() == 1, "Villager interior inherits left party wall & strips left exterior window", sp_vil)

	# 2. Live IsleInteriorStage 3D verification in booted kernel!
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_res := k.boot(null, PackedStringArray(["--isle-slot=partyin", "--isle-seed=20260406", "--isle-sim-utc=1781488800", "--no-resident-gateway"]), _tmp_root)
	_assert(bool(boot_res.get("ok", false)), "isolated kernel booted for indoor party-wall alcove check")
	k.player_controller.set_process(false)
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()

	var tm: IsleTileMapScript = k.tile_map
	var po := tm.get_plaza_origin()
	var h := po - Vector2i(6, 12)
	for x in range(h.x - 3, h.x + 10):
		for z in range(h.y - 2, h.y + 6):
			for _g in range(4):
				var p_rm := tm.get_any_placement_at(x, z)
				if p_rm.is_empty() or IsleTileMapScript.is_building_placement_kind(String(p_rm.get("kind", ""))):
					break
				tm.remove_placement(String(p_rm.get("id", "")))
			tm.set_ground(x, z, IsleTileMapScript.Ground.GRASS)
			tm.set_height(x, z, 1)
	k.tile_nav.setup(tm)
	_assert(k._do_pitch_tent(h), "pitched hero tent for indoor alcove test")
	var bp_h := IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	(bp_h["exterior"] as Dictionary)["rowhouse_join"] = true
	(bp_h["rooms"]["main"] as Dictionary)["windows"] = [
		{"wall": "back", "offset": -2.6, "y": 2.82},
		{"wall": "back", "offset": 2.6, "y": 2.82},
		{"wall": "right", "offset": 0.0, "y": 2.82},
	]
	k.home.stage = 1
	k.home.renovation.blueprint_rev = 1
	k.home.renovation.current_blueprint = bp_h
	k.home.renovation.invalidate_cache()
	var hp_id := String(tm.get_placement_at(h.x, h.y).get("id", ""))
	if tm.placements.has(hp_id):
		var hpd := tm.placements[hp_id] as Dictionary
		hpd["kind"] = "player_house"
		hpd["house_stage"] = 1
		tm.placements[hp_id] = hpd
	k.home.renovation.sync_tile_map_house_meta(tm, k.home.stage, k.home.roof_color)

	# Baseline: enter WITHOUT east neighbor -> right window present, NO alcove!
	var cat_in := ValleyCatalog.new()
	cat_in.load_all()
	var stg_pre = k._ensure_interior_stage()
	stg_pre.catalog = cat_in
	var ent_solo := k.enter_player_home("main")
	_assert(bool(ent_solo.get("ok", false)), "entered player home solo baseline", ent_solo)
	var stg = k.interior_stage
	var walk_solo_cnt := 0
	for b_w in stg.walk._grid:
		if b_w == 1:
			walk_solo_cnt += 1
	var solo_has_rwin: bool = stg._window_records.any(func(wr): return String(wr.get("wall", "")) == "right")
	_assert(solo_has_rwin and stg._alcoves_holder.get_node_or_null("PartyWallAlcove_right") == null, "Solo home keeps right exterior window & spawns NO party-wall alcove")
	stg.exit()

	# Add 0-tile flush east neighbor -> re-enter home -> right window stripped, PartyWallAlcove_right spawned (<= 0.14m protrusion) & walk count unchanged!
	tm.add_placement({"id": "nb_east_in", "kind": "cafe_cabin", "cx": h.x + 3, "cz": h.y, "w": 4, "h": 3, "blocking": true})
	var ent_join := k.enter_player_home("main")
	_assert(bool(ent_join.get("ok", false)), "entered rowhouse-joined player home", ent_join)
	var join_has_rwin: bool = stg._window_records.any(func(wr): return String(wr.get("wall", "")) == "right")
	var alc_r := stg._alcoves_holder.get_node_or_null("PartyWallAlcove_right") as Node3D
	_assert(not join_has_rwin and alc_r != null, "Rowhouse-joined home strips right exterior window & spawns PartyWallAlcove_right")
	if alc_r != null:
		var alc_xb := _measure_mesh_x_bounds(alc_r)
		var max_prot := maxf(absf(alc_xb.x), absf(alc_xb.y))
		_assert(max_prot <= 0.141, "PartyWallAlcove_right protrusion <= 0.14m (measured=%.4fm)" % max_prot, alc_xb)
		_assert(alc_r.get_node_or_null("AlcoveSconceGlow") != null and alc_r.get_node_or_null("AlcoveSconceLight") != null, "PartyWallAlcove_right includes warm glowing sconce & OmniLight3D")
	var walk_join_cnt := 0
	for b_w2 in stg.walk._grid:
		if b_w2 == 1:
			walk_join_cnt += 1
	_assert(walk_join_cnt == walk_solo_cnt, "PartyWallAlcove_right causes ZERO shrinkage to IsleInteriorWalk walkable cells (%d == %d)" % [walk_join_cnt, walk_solo_cnt])
	stg.exit()

	# Remove east neighbor -> re-enter -> right window restored & alcove removed!
	tm.remove_placement("nb_east_in")
	k.enter_player_home("main")
	var rest_has_rwin: bool = stg._window_records.any(func(wr): return String(wr.get("wall", "")) == "right")
	_assert(rest_has_rwin and stg._alcoves_holder.get_node_or_null("PartyWallAlcove_right") == null, "Removing east neighbor restores right exterior window & removes PartyWallAlcove_right")
	stg.exit()

	# Villager house custom room with party_wall_left=true -> spawns PartyWallAlcove_left!
	var vres: Dictionary = stg.enter_custom_room("villager:v_pip", "皮皮的家", {
		"theme": "oak_warm",
		"width_m": 12.4,
		"depth_m": 9.0,
		"wall_height_m": 5.5,
		"party_wall_left": true,
		"items": [],
	}, false)
	_assert(bool(vres.get("ok", false)) and stg._alcoves_holder.get_node_or_null("PartyWallAlcove_left") != null, "Villager interior with party_wall_left spawns PartyWallAlcove_left", vres)
	stg.exit()

	k.queue_free()
	await process_frame
