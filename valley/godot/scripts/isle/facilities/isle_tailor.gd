extends RefCounted
class_name IsleTailor
## 云锦衣坊 (Tailor Shop · 纺纱 & 织锦) Progression, Fitting Room & Weaver Bond (Opus M5 §1.3 & §3.4).
## Progression:
##   STAGE_NONE(0) -> STAGE_STALL(1, visits plaza once Shop T1 built)
##   -> spending >= 5,000 Bells across >= 2 distinct purchase visits -> next visit issues `tailor_kit` via MAILBOX!
##   -> STAGE_KIT_ISSUED(2) -> player places kit -> STAGE_SITE(3, `tailor_site` 4x3)
##   -> next 05:00 rollover -> STAGE_OPEN(4, `tailor_shop` 4x3, hours 09:00-21:00 w/ ordinance offset).
## Fitting Room strictly forbids entering while wearing a wetsuit (`wetsuit_forbidden`)!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")

const STAGE_NONE: int = 0
const STAGE_STALL: int = 1
const STAGE_KIT_ISSUED: int = 2
const STAGE_SITE: int = 3
const STAGE_OPEN: int = 4

const KIT_MIN_SPEND_BELLS: int = 5000
const KIT_MIN_PURCHASE_VISITS: int = 2
const WEAVER_UNLOCK_DAYS: int = 10

var stage: int = STAGE_NONE
var stall_spent_bells: int = 0
var stall_purchase_visits: int = 0
var last_counted_visit_id: String = ""
var site_cell: Vector2i = Vector2i(-1, -1)
var site_dk: int = -1
var stock_day_key: int = -1
var stock: Array[Dictionary] = [] # [{id, slot, dye, price, name}]
var weaver_talk_count: int = 0
var weaver_last_talk_dk: int = -1
var fabric_unlocked: bool = false


func reset_fresh() -> void:
	stage = STAGE_NONE
	stall_spent_bells = 0
	stall_purchase_visits = 0
	last_counted_visit_id = ""
	site_cell = Vector2i(-1, -1)
	site_dk = -1
	stock_day_key = -1
	stock.clear()
	weaver_talk_count = 0
	weaver_last_talk_dk = -1
	fabric_unlocked = false


static func get_open_hours(town_hall: Variant = null) -> Vector2i:
	var open_h := 9
	var close_h := 21
	if town_hall != null and town_hall.has_method("get_shop_hours"):
		var sh: Vector2i = town_hall.call("get_shop_hours") as Vector2i
		# Early Bird opens 1h earlier (08:00); Night Owl stays open 1h later (22:00)
		if sh.x <= 7:
			open_h = 8
		if sh.y >= 23:
			close_h = 22
	return Vector2i(open_h, close_h)


static func is_open_at_hour(hour: int, town_hall: Variant = null) -> bool:
	var hrs := get_open_hours(town_hall)
	return hour >= hrs.x and hour < hrs.y


func effective_price(base_price: int, town_hall: Variant = null) -> int:
	if base_price <= 0:
		return 0
	if town_hall != null and town_hall.has_method("apply_buy_price"):
		return int(town_hall.call("apply_buy_price", base_price))
	return base_price


func ensure_daily_stock(db: IsleContentDBScript, world_seed: int, dk: int) -> void:
	if db == null or dk <= stock_day_key:
		return
	stock_day_key = dk
	stock.clear()
	var rng := IsleRngScript.for_stream(world_seed, "tailor_stock", dk)
	var pool: Array = (db.clothing_m5.get("stall_daily_catalog", []) as Array).duplicate(true)
	if pool.is_empty():
		return
	# Deterministic shuffle & pick up to 12 items for shop (6 for plaza stall)
	var idx_arr: Array[int] = []
	for i in range(pool.size()):
		idx_arr.append(i)
	rng.shuffle(idx_arr)
	for ii in idx_arr:
		var it := (pool[ii] as Dictionary).duplicate(true)
		stock.append({
			"id": String(it.get("id", "coat_post")),
			"slot": String(it.get("slot", "outfit")),
			"dye": clampi(int(it.get("dye", 0)), 0, Maker.DYES.size() - 1),
			"price": maxi(100, int(it.get("price", 1200))),
			"name": String(it.get("name", String(it.get("id", "")))),
		})


func buy_from_stall(
	stock_idx: int,
	visit_id: String,
	closet: IsleClosetScript,
	wallet: IsleWalletScript,
	town_hall: Variant = null
) -> Dictionary:
	## Plaza stall purchase (counts toward Tailor Shop unlock thresholds!).
	if stage >= STAGE_KIT_ISSUED:
		return {"ok": false, "reason": "stall_retired"}
	if stock_idx < 0 or stock_idx >= stock.size():
		return {"ok": false, "reason": "invalid_stock"}
	if closet == null or wallet == null:
		return {"ok": false, "reason": "missing_dep"}
	var ent := stock[stock_idx]
	var gid := String(ent.get("id", ""))
	var slot := String(ent.get("slot", "outfit"))
	var dye := clampi(int(ent.get("dye", 0)), 0, Maker.DYES.size() - 1)
	if closet.owns(gid, dye):
		return {"ok": false, "reason": "already_owned", "garment_id": gid, "dye": dye}
	var price := effective_price(int(ent.get("price", 1200)), town_hall)
	if wallet.pocket_bells < price:
		return {"ok": false, "reason": "insufficient_bells"}
	if not wallet.spend_pocket_bells(price):
		return {"ok": false, "reason": "payment_failed"}
	closet.grant_garment(gid, dye)
	if stage == STAGE_NONE:
		stage = STAGE_STALL
	stall_spent_bells += price
	if not visit_id.is_empty() and visit_id != last_counted_visit_id:
		last_counted_visit_id = visit_id
		stall_purchase_visits += 1
	return {
		"ok": true,
		"garment_id": gid,
		"slot": slot,
		"dye": dye,
		"price": price,
		"stall_spent_bells": stall_spent_bells,
		"stall_purchase_visits": stall_purchase_visits,
	}


func can_issue_construction_kit(visit_id: String) -> bool:
	## Issued on a SUBSEQUENT visit after >= 5,000 Bells spent across >= 2 distinct purchase visits (Opus Decision #2).
	if stage >= STAGE_KIT_ISSUED:
		return false
	if stall_spent_bells < KIT_MIN_SPEND_BELLS or stall_purchase_visits < KIT_MIN_PURCHASE_VISITS:
		return false
	return not visit_id.is_empty() and visit_id != last_counted_visit_id


func issue_construction_kit_if_eligible(visit_id: String, dk: int, mailbox: IsleMailboxScript) -> Dictionary:
	if not can_issue_construction_kit(visit_id):
		return {"ok": false, "reason": "not_eligible"}
	if mailbox == null:
		return {"ok": false, "reason": "no_mailbox"}
	stage = STAGE_KIT_ISSUED
	mailbox.deliver_letter(
		"纺纱",
		"云锦衣坊施工包已寄达！",
		"谢谢你一直捧场我们的小摊！我和姐姐织锦决定在MaiValley正式开设「云锦衣坊」啦，请收下施工包并挑一块心仪的草坪动工吧！",
		dk,
		{"item_id": "tailor_kit", "qty": 1}
	)
	return {"ok": true, "mailed_kit": true}


func place_tailor_site(
	pockets: IslePocketsScript,
	tile_map: IsleTileMapScript,
	dk: int,
	player_cell: Vector2i = Vector2i(-1, -1),
	preferred_cell: Vector2i = Vector2i(-1, -1)
) -> Dictionary:
	## Atomically validates 4x3 site, consumes `tailor_kit`, places `tailor_site` (completes next 05:00 rollover).
	if stage != STAGE_KIT_ISSUED:
		return {"ok": false, "reason": "wrong_stage"}
	if pockets == null or tile_map == null:
		return {"ok": false, "reason": "missing_dep"}
	if pockets.count_item("tailor_kit") < 1:
		return {"ok": false, "reason": "need_tailor_kit"}
	var target := Vector2i(-1, -1)
	if preferred_cell.x >= 0 and IsleBuildingSitesScript.can_place_4x3(tile_map, preferred_cell.x, preferred_cell.y, player_cell):
		target = preferred_cell
	else:
		var offs: Array[Vector2i] = [Vector2i(10, -5), Vector2i(-8, -5), Vector2i(12, 2), Vector2i(-10, 2), Vector2i(10, 6), Vector2i(-8, 6)]
		target = IsleBuildingSitesScript.find_site_4x3(tile_map, offs, player_cell)
	if target.x < 0:
		return {"ok": false, "reason": "no_valid_site"}
	var placed := tile_map.add_placement({
		"id": "tailor_site",
		"kind": "tailor_site",
		"cx": target.x,
		"cz": target.y,
		"w": 4,
		"h": 3,
		"blocking": true,
	})
	if not placed:
		return {"ok": false, "reason": "placement_failed"}
	if not pockets.consume_items({"tailor_kit": 1}):
		tile_map.remove_placement("tailor_site")
		return {"ok": false, "reason": "consume_failed"}
	IsleBuildingSitesScript.clear_front_porch_foliage(tile_map, target.x, target.y)
	stage = STAGE_SITE
	site_cell = target
	site_dk = dk
	tile_map.landmarks["tailor_cell"] = [target.x, target.y]
	return {"ok": true, "cell": target}


func on_day_rollover(dk: int, tile_map: IsleTileMapScript, db: IsleContentDBScript, world_seed: int) -> Dictionary:
	var out := {"ok": true, "opened_shop": false}
	if stage == STAGE_SITE and site_cell.x >= 0 and dk > site_dk and tile_map != null:
		tile_map.remove_placement("tailor_site")
		var ok_p := tile_map.add_placement({
			"id": "tailor_shop",
			"kind": "tailor_shop",
			"interior_site": "tailor_shop",
			"cx": site_cell.x,
			"cz": site_cell.y,
			"w": 4,
			"h": 3,
			"blocking": true,
		})
		if ok_p:
			stage = STAGE_OPEN
			tile_map.landmarks["tailor_cell"] = [site_cell.x, site_cell.y]
			out["opened_shop"] = true
	ensure_daily_stock(db, world_seed, dk)
	return out


func can_enter_fitting_room(closet: IsleClosetScript, cur_hour: int, town_hall: Variant = null) -> Dictionary:
	if stage < STAGE_OPEN:
		return {"ok": false, "reason": "shop_not_built"}
	if cur_hour >= 0 and not is_open_at_hour(cur_hour, town_hall):
		return {"ok": false, "reason": "store_closed"}
	if closet != null and closet.is_wearing_wetsuit():
		return {"ok": false, "reason": "wetsuit_forbidden"}
	return {"ok": true}


func buy_fitting_room_batch(
	cart: Array,
	closet: IsleClosetScript,
	wallet: IsleWalletScript,
	db: IsleContentDBScript,
	cur_hour: int = 12,
	town_hall: Variant = null,
	wear_now: bool = true
) -> Dictionary:
	## Atomic multi-slot fitting room checkout (Opus §3.4: single op, total deducted once, directly into closet!).
	var gate := can_enter_fitting_room(closet, cur_hour, town_hall)
	if not bool(gate.get("ok", false)):
		return gate
	if closet == null or wallet == null or db == null or cart.is_empty():
		return {"ok": false, "reason": "empty_cart"}
	var total_cost := 0
	var validated: Array[Dictionary] = []
	var seen_pairs: Dictionary = {}
	for item_v in cart:
		if not (item_v is Dictionary):
			return {"ok": false, "reason": "invalid_cart_entry"}
		var cd := item_v as Dictionary
		var gid := String(cd.get("id", ""))
		var gdef := db.get_garment_def(gid)
		if gdef.is_empty():
			return {"ok": false, "reason": "unknown_garment"}
		var slot := String(gdef.get("slot", ""))
		var dye := clampi(int(cd.get("dye", 0)), 0, Maker.DYES.size() - 1)
		var pair_k := "%s:%d" % [gid, dye]
		if seen_pairs.has(pair_k):
			return {"ok": false, "reason": "duplicate_cart_item", "item_id": gid, "dye": dye}
		seen_pairs[pair_k] = true
		if closet.owns(gid, dye):
			return {"ok": false, "reason": "already_owned", "item_id": gid, "dye": dye}
		var base_p := maxi(100, int(gdef.get("price", 1000)))
		var eff_p := effective_price(base_p, town_hall)
		total_cost += eff_p
		validated.append({"id": gid, "slot": slot, "dye": dye, "price": eff_p})
	if wallet.pocket_bells < total_cost:
		return {"ok": false, "reason": "insufficient_bells", "total": total_cost}
	if not wallet.spend_pocket_bells(total_cost):
		return {"ok": false, "reason": "payment_failed"}
	for v_it in validated:
		var gid2 := String(v_it["id"])
		var slot2 := String(v_it["slot"])
		var dye2 := int(v_it["dye"])
		closet.grant_garment(gid2, dye2)
		if wear_now and not (gid2 in IsleClosetScript.WETSUIT_IDS):
			closet.equip_garment(slot2, gid2, dye2)
	return {"ok": true, "count": validated.size(), "total_cost": total_cost, "worn": wear_now}


func talk_to_weaver(gate_dk: int) -> Dictionary:
	## Daily conversation with weaver sister 织锦 (`tailor_zhijin`) — 10 distinct days unlocks custom fabrics!
	if stage < STAGE_OPEN:
		return {"ok": false, "reason": "shop_not_built"}
	var counted := false
	if gate_dk > weaver_last_talk_dk:
		weaver_last_talk_dk = gate_dk
		weaver_talk_count += 1
		counted = true
		if weaver_talk_count >= WEAVER_UNLOCK_DAYS:
			fabric_unlocked = true
	return {
		"ok": true,
		"counted": counted,
		"talk_count": weaver_talk_count,
		"fabric_unlocked": fabric_unlocked,
	}


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if stage < STAGE_NONE or stage > STAGE_OPEN:
		errs.append("bad_tailor_stage")
	if stall_spent_bells < 0 or stall_purchase_visits < 0 or weaver_talk_count < 0:
		errs.append("negative_counter")
	return errs


func to_dict() -> Dictionary:
	var st_out: Array = []
	for s in stock:
		st_out.append(s.duplicate(true))
	return {
		"stage": stage,
		"stall_spent_bells": stall_spent_bells,
		"stall_purchase_visits": stall_purchase_visits,
		"last_counted_visit_id": last_counted_visit_id,
		"site_cell": [site_cell.x, site_cell.y],
		"site_dk": site_dk,
		"stock_day_key": stock_day_key,
		"stock": st_out,
		"weaver_talk_count": weaver_talk_count,
		"weaver_last_talk_dk": weaver_last_talk_dk,
		"fabric_unlocked": fabric_unlocked,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	stage = clampi(int(d.get("stage", STAGE_NONE)), STAGE_NONE, STAGE_OPEN)
	stall_spent_bells = maxi(0, int(d.get("stall_spent_bells", 0)))
	stall_purchase_visits = maxi(0, int(d.get("stall_purchase_visits", 0)))
	last_counted_visit_id = String(d.get("last_counted_visit_id", ""))
	var sc_v: Variant = d.get("site_cell", [-1, -1])
	if sc_v is Array and (sc_v as Array).size() >= 2:
		site_cell = Vector2i(int((sc_v as Array)[0]), int((sc_v as Array)[1]))
	site_dk = int(d.get("site_dk", -1))
	stock_day_key = int(d.get("stock_day_key", -1))
	var st_v: Variant = d.get("stock", [])
	if st_v is Array:
		for item_v in (st_v as Array):
			if item_v is Dictionary:
				stock.append((item_v as Dictionary).duplicate(true))
	weaver_talk_count = maxi(0, int(d.get("weaver_talk_count", 0)))
	weaver_last_talk_dk = int(d.get("weaver_last_talk_dk", -1))
	fabric_unlocked = bool(d.get("fabric_unlocked", weaver_talk_count >= WEAVER_UNLOCK_DAYS))
