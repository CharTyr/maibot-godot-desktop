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
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")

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

const PEAK_SEASON_SHELF_MULT: float = 1.25
const PEAK_SEASON_BUFF_MULT: float = 1.30
const RAINY_COZY_BUFF_MULT: float = 1.15
const BREEZY_PACE_FISHING_BONUS_SEC: float = 0.10
const DEFAULT_SERVED_PORTIONS: int = 2
const MAX_SERVED_PORTIONS: int = 4
const PICNIC_BASKET_MAX_DISHES: int = 2

const G6_REGIONAL_DISH_IDS: Array[String] = [
	"dish_kelp_dashi",
	"dish_sea_grape_salad",
	"dish_lake_lotus_stew",
	"dish_chanterelle_risotto",
	"dish_berry_coconut_parfait",
	"dish_pumpkin_gnocchi",
	"dish_rose_floral_tea",
	"dish_mum_herbal_tea",
	"dish_hyacinth_bloom_tea",
	"dish_valley_surf_turf_pie",
]

const RAINY_COZY_DISH_IDS := {
	"dish_kelp_dashi": true,
	"dish_lake_lotus_stew": true,
	"dish_chanterelle_risotto": true,
	"dish_pumpkin_gnocchi": true,
	"dish_rose_floral_tea": true,
	"dish_mum_herbal_tea": true,
	"dish_valley_surf_turf_pie": true,
	"dish_carrot_potage": true,
	"dish_pine_mushroom_potage": true,
	"dish_seafood_chowder": true,
	"dish_acorn_herb_tea": true,
	"cafe_takeout_coffee": true,
}

const BREEZY_PACE_DISH_IDS := {
	"dish_sea_grape_salad": true,
	"dish_berry_coconut_parfait": true,
	"dish_hyacinth_bloom_tea": true,
	"dish_valley_surf_turf_pie": true,
	"dish_pan_seared_fillet": true,
	"dish_grilled_lake_trout": true,
	"dish_seafood_ajillo": true,
	"dish_fruit_tart": true,
	"dish_wild_berry_tart": true,
}

const CROP_PEAK_SEASONS := {
	"wheat": ["spring", "autumn"],
	"carrot": ["spring", "winter"],
	"tomato": ["summer"],
	"sugarcane": ["summer"],
	"pumpkin": ["autumn"],
	"potato": ["spring", "autumn"],
}

const RAINY_WEATHER_IDS := {
	"rain": true,
	"light_rain": true,
	"heavy_rain": true,
	"shower": true,
	"drizzle": true,
	"storm": true,
	"soft_snow": true,
	"snow": true,
	"fog": true,
	"mist": true,
}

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
var active_buff: Dictionary = {} # Clover active buff {id, label, speed_mult, effort_mult, remaining_sec}
var active_buffs_by_cid: Dictionary = {} # Non-Clover playable residents: cid -> buff dict
var _accum_ambient_sec: float = 0.0
var _accum_fridge_raw_sec: float = 0.0
var _accum_fridge_dish_sec: float = 0.0
var _accum_fridge_produce_sec: float = 0.0


func reset_runtime() -> void:
	active_buff.clear()
	active_buffs_by_cid.clear()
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


static func is_perishable(item_id: String, db: IsleContentDBScript = null, meta: Dictionary = {}, variant_str: String = "") -> bool:
	if (not variant_str.is_empty() or not meta.is_empty()) and IsleProceduralCookingScript.is_variant_shelf_stable(variant_str, meta, db):
		return false
	return get_freshness_tier(item_id, db) != TIER_SHELF


static func is_slot_shelf_stable(slot: Dictionary, db: IsleContentDBScript = null) -> bool:
	if slot.is_empty():
		return true
	var iid := String(slot.get("id", slot.get("item_id", "")))
	var md: Dictionary = (slot.get("meta", {}) as Dictionary) if (slot.get("meta") is Dictionary) else {}
	if IsleProceduralCookingScript.is_variant_shelf_stable(String(slot.get("variant", "")), md, db):
		return true
	return get_freshness_tier(iid, db) == TIER_SHELF


static func has_any_perishable(items: Array, db: IsleContentDBScript = null) -> bool:
	for v in items:
		if v is Dictionary:
			var d := v as Dictionary
			if not d.is_empty() and not is_slot_shelf_stable(d, db):
				return true
	return false


static func is_dish_item(item_id: String, db: IsleContentDBScript = null) -> bool:
	if item_id.is_empty():
		return false
	if item_id.begins_with("dish_") or G6_REGIONAL_DISH_IDS.has(item_id):
		return true
	if db != null and db.has_item(item_id) and db.item_has_tag(item_id, "dish"):
		return true
	return false


static func is_served_tabletop_dish(item: Dictionary) -> bool:
	if item.is_empty():
		return false
	var md: Variant = item.get("meta", {})
	if not (md is Dictionary):
		return false
	return int((md as Dictionary).get("served_portions", 0)) > 0


static func is_picnic_basket(item_id: String) -> bool:
	return item_id == "furn_picnic_basket"


static func get_picnic_dishes(basket_placement: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if basket_placement.is_empty():
		return out
	var md: Variant = basket_placement.get("meta", {})
	if not (md is Dictionary):
		return out
	var raw_d: Variant = (md as Dictionary).get("picnic_dishes", [])
	if raw_d is Array:
		for dv in (raw_d as Array):
			if dv is Dictionary and not (dv as Dictionary).is_empty():
				out.append(dv as Dictionary)
	return out


static func has_picnic_dishes(basket_placement: Dictionary) -> bool:
	return not get_picnic_dishes(basket_placement).is_empty()


static func is_active_dining_lock(item: Dictionary) -> bool:
	if is_served_tabletop_dish(item):
		return true
	var iid := String(item.get("id", item.get("item_id", "")))
	if is_picnic_basket(iid) and has_picnic_dishes(item):
		return true
	return false


static func has_any_perishable_tabletop(home: Variant, tile_map: Variant = null, db: IsleContentDBScript = null) -> bool:
	if home != null:
		var rooms_v: Variant = home.get("rooms")
		if rooms_v is Dictionary:
			for rv in (rooms_v as Dictionary).values():
				if not (rv is Dictionary):
					continue
				var r_items: Variant = (rv as Dictionary).get("items", [])
				if r_items is Array:
					for it_v in (r_items as Array):
						if it_v is Dictionary:
							var it := it_v as Dictionary
							var md: Variant = it.get("meta", {})
							if is_served_tabletop_dish(it) and not (md is Dictionary and bool((md as Dictionary).get("keepsake", false))):
								if not is_slot_shelf_stable(it, db):
									return true
	if tile_map != null:
		var pls_v: Variant = tile_map.get("placements")
		if pls_v is Dictionary:
			for pv in (pls_v as Dictionary).values():
				if not (pv is Dictionary):
					continue
				var pd := pv as Dictionary
				var piid := String(pd.get("item_id", ""))
				if is_picnic_basket(piid):
					for dish_d in get_picnic_dishes(pd):
						var dmd: Variant = dish_d.get("meta", {})
						if is_served_tabletop_dish(dish_d) and not (dmd is Dictionary and bool((dmd as Dictionary).get("keepsake", false))):
							if not is_slot_shelf_stable(dish_d, db):
								return true
				elif is_served_tabletop_dish(pd):
					var pmd: Variant = pd.get("meta", {})
					if not (pmd is Dictionary and bool((pmd as Dictionary).get("keepsake", false))) and not is_slot_shelf_stable(pd, db):
						return true
	return false


static func has_any_perishable_world(pockets: Variant, home: Variant, db: IsleContentDBScript = null, tile_map: Variant = null) -> bool:
	if pockets != null and pockets.get("slots") is Array and has_any_perishable(pockets.slots as Array, db):
		return true
	if home != null:
		var st_v: Variant = home.get("storage_items")
		if st_v is Array and has_any_perishable(st_v as Array, db):
			return true
		var fr_v: Variant = home.get("fridge_items")
		if fr_v is Array and has_any_perishable(fr_v as Array, db):
			return true
	return has_any_perishable_tabletop(home, tile_map, db)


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


static func get_effective_shelf_life_sec(item_id: String, meta: Dictionary = {}, db: IsleContentDBScript = null, variant_str: String = "") -> int:
	if IsleProceduralCookingScript.is_variant_shelf_stable(variant_str, meta, db):
		return 0
	var base_sec := get_base_shelf_life_sec(item_id, db)
	if base_sec <= 0:
		return 0
	if bool(meta.get("peak_season", false)):
		return int(round(float(base_sec) * PEAK_SEASON_SHELF_MULT))
	return base_sec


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
	var slot_md: Dictionary = (slot.get("meta", {}) as Dictionary) if (slot.get("meta") is Dictionary) else {}
	var var_s := String(slot.get("variant", ""))
	var tier := TIER_SHELF if IsleProceduralCookingScript.is_variant_shelf_stable(var_s, slot_md, db) else get_freshness_tier(iid, db)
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
	var base_sec := get_effective_shelf_life_sec(iid, slot_md, db, var_s)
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
		"peak_season": bool(slot_md.get("peak_season", false)),
		"terroir": String(slot_md.get("terroir", "")),
		"rare_cut": bool(slot_md.get("rare_cut", false)),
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
	var base_sec := get_effective_shelf_life_sec(item_id, md, db)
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
	var base_sec := get_effective_shelf_life_sec(item_id, meta_dst, db)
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
	var base_sec := get_effective_shelf_life_sec(item_id, meta_src, db)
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


static func pop_single_portion_meta(item_id: String, meta_src: Dictionary, old_qty: int = 1, db: IsleContentDBScript = null) -> Dictionary:
	var eff_old := maxi(1, old_qty)
	if meta_src.has("fresh_u") and meta_src["fresh_u"] is Array:
		eff_old = maxi(eff_old, (meta_src["fresh_u"] as Array).size())
	return pop_fifo_fresh_meta(item_id, meta_src, eff_old, 1, db)


static func make_served_dish_meta(
	item_id: String,
	base_meta: Dictionary = {},
	cooked_by: String = "clover",
	portions: int = -1,
	db: IsleContentDBScript = null,
	variant_str: String = ""
) -> Dictionary:
	var taken: Dictionary
	if base_meta.has("fresh_u"):
		var sp := pop_single_portion_meta(item_id, base_meta, 1, db)
		taken = (sp["taken_meta"] as Dictionary).duplicate(true)
	elif not IsleProceduralCookingScript.is_variant_shelf_stable(variant_str, base_meta, db) and is_perishable(item_id, db):
		taken = make_fresh_meta(item_id, 1, db, base_meta)
	else:
		taken = base_meta.duplicate(true)
	var use_p := portions if portions > 0 else IsleProceduralCookingScript.get_default_served_portions(item_id, variant_str, base_meta, db)
	taken["served_portions"] = clampi(use_p, 1, MAX_SERVED_PORTIONS)
	taken["cooked_by"] = cooked_by if not cooked_by.strip_edges().is_empty() else "clover"
	return taken


static func _is_critter_in_season(def: Dictionary, month: int, hemisphere: String = "north") -> bool:
	if def.is_empty() or month < 1 or month > 12:
		return false
	var key := "months_s" if hemisphere == "south" else "months_n"
	var raw_m: Variant = def.get(key, def.get("months_n", []))
	if not (raw_m is Array):
		return false
	var arr := raw_m as Array
	if arr.is_empty() or arr.size() >= 12:
		return false
	return arr.has(month)


static func infer_critter_terroir(item_id: String, src_meta: Dictionary, db: IsleContentDBScript, is_lake_map: bool = false) -> Dictionary:
	var existing_t := String(src_meta.get("terroir", "")).strip_edges().to_lower()
	var rare_cut := bool(src_meta.get("rare_cut", false)) or bool(src_meta.get("is_rare_variant", false))
	var cat := db.get_item_category(item_id) if db != null else ""
	if cat == "fish":
		var fdef := db.get_fish(item_id)
		var hab := String(fdef.get("habitat", "")).strip_edges().to_lower()
		var biome := String(fdef.get("biome", "both")).strip_edges().to_lower()
		var price := int(fdef.get("price", db.get_sell_price(item_id)))
		var terroir := existing_t
		if terroir.is_empty():
			if biome == "lake" or item_id.find("lake") >= 0 or (is_lake_map and hab in ["pond", "sea"]):
				terroir = "lake"
			elif hab == "clifftop":
				terroir = "clifftop"
			elif hab in ["sea", "pier", "river_mouth"]:
				terroir = "ocean"
			else:
				terroir = "lake" if is_lake_map else "river"
		rare_cut = rare_cut or price >= 2500 or int(fdef.get("shadow", 0)) >= 5
		return {"terroir": terroir, "rare_cut": rare_cut, "def": fdef}
	if cat == "sea":
		var sdef := db.get_sea_creature(item_id)
		var price_s := int(sdef.get("price", db.get_sell_price(item_id)))
		var terroir_s := existing_t if not existing_t.is_empty() else "ocean"
		rare_cut = rare_cut or price_s >= 2000
		return {"terroir": terroir_s, "rare_cut": rare_cut, "def": sdef}
	return {"terroir": existing_t, "rare_cut": rare_cut, "def": {}}


static func is_ingredient_peak_season(
	item_id: String,
	meta: Dictionary = {},
	season_id: String = "",
	month: int = 0,
	hemisphere: String = "north",
	is_lush: bool = false,
	db: IsleContentDBScript = null
) -> bool:
	if bool(meta.get("peak_season", false)) or bool(meta.get("rare_cut", false)):
		return true
	if is_lush or bool(meta.get("lush", false)) or String(meta.get("soil_quality", "")) == "lush":
		return true
	var season_l := season_id.strip_edges().to_lower()
	if item_id.begins_with("crop_") and not season_l.is_empty():
		var ct := "pumpkin" if item_id.begins_with("crop_pumpkin") else item_id.trim_prefix("crop_")
		if CROP_PEAK_SEASONS.has(ct) and (CROP_PEAK_SEASONS[ct] as Array).has(season_l):
			return true
	if not season_l.is_empty():
		if item_id in ["forage_pine_mushroom", "forage_chanterelle", "forage_moss_cap", "forage_acorn"] and season_l == "autumn":
			return true
		if item_id == "forage_wild_berry" and season_l in ["spring", "summer"]:
			return true
		if item_id in ["fruit_coconut", "sea_sea_grapes"] and season_l == "summer":
			return true
		if item_id == "sea_wakame_kelp" and season_l in ["spring", "winter"]:
			return true
	if db != null and month >= 1 and month <= 12:
		var cat := db.get_item_category(item_id)
		if cat == "fish":
			return _is_critter_in_season(db.get_fish(item_id), month, hemisphere)
		if cat == "sea":
			return _is_critter_in_season(db.get_sea_creature(item_id), month, hemisphere)
	return false


static func stamp_peak_season_meta(
	item_id: String,
	meta: Dictionary = {},
	season_id: String = "",
	month: int = 0,
	hemisphere: String = "north",
	is_lush: bool = false,
	db: IsleContentDBScript = null
) -> Dictionary:
	var out := meta.duplicate(true)
	if not is_ingredient_peak_season(item_id, out, season_id, month, hemisphere, is_lush, db):
		return out
	var was_peak := bool(out.get("peak_season", false))
	out["peak_season"] = true
	if not was_peak and out.has("fresh_u") and out["fresh_u"] is Array:
		var eff_sec := get_effective_shelf_life_sec(item_id, out, db)
		var scaled: Array[int] = []
		for u_v in (out["fresh_u"] as Array):
			scaled.append(clampi(int(round(float(int(u_v)) * PEAK_SEASON_SHELF_MULT)), 1, maxi(1, eff_sec)))
		scaled.sort()
		out["fresh_u"] = scaled
		if not scaled.is_empty():
			out["fresh_state"] = compute_state_from_rem(scaled[0], eff_sec)
	return out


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


static func _is_harbor_gift_meta(meta: Variant) -> bool:
	if not (meta is Dictionary):
		return false
	var md := meta as Dictionary
	if bool(md.get("harbor_gift", false)):
		return true
	if md.has("sell_price_override"):
		var spo: Variant = md["sell_price_override"]
		if (spo is int or spo is float) and is_finite(float(spo)) and int(spo) == 0:
			return true
	return false


static func _extract_harbor_gift_meta(meta: Variant) -> Dictionary:
	if not (meta is Dictionary) or not _is_harbor_gift_meta(meta):
		return {}
	var md := meta as Dictionary
	var out: Dictionary = {}
	for k in ["harbor_gift", "gift_from_fp", "gift_from_name", "gift_from_home", "sell_price_override"]:
		if md.has(k):
			out[k] = md[k]
	out["harbor_gift"] = true
	out["sell_price_override"] = 0
	return out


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


static func prep_live_critter_from_pocket(
	slot_idx: int,
	pockets: Variant,
	db: IsleContentDBScript,
	current_season: String = "",
	current_month: int = 0,
	hemisphere: String = "north",
	is_lake_map: bool = false
) -> Dictionary:
	## Processes a live caught fish or edible sea creature into fresh ingredients (starting shelf-life clock!).
	## Preserves {terroir, rare_cut} and stamps peak_season:true on in-season/lush/rare_cut catches (+25% shelf life).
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
	var src_meta: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
	var prov := infer_critter_terroir(iid, src_meta, db, is_lake_map)
	var terroir := String(prov.get("terroir", ""))
	var rare_cut := bool(prov.get("rare_cut", false))
	var peak_season := rare_cut or is_ingredient_peak_season(iid, src_meta, current_season, current_month, hemisphere, false, db)
	var extra_meta: Dictionary = _extract_harbor_gift_meta(src_meta)
	if not terroir.is_empty():
		extra_meta["terroir"] = terroir
	if rare_cut:
		extra_meta["rare_cut"] = true
	if peak_season:
		extra_meta["peak_season"] = true
	var out_id := String(plan["output"])
	var out_qty := int(plan["qty"])
	var out_meta := make_fresh_meta(out_id, out_qty, db, extra_meta)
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
		"terroir": terroir,
		"rare_cut": rare_cut,
		"peak_season": peak_season,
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
	var src_meta: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
	var bait_meta := _extract_harbor_gift_meta(src_meta)
	var excl := _exclude_other_item_slots(pockets, slot_idx, "spoiled_food")
	if not bool(pockets.can_replace_items({"spoiled_food": 1}, [{"id": "fish_bait", "qty": 1, "meta": bait_meta}], excl)):
		return {"ok": false, "reason": "pocket_full"}
	var rm: Dictionary = pockets.remove_slot(slot_idx, 1) as Dictionary
	if not bool(rm.get("ok", false)):
		return rm
	var ar: Dictionary = pockets.add_item("fish_bait", 1, -1, "", bait_meta) as Dictionary
	if not bool(ar.get("ok", false)):
		pockets.add_item("spoiled_food", 1, -1, "", src_meta)
		return ar
	return {"ok": true, "output_id": "fish_bait", "qty": 1}


static func convert_spoiled_to_compost(slot_idx: int, pockets: Variant) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd: Dictionary = _peek_pocket_slot(pockets, slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "spoiled_food":
		return {"ok": false, "reason": "not_spoiled_food"}
	var src_meta: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
	var compost_meta := _extract_harbor_gift_meta(src_meta)
	var has_weed: bool = int(pockets.count_item("weed_clump")) >= 1
	var weed_gift_meta: Dictionary = {}
	if has_weed:
		var locked_set: Dictionary = pockets.get_locked_slot_set() if pockets.has_method("get_locked_slot_set") else {}
		for wi in range((pockets.slots as Array).size() - 1, -1, -1):
			if locked_set.has(wi):
				continue
			var wsd := _peek_pocket_slot(pockets, wi)
			if String(wsd.get("id", "")) == "weed_clump":
				weed_gift_meta = _extract_harbor_gift_meta(wsd.get("meta", {}))
				break
	if compost_meta.is_empty() and not weed_gift_meta.is_empty():
		compost_meta = weed_gift_meta
	elif not compost_meta.is_empty() and not weed_gift_meta.is_empty():
		compost_meta = {"harbor_gift": true, "sell_price_override": 0}
	var out_qty := 2 if has_weed else 1
	var req := {"spoiled_food": 1}
	if has_weed:
		req["weed_clump"] = 1
	var excl := _exclude_other_item_slots(pockets, slot_idx, "spoiled_food")
	if not bool(pockets.can_replace_items(req, [{"id": "compost_mulch", "qty": out_qty, "meta": compost_meta}], excl)):
		return {"ok": false, "reason": "pocket_full"}
	var rm: Dictionary = pockets.remove_slot(slot_idx, 1) as Dictionary
	if not bool(rm.get("ok", false)):
		return rm
	if has_weed:
		var cw: Dictionary = pockets.consume_items({"weed_clump": 1}) as Dictionary
		if not bool(cw.get("ok", false)):
			pockets.add_item("spoiled_food", 1, -1, "", src_meta)
			return cw
	var ar: Dictionary = pockets.add_item("compost_mulch", out_qty, -1, "", compost_meta) as Dictionary
	if not bool(ar.get("ok", false)):
		pockets.add_item("spoiled_food", 1, -1, "", src_meta)
		if has_weed:
			pockets.add_item("weed_clump", 1, -1, "", weed_gift_meta)
		return ar
	return {"ok": true, "output_id": "compost_mulch", "qty": out_qty, "used_weed": has_weed}


static func _is_rainy_weather(weather_id: String, is_raining: bool) -> bool:
	if is_raining:
		return true
	var wl := weather_id.strip_edges().to_lower()
	return RAINY_WEATHER_IDS.has(wl)


func _norm_buff_cid(cid: String) -> String:
	var clean := cid.strip_edges().to_lower()
	return "clover" if clean.is_empty() else clean


func _buff_dict_for(cid: String = "clover") -> Dictionary:
	var key := _norm_buff_cid(cid)
	if key == "clover":
		return active_buff
	var v: Variant = active_buffs_by_cid.get(key, null)
	return (v as Dictionary) if (v is Dictionary) else {}


func apply_eat_buff(
	item_id: String,
	consumed_slot: Dictionary,
	db: IsleContentDBScript,
	weather_id: String = "",
	is_raining: bool = false,
	cid: String = "clover"
) -> Dictionary:
	## Grants a gentle temporary food buff when eating fresh dishes/produce (zero penalty on aging!).
	## Peak-season/rare-cut dishes gain x1.30 buff duration; weather resonance grants "rainy_cozy" or "breezy_pace".
	var info := get_slot_freshness_info(consumed_slot, db)
	if bool(info.get("perishable", false)) and String(info.get("state", STATE_FRESH)) != STATE_FRESH:
		return {"granted": false, "reason": "not_fresh"}
	var slot_md: Dictionary = (consumed_slot.get("meta", {}) as Dictionary) if (consumed_slot.get("meta") is Dictionary) else {}
	var var_s := String(consumed_slot.get("variant", ""))
	var peak := bool(slot_md.get("peak_season", false)) or bool(slot_md.get("rare_cut", false))
	var terroir := String(slot_md.get("terroir", "")).strip_edges().to_lower()
	var proc_eval: Dictionary = {}
	if IsleProceduralCookingScript.is_procedural_dish(item_id, var_s, slot_md):
		var use_dna := var_s if var_s.begins_with("pc1|") else String(slot_md.get("cook_dna", ""))
		if not use_dna.is_empty():
			proc_eval = IsleProceduralCookingScript.evaluate_dna(use_dna, db)
	var buff := {}
	if not proc_eval.is_empty() and bool(proc_eval.get("ok", false)):
		var bk := String(proc_eval.get("buff_kind", "hearty_vigor"))
		match bk:
			"warm_stride":
				buff = {"id": "warm_stride", "label": "暖身轻步", "speed_mult": 1.07, "effort_mult": 0.74, "remaining_sec": 600.0, "fishing_bite_bonus_sec": 0.0, "resonance": ""}
			"sweet_cheer":
				buff = {"id": "sweet_cheer", "label": "甘甜提神", "speed_mult": 1.05, "effort_mult": 0.84, "remaining_sec": 540.0, "fishing_bite_bonus_sec": 0.0, "resonance": ""}
			_:
				buff = {"id": "hearty_vigor", "label": "饱足元气", "speed_mult": 1.06, "effort_mult": 0.70, "remaining_sec": 720.0, "fishing_bite_bonus_sec": 0.0, "resonance": ""}
	elif item_id == "cafe_takeout_coffee" or item_id in ["dish_kelp_dashi", "dish_lake_lotus_stew", "dish_rose_floral_tea", "dish_mum_herbal_tea", "dish_hyacinth_bloom_tea"] or "potage" in item_id or "chowder" in item_id or "tea" in item_id or "dashi" in item_id or "stew" in item_id:
		buff = {"id": "warm_stride", "label": "暖身轻步", "speed_mult": 1.07, "effort_mult": 0.75, "remaining_sec": 600.0, "fishing_bite_bonus_sec": 0.0, "resonance": ""}
	elif item_id == "dish_valley_surf_turf_pie" or item_id in ["dish_chanterelle_risotto", "dish_pumpkin_gnocchi", "dish_sea_grape_salad"]:
		buff = {"id": "hearty_vigor", "label": "饱足元气", "speed_mult": 1.06, "effort_mult": 0.70, "remaining_sec": 720.0, "fishing_bite_bonus_sec": 0.0, "resonance": ""}
	elif item_id.begins_with("dish_"):
		if "parfait" in item_id or "tart" in item_id or "pie" in item_id or "pancake" in item_id or "cookie" in item_id or "shortbread" in item_id or "jam" in item_id or "jelly" in item_id:
			buff = {"id": "sweet_cheer", "label": "甘甜提神", "speed_mult": 1.05, "effort_mult": 0.85, "remaining_sec": 480.0, "fishing_bite_bonus_sec": 0.0, "resonance": ""}
		else:
			buff = {"id": "hearty_vigor", "label": "饱足元气", "speed_mult": 1.06, "effort_mult": 0.70, "remaining_sec": 720.0, "fishing_bite_bonus_sec": 0.0, "resonance": ""}
	elif item_id.begins_with("fruit_") or item_id == "forage_wild_berry":
		buff = {"id": "sweet_cheer", "label": "果香清爽", "speed_mult": 1.04, "effort_mult": 0.88, "remaining_sec": 300.0, "fishing_bite_bonus_sec": 0.0, "resonance": ""}
	if buff.is_empty():
		return {"granted": false}
	var rainy := _is_rainy_weather(weather_id, is_raining)
	var proc_aff := String(proc_eval.get("resonance_affinity", ""))
	var resonance := ""
	if rainy and (proc_aff == "rainy_cozy" or RAINY_COZY_DISH_IDS.has(item_id) or "potage" in item_id or "chowder" in item_id or "stew" in item_id or "dashi" in item_id or "tea" in item_id or "risotto" in item_id):
		resonance = "rainy_cozy"
		buff["label"] = "雨日暖意"
		buff["speed_mult"] = clampf(maxf(float(buff["speed_mult"]), 1.06), 1.04, 1.08)
		buff["effort_mult"] = minf(float(buff["effort_mult"]), 0.72)
		buff["remaining_sec"] = float(buff["remaining_sec"]) * RAINY_COZY_BUFF_MULT
	elif not rainy and (proc_aff == "breezy_pace" or BREEZY_PACE_DISH_IDS.has(item_id) or terroir in ["ocean", "lake", "river", "clifftop"] or "salad" in item_id or "parfait" in item_id):
		resonance = "breezy_pace"
		buff["label"] = "清风轻步"
		buff["speed_mult"] = 1.08
		buff["fishing_bite_bonus_sec"] = BREEZY_PACE_FISHING_BONUS_SEC
	buff["resonance"] = resonance
	if peak:
		buff["remaining_sec"] = float(buff["remaining_sec"]) * PEAK_SEASON_BUFF_MULT
		buff["peak_season"] = true
	if not terroir.is_empty():
		buff["terroir"] = terroir
	if bool(slot_md.get("rare_cut", false)):
		buff["rare_cut"] = true
	buff["speed_mult"] = clampf(float(buff["speed_mult"]), 1.04, 1.08)
	var b_cid := _norm_buff_cid(cid)
	if b_cid == "clover":
		active_buff = buff
	else:
		active_buffs_by_cid[b_cid] = buff
	return {"granted": true, "buff": buff.duplicate(true)}


func tick_buff(delta: float) -> void:
	if is_nan(delta) or not is_finite(delta) or delta <= 0.0:
		return
	if not active_buff.is_empty():
		var rem := float(active_buff.get("remaining_sec", 0.0)) - delta
		if rem <= 0.0:
			active_buff.clear()
		else:
			active_buff["remaining_sec"] = rem
	if not active_buffs_by_cid.is_empty():
		var expired_cids: Array[String] = []
		for ck in active_buffs_by_cid.keys():
			var bd_v: Variant = active_buffs_by_cid[ck]
			if not (bd_v is Dictionary) or (bd_v as Dictionary).is_empty():
				expired_cids.append(String(ck))
				continue
			var bd := bd_v as Dictionary
			var r_c := float(bd.get("remaining_sec", 0.0)) - delta
			if r_c <= 0.0:
				expired_cids.append(String(ck))
			else:
				bd["remaining_sec"] = r_c
		for ek in expired_cids:
			active_buffs_by_cid.erase(ek)


func has_active_buff(cid: String = "clover") -> bool:
	var bd := _buff_dict_for(cid)
	return not bd.is_empty() and float(bd.get("remaining_sec", 0.0)) > 0.0


func get_move_speed_multiplier(cid: String = "clover") -> float:
	if not has_active_buff(cid):
		return 1.0
	return clampf(float(_buff_dict_for(cid).get("speed_mult", 1.0)), 1.0, 1.08)


func get_effort_multiplier(cid: String = "clover") -> float:
	if not has_active_buff(cid):
		return 1.0
	return clampf(float(_buff_dict_for(cid).get("effort_mult", 1.0)), 0.5, 1.0)


func get_buff_resonance(cid: String = "clover") -> String:
	if not has_active_buff(cid):
		return ""
	return String(_buff_dict_for(cid).get("resonance", ""))


func get_fishing_bite_bonus_sec(cid: String = "clover") -> float:
	if not has_active_buff(cid):
		return 0.0
	var bd := _buff_dict_for(cid)
	if get_buff_resonance(cid) == "breezy_pace" or String(bd.get("id", "")) == "breezy_pace":
		return BREEZY_PACE_FISHING_BONUS_SEC
	return clampf(float(bd.get("fishing_bite_bonus_sec", 0.0)), 0.0, 0.25)


func get_active_buff_summary(cid: String = "clover") -> Dictionary:
	if not has_active_buff(cid):
		return {}
	return _buff_dict_for(cid).duplicate(true)


func consume_served_dish_portion(
	dish_record: Dictionary,
	eater_cid: String,
	db: IsleContentDBScript,
	weather_id: String = "",
	is_raining: bool = false
) -> Dictionary:
	## Consumes 1 serving from a placed tabletop or picnic dish (served_portions 2 -> 1 -> 0).
	if dish_record.is_empty():
		return {"ok": false, "reason": "missing_dish"}
	var md_v: Variant = dish_record.get("meta", {})
	if not (md_v is Dictionary):
		return {"ok": false, "reason": "not_served_dish"}
	var md := md_v as Dictionary
	if bool(md.get("keepsake", false)):
		return {"ok": false, "reason": "keepsake_protected"}
	var rem := int(md.get("served_portions", 0))
	if rem <= 0:
		return {"ok": false, "reason": "no_portions_left"}
	var iid := String(dish_record.get("id", dish_record.get("item_id", "")))
	var next_rem := rem - 1
	md["served_portions"] = next_rem
	md["last_eaten_by"] = eater_cid
	dish_record["meta"] = md
	var buff_res := {}
	if not eater_cid.strip_edges().is_empty():
		buff_res = apply_eat_buff(iid, dish_record, db, weather_id, is_raining, eater_cid)
	return {
		"ok": true,
		"item_id": iid,
		"eater": eater_cid,
		"remaining_portions": next_rem,
		"depleted": next_rem <= 0,
		"buff": buff_res,
	}


static func can_serve_dish_to_picnic(
	basket_placement: Dictionary,
	slot_idx: int,
	pockets: Variant,
	db: IsleContentDBScript,
	allow_protected: bool = false
) -> Dictionary:
	if basket_placement.is_empty() or pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var bid := String(basket_placement.get("item_id", basket_placement.get("id", "")))
	if not is_picnic_basket(bid):
		return {"ok": false, "reason": "not_picnic_basket"}
	var cur := get_picnic_dishes(basket_placement)
	if cur.size() >= PICNIC_BASKET_MAX_DISHES:
		return {"ok": false, "reason": "picnic_full"}
	var sd := _peek_pocket_slot(pockets, slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	if iid == "spoiled_food" or not is_dish_item(iid, db):
		return {"ok": false, "reason": "not_dish"}
	var smd: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
	if bool(smd.get("locked", false)) or (not allow_protected and is_item_protected(sd)):
		return {"ok": false, "reason": "item_protected"}
	return {"ok": true, "item_id": iid, "next_index": cur.size()}


static func serve_dish_to_picnic(
	basket_placement: Dictionary,
	slot_idx: int,
	pockets: Variant,
	db: IsleContentDBScript,
	cooked_by: String = "clover",
	allow_protected: bool = false
) -> Dictionary:
	var chk := can_serve_dish_to_picnic(basket_placement, slot_idx, pockets, db, allow_protected)
	if not bool(chk.get("ok", false)):
		return chk
	var sd := _peek_pocket_slot(pockets, slot_idx)
	var iid := String(sd.get("id", ""))
	var var_s := String(sd.get("variant", ""))
	var rm: Dictionary = pockets.remove_slot(slot_idx, 1) as Dictionary
	if not bool(rm.get("ok", false)):
		return rm
	var rem_d: Dictionary = (rm.get("removed", {}) as Dictionary) if (rm.get("removed") is Dictionary) else {}
	var taken_meta: Dictionary = (rem_d.get("meta", {}) as Dictionary) if (rem_d.get("meta") is Dictionary) else {}
	var served_meta := make_served_dish_meta(iid, taken_meta, cooked_by, -1, db, var_s)
	var bmd: Dictionary = (basket_placement.get("meta", {}) as Dictionary).duplicate(true) if (basket_placement.get("meta") is Dictionary) else {}
	var dishes: Array = (bmd.get("picnic_dishes", []) as Array).duplicate(true) if (bmd.get("picnic_dishes") is Array) else []
	var entry := {"id": iid, "variant": var_s, "meta": served_meta}
	dishes.append(entry)
	bmd["picnic_dishes"] = dishes
	basket_placement["meta"] = bmd
	return {
		"ok": true,
		"dish_index": dishes.size() - 1,
		"dish": entry.duplicate(true),
		"count": dishes.size(),
	}


func taste_picnic_dish(
	basket_placement: Dictionary,
	dish_index: int,
	eater_cid: String,
	db: IsleContentDBScript,
	weather_id: String = "",
	is_raining: bool = false
) -> Dictionary:
	if basket_placement.is_empty():
		return {"ok": false, "reason": "missing_basket"}
	var bmd: Dictionary = (basket_placement.get("meta", {}) as Dictionary).duplicate(true) if (basket_placement.get("meta") is Dictionary) else {}
	var dishes: Array = (bmd.get("picnic_dishes", []) as Array).duplicate(true) if (bmd.get("picnic_dishes") is Array) else []
	if dishes.is_empty():
		return {"ok": false, "reason": "picnic_empty"}
	var idx := dish_index
	if idx < 0 or idx >= dishes.size():
		idx = -1
		for i in range(dishes.size()):
			if dishes[i] is Dictionary and is_served_tabletop_dish(dishes[i] as Dictionary):
				idx = i
				break
	if idx < 0:
		return {"ok": false, "reason": "no_portions_left"}
	var dish_d := (dishes[idx] as Dictionary).duplicate(true)
	var res := consume_served_dish_portion(dish_d, eater_cid, db, weather_id, is_raining)
	if not bool(res.get("ok", false)):
		return res
	if bool(res.get("depleted", false)):
		dishes.remove_at(idx)
	else:
		dishes[idx] = dish_d
	if dishes.is_empty():
		bmd.erase("picnic_dishes")
	else:
		bmd["picnic_dishes"] = dishes
	basket_placement["meta"] = bmd
	res["dish_index"] = idx
	res["remaining_dishes"] = dishes.size()
	return res


static func pack_up_picnic_dishes(basket_placement: Dictionary, pockets: Variant, _db: IsleContentDBScript = null) -> Dictionary:
	if basket_placement.is_empty() or pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	var bmd: Dictionary = (basket_placement.get("meta", {}) as Dictionary).duplicate(true) if (basket_placement.get("meta") is Dictionary) else {}
	var dishes: Array = (bmd.get("picnic_dishes", []) as Array).duplicate(true) if (bmd.get("picnic_dishes") is Array) else []
	if dishes.is_empty():
		return {"ok": true, "packed": 0}
	var sim_add: Array = []
	var cleaned: Array[Dictionary] = []
	for dv in dishes:
		if not (dv is Dictionary):
			continue
		var dd := dv as Dictionary
		var iid := String(dd.get("id", ""))
		var var_s := String(dd.get("variant", ""))
		var dm: Dictionary = (dd.get("meta", {}) as Dictionary).duplicate(true) if (dd.get("meta") is Dictionary) else {}
		dm.erase("served_portions")
		dm.erase("last_eaten_by")
		sim_add.append({"id": iid, "qty": 1, "variant": var_s, "meta": dm})
		cleaned.append({"id": iid, "variant": var_s, "meta": dm})
	if not bool(pockets.can_replace_items({}, sim_add)):
		return {"ok": false, "reason": "pocket_full"}
	for cd in cleaned:
		var ar: Dictionary = pockets.add_item(String(cd["id"]), 1, -1, String(cd["variant"]), cd["meta"] as Dictionary) as Dictionary
		if not bool(ar.get("ok", false)):
			return {"ok": false, "reason": "add_failed"}
	bmd.erase("picnic_dishes")
	basket_placement["meta"] = bmd
	return {"ok": true, "packed": cleaned.size()}


func advance_running_freshness(
	dt_sec: float,
	pockets: Variant,
	home: Variant,
	db: IsleContentDBScript,
	has_powered_fridge: bool,
	max_slots: int = 40,
	tile_map: Variant = null,
	extra_pockets: Array = [],
	extra_homes: Array = []
) -> Dictionary:
	## Advances shelf life ONLY during active gameplay runtime (NEVER called for offline catchup!).
	## Covers pockets, storage, fridge, and active-runtime served tabletop & picnic dishes (non-keepsake, served_portions > 0)
	## across the hero home AND any secondary player_home instances passed via `extra_homes`.
	if is_nan(dt_sec) or not is_finite(dt_sec) or dt_sec <= 0.0 or db == null:
		return {"changed": false, "spoiled_count": 0, "spoiled_names": [], "state_changed": false, "overflow_count": 0}
	_accum_ambient_sec += dt_sec
	var amb_step := int(floor(_accum_ambient_sec))
	if amb_step > 0:
		_accum_ambient_sec -= float(amb_step)

	# Always advance chilled accumulators at chilled rates; unchilled fridges use `amb_step`.
	# This ensures multi-home worlds with mixed chilled/unchilled fridges advance accurately in one pass.
	_accum_fridge_raw_sec += dt_sec / FRIDGE_MULT_RAW
	_accum_fridge_dish_sec += dt_sec / FRIDGE_MULT_DISH
	_accum_fridge_produce_sec += dt_sec / FRIDGE_MULT_PRODUCE
	var chill_raw_step := int(floor(_accum_fridge_raw_sec))
	if chill_raw_step > 0:
		_accum_fridge_raw_sec -= float(chill_raw_step)
	var chill_dish_step := int(floor(_accum_fridge_dish_sec))
	if chill_dish_step > 0:
		_accum_fridge_dish_sec -= float(chill_dish_step)
	var chill_prod_step := int(floor(_accum_fridge_produce_sec))
	if chill_prod_step > 0:
		_accum_fridge_produce_sec -= float(chill_prod_step)

	var any_chill_step := (chill_raw_step > 0 or chill_dish_step > 0 or chill_prod_step > 0)
	if amb_step <= 0 and not any_chill_step:
		return {"changed": false, "spoiled_count": 0, "spoiled_names": [], "state_changed": false, "overflow_count": 0}

	var total_spoiled := 0
	var total_overflow := 0
	var spoiled_names: Array[String] = []
	var any_changed := false
	var any_state_changed := false

	var st_cap_resolved := max_slots
	var overflow_arr_ref: Variant = null
	var st_arr_ref: Variant = null
	var storage_spoilage := false
	if home != null:
		overflow_arr_ref = home.get("migration_overflow")
		st_arr_ref = home.get("storage_items")
		if home.has_method("get_storage_capacity"):
			var hc := int(home.call("get_storage_capacity"))
			if hc > 0:
				st_cap_resolved = mini(hc, max_slots) if (max_slots > 0 and max_slots < 40) else hc
		if st_arr_ref is Array and amb_step > 0 and has_any_perishable(st_arr_ref as Array, db):
			var r_s := _decay_item_list(st_arr_ref as Array, amb_step, false, db, st_cap_resolved, overflow_arr_ref)
			total_spoiled += int(r_s["spoiled_count"])
			storage_spoilage = storage_spoilage or int(r_s["spoiled_count"]) > 0
			total_overflow += int(r_s.get("overflow_count", 0))
			for nm_s: String in (r_s["spoiled_names"] as Array[String]):
				if not spoiled_names.has(nm_s):
					spoiled_names.append(nm_s)
			any_changed = any_changed or bool(r_s["changed"])
			any_state_changed = any_state_changed or bool(r_s["state_changed"])
		var fr_arr: Variant = home.get("fridge_items")
		var fr_r_s := chill_raw_step if has_powered_fridge else amb_step
		var fr_d_s := chill_dish_step if has_powered_fridge else amb_step
		var fr_p_s := chill_prod_step if has_powered_fridge else amb_step
		var any_fr_home := (fr_r_s > 0 or fr_d_s > 0 or fr_p_s > 0)
		if fr_arr is Array and any_fr_home and has_any_perishable(fr_arr as Array, db):
			var fr_cap := mini(40, max_slots) if max_slots > 0 else 40
			var tier_steps := {
				TIER_RAW: fr_r_s,
				TIER_DISH: fr_d_s,
				TIER_PRODUCE: fr_p_s,
			}
			var r_f := _decay_item_list(fr_arr as Array, maxi(fr_r_s, maxi(fr_d_s, fr_p_s)), has_powered_fridge, db, fr_cap, overflow_arr_ref, tier_steps)
			total_spoiled += int(r_f["spoiled_count"])
			total_overflow += int(r_f.get("overflow_count", 0))
			for nm_f: String in (r_f["spoiled_names"] as Array[String]):
				if not spoiled_names.has(nm_f):
					spoiled_names.append(nm_f)
			any_changed = any_changed or bool(r_f["changed"])
			any_state_changed = any_state_changed or bool(r_f["state_changed"])

	for eh_v in extra_homes:
		var eh_obj: Variant = eh_v
		var eh_chilled := false
		var eh_max_slots := 40
		if eh_v is Dictionary:
			var ehd := eh_v as Dictionary
			eh_obj = ehd.get("home", null)
			eh_chilled = bool(ehd.get("chilled", false))
			eh_max_slots = int(ehd.get("max_slots", 40))
		elif eh_obj != null and eh_obj.has_method("has_placed_fridge"):
			eh_chilled = bool(eh_obj.call("has_placed_fridge", db, tile_map))
		if eh_obj == null or eh_obj == home:
			continue
		var eh_ov: Variant = eh_obj.get("migration_overflow")
		var eh_st: Variant = eh_obj.get("storage_items")
		var eh_cap := eh_max_slots
		if eh_obj.has_method("get_storage_capacity"):
			var ehc := int(eh_obj.call("get_storage_capacity"))
			if ehc > 0:
				eh_cap = ehc
		var eh_spoil := false
		if eh_st is Array and amb_step > 0 and has_any_perishable(eh_st as Array, db):
			var r_es := _decay_item_list(eh_st as Array, amb_step, false, db, eh_cap, eh_ov)
			total_spoiled += int(r_es["spoiled_count"])
			eh_spoil = eh_spoil or int(r_es["spoiled_count"]) > 0
			total_overflow += int(r_es.get("overflow_count", 0))
			for nm_es: String in (r_es["spoiled_names"] as Array[String]):
				if not spoiled_names.has(nm_es):
					spoiled_names.append(nm_es)
			any_changed = any_changed or bool(r_es["changed"])
			any_state_changed = any_state_changed or bool(r_es["state_changed"])
		var eh_fr: Variant = eh_obj.get("fridge_items")
		var efr_r := chill_raw_step if eh_chilled else amb_step
		var efr_d := chill_dish_step if eh_chilled else amb_step
		var efr_p := chill_prod_step if eh_chilled else amb_step
		if eh_fr is Array and (efr_r > 0 or efr_d > 0 or efr_p > 0) and has_any_perishable(eh_fr as Array, db):
			var eh_tiers := {TIER_RAW: efr_r, TIER_DISH: efr_d, TIER_PRODUCE: efr_p}
			var r_ef := _decay_item_list(eh_fr as Array, maxi(efr_r, maxi(efr_d, efr_p)), eh_chilled, db, 40, eh_ov, eh_tiers)
			total_spoiled += int(r_ef["spoiled_count"])
			total_overflow += int(r_ef.get("overflow_count", 0))
			for nm_ef: String in (r_ef["spoiled_names"] as Array[String]):
				if not spoiled_names.has(nm_ef):
					spoiled_names.append(nm_ef)
			any_changed = any_changed or bool(r_ef["changed"])
			any_state_changed = any_state_changed or bool(r_ef["state_changed"])
		if amb_step > 0 and has_any_perishable_tabletop(eh_obj, null, db):
			var r_etb := _decay_tabletop_and_picnic_dishes(eh_obj, null, amb_step, db, eh_st, eh_cap, eh_ov)
			total_spoiled += int(r_etb["spoiled_count"])
			eh_spoil = eh_spoil or int(r_etb["spoiled_count"]) > 0
			total_overflow += int(r_etb.get("overflow_count", 0))
			for nm_etb: String in (r_etb["spoiled_names"] as Array[String]):
				if not spoiled_names.has(nm_etb):
					spoiled_names.append(nm_etb)
			any_changed = any_changed or bool(r_etb["changed"])
			any_state_changed = any_state_changed or bool(r_etb["state_changed"])
		if eh_spoil and eh_st is Array:
			eh_obj.set("storage_items", eh_st)

	if pockets != null and amb_step > 0 and has_any_perishable(pockets.slots as Array, db):
		var r_p := _decay_pocket_slots(pockets, amb_step, db, st_arr_ref, st_cap_resolved, overflow_arr_ref)
		total_spoiled += int(r_p["spoiled_count"])
		storage_spoilage = storage_spoilage or int(r_p["spoiled_count"]) > 0
		total_overflow += int(r_p.get("overflow_count", 0))
		for nm_p: String in (r_p["spoiled_names"] as Array[String]):
			if not spoiled_names.has(nm_p):
				spoiled_names.append(nm_p)
		any_changed = any_changed or bool(r_p["changed"])
		any_state_changed = any_state_changed or bool(r_p["state_changed"])

	if amb_step > 0 and not extra_pockets.is_empty():
		for epk in extra_pockets:
			if epk == null or epk == pockets:
				continue
			var ep_slots: Variant = epk.get("slots")
			if ep_slots is Array and has_any_perishable(ep_slots as Array, db):
				# Non-hero pockets decay identically without spilling spoiled items into Clover's private home storage.
				var r_ep := _decay_pocket_slots(epk, amb_step, db, null, 0, null)
				total_spoiled += int(r_ep["spoiled_count"])
				total_overflow += int(r_ep.get("overflow_count", 0))
				for nm_ep: String in (r_ep["spoiled_names"] as Array[String]):
					if not spoiled_names.has(nm_ep):
						spoiled_names.append(nm_ep)
				any_changed = any_changed or bool(r_ep["changed"])
				any_state_changed = any_state_changed or bool(r_ep["state_changed"])

	if amb_step > 0 and has_any_perishable_tabletop(home, tile_map, db):
		var r_tb := _decay_tabletop_and_picnic_dishes(home, tile_map, amb_step, db, st_arr_ref, st_cap_resolved, overflow_arr_ref)
		total_spoiled += int(r_tb["spoiled_count"])
		storage_spoilage = storage_spoilage or int(r_tb["spoiled_count"]) > 0
		total_overflow += int(r_tb.get("overflow_count", 0))
		for nm_tb: String in (r_tb["spoiled_names"] as Array[String]):
			if not spoiled_names.has(nm_tb):
				spoiled_names.append(nm_tb)
		any_changed = any_changed or bool(r_tb["changed"])
		any_state_changed = any_state_changed or bool(r_tb["state_changed"])

	# Expired stacks may also enter storage from pockets and served dishes.
	# Advancing the freshness timer alone leaves available quantities intact.
	if storage_spoilage and st_arr_ref is Array:
		home.set("storage_items", st_arr_ref)
	return {
		"changed": any_changed,
		"spoiled_count": total_spoiled,
		"spoiled_names": spoiled_names,
		"state_changed": any_state_changed,
		"overflow_count": total_overflow,
	}


static func _deposit_spoiled_safely(arr: Variant, qty: int, max_slots: int, overflow_arr: Variant, spoiled_meta: Dictionary = {}) -> int:
	if qty <= 0:
		return 0
	var rem := qty
	var want_gift := _is_harbor_gift_meta(spoiled_meta)
	if arr is Array:
		var dst := arr as Array
		for i in range(dst.size()):
			if rem <= 0:
				break
			var st := dst[i] as Dictionary
			if String(st.get("id", "")) == "spoiled_food" and _is_harbor_gift_meta(st.get("meta", {})) == want_gift:
				var cur := int(st.get("qty", 0))
				var add_n := mini(rem, maxi(0, 10 - cur))
				if add_n > 0:
					st["qty"] = cur + add_n
					dst[i] = st
					rem -= add_n
		while rem > 0 and (max_slots <= 0 or dst.size() < max_slots):
			var chunk := mini(rem, 10)
			dst.append({"id": "spoiled_food", "qty": chunk, "durability": 0, "variant": "", "meta": spoiled_meta.duplicate(true)})
			rem -= chunk
	if rem > 0 and overflow_arr is Array:
		var ov := overflow_arr as Array
		for oi in range(ov.size()):
			if rem <= 0:
				break
			var ost := ov[oi] as Dictionary
			if String(ost.get("id", "")) == "spoiled_food" and _is_harbor_gift_meta(ost.get("meta", {})) == want_gift:
				var ocur := int(ost.get("qty", 0))
				var oadd := mini(rem, maxi(0, 10 - ocur))
				if oadd > 0:
					ost["qty"] = ocur + oadd
					ov[oi] = ost
					rem -= oadd
		while rem > 0:
			var ochunk := mini(rem, 10)
			ov.append({"id": "spoiled_food", "qty": ochunk, "durability": 0, "variant": "", "meta": spoiled_meta.duplicate(true)})
			rem -= ochunk
	return rem


static func _decay_single_served_dish_meta(iid: String, md: Dictionary, step_sec: int, db: IsleContentDBScript, variant_str: String = "") -> Dictionary:
	var eff_sec := get_effective_shelf_life_sec(iid, md, db, variant_str)
	if eff_sec <= 0:
		return {"changed": false, "spoiled": false, "state_changed": false, "meta": md}
	var old_state := String(md.get("fresh_state", STATE_FRESH))
	var units := extract_unit_seconds({"qty": 1, "meta": md}, eff_sec)
	var next_u := units[0] - step_sec
	if next_u <= 0:
		return {"changed": true, "spoiled": true, "state_changed": true, "meta": md}
	var new_state := compute_state_from_rem(next_u, eff_sec)
	var upd_m := md.duplicate(true)
	upd_m["fresh_u"] = [next_u]
	upd_m["fresh_state"] = new_state
	return {"changed": true, "spoiled": false, "state_changed": new_state != old_state, "meta": upd_m}


static func _decay_tabletop_and_picnic_dishes(
	home: Variant,
	tile_map: Variant,
	step_sec: int,
	db: IsleContentDBScript,
	storage_arr: Variant,
	storage_cap: int,
	overflow_arr: Variant
) -> Dictionary:
	## Active-runtime-only decay for served tabletop & picnic dishes (served_portions > 0, non-keepsake).
	var spoiled_normal := 0
	var spoiled_gift := 0
	var spoiled_names: Array[String] = []
	var changed := false
	var state_changed := false

	if home != null and home.get("rooms") is Dictionary:
		var rooms_d := home.get("rooms") as Dictionary
		for rk in rooms_d.keys():
			var room_v: Variant = rooms_d[rk]
			if not (room_v is Dictionary):
				continue
			var room_d := room_v as Dictionary
			var r_items_v: Variant = room_d.get("items", [])
			if not (r_items_v is Array):
				continue
			var r_items := r_items_v as Array
			for i in range(r_items.size() - 1, -1, -1):
				var it_v: Variant = r_items[i]
				if not (it_v is Dictionary):
					continue
				var it := it_v as Dictionary
				if not is_served_tabletop_dish(it):
					continue
				var md: Dictionary = it.get("meta", {}) as Dictionary
				if bool(md.get("keepsake", false)):
					continue
				var iid := String(it.get("id", ""))
				var d_res := _decay_single_served_dish_meta(iid, md, step_sec, db, String(it.get("variant", "")))
				if not bool(d_res["changed"]):
					continue
				changed = true
				state_changed = state_changed or bool(d_res["state_changed"])
				if bool(d_res["spoiled"]):
					r_items.remove_at(i)
					if _is_harbor_gift_meta(md):
						spoiled_gift += 1
					else:
						spoiled_normal += 1
					var nm := db.get_item_name(iid)
					if not spoiled_names.has(nm):
						spoiled_names.append(nm)
				else:
					var upd_it := it.duplicate(false)
					upd_it["meta"] = d_res["meta"]
					r_items[i] = upd_it
			room_d["items"] = r_items
			rooms_d[rk] = room_d

	if tile_map != null and not bool(tile_map.get("write_fence")) and tile_map.get("placements") is Dictionary:
		var pls := tile_map.get("placements") as Dictionary
		var remove_pids: Array[String] = []
		for pid_k in pls.keys():
			var pd_v: Variant = pls[pid_k]
			if not (pd_v is Dictionary):
				continue
			var pd := pd_v as Dictionary
			var piid := String(pd.get("item_id", ""))
			if is_picnic_basket(piid) and has_picnic_dishes(pd):
				var bmd: Dictionary = (pd.get("meta", {}) as Dictionary).duplicate(true)
				var dishes: Array = (bmd.get("picnic_dishes", []) as Array).duplicate(true)
				var basket_changed := false
				for di in range(dishes.size() - 1, -1, -1):
					if not (dishes[di] is Dictionary):
						continue
					var dd := dishes[di] as Dictionary
					if not is_served_tabletop_dish(dd):
						continue
					var dmd: Dictionary = dd.get("meta", {}) as Dictionary
					if bool(dmd.get("keepsake", false)):
						continue
					var diid := String(dd.get("id", ""))
					var dr := _decay_single_served_dish_meta(diid, dmd, step_sec, db, String(dd.get("variant", "")))
					if not bool(dr["changed"]):
						continue
					changed = true
					basket_changed = true
					state_changed = state_changed or bool(dr["state_changed"])
					if bool(dr["spoiled"]):
						dishes.remove_at(di)
						if _is_harbor_gift_meta(dmd):
							spoiled_gift += 1
						else:
							spoiled_normal += 1
						var dnm := db.get_item_name(diid)
						if not spoiled_names.has(dnm):
							spoiled_names.append(dnm)
					else:
						var upd_dd := dd.duplicate(false)
						upd_dd["meta"] = dr["meta"]
						dishes[di] = upd_dd
				if basket_changed:
					if dishes.is_empty():
						bmd.erase("picnic_dishes")
					else:
						bmd["picnic_dishes"] = dishes
					pd["meta"] = bmd
					pls[pid_k] = pd
			elif is_served_tabletop_dish(pd):
				var pmd: Dictionary = pd.get("meta", {}) as Dictionary
				if bool(pmd.get("keepsake", false)):
					continue
				var pr := _decay_single_served_dish_meta(piid, pmd, step_sec, db, String(pd.get("variant", "")))
				if not bool(pr["changed"]):
					continue
				changed = true
				state_changed = state_changed or bool(pr["state_changed"])
				if bool(pr["spoiled"]):
					remove_pids.append(String(pid_k))
					if _is_harbor_gift_meta(pmd):
						spoiled_gift += 1
					else:
						spoiled_normal += 1
					var pnm := db.get_item_name(piid)
					if not spoiled_names.has(pnm):
						spoiled_names.append(pnm)
				else:
					pd["meta"] = pr["meta"]
					pls[pid_k] = pd
		for rpid in remove_pids:
			if tile_map.has_method("remove_placement"):
				tile_map.call("remove_placement", rpid)
			else:
				pls.erase(rpid)

	var overflow := 0
	if spoiled_normal > 0:
		overflow += _deposit_spoiled_safely(storage_arr, spoiled_normal, storage_cap, overflow_arr, {})
	if spoiled_gift > 0:
		overflow += _deposit_spoiled_safely(storage_arr, spoiled_gift, storage_cap, overflow_arr, {"harbor_gift": true, "sell_price_override": 0})
	return {
		"changed": changed,
		"spoiled_count": spoiled_normal + spoiled_gift,
		"spoiled_names": spoiled_names,
		"state_changed": state_changed,
		"overflow_count": overflow,
	}


static func _decay_pocket_slots(pockets: Variant, step_sec: int, db: IsleContentDBScript, storage: Variant = null, capacity: int = 40, overflow_arr: Variant = null) -> Dictionary:
	var spoiled_normal := 0
	var spoiled_gift := 0
	var spoiled_names: Array[String] = []
	var changed := false
	var state_changed := false
	for i in range(pockets.slots.size()):
		var sd := pockets.slots[i] as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		var raw_md: Variant = sd.get("meta", {})
		var cur_md: Dictionary = (raw_md as Dictionary) if (raw_md is Dictionary) else {}
		var base_sec := get_effective_shelf_life_sec(iid, cur_md, db, String(sd.get("variant", "")))
		if base_sec <= 0:
			continue
		var old_state := String(cur_md.get("fresh_state", STATE_FRESH))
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
			if _is_harbor_gift_meta(cur_md):
				spoiled_gift += spo_here
			else:
				spoiled_normal += spo_here
			var nm := db.get_item_name(iid)
			if not spoiled_names.has(nm):
				spoiled_names.append(nm)
			state_changed = true
		if alive.is_empty():
			pockets.edit_slots()[i] = {}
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
			pockets.edit_slots()[i] = upd
	var overflow := 0
	if spoiled_normal > 0:
		overflow += _deposit_spoiled_safely(storage, _add_spoiled_to_pockets(pockets, spoiled_normal), capacity, overflow_arr)
	if spoiled_gift > 0:
		var meta := {"harbor_gift": true, "sell_price_override": 0}
		overflow += _deposit_spoiled_safely(storage, _add_spoiled_to_pockets(pockets, spoiled_gift, meta), capacity, overflow_arr, meta)
	return {"changed": changed, "spoiled_count": spoiled_normal + spoiled_gift, "spoiled_names": spoiled_names, "state_changed": state_changed, "overflow_count": overflow}


static func _add_spoiled_to_pockets(pockets: Variant, qty: int, spoiled_meta: Dictionary = {}) -> int:
	var rem := qty
	var want_gift := _is_harbor_gift_meta(spoiled_meta)
	# First merge into existing compatible spoiled_food stacks, then empty slots
	for i in range(pockets.slots.size()):
		if rem <= 0:
			break
		var sd := pockets.slots[i] as Dictionary
		if not sd.is_empty() and String(sd.get("id", "")) == "spoiled_food" and _is_harbor_gift_meta(sd.get("meta", {})) == want_gift:
			var cur := int(sd.get("qty", 0))
			var room := maxi(0, 10 - cur)
			var add_n := mini(rem, room)
			if add_n > 0:
				sd["qty"] = cur + add_n
				pockets.edit_slots()[i] = sd
				rem -= add_n
	for i in range(pockets.slots.size()):
		if rem <= 0:
			break
		if (pockets.slots[i] as Dictionary).is_empty():
			var add_n := mini(rem, 10)
			pockets.edit_slots()[i] = {"id": "spoiled_food", "qty": add_n, "durability": 0, "variant": "", "meta": spoiled_meta.duplicate(true)}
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
	var spoiled_normal := 0
	var spoiled_gift := 0
	var spoiled_names: Array[String] = []
	var changed := false
	var state_changed := false
	for i in range(arr.size() - 1, -1, -1):
		var sd := arr[i] as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		var tier := get_freshness_tier(iid, db)
		var raw_md: Variant = sd.get("meta", {})
		var cur_md: Dictionary = (raw_md as Dictionary) if (raw_md is Dictionary) else {}
		var base_sec := get_effective_shelf_life_sec(iid, cur_md, db, String(sd.get("variant", "")))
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
		var old_state := String(cur_md.get("fresh_state", STATE_FRESH))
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
			if _is_harbor_gift_meta(cur_md):
				spoiled_gift += spo_here
			else:
				spoiled_normal += spo_here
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
	if spoiled_normal > 0:
		overflow_count += _deposit_spoiled_safely(arr, spoiled_normal, max_slots, overflow_arr, {})
	if spoiled_gift > 0:
		overflow_count += _deposit_spoiled_safely(arr, spoiled_gift, max_slots, overflow_arr, {"harbor_gift": true, "sell_price_override": 0})
	return {"changed": changed, "spoiled_count": spoiled_normal + spoiled_gift, "spoiled_names": spoiled_names, "state_changed": state_changed, "overflow_count": overflow_count}


# =============================================================================
# Variant 3 · Hot Custom-Dish Aroma & Weather-Coupled Ecology Chemistry
# =============================================================================

static func _infer_dish_aroma_tag_and_heat(item_id: String, proc_eval: Dictionary = {}) -> Dictionary:
	var id_l := item_id.strip_edges().to_lower()
	var bk := String(proc_eval.get("buff_kind", ""))
	if not proc_eval.is_empty() and bool(proc_eval.get("ok", false)):
		match bk:
			"warm_stride":
				return {"tag": "savory_broth", "is_hot": true, "emote": "tea"}
			"sweet_cheer":
				return {"tag": "sweet_bake", "is_hot": true, "emote": "sparkle"}
			_:
				return {"tag": "spiced_comfort", "is_hot": true, "emote": "heart"}
	if "tea" in id_l or "coffee" in id_l:
		return {"tag": "floral_tea", "is_hot": true, "emote": "tea"}
	if "dashi" in id_l or "stew" in id_l or "potage" in id_l or "chowder" in id_l or "risotto" in id_l or "gnocchi" in id_l:
		return {"tag": "savory_broth", "is_hot": true, "emote": "heart"}
	if "grilled" in id_l or "seared" in id_l or "ajillo" in id_l or "pie" in id_l:
		return {"tag": "smoky_grill", "is_hot": true, "emote": "star"}
	if "tart" in id_l or "pancake" in id_l or "cookie" in id_l or "shortbread" in id_l:
		return {"tag": "sweet_bake", "is_hot": not ("cookie" in id_l or "shortbread" in id_l), "emote": "sparkle"}
	if "salad" in id_l or "parfait" in id_l or "jam" in id_l or "jelly" in id_l:
		return {"tag": "fresh_herb", "is_hot": false, "emote": "happy"}
	if id_l.begins_with("dish_"):
		return {"tag": "spiced_comfort", "is_hot": true, "emote": "heart"}
	return {"tag": "", "is_hot": false, "emote": ""}


static func compute_dish_aroma_profile(
	item_id: String,
	slot_meta: Dictionary = {},
	db: IsleContentDBScript = null,
	variant_str: String = "",
	weather_id: String = "",
	is_raining: bool = false,
	shelter_factor: float = 0.0
) -> Dictionary:
	## Computes emergent aroma plume properties for any standard or procedural `pc1|` custom dish.
	if item_id.is_empty() or item_id == "spoiled_food":
		return {"ok": false, "reason": "not_aromatic_dish"}
	var is_custom := IsleProceduralCookingScript.is_procedural_dish(item_id, variant_str, slot_meta)
	if not is_dish_item(item_id, db) and item_id != "cafe_takeout_coffee" and not is_custom:
		return {"ok": false, "reason": "not_dish"}
	var proc_eval: Dictionary = {}
	if is_custom:
		var use_dna := variant_str if variant_str.begins_with("pc1|") else String(slot_meta.get("cook_dna", ""))
		if not use_dna.is_empty():
			proc_eval = IsleProceduralCookingScript.evaluate_dna(use_dna, db)
	var base := _infer_dish_aroma_tag_and_heat(item_id, proc_eval)
	var is_hot := bool(base["is_hot"])
	var peak := bool(slot_meta.get("peak_season", false)) or bool(slot_meta.get("rare_cut", false))
	var radius_m := 6.5 if is_hot else 4.2
	var intensity := 0.92 if is_hot else 0.45
	var duration_sec := 150.0 if is_hot else 75.0
	if is_custom:
		radius_m += 1.2
		intensity += 0.18
	if peak:
		radius_m += 0.85
		intensity += 0.16
		duration_sec *= 1.18
	var rainy := _is_rainy_weather(weather_id, is_raining)
	var sf := clampf(shelter_factor, 0.0, 1.0)
	if is_hot and sf >= 0.72:
		intensity *= 1.22 if rainy else 1.10
		radius_m *= 1.12
		duration_sec *= 1.20
	elif is_hot and rainy and sf < 0.72:
		radius_m *= 0.68
		intensity *= 0.78
		duration_sec *= 0.72
	return {
		"ok": true,
		"dish_id": item_id,
		"aroma_tag": String(base["tag"]),
		"is_hot": is_hot,
		"is_custom": is_custom,
		"peak_season": peak,
		"delight_emote": String(base["emote"]),
		"radius_m": clampf(radius_m, 2.5, 10.5),
		"intensity": clampf(intensity, 0.2, 1.5),
		"steam_rate": clampf(intensity * (0.85 if is_hot else 0.0), 0.0, 1.0),
		"duration_sec": duration_sec,
		"shelter_factor": sf,
		"cooked_by": String(slot_meta.get("cooked_by", "clover")),
		"weather_resonance": "rainy_cozy" if (rainy and is_hot and sf >= 0.72) else ("breezy_fresh" if (not rainy and not is_hot) else "neutral"),
	}


static func build_aroma_plume_for_served_dish(
	dish_record: Dictionary,
	world_pos: Vector3,
	db: IsleContentDBScript = null,
	weather_id: String = "",
	is_raining: bool = false,
	shelter_factor: float = 0.0
) -> Dictionary:
	if dish_record.is_empty() or not world_pos.is_finite():
		return {}
	var iid := String(dish_record.get("id", dish_record.get("item_id", "")))
	var var_s := String(dish_record.get("variant", ""))
	var md: Dictionary = (dish_record.get("meta", {}) as Dictionary) if (dish_record.get("meta") is Dictionary) else {}
	var prof := compute_dish_aroma_profile(iid, md, db, var_s, weather_id, is_raining, shelter_factor)
	if not bool(prof.get("ok", false)):
		return {}
	prof["world_pos"] = world_pos
	prof["remaining_sec"] = float(prof["duration_sec"])
	prof["fade_ratio"] = 1.0
	return prof


static func evaluate_aroma_resident_reaction(
	aroma_profile: Dictionary,
	resident_prefs: Dictionary,
	dist_m: float,
	is_raining: bool = false,
	shelter_factor: float = 0.0
) -> Dictionary:
	## Deterministic reaction scorer for a nearby resident catching a hot custom dish's aroma.
	if aroma_profile.is_empty() or dist_m < 0.0:
		return {"react": false, "reaction_kind": "none", "attraction_score": 0.0, "emote": ""}
	var eff_rad := float(aroma_profile.get("radius_m", 6.5))
	if dist_m >= eff_rad:
		return {"react": false, "reaction_kind": "none", "attraction_score": 0.0, "emote": ""}
	var u := 1.0 - clampf(dist_m / maxf(0.1, eff_rad), 0.0, 1.0)
	var falloff := u * u * (3.0 - 2.0 * u)
	var score := float(aroma_profile.get("intensity", 0.8)) * falloff
	var tag := String(aroma_profile.get("aroma_tag", ""))
	var fav_tags: Array = resident_prefs.get("favorite_aromas", []) if (resident_prefs.get("favorite_aromas") is Array) else []
	var is_fav := fav_tags.has(tag)
	if is_fav:
		score *= 1.32
	if bool(aroma_profile.get("is_custom", false)):
		score *= 1.15
	if is_raining and bool(aroma_profile.get("is_hot", false)) and shelter_factor >= 0.72:
		score *= 1.25
	var reaction_kind := "none"
	var emote := String(aroma_profile.get("delight_emote", "happy"))
	if score >= 0.72:
		reaction_kind = "rainy_craving" if (is_raining and bool(aroma_profile.get("is_hot", false))) else "cozy_delight"
		emote = "tea" if reaction_kind == "rainy_craving" else ("heart" if is_fav else emote)
	elif score >= 0.35:
		reaction_kind = "aroma_approach"
	elif score >= 0.14:
		reaction_kind = "gaze_curiosity"
	return {
		"react": reaction_kind != "none",
		"reaction_kind": reaction_kind,
		"attraction_score": clampf(score, 0.0, 2.0),
		"emote": emote,
		"look_at": true if reaction_kind != "none" else false,
		"is_favorite": is_fav,
	}


static func compute_outdoor_dish_weather_decay_mult(
	is_raining: bool,
	shelter_factor: float,
	is_hot_dish: bool,
	weather_id: String = ""
) -> float:
	## Unsheltered hot dishes cool & lose aroma faster in rain; roof/eave shelter preserves warmth.
	var rainy := _is_rainy_weather(weather_id, is_raining)
	var sf := clampf(shelter_factor, 0.0, 1.0)
	if not rainy:
		return 0.95 if sf >= 0.72 else 1.0
	if is_hot_dish:
		return 0.85 if sf >= 0.72 else 1.35
	return 1.0 if sf >= 0.72 else 1.08


static func compute_soil_watering_outcome(
	is_raining: bool,
	shelter_factor: float,
	weather_id: String = "",
	dt_sec: float = 1.0
) -> Dictionary:
	var rainy := _is_rainy_weather(weather_id, is_raining)
	var sf := clampf(shelter_factor, 0.0, 1.0)
	var blocks_rain := sf >= 0.72
	var auto_watered := rainy and not blocks_rain
	var moisture_gain := (1.0 - sf) * maxf(0.0, dt_sec) if auto_watered else 0.0
	return {
		"auto_watered": auto_watered,
		"blocks_rain": blocks_rain,
		"moisture_gain": moisture_gain,
		"needs_manual_water": blocks_rain or not rainy,
	}

