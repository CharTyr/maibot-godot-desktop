extends RefCounted
class_name IsleShop
## ACNH General Store T1/T2 (晴风杂货铺 · 栗子 & 松果).
## Features:
##   - Construction supply drive (30 wood / 30 softwood / 30 hardwood / 30 iron nuggets from pockets) -> T1 building!
##   - Atomic site search (rejects player cell & plaza entrance blockage; rolls back cleanly if no site!)
##   - Operating hours 08:00-22:00 enforced at transaction layer + 24h Drop-Off Box (80% paid to ABD next 05:00!)
##   - Daily rotating featured furniture (each limited 1/day) + unlimited cabinet stock
##   - Daily 200% Hot Item (craftable DIY item!)
##   - Zero Bell overflow loss via wallet.credit_bells() (overflows cleanly to ABD!).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const STAGE_TENT_COUNTER := 0 # Lizi & Songguo sell at Resident Services tent before store built
const STAGE_T1 := 1
const STAGE_T2 := 2

const BUILD_REQUIREMENTS := {
	"wood_normal": 30,
	"wood_soft": 30,
	"wood_hard": 30,
	"iron_nugget": 30,
}

const CABINET_ITEMS: Array[String] = [
	"tool_flimsy_rod",
	"tool_flimsy_net",
	"tool_flimsy_axe",
	"tool_flimsy_shovel",
	"tool_flimsy_watering_can",
	"tool_slingshot",
	"customization_kit",
	"medicine",
	"wrapping_paper",
	"seed_rose_red",
	"seed_tulip_yellow",
	"seed_cosmos_white",
	"sapling_hardwood",
	"sapling_cedar",
]

var stage: int = STAGE_TENT_COUNTER
var building_cell: Vector2i = Vector2i(-1, -1)
var build_progress: Dictionary = {"wood_normal": 0, "wood_soft": 0, "wood_hard": 0, "iron_nugget": 0}
var stock_day_key: int = -1
var daily_limited: Array[Dictionary] = [] # [{id, price, sold}]
var hot_item_id: String = ""
var pending_dropoff_bells: int = 0
var lifetime_volume_bells: int = 0 # Tracks combined buy+sell volume for T2 upgrade (200,000 Bells in M5!)
var town_hall_ref: Variant = null # Live IsleTownHall ref for Early Bird / Night Owl / Bell Boom!
var _import_corrupt_reasons: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	stage = STAGE_TENT_COUNTER
	building_cell = Vector2i(-1, -1)
	build_progress = {"wood_normal": 0, "wood_soft": 0, "wood_hard": 0, "iron_nugget": 0}
	stock_day_key = -1
	daily_limited.clear()
	hot_item_id = ""
	pending_dropoff_bells = 0
	lifetime_volume_bells = 0
	_import_corrupt_reasons.clear()


static func is_store_open(hour: int, town_hall: Variant = null) -> bool:
	if town_hall != null and town_hall.has_method("get_shop_hours"):
		var hrs: Vector2i = town_hall.call("get_shop_hours") as Vector2i
		return hour >= hrs.x and hour < hrs.y
	return hour >= 8 and hour < 22


func is_store_open_now(hour: int) -> bool:
	return is_store_open(hour, town_hall_ref)


func effective_buy_price(base_price: int) -> int:
	if base_price <= 0:
		return 0
	if town_hall_ref != null and town_hall_ref.has_method("apply_buy_price"):
		return int(town_hall_ref.call("apply_buy_price", base_price))
	return base_price


func get_remaining_build_requirements() -> Dictionary:
	var rem: Dictionary = {}
	for k in BUILD_REQUIREMENTS.keys():
		rem[k] = maxi(0, int(BUILD_REQUIREMENTS[k]) - int(build_progress.get(k, 0)))
	return rem


func donate_build_materials(pockets: IslePocketsScript, tile_map: IsleTileMapScript, player_cell: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	if stage >= STAGE_T1:
		return {"ok": false, "reason": "already_built"}
	if pockets == null:
		return {"ok": false, "reason": "no_pockets"}
	var to_consume: Dictionary = {}
	var sim_progress := build_progress.duplicate()
	var donated_any := false
	for k in BUILD_REQUIREMENTS.keys():
		var need := int(BUILD_REQUIREMENTS[k]) - int(sim_progress.get(k, 0))
		if need <= 0:
			continue
		var have := pockets.count_item(String(k))
		var take := mini(need, have)
		if take > 0:
			to_consume[String(k)] = take
			sim_progress[k] = int(sim_progress.get(k, 0)) + take
			donated_any = true
	if not donated_any:
		return {"ok": false, "reason": "no_matching_materials", "progress": build_progress.duplicate()}

	var all_done := true
	for k in BUILD_REQUIREMENTS.keys():
		if int(sim_progress.get(k, 0)) < int(BUILD_REQUIREMENTS[k]):
			all_done = false
			break

	# If final donation completes the drive, validate & place T1 building BEFORE consuming materials!
	var built := false
	if all_done:
		if not open_t1_store(tile_map, player_cell):
			return {"ok": false, "reason": "no_valid_store_site", "progress": build_progress.duplicate()}
		built = true

	pockets.consume_items(to_consume)
	build_progress = sim_progress
	return {"ok": true, "built_t1": built, "donated": to_consume, "progress": build_progress.duplicate()}


func open_t1_store(tile_map: IsleTileMapScript, player_cell: Vector2i = Vector2i(-1, -1)) -> bool:
	if stage >= STAGE_T1 and building_cell.x >= 0:
		return true
	if tile_map == null:
		return false
	var po := tile_map.get_plaza_origin()
	var offsets := [Vector2i(-8, 2), Vector2i(10, 2), Vector2i(-8, -5), Vector2i(10, -5), Vector2i(-10, 4), Vector2i(12, 4)]
	for off: Vector2i in offsets:
		var cx: int = po.x + off.x
		var cz: int = po.y + off.y
		if _can_place_4x3(tile_map, cx, cz, player_cell):
			var placed := tile_map.add_placement({
				"id": "shop_t1",
				"kind": "shop_t1",
				"interior_site": "shop",
				"cx": cx,
				"cz": cz,
				"w": 4,
				"h": 3,
				"blocking": true,
			})
			if placed:
				stage = STAGE_T1
				building_cell = Vector2i(cx, cz)
				tile_map.landmarks["shop_cell"] = [cx, cz]
				_clear_front_porch_foliage(tile_map, cx, cz)
				return true
	# Fallback scan on Tier-1 grass
	for cz in range(28, IsleTileMapScript.HEIGHT - 22):
		for cx in range(16, IsleTileMapScript.WIDTH - 20):
			if _can_place_4x3(tile_map, cx, cz, player_cell):
				var placed := tile_map.add_placement({
					"id": "shop_t1",
					"kind": "shop_t1",
					"interior_site": "shop",
					"cx": cx,
					"cz": cz,
					"w": 4,
					"h": 3,
					"blocking": true,
				})
				if placed:
					stage = STAGE_T1
					building_cell = Vector2i(cx, cz)
					tile_map.landmarks["shop_cell"] = [cx, cz]
					_clear_front_porch_foliage(tile_map, cx, cz)
					return true
	# NEVER set stage = STAGE_T1 if placement failed!
	return false


func on_day_rollover(db: IsleContentDBScript, wallet: IsleWalletScript, mailbox: IsleMailboxScript, world_seed: int, day_key: int) -> Dictionary:
	var summary := {"dropoff_paid": 0, "hot_item": ""}
	# 1. Pay out yesterday's 24h Drop-Off Box directly into ABD (respecting ABD cap so excess never evaporates!)
	if pending_dropoff_bells > 0 and wallet != null:
		var abd_room := maxi(0, IsleWalletScript.ABD_CAP - wallet.abd_bells)
		var payout := mini(pending_dropoff_bells, abd_room)
		if payout > 0 and wallet.add_abd_bells(payout, true):
			pending_dropoff_bells -= payout
			if mailbox != null:
				var note := "昨晚投入收购箱的物品已按八折结算，共 %s 铃钱已自动汇入你的 ABD 账户啦！" % IsleWalletScript.format_number(payout)
				if pending_dropoff_bells > 0:
					note += "（ABD 已满，余款 %s 铃钱暂存于收购箱待结算）" % IsleWalletScript.format_number(pending_dropoff_bells)
				mailbox.deliver_letter("栗子 & 松果", "收购箱结款通知", note, day_key)
			summary["dropoff_paid"] = payout

	# 2. Refresh daily rotating furniture display & 200% Hot Item (strictly monotonic forward day_key — rollback-proof!)
	if day_key > stock_day_key and db != null:
		stock_day_key = day_key
		var rng := IsleRngScript.for_stream(world_seed, "shop_stock", day_key)
		var pool: Array[String] = []
		for k in db.items.keys():
			var d: Dictionary = db.items[k] as Dictionary
			if String(d.get("category", "")) == "furniture" and int(d.get("buy_price", 0)) > 0:
				pool.append(String(k))
		pool.sort()
		rng.shuffle(pool)
		var slots_n := 4 if stage >= STAGE_T2 else 3
		daily_limited.clear()
		for i in range(mini(slots_n, pool.size())):
			var iid := pool[i]
			daily_limited.append({
				"id": iid,
				"price": maxi(1, int(db.get_item(iid).get("buy_price", 1500))),
				"sold": false,
			})
		# Pick Hot Item from craftable furniture/misc DIY recipes
		var diy_pool: Array[String] = []
		for r in db.recipes:
			var rd := r as Dictionary
			var out_id := String(rd.get("output", ""))
			if String(rd.get("category", "")) in ["housewares", "misc"] and db.get_sell_price(out_id) > 0:
				diy_pool.append(out_id)
		diy_pool.sort()
		if not diy_pool.is_empty():
			hot_item_id = diy_pool[rng.randi_range(0, diy_pool.size() - 1)]
		summary["hot_item"] = hot_item_id
	return summary


func buy_limited(idx: int, pockets: IslePocketsScript, wallet: IsleWalletScript, db: IsleContentDBScript, nook_stop: Variant = null, nook_miles: IsleNookMilesScript = null, cur_hour: int = -1) -> Dictionary:
	if cur_hour >= 0 and stage >= STAGE_T1 and not is_store_open_now(cur_hour):
		return {"ok": false, "reason": "store_closed"}
	if idx < 0 or idx >= daily_limited.size():
		return {"ok": false, "reason": "invalid_slot"}
	var entry := daily_limited[idx]
	if bool(entry.get("sold", false)):
		return {"ok": false, "reason": "sold_out"}
	var iid := String(entry.get("id", ""))
	if db == null or not db.has_item(iid):
		return {"ok": false, "reason": "invalid_item"}
	var price := effective_buy_price(int(entry.get("price", 0)))
	if price <= 0:
		return {"ok": false, "reason": "invalid_price"}
	if wallet == null or wallet.pocket_bells < price:
		return {"ok": false, "reason": "insufficient_bells"}
	if pockets == null or not pockets.can_add(iid, 1):
		return {"ok": false, "reason": "pocket_full"}
	if not wallet.spend_pocket_bells(price):
		return {"ok": false, "reason": "payment_failed"}
	pockets.add_item(iid, 1)
	entry["sold"] = true
	daily_limited[idx] = entry
	lifetime_volume_bells += price
	if nook_stop != null and nook_stop.has_method("record_catalog_item"):
		nook_stop.call("record_catalog_item", iid)
	if nook_miles != null:
		nook_miles.record_stat("bells_spent", price)
	return {"ok": true, "item_id": iid, "price": price}


func buy_cabinet(item_id: String, qty: int, pockets: IslePocketsScript, wallet: IsleWalletScript, db: IsleContentDBScript, nook_stop: Variant = null, nook_miles: IsleNookMilesScript = null, cur_hour: int = -1) -> Dictionary:
	if cur_hour >= 0 and stage >= STAGE_T1 and not is_store_open_now(cur_hour):
		return {"ok": false, "reason": "store_closed"}
	if not CABINET_ITEMS.has(item_id) or qty < 1 or qty > 5:
		return {"ok": false, "reason": "invalid_item"}
	var base_unit := int(db.get_item(item_id).get("buy_price", 0)) if db != null else 0
	var unit_p := effective_buy_price(base_unit)
	if unit_p <= 0:
		return {"ok": false, "reason": "not_for_sale"}
	var total_p := unit_p * qty
	if wallet == null or wallet.pocket_bells < total_p:
		return {"ok": false, "reason": "insufficient_bells"}
	if pockets == null or not pockets.can_add(item_id, qty):
		return {"ok": false, "reason": "pocket_full"}
	if not wallet.spend_pocket_bells(total_p):
		return {"ok": false, "reason": "payment_failed"}
	pockets.add_item(item_id, qty)
	lifetime_volume_bells += total_p
	if nook_stop != null and nook_stop.has_method("record_catalog_item"):
		nook_stop.call("record_catalog_item", item_id)
	if nook_miles != null:
		nook_miles.record_stat("bells_spent", total_p)
	return {"ok": true, "item_id": item_id, "qty": qty, "price": total_p}


static func quote_single_unit_sell(sd: Dictionary, db: IsleContentDBScript, native_fruit: String) -> int:
	if sd.is_empty() or db == null:
		return 0
	var iid := String(sd.get("id", ""))
	if iid == "turnip" or db.item_has_tag(iid, "unsellable") or db.item_has_tag(iid, "ugc") or db.get_item_category(iid) == "bells_bag":
		return 0
	var unit := db.get_sell_price(iid, native_fruit)
	if iid.begins_with("fish_") and unit > 0:
		var fdef := db.get_fish(iid)
		var m_v: Variant = sd.get("meta", {})
		if not fdef.is_empty() and m_v is Dictionary and (m_v as Dictionary).has("length_mm"):
			var md := m_v as Dictionary
			var min_mm := maxi(10, int(roundf(float(fdef.get("cm_min", 15.0)) * 10.0)))
			var max_mm := maxi(min_mm + 20, int(roundf(float(fdef.get("cm_max", 35.0)) * 10.0)))
			var common_mm := clampi(int(roundf(lerpf(float(min_mm), float(max_mm), 0.42))), min_mm, max_mm)
			var lmm := clampi(int(md.get("length_mm", common_mm)), min_mm, max_mm)
			var s_ratio := clampf(float(lmm - common_mm) / maxf(1.0, float(max_mm - common_mm)), 0.0, 1.0) if lmm >= common_mm else -clampf(float(common_mm - lmm) / maxf(1.0, float(common_mm - min_mm)), 0.0, 1.0)
			var size_m := 1.0 + (s_ratio * 0.16 if s_ratio >= 0.0 else s_ratio * 0.10)
			var pv := String(md.get("pattern_variant", String(sd.get("variant", "normal")))).to_lower()
			var var_m := 1.45 if pv == "gold" else (1.35 if pv in ["albino", "melanistic"] else (1.30 if pv == "spotted" else 1.0))
			unit = maxi(1, int(roundf(float(unit) * size_m * var_m)))
	return maxi(0, unit)


func quote_slot_sell(sd: Dictionary, db: IsleContentDBScript, native_fruit: String, use_dropoff: bool = false) -> int:
	## Opus Invariant #4 pure integer Bell Boom math:
	##   base -> hot item x2 -> Bell Boom unit*6/5 (floor) -> *qty -> dropoff gross*4/5 (floor). UGC sells for 0.
	var unit := quote_single_unit_sell(sd, db, native_fruit)
	if unit <= 0:
		return 0
	var iid := String(sd.get("id", ""))
	if iid == hot_item_id:
		unit *= 2
	if town_hall_ref != null and town_hall_ref.has_method("apply_sell_unit_price"):
		unit = int(town_hall_ref.call("apply_sell_unit_price", unit))
	var gross := unit * maxi(1, int(sd.get("qty", 1)))
	if use_dropoff:
		return int((gross * 4) / 5)
	return gross


func sell_slots(
	slot_indices: Array,
	pockets: IslePocketsScript,
	wallet: IsleWalletScript,
	db: IsleContentDBScript,
	native_fruit: String,
	use_dropoff: bool = false,
	nook_miles: IsleNookMilesScript = null,
	cur_hour: int = -1,
	town_hall: Variant = null
) -> Dictionary:
	if pockets == null or wallet == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	if cur_hour >= 0 and stage >= STAGE_T1 and not use_dropoff and not is_store_open(cur_hour, town_hall):
		return {"ok": false, "reason": "store_closed"}
	var seen: Dictionary = {}
	var valid_slots: Array[int] = []
	var total_payout := 0
	var sold_count := 0
	for sv in slot_indices:
		var idx := int(sv)
		if seen.has(idx):
			continue
		seen[idx] = true
		var sd := pockets.get_slot(idx)
		var val := quote_slot_sell(sd, db, native_fruit, use_dropoff)
		if val > 0:
			valid_slots.append(idx)
			total_payout += val
			sold_count += maxi(1, int(sd.get("qty", 1)))
	if valid_slots.is_empty():
		return {"ok": false, "reason": "nothing_sellable"}

	# Pre-check full payout capacity BEFORE deleting ANY item from pockets!
	if use_dropoff:
		if pending_dropoff_bells > IsleWalletScript.ABD_CAP - total_payout:
			return {"ok": false, "reason": "dropoff_cap_exceeded"}
	else:
		if not wallet.can_credit_bells(total_payout):
			return {"ok": false, "reason": "wallet_and_abd_full"}

	for idx in valid_slots:
		var sd := pockets.get_slot(idx)
		pockets.remove_slot(idx, maxi(1, int(sd.get("qty", 1))))

	lifetime_volume_bells += total_payout
	var to_pocket := 0
	var to_abd := 0
	if use_dropoff:
		pending_dropoff_bells += total_payout
	else:
		var cr := wallet.credit_bells(total_payout, true)
		to_pocket = int(cr.get("to_pocket", 0))
		to_abd = int(cr.get("to_abd", 0))
	if nook_miles != null:
		nook_miles.record_stat("bells_earned_sales", total_payout)
	return {
		"ok": true,
		"payout": total_payout,
		"to_pocket": to_pocket,
		"to_abd": to_abd,
		"sold_count": sold_count,
		"dropoff": use_dropoff,
	}


func _can_place_4x3(tile_map: IsleTileMapScript, cx: int, cz: int, player_cell: Vector2i = Vector2i(-1, -1)) -> bool:
	if cx < 10 or cz < 10 or cx + 4 >= IsleTileMapScript.WIDTH - 10 or cz + 4 >= IsleTileMapScript.HEIGHT - 10:
		return false
	# Never build on top of the player or block the plaza front apron
	var po := tile_map.get_plaza_origin()
	var plaza_apron := Rect2i(po.x - 1, po.y - 1, 10, 8)
	if plaza_apron.intersects(Rect2i(cx, cz, 4, 4)):
		return false
	if player_cell.x >= cx and player_cell.x < cx + 4 and player_cell.y >= cz and player_cell.y < cz + 4:
		return false
	# Keep a clean perimeter + 4-tile south yard around ALL existing buildings/tents so storefronts never jam behind tents!
	var site_pad := Rect2i(cx - 2, cz - 2, 8, 9)
	for pv in tile_map.placements.values():
		var pd := pv as Dictionary
		var pk := String(pd.get("kind", ""))
		if pk in ["player_tent", "player_house", "villager_tent", "villager_house", "museum_tent", "museum_building", "shop_t1"]:
			var br := Rect2i(int(pd.get("cx", 0)), int(pd.get("cz", 0)), maxi(1, int(pd.get("w", 1))), maxi(1, int(pd.get("h", 1))))
			if site_pad.intersects(br):
				return false
	var el: int = tile_map.get_height(cx, cz)
	for dz in range(3):
		for dx in range(4):
			if tile_map.get_ground(cx + dx, cz + dz) != IsleTileMapScript.Ground.GRASS:
				return false
			if tile_map.get_height(cx + dx, cz + dz) != el:
				return false
			if tile_map.get_path(cx + dx, cz + dz) != IsleTileMapScript.PathKind.NONE:
				return false
			if not tile_map.get_any_placement_at(cx + dx, cz + dz).is_empty():
				return false
	# Ensure a spacious 2-tile walkable front lawn south of the storefront
	for dz in [3, 4]:
		for dx in [0, 1, 2, 3]:
			if not tile_map.get_walkable_land(cx + dx, cz + dz):
				return false
			if tile_map.get_height(cx + dx, cz + dz) != el:
				return false
	return true


func _clear_front_porch_foliage(tile_map: IsleTileMapScript, cx: int, cz: int) -> void:
	var to_rm: Array[String] = []
	for dz in [3, 4]:
		for dx in range(-1, 5):
			var p := tile_map.get_any_placement_at(cx + dx, cz + dz)
			var pk := String(p.get("kind", ""))
			if pk in ["tree", "cedar", "weed"]:
				var pid := String(p.get("id", ""))
				if not pid.is_empty() and not to_rm.has(pid):
					to_rm.append(pid)
	for pid in to_rm:
		tile_map.remove_placement(pid)


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"stage": stage,
		"building_cell": [building_cell.x, building_cell.y],
		"build_progress": build_progress.duplicate(true),
		"stock_day_key": stock_day_key,
		"daily_limited": daily_limited.duplicate(true),
		"hot_item_id": hot_item_id,
		"pending_dropoff_bells": pending_dropoff_bells,
		"lifetime_volume_bells": lifetime_volume_bells,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	var raw_st := int(d.get("stage", 0))
	if raw_st < 0 or raw_st > 2:
		_import_corrupt_reasons.append("invalid_shop_stage")
	stage = clampi(raw_st, 0, 2)
	var bc := d.get("building_cell", [-1, -1]) as Array
	if bc.size() >= 2:
		building_cell = Vector2i(int(bc[0]), int(bc[1]))
	var bp := d.get("build_progress", {}) as Dictionary
	for k in BUILD_REQUIREMENTS.keys():
		var rv := int(bp.get(k, 0))
		if rv < 0:
			_import_corrupt_reasons.append("negative_build_progress")
		build_progress[k] = clampi(rv, 0, int(BUILD_REQUIREMENTS[k]))
	stock_day_key = int(d.get("stock_day_key", -1))
	for dl in (d.get("daily_limited", []) as Array):
		if dl is Dictionary:
			var dld := (dl as Dictionary).duplicate(true)
			var pr := int(dld.get("price", 0))
			if pr <= 0 or String(dld.get("id", "")).is_empty():
				_import_corrupt_reasons.append("invalid_daily_limited_entry")
			daily_limited.append(dld)
	hot_item_id = String(d.get("hot_item_id", ""))
	var raw_drop := int(d.get("pending_dropoff_bells", 0))
	var raw_vol := int(d.get("lifetime_volume_bells", 0))
	if raw_drop < 0 or raw_vol < 0:
		_import_corrupt_reasons.append("negative_shop_bells")
	pending_dropoff_bells = maxi(0, raw_drop)
	lifetime_volume_bells = maxi(0, raw_vol)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_corrupt_reasons.duplicate()
	if stage < 0 or stage > 2:
		errs.append("invalid_shop_stage")
	if stage >= STAGE_T1 and (building_cell.x < 0 or building_cell.y < 0):
		errs.append("shop_t1_missing_building_cell")
	if pending_dropoff_bells < 0 or lifetime_volume_bells < 0:
		errs.append("negative_shop_bells")
	for dl in daily_limited:
		if int(dl.get("price", 0)) <= 0 or String(dl.get("id", "")).is_empty():
			errs.append("invalid_daily_limited_entry")
	return errs
