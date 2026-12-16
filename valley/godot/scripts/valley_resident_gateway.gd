extends Node
## Independent Identity-Scoped Resident Agent Gateway (NDJSON JSON-RPC 2.0 over loopback TCP + in-process API).
##
## Architectural Isolation (Foundation §5):
##   - Completely isolated from Director/Editor RPC (`valley_agent_rpc_daemon.gd`, port 19770).
##   - Default port 19780 (override via `--resident-port=<port>` or `MAI_VALLEY_RESIDENT_PORT`),
##     bound strictly to 127.0.0.1 ONLY when enabled; in-process API is always active.
##   - Per-resident cryptographic credentials bound to connection identity:
##     a connection authenticated as resident A can NEVER impersonate resident B,
##     NEVER read resident B's private chat/events/journal, and NEVER invoke global editor/director verbs.
##   - Priority order: Player explicit command > Extreme self-care > Agent lease > Local autonomy.
##   - Lease renewal via monotonic heartbeat TTL; on release/disconnect/timeout, local simulation
##     continues the resident's current activity seamlessly without snapping.
##   - Offline Agents receive ZERO requests and ZERO wakes (passive events like light_touch never wake).

signal lease_acquired(char_id: String, lease_id: String)
signal lease_released(char_id: String, lease_id: String, reason: String)
signal lease_expired(char_id: String, lease_id: String, reason: String)
signal private_chat_updated(char_id: String, message: Dictionary, unread_count: int)
signal offer_responded(char_id: String, offer_id: String, accept: bool, result: Dictionary)
signal resident_action_dispatched(char_id: String, verb: String, args: Dictionary, result: Dictionary)

const PrivateChatStore = preload("res://scripts/valley_private_chat_store.gd")
const ResidentEvents = preload("res://scripts/valley_resident_events.gd")
const JournalLedger = preload("res://scripts/valley_journal_ledger.gd")

const DEFAULT_PORT: int = 19780
const MAX_RPC_BUFFER_BYTES: int = 1024 * 1024
const DEFAULT_LEASE_TTL_MS: int = 15000
const MIN_LEASE_TTL_MS: int = 400
const MAX_LEASE_TTL_MS: int = 60000
const MAX_HEARD_SPEECH: int = 32
const MAX_ACTION_RECEIPTS: int = 512

const ALLOWED_VERBS: PackedStringArray = [
	"read",
	"continue_reading",
	"stop",
	"stop_activity",
	"idle",
	"walk",
	"move_to",
	"sit",
	"stand",
	"emote",
	"say",
	"pickup_item",
	"stow_item",
	"place_item",
	"interact",
	"wait",
]

var main_ctrl: Control = null
var scene_loader: ValleySceneLoader = null
var autonomy_director: ValleyAutonomousLifeDirector = null
var world_session = null
var action_scheduler = null
var resident_needs = null

var private_chat = PrivateChatStore.new()
var resident_events = ResidentEvents.new()

var tcp_server: TCPServer = null
var active_port: int = 0
var is_listening: bool = false
var default_lease_ttl_ms: int = DEFAULT_LEASE_TTL_MS

var _world_epoch: int = 1
var _clients: Array[Dictionary] = []
var _next_client_id: int = 1
var _lease_seq: int = 0
var _offer_seq: int = 0

# Credentials (strictly in-memory in gateway; never exposed in observe/chat/journal)
var _token_hash_to_cid: Dictionary = {}
var _cid_to_token: Dictionary = {}

# Active leases: cid_lower -> {lease_id, client_id, acquired_ms, expires_ms, ttl_ms}
var _leases: Dictionary = {}
# Offline tracking: cid_lower -> {since_cursor, since_unix, last_reason, last_activity}
var _offline_state: Dictionary = {}
# Deduplication receipts: "%s::%d::%s" % [cid_l, epoch, request_id] -> {fingerprint, result}
var _action_receipts: Dictionary = {}
var _receipt_order: Array[String] = []
# Short per-resident Agent action queues & pause state
var _agent_queues: Dictionary = {}
var _agent_queue_paused: Dictionary = {}
# Player priority override markers (in addition to optional action_scheduler)
var _player_priority_holds: Dictionary = {}
# Pending offers: offer_id -> dict
var _pending_offers: Dictionary = {}
# First-person heard speech ring buffer: cid_lower -> Array[Dictionary]
var _heard_speech: Dictionary = {}
# Telemetry counters (for verification / diagnostics)
var _wake_push_counts: Dictionary = {}
var _offline_wake_blocked_counts: Dictionary = {}
var _crypto: Crypto = Crypto.new()


func setup(
	p_main: Control = null,
	p_loader: ValleySceneLoader = null,
	p_autonomy: ValleyAutonomousLifeDirector = null,
	preferred_port: int = DEFAULT_PORT,
	enable_tcp: bool = false
) -> void:
	main_ctrl = p_main
	scene_loader = p_loader
	autonomy_director = p_autonomy
	if main_ctrl != null and main_ctrl.get("world_session") != null:
		world_session = main_ctrl.get("world_session")
	_sync_private_chat_slot()

	var should_listen: bool = enable_tcp
	var req_port: int = preferred_port
	var env_p: String = OS.get_environment("MAI_VALLEY_RESIDENT_PORT").strip_edges()
	if not env_p.is_empty():
		should_listen = true
		if env_p.is_valid_int():
			req_port = int(env_p)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--resident-port="):
			should_listen = true
			var p_str: String = arg.substr("--resident-port=".length())
			if p_str.is_valid_int():
				req_port = int(p_str)
		elif arg == "--resident-gateway":
			should_listen = true

	if should_listen:
		start_listening(req_port)


func _get_ws():
	if world_session != null:
		return world_session
	if main_ctrl != null and main_ctrl.get("world_session") != null:
		return main_ctrl.get("world_session")
	return null


func _sync_private_chat_slot() -> void:
	var ws = _get_ws()
	if ws != null:
		var slot_s := String(ws.get("slot"))
		private_chat.set_slot(slot_s)


func start_listening(base_port: int = DEFAULT_PORT) -> bool:
	if is_listening and tcp_server != null and tcp_server.is_listening():
		return true
	tcp_server = TCPServer.new()
	for offset in range(16):
		var try_p: int = base_port + offset
		if tcp_server.listen(try_p, "127.0.0.1") == OK:
			active_port = tcp_server.get_local_port()
			is_listening = true
			return true
	if tcp_server.listen(0, "127.0.0.1") == OK:
		active_port = tcp_server.get_local_port()
		is_listening = true
		return true
	is_listening = false
	active_port = 0
	return false


func stop_listening() -> void:
	for cd in _clients:
		var cid_l := String(cd.get("char_id", ""))
		if not cid_l.is_empty() and _leases.has(cid_l):
			if int((_leases[cid_l] as Dictionary).get("client_id", -1)) == int(cd.get("id", -2)):
				_drop_lease(cid_l, "gateway_stopped")
		var peer: StreamPeerTCP = cd["peer"]
		peer.disconnect_from_host()
	_clients.clear()
	if tcp_server != null and tcp_server.is_listening():
		tcp_server.stop()
	is_listening = false
	active_port = 0


func _exit_tree() -> void:
	stop_listening()


func _process(_delta: float) -> void:
	poll_once()
	tick_leases()


static func _norm_cid(cid: String) -> String:
	return cid.strip_edges().to_lower()


func get_world_epoch() -> int:
	var ws = _get_ws()
	if ws != null:
		var ws_ep: Variant = ws.get("world_epoch")
		if ws_ep is int or ws_ep is float:
			return maxi(_world_epoch, int(ws_ep))
	return _world_epoch


func set_world_epoch(epoch: int) -> void:
	_world_epoch = maxi(1, epoch)


func bump_world_epoch() -> int:
	_world_epoch = get_world_epoch() + 1
	return _world_epoch


# =============================================================================
# Credential Management (Host-side only — never leaked to Agent perception/chat)
# =============================================================================
func issue_credential(char_id: String, custom_token: String = "") -> Dictionary:
	var cid_l := _norm_cid(char_id)
	if cid_l.is_empty() or PrivateChatStore.sanitize_resident_key(cid_l).is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}
	revoke_credential(cid_l)
	var tok := custom_token.strip_edges()
	if tok.is_empty():
		var raw_bytes := _crypto.generate_random_bytes(24)
		tok = "mvr_%s" % raw_bytes.hex_encode()
	var h := tok.sha256_text()
	_token_hash_to_cid[h] = cid_l
	_cid_to_token[cid_l] = tok
	return {"ok": true, "char_id": cid_l, "token": tok}


func revoke_credential(char_id: String) -> void:
	var cid_l := _norm_cid(char_id)
	if _cid_to_token.has(cid_l):
		var old_tok := String(_cid_to_token[cid_l])
		_token_hash_to_cid.erase(old_tok.sha256_text())
		_cid_to_token.erase(cid_l)
	if _leases.has(cid_l):
		_drop_lease(cid_l, "credential_revoked")


func get_credential_token(char_id: String) -> String:
	return String(_cid_to_token.get(_norm_cid(char_id), ""))


func _resolve_token_cid(token: String) -> String:
	var tok := token.strip_edges()
	if tok.is_empty():
		return ""
	return String(_token_hash_to_cid.get(tok.sha256_text(), ""))


# =============================================================================
# Lease Management & Online/Offline State
# =============================================================================
func is_agent_online(char_id: String, now_ms: int = -1) -> bool:
	var cid_l := _norm_cid(char_id)
	if cid_l.is_empty() or not _leases.has(cid_l):
		return false
	var t_ms := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var lease: Dictionary = _leases[cid_l]
	return t_ms < int(lease.get("expires_ms", 0))


func get_lease_status(char_id: String, now_ms: int = -1) -> Dictionary:
	var cid_l := _norm_cid(char_id)
	var t_ms := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	if not _leases.has(cid_l):
		return {"online": false, "char_id": cid_l, "lease_id": "", "remaining_ms": 0}
	var lease: Dictionary = _leases[cid_l]
	var rem := maxi(0, int(lease.get("expires_ms", 0)) - t_ms)
	return {
		"online": rem > 0,
		"char_id": cid_l,
		"lease_id": String(lease.get("lease_id", "")),
		"remaining_ms": rem,
		"ttl_ms": int(lease.get("ttl_ms", default_lease_ttl_ms)),
	}


func get_wake_push_count(char_id: String) -> int:
	return int(_wake_push_counts.get(_norm_cid(char_id), 0))


func get_offline_wake_blocked_count(char_id: String) -> int:
	return int(_offline_wake_blocked_counts.get(_norm_cid(char_id), 0))


func _snapshot_resident_activity(cid_l: String) -> Dictionary:
	var ws = _get_ws()
	if ws != null and ws.get("activities") is Dictionary:
		var acts: Dictionary = ws.get("activities")
		if acts.has(cid_l) and acts[cid_l] is Dictionary:
			return (acts[cid_l] as Dictionary).duplicate(true)
	if autonomy_director != null and autonomy_director.has_method("get_active_activity_for"):
		return autonomy_director.get_active_activity_for(cid_l)
	return {}


func _drop_lease(cid_l: String, reason: String) -> Dictionary:
	var kept_act := _snapshot_resident_activity(cid_l)
	var lease_id := ""
	if _leases.has(cid_l):
		lease_id = String((_leases[cid_l] as Dictionary).get("lease_id", ""))
		_leases.erase(cid_l)
	_offline_state[cid_l] = {
		"since_cursor": resident_events.get_latest_cursor(cid_l),
		"since_unix": int(Time.get_unix_time_from_system()),
		"last_reason": reason,
		"last_activity": kept_act.duplicate(true),
	}
	for cd in _clients:
		if String(cd.get("char_id", "")) == cid_l and String(cd.get("lease_id", "")) == lease_id:
			cd["lease_id"] = ""
	# Hand back to local simulation WITHOUT snapping or cancelling the resident's current activity!
	if autonomy_director != null and autonomy_director.get("_actor_states") is Dictionary:
		var a_states: Dictionary = autonomy_director.get("_actor_states")
		if a_states.has(cid_l) and a_states[cid_l] is Dictionary:
			var st: Dictionary = a_states[cid_l]
			st["override_until_t"] = 0.0
	if reason == "lease_timeout" or reason == "peer_disconnected":
		lease_expired.emit(cid_l, lease_id, reason)
	else:
		lease_released.emit(cid_l, lease_id, reason)
	return kept_act


func tick_leases(now_ms: int = -1) -> Array[String]:
	var t_ms := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var expired_cids: Array[String] = []
	for cid_k in _leases.keys():
		var cid_l := String(cid_k)
		var lease: Dictionary = _leases[cid_l]
		if t_ms >= int(lease.get("expires_ms", 0)):
			expired_cids.append(cid_l)
	for cid_l in expired_cids:
		_drop_lease(cid_l, "lease_timeout")
	return expired_cids


func _build_offline_summary(cid_l: String) -> Dictionary:
	var off: Dictionary = _offline_state.get(cid_l, {})
	var since_cursor := int(off.get("since_cursor", 0))
	var since_unix := int(off.get("since_unix", 0))
	var missed_ev_res: Dictionary = resident_events.read_since(cid_l, since_cursor, 32)
	var missed_events: Array = missed_ev_res.get("events", [])
	var recent_journal: Array[Dictionary] = []
	var ws = _get_ws()
	if ws != null and ws.get("journal_ledger") != null:
		var all_j: Array[Dictionary] = ws.journal_ledger.query_entries(cid_l, 12, "")
		for je in all_j:
			if since_unix <= 0 or int(je.get("timestamp_unix", 0)) >= since_unix:
				recent_journal.append(je)
	var cur_act := _snapshot_resident_activity(cid_l)
	return {
		"since_cursor": since_cursor,
		"since_unix": since_unix,
		"last_disconnect_reason": String(off.get("last_reason", "")),
		"missed_event_count": missed_events.size(),
		"missed_events": missed_events,
		"recent_journal_count": recent_journal.size(),
		"recent_journal": recent_journal,
		"unread_private_chat_count": private_chat.get_unread_count(cid_l),
		"current_activity": cur_act,
	}


# =============================================================================
# Host-Side Event, Chat, Touch, Speech, Priority & Offer Hooks
# =============================================================================
func set_player_priority(char_id: String, active: bool, reason: String = "player_command") -> void:
	var cid_l := _norm_cid(char_id)
	if cid_l.is_empty():
		return
	if active:
		_player_priority_holds[cid_l] = {"active": true, "reason": reason}
	else:
		_player_priority_holds.erase(cid_l)


func _has_player_priority(cid_l: String) -> bool:
	if bool((_player_priority_holds.get(cid_l, {}) as Dictionary).get("active", false)):
		return true
	if action_scheduler != null and action_scheduler.has_method("get_active_command"):
		var active_cmd: Variant = action_scheduler.call("get_active_command", cid_l)
		if active_cmd is Dictionary and not (active_cmd as Dictionary).is_empty():
			if String((active_cmd as Dictionary).get("source", "")) == "player":
				return true
	return false


func notify_resident_event(
	char_id: String,
	kind: String,
	payload: Dictionary = {},
	priority: String = "",
	now_ms: int = -1
) -> Dictionary:
	var cid_l := _norm_cid(char_id)
	var pushed: Dictionary = resident_events.push_event(cid_l, kind, payload, priority, now_ms)
	if not bool(pushed.get("ok", false)):
		return pushed
	var is_high := String(pushed.get("priority", "passive")) == "high"
	var online := is_agent_online(cid_l, now_ms)
	pushed["agent_online"] = online
	pushed["woke_agent"] = false
	if is_high:
		if online:
			_agent_queue_paused[cid_l] = true
			_push_wake_to_online_client(cid_l, pushed["event"] as Dictionary)
			pushed["woke_agent"] = true
		else:
			# Offline Agent receives ZERO requests and ZERO wakes!
			_offline_wake_blocked_counts[cid_l] = int(_offline_wake_blocked_counts.get(cid_l, 0)) + 1
	return pushed


func _push_wake_to_online_client(cid_l: String, ev: Dictionary) -> void:
	var lease: Dictionary = _leases.get(cid_l, {})
	if lease.is_empty():
		return
	var target_client_id := int(lease.get("client_id", -1))
	_wake_push_counts[cid_l] = int(_wake_push_counts.get(cid_l, 0)) + 1
	if target_client_id <= 0:
		return
	var notif := {
		"jsonrpc": "2.0",
		"method": "resident.wake",
		"params": {
			"char_id": cid_l,
			"cursor": int(ev.get("cursor", 0)),
			"kind": String(ev.get("kind", "")),
			"priority": String(ev.get("priority", "high")),
			"queue_paused": true,
			"event": ev.duplicate(true),
		},
	}
	for cd in _clients:
		if int(cd.get("id", -1)) == target_client_id and String(cd.get("char_id", "")) == cid_l:
			_send_json_to_client(cd, notif)
			break


func push_player_private_chat(char_id: String, text: String, meta: Dictionary = {}, now_ms: int = -1) -> Dictionary:
	_sync_private_chat_slot()
	var cid_l := _norm_cid(char_id)
	var appended: Dictionary = private_chat.append_message(cid_l, "player", text, meta)
	if not bool(appended.get("ok", false)):
		return appended
	var msg: Dictionary = appended["message"]
	private_chat_updated.emit(cid_l, msg.duplicate(true), int(appended.get("unread_count", 0)))
	var ev_res := notify_resident_event(cid_l, "direct_chat", {
		"msg_id": String(msg.get("msg_id", "")),
		"sender": "player",
		"text": String(msg.get("text", "")),
	}, "high", now_ms)
	appended["event"] = ev_res
	return appended


func record_light_touch(char_id: String, payload: Dictionary = {}, now_ms: int = -1) -> Dictionary:
	var pl := payload.duplicate(true)
	if not pl.has("source"):
		pl["source"] = "player"
	return notify_resident_event(char_id, "light_touch", pl, "passive", now_ms)


func create_pending_offer(
	from_id: String,
	to_id: String,
	mode: String,
	item_id: String = "",
	note: String = "",
	now_ms: int = -1
) -> Dictionary:
	var from_l := _norm_cid(from_id)
	var to_l := _norm_cid(to_id)
	var mode_l := mode.strip_edges().to_lower()
	if from_l.is_empty() or to_l.is_empty() or not (mode_l in ["give", "borrow", "permission"]):
		return {"ok": false, "reason": "invalid_offer"}
	if mode_l == "permission" and not is_agent_online(to_l, now_ms):
		return {"ok": false, "reason": "owner_offline"}
	_offer_seq += 1
	var oid := "offer_%d_%d" % [int(Time.get_unix_time_from_system()), _offer_seq]
	var offer := {
		"offer_id": oid,
		"from_id": from_l,
		"to_id": to_l,
		"mode": mode_l,
		"item_id": item_id.strip_edges(),
		"note": note.strip_edges(),
		"status": "pending",
		"created_unix": int(Time.get_unix_time_from_system()),
	}
	_pending_offers[oid] = offer
	var ev_kind := "request" if mode_l == "permission" else "gift_offer"
	notify_resident_event(to_l, ev_kind, offer.duplicate(true), "high", now_ms)
	return {"ok": true, "offer": offer.duplicate(true)}


func record_heard_speech(
	speaker_id: String,
	text: String,
	speaker_pos: Vector3,
	max_hear_dist: float = 8.0,
	directed_to: String = ""
) -> Array[String]:
	var listeners: Array[String] = []
	var spk_l := _norm_cid(speaker_id)
	var clean_txt := text.strip_edges()
	if spk_l.is_empty() or clean_txt.is_empty() or scene_loader == null:
		return listeners
	var ts := int(Time.get_unix_time_from_system())
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var lid := _norm_cid(act.char_id)
		if lid == spk_l:
			continue
		var dist := act.current_anchor_pos.distance_to(speaker_pos)
		if dist > max_hear_dist:
			continue
		listeners.append(lid)
		var buf: Array = _heard_speech.get(lid, [])
		buf.append({
			"speaker_id": spk_l,
			"text": clean_txt,
			"directed_to": _norm_cid(directed_to),
			"distance_m": snappedf(dist, 0.1),
			"timestamp_unix": ts,
		})
		while buf.size() > MAX_HEARD_SPEECH:
			buf.pop_front()
		_heard_speech[lid] = buf
	return listeners


# =============================================================================
# TCP NDJSON Transport Loop
# =============================================================================
func poll_once() -> void:
	if not is_listening or tcp_server == null:
		return

	while tcp_server.is_connection_available():
		var peer: StreamPeerTCP = tcp_server.take_connection()
		if peer != null:
			peer.set_no_delay(true)
			var cid_num: int = _next_client_id
			_next_client_id += 1
			_clients.append({
				"id": cid_num,
				"peer": peer,
				"buf": PackedByteArray(),
				"authenticated": false,
				"char_id": "",
				"lease_id": "",
			})

	var dead_indices: Array[int] = []
	for i in range(_clients.size()):
		var cd: Dictionary = _clients[i]
		var peer: StreamPeerTCP = cd["peer"]
		peer.poll()
		var st: int = peer.get_status()
		if st == StreamPeerTCP.STATUS_NONE or st == StreamPeerTCP.STATUS_ERROR:
			dead_indices.append(i)
			continue
		if st != StreamPeerTCP.STATUS_CONNECTED:
			continue
		var avail: int = peer.get_available_bytes()
		if avail > 0:
			var read_cap: int = mini(avail, MAX_RPC_BUFFER_BYTES + 4096)
			var chunk_res: Array = peer.get_partial_data(read_cap)
			if int(chunk_res[0]) == OK:
				var incoming: PackedByteArray = chunk_res[1]
				var cur_buf: PackedByteArray = cd["buf"]
				cur_buf.append_array(incoming)
				var overflowed := false
				while true:
					var nl_idx: int = cur_buf.find(10)
					if nl_idx < 0:
						if cur_buf.size() > MAX_RPC_BUFFER_BYTES:
							overflowed = true
						break
					if nl_idx > MAX_RPC_BUFFER_BYTES:
						overflowed = true
						break
					var line_bytes: PackedByteArray = cur_buf.slice(0, nl_idx)
					cur_buf = cur_buf.slice(nl_idx + 1)
					var line_str: String = line_bytes.get_string_from_utf8().strip_edges()
					if not line_str.is_empty():
						_handle_client_json_line(cd, line_str)
				if overflowed:
					_send_json_to_client(cd, {
						"jsonrpc": "2.0",
						"id": null,
						"error": {
							"code": -32600,
							"message": "Resident RPC stream buffer exceeded 1MB limit",
							"data": {"reason": "rpc_buffer_overflow"},
						},
					})
					cur_buf.clear()
					cd["buf"] = cur_buf
					peer.disconnect_from_host()
					dead_indices.append(i)
					continue
				cd["buf"] = cur_buf

	for di in range(dead_indices.size() - 1, -1, -1):
		var dead_cd: Dictionary = _clients[dead_indices[di]]
		var dead_cid := String(dead_cd.get("char_id", ""))
		if not dead_cid.is_empty() and _leases.has(dead_cid):
			if int((_leases[dead_cid] as Dictionary).get("client_id", -1)) == int(dead_cd.get("id", -2)):
				_drop_lease(dead_cid, "peer_disconnected")
		_clients.remove_at(dead_indices[di])


func _send_json_to_client(cd: Dictionary, payload: Variant) -> void:
	if not cd.has("peer") or cd["peer"] == null:
		return
	var peer: StreamPeerTCP = cd["peer"]
	if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		var raw: PackedByteArray = (JSON.stringify(payload) + "\n").to_utf8_buffer()
		peer.put_data(raw)


func _handle_client_json_line(cd: Dictionary, line_str: String) -> void:
	var parsed: Variant = JSON.parse_string(line_str)
	if parsed is Dictionary:
		var resp := _dispatch_single_rpc(cd, parsed as Dictionary)
		if not resp.is_empty():
			_send_json_to_client(cd, resp)
	else:
		_send_json_to_client(cd, {
			"jsonrpc": "2.0",
			"id": null,
			"error": {"code": -32700, "message": "Parse error: invalid JSON"},
		})


func dispatch_in_process(session_ctx: Dictionary, method: String, params: Dictionary = {}, now_ms: int = -1) -> Dictionary:
	## In-process synchronous dispatch using the exact same auth/isolation/lease logic as TCP.
	if not session_ctx.has("id"):
		session_ctx["id"] = 0
	if not session_ctx.has("authenticated"):
		session_ctx["authenticated"] = false
	if not session_ctx.has("char_id"):
		session_ctx["char_id"] = ""
	if not session_ctx.has("lease_id"):
		session_ctx["lease_id"] = ""
	return _execute_method(session_ctx, method, params, now_ms)


func _dispatch_single_rpc(cd: Dictionary, req: Dictionary) -> Dictionary:
	var has_id: bool = req.has("id")
	var req_id: Variant = req.get("id", null)
	var method: String = String(req.get("method", ""))
	var params: Dictionary = req.get("params", {}) if req.get("params", null) is Dictionary else {}

	var res := _execute_method(cd, method, params)
	if not has_id:
		return {}
	if res.has("_rpc_error"):
		return {
			"jsonrpc": "2.0",
			"id": req_id,
			"error": res["_rpc_error"],
		}
	return {
		"jsonrpc": "2.0",
		"id": req_id,
		"result": res,
	}


func _check_cross_resident_param(bound_cid: String, params: Dictionary) -> bool:
	for k in ["char_id", "target_char_id", "resident_id"]:
		if params.has(k):
			var req_c := _norm_cid(String(params[k]))
			if not req_c.is_empty() and req_c != bound_cid:
				return false
	return true


func _validate_active_lease(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var req_lease := String(params.get("lease_id", cd.get("lease_id", ""))).strip_edges()
	if not _leases.has(bound_cid):
		return {"ok": false, "reason": "lease_expired"}
	var lease: Dictionary = _leases[bound_cid]
	if now_ms >= int(lease.get("expires_ms", 0)):
		_drop_lease(bound_cid, "lease_timeout")
		return {"ok": false, "reason": "lease_expired"}
	if req_lease.is_empty() or String(lease.get("lease_id", "")) != req_lease:
		return {"ok": false, "reason": "invalid_lease"}
	if int(lease.get("client_id", -1)) != int(cd.get("id", -2)):
		return {"ok": false, "reason": "lease_owned_by_other_connection"}
	return {"ok": true, "lease": lease}


func _find_actor(cid_l: String) -> ValleyResidentActor:
	if scene_loader == null:
		return null
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and _norm_cid(act.char_id) == cid_l:
			return act
	return null


func _record_receipt(key: String, fingerprint: String, result: Dictionary) -> void:
	_action_receipts[key] = {
		"fingerprint": fingerprint,
		"result": result.duplicate(true),
	}
	_receipt_order.append(key)
	while _receipt_order.size() > MAX_ACTION_RECEIPTS:
		var oldest := String(_receipt_order.pop_front())
		_action_receipts.erase(oldest)


func _execute_method(cd: Dictionary, method: String, params: Dictionary, now_ms: int = -1) -> Dictionary:
	var t_ms := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	tick_leases(t_ms)
	_sync_private_chat_slot()

	if method == "session.authenticate":
		return _handle_authenticate(cd, params, t_ms)

	if not bool(cd.get("authenticated", false)):
		return {"_rpc_error": {"code": -32001, "message": "Authentication required", "data": {"reason": "unauthenticated"}}}

	var bound_cid := _norm_cid(String(cd.get("char_id", "")))
	if bound_cid.is_empty():
		return {"_rpc_error": {"code": -32001, "message": "Invalid authenticated identity", "data": {"reason": "unauthenticated"}}}

	if not _check_cross_resident_param(bound_cid, params):
		return {"ok": false, "reason": "forbidden_cross_resident_access", "char_id": bound_cid}

	match method:
		"session.heartbeat":
			return _handle_heartbeat(cd, bound_cid, params, t_ms)
		"session.release":
			return _handle_release(cd, bound_cid, params)
		"self.observe":
			return _handle_observe(bound_cid)
		"self.activity":
			return _handle_activity(bound_cid)
		"action.submit":
			return _handle_action_submit(cd, bound_cid, params, t_ms)
		"action.cancel":
			return _handle_action_cancel(cd, bound_cid, params, t_ms)
		"action.resume":
			return _handle_action_resume(cd, bound_cid, params, t_ms)
		"events.read":
			var req_cur := int(params.get("cursor", 0))
			var req_lim := int(params.get("limit", 64))
			return resident_events.read_since(bound_cid, req_cur, req_lim)
		"events.ack":
			var ack_cur := int(params.get("cursor", 0))
			return resident_events.ack_cursor(bound_cid, ack_cur)
		"chat.send":
			return _handle_chat_send(cd, bound_cid, params, t_ms)
		"chat.history":
			var hist_lim := int(params.get("limit", 50))
			var msgs := private_chat.get_history(bound_cid, hist_lim)
			return {
				"ok": true,
				"char_id": bound_cid,
				"count": msgs.size(),
				"unread_count": private_chat.get_unread_count(bound_cid),
				"messages": msgs,
			}
		"offer.respond":
			return _handle_offer_respond(cd, bound_cid, params, t_ms)
		"journal.personal":
			return _handle_journal_personal(bound_cid, params)

	return {"_rpc_error": {"code": -32601, "message": "Method not found: " + method, "data": {"reason": "method_not_found"}}}


# =============================================================================
# Method Handlers (Strictly Bound to Authenticated Resident)
# =============================================================================
func _handle_authenticate(cd: Dictionary, params: Dictionary, now_ms: int) -> Dictionary:
	var tok := String(params.get("token", "")).strip_edges()
	var bound_cid := _resolve_token_cid(tok)
	if bound_cid.is_empty():
		return {"ok": false, "reason": "invalid_credentials"}
	# If caller optionally supplied char_id, reject any attempt to claim another resident!
	if params.has("char_id"):
		var claimed := _norm_cid(String(params["char_id"]))
		if not claimed.is_empty() and claimed != bound_cid:
			return {"ok": false, "reason": "identity_mismatch"}

	var ttl_ms := clampi(int(params.get("lease_ttl_ms", default_lease_ttl_ms)), MIN_LEASE_TTL_MS, MAX_LEASE_TTL_MS)
	var offline_summary := _build_offline_summary(bound_cid)
	_lease_seq += 1
	var lid := "lease_%s_%d" % [bound_cid, _lease_seq]
	_leases[bound_cid] = {
		"lease_id": lid,
		"client_id": int(cd.get("id", 0)),
		"acquired_ms": now_ms,
		"expires_ms": now_ms + ttl_ms,
		"ttl_ms": ttl_ms,
	}
	cd["authenticated"] = true
	cd["char_id"] = bound_cid
	cd["lease_id"] = lid
	lease_acquired.emit(bound_cid, lid)
	return {
		"ok": true,
		"char_id": bound_cid,
		"lease_id": lid,
		"world_epoch": get_world_epoch(),
		"lease_ttl_ms": ttl_ms,
		"cursor": resident_events.get_latest_cursor(bound_cid),
		"offline_summary": offline_summary,
	}


func _handle_heartbeat(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var chk := _validate_active_lease(cd, bound_cid, params, now_ms)
	if not bool(chk.get("ok", false)):
		return chk
	var lease: Dictionary = chk["lease"]
	var ttl_ms := int(lease.get("ttl_ms", default_lease_ttl_ms))
	if params.has("lease_ttl_ms"):
		ttl_ms = clampi(int(params["lease_ttl_ms"]), MIN_LEASE_TTL_MS, MAX_LEASE_TTL_MS)
		lease["ttl_ms"] = ttl_ms
	lease["expires_ms"] = now_ms + ttl_ms
	_leases[bound_cid] = lease
	return {
		"ok": true,
		"char_id": bound_cid,
		"lease_id": String(lease["lease_id"]),
		"world_epoch": get_world_epoch(),
		"lease_ttl_ms": ttl_ms,
		"remaining_ms": ttl_ms,
	}


func _handle_release(cd: Dictionary, bound_cid: String, params: Dictionary) -> Dictionary:
	var req_lease := String(params.get("lease_id", cd.get("lease_id", ""))).strip_edges()
	if _leases.has(bound_cid):
		var cur_lid := String((_leases[bound_cid] as Dictionary).get("lease_id", ""))
		if not req_lease.is_empty() and req_lease != cur_lid:
			return {"ok": false, "reason": "invalid_lease"}
	var reason := String(params.get("reason", "graceful_release")).strip_edges()
	if reason.is_empty():
		reason = "graceful_release"
	var kept_act := _drop_lease(bound_cid, reason)
	return {
		"ok": true,
		"char_id": bound_cid,
		"released": true,
		"reason": reason,
		"kept_activity": kept_act,
	}


func _build_physical_feelings(bound_cid: String, act: ValleyResidentActor) -> Dictionary:
	var env_info := {
		"indoor": scene_loader.is_indoor_scene if scene_loader != null else true,
		"weather": scene_loader.scene_weather if scene_loader != null else "clear_pollen",
		"solar_hour": float(main_ctrl.get("solar_hour")) if main_ctrl != null else 10.5,
		"seated": act.is_seated_or_seating() if act != null else false,
	}
	if resident_needs != null and resident_needs.has_method("get_feelings_for_agent"):
		var raw_f: Variant = resident_needs.call("get_feelings_for_agent", bound_cid, env_info)
		if raw_f is Dictionary:
			return (raw_f as Dictionary).duplicate(true)

	# Natural-language physical & environmental feelings (ZERO raw numbers, ZERO recommended actions)
	var body_txt := "身体感觉舒展轻松"
	if act != null and act.is_seated_or_seating():
		body_txt = "坐着很安稳，呼吸平稳放松"
	var env_txt := "室内安静温和"
	if scene_loader != null and not scene_loader.is_indoor_scene:
		var w := scene_loader.scene_weather
		if "rain" in w:
			env_txt = "外头正落着细雨，空气里带点潮润的草木味"
		else:
			env_txt = "微风拂过小岛，光线柔和舒适"
	var hr := float(env_info["solar_hour"])
	var time_feel := "日头温和"
	if hr < 7.0:
		time_feel = "清晨微凉清爽"
	elif hr >= 17.0 and hr < 19.5:
		time_feel = "傍晚霞光柔暖"
	elif hr >= 19.5 or hr < 5.0:
		time_feel = "夜色静谧"
	return {
		"body": body_txt,
		"environment": "%s，%s" % [env_txt, time_feel],
		"summary": "%s；%s" % [body_txt, env_txt],
	}


func _handle_observe(bound_cid: String) -> Dictionary:
	var ws = _get_ws()
	var act := _find_actor(bound_cid)
	var sc_path := scene_loader.current_scene_path if scene_loader != null else ""
	if act == null and ws != null and ws.get("residents") is Dictionary:
		var res_map: Dictionary = ws.get("residents")
		for rk in res_map.keys():
			if _norm_cid(String(rk)) == bound_cid and res_map[rk] is Dictionary:
				sc_path = String((res_map[rk] as Dictionary).get("scene_path", sc_path))
				break
	var place_name := JournalLedger.scene_display_name(sc_path)
	var my_pos := act.current_anchor_pos if act != null else Vector3.ZERO
	var in_live_scene := (act != null and scene_loader != null and sc_path == scene_loader.current_scene_path)

	# 1. Local visible residents (same scene ONLY; no private chats, no raw scores)
	var visible_residents: Array[Dictionary] = []
	if in_live_scene and scene_loader != null:
		for other in scene_loader.resident_actors:
			if not is_instance_valid(other):
				continue
			var oid := _norm_cid(other.char_id)
			if oid == bound_cid:
				continue
			var dist := other.current_anchor_pos.distance_to(my_pos)
			if dist > 14.0:
				continue
			var other_act := _snapshot_resident_activity(oid)
			var other_name := String(other.character_spec.get("name", "")).strip_edges()
			if other_name.is_empty():
				other_name = oid
			visible_residents.append({
				"char_id": oid,
				"name": other_name,
				"pos": [snappedf(other.current_anchor_pos.x, 0.01), snappedf(other.current_anchor_pos.y, 0.01), snappedf(other.current_anchor_pos.z, 0.01)],
				"distance_m": snappedf(dist, 0.1),
				"seated": other.is_seated_or_seating(),
				"held_prop": other.equipped_prop_id,
				"activity_kind": String(other_act.get("kind", "")),
			})

	# 2. Reachable items (own held, own backpack, and same-scene world surface/ground items)
	var reachable_items: Array[Dictionary] = []
	if ws != null and ws.get("item_ledger") != null:
		var ledger = ws.item_ledger
		var all_items: Array[Dictionary] = ledger.list_items({})
		for it in all_items:
			var loc: Dictionary = it.get("location", {})
			var lkind := String(loc.get("kind", ""))
			var include_it := false
			if lkind in ["held", "backpack"] and _norm_cid(String(loc.get("holder_id", ""))) == bound_cid:
				include_it = true
			elif lkind in ["world_surface", "world_ground"] and String(loc.get("scene_path", "")) == sc_path:
				include_it = true
			if not include_it:
				continue
			var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
			var entry := {
				"item_id": String(it.get("item_id", "")),
				"kind": String(it.get("kind", "")),
				"title": String(it.get("title", "")),
				"location_kind": lkind,
				"host_uid": String(loc.get("host_uid", "")),
				"owner_scope": String(it.get("owner_scope", "private")),
				"owner_id": _norm_cid(String(it.get("owner_id", ""))),
			}
			if st.has("reading_progress"):
				entry["reading_progress"] = snappedf(float(st.get("reading_progress", 0.0)), 0.0001)
				entry["pages_read"] = int(st.get("pages_read", 0))
				entry["total_pages"] = int(st.get("total_pages", 120))
			reachable_items.append(entry)

	# 3. Local activities & open slots (seats & affordances in current scene)
	var activities_and_slots: Array[Dictionary] = []
	if in_live_scene and autonomy_director != null and autonomy_director.has_method("discover_scene_affordances"):
		var affs: Array[Dictionary] = autonomy_director.discover_scene_affordances(act)
		for af in affs:
			activities_and_slots.append({
				"role": String(af.get("role", "")),
				"target_uid": String(af.get("inst_uid", "")),
				"label": String(af.get("label", "")),
				"open_slots": int(af.get("open_slots", 1)),
			})

	# 4. Exits (doors/portals in current scene)
	var exits: Array[Dictionary] = []
	if in_live_scene and scene_loader != null:
		for rec in scene_loader.spawned_records:
			var rdata: Dictionary = rec.get("data", {})
			var p_to := String(rdata.get("portal_to", "")).strip_edges()
			if not p_to.is_empty():
				var st_d: Dictionary = (rec.get("capabilities", {}) as Dictionary).get("state", {})
				exits.append({
					"portal_uid": String(rdata.get("inst_uid", "")),
					"label": JournalLedger.scene_display_name(p_to),
					"target_scene": p_to,
					"locked": bool(st_d.get("locked", false)),
				})
		if scene_loader.is_indoor_scene and scene_loader.room_spec is Dictionary:
			var ex_to := String(scene_loader.room_spec.get("exit_portal_to", "")).strip_edges()
			if not ex_to.is_empty():
				exits.append({
					"portal_uid": "room_exit_door",
					"label": JournalLedger.scene_display_name(ex_to),
					"target_scene": ex_to,
					"locked": false,
				})

	# 5. Own pending offers ONLY
	var my_offers: Array[Dictionary] = []
	for oid in _pending_offers.keys():
		var od: Dictionary = _pending_offers[oid]
		if String(od.get("to_id", "")) == bound_cid and String(od.get("status", "")) == "pending":
			my_offers.append(od.duplicate(true))

	var day_serial := 1
	if ws != null and ws.get("clock") is Dictionary:
		day_serial = maxi(1, int((ws.get("clock") as Dictionary).get("day_serial", 1)))

	var heard: Array[Dictionary] = []
	for hv in _heard_speech.get(bound_cid, []):
		if hv is Dictionary:
			heard.append((hv as Dictionary).duplicate(true))

	return {
		"ok": true,
		"char_id": bound_cid,
		"world_epoch": get_world_epoch(),
		"world_time": {
			"solar_hour": snappedf(float(main_ctrl.get("solar_hour")) if main_ctrl != null else 10.5, 0.01),
			"day_serial": day_serial,
			"weather": scene_loader.scene_weather if scene_loader != null else "clear_pollen",
			"indoor": scene_loader.is_indoor_scene if scene_loader != null else true,
		},
		"location": {
			"scene_path": sc_path,
			"place_name": place_name,
			"pos": [snappedf(my_pos.x, 0.01), snappedf(my_pos.y, 0.01), snappedf(my_pos.z, 0.01)],
			"seated": act.is_seated_or_seating() if act != null else false,
			"seat_uid": act.occupied_socket_uid if act != null else "",
		},
		"visible_residents": visible_residents,
		"reachable_items": reachable_items,
		"activities_and_slots": activities_and_slots,
		"exits": exits,
		"heard_speech": heard,
		"physical_feelings": _build_physical_feelings(bound_cid, act),
		"unread_private_chat_count": private_chat.get_unread_count(bound_cid),
		"pending_offers": my_offers,
		"agent_queue_paused": bool(_agent_queue_paused.get(bound_cid, false)),
	}


func _handle_activity(bound_cid: String) -> Dictionary:
	var act_rec := _snapshot_resident_activity(bound_cid)
	var phase := String(act_rec.get("phase", "idle"))
	var progress := float(act_rec.get("current_progress", act_rec.get("progress", 0.0)))
	var item_id := String(act_rec.get("item_id", ""))
	var item_title := String(act_rec.get("item_title", ""))
	var ws = _get_ws()
	if not item_id.is_empty() and ws != null and ws.get("item_ledger") != null:
		var it: Dictionary = ws.item_ledger.get_item(item_id)
		if not it.is_empty():
			var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
			if st.has("reading_progress"):
				progress = float(st["reading_progress"])
			if item_title.is_empty():
				item_title = String(it.get("title", ""))
	var queued: Array[Dictionary] = []
	for qv in _agent_queues.get(bound_cid, []):
		if qv is Dictionary:
			queued.append((qv as Dictionary).duplicate(true))
	var control_owner := "player" if _has_player_priority(bound_cid) else ("agent" if is_agent_online(bound_cid) else "autonomy")
	return {
		"ok": true,
		"char_id": bound_cid,
		"world_epoch": get_world_epoch(),
		"active": not act_rec.is_empty(),
		"activity": act_rec,
		"kind": String(act_rec.get("kind", "")),
		"phase": phase,
		"progress": snappedf(progress, 0.0001),
		"item_id": item_id,
		"item_title": item_title,
		"queued_steps": queued,
		"queue_paused": bool(_agent_queue_paused.get(bound_cid, false)),
		"control_owner": control_owner,
	}


func _handle_action_submit(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk

	var req_id := String(params.get("request_id", "")).strip_edges()
	if req_id.is_empty() or req_id.length() > 128:
		return {"ok": false, "reason": "invalid_request_id"}

	if not params.has("epoch") or not (params["epoch"] is int or params["epoch"] is float):
		return {"ok": false, "reason": "missing_epoch", "current_epoch": get_world_epoch()}
	var req_epoch := int(params["epoch"])
	var cur_epoch := get_world_epoch()
	if req_epoch != cur_epoch:
		return {
			"ok": false,
			"reason": "stale_epoch",
			"submitted_epoch": req_epoch,
			"current_epoch": cur_epoch,
		}

	var verb := String(params.get("verb", "")).strip_edges().to_lower()
	var args: Dictionary = (params.get("args", {}) as Dictionary).duplicate(true) if params.get("args", null) is Dictionary else {}
	var queue_mode := String(params.get("queue_mode", "replace")).strip_edges().to_lower()
	if not (queue_mode in ["replace", "append"]):
		queue_mode = "replace"

	# Request deduplication strictly per (char_id, epoch, request_id)
	var receipt_key := "%s::%d::%s" % [bound_cid, req_epoch, req_id]
	var fingerprint := JSON.stringify([verb, args, queue_mode], "", true, true).sha256_text()
	if _action_receipts.has(receipt_key):
		var prev: Dictionary = _action_receipts[receipt_key]
		if String(prev.get("fingerprint", "")) != fingerprint:
			return {
				"ok": false,
				"reason": "request_id_conflict",
				"request_id": req_id,
				"epoch": req_epoch,
			}
		var replay: Dictionary = (prev["result"] as Dictionary).duplicate(true)
		replay["replayed"] = true
		return replay

	# Reject forbidden editor/director verbs
	if verb.is_empty() or ("." in verb) or not (verb in ALLOWED_VERBS):
		return {"ok": false, "reason": "forbidden_verb", "verb": verb}

	# Priority hierarchy: Player explicit command > Agent
	if _has_player_priority(bound_cid):
		return {"ok": false, "reason": "preempted_by_player", "char_id": bound_cid}

	if queue_mode == "append" and (bool(_agent_queue_paused.get(bound_cid, false)) or not _snapshot_resident_activity(bound_cid).is_empty() or not (_agent_queues.get(bound_cid, []) as Array).is_empty()):
		var q_arr: Array = _agent_queues.get(bound_cid, [])
		q_arr.append({"request_id": req_id, "verb": verb, "args": args})
		_agent_queues[bound_cid] = q_arr
		var q_res := {
			"ok": true,
			"char_id": bound_cid,
			"request_id": req_id,
			"epoch": req_epoch,
			"verb": verb,
			"queued": true,
			"queue_len": q_arr.size(),
			"replayed": false,
		}
		_record_receipt(receipt_key, fingerprint, q_res)
		return q_res

	if queue_mode == "replace":
		_agent_queues[bound_cid] = []
		_agent_queue_paused[bound_cid] = false

	var exec_res := _execute_resident_verb(bound_cid, verb, args)
	exec_res["char_id"] = bound_cid
	exec_res["request_id"] = req_id
	exec_res["epoch"] = req_epoch
	exec_res["verb"] = verb
	exec_res["replayed"] = false
	_record_receipt(receipt_key, fingerprint, exec_res)
	resident_action_dispatched.emit(bound_cid, verb, args, exec_res.duplicate(true))

	if not bool(exec_res.get("ok", false)):
		_agent_queue_paused[bound_cid] = true
		notify_resident_event(bound_cid, "action_failed", {
			"request_id": req_id,
			"verb": verb,
			"reason": String(exec_res.get("reason", "action_failed")),
		}, "high", now_ms)

	return exec_res


func _execute_resident_verb(bound_cid: String, verb: String, args: Dictionary) -> Dictionary:
	var ws = _get_ws()
	var act := _find_actor(bound_cid)
	match verb:
		"read", "continue_reading":
			var req_iid := String(args.get("item_id", "")).strip_edges()
			var cur_act := _snapshot_resident_activity(bound_cid)
			if String(cur_act.get("kind", "")) == "reading":
				var cur_iid := String(cur_act.get("item_id", ""))
				if req_iid.is_empty() or req_iid == cur_iid:
					return {
						"ok": true,
						"continued": true,
						"item_id": cur_iid,
						"item_title": String(cur_act.get("item_title", "")),
						"progress": float(cur_act.get("current_progress", 0.0)),
					}
			if autonomy_director != null and autonomy_director.has_method("start_reading_activity"):
				var r_res: Dictionary = autonomy_director.start_reading_activity(
					bound_cid,
					req_iid,
					"agent",
					bool(args.get("instant", false))
				)
				return r_res
			return {"ok": false, "reason": "reading_unavailable"}

		"stop", "stop_activity", "idle":
			if autonomy_director != null and autonomy_director.has_method("interrupt_resident_activity"):
				autonomy_director.interrupt_resident_activity(bound_cid, String(args.get("reason", "agent_stop")))
				return {"ok": true, "stopped": true}
			return {"ok": true, "stopped": false}

		"walk", "move_to":
			if act == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			var tp_v: Variant = args.get("target_pos", null)
			if not (tp_v is Array) or (tp_v as Array).size() < 3:
				return {"ok": false, "reason": "invalid_target_pos"}
			var tp := Vector3(float(tp_v[0]), float(tp_v[1]), float(tp_v[2]))
			if not (is_finite(tp.x) and is_finite(tp.y) and is_finite(tp.z)):
				return {"ok": false, "reason": "invalid_target_pos"}
			if autonomy_director != null:
				autonomy_director.interrupt_resident_activity(bound_cid, "agent_move")
				autonomy_director.notify_external_override(bound_cid, 12.0)
			act.walk_to_world_pos(tp, clampf(float(args.get("speed_m_s", 1.75)), 0.5, 4.0))
			return {"ok": true, "target_pos": [snappedf(tp.x, 0.01), snappedf(tp.y, 0.01), snappedf(tp.z, 0.01)]}

		"sit":
			if act == null or scene_loader == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			var seat_info: Dictionary = scene_loader.find_nearest_seat_anchor(act.current_anchor_pos, 10.0, true, act)
			if not bool(seat_info.get("found", false)):
				return {"ok": false, "reason": "no_open_seat"}
			if autonomy_director != null:
				autonomy_director.notify_external_override(bound_cid, 12.0)
			act.sit_at_socket(seat_info, bool(args.get("instant", false)))
			return {"ok": true, "seat_uid": String(seat_info.get("socket_uid", ""))}

		"stand":
			if act == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			if act.is_seated_or_seating():
				act.stand_up_to(act.last_stand_pos, bool(args.get("instant", false)))
			return {"ok": true, "standing": true}

		"emote", "say":
			if act == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			var em := String(args.get("emote", "")).strip_edges()
			var tx := String(args.get("text", "")).strip_edges()
			var dur := clampf(float(args.get("duration_s", 6.0)), 1.0, 20.0)
			act.show_pixel_bubble(em, tx, dur)
			if not tx.is_empty():
				record_heard_speech(bound_cid, tx, act.current_anchor_pos, float(args.get("hear_radius_m", 8.0)), String(args.get("directed_to", "")))
			return {"ok": true, "emote": em, "text": tx}

		"pickup_item":
			if ws == null or ws.get("item_ledger") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var pk_iid := String(args.get("item_id", "")).strip_edges()
			var it_chk: Dictionary = ws.item_ledger.get_item(pk_iid)
			if it_chk.is_empty():
				return {"ok": false, "reason": "item_not_found"}
			if not ws.item_ledger.can_resident_use_item(it_chk, bound_cid):
				return {"ok": false, "reason": "permission_denied"}
			return ws.item_ledger.pickup_item(scene_loader, bound_cid, pk_iid, bool(args.get("to_hand", true)))

		"stow_item":
			if ws == null or ws.get("item_ledger") == null:
				return {"ok": false, "reason": "session_not_ready"}
			return ws.item_ledger.stow_held_item(scene_loader, bound_cid, String(args.get("item_id", "")).strip_edges())

		"place_item":
			if ws == null or ws.get("item_ledger") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var pl_iid := String(args.get("item_id", "")).strip_edges()
			return ws.item_ledger.place_item_on_surface(scene_loader, bound_cid, pl_iid, {
				"host_uid": String(args.get("host_uid", "")),
				"local_x": float(args.get("local_x", 0.0)),
				"local_z": float(args.get("local_z", 0.0)),
				"rot_y_rel": float(args.get("rot_y_rel", 0.0)),
			})

		"interact":
			if act == null or scene_loader == null or scene_loader.capability_bus == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			var t_uid := String(args.get("target_uid", "")).strip_edges()
			var rec: Dictionary = scene_loader.find_record_by_uid(t_uid)
			if rec.is_empty():
				return {"ok": false, "reason": "target_not_found"}
			var act_id := String(args.get("action", "interact")).strip_edges()
			var ok_i: bool = scene_loader.capability_bus.invoke_asset_action(scene_loader, t_uid, act_id, {}, 0)
			return {"ok": ok_i, "target_uid": t_uid, "action": act_id}

		"wait":
			return {"ok": true, "waited": true}

	return {"ok": false, "reason": "forbidden_verb"}


func _handle_action_cancel(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk
	if _has_player_priority(bound_cid):
		return {"ok": false, "reason": "preempted_by_player", "char_id": bound_cid}
	var clear_q := bool(params.get("clear_queue", true))
	var cleared := 0
	if clear_q:
		cleared = (_agent_queues.get(bound_cid, []) as Array).size()
		_agent_queues[bound_cid] = []
		_agent_queue_paused[bound_cid] = false
	if autonomy_director != null and autonomy_director.has_method("interrupt_resident_activity"):
		autonomy_director.interrupt_resident_activity(bound_cid, String(params.get("reason", "agent_cancel")))
	return {
		"ok": true,
		"char_id": bound_cid,
		"cancelled": true,
		"cleared_queue_count": cleared,
	}


func _handle_action_resume(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk
	if _has_player_priority(bound_cid):
		return {"ok": false, "reason": "preempted_by_player", "char_id": bound_cid}
	_agent_queue_paused[bound_cid] = false
	var q_arr: Array = _agent_queues.get(bound_cid, [])
	var dispatched: Dictionary = {}
	if not q_arr.is_empty():
		var next_step: Dictionary = q_arr.pop_front()
		_agent_queues[bound_cid] = q_arr
		dispatched = _execute_resident_verb(
			bound_cid,
			String(next_step.get("verb", "")),
			next_step.get("args", {}) if next_step.get("args", null) is Dictionary else {}
		)
	return {
		"ok": true,
		"char_id": bound_cid,
		"resumed": true,
		"queue_len": q_arr.size(),
		"dispatched": dispatched,
	}


func _handle_chat_send(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk
	var txt := String(params.get("text", "")).strip_edges()
	if txt.is_empty():
		return {"ok": false, "reason": "empty_message"}
	var meta: Dictionary = (params.get("meta", {}) as Dictionary).duplicate(true) if params.get("meta", null) is Dictionary else {}
	var res := private_chat.append_message(bound_cid, "resident", txt, meta)
	if bool(res.get("ok", false)):
		private_chat_updated.emit(bound_cid, (res["message"] as Dictionary).duplicate(true), int(res.get("unread_count", 0)))
	return res


func _handle_offer_respond(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk
	var oid := String(params.get("offer_id", "")).strip_edges()
	if oid.is_empty() or not _pending_offers.has(oid):
		return {"ok": false, "reason": "offer_not_found"}
	var offer: Dictionary = _pending_offers[oid]
	if String(offer.get("to_id", "")) != bound_cid:
		return {"ok": false, "reason": "forbidden_cross_resident_access"}
	if String(offer.get("status", "")) != "pending":
		return {"ok": false, "reason": "offer_already_resolved", "status": String(offer.get("status", ""))}
	var accept := bool(params.get("accept", false))
	offer["status"] = "accepted" if accept else "declined"
	offer["resolved_unix"] = int(Time.get_unix_time_from_system())
	_pending_offers[oid] = offer

	var transfer_done := false
	var ws = _get_ws()
	var iid := String(offer.get("item_id", ""))
	if accept and not iid.is_empty() and ws != null and ws.get("item_ledger") != null:
		var ledger = ws.item_ledger
		if ledger.items.has(iid):
			var it: Dictionary = ledger.items[iid]
			var mode_s := String(offer.get("mode", ""))
			if mode_s == "give":
				it["owner_id"] = bound_cid
				var free_s: int = ledger.find_free_backpack_slot(bound_cid)
				if free_s >= 0:
					it["location"] = {"kind": "backpack", "holder_id": bound_cid, "slot_idx": free_s}
				transfer_done = true
			elif mode_s == "borrow":
				var free_b: int = ledger.find_free_backpack_slot(bound_cid)
				if free_b >= 0:
					it["location"] = {"kind": "backpack", "holder_id": bound_cid, "slot_idx": free_b}
				transfer_done = true

	var out := {
		"ok": true,
		"char_id": bound_cid,
		"offer_id": oid,
		"accepted": accept,
		"status": String(offer["status"]),
		"transfer_applied": transfer_done,
		"offer": offer.duplicate(true),
	}
	offer_responded.emit(bound_cid, oid, accept, out.duplicate(true))
	return out


func _handle_journal_personal(bound_cid: String, params: Dictionary) -> Dictionary:
	var ws = _get_ws()
	if ws == null or ws.get("journal_ledger") == null:
		return {"ok": false, "reason": "session_not_ready"}
	var jl = ws.journal_ledger
	var limit := int(params.get("limit", 24))
	var kind := String(params.get("kind", "")).strip_edges()
	var entries: Array[Dictionary] = []
	if params.has("min_day") or params.has("max_day"):
		var min_d := int(params.get("min_day", 1))
		var max_d := int(params.get("max_day", min_d))
		entries = jl.query_by_day_range(min_d, max_d, bound_cid, kind)
		if limit > 0 and entries.size() > limit:
			entries = entries.slice(entries.size() - limit)
	else:
		entries = jl.query_entries(bound_cid, limit, kind)
	return {
		"ok": true,
		"char_id": bound_cid,
		"count": entries.size(),
		"entries": entries,
	}
