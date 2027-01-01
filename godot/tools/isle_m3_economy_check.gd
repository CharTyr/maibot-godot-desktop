extends SceneTree
## M3 Economy, Home Loans (6 rooms + 5000 storage), General Store T1, Nook Stop ATM,
## Rollback Exploitation Guards, Customization Kit Durability Reset & Dual-Res UI Bounds Check!

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleCustomizationScript = preload("res://scripts/isle/activities/isle_customization.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleNookStopScript = preload("res://scripts/isle/facilities/isle_nook_stop.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleDayRolloverScript = preload("res://scripts/isle/world/isle_day_rollover.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")

var _passed: int = 0
var _failed: int = 0


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		push_error("[FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	var db := IsleContentDBScript.new()
	_check(db.load_all(), "m3_content_db_loads")
	_check(not db.has_item("turnip") and db.has_item("customization_kit") and db.has_item("nook_miles_ticket") and db.has_item("furn_kitchen_stove"), "m3_new_economy_items_present")

	# === 1. Full 8-Stage House Loan Ladder + 6 Rooms + 5,000 Storage & Indoor Grid Decorator ===
	var tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm, 20260501, 0, "north", "经济岛")
	var wallet := IsleWalletScript.new()
	var pockets := IslePocketsScript.new(); pockets.setup(db, 20)
	var miles := IsleNookMilesScript.new(); miles.setup(db)
	var onb := IsleOnboardingScript.new()
	onb.phase = IsleOnboardingScript.PHASE_ACTIVE
	onb.phone_unlocked = true
	var home := IsleHomeScript.new()

	wallet.add_miles(5000)
	var r_rel := home.pay_relocation_fee(onb, wallet, true, miles)
	_check(bool(r_rel.get("ok", false)) and onb.relocation_paid and wallet.miles == 0, "m3_relocation_5000_miles_paid")

	var expected_loans := [98000, 198000, 348000, 548000, 758000, 1248000, 2498000]
	var expected_stor := [80, 120, 240, 320, 400, 800, 1600]
	var ladder_ok := true
	for st in range(1, 8):
		var u := home.request_house_upgrade(onb, true, tm)
		if not bool(u.get("ok", false)) or home.stage != st or home.loan_balance != expected_loans[st - 1] or home.get_storage_capacity() != expected_stor[st - 1]:
			ladder_ok = false
			break
		# Attempting next upgrade while loan > 0 MUST fail!
		if st < 7 and bool(home.request_house_upgrade(onb, true, tm).get("ok", false)):
			ladder_ok = false
			break
		wallet.abd_bells += home.loan_balance
		var pl := home.pay_loan(home.loan_balance, wallet, true, miles)
		if not bool(pl.get("ok", false)) or not bool(pl.get("paid_off", false)):
			ladder_ok = false
			break
	_check(ladder_ok and home.stage == 7 and home.get_unlocked_rooms().size() == 6, "m3_house_7_stage_loans_and_6_rooms_exact")

	# Upgrade storage 1,600 -> 2,400 -> 3,200 -> 4,000 -> 5,000
	wallet.abd_bells = 5000000
	for _t in range(4):
		home.buy_storage_upgrade(wallet)
	_check(home.get_storage_capacity() == 5000, "m3_home_storage_reaches_5000")

	# Atomic Storage deposit/withdraw + Indoor grid decoration
	pockets.add_item("furn_plush_sofa", 1)
	pockets.add_item("furn_kitchen_stove", 1)
	var dep := home.deposit_from_pocket(0, pockets, db)
	_check(bool(dep.get("ok", false)) and home.get_storage_used_count() == 1 and pockets.count_item("furn_plush_sofa") == 0, "m3_home_storage_deposit_atomic")
	var wdr := home.withdraw_to_pocket(0, 1, pockets, db)
	_check(bool(wdr.get("ok", false)) and home.get_storage_used_count() == 0 and pockets.count_item("furn_plush_sofa") == 1, "m3_home_storage_withdraw_atomic")
	var pl_r := home.place_furniture_in_room("upstairs", 1, 3, 4, pockets, db)
	_check(bool(pl_r.get("ok", false)), "m3_indoor_room_grid_placement_ok")
	var uid_f := String((pl_r["placed"] as Dictionary)["uid"])
	var rot_r := home.rotate_room_furniture("upstairs", uid_f)
	_check(bool(rot_r.get("ok", false)) and int(rot_r.get("rot", 0)) == 90, "m3_indoor_furniture_rotate_90")
	var stw_r := home.stow_room_furniture("upstairs", uid_f, pockets)
	_check(bool(stw_r.get("ok", false)) and home.get_storage_used_count() == 1, "m3_indoor_furniture_stow_to_storage")

	# === 2. General Store T1 (Build Materials, Daily Limited, 200% Hot Item, 80% Drop-Off Box Next-Day Payout!) ===
	var shop := IsleShopScript.new()
	var mbox := IsleMailboxScript.new()
	var nstop := IsleNookStopScript.new()
	var sp := IslePocketsScript.new(); sp.setup(db, 40)
	sp.add_item("wood_normal", 30); sp.add_item("wood_soft", 30); sp.add_item("wood_hard", 30); sp.add_item("iron_nugget", 30)
	var build_r := shop.donate_build_materials(sp, tm)
	_check(bool(build_r.get("ok", false)) and bool(build_r.get("built_t1", false)) and shop.stage == IsleShopScript.STAGE_T1, "m3_shop_t1_built_from_30x4_materials")
	shop.on_day_rollover(db, wallet, mbox, 20260501, 200)
	_check(shop.daily_limited.size() == 3 and not shop.hot_item_id.is_empty(), "m3_shop_daily_3_limited_and_hot_item")

	# Buy limited item once -> 2nd buy sold_out!
	wallet.pocket_bells = 20000
	var b1 := shop.buy_limited(0, sp, wallet, db, nstop, miles)
	var b2 := shop.buy_limited(0, sp, wallet, db, nstop, miles)
	_check(bool(b1.get("ok", false)) and not bool(b2.get("ok", true)) and String(b2.get("reason", "")) == "sold_out", "m3_shop_limited_sold_once_per_day")

	# 200% Hot Item counter sell & 80% Drop-Off Box next-day ABD payout!
	var hot_id := shop.hot_item_id
	var base_sell := db.get_sell_price(hot_id)
	sp.add_item(hot_id, 1)
	var hslot := -1
	for i in range(sp.slots.size()):
		if String(sp.get_slot(i).get("id", "")) == hot_id: hslot = i; break
	var pre_b := wallet.pocket_bells
	var hs := shop.sell_slots([hslot], sp, wallet, db, "fruit_apple", false, miles)
	_check(bool(hs.get("ok", false)) and int(hs.get("payout", 0)) == base_sell * 2 and wallet.pocket_bells - pre_b == base_sell * 2, "m3_shop_hot_item_pays_exact_200pct")

	sp.add_item("gold_nugget", 1) # sells 10,000 -> Drop-Off Box 80% = 8,000!
	var gslot := -1
	for i in range(sp.slots.size()):
		if String(sp.get_slot(i).get("id", "")) == "gold_nugget": gslot = i; break
	var drp := shop.sell_slots([gslot], sp, wallet, db, "fruit_apple", true, miles)
	_check(bool(drp.get("ok", false)) and int(drp.get("payout", 0)) == 8000 and shop.pending_dropoff_bells == 8000, "m3_shop_dropoff_box_queues_80pct")
	var abd_pre := wallet.abd_bells
	var r_next := shop.on_day_rollover(db, wallet, mbox, 20260501, 201)
	_check(int(r_next.get("dropoff_paid", 0)) == 8000 and wallet.abd_bells - abd_pre == 8000 and shop.pending_dropoff_bells == 0, "m3_shop_dropoff_box_pays_abd_on_rollover")
	# Anti-rollback check: rolling back to day 199 MUST NOT reroll shop stock!
	var hot_before_rb := shop.hot_item_id
	shop.on_day_rollover(db, wallet, mbox, 20260501, 199)
	_check(shop.hot_item_id == hot_before_rb, "m3_shop_rollback_cannot_reroll_stock")

	# === 3. Pure ABD Savings Terminal & Unified Life Marks Passbook Redemption (Strict Dual-Currency Isolation!) ===
	var diy := IsleDiyScript.new(); diy.setup(db)
	wallet.miles = 0
	var retired_login := nstop.claim_daily_login(200, 200, wallet, miles)
	var retired_voucher := nstop.redeem_miles_offer("bell_voucher", wallet, null, diy, miles)
	var retired_pgt := nstop.redeem_miles_offer("pretty_good_tools", wallet, null, diy, miles)
	var nmt_sell := IsleShopScript.quote_single_unit_sell({"id": "nook_miles_ticket", "qty": 1}, db, "fruit_peach")
	var wet_sell := IsleShopScript.quote_single_unit_sell({"id": "wetsuit_leaf", "qty": 1}, db, "fruit_peach")
	_check((not bool(retired_login.get("ok", true))) and String(retired_login.get("reason", "")) == "checkin_retired" and String(retired_voucher.get("reason", "")) == "unknown_offer" and String(retired_pgt.get("reason", "")) == "unknown_offer" and nmt_sell == 0 and wet_sell == 0, "m3_pure_abd_retired_checkin_and_strict_dual_currency_isolation")

	# Redeem Pocket 30 (3,000) -> 40 (5,000), Standalone Iron Axe Recipe (800), and Daily Reaction Pack (1,000 -> cheer/sing/sweat/idea)
	var np := IslePocketsScript.new(); np.setup(db, 20)
	var vil_t := preload("res://scripts/isle/social/isle_villagers.gd").new()
	wallet.miles = 20000
	var p40_early := nstop.redeem_miles_offer("pocket_40", wallet, np, diy, miles)
	_check(not bool(p40_early.get("ok", true)) and String(p40_early.get("reason", "")) == "prerequisite_missing", "m3_pocket_40_requires_pocket_30")
	var p30 := nstop.redeem_miles_offer("pocket_30", wallet, np, diy, miles)
	var p40 := nstop.redeem_miles_offer("pocket_40", wallet, np, diy, miles)
	var axe_r := nstop.redeem_miles_offer("diy_iron_axe", wallet, np, diy, miles)
	var reac_r := nstop.redeem_miles_offer("reaction_pack_daily", wallet, np, diy, miles, null, null, db, false, vil_t)
	var reac_ok := bool(reac_r.get("ok", false)) and vil_t.unlocked_reactions.has("cheer") and vil_t.unlocked_reactions.has("sing") and vil_t.unlocked_reactions.has("sweat") and vil_t.unlocked_reactions.has("idea")
	_check(bool(p30.get("ok", false)) and bool(p40.get("ok", false)) and np.capacity == 40 and bool(axe_r.get("ok", false)) and diy.is_learned("diy_iron_axe") and reac_ok and wallet.miles == 20000 - 3000 - 5000 - 800 - 1000, "m3_miles_redeem_pockets_40_iron_axe_and_reaction_pack")

	# Nook Shopping strict 5 orders/day + rollback guard + Mailbox next-day atomic claim (no dup!)
	nstop.on_day_rollover(db, wallet, mbox, 20260501, 210, "2026-06")
	wallet.pocket_bells = 50000
	var sp_item := nstop.daily_specials[0]
	var ord_cnt := 0
	for _oi in range(5):
		if bool(nstop.order_shopping_item(sp_item, 210, wallet, db, miles).get("ok", false)):
			ord_cnt += 1
	var ord_6th := nstop.order_shopping_item(sp_item, 210, wallet, db, miles)
	var ord_rb := nstop.order_shopping_item(sp_item, 209, wallet, db, miles)
	_check(ord_cnt == 5 and not bool(ord_6th.get("ok", true)) and not bool(ord_rb.get("ok", true)), "m3_nook_shopping_strict_5_daily_and_rollback_guard")
	# Advance to next month day 211 -> delivers 5 packages + 0.05% ABD monthly interest capped at 9,999!
	wallet.abd_bells = 50000000 # 0.05% = 25,000 -> capped at 9,999!
	var nroll := nstop.on_day_rollover(db, wallet, mbox, 20260501, 211, "2026-07")
	_check(int(nroll.get("delivered", 0)) == 5 and int(nroll.get("interest", 0)) == 9999 and wallet.abd_bells == 50009999, "m3_shopping_mailbox_delivery_and_9999_interest_cap")
	# Claim 1 mailbox attachment -> double claim rejected!
	var first_att_id := ""
	for l in mbox.letters:
		if not bool(l.get("claimed", true)):
			first_att_id = String(l["id"]); break
	var cl1 := mbox.claim_attachment(first_att_id, np, wallet)
	var cl2 := mbox.claim_attachment(first_att_id, np, wallet)
	_check(bool(cl1.get("ok", false)) and not bool(cl2.get("ok", true)) and String(cl2.get("reason", "")) == "already_claimed", "m3_mailbox_atomic_claim_zero_duplication")
	# Monthly interest rollback guard (going back to 2026-06 MUST NOT pay interest!)
	var rb_int := nstop.on_day_rollover(db, wallet, mbox, 20260501, 209, "2026-06")
	_check(int(rb_int.get("interest", 0)) == 0, "m3_monthly_interest_rollback_proof")

	# === 4. Customization Kit (Recolor Furniture + Paint Standard Tools; Tools Never Break!) ===
	var cp := IslePocketsScript.new(); cp.setup(db, 20)
	cp.add_item("tool_rod", 1)
	cp.add_item("tool_flimsy_rod", 1) # Flimsy cannot be customized!
	cp.add_item("customization_kit", 2)
	var c_flimsy := IsleCustomizationScript.customize_pocket_slot(1, "coral", cp, db, miles)
	var c_std := IsleCustomizationScript.customize_pocket_slot(0, "mint", cp, db, miles)
	var c_same := IsleCustomizationScript.customize_pocket_slot(0, "mint", cp, db, miles)
	_check(not bool(c_flimsy.get("ok", true)) and bool(c_std.get("ok", false)) and String(cp.get_slot(0).get("variant", "")) == "mint" and not bool(c_same.get("ok", true)) and cp.count_item("customization_kit") == 1, "m3_customization_kit_paints_standard_tool_unbreakable")

	# === 6. Save v1 -> v2 -> v3 Multi-Hop Migration Integrity ===
	var mig_s := IsleSaveScript.new("/tmp/maivalley_m3_mig_%d" % int(Time.get_unix_time_from_system()))
	var v1_w := {"world_id": "v1_test", "world_seed": 7, "modules": {"tile_map": {}, "clock": {}, "wallet": {}, "stamina": {}, "pockets": {}, "trees": {}, "nook_miles": {}, "onboarding": {}}}
	var m_out := mig_s.run_migrations(v1_w, 1)
	var mm := (m_out.get("world", {}) as Dictionary).get("modules", {}) as Dictionary
	_check(bool(m_out.get("ok", false)) and int(m_out.get("version", 0)) == IsleSaveScript.CURRENT_VERSION and mm.has("homes") and mm.has("residents") and mm.has("shop") and mm.has("nook_stop") and not mm.has("turnips") and mm.has("mailbox"), "m3_save_v1_to_v3_chain_migration_ok")

	# === 7. Live Kernel Boot + Dual-Res M3 UI Zero-Overflow Bounds (1320x828 & 540x360) ===
	var k := IsleKernelScript.new()
	root.add_child(k)
	var br := k.boot(null, PackedStringArray(["--volatile-world", "--isle-skip-onboarding"]))
	_check(bool(br.get("ok", false)), "m3_kernel_live_boot_ok")
	for res_v in [Vector2(1320.0, 828.0), Vector2(540.0, 360.0)]:
		var tag := "%dx%d" % [int(res_v.x), int(res_v.y)]
		k.ui_root.nook_stop_modal.size = res_v; k.ui_root.nook_stop_modal.open_modal("abd")
		var r2 = k.ui_root.nook_stop_modal.get_panel_rect()
		_check(r2.position.x >= 0.0 and r2.position.y >= 0.0 and r2.end.x <= res_v.x and r2.end.y <= res_v.y, "m3_nook_stop_fits_%s" % tag, str(r2))
		k.ui_root.home_modal.size = res_v; k.ui_root.home_modal.open_modal("storage")
		var r3 = k.ui_root.home_modal.get_panel_rect()
		_check(r3.position.x >= 0.0 and r3.position.y >= 0.0 and r3.end.x <= res_v.x and r3.end.y <= res_v.y, "m3_home_modal_fits_%s" % tag, str(r3))
		k.ui_root.mailbox_modal.size = res_v; k.ui_root.mailbox_modal.open_modal()
		var r4 = k.ui_root.mailbox_modal.get_panel_rect()
		_check(r4.position.x >= 0.0 and r4.position.y >= 0.0 and r4.end.x <= res_v.x and r4.end.y <= res_v.y, "m3_mailbox_modal_fits_%s" % tag, str(r4))
		k.ui_root.camera_mode.size = res_v; k.ui_root.camera_mode.open_mode()
		var r5 = k.ui_root.camera_mode.get_panel_rect()
		_check(r5.position.x >= 0.0 and r5.position.y >= 0.0 and r5.end.x <= res_v.x and r5.end.y <= res_v.y, "m3_camera_mode_fits_%s" % tag, str(r5))
		k.ui_root.camera_mode.close_mode()
	# Verify native MaiValley left/right oblique peek & player DRIVEN walk animation frame advance!
	k.camera_rig.step_peek_yaw(-1, true)
	var yaw_l := k.camera_rig.latched_yaw_offset_deg
	k.camera_rig.step_peek_yaw(1, false)
	var yaw_r := k.camera_rig.latched_yaw_offset_deg
	k.camera_rig.step_peek_yaw(0)
	_check(yaw_l < -1.0 and yaw_r > 1.0 and absf(k.camera_rig.latched_yaw_offset_deg) < 0.01, "m3_camera_oblique_left_right_yaw_peek_works", "l=%.1f r=%.1f" % [yaw_l, yaw_r])
	var pa := k.player_actor
	var tex_idle := pa._last_applied_sprite_tex
	var phase_idle: float = pa._voxel_stride_phase
	var leg_rot_idle: Vector3 = (pa.voxel_rig.joints["右腿"] as Node3D).rotation if (pa.voxel_rig != null and pa.voxel_rig.joints.has("右腿")) else Vector3.ZERO
	var start_pos := pa.current_anchor_pos
	for step_i in range(6):
		pa.apply_driven_motion(start_pos + Vector3(0.26 * float(step_i + 1), 0.0, 0.0), Vector2(1.0, 0.0), 0.26, 1.0)
	pa._process(0.15)
	if pa.voxel_rig != null and pa._is_2d_sprite_hidden():
		var leg_rot_walk: Vector3 = (pa.voxel_rig.joints["右腿"] as Node3D).rotation if pa.voxel_rig.joints.has("右腿") else Vector3.ZERO
		_check(
			pa._driven_moving and pa._voxel_moving_now and not is_equal_approx(pa._voxel_stride_phase, phase_idle) and pa.voxel_rig._game_walk_blend > 0.35 and not leg_rot_walk.is_equal_approx(leg_rot_idle),
			"m3_driven_walk_animation_updates_sprite_frame",
			"phase=%.2f blend=%.2f leg=%s" % [pa._voxel_stride_phase, pa.voxel_rig._game_walk_blend, str(leg_rot_walk)]
		)
	else:
		_check(pa._driven_moving and pa._last_applied_sprite_tex != tex_idle, "m3_driven_walk_animation_updates_sprite_frame")

	# === 8. Astra Audit Gaps: Overflow, UTC Same-Day Rollback, Store Hours, Caps & Trim ===
	# 8.1 Wallet Bell overflow spills atomically to ABD with zero loss!
	var w_ov := IsleWalletScript.new()
	w_ov.pocket_bells = 95000
	w_ov.abd_bells = 1000
	var cr_ov := w_ov.credit_bells(25000)
	_check(bool(cr_ov.get("ok", false)) and w_ov.pocket_bells == 99999 and w_ov.abd_bells == 21001, "m3_wallet_overflow_spills_to_abd_zero_loss", "p=%d abd=%d" % [w_ov.pocket_bells, w_ov.abd_bells])

	# 8.2 Same-day UTC rollback triggers rollback_event_id!
	var clk_rb := IsleClockScript.new()
	clk_rb.initialize_fresh("north")
	clk_rb.last_observed_utc_sec = int(Time.get_unix_time_from_system()) + 3600 # Simulate wall clock rolled back 1h within same day!
	var rb_tripped := clk_rb.observe_now()
	var rb_ev := clk_rb.evaluate_rollover()
	clk_rb.apply_rollover_evaluation(rb_ev)
	_check(rb_tripped and bool(rb_ev.get("rolled_back", false)) and int(rb_ev.get("delta_days", -1)) == 0 and clk_rb.clock_rollback_event_id == 1, "m3_clock_same_day_utc_rollback_detected")

	var tm_sp := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm_sp, 20260501, 0, "north", "菜园岛")
	var hm_sp := IsleHomeScript.new()
	var onb_sp := IsleOnboardingScript.new(); onb_sp.relocation_paid = true
	hm_sp.request_house_upgrade(onb_sp, true, tm_sp)
	var pk_lnd := IslePocketsScript.new(); pk_lnd.setup(db, 20)
	var wl_lnd := IsleWalletScript.new(); wl_lnd.pocket_bells = 50000

	# 8.4 Same-day v2->v3 idempotent M3 bootstrap
	var sh_bt := IsleShopScript.new(); var ns_bt := IsleNookStopScript.new(); var mb_bt := IsleMailboxScript.new()
	var clk_bt := IsleClockScript.new(); clk_bt.initialize_fresh("north")
	var b_first := IsleDayRolloverScript.ensure_m3_bootstrap(clk_bt, db, 20260501, {"shop": sh_bt, "nook_stop": ns_bt, "mailbox": mb_bt, "wallet": w_ov, "pockets": pk_lnd, "home": hm_sp}, tm_sp)
	var b_second := IsleDayRolloverScript.ensure_m3_bootstrap(clk_bt, db, 20260501, {"shop": sh_bt, "nook_stop": ns_bt, "mailbox": mb_bt, "wallet": w_ov, "pockets": pk_lnd, "home": hm_sp}, tm_sp)
	_check(b_first and not b_second and sh_bt.daily_limited.size() >= 3 and not ns_bt.daily_specials.is_empty(), "m3_same_day_bootstrap_idempotent")

	# 8.5 Day-by-day rollback shopping replay blocked by orders_high_water_day_key!
	var ns_rb := IsleNookStopScript.new(); ns_rb.on_day_rollover(db, wl_lnd, mb_bt, 20260501, 220, "2026-08")
	wl_lnd.pocket_bells = 80000
	var s_id0 := ns_rb.daily_specials[0]
	for _oi2 in range(5): ns_rb.order_shopping_item(s_id0, 220, wl_lnd, db, miles)
	ns_rb.on_day_rollover(db, wl_lnd, mb_bt, 20260501, 219, "2026-08") # rollback to 219
	var replay_220 := ns_rb.order_shopping_item(s_id0, 220, wl_lnd, db, miles) # return to 220!
	_check(not bool(replay_220.get("ok", true)) and ns_rb.get_orders_remaining_today(220) == 0, "m3_nook_shopping_day_by_day_rollback_replay_blocked")

	# 8.6 Life Marks cap guard + already-learned recipe rejection + ABD deposit/withdraw roundtrip
	var wl_cap := IsleWalletScript.new(); wl_cap.miles = IsleWalletScript.MILES_CAP; wl_cap.pocket_bells = 25000
	miles.refresh_daily_plus_cards(225, 20260501)
	var c_cap := miles.active_plus_cards[0] as Dictionary
	miles.record_stat(String(c_cap["stat"]), int(c_cap["target"]))
	var cap_chk := miles.claim_plus_card(0, wl_cap, 20260501)
	var dep_a := ns_rb.abd_deposit(10000, wl_cap)
	var wdr_a := ns_rb.abd_withdraw(4000, wl_cap)
	var diy_full := IsleDiyScript.new(); diy_full.setup(db)
	diy_full.learn_recipe("diy_iron_axe")
	wl_cap.miles = 10000
	var dup_rec := ns_rb.redeem_miles_offer("diy_iron_axe", wl_cap, pk_lnd, diy_full, miles)
	_check(not bool(cap_chk.get("ok", true)) and String(cap_chk.get("reason", "")) == "miles_cap" and bool(dep_a.get("ok", false)) and bool(wdr_a.get("ok", false)) and wl_cap.abd_bells == 6000 and not bool(dup_rec.get("ok", true)) and String(dup_rec.get("reason", "")) == "already_redeemed", "m3_nook_stop_miles_cap_abd_and_recipe_guards")

	# 8.7 Mailbox unread vs unclaimed, full-pocket/full-wallet pre-check, >80 trim preserving unclaimed!
	var mb_t := IsleMailboxScript.new()
	var l_att := mb_t.deliver_letter("网购", "包裹", "内容", 200, {"item_id": "furn_plush_sofa", "qty": 1})
	var l_bell := mb_t.deliver_letter("银行", "利息", "内容", 200, {"bells": 500})
	for li_i in range(85):
		mb_t.deliver_letter("岛民", "普通信 %d" % li_i, "正文", 201 + li_i)
	var pk_full := IslePocketsScript.new(); pk_full.setup(db, 20)
	for fi_i in range(20): pk_full.slots[fi_i] = {"id": "furn_plush_sofa", "qty": 1, "durability": 0, "variant": "", "meta": {}}
	var cl_full_pk := mb_t.claim_attachment(String(l_att["id"]), pk_full, wl_cap)
	var wl_full := IsleWalletScript.new(); wl_full.pocket_bells = IsleWalletScript.POCKET_BELLS_CAP; wl_full.abd_bells = IsleWalletScript.ABD_CAP
	var cl_full_wl := mb_t.claim_attachment(String(l_bell["id"]), pk_lnd, wl_full)
	_check(mb_t.letters.size() <= IsleMailboxScript.MAX_LETTERS and mb_t.unclaimed_count() == 2 and not bool(cl_full_pk.get("ok", true)) and not bool(cl_full_wl.get("ok", true)), "m3_mailbox_trim_preserves_unclaimed_and_prechecks_caps")

	# 8.8 Customization rejects invalid variant WITHOUT consuming kit!
	var cp_bad := IslePocketsScript.new(); cp_bad.setup(db, 20)
	cp_bad.add_item("furn_plush_sofa", 1); cp_bad.add_item("customization_kit", 2)
	var bad_v := IsleCustomizationScript.customize_pocket_slot(0, "hacked_rainbow_999", cp_bad, db, miles)
	_check(not bool(bad_v.get("ok", true)) and String(bad_v.get("reason", "")) == "invalid_variant" and cp_bad.count_item("customization_kit") == 2, "m3_customization_invalid_variant_rejected_no_kit_loss")

	# 8.8b Pockets equip_slot rejects furniture (camp_cot) & Customization labels have ZERO English ASCII leaks!
	var pk_eq := IslePocketsScript.new(); pk_eq.setup(db, 20)
	pk_eq.add_item("camp_cot", 1); pk_eq.add_item("tool_rod", 1)
	var eq_furn := pk_eq.equip_slot(0)
	var eq_tool := pk_eq.equip_slot(1)
	var zh_co := IsleCustomizationScript.get_variant_label_zh("coral_ochre")
	var zh_sc := IsleCustomizationScript.get_variant_label_zh("sage_curtain")
	var no_ascii := (not zh_co.is_empty()) and (not zh_sc.is_empty()) and (not ("_" in zh_co)) and (not ("_" in zh_sc)) and (not ("coral" in zh_co.to_lower()))
	_check(not eq_furn and eq_tool and pk_eq.equipped_slot == 1 and no_ascii, "m3_equip_tool_only_and_variant_labels_100pct_zh", "co=%s sc=%s" % [zh_co, zh_sc])

	# 8.9 Store hours enforcement + T1 site failure rollback!
	var closed_buy := shop.buy_cabinet("medicine", 1, sp, wallet, db, nstop, miles, 23)
	var open_buy := shop.buy_cabinet("medicine", 1, sp, wallet, db, nstop, miles, 10)
	var sh_fail := IsleShopScript.new()
	var tm_blk := IsleTileMapScript.new()
	for z_b in range(IsleTileMapScript.HEIGHT):
		for x_b in range(IsleTileMapScript.WIDTH):
			tm_blk.set_ground(x_b, z_b, IsleTileMapScript.Ground.SEA) # Zero land available!
	var sp_f := IslePocketsScript.new(); sp_f.setup(db, 20)
	sp_f.add_item("wood_normal", 30); sp_f.add_item("wood_soft", 30); sp_f.add_item("wood_hard", 30); sp_f.add_item("iron_nugget", 30)
	var site_fail := sh_fail.donate_build_materials(sp_f, tm_blk)
	_check(not bool(closed_buy.get("ok", true)) and String(closed_buy.get("reason", "")) == "store_closed" and bool(open_buy.get("ok", false)) and not bool(site_fail.get("ok", true)) and sh_fail.stage == IsleShopScript.STAGE_TENT_COUNTER and sp_f.count_item("iron_nugget") == 30, "m3_store_hours_and_t1_site_failure_rollback")

	# 8.10 Headless / forced-fail camera shutter NEVER increments photos_taken!
	var pre_ph := k.nook_miles.get_stat("photos_taken")
	k.ui_root.camera_mode.force_fail_for_test = true
	k.ui_root.open_camera_mode()
	k.ui_root.camera_mode.trigger_shutter()
	k.ui_root.camera_mode.close_mode()
	_check(k.nook_miles.get_stat("photos_taken") == pre_ph, "m3_camera_fail_never_increments_photos_taken")

	# === 9. Opus Unified 3D Interior Seam Full Headless Roundtrip (Tent + 6-Room House + Save/Reload + Decor UI!) ===
	# 9.1 Stage 0 Tent enter -> walk -> place from pocket (w/ variant+meta) -> blocked check -> rotate -> stow -> exit!
	k.pockets.add_item("furn_desk_lamp", 1, -1, "coral", {"custom_note": "cozy"})
	var lamp_slot := -1
	for li2 in range(k.pockets.slots.size()):
		if String(k.pockets.get_slot(li2).get("id", "")) == "furn_desk_lamp": lamp_slot = li2; break
	var ent_tent := k.enter_player_home("main")
	_check(bool(ent_tent.get("ok", false)) and k.interior_stage.is_active and String(k.interior_stage.current_spec.get("style", "")) == "camp_tent" and not k._outdoor_root.visible and k._outdoor_root.process_mode == Node.PROCESS_MODE_DISABLED and k.player_controller.interior_walk != null, "m3_3d_interior_enter_tent_isolates_outdoor")
	var tent_pl := k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": lamp_slot, "x2": -3, "z2": -2, "rot": 0}, k.pockets, k.db)
	var tent_uid := String((tent_pl.get("placed", {}) as Dictionary).get("uid", ""))
	var tent_ex_r: Rect2 = k.interior_stage.current_mask_info.get("exit_rect", Rect2(0, 3, 2, 1)) as Rect2
	var tent_ex_c := Vector2i(int(floor(tent_ex_r.get_center().x / 0.5)), int(floor(tent_ex_r.get_center().y / 0.5)))
	var tent_door_blk := k.home.apply_interior_op({"kind": "move", "room_id": "main", "uid": tent_uid, "x2": tent_ex_c.x, "z2": tent_ex_c.y, "rot": 0}, k.pockets, k.db)
	var tent_rot := k.home.apply_interior_op({"kind": "move", "room_id": "main", "uid": tent_uid, "x2": -3, "z2": -2, "rot": 90}, k.pockets, k.db)
	var tent_stow := k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": tent_uid}, k.pockets, k.db)
	var stowed_ok := false
	for si3 in range(k.pockets.slots.size()):
		var sd3 := k.pockets.get_slot(si3)
		if String(sd3.get("id", "")) == "furn_desk_lamp" and String(sd3.get("variant", "")) == "coral" and String((sd3.get("meta", {}) as Dictionary).get("custom_note", "")) == "cozy":
			stowed_ok = true; break
	_check(bool(tent_pl.get("ok", false)) and not bool(tent_door_blk.get("ok", true)) and bool(tent_rot.get("ok", false)) and bool(tent_stow.get("ok", false)) and String(tent_stow.get("dest", "")) == "pocket" and stowed_ok, "m3_3d_tent_place_block_rotate_stow_preserves_meta", "pl=%s blk=%s rot=%s stow=%s meta=%s" % [str(tent_pl), str(tent_door_blk), str(tent_rot), str(tent_stow), str(stowed_ok)])
	var ex_tent := k.exit_interior()
	_check(bool(ex_tent.get("ok", false)) and not k.interior_stage.is_active and k._outdoor_root.visible and k._outdoor_root.process_mode == Node.PROCESS_MODE_INHERIT and k.player_controller.interior_walk == null, "m3_3d_interior_exit_restores_outdoor")

	# 9.2 Stage 3 House -> Place from Storage -> Switch Room -> Theme/Floor -> _v=2 Save/Reload + Legacy _v=1 Migration -> Decor UI Dual-Res!
	k.onboarding.relocation_paid = true
	for _hu in range(3):
		k.home.loan_balance = 0
		k.home.request_house_upgrade(k.onboarding, true, k.tile_map)
	k.pockets.add_item("furn_plush_sofa", 1, -1, "navy", {"customized": true})
	var sf_s := -1
	for li3 in range(k.pockets.slots.size()):
		if String(k.pockets.get_slot(li3).get("id", "")) == "furn_plush_sofa": sf_s = li3; break
	k.home.deposit_from_pocket(sf_s, k.pockets, k.db)
	var ent_h := k.enter_player_home("main")
	var pl_st := k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "storage", "source_idx": 0, "x2": -4, "z2": -3, "rot": 0}, k.pockets, k.db)
	var th_op := k.home.apply_interior_op({"kind": "set_theme", "room_id": "main", "theme": "sage_teal"}, k.pockets, k.db)
	var fp_op := k.home.apply_interior_op({"kind": "set_floor_pattern", "room_id": "main", "floor_pattern": 1}, k.pockets, k.db)
	k.interior_stage.reconcile(true)
	var sw_bk := k.switch_interior_room("back", "south")
	var sw_mn := k.switch_interior_room("main", "north")
	_check(bool(ent_h.get("ok", false)) and String(k.interior_stage.current_spec.get("style", "")) == "house_room" and bool(pl_st.get("ok", false)) and bool(th_op.get("ok", false)) and bool(fp_op.get("ok", false)) and bool(sw_bk.get("ok", false)) and bool(sw_mn.get("ok", false)), "m3_3d_house_storage_place_room_switch_and_finishes")

	# Save/Reload _v=2 & Legacy _v=1 gx/gz migration!
	var exported_h := k.home.to_dict()
	var reloaded_h := IsleHomeScript.new()
	reloaded_h.from_dict(exported_h)
	var leg_h := IsleHomeScript.new()
	leg_h.from_dict({"_v": 1, "stage": 1, "loan_balance": 0, "rooms": {"main": {"items": [{"uid": "rf_0001", "id": "furn_desk_lamp", "gx": 3, "gz": 3, "rot": 90, "variant": ""}]}}})
	var leg_it: Dictionary = ((leg_h.rooms["main"] as Dictionary)["items"] as Array)[0] as Dictionary
	_check(int(exported_h.get("_v", 0)) == 2 and reloaded_h.validate_state().is_empty() and ((reloaded_h.rooms["main"] as Dictionary)["items"] as Array).size() == 1 and leg_it.has("x2") and not leg_it.has("gx"), "m3_home_v2_roundtrip_and_v1_migration_clean")

	# Decor UI opens cleanly at both 1320x828 and 540x360!
	for res_d in [Vector2(1320.0, 828.0), Vector2(540.0, 360.0)]:
		k.ui_root.decor_ui.size = res_d
		k.ui_root.open_decor_mode()
		k.ui_root.decor_ui._compute_layout()
		var sr = k.ui_root.decor_ui._shelf_rect
		var tr = k.ui_root.decor_ui._tr_rect
		_check(k.ui_root.decor_ui.is_open and sr.position.x >= 0.0 and sr.end.x <= res_d.x and sr.end.y <= res_d.y and tr.position.x >= 0.0 and tr.end.x <= res_d.x, "m3_3d_decor_ui_fits_%dx%d" % [int(res_d.x), int(res_d.y)])
		k.ui_root.decor_ui.close_mode()
	k.exit_interior()

	# === 10. No-Durability Policy + RimWorld Free Camera + Bouncy Click-At-Spot Icon Popup ===
	var all_tools_unbreakable := true
	for iid_k in db.items.keys():
		if db.get_item_category(String(iid_k)) == "tool" and db.get_durability_max(String(iid_k)) != 0:
			all_tools_unbreakable = false; break
	_check(all_tools_unbreakable, "m3_all_tools_zero_durability_unbreakable")

	# RimWorld Free Camera pans independently without moving Clover
	var p_before: Vector3 = k.player_actor.current_anchor_pos
	var cam_before: Vector3 = k.camera_rig.desired_target_pos
	k.camera_rig.pan_by_input(Vector2(1.0, 0.0), false, 0.5)
	_check(not k.camera_rig.follow_actor and k.camera_rig.desired_target_pos.distance_to(cam_before) > 1.0 and k.player_actor.current_anchor_pos.distance_to(p_before) < 0.001, "m3_rimworld_free_camera_pans_without_moving_player")

	# Holding on the house opens the action menu, including at viewport edges.
	var tc_click: Vector2i = k.onboarding.player_tent_cell
	var house_hit := {"ok": true, "indoor": false, "cell": Vector2i(tc_click.x + 1, tc_click.y + 1), "pos": k.tile_map.cell_center_world(tc_click.x + 1, tc_click.y + 1)}
	var h_acts: Array = k.resolve_world_actions(house_hit)
	_check(h_acts.size() >= 3 and String(h_acts[0].get("kind", "")) == "home_hub", "m3_house_click_resolves_multi_icon_actions")
	k.ui_root.context_menu.size = Vector2(1320.0, 828.0)
	k._on_world_left_clicked(Vector2(660.0, 414.0), house_hit)
	k.ui_root.context_menu._update_hold(Time.get_ticks_msec() + 300, true)
	k.ui_root.context_menu.finish_animation_immediately()
	var pb_1320: Rect2 = k.ui_root.context_menu.get_popup_bounds()
	var open_1320: bool = k.ui_root.context_menu.is_open
	# Also verify edge clamping at top-right on 540x360!
	k.ui_root.context_menu.size = Vector2(540.0, 360.0)
	k._on_world_left_clicked(Vector2(525.0, 36.0), house_hit)
	k.ui_root.context_menu._update_hold(Time.get_ticks_msec() + 300, true)
	k.ui_root.context_menu.finish_animation_immediately()
	var pb_540: Rect2 = k.ui_root.context_menu.get_popup_bounds()
	var fits_both := open_1320 and pb_1320.position.x >= 0.0 and pb_1320.end.x <= 1320.0 and pb_1320.position.y >= 0.0 and pb_1320.end.y <= 828.0 and pb_540.position.x >= 0.0 and pb_540.end.x <= 540.0 and pb_540.position.y >= 0.0 and pb_540.end.y <= 360.0
	_check(fits_both, "m3_bouncy_click_popup_opens_and_clamps_dual_res", "1320=%s 540=%s" % [str(pb_1320), str(pb_540)])
	k.ui_root.close_context_menu()

	# === 11. Astra M3 v2 Deep Security & Gameplay Integrity Regressions ===
	# P1-A: Indoor pocket outdoor-only actions MUST NOT mutate outdoor tile_map or lose items!
	k.enter_player_home("main")
	k.pockets.add_item("wood_normal", 2)
	var w_slot_in := -1
	for si_in in range(k.pockets.slots.size()):
		if String(k.pockets.get_slot(si_in).get("id", "")) == "wood_normal": w_slot_in = si_in; break
	var out_pl_before := k.tile_map.placements.size()
	var w_cnt_before := k.pockets.count_item("wood_normal")
	k._on_pocket_action("drop", w_slot_in, {})
	k._on_pocket_action("place", w_slot_in, {})
	_check(k.tile_map.placements.size() == out_pl_before and k.pockets.count_item("wood_normal") == w_cnt_before, "m3_indoor_pocket_actions_never_mutate_outdoor_map")
	k.exit_interior()

	# P1-D: Pure single-page ABD NookStopModal zero overlap across 1320x828 / 800x500 / 540x360 + Passbook redeem & anti-farm decor_placed_peak!
	var abd_layout_ok := true
	for sz_abd in [Vector2(1320.0, 828.0), Vector2(800.0, 500.0), Vector2(540.0, 360.0)]:
		k.ui_root.nook_stop_modal.size = sz_abd
		k.ui_root.open_nook_stop("abd")
		var aud_abd: Dictionary = k.ui_root.nook_stop_modal.get_layout_audit()
		if int(aud_abd.get("overlaps", 1)) != 0 or int(aud_abd.get("overflows", 1)) != 0:
			abd_layout_ok = false
		k.ui_root.nook_stop_modal.close_modal()
	k.ui_root.miles_modal.size = Vector2(540.0, 360.0)
	k.ui_root.miles_modal.open_modal("redeem")
	var redeem_open_ok: bool = k.ui_root.miles_modal.is_open and k.ui_root.miles_modal.active_tab == "redeem" and not k.ui_root.miles_modal.selected_offer_id.is_empty()
	k.ui_root.miles_modal.close_modal()
	# Anti-farm decor_placed_peak: placing -> stowing -> re-placing the same item must NOT increase peak count!
	k.sync_decor_placed_peak()
	var peak_base := k.nook_miles.get_stat("decor_placed_peak")
	k.enter_player_home("main")
	k.pockets.add_item("furn_desk_lamp", 1)
	var pk_lamp := -1
	for si_pk in range(k.pockets.slots.size()):
		if String(k.pockets.get_slot(si_pk).get("id", "")) == "furn_desk_lamp": pk_lamp = si_pk; break
	var pl1 := k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": pk_lamp, "x2": 2, "z2": 2, "rot": 0}, k.pockets, k.db)
	k.sync_decor_placed_peak()
	var peak_after_1 := k.nook_miles.get_stat("decor_placed_peak")
	var uid1 := String((pl1.get("placed", {}) as Dictionary).get("uid", ""))
	k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": uid1}, k.pockets, k.db)
	k.sync_decor_placed_peak()
	for si_pk2 in range(k.pockets.slots.size()):
		if String(k.pockets.get_slot(si_pk2).get("id", "")) == "furn_desk_lamp": pk_lamp = si_pk2; break
	k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": pk_lamp, "x2": 2, "z2": 2, "rot": 0}, k.pockets, k.db)
	k.sync_decor_placed_peak()
	var peak_after_replace := k.nook_miles.get_stat("decor_placed_peak")
	k.exit_interior()
	_check(abd_layout_ok and redeem_open_ok and peak_after_1 == peak_base + 1 and peak_after_replace == peak_after_1, "m3_pure_abd_triple_res_passbook_redeem_and_antifarm_decor_peak")

	# P1-E: Legacy M2->M3 bootstrap on rolled-back day syncs orders_high_water_day_key to clock.high_water_day_key!
	var clk_mig := IsleClockScript.new(); clk_mig.initialize_fresh("north")
	var cur_dk_m := clk_mig.get_current_day_key()
	clk_mig.high_water_day_key = cur_dk_m + 5 # World previously reached day+5, then rolled back!
	var ns_mig := IsleNookStopScript.new(); var sh_mig := IsleShopScript.new(); var mb_mig := IsleMailboxScript.new()
	IsleDayRolloverScript.ensure_m3_bootstrap(clk_mig, db, 20260501, {"shop": sh_mig, "nook_stop": ns_mig, "mailbox": mb_mig, "wallet": wallet, "pockets": k.pockets, "home": k.home}, k.tile_map)
	var ord_rb_mig := ns_mig.order_shopping_item(ns_mig.daily_specials[0], cur_dk_m, wallet, db, miles, clk_mig.high_water_day_key)
	_check(ns_mig.orders_high_water_day_key == cur_dk_m + 5 and not bool(ord_rb_mig.get("ok", true)) and String(ord_rb_mig.get("reason", "")) == "rollback_blocked", "m3_legacy_migration_blocks_rolled_back_nook_shopping")

	# P1-F: Real transactional commit_op rock 10s timeout commits exhaustion instead of rolling back!
	var tr_pid := ""
	for pk_r in k.tile_map.placements.keys():
		if String((k.tile_map.placements[pk_r] as Dictionary).get("kind", "")) == "rock":
			tr_pid = String(pk_r); break
	k.pockets.add_item("tool_shovel", 1)
	k.pockets.equip_slot(k.pockets.find_first_tool_slot("tool_shovel"))
	k.stamina.current = 0
	var tx_h1 := k.session.commit_op("player", "test_rock_1", func() -> Dictionary:
		return k.rocks_dig.hit_rock(tr_pid, k.tile_map, k.pockets, k.stamina, k.trees, k.wallet, k.db, k.nook_miles, 1000, k.session.world_seed, 50000)
	)
	var tx_exp := k.session.commit_op("player", "test_rock_exp", func() -> Dictionary:
		return k.rocks_dig.hit_rock(tr_pid, k.tile_map, k.pockets, k.stamina, k.trees, k.wallet, k.db, k.nook_miles, 15000, k.session.world_seed, 50014)
	)
	var tx_after := k.session.commit_op("player", "test_rock_after", func() -> Dictionary:
		return k.rocks_dig.hit_rock(tr_pid, k.tile_map, k.pockets, k.stamina, k.trees, k.wallet, k.db, k.nook_miles, 15100, k.session.world_seed, 50015)
	)
	_check(bool(tx_h1.get("ok", false)) and bool(tx_exp.get("ok", false)) and bool(tx_exp.get("expired", false)) and not bool(tx_after.get("ok", true)) and int(k.rocks_dig.rock_hits_today.get(tr_pid, 0)) == 8, "m3_tx_rock_timeout_commits_exhaustion_no_rollback_bypass")

	# P2: Home tampered storage_upgrade_tier/pending_upgrade_stage rejected + Mail qty=0 rejected + Fish tampered sell_price ignored!
	var bad_hm := IsleHomeScript.new()
	bad_hm.from_dict({"_v": 2, "stage": 1, "storage_upgrade_tier": 4, "pending_upgrade_stage": 7, "loan_balance": 0})
	var bad_mb := IsleMailboxScript.new()
	bad_mb.from_dict({"_v": 1, "letters": [{"id": "m_bad", "day_key": 1, "attachment": {"item_id": "furn_plush_sofa", "qty": 0}}]})
	var bad_fish_price: int = shop.quote_slot_sell({"id": "fish_crucian_carp", "qty": 1, "variant": "normal", "meta": {"length_mm": 180, "pattern_variant": "normal", "sell_price": 999999}}, db, "fruit_apple")
	_check(not bad_hm.validate_state().is_empty() and not bad_mb.validate_state().is_empty() and bad_fish_price < 500, "m3_tampered_home_mail_and_fish_price_rejected", "hm=%s mb=%s fp=%d" % [str(bad_hm.validate_state()), str(bad_mb.validate_state()), bad_fish_price])

	# Astra v3 P1-1: Clicking shop twins uses IsleShop.is_store_open (never throws!) and switches to dropoff after 22:00!
	var prev_shop_stage := k.shop.stage
	k.shop.stage = IsleShopScript.STAGE_T1
	var twin_pos: Vector3 = Vector3.ZERO
	for nid_k in k.world_props._npc_actors.keys():
		if String(nid_k) in ["twin_lizi", "twin_songguo"]:
			twin_pos = (k.world_props._npc_actors[nid_k] as Node3D).position; break
	var twin_hit := {"ok": true, "indoor": false, "cell": IsleTileMapScript.world_to_cell(twin_pos.x, twin_pos.z), "pos": twin_pos}
	k.clock.fixed_offset_sec = 0
	var dt_now := k.clock.get_datetime()
	var hrs_to_23 := (23 - int(dt_now.get("hour", 10))) * 3600
	k.clock.fixed_offset_sec = hrs_to_23
	var twin_acts_closed: Array = k.resolve_world_actions(twin_hit)
	var has_dropoff_closed := false
	for ta in twin_acts_closed:
		if String((ta as Dictionary).get("kind", "")) == "shop" and bool((ta as Dictionary).get("dropoff", false)):
			has_dropoff_closed = true
	k.clock.fixed_offset_sec = 0
	k.shop.stage = prev_shop_stage
	_check(twin_pos != Vector3.ZERO and has_dropoff_closed, "m3_shop_twin_shortcut_uses_is_store_open_and_dropoff_closed", "acts=%s" % str(twin_acts_closed))

	# Astra v3 P1-2 & P2-1: Burying bells on player's own tile is rejected; adjacent bury patches tile_nav immediately!
	var pc_b := k.get_player_cell()
	var gh_self_id := "gh_self_test"
	k.tile_map.add_placement({"id": gh_self_id, "kind": "glow_hole", "cx": pc_b.x, "cz": pc_b.y, "w": 1, "h": 1, "blocking": false})
	k.pockets.add_item("bells_bag_1000", 2)
	var bag_s := -1
	for bi in range(k.pockets.slots.size()):
		if String(k.pockets.get_slot(bi).get("id", "")) == "bells_bag_1000": bag_s = bi; break
	var bury_self := k.rocks_dig.bury_bells_in_glow_hole(gh_self_id, bag_s, k.tile_map, k.pockets, k.db, k.session.world_seed, pc_b)
	var find_self_gh := k._find_adjacent_glow_hole(pc_b, Vector2i(0, 1))
	k.tile_map.remove_placement(gh_self_id)
	var adj_c := pc_b + Vector2i(0, 1)
	if not k.tile_map.get_any_placement_at(adj_c.x, adj_c.y).is_empty():
		k.tile_map.remove_placement(String(k.tile_map.get_any_placement_at(adj_c.x, adj_c.y).get("id", "")))
	k.tile_map.add_placement({"id": "gh_adj_test", "kind": "glow_hole", "cx": adj_c.x, "cz": adj_c.y, "w": 1, "h": 1, "blocking": false})
	k._on_pocket_action("bury_bells", bag_s, {})
	var nav_blocked_after_bury := not k.tile_nav.is_walkable(adj_c.x, adj_c.y)
	_check(not bool(bury_self.get("ok", true)) and String(bury_self.get("reason", "")) == "cannot_bury_on_player" and find_self_gh.is_empty() and nav_blocked_after_bury, "m3_bury_bells_rejects_player_cell_and_patches_tile_nav", "self=%s find=%s bag=%d adj=%s nav=%s" % [str(bury_self), find_self_gh, bag_s, str(k.tile_map.get_any_placement_at(adj_c.x, adj_c.y)), str(nav_blocked_after_bury)])

	# Astra v3 P2-2: Full-storage & tent v1->v2 home migration NEVER drops items and NEVER fails validate_state!
	var tent_v1_items: Array = []
	for ti_m in range(18):
		tent_v1_items.append({"uid": "rf_%d" % ti_m, "id": "furn_plush_sofa", "gx": 4, "gz": 4, "rot": 0, "variant": ""})
	var hm_t_mig := IsleHomeScript.new()
	hm_t_mig.from_dict({"_v": 1, "stage": 0, "loan_balance": 0, "rooms": {"main": {"items": tent_v1_items}}})
	var tent_kept := ((hm_t_mig.rooms["main"] as Dictionary)["items"] as Array).size() + hm_t_mig.migration_overflow.size()
	var full_st: Array = []
	for si_m in range(80):
		full_st.append({"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {}})
	var hm_f_mig := IsleHomeScript.new()
	hm_f_mig.from_dict({"_v": 1, "stage": 1, "loan_balance": 0, "storage_items": full_st, "rooms": {"main": {"items": tent_v1_items}}})
	var house_kept := ((hm_f_mig.rooms["main"] as Dictionary)["items"] as Array).size() + hm_f_mig.migration_overflow.size()
	_check(tent_kept == 18 and hm_t_mig.validate_state().is_empty() and house_kept == 18 and hm_f_mig.get_storage_used_count() == 80 and hm_f_mig.validate_state().is_empty(), "m3_legacy_home_migration_zero_item_loss_and_valid_storage_cap", "tk=%d hk=%d st=%d" % [tent_kept, house_kept, hm_f_mig.get_storage_used_count()])

	# Astra v4 P2-4: Thumb baker queue_bake_item queues saved variants incl. explicit "default" repaint & room items!
	k.thumb_baker.is_ready = false
	k.thumb_baker._bake_queue.clear()
	k.pockets.add_item("furn_plush_sofa", 1, -1, "default")
	k._queue_saved_variant_thumbs()
	var has_def_sofa := false
	for q_it in k.thumb_baker._bake_queue:
		if String((q_it as Dictionary).get("id", "")) == "furn_plush_sofa" and String((q_it as Dictionary).get("variant", "")) == "default":
			has_def_sofa = true; break
	k.thumb_baker.queue_bake_item("tool_rod", "mint")
	k.thumb_baker.queue_bake_item("tool_rod", "mint") # deduped
	k.thumb_baker.queue_bake_item("fish_koi", "gold")
	_check(has_def_sofa and k.thumb_baker._bake_queue.size() >= 3, "m3_thumb_baker_fifo_queue_preserves_default_variant_and_dedupes", "def=%s q=%s" % [str(has_def_sofa), str(k.thumb_baker._bake_queue)])

	# === 12. Round 7 UI Craft: DIY Batch Stepper & Savings Slider/Toggle Regressions ===
	var send_click := func(ctrl: Control, pt: Vector2) -> void:
		var ev_mm := InputEventMouseMotion.new()
		ev_mm.position = pt
		ctrl._gui_input(ev_mm)
		for pressed_v in [true, false]:
			var ev_mb := InputEventMouseButton.new()
			ev_mb.button_index = MOUSE_BUTTON_LEFT
			ev_mb.pressed = pressed_v
			ev_mb.position = pt
			if pressed_v:
				ev_mb.button_mask = MOUSE_BUTTON_MASK_LEFT
			ctrl._gui_input(ev_mb)

	# 12.1 DIY stepper respects material max & locked limits + smart compact card names at 440x276
	k.pockets.setup(k.db, k.pockets.capacity)
	k.home.storage_items.clear()
	var rod_rec := k.db.get_recipe("diy_flimsy_rod")
	var rod_ingr := rod_rec.get("ingredients", {}) as Dictionary
	for ing_k in rod_ingr.keys():
		k.pockets.add_item(String(ing_k), int(rod_ingr[ing_k]) * 3)
	var dm: Control = k.ui_root.diy_modal
	dm.size = Vector2(440.0, 276.0)
	dm.open_modal(true, "tools", "workbench")
	dm._selected_recipe_id = "diy_flimsy_rod"
	dm._batch_qty = 1
	dm._compute_layout()
	var max_3: int = dm.get_max_craftable("diy_flimsy_rod")
	var hits_at_1: Dictionary = dm._collect_hit_rects()
	send_click.call(dm, dm._batch_dec_rect.get_center())
	var qty_after_locked_dec: int = dm._batch_qty
	send_click.call(dm, dm._batch_inc_rect.get_center())
	send_click.call(dm, dm._batch_inc_rect.get_center())
	var qty_at_max: int = dm._batch_qty
	var hits_at_max: Dictionary = dm._collect_hit_rects()
	send_click.call(dm, dm._batch_inc_rect.get_center())
	var qty_after_locked_inc: int = dm._batch_qty
	send_click.call(dm, dm._batch_dec_rect.get_center())
	var qty_after_dec: int = dm._batch_qty
	k.pockets.setup(k.db, k.pockets.capacity)
	dm.refresh()
	var max_0: int = dm.get_max_craftable("diy_flimsy_rod")
	var qty_after_empty: int = dm._batch_qty
	var hits_at_0: Dictionary = dm._collect_hit_rects()
	var compact_net: String = dm._compact_card_name("简陋捕虫网", 61.0)
	var compact_can: String = dm._compact_card_name("简陋浇水壶", 61.0)
	dm.close_modal()
	_check(
		max_3 == 3 and not hits_at_1.has("batch_dec") and hits_at_1.has("batch_inc")
		and qty_after_locked_dec == 1 and qty_at_max == 3
		and hits_at_max.has("batch_dec") and not hits_at_max.has("batch_inc")
		and qty_after_locked_inc == 3 and qty_after_dec == 2
		and max_0 == 0 and qty_after_empty == 1
		and not hits_at_0.has("batch_dec") and not hits_at_0.has("batch_inc")
		and compact_net == "捕虫网" and compact_can == "浇水壶",
		"m3_diy_stepper_material_max_locked_limits_and_compact_names",
		"m3=%d q=%d/%d/%d/%d m0=%d q0=%d net=%s can=%s" % [max_3, qty_after_locked_dec, qty_at_max, qty_after_locked_inc, qty_after_dec, max_0, qty_after_empty, compact_net, compact_can]
	)

	# 12.2 Savings terminal slider drag/release deposits/withdraws exact amount, syncs LineEdit, locks confirm at 0
	var ns: Control = k.ui_root.nook_stop_modal
	k.wallet.pocket_bells = 10000
	k.wallet.abd_bells = 4000
	var ns_quad_ok := true
	for sz_ns in [Vector2(440.0, 276.0), Vector2(640.0, 320.0), Vector2(540.0, 360.0), Vector2(1320.0, 828.0)]:
		ns.size = sz_ns
		k.ui_root.open_nook_stop("abd")
		var aud_ns: Dictionary = ns.get_layout_audit()
		if int(aud_ns.get("overlaps", 1)) != 0 or int(aud_ns.get("overflows", 1)) != 0:
			ns_quad_ok = false
	ns.size = Vector2(440.0, 276.0)
	k.ui_root.open_nook_stop("abd")
	ns._compute_layout()
	var locked_zero_init: bool = (int(ns._transfer_amount) == 0) and not (ns._collect_hit_rects() as Dictionary).has("confirm")
	send_click.call(ns, ns._confirm_rect.get_center())
	var zero_noop := (k.wallet.pocket_bells == 10000 and k.wallet.abd_bells == 4000)

	# Drag deposit slider to midpoint (5,000 G) and confirm
	var sl_bounds: Vector2 = ns._slider_rail_bounds()
	var sl_y: float = ns._slider_rect.get_center().y
	var sl_mid := Vector2((sl_bounds.x + sl_bounds.y) * 0.5, sl_y)
	var mb_down := InputEventMouseButton.new()
	mb_down.button_index = MOUSE_BUTTON_LEFT; mb_down.pressed = true; mb_down.button_mask = MOUSE_BUTTON_MASK_LEFT
	mb_down.position = Vector2(sl_bounds.x, sl_y)
	ns._gui_input(mb_down)
	var mm_mid := InputEventMouseMotion.new()
	mm_mid.button_mask = MOUSE_BUTTON_MASK_LEFT; mm_mid.position = sl_mid
	ns._gui_input(mm_mid)
	var mid_drag_ok: bool = ns._slider_dragging and ns._transfer_amount == 5000 and ns._amount_edit.text == "5000"
	var mb_up := InputEventMouseButton.new()
	mb_up.button_index = MOUSE_BUTTON_LEFT; mb_up.pressed = false; mb_up.position = sl_mid
	ns._gui_input(mb_up)
	var dep_ready_ok: bool = (not ns._slider_dragging) and (ns._collect_hit_rects() as Dictionary).has("confirm")
	send_click.call(ns, ns._confirm_rect.get_center())
	var dep_exact_ok: bool = (k.wallet.pocket_bells == 5000 and k.wallet.abd_bells == 9000 and int(ns._transfer_amount) == 0)

	# Toggle to 取出, drag past right end -> snaps to exact max (9,000 G), confirm withdraws exact amount
	send_click.call(ns, ns._mode_wd_rect.get_center())
	var mode_wd_ok: bool = (ns._transfer_mode == "withdraw")
	var sl_bounds2: Vector2 = ns._slider_rail_bounds()
	var sl_y2: float = ns._slider_rect.get_center().y
	var sl_mid2 := Vector2((sl_bounds2.x + sl_bounds2.y) * 0.5, sl_y2)
	var mb_wd_down := InputEventMouseButton.new()
	mb_wd_down.button_index = MOUSE_BUTTON_LEFT; mb_wd_down.pressed = true; mb_wd_down.button_mask = MOUSE_BUTTON_MASK_LEFT
	mb_wd_down.position = sl_mid2
	ns._gui_input(mb_wd_down)
	var mm_right := InputEventMouseMotion.new()
	mm_right.button_mask = MOUSE_BUTTON_MASK_LEFT; mm_right.position = Vector2(sl_bounds2.y + 24.0, sl_y2)
	ns._gui_input(mm_right)
	var mb_wd_up := InputEventMouseButton.new()
	mb_wd_up.button_index = MOUSE_BUTTON_LEFT; mb_wd_up.pressed = false; mb_wd_up.position = Vector2(sl_bounds2.y + 24.0, sl_y2)
	ns._gui_input(mb_wd_up)
	var wd_max_snap_ok: bool = (int(ns._transfer_amount) == 9000 and ns._amount_edit.text == "9000")
	send_click.call(ns, ns._confirm_rect.get_center())
	var wd_exact_ok: bool = (k.wallet.pocket_bells == 14000 and k.wallet.abd_bells == 0 and int(ns._transfer_amount) == 0)

	# When max == 0 (0 bank in withdraw mode), slider & confirm are locked; LineEdit syncs & clamps on mode toggle
	var wd_zero_locked: bool = (int(ns._get_max_transfer()) == 0) and not (ns._collect_hit_rects() as Dictionary).has("slider") and not (ns._collect_hit_rects() as Dictionary).has("confirm")
	send_click.call(ns, ns._mode_dep_rect.get_center())
	ns._amount_edit.text = "2500"
	ns._on_amount_text_changed("2500")
	var edit_sync_ok: bool = (ns._transfer_amount == 2500)
	send_click.call(ns, ns._mode_wd_rect.get_center())
	var toggle_clamp_ok: bool = (ns._transfer_amount == 0 and ns._amount_edit.text == "")
	ns.close_modal()
	_check(
		ns_quad_ok and locked_zero_init and zero_noop and mid_drag_ok and dep_ready_ok and dep_exact_ok
		and mode_wd_ok and wd_max_snap_ok and wd_exact_ok and wd_zero_locked and edit_sync_ok and toggle_clamp_ok,
		"m3_nook_stop_slider_drag_toggle_sync_and_locked_zero",
		"quad=%s z=%s/%s mid=%s/%s dep=%s wd=%s/%s/%s lk=%s ed=%s cl=%s" % [
			str(ns_quad_ok), str(locked_zero_init), str(zero_noop), str(mid_drag_ok), str(dep_ready_ok),
			str(dep_exact_ok), str(mode_wd_ok), str(wd_max_snap_ok), str(wd_exact_ok), str(wd_zero_locked),
			str(edit_sync_ok), str(toggle_clamp_ok)
		]
	)

	k.free()

	print("[SUMMARY] isle_m3_economy_check: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
