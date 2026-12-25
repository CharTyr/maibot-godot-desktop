extends SceneTree
## Live macOS Metal Forward+ (1320x828 @ 30fps) Harbor Phase 5 Multiplayer Showcase Recorder.
## Connects a real graphical MainValleyV3 + IsleKernel to a local Cloudflare `wrangler dev --local`
## Harbor room alongside 3 real background Godot peer processes, captures crisp 1320x828 PNG frames
## across ALL 4 Phase 5 architectural & multiplayer shots:
##   1. South Pier Walk-Through "港务拱门门楼" (`harbor_port_arch`): travelers arriving from the
##      twin-berth pier walking straight through the open stone archway (cantilevered eaves,
##      lanterns & weathervane clearly visible).
##   2. East Coastal Headland "海港大灯塔" (`harbor_grand_lighthouse`) overlooking the swash
##      shoreline + NE L2 "山坡木凉亭" (`harbor_hill_pavilion`) with 4 travelers co-sitting
##      under the open 4-pillar `hip_pavilion` timber roof in the terraced flower garden.
##   3. North Plaza "潮音咖啡馆" Exterior Presence: warm amber glowing windows, readable
##      entrance occupancy plaque "屋内 3 人", and Hero holding a 3D takeout coffee cup outdoors.
##   4. Spacious 26.0m x 20.0m (28-seat) "潮音咖啡馆" Multi-Group Interior: Barista "焙豆" behind the
##      walnut siphon bar, 3-wall curtains & afternoon window light shafts, and 4 hydrated 3D
##      voxel travelers co-sitting across barstools, west window bistro booths, and east hearth
##      sofa lounge with indoor chat bubbles & 4 distinct 3D coffee cups
##      (`cafe_takeout_oat`, `cafe_takeout_mocha`, `cafe_blend_tide`, `cafe_citrus_brew`).

const MainScript = preload("res://scripts/main_valley_v3.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHarborExcursionScript = preload("res://scripts/isle/facilities/isle_harbor_excursion.gd")

var _harbor_url: String = ""
var _frames_dir: String = ""
var _save_dir: String = ""
var _sync_dir: String = ""
var _peer1_fp: String = ""
var _peer2_fp: String = ""
var _peer3_fp: String = ""
var _frames_saved: int = 0
var _keyframes: Dictionary = {}


func _initialize() -> void:
	for raw_a in OS.get_cmdline_user_args():
		var a := String(raw_a).strip_edges()
		if a.begins_with("--harbor-url="):
			_harbor_url = a.substr("--harbor-url=".length())
		elif a.begins_with("--frames-dir="):
			_frames_dir = a.substr("--frames-dir=".length())
		elif a.begins_with("--save-dir="):
			_save_dir = a.substr("--save-dir=".length())
		elif a.begins_with("--sync-dir="):
			_sync_dir = a.substr("--sync-dir=".length())
		elif a.begins_with("--peer1-fp="):
			_peer1_fp = a.substr("--peer1-fp=".length()).strip_edges().to_lower()
		elif a.begins_with("--peer2-fp="):
			_peer2_fp = a.substr("--peer2-fp=".length()).strip_edges().to_lower()
		elif a.begins_with("--peer3-fp="):
			_peer3_fp = a.substr("--peer3-fp=".length()).strip_edges().to_lower()
	call_deferred("_run")


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _wait_until(pred: Callable, timeout_s: float = 12.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await process_frame
	return bool(pred.call())


func _write_json_atomic(path: String, payload: Dictionary) -> void:
	var tmp_p := "%s.tmp_%d" % [path, Time.get_ticks_usec()]
	var f := FileAccess.open(tmp_p, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(payload))
	f.close()
	DirAccess.rename_absolute(tmp_p, path)


func _sync_stage(stage_name: String, extra: Dictionary = {}) -> Dictionary:
	if _sync_dir.is_empty():
		return {}
	var payload := extra.duplicate(true)
	payload["stage"] = stage_name
	_write_json_atomic(_sync_dir.path_join("req_%s.json" % stage_name), payload)
	var ack_path := _sync_dir.path_join("ack_%s.json" % stage_name)
	await _wait_until(func() -> bool: return FileAccess.file_exists(ack_path), 20.0)
	if FileAccess.file_exists(ack_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ack_path))
		if parsed is Dictionary:
			return parsed as Dictionary
	return {}


func _capture_frame(idx: int) -> void:
	await process_frame
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		return
	if img.get_width() != 1320 or img.get_height() != 828:
		# Convex bilinear box downsample from Retina 2640x1656 -> 1320x828 (never undershoots to #000000!)
		img.resize(1320, 828, Image.INTERPOLATE_BILINEAR)
	img.save_png(_frames_dir.path_join("frame_%04d.png" % idx))
	_frames_saved += 1


func _unix_utc8(y: int, m: int, d: int, hh: int, mm: int = 0) -> int:
	return Time.get_unix_time_from_datetime_dict({
		"year": y,
		"month": m,
		"day": d,
		"hour": hh,
		"minute": mm,
		"second": 0,
	}) - IsleHarborExcursionScript.HARBOR_UTC_PLUS_8_SEC


func _find_clear_harbor_utc(hour_utc8: int = 15, minute_utc8: int = 15) -> int:
	for day_i in range(1, 29):
		var utc := _unix_utc8(2026, 6, day_i, hour_utc8, minute_utc8)
		var local_sec := utc + IsleHarborExcursionScript.HARBOR_UTC_PLUS_8_SEC
		var w := IsleWeatherScript.sample_at(IsleHarborExcursionScript.HARBOR_WEATHER_SEED, local_sec, "north", false)
		if not bool(w.get("is_raining", false)) and float(w.get("rain_intensity", 0.0)) <= 0.01:
			var cond := String(w.get("condition", ""))
			if cond in ["clear", "sunny", "partly_cloudy"]:
				return utc
	return _unix_utc8(2026, 6, 15, hour_utc8, minute_utc8)


func _apply_harbor_time(game: Control, k: Node, utc_sec: int) -> void:
	k.harbor_excursion.sim_utc_override = utc_sec
	k._apply_season_visuals()
	k._sync_isle_atmosphere(true)
	if game.has_method("set_solar_hour"):
		game.call("set_solar_hour", k.harbor_excursion.get_harbor_hour_float())
	if k.is_in_harbor_cafe() and k.interior_stage != null:
		k.interior_stage._apply_indoor_environment(true)
		k.interior_stage._rebuild_window_lighting_rig()
	else:
		k._sync_harbor_cafe_outdoor_presence()


func _clear_all_bubbles(k: Node) -> void:
	if k.player_actor != null and is_instance_valid(k.player_actor):
		k.player_actor.clear_pixel_bubble()
	if k.harbor_peers != null and k.harbor_peers.has_method("get_all_peer_actors"):
		for pact in k.harbor_peers.get_all_peer_actors():
			if pact != null and is_instance_valid(pact):
				pact.clear_pixel_bubble()
	if k.ui_root != null and k.ui_root.world_bubble_overlay != null:
		k.ui_root.world_bubble_overlay.queue_redraw()


func _clear_hud_noise(k: Node) -> void:
	k.ui_root.hud.clear_toast()
	if k.ui_root.hud.get("_autosave_badge_timer") != null:
		k.ui_root.hud.set("_autosave_badge_timer", 0.0)
		k.ui_root.hud.set("_last_autosave_rect", Rect2())
		k.ui_root.hud.queue_redraw()
	if k.ui_root.harbor_overlay != null:
		k.ui_root.harbor_overlay._layout_sig = ""
		k.ui_root.harbor_overlay._compute_layout()
		k.ui_root.harbor_overlay.queue_redraw()


func _stream_outdoor_area(k: Node, cx: int, cz: int) -> void:
	var acre := IsleTileMapScript.cell_to_acre(cx, cz)
	k.terrain_chunks.set_active_window(acre, 2, true)
	k.world_props.set_camera_view_acre(acre, 2, true)
	k._refresh_fauna_and_water_anchors(acre)


func _run() -> void:
	if _harbor_url.is_empty() or _frames_dir.is_empty() or _save_dir.is_empty():
		push_error("[HARBOR_QA] Missing required args")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_frames_dir)
	DirAccess.make_dir_recursive_absolute(_save_dir)

	var game: Control = MainScript.new()
	game.name = "MainValleyV3"
	root.add_child(game)
	await process_frame

	var boot_res: Dictionary = game.boot_isle_kernel(
		PackedStringArray([
			"--isle",
			"--isle-slot=slot_1",
			"--isle-seed=20261225",
			"--no-startup-save-select",
			"--no-resident-gateway",
			"--harbor-url=%s" % _harbor_url,
		]),
		_save_dir
	)
	if not bool(boot_res.get("ok", false)):
		push_error("[HARBOR_QA] Boot failed: %s" % str(boot_res))
		quit(3)
		return

	var k: Node = game.isle_kernel
	await process_frame

	# Lock desktop input & exact 1320x828 pixel-crisp viewport
	root.gui_disable_input = true
	k.set_process_input(false)
	k.set_process_unhandled_input(false)
	root.content_scale_size = Vector2i(1320, 828)
	root.size = Vector2i(1320, 828)
	await _wait_frames(3)

	# Setup Hero "麦麦" from "青草岛" with stylish outfit + harbor pass + Bells for Day-1 cafe takeout!
	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("麦麦", "clover", "north", 1)
	if k.ui_root != null and k.ui_root.dialogue != null:
		k.ui_root.dialogue.close_dialogue()
	k.onboarding.island_name = "青草岛"
	k.tile_map.island_name = "青草岛"
	if not k.nook_miles.unlocked_prefixes.has("迎风听浪的"):
		k.nook_miles.unlocked_prefixes.append("迎风听浪的")
	if not k.nook_miles.unlocked_suffixes.has("岛屿旅人"):
		k.nook_miles.unlocked_suffixes.append("岛屿旅人")
	k.nook_miles.equipped_prefix = "迎风听浪的"
	k.nook_miles.equipped_suffix = "岛屿旅人"
	if k.villagers.cabin_pending:
		var cab_r: Dictionary = k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		if not bool(cab_r.get("ok", false)):
			var placed_c := false
			for cz_c in range(16, 76):
				for cx_c in range(16, 94):
					var chk_c: Dictionary = k.villagers.can_place_partner_cabin_at(k.tile_map, cx_c, cz_c, "")
					if bool(chk_c.get("ok", false)):
						cab_r = k._do_place_partner_cabin(Vector2i(cx_c, cz_c), false)
						if bool(cab_r.get("ok", false)):
							placed_c = true
							break
				if placed_c:
					break
	if k.onboarding.tent_pending:
		var ok_t := false
		for tz in range(16, 76):
			for tx in range(16, 94):
				if IsleOnboardingScript.can_pitch_tent_at(k.tile_map, tx, tz):
					if k._do_pitch_tent(Vector2i(tx, tz)):
						ok_t = true
						break
			if ok_t:
				break
	if not k.closet.bootstrapped:
		k.closet.bootstrap_from_recipe(k._get_player_base_recipe())
	k.closet.grant_garment("dress_whale", 4)
	k.closet.grant_garment("beret_clover", 0)
	k.closet.equip_garment("outfit", "dress_whale", 4)
	k.closet.equip_garment("hat", "beret_clover", 0)
	k._refresh_player_closet_appearance()

	k.session.commit_op("qa", "seed_harbor_phase5_showcase", func() -> Dictionary:
		k.wallet.add_miles(3000)
		k.wallet.credit_bells(3000, true)
		k.pockets.add_item("tool_flimsy_rod", 1)
		return {"ok": true}
	)
	k._on_stop_redeem_miles("harbor_pass")

	var sunny_utc := _find_clear_harbor_utc(15, 15)
	var golden_dusk_utc := _find_clear_harbor_utc(17, 42)
	k.harbor_excursion.sim_utc_override = sunny_utc
	var dep: Dictionary = k.depart_to_harbor(true)
	if not bool(dep.get("ok", false)):
		push_error("[HARBOR_QA] depart_to_harbor failed: %s" % str(dep))
		k.shutdown_kernel()
		await _wait_frames(2)
		quit(4)
		return

	# Wait for online connection & all 3 real remote peers hydrated from /blob/:hash!
	var want_fps: Array[String] = []
	for fp_s in [_peer1_fp, _peer2_fp, _peer3_fp]:
		if not fp_s.is_empty():
			want_fps.append(fp_s)
	await _wait_until(func() -> bool:
		if not k.harbor_net.is_connected_online():
			return false
		if k.harbor_peers.get_peer_count() < want_fps.size():
			return false
		for fp_s in want_fps:
			if not bool(k.harbor_peers.get_peer_state(fp_s).get("is_custom_hydrated", false)):
				return false
		return true
	, 18.0)
	print("HARBOR_QA_PEERS_HYDRATED count=%d" % int(k.harbor_peers.get_peer_count()))

	_apply_harbor_time(game, k, sunny_utc)
	_clear_hud_noise(k)
	k.camera_rig.set_follow_actor(false)
	await _wait_frames(8)

	var hmap: IsleTileMapScript = k.harbor_excursion.harbor_map
	var frame_idx := 0

	# =========================================================================
	# SHOT 1 (90 frames, 3.0s): South Pier Walk-Through "港务拱门门楼" (`harbor_port_arch`)
	#   - Travelers arriving from the twin-berth pier & walking straight through the
	#     open stone archway (`pass_through_arch`, cantilevered eaves, lanterns & weathervane).
	# =========================================================================
	print("HARBOR_QA_SHOT1_BEGIN")
	_stream_outdoor_area(k, 56, 70)
	k.teleport_player_to_cell(Vector2i(56, 73))
	k.player_actor.apply_driven_motion(k.player_actor.current_anchor_pos, Vector2(0.0, -1.0), 0.0, 0.0)
	k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
	await _sync_stage("shot1_arch_setup", {"hero_fp": String(k.harbor_identity.fp_id)})
	await _wait_until(func() -> bool:
		var ok_all := true
		for fp_s in want_fps:
			var pst: Dictionary = k.harbor_peers.get_peer_state(fp_s)
			if float(pst.get("cz", 0.0)) < 69.5:
				ok_all = false
		return ok_all
	, 6.0)
	_clear_hud_noise(k)
	await _wait_frames(8)

	var arch_cam_start: Vector3 = hmap.cell_center_world(56, 70) + Vector3(0.0, 0.0, 0.2)
	var arch_cam_end: Vector3 = hmap.cell_center_world(56, 66) + Vector3(0.0, 0.0, 0.2)
	# zoom 1.40 resolves to medium scenic pixel_scale_step (3x -> full arch + weathervane + pier in frame!)
	k.camera_rig.set_zoom_target(1.40, true)
	k.camera_rig.set_peek_yaw_immediate(-5.0)
	k.camera_rig.snap_immediate(arch_cam_start)
	await _wait_frames(2)

	# Launch synchronized walk-through straight through the open archway (cx=55..57, cz=68..69)!
	var hero_walk_dst: Vector3 = hmap.cell_center_world(56, 65)
	var shot1_kf := -1
	for i in range(90):
		var u := float(i) / 89.0
		var su := u * u * (3.0 - 2.0 * u)
		k.camera_rig.snap_immediate(arch_cam_start.lerp(arch_cam_end, su))
		k.camera_rig.set_peek_yaw_immediate(lerpf(-5.0, 4.0, su))
		if i == 5:
			await _sync_stage("shot1_arch_walk")
			k._dispatch_rimworld_action({"kind": "walk", "stand_pos": hero_walk_dst, "face_pos": hero_walk_dst})
		elif i == 24:
			await _sync_stage("shot1_arch_chat")
		elif i == 38:
			k.harbor_player_say("穿过大拱门就是海港广场啦！", _peer1_fp)
		await _capture_frame(frame_idx)
		var h_cell: Vector2i = k.get_player_cell()
		if shot1_kf < 0 and i >= 30 and (h_cell.y <= 69 or i == 46):
			shot1_kf = frame_idx
		frame_idx += 1
	if shot1_kf < 0:
		shot1_kf = frame_idx - 42
	_keyframes["shot1_arch"] = shot1_kf
	print("HARBOR_QA_SHOT1_DONE kf=%d hero_cell=%s" % [shot1_kf, str(k.get_player_cell())])

	# =========================================================================
	# SHOT 2A (70 frames, 2.33s): East Coastal Headland "海港大灯塔" (`harbor_grand_lighthouse`)
	#   - Tall 10.8m stone-plinth coastal lighthouse overlooking the turquoise swash shoreline
	#     with travelers relaxing on the coastal outlook bench & stool.
	# =========================================================================
	print("HARBOR_QA_SHOT2A_BEGIN")
	k._stand_up_if_seated(true)
	_clear_all_bubbles(k)
	_stream_outdoor_area(k, 76, 56)
	k.teleport_player_to_cell(Vector2i(74, 59))
	k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
	await _sync_stage("shot2a_lighthouse_setup")
	await _wait_until(func() -> bool:
		var p1s: Dictionary = k.harbor_peers.get_peer_state(_peer1_fp)
		var p2s: Dictionary = k.harbor_peers.get_peer_state(_peer2_fp)
		return String(p1s.get("seat_uid", "")).begins_with("hb:hb_east_bench:") \
			and String(p2s.get("seat_uid", "")).begins_with("hb:hb_east_stool:")
	, 8.0)
	# Hero co-sits on the remaining slot of hb_east_bench facing the East Ocean swash!
	k._handle_outdoor_furniture_interact({
		"kind": "outdoor_sit",
		"pid": "hb_east_bench",
		"item_id": "furn_garden_bench",
		"seat_hint": hmap.cell_center_world(74, 59),
	})
	_clear_all_bubbles(k)
	_clear_hud_noise(k)
	await _wait_frames(10)

	# Wide scenic zoom (4.0 -> step 2) shifted slightly north so ALL 10.8m of lighthouse + finial + swash waves fit cleanly!
	var lh_cam_p: Vector3 = hmap.cell_center_world(77, 54) + Vector3(0.5, 2.4, 0.2)
	k.camera_rig.set_zoom_target(4.0, true)
	k.camera_rig.set_peek_yaw_immediate(-7.0)
	k.camera_rig.snap_immediate(lh_cam_p)
	await _wait_frames(3)
	var shot2_lh_kf := frame_idx + 38
	for i in range(70):
		var u := float(i) / 69.0
		var su := u * u * (3.0 - 2.0 * u)
		k.camera_rig.snap_immediate(lh_cam_p + Vector3(lerpf(-0.3, 0.4, su), 0.0, lerpf(0.2, -0.2, su)))
		k.camera_rig.set_peek_yaw_immediate(lerpf(-7.0, 5.0, su))
		if i == 18:
			await _sync_stage("shot2a_lighthouse_chat")
		await _capture_frame(frame_idx)
		frame_idx += 1
	_keyframes["shot2_lighthouse"] = shot2_lh_kf
	print("HARBOR_QA_SHOT2A_DONE kf=%d" % shot2_lh_kf)

	# =========================================================================
	# SHOT 2B (75 frames, 2.50s): NE L2 South-Facing Open Stage "山坡木凉亭" (`harbor_hill_pavilion`)
	#   - Shallow moss-green hip roof shifted north over lattice-window & tea-counter backdrop (cz=28..30)
	#   - Travelers seated across south-facing benches (cz=31) & forecourt stone stool (cz=33) + standing on
	#     the open center verandah aisle (70, 31) with 100% head/face/body visibility & ZERO roof occlusion!
	# =========================================================================
	print("HARBOR_QA_SHOT2B_BEGIN")
	k._stand_up_if_seated(true)
	_clear_all_bubbles(k)
	_stream_outdoor_area(k, 70, 31)
	k.teleport_player_to_cell(Vector2i(70, 31))
	k.player_actor.apply_driven_motion(k.player_actor.current_anchor_pos, Vector2(0.0, 1.0), 0.0, 0.0)
	k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
	await _sync_stage("shot2b_pavilion_setup")
	await _wait_until(func() -> bool:
		var p1s: Dictionary = k.harbor_peers.get_peer_state(_peer1_fp)
		var p2s: Dictionary = k.harbor_peers.get_peer_state(_peer2_fp)
		var p3s: Dictionary = k.harbor_peers.get_peer_state(_peer3_fp)
		return String(p1s.get("seat_uid", "")).begins_with("hb:hb_ne_tea_bench:") \
			and String(p2s.get("seat_uid", "")).begins_with("hb:hb_ne_tea_bench_e:") \
			and String(p3s.get("seat_uid", "")).begins_with("hb:hb_ne_stool_e:")
	, 8.0)
	# Also seat 3 extra showcase travelers on the remaining 3 pavilion seats + 1 forecourt visitor so EVERY SINGLE
	# seat (6/6) of "山坡木凉亭" + standing forecourt characters are verified simultaneously with ZERO roof occlusion!
	var extra_pav_peers := [
		{"fp_id": "1111222233334444", "name": "茶香", "home": "松风谷", "zone": "outdoors", "cx": 69.0, "cz": 31.0, "seat_uid": "hb:hb_ne_tea_bench:1"},
		{"fp_id": "2222333344445555", "name": "青岚", "home": "云崖湾", "zone": "outdoors", "cx": 72.0, "cz": 31.0, "seat_uid": "hb:hb_ne_tea_bench_e:1"},
		{"fp_id": "3333444455556666", "name": "橘子", "home": "晴滩岛", "zone": "outdoors", "cx": 68.0, "cz": 33.0, "seat_uid": "hb:hb_ne_stool_w:0"},
		{"fp_id": "4444555566667777", "name": "海星", "home": "潮汐坪", "zone": "outdoors", "cx": 69.0, "cz": 32.0, "seat_uid": ""},
	]
	for ep_d in extra_pav_peers:
		k.harbor_peers.add_or_update_peer(ep_d)
	k.harbor_peers.update_visibility_sleep()
	_clear_all_bubbles(k)
	_clear_hud_noise(k)
	await _wait_frames(10)

	var pav_cam_p: Vector3 = hmap.cell_center_world(70, 31) + Vector3(0.0, 0.1, 0.35)
	k.camera_rig.set_zoom_target(1.40, true)
	k.camera_rig.set_peek_yaw_immediate(-6.0)
	k.camera_rig.snap_immediate(pav_cam_p)
	await _wait_frames(3)
	var shot2_pav_kf := frame_idx + 14
	for i in range(75):
		var u := float(i) / 74.0
		var su := u * u * (3.0 - 2.0 * u)
		k.camera_rig.snap_immediate(pav_cam_p)
		k.camera_rig.set_peek_yaw_immediate(lerpf(-6.0, 6.0, su))
		if i == 24:
			k.harbor_player_say("面南敞亭吹风喝茶，每个座位都看得清清楚楚~", _peer2_fp)
		await _capture_frame(frame_idx)
		frame_idx += 1
	for ep_d in extra_pav_peers:
		k.harbor_peers.remove_peer(String(ep_d["fp_id"]))
	_keyframes["shot2_pavilion"] = shot2_pav_kf
	print("HARBOR_QA_SHOT2B_DONE kf=%d" % shot2_pav_kf)

	# =========================================================================
	# SHOT 3 (85 frames, 2.83s): North Plaza "潮音咖啡馆" Open-Air Patio + Remote Peer Occlusion Silhouette
	#   - Compact striped awning over doorway only (zero parasol!), warm amber glowing windows + "屋内 1 人" plaque
	#   - Hero & Peer 1 seated at sunny open-air cobblestone bistro patio (cz=54) south of awning (100% unoccluded!)
	#   - Peer 2 standing directly behind "潮音咖啡馆" displaying the warm voxel_occlusion.gdshader silhouette!
	# =========================================================================
	print("HARBOR_QA_SHOT3_BEGIN")
	k._stand_up_if_seated(true)
	_clear_all_bubbles(k)
	_stream_outdoor_area(k, 56, 53)
	k.teleport_player_to_cell(Vector2i(56, 55))
	k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
	await _wait_frames(4)

	# Hero enters cafe briefly to buy real Day-1 300 G takeout (`cafe_oat_latte` -> `cafe_takeout_oat`)
	# then exits back onto the North Plaza cobblestone forecourt holding the 3D cup outdoors!
	var tmp_ent: Dictionary = k.enter_cafe_shop()
	var tk_res: Dictionary = k.cafe_order_takeout_op("cafe_oat_latte")
	await _wait_frames(4)
	var tmp_ext: Dictionary = k.exit_interior()
	print("HARBOR_QA_SHOT3_TAKEOUT enter=%s ord=%s exit=%s prop=%s" % [
		str(tmp_ent.get("ok", false)),
		str(tk_res.get("ok", false)),
		str(tmp_ext.get("ok", false)),
		String(k.player_actor.equipped_prop_id),
	])

	# Stage Shot 3: Peer 1 seated at east open-air patio (58, 54), Peer 2 behind cafe (55, 49) showing silhouette,
	# and Peer 3 indoors inside "cafe" so warm windows + "屋内 1 人" plaque light up simultaneously!
	await _sync_stage("shot3_cafe_exterior_setup")
	await _wait_until(func() -> bool:
		k._sync_harbor_cafe_outdoor_presence()
		var p1s: Dictionary = k.harbor_peers.get_peer_state(_peer1_fp)
		var p2s: Dictionary = k.harbor_peers.get_peer_state(_peer2_fp)
		return int(k.get_harbor_cafe_occupant_count()) >= 1 \
			and String(p1s.get("seat_uid", "")).begins_with("hb:hb_cafe_patio_chair_el:") \
			and String(p2s.get("zone", "")) == "outdoors" \
			and float(p2s.get("cz", 99.0)) <= 50.5
	, 10.0)

	# Golden twilight hour (17:42 UTC+8) boosts warm amber window glow & OmniLights while keeping crisp readability!
	_apply_harbor_time(game, k, golden_dusk_utc)
	_stream_outdoor_area(k, 56, 53)
	# Hero sits on the sunny East open-air patio chair (60, 54) across from Peer 1, holding 3D cafe_takeout_oat cup!
	k.teleport_player_to_cell(Vector2i(60, 55))
	k._handle_outdoor_furniture_interact({
		"kind": "outdoor_sit",
		"pid": "hb_cafe_patio_chair_er",
		"item_id": "furn_wooden_chair",
		"seat_hint": hmap.cell_center_world(60, 54),
	})
	k._sync_player_handheld_prop()
	k._sync_harbor_cafe_outdoor_presence()
	k.harbor_peers.update_visibility_sleep()
	_clear_all_bubbles(k)
	_clear_hud_noise(k)
	await _wait_frames(12)

	var occ_st: Dictionary = k.world_props.get_harbor_cafe_occupancy_state()
	print("HARBOR_QA_SHOT3_OCC state=%s prop=%s peer_occ_cnt=%d" % [
		str(occ_st),
		String(k.player_actor.equipped_prop_id),
		int(k.harbor_peers.get_occlusion_enabled_peer_count()),
	])

	# Medium scenic framing (zoom 1.40 -> step 3) showing cafe facade, trimmed awning, "屋内 1 人" plaque,
	# open-air patio sitters (cz=54), AND Peer 2's warm voxel_occlusion.gdshader silhouette behind the cafe roof!
	var cafe_ext_cam: Vector3 = hmap.cell_center_world(56, 51) + Vector3(0.4, 0.25, 1.35)
	k.camera_rig.set_follow_actor(false)
	k.camera_rig.set_zoom_target(1.40, true)
	k.camera_rig.set_peek_yaw_immediate(-3.0)
	k.camera_rig.snap_immediate(cafe_ext_cam)
	await _wait_frames(3)
	var shot3_kf := frame_idx + 44
	for i in range(85):
		var u := float(i) / 84.0
		var su := u * u * (3.0 - 2.0 * u)
		k.camera_rig.snap_immediate(cafe_ext_cam + Vector3(0.0, 0.0, lerpf(0.20, -0.15, su)))
		k.camera_rig.set_peek_yaw_immediate(lerpf(-3.0, 4.0, su))
		await _capture_frame(frame_idx)
		frame_idx += 1
	_keyframes["shot3_cafe_exterior"] = shot3_kf
	print("HARBOR_QA_SHOT3_DONE kf=%d" % shot3_kf)

	# =========================================================================
	# SHOT 4 (110 frames, 3.67s): Grand 26.0m x 20.0m, 28-Seat "潮音咖啡馆" Single-Screen Full-Room View
	#   - Barista "焙豆" behind the expanded 6-seat North Walnut Siphon Bar
	#   - 10 interactive 3-wall curtains & crisp sunny afternoon volumetric window light shafts
	#   - ALL 4 distinct areas visible on ONE SINGLE 1320x828 screen (`shop_framing`, `pixel_scale = 2`):
	#       * North Bar: Peer 1 ("阿树", `cafe_takeout_mocha`) on `cf_stool2`
	#       * Central Long Communal Table (8 seats): Hero ("麦麦", `cafe_takeout_oat`) on `cf_comm_chair2`
	#       * West Window Bistro & Booth (8 seats): Peer 2 ("小风", `cafe_blend_tide`) on `cf_west_chair4`
	#       * East Hearth Lounge & SE Booth (6 seats): Peer 3 ("云朵", `cafe_citrus_brew`) on `cf_east_sofa`
	# =========================================================================
	print("HARBOR_QA_SHOT4_BEGIN")
	k._stand_up_if_seated(true)
	# Restore sunny afternoon (15:15 UTC+8) BEFORE entering so bright golden afternoon window light shafts shine!
	_apply_harbor_time(game, k, sunny_utc)
	var ent_in: Dictionary = k.enter_cafe_shop()
	print("HARBOR_QA_SHOT4_ENTER res=%s in_cafe=%s px_scale=%d" % [
		str(ent_in.get("ok", false)),
		str(k.is_in_harbor_cafe()),
		int(k.camera_rig.pixel_scale_step),
	])
	k.interior_stage._apply_indoor_environment(true)
	k.interior_stage._rebuild_window_lighting_rig()
	await _wait_frames(6)

	# Coordinate all 3 remote peers into cafe & onto their 3 distinct seating areas with 3 distinct 3D cups!
	await _sync_stage("shot4_cafe_interior_setup")
	await _wait_until(func() -> bool:
		var p1s: Dictionary = k.harbor_peers.get_peer_state(_peer1_fp)
		var p2s: Dictionary = k.harbor_peers.get_peer_state(_peer2_fp)
		var p3s: Dictionary = k.harbor_peers.get_peer_state(_peer3_fp)
		var ok_seats := String(p1s.get("seat_uid", "")) == "cafe:cf_stool2:0" \
			and String(p2s.get("seat_uid", "")) == "cafe:cf_west_chair4:0" \
			and String(p3s.get("seat_uid", "")).begins_with("cafe:cf_east_sofa:")
		var ok_cups := String(p1s.get("held_tool", "")) == "cafe_takeout_mocha" \
			and String(p2s.get("held_tool", "")) == "cafe_blend_tide" \
			and String(p3s.get("held_tool", "")) == "cafe_citrus_brew"
		return ok_seats and ok_cups
	, 14.0)

	# Hero sits at the brand-new Central Long Communal Table (`cf_comm_chair2`), holding `cafe_takeout_oat`!
	var comm_ent: Dictionary = k.interior_stage.get_furniture_entry("cf_comm_chair2")
	k._handle_indoor_furniture_interact({
		"uid": "cf_comm_chair2",
		"sub": "sit",
		"item_id": "furn_wooden_chair",
		"seat_hint": comm_ent.get("world_pos", Vector3.ZERO),
	})
	k._sync_player_handheld_prop()
	_clear_all_bubbles(k)
	_clear_hud_noise(k)
	await _wait_frames(12)

	print("HARBOR_QA_SHOT4_CUPS hero=%s p1=%s p2=%s p3=%s occ=%d" % [
		String(k.player_actor.equipped_prop_id),
		String(k.harbor_peers.get_peer_state(_peer1_fp).get("held_tool", "")),
		String(k.harbor_peers.get_peer_state(_peer2_fp).get("held_tool", "")),
		String(k.harbor_peers.get_peer_state(_peer3_fp).get("held_tool", "")),
		int(k.get_harbor_cafe_occupant_count()),
	])

	# Single-screen full-room framing (`shop_framing` at default zoom 1.0 -> pixel_scale = 2, 41.25m x 25.875m span!)
	k.camera_rig.set_follow_actor(false)
	k.camera_rig.set_zoom_target(1.0, true)
	k.camera_rig.set_peek_yaw_immediate(-4.0)
	k.camera_rig.snap_immediate(Vector3(0.0, 0.0, 0.0))
	await _wait_frames(3)

	var shot4_kf := frame_idx + 22
	for i in range(110):
		var u := float(i) / 109.0
		var su := u * u * (3.0 - 2.0 * u)
		k.camera_rig.snap_immediate(Vector3(lerpf(-0.20, 0.20, su), 0.0, lerpf(0.15, -0.10, su)))
		k.camera_rig.set_peek_yaw_immediate(lerpf(-4.0, 4.0, su))
		if i == 34:
			await _sync_stage("shot4_cafe_chat_1")
		elif i == 44:
			await _sync_stage("shot4_cafe_chat_2")
		elif i == 50:
			k.harbor_player_say("扩建后的 26×20 米咖啡馆太宽敞啦，中央长桌真热闹！", _peer1_fp)
		await _capture_frame(frame_idx)
		frame_idx += 1
	_keyframes["shot4_cafe_interior"] = shot4_kf
	print("HARBOR_QA_SHOT4_DONE kf=%d" % shot4_kf)

	# Write keyframe manifest & final overlay layout audit
	_write_json_atomic(_frames_dir.path_join("keyframes.json"), _keyframes)
	var ov_audit: Array = k.ui_root.harbor_overlay.get_layout_audit()
	print("HARBOR_QA_DONE frames=%d keyframes=%s overlay_violations=%s" % [_frames_saved, str(_keyframes), str(ov_audit)])
	k.shutdown_kernel()
	await _wait_frames(3)
	quit(0)
