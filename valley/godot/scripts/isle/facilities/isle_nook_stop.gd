extends RefCounted
class_name IsleNookStop
## ACNH Millennium Nook Stop Terminal (服务终端机):
##   - 7-Day Login Streak Bonus (50->80->100->150->200->250->300 Miles, rollback-proof & cap-safe!)
##   - ABD Deposit / Withdraw / Monthly 0.05% Interest (capped at 9,999 Bells via Mailbox, cap-safe!)
##   - Nook Miles Redemption (Pocket 30/40, Pretty Good Tools DIY, NMT, Bell Voucher, Fences/DIYs)
##   - Nook Shopping Catalog + Daily Specials (STRICT high-watermark 5 orders/day cap, next-day Mailbox delivery!)

const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const STREAK_REWARDS: Array[int] = [50, 80, 100, 150, 200, 250, 300]
const MAX_DAILY_SHOPPING_ORDERS: int = 5
const MAX_MONTHLY_INTEREST: int = 9999

const MILES_CATALOG: Array[Dictionary] = [
	{"id": "pocket_30", "name": "口袋整理术（扩至 30 格）", "cost": 5000, "once": true, "kind": "pocket_upgrade", "target_cap": 30},
	{"id": "pocket_40", "name": "终极口袋收纳（扩至 40 格）", "cost": 8000, "once": true, "kind": "pocket_upgrade", "target_cap": 40, "requires": "pocket_30"},
	{"id": "pretty_good_tools", "name": "好用工具配方集（全 5 套）", "cost": 3000, "once": true, "kind": "recipe_pack", "recipes": ["diy_rod", "diy_net", "diy_iron_axe", "diy_shovel", "diy_watering_can"]},
	{"id": "nook_miles_ticket", "name": "远行券", "cost": 2000, "once": false, "kind": "item", "item_id": "nook_miles_ticket"},
	{"id": "wetsuit_leaf", "name": "树叶潜水服", "cost": 800, "once": false, "kind": "item", "item_id": "wetsuit_leaf"},
	{"id": "bell_voucher", "name": "金币兑换券（值 3,000 G）", "cost": 500, "once": false, "kind": "item", "item_id": "bell_voucher"},
	{"id": "diy_stone_fence", "name": "矮石围栏 DIY 配方", "cost": 1000, "once": true, "kind": "recipe", "recipe_id": "diy_stone_fence"},
	{"id": "diy_brick_oven", "name": "红砖烤炉 DIY 配方", "cost": 1000, "once": true, "kind": "recipe", "recipe_id": "diy_brick_oven"},
	{"id": "diy_bookshelf", "name": "橡木书架 DIY 配方", "cost": 1000, "once": true, "kind": "recipe", "recipe_id": "diy_bookshelf"},
	{"id": "be_a_chef_recipes", "name": "料理达人配方+（厨房烹饪解锁）", "cost": 3000, "once": true, "kind": "cooking_unlock"},
	{"id": "permit_path_dirt", "name": "土路铺设许可证", "cost": 1500, "once": true, "kind": "terraform_permit", "permit_id": "permit_path_dirt", "requires_designer": true},
	{"id": "permit_path_dark_dirt", "name": "深土路铺设许可证", "cost": 2000, "once": true, "kind": "terraform_permit", "permit_id": "permit_path_dark_dirt", "requires_designer": true},
	{"id": "permit_path_sand", "name": "沙路铺设许可证", "cost": 2000, "once": true, "kind": "terraform_permit", "permit_id": "permit_path_sand", "requires_designer": true},
	{"id": "permit_path_arched_tile", "name": "拱砖路铺设许可证", "cost": 2000, "once": true, "kind": "terraform_permit", "permit_id": "permit_path_arched_tile", "requires_designer": true},
	{"id": "permit_path_brick", "name": "砖路铺设许可证", "cost": 2000, "once": true, "kind": "terraform_permit", "permit_id": "permit_path_brick", "requires_designer": true},
	{"id": "permit_path_wood", "name": "木板路铺设许可证", "cost": 2000, "once": true, "kind": "terraform_permit", "permit_id": "permit_path_wood", "requires_designer": true},
	{"id": "permit_path_terracotta", "name": "红陶路铺设许可证", "cost": 2000, "once": true, "kind": "terraform_permit", "permit_id": "permit_path_terracotta", "requires_designer": true},
	{"id": "permit_path_custom", "name": "自定义地砖铺设许可证", "cost": 2300, "once": true, "kind": "terraform_permit", "permit_id": "permit_path_custom", "requires_designer": true},
	{"id": "permit_waterscaping", "name": "河川水域施工许可证", "cost": 6000, "once": true, "kind": "terraform_permit", "permit_id": "permit_waterscaping", "requires_designer": true},
	{"id": "permit_cliff", "name": "悬崖建造施工许可证", "cost": 6000, "once": true, "kind": "terraform_permit", "permit_id": "permit_cliff", "requires_designer": true},
]

var login_streak: int = 0
var last_login_day_key: int = -1
var last_interest_ym: String = "" # "YYYY-MM"
var redeemed_once: Array[String] = []
var catalog_items: Array[String] = [] # Reorderable items player has acquired
var daily_specials_day: int = -1
var daily_specials: Array[String] = []
var orders_day_key: int = -1
var orders_high_water_day_key: int = -1 # Strictly prevents day-by-day rollback replay!
var orders_today_count: int = 0
var pending_deliveries: Array[Dictionary] = [] # [{item_id, order_day}]


func reset_fresh(_seed: int = 0) -> void:
	login_streak = 0
	last_login_day_key = -1
	last_interest_ym = ""
	redeemed_once.clear()
	catalog_items.clear()
	daily_specials_day = -1
	daily_specials.clear()
	orders_day_key = -1
	orders_high_water_day_key = -1
	orders_today_count = 0
	pending_deliveries.clear()


func claim_daily_login(cur_day_key: int, high_water_day_key: int, wallet: IsleWalletScript, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	## Strictly prevents same-day replay, backward clock rollback farming, AND consuming check-in if Miles cap reached!
	if cur_day_key < high_water_day_key:
		return {"ok": false, "reason": "rollback_blocked"}
	if cur_day_key <= last_login_day_key:
		return {"ok": false, "reason": "already_claimed_today", "streak": login_streak}
	var next_streak := (login_streak + 1) if (last_login_day_key >= 0 and cur_day_key == last_login_day_key + 1) else 1
	var reward := STREAK_REWARDS[mini(next_streak - 1, STREAK_REWARDS.size() - 1)]
	if wallet != null:
		if not wallet.add_miles(reward):
			return {"ok": false, "reason": "miles_cap_exceeded"}
	login_streak = next_streak
	last_login_day_key = cur_day_key
	if nook_miles != null:
		nook_miles.record_stat("terminal_logins", 1)
	return {"ok": true, "streak": login_streak, "reward": reward}


func abd_deposit(amount: int, wallet: IsleWalletScript) -> Dictionary:
	if wallet == null or amount <= 0:
		return {"ok": false, "reason": "invalid_amount"}
	if wallet.pocket_bells < amount:
		return {"ok": false, "reason": "insufficient_pocket"}
	var room := IsleWalletScript.ABD_CAP - wallet.abd_bells
	if room < amount:
		return {"ok": false, "reason": "abd_cap_exceeded"}
	wallet.spend_pocket_bells(amount)
	wallet.abd_bells += amount
	return {"ok": true, "deposited": amount, "pocket_bells": wallet.pocket_bells, "abd_bells": wallet.abd_bells}


func abd_withdraw(amount: int, wallet: IsleWalletScript) -> Dictionary:
	if wallet == null or amount <= 0:
		return {"ok": false, "reason": "invalid_amount"}
	if wallet.abd_bells < amount:
		return {"ok": false, "reason": "insufficient_abd"}
	var room := IsleWalletScript.POCKET_BELLS_CAP - wallet.pocket_bells
	if room < amount:
		return {"ok": false, "reason": "pocket_bells_cap_exceeded"}
	wallet.abd_bells -= amount
	wallet.pocket_bells += amount
	return {"ok": true, "withdrawn": amount, "pocket_bells": wallet.pocket_bells, "abd_bells": wallet.abd_bells}


func redeem_miles_offer(
	offer_id: String,
	wallet: IsleWalletScript,
	pockets: IslePocketsScript,
	diy: IsleDiyScript,
	nook_miles: IsleNookMilesScript = null,
	terraforming: Variant = null,
	island_eval: Variant = null,
	db: IsleContentDBScript = null,
	is_lake: bool = false
) -> Dictionary:
	var offer: Dictionary = {}
	for o in MILES_CATALOG:
		if String(o["id"]) == offer_id:
			offer = o
			break
	if offer.is_empty():
		return {"ok": false, "reason": "unknown_offer"}
	if is_lake and offer_id == "wetsuit_leaf":
		return {"ok": false, "reason": "lake_no_wetsuit"}
	if bool(offer.get("once", false)) and redeemed_once.has(offer_id):
		return {"ok": false, "reason": "already_redeemed"}
	if bool(offer.get("requires_designer", false)):
		if island_eval == null or not bool(island_eval.get("island_designer_unlocked")):
			return {"ok": false, "reason": "designer_not_unlocked"}
	var req := String(offer.get("requires", ""))
	if not req.is_empty() and not redeemed_once.has(req):
		return {"ok": false, "reason": "prerequisite_missing"}
	var cost := int(offer.get("cost", 0))
	if wallet == null or wallet.miles < cost:
		return {"ok": false, "reason": "insufficient_miles"}

	var kind := String(offer.get("kind", ""))
	if kind == "item":
		var iid := String(offer.get("item_id", ""))
		if pockets == null or not pockets.can_add(iid, 1):
			return {"ok": false, "reason": "pocket_full"}
		wallet.spend_miles(cost)
		pockets.add_item(iid, 1)
	elif kind == "pocket_upgrade":
		var tgt := int(offer.get("target_cap", 30))
		if pockets == null or pockets.capacity >= tgt:
			return {"ok": false, "reason": "already_upgraded"}
		wallet.spend_miles(cost)
		pockets.upgrade_capacity(tgt)
		redeemed_once.append(offer_id)
	elif kind == "recipe":
		var rid := String(offer.get("recipe_id", ""))
		if diy == null or diy.is_learned(rid):
			return {"ok": false, "reason": "already_learned"}
		wallet.spend_miles(cost)
		diy.learn_recipe(rid, nook_miles)
		redeemed_once.append(offer_id)
	elif kind == "recipe_pack":
		if diy == null:
			return {"ok": false, "reason": "missing_diy"}
		var rlist: Array = offer.get("recipes", []) as Array
		var any_unlearned := false
		for rv in rlist:
			if not diy.is_learned(String(rv)):
				any_unlearned = true
				break
		if not any_unlearned:
			return {"ok": false, "reason": "all_recipes_already_learned"}
		wallet.spend_miles(cost)
		for rv in rlist:
			diy.learn_recipe(String(rv), nook_miles)
		redeemed_once.append(offer_id)
	elif kind == "cooking_unlock":
		if diy == null:
			return {"ok": false, "reason": "missing_diy"}
		if bool(diy.get("cooking_unlocked")):
			return {"ok": false, "reason": "already_redeemed"}
		wallet.spend_miles(cost)
		diy.unlock_chef_recipes(db, nook_miles)
		redeemed_once.append(offer_id)
	elif kind == "terraform_permit":
		var pid := String(offer.get("permit_id", offer_id))
		if terraforming == null or not terraforming.has_method("unlock_permit"):
			return {"ok": false, "reason": "missing_terraforming"}
		if bool(terraforming.call("has_permit", pid)):
			return {"ok": false, "reason": "already_redeemed"}
		var u_res: Dictionary = terraforming.call("unlock_permit", pid) as Dictionary
		if not bool(u_res.get("ok", false)):
			return u_res
		wallet.spend_miles(cost)
		redeemed_once.append(offer_id)
	else:
		return {"ok": false, "reason": "unsupported_kind"}

	if nook_miles != null:
		nook_miles.record_stat("miles_redeemed", cost)
	return {"ok": true, "offer_id": offer_id, "cost": cost}


func record_catalog_item(item_id: String) -> void:
	if not item_id.is_empty() and not catalog_items.has(item_id):
		catalog_items.append(item_id)


func get_orders_remaining_today(cur_day_key: int, world_high_water_dk: int = -1) -> int:
	## Enforces strict monotonic world high-water mark so rolling clock back NEVER grants extra daily orders!
	if world_high_water_dk >= 0 and cur_day_key < world_high_water_dk:
		return 0
	var hw := maxi(orders_day_key, orders_high_water_day_key)
	if cur_day_key < hw:
		return 0
	if cur_day_key > hw:
		return MAX_DAILY_SHOPPING_ORDERS
	return maxi(0, MAX_DAILY_SHOPPING_ORDERS - orders_today_count)


func order_shopping_item(
	item_id: String,
	cur_day_key: int,
	wallet: IsleWalletScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript = null,
	world_high_water_dk: int = -1
) -> Dictionary:
	if db == null or wallet == null:
		return {"ok": false, "reason": "missing_dep"}
	if world_high_water_dk >= 0 and cur_day_key < world_high_water_dk:
		return {"ok": false, "reason": "rollback_blocked"}
	var hw := maxi(orders_day_key, orders_high_water_day_key)
	if cur_day_key < hw:
		return {"ok": false, "reason": "rollback_blocked"}
	if cur_day_key > hw:
		orders_day_key = cur_day_key
		orders_high_water_day_key = cur_day_key
		orders_today_count = 0
	if orders_today_count >= MAX_DAILY_SHOPPING_ORDERS:
		return {"ok": false, "reason": "daily_order_limit_reached"}
	if not daily_specials.has(item_id) and not catalog_items.has(item_id):
		return {"ok": false, "reason": "not_in_shopping_catalog"}
	var price := int(db.get_item(item_id).get("buy_price", 0))
	if price <= 0:
		return {"ok": false, "reason": "not_orderable"}
	if wallet.pocket_bells < price:
		return {"ok": false, "reason": "insufficient_bells"}

	wallet.spend_pocket_bells(price)
	orders_today_count += 1
	pending_deliveries.append({"item_id": item_id, "order_day": cur_day_key})
	record_catalog_item(item_id)
	if nook_miles != null:
		nook_miles.record_stat("nook_shopping_orders", 1)
	return {"ok": true, "item_id": item_id, "price": price, "remaining_today": get_orders_remaining_today(cur_day_key, world_high_water_dk)}


func on_day_rollover(db: IsleContentDBScript, wallet: IsleWalletScript, mailbox: IsleMailboxScript, world_seed: int, day_key: int, year_month: String) -> Dictionary:
	var summary := {"delivered": 0, "interest": 0}
	# Keep order high-water mark in sync with simulated days so skipping days without ordering still locks past days!
	if day_key > orders_high_water_day_key:
		orders_high_water_day_key = day_key
		if day_key > orders_day_key:
			orders_day_key = day_key
			orders_today_count = 0

	# 1. Deliver pending Nook Shopping packages into Island Mailbox!
	if not pending_deliveries.is_empty() and mailbox != null:
		var remain: Array[Dictionary] = []
		for pd in pending_deliveries:
			if int(pd.get("order_day", day_key)) < day_key:
				var iid := String(pd.get("item_id", ""))
				var nm := db.get_item_name(iid) if db != null else iid
				mailbox.deliver_letter(
					"日常网购",
					"您订购的「%s」已送达" % nm,
					"感谢使用服务终端机网购！您昨日下单的「%s」已经稳妥装袋寄达信箱，请查收附件。" % nm,
					day_key,
					{"item_id": iid, "qty": 1}
				)
				summary["delivered"] = int(summary["delivered"]) + 1
			else:
				remain.append(pd)
		pending_deliveries = remain

	# 2. Monthly 0.05% ABD Interest (capped at 9,999 Bells & ABD_CAP, strictly monotonic YYYY-MM!)
	if not year_month.is_empty() and (last_interest_ym.is_empty() or year_month > last_interest_ym):
		if not last_interest_ym.is_empty() and wallet != null and wallet.abd_bells > 0:
			var raw_interest := mini(MAX_MONTHLY_INTEREST, int(floor(float(wallet.abd_bells) * 0.0005)))
			var abd_room := maxi(0, IsleWalletScript.ABD_CAP - wallet.abd_bells)
			var actual_interest := mini(raw_interest, abd_room)
			if actual_interest > 0 and wallet.add_abd_bells(actual_interest, true):
				summary["interest"] = actual_interest
				if mailbox != null:
					mailbox.deliver_letter(
						"山谷银行",
						"月度存款利息通知",
						"感谢您长期信赖MaiValley ABD 储蓄！本月利息 %s G 已自动存入您的账户。" % IsleWalletScript.format_number(actual_interest),
						day_key
					)
		last_interest_ym = year_month

	# 3. Refresh Daily Shopping Specials (4 items, strictly forward day_key!)
	if day_key > daily_specials_day and db != null:
		daily_specials_day = day_key
		var rng := IsleRngScript.for_stream(world_seed, "nook_shopping_specials", day_key)
		var pool: Array[String] = []
		for k in db.items.keys():
			var d: Dictionary = db.items[k] as Dictionary
			if String(d.get("category", "")) == "furniture" and int(d.get("buy_price", 0)) > 0:
				pool.append(String(k))
		pool.sort()
		rng.shuffle(pool)
		daily_specials.clear()
		for i in range(mini(4, pool.size())):
			daily_specials.append(pool[i])
	return summary


func to_dict() -> Dictionary:
	return {
		"_v": 2,
		"login_streak": login_streak,
		"last_login_day_key": last_login_day_key,
		"last_interest_ym": last_interest_ym,
		"redeemed_once": redeemed_once.duplicate(),
		"catalog_items": catalog_items.duplicate(),
		"daily_specials_day": daily_specials_day,
		"daily_specials": daily_specials.duplicate(),
		"orders_day_key": orders_day_key,
		"orders_high_water_day_key": orders_high_water_day_key,
		"orders_today_count": orders_today_count,
		"pending_deliveries": pending_deliveries.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	login_streak = maxi(0, int(d.get("login_streak", 0)))
	last_login_day_key = int(d.get("last_login_day_key", -1))
	last_interest_ym = String(d.get("last_interest_ym", ""))
	for x in (d.get("redeemed_once", []) as Array): redeemed_once.append(String(x))
	for x in (d.get("catalog_items", []) as Array): catalog_items.append(String(x))
	daily_specials_day = int(d.get("daily_specials_day", -1))
	for x in (d.get("daily_specials", []) as Array): daily_specials.append(String(x))
	orders_day_key = int(d.get("orders_day_key", -1))
	orders_high_water_day_key = maxi(orders_day_key, int(d.get("orders_high_water_day_key", orders_day_key)))
	orders_today_count = clampi(int(d.get("orders_today_count", 0)), 0, MAX_DAILY_SHOPPING_ORDERS)
	for pd in (d.get("pending_deliveries", []) as Array):
		if pd is Dictionary:
			pending_deliveries.append((pd as Dictionary).duplicate(true))


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if orders_today_count < 0 or orders_today_count > MAX_DAILY_SHOPPING_ORDERS:
		errs.append("invalid_daily_order_count")
	return errs
