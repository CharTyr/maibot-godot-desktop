extends RefCounted
## Per-resident first-person event stream with monotonically increasing per-resident cursors,
## short-window coalescing for repeated passive perceptions, high-priority wake classification,
## cursor-gap detection on buffer eviction, and state persistence across restarts.
##
## Rules (Foundation §5.4):
##   - High-priority wake events: direct_chat, gift_offer, request, action_failed, extreme_need
##     -> priority = "high", pauses Agent queue & notifies online host.
##   - Passive events: light_touch, nearby_activity, ambient_change, witnessed_speech, ...
##     -> priority = "passive", recorded for online observation, NEVER wakes offline Agent.
##   - Repeated passive perceptions on the same object within `coalesce_window_ms` merge cleanly.

const MAX_EVENTS_PER_RESIDENT: int = 256
const DEFAULT_COALESCE_WINDOW_MS: int = 2500

const HIGH_PRIORITY_KINDS: PackedStringArray = [
	"direct_chat",
	"gift_offer",
	"request",
	"action_failed",
	"extreme_need",
]

const PASSIVE_KINDS: PackedStringArray = [
	"light_touch",
	"nearby_activity",
	"ambient_change",
	"witnessed_speech",
	"nearby_join",
	"seat_shared",
]

var coalesce_window_ms: int = DEFAULT_COALESCE_WINDOW_MS
var max_events_per_resident: int = MAX_EVENTS_PER_RESIDENT

# cid_lower -> {
#   "latest_cursor": int,
#   "acked_cursor": int,
#   "events": Array[Dictionary],
# }
var _streams: Dictionary = {}


static func _norm_cid(cid: String) -> String:
	return cid.strip_edges().to_lower()


static func classify_priority(kind: String, requested_priority: String = "") -> String:
	var req := requested_priority.strip_edges().to_lower()
	if req == "high" or req == "passive":
		return req
	var k := kind.strip_edges().to_lower()
	if k in HIGH_PRIORITY_KINDS:
		return "high"
	return "passive"


static func _extract_coalesce_key(kind: String, payload: Dictionary) -> String:
	var target := String(
		payload.get(
			"target_uid",
			payload.get(
				"object_id",
				payload.get(
					"item_id",
					payload.get(
						"actor_id",
						payload.get("source", "")
					)
				)
			)
		)
	).strip_edges().to_lower()
	return "%s::%s" % [kind, target]


func _ensure_stream(cid_l: String) -> Dictionary:
	if not _streams.has(cid_l):
		_streams[cid_l] = {
			"stream_id": Crypto.new().generate_random_bytes(16).hex_encode(),
			"latest_cursor": 0,
			"acked_cursor": 0,
			"last_polled_cursor": 0,
			"events": [],
		}
	return _streams[cid_l]


func reset() -> void:
	_streams.clear()


func export_state() -> Dictionary:
	var cursors_out: Dictionary = {}
	var buffers_out: Dictionary = {}
	for cid_k in _streams.keys():
		var cid_l := String(cid_k)
		var st: Dictionary = _streams[cid_l]
		cursors_out[cid_l] = {
			"stream_id": st["stream_id"],
			"latest_cursor": int(st.get("latest_cursor", 0)),
			"acked_cursor": int(st.get("acked_cursor", 0)),
		}
		var clean_evs: Array = []
		for ev_v in st.get("events", []):
			if ev_v is Dictionary:
				clean_evs.append(_strip_internal_fields(ev_v as Dictionary))
		buffers_out[cid_l] = clean_evs
	return {
		"schema": "mai_valley_resident_events_v1",
		"event_cursors": cursors_out,
		"event_buffers": buffers_out,
	}


func import_state(data: Dictionary) -> void:
	_streams.clear()
	if data.is_empty():
		return
	var raw_cursors: Variant = data.get("event_cursors", {})
	var raw_buffers: Variant = data.get("event_buffers", {})
	var cap := maxi(1, max_events_per_resident)
	if raw_cursors is Dictionary:
		for cid_k in (raw_cursors as Dictionary).keys():
			var cid_l := _norm_cid(String(cid_k))
			if cid_l.is_empty():
				continue
			var c_val: Variant = (raw_cursors as Dictionary)[cid_k]
			var latest := 0
			var acked := 0
			if c_val is Dictionary:
				latest = maxi(0, int((c_val as Dictionary).get("latest_cursor", 0)))
				acked = clampi(int((c_val as Dictionary).get("acked_cursor", 0)), 0, latest)
			elif c_val is int or c_val is float:
				latest = maxi(0, int(c_val))
			var restored_evs: Array = []
			if raw_buffers is Dictionary and (raw_buffers as Dictionary).get(cid_k, null) is Array:
				for ev_v in ((raw_buffers as Dictionary)[cid_k] as Array):
					if ev_v is Dictionary:
						var ev_d: Dictionary = (ev_v as Dictionary).duplicate(true)
						var k_s := String(ev_d.get("kind", "")).strip_edges().to_lower()
						var pl_d: Dictionary = ev_d.get("payload", {}) if ev_d.get("payload", null) is Dictionary else {}
						ev_d["_coalesce_key"] = _extract_coalesce_key(k_s, pl_d)
						# S1-P0-48: Reset persisted process-uptime timestamp so ticks_msec restart wrap can NEVER coalesce into prior-session events!
						ev_d["last_timestamp_ms"] = -1
						ev_d["_coalesce_blocked"] = true
						latest = maxi(latest, int(ev_d.get("cursor", 0)))
						restored_evs.append(ev_d)
			if restored_evs.size() > cap:
				restored_evs = restored_evs.slice(restored_evs.size() - cap)
			var clamped_ack := clampi(acked, 0, latest)
			var stream_id := String(c_val.get("stream_id", "")) if c_val is Dictionary else ""
			_streams[cid_l] = {
				"stream_id": stream_id if not stream_id.is_empty() else Crypto.new().generate_random_bytes(16).hex_encode(),
				"latest_cursor": latest,
				"acked_cursor": clamped_ack,
				"last_polled_cursor": clamped_ack,
				"events": restored_evs,
			}


func push_event(
	cid: String,
	kind: String,
	payload: Dictionary = {},
	priority: String = "",
	now_ms: int = -1
) -> Dictionary:
	var cid_l := _norm_cid(cid)
	var kind_l := kind.strip_edges().to_lower()
	if cid_l.is_empty() or kind_l.is_empty():
		return {"ok": false, "reason": "invalid_event"}

	var prio := classify_priority(kind_l, priority)
	var ts_ms := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var ts_unix := int(Time.get_unix_time_from_system())
	var stream := _ensure_stream(cid_l)
	var evs: Array = stream["events"]
	var coal_key := _extract_coalesce_key(kind_l, payload)

	# Short-window coalescing for repeated passive perceptions on the same object
	# S1-P0-48: Never coalesce across restarts (last_timestamp_ms < 0 / negative delta) or into already-polled/acked cursors!
	var min_coalesce_cursor := maxi(int(stream.get("last_polled_cursor", 0)), int(stream.get("acked_cursor", 0)))
	if prio == "passive" and coalesce_window_ms > 0 and not evs.is_empty():
		for i in range(evs.size() - 1, -1, -1):
			var prev: Dictionary = evs[i]
			if int(prev.get("cursor", 0)) <= min_coalesce_cursor:
				break
			if bool(prev.get("_coalesce_blocked", false)):
				break
			var prev_last_ms := int(prev.get("last_timestamp_ms", prev.get("timestamp_ms", -1)))
			var delta_ms := ts_ms - prev_last_ms
			if prev_last_ms < 0 or delta_ms < 0 or delta_ms > coalesce_window_ms:
				break
			if String(prev.get("priority", "")) == "passive" and String(prev.get("_coalesce_key", "")) == coal_key:
				prev["coalesced_count"] = int(prev.get("coalesced_count", 1)) + 1
				prev["last_timestamp_ms"] = ts_ms
				prev["last_timestamp_unix"] = ts_unix
				var merged_pl: Dictionary = (prev.get("payload", {}) as Dictionary).duplicate(true)
				var pl_copy: Dictionary = payload.duplicate(true)
				for pk in pl_copy.keys():
					merged_pl[pk] = pl_copy[pk]
				prev["payload"] = merged_pl
				evs[i] = prev
				return {
					"ok": true,
					"char_id": cid_l,
					"cursor": int(prev.get("cursor", 0)),
					"priority": prio,
					"coalesced": true,
					"pauses_agent_queue": false,
					"event": _strip_internal_fields(prev),
				}

	var next_cursor := int(stream.get("latest_cursor", 0)) + 1
	stream["latest_cursor"] = next_cursor
	var ev := {
		"cursor": next_cursor,
		"char_id": cid_l,
		"kind": kind_l,
		"priority": prio,
		"pauses_agent_queue": (prio == "high"),
		"wakes_online_host": (prio == "high"),
		"timestamp_ms": ts_ms,
		"last_timestamp_ms": ts_ms,
		"timestamp_unix": ts_unix,
		"last_timestamp_unix": ts_unix,
		"coalesced_count": 1,
		"payload": payload.duplicate(true),
		"_coalesce_key": coal_key,
	}
	evs.append(ev)
	var cap := maxi(1, max_events_per_resident)
	while evs.size() > cap:
		evs.pop_front()
	stream["events"] = evs
	return {
		"ok": true,
		"char_id": cid_l,
		"cursor": next_cursor,
		"priority": prio,
		"coalesced": false,
		"pauses_agent_queue": (prio == "high"),
		"event": _strip_internal_fields(ev),
	}


static func _strip_internal_fields(ev: Dictionary) -> Dictionary:
	var out: Dictionary = ev.duplicate(true)
	out.erase("_coalesce_key")
	out.erase("_coalesce_blocked")
	return out


func read_since(cid: String, cursor: int = 0, limit: int = 64) -> Dictionary:
	var cid_l := _norm_cid(cid)
	if cid_l.is_empty():
		return {"ok": false, "reason": "invalid_resident_id", "events": []}
	var stream := _ensure_stream(cid_l)
	var latest := int(stream.get("latest_cursor", 0))
	var evs: Array = stream.get("events", [])
	var earliest_avail := 0
	var cursor_gap := false
	if not evs.is_empty():
		earliest_avail = int((evs[0] as Dictionary).get("cursor", 0))
		if earliest_avail > 1 and cursor < earliest_avail - 1:
			cursor_gap = true
	elif latest > 0:
		earliest_avail = latest + 1
		if cursor < latest:
			cursor_gap = true

	var cap := maxi(1, max_events_per_resident)
	var max_items := maxi(1, limit) if limit > 0 else cap
	var matched: Array[Dictionary] = []
	var has_more := false
	# A standby poll at the latest cursor has no unseen events.
	for ev_v in evs if cursor < latest else []:
		if not (ev_v is Dictionary):
			continue
		var ev: Dictionary = ev_v
		var c_val := int(ev.get("cursor", 0))
		if c_val > cursor:
			if matched.size() < max_items:
				matched.append(_strip_internal_fields(ev))
			else:
				has_more = true
				break
	var next_cursor := cursor
	if not matched.is_empty():
		next_cursor = int(matched[matched.size() - 1].get("cursor", cursor))
	elif cursor_gap and earliest_avail > 0:
		next_cursor = maxi(cursor, latest)
	stream["last_polled_cursor"] = maxi(int(stream.get("last_polled_cursor", 0)), next_cursor)
	return {
		"ok": true,
		"char_id": cid_l,
		"cursor": next_cursor,
		"stream_id": stream["stream_id"],
		"latest_cursor": latest,
		"acked_cursor": int(stream.get("acked_cursor", 0)),
		"cursor_gap": cursor_gap,
		"earliest_available_seq": earliest_avail,
		"events": matched,
		"has_more": has_more,
	}


func ack_cursor(cid: String, cursor: int) -> Dictionary:
	var cid_l := _norm_cid(cid)
	if cid_l.is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}
	var stream := _ensure_stream(cid_l)
	var latest := int(stream.get("latest_cursor", 0))
	var cur_ack := int(stream.get("acked_cursor", 0))
	var next_ack := maxi(cur_ack, mini(maxi(0, cursor), latest))
	stream["acked_cursor"] = next_ack
	stream["last_polled_cursor"] = maxi(int(stream.get("last_polled_cursor", 0)), next_ack)
	return {
		"ok": true,
		"char_id": cid_l,
		"acked_cursor": next_ack,
		"latest_cursor": latest,
	}


func get_latest_cursor(cid: String) -> int:
	var cid_l := _norm_cid(cid)
	if cid_l.is_empty() or not _streams.has(cid_l):
		return 0
	return int((_streams[cid_l] as Dictionary).get("latest_cursor", 0))


func get_acked_cursor(cid: String) -> int:
	var cid_l := _norm_cid(cid)
	if cid_l.is_empty() or not _streams.has(cid_l):
		return 0
	return int((_streams[cid_l] as Dictionary).get("acked_cursor", 0))


func get_unread_high_priority_count(cid: String) -> int:
	var cid_l := _norm_cid(cid)
	if cid_l.is_empty() or not _streams.has(cid_l):
		return 0
	var stream: Dictionary = _streams[cid_l]
	var acked := int(stream.get("acked_cursor", 0))
	var cnt := 0
	for ev_v in stream.get("events", []):
		if ev_v is Dictionary:
			var ev: Dictionary = ev_v
			if int(ev.get("cursor", 0)) > acked and String(ev.get("priority", "")) == "high":
				cnt += 1
	return cnt


func clear_resident(cid: String) -> void:
	var cid_l := _norm_cid(cid)
	if not cid_l.is_empty():
		_streams.erase(cid_l)
