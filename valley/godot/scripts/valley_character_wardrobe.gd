extends RefCounted
## 物品 ID 独立于界面顺序。空槽使用日常打底装，物品的染色和笔迹随物品保留。
## 存档中 appearance 只有角色本体，wardrobe 保存装备栏与每件物品的定制内容。
const Ink = preload("res://scripts/valley_character_ink.gd")
const SLOTS := {
	"outfit": ["coat_post", "coat_check", "coat_school", "dress_whale", "", "wetsuit_stripe", "wetsuit_leaf", "canvas_tee", "canvas_dress"],
	"bottom": ["", "skirt_pleated", "pants_short", "pants_long"],
	"hat": ["", "beret_clover", "band_lace", "bopper_star", "bopper_heart", "nye_silk_top", "lion_dance_hood"],
	"glasses": ["", "glasses_round"],
	"clip": ["", "pin_daisy", "pin_bow", "pin_leaf", "pin_star"],
}
const DYES := {
	"outfit": ["fabric", "trim", "boots"], "bottom": ["bottom_color"],
	"hat": ["hat_color"], "glasses": [], "clip": ["clip_color"],
}
const BASE := "base_daily"


static func item(recipe: Dictionary, slot: String) -> String:
	var id: String = SLOTS[slot][recipe[slot]]
	return BASE if slot == "outfit" and id.is_empty() else id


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
	for id in styles:
		if not id is String or id.is_empty() or not styles[id] is Dictionary:
			return false
		var owner := "outfit" if id == BASE else ""
		for slot in SLOTS:
			if id in SLOTS[slot]:
				owner = slot
		if owner.is_empty():
			return false
		for key in styles[id]:
			var value: Variant = styles[id][key]
			if key == "pixels":
				if not Ink.valid(value, poses):
					return false
			elif key == "targets":
				var pixels: Variant = styles[id].get("pixels", {})
				if not Ink.valid(pixels, poses) or not Ink.valid_targets(value, pixels, false):
					return false
			elif key == "swaps":
				if not Ink.valid_swaps(value):
					return false
				var swaps := {}
				for color in value:
					swaps[color.to_lower()] = value[color].to_lower()
				styles[id][key] = swaps
			elif key not in DYES[owner]:
				return false
			elif Ink.is_rgb(value):
				styles[id][key] = value.to_lower()
			elif (value is int or value is float) and is_finite(value) and value >= 0 and value < dye_count and int(value) == value:
				styles[id][key] = int(value)
			else:
				return false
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
