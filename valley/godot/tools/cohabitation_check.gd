extends SceneTree
## Mai Valley · 合住家庭服务、多居民邀请保护、房间权限与多人共享活动无头回归检查
## 运行:
##   godot --headless --audio-driver Dummy --path valley/godot --script res://tools/cohabitation_check.gd

const HouseholdSvc = preload("res://scripts/valley_household_service.gd")
const SharedAct = preload("res://scripts/valley_shared_activity.gd")
const CookingAct = preload("res://scripts/valley_cooking_activity.gd")
const WorldSession = preload("res://scripts/valley_world_session.gd")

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


func _run() -> void:
	_test_household_invite_and_follow()
	_test_room_locks_and_item_permission_separation()
	_test_shared_meal_seats_and_latecomer_window()
	_test_shared_activity_solo_mode_and_opt_out()
	print("COHABITATION_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _test_household_invite_and_follow() -> void:
	var hh = HouseholdSvc.new()
	var ws = WorldSession.new()
	var island: String = "res://starter_world/01_starter_island.json"
	var cottage: String = "res://starter_world/02_starter_cottage.json"

	ws.residents["clover"] = {"scene_path": cottage, "transferred": true}
	var init_r: Dictionary = hh.initialize_protagonist("clover", cottage, 1)
	_check(bool(init_r["ok"]) and hh.follow_resident_id == "clover", "protagonist clover initialized as default follow target")
	_check(hh.residents_on_island.size() == 1, "starts with 1 resident on island")

	# 邀请第 2 位与第 3 位居民：绝不删除或覆盖第 1 位居民 clover！
	var inv2: Dictionary = hh.invite_resident("mochi", island, 2, "player", ws)
	_check(bool(inv2["ok"]) and hh.residents_on_island.size() == 2, "invite_resident adds 2nd resident mochi")
	_check(hh.has_resident("clover") and hh.has_resident("mochi"), "1st resident clover remains intact after inviting mochi")
	_check(hh.follow_resident_id == "clover", "follow_resident_id stays on clover after inviting 2nd resident")
	_check(ws.residents.has("clover") and ws.residents.has("mochi"), "world_session.residents preserves clover alongside mochi")
	_check(String((ws.residents["clover"] as Dictionary)["scene_path"]) == cottage, "clover's scene_path in world_session untouched")

	var inv3: Dictionary = hh.invite_resident("yuzu", cottage, 3, "player", ws)
	_check(bool(inv3["ok"]) and hh.residents_on_island.size() == 3, "invite_resident adds 3rd resident yuzu cleanly")
	_check(hh.are_housemates("clover", "mochi") and hh.are_housemates("mochi", "yuzu"), "all island residents recognized as housemates")

	# 重复邀请被温和拒绝且不破坏任何已有居民
	var dup_inv: Dictionary = hh.invite_resident("mochi", island, 4, "player", ws)
	_check(not bool(dup_inv["ok"]) and String(dup_inv["reason"]) == "already_on_island", "duplicate invite rejected cleanly")
	_check(hh.residents_on_island.size() == 3, "resident count unchanged after duplicate invite")

	# 切换默认镜头跟随对象
	var flw_ok: Dictionary = hh.set_follow_resident("mochi")
	_check(bool(flw_ok["ok"]) and hh.follow_resident_id == "mochi", "set_follow_resident switches camera follow cleanly")
	var flw_bad: Dictionary = hh.set_follow_resident("stranger_cat")
	_check(not bool(flw_bad["ok"]), "cannot follow non-resident")

	# 导出/导入往返
	var exported: Dictionary = hh.export_state()
	var hh2 = HouseholdSvc.new()
	hh2.import_state(exported)
	_check(hh2.residents_on_island == hh.residents_on_island and hh2.follow_resident_id == "mochi", "household export/import round-trip exact")


func _test_room_locks_and_item_permission_separation() -> void:
	var hh = HouseholdSvc.new()
	hh.initialize_protagonist("clover", "res://starter_world/02_starter_cottage.json", 1)
	hh.invite_resident("mochi", "res://starter_world/02_starter_cottage.json", 2)

	hh.configure_room("room_clover_bed", "interior://clover_bedroom", "private", ["clover"], false, "三叶草卧室")
	hh.configure_room("room_living", "res://starter_world/02_starter_cottage.json", "household", ["clover", "mochi"], true, "家庭客厅")
	hh.configure_room("room_bakery", "interior://bakery_1f", "public", ["clover"], false, "一楼面包店")

	# 1. 未上锁的私人房间默认自由进出，但屋内私有物品使用权限依然独立受保护！
	_check(bool(hh.can_enter_room("room_clover_bed", "mochi")["ok"]), "unlocked private room allows housemate entry by default")
	var priv_item_off: Dictionary = hh.can_use_room_item("room_clover_bed", "private", "clover", "mochi", true, false)
	_check(not bool(priv_item_off["ok"]) and String(priv_item_off["reason"]) == "owner_offline", "private item inside unlocked room still blocks when owner offline")
	var priv_item_on: Dictionary = hh.can_use_room_item("room_clover_bed", "private", "clover", "mochi", true, true)
	_check(not bool(priv_item_on["ok"]) and String(priv_item_on["reason"]) == "owner_consent_required", "private item inside unlocked room requires owner consent")
	var hh_item_in_room: Dictionary = hh.can_use_room_item("room_clover_bed", "household", "clover", "mochi", true, false)
	_check(bool(hh_item_in_room["ok"]), "household shared item remains usable by housemate even if owner offline")

	# 2. 只有房间主人/玩家能给私人房间上锁
	var illegal_lock: Dictionary = hh.set_room_lock("room_clover_bed", "mochi", true)
	_check(not bool(illegal_lock["ok"]) and String(illegal_lock["reason"]) == "room_owner_required", "non-owner cannot lock clover's private room")
	var owner_lock: Dictionary = hh.set_room_lock("room_clover_bed", "clover", true)
	_check(bool(owner_lock["ok"]), "owner clover locks private room")
	_check(not bool(hh.can_enter_room("room_clover_bed", "mochi")["ok"]), "locked private room blocks uninvited housemate")
	_check(bool(hh.can_enter_room("room_clover_bed", "clover")["ok"]), "owner can enter own locked private room")
	_check(bool(hh.can_enter_room("room_clover_bed", "player")["ok"]), "player can enter locked room")

	# 授权访客后可进入
	hh.grant_room_visitor("room_clover_bed", "clover", "mochi")
	_check(bool(hh.can_enter_room("room_clover_bed", "mochi")["ok"]), "granted visitor can enter locked private room")

	# 3. 上锁的家庭共有客厅：同住者可进，外来陌生访客被挡
	_check(bool(hh.can_enter_room("room_living", "mochi")["ok"]), "locked household room allows island housemates")
	_check(not bool(hh.can_enter_room("room_living", "guest_fox")["ok"]), "locked household room blocks external guest")
	_check(bool(hh.can_enter_room("room_bakery", "guest_fox")["ok"]), "public bakery room welcomes external guest")


func _test_shared_meal_seats_and_latecomer_window() -> void:
	var ck = CookingAct.new(true)
	var sa = SharedAct.new()

	# 准备一份 3 人份胡萝卜浓汤
	var carrot: Dictionary = {
		"item_id": "item_c1",
		"kind": "ingredient",
		"owner_scope": "household",
		"owner_id": "clover",
		"state": {"species_id": "carrot"},
	}
	var st_c: Dictionary = ck.start_cooking({"actor_id": "clover", "recipe_id": "carrot_soup", "station_uid": "stove_s1", "cook_time_s": 1.0, "ingredients": [carrot]})
	var done_c: Dictionary = ck.advance_cooking(String(st_c["dish_id"]), 1.2)
	var soup_item: Dictionary = done_c["item"]
	_check(int((soup_item["state"] as Dictionary)["servings_left"]) == 3, "carrot_soup starts with 3 servings")

	# 发起共餐：3 把独立椅子，clover 在 t=10 开吃取走 1 份
	var meal_r: Dictionary = sa.create_activity({
		"kind": "shared_meal",
		"host_id": "clover",
		"scene_path": "res://starter_world/02_starter_cottage.json",
		"target_uid": "dining_table_01",
		"start_t": 10.0,
		"max_slots": 3,
		"available_seats": ["chair_01", "chair_02", "chair_03"],
	}, soup_item, ck)
	_check(bool(meal_r["ok"]), "shared_meal created cleanly")
	var aid: String = String(meal_r["activity_id"])
	_check(int((soup_item["state"] as Dictionary)["servings_left"]) == 2, "host clover takes 1 serving (2 left)")

	# t=20 与 t=40 发生在 mochi 到来之前
	sa.record_activity_event(aid, 20.0, "cook_serve", "clover", "端上了胡萝卜浓汤")
	sa.record_activity_event(aid, 40.0, "eat_solo", "clover", "先尝了一口浓汤")

	# mochi 在 t=100 开放加入共餐：自动取 1 份并坐到不重复的 chair_02！
	var join_m: Dictionary = sa.join_activity(aid, "mochi", 100.0, "diner", soup_item, ck)
	_check(bool(join_m["ok"]) and int(join_m["servings_taken"]) == 1, "latecomer mochi open-joins shared meal and takes 1 serving")
	_check(int((soup_item["state"] as Dictionary)["servings_left"]) == 1, "1 serving remains after mochi joins")
	var act_mid: Dictionary = sa.get_activity(aid)
	var seat_c: String = String((act_mid["seat_assignments"] as Dictionary)["clover"])
	var seat_m: String = String((act_mid["seat_assignments"] as Dictionary)["mochi"])
	_check(seat_c != seat_m and not seat_c.is_empty() and not seat_m.is_empty(), "clover (%s) and mochi (%s) sit in distinct seats" % [seat_c, seat_m])

	# t=120 共同事件；t=160 mochi 零成本先行离开；t=180 clover 后续事件
	sa.record_activity_event(aid, 120.0, "shared_chat", "mochi", "聊起今天的花园")
	sa.record_activity_event(aid, 150.0, "shared_toast", "clover", "一起举杯")
	var leave_m: Dictionary = sa.leave_activity(aid, "mochi", 160.0)
	_check(bool(leave_m["ok"]) and String(leave_m["freed_seat"]) == seat_m, "mochi leaves at zero cost and frees seat")
	sa.record_activity_event(aid, 180.0, "clean_up", "clover", "收拾餐桌")
	sa.end_activity(aid, 200.0)

	# 校验时间窗口与事件归属隔离：mochi 绝不继承 t=20/40 或 t=180！
	var wins: Dictionary = sa.get_participation_windows(aid)
	var m_wins: Array = wins["mochi"]
	_check(m_wins.size() == 1 and float((m_wins[0] as Dictionary)["start_t"]) == 100.0 and float((m_wins[0] as Dictionary)["end_t"]) == 160.0, "latecomer mochi records exact own participation window [100, 160]")
	var m_events: Array[Dictionary] = sa.get_scoped_events_for(aid, "mochi")
	_check(m_events.size() == 2, "mochi scoped events contain ONLY the 2 events inside [100, 160] (got %d)" % m_events.size())
	var c_events: Array[Dictionary] = sa.get_scoped_events_for(aid, "clover")
	_check(c_events.size() == 5, "host clover scoped events contain all 5 events")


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

	# 切换独处模式 -> 礼貌谢绝加入
	var solo_on: Dictionary = sa.set_solo_mode(aid, "clover", true)
	_check(bool(solo_on["ok"]) and int(solo_on["open_slots"]) == 0, "host can toggle solo_mode at zero cost")
	var blocked: Dictionary = sa.join_activity(aid, "mochi", 15.0)
	_check(not bool(blocked["ok"]) and String(blocked["reason"]) == "solo_mode", "solo_mode politely declines join")

	# 重新开放空位 -> 正常加入，随后全部离开自动结束活动
	sa.set_solo_mode(aid, "clover", false)
	var ok_join: Dictionary = sa.join_activity(aid, "mochi", 25.0)
	_check(bool(ok_join["ok"]), "re-opening slots restores open-join")
	sa.leave_activity(aid, "mochi", 40.0)
	var last_leave: Dictionary = sa.leave_activity(aid, "clover", 55.0)
	_check(bool(last_leave["ok"]) and bool(last_leave["activity_ended"]), "activity ends cleanly when last participant opts out")

	# 导出/导入往返
	var exported: Dictionary = sa.export_state()
	var sa2 = SharedAct.new()
	sa2.import_state(exported)
	_check(sa2.activities.size() == sa.activities.size(), "shared_activity export/import round-trip exact")
