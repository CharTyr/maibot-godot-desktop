extends "res://tools/isle_home_routine_check.gd"
## Exercise the same leased requests, drop cells and persistent save as play.
const Gather = preload("res://scripts/isle/agents/isle_resource_gathering.gd")


func _run() -> void:
	var base_path := OS.get_user_data_dir().path_join("gather_%d" % Time.get_ticks_usec())
	path = base_path
	_open()
	k.player_controller.set_process(false)
	catalog.load_all()
	k.interior_stage.catalog = catalog
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	_pitch_near_spawn()
	k._manage_cabin()
	await physics_frame
	await physics_frame
	_check_resources()
	if k != null and is_instance_valid(k):
		k.shutdown_kernel()
		root.remove_child(k)
		k.free()
	_rm_tree(base_path)
	await process_frame
	var tools_path := base_path + "_tools"
	path = tools_path
	_open()
	k.interior_stage.catalog = catalog
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	_pitch_near_spawn()
	_check_handhelds()
	if k != null and is_instance_valid(k):
		k.shutdown_kernel()
		root.remove_child(k)
		k.free()
	_rm_tree(tools_path)
	await process_frame
	print("[SUMMARY] gathering passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := abs_dir.path_join(fn)
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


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
	var shovel_slot := k.pockets.find_first_tool_slot(Gather.SHOVEL)
	if shovel_slot >= 0:
		k.pockets.remove_slot(shovel_slot)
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
	check(not k.player_actor.is_tool_action_active(), "rejected strike stays still")
	for i in 3:
		var rid := "chop_%d" % i
		var cut := submit(hero, "tend", wood, rid)
		check(cut.ok and cut.item_id in Gather.WOOD and cut.remaining == 2 - i and k.pockets.count_item(cut.item_id) > 0, "actual wood in pocket", cut)
		check(k.player_actor.get_tool_action_kind() == "chop_axe" and k.player_actor.equipped_prop_id == "camp_axe_stone", "show borrowed axe", k.player_actor.equipped_prop_id)
		_frames(30)
		check(k.player_actor.equipped_prop_id == "camp_axe_iron" and k.pockets.equipped_slot == prev, "return to selected tool")
		check(submit(hero, "tend", wood, rid).get("replayed", false) and miner.tree_chops_today.get(wood.pid) == i + 1, "retry does not strike twice")
	check(k.pockets.equipped_slot == prev and k.tile_map.placements[wood.pid].kind != "stump", "tree and previous equipment intact")
	check(submit(hero, "tend", wood, "extra").get("reason") == "tree_wood_exhausted", "daily wood cap")
	check(not k.player_actor.is_tool_action_active(), "replay and expired strike stay still")
	var ore := _walk_to_task(hero, "hit_rock")
	if ore.is_empty():
		return
	var no_sh := submit(hero, "tend", ore, "no_shovel")
	check(no_sh.get("reason") == "need_shovel", "axe cannot mine rock without shovel", no_sh)
	k.pockets.add_item(Gather.SHOVEL, 1)
	k.stamina.current = 1
	var danger := submit(hero, "tend", ore, "smash")
	check(danger.get("reason") == "would_smash_rock" and k.stamina.current == 1 and k.tile_map.placements.has(ore.pid), "never smash", danger)
	k.stamina.current = 0
	var hit := submit(hero, "tend", ore, "ore")
	check(k.player_actor.get_tool_action_kind() == "hit_rock", "resident rock motion")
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
	var before := k.pockets.to_dict().duplicate(true)
	for op in ["chop_tree", "fell_tree"]:
		var result: Dictionary = k.rocks_dig.call(op, wood.pid, k.tile_map, k.pockets, k.trees, k.db, k.nook_miles, k.session.world_seed)
		check(result.get("reason") == "surrounding_blocked" and not k.rocks_dig.tree_chops_today.has(wood.pid) and k.tile_map.placements[wood.pid] == p and k.pockets.to_dict() == before, "blocked player harvest is atomic: " + op, result)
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
	check(k.pockets.count_item(Gather.AXE) == 1 and k.pockets.count_item(Gather.SHOVEL) == 1 and before - House.funds(k) == 1600, "basic axe for wood and basic shovel for rock")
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


func _check_handhelds() -> void:
	var bank := Vector2i(-1, -1)
	for z in range(30, 70):
		for x in range(30, 80):
			if k.tile_map.can_place_footprint(x - 1, z - 1, 3, 3):
				bank = Vector2i(x, z)
				break
		if bank.x >= 0:
			break
	check(bank.x >= 0, "find clear ground for handheld actions")
	if bank.x < 0:
		return
	k.teleport_player_to_cell(bank)
	k.player_controller.motor.facing_xz = Vector2.DOWN
	var gestures := {
		"toy_pinwheel": "pinwheel", "toy_uchiwa_fan": "uchiwa_fan",
		"item_glow_lightstick": "glow_lightstick", "item_spring_lantern_hand": "spring_lantern_hand",
		"item_magic_gift_sack": "gift_sack", "tool_flimsy_net": "swing_net",
		"tool_flimsy_watering_can": "water_can",
	}
	for id in gestures:
		k.pockets.add_item(id, 1)
		k._on_pocket_action("equip", k.pockets.find_first_tool_slot(id), {})
		k._update_context_prompt(bank)
		k.ui_root.interact_requested.emit()
		check(k.player_actor.get_tool_action_kind() == gestures[id] and k.pockets.count_item(id) == 1, id, k._last_context_target)
		_frames(45)
		check(not k.player_actor.is_tool_action_active(), "return to idle " + id)
	k.pockets.add_item("tool_flimsy_shovel", 1)
	k._on_pending_action_arrived({"kind": "shovel_cell", "require_tool": "shovel", "cell": bank + Vector2i.DOWN})
	check(not k.player_actor.is_tool_action_active() and k.player_actor.equipped_prop_id == "watering_can_flimsy", "unequipped shovel does NOT auto-equip on click")
	k._on_pocket_action("equip", k.pockets.find_first_tool_slot("tool_flimsy_shovel"), {})
	k._on_pending_action_arrived({"kind": "shovel_cell", "require_tool": "shovel", "cell": bank + Vector2i.DOWN})
	check(k.player_actor.get_tool_action_kind() == "dig_shovel", "equipped shovel digs on click")
	_frames(35)
	var can_slot := k._find_tool_slot_by_kind("watering_can")
	k._sync_player_handheld_prop(can_slot)
	check(k._temporary_tool_visible and k.player_actor.equipped_prop_id == "watering_can_flimsy", "borrowed tool active before player click")
	k._on_pending_action_arrived({"kind": "shovel_cell", "require_tool": "shovel", "cell": bank + Vector2i.DOWN})
	check(not k._temporary_tool_visible and k.player_actor.equipped_prop_id == "shovel_flimsy" and k.player_actor.get_tool_action_kind() == "dig_shovel", "equipped tool click clears temporary borrowed tool")
	_frames(35)
	var pcell := bank + Vector2i.RIGHT
	k.tile_map.add_placement({"id": "test_planter", "kind": "furniture", "item_id": "furn_garden_planter_box", "cx": pcell.x, "cz": pcell.y, "w": 1, "h": 1, "meta": {"planted": {"item_id": "flower_cosmos_red", "meta": {"stage": 3}}}})
	var pw_un := k.planter_water_op("test_planter")
	check(not bool(pw_un.get("ok", true)) and String(pw_un.get("reason", "")) == "need_watering_can", "planter water rejects when not holding watering can", pw_un)
	k._on_pocket_action("equip", can_slot, {})
	var pw := k.planter_water_op("test_planter")
	check(bool(pw.get("ok", false)) and k.player_actor.get_tool_action_kind() == "water_can" and k.player_actor.equipped_prop_id == "watering_can_flimsy", "planter water pours when holding watering can", pw)
	_frames(45)
	k.pockets.add_item("tool_vault_pole", 1)
	k._on_pocket_action("equip", k.pockets.find_first_tool_slot("tool_vault_pole"), {})
	var vault := {}
	for z in range(8, k.tile_map.HEIGHT - 8):
		for x in range(8, k.tile_map.WIDTH - 8):
			var takeoff := Vector2i(x, z)
			vault = IsleRocksAndDig.try_vault_river(takeoff, Vector2i.RIGHT, k.tile_map, k.pockets, k.db, true)
			if vault.ok:
				k.teleport_player_to_cell(takeoff)
				break
		if vault.ok:
			break
	check(vault.ok, "find a legal river crossing")
	if vault.ok:
		k._on_pending_action_arrived({"kind": "vault_river", "require_tool": "vault_pole", "target_cell": vault.target_cell})
		check(k.player_actor.get_tool_action_kind() == "vault_river" and k.player_actor._tool_action_delta_world.length() > 1.0, "vault river animates parabolic travel")
		_frames(40)
		check(k.get_player_cell() == vault.target_cell, "vault lands on opposite bank")
	k._on_pocket_action("equip", k.pockets.find_first_tool_slot("toy_pinwheel"), {})
	var mgr_actor: Node3D = k.world_props._npc_actors.get("starter_uchi", null)
	check(mgr_actor != null, "starter_uchi npc actor present for holiday handheld priority check")
	if mgr_actor != null:
		var mcell := k.tile_map.world_to_cell(mgr_actor.current_anchor_pos.x, mgr_actor.current_anchor_pos.z)
		k.teleport_player_to_cell(mcell)
		k._update_context_prompt(mcell)
		check(String(k._last_context_target.get("kind", "")) in ["npc", "partner_chat"] and String(k._last_context_target.get("npc_id", "")) == "starter_uchi", "nearby npc keeps priority over holiday handheld", k._last_context_target)
	else:
		check(false, "skipped nearby npc priority assertion because starter_uchi actor was null")
	k.teleport_player_to_cell(bank)
	k.pockets.add_item("tool_star_wand", 1)
	k.tool_ring.bind_ring_slot(0, "tool_star_wand", k.db)
	k._on_tool_ring_chosen(0)
	check(k.player_actor.get_tool_action_kind() == "star_wand", "wand from tool ring")
	_frames(45)
	k._on_wardrobe_apply({"hat": ""}, {})
	check(k.player_actor.get_tool_action_kind() == "star_wand", "wand after wardrobe confirmation")
	k.ui_root.close_all_modals()
