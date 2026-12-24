extends RefCounted
class_name IsleFoodEcology
## Plant & Food Ecology Engine (maivalley-gameplay.md §6):
## - Live caught fish/bugs/sea creatures NEVER spoil in pockets or storage.
## - Processing live fish / edible sea creatures into fresh ingredients (`ing_fresh_fish_fillet`,
##   `ing_fresh_seafood_meat`) starts their shelf-life clock.
## - Per-category shelf life (running time ONLY; NEVER advances while game is closed):
##     * raw (24h, fridge 4.0x)     * dish (48h, fridge 3.5x)
##     * produce (72h, fridge 3.0x) * shelf_stable (permanent)
## - Same-state stacking with exact per-unit remaining seconds (`meta["fresh_u"]`) & FIFO consumption.
## - Gentle temporary food buffs on eating fresh meals; spoiled food converts to compost or fish bait.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

const TIER_RAW := "raw"
const TIER_DISH := "dish"
const TIER_PRODUCE := "produce"
const TIER_SHELF := "shelf_stable"

const LIFE_RAW_SEC := 86400       # 24h running
const LIFE_DISH_SEC := 172800     # 48h running
const LIFE_PRODUCE_SEC := 259200  # 72h running

const FRIDGE_MULT_RAW := 4.0
const FRIDGE_MULT_DISH := 3.5
const FRIDGE_MULT_PRODUCE := 3.0

const STATE_FRESH := "fresh"
const STATE_AGING := "aging"
const STATE_STALE := "stale"

const RAW_ITEM_IDS := {
	"ing_fresh_fish_fillet": true,
	"ing_fresh_seafood_meat": true,
	"manila_clam": true,
	"forage_pine_mushroom": true,
	"forage_chanterelle": true,
	"forage_moss_cap": true,
}

const SHELF_STABLE_DISH_IDS := {
	"dish_apple_jam": true,
	"dish_peach_jelly": true,
	"dish_coconut_cookies": true,
	"dish_coffee_shortbread": true,
}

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

# Active gentle temporary food buff (runtime only, zero penalty when absent)
var active_buff: Dictionary = {} # {id, label, speed_mult, effort_mult, remaining_sec}
var _accum_ambient_sec: float = 0.0
var _accum_fridge_raw_sec: float = 0.0
var _accum_fridge_dish_sec: float = 0.0
var _accum_fridge_produce_sec: float = 0.0


func reset_runtime() -> void:
	active_buff.clear()
	_accum_ambient_sec = 0.0
	_accum_fridge_raw_sec = 0.0
	_accum_fridge_dish_sec = 0.0
	_accum_fridge_produce_sec = 0.0


static func get_freshness_tier(item_id: String, db: IsleContentDBScript = null) -> String:
	if item_id.is_empty():
		return TIER_SHELF
	if RAW_ITEM_IDS.has(item_id):
		return TIER_RAW
	if SHELF_STABLE_DISH_IDS.has(item_id):
		return TIER_SHELF
	if item_id == "cafe_takeout_coffee" or item_id.begins_with("dish_"):
		return TIER_DISH
	if item_id.begins_with("fruit_") or item_id.begins_with("crop_") or item_id == "forage_wild_berry":
		return TIER_PRODUCE
	if db != null and db.has_item(item_id):
		if db.item_has_tag(item_id, "fresh_raw"):
			return TIER_RAW
		if db.item_has_tag(item_id, "dish"):
			return TIER_DISH
		var cat := db.get_item_category(item_id)
		if cat == "fruit" or cat == "crop":
			return TIER_PRODUCE
	return TIER_SHELF


static func is_perishable(item_id: String, db: IsleContentDBScript = null) -> bool:
	return get_freshness_tier(item_id, db) != TIER_SHELF


static func has_any_perishable(items: Array, db: IsleContentDBScript = null) -> bool:
	for v in items:
		if v is Dictionary:
			var d := v as Dictionary
			if not d.is_empty() and is_perishable(String(d.get("id", "")), db):
				return true
	return false


static func get_base_shelf_life_sec(item_id: String, db: IsleContentDBScript = null) -> int:
	match get_freshness_tier(item_id, db):
		TIER_RAW:
			return LIFE_RAW_SEC
		TIER_DISH:
			return LIFE_DISH_SEC
		TIER_PRODUCE:
			return LIFE_PRODUCE_SEC
		_:
			return 0


static func get_fridge_multiplier(item_id: String, db: IsleContentDBScript = null) -> float:
	match get_freshness_tier(item_id, db):
		TIER_RAW:
			return FRIDGE_MULT_RAW
		TIER_DISH:
			return FRIDGE_MULT_DISH
		TIER_PRODUCE:
			return FRIDGE_MULT_PRODUCE
		_:
			return 1.0


static func compute_state_from_rem(min_rem_sec: int, base_life_sec: int) -> String:
	if base_life_sec <= 0:
		return STATE_FRESH
	var pct := 100.0 * float(maxi(0, min_rem_sec)) / float(base_life_sec)
	if pct > 50.0:
		return STATE_FRESH
	if pct > 15.0:
		return STATE_AGING
	return STATE_STALE


static func get_state_label_zh(state_id: String) -> String:
	match state_id:
		STATE_FRESH:
			return "新鲜"
		STATE_AGING:
			return "临期"
		STATE_STALE:
			return "快坏"
		_:
			return "耐储"


static func get_tier_label_zh(tier: String) -> String:
	match tier:
		TIER_RAW:
			return "生鲜"
		TIER_DISH:
			return "料理"
		TIER_PRODUCE:
			return "果蔬"
		_:
			return "耐储"


static func get_slot_freshness_info(slot: Dictionary, db: IsleContentDBScript = null) -> Dictionary:
	## Summarizes freshness for UI tooltips, badges & eating buffs (never mutates slot).
	if slot.is_empty():
		return {"perishable": false, "tier": TIER_SHELF, "state": "", "min_pct": 100, "max_pct": 100, "units": []}
	var iid := String(slot.get("id", ""))
	var tier := get_freshness_tier(iid, db)
	if tier == TIER_SHELF:
		var is_live := db != null and db.get_item_category(iid) in ["fish", "bug", "sea"]
		return {
			"perishable": false,
			"is_live": is_live,
			"tier": TIER_SHELF,
			"tier_zh": "活体" if is_live else "耐储",
			"state": "",
			"state_zh": "活体安全" if is_live else "长期保存",
			"min_pct": 100,
			"max_pct": 100,
			"units": [],
		}
	var base_sec := get_base_shelf_life_sec(iid, db)
	var qty := maxi(1, int(slot.get("qty", 1)))
	var units: Array[int] = extract_unit_seconds(slot, base_sec)
	var min_s: int = base_sec
	var max_s: int = 0
	for u: int in units:
		if u < min_s:
			min_s = u
		if u > max_s:
			max_s = u
	var min_pct := clampi(int(round(100.0 * float(min_s) / float(maxi(1, base_sec)))), 0, 100)
	var max_pct := clampi(int(round(100.0 * float(max_s) / float(maxi(1, base_sec)))), 0, 100)
	var st := compute_state_from_rem(min_s, base_sec)
	return {
		"perishable": true,
		"is_live": false,
		"tier": tier,
		"tier_zh": get_tier_label_zh(tier),
		"state": st,
		"state_zh": get_state_label_zh(st),
		"min_pct": min_pct,
		"max_pct": max_pct,
		"min_rem_sec": min_s,
		"base_life_sec": base_sec,
		"qty": qty,
		"units": units,
	}


static func extract_unit_seconds(slot: Dictionary, base_life_sec: int) -> Array[int]:
	var qty := maxi(1, int(slot.get("qty", 1)))
	var out: Array[int] = []
	var md_v: Variant = slot.get("meta", {})
	if md_v is Dictionary and (md_v as Dictionary).has("fresh_u"):
		var raw_v: Variant = (md_v as Dictionary)["fresh_u"]
		if raw_v is Array:
			for x in (raw_v as Array):
				out.append(clampi(int(x), 0, maxi(1, base_life_sec)))
	while out.size() < qty:
		out.append(maxi(1, base_life_sec))
	if out.size() > qty:
		out = out.slice(0, qty)
	out.sort()
	return out


static func make_fresh_meta(item_id: String, qty: int, db: IsleContentDBScript = null, extra_meta: Dictionary = {}) -> Dictionary:
	var md := extra_meta.duplicate(true)
	var base_sec := get_base_shelf_life_sec(item_id, db)
	if base_sec <= 0:
		return md
	var units: Array[int] = []
	for _i in range(maxi(1, qty)):
		units.append(base_sec)
	md["fresh_u"] = units
	md["fresh_state"] = STATE_FRESH
	return md


static func strip_freshness_meta(meta: Dictionary) -> Dictionary:
	if meta.is_empty():
		return {}
	if not meta.has("fresh_u") and not meta.has("fresh_state"):
		return meta
	var clean := meta.duplicate(true)
	clean.erase("fresh_u")
	clean.erase("fresh_state")
	return clean


static func can_merge_fresh_meta(item_id: String, meta_a: Dictionary, meta_b: Dictionary, db: IsleContentDBScript = null) -> bool:
	## Same-state perishable stacks merge while preserving each unit's individual remaining freshness!
	if not is_perishable(item_id, db):
		return meta_a == meta_b
	if strip_freshness_meta(meta_a) != strip_freshness_meta(meta_b):
		return false
	var st_a := String(meta_a.get("fresh_state", STATE_FRESH))
	var st_b := String(meta_b.get("fresh_state", STATE_FRESH))
	return st_a == st_b


static func merge_fresh_meta(item_id: String, meta_dst: Dictionary, qty_dst: int, meta_add: Dictionary, qty_add: int, db: IsleContentDBScript = null) -> Dictionary:
	var base_sec := get_base_shelf_life_sec(item_id, db)
	if base_sec <= 0:
		return meta_dst.duplicate(true)
	if not meta_dst.has("fresh_u") and not meta_add.has("fresh_u"):
		return meta_dst.duplicate(true)
	var u_a := extract_unit_seconds({"qty": qty_dst, "meta": meta_dst}, base_sec)
	var u_b := extract_unit_seconds({"qty": qty_add, "meta": meta_add}, base_sec)
	u_a.append_array(u_b)
	u_a.sort()
	var out := meta_dst.duplicate(true)
	out["fresh_u"] = u_a
	var min_s: int = u_a[0] if not u_a.is_empty() else base_sec
	out["fresh_state"] = compute_state_from_rem(min_s, base_sec)
	return out


static func pop_fifo_fresh_meta(item_id: String, meta_src: Dictionary, old_qty: int, take_qty: int, db: IsleContentDBScript = null) -> Dictionary:
	## Splits FIFO unit freshness arrays when removing/splitting `take_qty` out of `old_qty`.
	## Returns {"taken_meta": Dictionary, "remain_meta": Dictionary}.
	var base_sec := get_base_shelf_life_sec(item_id, db)
	if base_sec <= 0 or not meta_src.has("fresh_u"):
		return {"taken_meta": meta_src.duplicate(true), "remain_meta": meta_src.duplicate(true)}
	var units := extract_unit_seconds({"qty": old_qty, "meta": meta_src}, base_sec)
	var k := clampi(take_qty, 0, units.size())
	var taken_u: Array[int] = units.slice(0, k)
	var rem_u: Array[int] = units.slice(k)
	var taken_m := meta_src.duplicate(true)
	if not taken_u.is_empty():
		taken_m["fresh_u"] = taken_u
		taken_m["fresh_state"] = compute_state_from_rem(taken_u[0], base_sec)
	var rem_m := meta_src.duplicate(true)
	if not rem_u.is_empty():
		rem_m["fresh_u"] = rem_u
		rem_m["fresh_state"] = compute_state_from_rem(rem_u[0], base_sec)
	return {"taken_meta": taken_m, "remain_meta": rem_m}


static func can_prep_live_critter(item_id: String, db: IsleContentDBScript) -> Dictionary:
	if db == null or item_id.is_empty():
		return {"ok": false}
	var cat := db.get_item_category(item_id)
	if cat == "fish":
		var fdef := db.get_fish(item_id)
		var price := int(fdef.get("price", db.get_sell_price(item_id)))
		var yield_q := 3 if price >= 3500 else (2 if price >= 800 else 1)
		return {"ok": true, "output": "ing_fresh_fish_fillet", "qty": yield_q, "kind": "fish"}
	if cat == "sea":
		if NON_EDIBLE_SEA_IDS.has(item_id):
			return {"ok": false, "reason": "ornamental_sea_species"}
		var sdef := db.get_sea_creature(item_id)
		var price_s := int(sdef.get("price", db.get_sell_price(item_id)))
		var yield_s := 2 if price_s >= 2000 else 1
		return {"ok": true, "output": "ing_fresh_seafood_meat", "qty": yield_s, "kind": "sea"}
	return {"ok": false}


static func is_item_protected(slot: Dictionary) -> bool:
	var md: Variant = slot.get("meta", {})
	if not (md is Dictionary):
		return false
	var m := md as Dictionary
	return bool(m.get("locked", false)) or bool(m.get("protected", false)) or bool(m.get("keepsake", false)) or m.has("gift_from")


static func _peek_pocket_slot(pockets: Variant, idx: int) -> Dictionary:
	if pockets == null:
		return {}
	if pockets.has_method("peek_slot"):
		return pockets.call("peek_slot", idx) as Dictionary
	return pockets.get_slot(idx) as Dictionary


static func _exclude_other_item_slots(pockets: Variant, keep_slot: int, item_id: String) -> Dictionary:
	var excl: Dictionary = {}
	if pockets == null:
		return excl
	var slots_arr: Array = pockets.slots as Array
	for i in range(slots_arr.size()):
		if i == keep_slot:
			continue
		var s := _peek_pocket_slot(pockets, i)
		if not s.is_empty() and String(s.get("id", "")) == item_id:
			excl[i] = true
	return excl


static func prep_live_critter_from_pocket(slot_idx: int, pockets: Variant, db: IsleContentDBScript) -> Dictionary:
	## Processes a live caught fish or edible sea creature into fresh ingredients (starting shelf-life clock!).
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd: Dictionary = _peek_pocket_slot(pockets, slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	if is_item_protected(sd):
		return {"ok": false, "reason": "item_protected"}
	var iid := String(sd.get("id", ""))
	var plan := can_prep_live_critter(iid, db)
	if not bool(plan.get("ok", false)):
		return {"ok": false, "reason": String(plan.get("reason", "not_preppable"))}
	var out_id := String(plan["output"])
	var out_qty := int(plan["qty"])
	var out_meta := make_fresh_meta(out_id, out_qty, db)
	var excl := _exclude_other_item_slots(pockets, slot_idx, iid)
	var sim_ok: bool = bool(pockets.can_replace_items({iid: 1}, [{"id": out_id, "qty": out_qty, "meta": out_meta}], excl))
	if not sim_ok:
		return {"ok": false, "reason": "pocket_full"}
	var rm: Dictionary = pockets.remove_slot(slot_idx, 1) as Dictionary
	if not bool(rm.get("ok", false)):
		return rm
	var ar: Dictionary = pockets.add_item(out_id, out_qty, -1, "", out_meta) as Dictionary
	if not bool(ar.get("ok", false)):
		var rem_d: Dictionary = rm.get("removed", {}) as Dictionary
		if not rem_d.is_empty():
			pockets.add_item(String(rem_d.get("id", iid)), 1, int(rem_d.get("durability", -1)), String(rem_d.get("variant", "")), (rem_d.get("meta", {}) as Dictionary) if rem_d.get("meta") is Dictionary else {})
		return {"ok": false, "reason": "add_failed"}
	return {
		"ok": true,
		"source_id": iid,
		"output_id": out_id,
		"qty": out_qty,
		"fresh_tier": TIER_RAW,
	}


static func discard_spoiled_slot(slot_idx: int, pockets: Variant, qty: int = -1) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd: Dictionary = _peek_pocket_slot(pockets, slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "spoiled_food":
		return {"ok": false, "reason": "not_spoiled_food"}
	var take := int(sd.get("qty", 1)) if qty <= 0 else mini(qty, int(sd.get("qty", 1)))
	var rm: Dictionary = pockets.remove_slot(slot_idx, take) as Dictionary
	if not bool(rm.get("ok", false)):
		return rm
	return {"ok": true, "removed_qty": take}


static func convert_spoiled_to_bait(slot_idx: int, pockets: Variant) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd: Dictionary = _peek_pocket_slot(pockets, slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "spoiled_food":
		return {"ok": false, "reason": "not_spoiled_food"}
	var excl := _exclude_other_item_slots(pockets, slot_idx, "spoiled_food")
	if not bool(pockets.can_replace_items({"spoiled_food": 1}, [{"id": "fish_bait", "qty": 1}], excl)):
		return {"ok": false, "reason": "pocket_full"}
	var rm: Dictionary = pockets.remove_slot(slot_idx, 1) as Dictionary
	if not bool(rm.get("ok", false)):
		return rm
	var ar: Dictionary = pockets.add_item("fish_bait", 1) as Dictionary
	if not bool(ar.get("ok", false)):
		pockets.add_item("spoiled_food", 1)
		return ar
	return {"ok": true, "output_id": "fish_bait", "qty": 1}


static func convert_spoiled_to_compost(slot_idx: int, pockets: Variant) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd: Dictionary = _peek_pocket_slot(pockets, slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "spoiled_food":
		return {"ok": false, "reason": "not_spoiled_food"}
	var has_weed: bool = int(pockets.count_item("weed_clump")) >= 1
	var out_qty := 2 if has_weed else 1
	var req := {"spoiled_food": 1}
	if has_weed:
		req["weed_clump"] = 1
	var excl := _exclude_other_item_slots(pockets, slot_idx, "spoiled_food")
	if not bool(pockets.can_replace_items(req, [{"id": "compost_mulch", "qty": out_qty}], excl)):
		return {"ok": false, "reason": "pocket_full"}
	var rm: Dictionary = pockets.remove_slot(slot_idx, 1) as Dictionary
	if not bool(rm.get("ok", false)):
		return rm
	if has_weed:
		var cw: Dictionary = pockets.consume_items({"weed_clump": 1}) as Dictionary
		if not bool(cw.get("ok", false)):
			pockets.add_item("spoiled_food", 1)
			return cw
	var ar: Dictionary = pockets.add_item("compost_mulch", out_qty) as Dictionary
	if not bool(ar.get("ok", false)):
		pockets.add_item("spoiled_food", 1)
		if has_weed:
			pockets.add_item("weed_clump", 1)
		return ar
	return {"ok": true, "output_id": "compost_mulch", "qty": out_qty, "used_weed": has_weed}


func apply_eat_buff(item_id: String, consumed_slot: Dictionary, db: IsleContentDBScript) -> Dictionary:
	## Grants a gentle temporary food buff when eating fresh dishes/produce (zero penalty on aging!).
	var info := get_slot_freshness_info(consumed_slot, db)
	if bool(info.get("perishable", false)) and String(info.get("state", STATE_FRESH)) != STATE_FRESH:
		return {"granted": false, "reason": "not_fresh"}
	var buff := {}
	if item_id == "cafe_takeout_coffee" or "potage" in item_id or "chowder" in item_id or "tea" in item_id:
		buff = {"id": "warm_stride", "label": "暖身轻步", "speed_mult": 1.08, "effort_mult": 0.75, "remaining_sec": 600.0}
	elif item_id.begins_with("dish_"):
		if "tart" in item_id or "pie" in item_id or "pancake" in item_id or "cookie" in item_id or "shortbread" in item_id or "jam" in item_id or "jelly" in item_id:
			buff = {"id": "sweet_cheer", "label": "甘甜提神", "speed_mult": 1.05, "effort_mult": 0.85, "remaining_sec": 480.0}
		else:
			buff = {"id": "hearty_vigor", "label": "饱足元气", "speed_mult": 1.06, "effort_mult": 0.70, "remaining_sec": 720.0}
	elif item_id.begins_with("fruit_") or item_id == "forage_wild_berry":
		buff = {"id": "sweet_cheer", "label": "果香清爽", "speed_mult": 1.04, "effort_mult": 0.88, "remaining_sec": 300.0}
	if buff.is_empty():
		return {"granted": false}
	active_buff = buff
	return {"granted": true, "buff": buff.duplicate(true)}


func tick_buff(delta: float) -> void:
	if active_buff.is_empty() or is_nan(delta) or not is_finite(delta) or delta <= 0.0:
		return
	var rem := float(active_buff.get("remaining_sec", 0.0)) - delta
	if rem <= 0.0:
		active_buff.clear()
	else:
		active_buff["remaining_sec"] = rem


func has_active_buff() -> bool:
	return not active_buff.is_empty() and float(active_buff.get("remaining_sec", 0.0)) > 0.0


func get_move_speed_multiplier() -> float:
	if not has_active_buff():
		return 1.0
	return clampf(float(active_buff.get("speed_mult", 1.0)), 1.0, 1.25)


func get_effort_multiplier() -> float:
	if not has_active_buff():
		return 1.0
	return clampf(float(active_buff.get("effort_mult", 1.0)), 0.5, 1.0)


func advance_running_freshness(
	dt_sec: float,
	pockets: Variant,
	home: Variant,
	db: IsleContentDBScript,
	has_powered_fridge: bool,
	max_slots: int = 40
) -> Dictionary:
	## Advances shelf life ONLY during active gameplay runtime (NEVER called for offline catchup!).
	if is_nan(dt_sec) or not is_finite(dt_sec) or dt_sec <= 0.0 or db == null:
		return {"changed": false, "spoiled_count": 0, "spoiled_names": [], "state_changed": false, "overflow_count": 0}
	_accum_ambient_sec += dt_sec
	var amb_step := int(floor(_accum_ambient_sec))
	if amb_step > 0:
		_accum_ambient_sec -= float(amb_step)

	if has_powered_fridge:
		_accum_fridge_raw_sec += dt_sec / FRIDGE_MULT_RAW
		_accum_fridge_dish_sec += dt_sec / FRIDGE_MULT_DISH
		_accum_fridge_produce_sec += dt_sec / FRIDGE_MULT_PRODUCE
	else:
		_accum_fridge_raw_sec += dt_sec
		_accum_fridge_dish_sec += dt_sec
		_accum_fridge_produce_sec += dt_sec
	var frg_raw_step := int(floor(_accum_fridge_raw_sec))
	if frg_raw_step > 0:
		_accum_fridge_raw_sec -= float(frg_raw_step)
	var frg_dish_step := int(floor(_accum_fridge_dish_sec))
	if frg_dish_step > 0:
		_accum_fridge_dish_sec -= float(frg_dish_step)
	var frg_prod_step := int(floor(_accum_fridge_produce_sec))
	if frg_prod_step > 0:
		_accum_fridge_produce_sec -= float(frg_prod_step)

	var any_frg_step := (frg_raw_step > 0 or frg_dish_step > 0 or frg_prod_step > 0)
	if amb_step <= 0 and not any_frg_step:
		return {"changed": false, "spoiled_count": 0, "spoiled_names": [], "state_changed": false, "overflow_count": 0}

	var total_spoiled := 0
	var total_overflow := 0
	var spoiled_names: Array[String] = []
	var any_changed := false
	var any_state_changed := false

	if pockets != null and amb_step > 0 and has_any_perishable(pockets.slots as Array, db):
		var r_p := _decay_pocket_slots(pockets, amb_step, db)
		total_spoiled += int(r_p["spoiled_count"])
		total_overflow += int(r_p.get("overflow_count", 0))
		for nm_p: String in (r_p["spoiled_names"] as Array[String]):
			if not spoiled_names.has(nm_p):
				spoiled_names.append(nm_p)
		any_changed = any_changed or bool(r_p["changed"])
		any_state_changed = any_state_changed or bool(r_p["state_changed"])

	if home != null:
		var overflow_arr: Variant = home.get("migration_overflow")
		var st_arr: Variant = home.get("storage_items")
		if st_arr is Array and amb_step > 0 and has_any_perishable(st_arr as Array, db):
			var st_cap := max_slots
			if home.has_method("get_storage_capacity"):
				var hc := int(home.call("get_storage_capacity"))
				if hc > 0:
					st_cap = mini(hc, max_slots) if (max_slots > 0 and max_slots < 40) else hc
			var r_s := _decay_item_list(st_arr as Array, amb_step, false, db, st_cap, overflow_arr)
			total_spoiled += int(r_s["spoiled_count"])
			total_overflow += int(r_s.get("overflow_count", 0))
			for nm_s: String in (r_s["spoiled_names"] as Array[String]):
				if not spoiled_names.has(nm_s):
					spoiled_names.append(nm_s)
			any_changed = any_changed or bool(r_s["changed"])
			any_state_changed = any_state_changed or bool(r_s["state_changed"])
		var fr_arr: Variant = home.get("fridge_items")
		if fr_arr is Array and any_frg_step and has_any_perishable(fr_arr as Array, db):
			var fr_cap := mini(40, max_slots) if max_slots > 0 else 40
			var tier_steps := {
				TIER_RAW: frg_raw_step,
				TIER_DISH: frg_dish_step,
				TIER_PRODUCE: frg_prod_step,
			}
			var r_f := _decay_item_list(fr_arr as Array, maxi(frg_raw_step, maxi(frg_dish_step, frg_prod_step)), has_powered_fridge, db, fr_cap, overflow_arr, tier_steps)
			total_spoiled += int(r_f["spoiled_count"])
			total_overflow += int(r_f.get("overflow_count", 0))
			for nm_f: String in (r_f["spoiled_names"] as Array[String]):
				if not spoiled_names.has(nm_f):
					spoiled_names.append(nm_f)
			any_changed = any_changed or bool(r_f["changed"])
			any_state_changed = any_state_changed or bool(r_f["state_changed"])

	return {
		"changed": any_changed,
		"spoiled_count": total_spoiled,
		"spoiled_names": spoiled_names,
		"state_changed": any_state_changed,
		"overflow_count": total_overflow,
	}


static func _decay_pocket_slots(pockets: Variant, step_sec: int, db: IsleContentDBScript) -> Dictionary:
	var spoiled_to_add := 0
	var spoiled_names: Array[String] = []
	var changed := false
	var state_changed := false
	for i in range(pockets.slots.size()):
		var sd := pockets.slots[i] as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		var base_sec := get_base_shelf_life_sec(iid, db)
		if base_sec <= 0:
			continue
		var raw_md: Variant = sd.get("meta", {})
		var old_state := String((raw_md as Dictionary).get("fresh_state", STATE_FRESH)) if raw_md is Dictionary else STATE_FRESH
		var units := extract_unit_seconds(sd, base_sec)
		var alive: Array[int] = []
		var spo_here := 0
		for u: int in units:
			var next_u := u - step_sec
			if next_u <= 0:
				spo_here += 1
			else:
				alive.append(next_u)
		changed = true
		if spo_here > 0:
			spoiled_to_add += spo_here
			var nm := db.get_item_name(iid)
			if not spoiled_names.has(nm):
				spoiled_names.append(nm)
			state_changed = true
		if alive.is_empty():
			pockets.slots[i] = {}
			if pockets.equipped_slot == i:
				pockets.equipped_slot = -1
		else:
			var new_state := compute_state_from_rem(alive[0], base_sec)
			if new_state != old_state:
				state_changed = true
			var upd := sd.duplicate(false)
			upd["qty"] = alive.size()
			var md: Dictionary = (raw_md as Dictionary).duplicate(true) if raw_md is Dictionary else {}
			md["fresh_u"] = alive
			md["fresh_state"] = new_state
			upd["meta"] = md
			pockets.slots[i] = upd
	var overflow := 0
	if spoiled_to_add > 0:
		overflow = _add_spoiled_to_pockets(pockets, spoiled_to_add)
	return {"changed": changed, "spoiled_count": spoiled_to_add, "spoiled_names": spoiled_names, "state_changed": state_changed, "overflow_count": overflow}


static func _add_spoiled_to_pockets(pockets: Variant, qty: int) -> int:
	var rem := qty
	# First merge into existing spoiled_food stacks, then empty slots
	for i in range(pockets.slots.size()):
		if rem <= 0:
			break
		var sd := pockets.slots[i] as Dictionary
		if not sd.is_empty() and String(sd.get("id", "")) == "spoiled_food":
			var cur := int(sd.get("qty", 0))
			var room := maxi(0, 10 - cur)
			var add_n := mini(rem, room)
			if add_n > 0:
				sd["qty"] = cur + add_n
				pockets.slots[i] = sd
				rem -= add_n
	for i in range(pockets.slots.size()):
		if rem <= 0:
			break
		if (pockets.slots[i] as Dictionary).is_empty():
			var add_n := mini(rem, 10)
			pockets.slots[i] = {"id": "spoiled_food", "qty": add_n, "durability": 0, "variant": "", "meta": {}}
			rem -= add_n
	return rem


static func _decay_item_list(
	arr: Array,
	step_sec: int,
	chilled: bool,
	db: IsleContentDBScript,
	max_slots: int = 40,
	overflow_arr: Variant = null,
	tier_steps: Dictionary = {}
) -> Dictionary:
	var spoiled_to_add := 0
	var spoiled_names: Array[String] = []
	var changed := false
	var state_changed := false
	for i in range(arr.size() - 1, -1, -1):
		var sd := arr[i] as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		var tier := get_freshness_tier(iid, db)
		var base_sec := get_base_shelf_life_sec(iid, db)
		if base_sec <= 0:
			continue
		var eff_step := step_sec
		if not tier_steps.is_empty():
			eff_step = int(tier_steps.get(tier, 0))
		elif chilled:
			var mult := maxf(1.0, get_fridge_multiplier(iid, db))
			eff_step = int(floor(float(step_sec) / mult))
		if eff_step <= 0:
			continue
		var raw_md: Variant = sd.get("meta", {})
		var old_state := String((raw_md as Dictionary).get("fresh_state", STATE_FRESH)) if raw_md is Dictionary else STATE_FRESH
		var units := extract_unit_seconds(sd, base_sec)
		var alive: Array[int] = []
		var spo_here := 0
		for u: int in units:
			var next_u := u - eff_step
			if next_u <= 0:
				spo_here += 1
			else:
				alive.append(next_u)
		changed = true
		if spo_here > 0:
			spoiled_to_add += spo_here
			var nm := db.get_item_name(iid)
			if not spoiled_names.has(nm):
				spoiled_names.append(nm)
			state_changed = true
		if alive.is_empty():
			arr.remove_at(i)
		else:
			var new_state := compute_state_from_rem(alive[0], base_sec)
			if new_state != old_state:
				state_changed = true
			var upd := sd.duplicate(false)
			upd["qty"] = alive.size()
			var md: Dictionary = (raw_md as Dictionary).duplicate(true) if raw_md is Dictionary else {}
			md["fresh_u"] = alive
			md["fresh_state"] = new_state
			upd["meta"] = md
			arr[i] = upd
	var overflow_count := 0
	if spoiled_to_add > 0:
		var rem := spoiled_to_add
		# 1. Merge into existing spoiled_food stacks up to 10 first
		for i in range(arr.size()):
			if rem <= 0:
				break
			var st := arr[i] as Dictionary
			if String(st.get("id", "")) == "spoiled_food":
				var cur := int(st.get("qty", 0))
				var add_n := mini(rem, maxi(0, 10 - cur))
				if add_n > 0:
					st["qty"] = cur + add_n
					arr[i] = st
					rem -= add_n
		# 2. Append new spoiled_food slots strictly respecting max_slots cap
		while rem > 0 and (max_slots <= 0 or arr.size() < max_slots):
			var chunk := mini(rem, 10)
			arr.append({"id": "spoiled_food", "qty": chunk, "durability": 0, "variant": "", "meta": {}})
			rem -= chunk
		# 3. Overflow safely without EVER exceeding max_slots!
		if rem > 0:
			if overflow_arr is Array:
				var ov := overflow_arr as Array
				for oi in range(ov.size()):
					if rem <= 0:
						break
					var ost := ov[oi] as Dictionary
					if String(ost.get("id", "")) == "spoiled_food":
						var ocur := int(ost.get("qty", 0))
						var oadd := mini(rem, maxi(0, 10 - ocur))
						if oadd > 0:
							ost["qty"] = ocur + oadd
							ov[oi] = ost
							rem -= oadd
				while rem > 0:
					var ochunk := mini(rem, 10)
					ov.append({"id": "spoiled_food", "qty": ochunk, "durability": 0, "variant": "", "meta": {}})
					rem -= ochunk
			else:
				overflow_count = rem
	return {"changed": changed, "spoiled_count": spoiled_to_add, "spoiled_names": spoiled_names, "state_changed": state_changed, "overflow_count": overflow_count}
