extends SceneTree
## Wave 1 Regression: Unified Action Scheduler, Shared Multi-Resident Portal Navigation,
## Resident Needs/Feelings, Status Phrase Alignment, Selection Ring & Player Commands.
## Run:
##   Godot --headless --audio-driver Dummy --fixed-fps 30 --path valley/godot --script res://tools/action_queue_check.gd -- --volatile-world

const ActionSchedulerScript = preload("res://scripts/valley_action_scheduler.gd")
const NavigationServiceScript = preload("res://scripts/valley_navigation_service.gd")
const ResidentNeedsScript = preload("res://scripts/valley_resident_needs.gd")

const STARTER_ISLAND := "res://starter_world/01_starter_island.json"
const STARTER_COTTAGE := "res://starter_world/02_starter_cottage.json"
const STARTER_BOOK_ID := "item_book_starter_01"

var checks := 0
var failures := 0


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--volatile-world"):
		print("Run with -- --volatile-world")
		quit(1)
		return
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + label)


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _wait_until(pred: Callable, max_frames: int = 400) -> bool:
	for _i in range(max_frames):
		if pred.call():
			return true
		await process_frame
	return false


static func _contains_digit(s: String) -> bool:
	for i in range(s.length()):
		var c: int = s.unicode_at(i)
		if c >= 48 and c <= 57:
			return true
	return false


func _test_scheduler_unit() -> void:
	var sched = ActionSchedulerScript.new()
	var failed_events: Array[Dictionary] = []
	var resumed_cids: Array[String] = []
	sched.command_failed.connect(func(cid: String, cmd: Dictionary, reason_zh: String) -> void:
		failed_events.append({"cid": cid, "id": String(cmd.get("id", "")), "reason_zh": reason_zh})
	)
	sched.autonomy_resumed.connect(func(cid: String) -> void:
		resumed_cids.append(cid)
	)

	# 1. Priority preemption: Autonomy (10) < Agent (20) < SelfCare (30) < Player (40)
	var r_auto: Dictionary = sched.submit("clover", {"id": "a1", "verb": "walk"}, "replace", "autonomy")
	_check(bool(r_auto.get("ok", false)) and sched.get_active_priority("clover") == ActionSchedulerScript.PRIO_AUTONOMY, "autonomy starts when idle")

	var r_ag1: Dictionary = sched.submit("clover", {"id": "ag1", "verb": "tea"}, "replace", "agent")
	_check(bool(r_ag1.get("ok", false)) and String(sched.get_active_command("clover").get("id", "")) == "ag1", "agent preempts autonomy")
	var r_ag2: Dictionary = sched.submit("clover", {"id": "ag2", "verb": "read"}, "append", "agent")
	_check(bool(r_ag2.get("ok", false)) and bool(r_ag2.get("queued", false)) and sched.get_queue("clover").size() == 1, "agent append queues second step")

	var r_sc: Dictionary = sched.submit("clover", {"id": "sc1", "verb": "nap"}, "replace", "self_care")
	_check(bool(r_sc.get("ok", false)) and String(sched.get_active_command("clover").get("id", "")) == "sc1", "self_care preempts agent")
	_check(sched.get_paused_agent_queue("clover").size() == 1 and String(sched.get_paused_agent_queue("clover")[0].get("id", "")) == "ag2", "preempting agent stashes pending agent queue")

	var r_p1: Dictionary = sched.submit("clover", {"id": "p1", "verb": "fish"}, "replace", "player")
	_check(bool(r_p1.get("ok", false)) and String(sched.get_active_command("clover").get("id", "")) == "p1", "player preempts self_care")
	_check(sched.get_status_phrase("clover") == "钓鱼中", "active fish status phrase is 钓鱼中")

	# Lower-priority sources rejected while Player active
	_check(not bool(sched.submit("clover", {"id": "low1", "verb": "walk"}, "replace", "autonomy").get("ok", true)), "autonomy rejected while player active")
	_check(not bool(sched.submit("clover", {"id": "low2", "verb": "walk"}, "replace", "agent").get("ok", true)), "agent rejected while player active")
	_check(not bool(sched.submit("clover", {"id": "low3", "verb": "nap"}, "replace", "self_care").get("ok", true)), "self_care rejected while player active")

	# 2. Replace vs Append + Transitive dependency cascade skip
	var r_p2: Dictionary = sched.submit("clover", {"id": "p2", "verb": "cook", "depends_on": "p1"}, "append", "player")
	var r_p3: Dictionary = sched.submit("clover", {"id": "p3", "verb": "tea", "depends_on": "p2"}, "append", "player")
	var r_p4: Dictionary = sched.submit("clover", {"id": "p4", "verb": "walk"}, "append", "player")
	_check(bool(r_p2.get("queued", false)) and bool(r_p3.get("queued", false)) and bool(r_p4.get("queued", false)) and sched.get_queue("clover").size() == 3, "player append chains 3 commands")

	var fail_r: Dictionary = sched.fail_active("clover", "找不到鱼竿")
	var skipped: Array = fail_r.get("skipped_ids", [])
	_check(failed_events.size() == 1 and failed_events[0]["id"] == "p1" and failed_events[0]["reason_zh"] == "找不到鱼竿", "fail_active emits command_failed with reason")
	_check(skipped.has("p2") and skipped.has("p3") and not skipped.has("p4"), "direct and transitive dependents skipped while independent p4 preserved")
	_check(String(sched.get_active_command("clover").get("id", "")) == "p4", "scheduler advances immediately to next valid command p4")

	# Replace cancels active p4 and clears same-source queue
	sched.submit("clover", {"id": "p5", "verb": "forage"}, "append", "player")
	var r_rep: Dictionary = sched.submit("clover", {"id": "p6", "verb": "water"}, "replace", "player")
	_check(bool(r_rep.get("started", false)) and String(sched.get_active_command("clover").get("id", "")) == "p6" and sched.get_queue("clover").is_empty(), "player replace clears player queue and starts p6")
	_check(sched.get_status_phrase("clover") == "浇花中", "water status phrase is 浇花中")

	# Completing p6 resumes paused agent queue ag2, then completing ag2 resumes autonomy!
	var c_p6: Dictionary = sched.complete_active("clover")
	_check(bool(c_p6.get("resumed_agent", false)) and String(sched.get_active_command("clover").get("id", "")) == "ag2", "draining player queue resumes paused agent queue")
	var c_ag2: Dictionary = sched.complete_active("clover")
	_check(bool(c_ag2.get("resumed_autonomy", false)) and sched.get_active_command("clover").is_empty() and resumed_cids.has("clover"), "draining all queues resumes autonomy cleanly")

	# Idle + append starts immediately
	var r_idle_app: Dictionary = sched.submit("clover", {"id": "p7", "verb": "cook"}, "append", "player")
	_check(bool(r_idle_app.get("started", false)) and not bool(r_idle_app.get("queued", true)), "append while idle starts immediately")
	sched.cancel("clover", "done_test")
	_check(sched.get_active_command("clover").is_empty() and sched.get_queue("clover").is_empty(), "cancel clears active and queue")

	# G3-5: Shift-append high-priority ordering ahead of lower-priority queued items + request_id dedupe + world_epoch
	sched.set_world_epoch(3)
	_check(not bool(sched.submit("clover", {"id": "stale_e", "verb": "walk", "world_epoch": 2}, "replace", "player").get("ok", true)), "scheduler rejects command with stale world_epoch")
	var r_base_auto: Dictionary = sched.submit("clover", {"id": "au1", "verb": "walk"}, "replace", "autonomy")
	_check(bool(r_base_auto.get("started", false)), "autonomy baseline started for priority append test")
	sched.submit("clover", {"id": "au2", "verb": "sit"}, "append", "autonomy")
	sched.submit("clover", {"id": "ag_q1", "verb": "tea"}, "append", "agent")
	var r_p_app1: Dictionary = sched.submit("clover", {"id": "pl_q1", "verb": "fish", "request_id": "req_001", "world_epoch": 3}, "append", "player")
	var r_p_app2: Dictionary = sched.submit("clover", {"id": "pl_q2", "verb": "cook", "request_id": "req_002", "world_epoch": 3}, "append", "player")
	var q_ordered: Array[Dictionary] = sched.get_queue("clover")
	_check(
		q_ordered.size() == 4
		and String(q_ordered[0].get("id", "")) == "pl_q1"
		and String(q_ordered[1].get("id", "")) == "pl_q2"
		and String(q_ordered[2].get("id", "")) == "ag_q1"
		and String(q_ordered[3].get("id", "")) == "au2",
		"shift-append places higher-priority player commands ahead of agent/autonomy in FIFO order"
	)
	_check(bool(r_p_app1.get("queued", false)) and bool(r_p_app2.get("queued", false)), "high-priority shift-append results report queued")

	# request_id idempotent replay vs conflict
	var r_replay: Dictionary = sched.submit("clover", {"id": "pl_q1", "verb": "fish", "request_id": "req_001", "world_epoch": 3}, "append", "player")
	_check(bool(r_replay.get("ok", false)) and bool(r_replay.get("replayed", false)) and sched.get_queue("clover").size() == 4, "identical request_id replays result without duplicating queue entry")
	var r_conflict: Dictionary = sched.submit("clover", {"id": "pl_q1_diff", "verb": "water", "request_id": "req_001", "world_epoch": 3}, "append", "player")
	_check(not bool(r_conflict.get("ok", true)) and String(r_conflict.get("reason", "")) == "request_id_conflict", "conflicting payload with same request_id rejected")

	# Agent command cancel cascades dependents & stop clears paused_agent_queue
	sched.cancel("clover", "clear_all", true)
	sched.submit("clover", {"id": "ag_root", "verb": "fish"}, "replace", "agent")
	sched.submit("clover", {"id": "ag_dep1", "verb": "cook", "depends_on": "ag_root"}, "append", "agent")
	sched.submit("clover", {"id": "ag_dep2", "verb": "tea", "depends_on": "ag_dep1"}, "append", "agent")
	sched.submit("clover", {"id": "ag_indep", "verb": "walk"}, "append", "agent")
	var c_ag_root: Dictionary = sched.cancel_command("clover", "ag_root", "agent_cancelled")
	var sk_ag: Array = c_ag_root.get("skipped_ids", [])
	_check(sk_ag.has("ag_dep1") and sk_ag.has("ag_dep2") and String(sched.get_active_command("clover").get("id", "")) == "ag_indep", "cancelling agent command cascades its dependents and advances to independent step")
	sched.submit("clover", {"id": "ag_next", "verb": "sit"}, "append", "agent")
	sched.submit("clover", {"id": "pl_pre", "verb": "water"}, "replace", "player")
	_check(sched.get_paused_agent_queue("clover").size() == 1, "player preemption pauses remaining agent queue")
	sched.cancel("clover", "player_stop")
	_check(sched.get_paused_agent_queue("clover").is_empty(), "player_stop cancel clears paused_agent_queue")

	# Guest-owned rejection
	sched.set_guest_owned("visitor_oc", true)
	var r_guest: Dictionary = sched.submit("visitor_oc", {"id": "g1", "verb": "walk"}, "replace", "player")
	_check(not bool(r_guest.get("ok", true)) and String(r_guest.get("reason", "")) == "guest_owned", "guest-owned resident rejects player commands")

	# Status phrase vocabulary check (<= 4 CJK chars)
	var verb_pairs: Array[Array] = [
		["read", "阅读中"],
		["fish", "钓鱼中"],
		["forage", "采摘中"],
		["water", "浇花中"],
		["cook", "烹饪中"],
		["tea", "喝茶中"],
		["listen", "听歌中"],
		["play", "演奏中"],
		["draw", "绘画中"],
		["sit", "小坐"],
		["walk", "散步"],
		["nap", "休息"],
		["idle", "发呆"],
	]
	var all_phrases_ok: bool = true
	for pair in verb_pairs:
		sched.submit("marina", {"verb": String(pair[0])}, "replace", "player")
		var phr: String = sched.get_status_phrase("marina")
		if phr != String(pair[1]) or phr.length() > 4:
			all_phrases_ok = false
	sched.cancel("marina")
	_check(all_phrases_ok, "all status phrases match frozen <=4 CJK char vocabulary")


func _test_needs_unit() -> void:
	var needs = ResidentNeedsScript.new()

	# 1. Default comfortable state produces zero icons
	_check(needs.get_comfort_icons("clover").is_empty(), "comfortable resident shows 0 comfort icons")

	# 2. Mild vs strong icon thresholds + max 2 cap
	needs.set_need("clover", "sleepiness", 0.70)
	var mild_icons: Array[Dictionary] = needs.get_comfort_icons("clover")
	_check(mild_icons.size() == 1 and String(mild_icons[0]["kind"]) == "sleepy" and int(mild_icons[0]["level"]) == 1 and String(mild_icons[0]["tip"]) == "有点困", "mild sleepy threshold produces level 1 icon")

	needs.set_need("clover", "sleepiness", 0.90)
	needs.set_need("clover", "warmth", 0.18)
	needs.set_need("clover", "fullness", 0.15)
	needs.set_need("clover", "wetness", 0.80)
	var strong_icons: Array[Dictionary] = needs.get_comfort_icons("clover")
	_check(strong_icons.size() == 2 and int(strong_icons[0]["level"]) == 2 and int(strong_icons[1]["level"]) == 2, "comfort icons capped at 2 strongest away-from-comfortable signals")

	# 3. Extreme sleepiness triggers self-care nap proposal (zero death/penalty)
	var nap_tick: Dictionary = needs.tick_needs("clover", 1.0, {"is_indoor": true, "solar_hour": 23.0})
	var nap_prop: Dictionary = nap_tick.get("self_care_proposal", {}) as Dictionary
	_check(String(nap_prop.get("kind", "")) == "self_care_nap" and int(nap_prop.get("priority", 0)) == 30, "extreme sleepiness proposes self_care_nap")

	# Applying nap restores energy & reduces sleepiness
	needs.apply_activity_effect("clover", "nap", 10.0)
	var st_after_nap: Dictionary = needs.get_state("clover")
	_check(float(st_after_nap["sleepiness"]) < 0.50 and float(st_after_nap["energy"]) > 0.80, "nap activity reduces sleepiness and restores energy")

	# 4. Outdoor rain increases wetness & triggers shelter self-care; umbrella/indoors keeps dry; hearth warms & dries
	needs.clear_all()
	var rain_env := {"is_indoor": false, "is_raining": true, "is_sheltered": false, "has_umbrella": false, "season": "autumn", "solar_hour": 14.0}
	var rain_res: Dictionary = needs.tick_needs("marina", 42.0, rain_env)
	_check(float((rain_res["state"] as Dictionary)["wetness"]) >= 0.72, "prolonged outdoor rain without umbrella increases wetness")
	_check(String((rain_res["self_care_proposal"] as Dictionary).get("kind", "")) == "self_care_shelter", "prolonged outdoor rain triggers shelter self-care proposal")

	var umb_env := {"is_indoor": false, "is_raining": true, "is_sheltered": false, "has_umbrella": true, "season": "autumn", "solar_hour": 14.0}
	needs.tick_needs("asya", 30.0, umb_env)
	_check(float(needs.get_state("asya")["wetness"]) <= 0.01, "umbrella prevents wetness in outdoor rain")

	var hearth_env := {"is_indoor": true, "is_raining": true, "near_hearth": true, "season": "winter", "solar_hour": 20.0}
	var w_before: float = float(needs.get_state("marina")["warmth"])
	var wet_before: float = float(needs.get_state("marina")["wetness"])
	needs.tick_needs("marina", 20.0, hearth_env)
	var st_hearth: Dictionary = needs.get_state("marina")
	_check(float(st_hearth["warmth"]) > w_before and float(st_hearth["wetness"]) < wet_before, "hearth indoors warms and dries resident")

	# Eating boosts fullness
	needs.set_need("asya", "fullness", 0.30)
	needs.apply_activity_effect("asya", "eat", 6.0)
	_check(float(needs.get_state("asya")["fullness"]) > 0.70, "eating boosts fullness")

	# 5. Pure-prose Agent feelings: zero raw numbers, zero recommended actions
	var feelings_all_clean: bool = true
	for cid_f in ["clover", "marina", "asya"]:
		var fl: Dictionary = needs.get_feelings_for_agent(cid_f, hearth_env)
		var sum_s: String = String(fl.get("summary", ""))
		if sum_s.is_empty() or _contains_digit(sum_s) or "应该" in sum_s or "建议" in sum_s:
			feelings_all_clean = false
		for b_item in fl.get("body", []):
			var bs: String = String(b_item)
			if _contains_digit(bs) or "应该" in bs or "建议" in bs:
				feelings_all_clean = false
		for e_item in fl.get("environment", []):
			var es: String = String(e_item)
			if _contains_digit(es) or "应该" in es or "建议" in es:
				feelings_all_clean = false
	_check(feelings_all_clean, "get_feelings_for_agent returns pure natural language with zero numbers or recommendations")

	# 6. Export / import round-trip + off-scene needs progression + rainy shelter cooldown
	var snap: Dictionary = needs.export_state()
	var needs2 = ResidentNeedsScript.new()
	needs2.import_state(snap)
	_check(absf(float(needs2.get_state("marina")["wetness"]) - float(needs.get_state("marina")["wetness"])) < 0.0001, "needs export_state/import_state round-trips cleanly")

	# Off-scene residents advance needs cleanly
	var off_before: float = float(needs2.get_state("whale")["sleepiness"])
	needs2.tick_offscene_residents(
		{"whale": {"scene_path": STARTER_COTTAGE}, "clover": {"scene_path": STARTER_ISLAND}},
		STARTER_ISLAND,
		60.0,
		{"solar_hour": 23.0, "is_raining": true, "season": "winter"}
	)
	_check(float(needs2.get_state("whale")["sleepiness"]) > off_before, "off-scene resident advances needs cleanly while rendered elsewhere")

	# Rain shelter cooldown prevents infinite re-trigger loop
	needs2.clear_all()
	var rain_loop_env := {"is_indoor": false, "is_raining": true, "is_sheltered": false, "has_umbrella": false, "season": "autumn", "solar_hour": 14.0}
	var first_rain: Dictionary = needs2.tick_needs("clover", 42.0, rain_loop_env)
	_check(String((first_rain["self_care_proposal"] as Dictionary).get("kind", "")) == "self_care_shelter", "initial prolonged rain proposes self_care_shelter")
	needs2.mark_self_care_triggered("clover", "self_care_shelter", 45.0)
	var second_rain: Dictionary = needs2.tick_needs("clover", 5.0, rain_loop_env)
	_check((second_rain["self_care_proposal"] as Dictionary).is_empty(), "rain shelter cooldown prevents immediate re-trigger lockout loop")


func _run() -> void:
	_test_scheduler_unit()
	_test_needs_unit()

	var g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	await _frames(8)
	await physics_frame

	var life: ValleyAutonomousLifeDirector = g.autonomy_director
	life.set_enabled(false)

	# Enter starter cottage with Clover
	g.load_scene_by_path(STARTER_COTTAGE)
	await _frames(8)
	await physics_frame
	g.scene_loader.spawn_or_replace_resident("clover", Vector3(0.0, 0.0, 2.2), g.cam_pitch_deg, g.cam_yaw_deg)
	g.world_session.transfer("clover", STARTER_COTTAGE)
	g.ensure_nav_graph_baked_now()
	life._rebind_actors()
	await _frames(4)

	var clover: ValleyResidentActor = g.rpc_daemon._find_resident("clover")
	_check(clover != null, "clover ready in starter cottage")
	if clover == null:
		g.queue_free()
		quit(1)
		return

	# 1. Selection ring static hook & posture helpers
	clover.set_player_selected(true)
	_check(clover.is_player_selected and clover.selection_ring_mi != null and clover.selection_ring_mi.visible, "set_player_selected(true) shows ground selection ring")
	_check(clover.selection_ring_mi.scale == Vector3.ONE and clover.selection_ring_mi.rotation == Vector3.ZERO, "selection ring has zero scale pulse and zero float rotation")
	clover.set_player_selected(false)
	_check(not clover.is_player_selected and not clover.selection_ring_mi.visible, "set_player_selected(false) hides selection ring")

	# Status phrase MUST NEVER guess from held prop!
	clover.equip_handheld_prop(g.scene_loader.catalog, "book")
	_check(life.get_status_phrase("clover") == "发呆", "holding book while idle standing reports 发呆 (never guessed from held prop)")
	clover.equip_handheld_prop(g.scene_loader.catalog, "watering_can")
	_check(life.get_status_phrase("clover") == "发呆", "holding watering_can while idle standing reports 发呆 (never guessed from held prop)")
	clover.unequip_handheld_prop()

	# Posture helpers
	clover.set_activity_posture("fishing", Vector3(2.0, 0.0, 2.0), g.scene_loader.catalog)
	clover.play_fishing_cue("biting")
	_check(clover.active_activity_posture == "fishing" and not clover.active_bubble_info.is_empty(), "fishing posture and biting cue work cleanly")
	clover.set_activity_posture("foraging", Vector3.ZERO, g.scene_loader.catalog)
	clover.set_activity_posture("cooking", Vector3.ZERO, g.scene_loader.catalog)
	clover.play_cooking_cue("done")
	clover.clear_activity_posture()
	_check(clover.active_activity_posture.is_empty(), "clear_activity_posture resets posture cleanly")

	# 2. Live missing-book dependency cascade skip -> advances to independent walk and resumes autonomy!
	var live_failed: Array[Dictionary] = []
	life.player_command_failed.connect(func(cid: String, cmd: Dictionary, reason_zh: String) -> void:
		live_failed.append({"cid": cid, "id": String(cmd.get("id", "")), "reason_zh": reason_zh})
	)
	var live_resumed: Array[String] = []
	life.action_scheduler.autonomy_resumed.connect(func(cid: String) -> void:
		live_resumed.append(cid)
	)

	# First submit a timed fish command, append missing-book read + dependent cook + independent walk, then complete fish so read runs and cascades!
	g.world_session.item_ledger.create_item({
		"definition_id": "fishing_rod",
		"title": "轻木溪畔鱼竿",
		"kind": "tool",
		"block_id": "prop_fishing_rod",
		"handheld_prop": "fishing_rod",
		"owner_id": "clover",
		"owner_scope": "private",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 0},
		"state": {"tool_type": "fishing_rod"},
	})
	var start_pos: Vector3 = clover.current_anchor_pos
	var walk_goal: Vector3 = Vector3(-1.4, 0.0, 1.8)
	life.execute_player_command("clover", {"id": "live_fish", "verb": "fish", "duration_s": 0.15}, "replace")
	life.execute_player_command("clover", {"id": "live_read_miss", "verb": "read", "item_id": "nonexistent_book_999"}, "append")
	life.execute_player_command("clover", {"id": "live_dep1", "verb": "cook", "depends_on": "live_read_miss"}, "append")
	life.execute_player_command("clover", {"id": "live_dep2", "verb": "tea", "depends_on": "live_dep1"}, "append")
	life.execute_player_command("clover", {"id": "live_walk_ok", "verb": "walk", "target_pos": walk_goal, "meta": {"instant": true}}, "append")
	_check(life.get_status_phrase("clover") == "钓鱼中" and life.get_action_queue("clover").size() == 4, "live player queue holds 4 appended commands while fishing")

	var cascaded_ok: bool = await _wait_until(func() -> bool:
		return life.get_active_command("clover").is_empty() and life.get_action_queue("clover").is_empty() and not live_failed.is_empty()
	, 180)
	_check(cascaded_ok, "live timed command finishes, missing-book read fails, cascades dependents, executes walk, and drains queue")
	_check(live_failed.size() == 1 and live_failed[0]["id"] == "live_read_miss", "live missing-book failure fires player_command_failed once")
	_check(clover.current_anchor_pos.distance_to(start_pos) > 0.5, "independent walk still executed after dependency cascade skip")
	_check(live_resumed.has("clover"), "autonomy_resumed fires after live player queue completes")

	# 3. Live player read + append walk using real starter book
	var read_cmd: Dictionary = life.execute_player_command("clover", {
		"id": "real_read",
		"verb": "read",
		"item_id": STARTER_BOOK_ID,
		"meta": {"instant": true},
	}, "replace")
	_check(bool(read_cmd.get("ok", false)), "player read command starts with real starter book")
	_check(life.get_status_phrase("clover") in ["准备看书", "阅读中"], "player read aligns status phrase accurately")
	life.execute_player_command("clover", {
		"id": "after_read_walk",
		"verb": "walk",
		"target_pos": Vector3(0.4, 0.0, 2.0),
		"meta": {"instant": true},
	}, "append")
	_check(life.get_action_queue("clover").size() == 1, "appending walk behind active reading queues cleanly")

	# Stop command cancels reading + queue cleanly
	var stop_r: Dictionary = life.execute_player_command("clover", {"verb": "stop"}, "replace")
	_check(bool(stop_r.get("ok", false)) and life.get_active_command("clover").is_empty() and life.get_action_queue("clover").is_empty(), "stop command cancels active activity and queue")

	# G3-2: command_cancelled immediately aborts active reading, clears world_session activity & releases slot
	var read_cancel_cmd: Dictionary = life.execute_player_command("clover", {
		"id": "cancel_read_test",
		"verb": "read",
		"item_id": STARTER_BOOK_ID,
		"meta": {"instant": false},
	}, "replace")
	_check(bool(read_cancel_cmd.get("ok", false)) and g.world_session.activities.has("clover"), "reading started before command_cancelled test")
	await _frames(2)
	life.action_scheduler.cancel("clover", "cancelled")
	await _frames(2)
	_check(not g.world_session.activities.has("clover") and life.get_active_command("clover").is_empty(), "command_cancelled immediately aborts reading and releases slot")
	_check(clover.state != ValleyResidentActor.State.WALKING, "command_cancelled stops active reading navigation route")

	# G3-2: follow_nav_waypoints overwriting an active walk emits navigation_completed(false, replaced)
	var replaced_events: Array[Dictionary] = []
	var rep_cb := func(cid: String, _pos: Vector3, arrived: bool, meta: Dictionary) -> void:
		if cid.to_lower() == "clover" and not arrived and String(meta.get("reason", "")) == "replaced":
			replaced_events.append(meta.duplicate(true))
	clover.navigation_completed.connect(rep_cb)
	clover.follow_nav_waypoints([Vector3(-2.5, 0.0, 2.2)], 2.0, false, {"tag": "first_walk"})
	await _frames(2)
	clover.follow_nav_waypoints([Vector3(0.4, 0.0, 2.2)], 4.0, true, {"tag": "second_walk"})
	clover.navigation_completed.disconnect(rep_cb)
	_check(replaced_events.size() == 1 and String(replaced_events[0].get("tag", "")) == "first_walk", "follow_nav_waypoints emits navigation_completed(false, replaced) for overwritten route")

	# G3-6: Player sit holds comfortably >= 120s, nap reserves seat before walking, non-player failure does not emit player_command_failed
	var sit_r: Dictionary = life.execute_player_command("clover", {"verb": "sit", "meta": {"instant": true}}, "replace")
	_check(bool(sit_r.get("ok", false)) and clover.is_seated_or_seating(), "player sit verb seats resident")
	var st_after_sit: Dictionary = life._actor_states.get("clover", {}) as Dictionary
	_check(float(st_after_sit.get("next_eval_t", 0.0)) >= life._sim_clock + 115.0, "player sit holds comfortably >= 120s instead of standing up in 2-4s")
	var stand_r: Dictionary = life.execute_player_command("clover", {"verb": "stand", "meta": {"instant": true}}, "replace")
	_check(bool(stand_r.get("ok", false)) and not clover.is_seated_or_seating(), "player stand verb stands resident up")

	# Nap reserves seat while walking
	var nap_r: Dictionary = life.execute_player_command("clover", {"id": "nap_res_test", "verb": "nap", "duration_s": 2.0}, "replace", "self_care")
	_check(bool(nap_r.get("ok", false)) and clover.state == ValleyResidentActor.State.WALKING and not clover.reserved_socket_uid().is_empty(), "nap reserves seat socket before walking")
	life.cancel_resident_commands("clover", "player_stop")

	# Non-player command failure must NOT emit player_command_failed
	var fail_cnt_before: int = live_failed.size()
	life.execute_player_command("clover", {"id": "agent_bad_read", "verb": "read", "item_id": "missing_agent_book"}, "replace", "agent")
	_check(live_failed.size() == fail_cnt_before, "agent command failure does not emit player_command_failed UI toast")

	# G3-3: Watchdog cleans up orphaned active scheduler slot safely
	life.action_scheduler.submit("clover", {"id": "orphan_slot", "verb": "fish"}, "replace", "player")
	_check(not life.get_active_command("clover").is_empty(), "orphaned slot present before watchdog")
	var cleaned_wd: Array[String] = life._tick_scheduler_watchdog(1.2, 1.0)
	_check(cleaned_wd.has("clover") and life.get_active_command("clover").is_empty(), "watchdog safely releases orphaned scheduler slot")

	# G3-4: Scheduler-driven cross-portal transition (STARTER_ISLAND -> STARTER_COTTAGE) + full continuation!
	g.load_scene_by_path(STARTER_ISLAND)
	await _frames(8)
	await physics_frame
	g.scene_loader.spawn_or_replace_resident("clover", Vector3(0.0, 0.0, 3.0), g.cam_pitch_deg, g.cam_yaw_deg)
	g.world_session.transfer("clover", STARTER_ISLAND)
	g.ensure_nav_graph_baked_now()
	life._rebind_actors()
	await _frames(4)

	var epoch_before_cross: int = life.navigation_service.get_scene_epoch()
	var cross_cmd_r: Dictionary = life.execute_player_command("clover", {
		"id": "cross_to_cottage_sit",
		"verb": "sit",
		"target_scene": STARTER_COTTAGE,
		"meta": {"instant": true},
	}, "replace")
	_check(bool(cross_cmd_r.get("ok", false)), "scheduler starts cross-portal command from island to cottage")
	# Simulate nav_region_dirty mid-transition to verify it NEVER breaks cross-portal epoch!
	life._on_scene_nav_region_dirty(Rect2(-2.0, -2.0, 4.0, 4.0), false)
	var epoch_after_load: int = life.navigation_service.get_scene_epoch()
	_check(epoch_after_load == epoch_before_cross + 1, "cross-portal scene switch increments navigation epoch exactly once (no double increment)")

	var cont_done: bool = await _wait_until(func() -> bool:
		var c_in: ValleyResidentActor = g.rpc_daemon._find_resident("clover")
		return g.scene_loader.current_scene_path == STARTER_COTTAGE and c_in != null and c_in.is_seated_or_seating() and life.get_active_command("clover").is_empty()
	, 180)
	_check(cont_done, "scheduler-driven cross-portal completes full continuation and seats resident inside cottage")

	# 4. Concurrent Multi-Resident Portal Navigation via ValleyNavigationService
	var nav_svc = NavigationServiceScript.new()
	var crossed_list: Array[String] = []
	var failed_portals: Array[Dictionary] = []
	var cont_list: Array[String] = []
	nav_svc.portal_crossed.connect(func(cid: String, _f: String, _t: String, _p: String) -> void:
		crossed_list.append(cid.to_lower())
	)
	nav_svc.portal_failed.connect(func(cid: String, reason: String) -> void:
		failed_portals.append({"cid": cid.to_lower(), "reason": reason})
	)
	nav_svc.continuation_ready.connect(func(cid: String, _c: Dictionary, _a: ValleyResidentActor) -> void:
		cont_list.append(cid.to_lower())
	)

	# Switch to starter island first, then queue 3 concurrent portal entries (2 valid -> cottage, 1 cancelled)
	g.load_scene_by_path(STARTER_ISLAND)
	await _frames(6)
	await physics_frame

	nav_svc.queue_portal_transition("clover", STARTER_ISLAND, STARTER_COTTAGE, "cottage_door", "tea_cup", {"step": "sit_inside"}, 1, 2)
	nav_svc.queue_portal_transition("marina", STARTER_ISLAND, STARTER_COTTAGE, "cottage_door", "coffee_cup", {"step": "greet_inside"}, 1, 2)
	nav_svc.queue_portal_transition("asya", STARTER_ISLAND, STARTER_COTTAGE, "cottage_door", "", {"step": "cancelled_one"}, 1, 2)
	_check(nav_svc.get_pending_portal_count() == 3, "navigation service tracks multiple concurrent pending portals without overwriting")
	_check(nav_svc.cancel_for("asya") and nav_svc.get_pending_portal_count() == 2 and nav_svc.has_pending_portal("clover") and nav_svc.has_pending_portal("marina"), "cancel_for removes only targeted resident")

	# Switch to cottage -> on_scene_switched keeps both clover & marina
	g.load_scene_by_path(STARTER_COTTAGE)
	await _frames(6)
	await physics_frame
	var sw_res: Dictionary = nav_svc.on_scene_switched(STARTER_COTTAGE, g.scene_loader, g, 5)
	_check((sw_res.get("kept", []) as Array).size() == 2, "on_scene_switched keeps all residents crossing into arrived scene")

	# Inject a stale-epoch entry for whale to verify epoch guard drops stale callbacks!
	nav_svc.queue_portal_transition("whale", STARTER_ISLAND, STARTER_COTTAGE, "cottage_door", "", {"step": "stale"}, 2, 1)

	# Tick twice so wait_frames reaches 0 for clover, marina (epoch 5) and whale (stale epoch 2)
	nav_svc.tick_pending_portals(g.scene_loader, g, 5)
	nav_svc.tick_pending_portals(g.scene_loader, g, 5)
	await _frames(4)

	_check(crossed_list.has("clover") and crossed_list.has("marina"), "both clover and marina completed concurrent portal crossing")
	_check(cont_list.has("clover") and cont_list.has("marina"), "both clover and marina received continuation_ready callbacks")
	var whale_stale: bool = false
	for fp in failed_portals:
		if String(fp["cid"]) == "whale" and String(fp["reason"]) == "stale_epoch":
			whale_stale = true
	_check(whale_stale, "stale epoch portal transition dropped cleanly")

	var c_arr: ValleyResidentActor = g.rpc_daemon._find_resident("clover")
	var m_arr: ValleyResidentActor = g.rpc_daemon._find_resident("marina")
	_check(c_arr != null and m_arr != null and c_arr.current_anchor_pos.distance_to(m_arr.current_anchor_pos) > 0.35, "concurrent portal arrivals spawn both residents at distinct non-overlapping positions")

	# Verify status snapshot contains zero #uid / inst_uid debug leaks in summaries
	var snap: Dictionary = life.get_status_snapshot()
	var summary_clean: bool = true
	for r_item in snap.get("residents", []):
		var ls: String = String(r_item.get("last_summary", ""))
		if "#" in ls or "inst_uid" in ls or "res://" in ls:
			summary_clean = false
	_check(summary_clean, "autonomous status snapshot summaries contain zero #uid or debug leaks")

	g.queue_free()
	await _frames(4)
	print("ACTION_QUEUE checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
