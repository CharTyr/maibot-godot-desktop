extends RefCounted
class_name IsleHarborWakeThrottler
## Phase 3 Spatial Earshot MaiBot-Style Agent Wake Throttler & Speech-Generation Preemption.
##   - Tracks player speech_gen counter for strict mutual exclusion between player typing/speaking
##     and in-flight external Agent replies (stale expected_gen -> preempted_by_player).
##   - Maintains 48-entry earshot context ring, per-peer recent heard lines (5/peer for IslePassportModal),
##     and acquaintance summaries (for Harbor return IsleDailyLife facts & Agent recognition).
##   - Implements MaiBot-aligned debounce batching (2.5-6.0s adaptive, <=10.0s hard cap),
##     view-lottery (base 0.38 * 0.45^talk_debt -> 0 LLM tokens on miss), 8.0s post-speech cooldown,
##     45s natural talk-debt decay, targeted priority (1.2s bypass w/ 3-in-15s burst guard -> 6.0s cooldown),
##     and native maibot_companion zero-double-debounce direct pass-through.

const MAX_HEARD_RING: int = 48
const MAX_PEER_HEARD_LINES: int = 5
const PLAYER_TYPING_GUARD_SEC: float = 3.5
const PLAYER_SPOKE_GUARD_SEC: float = 2.0
const DEBOUNCE_MIN_SEC: float = 2.5
const DEBOUNCE_MAX_SEC: float = 6.0
const DEBOUNCE_HARD_CAP_SEC: float = 10.0
const TARGETED_DEBOUNCE_SEC: float = 1.2
const AGENT_POST_SPEECH_COOLDOWN_SEC: float = 8.0
const TALK_DEBT_DECAY_SEC: float = 45.0
const VIEW_LOTTERY_BASE_PROB: float = 0.38
const VIEW_LOTTERY_DEBT_FACTOR: float = 0.45
const TARGETED_BURST_WINDOW_SEC: float = 15.0
const TARGETED_BURST_LIMIT: int = 3
const TARGETED_BURST_COOLDOWN_SEC: float = 6.0
const TABLETOP_PRIORITY_KINDS: PackedStringArray = ["table_turn_mine", "table_invite"]
const TABLETOP_DEBOUNCE_SEC: float = 1.2
const TABLETOP_DEBOUNCE_HARD_CAP_SEC: float = 3.0
const MAX_PENDING_TABLETOP_EVENTS: int = 16

var speech_gen: int = 0
var sim_now_sec: float = -1.0 # Deterministic test/simulation clock override (< 0 uses engine ticks)

var _player_typing_until_sec: float = -1.0
var _player_guard_until_sec: float = -1.0

var _heard_ring: Array[Dictionary] = []
var _peer_heard_lines: Dictionary = {} # fp_id -> Array[Dictionary]
var _acquaintances: Dictionary = {} # fp_id -> {fp_id, name, home_name, heard_count}

var _pending_batch: Array[Dictionary] = []
var _batch_first_sec: float = -1.0
var _batch_last_sec: float = -1.0
var _batch_due_sec: float = -1.0
var _batch_is_targeted: bool = false
var _batch_speech_gen: int = 0

var _pending_tabletop_events: Array[Dictionary] = []
var _tabletop_first_sec: float = -1.0
var _tabletop_due_sec: float = -1.0
var _tabletop_speech_gen: int = 0
var _tabletop_blocked_fps: Dictionary = {} # fp_lower -> true
var _tabletop_blocklist_checker: Callable = Callable()
var _tabletop_takeover_gens: Dictionary = {} # table_id -> min_valid_control_gen (inclusive)
var _tabletop_human_controlled: Dictionary = {} # table_id -> true while human holds seat

var _talk_debt: int = 0
var _last_debt_decay_sec: float = -1.0
var _agent_cooldown_until_sec: float = -1.0
var _agent_recent_speech_times: Array[float] = []
var _targeted_cooldown_until_sec: float = -1.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _deterministic_seeded: bool = false
var _direct_event_seq: int = 0


func _init() -> void:
	_rng.randomize()


func set_deterministic_rng_seed(p_seed: int) -> void:
	_rng.seed = p_seed
	_deterministic_seeded = true


func reset() -> void:
	speech_gen = 0
	_player_typing_until_sec = -1.0
	_player_guard_until_sec = -1.0
	_heard_ring.clear()
	_peer_heard_lines.clear()
	_acquaintances.clear()
	_clear_pending_batch()
	_clear_pending_tabletop_events()
	_tabletop_takeover_gens.clear()
	_tabletop_human_controlled.clear()
	_talk_debt = 0
	_last_debt_decay_sec = -1.0
	_agent_cooldown_until_sec = -1.0
	_agent_recent_speech_times.clear()
	_targeted_cooldown_until_sec = -1.0


func set_tabletop_blocklist_checker(cb: Callable) -> void:
	_tabletop_blocklist_checker = cb


func set_tabletop_blocked_fps(fps: Array) -> void:
	_tabletop_blocked_fps.clear()
	for fv in fps:
		var clean := String(fv).strip_edges().to_lower()
		if not clean.is_empty():
			_tabletop_blocked_fps[clean] = true


func _is_tabletop_peer_blocked(peer_fp: String) -> bool:
	var clean := peer_fp.strip_edges().to_lower()
	if clean.is_empty():
		return false
	if _tabletop_blocked_fps.has(clean):
		return true
	if _tabletop_blocklist_checker.is_valid():
		return bool(_tabletop_blocklist_checker.call(clean))
	return false


func _clear_pending_tabletop_events() -> void:
	_pending_tabletop_events.clear()
	_tabletop_first_sec = -1.0
	_tabletop_due_sec = -1.0
	_tabletop_speech_gen = speech_gen


func clear_pending_tabletop_events() -> void:
	_clear_pending_tabletop_events()


func has_pending_tabletop_events() -> bool:
	return not _pending_tabletop_events.is_empty()


func get_pending_tabletop_event_count() -> int:
	return _pending_tabletop_events.size()


func notify_tabletop_player_takeover(table_id: String, control_gen: int = -1, human_controlled: bool = true) -> void:
	## Called when human player takes over a tabletop seat from the Agent:
	## immediately drops queued turn wakes for that table and blocks stale control_gen events.
	var tid := table_id.strip_edges()
	if tid.is_empty():
		return
	if control_gen >= 0:
		_tabletop_takeover_gens[tid] = maxi(int(_tabletop_takeover_gens.get(tid, 0)), control_gen)
	if human_controlled:
		_tabletop_human_controlled[tid] = true
	else:
		_tabletop_human_controlled.erase(tid)
	var kept: Array[Dictionary] = []
	for ev in _pending_tabletop_events:
		if String(ev.get("kind", "")) == "table_turn_mine" and String(ev.get("table_id", "")) == tid:
			continue
		kept.append(ev)
	_pending_tabletop_events = kept
	if _pending_tabletop_events.is_empty():
		_tabletop_first_sec = -1.0
		_tabletop_due_sec = -1.0


func clear_tabletop_player_takeover(table_id: String) -> void:
	var tid := table_id.strip_edges()
	if tid.is_empty():
		return
	_tabletop_human_controlled.erase(tid)


func record_tabletop_event(kind: String, payload: Dictionary, now_sec: float = -1.0) -> Dictionary:
	## Priority wake channel for Harbor tabletop turns (`table_turn_mine`) & invites (`table_invite`):
	##   - Fast 1.2s debounce (like @mention), NEVER dropped by ordinary earshot view-lottery or chat cooldown.
	##   - Strictly enforces blocklist filtering, player speech_gen preemption, and human seat takeover guards.
	var clean_kind := kind.strip_edges().to_lower()
	if not (clean_kind in TABLETOP_PRIORITY_KINDS):
		return {"accepted": false, "reason": "unsupported_tabletop_event", "queued": false}

	if bool(payload.get("blocked", false)) or bool(payload.get("is_blocked", false)):
		return {"accepted": false, "reason": "blocked", "queued": false}
	for fp_k in ["from_fp", "from_id", "inviter_fp", "host_fp"]:
		var fp_v := String(payload.get(fp_k, "")).strip_edges()
		if not fp_v.is_empty() and _is_tabletop_peer_blocked(fp_v):
			return {"accepted": false, "reason": "blocked", "queued": false}

	var tid := String(payload.get("table_id", "")).strip_edges()
	if bool(payload.get("player_taken_over", false)) or bool(payload.get("human_controlled", false)):
		return {"accepted": false, "reason": "preempted_by_player", "speech_gen": speech_gen, "queued": false}
	if payload.has("expected_speech_gen"):
		var exp_sg := int(payload["expected_speech_gen"])
		if exp_sg >= 0 and exp_sg != speech_gen:
			return {"accepted": false, "reason": "preempted_by_player", "speech_gen": speech_gen, "queued": false}
	if clean_kind == "table_turn_mine" and not tid.is_empty():
		if bool(_tabletop_human_controlled.get(tid, false)):
			return {"accepted": false, "reason": "preempted_by_player", "speech_gen": speech_gen, "queued": false}
		if _tabletop_takeover_gens.has(tid) and payload.has("control_gen"):
			if int(payload["control_gen"]) < int(_tabletop_takeover_gens[tid]):
				return {"accepted": false, "reason": "preempted_by_player", "speech_gen": speech_gen, "queued": false}

	var t := _resolve_now(now_sec)
	if _pending_tabletop_events.is_empty():
		_tabletop_first_sec = t
		_tabletop_speech_gen = speech_gen
	else:
		_tabletop_speech_gen = speech_gen

	var inv_id := String(payload.get("invite_id", "")).strip_edges()
	var ev_rec := {
		"kind": clean_kind,
		"table_id": tid,
		"state_rev": int(payload.get("state_rev", 0)),
		"control_gen": int(payload.get("control_gen", 0)),
		"invite_id": inv_id,
		"from_fp": String(payload.get("from_fp", payload.get("from_id", ""))).strip_edges(),
		"payload": payload.duplicate(true),
		"ts_sec": t,
	}

	# Coalesce duplicate turn notifications for the same table or duplicate invite_id in window
	var replaced := false
	for i in range(_pending_tabletop_events.size()):
		var prev: Dictionary = _pending_tabletop_events[i]
		if clean_kind == "table_turn_mine" and String(prev.get("kind", "")) == "table_turn_mine" and not tid.is_empty() and String(prev.get("table_id", "")) == tid:
			_pending_tabletop_events[i] = ev_rec
			replaced = true
			break
		if clean_kind == "table_invite" and String(prev.get("kind", "")) == "table_invite" and not inv_id.is_empty() and String(prev.get("invite_id", "")) == inv_id:
			_pending_tabletop_events[i] = ev_rec
			replaced = true
			break
	if not replaced:
		_pending_tabletop_events.append(ev_rec)
		while _pending_tabletop_events.size() > MAX_PENDING_TABLETOP_EVENTS:
			_pending_tabletop_events.pop_front()

	var hard_cap := _tabletop_first_sec + TABLETOP_DEBOUNCE_HARD_CAP_SEC
	var desired_due := minf(t + TABLETOP_DEBOUNCE_SEC, hard_cap)
	_tabletop_due_sec = maxf(desired_due, maxf(_player_guard_until_sec, _player_typing_until_sec))
	return {
		"accepted": true,
		"kind": clean_kind,
		"queued": true,
		"priority": "high",
		"bypassed_lottery": true,
		"speech_gen": speech_gen,
		"due_sec": _tabletop_due_sec,
		"pending_count": _pending_tabletop_events.size(),
	}


func _resolve_now(now_sec: float) -> float:
	if now_sec >= 0.0:
		return now_sec
	if sim_now_sec >= 0.0:
		return sim_now_sec
	return float(Time.get_ticks_msec()) * 0.001


func _clear_pending_batch() -> void:
	_pending_batch.clear()
	_batch_first_sec = -1.0
	_batch_last_sec = -1.0
	_batch_due_sec = -1.0
	_batch_is_targeted = false
	_batch_speech_gen = speech_gen


func clear_pending_batch() -> void:
	_clear_pending_batch()


func _decay_talk_debt(t: float) -> void:
	if _talk_debt <= 0:
		_last_debt_decay_sec = t
		return
	if _last_debt_decay_sec < 0.0:
		_last_debt_decay_sec = t
		return
	var elapsed := t - _last_debt_decay_sec
	if elapsed >= TALK_DEBT_DECAY_SEC:
		var steps := int(floor(elapsed / TALK_DEBT_DECAY_SEC))
		_talk_debt = maxi(0, _talk_debt - steps)
		_last_debt_decay_sec += float(steps) * TALK_DEBT_DECAY_SEC


func _prune_agent_burst_window(t: float) -> void:
	var cutoff := t - TARGETED_BURST_WINDOW_SEC
	var kept: Array[float] = []
	for ts in _agent_recent_speech_times:
		if ts >= cutoff and ts <= t + 0.001:
			kept.append(ts)
	_agent_recent_speech_times = kept


func _count_recent_peer_heard(t: float, window_sec: float) -> int:
	var cnt := 0
	var cutoff := t - window_sec
	for i in range(_heard_ring.size() - 1, -1, -1):
		var ev: Dictionary = _heard_ring[i]
		if float(ev.get("ts_sec", -999999.0)) < cutoff:
			break
		if not bool(ev.get("is_self", false)):
			cnt += 1
	return cnt


static func _format_utc8_hm_from_ms(ts_ms: int) -> String:
	if ts_ms <= 0:
		return ""
	var local_sec := int(ts_ms / 1000) + 28800
	var dt := Time.get_datetime_dict_from_unix_time(local_sec)
	return "%02d:%02d" % [int(dt.get("hour", 0)), int(dt.get("minute", 0))]


static func _is_message_targeted_to_me(text: String, target_fp: String, my_fp_id: String, my_name: String) -> bool:
	var clean_my_fp := my_fp_id.strip_edges()
	if not clean_my_fp.is_empty() and target_fp == clean_my_fp:
		return true
	var clean_nm := my_name.strip_edges()
	if clean_nm.is_empty():
		return false
	var txt_l := text.to_lower()
	var nm_l := clean_nm.to_lower()
	if ("@" + nm_l) in txt_l or ("＠" + nm_l) in txt_l:
		return true
	if txt_l.begins_with(nm_l):
		return true
	if nm_l in txt_l:
		for cue: String in ["?", "？", "吗", "呢", "呀", "啊", "吧", "你好", "嗨", "哈喽", "在吗", "一起", "请问", "：", ":", "，", ","]:
			if cue in txt_l:
				return true
	return false


func notify_player_typing(now_sec: float = -1.0) -> Dictionary:
	var t := _resolve_now(now_sec)
	speech_gen += 1
	_clear_pending_batch()
	_clear_pending_tabletop_events()
	_player_typing_until_sec = t + PLAYER_TYPING_GUARD_SEC
	_player_guard_until_sec = maxf(_player_guard_until_sec, _player_typing_until_sec)
	return {
		"ok": true,
		"speech_gen": speech_gen,
		"guard_until_sec": _player_guard_until_sec,
	}


func notify_player_spoke(text: String, target_fp: String = "", now_sec: float = -1.0) -> Dictionary:
	var t := _resolve_now(now_sec)
	speech_gen += 1
	_clear_pending_batch()
	_clear_pending_tabletop_events()
	_player_typing_until_sec = -1.0
	_player_guard_until_sec = t + PLAYER_SPOKE_GUARD_SEC
	return {
		"kind": "harbor_player_spoke",
		"speech_gen": speech_gen,
		"text": text.strip_edges(),
		"target_fp": target_fp.strip_edges(),
	}


func validate_agent_speech(expected_gen: int = -1, now_sec: float = -1.0) -> Dictionary:
	var t := _resolve_now(now_sec)
	if t < _player_typing_until_sec:
		return {"ok": false, "reason": "preempted_by_player", "speech_gen": speech_gen}
	if expected_gen >= 0:
		if expected_gen != speech_gen:
			return {"ok": false, "reason": "preempted_by_player", "speech_gen": speech_gen}
	elif t < _player_guard_until_sec:
		return {"ok": false, "reason": "preempted_by_player", "speech_gen": speech_gen}
	return {"ok": true, "speech_gen": speech_gen}


func notify_agent_spoke(now_sec: float = -1.0) -> void:
	var t := _resolve_now(now_sec)
	_decay_talk_debt(t)
	_talk_debt += 1
	_last_debt_decay_sec = t
	_agent_cooldown_until_sec = maxf(_agent_cooldown_until_sec, t + AGENT_POST_SPEECH_COOLDOWN_SEC)
	_agent_recent_speech_times.append(t)
	_prune_agent_burst_window(t)
	if _agent_recent_speech_times.size() >= TARGETED_BURST_LIMIT:
		_targeted_cooldown_until_sec = maxf(_targeted_cooldown_until_sec, t + TARGETED_BURST_COOLDOWN_SEC)


func ingest_earshot_chat(
	msg: Dictionary,
	my_fp_id: String,
	my_name: String,
	is_blocked: bool,
	has_maibot_companion_stream: bool,
	has_generic_agent: bool,
	now_sec: float = -1.0
) -> Dictionary:
	if is_blocked:
		return {"accepted": false, "reason": "blocked", "maibot_direct": false, "queued": false}
	var msg_t := String(msg.get("t", "chat")).strip_edges().to_lower()
	if msg_t == "murmur" or (not msg_t.is_empty() and msg_t != "chat"):
		return {"accepted": false, "reason": "murmur_ignored", "maibot_direct": false, "queued": false}
	var text := String(msg.get("text", "")).strip_edges()
	if text.is_empty():
		return {"accepted": false, "reason": "empty_text", "maibot_direct": false, "queued": false}

	var t := _resolve_now(now_sec)
	var from_fp := String(msg.get("from_fp", "")).strip_edges()
	var from_name := String(msg.get("from_name", msg.get("name", ""))).strip_edges()
	var from_home := String(msg.get("from_home", msg.get("home_name", msg.get("home", "")))).strip_edges()
	var target_fp := String(msg.get("target_fp", "")).strip_edges()
	var msg_id := String(msg.get("msg_id", "")).strip_edges()
	var time_hm := String(msg.get("time_hm", "")).strip_edges()
	if time_hm.is_empty() and msg.has("ts_ms"):
		var raw_ts: Variant = msg["ts_ms"]
		if raw_ts is int or raw_ts is float:
			time_hm = _format_utc8_hm_from_ms(int(raw_ts))

	var clean_my_fp := my_fp_id.strip_edges()
	var is_self := (not clean_my_fp.is_empty() and from_fp == clean_my_fp)
	var disp_name := from_name
	if disp_name.is_empty():
		disp_name = my_name.strip_edges() if (is_self and not my_name.strip_edges().is_empty()) else "海港旅人"
	var is_targeted := false if is_self else _is_message_targeted_to_me(text, target_fp, clean_my_fp, my_name)

	var entry := {
		"msg_id": msg_id,
		"from_fp": from_fp,
		"from_name": disp_name,
		"from_home": from_home,
		"text": text,
		"target_fp": target_fp,
		"time_hm": time_hm,
		"ts_sec": t,
		"is_self": is_self,
		"is_targeted": is_targeted,
	}

	_heard_ring.append(entry)
	while _heard_ring.size() > MAX_HEARD_RING:
		_heard_ring.pop_front()

	# Self-echo is recorded into context ring ONLY — never wakes self or pollutes peer cards!
	if is_self:
		return {
			"accepted": true,
			"self_echo": true,
			"recorded": true,
			"is_targeted": false,
			"maibot_direct": false,
			"queued": false,
		}

	if not from_fp.is_empty():
		var peer_lines: Array = _peer_heard_lines.get(from_fp, []) as Array
		peer_lines.append({
			"text": text,
			"time_hm": time_hm,
			"ts_sec": t,
		})
		while peer_lines.size() > MAX_PEER_HEARD_LINES:
			peer_lines.pop_front()
		_peer_heard_lines[from_fp] = peer_lines

		var acq: Dictionary = _acquaintances.get(from_fp, {
			"fp_id": from_fp,
			"name": disp_name,
			"home_name": from_home,
			"heard_count": 0,
		}) as Dictionary
		if not from_name.is_empty():
			acq["name"] = from_name
		if not from_home.is_empty():
			acq["home_name"] = from_home
		acq["heard_count"] = int(acq.get("heard_count", 0)) + 1
		_acquaintances[from_fp] = acq

	# Native maibot_companion stream bypasses double-debounce and receives direct earshot events!
	# When coexisting with a leased generic external Agent, deliver a passive direct event for
	# maibot_companion (with unique object_id to prevent passive coalescing loss) AND still queue
	# the debounced view-lottery batch for the leased generic Agent!
	var maibot_direct := false
	var maibot_priority := "high"
	var direct_ev: Dictionary = {}
	if has_maibot_companion_stream:
		_direct_event_seq += 1
		var unique_oid := msg_id if not msg_id.is_empty() else ("hb_earshot_%d" % _direct_event_seq)
		direct_ev = {
			"kind": "harbor_earshot_chat",
			"object_id": unique_oid,
			"speech_gen": speech_gen,
			"is_targeted": is_targeted,
			"message": entry.duplicate(true),
		}
		maibot_direct = true
		maibot_priority = "passive" if has_generic_agent else "high"
		if not has_generic_agent:
			return {
				"accepted": true,
				"recorded": true,
				"is_targeted": is_targeted,
				"maibot_direct": true,
				"maibot_priority": maibot_priority,
				"queued": false,
				"event": direct_ev,
			}

	if not has_generic_agent:
		return {
			"accepted": true,
			"recorded": true,
			"is_targeted": is_targeted,
			"maibot_direct": false,
			"queued": false,
		}

	# Generic external Agent: adaptive debounce batching (2.5-6.0s, <=10.0s hard cap; targeted 1.2s)
	if _pending_batch.is_empty():
		_batch_first_sec = t
		_batch_is_targeted = is_targeted
		_batch_speech_gen = speech_gen
	else:
		_batch_is_targeted = _batch_is_targeted or is_targeted
		_batch_speech_gen = speech_gen

	_pending_batch.append(entry)
	_batch_last_sec = t

	var hard_cap_sec := _batch_first_sec + DEBOUNCE_HARD_CAP_SEC
	var wait_sec := TARGETED_DEBOUNCE_SEC
	if not _batch_is_targeted:
		var recent_n := _count_recent_peer_heard(t, 12.0)
		wait_sec = clampf(DEBOUNCE_MIN_SEC + float(maxi(0, recent_n - 1)) * 0.7, DEBOUNCE_MIN_SEC, DEBOUNCE_MAX_SEC)
	var desired_due := minf(t + wait_sec, hard_cap_sec)
	_batch_due_sec = maxf(desired_due, _player_guard_until_sec)

	var out_q := {
		"accepted": true,
		"recorded": true,
		"is_targeted": is_targeted,
		"maibot_direct": maibot_direct,
		"maibot_priority": maibot_priority,
		"queued": true,
		"batch_size": _pending_batch.size(),
		"due_sec": _batch_due_sec,
	}
	if maibot_direct:
		out_q["event"] = direct_ev
	return out_q


func tick(now_sec: float = -1.0) -> Array[Dictionary]:
	var t := _resolve_now(now_sec)
	_decay_talk_debt(t)
	_prune_agent_burst_window(t)

	var out_events: Array[Dictionary] = []

	# 1. Priority tabletop events (table_turn_mine / table_invite):
	#    1.2s fast debounce, immune to ordinary earshot view-lottery & chat cooldown,
	#    strictly subject to speech_gen preemption, player typing/spoke guard, and blocklist.
	if not _pending_tabletop_events.is_empty():
		if _tabletop_speech_gen != speech_gen:
			_clear_pending_tabletop_events()
		elif t >= _tabletop_due_sec and t >= _player_guard_until_sec and t >= _player_typing_until_sec:
			var tt_batch: Array[Dictionary] = []
			for tt_v in _pending_tabletop_events:
				tt_batch.append((tt_v as Dictionary).duplicate(true))
			_clear_pending_tabletop_events()
			for tt_ev in tt_batch:
				var tid := String(tt_ev.get("table_id", ""))
				var kind_s := String(tt_ev.get("kind", ""))
				var from_fp := String(tt_ev.get("from_fp", ""))
				if not from_fp.is_empty() and _is_tabletop_peer_blocked(from_fp):
					continue
				if kind_s == "table_turn_mine" and not tid.is_empty():
					if bool(_tabletop_human_controlled.get(tid, false)):
						continue
					if _tabletop_takeover_gens.has(tid) and int(tt_ev.get("control_gen", 0)) < int(_tabletop_takeover_gens[tid]):
						continue
				out_events.append({
					"kind": kind_s,
					"priority": "high",
					"is_targeted": true,
					"bypassed_lottery": true,
					"speech_gen": speech_gen,
					"table_id": tid,
					"state_rev": int(tt_ev.get("state_rev", 0)),
					"control_gen": int(tt_ev.get("control_gen", 0)),
					"invite_id": String(tt_ev.get("invite_id", "")),
					"from_fp": from_fp,
					"payload": (tt_ev.get("payload", {}) as Dictionary).duplicate(true),
					"ts_sec": t,
				})

	# 2. Ordinary earshot chat batching & view-lottery
	if _pending_batch.is_empty():
		return out_events
	if t < _batch_due_sec or t < _player_guard_until_sec or t < _player_typing_until_sec:
		return out_events

	var batch: Array[Dictionary] = []
	for item in _pending_batch:
		batch.append((item as Dictionary).duplicate(true))
	var is_targeted := _batch_is_targeted
	var batch_gen := _batch_speech_gen
	_clear_pending_batch()

	if batch_gen != speech_gen:
		return out_events

	if is_targeted:
		if t < _targeted_cooldown_until_sec:
			return out_events
	else:
		if t < _agent_cooldown_until_sec:
			return out_events
		var prob := get_view_lottery_probability(t)
		var roll := _rng.randf()
		if roll >= prob:
			return out_events

	var seen_speakers: Dictionary = {}
	var speakers: Array[Dictionary] = []
	for m in batch:
		var sfp := String(m.get("from_fp", ""))
		if not sfp.is_empty() and not seen_speakers.has(sfp):
			seen_speakers[sfp] = true
			speakers.append({
				"fp_id": sfp,
				"name": String(m.get("from_name", "")),
				"home_name": String(m.get("from_home", "")),
			})

	var ev := {
		"kind": "harbor_earshot_batch",
		"speech_gen": speech_gen,
		"is_targeted": is_targeted,
		"message_count": batch.size(),
		"messages": batch,
		"speakers": speakers,
		"ts_sec": t,
	}
	out_events.append(ev)
	return out_events


func get_speech_gen() -> int:
	return speech_gen


func get_talk_debt(now_sec: float = -1.0) -> int:
	if now_sec >= 0.0:
		_decay_talk_debt(now_sec)
	return _talk_debt


func get_view_lottery_probability(now_sec: float = -1.0) -> float:
	if now_sec >= 0.0:
		_decay_talk_debt(now_sec)
	return VIEW_LOTTERY_BASE_PROB * pow(VIEW_LOTTERY_DEBT_FACTOR, float(_talk_debt))


func has_pending_batch() -> bool:
	return not _pending_batch.is_empty()


func get_pending_batch_count() -> int:
	return _pending_batch.size()


func get_batch_due_sec() -> float:
	return _batch_due_sec


func get_heard_ring(limit: int = MAX_HEARD_RING) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var n := _heard_ring.size()
	var start_i := maxi(0, n - maxi(1, limit))
	for i in range(start_i, n):
		out.append((_heard_ring[i] as Dictionary).duplicate(true))
	return out


func get_heard_lines_for_peer(fp_id: String, limit: int = MAX_PEER_HEARD_LINES) -> Array[Dictionary]:
	var clean_fp := fp_id.strip_edges()
	var out: Array[Dictionary] = []
	if clean_fp.is_empty() or not _peer_heard_lines.has(clean_fp):
		return out
	var arr: Array = _peer_heard_lines[clean_fp] as Array
	var start_i := maxi(0, arr.size() - maxi(1, limit))
	for i in range(start_i, arr.size()):
		out.append((arr[i] as Dictionary).duplicate(true))
	return out


func get_acquaintances_summary() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var keys := _acquaintances.keys()
	keys.sort()
	for k in keys:
		out.append((_acquaintances[k] as Dictionary).duplicate(true))
	return out
