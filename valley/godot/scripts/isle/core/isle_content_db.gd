extends RefCounted
class_name IsleContentDB
## Authoritative read-only content catalog for MaiValley ACNH Isle mode.
## Loads localization_zh.json, items_core.json, and nook_miles.json once.

const PATH_L10N := "res://assets/isle_data/localization_zh.json"
const PATH_ITEMS := "res://assets/isle_data/items_core.json"
const PATH_MILES := "res://assets/isle_data/nook_miles.json"

var l10n: Dictionary = {}
var npcs: Dictionary = {}
var items: Dictionary = {}
var milestones: Array = []
var milestones_by_id: Dictionary = {}
var miles_plus_pool: Array = []
var loaded: bool = false


func load_all() -> bool:
	if loaded:
		return true
	l10n = _load_json(PATH_L10N)
	var items_doc := _load_json(PATH_ITEMS)
	var miles_doc := _load_json(PATH_MILES)
	npcs = l10n.get("npcs", {}) as Dictionary
	items = items_doc.get("items", {}) as Dictionary
	milestones = miles_doc.get("milestones", []) as Array
	milestones_by_id.clear()
	for m in milestones:
		if m is Dictionary:
			var mid := String((m as Dictionary).get("id", ""))
			if mid != "":
				milestones_by_id[mid] = m
	miles_plus_pool = miles_doc.get("miles_plus_pool", []) as Array
	loaded = not items.is_empty() and not npcs.is_empty()
	return loaded


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


func has_item(item_id: String) -> bool:
	return items.has(item_id)


func get_item(item_id: String) -> Dictionary:
	return items.get(item_id, {}) as Dictionary


func get_item_name(item_id: String) -> String:
	var def := get_item(item_id)
	return String(def.get("name", item_id))


func get_stack_limit(item_id: String) -> int:
	var def := get_item(item_id)
	return maxi(1, int(def.get("stack_limit", 1)))


func get_durability_max(item_id: String) -> int:
	var def := get_item(item_id)
	return maxi(0, int(def.get("durability_max", 0)))


func get_sell_price(item_id: String, native_fruit: String = "fruit_apple") -> int:
	var def := get_item(item_id)
	if def.is_empty():
		return 0
	var base := int(def.get("sell_price", 0))
	if String(def.get("category", "")) == "fruit":
		var tags: Array = def.get("tags", []) as Array
		if tags.has("native_candidate"):
			return 100 if item_id == native_fruit else 500
	return base


func get_edible_stamina(item_id: String) -> int:
	var def := get_item(item_id)
	return maxi(0, int(def.get("edible_stamina", 0)))


func get_item_category(item_id: String) -> String:
	var def := get_item(item_id)
	return String(def.get("category", "misc"))


func item_has_tag(item_id: String, tag: String) -> bool:
	var def := get_item(item_id)
	var tags: Array = def.get("tags", []) as Array
	return tags.has(tag)


func get_npc(npc_id: String) -> Dictionary:
	return npcs.get(npc_id, {}) as Dictionary


func get_npc_name(npc_id: String) -> String:
	var d := get_npc(npc_id)
	return String(d.get("name", npc_id))


func get_player_presets() -> Array:
	return l10n.get("player_presets", []) as Array


func get_island_layouts() -> Array:
	return l10n.get("island_layouts", []) as Array


func get_milestone(mid: String) -> Dictionary:
	return milestones_by_id.get(mid, {}) as Dictionary


func get_season_zh(season_id: String) -> String:
	var m := l10n.get("seasons_zh", {}) as Dictionary
	return String(m.get(season_id, "夏"))


func get_weekday_zh(weekday_idx: int) -> String:
	var arr := l10n.get("weekdays_zh", ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]) as Array
	if arr.is_empty():
		return ""
	return String(arr[posmod(weekday_idx, arr.size())])


func get_furniture_drop_pool() -> Array[String]:
	var out: Array[String] = []
	for k in items.keys():
		var d: Dictionary = items[k] as Dictionary
		if String(d.get("category", "")) == "furniture":
			out.append(String(k))
	out.sort()
	return out


func get_shell_pool() -> Array[String]:
	var out: Array[String] = []
	for k in items.keys():
		var d: Dictionary = items[k] as Dictionary
		if String(d.get("category", "")) == "shell":
			out.append(String(k))
	out.sort()
	return out


func get_native_fruit_candidates() -> Array[String]:
	var out: Array[String] = []
	for k in items.keys():
		if item_has_tag(String(k), "native_candidate"):
			out.append(String(k))
	out.sort()
	return out
