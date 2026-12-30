extends "res://tools/isle_household_check.gd"
const Life = preload("res://scripts/isle/social/isle_daily_life.gd")
const House = preload("res://scripts/isle/agents/isle_housekeeping.gd")
var path := ""
var now := 1781488800


func _open() -> void:
	k = Kernel.new()
	root.add_child(k)
	var args := PackedStringArray(["--isle-slot=life", "--isle-seed=20260404", "--isle-sim-utc=%d" % now, "--no-resident-gateway"])
	var res := k.boot(null, args, path)
	check(res.ok, "load", res)
	k.set_process(false)


func _run() -> void:
	path = OS.get_user_data_dir().path_join("life_%d" % Time.get_ticks_usec())
	_open()
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	k._manage_cabin()
	var old := k.villagers.to_dict()
	old.erase("life")
	var restored := Kernel.IsleVillagersScript.new()
	restored.from_dict(old)
	check(restored.life.entries.is_empty() and restored.life.fullness == 75, "existing save gains empty journal")
	var book := Life.new()
	for i in 170:
		book.record(k, "test", "第 %d 条" % i)
	var copy := Life.new()
	check(copy.restore(JSON.parse_string(JSON.stringify(book.to_dict()))) and copy.entries.size() == 160, "bounded history")
	copy.record(k, "test", "下一条")
	check(copy.entries.back().id == 171 and copy.recent("starter_uchi").is_empty(), "same-second unique facts scoped to participant")
	var duplicate := copy.to_dict()
	duplicate.entries.back().id = 170
	check(not Life.new().restore(duplicate), "reject duplicate ids")
	k.wallet.credit_bells(3000)
	var manager := login("starter_uchi", 1)
	var hero := login("clover", 2)
	var gw := k.resident_gateway
	var obs = gw._handle_observe("clover")
	check(obs.isle.journal.is_empty() and obs.isle.body.energy == 90 and not gw._handle_observe("starter_uchi").isle.journal.is_empty(), "separate journals")
	var apple := "fruit_apple"
	var buy := {"item_id": apple, "stock_id": k.villagers.cabin.stock[apple]}
	CabinUi.enter(k)
	check(k.switch_interior_room("right").ok, "go to seed and fruit cabinets")
	check(submit(hero, "buy_display", buy, "apple").ok, "purchase")
	k.exit_interior()
	var slot := -1
	for i in k.pockets.capacity:
		if k.pockets.get_slot(i).get("id") == apple:
			slot = i
	var meal := {"item": k.pockets.get_slot(slot), "slot": slot}
	var before := k.villagers.life.to_dict()
	k.save_store._test_fail_before_rename = true
	var failed_meal := submit(hero, "eat_meal", meal, "failed")
	k.save_store._test_fail_before_rename = false
	check(not failed_meal.ok and k.villagers.life.to_dict() == before and k.pockets.count_item(apple) == 1, "meal rollback restores food, needs and journal")
	check(not submit(manager, "eat_meal", meal, "denied").ok, "manager cannot eat for hero")
	var eaten := submit(hero, "eat_meal", meal, "meal")
	check(eaten.ok and submit(hero, "eat_meal", meal, "meal").get("replayed", false) and k.villagers.life.fullness == 100 and k.pockets.count_item(apple) == 0 and k.stamina.current == 0, "consume once without powering rock breaking", eaten)
	check(gw._handle_observe("clover").isle.journal.size() == 2 and gw._handle_observe("starter_uchi").isle.journal.size() == 1, "no cross-resident facts")
	k.villagers.life.energy = 30
	check(submit(hero, "set_rest", {"mode":"sleep"}, "sleep").ok, "agent sleeps")
	k.hero_life.tick(k, 10)
	check(k.villagers.life.energy > 40 and k.villagers.life.energy < 50 and k.villagers.life.fullness == 100, "sleep restores briskly and gradually")
	k.ui_root.hud.book_btn.pressed.emit()
	check(k.ui_root.daily_book.visible and k.ui_root.daily_book.nap.display_label == "唤醒", "wake control in book")
	k.ui_root.daily_book.nap.pressed.emit()
	check(k.villagers.life.mode == "awake" and k.villagers.life.energy < 50, "player wakes without filling energy")
	k.hero_life.tick(k, 46)
	check(not k.hero_life.walking and k.villagers.life.mode == "awake", "no local action under lease")
	k.villagers.life.energy = 20
	check(k.hero_life.request_rest(k, "sleep").ok, "sleep before shutdown")
	var satiety := k.villagers.life.fullness
	var balance := k.wallet.pocket_bells
	var count := k.villagers.life.serial
	k.queue_free()
	await process_frame
	now += 20
	_open()
	check(k.villagers.life.mode == "sleep" and is_equal_approx(k.villagers.life.energy, 50) and is_equal_approx(k.villagers.life.fullness, satiety) and k.villagers.life.serial == count and k.wallet.pocket_bells == balance, "partial offline sleep restores briskly")
	k.queue_free()
	await process_frame
	now += 86400
	_open()
	check(k.villagers.life.mode == "awake" and k.villagers.life.energy == 100 and is_equal_approx(k.villagers.life.fullness, satiety) and k.villagers.life.serial == count + 1, "wake at cap, no offline work")
	k.queue_free()
	await process_frame
	now += 86400
	_open()
	check(k.villagers.life.serial == count + 1 and is_equal_approx(k.villagers.life.fullness, satiety), "awake offline unchanged")
	k.villagers.life.fullness = 18
	k.pockets.add_item("fruit_peach", 1, -1, "", {"locked": true})
	var funds := k.wallet.pocket_bells
	k.hero_life.tick(k, 46)
	check(k.pockets.count_item("fruit_peach") == 1 and k.villagers.life.fullness > 36 and k.wallet.pocket_bells == funds - 400, "locked food kept and basic fruit bought and eaten")
	_check_fishing()
	k.queue_free()
	await process_frame
	path += "_day"
	_open()
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	k._manage_cabin()
	await _check_day()
	await _check_housekeeping()
	k.queue_free()
	await process_frame
	path += "_idle"
	_open()
	_check_idle_tent()
	k.queue_free()
	await process_frame
	print("[SUMMARY] daily life passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _check_idle_tent() -> void:
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	_pitch_near_spawn()
	k.pockets.add_item("fish_crucian_carp", 1, -1, "normal", {"length_mm": 162})
	k.pockets.add_item("fish_dorado", 1, -1, "normal", {"length_mm": 906})
	var plan := House.sorting_plan(k)
	check(plan.sell.size() == 1 and k.pockets.get_slot(plan.sell[0]).id == "fish_crucian_carp", "keep valuable first catch when short of cash")
	k.pockets.add_item("fish_crucian_carp", 1, -1, "normal", {"length_mm": 250})
	var sold := k.session.commit_op("clover", "tidy", func(): return House.tidy(k))
	var sale: Dictionary = k.villagers.life.entries.back().details
	check(sold.ok and sale.get("items") == [{"item_id": "fish_crucian_carp", "price": House.funds(k)}], "sale details match wallet")
	check(k.pockets.slots.any(func(item): return item.get("meta", {}).get("length_mm") == 250) and k.pockets.count_item("fish_crucian_carp") == 1, "keep higher quoted duplicate")
	for id in ["fish_black_bass", "fish_sea_bass"]:
		k.pockets.add_item(id, 1)
	while k.pockets.count_free_slots() > 3:
		if not k.pockets.add_item("furn_wooden_chair", 1).ok:
			break
	plan = House.sorting_plan(k)
	check(plan.sell.size() == 2 and plan.sell.all(func(i): return k.pockets.get_slot(i).id != "fish_dorado"), "tent sells cheaper singles when space is tight")
	k.pockets.add_item("fruit_apple", 1)
	check(k.enter_player_home().ok, "idle at home")
	k.villagers.life.fullness = 20
	k.ui_root.hud.book_btn.pressed.emit()
	k.hero_life.tick(k, 46)
	check(k.pockets.count_item("fruit_apple") == 1, "player menu takes priority")
	k.ui_root.daily_book.hide()
	k.hero_life.tick(k, 46)
	check(k.pockets.count_item("fruit_apple") == 0 and k.villagers.life.fullness > Life.HUNGRY and k.interior_stage.is_active, "eat at home without going outside")
	k.villagers.life.energy = 10
	k.hero_life.tick(k, 46)
	check(k.villagers.life.mode == "rest" and k.villagers.life.home_rest, "rest in an idle tent without a placed bed")


func _check_fishing() -> void:
	var spot := Vector2i(-1, -1)
	var shore := Vector2i(-1, -1)
	var spawn_c := k.get_player_cell()
	for z in range(52, k.tile_map.HEIGHT):
		for x in range(8, k.tile_map.WIDTH - 8):
			if Fishing.detect_water_habitat(k.tile_map, Vector2i(x, z)) != "pond":
				continue
			for d: Vector2i in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1)]:
				var cand := Vector2i(x, z) + d
				if k.tile_nav.is_walkable(cand.x, cand.y) and k.tile_nav.are_cells_connected(spawn_c, cand, false, false):
					spot = Vector2i(x, z)
					shore = cand
					break
			if shore.x >= 0:
				break
		if shore.x >= 0:
			break
	check(shore.x >= 0, "fishable lake bank")
	if shore.x < 0:
		return
	k.teleport_player_to_cell(shore)
	k.fishing.reset_runtime()
	k.pockets.add_item("tool_flimsy_rod", 1)
	k._on_pocket_action("equip", k.pockets.find_first_tool_slot("tool_flimsy_rod"), {})
	k._on_pending_action_arrived({"kind": "cast_rod", "require_tool": "rod", "water_cell": spot})
	check(k.player_actor.get_fishing_motion_phase() == "casting", "player casts")
	k._update_context_prompt(shore)
	k.ui_root.interact_requested.emit()
	check(k.fishing.cast_state == "idle" and k.player_actor.get_fishing_motion_phase().is_empty(), "empty reel resets rod")
	k.pockets.equip_slot(-1)
	k._sync_player_handheld_prop()
	var fish := k.fishing.spawn_shadow_at(spot, k.tile_map, k.db, "north", 6, 10, false, k.session.world_seed)
	check(not fish.is_empty(), "lake fish exists")
	var goal := {"destination": "fishing_spot"}
	var at_fish := k.hero_life.Navigation.destination(k, goal, {"ok":true, "mode":"none"})
	check(at_fish.get("shadow", false) and at_fish.get("water") == [spot.x, spot.y] and at_fish.get("cell") == shore, "route to a visible fish", at_fish)
	k.hero_life.start_cast(k, spot, true)
	check(k.hero_life.angling and k.player_actor.get_fishing_motion_phase() == "casting", "actual cast")
	k.hero_life.interrupt(k, true)
	check(k.fishing.cast_state == "idle" and not k.hero_life.angling and not k.pockets.count_item(fish.fish_id), "interrupted cast creates no catch")
	check(k.player_actor.get_fishing_motion_phase().is_empty(), "release rod on interrupt")
	k.hero_life.player_hold = 0
	var hero := login("clover", 9)
	var cast := submit(hero, "cast_line", {"cx": spot.x, "cz": spot.y}, "fish")
	check(cast.ok and cast.has("action_id"), "agent casts", cast)
	for i in 800:
		k.fishing.tick_cast(0.04, k.tile_map, k.session.world_seed)
		k.hero_life.tick(k, 0.04)
		if not k.hero_life.angling:
			break
	check(k.pockets.count_item(fish.fish_id) == 1 and k.villagers.life.entries.back().kind == "fish", "real bite, reel, pocket and journal", k.fishing.cast_state)
	check(k.player_actor.get_fishing_motion_phase() == "landed", "resident landing survives posture cleanup")
	var outcome: Dictionary = k.hero_life.status().recent.front()
	check(outcome.action_id == cast.action_id and outcome.get("catch", {}).get("id") == fish.fish_id, "waitable catch")
	k.fishing.reset_runtime()
	var at_bank := k.hero_life.Navigation.destination(k, goal, {"ok":true, "mode":"none"})
	check(at_bank.ok and not at_bank.shadow and k.hero_life.fishing_spots(k).is_empty(), "empty bank never promises a fish", at_bank)
	var missed := submit(hero, "cast_line", {"cx": spot.x, "cz": spot.y}, "no_fish")
	k.hero_life.tick(k, 26.0)
	check(missed.ok and k.hero_life.outcomes.front().get("reason") == "no_bite", "explicit empty cast")
	k.resident_gateway.revoke_resident("clover")


func _check_day() -> void:
	var base := k.get_player_cell()
	var site := _pitch_near_spawn()
	var cot := false
	for i in k.pockets.capacity:
		if k.pockets.get_slot(i).get("id") == "camp_cot":
			cot = k.home.place_furniture_in_room("main", i, 3, 3, k.pockets, k.db).ok
			break
	check(cot, "furnish tent with starter bed")
	var planted := {}
	for z in range(site.y + 3, site.y - 6, -1):
		for x in range(site.x + 3, site.x + 10):
			planted = k.farming.plant_crop_at("start_tomato", Vector2i(x, z), k.tile_map, k.db, k.session.world_seed, k.clock.get_current_day_key())
			if planted.ok:
				break
		if planted.ok:
			break
	if planted.ok:
		var crop: Dictionary = k.tile_map.placements[planted.placement_id].duplicate(true)
		crop.meta.stage = 3
		crop.meta.yield_count = 3
		crop.meta.auto_plot = true
		k.tile_map.update_placement(crop.id, crop)
	await physics_frame
	await physics_frame
	var home := false
	var on_cot := false
	var left := false
	var actions := {}
	# Start before a meal and a rest so the short fixture covers both with the day-long pacing.
	k.villagers.life.fullness = 38
	k.villagers.life.energy = 30
	var first_doc := k.villagers.document("clover")
	for s in 1800:
		k.clock.sim_now_utc_override += 1
		if k.player_actor.get_state_name() in ["hopping_to_seat", "hopping_to_stand"]:
			k.player_actor._process(1.0)
		k.hero_life.tick(k, 1.0)
		if k.hero_life.walking or k.hero_life.angling:
			for frame in 60:
				k.player_controller._process(1.0 / 60)
				if k.hero_life.angling:
					k.fishing.tick_cast(1.0 / 60, k.tile_map, k.session.world_seed)
		if k.interior_stage.is_active:
			home = true
			on_cot = on_cot or (k._indoor_seated and k.villagers.life.mode == "rest")
		elif home:
			left = true
		if s % 45 == 0:
			k.fishing.refresh_nearby_shadows(k.get_player_cell(), k.tile_map, k.db, "north", 6, 10, false, k.session.world_seed)
	for entry in k.villagers.life.entries:
		actions[entry.kind] = actions.get(entry.kind, 0) + 1
	print("DAY ",actions," ",k.villagers.life.body(), " ",site," ",base)
	check(planted.ok and k.pockets.count_item("crop_tomato") >= 1, "mature crop harvested")
	check(actions.has("eat") and actions.has("harvest") and k.villagers.life.entries.any(func(e): return e.details.get("earned", 0) > 0 and e.details.sold + e.details.kept == e.details.qty) and k.wallet.pocket_bells > 0, "half hour of activity from empty wallet")
	check(on_cot, "rest on the bed")
	check(home and left and actions.has("rest") and actions.has("awake"), "go home, rest, go back outside")
	check(k.villagers.document("clover") == first_doc, "no generated subjective changes")


func _check_housekeeping() -> void:
	var house := k.home.request_house_upgrade(k.onboarding, true, k.tile_map)
	check(house.ok, "unlock real home storage", house)
	var routine := k.hero_life.routine
	check(routine.preference({"hobbies": ["阅读"]}, "read") > 0 and routine.preference({"hobbies": ["音乐"]}, "read") == 0 and routine.preference(null, "read") == 0, "explicit preferences only")
	k.diy.unlock_chef_recipes(k.db)
	k.pockets.add_item("crop_potato", 1)
	k.pockets.add_item("crop_potato", 1, -1, "", {"gift_from": "starter_uchi"})
	check(House.recipe(k).is_empty(), "gift excluded from ingredients")
	k.pockets.add_item("crop_potato", 1)
	var cooked := k.session.commit_op("clover", "test_cook", func(): return House.cook(k, House.recipe(k)))
	check(cooked.ok and k.pockets.count_item("dish_baked_potato") == 1 and k.pockets.count_item("crop_potato") == 1 and k.pockets.slots.any(func(item): return item.get("meta", {}).has("gift_from")), "real ingredients consumed around protected slot", cooked)
	var fish: String = k.db.fish[0].id
	for meta in [{"locked": true}, {"gift_from": "starter_uchi"}, {"keepsake": true}, {"is_rare_variant": true}]:
		k.pockets.add_item(fish, 1, -1, "normal", meta)
	k.pockets.add_item(fish, 1, -1, "normal", {"length_mm": 125})
	k.pockets.add_item(fish, 1, -1, "normal", {"length_mm": 137})
	for i in 3:
		k.pockets.add_item(k.db.fish[i + 1].id, 1, -1, "normal", {"length_mm": 150 + i})
	while k.pockets.count_free_slots() > 0:
		if not k.pockets.add_item("furn_wooden_chair", 1).ok:
			break
	var snap := k.pockets.to_dict().duplicate(true)
	var funds := House.funds(k)
	var serial := k.villagers.life.serial
	check(k.pockets.count_free_slots() == 0 and House.sorting_plan(k).store.size() == 4, "full pockets with ordinary and protected fish")
	check(not House.tidy(k).ok and k.pockets.to_dict() == snap, "no remote storage")
	k.enter_player_home()
	k.save_store._test_fail_before_rename = true
	var failed_move := k.session.commit_op("clover", "reject_tidy", func(): return House.tidy(k))
	k.save_store._test_fail_before_rename = false
	check(not failed_move.ok and k.pockets.to_dict() == snap and k.home.storage_items.is_empty() and House.funds(k) == funds and k.villagers.life.serial == serial, "failed sale and deposit roll back together", failed_move)
	k.exit_interior()
	await physics_frame
	k.hero_life.tick(k, 46.0)
	for i in 1800:
		if not k.player_controller.is_moving():
			break
		k.player_controller._process(1.0 / 60)
	check(k.interior_stage.is_active and k.hero_life.activity == "tidy" and k.pockets.count_free_slots() == 5 and House.funds(k) > funds, "walk home, sell one catch and store four", [k.get_player_cell(), k.hero_life.activity, House.sorting_plan(k)])
	check(k.pockets.count_item(fish) == 4 and k.home.storage_items.size() == 4 and k.home.storage_items[0].meta.length_mm == 125, "protected specimens stay in pocket, stored specimen retains size")
	# Storage metadata comes back from the save as JSON numbers.
	var held: Array = JSON.parse_string(JSON.stringify(k.home.storage_items))
	k.hero_life.tick(k, 7.0)
	k.hero_life.tick(k, 1.0)
	check(not k.interior_stage.is_active, "leave after tidying")
	k.queue_free()
	await process_frame
	_open()
	check(k.home.storage_items == held and k.pockets.count_item(fish) == 4, "storage and protected catches survive reload", [held, k.home.storage_items, k.pockets.count_item(fish)])
