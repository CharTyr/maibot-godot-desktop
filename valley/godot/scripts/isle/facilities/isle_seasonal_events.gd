extends RefCounted
class_name IsleSeasonalEvents
## MaiValley ACNH Milestone M8: Complete 8-Event Year-Round Seasonal Calendar Engine!
## 100% original MaiValley hosts, zero Nintendo proper nouns, zero tool durability.
## Implements:
##   1. Cherry Blossom Season (Apr 1-10 N / Oct 1-10 S): sakura trees, swirling net-catchable petals, 6 seasonal DIYs
##   2. Fishing Tourney (2nd Sat Jan/Apr/Jul/Oct, 09:00-18:00, host 浪花): 180s derby, free 1st / 500 retry,
##      +2 bonus at >=3 catches, 40-slot derby box (1.5x sell / claim), 10-pt 8-item swag cycle, 100/200/300 trophies
##   3. Bug-Off (4th Sat Jun-Sep N / 3rd Sat Nov-Feb S, 09:00-18:00, host 蝉鸣): matching derby/swag/trophy loop
##   4. August Fireworks Show (Aug Sundays 19:00-24:00, host 阿灿): 500-Bell 8-toy raffle + 10-slot custom design sky queue
##   5. Pumpkin Night (Oct 1-31 1/day shop candy + Oct 31 17:00-24:00, host 南瓜爵): candy & lollipop trades + haunt/scare
##   6. Harvest Feast (4th Thu Nov 09:00-22:00, host Chef 麦香): 4 collaborative M7-crop courses + villager barter + 4 DIYs
##   7. Winter Gift Eve & Dec 25 Stocking (Dec 24 05:00-24:00 + Dec 25 claim, host 雪铃): resident delivery + wreath/stocking/sleigh + photo
##   8. New Year's Eve Countdown (Dec 31 05:00 - Jan 1 00:59 hour_29 in 5..24, hosts 麦叔 & 小葵): live HH:MM:SS -> 2027,
##      free lightstick & cider, 500-Bell silk hat, midnight +1000 Miles & cheers reaction & New Year Arch!
## Full-pocket mailbox fallback on every reward, strict anti-rollback fences, strict integer validation, and ephemeral rollback parity.

const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")

const MAX_DERBY_BOX: int = 40
const MAX_FIREWORK_QUEUE: int = 10
const DERBY_DURATION_SEC: float = 180.0
const VALID_TROPHY_TIERS: Array[String] = ["bronze", "silver", "gold"]
const VALID_HARVEST_COURSES: Array[String] = [
	"course_clam_chowder",
	"course_pumpkin_pie",
	"course_herb_gratin",
	"course_grand_meuniere",
]

# === Persisted State ===
var bootstrapped: bool = false

# 1. Cherry Blossom
var sakura_picnic_max_year: int = -1
var petals_caught_total: int = 0

# 2. Fishing Tourney
var fish_pts_balance: int = 0
var fish_pts_lifetime: int = 0
var fish_free_entry_hw_dk: int = -1
var fish_trophies_awarded: Array[String] = []
var fish_swag_cycle_rem: Array[String] = []
var fish_derby_box: Array[Dictionary] = []

# 3. Bug-Off
var bug_pts_balance: int = 0
var bug_pts_lifetime: int = 0
var bug_free_entry_hw_dk: int = -1
var bug_trophies_awarded: Array[String] = []
var bug_swag_cycle_rem: Array[String] = []
var bug_derby_box: Array[Dictionary] = []

# 4. August Fireworks Show
var firework_queue: Array[int] = []
var raffle_cycle_rem: Array[String] = []
var raffle_draws_total: int = 0

# 5. Pumpkin Night
var candy_shop_hw_dk: int = -1
var candy_trades_count: int = 0
var pumpkin_villager_trades_count: int = 0
var pumpkin_villager_cycle_rem: Array[String] = []
var pumpkin_host_tier_year: int = -1
var pumpkin_host_tier_claimed: int = 0

# 6. Harvest Feast
var harvest_year: int = -1
var harvest_max_year_done: int = -1
var harvest_courses_done: Array[String] = []
var harvest_secrets_done: Array[String] = []
var harvest_barter_count: int = 0

# 7. Winter Gift Eve & Dec 25 Stocking
var winter_delivery_year: int = -1
var winter_sack_claimed_year: int = -1
var winter_stocking_awarded_year: int = -1
var winter_delivered_vids: Array[String] = []
var winter_completed_max_year: int = -1
var winter_completed_dk: int = -1
var winter_completed_join_seq: int = -1
var winter_stocking_claimed_max_year: int = -1

# 8. NYE Countdown
var nye_lightstick_max_year: int = -1
var nye_toast_max_year: int = -1

# 9. Spring Festival (Lunar New Year: 除夕 Eve + 正月初一..初三)
var spring_year: int = -1
var spring_envelope_max_year: int = -1
var spring_greeted_vids: Array[String] = []
var spring_completed_max_year: int = -1
var spring_completed_dk: int = -1
var spring_completed_join_seq: int = -1
var spring_gift_cycle_rem: Array[String] = []
var spring_fair_cycle_rem: Array[String] = []
var spring_fair_draws_total: int = 0

var _import_errors: Array[String] = []

# === 1-Minute Calendar Evaluation Cache (120x speedup on 60Hz _process + tick_runtime) ===
var _ev_cache_minute: int = -1
var _ev_cache_hemi: String = ""
var _ev_cache_rb: bool = false
var _ev_cache_last_sec: int = -1
var _ev_cache_mid_sec: int = 0
var _ev_cache_end_sec: int = 0
var _ev_cache_dict: Dictionary = {}

# === Ephemeral Runtime State (transactional rollback via IsleSession.register_ephemeral_module!) ===
var derby_active: bool = false
var derby_kind: String = "" # "fish" | "bug"
var derby_day_key: int = -1
var derby_time_left_s: float = 0.0
var derby_catches_round: int = 0
var active_petals: Array[Dictionary] = [] # [{uid, world_pos: Vector3, base_pos: Vector3, phase: float, ttl: float}]
var firework_timer_s: float = 0.0
var firework_cursor: int = 0
var live_bursts: Array[Dictionary] = [] # [{uid, slot_idx: int, mode: int, progress: float, pos: Vector3, color_idx: int}]
var _ephem_seq: int = 0


func reset_fresh(_world_seed: int = 0) -> void:
	bootstrapped = true
	sakura_picnic_max_year = -1
	petals_caught_total = 0
	fish_pts_balance = 0
	fish_pts_lifetime = 0
	fish_free_entry_hw_dk = -1
	fish_trophies_awarded.clear()
	fish_swag_cycle_rem.clear()
	fish_derby_box.clear()
	bug_pts_balance = 0
	bug_pts_lifetime = 0
	bug_free_entry_hw_dk = -1
	bug_trophies_awarded.clear()
	bug_swag_cycle_rem.clear()
	bug_derby_box.clear()
	firework_queue.clear()
	raffle_cycle_rem.clear()
	raffle_draws_total = 0
	candy_shop_hw_dk = -1
	candy_trades_count = 0
	pumpkin_villager_trades_count = 0
	pumpkin_villager_cycle_rem.clear()
	pumpkin_host_tier_year = -1
	pumpkin_host_tier_claimed = 0
	harvest_year = -1
	harvest_max_year_done = -1
	harvest_courses_done.clear()
	harvest_secrets_done.clear()
	harvest_barter_count = 0
	winter_delivery_year = -1
	winter_sack_claimed_year = -1
	winter_stocking_awarded_year = -1
	winter_delivered_vids.clear()
	winter_completed_max_year = -1
	winter_completed_dk = -1
	winter_completed_join_seq = -1
	winter_stocking_claimed_max_year = -1
	nye_lightstick_max_year = -1
	nye_toast_max_year = -1
	spring_year = -1
	spring_envelope_max_year = -1
	spring_greeted_vids.clear()
	spring_completed_max_year = -1
	spring_completed_dk = -1
	spring_completed_join_seq = -1
	spring_gift_cycle_rem.clear()
	spring_fair_cycle_rem.clear()
	spring_fair_draws_total = 0
	_import_errors.clear()
	_ev_cache_minute = -1
	_ev_cache_last_sec = -1
	_ev_cache_dict = {}
	reset_ephemeral()


func reset_ephemeral() -> void:
	derby_active = false
	derby_kind = ""
	derby_day_key = -1
	derby_time_left_s = 0.0
	derby_catches_round = 0
	active_petals.clear()
	firework_timer_s = 0.0
	firework_cursor = 0
	live_bursts.clear()


func export_ephemeral() -> Dictionary:
	return {
		"derby_active": derby_active,
		"derby_kind": derby_kind,
		"derby_day_key": derby_day_key,
		"derby_time_left_s": derby_time_left_s,
		"derby_catches_round": derby_catches_round,
		"active_petals": active_petals.duplicate(true),
		"firework_timer_s": firework_timer_s,
		"firework_cursor": firework_cursor,
		"live_bursts": live_bursts.duplicate(true),
		"_ephem_seq": _ephem_seq,
	}


func import_ephemeral(d: Dictionary) -> void:
	reset_ephemeral()
	if d.is_empty():
		return
	derby_active = bool(d.get("derby_active", false))
	derby_kind = String(d.get("derby_kind", ""))
	derby_day_key = int(d.get("derby_day_key", -1))
	derby_time_left_s = float(d.get("derby_time_left_s", 0.0))
	derby_catches_round = int(d.get("derby_catches_round", 0))
	for pv in (d.get("active_petals", []) as Array):
		if pv is Dictionary:
			active_petals.append((pv as Dictionary).duplicate(true))
	firework_timer_s = float(d.get("firework_timer_s", 0.0))
	firework_cursor = int(d.get("firework_cursor", 0))
	for bv in (d.get("live_bursts", []) as Array):
		if bv is Dictionary:
			live_bursts.append((bv as Dictionary).duplicate(true))
	_ephem_seq = int(d.get("_ephem_seq", _ephem_seq))


# ==============================================================================
# Pure-Integer Gregorian Calendar, Leap-Year & 05:00 Game-Day Schedule Engine
# ==============================================================================

static func is_leap_year(y: int) -> bool:
	return (y % 4 == 0 and y % 100 != 0) or (y % 400 == 0)


static func days_in_month(y: int, m: int) -> int:
	match m:
		1, 3, 5, 7, 8, 10, 12: return 31
		4, 6, 9, 11: return 30
		2: return 29 if is_leap_year(y) else 28
		_: return 30


static func gregorian_weekday(y: int, m: int, d: int) -> int:
	## Sakamoto's pure-integer algorithm returning 0=Sun, 1=Mon, ..., 6=Sat.
	const T := [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
	var yy := y - (1 if m < 3 else 0)
	var t_val: int = int(T[clampi(m, 1, 12) - 1])
	var wd: int = (yy + int(floor(float(yy) / 4.0)) - int(floor(float(yy) / 100.0)) + int(floor(float(yy) / 400.0)) + t_val + d) % 7
	return posmod(wd, 7)


static func nth_weekday_of_month(y: int, m: int, target_wd: int, nth: int) -> int:
	## Returns 1-based day-of-month for the nth occurrence of target_wd (0=Sun..6=Sat).
	var wd1 := gregorian_weekday(y, m, 1)
	var offset := posmod(target_wd - wd1, 7)
	return 1 + offset + (maxi(1, nth) - 1) * 7


static func game_day_info_for_local_sec(local_sec: int) -> Dictionary:
	var dk := IsleClockScript.day_key_for_local_sec(local_sec)
	var gdt := IsleClockScript.get_game_day_datetime(dk)
	var gy := int(gdt["year"])
	var gm := int(gdt["month"])
	var gd := int(gdt["day"])
	var wd := gregorian_weekday(gy, gm, gd)
	var elapsed := local_sec - (dk * 86400 + 18000) # 0..86399 since 05:00
	var hour_29 := 5 + int(floor(float(elapsed) / 3600.0)) # 5..28 (24 = 00:00..00:59 next calendar day!)
	var midnight_sec := (dk + 1) * 86400
	var sec_to_midnight := maxi(0, midnight_sec - local_sec)
	return {
		"day_key": dk,
		"year": gy,
		"month": gm,
		"day": gd,
		"weekday": wd,
		"hour_29": hour_29,
		"local_sec": local_sec,
		"midnight_sec": midnight_sec,
		"sec_to_midnight": sec_to_midnight,
	}


static func format_hms(total_sec: int) -> String:
	var s := maxi(0, total_sec)
	var hh := int(s / 3600)
	var mm := int((s % 3600) / 60)
	var ss := s % 60
	return "%02d:%02d:%02d" % [hh, mm, ss]


const LUNAR_NEW_YEAR_DATES := {
	2024: [2, 10], 2025: [1, 29], 2026: [2, 17], 2027: [2, 6],
	2028: [1, 26], 2029: [2, 13], 2030: [2, 3], 2031: [1, 23],
	2032: [2, 11], 2033: [1, 31], 2034: [2, 19], 2035: [2, 8],
	2036: [1, 28], 2037: [2, 15], 2038: [2, 4], 2039: [1, 24],
	2040: [2, 12], 2041: [2, 1], 2042: [1, 22], 2043: [2, 10],
	2044: [1, 30], 2045: [2, 17], 2046: [2, 6], 2047: [1, 26],
	2048: [2, 14], 2049: [2, 2], 2050: [1, 23], 2051: [2, 11],
	2052: [2, 1], 2053: [2, 19], 2054: [2, 8], 2055: [1, 28],
	2056: [2, 15], 2057: [2, 4], 2058: [1, 24], 2059: [2, 12],
	2060: [2, 2],
}


static func civil_day_key(y: int, m: int, d: int) -> int:
	var yy := y - (1 if m <= 2 else 0)
	var era := int(floor(float(yy) / 400.0))
	var yoe := yy - era * 400
	var mp := m + (-3 if m > 2 else 9)
	var doy := int((153 * mp + 2) / 5) + d - 1
	var doe := yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
	return era * 146097 + doe - 719468


static func lunar_new_year_day_key(y: int) -> int:
	if LUNAR_NEW_YEAR_DATES.has(y):
		var pair: Array = LUNAR_NEW_YEAR_DATES[y] as Array
		return civil_day_key(y, int(pair[0]), int(pair[1]))
	# Deterministic fallback outside 2024..2040 (approx Feb 1..19 cycle)
	return civil_day_key(y, 2, 1 + posmod((y - 2026) * 11 + 16, 19))


static func get_lunar_year_label(y: int) -> String:
	const STEMS := ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]
	const BRANCHES := ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]
	const ZODIACS := ["鼠", "牛", "虎", "兔", "龙", "蛇", "马", "羊", "猴", "鸡", "狗", "猪"]
	var off := y - 4
	return "%s%s%s年" % [STEMS[posmod(off, 10)], BRANCHES[posmod(off, 12)], ZODIACS[posmod(off, 12)]]


static func is_cherry_blossom_date(month: int, day: int, hemisphere: String) -> bool:
	var m_target := 10 if hemisphere == "south" else 4
	return month == m_target and day >= 1 and day <= 10


static func evaluate_event_for_local_sec(local_sec: int, hemisphere: String, rolled_back: bool = false, db: IsleContentDBScript = null) -> Dictionary:
	## Pure deterministic calendar resolver for ALL 8 seasonal events!
	## Priority for Plaza host/booth when two coincide (e.g., April 2nd Sat during Cherry Blossom):
	##   Plaza single-day festival (Tourney / Bug-Off / Fireworks / Pumpkin / Harvest / Winter / NYE)
	##   takes the primary `id` slot while `cherry_blossom_active` stays `true` simultaneously!
	var info := game_day_info_for_local_sec(local_sec)
	var gy := int(info["year"])
	var gm := int(info["month"])
	var gd := int(info["day"])
	var wd := int(info["weekday"])
	var h29 := int(info["hour_29"])
	var dk := int(info["day_key"])
	var cherry_on := is_cherry_blossom_date(gm, gd, hemisphere)
	var oct_prep := (gm == 10 and gd >= 1 and gd <= 31)
	var dec25_stocking := (gm == 12 and gd == 25)

	var out := {
		"active": false,
		"id": "",
		"name": "",
		"phase": "none",
		"host_id": "",
		"co_host_id": "",
		"plaza_booth": "none",
		"day_key": dk,
		"year": gy,
		"month": gm,
		"day": gd,
		"hour_29": h29,
		"sec_to_midnight": int(info["sec_to_midnight"]),
		"countdown_text": format_hms(int(info["sec_to_midnight"])),
		"celebration_year": gy + 1 if (gm == 12 and gd == 31 and h29 >= 5 and h29 <= 24) else gy,
		"ends_in_sec": 0,
		"cherry_blossom_active": cherry_on and not rolled_back,
		"cherry_blossom_visual": cherry_on,
		"october_candy_active": oct_prep and not rolled_back,
		"dec25_stocking_window": dec25_stocking and not rolled_back,
		"lunar_year": gy,
		"lunar_label": get_lunar_year_label(gy),
		"spring_day_index": 0,
		"fireworks_evening": false,
		"rolled_back": rolled_back,
	}

	if rolled_back:
		# Clock rollback fence: suppress Plaza hosts, derbies, sakura petals/DIYs, candy, trophies, and midnight payout!
		return out

	# 9. Flagship Spring Festival (Lunar New Year: 除夕 Eve 17:00..00:59 + 正月初一..初三 05:00..23:59)
	for cny_y in [gy, gy + 1]:
		var cny_dk := lunar_new_year_day_key(cny_y)
		if dk == cny_dk - 1 and h29 >= 17 and h29 <= 24:
			out["active"] = true
			out["id"] = "spring_festival"
			out["name"] = "迎春灯会"
			out["phase"] = "eve"
			out["host_id"] = "host_fuyuan"
			out["plaza_booth"] = "spring_pavilion"
			out["lunar_year"] = cny_y
			out["lunar_label"] = get_lunar_year_label(cny_y)
			out["spring_day_index"] = 0
			out["fireworks_evening"] = (h29 >= 19)
			out["ends_in_sec"] = maxi(0, (int(info["midnight_sec"]) + 3600) - local_sec)
			return out
		if dk >= cny_dk and dk <= cny_dk + 2 and h29 >= 5 and h29 <= 23:
			out["active"] = true
			out["id"] = "spring_festival"
			out["name"] = "迎春灯会"
			out["phase"] = "new_year_day"
			out["host_id"] = "host_fuyuan"
			out["plaza_booth"] = "spring_pavilion"
			out["lunar_year"] = cny_y
			out["lunar_label"] = get_lunar_year_label(cny_y)
			out["spring_day_index"] = (dk - cny_dk) + 1
			out["fireworks_evening"] = (dk == cny_dk and h29 >= 19)
			out["ends_in_sec"] = maxi(0, int(info["midnight_sec"]) - local_sec)
			return out

	# 8. Flagship New Year's Eve Countdown: Dec 31 05:00 .. Jan 1 00:59 (hour_29 in 5..24)
	if gm == 12 and gd == 31 and h29 >= 5 and h29 <= 24:
		out["active"] = true
		out["id"] = "nye_countdown"
		out["name"] = "跨年倒计时"
		out["host_id"] = "steward_mai"
		out["co_host_id"] = "secretary_kui"
		out["plaza_booth"] = "countdown_board"
		if h29 == 24:
			out["phase"] = "celebration"
			out["celebration_year"] = gy + 1
			out["sec_to_midnight"] = 0
			out["countdown_text"] = str(gy + 1)
			out["ends_in_sec"] = maxi(0, (int(info["midnight_sec"]) + 3600) - local_sec)
		else:
			out["phase"] = "countdown"
			out["ends_in_sec"] = maxi(0, (int(info["midnight_sec"]) + 3600) - local_sec)
		return out

	# 7. Winter Gift Eve: Dec 24 05:00 .. 23:59 (hour_29 in 5..23)
	if gm == 12 and gd == 24 and h29 >= 5 and h29 <= 23:
		out["active"] = true
		out["id"] = "winter_gift_eve"
		out["name"] = "冬夜赠礼节"
		out["phase"] = "live"
		out["host_id"] = "host_xueling"
		out["plaza_booth"] = "winter_sleigh"
		out["ends_in_sec"] = maxi(0, int(info["midnight_sec"]) - local_sec)
		return out

	# 6. Harvest Feast: 4th Thu Nov 09:00 .. 21:59 (hour_29 in 9..21)
	if gm == 11 and gd == nth_weekday_of_month(gy, 11, 4, 4) and h29 >= 9 and h29 <= 21:
		out["active"] = true
		out["id"] = "harvest_feast"
		out["name"] = "丰收感恩宴"
		out["phase"] = "live"
		out["host_id"] = "chef_maixiang"
		out["plaza_booth"] = "feast_kitchen"
		var end_sec := dk * 86400 + 22 * 3600
		out["ends_in_sec"] = maxi(0, end_sec - local_sec)
		return out

	# 5. Pumpkin Night: Oct 31 17:00 .. 23:59 (hour_29 in 17..23)
	if gm == 10 and gd == 31 and h29 >= 17 and h29 <= 23:
		out["active"] = true
		out["id"] = "pumpkin_night"
		out["name"] = "秋夜南瓜节"
		out["phase"] = "live"
		out["host_id"] = "host_nanguajue"
		out["plaza_booth"] = "pumpkin_arch"
		out["ends_in_sec"] = maxi(0, int(info["midnight_sec"]) - local_sec)
		return out

	# 4. August Fireworks Show: Every Sunday in Aug, 19:00 .. 23:59 (hour_29 in 19..23)
	if gm == 8 and wd == 0 and h29 >= 19 and h29 <= 23:
		out["active"] = true
		out["id"] = "fireworks_show"
		out["name"] = "八月仲夏花火大会"
		out["phase"] = "live"
		out["host_id"] = "host_yanhuo"
		out["plaza_booth"] = "raffle_stall"
		out["ends_in_sec"] = maxi(0, int(info["midnight_sec"]) - local_sec)
		return out

	# 2. Fishing Tourney: 2nd Saturday of Jan, Apr, Jul, Oct (09:00-17:59 derby, 18:00-19:59 redeem!)
	if gm in [1, 4, 7, 10] and gd == nth_weekday_of_month(gy, gm, 6, 2) and h29 >= 9 and h29 <= 19:
		out["active"] = true
		out["id"] = "fishing_tourney"
		out["name"] = "季候钓鱼大会"
		out["phase"] = "derby" if h29 <= 17 else "redeem_only"
		out["host_id"] = "visitor_langhua"
		out["plaza_booth"] = "fishing_tent"
		var end_s2 := dk * 86400 + (18 if h29 <= 17 else 20) * 3600
		out["ends_in_sec"] = maxi(0, end_s2 - local_sec)
		return out

	# 3. Bug-Off: 4th Sat Jun-Sep (North) / 3rd Sat Nov-Feb (South, shifted to 4th Sat if colliding w/ Lunar New Year), 09:00-17:59 derby, 18:00-19:59 redeem!
	var bug_months := [11, 12, 1, 2] if hemisphere == "south" else [6, 7, 8, 9]
	var bug_nth := 3 if hemisphere == "south" else 4
	if gm in bug_months and h29 >= 9 and h29 <= 19:
		var bug_day := nth_weekday_of_month(gy, gm, 6, bug_nth)
		if hemisphere == "south" and gm in [1, 2]:
			var lny_dk := lunar_new_year_day_key(gy)
			var bug_dk := civil_day_key(gy, gm, bug_day)
			if bug_dk >= lny_dk - 1 and bug_dk <= lny_dk + 2:
				bug_day = nth_weekday_of_month(gy, gm, 6, 4)
		if gd == bug_day:
			out["active"] = true
			out["id"] = "bug_off"
			out["name"] = "盛夏捕虫大会"
			out["phase"] = "derby" if h29 <= 17 else "redeem_only"
			out["host_id"] = "visitor_chanming"
			out["plaza_booth"] = "bug_tent"
			var end_s3 := dk * 86400 + (18 if h29 <= 17 else 20) * 3600
			out["ends_in_sec"] = maxi(0, end_s3 - local_sec)
			return out

	# 1. Cherry Blossom Season (all day Apr 1-10 N / Oct 1-10 S)
	if cherry_on:
		out["active"] = true
		out["id"] = "cherry_blossom"
		out["name"] = "樱花祭"
		out["phase"] = "live"
		out["host_id"] = "secretary_kui"
		out["plaza_booth"] = "none"
		out["ends_in_sec"] = maxi(0, (dk + 1) * 86400 + 18000 - local_sec)
		return out

	return out


func evaluate_active_event(clock: IsleClockScript, db: IsleContentDBScript = null) -> Dictionary:
	if clock == null:
		return {"active": false, "id": "", "name": "", "phase": "none", "host_id": "", "plaza_booth": "none", "cherry_blossom_active": false, "rolled_back": false}
	var local_sec := clock.get_local_unix_sec()
	var cur_dk := clock.get_current_day_key()
	var rb := clock.is_clock_rolled_back() or (cur_dk < clock.high_water_day_key)
	var hemi := clock.hemisphere
	var min_bucket := int(floor(float(local_sec) / 60.0))
	if min_bucket == _ev_cache_minute and hemi == _ev_cache_hemi and rb == _ev_cache_rb and not _ev_cache_dict.is_empty():
		if local_sec != _ev_cache_last_sec:
			_ev_cache_last_sec = local_sec
			var is_nye_celeb := (String(_ev_cache_dict.get("id", "")) == "nye_countdown" and String(_ev_cache_dict.get("phase", "")) == "celebration")
			if not is_nye_celeb:
				var s_mid := maxi(0, _ev_cache_mid_sec - local_sec)
				_ev_cache_dict["sec_to_midnight"] = s_mid
				_ev_cache_dict["countdown_text"] = format_hms(s_mid)
			_ev_cache_dict["ends_in_sec"] = maxi(0, _ev_cache_end_sec - local_sec) if _ev_cache_end_sec > 0 else 0
		return _ev_cache_dict
	var ev := evaluate_event_for_local_sec(local_sec, hemi, rb, db)
	_ev_cache_minute = min_bucket
	_ev_cache_hemi = hemi
	_ev_cache_rb = rb
	_ev_cache_last_sec = local_sec
	_ev_cache_mid_sec = (int(ev.get("day_key", cur_dk)) + 1) * 86400
	var ends_in := int(ev.get("ends_in_sec", 0))
	_ev_cache_end_sec = (local_sec + ends_in) if ends_in > 0 else 0
	_ev_cache_dict = ev
	return ev


func is_cherry_blossom_active(clock: IsleClockScript) -> bool:
	if clock == null:
		return false
	var cur_dk := clock.get_current_day_key()
	if clock.is_clock_rolled_back() or cur_dk < clock.high_water_day_key:
		return false
	var gdt := IsleClockScript.get_game_day_datetime(cur_dk)
	return is_cherry_blossom_date(int(gdt["month"]), int(gdt["day"]), clock.hemisphere)


func is_derby_running_for(kind: String) -> bool:
	return derby_active and derby_kind == kind and derby_time_left_s > 0.0


func can_box_derby_catch(kind: String) -> bool:
	if not is_derby_running_for(kind):
		return false
	var box := fish_derby_box if kind == "fish" else bug_derby_box
	return box.size() < MAX_DERBY_BOX


func record_derby_overflow_catch(kind: String) -> Dictionary:
	## Counts round points cleanly when derby box is already 40/40 and catch routed to pockets!
	if not is_derby_running_for(kind):
		return {"ok": false, "reason": "derby_not_active"}
	derby_catches_round += 1
	return {
		"ok": true,
		"kind": kind,
		"boxed": false,
		"catches_round": derby_catches_round,
		"bonus_active": derby_catches_round >= 3,
	}


func build_public_observation(clock: IsleClockScript, db: IsleContentDBScript = null) -> Dictionary:
	var ev := evaluate_active_event(clock, db)
	var rb := bool(ev.get("rolled_back", false))
	if rb:
		return {"active": false, "id": "", "name": "", "phase": "none", "host_id": "", "plaza_booth": "none", "rolled_back": true}
	return {
		"active": bool(ev.get("active", false)),
		"id": String(ev.get("id", "")),
		"name": String(ev.get("name", "")),
		"phase": String(ev.get("phase", "none")),
		"host_id": String(ev.get("host_id", "")),
		"plaza_booth": String(ev.get("plaza_booth", "none")),
		"ends_in_sec": int(ev.get("ends_in_sec", 0)),
		"custom_fireworks_queued": firework_queue.size(),
		"celebration_year": int(ev.get("celebration_year", 2026)),
		"cherry_blossom_active": bool(ev.get("cherry_blossom_active", false)),
		"derby_active": derby_active,
		"derby_kind": derby_kind,
		"derby_time_left_s": snappedf(derby_time_left_s, 0.1),
		"rolled_back": false,
	}


# ==============================================================================
# Universal Full-Pocket Safe Reward Delivery Helper
# ==============================================================================

static func _mailbox_unclaimed_count(mailbox: IsleMailboxScript) -> int:
	if mailbox == null:
		return 0
	var n := 0
	for lv in mailbox.letters:
		if lv is Dictionary and not bool((lv as Dictionary).get("claimed", false)):
			n += 1
	return n


func _can_deliver_rewards(item_ids: Array[String], pockets: IslePocketsScript, mailbox: IsleMailboxScript, force_mail: bool = false) -> Dictionary:
	if item_ids.is_empty():
		return {"ok": true}
	var overflow := 0
	if force_mail or pockets == null:
		overflow = item_ids.size()
	else:
		var free_slots := 0
		for sv in pockets.slots:
			if sv is Dictionary and (sv as Dictionary).is_empty():
				free_slots += 1
		if item_ids.size() == 1:
			overflow = 0 if pockets.can_add(item_ids[0], 1) else 1
		else:
			overflow = maxi(0, item_ids.size() - free_slots)
	if overflow <= 0:
		return {"ok": true}
	if mailbox == null:
		return {"ok": false, "reason": "pocket_and_mailbox_unavailable"}
	if _mailbox_unclaimed_count(mailbox) + overflow > IsleMailboxScript.MAX_LETTERS:
		return {"ok": false, "reason": "mailbox_full"}
	return {"ok": true}


func _deliver_reward_item(
	item_id: String,
	qty: int,
	sender_name: String,
	subject: String,
	body: String,
	cur_dk: int,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript,
	variant: String = "",
	meta: Dictionary = {},
	force_mail: bool = false
) -> Dictionary:
	if not force_mail and pockets != null and pockets.can_add(item_id, qty, variant, meta):
		var ar := pockets.add_item(item_id, qty, -1, variant, meta)
		if bool(ar.get("ok", false)):
			return {"ok": true, "item_id": item_id, "qty": qty, "delivered_to": "pockets"}
	if mailbox != null:
		if _mailbox_unclaimed_count(mailbox) >= IsleMailboxScript.MAX_LETTERS:
			return {"ok": false, "reason": "mailbox_full"}
		var mail := mailbox.deliver_letter(sender_name, subject, body, cur_dk, {
			"item_id": item_id,
			"qty": qty,
			"variant": variant,
			"meta": meta.duplicate(true),
		})
		return {"ok": true, "item_id": item_id, "qty": qty, "delivered_to": "mailbox", "mail_id": String(mail.get("id", ""))}
	return {"ok": false, "reason": "pocket_and_mailbox_unavailable"}


func _draw_from_cycle(rem: Array[String], full_pool: Array, world_seed: int, stream_tag: String, salt: int) -> String:
	if rem.is_empty():
		var fresh: Array[String] = []
		for x in full_pool:
			fresh.append(String(x))
		var rng := IsleRngScript.for_stream(world_seed, stream_tag, salt)
		for i in range(fresh.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp := fresh[i]
			fresh[i] = fresh[j]
			fresh[j] = tmp
		for s in fresh:
			rem.append(s)
	if rem.is_empty():
		return ""
	return String(rem.pop_back())


# ==============================================================================
# Day Rollover Hook (Cherry Blossom Picnic Gift + Auto-Reset Ephemeral Derby)
# ==============================================================================

func on_day_rollover(
	cur_dk: int,
	hw_dk: int,
	hemisphere: String,
	rolled_back: bool,
	diy: IsleDiyScript,
	mailbox: IsleMailboxScript,
	nook_miles: Variant = null
) -> Dictionary:
	bootstrapped = true
	# Clear any stale active derby from a previous day cleanly
	if derby_active and derby_day_key != cur_dk:
		derby_active = false
		derby_kind = ""
		derby_time_left_s = 0.0
		derby_catches_round = 0
	var out := {"sakura_picnic_granted": false}
	if rolled_back or cur_dk < hw_dk:
		return out
	var gdt := IsleClockScript.get_game_day_datetime(cur_dk)
	var gy := int(gdt["year"])
	var gm := int(gdt["month"])
	var gd := int(gdt["day"])
	if is_cherry_blossom_date(gm, gd, hemisphere) and gy > sakura_picnic_max_year:
		sakura_picnic_max_year = gy
		if diy != null and not diy.is_learned("diy_outdoor_picnic_set"):
			diy.learn_recipe("diy_outdoor_picnic_set", nook_miles)
			out["sakura_picnic_granted"] = true
			if mailbox != null:
				mailbox.deliver_letter(
					"小葵",
					"樱花祭开幕贺礼：野餐布配方",
					"MaiValley迎来一年一度的樱花祭啦！已为你同步录入「樱花野餐布套组」DIY 配方，快挥动捕虫网收集飘落的樱花花瓣吧！",
					cur_dk
				)
	return out


# ==============================================================================
# 1. Cherry Blossom Season: Swirling Net-Catchable 3D Petals & Seasonal DIY Pool
# ==============================================================================

func get_unlearned_cherry_blossom_diys(diy: IsleDiyScript, db: IsleContentDBScript) -> Array[String]:
	var out: Array[String] = []
	if diy == null or db == null:
		return out
	var ev_d := db.get_seasonal_event("cherry_blossom")
	for rid_v in (ev_d.get("diy_pool", []) as Array):
		var rid := String(rid_v)
		if not rid.is_empty() and not diy.is_learned(rid):
			out.append(rid)
	return out


func tick_runtime(delta: float, clock: IsleClockScript, player_world_pos: Vector3, plaza_center_world: Vector3, designs: Variant = null, pre_eval_ev: Dictionary = {}) -> Dictionary:
	## Advances ephemeral active derby countdown, swirling cherry blossom petals, and live sky fireworks!
	var res := {"derby_expired": false, "burst_spawned": false}
	var dt := clampf(delta, 0.0, 0.25)
	if derby_active:
		derby_time_left_s = maxf(0.0, derby_time_left_s - dt)
		if derby_time_left_s <= 0.0:
			res["derby_expired"] = true

	var ev := pre_eval_ev if not pre_eval_ev.is_empty() else evaluate_active_event(clock)
	if bool(ev.get("cherry_blossom_active", false)) and not bool(ev.get("rolled_back", false)):
		for i in range(active_petals.size() - 1, -1, -1):
			var p := active_petals[i]
			p["ttl"] = float(p.get("ttl", 0.0)) - dt
			p["phase"] = float(p.get("phase", 0.0)) + dt * 1.65
			var bp: Vector3 = p.get("base_pos", player_world_pos) as Vector3
			var ph := float(p["phase"])
			p["world_pos"] = bp + Vector3(sin(ph) * 0.85, 1.15 + sin(ph * 1.4) * 0.22, cos(ph * 0.8) * 0.72)
			if float(p["ttl"]) <= 0.0 or (p["world_pos"] as Vector3).distance_to(player_world_pos) > 26.0:
				active_petals.remove_at(i)
		if active_petals.size() < 4:
			_ephem_seq += 1
			var ang := float((_ephem_seq * 137) % 360) * PI / 180.0
			var rad := 4.2 + float(_ephem_seq % 4) * 1.4
			var bp2 := player_world_pos + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
			active_petals.append({
				"uid": "petal_%d" % _ephem_seq,
				"base_pos": bp2,
				"world_pos": bp2 + Vector3(0.0, 1.2, 0.0),
				"phase": float(_ephem_seq) * 0.7,
				"ttl": 28.0,
			})
	else:
		if not active_petals.is_empty():
			active_petals.clear()

	# Live Sky Fireworks (during August Fireworks Show, NYE Midnight Celebration, OR Spring Festival Eve/Day1 Night!)
	var ev_id := String(ev.get("id", ""))
	var spring_fw := (ev_id == "spring_festival" and bool(ev.get("fireworks_evening", false)))
	var fw_on := (ev_id == "fireworks_show" and String(ev.get("phase", "")) == "live") \
		or (ev_id == "nye_countdown" and String(ev.get("phase", "")) == "celebration") \
		or spring_fw
	if fw_on:
		for i in range(live_bursts.size() - 1, -1, -1):
			var b := live_bursts[i]
			b["progress"] = float(b.get("progress", 0.0)) + dt * 0.42
			if float(b["progress"]) >= 1.0:
				live_bursts.remove_at(i)
		firework_timer_s -= dt
		if firework_timer_s <= 0.0:
			firework_timer_s = 1.15 if (ev_id == "nye_countdown" or spring_fw) else 2.25
			spawn_firework_burst(plaza_center_world, designs, ev_id == "nye_countdown")
			res["burst_spawned"] = true
	else:
		if not live_bursts.is_empty():
			live_bursts.clear()
	return res


func spawn_firework_burst(plaza_center_world: Vector3, designs: Variant = null, force_starburst: bool = false) -> Dictionary:
	_ephem_seq += 1
	var mode := 0
	var slot_idx := 0
	var slots_n := 0
	if designs != null and designs.get("slots") is Array:
		slots_n = (designs.get("slots") as Array).size()
	if not force_starburst and not firework_queue.is_empty() and slots_n > 0:
		mode = 1 if (_ephem_seq % 2 == 0) else 0
		if mode == 1:
			slot_idx = clampi(firework_queue[posmod(firework_cursor, firework_queue.size())], 0, slots_n - 1)
			firework_cursor = (firework_cursor + 1) % maxi(1, firework_queue.size())
	var side_s := -1.0 if (_ephem_seq % 2 == 1) else 1.0
	var ox := side_s * (3.4 + float(_ephem_seq % 3) * 1.15)
	var oy := 3.4 + float(_ephem_seq % 3) * 0.55
	var oz := -3.2 - float(_ephem_seq % 2) * 0.85
	var burst := {
		"uid": "fw_%d" % _ephem_seq,
		"slot_idx": slot_idx,
		"mode": mode,
		"progress": 0.22,
		"pos": plaza_center_world + Vector3(ox, oy, oz),
		"color_idx": _ephem_seq % 4,
	}
	live_bursts.append(burst)
	while live_bursts.size() > 5:
		live_bursts.pop_front()
	return burst


func spawn_petal_at(world_pos: Vector3) -> Dictionary:
	_ephem_seq += 1
	var rec := {
		"uid": "petal_%d" % _ephem_seq,
		"base_pos": world_pos,
		"world_pos": world_pos + Vector3(0.0, 1.15, 0.0),
		"phase": 0.0,
		"ttl": 30.0,
	}
	active_petals.append(rec)
	return rec


func try_catch_petal_with_net(
	player_pos: Vector3,
	facing_xz: Vector2,
	clock: IsleClockScript,
	pockets: IslePocketsScript,
	nook_miles: Variant = null
) -> Dictionary:
	if clock == null:
		return {"ok": false, "reason": "no_clock"}
	if clock.is_clock_rolled_back() or clock.get_current_day_key() < clock.high_water_day_key:
		return {"ok": false, "reason": "clock_rolled_back"}
	if not is_cherry_blossom_active(clock):
		return {"ok": false, "reason": "not_cherry_blossom"}
	if pockets == null or active_petals.is_empty():
		return {"ok": false, "reason": "no_petal_nearby"}
	var f_dir := facing_xz.normalized() if facing_xz.length_squared() > 0.001 else Vector2(0.0, 1.0)
	var hit_idx := -1
	var best_d := 3.15
	for i in range(active_petals.size()):
		var p := active_petals[i]
		var wp: Vector3 = p.get("world_pos", Vector3.ZERO) as Vector3
		var d2 := Vector2(wp.x - player_pos.x, wp.z - player_pos.z)
		var dist := d2.length()
		if dist <= best_d:
			var dot_f := 1.0 if dist < 0.75 else d2.normalized().dot(f_dir)
			if dot_f >= -0.15:
				best_d = dist
				hit_idx = i
	if hit_idx < 0:
		return {"ok": false, "reason": "missed_petal"}
	if not pockets.can_add("cherry_blossom_petal", 1):
		return {"ok": false, "reason": "pocket_full"}
	pockets.add_item("cherry_blossom_petal", 1)
	active_petals.remove_at(hit_idx)
	petals_caught_total += 1
	if nook_miles != null and nook_miles.has_method("record_stat"):
		nook_miles.call("record_stat", "petals_caught", 1)
	return {"ok": true, "item_id": "cherry_blossom_petal", "petals_caught_total": petals_caught_total}


# ==============================================================================
# 2 & 3. Fishing Tourney (浪花) & Bug-Off (蝉鸣)
# ==============================================================================

func start_derby(kind: String, clock: IsleClockScript, wallet: IsleWalletScript) -> Dictionary:
	if kind != "fish" and kind != "bug":
		return {"ok": false, "reason": "invalid_derby_kind"}
	var ev := evaluate_active_event(clock)
	var expected_ev := "fishing_tourney" if kind == "fish" else "bug_off"
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != expected_ev or String(ev.get("phase", "")) != "derby":
		return {"ok": false, "reason": "derby_not_open"}
	if derby_active:
		return {"ok": false, "reason": "derby_already_running"}
	var box := fish_derby_box if kind == "fish" else bug_derby_box
	if box.size() >= MAX_DERBY_BOX:
		return {"ok": false, "reason": "derby_box_full"}
	var cur_dk := int(ev["day_key"])
	var free_hw := fish_free_entry_hw_dk if kind == "fish" else bug_free_entry_hw_dk
	var fee := 0
	if free_hw < cur_dk:
		if kind == "fish":
			fish_free_entry_hw_dk = cur_dk
		else:
			bug_free_entry_hw_dk = cur_dk
	else:
		fee = 500
		if wallet == null or not wallet.spend_any(fee):
			return {"ok": false, "reason": "insufficient_bells", "fee": fee}
	derby_active = true
	derby_kind = kind
	derby_day_key = cur_dk
	derby_time_left_s = DERBY_DURATION_SEC
	derby_catches_round = 0
	return {"ok": true, "kind": kind, "fee": fee, "duration_sec": DERBY_DURATION_SEC}


func record_derby_catch(kind: String, item_id: String, sell_price: int, meta: Dictionary = {}, variant: String = "", db: IsleContentDBScript = null) -> Dictionary:
	if not is_derby_running_for(kind):
		return {"ok": false, "reason": "derby_not_active"}
	var box := fish_derby_box if kind == "fish" else bug_derby_box
	if box.size() >= MAX_DERBY_BOX:
		return {"ok": false, "reason": "derby_box_full"}
	var is_hg := IslePocketsScript.is_harbor_gift_meta(meta)
	var rec := {
		"id": item_id,
		"variant": variant,
		"meta": meta.duplicate(true),
		"sell_price": 0 if is_hg else maxi(1, sell_price),
	}
	if db != null:
		rec["sell_price"] = _authoritative_box_sell_price(rec, kind, db)
	box.append(rec)
	derby_catches_round += 1
	return {
		"ok": true,
		"kind": kind,
		"item_id": item_id,
		"catches_round": derby_catches_round,
		"box_count": box.size(),
		"bonus_active": derby_catches_round >= 3,
	}


func settle_derby_round(
	clock: IsleClockScript,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript,
	db: IsleContentDBScript
) -> Dictionary:
	if not derby_active:
		return {"ok": false, "reason": "no_active_derby"}
	var kind := derby_kind
	var catches := derby_catches_round
	var bonus := 2 if catches >= 3 else 0
	var cur_dk := clock.get_current_day_key() if clock != null else maxi(0, derby_day_key)
	var rb := (clock != null and (clock.is_clock_rolled_back() or cur_dk < clock.high_water_day_key))
	var pts := 0 if rb else (catches + bonus)

	derby_active = false
	derby_kind = ""
	derby_time_left_s = 0.0
	derby_catches_round = 0

	var new_trophies: Array[Dictionary] = []
	var ev_id := "fishing_tourney" if kind == "fish" else "bug_off"
	var host_nm := "浪花" if kind == "fish" else "蝉鸣"
	if kind == "fish":
		fish_pts_balance += pts
		fish_pts_lifetime += pts
	else:
		bug_pts_balance += pts
		bug_pts_lifetime += pts

	if not rb and db != null:
		var ev_def := db.get_seasonal_event(ev_id)
		var lifetime := fish_pts_lifetime if kind == "fish" else bug_pts_lifetime
		var awarded := fish_trophies_awarded if kind == "fish" else bug_trophies_awarded
		for tr_v in (ev_def.get("trophies", []) as Array):
			var tr := tr_v as Dictionary
			var tier := String(tr.get("tier", ""))
			var req_pts := int(tr.get("pts", 100))
			var tiid := String(tr.get("item_id", ""))
			if lifetime >= req_pts and not awarded.has(tier) and not tiid.is_empty():
				var t_nm := db.get_item_name(tiid)
				var deliv := _deliver_reward_item(
					tiid, 1, host_nm,
					"%s纪念奖杯：%s" % ["钓鱼大会" if kind == "fish" else "捕虫大会", t_nm],
					"恭喜累计突破 %d 赛会积分！这是专属于你的荣誉奖杯，已妥善送达。" % req_pts,
					cur_dk, pockets, mailbox
				)
				if bool(deliv.get("ok", false)):
					awarded.append(tier)
					new_trophies.append({"tier": tier, "item_id": tiid, "delivered_to": String(deliv.get("delivered_to", ""))})

	return {
		"ok": true,
		"kind": kind,
		"catches": catches,
		"bonus": bonus,
		"points_earned": pts,
		"balance": fish_pts_balance if kind == "fish" else bug_pts_balance,
		"lifetime": fish_pts_lifetime if kind == "fish" else bug_pts_lifetime,
		"new_trophies": new_trophies,
	}


func redeem_derby_swag(
	kind: String,
	clock: IsleClockScript,
	world_seed: int,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript,
	db: IsleContentDBScript
) -> Dictionary:
	if kind != "fish" and kind != "bug":
		return {"ok": false, "reason": "invalid_derby_kind"}
	var ev := evaluate_active_event(clock, db)
	var expected_ev := "fishing_tourney" if kind == "fish" else "bug_off"
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != expected_ev:
		return {"ok": false, "reason": "event_not_active"}
	var bal := fish_pts_balance if kind == "fish" else bug_pts_balance
	if bal < 10:
		return {"ok": false, "reason": "insufficient_points", "balance": bal}
	var ev_def := db.get_seasonal_event(expected_ev) if db != null else {}
	var pool: Array = ev_def.get("swag_pool", []) as Array
	if pool.is_empty():
		return {"ok": false, "reason": "empty_swag_pool"}
	var cur_dk := int(ev["day_key"])
	var rem := fish_swag_cycle_rem if kind == "fish" else bug_swag_cycle_rem
	var rem_backup := rem.duplicate()
	var salt := cur_dk * 37 + (fish_pts_lifetime if kind == "fish" else bug_pts_lifetime) + bal
	var picked := _draw_from_cycle(rem, pool, world_seed, "m8_swag_" + kind, salt)
	if picked.is_empty():
		return {"ok": false, "reason": "draw_failed"}
	var pre_chk := _can_deliver_rewards([picked], pockets, mailbox)
	if not bool(pre_chk.get("ok", false)):
		rem.assign(rem_backup)
		return pre_chk
	var host_nm := "浪花" if kind == "fish" else "蝉鸣"
	var deliv := _deliver_reward_item(
		picked, 1, host_nm,
		"赛会积分兑换好礼：%s" % (db.get_item_name(picked) if db != null else picked),
		"感谢参加本次赛会！口袋暂满时已自动寄往你的海岛信箱。",
		cur_dk, pockets, mailbox
	)
	if not bool(deliv.get("ok", false)):
		rem.assign(rem_backup)
		return deliv
	if kind == "fish":
		fish_pts_balance -= 10
	else:
		bug_pts_balance -= 10
	return {
		"ok": true,
		"kind": kind,
		"item_id": picked,
		"delivered_to": String(deliv.get("delivered_to", "")),
		"balance": fish_pts_balance if kind == "fish" else bug_pts_balance,
	}


func empty_derby_box(
	kind: String,
	mode: String,
	pockets: IslePocketsScript,
	wallet: IsleWalletScript,
	db: IsleContentDBScript,
	native_fruit: String = "fruit_apple",
	clock: IsleClockScript = null
) -> Dictionary:
	if kind != "fish" and kind != "bug":
		return {"ok": false, "reason": "invalid_derby_kind"}
	var box := fish_derby_box if kind == "fish" else bug_derby_box
	if box.is_empty():
		return {"ok": false, "reason": "box_empty"}
	if mode == "sell_premium":
		if clock != null:
			var cur_dk := clock.get_current_day_key()
			if clock.is_clock_rolled_back() or cur_dk < clock.high_water_day_key:
				return {"ok": false, "reason": "clock_rolled_back"}
		var total_bells := 0
		var sold_n := box.size()
		for rec in box:
			var unit_p := _authoritative_box_sell_price(rec, kind, db, native_fruit) if db != null else (0 if IslePocketsScript.is_harbor_gift_slot(rec) else maxi(1, int(rec.get("sell_price", 1))))
			if unit_p > 0:
				total_bells += int((unit_p * 3) / 2)
		if wallet == null:
			return {"ok": false, "reason": "no_wallet"}
		var cr := wallet.credit_bells(total_bells, true)
		if not bool(cr.get("ok", false)):
			return {"ok": false, "reason": String(cr.get("reason", "wallet_and_abd_full")), "bells": total_bells}
		box.clear()
		return {"ok": true, "mode": "sell_premium", "count": sold_n, "bells": total_bells}
	if mode == "claim":
		if pockets == null:
			return {"ok": false, "reason": "no_pockets"}
		var moved := 0
		while not box.is_empty():
			var rec := box[0]
			var iid := String(rec.get("id", ""))
			var md: Dictionary = (rec.get("meta", {}) as Dictionary) if (rec.get("meta") is Dictionary) else {}
			if not pockets.can_add(iid, 1, String(rec.get("variant", "")), md):
				break
			pockets.add_item(iid, 1, -1, String(rec.get("variant", "")), md)
			box.remove_at(0)
			moved += 1
		if moved == 0:
			return {"ok": false, "reason": "pocket_full"}
		return {"ok": true, "mode": "claim", "moved": moved, "remaining": box.size()}
	return {"ok": false, "reason": "invalid_mode"}


# ==============================================================================
# 4. August Fireworks Show (阿灿): Raffle Stall & 10-Slot Custom Design Sky Queue
# ==============================================================================

func draw_firework_raffle(
	clock: IsleClockScript,
	world_seed: int,
	wallet: IsleWalletScript,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript,
	db: IsleContentDBScript
) -> Dictionary:
	var ev := evaluate_active_event(clock, db)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "fireworks_show":
		return {"ok": false, "reason": "fireworks_not_active"}
	var ev_def := db.get_seasonal_event("fireworks_show") if db != null else {}
	var pool: Array = ev_def.get("raffle_pool", []) as Array
	if pool.is_empty():
		return {"ok": false, "reason": "empty_raffle_pool"}
	var cur_dk := int(ev["day_key"])
	var rem_backup := raffle_cycle_rem.duplicate()
	var picked := _draw_from_cycle(raffle_cycle_rem, pool, world_seed, "m8_firework_raffle", cur_dk * 41 + raffle_draws_total)
	if picked.is_empty():
		return {"ok": false, "reason": "empty_raffle_pool"}
	var pre_chk := _can_deliver_rewards([picked], pockets, mailbox)
	if not bool(pre_chk.get("ok", false)):
		raffle_cycle_rem.assign(rem_backup)
		return pre_chk
	if wallet == null or not wallet.spend_any(500):
		raffle_cycle_rem.assign(rem_backup)
		return {"ok": false, "reason": "insufficient_bells"}
	var deliv := _deliver_reward_item(
		picked, 1, "阿灿",
		"仲夏花火抽签奖品：%s" % (db.get_item_name(picked) if db != null else picked),
		"恭喜在花火小摊抽中夏夜好礼！口袋满时已为你寄回信箱。",
		cur_dk, pockets, mailbox
	)
	if not bool(deliv.get("ok", false)):
		raffle_cycle_rem.assign(rem_backup)
		return deliv
	raffle_draws_total += 1
	return {
		"ok": true,
		"item_id": picked,
		"delivered_to": String(deliv.get("delivered_to", "")),
		"raffle_draws_total": raffle_draws_total,
	}


func set_firework_queue(slot_indices: Array, designs: Variant) -> Dictionary:
	var max_slots := 0
	if designs != null and designs.get("slots") is Array:
		max_slots = (designs.get("slots") as Array).size()
	if max_slots <= 0:
		return {"ok": false, "reason": "no_designs_available"}
	if slot_indices.size() > MAX_FIREWORK_QUEUE:
		return {"ok": false, "reason": "queue_too_long"}
	var clean: Array[int] = []
	for sv in slot_indices:
		var iv := -1
		if sv is int:
			iv = int(sv)
		elif sv is float and not is_nan(float(sv)) and not is_inf(float(sv)) and float(sv) == floor(float(sv)):
			iv = int(sv)
		else:
			return {"ok": false, "reason": "invalid_slot_index"}
		if iv < 0 or iv >= max_slots:
			return {"ok": false, "reason": "slot_out_of_range"}
		clean.append(iv)
	if clean.is_empty():
		clean.append(0)
	firework_queue = clean
	firework_cursor = 0
	return {"ok": true, "firework_queue": firework_queue.duplicate()}


func on_design_slot_deleted(removed_idx: int, remaining_slots: int) -> void:
	## Maintains strict index integrity whenever the player deletes a slot in IsleDesigns!
	var next_q: Array[int] = []
	for si in firework_queue:
		if si == removed_idx:
			continue
		var shifted := si - 1 if si > removed_idx else si
		if shifted >= 0 and shifted < remaining_slots:
			next_q.append(shifted)
	if next_q.is_empty() and remaining_slots > 0:
		next_q.append(0)
	firework_queue = next_q
	firework_cursor = 0


# ==============================================================================
# 5. Pumpkin Night (南瓜爵): Oct 1-31 Daily Shop Candy & Oct 31 Trades
# ==============================================================================

func can_buy_october_candy_today(clock: IsleClockScript) -> bool:
	if clock == null:
		return false
	var cur_dk := clock.get_current_day_key()
	if clock.is_clock_rolled_back() or cur_dk < clock.high_water_day_key:
		return false
	var gdt := IsleClockScript.get_game_day_datetime(cur_dk)
	return int(gdt["month"]) == 10 and cur_dk > candy_shop_hw_dk


func buy_october_candy(clock: IsleClockScript, wallet: IsleWalletScript, pockets: IslePocketsScript, town_hall: Variant = null) -> Dictionary:
	if clock == null or wallet == null or pockets == null:
		return {"ok": false, "reason": "unavailable"}
	var cur_dk := clock.get_current_day_key()
	if clock.is_clock_rolled_back() or cur_dk < clock.high_water_day_key:
		return {"ok": false, "reason": "clock_rolled_back"}
	var gdt := IsleClockScript.get_game_day_datetime(cur_dk)
	if int(gdt["month"]) != 10:
		return {"ok": false, "reason": "not_october"}
	if cur_dk <= candy_shop_hw_dk:
		return {"ok": false, "reason": "daily_candy_limit_reached"}
	var price := 120
	if town_hall != null:
		price = town_hall.apply_buy_price(price)
	if not pockets.can_add("item_candy", 1):
		return {"ok": false, "reason": "pocket_full"}
	if not wallet.spend_any(price):
		return {"ok": false, "reason": "insufficient_bells"}
	pockets.add_item("item_candy", 1)
	candy_shop_hw_dk = cur_dk
	return {"ok": true, "item_id": "item_candy", "price": price}


func trade_pumpkin_candy(
	target_id: String,
	give_item_id: String,
	clock: IsleClockScript,
	world_seed: int,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript,
	db: IsleContentDBScript,
	villagers_ref: Variant = null
) -> Dictionary:
	var ev := evaluate_active_event(clock, db)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "pumpkin_night":
		return {"ok": false, "reason": "pumpkin_night_not_active"}
	if give_item_id != "item_candy" and give_item_id != "item_lollipop":
		return {"ok": false, "reason": "need_candy_or_lollipop"}
	if target_id.strip_edges().is_empty():
		return {"ok": false, "reason": "invalid_target"}
	if target_id != "host_nanguajue":
		if give_item_id == "item_lollipop":
			return {"ok": false, "reason": "lollipop_for_host_only"}
		if villagers_ref != null and villagers_ref.get("roster") is Dictionary:
			var ros_chk := villagers_ref.get("roster") as Dictionary
			if not ros_chk.is_empty() and not ros_chk.has(target_id):
				return {"ok": false, "reason": "invalid_villager"}
	if pockets == null or pockets.count_item(give_item_id) < 1:
		return {"ok": false, "reason": "missing_treat"}
	var gy := int(ev["year"])
	var cur_dk := int(ev["day_key"])
	var ev_def := db.get_seasonal_event("pumpkin_night") if db != null else {}
	var v_rewards_pool: Array = ev_def.get("villager_rewards", []) as Array
	var rem_backup := pumpkin_villager_cycle_rem.duplicate()
	var reaction_unlocked := ""

	if target_id == "host_nanguajue":
		var next_tier_claimed := pumpkin_host_tier_claimed if pumpkin_host_tier_year == gy else 0
		var reward_iid := ""
		var will_advance_tier := false
		if give_item_id == "item_lollipop":
			var tiers: Array = ev_def.get("host_lollipop_tiers", []) as Array
			if next_tier_claimed < tiers.size():
				var td := tiers[next_tier_claimed] as Dictionary
				reward_iid = String(td.get("item_id", "furn_spooky_carriage"))
				reaction_unlocked = String(td.get("reaction_id", ""))
				will_advance_tier = true
			else:
				if v_rewards_pool.is_empty():
					return {"ok": false, "reason": "empty_reward_pool"}
				reward_iid = _draw_from_cycle(pumpkin_villager_cycle_rem, v_rewards_pool, world_seed, "m8_pumpkin_vil", cur_dk * 19 + candy_trades_count + 1)
		else:
			if v_rewards_pool.is_empty():
				return {"ok": false, "reason": "empty_reward_pool"}
			reward_iid = _draw_from_cycle(pumpkin_villager_cycle_rem, v_rewards_pool, world_seed, "m8_pumpkin_vil", cur_dk * 19 + candy_trades_count + 1)
			if candy_trades_count == 0:
				reaction_unlocked = "haunt"
		if reward_iid.is_empty():
			pumpkin_villager_cycle_rem.assign(rem_backup)
			return {"ok": false, "reason": "empty_reward_pool"}
		var pre_h := _can_deliver_rewards([reward_iid], pockets, mailbox)
		if not bool(pre_h.get("ok", false)):
			pumpkin_villager_cycle_rem.assign(rem_backup)
			return pre_h
		if not bool(pockets.consume_items({give_item_id: 1}).get("ok", false)):
			pumpkin_villager_cycle_rem.assign(rem_backup)
			return {"ok": false, "reason": "consume_failed"}
		var deliv := _deliver_reward_item(
			reward_iid, 1, "南瓜爵",
			"秋夜南瓜节回礼：%s" % (db.get_item_name(reward_iid) if db != null else reward_iid),
			"嘻嘻，多谢你的甜蜜贡品！这件秋夜珍藏家具已送达。",
			cur_dk, pockets, mailbox
		)
		if not bool(deliv.get("ok", false)):
			pumpkin_villager_cycle_rem.assign(rem_backup)
			return deliv
		candy_trades_count += 1
		if pumpkin_host_tier_year != gy:
			pumpkin_host_tier_year = gy
			pumpkin_host_tier_claimed = 0
		if will_advance_tier:
			pumpkin_host_tier_claimed += 1
		if not reaction_unlocked.is_empty() and villagers_ref != null and villagers_ref.has_method("unlock_reaction"):
			villagers_ref.call("unlock_reaction", reaction_unlocked)
		return {"ok": true, "target": target_id, "reward_item": reward_iid, "reaction_unlocked": reaction_unlocked, "delivered_to": String(deliv.get("delivered_to", ""))}

	# Villager trade: grants spooky furniture + alternating lollipop using dedicated villager trade parity!
	var next_vil_cnt := pumpkin_villager_trades_count + 1
	var give_lollipop := (next_vil_cnt % 2 == 1)
	var reward_v := ""
	if give_lollipop:
		reward_v = "item_lollipop"
	else:
		if v_rewards_pool.is_empty():
			return {"ok": false, "reason": "empty_reward_pool"}
		reward_v = _draw_from_cycle(pumpkin_villager_cycle_rem, v_rewards_pool, world_seed, "m8_pumpkin_vil", cur_dk * 19 + candy_trades_count + 1)
	if reward_v.is_empty():
		pumpkin_villager_cycle_rem.assign(rem_backup)
		return {"ok": false, "reason": "empty_reward_pool"}
	var pre_v := _can_deliver_rewards([reward_v], pockets, mailbox)
	if not bool(pre_v.get("ok", false)):
		pumpkin_villager_cycle_rem.assign(rem_backup)
		return pre_v
	if not bool(pockets.consume_items({give_item_id: 1}).get("ok", false)):
		pumpkin_villager_cycle_rem.assign(rem_backup)
		return {"ok": false, "reason": "consume_failed"}
	var deliv_v := _deliver_reward_item(
		reward_v, 1, db.get_npc_name(target_id) if db != null else "海岛伙伴",
		"秋夜南瓜节回礼",
		"谢谢你的水果糖！这是我珍藏的秋夜小礼物。",
		cur_dk, pockets, mailbox
	)
	if not bool(deliv_v.get("ok", false)):
		pumpkin_villager_cycle_rem.assign(rem_backup)
		return deliv_v
	candy_trades_count += 1
	pumpkin_villager_trades_count = next_vil_cnt
	if candy_trades_count == 1:
		reaction_unlocked = "haunt"
		if villagers_ref != null and villagers_ref.has_method("unlock_reaction"):
			villagers_ref.call("unlock_reaction", "haunt")
	return {"ok": true, "target": target_id, "reward_item": reward_v, "reaction_unlocked": reaction_unlocked, "delivered_to": String(deliv_v.get("delivered_to", ""))}


# ==============================================================================
# 6. Harvest Feast (Chef 麦香): 4 Collaborative M7-Crop Courses & Villager Barter
# ==============================================================================

func _sync_harvest_year(gy: int) -> void:
	if harvest_year != gy:
		harvest_year = gy
		harvest_courses_done.clear()
		harvest_secrets_done.clear()


func _find_course_def(course_id: String, db: IsleContentDBScript) -> Dictionary:
	if db == null:
		return {}
	var ev_def := db.get_seasonal_event("harvest_feast")
	for cv in (ev_def.get("courses", []) as Array):
		var cd := cv as Dictionary
		if String(cd.get("id", "")) == course_id:
			return cd
	return {}


static func get_course_ingredients(cdef: Dictionary, is_lake: bool = false) -> Dictionary:
	## W0-7 / G9: Selects `lake_ingredients` on Lake maps when defined so Lake saves never soft-lock on ocean clams!
	if is_lake and cdef.has("lake_ingredients") and cdef["lake_ingredients"] is Dictionary:
		var l_ing := cdef["lake_ingredients"] as Dictionary
		if not l_ing.is_empty():
			return l_ing
	var base_v: Variant = cdef.get("ingredients", {})
	return (base_v as Dictionary) if (base_v is Dictionary) else {}


static func get_course_secret_item(cdef: Dictionary, is_lake: bool = false) -> String:
	## W0-7 / G9: Selects `lake_secret_item` on Lake maps when defined!
	if is_lake:
		var l_sec := String(cdef.get("lake_secret_item", "")).strip_edges()
		if not l_sec.is_empty():
			return l_sec
	return String(cdef.get("secret_item", "")).strip_edges()


static func get_course_display_def(cdef: Dictionary, is_lake: bool = false) -> Dictionary:
	## Returns biome-resolved course definition for UI / inspection without mutating IsleContentDB.
	if cdef.is_empty():
		return {}
	var out := cdef.duplicate(true)
	out["ingredients"] = get_course_ingredients(cdef, is_lake).duplicate(true)
	out["secret_item"] = get_course_secret_item(cdef, is_lake)
	return out


const RARE_FISH_PROTECT_PRICE_G: int = 5000


static func _is_protected_or_rare_critter_slot(sd: Dictionary, db: IsleContentDBScript) -> bool:
	var meta_v: Variant = sd.get("meta", {})
	if meta_v is Dictionary:
		var md := meta_v as Dictionary
		if bool(md.get("locked", false)) or bool(md.get("protected", false)) or bool(md.get("keepsake", false)) or not String(md.get("gift_from", "")).is_empty():
			return true
		if bool(md.get("is_rare_variant", false)):
			return true
	var var_s := String(sd.get("variant", "")).strip_edges().to_lower()
	if var_s in ["gold", "albino", "melanistic", "spotted", "midnight_gleam"]:
		return true
	var iid := String(sd.get("id", ""))
	var cat := db.get_item_category(iid) if db != null else ""
	if (cat == "fish" or cat == "sea") and db.get_sell_price(iid) >= RARE_FISH_PROTECT_PRICE_G:
		return true
	return false


func submit_harvest_course(
	course_id: String,
	clock: IsleClockScript,
	pockets: IslePocketsScript,
	diy: IsleDiyScript,
	mailbox: IsleMailboxScript,
	db: IsleContentDBScript,
	nook_miles: Variant = null,
	use_secret: bool = false,
	is_lake: bool = false
) -> Dictionary:
	var ev := evaluate_active_event(clock, db)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "harvest_feast":
		return {"ok": false, "reason": "harvest_feast_not_active"}
	if pockets == null or db == null:
		return {"ok": false, "reason": "unavailable"}
	var gy := int(ev["year"])
	var cur_dk := int(ev["day_key"])
	_sync_harvest_year(gy)
	if harvest_courses_done.has(course_id):
		return {"ok": false, "reason": "course_already_completed"}
	var cdef := _find_course_def(course_id, db)
	if cdef.is_empty():
		return {"ok": false, "reason": "unknown_course"}

	# Build exact consumption map atomically BEFORE mutating pockets!
	var req_map: Dictionary = {}
	var base_ings: Dictionary = get_course_ingredients(cdef, is_lake)
	for ik in base_ings.keys():
		var k_s := String(ik)
		req_map[k_s] = int(req_map.get(k_s, 0)) + int(base_ings[ik])

	var secret_iid := get_course_secret_item(cdef, is_lake)

	# Optional dynamic ingredient constraints (`any_of`, `any_category`, `any_fish_min_price`)
	if cdef.has("any_of"):
		var found_any := ""
		for cand_v in (cdef["any_of"] as Array):
			var cid := String(cand_v)
			if pockets.count_item(cid) >= int(req_map.get(cid, 0)) + 1:
				found_any = cid
				break
		if found_any.is_empty():
			return {"ok": false, "reason": "missing_ingredients"}
		req_map[found_any] = int(req_map.get(found_any, 0)) + 1

	if cdef.has("any_category"):
		var want_cat := String(cdef["any_category"])
		var best_iid := ""
		var best_price := 1 << 30
		var fallback_secret_iid := ""
		for s in pockets.slots:
			if s is Dictionary and not (s as Dictionary).is_empty():
				var sd := s as Dictionary
				var iid := String(sd.get("id", ""))
				if db.get_item_category(iid) != want_cat:
					continue
				if _is_protected_or_rare_critter_slot(sd, db):
					continue
				if pockets.count_item(iid) < int(req_map.get(iid, 0)) + 1:
					continue
				var sp := db.get_sell_price(iid)
				if iid == secret_iid:
					if fallback_secret_iid.is_empty():
						fallback_secret_iid = iid
					continue
				if sp < best_price:
					best_price = sp
					best_iid = iid
		var chosen_cat := best_iid if not best_iid.is_empty() else fallback_secret_iid
		if chosen_cat.is_empty():
			return {"ok": false, "reason": "missing_ingredients"}
		req_map[chosen_cat] = int(req_map.get(chosen_cat, 0)) + 1

	if cdef.has("any_fish_min_price"):
		var min_p := int(cdef["any_fish_min_price"])
		var best_fp := ""
		var best_fp_price := 1 << 30
		var fallback_fp := ""
		for s in pockets.slots:
			if s is Dictionary and not (s as Dictionary).is_empty():
				var sd := s as Dictionary
				var iid := String(sd.get("id", ""))
				if db.get_item_category(iid) != "fish":
					continue
				if _is_protected_or_rare_critter_slot(sd, db):
					continue
				var sp := db.get_sell_price(iid)
				if sp < min_p or pockets.count_item(iid) < int(req_map.get(iid, 0)) + 1:
					continue
				if iid == secret_iid:
					if fallback_fp.is_empty():
						fallback_fp = iid
					continue
				if sp < best_fp_price:
					best_fp_price = sp
					best_fp = iid
		var chosen_fp := best_fp if not best_fp.is_empty() else fallback_fp
		if chosen_fp.is_empty():
			return {"ok": false, "reason": "missing_ingredients"}
		req_map[chosen_fp] = int(req_map.get(chosen_fp, 0)) + 1

	for rk in req_map.keys():
		if pockets.count_item(String(rk)) < int(req_map[rk]):
			return {"ok": false, "reason": "missing_ingredients", "missing": String(rk)}

	# Opt-in secret ingredient enhancement (never silently confiscates rare secret items unless opted in!)
	var used_secret := false
	if use_secret and not secret_iid.is_empty() and pockets.count_item(secret_iid) >= int(req_map.get(secret_iid, 0)) + 1:
		req_map[secret_iid] = int(req_map.get(secret_iid, 0)) + 1
		used_secret = true

	var r_iid := String(cdef.get("reward_item", ""))
	var will_grand_complete := (harvest_courses_done.size() + 1 >= VALID_HARVEST_COURSES.size())
	var g_cdef := _find_course_def("course_grand_meuniere", db) if will_grand_complete else {}
	var bonus_iid := String(g_cdef.get("grand_bonus_item", "furn_harvest_feast_table")) if will_grand_complete else ""
	var expected_rewards: Array[String] = []
	if not r_iid.is_empty():
		expected_rewards.append(r_iid)
	if will_grand_complete and not bonus_iid.is_empty():
		expected_rewards.append(bonus_iid)
	var pre_chk := _can_deliver_rewards(expected_rewards, pockets, mailbox)
	if not bool(pre_chk.get("ok", false)):
		return pre_chk

	if not bool(pockets.consume_items(req_map).get("ok", false)):
		return {"ok": false, "reason": "consume_failed"}

	var rewards_given: Array[String] = []
	var r_delivered_to := "pockets"
	if not r_iid.is_empty():
		var del_r := _deliver_reward_item(r_iid, 1, "麦香", "丰收感恩宴佳肴谢礼：%s" % db.get_item_name(r_iid), "谢谢你帮忙备齐这道丰收菜品！", cur_dk, pockets, mailbox)
		if not bool(del_r.get("ok", false)):
			return del_r
		r_delivered_to = String(del_r.get("delivered_to", "pockets"))
		rewards_given.append(r_iid)

	harvest_courses_done.append(course_id)
	if used_secret and not harvest_secrets_done.has(course_id):
		harvest_secrets_done.append(course_id)

	var grand_complete := (harvest_courses_done.size() >= VALID_HARVEST_COURSES.size())
	var recipes_learned: Array[String] = []
	var grand_bonus_item := ""
	var grand_bonus_delivered_to := ""
	if grand_complete:
		harvest_max_year_done = maxi(harvest_max_year_done, gy)
		if not bonus_iid.is_empty():
			var del_b := _deliver_reward_item(bonus_iid, 1, "麦香", "丰收感恩宴全席圆桌礼", "四道主菜齐聚一堂！这是主厨麦香赠予你的丰收感恩长宴桌！", cur_dk, pockets, mailbox)
			if not bool(del_b.get("ok", false)):
				return del_b
			grand_bonus_item = bonus_iid
			grand_bonus_delivered_to = String(del_b.get("delivered_to", "pockets"))
			rewards_given.append(bonus_iid)
		if diy != null:
			for ur_v in (g_cdef.get("unlock_recipes", []) as Array):
				var ur := String(ur_v)
				if not diy.is_learned(ur):
					var lr_res: Variant = diy.learn_recipe(ur, nook_miles)
					if lr_res is Dictionary and bool((lr_res as Dictionary).get("ok", false)):
						recipes_learned.append(ur)
					elif lr_res is bool and bool(lr_res):
						recipes_learned.append(ur)

	return {
		"ok": true,
		"course_id": course_id,
		"used_secret": used_secret,
		"secret_item_used": secret_iid if used_secret else "",
		"is_lake": is_lake,
		"courses_done": harvest_courses_done.size(),
		"grand_complete": grand_complete,
		"reward_item": r_iid,
		"delivered_to": r_delivered_to,
		"grand_bonus_item": grand_bonus_item,
		"grand_bonus_delivered_to": grand_bonus_delivered_to,
		"rewards": rewards_given,
		"recipes_learned": recipes_learned,
	}


func barter_feast_ingredient(
	villager_id: String,
	offer_slot: int,
	clock: IsleClockScript,
	world_seed: int,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	villagers_ref: Variant = null,
	is_lake: bool = false
) -> Dictionary:
	var ev := evaluate_active_event(clock, db)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "harvest_feast":
		return {"ok": false, "reason": "harvest_feast_not_active"}
	if pockets == null or db == null:
		return {"ok": false, "reason": "unavailable"}
	if villager_id.strip_edges().is_empty():
		return {"ok": false, "reason": "invalid_villager"}
	if villagers_ref != null and villagers_ref.get("roster") is Dictionary:
		var ros_b := villagers_ref.get("roster") as Dictionary
		if not ros_b.is_empty() and not ros_b.has(villager_id):
			return {"ok": false, "reason": "invalid_villager"}
	var sd := pockets.get_slot(offer_slot)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var offer_iid := String(sd.get("id", ""))
	var cat := db.get_item_category(offer_iid)
	var valid_offer := (cat in ["fish", "sea", "fruit", "crop"]) or (is_lake and cat == "forage")
	if not valid_offer:
		return {"ok": false, "reason": "need_ingredient_offer"}
	if _is_protected_or_rare_critter_slot(sd, db):
		return {"ok": false, "reason": "rare_fish_protected"}
	var gy := int(ev["year"])
	_sync_harvest_year(gy)
	var base_cands: Array[String] = [
		"forage_chanterelle",
		"crop_potato",
		"crop_pumpkin_orange",
		"crop_pumpkin_yellow",
		"crop_carrot",
		"crop_tomato",
		"crop_wheat",
	]
	if not is_lake:
		base_cands[0] = "manila_clam"
	var needed_pool: Array[String] = []
	for cand in base_cands:
		if cand != offer_iid:
			needed_pool.append(cand)
	var next_barter_n := harvest_barter_count + 1
	var rng := IsleRngScript.for_stream(world_seed, "m8_barter_" + villager_id, int(ev["day_key"]) * 37 + harvest_courses_done.size() * 13 + next_barter_n)
	var grant_iid := String(needed_pool[rng.randi_range(0, needed_pool.size() - 1)])
	var gift_meta := IslePocketsScript.extract_preserved_harbor_gift_meta(sd.get("meta", {}))
	# Exact slot-level conservation check: removing 1 from offer_slot frees a slot ONLY if qty == 1!
	var slot_qty := int(sd.get("qty", 1))
	var has_room := (slot_qty == 1) or pockets.can_add(grant_iid, 1, "", gift_meta)
	if not has_room:
		return {"ok": false, "reason": "pocket_full"}
	var rm_r := pockets.remove_slot(offer_slot, 1)
	if not bool(rm_r.get("ok", false)):
		return rm_r
	var add_r := pockets.add_item(grant_iid, 1, -1, "", gift_meta)
	if not bool(add_r.get("ok", false)):
		return {"ok": false, "reason": "pocket_full"}
	harvest_barter_count = next_barter_n
	var tip_s := "听说用松茸、湖红点鲑或白南瓜能让主厨麦香的料理更加惊艳！" if is_lake else "听说用扇贝或白南瓜能让主厨麦香的料理更加惊艳！"
	return {"ok": true, "villager_id": villager_id, "received_item": grant_iid, "tip": tip_s}


# ==============================================================================
# 7. Winter Gift Eve (Dec 24, 雪铃) & Dec 25 Stocking Claim
# ==============================================================================

func _sync_winter_year(gy: int) -> void:
	if winter_delivery_year != gy:
		winter_delivery_year = gy
		winter_delivered_vids.clear()


func get_effective_harvest_courses_done(gy: int) -> Array[String]:
	if harvest_year == gy:
		return harvest_courses_done.duplicate()
	return [] as Array[String]


func get_effective_winter_delivered_vids(gy: int) -> Array[String]:
	if winter_delivery_year == gy:
		return winter_delivered_vids.duplicate()
	return [] as Array[String]


func get_effective_spring_greeted_vids(ly: int) -> Array[String]:
	if spring_year == ly:
		return spring_greeted_vids.duplicate()
	return [] as Array[String]


func claim_winter_gift_sack(clock: IsleClockScript, pockets: IslePocketsScript, mailbox: IsleMailboxScript) -> Dictionary:
	var ev := evaluate_active_event(clock)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "winter_gift_eve":
		return {"ok": false, "reason": "winter_eve_not_active"}
	var gy := int(ev["year"])
	_sync_winter_year(gy)
	if winter_completed_max_year >= gy:
		return {"ok": false, "reason": "winter_delivery_already_completed"}
	if winter_sack_claimed_year >= gy or (pockets != null and pockets.count_item("item_magic_gift_sack") >= 1):
		return {"ok": false, "reason": "sack_already_claimed"}
	var deliv := _deliver_reward_item("item_magic_gift_sack", 1, "雪铃", "雪铃星夜礼物袋", "请背上礼物袋，把这份温暖送到岛上每位伙伴手中吧！", int(ev["day_key"]), pockets, mailbox)
	if not bool(deliv.get("ok", false)):
		return deliv
	winter_sack_claimed_year = gy
	return deliv


static func _max_roster_join_seq(roster_dict: Dictionary) -> int:
	var m := 0
	for rv in roster_dict.values():
		if rv is Dictionary:
			m = maxi(m, int((rv as Dictionary).get("joined_seq", 0)))
	return m


func deliver_winter_gift_to_villager(
	vid: String,
	roster_size: int,
	clock: IsleClockScript,
	pockets: IslePocketsScript,
	diy: IsleDiyScript,
	mailbox: IsleMailboxScript,
	db: IsleContentDBScript,
	nook_miles: Variant = null,
	roster_dict: Dictionary = {}
) -> Dictionary:
	var ev := evaluate_active_event(clock, db)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "winter_gift_eve":
		return {"ok": false, "reason": "winter_eve_not_active"}
	if vid.is_empty() or (not roster_dict.is_empty() and not roster_dict.has(vid)):
		return {"ok": false, "reason": "invalid_villager"}
	if pockets == null or pockets.count_item("item_magic_gift_sack") < 1:
		return {"ok": false, "reason": "missing_gift_sack"}
	var gy := int(ev["year"])
	var cur_dk := int(ev["day_key"])
	_sync_winter_year(gy)
	if winter_delivered_vids.has(vid):
		return {"ok": false, "reason": "already_delivered_to_villager"}

	var total_target := maxi(1, roster_dict.size() if not roster_dict.is_empty() else roster_size)
	var half_target := maxi(1, int(ceil(float(total_target) * 0.5)))
	var next_cnt := winter_delivered_vids.size() + 1
	var planned_rewards: Array[String] = []
	if next_cnt == 1:
		planned_rewards.append("furn_festive_wreath")
	if next_cnt >= half_target and winter_stocking_awarded_year < gy:
		planned_rewards.append("furn_festive_stocking")
	if next_cnt >= total_target and winter_completed_max_year < gy:
		planned_rewards.append("furn_festive_sleigh")
	var pre_w := _can_deliver_rewards(planned_rewards, pockets, mailbox)
	if not bool(pre_w.get("ok", false)):
		return pre_w

	winter_delivered_vids.append(vid)
	var cnt := winter_delivered_vids.size()
	var rewards: Array[String] = []
	if cnt == 1:
		var dw1 := _deliver_reward_item("furn_festive_wreath", 1, "雪铃", "冬夜初递谢礼：松果彩铃花环", "第一份冬夜礼物已经温暖送达！", cur_dk, pockets, mailbox)
		if not bool(dw1.get("ok", false)):
			return dw1
		rewards.append("furn_festive_wreath")
	if cnt >= half_target and winter_stocking_awarded_year < gy:
		var dw2 := _deliver_reward_item("furn_festive_stocking", 1, "雪铃", "冬夜壁挂长袜", "请把长袜挂好，明天（12月25日）清晨再来看看惊喜吧！", cur_dk, pockets, mailbox)
		if not bool(dw2.get("ok", false)):
			return dw2
		winter_stocking_awarded_year = gy
		rewards.append("furn_festive_stocking")
	if cnt >= total_target and winter_completed_max_year < gy:
		var dw3 := _deliver_reward_item("furn_festive_sleigh", 1, "雪铃", "冬夜满载雪橇大奖", "你把温暖送给了全岛每一位伙伴！这架雕木雪橇归你啦！", cur_dk, pockets, mailbox)
		if not bool(dw3.get("ok", false)):
			return dw3
		winter_completed_max_year = gy
		winter_completed_dk = cur_dk
		winter_completed_join_seq = _max_roster_join_seq(roster_dict)
		rewards.append("furn_festive_sleigh")
		if diy != null and not diy.is_learned("diy_gift_pile"):
			diy.learn_recipe("diy_gift_pile", nook_miles)
		if pockets != null and pockets.count_item("item_magic_gift_sack") > 0:
			pockets.consume_items({"item_magic_gift_sack": 1})

	return {
		"ok": true,
		"villager_id": vid,
		"delivered_count": cnt,
		"target_count": total_target,
		"all_done": cnt >= total_target,
		"rewards": rewards,
	}


func claim_dec25_stocking(clock: IsleClockScript, pockets: IslePocketsScript, mailbox: IsleMailboxScript) -> Dictionary:
	if clock == null:
		return {"ok": false, "reason": "no_clock"}
	var cur_dk := clock.get_current_day_key()
	if clock.is_clock_rolled_back() or cur_dk < clock.high_water_day_key:
		return {"ok": false, "reason": "clock_rolled_back"}
	var gdt := IsleClockScript.get_game_day_datetime(cur_dk)
	var gy := int(gdt["year"])
	if int(gdt["month"]) != 12 or int(gdt["day"]) != 25:
		return {"ok": false, "reason": "not_dec25"}
	if winter_completed_max_year < gy or winter_delivery_year != gy or winter_delivered_vids.is_empty():
		return {"ok": false, "reason": "winter_delivery_incomplete"}
	if winter_completed_dk != civil_day_key(gy, 12, 24):
		return {"ok": false, "reason": "winter_delivery_incomplete"}
	if winter_stocking_claimed_max_year >= gy:
		return {"ok": false, "reason": "stocking_already_claimed"}
	var pre_d25 := _can_deliver_rewards(["photo_xueling", "toy_winter_music_box"], pockets, mailbox)
	if not bool(pre_d25.get("ok", false)):
		return pre_d25
	var d1 := _deliver_reward_item("photo_xueling", 1, "雪铃", "冬夜星铃回礼：纪念相框", "晨安！壁挂长袜里藏着雪铃为你留下的纪念相框与星铃八音雪花球。", cur_dk, pockets, mailbox)
	if not bool(d1.get("ok", false)):
		return d1
	var d2 := _deliver_reward_item("toy_winter_music_box", 1, "雪铃", "冬夜星铃回礼：八音雪花球", "摇一摇听见冬日星铃旋律，祝你新岁平安喜乐！", cur_dk, pockets, mailbox)
	if not bool(d2.get("ok", false)):
		return d2
	winter_stocking_claimed_max_year = gy
	return {
		"ok": true,
		"items": ["photo_xueling", "toy_winter_music_box"],
		"delivered_to": [String(d1.get("delivered_to", "")), String(d2.get("delivered_to", ""))],
	}


# ==============================================================================
# 8. New Year's Eve Countdown (Dec 31 05:00 -> Jan 1 00:59, 麦叔 & 小葵)
# ==============================================================================

func claim_nye_party_pack(clock: IsleClockScript, pockets: IslePocketsScript, mailbox: IsleMailboxScript) -> Dictionary:
	var ev := evaluate_active_event(clock)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "nye_countdown":
		return {"ok": false, "reason": "nye_not_active"}
	var gy := int(ev["year"])
	if nye_lightstick_max_year >= gy:
		return {"ok": false, "reason": "party_pack_already_claimed"}
	var pre_pp := _can_deliver_rewards(["item_glow_lightstick", "item_sparkling_cider"], pockets, mailbox)
	if not bool(pre_pp.get("ok", false)):
		return pre_pp
	var cur_dk := int(ev["day_key"])
	var d1 := _deliver_reward_item("item_glow_lightstick", 1, "小葵", "跨年荧光应援棒", "一起在中心广场挥舞荧光棒迎接零点吧！", cur_dk, pockets, mailbox)
	if not bool(d1.get("ok", false)):
		return d1
	var d2 := _deliver_reward_item("item_sparkling_cider", 1, "麦叔", "跨年气泡苹果饮", "零点钟声敲响时记得与岛上伙伴举杯同庆呀！", cur_dk, pockets, mailbox)
	if not bool(d2.get("ok", false)):
		return d2
	nye_lightstick_max_year = gy
	return {
		"ok": true,
		"items": ["item_glow_lightstick", "item_sparkling_cider"],
		"delivered_to": [String(d1.get("delivered_to", "")), String(d2.get("delivered_to", ""))],
	}


func buy_nye_silk_hat(clock: IsleClockScript, wallet: IsleWalletScript, pockets: IslePocketsScript, mailbox: IsleMailboxScript) -> Dictionary:
	var ev := evaluate_active_event(clock)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "nye_countdown":
		return {"ok": false, "reason": "nye_not_active"}
	var pre_hat := _can_deliver_rewards(["hat_nye_silk_top"], pockets, mailbox)
	if not bool(pre_hat.get("ok", false)):
		return pre_hat
	if wallet == null or not wallet.spend_any(500):
		return {"ok": false, "reason": "insufficient_bells"}
	var deliv := _deliver_reward_item("hat_nye_silk_top", 1, "麦叔", "跨年星辰丝绸礼帽", "祝你在新的一年里闪闪发光！", int(ev["day_key"]), pockets, mailbox)
	if not bool(deliv.get("ok", false)):
		return deliv
	return {"ok": true, "item_id": "hat_nye_silk_top", "delivered_to": String(deliv.get("delivered_to", ""))}


func claim_midnight_new_year_toast(
	clock: IsleClockScript,
	wallet: IsleWalletScript,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript,
	villagers_ref: Variant = null
) -> Dictionary:
	var ev := evaluate_active_event(clock)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "nye_countdown" or String(ev.get("phase", "")) != "celebration":
		return {"ok": false, "reason": "not_midnight_celebration"}
	var celeb_y := int(ev.get("celebration_year", int(ev["year"]) + 1))
	if nye_toast_max_year >= celeb_y:
		return {"ok": false, "reason": "toast_already_claimed"}
	if wallet != null and wallet.miles > IsleWalletScript.MILES_CAP - 1000:
		return {"ok": false, "reason": "miles_cap_reached"}
	var pre_t := _can_deliver_rewards(["furn_new_year_arch"], pockets, mailbox)
	if not bool(pre_t.get("ok", false)):
		return pre_t
	var deliv := _deliver_reward_item(
		"furn_new_year_arch", 1, "麦叔",
		"%d 新年快乐！" % celeb_y,
		"祝MaiValley迎来璀璨的 %d 年！送上 1,000 印记与「新年金色拱门」留念！" % celeb_y,
		int(ev["day_key"]), pockets, mailbox
	)
	if not bool(deliv.get("ok", false)):
		return deliv
	if wallet != null and not wallet.add_miles(1000):
		return {"ok": false, "reason": "miles_cap_reached"}
	nye_toast_max_year = celeb_y
	if villagers_ref != null and villagers_ref.has_method("unlock_reaction"):
		villagers_ref.call("unlock_reaction", "cheers")
	return {
		"ok": true,
		"celebration_year": celeb_y,
		"miles_awarded": 1000,
		"reaction_unlocked": "cheers",
		"item_id": "furn_new_year_arch",
		"delivered_to": String(deliv.get("delivered_to", "")),
	}


# ==============================================================================
# 9. Flagship Spring Festival (农历除夕至正月初三, 福圆): Red Envelopes, 拜年 & 年货祈福
# ==============================================================================

func _sync_spring_year(ly: int) -> void:
	if spring_year != ly:
		spring_year = ly
		spring_greeted_vids.clear()


func claim_spring_red_envelope(
	clock: IsleClockScript,
	wallet: IsleWalletScript,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript
) -> Dictionary:
	var ev := evaluate_active_event(clock)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "spring_festival":
		return {"ok": false, "reason": "spring_festival_not_active"}
	var ly := int(ev.get("lunar_year", int(ev["year"])))
	_sync_spring_year(ly)
	if spring_envelope_max_year >= ly:
		return {"ok": false, "reason": "red_envelope_already_claimed"}
	if wallet == null or not wallet.can_credit_bells(1688):
		return {"ok": false, "reason": "wallet_and_abd_full"}
	var pre_re := _can_deliver_rewards(["item_red_envelope", "item_spring_lantern_hand"], pockets, mailbox)
	if not bool(pre_re.get("ok", false)):
		return pre_re
	var cur_dk := int(ev["day_key"])
	var lbl := String(ev.get("lunar_label", "%d年" % ly))
	var d1 := _deliver_reward_item("item_red_envelope", 1, "福圆", "%s新春压岁红封" % lbl, "岁岁平安，大吉大利！送上 1,688 G 与新春压岁红封！", cur_dk, pockets, mailbox)
	if not bool(d1.get("ok", false)):
		return d1
	var d2 := _deliver_reward_item("item_spring_lantern_hand", 1, "福圆", "%s红金宫灯提灯" % lbl, "提上红金宫灯，一起在中心广场赏灯看烟花吧！", cur_dk, pockets, mailbox)
	if not bool(d2.get("ok", false)):
		return d2
	var cr := wallet.credit_bells(1688, true)
	if not bool(cr.get("ok", false)):
		return {"ok": false, "reason": String(cr.get("reason", "wallet_and_abd_full"))}
	spring_envelope_max_year = ly
	return {
		"ok": true,
		"lunar_year": ly,
		"lunar_label": lbl,
		"bells_awarded": 1688,
		"items": ["item_red_envelope", "item_spring_lantern_hand"],
		"delivered_to": [String(d1.get("delivered_to", "")), String(d2.get("delivered_to", ""))],
	}


func greet_spring_villager(
	vid: String,
	roster_size: int,
	clock: IsleClockScript,
	world_seed: int,
	wallet: IsleWalletScript,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript,
	db: IsleContentDBScript,
	villagers_ref: Variant = null,
	roster_dict: Dictionary = {}
) -> Dictionary:
	var ev := evaluate_active_event(clock, db)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "spring_festival":
		return {"ok": false, "reason": "spring_festival_not_active"}
	if vid.is_empty() or (not roster_dict.is_empty() and not roster_dict.has(vid)):
		return {"ok": false, "reason": "invalid_villager"}
	var ly := int(ev.get("lunar_year", int(ev["year"])))
	var cur_dk := int(ev["day_key"])
	_sync_spring_year(ly)
	if spring_greeted_vids.has(vid):
		return {"ok": false, "reason": "already_greeted_villager"}
	var total_target := maxi(1, roster_dict.size() if not roster_dict.is_empty() else roster_size)
	var will_complete := (spring_greeted_vids.size() + 1 >= total_target) and (spring_completed_max_year < ly)
	if will_complete and wallet != null and wallet.miles > IsleWalletScript.MILES_CAP - 1000:
		return {"ok": false, "reason": "miles_cap_reached"}

	var ev_def := db.get_seasonal_event("spring_festival") if db != null else {}
	var gift_pool: Array = ev_def.get("villager_gifts", ["furn_spring_dumpling_platter", "furn_spring_kumquat_tree", "furn_spring_couplet_screen", "furn_spring_rice_cake_box"]) as Array
	if gift_pool.is_empty():
		return {"ok": false, "reason": "empty_gift_pool"}
	var rem_backup := spring_gift_cycle_rem.duplicate()
	var gift_iid := _draw_from_cycle(spring_gift_cycle_rem, gift_pool, world_seed, "m8_spring_gift", cur_dk * 31 + spring_greeted_vids.size() + 1)
	if gift_iid.is_empty():
		spring_gift_cycle_rem.assign(rem_backup)
		return {"ok": false, "reason": "empty_gift_pool"}
	var planned_sp: Array[String] = [gift_iid]
	if will_complete:
		planned_sp.append("furn_spring_lion_arch")
	var pre_sp := _can_deliver_rewards(planned_sp, pockets, mailbox)
	if not bool(pre_sp.get("ok", false)):
		spring_gift_cycle_rem.assign(rem_backup)
		return pre_sp

	var vnm := db.get_npc_name(vid) if db != null else vid
	var del_g := _deliver_reward_item(gift_iid, 1, vnm, "新春拜年回礼：%s" % (db.get_item_name(gift_iid) if db != null else gift_iid), "新春大吉！谢谢你专程来拜年，这份年礼请收下呀！", cur_dk, pockets, mailbox)
	if not bool(del_g.get("ok", false)):
		spring_gift_cycle_rem.assign(rem_backup)
		return del_g

	var rewards: Array[String] = [gift_iid]
	var miles_awarded := 0
	var reaction_unlocked := ""
	if will_complete:
		var del_arch := _deliver_reward_item(
			"furn_spring_lion_arch", 1, "福圆",
			"全岛拜年圆满大礼：新春迎福大牌楼",
			"你已向岛上每一位伙伴送上新春祝福！敬赠「新春迎福大牌楼」、1,000 印记与「拱手作揖」新表情！",
			cur_dk, pockets, mailbox
		)
		if not bool(del_arch.get("ok", false)):
			return del_arch
		if wallet != null:
			wallet.add_miles(1000)
			miles_awarded = 1000
		spring_completed_max_year = ly
		spring_completed_dk = cur_dk
		spring_completed_join_seq = _max_roster_join_seq(roster_dict)
		if villagers_ref != null and villagers_ref.has_method("unlock_reaction"):
			villagers_ref.call("unlock_reaction", "bow_new_year")
			reaction_unlocked = "bow_new_year"
		rewards.append("furn_spring_lion_arch")

	spring_greeted_vids.append(vid)
	# Boost friendship cleanly on island resident
	if villagers_ref != null and villagers_ref.get("roster") is Dictionary:
		var ros_m: Dictionary = villagers_ref.get("roster") as Dictionary
		if ros_m.has(vid) and ros_m[vid] is Dictionary:
			var vr := ros_m[vid] as Dictionary
			if vr.has("friendship"):
				vr["friendship"] = mini(255, int(vr["friendship"]) + 4)
				ros_m[vid] = vr

	return {
		"ok": true,
		"villager_id": vid,
		"greeted_count": spring_greeted_vids.size(),
		"target_count": total_target,
		"all_done": spring_greeted_vids.size() >= total_target,
		"reward_item": gift_iid,
		"delivered_to": String(del_g.get("delivered_to", "")),
		"rewards": rewards,
		"miles_awarded": miles_awarded,
		"reaction_unlocked": reaction_unlocked,
	}


func draw_spring_fair(
	clock: IsleClockScript,
	world_seed: int,
	wallet: IsleWalletScript,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript,
	db: IsleContentDBScript
) -> Dictionary:
	var ev := evaluate_active_event(clock, db)
	if bool(ev.get("rolled_back", false)):
		return {"ok": false, "reason": "clock_rolled_back"}
	if String(ev.get("id", "")) != "spring_festival":
		return {"ok": false, "reason": "spring_festival_not_active"}
	var ev_def := db.get_seasonal_event("spring_festival") if db != null else {}
	var pool: Array = ev_def.get("fair_pool", ["item_spring_lantern_hand", "furn_spring_kumquat_tree", "furn_spring_dumpling_platter", "furn_spring_couplet_screen", "hat_lion_dance_hood", "furn_spring_rice_cake_box"]) as Array
	if pool.is_empty():
		return {"ok": false, "reason": "empty_fair_pool"}
	var cur_dk := int(ev["day_key"])
	var rem_backup := spring_fair_cycle_rem.duplicate()
	var picked := _draw_from_cycle(spring_fair_cycle_rem, pool, world_seed, "m8_spring_fair", cur_dk * 29 + spring_fair_draws_total)
	if picked.is_empty():
		spring_fair_cycle_rem.assign(rem_backup)
		return {"ok": false, "reason": "empty_fair_pool"}
	var pre_sf := _can_deliver_rewards([picked], pockets, mailbox)
	if not bool(pre_sf.get("ok", false)):
		spring_fair_cycle_rem.assign(rem_backup)
		return pre_sf
	if wallet == null or not wallet.spend_any(500):
		spring_fair_cycle_rem.assign(rem_backup)
		return {"ok": false, "reason": "insufficient_bells"}
	var deliv := _deliver_reward_item(
		picked, 1, "福圆",
		"新春灯会年货好礼：%s" % (db.get_item_name(picked) if db != null else picked),
		"祝岛主新岁红红火火！年货好礼已送达！",
		cur_dk, pockets, mailbox
	)
	if not bool(deliv.get("ok", false)):
		spring_fair_cycle_rem.assign(rem_backup)
		return deliv
	spring_fair_draws_total += 1
	return {
		"ok": true,
		"item_id": picked,
		"draws_total": spring_fair_draws_total,
		"delivered_to": String(deliv.get("delivered_to", "")),
	}


# ==============================================================================
# Persistence & Strict Corruption Validation
# ==============================================================================

func _read_strict_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append("non_integer_%s" % key)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % key)
	return default_val


func _read_str_array(d: Dictionary, key: String) -> Array[String]:
	var out: Array[String] = []
	if not d.has(key):
		return out
	var raw: Variant = d[key]
	if not (raw is Array):
		_import_errors.append("invalid_array_%s" % key)
		return out
	for v in (raw as Array):
		if typeof(v) != TYPE_STRING:
			_import_errors.append("invalid_elem_%s" % key)
			return out
		out.append(String(v))
	return out


func _read_box_array(d: Dictionary, key: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not d.has(key):
		return out
	var raw: Variant = d[key]
	if not (raw is Array):
		_import_errors.append("invalid_array_%s" % key)
		return out
	for v in (raw as Array):
		if not (v is Dictionary):
			_import_errors.append("invalid_box_entry_%s" % key)
			return out
		out.append((v as Dictionary).duplicate(true))
	return out


static func _is_valid_year_or_unset(y: int) -> bool:
	return y == -1 or (y >= 2020 and y <= 9999)


const VALID_FISH_VARIANTS: Array[String] = ["", "normal", "albino", "melanistic", "gold", "spotted"]
const VALID_BUG_VARIANTS: Array[String] = ["", "classic", "amber_sheen", "sakura_tint", "midnight_gleam"]
const ALLOWED_FISH_META_KEYS: Array[String] = [
	"cm", "length_mm", "seed", "size_class", "pattern_variant", "pattern_variant_label",
	"is_rare_variant", "body_scale_ratio", "fin_scale_ratio", "pattern_density", "color_shift", "sell_price",
	"harbor_gift", "gift_from_fp", "gift_from_name", "gift_from_home", "sell_price_override",
]
const ALLOWED_BUG_META_KEYS: Array[String] = [
	"cm", "harbor_gift", "gift_from_fp", "gift_from_name", "gift_from_home", "sell_price_override",
]


static func _authoritative_box_sell_price(rec: Dictionary, expected_cat: String, db: IsleContentDBScript, native_fruit: String = "fruit_apple") -> int:
	if IslePocketsScript.is_harbor_gift_slot(rec):
		return 0
	if db == null:
		return maxi(1, int(rec.get("sell_price", 1)))
	var iid := String(rec.get("id", ""))
	var unit := maxi(1, db.get_sell_price(iid, native_fruit))
	if expected_cat == "fish":
		var fdef := db.get_fish(iid)
		var m_v: Variant = rec.get("meta", {})
		if not fdef.is_empty() and m_v is Dictionary and (m_v as Dictionary).has("length_mm"):
			var md := m_v as Dictionary
			var min_mm := maxi(10, int(roundf(float(fdef.get("cm_min", 15.0)) * 10.0)))
			var max_mm := maxi(min_mm + 20, int(roundf(float(fdef.get("cm_max", 35.0)) * 10.0)))
			var common_mm := clampi(int(roundf(lerpf(float(min_mm), float(max_mm), 0.42))), min_mm, max_mm)
			var lmm := clampi(int(md.get("length_mm", common_mm)), min_mm, max_mm)
			var s_ratio := clampf(float(lmm - common_mm) / maxf(1.0, float(max_mm - common_mm)), 0.0, 1.0) if lmm >= common_mm else -clampf(float(common_mm - lmm) / maxf(1.0, float(common_mm - min_mm)), 0.0, 1.0)
			var size_m := 1.0 + (s_ratio * 0.16 if s_ratio >= 0.0 else s_ratio * 0.10)
			var pv := String(md.get("pattern_variant", String(rec.get("variant", "normal")))).to_lower()
			var var_m := 1.45 if pv == "gold" else (1.35 if pv in ["albino", "melanistic"] else (1.30 if pv == "spotted" else 1.0))
			unit = maxi(1, int(roundf(float(unit) * size_m * var_m)))
	return unit


static func _is_finite_num_in(v: Variant, lo: float, hi: float) -> bool:
	if not (v is int or v is float):
		return false
	var fv := float(v)
	return not is_nan(fv) and not is_inf(fv) and fv >= lo and fv <= hi


static func _validate_box_entry(rec: Dictionary, expected_cat: String, db: IsleContentDBScript) -> bool:
	var iid := String(rec.get("id", ""))
	if iid.is_empty() or db.get_item_category(iid) != expected_cat:
		return false
	for k_v in rec.keys():
		if not (String(k_v) in ["id", "variant", "meta", "sell_price"]):
			return false
	var var_s := ""
	if rec.has("variant"):
		if typeof(rec["variant"]) != TYPE_STRING:
			return false
		var_s = String(rec["variant"]).to_lower()
		var allowed_v := VALID_FISH_VARIANTS if expected_cat == "fish" else VALID_BUG_VARIANTS
		if not allowed_v.has(var_s):
			return false
	var auth_p := _authoritative_box_sell_price(rec, expected_cat, db)
	if rec.has("meta"):
		if not (rec["meta"] is Dictionary):
			return false
		var md := rec["meta"] as Dictionary
		var allowed_mk := ALLOWED_FISH_META_KEYS if expected_cat == "fish" else ALLOWED_BUG_META_KEYS
		for mk_v in md.keys():
			if not allowed_mk.has(String(mk_v)):
				return false
		if md.has("cm") and not _is_finite_num_in(md["cm"], 0.1, 2500.0):
			return false
		if md.has("harbor_gift") and typeof(md["harbor_gift"]) != TYPE_BOOL:
			return false
		if md.has("gift_from_fp") and (typeof(md["gift_from_fp"]) != TYPE_STRING or String(md["gift_from_fp"]).length() > 64):
			return false
		if md.has("gift_from_name") and (typeof(md["gift_from_name"]) != TYPE_STRING or String(md["gift_from_name"]).length() > 64):
			return false
		if md.has("gift_from_home") and (typeof(md["gift_from_home"]) != TYPE_STRING or String(md["gift_from_home"]).length() > 64):
			return false
		if md.has("sell_price_override"):
			var spo: Variant = md["sell_price_override"]
			if not (spo is int or (spo is float and not is_nan(float(spo)) and not is_inf(float(spo)) and absf(float(spo)) <= 9007199254740991.0 and float(spo) == floor(float(spo)))):
				return false
			if int(spo) != 0:
				return false
		if expected_cat == "fish":
			if md.has("length_mm"):
				var raw_l: Variant = md["length_mm"]
				if not (raw_l is int or raw_l is float):
					return false
				var lf := float(raw_l)
				if is_nan(lf) or is_inf(lf) or absf(lf) > 9007199254740991.0 or lf != floor(lf):
					return false
				var fdef := db.get_fish(iid)
				var min_mm := maxi(10, int(roundf(float(fdef.get("cm_min", 15.0)) * 10.0)))
				var max_mm := maxi(min_mm + 20, int(roundf(float(fdef.get("cm_max", 35.0)) * 10.0)))
				if int(lf) < min_mm or int(lf) > max_mm:
					return false
			if md.has("pattern_variant"):
				if typeof(md["pattern_variant"]) != TYPE_STRING:
					return false
				var mpv := String(md["pattern_variant"]).to_lower()
				if not VALID_FISH_VARIANTS.has(mpv):
					return false
				if not var_s.is_empty() and mpv != var_s:
					return false
			if md.has("seed"):
				var sv: Variant = md["seed"]
				if not (sv is int or (sv is float and not is_nan(float(sv)) and not is_inf(float(sv)) and absf(float(sv)) <= 9007199254740991.0 and float(sv) == floor(float(sv)))):
					return false
			if md.has("size_class") and (typeof(md["size_class"]) != TYPE_STRING or String(md["size_class"]).length() > 32):
				return false
			if md.has("pattern_variant_label") and (typeof(md["pattern_variant_label"]) != TYPE_STRING or String(md["pattern_variant_label"]).length() > 32):
				return false
			if md.has("is_rare_variant") and typeof(md["is_rare_variant"]) != TYPE_BOOL:
				return false
			if md.has("body_scale_ratio") and not _is_finite_num_in(md["body_scale_ratio"], 0.4, 2.5):
				return false
			if md.has("fin_scale_ratio") and not _is_finite_num_in(md["fin_scale_ratio"], 0.4, 2.5):
				return false
			if md.has("pattern_density") and not _is_finite_num_in(md["pattern_density"], 0.0, 2.5):
				return false
			if md.has("color_shift") and not _is_finite_num_in(md["color_shift"], -1.0, 1.0):
				return false
			if md.has("sell_price"):
				var msp: Variant = md["sell_price"]
				if not (msp is int or (msp is float and not is_nan(float(msp)) and not is_inf(float(msp)) and absf(float(msp)) <= 9007199254740991.0 and float(msp) == floor(float(msp)))):
					return false
				var min_msp := 0 if IslePocketsScript.is_harbor_gift_meta(md) else 1
				if int(msp) < min_msp or int(msp) > 500000:
					return false
	var raw_p: Variant = rec.get("sell_price", null)
	if not (raw_p is int or raw_p is float):
		return false
	var pf := float(raw_p)
	if is_nan(pf) or is_inf(pf) or absf(pf) > 9007199254740991.0 or pf != floor(pf):
		return false
	var pi := int(pf)
	if pi != auth_p:
		return false
	return true


static func _validate_cycle_pool(rem: Array[String], pool: Array) -> bool:
	if rem.size() > pool.size():
		return false
	var seen: Dictionary = {}
	for it in rem:
		if seen.has(it) or not pool.has(it):
			return false
		seen[it] = true
	return true


func validate_state(designs: Variant = null, db: IsleContentDBScript = null, villagers_ref: Variant = null, clock_ref: Variant = null) -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if petals_caught_total < 0:
		errs.append("negative_petals_caught")
	if fish_pts_balance < 0 or fish_pts_lifetime < 0 or fish_pts_lifetime < fish_pts_balance:
		errs.append("invalid_fish_points")
	if bug_pts_balance < 0 or bug_pts_lifetime < 0 or bug_pts_lifetime < bug_pts_balance:
		errs.append("invalid_bug_points")
	if fish_free_entry_hw_dk < -1 or bug_free_entry_hw_dk < -1 or candy_shop_hw_dk < -1:
		errs.append("invalid_hw_day_key")
	if fish_derby_box.size() > MAX_DERBY_BOX:
		errs.append("fish_derby_box_overflow")
	if bug_derby_box.size() > MAX_DERBY_BOX:
		errs.append("bug_derby_box_overflow")
	if db != null:
		for fb in fish_derby_box:
			if not _validate_box_entry(fb, "fish", db):
				errs.append("invalid_fish_derby_box_item")
				break
		for bb in bug_derby_box:
			if not _validate_box_entry(bb, "bug", db):
				errs.append("invalid_bug_derby_box_item")
				break
		# Validate all 4 remaining reward cycles against authoritative JSON pools (membership, uniqueness & length)
		var f_pool: Array = db.get_seasonal_event("fishing_tourney").get("swag_pool", []) as Array
		var b_pool: Array = db.get_seasonal_event("bug_off").get("swag_pool", []) as Array
		var r_pool: Array = db.get_seasonal_event("fireworks_show").get("raffle_pool", []) as Array
		var p_pool: Array = db.get_seasonal_event("pumpkin_night").get("villager_rewards", []) as Array
		var sg_pool: Array = db.get_seasonal_event("spring_festival").get("villager_gifts", []) as Array
		var sf_pool: Array = db.get_seasonal_event("spring_festival").get("fair_pool", []) as Array
		if not f_pool.is_empty() and not _validate_cycle_pool(fish_swag_cycle_rem, f_pool):
			errs.append("invalid_fish_swag_cycle_rem")
		if not b_pool.is_empty() and not _validate_cycle_pool(bug_swag_cycle_rem, b_pool):
			errs.append("invalid_bug_swag_cycle_rem")
		if not r_pool.is_empty() and not _validate_cycle_pool(raffle_cycle_rem, r_pool):
			errs.append("invalid_raffle_cycle_rem")
		if not p_pool.is_empty() and not _validate_cycle_pool(pumpkin_villager_cycle_rem, p_pool):
			errs.append("invalid_pumpkin_cycle_rem")
		if not sg_pool.is_empty() and not _validate_cycle_pool(spring_gift_cycle_rem, sg_pool):
			errs.append("invalid_spring_gift_cycle_rem")
		if not sf_pool.is_empty() and not _validate_cycle_pool(spring_fair_cycle_rem, sf_pool):
			errs.append("invalid_spring_fair_cycle_rem")
	# Contiguous trophy prefix + lifetime threshold checks
	for pair in [["fish", fish_trophies_awarded, fish_pts_lifetime], ["bug", bug_trophies_awarded, bug_pts_lifetime]]:
		var pfx := String(pair[0])
		var arr: Array[String] = pair[1] as Array[String]
		var lt := int(pair[2])
		if arr.size() > 3:
			errs.append("invalid_%s_trophies_count" % pfx)
		else:
			for i in range(arr.size()):
				if arr[i] != VALID_TROPHY_TIERS[i]:
					errs.append("non_contiguous_%s_trophies" % pfx)
					break
			if lt < arr.size() * 100:
				errs.append("premature_%s_trophies" % pfx)
	if firework_queue.size() > MAX_FIREWORK_QUEUE:
		errs.append("firework_queue_overflow")
	var slots_n := -1
	if designs != null and designs.get("slots") is Array:
		slots_n = (designs.get("slots") as Array).size()
	for idx in firework_queue:
		if idx < 0 or (slots_n >= 0 and idx >= slots_n):
			errs.append("invalid_firework_queue_slot")
			break
	if raffle_draws_total < 0 or candy_trades_count < 0 or pumpkin_villager_trades_count < 0 or harvest_barter_count < 0 or spring_fair_draws_total < 0:
		errs.append("negative_event_counters")
	if pumpkin_host_tier_claimed < 0 or pumpkin_host_tier_claimed > 2:
		errs.append("invalid_pumpkin_host_tier")
	for yp in [
		["sakura_picnic_max_year", sakura_picnic_max_year],
		["pumpkin_host_tier_year", pumpkin_host_tier_year],
		["harvest_year", harvest_year],
		["harvest_max_year_done", harvest_max_year_done],
		["winter_delivery_year", winter_delivery_year],
		["winter_sack_claimed_year", winter_sack_claimed_year],
		["winter_stocking_awarded_year", winter_stocking_awarded_year],
		["winter_completed_max_year", winter_completed_max_year],
		["winter_stocking_claimed_max_year", winter_stocking_claimed_max_year],
		["nye_lightstick_max_year", nye_lightstick_max_year],
		["nye_toast_max_year", nye_toast_max_year],
		["spring_year", spring_year],
		["spring_envelope_max_year", spring_envelope_max_year],
		["spring_completed_max_year", spring_completed_max_year],
	]:
		if not _is_valid_year_or_unset(int(yp[1])):
			errs.append("invalid_%s" % String(yp[0]))
	if pumpkin_host_tier_claimed > 0 and pumpkin_host_tier_year < 2020:
		errs.append("invalid_pumpkin_host_year")
	if not harvest_courses_done.is_empty() and harvest_year < 2020:
		errs.append("invalid_harvest_year")
	if harvest_max_year_done >= 2020 and (harvest_year < harvest_max_year_done or (harvest_year == harvest_max_year_done and harvest_courses_done.size() < VALID_HARVEST_COURSES.size())):
		errs.append("invalid_harvest_completed_state")
	var seen_c: Dictionary = {}
	for cid in harvest_courses_done:
		if not VALID_HARVEST_COURSES.has(cid) or seen_c.has(cid):
			errs.append("invalid_harvest_course_%s" % cid)
			break
		seen_c[cid] = true
	var seen_sec: Dictionary = {}
	for scid in harvest_secrets_done:
		if not VALID_HARVEST_COURSES.has(scid) or seen_sec.has(scid) or not seen_c.has(scid):
			errs.append("invalid_harvest_secret_%s" % scid)
			break
		seen_sec[scid] = true
	var ros_v: Dictionary = {}
	var has_ros := (villagers_ref != null and villagers_ref.get("roster") is Dictionary and not (villagers_ref.get("roster") as Dictionary).is_empty())
	if has_ros:
		ros_v = villagers_ref.get("roster") as Dictionary
	var v_next_seq := int(villagers_ref.get("next_join_seq")) if (villagers_ref != null and villagers_ref.get("next_join_seq") != null) else 1

	if clock_ref != null and clock_ref.get("high_water_day_key") != null:
		var hw_dk := int(clock_ref.get("high_water_day_key"))
		var cur_dk_clk := int(clock_ref.call("get_current_day_key")) if clock_ref.has_method("get_current_day_key") else hw_dk
		var is_rb_clk := bool(clock_ref.call("is_clock_rolled_back")) if clock_ref.has_method("is_clock_rolled_back") else false
		var eff_hw_dk := maxi(hw_dk, cur_dk_clk) if not is_rb_clk else hw_dk
		if eff_hw_dk >= 18260:
			var hw_dt := IsleClockScript.get_game_day_datetime(eff_hw_dk)
			var hw_y := int(hw_dt["year"])
			var hw_ly := hw_y + 1 if eff_hw_dk >= lunar_new_year_day_key(hw_y + 1) - 1 else hw_y
			if fish_free_entry_hw_dk > eff_hw_dk:
				errs.append("future_fish_free_entry_hw_dk")
			if bug_free_entry_hw_dk > eff_hw_dk:
				errs.append("future_bug_free_entry_hw_dk")
			if candy_shop_hw_dk > eff_hw_dk:
				errs.append("future_candy_shop_hw_dk")
			if sakura_picnic_max_year > hw_y:
				errs.append("future_sakura_picnic_max_year")
			if pumpkin_host_tier_year > hw_y:
				errs.append("future_pumpkin_host_tier_year")
			if winter_delivery_year > hw_y or winter_completed_max_year > hw_y or winter_sack_claimed_year > hw_y or winter_stocking_awarded_year > hw_y or winter_stocking_claimed_max_year > hw_y:
				errs.append("future_winter_year")
			if winter_completed_dk > eff_hw_dk:
				errs.append("future_winter_completed_dk")
			if harvest_year > hw_y or harvest_max_year_done > hw_y:
				errs.append("future_harvest_year")
			if spring_year > hw_ly or spring_completed_max_year > hw_ly or spring_envelope_max_year > hw_ly:
				errs.append("future_spring_year")
			if spring_completed_dk > eff_hw_dk:
				errs.append("future_spring_completed_dk")
			if nye_lightstick_max_year > hw_y or nye_toast_max_year > hw_y + 1:
				errs.append("future_nye_year")

	if winter_completed_max_year >= 2020:
		if winter_completed_dk != civil_day_key(winter_completed_max_year, 12, 24):
			errs.append("invalid_winter_completed_dk")
	elif winter_completed_dk != -1:
		errs.append("invalid_winter_completed_dk")
	if winter_completed_join_seq < -1 or (winter_completed_join_seq >= 0 and (winter_completed_max_year < 2020 or (villagers_ref != null and winter_completed_join_seq >= v_next_seq))):
		errs.append("invalid_winter_completed_join_seq")
	if spring_completed_max_year >= 2020:
		var lny_dk_v := lunar_new_year_day_key(spring_completed_max_year)
		if spring_completed_dk < lny_dk_v - 1 or spring_completed_dk > lny_dk_v + 2:
			errs.append("invalid_spring_completed_dk")
	elif spring_completed_dk != -1:
		errs.append("invalid_spring_completed_dk")
	if spring_completed_join_seq < -1 or (spring_completed_join_seq >= 0 and (spring_completed_max_year < 2020 or (villagers_ref != null and spring_completed_join_seq >= v_next_seq))):
		errs.append("invalid_spring_completed_join_seq")

	if not winter_delivered_vids.is_empty() and winter_delivery_year < 2020:
		errs.append("invalid_winter_year")
	if winter_completed_max_year >= 2020 and (winter_delivery_year < winter_completed_max_year or (winter_delivery_year == winter_completed_max_year and winter_delivered_vids.is_empty())):
		errs.append("invalid_winter_completed_without_deliveries")
	var seen_w: Dictionary = {}
	for wvid in winter_delivered_vids:
		if wvid.strip_edges().is_empty() or seen_w.has(wvid):
			errs.append("invalid_winter_delivered_vid")
			break
		if has_ros and not ros_v.has(wvid):
			errs.append("unknown_winter_delivered_vid")
			break
		if not has_ros and db != null and not db.villagers_by_id.has(wvid):
			errs.append("unknown_winter_delivered_vid")
			break
		seen_w[wvid] = true
	if has_ros and winter_completed_max_year >= 2020 and winter_delivery_year == winter_completed_max_year:
		var cutoff_w := winter_completed_dk if winter_completed_dk >= 0 else civil_day_key(winter_delivery_year, 12, 24)
		for rk in ros_v.keys():
			var rv := ros_v[rk] as Dictionary
			var jd_w := int(rv.get("joined_day", 0))
			var js_w := int(rv.get("joined_seq", 0))
			var present_w := (jd_w < cutoff_w) or (jd_w == cutoff_w and (winter_completed_join_seq < 0 or js_w <= winter_completed_join_seq))
			if present_w and not seen_w.has(String(rk)):
				errs.append("incomplete_winter_roster_completion")
				break

	if not spring_greeted_vids.is_empty() and spring_year < 2020:
		errs.append("invalid_spring_year")
	if spring_completed_max_year >= 2020 and (spring_year < spring_completed_max_year or (spring_year == spring_completed_max_year and spring_greeted_vids.is_empty())):
		errs.append("invalid_spring_completed_without_greetings")
	var seen_sp: Dictionary = {}
	for svid in spring_greeted_vids:
		if svid.strip_edges().is_empty() or seen_sp.has(svid):
			errs.append("invalid_spring_greeted_vid")
			break
		if has_ros and not ros_v.has(svid):
			errs.append("unknown_spring_greeted_vid")
			break
		if not has_ros and db != null and not db.villagers_by_id.has(svid):
			errs.append("unknown_spring_greeted_vid")
			break
		seen_sp[svid] = true
	if has_ros and spring_completed_max_year >= 2020 and spring_year == spring_completed_max_year:
		var cutoff_s := spring_completed_dk if spring_completed_dk >= 0 else (lunar_new_year_day_key(spring_year) + 2)
		for rk in ros_v.keys():
			var rv := ros_v[rk] as Dictionary
			var jd_s := int(rv.get("joined_day", 0))
			var js_s := int(rv.get("joined_seq", 0))
			var present_s := (jd_s < cutoff_s) or (jd_s == cutoff_s and (spring_completed_join_seq < 0 or js_s <= spring_completed_join_seq))
			if present_s and not seen_sp.has(String(rk)):
				errs.append("incomplete_spring_roster_completion")
				break
	return errs


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"bootstrapped": bootstrapped,
		"sakura_picnic_max_year": sakura_picnic_max_year,
		"petals_caught_total": petals_caught_total,
		"fish_pts_balance": fish_pts_balance,
		"fish_pts_lifetime": fish_pts_lifetime,
		"fish_free_entry_hw_dk": fish_free_entry_hw_dk,
		"fish_trophies_awarded": fish_trophies_awarded.duplicate(),
		"fish_swag_cycle_rem": fish_swag_cycle_rem.duplicate(),
		"fish_derby_box": fish_derby_box.duplicate(true),
		"bug_pts_balance": bug_pts_balance,
		"bug_pts_lifetime": bug_pts_lifetime,
		"bug_free_entry_hw_dk": bug_free_entry_hw_dk,
		"bug_trophies_awarded": bug_trophies_awarded.duplicate(),
		"bug_swag_cycle_rem": bug_swag_cycle_rem.duplicate(),
		"bug_derby_box": bug_derby_box.duplicate(true),
		"firework_queue": firework_queue.duplicate(),
		"raffle_cycle_rem": raffle_cycle_rem.duplicate(),
		"raffle_draws_total": raffle_draws_total,
		"candy_shop_hw_dk": candy_shop_hw_dk,
		"candy_trades_count": candy_trades_count,
		"pumpkin_villager_trades_count": pumpkin_villager_trades_count,
		"pumpkin_villager_cycle_rem": pumpkin_villager_cycle_rem.duplicate(),
		"pumpkin_host_tier_year": pumpkin_host_tier_year,
		"pumpkin_host_tier_claimed": pumpkin_host_tier_claimed,
		"harvest_year": harvest_year,
		"harvest_max_year_done": harvest_max_year_done,
		"harvest_courses_done": harvest_courses_done.duplicate(),
		"harvest_secrets_done": harvest_secrets_done.duplicate(),
		"harvest_barter_count": harvest_barter_count,
		"winter_delivery_year": winter_delivery_year,
		"winter_sack_claimed_year": winter_sack_claimed_year,
		"winter_stocking_awarded_year": winter_stocking_awarded_year,
		"winter_delivered_vids": winter_delivered_vids.duplicate(),
		"winter_completed_max_year": winter_completed_max_year,
		"winter_completed_dk": winter_completed_dk,
		"winter_completed_join_seq": winter_completed_join_seq,
		"winter_stocking_claimed_max_year": winter_stocking_claimed_max_year,
		"nye_lightstick_max_year": nye_lightstick_max_year,
		"nye_toast_max_year": nye_toast_max_year,
		"spring_year": spring_year,
		"spring_envelope_max_year": spring_envelope_max_year,
		"spring_greeted_vids": spring_greeted_vids.duplicate(),
		"spring_completed_max_year": spring_completed_max_year,
		"spring_completed_dk": spring_completed_dk,
		"spring_completed_join_seq": spring_completed_join_seq,
		"spring_gift_cycle_rem": spring_gift_cycle_rem.duplicate(),
		"spring_fair_cycle_rem": spring_fair_cycle_rem.duplicate(),
		"spring_fair_draws_total": spring_fair_draws_total,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	bootstrapped = bool(d.get("bootstrapped", true))
	sakura_picnic_max_year = _read_strict_int(d, "sakura_picnic_max_year", -1)
	petals_caught_total = _read_strict_int(d, "petals_caught_total", 0)
	fish_pts_balance = _read_strict_int(d, "fish_pts_balance", 0)
	fish_pts_lifetime = _read_strict_int(d, "fish_pts_lifetime", 0)
	fish_free_entry_hw_dk = _read_strict_int(d, "fish_free_entry_hw_dk", -1)
	fish_trophies_awarded = _read_str_array(d, "fish_trophies_awarded")
	fish_swag_cycle_rem = _read_str_array(d, "fish_swag_cycle_rem")
	fish_derby_box = _read_box_array(d, "fish_derby_box")
	bug_pts_balance = _read_strict_int(d, "bug_pts_balance", 0)
	bug_pts_lifetime = _read_strict_int(d, "bug_pts_lifetime", 0)
	bug_free_entry_hw_dk = _read_strict_int(d, "bug_free_entry_hw_dk", -1)
	bug_trophies_awarded = _read_str_array(d, "bug_trophies_awarded")
	bug_swag_cycle_rem = _read_str_array(d, "bug_swag_cycle_rem")
	bug_derby_box = _read_box_array(d, "bug_derby_box")

	firework_queue.clear()
	if d.has("firework_queue"):
		var fq_raw: Variant = d["firework_queue"]
		if not (fq_raw is Array):
			_import_errors.append("invalid_array_firework_queue")
		else:
			for sv in (fq_raw as Array):
				if sv is int:
					firework_queue.append(int(sv))
				elif sv is float and not is_nan(float(sv)) and not is_inf(float(sv)) and float(sv) == floor(float(sv)):
					firework_queue.append(int(sv))
				else:
					_import_errors.append("non_integer_firework_queue")
					break
	else:
		firework_queue.clear()

	raffle_cycle_rem = _read_str_array(d, "raffle_cycle_rem")
	raffle_draws_total = _read_strict_int(d, "raffle_draws_total", 0)
	candy_shop_hw_dk = _read_strict_int(d, "candy_shop_hw_dk", -1)
	candy_trades_count = _read_strict_int(d, "candy_trades_count", 0)
	pumpkin_villager_trades_count = _read_strict_int(d, "pumpkin_villager_trades_count", 0)
	pumpkin_villager_cycle_rem = _read_str_array(d, "pumpkin_villager_cycle_rem")
	pumpkin_host_tier_year = _read_strict_int(d, "pumpkin_host_tier_year", -1)
	pumpkin_host_tier_claimed = _read_strict_int(d, "pumpkin_host_tier_claimed", 0)
	harvest_year = _read_strict_int(d, "harvest_year", -1)
	harvest_max_year_done = _read_strict_int(d, "harvest_max_year_done", -1)
	harvest_courses_done = _read_str_array(d, "harvest_courses_done")
	harvest_secrets_done = _read_str_array(d, "harvest_secrets_done")
	harvest_barter_count = _read_strict_int(d, "harvest_barter_count", 0)
	winter_delivery_year = _read_strict_int(d, "winter_delivery_year", -1)
	winter_sack_claimed_year = _read_strict_int(d, "winter_sack_claimed_year", -1)
	winter_stocking_awarded_year = _read_strict_int(d, "winter_stocking_awarded_year", -1)
	winter_delivered_vids = _read_str_array(d, "winter_delivered_vids")
	winter_completed_max_year = _read_strict_int(d, "winter_completed_max_year", -1)
	winter_completed_dk = _read_strict_int(d, "winter_completed_dk", -1)
	winter_completed_join_seq = _read_strict_int(d, "winter_completed_join_seq", -1)
	winter_stocking_claimed_max_year = _read_strict_int(d, "winter_stocking_claimed_max_year", -1)
	nye_lightstick_max_year = _read_strict_int(d, "nye_lightstick_max_year", -1)
	nye_toast_max_year = _read_strict_int(d, "nye_toast_max_year", -1)
	spring_year = _read_strict_int(d, "spring_year", -1)
	spring_envelope_max_year = _read_strict_int(d, "spring_envelope_max_year", -1)
	spring_greeted_vids = _read_str_array(d, "spring_greeted_vids")
	spring_completed_max_year = _read_strict_int(d, "spring_completed_max_year", -1)
	spring_completed_dk = _read_strict_int(d, "spring_completed_dk", -1)
	spring_completed_join_seq = _read_strict_int(d, "spring_completed_join_seq", -1)
	spring_gift_cycle_rem = _read_str_array(d, "spring_gift_cycle_rem")
	spring_fair_cycle_rem = _read_str_array(d, "spring_fair_cycle_rem")
	spring_fair_draws_total = _read_strict_int(d, "spring_fair_draws_total", 0)
