extends RefCounted
class_name IsleProceduralCooking
## Lightweight Composable & Procedural Culinary Engine for MaiValley:
##   - Zero hardcoded recipe lock: 5 cooking methods x 4 vessel glazes x 1..4 culinary ingredients
##     always synthesize a valid, appetizing dish with deterministic Recipe DNA (`variant` <= 128 chars).
##   - Deterministic emergent properties (zero arbitrary stat forging, zero 0G gift laundering):
##       * Shelf stability emerges naturally (fruit + sugar + brew -> sealed jam jar;
##         starch + sugar + dry nut/coconut/floral + bake -> crisp cookies).
##       * Weather & flavor buffs emerge from method + ingredient chemistry (`rainy_cozy`, `breezy_pace`, `hearty_vigor`).
##       * Portions (2..4 servings) and sell price emerge pure-functionally from ingredient richness & base value.
##   - Visual-only canonical `variant` DNA (`pc1|<method>|<glaze>|<seed>|<id>:<qty>,...`) allows
##     IsleItemModelForge, IsleItemThumbBaker (LRU cached), and IsleHomeSnapshot multiplayer visits
##     to reconstruct identical 3D plated dishes and 32x32 pixel icons with zero external blobs.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

const CUSTOM_DISH_ITEM_ID := "dish_custom"
const DNA_PREFIX := "pc1"
const MAX_DISTINCT_INGREDIENTS: int = 4
const MAX_UNITS_PER_INGREDIENT: int = 5
const MAX_TOTAL_UNITS: int = 12
const MAX_DISH_NAME_LEN: int = 16
const MAX_DISH_NOTE_LEN: int = 32
const MAX_PLATING_SEEDS: int = 4

const METHOD_STEW := "stew"
const METHOD_SEAR := "sear"
const METHOD_BAKE := "bake"
const METHOD_CHILL := "chill"
const METHOD_BREW := "brew"

const VALID_METHODS: Array[String] = [
	METHOD_STEW,
	METHOD_SEAR,
	METHOD_BAKE,
	METHOD_CHILL,
	METHOD_BREW,
]

const METHODS: Array[Dictionary] = [
	{"id": METHOD_STEW, "label": "炖煮", "icon": "cooking_pot", "noun": "浓煲"},
	{"id": METHOD_SEAR, "label": "煎烤", "icon": "cooking_pot", "noun": "煎盘"},
	{"id": METHOD_BAKE, "label": "烘焙", "icon": "cooking_pot", "noun": "烤派"},
	{"id": METHOD_CHILL, "label": "凉拌", "icon": "cup", "noun": "冷钵"},
	{"id": METHOD_BREW, "label": "冲泡", "icon": "tea", "noun": "暖茶"},
]

const GLAZE_CREAM := "cream"
const GLAZE_TERRA := "terra"
const GLAZE_CELADON := "celadon"
const GLAZE_IRON := "iron"

const VALID_GLAZES: Array[String] = [
	GLAZE_CREAM,
	GLAZE_TERRA,
	GLAZE_CELADON,
	GLAZE_IRON,
]

const GLAZES: Array[Dictionary] = [
	{"id": GLAZE_CREAM, "label": "奶白瓷", "vessel_hex": "#FAF6EE", "rim_hex": "#E8C058", "tray_hex": "#C4925E"},
	{"id": GLAZE_TERRA, "label": "赤陶釉", "vessel_hex": "#C26A4A", "rim_hex": "#964E38", "tray_hex": "#9C6B42"},
	{"id": GLAZE_CELADON, "label": "青瓷绿", "vessel_hex": "#7BA89A", "rim_hex": "#5B887C", "tray_hex": "#B88454"},
	{"id": GLAZE_IRON, "label": "铸铁黑", "vessel_hex": "#424652", "rim_hex": "#EAC465", "tray_hex": "#7A5236"},
]

const NON_EDIBLE_SEA_IDS := {
	"sea_starfish": true,
	"sea_anemone": true,
	"sea_sand_dollar_live": true,
	"sea_horseshoe_crab": true,
	"sea_giant_isopod": true,
	"sea_moon_jellyfish": true,
	"sea_spotted_garden_eel": true,
	"sea_chambered_nautilus": true,
}

const NON_CULINARY_FORAGE_IDS := {
	"forage_pinecone": true,
	"forage_river_pebble": true,
	"forage_driftwood": true,
}

const SHORT_STEM_OVERRIDES := {
	"food_flour": "麦香",
	"food_sugar": "蜜糖",
	"food_brown_sugar": "红糖",
	"ing_fresh_fish_fillet": "鲜鱼",
	"ing_fresh_seafood_meat": "海鲜",
	"crop_wheat": "金麦",
	"crop_tomato": "番茄",
	"crop_potato": "土豆",
	"crop_carrot": "胡萝卜",
	"crop_sugarcane": "甘蔗",
	"crop_pumpkin_orange": "南瓜",
	"crop_pumpkin_yellow": "金南瓜",
	"crop_pumpkin_white": "白南瓜",
	"crop_pumpkin_green": "翠南瓜",
	"fruit_apple": "苹果",
	"fruit_pear": "香梨",
	"fruit_peach": "蜜桃",
	"fruit_cherry": "樱桃",
	"fruit_orange": "甜橙",
	"fruit_coconut": "椰香",
	"forage_pine_mushroom": "松茸",
	"forage_chanterelle": "鸡油菌",
	"forage_moss_cap": "伞菇",
	"forage_wild_berry": "野莓",
	"forage_acorn": "橡果",
	"manila_clam": "蛤蜊",
	"sea_wakame_kelp": "昆布",
	"sea_sea_grapes": "海葡萄",
	"sea_grapes": "海葡萄",
	"sea_scallop": "扇贝",
	"sea_tiger_prawn": "虎虾",
	"fish_lake_trout": "湖鳟",
	"fish_lotus_carp": "莲鲤",
	"weed_clump": "草本",
}


static func sanitize_text(raw: String, max_len: int) -> String:
	var s := raw.strip_edges()
	var out := ""
	for i in range(s.length()):
		var code := s.unicode_at(i)
		if code < 32 or code == 127:
			continue
		if (code >= 0x202A and code <= 0x202E) or (code >= 0x2066 and code <= 0x2069):
			continue
		var ch := s.substr(i, 1)
		if ch == "|" or ch == "\n" or ch == "\r" or ch == "\t":
			continue
		out += ch
		if out.length() >= max_len:
			break
	return out.strip_edges()


static func get_glaze_def(glaze_id: String) -> Dictionary:
	var clean := glaze_id.strip_edges().to_lower()
	for gd in GLAZES:
		if String(gd["id"]) == clean:
			return gd
	return GLAZES[0]


static func get_method_def(method_id: String) -> Dictionary:
	var clean := method_id.strip_edges().to_lower()
	for md in METHODS:
		if String(md["id"]) == clean:
			return md
	return METHODS[0]


static func is_procedural_dish(item_id: String, variant: String = "", meta: Dictionary = {}) -> bool:
	if item_id == CUSTOM_DISH_ITEM_ID:
		return true
	if variant.begins_with(DNA_PREFIX + "|"):
		return true
	return meta.has("cook_dna")


static func is_culinary_ingredient(item_id: String, db: IsleContentDBScript = null) -> bool:
	if item_id.is_empty() or item_id == CUSTOM_DISH_ITEM_ID or item_id == "spoiled_food":
		return false
	if item_id.begins_with("dish_") or item_id.begins_with("cafe_"):
		return false
	if item_id.begins_with("start_") or item_id.begins_with("seed_") or item_id.begins_with("sapling_"):
		return false
	if NON_EDIBLE_SEA_IDS.has(item_id) or NON_CULINARY_FORAGE_IDS.has(item_id):
		return false
	if item_id == "flower_lily_of_valley":
		return false
	if db != null:
		if not db.has_item(item_id):
			return false
		if db.is_key_item(item_id):
			return false
		if db.item_has_tag(item_id, "unsellable") or db.item_has_tag(item_id, "no_sell") or db.item_has_tag(item_id, "keepsake") or db.item_has_tag(item_id, "ugc"):
			return false
	if item_id in [
		"food_flour", "food_sugar", "food_brown_sugar",
		"ing_fresh_fish_fillet", "ing_fresh_seafood_meat",
		"manila_clam", "weed_clump", "sea_grapes",
	]:
		return true
	if item_id.begins_with("crop_") or item_id.begins_with("fruit_") or item_id.begins_with("flower_"):
		return true
	if item_id.begins_with("forage_"):
		return not NON_CULINARY_FORAGE_IDS.has(item_id)
	if db != null:
		var cat := db.get_item_category(item_id)
		if cat in ["crop", "fruit", "fish", "flower"]:
			return true
		if cat == "sea":
			return not NON_EDIBLE_SEA_IDS.has(item_id)
		if db.item_has_tag(item_id, "cook_ingredient") or db.item_has_tag(item_id, "food_prep"):
			return true
	else:
		if item_id.begins_with("fish_"):
			return true
		if item_id.begins_with("sea_"):
			return not NON_EDIBLE_SEA_IDS.has(item_id)
	return false


static func classify_ingredient(item_id: String, db: IsleContentDBScript = null) -> Dictionary:
	## Maps any valid ingredient to its culinary role, warm M1-safe base/motif palette, 3D motif & short stem.
	var role := "veggie"
	var base_hex := "#E6B86A"
	var motif_hex := "#E68E3C"
	var accent_hex := "#5CA654"
	var motif := "veggie_chunk"
	var is_dry := false
	var priority := 50 # Higher = prefers to anchor the dish's main body/broth

	if item_id in ["food_flour", "crop_wheat"]:
		role = "starch"
		base_hex = "#EAB864"
		motif_hex = "#F4D488"
		accent_hex = "#D69846"
		motif = "butter_herb"
		is_dry = true
		priority = 45
	elif item_id in ["food_sugar", "food_brown_sugar", "crop_sugarcane"]:
		role = "sweetener"
		var is_brown := (item_id == "food_brown_sugar")
		base_hex = "#C87A3E" if is_brown else "#F6EAD2"
		motif_hex = "#B86830" if is_brown else "#FAF4E6"
		accent_hex = "#FCE47C"
		motif = "sugar_glaze"
		is_dry = true
		priority = 20
	elif item_id == "crop_potato":
		role = "starch"
		base_hex = "#EDDAA6"
		motif_hex = "#E2BE72"
		accent_hex = "#FCE47C"
		motif = "potato_wedge"
		priority = 62
	elif item_id.begins_with("crop_pumpkin"):
		role = "starch"
		if item_id.ends_with("_white"):
			base_hex = "#EFE6D2"
			motif_hex = "#FAF4E4"
		elif item_id.ends_with("_green"):
			base_hex = "#82A868"
			motif_hex = "#6C9656"
		elif item_id.ends_with("_yellow"):
			base_hex = "#F0BE4C"
			motif_hex = "#F6CE5E"
		else:
			base_hex = "#E88E38"
			motif_hex = "#EE9840"
		accent_hex = "#589650"
		motif = "pumpkin_dice"
		priority = 76
	elif item_id == "crop_tomato":
		role = "veggie"
		base_hex = "#D45246"
		motif_hex = "#E4584C"
		accent_hex = "#58A452"
		motif = "tomato_wedge"
		priority = 78
	elif item_id == "crop_carrot":
		role = "veggie"
		base_hex = "#EC8E3A"
		motif_hex = "#F2943C"
		accent_hex = "#5CA654"
		motif = "carrot_coin"
		priority = 70
	elif item_id == "ing_fresh_fish_fillet" or item_id.begins_with("fish_") or (db != null and db.get_item_category(item_id) == "fish"):
		role = "fish"
		base_hex = "#DFB06A"
		motif_hex = "#D88E54" if item_id == "ing_fresh_fish_fillet" else "#C27442"
		accent_hex = "#F6D458"
		motif = "fish_fillet" if item_id == "ing_fresh_fish_fillet" else "whole_fish"
		priority = 92
	elif item_id in ["sea_wakame_kelp", "sea_sea_grapes", "sea_grapes"]:
		role = "seafood"
		var is_grape := (item_id != "sea_wakame_kelp")
		base_hex = "#88C47C" if is_grape else "#DCA64C"
		motif_hex = "#66B46E" if is_grape else "#3E6A4C"
		accent_hex = "#F4C852"
		motif = "sea_grapes" if is_grape else "kelp_ribbon"
		priority = 74
	elif item_id in ["ing_fresh_seafood_meat", "manila_clam"] or item_id.begins_with("sea_") or (db != null and db.get_item_category(item_id) == "sea"):
		role = "seafood"
		var is_shell := (item_id in ["manila_clam", "sea_scallop"] or item_id.find("clam") >= 0 or item_id.find("shell") >= 0)
		base_hex = "#EFE2C8"
		motif_hex = "#8EB4C2" if is_shell else "#EB8872"
		accent_hex = "#F6D458"
		motif = "clam_shell" if is_shell else "prawn_curl"
		priority = 88
	elif item_id in ["forage_pine_mushroom", "forage_chanterelle", "forage_moss_cap"]:
		role = "mushroom"
		var is_chant := (item_id == "forage_chanterelle")
		base_hex = "#EAD8AF" if not is_chant else "#F0CF7A"
		motif_hex = "#E89E3A" if is_chant else "#8E5C3E"
		accent_hex = "#58A452"
		motif = "mushroom_cap"
		priority = 84
	elif item_id == "forage_acorn":
		role = "starch"
		base_hex = "#B67E4E"
		motif_hex = "#8E5A38"
		accent_hex = "#C89862"
		motif = "acorn_nut"
		is_dry = true
		priority = 60
	elif item_id == "forage_wild_berry" or item_id == "fruit_cherry":
		role = "fruit"
		base_hex = "#C84C68"
		motif_hex = "#B24268" if item_id == "forage_wild_berry" else "#D6444E"
		accent_hex = "#5CA654"
		motif = "berry_cluster"
		priority = 75
	elif item_id == "fruit_coconut":
		role = "fruit"
		base_hex = "#F4EFE2"
		motif_hex = "#FAF6EC"
		accent_hex = "#B87E4A"
		motif = "coconut_shard"
		is_dry = true
		priority = 68
	elif item_id.begins_with("fruit_") or (db != null and db.get_item_category(item_id) == "fruit"):
		role = "fruit"
		match item_id:
			"fruit_apple":
				base_hex = "#D4584A"
				motif_hex = "#DF5248"
			"fruit_peach":
				base_hex = "#F49EA8"
				motif_hex = "#F6A6B2"
			"fruit_orange":
				base_hex = "#EE9238"
				motif_hex = "#F49E3E"
			"fruit_pear":
				base_hex = "#B6C864"
				motif_hex = "#C2D46E"
			_:
				base_hex = "#E68A56"
				motif_hex = "#EC9460"
		accent_hex = "#5CA654"
		motif = "fruit_slice"
		priority = 72
	elif item_id.begins_with("flower_") or item_id == "weed_clump" or (db != null and db.get_item_category(item_id) == "flower"):
		role = "floral"
		is_dry = true
		priority = 64
		if item_id == "weed_clump":
			base_hex = "#8FB472"
			motif_hex = "#62A456"
			accent_hex = "#A6C882"
			motif = "herb_leaf"
			priority = 30
		else:
			motif = "flower_blossom"
			var fcol := "#E87A8A"
			if db != null and db.has_item(item_id):
				var hx := String(db.get_item(item_id).get("color", ""))
				if Color.html_is_valid(hx):
					var c_test := Color.html(hx)
					if c_test.v < 0.25:
						c_test = Color("#5C4A6E")
					fcol = "#" + c_test.to_html(false).to_upper()
			elif item_id.find("yellow") >= 0 or item_id.find("gold") >= 0:
				fcol = "#F2C854"
			elif item_id.find("white") >= 0:
				fcol = "#F4EFE4"
			elif item_id.find("blue") >= 0 or item_id.find("purple") >= 0:
				fcol = "#8E84CC"
			elif item_id.find("orange") >= 0:
				fcol = "#EE8E42"
			motif_hex = fcol
			base_hex = "#" + Color.html(fcol).lerp(Color("#F6E8CC"), 0.32).to_html(false).to_upper()
			accent_hex = "#5CA654"

	return {
		"id": item_id,
		"role": role,
		"base_hex": base_hex,
		"motif_hex": motif_hex,
		"accent_hex": accent_hex,
		"motif": motif,
		"is_dry": is_dry,
		"priority": priority,
		"stem_zh": get_ingredient_stem_zh(item_id, db),
	}


static func get_ingredient_stem_zh(item_id: String, db: IsleContentDBScript = null) -> String:
	if SHORT_STEM_OVERRIDES.has(item_id):
		return String(SHORT_STEM_OVERRIDES[item_id])
	if item_id.begins_with("flower_"):
		if item_id.find("rose") >= 0: return "玫瑰"
		if item_id.find("mum") >= 0: return "菊花"
		if item_id.find("hyacinth") >= 0: return "风信子"
		if item_id.find("tulip") >= 0: return "郁金香"
		if item_id.find("pansy") >= 0: return "三色堇"
		if item_id.find("cosmos") >= 0: return "波斯菊"
		if item_id.find("windflower") >= 0: return "银莲"
		if item_id.find("lily") >= 0: return "百合"
		return "花香"
	if db != null and db.has_item(item_id):
		var nm := db.get_item_name(item_id).strip_edges()
		for pref in ["红熟", "暖黄", "蜜脆", "青节", "金", "山林", "林间", "新鲜", "野生"]:
			if nm.begins_with(pref) and nm.length() > pref.length() + 1:
				nm = nm.substr(pref.length())
				break
		return nm.substr(0, mini(3, nm.length()))
	return "时蔬"


static func _safe_pos_qty(raw: Variant) -> int:
	if raw is int:
		var iv := int(raw)
		return mini(iv, MAX_UNITS_PER_INGREDIENT) if iv > 0 else 0
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or not is_finite(fv) or fv < 1.0:
			return 0
		return mini(int(floor(minf(fv, float(MAX_UNITS_PER_INGREDIENT)))), MAX_UNITS_PER_INGREDIENT)
	return 0


static func canonicalize_ingredients(raw_ingredients: Variant, db: IsleContentDBScript = null) -> Array[Dictionary]:
	## Normalizes Dictionary {item_id: qty} or Array [{id, qty} / item_id] into canonical ordered [{id, qty}].
	## Slot 0 is the highest-priority anchor ingredient; up to 4 distinct valid culinary ingredients.
	var tally: Dictionary = {}
	if raw_ingredients is Dictionary:
		var rd := raw_ingredients as Dictionary
		for k in rd.keys():
			var iid := String(k).strip_edges()
			var q := _safe_pos_qty(rd[k])
			if q > 0 and is_culinary_ingredient(iid, db):
				tally[iid] = mini(int(tally.get(iid, 0)) + q, MAX_UNITS_PER_INGREDIENT)
	elif raw_ingredients is Array:
		for entry in (raw_ingredients as Array):
			if entry is String:
				var sid := String(entry).strip_edges()
				if is_culinary_ingredient(sid, db):
					tally[sid] = mini(int(tally.get(sid, 0)) + 1, MAX_UNITS_PER_INGREDIENT)
			elif entry is Dictionary:
				var ed := entry as Dictionary
				var eid := String(ed.get("id", ed.get("item_id", ""))).strip_edges()
				var eq := _safe_pos_qty(ed.get("qty", 1)) if ed.has("qty") else 1
				if eq > 0 and is_culinary_ingredient(eid, db):
					tally[eid] = mini(int(tally.get(eid, 0)) + eq, MAX_UNITS_PER_INGREDIENT)
	if tally.is_empty():
		return []

	var items: Array[Dictionary] = []
	for iid_k in tally.keys():
		var iid_s := String(iid_k)
		var prof := classify_ingredient(iid_s, db)
		items.append({
			"id": iid_s,
			"qty": int(tally[iid_s]),
			"priority": int(prof["priority"]),
		})

	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := int(a["priority"]) + int(a["qty"]) * 6
		var pb := int(b["priority"]) + int(b["qty"]) * 6
		if pa != pb:
			return pa > pb
		return String(a["id"]) < String(b["id"])
	)

	var out: Array[Dictionary] = []
	var total_u := 0
	for it in items:
		if out.size() >= MAX_DISTINCT_INGREDIENTS or total_u >= MAX_TOTAL_UNITS:
			break
		var take_q := clampi(int(it["qty"]), 1, mini(MAX_UNITS_PER_INGREDIENT, MAX_TOTAL_UNITS - total_u))
		if take_q > 0:
			out.append({"id": String(it["id"]), "qty": take_q})
			total_u += take_q
	return out


static func ingredients_to_dict(ing_list: Array) -> Dictionary:
	var out: Dictionary = {}
	for entry in ing_list:
		if entry is Dictionary:
			var ed := entry as Dictionary
			var iid := String(ed.get("id", ""))
			var q := int(ed.get("qty", 0))
			if not iid.is_empty() and q > 0:
				out[iid] = q
	return out


static func encode_dna(
	method_id: String,
	glaze_id: String,
	seed_idx: int,
	raw_ingredients: Variant,
	db: IsleContentDBScript = null
) -> String:
	var m := method_id.strip_edges().to_lower()
	if not VALID_METHODS.has(m):
		m = METHOD_STEW
	var g := glaze_id.strip_edges().to_lower()
	if not VALID_GLAZES.has(g):
		g = GLAZE_CREAM
	var s := posmod(seed_idx, MAX_PLATING_SEEDS)
	var canon := canonicalize_ingredients(raw_ingredients, db)
	if canon.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for it in canon:
		parts.append("%s:%d" % [String(it["id"]), int(it["qty"])])
	return "%s|%s|%s|%d|%s" % [DNA_PREFIX, m, g, s, ",".join(parts)]


static func parse_dna(variant_str: String, db: IsleContentDBScript = null) -> Dictionary:
	var clean := variant_str.strip_edges()
	if not clean.begins_with(DNA_PREFIX + "|"):
		return {}
	var segs := clean.split("|")
	if segs.size() != 5:
		return {}
	var m := String(segs[1]).strip_edges().to_lower()
	if not VALID_METHODS.has(m):
		return {}
	var g := String(segs[2]).strip_edges().to_lower()
	if not VALID_GLAZES.has(g):
		g = GLAZE_CREAM
	var s_raw := String(segs[3]).strip_edges()
	if not s_raw.is_valid_int():
		return {}
	var s := posmod(int(s_raw), MAX_PLATING_SEEDS)
	var ing_str := String(segs[4]).strip_edges()
	if ing_str.is_empty():
		return {}
	var parsed_ing: Array[Dictionary] = []
	var seen: Dictionary = {}
	var total_u := 0
	for pair_s in ing_str.split(","):
		var kv := String(pair_s).split(":")
		if kv.size() != 2:
			return {}
		var iid := String(kv[0]).strip_edges()
		var q_str := String(kv[1]).strip_edges()
		if iid.is_empty() or seen.has(iid) or not q_str.is_valid_int():
			return {}
		if not is_culinary_ingredient(iid, db):
			return {}
		var q := int(q_str)
		if q < 1 or q > MAX_UNITS_PER_INGREDIENT:
			return {}
		if parsed_ing.size() >= MAX_DISTINCT_INGREDIENTS or total_u + q > MAX_TOTAL_UNITS:
			return {}
		seen[iid] = true
		parsed_ing.append({"id": iid, "qty": q})
		total_u += q
	if parsed_ing.is_empty():
		return {}
	return {
		"ok": true,
		"method": m,
		"glaze": g,
		"seed": s,
		"ingredients": parsed_ing,
		"ingredients_dict": ingredients_to_dict(parsed_ing),
		"total_units": total_u,
		"variant": encode_dna(m, g, s, parsed_ing, db),
	}


static func normalize_freeform_spec(spec: Dictionary, db: IsleContentDBScript = null) -> Dictionary:
	var variant_in := String(spec.get("variant", "")).strip_edges()
	var parsed := parse_dna(variant_in, db) if not variant_in.is_empty() else {}
	if parsed.is_empty():
		var m := String(spec.get("method", METHOD_STEW)).strip_edges().to_lower()
		var g := String(spec.get("glaze", GLAZE_CREAM)).strip_edges().to_lower()
		var s := int(spec.get("seed", 0))
		var raw_ing: Variant = spec.get("ingredients", [])
		var dna_s := encode_dna(m, g, s, raw_ing, db)
		if dna_s.is_empty():
			return {"ok": false, "reason": "invalid_ingredients"}
		parsed = parse_dna(dna_s, db)
		if parsed.is_empty():
			return {"ok": false, "reason": "invalid_dna"}
	var eval_d := evaluate_dna(String(parsed["variant"]), db)
	var custom_nm := sanitize_text(String(spec.get("dish_name", spec.get("name", ""))), MAX_DISH_NAME_LEN)
	var custom_note := sanitize_text(String(spec.get("dish_note", spec.get("note", ""))), MAX_DISH_NOTE_LEN)
	parsed["dish_name"] = custom_nm if not custom_nm.is_empty() else String(eval_d.get("default_name_zh", "私房料理"))
	parsed["has_custom_name"] = not custom_nm.is_empty()
	parsed["dish_note"] = custom_note
	parsed["eval"] = eval_d
	return parsed


static func evaluate_dna(
	variant_str: String,
	db: IsleContentDBScript = null,
	native_fruit: String = "fruit_apple"
) -> Dictionary:
	## Pure-function emergent synthesis of dish form, shelf-stability, stamina, portions, price, buffs & default name.
	var parsed := parse_dna(variant_str, db)
	if parsed.is_empty():
		return {
			"ok": false,
			"form_kind": "stew_pot",
			"shelf_stable": false,
			"is_hot": true,
			"default_name_zh": "私房料理",
			"edible_stamina": 5,
			"served_portions": 2,
			"sell_price": 0,
			"buff_kind": "hearty_vigor",
			"resonance_affinity": "hearty",
			"flavor_tags_zh": ["家常"],
			"profiles": [],
		}

	var m := String(parsed["method"])
	var g := String(parsed["glaze"])
	var s := int(parsed["seed"])
	var ing_list: Array = parsed["ingredients"] as Array
	var total_u := int(parsed["total_units"])
	var n_types := ing_list.size()

	var roles: Dictionary = {}
	var profiles: Array[Dictionary] = []
	var all_dry_or_sweet := true
	for entry in ing_list:
		var ed := entry as Dictionary
		var iid := String(ed["id"])
		var q := int(ed["qty"])
		var prof := classify_ingredient(iid, db)
		prof["qty"] = q
		profiles.append(prof)
		var rl := String(prof["role"])
		roles[rl] = int(roles.get(rl, 0)) + q
		if not bool(prof["is_dry"]):
			all_dry_or_sweet = false

	var has_starch := roles.has("starch")
	var has_sweet := roles.has("sweetener")
	var has_fish := roles.has("fish")
	var has_seafood := roles.has("seafood")
	var has_mushroom := roles.has("mushroom")
	var has_fruit := roles.has("fruit")
	var has_veggie := roles.has("veggie")
	var has_floral := roles.has("floral")
	var has_savory_protein := (has_fish or has_seafood or has_mushroom)

	# 1. Emergent Physical Form & Shelf Stability
	var form_kind := "stew_pot"
	var shelf_stable := false
	match m:
		METHOD_BREW:
			if has_sweet and has_fruit and not has_savory_protein and not has_veggie:
				form_kind = "jam_jar"
				shelf_stable = true
			else:
				form_kind = "teapot_set"
		METHOD_BAKE:
			var is_caramel_pancake := (n_types == 2 and profiles.size() == 2 and (String(profiles[0]["id"]) == "food_brown_sugar" or String(profiles[1]["id"]) == "food_brown_sugar") and (String(profiles[0]["id"]) in ["food_flour", "crop_wheat"] or String(profiles[1]["id"]) in ["food_flour", "crop_wheat"]))
			if is_caramel_pancake:
				form_kind = "pancake_stack"
			elif has_starch and has_sweet and all_dry_or_sweet and not has_savory_protein and not has_veggie:
				form_kind = "cookie_plate"
				shelf_stable = true
			elif has_fruit and not has_savory_protein:
				form_kind = "fruit_tart"
			else:
				form_kind = "pie_tart"
		METHOD_CHILL:
			if (has_fruit or has_sweet) and not has_savory_protein and not has_veggie:
				form_kind = "parfait_goblet"
			else:
				form_kind = "salad_bowl"
		METHOD_SEAR:
			form_kind = "sear_plate"
		_:
			form_kind = "stew_pot"

	var is_hot := (not shelf_stable) and (m in [METHOD_STEW, METHOD_SEAR, METHOD_BAKE, METHOD_BREW])

	# 2. Emergent Anchor Base Color (never muddies opposing RGBs!)
	var anchor_prof: Dictionary = profiles[0]
	for pf in profiles:
		if String(pf["role"]) != "sweetener" or profiles.size() == 1:
			anchor_prof = pf
			break
	var base_hex := String(anchor_prof.get("base_hex", "#E6B86A"))

	# 3. Emergent Buff & Weather Resonance Affinity
	var buff_kind := "hearty_vigor"
	var resonance_affinity := "hearty"
	if m in [METHOD_STEW, METHOD_BREW] and not shelf_stable:
		buff_kind = "warm_stride"
		resonance_affinity = "rainy_cozy"
	elif m == METHOD_CHILL:
		buff_kind = "sweet_cheer" if form_kind == "parfait_goblet" else "hearty_vigor"
		resonance_affinity = "breezy_pace"
	elif form_kind in ["cookie_plate", "jam_jar", "fruit_tart", "pancake_stack"]:
		buff_kind = "sweet_cheer"
		resonance_affinity = "breezy_pace" if has_fruit else "hearty"
	elif m == METHOD_SEAR and (has_fish or has_seafood):
		buff_kind = "hearty_vigor"
		resonance_affinity = "breezy_pace"
	elif form_kind == "pie_tart" and is_hot:
		buff_kind = "hearty_vigor"
		resonance_affinity = "rainy_cozy"

	# 4. Emergent Flavor Tags
	var flavor_tags: Array[String] = []
	if shelf_stable:
		flavor_tags.append("耐储")
	elif is_hot:
		flavor_tags.append("热乎")
	else:
		flavor_tags.append("冰爽")
	if has_fish or has_seafood:
		flavor_tags.append("鲜美")
	if has_mushroom:
		flavor_tags.append("菌香")
	if has_fruit or has_sweet:
		flavor_tags.append("甘甜")
	if has_floral:
		flavor_tags.append("花草")
	if has_starch and flavor_tags.size() < 3:
		flavor_tags.append("饱足")

	# 5. Emergent Stamina (4..6) & Served Portions (2..4)
	var edible_stamina := clampi(3 + n_types + (1 if total_u >= 4 else 0), 4, 6)
	var served_portions := 2
	if n_types >= 4 and total_u >= 5:
		served_portions = 4
	elif n_types >= 3 or total_u >= 4:
		served_portions = 3

	# 6. Pure-Function Emergent Valuation (rounded to 10 G, zero weed alchemy / zero buy->cook->sell arbitrage)
	var raw_val := 0
	var raw_buy_val := 0
	var all_buyable := not profiles.is_empty()
	var only_weed := not profiles.is_empty()
	for pf2 in profiles:
		var iid2 := String(pf2["id"])
		var q2 := int(pf2["qty"])
		if iid2 != "weed_clump":
			only_weed = false
		var unit_p := 0
		var buy_p := 0
		if db != null:
			unit_p = maxi(0, db.get_sell_price(iid2, native_fruit))
			buy_p = maxi(0, int(db.get_item(iid2).get("buy_price", 0)))
			if buy_p > 0:
				unit_p = mini(unit_p, buy_p)
				raw_buy_val += buy_p * q2
			else:
				all_buyable = false
		else:
			unit_p = 200
			all_buyable = false
		# Gentle diminishing marginal cap above 3,000 G on ultra-rare trophy fish
		if unit_p > 3000:
			unit_p = 3000 + int(floor(float(unit_p - 3000) * 0.5))
		raw_val += unit_p * q2
	var mult := 1.0 if only_weed else 1.75
	if not only_weed:
		if n_types == 2:
			mult = 2.00
		elif n_types == 3:
			mult = 2.15
		elif n_types >= 4:
			mult = 2.30
	var sell_price := maxi(0, int(round(float(raw_val) * mult / 10.0)) * 10)
	if all_buyable and raw_buy_val > 0 and sell_price > raw_buy_val:
		sell_price = int(floor(float(raw_buy_val) / 10.0)) * 10

	# 7. Natural Procedural Chinese Culinary Name
	var default_name := _synthesize_default_name_zh(m, form_kind, profiles)

	return {
		"ok": true,
		"method": m,
		"glaze": g,
		"seed": s,
		"form_kind": form_kind,
		"base_hex": base_hex,
		"shelf_stable": shelf_stable,
		"is_hot": is_hot,
		"default_name_zh": default_name,
		"edible_stamina": edible_stamina,
		"served_portions": served_portions,
		"sell_price": sell_price,
		"buff_kind": buff_kind,
		"resonance_affinity": resonance_affinity,
		"flavor_tags_zh": flavor_tags,
		"profiles": profiles,
		"total_units": total_u,
		"distinct_count": n_types,
	}


static func _synthesize_default_name_zh(method_id: String, form_kind: String, profiles: Array[Dictionary]) -> String:
	var stems: Array[String] = []
	for pf in profiles:
		if String(pf["role"]) == "sweetener" and profiles.size() > 1:
			continue
		if String(pf["id"]) == "food_flour" and profiles.size() > 1:
			continue
		var st := String(pf.get("stem_zh", ""))
		if not st.is_empty() and not stems.has(st):
			stems.append(st)
			if stems.size() >= 2:
				break
	if stems.is_empty() and not profiles.is_empty():
		stems.append(String(profiles[0].get("stem_zh", "家常")))

	var prefix := "".join(stems)
	if profiles.size() >= 4 and prefix.length() >= 4:
		prefix = stems[0] + "什锦"

	var suffix := "料理"
	match form_kind:
		"jam_jar":
			suffix = "果酱"
		"teapot_set":
			var has_dashi := false
			for pf_d in profiles:
				if String(pf_d["role"]) in ["fish", "seafood", "mushroom"]:
					has_dashi = true
					break
			suffix = "清汤" if has_dashi else "暖茶"
		"cookie_plate":
			suffix = "酥饼"
		"pancake_stack":
			suffix = "松饼"
		"fruit_tart":
			suffix = "果挞"
		"pie_tart":
			suffix = "烤派"
		"parfait_goblet":
			suffix = "芭菲"
		"salad_bowl":
			suffix = "冷钵"
		"sear_plate":
			var lead_role := String(profiles[0].get("role", "")) if not profiles.is_empty() else ""
			if lead_role == "fish":
				suffix = "鱼排" if String(profiles[0]["id"]) == "ing_fresh_fish_fillet" else "烤鱼"
			elif lead_role == "seafood":
				suffix = "煎鲜"
			else:
				suffix = "煎盘"
		_:
			suffix = "浓汤" if method_id == METHOD_STEW and profiles.size() <= 2 else "炖煲"

	var full := prefix + suffix
	if full.length() > MAX_DISH_NAME_LEN:
		full = full.substr(0, MAX_DISH_NAME_LEN)
	return full


static func is_variant_shelf_stable(variant_str: String, meta: Dictionary = {}, db: IsleContentDBScript = null) -> bool:
	if bool(meta.get("shelf_stable", false)):
		return true
	if not variant_str.begins_with(DNA_PREFIX + "|"):
		return false
	return bool(evaluate_dna(variant_str, db).get("shelf_stable", false))


static func resolve_slot_display_name(slot: Dictionary, db: IsleContentDBScript = null) -> String:
	if slot.is_empty():
		return ""
	var iid := String(slot.get("id", slot.get("item_id", "")))
	var var_s := String(slot.get("variant", ""))
	var md: Dictionary = (slot.get("meta", {}) as Dictionary) if (slot.get("meta") is Dictionary) else {}
	return resolve_display_name(iid, var_s, md, db)


static func resolve_display_name(
	item_id: String,
	variant_str: String = "",
	meta: Dictionary = {},
	db: IsleContentDBScript = null
) -> String:
	if not meta.is_empty():
		var custom_nm := sanitize_text(String(meta.get("dish_name", "")), MAX_DISH_NAME_LEN)
		if not custom_nm.is_empty():
			return custom_nm
	if item_id == CUSTOM_DISH_ITEM_ID or variant_str.begins_with(DNA_PREFIX + "|"):
		var use_dna := variant_str if variant_str.begins_with(DNA_PREFIX + "|") else String(meta.get("cook_dna", ""))
		if not use_dna.is_empty():
			var ev := evaluate_dna(use_dna, db)
			if bool(ev.get("ok", false)):
				return String(ev.get("default_name_zh", "私房料理"))
		return "私房料理"
	return db.get_item_name(item_id) if db != null else item_id


static func get_slot_edible_stamina(slot: Dictionary, db: IsleContentDBScript = null) -> int:
	if slot.is_empty():
		return 0
	var iid := String(slot.get("id", slot.get("item_id", "")))
	var var_s := String(slot.get("variant", ""))
	if iid == CUSTOM_DISH_ITEM_ID or var_s.begins_with(DNA_PREFIX + "|"):
		var md: Dictionary = (slot.get("meta", {}) as Dictionary) if (slot.get("meta") is Dictionary) else {}
		var use_dna := var_s if var_s.begins_with(DNA_PREFIX + "|") else String(md.get("cook_dna", ""))
		if not use_dna.is_empty():
			var ev := evaluate_dna(use_dna, db)
			if bool(ev.get("ok", false)):
				return int(ev.get("edible_stamina", 5))
		return 5
	return db.get_edible_stamina(iid) if db != null else 0


static func get_default_served_portions(item_id: String, variant_str: String = "", meta: Dictionary = {}, db: IsleContentDBScript = null) -> int:
	if item_id == CUSTOM_DISH_ITEM_ID or variant_str.begins_with(DNA_PREFIX + "|"):
		var use_dna := variant_str if variant_str.begins_with(DNA_PREFIX + "|") else String(meta.get("cook_dna", ""))
		if not use_dna.is_empty():
			var ev := evaluate_dna(use_dna, db)
			if bool(ev.get("ok", false)):
				return clampi(int(ev.get("served_portions", 2)), 2, 4)
	return 2


static func quote_procedural_unit_sell(slot: Dictionary, db: IsleContentDBScript = null, native_fruit: String = "fruit_apple") -> int:
	var var_s := String(slot.get("variant", ""))
	var md: Dictionary = (slot.get("meta", {}) as Dictionary) if (slot.get("meta") is Dictionary) else {}
	var use_dna := var_s if var_s.begins_with(DNA_PREFIX + "|") else String(md.get("cook_dna", ""))
	if use_dna.is_empty():
		return 0
	var ev := evaluate_dna(use_dna, db, native_fruit)
	if not bool(ev.get("ok", false)):
		return 0
	return maxi(0, int(ev.get("sell_price", 0)))
