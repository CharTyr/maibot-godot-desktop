extends SceneTree
## Headless live E2E driver for `valley/tools/verify_maibot_companion_e2e.py`.
## Connects real IsleMaiBotClient/IsleMaiBotCompanion to a local loopback mock MaiBot Host HTTP+WS
## server AND runs a real live IsleResidentGateway TCP server for bridge/MCP verification.
## NEVER captures real user screen, NEVER reads real user apps, NEVER touches user saves.

const MainScript = preload("res://scripts/main_valley_v3.gd")
const ClientScript = preload("res://scripts/isle/agents/isle_maibot_client.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

var _maibot_url: String = ""
var _gateway_port: int = 0
var _control_file: String = ""
var _temp_save_dir: String = ""
var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("[E2E_PASS] ", msg)
	else:
		_fail += 1
		push_error("[E2E_FAIL] " + msg)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--maibot-url="):
			_maibot_url = a.substr("--maibot-url=".length()).strip_edges()
		elif a.begins_with("--gateway-port="):
			_gateway_port = int(a.substr("--gateway-port=".length()))
		elif a.begins_with("--control-file="):
			_control_file = a.substr("--control-file=".length()).strip_edges()
	call_deferred("_run")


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


func _wait_until(pred: Callable, timeout_s: float = 6.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await process_frame
	return bool(pred.call())


func _make_synthetic_screen_ack() -> Dictionary:
	# 2x2 synthetic warm-cream PNG (NEVER captures real user screen!)
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color("#FBF9F0"))
	var png := img.save_png_to_buffer()
	return {
		"result": {
			"mime": "image/png",
			"base64": Marshalls.raw_to_base64(png),
			"width": 2,
			"height": 2,
			"screen_width": 1280,
			"screen_height": 720,
		}
	}


func _make_synthetic_apps_ack() -> Dictionary:
	return {
		"result": {
			"items": [
				{"process": "SyntheticEditor", "title": "Mock Workspace"},
				{"process": "MaiValleyTest", "title": "Isolated Harness"},
			]
		}
	}


func _run() -> void:
	if _maibot_url.is_empty() or _gateway_port <= 0 or _control_file.is_empty():
		push_error("[E2E_FAIL] Missing required args --maibot-url, --gateway-port, --control-file")
		quit(2)
		return

	_temp_save_dir = OS.get_temp_dir().path_join("maivalley_maibot_e2e_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_temp_save_dir)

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
			"--resident-port=%d" % _gateway_port,
		]),
		_temp_save_dir
	)
	_assert(bool(boot_res.get("ok", false)), "Booted isolated live-gateway IsleKernel")
	var k: Node = game.isle_kernel
	await process_frame

	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("麦麦", "clover", "north", 0)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	if k.onboarding.tent_pending:
		var base_c: Vector2i = k.get_player_cell()
		for r in range(1, 28):
			var pitched := false
			for dx in range(-r, r + 1):
				var cand := base_c + Vector2i(dx, -r)
				if IsleOnboardingScript.can_pitch_tent_at(k.tile_map, cand.x, cand.y):
					k._do_pitch_tent(cand)
					pitched = true
					break
			if pitched:
				break
	k.teleport_player_to_cell(k._get_initial_spawn_cell())
	k.pockets.add_item("tool_flimsy_rod", 1)
	k.pockets.add_item("fruit_apple", 2)
	await process_frame

	var tok_res: Dictionary = k.resident_gateway.issue_credential("clover")
	var gw_token: String = String(tok_res.get("token", ""))
	_assert(bool(tok_res.get("ok", false)) and not gw_token.is_empty(), "Issued live gateway Agent token for clover")
	var comp_tok_res: Dictionary = k.resident_gateway.issue_companion_credential("clover")
	var comp_token: String = String(comp_tok_res.get("token", ""))
	_assert(bool(comp_tok_res.get("ok", false)) and comp_token.begins_with("mvc_"), "Issued live companion-scoped mvc_ token for clover")

	var comp: Variant = k.maibot_companion
	comp.capture_provider = Callable(self, "_make_synthetic_screen_ack")
	comp.applications_provider = Callable(self, "_make_synthetic_apps_ack")
	comp.platform_caps_override = {
		"platform": "macOS",
		"screen_capture_supported": true,
		"applications_supported": true,
		"screen_capture_note": "合成测试截屏",
		"applications_note": "合成测试应用",
	}

	# --- PART A: Live MaiBot Host HTTP + Remote Desktop Pet WS v1 Protocol ---
	var login_state := {"ok": false, "done": false}
	comp.login_finished.connect(func(ok: bool, _err: String) -> void:
		login_state["ok"] = ok
		login_state["done"] = true
	)
	var lres: Dictionary = comp.login(_maibot_url, "mock-secret-pass")
	_assert(bool(lres.get("ok", false)), "Started HTTP login against local mock MaiBot Host")
	_assert(await _wait_until(func() -> bool: return bool(login_state["done"]), 5.0) and bool(login_state["ok"]), "HTTP auth/check -> auth/verify cookie -> host/bots succeeded")
	_assert(comp.signed_in and comp.bots.size() >= 1 and comp.can_connect(), "Bot list populated and running bot selected")
	_assert(comp.client.has_session_cookie(), "Session cookie held in memory only")

	# Verify password & cookie NOT written to disk
	var prof_path: String = comp._storage_read_path_for("clover")
	if FileAccess.file_exists(prof_path):
		var disk_txt := FileAccess.get_file_as_string(prof_path)
		_assert(disk_txt.find("mock-secret-pass") < 0 and disk_txt.find("maibot_host_session") < 0, "Zero password or cookie on disk")

	# Connect Remote Desktop Pet WS v1
	var cres: Dictionary = comp.connect_companion()
	_assert(bool(cres.get("ok", false)), "Started Remote Desktop Pet WS handshake")
	_assert(await _wait_until(func() -> bool: return comp.is_ready(), 5.0), "WS hello -> ready succeeded")
	# Wait for initial history sync (should strip [山谷实况] header from mock history user message!)
	_assert(await _wait_until(func() -> bool: return comp.get_messages().size() >= 1, 4.0), "Received initial WS history sync")
	var hist0: String = String(comp.get_messages()[0].get("text", ""))
	_assert(hist0 == "早安麦麦", "Displayed history stripped [山谷实况] wire prefix cleanly (got '%s')" % hist0)

	# Send live user chat message with real island facts attached
	var prev_n: int = comp.get_messages().size()
	var sres: Dictionary = comp.send_user_message("你在干嘛呀")
	_assert(bool(sres.get("ok", false)), "Sent HTTP chat request with X-Desktop-Pet-Connection")
	_assert(await _wait_until(func() -> bool:
		var ms: Array = comp.get_messages()
		return ms.size() >= prev_n + 2 and String(ms[ms.size() - 1].get("who", "")) == "bot"
	, 5.0), "Received thinking + reply over WS and updated conversation")
	var last_bot_txt: String = String(comp.get_messages()[comp.get_messages().size() - 1].get("text", ""))
	_assert(last_bot_txt.find("收到实况") >= 0, "Mock server confirmed receipt of [山谷实况] island facts")

	# Enter Desktop Pet Mode -> open chat drawer -> same session -> trigger click event
	k.desktop_pet_mode.allow_headless_sim_for_test = true
	k.enter_desktop_pet_mode()
	k.desktop_pet_mode.open_chat_drawer()
	await process_frame
	_assert(int(k.desktop_pet_mode.get_debug_snapshot().get("companion_message_count", 0)) == comp.get_messages().size(), "Desktop pet chat drawer shares live conversation 1:1")
	k.desktop_pet_mode.trigger_desktop_click_feedback()
	# Wait a few frames for WS outbound click + mock server unauthorized screen/app probes
	for _i in range(25):
		await process_frame

	# Enable explicit desktop perception (synthetic providers!) -> WS reconnects with screen_read=true
	var scr_en: Dictionary = comp.set_desktop_screen_read(true)
	var app_en: Dictionary = comp.set_desktop_app_read(true)
	_assert(bool(scr_en.get("ok", false)) and bool(app_en.get("ok", false)), "Authorized synthetic desktop perception")
	_assert(await _wait_until(func() -> bool: return comp.is_ready(), 5.0), "WS reconnected cleanly after screen_read authorization")

	# With confirm_before_desktop_send=true (default), probe_auth_scr pauses for preview confirmation!
	_assert(await _wait_until(func() -> bool: return comp.has_pending_desktop_confirm(), 5.0), "Authorized capture_screen paused for pre-send preview confirmation")
	var pet_cf: Dictionary = k.desktop_pet_mode.get_debug_snapshot()
	_assert(bool(pet_cf.get("desktop_confirm_open", false)) and (pet_cf.get("confirm_rect", Rect2()) as Rect2).has_area(), "Desktop Pet Mode opened preview confirmation card")
	var appr_res: Dictionary = comp.approve_pending_desktop_confirm()
	_assert(bool(appr_res.get("ok", false)), "Approved first synthetic screen capture confirmation")

	# Mock server sends second probe_reject_scr -> reject it over live WS!
	_assert(await _wait_until(func() -> bool: return comp.has_pending_desktop_confirm(), 5.0), "Second capture_screen probe paused for confirmation")
	var rej_res: Dictionary = comp.reject_pending_desktop_confirm("用户取消了本次截屏")
	_assert(bool(rej_res.get("ok", false)), "Rejected second synthetic screen capture confirmation")

	# Proactively share running apps (synthetic!) -> confirm -> sends [桌面应用] header over live HTTP chat
	var pre_app_msgs: int = comp.get_messages().size()
	var app_sh: Dictionary = comp.trigger_apps_share()
	_assert(bool(app_sh.get("ok", false)) and bool(app_sh.get("pending_confirm", false)), "Active app share entered preview confirmation")
	var app_ok: Dictionary = comp.approve_pending_desktop_confirm()
	_assert(bool(app_ok.get("ok", false)), "Approved active running-apps share")
	_assert(await _wait_until(func() -> bool:
		var ms2: Array = comp.get_messages()
		return ms2.size() >= pre_app_msgs + 2 and String(ms2[ms2.size() - 1].get("who", "")) == "bot"
	, 5.0), "Live HTTP chat delivered [桌面应用] share and received reply")
	for _i in range(10):
		await process_frame

	# Revoke desktop perception -> WS reconnects with screen_read=false
	comp.revoke_all_desktop_permissions()
	_assert(await _wait_until(func() -> bool: return comp.is_ready(), 5.0), "WS reconnected cleanly after desktop permission revocation")
	for _i in range(20):
		await process_frame

	k.exit_desktop_pet_mode(true)
	await process_frame

	# Signal Python harness that Part A is ready for disconnect/reconnect/4001 tests & Part B live gateway tests!
	print("E2E_READY " + JSON.stringify({
		"gateway_port": _gateway_port,
		"token": gw_token,
		"companion_token": comp_token,
		"pass": _pass,
		"fail": _fail,
	}))

	# Poll control file while continuing to process network & gateway frames
	var last_seq := 0
	var deadline_all := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline_all:
		await process_frame
		if FileAccess.file_exists(_control_file):
			var raw_c := FileAccess.get_file_as_string(_control_file)
			var parsed_c: Variant = JSON.parse_string(raw_c)
			if parsed_c is Dictionary:
				var cd := parsed_c as Dictionary
				var seq := int(cd.get("seq", 0))
				if seq > last_seq:
					last_seq = seq
					var op := String(cd.get("op", ""))
					if op == "set_allow_actions":
						comp.set_allow_game_actions(bool(cd.get("value", false)))
						Engine.time_scale = 4.0
						print("E2E_ACK " + JSON.stringify({"seq": seq, "op": op, "allow_game_actions": comp.allow_game_actions}))
					elif op == "set_allow_observe":
						comp.set_share_game_facts(bool(cd.get("value", false)))
						print("E2E_ACK " + JSON.stringify({"seq": seq, "op": op, "allow_observe": comp.share_game_facts}))
					elif op == "wait_cast":
						var finished := await _wait_until(func() -> bool: return not k.hero_life.angling, 9.0)
						var result: Dictionary = {}
						for outcome in k.hero_life.status().recent:
							if outcome.get("action_id") == cd.get("action_id"):
								result = outcome
						print("E2E_ACK " + JSON.stringify({"seq": seq, "op": op, "finished": finished, "result": result}))
					elif op == "meet_partner":
						# Hold the partner at the cabin while the hero approaches on foot.
						k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 45.0)
						k.autonomy.claim("starter_uchi", "agent", "test_host")
						print("E2E_ACK " + JSON.stringify({"seq": seq, "op": op}))
					elif op == "record_moment":
						var connected: bool = comp.has_live_agent_connection()
						var before: int = comp.get_messages().size()
						comp._emit_proactive_moment({"entry_id": int(cd["entry_id"]), "kind": "fish", "text": "测试鱼获"})
						print("E2E_ACK " + JSON.stringify({
							"seq": seq, "op": op, "connected": connected,
							"added": comp.get_messages().size() - before,
						}))
					elif op == "wait_ready":
						var prev_cid := String(cd.get("prev_conn_id", ""))
						var ok_r := await _wait_until(func() -> bool:
							return comp.is_ready() and (prev_cid.is_empty() or comp.client.connection_id != prev_cid)
						, 8.0)
						print("E2E_ACK " + JSON.stringify({"seq": seq, "op": op, "ready": ok_r, "state": comp.client.state, "conn_id": comp.client.connection_id}))
					elif op == "wait_login_required":
						var ok_lr := await _wait_until(func() -> bool: return comp.client.state == ClientScript.ConnState.LOGIN_REQUIRED and not comp.signed_in, 5.0)
						print("E2E_ACK " + JSON.stringify({"seq": seq, "op": op, "login_required": ok_lr, "has_cookie": comp.client.has_session_cookie()}))
					elif op == "status":
						print("E2E_ACK " + JSON.stringify({
							"seq": seq,
							"op": op,
							"hero_local": k.hero_life.local(k),
							"clover_online": k.resident_gateway.is_resident_ai_online("clover"),
							"allow_game_actions": comp.allow_game_actions,
						}))
					elif op == "quit":
						break

	k.shutdown_kernel()
	await process_frame
	_cleanup_temp_dir(_temp_save_dir)
	print("E2E_DRIVER_DONE pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
