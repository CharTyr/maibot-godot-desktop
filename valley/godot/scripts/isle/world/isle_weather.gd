extends RefCounted
class_name IsleWeather
## Pure stateless deterministic island weather & 19:00-04:59 meteor schedule.
## Strictly decoupled from M2 IsleFishing.is_raining so M2 determinism NEVER drifts!

const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")

const NIGHT_WINDOW_SEC: float = 36000.0 # 19:00 -> 05:00 (10 hours = 36,000s in same 05:00 game day)
const DEFAULT_WISH_WINDOW_SEC: float = 2.5


static func _is_winter_for_dk(dk: int, hemisphere: String = "north") -> bool:
	var dt := IsleClockScript.get_game_day_datetime(dk)
	var m := int(dt.get("month", 6))
	if hemisphere == "south":
		return m in [6, 7, 8]
	return m in [12, 1, 2]


static func day(world_seed: int, dk: int, hemisphere: String = "north") -> Dictionary:
	## Deterministic daily sky & meteor profile for game-day `dk`.
	## meteor: 0 = none, 1 = sparse clear-night shooting stars, 2 = heavy meteor shower (~60-90 stars).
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
	return {
		"sky": sky,
		"precipitation": precip,
		"is_precipitating": not precip.is_empty(),
		"night_clear": night_clear,
		"meteor": meteor,
	}


static func is_precipitating(world_seed: int, dk: int, hemisphere: String = "north") -> bool:
	var d := day(world_seed, dk, hemisphere)
	return bool(d.get("is_precipitating", false)) or String(d.get("sky", "")) in ["rain", "snow"]


static func meteors(world_seed: int, dk: int, hemisphere: String = "north") -> Array[float]:
	## Returns sorted timestamps in seconds since 19:00 (0.0 .. 35995.0) for all shooting stars on `dk`.
	## Heavy shower (meteor==2): ~60-90 stars in clusters of 3-5; Sparse (meteor==1): ~12-20 stars.
	var info := day(world_seed, dk, hemisphere)
	var tier := int(info.get("meteor", 0))
	var out: Array[float] = []
	if tier <= 0:
		return out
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
	## Returns the meteor index currently inside `[t, t + window_s]`, or -1 if none.
	if sec_from_1900 < 0.0:
		return -1
	var list := meteors(world_seed, dk, hemisphere)
	for i in range(list.size()):
		var t0 := list[i]
		if sec_from_1900 >= t0 and sec_from_1900 <= t0 + window_s:
			return i
		if t0 > sec_from_1900 + window_s:
			break
	return -1
