extends RefCounted
class_name IsleClock
## ACNH 05:00 game-day boundary clock with UTC monotonic high-water mark (DST-immune),
## same-day & cross-day rollback detection, hemisphere-aware seasons, and deterministic simulation.

const ROLLOVER_SEC_OF_DAY: int = 18000 # 05:00 local time
const SEC_PER_DAY: int = 86400
const NTP_JITTER_TOLERANCE_SEC: int = 2 # Strict same-day rollback detection without tripping 1s NTP drift

var hemisphere: String = "north" # "north" | "south"
var timezone_offset_sec: int = 28800 # default UTC+8
var fixed_offset_sec: int = 0
var last_day_key: int = 0
var high_water_day_key: int = 0
var last_seen_local_sec: int = 0
var last_observed_utc_sec: int = 0 # Monotonic UTC+fixed_offset observation watermark (immune to DST!)
var high_water_utc_sec: int = 0 # Persisted strictly-monotonic UTC high-water mark (never lowered on rollback!)
var clock_rollback_event_id: int = 0
var days_elapsed: int = 1
var sim_now_utc_override: int = -1 # >= 0 in headless deterministic tests


func initialize_fresh(p_hemisphere: String = "north", p_now_utc: int = -1) -> void:
	hemisphere = "south" if p_hemisphere == "south" else "north"
	timezone_offset_sec = 28800 if p_now_utc >= 0 else int(Time.get_time_zone_from_system().get("bias", 480)) * 60
	fixed_offset_sec = 0
	sim_now_utc_override = p_now_utc
	var eff_utc := get_effective_utc_sec()
	var loc := get_local_unix_sec()
	var dk := day_key_for_local_sec(loc)
	last_day_key = dk
	high_water_day_key = dk
	last_seen_local_sec = loc
	last_observed_utc_sec = eff_utc
	high_water_utc_sec = eff_utc
	clock_rollback_event_id = 0
	days_elapsed = 1


func get_now_utc_sec() -> int:
	if sim_now_utc_override >= 0:
		return sim_now_utc_override
	return int(Time.get_unix_time_from_system())


func get_effective_utc_sec() -> int:
	## Monotonic UTC timeline including simulation offset (completely immune to local DST shifts!).
	return get_now_utc_sec() + fixed_offset_sec


func get_local_unix_sec() -> int:
	return get_now_utc_sec() + timezone_offset_sec + fixed_offset_sec


static func day_key_for_local_sec(local_sec: int) -> int:
	return int(floor(float(local_sec - ROLLOVER_SEC_OF_DAY) / float(SEC_PER_DAY)))


static func get_game_day_datetime(day_key: int) -> Dictionary:
	## Canonical calendar date for a 05:00 game-day (anchored at 17:00 local of that game-day).
	var mid_sec := day_key * SEC_PER_DAY + ROLLOVER_SEC_OF_DAY + 43200
	return Time.get_datetime_dict_from_unix_time(mid_sec)


static func get_game_day_weekday(day_key: int) -> int:
	## Consistent Sunday=0..Saturday=6 for ALL hours 05:00..04:59 of the game-day!
	return int(get_game_day_datetime(day_key).get("weekday", 1))


static func get_game_day_ym(day_key: int) -> String:
	var dt := get_game_day_datetime(day_key)
	return "%04d-%02d" % [int(dt.get("year", 2026)), int(dt.get("month", 1))]


static func get_week_id_for_day_key(day_key: int) -> int:
	return day_key - posmod(get_game_day_weekday(day_key), 7)


func get_current_day_key() -> int:
	return day_key_for_local_sec(get_local_unix_sec())


func get_current_week_id() -> int:
	return get_week_id_for_day_key(get_current_day_key())


func get_current_game_weekday() -> int:
	return get_game_day_weekday(get_current_day_key())


func get_datetime() -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(get_local_unix_sec())


func get_date_key_string(dk: int = -1) -> String:
	var use_dk := dk if dk >= 0 else get_current_day_key()
	var dt := get_game_day_datetime(use_dk)
	return "%04d-%02d-%02d" % [int(dt.get("year", 2026)), int(dt.get("month", 1)), int(dt.get("day", 1))]


func get_hour_float() -> float:
	var dt := get_datetime()
	return float(dt.get("hour", 10)) + float(dt.get("minute", 0)) / 60.0


func get_time_hm_string() -> String:
	var dt := get_datetime()
	return "%02d:%02d" % [int(dt.get("hour", 10)), int(dt.get("minute", 0))]


static func get_season_for_day_key(day_key: int, p_hemisphere: String = "north") -> String:
	## Canonical 05:00 game-day season (keeps 00:00-04:59 aligned with its ACNH game day & weather!).
	var dt := get_game_day_datetime(day_key)
	var m := int(dt.get("month", 6))
	var north_season := "summer"
	if m >= 3 and m <= 5:
		north_season = "spring"
	elif m >= 6 and m <= 8:
		north_season = "summer"
	elif m >= 9 and m <= 11:
		north_season = "autumn"
	else:
		north_season = "winter"
	if p_hemisphere == "south":
		match north_season:
			"spring": return "autumn"
			"summer": return "winter"
			"autumn": return "spring"
			"winter": return "summer"
	return north_season


func get_season_id() -> String:
	return get_season_for_day_key(get_current_day_key(), hemisphere)


func get_time_band() -> String:
	var h := get_hour_float()
	if h >= 5.0 and h < 7.5:
		return "dawn"
	if h >= 7.5 and h < 17.0:
		return "day"
	if h >= 17.0 and h < 19.5:
		return "dusk"
	return "night"


func observe_now() -> bool:
	## Advances in-memory monotonic UTC watermark during live play (carried out on next commit).
	## Returns true if a backward clock jump was detected right now!
	var eff_utc := get_effective_utc_sec()
	if eff_utc > high_water_utc_sec:
		high_water_utc_sec = eff_utc
	if last_observed_utc_sec > 0 and eff_utc < last_observed_utc_sec - NTP_JITTER_TOLERANCE_SEC:
		return true
	if eff_utc > last_observed_utc_sec:
		last_observed_utc_sec = eff_utc
	return false


func is_clock_rolled_back() -> bool:
	## True whenever current clock sits behind EITHER high_water_day_key OR persisted high_water_utc_sec
	## (blocks same-day rollback exploits like Sat 22:00 -> Sat 19:00 even after _guard_clock_before_economic_op!).
	if get_current_day_key() < high_water_day_key:
		return true
	var eff_utc := get_effective_utc_sec()
	if high_water_utc_sec > 0 and eff_utc < high_water_utc_sec - NTP_JITTER_TOLERANCE_SEC:
		return true
	return false


func evaluate_rollover() -> Dictionary:
	## Pure check: does NOT mutate clock. Call apply_rollover_evaluation inside an atomic commit_op!
	var eff_utc := get_effective_utc_sec()
	var loc := get_local_unix_sec()
	var cur_dk := day_key_for_local_sec(loc)
	var rolled_back := (cur_dk < last_day_key) or (last_observed_utc_sec > 0 and eff_utc < last_observed_utc_sec - NTP_JITTER_TOLERANCE_SEC)
	var delta_days := maxi(0, cur_dk - high_water_day_key)
	var day_keys: Array[int] = []
	if delta_days > 0:
		var sim_count := mini(delta_days, 30)
		var start_dk := cur_dk - sim_count + 1
		for d in range(start_dk, cur_dk + 1):
			day_keys.append(d)
	return {
		"eff_utc": eff_utc,
		"local_sec": loc,
		"current_day_key": cur_dk,
		"previous_day_key": last_day_key,
		"high_water_day_key": high_water_day_key,
		"delta_days": delta_days,
		"sim_day_keys": day_keys,
		"skipped_excess_days": maxi(0, delta_days - 30),
		"rolled_back": rolled_back,
		"needs_commit": delta_days > 0 or rolled_back or cur_dk != last_day_key,
	}


func apply_rollover_evaluation(ev: Dictionary) -> void:
	var eff_utc := int(ev.get("eff_utc", get_effective_utc_sec()))
	var loc := int(ev.get("local_sec", get_local_unix_sec()))
	var cur_dk := int(ev.get("current_day_key", get_current_day_key()))
	var is_rb := bool(ev.get("rolled_back", false))
	if is_rb:
		clock_rollback_event_id += 1
		high_water_utc_sec = maxi(high_water_utc_sec, last_observed_utc_sec)
		last_observed_utc_sec = eff_utc
	else:
		last_observed_utc_sec = maxi(last_observed_utc_sec, eff_utc)
		high_water_utc_sec = maxi(high_water_utc_sec, last_observed_utc_sec)
	var delta := int(ev.get("delta_days", 0))
	if delta > 0:
		high_water_day_key = maxi(high_water_day_key, cur_dk)
		days_elapsed += delta
	last_day_key = cur_dk
	last_seen_local_sec = loc


func advance_simulated_seconds(sec: int) -> void:
	fixed_offset_sec += sec


func advance_to_next_morning(hour: int = 8) -> void:
	## Advances fixed_offset_sec so the local clock lands at next game-day's morning (default 08:00).
	var cur_dk := get_current_day_key()
	var clamped_h := clampi(hour, 0, 23)
	var target_local := (cur_dk + 1) * SEC_PER_DAY + clamped_h * 3600 + (SEC_PER_DAY if clamped_h < 5 else 0)
	var cur_local := get_local_unix_sec()
	if target_local <= cur_local:
		target_local += SEC_PER_DAY
	fixed_offset_sec += (target_local - cur_local)


func to_dict() -> Dictionary:
	return {
		"hemisphere": hemisphere,
		"timezone_offset_sec": timezone_offset_sec,
		"fixed_offset_sec": fixed_offset_sec,
		"last_day_key": last_day_key,
		"high_water_day_key": high_water_day_key,
		"last_seen_local_sec": last_seen_local_sec,
		"last_observed_utc_sec": last_observed_utc_sec,
		"high_water_utc_sec": high_water_utc_sec,
		"clock_rollback_event_id": clock_rollback_event_id,
		"days_elapsed": days_elapsed,
	}


func from_dict(d: Dictionary) -> void:
	hemisphere = "south" if String(d.get("hemisphere", "north")) == "south" else "north"
	timezone_offset_sec = int(d.get("timezone_offset_sec", timezone_offset_sec))
	fixed_offset_sec = int(d.get("fixed_offset_sec", 0))
	last_day_key = int(d.get("last_day_key", get_current_day_key()))
	high_water_day_key = int(d.get("high_water_day_key", last_day_key))
	last_seen_local_sec = int(d.get("last_seen_local_sec", get_local_unix_sec()))
	if d.has("last_observed_utc_sec"):
		last_observed_utc_sec = int(d.get("last_observed_utc_sec", get_effective_utc_sec()))
	else:
		last_observed_utc_sec = last_seen_local_sec - timezone_offset_sec
	if d.has("high_water_utc_sec"):
		high_water_utc_sec = maxi(last_observed_utc_sec, int(d.get("high_water_utc_sec", last_observed_utc_sec)))
	else:
		high_water_utc_sec = last_observed_utc_sec
	clock_rollback_event_id = maxi(0, int(d.get("clock_rollback_event_id", 0)))
	days_elapsed = maxi(1, int(d.get("days_elapsed", 1)))
