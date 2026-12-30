extends RefCounted
class_name IsleVisitorScheduler
## Pure static ACNH 2-week anti-drought weekly visitor scheduler (Opus M5 §3.2).
## Guarantees:
##   - Every eligible visitor appears AT LEAST ONCE in any 2 consecutive weeks, and AT MOST ONCE per week!
##   - `REPEAT_P = 0.5`: visitors absent last week are 100% guaranteed this week; visitors who came last week roll 50%.
##   - Same visitor avoids landing on the exact same weekday as prior week (deterministic retry up to 8x).
##   - Independent beach slot (`visitor_ouming`) & independent starry-night slot (`visitor_xingyu`, max 1/week).

const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")

const REPEAT_P: float = 0.50
const PLAZA_POOL_ALL: Array[String] = ["visitor_rongsha", "tailor_fangsha", "visitor_chanming", "visitor_langhua"]
const BEACH_VISITOR_ID: String = "visitor_ouming"
const STAR_VISITOR_ID: String = "visitor_xingyu"


static func build_week_plan(
	world_seed: int,
	week_id: int,
	prev_plaza: Array,
	prev_plaza_weekdays: Dictionary,
	prev_beach: bool,
	prev_beach_weekday: int,
	fangsha_eligible: bool,
	hemisphere: String = "north"
) -> Dictionary:
	## Generates deterministic Mon-Fri plaza & beach assignments + 0..1 meteor-night starlight visitor for `week_id` (Sunday day_key).
	var rng := IsleRngScript.for_stream(world_seed, "visitor_week", week_id)
	var eligible: Array[String] = []
	for vid in PLAZA_POOL_ALL:
		if vid == "tailor_fangsha" and not fangsha_eligible:
			continue
		eligible.append(vid)

	var prev_set: Dictionary = {}
	for pv in prev_plaza:
		prev_set[String(pv)] = true

	var must: Array[String] = []
	var maybe: Array[String] = []
	for vid in eligible:
		if not prev_set.has(vid):
			must.append(vid)
		else:
			maybe.append(vid)
	maybe.sort()

	var chosen: Array[String] = must.duplicate()
	for vid in maybe:
		if rng.randf() < REPEAT_P:
			chosen.append(vid)

	# Assign Mon(1)..Fri(5) via exact deterministic backtracking so NO returning visitor EVER repeats prior weekday!
	var plaza_map: Dictionary = {} # weekday string "1".."5" -> vid
	var plaza_weekdays_out: Dictionary = {} # vid -> weekday int
	var day_order: Array[int] = [1, 2, 3, 4, 5]
	rng.shuffle(day_order)
	var assigned_days: Array[int] = []
	assigned_days.resize(chosen.size())
	var used_days: Dictionary = {}
	if not _assign_weekdays_no_clash(chosen, 0, used_days, day_order, prev_plaza_weekdays, assigned_days):
		for i_fb in range(chosen.size()):
			assigned_days[i_fb] = day_order[i_fb]
	for i in range(chosen.size()):
		var wd := assigned_days[i]
		var vid := chosen[i]
		plaza_map[str(wd)] = vid
		plaza_weekdays_out[vid] = wd

	# Beach visitor (`visitor_ouming`, independent Mon..Fri slot, guaranteed if absent last week!)
	var beach_wd := -1
	var beach_comes := (not prev_beach) or (rng.randf() < REPEAT_P)
	if beach_comes:
		var b_days: Array[int] = [1, 2, 3, 4, 5]
		rng.shuffle(b_days)
		beach_wd = b_days[0]
		if beach_wd == prev_beach_weekday and b_days.size() > 1:
			beach_wd = b_days[1]

	# Starry-night visitor (`visitor_xingyu`, max 1 night per week strictly on a meteor night!)
	var meteor_days: Array[int] = []
	for offset in range(7):
		var dk := week_id + offset
		var winfo := IsleWeatherScript.day(world_seed, dk, hemisphere)
		if int(winfo.get("meteor", 0)) > 0:
			meteor_days.append(dk)
	var star_night_dk := -1
	if not meteor_days.is_empty():
		star_night_dk = meteor_days[rng.randi_range(0, meteor_days.size() - 1)]

	return {
		"week_id": week_id,
		"plaza": plaza_map,
		"plaza_weekdays": plaza_weekdays_out,
		"plaza_list": chosen,
		"beach_weekday": beach_wd,
		"star_night_dk": star_night_dk,
	}


static func _assign_weekdays_no_clash(
	chosen: Array[String],
	idx: int,
	used_days: Dictionary,
	day_order: Array[int],
	prev_pw: Dictionary,
	out_days: Array[int]
) -> bool:
	if idx >= chosen.size():
		return true
	var vid := chosen[idx]
	var forbidden := int(prev_pw.get(vid, -1))
	for wd in day_order:
		if used_days.has(wd) or wd == forbidden:
			continue
		used_days[wd] = true
		out_days[idx] = wd
		if _assign_weekdays_no_clash(chosen, idx + 1, used_days, day_order, prev_pw, out_days):
			return true
		used_days.erase(wd)
	return false
