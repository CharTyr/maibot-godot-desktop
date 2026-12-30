extends SceneTree
## Headless regression suite for MaiBot Companion (Stages 1-3):
## 1. Identity & save-slot isolation + zero password/cookie persistence + desktop caps default OFF.
## 2. Game-fact context injection & clean display stripping + non-blocking hero_life during island chat.
## 3. Gateway read-only auth (acquire_lease=false) vs. permission-gated short-lived companion lease,
##    other-Agent lease_held respect, and immediate lease drop on revocation.
## 4. Seamless Island <-> Desktop Pet Mode conversation continuity, right-click chat drawer,
##    Escape order, click/touch throttle, low-intrusion proactive island moments & desktop perception gates.
## 5. Tri-res UI layout audits (1320x828, 800x500, 540x360) for Settings Tab 0/1, Companion Chat,
##    NookPhone & HUD zero-clutter contract.

const MainScript = preload("res://scripts/main_valley_v3.gd")
const ContextScript = preload("res://scripts/isle/agents/isle_maibot_context.gd")
const ClientScript = preload("res://scripts/isle/agents/isle_maibot_client.gd")
const DesktopCapsScript = preload("res://scripts/valley_desktop_caps.gd")
const IsleNookPhoneScript = preload("res://scripts/isle/ui/isle_nook_phone.gd")


class FakeReadyClient extends ClientScript:
	var sent_acks: Array[Dictionary] = []
	var screen_read_requests: int = 0

	func is_ready() -> bool:
		return state == ConnState.READY and not connection_id.is_empty()

	func send_ack(cmd_id: String, result: Variant = null, error_text: String = "") -> bool:
		sent_acks.append({"id": cmd_id, "result": result, "error": error_text})
		return true

	func request_screen_read() -> bool:
		screen_read_requests += 1
		return true


class CountedCompanion extends IsleMaiBotCompanion:
	var reads := 0

	func get_messages() -> Array[Dictionary]:
		reads += 1
		return super.get_messages()


class SessionCompanion extends IsleMaiBotCompanion:
	var test_dir := ""
	var fail_replace := false

	func _storage_path_for(rid: String) -> String:
		return test_dir.path_join("session_%s.json" % rid)

	func _storage_read_path_for(rid: String) -> String:
		return _storage_path_for(rid)

	func _replace_profile_file(tmp: String, path: String) -> Error:
		if fail_replace:
			return ERR_FILE_CANT_WRITE
		return super._replace_profile_file(tmp, path)


class ChatKernel extends Node:
	var maibot_companion := CountedCompanion.new()


var _pass: int = 0
var _fail: int = 0
var _temp_save_dir: String = ""


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("[PASS] ", msg)
	else:
		_fail += 1
		push_error("[FAIL] " + msg)


func _initialize() -> void:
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


func _boot_checked_in_kernel(game: Control, slot_id: String, hero_name: String) -> Node:
	var boot_res: Dictionary = game.boot_isle_kernel(
		PackedStringArray([
			"--isle",
			"--isle-slot=%s" % slot_id,
			"--isle-seed=20261224",
			"--no-startup-save-select",
			"--no-resident-gateway",
		]),
		_temp_save_dir
	)
	_assert(bool(boot_res.get("ok", false)), "Booted isolated IsleKernel on %s" % slot_id)
	var k: Node = game.isle_kernel
	await process_frame
	if k.onboarding.phase == "checkin":
		k.ui_root.onboarding_ui.chosen_lake = false
		k._on_checkin_completed(hero_name, "clover", "north", 0)
		k.ui_root.dialogue.close_dialogue()
		if k.villagers.cabin_pending:
			k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		k.teleport_player_to_cell(k._get_initial_spawn_cell())
		await process_frame
	return k


func _test_chat_layout() -> void:
	var host := ChatKernel.new()
	var comp := host.maibot_companion
	var cm := IsleCompanionChatModal.new()
	cm.setup(comp)
	var pet := IsleDesktopPetMode.new()
	pet.kernel = host
	pet._bind_companion_signals()
	var font := cm.M.get_body_font()
	cm._log_rect = Rect2(0, 0, 480, 220)
	pet._chat_log_rect_ui = Rect2(0, 0, 260, 220)
	for i in range(160):
		comp._messages.append({"id": str(i), "who": "bot", "text": "在岛上种花散步，看看天气。".repeat(8) + str(i)})
	comp.messages_changed.emit()
	var modal := cm._compute_log_layout(false)
	var drawer := pet._compute_chat_blocks_and_scroll(font)
	_assert(cm._scrollbar.thumb_rect.has_area() and pet._chat_sb_thumb_ui.has_area(), "C2.1 Both chat surfaces scroll through 160 messages")
	var bottom_y := float(modal.blocks.back().y)
	var pet_bottom_y := float(drawer.blocks.back().y)
	cm._stick_to_bottom = false
	pet._chat_stick_to_bottom = false
	for i in range(12):
		cm._scroll_offset = 28.0 * i
		pet._chat_scroll_offset = 26.0 * i
		modal = cm._compute_log_layout(false)
		drawer = pet._compute_chat_blocks_and_scroll(font)
	_assert(
		comp.reads == 2 and modal.blocks.size() < 10 and drawer.blocks.size() < 10
		and modal.blocks.back().y < bottom_y and drawer.blocks.back().y < pet_bottom_y,
		"C2.2 Scrolling only selects visible bubbles and reuses both history snapshots"
	)
	cm._log_rect.size.y = 140
	pet._chat_log_rect_ui.size.y = 100
	cm._compute_log_layout(false)
	pet._compute_chat_blocks_and_scroll(font)
	_assert(comp.reads == 2, "C2.3 Height changes preserve line wrapping")
	cm._log_rect.size.x = 320
	pet._chat_log_rect_ui.size.x = 220
	cm._compute_log_layout(false)
	pet._compute_chat_blocks_and_scroll(font)
	_assert(comp.reads == 4, "C2.4 Width changes recompute both layouts")
	comp._messages.assign([{"id": "long", "who": "moment", "text": "长消息".repeat(500)}])
	comp.messages_changed.emit()
	modal = cm._compute_log_layout(true)
	drawer = pet._compute_chat_blocks_and_scroll(font)
	_assert(comp.reads == 6 and modal.blocks[0].has_cta, "C2.5 New content refreshes chat and moment actions")
	for surface in [cm._log_layout, pet._chat_layout]:
		var view := Rect2(0, 0, 200, 80)
		var mid := float(surface.total_height) * 0.5
		var first: Dictionary = surface.visible_blocks(mid, view.size.y)[0]
		var count: int = first.lines.size()
		var visible: Vector2i = surface.visible_lines(5.0 - mid, count, view)
		_assert(
			first.h > view.size.y and 0 < visible.x and visible.x < visible.y and visible.y < count
			and surface.visible_lines(5.0, count, view).x == 0
			and surface.visible_lines(5.0 - (surface.total_height - view.size.y), count, view).y == count,
			"C2.6 Oversized bubble has readable first, middle and last lines"
		)
	comp.is_thinking = true
	comp.activity_caption = "正在思考"
	pet._chat_stick_to_bottom = true
	drawer = pet._compute_chat_blocks_and_scroll(font)
	_assert(drawer.blocks.back().who == "thinking" and comp.reads == 6, "C2.7 Activity updates do not rewrap messages")
	modal = cm._compute_log_layout(false)
	pet._compute_chat_blocks_and_scroll(font.duplicate())
	_assert(not modal.blocks[0].has_cta and comp.reads == 8, "C2.8 Connection and font changes refresh layout")
	cm.free()
	pet.free()
	comp.free()
	host.free()


func _test_long_session() -> void:
	var comp := SessionCompanion.new()
	comp.test_dir = _temp_save_dir
	var cli := FakeReadyClient.new()
	comp.client = cli
	cli.state = ClientScript.ConnState.READY
	cli.connection_id = "session_1"
	var notifications := [0]
	comp.preview_changed.connect(func(_text: String) -> void: notifications[0] += 1)
	var history: Array[Dictionary] = []
	var parts := [{"kind": "text", "text": "合成消息"}]
	for i in range(10000):
		var mid := "row_%d" % i
		comp._on_client_command_received({"id": str(i), "type": "reply", "message_id": mid, "parts": parts})
		history.append({"id": mid, "who": "bot", "parts": parts})
	comp.tick(0.0)
	var file := comp._storage_read_path_for("clover")
	var disk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	_assert(
		comp._messages.size() == 160 and comp._seen_message_ids.size() == 320
		and comp._profile_write_count == 1 and disk.messages.size() == 160
		and disk.messages.front().id == "row_9840" and disk.messages.back().id == "row_9999",
		"C3.1 One tick with 10,000 replies writes only the latest 160 once and indexes 320 IDs"
	)
	cli.state = ClientScript.ConnState.RECONNECTING
	comp._on_client_state_changed(cli.state, "test")
	cli.connection_id = "session_2"
	cli.state = ClientScript.ConnState.READY
	comp._on_client_state_changed(cli.state, "")
	comp._on_client_command_received({"id": "replay", "type": "history", "items": history})
	for mid in ["row_9800", "row_9999"]:
		comp._on_client_command_received({"id": "dup_" + mid, "type": "reply", "message_id": mid, "parts": parts})
	comp.tick(0.0)
	_assert(
		notifications[0] == 10000 and comp.unread_count == 10000 and cli.sent_acks.size() == 10003
		and comp._profile_write_count == 1 and comp._seen_message_ids.size() == 320,
		"C3.2 Reconnect history and replays from either page are acknowledged without another preview or write"
	)
	var tail := {"id": "row_10000", "who": "bot", "parts": parts}
	comp._merge_history_command({"items": [history.back(), tail, tail]})
	comp.tick(0.0)
	_assert(
		comp._profile_write_count == 2 and comp._messages.size() == 160
		and comp._messages[158].id == "row_9999" and comp._messages[159].id == tail.id,
		"C3.3 Overlapping history adds a new tail once and in order"
	)
	var saved := FileAccess.get_file_as_bytes(file)
	comp.fail_replace = true
	comp._on_client_command_received({"id": "failed", "type": "notice", "message_id": "failure", "parts": parts})
	comp.tick(0.0)
	_assert(
		comp._profile_write_count == 2 and comp.last_error.contains("保存对话失败")
		and FileAccess.get_file_as_bytes(file) == saved,
		"C3.4 A failed replacement reports the error and retains every byte of the committed profile"
	)
	comp.fail_replace = false
	comp.set_bound_resident("starter_uchi")
	_assert(comp._seen_message_ids.is_empty() and comp._evicted_message_ids.is_empty(), "C3.5 Switching residents resets the replay window")
	comp.set_bound_resident("clover")
	_assert(comp._messages.back().id == "failure" and comp._seen_message_ids.size() == 160, "C3.6 Resident switch retries persistence and restores the correct history")
	var newer := int(Time.get_unix_time_from_system()) + 60
	comp._merge_history_command({"items": [{"id": "later", "timestamp": newer, "parts": parts}]})
	_assert(comp._messages.back().id == "later" and comp._messages.size() == 160, "C3.7 A disjoint newer page survives a full local cache")
	comp.shutdown()
	comp._load_resident_profile("clover")
	_assert(comp._messages.back().id == "later", "C3.8 Shutdown persists the outstanding history before the next tick")
	comp.free()


func _run() -> void:
	_test_chat_layout()
	_temp_save_dir = OS.get_temp_dir().path_join("maivalley_maibot_check_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_temp_save_dir)
	_test_long_session()

	var game: Control = MainScript.new()
	game.name = "MainValleyV3"
	root.add_child(game)
	await process_frame

	var k: Node = await _boot_checked_in_kernel(game, "slot_1", "麦麦")
	var comp: Variant = k.maibot_companion
	_assert(comp != null, "1.1 IsleKernel mounted IsleMaiBotCompanion")
	_assert(comp.bound_resident_id == "clover", "1.2 Default bound resident is clover")
	_assert(not comp.allow_game_actions, "1.3 Game actions authorization defaults to OFF")
	_assert(not comp.desktop_screen_read and not comp.desktop_app_read, "1.4 Desktop screen & app perception strictly default to OFF")

	# 2. Identity & slot isolation + zero secret persistence
	var fake_bot_1 := "11111111111111111111111111111111"
	var fake_bot_2 := "22222222222222222222222222222222"
	comp.select_bot(fake_bot_1)
	comp._messages.append({"id": "m_clover_1", "who": "bot", "text": "麦麦专属对话", "timestamp_unix": 1700000001, "pending": false})
	comp._seen_message_ids["m_clover_1"] = true
	comp.set_allow_game_actions(true)
	comp._save_resident_profile()

	var clover_file: String = comp._storage_read_path_for("clover")
	_assert(FileAccess.file_exists(clover_file), "1.5 Clover companion profile persisted inside slot_1 dir")
	var raw_clover := FileAccess.get_file_as_string(clover_file)
	_assert(raw_clover.find("cookie") < 0 and raw_clover.find("password") < 0, "1.6 Companion file never persists passwords or cookies")
	var parsed_clover: Dictionary = JSON.parse_string(raw_clover) as Dictionary
	var saved_perms: Dictionary = parsed_clover.get("permissions", {}) as Dictionary
	_assert(not bool(saved_perms.get("desktop_screen_read", true)) and not bool(saved_perms.get("desktop_app_read", true)), "1.7 Persisted profile keeps desktop screen/app OFF")

	# Switch identity to starter_uchi -> completely isolated
	comp.login(comp.host_address, "test-only")
	comp.set_bound_resident("starter_uchi")
	_assert(comp.client._http_tasks.is_empty() and not comp.logging_in, "Switching residents cancels pending login requests")
	_assert(not k.resident_gateway.is_companion_action_allowed("clover") and not k.resident_gateway.is_companion_observe_allowed("clover"), "Inactive resident is no longer shared with the companion")
	_assert(comp.bound_resident_id == "starter_uchi", "1.8 Switched bound resident to starter_uchi")
	_assert(comp.get_messages().is_empty(), "1.9 Partner resident does NOT see clover messages")
	_assert(not comp.allow_game_actions, "1.10 Partner resident starts with its own default permissions")
	comp.select_bot(fake_bot_2)
	comp._messages.append({"id": "m_partner_1", "who": "bot", "text": "搭档专属对话", "timestamp_unix": 1700000002, "pending": false})
	comp._save_resident_profile()

	# Switch back to clover -> restores clover history & bot
	comp.set_bound_resident("clover")
	_assert(comp.selected_bot_id == fake_bot_1, "1.11 Switching back restores clover selected bot")
	_assert(comp.get_messages().size() == 1 and String(comp.get_messages()[0].get("text", "")) == "麦麦专属对话", "1.12 Switching back restores clover isolated history")

	# 3. Context snapshot & header stripping + non-blocking hero_life during island chat
	var snap: Dictionary = ContextScript.build_snapshot(k, "clover")
	_assert(String(snap.get("resident_name", "")) == "麦麦" and not String(snap.get("time", "")).is_empty(), "2.1 Context snapshot reads real resident name and time")
	var wire := ContextScript.attach_context_to_wire_text("今天收获怎样？", snap)
	_assert(wire.begins_with("[山谷实况]") and wire.ends_with("今天收获怎样？"), "2.2 Wire text includes compact [山谷实况] fact header")
	_assert(ContextScript.strip_context_from_display_text(wire) == "今天收获怎样？", "2.3 Display stripper removes [山谷实况] cleanly")
	var app_hdr := ContextScript.format_desktop_apps_header("Code「MaiValley」、QQ", 42)
	var wire_both := ContextScript.attach_context_to_wire_text("看看我在用什么", snap, PackedStringArray([app_hdr]))
	_assert(wire_both.find("[桌面应用]") > 0 and ContextScript.strip_context_from_display_text(wire_both) == "看看我在用什么", "2.3b Display stripper removes both [山谷实况] and [桌面应用] headers cleanly")

	# Open island chat modal -> world input blocked, hero_life NOT blocked!
	k.ui_root.open_companion_chat()
	await process_frame
	_assert(k.ui_root.is_modal_open("companion_chat_modal"), "2.4 Island companion chat modal opens cleanly")
	_assert(k.ui_root.is_input_blocked(), "2.5 Island companion chat blocks world click-through")
	_assert(not k.ui_root.is_autonomy_blocked(), "2.6 Island companion chat does NOT block autonomy")
	_assert(not k.hero_life.blocked(k), "2.7 hero_life continues unblocked while chatting on the island")
	k.ui_root.companion_chat_modal.close_modal()
	await process_frame

	# 4. Gateway read-only auth vs. permission-gated companion lease & other-Agent respect
	var gw: Variant = k.resident_gateway
	var tok_res: Dictionary = gw.issue_credential("clover")
	var tok: String = String(tok_res.get("token", ""))
	_assert(bool(tok_res.get("ok", false)) and not tok.is_empty(), "3.1 Issued real gateway token for clover")

	comp.set_allow_game_actions(false)
	var ro_ctx: Dictionary = {"id": 9001}
	var ro_auth: Dictionary = gw.dispatch_in_process(ro_ctx, "session.authenticate", {
		"token": tok, "char_id": "clover", "acquire_lease": false, "client_kind": "maibot_companion",
	})
	_assert(bool(ro_auth.get("ok", false)) and String(ro_auth.get("lease_id", "")).is_empty() and bool(ro_auth.get("read_only_session", false)), "3.2 Read-only auth succeeds with empty lease_id")
	_assert(not gw.is_resident_ai_online("clover"), "3.3 Read-only companion auth NEVER marks resident leased/online")
	_assert(k.hero_life.local(k), "3.4 Read-only companion auth keeps hero_life strictly in local autonomous control")
	var ro_obs: Dictionary = gw.dispatch_in_process(ro_ctx, "self.observe", {})
	_assert(bool(ro_obs.get("ok", false)) and ro_obs.has("isle"), "3.5 Read-only companion can call self.observe")
	var ro_scene: Dictionary = (ro_obs.get("isle", {}) as Dictionary).get("scene", {}) as Dictionary
	_assert(ro_scene.get("activity") is Dictionary and (ro_scene.get("activity") as Dictionary).has("current") and ro_scene.get("activity_label") is String, "3.5b observe.isle.scene preserves structured activity Dict and exposes activity_label String")
	var ro_act: Dictionary = gw.dispatch_in_process(ro_ctx, "action.submit", {"request_id": "ro_try", "epoch": gw.get_world_epoch(), "lease_id": "", "verb": "react", "args": {"reaction": "wave"}})
	_assert(not bool(ro_act.get("ok", false)), "3.6 Read-only companion is blocked from action.submit")

	var ro_ack: Dictionary = gw.dispatch_in_process(ro_ctx, "events.ack", {"cursor": 0})
	_assert(not ro_ack.get("ok", false), "Read-only connections cannot acknowledge events for the resident")
	comp.set_share_game_facts(false)
	for method in ["self.observe", "events.read", "self.activity", "chat.history", "journal.personal"]:
		var blocked: Dictionary = gw.dispatch_in_process(ro_ctx, method, {})
		_assert(blocked.get("reason") == "companion_observe_not_authorized", "Revocation blocks existing connection: " + method)
	comp.set_share_game_facts(true)

	# Companion action auth rejected while allow_game_actions == false
	var act_ctx: Dictionary = {"id": 9002}
	var denied_auth: Dictionary = gw.dispatch_in_process(act_ctx, "session.authenticate", {
		"token": tok, "char_id": "clover", "acquire_lease": true, "client_kind": "maibot_companion", "lease_ttl_ms": 15000,
	})
	_assert(not bool(denied_auth.get("ok", true)) and String(denied_auth.get("reason", "")) == "companion_action_not_authorized", "3.7 Gateway blocks companion lease when allow_game_actions is OFF")

	# External Agent acquires lease -> read-only companion STILL works, companion action respects lease_held (no takeover!)
	var ext_ctx: Dictionary = {"id": 9003}
	var ext_auth: Dictionary = gw.dispatch_in_process(ext_ctx, "session.authenticate", {"token": tok, "char_id": "clover", "acquire_lease": true, "client_kind": "agent", "lease_ttl_ms": 30000})
	_assert(bool(ext_auth.get("ok", false)), "3.8 Regular external Agent acquires clover lease")
	comp.set_allow_game_actions(true)
	var held_try: Dictionary = gw.dispatch_in_process(act_ctx, "session.authenticate", {
		"token": tok, "char_id": "clover", "acquire_lease": true, "takeover": true, "client_kind": "maibot_companion", "lease_ttl_ms": 15000,
	})
	_assert(not bool(held_try.get("ok", true)) and String(held_try.get("reason", "")) == "lease_held", "3.9 Companion NEVER hijacks another Agent's lease even with takeover=true")
	var ro_while_ext: Dictionary = gw.dispatch_in_process(ro_ctx, "self.observe", {})
	_assert(bool(ro_while_ext.get("ok", false)), "3.10 Read-only observe succeeds while another Agent holds lease")

	# Release external Agent -> companion acquires bounded lease (<=30s), revoking permission immediately drops it!
	gw.dispatch_in_process(ext_ctx, "session.release", {"lease_id": String(ext_auth["lease_id"]), "reason": "done"})
	var ok_comp_auth: Dictionary = gw.dispatch_in_process(act_ctx, "session.authenticate", {
		"token": tok, "char_id": "clover", "acquire_lease": true, "client_kind": "maibot_companion", "lease_ttl_ms": 999999,
	})
	_assert(bool(ok_comp_auth.get("ok", false)) and int(ok_comp_auth.get("lease_ttl_ms", 0)) <= 30000, "3.11 Companion lease succeeds when authorized and clamps TTL <= 30s")
	comp.set_allow_game_actions(false)
	_assert(not gw.is_resident_ai_online("clover"), "3.12 Revoking allow_game_actions immediately drops active companion lease")

	# 3.13-3.19 Dedicated companion-scoped credential (mvc_...), anti-escalation, non-clobbering & live socket revocation
	var agent_gen_before: int = int(gw.get_credential_gen("clover"))
	_assert(bool(gw.save_local_token_fallback("clover", tok)), "3.13a Saved standalone Agent fallback token")
	var comp_tok_res: Dictionary = gw.issue_companion_credential("clover")
	var comp_tok: String = String(comp_tok_res.get("token", ""))
	_assert(bool(comp_tok_res.get("ok", false)) and comp_tok.begins_with("mvc_"), "3.13b issue_companion_credential issues mvc_ companion-scoped token")
	_assert(int(gw.get_credential_gen("clover")) == agent_gen_before and gw.has_credential("clover") and gw.has_companion_credential("clover"), "3.13c Issuing mvc_ companion token does NOT rotate or clobber standalone Agent mvr_ token")
	_assert(bool(gw.save_local_companion_token_fallback("clover", comp_tok)), "3.13d Saved companion fallback token")
	_assert(FileAccess.get_file_as_string("user://issued_token_clover.txt").strip_edges() == tok and FileAccess.get_file_as_string("user://issued_companion_token_clover.txt").strip_edges() == comp_tok, "3.13e Companion fallback file issued_companion_token_clover.txt does NOT clobber issued_token_clover.txt")

	# mvc_ token NEVER elevates to agent privileges (explicit agent rejected; default client_kind server-forced to maibot_companion)
	var esc_explicit_ctx: Dictionary = {"id": 9101}
	var esc_explicit: Dictionary = gw.dispatch_in_process(esc_explicit_ctx, "session.authenticate", {
		"token": comp_tok, "char_id": "clover", "acquire_lease": true, "client_kind": "agent",
	})
	_assert(not bool(esc_explicit.get("ok", true)) and String(esc_explicit.get("reason", "")) == "companion_token_scope_mismatch", "3.14a mvc_ token explicitly requesting client_kind='agent' is rejected")
	var esc_default_ctx: Dictionary = {"id": 9102}
	var esc_default: Dictionary = gw.dispatch_in_process(esc_default_ctx, "session.authenticate", {
		"token": comp_tok, "char_id": "clover", "acquire_lease": true,
	})
	_assert(not bool(esc_default.get("ok", true)) and String(esc_default.get("reason", "")) == "companion_action_not_authorized", "3.14b mvc_ token omitting client_kind is server-forced to maibot_companion and blocked while allow_game_actions=false")
	var comp_ro_ctx: Dictionary = {"id": 9103}
	var comp_ro_auth: Dictionary = gw.dispatch_in_process(comp_ro_ctx, "session.authenticate", {
		"token": comp_tok, "char_id": "clover", "acquire_lease": false,
	})
	_assert(bool(comp_ro_auth.get("ok", false)) and String(comp_ro_auth.get("client_kind", "")) == "maibot_companion" and String(comp_ro_auth.get("credential_scope", "")) == "companion", "3.14c mvc_ read-only auth server-forces client_kind='maibot_companion' & credential_scope='companion'")

	# Live socket revocation: turning allow_game_actions OFF disconnects leased companion sockets (not read-only or Agent sockets);
	# turning allow_observe OFF immediately disconnects ALL companion sockets (while leaving external Agent socket intact!)
	comp.set_allow_game_actions(true)
	var live_agent_cd: Dictionary = {"id": 9201, "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	var live_comp_ro_cd: Dictionary = {"id": 9202, "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	var live_comp_act_cd: Dictionary = {"id": 9203, "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	gw._clients_by_id[9201] = live_agent_cd
	gw._clients_by_id[9202] = live_comp_ro_cd
	gw._clients_by_id[9203] = live_comp_act_cd
	var la_res: Dictionary = gw._execute_method(live_agent_cd, "session.authenticate", {"token": tok, "char_id": "clover", "acquire_lease": false, "client_kind": "agent"})
	var lro_res: Dictionary = gw._execute_method(live_comp_ro_cd, "session.authenticate", {"token": comp_tok, "char_id": "clover", "acquire_lease": false})
	var lact_res: Dictionary = gw._execute_method(live_comp_act_cd, "session.authenticate", {"token": comp_tok, "char_id": "clover", "acquire_lease": true, "lease_ttl_ms": 15000})
	_assert(bool(la_res.get("ok", false)) and bool(lro_res.get("ok", false)) and bool(lact_res.get("ok", false)), "3.15a Live Agent + read-only companion + leased companion sessions authenticated")
	# Also verify mutating RPCs are blocked on companion session when allow_game_actions is revoked
	var inproc_comp_act: Dictionary = {"id": 9204}
	var ic_auth: Dictionary = gw.dispatch_in_process(inproc_comp_act, "session.authenticate", {"token": comp_tok, "char_id": "clover", "acquire_lease": true, "takeover": true, "lease_ttl_ms": 15000})
	_assert(bool(ic_auth.get("ok", false)), "3.15b Companion takeover on another companion lease succeeded")
	# Re-add live_comp_act_cd FIRST (takeover bumps companion gen), THEN open live_comp_ro_cd alongside it
	live_comp_act_cd = {"id": 9206, "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	live_comp_ro_cd = {"id": 9205, "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	gw._clients_by_id[9206] = live_comp_act_cd
	gw._clients_by_id[9205] = live_comp_ro_cd
	_assert(bool(gw._execute_method(live_comp_act_cd, "session.authenticate", {"token": comp_tok, "char_id": "clover", "acquire_lease": true, "takeover": true, "lease_ttl_ms": 15000}).get("ok", false)), "3.15c Re-authed live leased companion socket")
	_assert(bool(gw._execute_method(live_comp_ro_cd, "session.authenticate", {"token": comp_tok, "char_id": "clover", "acquire_lease": false}).get("ok", false)), "3.15d Re-authed live read-only companion socket alongside leased socket")
	# Re-auth a second in-process leased companion context on same gen (read_only_session=false) to verify per-RPC mutating guard after allow_game_actions=false
	inproc_comp_act = {"id": 9207, "authenticated": true, "char_id": "clover", "lease_id": "", "credential_gen": gw.get_companion_credential_gen("clover"), "credential_scope": "companion", "client_kind": "maibot_companion", "read_only_session": false}
	gw.set_companion_permissions("clover", {"allow_observe": true, "allow_game_actions": false})
	_assert(not gw._clients_by_id.has(9206) and not gw.is_resident_ai_online("clover"), "3.15e Turning allow_game_actions OFF drops companion lease and disconnects leased companion socket")
	_assert(gw._clients_by_id.has(9205) and gw._clients_by_id.has(9201), "3.15f Turning allow_game_actions OFF keeps read-only companion socket and external Agent socket connected")
	for mut_m in ["action.submit", "events.ack", "chat.send", "offer.respond", "session.heartbeat"]:
		var m_blk: Dictionary = gw.dispatch_in_process(inproc_comp_act, mut_m, {"cursor": 0, "text": "hi", "offer_id": "o1", "accept": true, "verb": "react", "args": {"reaction": "wave"}})
		_assert(not bool(m_blk.get("ok", true)) and String(m_blk.get("reason", "")) == "companion_action_not_authorized", "3.15g Revoking allow_game_actions blocks mutating RPC: " + mut_m)
	# Now turn allow_observe OFF -> disconnects EVEN read-only companion socket while leaving Agent socket untouched!
	gw.set_companion_permissions("clover", {"allow_observe": false, "allow_game_actions": false})
	_assert(not gw._clients_by_id.has(9205), "3.15h Turning allow_observe OFF immediately disconnects live read-only companion socket")
	_assert(gw._clients_by_id.has(9201), "3.15i Turning allow_observe OFF leaves external Agent socket untouched")
	gw._close_client(live_agent_cd, "test_cleanup", false, true)
	comp.set_share_game_facts(true)

	# export_state / import_state preserves SHA-256 hashes (NEVER plaintext!) for both mvr_ and mvc_ credentials
	var exp_gw: Dictionary = gw.export_state()
	var exp_json := JSON.stringify(exp_gw)
	_assert(exp_json.find(tok) < 0 and exp_json.find(comp_tok) < 0, "3.16a export_state never writes plaintext mvr_ or mvc_ tokens")
	_assert((exp_gw.get("companion_token_hashes", {}) as Dictionary).has("clover"), "3.16b export_state persists companion_token_hashes")
	gw.import_state(exp_gw)
	var post_imp_ro: Dictionary = gw.dispatch_in_process({"id": 9301}, "session.authenticate", {"token": comp_tok, "char_id": "clover", "acquire_lease": false})
	var post_imp_ag: Dictionary = gw.dispatch_in_process({"id": 9302}, "session.authenticate", {"token": tok, "char_id": "clover", "acquire_lease": false, "client_kind": "agent"})
	_assert(bool(post_imp_ro.get("ok", false)) and bool(post_imp_ag.get("ok", false)), "3.16c import_state restores both companion mvc_ and agent mvr_ credentials cleanly")

	# Settings Tab 1 (_issue_companion_token_for_bound / _revoke_companion_token_for_bound) + has_any_credentials()
	var sm_tok: Variant = k.ui_root.settings_modal
	sm_tok.open_modal("maibot")
	var ag_gen_pre_ui: int = int(gw.get_credential_gen("clover"))
	var comp_gen_pre_ui: int = int(gw.get_companion_credential_gen("clover"))
	sm_tok._issue_companion_token_for_bound()
	_assert(int(gw.get_credential_gen("clover")) == ag_gen_pre_ui, "3.17a Settings Tab 1 companion token button does NOT rotate Tab 0 Agent credential")
	_assert(int(gw.get_companion_credential_gen("clover")) == comp_gen_pre_ui + 1, "3.17b Settings Tab 1 companion token button rotates companion credential cleanly")

	# P2-1: has_any_credentials() recognizes companion-only credentials, and Tab 1 UI revocation clears it & emits gateway_token_revoked
	gw.revoke_resident("clover", "test_agent_only_revoke")
	_assert(not gw.has_credential("clover") and gw.has_companion_credential("clover") and gw.has_any_credentials(), "3.17c has_any_credentials() stays true when only companion mvc_ token exists")
	var revoked_sig := {"rid": ""}
	var rev_cb := func(r: String) -> void: revoked_sig["rid"] = r
	sm_tok.gateway_token_revoked.connect(rev_cb)
	sm_tok._revoke_companion_token_for_bound()
	sm_tok.gateway_token_revoked.disconnect(rev_cb)
	_assert(not gw.has_companion_credential("clover") and not gw.has_any_credentials() and String(revoked_sig["rid"]) == "clover", "3.17d Settings Tab 1 UI revocation revokes companion mvc_ token, clears has_any_credentials(), and emits gateway_token_revoked")
	sm_tok.close_modal()

	# Re-issue mvc_ token for P2-2 tests: allow_observe=false blocking acquire_lease=true, WS virtual stream disconnect & import_state() pruning
	var comp_tok2_res: Dictionary = gw.issue_companion_credential("clover")
	var comp_tok2: String = String(comp_tok2_res.get("token", ""))
	_assert(bool(comp_tok2_res.get("ok", false)) and comp_tok2.begins_with("mvc_"), "3.18a Re-issued mvc_ companion token for P2-2 checks")
	gw.set_companion_permissions("clover", {"allow_observe": false, "allow_game_actions": true})
	var obs_off_lease: Dictionary = gw.dispatch_in_process({"id": 9401}, "session.authenticate", {
		"token": comp_tok2, "char_id": "clover", "acquire_lease": true, "lease_ttl_ms": 15000,
	})
	_assert(not bool(obs_off_lease.get("ok", true)) and String(obs_off_lease.get("reason", "")) == "companion_observe_not_authorized", "3.18b allow_observe=false blocks acquire_lease=true even when allow_game_actions=true")

	# Outbound WS virtual stream (ws_stream_id) cleanly disconnected on allow_observe=false
	gw.set_companion_permissions("clover", {"allow_observe": true, "allow_game_actions": true})
	var ws_comp_cd: Dictionary = {"id": 9402, "ws_stream_id": "ws_stream_comp_ro", "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	gw._clients_by_id[9402] = ws_comp_cd
	gw._ws_clients_by_sid["ws_stream_comp_ro"] = 9402
	var ws_comp_auth: Dictionary = gw._execute_method(ws_comp_cd, "session.authenticate", {"token": comp_tok2, "char_id": "clover", "acquire_lease": false})
	_assert(bool(ws_comp_auth.get("ok", false)) and gw._ws_clients_by_sid.has("ws_stream_comp_ro"), "3.18c Authenticated companion outbound WS virtual stream")
	gw.set_companion_permissions("clover", {"allow_observe": false, "allow_game_actions": true})
	_assert(not gw._clients_by_id.has(9402) and not gw._ws_clients_by_sid.has("ws_stream_comp_ro"), "3.18d Turning allow_observe OFF disconnects companion outbound WS virtual stream cleanly")

	# import_state() restoring allow_game_actions=false / allow_observe=false immediately prunes active companion lease & live sockets!
	gw.set_companion_permissions("clover", {"allow_observe": true, "allow_game_actions": true})
	var imp_act_cd: Dictionary = {"id": 9403, "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	var imp_ro_cd: Dictionary = {"id": 9404, "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	gw._clients_by_id[9403] = imp_act_cd
	gw._clients_by_id[9404] = imp_ro_cd
	_assert(bool(gw._execute_method(imp_act_cd, "session.authenticate", {"token": comp_tok2, "char_id": "clover", "acquire_lease": true, "lease_ttl_ms": 15000}).get("ok", false)), "3.19a Acquired live companion action lease before import_state() rollback")
	_assert(bool(gw._execute_method(imp_ro_cd, "session.authenticate", {"token": comp_tok2, "char_id": "clover", "acquire_lease": false}).get("ok", false)), "3.19b Opened live companion read-only session before import_state() rollback")
	var snap_no_act: Dictionary = gw.export_state()
	(snap_no_act["companion_permissions"] as Dictionary)["clover"] = {"allow_observe": true, "allow_game_actions": false, "proactive_enabled": true}
	gw.import_state(snap_no_act)
	_assert(not gw.is_resident_ai_online("clover") and not gw._clients_by_id.has(9403) and gw._clients_by_id.has(9404), "3.19c import_state() with allow_game_actions=false prunes active companion lease & action socket while preserving read-only socket")
	var snap_no_obs: Dictionary = gw.export_state()
	(snap_no_obs["companion_permissions"] as Dictionary)["clover"] = {"allow_observe": false, "allow_game_actions": false, "proactive_enabled": true}
	gw.import_state(snap_no_obs)
	_assert(not gw._clients_by_id.has(9404), "3.19d import_state() with allow_observe=false prunes surviving read-only companion socket")
	comp.set_share_game_facts(true)
	comp.set_allow_game_actions(false)

	# 5. Seamless Island <-> Desktop Pet Mode chat continuity & right-click drawer
	k.desktop_pet_mode.allow_headless_sim_for_test = true
	var ent: Dictionary = k.enter_desktop_pet_mode()
	_assert(bool(ent.get("ok", false)) and k.is_desktop_pet_active(), "4.1 Entered Desktop Pet Mode cleanly")
	var compact_snap: Dictionary = k.desktop_pet_mode.get_debug_snapshot()
	_assert(not bool(compact_snap.get("chat_open", true)), "4.2 Desktop Pet Mode starts with chat drawer collapsed")
	k.desktop_pet_mode.open_chat_drawer()
	await process_frame
	var open_snap: Dictionary = k.desktop_pet_mode.get_debug_snapshot()
	_assert(bool(open_snap.get("chat_open", false)) and int(open_snap.get("companion_message_count", 0)) == 1, "4.3 Desktop Pet chat drawer shares exact same conversation as Island")
	_assert((open_snap.get("chat_rect", Rect2()) as Rect2).has_area(), "4.4 Desktop Pet chat drawer has valid geometry")

	# Escape closes chat drawer first, NOT exiting Desktop Pet Mode immediately
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	k.desktop_pet_mode._input(esc)
	await process_frame
	_assert(k.is_desktop_pet_active() and not k.desktop_pet_mode.is_chat_drawer_open(), "4.5 First Escape collapses desktop chat drawer while staying in Desktop Pet Mode")

	# Click feedback records passive light_touch on gateway without breaking autonomy
	var ev_before: int = int(gw.resident_events.get_latest_cursor("clover"))
	var clk_res: Dictionary = k.desktop_pet_mode.trigger_desktop_click_feedback()
	_assert(bool(clk_res.get("ok", false)), "4.6 Desktop click feedback still works")
	var ev_after: int = int(gw.resident_events.get_latest_cursor("clover"))
	_assert(ev_after > ev_before, "4.7 Desktop click records passive light_touch event on gateway")

	# Second Escape exits Desktop Pet Mode back to Island
	k.desktop_pet_mode._input(esc)
	await process_frame
	_assert(not k.is_desktop_pet_active(), "4.8 Second Escape returns cleanly to Island")

	# 6. Offline silence + connected low-intrusion proactive moment (dedup, cooldown, zero fake user msg)
	comp.proactive_cooldown_sec = 60.0
	comp.proactive_after_chat_quiet_sec = 0.0
	comp._last_proactive_sec = -999.0
	comp._last_chat_activity_sec = -999.0
	comp.client.state = ClientScript.ConnState.DISCONNECTED
	k.player_actor.clear_pixel_bubble()
	var msg_count_offline: int = comp.get_messages().size()
	var unread_offline: int = comp.unread_count
	k.villagers.life.record(k, "fish", "离线时在海边钓到了一条鲈鱼", {}, ["clover"])
	comp._poll_real_island_moments()
	_assert(not comp.has_live_agent_connection(), "5.0a Disconnected companion reports has_live_agent_connection() == false")
	_assert(comp.get_messages().size() == msg_count_offline and comp.unread_count == unread_offline, "5.0b Offline life event emits 0 moment messages and 0 unread bumps")
	_assert(k.player_actor.active_bubble_info.is_empty(), "5.0c Offline life event emits 0 unprompted dialogue text bubbles")
	_assert(comp._last_seen_life_serial == int(k.villagers.life.serial), "5.0d Offline poll silently advances _last_seen_life_serial so past events never replay")

	# Connected mode restores low-intrusion proactive moments
	var saved_cli_p: Variant = comp.client
	var ready_cli_p := FakeReadyClient.new()
	ready_cli_p.state = ClientScript.ConnState.READY
	ready_cli_p.connection_id = "proactive-test-conn"
	comp.client = ready_cli_p
	var msg_count_before: int = comp.get_messages().size()
	k.villagers.life.record(k, "fish", "在海滩钓到一条红鲷鱼", {}, ["clover"])
	comp._poll_real_island_moments()
	_assert(comp.has_live_agent_connection(), "5.0e Connected companion reports has_live_agent_connection() == true")
	_assert(comp.get_messages().size() == msg_count_before + 1, "5.1 Real island life event emits low-intrusion proactive moment when connected")
	var last_m: Dictionary = comp.get_messages()[comp.get_messages().size() - 1]
	_assert(String(last_m.get("who", "")) == "moment", "5.2 Proactive moment is typed 'moment' (never faked as user 'me' message)")
	# Cooldown suppresses immediate second moment
	k.villagers.life.record(k, "harvest", "在果园摘了几个红苹果", {}, ["clover"])
	comp._poll_real_island_moments()
	_assert(comp.get_messages().size() == msg_count_before + 1, "5.3 Proactive cooldown suppresses rapid back-to-back moments")
	comp.client = saved_cli_p

	# 7. Desktop perception consent, platform honesty & instant revocation (synthetic providers ONLY!)
	comp.platform_caps_override = {
		"platform": "macOS",
		"screen_capture_supported": false,
		"applications_supported": true,
		"screen_capture_note": DesktopCapsScript.ERR_SCREEN_UNSUPPORTED,
		"applications_note": "仅返回进程名",
	}
	var unsup_scr: Dictionary = comp.set_desktop_screen_read(true)
	_assert(not bool(unsup_scr.get("ok", true)) and not comp.desktop_screen_read, "6.1 Unsupported screen capture rejects authorization truthfully")

	comp.platform_caps_override["screen_capture_supported"] = true
	var ok_scr: Dictionary = comp.set_desktop_screen_read(true)
	var ok_app: Dictionary = comp.set_desktop_app_read(true)
	_assert(bool(ok_scr.get("ok", false)) and comp.is_screen_read_authorized_for_active_target(), "6.2 Explicit screen consent binds to active (slot, resident, host, bot)")
	_assert(bool(ok_app.get("ok", false)) and comp.is_app_read_authorized_for_active_target(), "6.3 Explicit app consent binds to active target")
	comp.client.state = ClientScript.ConnState.READY
	comp.client.connection_id = "old-test-connection"
	comp.select_bot(fake_bot_2)
	_assert(not comp.is_ready() and comp.client.connection_id.is_empty(), "Selecting a new Bot disconnects the previous Bot")
	_assert(comp.get_messages().is_empty(), "Selecting a new Bot clears the previous conversation")
	_assert(not comp.desktop_screen_read and not comp.desktop_app_read, "6.4 Switching Bot automatically revokes prior desktop permissions")
	comp.select_bot(fake_bot_1)
	comp.set_desktop_screen_read(true)
	comp.set_desktop_app_read(true)

	# 6.6 Multi-monitor selection, screen preview confirm, remote timeout & active app share
	comp.screens_override = [
		{"index": 0, "primary": true, "size": Vector2i(1920, 1080), "position": Vector2i(0, 0), "label": "主屏", "detail": "主屏 (1920×1080)"},
		{"index": 1, "primary": false, "size": Vector2i(2560, 1440), "position": Vector2i(1920, 0), "label": "屏幕2", "detail": "屏幕2 (2560×1440)"},
	]
	_assert(comp.get_selected_screen_label() == "主屏" and comp.get_resolved_screen_index() == 0, "6.6a Default capture target resolves to primary screen")
	var cyc_res: Dictionary = comp.cycle_selected_screen()
	_assert(bool(cyc_res.get("ok", false)) and comp.selected_screen_index == 1 and comp.get_selected_screen_label() == "屏幕2", "6.6b cycle_selected_screen switches to secondary monitor")
	var captured_screens: Array = []
	comp.capture_provider = func(scr_idx: int) -> Dictionary:
		captured_screens.append(scr_idx)
		var syn := Image.create(8, 6, false, Image.FORMAT_RGB8)
		syn.fill(Color("#DCE8F2"))
		return {"result": {"base64": Marshalls.raw_to_base64(syn.save_png_to_buffer()), "captured_at": "2026-12-25T00:00:00Z", "width": 8, "height": 6}}
	comp.applications_provider = func() -> Dictionary:
		return {"result": {"items": [{"process": "T3 Code", "title": "MaiValley"}, {"process": "launchd", "title": ""}, {"process": "Finder", "title": "下载"}]}}
	# Swap in offline FakeReadyClient for manual/remote preview confirmation tests (no real network)
	var real_cli: Variant = comp.client
	var fake_cli := FakeReadyClient.new()
	fake_cli.state = ClientScript.ConnState.READY
	fake_cli.connection_id = "confirm-test-conn"
	comp.client = fake_cli
	comp.remote_screen_enabled = true
	_assert(comp.confirm_before_desktop_send, "6.6c Pre-send preview confirmation defaults to ON")

	# Manual screen read -> holds pending confirm with thumbnail texture on Island overlay (blocks world click, NOT autonomy)
	var man_scr: Dictionary = comp.trigger_screen_read()
	await process_frame
	_assert(
		bool(man_scr.get("ok", false)) and bool(man_scr.get("pending_confirm", false))
		and comp.has_pending_desktop_confirm()
		and captured_screens == [1]
		and k.ui_root.desktop_confirm_overlay != null
		and k.ui_root.desktop_confirm_overlay.is_open
		and k.ui_root.desktop_confirm_overlay.size == k.ui_root.ui_viewport_size
		and k.ui_root.desktop_confirm_overlay.size.x > 0.0
		and k.ui_root.desktop_confirm_overlay._preview_tex != null
		and k.ui_root.is_input_blocked()
		and not k.ui_root.is_autonomy_blocked(),
		"6.6d Manual screen read captures selected screen (idx=1) and opens non-autonomy-blocking thumbnail confirmation (sz=%s, ui_vp=%s)" % [
			str(k.ui_root.desktop_confirm_overlay.size if k.ui_root.desktop_confirm_overlay != null else Vector2.ZERO),
			str(k.ui_root.ui_viewport_size),
		]
	)
	for sz_cf in [Vector2(1320, 828), Vector2(1280, 720), Vector2(800, 500), Vector2(540, 360)]:
		k.ui_root.desktop_confirm_overlay.size = sz_cf
		var aud_cf: Dictionary = k.ui_root.desktop_confirm_overlay.get_layout_audit()
		_assert(bool(aud_cf.get("ok", false)), "6.6e Screen confirm overlay layout clean at %s" % str(sz_cf))
	comp.reject_pending_desktop_confirm()
	await process_frame
	_assert(not comp.has_pending_desktop_confirm() and not k.ui_root.desktop_confirm_overlay.is_open and fake_cli.screen_read_requests == 0 and comp._preapproved_screen_ack.is_empty() and fake_cli.sent_acks.is_empty(), "6.6f Rejecting screen confirmation clears overlay cleanly without sending remote request")

	# Approving manual screen read caches single-use frame -> remote capture_screen consumes it without second prompt!
	comp.trigger_screen_read()
	var approved_png: PackedByteArray = comp.get_pending_desktop_confirm()["png"]
	var appr_man: Dictionary = comp.approve_pending_desktop_confirm()
	_assert(bool(appr_man.get("ok", false)) and fake_cli.screen_read_requests == 1, "6.6f2 Approving manual screen preview requests remote screen read")
	comp._handle_capture_screen_cmd("cmd_preapproved_1")
	_assert(
		not comp.has_pending_desktop_confirm()
		and fake_cli.sent_acks.size() == 1
		and String(fake_cli.sent_acks[0].get("id", "")) == "cmd_preapproved_1"
		and String(fake_cli.sent_acks[0].get("error", "")).is_empty(),
		"6.6f3 Remote capture_screen consumes single-use pre-approved frame without re-prompting"
	)
	var ack_frame: Dictionary = fake_cli.sent_acks[0]["result"]
	_assert(
		Marshalls.base64_to_raw(String(ack_frame.get("base64", ""))) == approved_png
		and not approved_png.is_empty() and captured_screens == [1, 1]
		and ack_frame.get("width") == 8 and ack_frame.get("height") == 6
		and ack_frame.get("captured_at") == "2026-12-25T00:00:00Z"
		and comp._preapproved_screen_ack.is_empty() and comp._preapproved_screen_expires_sec == 0.0,
		"6.6f4 Acknowledgement retains the exact preview PNG and metadata after one-shot consumption"
	)
	comp._reset_reading_screen()

	# Remote capture_screen command timeout auto-cancels pending confirmation & sends timeout error ack
	comp._handle_capture_screen_cmd("cmd_timeout_probe")
	_assert(captured_screens == [1, 1, 1] and fake_cli.sent_acks.size() == 1 and comp.has_pending_desktop_confirm() and String(comp.get_pending_desktop_confirm().get("source", "")) == "remote_cmd", "6.6g Remote capture_screen enters timed confirmation")
	comp.tick(20.5)
	_assert(
		not comp.has_pending_desktop_confirm()
		and fake_cli.sent_acks.size() == 2
		and String(fake_cli.sent_acks[1].get("id", "")) == "cmd_timeout_probe"
		and String(fake_cli.sent_acks[1].get("error", "")).find("超时") >= 0,
		"6.6h Remote screen confirmation auto-cancels after 20s timeout with error ack"
	)

	comp.trigger_screen_read()
	comp.approve_pending_desktop_confirm()
	comp.tick(comp.PREAPPROVED_SCREEN_TTL_SEC)
	comp._handle_capture_screen_cmd("cmd_expired")
	_assert(comp._preapproved_screen_ack.is_empty() and comp.has_pending_desktop_confirm() and fake_cli.sent_acks.size() == 2, "6.6h1 Expired approval requires a fresh preview")
	comp.reject_pending_desktop_confirm()
	_assert(fake_cli.sent_acks.back()["result"] == null and not String(fake_cli.sent_acks.back()["error"]).is_empty(), "6.6h1a Rejecting a remote preview sends only an error")

	comp.trigger_screen_read()
	comp.approve_pending_desktop_confirm()
	_assert(not comp._preapproved_screen_ack.is_empty(), "6.6h1b Approved preview awaits a remote request")
	fake_cli.state = ClientScript.ConnState.DISCONNECTED
	comp.set_desktop_screen_read(false)
	comp._handle_capture_screen_cmd("cmd_revoked")
	_assert(
		comp._preapproved_screen_ack.is_empty() and comp._preapproved_screen_expires_sec == 0.0
		and fake_cli.sent_acks.back()["id"] == "cmd_revoked" and fake_cli.sent_acks.back()["result"] == null
		and not String(fake_cli.sent_acks.back()["error"]).is_empty(),
		"6.6h1c Revocation discards the approval immediately and denies capture"
	)
	comp.set_desktop_screen_read(true)
	fake_cli.state = ClientScript.ConnState.READY

	# 30s screen-read watchdog resets stuck reading_screen state and reports timeout cleanly
	var wd_sig := {"reading": true, "err": ""}
	var wd_cb := func(_re: bool, rd: bool, err: String) -> void:
		wd_sig["reading"] = rd
		wd_sig["err"] = err
	comp.screen_state_changed.connect(wd_cb)
	comp.set_confirm_before_desktop_send(false)
	var wd_start: Dictionary = comp.trigger_screen_read()
	_assert(bool(wd_start.get("ok", false)) and comp.reading_screen, "6.6h2 Direct screen read arms 30s watchdog")
	comp.tick(15.0)
	_assert(comp.reading_screen, "6.6h3 Watchdog does not fire early at 15s")
	comp.tick(15.5)
	comp.screen_state_changed.disconnect(wd_cb)
	_assert(
		not comp.reading_screen
		and not bool(wd_sig["reading"])
		and String(wd_sig["err"]).find("超时") >= 0,
		"6.6h4 30s screen-read watchdog resets reading_screen and emits timeout error"
	)
	comp.set_confirm_before_desktop_send(true)

	# Real WorkerThreadPool background job invalidation: revoking permission discards in-flight result cleanly!
	var bg_job_img := Image.create(32, 24, false, Image.FORMAT_RGBA8)
	bg_job_img.fill(Color("#DCE8F2"))
	var stale_job := DesktopCapsScript.submit_encode_screen_job(bg_job_img, 0, "主屏", 32, 24)
	comp._desktop_bg_jobs.append({
		"kind": "remote_screen",
		"cmd_id": "cmd_stale_bg",
		"gen": comp._desktop_job_gen,
		"target_key": comp._current_target_key(),
		"job": stale_job,
		"invalidated": false,
	})
	var acks_pre_inv: int = fake_cli.sent_acks.size()
	comp._invalidate_bg_jobs("screen", "已撤回屏幕感知")
	DesktopCapsScript.wait_job(stale_job)
	comp._poll_desktop_bg_jobs()
	_assert(
		comp._desktop_bg_jobs.is_empty()
		and not comp.has_pending_desktop_confirm()
		and fake_cli.sent_acks.size() == acks_pre_inv + 1
		and String(fake_cli.sent_acks[acks_pre_inv].get("id", "")) == "cmd_stale_bg"
		and not String(fake_cli.sent_acks[acks_pre_inv].get("error", "")).is_empty(),
		"6.6h5 Invalidating in-flight WorkerThreadPool screen job sends reject ack and drops stale frame"
	)

	# Active app share -> opens apps preview confirmation with filtered entries, AND works in Desktop Pet Mode
	var man_app: Dictionary = comp.trigger_apps_share()
	await process_frame
	var pend_app: Dictionary = comp.get_pending_desktop_confirm()
	_assert(
		bool(man_app.get("ok", false)) and bool(man_app.get("pending_confirm", false))
		and String(pend_app.get("kind", "")) == "apps"
		and (pend_app.get("entries", []) as Array).size() == 2
		and k.ui_root.desktop_confirm_overlay.is_open,
		"6.6i Active app share opens filtered apps preview confirmation (%s)" % str(pend_app.get("entries", []))
	)
	# Desktop Pet Mode shows confirmation card & first Escape rejects confirmation without exiting pet mode
	k.enter_desktop_pet_mode()
	await process_frame
	var pet_cf_snap: Dictionary = k.desktop_pet_mode.get_debug_snapshot()
	_assert(bool(pet_cf_snap.get("desktop_confirm_open", false)) and (pet_cf_snap.get("confirm_rect", Rect2()) as Rect2).has_area(), "6.6j Desktop Pet Mode renders confirmation card cleanly")
	var esc_cf := InputEventKey.new()
	esc_cf.keycode = KEY_ESCAPE
	esc_cf.pressed = true
	k.desktop_pet_mode._input(esc_cf)
	await process_frame
	_assert(k.is_desktop_pet_active() and not comp.has_pending_desktop_confirm(), "6.6k First Escape in Desktop Pet Mode cancels confirmation without exiting pet mode")
	k.exit_desktop_pet_mode(true)
	await process_frame

	comp.client = real_cli
	comp.remote_screen_enabled = false
	comp.capture_provider = Callable()
	comp.applications_provider = Callable()
	comp.screens_override.clear()
	comp.set_selected_screen_index(-1)

	# 8. Multi-res UI layout audits + zero HUD clutter (including BOTH screen + apps buttons active!)
	for sz in [Vector2(1320, 828), Vector2(1280, 720), Vector2(800, 500), Vector2(540, 360)]:
		var sm: Variant = k.ui_root.settings_modal
		sm.size = sz
		sm.open_modal("general")
		var aud0: Dictionary = sm.get_layout_audit()
		_assert(bool(aud0.get("ok", false)), "7.1 Settings Tab 0 layout clean at %s (%s)" % [str(sz), str(aud0.get("issues", []))])
		sm.open_modal("maibot")
		var aud1: Dictionary = sm.get_layout_audit()
		_assert(bool(aud1.get("ok", false)), "7.2 Settings Tab 1 (麦麦接入) layout clean at %s (%s)" % [str(sz), str(aud1.get("issues", []))])
		sm.close_modal()

		var cm: Variant = k.ui_root.companion_chat_modal
		cm.size = sz
		cm.open_modal()
		var audc: Dictionary = cm.get_layout_audit()
		_assert(bool(audc.get("ok", false)), "7.3 Companion Chat modal layout clean with screen+apps active at %s (%s)" % [str(sz), str(audc.get("issues", []))])
		cm.close_modal()

	comp.revoke_all_desktop_permissions()
	_assert(not comp.is_screen_read_authorized_for_active_target() and not comp.is_app_read_authorized_for_active_target(), "6.5 Instant revocation clears all desktop permissions")

	_assert(IsleNookPhoneScript.APPS.size() == 16 and String(IsleNookPhoneScript.APPS[15].get("id", "")) == "desktop_pet", "7.4 NookPhone preserves 16 apps with desktop_pet at page 2 last slot")
	_assert(k.ui_root.hud.get("_desktop_pet_rect") == null and k.ui_root.hud.get("_companion_chat_rect") == null, "7.5 Resting HUD adds zero companion/desktop-pet buttons")

	# 9. Cross-slot isolation check (slot_2 must NOT see slot_1 messages or bot)
	k.shutdown_kernel()
	await process_frame
	var k2: Node = await _boot_checked_in_kernel(game, "slot_2", "新麦麦")
	_assert(k2.maibot_companion.get_messages().is_empty(), "8.1 Save slot_2 starts with isolated empty conversation")
	_assert(k2.maibot_companion.selected_bot_id.is_empty(), "8.2 Save slot_2 does NOT inherit slot_1 selected bot")
	k2.shutdown_kernel()
	await process_frame

	_cleanup_temp_dir(_temp_save_dir)
	print("ISLE_MAIBOT_COMPANION_CHECK pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
