extends SceneTree
## MaiValley Predictive Terrain Chunk Pregeneration Regression Suite (`isle_terrain_pregen_check.gd`).
## Verifies all formal engineering invariants and edge cases:
##   1. Default 3x3 boot, large viewport coverage, and stationary O(1) zero-work idle path (exact zero builds under < 0.15m deadzone).
##   2. Smooth panning prebuilds <= 1 chunk/frame (hard-capped) along 15m lookahead so acre cross
##      triggers 0 synchronous builds in `set_active_window` with zero missing chunks.
##   3. Complex-acre frame-time guard cooldown + telemetry accounting.
##   4. Sharp turn / immediate reversal never lingers on stale direction queue.
##   5. Dynamic zoom radius adaptation (radius 1 converges tightly; radius 2 expands smoothly).
##   6. Teleport / > 24m camera snap resets pregen state cleanly with zero holes via sync fallback.
##   7. Season + snow-line transition & terraforming invalidation leave zero stale chunks while
##      preserving off-screen walking colliders.
##   8. Strict pause & clean state reset across interior, desktop pet mode, Mystery Tour, and Harbor.
##   9. Off-screen route ground colliders, TileNav pathfinding, and Agent `look` capture ground intact.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const MainScript = preload("res://scripts/main_valley_v3.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IsleTerraformingScript = preload("res://scripts/isle/activities/isle_terraforming.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []


func _assert(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  [PASS] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])
	else:
		_fail += 1
		var msg := "%s%s" % [label, (" — " + detail) if not detail.is_empty() else ""]
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _next_prediction(chunks: IsleTerrainChunksScript, pos: Vector3, target: Vector3, radius: int) -> Dictionary:
	for frame in 100:
		var result := chunks.step_predictive_pregen(pos, target, radius)
		if result.skipped_reason != "slicing":
			return result
	_assert(false, "Prediction failed to converge", str(chunks.get_pregen_stats()))
	return {}


func _chunk_has_colliders(chunks: IsleTerrainChunksScript, acre: Vector2i) -> bool:
	if not chunks._chunks.has(acre):
		return false
	var cd: Dictionary = chunks._chunks[acre] as Dictionary
	var lb: StaticBody3D = cd.get("land_body", null) as StaticBody3D
	var wb: StaticBody3D = cd.get("water_body", null) as StaticBody3D
	var cb: StaticBody3D = cd.get("cliff_body", null) as StaticBody3D
	var cnt := 0
	if lb != null:
		cnt += lb.get_child_count()
	if wb != null:
		cnt += wb.get_child_count()
	if cb != null:
		cnt += cb.get_child_count()
	return cnt > 0


func _chunk_has_visual_mesh(chunks: IsleTerrainChunksScript, acre: Vector2i) -> bool:
	if not chunks._chunks.has(acre):
		return false
	var cd: Dictionary = chunks._chunks[acre] as Dictionary
	var g_mi: MeshInstance3D = cd.get("grass_mi", null) as MeshInstance3D
	var c_mi: MeshInstance3D = cd.get("cliff_mi", null) as MeshInstance3D
	var w_mi: MeshInstance3D = cd.get("water_mi", null) as MeshInstance3D
	return (g_mi != null and g_mi.mesh != null) or (c_mi != null and c_mi.mesh != null) or (w_mi != null and w_mi.mesh != null)


func _acre_center_world(ax: int, az: int) -> Vector3:
	var acre_m := float(IsleTileMapScript.ACRE_SIZE) * IsleTileMapScript.TILE_SIZE_M
	return Vector3(
		IsleTileMapScript.ORIGIN_X + (float(ax) + 0.5) * acre_m,
		1.15,
		IsleTileMapScript.ORIGIN_Z + (float(az) + 0.5) * acre_m
	)


func _find_open_grass_cell(tmap: IsleTileMapScript) -> Vector2i:
	var po := tmap.get_plaza_origin()
	for cz in range(22, IsleTileMapScript.HEIGHT - 22):
		for cx in range(20, IsleTileMapScript.WIDTH - 20):
			if abs(cx - po.x) < 16 and abs(cz - po.y) < 14:
				continue
			var ok := true
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					var x := cx + dx
					var z := cz + dz
					if not tmap.in_bounds(x, z):
						ok = false
						break
					if tmap.get_ground(x, z) != IsleTileMapScript.Ground.GRASS or tmap.get_height(x, z) != 1:
						ok = false
						break
					if not tmap.get_any_placement_at(x, z).is_empty() or tmap.is_bridge_cell(x, z) or not tmap.get_ramp_at(x, z).is_empty():
						ok = false
						break
				if not ok:
					break
			if ok:
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _cleanup_temp_dir(path: String) -> void:
	if path.is_empty() or not DirAccess.dir_exists_absolute(path):
		return
	var da := DirAccess.open(path)
	if da == null:
		return
	da.list_dir_begin()
	var fn := da.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var full := path.path_join(fn)
			if da.current_is_dir():
				_cleanup_temp_dir(full)
			else:
				DirAccess.remove_absolute(full)
		fn = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(path)


func _run_all() -> void:
	# The cold 3x3 fixture requires the default landscape viewport.
	root.size = Vector2i(1320, 828)
	print("=== MaiValley Predictive Terrain Chunk Pregen Verification ===")
	const FIXED_SIM_UTC: int = 1798257600 # 2026-12-26 12:00 +08:00 (winter north, deterministic!)
	var tmp_root := OS.get_temp_dir().path_join("maivalley_pregen_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()])
	DirAccess.make_dir_recursive_absolute(tmp_root)
	var game: Control = MainScript.new()
	game.name = "MainValleyV3"
	root.add_child(game)
	await process_frame
	var boot_args := PackedStringArray([
		"--isle",
		"--isle-slot=pregen_main",
		"--isle-seed=20261223",
		"--isle-sim-utc=%d" % FIXED_SIM_UTC,
		"--isle-skip-onboarding",
		"--no-startup-save-select",
		"--no-resident-gateway",
	])
	var bres: Dictionary = game.boot_isle_kernel(boot_args, tmp_root)
	_assert(bool(bres.get("ok", false)), "Kernel boots cleanly with predictive terrain pregen")
	var kernel: IsleKernelScript = game.isle_kernel as IsleKernelScript
	if not bool(bres.get("ok", false)) or kernel == null:
		game.free()
		_cleanup_temp_dir(tmp_root)
		quit(1)
		return

	var chunks: IsleTerrainChunksScript = kernel.terrain_chunks
	var cam: IsleCameraRigScript = kernel.camera_rig
	_assert(chunks != null and cam != null, "terrain_chunks and camera_rig mounted")

	# Verify exact 3x3 (9 chunks) right after boot before any pan
	_assert(
		chunks.get_active_acre_count() == 9 and chunks._chunks.size() == 9 and chunks.pregen_total_builds == 0,
		"Fresh load mounts exact 3x3 (9 chunks) with zero unsolicited pregen builds",
		"active=%d cached=%d pregen=%d" % [chunks.get_active_acre_count(), chunks._chunks.size(), chunks.pregen_total_builds]
	)

	# Use a known summer season first so season transitions are crisp and deterministic
	chunks.apply_season_state("summer", 0.0)

	# ------------------------------------------------------------------
	# 1. Boot 3x3 + Stationary O(1) Zero-Work Idle Invariant
	# ------------------------------------------------------------------
	print("-- 1. Boot 3x3 & Stationary Idle Zero-Work --")
	cam.follow_actor = false
	var start_acre := Vector2i(3, 3)
	var start_pos := _acre_center_world(start_acre.x, start_acre.y)
	cam.snap_immediate(start_pos)
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)
	chunks.reset_predictive_pregen(true)

	_assert(chunks.get_active_acre_count() == 9 and chunks._chunks.size() == 9, "Initial active & cached chunks start at exact 3x3 (9)", "active=%d cached=%d" % [chunks.get_active_acre_count(), chunks._chunks.size()])

	# Idle frames via live kernel._process + direct sub-deadzone jitter (< 0.15m)
	await _frames(8)
	var idle_res0 := chunks.step_predictive_pregen(start_pos, start_pos, 2)
	var idle_res1 := chunks.step_predictive_pregen(start_pos, start_pos + Vector3(0.10, 0.0, -0.09), 2) # len ~0.135m < 0.15m
	_assert(
		int(idle_res0.get("built", -1)) == 0
		and String(idle_res0.get("skipped_reason", "")) == "idle"
		and int(idle_res1.get("built", -1)) == 0
		and String(idle_res1.get("skipped_reason", "")) == "idle"
		and chunks.pregen_total_builds == 0
		and chunks._chunks.size() == 9,
		"Stationary & sub-deadzone jitter (<0.15m) do zero pregen work",
		"total_builds=%d cached=%d" % [chunks.pregen_total_builds, chunks._chunks.size()]
	)

	# ------------------------------------------------------------------
	# 2. Slow Pan Progressive <= 1 Chunk/Frame + 0 Sync Catch-Up on Cross
	# ------------------------------------------------------------------
	print("-- 2. Progressive 1/Frame Pan & Zero-Hitch Acre Crossing --")
	# Force default outdoor far zoom (radius 2)
	cam.set_zoom_target(IsleCameraRigScript.DEFAULT_OUTDOOR_ZOOM_REF, true)
	# Re-anchor back to 3x3 as right after load (set_zoom_target triggers radius-2 callback)
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)
	cam.snap_immediate(start_pos)
	chunks.reset_predictive_pregen(true)
	_assert(kernel._get_stream_radius() == 2 and chunks._chunks.size() == 9, "Far zoom reports radius=2 while initial load holds 3x3 (9 chunks)")

	# Move 12.6m west inside (3,3) while the 15m lookahead enters (2,3).
	var max_frame_delta := 0
	var prev_total := 0
	var cur_p := start_pos
	for _step_i in range(280):
		cur_p.x -= 0.045
		var des_p := cur_p + Vector3(-1.5, 0.0, 0.0)
		var r_step := chunks.step_predictive_pregen(cur_p, des_p, 2, 15.0, 4) # Even requesting 4 MUST hard-cap to <= 1!
		var built_now := int(r_step.get("built", 0))
		var delta_builds := chunks.pregen_total_builds - prev_total
		max_frame_delta = maxi(max_frame_delta, maxi(built_now, delta_builds))
		prev_total = chunks.pregen_total_builds

	_assert(max_frame_delta == 1, "Hard per-frame build cap enforces <= 1 chunk/frame even when caller passes 4", "max_per_frame=%d" % max_frame_delta)
	_assert(chunks.get_active_acre_count() == 9, "Prebuilt off-window chunks remain hidden until active window shifts", "active=%d cached=%d" % [chunks.get_active_acre_count(), chunks._chunks.size()])

	# Now cross into acre (2, 3) and invoke set_active_window((2, 3), 2): sync catch-up MUST be 0!
	var sync_built_on_cross := chunks.set_active_window(Vector2i(2, 3), 2)
	var all_25_ready := true
	for az_chk in range(1, 6):
		for ax_chk in range(0, 5):
			var ak := Vector2i(ax_chk, az_chk)
			if not chunks.is_chunk_ready(ak) or not _chunk_has_visual_mesh(chunks, ak):
				all_25_ready = false
				break
	_assert(
		sync_built_on_cross == 0 and chunks.get_active_acre_count() == 25 and all_25_ready,
		"Crossing into (2,3) triggers 0 synchronous chunk builds with full 5x5 (25) ready & zero holes",
		"sync_built=%d active=%d" % [sync_built_on_cross, chunks.get_active_acre_count()]
	)

	# Verify live kernel._process integration while panning with camera_rig.pan_by_input
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)
	cam.snap_immediate(start_pos)
	chunks.reset_predictive_pregen(true)
	var live_max_per_frame := 0
	var live_prev := 0
	for _lf in range(360):
		cam.snap_immediate(start_pos)
		cam.pan_by_input(Vector2(-1.0, 0.0), false, 1.0 / 60.0)
		await process_frame
		var d_live := chunks.pregen_total_builds - live_prev
		live_max_per_frame = maxi(live_max_per_frame, d_live)
		live_prev = chunks.pregen_total_builds
		if live_prev >= 16:
			break
	_assert(
		chunks.pregen_total_builds >= 16 and live_max_per_frame <= 1,
		"Live kernel._process drives progressive <=1/frame pregen during camera pan_by_input",
		"builds=%d max_per_frame=%d" % [chunks.pregen_total_builds, live_max_per_frame]
	)

	# ------------------------------------------------------------------
	# 3. Complex-Acre Frame-Time Guard Cooldown & Telemetry
	# ------------------------------------------------------------------
	print("-- 3. Complex-Acre Frame-Time Guard & Telemetry --")
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)
	chunks.reset_predictive_pregen(true)
	chunks.pregen_heavy_chunk_guard_ms = 0.0001 # Trigger breather cooldown after any build
	var g_pos := start_pos
	var g1 := chunks.step_predictive_pregen(g_pos, g_pos + Vector3(-2.0, 0.0, 0.0), 2, 15.0, 1, 1000000)
	var g2 := chunks.step_predictive_pregen(g_pos + Vector3(-0.3, 0.0, 0.0), g_pos + Vector3(-2.3, 0.0, 0.0), 2)
	var g3 := chunks.step_predictive_pregen(g_pos + Vector3(-0.6, 0.0, 0.0), g_pos + Vector3(-2.6, 0.0, 0.0), 2, 15.0, 1, 1000000)
	chunks.pregen_heavy_chunk_guard_ms = IsleTerrainChunksScript.PREGEN_HEAVY_CHUNK_GUARD_MS
	var stats_g := chunks.get_pregen_stats()
	_assert(
		int(g1.get("built", 0)) == 1
		and int(g2.get("built", -1)) == 0 and String(g2.get("skipped_reason", "")) == "frame_guard_cooldown"
		and int(g3.get("built", 0)) == 1
		and int(stats_g.get("guard_skips", 0)) == 1
		and float(stats_g.get("max_build_ms", 0.0)) > 0.0,
		"Heavy chunk guard inserts 1-frame breather cooldown and records telemetry",
		"g1=%s g2=%s g3=%s skips=%d" % [str(g1.get("built")), str(g2.get("skipped_reason")), str(g3.get("built")), int(stats_g.get("guard_skips", 0))]
	)

	# ------------------------------------------------------------------
	# 4. Sharp Turn / Immediate Reversal (No Stale Queue)
	# ------------------------------------------------------------------
	print("-- 4. Sharp Turn & Immediate Reversal --")
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)
	chunks.reset_predictive_pregen(true)
	var rev_pos := start_pos
	var w1 := chunks.step_predictive_pregen(rev_pos, rev_pos + Vector3(-2.0, 0.0, 0.0), 2, 15.0, 1, 100)
	_assert(w1.skipped_reason == "slicing" and not chunks._chunks.has(w1.acre) and chunks.has_stream_build(),
		"Partial geometry remains unpublished until the last slice", str(chunks.get_pregen_stats()))
	var w2 := chunks.step_predictive_pregen(rev_pos + Vector3(-0.3, 0.0, 0.0), rev_pos + Vector3(-2.3, 0.0, 0.0), 2)
	var w1_ac: Vector2i = w1.get("acre", Vector2i(-1, -1)) as Vector2i
	var w2_ac: Vector2i = w2.get("acre", Vector2i(-1, -1)) as Vector2i
	# Reverse immediately to EAST without pausing!
	var e1 := chunks.step_predictive_pregen(rev_pos + Vector3(-0.3, 0.0, 0.0), rev_pos + Vector3(2.2, 0.0, 0.0), 2)
	var e2 := chunks.step_predictive_pregen(rev_pos, rev_pos + Vector3(2.5, 0.0, 0.0), 2)
	_assert(chunks.get_pregen_stats().cancelled_builds > 0 and not chunks.is_chunk_ready(w1_ac),
		"Reversal discards unfinished west geometry")
	var e1_ac: Vector2i = e1.get("acre", Vector2i(-1, -1)) as Vector2i
	var e2_ac: Vector2i = e2.get("acre", Vector2i(-1, -1)) as Vector2i
	_assert(
		w1_ac.x <= 2 and w2_ac.x <= 2 and e1_ac.x >= 4 and e2_ac.x >= 4,
		"Immediate West->East reversal switches target immediately with zero stale West queue",
		"west=[%s,%s] east=[%s,%s]" % [str(w1_ac), str(w2_ac), str(e1_ac), str(e2_ac)]
	)

	# ------------------------------------------------------------------
	# 5. Zoom Radius Adaptation (Radius 1 vs Radius 2)
	# ------------------------------------------------------------------
	print("-- 5. Zoom Radius Adaptation --")
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)
	chunks.reset_predictive_pregen(true)
	var z_pos := start_pos + Vector3(-2.0, 0.0, 0.0) # lookahead 15m west -> acre (2, 3)
	var r1_built_acres: Array[Vector2i] = []
	var r1_hit_complete := false
	for _zi in range(10):
		var zr := _next_prediction(chunks, z_pos, z_pos + Vector3(-2.0, 0.0, 0.0), 1)
		if int(zr.get("built", 0)) == 1:
			r1_built_acres.append(zr.get("acre", Vector2i(-1, -1)) as Vector2i)
		elif String(zr.get("skipped_reason", "")) == "complete":
			r1_hit_complete = true
			break
	var r1_all_tight := true
	for rac in r1_built_acres:
		if rac.x < 1 or rac.x > 4 or rac.y < 2 or rac.y > 4:
			r1_all_tight = false
	_assert(
		r1_hit_complete and r1_all_tight and r1_built_acres.size() == 3,
		"Zoom-in radius=1 builds only 3 leading edge chunks (1,2..4) and converges to complete",
		"built=%s complete=%s" % [str(r1_built_acres), str(r1_hit_complete)]
	)

	# Now zoom out to radius=2: progressively expands into outer ring (1 chunk/frame)
	var z2_res := _next_prediction(chunks, z_pos, z_pos + Vector3(-2.0, 0.0, 0.0), 2)
	var z2_ac: Vector2i = z2_res.get("acre", Vector2i(-1, -1)) as Vector2i
	_assert(
		int(z2_res.get("built", 0)) == 1 and (z2_ac.x == 0 or z2_ac.y == 1 or z2_ac.y == 5),
		"Zoom-out radius=2 smoothly expands into outer ring 1 chunk/frame",
		"built_acre=%s" % str(z2_ac)
	)

	# ------------------------------------------------------------------
	# A cold zoom should keep the original nine acres visible while filling the outer sixteen.
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)
	var immediate_count := chunks.set_active_window(start_acre, 2, false, true)
	_assert(immediate_count == 0 and chunks.get_active_acre_count() == 9 and chunks.get_pregen_stats().window_missing == 16,
		"Cold zoom enqueues its outer ring without synchronous geometry")
	var near_edge := start_pos + Vector3(-15.0, 0.0, 0.0)
	_assert(not chunks.camera_ground_ready(near_edge, Vector2(40, 20)) and chunks.camera_ground_ready(start_pos, Vector2(20, 20)),
		"Only a camera revealing unbuilt terrain waits for the next slice")
	chunks.step_camera_stream(100)
	chunks.step_camera_stream(100)
	var pending_count := chunks.get_pregen_stats().cancelled_builds as int
	chunks.set_active_window(start_acre, 1, false, true)
	_assert(not chunks.has_pending_window() and not chunks.has_stream_build() and chunks.get_pregen_stats().cancelled_builds > pending_count,
		"Reversing a cold zoom cancels unneeded work")
	chunks.set_active_window(start_acre, 2, false, true)
	chunks.camera_ground_ready(near_edge, Vector2(40, 20))
	chunks.step_camera_stream(100)
	var old_path := kernel.tile_map.get_path(16, 48)
	kernel.tile_map.set_path(16, 48, (old_path + 1) % 8)
	chunks.step_camera_stream(100)
	kernel.tile_map.set_path(16, 48, old_path)
	var switched := chunks.get_pregen_stats().cancelled_builds as int
	_assert(switched >= pending_count + 2 and not chunks.is_chunk_ready(Vector2i(1, 3)),
		"A terrain edit discards partially emitted geometry before publication")
	var stayed_visible := true
	var max_delta := 0
	for frame in 1200:
		var active_before := chunks.get_active_acre_count()
		chunks.step_camera_stream()
		max_delta = maxi(max_delta, chunks.get_active_acre_count() - active_before)
		stayed_visible = stayed_visible and _chunk_has_visual_mesh(chunks, start_acre) and _chunk_has_colliders(chunks, start_acre)
		if not chunks.has_pending_window():
			break
	_assert(stayed_visible and max_delta == 1 and chunks.get_active_acre_count() == 25 and not chunks.has_pending_window(),
		"Stationary cold zoom converges without dropping the previous terrain or collider", str(chunks.get_pregen_stats()))
	chunks.set_active_window(start_acre, 1, false, true)
	chunks.set_active_window(start_acre, 2, false, true)
	_assert(not chunks.has_pending_window() and chunks.get_active_acre_count() == 25, "Warm zoom consumes no build slices")

	cam.set_zoom_target(1.0, true)
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)
	cam.set_zoom_target(IsleCameraRigScript.DEFAULT_OUTDOOR_ZOOM_REF, true)
	_assert(chunks.has_pending_window() and chunks.get_active_acre_count() == 9,
		"Live zoom callback leaves the outer ring queued")
	cam.focus_world_pos(_acre_center_world(5, 4), true)
	_assert(game.get("cam_target_pos") == cam.locked_target_pos and chunks.is_chunk_ready(Vector2i(5, 4))
		and chunks.camera_ground_ready(cam.locked_target_pos, cam.ground_view_half_span()),
		"Explicit snap publishes the new projection together with its visible terrain")

	# 6. Teleport / > 24m Jump Reset + Sync Fallback Zero Holes
	# ------------------------------------------------------------------
	print("-- 6. Teleport Reset & Sync Fallback --")
	chunks.clear_all_chunks()
	chunks.set_active_window(Vector2i(1, 2), 1, true)
	chunks.reset_predictive_pregen(true)
	var tp_from := _acre_center_world(1, 2)
	chunks.step_predictive_pregen(tp_from, tp_from + Vector3(1.5, 0.0, 0.0), 2)
	var tp_to := _acre_center_world(5, 4) # > 100m jump!
	var tp_res := chunks.step_predictive_pregen(tp_to, tp_to + Vector3(-2.0, 0.0, 0.0), 2)
	_assert(
		int(tp_res.get("built", -1)) == 0
		and String(tp_res.get("skipped_reason", "")) == "teleport_reset"
		and chunks.pregen_teleport_resets == 1,
		"Single-frame jump > 24m triggers teleport_reset cleanly",
		"res=%s resets=%d" % [str(tp_res), chunks.pregen_teleport_resets]
	)
	# Kernel teleport sync fallback populates every visible chunk with zero holes
	kernel.teleport_player_to_cell(Vector2i(90, 72))
	var tp_acre := IsleTileMapScript.cell_to_acre(90, 72)
	var tp_rad := kernel._get_stream_radius()
	var tp_holes := 0
	for az_t in range(maxi(0, tp_acre.y - tp_rad), mini(IsleTileMapScript.ACRES_Z, tp_acre.y + tp_rad + 1)):
		for ax_t in range(maxi(0, tp_acre.x - tp_rad), mini(IsleTileMapScript.ACRES_X, tp_acre.x + tp_rad + 1)):
			if not chunks.is_chunk_ready(Vector2i(ax_t, az_t)):
				tp_holes += 1
	_assert(tp_holes == 0, "teleport_player_to_cell leaves zero missing chunks in active window", "holes=%d acre=%s rad=%d" % [tp_holes, str(tp_acre), tp_rad])

	# ------------------------------------------------------------------
	# 7. Season, Snow-Line & Terraforming Invalidation (No Stale Cache!)
	# ------------------------------------------------------------------
	print("-- 7. Season, Snow-Line & Terraforming Invalidation --")
	chunks.apply_season_state("summer", 0.0)
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)
	chunks.reset_predictive_pregen(true)
	# Prebuild hidden west chunk (1, 3) in summer
	var pre_s := _next_prediction(chunks, start_pos, start_pos + Vector3(-2.0, 0.0, 0.0), 2)
	var hidden_ac: Vector2i = pre_s.get("acre", Vector2i(-1, -1)) as Vector2i
	_assert(
		hidden_ac.x >= 0
		and not bool((chunks._chunks[hidden_ac] as Dictionary).get("visible", true))
		and chunks.is_chunk_ready(hidden_ac)
		and _chunk_has_colliders(chunks, hidden_ac),
		"Prebuilt hidden chunk is ready in summer with physics colliders",
		"hidden_acre=%s" % str(hidden_ac)
	)

	# Switch season to winter -> visible chunks rebuild immediately, hidden chunk visuals invalidate while colliders stay!
	chunks.apply_season_state("winter", 0.85)
	var vis_all_winter := true
	for az_w in range(2, 5):
		for ax_w in range(2, 5):
			var wcd: Dictionary = chunks._chunks.get(Vector2i(ax_w, az_w), {}) as Dictionary
			if String(wcd.get("season_sig", "")) != "winter" or not chunks.is_chunk_ready(Vector2i(ax_w, az_w)):
				vis_all_winter = false
	_assert(
		vis_all_winter
		and (not chunks.is_chunk_ready(hidden_ac))
		and (not _chunk_has_visual_mesh(chunks, hidden_ac))
		and _chunk_has_colliders(chunks, hidden_ac),
		"Season switch rebuilds visible chunks to winter, clears hidden stale summer meshes, and preserves colliders",
		"hidden_ready=%s has_mesh=%s has_col=%s" % [str(chunks.is_chunk_ready(hidden_ac)), str(_chunk_has_visual_mesh(chunks, hidden_ac)), str(_chunk_has_colliders(chunks, hidden_ac))]
	)

	# Panning back toward hidden_ac rebuilds it in winter
	var rebuilt_winter := _next_prediction(chunks, start_pos, start_pos + Vector3(-2.0, 0.0, 0.0), 2)
	var rw_ac: Vector2i = rebuilt_winter.get("acre", Vector2i(-1, -1)) as Vector2i
	_assert(
		int(rebuilt_winter.get("built", 0)) == 1
		and chunks.is_chunk_ready(rw_ac)
		and String((chunks._chunks[rw_ac] as Dictionary).get("season_sig", "")) == "winter",
		"Predictive pregen rebuilds invalidated hidden chunk in winter season",
		"rebuilt=%s sig=%s" % [str(rw_ac), String((chunks._chunks.get(rw_ac, {}) as Dictionary).get("season_sig", ""))]
	)

	# Snow-line threshold toggle within same season_id ("spring" 0.0 -> 0.60 -> 0.0)
	chunks.apply_season_state("spring", 0.0)
	var pre_sp := _next_prediction(chunks, start_pos, start_pos + Vector3(-2.0, 0.0, 0.0), 2)
	var sp_ac: Vector2i = pre_sp.get("acre", Vector2i(-1, -1)) as Vector2i
	chunks.apply_season_state("spring", 0.60)
	_assert(
		not chunks.is_chunk_ready(sp_ac) and not _chunk_has_visual_mesh(chunks, sp_ac),
		"Snow-cover crossing 0.45 threshold invalidates hidden prebuilt chunk cleanly",
		"acre=%s" % str(sp_ac)
	)
	chunks.apply_season_state("summer", 0.0)

	# Terraforming invalidation: unlock designer & apply real terraform op + hidden acre invalidation
	kernel.session.commit_op("player", "unlock_designer_for_pregen_test", func() -> Dictionary:
		kernel.island_eval.island_designer_unlocked = true
		kernel.pockets.add_item("stone", 1)
		kernel.pockets.add_item("clay", 1)
		kernel.onboarding.unlock_app("designer")
		for pid in IsleTerraformingScript.VALID_PERMIT_IDS:
			kernel.terraforming.unlock_permit(pid)
		return {"ok": true}
	)
	var open_cell := _find_open_grass_cell(kernel.tile_map)
	_assert(open_cell.x >= 0, "Found open inland grass cell for terraforming test (%s)" % str(open_cell))
	if open_cell.x >= 0:
		kernel.teleport_player_to_cell(open_cell + Vector2i(-1, 0))
		var h_on := kernel.toggle_terraforming_helmet_op(1)
		kernel.terraforming.set_active_mode("cliff")
		var tf_res := kernel.terraform_apply_op(open_cell, true)
		var tf_acres: Array = tf_res.get("dirty_acres", []) as Array
		var tf_synced := bool(h_on.get("ok", false)) and bool(tf_res.get("ok", false)) and not tf_acres.is_empty()
		for ac_v in tf_acres:
			var ac := ac_v as Vector2i
			if not chunks.is_chunk_ready(ac) or int((chunks._chunks[ac] as Dictionary).get("terrain_rev", -1)) != kernel.tile_map.terrain_revision:
				tf_synced = false
		kernel.toggle_terraforming_helmet_op(0)
		_assert(tf_synced, "terraform_apply_op immediately rebuilds dirty acres with latest terrain_revision", "rev=%d acres=%s" % [kernel.tile_map.terrain_revision, str(tf_acres)])

		# Also verify explicit invalidate_acre on a hidden prebuilt chunk refreshes cleanly
		var far_hidden_ac := Vector2i(0, 0) if IsleTileMapScript.cell_to_acre(open_cell.x, open_cell.y).x >= 3 else Vector2i(6, 5)
		chunks.rebuild_acre(far_hidden_ac.x, far_hidden_ac.y)
		if chunks._chunks.has(far_hidden_ac):
			(chunks._chunks[far_hidden_ac]["root"] as Node3D).visible = false
			chunks._chunks[far_hidden_ac]["visible"] = false
		chunks.invalidate_acre(far_hidden_ac.x, far_hidden_ac.y)
		_assert(
			not chunks.is_chunk_ready(far_hidden_ac) and not _chunk_has_visual_mesh(chunks, far_hidden_ac),
			"invalidate_acre clears stale visual mesh on hidden prebuilt chunk",
			"acre=%s" % str(far_hidden_ac)
		)
		var sync_after_inv := chunks.set_active_window(far_hidden_ac, 1, false)
		_assert(
			sync_after_inv >= 1 and chunks.is_chunk_ready(far_hidden_ac) and _chunk_has_visual_mesh(chunks, far_hidden_ac),
			"Activating invalidated chunk rebuilds fresh mesh cleanly with zero holes",
			"rebuilt=%d" % sync_after_inv
		)

	# ------------------------------------------------------------------
	# 8. Strict Pause & Clean State Across Interior, Desktop Pet, Tour & Harbor
	# ------------------------------------------------------------------
	print("-- 8. Interior, Desktop Pet, Mystery Tour & Harbor Isolation --")
	# 8a. Interior pause
	kernel.teleport_player_to_cell(kernel._get_initial_spawn_cell())
	await _frames(2)
	var enter_in: Dictionary = kernel.enter_player_home("main")
	_assert(bool(enter_in.get("ok", false)) and kernel.interior_stage.is_active, "Entered player home interior")
	var builds_before_in := chunks.pregen_total_builds
	cam.desired_target_pos = cam.locked_target_pos + Vector3(8.0, 0.0, 0.0)
	await _frames(6)
	_assert(
		not kernel._should_run_predictive_terrain_pregen() and chunks.pregen_total_builds == builds_before_in,
		"Predictive pregen strictly paused while indoors",
		"builds_before=%d builds_after=%d" % [builds_before_in, chunks.pregen_total_builds]
	)
	kernel.exit_interior()
	await _frames(2)
	_assert(not kernel.interior_stage.is_active and kernel._should_run_predictive_terrain_pregen(), "Predictive pregen gate re-enables cleanly after exiting interior")

	# 8b. Desktop pet mode pause
	kernel.desktop_pet_mode.allow_headless_sim_for_test = true
	var pet_enter := kernel.enter_desktop_pet_mode()
	_assert(bool(pet_enter.get("ok", false)) and kernel.is_desktop_pet_active(), "Entered desktop pet mode", str(pet_enter))
	var builds_before_pet := chunks.pregen_total_builds
	cam.desired_target_pos = cam.locked_target_pos + Vector3(-12.0, 0.0, 0.0)
	await _frames(6)
	_assert(
		not kernel._should_run_predictive_terrain_pregen() and chunks.pregen_total_builds == builds_before_pet,
		"Predictive pregen strictly paused during desktop pet mode",
		"builds_before=%d builds_after=%d" % [builds_before_pet, chunks.pregen_total_builds]
	)
	kernel.exit_desktop_pet_mode(true)
	await _frames(2)
	_assert(not kernel.is_desktop_pet_active() and kernel._should_run_predictive_terrain_pregen(), "Predictive pregen gate re-enables cleanly after exiting desktop pet mode")

	game.set_performance_tier("turbo")
	_assert(chunks.trim_distant_visuals and kernel.world_props.lightweight_visuals, "Turbo reaches both terrain and props")
	chunks.set_active_window(Vector2i(1, 1), 1, true)
	var old_acre := Vector2i(1, 1)
	_assert(_chunk_has_visual_mesh(chunks, old_acre) and _chunk_has_colliders(chunks, old_acre), "Source acre starts with visuals and physics")
	chunks.set_active_window(Vector2i(5, 4), 1, true)
	_assert(not _chunk_has_visual_mesh(chunks, old_acre) and _chunk_has_colliders(chunks, old_acre), "Distant terrain releases visuals while retaining physics")
	chunks.set_active_window(Vector2i(1, 1), 1, true)
	_assert(_chunk_has_visual_mesh(chunks, old_acre), "Revisited terrain rebuilds immediately")

	var partner := kernel.world_props.get_npc_actor("starter_uchi")
	_assert(partner != null and partner.defer_offscreen_pose, "Turbo enables offscreen poses for the partner")
	if partner != null:
		var original_position := partner.position
		partner.position.x += 500.0
		partner._sync_voxel_rig(0.0, true)
		partner._sync_voxel_rig(0.016)
		_assert(partner._pending_pose_dt > 0.0, "Offscreen pose waits for a visual update")
		kernel.world_props.refresh_capture_decorations(game.pixel_cam)
		_assert(partner._pending_pose_dt == 0.0, "Agent capture samples current pose")
		partner.position = original_position
		partner._sync_voxel_rig(0.0, true)

	# 8c. Mystery Tour map switch isolation
	kernel.wallet.add_miles(5000)
	kernel.pockets.add_item("nook_miles_ticket", 1)
	var tour_dep := kernel.depart_mystery_tour()
	_assert(bool(tour_dep.get("ok", false)) and kernel.mystery_tour.is_active, "Departed to Mystery Tour island")
	var tour_clean_after_dep := (
		kernel._stashed_main_terrain_chunks.is_empty() and
		chunks.tile_map == kernel.mystery_tour.tour_map
		and chunks.tile_map != kernel.tile_map
		and not chunks._pregen_has_last_pos
		and chunks._pregen_last_look_acre == Vector2i(-99, -99)
	)
	_assert(tour_clean_after_dep, "Mystery Tour switch resets pregen state and binds strictly to tour_map")
	# Pan slightly on tour map: any pregen chunk MUST belong strictly to tour_map's instance_id!
	var tour_map_id := kernel.mystery_tour.tour_map.get_instance_id()
	cam.pan_by_input(Vector2(1.0, 0.0), false, 1.0 / 60.0)
	await _frames(3)
	var all_tour_chunks_match := true
	for ak_t in chunks._chunks.keys():
		if int((chunks._chunks[ak_t] as Dictionary).get("map_id", 0)) != tour_map_id:
			all_tour_chunks_match = false
	_assert(all_tour_chunks_match and kernel.tile_map.write_fence, "Tour pregen never builds against fenced main island map")
	var tour_ret := kernel.return_from_mystery_tour()
	_assert(
		bool(tour_ret.get("ok", false))
		and chunks.tile_map == kernel.tile_map
		and not chunks._pregen_has_last_pos,
		"Returning from Mystery Tour resets pregen state and restores main tile_map cleanly"
	)

	# 8d. Public Harbor map switch isolation
	if not kernel.nook_stop.redeemed_once.has("harbor_pass"):
		kernel.nook_stop.redeemed_once.append("harbor_pass")
	var hb_dep := kernel.depart_to_harbor(true)
	_assert(bool(hb_dep.get("ok", false)) and kernel.is_on_harbor(), "Departed to Public Harbor")
	var hb_clean: bool = (
		kernel._stashed_main_terrain_chunks.is_empty() and
		chunks.tile_map == kernel.harbor_excursion.harbor_map
		and chunks.tile_map != kernel.tile_map
		and not chunks._pregen_has_last_pos
		and chunks._pregen_last_look_acre == Vector2i(-99, -99)
	)
	_assert(hb_clean, "Harbor switch resets pregen state and binds strictly to harbor_map")
	var hb_map_id = kernel.harbor_excursion.harbor_map.get_instance_id()
	cam.pan_by_input(Vector2(-1.0, 0.0), false, 1.0 / 60.0)
	await _frames(3)
	var all_hb_chunks_match := true
	for ak_h in chunks._chunks.keys():
		if int((chunks._chunks[ak_h] as Dictionary).get("map_id", 0)) != hb_map_id:
			all_hb_chunks_match = false
	_assert(all_hb_chunks_match, "Harbor pregen builds strictly against harbor_map (zero cross-map leakage)")
	var hb_ret := kernel.return_from_harbor()
	_assert(
		bool(hb_ret.get("ok", false))
		and chunks.tile_map == kernel.tile_map
		and not chunks._pregen_has_last_pos,
		"Returning from Harbor resets pregen state and restores main tile_map cleanly"
	)

	game.set_performance_tier("quality")
	_assert(not chunks.trim_distant_visuals and not kernel.world_props.lightweight_visuals, "Quality restores normal caching")

	# 8e. Mismatched map guard (never pregen if tile_map differs from active outdoor map!)
	var dummy_map := IsleTileMapScript.new()
	chunks.tile_map = dummy_map
	_assert(not kernel._should_run_predictive_terrain_pregen(), "Gate blocks pregen if terrain_chunks.tile_map mismatches active outdoor map")
	chunks.tile_map = kernel.tile_map
	chunks.clear_all_chunks()
	chunks.set_active_window(start_acre, 1, true)

	# ------------------------------------------------------------------
	# 9. Off-Screen Walking Colliders, Pathfinding & Agent `look` Ground
	# ------------------------------------------------------------------
	print("-- 9. Off-Screen Colliders, Pathfinding & Agent Look Capture Ground --")
	cam.snap_immediate(start_pos)
	chunks.set_active_window(start_acre, 1, true)
	var far_route_acre := Vector2i(0, 1)
	var far_wp := _acre_center_world(far_route_acre.x, far_route_acre.y)
	chunks.ensure_route_ground([far_wp])
	_assert(
		chunks._chunks.has(far_route_acre)
		and _chunk_has_colliders(chunks, far_route_acre)
		and not _chunk_has_visual_mesh(chunks, far_route_acre)
		and not bool((chunks._chunks[far_route_acre] as Dictionary).get("visible", true)),
		"ensure_route_ground populates hidden off-screen physics colliders"
	)

	# Pan elsewhere + switch season -> off-screen route colliders MUST remain intact!
	chunks.step_predictive_pregen(start_pos, start_pos + Vector3(2.0, 0.0, 0.0), 2)
	chunks.apply_season_state("autumn", 0.0)
	_assert(_chunk_has_colliders(chunks, far_route_acre), "Pregen & season switch NEVER remove off-screen walking colliders")

	# Pathfinding across multiple acres stays intact
	var p_from := kernel._get_initial_spawn_cell()
	var p_from_acre := IsleTileMapScript.cell_to_acre(p_from.x, p_from.y)
	var p_to := Vector2i(-1, -1)
	for cz_n in range(12, IsleTileMapScript.HEIGHT - 12, 2):
		for cx_n in range(12, IsleTileMapScript.WIDTH - 12, 2):
			var cand_c := Vector2i(cx_n, cz_n)
			var cand_ac := IsleTileMapScript.cell_to_acre(cx_n, cz_n)
			if cand_ac != p_from_acre and absi(cand_ac.x - p_from_acre.x) + absi(cand_ac.y - p_from_acre.y) >= 2:
				if kernel.tile_nav.is_walkable(cx_n, cz_n) and kernel.tile_nav.are_cells_connected(p_from, cand_c):
					p_to = cand_c
					break
		if p_to.x >= 0:
			break
	var nav_res: Dictionary = kernel.tile_nav.find_path_world(
		kernel.tile_map.cell_center_world(p_from.x, p_from.y),
		kernel.tile_map.cell_center_world(p_to.x, p_to.y),
		false,
		false,
		true
	) if p_to.x >= 0 else {"ok": false}
	_assert(p_to.x >= 0 and bool(nav_res.get("ok", false)) and (nav_res.get("waypoints", []) as Array).size() >= 2, "Multi-acre TileNav pathfinding remains 100% intact", "from=%s to=%s" % [str(p_from), str(p_to)])

	# Agent `look` capture ground (`show_capture_ground`) rebuilds invalidated far acre cleanly without moving main window!
	var center_before_look := chunks._active_center_acre
	var rad_before_look := chunks._active_radius
	var cold_ready := chunks.show_capture_ground(far_wp, "cancelled")
	_assert(not cold_ready and chunks.has_pending_capture() and not chunks.is_chunk_ready(far_route_acre),
		"Cold look queues geometry without making partial chunks visible")
	chunks.step_camera_stream(100, true)
	chunks.cancel_capture("cancelled")
	_assert(not chunks.has_pending_capture() and not chunks.has_stream_build(), "Revoking the ticket removes its camera request")
	var look_ready := chunks.show_capture_ground(far_wp, "capture")
	for frame in 600:
		if look_ready:
			break
		chunks.step_camera_stream(IsleTerrainChunksScript.STREAM_BUDGET_US, true)
		look_ready = chunks.show_capture_ground(far_wp, "capture")
	_assert(look_ready and not chunks.has_pending_capture(), "Capture-only streaming converges with player pregen paused")
	var look_cd: Dictionary = chunks._chunks.get(far_route_acre, {}) as Dictionary
	var look_root: Node3D = look_cd.get("root", null) as Node3D
	_assert(
		chunks.is_chunk_ready(far_route_acre)
		and String(look_cd.get("season_sig", "")) == "autumn"
		and _chunk_has_visual_mesh(chunks, far_route_acre)
		and look_root != null and look_root.visible
		and chunks._active_center_acre == center_before_look
		and chunks._active_radius == rad_before_look,
		"Agent look show_capture_ground rebuilds invalidated far acre in current season without moving main window",
		"sig=%s root_vis=%s center=%s" % [String(look_cd.get("season_sig", "")), str(look_root.visible if look_root != null else false), str(chunks._active_center_acre)]
	)

	chunks._on_capture_frame_post_draw()
	_assert(not look_root.visible and _chunk_has_colliders(chunks, far_route_acre),
		"After the draw, the borrowed ground is hidden while its colliders stay live")
	await _frames(2)
	kernel.shutdown_kernel()
	game.free()
	await _check_large_viewports(boot_args, tmp_root.path_join("wide"))
	_cleanup_temp_dir(tmp_root)
	if _fail > 0:
		printerr("ISLE_TERRAIN_PREGEN_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for fm in _failures:
			printerr("  -> %s" % fm)
		quit(1)
		return
	print("ISLE_TERRAIN_PREGEN_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _check_large_viewports(boot_args: PackedStringArray, save_root: String) -> void:
	root.size = Vector2i(1920, 1080)
	var game := MainScript.new()
	root.add_child(game)
	await process_frame
	var result := game.boot_isle_kernel(boot_args, save_root)
	_assert(result.ok, "1080p direct boot", str(result))
	if not result.ok:
		game.free()
		return
	var kernel: IsleKernelScript = game.isle_kernel
	var chunks := kernel.terrain_chunks
	var cam := kernel.camera_rig
	# A tent near the acre center needs fewer chunks than one near the edge.
	_assert(chunks._active_center_acre == cam.current_cam_acre
		and chunks.camera_ground_ready(cam.locked_target_pos, cam.ground_view_half_span())
		and kernel.world_props._camera_view_radius == chunks._active_radius,
		"1080p direct boot covers the actual tent view")
	# Pan to a fixed boundary so this always exercises the second northern row.
	cam.focus_world_pos(Vector3(-13.0, 1.15, 37.25), true)
	var north := cam.current_cam_acre + Vector2i.UP * 2
	_assert(chunks._active_center_acre == cam.current_cam_acre and chunks._active_radius == 2
		and chunks.is_chunk_ready(north) and chunks._chunks[north].root.visible and _chunk_has_visual_mesh(chunks, north)
		and kernel.world_props._camera_view_radius == 2, "1080p terrain and props cover the first pan",
		"focus=%s terrain=%d props=%d" % [cam.locked_target_pos, chunks._active_radius, kernel.world_props._camera_view_radius])

	# The northern row enters the viewport before the camera leaves the dock acre.
	root.size = Vector2i(2560, 1440)
	await _frames(2)
	cam.focus_world_pos(Vector3(-1, 0, 71.75), true)
	var scale_before := cam.pixel_scale_step
	var zoom_before := cam.zoom_scale
	root.size = Vector2i(3840, 2160)
	await _frames(2)
	var edge := Vector2i(3, 2)
	_assert(cam.pixel_scale_step == scale_before and cam.zoom_scale == zoom_before
		and cam.current_cam_acre == Vector2i(3, 5) and chunks.is_chunk_ready(edge)
		and chunks._chunks[edge].root.visible and _chunk_has_visual_mesh(chunks, edge)
		and kernel.world_props._camera_view_radius == 3, "4K resize reveals the third row with unchanged zoom and camera acre",
		"focus=%s span=%s terrain=%d props=%d" % [cam.locked_target_pos, cam.ground_view_half_span(), chunks._active_radius, kernel.world_props._camera_view_radius])
	kernel.shutdown_kernel()
	game.free()
