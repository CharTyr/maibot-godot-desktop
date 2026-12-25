extends RefCounted
## 物品 ID 独立于界面顺序。空槽使用日常打底装，物品的染色和笔迹随物品保留。
## 存档中 appearance 只有角色本体，wardrobe 保存装备栏与每件物品的定制内容。
const Ink = preload("res://scripts/valley_character_ink.gd")
const SLOTS := {
	"outfit": [
		"coat_post", "coat_check", "coat_school", "dress_whale", "",
		"wetsuit_stripe", "wetsuit_leaf", "canvas_tee", "canvas_dress", "canvas_coat",
		"dress_starcat", "dress_scholar", "dress_dragon", "dress_lady", "dress_maid",
		"tee_stripe", "hoodie_casual", "vest_shirt", "dress_sundress",
		"coat_clover", "dress_whale_maid", "coat_asya", "coat_marina",
		"top_long_tee", "top_sailor", "top_puff_blouse", "top_trench", "top_halter", "dress_silver_rose",
		"top_poncho", "dress_overalls", "top_scarf_knit", "top_haori", "top_apron_shirt",
		"top_cropped_jacket", "top_off_shoulder", "top_asymmetric",
	],
	"bottom": [
		"", "skirt_pleated", "pants_short", "pants_long",
		"skirt_midi", "skirt_cake", "pants_wide", "skirt_floor", "skirt_whale_maid", "skirt_silver_rose",
		"skirt_starcat", "skirt_scholar", "skirt_dragon", "skirt_lady", "skirt_maid",
		"pants_cargo", "pants_flare", "pants_pumpkin", "pants_skort", "skirt_mermaid", "skirt_highlow",
	],
	"shoes": [
		"", "shoes_canvas", "shoes_maryjane", "shoes_rain", "shoes_sandals", "shoes_barefoot",
		"shoes_mid_boots", "shoes_knee_socks", "shoes_starcat", "shoes_lace_boots", "shoes_heels", "shoes_whale_maid", "shoes_silver_rose",
		"shoes_geta", "shoes_snow_boots", "shoes_slippers", "shoes_lace_sandals",
	],
	"hat": [
		"", "beret_clover", "band_lace", "bopper_star", "bopper_heart",
		"nye_silk_top", "lion_dance_hood", "canvas_cap",
		"hat_starcat", "hat_sunflower_bow", "hat_dragon_horns", "hat_lady_bonnet", "hat_maid_mask",
		"cap_casual", "hat_straw", "hat_whale_maid",
		"hat_cat_basic", "hat_beanie", "hat_wizard", "hat_silver_rose",
		"hat_bucket", "hat_headphones", "hat_aviator", "hat_bunny_floppy", "hat_bamboo_cone", "hat_crown",
	],
	"glasses": ["", "glasses_round", "glasses_sunglasses", "glasses_half_rim", "glasses_monocle"],
	"clip": ["", "pin_daisy", "pin_bow", "pin_leaf", "pin_star", "pin_clover"],
	"back": [
		"", "back_cat_tail", "back_dragon_wings", "back_dragon_set",
		"back_wolf_tail", "back_bow", "back_cape", "back_backpack", "back_whale_tail",
		"back_satchel", "back_butterfly_wings", "back_windup_key", "back_guitar", "back_bunny_tail",
	],
}
const STARTER_IDS := {
	"outfit": [
		"", "tee_stripe", "hoodie_casual", "vest_shirt", "dress_sundress", "coat_post", "coat_school",
		"top_long_tee", "top_sailor", "top_puff_blouse", "top_trench", "top_halter",
		"top_poncho", "dress_overalls", "top_scarf_knit", "top_apron_shirt", "top_cropped_jacket",
	],
	"bottom": [
		"", "skirt_pleated", "pants_short", "pants_long", "skirt_midi", "skirt_cake", "pants_wide", "skirt_floor",
		"pants_cargo", "pants_flare", "pants_pumpkin",
	],
	"shoes": [
		"", "shoes_canvas", "shoes_sandals", "shoes_barefoot", "shoes_mid_boots", "shoes_knee_socks",
		"shoes_snow_boots", "shoes_slippers",
	],
	"hat": [
		"", "beret_clover", "band_lace", "cap_casual", "hat_straw", "hat_beanie",
		"hat_bucket", "hat_headphones",
	],
	"glasses": ["", "glasses_round", "glasses_sunglasses", "glasses_half_rim"],
	"clip": ["", "pin_daisy", "pin_bow", "pin_leaf"],
	"back": ["", "back_bow", "back_cape", "back_backpack", "back_satchel", "back_bunny_tail"],
}
const DYES := {
	"outfit": ["fabric", "trim"], "bottom": ["bottom_color"], "shoes": ["boots"],
	"hat": ["hat_color"], "glasses": [], "clip": ["clip_color"], "back": [],
}
const BASE := "base_daily"
const BASE_SHOES := "shoes_boots"


static func is_starter_item(slot: String, id: String) -> bool:
	if not STARTER_IDS.has(slot):
		return true
	var norm_id := "" if ((slot == "outfit" and id == BASE) or (slot == "shoes" and id == BASE_SHOES)) else id
	return (STARTER_IDS[slot] as Array).has(norm_id)


static func item(recipe: Dictionary, slot: String) -> String:
	var idx: int = clampi(int(recipe.get(slot, 0)), 0, SLOTS[slot].size() - 1)
	var id: String = SLOTS[slot][idx]
	if id.is_empty():
		if slot == "outfit":
			return BASE
		if slot == "shoes":
			return BASE_SHOES
	return id


static func _store_colors(draft: Dictionary, slot: String, styles: Dictionary) -> void:
	var id := item(draft, slot)
	if id.is_empty():
		return
	var style: Dictionary = styles.get(id, {})
	for key in DYES[slot]:
		if draft[key]:
			style[key] = draft[key]
		else:
			style.erase(key)
	if not style.is_empty():
		styles[id] = style
	else:
		styles.erase(id)


static func _load_colors(draft: Dictionary, slot: String) -> void:
	var id := item(draft, slot)
	var style: Dictionary = draft.styles.get(id, {})
	for key in DYES[slot]:
		draft[key] = style.get(key, 0)
		style.erase(key)
	if style.is_empty():
		draft.styles.erase(id)


static func equip(recipe: Dictionary, slot: String, id: String) -> Dictionary:
	if not SLOTS.has(slot) or not id in SLOTS[slot]:
		return {}
	var draft := recipe.duplicate(true)
	_store_colors(draft, slot, draft.styles)
	draft[slot] = SLOTS[slot].find(id)
	_load_colors(draft, slot)
	return draft


static func split(recipe: Dictionary) -> Dictionary:
	var body := recipe.duplicate(true)
	var styles: Dictionary = body.styles
	body.erase("styles")
	var equipped := {}
	for slot in SLOTS:
		var id: String = SLOTS[slot][recipe[slot]]
		if not id.is_empty():
			equipped[slot] = id
		_store_colors(recipe, slot, styles)
		body.erase(slot)
		for key in DYES[slot]:
			body.erase(key)
	return {"appearance": body, "wardrobe": {"version": 1, "equipped": equipped, "styles": styles}}


static func join(spec: Dictionary) -> Dictionary:
	var body: Variant = spec.get("appearance")
	var wardrobe: Variant = spec.get("wardrobe", {"version": 1, "equipped": {}, "styles": {}})
	if not body is Dictionary or not wardrobe is Dictionary or not wardrobe.get("version") in [1, 1.0]:
		return {}
	if not wardrobe.get("equipped") is Dictionary or not wardrobe.get("styles") is Dictionary:
		return {}
	for slot in wardrobe.equipped:
		if not SLOTS.has(slot):
			return {}
	var draft: Dictionary = body.duplicate(true)
	draft["styles"] = wardrobe.styles.duplicate(true)
	for slot in SLOTS:
		var id: Variant = wardrobe.equipped.get(slot, "")
		if not id is String or not id in SLOTS[slot]:
			return {}
		draft[slot] = SLOTS[slot].find(id)
		if not draft.styles.get(item(draft, slot), {}) is Dictionary:
			return {}
		_load_colors(draft, slot)
	return draft


static func normalize_styles(styles: Variant, poses: Array, dye_count: int) -> bool:
	if not styles is Dictionary:
		return false
	var keys: Array = (styles as Dictionary).keys()
	var pending_legacy_boots: Variant = null
	for id in keys:
		if not id is String or id.is_empty() or not styles[id] is Dictionary:
			return false
		var owner := "outfit" if id == BASE else ("shoes" if id == BASE_SHOES else "")
		for slot in SLOTS:
			if id in SLOTS[slot]:
				owner = slot
		if owner.is_empty():
			return false
		var entry: Dictionary = styles[id] as Dictionary
		var legacy_boots: Variant = null
		for key in entry.keys():
			if not (key is String):
				return false
			var value: Variant = entry[key]
			if key == "pixels":
				if not Ink.valid(value, poses):
					return false
			elif key == "targets":
				var pixels: Variant = entry.get("pixels", {})
				if not Ink.valid(pixels, poses) or not Ink.valid_targets(value, pixels, false):
					return false
			elif key == "swaps":
				if not Ink.valid_swaps(value):
					return false
				var swaps := {}
				for color in value:
					swaps[color.to_lower()] = value[color].to_lower()
				entry[key] = swaps
			elif key == "ugc":
				if not _valid_ugc_payload(value):
					return false
				entry[key] = {
					"kind": String((value as Dictionary)["kind"]),
					"px": String((value as Dictionary)["px"]).to_lower(),
				}
			elif key == "boots" and owner == "outfit":
				# 兼容旧版将鞋色存在上衣样式里的造型码，自动无损迁移到默认短靴样式
				if Ink.is_rgb(value):
					legacy_boots = String(value).to_lower()
				elif typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) >= 0.0 and float(value) < float(dye_count) and float(int(value)) == float(value):
					legacy_boots = int(value)
				else:
					return false
				entry.erase(key)
			elif key not in DYES[owner]:
				return false
			elif Ink.is_rgb(value):
				entry[key] = String(value).to_lower()
			elif typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) >= 0.0 and float(value) < float(dye_count) and float(int(value)) == float(value):
				entry[key] = int(value)
			else:
				return false
		if legacy_boots != null and pending_legacy_boots == null:
			pending_legacy_boots = legacy_boots
	if pending_legacy_boots != null:
		var raw_sh: Variant = styles.get(BASE_SHOES, null)
		if raw_sh != null and not (raw_sh is Dictionary):
			return false
		var sh_st: Dictionary = (raw_sh as Dictionary) if raw_sh is Dictionary else {}
		if not sh_st.has("boots"):
			sh_st["boots"] = pending_legacy_boots
			styles[BASE_SHOES] = sh_st
	return true


static func _worn(recipe: Dictionary) -> Array:
	var worn := []
	for slot in SLOTS:
		worn.append(item(recipe, slot))
	return worn


static func share(recipe: Dictionary, body_only: bool) -> Dictionary:
	var spec := split(recipe)
	if body_only:
		spec.erase("wardrobe")
		return spec
	var styles: Dictionary = spec.wardrobe.styles
	var worn := _worn(recipe)
	for id in styles.keys():
		if id not in worn:
			styles.erase(id)
	return spec


static func try_on(current: Dictionary, imported: Dictionary, body_only: bool) -> Dictionary:
	var local := split(current)
	var look := share(imported, body_only)
	if body_only:
		look.wardrobe = local.wardrobe
	else:
		var worn := _worn(imported)
		for id in local.wardrobe.styles:
			if id not in worn:
				look.wardrobe.styles[id] = local.wardrobe.styles[id]
	return join(look)


static func _valid_ugc_payload(value: Variant) -> bool:
	if not (value is Dictionary):
		return false
	var d := value as Dictionary
	var kind := String(d.get("kind", ""))
	if kind != "s16" and kind != "p32":
		return false
	var px_raw: Variant = d.get("px", "")
	if not (px_raw is String):
		return false
	var px := String(px_raw).to_lower()
	var need := 1024 if kind == "p32" else 256
	if px.length() != need:
		return false
	for i in range(need):
		var code := px.unicode_at(i)
		var is_digit := code >= 48 and code <= 57
		var is_hex := code >= 97 and code <= 102
		if not is_digit and not is_hex:
			return false
	return true
