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
signal desktop_confirm_changed(pending: Dictionary)
signal show_window_requested()

const MAX_MESSAGES: int = 160
const CLICK_NOTIFY_COOLDOWN_SEC: float = 2.5
const PROACTIVE_DEFAULT_COOLDOWN_SEC: float = 180.0
const PROACTIVE_AFTER_CHAT_QUIET_SEC: float = 30.0
const REMOTE_SCREEN_CONFIRM_TIMEOUT_SEC: float = 20.0
const PREAPPROVED_SCREEN_TTL_SEC: float = 15.0
const SCREEN_READ_WATCHDOG_SEC: float = 30.0
const CHAT_SEND_WATCHDOG_SEC: float = 25.0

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
var _reading_screen_started_sec: float = -1.0
var last_preview_text: String = ""
var unread_count: int = 0
var chat_view_open: bool = false

# Explicit capability authorizations (desktop capabilities strictly default OFF!)
var share_game_facts: bool = true
var allow_game_actions: bool = false
var proactive_enabled: bool = true
var desktop_screen_read: bool = false
var desktop_app_read: bool = false
var confirm_before_desktop_send: bool = true
var selected_screen_index: int = -1
var _screen_read_target: String = ""
var _app_read_target: String = ""
var _pending_desktop_confirm: Dictionary = {}
var _preapproved_screen_ack: Dictionary = {}
var _preapproved_screen_expires_sec: float = 0.0
var async_desktop_caps_enabled: bool = true
var _desktop_bg_jobs: Array[Dictionary] = []
var _desktop_job_gen: int = 0

# Unified conversation history shared between Island chat modal and Desktop Pet Mode
var _messages: Array[Dictionary] = []
var _pending_drafts: Dictionary = {} # request_id -> {local_idx_id, text}
# Index the visible messages plus one previous page for reconnect replays.
var _seen_message_ids: Dictionary = {}
var _evicted_message_ids: Array[String] = []
var _profile_dirty := false
var _profile_write_count := 0
var _conversation_key: String = ""

# Touch & proactive moment low-intrusion throttling
var proactive_cooldown_sec: float = PROACTIVE_DEFAULT_COOLDOWN_SEC
var proactive_after_chat_quiet_sec: float = PROACTIVE_AFTER_CHAT_QUIET_SEC
var _runtime_sec: float = 0.0
var _last_click_notify_sec: float = -999.0
var _last_chat_activity_sec: float = -999.0
var _last_proactive_sec: float = -999.0
var _last_seen_life_serial: int = -1
var _proactive_check_acc: float = 0.0
var _restart_for_screen_permission: bool = false

# Injectable test providers (NEVER capture real user screen or transmit real user processes in tests!)
var capture_provider: Callable = Callable()
var applications_provider: Callable = Callable()
var platform_caps_override: Dictionary = {}
var screens_override: Array = []


func _ready() -> void:
	_ensure_client()


func _exit_tree() -> void:
	_drain_bg_jobs_on_shutdown()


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
	# Tear down any prior slot/session connection, drafts, login state & desktop permissions cleanly before rebinding!
	_drain_bg_jobs_on_shutdown()
	_clear_preapproved_screen()
	_clear_pending_desktop_confirm("切换存档槽位")
	if client != null:
		client.shutdown()
	signed_in = false
	logging_in = false
	sending = false
	reading_screen = false
	_reading_screen_started_sec = -1.0
	bots.clear()
	desktop_screen_read = false
	desktop_app_read = false
	_screen_read_target = ""
	_app_read_target = ""
	_pending_drafts.clear()
	_messages.clear()
	_seen_message_ids.clear()
	_evicted_message_ids.clear()
	_profile_dirty = false
	unread_count = 0
	last_preview_text = ""
	last_error = ""
	is_thinking = false
	activity_caption = ""
	presenter.reset()

	kernel = p_kernel
	slot_name = _resolve_slot_name()
	bound_resident_id = "clover"
	_load_resident_profile(bound_resident_id)
	_seed_life_serial_cursor()
	_sync_gateway_permissions()


func _main_session() -> Variant:
	if kernel == null or not is_instance_valid(kernel):
		return null
	if kernel.has_method("get_main_session"):
		var ms: Variant = kernel.call("get_main_session")
		if ms != null:
			return ms
	return kernel.get("session")


func _main_villagers() -> Variant:
	if kernel == null or not is_instance_valid(kernel):
		return null
	if kernel.has_method("get_main_module"):
		var mv: Variant = kernel.call("get_main_module", "villagers")
		if mv != null:
			return mv
	return kernel.get("villagers")


func _resolve_slot_name() -> String:
	if kernel == null or not is_instance_valid(kernel):
		return ""
	var sess: Variant = _main_session()
	if sess == null or bool(sess.get("volatile_mode")):
		return ""
	return String(sess.get("slot_name")).strip_edges().to_lower()


func _is_valid_resident_id(rid: String) -> bool:
	var clean := rid.strip_edges().to_lower()
	if clean.is_empty() or clean.length() > 64:
		return false
	for i in range(clean.length()):
		var c := clean.unicode_at(i)
		var ok := (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95 or c == 45
		if not ok:
			return false
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("is_playable_resident"):
		return bool(kernel.call("is_playable_resident", clean))
	if clean in ["clover", "starter_uchi"]:
		return true
	return false


func _storage_path_for(rid: String) -> String:
	if kernel == null or not is_instance_valid(kernel):
		return ""
	var sess: Variant = _main_session()
	if sess == null or bool(sess.get("volatile_mode")) or bool(sess.get("read_only")) or bool(sess.get("is_ephemeral_scene")):
		return ""
	var sn := String(sess.get("slot_name")).strip_edges().to_lower()
	if sn.is_empty():
		return ""
	var store: Variant = kernel.get("save_store")
	if store == null or not store.has_method("slot_dir"):
		return ""
	var clean_r := rid.strip_edges().to_lower()
	if not _is_valid_resident_id(clean_r):
		return ""
	return "%s/maibot_companion_%s.json" % [String(store.call("slot_dir", sn)), clean_r]


func _storage_read_path_for(rid: String) -> String:
	if kernel == null or not is_instance_valid(kernel):
		return ""
	var sess: Variant = _main_session()
	if sess == null or bool(sess.get("volatile_mode")):
		return ""
	var sn := String(sess.get("slot_name")).strip_edges().to_lower()
	if sn.is_empty():
		return ""
	var store: Variant = kernel.get("save_store")
	if store == null or not store.has_method("slot_dir"):
		return ""
	var clean_r := rid.strip_edges().to_lower()
	if not _is_valid_resident_id(clean_r):
		return ""
	return "%s/maibot_companion_%s.json" % [String(store.call("slot_dir", sn)), clean_r]


func _profile_save_error(step: String, err: Error) -> Error:
	last_error = "保存对话失败（%s）" % error_string(err)
	push_error("[MaiBot] profile save failed slot=%s resident=%s step=%s error=%d" % [slot_name, bound_resident_id, step, err])
	status_changed.emit(client.state if client != null else ClientScript.ConnState.DISCONNECTED, last_error)
	return err


func _replace_profile_file(tmp: String, path: String) -> Error:
	return DirAccess.rename_absolute(tmp, path)


func _save_resident_profile() -> Error:
	# A settings change or shutdown also flushes any chat waiting for the end of this tick.
	_profile_dirty = false
	var p := _storage_path_for(bound_resident_id)
	if p.is_empty():
		return OK
	var abs_p := ProjectSettings.globalize_path(p)
	var mk := DirAccess.make_dir_recursive_absolute(abs_p.get_base_dir())
	if mk != OK:
		return _profile_save_error("mkdir", mk)
	var persisted_msgs: Array = []
	for msg in _messages:
		if not bool(msg.get("pending", false)):
			persisted_msgs.append(msg)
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
		"desktop_options": {
			"confirm_before_desktop_send": confirm_before_desktop_send,
			"selected_screen_index": selected_screen_index,
		},
		"conversation_key": _conversation_key,
		"messages": persisted_msgs,
	}
	var tmp := "%s.%d.tmp" % [abs_p, get_instance_id()]
	var fa := FileAccess.open(tmp, FileAccess.WRITE)
	if fa == null:
		return _profile_save_error("open", FileAccess.get_open_error())
	var bytes := JSON.stringify(payload, "", false).to_utf8_buffer()
	fa.store_buffer(bytes)
	fa.flush()
	var err := fa.get_error()
	fa.close()
	if err == OK and FileAccess.get_file_as_bytes(tmp) != bytes:
		err = ERR_FILE_CANT_WRITE
	var step := "write"
	if err == OK:
		step = "replace"
		err = _replace_profile_file(tmp, abs_p)
	if err != OK:
		var cleanup := DirAccess.remove_absolute(tmp)
		if cleanup != OK:
			push_error("[MaiBot] temporary profile cleanup failed error=%d" % cleanup)
		return _profile_save_error(step, err)
	_profile_write_count += 1
	return OK


func _load_resident_profile(rid: String) -> void:
	var clean_rid := rid.strip_edges().to_lower()
	bound_resident_id = clean_rid if _is_valid_resident_id(clean_rid) else "clover"
	host_address = ClientScript.DEFAULT_HOST_ADDRESS
	selected_bot_id = ""
	client_id = ""
	share_game_facts = true
	allow_game_actions = false
	proactive_enabled = true
	desktop_screen_read = false
	desktop_app_read = false
	confirm_before_desktop_send = true
	selected_screen_index = -1
	_screen_read_target = ""
	_app_read_target = ""
	_pending_desktop_confirm.clear()
	_clear_preapproved_screen()
	_reading_screen_started_sec = -1.0
	_invalidate_bg_jobs()
	_messages.clear()
	_pending_drafts.clear()
	_seen_message_ids.clear()
	_evicted_message_ids.clear()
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
				var dov: Variant = d.get("desktop_options", {})
				if dov is Dictionary:
					var dod := dov as Dictionary
					confirm_before_desktop_send = bool(dod.get("confirm_before_desktop_send", true))
					selected_screen_index = int(dod.get("selected_screen_index", -1))
				_conversation_key = String(d.get("conversation_key", ""))
				var mv_arr: Variant = d.get("messages", [])
				if mv_arr is Array:
					for index in range(maxi(0, mv_arr.size() - MAX_MESSAGES), mv_arr.size()):
						var item: Variant = mv_arr[index]
						if item is Dictionary:
							var md := (item as Dictionary).duplicate(true)
							var mid := String(md.get("id", ""))
							var mtxt := ContextScript.strip_context_from_display_text(String(md.get("text", "")))
							if mtxt.is_empty() or _seen_message_ids.has(mid):
								continue
							md["text"] = mtxt
							md["pending"] = false
							_messages.append(md)
							if not mid.is_empty():
								_seen_message_ids[mid] = true
	if not ClientScript.is_valid_uuid_n(client_id):
		client_id = ClientScript.generate_uuid_n()
	_sync_gateway_permissions()
	messages_changed.emit()
	permissions_changed.emit()


func _seed_life_serial_cursor() -> void:
	_last_seen_life_serial = -1
	if kernel != null and is_instance_valid(kernel):
		var vil: Variant = _main_villagers()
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


func get_available_screens() -> Array[Dictionary]:
	if not screens_override.is_empty():
		var out_ov: Array[Dictionary] = []
		for sv in screens_override:
			if sv is Dictionary:
				out_ov.append((sv as Dictionary).duplicate(true))
		return out_ov
	return DesktopCapsScript.list_screens()


func get_resolved_screen_index() -> int:
	var screens := get_available_screens()
	if screens.is_empty():
		return maxi(0, selected_screen_index) if selected_screen_index >= 0 else 0
	if selected_screen_index >= 0:
		for sc in screens:
			if int(sc.get("index", -1)) == selected_screen_index:
				return selected_screen_index
	for sc in screens:
		if bool(sc.get("primary", false)):
			return int(sc.get("index", 0))
	return int(screens[0].get("index", 0))


func get_selected_screen_label() -> String:
	var screens := get_available_screens()
	if screens.is_empty():
		return "主屏" if selected_screen_index < 0 else ("屏幕%d" % (selected_screen_index + 1))
	var target_idx := get_resolved_screen_index()
	for sc in screens:
		if int(sc.get("index", -1)) == target_idx:
			return String(sc.get("label", "主屏"))
	return "主屏"


func set_selected_screen_index(idx: int) -> Dictionary:
	if idx < 0:
		selected_screen_index = -1
		_save_resident_profile()
		permissions_changed.emit()
		return {"ok": true, "screen_index": -1, "label": get_selected_screen_label()}
	var screens := get_available_screens()
	var valid := false
	for sc in screens:
		if int(sc.get("index", -1)) == idx:
			valid = true
			break
	if not valid:
		return {"ok": false, "error": "指定的屏幕不可用"}
	selected_screen_index = idx
	_save_resident_profile()
	permissions_changed.emit()
	return {"ok": true, "screen_index": selected_screen_index, "label": get_selected_screen_label()}


func cycle_selected_screen() -> Dictionary:
	var screens := get_available_screens()
	if screens.size() <= 1:
		selected_screen_index = -1
		return {"ok": false, "error": "当前仅检测到 1 块屏幕"}
	var cur_idx := get_resolved_screen_index()
	var pos := 0
	for i in range(screens.size()):
		if int(screens[i].get("index", -1)) == cur_idx:
			pos = i
			break
	var next_sc := screens[(pos + 1) % screens.size()]
	selected_screen_index = int(next_sc.get("index", 0))
	_save_resident_profile()
	permissions_changed.emit()
	return {
		"ok": true,
		"screen_index": selected_screen_index,
		"label": String(next_sc.get("label", "主屏")),
		"detail": String(next_sc.get("detail", "主屏")),
	}


func set_confirm_before_desktop_send(enabled: bool) -> void:
	confirm_before_desktop_send = enabled
	_save_resident_profile()
	permissions_changed.emit()


func open_screen_permission_settings() -> Dictionary:
	return DesktopCapsScript.open_screen_permission_settings()


func has_pending_desktop_confirm() -> bool:
	return not _pending_desktop_confirm.is_empty()


func get_pending_desktop_confirm() -> Dictionary:
	if _pending_desktop_confirm.is_empty():
		return {}
	var out := _pending_desktop_confirm.duplicate(true)
	var to_s := float(out.get("timeout_sec", 0.0))
	if to_s > 0.0:
		var elapsed := maxf(0.0, _runtime_sec - float(out.get("created_sec", _runtime_sec)))
		out["remaining_sec"] = maxf(0.0, to_s - elapsed)
	else:
		out["remaining_sec"] = -1.0
	return out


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
		var all_ids: Array[String] = ["clover", "starter_uchi"]
		var live_v: Variant = null
		if kernel.has_method("list_playable_residents"):
			live_v = kernel.call("list_playable_residents")
		elif kernel.has_method("list_resident_ids"):
			live_v = kernel.call("list_resident_ids")
		if live_v is Array:
			for rid_v in (live_v as Array):
				var rs := String(rid_v).strip_edges().to_lower()
				if not rs.is_empty() and not all_ids.has(rs):
					all_ids.append(rs)
		for rid_i in all_ids:
			if rid_i == bound_resident_id:
				continue
			gw.call("set_companion_permissions", rid_i, {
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
	if kernel.has_method("get_resident_display_name"):
		var dn := String(kernel.call("get_resident_display_name", bound_resident_id)).strip_edges()
		if not dn.is_empty():
			return dn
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
	if kernel.has_method("get_resident_actor"):
		var ra: Variant = kernel.call("get_resident_actor", bound_resident_id)
		if ra is ValleyResidentActor and is_instance_valid(ra):
			return ra as ValleyResidentActor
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
	if not _is_valid_resident_id(clean) or clean == bound_resident_id:
		return
	if _save_resident_profile() != OK:
		return
	disconnect_companion()
	# Clear active login session on identity switch so credentials never cross identities
	logout()
	presenter.reset()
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
	if not allowed:
		_invalidate_bg_jobs("screen", "已关闭屏幕感知授权")
		_clear_preapproved_screen()
		_clear_pending_desktop_confirm("已关闭屏幕感知授权", "screen")
		_reset_reading_screen()
	if client != null and client.is_connecting_or_active():
		_discard_pending_drafts()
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
	if not allowed:
		_invalidate_bg_jobs("apps", "已关闭应用感知授权")
		_clear_pending_desktop_confirm("已关闭应用感知授权", "apps")
	permissions_changed.emit()
	return {"ok": true, "enabled": desktop_app_read}


func revoke_all_desktop_permissions() -> void:
	var had_screen := desktop_screen_read
	_invalidate_bg_jobs("", "已撤回桌面感知授权")
	_clear_preapproved_screen()
	_clear_pending_desktop_confirm("已撤回桌面感知授权")
	desktop_screen_read = false
	desktop_app_read = false
	_screen_read_target = ""
	_app_read_target = ""
	remote_screen_enabled = false
	reading_screen = false
	_reading_screen_started_sec = -1.0
	if had_screen and client != null and client.is_connecting_or_active():
		_discard_pending_drafts()
		_restart_for_screen_permission = true
		client.disconnect_pet(false)
		_start_ws_connection(true)
	permissions_changed.emit()


# =============================================================================
# Login, Bot Selection & Connection Lifecycle
# =============================================================================
static func is_connection_supported() -> bool:
	return not OS.has_feature("web")


func login(raw_addr: String, password: String) -> Dictionary:
	if not is_connection_supported():
		last_error = "网页版暂不支持直连麦麦，请使用桌面端"
		login_finished.emit(false, last_error)
		status_changed.emit(ClientScript.ConnState.DISCONNECTED, "仅桌面端支持")
		return {"ok": false, "error": last_error}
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
	_invalidate_bg_jobs("", "已登出")
	_clear_preapproved_screen()
	_clear_pending_desktop_confirm("已登出")
	signed_in = false
	logging_in = false
	sending = false
	bots.clear()
	remote_screen_enabled = false
	reading_screen = false
	_reading_screen_started_sec = -1.0
	desktop_screen_read = false
	desktop_app_read = false
	_screen_read_target = ""
	_app_read_target = ""
	_clear_activity()
	presenter.reset()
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
	_invalidate_bg_jobs("", "已切换 Bot")
	_clear_preapproved_screen()
	_clear_pending_desktop_confirm("已切换 Bot")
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
	if not is_connection_supported():
		return false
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
	_evicted_message_ids.clear()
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
	_invalidate_bg_jobs("", "连接已断开")
	_clear_preapproved_screen()
	_clear_pending_desktop_confirm("连接已断开")
	if client != null:
		client.disconnect_pet(true)
		client.cancel_requests()
		logging_in = false
	_discard_pending_drafts()
	remote_screen_enabled = false
	reading_screen = false
	_reading_screen_started_sec = -1.0
	sending = false
	_clear_activity()
	presenter.reset()


func is_ready() -> bool:
	return client != null and client.is_ready()


func has_live_agent_connection() -> bool:
	if is_ready():
		return true
	if kernel != null and is_instance_valid(kernel):
		var gw: Variant = kernel.get("resident_gateway")
		if gw != null and gw.has_method("is_resident_ai_online") and bool(gw.call("is_resident_ai_online", bound_resident_id)):
			return true
	return false


func get_status_label() -> String:
	if not is_connection_supported():
		return "仅桌面端支持"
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
func send_user_message(raw_text: String, extra_wire_headers: PackedStringArray = PackedStringArray()) -> Dictionary:
	var clean := raw_text.strip_edges()
	if clean.is_empty():
		return {"ok": false, "error": "请输入消息内容"}
	if not is_ready():
		last_error = "请先连接 MaiBot 后再发送"
		return {"ok": false, "error": last_error}
	if sending:
		return {"ok": false, "error": "上一条消息正在发送中"}

	var snap: Dictionary = {}
	if share_game_facts and kernel != null and is_instance_valid(kernel):
		snap = ContextScript.build_snapshot(kernel, bound_resident_id)
	var wire_text := ContextScript.attach_context_to_wire_text(clean, snap, extra_wire_headers)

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
	_pending_drafts[req_id] = {"draft_id": draft_key, "text": clean, "conv_key": _conversation_key, "sent_sec": _runtime_sec}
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


func _capture_for_selected_screen() -> Dictionary:
	var target_idx := get_resolved_screen_index()
	var screen_lbl := get_selected_screen_label()
	if capture_provider.is_valid():
		var raw_ack: Dictionary
		if capture_provider.get_argument_count() >= 1:
			raw_ack = capture_provider.call(target_idx) as Dictionary
		else:
			raw_ack = capture_provider.call() as Dictionary
		if raw_ack.has("error") and not String(raw_ack["error"]).is_empty():
			return {"ok": false, "error": String(raw_ack["error"]), "needs_macos_permission": false}
		var res_d: Dictionary = raw_ack.get("result", {}) as Dictionary
		var b64 := String(res_d.get("base64", ""))
		if b64.is_empty():
			return {"ok": false, "error": DesktopCapsScript.PREFIX_CAPTURE + DesktopCapsScript.ERR_SCREEN_EMPTY, "needs_macos_permission": false}
		var png_bytes: PackedByteArray = Marshalls.base64_to_raw(b64)
		var w := int(res_d.get("width", 0))
		var h := int(res_d.get("height", 0))
		if (w <= 0 or h <= 0) and not png_bytes.is_empty():
			var tmp_img := Image.new()
			if tmp_img.load_png_from_buffer(png_bytes) == OK:
				w = tmp_img.get_width()
				h = tmp_img.get_height()
		return {
			"ok": true,
			"png": png_bytes,
			"base64": b64,
			"captured_at": String(res_d.get("captured_at", "")),
			"width": w,
			"height": h,
			"screen_index": target_idx,
			"screen_label": screen_lbl,
			"ack_result": res_d,
		}
	var shot: Dictionary = DesktopCapsScript.capture_screen(selected_screen_index)
	if not bool(shot.get("ok", false)):
		return {
			"ok": false,
			"error": DesktopCapsScript.PREFIX_CAPTURE + String(shot.get("error", DesktopCapsScript.ERR_SCREEN_UNSUPPORTED)),
			"needs_macos_permission": bool(shot.get("needs_macos_permission", false)),
		}
	var ack := DesktopCapsScript.build_screen_ack_from_capture(shot)
	var ack_res_d: Dictionary = ack.get("result", {}) as Dictionary
	return {
		"ok": true,
		"png": shot["png"] as PackedByteArray,
		"base64": String(ack_res_d.get("base64", "")),
		"captured_at": String(shot.get("captured_at", "")),
		"width": int(shot.get("width", 0)),
		"height": int(shot.get("height", 0)),
		"screen_index": int(shot.get("screen_index", target_idx)),
		"screen_label": screen_lbl,
		"ack_result": ack_res_d,
	}


func _read_apps_for_companion() -> Dictionary:
	if applications_provider.is_valid():
		var raw_ack: Dictionary = applications_provider.call() as Dictionary
		if raw_ack.has("error") and not String(raw_ack["error"]).is_empty():
			return {"ok": false, "error": String(raw_ack["error"])}
		var res_d: Dictionary = raw_ack.get("result", {}) as Dictionary
		return {"ok": true, "items": res_d.get("items", [])}
	var apps: Dictionary = DesktopCapsScript.read_running_applications()
	if not bool(apps.get("ok", false)):
		return {"ok": false, "error": DesktopCapsScript.PREFIX_APPLICATIONS + String(apps.get("error", ""))}
	return {"ok": true, "items": apps.get("items", [])}


func _set_reading_screen(reading: bool, err_text: String = "") -> void:
	if reading:
		if not reading_screen or _reading_screen_started_sec < 0.0:
			_reading_screen_started_sec = _runtime_sec
	else:
		_reading_screen_started_sec = -1.0
	reading_screen = reading
	if not err_text.is_empty():
		last_error = err_text
	screen_state_changed.emit(remote_screen_enabled, reading_screen, err_text)


func _reset_reading_screen(err_text: String = "") -> void:
	if reading_screen or not err_text.is_empty():
		_set_reading_screen(false, err_text)
	else:
		_reading_screen_started_sec = -1.0


func _has_inflight_bg_job(job_kind: String) -> bool:
	for entry in _desktop_bg_jobs:
		if not bool(entry.get("invalidated", false)) and String(entry.get("kind", "")) == job_kind:
			return true
	return false


func _invalidate_bg_jobs(category: String = "", reject_reason: String = "") -> void:
	_desktop_job_gen += 1
	for entry in _desktop_bg_jobs:
		if bool(entry.get("invalidated", false)):
			continue
		var ekind := String(entry.get("kind", ""))
		var match_cat := (
			category.is_empty()
			or (category == "screen" and ekind in ["manual_screen", "remote_screen"])
			or (category == "apps" and ekind in ["manual_apps", "remote_apps"])
		)
		if not match_cat:
			continue
		entry["invalidated"] = true
		var cid := String(entry.get("cmd_id", ""))
		if not cid.is_empty() and not reject_reason.is_empty() and client != null and client.is_ready():
			client.send_ack(cid, null, reject_reason)


func _drain_bg_jobs_on_shutdown() -> void:
	_desktop_job_gen += 1
	for entry in _desktop_bg_jobs:
		entry["invalidated"] = true
		var job_v: Variant = entry.get("job", {})
		if job_v is Dictionary:
			DesktopCapsScript.wait_job(job_v as Dictionary)
	_desktop_bg_jobs.clear()


func _poll_desktop_bg_jobs() -> void:
	if _desktop_bg_jobs.is_empty():
		return
	var idx := 0
	while idx < _desktop_bg_jobs.size():
		var entry: Dictionary = _desktop_bg_jobs[idx]
		var job_d: Dictionary = entry.get("job", {}) as Dictionary
		var polled := DesktopCapsScript.poll_job(job_d)
		if not bool(polled.get("done", false)):
			idx += 1
			continue
		_desktop_bg_jobs.remove_at(idx)
		if bool(entry.get("invalidated", false)) or int(entry.get("gen", -1)) != _desktop_job_gen:
			continue
		if String(entry.get("target_key", "")) != _current_target_key():
			continue
		var res_d: Dictionary = polled.get("result", {}) as Dictionary
		var ekind := String(entry.get("kind", ""))
		match ekind:
			"manual_screen":
				_finish_manual_screen_capture(res_d)
			"remote_screen":
				_finish_remote_screen_capture(String(entry.get("cmd_id", "")), res_d)
			"manual_apps":
				_finish_manual_apps_read(res_d)
			"remote_apps":
				_finish_remote_apps_read(String(entry.get("cmd_id", "")), res_d)


func _clear_preapproved_screen() -> void:
	# The caller may still own the approved dictionary while sending its one-shot ack.
	_preapproved_screen_ack = {}
	_preapproved_screen_expires_sec = 0.0


func _clear_pending_desktop_confirm(reject_reason: String = "", only_kind: String = "") -> void:
	if _pending_desktop_confirm.is_empty():
		return
	if not only_kind.is_empty() and String(_pending_desktop_confirm.get("kind", "")) != only_kind:
		return
	var prev := _pending_desktop_confirm
	_pending_desktop_confirm = {}
	if String(prev.get("source", "")) == "remote_cmd" and not reject_reason.is_empty():
		var cid := String(prev.get("cmd_id", ""))
		if not cid.is_empty() and client != null and client.is_ready():
			client.send_ack(cid, null, reject_reason)
		if String(prev.get("kind", "")) == "screen":
			_reset_reading_screen()
	desktop_confirm_changed.emit({})


func _finish_manual_screen_capture(cap: Dictionary) -> Dictionary:
	if not is_ready() or not is_screen_read_authorized_for_active_target() or not remote_screen_enabled:
		return {"ok": false, "error": "屏幕感知状态已变更"}
	if not bool(cap.get("ok", false)):
		var err_s := String(cap.get("error", DesktopCapsScript.ERR_SCREEN_EMPTY))
		last_error = err_s
		screen_state_changed.emit(remote_screen_enabled, reading_screen, err_s)
		return {
			"ok": false,
			"error": err_s,
			"needs_macos_permission": bool(cap.get("needs_macos_permission", false)),
		}
	_pending_desktop_confirm = {
		"kind": "screen",
		"source": "manual_read",
		"cmd_id": "",
		"png": cap["png"],
		"base64": String(cap.get("base64", "")),
		"captured_at": String(cap.get("captured_at", "")),
		"width": int(cap.get("width", 0)),
		"height": int(cap.get("height", 0)),
		"screen_index": int(cap.get("screen_index", 0)),
		"screen_label": String(cap.get("screen_label", "主屏")),
		"ack_result": cap["ack_result"],
		"created_sec": _runtime_sec,
		"timeout_sec": 0.0,
	}
	desktop_confirm_changed.emit(get_pending_desktop_confirm())
	return {"ok": true, "pending_confirm": true}


func _finish_remote_screen_capture(cmd_id: String, cap: Dictionary) -> void:
	if not is_ready():
		return
	if not is_screen_read_authorized_for_active_target():
		client.send_ack(cmd_id, null, "请在设置中允许读取主屏")
		_reset_reading_screen()
		return
	if not bool(cap.get("ok", false)):
		var err_s := String(cap.get("error", DesktopCapsScript.PREFIX_CAPTURE + DesktopCapsScript.ERR_SCREEN_EMPTY))
		client.send_ack(cmd_id, null, err_s)
		_reset_reading_screen(err_s)
		return
	if confirm_before_desktop_send:
		if not _pending_desktop_confirm.is_empty():
			_clear_pending_desktop_confirm("被新的截屏请求替代")
		_pending_desktop_confirm = {
			"kind": "screen",
			"source": "remote_cmd",
			"cmd_id": cmd_id,
			"png": cap["png"],
			"base64": String(cap.get("base64", "")),
			"captured_at": String(cap.get("captured_at", "")),
			"width": int(cap.get("width", 0)),
			"height": int(cap.get("height", 0)),
			"screen_index": int(cap.get("screen_index", 0)),
			"screen_label": String(cap.get("screen_label", "主屏")),
			"ack_result": cap["ack_result"],
			"created_sec": _runtime_sec,
			"timeout_sec": REMOTE_SCREEN_CONFIRM_TIMEOUT_SEC,
		}
		desktop_confirm_changed.emit(get_pending_desktop_confirm())
		return
	client.send_ack(cmd_id, cap.get("ack_result", {}))


func _finish_manual_apps_read(res: Dictionary) -> Dictionary:
	if not is_ready() or not is_app_read_authorized_for_active_target():
		return {"ok": false, "error": "应用感知状态已变更"}
	if sending:
		return {"ok": false, "error": "上一条消息正在发送中"}
	if not bool(res.get("ok", false)):
		last_error = String(res.get("error", "无法读取运行中的应用"))
		return {"ok": false, "error": last_error}
	var items: Array = res.get("items", []) as Array
	var summary := DesktopCapsScript.summarize_running_applications(items, 8)
	var entries: Array = summary.get("entries", []) as Array
	var summary_text := String(summary.get("summary_text", "")).strip_edges()
	var total_n := int(summary.get("total_count", items.size()))
	if summary_text.is_empty():
		last_error = "未检测到可分享的运行中应用"
		return {"ok": false, "error": last_error}
	if confirm_before_desktop_send:
		_pending_desktop_confirm = {
			"kind": "apps",
			"source": "manual_share",
			"entries": entries,
			"summary_text": summary_text,
			"total_count": total_n,
			"titled_count": int(summary.get("titled_count", 0)),
			"created_sec": _runtime_sec,
			"timeout_sec": 0.0,
		}
		desktop_confirm_changed.emit(get_pending_desktop_confirm())
		return {"ok": true, "pending_confirm": true}
	return _send_apps_share_message(summary_text, total_n)


func _finish_remote_apps_read(cmd_id: String, res: Dictionary) -> void:
	if not is_ready():
		return
	if not is_app_read_authorized_for_active_target():
		client.send_ack(cmd_id, null, "请在设置中允许读取运行中的应用")
		return
	if not bool(res.get("ok", false)):
		client.send_ack(cmd_id, null, String(res.get("error", "")))
	else:
		client.send_ack(cmd_id, {"items": res.get("items", [])})


func trigger_screen_read() -> Dictionary:
	if not is_ready():
		return {"ok": false, "error": "尚未连接 MaiBot"}
	if not is_screen_read_authorized_for_active_target():
		return {"ok": false, "error": "请先在设置中允许屏幕感知"}
	if not remote_screen_enabled:
		return {"ok": false, "error": "请在 MaiBot WebUI 开启「允许读取桌面」"}
	if reading_screen:
		return {"ok": false, "error": "正在读取屏幕"}
	if has_pending_desktop_confirm():
		return {"ok": false, "error": "请先处理当前待确认的桌面发送"}
	if _has_inflight_bg_job("manual_screen"):
		return {"ok": false, "error": "正在处理上一帧截屏，请稍候"}
	if confirm_before_desktop_send:
		if capture_provider.is_valid() or not async_desktop_caps_enabled or not DesktopCapsScript.can_use_worker_threads():
			var cap := _capture_for_selected_screen()
			return _finish_manual_screen_capture(cap)
		var grab := DesktopCapsScript.grab_screen_image(selected_screen_index)
		if not bool(grab.get("ok", false)):
			var err_s := DesktopCapsScript.PREFIX_CAPTURE + String(grab.get("error", DesktopCapsScript.ERR_SCREEN_EMPTY))
			last_error = err_s
			return {
				"ok": false,
				"error": err_s,
				"needs_macos_permission": bool(grab.get("needs_macos_permission", false)),
			}
		var job := DesktopCapsScript.submit_encode_screen_job(
			grab["image"] as Image,
			int(grab.get("screen_index", get_resolved_screen_index())),
			get_selected_screen_label(),
			int(grab.get("screen_width", 0)),
			int(grab.get("screen_height", 0))
		)
		_desktop_bg_jobs.append({
			"kind": "manual_screen",
			"cmd_id": "",
			"gen": _desktop_job_gen,
			"target_key": _current_target_key(),
			"job": job,
			"invalidated": false,
		})
		return {"ok": true, "pending_async": true}
	return _dispatch_remote_screen_read()


func _dispatch_remote_screen_read() -> Dictionary:
	_set_reading_screen(true, "")
	var sent := client.request_screen_read()
	if not sent:
		_clear_preapproved_screen()
		_set_reading_screen(false, "请求读屏失败")
		return {"ok": false, "error": "请求读屏失败"}
	return {"ok": true}


func trigger_apps_share() -> Dictionary:
	if not is_ready():
		return {"ok": false, "error": "尚未连接 MaiBot"}
	if not is_app_read_authorized_for_active_target():
		return {"ok": false, "error": "请先在设置中允许应用感知"}
	if sending:
		return {"ok": false, "error": "上一条消息正在发送中"}
	if has_pending_desktop_confirm():
		return {"ok": false, "error": "请先处理当前待确认的桌面发送"}
	if _has_inflight_bg_job("manual_apps"):
		return {"ok": false, "error": "正在读取运行中的应用，请稍候"}
	if applications_provider.is_valid() or not async_desktop_caps_enabled or not DesktopCapsScript.can_use_worker_threads():
		var res := _read_apps_for_companion()
		return _finish_manual_apps_read(res)
	var job := DesktopCapsScript.submit_read_applications_job()
	_desktop_bg_jobs.append({
		"kind": "manual_apps",
		"cmd_id": "",
		"gen": _desktop_job_gen,
		"target_key": _current_target_key(),
		"job": job,
		"invalidated": false,
	})
	return {"ok": true, "pending_async": true}


func _send_apps_share_message(summary_text: String, total_count: int) -> Dictionary:
	var hdr := ContextScript.format_desktop_apps_header(summary_text, total_count)
	var extra := PackedStringArray()
	if not hdr.is_empty():
		extra.append(hdr)
	return send_user_message("看看我现在在用什么应用吧～", extra)


func approve_pending_desktop_confirm() -> Dictionary:
	if _pending_desktop_confirm.is_empty():
		return {"ok": false, "error": "当前没有待确认的桌面发送"}
	var cur := _pending_desktop_confirm
	_pending_desktop_confirm = {}
	desktop_confirm_changed.emit({})
	var kind := String(cur.get("kind", ""))
	var source := String(cur.get("source", ""))
	if kind == "screen":
		if not is_ready():
			return {"ok": false, "error": "尚未连接 MaiBot"}
		if not is_screen_read_authorized_for_active_target():
			if source == "remote_cmd":
				client.send_ack(String(cur.get("cmd_id", "")), null, "请在设置中允许读取主屏")
			return {"ok": false, "error": "屏幕感知授权已关闭"}
		var ack_res_d: Dictionary = cur.get("ack_result", {}) as Dictionary
		if source == "remote_cmd":
			var cid := String(cur.get("cmd_id", ""))
			var sent_ok := client.send_ack(cid, ack_res_d)
			return {"ok": sent_ok, "error": "" if sent_ok else "发送截屏回执失败"}
		# Manual read: cache exact approved frame (single-use) then ask MaiBot to read screen
		if not remote_screen_enabled:
			return {"ok": false, "error": "请在 MaiBot WebUI 开启「允许读取桌面」"}
		_preapproved_screen_ack = ack_res_d.duplicate(true)
		_preapproved_screen_expires_sec = _runtime_sec + PREAPPROVED_SCREEN_TTL_SEC
		return _dispatch_remote_screen_read()
	if kind == "apps":
		if not is_ready():
			return {"ok": false, "error": "尚未连接 MaiBot"}
		if not is_app_read_authorized_for_active_target():
			return {"ok": false, "error": "应用感知授权已关闭"}
		return _send_apps_share_message(String(cur.get("summary_text", "")), int(cur.get("total_count", 0)))
	return {"ok": false, "error": "未知的确认类型"}


func reject_pending_desktop_confirm(reason: String = "用户取消了本次发送") -> Dictionary:
	if _pending_desktop_confirm.is_empty():
		return {"ok": false, "error": "当前没有待确认的桌面发送"}
	_clear_pending_desktop_confirm(reason)
	return {"ok": true}


# =============================================================================
# Main Tick Loop (client poll + presenter timer + low-intrusion proactive moments)
# =============================================================================
func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	_runtime_sec += dt
	_poll_desktop_bg_jobs()
	if not _preapproved_screen_ack.is_empty() and _runtime_sec >= _preapproved_screen_expires_sec:
		_clear_preapproved_screen()
	if not _pending_desktop_confirm.is_empty():
		var to_s := float(_pending_desktop_confirm.get("timeout_sec", 0.0))
		if to_s > 0.0 and (_runtime_sec - float(_pending_desktop_confirm.get("created_sec", _runtime_sec))) >= to_s:
			_clear_pending_desktop_confirm("截屏确认已超时，已取消发送")
	if reading_screen and _reading_screen_started_sec >= 0.0 and (_runtime_sec - _reading_screen_started_sec) >= SCREEN_READ_WATCHDOG_SEC:
		_clear_preapproved_screen()
		_set_reading_screen(false, "读屏响应超时，请稍后重试")
	if not _pending_drafts.is_empty():
		var expired_reqs: Array[String] = []
		for r_id_v in _pending_drafts.keys():
			var r_id := String(r_id_v)
			var pinfo := _pending_drafts[r_id] as Dictionary
			var sent_t := float(pinfo.get("sent_sec", _runtime_sec))
			if (_runtime_sec - sent_t) >= CHAT_SEND_WATCHDOG_SEC:
				expired_reqs.append(r_id)
		if not expired_reqs.is_empty():
			for r_id in expired_reqs:
				var pinfo := _pending_drafts[r_id] as Dictionary
				_remove_message_by_id(String(pinfo.get("draft_id", "")))
				_pending_drafts.erase(r_id)
			sending = not _pending_drafts.is_empty()
			last_error = "发送超时，请重试"
			messages_changed.emit()
	if client != null:
		client.poll(dt)
	presenter.tick(dt)
	_proactive_check_acc += dt
	if _proactive_check_acc >= 0.5:
		_proactive_check_acc = 0.0
		_poll_real_island_moments()
	if _profile_dirty:
		_save_resident_profile()


func _poll_real_island_moments() -> void:
	if kernel == null or not is_instance_valid(kernel):
		return
	var onb: Variant = kernel.get("onboarding")
	if bool(kernel.get("_startup_select_mode")) or onb == null or String(onb.get("phase")) != "active":
		return
	var vil: Variant = _main_villagers()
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
	# Consume the whole interval once, including events suppressed while offline or busy.
	_last_seen_life_serial = cur_serial
	if not has_live_agent_connection():
		return
	if not proactive_enabled:
		return
	# Low-intrusion suppression: never interrupt active thinking/talking, recent chat, or deep sleep
	var is_sleeping := (bound_resident_id == "clover" and String(life.mode) != "awake")
	if not is_sleeping and kernel.has_method("get_resident_body"):
		var r_body: Variant = kernel.call("get_resident_body", bound_resident_id)
		if r_body != null and String(r_body.get("mode")) != "awake":
			is_sleeping = true
	if not is_sleeping:
		var aut_m: Variant = kernel.get("autonomy")
		if aut_m != null and aut_m.has_method("is_partner_sleeping_in_cabin") and bool(aut_m.call("is_partner_sleeping_in_cabin", bound_resident_id)):
			is_sleeping = true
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
	if not has_live_agent_connection():
		return
	var eid := int(moment.get("entry_id", 0))
	var mid := "moment_%s_%d" % [bound_resident_id, eid]
	var text_s := String(moment.get("text", "")).strip_edges()
	if text_s.is_empty() or _seen_message_ids.has(mid):
		return
	_last_proactive_sec = _runtime_sec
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
	_profile_dirty = true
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
		_reading_screen_started_sec = -1.0
		_clear_activity()
	elif next_state == ClientScript.ConnState.READY:
		last_error = ""
		client.request_history()
	else:
		_discard_pending_drafts()
		_invalidate_bg_jobs("", "连接已断开")
		_clear_preapproved_screen()
		_clear_pending_desktop_confirm("连接已断开")
		remote_screen_enabled = false
		reading_screen = false
		_reading_screen_started_sec = -1.0
		_clear_activity()
		presenter.reset()
		if next_state in [ClientScript.ConnState.RECONNECTING, ClientScript.ConnState.REJECTED]:
			last_error = detail
	status_changed.emit(next_state, detail)


func _on_client_chat_receipt(ok: bool, receipt: Dictionary, error_text: String) -> void:
	sending = false
	var req_id := String(receipt.get("request_id", ""))
	var pending_info: Dictionary = _pending_drafts.get(req_id, {}) as Dictionary
	_pending_drafts.erase(req_id)
	if not is_ready() or pending_info.is_empty() or String(pending_info.get("conv_key", "")) != _conversation_key:
		return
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
	_profile_dirty = true
	messages_changed.emit()


func _on_client_command_received(cmd: Dictionary) -> void:
	if not is_ready():
		return
	var cmd_conn_id := String(cmd.get("connection_id", "")).strip_edges()
	if not cmd_conn_id.is_empty() and client != null and cmd_conn_id != client.connection_id:
		return
	var cmd_bot_id := String(cmd.get("bot_id", "")).strip_edges()
	if not cmd_bot_id.is_empty() and not selected_bot_id.is_empty() and cmd_bot_id != selected_bot_id:
		return
	var cmd_rid := String(cmd.get("resident_id", "")).strip_edges().to_lower()
	if not cmd_rid.is_empty() and cmd_rid != bound_resident_id:
		return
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
			if mid.is_empty():
				mid = "cmd_%s" % cmd_id if not cmd_id.is_empty() else "bot_%s" % ClientScript.generate_uuid_n()
			if _seen_message_ids.has(mid):
				client.send_ack(cmd_id, {})
				return
			_seen_message_ids[mid] = true
			_messages.append({
				"id": mid,
				"who": "bot",
				"text": txt,
				"timestamp_unix": int(Time.get_unix_time_from_system()),
				"pending": false,
			})
			_trim_messages()
			if not chat_view_open:
				unread_count += 1
			_profile_dirty = true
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
			if not remote_screen_enabled:
				_clear_preapproved_screen()
			var next_rd := bool(cmd.get("busy", false)) or bool(cmd.get("reading", false))
			if next_rd and (not reading_screen or _reading_screen_started_sec < 0.0):
				_reading_screen_started_sec = _runtime_sec
			elif not next_rd:
				_reading_screen_started_sec = -1.0
			reading_screen = next_rd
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
		_reset_reading_screen()
		return
	if not _preapproved_screen_ack.is_empty() and _runtime_sec < _preapproved_screen_expires_sec:
		var approved := _preapproved_screen_ack
		_clear_preapproved_screen()
		var sent := client.send_ack(cmd_id, approved)
		print_verbose("[MaiBot] preapproved screen ack sent=%s base64_chars=%d" % [sent, String(approved["base64"]).length()])
		if not sent:
			_reset_reading_screen("发送截屏回执失败")
		return
	if capture_provider.is_valid() or not async_desktop_caps_enabled or not DesktopCapsScript.can_use_worker_threads():
		var cap := _capture_for_selected_screen()
		_finish_remote_screen_capture(cmd_id, cap)
		return
	var grab := DesktopCapsScript.grab_screen_image(selected_screen_index)
	if not bool(grab.get("ok", false)):
		var err_s := DesktopCapsScript.PREFIX_CAPTURE + String(grab.get("error", DesktopCapsScript.ERR_SCREEN_EMPTY))
		client.send_ack(cmd_id, null, err_s)
		_reset_reading_screen(err_s)
		return
	var job := DesktopCapsScript.submit_encode_screen_job(
		grab["image"] as Image,
		int(grab.get("screen_index", get_resolved_screen_index())),
		get_selected_screen_label(),
		int(grab.get("screen_width", 0)),
		int(grab.get("screen_height", 0))
	)
	_desktop_bg_jobs.append({
		"kind": "remote_screen",
		"cmd_id": cmd_id,
		"gen": _desktop_job_gen,
		"target_key": _current_target_key(),
		"job": job,
		"invalidated": false,
	})


func _handle_applications_cmd(cmd_id: String) -> void:
	if not is_app_read_authorized_for_active_target():
		client.send_ack(cmd_id, null, "请在设置中允许读取运行中的应用")
		return
	if applications_provider.is_valid() or not async_desktop_caps_enabled or not DesktopCapsScript.can_use_worker_threads():
		var res := _read_apps_for_companion()
		_finish_remote_apps_read(cmd_id, res)
		return
	var job := DesktopCapsScript.submit_read_applications_job()
	_desktop_bg_jobs.append({
		"kind": "remote_apps",
		"cmd_id": cmd_id,
		"gen": _desktop_job_gen,
		"target_key": _current_target_key(),
		"job": job,
		"invalidated": false,
	})


func _merge_history_command(cmd: Dictionary) -> void:
	var err_s := String(cmd.get("error", "")).strip_edges()
	if not err_s.is_empty():
		last_error = err_s
		return
	var items_v: Variant = cmd.get("items", [])
	if not (items_v is Array):
		return
	# Walk the newest page backwards. Even a full reconnect dump has bounded working state.
	var remote: Array[Dictionary] = []
	var history_ids := {}
	for i in range(items_v.size() - 1, -1, -1):
		if remote.size() >= MAX_MESSAGES:
			break
		var item: Variant = items_v[i]
		if not (item is Dictionary):
			continue
		var id_s := String(item.get("id", "")).strip_edges()
		if id_s.is_empty() or history_ids.has(id_s):
			continue
		var who_raw := String(item.get("who", ""))
		var txt_raw := ClientScript.extract_parts_text(item)
		var txt := ContextScript.strip_context_from_display_text(txt_raw) if who_raw == "me" else txt_raw.strip_edges()
		if txt.is_empty():
			continue
		history_ids[id_s] = true
		remote.append({
			"id": id_s,
			"who": "me" if who_raw == "me" else "bot",
			"text": txt,
			"timestamp_unix": int(item.get("timestamp", Time.get_unix_time_from_system())),
			"pending": false,
		})
	# Shared IDs anchor new messages without moving earlier local rows or a live draft.
	var positions := {}
	for i in range(_messages.size()):
		var id := String(_messages[i].get("id", ""))
		if history_ids.has(id):
			positions[id] = i
	var merged: Array[Dictionary] = []
	var cursor := 0
	for i in range(remote.size() - 1, -1, -1):
		var row := remote[i]
		var mid := String(row["id"])
		if _seen_message_ids.has(mid):
			var anchor := int(positions.get(mid, -1))
			while cursor <= anchor:
				merged.append(_messages[cursor])
				cursor += 1
			continue
		# After a long disconnect there may be no overlapping ID left.
		if positions.is_empty():
			while cursor < _messages.size():
				var local := _messages[cursor]
				if bool(local.get("pending", false)) or int(local.get("timestamp_unix", 0)) >= int(row["timestamp_unix"]):
					break
				merged.append(local)
				cursor += 1
		merged.append(row)
		_seen_message_ids[mid] = true
	merged.append_array(_messages.slice(cursor))
	if merged.size() == _messages.size():
		return
	_messages = merged
	_trim_messages()
	_profile_dirty = true
	messages_changed.emit()


func _can_drive_actor_presentation(actor: ValleyResidentActor) -> bool:
	if actor == null or not is_instance_valid(actor):
		return false
	if bool(actor.get_meta("resting_on_bed", false)) or actor.active_activity_posture == "napping":
		return false
	return true


func _apply_presenter_thinking() -> void:
	if not has_live_agent_connection():
		presenter.cancel_conversation()
		return
	var actor := get_bound_actor()
	if _can_drive_actor_presentation(actor):
		presenter.wait_for_reply(actor)


func _apply_presenter_reply(text: String) -> void:
	if not has_live_agent_connection():
		presenter.cancel_conversation()
		return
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
		var old: Dictionary = _messages.pop_front()
		var mid := String(old.get("id", ""))
		if _seen_message_ids.has(mid):
			_evicted_message_ids.append(mid)
			if _evicted_message_ids.size() > MAX_MESSAGES:
				_seen_message_ids.erase(_evicted_message_ids.pop_front())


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
		"seen_message_count": _seen_message_ids.size(),
		"profile_write_count": _profile_write_count,
		"unread_count": unread_count,
		"is_thinking": is_thinking,
		"activity_caption": activity_caption,
		"share_game_facts": share_game_facts,
		"allow_game_actions": allow_game_actions,
		"proactive_enabled": proactive_enabled,
		"desktop_screen_read": desktop_screen_read,
		"desktop_app_read": desktop_app_read,
		"confirm_before_desktop_send": confirm_before_desktop_send,
		"selected_screen_index": selected_screen_index,
		"selected_screen_label": get_selected_screen_label(),
		"has_pending_desktop_confirm": has_pending_desktop_confirm(),
		"inflight_desktop_jobs": _desktop_bg_jobs.size(),
		"remote_screen_enabled": remote_screen_enabled,
		"reading_screen": reading_screen,
		"has_session_cookie": client.has_session_cookie() if client != null else false,
	}


func shutdown() -> void:
	_drain_bg_jobs_on_shutdown()
	_clear_preapproved_screen()
	_clear_pending_desktop_confirm("客户端已关闭")
	_save_resident_profile()
	presenter.reset()
	if client != null:
		client.shutdown()
	signed_in = false
	logging_in = false
	sending = false
	reading_screen = false
	_reading_screen_started_sec = -1.0
	bots.clear()
	desktop_screen_read = false
	desktop_app_read = false
	_screen_read_target = ""
	_app_read_target = ""
