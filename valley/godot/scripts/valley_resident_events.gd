extends RefCounted
## Per-resident first-person event stream with monotonically increasing per-resident cursors,
## short-window coalescing for repeated passive perceptions, and high-priority wake classification.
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
			"latest_cursor": 0,
			"acked_cursor": 0,
			"events": [],
		}
	return _streams[cid_l]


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
	if prio == "passive" and coalesce_window_ms > 0 and not evs.is_empty():
		for i in range(evs.size() - 1, -1, -1):
			var prev: Dictionary = evs[i]
			var prev_last_ms := int(prev.get("last_timestamp_ms", prev.get("timestamp_ms", 0)))
			if ts_ms - prev_last_ms > coalesce_window_ms:
				break
			if String(prev.get("priority", "")) == "passive" and String(prev.get("_coalesce_key", "")) == coal_key:
				prev["coalesced_count"] = int(prev.get("coalesced_count", 1)) + 1
				prev["last_timestamp_ms"] = ts_ms
				prev["last_timestamp_unix"] = ts_unix
				var merged_pl: Dictionary = (prev.get("payload", {}) as Dictionary).duplicate(true)
				for pk in payload.keys():
					merged_pl[pk] = payload[pk]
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
	while evs.size() > MAX_EVENTS_PER_RESIDENT:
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
	return out


func read_since(cid: String, cursor: int = 0, limit: int = 64) -> Dictionary:
	var cid_l := _norm_cid(cid)
	if cid_l.is_empty():
		return {"ok": false, "reason": "invalid_resident_id", "events": []}
	var stream := _ensure_stream(cid_l)
	var latest := int(stream.get("latest_cursor", 0))
	var evs: Array = stream.get("events", [])
	var max_items := maxi(1, limit) if limit > 0 else MAX_EVENTS_PER_RESIDENT
	var matched: Array[Dictionary] = []
	var has_more := false
	for ev_v in evs:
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
	return {
		"ok": true,
		"char_id": cid_l,
		"cursor": next_cursor,
		"latest_cursor": latest,
		"acked_cursor": int(stream.get("acked_cursor", 0)),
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
