extends RefCounted
class_name IsleResidentTraits
## Authoritative catalog, fail-closed validation, toggle helpers, and transactional commit
## for structured per-resident personality traits, hobbies, and chronotype.
## Strictly decoupled from Markdown profile documents (zero text extraction).

const MAX_TRAITS: int = 5
const MAX_HOBBIES: int = 5
const MAX_DUTIES: int = 6
const DEFAULT_CHRONOTYPE: String = "普通"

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


static func validate_all(p_traits: Variant, p_hobbies: Variant, p_chronotype: Variant, p_duties: Variant = null) -> Array[String]:
	var errs: Array[String] = []
	errs.append_array(validate_traits(p_traits))
	errs.append_array(validate_hobbies(p_hobbies))
	errs.append_array(validate_chronotype(p_chronotype))
	if p_duties != null:
		errs.append_array(validate_duties(p_duties))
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
	b_duties: Array = []
) -> bool:
	if a_chronotype != b_chronotype:
		return false
	if a_traits.size() != b_traits.size() or a_hobbies.size() != b_hobbies.size() or a_duties.size() != b_duties.size():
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
	p_duties: Variant = null
) -> Dictionary:
	## Transactional write via existing IsleSession.commit_op with scoped residents snapshot and full validation.
	if session == null:
		return {"ok": false, "status": "rejected", "reason": "missing_session"}
	if resident_state == null:
		return {"ok": false, "status": "rejected", "reason": "missing_resident_state"}
	var errs := validate_all(p_traits, p_hobbies, p_chronotype, p_duties)
	if not errs.is_empty():
		return {"ok": false, "status": "rejected", "reason": errs[0], "errors": errs}
	var clean_traits := copy_clean_strings(p_traits)
	var clean_hobbies := copy_clean_strings(p_hobbies)
	var clean_chrono := p_chronotype
	var clean_duties: Variant = copy_clean_strings(p_duties as Array) if (p_duties is Array) else null
	var touched := PackedStringArray(["residents"]) if session.get_module("residents") != null else PackedStringArray()
	var apply_fn := func() -> Dictionary:
		return resident_state.call("set_personality_profile", clean_traits, clean_hobbies, clean_chrono, clean_duties) as Dictionary
	return session.commit_op(actor_id, "edit_resident_traits", apply_fn, "", {}, false, touched)
