extends "res://tools/isle_multi_resident_phase3_check.gd"

const PARTNER := "starter_uchi"

func _advance(seconds: float) -> void:
	for i in int(seconds * 30):
		k._resident_team.tick(k, 1.0 / 30.0)
		_step_all_movers(1)


func _orchard(actor: String = "clover") -> void:
	for p in k.tile_map.placements.values():
		if p.kind != "fruit_tree" or int(p.get("fruit_count", 3)) < 3 or int(p.get("growth_stage", 4)) < 4:
			continue
		var spots := k.trees.find_free_drop_cells(p.cx, p.cz, 3)
		if spots.size() != 3 or spots[0].distance_squared_to(spots[2]) > 8:
			continue
		var pk := k.get_resident_pockets(k.resident_helper_cid())
		var fruit := String(p.get("fruit_id", k.trees.native_fruit))
		var n := pk.count_item(fruit)
		_set_actor_cell(actor, spots[0])
		_set_actor_cell(k.resident_helper_cid(), spots[2])
		if actor == "clover":
			k._last_context_target = {"kind": "tree", "cell": Vector2i(p.cx, p.cz)}
			k._execute_context_target_action(k._last_context_target)
		else:
			var hit := {"ok": true, "cell": Vector2i(p.cx, p.cz), "pos": k.tile_map.cell_center_world(p.cx, p.cz)}
			var actions := k._resolve_partner_world_actions(hit, actor)
			if actions.is_empty() or actions[0].kind != "shake_fruit":
				continue
			var act := actions[0]
			check(k.command_resident_walk(actor, act.stand_pos, false, "player", act).ok, "non-hero targets a ripe tree")
			_drain_all_movers()
		check(k._resident_team._drops.size() == 3, "shaking a real fruit tree offers exactly the new drops")
		_advance(5.0)
		check(pk.count_item(fruit) == n + 3, "helper collected the three fruits", [spots, pk.count_item(fruit) - n])
		return
	check(false, "missing orchard fixture")


func _run() -> void:
	base_dir = OS.get_user_data_dir().path_join("team_%d" % Time.get_ticks_usec())
	await _setup_active_dual_homestead("team", base_dir)
	var made := k.create_resident("小满", _sample_recipe(301), "classic", "home_clover")
	var third := String(made.char_id)
	check(not k.request_resident_help(PARTNER).ok, "default click target is not explicit control")
	check(k.take_player_control("clover").ok and not k.request_resident_help("clover").ok, "no self pairing")
	var agent := login(PARTNER, 802)
	check(k.request_resident_help(PARTNER).ok and k.resident_helper_cid() == PARTNER, "invite")
	var g := k.resident_gateway
	check(g._execute_method(agent, "self.observe", {}).ok, "helper Agent still observes")
	var blocked := submit(agent, "walk", {"cx": 43, "cz": 51}, "interrupt")
	check(not blocked.ok and blocked.reason == "preempted_by_player", "Agent cannot override player's request", blocked)
	k.end_resident_help()
	check(k.autonomy.get_owner(PARTNER) == "agent", "existing lease resumes")
	check(g._execute_method(agent, "session.release", {"lease_id": agent.lease_id}).ok, "Agent released")
	check(k.request_resident_help(PARTNER).ok, "repeat after release")
	check(k.resident_gateway._has_player_priority(PARTNER) and not k.has_explicit_player_control(PARTNER), "help is not direct control")
	check(k.request_resident_help(PARTNER).ok and not k.request_resident_help("unknown").ok and k.resident_helper_cid() == PARTNER, "retries and invalid changes")
	var cells := _find_free_ground_cells_near(k.get_player_cell(), 80)
	var start := cells[0]
	var far := cells[-1]
	_set_actor_cell("clover", start)
	_set_actor_cell(PARTNER, far)
	var other := k.get_resident_actor(PARTNER)
	var origin := other.current_anchor_pos
	_advance(0.1)
	check(k.is_resident_moving(PARTNER) and other.current_anchor_pos.distance_to(origin) < 1.0, "route starts without teleport")
	_advance(6.0)
	check(other.current_anchor_pos.distance_to(k.player_actor.current_anchor_pos) <= 4.6, "follows to working distance")
	var pk := k.get_resident_pockets(PARTNER)
	var before := pk.count_item("wood_soft")
	var ground := _spawn_ground(cells[1], "wood_soft")
	var untouched := _spawn_ground(cells[2], "wood_soft")
	k._resident_team.on_drops(k, {"drop_cell":cells[1], "wood_id":"wood_soft"})
	_advance(5.0)
	check(pk.count_item("wood_soft") == before + 1 and not k.tile_map.placements.has(ground.id) and k.tile_map.placements.has(untouched.id), "only the newly dropped material reaches the helper")
	_set_actor_cell(PARTNER, far)
	var protected := _spawn_ground(cells[4], "wood_soft")
	k._resident_team.on_drops(k, {"drop_cell":cells[4], "wood_id":"wood_soft"})
	var locked := protected.duplicate(true)
	locked.meta = {"locked": true}
	k.tile_map.update_placement(protected.id, locked)
	_advance(6.0)
	check(pk.count_item("wood_soft") == before + 1 and k.tile_map.placements.has(protected.id), "recheck lock before taking queued material")
	_set_actor_cell(PARTNER, far)
	var stale := _spawn_ground(cells[3], "wood_soft")
	k._resident_team.on_drops(k, {"drop_cell":cells[3], "wood_id":"wood_soft"})
	_advance(0.6)
	check(k.is_resident_moving(PARTNER), "delivery in flight")
	check(k.execute_resident_pickup("clover", cells[3], stale.id, "", {}, false).ok, "player takes it first")
	var repl := _spawn_ground(cells[3], "wood_soft")
	_advance(6.0)
	check(pk.count_item("wood_soft") == before + 1 and k.tile_map.placements.has(repl.id), "stale delivery never grabs a replacement")
	_set_actor_cell(PARTNER, far)
	k._resident_team.on_drops(k, {"drop_cell":cells[3], "wood_id":"wood_soft"})
	_advance(0.6)
	k.autonomy.claim(PARTNER, "agent", "test")
	check(k.request_resident_help(third).ok and k.autonomy.get_owner(PARTNER) == "agent", "old helper returns to waiting Agent")
	k.autonomy.release(PARTNER, "agent", -1, 10, 0, 101, k.tile_map, "test")
	_advance(3.0)
	check(k.tile_map.placements.has(repl.id), "cancelled route cannot pick up")
	k.take_player_control(third)
	check(k.resident_helper_cid() == "clover" and not k.autonomy.has_player_hold(third, "resident_help") and k.autonomy.has_player_hold("clover", "resident_help"), "switching directly to paired helper seamlessly hands over leader without disbanding")
	k.take_player_control(PARTNER)
	check(k.resident_helper_cid().is_empty() and not k.autonomy.has_player_hold("clover", "resident_help"), "switching to a third resident outside the pair disbands")
	k.take_player_control(third)
	_set_actor_cell(third, start)
	_set_actor_cell("clover", far)
	check(k.request_resident_help("clover").ok, "another resident can lead")
	var outside := _find_free_ground_cells_near(start, 3)
	for c in outside:
		k.trees.spawn_ground_item(c.x, c.y, "weed_clump", 1, "weed")
	var weed_count := k.pockets.count_item("weed_clump")
	check(k.execute_resident_pickup(third, outside[0]).ok, "leader picks a weed")
	_advance(8.0)
	check(k.pockets.count_item("weed_clump") == weed_count + 1, "helper picks just one matching weed")
	_orchard(third)
	k.release_player_control()
	check(k.resident_helper_cid().is_empty() and k.autonomy.get_owner("clover") == "autonomy", "release returns both to daily life")
	k.take_player_control("clover")
	check(k.request_resident_help(PARTNER).ok, "can form a new pair")
	_orchard()
	k.mystery_tour.is_active = true
	check(k.resident_helper_cid().is_empty(), "no access during travel")
	k._resident_team.tick(k, 0.01)
	k.mystery_tour.is_active = false
	check(k.resident_helper_cid().is_empty() and not k.autonomy.has_player_hold(PARTNER), "travel disbands")
	k.autonomy.place_partner_in_cabin(PARTNER, k.villagers, k.tile_map, k.world_props)
	check(k.autonomy.is_partner_in_cabin(PARTNER) and k.request_resident_help(PARTNER).ok, "invite from cabin")
	_advance(0.1)
	check(not k.autonomy.is_partner_in_cabin(PARTNER) and k.get_resident_actor(PARTNER).visible, "leaves from the cabin porch")
	check(k.enter_player_home().ok, "enter home")
	_advance(0.3)
	check(k.resident_helper_cid() == PARTNER and not k.is_resident_moving(PARTNER), "indoor crafting keeps material access, stops outdoor route")
	k.exit_interior()
	k.get_resident_body(PARTNER).mode = "sleep"
	_advance(0.1)
	check(k.resident_helper_cid().is_empty() and not k.request_resident_help(PARTNER).ok, "rest takes precedence")
	k.get_resident_body(PARTNER).mode = "awake"
	check(k.request_resident_help(PARTNER).ok, "pair before shutdown")
	await _close_k()
	var reopened := _open_p3("team", base_dir)
	check(reopened.ok and k.resident_helper_cid().is_empty() and not k.autonomy.has_player_hold(PARTNER), "temporary help never persists")
	await _close_k()
	print("[SUMMARY] resident_team passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)
