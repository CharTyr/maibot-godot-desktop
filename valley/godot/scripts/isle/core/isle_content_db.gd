extends RefCounted
class_name IsleContentDB
## Authoritative read-only content catalog for MaiValley ACNH Isle mode.
## Loads localization, items_core, nook_miles, recipes_diy, critters_fish, critters_bugs, and fossils.
## Auto-registers fish, bugs, and assessed fossils into `items` so pockets, sales, museum, and 3D thumb baker
## share ONE unified authoritative ID space.

const PATH_L10N := "res://assets/isle_data/localization_zh.json"
const PATH_ITEMS := "res://assets/isle_data/items_core.json"
const PATH_MILES := "res://assets/isle_data/nook_miles.json"
const PATH_DIY := "res://assets/isle_data/recipes_diy.json"
const PATH_FISH := "res://assets/isle_data/critters_fish.json"
const PATH_BUGS := "res://assets/isle_data/critters_bugs.json"
const PATH_FOSSILS := "res://assets/isle_data/fossils.json"

var l10n: Dictionary = {}
var npcs: Dictionary = {}
var items: Dictionary = {}
var milestones: Array = []
var milestones_by_id: Dictionary = {}
var miles_plus_pool: Array = []
var recipes: Array = []
var recipes_by_id: Dictionary = {}
var fish: Array = []
var fish_by_id: Dictionary = {}
var bugs: Array = []
var bugs_by_id: Dictionary = {}
var fossils: Array = []
var fossils_by_id: Dictionary = {}
var loaded: bool = false


func load_all() -> bool:
	if loaded:
		return true
	l10n = _load_json(PATH_L10N)
	var items_doc := _load_json(PATH_ITEMS)
	var miles_doc := _load_json(PATH_MILES)
	var diy_doc := _load_json(PATH_DIY)
	var fish_doc := _load_json(PATH_FISH)
	var bugs_doc := _load_json(PATH_BUGS)
	var fossils_doc := _load_json(PATH_FOSSILS)

	npcs = l10n.get("npcs", {}) as Dictionary
	items = (items_doc.get("items", {}) as Dictionary).duplicate(true)
	milestones = miles_doc.get("milestones", []) as Array
	milestones_by_id.clear()
	for m in milestones:
		if m is Dictionary:
			var mid := String((m as Dictionary).get("id", ""))
			if mid != "":
				milestones_by_id[mid] = m
	miles_plus_pool = miles_doc.get("miles_plus_pool", []) as Array

	recipes = diy_doc.get("recipes", []) as Array
	recipes_by_id.clear()
	for r in recipes:
		if r is Dictionary:
			var rid := String((r as Dictionary).get("id", ""))
			if rid != "":
				recipes_by_id[rid] = r

	fish = fish_doc.get("fish", []) as Array
	fish_by_id.clear()
	for f in fish:
		if f is Dictionary:
			var fd := f as Dictionary
			var fid := String(fd.get("id", ""))
			if fid != "":
				fish_by_id[fid] = fd
				if not items.has(fid):
					items[fid] = {
						"name": String(fd.get("name", fid)),
						"category": "fish",
						"stack_limit": 1,
						"sell_price": int(fd.get("price", 150)),
						"buy_price": 0,
						"icon": "fish",
						"color": String(fd.get("color", "#7CA4B4")),
						"habitat": String(fd.get("habitat", "river")),
						"shadow": int(fd.get("shadow", 2)),
						"tags": ["critter", "fish", "donatable"],
					}

	bugs = bugs_doc.get("bugs", []) as Array
	bugs_by_id.clear()
	for b in bugs:
		if b is Dictionary:
			var bd := b as Dictionary
			var bid := String(bd.get("id", ""))
			if bid != "":
				bugs_by_id[bid] = bd
				if not items.has(bid):
					items[bid] = {
						"name": String(bd.get("name", bid)),
						"category": "bug",
						"stack_limit": 1,
						"sell_price": int(bd.get("price", 160)),
						"buy_price": 0,
						"icon": "butterfly",
						"color": String(bd.get("color", "#EED264")),
						"accent": String(bd.get("accent", "#422A2D")),
						"mesh_kind": String(bd.get("mesh_kind", "butterfly")),
						"habitat": String(bd.get("habitat", "flying")),
						"tags": ["critter", "bug", "donatable"],
					}

	fossils = fossils_doc.get("fossils", []) as Array
	fossils_by_id.clear()
	for fs in fossils:
		if fs is Dictionary:
			var fsd := fs as Dictionary
			var fsid := String(fsd.get("id", ""))
			if fsid != "":
				fossils_by_id[fsid] = fsd
				if not items.has(fsid):
					items[fsid] = {
						"name": String(fsd.get("name", fsid)),
						"category": "fossil",
						"stack_limit": 1,
						"sell_price": int(fsd.get("price", 1500)),
						"buy_price": 0,
						"icon": "star",
						"color": "#DFCBB0",
						"fossil_set": String(fsd.get("set", "standalone")),
						"blurb": String(fsd.get("blurb", "")),
						"tags": ["fossil", "assessed", "donatable"],
					}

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


func get_recipe(rid: String) -> Dictionary:
	return recipes_by_id.get(rid, {}) as Dictionary


func get_starter_recipe_ids() -> Array[String]:
	var out: Array[String] = []
	for r in recipes:
		var rd := r as Dictionary
		if bool(rd.get("starter", false)):
			out.append(String(rd.get("id", "")))
	return out


func get_fish(fid: String) -> Dictionary:
	return fish_by_id.get(fid, {}) as Dictionary


func get_bug(bid: String) -> Dictionary:
	return bugs_by_id.get(bid, {}) as Dictionary


func get_fossil(fid: String) -> Dictionary:
	return fossils_by_id.get(fid, {}) as Dictionary


static func effective_months(def: Dictionary, hemisphere: String) -> Array[int]:
	## Shifts northern-hemisphere active months by +6 mod 12 for southern hemisphere (authentic ACNH rule!).
	var raw: Array = def.get("months_n", []) as Array
	var out: Array[int] = []
	var shift := 6 if hemisphere == "south" else 0
	for mv in raw:
		var m := ((int(mv) - 1 + shift) % 12) + 1
		out.append(m)
	out.sort()
	return out


static func is_hour_in_window(hour: int, hours_pair: Array) -> bool:
	if hours_pair.size() < 2:
		return true
	var h0 := int(hours_pair[0])
	var h1 := int(hours_pair[1])
	if h0 == 0 and h1 >= 24:
		return true
	var h := posmod(hour, 24)
	if h0 < h1:
		return h >= h0 and h < h1
	# Overnight wrap (e.g. 16..9 or 19..4)
	return h >= h0 or h < h1


static func is_critter_active(def: Dictionary, hemisphere: String, month: int, hour: int, is_raining: bool = false) -> bool:
	if bool(def.get("rain_only", false)) and not is_raining:
		return false
	if bool(def.get("no_rain", false)) and is_raining:
		return false
	var ms := effective_months(def, hemisphere)
	if not ms.has(month):
		return false
	return is_hour_in_window(hour, def.get("hours", [0, 24]) as Array)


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
