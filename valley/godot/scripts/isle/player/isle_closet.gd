extends RefCounted
class_name IsleCloset
## Isolated island wardrobe & outfit state (Opus M5 §1.3 & §5 #2).
## Check-in and mirror edits share the island inventory. The global character registry stays independent.
## Custom design wear is layered at render time (`worn_design`) without touching `Wardrobe.normalize_styles`.

const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
static func _clothes(): return load("res://scripts/valley_character_clothes.gd")
const Ink = preload("res://scripts/valley_character_ink.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")

const Bridge = Maker.VoxelBridge
const WETSUIT_IDS: Array[String] = ["wetsuit_stripe", "wetsuit_leaf"]
const FULL_DRESS_IDS: Array[String] = [
	"canvas_dress", "dress_sundress", "dress_whale", "dress_starcat",
	"dress_scholar", "dress_dragon", "dress_lady", "dress_maid",
	"coat_clover", "dress_whale_maid", "dress_silver_rose",
]
const FALLBACK_BOTTOM_ORDER: Array[String] = [
	"skirt_pleated", "pants_short", "pants_long", "skirt_midi", "pants_wide",
]
const VALID_SLOTS: Array[String] = ["outfit", "bottom", "shoes", "hat", "glasses", "clip", "back"]


static func is_full_dress(garment_id: String) -> bool:
	return garment_id in FULL_DRESS_IDS or garment_id in WETSUIT_IDS
const DESIGNABLE_SLOTS: Array[String] = ["outfit", "bottom", "hat", "shoes", "back"]
const CANVAS_GARMENTS: Array[String] = ["canvas_tee", "canvas_dress", "canvas_coat", "canvas_cap"]
const GARMENT_TO_MAKER_ID: Dictionary = {
	"hat_bopper_star": "bopper_star",
	"hat_bopper_heart": "bopper_heart",
	"hat_nye_silk_top": "nye_silk_top",
	"hat_lion_dance_hood": "lion_dance_hood",
}
const STARTER_GARMENTS: Array[String] = [
	"base_daily", "tee_stripe", "hoodie_casual", "vest_shirt", "dress_sundress",
	"coat_post", "coat_school",
	"top_long_tee", "top_sailor", "top_puff_blouse", "top_trench", "top_halter",
	"skirt_pleated", "pants_short", "pants_long",
	"skirt_midi", "skirt_cake", "pants_wide", "skirt_floor",
	"shoes_boots", "shoes_canvas", "shoes_sandals", "shoes_barefoot",
	"shoes_mid_boots", "shoes_knee_socks",
	"beret_clover", "band_lace", "cap_casual", "hat_straw", "hat_beanie",
	"glasses_round",
	"pin_daisy", "pin_bow", "pin_leaf",
	"back_bow", "back_cape", "back_backpack",
]

# The studio edits model indices. Shop IDs can share a cut, so keep the
# equipped item when possible and never infer ownership from a reverse map.
const STUDIO_LAYERS := {
	"top": Bridge.OUTFIT_ID_TO_TOP, "bottom": Bridge.BOTTOM_ID_TO_VOXEL,
	"shoes": Bridge.SHOES_ID_TO_VOXEL, "hat": Bridge.HAT_ID_TO_VOXEL,
	"back": Bridge.BACK_ID_TO_VOXEL,
}

var owned: Dictionary = {} # garment_id -> Array[int] (sorted unique dye indices 0..8)
var equipped: Dictionary = {} # slot -> garment_id ("" for empty except outfit uses "base_daily")
var equipped_variant: Dictionary = {} # slot -> int (0..8 dye index)
var worn_design: Dictionary = {} # slot -> design_id ("" if none)
var bootstrapped: bool = false


func _init() -> void:
	reset_fresh()


func reset_fresh() -> void:
	owned.clear()
	equipped = {"outfit": "base_daily", "bottom": "", "shoes": "shoes_boots", "hat": "", "glasses": "", "clip": "", "back": ""}
	equipped_variant = {"outfit": 0, "bottom": 0, "shoes": 0, "hat": 0, "glasses": 0, "clip": 0, "back": 0}
	worn_design.clear()
	bootstrapped = false


func bootstrap_from_recipe(base_recipe: Dictionary) -> void:
	# Starting clothes are an entitlement, never a grant inferred from a model.
	if bootstrapped:
		return
	for gid in STARTER_GARMENTS:
		grant_garment(gid, 0)
	if not base_recipe.is_empty():
		for slot in VALID_SLOTS:
			var gid := garment_from_recipe(base_recipe, slot)
			if owns(gid):
				equipped[slot] = gid
				equipped_variant[slot] = 0
	bootstrapped = true


static func starter_access() -> Dictionary:
	var access := {}
	for gid in STARTER_GARMENTS:
		access[gid] = [0]
	return access


static func studio_choices(access: Dictionary, current: Dictionary) -> Dictionary:
	var choices := {"pin": {0: ""}}
	for layer: String in STUDIO_LAYERS:
		var ids: Dictionary = STUDIO_LAYERS[layer]
		var slot := "outfit" if layer == "top" else layer
		var existing := garment_from_recipe(current, slot)
		var options := {}
		for gid: String in access:
			var mid := maker_id_for_garment(gid)
			if not ids.has(mid) or access[gid].is_empty():
				continue
			var idx: int = ids[mid]
			if not options.has(idx) or gid == existing:
				options[idx] = gid
		if layer in ["bottom", "hat", "back"]:
			options[Bridge.P.Wardrobe.EMPTY[layer]] = ""
		choices[layer] = options
	var clip := garment_from_recipe(current, "clip")
	if access.get(clip, []).is_empty():
		clip = ""
		for id: String in Wardrobe.SLOTS.clip:
			if not access.get(id, []).is_empty():
				clip = id
				break
	if not clip.is_empty():
		choices.pin[1] = clip
	if not access.get("glasses_round", []).is_empty():
		choices.pin[2] = ""
		if choices.pin.has(1):
			choices.pin[3] = clip
	return choices


static func sync_studio_outfit(recipe: Dictionary, book: Bridge.PaintBook, original: Dictionary, choices: Dictionary, access: Dictionary) -> void:
	for slot in VALID_SLOTS:
		var layer := "top" if slot == "outfit" else ("pin" if slot in ["clip", "glasses"] else slot)
		var idx: int = book.settings[layer]
		var gid: String = choices[layer].get(idx, "")
		if slot == "glasses":
			gid = "glasses_round" if idx >= 2 else ""
		elif slot == "clip" and not gid.is_empty():
			if book.clip_id in Wardrobe.SLOTS.clip and not access.get(book.clip_id, []).is_empty():
				gid = book.clip_id
			book.clip_id = gid
			recipe.voxel.clip_id = gid
		var mid := maker_id_for_garment(gid)
		var lookup := "" if mid in ["shoes_boots", "base_daily"] else mid
		recipe[slot] = Wardrobe.SLOTS[slot].find(lookup)
		recipe._voxel_sync[slot] = mid
		var dye_key := _primary_dye_key(slot)
		if not dye_key.is_empty():
			var dye := int(original.get(dye_key, 0)) if gid == garment_from_recipe(original, slot) else 0
			if not gid.is_empty() and not dye in access[gid]:
				dye = int(access[gid][0])
			recipe[dye_key] = dye
			recipe._voxel_sync[dye_key] = str(dye)
			# Changing cuts clears the paint book's dye. Restore the owned
			# variant without replacing hand-painted overlays.
			if slot == "clip":
				book.clip_dye = Bridge.MAKER_DYE_HEX[dye]
				recipe.voxel.clip_dye = book.clip_dye
			elif dye > 0 and not book.dyes.has(layer):
				book.dyes[layer] = Bridge.MAKER_DYE_HEX[dye]
				recipe.voxel.dyes[layer] = book.dyes[layer]
				book.rebuild(layer)


static func permits_studio_outfit(r: Dictionary, access: Dictionary) -> bool:
	for slot in VALID_SLOTS:
		var gid := garment_from_recipe(r, slot)
		if gid.is_empty():
			continue
		var dk := _primary_dye_key(slot)
		var dye := int(r.get(dk, 0)) if not dk.is_empty() else 0
		if not dye in access.get(gid, []):
			return false
	# A preset or imported book may carry a different mesh under a legal ID.
	if r.has("voxel"):
		var settings: Dictionary = r.voxel.get("settings", {})
		var choices := studio_choices(access, r)
		if int(settings.get("pin", 0)) % 2 == 1 and r.voxel.get("clip_id", "pin_clover") != garment_from_recipe(r, "clip"):
			return false
		for layer: String in choices:
			var idx := int(settings.get(layer, -1))
			if choices[layer].has(idx):
				continue
			if layer == "bottom" and idx == Bridge.OUTFIT_SIGNATURE_EXTRAS.get(Wardrobe.item(r, "outfit"), {}).get("bottom", -2):
				continue
			return false
	return true


static func garment_from_recipe(recipe: Dictionary, slot: String) -> String:
	var id := Wardrobe.item(recipe, slot)
	var alias: Variant = GARMENT_TO_MAKER_ID.find_key(id)
	return String(alias) if alias != null else id


static func render_recipe(base: Dictionary) -> Dictionary:
	# Old saves keep their exact inventory IDs and colors. Only the render copy
	# needs a voxel snapshot, including a baseline for subsequent slot changes.
	if base.has("voxel") and not base.get("_voxel_sync", {}).is_empty():
		return base
	var r := base.duplicate(true)
	var book := Bridge.book_from_recipe(r)
	var snapshot := Bridge.recipe_from_book(book, r)
	r.voxel = snapshot.voxel
	r._voxel_sync = snapshot._voxel_sync
	for slot in VALID_SLOTS:
		r._voxel_sync[slot] = Wardrobe.item(r, slot)
	for key in r._voxel_sync:
		if key not in VALID_SLOTS and r.has(key):
			r._voxel_sync[key] = str(r[key])
	return r


func apply_studio_outfit(recipe: Dictionary) -> Dictionary:
	# Called inside the same session transaction as the face, paint and name.
	for slot in VALID_SLOTS:
		var gid := garment_from_recipe(recipe, slot)
		var key := _primary_dye_key(slot)
		var dye := int(recipe.get(key, 0)) if not key.is_empty() else 0
		if gid == equipped.get(slot, "") and dye == equipped_variant.get(slot, 0):
			continue
		var result := equip_garment(slot, gid, dye)
		if not result.ok:
			return result
	return {"ok": true}


static func _primary_dye_key(slot: String) -> String:
	match slot:
		"outfit": return "fabric"
		"bottom": return "bottom_color"
		"shoes": return "boots"
		"hat": return "hat_color"
		"clip": return "clip_color"
		_: return ""


static func maker_id_for_garment(garment_id: String) -> String:
	return String(GARMENT_TO_MAKER_ID.get(garment_id, garment_id))


static func slot_for_garment(garment_id: String) -> String:
	if garment_id == "base_daily":
		return "outfit"
	if garment_id == "shoes_boots":
		return "shoes"
	var mid := maker_id_for_garment(garment_id)
	for slot in VALID_SLOTS:
		var arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
		if arr.has(garment_id) or arr.has(mid):
			return slot
	return ""


func is_wearing_wetsuit() -> bool:
	return String(equipped.get("outfit", "")) in WETSUIT_IDS


func default_fallback_bottom() -> Dictionary:
	var cur_b := String(equipped.get("bottom", ""))
	if not cur_b.is_empty() and owns(cur_b, int(equipped_variant.get("bottom", 0))):
		return {"id": cur_b, "dye": int(equipped_variant.get("bottom", 0)), "design": String(worn_design.get("bottom", ""))}
	for cand in FALLBACK_BOTTOM_ORDER:
		if owns_any_variant(cand):
			var arr: Array = owned.get(cand, [0]) as Array
			return {"id": cand, "dye": int(arr[0]) if not arr.is_empty() else 0, "design": ""}
	for gid_k in owned.keys():
		var gid := String(gid_k)
		if slot_for_garment(gid) == "bottom" and owns_any_variant(gid):
			var arr2: Array = owned.get(gid, [0]) as Array
			return {"id": gid, "dye": int(arr2[0]) if not arr2.is_empty() else 0, "design": ""}
	return {"id": "", "dye": 0, "design": ""}


func equip_garment_smart(slot: String, garment_id: String, dye_idx: int = 0) -> Dictionary:
	var prev_out := String(equipped.get("outfit", ""))
	var was_dress := is_full_dress(prev_out)
	var res := equip_garment(slot, garment_id, dye_idx)
	if not bool(res.get("ok", false)):
		return res
	if slot == "outfit" and was_dress and not is_full_dress(garment_id) and String(equipped.get("bottom", "")).is_empty():
		var fb := default_fallback_bottom()
		var fb_id := String(fb.get("id", ""))
		if not fb_id.is_empty():
			equip_garment("bottom", fb_id, int(fb.get("dye", 0)))
	return res


func owns(garment_id: String, dye_idx: int = 0) -> bool:
	if garment_id.is_empty():
		return true
	if not owned.has(garment_id):
		return false
	var arr: Array = owned[garment_id] as Array
	return arr.has(clampi(dye_idx, 0, Maker.DYES.size() - 1))


func owns_any_variant(garment_id: String) -> bool:
	if garment_id.is_empty():
		return true
	var arr: Array = owned.get(garment_id, []) as Array
	return not arr.is_empty()


func grant_garment(garment_id: String, dye_idx: int = 0) -> bool:
	var slot := slot_for_garment(garment_id)
	if slot.is_empty():
		return false
	var dv := clampi(dye_idx, 0, Maker.DYES.size() - 1)
	var arr: Array = (owned.get(garment_id, []) as Array).duplicate()
	if not arr.has(dv):
		arr.append(dv)
		arr.sort()
		owned[garment_id] = arr
	return true


func equip_garment(slot: String, garment_id: String, dye_idx: int = 0) -> Dictionary:
	if not VALID_SLOTS.has(slot):
		return {"ok": false, "reason": "invalid_slot"}
	var dv := clampi(dye_idx, 0, Maker.DYES.size() - 1)
	if garment_id.is_empty():
		if slot == "outfit":
			garment_id = "base_daily"
		elif slot == "shoes":
			garment_id = "shoes_barefoot" if owns("shoes_barefoot", 0) else "shoes_boots"
			dv = 0
		else:
			equipped[slot] = ""
			equipped_variant[slot] = 0
			worn_design.erase(slot)
			return {"ok": true, "slot": slot, "garment_id": "", "dye": 0}
	if slot_for_garment(garment_id) != slot:
		return {"ok": false, "reason": "slot_mismatch"}
	if not owns(garment_id, dv):
		return {"ok": false, "reason": "not_owned"}
	var prev_gid := String(equipped.get(slot, ""))
	equipped[slot] = garment_id
	equipped_variant[slot] = dv
	if is_full_dress(garment_id):
		equipped["bottom"] = ""
		equipped_variant["bottom"] = 0
		worn_design.erase("bottom")
	if garment_id != prev_gid:
		worn_design.erase(slot)
	return {"ok": true, "slot": slot, "garment_id": garment_id, "dye": dv}


func set_worn_design(design_id: String, garment_id: String = "canvas_tee", explicit_slot: String = "") -> Dictionary:
	## Applies (or clears when design_id is empty) a custom pixel design on ANY owned garment
	## across all 5 designable slots (outfit / bottom / hat / shoes / back), plus starter canvas blanks!
	var g := garment_id.strip_edges()
	var target_slot := slot_for_garment(g) if not g.is_empty() else ""
	if target_slot.is_empty() and explicit_slot in DESIGNABLE_SLOTS:
		target_slot = explicit_slot
	if target_slot.is_empty():
		target_slot = "outfit"
	if target_slot not in DESIGNABLE_SLOTS:
		return {"ok": false, "reason": "slot_not_designable"}
	if design_id.is_empty():
		worn_design.erase(target_slot)
		return {"ok": true, "cleared": true, "slot": target_slot}
	if g.is_empty():
		g = String(equipped.get(target_slot, ""))
	if g.is_empty() and target_slot == "outfit":
		g = "canvas_tee"
	if g in CANVAS_GARMENTS or g == "beret_clover":
		grant_garment(g, 0)
	elif not owns_any_variant(g) and String(equipped.get(target_slot, "")) != g:
		return {"ok": false, "reason": "not_owned"}
	if String(equipped.get(target_slot, "")) != g:
		var use_dye := 0
		if owned.has(g) and not (owned[g] as Array).is_empty():
			use_dye = int((owned[g] as Array)[0])
		equipped[target_slot] = g
		equipped_variant[target_slot] = use_dye
	if g in ["canvas_dress", "dress_sundress", "dress_starcat", "dress_scholar", "dress_dragon", "dress_lady", "dress_maid", "coat_clover", "dress_whale_maid", "dress_silver_rose"]:
		# Full-set dress clears separate bottom override so signature skirt/dress hem renders cleanly!
		equipped["bottom"] = ""
		equipped_variant["bottom"] = 0
		worn_design.erase("bottom")
	worn_design[target_slot] = design_id
	return {"ok": true, "slot": target_slot, "garment_id": g, "design_id": design_id}


func clear_design_references(design_id: String) -> int:
	## Cascade cleanup when a custom design slot is deleted (Opus §4 invariant #5).
	var removed := 0
	for sk in worn_design.keys():
		if String(worn_design[sk]) == design_id:
			worn_design.erase(sk)
			removed += 1
	return removed


func apply_to_recipe(base_recipe: Dictionary, designs_mod: Variant = null) -> Dictionary:
	## Composes a live render-only ValleyCharacterMaker recipe from `base_recipe` + island closet state.
	var r := render_recipe(base_recipe if not base_recipe.is_empty() else Maker.new_recipe()).duplicate(true)
	var styles: Dictionary = (r.get("styles", {}) as Dictionary).duplicate(true)
	r["styles"] = styles
	for slot in VALID_SLOTS:
		var gid := String(equipped.get(slot, ""))
		var dv := clampi(int(equipped_variant.get(slot, 0)), 0, Maker.DYES.size() - 1)
		var arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
		var lookup_id := "" if ((slot == "outfit" and gid == "base_daily") or (slot == "shoes" and gid == "shoes_boots")) else maker_id_for_garment(gid)
		var idx := arr.find(lookup_id)
		if idx >= 0:
			r[slot] = idx
		var dk := _primary_dye_key(slot)
		if not dk.is_empty():
			r[dk] = dv
	# Layer custom pixel design across ALL 5 designable slots (outfit / bottom / hat / shoes / back)!
	if designs_mod != null and designs_mod.has_method("get_slot_by_id"):
		for ugc_slot in DESIGNABLE_SLOTS:
			var did := String(worn_design.get(ugc_slot, ""))
			if did.is_empty():
				continue
			var dslot: Dictionary = designs_mod.call("get_slot_by_id", did) as Dictionary
			if dslot.is_empty():
				continue
			var item_id := Wardrobe.item(r, ugc_slot)
			if item_id.is_empty():
				continue
			var kind_s := "p32" if String(dslot.get("kind", "s16")) == "p32" else "s16"
			var px_s := String(dslot.get("px", "")).to_lower()
			if px_s.length() == (1024 if kind_s == "p32" else 256):
				var ugc_payload := {"kind": kind_s, "px": px_s}
				var st: Dictionary = (styles.get(item_id, {}) as Dictionary).duplicate(true)
				st["ugc"] = ugc_payload
				if ugc_slot in ["outfit", "hat"]:
					var baked_px = _clothes().bake_ugc_pixel_map(r, ugc_slot, ugc_payload, Maker._palette(r))
					if not baked_px.is_empty():
						st["pixels"] = baked_px
				styles[item_id] = st
	return r


static func _sanitize_ink_hex(raw_hex: String) -> String:
	var h := raw_hex.strip_edges().trim_prefix("#").to_lower()
	if not Ink.is_rgb(h) or h.trim_suffix("0").is_empty():
		return "231918"
	return h


static func _build_chest_pixel_overlay(dslot: Dictionary, is_dress: bool = false) -> Dictionary:
	var hex_s := String(dslot.get("px", ""))
	var kind := String(dslot.get("kind", "s16"))
	var dim := 32 if kind == "p32" else 16
	if hex_s.length() < dim * dim:
		return {}
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var front_map: Dictionary = {}
	var back_map: Dictionary = {}
	var diag_map: Dictionary = {}
	var diag_left_map: Dictionary = {}
	var sit_map: Dictionary = {}
	# Stamp a crisp pixel emblem centered on front/back/diag/diag_left/sit torso
	# using valid ValleyCharacterMaker.POSES keys and { str(x + y * 48): hex_rrggbb } maps!
	var rows_h := 8 if is_dress else 6
	for py in range(rows_h):
		var sy := clampi((py * dim) / rows_h, 0, dim - 1)
		for px in range(8):
			var sx := clampi((px * dim) / 8, 0, dim - 1)
			var ch := hex_s.substr(sy * dim + sx, 1)
			var ci := clampi(("0x" + ch).hex_to_int(), 0, pal.size() - 1)
			var col_hex := _sanitize_ink_hex(String(pal[ci]))
			var fx := 20 + px
			var fy := 30 + py
			var k_center := str(fx + fy * Ink.SIZE.x)
			front_map[k_center] = col_hex
			back_map[k_center] = col_hex
			diag_map[str((fx + 1) + fy * Ink.SIZE.x)] = col_hex
			diag_left_map[str((fx - 1) + fy * Ink.SIZE.x)] = col_hex
			if py < 6:
				sit_map[k_center] = col_hex
	return {
		"front": front_map,
		"back": back_map,
		"diag": diag_map,
		"diag_left": diag_left_map,
		"sit": sit_map,
	}


static func bake_live_player_record(
	base_recipe: Dictionary,
	closet_ref: IsleCloset,
	designs_ref: Variant,
	reg: Variant,
	display_name: String,
	char_id: String = "isle_player_live"
) -> Dictionary:
	## Composes base_recipe + island closet + custom design ink into a live multi-pose character record.
	if reg == null:
		return {}
	var composed := closet_ref.apply_to_recipe(base_recipe, designs_ref) if closet_ref != null else base_recipe.duplicate(true)
	if composed.is_empty():
		composed = Maker.new_recipe()
	composed = render_recipe(composed)
	var maker := Maker.new()
	var pack: Dictionary = maker.generate(composed, char_id, display_name)
	if pack.is_empty():
		# Graceful fallback for seasonal festival hats extending Wardrobe.SLOTS["hat"] beyond Maker.OPTIONS["hat"]
		var raw_hat := int(composed.get("hat", 0))
		var hat_arr: Array = Wardrobe.SLOTS.get("hat", []) as Array
		if raw_hat >= Maker.OPTIONS["hat"].size() and raw_hat < hat_arr.size():
			var probe := composed.duplicate(true)
			probe["hat"] = 0
			var clean := Maker.read_recipe(probe)
			if not clean.is_empty():
				clean["hat"] = raw_hat
				var images: Dictionary = {}
				var rig: Dictionary = {}
				for i in range(Maker.POSES.size()):
					var slot_name: String = Maker.POSES[i]
					images[slot_name] = maker.render(clean, i, false)
					if slot_name != "back":
						images[slot_name + "_blink"] = maker.render(clean, i, true)
					if slot_name != "sit":
						var feet: Vector3i = _clothes().RIG[i]
						rig[slot_name] = [feet.x, feet.y, feet.z]
				var spec := Wardrobe.split(clean)
				spec.merge({
					"id": char_id,
					"name": display_name,
					"shortLabel": display_name.left(6),
					"rig": rig,
					"hasTail": int(clean.get("outfit", 4)) == 3,
					"hand_side": 1,
					"umbrella_ramp": Maker.umbrella_ramp_for_dye(int(clean.get("fabric", 0))),
					"anchors": {
						"hand_front_m": [0.52, 0.78, 0.28],
						"hand_side_m": [0.34, 0.78, 0.22],
						"hand_sit_m": [0.48, 0.24, 0.56],
						"head_top_row": 0,
						"sit_hip_from_bottom_px": 7.0,
					},
				})
				pack = {"spec": spec, "images": images}
	if pack.is_empty():
		return {}
	var reg_res: Dictionary = reg.register_custom_from_images(pack["spec"], pack["images"], false, false, false, pack.get("parts", {}) as Dictionary if pack.get("parts") is Dictionary else {})
	if not bool(reg_res.get("ok", false)):
		return {}
	return reg.get_character_record(char_id, true)


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	for gid_k in owned.keys():
		var gid := String(gid_k)
		if slot_for_garment(gid).is_empty():
			errs.append("unknown_garment_%s" % gid)
			continue
		var arr_v: Variant = owned[gid_k]
		if not (arr_v is Array):
			errs.append("bad_owned_list_%s" % gid)
			continue
		for dv_v in (arr_v as Array):
			var dv := int(dv_v)
			if dv < 0 or dv >= Maker.DYES.size():
				errs.append("bad_owned_dye_%s_%d" % [gid, dv])
	for sk_k in equipped.keys():
		var sk := String(sk_k)
		if not VALID_SLOTS.has(sk):
			errs.append("unknown_slot_%s" % sk)
			continue
		var egid := String(equipped[sk_k])
		var edye := int(equipped_variant.get(sk, 0))
		if edye < 0 or edye >= Maker.DYES.size():
			errs.append("bad_equipped_dye_%s_%d" % [sk, edye])
		if not egid.is_empty():
			if slot_for_garment(egid) != sk:
				errs.append("equipped_slot_mismatch_%s_%s" % [sk, egid])
			elif bootstrapped and not owns(egid, edye):
				errs.append("equipped_not_owned_%s_%s_%d" % [sk, egid, edye])
	for wk_k in worn_design.keys():
		var wk := String(wk_k)
		if not VALID_SLOTS.has(wk) or String(worn_design[wk_k]).is_empty():
			errs.append("bad_worn_design_slot_%s" % wk)
	return errs


func to_dict() -> Dictionary:
	var own_out: Dictionary = {}
	for k in owned.keys():
		own_out[String(k)] = (owned[k] as Array).duplicate()
	return {
		"owned": own_out,
		"equipped": equipped.duplicate(true),
		"equipped_variant": equipped_variant.duplicate(true),
		"worn_design": worn_design.duplicate(true),
		"bootstrapped": bootstrapped,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	var o_raw: Variant = d.get("owned", {})
	if o_raw is Dictionary:
		for k in (o_raw as Dictionary).keys():
			var gid := String(k)
			if slot_for_garment(gid).is_empty():
				continue
			var arr_v: Variant = (o_raw as Dictionary)[k]
			if arr_v is Array:
				for dv in (arr_v as Array):
					grant_garment(gid, int(dv))
	var eq_raw: Variant = d.get("equipped", {})
	if eq_raw is Dictionary:
		for sk in VALID_SLOTS:
			if (eq_raw as Dictionary).has(sk):
				equipped[sk] = String((eq_raw as Dictionary)[sk])
	var ev_raw: Variant = d.get("equipped_variant", {})
	if ev_raw is Dictionary:
		for sk in VALID_SLOTS:
			if (ev_raw as Dictionary).has(sk):
				equipped_variant[sk] = clampi(int((ev_raw as Dictionary)[sk]), 0, Maker.DYES.size() - 1)
	var wd_raw: Variant = d.get("worn_design", {})
	if wd_raw is Dictionary:
		for sk in (wd_raw as Dictionary).keys():
			var ds := String((wd_raw as Dictionary)[sk]).strip_edges()
			if VALID_SLOTS.has(String(sk)) and not ds.is_empty():
				worn_design[String(sk)] = ds
	bootstrapped = bool(d.get("bootstrapped", not owned.is_empty()))
	# Seamless forward migration for existing v5..v8 saves predating the independent "shoes" slot
	if bootstrapped:
		for sg in ["shoes_boots", "shoes_canvas", "shoes_barefoot", "back_bow", "back_cape", "back_backpack"]:
			if not owns_any_variant(sg):
				grant_garment(sg, 0)
		if String(equipped.get("shoes", "")).is_empty():
			equipped["shoes"] = "shoes_boots"
			equipped_variant["shoes"] = 0
		if not equipped.has("back"):
			equipped["back"] = ""
			equipped_variant["back"] = 0
