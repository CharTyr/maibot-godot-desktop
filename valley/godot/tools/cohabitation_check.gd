extends SceneTree
## Mai Valley · 合住家庭服务、事务化邀请/移除结算、跨活动防抢座与 7 模块持久化无头回归检查（G5）
## 运行:
##   godot --headless --audio-driver Dummy --path valley/godot --script res://tools/cohabitation_check.gd

const HouseholdSvc = preload("res://scripts/valley_household_service.gd")
const SharedAct = preload("res://scripts/valley_shared_activity.gd")
const CookingAct = preload("res://scripts/valley_cooking_activity.gd")
const FishGen = preload("res://scripts/valley_fish_generator.gd")
const FishEnc = preload("res://scripts/valley_fish_encyclopedia.gd")
const FishingAct = preload("res://scripts/valley_fishing_activity.gd")
const ForagingAct = preload("res://scripts/valley_foraging_activity.gd")
const GardenSvc = preload("res://scripts/valley_garden_service.gd")
const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const ItemPolicy = preload("res://scripts/valley_item_policy.gd")
const EconomySvc = preload("res://scripts/valley_economy.gd")
const WorldSession = preload("res://scripts/valley_world_session.gd")
const WorldStore = preload("res://scripts/valley_world_store.gd")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("PASS ", label)
	else:
		failures += 1
		push_error("FAIL " + label)
		print("FAIL ", label)


func _check_ledger_valid(ledger, ctx: String) -> void:
	var v: Dictionary = ItemLedger.validate_items_dict(ledger.serialize_items())
	_check(bool(v.get("ok", false)), "ledger valid after %s (%s)" % [ctx, String(v.get("reason", ""))])


func _run() -> void:
	_test_household_invite_remove_and_settlement()
	_test_room_locks_and_item_permission_separation()
	_test_shared_meal_ledger_servings_and_cross_activity_seats()
	_test_shared_activity_solo_mode_and_opt_out()
	_test_all_seven_modules_export_import_and_world_store_validation()
	print("COHABITATION_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _test_household_invite_remove_and_settlement() -> void:
	var hh = HouseholdSvc.new()
	var ws = WorldSession.new()
	var econ = EconomySvc.new()
	var sa = SharedAct.new()
	var policy = ItemPolicy.new()
	var island: String = "res://starter_world/01_starter_island.json"
	var cottage: String = "res://starter_world/02_starter_cottage.json"

	ws.register_gameplay_module("household", hh)
	ws.register_gameplay_module("economy", econ)
	ws.residents["clover"] = {"scene_path": cottage, "transferred": true}
	var init_r: Dictionary = hh.initialize_protagonist("clover", cottage, 1)
	_check(bool(init_r["ok"]) and hh.follow_resident_id == "clover", "protagonist clover initialized as default follow target")

	# 事务化邀请第 2、3 位居民：绝不覆盖 clover，并自动开通钱包！
	var inv2: Dictionary = hh.invite_resident("mochi", island, 2, "player", ws, null, 10.5, econ)
	_check(bool(inv2["ok"]) and hh.residents_on_island.size() == 2, "invite_resident adds 2nd resident mochi via commit_gameplay_op")
	_check(hh.has_resident("clover") and hh.has_resident("mochi"), "1st resident clover remains intact after inviting mochi")
	_check(hh.follow_resident_id == "clover", "follow_resident_id stays on clover after inviting mochi")
	_check(ws.residents.has("clover") and ws.residents.has("mochi"), "world_session.residents preserves clover alongside mochi")
	_check(econ.has_wallet("mochi") and econ.get_balance("mochi") > 0, "mochi wallet initialized on invite")

	var inv3: Dictionary = hh.invite_resident("yuzu", cottage, 3, "player", ws, null, 10.5, econ)
	_check(bool(inv3["ok"]) and hh.residents_on_island.size() == 3, "invite_resident adds 3rd resident yuzu cleanly")
	_check(hh.are_housemates("clover", "mochi") and hh.are_housemates("mochi", "yuzu"), "all island residents recognized as housemates")

	var dup_inv: Dictionary = hh.invite_resident("mochi", island, 4, "player", ws, null, 10.5, econ)
	_check(not bool(dup_inv["ok"]) and String(dup_inv["reason"]) == "already_on_island", "duplicate invite rejected cleanly")

	# 为 yuzu 准备：1) 共享活动座椅占用  2) 一件自有容器+子物品  3) 一件从 clover 借来的物品  4) 私有房间与钱包余额
	hh.configure_room("room_yuzu", "interior://yuzu_room", "private", ["yuzu"], true, "柚子卧室")
	sa.create_activity({"kind": "basking", "host_id": "yuzu", "start_t": 0.0, "available_seats": ["bench_yuzu"]})
	_check(sa.is_seat_occupied("bench_yuzu"), "yuzu occupies bench_yuzu before removal")

	ws.item_ledger.create_item({
		"item_id": "yuzu_basket",
		"kind": "container",
		"title": "柚子野餐篮",
		"block_id": "prop_bread_basket",
		"owner_scope": "private",
		"owner_id": "yuzu",
		"is_container": true,
		"container_capacity": 6,
		"location": {"kind": "backpack", "holder_id": "yuzu", "slot_idx": 0},
		"state": {"is_container": true, "container_capacity": 6},
	})
	ws.item_ledger.create_item({
		"item_id": "yuzu_cup",
		"kind": "prop",
		"title": "柚子茶杯",
		"block_id": "prop_teapot_cups",
		"owner_scope": "private",
		"owner_id": "yuzu",
		"location": {"kind": "storage", "owner_id": "yuzu"},
		"state": {},
	})
	ws.item_ledger.put_in_container("yuzu_cup", "yuzu_basket", "yuzu")

	ws.item_ledger.create_item({
		"item_id": "clover_loaned_book",
		"kind": "book",
		"title": "借来的植物志",
		"block_id": "prop_book_stack",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 0},
		"state": {"reading_progress": 0.2},
	})
	var loan_offer: Dictionary = policy.offer_item(ws.item_ledger, "clover", "yuzu", "clover_loaned_book", "borrow", "借你看")
	var loan_res: Dictionary = policy.resolve_offer(ws.item_ledger, loan_offer["offer"] as Dictionary, true, "yuzu")
	_check(bool(loan_res["ok"]), "yuzu borrows clover's book before moving out")
	_check_ledger_valid(ws.item_ledger, "before yuzu removal")

	var player_coins_before: int = econ.get_balance("player")
	var yuzu_coins_before: int = econ.get_balance("yuzu")

	# 移除 yuzu：清理座椅 + 归还借出物 + 迁转归属物到 player storage + 结算钱包 + 防止房间死锁！
	var rem_r: Dictionary = hh.remove_resident("yuzu", false, ws, null, 10.5, ws.item_ledger, econ, sa, "player")
	_check(bool(rem_r["ok"]) and not hh.has_resident("yuzu"), "remove_resident cleanly removes yuzu via commit_gameplay_op")
	_check(not sa.is_seat_occupied("bench_yuzu"), "removing yuzu frees occupied seat bench_yuzu")
	_check(not ws.residents.has("yuzu"), "world_session.residents cleaned for yuzu")
	_check(String((ws.item_ledger.get_item("clover_loaned_book")["owner_id"])) == "clover" and ws.item_ledger.get_root_holder_id("clover_loaned_book") == "clover", "borrowed book returned to lender clover")
	_check(String(ws.item_ledger.get_item("yuzu_basket")["owner_id"]) == "player" and String((ws.item_ledger.get_item("yuzu_basket")["location"] as Dictionary)["kind"]) == "storage", "yuzu_basket settled to player storage")
	_check(String(ws.item_ledger.get_item("yuzu_cup")["owner_id"]) == "player", "yuzu_cup extracted and settled to player storage")
	_check(econ.get_balance("yuzu") == 0 and econ.get_balance("player") == player_coins_before + yuzu_coins_before, "yuzu wallet balance settled cleanly to player")
	_check(bool(hh.can_enter_room("room_yuzu", "clover")["ok"]), "yuzu's former private room reassigned to protagonist so never deadlocked")
	_check_ledger_valid(ws.item_ledger, "after yuzu removal settlement")

	var flw_ok: Dictionary = hh.set_follow_resident("mochi")
	_check(bool(flw_ok["ok"]) and hh.follow_resident_id == "mochi", "set_follow_resident switches camera follow cleanly")
	_check(not bool(hh.set_follow_resident("stranger_cat")["ok"]), "cannot follow non-resident")


func _test_room_locks_and_item_permission_separation() -> void:
	var hh = HouseholdSvc.new()
	hh.initialize_protagonist("clover", "res://starter_world/02_starter_cottage.json", 1)
	hh.invite_resident("mochi", "res://starter_world/02_starter_cottage.json", 2)

	hh.configure_room("room_clover_bed", "interior://clover_bedroom", "private", ["clover"], false, "三叶草卧室")
	hh.configure_room("room_living", "res://starter_world/02_starter_cottage.json", "household", ["clover", "mochi"], true, "家庭客厅")
	hh.configure_room("room_bakery", "interior://bakery_1f", "public", ["clover"], false, "一楼面包店")

	_check(bool(hh.can_enter_room("room_clover_bed", "mochi")["ok"]), "unlocked private room allows housemate entry by default")
	var priv_item_off: Dictionary = hh.can_use_room_item("room_clover_bed", "private", "clover", "mochi", true, false)
	_check(not bool(priv_item_off["ok"]) and String(priv_item_off["reason"]) == "owner_offline", "private item inside unlocked room blocks when owner offline")
	var priv_item_on: Dictionary = hh.can_use_room_item("room_clover_bed", "private", "clover", "mochi", true, true)
	_check(not bool(priv_item_on["ok"]) and String(priv_item_on["reason"]) == "owner_consent_required", "private item inside unlocked room requires owner consent")
	var hh_item_in_room: Dictionary = hh.can_use_room_item("room_clover_bed", "household", "clover", "mochi", true, false)
	_check(bool(hh_item_in_room["ok"]), "household shared item usable by housemate even if owner offline")

	_check(not bool(hh.set_room_lock("room_clover_bed", "mochi", true)["ok"]), "non-owner cannot lock clover's private room")
	_check(bool(hh.set_room_lock("room_clover_bed", "clover", true)["ok"]), "owner clover locks private room")
	_check(not bool(hh.can_enter_room("room_clover_bed", "mochi")["ok"]), "locked private room blocks uninvited housemate")
	_check(bool(hh.can_enter_room("room_clover_bed", "clover")["ok"]) and bool(hh.can_enter_room("room_clover_bed", "player")["ok"]), "owner and player can enter locked private room")
	hh.grant_room_visitor("room_clover_bed", "clover", "mochi")
	_check(bool(hh.can_enter_room("room_clover_bed", "mochi")["ok"]), "granted visitor can enter locked private room")
	_check(bool(hh.can_enter_room("room_living", "mochi")["ok"]) and not bool(hh.can_enter_room("room_living", "guest_fox")["ok"]), "locked household room allows housemates, blocks external guest")
	_check(bool(hh.can_enter_room("room_bakery", "guest_fox")["ok"]), "public bakery welcomes external guest")


func _test_shared_meal_ledger_servings_and_cross_activity_seats() -> void:
	var ck = CookingAct.new(true)
	var sa = SharedAct.new()
	var ledger = ItemLedger.new()

	# 在账本中准备真实胡萝卜并烹制 3 人份浓汤
	ledger.create_item({
		"item_id": "item_carrot_meal",
		"kind": "ingredient",
		"title": "蜜甜胡萝卜",
		"block_id": "prop_potted_herb",
		"owner_scope": "household",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 0},
		"state": {"species_id": "carrot"},
	})
	var st_c: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "carrot_soup",
		"station_uid": "stove_s1",
		"cook_time_s": 1.0,
		"ingredient_ids": ["item_carrot_meal"],
	}, ledger)
	var done_c: Dictionary = ck.advance_cooking(String(st_c["dish_id"]), 1.2, ledger)
	var soup_item: Dictionary = done_c["item"]
	var soup_id: String = String(soup_item["item_id"])
	_check(int((ledger.get_item(soup_id)["state"] as Dictionary)["servings_left"]) == 3, "carrot_soup in ledger starts with 3 servings")
	_check_ledger_valid(ledger, "soup cooked")

	# 发起共餐：直接扣减账本中真实份数（3 -> 2），占用 chair_01
	var meal_r: Dictionary = sa.create_activity({
		"kind": "shared_meal",
		"host_id": "clover",
		"scene_path": "res://starter_world/02_starter_cottage.json",
		"target_uid": "dining_table_01",
		"dish_item_id": soup_id,
		"start_t": 10.0,
		"max_slots": 3,
		"available_seats": ["chair_01", "chair_02", "chair_03"],
	}, soup_item, ck, ledger)
	_check(bool(meal_r["ok"]), "shared_meal created cleanly with ledger dish")
	var aid: String = String(meal_r["activity_id"])
	_check(int((ledger.get_item(soup_id)["state"] as Dictionary)["servings_left"]) == 2, "real ledger servings_left decremented to 2")
	_check_ledger_valid(ledger, "shared_meal host serving")

	# G5-4 跨活动防抢座：另一活动尝试声明已被占用的 chair_01，必须被跳过或拒绝！
	var conflict_act: Dictionary = sa.create_activity({
		"kind": "shared_reading",
		"host_id": "yuzu",
		"start_t": 15.0,
		"available_seats": ["chair_01"],
	})
	_check(not bool(conflict_act["ok"]) and String(conflict_act["reason"]) == "no_free_seat", "second activity CANNOT steal occupied chair_01")

	sa.record_activity_event(aid, 20.0, "cook_serve", "clover", "端上了胡萝卜浓汤")
	sa.record_activity_event(aid, 40.0, "eat_solo", "clover", "先尝了一口浓汤")

	# 晚来者 mochi 在 t=100 开放加入 -> 扣减真实账本份数（2 -> 1）并落座不重复的 chair_02
	var join_m: Dictionary = sa.join_activity(aid, "mochi", 100.0, "diner", soup_item, ck, ledger)
	_check(bool(join_m["ok"]) and int(join_m["servings_taken"]) == 1, "latecomer mochi open-joins shared meal")
	_check(int((ledger.get_item(soup_id)["state"] as Dictionary)["servings_left"]) == 1, "real ledger servings_left decremented to 1")
	_check_ledger_valid(ledger, "shared_meal mochi serving")
	var act_mid: Dictionary = sa.get_activity(aid)
	var seat_c: String = String((act_mid["seat_assignments"] as Dictionary)["clover"])
	var seat_m: String = String((act_mid["seat_assignments"] as Dictionary)["mochi"])
	_check(seat_c != seat_m and sa.is_seat_occupied(seat_c) and sa.is_seat_occupied(seat_m), "clover & mochi occupy distinct tracked seats")

	sa.record_activity_event(aid, 120.0, "shared_chat", "mochi", "聊起今天的花园")
	sa.record_activity_event(aid, 150.0, "shared_toast", "clover", "一起举杯")
	var leave_m: Dictionary = sa.leave_activity(aid, "mochi", 160.0)
	_check(bool(leave_m["ok"]) and not sa.is_seat_occupied(seat_m), "mochi leaves at zero cost and frees seat_m globally")
	sa.record_activity_event(aid, 180.0, "clean_up", "clover", "收拾餐桌")
	sa.end_activity(aid, 200.0)
	_check(not sa.is_seat_occupied(seat_c), "end_activity frees all remaining occupied seats")

	var wins: Dictionary = sa.get_participation_windows(aid)
	var m_wins: Array = wins["mochi"]
	_check(m_wins.size() == 1 and float((m_wins[0] as Dictionary)["start_t"]) == 100.0 and float((m_wins[0] as Dictionary)["end_t"]) == 160.0, "latecomer mochi records exact own participation window [100, 160]")
	_check(sa.get_scoped_events_for(aid, "mochi").size() == 2 and sa.get_scoped_events_for(aid, "clover").size() == 5, "scoped events isolate latecomer timeline accurately")


func _test_shared_activity_solo_mode_and_opt_out() -> void:
	var sa = SharedAct.new()
	var read_r: Dictionary = sa.create_activity({
		"kind": "shared_reading",
		"host_id": "clover",
		"start_t": 0.0,
		"max_slots": 2,
		"solo_mode": false,
		"available_seats": ["bench_0", "bench_1"],
	})
	var aid: String = String(read_r["activity_id"])
	var solo_on: Dictionary = sa.set_solo_mode(aid, "clover", true)
	_check(bool(solo_on["ok"]) and int(solo_on["open_slots"]) == 0, "host can toggle solo_mode at zero cost")
	_check(not bool(sa.join_activity(aid, "mochi", 15.0)["ok"]), "solo_mode politely declines join")
	sa.set_solo_mode(aid, "clover", false)
	_check(bool(sa.join_activity(aid, "mochi", 25.0)["ok"]), "re-opening slots restores open-join")
	sa.leave_activity(aid, "mochi", 40.0)
	var last_leave: Dictionary = sa.leave_activity(aid, "clover", 55.0)
	_check(bool(last_leave["ok"]) and bool(last_leave["activity_ended"]), "activity ends cleanly when last participant opts out")


func _test_all_seven_modules_export_import_and_world_store_validation() -> void:
	# 逐一验证全部 7 个生活循环模块的 export_state / import_state（空字典兼容 + 往返一致 + WorldStore.validate_gameplay）
	var gen = FishGen.new(true)
	var m_garden = GardenSvc.new(true)
	var m_enc = FishEnc.new()
	var m_fish = FishingAct.new(gen)
	var m_forage = ForagingAct.new(true)
	var m_cook = CookingAct.new(true)
	var m_shared = SharedAct.new()
	var m_hh = HouseholdSvc.new()

	m_garden.register_plot({"plot_uid": "p1", "kind": "bed", "max_slots": 2})
	m_garden.plant_seed({"species_id": "daisy", "plot_uid": "p1", "slot": 0, "planted_day": 1})
	m_enc.record_catch(gen.generate_fish("sunny_crucian", 42), "clover", "res://starter_world/01_starter_island.json", "f42", 1700000001)
	m_fish.stock_fish("f_koi", "clover", "res://starter_world/01_starter_island.json", Vector2i(2, 2), gen.generate_fish("amber_koi", 43))
	m_forage.register_tree("t1", "apple", "res://starter_world/01_starter_island.json", Vector3.ZERO, 2)
	m_forage.spawn_daily_fruits(1, 99)
	m_cook.save_recipe_to_cookbook("herb_tea", "三叶草薄荷茶", "clover", 1700000002)
	m_shared.create_activity({"kind": "basking", "host_id": "clover", "available_seats": ["s1"]})
	m_hh.initialize_protagonist("clover")
	m_hh.invite_resident("mochi")

	var ws = WorldSession.new()
	ws.register_gameplay_module("garden", m_garden)
	ws.register_gameplay_module("encyclopedia", m_enc)
	ws.register_gameplay_module("fishing", m_fish)
	ws.register_gameplay_module("foraging", m_forage)
	ws.register_gameplay_module("cooking", m_cook)
	ws.register_gameplay_module("shared_activity", m_shared)
	ws.register_gameplay_module("household", m_hh)

	var gp_bundle: Dictionary = {
		"garden": m_garden.export_state(),
		"encyclopedia": m_enc.export_state(),
		"fishing": m_fish.export_state(),
		"foraging": m_forage.export_state(),
		"cooking": m_cook.export_state(),
		"shared_activity": m_shared.export_state(),
		"household": m_hh.export_state(),
	}
	var gp_chk: Dictionary = WorldStore.validate_gameplay(gp_bundle)
	_check(bool(gp_chk.get("ok", false)), "all 7 living-loops modules pass WorldStore.validate_gameplay()")

	# 空字典 import + 完整恢复往返
	var modules: Array = [m_garden, m_enc, m_fish, m_forage, m_cook, m_shared, m_hh]
	var keys: Array[String] = ["garden", "encyclopedia", "fishing", "foraging", "cooking", "shared_activity", "household"]
	for i in range(modules.size()):
		var mod = modules[i]
		var mk: String = keys[i]
		mod.import_state({})
		mod.import_state(gp_bundle[mk] as Dictionary)
		var re_exp: Dictionary = mod.export_state()
		_check(JSON.stringify(re_exp) == JSON.stringify(gp_bundle[mk]), "module '%s' export/import empty+full round-trip exact" % mk)
