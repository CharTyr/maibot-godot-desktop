extends SceneTree
## MaiValley Map Boundary Presentation & Camera-Anchored Streaming Verification Suite.
## Covers:
##   1. Seamless horizon water/alpine/forest skirts on Lake District, Ocean Island, and Mystery Tour islets
##      without mutating tile_map.placements or blocking any walkable tiles.
##   2. Zero dry-mountain waterside reeds on Lake District L3 outer ridges.
##   3. Camera-anchored world streaming: walking the character far away (and triggering far-acre
##      sync_active_props / _on_player_moved_acre) NEVER evicts props, flora, chunks, or critters
##      in front of the stationary camera.
##   4. Zoom-out auto-widening stream radius (1 -> 2) & viewport-aware outdoor/tour camera bounds.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleBugsScript = preload("res://scripts/isle/activities/isle_bugs.gd")

var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		printerr("  [FAIL] %s" % msg)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== MaiValley Map Boundary & Camera-Anchored Streaming Verification ===")
	var tmp_root := "user://isle_boundary_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-slot=bnd_main", "--isle-skip-onboarding", "--no-resident-gateway"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "Boundary test kernel boot succeeds")

	var cat := ValleyCatalog.new()
	cat.load_all()
	var mat_g := ShaderMaterial.new()
	mat_g.shader = load("res://shaders/meadow_grass.gdshader")

	var tm := kernel.tile_map
	var chunks := IsleTerrainChunksScript.new()
	root.add_child(chunks)
	chunks.setup(tm, cat, mat_g)

	var props := IsleWorldPropsScript.new()
	root.add_child(props)
	props.setup(tm, cat, kernel.db)

	# 1. Ocean Island horizon skirt + buoy framing (zero tile_map mutation!)
	var p_cnt_before := tm.placements.size()
	chunks.sync_grid_data_texture()
	var skirt_isl: Node3D = chunks.get_node_or_null("HorizonSkirt") as Node3D
	_assert(skirt_isl != null and skirt_isl.get_node_or_null("HorizonWater") != null and skirt_isl.get_node_or_null("HorizonGround") != null, "Ocean Island builds seamless HorizonSkirt water & sea-stack meshes")
	props.rebuild_landmarks(kernel.onboarding, kernel.town_hall, kernel.villagers, false)
	var frm_isl: Node3D = props._landmarks_root.get_node_or_null("BoundaryHorizonFraming") as Node3D
	var isl_frame_cnt := 0
	if frm_isl != null:
		for ch_isl in frm_isl.get_children():
			if ch_isl is MultiMeshInstance3D and (ch_isl as MultiMeshInstance3D).multimesh != null:
				isl_frame_cnt += (ch_isl as MultiMeshInstance3D).multimesh.instance_count
			else:
				isl_frame_cnt += 1
	_assert(frm_isl != null and isl_frame_cnt >= 40, "Ocean Island spawns perimeter swim buoys & distant sea-stack framing (%d)" % isl_frame_cnt)
	_assert(tm.placements.size() == p_cnt_before, "Boundary framing never mutates tile_map.placements")

	# 2. Lake District horizon skirt + conifer forest curtain + zero dry L3 ridge reeds
	var lake_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(lake_tm, 202607, 0, "north", "松岚湖", true)
	chunks.tile_map = lake_tm
	chunks.clear_all_chunks()
	chunks.sync_grid_data_texture()
	chunks.set_active_window(Vector2i(0, 0), 1, true)
	var skirt_lk: Node3D = chunks.get_node_or_null("HorizonSkirt") as Node3D
	_assert(skirt_lk != null and skirt_lk.get_node_or_null("HorizonWater") != null and skirt_lk.get_node_or_null("HorizonGround") != null, "Lake District builds seamless alpine mountain & deep-lake HorizonSkirt")
	props.tile_map = lake_tm
	props.clear_dynamic_props()
	props.rebuild_landmarks(kernel.onboarding, kernel.town_hall, kernel.villagers, false)
	var frm_lk: Node3D = props._landmarks_root.get_node_or_null("BoundaryHorizonFraming") as Node3D
	var lk_frame_cnt := 0
	if frm_lk != null:
		for ch_lk in frm_lk.get_children():
			if ch_lk is MultiMeshInstance3D and (ch_lk as MultiMeshInstance3D).multimesh != null:
				lk_frame_cnt += (ch_lk as MultiMeshInstance3D).multimesh.instance_count
			else:
				lk_frame_cnt += 1
	_assert(frm_lk != null and lk_frame_cnt >= 120, "Lake District builds lush perimeter conifer forest curtain & far-shore silhouettes (%d)" % lk_frame_cnt)

	# Verify neighbor height helper prevents false vertical cliff drops on outer L3 ridge
	_assert(int(chunks.call("_neighbor_height_for_mesh", -1, 20, 3)) == 3, "Out-of-bounds west neighbor preserves L3 ridge height (no void cliff)")
	_assert(int(chunks.call("_neighbor_height_for_mesh", 55, -1, 3)) == 3, "Out-of-bounds north neighbor preserves L3 ridge height (no void cliff)")
	_assert(bool(chunks.call("_neighbor_is_water_for_mesh", 55, IsleTileMapScript.HEIGHT)), "Out-of-bounds south lake neighbor continues as open water")
	_assert(not bool(chunks.call("_neighbor_is_water_for_mesh", -1, 20)), "Out-of-bounds west mountain ridge neighbor is NOT treated as water")

	# Check ambient flora bank anchors on Lake north-west acre (0,0) contain ZERO dry L3 mountain cells!
	var anchors_nw: Dictionary = props.collect_fauna_and_water_anchors(Vector2i(0, 0), 0)
	var bank_pts: PackedVector3Array = anchors_nw.get("bank", PackedVector3Array()) as PackedVector3Array
	var bad_bank_pts := 0
	for bp: Vector3 in bank_pts:
		if bp.y >= 2.0:
			bad_bank_pts += 1
	_assert(bad_bank_pts == 0, "Zero false lakeside bank/reed anchors on dry L3 mountain ridges")

	# 3. Camera-Anchored World Streaming Invariant (walking far away NEVER evicts camera-side props!)
	props.tile_map = tm
	props.clear_dynamic_props()
	var cam_acre := Vector2i(1, 2)
	var far_acre := Vector2i(5, 4)
	props.set_camera_view_acre(cam_acre, 1, true)
	var cam_keys_before: Array = props._prop_nodes.keys().duplicate()
	var cam_flora_before := props._acre_flora_nodes.size()
	_assert(cam_keys_before.size() >= 6, "Camera acre (1,2) has populated props before remote walk (%d)" % cam_keys_before.size())

	# Simulate player walking to far acre (5,4) and peer/action calls to sync_active_props(far_acre, 1, true)
	props.sync_active_props(far_acre, 1, false)
	props.sync_active_props(far_acre, 1, true)
	var missing_after := 0
	for pk in cam_keys_before:
		if not props._prop_nodes.has(pk):
			missing_after += 1
	_assert(missing_after == 0 and props._prop_nodes.size() == cam_keys_before.size(), "Walking far away & far-acre sync_active_props NEVER evicts camera-side props (missing=%d)" % missing_after)
	_assert(props._acre_flora_nodes.size() == cam_flora_before, "Ambient flora acres around stationary camera stay 100% intact")

	# Moving camera itself DOES stream to the new camera acre cleanly
	props.set_camera_view_acre(far_acre, 1, false)
	_assert(props._last_center_acre == far_acre, "Moving camera updates active streaming center to new camera acre")

	# Widening stream radius (zoom-out 1 -> 2) expands active set even on same center acre
	var cnt_r1 := props._prop_nodes.size()
	props.set_camera_view_acre(far_acre, 2, false)
	_assert(props._last_center_radius == 2 and props._prop_nodes.size() >= cnt_r1, "Zoom-out radius 1->2 widens active props cleanly (%d -> %d)" % [cnt_r1, props._prop_nodes.size()])

	# Interrupt a cold pan, reverse and ensure overlapping nodes keep their identities.
	var mounted := props._prop_nodes.duplicate()
	props.request_camera_stream(cam_acre, 2)
	_assert(props.step_camera_stream(1) and props.get_camera_stream_stats().pending, "A one-microsecond slice leaves unfinished props queued")
	props.request_camera_stream(far_acre, 2)
	_drain_stream(props)
	_assert(mounted == props._prop_nodes and props.stream_retargets == 1, "Reverse cancels stale props and retains the previous window")
	props.set_camera_view_acre(cam_acre, 1, true)
	props.request_camera_stream(far_acre, 2)
	props.step_camera_stream(1)
	tm.set_path(85, 75, IsleTileMapScript.PathKind.SAND if tm.get_path(85, 75) == 0 else 0)
	_drain_stream(props)
	var streamed := props._prop_nodes.duplicate()
	var streamed_flora := props._acre_flora_nodes.duplicate()
	props.sync_active_props(far_acre, 2, true)
	_assert(props.stream_retargets == 2 and streamed == props._prop_nodes and streamed_flora == props._acre_flora_nodes, "A mid-stream edit restarts work and converges to the synchronous window")
	_assert(streamed.size() == mounted.size() and streamed_flora.size() == 16, "A cold teleport populates the full clipped window")
	props.request_camera_stream(cam_acre, 1)
	props.tile_map = lake_tm
	_assert(not props.step_camera_stream() and not props.get_camera_stream_stats().pending, "A map switch discards unfinished prop jobs")
	props.tile_map = tm
	props.set_camera_view_acre(far_acre, 2, true)

	var published: Array[Dictionary] = []
	props.camera_anchors_ready.connect(func(anchors: Dictionary): published.append(anchors))
	props.request_camera_anchors(far_acre)
	_assert(props.step_camera_stream(1) and published.is_empty(), "A partial scan never publishes mixed anchors")
	tm.set_path(86, 69, IsleTileMapScript.PathKind.BRICK if tm.get_path(86, 69) == 0 else 0)
	_drain_stream(props)
	_assert(published == [props.collect_fauna_and_water_anchors(far_acre, 1, false)], "Edited terrain restarts the scan and publishes exact live anchors once")
	props.request_camera_anchors(far_acre)
	props.step_camera_stream(1)
	props.request_camera_stream(cam_acre, 1)
	props.request_camera_anchors(cam_acre)
	_drain_stream(props)
	_assert(published.size() == 2 and published.back() == props.collect_fauna_and_water_anchors(cam_acre, 1, false), "A second pan discards stale anchors without decorative fish lanes")
	props.set_camera_view_acre(far_acre, 2, true)

	# Edits invalidate the affected acre and, at a border, the adjacent acre.
	var before_edit := props._acre_flora_nodes.duplicate()
	for cx in range(81, 89):
		tm.set_path(cx, 70, IsleTileMapScript.PathKind.STONE if tm.get_path(cx, 70) == 0 else 0)
	props.sync_active_props(far_acre, 2, true)
	_assert(_changed_flora_acres(before_edit, props) == [far_acre], "Eight path edits rebuild a single flora holder")
	before_edit = props._acre_flora_nodes.duplicate()
	tm.set_height(80, 71, (tm.get_height(80, 71) + 1) % 4)
	props.sync_active_props(far_acre, 2, true)
	var edges := _changed_flora_acres(before_edit, props)
	_assert(edges.size() == 2 and edges.has(far_acre) and edges.has(Vector2i(4, 4)), "Cliff edit refreshes both sides of the acre boundary")
	before_edit = props._acre_flora_nodes.duplicate()
	var cleared := {IsleTileMapScript.idx(84, 73): true}
	props.set_cleared_ambient_flora(cleared, 1)
	props.sync_active_props(far_acre, 2, true)
	_assert(_changed_flora_acres(before_edit, props) == [far_acre], "Harvest only invalidates its own acre")
	before_edit = props._acre_flora_nodes.duplicate()
	cleared.clear()
	props.set_cleared_ambient_flora(cleared, 0)
	props.sync_active_props(far_acre, 2, true)
	_assert(_changed_flora_acres(before_edit, props) == [far_acre], "Restoring cleared flora refreshes only that acre")

	var indexed := IsleTileMapScript.new()
	var host := {"id": "host", "kind": "furniture", "cx": 17, "cz": 34, "w": 1, "h": 1}
	var child := {"id": "child", "kind": "furniture", "cx": 17, "cz": 34, "blocking": false, "meta": {"host_pid": "host", "surface_slot": 0}}
	var tree := {"id": "tree", "kind": "tree", "cx": 35, "cz": 34}
	_assert(indexed.add_placement(host) and indexed.add_placement(tree) and indexed.add_placement(child), "Install cross-acre placement and tabletop fixtures")
	_assert(indexed.placement_ids_in_window(cam_acre, 1) == ["host", "tree", "child"], "Window preserves insertion order and tabletop children")
	tree.cx = 85
	_assert(indexed.update_placement("tree", tree) and indexed.placement_ids_in_window(cam_acre, 1) == ["host", "child"], "Moved placement leaves its original bucket")
	indexed.remove_placement("child")
	indexed.rebuild_placement_indices()
	_assert(indexed.placement_ids_in_acre(cam_acre) == ["host"] and indexed.placement_ids_in_acre(Vector2i(5, 2)) == ["tree"], "Rebuilt buckets match placement anchors")
	indexed.clear()
	_assert(indexed.placement_ids_in_window(cam_acre, 7).is_empty(), "Map reset clears all placement buckets")

	# 4. Critter Retention Near Stationary Camera While Player Is Far Away!
	var fish_eng := IsleFishingScript.new()
	var sea_cell := Vector2i(12, 90)
	var sh := fish_eng.spawn_shadow_at(sea_cell, tm, kernel.db, "north", 7, 12, false, 909)
	_assert(not sh.is_empty(), "Spawned test fish shadow near camera cell")
	var sh_uid := String(sh["uid"])
	# Player moves across island to (95, 25), camera stays at (14, 88)
	fish_eng.refresh_nearby_shadows(Vector2i(95, 25), tm, kernel.db, "north", 7, 12, false, 909, Vector2i(14, 88))
	_assert(fish_eng.active_shadows.has(sh_uid), "Fish shadow near stationary camera survives when player walks across island")

	var bug_eng := IsleBugsScript.new()
	var b_rec := bug_eng.spawn_bug_at("bug_common_butterfly", Vector2i(24, 30), tm, kernel.db, 0.0)
	var b_uid := String(b_rec["uid"])
	bug_eng.refresh_nearby_bugs(Vector2i(96, 75), tm, kernel.db, "north", 7, 12, false, 909, Vector2i(24, 30))
	_assert(bug_eng.active_bugs.has(b_uid), "Bug near stationary camera survives when player walks across island")

	# 5. Viewport-Aware Outdoor & Mystery Tour Camera Bounds!
	var rig := IsleCameraRigScript.new()
	root.add_child(rig)
	rig.zoom_scale = 1.0
	var cl_w := rig._clamp_camera_target(Vector3(-999.0, 0.0, 0.0))
	_assert(cl_w.x >= IsleTileMapScript.ORIGIN_X + 10.9, "Outdoor camera respects soft west margin (%.1f)" % cl_w.x)
	rig.zoom_scale = 2.0
	var cl_w_zoom := rig._clamp_camera_target(Vector3(-999.0, 0.0, 0.0))
	_assert(cl_w_zoom.x > cl_w.x + 3.0, "Zoomed-out camera widens soft border margin (%.1f > %.1f)" % [cl_w_zoom.x, cl_w.x])
	rig.set_outdoor_bounds(Rect2(-52.0, -44.0, 104.0, 92.0))
	var cl_tour := rig._clamp_camera_target(Vector3(100.0, 0.0, 100.0))
	_assert(absf(cl_tour.x - 52.0) < 0.05 and absf(cl_tour.z - 48.0) < 0.05, "Mystery Tour enforces snug compact islet camera bounds")
	rig.clear_outdoor_bounds()
	_assert(not rig.outdoor_bounds_rect.has_area(), "clear_outdoor_bounds restores main island bounds")

	print("ISLE_BOUNDARY_STREAMING_CHECK pass=%d fail=%d" % [_pass, _fail])
	rig.free()
	props.free()
	chunks.free()
	kernel.free()
	quit(0 if _fail == 0 else 1)


func _changed_flora_acres(before: Dictionary, props: IsleWorldPropsScript) -> Array:
	var changed := []
	for acre in before:
		if before[acre] != props._acre_flora_nodes[acre]:
			changed.append(acre)
	return changed


func _drain_stream(props: IsleWorldPropsScript) -> void:
	for step in 1024:
		if not props.step_camera_stream(50):
			return
	_assert(false, "Camera queue did not drain: %s" % props.get_camera_stream_stats())
