extends RefCounted
## Mai Valley · Deterministic Pure-Function Weather, Season & Natural Phenomena Model
## Preload-friendly RefCounted module; supports closed-form offline evaluation, intraday clear<->rain
## transitions, north/south real-calendar seasons, and 4 generous-window natural phenomena.

const WEATHER_ALGO_VERSION: int = 1

const WEATHER_CLEAR: String = "clear_pollen"
const WEATHER_CLEAR_WINTER: String = "clear_winter"
const WEATHER_AUTUMN: String = "falling_leaves"
const WEATHER_RAIN: String = "summer_rain"
const WEATHER_SNOW: String = "soft_snow"

const PHENOMENON_LABELS: Dictionary = {
	"rainbow": "雨后彩虹",
	"meteor_shower": "流星雨",
	"fireflies": "萤火虫夜",
	"first_snow": "初雪",
}

const WEATHER_LABELS: Dictionary = {
	"clear_pollen": "晴朗",
	"clear_winter": "冬日晴空",
	"falling_leaves": "秋风落叶",
	"summer_rain": "阵雨",
	"soft_snow": "降雪",
}

const SEASON_BIOMES: Dictionary = {
	"spring": "meadow_summer",
	"summer": "meadow_summer",
	"autumn": "autumn_ochre",
	"winter": "misty_coast",
}

const SEASON_PRECIP_CHANCE: Dictionary = {
	"spring": 0.36,
	"summer": 0.34,
	"autumn": 0.28,
	"winter": 0.38,
}

const BUILDUP_SEC: int = 1200 # 20 min cloud buildup before rain
const DRYING_SEC: int = 2700 # 45 min wet drying after rain
const RAINBOW_DURATION_SEC: int = 2700 # 45 min generous rainbow window (30-60m)
const EDGE_RAMP_SEC: int = 360 # 6 min rain onset/fade edge
const DAY_SECONDS: int = 86400
const DAY_BOUNDARY_SEC: int = 18000 # 05:00:00 game-day boundary

static var _day_plan_cache: Dictionary = {}
static var _day_plan_cache_order: Array[String] = []
const _DAY_PLAN_CACHE_MAX: int = 8


static func month_from_day_key(day_key: int) -> int:
	# civil_day_key = floor((local_sec - 18000) / 86400.0) -> midday of that game day is day_key * 86400 + 43200
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(day_key * DAY_SECONDS + 43200)
	return clampi(int(dt.get("month", 1)), 1, 12)


static func _resolve_target_month(base_day_key: int, target_day_key: int, requested_month: int) -> int:
	if requested_month <= 0:
		return month_from_day_key(target_day_key)
	# If caller passed a real calendar month matching base_day_key, derive target_day_key's exact calendar month
	# so month boundaries (e.g., Feb 28 -> Mar 1 at 05:00) transition accurately in forecasts.
	if base_day_key >= 10000 and requested_month == month_from_day_key(base_day_key):
		return month_from_day_key(target_day_key)
	return clampi(requested_month, 1, 12)


static func _hash_unit(a: int, b: int, c: int) -> float:
	var h: int = ((a * 73856093) ^ (b * 19349663) ^ (c * 83492791)) & 0x7FFFFFFF
	h = ((h ^ (h >> 15)) * 0x2C1B3C6D) & 0x7FFFFFFF
	h = ((h ^ (h >> 12)) * 0x297A2D39) & 0x7FFFFFFF
	h = (h ^ (h >> 15)) & 0x7FFFFFFF
	return float(h) / 2147483647.0


static func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	if edge1 <= edge0:
		return 1.0 if x >= edge1 else 0.0
	var t: float = clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func season_for_month(month: int, hemisphere: String = "north") -> String:
	var m: int = ((month - 1) % 12) + 1
	if m <= 0:
		m += 12
	var hemi: String = hemisphere.strip_edges().to_lower()
	if hemi == "south":
		m = ((m + 5) % 12) + 1
	if m >= 3 and m <= 5:
		return "spring"
	if m >= 6 and m <= 8:
		return "summer"
	if m >= 9 and m <= 11:
		return "autumn"
	return "winter"


static func biome_for_season(season: String) -> String:
	return String(SEASON_BIOMES.get(season, "meadow_summer"))


static func is_early_winter_month(month: int, hemisphere: String = "north") -> bool:
	var m: int = ((month - 1) % 12) + 1
	if m <= 0:
		m += 12
	var hemi: String = hemisphere.strip_edges().to_lower()
	return (m == 6) if hemi == "south" else (m == 12)


static func base_weather_for_season(season: String) -> String:
	return WEATHER_AUTUMN if season == "autumn" else WEATHER_CLEAR


static func _is_snow_day_raw(day_key: int, hemisphere: String, weather_seed: int, month: int) -> bool:
	var season: String = season_for_month(month, hemisphere)
	if season != "winter":
		return false
	var chance: float = float(SEASON_PRECIP_CHANCE.get("winter", 0.38))
	return _hash_unit(day_key, weather_seed, 101) < chance


static func _is_first_snow_of_early_winter(day_key: int, hemisphere: String, weather_seed: int, month: int) -> bool:
	if not is_early_winter_month(month, hemisphere):
		return false
	var dom: int = 1
	if day_key >= 10000 and month == month_from_day_key(day_key):
		var dt: Dictionary = Time.get_datetime_dict_from_unix_time(day_key * DAY_SECONDS + 43200)
		dom = clampi(int(dt.get("day", 1)), 1, 31)
	else:
		dom = posmod(day_key, 30) + 1
	for back in range(1, dom):
		var prev_k: int = day_key - back
		var prev_m: int = _resolve_target_month(day_key, prev_k, month)
		if not is_early_winter_month(prev_m, hemisphere):
			break
		if _is_snow_day_raw(prev_k, hemisphere, weather_seed, prev_m):
			return false
	return true


static func _compute_day_plan(day_key: int, hemisphere: String, weather_seed: int, month: int) -> Dictionary:
	var cache_key := "%d|%s|%d|%d" % [day_key, hemisphere.strip_edges().to_lower(), weather_seed, month]
	if _day_plan_cache.has(cache_key):
		return _day_plan_cache[cache_key] as Dictionary
	var season: String = season_for_month(month, hemisphere)
	var biome_id: String = biome_for_season(season)
	var base_w: String = base_weather_for_season(season)

	var r_precip: float = _hash_unit(day_key, weather_seed, 101)
	var r_start: float = _hash_unit(day_key, weather_seed, 202)
	var r_dur: float = _hash_unit(day_key, weather_seed, 303)
	var r_intensity: float = _hash_unit(day_key, weather_seed, 404)
	var r_base_cover: float = _hash_unit(day_key, weather_seed, 505)
	var r_base_wind: float = _hash_unit(day_key, weather_seed, 606)
	var r_rainbow: float = _hash_unit(day_key, weather_seed, 707)
	var r_meteor: float = _hash_unit(day_key, weather_seed, 808)
	var r_firefly: float = _hash_unit(day_key, weather_seed, 909)

	var chance: float = float(SEASON_PRECIP_CHANCE.get(season, 0.34))
	var has_precip: bool = r_precip < chance
	var early_winter: bool = is_early_winter_month(month, hemisphere)
	var is_snow: bool = (season == "winter") and has_precip
	var is_rain: bool = (season != "winter") and has_precip

	var precip_start_sec: int = -1
	var precip_end_sec: int = -1
	var peak_rain: float = 0.0
	if has_precip:
		# Place precipitation start in 07:00..17:00 (25200..61200) on 5-min grid
		var start_slots: int = int(floor(r_start * 120.0)) # 0..119 * 300s = 0..35700s
		precip_start_sec = 25200 + start_slots * 300
		var dur_slots: int = 18 + int(floor(r_dur * 30.0)) # 1.5h..4.0h
		precip_end_sec = mini(precip_start_sec + dur_slots * 300, 79200)
		peak_rain = lerpf(0.76, 1.0, r_intensity) if is_rain else 0.0

	var has_rainbow: bool = is_rain and precip_end_sec >= 25200 and precip_end_sec <= 63000 and r_rainbow < 0.55
	var rainbow_start_sec: int = precip_end_sec if has_rainbow else -1
	var rainbow_end_sec: int = (precip_end_sec + RAINBOW_DURATION_SEC) if has_rainbow else -1

	var has_first_snow: bool = is_snow and early_winter and _is_first_snow_of_early_winter(day_key, hemisphere, weather_seed, month)
	var has_fireflies: bool = (season == "summer") and (r_firefly < 0.45) and (not is_rain or precip_end_sec <= 68400)
	var has_meteor_shower: bool = (not has_precip or precip_end_sec <= 68400) and (r_meteor < 0.14)

	var primary_phenom: String = ""
	if has_first_snow:
		primary_phenom = "first_snow"
	elif has_rainbow:
		primary_phenom = "rainbow"
	elif has_meteor_shower:
		primary_phenom = "meteor_shower"
	elif has_fireflies:
		primary_phenom = "fireflies"

	var plan := {
		"day_key": day_key,
		"season": season,
		"biome_id": biome_id,
		"base_weather": base_w,
		"has_precip": has_precip,
		"is_rain": is_rain,
		"is_snow": is_snow,
		"precip_start_sec": precip_start_sec,
		"precip_end_sec": precip_end_sec,
		"peak_rain": peak_rain,
		"base_cover": lerpf(0.05, 0.22, r_base_cover),
		"base_wind": lerpf(0.08, 0.24, r_base_wind),
		"has_rainbow": has_rainbow,
		"rainbow_start_sec": rainbow_start_sec,
		"rainbow_end_sec": rainbow_end_sec,
		"has_first_snow": has_first_snow,
		"has_fireflies": has_fireflies,
		"has_meteor_shower": has_meteor_shower,
		"primary_phenomenon": primary_phenom,
	}
	if _day_plan_cache_order.size() >= _DAY_PLAN_CACHE_MAX:
		var evict_k: String = _day_plan_cache_order.pop_front()
		_day_plan_cache.erase(evict_k)
	_day_plan_cache[cache_key] = plan
	_day_plan_cache_order.append(cache_key)
	return plan


static func _summary_from_plan(plan: Dictionary) -> Dictionary:
	var summary_weather: String = String(plan["base_weather"])
	if bool(plan["is_snow"]):
		summary_weather = WEATHER_SNOW
	elif bool(plan["is_rain"]):
		summary_weather = WEATHER_RAIN
	var phenom: String = String(plan["primary_phenomenon"])
	return {
		"day_key": int(plan["day_key"]),
		"season": String(plan["season"]),
		"biome_id": String(plan["biome_id"]),
		"weather_id": summary_weather,
		"summary_label": String(WEATHER_LABELS.get(summary_weather, "晴朗")),
		"will_rain": bool(plan["is_rain"]),
		"will_snow": bool(plan["is_snow"]),
		"precip_start_sec": int(plan["precip_start_sec"]),
		"precip_end_sec": int(plan["precip_end_sec"]),
		"phenomenon": phenom,
		"phenomenon_label": String(PHENOMENON_LABELS.get(phenom, "")),
	}


func day_has_rain(day_key: int, hemisphere: String, weather_seed: int, month: int) -> bool:
	var plan: Dictionary = _compute_day_plan(day_key, hemisphere, weather_seed, month)
	return bool(plan["is_rain"])


func get_day_plan(day_key: int, hemisphere: String, weather_seed: int, month: int) -> Dictionary:
	return _compute_day_plan(day_key, hemisphere, weather_seed, month).duplicate()


func get_forecast(day_key: int, hemisphere: String, weather_seed: int, month: int, days_ahead: int = 3) -> Array[Dictionary]:
	var count: int = clampi(days_ahead, 1, 14)
	var out: Array[Dictionary] = []
	for offset in range(1, count + 1):
		var target_key: int = day_key + offset
		var target_month: int = _resolve_target_month(day_key, target_key, month)
		var plan: Dictionary = _compute_day_plan(target_key, hemisphere, weather_seed, target_month)
		out.append(_summary_from_plan(plan))
	return out


func weather_at_local_sec(local_sec: int, hemisphere: String, weather_seed: int) -> Dictionary:
	# Unified 05:00 AM civil-day & month boundary: effective_unix = local_sec - 5 * 3600
	var day_key: int = int(floor(float(local_sec - DAY_BOUNDARY_SEC) / float(DAY_SECONDS)))
	var game_month: int = month_from_day_key(day_key)
	var second_of_day: int = posmod(local_sec, DAY_SECONDS)
	return weather_at(day_key, second_of_day, hemisphere, weather_seed, game_month)


func weather_at(day_key: int, second_of_day: int, hemisphere: String, weather_seed: int, month: int) -> Dictionary:
	var sec: int = posmod(second_of_day, 86400)
	var sec_f: float = float(sec)
	var eff_month: int = month if month > 0 else month_from_day_key(day_key)
	var plan: Dictionary = _compute_day_plan(day_key, hemisphere, weather_seed, eff_month)

	var season: String = String(plan["season"])
	var biome_id: String = String(plan["biome_id"])
	var base_w: String = String(plan["base_weather"])
	var weather_id: String = base_w

	var rain: float = 0.0
	var wet: float = 0.0
	var cover: float = float(plan["base_cover"])
	var wind: float = float(plan["base_wind"])

	if bool(plan["has_precip"]):
		var p_start: float = float(int(plan["precip_start_sec"]))
		var p_end: float = float(int(plan["precip_end_sec"]))
		var buildup_start: float = p_start - float(BUILDUP_SEC)
		var dry_end: float = p_end + float(DRYING_SEC)

		var cover_wave: float = _smoothstep(buildup_start, p_start, sec_f) * (1.0 - _smoothstep(p_end, dry_end, sec_f))
		var wind_wave: float = _smoothstep(buildup_start + 300.0, p_start + 300.0, sec_f) * (1.0 - _smoothstep(p_end - 300.0, dry_end - 600.0, sec_f))

		if bool(plan["is_rain"]):
			var rain_env: float = _smoothstep(p_start, p_start + float(EDGE_RAMP_SEC), sec_f) * (1.0 - _smoothstep(p_end - float(EDGE_RAMP_SEC), p_end, sec_f))
			if sec_f > p_start and sec_f < p_end:
				rain = clampf(rain_env * float(plan["peak_rain"]), 0.0, 1.0)
				if rain > 0.001:
					weather_id = WEATHER_RAIN
			else:
				rain = 0.0
			wet = clampf(_smoothstep(p_start, p_start + 900.0, sec_f) * (1.0 - _smoothstep(p_end, dry_end, sec_f)), 0.0, 1.0)
			cover = clampf(maxf(cover, lerpf(cover, 0.86, cover_wave)), 0.0, 1.0)
			wind = clampf(maxf(wind, lerpf(wind, 0.68, wind_wave)), 0.0, 1.0)
		elif bool(plan["is_snow"]):
			if sec_f >= p_start and sec_f <= p_end:
				weather_id = WEATHER_SNOW
			cover = clampf(maxf(cover, lerpf(cover, 0.72, cover_wave)), 0.0, 1.0)
			wind = clampf(maxf(wind, lerpf(wind, 0.42, wind_wave)), 0.0, 1.0)

	# Evaluate active natural phenomenon at this exact second_of_day
	var phenomenon: String = ""
	if bool(plan["has_first_snow"]) and weather_id == WEATHER_SNOW:
		phenomenon = "first_snow"
	elif bool(plan["has_rainbow"]) and rain <= 0.01 and sec > int(plan["rainbow_start_sec"]) and sec <= int(plan["rainbow_end_sec"]):
		phenomenon = "rainbow"
	elif bool(plan["has_meteor_shower"]) and rain <= 0.01 and weather_id != WEATHER_SNOW and (sec >= 72000 or sec < 14400):
		phenomenon = "meteor_shower"
	elif bool(plan["has_fireflies"]) and rain <= 0.01 and sec >= 70200 and sec <= 84600:
		phenomenon = "fireflies"

	var next_month: int = _resolve_target_month(day_key, day_key + 1, eff_month)
	var next_plan: Dictionary = _compute_day_plan(day_key + 1, hemisphere, weather_seed, next_month)
	var forecast_next: Dictionary = _summary_from_plan(next_plan)

	return {
		"weather_version": WEATHER_ALGO_VERSION,
		"weather_id": weather_id,
		"season": season,
		"biome_id": biome_id,
		"rain": snappedf(rain, 0.001),
		"wet": snappedf(wet, 0.001),
		"cover": snappedf(cover, 0.001),
		"wind": snappedf(wind, 0.001),
		"phenomenon": phenomenon,
		"phenomenon_label": String(PHENOMENON_LABELS.get(phenomenon, "")),
		"forecast_next_day": forecast_next,
	}
