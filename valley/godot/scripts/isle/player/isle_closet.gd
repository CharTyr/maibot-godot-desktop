extends RefCounted
class_name IsleCloset
## Isolated island wardrobe & outfit state (Opus M5 §1.3 & §5 #2).
## One-way reads from ValleyCharacterWardrobe/Studio preset on bootstrap — NEVER mutates global character registry!
## Custom design wear is layered at render time (`worn_design`) without touching `Wardrobe.normalize_styles`.

const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Clothes = preload("res://scripts/valley_character_clothes.gd")
const Ink = preload("res://scripts/valley_character_ink.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")

const WETSUIT_IDS: Array[String] = ["wetsuit_stripe", "wetsuit_leaf"]
const VALID_SLOTS: Array[String] = ["outfit", "bottom", "shoes", "hat", "glasses", "clip", "back"]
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
	## One-way bootstrap from player's studio preset into isolated island closet.
	for slot_k in VALID_SLOTS:
		if not equipped.has(slot_k):
			equipped[slot_k] = "base_daily" if slot_k == "outfit" else ("shoes_boots" if slot_k == "shoes" else "")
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
			elif slot == "shoes" and gid.is_empty():
				gid = "shoes_boots"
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
	equipped[slot] = garment_id
	equipped_variant[slot] = dv
	if garment_id in ["canvas_dress", "dress_sundress", "dress_starcat", "dress_scholar", "dress_dragon", "dress_lady", "dress_maid", "coat_clover", "dress_whale_maid"]:
		equipped["bottom"] = ""
		equipped_variant["bottom"] = 0
	if garment_id not in ["canvas_tee", "canvas_dress", "canvas_coat", "canvas_cap", "beret_clover"]:
		worn_design.erase(slot)
	return {"ok": true, "slot": slot, "garment_id": garment_id, "dye": dv}


func set_worn_design(design_id: String, garment_id: String = "canvas_tee") -> Dictionary:
	var target_slot := "hat" if garment_id in ["canvas_cap", "beret_clover"] else "outfit"
	if design_id.is_empty():
		worn_design.erase(target_slot)
		return {"ok": true, "cleared": true, "slot": target_slot}
	var g := garment_id if garment_id in ["canvas_tee", "canvas_dress", "canvas_coat", "canvas_cap", "beret_clover"] else "canvas_tee"
	grant_garment(g, 0)
	equipped[target_slot] = g
	equipped_variant[target_slot] = 0
	if g == "canvas_dress":
		# 一体式自制连衣裙自动卸下独立短裤/百褶裙覆盖层，确保整条定制裙摆完整呈现!
		equipped["bottom"] = ""
		equipped_variant["bottom"] = 0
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
	var r := base_recipe.duplicate(true)
	if r.is_empty():
		r = Maker.new_recipe()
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
	# Layer custom pixel design across ALL 7 poses + moving sleeves via 360° cylindrical UV surface projection!
	if designs_mod != null and designs_mod.has_method("get_slot_by_id"):
		for ugc_slot in ["outfit", "hat"]:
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
				var baked_px := Clothes.bake_ugc_pixel_map(r, ugc_slot, ugc_payload, Maker._palette(r))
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
						var feet: Vector3i = Clothes.RIG[i]
						rig[slot_name] = [feet.x, feet.y, feet.z]
				var spec := Wardrobe.split(clean)
				spec.merge({
					"id": char_id,
					"name": display_name,
					"shortLabel": display_name.left(6),
					"rig": rig,
					"hasTail": int(clean.get("outfit", 4)) == 3,
					"hand_side": 1,
					"umbrella_ramp": "fabric_teal",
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
