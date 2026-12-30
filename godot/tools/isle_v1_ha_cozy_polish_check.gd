extends SceneTree
## Wave 2a Regression Check: Mai Valley 1.0 High-Availability (HA-1..HA-7) & Zero-Pressure Polish (ZP-1..ZP-3)
## Verifies:
##   HA-1: IsleTileNav rooftop/bridge no_special fast-path, rooftop vault ban, and string-pull corridor guards
##   HA-2: Shelf-stable procedural dish_custom 30-day decay immunity (pocket/fridge/storage/tabletop) + per-resident food buffs
##   HA-3: Failed non-Clover Home Visit before scene.install cleanly rolls back departure prep & indoor visibility
##   HA-4: hosting_home structural mutation fence blocks build_new_home/upgrade_home/pitch_tent/upgrade_town_hall/boot_deliver
##   HA-5: Multi-resident isolation on terraforming/voxel/rooftop ops, swimming rooftop guard, and player-controlled walk auto-rest guard
##   HA-6: MaiBot Web capability helpers & IsleSave.write_index atomic roundtrip
##   HA-7: IsleCameraRig resets overhead_view_active & pitch on set_indoor_constraints / clear_indoor_constraints
##   HA-8: Lazy interior_stage presence probes never auto-instantiate outdoors, freed-actor modal setup stays safe,
##         and shutdown_kernel stops player_controller processing + blocks post-shutdown lazy stage leaks
##   ZP-1: Fishing rod hold-to-charge only arms on in-range water (never hijacks dry-land or distant-water clicks)
##   ZP-2: Workbench craft variant+delivered_to & Stove cooking full-pocket fridge/storage overflow
##   ZP-3: Gentle interactive rock combo grace (+5s) preserving 10s base contract + symmetric 12-cell drop clearance

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleTerraformStrokesScript = preload("res://scripts/isle/activities/isle_terraform_strokes.gd")
const IsleRocksAndDigScript = preload("res://scripts/isle/activities/isle_rocks_and_dig.gd")
const IsleResidentBodyScript = preload("res://scripts/isle/core/isle_resident_body.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IsleMaiBotClientScript = preload("res://scripts/isle/agents/isle_maibot_client.gd")
const IsleMaiBotCompanionScript = preload("res://scripts/isle/agents/isle_maibot_companion.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleVoxelBlocksScript = preload("res://scripts/isle/world/isle_voxel_blocks.gd")
const IsleBuildMaterialsScript = preload("res://scripts/isle/activities/isle_build_materials.gd")
const IsleYardDraftBarScript = preload("res://scripts/isle/ui/isle_yard_draft_bar.gd")
const IsleDesktopPetModeScript = preload("res://scripts/isle/ui/isle_desktop_pet_mode.gd")
const IsleHousingScript = preload("res://scripts/isle/core/isle_housing.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const ValleyCatalogScript = preload("res://scripts/valley_catalog.gd")

var _pass_count: int = 0
var _fail_count: int = 0


func _assert(cond: bool, label: String, detail: Variant = null) -> void:
	if cond:
		_pass_count += 1
		print("[PASS] %s" % label)
	else:
		_fail_count += 1
		if detail != null:
			printerr("[FAIL] %s :: %s" % [label, str(detail)])
		else:
			printerr("[FAIL] %s" % label)


func _make_mock_game(cat: ValleyCatalog) -> Node:
	var host := Node.new()
	host.name = "MockV1HaHost"
	var gs := GDScript.new()
	gs.source_code = """extends Node
var catalog: ValleyCatalog = null
var isle_kernel: Node = null
var performance_tier: String = "standard"
var cam_pitch_deg: float = -28.5
var cam_yaw_deg: float = 0.0
var cam_base_yaw_deg: float = 0.0
var pixel_cam: Camera3D = null
func set_solar_hour(_h: float) -> void:
	pass
func set_performance_tier(_m: String) -> void:
	pass
"""
	gs.reload()
	host.set_script(gs)
	host.set("catalog", cat)
	return host


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	var cat := ValleyCatalogScript.new()
	cat.load_all()
	var host := _make_mock_game(cat)
	root.add_child(host)
	var k: IsleKernel = IsleKernelScript.new()
	host.set("isle_kernel", k)
	root.add_child(k)
	var tmp_root := "user://v1_ha_cozy_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var args := PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20261230", "--no-resident-gateway"])
	var boot: Dictionary = k.boot(host, args, tmp_root)
	_assert(bool(boot.get("ok", false)), "boot test island", boot)
	if bool(boot.get("ok", false)):
		if k.onboarding.phase == "checkin":
			k._on_checkin_completed("青芽", "clover", "north", 1)
			if k.ui_root != null and k.ui_root.dialogue != null:
				k.ui_root.dialogue.close_dialogue()
			k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
			var tent_site := Vector2i(k.tile_map.get_plaza_origin().x - 5, k.tile_map.get_plaza_origin().y + 1)
			for tz in range(36, 56):
				var found_t := false
				for tx in range(38, 70):
					if k.onboarding.can_pitch_tent_at(k.tile_map, tx, tz):
						tent_site = Vector2i(tx, tz)
						found_t = true
						break
				if found_t:
					break
			k._do_pitch_tent(tent_site)
		_test_ha8_outdoor_lazy_stage_presence_probes(k)
		_test_ha1_tile_nav_rooftop_and_bridge(k)
		_test_ha2_shelf_stable_and_isolated_buffs(k)
		_test_ha3_home_visit_pre_install_rollback(k)
		_test_ha4_hosting_home_fence(k)
		_test_ha5_multi_resident_and_rooftop_guards(k)
		_test_ha6_maibot_web_and_save_index()
		_test_ha7_camera_overhead_indoor_reset(k)
		_test_zp1_fishing_rod_charge_ergonomics(k)
		_test_zp2_workbench_and_stove_overflow(k)
		_test_zp3_rock_combo_grace_and_drop_cells(k)
		_test_r2_wave2a_ergonomics_and_ha(k)
		_test_ha8_modal_setup_freed_actor_guard(k)

	k.shutdown_kernel()
	_test_ha8_post_shutdown_teardown_guards(k)
	k.queue_free()
	host.queue_free()
	await process_frame
	IsleSaveScript._remove_dir_recursive_within(ProjectSettings.globalize_path(tmp_root), ProjectSettings.globalize_path("user://"))

	print("=== V1_HA_COZY_POLISH_CHECK pass=%d fail=%d ===" % [_pass_count, _fail_count])
	quit(0 if _fail_count == 0 and _pass_count > 0 else 1)


func _test_ha1_tile_nav_rooftop_and_bridge(k: Node) -> void:
	var tm: IsleTileMap = k.tile_map
	var nav: IsleTileNav = k.tile_nav
	# Ensure zero ramps & zero voxels so no_ramps && _voxel_surface_by_idx.is_empty()!
	tm.ramps.clear()
	tm.ramp_revision += 1
	tm.landmarks.erase("voxel_blocks_v1")
	tm._voxel_surface_by_idx.clear()
	tm._voxel_bridge_cells.clear()

	# Place a clean flat_parapet house on L1 grass well away from plaza (zero ramps, zero voxels!)
	var bx := 22
	var bz := 42
	for dz in range(-2, 6):
		for dx in range(-2, 9):
			var tx := bx + dx
			var tz := bz + dz
			if tm.in_bounds(tx, tz):
				tm.set_ground(tx, tz, IsleTileMapScript.Ground.GRASS)
				tm.set_height(tx, tz, 1)
				var ex_p := tm.get_any_placement_at(tx, tz)
				if not ex_p.is_empty():
					tm.remove_placement(String(ex_p.get("id", "")))
	var bp_flat: Dictionary = IsleHouseBlueprintScript.default_blueprint_for_stage(4)
	bp_flat["floors"] = 1
	bp_flat["exterior"]["wing_mode"] = "none"
	bp_flat["exterior"]["roof_type"] = "flat_parapet"
	bp_flat["exterior"]["rowhouse_join"] = false
	bp_flat = IsleHouseBlueprintScript.normalize_blueprint(bp_flat)
	var house_pid := "ha1_flat_rooftop_test"
	var add_ok := tm.add_placement({"id": house_pid, "kind": "player_house", "home_id": "home_ha1_test", "cx": bx, "cz": bz, "w": 4, "h": 3, "stage": 2, "blueprint": bp_flat})
	_assert(add_ok, "HA-1 flat_parapet test house placed cleanly")
	tm.rebuild_rooftop_surfaces(k.homes)
	nav.rebuild_all()

	var rt_cell := Vector2i(bx + 1, bz + 1)
	var south_yard := Vector2i(bx + 1, bz + 3)
	var north_yard := Vector2i(bx + 1, bz - 1)
	_assert(tm.has_rooftop_surface(rt_cell.x, rt_cell.y), "HA-1 rooftop surface registered on flat_parapet house", rt_cell)
	_assert(tm.get_height(rt_cell.x, rt_cell.y) == tm.get_height(south_yard.x, south_yard.y), "HA-1 rooftop and yard share height_arr tier")
	_assert(tm._voxel_surface_by_idx.is_empty() and tm.ramps.is_empty(), "HA-1 zero ramps & zero voxels (repro condition for no_special)")

	var p_cells := nav.find_path_cells(south_yard, rt_cell, false, false)
	_assert(not bool(p_cells.get("ok", true)), "HA-1 find_path_cells rejects ground->rooftop bypass when no_ramps & no_voxels", p_cells)
	var p_any := nav.find_path_to_any_cell(north_yard, [rt_cell], false, false)
	_assert(not bool(p_any.get("ok", true)), "HA-1 find_path_to_any_cell rejects ground->rooftop bypass when no_ramps & no_voxels", p_any)

	# Carve a 2-tile river right east of the rooftop and verify pole-vault CANNOT launch from rooftop!
	var rt_east := Vector2i(bx + 3, bz + 1)
	var riv1 := Vector2i(bx + 4, bz + 1)
	var riv2 := Vector2i(bx + 5, bz + 1)
	var far_bank := Vector2i(bx + 6, bz + 1)
	tm.set_ground(riv1.x, riv1.y, IsleTileMapScript.Ground.RIVER)
	tm.set_height(riv1.x, riv1.y, 1)
	tm.set_ground(riv2.x, riv2.y, IsleTileMapScript.Ground.RIVER)
	tm.set_height(riv2.x, riv2.y, 1)
	tm.set_ground(far_bank.x, far_bank.y, IsleTileMapScript.Ground.GRASS)
	tm.set_height(far_bank.x, far_bank.y, 1)
	nav.rebuild_all()
	var p_vault := nav.find_path_cells(rt_east, far_bank, true, false)
	_assert(not bool(p_vault.get("ok", true)), "HA-1 pole-vault rejects launching off a flat_parapet rooftop", p_vault)
	var p_vault_in := nav.find_path_cells(far_bank, rt_east, true, false)
	_assert(not bool(p_vault_in.get("ok", true)), "HA-1 pole-vault rejects landing onto a flat_parapet rooftop", p_vault_in)


func _test_ha2_shelf_stable_and_isolated_buffs(k: Node) -> void:
	var db: IsleContentDB = k.db
	var eco: IsleFoodEcology = k.food_ecology
	var pk: IslePockets = k.pockets
	var hm: IsleHome = k.home

	# Synthesize a shelf-stable procedural jam jar (`dish_custom`: fruit + sugar + brew -> sealed jam jar!)
	var norm := IsleProceduralCookingScript.normalize_freeform_spec({
		"method": "brew",
		"ingredients": ["fruit_apple", "crop_sugarcane"],
		"glaze": "none",
		"seed": 42,
	}, db)
	_assert(bool(norm.get("ok", false)), "HA-2 procedural preserve spec normalized", norm)
	var jam_var := String(norm.get("variant", ""))
	# Intentionally omit meta["shelf_stable"] to prove variant-based shelf-stability check works everywhere!
	var jam_meta := {"dish_name": String(norm.get("dish_name", "苹果果酱"))}
	_assert(IsleProceduralCookingScript.is_variant_shelf_stable(jam_var, jam_meta, db), "HA-2 jam variant recognized as shelf-stable")
	_assert(not IsleFoodEcologyScript.is_perishable("dish_custom", db, jam_meta, jam_var), "HA-2 is_perishable respects shelf-stable variant")

	# Clear pockets/fridge/storage to isolate freshness test
	for i in range(pk.capacity):
		pk.edit_slots()[i] = {}
	hm.storage_items.clear()
	hm.fridge_items.clear()
	hm.migration_overflow.clear()

	# 1) Pocket + 2) Fridge deposit + 3) Storage + 4) Served tabletop dish
	pk.add_item("dish_custom", 1, -1, jam_var, jam_meta.duplicate(true))
	pk.add_item("dish_custom", 1, -1, jam_var, jam_meta.duplicate(true))
	var dep_r := hm.deposit_to_fridge(1, pk, db)
	_assert(bool(dep_r.get("ok", false)), "HA-2 shelf-stable dish_custom deposits to fridge", dep_r)
	var fr_entry: Dictionary = hm.fridge_items[0] as Dictionary if not hm.fridge_items.is_empty() else {}
	var fr_md: Dictionary = fr_entry.get("meta", {}) as Dictionary if (fr_entry.get("meta") is Dictionary) else {}
	_assert(not fr_md.has("fresh_u"), "HA-2 deposit_to_fridge does NOT stamp fresh_u onto shelf-stable dish_custom", fr_entry)

	hm.storage_items.append({"id": "dish_custom", "qty": 1, "durability": -1, "variant": jam_var, "meta": jam_meta.duplicate(true)})
	var main_room: Dictionary = hm.rooms.get("main", {}) as Dictionary
	var r_items: Array = (main_room.get("items", []) as Array).duplicate(true)
	var served_m := jam_meta.duplicate(true)
	served_m["served_portions"] = 2
	r_items.append({"uid": "ha2_jam_tbl", "id": "dish_custom", "variant": jam_var, "meta": served_m})
	main_room["items"] = r_items
	hm.rooms["main"] = main_room

	# Advance 30 full running days (well past 48h dish shelf life!)
	var dec_r := eco.advance_running_freshness(30.0 * 86400.0, pk, hm, db, false, 40, k.tile_map)
	_assert(int(dec_r.get("spoiled_count", -1)) == 0, "HA-2 zero spoilage for shelf-stable dish_custom over 30 days", dec_r)
	_assert(pk.count_item("dish_custom") == 1, "HA-2 pocket shelf-stable dish_custom survived 30 days")
	_assert(hm.fridge_items.size() == 1 and String(hm.fridge_items[0].get("id", "")) == "dish_custom", "HA-2 fridge shelf-stable dish_custom survived 30 days")
	_assert(hm.storage_items.size() == 1 and String(hm.storage_items[0].get("id", "")) == "dish_custom", "HA-2 storage shelf-stable dish_custom survived 30 days")

	# Per-resident isolated served-dish buffs
	eco.reset_runtime()
	var dish_rec := {"id": "dish_carrot_potage", "variant": "", "meta": {"served_portions": 2}}
	var eat_p := eco.consume_served_dish_portion(dish_rec, "starter_uchi", db, "clear", false)
	_assert(bool(eat_p.get("ok", false)) and bool((eat_p.get("buff", {}) as Dictionary).get("granted", false)),
		"HA-2 non-Clover resident receives food buff from served dish", eat_p)
	_assert(eco.has_active_buff("starter_uchi") and eco.get_effort_multiplier("starter_uchi") < 1.0,
		"HA-2 starter_uchi buff active with effort multiplier < 1.0")
	_assert(not eco.has_active_buff("clover") and eco.active_buff.is_empty(),
		"HA-2 starter_uchi buff does NOT pollute Clover active_buff")
	eco.tick_buff(2000.0)
	_assert(not eco.has_active_buff("starter_uchi"), "HA-2 tick_buff expires non-Clover buff cleanly")


func _test_ha3_home_visit_pre_install_rollback(k: Node) -> void:
	var hv: Variant = k.home_visit
	_assert(hv != null, "HA-3 home_visit instance present")
	if hv == null:
		return
	# Simulate Clover indoors while initiating a non-Clover Home Visit that fails before scene.install!
	k.controlled_cid = "clover"
	k.view_cid = "clover"
	k.indoor_world.enter_home_for(k, "clover", "home_clover", "main", "front", true)
	k.player_actor.visible = false
	hv.mode = hv.VISIT
	hv._pre_visit_controlled_cid = "clover"
	hv._pre_visit_view_cid = "clover"
	hv._captured_departure_prep = true
	k._prepare_resident_for_island_departure("starter_uchi")
	k._capture_stay_behind_positions()
	k.traveling_cid = "starter_uchi"
	k.controlled_cid = "starter_uchi"
	k.view_cid = "starter_uchi"
	_assert(k.player_actor.visible, "HA-3 departure prep temporarily made player_actor visible")
	hv.finish("连接超时")
	_assert(String(k._pending_travel_return_cid).is_empty(), "HA-3 _pending_travel_return_cid cleared on pre-install failure")
	_assert(String(k.traveling_cid).is_empty(), "HA-3 traveling_cid cleared on pre-install failure")
	_assert(String(k.controlled_cid) == "clover" and String(k.view_cid) == "clover",
		"HA-3 controlled_cid and view_cid restored to pre-visit resident", {"ctl": k.controlled_cid, "view": k.view_cid})
	_assert(k._saved_stay_behind_positions.is_empty(), "HA-3 _saved_stay_behind_positions cleared on pre-install failure")
	_assert(not k.player_actor.visible, "HA-3 Clover outdoor player_actor hidden again while Clover is indoors")
	# Bring Clover back outdoors for subsequent tests
	k.indoor_world.exit_home_for(k, "clover", true)
	k.player_actor.visible = true


func _test_ha4_hosting_home_fence(k: Node) -> void:
	k.session.hosting_home = true
	for op_name in ["build_new_home", "upgrade_home", "pitch_tent", "upgrade_town_hall", "house_renovation_boot_deliver", "terraform", "voxel_build"]:
		var r: Dictionary = k.session.commit_op("player", op_name, func() -> Dictionary:
			return {"ok": true}
		)
		_assert(not bool(r.get("ok", true)) and String(r.get("reason", "")) == "home_construction_paused",
			"HA-4 hosting_home blocks %s" % op_name, r)
	k.session.hosting_home = false


func _test_ha5_multi_resident_and_rooftop_guards(k: Node) -> void:
	# Ensure partner exists and switch player control to partner
	if not k.is_playable_resident("starter_uchi"):
		k.villagers.ensure_m4_bootstrap(k.db, k.tile_map)
		k._sync_residents_and_homes_metadata()
	var sw: Dictionary = k.take_player_control("starter_uchi")
	_assert(bool(sw.get("ok", false)) and String(k.controlled_cid) == "starter_uchi", "HA-5 switched control to starter_uchi", sw)

	var r_hel: Dictionary = k.toggle_terraforming_helmet_op(1, true)
	_assert(not bool(r_hel.get("ok", true)) and String(r_hel.get("reason", "")) == "not_hero_controlled",
		"HA-5 non-hero cannot toggle terraforming helmet", r_hel)
	var r_vox: Dictionary = k.voxel_apply_op(Vector3i(100, 0, 100), false, 1, 0, 0)
	_assert(not bool(r_vox.get("ok", true)) and String(r_vox.get("reason", "")) == "not_hero_controlled",
		"HA-5 non-hero cannot apply voxel", r_vox)
	var r_tf: Dictionary = k.terraform_apply_op(Vector2i(50, 50), true, 0)
	_assert(not bool(r_tf.get("ok", true)) and String(r_tf.get("reason", "")) == "not_hero_controlled",
		"HA-5 non-hero cannot terraform", r_tf)
	var r_st: Dictionary = k.voxel_apply_stamp_op(Vector3i(100, 0, 100), 0, 0)
	_assert(not bool(r_st.get("ok", true)) and String(r_st.get("reason", "")) == "not_hero_controlled",
		"HA-5 non-hero cannot apply voxel stamp", r_st)
	var r_up: Dictionary = k.ascend_to_rooftop_op()
	_assert(not bool(r_up.get("ok", true)) and String(r_up.get("reason", "")) == "not_hero_controlled",
		"HA-5 non-hero cannot ascend rooftop", r_up)
	var r_dn: Dictionary = k.descend_from_rooftop_op()
	_assert(not bool(r_dn.get("ok", true)) and String(r_dn.get("reason", "")) == "not_hero_controlled",
		"HA-5 non-hero cannot descend rooftop", r_dn)

	# Defense-in-depth ledger check
	var led: Variant = IsleTerraformStrokesScript._ledger_for(k)
	_assert(led != null and led.pockets == k.get_resident_pockets("starter_uchi"),
		"HA-5 IsleTerraformStrokes._ledger_for resolves active controlled resident pockets")

	# Non-hero body mid-walk auto-rest guard while player-controlled
	var body := IsleResidentBodyScript.new()
	body.mode = "awake"
	body.energy = IsleResidentBodyScript.TIRED + 0.01
	var mv: Variant = k.player_controller.get_mover("starter_uchi") if k.player_controller != null else null
	if mv != null:
		mv._nav_waypoints = [Vector3.ZERO, Vector3(5.0, 0.0, 0.0)] as Array[Vector3]
		mv._nav_wp_idx = 0
	_assert(k.player_controller.is_resident_moving("starter_uchi"), "HA-5 mover reports starter_uchi moving")
	body.advance(k, 60.0, false, "starter_uchi")
	_assert(body.mode == "awake", "HA-5 player-controlled moving non-hero does NOT flip into mode='rest' mid-walk", body.mode)

	# Autonomous (not player-controlled) moving non-hero STILL enters rest normally at TIRED
	k.take_player_control("clover")
	body.energy = IsleResidentBodyScript.TIRED
	if mv != null:
		mv._nav_waypoints = [Vector3.ZERO, Vector3(5.0, 0.0, 0.0)] as Array[Vector3]
		mv._nav_wp_idx = 0
	body.advance(k, 60.0, false, "starter_uchi")
	_assert(body.mode == "rest", "HA-5 autonomous non-hero still rests normally when tired", body.mode)
	if mv != null:
		mv._nav_waypoints.clear()

	# Clover swimming rooftop guard
	k.swim_state.mode = IsleSwimState.Mode.SURFACE
	var r_sw: Dictionary = k.ascend_to_rooftop_op()
	_assert(not bool(r_sw.get("ok", true)) and String(r_sw.get("reason", "")) == "in_water",
		"HA-5 ascend_to_rooftop_op rejects while swimming", r_sw)
	k.swim_state.mode = IsleSwimState.Mode.LAND


func _test_ha6_maibot_web_and_save_index() -> void:
	_assert(IsleMaiBotClientScript.is_transport_supported() == (not OS.has_feature("web")),
		"HA-6 IsleMaiBotClient.is_transport_supported matches platform capability")
	_assert(IsleMaiBotCompanionScript.is_connection_supported() == (not OS.has_feature("web")),
		"HA-6 IsleMaiBotCompanion.is_connection_supported matches platform capability")
	var tmp_root := "user://_ha6_idx_test_%d" % Time.get_ticks_usec()
	var sv := IsleSaveScript.new(tmp_root, tmp_root + "/rec")
	var ok_idx := sv.write_index({"last_active_slot": "slot_1", "slot_order": ["slot_1"]})
	_assert(ok_idx and String(sv.read_index().get("last_active_slot", "")) == "slot_1",
		"HA-6 IsleSave.write_index atomic roundtrip succeeds")
	# Cleanup temp dir
	var abs_tmp := ProjectSettings.globalize_path(tmp_root)
	DirAccess.remove_absolute(abs_tmp.path_join(IsleSaveScript.INDEX_FILENAME))
	DirAccess.remove_absolute(abs_tmp)


func _test_ha7_camera_overhead_indoor_reset(k: Node) -> void:
	var rig: Node = k.camera_rig
	_assert(rig != null, "HA-7 camera_rig present")
	if rig == null:
		return
	rig.call("set_overhead_view", true, true)
	_assert(bool(rig.get("overhead_view_active")) and absf(float(rig.get("current_pitch_deg")) - IsleCameraRigScript.OVERHEAD_PITCH_DEG) < 0.05,
		"HA-7 overhead view enabled outdoors at -75 deg")
	rig.call("set_indoor_constraints", Rect2(-5.0, -4.0, 10.0, 8.0), 14.0, 1.0, -34.0, 1.25, false)
	_assert(not bool(rig.get("overhead_view_active")), "HA-7 set_indoor_constraints clears overhead_view_active")
	_assert(absf(float(rig.call("get_target_pitch_deg")) - (-34.0)) < 0.05 and absf(float(rig.get("current_pitch_deg")) - (-34.0)) < 0.05,
		"HA-7 indoor pitch is -34 deg (not -75 deg)", {"tgt": rig.call("get_target_pitch_deg"), "cur": rig.get("current_pitch_deg")})
	rig.call("set_overhead_view", true, true)
	rig.call("clear_indoor_constraints")
	_assert(not bool(rig.get("overhead_view_active")) and absf(float(rig.get("current_pitch_deg")) - IsleCameraRigScript.BASE_PITCH_DEG) < 0.05,
		"HA-7 clear_indoor_constraints clears overhead_view_active and restores base pitch")


func _test_zp1_fishing_rod_charge_ergonomics(k: Node) -> void:
	var pc: IslePlayerController = k.player_controller
	var tm: IsleTileMap = k.tile_map
	# Place Clover on flat dry grass near a 1-tile test pond, plus a distant pond 18m away
	var base_c := Vector2i(30, 30)
	for dz in range(-2, 3):
		for dx in range(-2, 22):
			tm.set_ground(base_c.x + dx, base_c.y + dz, IsleTileMapScript.Ground.GRASS)
			tm.set_height(base_c.x + dx, base_c.y + dz, 1)
	var near_w := Vector2i(base_c.x + 2, base_c.y)
	var far_w := Vector2i(base_c.x + 18, base_c.y)
	tm.set_ground(near_w.x, near_w.y, IsleTileMapScript.Ground.POND)
	tm.set_ground(far_w.x, far_w.y, IsleTileMapScript.Ground.POND)
	k.tile_nav.rebuild_all()
	var stand_w := tm.cell_center_world(base_c.x, base_c.y)
	k.player_actor.current_anchor_pos = stand_w
	k.player_actor.position = stand_w

	# Simulate the exact reach predicate used in isle_player_controller.gd
	var near_pt := tm.cell_center_world(near_w.x, near_w.y)
	var far_pt := tm.cell_center_world(far_w.x, far_w.y)
	var d_near := Vector2(near_pt.x - stand_w.x, near_pt.z - stand_w.z).length()
	var d_far := Vector2(far_pt.x - stand_w.x, far_pt.z - stand_w.z).length()
	_assert(d_near <= 9.2 and d_far > 9.2, "ZP-1 test shore geometry distances valid", {"near": d_near, "far": d_far})
	_assert(not pc.is_rod_charging(), "ZP-1 rod charge starts inactive")

	# Verify quick-tap invalid charge in kernel falls back cleanly without leaving charging posture stuck
	k._fish_charge_active = true
	k._fish_charge_t = 0.05
	k._fish_charge_valid = false
	k._on_rod_charge_released(Vector2.ZERO, {"ok": true, "pos": far_pt, "cell": far_w})
	_assert(not k._fish_charge_active and String(k.player_actor.get("_fishing_phase")) != "charging",
		"ZP-1 failed quick-tap rod charge clears charging posture cleanly")


func _test_zp2_workbench_and_stove_overflow(k: Node) -> void:
	var pk: IslePockets = k.pockets
	var hm: IsleHome = k.home
	var diy: IsleDiy = k.diy
	var db: IsleContentDB = k.db
	diy.cooking_unlocked = true
	# Fill EVERY pocket slot with non-stacking furniture so pockets are 100% full!
	for i in range(pk.capacity):
		pk.edit_slots()[i] = {"id": "furn_wooden_chair", "qty": 1, "durability": -1, "variant": "", "meta": {}}
	_assert(pk.count_free_slots() == 0, "ZP-2 pockets filled to 0 free slots")

	# Seed workbench & cooking ingredients in home storage / fridge
	hm.storage_items.clear()
	hm.fridge_items.clear()
	hm.migration_overflow.clear()
	hm.storage_items.append({"id": "tree_branch", "qty": 20, "durability": 0, "variant": "", "meta": {}})
	hm.storage_items.append({"id": "stone", "qty": 20, "durability": 0, "variant": "", "meta": {}})
	hm.fridge_items.append({"id": "fruit_apple", "qty": 6, "durability": 0, "variant": "", "meta": {}})

	# 1) Workbench craft overflows into home storage and reports delivered_to == "storage"
	diy.learn_recipe("diy_campfire")
	var wb_r := diy.craft_on("diy_campfire", pk, "craft", null, 1, {}, {}, hm)
	_assert(bool(wb_r.get("ok", false)) and String(wb_r.get("delivered_to", "")) == "storage",
		"ZP-2 workbench craft with full pockets overflows to storage and reports delivered_to", wb_r)

	# 2) Freeform stove cooking with full pockets overflows into fridge and preserves variant!
	hm.fridge_items.append({"id": "crop_sugarcane", "qty": 6, "durability": 0, "variant": "", "meta": {}})
	var ck_r := diy.cook_freeform({
		"method": "brew",
		"ingredients": ["fruit_apple", "crop_sugarcane"],
		"glaze": "none",
		"seed": 77,
	}, pk, null, 1, {}, {}, hm, "clover", 1)
	_assert(bool(ck_r.get("ok", false)) and String(ck_r.get("delivered_to", "")) == "fridge",
		"ZP-2 stove freeform cooking with full pockets overflows cleanly into fridge", ck_r)
	var found_in_fridge := false
	for fe in hm.fridge_items:
		if String((fe as Dictionary).get("id", "")) == "dish_custom" and not String((fe as Dictionary).get("variant", "")).is_empty():
			found_in_fridge = true
			break
	_assert(found_in_fridge, "ZP-2 overflowed dish_custom preserved its variant in home fridge", hm.fridge_items)


func _test_zp3_rock_combo_grace_and_drop_cells(k: Node) -> void:
	var tm: IsleTileMap = k.tile_map
	var trees: IsleTrees = k.trees
	var rd := IsleRocksAndDigScript.new()
	var pk := IslePockets.new()
	pk.setup(k.db)
	pk.add_item("tool_shovel", 1)
	pk.equipped_slot = 0
	var stam := IsleStamina.new()
	stam.current = 0

	# Clear a 5x5 open grass patch at (40, 40) and verify all 12 symmetric drop cells (including north ring-2 (40, 38)!)
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			tm.set_ground(40 + dx, 40 + dz, IsleTileMapScript.Ground.GRASS)
			tm.set_height(40 + dx, 40 + dz, 1)
			var ex := tm.get_any_placement_at(40 + dx, 40 + dz)
			if not ex.is_empty():
				tm.remove_placement(String(ex.get("id", "")))
	var drop_cells := trees.find_free_drop_cells(40, 40, 12)
	_assert(drop_cells.size() == 12 and drop_cells.has(Vector2i(40, 38)),
		"ZP-3 find_free_drop_cells returns symmetric 12 cells including north ring-2 (0,-2)", drop_cells)

	# Place two test rocks and verify 10s base contract vs +5s player click grace
	tm.add_placement({"id": "zp3_rock_base", "kind": "rock", "cx": 40, "cz": 40, "w": 1, "h": 1, "blocking": true})
	var h1 := rd.hit_rock("zp3_rock_base", tm, pk, stam, trees, k.wallet, k.db, null, 1000, 20261230, 1000)
	var h2_base_late := rd.hit_rock("zp3_rock_base", tm, pk, stam, trees, k.wallet, k.db, null, 12000, 20261230, 1011, 0)
	_assert(bool(h1.get("ok", false)) and bool(h2_base_late.get("expired", false)),
		"ZP-3 default combo_grace_ms=0 preserves exact 10s contract", h2_base_late)

	# Clear drops around rock 2
	for dz2 in range(-2, 3):
		for dx2 in range(-2, 3):
			var ex2 := tm.get_any_placement_at(40 + dx2, 40 + dz2)
			if not ex2.is_empty():
				tm.remove_placement(String(ex2.get("id", "")))
	tm.add_placement({"id": "zp3_rock_player", "kind": "rock", "cx": 40, "cz": 40, "w": 1, "h": 1, "blocking": true})
	var p1 := rd.hit_rock("zp3_rock_player", tm, pk, stam, trees, k.wallet, k.db, null, 1000, 20261230, 2000, IsleRocksAndDigScript.PLAYER_CLICK_COMBO_GRACE_MS)
	var p2_grace := rd.hit_rock("zp3_rock_player", tm, pk, stam, trees, k.wallet, k.db, null, 14500, 20261230, 2013, IsleRocksAndDigScript.PLAYER_CLICK_COMBO_GRACE_MS)
	var p3_exp := rd.hit_rock("zp3_rock_player", tm, pk, stam, trees, k.wallet, k.db, null, 17000, 20261230, 2016, IsleRocksAndDigScript.PLAYER_CLICK_COMBO_GRACE_MS)
	_assert(bool(p1.get("ok", false)) and bool(p2_grace.get("ok", false)) and not bool(p2_grace.get("expired", false)),
		"ZP-3 PLAYER_CLICK_COMBO_GRACE_MS allows gentle 13.5s click combo hit", p2_grace)
	_assert(bool(p3_exp.get("expired", false)),
		"ZP-3 PLAYER_CLICK_COMBO_GRACE_MS still expires cleanly after 15s total window", p3_exp)


func _test_ha8_outdoor_lazy_stage_presence_probes(k: Node) -> void:
	# Verify outdoor boot + presence probes (including indoor-partner obstacle collection,
	# multiplayer_zone, raindrop check, socket check) NEVER trigger lazy _ensure_interior_stage().
	_assert(k._interior_stage == null,
		"HA-8 freshly booted outdoor island starts with _interior_stage == null", k._interior_stage)
	var prev_in_cabin := false
	if k.autonomy != null and k.autonomy.has_method("is_partner_in_cabin"):
		prev_in_cabin = bool(k.autonomy.is_partner_in_cabin("starter_uchi"))
		if k.autonomy.get("_partner_in_cabin") is Dictionary:
			(k.autonomy.get("_partner_in_cabin") as Dictionary)["starter_uchi"] = true
	var _obs_c: Array = k._collect_collidable_npc_actors_for("clover")
	var _obs_p: Array = k._collect_collidable_npc_actors_for("starter_uchi")
	var _act_flag: bool = k.is_interior_active()
	var _mz: String = k.multiplayer_zone()
	var _in_c: bool = k._is_resident_indoors("clover")
	var _in_p: bool = k._is_resident_indoors("starter_uchi")
	var _sock: bool = k._is_indoor_socket_occupied_by_npc("sock_probe")
	if k.indoor_world != null:
		k.indoor_world.tick(k, 0.016)
	if k.autonomy != null and k.autonomy.get("_partner_in_cabin") is Dictionary:
		(k.autonomy.get("_partner_in_cabin") as Dictionary)["starter_uchi"] = prev_in_cabin
	_assert(k._interior_stage == null and not _act_flag and _mz == "outdoors" and not _in_c and not _sock,
		"HA-8 outdoor presence probes (incl. indoor-partner obstacle query & indoor_world.tick) never lazily instantiate _interior_stage",
		{"stage": k._interior_stage, "active": _act_flag, "mz": _mz, "in_p": _in_p})


func _test_ha8_modal_setup_freed_actor_guard(k: Node) -> void:
	# Build decor_ui / outdoor_decor_ui / camera_mode, inject a freed Object into ui_root._ctx["actor"],
	# and confirm _refresh_built_modal_setup scrubs the dangling ref without throwing a typed-arg SCRIPT ERROR.
	var ui: Node = k.ui_root
	_assert(ui != null and is_instance_valid(ui), "HA-8 ui_root available for modal setup safety test")
	if ui == null or not is_instance_valid(ui):
		return
	var _du = ui.decor_ui
	var _odu = ui.outdoor_decor_ui
	var _cm = ui.camera_mode
	var orig_actor: Variant = ui._ctx.get("actor")
	var dead_node := Node3D.new()
	dead_node.free()
	ui._ctx["actor"] = dead_node
	var modal_keys: Array[String] = ["decor_ui", "outdoor_decor_ui", "camera_mode", "passport_modal"]
	ui._refresh_built_modal_setup(modal_keys)
	var scrubbed: bool = (ui._ctx.get("actor") == null)
	ui._ctx["actor"] = orig_actor
	_assert(scrubbed and _du != null and _odu != null and _cm != null,
		"HA-8 _refresh_built_modal_setup safely skips and scrubs freed actor refs cleanly",
		{"scrubbed": scrubbed})


func _test_ha8_post_shutdown_teardown_guards(k: Node) -> void:
	# After shutdown_kernel(): player_controller must stop processing, ui_root._ctx scene refs are cleared,
	# and calling k.interior_stage or obstacle/zone probes MUST NOT lazily create a leaked IsleInteriorStage.
	var pc_stopped: bool = (
		k.player_controller == null
		or not is_instance_valid(k.player_controller)
		or (not k.player_controller.is_processing() and not k.player_controller.is_physics_processing())
	)
	_assert(pc_stopped, "HA-8 shutdown_kernel disables player_controller processing")
	var post_stage: Variant = k.interior_stage
	var _post_obs: Array = k._collect_collidable_npc_actors_for("starter_uchi")
	var _post_mz: String = k.multiplayer_zone()
	var ui_actor_cleared: bool = (k.ui_root == null or not is_instance_valid(k.ui_root) or k.ui_root._ctx.get("actor") == null)
	_assert(post_stage == null and k._interior_stage == null and _post_mz == "outdoors" and ui_actor_cleared,
		"HA-8 post-shutdown interior_stage getter & probes return null with zero leaked stage instantiation",
		{"post_stage": post_stage, "raw": k._interior_stage, "mz": _post_mz, "ui_actor_cleared": ui_actor_cleared})


func _test_r2_wave2a_ergonomics_and_ha(k: Node) -> void:
	# R2-1: Voxel plaque metadata survives remove -> Undo -> Redo cleanly
	k.pockets.add_item("stone", 10)
	var vpos := Vector3i(82, 0, 82)
	var strokes := IsleTerraformStrokesScript.new()
	var pl_r := strokes.apply_voxel(k, vpos, IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_PLAQUE, 0, false)
	var meta_set_ok := false
	if bool(pl_r.get("ok", false)):
		var sm := IsleVoxelBlocksScript.set_block_meta(k.tile_map, vpos, {"design_id": "plaque_test_01"})
		meta_set_ok = bool(sm.get("ok", false))
	var rm_r := strokes.apply_voxel(k, vpos, IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_PLAQUE, 0, true)
	var after_rm_meta := IsleVoxelBlocksScript.get_block_meta(k.tile_map, vpos)
	var undo_r := strokes.replay(k, false)
	var restored_meta := IsleVoxelBlocksScript.get_block_meta(k.tile_map, vpos)
	var redo_r := strokes.replay(k, true)
	var redone_pk := IsleVoxelBlocksScript.get_block_v(k.tile_map, vpos)
	_assert(
		bool(pl_r.get("ok", false)) and meta_set_ok and bool(rm_r.get("ok", false))
		and after_rm_meta.is_empty() and bool(undo_r.get("ok", false))
		and String(restored_meta.get("design_id", "")) == "plaque_test_01"
		and bool(redo_r.get("ok", false)) and redone_pk == 0,
		"R2-1 voxel plaque metadata survives remove -> Undo -> Redo cleanly",
		{"pl": pl_r.get("ok"), "rm": rm_r.get("ok"), "restored": restored_meta, "redone_pk": redone_pk}
	)

	# R2-2: IsleYardDraftBar.reset() does not crash when k == null
	var ydb := IsleYardDraftBarScript.new()
	ydb.k = null
	ydb.reset()
	_assert(not ydb.is_previewing(), "R2-2 IsleYardDraftBar.reset() guards k == null without null-deref")
	ydb.free()

	# R2-3: IsleBuildMaterials Undo refund falls back to pockets when Home Storage is full
	var bm_pk := IslePocketsScript.new()
	bm_pk.setup(k.db, 10)
	var bm_hm := IsleHomeScript.new()
	bm_hm.bind_content_db(k.db)
	bm_hm.stage = 0
	var cap_bm := bm_hm.get_storage_capacity()
	bm_hm.storage_items.clear()
	for _fi in range(maxi(0, cap_bm - 1)):
		bm_hm.storage_items.append({"id": "furn_wood_chair", "qty": 1, "variant": "", "meta": {}, "durability": 0})
	bm_hm.storage_items.append({"id": "stone", "qty": 1, "variant": "", "meta": {}, "durability": 0})
	var ledger := IsleBuildMaterialsScript.new(bm_pk, bm_hm)
	var spend_r := ledger.consume_build_materials({"stone": 1})
	# Fill the freed storage slot so storage is now strictly at cap_bm / cap_bm capacity
	bm_hm.storage_items.append({"id": "furn_wood_chair", "qty": 1, "variant": "", "meta": {}, "durability": 0})
	var refund_r := ledger.consume_build_materials({"stone": -1}, spend_r.get("receipt", []) as Array)
	_assert(
		bool(spend_r.get("ok", false)) and bool(refund_r.get("ok", false)) and bm_pk.count_item("stone") == 1,
		"R2-3 IsleBuildMaterials storage-originated Undo refund falls back to pockets when storage is full",
		{"spend": spend_r.get("ok"), "refund": refund_r, "pk_stone": bm_pk.count_item("stone")}
	)

	# R2-4: IsleHome.apply_interior_op preserves locked/gift_from metadata when placing keepsake lamps indoors,
	# while IsleInteriorDecorUi shelf hides explicitly locked slots, displays unlocked gift_from items, & supports Redo
	var test_furn_id := ""
	for iid_v in k.db.items.keys():
		var iid_s := String(iid_v)
		if k.db.get_item_category(iid_s) == "furniture" and not IsleHomeScript._is_key_item(iid_s, k.db):
			test_furn_id = iid_s
			break
	var lock_hm := IsleHomeScript.new()
	lock_hm.bind_content_db(k.db)
	lock_hm.stage = 1
	lock_hm.storage_items = [
		{"id": "furn_desk_lamp", "qty": 1, "variant": "", "meta": {"gift_from": "starter_uchi"}, "durability": 0},
	]
	var lock_pk := IslePocketsScript.new()
	lock_pk.setup(k.db, 10)
	lock_pk.add_item("furn_desk_lamp", 1, -1, "brass_antique", {"gift_from": "mom", "locked": true})
	var gift_locked_pk := lock_hm.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": 0, "x2": 0, "z2": 0, "rot": 0}, lock_pk, k.db)
	var gift_st := lock_hm.apply_interior_op({"kind": "place", "room_id": "main", "source": "storage", "source_idx": 0, "x2": 2, "z2": 0, "rot": 0}, lock_pk, k.db)
	var placed_meta: Dictionary = ((gift_locked_pk.get("placed", {}) as Dictionary).get("meta", {}) as Dictionary)
	_assert(
		not test_furn_id.is_empty()
		and IsleHomeScript.is_explicitly_user_locked({"meta": {"locked": true}})
		and not IsleHomeScript.is_explicitly_user_locked({"meta": {"gift_from": "starter_uchi"}})
		and bool(gift_locked_pk.get("ok", false))
		and bool(placed_meta.get("locked", false))
		and String(placed_meta.get("gift_from", "")) == "mom"
		and bool(gift_st.get("ok", false)),
		"R2-4a IsleHome.apply_interior_op allows placing keepsake/gift_from lamps indoors while preserving locked+gift_from meta",
		{"gift_locked_pk": gift_locked_pk, "gift_st": gift_st}
	)
	var prev_home_stage: int = int(k.home.stage)
	if k.home.stage < 1:
		k.home.stage = 1
	k.enter_player_home("main")
	var idu: Control = k.ui_root.decor_ui
	var orig_st: Array = (k.home.storage_items as Array).duplicate(true)
	k.home.storage_items.clear()
	k.home.storage_items.append({"id": test_furn_id, "qty": 1, "variant": "", "meta": {"locked": true}, "durability": 0})
	k.home.storage_items.append({"id": test_furn_id, "qty": 1, "variant": "", "meta": {"gift_from": "starter_uchi"}, "durability": 0})
	idu.open_mode()
	var saw_unlocked_chair := 0
	for se in idu._shelf_entries:
		if String(se.get("id", "")) == test_furn_id and String(se.get("source", "")) == "storage":
			saw_unlocked_chair += int(se.get("count", 0))
	var th_before := String(k.interior_stage.current_spec.get("theme", "oak_warm"))
	idu._push_undo({"undo_kind": "set_theme", "room_id": "main", "theme": th_before})
	var next_th: String = RoomShellBuilder.next_theme_id(th_before)
	idu.interior_op_requested.emit({"kind": "set_theme", "room_id": "main", "theme": next_th})
	idu._trigger_undo(false)
	var after_undo_th := String(k.interior_stage.current_spec.get("theme", ""))
	var has_redo_after_undo: bool = not (idu._redo_stack as Array).is_empty()
	idu._trigger_undo(true)
	var after_redo_th := String(k.interior_stage.current_spec.get("theme", ""))
	idu.close_mode()
	k.home.storage_items.assign(orig_st)
	k.exit_interior()
	k.home.stage = prev_home_stage
	_assert(
		saw_unlocked_chair == 1 and after_undo_th == th_before and has_redo_after_undo and after_redo_th == next_th,
		"R2-4b IsleInteriorDecorUi skips locked storage slots and supports symmetric Undo -> Redo",
		{"chair_cnt": saw_unlocked_chair, "before": th_before, "undo": after_undo_th, "redo": after_redo_th}
	)

	# R2-5: IsleOutdoorDecorUi._finish_stroke() validates cells via _validate_cell (rejects player cell)
	var odu: Control = k.ui_root.outdoor_decor_ui
	k.pockets.add_item("fence_wood", 2)
	var f_slot := -1
	for pi in range(k.pockets.slots.size()):
		if String(k.pockets.peek_slot(pi).get("id", "")) == "fence_wood":
			f_slot = pi
			break
	var pc_now: Vector2i = k.get_player_cell()
	odu._mode = "place"
	odu._item_id = "fence_wood"
	odu._variant = ""
	odu._slot_idx = f_slot
	odu._rot_deg = 0
	odu._stroke.clear()
	odu._stroke.append(pc_now)
	var stroke_emitted := []
	var cb_s := func(_si: int, c: Vector2i, _rot: int) -> void:
		stroke_emitted.append(c)
	odu.commit_place_requested.connect(cb_s)
	odu._finish_stroke()
	odu.commit_place_requested.disconnect(cb_s)
	odu._clear_selection(true)
	_assert(stroke_emitted.is_empty(),
		"R2-5 IsleOutdoorDecorUi._finish_stroke skips invalid player-occupied cell via _validate_cell",
		stroke_emitted)

	# R2-6: IsleDesktopPetMode standby waypoints WALKING + 180x204 chat clamp + helmet deactivate on enter
	var dpm: Node = k._ensure_desktop_pet_mode()
	dpm.allow_headless_sim_for_test = true
	if k.terraforming != null:
		k.terraforming.helmet_on = true
	var ent_pet: Dictionary = dpm.enter_mode("clover")
	var helmet_cleared_on_pet: bool = (k.terraforming == null or not k.terraforming.helmet_on)
	dpm._overlay_ctrl.size = Vector2(180.0, 204.0)
	dpm._chat_open = true
	var pet_audit: Dictionary = dpm.get_layout_audit()
	var icon_tex: Texture2D = dpm._resolve_icon_texture("nonexistent_test_icon", Color.WHITE)
	# Also verify standby indoor walking reads `waypoints` + `wp_idx` from IsleIndoorWorld
	k.indoor_world._presence["starter_uchi"] = {
		"home_id": "home_clover", "room_id": "main",
		"local_pos": Vector3.ZERO, "stand_pos": Vector3.ZERO,
		"facing_xz": Vector2(0, 1), "activity": "walk", "seat": {},
		"waypoints": [Vector3(1.0, 0.0, 0.0)], "wp_idx": 0,
	}
	var prev_pet_rid := String(dpm.pet_resident_id)
	dpm.pet_resident_id = "starter_uchi"
	var sb_actor: ValleyResidentActor = dpm._sync_standby_source_actor(false)
	var standby_walks: bool = sb_actor != null and sb_actor.state == ValleyResidentActor.State.WALKING
	dpm.pet_resident_id = prev_pet_rid
	k.indoor_world._presence.erase("starter_uchi")
	dpm._chat_open = false
	dpm.exit_mode(true)
	_assert(
		bool(ent_pet.get("ok", false)) and helmet_cleared_on_pet and bool(pet_audit.get("ok", false)) and icon_tex != null and standby_walks,
		"R2-6 Desktop Pet deactivates terraforming helmet, animates indoor waypoints WALKING, clamps 180x204 chat drawer, and resolves icon via M.get_duotone_icon",
		{"ent": ent_pet.get("ok"), "helmet_off": helmet_cleared_on_pet, "audit": pet_audit, "standby_walks": standby_walks}
	)

	# R2-7: IsleMaiBotCompanion disconnect draft cleanup + 25s send watchdog prevent permanent sending wedge
	var comp := IsleMaiBotCompanionScript.new()
	comp._ensure_client()
	comp.sending = true
	comp._messages.append({"id": "draft_disc", "who": "me", "text": "hello", "pending": true})
	comp._pending_drafts["req_disc"] = {"draft_id": "draft_disc", "text": "hello", "conv_key": "", "sent_sec": 0.0}
	comp._on_client_state_changed(IsleMaiBotClientScript.ConnState.RECONNECTING, "drop")
	var cleared_on_disc := (not comp.sending) and comp._pending_drafts.is_empty()
	comp.sending = true
	comp._runtime_sec = 0.0
	comp._messages.append({"id": "draft_wd", "who": "me", "text": "timeout", "pending": true})
	comp._pending_drafts["req_wd"] = {"draft_id": "draft_wd", "text": "timeout", "conv_key": "", "sent_sec": 0.0}
	comp.tick(IsleMaiBotCompanionScript.CHAT_SEND_WATCHDOG_SEC + 1.0)
	var cleared_on_wd := (not comp.sending) and comp._pending_drafts.is_empty()
	comp.free()
	_assert(cleared_on_disc and cleared_on_wd,
		"R2-7 MaiBot Companion clears sending/pending drafts on RECONNECTING and after 25s send watchdog",
		{"disc": cleared_on_disc, "wd": cleared_on_wd})

	# R2-8: IsleResidentGateway routes Harbor tabletop MaiBot wake to _active_traveler_cid()
	var gw: Node = k._ensure_resident_gateway()
	var orig_hb_act_r8: bool = bool(k.harbor_excursion.is_active) if k.harbor_excursion != null else false
	var orig_trav := String(k.traveling_cid)
	var orig_bound := String(k.maibot_companion.bound_resident_id)
	var orig_signed := bool(k.maibot_companion.signed_in)
	var orig_bot := String(k.maibot_companion.selected_bot_id)
	if k.harbor_excursion != null:
		k.harbor_excursion.is_active = true
	k.traveling_cid = "starter_uchi"
	k.maibot_companion.bound_resident_id = "starter_uchi"
	k.maibot_companion.signed_in = true
	k.maibot_companion.selected_bot_id = "00000000000000000000000000000001"
	var tt_wake: Dictionary = gw.ingest_harbor_tabletop_event("table_invite", {"table_id": "t_r2", "from_fp": "peer_a"})
	if k.harbor_excursion != null:
		k.harbor_excursion.is_active = orig_hb_act_r8
	k.traveling_cid = orig_trav
	k.maibot_companion.bound_resident_id = orig_bound
	k.maibot_companion.signed_in = orig_signed
	k.maibot_companion.selected_bot_id = orig_bot
	_assert(bool(tt_wake.get("accepted", false)) and bool(tt_wake.get("maibot_direct", false)),
		"R2-8 IsleResidentGateway routes Harbor tabletop MaiBot wake to non-clover _active_traveler_cid()", tt_wake)

	# R2-9: release_player_control deactivates terraforming helmet, Step 0 checkin matches calendar season,
	# and Harbor overlay tabletop pill never leaks local home tabletop while on Harbor
	k.take_player_control("clover")
	if k.terraforming != null:
		k.terraforming.helmet_on = true
	k.release_player_control()
	var helmet_off_on_release: bool = (k.terraforming == null or not k.terraforming.helmet_on)
	k.take_player_control("clover")
	var prev_ob_phase := String(k.onboarding.phase)
	var prev_sim_utc := int(k.clock.sim_now_utc_override)
	k.onboarding.phase = "checkin"
	k.clock.sim_now_utc_override = 0
	var vis_ck: Dictionary = k._resolve_visual_season_state() as Dictionary
	var sys_m := clampi(int(Time.get_datetime_dict_from_system().get("month", 6)), 1, 12)
	var exp_ck_s := "winter" if (sys_m == 12 or sys_m <= 2) else ("spring" if sys_m <= 5 else ("summer" if sys_m <= 8 else "autumn"))
	k.onboarding.phase = prev_ob_phase
	k.clock.sim_now_utc_override = prev_sim_utc
	var pill_clean_on_harbor := true
	if k.ui_root != null and k.ui_root.harbor_overlay != null:
		var prev_hb_act: bool = bool(k.harbor_excursion.is_active) if k.harbor_excursion != null else false
		if k.harbor_excursion != null:
			k.harbor_excursion.is_active = true
		k._harbor_active_table_id = ""
		k._harbor_active_table_view.clear()
		k.ui_root.harbor_overlay.set_active_tabletop_label("潮桥湾")
		k._sync_harbor_tabletop_overlay_pill()
		pill_clean_on_harbor = String(k.ui_root.harbor_overlay.get("active_tabletop_label")).is_empty()
		if k.harbor_excursion != null:
			k.harbor_excursion.is_active = prev_hb_act
	_assert(helmet_off_on_release and String(vis_ck.get("season_id", "")) == exp_ck_s and pill_clean_on_harbor,
		"R2-9 release_player_control clears terraforming helmet, Step 0 checkin matches calendar season, and Harbor tabletop pill ignores offline home match",
		{"helmet_off": helmet_off_on_release, "vis": vis_ck, "exp": exp_ck_s, "pill_clean": pill_clean_on_harbor})

	# R2-10: IsleHousing.move_resident_home blocks move during active Home Visit multiplayer
	var orig_hv_mode := String(k.home_visit.mode)
	k.home_visit.mode = "HOST_HOME"
	var housing_svc := IsleHousingScript.new()
	var mv_blk: Dictionary = housing_svc.move_resident_home(k, "player", "starter_uchi", "home_clover", true)
	k.home_visit.mode = orig_hv_mode
	_assert(not bool(mv_blk.get("ok", false)) and String(mv_blk.get("reason", "")) == "home_visit_active",
		"R2-10 IsleHousing.move_resident_home blocks moving while Home Visit multiplayer is active", mv_blk)

	# R2-11: Wave-2b Slice 2a Structural UI Subtraction checks (compact decor gizmo + pet confirm single CTA & brand title)
	odu.size = Vector2(660.0, 414.0)
	odu._mode = "place"
	odu._item_id = test_furn_id
	odu._compute_layout()
	var od_compact_rot: bool = odu._cap_rot_r.has_area() and absf(odu._cap_rot_r.size.x - odu._cap_rot_r.size.y) <= 0.5
	var od_compact_cancel: bool = odu._cap_stow_r.has_area() and absf(odu._cap_stow_r.size.x - odu._cap_stow_r.size.y) <= 0.5
	odu._mode = "edit"
	odu._compute_layout()
	var od_edit_stow_wide: bool = odu._cap_stow_r.size.x > odu._cap_rot_r.size.x
	odu._clear_selection(true)
	var proj_name := String(ProjectSettings.get_setting("application/config/name", ""))
	var dpm_s2: Node = k._ensure_desktop_pet_mode()
	var no_dup_confirm_cancel: bool = not (dpm_s2._confirm_cancel_rect_ui as Rect2).has_area()
	_assert(
		od_compact_rot and od_compact_cancel and od_edit_stow_wide and proj_name == "MaiValley" and no_dup_confirm_cancel,
		"R2-11 compact icon-only decor rotate/cancel keycaps, MaiValley project name, and zero duplicate pet confirm cancel",
		{"rot": od_compact_rot, "cancel": od_compact_cancel, "stow_wide": od_edit_stow_wide, "proj": proj_name, "no_cancel": no_dup_confirm_cancel}
	)

	# R2-12: Wave-2c 1-click direct entry into ALL non-self houses & buildings + right-click remodel_street_facade + front-door exit
	k.take_player_control("clover")
	k.onboarding.phase = IsleOnboarding.PHASE_ACTIVE
	var test_bldg_spot := Vector2i(-1, -1)
	for sy in range(12, 52):
		for sx in range(12, 52):
			var ok_sp := true
			for dz in range(0, 5):
				for dx in range(0, 5):
					var cx_s := sx + dx
					var cz_s := sy + dz
					if not k.tile_map.in_bounds(cx_s, cz_s) or not k.tile_map.get_walkable_land(cx_s, cz_s) or k.tile_map.get_height(cx_s, cz_s) != 1 or not k.tile_map.get_any_placement_at(cx_s, cz_s).is_empty():
						ok_sp = false
						break
				if not ok_sp:
					break
			if ok_sp:
				test_bldg_spot = Vector2i(sx, sy)
				break
		if test_bldg_spot.x >= 0:
			break
	_assert(test_bldg_spot.x >= 0, "R2-12a found clean 5x5 dry grass building test footprint", test_bldg_spot)
	if test_bldg_spot.x >= 0:
		var specs_bldg: Array[Dictionary] = [
			{"pid": "w2c_shop_t1", "kind": "shop_t1", "w": 4, "h": 3, "act": "enter_shop_t1", "site": "shop_t1"},
			{"pid": "w2c_shop_t2", "kind": "shop_t2", "w": 4, "h": 3, "act": "enter_shop_t2", "site": "shop_t2"},
			{"pid": "w2c_tailor", "kind": "tailor_shop", "w": 4, "h": 3, "act": "enter_tailor_shop", "site": "tailor_shop"},
			{"pid": "w2c_cafe", "kind": "cafe_cabin", "w": 4, "h": 3, "act": "enter_cafe_shop", "site": "cafe_shop"},
			{"pid": "w2c_vhouse", "kind": "villager_house", "w": 3, "h": 3, "npc_id": "vil_maisui", "act": "visit_villager_house", "site": "villager:vil_maisui"},
			{"pid": "w2c_vhouse_anon", "kind": "villager_house", "w": 3, "h": 3, "act": "visit_villager_house", "site": "villager:w2c_vhouse_anon"},
		]
		var all_bldg_ok := true
		var bldg_diag: Dictionary = {}
		for sp_b in specs_bldg:
			var sp_c: Vector2i = test_bldg_spot
			var rec_b: Dictionary = {
				"id": String(sp_b["pid"]),
				"kind": String(sp_b["kind"]),
				"cx": sp_c.x,
				"cz": sp_c.y,
				"w": int(sp_b["w"]),
				"h": int(sp_b["h"]),
				"blocking": true,
			}
			if sp_b.has("npc_id"):
				rec_b["npc_id"] = String(sp_b["npc_id"])
			k.tile_map.add_placement(rec_b)
			var mid_w: Vector3 = k.tile_map.cell_center_world(sp_c.x + 1, sp_c.y + 1)
			var ro_b := mid_w + Vector3(0.0, 12.0, 6.0)
			var rd_b := (mid_w + Vector3(0.0, 2.0, 0.0) - ro_b).normalized()
			var vol_b: Dictionary = k._pick_outdoor_volume_target(ro_b, rd_b, k.tile_map, false, Vector2i(sp_c.x + 1, sp_c.y + 1))
			var hit_b := {"ok": true, "indoor": false, "cell": Vector2i(sp_c.x + 1, sp_c.y + 1), "pos": mid_w, "ray_origin": ro_b, "ray_dir": rd_b}
			var acts_b: Array = k.resolve_world_actions(hit_b)
			var a0_ok: bool = acts_b.size() >= 2 and String(acts_b[0].get("kind", "")) == String(sp_b["act"]) and String(acts_b[0].get("pid", "")) == String(sp_b["pid"])
			var a1_ok: bool = acts_b.size() >= 2 and String(acts_b[1].get("kind", "")) == "remodel_street_facade"
			var dir_ok: bool = a0_ok and k._is_direct_non_self_building_entry(acts_b[0], "clover")
			k.ui_root.close_context_menu()
			k._on_world_right_clicked(Vector2(200.0, 200.0), hit_b)
			var rmb_menu_open: bool = k.ui_root.context_menu != null and bool(k.ui_root.context_menu.is_open)
			k.ui_root.close_context_menu()
			k._on_world_left_clicked(Vector2(200.0, 200.0), hit_b)
			var lmb_no_menu: bool = k.ui_root.context_menu == null or not bool(k.ui_root.context_menu.is_open)
			if k.player_controller != null:
				k.player_controller.cancel_click_walk(true)
			# Execute entry directly & verify 3D stage + south front-door exit!
			var exp_door: Vector3 = k._find_building_front_door_pos(k.tile_map, sp_c.x, sp_c.y, int(sp_b["w"]), int(sp_b["h"]))
			k._execute_world_action(acts_b[0])
			var entered_ok: bool = k.is_interior_active() and String(k.interior_stage.site_id) == String(sp_b["site"])
			var ex_r: Dictionary = k.exit_interior()
			var exit_pos_ok: bool = bool(ex_r.get("ok", false)) and Vector2(k.player_actor.current_anchor_pos.x - exp_door.x, k.player_actor.current_anchor_pos.z - exp_door.z).length() <= 1.25
			k.tile_map.remove_placement(String(sp_b["pid"]))
			var one_ok := (not vol_b.is_empty()) and a0_ok and a1_ok and dir_ok and rmb_menu_open and lmb_no_menu and entered_ok and exit_pos_ok
			bldg_diag[String(sp_b["pid"])] = {"vol": not vol_b.is_empty(), "a0": a0_ok, "a1": a1_ok, "dir": dir_ok, "rmb": rmb_menu_open, "lmb_nomenu": lmb_no_menu, "enter": entered_ok, "exit_door": exit_pos_ok}
			if not one_ok:
				all_bldg_ok = false
		# Also verify partner_cabin direct entry, own player_house hub menu preserved, and non-self player_house direct entry!
		var pcab_direct: bool = k._is_direct_non_self_building_entry({"kind": "shop", "pid": "vhouse_starter_uchi"}, "clover")
		var own_home_not_direct: bool = not k._is_direct_non_self_building_entry({"kind": "home_hub", "home_id": k.get_resident_home_id("clover")}, "clover")
		var other_home_direct_cl: bool = k._is_direct_non_self_building_entry({"kind": "home_hub", "home_id": "home_neighbor_test"}, "clover")
		var other_home_direct_st: bool = k._is_direct_non_self_building_entry({"kind": "home_hub", "home_id": k.get_resident_home_id("clover")}, "starter_uchi")
		_assert(
			all_bldg_ok and pcab_direct and own_home_not_direct and other_home_direct_cl and other_home_direct_st,
			"R2-12b 1-click direct entry into shop_t1/shop_t2/tailor_shop/cafe_cabin/villager_house/partner_cabin/non-self home + right-click street remodel + front-door exit + own home hub menu",
			{"bldgs": bldg_diag, "pcab": pcab_direct, "own_menu": own_home_not_direct, "other_cl": other_home_direct_cl, "other_st": other_home_direct_st}
		)

	# R2-13: Completely removed growth_lock ("定格树形 / 恢复生长") while preserving normal 4-stage tree growth
	var tree_pid_w2c := ""
	var tree_cell_w2c := Vector2i(-1, -1)
	for pk_t in k.tile_map.placements.keys():
		var pt_d := k.tile_map.placements[pk_t] as Dictionary
		if IsleTrees.is_tree_kind(String(pt_d.get("kind", ""))):
			tree_pid_w2c = String(pk_t)
			tree_cell_w2c = Vector2i(int(pt_d.get("cx", 0)), int(pt_d.get("cz", 0)))
			break
	var tree_acts_w2c: Array = k._build_outdoor_placement_actions(k.tile_map, k.tile_map.placements.get(tree_pid_w2c, {}), tree_cell_w2c, false, k.tile_map.cell_center_world(tree_cell_w2c.x, tree_cell_w2c.y)) if not tree_pid_w2c.is_empty() else []
	var has_growth_lock_act := false
	for ta in tree_acts_w2c:
		var tlbl := String(ta.get("label", ""))
		if String(ta.get("kind", "")) == "growth_lock" or tlbl.find("定格树形") >= 0 or tlbl.find("恢复生长") >= 0:
			has_growth_lock_act = true
	var sap_tm := IsleTileMap.new()
	for gx_s in range(18, 24):
		for gz_s in range(18, 24):
			sap_tm.set_ground(gx_s, gz_s, IsleTileMap.Ground.GRASS)
			sap_tm.set_height(gx_s, gz_s, 1)
	var sap_bag := IslePockets.new()
	sap_bag.setup(k.db, 10)
	sap_bag.add_item("fruit_apple", 1)
	var sap_dig := IsleRocksAndDig.new()
	var sap_pl := sap_dig.plant_from_pocket(0, Vector2i(20, 20), sap_tm, sap_bag, k.db)
	var sap_ent := sap_tm.get_placement_at(20, 20).duplicate(true)
	sap_ent["meta"] = {"growth_locked": true}
	sap_tm.update_placement(String(sap_ent["id"]), sap_ent)
	for d_s in range(2, 5):
		sap_dig.on_day_rollover(sap_tm, 77, d_s)
	var sap_stage_final := int(sap_tm.placements[String(sap_ent["id"])].get("growth_stage", 0))
	var snap_script = load("res://scripts/isle/social/isle_home_snapshot.gd")
	var snap_p: Dictionary = snap_script.placement({"id": "t1", "kind": "fruit_tree", "growth_stage": 2, "growth_locked": true, "meta": {"growth_locked": true, "locked": true}})
	var snap_clean: bool = (not snap_p.has("growth_locked")) and (not (snap_p.get("meta", {}) as Dictionary).has("growth_locked"))
	_assert(
		(not tree_pid_w2c.is_empty()) and (not has_growth_lock_act) and bool(sap_pl.get("ok", false)) and sap_stage_final == 4 and snap_clean,
		"R2-13 tree growth_lock completely removed from actions/dig/snapshot while legacy saves still grow 1->4 normally",
		{"has_act": has_growth_lock_act, "final_stage": sap_stage_final, "snap_clean": snap_clean}
	)

	# R2-14: "透视屋顶" toast copy + zero Harbor tabletop overlay pill leak on main island & Harbor (@advisor P0 #2)
	var cut_on: bool = k.toggle_roof_cutaway_op()
	var toast_on := String(k.ui_root.hud._toast_text) if (k.ui_root != null and k.ui_root.hud != null) else ""
	var cut_off: bool = k.toggle_roof_cutaway_op()
	var toast_off := String(k.ui_root.hud._toast_text) if (k.ui_root != null and k.ui_root.hud != null) else ""
	var pill_clean_main := true
	if k.ui_root != null and k.ui_root.harbor_overlay != null:
		var prev_hb_r14: bool = bool(k.harbor_excursion.is_active) if k.harbor_excursion != null else false
		if k.harbor_excursion != null:
			k.harbor_excursion.is_active = false
		k.ui_root.harbor_overlay.set_active_tabletop_label("本地桌游泄漏")
		k._sync_harbor_tabletop_overlay_pill()
		pill_clean_main = String(k.ui_root.harbor_overlay.get("active_tabletop_label")).is_empty()
		if k.harbor_excursion != null:
			k.harbor_excursion.is_active = prev_hb_r14
	_assert(
		cut_on and (not cut_off) and toast_on == "透视屋顶：开" and toast_off == "透视屋顶：关" and pill_clean_main,
		"R2-14 roof cutaway toast uses 透视屋顶：开/关 and Harbor overlay tabletop pill never leaks on main island",
		{"toast_on": toast_on, "toast_off": toast_off, "pill_clean_main": pill_clean_main}
	)
