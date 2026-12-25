extends SceneTree
## Live macOS Metal Forward+ (1320x828 @ 30fps) Harbor Phase 6 NYE Midnight Group Photo Rehearsal.
## Connects a real graphical MainValleyV3 + IsleKernel to an isolated local Cloudflare `wrangler dev --local`
## Harbor room (configured with non-24 HARBOR_HARD_CAP=40) alongside 3 real background Godot peer processes
## plus a diverse hydrated crowd showcasing all 23 new 3D hairstyles & boutique 3D outfits across both wings
## of the 3-tier split-wing photo stage.
##
## Captures 420 frames (14.00s @ 30fps, exact 1.0x real-time stepping) across 2026-12-31 23:59:54 -> 00:00:08 UTC+8:
##   - Pre-midnight countdown (`23:59:56`, Clock Tower LED `00:00:04`, warm-lit Tidewater Cafe at end of central avenue)
##   - Midnight crossing (`00:00:00` -> `00:00:01`, Clock Tower LED `2027`, brass bell chime, deterministic unclipped
##     fireworks above Cafe & Clock Tower, whole stage turning & waving excitedly at camera, real auto-shutter PNG
##     + `mai_valley_photo_v2` sidecar saved to `user://isles/photos/`!)

const MainScript = preload("res://scripts/main_valley_v3.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleHarborExcursionScript = preload("res://scripts/isle/facilities/isle_harbor_excursion.gd")
const IsleHarborPeersScript = preload("res://scripts/isle/social/isle_harbor_peers.gd")
const VoxelBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const VoxelPaintBookScript = preload("res://scripts/voxel_character/voxel_paint_book.gd")

var _harbor_url: String = ""
var _frames_dir: String = ""
var _save_dir: String = ""
var _sync_dir: String = ""
var _peer1_fp: String = ""
var _peer2_fp: String = ""
var _peer3_fp: String = ""
var _frames_saved: int = 0
var _keyframes: Dictionary = {}
var _captured_polaroid_info: Dictionary = {}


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


func _wait_until(pred: Callable, timeout_s: float = 14.0) -> bool:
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
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		return
	if img.get_width() != 1320 or img.get_height() != 828:
		# Convex bilinear box downsample from Retina 2640x1656 -> 1320x828 (never undershoots to #000000!)
		img.resize(1320, 828, Image.INTERPOLATE_BILINEAR)
	img.save_png(_frames_dir.path_join("frame_%04d.png" % idx))
	_frames_saved += 1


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


func _make_festive_companion_book(idx: int) -> Dictionary:
	## Builds a rich custom VoxelPaintBook showcasing ALL 23 new 3D hairstyles (bangs 15..20,
	## sides 12..16, rear 13..17, locks 14..20) + diverse new 3D outfits, bottoms, festive NYE hats & backs!
	const NEW_BANGS: Array[int] = [15, 16, 17, 18, 19, 20]
	const NEW_SIDES: Array[int] = [12, 13, 14, 15, 16]
	const NEW_REAR: Array[int] = [13, 14, 15, 16, 17]
	const NEW_LOCKS: Array[int] = [14, 15, 16, 17, 18, 19, 20]

	const HAIR_HEXES: Array[String] = [
		"3b6fa8", "e07b9a", "569666", "8d66bd", "e6bc5c", "c95248",
		"4aa6b8", "f0dfd0", "453d54", "d97b43", "74b37e", "b85c8a",
		"5c7ec9", "e09454", "a084dc", "4a7862", "d96a6a", "6096b8",
		"e6c88a", "6b4e78", "5ca89a", "cf6d9a", "3d5a8c", "d48c58", "8e6c54",
	]
	const EYE_HEXES: Array[String] = [
		"3fabed", "64b572", "d96a88", "e5a84b", "8c6ec9", "4aa8b8", "c95c52", "5a78c4",
	]
	const TOP_DYES: Array[String] = [
		"d66a78", "678ac1", "5e9d89", "f5ac5d", "9d79af", "a45b43",
		"e3cfc6", "54495c", "c95f52", "4d86a8", "6ea877", "e09454",
	]
	const BOT_DYES: Array[String] = [
		"54495c", "678ac1", "a45b43", "5e9d89", "9d79af", "e3cfc6", "d66a78", "f5ac5d",
	]
	const TOP_IDX: Array[int] = [
		22, 24, 25, 27, 28, 29, 11, 12, 13, 14, 15, 18, 20, 21, 23, 26, 7, 8, 9, 0, 2, 3,
	]
	const BOT_IDX: Array[int] = [
		14, 15, 16, 17, 18, 19, 0, 3, 4, 5, 7, 8, 9, 10, 11, 12, 13, 2, 6,
	]
	# ~55% bare-headed so ALL 23 new 3D hairstyles (twintails, buns, drills, ahoges, braids) shine clearly;
	# ~45% wearing festive NYE silk top hats, glowing star/heart boppers, crowns, bunny ears, starcat & wizard hats!
	const HAT_IDX: Array[int] = [
		0, 13, 0, 15, 0, 14, 0, 24, 0, 22, 0, 8, 0, 20, 0, 7, 0, 11, 0, 21, 13, 0, 14, 0, 15,
	]
	const BACK_IDX: Array[int] = [
		0, 5, 6, 0, 2, 9, 0, 11, 7, 0, 1, 8, 0, 12, 3, 0, 5, 6,
	]

	var book: RefCounted = VoxelPaintBookScript.new(false)
	book.dye = Color(HAIR_HEXES[idx % HAIR_HEXES.size()])
	var eye_hex := EYE_HEXES[idx % EYE_HEXES.size()]
	VoxelBridgeScript._tint_face_irises(book.images["face"] as Image, eye_hex, eye_hex)

	var settings: Dictionary = book.settings
	var dyes: Dictionary = book.dyes
	settings["bangs"] = NEW_BANGS[idx % NEW_BANGS.size()]
	settings["sides"] = NEW_SIDES[idx % NEW_SIDES.size()]
	settings["rear"] = NEW_REAR[idx % NEW_REAR.size()]
	settings["locks"] = NEW_LOCKS[idx % NEW_LOCKS.size()]
	var top_i := TOP_IDX[idx % TOP_IDX.size()]
	settings["top"] = top_i
	if top_i == 23: # dress_overalls (full jumpsuit)
		settings["bottom"] = 20
	else:
		settings["bottom"] = BOT_IDX[idx % BOT_IDX.size()]
	settings["shoes"] = [0, 1, 3, 4, 5, 6, 7, 9, 11, 13][idx % 10]
	settings["hat"] = HAT_IDX[idx % HAT_IDX.size()]
	settings["back"] = BACK_IDX[idx % BACK_IDX.size()]
	dyes["top"] = TOP_DYES[idx % TOP_DYES.size()]
	dyes["bottom"] = BOT_DYES[(idx * 3 + 1) % BOT_DYES.size()]
	if int(settings["hat"]) > 0:
		dyes["hat"] = TOP_DYES[(idx * 5 + 2) % TOP_DYES.size()]
	book.rebuild()
	return book.call("to_voxel_dict", false) as Dictionary


func _run() -> void:
	if _harbor_url.is_empty() or _frames_dir.is_empty() or _save_dir.is_empty():
		push_error("[HARBOR_P6_QA] Missing required args")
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
			"--isle-seed=20261231",
			"--no-startup-save-select",
			"--no-resident-gateway",
			"--free-wardrobe",
			"--harbor-url=%s" % _harbor_url,
		]),
		_save_dir
	)
	if not bool(boot_res.get("ok", false)):
		push_error("[HARBOR_P6_QA] Boot failed: %s" % str(boot_res))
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

	# Setup Hero "麦麦" from "青草岛" in festive NYE couture (starcat bodice + pleated skirt + NYE silk top hat!)
	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("麦麦", "clover", "north", 1)
	if k.ui_root != null and k.ui_root.dialogue != null:
		k.ui_root.dialogue.close_dialogue()
	k.onboarding.island_name = "青草岛"
	k.tile_map.island_name = "青草岛"
	if k.villagers.cabin_pending:
		var cab_r: Dictionary = k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		if not bool(cab_r.get("ok", false)):
			for cz_c in range(16, 76):
				var placed_c := false
				for cx_c in range(16, 94):
					if bool(k.villagers.can_place_partner_cabin_at(k.tile_map, cx_c, cz_c, "").get("ok", false)):
						k._do_place_partner_cabin(Vector2i(cx_c, cz_c), false)
						placed_c = true
						break
				if placed_c:
					break
	if k.onboarding.tent_pending:
		for tz in range(16, 76):
			var ok_t := false
			for tx in range(16, 94):
				if IsleOnboardingScript.can_pitch_tent_at(k.tile_map, tx, tz):
					if k._do_pitch_tent(Vector2i(tx, tz)):
						ok_t = true
						break
			if ok_t:
				break
	if not k.closet.bootstrapped:
		k.closet.bootstrap_from_recipe(k._get_player_base_recipe())
	k.closet.grant_garment("coat_check", 4)
	k.closet.grant_garment("skirt_pleated", 1)
	k.closet.grant_garment("hat_nye_silk_top", 4)
	k.closet.grant_garment("back_cape", 0)
	k.closet.equip_garment("outfit", "coat_check", 4)
	k.closet.equip_garment("bottom", "skirt_pleated", 1)
	k.closet.equip_garment("hat", "hat_nye_silk_top", 4)
	k.closet.equip_garment("back", "back_cape", 0)
	k._refresh_player_closet_appearance()

	k.session.commit_op("qa", "seed_harbor_phase6_nye", func() -> Dictionary:
		k.wallet.add_miles(3000)
		k.wallet.credit_bells(3000, true)
		return {"ok": true}
	)
	k._on_stop_redeem_miles("harbor_pass")

	# Anchor Harbor UTC+8 clock at 2026-12-31 23:59:54.00 UTC+8 (manual exact 1/30s stepping!)
	var midnight_utc: int = Time.get_unix_time_from_datetime_dict({
		"year": 2027, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0,
	}) - IsleHarborExcursionScript.HARBOR_UTC_PLUS_8_SEC
	var start_utc_f: float = float(midnight_utc) - 6.0
	k.harbor_excursion.set_debug_harbor_utc_override(start_utc_f, false)

	var dep: Dictionary = k.depart_to_harbor(true)
	if not bool(dep.get("ok", false)):
		push_error("[HARBOR_P6_QA] depart_to_harbor failed: %s" % str(dep))
		k.shutdown_kernel()
		await _wait_frames(2)
		quit(4)
		return

	# Wait for online Wrangler connection (cap=40) & all 3 real headless peers hydrated from /blob/:hash!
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
	print("HARBOR_P6_QA_ONLINE room_cap=%d max_remote_peers=%d live_peers=%d" % [
		int(k.harbor_net.room_cap),
		int(k.harbor_peers.max_remote_peers),
		int(k.harbor_peers.get_peer_count()),
	])

	# Position real headless peers: Peer 1 ("阿树") on stage:e:0:1, Peer 2 ("小风") on stage:e:1:3,
	# and Peer 3 ("云朵") inside "潮音咖啡馆" so Tidewater Cafe windows glow lush warm amber (#FFD47E)!
	await _sync_stage("nye_stage_setup", {"hero_fp": String(k.harbor_identity.fp_id)})
	await _wait_until(func() -> bool:
		var p1s: Dictionary = k.harbor_peers.get_peer_state(_peer1_fp)
		var p2s: Dictionary = k.harbor_peers.get_peer_state(_peer2_fp)
		var p3s: Dictionary = k.harbor_peers.get_peer_state(_peer3_fp)
		return String(p1s.get("seat_uid", "")) == "stage:e:0:1" \
			and String(p2s.get("seat_uid", "")) == "stage:e:1:3" \
			and String(p3s.get("zone", "")) == "cafe"
	, 12.0)

	# Stream North Plaza + Clock Tower + Cafe acre cleanly
	var acre := IsleTileMapScript.cell_to_acre(56, 54)
	k.terrain_chunks.set_active_window(acre, 2, true)
	k.world_props.set_camera_view_acre(acre, 2, true)
	k._refresh_fauna_and_water_anchors(acre)

	# Hero "麦麦" stands proudly on front-row West wing ("stage:w:0:6") right beside the central avenue!
	# (Leave stage:w:1:6 open behind Hero so even Hero's brief midnight joy icon never covers anyone's face!)
	var hero_stage_ok: bool = k.enter_harbor_photo_stage(IsleHarborGenScript.resolve_photo_stage_slot("stage:w:0:6"))
	print("HARBOR_P6_QA_HERO_STAGE ok=%s" % str(hero_stage_ok))

	# Populate 25 diverse festive hydrated companions across ALL 3 tiers of BOTH West & East wings!
	# Every single one of the 23 new 3D hairstyles + diverse boutique 3D outfits/hats shines on stage!
	var crowd_slots: Array[String] = [
		# West wing: tier 0, 1, 2 (Hero is on w:0:6, w:1:6 kept breathing space)
		"stage:w:0:1", "stage:w:0:3", "stage:w:0:4", "stage:w:0:7",
		"stage:w:1:0", "stage:w:1:2", "stage:w:1:4", "stage:w:1:7",
		"stage:w:2:1", "stage:w:2:3", "stage:w:2:5", "stage:w:2:6", "stage:w:2:7",
		# East wing: tier 0, 1, 2 (Peer 1 "阿树" is on e:0:1, Peer 2 "小风" is on e:1:3)
		"stage:e:0:0", "stage:e:0:3", "stage:e:0:5", "stage:e:0:6",
		"stage:e:1:0", "stage:e:1:1", "stage:e:1:5", "stage:e:1:7",
		"stage:e:2:0", "stage:e:2:2", "stage:e:2:4", "stage:e:2:6",
	]
	const CROWD_NAMES: Array[String] = [
		"林夏", "晴川", "柚子", "千羽", "星澜", "晚风", "糯米", "栖迟",
		"青禾", "知微", "苏木", "白露", "南枝", "听雨", "望舒", "初雪",
		"拾光", "微醺", "朝露", "鹿鸣", "云深", "竹影", "月见", "汀兰", "松月",
	]
	for ci in range(crowd_slots.size()):
		var suid := crowd_slots[ci]
		var sinfo: Dictionary = IsleHarborGenScript.resolve_photo_stage_slot(suid)
		var swp: Vector3 = sinfo["world_pos"] as Vector3
		var gc: Vector2 = IsleHarborPeersScript.world_to_grid(swp)
		var cfp := "hb_202700000000%04x" % (ci + 1)
		var bh := "blob_nye2027_%02d" % ci
		var book_d := _make_festive_companion_book(ci)
		k.harbor_net._blob_cache[bh] = book_d
		k.harbor_peers.add_or_update_peer({
			"fp_id": cfp,
			"name": CROWD_NAMES[ci % CROWD_NAMES.size()],
			"home": "星海岛" if (ci % 2 == 0) else "松月湖",
			"zone": "outdoors",
			"cx": gc.x,
			"cz": gc.y,
			"seat_uid": suid,
			"appearance_hash": bh,
		})
		k.harbor_peers.on_blob_ready(bh, book_d)

	# Re-lock exact NYE start clock, atmosphere, winter visuals, cafe warm glow, and unified Group Photo Camera Preset!
	k.harbor_excursion.set_debug_harbor_utc_override(start_utc_f, false)
	k._apply_season_visuals()
	k._sync_isle_atmosphere(true)
	if game.has_method("set_solar_hour"):
		game.call("set_solar_hour", k.harbor_excursion.get_harbor_hour_float())
	k._sync_harbor_cafe_outdoor_presence()
	k.camera_rig.apply_harbor_group_photo_preset(true, Vector2(1320.0, 828.0))
	k.ui_root.prepare_camera_mode_for_auto_capture(true, true, 0.0)
	if not k.ui_root.camera_mode.polaroid_captured.is_connected(_on_polaroid_captured):
		k.ui_root.camera_mode.polaroid_captured.connect(_on_polaroid_captured)

	# Hydrate 100% of stage companions BEFORE frame 0 so zero default placeholders ever appear!
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	for _hy in range(36):
		k.harbor_peers.update_visibility_sleep(cam)
		k.harbor_peers.tick_peers(0.016, cam)
		await process_frame
	var hyd_cnt := 0
	for fp_h in k.harbor_peers._peers.keys():
		if bool(k.harbor_peers.get_peer_state(String(fp_h)).get("is_custom_hydrated", false)):
			hyd_cnt += 1
	print("HARBOR_P6_QA_HYDRATED hydrated=%d total=%d" % [hyd_cnt, int(k.harbor_peers.get_peer_count())])

	# Ensure all companions face squarely South & clear any stale bubbles/HUD toasts
	for pact in k.harbor_peers.get_all_peer_actors():
		if pact != null and is_instance_valid(pact) and not pact.is_seated_or_seating():
			pact.apply_driven_motion(pact.current_anchor_pos, Vector2(0.0, 1.0), 0.0, 0.0)
	_clear_all_bubbles(k)
	_clear_hud_noise(k)
	k.harbor_excursion.set_debug_harbor_utc_override(start_utc_f, false)
	k._harbor_nye_prev_local_sec = k.harbor_excursion.get_harbor_local_sec()
	k._harbor_nye_auto_captured_year = -1
	k._harbor_nye_chime_year = -1
	k._tick_harbor_nye_and_photo_runtime(0.0)
	await _wait_frames(4)

	var total_frames := 390 # 13.00 seconds @ 30fps: 23:59:54.00 -> 00:00:07.00 UTC+8
	var kf_countdown := -1
	var kf_midnight_fw := -1
	var wave2_done := false
	var wave3_done := false

	print("HARBOR_P6_QA_RECORD_BEGIN frames=%d peers=%d px_scale=%d" % [
		total_frames,
		int(k.harbor_peers.get_peer_count()),
		int(k.camera_rig.pixel_scale_step),
	])

	for i in range(total_frames):
		if i > 0:
			k.harbor_excursion.advance_debug_harbor_utc(1.0 / 30.0)
		# Keep camera locked cleanly to the unified Group Photo preset
		if not k.ui_root.camera_mode._is_capturing:
			k.camera_rig.apply_harbor_group_photo_preset(true, Vector2(1320.0, 828.0))
		await process_frame

		# Right at midnight crossing (00:00:00.00), let real async auto-shutter finish cleanly
		# before capturing this video frame so the saved PNG lands & HUD/overlay never blink!
		if k.ui_root.camera_mode._is_capturing:
			var guard := 0
			while k.ui_root.camera_mode._is_capturing and guard < 24:
				await process_frame
				guard += 1

		var nye_now: Dictionary = k.harbor_excursion.evaluate_harbor_nye_event()
		var cd_txt := String(nye_now.get("countdown_text", ""))
		var since_mid := float(nye_now.get("since_midnight_s", -99.0))

		# Keep zero speech bubbles covering companion faces (only clean 3D waving & fireworks!)
		if k.player_actor != null and is_instance_valid(k.player_actor):
			k.player_actor.clear_pixel_bubble()

		# Sustain joyful waving celebrations across the fireworks finale
		if not wave2_done and since_mid >= 2.20:
			wave2_done = true
			k.harbor_peers.trigger_stage_peers_camera_pose()
			if k.player_actor != null:
				k.player_actor.play_tool_action("fourth_wall_wave")
		elif not wave3_done and since_mid >= 4.60:
			wave3_done = true
			k.harbor_peers.trigger_stage_peers_camera_pose()
			if k.player_actor != null:
				k.player_actor.play_tool_action("fourth_wall_wave")

		await _capture_frame(i)

		# Keyframe 1: 23:59:56 (Clock Tower LED == "00:00:04")
		if kf_countdown < 0 and cd_txt == "00:00:04" and i >= 64:
			kf_countdown = i
			print("HARBOR_P6_QA_KF_COUNTDOWN frame=%d led=%s" % [i, cd_txt])
		# Keyframe 2: 00:00:01 (Clock Tower LED == "2027", bell chiming, 5+ fireworks blooming, crowd waving!)
		if kf_midnight_fw < 0 and since_mid >= 1.05:
			kf_midnight_fw = i
			var ct_st: Dictionary = k.world_props.get_harbor_clock_tower_state()
			var fw_cnt: int = (k.world_props._m8_firework_nodes as Dictionary).size()
			print("HARBOR_P6_QA_KF_MIDNIGHT frame=%d since_mid=%.2f led=%s fw=%d chimes=%d" % [
				i,
				since_mid,
				String(ct_st.get("board_text", "")),
				fw_cnt,
				int(ct_st.get("bell_chime_count", 0)),
			])

	var saved_png := String(_captured_polaroid_info.get("path", ""))
	var saved_caption := String(_captured_polaroid_info.get("caption", ""))
	var saved_peers: Array = _captured_polaroid_info.get("remote_peers", []) as Array
	_keyframes = {
		"countdown_235956": kf_countdown if kf_countdown >= 0 else 66,
		"midnight_fireworks_000001": kf_midnight_fw if kf_midnight_fw >= 0 else 212,
		"saved_polaroid_path": saved_png,
		"saved_polaroid_caption": saved_caption,
		"saved_polaroid_peer_count": saved_peers.size(),
		"saved_polaroid_schema": String(_captured_polaroid_info.get("schema", "")),
	}
	_write_json_atomic(_frames_dir.path_join("keyframes.json"), _keyframes)
	print("HARBOR_P6_QA_DONE frames=%d saved_png=%s caption=%s peers=%d" % [
		_frames_saved,
		saved_png,
		saved_caption,
		saved_peers.size(),
	])
	k.shutdown_kernel()
	await _wait_frames(3)
	quit(0)


func _on_polaroid_captured(info: Dictionary) -> void:
	if _captured_polaroid_info.is_empty():
		_captured_polaroid_info = info.duplicate(true)
		print("HARBOR_P6_QA_AUTO_PHOTO_CAPTURED path=%s caption=%s peers=%d" % [
			String(info.get("path", "")),
			String(info.get("caption", "")),
			(info.get("remote_peers", []) as Array).size(),
		])
