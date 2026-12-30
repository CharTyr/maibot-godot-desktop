extends RefCounted
## Mai Valley Voxel Character · Bidirectional Bridge between ValleyCharacterMaker Recipes / IsleCloset and VoxelPaintBook.
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")
const PaintBook = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")

# Maker.RAMPS primary display hexes (indices 1..8) for deterministic legacy dye conversion
const MAKER_DYE_HEX: Array[String] = [
	"", "54495c", "a45b43", "f5ac5d", "d66a78", "9d79af", "678ac1", "5e9d89", "e3cfc6"
]
const MAKER_SKIN_HEX: Array[String] = [
	"ffdbc0", "ffede4", "ffd9bc", "fcc69c", "f1b178", "de945f", "bb7452", "a85e43", "88493c"
]

# Garment ID -> VoxelPatterns top index (0..36; 37 = empty)
const OUTFIT_ID_TO_TOP: Dictionary = {
	"": 19,
	"base_daily": 19,
	"coat_clover": 33,
	"coat_school": 0,
	"tee_stripe": 1,
	"canvas_tee": 30,
	"hoodie_casual": 2,
	"canvas_coat": 31,
	"coat_post": 3,
	"coat_check": 20,
	"coat_asya": 34,
	"dress_sundress": 4,
	"canvas_dress": 32,
	"dress_whale": 36,
	"dress_whale_maid": 18,
	"vest_shirt": 5,
	"top_tank": 5,
	"top_long_tee": 6,
	"top_sailor": 7,
	"top_puff_blouse": 8,
	"coat_marina": 35,
	"top_trench": 9,
	"top_halter": 10,
	"dress_starcat": 11,
	"dress_scholar": 12,
	"dress_dragon": 13,
	"dress_lady": 14,
	"dress_maid": 15,
	"wetsuit_stripe": 16,
	"wetsuit_leaf": 17,
	"dress_silver_rose": 21,
	"top_poncho": 22,
	"dress_overalls": 23,
	"top_scarf_knit": 24,
	"top_haori": 25,
	"top_apron_shirt": 26,
	"top_cropped_jacket": 27,
	"top_off_shoulder": 28,
	"top_asymmetric": 29,
}

# Full-set outfits that imply a signature skirt/bottom & shoes when unset (never overrides explicit empty back/bottom unequip!)
const OUTFIT_SIGNATURE_EXTRAS: Dictionary = {
	"wetsuit_stripe": {"bottom": 20},
	"wetsuit_leaf": {"bottom": 20},
	"dress_overalls": {"bottom": 20},
}

# Bottom ID -> VoxelPatterns bottom index (0..20)
const BOTTOM_ID_TO_VOXEL: Dictionary = {
	"": 20,
	"skirt_pleated": 0,
	"pants_short": 1,
	"pants_long": 2,
	"skirt_midi": 3,
	"skirt_cake": 4,
	"pants_wide": 5,
	"skirt_floor": 6,
	"skirt_starcat": 7,
	"skirt_scholar": 8,
	"skirt_dragon": 9,
	"skirt_lady": 10,
	"skirt_maid": 11,
	"skirt_whale_maid": 12,
	"skirt_silver_rose": 13,
	"pants_cargo": 14,
	"pants_flare": 15,
	"pants_pumpkin": 16,
	"pants_skort": 17,
	"skirt_mermaid": 18,
	"skirt_highlow": 19,
}

# Shoes ID -> VoxelPatterns shoes index (0..16)
const SHOES_ID_TO_VOXEL: Dictionary = {
	"": 0,
	"shoes_boots": 0,
	"shoes_canvas": 1,
	"shoes_sandals": 2,
	"shoes_maryjane": 3,
	"shoes_rain": 10,
	"shoes_mid_boots": 4,
	"shoes_knee_socks": 5,
	"shoes_starcat": 6,
	"shoes_lace_boots": 7,
	"shoes_heels": 8,
	"shoes_whale_maid": 9,
	"shoes_silver_rose": 11,
	"shoes_geta": 12,
	"shoes_snow_boots": 13,
	"shoes_slippers": 14,
	"shoes_lace_sandals": 15,
	"shoes_barefoot": 16,
}

# Hat ID -> VoxelPatterns hat index (0..25)
const HAT_ID_TO_VOXEL: Dictionary = {
	"": 0,
	"beret_clover": 1,
	"cap_casual": 2,
	"canvas_cap": 25,
	"hat_straw": 3,
	"hat_cat_basic": 4,
	"band_lace": 5,
	"hat_beanie": 6,
	"hat_wizard": 7,
	"hat_starcat": 8,
	"hat_sunflower_bow": 9,
	"hat_dragon_horns": 10,
	"hat_lady_bonnet": 11,
	"hat_maid_mask": 12,
	"bopper_star": 13,
	"hat_bopper_star": 13,
	"bopper_heart": 14,
	"hat_bopper_heart": 14,
	"nye_silk_top": 15,
	"hat_nye_silk_top": 15,
	"lion_dance_hood": 16,
	"hat_lion_dance_hood": 16,
	"hat_whale_maid": 17,
	"hat_silver_rose": 18,
	"hat_bucket": 19,
	"hat_headphones": 20,
	"hat_aviator": 21,
	"hat_bunny_floppy": 22,
	"hat_bamboo_cone": 23,
	"hat_crown": 24,
}

# Back ID -> VoxelPatterns back index (0..12)
const BACK_ID_TO_VOXEL: Dictionary = {
	"": 0,
	"back_cat_tail": 1,
	"back_dragon_wings": 2,
	"back_dragon_set": 3,
	"back_wolf_tail": 4,
	"back_bow": 5,
	"back_cape": 6,
	"back_backpack": 7,
	"back_whale_tail": 8,
	"back_satchel": 9,
	"back_windup_key": 10,
	"back_guitar": 11,
	"back_bunny_tail": 12,
}

# Reverse maps (Voxel index -> canonical Wardrobe garment ID)
const TOP_TO_OUTFIT_ID: Array[String] = [
	"coat_school", "tee_stripe", "hoodie_casual", "coat_post", "dress_sundress",
	"vest_shirt", "top_long_tee", "top_sailor", "top_puff_blouse", "top_trench", "top_halter",
	"dress_starcat", "dress_scholar", "dress_dragon", "dress_lady", "dress_maid",
	"wetsuit_stripe", "wetsuit_leaf", "dress_whale_maid", "", "coat_check", "dress_silver_rose",
	"top_poncho", "dress_overalls", "top_scarf_knit", "top_haori", "top_apron_shirt",
	"top_cropped_jacket", "top_off_shoulder", "top_asymmetric",
	"canvas_tee", "canvas_coat", "canvas_dress", "coat_clover", "coat_asya", "coat_marina", "dress_whale", "",
]
const BOTTOM_TO_ID: Array[String] = [
	"skirt_pleated", "pants_short", "pants_long", "skirt_midi", "skirt_cake", "pants_wide", "skirt_floor",
	"skirt_starcat", "skirt_scholar", "skirt_dragon", "skirt_lady", "skirt_maid", "skirt_whale_maid", "skirt_silver_rose",
	"pants_cargo", "pants_flare", "pants_pumpkin", "pants_skort", "skirt_mermaid", "skirt_highlow", "",
]
const SHOES_TO_ID: Array[String] = [
	"shoes_boots", "shoes_canvas", "shoes_sandals", "shoes_maryjane", "shoes_mid_boots",
	"shoes_knee_socks", "shoes_starcat", "shoes_lace_boots", "shoes_heels", "shoes_whale_maid", "shoes_rain", "shoes_silver_rose",
	"shoes_geta", "shoes_snow_boots", "shoes_slippers", "shoes_lace_sandals", "shoes_barefoot",
]
const HAT_TO_ID: Array[String] = [
	"", "beret_clover", "cap_casual", "hat_straw", "hat_cat_basic",
	"band_lace", "hat_beanie", "hat_wizard",
	"hat_starcat", "hat_sunflower_bow", "hat_dragon_horns", "hat_lady_bonnet", "hat_maid_mask",
	"bopper_star", "bopper_heart", "nye_silk_top", "lion_dance_hood", "hat_whale_maid", "hat_silver_rose",
	"hat_bucket", "hat_headphones", "hat_aviator", "hat_bunny_floppy", "hat_bamboo_cone", "hat_crown", "canvas_cap",
]
const BACK_TO_ID: Array[String] = [
	"", "back_cat_tail", "back_dragon_wings", "back_dragon_set",
	"back_wolf_tail", "back_bow", "back_cape", "back_backpack", "back_whale_tail",
	"back_satchel", "back_windup_key", "back_guitar", "back_bunny_tail",
]

# Legacy 2D hair (0..20) -> [rear, sides]
const HAIR_TO_VOXEL: Array[Array] = [
	[4, 4], [5, 5], [0, 0], [1, 1], [6, 8], [3, 3],
	[4, 4], [5, 4], [2, 2], [3, 3], [1, 1], [6, 6],
	[7, 7], [1, 1], [8, 7], [9, 9], [10, 8],
	[0, 0], [11, 10], [3, 3], [5, 5],
]
# Legacy 2D bangs (0..21) -> voxel bangs (0..14)
const BANGS_TO_VOXEL: Array[int] = [
	0, 7, 11, 11, 5, 12,
	2, 3, 6, 4, 8, 9,
	1, 2, 9, 10, 4, 1,
	0, 13, 2, 4,
]
# Legacy 2D locks (0..11) -> voxel locks (0..12)
const LOCKS_TO_VOXEL: Array[int] = [
	0, 2, 3, 1, 4, 2,
	3, 8, 7, 10, 11, 12,
]


static func _color_hex_from_maker(val: Variant, is_skin: bool = false) -> String:
	if val is String:
		var s := String(val).strip_edges().trim_prefix("#").to_lower()
		if s.length() == 6 and s.is_valid_hex_number(false):
			return Atlas.sanitize_non_black(Color(s)).to_html(false)
		return ""
	var idx := int(val)
	if is_skin:
		if idx >= 0 and idx < MAKER_SKIN_HEX.size():
			return MAKER_SKIN_HEX[idx]
		return MAKER_SKIN_HEX[0]
	if idx > 0 and idx < MAKER_DYE_HEX.size():
		return MAKER_DYE_HEX[idx]
	return ""


static func _tint_face_irises(face_img: Image, right_hex: String, left_hex: String) -> void:
	if right_hex.is_empty() and left_hex.is_empty():
		return
	var r_col := Color(right_hex) if not right_hex.is_empty() else Color("3fabed")
	var l_col := Color(left_hex) if not left_hex.is_empty() else r_col
	for y in range(8, 16):
		for x in range(16):
			var c := face_img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			# Re-derive from canonical 2x2 iris template coordinates so 2nd+ eye color changes always succeed,
			# while still preserving blue-iris detection for custom-positioned blue iris pixels!
			var is_template_iris := ((x >= 4 and x <= 5) or (x >= 10 and x <= 11)) and (y >= 10 and y <= 13)
			var is_blue_iris := (c.b > c.r + 0.14 and c.b > 0.35)
			if is_template_iris or is_blue_iris:
				var target := r_col if x < 8 else l_col
				var lum := (0.29 if y < 12 else 0.73) if is_template_iris else clampf(c.get_luminance(), 0.22, 0.96)
				var shaded := target.darkened(clampf(0.55 - lum * 0.65, 0.0, 0.45)) if lum < 0.52 else target.lightened(clampf((lum - 0.52) * 0.72, 0.0, 0.45))
				face_img.set_pixel(x, y, Atlas.sanitize_non_black(shaded))


static func _slot_id_from_recipe(recipe: Dictionary, slot: String) -> String:
	if not Wardrobe.SLOTS.has(slot):
		return ""
	var arr: Array = Wardrobe.SLOTS[slot]
	var idx := clampi(int(recipe.get(slot, 0)), 0, maxi(0, arr.size() - 1))
	var id := String(arr[idx])
	if id.is_empty():
		if slot == "outfit":
			return Wardrobe.BASE
		if slot == "shoes":
			return Wardrobe.BASE_SHOES
	return id


static func _apply_recipe_garments_to_book(book: PaintBook, recipe: Dictionary, force_slots: Array[String] = []) -> void:
	var apply_all := force_slots.is_empty()
	var outfit_id := _slot_id_from_recipe(recipe, "outfit")
	var bottom_id := _slot_id_from_recipe(recipe, "bottom")
	var shoes_id := _slot_id_from_recipe(recipe, "shoes")
	var hat_id := _slot_id_from_recipe(recipe, "hat")
	var back_id := _slot_id_from_recipe(recipe, "back") if Wardrobe.SLOTS.has("back") else ""
	var extras: Dictionary = OUTFIT_SIGNATURE_EXTRAS.get(outfit_id, {})

	if apply_all or "outfit" in force_slots:
		book.settings["top"] = int(OUTFIT_ID_TO_TOP.get(outfit_id, 1))
		if not outfit_id.is_empty() and outfit_id != Wardrobe.BASE:
			book.garment_ids["outfit"] = outfit_id
		else:
			book.garment_ids.erase("outfit")
		var top_dye := _color_hex_from_maker(recipe.get("fabric", 0), false)
		if top_dye.is_empty():
			book.dyes.erase("top")
		else:
			book.dyes["top"] = top_dye

	var empty_bot: int = P.Wardrobe.EMPTY["bottom"]
	if apply_all or "bottom" in force_slots or ("outfit" in force_slots and bottom_id.is_empty() and extras.has("bottom")):
		if not bottom_id.is_empty() and BOTTOM_ID_TO_VOXEL.has(bottom_id):
			book.settings["bottom"] = int(BOTTOM_ID_TO_VOXEL[bottom_id])
			book.garment_ids["bottom"] = bottom_id
		elif "bottom" in force_slots and bottom_id.is_empty():
			# Explicit unequip in closet/wardrobe MUST clear bottom even if outfit has signature extras!
			book.settings["bottom"] = empty_bot
			book.garment_ids.erase("bottom")
		elif extras.has("bottom"):
			book.settings["bottom"] = int(extras["bottom"])
			book.garment_ids.erase("bottom")
		elif int(book.settings["top"]) in P.FULL_DRESS_TOPS or int(book.settings["top"]) in [16, 17]:
			book.settings["bottom"] = empty_bot
			book.garment_ids.erase("bottom")
		elif apply_all:
			book.settings["bottom"] = 0 if outfit_id in ["coat_clover", "coat_school", "coat_check"] else empty_bot
			book.garment_ids.erase("bottom")
		else:
			book.settings["bottom"] = empty_bot
			book.garment_ids.erase("bottom")
		var bot_dye := _color_hex_from_maker(recipe.get("bottom_color", 0), false)
		if bot_dye.is_empty():
			book.dyes.erase("bottom")
		else:
			book.dyes["bottom"] = bot_dye

	if apply_all or "shoes" in force_slots:
		if shoes_id == Wardrobe.BASE_SHOES and extras.has("shoes") and int(recipe.get("shoes", 0)) == 0:
			book.settings["shoes"] = int(extras["shoes"])
			book.garment_ids.erase("shoes")
		else:
			book.settings["shoes"] = int(SHOES_ID_TO_VOXEL.get(shoes_id, 0))
			if not shoes_id.is_empty() and shoes_id != Wardrobe.BASE_SHOES:
				book.garment_ids["shoes"] = shoes_id
			else:
				book.garment_ids.erase("shoes")
		var sh_dye := _color_hex_from_maker(recipe.get("boots", 0), false)
		if sh_dye.is_empty():
			book.dyes.erase("shoes")
		else:
			book.dyes["shoes"] = sh_dye

	if apply_all or "hat" in force_slots:
		var hat_idx := int(HAT_ID_TO_VOXEL.get(hat_id, 0))
		if hat_idx == 0 and int(recipe.get("ears", 0)) == 1:
			hat_idx = 4
		elif hat_idx == 0 and int(recipe.get("ears", 0)) == 3:
			hat_idx = 10
		book.settings["hat"] = hat_idx
		if not hat_id.is_empty():
			book.garment_ids["hat"] = hat_id
		else:
			book.garment_ids.erase("hat")
		var hat_dye := _color_hex_from_maker(recipe.get("hat_color", 0), false)
		if hat_dye.is_empty():
			book.dyes.erase("hat")
		else:
			book.dyes["hat"] = hat_dye

	if apply_all or "back" in force_slots:
		if not back_id.is_empty() and BACK_ID_TO_VOXEL.has(back_id):
			book.settings["back"] = int(BACK_ID_TO_VOXEL[back_id])
			book.garment_ids["back"] = back_id
		elif not recipe.has("back") and extras.has("back"):
			book.settings["back"] = int(extras["back"])
			book.garment_ids.erase("back")
		else:
			# Explicit empty back slot (including on full-set outfits with signature back extras) MUST clear!
			book.settings["back"] = 0
			book.garment_ids.erase("back")

	if apply_all or "glasses" in force_slots or "clip" in force_slots:
		var glasses_id := _slot_id_from_recipe(recipe, "glasses")
		var has_gl := not glasses_id.is_empty()
		var clip_id := _slot_id_from_recipe(recipe, "clip")
		var has_cl := not clip_id.is_empty()
		book.settings["pin"] = (2 if has_gl else 0) + (1 if has_cl else 0)
		if has_gl:
			book.glasses_id = glasses_id
		if has_cl:
			book.clip_id = clip_id
			book.clip_dye = _color_hex_from_maker(recipe.get("clip_color", 0), false)
		else:
			book.clip_dye = ""

	# Project Isle custom UGC pixel designs (`styles[item_id]["ugc"]`) across ALL 5 garment layers!
	_apply_ugc_designs_to_book(book, recipe)


static func _apply_ugc_designs_to_book(book: PaintBook, recipe: Dictionary) -> void:
	var styles_d: Dictionary = recipe.get("styles", {}) as Dictionary if recipe.get("styles") is Dictionary else {}
	if styles_d.is_empty():
		return
	var slot_pairs := [
		["outfit", "top"],
		["bottom", "bottom"],
		["hat", "hat"],
		["shoes", "shoes"],
		["back", "back"],
	]
	var outfit_ugc: Dictionary = {}
	var has_bottom_ugc := false
	var bot_gid_chk := _slot_id_from_recipe(recipe, "bottom")
	if not bot_gid_chk.is_empty():
		var bst_v: Variant = styles_d.get(bot_gid_chk, null)
		has_bottom_ugc = bst_v is Dictionary and (bst_v as Dictionary).has("ugc") and (bst_v as Dictionary)["ugc"] is Dictionary
	var oid_chk := _slot_id_from_recipe(recipe, "outfit")
	var top_idx_chk := int(book.settings.get("top", 0))
	var bot_idx_chk := int(book.settings.get("bottom", P.Wardrobe.EMPTY["bottom"]))
	var split_full_dress := (not has_bottom_ugc) and (bot_idx_chk != P.Wardrobe.EMPTY["bottom"]) and (OUTFIT_SIGNATURE_EXTRAS.has(oid_chk) or (top_idx_chk in P.FULL_DRESS_TOPS) or oid_chk in ["dress_sundress", "canvas_dress"])

	for sp in slot_pairs:
		var slot_k: String = sp[0]
		var layer_k: String = sp[1]
		var gid := _slot_id_from_recipe(recipe, slot_k)
		if gid.is_empty():
			continue
		var st_v: Variant = styles_d.get(gid, null)
		if st_v is Dictionary and (st_v as Dictionary).has("ugc") and (st_v as Dictionary)["ugc"] is Dictionary:
			var ugc_d := (st_v as Dictionary)["ugc"] as Dictionary
			book.rebuild(layer_k)
			if slot_k == "outfit" and split_full_dress:
				book.apply_ugc_design(layer_k, ugc_d, IsleTownHallScript.FLAG_PALETTE_HEX, 0.0, 0.56)
			else:
				book.apply_ugc_design(layer_k, ugc_d, IsleTownHallScript.FLAG_PALETTE_HEX)
			if slot_k == "outfit":
				outfit_ugc = ugc_d
	# Seamless full-set dress/coat skirt continuity: project the lower half (v = 0.50..1.0) onto the paired skirt!
	if not outfit_ugc.is_empty() and split_full_dress:
		book.rebuild("bottom")
		book.apply_ugc_design("bottom", outfit_ugc, IsleTownHallScript.FLAG_PALETTE_HEX, 0.50, 1.0)


static func book_from_recipe(recipe: Dictionary, char_id: String = "") -> PaintBook:
	if recipe.is_empty():
		return book_for_builtin(char_id)
	var book := PaintBook.new(false)

	var vox_raw: Variant = recipe.get("voxel", null)
	if vox_raw is Dictionary and not (vox_raw as Dictionary).is_empty():
		if book.from_voxel_dict(vox_raw as Dictionary, false):
			# Detect if IsleCloset or external wardrobe code modified top-level slots/dyes after voxel snapshot!
			var slot_changed: Array[String] = []
			var changed_slots: Array[String] = []
			var synced: Dictionary = recipe.get("_voxel_sync", {}) as Dictionary if recipe.get("_voxel_sync") is Dictionary else {}
			for sk: String in ["outfit", "bottom", "shoes", "hat", "back", "glasses", "clip"]:
				var cur_id := _slot_id_from_recipe(recipe, sk) if Wardrobe.SLOTS.has(sk) else ""
				if not synced.is_empty():
					if String(synced.get(sk, "")) != cur_id:
						slot_changed.append(sk)
						changed_slots.append(sk)
				else:
					var bk_id := ""
					match sk:
						"outfit":
							var ti := clampi(int(book.settings.get("top", 0)), 0, TOP_TO_OUTFIT_ID.size() - 1)
							var exp_o := String(book.garment_ids.get("outfit", ""))
							if not exp_o.is_empty() and int(OUTFIT_ID_TO_TOP.get(exp_o, -1)) == ti:
								bk_id = exp_o
							else:
								bk_id = Wardrobe.BASE if TOP_TO_OUTFIT_ID[ti].is_empty() else TOP_TO_OUTFIT_ID[ti]
						"bottom":
							var bi := clampi(int(book.settings.get("bottom", 0)), 0, BOTTOM_TO_ID.size() - 1)
							bk_id = BOTTOM_TO_ID[bi] if BOTTOM_TO_ID[bi] in Wardrobe.SLOTS["bottom"] else ""
						"shoes":
							var si := clampi(int(book.settings.get("shoes", 0)), 0, SHOES_TO_ID.size() - 1)
							bk_id = SHOES_TO_ID[si]
						"hat":
							var hi2 := clampi(int(book.settings.get("hat", 0)), 0, HAT_TO_ID.size() - 1)
							var exp_h := String(book.garment_ids.get("hat", ""))
							if not exp_h.is_empty() and int(HAT_ID_TO_VOXEL.get(exp_h, -1)) == hi2:
								bk_id = exp_h
							else:
								bk_id = HAT_TO_ID[hi2]
						"back":
							var bki := clampi(int(book.settings.get("back", 0)), 0, BACK_TO_ID.size() - 1)
							bk_id = BACK_TO_ID[bki]
						"glasses":
							bk_id = book.glasses_id if int(book.settings.get("pin", 0)) >= 2 else ""
						"clip":
							bk_id = book.clip_id if (int(book.settings.get("pin", 0)) % 2) == 1 else ""
					if bk_id != cur_id:
						slot_changed.append(sk)
						changed_slots.append(sk)
			for dk_pair in [["outfit", "fabric"], ["bottom", "bottom_color"], ["shoes", "boots"], ["hat", "hat_color"], ["clip", "clip_color"]]:
				var sl_k: String = dk_pair[0]
				var dy_k: String = dk_pair[1]
				if not synced.is_empty() and str(synced.get(dy_k, "")) != str(recipe.get(dy_k, 0)):
					if sl_k not in changed_slots:
						changed_slots.append(sl_k)
			# Detect if external code modified top-level hair/face/skin fields directly after voxel snapshot!
			if not synced.is_empty():
				if str(synced.get("skin", "")) != str(recipe.get("skin", 0)):
					var s_hex := _color_hex_from_maker(recipe.get("skin", 0), true)
					if not s_hex.is_empty():
						book.tone = Color(s_hex)
						book.images["skin"] = P.bare(book.tone)
				if str(synced.get("hair_color", "")) != str(recipe.get("hair_color", 0)):
					var h_hex := _color_hex_from_maker(recipe.get("hair_color", 0), false)
					if not h_hex.is_empty():
						book.dye = Color(h_hex)
				if str(synced.get("hair", "")) != str(recipe.get("hair", 0)):
					var hi := clampi(int(recipe.get("hair", 0)), 0, HAIR_TO_VOXEL.size() - 1)
					book.settings["rear"] = int(HAIR_TO_VOXEL[hi][0])
					book.settings["sides"] = int(HAIR_TO_VOXEL[hi][1])
				if str(synced.get("bangs", "")) != str(recipe.get("bangs", 0)):
					book.settings["bangs"] = BANGS_TO_VOXEL[clampi(int(recipe.get("bangs", 0)), 0, BANGS_TO_VOXEL.size() - 1)]
				if str(synced.get("locks", "")) != str(recipe.get("locks", 0)):
					book.settings["locks"] = LOCKS_TO_VOXEL[clampi(int(recipe.get("locks", 0)), 0, LOCKS_TO_VOXEL.size() - 1)]
				if str(synced.get("eyes", "")) != str(recipe.get("eyes", 0)) or str(synced.get("right_eye", "")) != str(recipe.get("right_eye", 0)) or str(synced.get("left_eye", "")) != str(recipe.get("left_eye", 0)):
					var em := _color_hex_from_maker(recipe.get("eyes", 0), false)
					var er := _color_hex_from_maker(recipe.get("right_eye", 0), false)
					var el := _color_hex_from_maker(recipe.get("left_eye", 0), false)
					_tint_face_irises(book.images["face"] as Image, er if not er.is_empty() else em, el if not el.is_empty() else em)
			if not changed_slots.is_empty():
				# Clear hand-painted overlays only when the garment slot itself changed (preserve overlays on dye-only edits!)
				for cs in slot_changed:
					var layer_k := "top" if cs == "outfit" else cs
					if book.overlays.has(layer_k):
						book.overlays[layer_k] = P.blank(layer_k)
				_apply_recipe_garments_to_book(book, recipe, changed_slots)
			else:
				# Preserve explicit garment IDs from recipe & project any active UGC design overlays across all 5 garment layers
				for sk_p: String in ["outfit", "bottom", "shoes", "hat", "back"]:
					var g_cur := _slot_id_from_recipe(recipe, sk_p) if Wardrobe.SLOTS.has(sk_p) else ""
					if not g_cur.is_empty() and g_cur != Wardrobe.BASE and g_cur != Wardrobe.BASE_SHOES:
						book.garment_ids[sk_p] = g_cur
				_apply_ugc_designs_to_book(book, recipe)
			book.rebuild()
			return book

	# Synthesize from standard Maker recipe (NPCs, legacy saves, builtins, random seeds)
	var skin_hex := _color_hex_from_maker(recipe.get("skin", 0), true)
	if not skin_hex.is_empty():
		book.tone = Color(skin_hex)
		book.images["skin"] = P.bare(book.tone)

	var eye_main := _color_hex_from_maker(recipe.get("eyes", 0), false)
	var eye_r := _color_hex_from_maker(recipe.get("right_eye", 0), false)
	var eye_l := _color_hex_from_maker(recipe.get("left_eye", 0), false)
	if eye_r.is_empty():
		eye_r = eye_main
	if eye_l.is_empty():
		eye_l = eye_main
	if not eye_r.is_empty() or not eye_l.is_empty():
		_tint_face_irises(book.images["face"] as Image, eye_r, eye_l)

	var hair_hex := _color_hex_from_maker(recipe.get("hair_color", 0), false)
	if not hair_hex.is_empty():
		book.dye = Color(hair_hex)

	var h_idx := clampi(int(recipe.get("hair", 0)), 0, HAIR_TO_VOXEL.size() - 1)
	book.settings["rear"] = int(HAIR_TO_VOXEL[h_idx][0])
	book.settings["sides"] = int(HAIR_TO_VOXEL[h_idx][1])
	var b_idx := clampi(int(recipe.get("bangs", 0)), 0, BANGS_TO_VOXEL.size() - 1)
	book.settings["bangs"] = BANGS_TO_VOXEL[b_idx]
	var l_idx := clampi(int(recipe.get("locks", 0)), 0, LOCKS_TO_VOXEL.size() - 1)
	book.settings["locks"] = LOCKS_TO_VOXEL[l_idx]
	book.settings["ratio"] = clampi(int(recipe.get("ratio", 0)), 0, P.RATIOS.size() - 1)

	_apply_recipe_garments_to_book(book, recipe)
	book.rebuild()
	return book


static func book_for_builtin(char_id: String) -> PaintBook:
	var cid := char_id.strip_edges().to_lower()
	var book := PaintBook.new()
	match cid:
		"whale":
			book.dye = Color("4a76c6")
			book.settings["bangs"] = 13
			book.settings["sides"] = 10
			book.settings["rear"] = 11
			book.settings["locks"] = 12
			book.settings["top"] = 18
			book.settings["bottom"] = 12
			book.settings["shoes"] = 9
			book.settings["hat"] = 17
			book.settings["back"] = 8
			book.settings["pin"] = 0
			book.settings["ratio"] = 3
			book.rebuild()
		"silver_rose":
			book.dye = Color("edf0f8")
			book.settings["bangs"] = 14
			book.settings["sides"] = 11
			book.settings["rear"] = 12
			book.settings["locks"] = 13
			book.settings["top"] = 21
			book.settings["bottom"] = 13
			book.settings["shoes"] = 11
			book.settings["hat"] = 18
			book.settings["back"] = 0
			book.settings["pin"] = 0
			book.settings["ratio"] = 4
			book.rebuild()
		"asya":
			book.dye = Color("8c4e36")
			_tint_face_irises(book.images["face"] as Image, "da9a2e", "da9a2e")
			book.settings["bangs"] = 2
			book.settings["sides"] = 3
			book.settings["rear"] = 3
			book.settings["locks"] = 6
			book.settings["top"] = 34
			book.settings["bottom"] = 2
			book.dyes["bottom"] = "4b4450"
			book.settings["shoes"] = 0
			book.settings["hat"] = 0
			book.settings["pin"] = 0
			book.rebuild()
		"marina":
			book.dye = Color("6d7848")
			_tint_face_irises(book.images["face"] as Image, "7c5896", "7c5896")
			book.settings["bangs"] = 4
			book.settings["sides"] = 5
			book.settings["rear"] = 5
			book.settings["locks"] = 0
			book.settings["top"] = 35
			book.settings["bottom"] = 2
			book.dyes["bottom"] = "423b4a"
			book.settings["shoes"] = 0
			book.settings["hat"] = 0
			book.settings["pin"] = 0
			book.rebuild()
		_:
			# Default Maimai ("clover"): user's approved #ffdbc0 skin, widened-lash clean face, beret & cardigan
			book.rebuild()
	return book


static func _new_compat_recipe() -> Dictionary:
	var r: Dictionary = {
		"version": 2, "pixels": {}, "swaps": {}, "styles": {},
		"skin": 0, "face": 2, "eye_shape": 0, "eyes": 0, "right_eye": 0, "left_eye": 0,
		"eye_gap": 0, "eye_level": 0, "brows": 0, "mouth": 0,
		"hair": 0, "bangs": 0, "locks": 0, "hair_color": 0, "tips": 0, "dye": 0,
		"ears": 0, "ear_color": 0,
		"outfit": Wardrobe.SLOTS["outfit"].find(""), "fabric": 0, "trim": 0,
		"shoes": 0, "boots": 0, "bottom": 0, "bottom_color": 0,
		"hat": 0, "hat_color": 0, "glasses": 0, "clip": 0, "clip_color": 0,
		"ratio": 0,
	}
	if Wardrobe.SLOTS.has("back"):
		r["back"] = 0
	return r


static func book_from_record(rec: Dictionary) -> PaintBook:
	if rec.is_empty():
		return book_for_builtin("clover")
	var pr: Variant = rec.get("part_recipe", null)
	if pr is Dictionary and not (pr as Dictionary).is_empty():
		return book_from_recipe(pr as Dictionary, String(rec.get("id", "")))
	var sp: Variant = rec.get("spec", null)
	if sp is Dictionary:
		var joined := Wardrobe.join(sp as Dictionary)
		if not joined.is_empty():
			return book_from_recipe(joined, String(rec.get("id", "")))
		var vox_direct: Variant = (sp as Dictionary).get("voxel", null)
		if vox_direct is Dictionary and not (vox_direct as Dictionary).is_empty():
			var b := PaintBook.new()
			if b.from_voxel_dict(vox_direct as Dictionary):
				return b
	return book_for_builtin(String(rec.get("id", "clover")))


static func _maker_dye_from_hex(hex_str: String) -> Variant:
	var clean := hex_str.strip_edges().trim_prefix("#").to_lower()
	if clean.is_empty():
		return 0
	var idx := MAKER_DYE_HEX.find(clean)
	if idx > 0:
		return idx
	if clean.length() == 6 and clean.is_valid_hex_number(false):
		return clean
	return 0


static func _preserve_explicit_garment_id(default_id: String, book: PaintBook, base_recipe: Dictionary, slot: String, voxel_idx: int, id_to_voxel: Dictionary) -> String:
	var bk_gid := String(book.garment_ids.get(slot, ""))
	if not bk_gid.is_empty() and id_to_voxel.has(bk_gid) and int(id_to_voxel[bk_gid]) == voxel_idx:
		return bk_gid
	if not base_recipe.is_empty() and Wardrobe.SLOTS.has(slot):
		var base_gid := _slot_id_from_recipe(base_recipe, slot)
		if base_gid == Wardrobe.BASE or base_gid == Wardrobe.BASE_SHOES:
			base_gid = ""
		if not base_gid.is_empty() and id_to_voxel.has(base_gid) and int(id_to_voxel[base_gid]) == voxel_idx:
			return base_gid
	return default_id


static func recipe_from_book(book: PaintBook, base_recipe: Dictionary = {}) -> Dictionary:
	var r: Dictionary = _new_compat_recipe()
	if not base_recipe.is_empty():
		for k_v in base_recipe.keys():
			var k := String(k_v)
			if k in ["pixels", "swaps", "styles", "targets", "body_layers"]:
				r[k] = (base_recipe[k_v] as Dictionary).duplicate(true) if base_recipe[k_v] is Dictionary else {}
			elif r.has(k):
				r[k] = base_recipe[k_v]
	var top_i := clampi(int(book.settings.get("top", 0)), 0, TOP_TO_OUTFIT_ID.size() - 1)
	var bot_i := clampi(int(book.settings.get("bottom", 0)), 0, BOTTOM_TO_ID.size() - 1)
	var sh_i := clampi(int(book.settings.get("shoes", 0)), 0, SHOES_TO_ID.size() - 1)
	var hat_i := clampi(int(book.settings.get("hat", 0)), 0, HAT_TO_ID.size() - 1)
	var back_i := clampi(int(book.settings.get("back", 0)), 0, BACK_TO_ID.size() - 1)
	var pin_i := clampi(int(book.settings.get("pin", 0)), 0, 3)

	var oid := _preserve_explicit_garment_id(TOP_TO_OUTFIT_ID[top_i], book, base_recipe, "outfit", top_i, OUTFIT_ID_TO_TOP)
	var bid := _preserve_explicit_garment_id(BOTTOM_TO_ID[bot_i], book, base_recipe, "bottom", bot_i, BOTTOM_ID_TO_VOXEL)
	var sid := _preserve_explicit_garment_id(SHOES_TO_ID[sh_i], book, base_recipe, "shoes", sh_i, SHOES_ID_TO_VOXEL)
	var hid := _preserve_explicit_garment_id(HAT_TO_ID[hat_i], book, base_recipe, "hat", hat_i, HAT_ID_TO_VOXEL)
	var bkid := _preserve_explicit_garment_id(BACK_TO_ID[back_i], book, base_recipe, "back", back_i, BACK_ID_TO_VOXEL)

	var out_arr: Array = Wardrobe.SLOTS["outfit"]
	var bot_arr: Array = Wardrobe.SLOTS["bottom"]
	var sh_arr: Array = Wardrobe.SLOTS["shoes"]
	var hat_arr: Array = Wardrobe.SLOTS["hat"]

	r["outfit"] = out_arr.find(oid) if out_arr.has(oid) else out_arr.find("")
	r["bottom"] = bot_arr.find(bid) if bot_arr.has(bid) else 0
	var sh_lookup := "" if sid == Wardrobe.BASE_SHOES else sid
	r["shoes"] = sh_arr.find(sh_lookup) if sh_arr.has(sh_lookup) else 0
	r["hat"] = hat_arr.find(hid) if hat_arr.has(hid) else 0
	if Wardrobe.SLOTS.has("back"):
		var bk_arr: Array = Wardrobe.SLOTS.get("back", []) as Array
		r["back"] = bk_arr.find(bkid) if bk_arr.has(bkid) else 0
	var gl_arr: Array = Wardrobe.SLOTS.get("glasses", []) as Array
	r["glasses"] = gl_arr.find(book.glasses_id) if (pin_i >= 2 and gl_arr.has(book.glasses_id)) else (1 if pin_i >= 2 else 0)
	var clip_arr: Array = Wardrobe.SLOTS.get("clip", []) as Array
	var clip_idx := clip_arr.find(book.clip_id) if ((pin_i % 2) == 1 and clip_arr.has(book.clip_id)) else (5 if (pin_i % 2) == 1 else 0)
	r["clip"] = clip_idx
	r["fabric"] = _maker_dye_from_hex(String(book.dyes.get("top", "")))
	r["bottom_color"] = _maker_dye_from_hex(String(book.dyes.get("bottom", "")))
	r["boots"] = _maker_dye_from_hex(String(book.dyes.get("shoes", "")))
	r["hat_color"] = _maker_dye_from_hex(String(book.dyes.get("hat", "")))
	r["clip_color"] = _maker_dye_from_hex(String(book.clip_dye)) if (pin_i % 2) == 1 else 0
	r["hair_color"] = book.dye.to_html(false)
	r["skin"] = book.tone.to_html(false)
	r["ratio"] = clampi(int(book.settings.get("ratio", 0)), 0, P.RATIOS.size() - 1)
	r["voxel"] = book.to_voxel_dict(false)
	r["_voxel_sync"] = {
		"outfit": _slot_id_from_recipe(r, "outfit"),
		"bottom": _slot_id_from_recipe(r, "bottom"),
		"shoes": _slot_id_from_recipe(r, "shoes"),
		"hat": _slot_id_from_recipe(r, "hat"),
		"back": _slot_id_from_recipe(r, "back") if Wardrobe.SLOTS.has("back") else "",
		"glasses": _slot_id_from_recipe(r, "glasses"),
		"clip": _slot_id_from_recipe(r, "clip"),
		"fabric": str(r.get("fabric", 0)),
		"bottom_color": str(r.get("bottom_color", 0)),
		"boots": str(r.get("boots", 0)),
		"hat_color": str(r.get("hat_color", 0)),
		"clip_color": str(r.get("clip_color", 0)),
		"hair": str(r.get("hair", 0)),
		"bangs": str(r.get("bangs", 0)),
		"locks": str(r.get("locks", 0)),
		"hair_color": str(r.get("hair_color", 0)),
		"skin": str(r.get("skin", 0)),
		"eyes": str(r.get("eyes", 0)),
		"right_eye": str(r.get("right_eye", 0)),
		"left_eye": str(r.get("left_eye", 0)),
	}
	return r


static func default_maimai_recipe() -> Dictionary:
	var book := PaintBook.new()
	return recipe_from_book(book)


static func is_valid_voxel_dict(v: Variant) -> bool:
	if not (v is Dictionary):
		return false
	var d := v as Dictionary
	var ver_raw: Variant = d.get("v", 0)
	if not (typeof(ver_raw) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(ver_raw)) or float(ver_raw) != float(int(ver_raw)):
		return false
	var ver := int(ver_raw)
	if ver < 1 or ver > PaintBook.VERSION:
		return false
	if d.has("settings") and not (d["settings"] is Dictionary):
		return false
	if d.has("dyes") and not (d["dyes"] is Dictionary):
		return false
	var total_bytes := 0
	for base_k: String in ["face", "skin"]:
		if d.has(base_k):
			var bv: Variant = d[base_k]
			if not (bv is String):
				return false
			var bs := String(bv)
			if not bs.is_empty():
				total_bytes += bs.length()
				if total_bytes > PaintBook.MAX_VOXEL_TOTAL_BYTES or not PaintBook.is_valid_png_b64(bs, P.SIZES[base_k]):
					return false
	if d.has("overlays"):
		if not (d["overlays"] is Dictionary):
			return false
		var ov_d := d["overlays"] as Dictionary
		for ok_v in ov_d.keys():
			if not (ok_v is String):
				return false
			var ok := String(ok_v)
			if ok not in P.MATERIALS:
				return false
			var ov_val: Variant = ov_d[ok_v]
			if not (ov_val is String):
				return false
			var ov_s := String(ov_val)
			if not ov_s.is_empty():
				total_bytes += ov_s.length()
				if total_bytes > PaintBook.MAX_VOXEL_TOTAL_BYTES or not PaintBook.is_valid_png_b64(ov_s, P.SIZES[ok]):
					return false
	if d.has("inactive"):
		if not (d["inactive"] is Dictionary):
			return false
		var in_d := d["inactive"] as Dictionary
		if in_d.size() > PaintBook.MAX_INACTIVE:
			return false
		for ik_v in in_d.keys():
			if not (ik_v is String):
				return false
			var ik := String(ik_v)
			if not PaintBook.is_valid_inactive_key(ik):
				return false
			var iv: Variant = in_d[ik_v]
			if not (iv is String):
				return false
			var iv_s := String(iv)
			if iv_s.is_empty() or iv_s.length() > PaintBook.MAX_INACTIVE_ENTRY_LEN:
				return false
			total_bytes += iv_s.length()
			if total_bytes > PaintBook.MAX_VOXEL_TOTAL_BYTES:
				return false
			var exp_layer := PaintBook.inactive_key_layer(ik)
			if not P.SIZES.has(exp_layer) or not PaintBook.is_valid_png_b64(iv_s, P.SIZES[exp_layer]):
				return false
	return true
