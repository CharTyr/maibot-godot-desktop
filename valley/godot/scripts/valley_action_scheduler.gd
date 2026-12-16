extends RefCounted
## Mai Valley · 统一动作调度器（面向 preload 使用，不依赖全局 class_name 缓存）
## 统一优先级模型：玩家直接操作 (40) > 极限温和自理 (30) > Agent 租约 (20) > 本地自模拟 (10)。
## 支持替换/追加队列、失败时的直接与传递依赖级联跳过、挂起 Agent 队列恢复，
## 以及严格基于真实活动/命令/姿态（绝不按手持道具猜测）的消费级短状态文案。

signal command_started(actor_id: String, cmd: Dictionary)
signal command_completed(actor_id: String, cmd: Dictionary, outcome: Dictionary)
signal command_failed(actor_id: String, cmd: Dictionary, reason_zh: String)
signal command_cancelled(actor_id: String, cmd: Dictionary, reason: String)
signal queue_changed(actor_id: String)
signal autonomy_resumed(actor_id: String)

const PRIO_PLAYER: int = 40
const PRIO_SELF_CARE: int = 30
const PRIO_AGENT: int = 20
const PRIO_AUTONOMY: int = 10
const PRIO_IDLE: int = 0

const ALLOWED_STATUS_PHRASES: PackedStringArray = [
	"阅读中",
	"准备看书",
	"收书中",
	"钓鱼中",
	"采摘中",
	"浇花中",
	"烹饪中",
	"喝茶中",
	"听歌中",
	"演奏中",
	"绘画中",
	"小坐",
	"散步",
	"休息",
	"发呆",
]

# char_id_lower -> { active_cmd, queue, paused_agent_queue, source_priority, status_phrase, guest_owned }
var _slots: Dictionary = {}
var _cmd_seq: int = 0
var _world_epoch: int = 1
var _seen_requests: Dictionary = {} # "cid|epoch|request_id" -> { fingerprint, result }
var _seen_request_order: Array[String] = []
const MAX_SEEN_REQUESTS: int = 512


func set_world_epoch(epoch: int) -> void:
	_world_epoch = maxi(1, epoch)


func get_world_epoch() -> int:
	return _world_epoch


static func priority_for_source(source: String) -> int:
	match source.strip_edges().to_lower():
		"player":
			return PRIO_PLAYER
		"self_care", "selfcare":
			return PRIO_SELF_CARE
		"agent", "acp", "resident_agent":
			return PRIO_AGENT
		"autonomy", "autonomous", "local_sim":
			return PRIO_AUTONOMY
		_:
			return PRIO_AUTONOMY


static func normalize_source(source: String) -> String:
	match source.strip_edges().to_lower():
		"player":
			return "player"
		"self_care", "selfcare":
			return "self_care"
		"agent", "acp", "resident_agent":
			return "agent"
		_:
			return "autonomy"


func _ensure_slot(actor_id: String) -> Dictionary:
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		_slots[cid] = {
			"active_cmd": {},
			"queue": [],
			"paused_agent_queue": [],
			"source_priority": PRIO_IDLE,
			"status_phrase": "",
			"guest_owned": false,
		}
	return _slots[cid] as Dictionary


func clear_all() -> void:
	_slots.clear()
	_cmd_seq = 0
	_seen_requests.clear()
	_seen_request_order.clear()


func set_guest_owned(actor_id: String, is_guest: bool) -> void:
	var cid: String = actor_id.strip_edges().to_lower()
	if cid.is_empty():
		return
	var slot: Dictionary = _ensure_slot(cid)
	slot["guest_owned"] = is_guest


func is_guest_owned(actor_id: String) -> bool:
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return false
	return bool((_slots[cid] as Dictionary).get("guest_owned", false))


func get_active_priority(actor_id: String) -> int:
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return PRIO_IDLE
	var slot: Dictionary = _slots[cid] as Dictionary
	if (slot.get("active_cmd", {}) as Dictionary).is_empty():
		return PRIO_IDLE
	return int(slot.get("source_priority", PRIO_IDLE))


func get_active_command(actor_id: String) -> Dictionary:
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return {}
	var active: Dictionary = (_slots[cid] as Dictionary).get("active_cmd", {}) as Dictionary
	return active.duplicate(true)


func get_queue(actor_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return out
	var raw_q: Array = (_slots[cid] as Dictionary).get("queue", []) as Array
	for item in raw_q:
		if item is Dictionary:
			out.append((item as Dictionary).duplicate(true))
	return out


func get_paused_agent_queue(actor_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return out
	var raw_q: Array = (_slots[cid] as Dictionary).get("paused_agent_queue", []) as Array
	for item in raw_q:
		if item is Dictionary:
			out.append((item as Dictionary).duplicate(true))
	return out


func set_active_meta(actor_id: String, key: String, value: Variant) -> void:
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return
	var slot: Dictionary = _slots[cid] as Dictionary
	var active: Dictionary = slot.get("active_cmd", {}) as Dictionary
	if active.is_empty():
		return
	var meta: Dictionary = active.get("meta", {}) as Dictionary
	meta[key] = value
	active["meta"] = meta
	slot["active_cmd"] = active
	slot["status_phrase"] = _phrase_for_command(active)


func set_status_phrase_override(actor_id: String, phrase: String) -> void:
	var cid: String = actor_id.strip_edges().to_lower()
	if cid.is_empty():
		return
	var slot: Dictionary = _ensure_slot(cid)
	if phrase.is_empty() or ALLOWED_STATUS_PHRASES.has(phrase):
		slot["status_phrase"] = phrase


func _normalize_cmd(raw_cmd: Dictionary, clean_source: String, prio: int) -> Dictionary:
	var cmd_id: String = String(raw_cmd.get("id", "")).strip_edges()
	if cmd_id.is_empty():
		_cmd_seq += 1
		cmd_id = "cmd_%d" % _cmd_seq
	var meta_v: Variant = raw_cmd.get("meta", {})
	var meta_d: Dictionary = (meta_v as Dictionary).duplicate(true) if meta_v is Dictionary else {}
	var dep_v: Variant = raw_cmd.get("depends_on", "")
	var dep_norm: Variant = ""
	if dep_v is Array:
		var dep_arr: Array[String] = []
		for d_item in (dep_v as Array):
			var ds: String = String(d_item).strip_edges()
			if not ds.is_empty():
				dep_arr.append(ds)
		dep_norm = dep_arr
	else:
		dep_norm = String(dep_v).strip_edges()
	return {
		"id": cmd_id,
		"request_id": String(raw_cmd.get("request_id", "")).strip_edges(),
		"verb": String(raw_cmd.get("verb", "")).strip_edges().to_lower(),
		"target_uid": String(raw_cmd.get("target_uid", "")).strip_edges(),
		"target_pos": raw_cmd.get("target_pos", null),
		"target_scene": String(raw_cmd.get("target_scene", "")).strip_edges(),
		"item_id": String(raw_cmd.get("item_id", "")).strip_edges(),
		"target_actor_id": String(raw_cmd.get("target_actor_id", "")).strip_edges(),
		"depends_on": dep_norm,
		"duration_s": maxf(0.0, float(raw_cmd.get("duration_s", 0.0))),
		"meta": meta_d,
		"label_zh": String(raw_cmd.get("label_zh", "")).strip_edges(),
		"source": clean_source,
		"priority": prio,
	}


static func _request_fingerprint(cid: String, clean_mode: String, norm_cmd: Dictionary) -> String:
	return JSON.stringify({
		"cid": cid,
		"mode": clean_mode,
		"source": norm_cmd.get("source", ""),
		"verb": norm_cmd.get("verb", ""),
		"target_uid": norm_cmd.get("target_uid", ""),
		"target_pos": str(norm_cmd.get("target_pos", "")),
		"target_scene": norm_cmd.get("target_scene", ""),
		"item_id": norm_cmd.get("item_id", ""),
		"target_actor_id": norm_cmd.get("target_actor_id", ""),
		"depends_on": norm_cmd.get("depends_on", ""),
		"duration_s": snappedf(float(norm_cmd.get("duration_s", 0.0)), 0.01),
	})


func _remember_request(req_key: String, fingerprint: String, res: Dictionary) -> void:
	if req_key.is_empty():
		return
	if not _seen_requests.has(req_key):
		_seen_request_order.append(req_key)
	_seen_requests[req_key] = {
		"fingerprint": fingerprint,
		"result": res.duplicate(true),
	}
	while _seen_request_order.size() > MAX_SEEN_REQUESTS:
		var old_k: String = _seen_request_order.pop_front()
		_seen_requests.erase(old_k)


static func _prune_dependents(queue_arr: Array, dropped_ids: Dictionary) -> Dictionary:
	var remaining: Array = queue_arr.duplicate()
	var skipped_cmds: Array[Dictionary] = []
	var skipped_ids: Array[String] = []
	var changed: bool = true
	while changed and not remaining.is_empty():
		changed = false
		var next_rem: Array = []
		for q_item in remaining:
			if not (q_item is Dictionary):
				continue
			var qd: Dictionary = q_item as Dictionary
			if _cmd_depends_on_any(qd, dropped_ids):
				var qid: String = String(qd.get("id", ""))
				if not qid.is_empty():
					dropped_ids[qid] = true
					skipped_ids.append(qid)
				skipped_cmds.append(qd.duplicate(true))
				changed = true
			else:
				next_rem.append(qd)
		remaining = next_rem
	return {
		"remaining": remaining,
		"skipped_ids": skipped_ids,
		"skipped_commands": skipped_cmds,
	}


func submit(
	actor_id: String,
	cmd: Dictionary,
	mode: String = "replace",
	source: String = "player"
) -> Dictionary:
	var cid: String = actor_id.strip_edges().to_lower()
	if cid.is_empty():
		return {"ok": false, "reason": "empty_actor_id", "reason_zh": "未指定居民"}

	var slot: Dictionary = _ensure_slot(cid)
	var target_sc: String = String(cmd.get("target_scene", "")).strip_edges()
	var sc_path: String = String(cmd.get("scene_path", "")).strip_edges()
	if bool(slot.get("guest_owned", false)) or bool(cmd.get("guest_owned", false)) or target_sc.begins_with("guest://") or sc_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_owned", "reason_zh": "不能直接安排访客"}

	var clean_source: String = normalize_source(source)
	var prio: int = priority_for_source(clean_source)
	var clean_mode: String = mode.strip_edges().to_lower()
	if clean_mode != "append":
		clean_mode = "replace"

	var norm_cmd: Dictionary = _normalize_cmd(cmd, clean_source, prio)
	if String(norm_cmd.get("verb", "")).is_empty():
		return {"ok": false, "reason": "empty_verb", "reason_zh": "缺少动作类型"}

	# Optional world_epoch check (reject stale commands from prior sessions/epochs).
	if cmd.has("world_epoch") or cmd.has("epoch"):
		var req_epoch: int = int(cmd.get("world_epoch", cmd.get("epoch", -1)))
		if req_epoch >= 0 and req_epoch != _world_epoch:
			return {
				"ok": false,
				"reason": "stale_epoch",
				"reason_zh": "指令已过期",
				"expected_epoch": _world_epoch,
				"received_epoch": req_epoch,
			}

	# Optional request_id deduplication per (actor_id, world_epoch, request_id).
	var req_id: String = String(norm_cmd.get("request_id", ""))
	var req_key: String = ""
	var req_fp: String = ""
	if not req_id.is_empty():
		req_key = "%s|%d|%s" % [cid, _world_epoch, req_id]
		req_fp = _request_fingerprint(cid, clean_mode, norm_cmd)
		if _seen_requests.has(req_key):
			var prev_entry: Dictionary = _seen_requests[req_key] as Dictionary
			if String(prev_entry.get("fingerprint", "")) == req_fp:
				var replay_res: Dictionary = (prev_entry.get("result", {}) as Dictionary).duplicate(true)
				replay_res["replayed"] = true
				return replay_res
			return {
				"ok": false,
				"reason": "request_id_conflict",
				"reason_zh": "请求编号冲突",
				"request_id": req_id,
			}

	var active: Dictionary = slot.get("active_cmd", {}) as Dictionary
	var cur_prio: int = int(slot.get("source_priority", PRIO_IDLE)) if not active.is_empty() else PRIO_IDLE

	if not active.is_empty() and prio < cur_prio:
		return {
			"ok": false,
			"reason": "higher_priority_active",
			"reason_zh": "正在执行更优先的安排",
			"active_priority": cur_prio,
			"submitted_priority": prio,
		}

	if active.is_empty():
		slot["active_cmd"] = norm_cmd
		slot["source_priority"] = prio
		slot["status_phrase"] = _phrase_for_command(norm_cmd)
		emit_signal("command_started", cid, norm_cmd.duplicate(true))
		emit_signal("queue_changed", cid)
		var res_start: Dictionary = {
			"ok": true,
			"started": true,
			"queued": false,
			"command": norm_cmd.duplicate(true),
			"queue_size": (slot["queue"] as Array).size(),
		}
		_remember_request(req_key, req_fp, res_start)
		return res_start

	if clean_mode == "append":
		var q_app: Array = slot["queue"] as Array
		# Stable priority insertion: high-priority appends never stall behind lower-priority queued items.
		var insert_idx: int = q_app.size()
		for qi in range(q_app.size()):
			var q_item: Variant = q_app[qi]
			if q_item is Dictionary and int((q_item as Dictionary).get("priority", PRIO_AUTONOMY)) < prio:
				insert_idx = qi
				break
		q_app.insert(insert_idx, norm_cmd)
		slot["queue"] = q_app
		emit_signal("queue_changed", cid)
		var res_app: Dictionary = {
			"ok": true,
			"started": false,
			"queued": true,
			"insert_index": insert_idx,
			"command": norm_cmd.duplicate(true),
			"queue_size": q_app.size(),
		}
		_remember_request(req_key, req_fp, res_app)
		return res_app

	# mode == "replace" and prio >= cur_prio
	var preempted_cmd: Dictionary = active.duplicate(true)
	var old_q: Array = slot["queue"] as Array
	var kept_q: Array = []
	var paused_agent: Array = slot["paused_agent_queue"] as Array
	var dropped_ids: Dictionary = {}
	var preserved_preempted: bool = false

	if prio > PRIO_AGENT:
		# Preempting an agent queue preserves pending agent steps so they resume once higher-prio work finishes.
		if cur_prio == PRIO_AGENT and bool((preempted_cmd.get("meta", {}) as Dictionary).get("resumable", false)):
			paused_agent.push_front(preempted_cmd.duplicate(true))
			preserved_preempted = true
		for q_item in old_q:
			if not (q_item is Dictionary):
				continue
			var qd: Dictionary = q_item as Dictionary
			var qp: int = int(qd.get("priority", PRIO_AUTONOMY))
			if qp == PRIO_AGENT:
				paused_agent.append(qd)
			elif qp > prio:
				kept_q.append(qd)
			else:
				var qd_id: String = String(qd.get("id", ""))
				if not qd_id.is_empty():
					dropped_ids[qd_id] = true
	else:
		if clean_source == "agent":
			paused_agent.clear()
		for q_item in old_q:
			if not (q_item is Dictionary):
				continue
			var qd2: Dictionary = q_item as Dictionary
			var qp2: int = int(qd2.get("priority", PRIO_AUTONOMY))
			if qp2 > prio:
				kept_q.append(qd2)
			else:
				var qd2_id: String = String(qd2.get("id", ""))
				if not qd2_id.is_empty():
					dropped_ids[qd2_id] = true

	if not preserved_preempted:
		var prev_id: String = String(preempted_cmd.get("id", ""))
		if not prev_id.is_empty():
			dropped_ids[prev_id] = true

	# Cascade-prune any dependents of cancelled/dropped commands from both kept_q and paused_agent_queue.
	if not dropped_ids.is_empty():
		var pruned_kept: Dictionary = _prune_dependents(kept_q, dropped_ids)
		kept_q = pruned_kept["remaining"] as Array
		var pruned_paused: Dictionary = _prune_dependents(paused_agent, dropped_ids)
		paused_agent = pruned_paused["remaining"] as Array

	slot["paused_agent_queue"] = paused_agent
	slot["queue"] = kept_q
	emit_signal("command_cancelled", cid, preempted_cmd, "preempted_by_" + clean_source)

	slot["active_cmd"] = norm_cmd
	slot["source_priority"] = prio
	slot["status_phrase"] = _phrase_for_command(norm_cmd)
	emit_signal("command_started", cid, norm_cmd.duplicate(true))
	emit_signal("queue_changed", cid)
	var res_rep: Dictionary = {
		"ok": true,
		"started": true,
		"queued": false,
		"preempted": preempted_cmd,
		"command": norm_cmd.duplicate(true),
		"queue_size": kept_q.size(),
	}
	_remember_request(req_key, req_fp, res_rep)
	return res_rep


func pause_agent_queue(actor_id: String, include_active: bool = true) -> Dictionary:
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return {"ok": false, "paused_count": 0}
	var slot: Dictionary = _slots[cid] as Dictionary
	var paused: Array = slot["paused_agent_queue"] as Array
	var added: int = 0
	var active: Dictionary = slot.get("active_cmd", {}) as Dictionary
	if include_active and not active.is_empty() and int(slot.get("source_priority", PRIO_IDLE)) == PRIO_AGENT:
		paused.push_front(active.duplicate(true))
		slot["active_cmd"] = {}
		slot["source_priority"] = PRIO_IDLE
		slot["status_phrase"] = ""
		added += 1
	var rem_q: Array = []
	for q_item in (slot["queue"] as Array):
		if q_item is Dictionary and int((q_item as Dictionary).get("priority", PRIO_AUTONOMY)) == PRIO_AGENT:
			paused.append(q_item)
			added += 1
		else:
			rem_q.append(q_item)
	slot["queue"] = rem_q
	slot["paused_agent_queue"] = paused
	if added > 0:
		emit_signal("queue_changed", cid)
	return {"ok": true, "paused_count": added}


func cancel(actor_id: String, reason: String = "cancelled", clear_paused_agent: bool = false) -> Dictionary:
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return {"ok": true, "had_active": false, "cleared_queue": 0, "cleared_paused_agent": 0}
	var slot: Dictionary = _slots[cid] as Dictionary
	var prev_active: Dictionary = (slot.get("active_cmd", {}) as Dictionary).duplicate(true)
	var prev_q_size: int = (slot.get("queue", []) as Array).size()
	var prev_paused_size: int = (slot.get("paused_agent_queue", []) as Array).size()
	var drop_paused: bool = clear_paused_agent or reason in ["player_stop", "stop", "clear_all"]
	var had_any: bool = (not prev_active.is_empty()) or prev_q_size > 0 or (drop_paused and prev_paused_size > 0)
	slot["active_cmd"] = {}
	slot["queue"] = []
	if drop_paused:
		slot["paused_agent_queue"] = []
	else:
		# Prune paused agent items that depended on the cancelled active command.
		var prev_id: String = String(prev_active.get("id", ""))
		if not prev_id.is_empty():
			var pruned_p: Dictionary = _prune_dependents(slot.get("paused_agent_queue", []) as Array, {prev_id: true})
			slot["paused_agent_queue"] = pruned_p["remaining"]
	slot["source_priority"] = PRIO_IDLE
	slot["status_phrase"] = ""
	if not prev_active.is_empty():
		emit_signal("command_cancelled", cid, prev_active, reason)
	if had_any:
		emit_signal("queue_changed", cid)
		emit_signal("autonomy_resumed", cid)
	return {
		"ok": true,
		"had_active": not prev_active.is_empty(),
		"cancelled_cmd": prev_active,
		"cleared_queue": prev_q_size,
		"cleared_paused_agent": prev_paused_size if drop_paused else 0,
		"reason": reason,
	}


func cancel_command(actor_id: String, cmd_id: String, reason: String = "cancelled") -> Dictionary:
	## Cancel a specific active or queued command and cascade-remove all direct/transitive dependents.
	var cid: String = actor_id.strip_edges().to_lower()
	var target_id: String = cmd_id.strip_edges()
	if not _slots.has(cid) or target_id.is_empty():
		return {"ok": false, "reason": "not_found"}
	var slot: Dictionary = _slots[cid] as Dictionary
	var active: Dictionary = slot.get("active_cmd", {}) as Dictionary
	var dropped_ids: Dictionary = {target_id: true}
	var cancelled_cmd: Dictionary = {}
	var was_active: bool = false

	if not active.is_empty() and String(active.get("id", "")) == target_id:
		was_active = true
		cancelled_cmd = active.duplicate(true)
		slot["active_cmd"] = {}
		slot["source_priority"] = PRIO_IDLE
		slot["status_phrase"] = ""
	else:
		var q_arr: Array = slot.get("queue", []) as Array
		var found_in_q: bool = false
		var new_q: Array = []
		for q_item in q_arr:
			if q_item is Dictionary and String((q_item as Dictionary).get("id", "")) == target_id and not found_in_q:
				cancelled_cmd = (q_item as Dictionary).duplicate(true)
				found_in_q = true
			else:
				new_q.append(q_item)
		slot["queue"] = new_q
		if not found_in_q:
			var p_arr: Array = slot.get("paused_agent_queue", []) as Array
			var found_in_p: bool = false
			var new_p: Array = []
			for p_item in p_arr:
				if p_item is Dictionary and String((p_item as Dictionary).get("id", "")) == target_id and not found_in_p:
					cancelled_cmd = (p_item as Dictionary).duplicate(true)
					found_in_p = true
				else:
					new_p.append(p_item)
			slot["paused_agent_queue"] = new_p
			if not found_in_p:
				return {"ok": false, "reason": "not_found"}

	var pruned_q: Dictionary = _prune_dependents(slot.get("queue", []) as Array, dropped_ids)
	slot["queue"] = pruned_q["remaining"]
	var pruned_p: Dictionary = _prune_dependents(slot.get("paused_agent_queue", []) as Array, dropped_ids)
	slot["paused_agent_queue"] = pruned_p["remaining"]

	var all_skipped: Array[String] = []
	for sid in (pruned_q["skipped_ids"] as Array):
		all_skipped.append(String(sid))
	for sid2 in (pruned_p["skipped_ids"] as Array):
		all_skipped.append(String(sid2))

	emit_signal("command_cancelled", cid, cancelled_cmd, reason)
	var adv: Dictionary = {}
	if was_active:
		adv = _advance_next_or_resume(cid, slot)
	else:
		emit_signal("queue_changed", cid)
	return {
		"ok": true,
		"was_active": was_active,
		"cancelled_cmd": cancelled_cmd,
		"skipped_ids": all_skipped,
		"next_cmd": adv.get("next_cmd", {}),
		"resumed_agent": bool(adv.get("resumed_agent", false)),
		"resumed_autonomy": bool(adv.get("resumed_autonomy", false)),
	}


func complete_active(actor_id: String, outcome: Dictionary = {}) -> Dictionary:
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return {"ok": false, "reason": "no_active_command"}
	var slot: Dictionary = _slots[cid] as Dictionary
	var finished: Dictionary = (slot.get("active_cmd", {}) as Dictionary).duplicate(true)
	if finished.is_empty():
		return {"ok": false, "reason": "no_active_command"}

	slot["active_cmd"] = {}
	slot["source_priority"] = PRIO_IDLE
	slot["status_phrase"] = ""
	emit_signal("command_completed", cid, finished, outcome.duplicate(true))

	var adv: Dictionary = _advance_next_or_resume(cid, slot)
	return {
		"ok": true,
		"completed_cmd": finished,
		"outcome": outcome.duplicate(true),
		"next_cmd": adv.get("next_cmd", {}),
		"resumed_agent": bool(adv.get("resumed_agent", false)),
		"resumed_autonomy": bool(adv.get("resumed_autonomy", false)),
	}


static func _cmd_depends_on_any(cmd: Dictionary, failed_ids: Dictionary) -> bool:
	var dep_v: Variant = cmd.get("depends_on", "")
	if dep_v is String:
		var ds: String = (dep_v as String).strip_edges()
		return (not ds.is_empty()) and failed_ids.has(ds)
	if dep_v is Array:
		for d_item in (dep_v as Array):
			var d_str: String = String(d_item).strip_edges()
			if not d_str.is_empty() and failed_ids.has(d_str):
				return true
	return false


func fail_active(actor_id: String, reason_zh: String) -> Dictionary:
	var cid: String = actor_id.strip_edges().to_lower()
	if not _slots.has(cid):
		return {"ok": false, "reason": "no_active_command"}
	var slot: Dictionary = _slots[cid] as Dictionary
	var failed_cmd: Dictionary = (slot.get("active_cmd", {}) as Dictionary).duplicate(true)
	if failed_cmd.is_empty():
		return {"ok": false, "reason": "no_active_command"}

	var failed_id: String = String(failed_cmd.get("id", ""))
	slot["active_cmd"] = {}
	slot["source_priority"] = PRIO_IDLE
	slot["status_phrase"] = ""
	emit_signal("command_failed", cid, failed_cmd, reason_zh)

	# Direct + transitive dependency cascade removal across remaining queue & paused agent queue.
	var failed_ids: Dictionary = {}
	if not failed_id.is_empty():
		failed_ids[failed_id] = true
	var pruned_q: Dictionary = _prune_dependents(slot.get("queue", []) as Array, failed_ids)
	slot["queue"] = pruned_q["remaining"]
	var pruned_p: Dictionary = _prune_dependents(slot.get("paused_agent_queue", []) as Array, failed_ids)
	slot["paused_agent_queue"] = pruned_p["remaining"]

	var skipped_ids: Array[String] = []
	for sid in (pruned_q["skipped_ids"] as Array):
		skipped_ids.append(String(sid))
	for sid2 in (pruned_p["skipped_ids"] as Array):
		skipped_ids.append(String(sid2))
	var skipped_cmds: Array[Dictionary] = []
	for sc in (pruned_q["skipped_commands"] as Array):
		skipped_cmds.append(sc as Dictionary)
	for sc2 in (pruned_p["skipped_commands"] as Array):
		skipped_cmds.append(sc2 as Dictionary)

	var adv: Dictionary = _advance_next_or_resume(cid, slot)
	return {
		"ok": true,
		"failed_cmd": failed_cmd,
		"reason_zh": reason_zh,
		"skipped_ids": skipped_ids,
		"skipped_commands": skipped_cmds,
		"next_cmd": adv.get("next_cmd", {}),
		"resumed_agent": bool(adv.get("resumed_agent", false)),
		"resumed_autonomy": bool(adv.get("resumed_autonomy", false)),
	}


func _advance_next_or_resume(cid: String, slot: Dictionary) -> Dictionary:
	var q_arr: Array = slot.get("queue", []) as Array
	var resumed_agent: bool = false
	if q_arr.is_empty():
		var paused_agent: Array = slot.get("paused_agent_queue", []) as Array
		if not paused_agent.is_empty():
			q_arr = paused_agent.duplicate()
			slot["paused_agent_queue"] = []
			resumed_agent = true

	if not q_arr.is_empty():
		var next_cmd: Dictionary = q_arr.pop_front() as Dictionary
		slot["queue"] = q_arr
		slot["active_cmd"] = next_cmd
		slot["source_priority"] = int(next_cmd.get("priority", PRIO_AUTONOMY))
		slot["status_phrase"] = _phrase_for_command(next_cmd)
		emit_signal("command_started", cid, next_cmd.duplicate(true))
		emit_signal("queue_changed", cid)
		return {
			"next_cmd": next_cmd.duplicate(true),
			"resumed_agent": resumed_agent,
			"resumed_autonomy": false,
		}

	slot["queue"] = []
	slot["active_cmd"] = {}
	slot["source_priority"] = PRIO_IDLE
	slot["status_phrase"] = ""
	emit_signal("queue_changed", cid)
	emit_signal("autonomy_resumed", cid)
	return {
		"next_cmd": {},
		"resumed_agent": false,
		"resumed_autonomy": true,
	}


static func _phrase_for_reading_phase(phase: String) -> String:
	match phase.strip_edges().to_lower():
		"fetching_book", "seeking_seat":
			return "准备看书"
		"putting_away":
			return "收书中"
		"reading":
			return "阅读中"
		_:
			return "阅读中"


static func _phrase_for_command(cmd: Dictionary) -> String:
	if cmd.is_empty():
		return ""
	var verb: String = String(cmd.get("verb", "")).strip_edges().to_lower()
	var meta: Dictionary = cmd.get("meta", {}) as Dictionary if cmd.get("meta", null) is Dictionary else {}
	match verb:
		"read", "reading":
			return _phrase_for_reading_phase(String(meta.get("reading_phase", "reading")))
		"fish", "fishing":
			return "钓鱼中"
		"forage", "foraging", "harvest":
			return "采摘中"
		"water", "watering", "garden_water":
			return "浇花中"
		"cook", "cooking":
			return "烹饪中"
		"tea", "drink", "culinary_tea":
			return "喝茶中"
		"listen", "musical_stage":
			return "听歌中"
		"play", "perform", "play_music":
			return "演奏中"
		"draw", "paint", "craft_draw":
			return "绘画中"
		"sit", "rest_seat":
			return "小坐"
		"walk", "stroll", "quiet_stroll", "visit_resident", "move":
			return "散步"
		"nap", "sleep", "rest", "self_care_nap", "shelter", "self_care_shelter":
			return "休息"
		"quiet_idle", "idle":
			return "发呆"
		_:
			return ""


func get_status_phrase(
	actor_id: String,
	actor: ValleyResidentActor = null,
	active_activity: Dictionary = {}
) -> String:
	## 严格依据真实进行中的活动、调度命令或当前身体姿态推导消费级短状态（<= 4 字），
	## 绝不根据角色手中道具猜测活动状态。
	if not active_activity.is_empty():
		var act_kind: String = String(active_activity.get("kind", "")).strip_edges().to_lower()
		if act_kind == "reading":
			return _phrase_for_reading_phase(String(active_activity.get("phase", "reading")))
		var from_act: String = _phrase_for_command({"verb": act_kind, "meta": active_activity})
		if not from_act.is_empty():
			return from_act

	var cid: String = actor_id.strip_edges().to_lower()
	if _slots.has(cid):
		var slot: Dictionary = _slots[cid] as Dictionary
		var active_cmd: Dictionary = slot.get("active_cmd", {}) as Dictionary
		if not active_cmd.is_empty():
			var from_cmd: String = _phrase_for_command(active_cmd)
			if not from_cmd.is_empty():
				return from_cmd
		var explicit_phrase: String = String(slot.get("status_phrase", ""))
		if not explicit_phrase.is_empty() and ALLOWED_STATUS_PHRASES.has(explicit_phrase):
			return explicit_phrase

	if actor != null and is_instance_valid(actor):
		if actor.state == ValleyResidentActor.State.WALKING:
			return "散步"
		if actor.is_seated_or_seating():
			return "小坐"
		return "发呆"

	return "发呆"


func export_snapshot() -> Dictionary:
	var out: Dictionary = {}
	for cid in _slots.keys():
		var slot: Dictionary = _slots[cid] as Dictionary
		out[cid] = {
			"active_cmd": (slot.get("active_cmd", {}) as Dictionary).duplicate(true),
			"queue": get_queue(String(cid)),
			"paused_agent_queue": get_paused_agent_queue(String(cid)),
			"source_priority": int(slot.get("source_priority", PRIO_IDLE)),
			"status_phrase": String(slot.get("status_phrase", "")),
			"guest_owned": bool(slot.get("guest_owned", false)),
		}
	return out
