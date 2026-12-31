extends RefCounted
class_name IsleResidentTraits
## Authoritative catalog, fail-closed validation, toggle helpers, and transactional commit
## for structured per-resident personality traits, hobbies, and chronotype.
## Strictly decoupled from Markdown profile documents (zero text extraction).

const MAX_TRAITS: int = 5
const MAX_HOBBIES: int = 5
const MAX_DUTIES: int = 6
const MAX_LEARNED_HABITS: int = 3
const MAX_HABIT_COUNTERS: int = 16
const HABIT_PROMOTE_COUNT: int = 3
const DEFAULT_CHRONOTYPE: String = "普通"

const HABIT_PERIODS: Array[String] = [
	"morning",
	"afternoon",
	"evening",
]

const HABIT_PERIOD_LABELS: Dictionary = {
	"morning": "清晨",
	"afternoon": "午后",
	"evening": "傍晚",
}

const HABIT_ACTIVITIES: Array[String] = [
	"fish",
	"bug_watch",
	"garden",
	"farm",
	"cook",
	"craft",
	"read",
	"music",
	"paint",
	"tabletop",
	"shop",
	"venue_visit",
	"stroll_shore",
	"campfire",
]

const HABIT_ACTIVITY_LABELS: Dictionary = {
	"fish": "垂钓",
	"bug_watch": "赏虫",
	"garden": "照料花草",
	"farm": "农作",
	"cook": "烹饪",
	"craft": "手作",
	"read": "阅读",
	"music": "音乐",
	"paint": "绘画",
	"tabletop": "桌游",
	"shop": "逛店",
	"venue_visit": "逛小店",
	"stroll_shore": "海边散步",
	"campfire": "烤篝火",
}

const ALL_DUTIES: Array[String] = [
	"农作",
	"园艺",
	"料理",
	"采集",
	"制作",
	"经营",
]

const CHRONOTYPES: Array[String] = [
	"早起",
	"普通",
	"夜猫子",
]

const MUTUALLY_EXCLUSIVE_TRAIT_PAIRS: Array = [
	["勤快", "慵懒"],
	["外向", "内向"],
	["规律", "随性"],
]

const TRAIT_OPPOSITES: Dictionary = {
	"勤快": "慵懒",
	"慵懒": "勤快",
	"外向": "内向",
	"内向": "外向",
	"规律": "随性",
	"随性": "规律",
}

const INDEPENDENT_TRAITS: Array[String] = [
	"好奇",
	"恋家",
	"细心",
	"体贴",
	"专注",
	"活泼",
	"悠闲",
	"爱美",
	"贪吃",
	"爱玩",
]

const ALL_TRAITS: Array[String] = [
	"勤快", "慵懒",
	"外向", "内向",
	"规律", "随性",
	"好奇", "恋家",
	"细心", "体贴",
	"专注", "活泼",
	"悠闲", "爱美",
	"贪吃", "爱玩",
]

const ALL_HOBBIES: Array[String] = [
	"钓鱼", "捕虫", "潜水", "园艺", "种植",
	"采集", "烹饪", "木工", "建造", "绘画",
	"阅读", "音乐", "游戏", "穿搭", "装修",
	"购物", "摄影", "散步", "观景", "美食",
]


static func is_valid_trait(raw: Variant) -> bool:
	return (raw is String) and (String(raw) in ALL_TRAITS)


static func is_valid_hobby(raw: Variant) -> bool:
	return (raw is String) and (String(raw) in ALL_HOBBIES)


static func is_valid_chronotype(raw: Variant) -> bool:
	return (raw is String) and (String(raw) in CHRONOTYPES)


static func is_valid_duty(raw: Variant) -> bool:
	return (raw is String) and (String(raw) in ALL_DUTIES)


static func period_for_hour(hour: int) -> String:
	var h := posmod(hour, 24)
	if h >= 5 and h < 12:
		return "morning"
	if h >= 12 and h < 18:
		return "afternoon"
	return "evening"


static func make_habit_key(period: String, activity: String) -> String:
	var p := period.strip_edges()
	var a := activity.strip_edges()
	if not (p in HABIT_PERIODS) or not (a in HABIT_ACTIVITIES):
		return ""
	return "%s|%s" % [p, a]


static func is_valid_habit_key(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	var parts := s.split("|", true)
	if parts.size() != 2:
		return false
	return (parts[0] in HABIT_PERIODS) and (parts[1] in HABIT_ACTIVITIES)


static func parse_habit_key(key: String) -> Dictionary:
	if not is_valid_habit_key(key):
		return {}
	var parts := key.split("|", true)
	return {"period": parts[0], "activity": parts[1]}


static func format_habit_label(key: String) -> String:
	var p := parse_habit_key(key)
	if p.is_empty():
		return ""
	var pl := String(HABIT_PERIOD_LABELS.get(String(p["period"]), ""))
	var al := String(HABIT_ACTIVITY_LABELS.get(String(p["activity"]), ""))
	return "%s · %s" % [pl, al]


static func _is_strict_positive_int(raw: Variant) -> bool:
	if raw is int:
		return int(raw) >= 1 and int(raw) <= 999999
	if raw is float:
		var fv := float(raw)
		return is_finite(fv) and fv == floor(fv) and fv >= 1.0 and fv <= 999999.0
	return false


static func validate_learned_habits(raw: Variant) -> Array[String]:
	var errs: Array[String] = []
	if not (raw is Array):
		errs.append("invalid_learned_habits_type")
		return errs
	var arr := raw as Array
	if arr.size() > MAX_LEARNED_HABITS:
		errs.append("too_many_learned_habits")
	var seen: Dictionary = {}
	for item in arr:
		if not (item is String):
			errs.append("invalid_learned_habit_entry_type")
			continue
		var s := String(item)
		if not is_valid_habit_key(s):
			errs.append("unknown_learned_habit")
			continue
		if seen.has(s):
			errs.append("duplicate_learned_habit")
			continue
		seen[s] = true
	return errs


static func validate_habit_counts(raw: Variant) -> Array[String]:
	var errs: Array[String] = []
	if not (raw is Dictionary):
		errs.append("invalid_habit_counts_type")
		return errs
	var d := raw as Dictionary
	if d.size() > MAX_HABIT_COUNTERS:
		errs.append("too_many_habit_counts")
	for kv in d.keys():
		if not is_valid_habit_key(kv):
			errs.append("unknown_habit_count_key")
			continue
		if not _is_strict_positive_int(d[kv]):
			errs.append("invalid_habit_count_value")
	return errs


static func copy_clean_habit_counts(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for kv in raw.keys():
		if is_valid_habit_key(kv) and _is_strict_positive_int(raw[kv]):
			out[String(kv)] = int(raw[kv])
	return out


static func record_habit_observation(
	current_habits: Array,
	current_counts: Dictionary,
	period: String,
	activity: String,
	source: String
) -> Dictionary:
	## Phase 1D iron rule: habits ONLY learn from explicit player or online Agent choices.
	## Offline autonomy ("autonomy") is NEVER allowed to reinforce its own habits.
	var src := source.strip_edges().to_lower()
	if src != "player" and src != "agent":
		return {
			"ok": false,
			"reason": "autonomy_cannot_learn_habit",
			"habits": copy_clean_strings(current_habits),
			"counts": copy_clean_habit_counts(current_counts),
			"promoted": false,
		}
	var hkey := make_habit_key(period, activity)
	if hkey.is_empty():
		return {
			"ok": false,
			"reason": "invalid_habit_key",
			"habits": copy_clean_strings(current_habits),
			"counts": copy_clean_habit_counts(current_counts),
			"promoted": false,
		}
	var next_counts := copy_clean_habit_counts(current_counts)
	var prev_habits := copy_clean_strings(current_habits)
	if not next_counts.has(hkey) and next_counts.size() >= MAX_HABIT_COUNTERS:
		var evict_k := ""
		var evict_c := 1 << 30
		for ek_v in next_counts.keys():
			var ek := String(ek_v)
			if prev_habits.has(ek):
				continue
			var ec := int(next_counts[ek_v])
			if ec < evict_c or (ec == evict_c and (evict_k.is_empty() or ek < evict_k)):
				evict_c = ec
				evict_k = ek
		if not evict_k.is_empty():
			next_counts.erase(evict_k)
		else:
			return {
				"ok": false,
				"reason": "habit_counter_full",
				"habits": prev_habits,
				"counts": next_counts,
				"promoted": false,
			}
	var new_cnt := mini(999999, int(next_counts.get(hkey, 0)) + 1)
	next_counts[hkey] = new_cnt

	# Keep existing promoted habits plus any counter reaching HABIT_PROMOTE_COUNT, ranked by count desc.
	var cands: Array[String] = []
	for ph in prev_habits:
		if is_valid_habit_key(ph) and not cands.has(ph):
			cands.append(ph)
	for ck_v in next_counts.keys():
		var ck := String(ck_v)
		if int(next_counts[ck_v]) >= HABIT_PROMOTE_COUNT and not cands.has(ck):
			cands.append(ck)
	cands.sort_custom(func(a: String, b: String) -> bool:
		var ca := int(next_counts.get(a, HABIT_PROMOTE_COUNT))
		var cb := int(next_counts.get(b, HABIT_PROMOTE_COUNT))
		if ca != cb:
			return ca > cb
		return a < b
	)
	var next_habits: Array = []
	for i in range(mini(MAX_LEARNED_HABITS, cands.size())):
		next_habits.append(cands[i])
	var promoted := next_habits.has(hkey) and not prev_habits.has(hkey)
	return {
		"ok": true,
		"key": hkey,
		"count": new_cnt,
		"habits": next_habits,
		"counts": next_counts,
		"promoted": promoted,
	}


static func remove_learned_habit(current_habits: Array, current_counts: Dictionary, hkey: String) -> Dictionary:
	var next_habits := copy_clean_strings(current_habits)
	var next_counts := copy_clean_habit_counts(current_counts)
	var changed := false
	var idx := next_habits.find(hkey)
	if idx >= 0:
		next_habits.remove_at(idx)
		changed = true
	if next_counts.has(hkey):
		next_counts.erase(hkey)
		changed = true
	return {"ok": true, "changed": changed, "habits": next_habits, "counts": next_counts}


static func opposite_trait(trait_name: String) -> String:
	return String(TRAIT_OPPOSITES.get(trait_name, ""))


static func copy_clean_strings(raw: Array) -> Array:
	var out: Array = []
	for item in raw:
		out.append(String(item))
	return out


static func validate_traits(raw: Variant) -> Array[String]:
	var errs: Array[String] = []
	if not (raw is Array):
		errs.append("invalid_traits_type")
		return errs
	var arr := raw as Array
	if arr.size() > MAX_TRAITS:
		errs.append("too_many_traits")
	var seen: Dictionary = {}
	for item in arr:
		if not (item is String):
			errs.append("invalid_trait_entry_type")
			continue
		var s := String(item)
		if not (s in ALL_TRAITS):
			errs.append("unknown_trait")
			continue
		if seen.has(s):
			errs.append("duplicate_trait")
			continue
		seen[s] = true
	for pair_v in MUTUALLY_EXCLUSIVE_TRAIT_PAIRS:
		var pair := pair_v as Array
		if seen.has(String(pair[0])) and seen.has(String(pair[1])):
			errs.append("mutually_exclusive_traits")
	return errs


static func validate_hobbies(raw: Variant) -> Array[String]:
	var errs: Array[String] = []
	if not (raw is Array):
		errs.append("invalid_hobbies_type")
		return errs
	var arr := raw as Array
	if arr.size() > MAX_HOBBIES:
		errs.append("too_many_hobbies")
	var seen: Dictionary = {}
	for item in arr:
		if not (item is String):
			errs.append("invalid_hobby_entry_type")
			continue
		var s := String(item)
		if not (s in ALL_HOBBIES):
			errs.append("unknown_hobby")
			continue
		if seen.has(s):
			errs.append("duplicate_hobby")
			continue
		seen[s] = true
	return errs


static func validate_chronotype(raw: Variant) -> Array[String]:
	var errs: Array[String] = []
	if not (raw is String):
		errs.append("invalid_chronotype_type")
		return errs
	if not (String(raw) in CHRONOTYPES):
		errs.append("invalid_chronotype")
	return errs


static func validate_duties(raw: Variant) -> Array[String]:
	var errs: Array[String] = []
	if not (raw is Array):
		errs.append("invalid_duties_type")
		return errs
	var arr := raw as Array
	if arr.size() > MAX_DUTIES:
		errs.append("too_many_duties")
	var seen: Dictionary = {}
	for item in arr:
		if not (item is String):
			errs.append("invalid_duty_entry_type")
			continue
		var s := String(item)
		if not (s in ALL_DUTIES):
			errs.append("unknown_duty")
			continue
		if seen.has(s):
			errs.append("duplicate_duty")
			continue
		seen[s] = true
	return errs


static func validate_all(
	p_traits: Variant,
	p_hobbies: Variant,
	p_chronotype: Variant,
	p_duties: Variant = null,
	p_learned_habits: Variant = null,
	p_habit_counts: Variant = null
) -> Array[String]:
	var errs: Array[String] = []
	errs.append_array(validate_traits(p_traits))
	errs.append_array(validate_hobbies(p_hobbies))
	errs.append_array(validate_chronotype(p_chronotype))
	if p_duties != null:
		errs.append_array(validate_duties(p_duties))
	if p_learned_habits != null:
		errs.append_array(validate_learned_habits(p_learned_habits))
	if p_habit_counts != null:
		errs.append_array(validate_habit_counts(p_habit_counts))
	return errs


static func toggle_trait(current: Array, candidate: String) -> Dictionary:
	var next := copy_clean_strings(current)
	if not (candidate in ALL_TRAITS):
		return {"ok": false, "selected": false, "traits": next, "replaced": "", "reason": "unknown_trait"}
	var idx := next.find(candidate)
	if idx >= 0:
		next.remove_at(idx)
		return {"ok": true, "selected": false, "traits": next, "replaced": "", "reason": ""}
	var opp := opposite_trait(candidate)
	if not opp.is_empty():
		var opp_idx := next.find(opp)
		if opp_idx >= 0:
			next[opp_idx] = candidate
			return {"ok": true, "selected": true, "traits": next, "replaced": opp, "reason": ""}
	if next.size() >= MAX_TRAITS:
		return {"ok": false, "selected": false, "traits": next, "replaced": "", "reason": "max_traits_reached"}
	next.append(candidate)
	return {"ok": true, "selected": true, "traits": next, "replaced": "", "reason": ""}


static func toggle_hobby(current: Array, candidate: String) -> Dictionary:
	var next := copy_clean_strings(current)
	if not (candidate in ALL_HOBBIES):
		return {"ok": false, "selected": false, "hobbies": next, "reason": "unknown_hobby"}
	var idx := next.find(candidate)
	if idx >= 0:
		next.remove_at(idx)
		return {"ok": true, "selected": false, "hobbies": next, "reason": ""}
	if next.size() >= MAX_HOBBIES:
		return {"ok": false, "selected": false, "hobbies": next, "reason": "max_hobbies_reached"}
	next.append(candidate)
	return {"ok": true, "selected": true, "hobbies": next, "reason": ""}


static func toggle_duty(current: Array, candidate: String) -> Dictionary:
	var next := copy_clean_strings(current)
	if not (candidate in ALL_DUTIES):
		return {"ok": false, "selected": false, "duties": next, "reason": "unknown_duty"}
	var idx := next.find(candidate)
	if idx >= 0:
		next.remove_at(idx)
		return {"ok": true, "selected": false, "duties": next, "reason": ""}
	if next.size() >= MAX_DUTIES:
		return {"ok": false, "selected": false, "duties": next, "reason": "max_duties_reached"}
	next.append(candidate)
	return {"ok": true, "selected": true, "duties": next, "reason": ""}


static func is_default_empty(p_traits: Array, p_hobbies: Array, p_chronotype: String, p_duties: Array = []) -> bool:
	return p_traits.is_empty() and p_hobbies.is_empty() and p_duties.is_empty() and p_chronotype == DEFAULT_CHRONOTYPE


static func equals_profile(
	a_traits: Array,
	a_hobbies: Array,
	a_chronotype: String,
	b_traits: Array,
	b_hobbies: Array,
	b_chronotype: String,
	a_duties: Array = [],
	b_duties: Array = [],
	a_habits: Array = [],
	b_habits: Array = []
) -> bool:
	if a_chronotype != b_chronotype:
		return false
	if a_traits.size() != b_traits.size() or a_hobbies.size() != b_hobbies.size() or a_duties.size() != b_duties.size() or a_habits.size() != b_habits.size():
		return false
	for i in range(a_traits.size()):
		if String(a_traits[i]) != String(b_traits[i]):
			return false
	for i in range(a_hobbies.size()):
		if String(a_hobbies[i]) != String(b_hobbies[i]):
			return false
	for i in range(a_duties.size()):
		if String(a_duties[i]) != String(b_duties[i]):
			return false
	for i in range(a_habits.size()):
		if String(a_habits[i]) != String(b_habits[i]):
			return false
	return true


static func format_summary_for_width(
	p_traits: Array,
	p_hobbies: Array,
	p_chronotype: String,
	max_px: float,
	measure_fn: Callable,
	p_duties: Array = []
) -> String:
	## Builds a pixel-budget-aware summary that NEVER exceeds max_px (zero mid-word ".." truncation).
	var chrono := p_chronotype if is_valid_chronotype(p_chronotype) else DEFAULT_CHRONOTYPE
	var all_tags: Array[String] = []
	for dv in p_duties:
		var ds := String(dv)
		if not ds.is_empty():
			all_tags.append(ds)
	for tv in p_traits:
		var ts := String(tv)
		if not ts.is_empty():
			all_tags.append(ts)
	for hv in p_hobbies:
		var hs := String(hv)
		if not hs.is_empty():
			all_tags.append(hs)
	if all_tags.is_empty():
		var empty_lbl := "作息·%s" % chrono
		if not measure_fn.is_valid() or float(measure_fn.call(empty_lbl)) <= max_px:
			return empty_lbl
		return chrono
	if not measure_fn.is_valid():
		return "%s · %s" % [chrono, "、".join(all_tags)]
	var total := all_tags.size()
	var best := ""
	var shown: Array[String] = []
	for i in range(total):
		shown.append(all_tags[i])
		var rem := total - shown.size()
		var cand := "%s · %s" % [chrono, "、".join(shown)]
		if rem > 0:
			cand += " +%d" % rem
		if float(measure_fn.call(cand)) <= max_px:
			best = cand
		else:
			break
	if not best.is_empty():
		return best
	var compact_cnt := "%s · %d项" % [chrono, total]
	if float(measure_fn.call(compact_cnt)) <= max_px:
		return compact_cnt
	return chrono


static func commit_resident_profile_tags(
	session: IsleSession,
	resident_state: RefCounted,
	p_traits: Array,
	p_hobbies: Array,
	p_chronotype: String,
	actor_id: String = "player",
	p_duties: Variant = null,
	p_learned_habits: Variant = null,
	p_habit_counts: Variant = null
) -> Dictionary:
	## Transactional write via existing IsleSession.commit_op with scoped residents snapshot and full validation.
	if session == null:
		return {"ok": false, "status": "rejected", "reason": "missing_session"}
	if resident_state == null:
		return {"ok": false, "status": "rejected", "reason": "missing_resident_state"}
	var errs := validate_all(p_traits, p_hobbies, p_chronotype, p_duties, p_learned_habits, p_habit_counts)
	if not errs.is_empty():
		return {"ok": false, "status": "rejected", "reason": errs[0], "errors": errs}
	var clean_traits := copy_clean_strings(p_traits)
	var clean_hobbies := copy_clean_strings(p_hobbies)
	var clean_chrono := p_chronotype
	var clean_duties: Variant = copy_clean_strings(p_duties as Array) if (p_duties is Array) else null
	var clean_habits: Variant = copy_clean_strings(p_learned_habits as Array) if (p_learned_habits is Array) else null
	var clean_hcounts: Variant = copy_clean_habit_counts(p_habit_counts as Dictionary) if (p_habit_counts is Dictionary) else null
	var touched := PackedStringArray(["residents"]) if session.get_module("residents") != null else PackedStringArray()
	var apply_fn := func() -> Dictionary:
		var pr: Dictionary = resident_state.call("set_personality_profile", clean_traits, clean_hobbies, clean_chrono, clean_duties) as Dictionary
		if not bool(pr.get("ok", false)):
			return pr
		if clean_habits != null or clean_hcounts != null:
			var hr: Dictionary = resident_state.call("set_learned_habits", clean_habits if clean_habits != null else resident_state.get("learned_habits"), clean_hcounts) as Dictionary
			if not bool(hr.get("ok", false)):
				return hr
			pr["learned_habits"] = hr.get("learned_habits", [])
		return pr
	return session.commit_op(actor_id, "edit_resident_traits", apply_fn, "", {}, false, touched)


static func commit_clear_learned_habits(
	session: IsleSession,
	resident_state: RefCounted,
	hkey: String = "",
	actor_id: String = "player"
) -> Dictionary:
	if session == null:
		return {"ok": false, "status": "rejected", "reason": "missing_session"}
	if resident_state == null:
		return {"ok": false, "status": "rejected", "reason": "missing_resident_state"}
	var touched := PackedStringArray(["residents"]) if session.get_module("residents") != null else PackedStringArray()
	return session.commit_op(actor_id, "clear_resident_habits", func() -> Dictionary:
		return resident_state.call("clear_learned_habit", hkey) as Dictionary
	, "", {}, false, touched)
