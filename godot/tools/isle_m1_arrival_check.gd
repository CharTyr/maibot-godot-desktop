extends SceneTree
## M1 Arrival, Pockets, Clock, Rollover, Trees, Nook Miles & UI headless verification suite.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleDayRolloverScript = preload("res://scripts/isle/world/isle_day_rollover.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")

var _pass: int = 0
var _fail: int = 0


func _check(cond: bool, name_s: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("[PASS] %s" % name_s)
	else:
		_fail += 1
		push_error("[FAIL] %s :: %s" % [name_s, detail])


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_content_db()
	_test_clock_and_rollback()
	_test_pockets_and_wallet()
	_test_trees_and_rollover_35_days()
	_test_nook_miles_and_plus()
	_test_onboarding_day1_to_day2()
	_test_astra_security_and_forge_regressions()
	await _test_live_kernel_and_ui()
	await _test_manager_arrival()

	print("[SUMMARY] isle_m1_arrival_check: passed=%d failed=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _test_content_db() -> void:
	var db := IsleContentDBScript.new()
	_check(db.load_all(), "content_db_loads_all_json")
	_check(db.npcs.size() >= 14, "content_db_has_original_cast")
	_check(db.get_npc_name("steward_mai") == "麦叔", "original_steward_name_is_mai")
	# Ensure zero copyrighted Nintendo character names leaked into NPCs
	var has_nintendo := false
	for nid in db.npcs.keys():
		var nm := db.get_npc_name(String(nid))
		for bad in ["狸克", "豆狸", "粒狸", "西施惠", "傅达", "K.K."]:
			if bad in nm:
				has_nintendo = true
	_check(not has_nintendo, "zero_nintendo_character_names")
	_check(db.get_sell_price("fruit_apple", "fruit_apple") == 100, "native_fruit_sells_100")
	_check(db.get_sell_price("fruit_peach", "fruit_apple") == 500, "foreign_fruit_sells_500")
	_check(db.milestones.size() >= 16 and db.miles_plus_pool.size() >= 10, "miles_data_populated")


func _test_clock_and_rollback() -> void:
	var clk := IsleClockScript.new()
	# Local time: 2026-06-10 04:59:00 UTC+8 -> UTC = 2026-06-09 20:59:00
	var base_utc := Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 6, "day": 9, "hour": 20, "minute": 59, "second": 0})
	clk.initialize_fresh("north", base_utc)
	clk.timezone_offset_sec = 28800
	clk.last_day_key = clk.get_current_day_key()
	clk.high_water_day_key = clk.last_day_key
	var dk_before := clk.get_current_day_key()
	clk.sim_now_utc_override = base_utc + 120 # 05:01:00 local -> next game day!
	var ev := clk.evaluate_rollover()
	_check(int(ev["delta_days"]) == 1 and int(ev["current_day_key"]) == dk_before + 1, "clock_0500_rollover_boundary")
	clk.apply_rollover_evaluation(ev)
	_check(clk.get_season_id() == "summer", "north_june_is_summer")
	clk.hemisphere = "south"
	_check(clk.get_season_id() == "winter", "south_june_is_winter")
	# Simulate backward time jump
	clk.sim_now_utc_override = base_utc - 86400
	var ev_back := clk.evaluate_rollover()
	_check(bool(ev_back["rolled_back"]), "clock_detects_backward_rollback")
	clk.apply_rollover_evaluation(ev_back)
	_check(clk.clock_rollback_event_id == 1, "clock_rollback_event_id_bumped")


func _test_pockets_and_wallet() -> void:
	var db := IsleContentDBScript.new()
	db.load_all()
	var w := IsleWalletScript.new()
	var p := IslePocketsScript.new()
	p.setup(db, 20)
	_check(p.capacity == 20 and p.count_free_slots() == 20, "pockets_start_20_slots")
	var r1 := p.add_item("fruit_apple", 25)
	_check(bool(r1["ok"]) and p.count_item("fruit_apple") == 25 and p.count_used_slots() == 3, "fruit_stacks_by_10_into_3_slots")
	# Upgrade 20 -> 30 -> 40
	_check(p.upgrade_capacity(30) and p.upgrade_capacity(40) and p.capacity == 40, "pockets_upgrade_20_30_40")
	# Atomic replace when completely full (fill remaining 37 slots with branches)
	for _i in range(37):
		p.add_item("tree_branch", 30)
	_check(p.count_free_slots() == 0, "pockets_completely_full_40")
	_check(not p.can_add("camp_cot", 1), "full_pockets_rejects_extra_add")
	_check(p.can_replace_items({"tree_branch": 30}, [{"id": "camp_cot", "qty": 1}]), "astra_atomic_replace_allows_full_pocket_craft")
	# Failure on insufficient consume must leave state untouched
	var before_apples := p.count_item("fruit_apple")
	var bad_c := p.consume_items({"fruit_apple": 99})
	_check(not bool(bad_c["ok"]) and p.count_item("fruit_apple") == before_apples, "consume_failure_zero_mutation")
	# Bell bag splitting & opening
	p.remove_slot(39, 30) # free 1 slot
	w.add_pocket_bells(15000)
	var sp := p.split_bells_bag(10000, w)
	_check(bool(sp["ok"]) and w.pocket_bells == 5000 and p.count_item("bells_bag_10000") == 1, "bells_bag_10k_split_ok")
	var bag_slot := -1
	for i in range(p.capacity):
		if String(p.get_slot(i).get("id", "")) == "bells_bag_10000":
			bag_slot = i
			break
	var op := p.open_bells_bag(bag_slot, w)
	_check(bool(op["ok"]) and w.pocket_bells == 15000, "bells_bag_open_restores_wallet")
	# Sorting merges partial stacks
	p.split_one(0)
	var before_used := p.count_used_slots()
	p.sort_pockets()
	_check(p.count_used_slots() <= before_used, "sort_pockets_merges_cleanly")


func _test_trees_and_rollover_35_days() -> void:
	var db := IsleContentDBScript.new()
	db.load_all()
	var tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm, 20260501, 0, "north", "测试岛")
	var w := IsleWalletScript.new()
	var s := IsleStaminaScript.new()
	var p := IslePocketsScript.new()
	p.setup(db, 40)
	var m := IsleNookMilesScript.new()
	m.setup(db)
	var tr := IsleTreesScript.new()
	tr.setup(db, tm, p, w, s, m)
	tr.native_fruit = "fruit_apple"
	for pid_k in tm.placements.keys():
		var pd: Dictionary = tm.placements[pid_k] as Dictionary
		if IsleTreesScript.is_fruit_tree(pd):
			pd["fruit_id"] = "fruit_apple"
			pd["fruit_count"] = 3
			tm.placements[pid_k] = pd
	tr.roll_daily_tree_secrets(100, 20260501)
	_check(tr.daily_furniture_trees.size() == 2 and tr.daily_wasp_trees.size() == 5 and tr.daily_coin_trees.size() == 10, "daily_tree_secrets_exact_2_5_10")

	# Shake a fruit tree -> drops up to 3 fruits & regrows on day 103
	var f_cell := Vector2i(-1, -1)
	var f_pid := ""
	for pid_k in tm.placements.keys():
		var pd: Dictionary = tm.placements[pid_k] as Dictionary
		if IsleTreesScript.is_fruit_tree(pd):
			f_cell = Vector2i(int(pd["cx"]), int(pd["cz"]))
			f_pid = String(pid_k)
			break
	var sh := tr.shake_tree_at(f_cell.x, f_cell.y, 100, 20260501)
	_check(bool(sh["ok"]) and String(sh["outcome"]) == "fruit" and (sh["spawned"] as Array).size() >= 1, "shake_fruit_tree_drops_fruit")
	# Pick up dropped fruit and eat it for stamina!
	var first_drop: Dictionary = (sh["spawned"] as Array)[0] as Dictionary
	var pk := tr.pickup_at(int(first_drop["cx"]), int(first_drop["cz"]))
	_check(bool(pk["ok"]) and p.count_item("fruit_apple") == 1, "pickup_dropped_fruit_ok")
	var eat_r := tr.eat_from_pocket(0)
	_check(bool(eat_r["ok"]) and s.current == 1, "eat_fruit_grants_stamina_1")

	# 35-day fast-forward rollover soak!
	var clk := IsleClockScript.new()
	clk.initialize_fresh("north", 1780000000)
	clk.last_day_key = 100
	clk.high_water_day_key = 100
	var sim_days: Array[int] = []
	for d in range(106, 136):
		sim_days.append(d)
	var ev35 := {"local_sec": clk.get_local_unix_sec() + 35 * 86400, "current_day_key": 135, "delta_days": 35, "sim_day_keys": sim_days, "skipped_excess_days": 5, "rolled_back": false}
	var r35 := IsleDayRolloverScript.apply_rollover_days(clk, tm, tr, m, db, 20260501, ev35)
	_check(int(r35["days_processed"]) == 30 and int(r35["skipped_excess_days"]) == 5, "rollover_35_days_splits_30_plus_5")
	var weed_cnt := 0
	var shell_cnt := 0
	for pv in tm.placements.values():
		var kd := String((pv as Dictionary).get("kind", ""))
		if kd == "weed": weed_cnt += 1
		elif kd == "shell": shell_cnt += 1
	_check(weed_cnt <= IsleDayRolloverScript.MAX_WEEDS, "weeds_strictly_capped_at_150", "weeds=%d" % weed_cnt)
	_check(shell_cnt >= 6 and shell_cnt <= IsleDayRolloverScript.MAX_BEACH_SHELLS, "beach_shells_replenished", "shells=%d" % shell_cnt)
	_check(int((tm.placements[f_pid] as Dictionary).get("fruit_count", 0)) == 3, "fruit_regrew_after_3_days")


func _test_nook_miles_and_plus() -> void:
	var db := IsleContentDBScript.new()
	db.load_all()
	var w := IsleWalletScript.new()
	var m := IsleNookMilesScript.new()
	m.setup(db)
	m.refresh_daily_plus_cards(200, 9999)
	_check(m.active_plus_cards.size() == 3 and int((m.active_plus_cards[0] as Dictionary)["mult"]) == 1, "miles_plus_3_cards_no_multiplier")
	# Complete slot 0 task and claim in-place (no card refill!)
	var c0 := m.active_plus_cards[0] as Dictionary
	var c0_id := String(c0["id"])
	m.record_stat(String(c0["stat"]), int(c0["target"]))
	_check(m.can_claim_plus_card(0), "miles_plus_slot0_claimable")
	var cl0 := m.claim_plus_card(0, w, 9999)
	_check(bool(cl0["ok"]) and w.miles == int(c0["reward"]) and int(cl0["bonus_reward"]) == 0, "miles_plus_flat_200_reward_exact")
	_check(m.is_plus_card_claimed(0) and String((m.active_plus_cards[0] as Dictionary)["id"]) == c0_id and not m.can_claim_plus_card(0), "miles_plus_claims_in_place_without_refill")
	# Complete remaining 2 cards -> triggers +100 full-clear tail bonus (3 * 200 + 100 = 700 印记)
	for si in [1, 2]:
		var ci := m.active_plus_cards[si] as Dictionary
		m.record_stat(String(ci["stat"]), int(ci["target"]))
		var cli := m.claim_plus_card(si, w, 9999)
		if si == 2:
			_check(bool(cli["ok"]) and int(cli["bonus_reward"]) == 100 and m.plus_bonus_claimed and w.miles == 700, "miles_plus_3_clear_grants_100_tail_bonus")
	# Claim milestone tier & unlock passport title
	m.record_stat("weeds_picked", 5)
	_check(m.can_claim_tier("ms_weeds", 0), "milestone_tier0_claimable")
	var cm := m.claim_milestone_tier("ms_weeds", 0, w, "6/10")
	_check(bool(cm["ok"]) and m.unlocked_prefixes.has("爱整洁的"), "milestone_claim_unlocks_title_word")
	# Auto-archive unclaimed notes + stamps on next day + Pomodoro 25m focus session (+300 印记 & ms_focus_companion)
	m.refresh_daily_plus_cards(201, 9999)
	for si2 in range(m.active_plus_cards.size()):
		var ci2 := m.active_plus_cards[si2] as Dictionary
		m.record_stat(String(ci2["stat"]), int(ci2["target"]))
	var pre_arch := w.miles
	var arch := m.auto_archive_unclaimed(w, "6/11")
	_check(bool(arch.get("ok", false)) and int(arch.get("plus_claimed", 0)) == 3 and int(arch.get("bonus_reward", 0)) == 100 and w.miles >= pre_arch + 700, "miles_auto_archive_settles_daily_notes_and_bonus")
	var m_f := IsleNookMilesScript.new()
	m_f.setup(db)
	var w_f := IsleWalletScript.new()
	var st_f := m_f.start_focus(25)
	_check(bool(st_f.get("ok", false)) and m_f.focus_active and m_f.focus_target_sec == 1500, "pomodoro_focus_25m_starts")
	var rdy_f := m_f.tick_focus(1500.0, false)
	var cmp_f := m_f.complete_focus(w_f, 201)
	_check(rdy_f and bool(cmp_f.get("ok", false)) and not m_f.focus_active and int(cmp_f.get("reward", 0)) == 300 and m_f.get_stat("focus_sessions_completed") == 1 and m_f.get_stat("focus_minutes_total") == 25 and m_f.can_claim_tier("ms_focus_companion", 0), "pomodoro_focus_25m_completes_and_unlocks_stamp")


func _test_onboarding_day1_to_day2() -> void:
	var db := IsleContentDBScript.new()
	db.load_all()
	var tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm, 20260501, 1, "south", "微光屿")
	var w := IsleWalletScript.new()
	var p := IslePocketsScript.new()
	p.setup(db, 20)
	var m := IsleNookMilesScript.new()
	m.setup(db)
	var onb := IsleOnboardingScript.new()
	_check(onb.phase == IsleOnboardingScript.PHASE_CHECKIN, "onboarding_starts_in_checkin")
	onb.complete_checkin("麦麦", "clover", "south", 1, "2026-12-17", "fruit_peach")
	_check(onb.phase == IsleOnboardingScript.PHASE_LANDED_DOCK, "onboarding_moves_to_landed_dock")
	onb.finish_plaza_briefing(p, tm)
	_check(onb.phase == IsleOnboardingScript.PHASE_PITCH_TENT and p.count_item("camp_tent_kit") == 1, "briefing_gives_tent_kit")
	_check(onb.villager_tent_cells.size() == 2, "two_starter_villager_tents_placed")
	# Find valid tent spot & pitch
	var po := tm.get_plaza_origin()
	var spot := Vector2i(-1, -1)
	for dz in range(-8, 12):
		for dx in range(-12, 16):
			if IsleOnboardingScript.can_pitch_tent_at(tm, po.x + dx, po.y + dz):
				spot = Vector2i(po.x + dx, po.y + dz)
				break
		if spot.x >= 0:
			break
	var pr := onb.pitch_player_tent(tm, p, m, spot.x, spot.y)
	_check(bool(pr["ok"]) and onb.phase == IsleOnboardingScript.PHASE_GATHER_CAMPFIRE and p.count_item("camp_cot") == 1, "pitch_tent_gives_cot_and_advances")
	# Deliver 10 branches + 6 native fruits
	p.add_item("tree_branch", 10)
	p.add_item("fruit_peach", 6)
	var dr := onb.deliver_campfire_supplies(p)
	_check(bool(dr["ok"]) and onb.phase == IsleOnboardingScript.PHASE_NAMING_CEREMONY and p.count_item("tree_branch") == 0, "campfire_delivery_consumes_supplies")
	onb.complete_naming_ceremony("星海湾", m)
	_check(onb.phase == IsleOnboardingScript.PHASE_DAY1_SLEEP and onb.island_name == "星海湾", "naming_ceremony_sets_island_name")
	var wr := onb.wake_up_day2(w)
	_check(bool(wr["ok"]) and onb.phase == IsleOnboardingScript.PHASE_ACTIVE and onb.phone_unlocked and onb.is_app_unlocked("nook_miles"), "day2_unlocks_phone_and_apps")


func _test_live_kernel_and_ui() -> void:
	# 1. Default boot (no --isle-layout) starts in PHASE_CHECKIN with onboarding UI visible!
	var k_new := IsleKernelScript.new()
	root.add_child(k_new)
	var r_new := k_new.boot(null, PackedStringArray(["--volatile-world"]))
	_check(bool(r_new.get("ok", false)) and k_new.onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN, "default_boot_starts_in_checkin")
	_check(k_new.ui_root.onboarding_ui.visible, "onboarding_ui_visible_on_fresh_boot")
	k_new.queue_free()
	await process_frame

	# 2. Active boot with full UI bounds verification at BOTH 1320x828 and 540x360!
	var k := IsleKernelScript.new()
	root.add_child(k)
	var r := k.boot(null, PackedStringArray(["--isle", "--volatile-world", "--isle-layout=0", "--isle-hemi=south"]))
	_check(bool(r.get("ok", false)) and k.onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE, "active_boot_reaches_day2_active")
	k.pockets.upgrade_capacity(40)
	for sz in [Vector2(1320, 828), Vector2(540, 360)]:
		k.ui_root.pocket_modal.size = sz
		k.ui_root.pocket_modal.open_modal()
		var pr: Rect2 = k.ui_root.pocket_modal._panel_rect
		_check(pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= sz.x and pr.end.y <= sz.y, "pocket_40_fits_%dx%d" % [int(sz.x), int(sz.y)], str(pr))
		k.ui_root.pocket_modal.close_modal()

		k.ui_root.nook_phone.size = sz
		k.ui_root.nook_phone.open_phone()
		var phr: Rect2 = k.ui_root.nook_phone._phone_rect
		_check(phr.position.x >= 0.0 and phr.position.y >= 0.0 and phr.end.x <= sz.x and phr.end.y <= sz.y, "phone_fits_%dx%d" % [int(sz.x), int(sz.y)], str(phr))
		# Symmetric DS Lite proportions: upper & lower screens match exact width, bottom bar keeps only centered chat button!
		var top_l: Rect2 = k.ui_root.nook_phone._top_lcd
		var bot_l: Rect2 = k.ui_root.nook_phone._bot_lcd
		var chat_p: Rect2 = k.ui_root.nook_phone._pill_chat_rect
		var bot_s: Rect2 = k.ui_root.nook_phone._bot_shell
		var sym_ok: bool = (
			absf(top_l.size.x - bot_l.size.x) <= 0.5
			and chat_p.has_area()
			and chat_p.position.y >= bot_l.end.y
			and bot_s.encloses(chat_p)
			and absf(chat_p.get_center().x - bot_l.get_center().x) <= 1.5
			and not (k.ui_root.nook_phone._pill_miles_rect as Rect2).has_area()
			and not (k.ui_root.nook_phone._pill_mute_rect as Rect2).has_area()
			and not (k.ui_root.nook_phone._pill_close_rect as Rect2).has_area()
		)
		_check(sym_ok, "ds_handheld_symmetric_and_disjoint_%dx%d" % [int(sz.x), int(sz.y)])
		k.ui_root.nook_phone.close_phone()

		k.ui_root.miles_modal.size = sz
		k.ui_root.miles_modal.open_modal()
		var mr: Rect2 = k.ui_root.miles_modal._panel_rect
		_check(mr.position.x >= 0.0 and mr.position.y >= 0.0 and mr.end.x <= sz.x and mr.end.y <= sz.y, "miles_fits_%dx%d" % [int(sz.x), int(sz.y)], str(mr))
		k.ui_root.miles_modal.close_modal()

		k.ui_root.map_modal.size = sz
		k.ui_root.map_modal.open_modal(Vector2i(56, 60))
		var mapr: Rect2 = k.ui_root.map_modal._panel_rect
		_check(mapr.position.x >= 0.0 and mapr.position.y >= 0.0 and mapr.end.x <= sz.x and mapr.end.y <= sz.y, "map_fits_%dx%d" % [int(sz.x), int(sz.y)], str(mapr))
		k.ui_root.map_modal.close_modal()

		k.ui_root.passport_modal.size = sz
		k.ui_root.passport_modal.open_modal()
		var psr: Rect2 = k.ui_root.passport_modal._panel_rect
		_check(psr.position.x >= 0.0 and psr.position.y >= 0.0 and psr.end.x <= sz.x and psr.end.y <= sz.y, "passport_fits_%dx%d" % [int(sz.x), int(sz.y)], str(psr))
		k.ui_root.passport_modal.close_modal()

	# Verify DS handheld fits cleanly at intermediate 800x500 window too (P2-E)!
	k.ui_root.nook_phone.size = Vector2(800, 500)
	k.ui_root.nook_phone.open_phone()
	var phr800: Rect2 = k.ui_root.nook_phone._phone_rect
	_check(phr800.position.x >= 0.0 and phr800.position.y >= 0.0 and phr800.end.x <= 800.0 and phr800.end.y <= 500.0, "ds_handheld_fits_800x500", str(phr800))
	k.ui_root.nook_phone.close_phone()

	k.queue_free()
	await process_frame


func _test_astra_security_and_forge_regressions() -> void:
	var db := IsleContentDBScript.new()
	db.load_all()

	# 1. P0-01: IsleSave rejects missing payload_checksum
	var tmp_dir := OS.get_user_data_dir().path_join("isle_m1_astra_test_%d" % Time.get_ticks_usec())
	var sv := IsleSaveScript.new(tmp_dir)
	var bad_path: String = sv.primary_path("corrupt_no_cs")
	DirAccess.make_dir_recursive_absolute(bad_path.get_base_dir())
	var fa := FileAccess.open(bad_path, FileAccess.WRITE)
	fa.store_string(JSON.stringify({"schema": "mai_valley_isle", "version": 1, "generation": 1, "world": {}}))
	fa.close()
	var rd: Dictionary = sv.open_slot("corrupt_no_cs")
	_check(not bool(rd.get("ok", false)) and String(rd.get("reason", "")) == "missing_checksum", "astra_p0_missing_checksum_rejected")

	# 2. P0-01: Corrupt existing save missing landmarks/modules MUST NOT be overwritten (byte-for-byte disk check!)
	var bad_valid: Dictionary = sv.save_slot_atomic("corrupt_no_lm", {"world_seed": 7, "op_seq": 1, "modules": {"tile_map": {"landmarks": {}}}}, 1)
	_check(bool(bad_valid.get("ok", false)), "astra_p0_wrote_corrupt_no_lm")
	var raw_before_bytes := FileAccess.get_file_as_bytes(sv.primary_path("corrupt_no_lm"))
	var k_bad := IsleKernelScript.new()
	var br := k_bad.boot(null, PackedStringArray(["--isle-slot=corrupt_no_lm"]), tmp_dir)
	var raw_after_bytes := FileAccess.get_file_as_bytes(sv.primary_path("corrupt_no_lm"))
	_check(not bool(br.get("ok", false)) and k_bad.session.read_only and raw_before_bytes == raw_after_bytes, "astra_p0_corrupt_save_not_overwritten_exact_bytes")
	k_bad.shutdown_kernel()
	k_bad.free()

	# 2b. P0-01: Existing save with valid landmarks BUT missing onboarding module MUST be rejected & locked read-only!
	var tm_ok := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm_ok, 99, 0, "north", "原岛")
	var partial_mods := {
		"tile_map": tm_ok.export_state(),
		"clock": IsleClockScript.new().to_dict(),
		"wallet": IsleWalletScript.new().to_dict(),
		"stamina": IsleStaminaScript.new().to_dict(),
		"pockets": IslePocketsScript.new().to_dict(),
		"trees": IsleTreesScript.new().to_dict(),
		"nook_miles": IsleNookMilesScript.new().to_dict(),
	}
	sv.save_slot_atomic("missing_onb", {"world_seed": 99, "world_revision": 1, "next_seq": 1, "modules": partial_mods}, 1)
	var raw_onb_before := FileAccess.get_file_as_bytes(sv.primary_path("missing_onb"))
	var k_no_onb := IsleKernelScript.new()
	var br_onb := k_no_onb.boot(null, PackedStringArray(["--isle-slot=missing_onb"]), tmp_dir)
	_check(not bool(br_onb.get("ok", false)) and String(br_onb.get("reason", "")) == "corrupt_missing_module" and FileAccess.get_file_as_bytes(sv.primary_path("missing_onb")) == raw_onb_before, "astra_p0_missing_onboarding_module_rejected_and_preserved")
	k_no_onb.shutdown_kernel()
	k_no_onb.free()

	# 2c. P0-02: Runtime disk corruption during active session refuses overwrite & preserves disk bytes!
	var k_rt := IsleKernelScript.new()
	root.add_child(k_rt)
	var rt_boot := k_rt.boot(null, PackedStringArray(["--isle-slot=rt_corrupt_slot", "--isle-layout=0"]), tmp_dir)
	_check(bool(rt_boot.get("ok", false)), "astra_p0_rt_slot_boot_ok")
	k_rt.session.commit_op("player", "deferred", func() -> Dictionary:
		k_rt.wallet.add_pocket_bells(1)
		return {"ok": true}
	, "", {}, true)
	_check(k_rt.session.dirty_unflushed, "deferred progress pending before corruption")
	var rt_path := sv.primary_path("rt_corrupt_slot")
	var corrupt_txt := "{runtime_disk_corruption_do_not_overwrite"
	var cf := FileAccess.open(rt_path, FileAccess.WRITE)
	cf.store_string(corrupt_txt)
	cf.close()
	var rt_commit := k_rt.session.commit_op("player", "mutate_after_corrupt", func() -> Dictionary:
		k_rt.wallet.add_pocket_bells(500)
		return {"ok": true}
	)
	_check(not bool(rt_commit.get("ok", false)) and String(rt_commit.get("reason", "")) == "primary_corrupted_on_disk_refuse_overwrite" and FileAccess.get_file_as_string(rt_path) == corrupt_txt and k_rt.session.read_only, "astra_p0_runtime_disk_corruption_refuses_overwrite")
	_check(k_rt.flush_for_quit().get("reason") == "dirty_state_blocked" and k_rt.request_return_to_startup().get("reason") == "dirty_state_blocked" and k_rt.session.dirty_unflushed, "dirty read-only slot blocks exit and title")
	k_rt.queue_free()

	# 3. P1-01 & P0-01: Cross-05:00 checkin keeps days_visited==0 BEFORE checkin, settles Day-1 ONCE (==1) AFTER, and repeat checkin keeps 100% full canonical world checksum intact!
	var k_norm := IsleKernelScript.new()
	root.add_child(k_norm)
	k_norm.boot(null, PackedStringArray(["--volatile-world"]))
	k_norm.clock.sim_now_utc_override = k_norm.clock.get_now_utc_sec() + 86400 * 2
	k_norm.check_and_apply_day_rollover()
	_check(k_norm.nook_miles.get_stat("days_visited") == 0, "astra_p1_pre_checkin_rollover_paused_zero_days")
	k_norm._on_checkin_completed("麦麦", "clover", "south", 0)
	_check(k_norm.nook_miles.get_stat("days_visited") == 1, "astra_p1_cross_day_checkin_single_rollover", "days=%d" % k_norm.nook_miles.get_stat("days_visited"))
	var full_hash_before: String = IsleSaveScript.canonical_checksum(k_norm.session.export_world_dict())
	k_norm._on_checkin_completed("入侵", "clover", "north", 3)
	var full_hash_after: String = IsleSaveScript.canonical_checksum(k_norm.session.export_world_dict())
	_check(full_hash_before == full_hash_after, "astra_p0_repeat_checkin_zero_mutation_full_canonical_digest")
	# Read-only failure on naming keeps onboarding UI open for retry (P1-04)
	k_norm.ui_root.onboarding_ui.open_naming("MaiValley")
	k_norm.session.read_only = true
	k_norm.ui_root.onboarding_ui._on_next()
	_check(k_norm.ui_root.onboarding_ui.visible, "astra_p1_failed_commit_keeps_onboarding_ui_open")
	# P1-D: Headless / unavailable viewport photo (without _test_force_photo_fail) does NOT increment photos_taken!
	k_norm.session.read_only = false
	k_norm._test_force_photo_fail = false
	var p_before := k_norm.nook_miles.get_stat("photos_taken")
	k_norm._on_phone_app("camera")
	_check(k_norm.nook_miles.get_stat("photos_taken") == p_before, "astra_p1_headless_photo_zero_stat_increment")
	k_norm.queue_free()

	# 3b. P0-A: Milestone claim persists cleanly across save/load roundtrip AND failed transaction rollback (ZERO double-claim!)
	var k_ms := IsleKernelScript.new()
	root.add_child(k_ms)
	k_ms.boot(null, PackedStringArray(["--isle-slot=ms_roundtrip", "--isle-layout=0"]), tmp_dir)
	var ms_claim := k_ms.session.commit_op("player", "claim_weeds_tier0", func() -> Dictionary:
		k_ms.nook_miles.record_stat("weeds_picked", 5)
		return k_ms.nook_miles.claim_milestone_tier("ms_weeds", 0, k_ms.wallet, "6/10")
	)
	_check(bool(ms_claim.get("ok", false)) and k_ms.nook_miles.is_tier_claimed("ms_weeds", 0) and k_ms.nook_miles.unlocked_prefixes.has("爱整洁的"), "astra_p0a_milestone_claimed_and_title_unlocked")
	# Trigger a rolled-back transaction -> claimed tier & unlocked title MUST remain intact!
	var fail_tx := k_ms.session.commit_op("player", "force_rollback", func() -> Dictionary:
		return {"ok": false, "reason": "forced"}
	)
	_check(not bool(fail_tx.get("ok", true)) and k_ms.nook_miles.is_tier_claimed("ms_weeds", 0) and not k_ms.nook_miles.can_claim_tier("ms_weeds", 0) and k_ms.nook_miles.unlocked_prefixes.has("爱整洁的"), "astra_p0a_rollback_preserves_claimed_milestone_and_title")
	k_ms.queue_free()
	# Reopen from disk -> claimed tier & 4 default titles + unlocked title MUST survive!
	var k_ms2 := IsleKernelScript.new()
	root.add_child(k_ms2)
	var ms2_b := k_ms2.boot(null, PackedStringArray(["--isle-slot=ms_roundtrip"]), tmp_dir)
	_check(bool(ms2_b.get("ok", false)) and k_ms2.nook_miles.is_tier_claimed("ms_weeds", 0) and not k_ms2.nook_miles.can_claim_tier("ms_weeds", 0) and k_ms2.nook_miles.unlocked_prefixes.has("爱整洁的") and k_ms2.nook_miles.unlocked_prefixes.has("悠闲的"), "astra_p0a_disk_reload_preserves_milestone_titles_and_blocks_reclaim")

	# 3c. P0-B: Runtime missing primary AND external generation mismatch on disk refuse overwrite & lock read-only!
	var ms_path := sv.primary_path("ms_roundtrip")
	var orig_env := sv.parse_and_validate_file(ms_path)
	var bumped := sv.save_slot_atomic("ms_roundtrip", orig_env["world"] as Dictionary, int(orig_env["generation"]) + 5, -1)
	_check(bool(bumped.get("ok", false)), "astra_p0b_simulated_external_gen_bump")
	var gen_mm := k_ms2.session.commit_op("player", "after_gen_mismatch", func() -> Dictionary:
		k_ms2.wallet.add_pocket_bells(10)
		return {"ok": true}
	)
	_check(not bool(gen_mm.get("ok", true)) and String(gen_mm.get("reason", "")) == "primary_generation_mismatch_on_disk" and k_ms2.session.read_only, "astra_p0b_generation_mismatch_refuses_overwrite")
	k_ms2.session.read_only = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ms_path))
	var miss_c := k_ms2.session.commit_op("player", "after_primary_deleted", func() -> Dictionary:
		k_ms2.wallet.add_pocket_bells(10)
		return {"ok": true}
	)
	_check(not bool(miss_c.get("ok", true)) and String(miss_c.get("reason", "")) == "primary_missing_on_disk_refuse_overwrite" and k_ms2.session.read_only and not FileAccess.file_exists(ms_path), "astra_p0b_runtime_missing_primary_refuses_overwrite")
	k_ms2.queue_free()

	# 3d. P0-C: Dedicated full-module landmark/terrain/phase consistency rejections!
	var tm_bad := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm_bad, 88, 0, "north", "一致测")
	var k_tpl := IsleKernelScript.new()
	k_tpl.boot(null, PackedStringArray(["--volatile-world"]), tmp_dir)
	var base_mods: Dictionary = (k_tpl.session.export_world_dict().get("modules", {}) as Dictionary).duplicate(true)
	k_tpl.shutdown_kernel()
	k_tpl.free()
	base_mods["tile_map"] = tm_bad.export_state()
	base_mods["onboarding"] = IsleOnboardingScript.new().to_dict()
	# Case 1: Out-of-bounds plaza_origin with all 8 modules present
	var m_oob := base_mods.duplicate(true)
	(m_oob["tile_map"] as Dictionary)["landmarks"] = {"plaza_origin": [999, 999], "airport_tile": [56, 86]}
	sv.save_slot_atomic("bad_lm_oob", {"world_seed": 88, "world_revision": 1, "next_seq": 1, "modules": m_oob}, 1)
	var k_oob := IsleKernelScript.new()
	var br_oob := k_oob.boot(null, PackedStringArray(["--isle-slot=bad_lm_oob"]), tmp_dir)
	_check(not bool(br_oob.get("ok", false)) and k_oob.session.read_only, "astra_p0c_oob_landmark_rejected_with_all_modules")
	k_oob.shutdown_kernel()
	k_oob.free()
	# Case 2: PHASE_ACTIVE without player_tent placement on map OR phone_unlocked=false
	var m_act := base_mods.duplicate(true)
	(m_act["onboarding"] as Dictionary)["phase"] = IsleOnboardingScript.PHASE_ACTIVE
	(m_act["onboarding"] as Dictionary)["phone_unlocked"] = true
	(m_act["onboarding"] as Dictionary)["player_tent_cell"] = [40, 40]
	sv.save_slot_atomic("bad_active_notent", {"world_seed": 88, "world_revision": 1, "next_seq": 1, "modules": m_act}, 1)
	var k_ant := IsleKernelScript.new()
	var br_ant := k_ant.boot(null, PackedStringArray(["--isle-slot=bad_active_notent"]), tmp_dir)
	_check(not bool(br_ant.get("ok", false)) and String(br_ant.get("reason", "")) == "corrupt_missing_player_tent_placement" and k_ant.session.read_only, "astra_p0c_active_missing_tent_rejected")
	k_ant.shutdown_kernel()
	k_ant.free()
	# Case 3: PHASE_PITCH_TENT without camp_tent_kit in pockets
	var m_pt := base_mods.duplicate(true)
	(m_pt["onboarding"] as Dictionary)["phase"] = IsleOnboardingScript.PHASE_PITCH_TENT
	sv.save_slot_atomic("bad_pitch_nokit", {"world_seed": 88, "world_revision": 1, "next_seq": 1, "modules": m_pt}, 1)
	var k_pnk := IsleKernelScript.new()
	var br_pnk := k_pnk.boot(null, PackedStringArray(["--isle-slot=bad_pitch_nokit"]), tmp_dir)
	_check(not bool(br_pnk.get("ok", false)) and String(br_pnk.get("reason", "")) == "corrupt_pitch_tent_missing_kit" and k_pnk.session.read_only, "astra_p0c_pitch_tent_missing_kit_rejected")
	k_pnk.shutdown_kernel()
	k_pnk.free()
	# Case 4: Negative generation rejected by IsleSave.parse_and_validate_file (P0-B)
	var neg_path: String = sv.primary_path("neg_gen")
	DirAccess.make_dir_recursive_absolute(neg_path.get_base_dir())
	var neg_env := IsleSaveScript.build_envelope({"world_seed": 88, "modules": base_mods}, -3, 1)
	var fn := FileAccess.open(neg_path, FileAccess.WRITE)
	fn.store_string(JSON.stringify(neg_env))
	fn.close()
	var neg_rd := sv.open_slot("neg_gen")
	_check(not bool(neg_rd.get("ok", true)) and String(neg_rd.get("reason", "")) == "invalid_generation", "astra_p0b_negative_generation_rejected")
	# Case 5: Tent at cz=93 (with matching placement; entrance cz+3=96 OOB) + LANDED_DOCK illegal tent/coord rejected (P0-C)
	var m_cz93 := base_mods.duplicate(true)
	(m_cz93["onboarding"] as Dictionary)["phase"] = IsleOnboardingScript.PHASE_ACTIVE
	(m_cz93["onboarding"] as Dictionary)["phone_unlocked"] = true
	(m_cz93["onboarding"] as Dictionary)["player_tent_cell"] = [40, 93]
	((m_cz93["tile_map"] as Dictionary)["placements"] as Dictionary)["pt_cz93"] = {"id": "pt_cz93", "kind": "player_tent", "cx": 40, "cz": 93, "w": 3, "h": 3}
	sv.save_slot_atomic("bad_tent_cz93", {"world_seed": 88, "world_revision": 1, "next_seq": 1, "modules": m_cz93}, 1)
	var k_cz93 := IsleKernelScript.new()
	var br_cz93 := k_cz93.boot(null, PackedStringArray(["--isle-slot=bad_tent_cz93"]), tmp_dir)
	var cz93_errs: Array = br_cz93.get("errors", []) as Array
	_check(not bool(br_cz93.get("ok", true)) and String(br_cz93.get("reason", "")) == "corrupt_module_validation_failed" and cz93_errs.has("onboarding:invalid_player_tent_cell_after_pitch") and k_cz93.session.read_only, "astra_p0c_tent_entrance_cz96_oob_rejected")
	k_cz93.shutdown_kernel()
	k_cz93.free()
	var m_ld := base_mods.duplicate(true)
	(m_ld["onboarding"] as Dictionary)["phase"] = IsleOnboardingScript.PHASE_LANDED_DOCK
	((m_ld["tile_map"] as Dictionary)["placements"] as Dictionary)["pt_illegal"] = {"id": "pt_illegal", "kind": "player_tent", "cx": 40, "cz": 40, "w": 3, "h": 3}
	sv.save_slot_atomic("bad_landed_tent", {"world_seed": 88, "world_revision": 1, "next_seq": 1, "modules": m_ld}, 1)
	var k_ld := IsleKernelScript.new()
	var br_ld := k_ld.boot(null, PackedStringArray(["--isle-slot=bad_landed_tent"]), tmp_dir)
	_check(not bool(br_ld.get("ok", true)) and String(br_ld.get("reason", "")) == "corrupt_landed_dock_unexpected_tent" and k_ld.session.read_only, "astra_p0c_landed_dock_unexpected_tent_rejected")
	k_ld.shutdown_kernel()
	k_ld.free()
	var m_ld_neg := base_mods.duplicate(true)
	(m_ld_neg["onboarding"] as Dictionary)["phase"] = IsleOnboardingScript.PHASE_LANDED_DOCK
	(m_ld_neg["onboarding"] as Dictionary)["player_tent_cell"] = [-1, 40]
	sv.save_slot_atomic("bad_landed_negx", {"world_seed": 88, "world_revision": 1, "next_seq": 1, "modules": m_ld_neg}, 1)
	var k_ld_neg := IsleKernelScript.new()
	var br_ld_neg := k_ld_neg.boot(null, PackedStringArray(["--isle-slot=bad_landed_negx"]), tmp_dir)
	_check(not bool(br_ld_neg.get("ok", true)) and String(br_ld_neg.get("reason", "")) == "corrupt_landed_dock_unexpected_tent" and k_ld_neg.session.read_only, "astra_p0c_landed_dock_negx_coord_rejected")
	k_ld_neg.shutdown_kernel()
	k_ld_neg.free()

	# 4. P1-02: Clock rollback NEVER refreshes x5 (slot 0) OR x2 (slot 1), nor on restoring to high-water day!
	var clk := IsleClockScript.new()
	var base_utc := Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 6, "day": 10, "hour": 10, "minute": 0, "second": 0})
	clk.initialize_fresh("north", base_utc)
	var tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm, 777, 0, "north", "回拨测")
	var w := IsleWalletScript.new()
	var s := IsleStaminaScript.new()
	var p := IslePocketsScript.new()
	p.setup(db, 20)
	var nm := IsleNookMilesScript.new()
	nm.setup(db)
	var tr := IsleTreesScript.new()
	tr.setup(db, tm, p, w, s, nm)
	nm.refresh_daily_plus_cards(clk.get_current_day_key(), 777)
	var c0 := nm.active_plus_cards[0] as Dictionary
	var c1 := nm.active_plus_cards[1] as Dictionary
	nm.record_stat(String(c0["stat"]), int(c0["target"]))
	nm.record_stat(String(c1["stat"]), int(c1["target"]))
	nm.claim_plus_card(0, w, 777)
	nm.claim_plus_card(1, w, 777)
	_check(nm.is_plus_card_claimed(0) and nm.is_plus_card_claimed(1), "astra_p1_plus_slot0_and_slot1_claimed_in_place")
	clk.sim_now_utc_override = base_utc - 86400 * 2
	IsleDayRolloverScript.apply_rollover_days(clk, tm, tr, nm, db, 777, clk.evaluate_rollover())
	_check(nm.is_plus_card_claimed(0) and nm.is_plus_card_claimed(1), "astra_p1_rollback_does_not_redeal_claimed_notes")
	clk.sim_now_utc_override = base_utc # Restore back to original high-water day
	IsleDayRolloverScript.apply_rollover_days(clk, tm, tr, nm, db, 777, clk.evaluate_rollover())
	_check(nm.is_plus_card_claimed(0) and nm.is_plus_card_claimed(1), "astra_p1_restore_to_highwater_preserves_claimed_notes")

	# 5. P1-03: Dropping and re-picking weeds does NOT farm weeds_picked
	p.add_item("weed_clump", 5)
	var before_w := nm.get_stat("weeds_picked")
	var po := tm.get_plaza_origin()
	var drp := tr.drop_from_pocket(0, Vector2i(po.x + 2, po.y + 8), Vector2i(0, 1))
	_check(bool(drp.get("ok", false)), "astra_p1_drop_weed_ok")
	var dp_cell: Vector2i = drp["cell"] as Vector2i
	var pk2 := tr.pickup_at(dp_cell.x, dp_cell.y)
	_check(bool(pk2.get("ok", false)) and nm.get_stat("weeds_picked") == before_w, "astra_p1_drop_pickup_zero_miles_farm")

	# 6. P1-04: Full-pocket tent pitch rejected cleanly, THEN freeing 1 slot succeeds & grants BOTH cot + lantern!
	var p_full := IslePocketsScript.new()
	p_full.setup(db, 20)
	for _i in range(19):
		p_full.add_item("camp_cot", 1)
	var onb := IsleOnboardingScript.new()
	onb.complete_checkin("满包测试", "clover", "north", 0, "2026-06-10", "fruit_apple")
	var bf := onb.finish_plaza_briefing(p_full, tm)
	_check(bool(bf.get("ok", false)) and p_full.count_free_slots() == 0, "astra_p1_tent_kit_fills_20th_slot")
	var spot := Vector2i(-1, -1)
	for dz in range(-8, 12):
		for dx in range(-12, 16):
			if IsleOnboardingScript.can_pitch_tent_at(tm, po.x + dx, po.y + dz):
				spot = Vector2i(po.x + dx, po.y + dz)
				break
		if spot.x >= 0:
			break
	var bad_pitch := onb.pitch_player_tent(tm, p_full, nm, spot.x, spot.y)
	_check(not bool(bad_pitch.get("ok", false)) and String(bad_pitch.get("reason", "")) == "pocket_full_for_gifts" and p_full.count_item("camp_tent_kit") == 1, "astra_p1_full_pocket_tent_rejected_kit_preserved")
	p_full.remove_slot(0, 1) # Free 1 slot (18 cots + 1 tent kit = 19/20 -> replacing kit leaves 2 slots!)
	var ok_pitch := onb.pitch_player_tent(tm, p_full, nm, spot.x, spot.y)
	_check(bool(ok_pitch.get("ok", false)) and p_full.count_item("camp_cot") == 19 and p_full.count_item("camp_lantern") == 1, "astra_p1_free_1_slot_tent_grants_both_gifts")

	# 7. P1-05: Unconditional coin tree conservation + blocked furniture/wasp drop preserves eligibility!
	w.pocket_bells = 99950
	w.abd_bells = 0
	tr.roll_daily_tree_secrets(500, 123, true)
	_check(tr.daily_coin_trees.size() >= 2 and tr.daily_furniture_trees.size() >= 1 and tr.daily_wasp_trees.size() >= 1, "astra_p1_tree_secrets_nonempty_unconditional")
	var keys_c := tr.daily_coin_trees.keys()
	var cpid1 := String(keys_c[0])
	var cp1: Dictionary = tm.placements.get(cpid1, {}) as Dictionary
	var csh1 := tr.shake_tree_at(int(cp1["cx"]), int(cp1["cz"]), 500, 123)
	_check(bool(csh1.get("ok", false)) and (w.pocket_bells + w.abd_bells) == 100050, "astra_p1_coin_tree_conserves_full_100_via_abd")
	w.abd_bells = IsleWalletScript.ABD_CAP
	var cpid2 := String(keys_c[1])
	var cp2: Dictionary = tm.placements.get(cpid2, {}) as Dictionary
	var csh2 := tr.shake_tree_at(int(cp2["cx"]), int(cp2["cz"]), 500, 123)
	_check(String(csh2.get("outcome", "")) == "wallet_full" and tr.daily_coin_trees.has(cpid2), "astra_p1_coin_tree_both_full_preserves_eligibility")
	# Surround a furniture tree on ALL 12 drop offsets -> blocked_drop keeps eligibility!
	var fpid := String(tr.daily_furniture_trees.keys()[0])
	var fp_d: Dictionary = tm.placements.get(fpid, {}) as Dictionary
	var fcx := int(fp_d["cx"])
	var fcz := int(fp_d["cz"])
	for off in [Vector2i(0,1), Vector2i(-1,1), Vector2i(1,1), Vector2i(-1,0), Vector2i(1,0), Vector2i(0,-1), Vector2i(-1,-1), Vector2i(1,-1), Vector2i(0,2), Vector2i(0,-2), Vector2i(-2,0), Vector2i(2,0)]:
		var off_v: Vector2i = off as Vector2i
		var bx: int = fcx + off_v.x
		var bz: int = fcz + off_v.y
		if tm.in_bounds(bx, bz) and tm.get_any_placement_at(bx, bz).is_empty():
			tm.add_placement({"id": "blk_%d_%d" % [bx, bz], "kind": "weed", "item_id": "weed_clump", "cx": bx, "cz": bz, "w": 1, "h": 1, "blocking": false})
	var fsh := tr.shake_tree_at(fcx, fcz, 500, 123)
	_check(String(fsh.get("outcome", "")) == "blocked_drop" and tr.daily_furniture_trees.has(fpid), "astra_p1_blocked_furniture_tree_keeps_eligibility")
	_check(int(tr.tree_shake_counts.get(fpid, 0)) == 0, "blocked_tree_shake_consumes_no_daily_count")
	_check(int(tr.tree_shake_counts.get(cpid2, 0)) == 0, "wallet_full_coin_tree_consumes_no_daily_count")

	# 7b. Per-tree daily shake limit prevents infinite single-tree farming, persists across reload, and resets next day!
	var cap_pid := ""
	var cap_cx := 0
	var cap_cz := 0
	for pid_k in tm.placements.keys():
		var pd_c: Dictionary = tm.placements[pid_k] as Dictionary
		if IsleTreesScript.is_tree_kind(String(pd_c.get("kind", ""))) and not IsleTreesScript.is_fruit_tree(pd_c):
			if not tr.daily_furniture_trees.has(pid_k) and not tr.daily_wasp_trees.has(pid_k) and not tr.daily_coin_trees.has(pid_k):
				cap_pid = String(pid_k)
				cap_cx = int(pd_c["cx"])
				cap_cz = int(pd_c["cz"])
				break
	_check(not cap_pid.is_empty(), "found_plain_tree_for_daily_shake_cap")
	var cap_ok := 0
	for _si in range(6):
		var sr := tr.shake_tree_at(cap_cx, cap_cz, 500, 123)
		if bool(sr.get("ok", false)):
			cap_ok += 1
			for sp_v in (sr.get("spawned", []) as Array):
				tm.remove_placement(String((sp_v as Dictionary).get("id", "")))
	_check(cap_ok == IsleTreesScript.MAX_SHAKES_PER_TREE_PER_DAY and not tr.can_shake_tree(cap_pid), "single_tree_capped_at_daily_max_shakes")
	var over_sh := tr.shake_tree_at(cap_cx, cap_cz, 500, 123)
	_check(not bool(over_sh.get("ok", true)) and String(over_sh.get("reason", "")) == "tree_shake_exhausted", "over_limit_shake_returns_tree_shake_exhausted")
	var tr_reloaded := IsleTreesScript.new()
	tr_reloaded.setup(db, tm, p_full, w, tr.stamina, nm)
	tr_reloaded.from_dict(tr.to_dict())
	_check(not tr_reloaded.can_shake_tree(cap_pid) and not bool(tr_reloaded.shake_tree_at(cap_cx, cap_cz, 500, 123).get("ok", true)), "tree_shake_cap_persists_across_reload")
	tr_reloaded.roll_daily_tree_secrets(501, 123, false)
	_check(tr_reloaded.can_shake_tree(cap_pid) and bool(tr_reloaded.shake_tree_at(cap_cx, cap_cz, 501, 123).get("ok", false)), "next_day_rollover_refreshes_tree_shakes")

	# 8. P1-06 & P2: Pockets & NookMiles strict sanitization + sort preserves equipped tool with distinct durability!
	var p_tamper := IslePocketsScript.new()
	p_tamper.setup(db, 20)
	p_tamper.from_dict({"capacity": 20, "equipped_slot": 99, "slots": [{"id": "nonexistent_hack", "qty": 999}, {"id": "fruit_apple", "qty": 500}]})
	_check(p_tamper.get_slot(0).is_empty() and int(p_tamper.get_slot(1).get("qty", 0)) == 10 and p_tamper.validate_state().is_empty(), "astra_p1_pockets_from_dict_sanitized")
	# Two identical rods with distinct paint variants -> equip second rod, sort, verify exact instance stays equipped!
	var p_sort := IslePocketsScript.new()
	p_sort.setup(db, 20)
	p_sort.add_item("weed_clump", 2)
	p_sort.add_item("tool_flimsy_rod", 1, -1, "natural")
	p_sort.add_item("tool_flimsy_rod", 1, -1, "coral")
	p_sort.equip_slot(2)
	p_sort.sort_pockets()
	_check(p_sort.equipped_slot >= 0 and String(p_sort.get_slot(p_sort.equipped_slot).get("variant", "")) == "coral", "astra_p2_sort_preserves_exact_equipped_tool_variant")
	# NookMiles strict from_dict sanitization (duplicate IDs, bad mult=3, unknown ID, forged title!)
	var nm_t := IsleNookMilesScript.new()
	nm_t.setup(db)
	nm_t.from_dict({
		"plus_day_key": 200,
		"active_plus_cards": [
			{"id": "mp_weeds_5", "mult": 3, "reward": 999999},
			{"id": "mp_weeds_5", "mult": 5},
			{"id": "nonexistent_card", "mult": 2},
		],
		"equipped_prefix": "伪造称号",
		"equipped_suffix": "作弊王",
	})
	_check(nm_t.active_plus_cards.size() == 3 and int((nm_t.active_plus_cards[0] as Dictionary)["mult"]) == 1 and int((nm_t.active_plus_cards[0] as Dictionary)["reward"]) == 200 and nm_t.validate_state().is_empty(), "astra_p1_nook_miles_from_dict_authoritative_rebind")

	# 9. IsleItemModelForge builds valid 3D mesh for EVERY catalog item + DS handheld D-pad cursor works!
	var built_ok := 0
	for iid_k in db.items.keys():
		var m_node := IsleItemModelForgeScript.build_item_model(String(iid_k), db, null)
		if m_node != null and m_node.get_child_count() > 0:
			built_ok += 1
		if m_node != null:
			m_node.free()
	_check(built_ok == db.items.size() and built_ok >= 30, "item_model_forge_builds_all_items", "built=%d/%d" % [built_ok, db.items.size()])


class PlacementView extends "res://scripts/main_valley_v3.gd":
	func _ready() -> void:
		_build_viewport_pipeline()
		pixel_scale_override = 2
		sync_viewport_aspect()

	func _read_device_pixel_ratio() -> float:
		return 2.0

	func look_at_site(target: Vector3) -> Vector2:
		cam_target_pos = target
		_snap_camera_to_texel_grid()
		return _world_to_screen(target)


func _pointer_button(k: IsleKernelScript, pos: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = pos
	event.pressed = pressed
	k.player_controller._unhandled_input(event)


func _pointer_hover(k: IsleKernelScript, pos: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	k.player_controller._unhandled_input(motion)
	k.player_controller._tick_hover_picking()


func _test_cabin_pointer(k: IsleKernelScript, view: PlacementView) -> void:
	var pc := k.player_controller
	var slot := k.tile_map.get_plaza_cabin_cell()
	var target := k.tile_map.cell_center_world(slot.x + 1, slot.y + 1)
	var p := view.look_at_site(target)
	var size := view._get_active_window_size()
	_check(size == Vector2(800.5, 500.5), "placement_odd_hidpi_logical_size", str(size))
	k._open_partner_cabin_placement(true)
	_pointer_hover(k, p)
	_check(k._building_place_mode.valid and k._building_place_mode.site == slot and k.world_props._cabin_ghost_node.visible, "placement_plaza_hover")
	view.upscaler_rect.position.x = 10.0
	_check(not pc.building_pointer_inside(Vector2(5, p.y)) and pc.building_pointer_inside(Vector2(10, p.y)), "placement_cropped_game_rect")
	view.upscaler_rect.position.x = 0.0
	for outside in [Vector2(-0.5, p.y), Vector2(size.x, p.y), Vector2(p.x, -0.5), Vector2(p.x, size.y)]:
		_pointer_hover(k, outside)
		_pointer_button(k, outside, true)
		_pointer_button(k, outside, false)
		_check(not pc.raycast_terrain_from_screen(outside).ok and not pc._has_hover_mouse_pos and not k._building_place_mode.valid and not k.world_props._cabin_ghost_node.visible, "placement_rejects_border_%s" % outside)
	_pointer_button(k, p, true)
	_check(k.villagers.cabin_pending and k._building_place_mode.valid, "placement_down_does_not_build")
	_pointer_button(k, Vector2(-1, p.y), false)
	_check(k.villagers.cabin_pending and not k._building_place_mode.valid, "placement_drag_release_outside")
	_pointer_button(k, p, true)
	pc.notification(Node.NOTIFICATION_WM_MOUSE_EXIT)
	_pointer_hover(k, p)
	k.camera_rig.locked_target_pos.x += 0.5
	pc._tick_hover_picking()
	_check(not k._building_place_mode.valid and not pc._has_hover_mouse_pos and k.ui_root.hud.is_building_place_active(), "placement_exit_clears_cached_pick_keeps_cancel")
	pc.notification(Node.NOTIFICATION_WM_MOUSE_ENTER)
	_pointer_button(k, p, false)
	_pointer_hover(k, p)
	_check(k.villagers.cabin_pending and k._building_place_mode.valid, "placement_reentry_requires_new_press")
	_pointer_button(k, p, true)
	pc.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_pointer_hover(k, p)
	_check(not k._building_place_mode.valid and not k.world_props._cabin_ghost_node.visible, "placement_blur_hides_preview")
	pc.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_pointer_button(k, p, false)
	_check(k.pockets.count_item("partner_cabin_kit") == 1, "placement_blur_disarms_release")
	_pointer_button(k, p, true)
	root.size = Vector2i(1320, 828)
	_check(not k._building_place_mode.valid and not pc._has_hover_mouse_pos, "placement_resize_forgets_old_coordinates")
	root.size = Vector2i(1601, 1001)
	_pointer_button(k, p, false)
	_check(k.villagers.cabin_pending, "placement_resize_disarms_release")
	var tap := InputEventScreenTouch.new()
	tap.position = p
	tap.pressed = true
	pc._unhandled_input(tap)
	tap.pressed = false
	tap.canceled = true
	pc._unhandled_input(tap)
	_check(k.villagers.cabin_pending and not k._building_place_mode.valid, "placement_cancelled_touch_keeps_kit")
	_pointer_button(k, p, true, MOUSE_BUTTON_RIGHT)
	pc.notification(Node.NOTIFICATION_WM_MOUSE_EXIT)
	pc.notification(Node.NOTIFICATION_WM_MOUSE_ENTER)
	_pointer_button(k, p, false, MOUSE_BUTTON_RIGHT)
	_check(k.is_building_place_mode(), "placement_rmb_drag_out_does_not_cancel")
	# A visible center does not make an edge-clipped 2x2 plot a visible target.
	view.cam_yaw_deg = 13.0
	view.look_at_site(target + Vector3(11, 0, 0))
	var edge := view._world_to_screen(target)
	_check(pc.building_pointer_inside(edge) and pc.raycast_terrain_from_screen(edge).get("cell") == slot + Vector2i.ONE, "placement_edge_cell_visible", str(edge))
	_pointer_button(k, edge, true)
	_pointer_button(k, edge, false)
	_check(k.villagers.cabin_pending and not k._building_place_mode.valid and not k.world_props._cabin_ghost_node.visible, "placement_clipped_footprint_rejected")
	view.cam_yaw_deg = 0.0
	p = view.look_at_site(target)
	_pointer_button(k, p, true)
	view.look_at_site(target + Vector3(6, 0, 0))
	_pointer_button(k, p, false)
	_check(k.villagers.cabin_pending, "placement_camera_move_does_not_change_press_target")
	view.look_at_site(target)
	_pointer_button(k, p, true)
	_pointer_button(k, p, false)


func _check_arrival_deck(k: IsleKernelScript) -> void:
	var hero := k.player_actor
	var foot := hero.global_position
	var dock := k.world_props.find_child("AirportSeaplaneDock", true, false) as Node3D
	_check(dock != null and k.get_player_cell() == k.tile_map.get_airport_tile() + Vector2i.DOWN, "arrival_on_boardwalk")
	if dock == null:
		return
	# The merged geometry includes lamp posts and curbs. Sample the triangles directly under the hero.
	var top := -INF
	for mesh: MeshInstance3D in dock.find_children("*", "MeshInstance3D", true, false):
		if not mesh.is_visible_in_tree() or mesh.mesh == null:
			continue
		var faces := mesh.mesh.get_faces()
		var xf := mesh.global_transform
		for i in range(0, faces.size(), 3):
			var hit: Variant = Geometry3D.segment_intersects_triangle(foot + Vector3.UP, foot - Vector3.UP,
				xf * faces[i], xf * faces[i + 1], xf * faces[i + 2])
			if hit != null:
				top = maxf(top, hit.y)
	var disc := hero.shadow_mi.global_position
	var detail := "deck=%f feet=%f shadow=%f" % [top, foot.y, disc.y]
	_check(is_finite(top) and is_equal_approx(foot.y, top), "arrival_feet_on_timber", detail)
	_check(hero.shadow_mi.is_visible_in_tree() and disc.y > top and disc.y - top < 0.04, "arrival_shadow_clears_timber", detail)
	var ground := ValleyPhysicsContract.query_walkable_height(hero.get_world_3d(), foot.x, foot.z, foot.y, 0.5, 0.5, false)
	_check(ground.valid and is_equal_approx(ground.y, top), "arrival_collider_matches_timber", str(ground))
	var gap_z := dock.global_position.z + IsleTileMapScript.AIRPORT_PLANK_START_Z + IsleTileMapScript.AIRPORT_PLANK_SPACING * 0.5
	var gap := ValleyPhysicsContract.query_walkable_height(hero.get_world_3d(), foot.x, gap_z, foot.y, 0.5, 0.5, false)
	_check(gap.valid and is_equal_approx(gap.y, top) and is_equal_approx(k.tile_map.world_surface_y(foot.x, gap_z), top), "arrival_level_across_plank_gap", str(gap))
	var side_x := foot.x + IsleTileMapScript.AIRPORT_PLANK_SIZE.x * 0.5 + 0.2
	var side := ValleyPhysicsContract.query_walkable_height(hero.get_world_3d(), side_x, foot.z, foot.y, 0.5, 0.5, false)
	_check(side.valid and is_equal_approx(side.y, dock.global_position.y) and is_equal_approx(k.tile_map.world_surface_y(side_x, foot.z), side.y), "arrival_edge_returns_to_terrain", str(side))


func _test_manager_arrival() -> void:
	var tmp_dir := OS.get_user_data_dir().path_join("arrival_%d" % Time.get_ticks_usec())
	var args := PackedStringArray(["--isle-slot=first_day", "--isle-seed=20260404", "--isle-sim-utc=1781488800", "--no-resident-gateway"])
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot := k.boot(null, args, tmp_dir)
	_check(bool(boot.get("ok", false)), "manager_fresh_boot", str(boot))
	k._on_checkin_completed("小满", "clover", "north", 1)
	_check(k.onboarding.phase == "landed_dock" and k.ui_root.dialogue.is_open, "manager_at_dock")
	await physics_frame
	_check_arrival_deck(k)
	_check(k.ui_root.dialogue._pages.size() == 2 and k.ui_root.dialogue._full_text == k.ManagerLines.ARRIVAL, "only_supply_handoff_at_dock")
	_check(k.villagers.manager_only and k.villagers.roster.keys() == ["starter_uchi"] and not k.villagers.campsite.built, "manager_is_only_resident")
	var actors := k.world_props._npc_actors
	_check(actors.has("starter_uchi") and not actors.has("starter_jock") and not actors.has("steward_mai") and not actors.has("twin_lizi") and not actors.has("pilot_haiyan"), "manager_replaces_service_cast")
	var day := k.clock.get_current_day_key()
	k.save_store._test_fail_before_rename = true
	k.ui_root.dialogue.close_dialogue()
	_check(k.onboarding.phase == "landed_dock" and k.pockets.count_item("camp_tent_kit") == 0 and not k.onboarding.phone_unlocked, "manager_handoff_failure_rolls_back")
	k.save_store._test_fail_before_rename = false
	k.queue_free()
	await process_frame
	k = IsleKernelScript.new()
	root.add_child(k)
	boot = k.boot(null, args, tmp_dir)
	_check(bool(boot.get("ok", false)) and k.ui_root.dialogue.is_open, "manager_dock_retry_after_reload", str(boot))
	k.ui_root.dialogue.close_dialogue()
	_check(k.onboarding.phase == "active" and k.onboarding.is_app_unlocked("map") and k.onboarding.tent_pending and k.clock.get_current_day_key() == day, "manager_same_day_free_play")
	var plaza_path := k.tile_nav.find_path_cells(k.get_player_cell(), k.tile_map.get_plaza_origin() + Vector2i(2, 4))
	_check(plaza_path.get("ok", false), "manager_dock_to_plaza_on_foot")
	_check(k.onboarding.relocation_paid and k.onboarding.relocation_debt_miles == 0 and k.onboarding.relocation_debt_bells == 0, "manager_no_arrival_debt")
	_check(k.onboarding.is_app_unlocked("designer") and k.island_eval.island_designer_unlocked and not k.concert.debut_played and not k.terraforming.has_permit("permit_cliff"), "manager_editor_without_concert_or_free_permits")
	k._finish_manager_arrival("")
	_check(k.pockets.count_item("camp_tent_kit") == 1 and k.pockets.count_item("camp_cot") == 1 and k.pockets.count_item("camp_lantern") == 1, "manager_supplies_once")
	_check(not k.home.request_house_upgrade(k.onboarding).ok and k.home.pending_upgrade_stage == -1, "manager_house_needs_site")
	_check(not k.villagers.buy_housing_plot(k.tile_map, k.wallet).ok and not k.villagers.recruit_villager("starter_jock", k.db, k.tile_map, day).ok, "manager_no_recruitment")
	k.queue_free()
	await process_frame
	k = IsleKernelScript.new()
	root.add_child(k)
	boot = k.boot(null, args, tmp_dir)
	_check(bool(boot.get("ok", false)) and k.onboarding.tent_pending and not k.ui_root.dialogue.is_open and k.villagers.roster.size() == 1, "manager_reload_before_pitch", str(boot))
	if not bool(boot.get("ok", false)):
		k.queue_free()
		return
	k.clock.sim_now_utc_override = 1781488800 + 86400
	var rolled := k.check_and_apply_day_rollover()
	_check(bool(rolled.get("ok", false)) and k.onboarding.tent_pending and k.villagers.roster.size() == 1 and k.clock.get_current_day_key() > day, "manager_explore_overnight", str(rolled))
	_check(k.villagers.cabin_pending and k.pockets.count_item("partner_cabin_kit") == 1, "manager_partner_cabin_pending_with_kit")
	var old_size := root.size
	root.size = Vector2i(1601, 1001)
	var view := PlacementView.new()
	root.add_child(view)
	k.player_controller.game = view
	_test_cabin_pointer(k, view)
	_check(not k.villagers.cabin_pending and k.pockets.count_item("partner_cabin_kit") == 0, "manager_partner_cabin_placed_on_plaza")
	k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props)
	var manager := k.world_props.get_npc_actor("starter_uchi")
	var acts := k.resolve_world_actions({"ok": true, "pos": manager.current_anchor_pos})
	var kinds: Array = acts.map(func(a: Dictionary) -> String: return String(a["kind"]))
	_check(kinds.has("partner_chat") and kinds.has("npc") and kinds.has("manager_services") and kinds.has("shop"), "manager_talk_trade_and_services", str(kinds))
	var house: Array = k.villagers.roster["starter_uchi"]["house_cell"]
	var door_actions := k.resolve_world_actions({"ok": true, "pos": k.tile_map.cell_center_world(int(house[0]), int(house[1]))})
	var door_kinds: Array = door_actions.map(func(a: Dictionary) -> String: return String(a["kind"]))
	_check(door_kinds.size() == 1 and door_kinds.has("shop"), "manager_cabin_unified_entry", str(door_kinds))
	k._on_pending_action_arrived({"kind": "manager_services"})
	k.ui_root.dialogue.close_dialogue("infra")
	_check(k.ui_root.town_hall_modal.is_open and k.ui_root.town_hall_modal.active_tab == "ordinance", "manager_opens_ordinances_after_cabin_before_tent")
	_check(k.hero_life.Living._answer(k, "帐篷怎么搭？") == k.ManagerLines.PITCH, "manager_answers_pending_tent_question")
	_check(k.construction.active_project.is_empty() and k.onboarding.tent_pending and not k.has_method("_on_town_hall_start_bridge"), "manager_donation_retired")
	k.wallet.add_abd_bells(30000)
	k._on_town_hall_ordinance("beautiful")
	_check(k.town_hall.pending_ordinance == "beautiful", "manager_ordinance_without_three_villagers")
	k.ui_root.close_all_modals()
	k._on_pending_action_arrived({"kind": "shop"})
	_check(not k.ui_root.dialogue.is_open and (k.player_controller.is_moving() or k.interior_stage.is_active), "manager_walk_to_shop_without_dialogue")
	k.player_controller.cancel_click_walk()
	if k.interior_stage.is_active:
		k.exit_interior()
	k.ui_root.close_all_modals()
	k._talk_to_npc("starter_uchi")
	k.ui_root.dialogue.close_dialogue()
	var sent := k.pockets.add_item("fruit_apple", 1, -1, "", {"origin": "orchard"})
	var gift_idx := int(sent["touched_slots"][0])
	k._on_villager_gift("starter_uchi", gift_idx, false)
	var manager_record: Dictionary = k.villagers.roster["starter_uchi"]
	var partner_pk := k.get_resident_pockets("starter_uchi")
	var gift_slot_p := partner_pk.get_slot(0) if partner_pk != null else {}
	_check(not manager_record.has("friendship") and k.pockets.get_slot(gift_idx).is_empty() and (manager_record["inventory"] as Array).is_empty() and partner_pk != null and partner_pk.count_used_slots() == 1 and gift_slot_p["meta"]["origin"] == "orchard" and gift_slot_p["meta"]["gift_from"] == "clover", "manager_receives_original_gift_without_score")
	var site := Vector2i(-1, -1)
	var po := k.tile_map.get_plaza_origin()
	for dx in range(-12, 12):
		for dz in range(-12, 12):
			if IsleOnboardingScript.can_pitch_tent_at(k.tile_map, po.x + dx, po.y + dz):
				site = po + Vector2i(dx, dz)
				break
		if site.x >= 0:
			break
	var kit := -1
	for i in range(k.pockets.capacity):
		if k.pockets.get_slot(i).get("id", "") == "camp_tent_kit":
			kit = i
	_check(kit >= 0 and site.x >= 0, "manager_has_pitch_site_and_kit")
	if kit < 0 or site.x < 0:
		k.queue_free()
		return
	var saved_pockets := k.pockets.to_dict()
	k.pockets.remove_slot(kit)
	_check(k._validate_cross_module_consistency() == "corrupt_pitch_tent_missing_kit", "manager_pending_tent_requires_kit")
	k.pockets.from_dict(saved_pockets)
	k.teleport_player_to_cell(site + Vector2i(1, 3))
	k._on_pocket_action("pitch_tent", kit, {})
	_check(k.is_building_place_mode(), "manager_tent_confirm")
	k.cancel_building_place_mode()
	_check(not k.is_building_place_mode() and k.onboarding.tent_pending and k.pockets.count_item("camp_tent_kit") == 1, "manager_cancel_keeps_kit")
	k._on_pocket_action("pitch_tent", kit, {})
	var click_site_cell := site + Vector2i(1, 1)
	var click_pos := view.look_at_site(k.tile_map.cell_center_world(click_site_cell.x, click_site_cell.y))
	_pointer_hover(k, click_pos)
	_check(k._building_place_mode.valid and k.world_props._ghost_node.visible, "manager_tent_visible")
	k._on_world_hovered(click_pos, {"ok": false})
	_check(not k._building_place_mode.valid and not k.world_props._ghost_node.visible, "manager_tent_miss_hides_ghost")
	k.save_store._test_fail_before_rename = true
	_pointer_button(k, click_pos, true)
	_pointer_button(k, click_pos, false)
	k.save_store._test_fail_before_rename = false
	_check(k.onboarding.tent_pending and k.pockets.count_item("camp_tent_kit") == 1 and k._validate_cross_module_consistency().is_empty(), "manager_pitch_failure_rolls_back")
	k._on_pocket_action("pitch_tent", kit, {})
	var touch := InputEventScreenTouch.new()
	touch.position = click_pos
	touch.pressed = true
	k.player_controller._unhandled_input(touch)
	touch.pressed = false
	k.player_controller._unhandled_input(touch)
	_check(k.onboarding.phase == "active" and not k.onboarding.tent_pending and k.onboarding.player_tent_cell == site and not k.is_building_place_mode() and not k.ui_root.dialogue.is_open, "manager_pitch_without_ceremony")
	_check(k.pockets.count_item("camp_tent_kit") == 0 and k.pockets.count_item("camp_cot") == 1 and k.pockets.count_item("camp_lantern") == 1, "manager_no_duplicate_gifts")
	k._begin_building_place_mode("move_home", true)
	_pointer_hover(k, click_pos)
	_pointer_button(k, click_pos, true)
	k.player_controller.notification(Node.NOTIFICATION_WM_MOUSE_EXIT)
	_check(not k._building_place_mode.valid and not k.world_props._ghost_node.visible, "relocation_exit_clears_preview")
	k.player_controller._unhandled_input(InputEventJoypadMotion.new())
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	k.ui_root._unhandled_input(escape)
	_check(not k.is_building_place_mode() and k.onboarding.player_tent_cell == site, "placement_keyboard_cancel_while_outside")
	k.player_controller.game = null
	view.free()
	root.size = old_size
	root.content_scale_factor = 1.0
	k.queue_free()
	await process_frame
	k = IsleKernelScript.new()
	root.add_child(k)
	boot = k.boot(null, args, tmp_dir)
	_check(bool(boot.get("ok", false)) and k.onboarding.player_tent_cell == site and k.villagers.roster.size() == 1 and k.onboarding.phase == "active", "manager_reload_after_pitch", str(boot))
	if bool(boot.get("ok", false)):
		var restored: Dictionary = k.villagers.roster["starter_uchi"]
		var restored_pk := k.get_resident_pockets("starter_uchi")
		var restored_gift := restored_pk.get_slot(0) if restored_pk != null else {}
		_check(not restored.has("friendship") and (restored.inventory as Array).is_empty() and restored_pk != null and restored_pk.count_used_slots() == 1 and restored_gift.get("meta", {}).get("protected", false), "manager_gift_persists_without_score")
		var expanded := k.home.request_house_upgrade(k.onboarding, true, k.tile_map, k.nook_miles)
		_check(expanded.get("ok", false) and k.home.stage == 1, "manager_first_home_no_relocation_payment", str(expanded))
		_check(k.nook_miles.get_stat("gifts_given") == 1 and k.nook_miles.get_stat("partner_chats") >= 1 and k.nook_miles.get_stat("homestead_projects_built") >= 1, "manager_life_marks_stats_recorded")
		# Quiet HUD phone LED + top-left layout audit across 1320x828 & 540x360 + 1-click HUD Pomodoro Focus + Sleep auto-archive!
		k.nook_miles.record_stat("weeds_picked", 5)
		k.ui_root.hud.size = Vector2(1320.0, 828.0)
		k.ui_root.hud._process(0.016)
		var hud_aud_1320 := k.ui_root.hud.get_top_left_layout_audit()
		k.ui_root.hud.size = Vector2(540.0, 360.0)
		var hud_aud_540 := k.ui_root.hud.get_top_left_layout_audit()
		_check((not k.ui_root.hud._phone_btn.show_led) and (not k.ui_root.hud._phone_btn.led_active) and int(hud_aud_1320.get("overlaps", 1)) == 0 and int(hud_aud_1320.get("overflows", 1)) == 0 and int(hud_aud_540.get("overlaps", 1)) == 0 and int(hud_aud_540.get("overflows", 1)) == 0, "quiet_hud_no_red_dot_and_focus_keycap_zero_overlap")
		var miles_pre_focus := k.wallet.miles
		k._on_hud_focus_pressed()
		_check(k.nook_miles.focus_active and k.nook_miles.focus_minutes == 25 and not k.ui_root.miles_modal.is_open, "hud_one_click_starts_pomodoro_without_modal")
		k._on_hud_focus_pressed()
		_check(k.ui_root.miles_modal.is_open and k.ui_root.miles_modal.active_tab == "today", "hud_click_while_focusing_opens_passbook_today")
		k.ui_root.miles_modal.close_modal()
		k.nook_miles.tick_focus(1500.0, false)
		k._tick_pomodoro_focus(0.1)
		_check((not k.nook_miles.focus_active) and k.wallet.miles == miles_pre_focus + 300 and k.nook_miles.get_stat("focus_sessions_completed") == 1, "hud_pomodoro_focus_settles_300_marks")
		# Protagonist entering sleep quietly auto-archives pending stamps (ms_weeds & ms_focus_companion)!
		var miles_pre_sleep := k.wallet.miles
		var slp_r := k.session.commit_op("player", "test_sleep_auto_archive", func() -> Dictionary:
			return k.villagers.life.change_rest(k, "sleep", false)
		)
		var pub_obs := k.nook_miles.build_public_observation(k.wallet)
		_check(bool(slp_r.get("ok", false)) and k.nook_miles.is_tier_claimed("ms_weeds", 0) and k.nook_miles.is_tier_claimed("ms_focus_companion", 0) and k.wallet.miles > miles_pre_sleep and int(pub_obs.get("claimable_today", 99)) == 0 and int(pub_obs.get("claimable_stamps", 99)) == 0 and int(pub_obs.get("balance", -1)) == k.wallet.miles, "sleep_auto_archives_unclaimed_marks_and_exposes_readonly_obs")
	k.queue_free()
	await process_frame
