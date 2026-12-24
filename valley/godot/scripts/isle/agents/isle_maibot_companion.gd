extends Node
class_name IsleMaiBotCompanion
## Unified per-save-slot, per-resident MaiBot Companion coordinator shared by Island & Desktop Pet Mode.
## - Single authoritative session for WebUI login, Bot selection, WebSocket chat, history, thinking/talking
##   presentation (ValleyPetPresenter), game-fact context sharing, low-intrusion proactive island moments,
##   touch notifications, gateway companion-action permissions, and explicit-consent desktop perception.
## - Strict isolation & credential protection:
##     * Config & chat cache scoped to `<save_slot_dir>/maibot_companion_<resident_id>.json` (never in isle.json
##       or exported save bundles; disabled in volatile mode).
##     * Plaintext WebUI passwords are NEVER stored on disk and cleared immediately on submission.
##     * Session cookies live strictly in memory per active slot/host and are wiped on logout/slot switch/shutdown.
##     * Desktop screen capture & running-application perception default to OFF, bind to (host, bot), can be
##       revoked instantly, and report per-platform capabilities truthfully.

const ClientScript = preload("res://scripts/isle/agents/isle_maibot_client.gd")
const ContextScript = preload("res://scripts/isle/agents/isle_maibot_context.gd")
const DesktopCapsScript = preload("res://scripts/valley_desktop_caps.gd")
const PetPresenterScript = preload("res://scripts/valley_pet_presenter.gd")
const PetStateScript = preload("res://scripts/valley_pet_state.gd")

signal status_changed(state: int, detail: String)
signal bots_changed(bots: Array)
signal messages_changed()
signal activity_changed(thinking: bool, caption: String)
signal permissions_changed()
signal preview_changed(text: String)
signal proactive_moment_emitted(moment: Dictionary)
signal login_finished(ok: bool, error_text: String)
signal screen_state_changed(remote_enabled: bool, reading: bool, error_text: String)
signal show_window_requested()

const MAX_MESSAGES: int = 160
const CLICK_NOTIFY_COOLDOWN_SEC: float = 2.5
const PROACTIVE_DEFAULT_COOLDOWN_SEC: float = 180.0
const PROACTIVE_AFTER_CHAT_QUIET_SEC: float = 30.0

var kernel: Node = null
var client: ClientScript = null
var presenter = PetPresenterScript.new()

# Per-(save_slot, resident_id) isolated state
var slot_name: String = ""
var bound_resident_id: String = "clover"
var host_address: String = ClientScript.DEFAULT_HOST_ADDRESS
var selected_bot_id: String = ""
var client_id: String = ""

# Runtime auth & bot list (NEVER persisted as secrets!)
var signed_in: bool = false
var logging_in: bool = false
var sending: bool = false
var bots: Array = [] # [{id, name, status}]
var last_error: String = ""

# Activity & remote screen status
var is_thinking: bool = false
var activity_caption: String = ""
var remote_screen_enabled: bool = false
var reading_screen: bool = false
var last_preview_text: String = ""
var unread_count: int = 0
var chat_view_open: bool = false

# Explicit capability authorizations (desktop capabilities strictly default OFF!)
var share_game_facts: bool = true
var allow_game_actions: bool = false
var proactive_enabled: bool = true
var desktop_screen_read: bool = false
var desktop_app_read: bool = false
var _screen_read_target: String = ""
var _app_read_target: String = ""

# Unified conversation history shared between Island chat modal and Desktop Pet Mode
var _messages: Array[Dictionary] = []
var _pending_drafts: Dictionary = {} # request_id -> {local_idx_id, text}
var _seen_message_ids: Dictionary = {} # id -> true
var _conversation_key: String = ""

# Touch & proactive moment low-intrusion throttling
var proactive_cooldown_sec: float = PROACTIVE_DEFAULT_COOLDOWN_SEC
var proactive_after_chat_quiet_sec: float = PROACTIVE_AFTER_CHAT_QUIET_SEC
var _runtime_sec: float = 0.0
var _last_click_notify_sec: float = -999.0
var _last_chat_activity_sec: float = -999.0
var _last_proactive_sec: float = -999.0
var _last_seen_life_serial: int = -1
var _proactive_emitted_ids: Dictionary = {}
var _proactive_check_acc: float = 0.0
var _restart_for_screen_permission: bool = false

# Injectable test providers (NEVER capture real user screen or transmit real user processes in tests!)
var capture_provider: Callable = Callable()
var applications_provider: Callable = Callable()
var platform_caps_override: Dictionary = {}


func _ready() -> void:
	_ensure_client()


func _ensure_client() -> void:
	if client != null:
		return
	client = ClientScript.new()
	client.login_completed.connect(_on_client_login_completed)
	client.connection_state_changed.connect(_on_client_state_changed)
	client.command_received.connect(_on_client_command_received)
	client.chat_receipt_received.connect(_on_client_chat_receipt)


func setup(p_kernel: Node) -> void:
	_ensure_client()
	kernel = p_kernel
	slot_name = _resolve_slot_name()
	bound_resident_id = "clover"
	_load_resident_profile(bound_resident_id)
	_seed_life_serial_cursor()
	_sync_gateway_permissions()


func _resolve_slot_name() -> String:
	if kernel == null or not is_instance_valid(kernel):
		return ""
	var sess: Variant = kernel.get("session")
	if sess == null or bool(sess.get("volatile_mode")):
		return ""
	return String(sess.get("slot_name")).strip_edges().to_lower()


func _storage_path_for(rid: String) -> String:
	if kernel == null or not is_instance_valid(kernel):
		return ""
	var sess: Variant = kernel.get("session")
	if sess == null or bool(sess.get("volatile_mode")) or bool(sess.get("read_only")) or bool(sess.get("is_ephemeral_scene")):
		return ""
	var sn := String(sess.get("slot_name")).strip_edges().to_lower()
	if sn.is_empty():
		return ""
	var store: Variant = kernel.get("save_store")
	if store == null or not store.has_method("slot_dir"):
		return ""
	var clean_r := rid.strip_edges().to_lower()
	if not (clean_r in ["clover", "starter_uchi"]):
		return ""
	return "%s/maibot_companion_%s.json" % [String(store.call("slot_dir", sn)), clean_r]


func _storage_read_path_for(rid: String) -> String:
	if kernel == null or not is_instance_valid(kernel):
		return ""
	var sess: Variant = kernel.get("session")
	if sess == null or bool(sess.get("volatile_mode")):
		return ""
	var sn := String(sess.get("slot_name")).strip_edges().to_lower()
	if sn.is_empty():
		return ""
	var store: Variant = kernel.get("save_store")
	if store == null or not store.has_method("slot_dir"):
		return ""
	var clean_r := rid.strip_edges().to_lower()
	if not (clean_r in ["clover", "starter_uchi"]):
		return ""
	return "%s/maibot_companion_%s.json" % [String(store.call("slot_dir", sn)), clean_r]


func _save_resident_profile() -> void:
	## Persists ONLY non-secret preferences, permissions (excluding desktop screen/app runtime grant unless desired—
	## desktop screen & app permissions intentionally reset to OFF on fresh boot/switch for privacy!), and chat cache.
	var p := _storage_path_for(bound_resident_id)
	if p.is_empty():
		return
	var abs_p := ProjectSettings.globalize_path(p)
	var mk := DirAccess.make_dir_recursive_absolute(abs_p.get_base_dir())
	if mk != OK and not DirAccess.dir_exists_absolute(abs_p.get_base_dir()):
		return
	var persisted_msgs: Array = []
	for mv in _messages:
		if mv is Dictionary and not bool((mv as Dictionary).get("pending", false)):
			persisted_msgs.append((mv as Dictionary).duplicate(true))
	var payload := {
		"schema": "mai_valley_maibot_companion_v1",
		"slot": _resolve_slot_name(),
		"resident_id": bound_resident_id,
		"host_address": host_address,
		"selected_bot_id": selected_bot_id,
		"client_id": client_id,
		"permissions": {
			"share_game_facts": share_game_facts,
			"allow_game_actions": allow_game_actions,
			"proactive_enabled": proactive_enabled,
			# Desktop screen & running-app perception ALWAYS default OFF on reload for user privacy!
			"desktop_screen_read": false,
			"desktop_app_read": false,
		},
		"conversation_key": _conversation_key,
		"messages": persisted_msgs.slice(maxi(0, persisted_msgs.size() - MAX_MESSAGES)),
	}
	var tmp := abs_p + ".tmp"
	var fa := FileAccess.open(tmp, FileAccess.WRITE)
	if fa == null:
		return
	fa.store_string(JSON.stringify(payload, "  ", false) + "\n")
	fa.flush()
	fa.close()
	var rn := DirAccess.rename_absolute(tmp, abs_p)
	if rn != OK:
		if FileAccess.file_exists(abs_p):
			DirAccess.remove_absolute(abs_p)
		DirAccess.rename_absolute(tmp, abs_p)


func _load_resident_profile(rid: String) -> void:
	bound_resident_id = rid if rid in ["clover", "starter_uchi"] else "clover"
	host_address = ClientScript.DEFAULT_HOST_ADDRESS
	selected_bot_id = ""
	client_id = ""
	share_game_facts = true
	allow_game_actions = false
	proactive_enabled = true
	desktop_screen_read = false
	desktop_app_read = false
	_screen_read_target = ""
	_app_read_target = ""
	_messages.clear()
	_pending_drafts.clear()
	_seen_message_ids.clear()
	_conversation_key = ""
	unread_count = 0
	last_preview_text = ""

	var p := _storage_read_path_for(bound_resident_id)
	if not p.is_empty() and FileAccess.file_exists(p):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if parsed is Dictionary:
			var d := parsed as Dictionary
			if String(d.get("resident_id", bound_resident_id)) == bound_resident_id:
				var ha := String(d.get("host_address", "")).strip_edges()
				if not ha.is_empty():
					host_address = ha
				var sbid := String(d.get("selected_bot_id", "")).strip_edges()
				if ClientScript.is_valid_uuid_n(sbid):
					selected_bot_id = sbid
				var cid := String(d.get("client_id", "")).strip_edges()
				if ClientScript.is_valid_uuid_n(cid):
					client_id = cid
				var pv: Variant = d.get("permissions", {})
				if pv is Dictionary:
					var pd := pv as Dictionary
					share_game_facts = bool(pd.get("share_game_facts", true))
					allow_game_actions = bool(pd.get("allow_game_actions", false))
					proactive_enabled = bool(pd.get("proactive_enabled", true))
					# Desktop perception intentionally always starts OFF!
					desktop_screen_read = false
					desktop_app_read = false
				_conversation_key = String(d.get("conversation_key", ""))
				var mv_arr: Variant = d.get("messages", [])
				if mv_arr is Array:
					for item in (mv_arr as Array):
						if item is Dictionary:
							var md := (item as Dictionary).duplicate(true)
							var mid := String(md.get("id", ""))
							var mtxt := ContextScript.strip_context_from_display_text(String(md.get("text", "")))
							if mtxt.is_empty():
								continue
							md["text"] = mtxt
							md["pending"] = false
							_messages.append(md)
							if not mid.is_empty():
								_seen_message_ids[mid] = true
					while _messages.size() > MAX_MESSAGES:
						_messages.pop_front()
	if not ClientScript.is_valid_uuid_n(client_id):
		client_id = ClientScript.generate_uuid_n()
	_sync_gateway_permissions()
	messages_changed.emit()
	permissions_changed.emit()


func _seed_life_serial_cursor() -> void:
	_last_seen_life_serial = -1
	_proactive_emitted_ids.clear()
	if kernel != null and is_instance_valid(kernel):
		var vil: Variant = kernel.get("villagers")
		if vil != null and vil.get("life") != null:
			_last_seen_life_serial = int(vil.life.serial)


func get_platform_capabilities() -> Dictionary:
	if not platform_caps_override.is_empty():
		return platform_caps_override.duplicate(true)
	return DesktopCapsScript.get_platform_capabilities()


func is_screen_capture_supported() -> bool:
	return bool(get_platform_capabilities().get("screen_capture_supported", false))


func is_applications_supported() -> bool:
	return bool(get_platform_capabilities().get("applications_supported", false))


func _current_target_key() -> String:
	if host_address.is_empty() or selected_bot_id.is_empty():
		return ""
	return "%s|%s|%s|%s" % [_resolve_slot_name(), bound_resident_id, host_address.trim_suffix("/"), selected_bot_id]


func is_screen_read_authorized_for_active_target() -> bool:
	var key := _current_target_key()
	return desktop_screen_read and is_screen_capture_supported() and not key.is_empty() and _screen_read_target == key


func is_app_read_authorized_for_active_target() -> bool:
	var key := _current_target_key()
	return desktop_app_read and is_applications_supported() and not key.is_empty() and _app_read_target == key


func _sync_gateway_permissions() -> void:
	if kernel == null or not is_instance_valid(kernel):
		return
	var gw: Variant = kernel.get("resident_gateway")
	if gw != null and gw.has_method("set_companion_permissions"):
		var inactive := "starter_uchi" if bound_resident_id == "clover" else "clover"
		gw.call("set_companion_permissions", inactive, {
			"allow_observe": false, "allow_game_actions": false, "proactive_enabled": false,
		})
		gw.call("set_companion_permissions", bound_resident_id, {
			"allow_observe": share_game_facts,
			"allow_game_actions": allow_game_actions,
			"proactive_enabled": proactive_enabled,
		})


func get_bound_resident_name() -> String:
	if kernel == null or not is_instance_valid(kernel):
		return "麦麦" if bound_resident_id == "clover" else "搭档"
	if bound_resident_id == "clover":
		var onb: Variant = kernel.get("onboarding")
		var pn := String(onb.get("player_name")).strip_edges() if onb != null else ""
		return pn if not pn.is_empty() else "麦麦"
	var db: Variant = kernel.get("db")
	if db != null and db.has_method("get_npc_name"):
		var nm := String(db.call("get_npc_name", bound_resident_id))
		if not nm.is_empty():
			return nm
	return "搭档"


func get_bound_actor() -> ValleyResidentActor:
	if kernel == null or not is_instance_valid(kernel):
		return null
	if bound_resident_id == "clover":
		return kernel.get("player_actor") as ValleyResidentActor
	var wp: Variant = kernel.get("world_props")
	if wp != null and wp.has_method("get_npc_actor"):
		var a: Variant = wp.call("get_npc_actor", bound_resident_id)
		if a is ValleyResidentActor and is_instance_valid(a):
			return a as ValleyResidentActor
	return null


func set_bound_resident(rid: String) -> void:
	var clean := rid.strip_edges().to_lower()
	if not (clean in ["clover", "starter_uchi"]) or clean == bound_resident_id:
		return
	_save_resident_profile()
	disconnect_companion()
	# Clear active login session on identity switch so credentials never cross identities
	logout()
	_load_resident_profile(clean)
	_seed_life_serial_cursor()


func set_share_game_facts(enabled: bool) -> void:
	share_game_facts = enabled
	_sync_gateway_permissions()
	_save_resident_profile()
	permissions_changed.emit()


func set_allow_game_actions(enabled: bool) -> void:
	allow_game_actions = enabled
	_sync_gateway_permissions()
	_save_resident_profile()
	permissions_changed.emit()


func set_proactive_enabled(enabled: bool) -> void:
	proactive_enabled = enabled
	_sync_gateway_permissions()
	_save_resident_profile()
	permissions_changed.emit()


func set_desktop_screen_read(allowed: bool) -> Dictionary:
	if allowed and not is_screen_capture_supported():
		desktop_screen_read = false
		_screen_read_target = ""
		var note := String(get_platform_capabilities().get("screen_capture_note", DesktopCapsScript.ERR_SCREEN_UNSUPPORTED))
		last_error = note
		permissions_changed.emit()
		return {"ok": false, "error": note}
	var key := _current_target_key()
	if allowed and key.is_empty():
		desktop_screen_read = false
		_screen_read_target = ""
		last_error = "请先选择要连接的 Bot"
		permissions_changed.emit()
		return {"ok": false, "error": last_error}
	desktop_screen_read = allowed
	_screen_read_target = key if allowed else ""
	if client != null and client.is_connecting_or_active():
		_restart_for_screen_permission = true
		client.disconnect_pet(false)
		_start_ws_connection(true)
	permissions_changed.emit()
	return {"ok": true, "enabled": desktop_screen_read}


func set_desktop_app_read(allowed: bool) -> Dictionary:
	if allowed and not is_applications_supported():
		desktop_app_read = false
		_app_read_target = ""
		var note := String(get_platform_capabilities().get("applications_note", DesktopCapsScript.ERR_APPS_UNSUPPORTED))
		last_error = note
		permissions_changed.emit()
		return {"ok": false, "error": note}
	var key := _current_target_key()
	if allowed and key.is_empty():
		desktop_app_read = false
		_app_read_target = ""
		last_error = "请先选择要连接的 Bot"
		permissions_changed.emit()
		return {"ok": false, "error": last_error}
	desktop_app_read = allowed
	_app_read_target = key if allowed else ""
	permissions_changed.emit()
	return {"ok": true, "enabled": desktop_app_read}


func revoke_all_desktop_permissions() -> void:
	var had_screen := desktop_screen_read
	desktop_screen_read = false
	desktop_app_read = false
	_screen_read_target = ""
	_app_read_target = ""
	remote_screen_enabled = false
	reading_screen = false
	if had_screen and client != null and client.is_connecting_or_active():
		_restart_for_screen_permission = true
		client.disconnect_pet(false)
		_start_ws_connection(true)
	permissions_changed.emit()


# =============================================================================
# Login, Bot Selection & Connection Lifecycle
# =============================================================================
func login(raw_addr: String, password: String) -> Dictionary:
	_ensure_client()
	if logging_in:
		return {"ok": false, "error": "正在登录中"}
	if client.is_connecting_or_active():
		disconnect_companion()
	var parsed := ClientScript.parse_host_address(raw_addr)
	if not bool(parsed.get("ok", false)):
		last_error = String(parsed.get("error", "WebUI 地址无效"))
		login_finished.emit(false, last_error)
		return {"ok": false, "error": last_error}
	var new_address := String(parsed["normalized"])
	if host_address != new_address:
		host_address = new_address
		_reset_conversation()
		revoke_all_desktop_permissions()
	logging_in = true
	signed_in = false
	bots.clear()
	last_error = ""
	bots_changed.emit(bots)
	status_changed.emit(ClientScript.ConnState.CONNECTING, "正在登录")
	return client.start_login(host_address, password)


func logout() -> void:
	if client != null:
		client.shutdown()
	_discard_pending_drafts()
	signed_in = false
	logging_in = false
	sending = false
	bots.clear()
	remote_screen_enabled = false
	reading_screen = false
	desktop_screen_read = false
	desktop_app_read = false
	_screen_read_target = ""
	_app_read_target = ""
	_clear_activity()
	bots_changed.emit(bots)
	permissions_changed.emit()
	status_changed.emit(ClientScript.ConnState.DISCONNECTED, "未连接")


func select_bot(bid: String) -> void:
	if bid == selected_bot_id:
		return
	disconnect_companion()
	selected_bot_id = bid
	_reset_conversation()
	# Switching Bot invalidates prior target-bound desktop screen/app authorizations!
	desktop_screen_read = false
	desktop_app_read = false
	_screen_read_target = ""
	_app_read_target = ""
	_save_resident_profile()
	permissions_changed.emit()


func get_selected_bot() -> Dictionary:
	for bv in bots:
		if bv is Dictionary and String((bv as Dictionary).get("id", "")) == selected_bot_id:
			return bv as Dictionary
	return {}


func can_connect() -> bool:
	if not signed_in or logging_in:
		return false
	var b := get_selected_bot()
	return not b.is_empty() and String(b.get("status", "")) == "running"


func connect_companion() -> Dictionary:
	_ensure_client()
	if not can_connect():
		last_error = "请先登录并选择运行中的 Bot"
		return {"ok": false, "error": last_error}
	return _start_ws_connection(false)


func _reset_conversation() -> void:
	_conversation_key = _current_target_key()
	_messages.clear()
	_seen_message_ids.clear()
	_pending_drafts.clear()
	unread_count = 0
	last_preview_text = ""
	messages_changed.emit()
	preview_changed.emit("")


func _discard_pending_drafts() -> void:
	sending = false
	if _pending_drafts.is_empty():
		return
	for pending in _pending_drafts.values():
		_remove_message_by_id(String(pending["draft_id"]))
	_pending_drafts.clear()
	messages_changed.emit()


func _start_ws_connection(refresh_screen_perm: bool) -> Dictionary:
	if _conversation_key != _current_target_key():
		_reset_conversation()
	_save_resident_profile()
	var sr_allow := is_screen_read_authorized_for_active_target()
	var res := client.connect_pet(selected_bot_id, client_id, sr_allow, refresh_screen_perm)
	if not bool(res.get("ok", false)):
		last_error = String(res.get("error", "连接失败"))
	return res


func disconnect_companion() -> void:
	_restart_for_screen_permission = false
	if client != null:
		client.disconnect_pet(true)
		client.cancel_requests()
		logging_in = false
	_discard_pending_drafts()
	remote_screen_enabled = false
	reading_screen = false
	sending = false
	_clear_activity()


func is_ready() -> bool:
	return client != null and client.is_ready()


func get_status_label() -> String:
	if logging_in:
		return "登录中"
	if client == null:
		return "未连接"
	match client.state:
		ClientScript.ConnState.READY:
			return "已连接"
		ClientScript.ConnState.CONNECTING:
			return "连接中"
		ClientScript.ConnState.RECONNECTING:
			return "重连中"
		ClientScript.ConnState.LOGIN_REQUIRED:
			return "需重新登录"
		ClientScript.ConnState.REJECTED:
			return "连接被拒"
		_:
			return "已登录" if signed_in else "未连接"


func get_messages() -> Array[Dictionary]:
	return _messages.duplicate(true)


func set_chat_view_open(opened: bool) -> void:
	chat_view_open = opened
	if opened and unread_count > 0:
		unread_count = 0
		messages_changed.emit()


# =============================================================================
# Chat Sending, Touch Notification & Screen Read Trigger
# =============================================================================
func send_user_message(raw_text: String) -> Dictionary:
	var clean := raw_text.strip_edges()
	if clean.is_empty():
		return {"ok": false, "error": "请输入消息内容"}
	if not is_ready():
		last_error = "请先连接 MaiBot 后再发送"
		return {"ok": false, "error": last_error}
	if sending:
		return {"ok": false, "error": "上一条消息正在发送中"}

	var wire_text := clean
	if share_game_facts and kernel != null and is_instance_valid(kernel):
		var snap := ContextScript.build_snapshot(kernel, bound_resident_id)
		wire_text = ContextScript.attach_context_to_wire_text(clean, snap)

	var req_id := ClientScript.generate_uuid_n()
	var draft_key := "draft_%s" % req_id
	var draft := {
		"id": draft_key,
		"who": "me",
		"text": clean,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
		"pending": true,
	}
	sending = true
	last_error = ""
	_last_chat_activity_sec = _runtime_sec
	_messages.append(draft)
	_trim_messages()
	_pending_drafts[req_id] = {"draft_id": draft_key, "text": clean, "conv_key": _conversation_key}
	messages_changed.emit()

	var send_res := client.send_chat(wire_text, req_id, {"draft_id": draft_key, "clean_text": clean})
	if not bool(send_res.get("ok", false)):
		sending = false
		_remove_message_by_id(draft_key)
		_pending_drafts.erase(req_id)
		last_error = String(send_res.get("error", "发送失败"))
		messages_changed.emit()
		return send_res
	return {"ok": true, "request_id": req_id}


func send_moment_chat(moment_text: String) -> Dictionary:
	var clean := moment_text.strip_edges()
	if clean.is_empty():
		return {"ok": false, "error": "没有可聊的近况"}
	return send_user_message("刚看到你%s，说说看吧！" % clean)


func notify_pet_clicked(is_sleeping: bool = false) -> Dictionary:
	## Records a respectful passive light touch on the resident gateway, and when connected & awake
	## notifies MaiBot with throttled `{type: "clicked"}` without interrupting island autonomy.
	if kernel != null and is_instance_valid(kernel):
		var gw: Variant = kernel.get("resident_gateway")
		if gw != null and gw.has_method("record_light_touch"):
			gw.call("record_light_touch", bound_resident_id, {
				"source": "desktop_pet" if (kernel.has_method("is_desktop_pet_active") and bool(kernel.call("is_desktop_pet_active"))) else "island_chat",
				"sleeping": is_sleeping,
			})
	if not is_ready():
		return {"ok": true, "sent_remote": false, "reason": "not_connected"}
	if is_sleeping:
		return {"ok": true, "sent_remote": false, "reason": "sleeping_quiet"}
	if (_runtime_sec - _last_click_notify_sec) < CLICK_NOTIFY_COOLDOWN_SEC:
		return {"ok": true, "sent_remote": false, "reason": "throttled"}
	_last_click_notify_sec = _runtime_sec
	var ok_s := client.notify_click()
	return {"ok": ok_s, "sent_remote": ok_s}


func trigger_screen_read() -> Dictionary:
	if not is_ready():
		return {"ok": false, "error": "尚未连接 MaiBot"}
	if not is_screen_read_authorized_for_active_target():
		return {"ok": false, "error": "请先在设置中允许屏幕感知"}
	if not remote_screen_enabled:
		return {"ok": false, "error": "请在 MaiBot WebUI 开启「允许读取桌面」"}
	if reading_screen:
		return {"ok": false, "error": "正在读取屏幕"}
	reading_screen = true
	screen_state_changed.emit(remote_screen_enabled, reading_screen, "")
	var sent := client.request_screen_read()
	if not sent:
		reading_screen = false
		screen_state_changed.emit(remote_screen_enabled, reading_screen, "请求读屏失败")
		return {"ok": false, "error": "请求读屏失败"}
	return {"ok": true}


# =============================================================================
# Main Tick Loop (client poll + presenter timer + low-intrusion proactive moments)
# =============================================================================
func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	_runtime_sec += dt
	if client != null:
		client.poll(dt)
	presenter.tick(dt)
	_proactive_check_acc += dt
	if _proactive_check_acc >= 0.5:
		_proactive_check_acc = 0.0
		_poll_real_island_moments()


func _poll_real_island_moments() -> void:
	if kernel == null or not is_instance_valid(kernel):
		return
	var onb: Variant = kernel.get("onboarding")
	if bool(kernel.get("_startup_select_mode")) or onb == null or String(onb.get("phase")) != "active":
		return
	var vil: Variant = kernel.get("villagers")
	if vil == null or not bool(vil.get("manager_only")) or vil.get("life") == null:
		return
	var life: Variant = vil.life
	var cur_serial := int(life.serial)
	if _last_seen_life_serial < 0:
		_last_seen_life_serial = cur_serial
		return
	if cur_serial <= _last_seen_life_serial:
		return
	var prev_serial := _last_seen_life_serial
	_last_seen_life_serial = cur_serial
	if not proactive_enabled:
		return
	# Low-intrusion suppression: never interrupt active thinking/talking, recent chat, or deep sleep
	var is_sleeping := (bound_resident_id == "clover" and String(life.mode) != "awake")
	if is_thinking or sending or presenter.machine.state in [PetStateScript.State.THINKING, PetStateScript.State.TALKING]:
		return
	if (_runtime_sec - _last_chat_activity_sec) < proactive_after_chat_quiet_sec:
		return
	if (_runtime_sec - _last_proactive_sec) < proactive_cooldown_sec:
		return

	var chosen_moment: Dictionary = {}
	var rname := get_bound_resident_name()
	var entries_v: Variant = life.entries
	if entries_v is Array:
		for i in range((entries_v as Array).size() - 1, -1, -1):
			var ev_v: Variant = (entries_v as Array)[i]
			if not (ev_v is Dictionary):
				continue
			var ev := ev_v as Dictionary
			var eid := int(ev.get("id", 0))
			if eid <= prev_serial:
				break
			if _proactive_emitted_ids.has(eid):
				continue
			var parts: Array = ev.get("participants", []) as Array
			if not parts.is_empty() and not parts.has(bound_resident_id):
				continue
			if is_sleeping and String(ev.get("kind", "")) != "awake":
				continue
			var m := ContextScript.format_proactive_moment(ev, rname)
			if not m.is_empty():
				chosen_moment = m
				break
	if chosen_moment.is_empty():
		return
	_emit_proactive_moment(chosen_moment)


func _emit_proactive_moment(moment: Dictionary) -> void:
	var eid := int(moment.get("entry_id", 0))
	if eid > 0:
		_proactive_emitted_ids[eid] = true
	_last_proactive_sec = _runtime_sec
	var mid := "moment_%s_%d" % [bound_resident_id, eid]
	var text_s := String(moment.get("text", "")).strip_edges()
	if text_s.is_empty():
		return
	if not _seen_message_ids.has(mid):
		_seen_message_ids[mid] = true
		_messages.append({
			"id": mid,
			"who": "moment",
			"text": text_s,
			"moment_kind": String(moment.get("kind", "")),
			"moment_summary": String(moment.get("summary", "")),
			"emote": String(moment.get("emote", "sparkle")),
			"raw_event_id": eid,
			"timestamp_unix": int(Time.get_unix_time_from_system()),
			"pending": false,
		})
		_trim_messages()
		if not chat_view_open:
			unread_count += 1
		last_preview_text = text_s
		_save_resident_profile()
		messages_changed.emit()
		preview_changed.emit(text_s)
	# Gentle overhead bubble when resident is awake and no other bubble is showing
	var actor := get_bound_actor()
	if actor != null and actor.active_bubble_info.is_empty():
		var is_lying := bool(actor.get_meta("resting_on_bed", false))
		if not is_lying:
			actor.show_dialogue_bubble(text_s, 3.6)
	# Also push passive event to resident_gateway so an installed MaiBot plugin can invoke
	# `maisaka.proactive.trigger` cleanly WITHOUT acquiring a lease or faking a user message!
	if kernel != null and is_instance_valid(kernel):
		var gw: Variant = kernel.get("resident_gateway")
		if gw != null and gw.has_method("notify_resident_event"):
			gw.call("notify_resident_event", bound_resident_id, "companion_moment", {
				"entry_id": eid,
				"kind": String(moment.get("kind", "")),
				"summary": String(moment.get("summary", "")),
				"text": text_s,
			}, "passive")
	proactive_moment_emitted.emit(moment)


# =============================================================================
# Client Callbacks & Server Command Dispatch
# =============================================================================
func _on_client_login_completed(ok: bool, bot_list: Array, error_text: String) -> void:
	logging_in = false
	if not ok:
		signed_in = false
		bots.clear()
		last_error = error_text
		bots_changed.emit(bots)
		status_changed.emit(ClientScript.ConnState.LOGIN_REQUIRED if "登录" in error_text or "密码" in error_text else ClientScript.ConnState.DISCONNECTED, error_text)
		login_finished.emit(false, error_text)
		return
	signed_in = true
	bots = bot_list.duplicate(true)
	last_error = ""
	# Keep previously selected running bot, else pick first running bot
	var chosen := ""
	for bv in bots:
		var bd := bv as Dictionary
		if String(bd.get("status", "")) == "running":
			var bid := String(bd.get("id", ""))
			if bid == selected_bot_id:
				chosen = bid
				break
			if chosen.is_empty():
				chosen = bid
	if not chosen.is_empty():
		select_bot(chosen)
	elif not bots.is_empty() and selected_bot_id.is_empty():
		select_bot(String((bots[0] as Dictionary).get("id", "")))
	if chosen.is_empty():
		last_error = "没有可连接的运行中 Bot，请在 MaiBot 宿主中启动 Bot"
	_save_resident_profile()
	bots_changed.emit(bots)
	status_changed.emit(ClientScript.ConnState.DISCONNECTED, "已登录")
	login_finished.emit(true, "")


func _on_client_state_changed(next_state: int, detail: String) -> void:
	if next_state == ClientScript.ConnState.LOGIN_REQUIRED:
		_discard_pending_drafts()
		revoke_all_desktop_permissions()
		signed_in = false
		remote_screen_enabled = false
		reading_screen = false
		_clear_activity()
	elif next_state == ClientScript.ConnState.READY:
		last_error = ""
		client.request_history()
	else:
		remote_screen_enabled = false
		reading_screen = false
		_clear_activity()
		if next_state in [ClientScript.ConnState.RECONNECTING, ClientScript.ConnState.REJECTED]:
			last_error = detail
	status_changed.emit(next_state, detail)


func _on_client_chat_receipt(ok: bool, receipt: Dictionary, error_text: String) -> void:
	sending = false
	var req_id := String(receipt.get("request_id", ""))
	var pending_info: Dictionary = _pending_drafts.get(req_id, {}) as Dictionary
	_pending_drafts.erase(req_id)
	var draft_id := String(pending_info.get("draft_id", ""))
	if not ok:
		if not draft_id.is_empty():
			_remove_message_by_id(draft_id)
		last_error = "发送未确认：%s" % error_text
		messages_changed.emit()
		return
	var msg_id := String(receipt.get("message_id", ""))
	if not draft_id.is_empty():
		if _seen_message_ids.has(msg_id):
			_remove_message_by_id(draft_id)
		else:
			for i in range(_messages.size()):
				if String(_messages[i].get("id", "")) == draft_id:
					_messages[i]["id"] = msg_id
					_messages[i]["pending"] = false
					_seen_message_ids[msg_id] = true
					break
	_save_resident_profile()
	messages_changed.emit()


func _on_client_command_received(cmd: Dictionary) -> void:
	var cmd_id := String(cmd.get("id", ""))
	var cmd_type := String(cmd.get("type", ""))
	match cmd_type:
		"capture_screen":
			_handle_capture_screen_cmd(cmd_id)
			return
		"applications":
			_handle_applications_cmd(cmd_id)
			return
		"thinking":
			is_thinking = true
			activity_caption = "%s正在思考" % get_bound_resident_name()
			_apply_presenter_thinking()
			activity_changed.emit(true, activity_caption)
			client.send_ack(cmd_id, {})
			return
		"thinking_caption":
			var cap := String(cmd.get("text", "")).strip_edges()
			activity_caption = cap
			is_thinking = not cap.is_empty()
			activity_changed.emit(is_thinking, activity_caption)
			client.send_ack(cmd_id, {})
			return
		"idle":
			_clear_activity()
			client.send_ack(cmd_id, {})
			return
		"reply", "notice":
			var txt := ClientScript.extract_parts_text(cmd).strip_edges()
			if txt.is_empty():
				client.send_ack(cmd_id, null, "消息中没有可显示的内容")
				return
			var mid := String(cmd.get("message_id", "")).strip_edges()
			if mid.is_empty() or not _seen_message_ids.has(mid):
				if not mid.is_empty():
					_seen_message_ids[mid] = true
				_messages.append({
					"id": mid if not mid.is_empty() else ("bot_%d_%d" % [Time.get_ticks_msec(), _messages.size()]),
					"who": "bot",
					"text": txt,
					"timestamp_unix": int(Time.get_unix_time_from_system()),
					"pending": false,
				})
				_trim_messages()
				if not chat_view_open:
					unread_count += 1
				_save_resident_profile()
			_last_chat_activity_sec = _runtime_sec
			is_thinking = false
			activity_caption = ""
			last_preview_text = txt
			_apply_presenter_reply(txt)
			activity_changed.emit(false, "")
			preview_changed.emit(txt)
			messages_changed.emit()
			client.send_ack(cmd_id, {})
			return
		"history":
			_merge_history_command(cmd)
			client.send_ack(cmd_id, {})
			return
		"show":
			show_window_requested.emit()
			client.send_ack(cmd_id, {})
			return
		"screen_state":
			remote_screen_enabled = bool(cmd.get("enabled", false))
			reading_screen = bool(cmd.get("busy", false)) or bool(cmd.get("reading", false))
			var serr := String(cmd.get("error", "")).strip_edges()
			if desktop_screen_read and not serr.is_empty():
				last_error = serr
			screen_state_changed.emit(remote_screen_enabled, reading_screen, serr)
			client.send_ack(cmd_id, {})
			return
		"skin", "exploration_state", "buttons":
			client.send_ack(cmd_id, {})
			return
		_:
			client.send_ack(cmd_id, null, "当前客户端不支持此指令")


func _handle_capture_screen_cmd(cmd_id: String) -> void:
	if not is_screen_read_authorized_for_active_target():
		client.send_ack(cmd_id, null, "请在设置中允许读取主屏")
		return
	var ack_res: Dictionary
	if capture_provider.is_valid():
		ack_res = capture_provider.call() as Dictionary
	else:
		ack_res = DesktopCapsScript.capture_screen_ack()
	if ack_res.has("error") and not String(ack_res["error"]).is_empty():
		client.send_ack(cmd_id, null, String(ack_res["error"]))
	else:
		client.send_ack(cmd_id, ack_res.get("result", {}))


func _handle_applications_cmd(cmd_id: String) -> void:
	if not is_app_read_authorized_for_active_target():
		client.send_ack(cmd_id, null, "请在设置中允许读取运行中的应用")
		return
	var ack_res: Dictionary
	if applications_provider.is_valid():
		ack_res = applications_provider.call() as Dictionary
	else:
		ack_res = DesktopCapsScript.applications_ack()
	if ack_res.has("error") and not String(ack_res["error"]).is_empty():
		client.send_ack(cmd_id, null, String(ack_res["error"]))
	else:
		client.send_ack(cmd_id, ack_res.get("result", {"items": []}))


func _merge_history_command(cmd: Dictionary) -> void:
	var err_s := String(cmd.get("error", "")).strip_edges()
	if not err_s.is_empty():
		last_error = err_s
		return
	var items_v: Variant = cmd.get("items", [])
	if not (items_v is Array):
		return
	var merged: Array[Dictionary] = []
	var seen_now: Dictionary = {}
	for iv in (items_v as Array):
		if not (iv is Dictionary):
			continue
		var item := iv as Dictionary
		var id_s := String(item.get("id", "")).strip_edges()
		var who_raw := String(item.get("who", ""))
		var txt_raw := ClientScript.extract_parts_text(item)
		var txt := ContextScript.strip_context_from_display_text(txt_raw) if who_raw == "me" else txt_raw.strip_edges()
		if id_s.is_empty() or txt.is_empty() or seen_now.has(id_s):
			continue
		seen_now[id_s] = true
		merged.append({
			"id": id_s,
			"who": "me" if who_raw == "me" else "bot",
			"text": txt,
			"timestamp_unix": int(item.get("timestamp", Time.get_unix_time_from_system())),
			"pending": false,
		})
	for old_m in _messages:
		var oid := String(old_m.get("id", ""))
		if oid.is_empty() or not seen_now.has(oid):
			merged.append(old_m)
			if not oid.is_empty():
				seen_now[oid] = true
	_messages = merged
	_seen_message_ids = seen_now
	_trim_messages()
	_save_resident_profile()
	messages_changed.emit()


func _can_drive_actor_presentation(actor: ValleyResidentActor) -> bool:
	if actor == null or not is_instance_valid(actor):
		return false
	if bool(actor.get_meta("resting_on_bed", false)) or actor.active_activity_posture == "napping":
		return false
	return true


func _apply_presenter_thinking() -> void:
	var actor := get_bound_actor()
	if _can_drive_actor_presentation(actor):
		presenter.wait_for_reply(actor)


func _apply_presenter_reply(text: String) -> void:
	var actor := get_bound_actor()
	if _can_drive_actor_presentation(actor):
		presenter.show_reply(actor, text)


func _clear_activity() -> void:
	is_thinking = false
	activity_caption = ""
	presenter.cancel_conversation()
	activity_changed.emit(false, "")


func _remove_message_by_id(mid: String) -> void:
	for i in range(_messages.size() - 1, -1, -1):
		if String(_messages[i].get("id", "")) == mid:
			_messages.remove_at(i)
			break


func _trim_messages() -> void:
	while _messages.size() > MAX_MESSAGES:
		_messages.pop_front()


func get_debug_snapshot() -> Dictionary:
	return {
		"slot": _resolve_slot_name(),
		"resident_id": bound_resident_id,
		"host_address": host_address,
		"selected_bot_id": selected_bot_id,
		"client_id": client_id,
		"signed_in": signed_in,
		"state": client.state if client != null else ClientScript.ConnState.DISCONNECTED,
		"state_label": get_status_label(),
		"connection_id": client.connection_id if client != null else "",
		"message_count": _messages.size(),
		"unread_count": unread_count,
		"is_thinking": is_thinking,
		"activity_caption": activity_caption,
		"share_game_facts": share_game_facts,
		"allow_game_actions": allow_game_actions,
		"proactive_enabled": proactive_enabled,
		"desktop_screen_read": desktop_screen_read,
		"desktop_app_read": desktop_app_read,
		"remote_screen_enabled": remote_screen_enabled,
		"has_session_cookie": client.has_session_cookie() if client != null else false,
	}


func shutdown() -> void:
	_save_resident_profile()
	presenter.reset()
	if client != null:
		client.shutdown()
	signed_in = false
	logging_in = false
	sending = false
	bots.clear()
	desktop_screen_read = false
	desktop_app_read = false
	_screen_read_target = ""
	_app_read_target = ""
