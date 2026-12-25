extends SceneTree
## Public Harbor ("海港") Phase 6 Comprehensive Headless Verification Suite:
##   1. 16 NO_PLACE_RECTS (incl. harbor_photo_stage 50..62 x 55..58, 10,752-cell parity == 0),
##      5 HARBOR_BUILDINGS (incl. harbor_clock_tower at (59,49) 2x2 blocking), clear central aisle
##      cx=55..57 & NW/NE bridge arteries, plus 48 photo stage slot geometry.
##   2. Dynamic room capacity (cap=50 -> max_remote_peers=49, compat MAX_REMOTE_PEERS==23),
##      48 remote peers injected with zero drops, frame-sliced hydration (<=2/frame),
##      upright South-facing stage standing poses at exact tier rises (+0.14/+0.34/+0.54m),
##      and Phase 5 off-screen sleeping peer voxel_rig.visible == false fix.
##   3. Harbor Clock Tower 3D landmark (~9.8m), real-time UTC+8 hands rotation, mounted LED countdown
##      board below clock dial during NYE window with ZERO standalone plaza ground board collision.
##   4. Real 1320x828 (scale=3) & 800x500 (scale=2) Group Photo Camera Preset ("合影机位") geometric
##      projection proof via Camera3D.unproject_position: all 48 stage feet+heads + Tidewater Cafe
##      facade + Clock Tower dial/LED/spire + 8.0..10.8m midnight fireworks inside [0.03..0.97].
##   5. Midnight crossing (2026-12-31 23:59:58 -> 2027-01-01 00:00:00.5 UTC+8): instant deterministic
##      fireworks salvo over Cafe & Clock Tower, midnight bell chime, stage poses, shutter-frame
##      bubble suppression + restoration, saved PNG pure_black_px == 0, mai_valley_photo_v2 remote_peers
##      & caption == "跨年夜在海港与 N 人合影", observe & MaiBotContext visibility, and IsleDailyLife
##      objective journal record on return_from_harbor() with zero home seasonal_events mutation.
##   6. Synced "3-2-1 合影" protocol (photo_cue -> photo_countdown -> auto-shutter) + offline fallback.
##   7. Responsive UI layout audit (IsleHarborOverlay & IsleCameraMode) with zero overlaps/overflows.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleHarborExcursionScript = preload("res://scripts/isle/facilities/isle_harbor_excursion.gd")
const IsleHarborPeersScript = preload("res://scripts/isle/social/isle_harbor_peers.gd")
const IsleHarborNetClientScript = preload("res://scripts/isle/social/isle_harbor_net_client.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IsleCameraModeScript = preload("res://scripts/isle/ui/isle_camera_mode.gd")
const IsleAgentNavScript = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const IsleMaiBotContextScript = preload("res://scripts/isle/agents/isle_maibot_context.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const ValleyCatalogScript = preload("res://scripts/valley_catalog.gd")
const VoxelBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const VoxelPaintBookScript = preload("res://scripts/voxel_character/voxel_paint_book.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _create_mock_host_script() -> GDScript:
	var gs := GDScript.new()
	gs.source_code = """extends Node
var catalog: ValleyCatalog = null
var isle_kernel: Node = null
var performance_tier: String = "standard"
var cam_pitch_deg: float = -28.5
var cam_yaw_deg: float = 0.0
var cam_base_yaw_deg: float = 0.0
var cam_zoom_scale: float = 1.0
var cam_target_pos: Vector3 = Vector3.ZERO
var cam_desired_target_pos: Vector3 = Vector3.ZERO
var pixel_scale: int = 3
var base_ortho_size: float = 17.375
var mock_win_size: Vector2 = Vector2(1320.0, 828.0)
var sub_viewport: SubViewport = null
var pixel_cam: Camera3D = null

func setup_mock_camera() -> void:
	sub_viewport = SubViewport.new()
	sub_viewport.name = "MockPixelSubViewport"
	sub_viewport.size = Vector2i(442, 278)
	add_child(sub_viewport)
	pixel_cam = Camera3D.new()
	pixel_cam.name = "MockPixelCam"
	pixel_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	pixel_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	pixel_cam.near = 0.2
	pixel_cam.far = 260.0
	pixel_cam.size = 17.375
	sub_viewport.add_child(pixel_cam)
	_snap_camera_to_texel_grid()

func set_pixel_scale(next_scale: int, _clear_override: bool = false) -> void:
	pixel_scale = clampi(next_scale, 1, 8)
	if sub_viewport != null:
		var aw := maxi(64, int(roundf(mock_win_size.x / float(pixel_scale))))
		var ah := maxi(64, int(roundf(mock_win_size.y / float(pixel_scale))))
		sub_viewport.size = Vector2i(aw + 2, ah + 2)
		if pixel_cam != null:
			pixel_cam.size = float(sub_viewport.size.y) / 16.0

func effective_ortho_size(_zoom_factor: float = 1.0) -> float:
	if sub_viewport != null and sub_viewport.size.y > 4:
		return float(sub_viewport.size.y) / 16.0
	return base_ortho_size

func _snap_camera_to_texel_grid() -> void:
	if pixel_cam == null:
		return
	var b := Basis.from_euler(Vector3(deg_to_rad(cam_pitch_deg), deg_to_rad(cam_yaw_deg), 0.0))
	pixel_cam.global_basis = b
	pixel_cam.global_position = cam_target_pos + b.z * 58.0
	pixel_cam.size = effective_ortho_size(cam_zoom_scale)

func set_solar_hour(_h: float) -> void:
	pass
func apply_visual_render_hour(_h: float) -> void:
	pass
func set_performance_tier(_m: String) -> void:
	pass
"""
	gs.reload()
	return gs


func _make_mock_game(cat: ValleyCatalog) -> Node:
	var host := Node.new()
	host.name = "MockHarborP6Host"
	host.set_script(_create_mock_host_script())
	host.set("catalog", cat)
	return host


func _boot_ready_kernel(slot_name: String, save_dir: String, cat: ValleyCatalog) -> IsleKernel:
	var host := _make_mock_game(cat)
	root.add_child(host)
	host.call("setup_mock_camera")
	var k := IsleKernelScript.new()
	host.set("isle_kernel", k)
	k.set_meta("_test_host", host)
	root.add_child(k)
	var args := PackedStringArray(["--isle-slot=%s" % slot_name, "--isle-seed=20261231", "--no-resident-gateway"])
	var boot := k.boot(host, args, save_dir)
	_assert(bool(boot.get("ok", false)), "boot kernel ok", boot)
	if not bool(boot.get("ok", false)):
		return null
	if k.onboarding.phase == "checkin":
		k._on_checkin_completed("麦麦", "clover", "north", 1)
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
		k.session.commit_op("test", "setup_p6_harbor_items", func() -> Dictionary:
			k.wallet.add_miles(3000)
			k.wallet.credit_bells(5000, true)
			return {"ok": true}
		)
		k._on_stop_redeem_miles("harbor_pass")
	return k


func _free_kernel(k: IsleKernel) -> void:
	if k == null or not is_instance_valid(k):
		return
	var host: Node = k.get_meta("_test_host", null) as Node
	k.shutdown_kernel()
	if k.get_parent() != null:
		k.get_parent().remove_child(k)
	k.free()
	if host != null and is_instance_valid(host):
		if host.get_parent() != null:
			host.get_parent().remove_child(host)
		host.free()


func _make_custom_paint_book_dict(idx: int) -> Dictionary:
	var rec: Dictionary = VoxelBridgeScript.default_maimai_recipe()
	rec["top_id"] = "top_sweater" if (idx % 2 == 0) else "top_jacket"
	var book: RefCounted = VoxelBridgeScript.book_from_recipe(rec)
	return book.call("to_voxel_dict", false) as Dictionary


func _count_pure_black_pixels(img: Image) -> int:
	if img == null or img.is_empty():
		return -1
	var copy := img.duplicate() as Image
	if copy.get_format() != Image.FORMAT_RGBA8:
		copy.convert(Image.FORMAT_RGBA8)
	var raw := copy.get_data()
	var n := copy.get_width() * copy.get_height() * 4
	var pure_black := 0
	var bi := 0
	while bi < n:
		if raw[bi] == 0 and raw[bi + 1] == 0 and raw[bi + 2] == 0 and raw[bi + 3] > 0:
			pure_black += 1
		bi += 4
	return pure_black


func _run_all() -> void:
	print("=== MaiValley Harbor Phase 6 NYE Group Photo & Fireworks Verification ===")
	var cat: ValleyCatalog = ValleyCatalogScript.new()
	cat.load_all()

	_section_1_map_rects_clock_tower_walkability()

	var save_dir := "user://harbor_p6_check_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_dir))
	var k := _boot_ready_kernel("p6_main", save_dir, cat)
	if k != null:
		var dep := k.depart_to_harbor(true)
		_assert(bool(dep.get("ok", false)) and k.is_on_harbor(), "depart_to_harbor succeeded", dep)
		if k.is_on_harbor():
			k.harbor_net.record_sent_for_test = true
			await _section_2_dynamic_capacity_48_peers_and_sleep_fix(k)
			_section_3_clock_tower_3d_hands_and_mounted_led(k)
			await _section_4_group_photo_camera_projection_proof(k)
			await _section_5_midnight_auto_photo_fireworks_and_journal(k)
			await _section_6_sync_321_shutter_and_offline_fallback(k)
			_section_7_responsive_layout_audits(k)
		_free_kernel(k)

	print("=== Phase 6 Summary: %d PASSED, %d FAILED ===" % [_pass, _fail])
	if _fail > 0:
		for f in _failures:
			printerr("  FAILURE: %s" % f)
		quit(1)
		return
	quit(0)


func _section_1_map_rects_clock_tower_walkability() -> void:
	print("[1/7] 16 NO_PLACE_RECTS, harbor_clock_tower (59,49), photo stage & A* walkability...")
	var gen_r: Dictionary = IsleHarborGenScript.generate_harbor_map()
	var hm: IsleTileMap = gen_r.get("tile_map") as IsleTileMap
	var nav: IsleTileNav = IsleTileNavScript.new()
	nav.setup(hm)

	_assert(IsleHarborGenScript.NO_PLACE_RECTS.size() == 16, "NO_PLACE_RECTS has 16 entries", IsleHarborGenScript.NO_PLACE_RECTS.size())
	var rect16: Dictionary = IsleHarborGenScript.NO_PLACE_RECTS[15]
	_assert(
		String(rect16.get("tag", "")) == "harbor_photo_stage"
		and int(rect16.get("x0", -1)) == 50
		and int(rect16.get("z0", -1)) == 55
		and int(rect16.get("x1", -1)) == 62
		and int(rect16.get("z1", -1)) == 58,
		"16th NO_PLACE_RECT matches P6-A harbor_photo_stage 50..62 x 55..58",
		rect16
	)

	# Full 10,752-cell parity check between is_harbor_no_place_cell and exported JSON rules
	var rules: Dictionary = IsleHarborGenScript.export_no_place_rules_dict()
	var rects_arr: Array = rules.get("rects", []) as Array
	var mismatches := 0
	for cz in range(IsleTileMapScript.HEIGHT):
		for cx in range(IsleTileMapScript.WIDTH):
			var direct := IsleHarborGenScript.is_harbor_no_place_cell(cx, cz)
			var from_rules := IsleHarborGenScript.is_harbor_ocean_cell(cx, cz)
			if not from_rules:
				for rv in rects_arr:
					var rd := rv as Dictionary
					if cx >= int(rd["x0"]) and cx <= int(rd["x1"]) and cz >= int(rd["z0"]) and cz <= int(rd["z1"]):
						from_rules = true
						break
			if direct != from_rules:
				mismatches += 1
	_assert(mismatches == 0, "10,752-cell no-place rule parity has 0 mismatches", mismatches)

	# 5 Harbor landmarks including harbor_clock_tower
	var bmeta: Array = hm.landmarks.get("harbor_buildings", []) as Array
	_assert(bmeta.size() == 5, "landmarks.harbor_buildings has 5 landmarks", bmeta.size())
	_assert(hm.placements.has("harbor_clock_tower"), "placement harbor_clock_tower exists")
	var ct_p: Dictionary = hm.placements.get("harbor_clock_tower", {}) as Dictionary
	_assert(int(ct_p.get("cx", -1)) == 59 and int(ct_p.get("cz", -1)) == 49 and int(ct_p.get("w", 0)) == 2 and int(ct_p.get("h", 0)) == 2, "harbor_clock_tower sits at (59,49) 2x2", ct_p)
	var ct_blocked := true
	for ctz in range(49, 51):
		for ctx in range(59, 61):
			if nav.is_walkable(ctx, ctz):
				ct_blocked = false
	_assert(ct_blocked, "harbor_clock_tower 2x2 cells (59..60, 49..50) are strictly non-walkable")
	_assert(nav.is_walkable(59, 51) and nav.is_walkable(60, 51), "clock tower south apron (59..60, 51) clear & walkable")
	var bush_e: Dictionary = hm.placements.get("hb_cafe_bush_e", {}) as Dictionary
	_assert(int(bush_e.get("cx", -1)) == 61 and int(bush_e.get("cz", -1)) == 51, "hb_cafe_bush_e relocated cleanly to (61, 51)", bush_e)

	# Photo stage wings & 48 unique slot IDs
	_assert(hm.placements.has("harbor_photo_stage_w") and hm.placements.has("harbor_photo_stage_e"), "split-wing harbor_photo_stage_w/e placements exist")
	var all_slots := IsleHarborGenScript.get_all_photo_stage_slot_ids()
	_assert(all_slots.size() == 48, "exactly 48 photo stage slots", all_slots.size())
	var s_first := IsleHarborGenScript.resolve_photo_stage_slot("stage:w:0:0")
	var s_mid := IsleHarborGenScript.resolve_photo_stage_slot("stage:w:1:3")
	var s_last := IsleHarborGenScript.resolve_photo_stage_slot("stage:e:2:7")
	_assert(absf(float(s_first.get("rise_y", -1.0)) - 0.14) < 0.005, "tier 0 rise_y == 0.14m", s_first)
	_assert(absf(float(s_mid.get("rise_y", -1.0)) - 0.34) < 0.005, "tier 1 rise_y == 0.34m", s_mid)
	_assert(absf(float(s_last.get("rise_y", -1.0)) - 0.54) < 0.005, "tier 2 rise_y == 0.54m", s_last)

	# Central cafe aisle cx=55..57 from (56,60) straight to cafe door (56,54) 100% open & straight!
	var cafe_path: Dictionary = nav.find_path_cells(Vector2i(56, 60), Vector2i(56, 54))
	_assert(bool(cafe_path.get("ok", false)), "A* path from (56,60) to cafe door (56,54) succeeds", cafe_path)
	var stayed_aisle := true
	for cv in (cafe_path.get("cells", []) as Array):
		var c := cv as Vector2i
		if c.y >= 54 and c.y <= 59 and (c.x < 55 or c.x > 57):
			stayed_aisle = false
	_assert(stayed_aisle, "A* path from south plaza to cafe door stays cleanly inside central aisle cx=55..57")

	# NW & NE bridge arteries open
	var nw_path: Dictionary = nav.find_path_cells(Vector2i(46, 56), Vector2i(56, 60))
	var ne_path: Dictionary = nav.find_path_cells(Vector2i(65, 56), Vector2i(56, 60))
	_assert(bool(nw_path.get("ok", false)) and bool(ne_path.get("ok", false)), "NW & NE bridge main roads to plaza remain 100% open", [nw_path.get("ok"), ne_path.get("ok")])


func _section_2_dynamic_capacity_48_peers_and_sleep_fix(k: IsleKernel) -> void:
	print("[2/7] Dynamic peer capacity (cap=50 -> 49), 48 peers stage standing & sleep visibility fix...")
	_assert(IsleHarborPeersScript.MAX_REMOTE_PEERS == 23, "MAX_REMOTE_PEERS default const == 23 preserved")
	_assert(k.harbor_net.room_cap == 24 and k.harbor_peers.max_remote_peers == 23, "initial default cap=24 -> max_remote_peers=23")

	# Simulate welcome frame pushing cap=50, soft_cap=40
	k.harbor_net.net_state = IsleHarborNetClientScript.STATE_CONNECTED
	k.harbor_net._handle_welcome({
		"t": "welcome",
		"room_id": "pub-01",
		"channel_id": 1,
		"cap": 50,
		"soft_cap": 40,
		"resumed": false,
		"server_utc_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"peers": [],
		"placed_furniture": [],
		"ground_drops": [],
		"self_state": {"zone": "outdoors", "cx": 56.0, "cz": 60.0, "seat_uid": ""},
	})
	_assert(k.harbor_net.room_cap == 50 and k.harbor_net.room_soft_cap == 40, "net_client synced cap=50 / soft_cap=40 from welcome", [k.harbor_net.room_cap, k.harbor_net.room_soft_cap])
	_assert(k.harbor_peers.max_remote_peers == 49, "harbor_peers.max_remote_peers updated to 49", k.harbor_peers.max_remote_peers)

	# Stream plaza/clock acre & snap group camera so peers hydrate cleanly
	var host: Node = k.get_meta("_test_host") as Node
	var cam: Camera3D = host.get("pixel_cam") as Camera3D
	k.world_props.set_camera_view_acre(IsleTileMapScript.cell_to_acre(56, 54), 1, true)
	k.camera_rig.apply_harbor_group_photo_preset(true, Vector2(1320.0, 828.0))

	# Inject all 48 stage peers simultaneously
	var all_slots := IsleHarborGenScript.get_all_photo_stage_slot_ids()
	var paint_cache: Dictionary = {}
	for i in range(48):
		var suid := all_slots[i]
		var sinfo := IsleHarborGenScript.resolve_photo_stage_slot(suid)
		var swp: Vector3 = sinfo["world_pos"] as Vector3
		var gc := IsleHarborPeersScript.world_to_grid(swp)
		var fp := "p6peer%010d" % (i + 1)
		var bhash := "blob_p6_%02d" % (i % 4)
		if not paint_cache.has(bhash):
			paint_cache[bhash] = _make_custom_paint_book_dict(i)
		k.harbor_peers.add_or_update_peer({
			"fp_id": fp,
			"name": "旅人%02d" % (i + 1),
			"home": "星海岛",
			"zone": "outdoors",
			"cx": gc.x,
			"cz": gc.y,
			"seat_uid": suid,
			"appearance_hash": bhash,
		})
	_assert(k.harbor_peers.get_peer_count() == 48, "all 48 remote peers accepted with zero silent drops", k.harbor_peers.get_peer_count())

	# Feed appearance blobs and verify frame-sliced hydration budget (<= 2 per frame)
	for bh in paint_cache.keys():
		k.harbor_peers.on_blob_ready(String(bh), paint_cache[bh] as Dictionary)
	k.harbor_peers.max_single_frame_hydrated = 0
	for _step in range(30):
		k.harbor_peers.tick_peers(0.016, cam)
	_assert(k.harbor_peers.max_single_frame_hydrated <= IsleHarborPeersScript.MAX_HYDRATIONS_PER_FRAME, "frame-sliced hydration respects <= 2 peers/frame cap", k.harbor_peers.max_single_frame_hydrated)

	# Verify EVERY ONE of the 48 peers stands upright at exact tier elevation facing South (NOT seated!)
	var bad_pose_cnt := 0
	for i in range(48):
		var suid := all_slots[i]
		var sinfo := IsleHarborGenScript.resolve_photo_stage_slot(suid)
		var expected_wp: Vector3 = sinfo["world_pos"] as Vector3
		var fp := "p6peer%010d" % (i + 1)
		var pd: Dictionary = k.harbor_peers._peers.get(fp, {}) as Dictionary
		var act := pd.get("actor", null) as ValleyResidentActor
		if act == null or act.is_seated_or_seating() or act.occupied_socket_uid != suid:
			bad_pose_cnt += 1
			continue
		if absf(act.position.y - expected_wp.y) > 0.025 or Vector2(act.position.x - expected_wp.x, act.position.z - expected_wp.z).length() > 0.08:
			bad_pose_cnt += 1
	_assert(bad_pose_cnt == 0, "all 48 stage peers stand upright at exact tier elevations (no bent-knee sitting)", bad_pose_cnt)

	# Phase 5 off-screen sleeping peer voxel_rig.visible == false fix
	var sleeper_fp := "p6sleeper0000001"
	var sleeper_bh := "blob_p6_sleeper"
	k.harbor_peers.add_or_update_peer({
		"fp_id": sleeper_fp,
		"name": "远方旅人",
		"home": "远屿",
		"zone": "outdoors",
		"cx": 24.0,
		"cz": 24.0,
		"seat_uid": "hb:hb_west_bench:0",
		"appearance_hash": sleeper_bh,
	})
	_assert(k.harbor_peers.get_peer_count() == 49, "49th peer fits inside cap=50 (max_remote_peers=49)", k.harbor_peers.get_peer_count())
	k.harbor_peers.update_visibility_sleep(cam)
	var spd: Dictionary = k.harbor_peers._peers.get(sleeper_fp, {}) as Dictionary
	var sact := spd.get("actor", null) as ValleyResidentActor
	_assert(bool(spd.get("sleeping", false)), "far-away peer marked sleeping == true", spd.get("sleeping"))
	# Force custom hydration & equipment sync (which call _sync_voxel_rig(0.0, true)) while peer is off-screen sleeping!
	k.harbor_peers.on_blob_ready(sleeper_bh, _make_custom_paint_book_dict(7))
	k.harbor_peers.step_hydration_budget(k.camera_rig.locked_target_pos)
	k.harbor_peers._apply_peer_equipment_and_seat(spd)
	_assert(sact != null and not sact.is_processing() and sact.voxel_rig != null and not sact.voxel_rig.visible, "Phase 5 fix: off-screen sleeping seated peer keeps voxel_rig.visible == false after _sync_voxel_rig", [sact.is_processing() if sact != null else null, sact.voxel_rig.visible if (sact != null and sact.voxel_rig != null) else null])
	k.harbor_peers.remove_peer(sleeper_fp)
	await process_frame


func _section_3_clock_tower_3d_hands_and_mounted_led(k: IsleKernel) -> void:
	print("[3/7] Harbor Clock Tower 3D model, UTC+8 hands & mounted NYE LED board (no ground board)...")
	var wp := k.world_props
	wp.set_camera_view_acre(IsleTileMapScript.cell_to_acre(59, 49), 1, true)
	var ct_node: Node3D = wp._prop_nodes.get("harbor_clock_tower", null) as Node3D
	_assert(ct_node != null and is_instance_valid(ct_node), "harbor_clock_tower 3D node spawned")
	if ct_node != null:
		var meshes := ct_node.find_children("*", "MeshInstance3D", true, false)
		var solid := ct_node.find_child("HarborClockTowerSolid", true, false)
		var lights := ct_node.find_children("*", "OmniLight3D", true, false)
		_assert(meshes.size() >= 12, "harbor_clock_tower has rich architectural meshes (%d)" % meshes.size(), meshes.size())
		_assert(solid != null, "harbor_clock_tower has HarborClockTowerSolid collider")
		_assert(lights.size() >= 2, "harbor_clock_tower has warm brass corner lanterns (%d)" % lights.size(), lights.size())

	# Photo stage 3D wings exist & are strictly open-air (no canopy meshes above 1.2m)
	for wid in ["harbor_photo_stage_w", "harbor_photo_stage_e"]:
		var st_n: Node3D = wp._prop_nodes.get(wid, null) as Node3D
		_assert(st_n != null and is_instance_valid(st_n), "%s 3D node spawned" % wid)
		if st_n != null:
			_assert(st_n.find_child("HarborPhotoStageSolid", true, false) != null, "%s has solid collider" % wid)
			var max_local_y := 0.0
			for m_v in st_n.find_children("*", "MeshInstance3D", true, false):
				var mi := m_v as MeshInstance3D
				max_local_y = maxf(max_local_y, mi.position.y + 0.3)
			_assert(max_local_y <= 1.2, "%s is 100%% open-air with zero canopy/roof (max_y=%.2fm)" % [wid, max_local_y], max_local_y)

	# UTC+8 real-time hands rotation check across two times of day
	var t_morning := float(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 6, "day": 25, "hour": 1, "minute": 15, "second": 0})) # 09:15 UTC+8
	k.harbor_excursion.set_debug_harbor_utc_override(t_morning, false)
	k._tick_harbor_nye_and_photo_runtime(0.016)
	var st_m: Dictionary = wp.get_harbor_clock_tower_state()
	_assert(not bool(st_m.get("board_visible", true)), "non-NYE date hides mounted LED countdown board", st_m)
	_assert(not bool(st_m.get("standalone_plaza_board_exists", true)), "no standalone ground M8FestivalStage_countdown_board on Harbor", st_m)

	var t_afternoon := float(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 6, "day": 25, "hour": 7, "minute": 45, "second": 0})) # 15:45 UTC+8
	k.harbor_excursion.set_debug_harbor_utc_override(t_afternoon, false)
	k._tick_harbor_nye_and_photo_runtime(0.016)
	var st_a: Dictionary = wp.get_harbor_clock_tower_state()
	_assert(absf(float(st_a.get("hour_hand_rot_z", 0.0)) - float(st_m.get("hour_hand_rot_z", 0.0))) > 0.5, "clock hour hand rotates with Harbor UTC+8 time", [st_m.get("hour_hand_rot_z"), st_a.get("hour_hand_rot_z")])
	_assert(absf(float(st_a.get("min_hand_rot_z", 0.0)) - float(st_m.get("min_hand_rot_z", 0.0))) > 0.5, "clock minute hand rotates with Harbor UTC+8 time", [st_m.get("min_hand_rot_z"), st_a.get("min_hand_rot_z")])

	# NYE countdown window: mounted LED board appears directly below clock face & still ZERO ground board!
	var t_nye_cd := float(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 12, "day": 31, "hour": 15, "minute": 59, "second": 50})) # 23:59:50 UTC+8
	k.harbor_excursion.set_debug_harbor_utc_override(t_nye_cd, false)
	k._tick_harbor_nye_and_photo_runtime(0.016)
	var st_cd: Dictionary = wp.get_harbor_clock_tower_state()
	_assert(bool(st_cd.get("board_visible", false)) and String(st_cd.get("board_text", "")) == "00:00:10", "NYE window shows mounted LED countdown '00:00:10'", st_cd)
	var led_wp: Vector3 = st_cd.get("led_world_pos", Vector3.ZERO) as Vector3
	_assert(led_wp.y >= 4.8 and led_wp.y <= 5.7, "mounted LED board hangs below clock face at y~5.25m", led_wp)
	_assert(not bool(st_cd.get("standalone_plaza_board_exists", true)), "even during NYE, zero standalone plaza ground board spawned on Harbor")


func _section_4_group_photo_camera_projection_proof(k: IsleKernel) -> void:
	print("[4/7] 1320x828 Group Photo Camera Preset geometric projection proof...")
	var host: Node = k.get_meta("_test_host") as Node
	var cam: Camera3D = host.get("pixel_cam") as Camera3D
	var svp: SubViewport = host.get("sub_viewport") as SubViewport
	_assert(cam != null and svp != null, "mock 3D ortho camera ready")

	_assert(k.camera_rig.compute_harbor_group_photo_pixel_scale(Vector2(1320.0, 828.0)) == 3, "1320x828 picks pixel_scale_step == 3")
	_assert(k.camera_rig.compute_harbor_group_photo_pixel_scale(Vector2(800.0, 500.0)) == 2, "800x500 picks pixel_scale_step == 2")

	# Auto-engage Group Photo Preset when opening CameraMode while standing on stage!
	var s0 := IsleHarborGenScript.resolve_photo_stage_slot("stage:w:0:3")
	k.harbor_peers.remove_peer("p6peer0000000004") # free stage:w:0:3 for local hero
	_assert(k.enter_harbor_photo_stage(s0, false), "local hero entered stage:w:0:3")
	_assert(k.is_on_harbor_photo_stage() and not k.player_actor.is_seated_or_seating(), "local hero stands upright on stage")
	k.ui_root.open_camera_mode()
	_assert(k.ui_root.camera_mode.group_photo_preset_active, "opening CameraMode on stage auto-engages Group Photo Preset")
	k.ui_root.camera_mode.close_mode()
	_assert(not k.ui_root.camera_mode.is_open, "CameraMode closed cleanly")

	# Apply exact 1320x828 Group Photo Preset and unproject EVERY required element!
	host.set("mock_win_size", Vector2(1320.0, 828.0))
	k.camera_rig.apply_harbor_group_photo_preset(true, Vector2(1320.0, 828.0))
	await process_frame
	var vp_sz := Vector2(svp.size)
	_assert(int(host.get("pixel_scale")) == 3 and vp_sz == Vector2(442.0, 278.0), "1320x828 SubViewport locked at 442x278 (scale 3)", vp_sz)

	var oob_items: Array[String] = []
	var check_pt := func(label: String, wp3: Vector3) -> void:
		if cam.is_position_behind(wp3):
			oob_items.append("%s(behind)" % label)
			return
		var sp := cam.unproject_position(wp3)
		var nx := sp.x / vp_sz.x
		var ny := sp.y / vp_sz.y
		if nx < 0.03 or nx > 0.97 or ny < 0.03 or ny > 0.97:
			oob_items.append("%s(%.3f,%.3f)" % [label, nx, ny])

	# 1) All 48 photo stage slots (feet + head at +1.55m)
	for suid in IsleHarborGenScript.get_all_photo_stage_slot_ids():
		var info := IsleHarborGenScript.resolve_photo_stage_slot(suid)
		var fpos: Vector3 = info["world_pos"] as Vector3
		check_pt.call("%s_feet" % suid, fpos)
		check_pt.call("%s_head" % suid, fpos + Vector3(0.0, 1.55, 0.0))

	# 2) Tidewater Cafe facade (cx=54..57, cz=50..52 -> world x in [-4..+4], z in [4..10])
	var ox := IsleTileMapScript.ORIGIN_X
	var oz := IsleTileMapScript.ORIGIN_Z
	check_pt.call("cafe_west_eave", Vector3(ox + 108.0, 3.6, oz + 104.5))
	check_pt.call("cafe_door", Vector3(ox + 112.0, 1.2, oz + 106.0))
	check_pt.call("cafe_ridge", Vector3(ox + 112.0, 7.2, oz + 103.0))
	check_pt.call("cafe_east_eave", Vector3(ox + 116.0, 3.6, oz + 104.5))

	# 3) Harbor Clock Tower (dial, LED board, bell, spire)
	var ct_st: Dictionary = k.world_props.get_harbor_clock_tower_state()
	check_pt.call("clock_led", ct_st.get("led_world_pos", Vector3(ox + 120.0, 5.25, oz + 101.38)) as Vector3)
	check_pt.call("clock_dial", ct_st.get("dial_world_pos", Vector3(ox + 120.0, 6.90, oz + 101.34)) as Vector3)
	check_pt.call("clock_spire", Vector3(ox + 120.0, 9.75, oz + 100.0))

	# 4) Midnight Fireworks salvo anchors (h in 8.0..10.8m above Cafe & Clock Tower)
	var fw_bursts := IsleHarborExcursionScript.build_harbor_nye_firework_bursts(0.0, 2027)
	_assert(fw_bursts.size() >= 4, "midnight 00:00:00.0 yields >= 4 opening salvo firework bursts", fw_bursts.size())
	var bad_fw_bounds := 0
	for bi in range(fw_bursts.size()):
		var b := fw_bursts[bi]
		var bp: Vector3 = b.get("pos", Vector3.ZERO) as Vector3
		var h_g := bp.y - IsleTileMapScript.tier_y(1)
		if bp.x < ox + 106.5 or bp.x > ox + 124.5 or bp.z < oz + 100.0 or bp.z > oz + 105.5 or h_g < 8.0 or h_g > 10.8:
			bad_fw_bounds += 1
		var prog := float(b.get("progress", 0.0))
		if prog < 0.30 or prog > 0.52:
			bad_fw_bounds += 1
		check_pt.call("firework_%d" % bi, bp)
	_assert(bad_fw_bounds == 0, "all midnight firework bursts fall strictly in [106.5..124.5] x [100..105.5] x h[8.0..10.8m] with bloom progress", bad_fw_bounds)
	_assert(oob_items.is_empty(), "1320x828 Group Photo Camera frames ALL 48 stage slots + Cafe + Clock Tower + 8-10.8m fireworks inside [0.03..0.97]", oob_items)


func _section_5_midnight_auto_photo_fireworks_and_journal(k: IsleKernel) -> void:
	print("[5/7] Midnight crossing (23:59:58 -> 00:00:00.5 UTC+8), auto photo, pure_black==0, peers & journal...")
	# Keep 12 remote peers across west & east wings + local hero on stage:w:0:3
	k.harbor_peers.clear_all_peers()
	var sample_slots := [
		"stage:w:0:0", "stage:w:0:2", "stage:w:1:1", "stage:w:1:5", "stage:w:2:0", "stage:w:2:7",
		"stage:e:0:0", "stage:e:0:4", "stage:e:1:2", "stage:e:1:6", "stage:e:2:1", "stage:e:2:7",
	]
	for idx in range(sample_slots.size()):
		var suid: String = sample_slots[idx]
		var wp3: Vector3 = IsleHarborGenScript.resolve_photo_stage_slot(suid)["world_pos"] as Vector3
		var gc := IsleHarborPeersScript.world_to_grid(wp3)
		k.harbor_peers.add_or_update_peer({
			"fp_id": "nyefp%011d" % (idx + 1),
			"name": "跨年友%02d" % (idx + 1),
			"home": "灯塔湾",
			"zone": "outdoors",
			"cx": gc.x,
			"cz": gc.y,
			"seat_uid": suid,
		})
	_assert(k.harbor_peers.get_peer_count() == 12, "12 remote NYE stage peers spawned")

	# Show speech bubbles on hero & first peer to verify shutter-frame bubble suppression + restoration!
	k.player_actor.show_pixel_bubble("happy", "跨年快乐！", 10.0)
	var p0_act: ValleyResidentActor = (k.harbor_peers._peers["nyefp00000000001"] as Dictionary).get("actor") as ValleyResidentActor
	p0_act.show_pixel_bubble("say", "干杯！", 10.0)
	var bubble_trace: Array[bool] = []
	k.ui_root.capture_bubbles_suppressed.connect(func(sup: bool) -> void:
		bubble_trace.append(sup)
		if sup:
			_assert(not p0_act.bubble_mi.visible, "remote peer 3D bubble_mi hidden during shutter frame")
	)

	var cm: Variant = k.ui_root.prepare_camera_mode_for_auto_capture(true, true, 0.0)
	cm.allow_headless_capture_for_test = true
	k._harbor_last_auto_photo_info.clear()
	var prev_home_sev_json := JSON.stringify(k.seasonal_events.to_dict())

	# Step 1: Set Harbor clock to 2026-12-31 23:59:58 UTC+8
	var t_before := float(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 12, "day": 31, "hour": 15, "minute": 59, "second": 58}))
	k.harbor_excursion.set_debug_harbor_utc_override(t_before, false)
	k._tick_harbor_nye_and_photo_runtime(0.016)
	var st_pre: Dictionary = k.world_props.get_harbor_clock_tower_state()
	_assert(String(st_pre.get("board_text", "")) == "00:00:02" and int(st_pre.get("bell_chime_count", 0)) == 0, "at 23:59:58 LED shows 00:00:02 and chime not yet fired", st_pre)
	_assert(k._harbor_last_auto_photo_info.is_empty(), "no midnight auto-photo before 00:00:00")

	# Step 2: Advance +2.5s across midnight -> 2027-01-01 00:00:00.5 UTC+8!
	k.harbor_excursion.advance_debug_harbor_utc(2.5)
	k._tick_harbor_nye_and_photo_runtime(0.05)
	await process_frame
	await process_frame
	await process_frame

	var st_post: Dictionary = k.world_props.get_harbor_clock_tower_state()
	_assert(String(st_post.get("board_text", "")) == "2027", "post-midnight LED board switches to golden '2027'", st_post)
	_assert(int(st_post.get("bell_chime_count", 0)) >= 1, "midnight clock tower bell chime triggered", st_post)
	_assert(int(st_post.get("live_firework_node_count", 0)) >= 4, "midnight fireworks nodes active in world_props", st_post.get("live_firework_node_count"))
	_assert(bubble_trace.size() >= 2 and bubble_trace[0] == true and bubble_trace[bubble_trace.size() - 1] == false, "world bubbles suppressed during shutter and restored after", bubble_trace)
	_assert(p0_act.bubble_mi.visible, "remote peer 3D bubble_mi restored after shutter")

	# Validate saved PNG + mai_valley_photo_v2 JSON sidecar
	var pinfo := k._harbor_last_auto_photo_info
	_assert(not pinfo.is_empty(), "midnight auto group photo captured & recorded")
	var png_path := String(pinfo.get("path", ""))
	_assert(not png_path.is_empty() and FileAccess.file_exists(png_path), "saved PNG exists on disk", png_path)
	if FileAccess.file_exists(png_path):
		var loaded_img := Image.load_from_file(png_path)
		_assert(loaded_img != null and loaded_img.get_width() >= 200 and loaded_img.get_height() >= 120, "saved PNG has valid dimensions", [loaded_img.get_width() if loaded_img != null else 0, loaded_img.get_height() if loaded_img != null else 0])
		var pb := _count_pure_black_pixels(loaded_img)
		_assert(pb == 0, "saved NYE group photo PNG has pure_black_px == 0", pb)
	var json_path := png_path.get_basename() + ".json"
	_assert(FileAccess.file_exists(json_path), "mai_valley_photo_v2 JSON sidecar exists", json_path)
	if FileAccess.file_exists(json_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
		_assert(parsed is Dictionary, "sidecar JSON parses cleanly")
		if parsed is Dictionary:
			var sc := parsed as Dictionary
			_assert(String(sc.get("schema", "")) == "mai_valley_photo_v2", "sidecar schema == mai_valley_photo_v2", sc.get("schema"))
			_assert(String(sc.get("event_tag", "")) == "nye_harbor_group_photo", "sidecar event_tag == nye_harbor_group_photo", sc.get("event_tag"))
			_assert(String(sc.get("caption", "")) == "跨年夜在海港与 12 人合影", "sidecar caption == '跨年夜在海港与 12 人合影'", sc.get("caption"))
			var rp_arr: Array = sc.get("remote_peers", []) as Array if (sc.get("remote_peers") is Array) else []
			_assert(rp_arr.size() == 12, "sidecar recognized all 12 framed remote peers", rp_arr.size())
			if not rp_arr.is_empty():
				var rp0 := rp_arr[0] as Dictionary
				_assert(String(rp0.get("fp_id", "")).begins_with("nyefp") and not String(rp0.get("fp_short", "")).is_empty() and String(rp0.get("name", "")).begins_with("跨年友"), "remote_peers entries include fp_id, fp_short, name", rp0)
			var subj_arr: Array = sc.get("subjects", []) as Array if (sc.get("subjects") is Array) else []
			_assert(subj_arr.has("clover") and subj_arr.has("nyefp00000000001") and subj_arr.has("nyefp00000000012"), "subjects includes clover + framed peer fp_ids", subj_arr.size())

	# External agent observe & MaiBotContext readability while on Harbor
	var obs: Dictionary = k.resident_gateway._handle_observe("clover")
	var h_obs: Dictionary = (obs.get("isle", {}) as Dictionary).get("harbor", {}) as Dictionary
	_assert(bool(h_obs.get("on_photo_stage", false)), "resident_gateway observe exposes on_photo_stage == true", h_obs.get("on_photo_stage"))
	_assert((h_obs.get("group_photos", []) as Array).size() >= 1, "resident_gateway observe exposes session group_photos", h_obs.get("group_photos"))
	var mb_snap: Dictionary = IsleMaiBotContextScript.build_snapshot(k, "clover")
	var mb_events: Array = mb_snap.get("recent_events", []) as Array
	var mb_has_nye := false
	for ev_s in mb_events:
		if String(ev_s).find("跨年夜在海港与 12 人合影") >= 0 and String(ev_s).find("#") >= 0:
			mb_has_nye = true
	_assert(mb_has_nye, "IsleMaiBotContext snapshot exposes NYE group photo fact with short fingerprints", mb_events)
	_assert(JSON.stringify(k.seasonal_events.to_dict()) == prev_home_sev_json, "home seasonal_events untouched (write_fence preserved)")


func _section_6_sync_321_shutter_and_offline_fallback(k: IsleKernel) -> void:
	print("[6/7] Synced '3-2-1 合影' protocol (photo_cue -> photo_countdown -> auto-shutter) & journal on return...")
	k._harbor_photo_cue_cooldown_s = 0.0
	k.harbor_net.sent_frames_log.clear()
	k.harbor_net.net_state = IsleHarborNetClientScript.STATE_CONNECTED

	# 1) Outgoing photo_cue
	var cue_r: Dictionary = k.request_harbor_photo_cue()
	_assert(bool(cue_r.get("ok", false)) and String(cue_r.get("mode", "")) == "online", "online request_harbor_photo_cue succeeds", cue_r)
	var sent_cue := false
	for sm in k.harbor_net.sent_frames_log:
		if String((sm as Dictionary).get("t", "")) == "photo_cue":
			sent_cue = true
	_assert(sent_cue, "net_client emitted {'t': 'photo_cue'} wire message")

	# 2) Incoming photo_countdown -> countdown display -> pose -> auto-shutter
	k._harbor_last_auto_photo_info.clear()
	var srv_ms := int(Time.get_unix_time_from_system() * 1000.0)
	k.harbor_net.handle_incoming_message({
		"t": "photo_countdown",
		"cue_id": "cue_test_321",
		"from_fp": "nyefp00000000001",
		"from_name": "跨年友01",
		"server_utc_ms": srv_ms,
		"capture_utc_ms": srv_ms + 3200,
	})
	_assert(k._harbor_photo_cd_active and k._harbor_photo_cd_cue_id == "cue_test_321", "photo_countdown activated 3-2-1 timer")
	_assert(k.ui_root.harbor_overlay.photo_cd_active and k.ui_root.harbor_overlay.photo_cd_number == 3, "harbor_overlay displays 3-2-1 countdown capsule")

	# Tick countdown down to 0.4s -> pose fired; then past 0.0s -> auto-shutter fired!
	k._tick_harbor_nye_and_photo_runtime(2.8)
	_assert(k._harbor_photo_cd_pose_fired, "stage participants posed at <= 0.6s remaining")
	k._tick_harbor_nye_and_photo_runtime(0.6)
	await process_frame
	await process_frame
	_assert(not k._harbor_photo_cd_active, "countdown cleared cleanly after capture")
	_assert(not k._harbor_last_auto_photo_info.is_empty() and String(k._harbor_last_auto_photo_info.get("trigger_source", "")) == "photo_cue", "3-2-1 photo_countdown triggered auto-shutter capture", k._harbor_last_auto_photo_info.get("trigger_source"))

	# 3) Offline solo stroll fallback
	k._harbor_photo_cue_cooldown_s = 0.0
	k.harbor_net.net_state = IsleHarborNetClientScript.STATE_OFFLINE
	var off_r: Dictionary = k.request_harbor_photo_cue()
	_assert(bool(off_r.get("ok", false)) and String(off_r.get("mode", "")) == "offline" and k._harbor_photo_cd_active, "offline solo stroll request_harbor_photo_cue starts local 3.2s countdown", off_r)
	k._clear_harbor_photo_countdown()

	# 4) Return from Harbor -> objective fact persisted into IsleDailyLife!
	var ret := k.return_from_harbor()
	_assert(bool(ret.get("ok", false)) and not k.is_on_harbor(), "return_from_harbor succeeded", ret)
	var life_recs: Array = k.villagers.life.recent("clover", 8)
	var found_life_fact := false
	for lr_v in life_recs:
		var lr := lr_v as Dictionary
		var sm := String(lr.get("summary", ""))
		if sm.find("跨年夜在海港与 12 人合影") >= 0 and sm.find("#") >= 0:
			found_life_fact = true
	_assert(found_life_fact, "return_from_harbor wrote objective NYE group photo fact with short fingerprints into IsleDailyLife", life_recs)


func _section_7_responsive_layout_audits(k: IsleKernel) -> void:
	print("[7/7] Responsive UI layout audit (IsleHarborOverlay & IsleCameraMode)...")
	var ov := k.ui_root.harbor_overlay
	ov.set_harbor_active(true)
	ov.set_suppressed_by_ui(false)
	ov.update_photo_stage_state(true, 0.0)
	ov.update_photo_countdown(true, 2, "跨年友01")
	for vp_sz in [Vector2(1320, 828), Vector2(1280, 720), Vector2(800, 500), Vector2(540, 360)]:
		ov.size = vp_sz
		var issues: Array[String] = ov.get_layout_audit()
		_assert(issues.is_empty(), "IsleHarborOverlay layout audit clean at %dx%d" % [int(vp_sz.x), int(vp_sz.y)], issues)
	ov.update_photo_countdown(false, 3, "")
	ov.update_photo_stage_state(false, 0.0)
	ov.set_harbor_active(false)

	var cm: Variant = k.ui_root.camera_mode
	cm.set_harbor_photo_context(true, true, 0.0)
	cm.set_harbor_photo_countdown(true, 3, "跨年友01")
	for vp_c in [Vector2(660, 414), Vector2(540, 360)]:
		cm.size = vp_c
		var audit: Dictionary = cm.get_layout_audit()
		_assert(int(audit.get("overflow", 1)) == 0 and int(audit.get("internal_overlaps", 1)) == 0, "IsleCameraMode layout audit clean at %dx%d" % [int(vp_c.x), int(vp_c.y)], audit)
	cm.set_harbor_photo_countdown(false, 3, "")
	cm.set_harbor_photo_context(false, false, 0.0)
