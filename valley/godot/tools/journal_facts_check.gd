extends SceneTree
## Task 5 Regression: Factual Persisted Journal, Session Merging, No Premature/Guessed Entries,
## Potting Bench Watering Can Accuracy, Shared Resident/Island Views, Old-Save Compat & Rollback.
## Run:
##   Godot --headless --audio-driver Dummy --path valley/godot --script res://tools/journal_facts_check.gd -- --volatile-world

const STARTER_ISLAND := "res://starter_world/01_starter_island.json"
const STARTER_COTTAGE := "res://starter_world/02_starter_cottage.json"
const STARTER_BOOK_ID := "item_book_starter_01"

var checks := 0
var failures := 0
var temp_slots: Array[String] = []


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
	print("PASS " if ok else "FAIL ", label)


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _make_temp_slot(tag: String) -> String:
	var s := "journal_t5_%s_%d_%d" % [tag, OS.get_process_id(), Time.get_ticks_usec() % 100000]
	temp_slots.append(s)
	return s


func _cleanup_temp_slots() -> void:
	for s in temp_slots:
		var abs_dir := ProjectSettings.globalize_path("user://worlds/" + s)
		if not DirAccess.dir_exists_absolute(abs_dir):
			continue
		var d := DirAccess.open(abs_dir)
		if d != null:
			d.list_dir_begin()
			var fn := d.get_next()
			while not fn.is_empty():
				var full := abs_dir.path_join(fn)
				if d.current_is_dir():
					DirAccess.remove_absolute(full)
				else:
					DirAccess.remove_absolute(full)
				fn = d.get_next()
			d.list_dir_end()
		DirAccess.remove_absolute(abs_dir)
	temp_slots.clear()


func _spawn_game(slot: String = ""):
	var g = load("res://scenes/main.tscn").instantiate()
	if not slot.is_empty():
		g.startup_world_slot_override = slot
	root.add_child(g)
	return g


func _enter_cottage_with_clover(g) -> ValleyResidentActor:
	g.load_scene_by_path(STARTER_COTTAGE)
	await _frames(8)
	await physics_frame
	g.scene_loader.spawn_or_replace_resident("clover", Vector3(0.2, 0.0, 1.8), g.cam_pitch_deg, g.cam_yaw_deg)
	g.world_session.transfer("clover", STARTER_COTTAGE)
	g.ensure_nav_graph_baked_now()
	g.autonomy_director._rebind_actors()
	await _frames(4)
	return g.rpc_daemon._find_resident("clover")


func _wait_until(pred: Callable, max_frames: int = 900) -> bool:
	for _i in range(max_frames):
		if pred.call():
			return true
		await process_frame
	return false


func _run() -> void:
	var slot := _make_temp_slot("main")
	var g = _spawn_game(slot)
	await _frames(8)
	await physics_frame
	g.autonomy_director.set_enabled(false)

	var clover: ValleyResidentActor = await _enter_cottage_with_clover(g)
	var life: ValleyAutonomousLifeDirector = g.autonomy_director
	var jl = g.world_session.journal_ledger
	_check(clover != null, "clover enters starter cottage")
	_check(jl.entries.is_empty() and g.pocket_hud.diary_entries.is_empty(), "new formal world starts with empty factual journal")

	# =========================================================================
	# 1. Cancelled BEFORE opening book -> ZERO reading entries in journal
	# =========================================================================
	var fetch_r: Dictionary = life.trigger_autonomous_step_for("clover", "reading", false)
	_check(bool(fetch_r.get("ok", false)), "clover starts walking to fetch book")
	_check(String(g.world_session.activities.get("clover", {}).get("phase", "")) == "fetching_book", "activity is in fetching_book before book opened")
	life.interrupt_resident_activity("clover", "cancelled_before_open")
	await _frames(4)
	_check(jl.query_entries("", 50, "reading").is_empty(), "cancelling before opening book writes ZERO reading entries")
	_check(g.pocket_hud.diary_entries.is_empty(), "HUD diary remains empty after pre-open cancel")

	# =========================================================================
	# 2. Read for a while -> interrupt -> SINGLE merged reading entry persists across room switches & reload!
	# =========================================================================
	var start_r: Dictionary = life.trigger_autonomous_step_for("clover", "reading", true)
	_check(bool(start_r.get("ok", false)), "clover opens starter book and starts reading")
	life.advance_activities(3.0)
	life.advance_activities(3.5)
	await _frames(4)
	var mid_reads: Array[Dictionary] = jl.query_entries("clover", 50, "reading")
	_check(mid_reads.size() == 1, "multiple reading ticks merge into single journal entry (%d)" % mid_reads.size())
	_check(String(mid_reads[0].get("outcome", "")) == "in_progress", "active reading entry shows in_progress")

	# Interrupt reading explicitly via notify_external_override (no extra seat diary line needed)
	life.interrupt_resident_activity("clover", "external_override")
	await _frames(4)
	var after_int: Array[Dictionary] = jl.query_entries("clover", 50, "reading")
	_check(after_int.size() == 1, "interrupt updates same reading entry in place (still 1)")
	var first_entry: Dictionary = after_int[0]
	var first_entry_id: String = String(first_entry.get("entry_id", ""))
	var first_det: Dictionary = first_entry.get("detail", {})
	_check(String(first_entry.get("char_id", "")) == "clover", "entry records actual resident clover")
	_check(String(first_entry.get("item_id", "")) == STARTER_BOOK_ID, "entry records actual book item_id")
	_check(String(first_entry.get("scene_path", "")) == STARTER_COTTAGE, "entry records actual location scene_path")
	_check(String(first_entry.get("outcome", "")) == "interrupted", "entry records actual interrupted outcome")
	_check(float(first_det.get("end_progress", 0.0)) > float(first_det.get("start_progress", 0.0)) + 0.05, "entry records actual achieved reading progress")
	_check("山谷植物志" in String(first_entry.get("summary", "")), "entry summary names the real book")

	# Switch rooms repeatedly & save multiple times -> STILL strictly 1 reading entry!
	for _cycle in range(3):
		_check(g.load_scene_by_path(STARTER_ISLAND), "switch room to island")
		await _frames(4)
		_check(bool(g.save_world().get("ok", false)), "save while on island")
		_check(g.load_scene_by_path(STARTER_COTTAGE), "switch room back to cottage")
		await _frames(4)
		_check(bool(g.save_world().get("ok", false)), "save while in cottage")
	_check(jl.query_entries("", 50, "reading").size() == 1, "repeated room switches and saves never duplicate reading entry")

	# Hard reload from disk -> verify exact same single entry survives & shared by resident card + island journal!
	g.queue_free()
	await _frames(5)
	g = _spawn_game(slot)
	await _frames(10)
	await physics_frame
	g.autonomy_director.set_enabled(false)
	jl = g.world_session.journal_ledger
	var reloaded_reads: Array[Dictionary] = jl.query_entries("", 50, "reading")
	_check(reloaded_reads.size() == 1, "reload preserves exact single reading entry")
	_check(String(reloaded_reads[0].get("entry_id", "")) == first_entry_id, "reload preserves exact entry_id")
	_check(String(reloaded_reads[0].get("outcome", "")) == "interrupted", "reload preserves interrupted outcome")
	_check(jl.query_entries("clover", 50, "reading").size() == 1, "resident scope shows clover's reading entry")
	_check(jl.query_entries("marina", 50, "reading").is_empty(), "unrelated resident scope has zero entries from clover's past")
	# Verify HUD resident card & island journal toggle both render from same persisted ledger
	clover = g.rpc_daemon._find_resident("clover")
	g.pocket_hud.set_resident_card_open(true, clover)
	g.pocket_hud.res_journal_scope = "resident"
	g.pocket_hud._refresh_resident_card_contents()
	await _frames(2)
	_check(g.pocket_hud.diary_entries.size() == 1, "HUD diary_entries mirrors persisted factual journal")
	g.pocket_hud.res_journal_scope = "island"
	g.pocket_hud._refresh_resident_card_contents()
	await _frames(2)
	_check(g.pocket_hud.res_diary_vbox.get_child_count() == 1, "island journal UI renders exact same single entry")
	g.pocket_hud.set_resident_card_open(false)

	# =========================================================================
	# 3. Second distinct reading session completes naturally -> merges into 1 completed entry (total 2)
	# =========================================================================
	life = g.autonomy_director
	var s2: Dictionary = life.start_reading_activity("clover", STARTER_BOOK_ID, "autonomous", true)
	_check(bool(s2.get("ok", false)), "second reading session starts cleanly")
	life.advance_activities(25.0)
	var done_s2 := await _wait_until(func() -> bool:
		return not g.world_session.activities.has("clover") and clover.state != ValleyResidentActor.State.WALKING
	, 900)
	await _frames(4)
	_check(done_s2, "second reading session finishes and puts book back")
	var two_reads: Array[Dictionary] = jl.query_entries("clover", 50, "reading")
	_check(two_reads.size() == 2, "two distinct sessions produce exactly 2 reading entries (%d)" % two_reads.size())
	_check(String(two_reads[1].get("outcome", "")) == "completed", "second session records completed outcome")
	_check(String((two_reads[1].get("detail", {}) as Dictionary).get("returned_to", "")) == "world_surface", "second session records returned_to world_surface (got=%s, loc=%s)" % [String((two_reads[1].get("detail", {}) as Dictionary).get("returned_to", "")), str(g.world_session.item_ledger.get_item(STARTER_BOOK_ID).get("location", {}))])

	# =========================================================================
	# 4. Potting bench (watering_can) -> NEVER logged as book reading, NEVER prematurely claims watered!
	# =========================================================================
	var pot_node: Node3D = g.scene_loader.spawn_block_from_entry({
		"id": "in_potting_bench",
		"inst_uid": "test_potting_bench_01",
		"pos": [0.4, 0.0, 0.2],
		"rot_y": 0.0,
	}, false)
	await _frames(6)
	await physics_frame
	g.ensure_nav_graph_baked_now()
	_check(pot_node != null, "spawned potting bench for watering_can accuracy test")
	var sc_res: Dictionary = life.trigger_autonomous_step_for("clover", "study_craft", true)
	await _frames(6)
	# If desk/bookcase scored higher than potting bench, invoke potting bench directly via affordance lookup
	var pot_entries: Array[Dictionary] = jl.query_entries("clover", 50, "tool_pickup")
	if pot_entries.is_empty():
		var affs: Array[Dictionary] = life.discover_scene_affordances(clover)
		for a in affs:
			if String(a.get("inst_uid", "")) == "test_potting_bench_01":
				life._perform_arrival_affordance(clover, life._actor_states.get("clover", {}), a)
				await _frames(4)
				break
		pot_entries = jl.query_entries("clover", 50, "tool_pickup")
	_check(clover.equipped_prop_id == "watering_can", "clover equips real watering_can at potting bench")
	_check(pot_entries.size() == 1, "potting bench records tool_pickup entry (%d)" % pot_entries.size())
	if pot_entries.size() == 1:
		var pe: Dictionary = pot_entries[0]
		var ps: String = String(pe.get("summary", ""))
		_check(String(pe.get("item_title", "")) == "水壶", "tool_pickup records item_title 水壶")
		_check(String(pe.get("outcome", "")) == "tool_held", "tool_pickup records outcome tool_held")
		_check(not ("书" in ps) and not ("藏书" in ps) and not ("翻看" in ps), "watering_can NEVER logged as reading book (%s)" % ps)
		_check(not ("已浇" in ps) and not ("浇过" in ps) and not ("浇完" in ps), "watering_can NEVER prematurely logged as watered (%s)" % ps)
	_check(jl.query_entries("clover", 50, "reading").size() == 2, "potting bench never increases reading entry count")

	# =========================================================================
	# 5. Save failure rollback + retry, backward-compat old save, corrupted journal guard
	# =========================================================================
	var slot_dir := ProjectSettings.globalize_path("user://worlds/" + slot)
	var tmp_blocker := slot_dir.path_join("world.json.tmp")
	DirAccess.make_dir_recursive_absolute(tmp_blocker)
	var count_before_fail: int = jl.entries.size()
	var fail_res: Dictionary = g.world_session.commit_journal_fact(g.scene_loader, g.solar_hour, {
		"kind": "daily",
		"icon": "leaf",
		"char_id": "clover",
		"scene_path": STARTER_COTTAGE,
		"source": "player",
		"outcome": "done",
		"summary": "测试保存失败回滚",
	})
	_check(not bool(fail_res.get("ok", true)), "commit_journal_fact fails when world.json.tmp is blocked")
	_check(jl.entries.size() == count_before_fail, "failed save rolls back journal_ledger cleanly")
	DirAccess.remove_absolute(tmp_blocker)
	var retry_res: Dictionary = g.world_session.commit_journal_fact(g.scene_loader, g.solar_hour, {
		"kind": "daily",
		"icon": "leaf",
		"char_id": "clover",
		"scene_path": STARTER_COTTAGE,
		"source": "player",
		"outcome": "done",
		"summary": "重试保存成功",
	})
	_check(bool(retry_res.get("ok", false)) and bool(retry_res.get("durable", false)), "retry commit_journal_fact succeeds durably after unblocking")
	_check(jl.entries.size() == count_before_fail + 1, "journal_ledger has retried entry")

	# Old save compatibility (strip "journal" key from world.json)
	var save_path := slot_dir.path_join("world.json")
	var env_old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	(env_old["world"] as Dictionary).erase("journal")
	var fa_old := FileAccess.open(save_path, FileAccess.WRITE)
	fa_old.store_string(JSON.stringify(env_old))
	fa_old.close()
	var bak_p := slot_dir.path_join("world.json.bak")
	if FileAccess.file_exists(bak_p):
		DirAccess.remove_absolute(bak_p)
	g.queue_free()
	await _frames(5)
	g = _spawn_game(slot)
	await _frames(8)
	_check(g.world_session.load_error.is_empty(), "old save without journal field loads cleanly")
	_check(g.world_session.journal_ledger.entries.is_empty(), "old save initializes empty journal safely")
	g.queue_free()
	await _frames(4)

	# Corrupted journal guard
	var bad_slot := _make_temp_slot("badjrn")
	var bad_dir := ProjectSettings.globalize_path("user://worlds/" + bad_slot)
	DirAccess.make_dir_recursive_absolute(bad_dir)
	var bad_env: Dictionary = env_old.duplicate(true)
	(bad_env["world"] as Dictionary)["journal"] = "corrupted_not_array"
	var bad_bytes: PackedByteArray = JSON.stringify(bad_env).to_utf8_buffer()
	var fa_bad := FileAccess.open(bad_dir.path_join("world.json"), FileAccess.WRITE)
	fa_bad.store_buffer(bad_bytes)
	fa_bad.close()
	g = _spawn_game(bad_slot)
	await _frames(8)
	_check(g.world_session.load_error == "invalid_journal", "corrupted journal save is rejected with invalid_journal (%s)" % g.world_session.load_error)
	_check(FileAccess.get_file_as_bytes(bad_dir.path_join("world.json")) == bad_bytes, "corrupted journal save bytes remain untouched")

	# =========================================================================
	# 6. G6-5 Personal Journal Isolation: Zero island_summary leak & scoped participation
	# =========================================================================
	var jl_iso = preload("res://scripts/valley_journal_ledger.gd").new()
	jl_iso.record_fact({
		"merge_key": "g6_lake_sunset",
		"kind": "fishing_sunset",
		"char_id": "clover",
		"participants": ["clover", "marina"],
		"scene_path": STARTER_ISLAND,
		"place_name": "山谷湖畔",
		"day_serial": 2,
		"source": "live",
		"outcome": "completed",
		"summary": "在山谷湖畔钓了一下午金斑鲤鱼，傍晚和Marina一起看了日落",
		"detail": {
			"activity_start_t": 14.0,
			"participation": {
				"clover": [{"start_t": 14.0, "end_t": 18.0}],
				"marina": [{"start_t": 17.5, "end_t": 18.0}],
			},
			"timeline": [
				{"t": 14.5, "actor_id": "clover", "kind": "fishing", "summary": "在山谷湖畔钓起了金斑鲤鱼"},
				{"t": 17.6, "actor_id": "marina", "kind": "sunset", "summary": "在山谷湖畔一起看了日落"},
			],
			"resident_summaries": {
				"clover": "在山谷湖畔钓到了金斑鲤鱼，傍晚看了日落",
			},
		},
	})
	var marina_view: Array[Dictionary] = jl_iso.query_entries("marina", 10, "fishing_sunset")
	_check(marina_view.size() == 1, "late joiner marina sees shared sunset entry")
	if marina_view.size() == 1:
		var me: Dictionary = marina_view[0]
		var m_det: Dictionary = me.get("detail", {})
		var m_part: Dictionary = m_det.get("participation", {})
		_check(not me.has("island_summary"), "personal journal strictly strips island_summary")
		_check(bool(me.get("joined_late", false)), "late joiner flagged joined_late=true")
		_check(m_part.keys().size() == 1 and m_part.has("marina") and not m_part.has("clover"),
			"personal journal filters detail.participation strictly to requesting resident")
		_check(not m_det.has("resident_summaries") and not m_det.has("activity_start_t"),
			"personal journal strips other residents' summaries and pre-join activity_start_t")
		_check((m_det.get("timeline", []) as Array).size() == 1, "late joiner timeline excludes pre-join actions")
		_check(not ("金斑鲤鱼" in String(me.get("summary", ""))) and "日落" in String(me.get("summary", "")),
			"late joiner summary never leaks pre-join fishing summary")
	var island_view: Array[Dictionary] = jl_iso.query_entries("", 10, "fishing_sunset")
	_check(island_view.size() == 1 and "金斑鲤鱼" in String(island_view[0].get("summary", "")),
		"island-wide journal retains full canonical summary")
	var i_part: Dictionary = (island_view[0].get("detail", {}) as Dictionary).get("participation", {})
	_check(i_part.has("clover") and i_part.has("marina"), "island-wide journal preserves all participants")

	# Late joiner with no timeline/summary must still NEVER inherit full pre-join island summary
	jl_iso.record_fact({
		"kind": "dinner",
		"char_id": "clover",
		"participants": ["clover", "marina"],
		"scene_path": STARTER_COTTAGE,
		"place_name": "山谷小屋",
		"source": "live",
		"outcome": "completed",
		"summary": "在山谷小屋忙活了一小时做烤鱼，后来一起吃晚饭",
		"detail": {
			"participation": {
				"clover": [{"start_t": 17.0, "end_t": 19.0}],
				"marina": [{"start_t": 18.2, "end_t": 19.0}],
			},
		},
	})
	var m_din: Array[Dictionary] = jl_iso.query_entries("marina", 10, "dinner")
	_check(m_din.size() == 1 and not m_din[0].has("island_summary") and not ("忙活了一小时做烤鱼" in String(m_din[0].get("summary", ""))),
		"late joiner without timeline never falls back to pre-join island summary")

	g.queue_free()
	await _frames(4)
	_cleanup_temp_slots()
	print("JOURNAL_FACTS checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
