extends RefCounted
## Mai Valley · 多人共享活动服务（preload 安全，不依赖全局 class_name）
## 遵循基础玩法 §3 #6、§14 与 G5-4：
##   - 开放加入 + 零成本拒绝（open_slots、solo_mode 礼貌谢绝）
##   - 全局座位占用表（occupied_seats）防止双人（含跨活动）抢占同一座椅
##   - 共餐分享时严格通过 item_ledger.update_item_state 扣减账本中菜肴的真实 servings_left
##   - 精确维护 participants: {cid: [{start_t, end_t}]}，中途加入的同伴只记录自己的参与窗口，绝不继承此前未参与的动作

const VALID_KINDS: PackedStringArray = [
	"shared_meal",
	"shared_reading",
	"shared_listening",
	"basking",
	"tea_time",
]

var activities: Dictionary = {} # activity_id -> activity dict
var occupied_seats: Dictionary = {} # seat_uid -> {activity_id, actor_id}
var _act_seq: int = 0


func clear() -> void:
	activities.clear()
	occupied_seats.clear()
	_act_seq = 0


func get_activity(activity_id: String) -> Dictionary:
	if activities.has(activity_id):
		return (activities[activity_id] as Dictionary).duplicate(true)
	return {}


func is_seat_occupied(seat_uid: String) -> bool:
	var suid: String = seat_uid.strip_edges()
	return not suid.is_empty() and occupied_seats.has(suid)


func get_seat_occupant(seat_uid: String) -> String:
	var suid: String = seat_uid.strip_edges()
	if not occupied_seats.has(suid):
		return ""
	return String((occupied_seats[suid] as Dictionary).get("actor_id", ""))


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


func _find_free_seat_from_list(seats: Array, local_assigned: Dictionary = {}) -> String:
	if seats.is_empty():
		return ""
	var local_occ: Dictionary = {}
	for sv in local_assigned.values():
		local_occ[String(sv)] = true
	for seat_v in seats:
		var suid: String = String(seat_v).strip_edges()
		if suid.is_empty():
			continue
		if local_occ.has(suid) or occupied_seats.has(suid):
			continue
		return suid
	return ""


func _find_free_seat(act: Dictionary) -> String:
	var seats: Array = act.get("available_seats", []) if act.get("available_seats", null) is Array else []
	var assigned: Dictionary = act.get("seat_assignments", {}) if act.get("seat_assignments", null) is Dictionary else {}
	return _find_free_seat_from_list(seats, assigned)


func _consume_shared_serving(
	dish_item_id: String,
	dish_item: Dictionary,
	eater_id: String,
	cooking_service,
	item_ledger
) -> Dictionary:
	var iid: String = dish_item_id.strip_edges()
	if iid.is_empty():
		iid = String(dish_item.get("item_id", "")).strip_edges()

	if item_ledger != null and not iid.is_empty():
		var real_it: Dictionary = item_ledger.get_item(iid)
		if real_it.is_empty():
			return {"ok": false, "reason": "dish_not_found"}
		if cooking_service != null:
			var sr: Dictionary = cooking_service.take_serving(real_it, eater_id, item_ledger)
			if not bool(sr.get("ok", false)):
				return sr
			if not dish_item.is_empty():
				dish_item["state"] = ((sr["item"] as Dictionary).get("state", {}) as Dictionary).duplicate(true)
			return {"ok": true, "servings_left": int(sr.get("servings_left", 0))}
		var st_l: Dictionary = (real_it.get("state", {}) as Dictionary).duplicate(true) if real_it.get("state", null) is Dictionary else {}
		var left_l: int = int(st_l.get("servings_left", 0))
		if left_l <= 0:
			return {"ok": false, "reason": "no_servings_left"}
		var eaten_l: Array = (st_l.get("eaten_by", []) as Array).duplicate() if st_l.get("eaten_by", null) is Array else []
		eaten_l.append(eater_id.strip_edges())
		var up_r: Dictionary = item_ledger.update_item_state(iid, {
			"servings_left": left_l - 1,
			"eaten_by": eaten_l,
		}, "")
		if not bool(up_r.get("ok", false)):
			return {"ok": false, "reason": String(up_r.get("reason", "update_serving_failed"))}
		if not dish_item.is_empty():
			dish_item["state"] = ((up_r["item"] as Dictionary).get("state", {}) as Dictionary).duplicate(true)
		return {"ok": true, "servings_left": left_l - 1}

	if dish_item.is_empty():
		return {"ok": true, "servings_left": -1}
	if cooking_service != null:
		return cooking_service.take_serving(dish_item, eater_id, null)
	var st_d: Dictionary = dish_item.get("state", {}) if dish_item.get("state", null) is Dictionary else {}
	var left_n: int = int(st_d.get("servings_left", 0))
	if left_n <= 0:
		return {"ok": false, "reason": "no_servings_left"}
	st_d["servings_left"] = left_n - 1
	dish_item["state"] = st_d
	return {"ok": true, "servings_left": left_n - 1}


func create_activity(
	params: Dictionary,
	dish_item: Dictionary = {},
	cooking_service = null,
	item_ledger = null
) -> Dictionary:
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

	var host_seat: String = ""
	if not seats.is_empty():
		host_seat = _find_free_seat_from_list(seats, {})
		if host_seat.is_empty():
			return {"ok": false, "reason": "no_free_seat"}

	var dish_id: String = String(params.get("dish_item_id", dish_item.get("item_id", ""))).strip_edges()
	var host_servings: int = 0
	if kind in ["shared_meal", "tea_time"] and (not dish_item.is_empty() or (item_ledger != null and not dish_id.is_empty())) and bool(params.get("host_takes_serving", true)):
		var sr: Dictionary = _consume_shared_serving(dish_id, dish_item, host_id, cooking_service, item_ledger)
		if not bool(sr.get("ok", false)):
			return sr
		host_servings = 1

	var max_slots: int = maxi(1, int(params.get("max_slots", maxi(2, seats.size()))))
	var open_slots: int = int(params.get("open_slots", 0 if solo_mode else maxi(0, max_slots - 1)))
	if solo_mode:
		open_slots = 0

	_act_seq += 1
	var act_id: String = String(params.get("activity_id", "shared_%s_%03d" % [kind, _act_seq]))
	var seat_map: Dictionary = {}
	if not host_seat.is_empty():
		seat_map[host_id] = host_seat
		occupied_seats[host_seat] = {"activity_id": act_id, "actor_id": host_id}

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
		"dish_item_id": dish_id,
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
		"diner_state": {},
		"timeline_events": [],
	}
	activities[act_id] = act
	return {"ok": true, "activity_id": act_id, "seat_uid": host_seat, "activity": act.duplicate(true)}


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
	cooking_service = null,
	item_ledger = null,
	defer_serving: bool = false
) -> Dictionary:
	var chk: Dictionary = can_join(activity_id, actor_id)
	if not bool(chk.get("ok", false)):
		return chk

	var act: Dictionary = activities[activity_id]
	var clean_actor: String = actor_id.strip_edges()
	var kind: String = String(act.get("kind", ""))
	var dish_id: String = String(act.get("dish_item_id", dish_item.get("item_id", ""))).strip_edges()

	var seat_uid: String = _find_free_seat(act)
	var seats: Array = act.get("available_seats", [])
	if not seats.is_empty() and seat_uid.is_empty():
		return {"ok": false, "reason": "no_free_seat"}

	var servings_taken: int = 0
	if not defer_serving and kind in ["shared_meal", "tea_time"] and (not dish_item.is_empty() or (item_ledger != null and not dish_id.is_empty())):
		var sr: Dictionary = _consume_shared_serving(dish_id, dish_item, clean_actor, cooking_service, item_ledger)
		if not bool(sr.get("ok", false)):
			return sr
		servings_taken = 1

	if not seat_uid.is_empty():
		var seat_map: Dictionary = act["seat_assignments"]
		seat_map[clean_actor] = seat_uid
		act["seat_assignments"] = seat_map
		occupied_seats[seat_uid] = {"activity_id": activity_id, "actor_id": clean_actor}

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


func take_serving(
	activity_id: String,
	actor_id: String,
	dish_item: Dictionary = {},
	cooking_service = null,
	item_ledger = null
) -> Dictionary:
	if not activities.has(activity_id):
		return {"ok": false, "reason": "activity_not_found"}
	var act: Dictionary = activities[activity_id]
	if String(act.get("status", "")) != "active":
		return {"ok": false, "reason": "activity_ended"}
	var clean_actor: String = actor_id.strip_edges()
	if clean_actor.is_empty():
		return {"ok": false, "reason": "missing_actor_id"}
	var dish_id: String = String(act.get("dish_item_id", dish_item.get("item_id", ""))).strip_edges()
	var sr: Dictionary = _consume_shared_serving(dish_id, dish_item, clean_actor, cooking_service, item_ledger)
	if not bool(sr.get("ok", false)):
		return sr
	var parts_map: Dictionary = act.get("participants", {})
	var windows: Array = parts_map.get(clean_actor, []) if parts_map.get(clean_actor, null) is Array else []
	if not windows.is_empty():
		var last_w: Dictionary = windows[windows.size() - 1]
		last_w["servings_taken"] = int(last_w.get("servings_taken", 0)) + 1
		windows[windows.size() - 1] = last_w
		parts_map[clean_actor] = windows
		act["participants"] = parts_map
	return {
		"ok": true,
		"activity_id": activity_id,
		"actor_id": clean_actor,
		"servings_left": int(sr.get("servings_left", -1)),
	}


func set_diner_state(activity_id: String, actor_id: String, state_dict: Dictionary) -> void:
	if not activities.has(activity_id):
		return
	var act: Dictionary = activities[activity_id]
	var ds: Dictionary = act.get("diner_state", {}) if act.get("diner_state", null) is Dictionary else {}
	ds[actor_id.strip_edges()] = state_dict.duplicate(true)
	act["diner_state"] = ds


func get_diner_states(activity_id: String) -> Dictionary:
	if not activities.has(activity_id):
		return {}
	var act: Dictionary = activities[activity_id]
	var ds: Dictionary = act.get("diner_state", {}) if act.get("diner_state", null) is Dictionary else {}
	return ds.duplicate(true)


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
	if not freed_seat.is_empty() and occupied_seats.has(freed_seat):
		var occ_info: Dictionary = occupied_seats[freed_seat]
		if String(occ_info.get("activity_id", "")) == activity_id:
			occupied_seats.erase(freed_seat)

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


func leave_all_for_actor(actor_id: String, leave_t: float = 0.0) -> Array[String]:
	var left_ids: Array[String] = []
	var clean_actor: String = actor_id.strip_edges()
	var keys: Array = activities.keys()
	keys.sort()
	for k in keys:
		var aid: String = String(k)
		var act: Dictionary = activities[aid]
		if String(act.get("status", "")) != "active":
			continue
		var active_arr: Array = act.get("active_participants", [])
		if active_arr.has(clean_actor):
			var lr: Dictionary = leave_activity(aid, clean_actor, leave_t, "resident_removed")
			if bool(lr.get("ok", false)):
				left_ids.append(aid)
	return left_ids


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
	var seat_map: Dictionary = act.get("seat_assignments", {})
	for sv in seat_map.values():
		var suid: String = String(sv)
		if occupied_seats.has(suid) and String((occupied_seats[suid] as Dictionary).get("activity_id", "")) == activity_id:
			occupied_seats.erase(suid)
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
		"occupied_seats": occupied_seats.duplicate(true),
		"act_seq": _act_seq,
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	_act_seq = maxi(0, int(raw.get("act_seq", 0)))
	if raw.get("activities", null) is Dictionary:
		activities = (raw["activities"] as Dictionary).duplicate(true)
		for aid_k in activities.keys():
			var act_i: Dictionary = activities[aid_k]
			if act_i.get("diner_state", null) is Dictionary:
				var ds_i: Dictionary = act_i["diner_state"] as Dictionary
				for d_cid in ds_i.keys():
					if ds_i[d_cid] is Dictionary and String((ds_i[d_cid] as Dictionary).get("state", "")) == "WALKING":
						(ds_i[d_cid] as Dictionary)["state"] = "ABANDONED"
						var sm_i: Dictionary = act_i.get("seat_assignments", {}) if act_i.get("seat_assignments", null) is Dictionary else {}
						var freed_s: String = String(sm_i.get(d_cid, ""))
						sm_i.erase(d_cid)
						act_i["seat_assignments"] = sm_i
						if not freed_s.is_empty():
							occupied_seats.erase(freed_s)
						var act_p: Array = act_i.get("active_participants", []) as Array
						act_p.erase(d_cid)
						act_i["active_participants"] = act_p
				act_i["diner_state"] = ds_i
	if raw.get("occupied_seats", null) is Dictionary:
		occupied_seats = (raw["occupied_seats"] as Dictionary).duplicate(true)
	else:
		# 从活跃活动重建全局座位占用表
		for aid_v in activities.keys():
			var act: Dictionary = activities[aid_v]
			if String(act.get("status", "")) != "active":
				continue
			var sm: Dictionary = act.get("seat_assignments", {}) if act.get("seat_assignments", null) is Dictionary else {}
			for cid_v in sm.keys():
				var suid: String = String(sm[cid_v]).strip_edges()
				if not suid.is_empty():
					occupied_seats[suid] = {"activity_id": String(aid_v), "actor_id": String(cid_v)}
