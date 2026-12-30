extends RefCounted
class_name IsleCloset
## Isolated island wardrobe & outfit state (Opus M5 §1.3 & §5 #2).
## Check-in and mirror edits share the island inventory. The global character registry stays independent.
## Custom design wear is layered at render time (`worn_design`) without touching `Wardrobe.normalize_styles`.

const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
static func _clothes(): return load("res://scripts/valley_character_clothes.gd")

const Bridge = Maker.VoxelBridge
const WETSUIT_IDS: Array[String] = ["wetsuit_stripe", "wetsuit_leaf"]
const FULL_DRESS_IDS: Array[String] = [
	"canvas_dress", "dress_sundress", "dress_overalls",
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
	"top_poncho", "dress_overalls", "top_scarf_knit", "top_apron_shirt", "top_cropped_jacket",
	"skirt_pleated", "pants_short", "pants_long",
	"skirt_midi", "skirt_cake", "pants_wide", "skirt_floor",
	"pants_cargo", "pants_flare", "pants_pumpkin",
	"shoes_boots", "shoes_canvas", "shoes_sandals", "shoes_barefoot",
	"shoes_mid_boots", "shoes_knee_socks",
	"shoes_snow_boots", "shoes_slippers",
	"beret_clover", "band_lace", "cap_casual", "hat_straw", "hat_beanie",
	"hat_bucket", "hat_headphones",
	"glasses_round", "glasses_sunglasses", "glasses_half_rim",
	"pin_daisy", "pin_bow", "pin_leaf",
	"back_bow", "back_cape", "back_backpack",
	"back_satchel", "back_bunny_tail",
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
var outfit_locked: bool = false # Locks entire outfit against autonomous wardrobe changes
var locked_slots: Dictionary = {} # slot (strictly in VALID_SLOTS) -> true
var bootstrapped: bool = false
var _import_errors: Array[String] = []


func _init() -> void:
	reset_fresh(0)


func reset_fresh(_seed: int = 0) -> void:
	owned.clear()
	equipped = {"outfit": "base_daily", "bottom": "", "shoes": "shoes_boots", "hat": "", "glasses": "", "clip": "", "back": ""}
	equipped_variant = {"outfit": 0, "bottom": 0, "shoes": 0, "hat": 0, "glasses": 0, "clip": 0, "back": 0}
	worn_design.clear()
	outfit_locked = false
	locked_slots.clear()
	bootstrapped = false
	_import_errors.clear()


func is_slot_locked_for_autonomy(slot: String) -> bool:
	return outfit_locked or bool(locked_slots.get(slot, false))


func set_outfit_locked(locked: bool) -> void:
	outfit_locked = locked


func toggle_slot_lock(slot: String) -> bool:
	if not VALID_SLOTS.has(slot):
		return false
	if bool(locked_slots.get(slot, false)):
		locked_slots.erase(slot)
		return false
	locked_slots[slot] = true
	return true


func set_slot_locked(slot: String, locked: bool) -> bool:
	if not VALID_SLOTS.has(slot):
		return false
	if locked:
		locked_slots[slot] = true
	else:
		locked_slots.erase(slot)
	return true


func grant_equipped_from_recipe(recipe: Dictionary) -> void:
	if recipe.is_empty():
		return
	for slot in VALID_SLOTS:
		var gid := garment_from_recipe(recipe, slot)
		if gid.is_empty() or slot_for_garment(gid) != slot:
			continue
		var dk := _primary_dye_key(slot)
		var dye := 0
		if not dk.is_empty() and recipe.has(dk):
			var dp := _parse_strict_int_val(recipe[dk])
			if bool(dp["ok"]):
				dye = clampi(int(dp["val"]), 0, Maker.DYES.size() - 1)
		_grant_garment_raw(gid, dye)


func bootstrap_from_recipe(base_recipe: Dictionary, grant_equipped: bool = false) -> void:
	# Starting clothes are an entitlement, never a grant inferred from a model
	# unless explicitly authorized by grant_equipped (developer free wardrobe check-in).
	if bootstrapped:
		return
	for gid in STARTER_GARMENTS:
		_grant_garment_raw(gid, 0)
	for cgid in CANVAS_GARMENTS:
		_grant_garment_raw(cgid, 0)
	if not base_recipe.is_empty():
		if grant_equipped:
			grant_equipped_from_recipe(base_recipe)
		for slot in VALID_SLOTS:
			var gid := garment_from_recipe(base_recipe, slot)
			var dk := _primary_dye_key(slot)
			var dye := 0
			if not dk.is_empty() and base_recipe.has(dk):
				var dp := _parse_strict_int_val(base_recipe[dk])
				if bool(dp["ok"]):
					dye = clampi(int(dp["val"]), 0, Maker.DYES.size() - 1)
			if gid.is_empty():
				if slot == "outfit":
					equipped[slot] = "base_daily"
					equipped_variant[slot] = 0
				elif slot == "shoes":
					equipped[slot] = "shoes_boots"
					equipped_variant[slot] = 0
				else:
					equipped[slot] = ""
					equipped_variant[slot] = 0
			elif owns(gid, dye):
				equipped[slot] = gid
				equipped_variant[slot] = dye
			elif owns(gid, 0):
				equipped[slot] = gid
				equipped_variant[slot] = 0
		if is_full_dress(String(equipped.get("outfit", ""))):
			equipped["bottom"] = ""
			equipped_variant["bottom"] = 0
			worn_design.erase("bottom")
	bootstrapped = true


static func all_dye_indices() -> Array[int]:
	var dyes: Array[int] = []
	for di in range(Maker.DYES.size()):
		dyes.append(di)
	return dyes


static func starter_access() -> Dictionary:
	var access := {}
	for gid in STARTER_GARMENTS:
		access[gid] = [0]
	return access


static func _add_catalog_access_id(access: Dictionary, raw_gid: String, dyes: Array[int]) -> void:
	var gid := raw_gid.strip_edges()
	if gid.is_empty():
		return
	var alias: Variant = GARMENT_TO_MAKER_ID.find_key(gid)
	if alias != null:
		gid = String(alias)
	if slot_for_garment(gid).is_empty():
		return
	if not access.has(gid):
		access[gid] = dyes.duplicate()


static func full_catalog_access(db: Variant = null) -> Dictionary:
	var dyes := all_dye_indices()
	var access: Dictionary = {}
	for gid in STARTER_GARMENTS:
		_add_catalog_access_id(access, gid, dyes)
	for gid in CANVAS_GARMENTS:
		_add_catalog_access_id(access, gid, dyes)
	for gid in WETSUIT_IDS:
		_add_catalog_access_id(access, gid, dyes)
	for gid_k in GARMENT_TO_MAKER_ID.keys():
		_add_catalog_access_id(access, String(gid_k), dyes)
	for slot in VALID_SLOTS:
		var arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
		for raw_v in arr:
			var raw_s := String(raw_v)
			if raw_s.is_empty():
				if slot == "outfit":
					_add_catalog_access_id(access, "base_daily", dyes)
				elif slot == "shoes":
					_add_catalog_access_id(access, "shoes_boots", dyes)
			else:
				_add_catalog_access_id(access, raw_s, dyes)
	if db != null:
		var by_id: Variant = db.get("garments_by_id")
		if by_id is Dictionary:
			for gid_k in (by_id as Dictionary).keys():
				_add_catalog_access_id(access, String(gid_k), dyes)
		var cm5: Variant = db.get("clothing_m5")
		if cm5 is Dictionary and (cm5 as Dictionary).get("garments") is Array:
			for gv in ((cm5 as Dictionary)["garments"] as Array):
				if gv is Dictionary:
					_add_catalog_access_id(access, String((gv as Dictionary).get("id", "")), dyes)
		var items_v: Variant = db.get("items")
		if items_v is Dictionary:
			for item_k in (items_v as Dictionary).keys():
				_add_catalog_access_id(access, String(item_k), dyes)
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
	var gl := garment_from_recipe(current, "glasses")
	if access.get(gl, []).is_empty():
		gl = ""
		for gid_gl: String in Wardrobe.SLOTS.glasses:
			if not access.get(gid_gl, []).is_empty():
				gl = gid_gl
				break
	if not gl.is_empty():
		choices.pin[2] = gl
		if choices.pin.has(1):
			choices.pin[3] = clip
	return choices


static func sync_studio_outfit(recipe: Dictionary, book: Bridge.PaintBook, original: Dictionary, choices: Dictionary, access: Dictionary) -> void:
	for slot in VALID_SLOTS:
		var layer := "top" if slot == "outfit" else ("pin" if slot in ["clip", "glasses"] else slot)
		var idx: int = book.settings[layer]
		var gid: String = choices[layer].get(idx, "")
		if slot == "glasses":
			if idx >= 2:
				if book.glasses_id in Wardrobe.SLOTS.glasses and not access.get(book.glasses_id, []).is_empty():
					gid = book.glasses_id
				else:
					gid = String(choices.pin.get(2, "glasses_round"))
				book.glasses_id = gid
				recipe.voxel.glasses_id = gid
			else:
				gid = ""
		elif slot == "clip":
			if (idx % 2) == 1:
				if book.clip_id in Wardrobe.SLOTS.clip and not access.get(book.clip_id, []).is_empty():
					gid = book.clip_id
				book.clip_id = gid
				recipe.voxel.clip_id = gid
			else:
				gid = ""
		var mid := maker_id_for_garment(gid)
		var lookup := "" if mid in ["shoes_boots", "base_daily"] else mid
		recipe[slot] = Wardrobe.SLOTS[slot].find(lookup)
		recipe._voxel_sync[slot] = Wardrobe.item(recipe, slot)
		var dye_key := _primary_dye_key(slot)
		if not dye_key.is_empty():
			var cur_hex := book.clip_dye if slot == "clip" else String(book.dyes.get(layer, ""))
			var book_dye := Bridge.MAKER_DYE_HEX.find(cur_hex.strip_edges().trim_prefix("#").to_lower())
			var dye := 0
			if not gid.is_empty() and book_dye > 0 and (book_dye in access.get(gid, [])):
				dye = book_dye
			else:
				dye = int(original.get(dye_key, 0)) if gid == garment_from_recipe(original, slot) else 0
				if not gid.is_empty() and not dye in access[gid]:
					dye = int(access[gid][0])
			recipe[dye_key] = dye
			recipe._voxel_sync[dye_key] = str(dye)
			# Changing cuts clears the paint book's dye. Restore the owned
			# variant without replacing hand-painted overlays.
			if slot == "clip":
				book.clip_dye = Bridge.MAKER_DYE_HEX[dye]
				recipe.voxel.clip_dye = book.clip_dye
			elif dye > 0:
				if String(book.dyes.get(layer, "")) != Bridge.MAKER_DYE_HEX[dye]:
					book.dyes[layer] = Bridge.MAKER_DYE_HEX[dye]
					recipe.voxel.dyes[layer] = book.dyes[layer]
					book.rebuild(layer)
			elif book.dyes.has(layer):
				book.dyes.erase(layer)
				recipe.voxel.dyes.erase(layer)
				book.rebuild(layer)


static func _parse_strict_int_val(raw: Variant) -> Dictionary:
	if raw is int:
		return {"ok": true, "val": int(raw)}
	if raw is float:
		var fv := float(raw)
		if not is_nan(fv) and not is_inf(fv) and fv == floor(fv):
			return {"ok": true, "val": int(fv)}
	return {"ok": false, "val": 0}


static func permits_studio_outfit(r: Dictionary, access: Dictionary) -> bool:
	var slot_dyes: Dictionary = {}
	for slot in VALID_SLOTS:
		var gid := garment_from_recipe(r, slot)
		var dk := _primary_dye_key(slot)
		var dye := 0
		if not dk.is_empty() and r.has(dk):
			var parsed := _parse_strict_int_val(r[dk])
			if not bool(parsed["ok"]):
				return false
			dye = int(parsed["val"])
			if dye < 0 or dye >= Maker.DYES.size():
				return false
		slot_dyes[slot] = dye
		if gid.is_empty():
			if dye != 0:
				return false
			continue
		if not (dye in access.get(gid, [])):
			return false
	# A preset or imported book may carry a different mesh or unowned dye under a legal ID.
	if r.has("voxel"):
		var vox_v: Variant = r["voxel"]
		if not (vox_v is Dictionary):
			return false
		var vox := vox_v as Dictionary
		var settings_v: Variant = vox.get("settings", {})
		if not (settings_v is Dictionary):
			return false
		var settings := settings_v as Dictionary
		var dyes_v: Variant = vox.get("dyes", {})
		if vox.has("dyes") and not (dyes_v is Dictionary):
			return false
		var vox_dyes: Dictionary = (dyes_v as Dictionary) if (dyes_v is Dictionary) else {}
		for layer: String in STUDIO_LAYERS:
			var slot := "outfit" if layer == "top" else layer
			var idx_p := _parse_strict_int_val(settings.get(layer, -1))
			if not bool(idx_p["ok"]):
				return false
			var idx := int(idx_p["val"])
			var gid := garment_from_recipe(r, slot)
			if gid.is_empty():
				var empty_i := int(Bridge.P.Wardrobe.EMPTY.get(layer, 0))
				var sig_extra := int(Bridge.OUTFIT_SIGNATURE_EXTRAS.get(Wardrobe.item(r, "outfit"), {}).get("bottom", -2))
				if idx != empty_i and not (layer == "bottom" and idx == sig_extra):
					return false
			else:
				var ids: Dictionary = STUDIO_LAYERS[layer]
				var mid := maker_id_for_garment(gid)
				if not ids.has(mid) or int(ids[mid]) != idx:
					return false
			if vox_dyes.has(layer):
				var got_hex := String(vox_dyes[layer]).strip_edges().trim_prefix("#").to_lower()
				if not got_hex.is_empty():
					var expected_dye := int(slot_dyes.get(slot, 0))
					var expected_hex := String(Bridge.MAKER_DYE_HEX[expected_dye]).to_lower()
					if got_hex != expected_hex:
						return false
		var pin_p := _parse_strict_int_val(settings.get("pin", 0))
		if not bool(pin_p["ok"]):
			return false
		var pin_idx := int(pin_p["val"])
		if pin_idx < 0 or pin_idx > 3:
			return false
		var has_clip := (pin_idx % 2) == 1
		var has_glasses := pin_idx >= 2
		var clip_gid := garment_from_recipe(r, "clip")
		var glasses_gid := garment_from_recipe(r, "glasses")
		if has_clip:
			if clip_gid.is_empty() or String(vox.get("clip_id", "pin_clover")) != clip_gid:
				return false
			var got_cd := String(vox.get("clip_dye", "")).strip_edges().trim_prefix("#").to_lower()
			var exp_cd := String(Bridge.MAKER_DYE_HEX[int(slot_dyes.get("clip", 0))]).to_lower()
			if not got_cd.is_empty() and got_cd != exp_cd:
				return false
		elif not clip_gid.is_empty():
			return false
		if has_glasses:
			if glasses_gid.is_empty() or String(vox.get("glasses_id", "glasses_round")) != glasses_gid:
				return false
		elif not glasses_gid.is_empty():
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
	# Atomic: pre-validate ALL slots before mutating equipped state!
	var changes: Array[Dictionary] = []
	for slot in VALID_SLOTS:
		var gid := garment_from_recipe(recipe, slot)
		var key := _primary_dye_key(slot)
		var dye := 0
		if not key.is_empty() and recipe.has(key):
			var dp := _parse_strict_int_val(recipe[key])
			if not bool(dp["ok"]):
				return {"ok": false, "reason": "invalid_dye"}
			dye = int(dp["val"])
			if dye < 0 or dye >= Maker.DYES.size():
				return {"ok": false, "reason": "invalid_dye"}
		var target_gid := gid
		var target_dye := dye
		if target_gid.is_empty():
			if slot == "outfit":
				target_gid = "base_daily"
			elif slot == "shoes":
				target_gid = "shoes_barefoot" if owns("shoes_barefoot", 0) else "shoes_boots"
				target_dye = 0
		if not target_gid.is_empty():
			if slot_for_garment(target_gid) != slot:
				return {"ok": false, "reason": "slot_mismatch"}
			if not owns(target_gid, target_dye):
				return {"ok": false, "reason": "not_owned"}
		if gid == equipped.get(slot, "") and dye == int(equipped_variant.get(slot, 0)):
			continue
		changes.append({"slot": slot, "gid": gid, "dye": dye})
	for ch in changes:
		var result := equip_garment(String(ch["slot"]), String(ch["gid"]), int(ch["dye"]))
		if not bool(result.get("ok", false)):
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


func _grant_garment_raw(garment_id: String, dye_idx: int = 0) -> bool:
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


func ensure_equipped_owned() -> void:
	## Grants all non-empty equipped garments (e.g. default base_daily / shoes_boots) into owned
	## and marks the closet bootstrapped so validate_state() always holds after first purchase.
	for sk in VALID_SLOTS:
		var egid := String(equipped.get(sk, ""))
		if egid.is_empty() or slot_for_garment(egid) != sk:
			continue
		var edye := clampi(int(equipped_variant.get(sk, 0)), 0, Maker.DYES.size() - 1)
		if not owns(egid, edye):
			_grant_garment_raw(egid, edye)
	bootstrapped = true


func grant_garment(garment_id: String, dye_idx: int = 0) -> bool:
	if slot_for_garment(garment_id).is_empty():
		return false
	if not bootstrapped:
		var need_eq_seed := owned.is_empty()
		if not need_eq_seed:
			for sk in VALID_SLOTS:
				var egid := String(equipped.get(sk, ""))
				if not egid.is_empty() and slot_for_garment(egid) == sk:
					var edye := clampi(int(equipped_variant.get(sk, 0)), 0, Maker.DYES.size() - 1)
					if not owns(egid, edye):
						need_eq_seed = true
						break
		if need_eq_seed:
			ensure_equipped_owned()
	return _grant_garment_raw(garment_id, dye_idx)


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
	## across all 5 designable slots (outfit / bottom / hat / shoes / back) — NEVER auto-grants unpaid boutique clothes!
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
			g = "base_daily"
	if g.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	if slot_for_garment(g) != target_slot:
		return {"ok": false, "reason": "slot_mismatch"}
	if g in WETSUIT_IDS:
		return {"ok": false, "reason": "cannot_design_wetsuit"}
	if target_slot == "bottom" and is_full_dress(String(equipped.get("outfit", ""))):
		return {"ok": false, "reason": "full_dress_active"}
	if g in CANVAS_GARMENTS and not owns_any_variant(g):
		grant_garment(g, 0)
	if not owns_any_variant(g):
		return {"ok": false, "reason": "not_owned"}
	if String(equipped.get(target_slot, "")) != g:
		var use_dye := 0
		if owned.has(g) and not (owned[g] as Array).is_empty():
			use_dye = int((owned[g] as Array)[0])
		equipped[target_slot] = g
		equipped_variant[target_slot] = use_dye
	if is_full_dress(g):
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


func apply_to_recipe(base_recipe: Dictionary, designs_mod: Variant = null, include_legacy_pixels: bool = false) -> Dictionary:
	## Composes a live render-only ValleyCharacterMaker recipe from `base_recipe` + island closet state.
	## Skips expensive 14-28x 2D sprite pixel diffing (`bake_ugc_pixel_map`) when the 3D voxel rig is primary!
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
				if include_legacy_pixels and ugc_slot in ["outfit", "hat"]:
					var r_legacy := r.duplicate(false)
					r_legacy.erase("voxel")
					var baked_px = _clothes().bake_ugc_pixel_map(r_legacy, ugc_slot, ugc_payload, Maker._palette(r))
					if not baked_px.is_empty():
						st["pixels"] = baked_px
				styles[item_id] = st
	return r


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
	var composed := closet_ref.apply_to_recipe(base_recipe, designs_ref, false) if closet_ref != null else base_recipe.duplicate(true)
	if composed.is_empty():
		composed = Maker.new_recipe()
	composed = render_recipe(composed)
	if reg.has_method("register_runtime_recipe"):
		var fast_res: Dictionary = reg.register_runtime_recipe(composed, char_id, display_name)
		if bool(fast_res.get("ok", false)):
			return reg.get_character_record(char_id, true)
	var maker := Maker.new()
	var pack: Dictionary = maker.generate(composed, char_id, display_name)
	if pack.is_empty():
		return {}
	var reg_res: Dictionary = reg.register_custom_from_images(pack["spec"], pack["images"], false, false, false, pack.get("parts", {}) as Dictionary if pack.get("parts") is Dictionary else {})
	if not bool(reg_res.get("ok", false)):
		return {}
	return reg.get_character_record(char_id, true)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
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
			var dv_p := _parse_strict_int_val(dv_v)
			if not bool(dv_p["ok"]) or int(dv_p["val"]) < 0 or int(dv_p["val"]) >= Maker.DYES.size():
				errs.append("bad_owned_dye_%s" % gid)
	for sk_k in equipped.keys():
		var sk := String(sk_k)
		if not VALID_SLOTS.has(sk):
			errs.append("unknown_slot_%s" % sk)
			continue
		var egid := String(equipped[sk_k])
		var edye := int(equipped_variant.get(sk, 0))
		if edye < 0 or edye >= Maker.DYES.size():
			errs.append("bad_equipped_dye_%s_%d" % [sk, edye])
		if sk == "outfit" and egid.is_empty():
			errs.append("empty_equipped_outfit")
			continue
		if not egid.is_empty():
			if slot_for_garment(egid) != sk:
				errs.append("equipped_slot_mismatch_%s_%s" % [sk, egid])
			elif bootstrapped and not owns(egid, edye):
				errs.append("equipped_not_owned_%s_%s_%d" % [sk, egid, edye])
			elif not bootstrapped and (not owned.is_empty() or not (egid in STARTER_GARMENTS or egid in CANVAS_GARMENTS) or edye != 0):
				if not owns(egid, edye):
					errs.append("equipped_not_owned_%s_%s_%d" % [sk, egid, edye])
	for wk_k in worn_design.keys():
		var wk := String(wk_k)
		if not DESIGNABLE_SLOTS.has(wk) or String(worn_design[wk_k]).is_empty():
			errs.append("bad_worn_design_slot_%s" % wk)
		elif String(equipped.get(wk, "")).is_empty():
			errs.append("dangling_worn_design_empty_slot_%s" % wk)
	for lk_k in locked_slots.keys():
		if not (lk_k is String):
			errs.append("invalid_locked_slot_key_type")
			continue
		var lk := String(lk_k)
		if not VALID_SLOTS.has(lk):
			errs.append("unknown_locked_slot_%s" % lk)
			continue
		var lv: Variant = locked_slots[lk_k]
		if not (lv is bool):
			errs.append("invalid_locked_slot_val_%s" % lk)
	return errs


func to_dict() -> Dictionary:
	var own_out: Dictionary = {}
	for k in owned.keys():
		own_out[String(k)] = (owned[k] as Array).duplicate()
	var out: Dictionary = {
		"owned": own_out,
		"equipped": equipped.duplicate(true),
		"equipped_variant": equipped_variant.duplicate(true),
		"worn_design": worn_design.duplicate(true),
		"bootstrapped": bootstrapped,
	}
	if outfit_locked:
		out["outfit_locked"] = true
	if not locked_slots.is_empty():
		var locked_list: Array[String] = []
		for lk_k in locked_slots.keys():
			var lk := String(lk_k)
			if VALID_SLOTS.has(lk) and bool(locked_slots[lk_k]) and not locked_list.has(lk):
				locked_list.append(lk)
		locked_list.sort()
		if not locked_list.is_empty():
			out["locked_slots"] = locked_list
	return out


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	if d.is_empty():
		return
	if d.has("owned"):
		var o_raw: Variant = d["owned"]
		if not (o_raw is Dictionary):
			_import_errors.append("invalid_owned_type")
		else:
			for k in (o_raw as Dictionary).keys():
				var gid := String(k)
				if slot_for_garment(gid).is_empty():
					_import_errors.append("unknown_garment_%s" % gid)
					continue
				var arr_v: Variant = (o_raw as Dictionary)[k]
				if not (arr_v is Array):
					_import_errors.append("bad_owned_list_%s" % gid)
					continue
				for dv_v in (arr_v as Array):
					var dv_p := _parse_strict_int_val(dv_v)
					if not bool(dv_p["ok"]) or int(dv_p["val"]) < 0 or int(dv_p["val"]) >= Maker.DYES.size():
						_import_errors.append("bad_owned_dye_%s" % gid)
						continue
					_grant_garment_raw(gid, int(dv_p["val"]))
	if d.has("equipped"):
		var eq_raw: Variant = d["equipped"]
		if not (eq_raw is Dictionary):
			_import_errors.append("invalid_equipped_type")
		else:
			for sk_v in (eq_raw as Dictionary).keys():
				var sk := String(sk_v)
				if not VALID_SLOTS.has(sk):
					_import_errors.append("unknown_slot_%s" % sk)
					continue
				var val_v: Variant = (eq_raw as Dictionary)[sk_v]
				if not (val_v is String):
					_import_errors.append("invalid_equipped_value_%s" % sk)
					continue
				equipped[sk] = String(val_v)
	if d.has("equipped_variant"):
		var ev_raw: Variant = d["equipped_variant"]
		if not (ev_raw is Dictionary):
			_import_errors.append("invalid_equipped_variant_type")
		else:
			for sk_v in (ev_raw as Dictionary).keys():
				var sk := String(sk_v)
				if not VALID_SLOTS.has(sk):
					_import_errors.append("unknown_variant_slot_%s" % sk)
					continue
				var dv_p := _parse_strict_int_val((ev_raw as Dictionary)[sk_v])
				if not bool(dv_p["ok"]) or int(dv_p["val"]) < 0 or int(dv_p["val"]) >= Maker.DYES.size():
					_import_errors.append("bad_equipped_dye_%s" % sk)
					continue
				equipped_variant[sk] = int(dv_p["val"])
	if d.has("worn_design"):
		var wd_raw: Variant = d["worn_design"]
		if not (wd_raw is Dictionary):
			_import_errors.append("invalid_worn_design_type")
		else:
			for sk_v in (wd_raw as Dictionary).keys():
				var sk := String(sk_v)
				var dv_v: Variant = (wd_raw as Dictionary)[sk_v]
				if not (dv_v is String):
					_import_errors.append("invalid_worn_design_val_%s" % sk)
					continue
				var ds := String(dv_v).strip_edges()
				if not DESIGNABLE_SLOTS.has(sk) or ds.is_empty():
					_import_errors.append("bad_worn_design_slot_%s" % sk)
					continue
				worn_design[sk] = ds
	if d.has("outfit_locked"):
		var ol_v: Variant = d["outfit_locked"]
		if ol_v is bool:
			outfit_locked = bool(ol_v)
		else:
			_import_errors.append("invalid_outfit_locked_type")
	if d.has("locked_slots"):
		var ls_raw: Variant = d["locked_slots"]
		if ls_raw is Array:
			var seen_ls: Dictionary = {}
			for el in (ls_raw as Array):
				if not (el is String):
					_import_errors.append("invalid_locked_slot_entry_type")
					continue
				var sl_s := String(el)
				if not VALID_SLOTS.has(sl_s):
					_import_errors.append("unknown_locked_slot_%s" % sl_s)
					continue
				if seen_ls.has(sl_s):
					_import_errors.append("duplicate_locked_slot_%s" % sl_s)
					continue
				seen_ls[sl_s] = true
				locked_slots[sl_s] = true
		elif ls_raw is Dictionary:
			for lk_v in (ls_raw as Dictionary).keys():
				if not (lk_v is String):
					_import_errors.append("invalid_locked_slot_key_type")
					continue
				var sl_k := String(lk_v)
				if not VALID_SLOTS.has(sl_k):
					_import_errors.append("unknown_locked_slot_%s" % sl_k)
					continue
				var lv_v: Variant = (ls_raw as Dictionary)[lk_v]
				if not (lv_v is bool):
					_import_errors.append("invalid_locked_slot_val_%s" % sl_k)
					continue
				if bool(lv_v):
					locked_slots[sl_k] = true
		else:
			_import_errors.append("invalid_locked_slots_type")
	if d.has("bootstrapped"):
		var bs_v: Variant = d["bootstrapped"]
		if bs_v is bool:
			bootstrapped = bool(bs_v)
		else:
			_import_errors.append("invalid_bootstrapped_type")
			bootstrapped = not owned.is_empty()
	else:
		bootstrapped = not owned.is_empty()
	# Seamless forward migration for existing v5..v8 starter-bootstrapped saves predating newer starter silhouettes
	if bootstrapped and owns_any_variant("tee_stripe") and owns_any_variant("hoodie_casual") and owns_any_variant("beret_clover") and owns_any_variant("pin_daisy"):
		for sg in [
			"shoes_boots", "shoes_canvas", "shoes_barefoot", "back_bow", "back_cape", "back_backpack",
			"top_poncho", "dress_overalls", "top_scarf_knit", "top_apron_shirt", "top_cropped_jacket",
			"pants_cargo", "pants_flare", "pants_pumpkin",
			"shoes_snow_boots", "shoes_slippers",
			"hat_bucket", "hat_headphones",
			"glasses_sunglasses", "glasses_half_rim",
			"back_satchel", "back_bunny_tail",
		]:
			if not owns_any_variant(sg):
				_grant_garment_raw(sg, 0)
		for cgid in CANVAS_GARMENTS:
			if not owns_any_variant(cgid):
				_grant_garment_raw(cgid, 0)
	if bootstrapped:
		if String(equipped.get("shoes", "")).is_empty():
			equipped["shoes"] = "shoes_boots"
			equipped_variant["shoes"] = 0
		if not equipped.has("back"):
			equipped["back"] = ""
			equipped_variant["back"] = 0
