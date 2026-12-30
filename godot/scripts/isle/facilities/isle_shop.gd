extends RefCounted
class_name IsleShop
## ACNH General Store T1/T2 (杂货铺 · 栗子 & 松果).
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
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")

const STAGE_TENT_COUNTER := 0 # Lizi & Songguo sell at Resident Services tent before store built
const STAGE_T1 := 1
const STAGE_T2 := 2
const T2_MIN_DAYS_OPEN: int = 30
const T2_MIN_VOLUME_BELLS: int = 200000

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
	"wetsuit_stripe",
	"medicine",
	"wrapping_paper",
	"seed_rose_red",
	"seed_tulip_yellow",
	"seed_cosmos_white",
	"sapling_hardwood",
	"sapling_cedar",
]
const T2_EXTRA_CABINET_ITEMS: Array[String] = [
	"wetsuit_leaf",
]

var stage: int = STAGE_TENT_COUNTER
var building_cell: Vector2i = Vector2i(-1, -1)
var t1_opened_day_key: int = -1
var t2_pending_day_key: int = -1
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
	t1_opened_day_key = -1
	t2_pending_day_key = -1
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


func is_renovating_on_day(cur_dk: int) -> bool:
	return t2_pending_day_key >= 0 and cur_dk >= 0 and cur_dk == t2_pending_day_key


const M7_CROP_STARTS: Array[String] = [
	"start_wheat",
	"start_tomato",
	"start_potato",
	"start_carrot",
	"start_sugarcane",
	"start_pumpkin",
]

func get_cabinet_items() -> Array[String]:
	var out := CABINET_ITEMS.duplicate()
	if stage >= STAGE_T2:
		for ex in T2_EXTRA_CABINET_ITEMS:
			if not out.has(ex):
				out.append(ex)
	return out


func get_m7_garden_cabinet(world_seed: int, day_key: int, native_flower: String = "rose", db: IsleContentDBScript = null) -> Array[String]:
	## Deterministic daily rotating 3 flower species (9 base seed packets incl. native) + all 6 crop starts (280 Bells).
	var species_all: Array[String] = ["rose", "tulip", "cosmos", "lily", "pansy", "hyacinth", "windflower", "mum"]
	var chosen: Array[String] = []
	var nf := native_flower.strip_edges().to_lower()
	if species_all.has(nf):
		chosen.append(nf)
	var rest: Array[String] = []
	for sp in species_all:
		if sp != nf:
			rest.append(sp)
	var rng := IsleRngScript.for_stream(world_seed, "shop_flora_cabinet", day_key)
	rng.shuffle(rest)
	for sp in rest:
		if chosen.size() >= 3:
			break
		chosen.append(sp)
	var out: Array[String] = []
	for sp in chosen:
		var cols: Array = ["red", "orange", "white"] if sp == "windflower" else ["red", "yellow", "white"]
		for col in cols:
			var sid := "seed_%s_%s" % [sp, String(col)]
			if (db == null or db.has_item(sid)) and not out.has(sid):
				out.append(sid)
	for st in M7_CROP_STARTS:
		if (db == null or db.has_item(st)) and not out.has(st):
			out.append(st)
	return out


func donate_build_materials(pockets: IslePocketsScript, tile_map: IsleTileMapScript, player_cell: Vector2i = Vector2i(-1, -1), cur_dk: int = -1) -> Dictionary:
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
		if not open_t1_store(tile_map, player_cell, cur_dk):
			return {"ok": false, "reason": "no_valid_store_site", "progress": build_progress.duplicate()}
		built = true

	var cons_r := pockets.consume_items(to_consume)
	if not bool(cons_r.get("ok", false)):
		if built and tile_map != null:
			tile_map.remove_placement("shop_t1")
			tile_map.landmarks.erase("shop_cell")
			stage = STAGE_TENT_COUNTER
			building_cell = Vector2i(-1, -1)
			t1_opened_day_key = -1
		return cons_r
	build_progress = sim_progress
	return {"ok": true, "built_t1": built, "donated": to_consume, "progress": build_progress.duplicate()}


func open_t1_store(tile_map: IsleTileMapScript, player_cell: Vector2i = Vector2i(-1, -1), cur_dk: int = -1) -> bool:
	if stage >= STAGE_T1 and building_cell.x >= 0:
		if t1_opened_day_key < 0 and cur_dk >= 0:
			t1_opened_day_key = cur_dk
		return true
	if tile_map == null or tile_map.write_fence:
		return false
	var offsets: Array[Vector2i] = [Vector2i(-8, 2), Vector2i(10, 2), Vector2i(-8, -5), Vector2i(10, -5), Vector2i(-10, 4), Vector2i(12, 4)]
	var spot := IsleBuildingSitesScript.find_site_4x3(tile_map, offsets, player_cell)
	if spot.x < 0:
		return false
	var placed := tile_map.add_placement({
		"id": "shop_t1",
		"kind": "shop_t1",
		"interior_site": "shop",
		"cx": spot.x,
		"cz": spot.y,
		"w": 4,
		"h": 3,
		"blocking": true,
	})
	if not placed:
		return false
	stage = STAGE_T1
	building_cell = spot
	if cur_dk >= 0:
		t1_opened_day_key = cur_dk
	tile_map.landmarks["shop_cell"] = [spot.x, spot.y]
	IsleBuildingSitesScript.clear_front_porch_foliage(tile_map, spot.x, spot.y)
	return true


func maybe_advance_t2(dk: int, visitors: Variant, tile_map: IsleTileMapScript) -> Dictionary:
	## Opus M5 §3.4 & §5 #10: MUST be called BEFORE `shop.on_day_rollover` inside 05:00 day rollover!
	## Conditions: stage == T1, dk - t1_opened_day_key >= 30, lifetime_volume_bells >= 200,000, ever_visited["tailor_fangsha"].
	## Day N meeting conditions sets `t2_pending_day_key = dk` (closed for renovation); Day N+1 swaps in-place to `shop_t2` (same 4x3 footprint!).
	if stage == STAGE_T1 and t2_pending_day_key >= 0 and dk > t2_pending_day_key:
		if tile_map != null and building_cell.x >= 0:
			if tile_map.write_fence:
				return {"upgraded_t2": false, "pending_t2": false, "reason": "map_write_fenced"}
			var old_t1 := tile_map.remove_placement("shop_t1")
			var ok_t2 := tile_map.add_placement({
				"id": "shop_t2",
				"kind": "shop_t2",
				"interior_site": "shop_t2",
				"cx": building_cell.x,
				"cz": building_cell.y,
				"w": 4,
				"h": 3,
				"blocking": true,
			})
			if not ok_t2:
				if not old_t1.is_empty():
					tile_map.add_placement(old_t1)
				return {"upgraded_t2": false, "pending_t2": false, "reason": "placement_failed"}
			tile_map.landmarks["shop_cell"] = [building_cell.x, building_cell.y]
		stage = STAGE_T2
		t2_pending_day_key = -1
		return {"upgraded_t2": true, "pending_t2": false}
	if stage == STAGE_T1 and t2_pending_day_key < 0 and t1_opened_day_key >= 0:
		var days_open := dk - t1_opened_day_key
		var ever_v: Dictionary = visitors.get("ever_visited") as Dictionary if (visitors != null and visitors.get("ever_visited") is Dictionary) else {}
		if days_open >= T2_MIN_DAYS_OPEN and lifetime_volume_bells >= T2_MIN_VOLUME_BELLS and bool(ever_v.get("tailor_fangsha", false)):
			t2_pending_day_key = dk
			return {"upgraded_t2": false, "pending_t2": true}
	return {"upgraded_t2": false, "pending_t2": false}


func on_day_rollover(db: IsleContentDBScript, wallet: IsleWalletScript, mailbox: IsleMailboxScript, world_seed: int, day_key: int) -> Dictionary:
	var summary := {"dropoff_paid": 0, "hot_item": ""}
	# 1. Pay out yesterday's 24h Drop-Off Box directly into ABD (respecting ABD cap so excess never evaporates!)
	if pending_dropoff_bells > 0 and wallet != null:
		var abd_room := maxi(0, IsleWalletScript.ABD_CAP - wallet.abd_bells)
		var payout := mini(pending_dropoff_bells, abd_room)
		if payout > 0 and wallet.add_abd_bells(payout, true):
			pending_dropoff_bells -= payout
			if mailbox != null:
				var note := "昨晚投入收购箱的物品已按八折结算，共 %s G 已自动汇入你的 ABD 账户啦！" % IsleWalletScript.format_number(payout)
				if pending_dropoff_bells > 0:
					note += "（ABD 已满，余款 %s G 暂存于收购箱待结算）" % IsleWalletScript.format_number(pending_dropoff_bells)
				mailbox.deliver_letter("栗子 & 松果", "收购箱结款通知", note, day_key)
			summary["dropoff_paid"] = payout

	# 2. Refresh daily rotating furniture display & 200% Hot Item (strictly monotonic forward day_key — rollback-proof!)
	if day_key > stock_day_key and db != null:
		stock_day_key = day_key
		var rng := IsleRngScript.for_stream(world_seed, "shop_stock", day_key)
		var pool: Array[String] = []
		for k in db.items.keys():
			var d: Dictionary = db.items[k] as Dictionary
			var tags_k: Array = d.get("tags", []) as Array
			if String(d.get("category", "")) == "furniture" and int(d.get("buy_price", 0)) > 0 and not tags_k.has("visitor_rug") and not tags_k.has("mystery_decor"):
				pool.append(String(k))
		pool.sort()
		rng.shuffle(pool)
		daily_limited.clear()
		if stage >= STAGE_T2:
			# M5 T2 Expanded Shelf: 3 Large Limited (limit=1) + 2 Small Unlimited (limit=-1)!
			var large_n := mini(3, pool.size())
			for i in range(large_n):
				var iid := pool[i]
				daily_limited.append({
					"id": iid,
					"price": maxi(1, int(db.get_item(iid).get("buy_price", 1500))),
					"sold": false,
					"size": "large",
					"limit": 1,
				})
			for j in range(large_n, mini(large_n + 2, pool.size())):
				var iid_s := pool[j]
				daily_limited.append({
					"id": iid_s,
					"price": maxi(1, int(db.get_item(iid_s).get("buy_price", 1200))),
					"sold": false,
					"size": "small",
					"limit": -1,
				})
		else:
			for i in range(mini(3, pool.size())):
				var iid := pool[i]
				daily_limited.append({
					"id": iid,
					"price": maxi(1, int(db.get_item(iid).get("buy_price", 1500))),
					"sold": false,
					"size": "large",
					"limit": 1,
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


func buy_limited(idx: int, pockets: IslePocketsScript, wallet: IsleWalletScript, db: IsleContentDBScript, nook_stop: Variant = null, nook_miles: IsleNookMilesScript = null, cur_hour: int = -1, cur_dk: int = -1) -> Dictionary:
	if is_renovating_on_day(cur_dk):
		return {"ok": false, "reason": "store_renovating"}
	if cur_hour >= 0 and stage >= STAGE_T1 and not is_store_open_now(cur_hour):
		return {"ok": false, "reason": "store_closed"}
	if idx < 0 or idx >= daily_limited.size():
		return {"ok": false, "reason": "invalid_slot"}
	var entry := daily_limited[idx]
	var lim := int(entry.get("limit", 1))
	if lim > 0 and bool(entry.get("sold", false)):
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
	if lim > 0:
		entry["sold"] = true
		daily_limited[idx] = entry
	lifetime_volume_bells += price
	if nook_stop != null and nook_stop.has_method("record_catalog_item"):
		nook_stop.call("record_catalog_item", iid)
	if nook_miles != null:
		nook_miles.record_stat("bells_spent", price)
	return {"ok": true, "item_id": iid, "price": price}


func buy_cabinet(item_id: String, qty: int, pockets: IslePocketsScript, wallet: IsleWalletScript, db: IsleContentDBScript, nook_stop: Variant = null, nook_miles: IsleNookMilesScript = null, cur_hour: int = -1, cur_dk: int = -1, extra_allowed: Array = [], world_seed: int = -1, native_flower: String = "rose") -> Dictionary:
	if is_renovating_on_day(cur_dk):
		return {"ok": false, "reason": "store_renovating"}
	if cur_hour >= 0 and stage >= STAGE_T1 and not is_store_open_now(cur_hour):
		return {"ok": false, "reason": "store_closed"}
	var m7_active := world_seed >= 0 and cur_dk >= 0
	var allowed := false
	if m7_active and item_id.begins_with("seed_"):
		allowed = extra_allowed.has(item_id) or get_m7_garden_cabinet(world_seed, cur_dk, native_flower, db).has(item_id)
	else:
		allowed = get_cabinet_items().has(item_id) or extra_allowed.has(item_id) or M7_CROP_STARTS.has(item_id)
		if not allowed and m7_active:
			allowed = get_m7_garden_cabinet(world_seed, cur_dk, native_flower, db).has(item_id)
	if not allowed or qty < 1 or qty > 5:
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
	if IslePocketsScript.is_harbor_gift_slot(sd):
		return 0
	var iid := String(sd.get("id", ""))
	if db.item_has_tag(iid, "unsellable") or db.item_has_tag(iid, "ugc") or db.get_item_category(iid) == "bells_bag":
		return 0
	if iid == "dish_custom" or String(sd.get("variant", "")).begins_with("pc1|"):
		var proc_cook = load("res://scripts/isle/activities/isle_procedural_cooking.gd")
		if proc_cook != null:
			return maxi(0, int(proc_cook.quote_procedural_unit_sell(sd, db, native_fruit)))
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


func quote_slot_sell(sd: Dictionary, db: IsleContentDBScript, native_fruit: String, use_dropoff: bool = false, town_hall: Variant = null) -> int:
	## Opus Invariant #4 pure integer Bell Boom math:
	##   base -> hot item x2 -> Bell Boom unit*6/5 (floor) -> *qty -> dropoff gross*4/5 (floor). UGC sells for 0.
	var unit := quote_single_unit_sell(sd, db, native_fruit)
	if unit <= 0:
		return 0
	var iid := String(sd.get("id", ""))
	if iid == hot_item_id:
		unit *= 2
	var th: Variant = town_hall if town_hall != null else town_hall_ref
	if th != null and th.has_method("apply_sell_unit_price"):
		unit = int(th.call("apply_sell_unit_price", unit))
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
	town_hall: Variant = null,
	cur_dk: int = -1
) -> Dictionary:
	if pockets == null or wallet == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var th: Variant = town_hall if town_hall != null else town_hall_ref
	if not use_dropoff and is_renovating_on_day(cur_dk):
		return {"ok": false, "reason": "store_renovating"}
	if cur_hour >= 0 and stage >= STAGE_T1 and not use_dropoff and not is_store_open(cur_hour, th):
		return {"ok": false, "reason": "store_closed"}
	var seen: Dictionary = {}
	var valid_slots: Array[int] = []
	var total_payout := 0
	var sold_count := 0
	for sv in slot_indices:
		if not (sv is int):
			continue
		var idx := int(sv)
		if idx < 0 or seen.has(idx):
			continue
		seen[idx] = true
		var sd := pockets.get_slot(idx)
		if sd.is_empty():
			continue
		var val := quote_slot_sell(sd, db, native_fruit, use_dropoff, th)
		if val > 0:
			if val > IsleWalletScript.ABD_CAP - total_payout:
				return {"ok": false, "reason": "payout_overflow"}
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

	lifetime_volume_bells = mini(IsleWalletScript.ABD_CAP, lifetime_volume_bells + total_payout)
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
		nook_miles.record_stat("bells_earned", total_payout)
	return {
		"ok": true,
		"payout": total_payout,
		"to_pocket": to_pocket,
		"to_abd": to_abd,
		"sold_count": sold_count,
		"dropoff": use_dropoff,
	}


func _can_place_4x3(tile_map: IsleTileMapScript, cx: int, cz: int, player_cell: Vector2i = Vector2i(-1, -1)) -> bool:
	return IsleBuildingSitesScript.can_place_4x3(tile_map, cx, cz, player_cell)


func _clear_front_porch_foliage(tile_map: IsleTileMapScript, cx: int, cz: int) -> void:
	IsleBuildingSitesScript.clear_front_porch_foliage(tile_map, cx, cz)


func to_dict() -> Dictionary:
	return {
		"_v": 2,
		"stage": stage,
		"building_cell": [building_cell.x, building_cell.y],
		"t1_opened_day_key": t1_opened_day_key,
		"t2_pending_day_key": t2_pending_day_key,
		"build_progress": build_progress.duplicate(true),
		"stock_day_key": stock_day_key,
		"daily_limited": daily_limited.duplicate(true),
		"hot_item_id": hot_item_id,
		"pending_dropoff_bells": pending_dropoff_bells,
		"lifetime_volume_bells": lifetime_volume_bells,
	}


static func _is_strict_int_val(raw: Variant) -> bool:
	if raw is int:
		return true
	if raw is float:
		var fv := float(raw)
		return (not is_nan(fv)) and (not is_inf(fv)) and absf(fv) <= 9007199254740991.0 and fv == floor(fv)
	return false


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_tag: String) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if _is_strict_int_val(raw):
		return int(raw)
	_import_corrupt_reasons.append(err_tag)
	return default_val


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	var raw_st := _read_strict_int(d, "stage", 0, "invalid_shop_stage_type")
	if raw_st < 0 or raw_st > 2:
		_import_corrupt_reasons.append("invalid_shop_stage")
	stage = clampi(raw_st, 0, 2)
	if d.has("building_cell"):
		var bc_v: Variant = d.get("building_cell")
		if bc_v is Array and (bc_v as Array).size() >= 2 and _is_strict_int_val((bc_v as Array)[0]) and _is_strict_int_val((bc_v as Array)[1]):
			var bc := bc_v as Array
			building_cell = Vector2i(int(bc[0]), int(bc[1]))
		else:
			_import_corrupt_reasons.append("invalid_building_cell_type")
	t1_opened_day_key = _read_strict_int(d, "t1_opened_day_key", -1, "invalid_t1_opened_day_key")
	t2_pending_day_key = _read_strict_int(d, "t2_pending_day_key", -1, "invalid_t2_pending_day_key")
	if d.has("build_progress"):
		var bp_v: Variant = d.get("build_progress")
		if bp_v is Dictionary:
			var bp := bp_v as Dictionary
			for k in BUILD_REQUIREMENTS.keys():
				var rv := _read_strict_int(bp, String(k), 0, "invalid_build_progress_type")
				if rv < 0:
					_import_corrupt_reasons.append("negative_build_progress")
				build_progress[k] = clampi(rv, 0, int(BUILD_REQUIREMENTS[k]))
		else:
			_import_corrupt_reasons.append("invalid_build_progress_type")
	stock_day_key = _read_strict_int(d, "stock_day_key", -1, "invalid_stock_day_key")
	if d.has("daily_limited"):
		var dl_v: Variant = d.get("daily_limited")
		if dl_v is Array:
			for dl in (dl_v as Array):
				if dl is Dictionary:
					var dld := (dl as Dictionary).duplicate(true)
					var pr := _read_strict_int(dld, "price", 0, "invalid_daily_limited_entry")
					if pr <= 0 or String(dld.get("id", "")).is_empty():
						_import_corrupt_reasons.append("invalid_daily_limited_entry")
					daily_limited.append(dld)
				else:
					_import_corrupt_reasons.append("invalid_daily_limited_entry")
		else:
			_import_corrupt_reasons.append("invalid_daily_limited_type")
	hot_item_id = String(d.get("hot_item_id", ""))
	var raw_drop := _read_strict_int(d, "pending_dropoff_bells", 0, "invalid_pending_dropoff_bells")
	var raw_vol := _read_strict_int(d, "lifetime_volume_bells", 0, "invalid_lifetime_volume_bells")
	if raw_drop < 0 or raw_vol < 0:
		_import_corrupt_reasons.append("negative_shop_bells")
	pending_dropoff_bells = maxi(0, raw_drop)
	lifetime_volume_bells = maxi(0, raw_vol)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_corrupt_reasons.duplicate()
	if stage < 0 or stage > 2:
		errs.append("invalid_shop_stage")
	if stage >= STAGE_T1:
		if building_cell.x < 0 or building_cell.y < 0:
			errs.append("shop_t1_missing_building_cell")
		elif building_cell.x > IsleTileMapScript.WIDTH - 4 or building_cell.y > IsleTileMapScript.HEIGHT - 3:
			errs.append("shop_t1_oob_building_cell")
	if pending_dropoff_bells < 0 or lifetime_volume_bells < 0:
		errs.append("negative_shop_bells")
	for dl in daily_limited:
		if int(dl.get("price", 0)) <= 0 or String(dl.get("id", "")).is_empty():
			errs.append("invalid_daily_limited_entry")
	return errs
