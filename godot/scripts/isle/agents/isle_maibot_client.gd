extends RefCounted
class_name IsleMaiBotClient
## Pure-GDScript implementation of the real MaiBot WebUI Host & Remote Desktop Pet protocol
## (ported from MaiBot.Connection/Host/MaiBotHostClient.cs & DesktopPet/DesktopPetConnection.cs).
##
## Protocol fidelity:
##   - HTTP Host API:
##       GET  /api/webui/auth/check
##       POST /api/webui/auth/verify  {"token": <password>}  -> captures `maibot_host_session_*` Cookie
##       GET  /api/host/bots          -> validates 32-hex `bot_id`, `name`, `status`
##       POST /api/host/bots/{bot_id}/proxy/api/webui/desktop-pet/remote/chat/{request_id}
##            with `Cookie` + `X-Desktop-Pet-Connection: <connection_id>`
##   - WebSocket Remote Desktop Pet v1:
##       ws(s)://.../api/host/bots/{bot_id}/proxy/api/webui/desktop-pet/remote/ws  (with `Cookie`)
##       Handshake: hello (version=1, client_id, capabilities.screen_read) -> hello -> ready -> ready
##       Heartbeat: periodic ping -> pong; timeout reconnects with exponential backoff (1..30s)
##       Close 4001 -> LOGIN_REQUIRED; 1008 / protocol error -> REJECTED (with 8s grace if reconnecting
##       for screen-permission refresh)
##       Inbound commands always acknowledged via {type:"ack", id, result|error}
##   - Non-blocking state machine driven by `poll(delta)` — works in graphical and headless SceneTree.

const DEFAULT_HOST_ADDRESS := "http://127.0.0.1:8001"
const AUTH_CHECK_PATH := "/api/webui/auth/check"
const AUTH_VERIFY_PATH := "/api/webui/auth/verify"
const HOST_BOTS_PATH := "/api/host/bots"
const SESSION_COOKIE_PREFIX := "maibot_host_session_"
const PROTOCOL_VERSION: int = 1
const MAX_FRAME_BYTES: int = 16 * 1024 * 1024
const HANDSHAKE_TIMEOUT_SEC: float = 15.0
const HTTP_TIMEOUT_SEC: float = 20.0
const PREVIOUS_SESSION_GRACE_SEC: float = 8.0

enum ConnState {
	DISCONNECTED,
	CONNECTING,
	READY,
	RECONNECTING,
	LOGIN_REQUIRED,
	REJECTED,
}

signal login_completed(ok: bool, bots: Array, error_text: String)
signal connection_state_changed(state: int, detail: String)
signal command_received(command: Dictionary)
signal chat_receipt_received(ok: bool, receipt: Dictionary, error_text: String)

var host_address: String = ""
var _parsed_host: Dictionary = {} # {scheme, host, port, base_path, is_tls, normalized}
var _cookie: Dictionary = {} # {name, value, expires_unix, secure, path}

var bot_id: String = ""
var client_id: String = ""
var screen_read_allowed: bool = false
var wait_for_previous_session: bool = false

var state: int = ConnState.DISCONNECTED
var state_detail: String = "未连接"
var connection_id: String = ""
var heartbeat_interval_sec: float = 15.0
var heartbeat_timeout_sec: float = 45.0

var _ws: WebSocketPeer = null
var _ws_stage: String = "idle" # idle | connecting | wait_hello | wait_ready | ready
var _ws_stage_elapsed: float = 0.0
var _ws_connect_started_sec: float = 0.0
var _ws_last_pong_sec: float = 0.0
var _ws_ping_acc: float = 0.0
var _ws_retry_sec: float = 1.0
var _ws_reconnect_left: float = 0.0
var _want_connected: bool = false
var _now_sec: float = 0.0

# Non-blocking HTTP request queue (supports concurrent login + chat without blocking main thread)
var _http_tasks: Array[Dictionary] = []
var _login_task_id: int = 0
var _next_task_id: int = 1
var _crypto: Crypto = Crypto.new()


static func generate_uuid_n() -> String:
	var c := Crypto.new()
	return c.generate_random_bytes(16).hex_encode()


static func is_valid_uuid_n(value: String) -> bool:
	var s := value.strip_edges()
	if s.length() != 32:
		return false
	for i in range(32):
		var code := s.unicode_at(i)
		var is_d := (code >= 48 and code <= 57)
		var is_lo := (code >= 97 and code <= 102)
		var is_hi := (code >= 65 and code <= 70)
		if not (is_d or is_lo or is_hi):
			return false
	return true


static func parse_host_address(raw_addr: String) -> Dictionary:
	var s := raw_addr.strip_edges()
	if s.is_empty():
		return {"ok": false, "error": "请输入有效的 WebUI 地址"}
	if "?" in s or "#" in s:
		return {"ok": false, "error": "WebUI 地址不能包含查询参数或锚点"}
	var scheme := ""
	var rest := ""
	if s.begins_with("http://"):
		scheme = "http"
		rest = s.substr(7)
	elif s.begins_with("https://"):
		scheme = "https"
		rest = s.substr(8)
	else:
		return {"ok": false, "error": "WebUI 地址须以 http:// 或 https:// 开头"}
	if "@" in rest:
		return {"ok": false, "error": "WebUI 地址不能包含用户信息"}
	var slash_i := rest.find("/")
	var authority := rest if slash_i < 0 else rest.substr(0, slash_i)
	var base_path := "" if slash_i < 0 else rest.substr(slash_i).trim_suffix("/")
	if authority.is_empty():
		return {"ok": false, "error": "请输入有效的 WebUI 主机地址"}
	var host := ""
	var port := 443 if scheme == "https" else 80
	var has_explicit_port := false
	if authority.begins_with("["):
		var rb := authority.find("]")
		if rb <= 1:
			return {"ok": false, "error": "无效的 IPv6 地址"}
		host = authority.substr(0, rb + 1)
		var after_rb := authority.substr(rb + 1)
		if not after_rb.is_empty():
			if not after_rb.begins_with(":") or not after_rb.substr(1).is_valid_int():
				return {"ok": false, "error": "无效的端口号"}
			port = int(after_rb.substr(1))
			has_explicit_port = true
	else:
		var colon_i := authority.rfind(":")
		if colon_i >= 0:
			var p_str := authority.substr(colon_i + 1)
			if p_str.is_empty() or not p_str.is_valid_int():
				return {"ok": false, "error": "无效的端口号"}
			host = authority.substr(0, colon_i)
			port = int(p_str)
			has_explicit_port = true
		else:
			host = authority
	if host.is_empty() or " " in host or port < 1 or port > 65535:
		return {"ok": false, "error": "无效的 WebUI 地址或端口"}
	var default_port := 443 if scheme == "https" else 80
	var auth_norm := ("%s:%d" % [host, port]) if (has_explicit_port and port != default_port) else host
	var normalized := "%s://%s%s" % [scheme, auth_norm, base_path]
	return {
		"ok": true,
		"scheme": scheme,
		"host": host,
		"port": port,
		"base_path": base_path,
		"is_tls": scheme == "https",
		"normalized": normalized,
	}


func configure_host(raw_addr: String) -> Dictionary:
	var parsed := parse_host_address(raw_addr)
	if not bool(parsed.get("ok", false)):
		return parsed
	var norm := String(parsed["normalized"])
	if norm != host_address:
		shutdown()
		host_address = norm
		_parsed_host = parsed
	return {"ok": true, "address": host_address}


func set_session_cookie(cookie_dict: Dictionary) -> bool:
	var cname := String(cookie_dict.get("name", "")).strip_edges()
	var cval := String(cookie_dict.get("value", ""))
	var exp_u := int(cookie_dict.get("expires_unix", 0))
	var sec := bool(cookie_dict.get("secure", false))
	var now_u := int(Time.get_unix_time_from_system())
	if not cname.begins_with(SESSION_COOKIE_PREFIX) or cval.is_empty():
		return false
	if exp_u > 0 and exp_u <= now_u:
		return false
	if sec and not bool(_parsed_host.get("is_tls", false)):
		return false
	_cookie = {
		"name": cname,
		"value": cval,
		"expires_unix": exp_u,
		"secure": sec,
		"path": "/",
	}
	return true


func get_session_cookie() -> Dictionary:
	if _cookie.is_empty():
		return {}
	var exp_u := int(_cookie.get("expires_unix", 0))
	if exp_u > 0 and exp_u <= int(Time.get_unix_time_from_system()):
		_cookie.clear()
		return {}
	return _cookie.duplicate(true)


func has_session_cookie() -> bool:
	return not get_session_cookie().is_empty()


func clear_session_cookie() -> void:
	_cookie.clear()


func _cookie_header_value() -> String:
	var ck := get_session_cookie()
	if ck.is_empty():
		return ""
	return "%s=%s" % [String(ck["name"]), String(ck["value"])]


func _full_path(subpath: String) -> String:
	var bp := String(_parsed_host.get("base_path", ""))
	if subpath.begins_with("/"):
		return bp + subpath
	return bp + "/" + subpath


func _remote_pet_path(target_bot_id: String) -> String:
	return "/api/host/bots/%s/proxy/api/webui/desktop-pet/remote" % target_bot_id


func _ws_url_for_bot(target_bot_id: String) -> String:
	var ws_scheme := "wss" if bool(_parsed_host.get("is_tls", false)) else "ws"
	var host := String(_parsed_host.get("host", ""))
	var port := int(_parsed_host.get("port", 80))
	var def_p := 443 if bool(_parsed_host.get("is_tls", false)) else 80
	var auth := ("%s:%d" % [host, port]) if port != def_p else host
	return "%s://%s%s/ws" % [ws_scheme, auth, _full_path(_remote_pet_path(target_bot_id))]


static func is_transport_supported() -> bool:
	return not OS.has_feature("web")


func is_ready() -> bool:
	return state == ConnState.READY and _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN and not connection_id.is_empty()


func is_connecting_or_active() -> bool:
	return _want_connected or state in [ConnState.CONNECTING, ConnState.READY, ConnState.RECONNECTING]


# =============================================================================
# WebUI Login & Bot Discovery Flow (GET auth/check -> POST auth/verify -> GET host/bots)
# =============================================================================
func start_login(raw_addr: String, password: String) -> Dictionary:
	if not is_transport_supported():
		var web_err := "网页版暂不支持直连 MaiBot WebUI，请使用桌面端"
		login_completed.emit(false, [], web_err)
		return {"ok": false, "error": web_err}
	var cfg := configure_host(raw_addr)
	if not bool(cfg.get("ok", false)):
		var err_s := String(cfg.get("error", "无效的地址"))
		login_completed.emit(false, [], err_s)
		return {"ok": false, "error": err_s}
	_cancel_tasks_of_kind("login")
	var task := _enqueue_http("login_check", HTTPClient.METHOD_GET, _full_path(AUTH_CHECK_PATH), {}, "", {
		"password": password,
	})
	_login_task_id = int(task["id"])
	return {"ok": true, "task_id": _login_task_id}


func _handle_login_check_done(ok: bool, status_code: int, data: Variant, err_text: String, ctx: Dictionary) -> void:
	if not ok:
		_finish_login(false, [], err_text)
		return
	if status_code == 401 or not (data is Dictionary):
		_finish_login(false, [], "WebUI 会话无效，请重新登录")
		return
	var d := data as Dictionary
	if bool(d.get("authenticated", false)):
		if bool(d.get("requires_custom_token", false)):
			_finish_login(false, [], "请先在 MaiBot WebUI 完成首次设置")
			return
		_enqueue_http("login_bots", HTTPClient.METHOD_GET, _full_path(HOST_BOTS_PATH), {}, "", {})
		return
	var pwd := String(ctx.get("password", ""))
	if pwd.strip_edges().is_empty():
		_finish_login(false, [], "请输入 MaiBot WebUI 密码")
		return
	_enqueue_http("login_verify", HTTPClient.METHOD_POST, _full_path(AUTH_VERIFY_PATH), {"token": pwd}, "", {})


func _handle_login_verify_done(ok: bool, status_code: int, data: Variant, err_text: String) -> void:
	if not ok:
		_finish_login(false, [], err_text)
		return
	if status_code == 401:
		_finish_login(false, [], "WebUI 密码无效")
		return
	if not (data is Dictionary):
		_finish_login(false, [], "MaiBot 返回了无效的响应")
		return
	var d := data as Dictionary
	if not bool(d.get("valid", false)):
		var msg := String(d.get("message", "")).strip_edges()
		_finish_login(false, [], msg if not msg.is_empty() else "WebUI 密码无效")
		return
	if bool(d.get("requires_custom_token", false)):
		_finish_login(false, [], "请先在 MaiBot WebUI 完成首次设置")
		return
	_enqueue_http("login_bots", HTTPClient.METHOD_GET, _full_path(HOST_BOTS_PATH), {}, "", {})


func _handle_login_bots_done(ok: bool, status_code: int, data: Variant, err_text: String) -> void:
	if not ok:
		_finish_login(false, [], err_text)
		return
	if status_code == 401:
		clear_session_cookie()
		_finish_login(false, [], "WebUI 会话已过期，请重新登录")
		return
	if not (data is Dictionary) or not ((data as Dictionary).get("bots") is Array):
		_finish_login(false, [], "MaiBot 返回了无效的 Bot 列表")
		return
	var bots_out: Array = []
	for row_v in ((data as Dictionary)["bots"] as Array):
		if not (row_v is Dictionary):
			continue
		var row := row_v as Dictionary
		var bid := String(row.get("bot_id", "")).strip_edges()
		if not is_valid_uuid_n(bid):
			_finish_login(false, [], "宿主返回了无效的 Bot ID")
			return
		bots_out.append({
			"id": bid,
			"name": String(row.get("name", bid)),
			"status": String(row.get("status", "stopped")),
		})
	_finish_login(true, bots_out, "")


func _finish_login(ok: bool, bots: Array, error_text: String) -> void:
	_login_task_id = 0
	login_completed.emit(ok, bots, error_text)


# =============================================================================
# Remote Desktop Pet WebSocket Lifecycle & Messaging
# =============================================================================
func connect_pet(p_bot_id: String, p_client_id: String, p_screen_read_allowed: bool = false, p_wait_prev: bool = false) -> Dictionary:
	if not is_transport_supported():
		return {"ok": false, "error": "网页版暂不支持直连 MaiBot WebUI，请使用桌面端"}
	if _parsed_host.is_empty():
		return {"ok": false, "error": "请先配置并登录 MaiBot WebUI"}
	if not is_valid_uuid_n(p_bot_id) or not is_valid_uuid_n(p_client_id):
		return {"ok": false, "error": "Bot 和客户端 ID 必须是 32 位十六进制 UUID"}
	disconnect_pet(false)
	bot_id = p_bot_id.strip_edges()
	client_id = p_client_id.strip_edges()
	screen_read_allowed = p_screen_read_allowed
	wait_for_previous_session = p_wait_prev
	_want_connected = true
	_ws_retry_sec = 1.0
	_ws_reconnect_left = 0.0
	_ws_connect_started_sec = _now_sec
	_open_ws_attempt()
	return {"ok": true}


func disconnect_pet(emit_state: bool = true) -> void:
	_want_connected = false
	_ws_reconnect_left = 0.0
	_ws_stage = "idle"
	connection_id = ""
	if _ws != null:
		_ws.close(1000, "client_disconnect")
		_ws = null
	if emit_state:
		_set_state(ConnState.DISCONNECTED, "未连接")
	else:
		state = ConnState.DISCONNECTED
		state_detail = "未连接"


func _set_state(next_state: int, detail: String) -> void:
	if state == next_state and state_detail == detail:
		return
	state = next_state
	state_detail = detail
	connection_state_changed.emit(state, detail)


func _open_ws_attempt() -> void:
	if not _want_connected:
		return
	if _ws != null:
		_ws.close()
		_ws = null
	connection_id = ""
	_set_state(ConnState.CONNECTING, "正在连接 MaiBot")
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = MAX_FRAME_BYTES
	_ws.outbound_buffer_size = MAX_FRAME_BYTES
	var ck_hdr := _cookie_header_value()
	if not ck_hdr.is_empty():
		_ws.handshake_headers = PackedStringArray(["Cookie: " + ck_hdr])
	var ws_url := _ws_url_for_bot(bot_id)
	var err := _ws.connect_to_url(ws_url)
	if err != OK:
		_ws = null
		_schedule_reconnect("无法建立 WebSocket 连接")
		return
	_ws_stage = "connecting"
	_ws_stage_elapsed = 0.0


func _schedule_reconnect(reason: String) -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	connection_id = ""
	_ws_stage = "idle"
	if not _want_connected:
		_set_state(ConnState.DISCONNECTED, "未连接")
		return
	var delay := _ws_retry_sec
	_ws_reconnect_left = delay
	_ws_retry_sec = minf(30.0, _ws_retry_sec * 2.0)
	_set_state(ConnState.RECONNECTING, "%s · %d 秒后重连" % [reason, int(roundf(delay))])


func _reject_connection(reason: String, need_login: bool = false) -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	connection_id = ""
	_ws_stage = "idle"
	_want_connected = false
	if need_login:
		cancel_requests()
		clear_session_cookie()
		_set_state(ConnState.LOGIN_REQUIRED, reason)
	else:
		_set_state(ConnState.REJECTED, reason)


func _ws_send_json(payload: Dictionary) -> bool:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var err := _ws.send_text(JSON.stringify(payload))
	return err == OK


func request_history() -> bool:
	if not is_ready():
		return false
	return _ws_send_json({
		"type": "history",
		"request_id": generate_uuid_n(),
		"cursors": {},
	})


func notify_click() -> bool:
	if not is_ready():
		return false
	return _ws_send_json({"type": "clicked"})


func request_screen_read() -> bool:
	if not is_ready():
		return false
	return _ws_send_json({"type": "screen_action", "action": "read"})


func send_ack(cmd_id: String, result: Variant = null, error_text: String = "") -> bool:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	if not error_text.is_empty():
		return _ws_send_json({"type": "ack", "id": cmd_id, "error": error_text})
	return _ws_send_json({"type": "ack", "id": cmd_id, "result": result if result != null else {}})


func send_chat(wire_text: String, request_id: String = "", extra_ctx: Dictionary = {}) -> Dictionary:
	if not is_ready():
		return {"ok": false, "error": "桌宠连接尚未就绪"}
	var trimmed := wire_text.strip_edges()
	if trimmed.is_empty() or trimmed.length() > 10000:
		return {"ok": false, "error": "请输入 1 至 10000 字的消息"}
	var rid := request_id if is_valid_uuid_n(request_id) else generate_uuid_n()
	var path := _full_path("%s/chat/%s" % [_remote_pet_path(bot_id), rid])
	var ctx := extra_ctx.duplicate(true)
	ctx["request_id"] = rid
	_enqueue_http("chat_send", HTTPClient.METHOD_POST, path, {
		"text": trimmed,
		"images": [],
	}, connection_id, ctx)
	return {"ok": true, "request_id": rid}


func _handle_chat_send_done(ok: bool, status_code: int, data: Variant, err_text: String, ctx: Dictionary) -> void:
	var rid := String(ctx.get("request_id", ""))
	if not ok:
		chat_receipt_received.emit(false, {"request_id": rid, "ctx": ctx}, err_text)
		return
	if status_code == 401:
		_reject_connection("WebUI 会话已过期，请重新登录", true)
		chat_receipt_received.emit(false, {"request_id": rid, "ctx": ctx}, "WebUI 会话已过期，请重新登录")
		return
	if not (data is Dictionary):
		chat_receipt_received.emit(false, {"request_id": rid, "ctx": ctx}, "MaiBot 未确认这条消息")
		return
	var d := data as Dictionary
	var mid := String(d.get("message_id", "")).strip_edges()
	if not bool(d.get("accepted", false)) or mid.is_empty() or String(d.get("request_id", "")) != rid:
		chat_receipt_received.emit(false, {"request_id": rid, "ctx": ctx}, "MaiBot 未确认这条消息")
		return
	chat_receipt_received.emit(true, {
		"request_id": rid,
		"message_id": mid,
		"ctx": ctx,
	}, "")


# =============================================================================
# Non-Blocking Poll Loop (HTTP + WebSocket)
# =============================================================================
func poll(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	_now_sec += dt
	_poll_http_tasks(dt)
	_poll_ws(dt)


func _poll_ws(dt: float) -> void:
	if _ws == null:
		if _want_connected and _ws_reconnect_left > 0.0:
			_ws_reconnect_left = maxf(0.0, _ws_reconnect_left - dt)
			if _ws_reconnect_left <= 0.0:
				_open_ws_attempt()
		return

	_ws.poll()
	var rs := _ws.get_ready_state()
	if rs == WebSocketPeer.STATE_CONNECTING:
		_ws_stage_elapsed += dt
		if _ws_stage_elapsed >= HANDSHAKE_TIMEOUT_SEC:
			_schedule_reconnect("连接超时")
		return
	if rs == WebSocketPeer.STATE_CLOSING:
		return
	if rs == WebSocketPeer.STATE_CLOSED:
		var code := _ws.get_close_code()
		var reason := _ws.get_close_reason().strip_edges()
		if code == 4001:
			_reject_connection("WebUI 会话已过期，请重新登录", true)
		elif code == 1008:
			var r_msg := reason if not reason.is_empty() else "MaiBot 拒绝了桌宠连接"
			if wait_for_previous_session and r_msg == "已有桌宠连接，请先关闭原客户端" and (_now_sec - _ws_connect_started_sec) < PREVIOUS_SESSION_GRACE_SEC:
				_schedule_reconnect(r_msg)
			else:
				_reject_connection(r_msg, false)
		else:
			_schedule_reconnect(reason if not reason.is_empty() else "连接已关闭")
		return

	# STATE_OPEN
	if _ws_stage == "connecting":
		var hello_ok := _ws_send_json({
			"type": "hello",
			"version": PROTOCOL_VERSION,
			"client_id": client_id,
			"capabilities": {"screen_read": screen_read_allowed},
		})
		if not hello_ok:
			_schedule_reconnect("握手发送失败")
			return
		_ws_stage = "wait_hello"
		_ws_stage_elapsed = 0.0

	if _ws_stage in ["wait_hello", "wait_ready"]:
		_ws_stage_elapsed += dt
		if _ws_stage_elapsed >= HANDSHAKE_TIMEOUT_SEC:
			_schedule_reconnect("连接超时")
			return

	while _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN and _ws.get_available_packet_count() > 0:
		var pkt := _ws.get_packet()
		if not _ws.was_string_packet() or pkt.size() > MAX_FRAME_BYTES:
			_reject_connection("MaiBot 返回了不支持的桌宠消息", false)
			return
		var parsed: Variant = JSON.parse_string(pkt.get_string_from_utf8())
		if not (parsed is Dictionary):
			_reject_connection("MaiBot 返回了无效的桌宠消息", false)
			return
		var msg := parsed as Dictionary
		var mtype := String(msg.get("type", ""))
		if mtype == "error":
			var emsg := String(msg.get("error", "MaiBot 拒绝了桌宠连接"))
			if wait_for_previous_session and emsg == "已有桌宠连接，请先关闭原客户端" and (_now_sec - _ws_connect_started_sec) < PREVIOUS_SESSION_GRACE_SEC:
				_schedule_reconnect(emsg)
			else:
				_reject_connection(emsg, false)
			return

		if _ws_stage == "wait_hello":
			if mtype != "hello" or int(msg.get("version", 0)) != PROTOCOL_VERSION:
				_reject_connection("MaiBot 远端桌宠协议版本不兼容", false)
				return
			var cid := String(msg.get("connection_id", ""))
			var h_int := int(msg.get("heartbeat_interval", 0))
			var h_to := int(msg.get("heartbeat_timeout", 0))
			if cid.is_empty() or cid.length() > 128 or h_int < 1 or h_int > 60 or h_to < h_int * 2 or h_to > 300:
				_reject_connection("MaiBot 返回了无效的连接参数", false)
				return
			connection_id = cid
			heartbeat_interval_sec = float(h_int)
			heartbeat_timeout_sec = float(h_to)
			if not _ws_send_json({"type": "ready"}):
				_schedule_reconnect("发送就绪帧失败")
				return
			_ws_stage = "wait_ready"
			_ws_stage_elapsed = 0.0
			continue

		if _ws_stage == "wait_ready":
			if mtype != "ready" or int(msg.get("version", 0)) != PROTOCOL_VERSION:
				_reject_connection("MaiBot 远端桌宠协议版本不兼容", false)
				return
			_ws_stage = "ready"
			_ws_retry_sec = 1.0
			wait_for_previous_session = false
			_ws_last_pong_sec = _now_sec
			_ws_ping_acc = 0.0
			_set_state(ConnState.READY, "已连接")
			continue

		# Active READY session
		if mtype == "pong":
			_ws_last_pong_sec = _now_sec
			continue
		var cmd_id := String(msg.get("id", ""))
		if mtype.is_empty() or cmd_id.is_empty() or cmd_id.length() > 128:
			_reject_connection("收到不完整的桌宠指令", false)
			return
		command_received.emit(msg)

	if _ws != null and _ws_stage == "ready" and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws_ping_acc += dt
		if _ws_ping_acc >= heartbeat_interval_sec:
			_ws_ping_acc = 0.0
			if (_now_sec - _ws_last_pong_sec) >= heartbeat_timeout_sec:
				_schedule_reconnect("MaiBot 心跳超时")
				return
			_ws_send_json({"type": "ping"})


# =============================================================================
# Non-Blocking HTTPClient State Machine (supports Set-Cookie capture & custom headers)
# =============================================================================
func _enqueue_http(kind: String, method: int, path: String, payload: Dictionary, conn_id_hdr: String, ctx: Dictionary) -> Dictionary:
	var tid := _next_task_id
	_next_task_id += 1
	if not is_transport_supported():
		var web_task := {
			"id": tid,
			"kind": kind,
			"method": method,
			"path": path,
			"payload": payload,
			"conn_id_hdr": conn_id_hdr,
			"ctx": ctx,
			"hc": null,
			"sent": false,
			"elapsed": 0.0,
			"body": PackedByteArray(),
			"status_code": 0,
			"headers_parsed": false,
			"content_type": "",
			"immediate_err": true,
			"immediate_err_msg": "网页版暂不支持直连 MaiBot WebUI，请使用桌面端",
		}
		_http_tasks.append(web_task)
		return web_task
	var hc := HTTPClient.new()
	var tls_opts: TLSOptions = TLSOptions.client() if bool(_parsed_host.get("is_tls", false)) else null
	var host := String(_parsed_host.get("host", ""))
	var port := int(_parsed_host.get("port", 80))
	var err := hc.connect_to_host(host, port, tls_opts)
	var task := {
		"id": tid,
		"kind": kind,
		"method": method,
		"path": path,
		"payload": payload,
		"conn_id_hdr": conn_id_hdr,
		"ctx": ctx,
		"hc": hc,
		"sent": false,
		"elapsed": 0.0,
		"body": PackedByteArray(),
		"status_code": 0,
		"headers_parsed": false,
		"content_type": "",
		"immediate_err": err != OK,
	}
	_http_tasks.append(task)
	return task


func _cancel_tasks_of_kind(prefix: String) -> void:
	for i in range(_http_tasks.size() - 1, -1, -1):
		var t: Dictionary = _http_tasks[i]
		if String(t.get("kind", "")).begins_with(prefix):
			var hc: HTTPClient = t.get("hc", null) as HTTPClient
			if hc != null:
				hc.close()
			_http_tasks.remove_at(i)


func _poll_http_tasks(dt: float) -> void:
	var idx := 0
	while idx < _http_tasks.size():
		var t: Dictionary = _http_tasks[idx]
		var hc: HTTPClient = t.get("hc", null) as HTTPClient
		t["elapsed"] = float(t["elapsed"]) + dt
		if bool(t.get("immediate_err", false)) or hc == null:
			if hc != null:
				hc.close()
			_http_tasks.remove_at(idx)
			_complete_http_task(t, false, 0, null, String(t.get("immediate_err_msg", "无法连接到 MaiBot WebUI")))
			continue
		if float(t["elapsed"]) >= HTTP_TIMEOUT_SEC:
			hc.close()
			_http_tasks.remove_at(idx)
			_complete_http_task(t, false, 0, null, "请求超时或连接已断开")
			continue
		var p_err := hc.poll()
		if p_err != OK:
			hc.close()
			_http_tasks.remove_at(idx)
			_complete_http_task(t, false, 0, null, "网络请求失败")
			continue
		var st := hc.get_status()
		if st == HTTPClient.STATUS_RESOLVING or st == HTTPClient.STATUS_CONNECTING or st == HTTPClient.STATUS_REQUESTING:
			idx += 1
			continue
		if st == HTTPClient.STATUS_CONNECTED:
			if not bool(t["sent"]):
				var headers := PackedStringArray(["Accept: application/json"])
				var ck_hdr := _cookie_header_value()
				if not ck_hdr.is_empty():
					headers.append("Cookie: " + ck_hdr)
				var cid_h := String(t.get("conn_id_hdr", ""))
				if not cid_h.is_empty():
					headers.append("X-Desktop-Pet-Connection: " + cid_h)
				var body_str := ""
				if int(t["method"]) == HTTPClient.METHOD_POST:
					headers.append("Content-Type: application/json")
					body_str = JSON.stringify(t["payload"])
				var r_err := hc.request(int(t["method"]), String(t["path"]), headers, body_str)
				if r_err != OK:
					hc.close()
					_http_tasks.remove_at(idx)
					_complete_http_task(t, false, 0, null, "发送请求失败")
					continue
				t["sent"] = true
				idx += 1
				continue
			else:
				# Completed with empty body (e.g. HTTP 204 or response finished)
				var sc_done := int(t["status_code"])
				var body_done := t["body"] as PackedByteArray
				hc.close()
				_http_tasks.remove_at(idx)
				_finalize_http_response(t, sc_done, body_done)
				continue
		if st == HTTPClient.STATUS_BODY:
			if not bool(t["headers_parsed"]):
				t["headers_parsed"] = true
				t["status_code"] = hc.get_response_code()
				var raw_hdrs := hc.get_response_headers()
				for hl in raw_hdrs:
					var ci := hl.find(":")
					if ci <= 0:
						continue
					var hk := hl.substr(0, ci).strip_edges().to_lower()
					var hv := hl.substr(ci + 1).strip_edges()
					if hk == "set-cookie":
						_capture_set_cookie_header(hv)
					elif hk == "content-type":
						t["content_type"] = hv.to_lower()
			var chunk := hc.read_response_body_chunk()
			if not chunk.is_empty():
				var buf := t["body"] as PackedByteArray
				buf.append_array(chunk)
				t["body"] = buf
			if hc.get_status() != HTTPClient.STATUS_BODY:
				var sc_end := int(t["status_code"])
				var body_end := t["body"] as PackedByteArray
				hc.close()
				_http_tasks.remove_at(idx)
				_finalize_http_response(t, sc_end, body_end)
				continue
			idx += 1
			continue
		# Disconnected / error / cant connect
		if bool(t["headers_parsed"]):
			var sc_f := int(t["status_code"])
			var body_f := t["body"] as PackedByteArray
			hc.close()
			_http_tasks.remove_at(idx)
			_finalize_http_response(t, sc_f, body_f)
			continue
		hc.close()
		_http_tasks.remove_at(idx)
		_complete_http_task(t, false, 0, null, "无法连接到 MaiBot WebUI")


func _finalize_http_response(t: Dictionary, status_code: int, body_bytes: PackedByteArray) -> void:
	var txt := body_bytes.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(txt) if not txt.strip_edges().is_empty() else null
	if status_code == 401:
		_complete_http_task(t, true, 401, parsed, "WebUI 会话已过期，请重新登录")
		return
	if status_code < 200 or status_code >= 300:
		var detail := "MaiBot 返回 HTTP %d" % status_code
		if parsed is Dictionary:
			var d_msg := String((parsed as Dictionary).get("detail", "")).strip_edges()
			if not d_msg.is_empty():
				detail = d_msg
		_complete_http_task(t, false, status_code, parsed, detail)
		return
	if not (parsed is Dictionary):
		_complete_http_task(t, false, status_code, null, "MaiBot 返回了无效的响应")
		return
	_complete_http_task(t, true, status_code, parsed, "")


func _complete_http_task(t: Dictionary, ok: bool, status_code: int, data: Variant, err_text: String) -> void:
	var kind := String(t.get("kind", ""))
	var ctx: Dictionary = t.get("ctx", {}) as Dictionary
	match kind:
		"login_check":
			_handle_login_check_done(ok, status_code, data, err_text, ctx)
		"login_verify":
			_handle_login_verify_done(ok, status_code, data, err_text)
		"login_bots":
			_handle_login_bots_done(ok, status_code, data, err_text)
		"chat_send":
			_handle_chat_send_done(ok, status_code, data, err_text, ctx)


func _capture_set_cookie_header(header_val: String) -> void:
	var parts := header_val.split(";")
	if parts.is_empty():
		return
	var kv := parts[0].strip_edges()
	var eq_i := kv.find("=")
	if eq_i <= 0:
		return
	var cname := kv.substr(0, eq_i).strip_edges()
	var cval := kv.substr(eq_i + 1).strip_edges()
	if not cname.begins_with(SESSION_COOKIE_PREFIX):
		return
	var cpath := "/"
	var csecure := false
	var exp_unix := 0
	for i in range(1, parts.size()):
		var attr := parts[i].strip_edges()
		var al := attr.to_lower()
		if al == "secure":
			csecure = true
		elif al.begins_with("path="):
			cpath = attr.substr(5).strip_edges()
		elif al.begins_with("max-age="):
			var ma := attr.substr(8).strip_edges()
			if ma.is_valid_int():
				exp_unix = int(Time.get_unix_time_from_system()) + int(ma)
		elif al.begins_with("expires="):
			var parsed_exp := _parse_http_date_unix(attr.substr(8).strip_edges())
			if parsed_exp > 0:
				exp_unix = parsed_exp
	if cpath != "/" or cval.is_empty():
		return
	if csecure and not bool(_parsed_host.get("is_tls", false)):
		return
	_cookie = {
		"name": cname,
		"value": cval,
		"expires_unix": exp_unix,
		"secure": csecure,
		"path": cpath,
	}


static func _parse_http_date_unix(date_str: String) -> int:
	## Parses RFC 1123 / IMF-fixdate ("Wed, 21 Oct 2026 07:28:00 GMT") to UTC Unix timestamp.
	var s := date_str.strip_edges()
	var comma_i := s.find(",")
	if comma_i >= 0:
		s = s.substr(comma_i + 1).strip_edges()
	var tokens := s.split(" ", false)
	if tokens.size() < 4:
		return 0
	var day_i := int(tokens[0]) if tokens[0].is_valid_int() else 0
	const MONTHS := {
		"jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
		"jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12,
	}
	var mon_i := int(MONTHS.get(tokens[1].to_lower().left(3), 0))
	var yr_i := int(tokens[2]) if tokens[2].is_valid_int() else 0
	var hms := tokens[3].split(":")
	if day_i <= 0 or mon_i <= 0 or yr_i < 1970 or hms.size() != 3:
		return 0
	return Time.get_unix_time_from_datetime_dict({
		"year": yr_i,
		"month": mon_i,
		"day": day_i,
		"hour": int(hms[0]),
		"minute": int(hms[1]),
		"second": int(hms[2]),
	})


static func extract_parts_text(node: Dictionary) -> String:
	var parts_v: Variant = node.get("parts", [])
	if not (parts_v is Array):
		return ""
	var pieces: PackedStringArray = PackedStringArray()
	for pv in (parts_v as Array):
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var kind := String(pd.get("kind", ""))
		if kind == "text":
			pieces.append(String(pd.get("text", "")))
		elif kind == "image":
			pieces.append("[图片]")
	return "".join(pieces)


func cancel_requests() -> void:
	_cancel_tasks_of_kind("")
	_login_task_id = 0


func shutdown() -> void:
	disconnect_pet(false)
	cancel_requests()
	clear_session_cookie()
