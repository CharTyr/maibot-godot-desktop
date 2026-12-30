extends "res://tools/isle_home_routine_check.gd"
## Run the actual short pauses and walks that accelerated day tests skip.


func _run() -> void:
	catalog.load_all()
	await _start_world(true)
	k.teleport_player_to_cell(k.tile_map.get_plaza_cabin_cell() + Vector2i(1, 5))
	_check_first_outing()
	_check_observation()
	_check_partner_goals()
	_check_blocked_return()
	_check_home_needs()
	k.shutdown_kernel()
	k.queue_free()
	await process_frame
	await _start_world(false)
	_check_dock_return()
	k.shutdown_kernel()
	k.queue_free()
	await process_frame
	print("[SUMMARY] autonomy_pacing passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


func _start_world(lake: bool) -> void:
	k = Kernel.new()
	root.add_child(k)
	var args := PackedStringArray(["--volatile-world", "--isle-seed=20260404", "--isle-sim-utc=1781488800", "--no-resident-gateway"])
	check(k.boot(null, args, OS.get_user_data_dir()).ok and k.session.volatile_mode, "isolated world")
	k.set_process(false)
	k.player_controller.set_process(false)
	k.world_props.catalog = catalog
	k.interior_stage.catalog = catalog
	k.ui_root.onboarding_ui.chosen_lake = lake
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	_pitch_near_spawn()
	k._manage_cabin()
	await physics_frame
	await physics_frame


func _check_first_outing() -> void:
	var life := k.hero_life
	var start := k.clock.sim_now_utc_override
	var profile := k.villagers.document("clover")
	var serial := k.villagers.life.serial
	var visits: Array[String] = []
	var kinds := {}
	var started := -1
	for frame in 3600:
		k.clock.sim_now_utc_override = start + frame / 10
		var previous := life.activity
		life.tick(k, 0.1)
		k.player_controller._process(0.1)
		k.player_actor._process(0.1)
		if previous != life.activity and life.activity == "micro_stroll":
			visits.append(life._stroll_context)
			kinds[life._stroll_context] = true
		if not life.routine.last_choice.is_empty():
			started = frame / 10
			break
	print("OUTING ", visits, " -> ", life.routine.last_choice, " at ", started, "s")
	check(kinds.size() >= 3, "varied short visits before the first task", visits)
	check(started >= 299 and started < 360, "short visits do not starve the five-minute schedule", started)
	check(k.villagers.document("clover") == profile and k.villagers.life.serial == serial, "no profile changes or journal spam while strolling")
	var choices: Array[Dictionary] = [{"context": "bench"}, {"context": "bench_duet"}, {"context": "tree"}]
	life._remember_pastime("bench_duet")
	check(life._pick_pastime(k, choices, "context").context == "tree", "co-sitting and sitting alone share recency")
	var indoor: Array[Dictionary] = [{"vignette_kind": "easel"}, {"vignette_kind": "easel"}, {"vignette_kind": "window_peek"}]
	life._remember_pastime("easel")
	check(life._pick_pastime(k, indoor, "vignette_kind").vignette_kind == "window_peek", "multiple easels do not cause a repeat")
	life.interrupt(k, true)
	check(life.idle == 0 and not life.walking and not k.player_controller.is_moving(), "player gets a fresh idle interval")
	life.player_hold = 0.0


func _check_observation() -> void:
	var life := k.hero_life
	var here := k.player_actor.current_anchor_pos
	var spec := {"context": "bug_watch", "watch_uid": "test_bug", "face": here + Vector3.LEFT * 2.0}
	life._begin_outdoor_micro_excursion_at(k, spec)
	check(life.activity.is_empty(), "skip a bug that left before arrival")
	var bug := {"uid": "test_bug", "world_pos": here + Vector3.RIGHT * 2.0}
	k.bugs.active_bugs[bug.uid] = bug
	life._begin_outdoor_micro_excursion_at(k, spec)
	check(life.activity == "micro_stroll" and life._stroll_focus == bug.world_pos, "look at the live bug position")
	bug.ai_state = "chasing"
	life._micro_cd = 0.0
	_frames(3)
	check(life.activity.is_empty() and not k.player_actor.has_curiosity_gaze(), "stop watching a pursuing insect")
	k.bugs.active_bugs.erase(bug.uid)
	var shadow := {"uid": "test_shadow", "world_pos": here + Vector3.BACK * 2.0}
	k.fishing.active_shadows[shadow.uid] = shadow
	life._begin_outdoor_micro_excursion_at(k, {"context": "fish_watch", "watch_uid": shadow.uid})
	check(life.activity == "micro_stroll" and life._stroll_focus == shadow.world_pos, "watch an identified fish")
	k.fishing.active_shadows.erase(shadow.uid)
	life._micro_cd = 0.0
	_frames(3)
	check(life.activity.is_empty(), "stop when the shadow vanishes")
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 10)
	life._begin_outdoor_micro_excursion_at(k, {"context": "partner_visit", "face": here})
	check(life.activity.is_empty(), "no greeting after the partner goes indoors")


func _check_partner_goals() -> void:
	var aut := k.autonomy
	var actor := k.world_props.get_npc_actor("starter_uchi")
	var day := k.clock.get_current_day_key()
	var plan := {"last_outdoor_activity": "seated"}
	var repeats := 0
	for i in 20:
		plan.replan_seq = i
		aut._assign_next_goal("starter_uchi", actor, plan, k.tile_map, k.tile_nav, k.db, day, 20, k.session.world_seed)
		if plan.mode == "walk_to_seat":
			repeats += 1
	check(repeats == 0, "partner takes a walk after getting up instead of rebooking the bench")
	check(not ("垂钓" in aut.ACTIVITIES[1].label), "a shoreline view is not described as fishing")


func _check_blocked_return() -> void:
	var life := k.hero_life
	k.villagers.life.energy = 20.0
	life._go_home(k, "rest")
	var action := k.player_controller._pending_action.duplicate(true)
	check(action.get("rest") == "rest", "local resident starts a route home")
	life.interrupt(k, true)
	k._on_pending_action_aborted(action, "blocked")
	check(k.villagers.life.mode == "awake", "a late route failure cannot put the player to sleep")
	life.player_hold = 0.0
	life._go_home(k, "rest")
	var next := k.player_controller._pending_action.duplicate(true)
	k.player_controller.cancel_click_walk()
	k._on_pending_action_aborted(action, "blocked")
	check(k.villagers.life.mode == "awake" and life.walking, "stale return cannot finish a newer route")
	k._on_pending_action_aborted(next, "blocked")
	check(k.villagers.life.mode == "rest" and not k.villagers.life.home_rest and not life.walking, "blocked on the way home, rest where the walk stopped")
	check(life.request_rest(k, "awake", true).ok, "wake from local fallback")
	life.wake_grace = 0.0
	k.villagers.life.energy = 90.0


func _check_home_needs() -> void:
	var life := k.hero_life
	check(k.enter_player_home().ok, "home for meal and bedtime checks")
	life.interrupt(k)
	life._indoor_roam_cd = 0.1
	k.pockets.add_item("fruit_apple", 1)
	k.villagers.life.fullness = 25.0
	_frames(46 * 30)
	check(k.villagers.life.fullness > Life.HUNGRY and k.is_interior_active(), "hungry resident eats before wandering indoors")
	k.clock.sim_now_utc_override += (22 - int(k.clock.get_datetime().hour)) * 3600
	k.villagers.life.energy = 65.0
	life._indoor_roam_cd = 0.1
	_frames(46 * 30)
	check(k.villagers.life.mode == "sleep", "night fatigue wins over another indoor hobby", k.villagers.life.mode)


func _check_dock_return() -> void:
	# Exact offset where the resident stopped after fishing on day six of the island simulation.
	var edge := k.tile_map.get_airport_tile() + Vector2i(-1, 2)
	k.teleport_player_to_cell(edge)
	k.player_actor.current_anchor_pos = k.tile_map.cell_center_world(edge.x, edge.y) + Vector3(-0.038111, 0, 0.26924)
	k.player_actor.position = k.player_actor.current_anchor_pos
	k.villagers.life.energy = 25.0
	k.hero_life._go_home(k, "rest")
	for frame in 1200:
		k.hero_life.tick(k, 1.0 / 60)
		k.player_controller._process(1.0 / 60)
		if not k.hero_life.walking:
			break
	check(k.villagers.life.mode == "rest" and k.villagers.life.home_rest, "walk home from the fishing spot past the dock obstacle", k.get_player_cell())
