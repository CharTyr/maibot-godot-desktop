extends "res://tools/isle_home_routine_check.gd"
## Exercise the same leased requests, drop cells and persistent save as play.
const Gather = preload("res://scripts/isle/agents/isle_resource_gathering.gd")


func _run() -> void:
	path = OS.get_user_data_dir().path_join("gather_%d" % Time.get_ticks_usec())
	_open()
	k.player_controller.set_process(false)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	_pitch_near_spawn()
	k._manage_cabin()
	await physics_frame
	await physics_frame
	_check_resources()
	k.queue_free()
	await process_frame
	print("[SUMMARY] gathering passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


func _walk_to_task(hero: Dictionary, task: String) -> Dictionary:
	for target in k.resident_gateway._handle_observe("clover").isle.targets:
		if target.task != task:
			continue
		var walk := submit(hero, "walk", {"pid": target.pid}, "walk_" + target.pid)
		if not walk.ok:
			continue
		_frames(1800)
		if k.get_player_cell() == Vector2i(target.stand_x, target.stand_z):
			check(true, "walk to " + task)
			return {"pid": target.pid, "task": task}
	check(false, "reachable " + task, k.hero_life.targets(k))
	return {}


func _check_resources() -> void:
	var life := k.hero_life
	var miner := k.rocks_dig
	check(not Gather.local_need(k, "chop_tree"), "no spending from an empty wallet")
	k.wallet.credit_bells(4000)
	k.pockets.add_item("fruit_apple", 1)
	_local_round()
	k.clock.advance_simulated_seconds(86400)
	check(k.check_and_apply_day_rollover().ok, "refresh after local work")
	var axe_slot := k.pockets.find_first_tool_slot(Gather.AXE)
	if axe_slot >= 0:
		k.pockets.remove_slot(axe_slot)
	var hero := login("clover", 1)
	var manager := login("starter_uchi", 2)
	var wood := _walk_to_task(hero, "chop_tree")
	if wood.is_empty():
		return
	check(not submit(manager, "tend", wood, "denied").ok, "manager cannot gather")
	k.pockets.add_item("tool_iron_axe", 1)
	k.pockets.equip_slot(k.pockets.find_first_tool_slot("tool_iron_axe"))
	var before := House.funds(k)
	var unsafe := submit(hero, "tend", wood, "no_tool")
	check(unsafe.get("reason") == "need_non_felling_axe" and House.funds(k) == before, "agent never auto-buys or fells", unsafe)
	k.pockets.add_item("tool_stone_axe", 1)
	_check_blocked(hero, wood)
	var prev := k.pockets.equipped_slot
	var snapshot := k.pockets.to_dict().duplicate(true)
	var serial := k.villagers.life.serial
	k.save_store._test_fail_before_rename = true
	var failed_cut := submit(hero, "tend", wood, "failed_cut")
	k.save_store._test_fail_before_rename = false
	check(not failed_cut.ok and k.pockets.to_dict() == snapshot and k.villagers.life.serial == serial and not miner.tree_chops_today.has(wood.pid), "rollback includes tools, drops, counters and journal", failed_cut)
	for i in 3:
		var rid := "chop_%d" % i
		var cut := submit(hero, "tend", wood, rid)
		check(cut.ok and cut.item_id in Gather.WOOD and cut.remaining == 2 - i and k.pockets.count_item(cut.item_id) > 0, "actual wood in pocket", cut)
		check(submit(hero, "tend", wood, rid).get("replayed", false) and miner.tree_chops_today.get(wood.pid) == i + 1, "retry does not strike twice")
	check(k.pockets.equipped_slot == prev and k.tile_map.placements[wood.pid].kind != "stump", "tree and previous equipment intact")
	check(submit(hero, "tend", wood, "extra").get("reason") == "tree_wood_exhausted", "daily wood cap")
	var ore := _walk_to_task(hero, "hit_rock")
	if ore.is_empty():
		return
	k.stamina.current = 1
	var danger := submit(hero, "tend", ore, "smash")
	check(danger.get("reason") == "would_smash_rock" and k.stamina.current == 1 and k.tile_map.placements.has(ore.pid), "never smash", danger)
	k.stamina.current = 0
	var hit := submit(hero, "tend", ore, "ore")
	check(hit.ok and hit.item_id in Gather.MINERALS and hit.remaining == 7 and k.pockets.count_item(hit.item_id) > 0, "real mineral in pocket", hit)
	check(submit(hero, "tend", ore, "ore").get("replayed", false) and miner.rock_hits_today.get(ore.pid) == 1, "mining retry")
	miner.rock_combo_start_ms[ore.pid] = Time.get_ticks_msec() - 11000
	miner.rock_combo_start_unix[ore.pid] = int(Time.get_unix_time_from_system()) - 11
	check(submit(hero, "tend", ore, "late").get("reason") == "rock_exhausted", "no late mining")
	check(life.targets(k).all(func(t): return t.pid != ore.pid and t.pid != miner.money_rock_id), "no expired or money rocks")
	k.clock.advance_simulated_seconds(86400)
	check(k.check_and_apply_day_rollover().ok and not miner.tree_chops_today.has(wood.pid) and not miner.rock_hits_today.has(ore.pid), "new day refreshes both resources")
	_check_materials(hero)
	check(k.session.validate_all_modules().is_empty(), "valid world")


func _check_blocked(hero: Dictionary, wood: Dictionary) -> void:
	var p: Dictionary = k.tile_map.placements[wood.pid]
	var ids := []
	for cell in k.trees.find_free_drop_cells(p.cx, p.cz, 12):
		ids.append(k.trees.spawn_ground_item(cell.x, cell.y, "tree_branch").id)
	var blocked := submit(hero, "tend", wood, "blocked")
	check(blocked.get("reason") == "surrounding_blocked" and not k.rocks_dig.tree_chops_today.has(wood.pid), "blocked ground consumes no strike")
	for pid in ids:
		k.tile_map.remove_placement(pid)
	var saved := k.pockets.to_dict().duplicate(true)
	for i in k.pockets.capacity:
		if k.pockets.get_slot(i).get("id") in Gather.WOOD:
			k.pockets.remove_slot(i, k.pockets.get_slot(i).qty)
	while k.pockets.count_free_slots() > 0:
		if not k.pockets.add_item("furn_wooden_chair", 1).ok:
			break
	var slots := k.pockets.to_dict().duplicate(true)
	var count := k.tile_map.placements.size()
	var full := submit(hero, "tend", wood, "full")
	check(full.get("reason") == "pocket_full" and k.pockets.to_dict() == slots and k.tile_map.placements.size() == count and not k.rocks_dig.tree_chops_today.has(wood.pid), "failed pickup leaves no drop or strike", full)
	k.pockets.from_dict(saved)


func _local_round() -> void:
	var life := k.hero_life
	var before := House.funds(k)
	for task in Gather.TASKS:
		var choices := life.routine.options(k, life.targets(k)).filter(func(o): return o.kind == task)
		check(not choices.is_empty(), "local plan " + task, life.targets(k))
		if choices.is_empty():
			continue
		check(life.start(k, choices[0]), "start " + task)
		life.routine.remember(k, task)
		_frames(1800)
		var latest: Dictionary = k.villagers.life.entries.back()
		check(latest.kind == task and k.pockets.count_item(latest.details.item_id) > 0, "local return " + task, latest)
		check(not life.routine.options(k, life.targets(k)).any(func(o): return o.kind == task), "local cooldown")
	check(k.pockets.count_item(Gather.AXE) == 1 and before - House.funds(k) == 800, "one shared basic axe")
	k.teleport_player_to_cell(k._get_initial_spawn_cell())


func _check_materials(hero: Dictionary) -> void:
	var bp := Onboarding.HouseBlueprint.default_blueprint_for_stage(1)
	var project := k.renovation_create_project_op("小屋", bp)
	check(project.ok, "approved house project", project)
	if not project.ok:
		return
	var ren := k.home.renovation
	check(ren.active_project.reserve_materials.is_empty(), "no automatic donation")
	var used := 0
	for id in ["wood_normal", "wood_soft", "stone"]:
		var qty := k.pockets.count_item(id)
		if qty == 0:
			continue
		var result := submit(hero, "contribute_renovation", {"item_id": id, "qty": qty}, "give_" + id)
		check(result.ok and ren.active_project.reserve_materials.get(id) == qty and k.pockets.count_item(id) == 0, "contribute real " + id, result)
		used += qty
	check(used > 0, "actual materials reached project")
