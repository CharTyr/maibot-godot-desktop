extends SceneTree
## Headless check for ValleyEconomy, ValleyShopCatalog, and ValleyTradeService (Wave 1 + Sub-wave 1A G4 fixes):
## Run: godot --headless --audio-driver Dummy --path valley/godot --script res://tools/economy_check.gd

const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const Economy = preload("res://scripts/valley_economy.gd")
const ShopCatalog = preload("res://scripts/valley_shop_catalog.gd")
const TradeService = preload("res://scripts/valley_trade_service.gd")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1


func _assert_valid_ledger(l, label: String) -> void:
	var chk: Dictionary = ItemLedger.validate_items_dict(l.serialize_items())
	_check(bool(chk.get("ok", false)), "ledger valid (" + label + ")" + ("" if bool(chk.get("ok", false)) else " reason=" + String(chk.get("reason", ""))))


func _run() -> void:
	# -------------------------------------------------------------------------
	# 1. Independent Wallets, Non-negative Debit, Transfers, Rename & Daily Allowance
	# -------------------------------------------------------------------------
	var econ = Economy.new()
	_check(econ.get_balance("player") == 600, "initial player balance is 600")
	_check(econ.get_balance("clover") == 240, "initial clover balance is 240")

	var bad_debit: Dictionary = econ.debit("clover", 999, "overspend")
	_check(not bool(bad_debit.get("ok", true)) and String(bad_debit.get("reason", "")) == "insufficient_funds" and econ.get_balance("clover") == 240, "debit never goes negative")

	var xfer: Dictionary = econ.transfer_coins("player", "clover", 100, "pocket_gift")
	_check(bool(xfer.get("ok", false)) and econ.get_balance("player") == 500 and econ.get_balance("clover") == 340, "transfer_coins updates both independent wallets")

	# Daily allowance with offline cap (15 offline days capped to 7) & idempotency on same day_serial
	var allow1: Dictionary = econ.grant_daily_allowance(10, ["clover", "momo"], 15)
	_check(bool(allow1.get("ok", false)) and bool(allow1.get("granted", false)) and int(allow1.get("days_paid", 0)) == 7, "daily allowance caps offline days at 7")
	_check(econ.get_balance("player") == 500 + 120 * 7, "player credited 7 days allowance")
	_check(econ.get_balance("clover") == 340 + 60 * 7, "clover credited 7 days living stipend")
	_check(econ.get_balance("momo") == 240 + 60 * 7, "new resident momo initialized and credited stipend")
	var allow_dup: Dictionary = econ.grant_daily_allowance(10, ["clover", "momo"], 1)
	_check(bool(allow_dup.get("ok", false)) and not bool(allow_dup.get("granted", true)), "duplicate day_serial allowance is idempotent")

	# G4-7: rename_resident migrates wallet safely
	var momo_bal := econ.get_balance("momo")
	var rn_player: Dictionary = econ.rename_resident("player", "hero")
	_check(not bool(rn_player.get("ok", true)) and String(rn_player.get("reason", "")) == "cannot_rename_player", "cannot rename player wallet")
	var rn_dup: Dictionary = econ.rename_resident("momo", "clover")
	_check(not bool(rn_dup.get("ok", true)) and String(rn_dup.get("reason", "")) == "target_wallet_exists", "rename_resident refuses overwriting existing wallet")
	var rn_ok: Dictionary = econ.rename_resident("momo", "mochi")
	_check(bool(rn_ok.get("ok", false)) and not econ.has_wallet("momo") and econ.get_balance("mochi") == momo_bal, "rename_resident migrates balance cleanly")

	# Export / import roundtrip (including last_allowance_day_serial)
	var exported_econ: Dictionary = econ.export_state()
	_check(int(exported_econ.get("last_allowance_day_serial", 0)) == 10, "export_state emits last_allowance_day_serial")
	var econ2 = Economy.new()
	econ2.import_state(exported_econ)
	_check(econ2.get_balance("player") == econ.get_balance("player") and econ2.get_balance("mochi") == momo_bal and econ2.last_allowance_day == 10, "economy export/import preserves balances and last_allowance_day")

	# -------------------------------------------------------------------------
	# 2. Shop Catalog: real block_catalog IDs, creel capacity == 8, essentials, rotation & seasons
	# -------------------------------------------------------------------------
	var shop = ShopCatalog.new()
	_check(shop.get_all_definitions().size() >= 25, "shop_catalog.json loads full catalog")
	var creel_def: Dictionary = shop.get_definition("fish_creel")
	_check(int(creel_def.get("container_capacity", 0)) == 8 and int((creel_def.get("default_state", {}) as Dictionary).get("container_capacity", 0)) == 8, "fish_creel capacity unified to 8")

	# Verify every block_id and variant exists in block_catalog.json
	var bc_raw: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/catalog/block_catalog.json"))
	var bc_blocks: Dictionary = (bc_raw as Dictionary).get("blocks", {}) if bc_raw is Dictionary else {}
	var all_blocks_valid := true
	for def in shop.get_all_definitions():
		var bid := String(def.get("block_id", ""))
		var bvar := String(def.get("variant", "default"))
		if not bc_blocks.has(bid):
			all_blocks_valid = false
			print("  missing block_id: ", bid)
		else:
			var vars_d: Dictionary = (bc_blocks[bid] as Dictionary).get("variants", {})
			if not vars_d.is_empty() and not vars_d.has(bvar):
				all_blocks_valid = false
				print("  missing variant: ", bid, " -> ", bvar)
	_check(all_blocks_valid, "every shop_catalog.json item references a valid block_catalog.json block_id & variant")

	# Essentials always present
	for req_essential in ["fishing_rod", "fish_creel", "watering_can", "seed_tomato", "tea_leaves_starter", "wheat_flour_starter", "book_island_almanac"]:
		_check(shop.is_in_daily_stock(req_essential, 1, "spring", 4242), "essential stocked daily: " + req_essential)

	# Deterministic daily rotation
	var rot_d1_a: Array[String] = shop.get_daily_rotation_ids(1, 4242)
	var rot_d1_b: Array[String] = shop.get_daily_rotation_ids(1, 4242)
	var rot_d2: Array[String] = shop.get_daily_rotation_ids(2, 4242)
	_check(rot_d1_a == rot_d1_b and rot_d1_a.size() == 4, "daily rotation is deterministic for same (day_serial, seed)")
	_check(rot_d1_a != rot_d2, "daily rotation changes across days")

	# Seasonal items strictly follow season
	_check(shop.is_in_daily_stock("seasonal_spring_easel", 1, "spring", 4242) and not shop.is_in_daily_stock("seasonal_spring_easel", 1, "winter", 4242), "spring seasonal item appears only in spring")
	_check(shop.is_in_daily_stock("seasonal_winter_rug", 1, "winter", 4242) and not shop.is_in_daily_stock("seasonal_winter_rug", 1, "summer", 4242), "winter seasonal item appears only in winter")

	# -------------------------------------------------------------------------
	# 3. Buy from Shop & Buyer-Isolated Reorder Catalog (G4-7)
	# -------------------------------------------------------------------------
	var ledger = ItemLedger.new()
	var trade = TradeService.new()
	var fresh_econ = Economy.new()

	# Cannot reorder before unlocking
	var pre_re: Dictionary = trade.reorder_item(fresh_econ, ledger, shop, "player", "book_island_almanac")
	_check(not bool(pre_re.get("ok", true)) and String(pre_re.get("reason", "")) == "not_unlocked_for_reorder", "cannot reorder item before obtaining it")

	# Player buys a book from shop -> unlocked for player ONLY, NOT clover!
	var buy_book: Dictionary = trade.buy_from_shop(fresh_econ, ledger, shop, "player", "book_island_almanac", 1, "spring", 4242)
	_check(bool(buy_book.get("ok", false)) and bool(buy_book.get("reorder_unlocked", false)), "buying ordinary shop book succeeds and unlocks reorder")
	_assert_valid_ledger(ledger, "after buy_from_shop book")
	var book1_id := String(buy_book.get("item_id", ""))
	_check(fresh_econ.get_balance("player") == 600 - 65, "shop buy deducts exact integer price")
	_check(String((ledger.get_item(book1_id).get("location", {}) as Dictionary).get("kind", "")) == "backpack", "book deposited into buyer backpack")
	_check(shop.is_reorder_unlocked("book_island_almanac", "player") and not shop.is_reorder_unlocked("book_island_almanac", "clover"), "reorder unlock is isolated per buyer_id")

	# Clover cannot reorder player's unlocked book
	var clover_re_fail: Dictionary = trade.reorder_item(fresh_econ, ledger, shop, "clover", "book_island_almanac", 2)
	_check(not bool(clover_re_fail.get("ok", true)) and String(clover_re_fail.get("reason", "")) == "not_unlocked_for_reorder", "resident cannot reorder item unlocked only by player")

	# Shop catalog export/import preserves per-buyer unlocks
	var shop_state: Dictionary = shop.export_state()
	var shop_reloaded = ShopCatalog.new()
	shop_reloaded.import_state(shop_state)
	_check(shop_reloaded.is_reorder_unlocked("book_island_almanac", "player") and not shop_reloaded.is_reorder_unlocked("book_island_almanac", "clover"), "shop_catalog export/import preserves per-buyer reorder isolation")

	# Mutate reading progress on original book, then player reorders a second copy
	ledger.set_reading_progress(book1_id, 0.75, "player")
	var re_book: Dictionary = trade.reorder_item(fresh_econ, ledger, shop, "player", "book_island_almanac", 2)
	_check(bool(re_book.get("ok", false)), "reorder unlocked book succeeds for player")
	_assert_valid_ledger(ledger, "after reorder book")
	var book2_id := String(re_book.get("item_id", ""))
	_check(not book2_id.is_empty() and book2_id != book1_id, "reorder creates brand-new distinct item_id")
	var p1 := float((ledger.get_item(book1_id).get("state", {}) as Dictionary).get("reading_progress", -1.0))
	var p2 := float((ledger.get_item(book2_id).get("state", {}) as Dictionary).get("reading_progress", -1.0))
	_check(absf(p1 - 0.75) < 0.001 and absf(p2 - 0.0) < 0.001, "reorder spawns fresh copy without altering original book's progress")

	# Buy a rotating furniture item -> goes to storage ready for Decorate mode!
	var rot_furn_id := rot_d1_a[0]
	var buy_furn: Dictionary = trade.buy_from_shop(fresh_econ, ledger, shop, "player", rot_furn_id, 1, "spring", 4242)
	_check(bool(buy_furn.get("ok", false)), "buy rotating furniture from daily stock")
	_assert_valid_ledger(ledger, "after buy_from_shop furniture")
	var furn_item_id := String(buy_furn.get("item_id", ""))
	_check(String((ledger.get_item(furn_item_id).get("location", {}) as Dictionary).get("kind", "")) == "storage", "bought furniture deposited into storage for Decorate mode")
	_check(ledger.get_storage_items_for("player").size() == 1, "bought furniture visible in get_storage_items_for")

	# Handmade, fish, fruit, natural resources, and souvenirs NEVER enter reorder catalog!
	var handmade_chair := {
		"definition_id": "furn_chair_wood",
		"kind": "furniture",
		"creator_id": "clover",
		"blueprint_id": "bp_clover_oak_chair",
		"reorderable": false,
		"origin": {"kind": "handmade", "actor_id": "clover"},
	}
	var fish_ctx := {"definition_id": "fish_moon_bass", "kind": "fish", "origin": {"kind": "fished"}}
	var fruit_ctx := {"definition_id": "fruit_apple", "kind": "fruit", "origin": {"kind": "foraged"}}
	var souvenir_ctx := {"definition_id": "furn_table_lamp", "kind": "decor", "origin": {"kind": "souvenir"}, "state": {"souvenir": true}}
	_check(not bool(shop.unlock_reorder("furn_chair_wood", handmade_chair, "player").get("ok", true)), "handmade item blocked from reorder catalog")
	_check(not bool(shop.unlock_reorder("fish_moon_bass", fish_ctx, "player").get("ok", true)), "fish blocked from reorder catalog")
	_check(not bool(shop.unlock_reorder("fruit_apple", fruit_ctx, "player").get("ok", true)), "fruit blocked from reorder catalog")
	_check(not bool(shop.unlock_reorder("furn_table_lamp", souvenir_ctx, "player").get("ok", true)), "unique souvenir blocked from reorder catalog")
	_check(not shop.is_reorder_unlocked("furn_chair_wood", "player") or rot_furn_id == "furn_chair_wood", "handmade attempt did not unlock reorder")

	# -------------------------------------------------------------------------
	# 4. G4-1 Sell Item: blocks unowned/unpossessed items, credits owner wallet, protects protected fish
	# -------------------------------------------------------------------------
	ledger.create_item({
		"item_id": "unowned_ground_apple",
		"kind": "fruit",
		"title": "无主落果",
		"block_id": "prop_potted_herb",
		"owner_scope": "public",
		"owner_id": "",
		"location": {"kind": "world_ground", "scene_path": "res://starter_world/01_starter_island.json", "inst_uid": "unowned_ground_apple", "pos": [1.0, 0.0, 1.0], "rot_y": 0.0},
	})
	ledger.create_item({
		"item_id": "unowned_bag_rock",
		"kind": "decor",
		"title": "无主小石",
		"block_id": "prop_potted_herb",
		"owner_scope": "public",
		"owner_id": "",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 5},
	})
	ledger.create_item({
		"item_id": "clover_world_lamp",
		"kind": "decor",
		"title": "摆在室内的台灯",
		"block_id": "prop_table_lamp",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "placed", "scene_path": "res://starter_world/02_starter_cottage.json", "inst_uid": "clover_world_lamp", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0, "mirror_x": false},
	})
	ledger.create_item({
		"item_id": "fish_record_01",
		"kind": "fish",
		"title": "金斑鲤鱼",
		"block_id": "prop_potted_herb",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 0},
		"state": {"base_sell_price": 80, "common_mm": 220.0, "length_mm": 350.0, "protected": true},
	})
	ledger.create_item({
		"item_id": "fish_normal_01",
		"kind": "fish",
		"title": "晴溪鲫鱼",
		"block_id": "prop_potted_herb",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 1},
		"state": {"base_sell_price": 40, "common_mm": 180.0, "length_mm": 250.0, "protected": false},
	})
	_assert_valid_ledger(ledger, "after sell setup")

	# G4-1: Selling unowned items (ground OR backpack) strictly rejected!
	var sell_unowned_g: Dictionary = trade.sell_item(fresh_econ, ledger, "clover", "unowned_ground_apple")
	_check(not bool(sell_unowned_g.get("ok", true)) and String(sell_unowned_g.get("reason", "")) == "unowned_item", "cannot sell unowned ground item (owner_id == '')")
	var sell_unowned_b: Dictionary = trade.sell_item(fresh_econ, ledger, "clover", "unowned_bag_rock")
	_check(not bool(sell_unowned_b.get("ok", true)) and String(sell_unowned_b.get("reason", "")) == "unowned_item", "cannot sell unowned item even in backpack (owner_id == '')")

	# G4-1: Selling placed item not currently possessed in hand/bag/storage/container strictly rejected!
	var sell_placed_fail: Dictionary = trade.sell_item(fresh_econ, ledger, "clover", "clover_world_lamp")
	_check(not bool(sell_placed_fail.get("ok", true)) and String(sell_placed_fail.get("reason", "")) == "not_possessed", "cannot sell placed furniture without storing/holding it first")

	# Player cannot sell clover's fish
	var wrong_seller: Dictionary = trade.sell_item(fresh_econ, ledger, "player", "fish_normal_01")
	_check(not bool(wrong_seller.get("ok", true)) and String(wrong_seller.get("reason", "")) == "not_owner", "non-owner cannot sell someone else's fish")

	# Protected fish blocked unless explicitly confirmed
	var prot_fail: Dictionary = trade.sell_item(fresh_econ, ledger, "clover", "fish_record_01", false)
	_check(not bool(prot_fail.get("ok", true)) and String(prot_fail.get("reason", "")) == "item_protected" and not ledger.get_item("fish_record_01").is_empty(), "protected fish refuses sale unless explicitly confirmed")
	_assert_valid_ledger(ledger, "after rejected sales")

	# Selling normal fish credits clover's wallet with species base + small length bonus
	var clover_before := fresh_econ.get_balance("clover")
	var sell_ok: Dictionary = trade.sell_item(fresh_econ, ledger, "clover", "fish_normal_01", false)
	var sold_price := int(sell_ok.get("price", 0))
	_check(bool(sell_ok.get("ok", false)) and sold_price > 40 and sold_price <= 52, "fish sell price includes species base + modest length bonus")
	_check(fresh_econ.get_balance("clover") == clover_before + sold_price and ledger.get_item("fish_normal_01").is_empty(), "sell_item credits owner wallet and removes sold instance")
	_assert_valid_ledger(ledger, "after normal fish sale")

	# Confirmed sale of protected fish succeeds
	var prot_ok: Dictionary = trade.sell_item(fresh_econ, ledger, "clover", "fish_record_01", true)
	_check(bool(prot_ok.get("ok", false)) and int(prot_ok.get("price", 0)) > 80, "explicitly confirmed sale of protected fish succeeds")
	_assert_valid_ledger(ledger, "after confirmed protected fish sale")

	# -------------------------------------------------------------------------
	# 5. Resident Stall: exact physical instance inventory (1 listed = sells ONCE, no blueprint copy)
	# -------------------------------------------------------------------------
	ledger.create_item({
		"item_id": "handmade_chair_unique_01",
		"kind": "furniture",
		"title": "三叶草手作橡木椅",
		"block_id": "in_chair_wood",
		"variant": "walnut",
		"owner_scope": "private",
		"owner_id": "clover",
		"creator_id": "clover",
		"blueprint_id": "bp_clover_oak_chair",
		"reorderable": false,
		"location": {"kind": "storage", "owner_id": "clover"},
		"origin": {"kind": "handmade", "actor_id": "clover", "message": "初夏手作第一把椅"},
		"provenance": [{"action": "craft", "from_id": "clover", "to_id": "clover"}],
	})
	var list_res: Dictionary = trade.list_on_stall(ledger, "clover", "handmade_chair_unique_01", 180, "stall_clover_01")
	_check(bool(list_res.get("ok", false)) and String((ledger.get_item("handmade_chair_unique_01").get("location", {}) as Dictionary).get("kind", "")) == "listed", "clover lists handmade chair on stall")
	_assert_valid_ledger(ledger, "after list_on_stall")

	# Seller cannot buy own listing
	var self_buy: Dictionary = trade.buy_from_stall(fresh_econ, ledger, "clover", "handmade_chair_unique_01", "stall_clover_01")
	_check(not bool(self_buy.get("ok", true)) and String(self_buy.get("reason", "")) == "cannot_buy_own_listing", "seller cannot buy own stall listing")

	# Ensure player has funds and buys the exact physical chair
	fresh_econ.credit("player", 200, "test_topup")
	var player_pre := fresh_econ.get_balance("player")
	var clover_pre := fresh_econ.get_balance("clover")
	var stall_buy: Dictionary = trade.buy_from_stall(fresh_econ, ledger, "player", "handmade_chair_unique_01", "stall_clover_01", 4)
	_check(bool(stall_buy.get("ok", false)), "player buys handmade chair from clover's stall")
	_check(String(stall_buy.get("item_id", "")) == "handmade_chair_unique_01" and not bool(stall_buy.get("blueprint_transferred", true)), "exact item_id transferred with blueprint_transferred=false")
	_check(fresh_econ.get_balance("player") == player_pre - 180 and fresh_econ.get_balance("clover") == clover_pre + 180, "stall transaction moves 180 coins from buyer to seller")
	_assert_valid_ledger(ledger, "after buy_from_stall")

	var bought_chair: Dictionary = ledger.get_item("handmade_chair_unique_01")
	_check(String(bought_chair.get("owner_id", "")) == "player" and String(bought_chair.get("creator_id", "")) == "clover", "bought chair belongs to player while keeping creator_id=clover")
	_check(String((bought_chair.get("location", {}) as Dictionary).get("kind", "")) == "storage", "bought furniture lands in buyer storage")
	var chair_prov: Array = bought_chair.get("provenance", [])
	_check(chair_prov.size() >= 3 and String((chair_prov[chair_prov.size() - 1] as Dictionary).get("action", "")) == "buy_stall", "bought chair preserves full provenance")

	# Second buyer attempt on the same item MUST fail (1 chair listed = sells ONCE!)
	fresh_econ.ensure_wallet("momo", 500)
	var second_buy: Dictionary = trade.buy_from_stall(fresh_econ, ledger, "momo", "handmade_chair_unique_01", "stall_clover_01", 4)
	_check(not bool(second_buy.get("ok", true)) and String(second_buy.get("reason", "")) == "not_listed", "sold stall item cannot be bought a second time")
	_check(fresh_econ.get_balance("momo") == 500, "failed second purchase does not charge second buyer")
	_assert_valid_ledger(ledger, "final trade ledger")

	print("ECONOMY checks=", checks, " failures=", failures)
	quit(1 if failures > 0 else 0)
