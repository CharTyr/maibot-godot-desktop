extends RefCounted
## Mai Valley · Deterministic Daily Cycle & Offline Catch-up Coordinator
## Processes crossed civil days across rain watering, plant/forage callbacks, shop daily seed rotation,
## capped allowance/stipend distribution, and condensed 3-7 day offline summaries.
## Never auto-restocks resident stalls.

const WeatherModel = preload("res://scripts/valley_weather_model.gd")
const Economy = preload("res://scripts/valley_economy.gd")

const MAX_OFFLINE_ALLOWANCE_DAYS: int = 7
const MIN_CONDENSED_SUMMARY_DAYS: int = 3
const DEFAULT_CONDENSED_SUMMARY_DAYS: int = 5
const MAX_CONDENSED_SUMMARY_DAYS: int = 7
const DEFAULT_PLAYER_DAILY_ALLOWANCE: int = 120
const DEFAULT_RESIDENT_DAILY_STIPEND: int = 60

const DAILY_SEED_POOL: PackedStringArray = [
	"seed_tomato",
	"seed_strawberry",
	"seed_carrot",
	"seed_radish",
	"seed_herb_mint",
	"seed_daisy",
	"seed_lavender",
	"seed_tulip",
]


static func _hash_int(a: int, b: int, c: int) -> int:
	var h: int = ((a * 73856093) ^ (b * 19349663) ^ (c * 83492791)) & 0x7FFFFFFF
	h = ((h ^ (h >> 15)) * 0x2C1B3C6D) & 0x7FFFFFFF
	h = ((h ^ (h >> 12)) * 0x297A2D39) & 0x7FFFFFFF
	return (h ^ (h >> 15)) & 0x7FFFFFFF


static func compute_daily_seed_rotation(day_serial: int, world_seed: int, season: String) -> Array[String]:
	var pool: Array[String] = []
	for s in DAILY_SEED_POOL:
		pool.append(s)
	var season_salt: int = 11
	match season:
		"spring":
			season_salt = 17
		"summer":
			season_salt = 29
		"autumn":
			season_salt = 43
		"winter":
			season_salt = 61
	var picks: Array[String] = []
	for slot in range(3):
		if pool.is_empty():
			break
		var idx: int = _hash_int(day_serial, world_seed, season_salt + slot * 13) % pool.size()
		picks.append(pool[idx])
		pool.remove_at(idx)
	return picks


func process_day_range(
	world_session,
	first_day_serial: int,
	last_day_serial: int,
	weather_model,
	callbacks: Dictionary = {}
) -> Dictionary:
	if last_day_serial < first_day_serial or first_day_serial < 1:
		return {
			"ok": true,
			"days_processed": 0,
			"rain_days": [],
			"weather_by_day": {},
			"shop_seeds_by_day": {},
			"latest_shop_seeds": [],
			"allowance_granted": {"days_credited": 0, "days_requested": 0, "capped": false},
			"condensed_summary": [],
			"condensed_from_days": 0,
			"omitted_earlier_days": 0,
			"stall_restocked": false,
		}

	var wm = weather_model if weather_model != null else WeatherModel.new()
	var total_days: int = last_day_serial - first_day_serial + 1

	var world_seed: int = 20260401
	var hemisphere: String = "north"
	var base_day_key: int = 20000
	var fallback_month: int = 6
	var resident_ids: Array[String] = []

	if world_session != null:
		if "world_seed" in world_session:
			world_seed = int(world_session.world_seed)
		if "settings" in world_session and world_session.settings is Dictionary:
			hemisphere = String(world_session.settings.get("hemisphere", hemisphere))
		if "world_clock" in world_session and world_session.world_clock != null:
			var clk = world_session.world_clock
			if "hemisphere" in clk and not String(clk.hemisphere).is_empty():
				hemisphere = String(clk.hemisphere)
			if "last_processed_day_key" in clk and int(clk.last_processed_day_key) > -999999000:
				base_day_key = int(clk.last_processed_day_key)
		if "residents" in world_session and world_session.residents is Dictionary:
			for cid in (world_session.residents as Dictionary).keys():
				var c_str: String = String(cid).strip_edges()
				if not c_str.is_empty():
					resident_ids.append(c_str)
	if callbacks.has("hemisphere"):
		hemisphere = String(callbacks["hemisphere"])
	if callbacks.has("world_seed"):
		world_seed = int(callbacks["world_seed"])
	if callbacks.has("month"):
		fallback_month = int(callbacks["month"])
	if callbacks.has("resident_ids") and callbacks["resident_ids"] is Array:
		resident_ids.clear()
		for r_id in (callbacks["resident_ids"] as Array):
			resident_ids.append(String(r_id))

	var day_meta_map: Dictionary = callbacks.get("day_meta", {}) if callbacks.get("day_meta", null) is Dictionary else {}
	var weather_by_day: Dictionary = {}
	var rain_days: Array[int] = []
	var shop_seeds_by_day: Dictionary = {}
	var latest_shop_seeds: Array[String] = []
	var full_summaries: Array[Dictionary] = []
	var watered_plants_total: int = 0

	var on_garden_day: Variant = callbacks.get("on_garden_day", null)
	var on_forage_day: Variant = callbacks.get("on_forage_day", null)
	var on_shop_rotate: Variant = callbacks.get("on_shop_rotate", null)
	var on_rain_water: Variant = callbacks.get("on_rain_water", null)
	var on_day_crossed: Variant = callbacks.get("on_day_crossed", null)

	for day_s in range(first_day_serial, last_day_serial + 1):
		var meta: Dictionary = day_meta_map.get(day_s, {}) if day_meta_map.get(day_s, null) is Dictionary else {}
		var offset_from_last: int = last_day_serial - day_s
		var day_key: int = int(meta.get("civil_day_key", base_day_key - offset_from_last))
		var month: int = int(meta.get("month", fallback_month if meta.is_empty() else WeatherModel.month_from_day_key(day_key)))

		var plan: Dictionary = wm.get_day_plan(day_key, hemisphere, world_seed, month)
		var season: String = String(plan["season"])
		var rained: bool = bool(plan["is_rain"])
		var snowed: bool = bool(plan["is_snow"])
		var summary_w: String = WeatherModel.WEATHER_SNOW if snowed else (WeatherModel.WEATHER_RAIN if rained else String(plan["base_weather"]))
		var phenom: String = String(plan["primary_phenomenon"])
		var phenom_label: String = String(WeatherModel.PHENOMENON_LABELS.get(phenom, ""))
		var w_label: String = String(WeatherModel.WEATHER_LABELS.get(summary_w, "晴朗"))

		var day_info: Dictionary = {
			"day_serial": day_s,
			"civil_day_key": day_key,
			"month": month,
			"season": season,
			"biome_id": String(plan["biome_id"]),
			"weather_id": summary_w,
			"weather_label": w_label,
			"rained": rained,
			"snowed": snowed,
			"phenomenon": phenom,
			"phenomenon_label": phenom_label,
		}
		weather_by_day[day_s] = day_info

		if rained:
			rain_days.append(day_s)
			if on_rain_water is Callable and (on_rain_water as Callable).is_valid():
				(on_rain_water as Callable).call(day_s, day_info)
			elif world_session != null and ("garden" in world_session) and world_session.garden is Dictionary:
				watered_plants_total += _apply_rain_watering_to_garden_dict(world_session.garden, day_s)

		var seeds: Array[String] = compute_daily_seed_rotation(day_s, world_seed, season)
		shop_seeds_by_day[day_s] = seeds
		latest_shop_seeds = seeds
		if on_shop_rotate is Callable and (on_shop_rotate as Callable).is_valid():
			(on_shop_rotate as Callable).call(day_s, seeds, day_info)

		if on_garden_day is Callable and (on_garden_day as Callable).is_valid():
			(on_garden_day as Callable).call(day_s, day_info)
		if on_forage_day is Callable and (on_forage_day as Callable).is_valid():
			(on_forage_day as Callable).call(day_s, day_info)
		if on_day_crossed is Callable and (on_day_crossed as Callable).is_valid():
			(on_day_crossed as Callable).call(day_s, day_info)

		var summary_text: String = "第%d日：%s" % [day_s, w_label]
		if rained:
			summary_text += "，雨水浇灌了露天花草"
		if not phenom_label.is_empty():
			summary_text += "，出现了%s" % phenom_label
		full_summaries.append({
			"day_serial": day_s,
			"civil_day_key": day_key,
			"season": season,
			"weather_id": summary_w,
			"weather_label": w_label,
			"rained": rained,
			"phenomenon": phenom,
			"phenomenon_label": phenom_label,
			"summary_zh": summary_text,
			"source": "offline_catchup",
		})

	# Range-level callbacks for batch services (e.g., ValleyGardenService.advance_day_range)
	var on_garden_range: Variant = callbacks.get("on_garden_range", null)
	if on_garden_range is Callable and (on_garden_range as Callable).is_valid():
		(on_garden_range as Callable).call(first_day_serial, last_day_serial, weather_by_day)
	var on_forage_range: Variant = callbacks.get("on_forage_range", null)
	if on_forage_range is Callable and (on_forage_range as Callable).is_valid():
		(on_forage_range as Callable).call(first_day_serial, last_day_serial, weather_by_day)
	var on_mail_delivery: Variant = callbacks.get("on_mail_delivery", null)
	if on_mail_delivery is Callable and (on_mail_delivery as Callable).is_valid():
		(on_mail_delivery as Callable).call(first_day_serial, last_day_serial, weather_by_day, latest_shop_seeds, full_summaries)

	# Persist shop daily seed rotation ONLY (NEVER touch or restock resident stalls)
	if world_session != null and ("economy" in world_session) and world_session.economy is Dictionary:
		var econ: Dictionary = world_session.economy
		econ["shop_daily_seeds"] = latest_shop_seeds.duplicate()
		econ["shop_rotation_day"] = last_day_serial

	# Grant capped daily allowance & resident stipends strictly via ValleyEconomy with last_allowance_day_serial idempotency.
	var capped_days: int = mini(total_days, MAX_OFFLINE_ALLOWANCE_DAYS)
	var allowance_granted: Dictionary = {
		"days_credited": 0,
		"days_requested": total_days,
		"capped": total_days > MAX_OFFLINE_ALLOWANCE_DAYS,
		"granted": false,
		"player_amount": 0,
		"resident_amounts": {},
	}
	var on_grant_allowance: Variant = callbacks.get("on_grant_allowance", null)
	if on_grant_allowance is Callable and (on_grant_allowance as Callable).is_valid():
		var custom_res: Variant = (on_grant_allowance as Callable).call(last_day_serial, resident_ids, capped_days)
		if custom_res is Dictionary:
			allowance_granted = (custom_res as Dictionary).duplicate(true)
			allowance_granted["days_credited"] = int(allowance_granted.get("days_paid", capped_days))
			allowance_granted["days_requested"] = total_days
			allowance_granted["capped"] = total_days > MAX_OFFLINE_ALLOWANCE_DAYS
	elif world_session != null:
		var econ_mod: Variant = null
		if world_session.has_method("get_gameplay_module"):
			econ_mod = world_session.call("get_gameplay_module", "economy")
		var econ_dict: Dictionary = world_session.economy if ("economy" in world_session and world_session.economy is Dictionary) else {}
		var prev_allow_day: int = maxi(
			int(econ_dict.get("last_allowance_day_serial", 0)),
			int(econ_dict.get("last_allowance_day", 0))
		)
		if econ_mod != null and econ_mod.has_method("grant_daily_allowance"):
			if "last_allowance_day" in econ_mod:
				econ_mod.last_allowance_day = maxi(int(econ_mod.last_allowance_day), prev_allow_day)
			var g_res: Dictionary = econ_mod.call("grant_daily_allowance", last_day_serial, resident_ids, capped_days)
			var payouts: Dictionary = g_res.get("payouts", {}) if g_res.get("payouts", null) is Dictionary else {}
			var days_paid: int = int(g_res.get("days_paid", 0))
			var res_amts: Dictionary = {}
			for pk in payouts.keys():
				var pks := String(pk)
				if pks != "player":
					res_amts[pks] = int(payouts[pk])
			allowance_granted = {
				"days_credited": days_paid,
				"days_requested": total_days,
				"capped": total_days > MAX_OFFLINE_ALLOWANCE_DAYS,
				"granted": bool(g_res.get("granted", false)),
				"reason": String(g_res.get("reason", "")),
				"player_amount": int(payouts.get("player", 0)),
				"resident_amounts": res_amts,
			}
			if "economy" in world_session and world_session.economy is Dictionary and econ_mod.has_method("export_state"):
				var exp_e: Dictionary = econ_mod.call("export_state")
				for ek in exp_e.keys():
					world_session.economy[ek] = exp_e[ek]
				world_session.economy["last_allowance_day_serial"] = int(exp_e.get("last_allowance_day", last_day_serial))
		elif "economy" in world_session and world_session.economy is Dictionary:
			var econ_inst = Economy.new()
			var seed_state: Dictionary = econ_dict.duplicate(true)
			if prev_allow_day > 0:
				seed_state["last_allowance_day"] = prev_allow_day
			if not seed_state.is_empty():
				econ_inst.import_state(seed_state)
			# Preserve explicit starter wallets if provided in world_session.economy
			if econ_dict.has("wallets") and econ_dict["wallets"] is Dictionary:
				econ_inst.wallets.clear()
				for wk in (econ_dict["wallets"] as Dictionary).keys():
					econ_inst.wallets[String(wk).strip_edges().to_lower()] = maxi(0, int((econ_dict["wallets"] as Dictionary)[wk]))
			var g_res2: Dictionary = econ_inst.grant_daily_allowance(last_day_serial, resident_ids, capped_days)
			var payouts2: Dictionary = g_res2.get("payouts", {}) if g_res2.get("payouts", null) is Dictionary else {}
			var days_paid2: int = int(g_res2.get("days_paid", 0))
			var res_amts2: Dictionary = {}
			for pk2 in payouts2.keys():
				var pks2 := String(pk2)
				if pks2 != "player":
					res_amts2[pks2] = int(payouts2[pk2])
			allowance_granted = {
				"days_credited": days_paid2,
				"days_requested": total_days,
				"capped": total_days > MAX_OFFLINE_ALLOWANCE_DAYS,
				"granted": bool(g_res2.get("granted", false)),
				"reason": String(g_res2.get("reason", "")),
				"player_amount": int(payouts2.get("player", 0)),
				"resident_amounts": res_amts2,
			}
			var exp_e2: Dictionary = econ_inst.export_state()
			for ek2 in exp_e2.keys():
				world_session.economy[ek2] = exp_e2[ek2]
			world_session.economy["last_allowance_day_serial"] = int(exp_e2.get("last_allowance_day", prev_allow_day))

	# Condense multi-day offline summaries to 3..7 days
	var target_window: int = clampi(
		int(callbacks.get("condense_days", DEFAULT_CONDENSED_SUMMARY_DAYS)),
		MIN_CONDENSED_SUMMARY_DAYS,
		MAX_CONDENSED_SUMMARY_DAYS
	)
	var condensed_summary: Array[Dictionary] = []
	var omitted_earlier: int = 0
	if full_summaries.size() <= MAX_CONDENSED_SUMMARY_DAYS:
		condensed_summary = full_summaries
	else:
		omitted_earlier = full_summaries.size() - target_window
		condensed_summary = full_summaries.slice(omitted_earlier, full_summaries.size())

	return {
		"ok": true,
		"days_processed": total_days,
		"first_day_serial": first_day_serial,
		"last_day_serial": last_day_serial,
		"rain_days": rain_days,
		"watered_plants_total": watered_plants_total,
		"weather_by_day": weather_by_day,
		"shop_seeds_by_day": shop_seeds_by_day,
		"latest_shop_seeds": latest_shop_seeds,
		"allowance_granted": allowance_granted,
		"condensed_summary": condensed_summary,
		"condensed_from_days": total_days,
		"omitted_earlier_days": omitted_earlier,
		"stall_restocked": false,
	}


static func _apply_rain_watering_to_garden_dict(garden_dict: Dictionary, day_serial: int) -> int:
	var plots_dict: Dictionary = garden_dict.get("plots", {}) if garden_dict.get("plots", null) is Dictionary else {}
	var plants_v: Variant = garden_dict.get("plants", null)
	var watered: int = 0
	if plants_v is Dictionary:
		for pk in (plants_v as Dictionary).keys():
			var p_entry: Variant = (plants_v as Dictionary)[pk]
			if p_entry is Dictionary:
				watered += _water_outdoor_plant_entry(p_entry as Dictionary, plots_dict, day_serial)
	elif plants_v is Array:
		for p_entry in (plants_v as Array):
			if p_entry is Dictionary:
				watered += _water_outdoor_plant_entry(p_entry as Dictionary, plots_dict, day_serial)
	return watered


static func _water_outdoor_plant_entry(plant: Dictionary, plots_dict: Dictionary, day_serial: int) -> int:
	if bool(plant.get("indoor", false)) or bool(plant.get("covered", false)):
		return 0
	var sc_path: String = String(plant.get("scene_path", ""))
	if sc_path.begins_with("interior://") or ("indoor" in sc_path):
		return 0
	var plot_uid: String = String(plant.get("plot_uid", "")).strip_edges()
	if not plot_uid.is_empty() and plots_dict.has(plot_uid) and plots_dict[plot_uid] is Dictionary:
		var plot_d: Dictionary = plots_dict[plot_uid]
		if bool(plot_d.get("indoor", false)) or bool(plot_d.get("covered", false)):
			return 0
		var plot_sc: String = String(plot_d.get("scene_path", ""))
		if plot_sc.begins_with("interior://") or ("indoor" in plot_sc):
			return 0
	plant["last_watered_day"] = day_serial
	plant["wilted"] = false
	return 1
