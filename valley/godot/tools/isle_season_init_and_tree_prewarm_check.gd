extends SceneTree
## MaiValley Round-2 Performance Items 2 & 3 Headless Regression Suite:
##   Item 2 (Correct Seasonal Prop Initialization — zero "summer -> target" double rebuild):
##     - North Winter, South Summer, North/South Cherry Blossom, North Autumn, South Winter loads
##     - Startup save-select initial preview & slot switching (North/South, Island/Lake)
##     - New-home checkin region & hemisphere real-time preview (zero M8 overwrite fight)
##     - Harbor / Mystery Tour depart & return (incl. Cherry Blossom) + natural day-rollover transitions
##   Item 3 (On-Demand Time-Sliced Coconut Palm & Root Mesh Prewarm Sharing Frame Budget):
##     - Strict reuse of IsleTree3D._mesh_cache & IslePlant3D._mesh_cache
##     - Strict frame-budget sharing with IsleTerrainChunks (never same frame as terrain build or cooldown)
##     - <= 1 mesh/frame cap, 100% palm & root cache hit on crossing into (2,3) radius 2
##     - Lake District never prewarms coconut palms
##     - Stationary/complete zero-work, pause & reset across interior/pet/checkin/harbor/season switch
##     - Teleport sync fallback renders visible palm trees with zero missing/invisible trees

const MainScript = preload("res://scripts/main_valley_v3.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleTree3D = preload("res://scripts/isle/world/isle_tree_3d.gd")
const IslePlant3D = preload("res://scripts/isle/world/isle_plant_3d.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")

const UTC_DEC26: int = 1798257600 # 2026-12-26 12:00 +08:00 (North: winter, South: summer)
const UTC_APR05: int = 1775361600 # 2026-04-05 12:00 +08:00 (North: spring + cherry_blossom, South: autumn)
const UTC_OCT05: int = 1791172800 # 2026-10-05 12:00 +08:00 (North: autumn, South: spring + cherry_blossom)
const UTC_JUL15: int = 1784088000 # 2026-07-15 12:00 +08:00 (North: summer, South: winter)
const UTC_APR10: int = 1775793600 # 2026-04-10 12:00 +08:00 (Last day of North cherry_blossom)
const UTC_NOV30: int = 1796011200 # 2026-11-30 12:00 +08:00 (Last day of North autumn -> Dec 1 winter)

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		var d_s := str(detail)
		print("  [PASS] %s%s" % [label, (" — " + d_s) if not d_s.is_empty() else ""])
	else:
		_fail += 1
		var d_s := str(detail)
		var msg := "%s%s" % [label, (" — " + d_s) if not d_s.is_empty() else ""]
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _make_tmp_dir(tag: String) -> String:
	var p := OS.get_temp_dir().path_join("mv_r2_s23_%s_%d_%d" % [tag, int(Time.get_unix_time_from_system()), OS.get_process_id()])
	DirAccess.make_dir_recursive_absolute(p)
	_tmp_dirs.append(p)
	return p


func _boot_active_game(save_root: String, slot_id: String, sim_utc: int, hemi: String, seed_val: int = 20261223) -> Dictionary:
	var game: Control = MainScript.new()
	game.name = "MainValley_%s" % slot_id
	root.add_child(game)
	await process_frame
	var args := PackedStringArray([
		"--isle",
		"--isle-slot=%s" % slot_id,
		"--isle-seed=%d" % seed_val,
		"--isle-hemi=%s" % hemi,
		"--isle-sim-utc=%d" % sim_utc,
		"--isle-skip-onboarding",
		"--no-startup-save-select",
		"--no-resident-gateway",
	])
	var bres: Dictionary = game.boot_isle_kernel(args, save_root)
	return {"game": game, "kernel": game.isle_kernel as IsleKernelScript, "bres": bres}


func _teardown_game(ctx: Dictionary) -> void:
	var k: IsleKernelScript = ctx.get("kernel", null) as IsleKernelScript
	var g: Control = ctx.get("game", null) as Control
	if k != null and is_instance_valid(k):
		k.shutdown_kernel()
	if g != null and is_instance_valid(g):
		g.free()


func _make_mock_slot(slot_id: String, island_name: String, is_lake: bool, hemisphere: String) -> Dictionary:
	return {
		"world_id": "isle_%s_20261226" % slot_id,
		"world_seed": 20261223,
		"modules": {
			"onboarding": {
				"phase": "active",
				"player_name": "麦麦",
				"island_name": island_name,
				"player_preset": "clover",
				"hemisphere": hemisphere,
			},
			"tile_map": {
				"landmarks": {"region": "lake" if is_lake else "island"},
				"layout_id": 0,
				"hemisphere": hemisphere,
				"island_name": island_name,
			},
			"clock": {"days_played": 3, "season_id": "winter"},
			"wallet": {"pocket_bells": 2500, "abd_bells": 0},
			"home": {"stage": 1},
			"nook_miles": {"miles": 1200},
			"ugc_registry": {"blueprints": {}},
		},
	}


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley Round-2 Items 2 & 3 Verification ===")
	await _test_item2_direct_season_loads()
	await _test_item2_startup_and_checkin_previews()
	await _test_item2_harbor_tour_and_rollover()
	await _test_item3_island_tree_prewarm_and_budget_sharing()
	await _test_item3_lake_and_pause_and_teleport_fallback()

	for d in _tmp_dirs:
		_rm_tree(d)

	if _fail > 0:
		printerr("ISLE_SEASON_INIT_AND_TREE_PREWARM_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for fm in _failures:
			printerr("  -> %s" % fm)
		quit(1)
		return
	print("ISLE_SEASON_INIT_AND_TREE_PREWARM_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _test_item2_direct_season_loads() -> void:
	print("-- Item 2A-C: Direct Seasonal Init (No Summer -> Target Double Rebuild) --")
	var cases := [
		{"id": "north_winter", "utc": UTC_DEC26, "hemi": "north", "expect_season": "winter", "expect_sakura": false, "expect_snow": true},
		{"id": "south_summer", "utc": UTC_DEC26, "hemi": "south", "expect_season": "summer", "expect_sakura": false, "expect_snow": false},
		{"id": "north_sakura", "utc": UTC_APR05, "hemi": "north", "expect_season": "spring", "expect_sakura": true, "expect_snow": false},
		{"id": "south_sakura", "utc": UTC_OCT05, "hemi": "south", "expect_season": "spring", "expect_sakura": true, "expect_snow": false},
		{"id": "north_autumn", "utc": UTC_OCT05, "hemi": "north", "expect_season": "autumn", "expect_sakura": false, "expect_snow": false},
		{"id": "south_winter", "utc": UTC_JUL15, "hemi": "south", "expect_season": "winter", "expect_sakura": false, "expect_snow": true},
	]
	for c in cases:
		var cid := String(c["id"])
		var save_root := _make_tmp_dir(cid)
		# First create & persist the save, then cold-load it from disk like a real player load!
		var seed_ctx := await _boot_active_game(save_root, "slot_1", int(c["utc"]), String(c["hemi"]))
		var seed_ok := bool((seed_ctx["bres"] as Dictionary).get("ok", false))
		var sk: IsleKernelScript = seed_ctx["kernel"] as IsleKernelScript
		if sk != null:
			sk.session.flush_pending_save(true, "seed_%s" % cid)
		_teardown_game(seed_ctx)
		await process_frame

		IsleTree3D.clear_cache()
		IslePlant3D.clear_cache()
		var load_ctx := await _boot_active_game(save_root, "slot_1", int(c["utc"]), String(c["hemi"]))
		var k: IsleKernelScript = load_ctx["kernel"] as IsleKernelScript
		await _frames(4)
		var wp: IsleWorldPropsScript = k.world_props if k != null else null
		var tc: IsleTerrainChunksScript = k.terrain_chunks if k != null else null
		var exp_s := String(c["expect_season"])
		var exp_sak := bool(c["expect_sakura"])
		var exp_snow := bool(c["expect_snow"])
		var snow_ok := (tc.current_snow_cover >= 0.80) if exp_snow else (tc.current_snow_cover <= 0.01)
		_assert(
			seed_ok
			and bool((load_ctx["bres"] as Dictionary).get("ok", false))
			and wp != null and tc != null
			and wp.first_tree_spawn_season == exp_s
			and wp.first_tree_spawn_sakura == exp_sak
			and wp.first_horizon_season == exp_s
			and wp.first_horizon_sakura == exp_sak
			and wp._current_season_id == exp_s
			and wp._m8_sakura_tinted == exp_sak
			and tc.current_season_id == exp_s
			and snow_ok
			and wp.seasonal_tree_rebuild_count == 0,
			"2.load[%s]: direct init in %s (sakura=%s) with 0 double rebuilds" % [cid, exp_s, str(exp_sak)],
			"first_tree=%s/%s first_hor=%s/%s cur=%s/%s snow=%.2f rebuilds=%d" % [
				wp.first_tree_spawn_season if wp != null else "",
				str(wp.first_tree_spawn_sakura if wp != null else false),
				wp.first_horizon_season if wp != null else "",
				str(wp.first_horizon_sakura if wp != null else false),
				wp._current_season_id if wp != null else "",
				str(wp._m8_sakura_tinted if wp != null else false),
				tc.current_snow_cover if tc != null else -1.0,
				wp.seasonal_tree_rebuild_count if wp != null else -1,
			]
		)
		_teardown_game(load_ctx)
		await process_frame


func _test_item2_startup_and_checkin_previews() -> void:
	print("-- Item 2D-E: Startup Save-Select & New-Home Checkin Previews --")
	# 2D: Startup save select with last-active Lake South slot + Island North slot on Dec 26
	var startup_root := _make_tmp_dir("startup_preview")
	var store := IsleSaveScript.new(startup_root, startup_root.path_join("_recovery"))
	store.save_slot_atomic("slot_1", _make_mock_slot("slot_1", "北风岛", false, "north"), 1)
	store.save_slot_atomic("slot_2", _make_mock_slot("slot_2", "南松湖", true, "south"), 1)
	store.set_last_active_slot("slot_2")

	var game_st: Control = MainScript.new()
	game_st.name = "MainValleyStartupPreview"
	game_st._isle_custom_save_root = startup_root
	root.add_child(game_st)
	await process_frame
	game_st._isle_base_args = PackedStringArray(["--isle-sim-utc=%d" % UTC_DEC26, "--no-resident-gateway"])
	var st_res: Dictionary = game_st.open_isle_startup_save_select("", startup_root)
	var k_st: IsleKernelScript = game_st.isle_kernel as IsleKernelScript
	await _frames(5)
	_assert(
		bool(st_res.get("ok", false))
		and k_st != null
		and k_st.tile_map.is_lake()
		and k_st._startup_preview_hemi == "south"
		and k_st.world_props.first_tree_spawn_season == "summer"
		and k_st.world_props._current_season_id == "summer"
		and k_st.terrain_chunks.current_season_id == "summer"
		and k_st.terrain_chunks.current_snow_cover <= 0.01
		and k_st.world_props.seasonal_tree_rebuild_count == 0,
		"2D.1 Startup save-select opens directly in Lake/South summer with 0 rebuilds & stays summer across frames",
		"first=%s cur=%s tc=%s rebuilds=%d" % [
			k_st.world_props.first_tree_spawn_season,
			k_st.world_props._current_season_id,
			k_st.terrain_chunks.current_season_id,
			k_st.world_props.seasonal_tree_rebuild_count,
		]
	)
	# Switch preview to slot_1 (Island North -> winter)
	var reb_before_sw := k_st.world_props.seasonal_tree_rebuild_count
	k_st._apply_startup_save_preview(false, "north")
	await _frames(4)
	_assert(
		not k_st.tile_map.is_lake()
		and k_st.world_props._current_season_id == "winter"
		and k_st.terrain_chunks.current_season_id == "winter"
		and k_st.terrain_chunks.current_snow_cover >= 0.80
		and k_st.world_props.seasonal_tree_rebuild_count == reb_before_sw,
		"2D.2 Switching startup preview to Island/North transitions cleanly to winter with 0 redundant rebuild",
		"wp=%s tc=%s snow=%.2f reb=%d" % [k_st.world_props._current_season_id, k_st.terrain_chunks.current_season_id, k_st.terrain_chunks.current_snow_cover, k_st.world_props.seasonal_tree_rebuild_count]
	)
	# Switch back to Lake South -> summer
	k_st._apply_startup_save_preview(true, "south")
	await _frames(4)
	_assert(
		k_st.tile_map.is_lake()
		and k_st.world_props._current_season_id == "summer"
		and k_st.terrain_chunks.current_season_id == "summer"
		and k_st.terrain_chunks.current_snow_cover <= 0.01,
		"2D.3 Switching startup preview back to Lake/South restores summer and stays stable across frames"
	)
	k_st.shutdown_kernel()
	game_st.free()
	await process_frame

	# 2E: New-home checkin registration preview (Island/Lake + North/South live toggle)
	var chk_root := _make_tmp_dir("checkin_preview")
	var game_ck: Control = MainScript.new()
	game_ck.name = "MainValleyCheckinPreview"
	root.add_child(game_ck)
	await process_frame
	var ck_res: Dictionary = game_ck.boot_isle_kernel(
		PackedStringArray([
			"--isle",
			"--isle-slot=slot_1",
			"--isle-seed=20261223",
			"--isle-sim-utc=%d" % UTC_DEC26,
			"--no-startup-save-select",
			"--no-resident-gateway",
		]),
		chk_root
	)
	var k_ck: IsleKernelScript = game_ck.isle_kernel as IsleKernelScript
	await _frames(4)
	_assert(
		bool(ck_res.get("ok", false))
		and k_ck != null
		and k_ck.onboarding.phase == "checkin"
		and k_ck.world_props.first_tree_spawn_season == "winter"
		and k_ck.world_props._current_season_id == "winter"
		and k_ck.terrain_chunks.current_season_id == "winter"
		and k_ck.world_props.seasonal_tree_rebuild_count == 0,
		"2E.1 Fresh checkin vista boots directly in North winter with 0 double rebuilds",
		"first=%s cur=%s rebuilds=%d" % [k_ck.world_props.first_tree_spawn_season, k_ck.world_props._current_season_id, k_ck.world_props.seasonal_tree_rebuild_count]
	)
	# Switch checkin hemisphere to South (Dec 26 -> summer) and verify M8 never overwrites it back to winter!
	k_ck.ui_root.onboarding_ui.step = 2
	k_ck.ui_root.onboarding_ui.chosen_hemisphere = "south"
	k_ck._apply_checkin_hemisphere_preview("south")
	await _frames(5)
	_assert(
		k_ck.world_props._current_season_id == "summer"
		and k_ck.terrain_chunks.current_season_id == "summer"
		and k_ck.terrain_chunks.current_snow_cover <= 0.01,
		"2E.2 Checkin hemisphere preview switches to South summer and stays summer across _process ticks",
		"wp=%s tc=%s" % [k_ck.world_props._current_season_id, k_ck.terrain_chunks.current_season_id]
	)
	# Switch checkin region to Lake while keeping South summer
	var reb_before_reg := k_ck.world_props.seasonal_tree_rebuild_count
	k_ck.ui_root.onboarding_ui.step = 3
	k_ck.ui_root.onboarding_ui.chosen_lake = true
	k_ck.ui_root.onboarding_ui.chosen_layout = 1
	k_ck.ui_root.onboarding_ui._request_region_preview()
	for tick in 1024:
		if not k_ck.ui_root.onboarding_ui._region_preview_pending and k_ck._checkin_stage == null and not k_ck.world_props.get_camera_stream_stats().pending:
			break
		await process_frame
	await _frames(4)
	_assert(
		k_ck.tile_map.is_lake()
		and k_ck.world_props._current_season_id == "summer"
		and k_ck.terrain_chunks.current_season_id == "summer"
		and k_ck.world_props.seasonal_tree_rebuild_count == reb_before_reg,
		"2E.3 Checkin region preview switches to Lake in South summer with 0 extra seasonal rebuilds"
	)
	# Toggle back to North -> winter
	k_ck.ui_root.onboarding_ui.chosen_hemisphere = "north"
	k_ck._apply_checkin_hemisphere_preview("north")
	await _frames(3)
	_assert(
		k_ck.world_props._current_season_id == "winter"
		and k_ck.terrain_chunks.current_season_id == "winter"
		and k_ck.terrain_chunks.current_snow_cover >= 0.80,
		"2E.4 Checkin hemisphere toggle back to North updates live vista to winter snow"
	)
	k_ck.shutdown_kernel()
	game_ck.free()
	await process_frame


func _test_item2_harbor_tour_and_rollover() -> void:
	print("-- Item 2F: Harbor / Mystery Tour & Natural Cross-Day Season / Cherry Blossom Transitions --")
	var save_root := _make_tmp_dir("harbor_tour_rollover")
	var ctx := await _boot_active_game(save_root, "slot_1", UTC_APR10, "north")
	var k: IsleKernelScript = ctx["kernel"] as IsleKernelScript
	await _frames(3)
	_assert(
		k.world_props.first_tree_spawn_season == "spring"
		and k.world_props.first_tree_spawn_sakura
		and k.world_props._m8_sakura_tinted
		and k.world_props.seasonal_tree_rebuild_count == 0,
		"2F.1 Apr 10 North boots directly in Cherry Blossom with 0 rebuilds"
	)
	# Harbor depart & return during Cherry Blossom
	if not k.nook_stop.redeemed_once.has("harbor_pass"):
		k.nook_stop.redeemed_once.append("harbor_pass")
	var reb_hb := k.world_props.seasonal_tree_rebuild_count
	var dep_hb := k.depart_to_harbor(true)
	await _frames(3)
	_assert(
		bool(dep_hb.get("ok", false))
		and k.is_on_harbor()
		and not k.world_props._m8_sakura_tinted
		and k.world_props.seasonal_tree_rebuild_count == reb_hb,
		"2F.2 Harbor departure clears sakura tint without redundant tree rebuild"
	)
	var ret_hb := k.return_from_harbor()
	await _frames(3)
	_assert(
		bool(ret_hb.get("ok", false))
		and not k.is_on_harbor()
		and k.world_props._current_season_id == "spring"
		and k.world_props._m8_sakura_tinted
		and k.world_props.seasonal_tree_rebuild_count == reb_hb,
		"2F.3 Returning from Harbor restores spring + sakura directly with 0 post-return double rebuild",
		"s=%s sak=%s reb=%d" % [k.world_props._current_season_id, str(k.world_props._m8_sakura_tinted), k.world_props.seasonal_tree_rebuild_count]
	)
	# Mystery Tour depart & return during Cherry Blossom
	k.wallet.add_miles(4000)
	k.pockets.add_item("nook_miles_ticket", 1)
	var dep_tr := k.depart_mystery_tour()
	await _frames(2)
	var ret_tr := k.return_from_mystery_tour()
	await _frames(3)
	_assert(
		bool(dep_tr.get("ok", false))
		and bool(ret_tr.get("ok", false))
		and k.world_props._current_season_id == "spring"
		and k.world_props._m8_sakura_tinted
		and k.world_props.seasonal_tree_rebuild_count == reb_hb,
		"2F.4 Mystery Tour depart & return during Cherry Blossom causes 0 redundant seasonal rebuilds"
	)
	# Natural day rollover leaving Cherry Blossom: Apr 10 -> Apr 11
	k.clock.advance_simulated_seconds(86400)
	var ro_leave_sak := k.check_and_apply_day_rollover()
	await _frames(2)
	_assert(
		bool(ro_leave_sak.get("ok", false))
		and k.world_props._current_season_id == "spring"
		and not k.world_props._m8_sakura_tinted,
		"2F.5 Natural day rollover Apr 10 -> Apr 11 exits Cherry Blossom sakura cleanly"
	)
	# Natural rollover into Autumn (Nov 30) and then cross into Winter (Dec 1) with snow!
	k.clock.sim_now_utc_override = UTC_NOV30
	k.clock.fixed_offset_sec = 0
	var ro_aut := k.check_and_apply_day_rollover()
	await _frames(2)
	_assert(
		bool(ro_aut.get("ok", false))
		and k.world_props._current_season_id == "autumn"
		and k.terrain_chunks.current_season_id == "autumn"
		and k.terrain_chunks.current_snow_cover <= 0.01,
		"2F.6 Rollover to Nov 30 switches world to autumn without snow"
	)
	k.clock.advance_simulated_seconds(86400) # Dec 1 -> winter!
	var ro_win := k.check_and_apply_day_rollover()
	await _frames(2)
	_assert(
		bool(ro_win.get("ok", false))
		and k.world_props._current_season_id == "winter"
		and k.terrain_chunks.current_season_id == "winter"
		and k.terrain_chunks.current_snow_cover >= 0.80,
		"2F.7 Rollover Nov 30 -> Dec 1 switches world & terrain to winter snow cleanly"
	)
	_teardown_game(ctx)
	await process_frame


func _test_item3_island_tree_prewarm_and_budget_sharing() -> void:
	# The cold 3x3 fixture requires the default landscape viewport.
	root.size = Vector2i(1320, 828)
	print("-- Item 3A: Ocean Island Palm/Root Prewarm & Shared Terrain Frame Budget --")
	IsleTree3D.clear_cache()
	IslePlant3D.clear_cache()
	var save_root := _make_tmp_dir("tree_prewarm_island")
	var ctx := await _boot_active_game(save_root, "slot_1", UTC_DEC26, "north", 20261223)
	var k: IsleKernelScript = ctx["kernel"] as IsleKernelScript
	var chunks: IsleTerrainChunksScript = k.terrain_chunks
	var wp: IsleWorldPropsScript = k.world_props
	var cam: IsleCameraRigScript = k.camera_rig

	# Anchor cleanly at (3, 3) radius 1 with far zoom (radius 2), matching post-load state
	cam.follow_actor = false
	cam.set_zoom_target(IsleCameraRigScript.DEFAULT_OUTDOOR_ZOOM_REF, true)
	var acre_m := float(IsleTileMapScript.ACRE_SIZE) * IsleTileMapScript.TILE_SIZE_M
	var start_pos := Vector3(
		IsleTileMapScript.ORIGIN_X + 3.5 * acre_m,
		1.15,
		IsleTileMapScript.ORIGIN_Z + 3.5 * acre_m
	)
	cam.snap_immediate(start_pos)
	chunks.clear_all_chunks()
	chunks.set_active_window(Vector2i(3, 3), 1, true)
	chunks.reset_predictive_pregen(true)
	IsleTree3D.clear_cache()
	IslePlant3D.clear_cache()
	wp.clear_dynamic_props()
	wp.set_camera_view_acre(Vector2i(3, 3), 1, true)
	wp.reset_predictive_tree_prewarm(true)

	# An interrupted palm never enters the shared cache. Both variants retain exact geometry.
	for variant_idx in 2:
		var direct := IsleTree3D.get_tree_mesh("island_palm", "winter", false, variant_idx, wp.catalog)
		var palm_key := wp._tree_mesh_cache_key("island_palm", "winter", false, variant_idx, wp.catalog)
		IsleTree3D._mesh_cache.erase(palm_key)
		_assert(not wp._step_palm_mesh(variant_idx, 1) and not IsleTree3D._mesh_cache.has(palm_key), "Palm %d defers incomplete geometry" % variant_idx)
		for part in IsleTree3D.PALM_PARTS:
			if wp._step_palm_mesh(variant_idx, 1):
				break
		var sliced := IsleTree3D._mesh_cache[palm_key] as ArrayMesh
		var equal := sliced.get_surface_count() == direct.get_surface_count()
		for surface in direct.get_surface_count():
			equal = equal and sliced.surface_get_arrays(surface) == direct.surface_get_arrays(surface)
		_assert(equal, "Palm %d sliced and synchronous surfaces match" % variant_idx)
		IsleTree3D._mesh_cache.erase(palm_key)

	# Verify palm trees exist in (2,3) radius 2 but are NOT yet cached in (3,3) radius 1!
	var palm_uncached_before := (
		not wp.is_tree_mesh_cached("island_palm", 0)
		and not wp.is_tree_mesh_cached("island_palm", 1)
		and not wp.is_root_mesh_cached("palm", 0, false)
	)
	_assert(palm_uncached_before, "3A.1 Boot (3,3) radius 1 starts with coconut palm & palm root meshes uncached")

	# Verify stationary idle does 0 prewarm work
	await _frames(6)
	var idle_pw := wp.step_predictive_tree_mesh_prewarm(start_pos, start_pos + Vector3(0.08, 0.0, -0.06), 2)
	_assert(
		int(idle_pw.get("built", -1)) == 0
		and String(idle_pw.get("skipped_reason", "")) == "idle"
		and wp.prewarm_total_builds == 0,
		"3A.2 Stationary camera (< 0.15m) performs 0 tree prewarm work"
	)

	# Pan west toward acre (2,3) & southern beach via live kernel._process (same pan_by_input as 420-frame bench!)
	var overlap_frames := 0
	var max_pw_per_frame := 0
	var crossed_23 := false
	var palm_hits_before_cross := false
	var sync_new_tree_meshes_on_cross := 0
	var prev_tg := chunks.pregen_total_builds
	var prev_pw := wp.prewarm_total_builds
	for step_i in range(42):
		var prev_acre := cam.current_cam_acre
		var palm_ready_before := (
			wp.is_tree_mesh_cached("island_palm", 0)
			and wp.is_tree_mesh_cached("island_palm", 1)
			and wp.is_root_mesh_cached("palm", 0, false)
			and wp.is_root_mesh_cached("palm", 1, false)
			and wp.is_root_mesh_cached("palm", 2, false)
		)
		var tree_cache_before := IsleTree3D._mesh_cache.size()
		cam.pan_by_input(Vector2(-1.0, 0.0), true, 1.0 / 60.0)
		await process_frame
		var cur_tg := chunks.pregen_total_builds
		var cur_pw := wp.prewarm_total_builds
		var d_tg := cur_tg - prev_tg
		var d_pw := cur_pw - prev_pw
		if d_tg > 0 and d_pw > 0:
			overlap_frames += 1
		max_pw_per_frame = maxi(max_pw_per_frame, d_pw)
		prev_tg = cur_tg
		prev_pw = cur_pw
		if not crossed_23 and cam.current_cam_acre != prev_acre and cam.current_cam_acre == Vector2i(2, 3):
			crossed_23 = true
			palm_hits_before_cross = palm_ready_before
			sync_new_tree_meshes_on_cross = maxi(0, (IsleTree3D._mesh_cache.size() - tree_cache_before) - d_pw)
			break

	_assert(
		overlap_frames == 0,
		"3A.3 Tree mesh prewarm NEVER executes on the same frame as a terrain chunk build",
		"overlap_frames=%d" % overlap_frames
	)
	_assert(
		max_pw_per_frame == 1 and wp.prewarm_palm_builds >= 5,
		"3A.4 Tree prewarm builds at most 1 mesh/frame and warms all 5 coconut palm & palm root meshes",
		"max_per_frame=%d total=%d palm_builds=%d" % [max_pw_per_frame, wp.prewarm_total_builds, wp.prewarm_palm_builds]
	)
	_assert(
		crossed_23 and palm_hits_before_cross,
		"3A.5 Crossing into (2,3) achieves 100% coconut palm & root cache hit BEFORE set_camera_view_acre fires",
		"crossed=%s ready_before_cross=%s sync_new_tree=%d" % [str(crossed_23), str(palm_hits_before_cross), sync_new_tree_meshes_on_cross]
	)

	# Snapping back queues the radius-two window. Finish that work before creating the
	# radius-one cold fixture, otherwise visible streaming blocks predictive pregen.
	cam.snap_immediate(start_pos)
	for _i in 256:
		if not chunks.has_pending_window() and not wp.get_camera_stream_stats().pending:
			break
		if not chunks.step_camera_stream():
			wp.step_camera_stream()
	_assert(
		not chunks.has_pending_window() and not wp.get_camera_stream_stats().pending,
		"3A.5b Visible terrain and prop jobs finish before measuring terrain cooldown",
		"missing=%d props_pending=%s" % [chunks.get_pregen_stats().window_missing, wp.get_camera_stream_stats().pending]
	)
	IsleTree3D.clear_cache()
	IslePlant3D.clear_cache()
	chunks.clear_all_chunks()
	chunks.set_active_window(Vector2i(3, 3), 1, true)
	chunks.reset_predictive_pregen(true)
	wp.reset_predictive_tree_prewarm(true)
	# Force terrain into cooldown on its first build, verify cooldown frame builds 0 terrain AND 0 tree meshes!
	chunks.pregen_heavy_chunk_guard_ms = 0.0001
	var cd_overlap := 0
	var saw_cooldown := false
	for _ci in range(10):
		var sk_b := chunks.pregen_guard_skips
		var pw_b := wp.prewarm_total_builds
		var tree_ms := wp.prewarm_total_build_ms
		var tg_b := chunks.pregen_total_builds
		cam.pan_by_input(Vector2(-1.0, 0.0), true, 1.0 / 60.0)
		await process_frame
		if chunks.pregen_guard_skips > sk_b:
			saw_cooldown = true
			if wp.prewarm_total_builds != pw_b or wp.prewarm_total_build_ms != tree_ms or chunks.pregen_total_builds != tg_b:
				cd_overlap += 1
	chunks.pregen_heavy_chunk_guard_ms = IsleTerrainChunksScript.PREGEN_HEAVY_CHUNK_GUARD_MS
	_assert(
		saw_cooldown and cd_overlap == 0,
		"3A.6 Terrain cooldown blocks terrain builds and tree prewarm including partial meshes",
		"saw_cooldown=%s cd_overlap=%d" % [str(saw_cooldown), cd_overlap]
	)

	# Verify once window is complete, subsequent calls hit O(1) complete fast path
	var cmp_res := wp.step_predictive_tree_mesh_prewarm(cam.locked_target_pos, cam.locked_target_pos + Vector3(-2.0, 0.0, 0.0), 2)
	var guard_iters := 0
	while (int(cmp_res.get("built", 0)) > 0 or cmp_res.get("skipped_reason") in ["frame_budget_cooldown", "slicing"]) and guard_iters < 128:
		cmp_res = wp.step_predictive_tree_mesh_prewarm(cam.locked_target_pos, cam.locked_target_pos + Vector3(-2.0, 0.0, 0.0), 2)
		guard_iters += 1
	var cmp_res2 := wp.step_predictive_tree_mesh_prewarm(cam.locked_target_pos, cam.locked_target_pos + Vector3(-2.0, 0.0, 0.0), 2)
	_assert(
		String(cmp_res2.get("skipped_reason", "")) == "complete" and int(cmp_res2.get("built", -1)) == 0,
		"3A.7 Prewarmed window hits O(1) complete fast path with 0 builds"
	)

	_teardown_game(ctx)
	await process_frame


func _test_item3_lake_and_pause_and_teleport_fallback() -> void:
	print("-- Item 3B-C: Lake Zero-Palm, Pause/Reset Isolation & Teleport Sync Fallback --")
	# 3B: Lake District must NEVER prebuild coconut palms!
	var lake_root := _make_tmp_dir("tree_prewarm_lake")
	var game_lk: Control = MainScript.new()
	game_lk.name = "MainValleyLakePrewarm"
	root.add_child(game_lk)
	await process_frame
	var lk_bres: Dictionary = game_lk.boot_isle_kernel(
		PackedStringArray([
			"--isle",
			"--isle-slot=slot_1",
			"--isle-seed=20261223",
			"--isle-sim-utc=%d" % UTC_DEC26,
			"--no-startup-save-select",
			"--no-resident-gateway",
		]),
		lake_root
	)
	var k_lk: IsleKernelScript = game_lk.isle_kernel as IsleKernelScript
	await process_frame
	k_lk.ui_root.onboarding_ui.chosen_lake = true
	k_lk._on_checkin_completed("麦麦", "clover", "north", 0)
	k_lk.ui_root.dialogue.close_dialogue()
	k_lk._finish_manager_arrival("")
	await _frames(2)

	IsleTree3D.clear_cache()
	IslePlant3D.clear_cache()
	k_lk.world_props.reset_predictive_tree_prewarm(true)
	k_lk.camera_rig.follow_actor = false
	k_lk.camera_rig.set_zoom_target(IsleCameraRigScript.DEFAULT_OUTDOOR_ZOOM_REF, true)
	for _lf in range(40):
		k_lk.camera_rig.pan_by_input(Vector2(-1.0, 1.0), true, 1.0 / 60.0)
		await process_frame
	_assert(
		bool(lk_bres.get("ok", false))
		and k_lk.tile_map.is_lake()
		and k_lk.world_props.prewarm_palm_builds == 0
		and not k_lk.world_props.is_tree_mesh_cached("island_palm", 0)
		and not k_lk.world_props.is_tree_mesh_cached("island_palm", 1)
		and not k_lk.world_props.is_root_mesh_cached("palm", 0, false),
		"3B.1 Lake District NEVER prewarms coconut palm trees or palm roots",
		"total_builds=%d palm_builds=%d" % [k_lk.world_props.prewarm_total_builds, k_lk.world_props.prewarm_palm_builds]
	)
	k_lk.shutdown_kernel()
	game_lk.free()
	await process_frame

	# 3C: Pause/Reset across interior, desktop pet, season switch, Harbor + teleport sync fallback
	var iso_root := _make_tmp_dir("tree_prewarm_iso")
	var ctx := await _boot_active_game(iso_root, "slot_1", UTC_DEC26, "north", 20261223)
	var k: IsleKernelScript = ctx["kernel"] as IsleKernelScript
	var wp: IsleWorldPropsScript = k.world_props
	var cam: IsleCameraRigScript = k.camera_rig
	await _frames(2)

	# Interior pause
	var ent_in := k.enter_player_home("main")
	var pw_b_in := wp.prewarm_total_builds
	cam.desired_target_pos = cam.locked_target_pos + Vector3(8.0, 0.0, 0.0)
	await _frames(6)
	_assert(
		bool(ent_in.get("ok", false))
		and not k._should_run_predictive_tree_prewarm()
		and wp.prewarm_total_builds == pw_b_in,
		"3C.1 Tree prewarm strictly paused indoors"
	)
	k.exit_interior()
	await _frames(2)

	# Desktop pet mode pause
	k.desktop_pet_mode.allow_headless_sim_for_test = true
	var ent_pet := k.enter_desktop_pet_mode()
	var pw_b_pet := wp.prewarm_total_builds
	cam.desired_target_pos = cam.locked_target_pos + Vector3(-10.0, 0.0, 0.0)
	await _frames(6)
	_assert(
		bool(ent_pet.get("ok", false))
		and not k._should_run_predictive_tree_prewarm()
		and wp.prewarm_total_builds == pw_b_pet,
		"3C.2 Tree prewarm strictly paused in desktop pet mode"
	)
	k.exit_desktop_pet_mode(true)
	await _frames(2)

	# Season switch resets prewarm state cleanly
	wp.sync_predictive_prewarm_camera_pos(cam.locked_target_pos)
	wp.set_season_state("autumn", false, true)
	_assert(
		not wp._prewarm_has_last_pos and wp._prewarm_last_look_acre == Vector2i(-99, -99),
		"3C.3 Season switch cleanly resets tree prewarm state"
	)

	# Harbor depart/return resets prewarm state cleanly
	if not k.nook_stop.redeemed_once.has("harbor_pass"):
		k.nook_stop.redeemed_once.append("harbor_pass")
	wp.sync_predictive_prewarm_camera_pos(cam.locked_target_pos)
	var dep_h := k.depart_to_harbor(true)
	_assert(
		bool(dep_h.get("ok", false)) and not wp._prewarm_has_last_pos,
		"3C.4 Harbor departure resets tree prewarm state cleanly"
	)
	k.return_from_harbor()
	await _frames(2)

	# Teleport sync fallback directly to a coconut palm beach cell (caches cold -> tree MUST still render visibly!)
	var palm_cell := Vector2i(-1, -1)
	var palm_pid := ""
	for pid_k in k.tile_map.placements.keys():
		var pd: Dictionary = k.tile_map.placements[pid_k] as Dictionary
		if String(pd.get("kind", "")) == "palm_tree":
			palm_cell = Vector2i(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
			palm_pid = String(pid_k)
			break
	IsleTree3D.clear_cache()
	IslePlant3D.clear_cache()
	k.teleport_player_to_cell(palm_cell)
	await _frames(2)
	var palm_node: Node3D = wp._prop_nodes.get(palm_pid, null) as Node3D
	var palm_mesh_ok := false
	if palm_node != null and is_instance_valid(palm_node) and palm_node.visible:
		for mi_v in palm_node.find_children("*", "MeshInstance3D", true, false):
			var mi := mi_v as MeshInstance3D
			if mi != null and mi.mesh != null and mi.visible:
				palm_mesh_ok = true
				break
	_assert(
		palm_cell.x >= 0 and palm_mesh_ok,
		"3C.5 Teleport directly onto uncached coconut palm spawns visible tree mesh via sync fallback (0 missing trees)",
		"cell=%s pid=%s" % [str(palm_cell), palm_pid]
	)

	_teardown_game(ctx)
	await process_frame
