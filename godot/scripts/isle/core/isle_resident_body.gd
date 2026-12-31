extends RefCounted
class_name IsleResidentBody
## Per-resident physical state (fullness, energy, rest/sleep mode, bed occupancy).
## Separated from IsleDailyLife so each resident owns independent physical state
## while sharing one island-wide factual journal.

const Quirks = preload("res://scripts/isle/agents/isle_personality_quirks.gd")
const SLEEP_RATE := 1.5
const HUNGRY := 36.0
const TIRED := 28.0
const VALID_MODES := ["awake", "sleep", "rest"]

var fullness: float = 75.0
var energy: float = 90.0
var mode: String = "awake"
var sleep_at: int = 0
var home_rest: bool = false
var bed: Dictionary = {}
var food_ecology: Variant = null # Runtime-only binding for effort multiplier (never persisted)
var _import_errors: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	fullness = 75.0
	energy = 90.0
	mode = "awake"
	sleep_at = 0
	home_rest = false
	bed = {}
	_import_errors.clear()


func bind_food_ecology(p_food_ecology: Variant) -> void:
	food_ecology = p_food_ecology


func _bind_eco_from_kernel(k: Node) -> void:
	if food_ecology == null and k != null and k.get("food_ecology") != null:
		food_ecology = k.get("food_ecology")


static func _main_clock(k: Node) -> Variant:
	if k == null:
		return null
	if k.has_method("get_main_module"):
		var mc: Variant = k.call("get_main_module", "clock")
		if mc != null:
			return mc
	return k.get("clock")


static func _main_villagers(k: Node) -> Variant:
	if k == null:
		return null
	if k.has_method("get_main_module"):
		var mv: Variant = k.call("get_main_module", "villagers")
		if mv != null:
			return mv
	return k.get("villagers")


func body() -> Dictionary:
	return {"fullness": fullness, "energy": energy, "mode": mode, "home_rest": home_rest}


func effort(cost: float, food_eco_override: Variant = null, actor_cid: String = "clover") -> void:
	var eco: Variant = food_eco_override if food_eco_override != null else food_ecology
	var mult := 1.0
	if eco != null and eco.has_method("get_effort_multiplier"):
		mult = clampf(float(eco.call("get_effort_multiplier", actor_cid)), 0.5, 1.0)
	var eff_cost := maxf(0.0, cost) * mult
	energy = maxf(0.0, energy - eff_cost)
	fullness = maxf(0.0, fullness - eff_cost * 0.15)


func change_rest(
	k: Node,
	next: String,
	at_home: bool = false,
	bed_location: Dictionary = {},
	actor_cid: String = "clover"
) -> Dictionary:
	_bind_eco_from_kernel(k)
	if next not in VALID_MODES or next == mode:
		return {"ok": false, "reason": "invalid_rest"}
	var label := "醒来了" if mode == "sleep" else "结束休息"
	if next != "awake":
		label = ("回家" if at_home else "") + ("睡觉" if next == "sleep" else "休息")
	mode = next
	home_rest = next != "awake" and at_home
	if not home_rest:
		bed = {}
	elif not bed_location.is_empty():
		bed = bed_location.duplicate()
	var clk_cr: Variant = _main_clock(k)
	var eff_utc := int(clk_cr.get_effective_utc_sec()) if clk_cr != null else 0
	sleep_at = eff_utc if mode == "sleep" else 0
	var vil: Variant = _main_villagers(k)
	var life_ref: Variant = vil.get("life") if vil != null else null
	if life_ref != null and life_ref.has_method("record"):
		life_ref.call("record", k, mode, label, {}, [actor_cid])
	if mode == "sleep" and k != null and actor_cid == "clover":
		if k.has_method("auto_archive_life_marks_in_tx"):
			k.call("auto_archive_life_marks_in_tx", "sleep")
		elif k.get("nook_miles") != null and k.get("wallet") != null:
			var dt_s: Dictionary = clk_cr.get_datetime() if clk_cr != null else {"month": 1, "day": 1}
			var dshort_s := "%d/%d" % [int(dt_s.get("month", 1)), int(dt_s.get("day", 1))]
			var arch_s: Dictionary = k.nook_miles.auto_archive_unclaimed(k.wallet, dshort_s)
			if int(arch_s.get("archived_count", 0)) > 0 and life_ref != null and life_ref.has_method("record"):
				life_ref.call(
					"record",
					k,
					"life_marks",
					"睡前顺手收好了 %d 处生活印记（+%d 印记）" % [int(arch_s["archived_count"]), int(arch_s["total_reward"])],
					{"count": int(arch_s["archived_count"]), "reward": int(arch_s["total_reward"])},
					[actor_cid]
				)
	return {"ok": true, "mode": mode}


func _clear_non_hero_rest_visuals(k: Node, actor_cid: String) -> void:
	if k == null or actor_cid.is_empty() or actor_cid == "clover":
		return
	if k.has_method("clear_resident_rest_visuals"):
		k.call("clear_resident_rest_visuals", actor_cid)
	elif k.has_method("get_resident_actor"):
		var act_v: Variant = k.call("get_resident_actor", actor_cid)
		if act_v != null and is_instance_valid(act_v):
			if String(act_v.get("active_activity_posture")) == "napping" and act_v.has_method("clear_activity_posture"):
				act_v.call("clear_activity_posture")
			var bi_v: Variant = act_v.get("active_bubble_info")
			if bi_v is Dictionary and String((bi_v as Dictionary).get("emote", "")) == "sleep" and act_v.has_method("clear_pixel_bubble"):
				act_v.call("clear_pixel_bubble")


static func _should_keep_night_sleep(k: Node, actor_cid: String, is_home_rest: bool) -> bool:
	## Keep night-time home sleep until morning so neither Clover nor other residents wake up
	## after ~67s of energy regen or get startled awake by a read-only player/Agent handoff.
	## Explicit wake calls (`request_rest("awake")` / `set_rest("awake")` / floor stand-up) call
	## `change_rest("awake")` directly and wake the resident immediately at any hour.
	if not is_home_rest or k == null:
		return false
	var clk_sl: Variant = _main_clock(k)
	if clk_sl == null or not clk_sl.has_method("get_datetime"):
		return false
	var hr_sl := posmod(int((clk_sl.call("get_datetime") as Dictionary).get("hour", 10)), 24)
	var def_bed := 23 if actor_cid == "starter_uchi" else 22
	return Quirks.is_night(Quirks.settings(_main_villagers(k), actor_cid), hr_sl, def_bed)


func _advance_non_hero(k: Node, seconds: float, loading: bool, actor_cid: String) -> Dictionary:
	## Advances and recovers a non-hero resident's physical body (e.g. Partner) smoothly with
	## simulation time so effort(3) during pickups recovers naturally instead of draining to 0.
	if mode == "sleep":
		var clk_sl: Variant = _main_clock(k)
		var now: int = int(clk_sl.get_effective_utc_sec()) if clk_sl != null else sleep_at
		var elapsed := maxf(0.0, float(now - sleep_at)) if loading else maxf(0.0, seconds)
		sleep_at = maxi(sleep_at, now)
		energy = minf(100.0, energy + elapsed * SLEEP_RATE)
		var keep_night_sleep := _should_keep_night_sleep(k, actor_cid, home_rest)
		if energy >= 100.0 and not keep_night_sleep:
			mode = "awake"
			sleep_at = 0
			home_rest = false
			bed = {}
			if k != null and k.get("indoor_world") != null:
				k.indoor_world.stand_up_for(k, actor_cid, true)
			_clear_non_hero_rest_visuals(k, actor_cid)
		return {"ok": true, "mode": mode}
	var dt := maxf(0.0, seconds)
	if loading:
		if dt > 0.0:
			energy = minf(100.0, energy + dt * 0.25)
		return {"ok": true, "mode": mode}
	if dt <= 0.0:
		return {"ok": true, "mode": mode}

	var is_moving := false
	var is_swimming := false
	var in_cabin := false
	var is_seated := false
	var is_sleep_hour := false
	var is_player_controlled := false
	if k != null:
		is_player_controlled = String(k.get("controlled_cid")).strip_edges().to_lower() == actor_cid.strip_edges().to_lower()
		if k.has_method("is_resident_swimming"):
			is_swimming = bool(k.call("is_resident_swimming", actor_cid))
		var pc: Variant = k.get("player_controller")
		if pc != null and pc.has_method("is_resident_moving"):
			is_moving = bool(pc.call("is_resident_moving", actor_cid))
		var aut: Variant = k.get("autonomy")
		if aut != null:
			if aut.has_method("is_partner_in_cabin"):
				in_cabin = bool(aut.call("is_partner_in_cabin", actor_cid))
			var vseat_v: Variant = aut.get("_villager_seat")
			if vseat_v is Dictionary and (vseat_v as Dictionary).has(actor_cid):
				is_seated = true
		var clk: Variant = _main_clock(k)
		if clk != null and clk.has_method("get_datetime"):
			var hr := posmod(int((clk.call("get_datetime") as Dictionary).get("hour", 10)), 24)
			var def_bed_nh := 23 if actor_cid == "starter_uchi" else 22
			is_sleep_hour = Quirks.is_night(Quirks.settings(_main_villagers(k), actor_cid), hr, def_bed_nh)

	if mode == "rest":
		energy = minf(100.0, energy + dt * (0.75 if home_rest else 0.50))
		if energy >= 88.0:
			mode = "awake"
			home_rest = false
			bed = {}
			if k != null and k.get("indoor_world") != null:
				k.indoor_world.stand_up_for(k, actor_cid, true)
			_clear_non_hero_rest_visuals(k, actor_cid)
	else:
		if not is_sleep_hour or is_moving:
			fullness = maxf(0.0, fullness - dt / 540.0)
		if is_moving:
			energy = maxf(0.0, energy - dt / 480.0)
			if energy <= TIRED and not is_swimming and not is_player_controlled:
				var has_built_home_sleep := false
				if k != null and actor_cid != "starter_uchi" and k.has_method("get_resident_home"):
					var aut_sl: Variant = k.get("autonomy")
					var owner_ok: bool = aut_sl != null and aut_sl.has_method("get_owner") and String(aut_sl.call("get_owner", actor_cid)) == "autonomy"
					if owner_ok:
						var rh_sl: Variant = k.call("get_resident_home", actor_cid)
						var under_reno: bool = rh_sl != null and rh_sl.get("renovation") != null and bool(rh_sl.renovation.is_under_construction())
						if rh_sl != null and int(rh_sl.stage) >= 1 and not under_reno:
							has_built_home_sleep = true
				if not has_built_home_sleep or energy <= 5.0:
					mode = "rest"
					home_rest = in_cabin
					bed = {}
		elif in_cabin or is_sleep_hour or is_seated:
			energy = minf(100.0, energy + dt * 0.50)
		else:
			energy = minf(100.0, energy + dt * 0.25)
	return {"ok": true, "mode": mode}


func advance(k: Node, seconds: float, loading: bool = false, actor_cid: String = "clover") -> Dictionary:
	_bind_eco_from_kernel(k)
	if actor_cid != "clover":
		return _advance_non_hero(k, seconds, loading, actor_cid)
	if mode == "sleep":
		var clk_sl: Variant = _main_clock(k)
		var now: int = int(clk_sl.get_effective_utc_sec()) if clk_sl != null else sleep_at
		var elapsed := maxf(0.0, float(now - sleep_at)) if loading else seconds
		sleep_at = maxi(sleep_at, now)
		energy = minf(100.0, energy + elapsed * SLEEP_RATE)
		var keep_night_sleep := _should_keep_night_sleep(k, actor_cid, home_rest)
		if energy >= 100.0 and not keep_night_sleep:
			return change_rest(k, "awake", false, {}, actor_cid)
	elif not loading:
		fullness = maxf(0.0, fullness - seconds / 540.0)
		if mode == "rest":
			energy = minf(100.0, energy + seconds * (0.75 if home_rest else 0.50))
			if energy >= 88.0 or fullness < 12.0:
				return change_rest(k, "awake", false, {}, actor_cid)
		else:
			energy = maxf(0.0, energy - seconds / 480.0)
	return {"ok": true, "mode": mode}


func to_dict() -> Dictionary:
	return {
		"fullness": fullness,
		"energy": energy,
		"mode": mode,
		"sleep_at": sleep_at,
		"home_rest": home_rest,
		"bed": bed.duplicate(true),
	}


static func _whole(v: Variant) -> bool:
	if v is int:
		return int(v) >= 0
	if v is float:
		var fv := float(v)
		return is_finite(fv) and fv >= 0.0 and fv == floor(fv)
	return false


static func _is_valid_bed_home_id(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if s.is_empty() or s.length() > 64:
		return false
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		var is_lower := cp >= 0x61 and cp <= 0x7A
		var is_digit := cp >= 0x30 and cp <= 0x39
		if not (is_lower or is_digit or cp == 0x5F or cp == 0x2D):
			return false
	return true


func restore(data: Variant) -> bool:
	if not (data is Dictionary):
		return false
	var d := data as Dictionary
	if not _whole(d.get("sleep_at")):
		return false
	var m_v: Variant = d.get("mode")
	if not (m_v is String) or not (String(m_v) in VALID_MODES):
		return false
	var m_str := String(m_v)
	var hr_v: Variant = d.get("home_rest")
	if not (hr_v is bool):
		return false
	var hr_b := bool(hr_v)
	var sa_i := int(d["sleep_at"])
	if (m_str == "sleep") != (sa_i > 0) or (m_str == "awake" and hr_b):
		return false
	var location: Variant = d.get("bed", {})
	if not (location is Dictionary):
		return false
	var loc_d := location as Dictionary
	if not loc_d.is_empty():
		if not hr_b or not _whole(loc_d.get("slot")):
			return false
		for key in ["room", "uid"]:
			var kv: Variant = loc_d.get(key)
			if not (kv is String) or String(kv).is_empty():
				return false
		if loc_d.has("home_id") and not _is_valid_bed_home_id(loc_d.get("home_id")):
			return false
	for key in ["fullness", "energy"]:
		var v: Variant = d.get(key)
		if not (v is float or v is int):
			return false
		var fv := float(v)
		if not is_finite(fv) or fv < 0.0 or fv > 100.0:
			return false
	mode = m_str
	sleep_at = sa_i
	home_rest = hr_b
	bed = loc_d.duplicate(true)
	if not bed.is_empty():
		bed["slot"] = int(bed["slot"])
	fullness = float(d["fullness"])
	energy = float(d["energy"])
	_import_errors.clear()
	return true


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	if d.is_empty():
		return
	if not restore(d):
		_import_errors.append("invalid_resident_body")


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if not (mode in VALID_MODES):
		errs.append("invalid_body_mode")
	if (mode == "sleep") != (sleep_at > 0):
		errs.append("invalid_body_sleep_at")
	if mode == "awake" and home_rest:
		errs.append("invalid_body_awake_home_rest")
	if not is_finite(fullness) or fullness < 0.0 or fullness > 100.0:
		errs.append("invalid_body_fullness")
	if not is_finite(energy) or energy < 0.0 or energy > 100.0:
		errs.append("invalid_body_energy")
	if not bed.is_empty():
		if not home_rest or not _whole(bed.get("slot")):
			errs.append("invalid_body_bed")
		else:
			var bed_ok := true
			for key in ["room", "uid"]:
				var kv: Variant = bed.get(key)
				if not (kv is String) or String(kv).is_empty():
					bed_ok = false
					break
			if bed_ok and bed.has("home_id") and not _is_valid_bed_home_id(bed.get("home_id")):
				bed_ok = false
			if not bed_ok:
				errs.append("invalid_body_bed")
	return errs
