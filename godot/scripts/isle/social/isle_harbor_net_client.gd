extends Node
class_name IsleHarborNetClient
## Public Harbor ("海港") Multiplayer Transport & Content-Addressed Blob Client.
## - URL priority: CLI `--harbor-url=` -> env `MAIVALLEY_HARBOR_URL` -> Web URL `?harbor_url=`/`?harbor=`
##   -> Web `window.MAIVALLEY_CONFIG.harborUrl` -> `server_base_url` (desktop GUI defaults to
##   `DEFAULT_DESKTOP_HARBOR_URL`, opt out with `--harbor-offline`) -> graceful offline solo stroll.
## - Exact protocol parity with `harbor-worker/src/room_do.ts`, `lobby_do.ts`, `blobs.ts`:
##   * PUT/GET `/blob/:hash` with strict SHA-256 byte verification (<= 24 KB) & 128-entry LRU cache
##   * POST `/match` (auto / channel / passcode) & GET `/channels`
##   * WebSocketPeer `/ws/<room_id>` with RSA-2048 `hello` -> `welcome` (UTC+8 clock calibration)
##   * Exact literal `{"t":"ping"}` every 20s (Cloudflare zero-wakeup auto-response)
##   * 50s grace-period automatic in-place reconnect (1s -> 2s -> 4s -> 8s backoff)
##   * Explicit `{"t":"bye"}` on intentional return home or room switch (zero ghost slots).

const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTabletopSchemaScript = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")

signal home_message(msg: Dictionary)
signal state_changed(new_state: String, display_label: String)
signal room_capacity_changed(cap: int, soft_cap: int)
signal photo_countdown_received(payload: Dictionary)
signal channels_loaded(channels: Array)
signal welcome_received(msg: Dictionary)
signal peer_joined(peer: Dictionary)
signal peer_resumed(peer: Dictionary)
signal peer_grace(fp_id: String, grace_until_ms: int)
signal peer_left(fp_id: String, removed_furn_uids: Array, removed_drop_uids: Array)
signal peer_move(msg: Dictionary)
signal peer_state(msg: Dictionary)
signal state_ack(msg: Dictionary)
signal peer_fish(msg: Dictionary)
signal chat_received(msg: Dictionary)
signal murmur_received(msg: Dictionary)
signal furn_placed(furn: Dictionary)
signal furn_stowed(uid: String, owner_fp: String)
signal drop_spawned(drop: Dictionary)
signal drop_claimed(msg: Dictionary)
signal bye_acked(msg: Dictionary)
signal server_error(msg: Dictionary)
signal blob_ready(blob_hash: String, data: Dictionary)
signal blob_failed(blob_hash: String, reason: String)
signal blob_uploaded(blob_hash: String, ok: bool, reason: String)
signal tables_snapshot_received(tables: Array)
signal table_opened_received(table: Dictionary)
signal table_updated_received(table: Dictionary)
signal table_closed_received(msg: Dictionary)
signal table_view_received(view: Dictionary)
signal table_action_ack_received(msg: Dictionary)
signal table_left_received(table_id: String)
signal table_invite_ack_received(msg: Dictionary)
signal table_invited_received(msg: Dictionary)
signal table_list_received(msg: Dictionary)

const STATE_OFFLINE: String = "offline"
const STATE_MATCHING: String = "matching"
const STATE_CONNECTING: String = "connecting"
const STATE_HANDSHAKING: String = "handshaking"
const STATE_CONNECTED: String = "connected"
const STATE_RECONNECTING: String = "reconnecting"

const OFFLINE_DISPLAY_LABEL: String = "单人漫步"
const PING_REQUEST_FRAME: String = "{\"t\":\"ping\"}"
const PING_INTERVAL_SEC: float = 20.0
const GRACE_RECONNECT_WINDOW_MS: int = 50000
const RECONNECT_BACKOFF_STEPS: Array[float] = [1.0, 2.0, 4.0, 8.0]
const MAX_BLOB_BYTES: int = 24576
const MAX_BLUEPRINT_BLOB_BYTES: int = 8192
const MAX_JSON_API_BYTES: int = 65536
const MAX_BLOB_LRU: int = 128
const HTTP_TIMEOUT_SEC: float = 15.0
const WS_CONNECT_TIMEOUT_MS: int = 15000
const WS_HANDSHAKE_TIMEOUT_MS: int = 12000
const WS_BUFFER_BYTES: int = 1048576
const MAX_CONCURRENT_BLOB_PUTS := 4
const MISSING_PAGE_SIZE := 60 # POST body < 4096 bytes
const BLOB_UPLOAD_TIMEOUT_MS := 45000
const MAX_CONCURRENT_BLOB_GETS: int = 4
const DEFAULT_ROOM_CAP: int = 24
const DEFAULT_ROOM_SOFT_CAP: int = 18
const MIN_ROOM_CAP: int = 2
const MAX_ROOM_CAP: int = 99
const DEFAULT_DESKTOP_HARBOR_URL: String = "https://maivalley-harbor-worker.ichar.workers.dev"

var server_base_url: String = "" # Injectable default / test URL (priority #5 after CLI, env & Web bridges)
var cli_args_override: PackedStringArray = PackedStringArray()
var web_config_override: Dictionary = {} # Test-injectable Web bridge ({search, query_harbor_url, harborUrl, config, page_protocol})
var last_mixed_content_warning: String = ""
var harbor_identity: IsleHarborIdentityScript = null
var harbor_excursion: Variant = null

var net_state: String = STATE_OFFLINE
var active_base_url: String = ""
var current_mode: String = "auto" # "auto" | "channel" | "passcode"
var current_room_id: String = ""
var gift_receipts_enabled := false
var current_ws_path: String = ""
var display_label: String = OFFLINE_DISPLAY_LABEL
var is_private_room: bool = false
var current_channel_id: int = 0
var current_passcode: String = ""
var room_cap: int = DEFAULT_ROOM_CAP
var room_soft_cap: int = DEFAULT_ROOM_SOFT_CAP
var last_resumed: bool = false
var offline_reason: String = ""
var last_disconnect_reason: String = ""
var last_channels: Array[Dictionary] = []

var last_sent_cx: float = 56.0
var last_sent_cz: float = 73.0
var last_sent_zone: String = "outdoors"
var live_profile_provider: Callable = Callable()
var record_sent_for_test: bool = false
var sent_frames_log: Array[Dictionary] = []
var mock_blob_put_handler: Callable = Callable() # Test hook: func(hash_hex: String, raw_bytes: PackedByteArray, done_cb: Callable) -> void

var _ws: WebSocketPeer = null
var _hello_sent: bool = false
var _intentional_close: bool = false
var _bye_acked_emitted: bool = false
var _session_epoch: int = 0
var _ping_acc: float = 0.0
var _closing_started_ms := 0
var _connect_started_ms: int = 0
var _handshake_started_ms: int = 0
var _grace_deadline_ms: int = 0
var _reconnect_attempt: int = 0
var _reconnect_wait_s: float = 0.0
var _pending_switch: Dictionary = {} # {mode, channel_id, passcode, profile_ctx}
var _bye_flush_timer: float = 0.0
var _self_profile_ctx: Dictionary = {}
var _self_paint_book: Dictionary = {}
var _last_hello_appearance_hash: String = ""
var _last_announced_appearance_hash: String = ""
var _last_uploaded_self_hash: String = ""

# Content-addressed blob cache (128-entry LRU) & dedup tracking
var _blob_cache: Dictionary = {} # hash -> Dictionary
var _blob_lru: Array[String] = [] # oldest .. newest
var _uploaded_hashes: Dictionary = {} # "base_url|hash" -> true
var _inflight_blob_put_callbacks: Dictionary = {} # "base_url|hash" -> Array[Callable] (each accepts (ok: bool, reason: String))
var _pending_blob_puts: Array[Dictionary] = []
var _active_blob_puts := 0
var _pumping_blob_puts := false
var _put_resume_ms := 0
var _snapshot_upload := {}
var _inflight_blob_gets: Dictionary = {} # hash -> true
var _pending_blob_get_queue: Array[String] = []
var _active_http_nodes: Array[HTTPRequest] = []


func setup(p_identity: IsleHarborIdentityScript, p_excursion: Variant = null, p_cli_args: PackedStringArray = PackedStringArray()) -> void:
	harbor_identity = p_identity
	harbor_excursion = p_excursion
	if not p_cli_args.is_empty():
		cli_args_override = p_cli_args.duplicate()


static func normalize_zone(raw_zone: String) -> String:
	var zone := raw_zone.strip_edges().to_lower()
	if zone in ["cafe", "cafe_shop", "cabin:main", "cabin:left", "cabin:right", "cabin:clothes", "cabin:upstairs", "home:main", "home:back", "home:left", "home:right", "home:upstairs", "home:basement"]:
		return zone
	return "outdoors"


static func is_valid_sha256_hex(h: String) -> bool:
	if h.length() != 64:
		return false
	for i in range(64):
		var c := h.unicode_at(i)
		var is_d := (c >= 48 and c <= 57)
		var is_h := (c >= 97 and c <= 102)
		if not (is_d or is_h):
			return false
	return true


static func _is_valid_port_str(port_str: String) -> bool:
	if port_str.is_empty() or port_str.length() > 5 or port_str.begins_with("0"):
		return false
	for i in range(port_str.length()):
		var c := port_str.unicode_at(i)
		if c < 48 or c > 57:
			return false
	var port_num := int(port_str)
	return port_num >= 1 and port_num <= 65535


static func _is_valid_ipv6_literal(inner: String) -> bool:
	if inner.length() < 2 or inner.find(":") < 0 or inner.find(":::") >= 0:
		return false
	if (inner.begins_with(":") and not inner.begins_with("::")) or (inner.ends_with(":") and not inner.ends_with("::")):
		return false
	var double_colon_count := 0
	var pos := inner.find("::")
	while pos >= 0:
		double_colon_count += 1
		if double_colon_count > 1:
			return false
		pos = inner.find("::", pos + 2)
	for i in range(inner.length()):
		var c := inner.unicode_at(i)
		var is_hex := (c >= 48 and c <= 57) or (c >= 65 and c <= 70) or (c >= 97 and c <= 102)
		if not (is_hex or c == 58 or c == 46): # ':' or '.'
			return false
	return true


static func _is_valid_host_or_ipv4(host: String) -> bool:
	if host.is_empty() or host.length() > 253:
		return false
	if host.begins_with(".") or host.ends_with(".") or host.begins_with("-") or host.ends_with("-") or host.find("..") >= 0:
		return false
	var labels := host.split(".", true)
	var all_numeric := true
	for lbl in labels:
		if lbl.is_empty() or lbl.begins_with("-") or lbl.ends_with("-"):
			return false
		var lbl_digits := true
		for i in range(lbl.length()):
			var c := lbl.unicode_at(i)
			var is_d := (c >= 48 and c <= 57)
			var is_a := (c >= 65 and c <= 90) or (c >= 97 and c <= 122)
			if not (is_d or is_a or c == 45):
				return false
			if not is_d:
				lbl_digits = false
		if not lbl_digits:
			all_numeric = false
	if all_numeric:
		if labels.size() != 4:
			return false
		for oct in labels:
			if oct.length() > 3 or (oct.length() > 1 and oct.begins_with("0")) or int(oct) > 255:
				return false
	return true


static func _hex_val(c: int) -> int:
	if c >= 48 and c <= 57:
		return c - 48
	if c >= 65 and c <= 70:
		return 10 + (c - 65)
	if c >= 97 and c <= 102:
		return 10 + (c - 97)
	return -1


static func _percent_decode_ascii(seg: String) -> String:
	var out := ""
	var i := 0
	var n := seg.length()
	while i < n:
		var ch := seg.unicode_at(i)
		if ch == 37 and i + 2 < n: # '%'
			var hi := _hex_val(seg.unicode_at(i + 1))
			var lo := _hex_val(seg.unicode_at(i + 2))
			if hi >= 0 and lo >= 0:
				var byte_v := (hi << 4) | lo
				out += char(byte_v)
				i += 3
				continue
		out += seg.substr(i, 1)
		i += 1
	return out


static func normalize_base_url(raw_url: String) -> String:
	# Reject non-whitespace control characters even at string boundaries before strip_edges() can trim them.
	for i in range(raw_url.length()):
		var rc := raw_url.unicode_at(i)
		if (rc < 32 and rc != 9 and rc != 10 and rc != 13) or rc == 127:
			return ""
	var s := raw_url.strip_edges()
	if s.is_empty():
		return ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		if c <= 32 or c == 127:
			return ""
		if c == 63 or c == 35 or c == 92 or c == 64: # '?', '#', '\\', '@'
			return ""
	var scheme := ""
	var rest := ""
	if s.begins_with("http://"):
		scheme = "http://"
		rest = s.substr("http://".length())
	elif s.begins_with("https://"):
		scheme = "https://"
		rest = s.substr("https://".length())
	else:
		return ""
	if rest.is_empty() or rest.begins_with("/"):
		return ""
	var slash_pos := rest.find("/")
	var authority := rest.substr(0, slash_pos) if slash_pos >= 0 else rest
	var path := rest.substr(slash_pos) if slash_pos >= 0 else ""
	if authority.is_empty():
		return ""
	if authority.begins_with("["):
		var rb := authority.find("]")
		if rb <= 1:
			return ""
		var inner_v6 := authority.substr(1, rb - 1)
		if not _is_valid_ipv6_literal(inner_v6):
			return ""
		var tail := authority.substr(rb + 1)
		if not tail.is_empty():
			if not tail.begins_with(":"):
				return ""
			if not _is_valid_port_str(tail.substr(1)):
				return ""
	else:
		if authority.find("[") >= 0 or authority.find("]") >= 0:
			return ""
		var colon := authority.find(":")
		var host := authority
		if colon >= 0:
			if authority.find(":", colon + 1) >= 0:
				return ""
			host = authority.substr(0, colon)
			var port_s := authority.substr(colon + 1)
			if not _is_valid_port_str(port_s):
				return ""
		if not _is_valid_host_or_ipv4(host):
			return ""
	while path.ends_with("/"):
		path = path.substr(0, path.length() - 1)
	if not path.is_empty():
		var segs := path.substr(1).split("/", true)
		for seg in segs:
			if seg.is_empty() or seg == "..":
				return ""
			var dec := _percent_decode_ascii(seg)
			if dec == ".." or dec.find("/") >= 0 or dec.find("\\") >= 0:
				return ""
	return scheme + authority + path


static func _parse_query_params(raw_search: String) -> Dictionary:
	var out: Dictionary = {}
	var s := raw_search.strip_edges()
	var hash_pos := s.find("#")
	if hash_pos >= 0:
		s = s.substr(0, hash_pos)
	if s.begins_with("?"):
		s = s.substr(1)
	if s.is_empty():
		return out
	for part in s.split("&", false):
		var eq := part.find("=")
		var raw_k := part.substr(0, eq) if eq >= 0 else part
		var raw_v := part.substr(eq + 1) if eq >= 0 else ""
		var k := raw_k.replace("+", " ").uri_decode().strip_edges().to_lower()
		if k.is_empty():
			continue
		var v := raw_v.replace("+", " ").uri_decode().strip_edges()
		if not out.has(k) or String(out[k]).is_empty():
			out[k] = v
	return out


static func _extract_url_host(norm_url: String) -> String:
	var s := norm_url.strip_edges()
	var rest := ""
	if s.begins_with("https://"):
		rest = s.substr("https://".length())
	elif s.begins_with("http://"):
		rest = s.substr("http://".length())
	else:
		return ""
	var end_pos := rest.length()
	for delim in ["/", "?", "#", "\\"]:
		var d_pos := rest.find(delim)
		if d_pos >= 0 and d_pos < end_pos:
			end_pos = d_pos
	var authority := rest.substr(0, end_pos)
	if authority.is_empty() or authority.find("@") >= 0:
		return ""
	if authority.begins_with("["):
		var rb := authority.find("]")
		return authority.substr(0, rb + 1).to_lower() if rb > 1 else ""
	var colon := authority.find(":")
	return (authority.substr(0, colon) if colon >= 0 else authority).to_lower()


static func _is_loopback_host(host: String) -> bool:
	var h := host.strip_edges().to_lower()
	return h in ["localhost", "127.0.0.1", "::1", "[::1]"]


func _read_web_runtime_hints() -> Dictionary:
	var hints := {"query_url": "", "config_url": "", "page_protocol": ""}
	if not web_config_override.is_empty():
		var ov := web_config_override
		hints["page_protocol"] = String(ov.get("page_protocol", ov.get("protocol", ""))).strip_edges().to_lower()
		var q_url := ""
		if ov.has("search"):
			var qp := _parse_query_params(String(ov.get("search", "")))
			q_url = String(qp.get("harbor_url", ""))
			if q_url.is_empty():
				q_url = String(qp.get("harbor", ""))
		if q_url.is_empty() and ov.get("query_params") is Dictionary:
			var qpd := ov["query_params"] as Dictionary
			q_url = String(qpd.get("harbor_url", qpd.get("harbor", "")))
		if q_url.is_empty():
			q_url = String(ov.get("query_harbor_url", ov.get("harbor_url", ov.get("harbor", ""))))
		hints["query_url"] = q_url

		var c_url := ""
		var cfg_v: Variant = ov.get("maivalley_config", ov.get("config", null))
		if cfg_v is Dictionary:
			var cfg_d := cfg_v as Dictionary
			c_url = String(cfg_d.get("harborUrl", cfg_d.get("harbor_url", "")))
		if c_url.is_empty():
			c_url = String(ov.get("config_harbor_url", ov.get("harborUrl", "")))
		hints["config_url"] = c_url
		return hints

	if not OS.has_feature("web"):
		return hints

	var raw_res: Variant = JavaScriptBridge.eval("""
		(function(){
			try {
				var sp = new URLSearchParams((window.location && window.location.search) ? window.location.search : '');
				var q = sp.get('harbor_url') || sp.get('harbor') || '';
				var cfg = (window.MAIVALLEY_CONFIG && typeof window.MAIVALLEY_CONFIG === 'object') ? window.MAIVALLEY_CONFIG : {};
				var c = (typeof cfg.harborUrl === 'string') ? cfg.harborUrl : ((typeof cfg.harbor_url === 'string') ? cfg.harbor_url : '');
				var proto = (window.location && window.location.protocol) ? String(window.location.protocol) : '';
				return JSON.stringify({ q: q, c: c, proto: proto });
			} catch (_e) {
				return '{}';
			}
		})();
	""", true)
	if raw_res is String and not (raw_res as String).is_empty():
		var parsed: Variant = JSON.parse_string(raw_res as String)
		if parsed is Dictionary:
			var pd := parsed as Dictionary
			hints["query_url"] = String(pd.get("q", ""))
			hints["config_url"] = String(pd.get("c", ""))
			hints["page_protocol"] = String(pd.get("proto", "")).strip_edges().to_lower()
	return hints


func _warn_if_mixed_content(resolved_url: String, page_protocol: String) -> void:
	last_mixed_content_warning = ""
	if resolved_url.is_empty():
		return
	if page_protocol == "https:" and resolved_url.begins_with("http://"):
		var host := _extract_url_host(resolved_url)
		if not _is_loopback_host(host):
			last_mixed_content_warning = "IsleHarborNetClient: HTTPS page uses non-loopback HTTP Harbor URL (%s); browser mixed-content policy may block connections." % resolved_url
			push_warning(last_mixed_content_warning)


static func http_to_ws_base(http_base: String) -> String:
	if http_base.begins_with("https://"):
		return "wss://" + http_base.substr("https://".length())
	if http_base.begins_with("http://"):
		return "ws://" + http_base.substr("http://".length())
	return ""


static func parse_room_meta(room_id: String) -> Dictionary:
	var rid := room_id.strip_edges()
	if rid.begins_with("home-") and rid.length() in range(11,14):
		return {"room_id":rid,"is_private":true,"passcode":rid.substr(5),"channel_id":0,"display_label":"家园 " + rid.substr(5)}
	if rid.begins_with("pub-"):
		var ch_s := rid.substr(4)
		if ch_s.is_valid_int():
			var ch := int(ch_s)
			if ch >= 1 and ch <= 99:
				return {
					"room_id": "pub-%d" % ch,
					"display_label": "公共 %d 线" % ch,
					"is_private": false,
					"channel_id": ch,
					"passcode": "",
				}
	elif rid.begins_with("code-"):
		var code := rid.substr(5).strip_edges().to_upper()
		if code.length() >= 3 and code.length() <= 20:
			return {
				"room_id": "code-%s" % code,
				"display_label": "暗号 %s" % code,
				"is_private": true,
				"channel_id": 0,
				"passcode": code,
			}
	return {}


static func should_use_default_desktop_url(
		boot_args: PackedStringArray = PackedStringArray(),
		is_web: bool = OS.has_feature("web"),
		display_name: String = DisplayServer.get_name(),
		engine_args: PackedStringArray = OS.get_cmdline_args(),
		user_args: PackedStringArray = OS.get_cmdline_user_args()
) -> bool:
	## Enables the built-in public Harbor URL on normal desktop GUI launches while keeping
	## Web builds (driven by MAIVALLEY_CONFIG / query params), headless/script checks, and
	## explicit `--harbor-offline` launches cleanly isolated.
	if is_web or display_name == "headless":
		return false
	for ea in engine_args:
		var s := String(ea).strip_edges()
		if s == "-s" or s == "--script" or s.begins_with("--script=") or s == "--harbor-offline":
			return false
	for a in boot_args:
		if String(a).strip_edges() == "--harbor-offline":
			return false
	for ua in user_args:
		if String(ua).strip_edges() == "--harbor-offline":
			return false
	return true


func resolve_server_base_url(extra_args: PackedStringArray = PackedStringArray()) -> String:
	## Resolution priority:
	##   1) CLI `--harbor-url=`
	##   2) Env `MAIVALLEY_HARBOR_URL`
	##   3) Web URL query `?harbor_url=` (or `?harbor=`)
	##   4) Web `window.MAIVALLEY_CONFIG.harborUrl`
	##   5) `server_base_url` property
	##   6) `""` (graceful offline solo stroll)
	var web_hints := _read_web_runtime_hints()
	var page_proto := String(web_hints.get("page_protocol", ""))
	var resolved := ""

	var arg_sources: Array[PackedStringArray] = [
		extra_args,
		cli_args_override,
		OS.get_cmdline_user_args(),
		OS.get_cmdline_args(),
	]
	for src in arg_sources:
		for raw_a in src:
			var a := String(raw_a).strip_edges()
			if a.begins_with("--harbor-url="):
				var norm := normalize_base_url(a.substr("--harbor-url=".length()))
				if not norm.is_empty():
					resolved = norm
					break
		if not resolved.is_empty():
			break

	if resolved.is_empty():
		resolved = normalize_base_url(OS.get_environment("MAIVALLEY_HARBOR_URL"))
	if resolved.is_empty():
		resolved = normalize_base_url(String(web_hints.get("query_url", "")))
	if resolved.is_empty():
		resolved = normalize_base_url(String(web_hints.get("config_url", "")))
	if resolved.is_empty():
		resolved = normalize_base_url(server_base_url)

	_warn_if_mixed_content(resolved, page_proto)
	return resolved


func is_connected_online() -> bool:
	return net_state == STATE_CONNECTED and _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func is_offline_stroll() -> bool:
	return net_state == STATE_OFFLINE


func _update_room_capacity(raw_cap: Variant, raw_soft_cap: Variant = null) -> void:
	var next_cap := room_cap
	if raw_cap is int or raw_cap is float:
		next_cap = clampi(int(raw_cap), MIN_ROOM_CAP, MAX_ROOM_CAP)
	var next_soft := room_soft_cap
	if raw_soft_cap is int or raw_soft_cap is float:
		next_soft = clampi(int(raw_soft_cap), 1, next_cap)
	else:
		next_soft = clampi(next_soft, 1, next_cap)
	var changed := (next_cap != room_cap) or (next_soft != room_soft_cap)
	room_cap = next_cap
	room_soft_cap = next_soft
	if changed:
		room_capacity_changed.emit(room_cap, room_soft_cap)


func _reset_room_capacity() -> void:
	var changed := (room_cap != DEFAULT_ROOM_CAP) or (room_soft_cap != DEFAULT_ROOM_SOFT_CAP)
	room_cap = DEFAULT_ROOM_CAP
	room_soft_cap = DEFAULT_ROOM_SOFT_CAP
	if changed:
		room_capacity_changed.emit(room_cap, room_soft_cap)


func get_status_snapshot() -> Dictionary:
	return {
		"state": net_state,
		"connected": is_connected_online(),
		"mode": current_mode,
		"room_id": current_room_id,
		"display_label": display_label,
		"is_private": is_private_room,
		"channel_id": current_channel_id,
		"passcode": current_passcode,
		"room_cap": room_cap,
		"room_soft_cap": room_soft_cap,
		"resumed": last_resumed,
		"offline_reason": offline_reason,
		"base_url_configured": not active_base_url.is_empty(),
	}


func get_cached_blob(blob_hash: String) -> Dictionary:
	if _blob_cache.has(blob_hash):
		_touch_blob_lru(blob_hash)
		return (_blob_cache[blob_hash] as Dictionary).duplicate(true)
	return {}


func has_cached_blob(blob_hash: String) -> bool:
	return _blob_cache.has(blob_hash)


func inject_blob_for_test(blob_hash: String, data: Dictionary) -> void:
	if is_valid_sha256_hex(blob_hash):
		_store_blob_lru(blob_hash, data)


func _blob_upload_key(blob_hash: String) -> String:
	var base := active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	return "%s|%s" % [base, blob_hash.strip_edges().to_lower()]


func is_blob_upload_confirmed(blob_hash: String) -> bool:
	var h := blob_hash.strip_edges().to_lower()
	if not is_valid_sha256_hex(h):
		return false
	return _uploaded_hashes.has(_blob_upload_key(h))


func mark_blob_uploaded_for_test(blob_hash: String) -> void:
	var h := blob_hash.strip_edges().to_lower()
	if is_valid_sha256_hex(h):
		_remember_upload(_blob_upload_key(h))


func _remember_upload(key: String) -> void:
	_uploaded_hashes.erase(key)
	_uploaded_hashes[key] = true
	if _uploaded_hashes.size() > MAX_BLOB_LRU:
		_uploaded_hashes.erase(_uploaded_hashes.keys()[0])


func _serialize_blob_matching_hash(expected_hash: String, payload: Variant, max_bytes: int = MAX_BLOB_BYTES) -> Dictionary:
	var h := expected_hash.strip_edges().to_lower()
	if not is_valid_sha256_hex(h):
		return {"ok": false, "reason": "invalid_hash"}
	var raw_bytes := PackedByteArray()
	if payload is PackedByteArray:
		raw_bytes = payload as PackedByteArray
	elif payload is Dictionary:
		# Primary: canonical sorted-key JSON matching IsleTabletopSchema.compute_hash / blobs.ts!
		var canon_bytes := IsleSaveScript._canonical_str(payload).to_utf8_buffer()
		if IsleHarborIdentityScript.sha256_bytes(canon_bytes).hex_encode() == h:
			raw_bytes = canon_bytes
		else:
			var std_bytes := JSON.stringify(payload).to_utf8_buffer()
			if IsleHarborIdentityScript.sha256_bytes(std_bytes).hex_encode() == h:
				raw_bytes = std_bytes
			else:
				return {"ok": false, "reason": "hash_mismatch"}
	else:
		return {"ok": false, "reason": "invalid_blob_payload"}
	if raw_bytes.is_empty():
		return {"ok": false, "reason": "empty_blob"}
	if raw_bytes.size() > max_bytes:
		return {"ok": false, "reason": "blob_too_large", "bytes": raw_bytes.size(), "max_bytes": max_bytes}
	if IsleHarborIdentityScript.sha256_bytes(raw_bytes).hex_encode() != h:
		return {"ok": false, "reason": "hash_mismatch"}
	return {"ok": true, "hash": h, "bytes": raw_bytes}


func upload_snapshot(blobs: Dictionary, deadline_ms: int, callback: Callable) -> void:
	if not _snapshot_upload.is_empty():
		callback.call({"ok":false,"reason":"snapshot_busy"})
		return
	var base := resolve_server_base_url() if net_state == STATE_OFFLINE else active_base_url
	if base.is_empty() or not is_inside_tree():
		callback.call({"ok":false,"reason":"offline"})
		return
	_snapshot_upload = {"base":base,"blobs":blobs,"keys":blobs.keys(),"next":0,"checking":true,
		"missing":{},"deadline":deadline_ms,"callback":callback,"confirmed":0}
	_check_snapshot_page()


func _check_snapshot_page() -> void:
	var batch := _snapshot_upload
	if Time.get_ticks_msec() >= batch.deadline:
		_finish_snapshot_upload({"ok":false,"reason":"upload_timeout"})
		return
	if batch.next == batch.keys.size():
		batch.checking = false
		ensure_blobs_uploaded(batch.missing, _finish_snapshot_upload, batch.base)
		return
	var page: Array = batch.keys.slice(batch.next, batch.next + MISSING_PAGE_SIZE)
	batch.next += page.size()
	_request_missing_blobs(batch.base, page, func(response: Dictionary):
		if not response.ok:
			_finish_snapshot_upload(response)
			return
		for h in response.missing:
			if not h is String or not page.has(h) or batch.missing.has(h):
				_finish_snapshot_upload({"ok":false,"reason":"invalid_missing_set"})
				return
			batch.missing[h] = batch.blobs[h]
		for h in page:
			var key := "%s|%s" % [batch.base,h]
			if batch.missing.has(h):
				_uploaded_hashes.erase(key)
			else:
				_remember_upload(key)
				batch.confirmed += 1
		_check_snapshot_page())


static func _missing_blob_response(result: int, code: int, body: PackedByteArray) -> Dictionary:
	if result == HTTPRequest.RESULT_SUCCESS and code in [404,405]:
		return {"ok":false,"reason":"missing_snapshot_api","status":code}
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return {"ok":false,"reason":"probe_http_%d_net_%d" % [code,result]}
	var response = JSON.parse_string(body.get_string_from_utf8())
	if not response is Dictionary or response.get("ok") != true or not response.get("missing") is Array:
		return {"ok":false,"reason":"invalid_missing_response"}
	return response


func _request_missing_blobs(base: String, page: Array, done: Callable) -> void:
	var epoch := _session_epoch
	var req := _spawn_http_request()
	req.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray):
		_release_http_request(req)
		if epoch != _session_epoch:
			return
		done.call(_missing_blob_response(result,code,body)))
	var headers := PackedStringArray(["Content-Type: application/json; charset=utf-8"])
	var err := req.request(base + "/blobs/missing",headers,HTTPClient.METHOD_POST,JSON.stringify({"hashes":page}))
	if err != OK:
		_release_http_request(req)
		done.call({"ok":false,"reason":"probe_request_failed"})


func _finish_snapshot_upload(result: Dictionary) -> void:
	var batch := _snapshot_upload
	_snapshot_upload = {}
	if not result.ok:
		push_warning("home_snapshot upload failed reason=%s status=%s checked=%s confirmed=%s total=%s" % [
			result.reason,result.get("status","-"),batch.next,batch.confirmed,batch.keys.size()])
	batch.callback.call(result)


func snapshot_upload_progress() -> String:
	if _snapshot_upload.is_empty():
		return ""
	var batch := _snapshot_upload
	var now := Time.get_ticks_msec()
	var remaining := ceili(maxi(0,batch.deadline-now)/1000.0)
	var phase := "核对分片" if batch.checking else "上传 %d/%d" % [batch.confirmed,batch.keys.size()]
	if not batch.checking and _put_resume_ms > now:
		phase = "等待配额 %d秒" % ceili((_put_resume_ms-now)/1000.0)
	return "%s · 剩%d秒" % [phase,remaining]


func ensure_blobs_uploaded(blobs: Dictionary, callback: Callable = Callable(), base: String = "") -> Dictionary:
	## Confirmed-upload gate (Advisor Blocker #6):
	## Guarantees every PUT /blob/:hash returns real HTTP 200 (or is already confirmed cached)
	## BEFORE invoking `callback(result_dict)` to proceed with `table_open` or `item_drop`!
	if blobs.is_empty():
		var empty_r := {"ok": true, "uploaded": [], "failed": [], "reason": ""}
		if callback.is_valid():
			callback.call(empty_r)
		return empty_r

	if base.is_empty():
		base = active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	var can_network := (not base.is_empty() and is_inside_tree()) or mock_blob_put_handler.is_valid()
	var to_upload: Array[Dictionary] = []
	var already_ok: Array[String] = []

	for hk in blobs.keys():
		var h := String(hk).strip_edges().to_lower()
		var payload: Variant = blobs[hk]
		var ser := _serialize_blob_matching_hash(h, payload, MAX_BLOB_BYTES)
		if not bool(ser.get("ok", false)):
			var err_r := {"ok": false, "uploaded": already_ok, "failed": [h], "reason": String(ser.get("reason", "invalid_blob"))}
			if callback.is_valid():
				callback.call(err_r)
			return err_r
		if payload is Dictionary:
			_store_blob_lru(h, payload as Dictionary)
		var dedup_key := "%s|%s" % [base, h]
		if _uploaded_hashes.has(dedup_key):
			already_ok.append(h)
		else:
			to_upload.append({"hash": h, "bytes": ser["bytes"] as PackedByteArray, "dedup_key": dedup_key})

	if to_upload.is_empty():
		var fast_r := {"ok": true, "uploaded": already_ok, "failed": [], "reason": "", "all_cached": true}
		if callback.is_valid():
			callback.call(fast_r)
		return fast_r

	if not can_network:
		var fail_hashes: Array[String] = []
		for item in to_upload:
			fail_hashes.append(String(item["hash"]))
		var off_r := {"ok": false, "uploaded": already_ok, "failed": fail_hashes, "reason": "offline"}
		if callback.is_valid():
			callback.call(off_r)
		return off_r

	var state := {
		"remaining": to_upload.size(),
		"uploaded": already_ok.duplicate(),
		"failed": [],
		"first_reason": "",
		"done": false,
	}
	var epoch := _session_epoch
	for item2 in to_upload:
		var h2 := String(item2["hash"])
		var b2 := item2["bytes"] as PackedByteArray
		var dk2 := String(item2["dedup_key"])
		_put_blob_bytes_async(base, h2, b2, dk2, func(ok_u: bool, rsn_u: String) -> void:
			if bool(state["done"]) or epoch != _session_epoch:
				return
			if ok_u:
				(state["uploaded"] as Array).append(h2)
			else:
				(state["failed"] as Array).append(h2)
				if String(state["first_reason"]).is_empty():
					state["first_reason"] = rsn_u
			state["remaining"] = int(state["remaining"]) - 1
			if int(state["remaining"]) <= 0:
				state["done"] = true
				var failed_arr: Array = state["failed"] as Array
				var final_r := {
					"ok": failed_arr.is_empty(),
					"uploaded": (state["uploaded"] as Array).duplicate(),
					"failed": failed_arr.duplicate(),
					"reason": String(state["first_reason"]),
				}
				if callback.is_valid():
					callback.call(final_r)
		)
	return {"ok": true, "pending": true, "pending_count": to_upload.size()}


func _touch_blob_lru(blob_hash: String) -> void:
	var idx := _blob_lru.find(blob_hash)
	if idx >= 0:
		_blob_lru.remove_at(idx)
	_blob_lru.append(blob_hash)


func _store_blob_lru(blob_hash: String, data: Dictionary) -> void:
	_blob_cache[blob_hash] = data.duplicate(true)
	_touch_blob_lru(blob_hash)
	while _blob_lru.size() > MAX_BLOB_LRU:
		var evict_h: String = String(_blob_lru.pop_front())
		_blob_cache.erase(evict_h)


func compute_blob_hash_and_bytes(payload: Dictionary, max_bytes: int = MAX_BLOB_BYTES) -> Dictionary:
	var json_str := JSON.stringify(payload)
	var raw_bytes := json_str.to_utf8_buffer()
	if raw_bytes.is_empty():
		return {"ok": false, "reason": "empty_blob"}
	if raw_bytes.size() > max_bytes:
		return {"ok": false, "reason": "blob_too_large", "bytes": raw_bytes.size(), "max_bytes": max_bytes}
	var hash_hex := IsleHarborIdentityScript.sha256_bytes(raw_bytes).hex_encode()
	return {
		"ok": true,
		"hash": hash_hex,
		"bytes": raw_bytes,
		"byte_len": raw_bytes.size(),
	}


func upload_blob_dict(payload: Dictionary, max_bytes: int = MAX_BLOB_BYTES) -> Dictionary:
	var pack := compute_blob_hash_and_bytes(payload, max_bytes)
	if not bool(pack.get("ok", false)):
		return pack
	var hash_hex := String(pack["hash"])
	var raw_bytes := pack["bytes"] as PackedByteArray
	_store_blob_lru(hash_hex, payload)
	var base := active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	if base.is_empty() or not is_inside_tree():
		return {"ok": true, "hash": hash_hex, "bytes": raw_bytes.size(), "uploaded": false, "offline": true}
	var dedup_key := "%s|%s" % [base, hash_hex]
	if _uploaded_hashes.has(dedup_key):
		return {"ok": true, "hash": hash_hex, "bytes": raw_bytes.size(), "uploaded": true, "cached": true}
	_put_blob_bytes_async(base, hash_hex, raw_bytes, dedup_key)
	return {"ok": true, "hash": hash_hex, "bytes": raw_bytes.size(), "uploaded": true, "cached": false}


func fetch_blob(blob_hash: String) -> void:
	var h := blob_hash.strip_edges().to_lower()
	if not is_valid_sha256_hex(h):
		blob_failed.emit(h, "invalid_hash")
		return
	if _blob_cache.has(h):
		_touch_blob_lru(h)
		var cached := (_blob_cache[h] as Dictionary).duplicate(true)
		call_deferred("_emit_blob_ready_deferred", h, cached, _session_epoch)
		return
	var base := active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	if base.is_empty() or not is_inside_tree():
		blob_failed.emit(h, "offline")
		return
	if _inflight_blob_gets.has(h) or _pending_blob_get_queue.has(h):
		return
	_pending_blob_get_queue.append(h)
	_pump_blob_get_queue()


func _emit_blob_ready_deferred(blob_hash: String, data: Dictionary, epoch: int) -> void:
	if epoch != _session_epoch:
		return
	blob_ready.emit(blob_hash, data)


func _pump_blob_get_queue() -> void:
	var base := active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	if base.is_empty() or not is_inside_tree():
		_pending_blob_get_queue.clear()
		return
	while _inflight_blob_gets.size() < MAX_CONCURRENT_BLOB_GETS and not _pending_blob_get_queue.is_empty():
		var h: String = String(_pending_blob_get_queue.pop_front())
		if _blob_cache.has(h):
			_touch_blob_lru(h)
			blob_ready.emit(h, (_blob_cache[h] as Dictionary).duplicate(true))
			continue
		if _inflight_blob_gets.has(h):
			continue
		_inflight_blob_gets[h] = true
		_start_blob_get(base, h, _session_epoch)


func _spawn_http_request(body_limit: int = MAX_JSON_API_BYTES) -> HTTPRequest:
	var req := HTTPRequest.new()
	req.timeout = HTTP_TIMEOUT_SEC
	req.use_threads = false
	req.body_size_limit = body_limit
	add_child(req)
	_active_http_nodes.append(req)
	return req


func _release_http_request(req: HTTPRequest) -> void:
	_active_http_nodes.erase(req)
	if is_instance_valid(req):
		req.queue_free()


func _cancel_all_http_requests() -> void:
	var copy_reqs := _active_http_nodes.duplicate()
	_active_http_nodes.clear()
	for req in copy_reqs:
		if req != null and is_instance_valid(req):
			req.cancel_request()
			req.queue_free()
	_inflight_blob_gets.clear()
	_pending_blob_get_queue.clear()
	_inflight_blob_put_callbacks.clear()
	_pending_blob_puts.clear()
	_active_blob_puts = 0
	_put_resume_ms = 0
	_snapshot_upload = {}


func _exit_tree() -> void:
	_cancel_all_http_requests()
	_close_socket_immediately(false)


func _finish_blob_put(dedup_key: String, hash_hex: String, ok: bool, reason: String) -> void:
	var cbs: Array = _inflight_blob_put_callbacks.get(dedup_key, []) as Array
	_inflight_blob_put_callbacks.erase(dedup_key)
	if ok:
		_remember_upload(dedup_key)
		if not _snapshot_upload.is_empty() and _snapshot_upload.missing.has(hash_hex):
			_snapshot_upload.confirmed += 1
		if String(_self_profile_ctx.get("appearance_hash", "")) == hash_hex:
			_last_uploaded_self_hash = hash_hex
	blob_uploaded.emit(hash_hex, ok, reason)
	for cb_v in cbs:
		if cb_v is Callable and (cb_v as Callable).is_valid():
			var cb := cb_v as Callable
			if cb.get_argument_count() >= 2:
				cb.call(ok, reason)
			elif ok:
				cb.call()


func _put_blob_bytes_async(base: String, hash_hex: String, raw_bytes: PackedByteArray, dedup_key: String, on_uploaded: Callable = Callable()) -> void:
	if _uploaded_hashes.has(dedup_key):
		if on_uploaded.is_valid():
			if on_uploaded.get_argument_count() >= 2:
				on_uploaded.call(true, "")
			else:
				on_uploaded.call()
		return
	if _inflight_blob_put_callbacks.has(dedup_key):
		if on_uploaded.is_valid():
			(_inflight_blob_put_callbacks[dedup_key] as Array).append(on_uploaded)
		return
	var cb_list: Array = []
	if on_uploaded.is_valid():
		cb_list.append(on_uploaded)
	_inflight_blob_put_callbacks[dedup_key] = cb_list
	var deadline := Time.get_ticks_msec() + BLOB_UPLOAD_TIMEOUT_MS
	if not _snapshot_upload.is_empty() and _snapshot_upload.missing.has(hash_hex):
		deadline = _snapshot_upload.deadline
	_pending_blob_puts.append({"base":base,"hash":hash_hex,"bytes":raw_bytes,"key":dedup_key,"deadline":deadline})
	_pump_blob_puts()


func _pump_blob_puts() -> void:
	# A synchronous request error or test ACK may re-enter this pump.
	if _pumping_blob_puts:
		return
	_pumping_blob_puts = true
	while _active_blob_puts < MAX_CONCURRENT_BLOB_PUTS and not _pending_blob_puts.is_empty():
		var job := _pending_blob_puts[0]
		var now := Time.get_ticks_msec()
		if now >= job.deadline or _put_resume_ms >= job.deadline:
			_pending_blob_puts.pop_front()
			_finish_blob_put(job.key,job.hash,false,"quota_deadline" if _put_resume_ms >= job.deadline else "upload_timeout")
			continue
		if now < _put_resume_ms:
			break
		_active_blob_puts += 1
		_start_blob_put(_pending_blob_puts.pop_front())
	_pumping_blob_puts = false


func _on_blob_put(job: Dictionary, ok: bool, reason: String, retry_ms := 0) -> void:
	_active_blob_puts -= 1
	if not ok and reason == "http_429" and retry_ms > 0:
		var resume := Time.get_ticks_msec() + retry_ms
		if resume > _put_resume_ms:
			print_verbose("harbor blob quota retry_ms=%d pending=%d" % [retry_ms,_pending_blob_puts.size()+1])
			_put_resume_ms = resume
		_pending_blob_puts.push_front(job)
	else:
		_finish_blob_put(job.key,job.hash,ok,reason)
	_pump_blob_puts()


func _start_blob_put(job: Dictionary) -> void:
	var epoch := _session_epoch
	if mock_blob_put_handler.is_valid():
		mock_blob_put_handler.call(job.hash, job.bytes, func(ok_m: bool, rsn_m: String = "", retry_ms := 0) -> void:
			if epoch == _session_epoch:
				_on_blob_put(job,ok_m,rsn_m,retry_ms))
		return

	var req := _spawn_http_request(MAX_JSON_API_BYTES)
	req.timeout = minf(HTTP_TIMEOUT_SEC,maxi(1, job.deadline - Time.get_ticks_msec()) / 1000.0)
	var url := "%s/blob/%s" % [job.base, job.hash]
	req.request_completed.connect(func(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		_release_http_request(req)
		if epoch != _session_epoch:
			return
		var ok_http := result == HTTPRequest.RESULT_SUCCESS and response_code in [200,201]
		var rsn := "" if ok_http else ("http_%d" % response_code if result == HTTPRequest.RESULT_SUCCESS else "net_err_%d" % result)
		var retry_ms := 0
		if rsn == "http_429":
			var rate = JSON.parse_string(body.get_string_from_utf8())
			if rate is Dictionary and rate.get("error") == "blob_rate_limited":
				var delay = rate.get("retry_after_ms")
				if typeof(delay) in [TYPE_INT,TYPE_FLOAT] and delay > 0 and delay <= 2147483647:
					retry_ms = ceili(delay)
		_on_blob_put(job,ok_http,rsn,retry_ms))
	var headers := PackedStringArray(["Content-Type: application/json; charset=utf-8"])
	var err := req.request_raw(url, headers, HTTPClient.METHOD_PUT, job.bytes)
	if err != OK:
		_release_http_request(req)
		_on_blob_put(job,false,"request_failed")


func _ensure_self_appearance_uploaded(broadcast_when_ready: bool = true) -> void:
	var pb_dict := _self_paint_book
	if pb_dict.is_empty():
		var raw_pb: Variant = _self_profile_ctx.get("paint_book_dict", _self_profile_ctx.get("paint_book", null))
		if raw_pb is Dictionary and not (raw_pb as Dictionary).is_empty():
			pb_dict = (raw_pb as Dictionary).duplicate(true)
			_self_paint_book = pb_dict
	if pb_dict.is_empty():
		return
	var pack := compute_blob_hash_and_bytes(pb_dict, MAX_BLOB_BYTES)
	if not bool(pack.get("ok", false)):
		return
	var ahash := String(pack["hash"])
	var raw_bytes := pack["bytes"] as PackedByteArray
	_store_blob_lru(ahash, pb_dict)
	_self_profile_ctx["appearance_hash"] = ahash
	var base := active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	if base.is_empty() or not is_inside_tree():
		return
	var dedup_key := "%s|%s" % [base, ahash]
	if _uploaded_hashes.has(dedup_key):
		_last_uploaded_self_hash = ahash
		if broadcast_when_ready and (is_connected_online() or record_sent_for_test):
			if not is_connected_online() or _last_announced_appearance_hash != ahash:
				send_state({"appearance_hash": ahash})
		return
	var epoch := _session_epoch
	var on_done := Callable()
	if broadcast_when_ready:
		on_done = func() -> void:
			if epoch != _session_epoch:
				return
			if String(_self_profile_ctx.get("appearance_hash", "")) != ahash:
				return
			if is_connected_online() or record_sent_for_test:
				if not is_connected_online() or _last_announced_appearance_hash != ahash:
					send_state({"appearance_hash": ahash})
	_put_blob_bytes_async(base, ahash, raw_bytes, dedup_key, on_done)


func refresh_self_appearance(paint_book_dict: Dictionary) -> void:
	## Re-hashes & uploads Hero's VoxelPaintBook blob and broadcasts live `appearance_hash` to peers on Harbor.
	if paint_book_dict.is_empty():
		return
	var pack := compute_blob_hash_and_bytes(paint_book_dict, MAX_BLOB_BYTES)
	if not bool(pack.get("ok", false)):
		return
	var ahash := String(pack["hash"])
	var raw_bytes := pack["bytes"] as PackedByteArray
	_store_blob_lru(ahash, paint_book_dict)
	_self_paint_book = paint_book_dict.duplicate(true)
	_self_profile_ctx["appearance_hash"] = ahash
	_self_profile_ctx["paint_book"] = _self_paint_book.duplicate(true)
	_self_profile_ctx["paint_book_dict"] = _self_paint_book.duplicate(true)
	var base := active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	if not base.is_empty() and is_inside_tree():
		var dedup_key := "%s|%s" % [base, ahash]
		if _uploaded_hashes.has(dedup_key):
			_last_uploaded_self_hash = ahash
			if is_connected_online() or record_sent_for_test:
				send_state({"appearance_hash": ahash})
		else:
			var epoch := _session_epoch
			_put_blob_bytes_async(base, ahash, raw_bytes, dedup_key, func() -> void:
				if epoch != _session_epoch:
					return
				if String(_self_profile_ctx.get("appearance_hash", "")) != ahash:
					return
				if is_connected_online() or record_sent_for_test:
					if not is_connected_online() or _last_announced_appearance_hash != ahash:
						send_state({"appearance_hash": ahash})
			)
	elif record_sent_for_test and not is_connected_online():
		send_state({"appearance_hash": ahash})


func _start_blob_get(base: String, hash_hex: String, epoch: int) -> void:
	var req := _spawn_http_request(MAX_BLOB_BYTES)
	var url := "%s/blob/%s" % [base, hash_hex]
	req.request_completed.connect(func(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		_release_http_request(req)
		if epoch != _session_epoch:
			return
		_inflight_blob_gets.erase(hash_hex)
		if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
			blob_failed.emit(hash_hex, "http_%d" % response_code)
			_pump_blob_get_queue()
			return
		if body.is_empty() or body.size() > MAX_BLOB_BYTES:
			blob_failed.emit(hash_hex, "blob_size_invalid")
			_pump_blob_get_queue()
			return
		var actual_hash := IsleHarborIdentityScript.sha256_bytes(body).hex_encode()
		if actual_hash != hash_hex:
			blob_failed.emit(hash_hex, "hash_mismatch")
			_pump_blob_get_queue()
			return
		var text := body.get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(text)
		if not (parsed is Dictionary):
			blob_failed.emit(hash_hex, "invalid_json")
			_pump_blob_get_queue()
			return
		var dict_val := parsed as Dictionary
		_store_blob_lru(hash_hex, dict_val)
		blob_ready.emit(hash_hex, dict_val.duplicate(true))
		_pump_blob_get_queue()
	)
	var err := req.request(url, PackedStringArray(), HTTPClient.METHOD_GET)
	if err != OK:
		_release_http_request(req)
		if epoch == _session_epoch:
			_inflight_blob_gets.erase(hash_hex)
			blob_failed.emit(hash_hex, "request_failed")
			_pump_blob_get_queue()


func recover_home(room: String, probes: Array = []) -> bool:
	if net_state != STATE_OFFLINE or not room.begins_with("home-") or room.length() not in range(11,14):
		return false
	for c in room.substr(5):
		if not c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789":
			return false
	active_base_url = resolve_server_base_url()
	if active_base_url.is_empty() or not harbor_identity.has_identity():
		return false
	_session_epoch += 1
	current_room_id = room
	current_ws_path = "/ws/" + room
	_self_profile_ctx = {"recover_only":true,"home_probes":probes,"zone":"outdoors","cx":56,"cz":73}
	_self_paint_book.clear()
	last_disconnect_reason = ""
	_grace_deadline_ms = 0
	_open_websocket(_session_epoch)
	return true


func connect_harbor(profile_ctx: Dictionary, mode: String = "auto", channel_id: int = 0, passcode: String = "") -> Dictionary:
	## Starts matching & connecting to Harbor multiplayer, or gracefully enters offline solo stroll if unconfigured.
	_self_profile_ctx = profile_ctx.duplicate(true)
	_pending_switch.clear()
	_bye_flush_timer = 0.0
	_grace_deadline_ms = 0
	_reconnect_attempt = 0
	_reconnect_wait_s = 0.0
	offline_reason = ""
	last_disconnect_reason = ""
	current_mode = mode if mode in ["auto", "channel", "passcode", "home", "host_open"] else "auto"
	current_channel_id = channel_id
	current_passcode = passcode.strip_edges().to_upper()

	if harbor_identity != null and not harbor_identity.has_identity():
		harbor_identity.ensure_identity()

	_session_epoch += 1
	var epoch := _session_epoch
	_cancel_all_http_requests()
	_close_socket_immediately(false)

	active_base_url = resolve_server_base_url()
	if active_base_url.is_empty():
		_enter_offline("no_server_configured")
		return {"ok": true, "offline": true, "reason": "no_server_configured"}

	# Upload Hero VoxelPaintBook blob if provided and <= 24 KB (bound to new _session_epoch!)
	_self_paint_book.clear()
	_last_hello_appearance_hash = ""
	_last_announced_appearance_hash = ""
	var raw_init_pb: Variant = _self_profile_ctx.get("paint_book_dict", _self_profile_ctx.get("paint_book", null))
	if raw_init_pb is Dictionary and not (raw_init_pb as Dictionary).is_empty():
		_self_paint_book = (raw_init_pb as Dictionary).duplicate(true)
		_self_profile_ctx["paint_book"] = _self_paint_book.duplicate(true)
		_self_profile_ctx["paint_book_dict"] = _self_paint_book.duplicate(true)
		var up_r := upload_blob_dict(_self_paint_book, MAX_BLOB_BYTES)
		if bool(up_r.get("ok", false)):
			var init_ah := String(up_r.get("hash", ""))
			_self_profile_ctx["appearance_hash"] = init_ah
			if bool(up_r.get("cached", false)):
				_last_uploaded_self_hash = init_ah

	_set_state(STATE_MATCHING, "匹配航线中")
	_start_match_request(epoch, current_mode, current_channel_id, current_passcode)
	return {"ok": true, "offline": false, "base_url": active_base_url}


func switch_room(mode: String, channel_id: int = 0, passcode: String = "", profile_ctx: Dictionary = {}) -> Dictionary:
	## Cleanly sends `bye` to current room and awaits `bye_ack` (<= 0.6s fallback) BEFORE joining target room!
	var next_ctx := profile_ctx.duplicate(true) if not profile_ctx.is_empty() else _self_profile_ctx.duplicate(true)
	if is_connected_online():
		_pending_switch = {
			"mode": mode,
			"channel_id": channel_id,
			"passcode": passcode,
			"profile_ctx": next_ctx,
		}
		_intentional_close = true
		send_bye()
		_bye_flush_timer = 0.60
		return {"ok": true, "switching": true}
	return connect_harbor(next_ctx, mode, channel_id, passcode)


func finish_room_after_gifts() -> void:
	if gift_receipts_enabled and is_connected_online() and send_bye():
		_pending_switch.clear()
		_bye_flush_timer = 0.60
		_ws.poll()
	else:
		leave_room_gracefully()


func leave_room_gracefully() -> void:
	## Called on Return Home & shutdown/slot-switch: sends `bye` and flushes outbound WS frame immediately (0 ghost slot!).
	_pending_switch.clear()
	_bye_flush_timer = 0.0
	_session_epoch += 1
	_grace_deadline_ms = 0
	_reconnect_attempt = 0
	_reconnect_wait_s = 0.0
	last_disconnect_reason = ""
	_intentional_close = true
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		send_bye()
		_ws.poll()
		_ws.close(1000, "bye")
		_ws.poll()
		_ws = null
		_hello_sent = false
	_cancel_all_http_requests()
	_close_socket_immediately(false)
	current_room_id = ""
	current_ws_path = ""
	current_channel_id = 0
	current_passcode = ""
	is_private_room = false
	last_resumed = false
	last_sent_zone = "outdoors"
	_last_hello_appearance_hash = ""
	_last_announced_appearance_hash = ""
	_reset_room_capacity()
	_set_state(STATE_OFFLINE, OFFLINE_DISPLAY_LABEL)


func request_channels() -> void:
	var base := active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	if base.is_empty() or not is_inside_tree():
		last_channels.clear()
		channels_loaded.emit([])
		return
	var epoch := _session_epoch
	var req := _spawn_http_request()
	var url := "%s/channels" % base
	req.request_completed.connect(func(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		_release_http_request(req)
		if epoch != _session_epoch:
			return
		if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
			channels_loaded.emit(last_channels.duplicate(true))
			return
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary and (parsed as Dictionary).get("channels") is Array:
			var arr: Array[Dictionary] = []
			for ch_v in ((parsed as Dictionary)["channels"] as Array):
				if ch_v is Dictionary:
					arr.append((ch_v as Dictionary).duplicate(true))
			last_channels = arr
			channels_loaded.emit(last_channels.duplicate(true))
	)
	var err := req.request(url, PackedStringArray(), HTTPClient.METHOD_GET)
	if err != OK:
		_release_http_request(req)
		channels_loaded.emit([])


func _start_match_request(epoch: int, mode: String, channel_id: int, passcode: String) -> void:
	if not is_inside_tree() or active_base_url.is_empty():
		_enter_offline("not_in_tree")
		return
	var payload: Dictionary = {"mode": mode}
	if harbor_identity != null and harbor_identity.has_identity():
		payload["fp_id"] = harbor_identity.fp_id
	if mode == "channel":
		payload["channel_id"] = clampi(channel_id, 1, 99)
	elif mode == "host_open":
		var hash_id := String(_self_profile_ctx.get("snapshot_manifest_hash", ""))
		var signed := harbor_identity.sign_harbor_auth("host_open:" + hash_id, int(Time.get_unix_time_from_system() * 1000), Crypto.new().generate_random_bytes(16).hex_encode())
		if not signed.get("ok", false) or not is_valid_sha256_hex(hash_id):
			_enter_offline("invalid_host_auth")
			return
		payload = signed
		payload.host_fp = harbor_identity.fp_id
		payload.snapshot_manifest_hash = hash_id
	elif mode in ["passcode", "home"]:
		payload["passcode"] = passcode.strip_edges().to_upper()
	var body_bytes := JSON.stringify(payload).to_utf8_buffer()
	var req := _spawn_http_request()
	var url := active_base_url + ("/host_open" if mode == "host_open" else "/match")
	req.request_completed.connect(func(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		_release_http_request(req)
		if epoch != _session_epoch:
			return
		if result != HTTPRequest.RESULT_SUCCESS:
			_enter_offline("server_unreachable_net_%d" % result)
			return
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if response_code != 200 or not (parsed is Dictionary) or not bool((parsed as Dictionary).get("ok", false)):
			var err_code := String((parsed as Dictionary).get("error", "match_failed")) if (parsed is Dictionary) else "match_http_%d" % response_code
			if err_code in ["room_full", "invalid_passcode", "invalid_channel_id"]:
				server_error.emit({"t": "error", "code": err_code, "action": "match"})
			_enter_offline(err_code)
			return
		var md := parsed as Dictionary
		if mode in ["host_open", "home"] and not String(md.get("room_id", "")).begins_with("home-"):
			_enter_offline("invalid_home_room")
			return
		current_room_id = String(md.get("room_id", ""))
		current_ws_path = String(md.get("ws_path", "/ws/%s" % current_room_id))
		display_label = String(md.get("display_label", current_room_id))
		is_private_room = bool(md.get("is_private", false))
		current_channel_id = int(md.channel_id) if md.get("channel_id") != null else 0
		current_passcode = String(md.passcode) if md.get("passcode") != null else ""
		if md.has("cap") or md.has("soft_cap"):
			_update_room_capacity(md.get("cap", null), md.get("soft_cap", null))
		_open_websocket(epoch)
	)
	var headers := PackedStringArray(["Content-Type: application/json; charset=utf-8"])
	var err := req.request_raw(url, headers, HTTPClient.METHOD_POST, body_bytes)
	if err != OK:
		_release_http_request(req)
		_enter_offline("match_request_failed")


func _open_websocket(epoch: int) -> void:
	if epoch != _session_epoch or active_base_url.is_empty() or current_ws_path.is_empty():
		return
	var ws_base := http_to_ws_base(active_base_url)
	if ws_base.is_empty():
		_enter_offline("invalid_ws_url")
		return
	_close_socket_immediately(false)
	_intentional_close = false
	_hello_sent = false
	_ping_acc = 0.0
	_connect_started_ms = Time.get_ticks_msec()
	_handshake_started_ms = 0
	_closing_started_ms = 0

	var peer := WebSocketPeer.new()
	peer.outbound_buffer_size = WS_BUFFER_BYTES
	peer.inbound_buffer_size = WS_BUFFER_BYTES
	var ws_url := "%s%s" % [ws_base, current_ws_path]
	var err := peer.connect_to_url(ws_url)
	if err != OK:
		_handle_unexpected_disconnect("ws_connect_failed")
		return
	_ws = peer
	if net_state != STATE_RECONNECTING:
		_set_state(STATE_CONNECTING, display_label if not display_label.is_empty() else "连接海港中")
	else:
		_ensure_self_appearance_uploaded(false)


func _close_socket_immediately(send_code: bool = true) -> void:
	if _ws != null:
		var st := _ws.get_ready_state()
		if send_code and (st == WebSocketPeer.STATE_OPEN or st == WebSocketPeer.STATE_CONNECTING):
			_ws.close(1000, "client_close")
		elif st != WebSocketPeer.STATE_CLOSED:
			_ws.close(1000, "client_close")
		_ws = null
	_hello_sent = false


func _enter_offline(reason: String) -> void:
	var prev_base := active_base_url
	var prev_room := current_room_id
	offline_reason = reason
	if not reason.is_empty():
		var expected_non_error := reason in ["no_server_configured", "room_full", "invalid_passcode", "invalid_channel_id"]
		if expected_non_error:
			print_verbose("IsleHarborNetClient: offline reason=%s base=%s room=%s" % [reason, prev_base, prev_room])
		else:
			push_warning("IsleHarborNetClient: fallback to offline reason=%s base=%s room=%s" % [reason, prev_base, prev_room])
	_grace_deadline_ms = 0
	_reconnect_attempt = 0
	_reconnect_wait_s = 0.0
	_close_socket_immediately(false)
	current_room_id = ""
	current_ws_path = ""
	current_channel_id = 0
	current_passcode = ""
	is_private_room = false
	last_resumed = false
	last_sent_zone = "outdoors"
	_last_hello_appearance_hash = ""
	_last_announced_appearance_hash = ""
	_reset_room_capacity()
	_set_state(STATE_OFFLINE, OFFLINE_DISPLAY_LABEL)


func _set_state(next_st: String, next_lbl: String) -> void:
	var changed := (net_state != next_st) or (display_label != next_lbl)
	net_state = next_st
	display_label = next_lbl
	if changed:
		state_changed.emit(net_state, display_label)


func _process(delta: float) -> void:
	if not _pending_blob_puts.is_empty() and Time.get_ticks_msec() >= _put_resume_ms:
		_pump_blob_puts()
	if _bye_flush_timer > 0.0:
		_bye_flush_timer -= delta
		if _pending_switch.is_empty():
			# Back home: wait only for the final list of unclaimed gifts.
			if _ws != null:
				_ws.poll()
				_drain_ws_packets(true)
			if _bye_acked_emitted or _bye_flush_timer <= 0.0:
				leave_room_gracefully()
			return
		if _ws != null:
			_ws.poll()
			_drain_ws_packets()
		if _bye_flush_timer <= 0.0 and not _pending_switch.is_empty():
			if not _bye_acked_emitted:
				_bye_acked_emitted = true
				bye_acked.emit({"t": "bye_ack", "timed_out": true})
			var sw := _pending_switch.duplicate(true)
			_pending_switch.clear()
			connect_harbor(sw.get("profile_ctx", {}) as Dictionary, String(sw.get("mode", "auto")), int(sw.get("channel_id", 0)), String(sw.get("passcode", "")))
			return

	if net_state == STATE_RECONNECTING and _ws == null:
		var now_ms := Time.get_ticks_msec()
		if _grace_deadline_ms > 0 and now_ms >= _grace_deadline_ms:
			var gt_rsn := "grace_timeout:%s" % last_disconnect_reason if not last_disconnect_reason.is_empty() else "grace_timeout"
			_enter_offline(gt_rsn)
			return
		_reconnect_wait_s -= delta
		if _reconnect_wait_s <= 0.0:
			_open_websocket(_session_epoch)
		return

	if _ws == null:
		return

	_ws.poll()
	var st := _ws.get_ready_state()
	if st == WebSocketPeer.STATE_CONNECTING:
		if Time.get_ticks_msec() - _connect_started_ms > WS_CONNECT_TIMEOUT_MS:
			_handle_unexpected_disconnect("connect_timeout")
		return
	if st == WebSocketPeer.STATE_OPEN:
		if not _hello_sent:
			_send_hello_handshake()
		_drain_ws_packets()
		if net_state == STATE_CONNECTED:
			_ping_acc += delta
			if _ping_acc >= PING_INTERVAL_SEC:
				_ping_acc = 0.0
				_send_raw_text(PING_REQUEST_FRAME)
		elif net_state == STATE_HANDSHAKING and _handshake_started_ms > 0 and Time.get_ticks_msec() - _handshake_started_ms > WS_HANDSHAKE_TIMEOUT_MS:
			_handle_unexpected_disconnect("handshake_timeout")
		return
	if st == WebSocketPeer.STATE_CLOSING:
		_drain_ws_packets()
		if _ws != null and not _intentional_close and current_room_id.begins_with("home-"):
			if _closing_started_ms == 0:
				_closing_started_ms = Time.get_ticks_msec()
			elif Time.get_ticks_msec() - _closing_started_ms > 1500:
				_handle_unexpected_disconnect("close_timeout")
		return
	if st == WebSocketPeer.STATE_CLOSED:
		var close_code := _ws.get_close_code() if _ws != null else 1000
		var close_reason := _ws.get_close_reason() if _ws != null else ""
		_drain_ws_packets()
		if _ws == null:
			return
		_ws = null
		_hello_sent = false
		_bye_flush_timer = 0.0
		if close_code == 1000 and close_reason == "bye" and not _bye_acked_emitted:
			_bye_acked_emitted = true
			bye_acked.emit({"t": "bye_ack", "close_code": close_code, "close_reason": close_reason})
		if not _pending_switch.is_empty():
			var sw2 := _pending_switch.duplicate(true)
			_pending_switch.clear()
			connect_harbor(sw2.get("profile_ctx", {}) as Dictionary, String(sw2.get("mode", "auto")), int(sw2.get("channel_id", 0)), String(sw2.get("passcode", "")))
			return
		if _intentional_close:
			_intentional_close = false
			return
		if close_code == 4008 or close_code == 4003:
			_enter_offline("server_rejected_%d" % close_code)
			return
		_handle_unexpected_disconnect("ws_closed_%d" % close_code)


func _handle_unexpected_disconnect(reason: String) -> void:
	_close_socket_immediately(false)
	if not reason.is_empty() and last_disconnect_reason.is_empty():
		last_disconnect_reason = reason
	if _intentional_close or current_room_id.is_empty() or active_base_url.is_empty():
		_enter_offline(reason)
		return
	var now_ms := Time.get_ticks_msec()
	if _grace_deadline_ms <= 0:
		_grace_deadline_ms = now_ms + GRACE_RECONNECT_WINDOW_MS
		_reconnect_attempt = 0
	if now_ms >= _grace_deadline_ms:
		var ge_rsn := "grace_expired:%s" % last_disconnect_reason if not last_disconnect_reason.is_empty() else "grace_expired"
		_enter_offline(ge_rsn)
		return
	var step_idx := mini(_reconnect_attempt, RECONNECT_BACKOFF_STEPS.size() - 1)
	_reconnect_wait_s = RECONNECT_BACKOFF_STEPS[step_idx]
	_reconnect_attempt += 1
	_set_state(STATE_RECONNECTING, "重连海港中")


func _drain_ws_packets(bye_only: bool = false) -> void:
	var ws := _ws
	if ws == null:
		return
	while _ws != null and _ws == ws and ws.get_available_packet_count() > 0:
		var pkt := ws.get_packet()
		if not ws.was_string_packet():
			continue
		var raw_s := pkt.get_string_from_utf8()
		if raw_s == "{\"t\":\"pong\"}":
			continue
		var parsed: Variant = JSON.parse_string(raw_s)
		if parsed is Dictionary and (not bye_only or parsed.get("t") in ["bye_ack","home_closed","home_op_ack","shop_buy_ack"]):
			handle_incoming_message(parsed as Dictionary)


func _send_hello_handshake() -> void:
	if harbor_identity == null:
		_enter_offline("missing_identity")
		return
	var ts_ms := int(Time.get_unix_time_from_system() * 1000.0)
	var crypto := Crypto.new()
	var nonce := crypto.generate_random_bytes(16).hex_encode()
	var signed := harbor_identity.sign_harbor_auth(current_room_id, ts_ms, nonce)
	if not bool(signed.get("ok", false)):
		_enter_offline("sign_failed")
		return
	if live_profile_provider.is_valid() and not _self_profile_ctx.get("recover_only",false):
		var live_v: Variant = live_profile_provider.call()
		if live_v is Dictionary:
			var live_d := live_v as Dictionary
			for lk: String in ["name", "home", "title", "is_lake", "zone", "cx", "cz"]:
				if live_d.has(lk):
					_self_profile_ctx[lk] = live_d[lk]
	var zone_v := normalize_zone(String(_self_profile_ctx.get("zone", last_sent_zone)))
	var cx_v := _clamp_zone_coord_x(float(_self_profile_ctx.get("cx", last_sent_cx)), zone_v)
	var cz_v := _clamp_zone_coord_z(float(_self_profile_ctx.get("cz", last_sent_cz)), zone_v)
	_self_profile_ctx["zone"] = zone_v
	_self_profile_ctx["cx"] = cx_v
	_self_profile_ctx["cz"] = cz_v
	last_sent_zone = zone_v
	last_sent_cx = cx_v
	last_sent_cz = cz_v
	var latest_ahash := String(_self_profile_ctx.get("appearance_hash", ""))
	var hello_ahash := latest_ahash
	var hello_base := active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	if not latest_ahash.is_empty() and not hello_base.is_empty() and not _self_paint_book.is_empty():
		var hello_dedup := "%s|%s" % [hello_base, latest_ahash]
		if _uploaded_hashes.has(hello_dedup):
			_last_uploaded_self_hash = latest_ahash
		else:
			# Avoid advertising an un-uploaded blob hash in `hello` (would cause remote GET 404).
			_ensure_self_appearance_uploaded(false)
			if not _last_uploaded_self_hash.is_empty() and _uploaded_hashes.has("%s|%s" % [hello_base, _last_uploaded_self_hash]):
				hello_ahash = _last_uploaded_self_hash
			else:
				hello_ahash = ""
	var hello_msg: Dictionary = {
		"t": "hello",
		"gift_receipts": true,
		"fp_id": String(signed["fp_id"]),
		"pub_spki_b64": String(signed["pub_spki_b64"]),
		"room_code": current_room_id,
		"ts_ms": ts_ms,
		"nonce": nonce,
		"sig_b64": String(signed["sig_b64"]),
		"name": String(_self_profile_ctx.get("name", "旅人")),
		"home": String(_self_profile_ctx.get("home", "麦谷")),
		"title": String(_self_profile_ctx.get("title", "")),
		"is_lake": bool(_self_profile_ctx.get("is_lake", false)),
		"appearance_hash": hello_ahash,
		"profile": (_self_profile_ctx.get("profile", {}) as Dictionary).duplicate(true) if (_self_profile_ctx.get("profile") is Dictionary) else {},
		"zone": zone_v,
		"cx": snappedf(cx_v, 0.01),
		"cz": snappedf(cz_v, 0.01),
	}
	if _self_profile_ctx.get("recover_only", false):
		hello_msg.recover_only = true
		hello_msg.home_probes = _self_profile_ctx.get("home_probes",[])
	_last_hello_appearance_hash = hello_ahash
	_last_announced_appearance_hash = hello_ahash
	_hello_sent = true
	_handshake_started_ms = Time.get_ticks_msec()
	_set_state(STATE_HANDSHAKING, display_label)
	_send_json_frame(hello_msg)


func handle_incoming_message(msg: Dictionary) -> void:
	var msg_t := String(msg.get("t", ""))
	if current_room_id.begins_with("home-") and (msg_t.begins_with("home_") or msg_t in ["peer_npc_move", "peer_npc_state", "peer_npc_left", "guest_tier", "shop_buy_req", "shop_buy_ack", "kicked"]):
		home_message.emit(msg)
		return
	match msg_t:
		"pong":
			return
		"welcome":
			_handle_welcome(msg)
		"peer_joined":
			var p_j: Variant = msg.get("peer", null)
			if p_j is Dictionary:
				peer_joined.emit((p_j as Dictionary).duplicate(true))
		"peer_resumed":
			var p_r: Variant = msg.get("peer", null)
			if p_r is Dictionary:
				peer_resumed.emit((p_r as Dictionary).duplicate(true))
		"peer_grace":
			peer_grace.emit(String(msg.get("fp_id", "")), int(msg.get("grace_until_ms", 0)))
		"peer_left":
			var rf: Array = msg.get("removed_furn_uids", []) as Array if (msg.get("removed_furn_uids") is Array) else []
			var rd: Array = msg.get("removed_drop_uids", []) as Array if (msg.get("removed_drop_uids") is Array) else []
			peer_left.emit(String(msg.get("fp_id", "")), rf.duplicate(), rd.duplicate())
		"peer_move":
			peer_move.emit(msg.duplicate(true))
		"peer_state":
			peer_state.emit(msg.duplicate(true))
		"state_ack":
			state_ack.emit(msg.duplicate(true))
		"peer_fish":
			peer_fish.emit(msg.duplicate(true))
		"chat":
			chat_received.emit(msg.duplicate(true))
		"murmur":
			murmur_received.emit(msg.duplicate(true))
		"furn_placed":
			var fp_v: Variant = msg.get("furn", null)
			if fp_v is Dictionary:
				furn_placed.emit((fp_v as Dictionary).duplicate(true))
		"furn_stowed":
			furn_stowed.emit(String(msg.get("uid", "")), String(msg.get("owner_fp", "")))
		"drop_spawned":
			var dr_v: Variant = msg.get("drop", null)
			if dr_v is Dictionary:
				drop_spawned.emit((dr_v as Dictionary).duplicate(true))
		"drop_claimed":
			drop_claimed.emit(msg.duplicate(true))
		"table_opened":
			var t_op: Variant = msg.get("table", null)
			if t_op is Dictionary:
				table_opened_received.emit((t_op as Dictionary).duplicate(true))
		"table_updated":
			var t_up: Variant = msg.get("table", null)
			if t_up is Dictionary:
				table_updated_received.emit((t_up as Dictionary).duplicate(true))
		"table_closed":
			table_closed_received.emit(msg.duplicate(true))
		"table_view":
			var t_vw: Variant = msg.get("view", null)
			if t_vw is Dictionary:
				table_view_received.emit(IsleTabletopSchemaScript.normalize_wire_view(t_vw as Dictionary))
		"table_action_ack":
			table_action_ack_received.emit(msg.duplicate(true))
		"table_left":
			table_left_received.emit(String(msg.get("table_id", "")))
		"table_invite_ack":
			table_invite_ack_received.emit(msg.duplicate(true))
		"table_invited":
			table_invited_received.emit(msg.duplicate(true))
		"table_list":
			table_list_received.emit(msg.duplicate(true))
		"photo_countdown":
			var pc_msg := msg.duplicate(true)
			var pc_srv_ms := int(pc_msg.get("server_utc_ms", 0))
			var pc_cap_ms := int(pc_msg.get("capture_utc_ms", 0))
			if pc_srv_ms > 0 and harbor_excursion != null:
				if harbor_excursion.has_method("calibrate_server_utc_ms"):
					harbor_excursion.call("calibrate_server_utc_ms", pc_srv_ms)
				elif int(harbor_excursion.get("sim_utc_override")) < 0:
					var srv_s_pc := int(pc_srv_ms / 1000)
					var loc_s_pc := int(Time.get_unix_time_from_system())
					harbor_excursion.set("server_time_offset_sec", srv_s_pc - loc_s_pc)
			var delay_ms := (pc_cap_ms - pc_srv_ms) if (pc_cap_ms > 0 and pc_srv_ms > 0) else 3200
			delay_ms = clampi(delay_ms, 300, 15000)
			pc_msg["delay_ms"] = delay_ms
			pc_msg["local_capture_ticks_ms"] = Time.get_ticks_msec() + delay_ms
			photo_countdown_received.emit(pc_msg)
		"bye_ack":
			_bye_acked_emitted = true
			bye_acked.emit(msg.duplicate(true))
			if not _pending_switch.is_empty():
				_bye_flush_timer = 0.0
				var sw := _pending_switch.duplicate(true)
				_pending_switch.clear()
				connect_harbor(sw.get("profile_ctx", {}) as Dictionary, String(sw.get("mode", "auto")), int(sw.get("channel_id", 0)), String(sw.get("passcode", "")))
		"error":
			server_error.emit(msg.duplicate(true))


func _handle_welcome(msg: Dictionary) -> void:
	gift_receipts_enabled = msg.get("gift_receipts") is Array
	_grace_deadline_ms = 0
	_reconnect_attempt = 0
	_reconnect_wait_s = 0.0
	last_disconnect_reason = ""
	_ping_acc = 0.0
	current_room_id = String(msg.get("room_id", current_room_id))
	var parsed_meta := parse_room_meta(current_room_id)
	display_label = String(msg.get("display_label", parsed_meta.get("display_label", current_room_id)))
	is_private_room = bool(msg.get("is_private", parsed_meta.get("is_private", false)))
	current_channel_id = int(parsed_meta.get("channel_id", 0))
	current_passcode = String(parsed_meta.get("passcode", ""))
	last_resumed = bool(msg.get("resumed", false))
	if msg.has("cap") or msg.has("soft_cap"):
		_update_room_capacity(msg.get("cap", null), msg.get("soft_cap", null))
	var self_st: Variant = msg.get("self_state", null)
	var server_has_ah := false
	var server_ahash := ""
	if self_st is Dictionary:
		var ssd := self_st as Dictionary
		last_sent_zone = normalize_zone(String(ssd.get("zone", last_sent_zone)))
		last_sent_cx = float(ssd.get("cx", last_sent_cx))
		last_sent_cz = float(ssd.get("cz", last_sent_cz))
		_self_profile_ctx["zone"] = last_sent_zone
		_self_profile_ctx["cx"] = last_sent_cx
		_self_profile_ctx["cz"] = last_sent_cz
		if ssd.has("appearance_hash"):
			server_has_ah = true
			server_ahash = String(ssd.get("appearance_hash", ""))

	# Calibrate Harbor UTC+8 clock against authoritative server_utc_ms (unless deterministic sim_utc_override is active)
	var srv_utc_ms := int(msg.get("server_utc_ms", 0))
	if srv_utc_ms > 0 and harbor_excursion != null:
		if harbor_excursion.has_method("calibrate_server_utc_ms"):
			harbor_excursion.call("calibrate_server_utc_ms", srv_utc_ms)
		else:
			var sim_ov := int(harbor_excursion.get("sim_utc_override"))
			if sim_ov < 0:
				var srv_sec := int(srv_utc_ms / 1000)
				var local_sec := int(Time.get_unix_time_from_system())
				harbor_excursion.set("server_time_offset_sec", srv_sec - local_sec)

	_set_state(STATE_CONNECTED, display_label)
	var confirmed_ahash := server_ahash if server_has_ah else _last_hello_appearance_hash
	_last_announced_appearance_hash = confirmed_ahash
	_reconcile_self_appearance_after_welcome(confirmed_ahash)
	welcome_received.emit(msg.duplicate(true))
	if msg.get("tables") is Array:
		tables_snapshot_received.emit((msg["tables"] as Array).duplicate(true))


func _reconcile_self_appearance_after_welcome(confirmed_ahash: String) -> void:
	var latest_ahash := String(_self_profile_ctx.get("appearance_hash", ""))
	if latest_ahash.is_empty():
		return
	var base := active_base_url if not active_base_url.is_empty() else resolve_server_base_url()
	if not _self_paint_book.is_empty():
		if base.is_empty() or not is_inside_tree():
			return
		var dedup_key := "%s|%s" % [base, latest_ahash]
		if not _uploaded_hashes.has(dedup_key):
			_ensure_self_appearance_uploaded(true)
			return
		_last_uploaded_self_hash = latest_ahash
	if confirmed_ahash != latest_ahash and (is_connected_online() or record_sent_for_test):
		send_state({"appearance_hash": latest_ahash})


func _send_raw_text(text: String) -> bool:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	return _ws.send_text(text) == OK


func send_home(payload: Dictionary) -> bool:
	return current_room_id.begins_with("home-") and (is_connected_online() or record_sent_for_test) and _send_json_frame(payload)


func _send_json_frame(payload: Dictionary) -> bool:
	if record_sent_for_test:
		sent_frames_log.append(payload.duplicate(true))
		if sent_frames_log.size() > 128:
			sent_frames_log.pop_front()
	return _send_raw_text(JSON.stringify(payload)) or record_sent_for_test


func _clamp_zone_coord_x(v: float, zone_id: String) -> float:
	if zone_id != "outdoors":
		return snappedf(clampf(v, -14.5, 14.5), 0.01)
	return snappedf(clampf(v, 0.0, 111.0), 0.01)


func _clamp_zone_coord_z(v: float, zone_id: String) -> float:
	if zone_id != "outdoors":
		return snappedf(clampf(v, -11.5, 11.5), 0.01)
	return snappedf(clampf(v, 0.0, 95.0), 0.01)


func send_move(cx: float, cz: float, tx: float, tz: float, waypoints: Array = [], zone: String = "") -> bool:
	var eff_zone := normalize_zone(zone if not zone.strip_edges().is_empty() else last_sent_zone)
	var c_cx := _clamp_zone_coord_x(cx, eff_zone)
	var c_cz := _clamp_zone_coord_z(cz, eff_zone)
	var c_tx := _clamp_zone_coord_x(tx, eff_zone)
	var c_tz := _clamp_zone_coord_z(tz, eff_zone)
	last_sent_zone = eff_zone
	last_sent_cx = c_cx
	last_sent_cz = c_cz
	_self_profile_ctx["zone"] = eff_zone
	_self_profile_ctx["cx"] = c_cx
	_self_profile_ctx["cz"] = c_cz
	if not is_connected_online() and not record_sent_for_test:
		return false
	var wps_out: Array = []
	var cap := mini(waypoints.size(), 32)
	for i in range(cap):
		var wp_v: Variant = waypoints[i]
		if wp_v is Array and (wp_v as Array).size() >= 2:
			wps_out.append([_clamp_zone_coord_x(float((wp_v as Array)[0]), eff_zone), _clamp_zone_coord_z(float((wp_v as Array)[1]), eff_zone)])
		elif wp_v is Vector2:
			var v2 := wp_v as Vector2
			wps_out.append([_clamp_zone_coord_x(v2.x, eff_zone), _clamp_zone_coord_z(v2.y, eff_zone)])
		elif wp_v is Vector2i:
			var v2i := wp_v as Vector2i
			wps_out.append([_clamp_zone_coord_x(float(v2i.x), eff_zone), _clamp_zone_coord_z(float(v2i.y), eff_zone)])
	return _send_json_frame({
		"t": "move",
		"zone": eff_zone,
		"cx": c_cx,
		"cz": c_cz,
		"tx": c_tx,
		"tz": c_tz,
		"waypoints": wps_out,
	})


func send_state(patch: Dictionary) -> bool:
	var msg: Dictionary = {"t": "state"}
	var eff_zone := last_sent_zone
	if patch.has("zone"):
		eff_zone = normalize_zone(String(patch["zone"]))
		last_sent_zone = eff_zone
		_self_profile_ctx["zone"] = eff_zone
		msg["zone"] = eff_zone
	if patch.has("cx"):
		var ccx := _clamp_zone_coord_x(float(patch["cx"]), eff_zone)
		last_sent_cx = ccx
		_self_profile_ctx["cx"] = ccx
		msg["cx"] = ccx
	if patch.has("cz"):
		var ccz := _clamp_zone_coord_z(float(patch["cz"]), eff_zone)
		last_sent_cz = ccz
		_self_profile_ctx["cz"] = ccz
		msg["cz"] = ccz
	if not is_connected_online() and not record_sent_for_test:
		return false
	for k: String in ["seat_uid", "umbrella_id", "held_tool", "reaction", "appearance_hash"]:
		if patch.has(k):
			msg[k] = String(patch[k])
	if msg.has("appearance_hash") and is_connected_online():
		_last_announced_appearance_hash = String(msg["appearance_hash"])
	return _send_json_frame(msg)


func send_fish(phase: String, wx: float, wz: float, fish_id: String = "", size_cm: float = 0.0) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var wire_phase := phase.strip_edges().to_lower()
	if wire_phase == "idle" or wire_phase == "ended" or wire_phase == "escaped":
		wire_phase = "cancel"
	if not (wire_phase in ["cast", "hook", "catch", "cancel"]):
		return false
	return _send_json_frame({
		"t": "fish",
		"phase": wire_phase,
		"wx": snappedf(wx, 0.01),
		"wz": snappedf(wz, 0.01),
		"fish_id": fish_id.strip_edges().substr(0, 48),
		"size_cm": snappedf(clampf(size_cm, 0.0, 5000.0), 0.1),
	})


func send_say(text: String, target_fp: String = "", gen: int = 0) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var clean := text.replace("\r", " ").replace("\n", " ").replace("\t", " ").strip_edges()
	if clean.is_empty():
		return false
	if clean.length() > 100:
		clean = clean.substr(0, 100)
	var msg: Dictionary = {
		"t": "say",
		"text": clean,
		"gen": maxi(0, gen),
	}
	if IsleHarborIdentityScript.is_valid_fp_id(target_fp.strip_edges().to_lower()):
		msg["target_fp"] = target_fp.strip_edges().to_lower()
	return _send_json_frame(msg)


func send_furn_place(item_id: String, bp_hash: String, variant: String, fp_w: int, fp_d: int, gx: int, gz: int, rot_idx: int) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	return _send_json_frame({
		"t": "furn_place",
		"item_id": item_id.strip_edges().substr(0, 64),
		"bp_hash": bp_hash if is_valid_sha256_hex(bp_hash) else "",
		"variant": variant.strip_edges().substr(0, 32),
		"fp_w": clampi(fp_w, 1, 6),
		"fp_d": clampi(fp_d, 1, 6),
		"gx": gx,
		"gz": gz,
		"rot": posmod(rot_idx, 4),
	})


func send_furn_stow(furn_uid: String) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var clean_u := furn_uid.strip_edges()
	if clean_u.is_empty():
		return false
	return _send_json_frame({
		"t": "furn_stow",
		"uid": clean_u,
	})


func send_item_drop(client_drop_id: String, item_payload: Dictionary, gx: float, gz: float, private_rules: Dictionary = {}) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var frame := {
		"t": "item_drop",
		"gift_receipts": gift_receipts_enabled,
		"client_drop_id": client_drop_id.strip_edges().substr(0, 64),
		"item": item_payload,
		"gx": snappedf(gx, 0.01),
		"gz": snappedf(gz, 0.01),
	}
	if not private_rules.is_empty():
		if not current_room_id.begins_with("home-"):
			return false
		frame.private_rules = private_rules
	return _send_json_frame(frame)


func send_item_claim(drop_uid: String) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var clean_d := drop_uid.strip_edges()
	if clean_d.is_empty():
		return false
	return _send_json_frame({
		"t": "item_claim",
		"gift_receipts": gift_receipts_enabled,
		"drop_uid": clean_d,
	})


func gift_room_key() -> String:
	if not gift_receipts_enabled or current_room_id.is_empty():
		return ""
	return (active_base_url + "|" + current_room_id).sha256_text()


func acknowledge_gift(uid: String) -> void:
	if gift_receipts_enabled and not uid.is_empty() and (is_connected_online() or record_sent_for_test):
		_send_json_frame({"t": "gift_ack", "drop_uid": uid})


func send_photo_cue(cue_id: String = "") -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var clean_id := cue_id.strip_edges().substr(0, 32)
	if clean_id.is_empty():
		clean_id = ("cue_%d" % Time.get_ticks_msec()).substr(0, 32)
	return _send_json_frame({
		"t": "photo_cue",
		"cue_id": clean_id,
	})


func send_table_open(
	box_version_hash: String,
	manifest_hash: String,
	game_id: String,
	play_mode: String,
	source_kind: String = "pocket",
	furn_uid: String = "",
	sketch_bundle_hashes: Array = [],
	layout_bundle_hashes: Array = [],
	max_players: int = 0,
	private_rules: Dictionary = {}
) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var bvh := box_version_hash.strip_edges().to_lower()
	var mh := manifest_hash.strip_edges().to_lower()
	if not is_valid_sha256_hex(bvh) or not is_valid_sha256_hex(mh):
		return false
	var sk_out: Array[String] = []
	for sh in sketch_bundle_hashes:
		var s := String(sh).strip_edges().to_lower()
		if is_valid_sha256_hex(s):
			sk_out.append(s)
	var ly_out: Array[String] = []
	for lh in layout_bundle_hashes:
		var l := String(lh).strip_edges().to_lower()
		if is_valid_sha256_hex(l):
			ly_out.append(l)
	var msg: Dictionary = {
		"t": "table_open",
		"box_version_hash": bvh,
		"manifest_hash": mh,
		"game_id": game_id.strip_edges().substr(0, 64),
		"play_mode": "free" if play_mode.strip_edges().to_lower() == "free" else "rules",
		"source_kind": "furniture" if source_kind.strip_edges().to_lower() == "furniture" else "pocket",
		"sketch_bundle_hashes": sk_out,
		"layout_bundle_hashes": ly_out,
	}
	if not private_rules.is_empty():
		if not current_room_id.begins_with("home-") or source_kind != "pocket":
			return false
		msg["private_rules"] = private_rules
		msg.erase("sketch_bundle_hashes")
		msg.erase("layout_bundle_hashes")
	if not furn_uid.strip_edges().is_empty():
		msg["furn_uid"] = furn_uid.strip_edges().substr(0, 64)
		if current_room_id.begins_with("home-") and sk_out.is_empty() and ly_out.is_empty():
			msg.erase("sketch_bundle_hashes")
			msg.erase("layout_bundle_hashes")
	if max_players >= 1:
		msg["max_players"] = clampi(max_players, 1, 8)
	return _send_json_frame(msg)


func send_table_join(table_id: String, role: String = "player") -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var tid := table_id.strip_edges().substr(0, 64)
	if tid.is_empty():
		return false
	var clean_role := "spectator" if role.strip_edges().to_lower() == "spectator" else "player"
	return _send_json_frame({
		"t": "table_join",
		"table_id": tid,
		"role": clean_role,
	})


func send_table_start(table_id: String) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var tid := table_id.strip_edges().substr(0, 64)
	if tid.is_empty():
		return false
	return _send_json_frame({
		"t": "table_start",
		"table_id": tid,
	})


func send_table_leave(table_id: String) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var tid := table_id.strip_edges().substr(0, 64)
	if tid.is_empty():
		return false
	return _send_json_frame({
		"t": "table_leave",
		"table_id": tid,
	})


func send_table_invite(table_id: String, target_fp: String) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var tid := table_id.strip_edges().substr(0, 64)
	var tfp := target_fp.strip_edges().to_lower()
	if tid.is_empty() or not IsleHarborIdentityScript.is_valid_fp_id(tfp):
		return false
	return _send_json_frame({
		"t": "table_invite",
		"table_id": tid,
		"target_fp": tfp,
	})


func send_table_action(table_id: String, action_payload: Dictionary) -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var tid := table_id.strip_edges().substr(0, 64)
	if tid.is_empty():
		return false
	var msg := action_payload.duplicate(true)
	msg["t"] = "table_action"
	msg["table_id"] = tid
	return _send_json_frame(msg)


func send_table_world_evt(evt_type: String, payload: Dictionary = {}, table_id: String = "") -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var clean_ev := evt_type.strip_edges()
	if clean_ev.is_empty():
		return false
	var msg: Dictionary = {
		"t": "table_world_evt",
		"evt_type": clean_ev,
		"payload": payload.duplicate(true),
	}
	if not table_id.strip_edges().is_empty():
		msg["table_id"] = table_id.strip_edges().substr(0, 64)
	return _send_json_frame(msg)


func send_table_sync(table_id: String = "") -> bool:
	if not is_connected_online() and not record_sent_for_test:
		return false
	var msg: Dictionary = {"t": "table_sync"}
	if not table_id.strip_edges().is_empty():
		msg["table_id"] = table_id.strip_edges().substr(0, 64)
	return _send_json_frame(msg)


func send_bye() -> bool:
	_intentional_close = true
	_bye_acked_emitted = false
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	return _send_json_frame({"t": "bye"})
