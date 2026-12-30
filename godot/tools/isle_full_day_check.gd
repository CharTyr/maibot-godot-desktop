extends "res://tools/isle_household_check.gd"
## Deterministic full-day integration. Accelerate waits, keep the real movement,
## bites, transaction validation, inventories, daily rollover and ownership.
const House = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const Routine = preload("res://scripts/isle/agents/isle_routine.gd")
var counts := {}
var balances := {"earned": 0, "spent": 0}
var last_seen := 0
var min_free := 40
var longest_fast := 0
var longest_full := 0
var leisure_seconds := 0
var sleep_seconds := 0
var rest_seconds := 0
var tent := false
var week := false
var plans: Array[int] = []
var peak := 0


func _place(id: String, x: int, z: int) -> void:
	if k.pockets.count_item(id) == 0:
		k.pockets.add_item(id, 1)
	for i in k.pockets.capacity:
		if k.pockets.get_slot(i).get("id") == id:
			var res := k.home.place_furniture_in_room("main", i, x, z, k.pockets, k.db)
			check(res.ok, "place " + id, res)
			return
	check(false, "missing " + id)


func _run() -> void:
	week = "--week" in OS.get_cmdline_user_args()
	var days := 7 if week else 1
	tent = week or "--tent" in OS.get_cmdline_user_args()
	k = Kernel.new()
	root.add_child(k)
	var args := PackedStringArray(["--volatile-world", "--isle-seed=20260404", "--isle-sim-utc=1781488800", "--no-resident-gateway"])
	check(k.boot(null, args, OS.get_user_data_dir()).ok and k.session.volatile_mode, "isolated day")
	k.set_process(false)
	k.player_controller.set_process(false)
	k.ui_root.onboarding_ui.chosen_lake = "--island" not in OS.get_cmdline_user_args()
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	_pitch_near_spawn()
	k._manage_cabin()
	if not tent:
		if k.villagers.cabin_pending:
			k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		check(k.home.request_house_upgrade(k.onboarding, true, k.tile_map).ok, "house")
		_place("furn_plush_sofa", 2, 2)
		_place("furn_kitchen_stove", 6, 2)
		k.diy.unlock_chef_recipes(k.db)
		k.pockets.add_item("crop_potato", 2)
		k.pockets.add_item("start_tomato", 1)
		k.pockets.add_item("crop_potato", 1, -1, "", {"locked": true})
	if not week:
		_place("camp_cot", 3, 4)
	check(k.session.validate_all_modules().is_empty(), "valid starting world", k.session.validate_all_modules())
	await physics_frame
	await physics_frame
	var doc := k.villagers.document("clover")
	var day := k.clock.high_water_day_key
	var start := House.funds(k)
	var fasting := 0
	var full := 0
	var life := k.hero_life
	var begin := Time.get_ticks_msec()
	if week:
		check(start == 0 and k.home.stage == 0 and not k.resident_gateway.is_resident_ai_online("clover"), "unassisted start in tent")
	for s in 86400 * days:
		k.clock.sim_now_utc_override += 1
		if k.player_actor.get_state_name() in ["hopping_to_seat", "hopping_to_stand"]:
			k.player_actor._process(1.0)
		if k.clock.get_current_day_key() > k.clock.high_water_day_key:
			check(k.check_and_apply_day_rollover().ok, "new day")
		if s % 45 == 0:
			k._manage_cabin()
			if not k.interior_stage.is_active:
				var dt := k.clock.get_datetime()
				k.fishing.refresh_nearby_shadows(k.get_player_cell(), k.tile_map, k.db, "north", dt.month, dt.hour, k.is_currently_raining(), k.session.world_seed)
		var quiet_before := life.routine.quiet
		if life.walking or life.angling:
			for frame in 60:
				life.tick(k, 1.0 / 60)
				if life.walking:
					k.player_controller._process(1.0 / 60)
				if life.angling:
					k.fishing.tick_cast(1.0 / 60, k.tile_map, k.session.world_seed)
		else:
			life.tick(k, 1.0)
		if life.routine.quiet > quiet_before and life.routine.quiet <= 720.0:
			plans.append(s)
			await physics_frame
			print("PLAN ",s, " ", life.routine.last_choice, " ", k.get_player_cell())
			var in_hour := plans.filter(func(t): return t > s - 3600)
			peak = maxi(peak, in_hour.size())
		_tally()
		if life.activity in ["sit", "read", "stroll", "view", "shop"]:
			leisure_seconds += 1
		if k.villagers.life.mode == "sleep":
			sleep_seconds += 1
		if k.villagers.life.mode == "rest":
			rest_seconds += 1
		var free := k.pockets.count_free_slots()
		min_free = mini(free, min_free)
		full = full + 1 if free == 0 else 0
		fasting = fasting + 1 if k.villagers.life.fullness <= 0 else 0
		longest_full = maxi(longest_full, full)
		longest_fast = maxi(longest_fast, fasting)
		if s % 3600 == 3599:
			print("HOUR ", (s + 1) / 3600, " wallet ", House.funds(k), " free ", free, " stored ", k.home.get_storage_used_count(), " food ", House.food_count(k), " hunger ", int(k.villagers.life.fullness), " energy ", int(k.villagers.life.energy), " state ",k.villagers.life.mode, " place ", (k.interior_stage.site_id if k.interior_stage.is_active else "outdoor"), " elapsed ", (Time.get_ticks_msec()-begin)/1000)
	print("PLANS ", plans.size(), " peak_per_hour ", peak)
	check(peak > 0 and peak <= 10 and plans.size() <= 160 * days, "optional activities respect six-minute minimum and eight-hour night")
	print("TOTAL ", counts, " ", balances, " min_free ", min_free, " full_s ", longest_full, " empty_stomach_s ", longest_fast, " leisure_s ", leisure_seconds, " sleep_s ", sleep_seconds, " rest_s ", rest_seconds)
	check(day + days == k.clock.high_water_day_key, "all rollovers")
	check(k.villagers.document("clover") == doc, "profile unchanged")
	check(start + balances.earned - balances.spent == House.funds(k), "all money accounted for")
	check(longest_full < 300 and longest_fast < 300, "no prolonged blockage")
	check(sleep_seconds > 0 and leisure_seconds > 3600 and counts.has("fish") and counts.has("eat"), "work, food, leisure and sleep")
	if not tent:
		check(counts.has("cook") or counts.has("cooking"), "cooked at stove")
		check(counts.has("read") and counts.has("shop") and counts.has("plant"), "read, browse, plant")
		check(k.pockets.slots.any(func(item): return item.get("id") == "crop_potato" and item.get("meta", {}).get("locked",false)), "locked potato intact")
	if week:
		check(counts.get("sleep", 0) >= days and counts.get("eat", 0) >= days, "sustained meals and sleep")
		check(counts.has("water") and counts.has("plant") and counts.has("sell"), "garden and catch sales")
		check(balances.earned > balances.spent and balances.spent > 0, "income covers supplies")
		check(k.home.stage == 0 and not k.home.renovation.has_active_project() and k.home.loan_balance == 0, "no automatic construction or loan")
	check(k.session.validate_all_modules().is_empty(), "valid after %d days" % days)
	k.queue_free()
	await process_frame
	print("[SUMMARY] full day passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _tally() -> void:
	var life := k.villagers.life
	if last_seen == life.serial:
		return
	for i in range(life.entries.size() - 1, -1, -1):
		var fact: Dictionary = life.entries[i]
		if fact.id <= last_seen:
			break
		print("FACT ", fact.stamp, " ", fact.summary)
		if week and fact.details.get("cost", 0) > 0:
			var id: String = fact.details.item_id
			if id in [Routine.Gathering.AXE, Routine.Gathering.SHOVEL]:
				var task := "hit_rock" if id == Routine.Gathering.SHOVEL else "chop_tree"
				var use: Dictionary = life.entries[i + 1] if i + 1 < life.entries.size() else {}
				check(use.get("kind") == task and use.time == fact.time and use.details.get("tool") == id
					and House.funds(k) >= House.CASH_BUFFER, "needed tool used immediately with reserve intact: " + id, use)
			else:
				check(id in ["tool_flimsy_rod", "tool_flimsy_watering_can"] or id.begins_with("start_") or id in House.Cabin.FRUITS, "essential purchase " + id)
		counts[fact.kind] = counts.get(fact.kind, 0) + 1
		balances.earned += int(fact.details.get("earned", 0))
		balances.spent += int(fact.details.get("cost", 0))
	last_seen = life.serial
