extends RefCounted
class_name ValleyResidentWishes
## Mai Valley · Stage 8 Pillar 2 (Wave F): Affordance-Driven Resident Wishes
## Registered as gameplay module "wishes" in world_session.
## Constitution:
##   - Wishes are created ONLY from real thwarted affordances (never invented quests).
##   - Max 2 active wishes per resident; ZERO countdowns, ZERO failure penalties, ZERO numeric affinity.
##   - Offline residents express wishes strictly via icon-only cloud thought-bubbles (zero fabricated prose).
##   - Online Resident Agents receive purely objective `sensory_context` observations (never prescriptive commands).

const MAX_ACTIVE_PER_RESIDENT: int = 2
const MAX_FULFILLED_HISTORY: int = 40

const WISH_SPECS: Dictionary = {
	"warm_lamp": {
		"icon": "lamp",
		"tone": "warm",
		"sensory_zh": "屋里光线有点暗，书页不太好看清",
		"journal_zh": "在暖黄灯光下安安心心看起了书",
	},
	"hot_meal": {
		"icon": "soup",
		"tone": "warm",
		"sensory_zh": "肚子有点空，桌上还没有热乎的菜肴",
		"journal_zh": "在桌边开心地享用了刚端上的热菜",
	},
	"warm_hearth": {
		"icon": "fire",
		"tone": "warm",
		"sensory_zh": "外面风有点凉，附近没有温暖的炉火",
		"journal_zh": "围在温暖的火堆边驱走了寒意",
	},
	"cozy_seat": {
		"icon": "seat",
		"tone": "serene",
		"sensory_zh": "附近暂时没有空着的椅子可以落座",
		"journal_zh": "在刚添置好的椅子上舒舒服服歇了一会儿",
	},
	"fishing_rod": {
		"icon": "fish",
		"tone": "serene",
		"sensory_zh": "池水正好，可惜手边还没有可用的鱼竿",
		"journal_zh": "拿上鱼竿兴冲冲去水岸边垂钓了",
	},
	"stargaze": {
		"icon": "sparkle",
		"tone": "serene",
		"sensory_zh": "听说今天岛上天空会有特别的景色",
		"journal_zh": "抬头欣赏了岛上难得一见的天象",
	},
	"show_catch": {
		"icon": "fish",
		"tone": "serene",
		"sensory_zh": "刚刚钓到了一条很有意思的新奇鱼获",
		"journal_zh": "开心地分享了刚钓到的新奇鱼获",
	},
}

var wishes_by_resident: Dictionary = {} # cid -> Array[Dictionary]
var fulfilled_history: Array[Dictionary] = [] # oldest -> newest
var _fulfilled_day_guard: Dictionary = {} # "cid|kind" -> day_serial
var next_seq: int = 1


func _init() -> void:
	clear()


func clear() -> void:
	wishes_by_resident.clear()
	fulfilled_history.clear()
	_fulfilled_day_guard.clear()
	next_seq = 1


static func _norm_cid(raw: String) -> String:
	return raw.strip_edges().to_lower()


func _alloc_wish_id(cid: String, kind: String, day_serial: int) -> String:
	var wid := "wish_%s_%s_d%d_%04d" % [cid, kind, maxi(1, day_serial), next_seq]
	next_seq += 1
	return wid


func note_wish(
	char_id: String,
	kind: String,
	day_serial: int = 1,
	scene_path: String = "",
	context: Dictionary = {}
) -> Dictionary:
	var cid := _norm_cid(char_id)
	var k := kind.strip_edges().to_lower()
	if cid.is_empty() or not WISH_SPECS.has(k):
		return {"ok": false, "reason": "invalid_wish"}
	var cur_d: int = maxi(1, day_serial)
	# Avoid re-creating the exact same wish on the same civil day it was already fulfilled
	var gkey := "%s|%s" % [cid, k]
	if int(_fulfilled_day_guard.get(gkey, -1)) == cur_d and not bool(context.get("allow_repeat_same_day", false)):
		return {"ok": false, "reason": "already_fulfilled_today"}

	var arr: Array = wishes_by_resident.get(cid, []) as Array
	for existing in arr:
		if String((existing as Dictionary).get("kind", "")) == k:
			return {"ok": true, "created": false, "wish": (existing as Dictionary).duplicate(true)}

	if arr.size() >= MAX_ACTIVE_PER_RESIDENT:
		return {"ok": false, "reason": "wish_cap"}

	var spec: Dictionary = WISH_SPECS[k] as Dictionary
	var w: Dictionary = {
		"wish_id": _alloc_wish_id(cid, k, cur_d),
		"char_id": cid,
		"kind": k,
		"icon_id": String(spec["icon"]),
		"tone": String(spec["tone"]),
		"created_day": cur_d,
		"scene_path": scene_path.strip_edges(),
		"fulfilled": false,
	}
	arr.append(w)
	wishes_by_resident[cid] = arr
	return {"ok": true, "created": true, "wish": w.duplicate(true)}


func fulfill_wish(
	char_id: String,
	kind: String,
	day_serial: int = 1,
	detail: Dictionary = {}
) -> Dictionary:
	var cid := _norm_cid(char_id)
	var k := kind.strip_edges().to_lower()
	if cid.is_empty() or not wishes_by_resident.has(cid):
		return {"ok": false, "reason": "wish_not_found"}
	var arr: Array = wishes_by_resident[cid] as Array
	var found_idx: int = -1
	for i in range(arr.size()):
		if String((arr[i] as Dictionary).get("kind", "")) == k:
			found_idx = i
			break
	if found_idx < 0:
		return {"ok": false, "reason": "wish_not_found"}

	var w: Dictionary = (arr[found_idx] as Dictionary).duplicate(true)
	arr.remove_at(found_idx)
	if arr.is_empty():
		wishes_by_resident.erase(cid)
	else:
		wishes_by_resident[cid] = arr

	var cur_d: int = maxi(1, day_serial)
	w["fulfilled"] = true
	w["fulfilled_day"] = cur_d
	if not detail.is_empty():
		w["detail"] = detail.duplicate(true)
	fulfilled_history.append(w)
	while fulfilled_history.size() > MAX_FULFILLED_HISTORY:
		fulfilled_history.remove_at(0)
	_fulfilled_day_guard["%s|%s" % [cid, k]] = cur_d

	var spec: Dictionary = WISH_SPECS.get(k, {}) as Dictionary
	var j_sum: String = String(detail.get("journal_summary", spec.get("journal_zh", "完成了心里的小念头")))
	# Strictly non-guaranteed (~33%) small gift consideration — avoids vending-machine feel!
	var should_gift: bool = (absi(String(w["wish_id"]).hash()) % 3 == 0)
	return {
		"ok": true,
		"wish": w,
		"journal_summary": j_sum,
		"icon_id": String(w.get("icon_id", "sparkle")),
		"should_consider_gift": should_gift,
	}


func get_active_wishes(char_id: String) -> Array[Dictionary]:
	var cid := _norm_cid(char_id)
	var out: Array[Dictionary] = []
	if not wishes_by_resident.has(cid):
		return out
	for w in (wishes_by_resident[cid] as Array):
		if w is Dictionary:
			out.append((w as Dictionary).duplicate(true))
	return out


func has_active_wish(char_id: String, kind: String) -> bool:
	var k := kind.strip_edges().to_lower()
	for w in get_active_wishes(char_id):
		if String(w.get("kind", "")) == k:
			return true
	return false


func get_primary_wish(char_id: String) -> Dictionary:
	var arr := get_active_wishes(char_id)
	return arr[0] if not arr.is_empty() else {}


func get_sensory_context(char_id: String) -> Array[String]:
	## Returns purely objective environmental/physical observations for online Resident Agent `self.observe`.
	## Strictly NEVER emits prescriptive task directives!
	var out: Array[String] = []
	for w in get_active_wishes(char_id):
		var k: String = String(w.get("kind", ""))
		var spec: Dictionary = WISH_SPECS.get(k, {}) as Dictionary
		var s_zh: String = String(spec.get("sensory_zh", "")).strip_edges()
		if not s_zh.is_empty() and not out.has(s_zh):
			out.append(s_zh)
	return out


func export_state() -> Dictionary:
	var by_res: Dictionary = {}
	for cid in wishes_by_resident.keys():
		var copy_arr: Array[Dictionary] = []
		for w in (wishes_by_resident[cid] as Array):
			if w is Dictionary:
				copy_arr.append((w as Dictionary).duplicate(true))
		if not copy_arr.is_empty():
			by_res[String(cid)] = copy_arr
	var hist: Array[Dictionary] = []
	for h in fulfilled_history:
		hist.append(h.duplicate(true))
	return {
		"schema": "mai_valley_wishes_v1",
		"next_seq": next_seq,
		"wishes_by_resident": by_res,
		"fulfilled_history": hist,
		"fulfilled_day_guard": _fulfilled_day_guard.duplicate(true),
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	next_seq = maxi(1, int(raw.get("next_seq", 1)))
	var raw_by: Variant = raw.get("wishes_by_resident", {})
	if raw_by is Dictionary:
		for cid_k in (raw_by as Dictionary).keys():
			var cid := _norm_cid(String(cid_k))
			var arr_v: Variant = (raw_by as Dictionary)[cid_k]
			if cid.is_empty() or not (arr_v is Array):
				continue
			var clean_arr: Array[Dictionary] = []
			for wv in (arr_v as Array):
				if not (wv is Dictionary):
					continue
				var wd: Dictionary = (wv as Dictionary).duplicate(true)
				var wk: String = String(wd.get("kind", "")).strip_edges().to_lower()
				if not WISH_SPECS.has(wk):
					continue
				wd["char_id"] = cid
				wd["kind"] = wk
				wd["icon_id"] = String((WISH_SPECS[wk] as Dictionary)["icon"])
				wd["tone"] = String((WISH_SPECS[wk] as Dictionary)["tone"])
				clean_arr.append(wd)
				if clean_arr.size() >= MAX_ACTIVE_PER_RESIDENT:
					break
			if not clean_arr.is_empty():
				wishes_by_resident[cid] = clean_arr
	var raw_h: Variant = raw.get("fulfilled_history", [])
	if raw_h is Array:
		for hv in (raw_h as Array):
			if hv is Dictionary:
				fulfilled_history.append((hv as Dictionary).duplicate(true))
		while fulfilled_history.size() > MAX_FULFILLED_HISTORY:
			fulfilled_history.remove_at(0)
	var raw_g: Variant = raw.get("fulfilled_day_guard", {})
	if raw_g is Dictionary:
		for gk in (raw_g as Dictionary).keys():
			_fulfilled_day_guard[String(gk)] = int((raw_g as Dictionary)[gk])
