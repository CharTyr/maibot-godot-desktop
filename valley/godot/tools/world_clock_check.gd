extends SceneTree
## Mai Valley · Wave 1 World Clock, Weather Model, Daily Cycle, & Atomic Save Transaction Self-Check
## Usage:
##   godot --headless --audio-driver Dummy --path valley/godot --script res://tools/world_clock_check.gd

const WorldClock := preload("res://scripts/valley_world_clock.gd")
const WeatherModel := preload("res://scripts/valley_weather_model.gd")
const DailyCycle := preload("res://scripts/valley_daily_cycle.gd")
const WorldSession := preload("res://scripts/valley_world_session.gd")
const WorldStore := preload("res://scripts/valley_world_store.gd")

var checks: int = 0
var failures: int = 0
var test_slot: String = ""


class FailingStore:
	func save_world(_world: Dictionary) -> Dictionary:
		return {"ok": false, "reason": "injected_disk_full"}


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("PASS ", label)
	else:
		failures += 1
		push_error("FAIL " + label)
		print("FAIL ", label)


func _utc_from_local(year: int, month: int, day: int, hour: int, minute: int, second: int, tz_offset_sec: int = 28800) -> int:
	var dt := {
		"year": year,
		"month": month,
		"day": day,
		"hour": hour,
		"minute": minute,
		"second": second,
	}
	return int(Time.get_unix_time_from_datetime_dict(dt)) - tz_offset_sec


func _run() -> void:
	test_slot = "_world_clock_chk_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]

	_test_day_boundary_05_00()
	_test_rollback_freeze_and_recovery()
	_test_offset_cooldown_and_boundary_apply()
	_test_hemisphere_seasons_and_weather_determinism()
	_test_natural_phenomena_windows()
	_test_daily_cycle_and_offline_catchup()
	_test_long_absence_cap()
	_test_v1_compat_backup_epoch_and_atomic_rollback()

	_cleanup_dir_recursive("user://worlds/" + test_slot)
	print("WORLD_CLOCK_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _test_day_boundary_05_00() -> void:
	var clk = WorldClock.new(28800, "north")
	var t_before: int = _utc_from_local(2026, 6, 15, 4, 59, 59, 28800)
	var t_exact: int = _utc_from_local(2026, 6, 15, 5, 0, 0, 28800)

	var init_res: Dictionary = clk.advance_to(t_before)
	var s_before: Dictionary = init_res["snapshot"]
	_check(not bool(init_res["rollback_frozen"]), "initial advance at 04:59:59 is not rollback frozen")
	_check((init_res["crossed_days"] as Array).is_empty(), "initial advance produces 0 crossed days")
	_check(int(s_before["day_serial"]) == 1, "initial day_serial starts at 1")
	_check(int(s_before["second_of_day"]) == 17999, "04:59:59 second_of_day == 17999")
	_check(absf(float(s_before["solar_hour"]) - (17999.0 / 3600.0)) < 0.0001, "04:59:59 solar_hour accurate")
	_check(int(s_before["year"]) == 2026 and int(s_before["month"]) == 6 and int(s_before["day"]) == 15, "calendar date 2026-06-15 accurate")
	_check(String(s_before["weekday_zh"]) == "周一", "2026-06-15 weekday_zh is 周一")

	var day_key_before: int = int(s_before["civil_day_key"])

	var step_res: Dictionary = clk.advance_to(t_exact)
	var s_exact: Dictionary = step_res["snapshot"]
	_check(not bool(step_res["rollback_frozen"]), "05:00:00 transition not rollback frozen")
	_check(int(s_exact["civil_day_key"]) == day_key_before + 1, "civil_day_key increments exactly at 05:00:00")
	_check(int(s_exact["day_serial"]) == 2, "day_serial increments from 1 to 2 at 05:00:00")
	_check((step_res["crossed_days"] as Array).size() == 1, "exact 1 crossed day emitted at 05:00:00")
	_check(int(step_res["offline_elapsed_sec"]) == 1, "offline_elapsed_sec == 1 across 04:59:59->05:00:00")
	_check(absf(float(s_exact["solar_hour"]) - 5.0) < 0.0001, "05:00:00 solar_hour == 5.0")

	# Same day later does not trigger another day crossing
	var t_noon: int = _utc_from_local(2026, 6, 15, 12, 30, 0, 28800)
	var noon_res: Dictionary = clk.advance_to(t_noon)
	_check((noon_res["crossed_days"] as Array).is_empty(), "same-day noon does not cross day boundary")
	_check(int((noon_res["snapshot"] as Dictionary)["day_serial"]) == 2, "day_serial stays 2 on same civil day")
	_check(int(noon_res["offline_elapsed_sec"]) == 27000, "same-day elapsed seconds tracked (7.5h = 27000s)")


func _test_rollback_freeze_and_recovery() -> void:
	var clk = WorldClock.new(28800, "north")
	var t_day1: int = _utc_from_local(2026, 7, 10, 14, 0, 0, 28800)
	var t_day2: int = _utc_from_local(2026, 7, 11, 10, 0, 0, 28800)
	clk.advance_to(t_day1)
	var adv2: Dictionary = clk.advance_to(t_day2)
	_check(int((adv2["snapshot"] as Dictionary)["day_serial"]) == 2, "advanced to day_serial=2 before rollback")

	# System clock rolled back 30 hours to July 10 04:00
	var t_back: int = _utc_from_local(2026, 7, 10, 4, 0, 0, 28800)
	var rb_res: Dictionary = clk.advance_to(t_back)
	var rb_snap: Dictionary = rb_res["snapshot"]
	_check(bool(rb_res["rollback_frozen"]), "system clock rollback sets rollback_frozen=true")
	_check((rb_res["crossed_days"] as Array).is_empty(), "rollback produces zero crossed days")
	_check(int(rb_res["offline_elapsed_sec"]) == 0, "rollback reports offline_elapsed_sec=0")
	_check(int(rb_snap["day_serial"]) == 2, "rollback freezes day_serial without penalty")
	_check(absf(float(rb_snap["solar_hour"]) - 4.0) < 0.001, "display solar_hour still reflects rolled-back now_utc (04:00)")
	_check(int(clk.utc_high_water) == t_day2, "utc_high_water preserved during rollback")

	# Still behind high-water even if moving forward (July 11 08:00 < 10:00)
	var t_mid: int = _utc_from_local(2026, 7, 11, 8, 0, 0, 28800)
	var mid_res: Dictionary = clk.advance_to(t_mid)
	_check(bool(mid_res["rollback_frozen"]), "still rollback_frozen below utc_high_water")
	_check(absf(float((mid_res["snapshot"] as Dictionary)["solar_hour"]) - 8.0) < 0.001, "display time tracks 08:00 while frozen")

	# Cross past high-water on July 11 11:00 -> unfrozen, still same civil day
	var t_recover: int = _utc_from_local(2026, 7, 11, 11, 0, 0, 28800)
	var rec_res: Dictionary = clk.advance_to(t_recover)
	_check(not bool(rec_res["rollback_frozen"]), "unfreezes once now_utc passes utc_high_water")
	_check(int((rec_res["snapshot"] as Dictionary)["day_serial"]) == 2, "no duplicate day increment on same day recovery")

	# Cross July 12 05:00 -> day_serial advances cleanly to 3
	var t_day3: int = _utc_from_local(2026, 7, 12, 5, 0, 0, 28800)
	var adv3: Dictionary = clk.advance_to(t_day3)
	_check(not bool(adv3["rollback_frozen"]), "post-recovery next day not frozen")
	_check(int((adv3["snapshot"] as Dictionary)["day_serial"]) == 3, "day_serial resumes advancing cleanly to 3")


func _test_offset_cooldown_and_boundary_apply() -> void:
	var clk = WorldClock.new(28800, "north")
	var t0: int = _utc_from_local(2026, 8, 1, 10, 0, 0, 28800)
	clk.advance_to(t0)

	# Out-of-range rejected
	var bad_off: Dictionary = clk.schedule_offset(99999, t0)
	_check(not bool(bad_off["ok"]), "out-of-range offset rejected")

	# Schedule +2h (+7200s) offset
	var sch1: Dictionary = clk.schedule_offset(7200, t0)
	_check(bool(sch1["ok"]), "first schedule_offset(+7200) succeeds")
	_check(clk.has_pending_offset and clk.pending_offset_sec == 7200, "pending offset queued without immediate change")
	_check(clk.fixed_offset_sec == 0, "active fixed_offset_sec remains 0 before 05:00 boundary")
	_check(clk.offset_cooldown_until_utc == t0 + WorldClock.OFFSET_COOLDOWN_SEC, "7-day cooldown timestamp recorded")

	# Attempt to reschedule during 7-day cooldown -> rejected
	var sch_cd: Dictionary = clk.schedule_offset(-3600, t0 + 86400)
	_check(not bool(sch_cd["ok"]) and String(sch_cd["reason"]) == "cooldown_active", "reschedule within 7-day cooldown blocked")

	# At 04:59:59 next morning (old offset), pending offset not yet applied
	var t_pre: int = _utc_from_local(2026, 8, 2, 4, 59, 59, 28800)
	clk.advance_to(t_pre)
	_check(clk.fixed_offset_sec == 0 and clk.has_pending_offset, "pending offset waits until 05:00 boundary")

	# At 05:00:00 (old offset), boundary crossed -> pending offset takes effect (+2h -> 07:00 local!)
	var t_bnd: int = _utc_from_local(2026, 8, 2, 5, 0, 0, 28800)
	var bnd_res: Dictionary = clk.advance_to(t_bnd)
	var bnd_snap: Dictionary = bnd_res["snapshot"]
	_check(bool(bnd_res["offset_applied"]), "offset_applied=true at 05:00 boundary")
	_check(clk.fixed_offset_sec == 7200 and not clk.has_pending_offset, "fixed_offset_sec became +7200 at 05:00")
	_check(absf(float(bnd_snap["solar_hour"]) - 7.0) < 0.001, "new solar_hour reflects +2h shift (07:00)")
	_check(int(bnd_snap["day_serial"]) == 2, "day_serial advanced to 2 cleanly with forward offset")

	# After 7-day cooldown expires, scheduling a backward offset (-10800s -> -3h from UTC+8) works
	var t_after_cd: int = t0 + WorldClock.OFFSET_COOLDOWN_SEC + 60
	clk.advance_to(t_after_cd)
	var serial_before_back: int = clk.day_serial
	var sch2: Dictionary = clk.schedule_offset(-10800, t_after_cd)
	_check(bool(sch2["ok"]), "schedule_offset succeeds after 7-day cooldown expires")

	# Export / import round-trip preserves exact clock state
	var exported: Dictionary = clk.export_state()
	var clk2 = WorldClock.new()
	clk2.import_state(exported)
	_check(clk2.export_state() == exported, "WorldClock export_state/import_state exact round-trip")
	_check(clk2.day_serial == serial_before_back, "imported clock retains day_serial")


func _test_hemisphere_seasons_and_weather_determinism() -> void:
	var wm = WeatherModel.new()
	_check(WeatherModel.season_for_month(4, "north") == "spring", "April north == spring")
	_check(WeatherModel.season_for_month(4, "south") == "autumn", "April south == autumn")
	_check(WeatherModel.season_for_month(7, "north") == "summer", "July north == summer")
	_check(WeatherModel.season_for_month(7, "south") == "winter", "July south == winter")
	_check(WeatherModel.season_for_month(10, "north") == "autumn", "October north == autumn")
	_check(WeatherModel.season_for_month(10, "south") == "spring", "October south == spring")
	_check(WeatherModel.season_for_month(1, "north") == "winter", "January north == winter")
	_check(WeatherModel.season_for_month(1, "south") == "summer", "January south == summer")

	# Pure determinism: identical inputs always produce identical output
	var w_a: Dictionary = wm.weather_at(20500, 43200, "north", 777123, 7)
	var w_b: Dictionary = wm.weather_at(20500, 43200, "north", 777123, 7)
	_check(w_a == w_b, "weather_at is 100% deterministic pure function")
	for req_k in ["weather_id", "season", "biome_id", "rain", "wet", "cover", "wind", "phenomenon", "phenomenon_label", "forecast_next_day"]:
		_check(w_a.has(req_k), "weather_at contains required key " + req_k)

	# Verify intraday clear <-> rain transition on a rainy summer day
	var rainy_day_key: int = -1
	var rainy_plan: Dictionary = {}
	for dk in range(20600, 20700):
		var pl: Dictionary = wm.get_day_plan(dk, "north", 99123, 7)
		if bool(pl["is_rain"]):
			rainy_day_key = dk
			rainy_plan = pl
			break
	_check(rainy_day_key > 0, "found deterministic rainy summer day")
	if rainy_day_key > 0:
		var p_start: int = int(rainy_plan["precip_start_sec"])
		var p_end: int = int(rainy_plan["precip_end_sec"])
		var mid_rain: int = (p_start + p_end) / 2
		var pre_clear: Dictionary = wm.weather_at(rainy_day_key, maxi(0, p_start - 3600), "north", 99123, 7)
		var during_rain: Dictionary = wm.weather_at(rainy_day_key, mid_rain, "north", 99123, 7)
		var post_wet: Dictionary = wm.weather_at(rainy_day_key, mini(86399, p_end + 600), "north", 99123, 7)
		var post_dry: Dictionary = wm.weather_at(rainy_day_key, mini(86399, p_end + 3600), "north", 99123, 7)
		_check(String(pre_clear["weather_id"]) == "clear_pollen" and float(pre_clear["rain"]) == 0.0, "intraday clear before rain")
		_check(String(during_rain["weather_id"]) == "summer_rain" and float(during_rain["rain"]) > 0.5, "intraday rain during shower")
		_check(String(post_wet["weather_id"]) == "clear_pollen" and float(post_wet["rain"]) == 0.0 and float(post_wet["wet"]) > 0.2, "intraday wet drying right after rain")
		_check(float(post_dry["wet"]) == 0.0, "intraday ground dries completely after drying window")

	# Forecast consistency
	var fc: Array[Dictionary] = wm.get_forecast(20500, "north", 777123, 7, 3)
	_check(fc.size() == 3, "get_forecast returns requested 3 days")
	_check(fc[0] == w_a["forecast_next_day"], "get_forecast[0] matches weather_at.forecast_next_day")


func _test_natural_phenomena_windows() -> void:
	var wm = WeatherModel.new()
	var found_rainbow := false
	var found_meteor := false
	var found_fireflies := false
	var found_first_snow_north := false
	var found_first_snow_south := false

	for dk in range(21000, 21120):
		var pl_sum: Dictionary = wm.get_day_plan(dk, "north", 424242, 7)
		if not found_rainbow and bool(pl_sum["has_rainbow"]):
			var rb_start: int = int(pl_sum["rainbow_start_sec"])
			var rb_end: int = int(pl_sum["rainbow_end_sec"])
			var w_rb: Dictionary = wm.weather_at(dk, rb_start + 900, "north", 424242, 7)
			if String(w_rb["phenomenon"]) == "rainbow" and String(w_rb["phenomenon_label"]) == "雨后彩虹":
				var dur_s: int = rb_end - rb_start
				if dur_s >= 1800 and dur_s <= 3600:
					found_rainbow = true
		if not found_meteor and bool(pl_sum["has_meteor_shower"]):
			var w_met: Dictionary = wm.weather_at(dk, 79200, "north", 424242, 7) # 22:00
			if String(w_met["phenomenon"]) == "meteor_shower" and String(w_met["phenomenon_label"]) == "流星雨":
				found_meteor = true
		if not found_fireflies and bool(pl_sum["has_fireflies"]) and not bool(pl_sum["has_meteor_shower"]):
			var w_ff: Dictionary = wm.weather_at(dk, 75600, "north", 424242, 7) # 21:00
			if String(w_ff["phenomenon"]) == "fireflies" and String(w_ff["phenomenon_label"]) == "萤火虫夜":
				found_fireflies = true
		var pl_dec_n: Dictionary = wm.get_day_plan(dk, "north", 424242, 12)
		if not found_first_snow_north and bool(pl_dec_n["has_first_snow"]):
			var mid_sn: int = (int(pl_dec_n["precip_start_sec"]) + int(pl_dec_n["precip_end_sec"])) / 2
			var w_sn: Dictionary = wm.weather_at(dk, mid_sn, "north", 424242, 12)
			if String(w_sn["phenomenon"]) == "first_snow" and String(w_sn["weather_id"]) == "soft_snow":
				found_first_snow_north = true
		var pl_jun_s: Dictionary = wm.get_day_plan(dk, "south", 424242, 6)
		if not found_first_snow_south and bool(pl_jun_s["has_first_snow"]):
			var mid_ss: int = (int(pl_jun_s["precip_start_sec"]) + int(pl_jun_s["precip_end_sec"])) / 2
			var w_ss: Dictionary = wm.weather_at(dk, mid_ss, "south", 424242, 6)
			if String(w_ss["phenomenon"]) == "first_snow" and String(w_ss["weather_id"]) == "soft_snow":
				found_first_snow_south = true

	_check(found_rainbow, "rainbow phenomenon triggers deterministically with 30-60m post-rain window")
	_check(found_meteor, "meteor_shower phenomenon triggers deterministically in night window")
	_check(found_fireflies, "fireflies phenomenon triggers deterministically on warm summer evening")
	_check(found_first_snow_north, "first_snow phenomenon triggers in early winter (December north)")
	_check(found_first_snow_south, "first_snow phenomenon triggers in early winter (June south)")


func _test_daily_cycle_and_offline_catchup() -> void:
	var session = WorldSession.new()
	session.world_seed = 551199
	session.residents = {"clover": {"scene_path": "res://starter_world/01_island_home.json"}}
	session.economy = {
		"wallets": {"player": 600, "clover": 240},
		"resident_stalls": {
			"stall_01": {"owner_id": "clover", "items": []}, # Sold-out resident stall MUST stay empty!
		},
	}
	session.garden = {
		"plants": {
			"out_tomato": {"scene_path": "res://starter_world/01_island_home.json", "indoor": false, "last_watered_day": 1, "wilted": true},
			"in_flower": {"scene_path": "interior://home_clover", "indoor": true, "last_watered_day": 1, "wilted": true},
		}
	}
	session.world_clock.last_processed_day_key = 20550

	var garden_days_called: Array[int] = []
	var forage_days_called: Array[int] = []
	var range_called := {"ok": false, "count": 0}
	var wm = WeatherModel.new()
	var dc = DailyCycle.new()

	# Simulate 12 crossed days (day_serial 2..13)
	var res: Dictionary = dc.process_day_range(session, 2, 13, wm, {
		"month": 7,
		"condense_days": 5,
		"on_garden_day": func(ds: int, _info: Dictionary) -> void:
			garden_days_called.append(ds),
		"on_forage_day": func(ds: int, _info: Dictionary) -> void:
			forage_days_called.append(ds),
		"on_garden_range": func(f_d: int, l_d: int, w_map: Dictionary) -> void:
			range_called["ok"] = (f_d == 2 and l_d == 13)
			range_called["count"] = w_map.size(),
	})

	_check(bool(res["ok"]) and int(res["days_processed"]) == 12, "DailyCycle processes exact 12-day range")
	_check(garden_days_called.size() == 12 and forage_days_called.size() == 12, "garden and forage callbacks invoked per crossed day")
	_check(bool(range_called["ok"]) and int(range_called["count"]) == 12, "on_garden_range callback invoked with 12 weather entries")
	_check((res["rain_days"] as Array).size() > 0, "at least one rain day occurred in 12 summer days")
	var out_plant: Dictionary = (session.garden["plants"] as Dictionary)["out_tomato"]
	var in_plant: Dictionary = (session.garden["plants"] as Dictionary)["in_flower"]
	_check(not bool(out_plant["wilted"]) and int(out_plant["last_watered_day"]) >= 2, "rain watered outdoor plant and cleared wilt")
	_check(bool(in_plant["wilted"]) and int(in_plant["last_watered_day"]) == 1, "indoor plant not watered by outdoor rain")

	# Allowance capped at MAX_OFFLINE_ALLOWANCE_DAYS (7)
	var allow: Dictionary = res["allowance_granted"]
	_check(int(allow["days_credited"]) == DailyCycle.MAX_OFFLINE_ALLOWANCE_DAYS and bool(allow["capped"]), "offline allowance capped at 7 days")
	var wallets: Dictionary = session.economy["wallets"]
	_check(int(wallets["player"]) == 600 + 7 * DailyCycle.DEFAULT_PLAYER_DAILY_ALLOWANCE, "player wallet credited capped allowance")
	_check(int(wallets["clover"]) == 240 + 7 * DailyCycle.DEFAULT_RESIDENT_DAILY_STIPEND, "resident wallet credited capped stipend")

	# Shop seed rotation populated, resident stall NEVER auto-restocked
	_check((session.economy["shop_daily_seeds"] as Array).size() == 3, "shop daily seed rotation populated with 3 seeds")
	_check(not bool(res["stall_restocked"]), "stall_restocked is strictly false")
	var stall_items: Array = ((session.economy["resident_stalls"] as Dictionary)["stall_01"] as Dictionary)["items"]
	_check(stall_items.is_empty(), "sold-out resident stall remains empty after daily cycle")

	# Multi-day offline summary condensed to 3-7 days (5 days)
	var condensed: Array = res["condensed_summary"]
	_check(condensed.size() == 5, "12-day offline summary condensed to 5 days (within 3-7 range)")
	_check(int(res["omitted_earlier_days"]) == 7, "omitted_earlier_days == 7")
	_check(int((condensed.front() as Dictionary)["day_serial"]) == 9 and int((condensed.back() as Dictionary)["day_serial"]) == 13, "condensed summary keeps most recent 5 days (9..13)")


func _test_long_absence_cap() -> void:
	var clk = WorldClock.new(28800, "north")
	var t0: int = _utc_from_local(2026, 1, 1, 10, 0, 0, 28800)
	var t90: int = t0 + 90 * 86400
	clk.advance_to(t0)
	var adv90: Dictionary = clk.advance_to(t90)
	_check(int((adv90["snapshot"] as Dictionary)["day_serial"]) == 91, "90-day absence advances day_serial monotonically to 91")
	_check(int(adv90["total_crossed_days"]) == 90, "total_crossed_days reports 90")
	_check((adv90["crossed_days"] as Array).size() == WorldClock.MAX_CROSSED_DAYS_SIM, "crossed_days simulation batch capped at MAX_CROSSED_DAYS_SIM (30)")


func _test_v1_compat_backup_epoch_and_atomic_rollback() -> void:
	# 1. Write legacy v1 save (without clock/economy/garden/encyclopedia/household/settings/world_epoch/world_seed/island_name)
	var store = WorldStore.new("user://worlds/" + test_slot)
	var legacy_v1 := {
		"active_scene": "res://starter_world/01_island_home.json",
		"solar_hour": 11.25,
		"scenes": {
			"res://starter_world/01_island_home.json": {"type": "outdoor", "blocks": [], "residents_ref": []},
		},
		"residents": {
			"clover": {"scene_path": "res://starter_world/01_island_home.json", "transferred": true},
		},
		"settlements": {},
	}
	var s1: Dictionary = store.save_world(legacy_v1)
	_check(bool(s1["ok"]), "legacy v1 world saves cleanly via updated WorldStore")

	var sess1 = WorldSession.new()
	sess1.open_slot(test_slot)
	_check(sess1.load_error.is_empty(), "legacy v1 save opens cleanly with zero load_error")
	_check(sess1.world_epoch == 1 and not sess1.recovered, "fresh v1 load starts with world_epoch=1")
	_check(sess1.island_name == "晴风小岛", "legacy v1 save defaults island_name to 晴风小岛")
	_check(String(sess1.settings.get("hemisphere", "")) == "north" and not bool(sess1.settings.get("onboarded", true)), "legacy v1 save populates default settings")

	# 2. Save a second version so legacy v1 rotates into .bak, then corrupt primary -> recovery must increment world_epoch!
	sess1.world_epoch = 3
	sess1.island_name = "风铃海湾"
	sess1.economy = {"wallets": {"player": 750}}
	sess1.garden = {"plants": {"p1": {"species_id": "tomato", "growth_days": 2}}}
	sess1.encyclopedia = {"carp": {"max_length_mm": 420}}
	sess1.household = {"residents_on_island": ["clover"]}
	var cp1: Dictionary = sess1.checkpoint()
	_check(bool(cp1["ok"]), "checkpoint with all Wave 1 optional fields succeeds")
	# Save again so world_epoch=3 rotates into .bak
	sess1.economy["wallets"]["player"] = 800
	var cp2: Dictionary = sess1.checkpoint()
	_check(bool(cp2["ok"]), "second checkpoint rotates world_epoch=3 into .bak")

	# Corrupt primary world.json
	var f_bad: FileAccess = FileAccess.open(store.get_save_path(), FileAccess.WRITE)
	f_bad.store_string("{corrupt_primary")
	f_bad.close()

	var sess_rec = WorldSession.new()
	sess_rec.open_slot(test_slot)
	_check(sess_rec.load_error.is_empty() and sess_rec.recovered, "corrupt primary recovers from .bak cleanly")
	_check(sess_rec.world_epoch == 4, "backup recovery increments world_epoch from 3 to 4")
	_check(sess_rec.island_name == "风铃海湾", "recovered session retains island_name")
	_check(int(((sess_rec.economy["wallets"] as Dictionary)["player"])) == 750, "recovered session restores .bak economy")

	# 3. Test commit_gameplay_op atomic rollback when checkpoint fails
	var before_eco: Dictionary = sess_rec.economy.duplicate(true)
	var before_grd: Dictionary = sess_rec.garden.duplicate(true)
	var before_enc: Dictionary = sess_rec.encyclopedia.duplicate(true)
	var before_hsd: Dictionary = sess_rec.household.duplicate(true)
	var before_clk: Dictionary = sess_rec.world_clock.export_state()
	var before_j_cnt: int = sess_rec.journal_ledger.entries.size()

	sess_rec.store = FailingStore.new()
	var tx_fail: Dictionary = sess_rec.commit_gameplay_op(null, 15.0, func() -> Dictionary:
		sess_rec.economy["wallets"]["player"] = 99999
		sess_rec.garden["plants"]["p1"]["growth_days"] = 99
		sess_rec.encyclopedia["gold_koi"] = {"max_length_mm": 888}
		sess_rec.household["residents_on_island"] = ["clover", "asya"]
		sess_rec.world_clock.day_serial = 77
		sess_rec.record_journal_fact({
			"kind": "test_tx",
			"char_id": "clover",
			"summary": "应该被回滚的记录",
			"source": "player",
			"outcome": "completed",
		})
		return {"ok": true, "mutated": true}
	)
	_check(not bool(tx_fail["ok"]) and bool(tx_fail.get("rolled_back", false)), "commit_gameplay_op reports failure and rolled_back=true")
	_check(String(tx_fail["reason"]) == "injected_disk_full", "commit_gameplay_op surfaces underlying save failure reason")
	_check(sess_rec.economy == before_eco, "atomic rollback restored economy")
	_check(sess_rec.garden == before_grd, "atomic rollback restored garden")
	_check(sess_rec.encyclopedia == before_enc, "atomic rollback restored encyclopedia")
	_check(sess_rec.household == before_hsd, "atomic rollback restored household")
	_check(sess_rec.world_clock.export_state() == before_clk, "atomic rollback restored world_clock")
	_check(sess_rec.journal_ledger.entries.size() == before_j_cnt, "atomic rollback restored journal_ledger")


func _cleanup_dir_recursive(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var dir: DirAccess = DirAccess.open(abs_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var child: String = abs_path.path_join(entry)
			if dir.current_is_dir():
				_cleanup_dir_recursive(child)
			else:
				DirAccess.remove_absolute(child)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(abs_path)
