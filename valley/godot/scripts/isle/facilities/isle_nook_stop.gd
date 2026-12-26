extends RefCounted
class_name IsleNookStop
## MaiValley ABD Savings Service & Life Marks Redemption Catalog:
##   - Pure ABD Deposit / Withdraw / Monthly 0.05% Interest (capped at 9,999 G via Mailbox, cap-safe; 7-day terminal check-in retired!)
##   - Life Marks Redemption Catalog (19 curated lifestyle privileges/DIYs/tickets/permits/reactions, exclusively surfaced in Phone Passbook!)
##   - Strict Dual-Currency Isolation: ZERO Bell Vouchers, ZERO redundant flimsy-tool bundle, bundled 4 Terraforming Permits, reachable 4 Daily Reactions.

const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const MAX_DAILY_SHOPPING_ORDERS: int = 5
const MAX_MONTHLY_INTEREST: int = 9999

const MILES_CATALOG: Array[Dictionary] = [
	{"id": "harbor_pass", "name": "海港航线通行证（永久免费往返公共海港）", "cost": 1500, "once": true, "kind": "harbor_pass", "item_id": "harbor_pass"},
	{"id": "nook_miles_ticket", "name": "远行券（前往外围无人秘境）", "cost": 1200, "once": false, "kind": "item", "item_id": "nook_miles_ticket"},
	{"id": "wetsuit_leaf", "name": "树叶潜水服（海滩下海潜游）", "cost": 800, "once": false, "kind": "item", "item_id": "wetsuit_leaf"},
	{"id": "pocket_30", "name": "口袋整理术（扩至 30 格）", "cost": 3000, "once": true, "kind": "pocket_upgrade", "target_cap": 30},
	{"id": "pocket_40", "name": "终极口袋收纳（扩至 40 格）", "cost": 5000, "once": true, "kind": "pocket_upgrade", "target_cap": 40, "requires": "pocket_30"},
	{"id": "be_a_chef_recipes", "name": "料理达人配方册（解锁厨房烹饪）", "cost": 2000, "once": true, "kind": "cooking_unlock"},
	{"id": "reaction_pack_daily", "name": "日常表情手帖（欢呼·歌唱·冷汗·灵感）", "cost": 1000, "once": true, "kind": "reaction_pack", "reactions": ["cheer", "sing", "sweat", "idea"]},
	{"id": "bridge_incline_recipe_book", "name": "匠造桥坡图谱（6 款进阶桥坡配方）", "cost": 1800, "once": true, "kind": "recipe_pack", "recipes": ["diy_bridge_suspension", "diy_bridge_wooden_plank", "diy_bridge_stone", "diy_bridge_brick", "diy_incline_stone", "diy_incline_brick"]},
	{"id": "diy_iron_axe", "name": "伐木铁斧 DIY 配方（可伐树取材）", "cost": 800, "once": true, "kind": "recipe", "recipe_id": "diy_iron_axe"},
	{"id": "homestead_landscape_recipe_book", "name": "庭院造景图谱（围栏门与亭廊水景配方）", "cost": 2000, "once": true, "kind": "recipe_pack", "recipes": ["diy_fence_bamboo_lattice", "diy_fence_harbor_white", "diy_fence_wrought_iron", "diy_fence_moss_stone", "diy_fence_gate_iron", "diy_stone_garden_arch", "diy_south_wood_gazebo", "diy_wisteria_pergola", "diy_plaza_stone_fountain", "diy_moss_stone_well", "diy_bamboo_water_spout"]},
	{"id": "diy_stone_fence", "name": "矮石围栏 DIY 配方（庭院石砌围栏）", "cost": 800, "once": true, "kind": "recipe", "recipe_id": "diy_stone_fence"},
	{"id": "diy_brick_oven", "name": "红砖烤炉 DIY 配方（暖火烘焙炉灶）", "cost": 800, "once": true, "kind": "recipe", "recipe_id": "diy_brick_oven"},
	{"id": "diy_bookshelf", "name": "橡木书架 DIY 配方（满墙藏书木柜）", "cost": 800, "once": true, "kind": "recipe", "recipe_id": "diy_bookshelf"},
	{"id": "permit_pack_natural_paths", "name": "自然步道施工许可（土路·深土·沙路）", "cost": 1500, "once": true, "kind": "terraform_permit_pack", "permits": ["permit_path_dirt", "permit_path_dark_dirt", "permit_path_sand"], "requires_designer": true},
	{"id": "permit_pack_paved_paths", "name": "匠造与花砖铺装许可（砖石·木板·花砖）", "cost": 2500, "once": true, "kind": "terraform_permit_pack", "permits": ["permit_path_arched_tile", "permit_path_brick", "permit_path_wood", "permit_path_terracotta", "permit_path_custom"], "requires_designer": true},
	{"id": "permit_waterscaping", "name": "河川水域施工许可（开凿溪流与池塘）", "cost": 2500, "once": true, "kind": "terraform_permit", "permit_id": "permit_waterscaping", "requires_designer": true},
	{"id": "permit_cliff", "name": "悬崖高台施工许可（垒筑与削平崖壁）", "cost": 2500, "once": true, "kind": "terraform_permit", "permit_id": "permit_cliff", "requires_designer": true},
	{"id": "sketchbook_expand", "name": "木雕图纸本扩容（24 → 48 页）", "cost": 1500, "once": true, "kind": "sketchbook_expand", "target_cap": 48},
	{"id": "woodcraft_glaze_pack", "name": "匠心木釉色卡（浮木·粉陶·紫藤·青瓷布）", "cost": 1200, "once": true, "kind": "woodcraft_glaze_pack", "ramps": ["wood_drift", "wall_blush", "wall_lavender", "fabric_teal"]},
	{"id": "pattern_pro_slots", "name": "精细图案画册（32×32 扩至 20 格）", "cost": 2000, "once": true, "kind": "pattern_pro_slots", "target_p32_cap": 20},
	{"id": "diy_gallery_plinth", "name": "家居手作展台（解锁并获赠 1 座展台）", "cost": 1000, "once": true, "kind": "gallery_plinth_unlock", "grant_item_id": "furn_gallery_plinth"},
]

var login_streak: int = 0 # Retained solely for lossless legacy save roundtrip
var last_login_day_key: int = -1
var last_interest_ym: String = "" # "YYYY-MM"
var redeemed_once: Array[String] = []
var woodcraft_glaze_unlocked: bool = false
var catalog_items: Array[String] = [] # Reorderable items player has acquired
var daily_specials_day: int = -1
var daily_specials: Array[String] = []
var orders_day_key: int = -1
var orders_high_water_day_key: int = -1 # Strictly prevents day-by-day rollback replay!
var orders_today_count: int = 0
var pending_deliveries: Array[Dictionary] = [] # [{item_id, order_day}]
var _import_errors: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	login_streak = 0
	last_login_day_key = -1
	last_interest_ym = ""
	redeemed_once.clear()
	woodcraft_glaze_unlocked = false
	catalog_items.clear()
	daily_specials_day = -1
	daily_specials.clear()
	orders_day_key = -1
	orders_high_water_day_key = -1
	orders_today_count = 0
	pending_deliveries.clear()
	_import_errors.clear()


func claim_daily_login(_cur_day_key: int, _high_water_day_key: int, _wallet: IsleWalletScript, _nook_miles: IsleNookMilesScript = null) -> Dictionary:
	## Terminal 7-day login streak is retired so the Service Terminal operates purely as a calm ABD bank.
	return {"ok": false, "reason": "checkin_retired"}


func abd_deposit(amount: int, wallet: IsleWalletScript) -> Dictionary:
	if wallet == null or amount <= 0:
		return {"ok": false, "reason": "invalid_amount"}
	if wallet.pocket_bells < amount:
		return {"ok": false, "reason": "insufficient_pocket"}
	var room := IsleWalletScript.ABD_CAP - wallet.abd_bells
	if room < amount:
		return {"ok": false, "reason": "abd_cap_exceeded"}
	if not wallet.spend_pocket_bells(amount):
		return {"ok": false, "reason": "payment_failed"}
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


func has_woodcraft_glaze_pack() -> bool:
	return woodcraft_glaze_unlocked or redeemed_once.has("woodcraft_glaze_pack")


func has_harbor_pass(pockets: Variant = null, home: Variant = null) -> bool:
	if redeemed_once.has("harbor_pass"):
		return true
	if pockets != null and pockets.has_method("count_item") and int(pockets.call("count_item", "harbor_pass")) > 0:
		return true
	if home != null:
		var st_v: Variant = home.get("storage_items")
		if st_v is Array:
			for sv in (st_v as Array):
				if sv is Dictionary and String((sv as Dictionary).get("id", "")) == "harbor_pass":
					return true
	return false


func sync_atelier_unlocks(ugc_registry: Variant = null, designs: Variant = null) -> void:
	## Idempotently applies redeemed G11 atelier capacity unlocks onto live registry/designs instances.
	if redeemed_once.has("woodcraft_glaze_pack"):
		woodcraft_glaze_unlocked = true
	if redeemed_once.has("sketchbook_expand") and ugc_registry != null and ugc_registry.has_method("expand_sketchbook_capacity"):
		if int(ugc_registry.get("sketch_cap")) < 48:
			ugc_registry.call("expand_sketchbook_capacity", 48)
	if redeemed_once.has("pattern_pro_slots") and designs != null and designs.has_method("expand_p32_slots"):
		if int(designs.get("max_p32_slots")) < 20:
			designs.call("expand_p32_slots", 20)


static func is_offer_satisfied(
	offer: Dictionary,
	redeemed_list: Array,
	pockets: Variant = null,
	diy: Variant = null,
	terraforming: Variant = null,
	villagers: Variant = null,
	ugc_registry: Variant = null,
	designs: Variant = null
) -> bool:
	if not bool(offer.get("once", false)):
		return false
	var oid := String(offer.get("id", ""))
	if redeemed_list.has(oid):
		return true
	var kind := String(offer.get("kind", ""))
	if kind == "pocket_upgrade" and pockets != null:
		return int(pockets.get("capacity")) >= int(offer.get("target_cap", 30))
	if kind == "cooking_unlock" and diy != null:
		return bool(diy.get("cooking_unlocked"))
	if kind == "recipe_pack" and diy != null:
		for rid in offer.get("recipes", []):
			if not diy.is_learned(String(rid)):
				return false
		return true
	if kind == "recipe" and diy != null and diy.has_method("is_learned"):
		return bool(diy.call("is_learned", String(offer.get("recipe_id", ""))))
	if kind == "terraform_permit" and terraforming != null and terraforming.has_method("has_permit"):
		return bool(terraforming.call("has_permit", String(offer.get("permit_id", oid))))
	if kind == "terraform_permit_pack" and terraforming != null and terraforming.has_method("has_permit"):
		var plist: Array = offer.get("permits", []) as Array
		if plist.is_empty():
			return false
		for pv in plist:
			if not bool(terraforming.call("has_permit", String(pv))):
				return false
		return true
	if kind == "reaction_pack" and villagers != null:
		var ur_v: Variant = villagers.get("unlocked_reactions")
		var rlist: Array = offer.get("reactions", []) as Array
		if ur_v is Array and not rlist.is_empty():
			for rv in rlist:
				if not (ur_v as Array).has(String(rv)):
					return false
			return true
	if kind == "sketchbook_expand" and ugc_registry != null:
		return int(ugc_registry.get("sketch_cap")) >= int(offer.get("target_cap", 48))
	if kind == "pattern_pro_slots" and designs != null:
		return int(designs.get("max_p32_slots")) >= int(offer.get("target_p32_cap", 20))
	if kind == "gallery_plinth_unlock" and diy != null and diy.has_method("is_learned"):
		return bool(diy.call("is_learned", oid))
	if kind == "harbor_pass":
		if pockets != null and pockets.has_method("count_item") and int(pockets.call("count_item", String(offer.get("item_id", "harbor_pass")))) > 0:
			return true
		return false
	return false


func redeem_miles_offer(
	offer_id: String,
	wallet: IsleWalletScript,
	pockets: IslePocketsScript,
	diy: IsleDiyScript,
	nook_miles: IsleNookMilesScript = null,
	terraforming: Variant = null,
	island_eval: Variant = null,
	db: IsleContentDBScript = null,
	is_lake: bool = false,
	villagers: Variant = null,
	ugc_registry: Variant = null,
	designs: Variant = null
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
	if is_offer_satisfied(offer, redeemed_once, pockets, diy, terraforming, villagers, ugc_registry, designs):
		if bool(offer.get("once", false)) and not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
		return {"ok": false, "reason": "already_redeemed"}
	if bool(offer.get("requires_designer", false)):
		if island_eval == null or not bool(island_eval.get("island_designer_unlocked")):
			return {"ok": false, "reason": "designer_not_unlocked"}
	var req := String(offer.get("requires", ""))
	if not req.is_empty():
		var req_ok := redeemed_once.has(req)
		if not req_ok and req == "pocket_30" and pockets != null and pockets.capacity >= 30:
			req_ok = true
		if not req_ok:
			return {"ok": false, "reason": "prerequisite_missing"}
	var cost := int(offer.get("cost", 0))
	if wallet == null or wallet.miles < cost:
		return {"ok": false, "reason": "insufficient_miles"}

	var kind := String(offer.get("kind", ""))
	if kind == "item":
		var iid := String(offer.get("item_id", ""))
		# Strict G ⊥ 印记 + W0-6 guard: MILES_CATALOG items MUST have sell_price == 0 and NEVER "unsellable" on placeable furniture!
		if db != null and db.has_item(iid):
			if int(db.get_item(iid).get("sell_price", 0)) != 0:
				return {"ok": false, "reason": "nonzero_sell_price_blocked"}
		if pockets == null or not pockets.can_add(iid, 1):
			return {"ok": false, "reason": "pocket_full"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		var add_r := pockets.add_item(iid, 1)
		if not bool(add_r.get("ok", false)):
			wallet.add_miles(cost)
			return add_r
	elif kind == "harbor_pass":
		var hp_iid := String(offer.get("item_id", "harbor_pass"))
		if db != null and db.has_item(hp_iid):
			if int(db.get_item(hp_iid).get("sell_price", 0)) != 0:
				return {"ok": false, "reason": "nonzero_sell_price_blocked"}
		if pockets == null or not pockets.can_add(hp_iid, 1):
			return {"ok": false, "reason": "pocket_full"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		var hp_add := pockets.add_item(hp_iid, 1)
		if not bool(hp_add.get("ok", false)):
			wallet.add_miles(cost)
			return hp_add
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "pocket_upgrade":
		var tgt := int(offer.get("target_cap", 30))
		if pockets == null or pockets.capacity >= tgt:
			return {"ok": false, "reason": "already_upgraded"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		pockets.upgrade_capacity(tgt)
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "sketchbook_expand":
		var tgt_sk := int(offer.get("target_cap", 48))
		if ugc_registry != null and int(ugc_registry.get("sketch_cap")) >= tgt_sk:
			return {"ok": false, "reason": "already_redeemed"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		if ugc_registry != null and ugc_registry.has_method("expand_sketchbook_capacity"):
			var ex_r: Dictionary = ugc_registry.call("expand_sketchbook_capacity", tgt_sk) as Dictionary
			if not bool(ex_r.get("ok", false)):
				wallet.add_miles(cost)
				return ex_r
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "woodcraft_glaze_pack":
		if has_woodcraft_glaze_pack():
			return {"ok": false, "reason": "already_redeemed"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		woodcraft_glaze_unlocked = true
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "pattern_pro_slots":
		var tgt_p32 := int(offer.get("target_p32_cap", 20))
		if designs != null and int(designs.get("max_p32_slots")) >= tgt_p32:
			return {"ok": false, "reason": "already_redeemed"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		if designs != null and designs.has_method("expand_p32_slots"):
			var p32_r: Dictionary = designs.call("expand_p32_slots", tgt_p32) as Dictionary
			if not bool(p32_r.get("ok", false)):
				wallet.add_miles(cost)
				return p32_r
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "gallery_plinth_unlock":
		var grant_iid := String(offer.get("grant_item_id", "furn_gallery_plinth"))
		var has_grant_item := (db != null and db.has_item(grant_iid))
		var has_plinth_recipe := (diy != null and db != null and not db.get_recipe(offer_id).is_empty())
		if has_grant_item:
			if int(db.get_item(grant_iid).get("sell_price", 0)) != 0:
				return {"ok": false, "reason": "nonzero_sell_price_blocked"}
			if db.item_has_tag(grant_iid, "unsellable"):
				return {"ok": false, "reason": "forbidden_unsellable_tag"}
			if pockets != null and not pockets.can_add(grant_iid, 1):
				return {"ok": false, "reason": "pocket_full"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		if has_plinth_recipe and not diy.is_learned(offer_id):
			diy.learn_recipe(offer_id, nook_miles)
		if has_grant_item and pockets != null:
			var gp_r := pockets.add_item(grant_iid, 1)
			if not bool(gp_r.get("ok", false)):
				wallet.add_miles(cost)
				return gp_r
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "recipe":
		var rid := String(offer.get("recipe_id", ""))
		if diy == null or diy.is_learned(rid):
			return {"ok": false, "reason": "already_learned"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		var lr := diy.learn_recipe(rid, nook_miles)
		if not bool(lr.get("ok", false)) and not diy.is_learned(rid):
			wallet.add_miles(cost)
			return lr
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "recipe_pack":
		if diy == null:
			return {"ok": false, "reason": "missing_diy"}
		var rlist: Array = offer.get("recipes", []) as Array
		var any_unlearned := false
		for rv in rlist:
			if db == null or db.get_recipe(String(rv)).is_empty() or String(rv) in diy.RETIRED_RECIPES:
				return {"ok": false, "reason": "unknown_recipe"}
			if not diy.is_learned(String(rv)):
				any_unlearned = true
		if not any_unlearned:
			return {"ok": false, "reason": "all_recipes_already_learned"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		for rv in rlist:
			diy.learn_recipe(String(rv), nook_miles)
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "cooking_unlock":
		if diy == null:
			return {"ok": false, "reason": "missing_diy"}
		if bool(diy.get("cooking_unlocked")):
			return {"ok": false, "reason": "already_redeemed"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		diy.unlock_chef_recipes(db, nook_miles)
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "reaction_pack":
		if villagers == null or not villagers.has_method("unlock_reaction"):
			return {"ok": false, "reason": "missing_villagers"}
		var rx_list: Array = offer.get("reactions", []) as Array
		var unlocked_now: Array[String] = []
		for rx_v in rx_list:
			var rx_id := String(rx_v)
			if bool(villagers.call("unlock_reaction", rx_id)):
				unlocked_now.append(rx_id)
		if unlocked_now.is_empty():
			return {"ok": false, "reason": "already_redeemed"}
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		if not redeemed_once.has(offer_id):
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
		if not wallet.spend_miles(cost):
			return {"ok": false, "reason": "insufficient_miles"}
		if not redeemed_once.has(offer_id):
			redeemed_once.append(offer_id)
	elif kind == "terraform_permit_pack":
		if terraforming == null or not terraforming.has_method("unlock_permit"):
			return {"ok": false, "reason": "missing_terraforming"}
		var plist: Array = offer.get("permits", []) as Array
		var to_unlock: Array[String] = []
		for pv in plist:
			var p_id0 := String(pv)
			if not bool(terraforming.call("has_permit", p_id0)):
				to_unlock.append(p_id0)
		if to_unlock.is_empty():
			return {"ok": false, "reason": "already_redeemed"}
		# Pre-validate permit IDs if terraforming exposes VALID_PERMIT_IDS before mutating anything!
		var vp_v: Variant = terraforming.get("VALID_PERMIT_IDS")
		if vp_v is Array:
			for chk_p in to_unlock:
				if not (vp_v as Array).has(chk_p):
					return {"ok": false, "reason": "invalid_permit"}
		var unlocked_p: Array[String] = []
		for p_id in to_unlock:
			var up_r: Dictionary = terraforming.call("unlock_permit", p_id) as Dictionary
			if not bool(up_r.get("ok", false)):
				# Roll back any partially unlocked permits in this pack
				var up_arr: Variant = terraforming.get("unlocked_permits")
				if up_arr is Array:
					for undo_p in unlocked_p:
						(up_arr as Array).erase(undo_p)
				return up_r
			unlocked_p.append(p_id)
		if not wallet.spend_miles(cost):
			var up_arr2: Variant = terraforming.get("unlocked_permits")
			if up_arr2 is Array:
				for undo_p2 in unlocked_p:
					(up_arr2 as Array).erase(undo_p2)
			return {"ok": false, "reason": "insufficient_miles"}
		if not redeemed_once.has(offer_id):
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
	if not wallet.spend_pocket_bells(price):
		return {"ok": false, "reason": "payment_failed"}
	orders_today_count += 1
	pending_deliveries.append({"item_id": item_id, "order_day": cur_day_key})
	record_catalog_item(item_id)
	if nook_miles != null:
		nook_miles.record_stat("nook_shopping_orders", 1)
	return {"ok": true, "item_id": item_id, "price": price, "remaining_today": get_orders_remaining_today(cur_day_key, world_high_water_dk)}


func on_day_rollover(db: IsleContentDBScript, wallet: IsleWalletScript, mailbox: IsleMailboxScript, world_seed: int, day_key: int, year_month: String) -> Dictionary:
	var summary := {"delivered": 0, "interest": 0}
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
					"感谢使用目录邮购服务！您昨日下单的「%s」已经稳妥装袋寄达信箱，请查收附件。" % nm,
					day_key,
					{"item_id": iid, "qty": 1}
				)
				summary["delivered"] = int(summary["delivered"]) + 1
			else:
				remain.append(pd)
		pending_deliveries = remain

	# 2. Monthly 0.05% ABD Interest (capped at 9,999 G & ABD_CAP, strictly monotonic YYYY-MM!)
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
	var out := {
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
	if woodcraft_glaze_unlocked:
		out["woodcraft_glaze_unlocked"] = true
	return out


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
	_import_errors.append(err_tag)
	return default_val


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	var raw_ls := _read_strict_int(d, "login_streak", 0, "invalid_login_streak")
	if raw_ls < 0:
		_import_errors.append("negative_login_streak")
	login_streak = maxi(0, raw_ls)
	last_login_day_key = _read_strict_int(d, "last_login_day_key", -1, "invalid_last_login_day_key")
	last_interest_ym = String(d.get("last_interest_ym", ""))
	if d.has("redeemed_once"):
		var ro_v: Variant = d.get("redeemed_once")
		if ro_v is Array:
			for x in (ro_v as Array):
				redeemed_once.append(String(x))
		else:
			_import_errors.append("invalid_redeemed_once_type")
	woodcraft_glaze_unlocked = bool(d.get("woodcraft_glaze_unlocked", false)) or redeemed_once.has("woodcraft_glaze_pack")
	if d.has("catalog_items"):
		var ci_v: Variant = d.get("catalog_items")
		if ci_v is Array:
			for x in (ci_v as Array):
				catalog_items.append(String(x))
		else:
			_import_errors.append("invalid_catalog_items_type")
	daily_specials_day = _read_strict_int(d, "daily_specials_day", -1, "invalid_daily_specials_day")
	if d.has("daily_specials"):
		var ds_v: Variant = d.get("daily_specials")
		if ds_v is Array:
			for x in (ds_v as Array):
				daily_specials.append(String(x))
		else:
			_import_errors.append("invalid_daily_specials_type")
	orders_day_key = _read_strict_int(d, "orders_day_key", -1, "invalid_orders_day_key")
	orders_high_water_day_key = maxi(orders_day_key, _read_strict_int(d, "orders_high_water_day_key", orders_day_key, "invalid_orders_high_water_day_key"))
	var raw_oc := _read_strict_int(d, "orders_today_count", 0, "invalid_daily_order_count_type")
	if raw_oc < 0 or raw_oc > MAX_DAILY_SHOPPING_ORDERS:
		_import_errors.append("invalid_daily_order_count")
	orders_today_count = clampi(raw_oc, 0, MAX_DAILY_SHOPPING_ORDERS)
	if d.has("pending_deliveries"):
		var pd_v: Variant = d.get("pending_deliveries")
		if pd_v is Array:
			for pd in (pd_v as Array):
				if pd is Dictionary:
					var pdd := (pd as Dictionary).duplicate(true)
					if String(pdd.get("item_id", "")).is_empty() or not _is_strict_int_val(pdd.get("order_day", 0)):
						_import_errors.append("invalid_pending_delivery_entry")
					pending_deliveries.append(pdd)
				else:
					_import_errors.append("invalid_pending_delivery_entry")
		else:
			_import_errors.append("invalid_pending_deliveries_type")


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if orders_today_count < 0 or orders_today_count > MAX_DAILY_SHOPPING_ORDERS:
		errs.append("invalid_daily_order_count")
	return errs
