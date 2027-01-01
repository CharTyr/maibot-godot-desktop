extends Node
## Independent Identity-Scoped Resident Agent Gateway (NDJSON JSON-RPC 2.0 over loopback TCP + in-process API).
##
## Architectural Isolation & Security Guarantees (Foundation §5, Sub-wave 1B G6):
##   - Completely isolated from Director/Editor RPC (`valley_agent_rpc_daemon.gd`, port 19770).
##   - Default port 19780 (override via `--resident-port=<port>` or `MAI_VALLEY_RESIDENT_PORT`),
##     bound strictly to 127.0.0.1 ONLY when enabled; in-process API is always active.
##   - Cryptographic per-resident credentials (min 16 chars, unique across residents, SHA-256 hash ONLY —
##     plaintext tokens are NEVER stored in memory or exported state).
##   - Monotonic per-resident `credential_gen` checked on EVERY RPC (including read-only endpoints);
##     `revoke_resident()` or `takeover: true` immediately increments `credential_gen`, clears auth, and
##     disconnects all active TCP sockets for that resident.
##   - Strict lease semantics: active lease blocks new sessions with `lease_held` unless `takeover: true`;
##     `session.release` requires a valid active `lease_id` owned by the calling connection.
##   - Per-resident isolated `request_id` replay receipts (cap 256 per resident) bound to `world_session.world_epoch`,
##     persisted via `export_state()`/`import_state()`, and wiped cleanly on `reset_for_slot_change()`.
##   - Item & journal mutations are delegated cleanly to mode-specific subclasses (e.g. `IsleResidentGateway`).

signal lease_acquired(char_id: String, lease_id: String)
signal lease_released(char_id: String, lease_id: String, reason: String)
signal lease_expired(char_id: String, lease_id: String, reason: String)
signal private_chat_updated(char_id: String, message: Dictionary, unread_count: int)
signal offer_responded(char_id: String, offer_id: String, accept: bool, result: Dictionary)
signal resident_action_dispatched(char_id: String, verb: String, args: Dictionary, result: Dictionary)

const PrivateChatStore = preload("res://scripts/valley_private_chat_store.gd")
const ResidentEvents = preload("res://scripts/valley_resident_events.gd")

const DEFAULT_PORT: int = 19780
const PORT_DISCOVERY_PATH: String = "user://resident_gateway_port.json"
const MAX_RPC_BUFFER_BYTES: int = 1024 * 1024
const MAX_OUTBOUND_BUFFER_BYTES: int = 4 * 1024 * 1024
const DEFAULT_LEASE_TTL_MS: int = 60000
const MAX_COMPANION_LEASE_TTL_MS: int = 30000
const MIN_LEASE_TTL_MS: int = 400
const MAX_LEASE_TTL_MS: int = 180000
const WS_RECONNECT_BACKOFF_MS: int = 2500
const MIN_TOKEN_LENGTH: int = 16
const MAX_HEARD_SPEECH: int = 32
const MAX_HEAR_RADIUS_M: float = 8.0
const MAX_REACH_DIST_M: float = 4.5
const MAX_INTERACT_REACH_M: float = 2.8
const MAX_RECEIPTS_PER_RESIDENT: int = 256
const MAX_AGENT_QUEUE_LEN: int = 8
const MAX_WAKES_PER_WINDOW: int = 6
const WAKE_WINDOW_MS: int = 5000
const MAX_TCP_CLIENTS: int = 32
const MAX_WS_CLIENTS: int = 32
const MAX_LINES_PER_TICK: int = 64
const POLL_BUDGET_USEC: int = 2000
const ACCEPT_BUDGET_USEC: int = 500
const MAX_ACCEPTS_PER_TICK: int = 4
const MIN_LINES_PER_TURN: int = 8
const MAX_TCP_READ_BYTES: int = 65536
const MAX_WS_OUTBOUND_QUEUE: int = 256
const MAX_PENDING_OFFERS: int = 64
const UNAUTH_IDLE_TIMEOUT_MS: int = 15000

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
	"cook",
	"host_meal",
	"eat",
	"offer_item",
	"enter_portal",
	"annotate_journal",
	"post_letter",
	"contribute",
]

var main_ctrl: Control = null
var scene_loader: Variant = null
var autonomy_director: Node = null
var world_session = null
var action_scheduler = null
var resident_needs = null

var private_chat = PrivateChatStore.new()
var resident_events = ResidentEvents.new()

var tcp_server: TCPServer = null
var active_port: int = 0
var configured_port: int = DEFAULT_PORT
var tcp_disabled_by_flag: bool = false
var is_listening: bool = false
var default_lease_ttl_ms: int = DEFAULT_LEASE_TTL_MS
var ws_peer: WebSocketPeer = null
var ws_relay_url: String = ""
var ws_connected: bool = false
var _ws_reconnect_after_ms: int = 0
var _ws_out_queue: Array[String] = []
var _ws_out_queue_bytes: int = 0

var _world_epoch: int = 1
var _clients_by_id: Dictionary = {} # client_id: int -> Dictionary
var _ws_clients_by_sid: Dictionary = {} # stream_id: String -> client_id: int
var _next_client_id: int = 1
var _next_poll_index: int = 0
var last_poll_lines: int = 0
var last_poll_usec: int = 0
var peak_tcp_buffer_bytes: int = 0
var _lease_seq: int = 0
var _offer_seq: int = 0
var _active_req_id: String = ""
var _active_req_epoch: int = 1

# Credentials (SHA-256 hashes ONLY — plaintext tokens are NEVER stored!)
var _token_hash_to_cid: Dictionary = {}
var _cid_to_token_hash: Dictionary = {}
var _credential_gen: Dictionary = {} # cid_lower -> int (monotonically increasing)
# Companion-scoped credentials (SHA-256 hashes ONLY; strictly bound to maibot_companion & Tab 1 UI permissions!)
var _companion_token_hash_to_cid: Dictionary = {}
var _cid_to_companion_token_hash: Dictionary = {}
var _companion_credential_gen: Dictionary = {} # cid_lower -> int (monotonically increasing)

# Active leases: cid_lower -> {lease_id, client_id, acquired_ms, expires_ms, ttl_ms, credential_gen, client_kind, credential_scope}
var _leases: Dictionary = {}
# Per-resident companion bridge permissions (non-secret; actions strictly default OFF!)
var _companion_permissions: Dictionary = {} # cid_lower -> {allow_observe, allow_game_actions, proactive_enabled}
# Offline tracking: cid_lower -> {since_cursor, since_unix, last_reason, last_activity}
var _offline_state: Dictionary = {}
# Per-resident isolated deduplication receipts:
# cid_lower -> {"map": {"<epoch>::<request_id>": {fingerprint, result, epoch, method}}, "order": Array[String]}
var _resident_receipts: Dictionary = {}
# Short per-resident Agent action queues & pause state (cap <= MAX_AGENT_QUEUE_LEN)
var _agent_queues: Dictionary = {}
var _agent_queue_paused: Dictionary = {}
# Player priority override markers (in addition to optional action_scheduler)
var _player_priority_holds: Dictionary = {}

## Multi-resident Phase 1: control generation tracking (player > agent > autonomy handoffs).
## cid_lower -> control_gen observed at the last player ownership handoff.
var _handoff_control_gen: Dictionary = {}
# Pending offers: offer_id -> dict
var _pending_offers: Dictionary = {}
# First-person heard speech ring buffer: cid_lower -> Array[Dictionary]
var _heard_speech: Dictionary = {}
# Telemetry & wake rate-limit windows
var _wake_push_counts: Dictionary = {}
var _offline_wake_blocked_counts: Dictionary = {}
var _wake_rate_timestamps: Dictionary = {} # cid_lower -> Array[int]
var _wake_rate_limited_counts: Dictionary = {}
var _crypto: Crypto = Crypto.new()


func setup(
	p_main: Control = null,
	p_loader: Variant = null,
	p_autonomy: Node = null,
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
	var all_args: PackedStringArray = OS.get_cmdline_args()
	all_args.append_array(OS.get_cmdline_user_args())
	for flag_arg in all_args:
		if flag_arg == "--no-resident-gateway":
			tcp_disabled_by_flag = true
			should_listen = false
			ws_relay_url = ""
			break
	if not tcp_disabled_by_flag:
		var env_p: String = OS.get_environment("MAI_VALLEY_RESIDENT_PORT").strip_edges()
		if not env_p.is_empty():
			should_listen = true
			if env_p.is_valid_int():
				req_port = int(env_p)
	for arg in OS.get_cmdline_user_args():
		if not tcp_disabled_by_flag and arg.begins_with("--resident-port="):
			should_listen = true
			var p_str: String = arg.substr("--resident-port=".length())
			if p_str.is_valid_int():
				req_port = int(p_str)
		elif not tcp_disabled_by_flag and arg == "--resident-gateway":
			should_listen = true
		elif arg.begins_with("--resident-ws="):
			ws_relay_url = arg.substr("--resident-ws=".length()).strip_edges()
	if ws_relay_url.is_empty() and not tcp_disabled_by_flag:
		ws_relay_url = OS.get_environment("MAI_VALLEY_RESIDENT_WS").strip_edges()
	if should_listen and not tcp_disabled_by_flag:
		start_listening(req_port)
	if not ws_relay_url.is_empty():
		connect_ws_relay(ws_relay_url)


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


func has_any_credentials() -> bool:
	return not _cid_to_token_hash.is_empty() or not _cid_to_companion_token_hash.is_empty()


func _write_port_discovery(requested_port: int) -> void:
	if active_port <= 0 or OS.has_feature("web"):
		return
	var f := FileAccess.open(PORT_DISCOVERY_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"host": "127.0.0.1",
			"port": active_port,
			"requested_port": requested_port,
			"pid": OS.get_process_id(),
			"updated_unix": int(Time.get_unix_time_from_system()),
		}))
		f.close()


func _clear_port_discovery(bound_port: int) -> void:
	if bound_port <= 0 or OS.has_feature("web") or not FileAccess.file_exists(PORT_DISCOVERY_PATH):
		return
	var raw := FileAccess.get_file_as_string(PORT_DISCOVERY_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		var pd := parsed as Dictionary
		var same_port := int(pd.get("port", -1)) == bound_port
		var same_pid := (not pd.has("pid")) or int(pd.get("pid", -1)) == OS.get_process_id()
		if same_port and same_pid:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(PORT_DISCOVERY_PATH))


func start_listening(base_port: int = DEFAULT_PORT) -> bool:
	configured_port = base_port if base_port > 0 else DEFAULT_PORT
	if tcp_disabled_by_flag or OS.has_feature("web"):
		is_listening = false
		active_port = 0
		return false
	if is_listening and tcp_server != null and tcp_server.is_listening():
		return true
	tcp_server = TCPServer.new()
	for offset in range(16):
		var try_p: int = configured_port + offset
		if tcp_server.listen(try_p, "127.0.0.1") == OK:
			active_port = tcp_server.get_local_port()
			is_listening = true
			if active_port != configured_port:
				push_warning("[ValleyResidentGateway] Requested port %d busy; bound fallback loopback port %d" % [configured_port, active_port])
			_write_port_discovery(configured_port)
			return true
	if tcp_server.listen(0, "127.0.0.1") == OK:
		active_port = tcp_server.get_local_port()
		is_listening = true
		push_warning("[ValleyResidentGateway] Requested port %d range busy; bound ephemeral loopback port %d" % [configured_port, active_port])
		_write_port_discovery(configured_port)
		return true
	is_listening = false
	active_port = 0
	return false


func connect_ws_relay(url: String) -> bool:
	var clean_url := url.strip_edges()
	if clean_url.is_empty():
		disconnect_ws_relay()
		return false
	if not (clean_url.begins_with("ws://") or clean_url.begins_with("wss://")):
		return false
	if ws_peer != null:
		_drop_ws_clients("ws_reconnecting")
		ws_peer.close()
	ws_relay_url = clean_url
	ws_peer = WebSocketPeer.new()
	ws_peer.inbound_buffer_size = MAX_RPC_BUFFER_BYTES + 65536
	ws_peer.outbound_buffer_size = MAX_OUTBOUND_BUFFER_BYTES
	_ws_out_queue.clear()
	_ws_out_queue_bytes = 0
	var err := ws_peer.connect_to_url(clean_url)
	ws_connected = false
	_ws_reconnect_after_ms = 0
	return err == OK


func disconnect_ws_relay() -> void:
	ws_relay_url = ""
	ws_connected = false
	_ws_reconnect_after_ms = 0
	_ws_out_queue.clear()
	_ws_out_queue_bytes = 0
	_drop_ws_clients("ws_disconnected")
	if ws_peer != null:
		ws_peer.close()
		ws_peer = null


func _queue_ws_text(txt: String) -> void:
	if txt.is_empty():
		return
	var txt_bytes := txt.to_utf8_buffer().size()
	if txt_bytes > MAX_OUTBOUND_BUFFER_BYTES:
		return
	if ws_peer != null and ws_peer.get_ready_state() == WebSocketPeer.STATE_OPEN and _ws_out_queue.is_empty():
		if ws_peer.send_text(txt) == OK:
			return
	while _ws_out_queue.size() >= MAX_WS_OUTBOUND_QUEUE or (_ws_out_queue_bytes + txt_bytes > MAX_OUTBOUND_BUFFER_BYTES and not _ws_out_queue.is_empty()):
		var dropped: String = _ws_out_queue.pop_front()
		_ws_out_queue_bytes = maxi(0, _ws_out_queue_bytes - dropped.to_utf8_buffer().size())
	_ws_out_queue.append(txt)
	_ws_out_queue_bytes += txt_bytes


func _flush_ws_out_queue(deadline_usec: int) -> void:
	if ws_peer == null or ws_peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	while not _ws_out_queue.is_empty() and Time.get_ticks_usec() < deadline_usec:
		var head: String = _ws_out_queue[0]
		if ws_peer.send_text(head) != OK:
			break
		_ws_out_queue.pop_front()
		_ws_out_queue_bytes = maxi(0, _ws_out_queue_bytes - head.to_utf8_buffer().size())


func _close_client(cd: Dictionary, reason: String = "peer_disconnected", notify_ws_mux: bool = true, drop_owned_lease: bool = true) -> void:
	if cd.is_empty():
		return
	var cid_num := int(cd.get("id", -1))
	var cid_l := String(cd.get("char_id", ""))
	_clients_by_id.erase(cid_num)
	if cd.has("ws_stream_id"):
		var sid := String(cd.get("ws_stream_id", ""))
		if not sid.is_empty() and int(_ws_clients_by_sid.get(sid, -2)) == cid_num:
			_ws_clients_by_sid.erase(sid)
		if notify_ws_mux and not sid.is_empty() and sid != "__direct__" and ws_peer != null and ws_peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_queue_ws_text(JSON.stringify({"_ws_mux": "close", "stream_id": sid}))
	_clear_client_auth(cd)
	var peer: StreamPeerTCP = cd.get("peer", null)
	if peer != null:
		peer.disconnect_from_host()
	if drop_owned_lease and not cid_l.is_empty() and _leases.has(cid_l):
		if int((_leases[cid_l] as Dictionary).get("client_id", -1)) == cid_num:
			_drop_lease(cid_l, reason)


func _drop_ws_clients(reason: String) -> void:
	for cid_k in _clients_by_id.keys():
		if not _clients_by_id.has(cid_k):
			continue
		var cd: Dictionary = _clients_by_id[cid_k]
		if not cd.has("ws_stream_id"):
			continue
		_close_client(cd, reason, false, true)


func stop_listening() -> void:
	var prev_port := active_port
	disconnect_ws_relay()
	for cid_k in _clients_by_id.keys():
		if not _clients_by_id.has(cid_k):
			continue
		_close_client(_clients_by_id[cid_k] as Dictionary, "gateway_stopped", false, true)
	_clients_by_id.clear()
	_ws_clients_by_sid.clear()
	if tcp_server != null and tcp_server.is_listening():
		tcp_server.stop()
	is_listening = false
	active_port = 0
	_clear_port_discovery(prev_port)


func reset_for_slot_change(new_slot: String = "") -> void:
	## Disconnect all active resident connections and wipe all runtime/cached state on world slot change.
	for cid_k in _clients_by_id.keys():
		if not _clients_by_id.has(cid_k):
			continue
		_close_client(_clients_by_id[cid_k] as Dictionary, "slot_changed", true, false)
	_clients_by_id.clear()
	_ws_clients_by_sid.clear()
	for known_cid in _cid_to_token_hash.keys():
		_delete_local_token_fallback(String(known_cid))
	for known_comp_cid in _cid_to_companion_token_hash.keys():
		_delete_local_companion_token_fallback(String(known_comp_cid))
	_token_hash_to_cid.clear()
	_cid_to_token_hash.clear()
	_credential_gen.clear()
	_companion_token_hash_to_cid.clear()
	_cid_to_companion_token_hash.clear()
	_companion_credential_gen.clear()
	_leases.clear()
	_companion_permissions.clear()
	_offline_state.clear()
	_resident_receipts.clear()
	_agent_queues.clear()
	_agent_queue_paused.clear()
	_player_priority_holds.clear()
	_handoff_control_gen.clear()
	_pending_offers.clear()
	_heard_speech.clear()
	_wake_push_counts.clear()
	_offline_wake_blocked_counts.clear()
	_wake_rate_timestamps.clear()
	_wake_rate_limited_counts.clear()
	_world_epoch = 1
	resident_events.reset()
	private_chat.set_slot(new_slot)
	private_chat.reset_cache()


func export_state() -> Dictionary:
	## Persists gateway hashes (NEVER plaintext tokens!), credential generations, per-resident receipts,
	## offline cursors, and resident event cursors across restarts (compatible with world_session.register_gameplay_module).
	return {
		"schema": "mai_valley_resident_gateway_v1",
		"world_epoch": get_world_epoch(),
		"credential_gen": _credential_gen.duplicate(true),
		"token_hashes": _cid_to_token_hash.duplicate(true),
		"companion_credential_gen": _companion_credential_gen.duplicate(true),
		"companion_token_hashes": _cid_to_companion_token_hash.duplicate(true),
		"companion_permissions": _companion_permissions.duplicate(true),
		"resident_receipts": _resident_receipts.duplicate(true),
		"offline_state": _offline_state.duplicate(true),
		"events": resident_events.export_state(),
	}


func import_state(data: Dictionary) -> void:
	if data.is_empty():
		return
	if data.has("world_epoch") and (data["world_epoch"] is int or data["world_epoch"] is float):
		_world_epoch = maxi(1, int(data["world_epoch"]))
	_credential_gen.clear()
	if data.get("credential_gen", null) is Dictionary:
		for ck in (data["credential_gen"] as Dictionary).keys():
			var cid_l := _norm_cid(String(ck))
			if not cid_l.is_empty():
				_credential_gen[cid_l] = maxi(0, int((data["credential_gen"] as Dictionary)[ck]))
	_cid_to_token_hash.clear()
	_token_hash_to_cid.clear()
	if data.get("token_hashes", null) is Dictionary:
		for ck2 in (data["token_hashes"] as Dictionary).keys():
			var cid_l2 := _norm_cid(String(ck2))
			var h_s := String((data["token_hashes"] as Dictionary)[ck2]).strip_edges()
			if not cid_l2.is_empty() and h_s.length() == 64 and not _token_hash_to_cid.has(h_s):
				_cid_to_token_hash[cid_l2] = h_s
				_token_hash_to_cid[h_s] = cid_l2
	_companion_credential_gen.clear()
	if data.get("companion_credential_gen", null) is Dictionary:
		for cck in (data["companion_credential_gen"] as Dictionary).keys():
			var ccid := _norm_cid(String(cck))
			if not ccid.is_empty():
				_companion_credential_gen[ccid] = maxi(0, int((data["companion_credential_gen"] as Dictionary)[cck]))
	_cid_to_companion_token_hash.clear()
	_companion_token_hash_to_cid.clear()
	if data.get("companion_token_hashes", null) is Dictionary:
		for cck2 in (data["companion_token_hashes"] as Dictionary).keys():
			var ccid2 := _norm_cid(String(cck2))
			var ch_s := String((data["companion_token_hashes"] as Dictionary)[cck2]).strip_edges()
			if not ccid2.is_empty() and ch_s.length() == 64 and not _token_hash_to_cid.has(ch_s) and not _companion_token_hash_to_cid.has(ch_s):
				_cid_to_companion_token_hash[ccid2] = ch_s
				_companion_token_hash_to_cid[ch_s] = ccid2
	_companion_permissions.clear()
	if data.get("companion_permissions", null) is Dictionary:
		for pk in (data["companion_permissions"] as Dictionary).keys():
			var pcid := _norm_cid(String(pk))
			var pv: Variant = (data["companion_permissions"] as Dictionary)[pk]
			if not pcid.is_empty() and pv is Dictionary:
				var pd := pv as Dictionary
				_companion_permissions[pcid] = {
					"allow_observe": bool(pd.get("allow_observe", true)),
					"allow_game_actions": bool(pd.get("allow_game_actions", false)),
					"proactive_enabled": bool(pd.get("proactive_enabled", true)),
				}
	_resident_receipts.clear()
	if data.get("resident_receipts", null) is Dictionary:
		for rk in (data["resident_receipts"] as Dictionary).keys():
			var r_cid := _norm_cid(String(rk))
			var bucket_v: Variant = (data["resident_receipts"] as Dictionary)[rk]
			if not r_cid.is_empty() and bucket_v is Dictionary:
				var bd: Dictionary = bucket_v
				var rmap: Dictionary = (bd.get("map", {}) as Dictionary).duplicate(true) if bd.get("map", null) is Dictionary else {}
				var rord: Array = (bd.get("order", []) as Array).duplicate(true) if bd.get("order", null) is Array else []
				while rord.size() > MAX_RECEIPTS_PER_RESIDENT:
					var old_k := String(rord.pop_front())
					rmap.erase(old_k)
				_resident_receipts[r_cid] = {"map": rmap, "order": rord}
	_offline_state.clear()
	if data.get("offline_state", null) is Dictionary:
		_offline_state = (data["offline_state"] as Dictionary).duplicate(true)
	if data.get("events", null) is Dictionary:
		resident_events.import_state(data["events"] as Dictionary)
	# Preserve live TCP leases whose credential and generation remain valid across in-process
	# transaction rollbacks; prune any lease/client whose resident credential was removed or rotated.
	var stale_leases: Array[Dictionary] = []
	for lk in _leases.keys():
		var lcid := _norm_cid(String(lk))
		var lease_d: Dictionary = _leases[lk] if _leases[lk] is Dictionary else {}
		var lease_gen := int(lease_d.get("credential_gen", -1))
		var l_scope := String(lease_d.get("credential_scope", "agent"))
		var valid_cred := false
		if l_scope == "companion":
			valid_cred = _cid_to_companion_token_hash.has(lcid) and int(_companion_credential_gen.get(lcid, -2)) == lease_gen
		else:
			valid_cred = _cid_to_token_hash.has(lcid) and int(_credential_gen.get(lcid, -2)) == lease_gen
		if not valid_cred:
			stale_leases.append({"cid": lcid, "scope": l_scope})
	for sl in stale_leases:
		var scid := String(sl["cid"])
		var sscope := String(sl["scope"])
		_leases.erase(scid)
		_disconnect_clients_for(scid, -1, "", sscope)
	for ck_live in _clients_by_id.keys():
		if not _clients_by_id.has(ck_live):
			continue
		var cd_live: Dictionary = _clients_by_id[ck_live]
		if not bool(cd_live.get("authenticated", false)):
			continue
		var c_cid := _norm_cid(String(cd_live.get("char_id", "")))
		var c_scope := String(cd_live.get("credential_scope", "agent"))
		var c_gen := int(cd_live.get("credential_gen", -1))
		var ok_live := false
		if c_scope == "companion":
			ok_live = _cid_to_companion_token_hash.has(c_cid) and int(_companion_credential_gen.get(c_cid, -2)) == c_gen
		else:
			ok_live = _cid_to_token_hash.has(c_cid) and int(_credential_gen.get(c_cid, -2)) == c_gen
		if not ok_live:
			_close_client(cd_live, "credential_revoked", true, false)
	# Re-apply restored companion permissions across any surviving live companion leases/sessions
	# (including residents absent from imported companion_permissions whose defaults keep actions OFF).
	var comp_cids: Dictionary = {}
	for lk_c in _leases.keys():
		if _leases[lk_c] is Dictionary and String((_leases[lk_c] as Dictionary).get("client_kind", "")) == "maibot_companion":
			var lcid_c := _norm_cid(String(lk_c))
			if not lcid_c.is_empty():
				comp_cids[lcid_c] = true
	for ck_c in _clients_by_id.keys():
		if not _clients_by_id.has(ck_c):
			continue
		var cd_c: Dictionary = _clients_by_id[ck_c]
		if bool(cd_c.get("authenticated", false)) and String(cd_c.get("client_kind", "")) == "maibot_companion":
			var cc_id := _norm_cid(String(cd_c.get("char_id", "")))
			if not cc_id.is_empty():
				comp_cids[cc_id] = true
	for cc_k in comp_cids.keys():
		var ccid_s := String(cc_k)
		if not is_companion_observe_allowed(ccid_s):
			_disconnect_clients_for(ccid_s, -1, "maibot_companion", "", false, "companion_observe_revoked")
			if _leases.has(ccid_s) and String((_leases[ccid_s] as Dictionary).get("client_kind", "")) == "maibot_companion":
				_drop_lease(ccid_s, "companion_observe_revoked")
		elif not is_companion_action_allowed(ccid_s):
			_disconnect_clients_for(ccid_s, -1, "maibot_companion", "", true, "companion_action_revoked")
			if _leases.has(ccid_s) and String((_leases[ccid_s] as Dictionary).get("client_kind", "")) == "maibot_companion":
				_drop_lease(ccid_s, "companion_action_revoked")


func _exit_tree() -> void:
	stop_listening()
	world_session = null
	main_ctrl = null
	scene_loader = null
	autonomy_director = null


func _process(_delta: float) -> void:
	poll_once()
	tick_leases()
	_tick_agent_queues()


static func _norm_cid(cid: String) -> String:
	return cid.strip_edges().to_lower()


func get_world_epoch() -> int:
	var ws = _get_ws()
	if ws != null:
		var ws_ep: Variant = ws.get("world_epoch")
		if ws_ep is int or ws_ep is float:
			return maxi(1, int(ws_ep))
	return _world_epoch


func set_world_epoch(epoch: int) -> void:
	var next_ep := maxi(1, epoch)
	_world_epoch = next_ep
	var ws = _get_ws()
	if ws != null and (ws.get("world_epoch") is int or ws.get("world_epoch") is float):
		ws.world_epoch = next_ep


func bump_world_epoch() -> int:
	var next_ep := get_world_epoch() + 1
	set_world_epoch(next_ep)
	return next_ep


# =============================================================================
# Credential Management (SHA-256 hash only; monotonic credential_gen; instant kick)
# =============================================================================
func get_credential_gen(char_id: String) -> int:
	return int(_credential_gen.get(_norm_cid(char_id), 0))


func has_credential(char_id: String) -> bool:
	return _cid_to_token_hash.has(_norm_cid(char_id))


func get_companion_credential_gen(char_id: String) -> int:
	return int(_companion_credential_gen.get(_norm_cid(char_id), 0))


func has_companion_credential(char_id: String) -> bool:
	return _cid_to_companion_token_hash.has(_norm_cid(char_id))


func set_companion_permissions(char_id: String, perms: Dictionary) -> void:
	var cid_l := _norm_cid(char_id)
	if cid_l.is_empty():
		return
	var prev := get_companion_permissions(cid_l)
	var next_p := {
		"allow_observe": bool(perms.get("allow_observe", prev["allow_observe"])),
		"allow_game_actions": bool(perms.get("allow_game_actions", prev["allow_game_actions"])),
		"proactive_enabled": bool(perms.get("proactive_enabled", prev["proactive_enabled"])),
	}
	_companion_permissions[cid_l] = next_p
	# Revoking observe immediately disconnects ALL active maibot_companion sockets & drops any companion lease!
	if not bool(next_p["allow_observe"]):
		_disconnect_clients_for(cid_l, -1, "maibot_companion", "", false, "companion_observe_revoked")
		if _leases.has(cid_l):
			var cur_l0: Dictionary = _leases[cid_l] as Dictionary
			if String(cur_l0.get("client_kind", "")) == "maibot_companion":
				_drop_lease(cid_l, "companion_observe_revoked")
	# Revoking companion actions immediately releases any active maibot_companion lease & disconnects leased companion sockets!
	elif not bool(next_p["allow_game_actions"]):
		_disconnect_clients_for(cid_l, -1, "maibot_companion", "", true, "companion_action_revoked")
		if _leases.has(cid_l):
			var cur_l: Dictionary = _leases[cid_l] as Dictionary
			if String(cur_l.get("client_kind", "")) == "maibot_companion":
				_drop_lease(cid_l, "companion_action_revoked")


func get_companion_permissions(char_id: String) -> Dictionary:
	var cid_l := _norm_cid(char_id)
	if _companion_permissions.has(cid_l) and _companion_permissions[cid_l] is Dictionary:
		return (_companion_permissions[cid_l] as Dictionary).duplicate(true)
	return {
		"allow_observe": true,
		"allow_game_actions": false,
		"proactive_enabled": true,
	}


func is_companion_observe_allowed(char_id: String) -> bool:
	return bool(get_companion_permissions(char_id).get("allow_observe", true))


func is_companion_action_allowed(char_id: String) -> bool:
	return bool(get_companion_permissions(char_id).get("allow_game_actions", false))


func save_local_token_fallback(char_id: String, token: String) -> bool:
	var cid_s := PrivateChatStore.sanitize_resident_key(_norm_cid(char_id))
	if cid_s.is_empty() or token.is_empty() or OS.has_feature("web"):
		return false
	var tf := FileAccess.open("user://issued_token_%s.txt" % cid_s, FileAccess.WRITE)
	if tf == null:
		return false
	tf.store_string(token + "\n")
	tf.close()
	return true


func _delete_local_token_fallback(char_id: String) -> void:
	if OS.has_feature("web"):
		return
	var cid_s := PrivateChatStore.sanitize_resident_key(_norm_cid(char_id))
	if cid_s.is_empty():
		return
	var path := "user://issued_token_%s.txt" % cid_s
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func save_local_companion_token_fallback(char_id: String, token: String) -> bool:
	var cid_s := PrivateChatStore.sanitize_resident_key(_norm_cid(char_id))
	if cid_s.is_empty() or token.is_empty() or OS.has_feature("web"):
		return false
	var tf := FileAccess.open("user://issued_companion_token_%s.txt" % cid_s, FileAccess.WRITE)
	if tf == null:
		return false
	tf.store_string(token + "\n")
	tf.close()
	return true


func _delete_local_companion_token_fallback(char_id: String) -> void:
	if OS.has_feature("web"):
		return
	var cid_s := PrivateChatStore.sanitize_resident_key(_norm_cid(char_id))
	if cid_s.is_empty():
		return
	var path := "user://issued_companion_token_%s.txt" % cid_s
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _clear_client_auth(cd: Dictionary) -> void:
	cd["authenticated"] = false
	cd["char_id"] = ""
	cd["lease_id"] = ""
	cd["credential_gen"] = -1
	cd["credential_scope"] = ""
	cd["client_kind"] = ""
	cd["read_only_session"] = false


func _disconnect_clients_for(
	cid_l: String,
	except_client_id: int = -1,
	filter_client_kind: String = "",
	filter_credential_scope: String = "",
	only_non_readonly: bool = false,
	close_reason: String = "credential_revoked"
) -> int:
	var kicked := 0
	for cid_k in _clients_by_id.keys():
		if not _clients_by_id.has(cid_k):
			continue
		var cd: Dictionary = _clients_by_id[cid_k]
		if int(cd.get("id", -1)) == except_client_id:
			continue
		if String(cd.get("char_id", "")) != cid_l:
			continue
		if not filter_client_kind.is_empty() and String(cd.get("client_kind", "agent")) != filter_client_kind:
			continue
		if not filter_credential_scope.is_empty() and String(cd.get("credential_scope", "agent")) != filter_credential_scope:
			continue
		if only_non_readonly and bool(cd.get("read_only_session", false)):
			continue
		_close_client(cd, close_reason, true, false)
		kicked += 1
	return kicked


func issue_credential(char_id: String, custom_token: String = "") -> Dictionary:
	var cid_l := _norm_cid(char_id)
	if cid_l.is_empty() or PrivateChatStore.sanitize_resident_key(cid_l).is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}

	var tok := custom_token.strip_edges()
	if not custom_token.is_empty():
		if tok.length() < MIN_TOKEN_LENGTH:
			return {"ok": false, "reason": "token_too_short", "min_length": MIN_TOKEN_LENGTH}
	else:
		var raw_bytes := _crypto.generate_random_bytes(24)
		tok = "mvr_%s" % raw_bytes.hex_encode()

	var h := tok.sha256_text()
	if _companion_token_hash_to_cid.has(h) or (_token_hash_to_cid.has(h) and String(_token_hash_to_cid[h]) != cid_l):
		return {"ok": false, "reason": "token_already_in_use"}

	# Cleanly rotate any prior agent hash & kick stale agent-scoped sessions for this resident (without clobbering mvc_ companion credentials!)
	if _cid_to_token_hash.has(cid_l):
		var prev_h := String(_cid_to_token_hash[cid_l])
		_token_hash_to_cid.erase(prev_h)
		_cid_to_token_hash.erase(cid_l)
		_delete_local_token_fallback(cid_l)
	var next_gen := int(_credential_gen.get(cid_l, 0)) + 1
	_credential_gen[cid_l] = next_gen
	if _leases.has(cid_l) and String((_leases[cid_l] as Dictionary).get("credential_scope", "agent")) != "companion":
		_drop_lease(cid_l, "credential_rotated")
	_disconnect_clients_for(cid_l, -1, "", "agent")

	_token_hash_to_cid[h] = cid_l
	_cid_to_token_hash[cid_l] = h
	return {
		"ok": true,
		"char_id": cid_l,
		"token": tok,
		"credential_gen": next_gen,
		"credential_scope": "agent",
	}


func issue_companion_credential(char_id: String, custom_token: String = "") -> Dictionary:
	var cid_l := _norm_cid(char_id)
	if cid_l.is_empty() or PrivateChatStore.sanitize_resident_key(cid_l).is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}

	var tok := custom_token.strip_edges()
	if not custom_token.is_empty():
		if tok.length() < MIN_TOKEN_LENGTH:
			return {"ok": false, "reason": "token_too_short", "min_length": MIN_TOKEN_LENGTH}
	else:
		var raw_bytes := _crypto.generate_random_bytes(24)
		tok = "mvc_%s" % raw_bytes.hex_encode()

	var h := tok.sha256_text()
	if _token_hash_to_cid.has(h) or (_companion_token_hash_to_cid.has(h) and String(_companion_token_hash_to_cid[h]) != cid_l):
		return {"ok": false, "reason": "token_already_in_use"}

	# Cleanly rotate prior companion hash & kick stale companion-scoped sessions WITHOUT touching standalone Agent mvr_ tokens or leases!
	if _cid_to_companion_token_hash.has(cid_l):
		var prev_h := String(_cid_to_companion_token_hash[cid_l])
		_companion_token_hash_to_cid.erase(prev_h)
		_cid_to_companion_token_hash.erase(cid_l)
		_delete_local_companion_token_fallback(cid_l)
	var next_gen := int(_companion_credential_gen.get(cid_l, 0)) + 1
	_companion_credential_gen[cid_l] = next_gen
	if _leases.has(cid_l) and String((_leases[cid_l] as Dictionary).get("credential_scope", "agent")) == "companion":
		_drop_lease(cid_l, "credential_rotated")
	_disconnect_clients_for(cid_l, -1, "", "companion")

	_companion_token_hash_to_cid[h] = cid_l
	_cid_to_companion_token_hash[cid_l] = h
	return {
		"ok": true,
		"char_id": cid_l,
		"token": tok,
		"credential_gen": next_gen,
		"credential_scope": "companion",
	}


func revoke_companion_credential(char_id: String, reason: String = "credential_revoked") -> Dictionary:
	var cid_l := _norm_cid(char_id)
	if cid_l.is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}
	if _cid_to_companion_token_hash.has(cid_l):
		var old_h := String(_cid_to_companion_token_hash[cid_l])
		_companion_token_hash_to_cid.erase(old_h)
		_cid_to_companion_token_hash.erase(cid_l)
	_delete_local_companion_token_fallback(cid_l)
	var next_gen := int(_companion_credential_gen.get(cid_l, 0)) + 1
	_companion_credential_gen[cid_l] = next_gen
	if _leases.has(cid_l) and String((_leases[cid_l] as Dictionary).get("credential_scope", "agent")) == "companion":
		_drop_lease(cid_l, reason)
	var kicked := _disconnect_clients_for(cid_l, -1, "", "companion", false, reason)
	return {
		"ok": true,
		"char_id": cid_l,
		"credential_gen": next_gen,
		"disconnected_clients": kicked,
	}


func revoke_resident(char_id: String, reason: String = "credential_revoked") -> Dictionary:
	var cid_l := _norm_cid(char_id)
	if cid_l.is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}
	if _cid_to_token_hash.has(cid_l):
		var old_h := String(_cid_to_token_hash[cid_l])
		_token_hash_to_cid.erase(old_h)
		_cid_to_token_hash.erase(cid_l)
	_delete_local_token_fallback(cid_l)
	var next_gen := int(_credential_gen.get(cid_l, 0)) + 1
	_credential_gen[cid_l] = next_gen
	if _leases.has(cid_l) and String((_leases[cid_l] as Dictionary).get("credential_scope", "agent")) != "companion":
		_drop_lease(cid_l, reason)
	var kicked := _disconnect_clients_for(cid_l, -1, "", "agent", false, reason)
	return {
		"ok": true,
		"char_id": cid_l,
		"credential_gen": next_gen,
		"disconnected_clients": kicked,
	}


func revoke_credential(char_id: String) -> void:
	revoke_resident(char_id, "credential_revoked")


func _resolve_token_entry(token: String) -> Dictionary:
	var tok := token.strip_edges()
	if tok.length() < MIN_TOKEN_LENGTH:
		return {}
	var h := tok.sha256_text()
	if _token_hash_to_cid.has(h):
		return {"char_id": String(_token_hash_to_cid[h]), "scope": "agent"}
	if _companion_token_hash_to_cid.has(h):
		return {"char_id": String(_companion_token_hash_to_cid[h]), "scope": "companion"}
	return {}


func _resolve_token_cid(token: String) -> String:
	return String(_resolve_token_entry(token).get("char_id", ""))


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


func get_wake_rate_limited_count(char_id: String) -> int:
	return int(_wake_rate_limited_counts.get(_norm_cid(char_id), 0))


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
	for cd_v in _clients_by_id.values():
		var cd: Dictionary = cd_v as Dictionary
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
	var cur_act := _snapshot_resident_activity(cid_l)
	return {
		"since_cursor": since_cursor,
		"since_unix": since_unix,
		"last_disconnect_reason": String(off.get("last_reason", "")),
		"missed_event_count": missed_events.size(),
		"missed_events": missed_events,
		"cursor_gap": bool(missed_ev_res.get("cursor_gap", false)),
		"earliest_available_seq": int(missed_ev_res.get("earliest_available_seq", 0)),
		"recent_journal_count": recent_journal.size(),
		"recent_journal": recent_journal,
		"unread_private_chat_count": private_chat.get_unread_count(cid_l, "resident"),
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


func _get_resident_control_gen(_cid_l: String) -> int:
	## Virtual: host scenes with an ownership table override this. -1 = no table (legacy behaviour).
	return -1


func _get_resident_handoff_gen(_cid_l: String) -> int:
	## Virtual: the control gen of the LAST player takeover / release handoff (0 = never).
	return int(_handoff_control_gen.get(_cid_l, 0))


func _get_resident_control_owner(cid_l: String) -> String:
	return "player" if _has_player_priority(cid_l) else ("agent" if is_agent_online(cid_l) else "autonomy")


func _mark_control_gen_observed(cd: Dictionary, cid_l: String, control_gen: int) -> void:
	## ONLY ever called from a REAL observe call. Auth / lease acquire must never mark a
	## connection as having observed the current generation (that would bypass require_observe).
	if cd.is_empty() or control_gen < 0:
		return
	var obs: Dictionary = cd.get("observed_control_gen", {}) as Dictionary
	obs[cid_l] = control_gen
	cd["observed_control_gen"] = obs


func _observed_control_gen_for(cd: Dictionary, cid_l: String) -> int:
	## -1 means "this connection has never observed". A missing entry is NEVER assumed current.
	var obs: Dictionary = cd.get("observed_control_gen", {}) as Dictionary
	if obs.has(cid_l):
		return int(obs[cid_l])
	return -1


func _validate_control_gen(cd: Dictionary, bound_cid: String, params: Dictionary) -> Dictionary:
	## Shared ownership-generation validation for action.submit / action.cancel / action.resume.
	## Callers MUST invoke it strictly AFTER the idempotent receipt replay check and BEFORE any
	## state mutation.
	var cur_cgen := _get_resident_control_gen(bound_cid)
	if params.has("control_gen") and params["control_gen"] != null:
		if not _is_int_like(params["control_gen"]) or int(params["control_gen"]) < 0:
			return _param_error("control_gen", "int")
		var sub_cgen := int(params["control_gen"])
		if sub_cgen != cur_cgen:
			return {
				"ok": false,
				"reason": "stale_control_gen",
				"char_id": bound_cid,
				"submitted_control_gen": sub_cgen,
				"current_control_gen": cur_cgen,
			}
		return {"ok": true, "current_control_gen": cur_cgen}
	## Legacy client (no generation): compatible while NO player handoff has ever happened.
	## After a handoff the connection must re-observe before it may mutate anything.
	var hgen := _get_resident_handoff_gen(bound_cid)
	if hgen > 0 and int(_observed_control_gen_for(cd, bound_cid)) < hgen:
		return {
			"ok": false,
			"reason": "stale_control_gen",
			"char_id": bound_cid,
			"require_observe": true,
			"current_control_gen": cur_cgen,
		}
	return {"ok": true, "current_control_gen": cur_cgen}


func on_resident_control_changed(cid: String, prev_owner: String, new_owner: String, new_gen: int) -> void:
	## Ownership handoff purge: every queued step captured BEFORE the handoff is stale.
	var cid_l := _norm_cid(cid)
	if cid_l.is_empty():
		return
	if prev_owner != "player" and new_owner != "player":
		return
	_handoff_control_gen[cid_l] = new_gen
	var q_arr: Array = _agent_queues.get(cid_l, [])
	if not q_arr.is_empty():
		var kept: Array = []
		var dropped := 0
		for st_v in q_arr:
			if not (st_v is Dictionary):
				continue
			if int((st_v as Dictionary).get("control_gen", -1)) == new_gen:
				kept.append(st_v)
			else:
				dropped += 1
		_agent_queues[cid_l] = kept
		if dropped > 0:
			notify_resident_event(cid_l, "control_handoff", {
				"prev_owner": prev_owner,
				"owner": new_owner,
				"control_gen": new_gen,
				"dropped_queued_steps": dropped,
			}, "high")
			return
	notify_resident_event(cid_l, "control_handoff", {
		"prev_owner": prev_owner,
		"owner": new_owner,
		"control_gen": new_gen,
	}, "passive")


func _consume_wake_quota(cid_l: String, now_ms: int) -> bool:
	var arr: Array = _wake_rate_timestamps.get(cid_l, [])
	var cutoff := now_ms - WAKE_WINDOW_MS
	var kept: Array = []
	for tv in arr:
		if int(tv) >= cutoff:
			kept.append(int(tv))
	if kept.size() >= MAX_WAKES_PER_WINDOW:
		_wake_rate_timestamps[cid_l] = kept
		_wake_rate_limited_counts[cid_l] = int(_wake_rate_limited_counts.get(cid_l, 0)) + 1
		return false
	kept.append(now_ms)
	_wake_rate_timestamps[cid_l] = kept
	return true


func notify_resident_event(
	char_id: String,
	kind: String,
	payload: Dictionary = {},
	priority: String = "",
	now_ms: int = -1
) -> Dictionary:
	var cid_l := _norm_cid(char_id)
	var t_ms := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var pushed: Dictionary = resident_events.push_event(cid_l, kind, payload, priority, t_ms)
	if not bool(pushed.get("ok", false)):
		return pushed
	var is_high := String(pushed.get("priority", "passive")) == "high"
	var online := is_agent_online(cid_l, t_ms)
	pushed["agent_online"] = online
	pushed["woke_agent"] = false
	pushed["wake_rate_limited"] = false
	if is_high:
		if online:
			_agent_queue_paused[cid_l] = true
			if _consume_wake_quota(cid_l, t_ms):
				_push_wake_to_online_client(cid_l, pushed["event"] as Dictionary)
				pushed["woke_agent"] = true
			else:
				pushed["wake_rate_limited"] = true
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
	if _clients_by_id.has(target_client_id):
		var cd: Dictionary = _clients_by_id[target_client_id]
		if String(cd.get("char_id", "")) == cid_l:
			_send_json_to_client(cd, notif)


func push_player_private_chat(char_id: String, text: String, meta: Dictionary = {}, now_ms: int = -1) -> Dictionary:
	_sync_private_chat_slot()
	var cid_l := _norm_cid(char_id)
	var appended: Dictionary = private_chat.append_message(cid_l, "player", text, meta)
	if not bool(appended.get("ok", false)):
		return appended
	var msg: Dictionary = appended["message"]
	private_chat_updated.emit(cid_l, msg.duplicate(true), int(appended.get("unread_for_player", 0)))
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
	if from_l.is_empty() or to_l.is_empty() or not (mode_l in ["give", "borrow", "show", "permission"]):
		return {"ok": false, "reason": "invalid_offer"}
	if mode_l == "permission" and not is_agent_online(to_l, now_ms):
		return {"ok": false, "reason": "owner_offline"}

	var clean_iid := item_id.strip_edges()
	_offer_seq += 1
	var oid := "offer_%d_%d" % [int(Time.get_unix_time_from_system()), _offer_seq]
	var offer := {
		"offer_id": oid,
		"from_id": from_l,
		"to_id": to_l,
		"mode": mode_l,
		"item_id": clean_iid,
		"note": note.strip_edges(),
		"status": "pending",
		"has_policy_offer": false,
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
	max_hear_dist: float = MAX_HEAR_RADIUS_M,
	directed_to: String = ""
) -> Array[String]:
	var listeners: Array[String] = []
	var spk_l := _norm_cid(speaker_id)
	var clean_txt := text.strip_edges()
	if spk_l.is_empty() or clean_txt.is_empty() or scene_loader == null:
		return listeners
	var effective_dist := clampf(max_hear_dist, 0.1, MAX_HEAR_RADIUS_M)
	var ts := int(Time.get_unix_time_from_system())
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var lid := _norm_cid(act.char_id)
		if lid == spk_l:
			continue
		var dist: float = (act.current_anchor_pos as Vector3).distance_to(speaker_pos)
		if dist > effective_dist:
			continue
		if scene_loader.get_world_3d() != null and dist > 0.65:
			var eye_from := speaker_pos + Vector3(0.0, 1.05, 0.0)
			var eye_to: Vector3 = (act.current_anchor_pos as Vector3) + Vector3(0.0, 1.05, 0.0)
			var los := ValleyPhysicsContract.raycast_los(scene_loader.get_world_3d(), eye_from, eye_to, true)
			if not bool(los.get("clear", true)):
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
		var dir_l := _norm_cid(directed_to)
		var is_directed := (dir_l == lid)
		notify_resident_event(
			lid,
			"direct_speech" if is_directed else "witnessed_speech",
			{
				"speaker_id": spk_l,
				"text": clean_txt,
				"directed_to": dir_l,
				"distance_m": snappedf(dist, 0.1),
			},
			"high" if is_directed else "passive"
		)
	return listeners


# =============================================================================
# TCP NDJSON + Cross-Platform WebSocket Relay Transport Loop
# =============================================================================
func _ensure_ws_client(stream_id: String) -> Dictionary:
	if _ws_clients_by_sid.has(stream_id):
		var existing_id := int(_ws_clients_by_sid[stream_id])
		if _clients_by_id.has(existing_id):
			return _clients_by_id[existing_id] as Dictionary
		_ws_clients_by_sid.erase(stream_id)
	var ws_cnt := _ws_clients_by_sid.size()
	if ws_cnt >= MAX_WS_CLIENTS:
		var oldest_unauth_id := -1
		var oldest_unauth_ms := 1 << 62
		for ws_id_v in _ws_clients_by_sid.values():
			var wid := int(ws_id_v)
			if not _clients_by_id.has(wid):
				continue
			var wc: Dictionary = _clients_by_id[wid]
			if not bool(wc.get("authenticated", false)):
				var cms := int(wc.get("connected_ms", 0))
				if cms < oldest_unauth_ms:
					oldest_unauth_ms = cms
					oldest_unauth_id = wid
		if oldest_unauth_id >= 0:
			_close_client(_clients_by_id[oldest_unauth_id] as Dictionary, "ws_limit_evicted", true, true)
		else:
			if stream_id != "__direct__":
				_queue_ws_text(JSON.stringify({"_ws_mux": "close", "stream_id": stream_id}))
			return {}
	var cid_num: int = _next_client_id
	_next_client_id += 1
	var ws_cd := {
		"id": cid_num,
		"peer": null,
		"ws_stream_id": stream_id,
		"buf": PackedByteArray(),
		"out_buf": PackedByteArray(),
		"authenticated": false,
		"char_id": "",
		"lease_id": "",
		"credential_gen": -1,
		"connected_ms": Time.get_ticks_msec(),
	}
	_clients_by_id[cid_num] = ws_cd
	_ws_clients_by_sid[stream_id] = cid_num
	return ws_cd


func _poll_ws_relay(deadline_usec: int, line_limit: int) -> int:
	if ws_relay_url.is_empty():
		return 0
	var pkt_processed := 0
	var now_ms := Time.get_ticks_msec()
	if ws_peer == null:
		if now_ms >= _ws_reconnect_after_ms:
			connect_ws_relay(ws_relay_url)
		return 0
	ws_peer.poll()
	var state := ws_peer.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		ws_connected = true
		_flush_ws_out_queue(deadline_usec)
		while pkt_processed < line_limit and Time.get_ticks_usec() < deadline_usec and ws_peer.get_available_packet_count() > 0:
			pkt_processed += 1
			var pkt := ws_peer.get_packet()
			if pkt.size() > MAX_RPC_BUFFER_BYTES:
				_queue_ws_text(JSON.stringify({
					"jsonrpc": "2.0",
					"id": null,
					"error": {
						"code": -32600,
						"message": "Resident WS packet exceeded 1MB limit",
						"data": {"reason": "rpc_buffer_overflow"},
					},
				}))
				continue
			if pkt.find(0) >= 0:
				_queue_ws_text(JSON.stringify({
					"jsonrpc": "2.0",
					"id": null,
					"error": {"code": -32700, "message": "Parse error: NUL byte in frame", "data": {"reason": "invalid_params"}},
				}))
				continue
			var txt := pkt.get_string_from_utf8().strip_edges()
			if txt.is_empty():
				continue
			var parsed: Variant = _parse_json_quiet(txt)
			if parsed is Dictionary and (parsed as Dictionary).has("_ws_mux"):
				var mux := parsed as Dictionary
				var raw_op: Variant = mux.get("_ws_mux", null)
				var raw_sid: Variant = mux.get("stream_id", null)
				if typeof(raw_op) != TYPE_STRING or typeof(raw_sid) != TYPE_STRING:
					continue
				var op := String(raw_op)
				var sid := String(raw_sid).strip_edges()
				if sid.is_empty() or sid.length() > 128:
					continue
				if op == "open":
					_ensure_ws_client(sid)
				elif op == "close":
					if _ws_clients_by_sid.has(sid):
						var dead_id := int(_ws_clients_by_sid[sid])
						if _clients_by_id.has(dead_id):
							_close_client(_clients_by_id[dead_id] as Dictionary, "peer_disconnected", false, true)
						else:
							_ws_clients_by_sid.erase(sid)
				elif op == "rpc":
					var ws_cd := _ensure_ws_client(sid)
					if ws_cd.is_empty():
						continue
					var inner: Variant = mux.get("payload", null)
					if inner is Dictionary:
						var resp := _dispatch_single_rpc(ws_cd, inner as Dictionary)
						if not resp.is_empty():
							_send_json_to_client(ws_cd, resp)
					elif inner is String:
						_handle_client_json_line(ws_cd, String(inner))
					else:
						_send_json_to_client(ws_cd, {
							"jsonrpc": "2.0",
							"id": null,
							"error": {"code": -32600, "message": "Invalid WS mux payload", "data": {"reason": "invalid_params"}},
						})
			else:
				var direct_cd := _ensure_ws_client("__direct__")
				if not direct_cd.is_empty():
					_handle_client_json_line(direct_cd, txt)
		_flush_ws_out_queue(deadline_usec)
	elif state == WebSocketPeer.STATE_CLOSED:
		ws_connected = false
		_ws_out_queue.clear()
		_ws_out_queue_bytes = 0
		_drop_ws_clients("peer_disconnected")
		ws_peer = null
		_ws_reconnect_after_ms = now_ms + WS_RECONNECT_BACKOFF_MS
	return pkt_processed


func _flush_client_out_buf(cd: Dictionary) -> bool:
	var peer: StreamPeerTCP = cd.get("peer", null)
	if peer == null:
		return true
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	var out_buf: PackedByteArray = cd.get("out_buf", PackedByteArray())
	if out_buf.is_empty():
		return true
	if out_buf.size() > MAX_OUTBOUND_BUFFER_BYTES:
		out_buf.clear()
		cd["out_buf"] = out_buf
		peer.disconnect_from_host()
		return false
	var res: Array = peer.put_partial_data(out_buf)
	var err := int(res[0])
	var sent := int(res[1]) if res.size() > 1 else 0
	if sent > 0:
		out_buf = out_buf.slice(sent) if sent < out_buf.size() else PackedByteArray()
		cd["out_buf"] = out_buf
	if err != OK and err != ERR_BUSY:
		return false
	return true


func poll_once() -> void:
	last_poll_lines = 0
	last_poll_usec = 0
	var has_tcp := is_listening and tcp_server != null
	if not has_tcp and ws_relay_url.is_empty() and _ws_clients_by_sid.is_empty():
		return
	var started_usec := Time.get_ticks_usec()
	var deadline_usec := started_usec + POLL_BUDGET_USEC
	var now_poll_ms := Time.get_ticks_msec()

	# Evict idle unauthenticated WS clients even when TCP listening is disabled.
	for ws_sid_k in _ws_clients_by_sid.keys():
		if not _ws_clients_by_sid.has(ws_sid_k):
			continue
		var ws_cid_num := int(_ws_clients_by_sid[ws_sid_k])
		if not _clients_by_id.has(ws_cid_num):
			_ws_clients_by_sid.erase(ws_sid_k)
			continue
		var ws_cd: Dictionary = _clients_by_id[ws_cid_num]
		if not bool(ws_cd.get("authenticated", false)):
			var wc_ms := int(ws_cd.get("connected_ms", now_poll_ms))
			if now_poll_ms - wc_ms > UNAUTH_IDLE_TIMEOUT_MS:
				_close_client(ws_cd, "unauth_timeout", true, true)

	# One ordered WebSocket and the TCP peers share the same frame budget.
	# Resume at the next peer when a single expensive RPC exhausts the deadline.
	var turns: Array[int] = []
	if not ws_relay_url.is_empty():
		turns.append(0)
	if has_tcp:
		_accept_tcp_clients(now_poll_ms, started_usec + ACCEPT_BUDGET_USEC)
		for cid_k in _clients_by_id:
			if not (_clients_by_id[cid_k] as Dictionary).has("ws_stream_id"):
				turns.append(int(cid_k))
	if not turns.is_empty():
		var per_turn := maxi(MIN_LINES_PER_TURN, ceili(float(MAX_LINES_PER_TICK) / turns.size()))
		for i in turns.size():
			if last_poll_lines >= MAX_LINES_PER_TICK or Time.get_ticks_usec() >= deadline_usec:
				break
			var cid_num := turns[_next_poll_index % turns.size()]
			_next_poll_index = (_next_poll_index + 1) % turns.size()
			var limit := mini(per_turn, MAX_LINES_PER_TICK - last_poll_lines)
			if cid_num == 0:
				last_poll_lines += _poll_ws_relay(deadline_usec, limit)
			elif _clients_by_id.has(cid_num):
				last_poll_lines += _poll_tcp_client(_clients_by_id[cid_num], now_poll_ms, deadline_usec, limit)
	last_poll_usec = Time.get_ticks_usec() - started_usec


func _accept_tcp_clients(now_poll_ms: int, deadline_usec: int) -> void:
	for i in MAX_ACCEPTS_PER_TICK:
		if Time.get_ticks_usec() >= deadline_usec or not tcp_server.is_connection_available():
			break
		var peer: StreamPeerTCP = tcp_server.take_connection()
		if peer != null:
			var tcp_cnt := 0
			var oldest_unauth_id := -1
			var oldest_unauth_ms := 1 << 62
			for cid_k in _clients_by_id.keys():
				var c_existing: Dictionary = _clients_by_id[cid_k]
				if c_existing.has("ws_stream_id"):
					continue
				tcp_cnt += 1
				if not bool(c_existing.get("authenticated", false)):
					var ems := int(c_existing.get("connected_ms", 0))
					if ems < oldest_unauth_ms:
						oldest_unauth_ms = ems
						oldest_unauth_id = int(cid_k)
			if tcp_cnt >= MAX_TCP_CLIENTS:
				if oldest_unauth_id >= 0:
					_close_client(_clients_by_id[oldest_unauth_id] as Dictionary, "tcp_limit_evicted", false, true)
				else:
					peer.disconnect_from_host()
					continue
			peer.set_no_delay(true)
			var cid_num: int = _next_client_id
			_next_client_id += 1
			_clients_by_id[cid_num] = {
				"id": cid_num,
				"peer": peer,
				"buf": PackedByteArray(),
				"out_buf": PackedByteArray(),
				"authenticated": false,
				"char_id": "",
				"lease_id": "",
				"credential_gen": -1,
				"connected_ms": now_poll_ms,
			}


func _poll_tcp_client(cd: Dictionary, now_ms: int, deadline_usec: int, line_limit: int) -> int:
	var peer: StreamPeerTCP = cd.get("peer", null)
	if peer == null:
		_close_client(cd, "peer_disconnected", false, true)
		return 0
	peer.poll()
	var st := peer.get_status()
	if st == StreamPeerTCP.STATUS_NONE or st == StreamPeerTCP.STATUS_ERROR:
		_close_client(cd, "peer_disconnected", false, true)
		return 0
	if st != StreamPeerTCP.STATUS_CONNECTED:
		return 0
	if not _flush_client_out_buf(cd):
		_close_client(cd, "peer_disconnected", false, true)
		return 0

	var buf: PackedByteArray = cd["buf"]
	var scan_from := int(cd.get("scan_from", 0))
	var offset := 0
	var lines := 0
	var did_read := false
	while lines < line_limit and Time.get_ticks_usec() < deadline_usec:
		var nl := buf.find(10, scan_from)
		if nl >= 0:
			var line_bytes := buf.slice(offset, nl)
			offset = nl + 1
			scan_from = offset
			lines += 1
			if line_bytes.find(0) >= 0:
				_send_json_to_client(cd, {
					"jsonrpc": "2.0",
					"id": null,
					"error": {"code": -32700, "message": "Parse error: NUL byte in frame", "data": {"reason": "invalid_params"}},
				})
				if not _clients_by_id.has(cd["id"]):
					return lines
				continue
			var line := line_bytes.get_string_from_utf8().strip_edges()
			if not line.is_empty():
				_handle_client_json_line(cd, line)
				if not _clients_by_id.has(cd["id"]):
					return lines
			continue

		scan_from = buf.size()
		if scan_from - offset > MAX_RPC_BUFFER_BYTES:
			_send_json_to_client(cd, {
				"jsonrpc": "2.0",
				"id": null,
				"error": {
					"code": -32600,
					"message": "Resident RPC stream buffer exceeded 1MB limit",
					"data": {"reason": "rpc_buffer_overflow"},
				},
			})
			_close_client(cd, "rpc_buffer_overflow", false, true)
			return lines
		# Read only after draining complete lines. Reserve one byte for a
		# terminator so a line exactly at the limit still fits.
		var space := MAX_RPC_BUFFER_BYTES + 1 - buf.size()
		if did_read or space <= 0 or Time.get_ticks_usec() >= deadline_usec:
			break
		var avail := peer.get_available_bytes()
		if avail <= 0:
			if scan_from == offset and not bool(cd.get("authenticated", false)) and now_ms - int(cd["connected_ms"]) > UNAUTH_IDLE_TIMEOUT_MS:
				_close_client(cd, "unauth_timeout", false, true)
				return lines
			break
		var chunk := peer.get_partial_data(mini(avail, mini(space, MAX_TCP_READ_BYTES)))
		if int(chunk[0]) != OK:
			if int(chunk[0]) != ERR_BUSY:
				push_warning("Resident TCP read failed client=%d error=%d" % [cd["id"], chunk[0]])
				_close_client(cd, "read_failed", false, true)
				return lines
			break
		buf.append_array(chunk[1])
		did_read = true
		peak_tcp_buffer_bytes = maxi(peak_tcp_buffer_bytes, buf.size())

	cd["buf"] = buf.slice(offset) if offset > 0 else buf
	cd["scan_from"] = scan_from - offset
	return lines


func _send_json_to_client(cd: Dictionary, payload: Variant) -> void:
	if cd.has("ws_stream_id"):
		var sid := String(cd.get("ws_stream_id", ""))
		if sid == "__direct__":
			_queue_ws_text(JSON.stringify(payload))
		else:
			_queue_ws_text(JSON.stringify({"_ws_mux": "rpc", "stream_id": sid, "payload": payload}))
		return
	if not cd.has("peer") or cd["peer"] == null:
		return
	var peer: StreamPeerTCP = cd["peer"]
	if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		var raw: PackedByteArray = (JSON.stringify(payload) + "\n").to_utf8_buffer()
		var out_buf: PackedByteArray = cd.get("out_buf", PackedByteArray())
		out_buf.append_array(raw)
		cd["out_buf"] = out_buf
		if not _flush_client_out_buf(cd):
			_close_client(cd, "peer_disconnected", false, true)


func _handle_client_json_line(cd: Dictionary, line_str: String) -> void:
	var parsed: Variant = _parse_json_quiet(line_str)
	if parsed is Dictionary:
		var resp := _dispatch_single_rpc(cd, parsed as Dictionary)
		if not resp.is_empty():
			_send_json_to_client(cd, resp)
	else:
		_send_json_to_client(cd, {
			"jsonrpc": "2.0",
			"id": null,
			"error": {"code": -32700, "message": "Parse error: invalid JSON", "data": {"reason": "invalid_params"}},
		})


func dispatch_in_process(session_ctx: Dictionary, method: String, params: Dictionary = {}, now_ms: int = -1) -> Dictionary:
	if not session_ctx.has("id"):
		session_ctx["id"] = 0
	if not session_ctx.has("authenticated"):
		session_ctx["authenticated"] = false
	if not session_ctx.has("char_id"):
		session_ctx["char_id"] = ""
	if not session_ctx.has("lease_id"):
		session_ctx["lease_id"] = ""
	if not session_ctx.has("credential_gen"):
		session_ctx["credential_gen"] = -1
	return _execute_method(session_ctx, method, params, now_ms)


func _dispatch_single_rpc(cd: Dictionary, req: Dictionary) -> Dictionary:
	var has_id: bool = req.has("id")
	var req_id: Variant = req.get("id", null)
	if not req.has("method") or typeof(req["method"]) != TYPE_STRING or String(req["method"]).strip_edges().is_empty():
		return {
			"jsonrpc": "2.0",
			"id": req_id if has_id else null,
			"error": {"code": -32602, "message": "Invalid params: method must be non-empty string", "data": {"reason": "invalid_params"}},
		}
	var method: String = String(req["method"]).strip_edges()
	var params: Dictionary = {}
	if req.has("params") and req["params"] != null:
		if not (req["params"] is Dictionary):
			return {
				"jsonrpc": "2.0",
				"id": req_id if has_id else null,
				"error": {"code": -32602, "message": "Invalid params: params must be an object", "data": {"reason": "invalid_params"}},
			}
		params = req["params"] as Dictionary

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


static func _param_error(field: String, expected: String) -> Dictionary:
	return {"ok": false, "reason": "invalid_params", "field": field, "expected": expected}


static func _is_int_like(v: Variant) -> bool:
	if v is bool:
		return false
	if v is int:
		return true
	if v is float:
		var fv := float(v)
		return is_finite(fv) and floorf(fv) == fv
	return false


static func _parse_json_quiet(raw: String) -> Variant:
	## Parses untrusted JSON without spamming engine stderr errors on malformed or NUL-laden frames.
	if raw.is_empty():
		return null
	if raw.to_utf8_buffer().find(0) >= 0 or raw.findn("\\u0000") >= 0:
		return null
	var j := JSON.new()
	if j.parse(raw) != OK:
		return null
	return j.data


static func _has_nonfinite_number(v: Variant, depth: int = 0) -> bool:
	if depth > 16:
		return true
	if v is float:
		return not is_finite(float(v))
	if v is Vector2:
		return not (v as Vector2).is_finite()
	if v is Vector3:
		return not (v as Vector3).is_finite()
	if v is Array:
		for item in (v as Array):
			if _has_nonfinite_number(item, depth + 1):
				return true
	elif v is Dictionary:
		for k in (v as Dictionary).keys():
			if _has_nonfinite_number((v as Dictionary)[k], depth + 1):
				return true
	return false


static func _opt_bool(d: Dictionary, key: String, default_val: bool) -> bool:
	if not d.has(key) or d[key] == null:
		return default_val
	var v: Variant = d[key]
	if v is bool:
		return bool(v)
	return default_val


static func _opt_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key) or d[key] == null:
		return default_val
	var v: Variant = d[key]
	if v is bool:
		return default_val
	if v is int:
		return int(v)
	if v is float and is_finite(float(v)):
		return int(v)
	return default_val


static func _opt_float(d: Dictionary, key: String, default_val: float) -> float:
	if not d.has(key) or d[key] == null:
		return default_val
	var v: Variant = d[key]
	if v is bool:
		return default_val
	if v is int or v is float:
		var fv := float(v)
		if is_finite(fv):
			return fv
	return default_val


static func _opt_str(d: Dictionary, key: String, default_val: String) -> String:
	if not d.has(key) or d[key] == null:
		return default_val
	var v: Variant = d[key]
	if typeof(v) == TYPE_STRING:
		return String(v)
	return default_val


func _check_cross_resident_param(bound_cid: String, params: Dictionary) -> Dictionary:
	for k in ["char_id", "target_char_id", "resident_id"]:
		if params.has(k) and params[k] != null:
			if typeof(params[k]) != TYPE_STRING:
				return _param_error(k, "string")
			var req_c := _norm_cid(String(params[k]))
			if not req_c.is_empty() and req_c != bound_cid:
				return {"ok": false, "reason": "forbidden_cross_resident_access", "char_id": bound_cid}
	return {"ok": true}


func _validate_active_lease(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int, require_param_lease_id: bool = false) -> Dictionary:
	if params.has("lease_id") and params["lease_id"] != null and typeof(params["lease_id"]) != TYPE_STRING:
		return _param_error("lease_id", "string")
	var req_lease := ""
	if require_param_lease_id:
		req_lease = String(params.get("lease_id", "")).strip_edges()
		if req_lease.is_empty():
			return {"ok": false, "reason": "invalid_lease"}
	else:
		req_lease = String(params.get("lease_id", cd.get("lease_id", ""))).strip_edges()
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


# =============================================================================
# Per-Resident Isolated Idempotency Receipts (Cap 256 per resident)
# =============================================================================
func _ensure_receipt_bucket(cid_l: String) -> Dictionary:
	if not _resident_receipts.has(cid_l):
		_resident_receipts[cid_l] = {"map": {}, "order": []}
	return _resident_receipts[cid_l]


func _check_receipt(cid_l: String, req_epoch: int, req_id: String, fingerprint: String) -> Dictionary:
	var bucket := _ensure_receipt_bucket(cid_l)
	var rmap: Dictionary = bucket["map"]
	var rkey := "%d::%s" % [req_epoch, req_id]
	if not rmap.has(rkey):
		return {"hit": false}
	var prev: Dictionary = rmap[rkey]
	if String(prev.get("fingerprint", "")) != fingerprint:
		return {
			"hit": true,
			"conflict": true,
			"response": {
				"ok": false,
				"reason": "request_id_conflict",
				"request_id": req_id,
				"epoch": req_epoch,
			},
		}
	var replay: Dictionary = (prev["result"] as Dictionary).duplicate(true)
	replay["replayed"] = true
	return {"hit": true, "conflict": false, "response": replay}


func _record_receipt(cid_l: String, req_epoch: int, req_id: String, method: String, fingerprint: String, result: Dictionary) -> void:
	var bucket := _ensure_receipt_bucket(cid_l)
	var rmap: Dictionary = bucket["map"]
	var rord: Array = bucket["order"]
	var rkey := "%d::%s" % [req_epoch, req_id]
	if not rmap.has(rkey):
		rord.append(rkey)
	rmap[rkey] = {
		"fingerprint": fingerprint,
		"result": result.duplicate(true),
		"epoch": req_epoch,
		"method": method,
	}
	while rord.size() > MAX_RECEIPTS_PER_RESIDENT:
		var oldest := String(rord.pop_front())
		rmap.erase(oldest)
	bucket["map"] = rmap
	bucket["order"] = rord


func _check_optional_request_id(cid_l: String, method: String, params: Dictionary, payload_for_fp: Array) -> Dictionary:
	if not params.has("request_id") or params["request_id"] == null:
		return {"has_id": false, "ok": true}
	if typeof(params["request_id"]) != TYPE_STRING:
		return {"has_id": true, "ok": false, "response": _param_error("request_id", "string")}
	var req_id := String(params["request_id"]).strip_edges()
	if req_id.is_empty() or req_id.length() > 128:
		return {"has_id": true, "ok": false, "response": {"ok": false, "reason": "invalid_request_id"}}
	var cur_epoch := get_world_epoch()
	var req_epoch := cur_epoch
	if params.has("epoch") and params["epoch"] != null:
		if not _is_int_like(params["epoch"]):
			return {"has_id": true, "ok": false, "response": _param_error("epoch", "int")}
		req_epoch = int(params["epoch"])
		if req_epoch != cur_epoch:
			return {
				"has_id": true,
				"ok": false,
				"response": {
					"ok": false,
					"reason": "stale_epoch",
					"submitted_epoch": req_epoch,
					"current_epoch": cur_epoch,
				},
			}
	var fp := JSON.stringify([method, payload_for_fp], "", true, true).sha256_text()
	var chk := _check_receipt(cid_l, req_epoch, req_id, fp)
	if bool(chk.get("hit", false)):
		return {"has_id": true, "ok": false, "response": chk["response"]}
	return {"has_id": true, "ok": true, "req_id": req_id, "epoch": req_epoch, "fingerprint": fp}


func _resident_event_page(cid: String, cursor: int, limit: int) -> Dictionary:
	var page: Dictionary = resident_events.read_since(cid, cursor, limit)
	var ws = _get_ws()
	if ws != null and ws.get("world_id") is String:
		page["stream_id"] = (String(ws.world_id) + "|" + String(page.get("stream_id", ""))).sha256_text()
	return page


func _execute_method(cd: Dictionary, method: String, params: Dictionary, now_ms: int = -1) -> Dictionary:
	var t_ms := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	tick_leases(t_ms)
	_sync_private_chat_slot()

	if method == "session.authenticate" or method == "session.acquire":
		return _handle_authenticate(cd, params, t_ms)

	if not bool(cd.get("authenticated", false)):
		return {"_rpc_error": {"code": -32001, "message": "Authentication required", "data": {"reason": "unauthenticated"}}}

	var bound_cid := _norm_cid(String(cd.get("char_id", "")))
	if bound_cid.is_empty():
		return {"_rpc_error": {"code": -32001, "message": "Invalid authenticated identity", "data": {"reason": "unauthenticated"}}}

	# G6-2: Verify monotonic credential_gen & active hash on EVERY RPC (including read-only methods!)
	var cred_scope := String(cd.get("credential_scope", "agent"))
	var cur_gen := int(_companion_credential_gen.get(bound_cid, -2)) if cred_scope == "companion" else int(_credential_gen.get(bound_cid, -2))
	var has_hash := _cid_to_companion_token_hash.has(bound_cid) if cred_scope == "companion" else _cid_to_token_hash.has(bound_cid)
	var conn_gen := int(cd.get("credential_gen", -1))
	if not has_hash or conn_gen != cur_gen:
		_close_client(cd, "credential_revoked", true, true)
		return {"_rpc_error": {"code": -32001, "message": "Credentials revoked or superseded", "data": {"reason": "credential_revoked"}}}

	var cross_chk := _check_cross_resident_param(bound_cid, params)
	if not bool(cross_chk.get("ok", false)):
		return cross_chk

	var observation := method in ["self.observe", "perceive", "observe", "world.observe", "state.observe", "self.activity", "events.read", "events.poll", "chat.history", "chat.list", "journal.personal", "journal.list"]
	var companion := String(cd.get("client_kind", "")) == "maibot_companion" or cred_scope == "companion"
	if companion and (observation or method == "self.look") and not is_companion_observe_allowed(bound_cid):
		return {"ok": false, "reason": "companion_observe_not_authorized"}
	if bool(cd.get("read_only_session", false)):
		if not observation or (method in ["chat.history", "chat.list"] and _opt_bool(params, "mark_read", false)):
			return {"ok": false, "reason": "read_only_session"}
	var companion_mutating := method in ["action.submit", "action.cancel", "action.resume", "chat.send", "offer.respond", "events.ack", "self.look", "session.heartbeat"] or (method in ["chat.history", "chat.list"] and _opt_bool(params, "mark_read", false))
	if companion and companion_mutating and not is_companion_action_allowed(bound_cid):
		return {"ok": false, "reason": "companion_action_not_authorized"}

	match method:
		"session.heartbeat":
			return _handle_heartbeat(cd, bound_cid, params, t_ms)
		"session.release":
			return _handle_release(cd, bound_cid, params, t_ms)
		"self.observe", "perceive", "observe", "world.observe", "state.observe":
			var obs_res := _handle_observe(bound_cid)
			if bool(obs_res.get("ok", false)):
				_mark_control_gen_observed(cd, bound_cid, int(obs_res.get("control_gen", -1)))
				if params.get("context_only") == true and obs_res.has("resident_context"):
					# Keep identity, epoch and ownership checks identical to a full observation.
					return {
						"ok": true, "char_id": bound_cid, "world_epoch": obs_res.world_epoch,
						"control_gen": obs_res.control_gen, "control_owner": obs_res.resident_context.get("control_owner", ""),
						"resident_context": obs_res.resident_context,
					}
			return obs_res
		"self.look":
			var lease := _validate_active_lease(cd, bound_cid, params, t_ms, true)
			if not lease.ok:
				return lease
			return _handle_look(bound_cid, params.lease_id, params)
		"self.activity":
			return _handle_activity(bound_cid)
		"action.submit":
			return _handle_action_submit(cd, bound_cid, params, t_ms)
		"action.cancel":
			return _handle_action_cancel(cd, bound_cid, params, t_ms)
		"action.resume":
			return _handle_action_resume(cd, bound_cid, params, t_ms)
		"events.read", "events.poll":
			if params.has("cursor") and params["cursor"] != null and not _is_int_like(params["cursor"]):
				return _param_error("cursor", "int")
			if params.has("limit") and params["limit"] != null and not _is_int_like(params["limit"]):
				return _param_error("limit", "int")
			var req_cur := _opt_int(params, "cursor", 0)
			var req_lim := _opt_int(params, "limit", 64)
			return _resident_event_page(bound_cid, req_cur, req_lim)
		"events.ack":
			if not params.has("cursor") or not _is_int_like(params["cursor"]):
				return _param_error("cursor", "int")
			var ack_cur := int(params["cursor"])
			return resident_events.ack_cursor(bound_cid, ack_cur)
		"chat.send":
			return _handle_chat_send(cd, bound_cid, params, t_ms)
		"chat.history", "chat.list":
			if params.has("limit") and params["limit"] != null and not _is_int_like(params["limit"]):
				return _param_error("limit", "int")
			if params.has("mark_read") and params["mark_read"] != null and not (params["mark_read"] is bool):
				return _param_error("mark_read", "bool")
			var hist_lim := _opt_int(params, "limit", 50)
			var msgs := private_chat.get_history(bound_cid, hist_lim)
			if _opt_bool(params, "mark_read", false):
				private_chat.mark_read(bound_cid, "resident")
			var u_res := private_chat.get_unread_count(bound_cid, "resident")
			var u_pl := private_chat.get_unread_count(bound_cid, "player")
			return {
				"ok": true,
				"char_id": bound_cid,
				"count": msgs.size(),
				"unread_count": u_res,
				"unread_for_resident": u_res,
				"unread_for_player": u_pl,
				"messages": msgs,
			}
		"offer.respond":
			return _handle_offer_respond(cd, bound_cid, params, t_ms)
		"journal.personal", "journal.list":
			return _handle_journal_personal(bound_cid, params)

	return {"_rpc_error": {"code": -32601, "message": "Method not found: " + method, "data": {"reason": "method_not_found"}}}


# =============================================================================
# Method Handlers (Strictly Bound to Authenticated Resident)
# =============================================================================
func _handle_authenticate(cd: Dictionary, params: Dictionary, now_ms: int) -> Dictionary:
	if not params.has("token") or typeof(params["token"]) != TYPE_STRING:
		return _param_error("token", "string")
	if params.has("char_id") and params["char_id"] != null and typeof(params["char_id"]) != TYPE_STRING:
		return _param_error("char_id", "string")
	if params.has("lease_ttl_ms") and params["lease_ttl_ms"] != null and not _is_int_like(params["lease_ttl_ms"]):
		return _param_error("lease_ttl_ms", "int")
	if params.has("takeover") and params["takeover"] != null and not (params["takeover"] is bool):
		return _param_error("takeover", "bool")
	if params.has("acquire_lease") and params["acquire_lease"] != null and not (params["acquire_lease"] is bool):
		return _param_error("acquire_lease", "bool")
	if params.has("client_kind") and params["client_kind"] != null and typeof(params["client_kind"]) != TYPE_STRING:
		return _param_error("client_kind", "string")

	var tok := String(params["token"]).strip_edges()
	var tok_entry := _resolve_token_entry(tok)
	var bound_cid := String(tok_entry.get("char_id", ""))
	var cred_scope := String(tok_entry.get("scope", ""))
	if bound_cid.is_empty():
		return {"ok": false, "reason": "invalid_credentials"}
	if params.has("char_id") and params["char_id"] != null:
		var claimed := _norm_cid(String(params["char_id"]))
		if not claimed.is_empty() and claimed != bound_cid:
			return {"ok": false, "reason": "identity_mismatch"}

	var acquire_lease := _opt_bool(params, "acquire_lease", true)
	var raw_ck := ""
	if params.has("client_kind") and params["client_kind"] != null:
		raw_ck = String(params["client_kind"]).strip_edges().to_lower()
	var has_explicit_ck := not raw_ck.is_empty()
	if has_explicit_ck and not (raw_ck in ["agent", "maibot_companion"]):
		return _param_error("client_kind", "agent|maibot_companion")

	var client_kind := raw_ck if has_explicit_ck else "agent"
	if cred_scope == "companion":
		# Companion-scoped token (mvc_...) NEVER elevates to full Agent privileges!
		if has_explicit_ck and raw_ck == "agent":
			return {"ok": false, "reason": "companion_token_scope_mismatch", "char_id": bound_cid}
		client_kind = "maibot_companion"

	if client_kind == "maibot_companion":
		if not is_companion_observe_allowed(bound_cid):
			return {"ok": false, "reason": "companion_observe_not_authorized", "char_id": bound_cid}
		if acquire_lease and not is_companion_action_allowed(bound_cid):
			return {"ok": false, "reason": "companion_action_not_authorized", "char_id": bound_cid}

	var cur_gen := int(_companion_credential_gen.get(bound_cid, 1)) if cred_scope == "companion" else int(_credential_gen.get(bound_cid, 1))
	# Read-only authentication: authenticates identity WITHOUT acquiring a lease or interrupting autonomy!
	if not acquire_lease:
		cd["authenticated"] = true
		cd["char_id"] = bound_cid
		cd["lease_id"] = ""
		cd["credential_gen"] = cur_gen
		cd["credential_scope"] = cred_scope
		cd["client_kind"] = client_kind
		cd["read_only_session"] = true
		return {
			"ok": true,
			"char_id": bound_cid,
			"lease_id": "",
			"lease_acquired": false,
			"read_only_session": true,
			"client_kind": client_kind,
			"credential_scope": cred_scope,
			"credential_gen": cur_gen,
			"world_epoch": get_world_epoch(),
			"cursor": resident_events.get_latest_cursor(bound_cid),
		}

	var takeover := _opt_bool(params, "takeover", false)
	var conn_id := int(cd.get("id", 0))
	if _leases.has(bound_cid):
		var cur_lease: Dictionary = _leases[bound_cid]
		var rem_ms := int(cur_lease.get("expires_ms", 0)) - now_ms
		if rem_ms > 0:
			var holder_kind := String(cur_lease.get("client_kind", "agent"))
			var holder_scope := String(cur_lease.get("credential_scope", "agent"))
			# Companion bridge NEVER hijacks an active external Agent's lease!
			if client_kind == "maibot_companion" and holder_kind != "maibot_companion":
				return {
					"ok": false,
					"reason": "lease_held",
					"char_id": bound_cid,
					"holder_kind": holder_kind,
					"holder_lease_expires_in_ms": rem_ms,
				}
			if not takeover:
				return {
					"ok": false,
					"reason": "lease_held",
					"char_id": bound_cid,
					"holder_kind": holder_kind,
					"holder_lease_expires_in_ms": rem_ms,
				}
			# Takeover: bump generation & disconnect old sockets within the displaced scope without snapping activity!
			if holder_scope == "companion":
				_companion_credential_gen[bound_cid] = int(_companion_credential_gen.get(bound_cid, 0)) + 1
				_disconnect_clients_for(bound_cid, conn_id, "", "companion", false, "lease_takeover")
			elif client_kind == "maibot_companion":
				_disconnect_clients_for(bound_cid, conn_id, "maibot_companion", "", true, "lease_takeover")
			else:
				_credential_gen[bound_cid] = int(_credential_gen.get(bound_cid, 0)) + 1
				_disconnect_clients_for(bound_cid, conn_id, "", "agent", false, "lease_takeover")
			_drop_lease(bound_cid, "lease_takeover")

	var max_ttl := MAX_COMPANION_LEASE_TTL_MS if client_kind == "maibot_companion" else MAX_LEASE_TTL_MS
	var def_ttl := mini(default_lease_ttl_ms, max_ttl)
	var ttl_ms := clampi(_opt_int(params, "lease_ttl_ms", def_ttl), MIN_LEASE_TTL_MS, max_ttl)
	var offline_summary := _build_offline_summary(bound_cid)
	cur_gen = int(_companion_credential_gen.get(bound_cid, 1)) if cred_scope == "companion" else int(_credential_gen.get(bound_cid, 1))
	_lease_seq += 1
	var lid := "lease_%s_%d" % [bound_cid, _lease_seq]
	_leases[bound_cid] = {
		"lease_id": lid,
		"client_id": conn_id,
		"acquired_ms": now_ms,
		"expires_ms": now_ms + ttl_ms,
		"ttl_ms": ttl_ms,
		"credential_gen": cur_gen,
		"credential_scope": cred_scope,
		"client_kind": client_kind,
	}
	cd["authenticated"] = true
	cd["char_id"] = bound_cid
	cd["lease_id"] = lid
	cd["credential_gen"] = cur_gen
	cd["credential_scope"] = cred_scope
	cd["client_kind"] = client_kind
	cd["read_only_session"] = false
	## Deliberately NOT marked as observed here: a fresh connection must execute a REAL observe
	## before it may act after a player handoff (re-auth must never bypass `require_observe`).
	cd["observed_control_gen"] = {}
	lease_acquired.emit(bound_cid, lid)
	return {
		"ok": true,
		"char_id": bound_cid,
		"lease_id": lid,
		"lease_acquired": true,
		"client_kind": client_kind,
		"credential_scope": cred_scope,
		"credential_gen": cur_gen,
		"world_epoch": get_world_epoch(),
		"lease_ttl_ms": ttl_ms,
		"cursor": resident_events.get_latest_cursor(bound_cid),
		"offline_summary": offline_summary,
	}


func _handle_heartbeat(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	if params.has("lease_ttl_ms") and params["lease_ttl_ms"] != null and not _is_int_like(params["lease_ttl_ms"]):
		return _param_error("lease_ttl_ms", "int")
	var chk := _validate_active_lease(cd, bound_cid, params, now_ms, false)
	if not bool(chk.get("ok", false)):
		return chk
	var lease: Dictionary = chk["lease"]
	var max_ttl := MAX_COMPANION_LEASE_TTL_MS if String(lease.get("client_kind", "agent")) == "maibot_companion" else MAX_LEASE_TTL_MS
	var ttl_ms := mini(int(lease.get("ttl_ms", default_lease_ttl_ms)), max_ttl)
	if params.has("lease_ttl_ms") and params["lease_ttl_ms"] != null:
		ttl_ms = clampi(int(params["lease_ttl_ms"]), MIN_LEASE_TTL_MS, max_ttl)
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


func _handle_release(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	if params.has("reason") and params["reason"] != null and typeof(params["reason"]) != TYPE_STRING:
		return _param_error("reason", "string")
	# G6-3: Strict lease validation — require explicit non-empty lease_id owned by this connection!
	var chk := _validate_active_lease(cd, bound_cid, params, now_ms, true)
	if not bool(chk.get("ok", false)):
		return chk
	var reason := _opt_str(params, "reason", "graceful_release").strip_edges()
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


func _build_resident_env_info(act: ValleyResidentActor) -> Dictionary:
	var is_in_b: bool = scene_loader.is_indoor_scene if scene_loader != null else true
	var w_str: String = String(scene_loader.scene_weather) if scene_loader != null else "clear_pollen"
	var rt_pf = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
	if rt_pf != null and rt_pf.get("last_weather_sample") is Dictionary and not (rt_pf.get("last_weather_sample") as Dictionary).is_empty():
		w_str = String((rt_pf.get("last_weather_sample") as Dictionary).get("weather_id", (rt_pf.get("last_weather_sample") as Dictionary).get("weather", w_str)))
	var season_s: String = ""
	if rt_pf != null and rt_pf.get("last_weather_sample") is Dictionary:
		season_s = String((rt_pf.get("last_weather_sample") as Dictionary).get("season", ""))
	if season_s.is_empty():
		season_s = "summer"
	var near_hearth_b := false
	var near_lamp_b := false
	if act != null and scene_loader != null:
		for rec_h in scene_loader.spawned_records:
			var rn_h: Variant = rec_h.get("node", null)
			if not (rn_h is Node3D) or not is_instance_valid(rn_h):
				continue
			var bid_h := String((rec_h.get("data", {}) as Dictionary).get("id", "")).to_lower()
			var d_h := act.current_anchor_pos.distance_to((rn_h as Node3D).global_position)
			if d_h <= 3.8 and ("hearth" in bid_h or "campfire" in bid_h or "stove" in bid_h):
				near_hearth_b = true
			elif d_h <= 3.2 and ("lamp" in bid_h or "lantern" in bid_h or "sconce" in bid_h):
				near_lamp_b = true
	return {
		"indoor": is_in_b,
		"is_indoor": is_in_b,
		"weather": w_str,
		"is_raining": "rain" in w_str.to_lower() or "storm" in w_str.to_lower(),
		"is_snowing": "snow" in w_str.to_lower(),
		"season": season_s,
		"near_hearth": near_hearth_b,
		"near_lamp": near_lamp_b,
		"solar_hour": float(main_ctrl.get("solar_hour")) if main_ctrl != null else 10.5,
		"seated": act.is_seated_or_seating() if act != null else false,
	}


func _build_physical_feelings(bound_cid: String, act: ValleyResidentActor) -> Dictionary:
	var env_info := _build_resident_env_info(act)
	if resident_needs != null and resident_needs.has_method("get_feelings_for_agent"):
		var raw_f: Variant = resident_needs.call("get_feelings_for_agent", bound_cid, env_info)
		if raw_f is Dictionary:
			return (raw_f as Dictionary).duplicate(true)

	# Pure natural-language physical & environmental feelings (ZERO raw numbers, ZERO recommended actions)
	var body_txt := "身体感觉舒展轻松"
	if act != null and act.is_seated_or_seating():
		body_txt = "坐着很安稳，呼吸平稳放松"
	var env_txt := "室内安静温和"
	if scene_loader != null and not scene_loader.is_indoor_scene:
		var w: String = String(scene_loader.scene_weather)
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


func _resolve_world_time_dict() -> Dictionary:
	var ws = _get_ws()
	var solar_hr := float(main_ctrl.get("solar_hour")) if main_ctrl != null else 10.5
	var out := {
		"solar_hour": snappedf(solar_hr, 0.01),
		"day_serial": 1,
		"weather": scene_loader.scene_weather if scene_loader != null else "clear_pollen",
		"indoor": scene_loader.is_indoor_scene if scene_loader != null else true,
	}
	# G6-6: Read real ws.world_clock (NOT ws.get("clock")) so Agents see real game calendar & time!
	if ws != null and ws.get("world_clock") != null:
		var wc = ws.get("world_clock")
		if wc.has_method("sample"):
			var clk_snap: Dictionary = wc.sample(int(Time.get_unix_time_from_system()))
			out["day_serial"] = maxi(1, int(clk_snap.get("day_serial", 1)))
			out["year"] = int(clk_snap.get("year", 1970))
			out["month"] = int(clk_snap.get("month", 1))
			out["day"] = int(clk_snap.get("day", 1))
			out["weekday_zh"] = String(clk_snap.get("weekday_zh", ""))
			out["hemisphere"] = String(clk_snap.get("hemisphere", "north"))
			if bool(ws.get("realtime_clock_enabled")):
				out["solar_hour"] = snappedf(float(clk_snap.get("solar_hour", solar_hr)), 0.01)
	return out


func _item_world_distance(my_pos: Vector3, loc: Dictionary) -> float:
	if scene_loader == null:
		return 0.0
	var uid := String(loc.get("inst_uid", "")).strip_edges()
	var host_uid := String(loc.get("host_uid", "")).strip_edges()
	var rec: Dictionary = {}
	if not uid.is_empty():
		rec = scene_loader.find_record_by_uid(uid)
	if rec.is_empty() and not host_uid.is_empty():
		rec = scene_loader.find_record_by_uid(host_uid)
	if not rec.is_empty() and rec.get("node", null) is Node3D:
		return my_pos.distance_to((rec["node"] as Node3D).global_position)
	var pos_v: Variant = loc.get("pos", null)
	if pos_v is Array and (pos_v as Array).size() >= 3:
		var p_arr: Array = pos_v
		return my_pos.distance_to(Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2])))
	return 0.0


static func _scene_display_name(sc_path: String) -> String:
	var p := sc_path.strip_edges()
	if p.is_empty():
		return "小岛"
	var base := p.get_file().get_basename()
	return base if not base.is_empty() else p


func _handle_observe(bound_cid: String) -> Dictionary:
	var ws = _get_ws()
	var act := _find_actor(bound_cid)
	var sc_path: String = String(scene_loader.current_scene_path) if scene_loader != null else ""
	if act == null and ws != null and ws.get("residents") is Dictionary:
		var res_map: Dictionary = ws.get("residents")
		for rk in res_map.keys():
			if _norm_cid(String(rk)) == bound_cid and res_map[rk] is Dictionary:
				sc_path = String((res_map[rk] as Dictionary).get("scene_path", sc_path))
				break
	var place_name: String = _scene_display_name(sc_path)
	var my_pos := act.current_anchor_pos if act != null else Vector3.ZERO
	var in_live_scene: bool = (act != null and scene_loader != null and sc_path == String(scene_loader.current_scene_path))

	# 1. Local visible residents (same scene ONLY; no private chats, no raw scores)
	var visible_residents: Array[Dictionary] = []
	if in_live_scene and scene_loader != null:
		for other in scene_loader.resident_actors:
			if not is_instance_valid(other):
				continue
			var oid := _norm_cid(other.char_id)
			if oid == bound_cid:
				continue
			var dist: float = (other.current_anchor_pos as Vector3).distance_to(my_pos)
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

	# 2. Reachable items & Visible room/yard items (populated by mode subclass when needed)
	var reachable_items: Array[Dictionary] = []
	var visible_items: Array[Dictionary] = []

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
					"label": _scene_display_name(p_to),
					"target_scene": p_to,
					"locked": bool(st_d.get("locked", false)),
				})
		if scene_loader.is_indoor_scene and scene_loader.room_spec is Dictionary:
			var ex_to := String(scene_loader.room_spec.get("exit_portal_to", "")).strip_edges()
			if not ex_to.is_empty():
				exits.append({
					"portal_uid": "room_exit_door",
					"label": _scene_display_name(ex_to),
					"target_scene": ex_to,
					"locked": false,
				})

	# 5. Own pending offers ONLY
	var my_offers: Array[Dictionary] = []
	for oid in _pending_offers.keys():
		var od: Dictionary = _pending_offers[oid]
		if String(od.get("to_id", "")) == bound_cid and String(od.get("status", "")) == "pending":
			my_offers.append(od.duplicate(true))

	var heard: Array[Dictionary] = []
	for hv in _heard_speech.get(bound_cid, []):
		if hv is Dictionary:
			heard.append((hv as Dictionary).duplicate(true))

	var mb_unread: int = 0
	var tonight_fc: Dictionary = {}
	var sensory_ctx: Array[String] = []
	var island_projs: Array[Dictionary] = []
	if main_ctrl != null and main_ctrl.get("gameplay_runtime") != null:
		var rt_obs = main_ctrl.get("gameplay_runtime")
		if rt_obs.get("mailbox") != null and rt_obs.mailbox.has_method("get_unread_count"):
			mb_unread = int(rt_obs.mailbox.get_unread_count())
		if rt_obs.has_method("get_tonight_forecast_summary"):
			tonight_fc = rt_obs.call("get_tonight_forecast_summary")
		if rt_obs.get("wishes") != null and rt_obs.wishes.has_method("get_sensory_context"):
			sensory_ctx = rt_obs.wishes.get_sensory_context(bound_cid)
		if rt_obs.get("island_projects") != null and rt_obs.island_projects.has_method("list_projects"):
			for pv_o in rt_obs.island_projects.list_projects():
				island_projs.append({
					"project_id": String(pv_o["project_id"]),
					"title_zh": String(pv_o["title_zh"]),
					"coins_paid": int(pv_o["coins_paid"]),
					"target_coins": int(pv_o["target_coins"]),
					"produce_paid": int(pv_o["produce_paid"]),
					"target_produce": int(pv_o["target_produce"]),
					"completed": bool(pv_o["completed"]),
				})

	return {
		"ok": true,
		"char_id": bound_cid,
		"world_epoch": get_world_epoch(),
		"control_gen": _get_resident_control_gen(bound_cid),
		"control_owner": _get_resident_control_owner(bound_cid),
		"world_time": _resolve_world_time_dict(),
		"environment": _build_resident_env_info(act),
		"forecast_tonight": tonight_fc,
		"mailbox_unread": mb_unread,
		"sensory_context": sensory_ctx,
		"island_projects": island_projs,
		"location": {
			"scene_path": sc_path,
			"place_name": place_name,
			"pos": [snappedf(my_pos.x, 0.01), snappedf(my_pos.y, 0.01), snappedf(my_pos.z, 0.01)],
			"seated": act.is_seated_or_seating() if act != null else false,
			"seat_uid": act.occupied_socket_uid if act != null else "",
		},
		"visible_residents": visible_residents,
		"reachable_items": reachable_items,
		"visible_items": visible_items,
		"activities_and_slots": activities_and_slots,
		"exits": exits,
		"heard_speech": heard,
		"physical_feelings": _build_physical_feelings(bound_cid, act),
		"unread_private_chat_count": private_chat.get_unread_count(bound_cid, "resident"),
		"pending_offers": my_offers,
		"agent_queue_paused": bool(_agent_queue_paused.get(bound_cid, false)),
	}


func _handle_look(_cid: String, _lease: String, _params: Dictionary) -> Dictionary:
	return {"ok": false, "reason": "render_unavailable"}


func _handle_activity(bound_cid: String) -> Dictionary:
	var act_rec := _snapshot_resident_activity(bound_cid)
	var phase := String(act_rec.get("phase", "idle"))
	var progress := float(act_rec.get("current_progress", act_rec.get("progress", 0.0)))
	var item_id := String(act_rec.get("item_id", ""))
	var item_title := String(act_rec.get("item_title", ""))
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


func _is_verb_allowed(verb: String) -> bool:
	return verb in ALLOWED_VERBS


func _validate_action_submit_args(_bound_cid: String, _verb: String, _args: Dictionary) -> Dictionary:
	return {"ok": true}


func _is_resident_busy_for_queue(cid_l: String) -> bool:
	var act_q := _find_actor(cid_l)
	var is_walking_now: bool = (act_q != null and act_q.state == ValleyResidentActor.State.WALKING)
	return is_walking_now or not _snapshot_resident_activity(cid_l).is_empty()


func _dispatch_verb_with_ctx(bound_cid: String, verb: String, args: Dictionary, req_id: String, req_epoch: int) -> Dictionary:
	var prev_id := _active_req_id
	var prev_ep := _active_req_epoch
	_active_req_id = req_id
	_active_req_epoch = req_epoch
	var exec_res := _execute_resident_verb(bound_cid, verb, args)
	_active_req_id = prev_id
	_active_req_epoch = prev_ep
	return exec_res


func _tick_agent_queues(now_ms: int = -1) -> void:
	if _agent_queues.is_empty():
		return
	var t_ms := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var cur_epoch := get_world_epoch()
	for cid_k in _agent_queues.keys():
		var cid_l := String(cid_k)
		var q_arr: Array = _agent_queues.get(cid_l, [])
		if q_arr.is_empty():
			continue
		if bool(_agent_queue_paused.get(cid_l, false)):
			continue
		if not is_agent_online(cid_l, t_ms) or _has_player_priority(cid_l):
			continue
		if _is_resident_busy_for_queue(cid_l):
			continue
		_dispatch_queued_step(cid_l, q_arr, cur_epoch, t_ms)


func _dispatch_queued_step(cid_l: String, q_arr: Array, cur_epoch: int, t_ms: int) -> Dictionary:
	var dropped_stale := 0
	var cur_cgen := _get_resident_control_gen(cid_l)
	while not q_arr.is_empty():
		var next_step: Dictionary = q_arr.pop_front()
		var step_epoch := int(next_step.get("epoch", cur_epoch))
		if step_epoch != cur_epoch:
			dropped_stale += 1
			continue
		# Re-verify ownership generation at dequeue time: a command queued before a handoff never runs.
		if next_step.has("control_gen") and int(next_step.get("control_gen", cur_cgen)) != cur_cgen:
			dropped_stale += 1
			continue
		var step_verb := String(next_step.get("verb", ""))
		var step_args: Dictionary = next_step.get("args", {}) if next_step.get("args", null) is Dictionary else {}
		var step_req_id := String(next_step.get("request_id", ""))
		var exec_res := _dispatch_verb_with_ctx(cid_l, step_verb, step_args, step_req_id, step_epoch)
		exec_res["char_id"] = cid_l
		exec_res["request_id"] = step_req_id
		exec_res["epoch"] = step_epoch
		exec_res["verb"] = step_verb
		resident_action_dispatched.emit(cid_l, step_verb, step_args, exec_res.duplicate(true))
		if not bool(exec_res.get("ok", false)):
			_agent_queue_paused[cid_l] = true
			notify_resident_event(cid_l, "action_failed", {
				"request_id": step_req_id,
				"verb": step_verb,
				"reason": String(exec_res.get("reason", "action_failed")),
			}, "high", t_ms)
		return {"dispatched": exec_res, "dropped": dropped_stale}
	return {"dispatched": {}, "dropped": dropped_stale}


func _handle_action_submit(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms, false)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk

	if not params.has("request_id") or typeof(params["request_id"]) != TYPE_STRING:
		return _param_error("request_id", "string")
	var req_id := String(params["request_id"]).strip_edges()
	if req_id.is_empty() or req_id.length() > 128:
		return {"ok": false, "reason": "invalid_request_id"}

	if not params.has("epoch") or not _is_int_like(params["epoch"]):
		return _param_error("epoch", "int")
	var req_epoch := int(params["epoch"])
	var cur_epoch := get_world_epoch()
	if req_epoch != cur_epoch:
		return {
			"ok": false,
			"reason": "stale_epoch",
			"submitted_epoch": req_epoch,
			"current_epoch": cur_epoch,
		}

	if not params.has("verb") or typeof(params["verb"]) != TYPE_STRING:
		return _param_error("verb", "string")
	if params.has("args") and params["args"] != null and not (params["args"] is Dictionary):
		return _param_error("args", "object")
	if params.has("queue_mode") and params["queue_mode"] != null and typeof(params["queue_mode"]) != TYPE_STRING:
		return _param_error("queue_mode", "string")

	var verb := String(params["verb"]).strip_edges().to_lower()
	var args: Dictionary = (params["args"] as Dictionary).duplicate(true) if params.get("args", null) is Dictionary else {}
	var queue_mode := String(params.get("queue_mode", "replace")).strip_edges().to_lower()
	if not (queue_mode in ["replace", "append"]):
		return _param_error("queue_mode", "replace|append")
	if _has_nonfinite_number(args):
		return _param_error("args", "finite_json")

	# Per-resident isolated deduplication strictly per (char_id, epoch, request_id)
	var fingerprint := JSON.stringify(["action.submit", verb, args, queue_mode], "", true, true).sha256_text()
	var rec_chk := _check_receipt(bound_cid, req_epoch, req_id, fingerprint)
	if bool(rec_chk.get("hit", false)):
		return rec_chk["response"]

	# Reject forbidden editor/director verbs
	if verb.is_empty() or ("." in verb) or not _is_verb_allowed(verb):
		return {"ok": false, "reason": "forbidden_verb", "verb": verb}

	# Mode-specific argument validation strictly AFTER lease, request_id, epoch, args-type, receipt, and verb checks (and BEFORE append queue entry)
	var arg_chk := _validate_action_submit_args(bound_cid, verb, args)
	if not bool(arg_chk.get("ok", false)):
		arg_chk["char_id"] = bound_cid
		arg_chk["request_id"] = req_id
		arg_chk["epoch"] = req_epoch
		arg_chk["verb"] = verb
		return arg_chk

	# Priority hierarchy: Player explicit command > Agent
	# Ownership generation staleness: a command captured before a handoff must never run afterwards.
	var cgen_chk := _validate_control_gen(cd, bound_cid, params)
	if not bool(cgen_chk.get("ok", false)):
		return cgen_chk
	var cur_cgen := int(cgen_chk.get("current_control_gen", -1))

	if _has_player_priority(bound_cid):
		return {"ok": false, "reason": "preempted_by_player", "char_id": bound_cid}

	if queue_mode == "append" and (bool(_agent_queue_paused.get(bound_cid, false)) or _is_resident_busy_for_queue(bound_cid) or not (_agent_queues.get(bound_cid, []) as Array).is_empty()):
		var q_arr: Array = _agent_queues.get(bound_cid, [])
		if q_arr.size() >= MAX_AGENT_QUEUE_LEN:
			return {"ok": false, "reason": "queue_full", "max_queue_len": MAX_AGENT_QUEUE_LEN}
		q_arr.append({"request_id": req_id, "epoch": req_epoch, "verb": verb, "args": args, "control_gen": cur_cgen})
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
		_record_receipt(bound_cid, req_epoch, req_id, "action.submit", fingerprint, q_res)
		return q_res

	if queue_mode == "replace":
		_agent_queues[bound_cid] = []
		_agent_queue_paused[bound_cid] = false

	var exec_res := _dispatch_verb_with_ctx(bound_cid, verb, args, req_id, req_epoch)
	exec_res["char_id"] = bound_cid
	exec_res["request_id"] = req_id
	exec_res["epoch"] = req_epoch
	exec_res["verb"] = verb
	if not exec_res.has("replayed"):
		exec_res["replayed"] = false
	if String(exec_res.get("reason", "")) != "request_id_conflict" and not bool(exec_res.get("dry_run", false)) and String(exec_res.get("status", "")) != "rolled_back" and not bool(exec_res.get("rolled_back", false)):
		_record_receipt(bound_cid, req_epoch, req_id, "action.submit", fingerprint, exec_res)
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
					_opt_bool(args, "instant", false)
				)
				return r_res
			return {"ok": false, "reason": "reading_unavailable"}

		"stop", "stop_activity", "idle":
			if autonomy_director != null and autonomy_director.has_method("interrupt_resident_activity"):
				autonomy_director.interrupt_resident_activity(bound_cid, _opt_str(args, "reason", "agent_stop"))
				return {"ok": true, "stopped": true}
			return {"ok": true, "stopped": false}

		"walk", "move_to":
			if act == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			var tp_v: Variant = args.get("target_pos", null)
			if not (tp_v is Array) or (tp_v as Array).size() < 3:
				return {"ok": false, "reason": "invalid_target_pos"}
			var tp_arr: Array = tp_v
			for ti in range(3):
				if not (tp_arr[ti] is int or tp_arr[ti] is float):
					return {"ok": false, "reason": "invalid_target_pos"}
			var tp := Vector3(float(tp_arr[0]), float(tp_arr[1]), float(tp_arr[2]))
			if not (is_finite(tp.x) and is_finite(tp.y) and is_finite(tp.z)):
				return {"ok": false, "reason": "invalid_target_pos"}
			if autonomy_director != null:
				autonomy_director.interrupt_resident_activity(bound_cid, "agent_move")
				autonomy_director.notify_external_override(bound_cid, 12.0)
			act.walk_to_world_pos(tp, clampf(_opt_float(args, "speed_m_s", 1.75), 0.5, 4.0))
			return {"ok": true, "target_pos": [snappedf(tp.x, 0.01), snappedf(tp.y, 0.01), snappedf(tp.z, 0.01)]}

		"sit":
			if act == null or scene_loader == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			var seat_info: Dictionary = scene_loader.find_nearest_seat_anchor(act.current_anchor_pos, 10.0, true, act)
			if not bool(seat_info.get("found", false)):
				return {"ok": false, "reason": "no_open_seat"}
			if autonomy_director != null:
				autonomy_director.notify_external_override(bound_cid, 12.0)
			act.sit_at_socket(seat_info, _opt_bool(args, "instant", false))
			return {"ok": true, "seat_uid": String(seat_info.get("socket_uid", ""))}

		"stand":
			if act == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			if act.is_seated_or_seating():
				act.stand_up_to(act.last_stand_pos, _opt_bool(args, "instant", false))
			return {"ok": true, "standing": true}

		"emote", "say":
			if act == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			var em := _opt_str(args, "emote", "").strip_edges()
			var tx := _opt_str(args, "text", "").strip_edges()
			var dur := clampf(_opt_float(args, "duration_s", 6.0), 1.0, 20.0)
			act.show_pixel_bubble(em, tx, dur)
			if not tx.is_empty():
				var hear_r := clampf(_opt_float(args, "hear_radius_m", MAX_HEAR_RADIUS_M), 0.5, MAX_HEAR_RADIUS_M)
				record_heard_speech(bound_cid, tx, act.current_anchor_pos, hear_r, _opt_str(args, "directed_to", ""))
			return {"ok": true, "emote": em, "text": tx}

		"pickup_item", "stow_item", "place_item":
			return {"ok": false, "reason": "session_not_ready"}

		"interact":
			if act == null or scene_loader == null or scene_loader.capability_bus == null:
				return {"ok": false, "reason": "resident_not_in_scene"}
			var t_uid := String(args.get("target_uid", "")).strip_edges()
			var rec: Dictionary = scene_loader.find_record_by_uid(t_uid)
			if rec.is_empty():
				return {"ok": false, "reason": "target_not_found"}
			var t_node: Variant = rec.get("node", null)
			if t_node is Node3D:
				var reach_ok := true
				var dist_i := act.current_anchor_pos.distance_to((t_node as Node3D).global_position)
				if scene_loader.has_method("can_reach_interaction"):
					reach_ok = bool(scene_loader.can_reach_interaction(act.current_anchor_pos, rec, act.current_anchor_pos)) or (dist_i <= MAX_INTERACT_REACH_M)
				else:
					reach_ok = (dist_i <= MAX_INTERACT_REACH_M)
				if not reach_ok:
					return {"ok": false, "reason": "target_out_of_reach", "distance_m": snappedf(dist_i, 0.1)}
			var act_id := String(args.get("action", "interact")).strip_edges()
			var ok_i: bool = scene_loader.capability_bus.invoke_asset_action(scene_loader, t_uid, act_id, {}, 0)
			return {"ok": ok_i, "target_uid": t_uid, "action": act_id}

		"wait":
			return {"ok": true, "waited": true}

		"cook":
			var rt_c = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
			if rt_c == null or not rt_c.has_method("start_player_cooking"):
				return {"ok": false, "reason": "cooking_unavailable"}
			var rec_id := String(args.get("recipe_id", "roasted_apple")).strip_edges()
			var st_uid := String(args.get("station_uid", "")).strip_edges()
			var skind := String(args.get("station_kind", "kitchen" if (scene_loader != null and scene_loader.is_indoor_scene) else "campfire"))
			return rt_c.start_player_cooking(rec_id, bound_cid, skind, st_uid)

		"host_meal", "eat":
			var rt_m = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
			if rt_m == null or not rt_m.has_method("host_tabletop_shared_meal"):
				return {"ok": false, "reason": "meal_unavailable"}
			var dish_id := String(args.get("item_id", "")).strip_edges()
			var tbl_uid := String(args.get("table_uid", "")).strip_edges()
			var inv_arr: Array[String] = []
			if verb == "eat":
				inv_arr.append(bound_cid)
			elif args.get("invited_ids", null) is Array:
				for iv in (args["invited_ids"] as Array):
					inv_arr.append(String(iv))
			return rt_m.host_tabletop_shared_meal(dish_id, tbl_uid, inv_arr, "agent")

		"offer_item":
			var rt_o = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
			if rt_o == null or not rt_o.has_method("create_resident_gift_offer"):
				return {"ok": false, "reason": "offer_unavailable"}
			var to_id := String(args.get("to_id", "player")).strip_edges()
			var off_iid := String(args.get("item_id", "")).strip_edges()
			var note_s := String(args.get("note", "")).strip_edges()
			return rt_o.create_resident_gift_offer(bound_cid, to_id, off_iid, note_s)

		"enter_portal":
			if act == null or scene_loader == null or autonomy_director == null or autonomy_director.navigation_service == null:
				return {"ok": false, "reason": "portal_unavailable"}
			var p_uid := String(args.get("portal_uid", "")).strip_edges()
			var dest_sc := String(args.get("target_scene", "")).strip_edges()
			if dest_sc.is_empty() and scene_loader.is_indoor_scene and scene_loader.room_spec is Dictionary:
				dest_sc = String(scene_loader.room_spec.get("exit_portal_to", "")).strip_edges()
			if dest_sc.is_empty():
				for r_p in scene_loader.spawned_records:
					var rd_p: Dictionary = r_p.get("data", {})
					if not p_uid.is_empty() and String(rd_p.get("inst_uid", "")) != p_uid:
						continue
					if not String(rd_p.get("portal_to", "")).is_empty():
						dest_sc = String(rd_p.get("portal_to", ""))
						p_uid = String(rd_p.get("inst_uid", p_uid))
						break
			if dest_sc.is_empty():
				return {"ok": false, "reason": "portal_not_found"}
			return autonomy_director.navigation_service.request_navigate(act, Vector3.ZERO, dest_sc, {"portal_uid": p_uid, "auto_switch_scene": false, "owner": "agent"}, autonomy_director.nav_graph, scene_loader)

		"annotate_journal":
			return {"ok": false, "reason": "journal_unavailable"}

		"post_letter":
			if main_ctrl == null or main_ctrl.get("gameplay_runtime") == null:
				return {"ok": false, "reason": "runtime_unavailable"}
			var rt_pl = main_ctrl.get("gameplay_runtime")
			if not rt_pl.has_method("deliver_agent_letter_op"):
				return {"ok": false, "reason": "mailbox_unavailable"}
			var title_pl := String(args.get("title", args.get("title_zh", ""))).strip_edges()
			var body_pl := String(args.get("body", args.get("text", ""))).strip_edges()
			var item_pl := String(args.get("item_id", "")).strip_edges()
			return rt_pl.call("deliver_agent_letter_op", bound_cid, title_pl, body_pl, item_pl)

		"contribute":
			if main_ctrl == null or main_ctrl.get("gameplay_runtime") == null:
				return {"ok": false, "reason": "runtime_unavailable"}
			var rt_ct = main_ctrl.get("gameplay_runtime")
			if not rt_ct.has_method("contribute_to_island_project_op"):
				return {"ok": false, "reason": "projects_unavailable"}
			var pid_c := _opt_str(args, "project_id", "").strip_edges()
			var coins_c: int = _opt_int(args, "coins", 0)
			var item_c := _opt_str(args, "item_id", "").strip_edges()
			var note_c := _opt_str(args, "note", "").strip_edges()
			return rt_ct.call("contribute_to_island_project_op", pid_c, bound_cid, coins_c, item_c, note_c)

	return {"ok": false, "reason": "forbidden_verb"}


func _cancel_resident_activity(cid: String, reason: String) -> Dictionary:
	var active := _is_resident_busy_for_queue(cid)
	if autonomy_director != null and autonomy_director.has_method("interrupt_resident_activity"):
		autonomy_director.interrupt_resident_activity(cid, reason)
	if active and _is_resident_busy_for_queue(cid):
		return {"ok": false, "reason": "activity_in_progress"}
	return {"ok": true, "cancelled": active}


func _handle_action_cancel(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	if params.has("clear_queue") and params["clear_queue"] != null and not (params["clear_queue"] is bool):
		return _param_error("clear_queue", "bool")
	if params.has("reason") and params["reason"] != null and typeof(params["reason"]) != TYPE_STRING:
		return _param_error("reason", "string")
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms, false)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk
	var clear_q := _opt_bool(params, "clear_queue", true)
	var reason_s := _opt_str(params, "reason", "agent_cancel")
	var idem := _check_optional_request_id(bound_cid, "action.cancel", params, [clear_q, reason_s])
	if not bool(idem.get("ok", false)):
		return idem["response"]
	## Strictly AFTER the idempotent receipt replay check and BEFORE any state mutation.
	var cgen_chk := _validate_control_gen(cd, bound_cid, params)
	if not bool(cgen_chk.get("ok", false)):
		return cgen_chk
	if _has_player_priority(bound_cid):
		return {"ok": false, "reason": "preempted_by_player", "char_id": bound_cid}
	var cancel := _cancel_resident_activity(bound_cid, reason_s)
	if not cancel.get("ok", false):
		return cancel
	var cleared := 0
	if clear_q:
		cleared = (_agent_queues.get(bound_cid, []) as Array).size()
		_agent_queues[bound_cid] = []
		_agent_queue_paused[bound_cid] = false
	var out := {
		"ok": true,
		"char_id": bound_cid,
		"cancelled": bool(cancel.get("cancelled", false)) or cleared > 0,
		"cleared_queue_count": cleared,
		"replayed": false,
	}
	if bool(idem.get("has_id", false)):
		out["request_id"] = String(idem["req_id"])
		out["epoch"] = int(idem["epoch"])
		_record_receipt(bound_cid, int(idem["epoch"]), String(idem["req_id"]), "action.cancel", String(idem["fingerprint"]), out)
	return out


func _handle_action_resume(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms, false)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk
	var idem := _check_optional_request_id(bound_cid, "action.resume", params, [])
	if not bool(idem.get("ok", false)):
		return idem["response"]
	## Strictly AFTER the idempotent receipt replay check and BEFORE any state mutation.
	var cgen_chk := _validate_control_gen(cd, bound_cid, params)
	if not bool(cgen_chk.get("ok", false)):
		return cgen_chk
	if _has_player_priority(bound_cid):
		return {"ok": false, "reason": "preempted_by_player", "char_id": bound_cid}
	_agent_queue_paused[bound_cid] = false
	var cur_epoch := get_world_epoch()
	var q_arr: Array = _agent_queues.get(bound_cid, [])
	var step := {"dispatched": {}, "dropped": 0}
	if not _is_resident_busy_for_queue(bound_cid):
		step = _dispatch_queued_step(bound_cid, q_arr, cur_epoch, now_ms)
	var out := {
		"ok": true,
		"char_id": bound_cid,
		"resumed": true,
		"queue_len": q_arr.size(),
		"dropped_stale_steps": step.dropped,
		"dispatched": step.dispatched,
		"replayed": false,
	}
	if bool(idem.get("has_id", false)):
		out["request_id"] = String(idem["req_id"])
		out["epoch"] = int(idem["epoch"])
		_record_receipt(bound_cid, int(idem["epoch"]), String(idem["req_id"]), "action.resume", String(idem["fingerprint"]), out)
	return out


func _handle_chat_send(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	if not params.has("text") or typeof(params["text"]) != TYPE_STRING:
		return _param_error("text", "string")
	if params.has("meta") and params["meta"] != null and not (params["meta"] is Dictionary):
		return _param_error("meta", "object")
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms, false)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk
	var txt := String(params["text"]).strip_edges()
	if txt.is_empty():
		return {"ok": false, "reason": "empty_message"}
	var meta: Dictionary = (params["meta"] as Dictionary).duplicate(true) if params.get("meta", null) is Dictionary else {}
	var idem := _check_optional_request_id(bound_cid, "chat.send", params, [txt, meta])
	if not bool(idem.get("ok", false)):
		return idem["response"]

	var res := private_chat.append_message(bound_cid, "resident", txt, meta)
	res["replayed"] = false
	if bool(res.get("ok", false)):
		private_chat_updated.emit(bound_cid, (res["message"] as Dictionary).duplicate(true), int(res.get("unread_for_player", 0)))
		if bool(idem.get("has_id", false)):
			res["request_id"] = String(idem["req_id"])
			res["epoch"] = int(idem["epoch"])
			_record_receipt(bound_cid, int(idem["epoch"]), String(idem["req_id"]), "chat.send", String(idem["fingerprint"]), res)
	return res


func _handle_offer_respond(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	if not params.has("offer_id") or typeof(params["offer_id"]) != TYPE_STRING:
		return _param_error("offer_id", "string")
	if not params.has("accept") or not (params["accept"] is bool):
		return _param_error("accept", "bool")
	var lease_chk := _validate_active_lease(cd, bound_cid, params, now_ms, false)
	if not bool(lease_chk.get("ok", false)):
		return lease_chk
	var oid := String(params["offer_id"]).strip_edges()
	var accept := bool(params["accept"])
	var idem := _check_optional_request_id(bound_cid, "offer.respond", params, [oid, accept])
	if not bool(idem.get("ok", false)):
		return idem["response"]
	if oid.is_empty() or not _pending_offers.has(oid):
		return {"ok": false, "reason": "offer_not_found"}
	var offer: Dictionary = _pending_offers[oid]
	if String(offer.get("to_id", "")) != bound_cid:
		return {"ok": false, "reason": "forbidden_cross_resident_access"}
	if String(offer.get("status", "")) != "pending":
		return {"ok": false, "reason": "offer_already_resolved", "status": String(offer.get("status", ""))}

	var transfer_done := false
	offer["status"] = "accepted" if accept else "declined"
	offer["resolved_unix"] = int(Time.get_unix_time_from_system())
	_pending_offers[oid] = offer
	if _pending_offers.size() > MAX_PENDING_OFFERS:
		var resolved_ids: Array[String] = []
		for pk_o in _pending_offers.keys():
			var po_d: Dictionary = _pending_offers[pk_o]
			if String(po_d.get("status", "")) != "pending" and String(pk_o) != oid:
				resolved_ids.append(String(pk_o))
		for rid_o in resolved_ids:
			_pending_offers.erase(rid_o)
			if _pending_offers.size() <= MAX_PENDING_OFFERS:
				break

	var out := {
		"ok": true,
		"char_id": bound_cid,
		"offer_id": oid,
		"accepted": accept,
		"status": String(offer["status"]),
		"transfer_applied": transfer_done,
		"offer": offer.duplicate(true),
		"replayed": false,
	}
	if bool(idem.get("has_id", false)):
		out["request_id"] = String(idem["req_id"])
		out["epoch"] = int(idem["epoch"])
		_record_receipt(bound_cid, int(idem["epoch"]), String(idem["req_id"]), "offer.respond", String(idem["fingerprint"]), out)
	offer_responded.emit(bound_cid, oid, accept, out.duplicate(true))
	return out


func _handle_journal_personal(_bound_cid: String, params: Dictionary) -> Dictionary:
	if params.has("limit") and params["limit"] != null and not _is_int_like(params["limit"]):
		return _param_error("limit", "int")
	if params.has("kind") and params["kind"] != null and typeof(params["kind"]) != TYPE_STRING:
		return _param_error("kind", "string")
	if params.has("min_day") and params["min_day"] != null and not _is_int_like(params["min_day"]):
		return _param_error("min_day", "int")
	if params.has("max_day") and params["max_day"] != null and not _is_int_like(params["max_day"]):
		return _param_error("max_day", "int")
	return {"ok": false, "reason": "session_not_ready"}
