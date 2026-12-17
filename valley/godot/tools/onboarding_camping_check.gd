extends SceneTree
## Godot --headless --audio-driver Dummy --fixed-fps 30 --path valley/godot --script res://tools/onboarding_camping_check.gd -- --volatile-world --force-onboarding
## Stage 5C Regression: Full 4-phase ACNH-style camping onboarding flow (Boarding Ticket ->
## Calm Wild Landing & Tent Pitching -> First Fruit Forage -> Camp Naming Ceremony ->
## HUD Unfold + 220 Allowance + Arrival Journal Entry) & "岛上小事" milestones claiming & reload persistence.

var checks: int = 0
var failures: int = 0
var _temp_slots: Array[String] = []


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--volatile-world"):
		print("Run with -- --volatile-world --force-onboarding")
		quit(1)
		return
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1


func _frames(count: int) -> void:
	for _i in range(count):
		await process_frame


func _make_temp_slot(tag: String) -> String:
	var s := "qa_onboard5c_%s_%d_%d" % [tag, OS.get_process_id(), Time.get_ticks_usec()]
	_temp_slots.append(s)
	return s


func _cleanup_temp_slots() -> void:
	for slot in _temp_slots:
		var base_dir := "user://worlds/" + slot
		var abs_dir := ProjectSettings.globalize_path(base_dir)
		for fn in ["world.json", "world.json.bak", "world.json.tmp", "world.json.bak.tmp"]:
			var fp := abs_dir.path_join(fn)
			if FileAccess.file_exists(fp):
				DirAccess.remove_absolute(fp)
		if DirAccess.dir_exists_absolute(abs_dir):
			DirAccess.remove_absolute(abs_dir)
	_temp_slots.clear()


func _spawn_game(slot_override: String = "") -> Control:
	var game: Control = load("res://scenes/main.tscn").instantiate()
	if not slot_override.is_empty():
		game.set("startup_world_slot_override", slot_override)
	root.add_child(game)
	if game.get("autonomy_director") != null:
		game.autonomy_director.set_enabled(false)
	return game


func _free_game(game: Node) -> void:
	if game != null and is_instance_valid(game):
		game.queue_free()


func _run() -> void:
	root.size = Vector2i(1320, 828)
	var slot_name: String = _make_temp_slot("flow")
	var g := _spawn_game(slot_name)
	await _frames(10)
	await physics_frame
	await physics_frame

	var rt: ValleyGameplayRuntime = g.gameplay_runtime
	var hud: ValleyPocketHud = g.pocket_hud
	var flow = hud.onboarding_flow
	var ws = g.world_session

	# 1. Fresh consumer arrival enters ticket phase and hides everyday HUD chrome
	_check(flow != null and flow.is_active(), "forced fresh launch starts onboarding_flow")
	_check(rt.onboarding.phase == "ticket" and rt.onboarding.settlement_stage == "wild", "initial onboarding phase is ticket / wild")
	_check(rt.economy.get_balance("player") == 0, "fresh wild onboarding starts player balance at 0")
	_check(not hud.top_left_shell.visible and not hud.top_right_portraits_box.visible and not hud.bottom_dock_shell.visible, "everyday HUD shells remain hidden during ticket phase")

	# 2. Submit Boarding Ticket -> loads selected wild layout, calm Clover, pitch_tent phase
	var lay_res: Dictionary = flow.submit_ticket_values("阿柚", 9, 21, "south", "twin_bank")
	await _frames(6)
	await physics_frame
	_check(bool(lay_res.get("ok", false)), "submit_ticket_values applies twin_bank wild island")
	_check(rt.onboarding.phase == "pitch_tent", "phase advances to pitch_tent after boarding ticket")
	_check(String(ws.settings.get("hemisphere", "")) == "south", "hemisphere persisted as south")
	_check(g.scene_loader.outdoor_buildings.is_empty(), "wild island has zero prebuilt cottages")
	_check(g.scene_loader.resident_actors.size() == 1 and g.scene_loader.resident_actors[0].state == ValleyResidentActor.State.STANDING, "Clover stands calmly during arrival (no waving/seat)")
	_check(not hud.top_left_shell.visible and not hud.bottom_dock_shell.visible, "HUD shells remain hidden during pitch_tent")

	# 3. Pitch camp tent -> enters gather_fruit, completes pitch_tent milestone
	var pitch_res: Dictionary = flow.confirm_tent_at(Vector3(-2.0, 0.0, -2.0))
	await _frames(6)
	await physics_frame
	_check(bool(pitch_res.get("ok", false)), "confirm_tent_at pitches real camp tent and campfire")
	_check(rt.onboarding.phase == "gather_fruit" and rt.onboarding.settlement_stage == "tent", "phase advances to gather_fruit and stage to tent")
	_check(rt.milestones.get_state("pitch_tent") == "completed", "pitch_tent milestone becomes claimable immediately")
	_check(not hud.top_left_shell.visible, "HUD remains hidden during first fruit gather phase")

	# 4. Drop & pick up 2 real apples via ValleyCommandInput -> advances to name_island
	var tree_uid: String = ""
	for tid_k in rt.foraging.trees.keys():
		var td: Dictionary = rt.foraging.trees[tid_k]
		if String(td.get("scene_path", "")) == ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH:
			tree_uid = String(tid_k)
			break
	_check(not tree_uid.is_empty(), "wild island registered apple trees for foraging")
	var picked: int = 0
	for _attempt in range(2):
		if g.command_input._try_handle_special_asset_left_click(tree_uid):
			var fallen: Array[Dictionary] = rt.foraging.list_fruits_in_scene(ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH, "world_ground")
			if not fallen.is_empty():
				var fuid: String = String(fallen[0].get("fruit_uid", ""))
				if g.command_input._pickup_fruit_by_uid(fuid):
					picked += 1
	await _frames(4)
	_check(picked == 2 and rt.onboarding.gathered_count == 2, "picking 2 apples via real command input increments gather count to 2")
	_check(rt.onboarding.phase == "name_island", "collecting 2nd apple triggers name_island phase")
	_check(rt.milestones.get_state("first_forage") == "completed", "first_forage milestone becomes claimable")

	# 5. Complete camp naming -> 220 allowance, Journal #1, HUD unfolds
	var name_res: Dictionary = flow.confirm_island_name("青柚湾")
	await _frames(6)
	await physics_frame
	_check(bool(name_res.get("ok", false)), "confirm_island_name completes onboarding cleanly")
	_check(ws.island_name == "青柚湾" and bool(ws.settings.get("onboarded", false)), "island name and onboarded flag saved")
	_check(rt.onboarding.phase == "settled" and not flow.is_active(), "onboarding_flow deactivates upon naming completion")
	_check(rt.economy.get_balance("player") == 220, "starter camping allowance grants 220 Windbell Coins")
	_check(hud.top_left_shell.visible and hud.top_right_portraits_box.visible and hud.bottom_dock_shell.visible, "everyday HUD unfolds once settled")

	var has_arrival_journal: bool = false
	for je in ws.journal_ledger.query_entries():
		if "登岛纪念日" in String((je as Dictionary).get("summary", "")) and "青柚湾" in String((je as Dictionary).get("summary", "")):
			has_arrival_journal = true
			break
	_check(has_arrival_journal, "arrival journal entry recorded with island name")

	# 6. Claim completed milestones (+100 +60 = 380) and verify double-claim blocked
	_check(rt.milestones.get_claimable_count() == 2, "2 milestones claimable after arrival")
	var c1: Dictionary = rt.claim_island_milestone("pitch_tent")
	var c2: Dictionary = rt.claim_island_milestone("first_forage")
	var c_dup: Dictionary = rt.claim_island_milestone("pitch_tent")
	_check(bool(c1.get("ok", false)) and bool(c2.get("ok", false)), "claiming completed milestones succeeds")
	_check(not bool(c_dup.get("ok", true)) and String(c_dup.get("reason", "")) == "already_claimed", "duplicate claim blocked")
	_check(rt.economy.get_balance("player") == 380, "balance updated to 380 after claiming 100 + 60 rewards")

	# Verify milestones popover renders clean labels
	hud.toggle_milestones_popover()
	await _frames(3)
	var expected_ms: int = rt.milestones.MILESTONE_DEFS.size()
	_check(hud.milestones_popover.visible and hud._milestones_vbox.get_child_count() == expected_ms, "milestones popover shows all %d 岛上小事 rows" % expected_ms)
	hud.toggle_milestones_popover()

	# 7. Reload saved slot -> stays settled without re-running wizard, preserves coins/name/milestones
	_free_game(g)
	await _frames(5)
	var g2 := _spawn_game(slot_name)
	await _frames(10)
	await physics_frame
	var rt2: ValleyGameplayRuntime = g2.gameplay_runtime
	var hud2: ValleyPocketHud = g2.pocket_hud
	_check(rt2.onboarding.phase == "settled" and rt2.onboarding.settlement_stage == "tent", "reload restores settled onboarding with tent settlement")
	_check(not hud2.onboarding_flow.is_active() and hud2.top_left_shell.visible, "reload does not re-trigger onboarding and shows HUD")
	_check(g2.world_session.island_name == "青柚湾" and rt2.economy.get_balance("player") == 380, "reload preserves island name and 380 coin balance")
	_check(rt2.milestones.get_state("pitch_tent") == "claimed" and rt2.milestones.get_state("first_forage") == "claimed", "reload preserves claimed milestone states")

	_free_game(g2)
	await _frames(4)
	_cleanup_temp_slots()
	print("ONBOARDING_CAMPING checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
