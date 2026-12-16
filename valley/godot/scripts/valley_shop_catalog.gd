extends RefCounted
## Mai Valley · 岛屿普通商店目录与复购目录（面向 preload 使用）
## 常驻基础用品 + 基于 (day_serial, world_seed) 的确定性每日家具/装饰轮换 + 四季限定商品。
## 复购目录仅记录曾合法获得的普通商店商品；手作、自然资源、鱼、水果与独特纪念品绝不进入复购目录。

const DEFAULT_CATALOG_PATH: String = "res://assets/gameplay/shop_catalog.json"
const DEFAULT_ROTATION_COUNT: int = 4

const NON_REORDERABLE_KINDS: PackedStringArray = [
	"fish",
	"fruit",
	"forage",
	"crop",
	"flower",
	"natural_resource",
	"resource",
	"handmade",
	"craft",
	"souvenir",
	"unique",
	"dish",
	"photo",
	"letter",
	"diary",
]

const NON_REORDERABLE_ORIGIN_KINDS: PackedStringArray = [
	"handmade",
	"crafted",
	"foraged",
	"fished",
	"harvested",
	"souvenir",
	"unique",
	"wild",
]

var definitions: Dictionary = {} # definition_id -> def dict
var essential_ids: Array[String] = []
var rotation_ids: Array[String] = []
var seasonal_ids_by_season: Dictionary = {
	"spring": [],
	"summer": [],
	"autumn": [],
	"winter": [],
}
var daily_rotation_count: int = DEFAULT_ROTATION_COUNT
var unlocked_reorder_by_buyer: Dictionary = {} # buyer_id_lower -> {definition_id: true}


func _init(catalog_path: String = DEFAULT_CATALOG_PATH) -> void:
	load_catalog(catalog_path)


func load_catalog(catalog_path: String = DEFAULT_CATALOG_PATH) -> Dictionary:
	definitions.clear()
	essential_ids.clear()
	rotation_ids.clear()
	for s_k in ["spring", "summer", "autumn", "winter"]:
		seasonal_ids_by_season[s_k] = []
	daily_rotation_count = DEFAULT_ROTATION_COUNT

	if not FileAccess.file_exists(catalog_path):
		return {"ok": false, "reason": "catalog_not_found"}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(catalog_path))
	if not (parsed is Dictionary):
		return {"ok": false, "reason": "invalid_catalog_json"}
	var root_d: Dictionary = parsed
	daily_rotation_count = maxi(1, int(root_d.get("daily_rotation_count", DEFAULT_ROTATION_COUNT)))
	var raw_items: Variant = root_d.get("items", [])
	if not (raw_items is Array):
		return {"ok": false, "reason": "invalid_catalog_items"}

	for entry_v in (raw_items as Array):
		if not (entry_v is Dictionary):
			continue
		var d: Dictionary = (entry_v as Dictionary).duplicate(true)
		var def_id := String(d.get("definition_id", "")).strip_edges()
		if def_id.is_empty():
			continue
		definitions[def_id] = d
		var grp := String(d.get("stock_group", "essential")).strip_edges().to_lower()
		match grp:
			"essential":
				essential_ids.append(def_id)
			"daily_rotation":
				rotation_ids.append(def_id)
			"seasonal":
				var sn := String(d.get("season", "")).strip_edges().to_lower()
				if seasonal_ids_by_season.has(sn):
					(seasonal_ids_by_season[sn] as Array).append(def_id)
	return {"ok": true, "count": definitions.size(), "reason": ""}


func has_definition(def_id: String) -> bool:
	return definitions.has(def_id.strip_edges())


func get_definition(def_id: String) -> Dictionary:
	var key := def_id.strip_edges()
	if definitions.has(key):
		return (definitions[key] as Dictionary).duplicate(true)
	return {}


func get_all_definitions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var keys: Array = definitions.keys()
	keys.sort()
	for k in keys:
		out.append((definitions[k] as Dictionary).duplicate(true))
	return out


static func _mix_u64(x: int) -> int:
	var z: int = x
	z = (z ^ (z >> 30)) * -4658895280553007687
	z = (z ^ (z >> 27)) * -7723592293110705685
	return z ^ (z >> 31)


static func _deterministic_rotation_slice(pool: Array[String], day_serial: int, world_seed: int, pick_count: int) -> Array[String]:
	if pool.is_empty() or pick_count <= 0:
		return []
	var scored: Array[Dictionary] = []
	var base_seed: int = _mix_u64((day_serial * 1000003) ^ (world_seed * 9176 + 0x517CC1B7))
	for idx in range(pool.size()):
		var def_id := pool[idx]
		var h: int = _mix_u64(base_seed ^ (idx * 2654435761) ^ def_id.hash())
		scored.append({"id": def_id, "score": h})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := int(a["score"])
		var sb := int(b["score"])
		if sa != sb:
			return sa < sb
		return String(a["id"]) < String(b["id"])
	)
	var out: Array[String] = []
	var lim := mini(pick_count, scored.size())
	for i in range(lim):
		out.append(String(scored[i]["id"]))
	return out


func get_daily_rotation_ids(day_serial: int, world_seed: int = 1001, count_override: int = -1) -> Array[String]:
	var want_count := daily_rotation_count if count_override <= 0 else count_override
	return _deterministic_rotation_slice(rotation_ids, day_serial, world_seed, want_count)


func get_daily_stock(day_serial: int, season: String, world_seed: int = 1001, count_override: int = -1) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for eid in essential_ids:
		if not seen.has(eid) and definitions.has(eid):
			seen[eid] = true
			out.append((definitions[eid] as Dictionary).duplicate(true))
	for rid in get_daily_rotation_ids(day_serial, world_seed, count_override):
		if not seen.has(rid) and definitions.has(rid):
			seen[rid] = true
			out.append((definitions[rid] as Dictionary).duplicate(true))
	var sn := season.strip_edges().to_lower()
	if seasonal_ids_by_season.has(sn):
		for sid_v in (seasonal_ids_by_season[sn] as Array):
			var sid := String(sid_v)
			if not seen.has(sid) and definitions.has(sid):
				seen[sid] = true
				out.append((definitions[sid] as Dictionary).duplicate(true))
	return out


func is_in_daily_stock(def_id: String, day_serial: int, season: String, world_seed: int = 1001) -> bool:
	var key := def_id.strip_edges()
	if key.is_empty() or not definitions.has(key):
		return false
	for entry in get_daily_stock(day_serial, season, world_seed):
		if String(entry.get("definition_id", "")) == key:
			return true
	return false


static func is_reorder_eligible_item(item_or_def: Dictionary) -> bool:
	if item_or_def.is_empty():
		return false
	if item_or_def.has("reorderable") and not bool(item_or_def.get("reorderable", false)):
		return false
	if not String(item_or_def.get("creator_id", "")).strip_edges().is_empty():
		return false
	if not String(item_or_def.get("blueprint_id", "")).strip_edges().is_empty():
		return false
	var kind := String(item_or_def.get("kind", "")).strip_edges().to_lower()
	if kind in NON_REORDERABLE_KINDS:
		return false
	var origin_v: Variant = item_or_def.get("origin", null)
	if origin_v is Dictionary:
		var okind := String((origin_v as Dictionary).get("kind", "")).strip_edges().to_lower()
		if okind in NON_REORDERABLE_ORIGIN_KINDS:
			return false
	var st_v: Variant = item_or_def.get("state", null)
	if st_v is Dictionary:
		var st: Dictionary = st_v
		if bool(st.get("handmade", false)) or bool(st.get("unique", false)) or bool(st.get("souvenir", false)):
			return false
	return true


static func _norm_buyer(buyer_id: String, item_context: Dictionary = {}) -> String:
	var b := buyer_id.strip_edges().to_lower()
	if not b.is_empty():
		return b
	var ctx_owner := String(item_context.get("owner_id", "")).strip_edges().to_lower()
	if not ctx_owner.is_empty():
		return ctx_owner
	return "player"


func unlock_reorder(definition_id: String, item_context: Dictionary = {}, buyer_id: String = "") -> Dictionary:
	var def_id := definition_id.strip_edges()
	if def_id.is_empty() or not definitions.has(def_id):
		return {"ok": false, "unlocked": false, "reason": "not_in_shop_catalog"}
	var def: Dictionary = definitions[def_id]
	if not bool(def.get("reorderable", false)) or not is_reorder_eligible_item(def):
		return {"ok": false, "unlocked": false, "reason": "not_reorderable"}
	if not item_context.is_empty() and not is_reorder_eligible_item(item_context):
		return {"ok": false, "unlocked": false, "reason": "not_reorderable"}
	var bkey := _norm_buyer(buyer_id, item_context)
	if not unlocked_reorder_by_buyer.has(bkey):
		unlocked_reorder_by_buyer[bkey] = {}
	var buyer_map: Dictionary = unlocked_reorder_by_buyer[bkey]
	var newly_unlocked := not buyer_map.has(def_id)
	buyer_map[def_id] = true
	return {
		"ok": true,
		"unlocked": true,
		"newly_unlocked": newly_unlocked,
		"buyer_id": bkey,
		"definition_id": def_id,
		"reason": "",
	}


func is_reorder_unlocked(definition_id: String, buyer_id: String = "player") -> bool:
	var key := definition_id.strip_edges()
	if not definitions.has(key):
		return false
	var bkey := _norm_buyer(buyer_id)
	if not unlocked_reorder_by_buyer.has(bkey):
		return false
	return (unlocked_reorder_by_buyer[bkey] as Dictionary).has(key)


func get_reorder_catalog(buyer_id: String = "player") -> Array[Dictionary]:
	var bkey := _norm_buyer(buyer_id)
	if not unlocked_reorder_by_buyer.has(bkey):
		return []
	var buyer_map: Dictionary = unlocked_reorder_by_buyer[bkey]
	var keys: Array = buyer_map.keys()
	keys.sort()
	var out: Array[Dictionary] = []
	for k in keys:
		var def_id := String(k)
		if definitions.has(def_id):
			out.append((definitions[def_id] as Dictionary).duplicate(true))
	return out


func rename_buyer(old_id: String, new_id: String) -> void:
	var old_l := old_id.strip_edges().to_lower()
	var new_l := new_id.strip_edges().to_lower()
	if old_l.is_empty() or new_l.is_empty() or old_l == new_l:
		return
	if not unlocked_reorder_by_buyer.has(old_l):
		return
	var src: Dictionary = unlocked_reorder_by_buyer[old_l]
	if not unlocked_reorder_by_buyer.has(new_l):
		unlocked_reorder_by_buyer[new_l] = {}
	var dst: Dictionary = unlocked_reorder_by_buyer[new_l]
	for k in src.keys():
		dst[String(k)] = true
	unlocked_reorder_by_buyer.erase(old_l)


func export_state() -> Dictionary:
	var by_buyer: Dictionary = {}
	var bkeys: Array = unlocked_reorder_by_buyer.keys()
	bkeys.sort()
	for bk in bkeys:
		var b_str := String(bk)
		var b_map: Dictionary = unlocked_reorder_by_buyer[b_str]
		var ids: Array = b_map.keys()
		ids.sort()
		by_buyer[b_str] = ids
	return {
		"unlocked_reorder_by_buyer": by_buyer,
	}


func import_state(raw: Dictionary) -> void:
	unlocked_reorder_by_buyer.clear()
	if raw.is_empty():
		return
	var raw_by_buyer: Variant = raw.get("unlocked_reorder_by_buyer", null)
	if raw_by_buyer is Dictionary:
		for bk in (raw_by_buyer as Dictionary).keys():
			var b_str := String(bk).strip_edges().to_lower()
			if b_str.is_empty():
				continue
			var list_v: Variant = (raw_by_buyer as Dictionary)[bk]
			if not (list_v is Array):
				continue
			var dst_map: Dictionary = {}
			for id_v in (list_v as Array):
				var def_id := String(id_v).strip_edges()
				if definitions.has(def_id) and bool((definitions[def_id] as Dictionary).get("reorderable", false)):
					dst_map[def_id] = true
			if not dst_map.is_empty():
				unlocked_reorder_by_buyer[b_str] = dst_map
		return
	# Backward compatibility for v1 global unlocked_reorder_ids -> assign to "player"
	var raw_ids: Variant = raw.get("unlocked_reorder_ids", [])
	if raw_ids is Array:
		var p_map: Dictionary = {}
		for id_v2 in (raw_ids as Array):
			var def_id2 := String(id_v2).strip_edges()
			if definitions.has(def_id2) and bool((definitions[def_id2] as Dictionary).get("reorderable", false)):
				p_map[def_id2] = true
		if not p_map.is_empty():
			unlocked_reorder_by_buyer["player"] = p_map
