extends RefCounted
class_name IslePlayerCommerce
## Unified Player Commerce & Transaction Engine for Indoor Venues and Outdoor Stalls (Phase 5).
##
## Guarantees:
##   - Zero extra IsleSave v9 modules: stores compact `last_prices` & `sold_out_pins` strictly inside
##     `tile_map.landmarks["commerce_v1"]` (completely omitted when empty for 0-diff saves).
##   - Per-item listing metadata lives in `IsleHome.rooms[room_id].items[i].meta["sale"]` (indoor)
##     and `IsleTileMap.placements[pid].meta["sale"]` (outdoor); outdoor signboard config lives in
##     `IsleTileMap.placements[pid].meta["stall"]`.
##   - Enforces strict physical conservation across 3 sale modes (`consumable`, `sample`, `replica`),
##     blocks 0 G harbor gifts, locked/occupied items, tools, key items, play_only tabletop boxes,
##     and removing occupied host tables.
##   - All state mutations execute atomically via `IsleSession.commit_op` with exact `touched_modules`.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IsleHomesteadStorageScript = preload("res://scripts/isle/facilities/isle_homestead_storage.gd")
const IsleResidentsStoreScript = preload("res://scripts/isle/core/isle_residents_store.gd")
const IsleResidentStateScript = preload("res://scripts/isle/core/isle_resident_state.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleOutdoorLayoutScript = preload("res://scripts/isle/activities/isle_outdoor_layout.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleHabitatsScript = preload("res://scripts/isle/activities/isle_habitats.gd")
const IsleHousingScript = preload("res://scripts/isle/core/isle_housing.gd")

const LANDMARK_KEY := "commerce_v1"
const MAX_PRICE: int = 99999
const MIN_PRICE: int = 1
const MAX_PRICE_MEMORY: int = 256
const MAX_SOLD_OUT_PINS: int = 128
const MAX_STALL_NAME_LEN: int = 16
const MAX_SELLER_CID_LEN: int = 32
const MAX_SIGN_DESIGN_ID_LEN: int = 64
const DEFAULT_REPLICA_PRICE: int = 300
const STALL_LINK_RADIUS_M: float = 6.0

const STALL_SIGNBOARD_ITEMS: Array[String] = [
	"furn_open_market_stall",
	"furn_wood_signpost",
	"furn_cafe_chalkboard_stand",
]

const VALID_MODES: Array[String] = [
	"consumable",
	"sample",
	"replica",
]

const VALID_SALE_KEYS: Array[String] = [
	"price",
	"seller_cid",
	"pinned",
	"mode",
]

const VALID_STALL_KEYS: Array[String] = [
	"name",
	"manager_cid",
	"sign_design_id",
]

const VALID_COMMERCE_LANDMARK_KEYS: Array[String] = [
	"last_prices",
	"sold_out_pins",
]

const TABLETOP_BOX_ITEM_IDS: Array[String] = [
	"item_tabletop_box",
	"furn_tabletop_box",
]

const FORBIDDEN_ITEM_TAGS: Array[String] = [
	"key_item",
	"no_drop",
	"no_gift",
	"keepsake",
	"currency",
	"miles_ticket",
	"nmt",
	"harbor_pass",
	"voucher",
	"onboarding",
	"quest",
	"kit",
	"tent_kit",
	"cabin_kit",
	"terminal",
	"bulletin",
	"flagpole",
	"photo",
	"villager_photo",
	"hha_trophy",
	"wetsuit",
	"spoiled",
]

const FORBIDDEN_ITEM_CATEGORIES: Array[String] = [
	"bells_bag",
	"ticket",
	"kit",
	"gift",
	"special",
	"tree",
	"recipe",
]

## UGC / pattern identity keys that make two stacks of the same `item_id` different products.
const SAMPLE_IDENTITY_KEYS: Array[String] = [
	"design_id",
	"tabletop_box_id",
	"sketch_id",
	"custom_woodcraft_id",
	"ugc_def_id",
]

const FREE_SLOT_DISPLAY_HOSTS: Array[String] = [
	"furn_open_market_stall",
	"furn_bakery_display_case",
	"furn_wooden_table",
	"furn_dining_table",
	"furn_stone_table",
	"furn_kitchen_counter",
	"furn_kitchen_island_bar",
	"furn_cafe_curved_counter",
	"furn_hutch_china_cabinet",
	"furn_gallery_plinth",
	"furn_harvest_feast_table",
	"furn_spooky_table",
]


static func _is_strict_int(raw: Variant) -> bool:
	var t := typeof(raw)
	if t == TYPE_INT:
		return true
	if t == TYPE_FLOAT:
		var fv := float(raw)
		return not is_nan(fv) and is_finite(fv) and fv == floor(fv) and absf(fv) <= 9007199254740991.0
	return false


static func _has_control_chars(s: String) -> bool:
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		if cp < 0x20 or cp == 0x7F:
			return true
		if (cp >= 0x202A and cp <= 0x202E) or (cp >= 0x2066 and cp <= 0x2069):
			return true
	return false


static func is_valid_lower_id(raw: Variant, max_len: int = MAX_SELLER_CID_LEN, allow_empty: bool = false) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if s.is_empty():
		return allow_empty
	if s.length() > max_len:
		return false
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		var ok := (cp >= 0x61 and cp <= 0x7A) or (cp >= 0x30 and cp <= 0x39) or cp == 0x5F or cp == 0x2D
		if not ok:
			return false
	return true


static func _is_valid_price(raw: Variant) -> bool:
	if not _is_strict_int(raw):
		return false
	var iv := int(raw)
	return iv >= MIN_PRICE and iv <= MAX_PRICE


static func validate_sale_meta(sale_v: Variant) -> String:
	## Strict fail-closed validator for persisted `meta["sale"]` (indoor & outdoor). Returns "" when valid.
	if not (sale_v is Dictionary):
		return "invalid_sale_type"
	var sd := sale_v as Dictionary
	for k in sd.keys():
		if not (k is String) or not (String(k) in VALID_SALE_KEYS):
			return "unknown_sale_key"
	if not sd.has("price") or typeof(sd["price"]) == TYPE_BOOL or not _is_valid_price(sd["price"]):
		return "invalid_sale_price"
	if not sd.has("pinned") or typeof(sd["pinned"]) != TYPE_BOOL:
		return "invalid_sale_pinned"
	if not sd.has("mode") or not (sd["mode"] is String):
		return "invalid_sale_mode"
	var m := String(sd["mode"])
	if _has_control_chars(m) or not (m in VALID_MODES):
		return "invalid_sale_mode"
	if not sd.has("seller_cid") or not is_valid_lower_id(sd["seller_cid"], MAX_SELLER_CID_LEN, false):
		return "invalid_sale_seller_cid"
	return ""


static func _resolve_design_id(meta: Dictionary) -> String:
	if meta.is_empty():
		return ""
	var did := String(meta.get("design_id", "")).strip_edges()
	if not did.is_empty():
		return did
	return String(meta.get("pattern_id", "")).strip_edges()


static func _resolve_tabletop_box_id(item_id: String, meta: Dictionary, db: Variant = null, ugc_registry: Variant = null) -> String:
	var bid := String(meta.get("tabletop_box_id", "")).strip_edges()
	if not bid.is_empty():
		return bid
	var ref_v: Variant = meta.get("tabletop_box_ref", null)
	if ref_v is Dictionary:
		var bid2 := String((ref_v as Dictionary).get("box_id", "")).strip_edges()
		if not bid2.is_empty():
			return bid2
	if db != null and db is Object and (db as Object).has_method("has_item") and bool((db as Object).call("has_item", item_id)):
		var def_v: Variant = (db as Object).call("get_item", item_id)
		if def_v is Dictionary:
			var bid3 := String((def_v as Dictionary).get("tabletop_box_id", "")).strip_edges()
			if not bid3.is_empty():
				return bid3
	if ugc_registry != null and ugc_registry is Object and (ugc_registry as Object).has_method("find_tabletop_box_id_by_item_id"):
		return String((ugc_registry as Object).call("find_tabletop_box_id_by_item_id", item_id)).strip_edges()
	return ""


static func _is_tabletop_box_item(item_id: String, meta: Dictionary, db: Variant = null) -> bool:
	if item_id in TABLETOP_BOX_ITEM_IDS or item_id.begins_with("ugc_tt_"):
		return true
	if not String(meta.get("tabletop_box_id", "")).strip_edges().is_empty():
		return true
	var ref_v: Variant = meta.get("tabletop_box_ref", null)
	if ref_v is Dictionary and not String((ref_v as Dictionary).get("box_id", "")).strip_edges().is_empty():
		return true
	if db != null and db is Object and (db as Object).has_method("has_item") and bool((db as Object).call("has_item", item_id)):
		if (db as Object).has_method("item_has_tag") and bool((db as Object).call("item_has_tag", item_id, "tabletop_box")):
			return true
	return false


static func _resolve_tabletop_box_license(item_id: String, meta: Dictionary, db: Variant = null, ugc_registry: Variant = null) -> String:
	if bool(meta.get("play_only", false)):
		return "play_only"
	var box_id := _resolve_tabletop_box_id(item_id, meta, db, ugc_registry)
	if ugc_registry != null and not box_id.is_empty() and ugc_registry is Object and (ugc_registry as Object).has_method("get_tabletop_box_meta"):
		var tbm_v: Variant = (ugc_registry as Object).call("get_tabletop_box_meta", box_id)
		if tbm_v is Dictionary and not (tbm_v as Dictionary).is_empty():
			return String((tbm_v as Dictionary).get("license", "play_only")).strip_edges().to_lower()
	var meta_lic := String(meta.get("license", meta.get("tabletop_box_license", ""))).strip_edges().to_lower()
	if meta_lic.is_empty() and meta.get("tabletop_box_ref") is Dictionary:
		meta_lic = String((meta["tabletop_box_ref"] as Dictionary).get("license", "")).strip_edges().to_lower()
	if meta_lic in ["allow_copy", "allow_remix", "play_only"]:
		return meta_lic
	return "play_only"


static func extract_dish_dna(item_id: String, variant: String = "", meta: Dictionary = {}) -> String:
	var v := variant.strip_edges()
	if v.begins_with(IsleProceduralCookingScript.DNA_PREFIX + "|"):
		return v
	var md_dna := String(meta.get("dish_dna", meta.get("cook_dna", ""))).strip_edges()
	if md_dna.begins_with(IsleProceduralCookingScript.DNA_PREFIX + "|"):
		return md_dna
	if item_id == IsleProceduralCookingScript.CUSTOM_DISH_ITEM_ID and not md_dna.is_empty():
		return md_dna
	return ""


static func make_sku_key(item_id: String, variant: String = "", meta: Dictionary = {}) -> String:
	var clean_id := item_id.strip_edges()
	var dna := extract_dish_dna(clean_id, variant, meta)
	if not dna.is_empty():
		return "%s|%s" % [clean_id, dna]
	return clean_id


static func _get_item_def(db: Variant, item_id: String) -> Dictionary:
	if db == null or item_id.is_empty() or not (db is Object):
		return {}
	if (db as Object).has_method("has_item") and not bool((db as Object).call("has_item", item_id)):
		return {}
	if (db as Object).has_method("get_item"):
		var d_v: Variant = (db as Object).call("get_item", item_id)
		if d_v is Dictionary:
			return d_v as Dictionary
	return {}


static func _is_clothing_item(item_id: String, db: Variant) -> bool:
	if item_id.is_empty():
		return false
	var def := _get_item_def(db, item_id)
	if String(def.get("category", "")) == "clothing":
		return true
	var gid := String(def.get("garment_id", item_id))
	return not IsleClosetScript.slot_for_garment(gid).is_empty()


static func _parse_garment_dye(variant: String) -> int:
	var clean := variant.strip_edges()
	if clean.is_valid_int():
		return clampi(int(clean), 0, 8)
	return 0


static func infer_sale_mode(item_id: String, meta: Dictionary, db: Variant) -> String:
	var iid := item_id.strip_edges()
	if _is_tabletop_box_item(iid, meta, db):
		return "replica"
	var def := _get_item_def(db, iid)
	var cat := String(def.get("category", ""))
	var tags: Array = def.get("tags", []) as Array if (def.get("tags") is Array) else []
	if (
		tags.has("dish")
		or tags.has("edible")
		or tags.has("custom_dish")
		or tags.has("floral_tea")
		or tags.has("coffee_cup")
		or iid.begins_with("dish_")
		or IsleProceduralCookingScript.is_procedural_dish(iid, "", meta)
	):
		return "consumable"
	if cat in ["food", "consumable", "crop", "fruit", "material", "seed", "fish", "bug", "sea", "shell", "forage", "flower"]:
		return "consumable"
	if (
		cat in ["furniture", "clothing", "fence"]
		or tags.has("furniture")
		or tags.has("clothing")
		or tags.has("wearable")
		or _is_clothing_item(iid, db)
	):
		return "sample"
	return "consumable"


static func can_item_be_listed(
	item_id: String,
	meta: Dictionary,
	db: Variant,
	opts: Dictionary = {}
) -> Dictionary:
	var iid := item_id.strip_edges()
	if iid.is_empty():
		return {"ok": false, "reason": "unknown_item"}
	var is_tt_box := _is_tabletop_box_item(iid, meta, db)
	var db_has := db != null and db is Object and (db as Object).has_method("has_item") and bool((db as Object).call("has_item", iid))
	if not db_has and not (is_tt_box and (iid in TABLETOP_BOX_ITEM_IDS)):
		return {"ok": false, "reason": "unknown_item"}

	# 1. Strict 0 G harbor gift & commerce replica poison-pill block
	if bool(meta.get("harbor_gift", false)) or bool(meta.get("commerce_replica", false)):
		return {"ok": false, "reason": "harbor_gift_unsellable"}
	if not is_tt_box and IslePocketsScript.is_harbor_gift_meta(meta):
		return {"ok": false, "reason": "harbor_gift_unsellable"}
	if not String(meta.get("gift_from_fp", "")).strip_edges().is_empty() and IslePocketsScript.is_harbor_gift_meta(meta):
		return {"ok": false, "reason": "harbor_gift_unsellable"}

	# 2. Locked / protected / keepsake metadata
	if bool(meta.get("locked", false)) or bool(meta.get("protected", false)) or bool(meta.get("keepsake", false)):
		return {"ok": false, "reason": "item_locked"}

	# 3. Occupied seat / active dining / served dish
	if (
		bool(opts.get("occupied", false))
		or bool(meta.get("occupied", false))
		or bool(meta.get("dining_active", false))
		or not String(meta.get("occupied_by", "")).strip_edges().is_empty()
	):
		return {"ok": false, "reason": "item_occupied"}
	if int(meta.get("served_portions", 0)) > 0:
		return {"ok": false, "reason": "dish_in_use"}

	# 4. Non-empty habitat enclosure conservation guard
	if IsleHabitatsScript.is_habitat_non_empty(meta):
		return {"ok": false, "reason": "habitat_not_empty"}

	var def := _get_item_def(db, iid)
	var cat := String(def.get("category", "furniture" if is_tt_box else "misc"))
	var tags: Array = def.get("tags", []) as Array if (def.get("tags") is Array) else []

	# 5. Tools are never listable (zero durability personal gear)
	if cat == "tool" or (tags.has("tool") and not tags.has("consumable")):
		return {"ok": false, "reason": "tool_unsellable"}

	# 6. Key items, passes, currency, tickets, kits, keepsakes, spoiled food
	if iid == "spoiled_food":
		return {"ok": false, "reason": "spoiled_unsellable"}
	if db_has and (db as Object).has_method("is_key_item") and bool((db as Object).call("is_key_item", iid)):
		return {"ok": false, "reason": "key_item_unsellable"}
	if cat in FORBIDDEN_ITEM_CATEGORIES:
		return {"ok": false, "reason": "category_unsellable", "category": cat}
	for ftag in FORBIDDEN_ITEM_TAGS:
		if tags.has(ftag):
			return {"ok": false, "reason": "restricted_tag_unsellable", "tag": ftag}

	var has_design := not _resolve_design_id(meta).is_empty()
	if is_tt_box:
		var lic := _resolve_tabletop_box_license(iid, meta, db, opts.get("ugc_registry", null))
		if lic != "allow_copy" and lic != "allow_remix":
			return {"ok": false, "reason": "play_only_tabletop_box", "license": lic}
	else:
		if tags.has("unsellable"):
			return {"ok": false, "reason": "unsellable_item"}
		if not has_design:
			if tags.has("no_sell") or tags.has("ugc"):
				return {"ok": false, "reason": "unsellable_item"}
			var buy_p := int(def.get("buy_price", 0))
			var sell_p := int(def.get("sell_price", 0))
			var variant_s := String(opts.get("variant", ""))
			var is_proc := IsleProceduralCookingScript.is_procedural_dish(iid, variant_s, meta)
			if sell_p <= 0 and buy_p <= 0 and not is_proc:
				return {"ok": false, "reason": "zero_value_unsellable"}

	var req_mode := String(opts.get("mode", "")).strip_edges().to_lower()
	var inferred_mode := infer_sale_mode(iid, meta, db)
	var eff_mode := inferred_mode if req_mode.is_empty() else req_mode
	if not (eff_mode in VALID_MODES):
		return {"ok": false, "reason": "invalid_sale_mode", "mode": eff_mode}
	if is_tt_box and eff_mode != "replica":
		return {"ok": false, "reason": "tabletop_box_requires_replica"}
	if eff_mode == "replica" and not is_tt_box and not has_design:
		return {"ok": false, "reason": "replica_requires_design_or_box"}

	# 7. Host table carrying child items may NEVER be removed via "consumable" sale
	var has_children := bool(opts.get("has_surface_children", false)) or bool(meta.get("has_surface_children", false))
	if has_children and eff_mode == "consumable":
		return {"ok": false, "reason": "table_has_surface_children"}

	return {"ok": true, "mode": eff_mode}


static func suggest_price(
	item_id: String,
	meta: Dictionary,
	db: Variant,
	tile_map: Variant = null,
	variant: String = ""
) -> int:
	var iid := item_id.strip_edges()
	var sku := make_sku_key(iid, variant, meta)
	if tile_map != null:
		var mem_p := get_remembered_price(tile_map, sku)
		if mem_p >= MIN_PRICE and mem_p <= MAX_PRICE:
			return mem_p

	var mode := infer_sale_mode(iid, meta, db)
	if mode == "replica":
		return clampi(DEFAULT_REPLICA_PRICE, 10, MAX_PRICE)

	var dna := extract_dish_dna(iid, variant, meta)
	if not dna.is_empty() or IsleProceduralCookingScript.is_procedural_dish(iid, variant, meta):
		var sp := 0
		if not dna.is_empty():
			var ev := IsleProceduralCookingScript.evaluate_dna(dna, db as IsleContentDBScript if (db is IsleContentDBScript) else null)
			if bool(ev.get("ok", false)):
				sp = int(ev.get("sell_price", 0))
		if sp <= 0:
			sp = int(_get_item_def(db, iid).get("sell_price", 0))
		var cooked_p := maxi(120, int(round(float(sp) * 1.25 / 10.0)) * 10)
		return clampi(cooked_p, 10, MAX_PRICE)

	var def := _get_item_def(db, iid)
	var buy_p := int(def.get("buy_price", 0))
	if buy_p > 0:
		return clampi(buy_p, 10, MAX_PRICE)
	var sell_p := int(def.get("sell_price", 0))
	if sell_p > 0:
		var derived := maxi(20, int(round(float(sell_p) * 1.2 / 10.0)) * 10)
		return clampi(derived, 10, MAX_PRICE)
	return 100


static func strip_sale_meta_for_pocket(meta: Dictionary) -> Dictionary:
	if meta.is_empty():
		return {}
	if not meta.has("sale") and not meta.has("stall") and not meta.has("for_sale") and not meta.has("sale_price"):
		return meta.duplicate(true)
	var out := meta.duplicate(true)
	out.erase("sale")
	out.erase("stall")
	out.erase("for_sale")
	out.erase("sale_price")
	return out


static func _clean_item_meta_for_delivery(meta: Dictionary) -> Dictionary:
	var out := strip_sale_meta_for_pocket(meta)
	out = IslePocketsScript.strip_depositor_meta(out)
	IsleOutdoorLayoutScript.clear_surface(out)
	out.erase("on_rooftop_pid")
	out.erase("placed_by")
	return out


# =============================================================================
# Landmark "commerce_v1" Storage Helpers (Omitted Completely When Empty!)
# =============================================================================
static func _get_commerce_landmark_readonly(tile_map: Variant) -> Dictionary:
	if tile_map == null:
		return {}
	var lm_v: Variant = (tile_map as Dictionary).get("landmarks", null) if (tile_map is Dictionary) else ((tile_map as Object).get("landmarks") if (tile_map is Object) else null)
	if not (lm_v is Dictionary):
		return {}
	var cv: Variant = (lm_v as Dictionary).get(LANDMARK_KEY, null)
	return cv as Dictionary if (cv is Dictionary) else {}


static func _ensure_commerce_landmark(tile_map: Variant) -> Dictionary:
	var lm: Dictionary = tile_map.landmarks as Dictionary
	if not lm.has(LANDMARK_KEY) or not (lm[LANDMARK_KEY] is Dictionary):
		lm[LANDMARK_KEY] = {}
	return lm[LANDMARK_KEY] as Dictionary


static func _prune_commerce_landmark(tile_map: Variant) -> void:
	if tile_map == null or not (tile_map.landmarks is Dictionary):
		return
	var lm := tile_map.landmarks as Dictionary
	if not lm.has(LANDMARK_KEY):
		return
	var cv: Variant = lm[LANDMARK_KEY]
	if not (cv is Dictionary):
		lm.erase(LANDMARK_KEY)
		return
	var cd := cv as Dictionary
	if cd.has("last_prices"):
		if not (cd["last_prices"] is Dictionary) or (cd["last_prices"] as Dictionary).is_empty():
			cd.erase("last_prices")
	if cd.has("sold_out_pins"):
		if not (cd["sold_out_pins"] is Array) or (cd["sold_out_pins"] as Array).is_empty():
			cd.erase("sold_out_pins")
	if cd.is_empty():
		lm.erase(LANDMARK_KEY)
	else:
		lm[LANDMARK_KEY] = cd


static func get_remembered_price(tile_map: Variant, sku_key: String) -> int:
	if sku_key.is_empty():
		return 0
	var cd := _get_commerce_landmark_readonly(tile_map)
	var lp_v: Variant = cd.get("last_prices", null)
	if not (lp_v is Dictionary):
		return 0
	var raw: Variant = (lp_v as Dictionary).get(sku_key, 0)
	if _is_valid_price(raw):
		return int(raw)
	return 0


static func _record_last_price(tile_map: Variant, sku_key: String, price: int) -> void:
	if tile_map == null or sku_key.is_empty() or sku_key.length() > 192 or _has_control_chars(sku_key):
		return
	if price < MIN_PRICE or price > MAX_PRICE:
		return
	var cd := _ensure_commerce_landmark(tile_map)
	var lp: Dictionary = (cd.get("last_prices", {}) as Dictionary).duplicate(true) if (cd.get("last_prices") is Dictionary) else {}
	if lp.has(sku_key):
		lp.erase(sku_key) # Re-insert at tail for deterministic LRU eviction
	lp[sku_key] = price
	while lp.size() > MAX_PRICE_MEMORY:
		var ks := lp.keys()
		if ks.is_empty():
			break
		lp.erase(ks[0])
	cd["last_prices"] = lp
	tile_map.landmarks[LANDMARK_KEY] = cd


static func get_sold_out_pins(tile_map: Variant, scope_filter: String = "", home_id_filter: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cd := _get_commerce_landmark_readonly(tile_map)
	var pins_v: Variant = cd.get("sold_out_pins", null)
	if not (pins_v is Array):
		return out
	for pv in (pins_v as Array):
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		if not scope_filter.is_empty() and String(pd.get("scope", "")) != scope_filter:
			continue
		if not home_id_filter.is_empty() and String(pd.get("home_id", "")) != home_id_filter:
			continue
		out.append(pd.duplicate(true))
	return out


static func _alloc_pin_id(session: Variant, existing_pins: Array) -> String:
	if session != null and session is Object and (session as Object).has_method("alloc_id"):
		return String((session as Object).call("alloc_id", "pin"))
	var used: Dictionary = {}
	for pv in existing_pins:
		if pv is Dictionary:
			used[String((pv as Dictionary).get("pin_id", ""))] = true
	var seq := existing_pins.size() + 1
	var cand := "pin_%06d" % seq
	while used.has(cand):
		seq += 1
		cand = "pin_%06d" % seq
	return cand


static func _append_sold_out_pin(tile_map: Variant, pin: Dictionary) -> Dictionary:
	if tile_map == null:
		return {"ok": false, "reason": "missing_tile_map"}
	var cd := _ensure_commerce_landmark(tile_map)
	var pins: Array = (cd.get("sold_out_pins", []) as Array).duplicate(true) if (cd.get("sold_out_pins") is Array) else []
	# Deduplicate exact same spatial slot if already pinned
	for i in range(pins.size() - 1, -1, -1):
		var ex := pins[i] as Dictionary
		if _pins_match_spot(ex, pin):
			pins.remove_at(i)
	if pins.size() >= MAX_SOLD_OUT_PINS:
		return {"ok": false, "reason": "sold_out_pins_full"}
	pins.append(pin.duplicate(true))
	cd["sold_out_pins"] = pins
	tile_map.landmarks[LANDMARK_KEY] = cd
	return {"ok": true, "pin_id": String(pin.get("pin_id", ""))}


static func _pins_match_spot(a: Dictionary, b: Dictionary) -> bool:
	var sc := String(a.get("scope", ""))
	if sc != String(b.get("scope", "")):
		return false
	if sc == "indoor":
		return (
			String(a.get("home_id", "")) == String(b.get("home_id", ""))
			and String(a.get("room_id", "")) == String(b.get("room_id", ""))
			and int(a.get("x2", -999)) == int(b.get("x2", -998))
			and int(a.get("z2", -999)) == int(b.get("z2", -998))
		)
	if sc == "outdoor":
		return (
			int(a.get("cx", -1)) == int(b.get("cx", -2))
			and int(a.get("cz", -1)) == int(b.get("cz", -2))
			and String(a.get("host_pid", "")) == String(b.get("host_pid", ""))
			and int(a.get("surface_slot", -1)) == int(b.get("surface_slot", -1))
		)
	return false


static func _remove_sold_out_pin_by_id(tile_map: Variant, pin_id: String) -> bool:
	if tile_map == null or pin_id.is_empty():
		return false
	var cd := _get_commerce_landmark_readonly(tile_map)
	if cd.is_empty() or not (cd.get("sold_out_pins") is Array):
		return false
	var pins: Array = (cd["sold_out_pins"] as Array).duplicate(true)
	var removed := false
	for i in range(pins.size() - 1, -1, -1):
		if pins[i] is Dictionary and String((pins[i] as Dictionary).get("pin_id", "")) == pin_id:
			pins.remove_at(i)
			removed = true
	if removed:
		var lm_cd := _ensure_commerce_landmark(tile_map)
		lm_cd["sold_out_pins"] = pins
		tile_map.landmarks[LANDMARK_KEY] = lm_cd
		_prune_commerce_landmark(tile_map)
	return removed


static func _remove_sold_out_pins_at_spot(tile_map: Variant, spot: Dictionary) -> void:
	if tile_map == null:
		return
	var cd := _get_commerce_landmark_readonly(tile_map)
	if cd.is_empty() or not (cd.get("sold_out_pins") is Array):
		return
	var pins: Array = (cd["sold_out_pins"] as Array).duplicate(true)
	var removed := false
	for i in range(pins.size() - 1, -1, -1):
		if pins[i] is Dictionary and _pins_match_spot(pins[i] as Dictionary, spot):
			pins.remove_at(i)
			removed = true
	if removed:
		var lm_cd := _ensure_commerce_landmark(tile_map)
		lm_cd["sold_out_pins"] = pins
		tile_map.landmarks[LANDMARK_KEY] = lm_cd
		_prune_commerce_landmark(tile_map)


static func clear_pins_at_indoor_spot(tile_map: Variant, home_id: String, room_id: String, x2: int, z2: int) -> void:
	if tile_map == null or home_id.strip_edges().is_empty() or room_id.strip_edges().is_empty():
		return
	_remove_sold_out_pins_at_spot(tile_map, {
		"scope": "indoor",
		"home_id": home_id.strip_edges(),
		"room_id": room_id.strip_edges(),
		"x2": x2,
		"z2": z2,
	})


static func clear_pins_at_outdoor_spot(tile_map: Variant, cx: int, cz: int, host_pid: String = "", surface_slot: int = -1) -> void:
	if tile_map == null:
		return
	_remove_sold_out_pins_at_spot(tile_map, {
		"scope": "outdoor",
		"cx": cx,
		"cz": cz,
		"host_pid": host_pid.strip_edges(),
		"surface_slot": surface_slot,
	})


static func clear_pins_for_outdoor_host(tile_map: Variant, host_pid: String) -> void:
	var clean_host := host_pid.strip_edges()
	if tile_map == null or clean_host.is_empty():
		return
	var cd := _get_commerce_landmark_readonly(tile_map)
	if cd.is_empty() or not (cd.get("sold_out_pins") is Array):
		return
	var pins: Array = (cd["sold_out_pins"] as Array).duplicate(true)
	var removed := false
	for i in range(pins.size() - 1, -1, -1):
		if not (pins[i] is Dictionary):
			continue
		var p := pins[i] as Dictionary
		if String(p.get("scope", "")) == "outdoor" and String(p.get("host_pid", "")).strip_edges() == clean_host:
			pins.remove_at(i)
			removed = true
	if removed:
		var lm_cd := _ensure_commerce_landmark(tile_map)
		lm_cd["sold_out_pins"] = pins
		tile_map.landmarks[LANDMARK_KEY] = lm_cd
		_prune_commerce_landmark(tile_map)


static func relocate_pins_for_outdoor_host(
	tile_map: Variant,
	host_pid: String,
	new_cx: int,
	new_cz: int,
	delta_rot: int = 0,
	clear_instead: bool = false
) -> void:
	var clean_host := host_pid.strip_edges()
	if tile_map == null or clean_host.is_empty():
		return
	if clear_instead or not IsleTileMapScript.in_bounds(new_cx, new_cz):
		clear_pins_for_outdoor_host(tile_map, clean_host)
		return
	var cd := _get_commerce_landmark_readonly(tile_map)
	if cd.is_empty() or not (cd.get("sold_out_pins") is Array):
		return
	var pins: Array = (cd["sold_out_pins"] as Array).duplicate(true)
	var changed := false
	for i in range(pins.size()):
		if not (pins[i] is Dictionary):
			continue
		var p := (pins[i] as Dictionary).duplicate(true)
		if String(p.get("scope", "")) == "outdoor" and String(p.get("host_pid", "")).strip_edges() == clean_host:
			p["cx"] = new_cx
			p["cz"] = new_cz
			p["rot"] = posmod(int(p.get("rot", 0)) + delta_rot, 360)
			pins[i] = p
			changed = true
	if changed:
		var lm_cd := _ensure_commerce_landmark(tile_map)
		lm_cd["sold_out_pins"] = pins
		tile_map.landmarks[LANDMARK_KEY] = lm_cd
		_prune_commerce_landmark(tile_map)


static func clear_pins_for_indoor_item_or_host(
	tile_map: Variant,
	home_id: String,
	room_id: String,
	item: Dictionary,
	db_v: Variant = null
) -> void:
	var clean_hid := home_id.strip_edges()
	var clean_rid := room_id.strip_edges()
	if tile_map == null or clean_hid.is_empty() or clean_rid.is_empty() or item.is_empty():
		return
	var cd := _get_commerce_landmark_readonly(tile_map)
	if cd.is_empty() or not (cd.get("sold_out_pins") is Array):
		return
	var uid := String(item.get("uid", "")).strip_edges()
	var iid := String(item.get("id", "")).strip_edges()
	var ix2 := int(item.get("x2", -999))
	var iz2 := int(item.get("z2", -999))
	var irot := posmod(int(item.get("rot", 0)), 360)
	var db: IsleContentDBScript = db_v as IsleContentDBScript if (db_v is IsleContentDBScript) else null
	var has_host_rect := false
	var host_rect := Rect2i()
	if db != null and not iid.is_empty() and _is_indoor_display_host(iid, db):
		var h_fp := IsleRoomLayoutScript.get_item_footprint(iid, db, irot)
		host_rect = Rect2i(ix2, iz2, h_fp.x, h_fp.y)
		has_host_rect = true

	var pins: Array = (cd["sold_out_pins"] as Array).duplicate(true)
	var removed := false
	for i in range(pins.size() - 1, -1, -1):
		if not (pins[i] is Dictionary):
			continue
		var p := pins[i] as Dictionary
		if String(p.get("scope", "")) != "indoor":
			continue
		if String(p.get("home_id", "")) != clean_hid or String(p.get("room_id", "")) != clean_rid:
			continue
		var px2 := int(p.get("x2", -998))
		var pz2 := int(p.get("z2", -998))
		var p_huid := String(p.get("host_uid", "")).strip_edges()
		var hit := (px2 == ix2 and pz2 == iz2) or (not uid.is_empty() and p_huid == uid)
		if not hit and has_host_rect and db != null:
			var piid := String(p.get("item_id", ""))
			var prot := posmod(int(p.get("rot", 0)), 360)
			var p_fp := IsleRoomLayoutScript.get_item_footprint(piid, db, prot) if db.has_item(piid) else Vector2i(2, 2)
			hit = host_rect.intersects(Rect2i(px2, pz2, p_fp.x, p_fp.y))
		if hit:
			pins.remove_at(i)
			removed = true
	if removed:
		var lm_cd := _ensure_commerce_landmark(tile_map)
		lm_cd["sold_out_pins"] = pins
		tile_map.landmarks[LANDMARK_KEY] = lm_cd
		_prune_commerce_landmark(tile_map)


static func relocate_pins_for_indoor_host(
	tile_map: Variant,
	home_id: String,
	room_id: String,
	host_uid: String,
	host_iid: String,
	old_x2: int,
	old_z2: int,
	old_rot: int,
	nx2: int,
	nz2: int,
	nrot: int,
	_mask_info: Dictionary,
	db_v: Variant
) -> void:
	var clean_hid := home_id.strip_edges()
	var clean_rid := room_id.strip_edges()
	var clean_uid := host_uid.strip_edges()
	if tile_map == null or clean_hid.is_empty() or clean_rid.is_empty() or clean_uid.is_empty() or not (db_v is IsleContentDBScript):
		return
	var db := db_v as IsleContentDBScript
	if not _is_indoor_display_host(host_iid, db):
		return
	var cd := _get_commerce_landmark_readonly(tile_map)
	if cd.is_empty() or not (cd.get("sold_out_pins") is Array):
		return
	var old_fp := IsleRoomLayoutScript.get_item_footprint(host_iid, db, old_rot)
	var new_fp := IsleRoomLayoutScript.get_item_footprint(host_iid, db, nrot)
	var old_rect := Rect2i(old_x2, old_z2, old_fp.x, old_fp.y)
	var delta_rot := posmod(nrot - old_rot, 360)
	var dx := nx2 - old_x2
	var dz := nz2 - old_z2
	var old_cx := float(old_x2) + float(old_fp.x) * 0.5
	var old_cz := float(old_z2) + float(old_fp.y) * 0.5
	var new_cx := float(nx2) + float(new_fp.x) * 0.5
	var new_cz := float(nz2) + float(new_fp.y) * 0.5

	var pins: Array = (cd["sold_out_pins"] as Array).duplicate(true)
	var changed := false
	for i in range(pins.size() - 1, -1, -1):
		if not (pins[i] is Dictionary):
			continue
		var p := (pins[i] as Dictionary).duplicate(true)
		if String(p.get("scope", "")) != "indoor":
			continue
		if String(p.get("home_id", "")) != clean_hid or String(p.get("room_id", "")) != clean_rid:
			continue
		var piid := String(p.get("item_id", ""))
		var sx2 := int(p.get("x2", 0))
		var sz2 := int(p.get("z2", 0))
		var srot := posmod(int(p.get("rot", 0)), 360)
		var sfp_old := IsleRoomLayoutScript.get_item_footprint(piid, db, srot) if db.has_item(piid) else Vector2i(2, 2)
		var p_huid := String(p.get("host_uid", "")).strip_edges()
		var matches_host := (p_huid == clean_uid) or (p_huid.is_empty() and old_rect.encloses(Rect2i(sx2, sz2, sfp_old.x, sfp_old.y)))
		if not matches_host:
			continue
		var snrot := posmod(srot + delta_rot, 360)
		var sfp_new := IsleRoomLayoutScript.get_item_footprint(piid, db, snrot) if db.has_item(piid) else Vector2i(2, 2)
		var snx2 := sx2 + dx
		var snz2 := sz2 + dz
		if delta_rot != 0:
			var rx := (float(sx2) + float(sfp_old.x) * 0.5) - old_cx
			var rz := (float(sz2) + float(sfp_old.y) * 0.5) - old_cz
			var rad := deg_to_rad(float(delta_rot))
			var cs := cos(rad)
			var sn := sin(rad)
			var rrx := rx * cs + rz * sn
			var rrz := -rx * sn + rz * cs
			snx2 = clampi(int(roundf(new_cx + rrx - float(sfp_new.x) * 0.5)), nx2, nx2 + maxi(0, new_fp.x - sfp_new.x))
			snz2 = clampi(int(roundf(new_cz + rrz - float(sfp_new.y) * 0.5)), nz2, nz2 + maxi(0, new_fp.y - sfp_new.y))
		var new_host_rect := Rect2i(nx2, nz2, new_fp.x, new_fp.y)
		if not new_host_rect.encloses(Rect2i(snx2, snz2, sfp_new.x, sfp_new.y)):
			pins.remove_at(i)
			changed = true
			continue
		p["x2"] = snx2
		p["z2"] = snz2
		p["rot"] = snrot
		p["host_uid"] = clean_uid
		pins[i] = p
		changed = true
	if changed:
		var lm_cd := _ensure_commerce_landmark(tile_map)
		lm_cd["sold_out_pins"] = pins
		tile_map.landmarks[LANDMARK_KEY] = lm_cd
		_prune_commerce_landmark(tile_map)


static func prune_invalid_indoor_pins_for_home(
	tile_map: Variant,
	home_id: String,
	home_obj: Variant,
	db_v: Variant
) -> void:
	var clean_hid := home_id.strip_edges()
	if tile_map == null or clean_hid.is_empty() or home_obj == null or not (home_obj.get("rooms") is Dictionary):
		return
	var cd := _get_commerce_landmark_readonly(tile_map)
	if cd.is_empty() or not (cd.get("sold_out_pins") is Array):
		return
	var db: IsleContentDBScript = db_v as IsleContentDBScript if (db_v is IsleContentDBScript) else null
	var rooms_d := home_obj.get("rooms") as Dictionary
	var pins: Array = (cd["sold_out_pins"] as Array).duplicate(true)
	var removed := false
	for i in range(pins.size() - 1, -1, -1):
		if not (pins[i] is Dictionary):
			continue
		var p := pins[i] as Dictionary
		if String(p.get("scope", "")) != "indoor" or String(p.get("home_id", "")) != clean_hid:
			continue
		var rid := String(p.get("room_id", ""))
		if not rooms_d.has(rid) or not (rooms_d[rid] is Dictionary):
			pins.remove_at(i)
			removed = true
			continue
		var rd := rooms_d[rid] as Dictionary
		var r_items: Array = rd.get("items", []) as Array if (rd.get("items") is Array) else []
		var huid := String(p.get("host_uid", "")).strip_edges()
		if not huid.is_empty():
			var found_host: Dictionary = {}
			for it_v in r_items:
				if it_v is Dictionary and String((it_v as Dictionary).get("uid", "")) == huid:
					found_host = it_v as Dictionary
					break
			if found_host.is_empty():
				pins.remove_at(i)
				removed = true
				continue
			if db != null:
				var hiid_p := String(found_host.get("id", ""))
				var h_fp_p := IsleRoomLayoutScript.get_item_footprint(hiid_p, db, int(found_host.get("rot", 0))) if db.has_item(hiid_p) else Vector2i(2, 2)
				var h_rect_p := Rect2i(int(found_host.get("x2", 0)), int(found_host.get("z2", 0)), h_fp_p.x, h_fp_p.y)
				var piid_h := String(p.get("item_id", ""))
				var p_fp_h := IsleRoomLayoutScript.get_item_footprint(piid_h, db, posmod(int(p.get("rot", 0)), 360)) if db.has_item(piid_h) else Vector2i(2, 2)
				if not h_rect_p.encloses(Rect2i(int(p.get("x2", 0)), int(p.get("z2", 0)), p_fp_h.x, p_fp_h.y)):
					pins.remove_at(i)
					removed = true
					continue
		elif db != null and home_obj.has_method("get_room_mask_info"):
			var minfo: Dictionary = home_obj.call("get_room_mask_info", rid) as Dictionary
			var piid := String(p.get("item_id", ""))
			var prot := posmod(int(p.get("rot", 0)), 360)
			if not minfo.is_empty() and db.has_item(piid):
				var chk_m := IsleRoomLayoutScript.can_place([], minfo, piid, int(p.get("x2", 0)), int(p.get("z2", 0)), prot, db)
				if not bool(chk_m.get("ok", false)):
					pins.remove_at(i)
					removed = true
	if removed:
		var lm_cd := _ensure_commerce_landmark(tile_map)
		lm_cd["sold_out_pins"] = pins
		tile_map.landmarks[LANDMARK_KEY] = lm_cd
		_prune_commerce_landmark(tile_map)


# =============================================================================
# Payee & Outdoor Stall Signboard Resolution
# =============================================================================
static func _resident_exists(cid: String, residents_store: Variant) -> bool:
	var clean := cid.strip_edges().to_lower()
	if not is_valid_lower_id(clean, MAX_SELLER_CID_LEN, false):
		return false
	if residents_store != null and residents_store is Object and (residents_store as Object).has_method("has_resident"):
		return bool((residents_store as Object).call("has_resident", clean))
	return true


static func resolve_payee_cid(
	venue_or_stall_manager_cid: String,
	seller_cid: String,
	residents_store: Variant
) -> String:
	var mgr := venue_or_stall_manager_cid.strip_edges().to_lower()
	if _resident_exists(mgr, residents_store):
		return mgr
	var sel := seller_cid.strip_edges().to_lower()
	if _resident_exists(sel, residents_store):
		return sel
	return IsleResidentsStoreScript.HERO_ID


static func _placement_world_center_xz(tile_map: Variant, p: Dictionary) -> Vector2:
	var md_v: Variant = p.get("meta", null)
	if md_v is Dictionary:
		var md := md_v as Dictionary
		var hpid := String(md.get("host_pid", ""))
		if not hpid.is_empty() and md.get("local_offset") is Array and (md["local_offset"] as Array).size() >= 3:
			if tile_map.is_voxel_surface_host(hpid):
				var vpos := IsleOutdoorLayoutScript.position(tile_map, {}, md)
				return Vector2(vpos.x, vpos.z)
			if tile_map.placements.has(hpid) and tile_map.placements[hpid] is Dictionary:
				var pos3 := IsleOutdoorLayoutScript.position(tile_map, tile_map.placements[hpid] as Dictionary, md)
				return Vector2(pos3.x, pos3.z)
	var cx := float(p.get("cx", 0))
	var cz := float(p.get("cz", 0))
	var w := float(maxi(1, int(p.get("w", 1))))
	var h := float(maxi(1, int(p.get("h", 1))))
	return Vector2(
		IsleTileMapScript.ORIGIN_X + (cx + w * 0.5) * IsleTileMapScript.TILE_SIZE_M,
		IsleTileMapScript.ORIGIN_Z + (cz + h * 0.5) * IsleTileMapScript.TILE_SIZE_M
	)


static func _extract_valid_stall_dict(p: Dictionary) -> Dictionary:
	var iid := String(p.get("item_id", p.get("def_id", "")))
	if not (iid in STALL_SIGNBOARD_ITEMS):
		return {}
	var md_v: Variant = p.get("meta", null)
	if not (md_v is Dictionary):
		return {}
	var st_v: Variant = (md_v as Dictionary).get("stall", null)
	if not (st_v is Dictionary) or (st_v as Dictionary).is_empty():
		return {}
	return st_v as Dictionary


static func resolve_outdoor_stall_for_placement(tile_map: Variant, target_pid: String) -> Dictionary:
	if tile_map == null or target_pid.is_empty() or not (tile_map.placements is Dictionary):
		return {}
	if not tile_map.placements.has(target_pid):
		return {}
	var tp_v: Variant = tile_map.placements[target_pid]
	if not (tp_v is Dictionary):
		return {}
	var tp := tp_v as Dictionary

	# Direct hit: target itself or its host is a configured stall signboard
	var self_st := _extract_valid_stall_dict(tp)
	if not self_st.is_empty():
		return {
			"stall_pid": target_pid,
			"name": String(self_st.get("name", "")),
			"manager_cid": String(self_st.get("manager_cid", "")),
			"sign_design_id": String(self_st.get("sign_design_id", "")),
			"distance_m": 0.0,
		}
	var tp_meta: Dictionary = tp.get("meta", {}) as Dictionary if (tp.get("meta") is Dictionary) else {}
	var hpid := String(tp_meta.get("host_pid", ""))
	if not hpid.is_empty() and tile_map.placements.has(hpid) and tile_map.placements[hpid] is Dictionary:
		var host_st := _extract_valid_stall_dict(tile_map.placements[hpid] as Dictionary)
		if not host_st.is_empty():
			return {
				"stall_pid": hpid,
				"name": String(host_st.get("name", "")),
				"manager_cid": String(host_st.get("manager_cid", "")),
				"sign_design_id": String(host_st.get("sign_design_id", "")),
				"distance_m": 0.0,
			}

	var target_xz := _placement_world_center_xz(tile_map, tp)
	return _resolve_outdoor_stall_for_xz(tile_map, target_xz)


static func _resolve_outdoor_stall_for_xz(tile_map: Variant, target_xz: Vector2) -> Dictionary:
	if tile_map == null or not (tile_map.placements is Dictionary):
		return {}
	var best_pid := ""
	var best_st: Dictionary = {}
	var best_dist := INF
	for pk in tile_map.placements.keys():
		var pv: Variant = tile_map.placements[pk]
		if not (pv is Dictionary):
			continue
		var st := _extract_valid_stall_dict(pv as Dictionary)
		if st.is_empty():
			continue
		var sign_xz := _placement_world_center_xz(tile_map, pv as Dictionary)
		var d := target_xz.distance_to(sign_xz)
		if d > STALL_LINK_RADIUS_M + 0.0001:
			continue
		var pks := String(pk)
		if d < best_dist - 0.0001 or (absf(d - best_dist) <= 0.0001 and (best_pid.is_empty() or pks < best_pid)):
			best_dist = d
			best_pid = pks
			best_st = st
	if best_pid.is_empty():
		return {}
	return {
		"stall_pid": best_pid,
		"name": String(best_st.get("name", "")),
		"manager_cid": String(best_st.get("manager_cid", "")),
		"sign_design_id": String(best_st.get("sign_design_id", "")),
		"distance_m": best_dist,
	}


static func _run_tx(
	session: Variant,
	actor_id: String,
	op_name: String,
	touched_modules: PackedStringArray,
	fn: Callable,
	request_id: String = "",
	request_args: Dictionary = {}
) -> Dictionary:
	if session != null and session is Object and (session as Object).has_method("commit_op"):
		return (session as Object).call("commit_op", actor_id, op_name, fn, request_id, request_args, false, touched_modules) as Dictionary
	var r: Variant = fn.call()
	return r as Dictionary if (r is Dictionary) else {"ok": false, "reason": "invalid_op_return"}


# =============================================================================
# Listing, Unlisting & Outdoor Stall Configuration
# =============================================================================
static func configure_outdoor_stall(
	session: Variant,
	tile_map: Variant,
	pid: String,
	name_str: String,
	manager_cid: String,
	sign_design_id: String,
	residents_store: Variant
) -> Dictionary:
	if tile_map == null or pid.is_empty():
		return {"ok": false, "reason": "missing_dep"}
	if bool(tile_map.write_fence):
		return {"ok": false, "reason": "map_write_fenced"}
	if not tile_map.placements.has(pid) or not (tile_map.placements[pid] is Dictionary):
		return {"ok": false, "reason": "placement_not_found"}
	var pd := tile_map.placements[pid] as Dictionary
	var iid := String(pd.get("item_id", pd.get("def_id", "")))
	if not (iid in STALL_SIGNBOARD_ITEMS):
		return {"ok": false, "reason": "not_stall_signboard"}

	if _has_control_chars(name_str):
		return {"ok": false, "reason": "invalid_stall_name"}
	var clean_name := name_str.strip_edges()
	if clean_name.length() > MAX_STALL_NAME_LEN:
		return {"ok": false, "reason": "invalid_stall_name"}

	var clean_mgr := manager_cid.strip_edges().to_lower()
	if not clean_mgr.is_empty():
		if not is_valid_lower_id(clean_mgr, MAX_SELLER_CID_LEN, false):
			return {"ok": false, "reason": "invalid_manager_cid"}
		if residents_store != null and residents_store is Object and (residents_store as Object).has_method("has_resident"):
			if not bool((residents_store as Object).call("has_resident", clean_mgr)):
				return {"ok": false, "reason": "unknown_manager_cid"}

	var clean_did := sign_design_id.strip_edges()
	if not is_valid_lower_id(clean_did, MAX_SIGN_DESIGN_ID_LEN, true):
		return {"ok": false, "reason": "invalid_sign_design_id"}

	var op_fn := func() -> Dictionary:
		if not tile_map.placements.has(pid):
			return {"ok": false, "reason": "placement_not_found"}
		var cur := (tile_map.placements[pid] as Dictionary).duplicate(true)
		var md: Dictionary = (cur.get("meta", {}) as Dictionary).duplicate(true) if (cur.get("meta") is Dictionary) else {}
		if clean_name.is_empty() and clean_mgr.is_empty() and clean_did.is_empty():
			md.erase("stall")
		else:
			md["stall"] = {
				"name": clean_name,
				"manager_cid": clean_mgr,
				"sign_design_id": clean_did,
			}
		cur["meta"] = md
		if not tile_map.update_placement(pid, cur):
			return {"ok": false, "reason": "update_placement_failed"}
		return {"ok": true, "pid": pid, "stall": md.get("stall", {})}

	return _run_tx(session, "player", "commerce_configure_stall", PackedStringArray(["tile_map"]), op_fn)


static func _find_indoor_item_index(home_obj: IsleHomeScript, room_id: String, uid: String) -> int:
	if home_obj == null or not home_obj.rooms.has(room_id) or uid.is_empty():
		return -1
	var rd := home_obj.rooms[room_id] as Dictionary
	var r_items: Array = rd.get("items", []) as Array
	for i in range(r_items.size()):
		if r_items[i] is Dictionary and String((r_items[i] as Dictionary).get("uid", "")) == uid:
			return i
	return -1


static func _is_indoor_display_host(item_id: String, db: IsleContentDBScript) -> bool:
	return (item_id in FREE_SLOT_DISPLAY_HOSTS) or IsleRoomLayoutScript.item_is_table_host(item_id, db)


static func _indoor_host_surface_children(r_items: Array, host_idx: int, db: IsleContentDBScript) -> Array[int]:
	if db == null or host_idx < 0 or host_idx >= r_items.size():
		return []
	var out: Array[int] = IsleHomeScript.surface_indices(r_items, host_idx, db)
	var host := r_items[host_idx] as Dictionary
	var hiid := String(host.get("id", ""))
	if not _is_indoor_display_host(hiid, db):
		return out
	var h_fp := IsleRoomLayoutScript.get_item_footprint(hiid, db, int(host.get("rot", 0)))
	var h_rect := Rect2i(int(host.get("x2", 0)), int(host.get("z2", 0)), h_fp.x, h_fp.y)
	for j in range(r_items.size()):
		if j == host_idx or out.has(j):
			continue
		var child := r_items[j] as Dictionary
		var ciid := String(child.get("id", ""))
		if _is_indoor_display_host(ciid, db):
			continue
		var clayer := IsleRoomLayoutScript.get_item_place_layer(ciid, db)
		if clayer in ["rug", "wall"]:
			continue
		var c_fp := IsleRoomLayoutScript.get_item_footprint(ciid, db, int(child.get("rot", 0)))
		var c_rect := Rect2i(int(child.get("x2", 0)), int(child.get("z2", 0)), c_fp.x, c_fp.y)
		if h_rect.encloses(c_rect):
			out.append(j)
	return out


static func _find_indoor_host_uid(r_items: Array, child_idx: int, db: IsleContentDBScript) -> String:
	if db == null or child_idx < 0 or child_idx >= r_items.size():
		return ""
	for hi in range(r_items.size()):
		if hi == child_idx:
			continue
		if _indoor_host_surface_children(r_items, hi, db).has(child_idx):
			return String((r_items[hi] as Dictionary).get("uid", ""))
	return ""


static func list_indoor_item(
	session: Variant,
	homes_store: Variant,
	tile_map: Variant,
	db: Variant,
	home_id: String,
	room_id: String,
	uid: String,
	price: int,
	seller_cid: String = "clover",
	pinned: bool = false,
	mode: String = "",
	opts: Dictionary = {}
) -> Dictionary:
	if homes_store == null or db == null or home_id.is_empty() or room_id.is_empty() or uid.is_empty():
		return {"ok": false, "reason": "missing_dep"}
	if not _is_valid_price(price):
		return {"ok": false, "reason": "invalid_price"}
	var clean_seller := seller_cid.strip_edges().to_lower()
	if not is_valid_lower_id(clean_seller, MAX_SELLER_CID_LEN, false):
		return {"ok": false, "reason": "invalid_seller_cid"}
	var res_store: Variant = opts.get("residents_store", null)
	if res_store != null and not _resident_exists(clean_seller, res_store):
		return {"ok": false, "reason": "unknown_seller_cid"}
	if tile_map != null and bool(tile_map.write_fence):
		return {"ok": false, "reason": "map_write_fenced"}

	var home_obj: IsleHomeScript = homes_store.get_home(home_id) if (homes_store is Object and (homes_store as Object).has_method("get_home")) else (homes_store as IsleHomeScript if (homes_store is IsleHomeScript) else null)
	if home_obj == null or not home_obj.rooms.has(room_id):
		return {"ok": false, "reason": "room_not_found"}

	var touched := PackedStringArray(["homes", "tile_map"]) if tile_map != null else PackedStringArray(["homes"])
	var op_fn := func() -> Dictionary:
		var idx := _find_indoor_item_index(home_obj, room_id, uid)
		if idx < 0:
			return {"ok": false, "reason": "item_not_found"}
		var rd := home_obj.rooms[room_id] as Dictionary
		var r_items: Array = rd.get("items", []) as Array
		var item_d := (r_items[idx] as Dictionary).duplicate(true)
		var iid := String(item_d.get("id", ""))
		var variant := String(item_d.get("variant", ""))
		var meta: Dictionary = (item_d.get("meta", {}) as Dictionary).duplicate(true) if (item_d.get("meta") is Dictionary) else {}
		var is_occ := home_obj.is_room_item_occupied(room_id, item_d)
		var has_children := (db is IsleContentDBScript) and not _indoor_host_surface_children(r_items, idx, db as IsleContentDBScript).is_empty()
		var chk := can_item_be_listed(iid, meta, db, {
			"mode": mode,
			"has_surface_children": has_children,
			"occupied": is_occ,
			"ugc_registry": opts.get("ugc_registry", null),
			"variant": variant,
		})
		if not bool(chk.get("ok", false)):
			return chk
		var eff_mode := String(chk["mode"])
		var sale_d := {
			"price": price,
			"seller_cid": clean_seller,
			"pinned": pinned,
			"mode": eff_mode,
		}
		meta["sale"] = sale_d
		meta.erase("for_sale")
		meta.erase("sale_price")
		item_d["meta"] = meta
		r_items[idx] = item_d
		rd["items"] = r_items
		home_obj.rooms[room_id] = rd

		var sku := make_sku_key(iid, variant, meta)
		if tile_map != null:
			_record_last_price(tile_map, sku, price)
			_remove_sold_out_pins_at_spot(tile_map, {
				"scope": "indoor",
				"home_id": home_id,
				"room_id": room_id,
				"x2": int(item_d.get("x2", 0)),
				"z2": int(item_d.get("z2", 0)),
			})
		return {
			"ok": true,
			"scope": "indoor",
			"home_id": home_id,
			"room_id": room_id,
			"uid": uid,
			"item_id": iid,
			"sku_key": sku,
			"sale": sale_d.duplicate(true),
		}

	var actor := "player" if clean_seller == "clover" else clean_seller
	return _run_tx(session, actor, "commerce_list_indoor", touched, op_fn)


static func unlist_indoor_item(
	session: Variant,
	homes_store: Variant,
	home_id: String,
	room_id: String,
	uid: String,
	tile_map: Variant = null
) -> Dictionary:
	if homes_store == null or home_id.is_empty() or room_id.is_empty() or uid.is_empty():
		return {"ok": false, "reason": "missing_dep"}
	var home_obj: IsleHomeScript = homes_store.get_home(home_id) if (homes_store is Object and (homes_store as Object).has_method("get_home")) else (homes_store as IsleHomeScript if (homes_store is IsleHomeScript) else null)
	if home_obj == null or not home_obj.rooms.has(room_id):
		return {"ok": false, "reason": "room_not_found"}

	var op_fn := func() -> Dictionary:
		var idx := _find_indoor_item_index(home_obj, room_id, uid)
		if idx < 0:
			return {"ok": false, "reason": "item_not_found"}
		var rd := home_obj.rooms[room_id] as Dictionary
		var r_items: Array = rd.get("items", []) as Array
		var item_d := (r_items[idx] as Dictionary).duplicate(true)
		var meta: Dictionary = (item_d.get("meta", {}) as Dictionary).duplicate(true) if (item_d.get("meta") is Dictionary) else {}
		meta.erase("sale")
		meta.erase("for_sale")
		meta.erase("sale_price")
		item_d["meta"] = meta
		r_items[idx] = item_d
		rd["items"] = r_items
		home_obj.rooms[room_id] = rd
		return {"ok": true, "scope": "indoor", "home_id": home_id, "room_id": room_id, "uid": uid}

	var _unused_tm: Variant = tile_map
	return _run_tx(session, "player", "commerce_unlist_indoor", PackedStringArray(["homes"]), op_fn)


static func list_outdoor_item(
	session: Variant,
	tile_map: Variant,
	db: Variant,
	pid: String,
	price: int,
	seller_cid: String = "clover",
	pinned: bool = false,
	mode: String = "",
	opts: Dictionary = {}
) -> Dictionary:
	if tile_map == null or db == null or pid.is_empty():
		return {"ok": false, "reason": "missing_dep"}
	if bool(tile_map.write_fence):
		return {"ok": false, "reason": "map_write_fenced"}
	if not _is_valid_price(price):
		return {"ok": false, "reason": "invalid_price"}
	var clean_seller := seller_cid.strip_edges().to_lower()
	if not is_valid_lower_id(clean_seller, MAX_SELLER_CID_LEN, false):
		return {"ok": false, "reason": "invalid_seller_cid"}
	var res_store: Variant = opts.get("residents_store", null)
	if res_store != null and not _resident_exists(clean_seller, res_store):
		return {"ok": false, "reason": "unknown_seller_cid"}

	var op_fn := func() -> Dictionary:
		if not tile_map.placements.has(pid) or not (tile_map.placements[pid] is Dictionary):
			return {"ok": false, "reason": "placement_not_found"}
		var pd := (tile_map.placements[pid] as Dictionary).duplicate(true)
		var pkind := String(pd.get("kind", ""))
		if IsleTileMapScript.is_building_placement_kind(pkind) or not (pkind in ["furniture", "ground_item", "fence"]):
			return {"ok": false, "reason": "placement_not_listable"}
		var iid := String(pd.get("item_id", pd.get("def_id", "")))
		var variant := String(pd.get("variant", ""))
		var meta: Dictionary = (pd.get("meta", {}) as Dictionary).duplicate(true) if (pd.get("meta") is Dictionary) else {}
		var has_children := not (tile_map.surface_children.get(pid, []) as Array).is_empty()
		var chk := can_item_be_listed(iid, meta, db, {
			"mode": mode,
			"has_surface_children": has_children,
			"occupied": bool(opts.get("occupied", false)),
			"ugc_registry": opts.get("ugc_registry", null),
			"variant": variant,
		})
		if not bool(chk.get("ok", false)):
			return chk
		var eff_mode := String(chk["mode"])
		var sale_d := {
			"price": price,
			"seller_cid": clean_seller,
			"pinned": pinned,
			"mode": eff_mode,
		}
		meta["sale"] = sale_d
		meta.erase("for_sale")
		meta.erase("sale_price")
		pd["meta"] = meta
		if not tile_map.update_placement(pid, pd):
			return {"ok": false, "reason": "update_placement_failed"}
		var sku := make_sku_key(iid, variant, meta)
		_record_last_price(tile_map, sku, price)
		_remove_sold_out_pins_at_spot(tile_map, {
			"scope": "outdoor",
			"cx": int(pd.get("cx", 0)),
			"cz": int(pd.get("cz", 0)),
			"host_pid": String(meta.get("host_pid", "")),
			"surface_slot": int(meta.get("surface_slot", -1)),
		})
		return {
			"ok": true,
			"scope": "outdoor",
			"pid": pid,
			"item_id": iid,
			"sku_key": sku,
			"sale": sale_d.duplicate(true),
		}

	var actor := "player" if clean_seller == "clover" else clean_seller
	return _run_tx(session, actor, "commerce_list_outdoor", PackedStringArray(["tile_map"]), op_fn)


static func unlist_outdoor_item(
	session: Variant,
	tile_map: Variant,
	pid: String
) -> Dictionary:
	if tile_map == null or pid.is_empty():
		return {"ok": false, "reason": "missing_dep"}
	if bool(tile_map.write_fence):
		return {"ok": false, "reason": "map_write_fenced"}

	var op_fn := func() -> Dictionary:
		if not tile_map.placements.has(pid) or not (tile_map.placements[pid] is Dictionary):
			return {"ok": false, "reason": "placement_not_found"}
		var pd := (tile_map.placements[pid] as Dictionary).duplicate(true)
		var meta: Dictionary = (pd.get("meta", {}) as Dictionary).duplicate(true) if (pd.get("meta") is Dictionary) else {}
		meta.erase("sale")
		meta.erase("for_sale")
		meta.erase("sale_price")
		pd["meta"] = meta
		if not tile_map.update_placement(pid, pd):
			return {"ok": false, "reason": "update_placement_failed"}
		return {"ok": true, "scope": "outdoor", "pid": pid}

	return _run_tx(session, "player", "commerce_unlist_outdoor", PackedStringArray(["tile_map"]), op_fn)


static func remove_sold_out_pin(session: Variant, tile_map: Variant, pin_id: String) -> Dictionary:
	if tile_map == null or pin_id.is_empty():
		return {"ok": false, "reason": "missing_dep"}
	if bool(tile_map.write_fence):
		return {"ok": false, "reason": "map_write_fenced"}
	var op_fn := func() -> Dictionary:
		if not _remove_sold_out_pin_by_id(tile_map, pin_id):
			return {"ok": false, "reason": "pin_not_found"}
		return {"ok": true, "pin_id": pin_id}
	return _run_tx(session, "player", "commerce_remove_pin", PackedStringArray(["tile_map"]), op_fn)


# =============================================================================
# Shared Storage & Fridge Conservation Helpers (Zero Locked / Zero 0G Gift Touch)
# =============================================================================
static func _is_slot_excluded_from_commerce(slot: Dictionary) -> bool:
	if slot.is_empty():
		return true
	if bool(slot.get("locked", false)) or IslePocketsScript.is_slot_dict_locked(slot):
		return true
	if IslePocketsScript.is_harbor_gift_slot(slot):
		return true
	if IsleHousingScript.is_personal_belonging(slot):
		return true
	var md_v: Variant = slot.get("meta", null)
	if md_v is Dictionary:
		var md := md_v as Dictionary
		if IsleHabitatsScript.is_habitat_non_empty(md):
			return true
	return false


static func sample_identity(item_id: String, variant: String, meta: Dictionary, db: Variant = null) -> Dictionary:
	## Product identity beyond `item_id`/`variant`: dish DNA, pattern design and UGC source ids.
	var out: Dictionary = {"dish_dna": extract_dish_dna(item_id, variant, meta)}
	for k in SAMPLE_IDENTITY_KEYS:
		out[k] = String(meta.get(k, "")).strip_edges()
	out["design_id"] = _resolve_design_id(meta)
	if _is_tabletop_box_item(item_id, meta, db):
		out["tabletop_box_id"] = _resolve_tabletop_box_id(item_id, meta, db)
	return out


static func _slot_matches_sku(slot: Dictionary, item_id: String, variant: String, dish_dna: String, ident: Variant = null, db: Variant = null) -> bool:
	## `ident == null` keeps the legacy id/variant/DNA match; a Dictionary from `sample_identity()`
	## additionally requires every pattern/UGC identity field to be equal (A never sells as B).
	if String(slot.get("id", "")) != item_id:
		return false
	var st_var := String(slot.get("variant", ""))
	var st_meta: Dictionary = slot.get("meta", {}) as Dictionary if (slot.get("meta") is Dictionary) else {}
	var base_ok := false
	if not dish_dna.is_empty():
		base_ok = extract_dish_dna(item_id, st_var, st_meta) == dish_dna
	else:
		base_ok = st_var == variant
	if not base_ok:
		return false
	if ident is Dictionary:
		var want := ident as Dictionary
		var have := sample_identity(item_id, st_var, st_meta, db)
		for k in want.keys():
			if String(have.get(k, "")) != String(want[k]):
				return false
	return true


static func count_shared_sellable_stock(
	homes_store: Variant,
	item_id: String,
	variant: String = "",
	dish_dna: String = "",
	include_fridge: bool = false,
	ident_meta: Variant = null,
	db: Variant = null
) -> int:
	## Pass the listing's `meta` as `ident_meta` for strict same-product (pattern / UGC) matching.
	if homes_store == null or item_id.is_empty():
		return 0
	var ident: Variant = sample_identity(item_id, variant, ident_meta as Dictionary, db) if (ident_meta is Dictionary) else null
	var homes := IsleHomesteadStorageScript.collect_player_homes(homes_store)
	var total := 0
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h == null:
			continue
		if include_fridge:
			for ft in h.fridge_items:
				if not _is_slot_excluded_from_commerce(ft) and _slot_matches_sku(ft, item_id, variant, dish_dna, ident, db):
					total += maxi(1, int(ft.get("qty", 1)))
		for st in h.storage_items:
			if not _is_slot_excluded_from_commerce(st) and _slot_matches_sku(st, item_id, variant, dish_dna, ident, db):
				total += maxi(1, int(st.get("qty", 1)))
	return total


static func _pop_one_from_shared_stock(
	homes_store: Variant,
	item_id: String,
	variant: String,
	dish_dna: String,
	prefer_fridge: bool,
	allow_fridge: bool,
	db: Variant,
	ident_meta: Variant = null
) -> Dictionary:
	if homes_store == null or item_id.is_empty():
		return {"ok": false, "reason": "sold_out"}
	var ident: Variant = sample_identity(item_id, variant, ident_meta as Dictionary, db) if (ident_meta is Dictionary) else null
	var homes := IsleHomesteadStorageScript.collect_player_homes(homes_store)
	var db_c := db as IsleContentDBScript if (db is IsleContentDBScript) else null

	var sources: Array[String] = []
	if allow_fridge and prefer_fridge:
		sources = ["fridge", "storage"]
	elif allow_fridge:
		sources = ["storage", "fridge"]
	else:
		sources = ["storage"]

	for src_kind in sources:
		var best_home: IsleHomeScript = null
		var best_idx: int = -1
		var best_rem_sec: int = 2147483647
		var is_fr := (src_kind == "fridge")
		for h_v in homes:
			var h := h_v as IsleHomeScript
			if h == null:
				continue
			var arr: Array[Dictionary] = h.fridge_items if is_fr else h.storage_items
			for i in range(arr.size()):
				var st := arr[i]
				if _is_slot_excluded_from_commerce(st):
					continue
				if not _slot_matches_sku(st, item_id, variant, dish_dna, ident, db):
					continue
				var rem_sec := 999999999
				if db_c != null:
					var fi := IsleFoodEcologyScript.get_slot_freshness_info(st, db_c)
					if bool(fi.get("perishable", false)):
						rem_sec = int(fi.get("min_rem_sec", 999999999))
				if best_idx < 0 or rem_sec < best_rem_sec:
					best_home = h
					best_idx = i
					best_rem_sec = rem_sec
		if best_home != null and best_idx >= 0:
			var arr_m: Array[Dictionary] = best_home.fridge_items if is_fr else best_home.storage_items
			var cur := arr_m[best_idx]
			var have := maxi(1, int(cur.get("qty", 1)))
			var raw_meta: Dictionary = cur.get("meta", {}) as Dictionary if (cur.get("meta") is Dictionary) else {}
			var cur_var := String(cur.get("variant", ""))
			var cur_dur := int(cur.get("durability", -1))
			var sp := IsleFoodEcologyScript.pop_fifo_fresh_meta(item_id, raw_meta, have, 1, db_c)
			var taken_m := _clean_item_meta_for_delivery(sp["taken_meta"] as Dictionary)
			if not is_fr:
				best_home.storage_revision += 1
			if have <= 1:
				arr_m.remove_at(best_idx)
			else:
				cur["qty"] = have - 1
				cur["meta"] = (sp["remain_meta"] as Dictionary).duplicate(true)
				arr_m[best_idx] = cur
			return {
				"ok": true,
				"source": src_kind,
				"home_id": best_home.bound_home_id,
				"item_id": item_id,
				"variant": cur_var,
				"durability": cur_dur,
				"meta": taken_m,
			}
	return {"ok": false, "reason": "sold_out"}


# =============================================================================
# Catalog Queries
# =============================================================================
static func _build_listing_availability(
	mode: String,
	item_id: String,
	variant: String,
	homes_store: Variant,
	meta: Dictionary = {},
	db: Variant = null
) -> Dictionary:
	if mode == "consumable":
		return {"available_qty": 1, "sold_out": false}
	if mode == "replica":
		return {"available_qty": 99, "sold_out": false}
	var stock_n := count_shared_sellable_stock(homes_store, item_id, variant, "", false, meta, db)
	return {"available_qty": stock_n, "sold_out": stock_n <= 0}


static func _display_name_for_entry(item_id: String, variant: String, meta: Dictionary, db: Variant) -> String:
	if db != null and db is Object and (db as Object).has_method("get_slot_display_name"):
		return String((db as Object).call("get_slot_display_name", {
			"id": item_id,
			"variant": variant,
			"meta": meta,
		}))
	if db != null and db is Object and (db as Object).has_method("get_item_name"):
		return String((db as Object).call("get_item_name", item_id))
	return item_id


static func _is_edible_entry(item_id: String, variant: String, meta: Dictionary, db: Variant) -> Dictionary:
	var stam := 0
	if db != null and db is Object and (db as Object).has_method("get_slot_edible_stamina"):
		stam = int((db as Object).call("get_slot_edible_stamina", {
			"id": item_id,
			"variant": variant,
			"meta": meta,
		}))
	var edible := stam > 0
	if not edible and db != null and db is Object and (db as Object).has_method("item_has_tag"):
		edible = bool((db as Object).call("item_has_tag", item_id, "edible")) or bool((db as Object).call("item_has_tag", item_id, "dish"))
	return {"is_edible": edible, "edible_stamina": stam}


static func collect_venue_listings(
	home_id: String,
	homes_store: Variant,
	tile_map: Variant,
	db: Variant,
	ugc_registry: Variant = null
) -> Dictionary:
	var clean_hid := home_id.strip_edges()
	var listings: Array[Dictionary] = []
	var avail_cnt := 0
	var sold_out_cnt := 0
	var manager_cid := ""

	var home_obj: IsleHomeScript = null
	if homes_store != null and homes_store is Object:
		if (homes_store as Object).has_method("get_home"):
			home_obj = (homes_store as Object).call("get_home", clean_hid) as IsleHomeScript
		if (homes_store as Object).has_method("get_home_venue"):
			var vn_v: Variant = (homes_store as Object).call("get_home_venue", clean_hid)
			if vn_v is Dictionary:
				manager_cid = String((vn_v as Dictionary).get("manager_cid", "")).strip_edges().to_lower()
	elif homes_store is IsleHomeScript:
		home_obj = homes_store as IsleHomeScript

	if home_obj != null:
		var rkeys: Array[String] = []
		for rk in home_obj.rooms.keys():
			rkeys.append(String(rk))
		rkeys.sort()
		for rid in rkeys:
			var rd_v: Variant = home_obj.rooms.get(rid, null)
			if not (rd_v is Dictionary):
				continue
			var r_items: Array = (rd_v as Dictionary).get("items", []) as Array
			for idx in range(r_items.size()):
				var it_v: Variant = r_items[idx]
				if not (it_v is Dictionary):
					continue
				var it := it_v as Dictionary
				var meta_v: Variant = it.get("meta", null)
				if not (meta_v is Dictionary):
					continue
				var meta := meta_v as Dictionary
				var sale_v: Variant = meta.get("sale", null)
				if not (sale_v is Dictionary):
					continue
				var sale := sale_v as Dictionary
				var price := int(sale.get("price", 0))
				var mode := String(sale.get("mode", "")).strip_edges().to_lower()
				if price < MIN_PRICE or price > MAX_PRICE or not (mode in VALID_MODES):
					continue
				var iid := String(it.get("id", ""))
				var variant := String(it.get("variant", ""))
				var is_occ := home_obj.is_room_item_occupied(rid, it)
				var has_ch := (db is IsleContentDBScript) and not _indoor_host_surface_children(r_items, idx, db as IsleContentDBScript).is_empty()
				var chk := can_item_be_listed(iid, meta, db, {
					"mode": mode,
					"has_surface_children": has_ch,
					"occupied": is_occ,
					"ugc_registry": ugc_registry,
					"variant": variant,
				})
				if not bool(chk.get("ok", false)):
					continue
				var av := _build_listing_availability(mode, iid, variant, homes_store, meta, db)
				var is_so := bool(av["sold_out"])
				if is_so:
					sold_out_cnt += 1
				else:
					avail_cnt += 1
				var dna := extract_dish_dna(iid, variant, meta)
				var ed := _is_edible_entry(iid, variant, meta, db)
				listings.append({
					"scope": "indoor",
					"home_id": clean_hid,
					"room_id": rid,
					"uid": String(it.get("uid", "")),
					"x2": int(it.get("x2", 0)),
					"z2": int(it.get("z2", 0)),
					"rot": int(it.get("rot", 0)),
					"item_id": iid,
					"variant": variant,
					"dish_dna": dna,
					"sku_key": make_sku_key(iid, variant, meta),
					"display_name": _display_name_for_entry(iid, variant, meta, db),
					"price": price,
					"seller_cid": String(sale.get("seller_cid", "clover")),
					"manager_cid": manager_cid,
					"pinned": bool(sale.get("pinned", false)),
					"mode": mode,
					"available_qty": int(av["available_qty"]),
					"sold_out": is_so,
					"is_edible": bool(ed["is_edible"]),
					"is_clothing": _is_clothing_item(iid, db),
				})

	var pins := get_sold_out_pins(tile_map, "indoor", clean_hid)
	return {
		"home_id": clean_hid,
		"manager_cid": manager_cid,
		"listings": listings,
		"sold_out_pins": pins,
		"available_count": avail_cnt,
		"sold_out_count": sold_out_cnt,
		"total_count": listings.size(),
	}


static func collect_outdoor_listings(
	tile_map: Variant,
	homes_store: Variant,
	db: Variant,
	ugc_registry: Variant = null
) -> Dictionary:
	var listings: Array[Dictionary] = []
	var stalls: Array[Dictionary] = []
	var avail_cnt := 0
	var sold_out_cnt := 0

	if tile_map != null and tile_map.placements is Dictionary:
		var pids: Array[String] = []
		for pk in tile_map.placements.keys():
			pids.append(String(pk))
		pids.sort()
		for pid in pids:
			var pv: Variant = tile_map.placements[pid]
			if not (pv is Dictionary):
				continue
			var pd := pv as Dictionary
			var st_d := _extract_valid_stall_dict(pd)
			if not st_d.is_empty():
				stalls.append({
					"stall_pid": pid,
					"item_id": String(pd.get("item_id", pd.get("def_id", ""))),
					"cx": int(pd.get("cx", 0)),
					"cz": int(pd.get("cz", 0)),
					"name": String(st_d.get("name", "")),
					"manager_cid": String(st_d.get("manager_cid", "")),
					"sign_design_id": String(st_d.get("sign_design_id", "")),
				})
			var meta_v: Variant = pd.get("meta", null)
			if not (meta_v is Dictionary):
				continue
			var meta := meta_v as Dictionary
			var sale_v: Variant = meta.get("sale", null)
			if not (sale_v is Dictionary):
				continue
			var sale := sale_v as Dictionary
			var price := int(sale.get("price", 0))
			var mode := String(sale.get("mode", "")).strip_edges().to_lower()
			if price < MIN_PRICE or price > MAX_PRICE or not (mode in VALID_MODES):
				continue
			var iid := String(pd.get("item_id", pd.get("def_id", "")))
			var variant := String(pd.get("variant", ""))
			var has_ch := not (tile_map.surface_children.get(pid, []) as Array).is_empty()
			var chk := can_item_be_listed(iid, meta, db, {
				"mode": mode,
				"has_surface_children": has_ch,
				"ugc_registry": ugc_registry,
				"variant": variant,
			})
			if not bool(chk.get("ok", false)):
				continue
			var av := _build_listing_availability(mode, iid, variant, homes_store, meta, db)
			var is_so := bool(av["sold_out"])
			if is_so:
				sold_out_cnt += 1
			else:
				avail_cnt += 1
			var stall_info := resolve_outdoor_stall_for_placement(tile_map, pid)
			var dna := extract_dish_dna(iid, variant, meta)
			var ed := _is_edible_entry(iid, variant, meta, db)
			listings.append({
				"scope": "outdoor",
				"pid": pid,
				"cx": int(pd.get("cx", 0)),
				"cz": int(pd.get("cz", 0)),
				"rot": int(pd.get("rot", 0)),
				"host_pid": String(meta.get("host_pid", "")),
				"surface_slot": int(meta.get("surface_slot", -1)),
				"stall_pid": String(stall_info.get("stall_pid", "")),
				"stall_name": String(stall_info.get("name", "")),
				"manager_cid": String(stall_info.get("manager_cid", "")),
				"item_id": iid,
				"variant": variant,
				"dish_dna": dna,
				"sku_key": make_sku_key(iid, variant, meta),
				"display_name": _display_name_for_entry(iid, variant, meta, db),
				"price": price,
				"seller_cid": String(sale.get("seller_cid", "clover")),
				"pinned": bool(sale.get("pinned", false)),
				"mode": mode,
				"available_qty": int(av["available_qty"]),
				"sold_out": is_so,
				"is_edible": bool(ed["is_edible"]),
				"is_clothing": _is_clothing_item(iid, db),
			})

	var pins := get_sold_out_pins(tile_map, "outdoor", "")
	return {
		"listings": listings,
		"sold_out_pins": pins,
		"stalls": stalls,
		"available_count": avail_cnt,
		"sold_out_count": sold_out_cnt,
		"total_count": listings.size(),
	}


# =============================================================================
# Atomic Purchase Settlement Engine
# =============================================================================
static func _build_replica_delivery_meta(
	item_id: String,
	src_meta: Dictionary,
	db: Variant,
	ugc_registry: Variant,
	buyer_kind: String = "resident"
) -> Dictionary:
	var out: Dictionary = {}
	var did := _resolve_design_id(src_meta)
	if not did.is_empty():
		out["design_id"] = did
	if _is_tabletop_box_item(item_id, src_meta, db):
		var bid := _resolve_tabletop_box_id(item_id, src_meta, db, ugc_registry)
		if not bid.is_empty():
			out["tabletop_box_id"] = bid
		if src_meta.has("tabletop_box_title"):
			out["tabletop_box_title"] = String(src_meta["tabletop_box_title"])
		if src_meta.has("box_version_hash"):
			out["box_version_hash"] = String(src_meta["box_version_hash"])
		out["license"] = _resolve_tabletop_box_license(item_id, src_meta, db, ugc_registry)
	if buyer_kind == "resident":
		# Hard 0 G anti-arbitrage poison-pill: replicas delivered to residents can never be
		# resold for Bells at Partner Cabin / Shop or re-listed for profit.
		out["harbor_gift"] = true
		out["sell_price_override"] = 0
		out["commerce_replica"] = true
	return out


static func _deliver_to_resident_buyer(
	buyer_cid: String,
	residents_store: Variant,
	item_id: String,
	variant: String,
	durability: int,
	meta: Dictionary,
	db: Variant
) -> Dictionary:
	var buyer_pockets := residents_store.get_pockets(buyer_cid) as IslePocketsScript
	var buyer_closet := residents_store.get_closet(buyer_cid) as IsleClosetScript
	if _is_clothing_item(item_id, db):
		var def := _get_item_def(db, item_id)
		var gid := String(def.get("garment_id", item_id))
		var dye_i := _parse_garment_dye(variant)
		if buyer_closet != null and not IsleClosetScript.slot_for_garment(gid).is_empty() and not buyer_closet.owns(gid, dye_i):
			if buyer_closet.grant_garment(gid, dye_i):
				return {"ok": true, "delivered_to": "closet"}
	if buyer_pockets == null:
		return {"ok": false, "reason": "missing_pockets"}
	if not buyer_pockets.can_add(item_id, 1, variant, meta):
		return {"ok": false, "reason": "pocket_full"}
	var add_r := buyer_pockets.add_item(item_id, 1, durability, variant, meta)
	if not bool(add_r.get("ok", false)):
		return {"ok": false, "reason": String(add_r.get("reason", "pocket_full"))}
	return {"ok": true, "delivered_to": "pockets"}


static func purchase_listing(ctx: Dictionary) -> Dictionary:
	var session: Variant = ctx.get("session", null)
	var scope := String(ctx.get("scope", "")).strip_edges().to_lower()
	if not (scope in ["indoor", "outdoor"]):
		return {"ok": false, "reason": "invalid_scope"}
	var homes_store: Variant = ctx.get("homes_store", null)
	var tile_map: Variant = ctx.get("tile_map", null)
	var residents_store: Variant = ctx.get("residents_store", null)
	var db: Variant = ctx.get("db", null)
	var ugc_registry: Variant = ctx.get("ugc_registry", null)
	if residents_store == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	if scope == "indoor" and homes_store == null:
		return {"ok": false, "reason": "missing_homes_store"}
	if scope == "outdoor":
		if tile_map == null:
			return {"ok": false, "reason": "missing_tile_map"}
		if bool(tile_map.write_fence):
			return {"ok": false, "reason": "map_write_fenced"}

	var buyer_kind := String(ctx.get("buyer_kind", "")).strip_edges().to_lower()
	if not (buyer_kind in ["resident", "tourist"]):
		return {"ok": false, "reason": "invalid_buyer_kind"}
	var buyer_cid := String(ctx.get("buyer_cid", "")).strip_edges().to_lower()
	var tourist_budget := int(ctx.get("tourist_budget", 0))
	if buyer_kind == "resident":
		if not _resident_exists(buyer_cid, residents_store):
			return {"ok": false, "reason": "unknown_buyer_cid"}

	var home_id := String(ctx.get("home_id", "")).strip_edges()
	var room_id := String(ctx.get("room_id", "main")).strip_edges()
	var uid := String(ctx.get("uid", "")).strip_edges()
	var pid := String(ctx.get("pid", "")).strip_edges()

	# Pre-peek mode & pinned to determine minimal exact touched_modules for IsleSession.commit_op
	var pre_mode := ""
	var pre_pinned := false
	if scope == "indoor":
		var h_pre: IsleHomeScript = homes_store.get_home(home_id) if (homes_store is Object and (homes_store as Object).has_method("get_home")) else null
		if h_pre == null:
			return {"ok": false, "reason": "home_not_found"}
		var idx_pre := _find_indoor_item_index(h_pre, room_id, uid)
		if idx_pre < 0:
			return {"ok": false, "reason": "listing_not_found"}
		var it_pre := ((h_pre.rooms[room_id] as Dictionary)["items"] as Array)[idx_pre] as Dictionary
		var s_pre: Variant = (it_pre.get("meta", {}) as Dictionary).get("sale", null) if (it_pre.get("meta") is Dictionary) else null
		if not (s_pre is Dictionary):
			return {"ok": false, "reason": "item_not_listed"}
		var s_pre_err := validate_sale_meta(s_pre)
		if not s_pre_err.is_empty():
			return {"ok": false, "reason": s_pre_err}
		pre_mode = String((s_pre as Dictionary).get("mode", "")).strip_edges().to_lower()
		pre_pinned = bool((s_pre as Dictionary).get("pinned", false))
	else:
		if not tile_map.placements.has(pid) or not (tile_map.placements[pid] is Dictionary):
			return {"ok": false, "reason": "listing_not_found"}
		var p_pre := tile_map.placements[pid] as Dictionary
		var s_pre2: Variant = (p_pre.get("meta", {}) as Dictionary).get("sale", null) if (p_pre.get("meta") is Dictionary) else null
		if not (s_pre2 is Dictionary):
			return {"ok": false, "reason": "item_not_listed"}
		var s_pre2_err := validate_sale_meta(s_pre2)
		if not s_pre2_err.is_empty():
			return {"ok": false, "reason": s_pre2_err}
		pre_mode = String((s_pre2 as Dictionary).get("mode", "")).strip_edges().to_lower()
		pre_pinned = bool((s_pre2 as Dictionary).get("pinned", false))

	if not (pre_mode in VALID_MODES):
		return {"ok": false, "reason": "invalid_sale_mode"}
	if pre_mode == "sample" and homes_store == null:
		return {"ok": false, "reason": "missing_homes_store"}
	if pre_mode == "consumable" and pre_pinned and tile_map != null and bool(tile_map.write_fence):
		return {"ok": false, "reason": "map_write_fenced"}

	var touched_arr: Array[String] = ["residents"]
	if scope == "indoor" or pre_mode == "sample":
		touched_arr.append("homes")
	if scope == "outdoor" or (pre_mode == "consumable" and pre_pinned and tile_map != null):
		touched_arr.append("tile_map")
	var touched := PackedStringArray(touched_arr)

	var op_fn := func() -> Dictionary:
		var home_obj: IsleHomeScript = null
		var item_d: Dictionary = {}
		var item_idx := -1
		var iid := ""
		var variant := ""
		var meta: Dictionary = {}
		var has_children := false
		var is_occ := false
		var venue_mgr_cid := ""
		var indoor_host_uid := ""

		if scope == "indoor":
			home_obj = homes_store.get_home(home_id)
			if home_obj == null or not home_obj.rooms.has(room_id):
				return {"ok": false, "reason": "listing_not_found"}
			item_idx = _find_indoor_item_index(home_obj, room_id, uid)
			if item_idx < 0:
				return {"ok": false, "reason": "listing_not_found"}
			var r_items: Array = (home_obj.rooms[room_id] as Dictionary).get("items", []) as Array
			item_d = r_items[item_idx] as Dictionary
			iid = String(item_d.get("id", ""))
			variant = String(item_d.get("variant", ""))
			meta = (item_d.get("meta", {}) as Dictionary).duplicate(true) if (item_d.get("meta") is Dictionary) else {}
			is_occ = home_obj.is_room_item_occupied(room_id, item_d)
			if db is IsleContentDBScript:
				has_children = not _indoor_host_surface_children(r_items, item_idx, db as IsleContentDBScript).is_empty()
				indoor_host_uid = _find_indoor_host_uid(r_items, item_idx, db as IsleContentDBScript)
			if homes_store is Object and (homes_store as Object).has_method("get_home_venue"):
				var vn: Dictionary = (homes_store as Object).call("get_home_venue", home_id) as Dictionary
				venue_mgr_cid = String(vn.get("manager_cid", "")).strip_edges().to_lower()
		else:
			if not tile_map.placements.has(pid) or not (tile_map.placements[pid] is Dictionary):
				return {"ok": false, "reason": "listing_not_found"}
			item_d = tile_map.placements[pid] as Dictionary
			iid = String(item_d.get("item_id", item_d.get("def_id", "")))
			variant = String(item_d.get("variant", ""))
			meta = (item_d.get("meta", {}) as Dictionary).duplicate(true) if (item_d.get("meta") is Dictionary) else {}
			has_children = not (tile_map.surface_children.get(pid, []) as Array).is_empty()
			var stall_info := resolve_outdoor_stall_for_placement(tile_map, pid)
			venue_mgr_cid = String(stall_info.get("manager_cid", "")).strip_edges().to_lower()

		var sale_v: Variant = meta.get("sale", null)
		if not (sale_v is Dictionary):
			return {"ok": false, "reason": "item_not_listed"}
		var sale_err := validate_sale_meta(sale_v)
		if not sale_err.is_empty():
			return {"ok": false, "reason": sale_err}
		var sale := sale_v as Dictionary
		var price := int(sale["price"])
		var mode := String(sale.get("mode", "")).strip_edges().to_lower()
		if mode != pre_mode:
			return {"ok": false, "reason": "listing_changed"}
		var pinned := bool(sale.get("pinned", false))
		var seller_cid := String(sale.get("seller_cid", "clover")).strip_edges().to_lower()

		var chk := can_item_be_listed(iid, meta, db, {
			"mode": mode,
			"has_surface_children": has_children,
			"occupied": is_occ,
			"ugc_registry": ugc_registry,
			"variant": variant,
		})
		if not bool(chk.get("ok", false)):
			return chk

		var payee_cid := resolve_payee_cid(venue_mgr_cid, seller_cid, residents_store)
		var payee_wallet := residents_store.get_wallet(payee_cid) as IsleWalletScript
		if payee_wallet == null:
			return {"ok": false, "reason": "missing_payee_wallet"}
		if not payee_wallet.can_credit_bells(price):
			return {"ok": false, "reason": "payee_wallet_and_abd_full"}

		var buyer_wallet: IsleWalletScript = null
		if buyer_kind == "resident":
			if buyer_cid == payee_cid:
				return {"ok": false, "reason": "cannot_buy_own_listing"}
			buyer_wallet = residents_store.get_wallet(buyer_cid) as IsleWalletScript
			if buyer_wallet == null:
				return {"ok": false, "reason": "missing_buyer_wallet"}
			if (buyer_wallet.pocket_bells + buyer_wallet.abd_bells) < price:
				return {"ok": false, "reason": "insufficient_bells"}
		else:
			if tourist_budget < price:
				return {"ok": false, "reason": "insufficient_tourist_budget"}

		# Pre-mutation guards: never touch stock, wallets or placements before these pass.
		var forbid_self_payee := bool(ctx.get("forbid_self_payee", false))
		if buyer_kind == "resident" and forbid_self_payee and payee_cid == buyer_cid:
			return {"ok": false, "reason": "cannot_buy_own_listing"}
		var stamp_auto_shop_day := int(ctx.get("set_last_auto_shop_day", -1))
		if buyer_kind == "resident" and stamp_auto_shop_day >= 0 and residents_store != null:
			var bst: Variant = residents_store.get_resident(buyer_cid)
			if bst != null and int(bst.last_auto_shop_day) == stamp_auto_shop_day:
				return {"ok": false, "reason": "daily_limit_reached"}
		if mode == "sample" and count_shared_sellable_stock(homes_store, iid, variant, "", false, meta, db) <= 0:
			return {"ok": false, "reason": "sold_out"}

		var dna := extract_dish_dna(iid, variant, meta)
		var delivery_iid := iid
		var delivery_var := variant
		var delivery_dur := int(item_d.get("durability", -1))
		var delivery_meta := _clean_item_meta_for_delivery(meta)
		var created_pin_id := ""
		var sold_out_after := false

		# Acquire physical / replica supply according to mode
		if mode == "consumable":
			if scope == "indoor":
				var rd := home_obj.rooms[room_id] as Dictionary
				var r_items2: Array = rd.get("items", []) as Array
				var x2 := int(item_d.get("x2", 0))
				var z2 := int(item_d.get("z2", 0))
				var rot_i := int(item_d.get("rot", 0))
				for sw_k in IsleHomeScript.SWITCHES.keys():
					if rd.get(sw_k) is Dictionary:
						(rd[sw_k] as Dictionary).erase(uid)
				r_items2.remove_at(item_idx)
				rd["items"] = r_items2
				home_obj.rooms[room_id] = rd
				if tile_map != null:
					clear_pins_for_indoor_item_or_host(tile_map, home_id, room_id, item_d, db)
				if pinned and tile_map != null:
					var existing_p := get_sold_out_pins(tile_map)
					var new_pid := _alloc_pin_id(session, existing_p)
					var pin_rec := {
						"pin_id": new_pid,
						"scope": "indoor",
						"home_id": home_id,
						"room_id": room_id,
						"x2": x2,
						"z2": z2,
						"rot": rot_i,
						"host_uid": indoor_host_uid,
						"item_id": iid,
						"variant": variant,
						"dish_dna": dna,
						"price": price,
						"seller_cid": seller_cid,
					}
					var pin_r := _append_sold_out_pin(tile_map, pin_rec)
					if not bool(pin_r.get("ok", false)):
						return pin_r
					created_pin_id = new_pid
			else:
				var cx := int(item_d.get("cx", 0))
				var cz := int(item_d.get("cz", 0))
				var rot_o := int(item_d.get("rot", 0))
				var hpid_o := String(meta.get("host_pid", ""))
				var sslot_o := int(meta.get("surface_slot", -1))
				var loff_v: Variant = meta.get("local_offset", null)
				var rm_p: Dictionary = tile_map.remove_placement(pid) as Dictionary
				if rm_p.is_empty():
					return {"ok": false, "reason": "remove_placement_failed"}
				clear_pins_for_outdoor_host(tile_map, pid)
				if pinned:
					var existing_po := get_sold_out_pins(tile_map)
					var new_pido := _alloc_pin_id(session, existing_po)
					var pin_reco := {
						"pin_id": new_pido,
						"scope": "outdoor",
						"cx": cx,
						"cz": cz,
						"rot": rot_o,
						"host_pid": hpid_o,
						"surface_slot": sslot_o,
						"item_id": iid,
						"variant": variant,
						"dish_dna": dna,
						"price": price,
						"seller_cid": seller_cid,
					}
					if loff_v is Array and (loff_v as Array).size() == 3:
						pin_reco["local_offset"] = [float((loff_v as Array)[0]), float((loff_v as Array)[1]), float((loff_v as Array)[2])]
					var pin_ro := _append_sold_out_pin(tile_map, pin_reco)
					if not bool(pin_ro.get("ok", false)):
						return pin_ro
					created_pin_id = new_pido
			sold_out_after = true
		elif mode == "sample":
			var pop_r := _pop_one_from_shared_stock(homes_store, iid, variant, "", false, false, db, meta)
			if not bool(pop_r.get("ok", false)):
				return {"ok": false, "reason": "sold_out"}
			delivery_var = String(pop_r.get("variant", variant))
			delivery_dur = int(pop_r.get("durability", -1))
			delivery_meta = (pop_r.get("meta", {}) as Dictionary).duplicate(true)
			sold_out_after = count_shared_sellable_stock(homes_store, iid, variant, "", false, meta, db) <= 0
		elif mode == "replica":
			delivery_meta = _build_replica_delivery_meta(iid, meta, db, ugc_registry, buyer_kind)
			if _is_tabletop_box_item(iid, meta, db):
				var bid_r := _resolve_tabletop_box_id(iid, meta, db, ugc_registry)
				if not (db is Object and (db as Object).has_method("has_item") and bool((db as Object).call("has_item", delivery_iid))):
					if ugc_registry != null and not bid_r.is_empty() and ugc_registry is Object and (ugc_registry as Object).has_method("ensure_tabletop_box_runtime_item"):
						var rt_iid := String((ugc_registry as Object).call("ensure_tabletop_box_runtime_item", bid_r))
						if not rt_iid.is_empty():
							delivery_iid = rt_iid
			sold_out_after = false
		else:
			return {"ok": false, "reason": "invalid_sale_mode"}

		# Deliver item to resident buyer (atomic rollback on pocket full)
		var delivered_to := "tourist_consume"
		if buyer_kind == "resident":
			var del_r := _deliver_to_resident_buyer(buyer_cid, residents_store, delivery_iid, delivery_var, delivery_dur, delivery_meta, db)
			if not bool(del_r.get("ok", false)):
				return del_r
			delivered_to = String(del_r.get("delivered_to", "pockets"))

		# Settle Bells (buyer -> payee)
		if buyer_kind == "resident":
			if not buyer_wallet.spend_any(price):
				return {"ok": false, "reason": "insufficient_bells"}
		var cr := payee_wallet.credit_bells(price, true)
		if not bool(cr.get("ok", false)):
			return {"ok": false, "reason": String(cr.get("reason", "payee_wallet_and_abd_full"))}
		if buyer_kind == "resident" and stamp_auto_shop_day >= 0 and residents_store != null:
			var bst2: Variant = residents_store.get_resident(buyer_cid)
			if bst2 != null:
				bst2.last_auto_shop_day = stamp_auto_shop_day

		var ed := _is_edible_entry(delivery_iid, delivery_var, delivery_meta, db)
		return {
			"ok": true,
			"scope": scope,
			"mode": mode,
			"item_id": delivery_iid,
			"variant": delivery_var,
			"dish_dna": dna,
			"display_name": _display_name_for_entry(delivery_iid, delivery_var, delivery_meta, db),
			"price": price,
			"buyer_kind": buyer_kind,
			"buyer_cid": buyer_cid if buyer_kind == "resident" else "",
			"tourist_id": String(ctx.get("tourist_id", "")) if buyer_kind == "tourist" else "",
			"tourist_budget_remaining": maxi(0, tourist_budget - price) if buyer_kind == "tourist" else 0,
			"payee_cid": payee_cid,
			"credited_to_pocket": int(cr.get("to_pocket", 0)),
			"credited_to_abd": int(cr.get("to_abd", 0)),
			"delivered_to": delivered_to,
			"is_edible": bool(ed["is_edible"]),
			"edible_stamina": int(ed["edible_stamina"]),
			"pin_created": created_pin_id,
			"sold_out_after": sold_out_after,
		}

	var actor_id := buyer_cid if buyer_kind == "resident" else ("tourist:" + String(ctx.get("tourist_id", "guest")))
	return _run_tx(
		session,
		actor_id,
		"commerce_purchase",
		touched,
		op_fn,
		String(ctx.get("request_id", "")),
		ctx.get("request_args", {}) as Dictionary if (ctx.get("request_args") is Dictionary) else {}
	)


# =============================================================================
# Manager Auto-Restock (Pinned Priority) & Free-Slot Autonomous Curation
# =============================================================================
static func _can_place_indoor_commerce_item(
	home_obj: IsleHomeScript,
	room_id: String,
	item_id: String,
	x2: int,
	z2: int,
	rot: int,
	host_uid: String,
	db: IsleContentDBScript
) -> bool:
	if home_obj == null or db == null or not home_obj.rooms.has(room_id):
		return false
	var rd := home_obj.rooms[room_id] as Dictionary
	var r_items: Array = rd.get("items", []) as Array
	var mask_info := home_obj.get_room_mask_info(room_id)
	var layer := IsleRoomLayoutScript.get_item_place_layer(item_id, db)
	if not host_uid.is_empty():
		var h_idx2 := _find_indoor_item_index(home_obj, room_id, host_uid)
		if h_idx2 < 0:
			return false
		var host_it := r_items[h_idx2] as Dictionary
		if home_obj.is_room_item_occupied(room_id, host_it):
			return false
		var hiid := String(host_it.get("id", ""))
		if not _is_indoor_display_host(hiid, db):
			return false
		var h_fp := IsleRoomLayoutScript.get_item_footprint(hiid, db, int(host_it.get("rot", 0)))
		var h_rect := Rect2i(int(host_it.get("x2", 0)), int(host_it.get("z2", 0)), h_fp.x, h_fp.y)
		var c_fp := IsleRoomLayoutScript.get_item_footprint(item_id, db, rot)
		var c_rect := Rect2i(x2, z2, c_fp.x, c_fp.y)
		if not h_rect.encloses(c_rect):
			return false
		for j in range(r_items.size()):
			if j == h_idx2:
				continue
			var ex := r_items[j] as Dictionary
			var eiid := String(ex.get("id", ""))
			if IsleRoomLayoutScript.get_item_place_layer(eiid, db) in ["rug", "wall"]:
				continue
			var e_fp := IsleRoomLayoutScript.get_item_footprint(eiid, db, int(ex.get("rot", 0)))
			var e_rect := Rect2i(int(ex.get("x2", 0)), int(ex.get("z2", 0)), e_fp.x, e_fp.y)
			if c_rect.intersects(e_rect):
				return false
		return true
	if layer == "surface":
		var chk := IsleRoomLayoutScript.can_place(r_items, mask_info, item_id, x2, z2, rot, db)
		return bool(chk.get("ok", false))
	var chk2 := IsleRoomLayoutScript.can_place(r_items, mask_info, item_id, x2, z2, rot, db)
	return bool(chk2.get("ok", false))


static func _spot_reserved_by_indoor_pin(pins: Array[Dictionary], home_id: String, room_id: String, rect: Rect2i, db: IsleContentDBScript) -> bool:
	for pin in pins:
		if String(pin.get("scope", "")) != "indoor":
			continue
		if String(pin.get("home_id", "")) != home_id or String(pin.get("room_id", "")) != room_id:
			continue
		var p_fp := IsleRoomLayoutScript.get_item_footprint(String(pin.get("item_id", "")), db, int(pin.get("rot", 0)))
		var p_rect := Rect2i(int(pin.get("x2", 0)), int(pin.get("z2", 0)), p_fp.x, p_fp.y)
		if rect.intersects(p_rect):
			return true
	return false


static func _spot_reserved_by_outdoor_pin(pins: Array[Dictionary], host_pid: String, surface_slot: int, cx: int, cz: int) -> bool:
	for pin in pins:
		if String(pin.get("scope", "")) != "outdoor":
			continue
		if not host_pid.is_empty():
			if String(pin.get("host_pid", "")) == host_pid and int(pin.get("surface_slot", -1)) == surface_slot:
				return true
		elif int(pin.get("cx", -1)) == cx and int(pin.get("cz", -1)) == cz:
			return true
	return false


static func _is_curatable_consumable_item(item_id: String, variant: String, meta: Dictionary, db: IsleContentDBScript) -> bool:
	if item_id.is_empty() or db == null or not db.has_item(item_id):
		return false
	var chk := can_item_be_listed(item_id, meta, db, {"mode": "consumable", "variant": variant})
	if not bool(chk.get("ok", false)):
		return false
	if infer_sale_mode(item_id, meta, db) != "consumable":
		return false
	var cat := db.get_item_category(item_id)
	return (
		db.item_has_tag(item_id, "dish")
		or db.item_has_tag(item_id, "edible")
		or cat in ["crop", "fruit", "forage", "food", "consumable"]
	)


static func _pick_and_pop_surplus_candidate(
	homes_store: Variant,
	manager_pockets: IslePocketsScript,
	db: IsleContentDBScript,
	placer: Callable = Callable()
) -> Dictionary:
	## Selects 1 unit from abundant (>= 2) unlocked non-gift shared fridge/storage stock,
	## or from the manager's own unlocked, unequipped pockets (>= 2 surplus).
	## When `placer` is valid it is called as `placer.call(item_id) -> Dictionary` BEFORE popping;
	## candidates whose placer result is empty are skipped, and the chosen spot is returned in `"spot"`.
	var homes := IsleHomesteadStorageScript.collect_player_homes(homes_store)
	var counts: Dictionary = {} # key -> {id, variant, dna, is_food, total}
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h == null:
			continue
		for is_fr in [true, false]:
			var arr: Array[Dictionary] = h.fridge_items if is_fr else h.storage_items
			for st in arr:
				if _is_slot_excluded_from_commerce(st):
					continue
				var iid := String(st.get("id", ""))
				var var_s := String(st.get("variant", ""))
				var md: Dictionary = st.get("meta", {}) as Dictionary if (st.get("meta") is Dictionary) else {}
				if not _is_curatable_consumable_item(iid, var_s, md, db):
					continue
				var dna := extract_dish_dna(iid, var_s, md)
				var key := "%s|%s|%s" % [iid, var_s, dna]
				if not counts.has(key):
					counts[key] = {
						"item_id": iid,
						"variant": var_s,
						"dna": dna,
						"is_food": IsleHomeScript.is_fridge_eligible_item(iid, db),
						"total": 0,
					}
				var rec := counts[key] as Dictionary
				rec["total"] = int(rec["total"]) + maxi(1, int(st.get("qty", 1)))
				counts[key] = rec

	var ckeys: Array[String] = []
	for k in counts.keys():
		if int((counts[k] as Dictionary)["total"]) >= 2:
			ckeys.append(String(k))
	ckeys.sort()
	for ck in ckeys:
		var info := counts[ck] as Dictionary
		var is_f := bool(info["is_food"])
		var spot: Dictionary = {}
		if placer.is_valid():
			spot = placer.call(String(info["item_id"])) as Dictionary
			if spot.is_empty():
				continue
		var pop_r := _pop_one_from_shared_stock(
			homes_store,
			String(info["item_id"]),
			String(info["variant"]),
			String(info["dna"]),
			is_f,
			is_f,
			db
		)
		if bool(pop_r.get("ok", false)):
			if not spot.is_empty():
				pop_r["spot"] = spot
			return pop_r

	if manager_pockets != null:
		for si in range(manager_pockets.slots.size()):
			if manager_pockets.is_slot_protected(si, true):
				continue
			var sd := manager_pockets.peek_slot(si)
			if _is_slot_excluded_from_commerce(sd):
				continue
			if int(sd.get("qty", 0)) < 2:
				continue
			var piid := String(sd.get("id", ""))
			var pvar := String(sd.get("variant", ""))
			var pmd: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
			if not _is_curatable_consumable_item(piid, pvar, pmd, db):
				continue
			var p_spot: Dictionary = {}
			if placer.is_valid():
				p_spot = placer.call(piid) as Dictionary
				if p_spot.is_empty():
					continue
			var rm := manager_pockets.remove_slot(si, 1)
			if bool(rm.get("ok", false)):
				var rem_d := rm.get("removed", {}) as Dictionary
				var rem_m: Dictionary = rem_d.get("meta", {}) as Dictionary if (rem_d.get("meta") is Dictionary) else {}
				var out_p := {
					"ok": true,
					"source": "manager_pocket",
					"item_id": piid,
					"variant": pvar,
					"durability": int(rem_d.get("durability", -1)),
					"meta": _clean_item_meta_for_delivery(rem_m),
				}
				if not p_spot.is_empty():
					out_p["spot"] = p_spot
				return out_p
	return {"ok": false, "reason": "no_surplus_stock"}


static func _alloc_outdoor_pid(session: Variant, tile_map: Variant) -> String:
	if session != null and session is Object and (session as Object).has_method("alloc_id"):
		return String((session as Object).call("alloc_id", "pf"))
	var seq := 1
	var cand := "pf_comm_%06d" % seq
	while tile_map.placements.has(cand):
		seq += 1
		cand = "pf_comm_%06d" % seq
	return cand


static func _has_surplus_candidate(
	homes_store: Variant,
	manager_pockets: IslePocketsScript,
	db: IsleContentDBScript
) -> bool:
	var homes := IsleHomesteadStorageScript.collect_player_homes(homes_store)
	var counts: Dictionary = {}
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h == null:
			continue
		for is_fr in [true, false]:
			var arr: Array[Dictionary] = h.fridge_items if is_fr else h.storage_items
			for st in arr:
				if _is_slot_excluded_from_commerce(st):
					continue
				var iid := String(st.get("id", ""))
				var var_s := String(st.get("variant", ""))
				var md: Dictionary = st.get("meta", {}) as Dictionary if (st.get("meta") is Dictionary) else {}
				if not _is_curatable_consumable_item(iid, var_s, md, db):
					continue
				var dna := extract_dish_dna(iid, var_s, md)
				var key := "%s|%s|%s" % [iid, var_s, dna]
				var next_n := int(counts.get(key, 0)) + maxi(1, int(st.get("qty", 1)))
				if next_n >= 2:
					return true
				counts[key] = next_n
	if manager_pockets != null:
		for si in range(manager_pockets.slots.size()):
			if manager_pockets.is_slot_protected(si, true):
				continue
			var sd := manager_pockets.peek_slot(si)
			if _is_slot_excluded_from_commerce(sd):
				continue
			if int(sd.get("qty", 0)) < 2:
				continue
			var piid := String(sd.get("id", ""))
			var pvar := String(sd.get("variant", ""))
			var pmd: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
			if _is_curatable_consumable_item(piid, pvar, pmd, db):
				return true
	return false


static func _outdoor_pin_world_xz(tile_map: Variant, pin: Dictionary) -> Vector2:
	var hpid := String(pin.get("host_pid", "")).strip_edges()
	if not hpid.is_empty() and tile_map != null and (tile_map.placements is Dictionary) and tile_map.placements.has(hpid) and (tile_map.placements[hpid] is Dictionary):
		var hpd := tile_map.placements[hpid] as Dictionary
		var loff_v: Variant = pin.get("local_offset", null)
		if loff_v is Array and (loff_v as Array).size() >= 3:
			var pos3 := IsleOutdoorLayoutScript.position(tile_map, hpd, {"host_pid": hpid, "local_offset": loff_v})
			return Vector2(pos3.x, pos3.z)
		return _placement_world_center_xz(tile_map, hpd)
	return IsleTileMapScript.cell_center_xz(int(pin.get("cx", 0)), int(pin.get("cz", 0)))


static func _resolve_outdoor_pin_stall_info(tile_map: Variant, pin: Dictionary) -> Dictionary:
	if tile_map == null or not (tile_map.placements is Dictionary):
		return {}
	var hpid := String(pin.get("host_pid", "")).strip_edges()
	if not hpid.is_empty() and tile_map.placements.has(hpid) and (tile_map.placements[hpid] is Dictionary):
		var hpd := tile_map.placements[hpid] as Dictionary
		var host_st := _extract_valid_stall_dict(hpd)
		if not host_st.is_empty():
			return {
				"stall_pid": hpid,
				"name": String(host_st.get("name", "")),
				"manager_cid": String(host_st.get("manager_cid", "")),
				"sign_design_id": String(host_st.get("sign_design_id", "")),
				"distance_m": 0.0,
			}
		return _resolve_outdoor_stall_for_xz(tile_map, _outdoor_pin_world_xz(tile_map, pin))
	var cx := int(pin.get("cx", -1))
	var cz := int(pin.get("cz", -1))
	if not IsleTileMapScript.in_bounds(cx, cz):
		return {}
	return _resolve_outdoor_stall_for_xz(tile_map, IsleTileMapScript.cell_center_xz(cx, cz))


static func _validate_outdoor_stall_anchor(tile_map: Variant, stall_pid: String, manager_cid: String) -> Dictionary:
	if stall_pid.is_empty():
		return {"ok": true, "has_anchor": false, "anchor_xz": Vector2.ZERO}
	if tile_map == null or not (tile_map.placements is Dictionary) or not tile_map.placements.has(stall_pid) or not (tile_map.placements[stall_pid] is Dictionary):
		return {"ok": false, "reason": "stall_signboard_missing"}
	var anchor_pd := tile_map.placements[stall_pid] as Dictionary
	var st_d := _extract_valid_stall_dict(anchor_pd)
	if st_d.is_empty():
		return {"ok": false, "reason": "stall_signboard_missing"}
	var st_mgr := String(st_d.get("manager_cid", "")).strip_edges().to_lower()
	if not st_mgr.is_empty() and st_mgr != manager_cid:
		return {"ok": false, "reason": "stall_manager_mismatch"}
	return {"ok": true, "has_anchor": true, "anchor_xz": _placement_world_center_xz(tile_map, anchor_pd), "stall": st_d}


static func _outdoor_pin_matches_restock_scope(tile_map: Variant, pin: Dictionary, stall_pid: String, anchor_xz: Vector2) -> bool:
	var hpid := String(pin.get("host_pid", "")).strip_edges()
	var owner_st := _resolve_outdoor_pin_stall_info(tile_map, pin)
	var owner_pid := String(owner_st.get("stall_pid", ""))
	if not stall_pid.is_empty():
		if owner_pid != stall_pid:
			return false
		if hpid != stall_pid:
			var pin_xz := _outdoor_pin_world_xz(tile_map, pin)
			if pin_xz.distance_to(anchor_xz) > STALL_LINK_RADIUS_M + 0.0001:
				return false
		return true
	# Standalone pin recovery (stall_pid == ""): strictly skip any pin owned by a signboard stall.
	return owner_pid.is_empty()


static func _find_outdoor_display_hosts(tile_map: Variant, stall_pid: String, db: IsleContentDBScript) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if tile_map == null or not (tile_map.placements is Dictionary):
		return out
	var has_anchor: bool = not stall_pid.is_empty() and bool(tile_map.placements.has(stall_pid)) and (tile_map.placements[stall_pid] is Dictionary)
	if not has_anchor:
		return out
	var anchor_pd := tile_map.placements[stall_pid] as Dictionary
	if _extract_valid_stall_dict(anchor_pd).is_empty():
		return out
	var anchor_xz := _placement_world_center_xz(tile_map, anchor_pd)
	var pids: Array[String] = []
	for pk in tile_map.placements.keys():
		pids.append(String(pk))
	pids.sort()
	for pid in pids:
		var pd := tile_map.placements[pid] as Dictionary
		if String(pd.get("kind", "")) != "furniture":
			continue
		var md: Dictionary = pd.get("meta", {}) as Dictionary if (pd.get("meta") is Dictionary) else {}
		if md.has("host_pid"):
			continue
		var iid := String(pd.get("item_id", pd.get("def_id", "")))
		if not (iid in FREE_SLOT_DISPLAY_HOSTS) and not IsleRoomLayoutScript.item_is_table_host(iid, db):
			continue
		if pid != stall_pid:
			if not _extract_valid_stall_dict(pd).is_empty():
				continue
			if _placement_world_center_xz(tile_map, pd).distance_to(anchor_xz) > STALL_LINK_RADIUS_M + 0.0001:
				continue
			var owner_st := resolve_outdoor_stall_for_placement(tile_map, pid)
			if String(owner_st.get("stall_pid", "")) != stall_pid:
				continue
		out.append(pd)
	return out


static func _has_any_restock_work(
	scope: String,
	home_id: String,
	home_obj: IsleHomeScript,
	stall_pid: String,
	anchor_xz: Vector2,
	eff_allow_free_slots: bool,
	homes_store: Variant,
	tile_map: Variant,
	mgr_pockets: IslePocketsScript,
	db: IsleContentDBScript,
	catalog: Variant,
	only_pin_id: String = ""
) -> bool:
	var cand_pins := get_sold_out_pins(tile_map, scope, home_id if scope == "indoor" else "")
	for pin in cand_pins:
		if not only_pin_id.is_empty() and String(pin.get("pin_id", "")) != only_pin_id:
			continue
		var piid := String(pin.get("item_id", ""))
		var pvar := String(pin.get("variant", ""))
		var pdna := String(pin.get("dish_dna", ""))
		var pprice := int(pin.get("price", 0))
		if piid.is_empty() or pprice < MIN_PRICE or pprice > MAX_PRICE:
			continue
		var is_food := IsleHomeScript.is_fridge_eligible_item(piid, db)
		if count_shared_sellable_stock(homes_store, piid, pvar, pdna, is_food) <= 0:
			continue
		if scope == "indoor":
			var rid := String(pin.get("room_id", "main"))
			var x2 := int(pin.get("x2", 0))
			var z2 := int(pin.get("z2", 0))
			var rot := posmod(int(pin.get("rot", 0)), 360)
			var huid := String(pin.get("host_uid", ""))
			if _can_place_indoor_commerce_item(home_obj, rid, piid, x2, z2, rot, huid, db):
				return true
		else:
			var cx := int(pin.get("cx", -1))
			var cz := int(pin.get("cz", -1))
			var hpid := String(pin.get("host_pid", ""))
			var sslot := int(pin.get("surface_slot", -1))
			if not IsleTileMapScript.in_bounds(cx, cz):
				continue
			if not _outdoor_pin_matches_restock_scope(tile_map, pin, stall_pid, anchor_xz):
				continue
			if not hpid.is_empty():
				if not tile_map.placements.has(hpid) or not (tile_map.placements[hpid] is Dictionary):
					continue
				var slot_busy := false
				for sib in IsleOutdoorLayoutScript.children(tile_map, hpid):
					if sib is Dictionary and int(((sib as Dictionary).get("meta", {}) as Dictionary).get("surface_slot", -1)) == sslot:
						slot_busy = true
						break
				if slot_busy:
					continue
				var loff_v: Variant = pin.get("local_offset", null)
				if loff_v is Array and (loff_v as Array).size() == 3:
					return true
				if not _compute_outdoor_surface_slot(tile_map, tile_map.placements[hpid] as Dictionary, db, catalog, sslot, []).is_empty():
					return true
			elif tile_map.get_any_placement_at(cx, cz).is_empty():
				return true

	if not eff_allow_free_slots:
		return false
	if not _has_surplus_candidate(homes_store, mgr_pockets, db):
		return false

	if scope == "indoor":
		var rkeys: Array[String] = []
		for rk in home_obj.rooms.keys():
			rkeys.append(String(rk))
		rkeys.sort()
		for rid in rkeys:
			var rd := home_obj.rooms[rid] as Dictionary
			var r_items: Array = rd.get("items", []) as Array
			for hi in range(r_items.size()):
				var hit := r_items[hi] as Dictionary
				var hiid := String(hit.get("id", ""))
				if not ((hiid in FREE_SLOT_DISPLAY_HOSTS) or IsleRoomLayoutScript.item_is_table_host(hiid, db)):
					continue
				if home_obj.is_room_item_occupied(rid, hit):
					continue
				var huid := String(hit.get("uid", ""))
				var h_fp := IsleRoomLayoutScript.get_item_footprint(hiid, db, int(hit.get("rot", 0)))
				var hx2 := int(hit.get("x2", 0))
				var hz2 := int(hit.get("z2", 0))
				for dz in range(0, maxi(1, h_fp.y - 1), 2):
					for dx in range(0, maxi(1, h_fp.x - 1), 2):
						var cand_x := hx2 + dx
						var cand_z := hz2 + dz
						var cand_rect := Rect2i(cand_x, cand_z, 2, 2)
						if _spot_reserved_by_indoor_pin(cand_pins, home_id, rid, cand_rect, db):
							continue
						if _can_place_indoor_commerce_item(home_obj, rid, "dish_custom", cand_x, cand_z, 0, huid, db):
							return true
		return false

	var hosts := _find_outdoor_display_hosts(tile_map, stall_pid, db)
	for h_pd in hosts:
		if not _compute_outdoor_surface_slot(tile_map, h_pd, db, catalog, -1, cand_pins).is_empty():
			return true
	return false


static func _compute_outdoor_surface_slot(tile_map: Variant, host: Dictionary, db: IsleContentDBScript, catalog: Variant, preferred_slot: int, pins: Array[Dictionary]) -> Dictionary:
	var host_id := String(host.get("id", ""))
	var host_iid := String(host.get("item_id", host.get("def_id", "")))
	var def := db.get_item(host_iid)
	var busy := {}
	for ch in IsleOutdoorLayoutScript.children(tile_map, host_id):
		if ch is Dictionary and (ch as Dictionary).get("meta") is Dictionary:
			busy[int(((ch as Dictionary)["meta"] as Dictionary).get("surface_slot", -1))] = true
	var fp: Array = def.get("fp", [2, 2]) as Array if (def.get("fp") is Array) else [2, 2]
	var nx := 2 if int(fp[0]) > 2 else 1
	var nz := 2 if int(fp[1]) > 2 else 1
	var y := 1.0 if host_iid == "furn_open_market_stall" else IsleRoomLayoutScript.get_table_surface_y(host_iid, db, catalog) * 1.18
	for i in range(nx * nz):
		if preferred_slot >= 0 and preferred_slot != i:
			continue
		if busy.has(i):
			continue
		if preferred_slot < 0 and _spot_reserved_by_outdoor_pin(pins, host_id, i, int(host.get("cx", 0)), int(host.get("cz", 0))):
			continue
		var x := (float(i % nx) - float(nx - 1) * 0.5) * (1.6 if host_iid == "furn_open_market_stall" else 0.85)
		var z := (float(floori(float(i) / float(nx))) - float(nz - 1) * 0.5) * 0.69
		return {"host_pid": host_id, "surface_slot": i, "local_offset": [x, y, z]}
	return {}


static func restock_venue_or_stall_by_manager(ctx: Dictionary) -> Dictionary:
	var session: Variant = ctx.get("session", null)
	var scope := String(ctx.get("scope", "indoor")).strip_edges().to_lower()
	if not (scope in ["indoor", "outdoor"]):
		return {"ok": false, "reason": "invalid_scope"}
	var homes_store: Variant = ctx.get("homes_store", null)
	var tile_map: Variant = ctx.get("tile_map", null)
	var residents_store: Variant = ctx.get("residents_store", null)
	var db_v: Variant = ctx.get("db", null)
	var catalog: Variant = ctx.get("catalog", null)
	if homes_store == null or tile_map == null or not (db_v is IsleContentDBScript):
		return {"ok": false, "reason": "missing_dep"}
	if bool(tile_map.write_fence):
		return {"ok": false, "reason": "map_write_fenced"}
	var db := db_v as IsleContentDBScript

	var home_id := String(ctx.get("home_id", "")).strip_edges()
	var stall_pid := String(ctx.get("stall_pid", "")).strip_edges()
	var only_pin_id := String(ctx.get("only_pin_id", "")).strip_edges()
	var manager_cid := String(ctx.get("manager_cid", "")).strip_edges().to_lower()
	if manager_cid.is_empty():
		if scope == "indoor" and not home_id.is_empty() and homes_store is Object and (homes_store as Object).has_method("get_home_venue"):
			var vn: Dictionary = (homes_store as Object).call("get_home_venue", home_id) as Dictionary
			manager_cid = String(vn.get("manager_cid", "")).strip_edges().to_lower()
		elif scope == "outdoor" and not stall_pid.is_empty() and tile_map.placements.has(stall_pid):
			var st_d := _extract_valid_stall_dict(tile_map.placements[stall_pid] as Dictionary)
			manager_cid = String(st_d.get("manager_cid", "")).strip_edges().to_lower()
	if manager_cid.is_empty():
		manager_cid = IsleResidentsStoreScript.HERO_ID
	if not is_valid_lower_id(manager_cid, MAX_SELLER_CID_LEN, false):
		return {"ok": false, "reason": "invalid_manager_cid"}
	if residents_store != null and not _resident_exists(manager_cid, residents_store):
		return {"ok": false, "reason": "unknown_manager_cid"}

	var allow_free_slots := bool(ctx.get("allow_free_slots", true))
	var eff_allow_free_slots := allow_free_slots and (scope == "indoor" or not stall_pid.is_empty())
	var max_restock := clampi(int(ctx.get("max_restock", 4)), 1, 16)
	var home_obj: IsleHomeScript = null
	var pre_anchor_xz := Vector2.ZERO
	if scope == "indoor":
		home_obj = homes_store.get_home(home_id) if (homes_store is Object and (homes_store as Object).has_method("get_home")) else null
		if home_obj == null:
			return {"ok": false, "reason": "home_not_found"}
	elif not stall_pid.is_empty():
		var pre_st := _validate_outdoor_stall_anchor(tile_map, stall_pid, manager_cid)
		if not bool(pre_st.get("ok", false)):
			return {"ok": false, "reason": String(pre_st.get("reason", "stall_signboard_missing"))}
		pre_anchor_xz = pre_st.get("anchor_xz", Vector2.ZERO) as Vector2

	var pre_mgr_pockets: IslePocketsScript = residents_store.get_pockets(manager_cid) as IslePocketsScript if (residents_store != null and residents_store is Object and (residents_store as Object).has_method("get_pockets")) else null
	if not _has_any_restock_work(scope, home_id, home_obj, stall_pid, pre_anchor_xz, eff_allow_free_slots, homes_store, tile_map, pre_mgr_pockets, db, catalog, only_pin_id):
		return {
			"ok": true,
			"noop": true,
			"restocked_pins": [],
			"curated_free_slots": [],
			"total_placed": 0,
		}

	var touched_arr: Array[String] = ["homes", "tile_map"]
	if eff_allow_free_slots and residents_store != null:
		touched_arr.append("residents")
	var touched := PackedStringArray(touched_arr)

	var op_fn := func() -> Dictionary:
		var restocked_pins: Array[Dictionary] = []
		var curated_free: Array[Dictionary] = []
		var placed_total := 0

		var anchor_xz := Vector2.ZERO
		if scope == "outdoor" and not stall_pid.is_empty():
			var st_chk := _validate_outdoor_stall_anchor(tile_map, stall_pid, manager_cid)
			if not bool(st_chk.get("ok", false)):
				return {"ok": false, "reason": String(st_chk.get("reason", "stall_signboard_missing"))}
			anchor_xz = st_chk.get("anchor_xz", Vector2.ZERO) as Vector2

		# -----------------------------------------------------------------
		# Phase 1: Strictly prioritize player sold_out_pins (exact SKU + price + pinned=true)
		# -----------------------------------------------------------------
		var cand_pins := get_sold_out_pins(tile_map, scope, home_id if scope == "indoor" else "")

		for pin in cand_pins:
			if placed_total >= max_restock:
				break
			var pin_id := String(pin.get("pin_id", ""))
			if not only_pin_id.is_empty() and pin_id != only_pin_id:
				continue
			var piid := String(pin.get("item_id", ""))
			var pvar := String(pin.get("variant", ""))
			var pdna := String(pin.get("dish_dna", ""))
			var pprice := int(pin.get("price", 0))
			if piid.is_empty() or pprice < MIN_PRICE or pprice > MAX_PRICE:
				continue
			var pseller := String(pin.get("seller_cid", "")).strip_edges().to_lower()
			if not is_valid_lower_id(pseller, MAX_SELLER_CID_LEN, false):
				pseller = manager_cid
			var is_food := IsleHomeScript.is_fridge_eligible_item(piid, db)
			if count_shared_sellable_stock(homes_store, piid, pvar, pdna, is_food) <= 0:
				continue

			if scope == "indoor":
				var rid := String(pin.get("room_id", "main"))
				var x2 := int(pin.get("x2", 0))
				var z2 := int(pin.get("z2", 0))
				var rot := posmod(int(pin.get("rot", 0)), 360)
				var huid := String(pin.get("host_uid", ""))
				if not _can_place_indoor_commerce_item(home_obj, rid, piid, x2, z2, rot, huid, db):
					continue
				var pop_in := _pop_one_from_shared_stock(homes_store, piid, pvar, pdna, is_food, is_food, db)
				if not bool(pop_in.get("ok", false)):
					continue
				var pmeta_in: Dictionary = (pop_in.get("meta", {}) as Dictionary).duplicate(true)
				pmeta_in["sale"] = {
					"price": pprice,
					"seller_cid": pseller,
					"pinned": true,
					"mode": "consumable",
				}
				home_obj._furn_seq += 1
				var new_uid := "rf_%04d" % home_obj._furn_seq
				var rd := home_obj.rooms[rid] as Dictionary
				var r_items: Array = rd.get("items", []) as Array
				r_items.append({
					"uid": new_uid,
					"id": piid,
					"x2": x2,
					"z2": z2,
					"rot": rot,
					"variant": String(pop_in.get("variant", pvar)),
					"durability": int(pop_in.get("durability", 0)),
					"meta": pmeta_in,
				})
				rd["items"] = r_items
				home_obj.rooms[rid] = rd
				_remove_sold_out_pin_by_id(tile_map, pin_id)
				restocked_pins.append({
					"pin_id": pin_id,
					"scope": "indoor",
					"home_id": home_id,
					"room_id": rid,
					"uid": new_uid,
					"item_id": piid,
					"price": pprice,
					"pinned": true,
				})
				placed_total += 1
			else:
				var cx := int(pin.get("cx", -1))
				var cz := int(pin.get("cz", -1))
				var rot_o := posmod(int(pin.get("rot", 0)), 360)
				var hpid := String(pin.get("host_pid", ""))
				var sslot := int(pin.get("surface_slot", -1))
				if not IsleTileMapScript.in_bounds(cx, cz):
					continue
				if not _outdoor_pin_matches_restock_scope(tile_map, pin, stall_pid, anchor_xz):
					continue
				var surf_meta: Dictionary = {}
				if not hpid.is_empty():
					if not tile_map.placements.has(hpid) or not (tile_map.placements[hpid] is Dictionary):
						continue
					var host_pd := tile_map.placements[hpid] as Dictionary
					# Verify target surface_slot is free
					var slot_busy := false
					for sib in IsleOutdoorLayoutScript.children(tile_map, hpid):
						if sib is Dictionary and int(((sib as Dictionary).get("meta", {}) as Dictionary).get("surface_slot", -1)) == sslot:
							slot_busy = true
							break
					if slot_busy:
						continue
					var loff_v: Variant = pin.get("local_offset", null)
					if loff_v is Array and (loff_v as Array).size() == 3:
						surf_meta = {
							"host_pid": hpid,
							"surface_slot": sslot,
							"local_offset": [float((loff_v as Array)[0]), float((loff_v as Array)[1]), float((loff_v as Array)[2])],
						}
					else:
						surf_meta = _compute_outdoor_surface_slot(tile_map, host_pd, db, catalog, sslot, [])
						if surf_meta.is_empty():
							continue
				else:
					if not tile_map.get_any_placement_at(cx, cz).is_empty():
						continue
				var pop_out := _pop_one_from_shared_stock(homes_store, piid, pvar, pdna, is_food, is_food, db)
				if not bool(pop_out.get("ok", false)):
					continue
				var pmeta_out: Dictionary = (pop_out.get("meta", {}) as Dictionary).duplicate(true)
				for smk in surf_meta.keys():
					pmeta_out[smk] = surf_meta[smk]
				pmeta_out["sale"] = {
					"price": pprice,
					"seller_cid": pseller,
					"pinned": true,
					"mode": "consumable",
				}
				var new_opid := _alloc_outdoor_pid(session, tile_map)
				var entry_out := {
					"id": new_opid,
					"kind": "furniture",
					"item_id": piid,
					"def_id": piid,
					"cx": cx,
					"cz": cz,
					"w": 1,
					"h": 1,
					"rot": rot_o,
					"blocking": hpid.is_empty(),
					"variant": String(pop_out.get("variant", pvar)),
					"meta": pmeta_out,
				}
				if not tile_map.add_placement(entry_out):
					return {"ok": false, "reason": "restock_add_placement_failed"}
				_remove_sold_out_pin_by_id(tile_map, pin_id)
				restocked_pins.append({
					"pin_id": pin_id,
					"scope": "outdoor",
					"pid": new_opid,
					"item_id": piid,
					"price": pprice,
					"pinned": true,
				})
				placed_total += 1

		# -----------------------------------------------------------------
		# Phase 2: Optional Free-Slot Autonomous Curation (never touches pinned items/spots!)
		# -----------------------------------------------------------------
		if eff_allow_free_slots and placed_total < max_restock:
			var mgr_pockets: IslePocketsScript = residents_store.get_pockets(manager_cid) as IslePocketsScript if (residents_store != null and residents_store is Object and (residents_store as Object).has_method("get_pockets")) else null
			var remaining_pins := get_sold_out_pins(tile_map, scope, home_id if scope == "indoor" else "")

			if scope == "indoor":
				var rkeys: Array[String] = []
				for rk in home_obj.rooms.keys():
					rkeys.append(String(rk))
				rkeys.sort()
				for rid in rkeys:
					if placed_total >= max_restock:
						break
					var rd := home_obj.rooms[rid] as Dictionary
					var r_items: Array = rd.get("items", []) as Array
					var host_indices: Array[int] = []
					for hi in range(r_items.size()):
						var hit := r_items[hi] as Dictionary
						var hiid := String(hit.get("id", ""))
						# Only real table hosts: `IsleHome.surface_indices` carries their surface children on move / pickup.
						if not IsleRoomLayoutScript.item_is_table_host(hiid, db):
							continue
						if IsleHomeScript.is_explicitly_user_locked(hit) or home_obj.is_room_item_occupied(rid, hit):
							continue
						host_indices.append(hi)
					for hi in host_indices:
						if placed_total >= max_restock:
							break
						var hit := r_items[hi] as Dictionary
						var huid := String(hit.get("uid", ""))
						var h_fp := IsleRoomLayoutScript.get_item_footprint(String(hit.get("id", "")), db, int(hit.get("rot", 0)))
						var hx2 := int(hit.get("x2", 0))
						var hz2 := int(hit.get("z2", 0))
						var rid_c := rid
						var pins_c := remaining_pins
						var find_spot := func(cand_iid: String) -> Dictionary:
							# Tabletop-only goods, validated with their own footprint on this exact host.
							if IsleRoomLayoutScript.get_item_place_layer(cand_iid, db) != "surface":
								return {}
							var c_fp := IsleRoomLayoutScript.get_item_footprint(cand_iid, db, 0)
							for dz in range(0, maxi(1, h_fp.y - c_fp.y + 1)):
								for dx in range(0, maxi(1, h_fp.x - c_fp.x + 1)):
									var cand_x := hx2 + dx
									var cand_z := hz2 + dz
									if _spot_reserved_by_indoor_pin(pins_c, home_id, rid_c, Rect2i(cand_x, cand_z, c_fp.x, c_fp.y), db):
										continue
									if _can_place_indoor_commerce_item(home_obj, rid_c, cand_iid, cand_x, cand_z, 0, huid, db):
										return {"x2": cand_x, "z2": cand_z}
							return {}
						var picked := _pick_and_pop_surplus_candidate(homes_store, mgr_pockets, db, find_spot)
						if not bool(picked.get("ok", false)):
							continue
						var spot_d := picked.get("spot", {}) as Dictionary
						var sx2 := int(spot_d.get("x2", hx2))
						var sz2 := int(spot_d.get("z2", hz2))
						var ciid := String(picked["item_id"])
						var cvar := String(picked.get("variant", ""))
						var cmeta: Dictionary = (picked.get("meta", {}) as Dictionary).duplicate(true)
						var cprice := suggest_price(ciid, cmeta, db, tile_map, cvar)
						cmeta["sale"] = {
							"price": cprice,
							"seller_cid": manager_cid,
							"pinned": false,
							"mode": "consumable",
						}
						home_obj._furn_seq += 1
						var cuid := "rf_%04d" % home_obj._furn_seq
						r_items.append({
							"uid": cuid,
							"id": ciid,
							"x2": sx2,
							"z2": sz2,
							"rot": 0,
							"variant": cvar,
							"durability": int(picked.get("durability", 0)),
							"meta": cmeta,
						})
						rd["items"] = r_items
						home_obj.rooms[rid] = rd
						curated_free.append({
							"scope": "indoor",
							"home_id": home_id,
							"room_id": rid,
							"uid": cuid,
							"item_id": ciid,
							"price": cprice,
							"pinned": false,
						})
						placed_total += 1
			else:
				var hosts := _find_outdoor_display_hosts(tile_map, stall_pid, db)
				for h_pd in hosts:
					if placed_total >= max_restock:
						break
					var slot_info := _compute_outdoor_surface_slot(tile_map, h_pd, db, catalog, -1, remaining_pins)
					if slot_info.is_empty():
						continue
					var picked_o := _pick_and_pop_surplus_candidate(homes_store, mgr_pockets, db)
					if not bool(picked_o.get("ok", false)):
						break
					var coiid := String(picked_o["item_id"])
					var covar := String(picked_o.get("variant", ""))
					var cometa: Dictionary = (picked_o.get("meta", {}) as Dictionary).duplicate(true)
					for smk in slot_info.keys():
						cometa[smk] = slot_info[smk]
					var coprice := suggest_price(coiid, cometa, db, tile_map, covar)
					cometa["sale"] = {
						"price": coprice,
						"seller_cid": manager_cid,
						"pinned": false,
						"mode": "consumable",
					}
					var cpid := _alloc_outdoor_pid(session, tile_map)
					var centry := {
						"id": cpid,
						"kind": "furniture",
						"item_id": coiid,
						"def_id": coiid,
						"cx": int(h_pd.get("cx", 0)),
						"cz": int(h_pd.get("cz", 0)),
						"w": 1,
						"h": 1,
						"rot": int(h_pd.get("rot", 0)),
						"blocking": false,
						"variant": covar,
						"meta": cometa,
					}
					if not tile_map.add_placement(centry):
						return {"ok": false, "reason": "curate_add_placement_failed"}
					curated_free.append({
						"scope": "outdoor",
						"pid": cpid,
						"item_id": coiid,
						"price": coprice,
						"pinned": false,
					})
					placed_total += 1

		if placed_total == 0:
			if session != null and session is Object and int((session as Object).get("_tx_depth")) == 1:
				return {"ok": false, "reason": "_commerce_restock_noop"}
			return {
				"ok": true,
				"noop": true,
				"restocked_pins": [],
				"curated_free_slots": [],
				"total_placed": 0,
			}

		return {
			"ok": true,
			"restocked_pins": restocked_pins,
			"curated_free_slots": curated_free,
			"total_placed": placed_total,
		}

	var tx_res := _run_tx(session, manager_cid, "commerce_manager_restock", touched, op_fn)
	if not bool(tx_res.get("ok", false)) and String(tx_res.get("reason", "")) == "_commerce_restock_noop":
		return {
			"ok": true,
			"noop": true,
			"restocked_pins": [],
			"curated_free_slots": [],
			"total_placed": 0,
		}
	return tx_res
