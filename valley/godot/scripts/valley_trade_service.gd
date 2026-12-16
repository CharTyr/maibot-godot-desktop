extends RefCounted
## Mai Valley · 商店购买、目录复购、收购与居民摊位实物交易服务（面向 preload 使用）
## 严格落实基础玩法第十节：
## - 普通商店每次购买产出全新 item_id 实例，解锁对应普通商品复购目录；
## - 目录复购产出全新 item_id 副本，绝不修改原件经历；
## - 收购收入汇入物品实际拥有者钱包，受保护鱼类默认拒绝出售；
## - 居民摊位按上架实物库存成交：1 件实物仅成交 1 次，转移原件 item_id 与流转经历，绝不附赠/复制设计图。

const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const ItemPolicy = preload("res://scripts/valley_item_policy.gd")
const ShopCatalog = preload("res://scripts/valley_shop_catalog.gd")

var _default_policy = ItemPolicy.new()


static func _norm(s: String) -> String:
	return s.strip_edges().to_lower()


static func _choose_deposit_location(item_ledger, buyer_id: String, def_or_item: Dictionary) -> Dictionary:
	var clean_b := buyer_id.strip_edges()
	var dep_target := _norm(String(def_or_item.get("deposit_target", "")))
	var kind := _norm(String(def_or_item.get("kind", "")))
	if dep_target == "storage" or kind in ["furniture", "decor"]:
		return {
			"kind": "storage",
			"owner_id": clean_b,
		}
	var free_slot: int = item_ledger.find_free_backpack_slot(clean_b)
	if free_slot >= 0:
		return {
			"kind": "backpack",
			"holder_id": clean_b,
			"slot_idx": free_slot,
		}
	return {
		"kind": "storage",
		"owner_id": clean_b,
	}


static func _build_shop_item_spec(
	item_ledger,
	def: Dictionary,
	buyer_id: String,
	origin_kind: String,
	price: int,
	day_serial: int
) -> Dictionary:
	var now_unix := int(Time.get_unix_time_from_system())
	var loc := _choose_deposit_location(item_ledger, buyer_id, def)
	var st: Dictionary = (def.get("default_state", {}) as Dictionary).duplicate(true) if def.get("default_state", null) is Dictionary else {}
	if def.has("sell_price") and not st.has("sell_price"):
		st["sell_price"] = int(def.get("sell_price", 0))
	var spec: Dictionary = {
		"definition_id": String(def.get("definition_id", "")),
		"kind": String(def.get("kind", "item")),
		"title": String(def.get("title", "商店物品")),
		"block_id": String(def.get("block_id", "prop_book_stack")),
		"variant": String(def.get("variant", "default")),
		"handheld_prop": String(def.get("handheld_prop", "")),
		"owner_scope": "private",
		"owner_id": buyer_id.strip_edges(),
		"reorderable": bool(def.get("reorderable", true)),
		"location": loc,
		"state": st,
		"origin": {
			"kind": origin_kind,
			"actor_id": buyer_id.strip_edges(),
			"from_id": "island_shop",
			"message": "",
			"day_serial": day_serial,
			"timestamp_unix": now_unix,
		},
		"provenance": [
			{
				"action": "buy_shop" if origin_kind == "shop" else "reorder",
				"from_id": "island_shop",
				"to_id": buyer_id.strip_edges(),
				"price": price,
				"day_serial": day_serial,
				"timestamp_unix": now_unix,
			}
		],
	}
	if def.has("is_container"):
		spec["is_container"] = bool(def["is_container"])
	if def.has("container_capacity"):
		spec["container_capacity"] = int(def["container_capacity"])
	if def.has("is_tray"):
		spec["is_tray"] = bool(def["is_tray"])
	if def.has("tray_capacity"):
		spec["tray_capacity"] = int(def["tray_capacity"])
	return spec


func buy_from_shop(
	economy,
	item_ledger,
	shop_catalog,
	buyer_id: String,
	def_id: String,
	day_serial: int,
	season: String,
	seed: int
) -> Dictionary:
	if economy == null or item_ledger == null or shop_catalog == null:
		return {"ok": false, "reason": "service_not_ready"}
	var clean_buyer := buyer_id.strip_edges()
	if clean_buyer.is_empty():
		return {"ok": false, "reason": "invalid_buyer"}
	var clean_def := def_id.strip_edges()
	if not shop_catalog.is_in_daily_stock(clean_def, day_serial, season, seed):
		return {"ok": false, "reason": "not_in_stock"}
	var def: Dictionary = shop_catalog.get_definition(clean_def)
	var price := int(def.get("price", 0))
	if price <= 0:
		return {"ok": false, "reason": "invalid_price"}

	var debit_res: Dictionary = economy.debit(clean_buyer, price, "shop_buy:" + clean_def)
	if not bool(debit_res.get("ok", false)):
		return {
			"ok": false,
			"reason": String(debit_res.get("reason", "insufficient_funds")),
			"price": price,
			"balance": economy.get_balance(clean_buyer),
		}

	var spec := _build_shop_item_spec(item_ledger, def, clean_buyer, "shop", price, day_serial)
	var create_res: Dictionary = item_ledger.create_item(spec)
	if not bool(create_res.get("ok", false)):
		# Roll back debit cleanly if item creation failed
		economy.credit(clean_buyer, price, "shop_buy_refund:" + clean_def)
		return {"ok": false, "reason": String(create_res.get("reason", "create_failed"))}

	var created_item: Dictionary = create_res["item"]
	var unlock_res: Dictionary = shop_catalog.unlock_reorder(clean_def, created_item, clean_buyer)
	return {
		"ok": true,
		"item": created_item,
		"item_id": String(created_item.get("item_id", "")),
		"price": price,
		"balance": economy.get_balance(clean_buyer),
		"reorder_unlocked": bool(unlock_res.get("unlocked", false)),
		"reason": "",
	}


func reorder_item(
	economy,
	item_ledger,
	shop_catalog,
	buyer_id: String,
	def_id: String,
	day_serial: int = 0
) -> Dictionary:
	if economy == null or item_ledger == null or shop_catalog == null:
		return {"ok": false, "reason": "service_not_ready"}
	var clean_buyer := buyer_id.strip_edges()
	if clean_buyer.is_empty():
		return {"ok": false, "reason": "invalid_buyer"}
	var clean_def := def_id.strip_edges()
	if not shop_catalog.is_reorder_unlocked(clean_def, clean_buyer):
		return {"ok": false, "reason": "not_unlocked_for_reorder"}
	var def: Dictionary = shop_catalog.get_definition(clean_def)
	if not ShopCatalog.is_reorder_eligible_item(def):
		return {"ok": false, "reason": "not_reorderable"}
	var price := int(def.get("reorder_price", def.get("price", 0)))
	if price <= 0:
		return {"ok": false, "reason": "invalid_price"}

	var debit_res: Dictionary = economy.debit(clean_buyer, price, "reorder:" + clean_def)
	if not bool(debit_res.get("ok", false)):
		return {
			"ok": false,
			"reason": String(debit_res.get("reason", "insufficient_funds")),
			"price": price,
			"balance": economy.get_balance(clean_buyer),
		}

	var spec := _build_shop_item_spec(item_ledger, def, clean_buyer, "reorder", price, day_serial)
	var create_res: Dictionary = item_ledger.create_item(spec)
	if not bool(create_res.get("ok", false)):
		economy.credit(clean_buyer, price, "reorder_refund:" + clean_def)
		return {"ok": false, "reason": String(create_res.get("reason", "create_failed"))}

	var created_item: Dictionary = create_res["item"]
	return {
		"ok": true,
		"item": created_item,
		"item_id": String(created_item.get("item_id", "")),
		"price": price,
		"balance": economy.get_balance(clean_buyer),
		"reason": "",
	}


static func compute_sell_price(it: Dictionary, shop_catalog = null) -> int:
	var kind := _norm(String(it.get("kind", "")))
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}

	# Fish pricing: species base price dominates, with a small length bonus/variance.
	if kind == "fish":
		if st.has("base_sell_price"):
			var base_p := maxi(1, int(st.get("base_sell_price", 20)))
			var len_mm := float(st.get("length_mm", 0.0))
			var common_mm := maxf(1.0, float(st.get("common_mm", 200.0)))
			var bonus := 0
			if len_mm > 0.0:
				var ratio := (len_mm - common_mm) / common_mm
				var min_b := -maxi(1, int(floorf(float(base_p) * 0.10)))
				var max_b := maxi(1, int(roundf(float(base_p) * 0.30)))
				bonus = clampi(int(roundf(ratio * float(base_p) * 0.25)), min_b, max_b)
			return maxi(1, base_p + bonus)
		if st.has("sell_price"):
			return maxi(1, int(st.get("sell_price", 15)))
		return 20

	if st.has("sell_price") and int(st.get("sell_price", 0)) > 0:
		return int(st.get("sell_price", 0))

	var def_id := String(it.get("definition_id", "")).strip_edges()
	if shop_catalog != null and not def_id.is_empty() and shop_catalog.has_definition(def_id):
		var def: Dictionary = shop_catalog.get_definition(def_id)
		if def.has("sell_price") and int(def.get("sell_price", 0)) > 0:
			return int(def.get("sell_price", 0))
		var shop_p := int(def.get("price", 0))
		if shop_p > 0:
			return maxi(1, int(floorf(float(shop_p) * 0.4)))

	if it.has("sell_price") and int(it.get("sell_price", 0)) > 0:
		return int(it.get("sell_price", 0))

	if not String(it.get("creator_id", "")).strip_edges().is_empty():
		return maxi(10, int(st.get("material_value", 25)))

	return 10


func sell_item(
	economy,
	item_ledger,
	seller_id: String,
	item_id: String,
	confirm_protected: bool = false,
	shop_catalog = null,
	policy = null
) -> Dictionary:
	if economy == null or item_ledger == null:
		return {"ok": false, "reason": "service_not_ready"}
	if not item_ledger.items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var clean_seller := seller_id.strip_edges()
	if clean_seller.is_empty():
		return {"ok": false, "reason": "invalid_seller"}

	var it: Dictionary = item_ledger.items[item_id]
	var loc: Dictionary = it.get("location", {})
	var lkind := String(loc.get("kind", ""))
	if lkind == "listed":
		return {"ok": false, "reason": "item_listed"}
	var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
	if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
		return {"ok": false, "reason": "item_loaned"}
	if not item_ledger.get_container_children(item_id).is_empty() or not item_ledger.get_surface_carried_items(item_id).is_empty():
		return {"ok": false, "reason": "container_not_empty"}

	var owner_id := String(it.get("owner_id", "")).strip_edges()
	var seller_l := _norm(clean_seller)
	# Strictly forbid selling unowned/public items (owner_id == "")
	if owner_id.is_empty():
		return {"ok": false, "reason": "unowned_item"}
	if _norm(owner_id) != seller_l:
		return {"ok": false, "reason": "not_owner"}

	# Verify policy authorization for "sell"
	var pol = policy if policy != null else _default_policy
	var perm: Dictionary = pol.can_use(item_ledger, clean_seller, item_id, "sell", true)
	if not bool(perm.get("allowed", false)):
		return {"ok": false, "reason": String(perm.get("reason", "not_allowed"))}

	# Verify seller actually possesses the item (hand / backpack / storage / owned container)
	if not (lkind in ["held", "backpack", "storage", "container"]):
		return {"ok": false, "reason": "not_possessed"}
	var root_h := _norm(item_ledger.get_root_holder_id(item_id))
	if root_h != seller_l:
		return {"ok": false, "reason": "not_possessed"}

	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	if bool(st.get("protected", false)) and not confirm_protected:
		return {"ok": false, "reason": "item_protected", "item_id": item_id}

	var price := compute_sell_price(it, shop_catalog)
	var consume_res: Dictionary = item_ledger.consume_item(item_id, clean_seller)
	if not bool(consume_res.get("ok", false)):
		return {"ok": false, "reason": String(consume_res.get("reason", "consume_failed"))}

	var credit_res: Dictionary = economy.credit(owner_id, price, "sell_item:" + item_id)
	if not bool(credit_res.get("ok", false)):
		# Restore consumed item if credit failed
		item_ledger.items[item_id] = it
		return {"ok": false, "reason": String(credit_res.get("reason", "credit_failed"))}

	return {
		"ok": true,
		"item_id": item_id,
		"owner_id": owner_id,
		"price": price,
		"balance": economy.get_balance(owner_id),
		"reason": "",
	}


func list_on_stall(
	item_ledger,
	seller_id: String,
	item_id: String,
	price: int,
	stall_uid: String
) -> Dictionary:
	if item_ledger == null or not item_ledger.items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var clean_seller := seller_id.strip_edges()
	var clean_stall := stall_uid.strip_edges()
	if clean_seller.is_empty():
		return {"ok": false, "reason": "invalid_seller"}
	if clean_stall.is_empty():
		return {"ok": false, "reason": "invalid_stall"}
	if price <= 0:
		return {"ok": false, "reason": "invalid_price"}

	var it: Dictionary = item_ledger.items[item_id]
	var loc: Dictionary = it.get("location", {})
	if String(loc.get("kind", "")) == "listed":
		return {"ok": false, "reason": "already_listed"}
	var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
	if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
		return {"ok": false, "reason": "item_loaned"}
	if not item_ledger.get_container_children(item_id).is_empty() or not item_ledger.get_surface_carried_items(item_id).is_empty():
		return {"ok": false, "reason": "container_not_empty"}

	var owner_id := String(it.get("owner_id", "")).strip_edges()
	var seller_l := _norm(clean_seller)
	if owner_id.is_empty():
		return {"ok": false, "reason": "unowned_item"}
	if _norm(owner_id) != seller_l:
		return {"ok": false, "reason": "not_owner"}
	var perm_list: Dictionary = _default_policy.can_use(item_ledger, clean_seller, item_id, "sell", true)
	if not bool(perm_list.get("allowed", false)):
		return {"ok": false, "reason": String(perm_list.get("reason", "not_allowed"))}
	var root_h := _norm(item_ledger.get_root_holder_id(item_id))
	if root_h != seller_l:
		return {"ok": false, "reason": "not_possessed"}

	var now_unix := int(Time.get_unix_time_from_system())
	it["location"] = {
		"kind": "listed",
		"stall_uid": clean_stall,
		"seller_id": clean_seller,
		"price": price,
		"listed_at_unix": now_unix,
	}
	var prov: Array = (it.get("provenance", []) as Array).duplicate(true) if it.get("provenance", null) is Array else []
	prov.append({
		"action": "list_stall",
		"from_id": clean_seller,
		"stall_uid": clean_stall,
		"price": price,
		"timestamp_unix": now_unix,
	})
	it["provenance"] = prov
	ItemLedger._bump_revision(it)
	return {
		"ok": true,
		"item": it.duplicate(true),
		"item_id": item_id,
		"stall_uid": clean_stall,
		"price": price,
		"reason": "",
	}


func unlist_from_stall(item_ledger, seller_id: String, item_id: String) -> Dictionary:
	if item_ledger == null or not item_ledger.items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = item_ledger.items[item_id]
	var loc: Dictionary = it.get("location", {})
	if String(loc.get("kind", "")) != "listed":
		return {"ok": false, "reason": "not_listed"}
	if _norm(String(loc.get("seller_id", ""))) != _norm(seller_id):
		return {"ok": false, "reason": "not_seller"}
	it["location"] = _choose_deposit_location(item_ledger, seller_id, it)
	ItemLedger._bump_revision(it)
	return {"ok": true, "item": it.duplicate(true), "reason": ""}


func buy_from_stall(
	economy,
	item_ledger,
	buyer_id: String,
	item_id: String,
	stall_uid: String = "",
	day_serial: int = 0
) -> Dictionary:
	if economy == null or item_ledger == null:
		return {"ok": false, "reason": "service_not_ready"}
	if not item_ledger.items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var clean_buyer := buyer_id.strip_edges()
	if clean_buyer.is_empty():
		return {"ok": false, "reason": "invalid_buyer"}

	var it: Dictionary = item_ledger.items[item_id]
	var loc: Dictionary = it.get("location", {})
	if String(loc.get("kind", "")) != "listed":
		return {"ok": false, "reason": "not_listed"}
	var listed_stall := String(loc.get("stall_uid", "")).strip_edges()
	if not stall_uid.strip_edges().is_empty() and listed_stall != stall_uid.strip_edges():
		return {"ok": false, "reason": "stall_mismatch"}
	var seller_id := String(loc.get("seller_id", "")).strip_edges()
	if _norm(seller_id) == _norm(clean_buyer):
		return {"ok": false, "reason": "cannot_buy_own_listing"}
	var price := int(loc.get("price", 0))
	if price <= 0:
		return {"ok": false, "reason": "invalid_price"}

	var xfer: Dictionary = economy.transfer_coins(clean_buyer, seller_id, price, "stall_buy:" + item_id)
	if not bool(xfer.get("ok", false)):
		return {
			"ok": false,
			"reason": String(xfer.get("reason", "insufficient_funds")),
			"price": price,
			"buyer_balance": economy.get_balance(clean_buyer),
		}

	# Transfer the EXACT physical item_id instance: 1 listed item sells ONCE.
	# Original creator_id, origin, and provenance are preserved; NO blueprint is copied/granted to buyer!
	var now_unix := int(Time.get_unix_time_from_system())
	it["owner_id"] = clean_buyer
	it["owner_scope"] = "private"
	it["location"] = _choose_deposit_location(item_ledger, clean_buyer, it)
	var prov: Array = (it.get("provenance", []) as Array).duplicate(true) if it.get("provenance", null) is Array else []
	prov.append({
		"action": "buy_stall",
		"from_id": seller_id,
		"to_id": clean_buyer,
		"stall_uid": listed_stall,
		"price": price,
		"day_serial": day_serial,
		"timestamp_unix": now_unix,
	})
	it["provenance"] = prov
	ItemLedger._bump_revision(it)
	return {
		"ok": true,
		"item": it.duplicate(true),
		"item_id": item_id,
		"seller_id": seller_id,
		"buyer_id": clean_buyer,
		"stall_uid": listed_stall,
		"price": price,
		"buyer_balance": economy.get_balance(clean_buyer),
		"seller_balance": economy.get_balance(seller_id),
		"blueprint_transferred": false,
		"reason": "",
	}
