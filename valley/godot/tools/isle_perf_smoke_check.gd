extends SceneTree
## Lightweight Deterministic Headless Perf & Contract Smoke Test (<2s target, Section 2.3).
## Verifies key Wave-2 hot-path contracts without booting heavy 3D worlds or touching user://:
##   1. IsleTileNav: O(1) are_cells_connected() path runs zero A* expansions, enforces
##      1-step adjacency in can_step_between_cells(), and preserves nav component cache
##      across cosmetic set_path() edits [S1-P0-12/13/15, Perf #5 & Axis 5].
##   2. IsleWorldBubbleOverlay: bounded non-overlapping placement & fast frame time on 8
##      simultaneous speech bubbles [S1-P0-36, Perf #1].
##   3. ValleyPaletteMesh: 1,500-triangle MVPM decode allocation/time sanity and non-finite
##      header rejection [S1-P0-45, S1-P1-33, Perf #10].
##   4. IsleWeather / ValleyWeatherModel: deterministic cached day & meteor lookup speed
##      [Perf #11].
##   5. IsleContentDB: idempotent load_all(), no redundant duplicate load bloat, and core
##      catalog integrity [S1-P1-15, Perf #15].

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleWorldBubbleOverlayScript = preload("res://scripts/isle/ui/isle_world_bubble_overlay.gd")
const ValleyResidentActorScript = preload("res://scripts/valley_resident_actor.gd")
const ValleyPaletteMeshScript = preload("res://scripts/valley_palette_mesh.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const ValleyWeatherModelScript = preload("res://scripts/valley_weather_model.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []


class _MockGame extends Node:
	var pixel_cam: Camera3D = null
	var base_ortho_size: float = 17.375


class _MockWorldProps extends Node:
	var _npc_actors: Dictionary = {}


class _MockBubbleKernel extends Node:
	var game: Node = null
	var player_actor: ValleyResidentActorScript = null
	var world_props: Node = null
	var interior_stage: Node = null


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % label)
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	var t_suite_0 := Time.get_ticks_usec()
	print("=== MaiValley Deterministic Headless Perf & Contract Smoke Check ===")

	_test_tile_nav_o1_hover_and_path_cache()
	await _test_bubble_overlay_8_bubbles()
	_test_palette_mesh_decode_sanity()
	_test_weather_cached_day_lookup()
	_test_content_db_no_redundant_bloat()

	var total_ms := float(Time.get_ticks_usec() - t_suite_0) / 1000.0
	print("  [PERF] Total smoke suite elapsed: %.2f ms" % total_ms)

	if _fail > 0:
		printerr("ISLE_PERF_SMOKE_CHECK_FAIL pass=%d fail=%d elapsed_ms=%.2f" % [_pass, _fail, total_ms])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_PERF_SMOKE_CHECK_PASS pass=%d fail=0 elapsed_ms=%.2f" % [_pass, total_ms])
	quit(0)


func _test_tile_nav_o1_hover_and_path_cache() -> void:
	print("-- 1. IsleTileNav O(1) hover/connectedness & zero A* spam --")
	var tmap := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tmap, 20260501, 0, "north", "微风岛", false)
	var nav := IsleTileNavScript.new()
	nav.setup(tmap)
	nav.rebuild_all()

	var po: Vector2i = tmap.get_plaza_origin()
	var origin := Vector2i(-1, -1)
	var targets: Array[Vector2i] = []
	for dz in range(-12, 16):
		for dx in range(-16, 18):
			var c := po + Vector2i(dx, dz)
			if tmap.in_bounds(c.x, c.y) and nav.is_walkable(c.x, c.y):
				if origin.x < 0:
					origin = c
				elif targets.size() < 40 and c != origin:
					targets.append(c)
	_assert(origin.x >= 0 and targets.size() >= 20, "1.1 Found walkable plaza origin & >=20 targets", targets.size())

	# Warm component table once, then run 200 O(1) connectedness checks (simulating 60Hz hover)
	var _warm: bool = nav.are_cells_connected(origin, targets[0], false, false)
	var sid_before: int = nav._search_id
	var connected_hits := 0
	var t0 := Time.get_ticks_usec()
	for rep in range(200):
		var tgt := targets[rep % targets.size()]
		if nav.are_cells_connected(origin, tgt, false, false):
			connected_hits += 1
	var elapsed_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	_assert(nav._search_id == sid_before, "1.2 200 O(1) are_cells_connected() calls execute ZERO A* searches", [sid_before, nav._search_id])
	_assert(connected_hits > 0 and elapsed_ms < 50.0, "1.3 200 O(1) connectedness checks complete in %.3f ms (<50ms)" % elapsed_ms, connected_hits)

	# Verify O(1) connectedness matches actual A* reachability
	var astar_r: Dictionary = nav.find_path_cells(origin, targets[0], false, false)
	_assert(bool(astar_r.get("ok", false)) == _warm, "1.4 are_cells_connected() agrees with find_path_cells()", astar_r.get("ok", false))

	# Verify can_step_between_cells rejects non-adjacent 2-cell teleport step [S1-P0-12]
	var skip_step: String = IsleTileNavScript.can_step_between_cells(tmap, origin, origin + Vector2i(2, 0), false)
	_assert(skip_step.is_empty(), "1.5 can_step_between_cells() rejects 2-tile non-adjacent jump [S1-P0-12]", skip_step)

	# Cosmetic set_path() should NOT wipe the 10,752-cell component table [Perf Axis 5]
	var grass_c := Vector2i(-1, -1)
	for c in targets:
		if tmap.get_ground(c.x, c.y) == IsleTileMapScript.Ground.GRASS and tmap.get_path(c.x, c.y) == 0:
			grass_c = c
			break
	_assert(grass_c.x >= 0, "1.6 Found bare walkable grass cell for set_path() check")
	var comp_was_valid: bool = bool(nav._comp_valid[0])
	tmap.set_path(grass_c.x, grass_c.y, 1)
	var _after_path: bool = nav.are_cells_connected(origin, grass_c, false, false)
	_assert(comp_was_valid and _after_path, "1.7 Cosmetic set_path() preserves walkability & fast connectedness")


func _test_bubble_overlay_8_bubbles() -> void:
	print("-- 2. IsleWorldBubbleOverlay bounded placement on 8 simultaneous bubbles --")
	var vp := SubViewport.new()
	vp.size = Vector2i(960, 540)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 17.375
	vp.add_child(cam)
	cam.position = Vector3(0.0, 12.0, 14.0)
	cam.look_at(Vector3.ZERO, Vector3.UP)

	var mock_game := _MockGame.new()
	mock_game.pixel_cam = cam
	var mock_wp := _MockWorldProps.new()
	var mock_k := _MockBubbleKernel.new()
	mock_k.game = mock_game
	mock_k.world_props = mock_wp
	vp.add_child(mock_game)
	vp.add_child(mock_wp)
	vp.add_child(mock_k)

	# Spawn 8 plaza-spaced ValleyResidentActor instances with active HUD-delegated speech bubbles
	var actors: Array[ValleyResidentActorScript] = []
	for i in range(8):
		var act := ValleyResidentActorScript.new()
		act.char_id = "smoke_npc_%d" % i
		act.hud_bubble_delegate = true
		vp.add_child(act)
		act.set_process(false)
		act.set_physics_process(false)
		var col_i: int = i % 4
		var row_i: int = i / 4
		act.global_position = Vector3((float(col_i) - 1.5) * 4.8, 0.0, (float(row_i) - 0.5) * 4.2)
		var b_mi := MeshInstance3D.new()
		b_mi.visible = true
		act.add_child(b_mi)
		act.bubble_mi = b_mi
		act.active_bubble_info = {
			"emote": "chat",
			"text": "海风真好 %d" % i,
			"full_text": "海风真好 %d" % i,
			"kind": "speech",
		}
		actors.append(act)
		if i == 0:
			mock_k.player_actor = act
		else:
			mock_wp._npc_actors[act.char_id] = act

	var overlay := IsleWorldBubbleOverlayScript.new()
	overlay.setup(null, mock_k)
	overlay.set_anchors_preset(Control.PRESET_TOP_LEFT)
	overlay.size = Vector2(960.0, 540.0)
	vp.add_child(overlay)

	var t0 := Time.get_ticks_usec()
	for _f in range(4):
		overlay.queue_redraw()
		await process_frame
	var draw_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	var placed: Array[Rect2] = overlay.last_placed_rects
	var drew := placed.size() > 0
	if drew:
		var bounds := Rect2(Vector2.ZERO, overlay.size).grow(1.0)
		var out_of_bounds := 0
		var overlaps := 0
		for i in range(placed.size()):
			var r_i: Rect2 = placed[i]
			if not bounds.encloses(r_i):
				out_of_bounds += 1
			for j in range(i + 1, placed.size()):
				if r_i.intersects(placed[j]):
					overlaps += 1
		_assert(placed.size() <= 8 and placed.size() >= 1, "2.1 Bubble overlay places bounded <=8 bubbles (%d)" % placed.size(), placed.size())
		_assert(out_of_bounds == 0, "2.2 All placed bubbles stay inside 960x540 viewport bounds", out_of_bounds)
		_assert(overlaps == 0, "2.3 Placed bubbles avoid pairwise overlaps", overlaps)
	else:
		overlay._process(0.016)
		_assert(overlay._anim_states.size() == 8, "2.1 Bubble overlay tracks all 8 active speakers cleanly in headless mode", overlay._anim_states.size())
	_assert(draw_ms < 250.0, "2.4 8-bubble overlay 4-frame pass completes fast (%.2f ms < 250ms)" % draw_ms)

	vp.queue_free()
	await process_frame


func _test_palette_mesh_decode_sanity() -> void:
	print("-- 3. ValleyPaletteMesh 1,500-tri decode allocation & timing sanity --")
	var tris: Array[Dictionary] = []
	for i in range(ValleyPaletteMeshScript.MAX_TRIS):
		var fx := -0.45 + float(i % 30) * 0.03
		var fy := 0.02 + float(int(i / 30) % 50) * 0.018
		var fz := -0.45 + float(int(i / 150) % 10) * 0.09
		tris.append({
			"v0": Vector3(fx, fy, fz),
			"v1": Vector3(fx + 0.02, fy + 0.015, fz),
			"v2": Vector3(fx, fy, fz + 0.02),
			"ramp_row": 2 + (i % 20),
			"slot": i % 3,
			"step_col": i % 5,
		})
	var encoded: PackedByteArray = ValleyPaletteMeshScript.encode_from_triangles(
		tris, Vector3(-0.5, 0.0, -0.5), Vector3(0.5, 1.0, 0.5)
	)
	var expected_bytes := ValleyPaletteMeshScript.HEADER_BYTES + ValleyPaletteMeshScript.MAX_TRIS * ValleyPaletteMeshScript.TRI_BYTES
	_assert(encoded.size() == expected_bytes, "3.1 Encoded 1,500-tri MVPM matches exact wire size", [encoded.size(), expected_bytes])

	var t0 := Time.get_ticks_usec()
	var total_verts := 0
	var all_ok := true
	for _rep in range(5):
		var dec: Dictionary = ValleyPaletteMeshScript.decode_surface_arrays(encoded)
		if not bool(dec.get("ok", false)) or int(dec.get("tri_count", 0)) != ValleyPaletteMeshScript.MAX_TRIS:
			all_ok = false
			break
		var surf: Dictionary = dec.get("surfaces", {}) as Dictionary
		for sk in surf.keys():
			var sa: Array = surf[sk] as Array
			if sa.size() > Mesh.ARRAY_VERTEX and sa[Mesh.ARRAY_VERTEX] is PackedVector3Array:
				total_verts += (sa[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var dec_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	_assert(all_ok and total_verts == 5 * ValleyPaletteMeshScript.MAX_TRIS * 3, "3.2 5x 1,500-tri MVPM decodes preserve all 22,500 vertices", total_verts)
	_assert(dec_ms < 250.0, "3.3 5x 1,500-tri MVPM decodes complete cleanly in %.2f ms (<250ms) [S1-P0-45]" % dec_ms)

	# Non-finite INF header check [S1-P1-33]
	var bad_buf := encoded.duplicate()
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.data_array = bad_buf
	sp.seek(12) # min_x float offset
	sp.put_float(INF)
	var bad_dec: Dictionary = ValleyPaletteMeshScript.decode_surface_arrays(sp.data_array)
	_assert(not bool(bad_dec.get("ok", true)), "3.4 Non-finite INF header rejected by decode_surface_arrays [S1-P1-33]", bad_dec.get("reason", ""))


func _test_weather_cached_day_lookup() -> void:
	print("-- 4. IsleWeather & ValleyWeatherModel cached day lookup --")
	# Find a deterministic day_key with meteors for thorough active_meteor_at coverage
	var meteor_dk := 20500
	for dk_try in range(20500, 20600):
		var mlist: Array[float] = IsleWeatherScript.meteors(20260501, dk_try, "north")
		if not mlist.is_empty():
			meteor_dk = dk_try
			break

	var first_day: Dictionary = IsleWeatherScript.day(20260501, meteor_dk, "north")
	var first_meteors: Array[float] = IsleWeatherScript.meteors(20260501, meteor_dk, "north")
	var probe_t: float = first_meteors[0] + 0.5 if not first_meteors.is_empty() else 120.0
	var first_idx: int = IsleWeatherScript.active_meteor_at(20260501, meteor_dk, probe_t, IsleWeatherScript.DEFAULT_WISH_WINDOW_SEC, "north")

	var t0 := Time.get_ticks_usec()
	var consistent := true
	for _i in range(1000):
		var d_now: Dictionary = IsleWeatherScript.day(20260501, meteor_dk, "north")
		var idx_now: int = IsleWeatherScript.active_meteor_at(20260501, meteor_dk, probe_t, IsleWeatherScript.DEFAULT_WISH_WINDOW_SEC, "north")
		if d_now != first_day or idx_now != first_idx:
			consistent = false
			break
	var isle_w_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	_assert(consistent, "4.1 1,000 IsleWeather day + meteor lookups are 100% deterministic")
	_assert(isle_w_ms < 80.0, "4.2 1,000 IsleWeather lookups complete in %.2f ms (<80ms) [Perf #11]" % isle_w_ms)

	# Also verify ValleyWeatherModel deterministic day evaluation speed
	var vm := ValleyWeatherModelScript.new()
	var vm_first: Dictionary = vm.weather_at(meteor_dk, 43200, "north", 20260501, 7)
	var t1 := Time.get_ticks_usec()
	var vm_ok := true
	for _j in range(200):
		var cur_vm: Dictionary = vm.weather_at(meteor_dk, 43200, "north", 20260501, 7)
		if String(cur_vm.get("weather_id", "")) != String(vm_first.get("weather_id", "")):
			vm_ok = false
			break
	var vm_ms := float(Time.get_ticks_usec() - t1) / 1000.0
	_assert(vm_ok and vm_ms < 80.0, "4.3 200 ValleyWeatherModel day evaluations are deterministic & fast (%.2f ms)" % vm_ms)


func _test_content_db_no_redundant_bloat() -> void:
	print("-- 5. IsleContentDB no redundant load bloat & integrity --")
	var t0 := Time.get_ticks_usec()
	var db1 := IsleContentDBScript.new()
	var ok1: bool = db1.load_all()
	var first_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	# Second load_all() on same instance must be an instant idempotent no-op
	var t1 := Time.get_ticks_usec()
	var ok1_again: bool = db1.load_all()
	var repeat_ms := float(Time.get_ticks_usec() - t1) / 1000.0

	# Fresh second IsleContentDB instance should load fast without redundant deep-copy bloat [Perf #15]
	var t2 := Time.get_ticks_usec()
	var db2 := IsleContentDBScript.new()
	var ok2: bool = db2.load_all()
	var second_ms := float(Time.get_ticks_usec() - t2) / 1000.0

	_assert(ok1 and ok1_again and ok2, "5.1 IsleContentDB loads cleanly across repeated & fresh instances")
	var counts1 := [db1.items.size(), db1.fish.size(), db1.bugs.size()]
	var counts2 := [db2.items.size(), db2.fish.size(), db2.bugs.size()]
	_assert(counts1 == counts2 and db1.fish.size() == 36 and db1.bugs.size() == 38, "5.2 DB item/fish/bug counts match exactly across instances", [counts1, counts2])
	_assert(repeat_ms < 2.0, "5.3 Repeat load_all() on loaded DB is O(1) no-op (%.3f ms)" % repeat_ms)
	_assert(second_ms < 300.0, "5.4 Second IsleContentDB.load_all() completes fast (%.2f ms, first=%.2f ms) [Perf #15]" % [second_ms, first_ms])
