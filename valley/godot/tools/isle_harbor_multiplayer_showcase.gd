extends SceneTree
## Live macOS Metal Forward+ (1320x828 @ 30fps) Multiplayer Harbor QA Showcase Recorder.
## Connects a real graphical MainValleyV3 + IsleKernel to a local Cloudflare `wrangler dev --local`
## Harbor room alongside real background Godot peer processes, captures 270 crisp 1320x828 PNG frames
## across 3 choreographed shots:
##   1. Twin-Berth Wooden Pier -> Lantern Promenade -> Central Gathering Plaza (3 hydrated travelers,
##      top non-modal "海港 · 公共 1 线 · 3人" pill, bottom spatial chat bar & expanded "身边对话条").
##   2. Lake Traveler Public Passport Card (pine-green leather cover, live 3D voxel portrait,
##      "近处听到的对话", "对 Ta 说话" & "屏蔽此人" buttons).
##   3. NW Pine Waterfall Freshwater Pond Fishing Deck (shared 2-seat bench co-sit, side-by-side
##      fishing rod casts with bobbers & ripples, and wrapped Harbor gift box parcel in frame).

const MainScript = preload("res://scripts/main_valley_v3.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHarborExcursionScript = preload("res://scripts/isle/facilities/isle_harbor_excursion.gd")
const IsleHarborPeersScript = preload("res://scripts/isle/social/isle_harbor_peers.gd")

var _harbor_url: String = ""
var _frames_dir: String = ""
var _save_dir: String = ""
var _sync_dir: String = ""
var _peer1_fp: String = ""
var _peer2_fp: String = ""
var _frames_saved: int = 0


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
	await _wait_until(func() -> bool: return FileAccess.file_exists(ack_path), 15.0)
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
		img.resize(1320, 828, Image.INTERPOLATE_NEAREST)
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


func _find_clear_sunny_harbor_utc() -> int:
	# Pick a guaranteed sunny summer afternoon (15:15 UTC+8) under HARBOR_WEATHER_SEED (20261225)
	for day_i in range(1, 29):
		var utc := _unix_utc8(2026, 6, day_i, 15, 15)
		var local_sec := utc + IsleHarborExcursionScript.HARBOR_UTC_PLUS_8_SEC
		var w := IsleWeatherScript.sample_at(IsleHarborExcursionScript.HARBOR_WEATHER_SEED, local_sec, "north", false)
		if not bool(w.get("is_raining", false)) and float(w.get("rain_intensity", 0.0)) <= 0.01:
			var cond := String(w.get("condition", ""))
			if cond in ["clear", "sunny", "partly_cloudy"]:
				return utc
	return _unix_utc8(2026, 6, 15, 15, 15)


func _find_pocket_slot(k: Node, iid: String) -> int:
	for si in range(int(k.pockets.capacity)):
		if String((k.pockets.get_slot(si) as Dictionary).get("id", "")) == iid:
			return si
	return -1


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

	# Setup Hero "麦麦" from "青草岛" with stylish outfit + harbor pass + shared bench + rod + gift apple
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
			print("HARBOR_QA_CABIN_PLAZA_RETRY res=%s" % str(cab_r))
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
		print("HARBOR_QA_CABIN_RES ok=%s pending=%s res=%s" % [str(cab_r.get("ok", false)), str(k.villagers.cabin_pending), str(cab_r)])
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
		print("HARBOR_QA_TENT_RES ok=%s pending=%s" % [str(ok_t), str(k.onboarding.tent_pending)])
	if not k.closet.bootstrapped:
		k.closet.bootstrap_from_recipe(k._get_player_base_recipe())
	k.closet.grant_garment("dress_whale", 4)
	k.closet.grant_garment("beret_clover", 0)
	k.closet.equip_garment("outfit", "dress_whale", 4)
	k.closet.equip_garment("hat", "beret_clover", 0)
	k._refresh_player_closet_appearance()

	k.session.commit_op("qa", "seed_harbor_showcase", func() -> Dictionary:
		k.wallet.add_miles(3000)
		k.pockets.add_item("tool_flimsy_rod", 1)
		k.pockets.add_item("furn_garden_bench", 1)
		k.pockets.add_item("fruit_apple", 2)
		return {"ok": true}
	)
	k._on_stop_redeem_miles("harbor_pass")

	# Anchor sunny golden-afternoon UTC+8 time BEFORE depart so Harbor sun, turquoise sea & shadows shine!
	var sunny_utc := _find_clear_sunny_harbor_utc()
	k.harbor_excursion.sim_utc_override = sunny_utc
	var dep: Dictionary = k.depart_to_harbor(true)
	if not bool(dep.get("ok", false)):
		push_error("[HARBOR_QA] depart_to_harbor failed: %s (cabin_pending=%s tent_pending=%s)" % [str(dep), str(k.villagers.cabin_pending), str(k.onboarding.tent_pending)])
		k.shutdown_kernel()
		await _wait_frames(2)
		quit(4)
		return

	# Wait for online connection & both real remote peers hydrated from /blob/:hash!
	await _wait_until(func() -> bool:
		if not k.harbor_net.is_connected_online():
			return false
		if k.harbor_peers.get_peer_count() < 2:
			return false
		var p1_ok := _peer1_fp.is_empty() or bool(k.harbor_peers.get_peer_state(_peer1_fp).get("is_custom_hydrated", false))
		var p2_ok := _peer2_fp.is_empty() or bool(k.harbor_peers.get_peer_state(_peer2_fp).get("is_custom_hydrated", false))
		return p1_ok and p2_ok
	, 15.0)
	k.harbor_excursion.sim_utc_override = sunny_utc
	k._apply_season_visuals()
	k._sync_isle_atmosphere(true)
	if game.has_method("set_solar_hour"):
		game.call("set_solar_hour", k.harbor_excursion.get_harbor_hour_float())
	k.ui_root.hud.clear_toast()
	await _wait_frames(10)

	var hmap: IsleTileMapScript = k.harbor_excursion.harbor_map
	var pier_w: Vector3 = hmap.cell_center_world(56, 77)
	var plaza_w: Vector3 = hmap.cell_center_world(56, 61)
	var frame_idx := 0

	# =========================================================================
	# SHOT 1 (Frames 0..99, 3.33s): Twin-Berth Wooden Pier -> Central Gathering Plaza
	#   - Top non-modal "海港 · 公共 1 线 · 3人" route capsule
	#   - Bottom compact spatial chat bar + expanded "身边对话条"
	#   - 3 real hydrated travelers strolling & exchanging crisp HUD speech bubbles
	# =========================================================================
	k.teleport_player_to_cell(Vector2i(56, 63))
	k.player_actor.apply_driven_motion(k.player_actor.current_anchor_pos, Vector2(0.0, 1.0), 0.0, 0.0)
	k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
	await _sync_stage("shot1_setup", {"hero_fp": String(k.harbor_identity.fp_id)})
	# Wait cleanly for any initial autosave badge / arrival toast to expire so top pill stays rock-steady centered!
	k.ui_root.hud.clear_toast()
	if k.ui_root.hud.get("_autosave_badge_timer") != null:
		k.ui_root.hud.set("_autosave_badge_timer", 0.0)
		k.ui_root.hud.set("_last_autosave_rect", Rect2())
		k.ui_root.hud.queue_redraw()
	k.ui_root.harbor_overlay._layout_sig = ""
	k.ui_root.harbor_overlay._compute_layout()
	k.ui_root.harbor_overlay.queue_redraw()
	await _wait_frames(12)

	# Frames 0..34: Smooth scenic pan from Twin-Berth Wooden Pier (Seaplane + Ferry) up promenade to Central Plaza
	k.camera_rig.set_zoom_target(1.12, true)
	k.camera_rig.set_peek_yaw_immediate(-4.0)
	for i in range(35):
		var u := float(i) / 34.0
		var su := u * u * (3.0 - 2.0 * u)
		var cam_p := pier_w.lerp(plaza_w + Vector3(0.0, 0.0, 1.6), su)
		k.camera_rig.snap_immediate(cam_p)
		k.camera_rig.set_zoom_target(lerpf(1.12, 0.96, su), true)
		k.camera_rig.set_peek_yaw_immediate(lerpf(-4.0, 2.0, su))
		if i == 24:
			await _sync_stage("shot1_chat_p1")
		await _capture_frame(frame_idx)
		frame_idx += 1

	# Frames 35..99: Plaza social moment with all 3 travelers + crisp HUD bubbles + expanded "身边对话条"!
	k.camera_rig.set_zoom_target(0.96, true)
	k.camera_rig.snap_immediate(plaza_w + Vector3(0.0, 0.0, 1.8))
	for i in range(65):
		var u := float(i) / 64.0
		k.camera_rig.set_peek_yaw_immediate(lerpf(2.0, -3.0, u))
		if i == 5:
			await _sync_stage("shot1_chat_p2")
		elif i == 16:
			k.harbor_player_say("海风真舒服呀，一起去松瀑钓台吧！", _peer1_fp)
		elif i == 22:
			k.ui_root.harbor_overlay.set_earshot_expanded(true)
			k.ui_root.harbor_overlay.queue_redraw()
		await _capture_frame(frame_idx)
		frame_idx += 1

	# =========================================================================
	# SHOT 2 (Frames 100..169, 2.33s): Lake Traveler Public Passport Card (Pine-Green Cover)
	#   - Live 3D voxel portrait (gently rotated to prove live 3D SubViewport!)
	#   - "近处听到的对话" + "对 Ta 说话" & "屏蔽此人" buttons
	# =========================================================================
	k.ui_root.harbor_overlay.set_earshot_expanded(false)
	k.ui_root.hud.clear_toast()
	k._dispatch_rimworld_action({"kind": "harbor_peer_card", "fp_id": _peer1_fp})
	await _wait_frames(12)
	var pm: Variant = k.ui_root.passport_modal
	if pm != null:
		var paud: Dictionary = pm.get_layout_audit()
		print("HARBOR_QA_PASSPORT_AUDIT overflow=%d overlaps=%d theme=%s remote=%s" % [
			int(paud.get("overflow", -1)),
			int(paud.get("internal_overlaps", -1)),
			String(pm.get_cover_theme().get("id", "")),
			str(pm.is_remote_peer_mode()),
		])
	for i in range(70):
		if pm != null and (i == 22 or i == 46):
			if pm.has_method("_step_portrait_angle"):
				pm.call("_step_portrait_angle", 1)
		await _capture_frame(frame_idx)
		frame_idx += 1
	k.ui_root.close_all_modals()
	await _wait_frames(6)

	# =========================================================================
	# SHOT 3 (Frames 170..269, 3.33s): NW Pine Waterfall Freshwater Pond Fishing Deck
	#   - Shared 2-seat bench placed by Hero at EMPTY deck cell (29, 37) (clear of built-in (26..27, 37)!)
	#   - Hero & Peer 1 co-sit together on Hero's shared placed bench!
	#   - Wrapped Harbor Gift Box Parcel dropped on wooden deck at (28, 36)!
	#   - Peer 2 casts fishing rod at (32, 35) into waterfall pond (32, 32) -> Hero joins side-by-side!
	# =========================================================================
	var deck_focus: Vector3 = hmap.cell_center_world(30, 34)
	k.teleport_player_to_cell(Vector2i(28, 35))
	k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
	var acre_nw := IsleTileMapScript.cell_to_acre(30, 35)
	k.terrain_chunks.set_active_window(acre_nw, 2, true)
	k.world_props.set_camera_view_acre(acre_nw, 2, true)
	k._refresh_fauna_and_water_anchors(acre_nw)
	k.camera_rig.set_zoom_target(0.98, true)
	k.camera_rig.snap_immediate(deck_focus + Vector3(0.2, 0.0, 1.2))
	await _wait_frames(4)

	# Place Hero's shared 2-seat garden bench on EMPTY deck cell (29, 37) [occupies 29..30, 37]
	var bench_slot := _find_pocket_slot(k, "furn_garden_bench")
	var placed_bench_uid := ""
	if bench_slot >= 0:
		var b_before: int = k.harbor_shared_items.get_placed_furniture_count()
		var bp_r: Dictionary = k.harbor_shared_items.place_furniture_from_pocket(bench_slot, Vector2i(28, 35), Vector2i(0, 1), Vector2i(29, 37), 0)
		print("HARBOR_QA_BENCH_PLACE res=%s" % str(bp_r))
		await _wait_until(func() -> bool: return k.harbor_shared_items.get_placed_furniture_count() > b_before, 6.0)
		for f_uid_k in k.harbor_shared_items._placed_furniture.keys():
			var rec: Dictionary = k.harbor_shared_items._placed_furniture[f_uid_k] as Dictionary
			if String(rec.get("item_id", "")) == "furn_garden_bench":
				placed_bench_uid = String(f_uid_k)
				break

	var apple_slot := _find_pocket_slot(k, "fruit_apple")
	if apple_slot >= 0:
		k.harbor_shared_items.drop_gift_from_pocket(apple_slot, Vector2i(28, 35), Vector2i(0, 1), Vector2i(28, 36))
		await _wait_until(func() -> bool: return not k.harbor_shared_items.get_ground_drops_copy().is_empty(), 5.0)

	# Ask Peer 1 to snap to deck & sit on Hero's shared bench slot 0, and Peer 2 to cast rod at (32, 35) into pond (32, 32)!
	await _sync_stage("shot3_deck_setup", {"bench_uid": placed_bench_uid})
	await _wait_until(func() -> bool:
		var p1_s: Dictionary = k.harbor_peers.get_peer_state(_peer1_fp)
		var p2_s: Dictionary = k.harbor_peers.get_peer_state(_peer2_fp)
		var p1_seated := not placed_bench_uid.is_empty() and String(p1_s.get("seat_uid", "")).begins_with("furn:%s:" % placed_bench_uid)
		var p2_casting := String(p2_s.get("fish_phase", "")) == "cast" and float(p2_s.get("cx", 99.0)) < 40.0
		return p1_seated and p2_casting
	, 8.0)
	print("HARBOR_QA_SHOT3_PEERS bench=%s p1=%s p2=%s" % [
		placed_bench_uid,
		str(k.harbor_peers.get_peer_state(_peer1_fp).get("seat_uid", "")),
		str(k.harbor_peers.get_peer_state(_peer2_fp).get("fish_phase", "")),
	])

	# Hero co-sits on slot 1 of the SAME shared bench right beside Peer 1!
	if not placed_bench_uid.is_empty():
		k._handle_outdoor_furniture_interact({
			"kind": "outdoor_sit",
			"pid": "hb_sh_%s" % placed_bench_uid,
			"item_id": "furn_garden_bench",
			"seat_hint": hmap.cell_center_world(30, 37),
		})
	await _wait_frames(10)
	k.ui_root.hud.clear_toast()
	if k.ui_root.hud.get("_autosave_badge_timer") != null:
		k.ui_root.hud.set("_autosave_badge_timer", 0.0)
		k.ui_root.hud.set("_last_autosave_rect", Rect2())
	k.camera_rig.set_zoom_target(0.98, true)
	k.camera_rig.snap_immediate(deck_focus + Vector3(0.2, 0.0, 1.2))
	k.camera_rig.set_peek_yaw_immediate(-5.0)

	# Frames 170..219: Hero & Peer 1 co-sitting on shared bench, wrapped gift parcel beside them, Peer 2 fishing in waterfall pond!
	for i in range(50):
		var u := float(i) / 49.0
		k.camera_rig.set_peek_yaw_immediate(lerpf(-5.0, 2.0, u))
		if i == 15:
			var w_p2 := IsleHarborPeersScript.grid_to_world(hmap, 32.0, 32.0)
			k.terrain_chunks.push_water_ripple(Vector2(w_p2.x, w_p2.z), 1.35)
		await _capture_frame(frame_idx)
		frame_idx += 1

	# Hero stands up, steps to pond edge (30, 35) right beside Peer 2 (32, 35), equips rod & casts side-by-side!
	k._stand_up_if_seated(true)
	k.teleport_player_to_cell(Vector2i(30, 35))
	k.player_actor.apply_driven_motion(k.player_actor.current_anchor_pos, Vector2(0.0, -1.0), 0.0, 0.0)
	var rod_slot := _find_pocket_slot(k, "tool_flimsy_rod")
	if rod_slot >= 0:
		k.pockets.equip_slot(rod_slot)
		k._sync_player_handheld_prop()
	k._sync_harbor_local_move(k.player_actor.current_anchor_pos, false)
	var hero_water_w: Vector3 = hmap.cell_center_world(30, 32)
	var dt_h: Dictionary = k.harbor_excursion.get_harbor_datetime()
	var cast_r: Dictionary = k.fishing.cast_rod(
		Vector2i(30, 35),
		Vector2i(0, -1),
		hmap,
		k.pockets,
		k.db,
		"north",
		int(dt_h.get("month", 6)),
		int(dt_h.get("hour", 15)),
		false,
		k.session.world_seed,
		Vector2i(30, 32),
		hero_water_w,
		k._get_rod_tip_world_pos(),
		true
	)
	if bool(cast_r.get("ok", false)):
		k.player_actor.set_fishing_motion_phase("casting", k.fishing.cast_bobber_pos)
		k.harbor_net.send_fish("cast", 30.0, 32.0)
		k.terrain_chunks.push_water_ripple(Vector2(hero_water_w.x, hero_water_w.z), 1.4)
	k.ui_root.hud.clear_toast()
	await _wait_frames(8)

	# Frames 220..269: Side-by-side fishing (Hero + Peer 2) while Peer 1 relaxes on shared bench beside gift box!
	for i in range(50):
		var u := float(i) / 49.0
		k.camera_rig.set_peek_yaw_immediate(lerpf(2.0, 7.0, u))
		if i == 14:
			await _sync_stage("shot3_peer2_hook")
		elif i == 30:
			await _sync_stage("shot3_peer2_catch")
		await _capture_frame(frame_idx)
		frame_idx += 1

	# Final overlay layout audit on live 1320x828 window
	var ov_audit: Array = k.ui_root.harbor_overlay.get_layout_audit()
	print("HARBOR_QA_DONE frames=%d overlay_violations=%s" % [_frames_saved, str(ov_audit)])
	k.shutdown_kernel()
	await _wait_frames(3)
	quit(0)
