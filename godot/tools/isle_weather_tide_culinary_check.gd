extends SceneTree
## G6 / G8 Headless Verification Suite (`isle_weather_tide_culinary_check.gd`):
##   - G8 Weather & Tide: `IsleWeather.day()` bit-compatibility preserved + `sample_at()` liquid-rain vs
##     winter-snow split, analytic `lunar_state_at`, semidiurnal `tide_state_at` (`M2_PERIOD_SEC == 44714.0`),
##     `lake_mist_mix`, `forecast_3d()` (3 entries, 0 save fields); `acnh_water.gdshader` check for
##     `tide_level` & `moon_glow_mix` and `instance uniform` count == 0;
##     `IsleTerrainChunks.find_low_tide_rock_pool_cells` <= 2 ocean / 0 Lake / 0 high tide.
##   - G6 Culinary Ecology: W0-5 FIFO single-portion pop on tabletop serve + capacity-safe decay;
##     `{terroir, rare_cut, peak_season}` (+25% shelf life, x1.30 buff duration); 10 new G6 dishes/recipes;
##     speed/effort/`+0.10s` fishing bite bonuses; `furn_picnic_basket` 2-dish sharing & pack-up.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleMotorScript = preload("res://scripts/isle/player/isle_motor.gd")
const IsleDailyLifeScript = preload("res://scripts/isle/social/isle_daily_life.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _sections_done: int = 0


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley G6 Culinary Ecology & G8 Weather / Lunar / Semidiurnal Tide Check ===")
	var db := IsleContentDBScript.new()
	db.load_all()
	_assert(not db.items.is_empty(), "0.1 IsleContentDB loads cleanly", db.items.size())

	_test_g8_weather_lunar_tide_and_shader()
	_test_g6_food_ecology_provenance_buffs_and_picnic(db)
	_assert(_sections_done == 3, "9.1 All G6/G8 test sections completed without runtime abort", _sections_done)

	if _fail > 0:
		printerr("ISLE_WEATHER_TIDE_CULINARY_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_WEATHER_TIDE_CULINARY_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _test_g8_weather_lunar_tide_and_shader() -> void:
	print("-- 1. G8 IsleWeather, Analytic Lunar/Tide, Water Shader & Low-Tide Rock Pools --")

	# 1.1 IsleWeather.day() bit-compatibility & zero RNG stream cross-talk with sample_at / forecast_3d
	IsleWeatherScript.clear_cache()
	const TEST_SEED: int = 20260707
	var ref_days: Array[Dictionary] = []
	for dk_off in range(10):
		var dk := 20600 + dk_off
		var d0 := IsleWeatherScript.day(TEST_SEED, dk, "north")
		ref_days.append(d0)
		# Independently verify roll against "weather_day" stream directly
		var rng := IsleRngScript.for_stream(TEST_SEED, "weather_day", dk, "north")
		var roll := rng.randi_range(0, 99)
		var exp_sky := "rain" if roll < 18 else ("cloudy" if roll < 38 else ("partly" if roll < 64 else "clear"))
		_assert(String(d0.get("sky", "")) == exp_sky, "1.1.%d IsleWeather.day() preserves exact weather_day RNG bit-compatibility" % dk_off, [d0, exp_sky])

	# Now clear cache, run forecast_3d + sample_at FIRST, then re-read day() -> must stay bit-identical!
	IsleWeatherScript.clear_cache()
	var fc_probe := IsleWeatherScript.forecast_3d(TEST_SEED, 20600 * 86400 + 43200, "north")
	var _s_probe := IsleWeatherScript.sample_at(TEST_SEED, 20600 * 86400 + 43200, "north", false)
	var all_bit_identical := true
	for dk_off in range(10):
		if IsleWeatherScript.day(TEST_SEED, 20600 + dk_off, "north") != ref_days[dk_off]:
			all_bit_identical = false
			break
	_assert(all_bit_identical, "1.2 Calling sample_at/forecast_3d before day() introduces zero weather_day drift")

	# 1.2 Liquid-rain vs winter-snow split in sample_at()
	# Scan summer north days (2026-06-01 -> dk ~ 20605) for a liquid rain day
	var rain_dk := -1
	for dk in range(20605, 20690):
		if IsleWeatherScript.is_raining_liquid_day(TEST_SEED, dk, "north"):
			rain_dk = dk
			break
	_assert(rain_dk >= 0, "1.3 Found deterministic summer liquid-rain day in north hemisphere", rain_dk)
	var rain_noon_sec := rain_dk * 86400 + 18000 + 25200
	var s_rain_probe := IsleWeatherScript.sample_at(TEST_SEED, rain_noon_sec, "north", false)
	var r_mid_sec := int((int(s_rain_probe["precip_start_sec"]) + int(s_rain_probe["precip_end_sec"])) / 2)
	var rain_local_sec := rain_dk * 86400 + r_mid_sec
	var s_rain := IsleWeatherScript.sample_at(TEST_SEED, rain_local_sec, "north", false)
	_assert(bool(s_rain["is_raining_liquid"]) and not bool(s_rain["is_snowing"]) and float(s_rain["rain_amount"]) > 0.0 and float(s_rain["snow_amount"]) == 0.0 and String(s_rain["weather_id"]) == "summer_rain", "1.4 Summer rain sample splits liquid rain cleanly (is_raining_liquid=true, is_snowing=false)", s_rain)

	# Scan winter north days (2026-12-01 -> dk ~ 20788) for a winter snow day
	var snow_dk := -1
	for dk in range(20788, 20860):
		if IsleWeatherScript.is_snowing_day(TEST_SEED, dk, "north"):
			snow_dk = dk
			break
	_assert(snow_dk >= 0, "1.5 Found deterministic winter snow day in north hemisphere", snow_dk)
	var s_snow_probe := IsleWeatherScript.sample_at(TEST_SEED, snow_dk * 86400 + 43200, "north", false)
	var sn_mid_sec := int((int(s_snow_probe["precip_start_sec"]) + int(s_snow_probe["precip_end_sec"])) / 2)
	var s_snow := IsleWeatherScript.sample_at(TEST_SEED, snow_dk * 86400 + sn_mid_sec, "north", false)
	_assert(bool(s_snow["is_snowing"]) and not bool(s_snow["is_raining_liquid"]) and float(s_snow["snow_amount"]) > 0.0 and float(s_snow["rain_amount"]) == 0.0 and String(s_snow["weather_id"]) == "soft_snow", "1.6 Winter snow sample splits snow cleanly (is_snowing=true, is_raining_liquid=false)", s_snow)

	# 1.3 Analytic lunar_state_at (synodic 29.530588d anchored at LUNAR_ANCHOR_SEC)
	var l_new := IsleWeatherScript.lunar_state_at(IsleWeatherScript.LUNAR_ANCHOR_SEC)
	var l_full := IsleWeatherScript.lunar_state_at(IsleWeatherScript.LUNAR_ANCHOR_SEC + int(round(IsleWeatherScript.SYNODIC_MONTH_SEC * 0.5)))
	_assert(absf(float(l_new["moon_phase"])) < 0.001 and not bool(l_new["is_full_moon"]) and String(l_new["moon_phase_name"]) == "new_moon", "1.7 lunar_state_at anchor is New Moon (phase ~ 0.0)", l_new)
	_assert(absf(float(l_full["moon_phase"]) - 0.5) < 0.002 and bool(l_full["is_full_moon"]) and float(l_full["moon_illumination"]) > 0.99 and String(l_full["moon_phase_name"]) == "full_moon", "1.8 lunar_state_at +0.5 synodic month is Full Moon (phase ~ 0.5)", l_full)

	# 1.4 Semidiurnal tide_state_at (M2_PERIOD_SEC == 44714.0)
	_assert(absf(IsleWeatherScript.M2_PERIOD_SEC - 44714.0) < 0.001, "1.9 M2_PERIOD_SEC strictly equals 44714.0s", IsleWeatherScript.M2_PERIOD_SEC)
	var t_high := IsleWeatherScript.tide_state_at(IsleWeatherScript.LUNAR_ANCHOR_SEC + int(round(IsleWeatherScript.M2_PERIOD_SEC * 0.25)), false)
	var t_low := IsleWeatherScript.tide_state_at(IsleWeatherScript.LUNAR_ANCHOR_SEC + int(round(IsleWeatherScript.M2_PERIOD_SEC * 0.75)), false)
	var t_lake := IsleWeatherScript.tide_state_at(IsleWeatherScript.LUNAR_ANCHOR_SEC + int(round(IsleWeatherScript.M2_PERIOD_SEC * 0.75)), true)
	_assert(bool(t_high["is_high_tide"]) and not bool(t_high["is_low_tide"]) and float(t_high["tide_level"]) > 0.95, "1.10 Ocean tide peaks at +0.25 M2 period", t_high)
	_assert(bool(t_low["is_low_tide"]) and not bool(t_low["is_high_tide"]) and float(t_low["tide_level"]) < -0.95, "1.11 Ocean tide troughs at +0.75 M2 period", t_low)
	_assert(float(t_lake["tide_level"]) == 0.0 and not bool(t_lake["is_low_tide"]) and not bool(t_lake["is_high_tide"]) and String(t_lake["tide_trend"]) == "calm", "1.12 Lake tide stays calm (tide_level=0.0)", t_lake)

	# 1.5 lake_mist_mix (dawn mist on Lake vs 0.0 on Ocean)
	var dawn_local := 20605 * 86400 + 6 * 3600 + 30 * 60 # 06:30 local
	var s_lake_dawn := IsleWeatherScript.sample_at(TEST_SEED, dawn_local, "north", true)
	var s_ocean_dawn := IsleWeatherScript.sample_at(TEST_SEED, dawn_local, "north", false)
	_assert(float(s_lake_dawn["lake_mist_mix"]) > 0.5, "1.13 Lake dawn sample produces significant lake_mist_mix", s_lake_dawn["lake_mist_mix"])
	_assert(float(s_ocean_dawn["lake_mist_mix"]) == 0.0, "1.14 Ocean sample produces lake_mist_mix == 0.0", s_ocean_dawn["lake_mist_mix"])

	# 1.6 forecast_3d() returns strictly 3 entries & 0 save fields (IsleSave v8 intact)
	_assert(fc_probe.size() == 3, "1.15 forecast_3d() returns exactly 3 daily entries", fc_probe.size())
	for fi in range(3):
		var fe: Dictionary = fc_probe[fi]
		_assert(int(fe.get("day_offset", -1)) == fi and not String(fe.get("date", "")).is_empty() and fe.has("moon_phase") and fe.has("sky"), "1.16.%d forecast_3d entry %d contains day_offset/date/sky/moon_phase" % [fi, fi], fe)
	_assert(IsleSaveScript.CURRENT_VERSION == 9, "1.17 IsleSave version == 9 (0 weather save fields)", IsleSaveScript.CURRENT_VERSION)

	# 1.7 acnh_water.gdshader contract check: tide_level & moon_glow_mix declared, instance uniform count == 0
	var shader_src := FileAccess.get_file_as_string("res://shaders/acnh_water.gdshader")
	_assert(not shader_src.is_empty(), "1.18 Loaded acnh_water.gdshader source cleanly")
	_assert(shader_src.find("uniform float tide_level") >= 0, "1.19 acnh_water.gdshader declares standard `uniform float tide_level`")
	_assert(shader_src.find("uniform float moon_glow_mix") >= 0, "1.20 acnh_water.gdshader declares standard `uniform float moon_glow_mix`")
	_assert(shader_src.count("instance uniform") == 0, "1.21 acnh_water.gdshader has strictly 0 `instance uniform` declarations", shader_src.count("instance uniform"))

	# 1.8 IsleTerrainChunks.find_low_tide_rock_pool_cells <= 2 on Ocean low tide, 0 on Ocean high tide, 0 on Lake
	var ocean_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(ocean_tm, 20260707, 0, "north", "OceanG8", false)
	var lake_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(lake_tm, 20260707, 0, "north", "LakeG8", true)

	var ocean_low := IsleTerrainChunksScript.find_low_tide_rock_pool_cells(ocean_tm, -0.85, TEST_SEED, 20605)
	var ocean_low_repeat := IsleTerrainChunksScript.find_low_tide_rock_pool_cells(ocean_tm, -0.85, TEST_SEED, 20605)
	var ocean_high := IsleTerrainChunksScript.find_low_tide_rock_pool_cells(ocean_tm, 0.80, TEST_SEED, 20605)
	var lake_low := IsleTerrainChunksScript.find_low_tide_rock_pool_cells(lake_tm, -0.85, TEST_SEED, 20605)
	_assert(ocean_low.size() >= 1 and ocean_low.size() <= 2 and ocean_low == ocean_low_repeat, "1.22 Ocean low-tide rock pools deterministic and capped at <= 2 cells", ocean_low)
	_assert(ocean_high.is_empty(), "1.23 Ocean high-tide produces 0 low-tide rock pools", ocean_high)
	_assert(lake_low.is_empty(), "1.24 Lake District produces 0 low-tide rock pools even at negative tide_level", lake_low)
	_test_live_weather(ocean_tm, lake_tm, dawn_local)
	_sections_done += 1


func _test_live_weather(ocean: IsleTileMapScript, lake: IsleTileMapScript, local_sec: int) -> void:
	var k := IsleKernel.new()
	k.clock = IsleClockScript.new()
	k.clock.initialize_fresh("north", local_sec - 28800)
	k.session = IsleSession.new()
	k.session.world_seed = 20260707
	k.tile_map = ocean
	var home := k.get_live_weather_sample()
	for _i in 100:
		k.is_currently_raining_liquid()
		k.is_currently_raining()
		k.is_currently_snowing()
		k._resolve_live_weather_id()
	_assert(home.is_read_only() and k._weather_sample_count == 1 and k._harbor_excursion == null,
		"400 weather queries share one read-only sample and keep harbor unloaded")
	k.tile_map = lake
	_assert(k.get_live_weather_sample() == IsleWeatherScript.sample_at(20260707, local_sec, "north", true),
		"A same-second lake switch changes the tide and mist")
	k.mystery_tour = IsleMysteryTour.new()
	k.mystery_tour.tour_map = ocean
	k.mystery_tour.is_active = true
	k.mystery_tour.active_phenomenon = "rain"
	_assert(k.is_currently_raining_liquid() and k.get_live_weather_sample().rain_amount >= 0.72, "Tour rain overlays the current map")
	k.mystery_tour.active_phenomenon = "fog"
	_assert(k.get_live_weather_sample().lake_mist_mix >= 0.75, "Tour fog replaces rain in the same second")
	k.mystery_tour.active_phenomenon = "meteor"
	_assert(k.get_live_weather_sample().meteor >= 2, "Tour meteor replaces fog in the same second")
	k.mystery_tour.is_active = false
	k.tile_map = ocean
	_assert(k.get_live_weather_sample() == home, "Home weather survives tour overlays")
	var harbor := IsleHarborExcursion.new()
	harbor.is_active = true
	harbor.sim_utc_override = local_sec - 28800
	k.harbor_excursion = harbor
	var at_port := k.get_live_weather_sample()
	var count := k._weather_sample_count
	k.is_currently_raining()
	_assert(at_port.is_read_only() and at_port == harbor.sample_harbor_weather() and k._weather_sample_count == count,
		"Harbor uses its UTC+8 seed and reuses a single sample")
	harbor.server_time_offset_sec += 1
	_assert(k.get_live_weather_sample().local_sec == local_sec + 1, "Harbor calibration invalidates weather immediately")
	harbor.is_active = false
	_assert(k.get_live_weather_sample() == home, "Returning from harbor restores the home clock and weather")
	k.clock.advance_simulated_seconds(1)
	_assert(k.get_live_weather_sample().local_sec == local_sec + 1, "A new simulation second refreshes the sample")
	k.session.world_seed += 1
	k.clock.hemisphere = "south"
	_assert(k.get_live_weather_sample() == IsleWeatherScript.sample_at(20260708, local_sec + 1, "south", false),
		"Seed and hemisphere changes invalidate the same-second snapshot")
	k.free()
	_sections_done += 1


func _test_g6_food_ecology_provenance_buffs_and_picnic(db: IsleContentDBScript) -> void:
	print("-- 2. G6 Culinary Ecology, W0-5 FIFO & Decay, Terroir/Peak Provenance, Buffs & Picnic --")

	# 2.1 W0-5 FIFO single-portion pop on tabletop serve
	var split_r := IsleFoodEcologyScript.pop_single_portion_meta(
		"dish_kelp_dashi",
		{"fresh_u": [12000, 160000], "fresh_state": "stale"},
		2,
		db
	)
	var taken_u: Array = (split_r["taken_meta"] as Dictionary).get("fresh_u", []) as Array
	var rem_u: Array = (split_r["remain_meta"] as Dictionary).get("fresh_u", []) as Array
	_assert(taken_u == [12000] and rem_u == [160000], "2.1 pop_single_portion_meta splits FIFO oldest unit [12000] from [160000]", split_r)

	# Real IsleHome.apply_interior_op tabletop placement pops strictly 1 FIFO unit onto tabletop
	var home := IsleHomeScript.new()
	home.reset_fresh(2026)
	home.stage = 1
	home.rooms["main"]["items"] = []
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	pockets.add_item("furn_wooden_table", 1)
	pockets.slots[1] = {
		"id": "dish_kelp_dashi",
		"qty": 2,
		"durability": 0,
		"variant": "",
		"meta": {"fresh_u": [12000, 160000], "fresh_state": "stale"},
	}
	var tbl_p := home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": 0, "x2": 0, "z2": 0, "rot": 0}, pockets, db)
	var dsh_p := home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": 1, "x2": 0, "z2": 0, "rot": 0}, pockets, db)
	var placed_dish: Dictionary = dsh_p.get("placed", {}) as Dictionary
	var placed_u: Array = (placed_dish.get("meta", {}) as Dictionary).get("fresh_u", []) as Array
	var left_slot := pockets.get_slot(1)
	var left_u: Array = (left_slot.get("meta", {}) as Dictionary).get("fresh_u", []) as Array
	_assert(bool(tbl_p.get("ok", false)) and bool(dsh_p.get("ok", false)) and placed_u == [12000] and left_u == [160000] and int(left_slot.get("qty", 0)) == 1, "2.2 W0-5 IsleHome tabletop placement pops 1 FIFO fresh_u unit, preserving remaining stack freshness", [placed_dish, left_slot])

	# 2.2 Capacity-safe decay: storage at max_slots never overflows cap; excess spoiled_food routes to migration_overflow
	var eco := IsleFoodEcologyScript.new()
	var home_cap := IsleHomeScript.new()
	home_cap.reset_fresh(2026)
	home_cap.stage = 1
	home_cap.storage_items = [
		{"id": "wood_normal", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		{"id": "stone", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		{"id": "clay", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		{"id": "dish_kelp_dashi", "qty": 2, "durability": 0, "variant": "", "meta": {"fresh_u": [5, 50000], "fresh_state": "stale"}},
	]
	home_cap.migration_overflow = []
	var dec_r := eco.advance_running_freshness(20.0, null, home_cap, db, false, 4, null)
	_assert(bool(dec_r["changed"]) and int(dec_r["spoiled_count"]) == 1, "2.3 advance_running_freshness spoils expired unit cleanly", dec_r)
	_assert(home_cap.storage_items.size() <= 4, "2.4 Capacity-safe decay strictly respects storage max_slots cap <= 4", home_cap.storage_items.size())
	_assert(home_cap.migration_overflow.size() == 1 and String((home_cap.migration_overflow[0] as Dictionary).get("id", "")) == "spoiled_food", "2.5 Overflow spoiled_food safely routed to migration_overflow", home_cap.migration_overflow)

	var full := IslePocketsScript.new()
	full.setup(db, 20)
	for n in full.capacity:
		full.slots[n] = {"id":"stone", "qty":30, "meta":{}}
	full.slots[0] = {"id":"fruit_apple", "qty":2, "meta":{"fresh_u":[5,500], "fresh_state":"stale"}}
	full.slots[1] = full.slots[0].duplicate(true)
	full.slots[1].meta.harbor_gift = true
	var decay := eco.advance_running_freshness(20.0, full, home_cap, db, false, 4, null)
	_assert(decay.spoiled_count == 2 and full.count_item("fruit_apple") == 2 and home_cap.migration_overflow.size() == 2 and home_cap.migration_overflow[0].qty == 2 and home_cap.migration_overflow[1].meta.get("sell_price_override") == 0, "Partial spoilage with full pockets preserves separate gift and normal stacks", decay)

	# Served tabletop keepsake dish NEVER decays, while normal served dish decays cleanly
	home_cap.rooms["main"]["items"] = [
		{"uid": "tb_ks", "id": "dish_kelp_dashi", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {"fresh_u": [10], "fresh_state": "stale", "served_portions": 2, "keepsake": true}},
		{"uid": "tb_norm", "id": "dish_kelp_dashi", "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {"fresh_u": [10], "fresh_state": "stale", "served_portions": 2}},
	]
	var dec_tb := eco.advance_running_freshness(30.0, null, home_cap, db, false, 40, null)
	_assert(int(dec_tb["spoiled_count"]) == 1 and not home_cap.find_room_item("main", "tb_ks").is_empty() and home_cap.find_room_item("main", "tb_norm").is_empty(), "2.6 Tabletop decay spoils normal served dish while skipping keepsake dish", dec_tb)

	# 2.3 10 new G6 regional dishes & cooking recipes
	_assert(IsleFoodEcologyScript.G6_REGIONAL_DISH_IDS.size() == 10, "2.7 Exactly 10 G6 regional dish IDs defined", IsleFoodEcologyScript.G6_REGIONAL_DISH_IDS.size())
	for did in IsleFoodEcologyScript.G6_REGIONAL_DISH_IDS:
		_assert(db.has_item(did) and IsleFoodEcologyScript.is_dish_item(did, db), "2.8 G6 dish '%s' registered in IsleContentDB" % did)
	var diy := IsleDiyScript.new()
	diy.setup(db)
	diy.cooking_unlocked = true
	var g6_recipes := diy.get_g6_regional_recipe_ids(db)
	_assert(g6_recipes.size() == 10, "2.9 Exactly 10 G6 regional cooking recipes registered in IsleContentDB", g6_recipes)

	# 2.4 {terroir, rare_cut, peak_season}: +25% shelf life & x1.30 buff duration + DIY cooking propagation
	var base_shelf := IsleFoodEcologyScript.get_effective_shelf_life_sec("dish_kelp_dashi", {}, db)
	var peak_shelf := IsleFoodEcologyScript.get_effective_shelf_life_sec("dish_kelp_dashi", {"peak_season": true}, db)
	_assert(base_shelf == IsleFoodEcologyScript.LIFE_DISH_SEC and peak_shelf == int(round(float(base_shelf) * 1.25)), "2.10 peak_season extends dish shelf life by exact +25%", [base_shelf, peak_shelf])

	var pk_cook := IslePocketsScript.new()
	pk_cook.setup(db, 20)
	pk_cook.add_item("fish_golden_trout", 1) # Lake clifftop rare fish (15,000 G -> terroir="lake", rare_cut=true, peak_season=true)
	var prep_r := IsleFoodEcologyScript.prep_live_critter_from_pocket(0, pk_cook, db, "autumn", 10, "north", true)
	_assert(bool(prep_r.get("ok", false)) and String(prep_r.get("terroir", "")) == "lake" and bool(prep_r.get("rare_cut", false)) and bool(prep_r.get("peak_season", false)), "2.11 Prepping rare lake fish preserves {terroir:'lake', rare_cut:true, peak_season:true}", prep_r)

	# Cook cook_valley_surf_turf_pie with the rare_cut lake fillet -> propagates provenance onto cooked dish!
	diy.learn_recipe("cook_valley_surf_turf_pie")
	pk_cook.add_item("food_flour", 2)
	pk_cook.add_item("ing_fresh_seafood_meat", 1)
	pk_cook.add_item("crop_potato", 1)
	var cook_r := diy.craft_on("cook_valley_surf_turf_pie", pk_cook, "cooking", null, 1, {}, {"season": "autumn", "month": 10, "hemisphere": "north", "is_lake": true})
	_assert(bool(cook_r.get("ok", false)), "2.12 Cooked G6 dish cook_valley_surf_turf_pie cleanly", cook_r)
	var cooked_slot := {}
	for si in range(pk_cook.slots.size()):
		if String((pk_cook.slots[si] as Dictionary).get("id", "")) == "dish_valley_surf_turf_pie":
			cooked_slot = pk_cook.get_slot(si)
			break
	var cm: Dictionary = cooked_slot.get("meta", {}) as Dictionary
	_assert(String(cm.get("terroir", "")) == "lake" and bool(cm.get("rare_cut", false)) and bool(cm.get("peak_season", false)), "2.13 Cooked dish propagates {terroir, rare_cut, peak_season} provenance", cm)

	# Peak-season x1.30 buff duration check
	var eco_norm := IsleFoodEcologyScript.new()
	var eco_peak := IsleFoodEcologyScript.new()
	var bn := eco_norm.apply_eat_buff("dish_kelp_dashi", {"id": "dish_kelp_dashi", "qty": 1, "meta": IsleFoodEcologyScript.make_fresh_meta("dish_kelp_dashi", 1, db)}, db, "clear_pollen", false)
	var bp := eco_peak.apply_eat_buff("dish_kelp_dashi", {"id": "dish_kelp_dashi", "qty": 1, "meta": IsleFoodEcologyScript.make_fresh_meta("dish_kelp_dashi", 1, db, {"peak_season": true})}, db, "clear_pollen", false)
	var dn_sec := float((bn.get("buff", {}) as Dictionary).get("remaining_sec", 0.0))
	var dp_sec := float((bp.get("buff", {}) as Dictionary).get("remaining_sec", 0.0))
	_assert(dn_sec > 0.0 and absf((dp_sec / dn_sec) - 1.30) < 0.002, "2.14 Peak-season dish grants exact x1.30 buff duration", [dn_sec, dp_sec])

	# 2.5 Speed, effort, weather resonance & +0.10s fishing bite bonuses
	var eco_b := IsleFoodEcologyScript.new()
	var b_breezy := eco_b.apply_eat_buff("dish_sea_grape_salad", {"id": "dish_sea_grape_salad", "qty": 1, "meta": IsleFoodEcologyScript.make_fresh_meta("dish_sea_grape_salad", 1, db)}, db, "clear_pollen", false)
	_assert(bool(b_breezy.get("granted", false)) and eco_b.get_buff_resonance() == "breezy_pace", "2.15 Clear-weather sea grape salad grants breezy_pace resonance", b_breezy)
	_assert(eco_b.get_move_speed_multiplier() >= 1.04 and eco_b.get_move_speed_multiplier() <= 1.08, "2.16 Move speed multiplier within 1.04..1.08", eco_b.get_move_speed_multiplier())
	_assert(eco_b.get_effort_multiplier() < 1.0, "2.17 Effort multiplier < 1.0 reduces daily effort drain", eco_b.get_effort_multiplier())
	_assert(absf(eco_b.get_fishing_bite_bonus_sec() - 0.10) < 0.0001, "2.18 breezy_pace grants exact +0.10s fishing bite bonus", eco_b.get_fishing_bite_bonus_sec())

	var motor := IsleMotorScript.new()
	motor.bind_food_ecology(eco_b)
	_assert(absf(motor.get_food_speed_multiplier() - eco_b.get_move_speed_multiplier()) < 0.0001, "2.19 IsleMotor reads bound food_ecology speed multiplier", motor.get_food_speed_multiplier())

	var life_base := IsleDailyLifeScript.new()
	var life_buff := IsleDailyLifeScript.new()
	life_base.energy = 80.0
	life_buff.energy = 80.0
	life_base.effort(10.0)
	life_buff.effort(10.0, eco_b)
	_assert(life_buff.energy > life_base.energy, "2.20 IsleDailyLife.effort drains less energy with active food buff", [life_base.energy, life_buff.energy])

	var bite_base := IsleFishingScript.bite_window_for_fish(200, 2, false, 0.0, false)
	var bite_extra := IsleFishingScript.bite_window_for_fish(200, 2, false, 0.10, false)
	var bite_breezy := IsleFishingScript.bite_window_for_fish(200, 2, false, 0.0, true)
	_assert(absf((bite_extra - bite_base) - 0.10) < 0.0001 and absf((bite_breezy - bite_base) - 0.10) < 0.0001, "2.21 IsleFishing.bite_window_for_fish adds exact +0.10s for breezy_pace / extra_bonus_sec", [bite_base, bite_extra, bite_breezy])

	var eco_rain := IsleFoodEcologyScript.new()
	eco_rain.apply_eat_buff("dish_kelp_dashi", {"id": "dish_kelp_dashi", "qty": 1, "meta": IsleFoodEcologyScript.make_fresh_meta("dish_kelp_dashi", 1, db)}, db, "summer_rain", true)
	_assert(eco_rain.get_buff_resonance() == "rainy_cozy", "2.22 Rainy-weather warm soup grants rainy_cozy resonance", eco_rain.get_buff_resonance())

	# 2.6 furn_picnic_basket 2-dish sharing & pack-up
	var pk_pic := IslePocketsScript.new()
	pk_pic.setup(db, 20)
	pk_pic.add_item("dish_kelp_dashi", 1)
	pk_pic.add_item("dish_sea_grape_salad", 1)
	pk_pic.add_item("dish_pumpkin_gnocchi", 1)
	var basket := {"id": "pic_1", "kind": "furniture", "item_id": "furn_picnic_basket", "cx": 40, "cz": 40, "meta": {}}
	var s1 := IsleFoodEcologyScript.serve_dish_to_picnic(basket, 0, pk_pic, db, "clover")
	var s2 := IsleFoodEcologyScript.serve_dish_to_picnic(basket, 1, pk_pic, db, "clover")
	var s3 := IsleFoodEcologyScript.serve_dish_to_picnic(basket, 2, pk_pic, db, "clover")
	_assert(bool(s1.get("ok", false)) and bool(s2.get("ok", false)) and int(s2.get("count", 0)) == 2, "2.23 furn_picnic_basket accepts 2 served dishes", [s1, s2])
	_assert(not bool(s3.get("ok", true)) and String(s3.get("reason", "")) == "picnic_full", "2.24 furn_picnic_basket rejects 3rd dish with reason='picnic_full'", s3)

	var t1 := eco_b.taste_picnic_dish(basket, 0, "clover", db, "clear_pollen", false)
	var t2 := eco_b.taste_picnic_dish(basket, 0, "starter_uchi", db, "clear_pollen", false)
	_assert(bool(t1.get("ok", false)) and int(t1.get("remaining_portions", -1)) == 1, "2.25 First picnic taste consumes 1 of 2 portions", t1)
	_assert(bool(t2.get("ok", false)) and int(t2.get("remaining_portions", -1)) == 0 and int(t2.get("remaining_dishes", -1)) == 1, "2.26 Second picnic taste depletes dish 0 leaving dish 1", t2)

	var pack_r := IsleFoodEcologyScript.pack_up_picnic_dishes(basket, pk_pic, db)
	_assert(bool(pack_r.get("ok", false)) and int(pack_r.get("packed", 0)) == 1 and not IsleFoodEcologyScript.has_picnic_dishes(basket), "2.27 pack_up_picnic_dishes returns remaining dish cleanly to pockets", pack_r)
	_sections_done += 1
