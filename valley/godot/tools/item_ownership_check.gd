extends SceneTree
## Headless check for extended ValleyItemLedger & ValleyItemPolicy (Wave 1 + Sub-wave 1A G4 fixes):
## Run: godot --headless --audio-driver Dummy --path valley/godot --script res://tools/item_ownership_check.gd

const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const ItemPolicy = preload("res://scripts/valley_item_policy.gd")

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
	var ledger = ItemLedger.new()
	var policy = ItemPolicy.new()

	# -------------------------------------------------------------------------
	# 1. Backward compatibility with v1 saves + all 8 location kinds + fractional price guard
	# -------------------------------------------------------------------------
	var v1_save := {
		"item_book_v1": {
			"item_id": "item_book_v1",
			"kind": "book",
			"title": "旧存档之书",
			"block_id": "prop_book_stack",
			"variant": "default",
			"handheld_prop": "book",
			"owner_scope": "private",
			"owner_id": "clover",
			"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 0},
			"state": {"reading_progress": 0.4, "pages_read": 48, "total_pages": 120, "last_reader_id": "clover"},
		}
	}
	_check(bool(ItemLedger.validate_items_dict(v1_save).get("ok", false)), "v1 save validates cleanly without optional fields")
	ledger.import_items(v1_save, true)
	_check(ledger.get_item("item_book_v1").get("title", "") == "旧存档之书", "v1 save imports cleanly")
	_assert_valid_ledger(ledger, "after v1 import")

	# Fractional listed_price must be rejected by validate_items_dict
	var frac_listed := {
		"bad_price_item": {
			"item_id": "bad_price_item",
			"kind": "decor",
			"title": "小数标价测试",
			"block_id": "prop_table_lamp",
			"owner_scope": "private",
			"owner_id": "clover",
			"location": {"kind": "listed", "stall_uid": "stall_1", "seller_id": "clover", "price": 12.5},
			"state": {},
		}
	}
	var frac_chk: Dictionary = ItemLedger.validate_items_dict(frac_listed)
	_check(not bool(frac_chk.get("ok", true)) and String(frac_chk.get("reason", "")) == "invalid_listed_price", "validate_items_dict rejects fractional listed_price")

	# Create items across storage, placed, world_ground, world_surface
	var r_storage: Dictionary = ledger.create_item({
		"item_id": "item_chair_stor_01",
		"definition_id": "furn_chair_wood",
		"kind": "furniture",
		"title": "高靠背实木椅",
		"block_id": "in_chair_wood",
		"owner_scope": "private",
		"owner_id": "player",
		"location": {"kind": "storage", "owner_id": "player"},
	})
	_check(bool(r_storage.get("ok", false)), "create storage furniture item")
	_check(ledger.get_storage_items_for("player").size() == 1, "get_storage_items_for returns player storage furniture")
	_assert_valid_ledger(ledger, "after storage create")

	var r_placed: Dictionary = ledger.create_item({
		"item_id": "item_desk_placed_01",
		"definition_id": "furn_coffee_table",
		"kind": "furniture",
		"title": "矮木茶几套组",
		"block_id": "in_coffee_table_set",
		"owner_scope": "private",
		"owner_id": "player",
		"location": {
			"kind": "placed",
			"scene_path": "res://starter_world/02_starter_cottage.json",
			"inst_uid": "item_desk_placed_01",
			"pos": [1.5, 0.0, -0.8],
			"rot_y": 90.0,
			"mirror_x": false,
		},
	})
	_check(bool(r_placed.get("ok", false)), "create placed furniture item")
	_assert_valid_ledger(ledger, "after placed create")

	var r_ground: Dictionary = ledger.create_item({
		"item_id": "item_apple_ground_01",
		"definition_id": "fruit_apple",
		"kind": "fruit",
		"title": "落果红苹果",
		"block_id": "prop_potted_herb",
		"owner_scope": "public",
		"owner_id": "",
		"location": {
			"kind": "world_ground",
			"scene_path": "res://starter_world/02_starter_cottage.json",
			"inst_uid": "item_apple_ground_01",
			"pos": [-0.5, 0.0, 1.2],
			"rot_y": 0.0,
		},
	})
	_check(bool(r_ground.get("ok", false)), "create world_ground fallen fruit item")
	_assert_valid_ledger(ledger, "after ground create")

	# Multi-pass surface reconciliation: desk -> tray -> book
	ledger.create_item({
		"item_id": "item_tray_on_desk",
		"kind": "tray",
		"title": "桌面托盘",
		"block_id": "prop_teapot_cups",
		"owner_scope": "private",
		"owner_id": "player",
		"is_tray": true,
		"location": {
			"kind": "world_surface",
			"scene_path": "res://starter_world/02_starter_cottage.json",
			"inst_uid": "item_tray_on_desk",
			"host_uid": "item_desk_placed_01",
			"plane_id": "tier_0",
			"local_x": 0.0,
			"local_z": 0.0,
			"rot_y_rel": 0.0,
			"mirror_rel": false,
		},
	})
	ledger.create_item({
		"item_id": "item_book_on_tray",
		"kind": "book",
		"title": "托盘上的小书",
		"block_id": "prop_book_stack",
		"owner_scope": "private",
		"owner_id": "player",
		"location": {
			"kind": "world_surface",
			"scene_path": "res://starter_world/02_starter_cottage.json",
			"inst_uid": "item_book_on_tray",
			"host_uid": "item_tray_on_desk",
			"plane_id": "tier_0",
			"local_x": 0.0,
			"local_z": 0.0,
			"rot_y_rel": 0.0,
			"mirror_rel": false,
		},
	})
	_assert_valid_ledger(ledger, "after stacked surface create")

	# Reconcile scene_dict: keeps static architecture untouched, adds placed/ground & stacked desk->tray->book, removes stale
	var fake_scene := {
		"type": "indoor",
		"blocks": [
			{"id": "room_shell_study_11x7m", "inst_uid": "static_shell_01", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0},
			{"id": "prop_book_stack", "inst_uid": "item_book_v1", "item_id": "item_book_v1", "pos": [0.0, 1.0, 0.0], "rot_y": 0.0},
		],
	}
	ledger.reconcile_scene_dict(fake_scene, "res://starter_world/02_starter_cottage.json")
	var block_uids: Array[String] = []
	for bv in fake_scene["blocks"]:
		block_uids.append(String((bv as Dictionary).get("inst_uid", "")))
	_check("static_shell_01" in block_uids, "reconcile_scene_dict preserves static architecture block")
	_check(not ("item_book_v1" in block_uids), "reconcile_scene_dict removes stale backpack item from scene")
	_check("item_desk_placed_01" in block_uids, "reconcile_scene_dict spawns placed owned furniture")
	_check("item_apple_ground_01" in block_uids, "reconcile_scene_dict spawns world_ground fallen item")
	_check(("item_tray_on_desk" in block_uids) and ("item_book_on_tray" in block_uids), "reconcile_scene_dict resolves multi-layer stacked surfaces (desk -> tray -> book)")

	# Empty ledger reconciliation still strips stale item_id blocks while preserving static blocks
	var empty_ledger = ItemLedger.new()
	var stale_scene := {
		"type": "indoor",
		"blocks": [
			{"id": "room_shell_study_11x7m", "inst_uid": "static_shell_01", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0},
			{"id": "prop_book_stack", "inst_uid": "orphan_item_01", "item_id": "orphan_item_01", "pos": [0.0, 1.0, 0.0], "rot_y": 0.0},
		],
	}
	empty_ledger.reconcile_scene_dict(stale_scene, "res://starter_world/02_starter_cottage.json")
	_check((stale_scene["blocks"] as Array).size() == 1 and String(((stale_scene["blocks"] as Array)[0] as Dictionary).get("inst_uid", "")) == "static_shell_01", "empty ledger reconciliation strips stale item blocks while preserving static blocks")

	# -------------------------------------------------------------------------
	# 2. G4-2: store_placed_item rejects furniture with surface items on top!
	# -------------------------------------------------------------------------
	var store_nonempty_fail: Dictionary = ledger.store_placed_item(null, "player", "item_desk_placed_01")
	_check(not bool(store_nonempty_fail.get("ok", true)) and String(store_nonempty_fail.get("reason", "")) == "surface_not_empty", "store_placed_item rejects furniture with items resting on its surface")
	_assert_valid_ledger(ledger, "after rejected store_placed_item")

	# Consume stacked surface items via public validated APIs, then storing desk succeeds!
	var cons_tray_fail: Dictionary = ledger.consume_item("item_tray_on_desk", "player")
	_check(not bool(cons_tray_fail.get("ok", true)) and String(cons_tray_fail.get("reason", "")) == "surface_not_empty", "consume_item rejects tray with surface item on top")
	var cons_book_ok: Dictionary = ledger.consume_item("item_book_on_tray", "player")
	var cons_tray_ok: Dictionary = ledger.consume_item("item_tray_on_desk", "player")
	_check(bool(cons_book_ok.get("ok", false)) and bool(cons_tray_ok.get("ok", false)), "consume_item cleanly removes leaf then tray")
	var store_desk_ok: Dictionary = ledger.store_placed_item(null, "player", "item_desk_placed_01")
	_check(bool(store_desk_ok.get("ok", false)) and String((ledger.get_item("item_desk_placed_01").get("location", {}) as Dictionary).get("kind", "")) == "storage", "store_placed_item succeeds once surface is cleared")
	_assert_valid_ledger(ledger, "after clearing surface and storing desk")

	# Public update_item_state validation
	var bad_state: Dictionary = ledger.update_item_state("item_book_v1", {"reading_progress": 2.5}, "clover")
	_check(not bool(bad_state.get("ok", true)) and String(bad_state.get("reason", "")) == "invalid_reading_progress", "update_item_state rejects invalid reading_progress")
	var other_state: Dictionary = ledger.update_item_state("item_book_v1", {"bookmark": "p50"}, "momo")
	_check(not bool(other_state.get("ok", true)) and String(other_state.get("reason", "")) == "not_possessed", "update_item_state rejects another resident modifying private backpack item")
	var good_state: Dictionary = ledger.update_item_state("item_book_v1", {"bookmark": "p50"}, "clover")
	_check(bool(good_state.get("ok", false)) and String((ledger.get_item("item_book_v1").get("state", {}) as Dictionary).get("bookmark", "")) == "p50", "update_item_state succeeds for owner")
	_assert_valid_ledger(ledger, "after update_item_state")

	# -------------------------------------------------------------------------
	# 3. Grouped UI view preserves item_ids and separates distinct state / owner / loan
	# -------------------------------------------------------------------------
	ledger.create_item({
		"item_id": "item_tea_a",
		"definition_id": "tea_leaves_starter",
		"kind": "ingredient",
		"title": "清香绿茶罐",
		"block_id": "prop_teapot_cups",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 1},
		"state": {"freshness": 1},
	})
	ledger.create_item({
		"item_id": "item_tea_b",
		"definition_id": "tea_leaves_starter",
		"kind": "ingredient",
		"title": "清香绿茶罐",
		"block_id": "prop_teapot_cups",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 2},
		"state": {"freshness": 1},
	})
	ledger.create_item({
		"item_id": "item_tea_loaned",
		"definition_id": "tea_leaves_starter",
		"kind": "ingredient",
		"title": "清香绿茶罐",
		"block_id": "prop_teapot_cups",
		"owner_scope": "private",
		"owner_id": "momo",
		"loan": {"lender_id": "momo", "borrower_id": "clover", "loaned_at_unix": 1700000000},
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 3},
		"state": {"freshness": 1},
	})
	_assert_valid_ledger(ledger, "after tea group setup")
	var bag_items: Array[Dictionary] = ledger.get_backpack_items_for("clover")
	var grouped: Array[Dictionary] = ItemLedger.get_grouped_view(bag_items)
	var tea_group_count := 0
	var loaned_group_count := 0
	for grp in grouped:
		var rep: Dictionary = grp["representative"]
		if String(rep.get("definition_id", "")) == "tea_leaves_starter":
			if bool(grp.get("is_loaned", false)):
				loaned_group_count = int(grp.get("count", 0))
			else:
				tea_group_count = int(grp.get("count", 0))
				var g_ids: Array = grp["item_ids"]
				_check(g_ids.size() == 2 and ("item_tea_a" in g_ids) and ("item_tea_b" in g_ids), "grouped view merges identical items while preserving per-instance item_ids")
	_check(tea_group_count == 2 and loaned_group_count == 1, "grouped view separates owned vs loaned identical items")

	# -------------------------------------------------------------------------
	# 4. Private / Household (default false!) / Public / Unowned permissions & Offline Owner Refusal
	# -------------------------------------------------------------------------
	ledger.create_item({
		"item_id": "item_diary_clover",
		"kind": "diary",
		"title": "三叶草的私人日记",
		"block_id": "prop_book_stack",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "storage", "owner_id": "clover"},
		"state": {"private_content": true},
	})
	ledger.create_item({
		"item_id": "item_cake_hospitality",
		"kind": "food",
		"title": "招待客人的莓果茶点",
		"block_id": "prop_espresso_cake_stand",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "storage", "owner_id": "clover"},
		"state": {"hospitality": true, "consumable": true},
	})
	ledger.create_item({
		"item_id": "item_household_kettle",
		"kind": "drink",
		"title": "客厅共享茶壶",
		"block_id": "prop_teapot_cups",
		"owner_scope": "household",
		"owner_id": "clover",
		"location": {"kind": "storage", "owner_id": "clover"},
		"state": {"consumable": true},
	})
	ledger.create_item({
		"item_id": "item_wip_painting",
		"kind": "decor",
		"title": "画到一半的油画",
		"block_id": "wall_painting_landscape",
		"owner_scope": "household",
		"owner_id": "clover",
		"creator_id": "clover",
		"location": {"kind": "storage", "owner_id": "clover"},
		"state": {"in_progress": true, "craft_progress": 0.45},
	})
	ledger.create_item({
		"item_id": "item_public_bench",
		"kind": "furniture",
		"title": "广场公共长椅",
		"block_id": "prop_garden_bench",
		"owner_scope": "public",
		"owner_id": "",
		"location": {"kind": "storage", "owner_id": "player"},
	})
	ledger.create_item({
		"item_id": "item_unowned_priv",
		"kind": "decor",
		"title": "无主小灯",
		"block_id": "prop_table_lamp",
		"owner_scope": "private",
		"owner_id": "",
		"location": {"kind": "storage", "owner_id": "player"},
	})
	_assert_valid_ledger(ledger, "after policy test items")

	# Owner can read own private diary even offline
	_check(bool(policy.can_use(ledger, "clover", "item_diary_clover", "read", false).get("allowed", false)), "owner can read own private diary")
	# Other resident reading private diary when owner online -> needs consent + can request
	var diary_online: Dictionary = policy.can_use(ledger, "momo", "item_diary_clover", "read", true)
	_check(not bool(diary_online.get("allowed", true)) and bool(diary_online.get("needs_consent", false)) and bool(diary_online.get("can_request", false)) and String(diary_online.get("reason", "")) == "owner_consent_required", "private diary requires consent when owner online")
	# Other resident reading private diary when owner OFFLINE -> owner_offline, NO request, NO wake!
	var diary_offline: Dictionary = policy.can_use(ledger, "momo", "item_diary_clover", "read", false)
	_check(not bool(diary_offline.get("allowed", true)) and String(diary_offline.get("reason", "")) == "owner_offline" and not bool(diary_offline.get("can_request", true)) and not bool(diary_offline.get("wake_owner", true)), "private diary rejected with owner_offline and zero wake when owner offline")

	# Taking another's private item offline -> owner_offline
	var take_priv_off: Dictionary = policy.can_use(ledger, "momo", "item_tea_a", "take", false)
	_check(not bool(take_priv_off.get("allowed", true)) and String(take_priv_off.get("reason", "")) == "owner_offline" and not bool(take_priv_off.get("wake_owner", true)), "taking private item rejected with owner_offline when owner offline")

	# Continuing another's WIP semi-finished item offline -> owner_offline
	var wip_off: Dictionary = policy.can_use(ledger, "momo", "item_wip_painting", "continue_wip", false)
	_check(not bool(wip_off.get("allowed", true)) and String(wip_off.get("reason", "")) == "owner_offline" and not bool(wip_off.get("wake_owner", true)), "continuing other's WIP rejected with owner_offline when owner offline")

	# G4-5: Household membership defaults FALSE — non-member denied when offline; explicit household member allowed!
	var hh_default_deny: Dictionary = policy.can_use(ledger, "momo", "item_household_kettle", "consume", false)
	_check(not bool(hh_default_deny.get("allowed", true)) and String(hh_default_deny.get("reason", "")) == "owner_offline", "household membership defaults false (non-member cannot consume household item by default)")
	var hh_member_ok: Dictionary = policy.can_use(ledger, "momo", "item_household_kettle", "consume", false, {"household_members": ["clover", "momo"]})
	_check(bool(hh_member_ok.get("allowed", false)), "explicit household member can consume shared household item when owner offline")

	# Hospitality item can be consumed even when owner offline
	_check(bool(policy.can_use(ledger, "momo", "item_cake_hospitality", "eat", false).get("allowed", false)), "hospitality private item can be enjoyed when owner offline")
	# Public & unowned items: empty owner_id grants NO ownership
	_check(bool(policy.can_use(ledger, "momo", "item_public_bench", "sit", false).get("allowed", false)), "public item open for sitting")
	_check(not bool(policy.can_use(ledger, "momo", "item_public_bench", "sell", true).get("allowed", true)), "non-owner cannot sell public item")
	_check(not bool(policy.can_use(ledger, "momo", "item_unowned_priv", "sell", true).get("allowed", true)), "empty owner_id grants no ownership for sell")

	# G4-5: place_item_in_world forbids placing loaned or unowned or unpossessed items
	var place_unowned: Dictionary = ledger.place_item_in_world(null, "player", "item_unowned_priv", [0.0, 0.0, 0.0], 0.0, false, "res://starter_world/02_starter_cottage.json")
	_check(not bool(place_unowned.get("ok", true)) and String(place_unowned.get("reason", "")) == "unowned_item", "place_item_in_world rejects unowned item")
	var place_loaned_item: Dictionary = ledger.place_item_in_world(null, "momo", "item_tea_loaned", [0.0, 0.0, 0.0], 0.0, false, "res://starter_world/02_starter_cottage.json")
	_check(not bool(place_loaned_item.get("ok", true)) and String(place_loaned_item.get("reason", "")) == "item_loaned", "place_item_in_world rejects currently loaned item")
	var place_borrower_fail: Dictionary = ledger.place_item_in_world(null, "clover", "item_tea_loaned", [0.0, 0.0, 0.0], 0.0, false, "res://starter_world/02_starter_cottage.json")
	_check(not bool(place_borrower_fail.get("ok", true)) and String(place_borrower_fail.get("reason", "")) == "item_loaned", "place_item_in_world rejects borrower placing loaned item")
	_assert_valid_ledger(ledger, "after place_item_in_world guards")

	# -------------------------------------------------------------------------
	# 5. Offer / Resolve: give (accept, decline, offline local_sim, double-resolve, full backpack), show, borrow & offline return
	# -------------------------------------------------------------------------
	var show_off: Dictionary = policy.offer_item(ledger, "clover", "momo", "item_tea_a", "show", "你看这罐茶")
	_check(bool(show_off.get("ok", false)), "create show offer")
	var show_res: Dictionary = policy.resolve_offer(ledger, show_off["offer"], true, "momo")
	_check(bool(show_res.get("ok", false)) and String(ledger.get_item("item_tea_a").get("owner_id", "")) == "clover" and ledger.get_root_holder_id("item_tea_a") == "clover", "show alters neither holder nor ownership")
	_assert_valid_ledger(ledger, "after show offer")

	# Give declined leaves owner & holder unchanged
	var give_dec_off: Dictionary = policy.offer_item(ledger, "clover", "momo", "item_tea_a", "give", "送你一罐茶")
	var give_dec_res: Dictionary = policy.resolve_offer(ledger, give_dec_off["offer"], false, "momo")
	_check(bool(give_dec_res.get("ok", false)) and not bool(give_dec_res.get("accepted", true)) and String(ledger.get_item("item_tea_a").get("owner_id", "")) == "clover", "declining gift leaves ownership unchanged")
	# Double-resolving already declined offer rejected with offer_not_pending
	var dbl_dec: Dictionary = policy.resolve_offer(ledger, give_dec_off["offer"], true, "momo")
	_check(not bool(dbl_dec.get("ok", true)) and String(dbl_dec.get("reason", "")) == "offer_not_pending", "resolving already-closed offer fails with offer_not_pending")
	_assert_valid_ledger(ledger, "after declined offer")

	# Full backpack protection on resolve_offer!
	var full_ledger = ItemLedger.new()
	full_ledger.create_item({
		"item_id": "gift_mug",
		"kind": "drink",
		"title": "陶瓷马克杯",
		"block_id": "prop_teapot_cups",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 0},
	})
	for si in range(ItemLedger.BACKPACK_CAPACITY):
		full_ledger.create_item({
			"item_id": "momo_filler_%02d" % si,
			"kind": "ingredient",
			"title": "小石头",
			"block_id": "prop_potted_herb",
			"owner_id": "momo",
			"location": {"kind": "backpack", "holder_id": "momo", "slot_idx": si},
		})
	var full_offer: Dictionary = policy.offer_item(full_ledger, "clover", "momo", "gift_mug", "give", "送你杯子")
	var full_res: Dictionary = policy.resolve_offer(full_ledger, full_offer["offer"], true, "momo")
	_check(not bool(full_res.get("ok", true)) and String(full_res.get("reason", "")) == "recipient_backpack_full", "resolve_offer fails cleanly when recipient backpack is full")
	_check(String(full_ledger.get_item("gift_mug").get("owner_id", "")) == "clover" and full_ledger.get_root_holder_id("gift_mug") == "clover", "failed full-backpack offer keeps item with giver")
	_assert_valid_ledger(full_ledger, "after full-backpack offer rejection")

	# Give accepted by offline recipient via local sim transfers ownership & records provenance
	var give_acc_off: Dictionary = policy.offer_item(ledger, "clover", "momo", "item_tea_a", "give", "祝你今天开心")
	var give_acc_res: Dictionary = policy.resolve_offer(ledger, give_acc_off["offer"], true, "momo", {"recipient_online": false, "day_serial": 3})
	var tea_after_gift: Dictionary = ledger.get_item("item_tea_a")
	_check(bool(give_acc_res.get("ok", false)) and String(give_acc_res.get("accepted_by", "")) == "local_sim", "offline recipient local sim accepts ordinary gift")
	_check(String(tea_after_gift.get("owner_id", "")) == "momo" and ledger.get_root_holder_id("item_tea_a") == "momo", "accepted gift transfers ownership and holder")
	var prov_a: Array = tea_after_gift.get("provenance", [])
	_check(prov_a.size() >= 1 and String((prov_a[prov_a.size() - 1] as Dictionary).get("from_id", "")) == "clover" and String((prov_a[prov_a.size() - 1] as Dictionary).get("message", "")) == "祝你今天开心", "gift records provenance and message")
	_assert_valid_ledger(ledger, "after accepted gift")

	# Borrow keeps owner_id unchanged, sets loan, and return_loan works even when owner is offline!
	var borrow_off: Dictionary = policy.offer_item(ledger, "clover", "momo", "item_tea_b", "borrow", "借你用一天")
	var borrow_res: Dictionary = policy.resolve_offer(ledger, borrow_off["offer"], true, "momo")
	var tea_b_loaned: Dictionary = ledger.get_item("item_tea_b")
	_check(bool(borrow_res.get("ok", false)) and String(tea_b_loaned.get("owner_id", "")) == "clover", "borrow keeps original owner_id")
	_check(String((tea_b_loaned.get("loan", {}) as Dictionary).get("borrower_id", "")) == "momo" and ledger.get_root_holder_id("item_tea_b") == "momo", "borrow sets loan holder to borrower")
	_check(not bool(policy.can_use(ledger, "momo", "item_tea_b", "sell", true).get("allowed", true)), "borrower cannot sell borrowed item")
	_assert_valid_ledger(ledger, "after borrow")

	var ret_res: Dictionary = policy.return_loan(ledger, "item_tea_b", false)
	var tea_b_back: Dictionary = ledger.get_item("item_tea_b")
	_check(bool(ret_res.get("ok", false)) and not tea_b_back.has("loan") and ledger.get_root_holder_id("item_tea_b") == "clover", "return_loan returns item to lender even when owner offline")
	_assert_valid_ledger(ledger, "after return_loan")

	# -------------------------------------------------------------------------
	# 6. Nested container depth <= 3 (backpack & storage!), actor isolation (G4-3), cycle & capacity
	# -------------------------------------------------------------------------
	var c_ledger = ItemLedger.new()
	c_ledger.create_item({
		"item_id": "c_basket",
		"kind": "container",
		"title": "野餐篮",
		"block_id": "prop_bread_basket",
		"owner_id": "visitor",
		"is_container": true,
		"container_capacity": 2,
		"location": {"kind": "backpack", "holder_id": "visitor", "slot_idx": 0},
	})
	c_ledger.create_item({
		"item_id": "c_tea_tin",
		"kind": "container",
		"title": "小茶罐",
		"block_id": "prop_teapot_cups",
		"owner_id": "visitor",
		"is_container": true,
		"container_capacity": 2,
		"location": {"kind": "backpack", "holder_id": "visitor", "slot_idx": 1},
	})
	c_ledger.create_item({
		"item_id": "c_pouch",
		"kind": "container",
		"title": "茶包小袋",
		"block_id": "prop_potted_herb",
		"owner_id": "visitor",
		"is_container": true,
		"container_capacity": 2,
		"location": {"kind": "backpack", "holder_id": "visitor", "slot_idx": 2},
	})
	c_ledger.create_item({
		"item_id": "c_leaf",
		"kind": "ingredient",
		"title": "乌龙茶叶",
		"block_id": "prop_potted_herb",
		"owner_id": "host_clover",
		"loan": {"lender_id": "host_clover", "borrower_id": "visitor", "loaned_at_unix": 1700000100},
		"location": {"kind": "backpack", "holder_id": "visitor", "slot_idx": 3},
	})
	c_ledger.create_item({
		"item_id": "c_extra_1",
		"kind": "food",
		"title": "曲奇1",
		"block_id": "prop_bread_basket",
		"owner_id": "visitor",
		"location": {"kind": "backpack", "holder_id": "visitor", "slot_idx": 4},
	})
	c_ledger.create_item({
		"item_id": "c_extra_2",
		"kind": "food",
		"title": "曲奇2",
		"block_id": "prop_bread_basket",
		"owner_id": "visitor",
		"location": {"kind": "backpack", "holder_id": "visitor", "slot_idx": 5},
	})
	c_ledger.create_item({
		"item_id": "c_other_item",
		"kind": "food",
		"title": "主人的私有点心",
		"block_id": "prop_bread_basket",
		"owner_id": "host_clover",
		"location": {"kind": "backpack", "holder_id": "host_clover", "slot_idx": 0},
	})
	c_ledger.create_item({
		"item_id": "c_listed_item",
		"kind": "decor",
		"title": "上架中的小灯",
		"block_id": "prop_table_lamp",
		"owner_id": "visitor",
		"location": {"kind": "listed", "stall_uid": "stall_1", "seller_id": "visitor", "price": 50},
	})
	_assert_valid_ledger(c_ledger, "after container setup")

	# G4-3: actor isolation on put_in_container & take_from_container
	var iso_put_other: Dictionary = c_ledger.put_in_container("c_other_item", "c_basket", "visitor")
	_check(not bool(iso_put_other.get("ok", true)) and String(iso_put_other.get("reason", "")) == "not_possessed_by_actor", "put_in_container blocks putting another resident's backpack item")
	var iso_put_listed: Dictionary = c_ledger.put_in_container("c_listed_item", "c_basket", "visitor")
	_check(not bool(iso_put_listed.get("ok", true)) and String(iso_put_listed.get("reason", "")) == "item_listed", "put_in_container blocks putting a listed stall item")

	# Level 1..3 nesting
	var p1: Dictionary = c_ledger.put_in_container("c_tea_tin", "c_basket", "visitor")
	var p2: Dictionary = c_ledger.put_in_container("c_leaf", "c_tea_tin", "visitor")
	_check(bool(p1.get("ok", false)) and bool(p2.get("ok", false)) and c_ledger.get_container_depth("c_leaf") == 3, "nested container backpack->basket->tea_tin->item allowed at depth 3")
	_assert_valid_ledger(c_ledger, "after depth 3 nesting")

	# G4-3: take_from_container blocks unauthorized actor and blocks moving directly to listed
	var iso_take_other: Dictionary = c_ledger.take_from_container("c_leaf", {"kind": "backpack", "holder_id": "host_clover", "slot_idx": 1}, "host_clover")
	_check(not bool(iso_take_other.get("ok", true)) and String(iso_take_other.get("reason", "")) == "container_not_possessed_by_actor", "take_from_container blocks another resident taking from visitor's container")
	var iso_take_listed: Dictionary = c_ledger.take_from_container("c_leaf", {"kind": "listed", "stall_uid": "stall_1", "seller_id": "visitor", "price": 50}, "visitor")
	_check(not bool(iso_take_listed.get("ok", true)) and String(iso_take_listed.get("reason", "")) == "cannot_move_to_listed", "take_from_container blocks moving directly to listed")

	# Attempting depth 4 -> REJECTED!
	var p3: Dictionary = c_ledger.put_in_container("c_pouch", "c_tea_tin", "visitor")
	_check(bool(p3.get("ok", false)), "empty pouch can sit inside tea_tin at depth 3")
	var p4_fail: Dictionary = c_ledger.put_in_container("c_extra_1", "c_pouch", "visitor")
	_check(not bool(p4_fail.get("ok", true)) and String(p4_fail.get("reason", "")) == "container_depth_exceeded", "4th container layer rejected with container_depth_exceeded")

	# G4-4: Placed chest with 3 nested levels inside CANNOT be stored into storage (would become depth 4!)
	var stor_depth_ledger = ItemLedger.new()
	stor_depth_ledger.create_item({
		"item_id": "sd_chest",
		"kind": "furniture",
		"title": "储物木箱",
		"block_id": "in_wooden_trunk",
		"owner_id": "player",
		"is_container": true,
		"container_capacity": 6,
		"location": {"kind": "placed", "scene_path": "res://starter_world/02_starter_cottage.json", "inst_uid": "sd_chest", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0, "mirror_x": false},
	})
	stor_depth_ledger.create_item({
		"item_id": "sd_basket",
		"kind": "container",
		"title": "野餐篮",
		"block_id": "prop_bread_basket",
		"owner_id": "player",
		"is_container": true,
		"location": {"kind": "container", "container_id": "sd_chest", "slot_idx": 0},
	})
	stor_depth_ledger.create_item({
		"item_id": "sd_tin",
		"kind": "container",
		"title": "茶罐",
		"block_id": "prop_teapot_cups",
		"owner_id": "player",
		"is_container": true,
		"location": {"kind": "container", "container_id": "sd_basket", "slot_idx": 0},
	})
	stor_depth_ledger.create_item({
		"item_id": "sd_leaf",
		"kind": "ingredient",
		"title": "茶叶",
		"block_id": "prop_potted_herb",
		"owner_id": "player",
		"location": {"kind": "container", "container_id": "sd_tin", "slot_idx": 0},
	})
	_assert_valid_ledger(stor_depth_ledger, "placed chest with depth-3 contents")
	var store_depth_fail: Dictionary = stor_depth_ledger.store_placed_item(null, "player", "sd_chest")
	_check(not bool(store_depth_fail.get("ok", true)) and String(store_depth_fail.get("reason", "")) == "container_depth_exceeded", "store_placed_item rejects chest whose nested contents would exceed depth 3 in storage")
	_assert_valid_ledger(stor_depth_ledger, "after rejected deep store_placed_item")

	# Capacity & cycle checks
	var cap_fail: Dictionary = c_ledger.put_in_container("c_extra_2", "c_tea_tin", "visitor")
	_check(not bool(cap_fail.get("ok", true)) and String(cap_fail.get("reason", "")) == "container_over_capacity", "over-capacity container rejected")
	var cyc_self: Dictionary = c_ledger.put_in_container("c_basket", "c_basket", "visitor")
	var cyc_parent: Dictionary = c_ledger.put_in_container("c_basket", "c_tea_tin", "visitor")
	_check(not bool(cyc_self.get("ok", true)) and String(cyc_self.get("reason", "")) == "container_cycle", "self container cycle rejected")
	_check(not bool(cyc_parent.get("ok", true)) and String(cyc_parent.get("reason", "")) == "container_cycle", "ancestor container cycle rejected")
	_assert_valid_ledger(c_ledger, "after capacity & cycle guards")

	# -------------------------------------------------------------------------
	# 7. Cross-island loan recall extracts borrowed items even from depth-3 nested containers!
	# -------------------------------------------------------------------------
	c_ledger.create_item({
		"item_id": "c_borrowed_book",
		"kind": "book",
		"title": "借来的岛屿画册",
		"block_id": "prop_book_stack",
		"owner_id": "host_clover",
		"loan": {"lender_id": "host_clover", "borrower_id": "visitor", "loaned_at_unix": 1700000200},
		"location": {"kind": "held", "holder_id": "visitor"},
	})
	var recall_res: Dictionary = policy.recall_all_cross_island_loans(c_ledger, "visitor")
	var rec_ids: Array = recall_res.get("returned_item_ids", [])
	_check(bool(recall_res.get("ok", false)) and int(recall_res.get("returned_count", 0)) == 2 and ("c_leaf" in rec_ids) and ("c_borrowed_book" in rec_ids), "cross-island recall returns both held and depth-3 nested borrowed items")
	_check(c_ledger.get_root_holder_id("c_leaf") == "host_clover" and not c_ledger.get_item("c_leaf").has("loan"), "nested borrowed leaf returned to host_clover")
	_check(c_ledger.get_root_holder_id("c_basket") == "visitor", "visitor's own picnic basket remains with visitor")
	_assert_valid_ledger(c_ledger, "after cross-island recall")

	# -------------------------------------------------------------------------
	# 8. Tray carrying & stowing protection rules + slot deduplication on conversion
	# -------------------------------------------------------------------------
	var t_ledger = ItemLedger.new()
	t_ledger.create_item({
		"item_id": "tray_01",
		"kind": "tray",
		"title": "橡木茶点托盘",
		"block_id": "prop_teapot_cups",
		"owner_scope": "household",
		"owner_id": "clover",
		"is_tray": true,
		"tray_capacity": 4,
		"location": {
			"kind": "world_surface",
			"scene_path": "res://starter_world/02_starter_cottage.json",
			"inst_uid": "tray_01",
			"host_uid": "cottage_reading_desk",
			"plane_id": "tier_0",
			"local_x": 0.0,
			"local_z": 0.0,
			"rot_y_rel": 0.0,
			"mirror_rel": false,
		},
	})
	# Pre-existing container child on tray at slot_idx = 1 (tests non-duplicate slot assignment!)
	t_ledger.create_item({
		"item_id": "tray_existing_spoon",
		"kind": "tool",
		"title": "银茶匙",
		"block_id": "prop_teapot_cups",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "container", "container_id": "tray_01", "slot_idx": 1, "carrier_mode": "tray"},
	})
	# Put momo's unconsented private cup on tray_01's surface
	t_ledger.create_item({
		"item_id": "momo_priv_cup",
		"kind": "drink",
		"title": "桃桃的私用茶杯",
		"block_id": "prop_teapot_cups",
		"owner_scope": "private",
		"owner_id": "momo",
		"location": {
			"kind": "world_surface",
			"scene_path": "res://starter_world/02_starter_cottage.json",
			"inst_uid": "momo_priv_cup",
			"host_uid": "tray_01",
			"plane_id": "tier_0",
			"local_x": 0.1,
			"local_z": 0.0,
			"rot_y_rel": 0.0,
			"mirror_rel": false,
		},
	})
	t_ledger.create_item({
		"item_id": "clover_basket_t",
		"kind": "container",
		"title": "三叶草野餐篮",
		"block_id": "prop_bread_basket",
		"owner_id": "clover",
		"is_container": true,
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 0},
	})
	_assert_valid_ledger(t_ledger, "after tray setup")

	# G4-2: put_in_container rejects tray while it still has surface-carried children!
	var tray_put_fail: Dictionary = t_ledger.put_in_container("tray_01", "clover_basket_t", "clover")
	_check(not bool(tray_put_fail.get("ok", true)) and String(tray_put_fail.get("reason", "")) == "surface_not_empty", "put_in_container rejects tray with dangling surface children")

	var tray_priv_fail: Dictionary = t_ledger.stow_tray_to_backpack(null, "clover", "tray_01")
	_check(not bool(tray_priv_fail.get("ok", true)) and String(tray_priv_fail.get("reason", "")) == "carried_private_item_unconsented", "tray carrying unconsented private item cannot be stowed")

	# Grant consent, then mark item as in_use_by momo -> still blocked!
	t_ledger.update_item_state("momo_priv_cup", {"consented_actors": ["clover"], "in_use_by": "momo"})
	var tray_use_fail: Dictionary = t_ledger.stow_tray_to_backpack(null, "clover", "tray_01")
	_check(not bool(tray_use_fail.get("ok", true)) and String(tray_use_fail.get("reason", "")) == "carried_item_in_use", "tray carrying item in use by another resident cannot be stowed")

	# Clear in_use_by -> tray stows as a single 1-slot unit; cup gets non-colliding slot_idx 0 (not 1!)
	t_ledger.update_item_state("momo_priv_cup", {"consented_actors": ["clover"], "in_use_by": ""})
	var tray_ok: Dictionary = t_ledger.stow_tray_to_backpack(null, "clover", "tray_01")
	_check(bool(tray_ok.get("ok", false)) and int(tray_ok.get("carried_count", 0)) == 2, "tray with consented idle item stows cleanly as one unit")
	_check(String((t_ledger.get_item("tray_01").get("location", {}) as Dictionary).get("kind", "")) == "backpack", "tray occupies 1 backpack slot")
	var cup_loc: Dictionary = t_ledger.get_item("momo_priv_cup").get("location", {})
	_check(String(cup_loc.get("kind", "")) == "container" and String(cup_loc.get("container_id", "")) == "tray_01" and int(cup_loc.get("slot_idx", -1)) == 0, "converted tray surface child picks free slot_idx 0 without colliding with existing slot 1")
	_assert_valid_ledger(t_ledger, "after tray stow with slot dedup")

	print("ITEM_OWNERSHIP checks=", checks, " failures=", failures)
	quit(1 if failures > 0 else 0)
