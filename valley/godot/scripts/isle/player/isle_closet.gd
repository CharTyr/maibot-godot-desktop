extends RefCounted
class_name IsleCloset
## Isolated island wardrobe & outfit state (Opus M5 §1.3 & §5 #2).
## One-way reads from ValleyCharacterWardrobe/Studio preset on bootstrap — NEVER mutates global character registry!
## Custom design wear is layered at render time (`worn_design`) without touching `Wardrobe.normalize_styles`.

const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")

const WETSUIT_IDS: Array[String] = ["wetsuit_stripe", "wetsuit_leaf"]
const VALID_SLOTS: Array[String] = ["outfit", "bottom", "hat", "glasses", "clip"]
const STARTER_GARMENTS: Array[String] = [
	"coat_post", "coat_check", "coat_school", "dress_whale", "base_daily",
	"skirt_pleated", "pants_short", "pants_long",
	"beret_clover", "band_lace",
	"glasses_round",
	"pin_daisy", "pin_bow", "pin_leaf", "pin_star",
]

var owned: Dictionary = {} # garment_id -> Array[int] (sorted unique dye indices 0..8)
var equipped: Dictionary = {} # slot -> garment_id ("" for empty except outfit uses "base_daily")
var equipped_variant: Dictionary = {} # slot -> int (0..8 dye index)
var worn_design: Dictionary = {} # slot -> design_id ("" if none)
var bootstrapped: bool = false


func _init() -> void:
	reset_fresh()


func reset_fresh() -> void:
	owned.clear()
	equipped = {"outfit": "base_daily", "bottom": "", "hat": "", "glasses": "", "clip": ""}
	equipped_variant = {"outfit": 0, "bottom": 0, "hat": 0, "glasses": 0, "clip": 0}
	worn_design.clear()
	bootstrapped = false


func bootstrap_from_recipe(base_recipe: Dictionary) -> void:
	## One-way bootstrap from player's studio preset into isolated island closet.
	for slot_k in VALID_SLOTS:
		if not equipped.has(slot_k):
			equipped[slot_k] = "base_daily" if slot_k == "outfit" else ""
		if not equipped_variant.has(slot_k):
			equipped_variant[slot_k] = 0
	for gid in STARTER_GARMENTS:
		grant_garment(gid, 0)
	if not base_recipe.is_empty():
		for slot in VALID_SLOTS:
			var sl_arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
			var idx := clampi(int(base_recipe.get(slot, 0)), 0, maxi(0, sl_arr.size() - 1))
			var gid := String(sl_arr[idx]) if not sl_arr.is_empty() else ""
			if slot == "outfit" and gid.is_empty():
				gid = "base_daily"
			var dye_k := _primary_dye_key(slot)
			var dv := clampi(int(base_recipe.get(dye_k, 0)), 0, Maker.DYES.size() - 1) if not dye_k.is_empty() else 0
			equipped[slot] = gid
			equipped_variant[slot] = dv
			if not gid.is_empty():
				grant_garment(gid, dv)
	bootstrapped = true


static func _primary_dye_key(slot: String) -> String:
	match slot:
		"outfit": return "fabric"
		"bottom": return "bottom_color"
		"hat": return "hat_color"
		"clip": return "clip_color"
		_: return ""


static func slot_for_garment(garment_id: String) -> String:
	if garment_id == "base_daily":
		return "outfit"
	for slot in VALID_SLOTS:
		var arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
		if arr.has(garment_id):
			return slot
	return ""


func is_wearing_wetsuit() -> bool:
	return String(equipped.get("outfit", "")) in WETSUIT_IDS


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
		else:
			equipped[slot] = ""
			equipped_variant[slot] = 0
			worn_design.erase(slot)
			return {"ok": true, "slot": slot, "garment_id": "", "dye": 0}
	if slot_for_garment(garment_id) != slot:
		return {"ok": false, "reason": "slot_mismatch"}
	if not owns(garment_id, dv):
		return {"ok": false, "reason": "not_owned"}
	equipped[slot] = garment_id
	equipped_variant[slot] = dv
	if garment_id not in ["canvas_tee", "canvas_dress"]:
		worn_design.erase(slot)
	return {"ok": true, "slot": slot, "garment_id": garment_id, "dye": dv}


func set_worn_design(design_id: String, garment_id: String = "canvas_tee") -> Dictionary:
	if design_id.is_empty():
		worn_design.erase("outfit")
		return {"ok": true, "cleared": true}
	var g := garment_id if garment_id in ["canvas_tee", "canvas_dress"] else "canvas_tee"
	grant_garment(g, 0)
	equipped["outfit"] = g
	equipped_variant["outfit"] = 0
	worn_design["outfit"] = design_id
	return {"ok": true, "garment_id": g, "design_id": design_id}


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
	var r := base_recipe.duplicate(true)
	if r.is_empty():
		r = Maker.new_recipe()
	var styles: Dictionary = (r.get("styles", {}) as Dictionary).duplicate(true)
	r["styles"] = styles
	for slot in VALID_SLOTS:
		var gid := String(equipped.get(slot, ""))
		var dv := clampi(int(equipped_variant.get(slot, 0)), 0, Maker.DYES.size() - 1)
		var arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
		var lookup_id := "" if (slot == "outfit" and gid == "base_daily") else gid
		var idx := arr.find(lookup_id)
		if idx >= 0:
			r[slot] = idx
		var dk := _primary_dye_key(slot)
		if not dk.is_empty():
			r[dk] = dv
	# Layer custom pixel design directly onto outfit chest via native Ink `styles[id].pixels`!
	var did := String(worn_design.get("outfit", ""))
	if not did.is_empty() and designs_mod != null and designs_mod.has_method("get_slot_by_id"):
		var dslot: Dictionary = designs_mod.call("get_slot_by_id", did) as Dictionary
		if not dslot.is_empty():
			var out_id := Wardrobe.item(r, "outfit")
			var px_map := _build_chest_pixel_overlay(dslot)
			if not px_map.is_empty():
				var st: Dictionary = (styles.get(out_id, {}) as Dictionary).duplicate(true)
				st["pixels"] = px_map
				styles[out_id] = st
	return r


static func _build_chest_pixel_overlay(dslot: Dictionary) -> Dictionary:
	var hex_s := String(dslot.get("px", ""))
	var kind := String(dslot.get("kind", "s16"))
	var dim := 32 if kind == "p32" else 16
	if hex_s.length() < dim * dim:
		return {}
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var front_dots: Array = []
	var back_dots: Array = []
	# Stamp a crisp 8x8 pixel emblem centered on front/back torso (x=20..27, y=31..38)
	var step := dim / 8
	for py in range(8):
		for px in range(8):
			var sx := px * step
			var sy := py * step
			var ch := hex_s.substr(sy * dim + sx, 1)
			var ci := clampi(("0x" + ch).hex_to_int(), 0, pal.size() - 1)
			var col_hex := String(pal[ci]).trim_prefix("#").to_lower()
			front_dots.append([20 + px, 31 + py, col_hex])
			back_dots.append([20 + px, 31 + py, col_hex])
	return {"front": front_dots, "back": back_dots}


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
	bootstrapped = bool(d.get("bootstrapped", false))
