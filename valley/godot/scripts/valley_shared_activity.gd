extends RefCounted
## Mai Valley · 多人共享活动服务（preload 安全，不依赖全局 class_name）
## 遵循基础玩法 §3 #6 与 §14：
##   - 开放加入 + 零成本拒绝（open_slots、solo_mode 礼貌谢绝）
##   - 精确维护 participants: {cid: [{start_t, end_t}]}，中途加入的同伴只记录自己的参与窗口，绝不继承此前未参与的动作
##   - 支持共餐（每位用餐者取 1 份餐食并落座于不重复的空座位）、共同阅读、共听音乐、并肩晒太阳

const VALID_KINDS: PackedStringArray = [
	"shared_meal",
	"shared_reading",
	"shared_listening",
	"basking",
	"tea_time",
]

var activities: Dictionary = {} # activity_id -> activity dict
var _act_seq: int = 0


func clear() -> void:
	activities.clear()
	_act_seq = 0


func get_activity(activity_id: String) -> Dictionary:
	if activities.has(activity_id):
		return (activities[activity_id] as Dictionary).duplicate(true)
	return {}


func list_active_activities(scene_path: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var keys: Array = activities.keys()
	keys.sort()
	for k in keys:
		var a: Dictionary = activities[k]
		if String(a.get("status", "")) != "active":
			continue
		if not scene_path.is_empty() and String(a.get("scene_path", "")) != scene_path:
			continue
		out.append(a.duplicate(true))
	return out


func _find_free_seat(act: Dictionary) -> String:
	var seats: Array = act.get("available_seats", []) if act.get("available_seats", null) is Array else []
	if seats.is_empty():
		return ""
	var assigned: Dictionary = act.get("seat_assignments", {}) if act.get("seat_assignments", null) is Dictionary else {}
	var occupied: Dictionary = {}
	for sv in assigned.values():
		occupied[String(sv)] = true
	for seat_v in seats:
		var suid: String = String(seat_v).strip_edges()
		if not suid.is_empty() and not occupied.has(suid):
			return suid
	return ""


func create_activity(params: Dictionary, dish_item: Dictionary = {}, cooking_service = null) -> Dictionary:
	var host_id: String = String(params.get("host_id", "")).strip_edges()
	if host_id.is_empty():
		return {"ok": false, "reason": "missing_host_id"}
	var kind: String = String(params.get("kind", "shared_meal")).strip_edges().to_lower()
	if not (kind in VALID_KINDS):
		kind = "shared_meal"

	var start_t: float = float(params.get("start_t", 0.0))
	var solo_mode: bool = bool(params.get("solo_mode", false))
	var raw_seats: Variant = params.get("available_seats", [])
	var seats: Array[String] = []
	if raw_seats is Array:
		for sv in (raw_seats as Array):
			var ss: String = String(sv).strip_edges()
			if not ss.is_empty() and not seats.has(ss):
				seats.append(ss)

	var max_slots: int = maxi(1, int(params.get("max_slots", maxi(2, seats.size()))))
	var open_slots: int = int(params.get("open_slots", 0 if solo_mode else maxi(0, max_slots - 1)))
	if solo_mode:
		open_slots = 0

	var host_seat: String = ""
	if not seats.is_empty():
		host_seat = seats[0]

	var host_servings: int = 0
	if kind in ["shared_meal", "tea_time"] and not dish_item.is_empty() and bool(params.get("host_takes_serving", true)):
		if cooking_service != null:
			var sr: Dictionary = cooking_service.take_serving(dish_item, host_id)
			if not bool(sr.get("ok", false)):
				return sr
			host_servings = 1
		else:
			var st_d: Dictionary = dish_item.get("state", {}) if dish_item.get("state", null) is Dictionary else {}
			var left_n: int = int(st_d.get("servings_left", 0))
			if left_n <= 0:
				return {"ok": false, "reason": "no_servings_left"}
			st_d["servings_left"] = left_n - 1
			dish_item["state"] = st_d
			host_servings = 1

	_act_seq += 1
	var act_id: String = String(params.get("activity_id", "shared_%s_%03d" % [kind, _act_seq]))
	var seat_map: Dictionary = {}
	if not host_seat.is_empty():
		seat_map[host_id] = host_seat

	var parts_map: Dictionary = {}
	parts_map[host_id] = [{
		"start_t": start_t,
		"end_t": -1.0,
		"role": "host",
		"seat_uid": host_seat,
		"servings_taken": host_servings,
	}]

	var act: Dictionary = {
		"activity_id": act_id,
		"kind": kind,
		"host_id": host_id,
		"scene_path": String(params.get("scene_path", "res://starter_world/02_starter_cottage.json")),
		"target_uid": String(params.get("target_uid", "")),
		"dish_item_id": String(params.get("dish_item_id", dish_item.get("item_id", ""))),
		"max_slots": max_slots,
		"open_slots": open_slots,
		"solo_mode": solo_mode,
		"status": "active",
		"started_at": start_t,
		"ended_at": -1.0,
		"available_seats": seats,
		"seat_assignments": seat_map,
		"active_participants": [host_id],
		"participants": parts_map,
		"timeline_events": [],
	}
	activities[act_id] = act
	return {"ok": true, "activity_id": act_id, "activity": act.duplicate(true)}


func set_solo_mode(activity_id: String, actor_id: String, enabled: bool) -> Dictionary:
	if not activities.has(activity_id):
		return {"ok": false, "reason": "activity_not_found"}
	var act: Dictionary = activities[activity_id]
	if String(act.get("host_id", "")).to_lower() != actor_id.strip_edges().to_lower():
		return {"ok": false, "reason": "host_only"}
	act["solo_mode"] = enabled
	if enabled:
		act["open_slots"] = 0
	else:
		var active_cnt: int = (act.get("active_participants", []) as Array).size()
		act["open_slots"] = maxi(0, int(act.get("max_slots", 2)) - active_cnt)
	return {"ok": true, "solo_mode": enabled, "open_slots": int(act["open_slots"]), "activity": act.duplicate(true)}


func set_open_slots(activity_id: String, actor_id: String, slots: int) -> Dictionary:
	if not activities.has(activity_id):
		return {"ok": false, "reason": "activity_not_found"}
	var act: Dictionary = activities[activity_id]
	if String(act.get("host_id", "")).to_lower() != actor_id.strip_edges().to_lower():
		return {"ok": false, "reason": "host_only"}
	var active_cnt: int = (act.get("active_participants", []) as Array).size()
	var max_extra: int = maxi(0, int(act.get("max_slots", 4)) - active_cnt)
	act["open_slots"] = clampi(slots, 0, max_extra)
	if int(act["open_slots"]) > 0:
		act["solo_mode"] = false
	return {"ok": true, "open_slots": int(act["open_slots"]), "activity": act.duplicate(true)}


func can_join(activity_id: String, actor_id: String) -> Dictionary:
	if not activities.has(activity_id):
		return {"ok": false, "reason": "activity_not_found"}
	var act: Dictionary = activities[activity_id]
	if String(act.get("status", "")) != "active":
		return {"ok": false, "reason": "activity_ended"}
	var clean_actor: String = actor_id.strip_edges()
	if clean_actor.is_empty():
		return {"ok": false, "reason": "missing_actor_id"}
	var active_arr: Array = act.get("active_participants", [])
	if active_arr.has(clean_actor):
		return {"ok": false, "reason": "already_joined"}
	if bool(act.get("solo_mode", false)):
		return {"ok": false, "reason": "solo_mode"}
	if int(act.get("open_slots", 0)) <= 0:
		return {"ok": false, "reason": "no_open_slots"}
	var seats: Array = act.get("available_seats", [])
	if not seats.is_empty() and _find_free_seat(act).is_empty():
		return {"ok": false, "reason": "no_free_seat"}
	return {"ok": true, "reason": ""}


func join_activity(
	activity_id: String,
	actor_id: String,
	join_t: float,
	role: String = "participant",
	dish_item: Dictionary = {},
	cooking_service = null
) -> Dictionary:
	var chk: Dictionary = can_join(activity_id, actor_id)
	if not bool(chk.get("ok", false)):
		return chk

	var act: Dictionary = activities[activity_id]
	var clean_actor: String = actor_id.strip_edges()
	var kind: String = String(act.get("kind", ""))

	var servings_taken: int = 0
	if kind in ["shared_meal", "tea_time"] and not dish_item.is_empty():
		if cooking_service != null:
			var sr: Dictionary = cooking_service.take_serving(dish_item, clean_actor)
			if not bool(sr.get("ok", false)):
				return sr
			servings_taken = 1
		else:
			var st_d: Dictionary = dish_item.get("state", {}) if dish_item.get("state", null) is Dictionary else {}
			var left_n: int = int(st_d.get("servings_left", 0))
			if left_n <= 0:
				return {"ok": false, "reason": "no_servings_left"}
			st_d["servings_left"] = left_n - 1
			dish_item["state"] = st_d
			servings_taken = 1

	var seat_uid: String = _find_free_seat(act)
	if not seat_uid.is_empty():
		var seat_map: Dictionary = act["seat_assignments"]
		seat_map[clean_actor] = seat_uid
		act["seat_assignments"] = seat_map

	var active_arr: Array = act["active_participants"]
	active_arr.append(clean_actor)
	act["active_participants"] = active_arr
	act["open_slots"] = maxi(0, int(act.get("open_slots", 0)) - 1)

	var parts_map: Dictionary = act["participants"]
	var windows: Array = parts_map.get(clean_actor, []) if parts_map.get(clean_actor, null) is Array else []
	windows.append({
		"start_t": join_t,
		"end_t": -1.0,
		"role": role,
		"seat_uid": seat_uid,
		"servings_taken": servings_taken,
	})
	parts_map[clean_actor] = windows
	act["participants"] = parts_map

	return {
		"ok": true,
		"activity_id": activity_id,
		"actor_id": clean_actor,
		"seat_uid": seat_uid,
		"servings_taken": servings_taken,
		"activity": act.duplicate(true),
	}


func leave_activity(activity_id: String, actor_id: String, leave_t: float, _reason: String = "left") -> Dictionary:
	if not activities.has(activity_id):
		return {"ok": false, "reason": "activity_not_found"}
	var act: Dictionary = activities[activity_id]
	var clean_actor: String = actor_id.strip_edges()
	var active_arr: Array = act.get("active_participants", [])
	if not active_arr.has(clean_actor):
		return {"ok": false, "reason": "not_participating"}

	active_arr.erase(clean_actor)
	act["active_participants"] = active_arr

	var seat_map: Dictionary = act.get("seat_assignments", {})
	var freed_seat: String = String(seat_map.get(clean_actor, ""))
	seat_map.erase(clean_actor)
	act["seat_assignments"] = seat_map

	var parts_map: Dictionary = act.get("participants", {})
	var windows: Array = parts_map.get(clean_actor, []) if parts_map.get(clean_actor, null) is Array else []
	if not windows.is_empty():
		var last_w: Dictionary = windows[windows.size() - 1]
		if float(last_w.get("end_t", -1.0)) < 0.0:
			last_w["end_t"] = maxf(float(last_w.get("start_t", 0.0)), leave_t)
			windows[windows.size() - 1] = last_w
			parts_map[clean_actor] = windows
			act["participants"] = parts_map

	if active_arr.is_empty():
		act["status"] = "ended"
		act["ended_at"] = leave_t
		act["open_slots"] = 0
	elif not bool(act.get("solo_mode", false)):
		var max_s: int = int(act.get("max_slots", 2))
		act["open_slots"] = mini(max_s - active_arr.size(), int(act.get("open_slots", 0)) + 1)

	return {
		"ok": true,
		"activity_id": activity_id,
		"actor_id": clean_actor,
		"freed_seat": freed_seat,
		"activity_ended": String(act["status"]) == "ended",
		"activity": act.duplicate(true),
	}


func record_activity_event(activity_id: String, t: float, kind: String, actor_id: String, summary: String) -> Dictionary:
	if not activities.has(activity_id):
		return {"ok": false, "reason": "activity_not_found"}
	var act: Dictionary = activities[activity_id]
	var ev: Dictionary = {
		"t": t,
		"kind": kind.strip_edges(),
		"actor_id": actor_id.strip_edges(),
		"summary": summary.strip_edges(),
	}
	var tl: Array = act.get("timeline_events", [])
	tl.append(ev)
	act["timeline_events"] = tl
	return {"ok": true, "event": ev}


func end_activity(activity_id: String, end_t: float) -> Dictionary:
	if not activities.has(activity_id):
		return {"ok": false, "reason": "activity_not_found"}
	var act: Dictionary = activities[activity_id]
	var parts_map: Dictionary = act.get("participants", {})
	for cid_v in parts_map.keys():
		var windows: Array = parts_map[cid_v]
		for i in range(windows.size()):
			var w: Dictionary = windows[i]
			if float(w.get("end_t", -1.0)) < 0.0:
				w["end_t"] = maxf(float(w.get("start_t", 0.0)), end_t)
				windows[i] = w
		parts_map[cid_v] = windows
	act["participants"] = parts_map
	act["active_participants"] = []
	act["seat_assignments"] = {}
	act["open_slots"] = 0
	act["status"] = "ended"
	act["ended_at"] = end_t
	return {"ok": true, "activity": act.duplicate(true)}


func get_participation_windows(activity_id: String, actor_id: String = "") -> Dictionary:
	if not activities.has(activity_id):
		return {}
	var act: Dictionary = activities[activity_id]
	var parts_map: Dictionary = act.get("participants", {})
	var out: Dictionary = {}
	var clean_filter: String = actor_id.strip_edges()
	for cid_v in parts_map.keys():
		var cid: String = String(cid_v)
		if not clean_filter.is_empty() and cid.to_lower() != clean_filter.to_lower():
			continue
		var compact: Array[Dictionary] = []
		for wv in (parts_map[cid_v] as Array):
			if wv is Dictionary:
				var wd: Dictionary = wv
				compact.append({
					"start_t": float(wd.get("start_t", 0.0)),
					"end_t": float(wd.get("end_t", -1.0)),
				})
		out[cid] = compact
	return out


func get_scoped_events_for(activity_id: String, actor_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not activities.has(activity_id):
		return out
	var act: Dictionary = activities[activity_id]
	var parts_map: Dictionary = act.get("participants", {})
	var clean_actor: String = actor_id.strip_edges()
	var matched_key: String = ""
	for k in parts_map.keys():
		if String(k).to_lower() == clean_actor.to_lower():
			matched_key = String(k)
			break
	if matched_key.is_empty():
		return out

	var windows: Array = parts_map[matched_key]
	var tl: Array = act.get("timeline_events", [])
	for ev_v in tl:
		if not (ev_v is Dictionary):
			continue
		var ev: Dictionary = ev_v
		var t_val: float = float(ev.get("t", 0.0))
		var inside: bool = false
		for wv in windows:
			if not (wv is Dictionary):
				continue
			var w: Dictionary = wv
			var st_t: float = float(w.get("start_t", 0.0))
			var en_t: float = float(w.get("end_t", -1.0))
			if t_val >= st_t - 0.0001 and (en_t < 0.0 or t_val <= en_t + 0.0001):
				inside = true
				break
		if inside:
			out.append(ev.duplicate(true))
	return out


func export_state() -> Dictionary:
	return {
		"schema": "mai_valley_shared_activity_v1",
		"activities": activities.duplicate(true),
		"act_seq": _act_seq,
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	_act_seq = maxi(0, int(raw.get("act_seq", 0)))
	if raw.get("activities", null) is Dictionary:
		activities = (raw["activities"] as Dictionary).duplicate(true)
