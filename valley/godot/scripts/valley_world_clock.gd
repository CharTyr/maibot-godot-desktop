extends RefCounted
## Mai Valley · Real-Time World Clock (1:1 real-time + offset cooldown + 05:00 day boundary + rollback freeze)
## Preload-friendly RefCounted module; injects UTC unix seconds explicitly for deterministic simulation & tests.

const DAY_SECONDS: int = 86400
const DAY_BOUNDARY_SEC: int = 18000 # 05:00:00 local civil day boundary
const OFFSET_COOLDOWN_SEC: int = 604800 # 7 days = 7 * 86400s
const DEFAULT_TIMEZONE_OFFSET_SEC: int = 28800 # UTC+8 fallback
const AUTO_LOCAL_TIMEZONE: int = -999999
const MIN_FIXED_OFFSET_SEC: int = -43200 # -12h
const MAX_FIXED_OFFSET_SEC: int = 43200 # +12h
const MAX_CROSSED_DAYS_SIM: int = 30
const UNSET_DAY_KEY: int = -999999999

const WEEKDAY_ZH: PackedStringArray = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
const VALID_HEMISPHERES: PackedStringArray = ["north", "south"]

var timezone_offset_sec: int = DEFAULT_TIMEZONE_OFFSET_SEC
var fixed_offset_sec: int = 0
var pending_offset_sec: int = 0
var has_pending_offset: bool = false
var offset_cooldown_until_utc: int = 0
var utc_high_water: int = 0
var last_processed_day_key: int = UNSET_DAY_KEY
var day_serial: int = 1
var hemisphere: String = "north"


func _init(p_timezone_offset_sec: int = AUTO_LOCAL_TIMEZONE, p_hemisphere: String = "north") -> void:
	if p_timezone_offset_sec == AUTO_LOCAL_TIMEZONE:
		timezone_offset_sec = detect_local_timezone_offset_sec()
	else:
		timezone_offset_sec = clampi(p_timezone_offset_sec, -43200, 50400)
	hemisphere = _normalize_hemisphere(p_hemisphere)


static func detect_local_timezone_offset_sec() -> int:
	var tz: Dictionary = Time.get_time_zone_from_system()
	if tz.has("bias"):
		return clampi(int(tz["bias"]) * 60, -43200, 50400)
	return DEFAULT_TIMEZONE_OFFSET_SEC


static func _normalize_hemisphere(raw: String) -> String:
	var s := raw.strip_edges().to_lower()
	if s in VALID_HEMISPHERES:
		return s
	return "north"


static func compute_civil_day_key(local_sec: int) -> int:
	return int(floor(float(local_sec - DAY_BOUNDARY_SEC) / float(DAY_SECONDS)))


static func calendar_from_local_sec(local_sec: int) -> Dictionary:
	# Game calendar date (year/month/day/weekday_zh) follows the 05:00 AM boundary:
	# 00:00..04:59 belongs to the previous game day and month (effective_unix - 5*3600).
	var game_dt: Dictionary = Time.get_datetime_dict_from_unix_time(local_sec - DAY_BOUNDARY_SEC)
	var second_of_day: int = posmod(local_sec, DAY_SECONDS)
	var wd_idx: int = clampi(int(game_dt.get("weekday", 0)), 0, 6)
	return {
		"year": int(game_dt.get("year", 1970)),
		"month": int(game_dt.get("month", 1)),
		"day": int(game_dt.get("day", 1)),
		"weekday_zh": WEEKDAY_ZH[wd_idx],
		"second_of_day": second_of_day,
		"solar_hour": float(second_of_day) / 3600.0,
	}


func set_hemisphere(p_hemisphere: String) -> String:
	hemisphere = _normalize_hemisphere(p_hemisphere)
	return hemisphere


func _is_rollback_at(now_utc: int, civil_day_key: int) -> bool:
	if utc_high_water > 0 and now_utc < utc_high_water:
		return true
	if last_processed_day_key != UNSET_DAY_KEY and civil_day_key < last_processed_day_key:
		return true
	return false


func sample(now_utc: int) -> Dictionary:
	var active_offset: int = fixed_offset_sec
	var local_sec: int = now_utc + timezone_offset_sec + active_offset
	var civil_day_key: int = compute_civil_day_key(local_sec)
	var cal: Dictionary = calendar_from_local_sec(local_sec)
	var rollback_frozen: bool = _is_rollback_at(now_utc, civil_day_key)
	return {
		"utc_sec": now_utc,
		"local_sec": local_sec,
		"active_offset_sec": active_offset,
		"pending_offset_sec": pending_offset_sec,
		"has_pending_offset": has_pending_offset,
		"offset_cooldown_until_utc": offset_cooldown_until_utc,
		"civil_day_key": civil_day_key,
		"day_serial": day_serial,
		"second_of_day": int(cal["second_of_day"]),
		"solar_hour": float(cal["solar_hour"]),
		"year": int(cal["year"]),
		"month": int(cal["month"]),
		"day": int(cal["day"]),
		"weekday_zh": String(cal["weekday_zh"]),
		"rollback_frozen": rollback_frozen,
		"hemisphere": hemisphere,
	}


func advance_to(now_utc: int) -> Dictionary:
	var local_sec: int = now_utc + timezone_offset_sec + fixed_offset_sec
	var cur_day_key: int = compute_civil_day_key(local_sec)

	# First-ever observation initializes watermarks cleanly without synthesizing crossed days.
	if utc_high_water <= 0 and last_processed_day_key == UNSET_DAY_KEY:
		utc_high_water = now_utc
		last_processed_day_key = cur_day_key
		day_serial = maxi(1, day_serial)
		return {
			"crossed_days": [],
			"total_crossed_days": 0,
			"offline_elapsed_sec": 0,
			"rollback_frozen": false,
			"offset_applied": false,
			"snapshot": sample(now_utc),
		}

	# System clock rollback or backward offset freeze: display clock stays live, daily refresh freezes.
	if _is_rollback_at(now_utc, cur_day_key):
		return {
			"crossed_days": [],
			"total_crossed_days": 0,
			"offline_elapsed_sec": 0,
			"rollback_frozen": true,
			"offset_applied": false,
			"snapshot": sample(now_utc),
		}

	var prev_utc: int = utc_high_water
	var offline_elapsed: int = maxi(0, now_utc - prev_utc)
	utc_high_water = now_utc

	# Normal same-day progression (no 05:00 boundary crossed).
	if cur_day_key == last_processed_day_key:
		return {
			"crossed_days": [],
			"total_crossed_days": 0,
			"offline_elapsed_sec": offline_elapsed,
			"rollback_frozen": false,
			"offset_applied": false,
			"snapshot": sample(now_utc),
		}

	# Crossed at least one 05:00 AM boundary.
	var real_days_delta: int = cur_day_key - last_processed_day_key
	var offset_applied: bool = false
	var target_day_key: int = cur_day_key
	if has_pending_offset:
		fixed_offset_sec = pending_offset_sec
		pending_offset_sec = 0
		has_pending_offset = false
		offset_applied = true
		var shifted_local_sec: int = now_utc + timezone_offset_sec + fixed_offset_sec
		target_day_key = compute_civil_day_key(shifted_local_sec)

	# If applying a backward pending offset moved us back into or before the already-processed day,
	# freeze daily progression until real time crosses past last_processed_day_key.
	if target_day_key <= last_processed_day_key:
		var post_snap: Dictionary = sample(now_utc)
		return {
			"crossed_days": [],
			"total_crossed_days": 0,
			"offline_elapsed_sec": offline_elapsed,
			"rollback_frozen": bool(post_snap["rollback_frozen"]),
			"offset_applied": offset_applied,
			"snapshot": post_snap,
		}

	# Cap days_delta by real_days_delta so a forward pending offset can never mint a bonus extra day!
	var days_delta: int = mini(real_days_delta, target_day_key - last_processed_day_key)
	var prev_serial: int = day_serial
	day_serial = maxi(1, prev_serial + days_delta)
	last_processed_day_key = target_day_key

	var sim_count: int = mini(days_delta, MAX_CROSSED_DAYS_SIM)
	var skip_count: int = days_delta - sim_count
	var crossed_days: Array[Dictionary] = []
	for i in range(sim_count):
		var step_idx: int = skip_count + i + 1
		var offset_from_target: int = days_delta - step_idx
		var d_key: int = target_day_key - offset_from_target
		var d_serial: int = prev_serial + step_idx
		# Sample calendar at noon of that civil day (05:00 + 7h = 12:00 local).
		var noon_local_sec: int = d_key * DAY_SECONDS + DAY_BOUNDARY_SEC + 25200
		var cal: Dictionary = calendar_from_local_sec(noon_local_sec)
		crossed_days.append({
			"day_serial": d_serial,
			"civil_day_key": d_key,
			"year": int(cal["year"]),
			"month": int(cal["month"]),
			"day": int(cal["day"]),
			"weekday_zh": String(cal["weekday_zh"]),
		})

	return {
		"crossed_days": crossed_days,
		"total_crossed_days": days_delta,
		"offline_elapsed_sec": offline_elapsed,
		"rollback_frozen": false,
		"offset_applied": offset_applied,
		"snapshot": sample(now_utc),
	}


func schedule_offset(offset_sec: int, now_utc: int) -> Dictionary:
	if offset_sec < MIN_FIXED_OFFSET_SEC or offset_sec > MAX_FIXED_OFFSET_SEC:
		return {
			"ok": false,
			"reason": "offset_out_of_range",
			"min_sec": MIN_FIXED_OFFSET_SEC,
			"max_sec": MAX_FIXED_OFFSET_SEC,
		}
	var snap: Dictionary = sample(now_utc)
	if bool(snap["rollback_frozen"]):
		return {
			"ok": false,
			"reason": "rollback_frozen",
			"cooldown_until_utc": offset_cooldown_until_utc,
		}
	if offset_cooldown_until_utc > 0 and now_utc < offset_cooldown_until_utc:
		return {
			"ok": false,
			"reason": "cooldown_active",
			"cooldown_until_utc": offset_cooldown_until_utc,
			"remaining_sec": offset_cooldown_until_utc - now_utc,
		}
	pending_offset_sec = offset_sec
	has_pending_offset = true
	offset_cooldown_until_utc = now_utc + OFFSET_COOLDOWN_SEC
	return {
		"ok": true,
		"pending_offset_sec": pending_offset_sec,
		"active_offset_sec": fixed_offset_sec,
		"cooldown_until_utc": offset_cooldown_until_utc,
		"effective_at": "next_05_00",
	}


func export_state() -> Dictionary:
	return {
		"timezone_offset_sec": timezone_offset_sec,
		"fixed_offset_sec": fixed_offset_sec,
		"pending_offset_sec": pending_offset_sec,
		"has_pending_offset": has_pending_offset,
		"offset_cooldown_until_utc": offset_cooldown_until_utc,
		"utc_high_water": utc_high_water,
		"last_processed_day_key": last_processed_day_key,
		"day_serial": day_serial,
		"hemisphere": hemisphere,
	}


func import_state(d: Dictionary) -> void:
	timezone_offset_sec = clampi(int(d.get("timezone_offset_sec", DEFAULT_TIMEZONE_OFFSET_SEC)), -43200, 50400)
	fixed_offset_sec = clampi(int(d.get("fixed_offset_sec", 0)), MIN_FIXED_OFFSET_SEC, MAX_FIXED_OFFSET_SEC)
	pending_offset_sec = clampi(int(d.get("pending_offset_sec", 0)), MIN_FIXED_OFFSET_SEC, MAX_FIXED_OFFSET_SEC)
	has_pending_offset = bool(d.get("has_pending_offset", false))
	offset_cooldown_until_utc = maxi(0, int(d.get("offset_cooldown_until_utc", 0)))
	utc_high_water = maxi(0, int(d.get("utc_high_water", 0)))
	last_processed_day_key = int(d.get("last_processed_day_key", UNSET_DAY_KEY))
	day_serial = maxi(1, int(d.get("day_serial", 1)))
	hemisphere = _normalize_hemisphere(String(d.get("hemisphere", "north")))


static func validate_state(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {"ok": false, "reason": "invalid_clock"}
	var d: Dictionary = raw
	for int_key in [
		"timezone_offset_sec",
		"fixed_offset_sec",
		"pending_offset_sec",
		"offset_cooldown_until_utc",
		"utc_high_water",
		"last_processed_day_key",
		"day_serial",
	]:
		if d.has(int_key):
			var v: Variant = d[int_key]
			if not (v is int or v is float):
				return {"ok": false, "reason": "invalid_clock"}
			var fv: float = float(v)
			if not is_finite(fv) or floor(fv) != fv:
				return {"ok": false, "reason": "invalid_clock"}
	if d.has("day_serial") and int(d["day_serial"]) < 1:
		return {"ok": false, "reason": "invalid_clock"}
	if d.has("utc_high_water") and int(d["utc_high_water"]) < 0:
		return {"ok": false, "reason": "invalid_clock"}
	if d.has("offset_cooldown_until_utc") and int(d["offset_cooldown_until_utc"]) < 0:
		return {"ok": false, "reason": "invalid_clock"}
	if d.has("has_pending_offset") and typeof(d["has_pending_offset"]) != TYPE_BOOL:
		return {"ok": false, "reason": "invalid_clock"}
	if d.has("hemisphere"):
		if typeof(d["hemisphere"]) != TYPE_STRING or not (String(d["hemisphere"]) in VALID_HEMISPHERES):
			return {"ok": false, "reason": "invalid_clock"}
	return {"ok": true, "reason": ""}
