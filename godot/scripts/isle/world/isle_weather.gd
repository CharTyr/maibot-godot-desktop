extends RefCounted
class_name IsleWeather
## Pure stateless deterministic island weather & 19:00-04:59 meteor schedule.
## Strictly decoupled from M2 IsleFishing.is_raining so M2 determinism NEVER drifts!

const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")

const NIGHT_WINDOW_SEC: float = 36000.0 # 19:00 -> 05:00 (10 hours = 36,000s in same 05:00 game day)
const DEFAULT_WISH_WINDOW_SEC: float = 2.5
const _MAX_CACHE_ENTRIES: int = 16

# G8 Analytic Lunar Phase & Semidiurnal Tide + ValleyWeatherModel Intraday Curves (0 new save fields!)
const SYNODIC_MONTH: float = 29.530588
const SYNODIC_MONTH_SEC: float = 2551442.8032 # SYNODIC_MONTH * 86400.0
const LUNAR_ANCHOR_SEC: int = 1771329600 # 2026-02-17 12:00:00 (2026 Lunar New Year New Moon)
const FULL_MOON_HALF_WIDTH: float = 0.055 # ~3.2 days around phase 0.50
const M2_PERIOD_SEC: float = 44714.0 # 12h 25m 14s semidiurnal tide so evening players experience all tides
const LOW_TIDE_THRESHOLD: float = -0.55
const HIGH_TIDE_THRESHOLD: float = 0.55

const BUILDUP_SEC: int = 1200 # 20 min cloud buildup before precipitation
const DRYING_SEC: int = 2700 # 45 min wet drying after liquid rain
const RAINBOW_DURATION_SEC: int = 2700 # 45 min post-rain rainbow window
const EDGE_RAMP_SEC: int = 360 # 6 min onset/fade ramp
const DAY_SECONDS: int = 86400
const DAY_BOUNDARY_SEC: int = 18000 # 05:00 game-day boundary

static var _day_cache: Dictionary = {} # "seed|dk|hemi" -> Dictionary (internal, read-only)
static var _meteor_cache: Dictionary = {} # "seed|dk|hemi" -> PackedFloat32Array (sorted)
static var _intraday_cache: Dictionary = {} # "seed|dk|hemi" -> Dictionary (separate "weather_intraday" stream)


static func clear_cache() -> void:
	_day_cache.clear()
	_meteor_cache.clear()
	_intraday_cache.clear()


static func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	if edge1 <= edge0:
		return 1.0 if x >= edge1 else 0.0
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _cache_key(world_seed: int, dk: int, hemisphere: String) -> String:
	return "%d|%d|%s" % [world_seed, dk, hemisphere]


static func _is_winter_for_dk(dk: int, hemisphere: String = "north") -> bool:
	var dt := IsleClockScript.get_game_day_datetime(dk)
	var m := int(dt.get("month", 6))
	if hemisphere == "south":
		return m in [6, 7, 8]
	return m in [12, 1, 2]


static func _day_cached(world_seed: int, dk: int, hemisphere: String = "north") -> Dictionary:
	var key := _cache_key(world_seed, dk, hemisphere)
	if _day_cache.has(key):
		return _day_cache[key] as Dictionary
	var rng := IsleRngScript.for_stream(world_seed, "weather_day", dk, hemisphere)
	var roll := rng.randi_range(0, 99)
	var sky := "clear"
	var precip := ""
	if roll < 18:
		sky = "rain"
		precip = "snow" if _is_winter_for_dk(dk, hemisphere) else "rain"
	elif roll < 38:
		sky = "cloudy"
	elif roll < 64:
		sky = "partly"
	else:
		sky = "clear"

	var night_clear := (sky == "clear" or (sky == "partly" and rng.randi_range(0, 99) < 55))
	var meteor := 0
	if night_clear:
		var mroll := rng.randi_range(0, 99)
		if mroll < 16:
			meteor = 2 # Heavy meteor shower!
		elif mroll < 52:
			meteor = 1 # Light/sparse shooting stars
	var info := {
		"sky": sky,
		"precipitation": precip,
		"is_precipitating": not precip.is_empty(),
		"night_clear": night_clear,
		"meteor": meteor,
	}
	if _day_cache.size() >= _MAX_CACHE_ENTRIES:
		_day_cache.clear()
	_day_cache[key] = info
	return info


static func day(world_seed: int, dk: int, hemisphere: String = "north") -> Dictionary:
	## Deterministic daily sky & meteor profile for game-day `dk`.
	## meteor: 0 = none, 1 = sparse clear-night shooting stars, 2 = heavy meteor shower (~60-90 stars).
	return _day_cached(world_seed, dk, hemisphere).duplicate()


static func is_precipitating(world_seed: int, dk: int, hemisphere: String = "north") -> bool:
	var d := _day_cached(world_seed, dk, hemisphere)
	return bool(d.get("is_precipitating", false)) or String(d.get("sky", "")) in ["rain", "snow"]


static func _meteors_packed(world_seed: int, dk: int, hemisphere: String = "north") -> PackedFloat32Array:
	var key := _cache_key(world_seed, dk, hemisphere)
	if _meteor_cache.has(key):
		return _meteor_cache[key] as PackedFloat32Array
	var info := _day_cached(world_seed, dk, hemisphere)
	var tier := int(info.get("meteor", 0))
	var packed := PackedFloat32Array()
	if tier > 0:
		var out: Array[float] = []
		var rng := IsleRngScript.for_stream(world_seed, "weather_meteors", dk, hemisphere)
		var clusters := rng.randi_range(16, 22) if tier == 2 else rng.randi_range(4, 6)
		var stride := (NIGHT_WINDOW_SEC - 120.0) / float(maxi(1, clusters))
		for c_i in range(clusters):
			var base_t := 25.0 + float(c_i) * stride + rng.randf_range(0.0, maxf(10.0, stride * 0.55))
			var burst := rng.randi_range(3, 5) if tier == 2 else rng.randi_range(2, 4)
			var cur_t := base_t
			for _b in range(burst):
				if cur_t < NIGHT_WINDOW_SEC - 5.0:
					out.append(snappedf(cur_t, 0.1))
				cur_t += rng.randf_range(1.6, 2.9)
		out.sort()
		packed.resize(out.size())
		for i in range(out.size()):
			packed[i] = out[i]
	if _meteor_cache.size() >= _MAX_CACHE_ENTRIES:
		_meteor_cache.clear()
	_meteor_cache[key] = packed
	return packed


static func meteors(world_seed: int, dk: int, hemisphere: String = "north") -> Array[float]:
	## Returns sorted timestamps in seconds since 19:00 (0.0 .. 35995.0) for all shooting stars on `dk`.
	## Heavy shower (meteor==2): ~60-90 stars in clusters of 3-5; Sparse (meteor==1): ~12-20 stars.
	var packed := _meteors_packed(world_seed, dk, hemisphere)
	var out: Array[float] = []
	out.resize(packed.size())
	for i in range(packed.size()):
		out[i] = packed[i]
	return out


static func sec_since_1900(hour: int, minute: int, second: int = 0) -> float:
	## Maps wall clock inside 19:00..04:59 into [0.0, 36000.0); returns -1.0 outside night window.
	var h := posmod(hour, 24)
	if h >= 19:
		return float((h - 19) * 3600 + clampi(minute, 0, 59) * 60 + clampi(second, 0, 59))
	if h < 5:
		return float((h + 5) * 3600 + clampi(minute, 0, 59) * 60 + clampi(second, 0, 59))
	return -1.0


static func active_meteor_at(world_seed: int, dk: int, sec_from_1900: float, window_s: float = DEFAULT_WISH_WINDOW_SEC, hemisphere: String = "north") -> int:
	## Returns the latest meteor index currently inside `[t, t + window_s]`, or -1 if none (O(log N), 0 allocs).
	if sec_from_1900 < 0.0:
		return -1
	var list := _meteors_packed(world_seed, dk, hemisphere)
	var n := list.size()
	if n == 0 or sec_from_1900 < list[0]:
		return -1
	# Binary search for the largest index `idx` with `list[idx] <= sec_from_1900`
	var lo := 0
	var hi := n - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if list[mid] <= sec_from_1900:
			lo = mid
		else:
			hi = mid - 1
	if sec_from_1900 <= list[lo] + window_s:
		return lo
	return -1


static func is_raining_liquid_day(world_seed: int, dk: int, hemisphere: String = "north") -> bool:
	var d := _day_cached(world_seed, dk, hemisphere)
	return String(d.get("precipitation", "")) == "rain"


static func is_snowing_day(world_seed: int, dk: int, hemisphere: String = "north") -> bool:
	var d := _day_cached(world_seed, dk, hemisphere)
	return String(d.get("precipitation", "")) == "snow"


static func lunar_state_at(local_sec: int) -> Dictionary:
	## Analytic synodic lunar cycle (29.530588 days, anchored to 2026-02-17 Lunar New Year New Moon).
	var phase := fposmod(float(local_sec - LUNAR_ANCHOR_SEC) / SYNODIC_MONTH_SEC, 1.0)
	var illum := 0.5 * (1.0 - cos(phase * TAU))
	var full := absf(phase - 0.5) <= FULL_MOON_HALF_WIDTH
	var pname := "new_moon"
	var pzh := "新月"
	if phase < 0.0625 or phase >= 0.9375:
		pname = "new_moon"
		pzh = "新月"
	elif phase < 0.1875:
		pname = "waxing_crescent"
		pzh = "峨眉月"
	elif phase < 0.3125:
		pname = "first_quarter"
		pzh = "上弦月"
	elif phase < 0.5 - FULL_MOON_HALF_WIDTH:
		pname = "waxing_gibbous"
		pzh = "盈凸月"
	elif phase <= 0.5 + FULL_MOON_HALF_WIDTH:
		pname = "full_moon"
		pzh = "满月"
	elif phase < 0.6875:
		pname = "waning_gibbous"
		pzh = "亏凸月"
	elif phase < 0.8125:
		pname = "last_quarter"
		pzh = "下弦月"
	else:
		pname = "waning_crescent"
		pzh = "残月"
	return {
		"moon_phase": snappedf(phase, 0.0001),
		"moon_illumination": snappedf(illum, 0.0001),
		"is_full_moon": full,
		"moon_phase_name": pname,
		"moon_phase_zh": pzh,
	}


static func tide_state_at(local_sec: int, is_lake: bool = false) -> Dictionary:
	## Analytic M2 semidiurnal tide (44,714s = 12h 25m 14s so evening players experience both low & high tides).
	if is_lake:
		return {
			"tide_level": 0.0,
			"tide_phase": 0.0,
			"is_low_tide": false,
			"is_high_tide": false,
			"tide_trend": "calm",
		}
	var tphase := fposmod(float(local_sec - LUNAR_ANCHOR_SEC) / M2_PERIOD_SEC, 1.0)
	var tlevel := sin(tphase * TAU)
	var ttrend := "rising" if cos(tphase * TAU) >= 0.0 else "falling"
	return {
		"tide_level": snappedf(tlevel, 0.0001),
		"tide_phase": snappedf(tphase, 0.0001),
		"is_low_tide": tlevel <= LOW_TIDE_THRESHOLD,
		"is_high_tide": tlevel >= HIGH_TIDE_THRESHOLD,
		"tide_trend": ttrend,
	}


static func _intraday_plan_cached(world_seed: int, dk: int, hemisphere: String = "north") -> Dictionary:
	## Separate "weather_intraday" RNG stream layered over IsleWeather.day() — NEVER shifts "weather_day" or "weather_meteors"!
	var key := _cache_key(world_seed, dk, hemisphere)
	if _intraday_cache.has(key):
		return _intraday_cache[key] as Dictionary
	var day_info := _day_cached(world_seed, dk, hemisphere)
	var sky := String(day_info.get("sky", "clear"))
	var precip := String(day_info.get("precipitation", ""))
	var is_rain_day := (precip == "rain")
	var is_snow_day := (precip == "snow")
	var has_precip := is_rain_day or is_snow_day
	var season := IsleClockScript.get_season_for_day_key(dk, hemisphere)

	var rng := IsleRngScript.for_stream(world_seed, "weather_intraday", dk, hemisphere)
	var r_start := rng.randf()
	var r_dur := rng.randf()
	var r_intensity := rng.randf()
	var r_base_cover := rng.randf()
	var r_base_wind := rng.randf()
	var r_rainbow := rng.randf()

	var base_cover := lerpf(0.04, 0.16, r_base_cover)
	if sky == "cloudy":
		base_cover = lerpf(0.42, 0.64, r_base_cover)
	elif sky == "partly":
		base_cover = lerpf(0.20, 0.38, r_base_cover)
	elif sky == "rain":
		base_cover = lerpf(0.28, 0.44, r_base_cover)
	var base_wind := lerpf(0.08, 0.24, r_base_wind)

	var precip_start_sec := -1
	var precip_end_sec := -1
	var peak_precip := 0.0
	if has_precip:
		var start_slots := int(floor(r_start * 120.0)) # 07:00..16:55 on 5-min grid (ValleyWeatherModel parity)
		precip_start_sec = 25200 + start_slots * 300
		var dur_slots := 18 + int(floor(r_dur * 30.0)) # 1.5h..4.0h
		precip_end_sec = mini(precip_start_sec + dur_slots * 300, 79200)
		peak_precip = lerpf(0.76, 1.0, r_intensity)

	var has_rainbow := is_rain_day and precip_end_sec >= 25200 and precip_end_sec <= 63000 and r_rainbow < 0.60
	var rainbow_start_sec := precip_end_sec if has_rainbow else -1
	var rainbow_end_sec := (precip_end_sec + RAINBOW_DURATION_SEC) if has_rainbow else -1

	var plan := {
		"day_key": dk,
		"season": season,
		"sky": sky,
		"precipitation": precip,
		"has_precip": has_precip,
		"is_rain_day": is_rain_day,
		"is_snow_day": is_snow_day,
		"precip_start_sec": precip_start_sec,
		"precip_end_sec": precip_end_sec,
		"peak_precip": peak_precip,
		"base_cover": base_cover,
		"base_wind": base_wind,
		"has_rainbow": has_rainbow,
		"rainbow_start_sec": rainbow_start_sec,
		"rainbow_end_sec": rainbow_end_sec,
		"night_clear": bool(day_info.get("night_clear", false)),
		"meteor": int(day_info.get("meteor", 0)),
	}
	if _intraday_cache.size() >= _MAX_CACHE_ENTRIES:
		_intraday_cache.clear()
	_intraday_cache[key] = plan
	return plan


static func sample_at(world_seed: int, local_sec: int, hemisphere: String = "north", is_lake: bool = false) -> Dictionary:
	## Unified G8 intraday weather + lunar + semidiurnal tide + lake mist evaluator (0 save fields, O(1) cached plan).
	var dk := IsleClockScript.day_key_for_local_sec(local_sec)
	var plan := _intraday_plan_cached(world_seed, dk, hemisphere)
	var elapsed_0500 := local_sec - (dk * DAY_SECONDS + DAY_BOUNDARY_SEC)
	var sec_29 := float(DAY_BOUNDARY_SEC + elapsed_0500) # 18000..104399 (05:00..28:59 game day)
	var sec_of_day := posmod(local_sec, DAY_SECONDS)
	var hour_f := float(sec_of_day) / 3600.0

	var season := String(plan["season"])
	var weather_id := "falling_leaves" if season == "autumn" else ("clear_winter" if season == "winter" else "clear_pollen")
	var rain_amount := 0.0
	var snow_amount := 0.0
	var wet := 0.0
	var cover := float(plan["base_cover"])
	var wind := float(plan["base_wind"])

	if bool(plan["has_precip"]):
		var p_start := float(int(plan["precip_start_sec"]))
		var p_end := float(int(plan["precip_end_sec"]))
		var buildup_start := p_start - float(BUILDUP_SEC)
		var dry_end := p_end + float(DRYING_SEC)
		var cover_wave := _smoothstep(buildup_start, p_start, sec_29) * (1.0 - _smoothstep(p_end, dry_end, sec_29))
		var wind_wave := _smoothstep(buildup_start + 300.0, p_start + 300.0, sec_29) * (1.0 - _smoothstep(p_end - 300.0, dry_end - 600.0, sec_29))
		var env := _smoothstep(p_start, p_start + float(EDGE_RAMP_SEC), sec_29) * (1.0 - _smoothstep(p_end - float(EDGE_RAMP_SEC), p_end, sec_29))

		if bool(plan["is_rain_day"]):
			if sec_29 > p_start and sec_29 < p_end:
				rain_amount = clampf(env * float(plan["peak_precip"]), 0.0, 1.0)
				if rain_amount > 0.01:
					weather_id = "summer_rain"
			wet = clampf(_smoothstep(p_start, p_start + 900.0, sec_29) * (1.0 - _smoothstep(p_end, dry_end, sec_29)), 0.0, 1.0)
			cover = clampf(maxf(cover, lerpf(cover, 0.86, cover_wave)), 0.0, 1.0)
			wind = clampf(maxf(wind, lerpf(wind, 0.68, wind_wave)), 0.0, 1.0)
		elif bool(plan["is_snow_day"]):
			if sec_29 > p_start and sec_29 < p_end:
				snow_amount = clampf(env * float(plan["peak_precip"]), 0.0, 1.0)
				if snow_amount > 0.01:
					weather_id = "soft_snow"
			cover = clampf(maxf(cover, lerpf(cover, 0.72, cover_wave)), 0.0, 1.0)
			wind = clampf(maxf(wind, lerpf(wind, 0.42, wind_wave)), 0.0, 1.0)

	var is_raining_liquid := (rain_amount > 0.01)
	var is_snowing := (snow_amount > 0.01)

	var rainbow_mix := 0.0
	if bool(plan["has_rainbow"]) and not is_raining_liquid:
		var rb_start := float(int(plan["rainbow_start_sec"]))
		var rb_end := float(int(plan["rainbow_end_sec"]))
		if sec_29 >= rb_start and sec_29 <= rb_end:
			rainbow_mix = clampf(_smoothstep(rb_start, rb_start + 300.0, sec_29) * (1.0 - _smoothstep(rb_end - 420.0, rb_end, sec_29)), 0.0, 1.0)

	var night_ev := _smoothstep(18.25, 20.10, hour_f)
	var night_mo := 1.0 - _smoothstep(4.75, 6.25, hour_f)
	var night_w := clampf(maxf(night_ev, night_mo), 0.0, 1.0)

	var lunar := lunar_state_at(local_sec)
	var illum := float(lunar["moon_illumination"])
	var clear_sky_w := clampf(1.0 - cover * 0.55 - maxf(rain_amount, snow_amount) * 0.65, 0.0, 1.0)
	var moon_glow_mix := clampf(_smoothstep(0.28, 0.96, illum) * night_w * clear_sky_w, 0.0, 1.0)

	var tide := tide_state_at(local_sec, is_lake)

	var lake_mist_mix := 0.0
	if is_lake:
		var dawn_mist := _smoothstep(4.6, 6.2, hour_f) * (1.0 - _smoothstep(7.4, 9.2, hour_f))
		var post_rain_mist := wet * (0.85 if not is_raining_liquid else 0.55)
		var dusk_mist := _smoothstep(17.5, 19.0, hour_f) * (1.0 - _smoothstep(20.0, 21.5, hour_f)) * 0.22
		lake_mist_mix = clampf(maxf(dawn_mist, maxf(post_rain_mist, dusk_mist)), 0.0, 1.0)

	var meteor_tier := int(plan["meteor"])
	var meteor_mix := (0.95 if meteor_tier >= 2 else 0.55) * night_w * clampf(1.0 - maxf(rain_amount, snow_amount), 0.0, 1.0) if meteor_tier > 0 else 0.0

	var phenomenon := ""
	if rainbow_mix > 0.02:
		phenomenon = "rainbow"
	elif meteor_tier >= 2 and meteor_mix > 0.25:
		phenomenon = "meteor_shower"
	elif is_lake and lake_mist_mix >= 0.35:
		phenomenon = "lake_mist"
	elif bool(lunar["is_full_moon"]) and moon_glow_mix >= 0.45:
		phenomenon = "full_moon"

	var live_sky := "snow" if is_snowing else ("rain" if is_raining_liquid else ("cloudy" if cover >= 0.52 else ("partly" if cover >= 0.24 else "clear")))
	return {
		"day_key": dk,
		"local_sec": local_sec,
		"season": season,
		"sky": live_sky,
		"forecast_sky": String(plan["sky"]),
		"precipitation": String(plan["precipitation"]),
		"weather_id": weather_id,
		"is_raining_liquid": is_raining_liquid,
		"is_snowing": is_snowing,
		"is_precipitating_now": is_raining_liquid or is_snowing,
		"day_is_precipitating": bool(plan["has_precip"]),
		"rain_amount": snappedf(rain_amount, 0.001),
		"snow_amount": snappedf(snow_amount, 0.001),
		"wet": snappedf(wet, 0.001),
		"cover": snappedf(cover, 0.001),
		"wind": snappedf(wind, 0.001),
		"rainbow_mix": snappedf(rainbow_mix, 0.001),
		"has_rainbow": rainbow_mix > 0.01,
		"meteor": meteor_tier,
		"night_clear": bool(plan["night_clear"]),
		"meteor_mix": snappedf(meteor_mix, 0.001),
		"phenomenon": phenomenon,
		"moon_phase": float(lunar["moon_phase"]),
		"moon_illumination": float(lunar["moon_illumination"]),
		"is_full_moon": bool(lunar["is_full_moon"]),
		"moon_glow_mix": snappedf(moon_glow_mix, 0.001),
		"moon_phase_name": String(lunar["moon_phase_name"]),
		"moon_phase_zh": String(lunar["moon_phase_zh"]),
		"tide_level": float(tide["tide_level"]),
		"tide_phase": float(tide["tide_phase"]),
		"is_low_tide": bool(tide["is_low_tide"]),
		"is_high_tide": bool(tide["is_high_tide"]),
		"tide_trend": String(tide["tide_trend"]),
		"lake_mist_mix": snappedf(lake_mist_mix, 0.001),
		"precip_start_sec": int(plan["precip_start_sec"]),
		"precip_end_sec": int(plan["precip_end_sec"]),
		"rainbow_start_sec": int(plan["rainbow_start_sec"]),
		"rainbow_end_sec": int(plan["rainbow_end_sec"]),
	}


static func forecast_3d(world_seed: int, local_sec: int, hemisphere: String = "north") -> Array[Dictionary]:
	## Deterministic 3-day outlook (today, +1d, +2d) for observe.isle.environment & bulletin/radio cards.
	var base_dk := IsleClockScript.day_key_for_local_sec(local_sec)
	var out: Array[Dictionary] = []
	for off in range(3):
		var dk := base_dk + off
		var plan := _intraday_plan_cached(world_seed, dk, hemisphere)
		var dt := IsleClockScript.get_game_day_datetime(dk)
		var date_s := "%04d-%02d-%02d" % [int(dt.get("year", 2026)), int(dt.get("month", 1)), int(dt.get("day", 1))]
		var lunar := lunar_state_at(dk * DAY_SECONDS + 21 * 3600)
		var is_rain := bool(plan["is_rain_day"])
		var is_snow := bool(plan["is_snow_day"])
		var has_rb := bool(plan["has_rainbow"])
		var sky := String(plan["sky"])
		var w_icon := "sun"
		var w_label := "晴朗"
		if is_snow:
			w_icon = "snow"
			w_label = "降雪"
		elif is_rain:
			w_icon = "rainbow" if has_rb else "rain"
			w_label = "阵雨转彩虹" if has_rb else "阵雨"
		elif sky == "cloudy":
			w_icon = "cloud"
			w_label = "多云"
		elif sky == "partly":
			w_icon = "partly"
			w_label = "少云"
		out.append({
			"day_offset": off,
			"day_key": dk,
			"date": date_s,
			"season": String(plan["season"]),
			"sky": sky,
			"precipitation": String(plan["precipitation"]),
			"is_precipitating": bool(plan["has_precip"]),
			"is_raining_liquid": is_rain,
			"is_snowing": is_snow,
			"weather_icon": w_icon,
			"icon": w_icon,
			"weather_label": w_label,
			"label": w_label,
			"has_rainbow": has_rb,
			"meteor": int(plan["meteor"]),
			"precip_start_sec": int(plan["precip_start_sec"]),
			"precip_end_sec": int(plan["precip_end_sec"]),
			"moon_phase": float(lunar["moon_phase"]),
			"is_full_moon": bool(lunar["is_full_moon"]),
			"moon_phase_name": String(lunar["moon_phase_name"]),
			"moon_phase_zh": String(lunar["moon_phase_zh"]),
		})
	return out
