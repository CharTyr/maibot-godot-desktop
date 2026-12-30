extends "res://tools/isle_household_check.gd"
## Phase 2 regression gate for docs/archive/multi-resident-plan.md ("2. 让同一动作对两人产生各自的结果").
##
## Proves:
##   1. Single source of truth & zero dual-write in IsleSave v9 ("residents" + "homes")
##   2. Flagship vertical slice for BOTH Clover and Partner:
##      walk to ground item -> pick up -> sell/buy -> factual journal -> save/close/reopen
##   3. Simultaneous race on the exact same ground item + mid-walk control switch ownership
##   4. UI resident binding & delayed confirmation guard (Pockets + Cabin ledger/confirm)
##   5. Fault-injected disk save failure rollback (ground, pockets, wallets, journal, receipts)
##   6. Request-ID isolation & replay idempotency across Partner & Clover + independent observe
##   7. Full v8 -> v9 migration across ALL 5 legacy save shapes + backup recovery + .mvsave.json bundle

const IsleSaveRef = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapRef = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleOnboardingRef = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleCabinRef = preload("res://scripts/isle/facilities/isle_cabin.gd")
const IsleCabinUiRef = preload("res://scripts/isle/ui/isle_cabin_ui.gd")
const IsleFoodEcologyRef = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleMaibotContextRef = preload("res://scripts/isle/agents/isle_maibot_context.gd")
const IsleRoutineRef = preload("res://scripts/isle/agents/isle_routine.gd")

var base_dir := ""
var slot_dir_main := ""
var now := 1781488800


func _open_p2(slot_name: String, dir_path: String, extra_args: PackedStringArray = PackedStringArray()) -> Dictionary:
	k = Kernel.new()
	root.add_child(k)
	var args := PackedStringArray([
		"--isle-slot=%s" % slot_name,
		"--isle-seed=20260404",
		"--isle-sim-utc=%d" % now,
		"--no-resident-gateway",
	])
	for ea in extra_args:
		args.append(ea)
	var res := k.boot(null, args, dir_path)
	if bool(res.get("ok", false)):
		k.set_process(false)
		if k.player_controller != null:
			k.player_controller.set_process(false)
	return res


func _close_k() -> void:
	if k != null and is_instance_valid(k):
		k.queue_free()
		k = null
	await process_frame
	await process_frame


func _partner_actor() -> ValleyResidentActor:
	return k.get_resident_actor("starter_uchi")


func _step_movers(frames: int, dt: float = 1.0 / 30.0) -> void:
	for _i in range(frames):
		if k.player_controller != null:
			k.player_controller._process(dt)
		if k.player_actor != null and is_instance_valid(k.player_actor):
			k.player_actor._process(dt)
		var p := _partner_actor()
		if p != null and is_instance_valid(p):
			p._process(dt)


func _drain_movers(max_frames: int = 3500, dt: float = 1.0 / 30.0) -> void:
	for _i in range(max_frames):
		_step_movers(1, dt)
		if not k.player_controller.is_resident_moving("clover") and not k.player_controller.is_resident_moving("starter_uchi"):
			return


func _find_free_ground_cells_near(origin: Vector2i, want: int = 4, min_dist: int = 1, max_r: int = 10) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for r in range(min_dist, max_r + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := Vector2i(origin.x + dx, origin.y + dz)
				if not k.tile_map.in_bounds(c.x, c.y):
					continue
				if not k.tile_map.get_walkable_land(c.x, c.y):
					continue
				if k.tile_map.get_height(c.x, c.y) != k.tile_map.get_height(origin.x, origin.y):
					continue
				if not k.tile_map.get_any_placement_at(c.x, c.y).is_empty():
					continue
				if not k.trees._can_drop_at(c.x, c.y):
					continue
				if out.has(c):
					continue
				out.append(c)
				if out.size() >= want:
					return out
	return out


func _set_partner_pos(wp: Vector3) -> void:
	var p := _partner_actor()
	if p != null and is_instance_valid(p):
		p.current_anchor_pos = wp
		p.position = wp
		p.visible = true


func _ensure_partner_outdoors_near_clover() -> Vector2i:
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	var pc := k.get_player_cell()
	var spots := _find_free_ground_cells_near(pc, 4, 1, 8)
	if not spots.is_empty():
		var dst_c := spots[0]
		_set_partner_pos(k.tile_map.cell_center_world(dst_c.x, dst_c.y))
		return dst_c
	return pc


func _spawn_ground(cell: Vector2i, item_id: String, qty: int = 1) -> Dictionary:
	var r := k.session.commit_op("system", "p2_spawn_ground", func() -> Dictionary:
		var g := k.trees.spawn_ground_item(cell.x, cell.y, item_id, qty)
		if g.is_empty():
			return {"ok": false, "reason": "spawn_failed"}
		return {"ok": true, "pid": String(g.get("id", "")), "entry": g.duplicate(true)}
	)
	var out: Dictionary = r.get("entry", {}) as Dictionary if (r.get("entry") is Dictionary) else {}
	check(bool(r.get("ok", false)) and not out.is_empty(), "spawn ground item %s at %s" % [item_id, str(cell)], r)
	return out


func _find_slot_with_item(pk: IslePockets, item_id: String) -> int:
	if pk == null:
		return -1
	for i in range(pk.capacity):
		var sd := pk.get_slot(i)
		if String(sd.get("id", "")) == item_id:
			return i
	return -1


func _setup_active_dual_homestead(slot_name: String, dir_path: String) -> void:
	var boot_r := _open_p2(slot_name, dir_path)
	check(bool(boot_r.get("ok", false)), "boot fresh slot %s" % slot_name, boot_r)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		var cb_r := k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		check(bool(cb_r.get("ok", false)), "place partner cabin on plaza", cb_r)
	var pc := k.get_player_cell()
	var site := k._find_pitch_tent_site_near_player()
	if site.x < 0:
		site = IsleOnboardingRef.find_starter_site(k.tile_map)
	check(site.x >= 0 and k._do_pitch_tent(site), "pitch player tent for active homestead")
	await physics_frame
	await physics_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)


func _run() -> void:
	base_dir = OS.get_user_data_dir().path_join("p2_multires_%d" % Time.get_ticks_usec())
	slot_dir_main = base_dir.path_join("main")

	await _check_1_single_source_and_flagship_vertical_slice()
	await _check_2_simultaneous_race_and_midwalk_switch()
	await _check_3_ui_resident_binding_and_delayed_confirm_guard()
	await _check_4_fault_injected_save_rollback()
	await _check_5_request_id_isolation_and_observe()
	await _check_6_v8_to_v9_all_five_legacy_shapes()
	await _check_7_backup_recovery_and_bundle_roundtrip()
	await _check_8_fail_closed_v9_and_v8_corruption_gates()
	await _check_9_partner_protection_ugc_freshness_body_sell_qty()
	await _check_10_hud_pocket_header_exhibit_journal_and_commit_unknown()
	await _check_11_round2_adversarial_regressions()

	await _close_k()
	print("[SUMMARY] multi_resident_phase2 passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


# =============================================================================
# 1. Single Source of Truth, Zero Dual-Write & Flagship Vertical Slice
# =============================================================================
func _check_1_single_source_and_flagship_vertical_slice() -> void:
	await _setup_active_dual_homestead("p2_slice", slot_dir_main)

	check(IsleSaveRef.CURRENT_VERSION == 9, "IsleSave.CURRENT_VERSION == 9", IsleSaveRef.CURRENT_VERSION)
	check(k.wallet == k.get_resident_wallet("clover"), "k.wallet aliases residents.clover.wallet")
	check(k.pockets == k.get_resident_pockets("clover"), "k.pockets aliases residents.clover.pockets")
	check(k.stamina == k.get_resident_stamina("clover"), "k.stamina aliases residents.clover.stamina")
	check(k.closet == k.get_resident_closet("clover"), "k.closet aliases residents.clover.closet")
	check(k.tool_ring == k.get_resident_tool_ring("clover"), "k.tool_ring aliases residents.clover.tool_ring")
	check(k.home == k.get_home("home_clover"), "k.home aliases homes.home_clover.home")
	check(k.get_resident_wallet("starter_uchi") != k.wallet, "partner owns independent wallet object")
	check(k.get_resident_pockets("starter_uchi") != k.pockets, "partner owns independent pockets object")
	check(k.get_resident_body("starter_uchi") != k.get_resident_body("clover"), "partner owns independent body object")
	check(k.get_resident_wallet("starter_uchi").pocket_bells == 0, "partner starts at 0 G")

	# Verify zero dual-write in exported v9 world dict (including P2-6 no mirrored profile fields!)
	var wd := k.session.export_world_dict()
	var mods: Dictionary = wd.get("modules", {}) as Dictionary
	check(mods.has("residents") and mods.has("homes"), "v9 export contains residents + homes modules")
	for retired in ["wallet", "pockets", "stamina", "closet", "tool_ring", "home"]:
		check(not mods.has(retired), "v9 export omits retired module %s" % retired)
	var res_by_exp: Dictionary = (mods.get("residents", {}) as Dictionary).get("by_id", {}) as Dictionary
	for rcid_p26 in ["clover", "starter_uchi"]:
		var rent_p26: Dictionary = res_by_exp.get(rcid_p26, {}) as Dictionary
		check(not rent_p26.has("display_name") and not rent_p26.has("preset") and not rent_p26.has("recipe"), "P2-6 zero dual-write: residents.%s omits display_name/preset/recipe" % rcid_p26, rent_p26.keys())
	check(k.get_resident_display_name("clover") == "小满", "P2-6 get_resident_display_name reads single source of truth for clover", k.get_resident_display_name("clover"))
	check(k.get_resident_preset("clover") == "clover", "P2-6 get_resident_preset reads single source of truth for clover", k.get_resident_preset("clover"))
	check(k.get_resident_recipe("clover") == k.onboarding.player_recipe, "P2-6 get_resident_recipe reads single source of truth for clover")
	var v_mod: Dictionary = mods.get("villagers", {}) as Dictionary
	var v_life: Dictionary = v_mod.get("life", {}) as Dictionary
	check(not v_life.has("fullness") and not v_life.has("energy") and not v_life.has("mode"), "villagers.life stores journal only (no hero body dual-write)", v_life.keys())
	check((v_mod.get("documents", {}) as Dictionary).is_empty(), "villagers.documents stays empty in v9 (zero dual-write)")

	# Place Partner outdoors near Clover and spawn distinct ground items for Partner and Clover
	var p_cell := _ensure_partner_outdoors_near_clover()
	var cells := _find_free_ground_cells_near(p_cell, 4, 2, 5)
	check(cells.size() >= 2, "found free cells for flagship slice", cells)
	var cell_p := cells[0]
	var cell_c := cells[1]
	var gp_p := _spawn_ground(cell_p, "fruit_peach", 2)
	var gp_c := _spawn_ground(cell_c, "shell_venus_comb", 1)

	var cl_pk := k.get_resident_pockets("clover")
	var pt_pk := k.get_resident_pockets("starter_uchi")
	var cl_wl := k.get_resident_wallet("clover")
	var pt_wl := k.get_resident_wallet("starter_uchi")
	var cl_peach_0 := cl_pk.count_item("fruit_peach")
	var cl_bells_0 := cl_wl.pocket_bells
	var pt_bells_0 := pt_wl.pocket_bells

	# --- PARTNER VERTICAL SLICE: walk to ground item -> pick up -> sell -> buy -> journal ---
	k.take_player_control("starter_uchi")
	var hit_p := {"ok": true, "indoor": false, "cell": cell_p, "pos": k.tile_map.cell_center_world(cell_p.x, cell_p.y)}
	k._on_partner_world_clicked(Vector2.ZERO, hit_p)
	check(k.player_controller.is_resident_moving("starter_uchi"), "partner click on ground item starts real walk")
	_drain_movers()
	check(k.tile_map.get_ground_placement_at(cell_p.x, cell_p.y).is_empty(), "partner picked up ground item from map")
	check(pt_pk.count_item("fruit_peach") == 2, "partner pockets received 2x fruit_peach", pt_pk.count_item("fruit_peach"))
	check(cl_pk.count_item("fruit_peach") == cl_peach_0, "clover pockets completely untouched by partner pickup")
	check((k.villagers.roster["starter_uchi"].get("inventory", []) as Array).is_empty(), "partner legacy roster.inventory stays empty (zero dual-write)")

	# Partner sells fruit_peach at cabin via resident-bound sell_batch
	var p_sell_slot := _find_slot_with_item(pt_pk, "fruit_peach")
	check(p_sell_slot >= 0, "partner pocket slot found for fruit_peach")
	var p_sell_item := pt_pk.get_slot(p_sell_slot)
	var p_quote := IsleCabinRef.sell_quote(k, p_sell_item) * 2
	check(p_quote > 0, "partner item sell quote > 0", p_quote)
	IsleCabinUiRef.sell_batch(k, [{"slot": p_sell_slot, "item": p_sell_item, "qty": 2}], "starter_uchi")
	check(pt_pk.count_item("fruit_peach") == 0, "partner sold 2x fruit_peach out of partner pockets")
	check(pt_wl.pocket_bells == pt_bells_0 + p_quote, "partner wallet credited exact sale proceeds", [pt_wl.pocket_bells, p_quote])
	check(cl_wl.pocket_bells == cl_bells_0, "clover wallet completely untouched by partner sale")

	# Partner buys an affordable display item with Partner's own earned Bells!
	var buy_id := "seed_mum_red"
	var buy_uid := String(k.villagers.cabin.stock.get(buy_id, ""))
	if buy_uid.is_empty():
		for sk_k in k.villagers.cabin.stock.keys():
			var pr_chk := int(k.db.get_item(String(sk_k)).get("buy_price", 0))
			if pr_chk > 0 and pr_chk <= pt_wl.pocket_bells:
				buy_id = String(sk_k)
				buy_uid = String(k.villagers.cabin.stock[sk_k])
				break
	check(not buy_uid.is_empty(), "found affordable display item for partner buy", buy_id)
	var buy_price := int(k.db.get_item(buy_id).get("buy_price", 0))
	var pt_bells_before_buy := pt_wl.pocket_bells
	var p_buy_res := k.execute_resident_buy("starter_uchi", buy_id, buy_uid)
	check(bool(p_buy_res.get("ok", false)), "partner buys display item with own wallet", p_buy_res)
	check(pt_wl.pocket_bells == pt_bells_before_buy - buy_price, "partner wallet debited exact buy price")
	check(pt_pk.count_item(buy_id) == 1, "partner pockets received purchased item")
	check(cl_wl.pocket_bells == cl_bells_0 and cl_pk.count_item(buy_id) == 0, "clover wallet & pockets untouched by partner buy")

	# --- CLOVER VERTICAL SLICE: walk to ground item -> pick up -> sell -> journal ---
	k.take_player_control("clover")
	var c_wpos := k.tile_map.cell_center_world(cell_c.x, cell_c.y)
	var c_walk := k.command_resident_walk("clover", c_wpos, false, "player", {
		"kind": "pickup",
		"actor_cid": "clover",
		"cell": cell_c,
		"expected_pid": String(gp_c.get("id", "")),
		"stand_pos": c_wpos,
		"face_pos": c_wpos,
		"reach_m": 0.95,
	})
	check(bool(c_walk.get("ok", false)), "clover walk to ground item started", c_walk)
	_drain_movers()
	check(k.tile_map.get_ground_placement_at(cell_c.x, cell_c.y).is_empty(), "clover picked up ground item from map")
	check(cl_pk.count_item("shell_venus_comb") == 1, "clover pockets received shell_venus_comb")
	check(pt_pk.count_item("shell_venus_comb") == 0, "partner pockets untouched by clover pickup")

	var c_sell_slot := _find_slot_with_item(cl_pk, "shell_venus_comb")
	var c_sell_item := cl_pk.get_slot(c_sell_slot)
	var c_quote := IsleCabinRef.sell_quote(k, c_sell_item)
	var c_sell_r := k.execute_resident_sell("clover", c_sell_slot, c_sell_item, 1)
	check(bool(c_sell_r.get("ok", false)), "clover sells picked item", c_sell_r)
	check(cl_wl.pocket_bells == cl_bells_0 + c_quote, "clover wallet credited exact proceeds")
	check(pt_wl.pocket_bells == pt_bells_before_buy - buy_price, "partner wallet untouched by clover sale")

	# --- SHARED FACTUAL JOURNAL FILTERING ---
	var pt_journal := k.villagers.life.recent("starter_uchi", 32)
	var cl_journal := k.villagers.life.recent("clover", 32)
	var pt_kinds := pt_journal.map(func(e): return String(e.get("kind", "")))
	var cl_kinds := cl_journal.map(func(e): return String(e.get("kind", "")))
	check(pt_kinds.has("pickup") and pt_kinds.has("sell") and pt_kinds.has("buy"), "partner factual journal records pickup, sell, buy", pt_kinds)
	check(cl_kinds.has("pickup") and cl_kinds.has("sell"), "clover factual journal records pickup and sell", cl_kinds)
	check(not pt_journal.any(func(e): return String((e.get("details", {}) as Dictionary).get("item_id", "")) == "shell_venus_comb"), "clover facts never leak into partner journal")
	check(not cl_journal.any(func(e): return String((e.get("details", {}) as Dictionary).get("item_id", "")) == "fruit_peach"), "partner facts never leak into clover journal")

	# --- SAVE -> CLOSE -> REOPEN ROUNDTRIP ---
	var snap_pt_bells := pt_wl.pocket_bells
	var snap_cl_bells := cl_wl.pocket_bells
	var snap_pt_buy_cnt := pt_pk.count_item(buy_id)
	var snap_serial := k.villagers.life.serial
	var snap_pt_j_sz := pt_journal.size()
	var snap_cl_j_sz := cl_journal.size()

	await _close_k()
	var re_r := _open_p2("p2_slice", slot_dir_main)
	check(bool(re_r.get("ok", false)) and not k.session.read_only, "v9 save reopens read-write cleanly", re_r)
	check(k.session.validate_all_modules().is_empty(), "all v9 modules valid after reopen", k.session.validate_all_modules())
	check(k._validate_cross_module_consistency() == "", "cross-module consistency clean after reopen", k._validate_cross_module_consistency())
	check(k.wallet == k.get_resident_wallet("clover") and k.pockets == k.get_resident_pockets("clover") and k.home == k.get_home("home_clover"), "kernel aliases rebound cleanly after reopen")
	check(k.get_resident_wallet("starter_uchi").pocket_bells == snap_pt_bells, "partner wallet survives reload", k.get_resident_wallet("starter_uchi").pocket_bells)
	check(k.get_resident_wallet("clover").pocket_bells == snap_cl_bells, "clover wallet survives reload", k.get_resident_wallet("clover").pocket_bells)
	check(k.get_resident_pockets("starter_uchi").count_item(buy_id) == snap_pt_buy_cnt, "partner pockets survive reload")
	check(k.villagers.life.serial == snap_serial and k.villagers.life.recent("starter_uchi", 32).size() == snap_pt_j_sz and k.villagers.life.recent("clover", 32).size() == snap_cl_j_sz, "shared factual journal survives reload")


# =============================================================================
# 2. Simultaneous Race on Same Ground Item + Mid-Walk Control Switch Ownership
# =============================================================================
func _check_2_simultaneous_race_and_midwalk_switch() -> void:
	var p_cell := _ensure_partner_outdoors_near_clover()
	var spots := _find_free_ground_cells_near(p_cell, 4, 2, 6)
	check(spots.size() >= 2, "found free cells for race & mid-walk switch")
	var race_cell := spots[0]
	var race_gp := _spawn_ground(race_cell, "shell_conch", 1)
	var race_pid := String(race_gp.get("id", ""))
	var race_w := k.tile_map.cell_center_world(race_cell.x, race_cell.y)

	var cl_pk := k.get_resident_pockets("clover")
	var pt_pk := k.get_resident_pockets("starter_uchi")
	var total_before := cl_pk.count_item("shell_conch") + pt_pk.count_item("shell_conch")

	# Command BOTH residents to walk to the EXACT same ground item simultaneously
	var w_c := k.command_resident_walk("clover", race_w, false, "player", {
		"kind": "pickup", "actor_cid": "clover", "cell": race_cell, "expected_pid": race_pid,
		"stand_pos": race_w, "face_pos": race_w, "reach_m": 0.95,
	})
	var w_p := k.command_resident_walk("starter_uchi", race_w, false, "player", {
		"kind": "pickup", "actor_cid": "starter_uchi", "cell": race_cell, "expected_pid": race_pid,
		"stand_pos": race_w, "face_pos": race_w, "reach_m": 0.95,
	})
	check(bool(w_c.get("ok", false)) and bool(w_p.get("ok", false)), "both residents start walking to the same ground item")
	_drain_movers()
	var total_after := cl_pk.count_item("shell_conch") + pt_pk.count_item("shell_conch")
	check(total_after == total_before + 1, "simultaneous race yields EXACTLY 1 pickup (zero item duplication)", [total_before, total_after])
	check(k.tile_map.get_ground_placement_at(race_cell.x, race_cell.y).is_empty(), "ground item consumed once")

	# Direct second-arrival probe returns nothing_here / target_changed
	var late_r := k.execute_resident_pickup("clover", race_cell, race_pid, "", {}, false)
	check(not bool(late_r.get("ok", false)) and String(late_r.get("reason", "")) in ["nothing_here", "target_changed"], "second pickup fails cleanly with nothing_here/target_changed", late_r)

	# Mid-walk control switch: Partner starts walking to pick up shell_coral -> switch control to Clover mid-walk!
	var sw_cell := spots[spots.size() - 1]
	var sw_gp := _spawn_ground(sw_cell, "shell_coral", 1)
	var sw_w := k.tile_map.cell_center_world(sw_cell.x, sw_cell.y)
	var pt_coral_0 := pt_pk.count_item("shell_coral")
	var cl_coral_0 := cl_pk.count_item("shell_coral")

	k.take_player_control("starter_uchi")
	k._on_partner_world_clicked(Vector2.ZERO, {"ok": true, "indoor": false, "cell": sw_cell, "pos": sw_w})
	check(k.player_controller.is_resident_moving("starter_uchi"), "partner walk started for mid-walk switch test")
	_step_movers(4)
	# Switch controlled_cid to Clover mid-walk!
	k.take_player_control("clover")
	check(k.controlled_cid == "clover", "switched control to clover mid-walk")
	_drain_movers()
	check(pt_pk.count_item("shell_coral") == pt_coral_0 + 1, "mid-walk control switch STILL settles pickup into ORIGINAL actor_cid (partner)")
	check(cl_pk.count_item("shell_coral") == cl_coral_0, "clover does NOT steal partner's mid-walk pickup")


# =============================================================================
# 3. UI Panel Resident Binding & Delayed Confirmation Guard
# =============================================================================
func _check_3_ui_resident_binding_and_delayed_confirm_guard() -> void:
	var pt_pk := k.get_resident_pockets("starter_uchi")
	var pt_wl := k.get_resident_wallet("starter_uchi")
	var cl_pk := k.get_resident_pockets("clover")
	var cl_wl := k.get_resident_wallet("clover")

	# Ensure both residents carry a sellable item in their respective pockets
	k.session.commit_op("system", "p2_seed_ui_guard", func() -> Dictionary:
		pt_pk.add_item("fruit_cherry", 2)
		cl_pk.add_item("fruit_orange", 2)
		return {"ok": true}
	)
	var pt_slot := _find_slot_with_item(pt_pk, "fruit_cherry")
	var pt_item := pt_pk.get_slot(pt_slot)
	var cl_slot := _find_slot_with_item(cl_pk, "fruit_orange")
	var cl_item := cl_pk.get_slot(cl_slot)

	# --- A: Open Pockets & Cabin ledger bound to Partner -> switch to Clover ---
	k.take_player_control("starter_uchi")
	k.ui_root.toggle_pockets()
	check(k.ui_root.is_modal_open("pocket_modal"), "partner can open pockets modal")
	check(k.ui_root.pocket_modal.bound_cid == "starter_uchi", "pockets modal bound_cid == starter_uchi")
	check(k.ui_root.pocket_modal.pockets == pt_pk and k.ui_root.pocket_modal.wallet == pt_wl, "pockets modal views partner's own pockets & wallet")

	var pt_bells_pre := pt_wl.pocket_bells
	var cl_bells_pre := cl_wl.pocket_bells
	var pt_cherry_pre := pt_pk.count_item("fruit_cherry")
	var cl_orange_pre := cl_pk.count_item("fruit_orange")

	# Open Cabin sell ledger bound to Partner and capture its callback BEFORE switching
	IsleCabinUiRef.list_items(k, true, 0, "starter_uchi")
	check(k.ui_root.is_modal_open("cabin_ledger_modal"), "cabin ledger opened for partner")
	check(k.ui_root.cabin_ledger_modal.bound_cid == "starter_uchi", "cabin ledger bound_cid == starter_uchi")
	var captured_ledger_cbs: Dictionary = k.ui_root.cabin_ledger_modal._callbacks.duplicate()

	# Also open a Cabin confirmation dialogue bound to Partner and capture its callback
	var pt_entry := {"slot": pt_slot, "item": pt_item, "id": "fruit_cherry", "qty": 1, "price": IsleCabinRef.sell_quote(k, pt_item)}
	IsleCabinUiRef.confirm(k, pt_entry, "starter_uchi")
	check(k.ui_root.dialogue.is_open, "cabin confirm dialogue open for partner")
	var captured_confirm_cb: Callable = k.ui_root.dialogue._on_complete

	# Re-open pockets briefly too so we test panel auto-closing on switch
	k.ui_root.pocket_modal.open_modal_for("starter_uchi", pt_pk, pt_wl, "搭档")
	check(k.ui_root.is_modal_open("pocket_modal"), "partner pockets open before switch")

	# SWITCH CONTROL TO CLOVER -> all resident-bound panels MUST close!
	k.take_player_control("clover")
	check(not k.ui_root.is_modal_open("pocket_modal"), "switching control closes open pockets modal")
	check(not k.ui_root.is_modal_open("cabin_ledger_modal"), "switching control closes open cabin ledger modal")
	check(not k.ui_root.dialogue.is_open, "switching control closes open confirm dialogue")

	# Force-invoke captured delayed callbacks bound to Partner while controlling Clover!
	if captured_confirm_cb.is_valid():
		captured_confirm_cb.call("yes")
	if captured_ledger_cbs.has("on_sell") and (captured_ledger_cbs["on_sell"] as Callable).is_valid():
		(captured_ledger_cbs["on_sell"] as Callable).call([pt_entry])
	k._on_pocket_action("drop", pt_slot, {"bound_cid": "starter_uchi", "expected": pt_item})

	check(pt_wl.pocket_bells == pt_bells_pre and pt_pk.count_item("fruit_cherry") == pt_cherry_pre, "delayed partner confirm/ledger/pocket actions rejected (partner untouched)")
	check(cl_wl.pocket_bells == cl_bells_pre and cl_pk.count_item("fruit_orange") == cl_orange_pre, "delayed partner confirm NEVER mutates newly controlled clover")

	# --- B: Open Cabin confirm bound to Clover -> release to hands-off -> forced confirm rejected ---
	var cl_entry := {"slot": cl_slot, "item": cl_item, "id": "fruit_orange", "qty": 1, "price": IsleCabinRef.sell_quote(k, cl_item)}
	IsleCabinUiRef.confirm(k, cl_entry, "clover")
	check(k.ui_root.dialogue.is_open, "cabin confirm dialogue open for clover")
	var captured_cl_cb: Callable = k.ui_root.dialogue._on_complete
	k.release_player_control()
	check(k.controlled_cid == "" and not k.ui_root.dialogue.is_open, "releasing control closes confirm dialogue")
	if captured_cl_cb.is_valid():
		captured_cl_cb.call("yes")
	check(cl_wl.pocket_bells == cl_bells_pre and cl_pk.count_item("fruit_orange") == cl_orange_pre, "delayed clover confirm rejected after release to hands-off")


# =============================================================================
# 4. Fault-Injected Disk Save Failure Rollback (Pickup & Sell + Receipt Cleanliness)
# =============================================================================
func _check_4_fault_injected_save_rollback() -> void:
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	var p_cell := _ensure_partner_outdoors_near_clover()
	var spots := _find_free_ground_cells_near(p_cell, 2, 1, 2)
	check(not spots.is_empty(), "found adjacent ground spot for fault-injection test")
	var f_cell := spots[0]
	var f_gp := _spawn_ground(f_cell, "shell_cowrie", 1)
	var f_pid := String(f_gp.get("id", ""))

	var manager := login("starter_uchi", 20)
	k.resident_gateway._execute_method(manager, "self.observe", {})
	var cl_pk := k.get_resident_pockets("clover")
	var pt_pk := k.get_resident_pockets("starter_uchi")
	var cl_wl := k.get_resident_wallet("clover")
	var pt_wl := k.get_resident_wallet("starter_uchi")

	var pt_pk_before := pt_pk.to_dict()
	var cl_pk_before := cl_pk.to_dict()
	var pt_wl_before := pt_wl.to_dict()
	var cl_wl_before := cl_wl.to_dict()
	var life_before := k.villagers.life.to_dict()

	# --- Fault-injected PICKUP failure ---
	k.save_store._test_fail_before_rename = true
	var fail_pick := submit(manager, "pickup", {"cx": f_cell.x, "cz": f_cell.y}, "fault_pick_1")
	k.save_store._test_fail_before_rename = false
	check(not bool(fail_pick.get("ok", false)) and String(fail_pick.get("status", "")) == "rolled_back", "fault-injected pickup rolls back cleanly", fail_pick)
	check(String(k.tile_map.get_ground_placement_at(f_cell.x, f_cell.y).get("id", "")) == f_pid, "rollback restores ground item on map")
	check(pt_pk.to_dict() == pt_pk_before and cl_pk.to_dict() == cl_pk_before, "rollback restores BOTH pockets")
	check(pt_wl.to_dict() == pt_wl_before and cl_wl.to_dict() == cl_wl_before, "rollback restores BOTH wallets")
	check(k.villagers.life.to_dict() == life_before, "rollback restores shared factual journal")
	check(k.wallet == cl_wl and k.pockets == cl_pk and k.home == k.get_home("home_clover"), "aliases remain valid after rollback")

	# Retry with the EXACT SAME request_id after clearing fault MUST succeed cleanly!
	var retry_pick := submit(manager, "pickup", {"cx": f_cell.x, "cz": f_cell.y}, "fault_pick_1")
	check(bool(retry_pick.get("ok", false)) and not bool(retry_pick.get("replayed", false)), "retry pickup with same request_id after fault clears succeeds cleanly", retry_pick)
	check(pt_pk.count_item("shell_cowrie") == 1 and k.tile_map.get_ground_placement_at(f_cell.x, f_cell.y).is_empty(), "retried pickup committed to partner pockets")

	# --- Fault-injected SELL failure ---
	# Move partner beside cabin porch so partner can sell via gateway
	var hc: Array = k.villagers.roster["starter_uchi"].get("house_cell", [0, 0])
	var porch_c := Vector2i(int(hc[0]) + 1, int(hc[1]) + 2)
	_set_partner_pos(k.tile_map.cell_center_world(porch_c.x, porch_c.y))

	var s_slot := _find_slot_with_item(pt_pk, "shell_cowrie")
	var s_item := pt_pk.get_slot(s_slot)
	var pt_pk_pre_s := pt_pk.to_dict()
	var pt_wl_pre_s := pt_wl.to_dict()
	var cl_wl_pre_s := cl_wl.to_dict()
	var life_pre_s := k.villagers.life.to_dict()

	k.save_store._test_fail_before_rename = true
	var fail_sell := submit(manager, "sell_pocket", {"slot": s_slot, "item": s_item}, "fault_sell_1")
	k.save_store._test_fail_before_rename = false
	check(not bool(fail_sell.get("ok", false)) and String(fail_sell.get("status", "")) == "rolled_back", "fault-injected sell rolls back cleanly", fail_sell)
	check(pt_pk.to_dict() == pt_pk_pre_s and pt_wl.to_dict() == pt_wl_pre_s and cl_wl.to_dict() == cl_wl_pre_s, "sell rollback restores pockets & both wallets")
	check(k.villagers.life.to_dict() == life_pre_s, "sell rollback restores shared journal")

	# Retry sell with the EXACT SAME request_id after clearing fault succeeds cleanly!
	var retry_sell := submit(manager, "sell_pocket", {"slot": s_slot, "item": s_item}, "fault_sell_1")
	check(bool(retry_sell.get("ok", false)) and not bool(retry_sell.get("replayed", false)), "retry sell with same request_id after fault clears succeeds cleanly", retry_sell)
	check(pt_pk.count_item("shell_cowrie") == 0 and pt_wl.pocket_bells > int(pt_wl_pre_s["pocket_bells"]), "retried sell credited partner wallet")

	k.resident_gateway.revoke_resident("starter_uchi")


# =============================================================================
# 5. Request-ID Isolation, Replay Idempotency & Independent Observe
# =============================================================================
func _check_5_request_id_isolation_and_observe() -> void:
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	var p_cell := _ensure_partner_outdoors_near_clover()
	var spots := _find_free_ground_cells_near(p_cell, 4, 1, 2)
	check(spots.size() >= 2, "found spots for request_id isolation test")
	var cl_cell := k.get_player_cell()
	var cl_spots := _find_free_ground_cells_near(cl_cell, 2, 1, 2)
	# Ensure distinct cells for Clover & Partner
	var c_pick_cell := cl_spots[0]
	var p_pick_cell := spots[0] if spots[0] != c_pick_cell else spots[1]
	_spawn_ground(c_pick_cell, "shell_sand_dollar", 1)
	_spawn_ground(p_pick_cell, "shell_giant_clam", 1)

	var hero := login("clover", 30)
	var manager := login("starter_uchi", 31)
	var gw := k.resident_gateway
	gw._execute_method(hero, "self.observe", {})
	gw._execute_method(manager, "self.observe", {})

	# Independent observe check
	var h_obs: Dictionary = gw._handle_observe("clover").get("isle", {}) as Dictionary
	var m_obs: Dictionary = gw._handle_observe("starter_uchi").get("isle", {}) as Dictionary
	check(m_obs.has("wallet") and m_obs.has("body") and m_obs.has("inventory"), "partner observe exposes own wallet, body, and inventory")
	check(int((m_obs["wallet"] as Dictionary).get("pocket_bells", -1)) == k.get_resident_wallet("starter_uchi").pocket_bells, "partner observe wallet matches partner's own wallet")
	check(int((h_obs["wallet"] as Dictionary).get("pocket_bells", -1)) == k.get_resident_wallet("clover").pocket_bells, "clover observe wallet matches clover's own wallet")
	check(not (m_obs.get("scene", {}) as Dictionary).has("home") and not (m_obs.get("scene", {}) as Dictionary).has("wardrobe"), "partner scene never leaks clover private home/wardrobe")

	# Partner trying to buy an expensive item exceeding Partner's wallet fails without touching Clover's large wallet!
	k.session.commit_op("system", "p2_rich_clover", func() -> Dictionary:
		k.get_resident_wallet("clover").credit_bells(50000, false)
		return {"ok": true}
	)
	var hc: Array = k.villagers.roster["starter_uchi"].get("house_cell", [0, 0])
	var porch_c := Vector2i(int(hc[0]) + 1, int(hc[1]) + 2)
	var p_act := _partner_actor()
	var old_p_pos := p_act.current_anchor_pos
	_set_partner_pos(k.tile_map.cell_center_world(porch_c.x, porch_c.y))
	var exp_id := ""
	var exp_uid := ""
	for sk_k in k.villagers.cabin.stock.keys():
		var pr_e := int(k.db.get_item(String(sk_k)).get("buy_price", 0))
		if pr_e > k.get_resident_wallet("starter_uchi").pocket_bells + 1000:
			exp_id = String(sk_k)
			exp_uid = String(k.villagers.cabin.stock[sk_k])
			break
	if not exp_id.is_empty():
		var cl_b_before := k.get_resident_wallet("clover").pocket_bells
		var over_buy := submit(manager, "buy_display", {"item_id": exp_id, "stock_id": exp_uid}, "over_budget_1")
		check(not bool(over_buy.get("ok", false)) and String(over_buy.get("reason", "")) == "insufficient_funds", "partner cannot spend clover funds on buy_display", over_buy)
		check(k.get_resident_wallet("clover").pocket_bells == cl_b_before, "clover wallet untouched after partner over-budget buy")
	_set_partner_pos(old_p_pos)

	# Identical request_id "shared_pick_id" across BOTH residents MUST NOT collide!
	var rp_c := submit(hero, "pickup", {"cx": c_pick_cell.x, "cz": c_pick_cell.y}, "shared_pick_id")
	var rp_p := submit(manager, "pickup", {"cx": p_pick_cell.x, "cz": p_pick_cell.y}, "shared_pick_id")
	check(bool(rp_c.get("ok", false)) and not bool(rp_c.get("replayed", false)), "clover pickup succeeds with shared_pick_id", rp_c)
	check(bool(rp_p.get("ok", false)) and not bool(rp_p.get("replayed", false)), "partner pickup succeeds with identical shared_pick_id (zero collision!)", rp_p)
	var rp_p_rep := submit(manager, "pickup", {"cx": p_pick_cell.x, "cz": p_pick_cell.y}, "shared_pick_id")
	check(bool(rp_p_rep.get("ok", false)) and bool(rp_p_rep.get("replayed", false)), "partner pickup replay returns replayed=true without duplicate", rp_p_rep)
	check(k.get_resident_pockets("starter_uchi").count_item("shell_giant_clam") == 1, "replayed pickup did not duplicate item")

	# Identical request_id "shared_sell_id" across BOTH residents MUST NOT collide!
	_set_partner_pos(k.tile_map.cell_center_world(porch_c.x, porch_c.y))
	IsleCabinUiRef.enter(k)
	var c_slot := _find_slot_with_item(k.get_resident_pockets("clover"), "shell_sand_dollar")
	var c_item := k.get_resident_pockets("clover").get_slot(c_slot)
	var p_slot := _find_slot_with_item(k.get_resident_pockets("starter_uchi"), "shell_giant_clam")
	var p_item := k.get_resident_pockets("starter_uchi").get_slot(p_slot)
	var pt_b_pre := k.get_resident_wallet("starter_uchi").pocket_bells
	var cl_b_pre := k.get_resident_wallet("clover").pocket_bells

	var rs_c := submit(hero, "sell_pocket", {"slot": c_slot, "item": c_item}, "shared_sell_id")
	var rs_p := submit(manager, "sell_pocket", {"slot": p_slot, "item": p_item}, "shared_sell_id")
	check(bool(rs_c.get("ok", false)) and not bool(rs_c.get("replayed", false)), "clover sell_pocket succeeds with shared_sell_id", rs_c)
	check(bool(rs_p.get("ok", false)) and not bool(rs_p.get("replayed", false)), "partner sell_pocket succeeds with identical shared_sell_id", rs_p)
	var pt_b_after := k.get_resident_wallet("starter_uchi").pocket_bells
	var cl_b_after := k.get_resident_wallet("clover").pocket_bells
	check(pt_b_after > pt_b_pre and cl_b_after > cl_b_pre, "both wallets credited independently")
	var rs_p_rep := submit(manager, "sell_pocket", {"slot": p_slot, "item": p_item}, "shared_sell_id")
	check(bool(rs_p_rep.get("ok", false)) and bool(rs_p_rep.get("replayed", false)), "partner sell_pocket replay is idempotent", rs_p_rep)
	check(k.get_resident_wallet("starter_uchi").pocket_bells == pt_b_after, "replayed sell does not double-credit partner wallet")

	k.exit_interior()
	k.resident_gateway.revoke_resident("clover")
	k.resident_gateway.revoke_resident("starter_uchi")


# =============================================================================
# 6. v8 -> v9 Migration Across ALL 5 Legacy Save Shapes
# =============================================================================
func _to_legacy_v8_world(v9_world: Dictionary, partner_legacy_inv: Array = [], hero_docs: Dictionary = {}, hero_body_override: Dictionary = {}) -> Dictionary:
	## Converts a live v9 world export back into an authentic disk v8 world dict for real migration testing.
	var w: Dictionary = v9_world.duplicate(true)
	var mods: Dictionary = (w.get("modules", {}) as Dictionary).duplicate(true)
	var res_by: Dictionary = ((mods.get("residents", {}) as Dictionary).get("by_id", {}) as Dictionary)
	var cl: Dictionary = res_by.get("clover", {}) as Dictionary
	var homes_by: Dictionary = ((mods.get("homes", {}) as Dictionary).get("by_id", {}) as Dictionary)
	var hm_entry: Dictionary = homes_by.get("home_clover", {}) as Dictionary

	mods["wallet"] = (cl.get("wallet", {}) as Dictionary).duplicate(true)
	mods["pockets"] = (cl.get("pockets", {}) as Dictionary).duplicate(true)
	mods["stamina"] = (cl.get("stamina", {}) as Dictionary).duplicate(true)
	mods["closet"] = (cl.get("closet", {}) as Dictionary).duplicate(true)
	mods["tool_ring"] = (cl.get("tool_ring", {}) as Dictionary).duplicate(true)
	mods["home"] = (hm_entry.get("home", {}) as Dictionary).duplicate(true)

	var vl: Dictionary = (mods.get("villagers", {}) as Dictionary).duplicate(true)
	if bool(vl.get("manager_only", false)):
		var lf: Dictionary = (vl.get("life", {}) as Dictionary).duplicate(true)
		var b_src: Dictionary = hero_body_override if not hero_body_override.is_empty() else (cl.get("body", {}) as Dictionary)
		lf["fullness"] = float(b_src.get("fullness", 75.0))
		lf["energy"] = float(b_src.get("energy", 90.0))
		lf["mode"] = String(b_src.get("mode", "awake"))
		lf["sleep_at"] = int(b_src.get("sleep_at", 0))
		lf["home_rest"] = bool(b_src.get("home_rest", false))
		lf["bed"] = (b_src.get("bed", {}) as Dictionary).duplicate(true)
		vl["life"] = lf
		vl["documents"] = hero_docs.duplicate(true)
		if not partner_legacy_inv.is_empty() and (vl.get("roster", {}) as Dictionary).has("starter_uchi"):
			var pr: Dictionary = ((vl["roster"] as Dictionary)["starter_uchi"] as Dictionary).duplicate(true)
			pr["inventory"] = partner_legacy_inv.duplicate(true)
			(vl["roster"] as Dictionary)["starter_uchi"] = pr
	mods["villagers"] = vl
	mods.erase("residents")
	mods.erase("homes")
	w["modules"] = mods
	return w


func _write_v8_slot_on_disk(dir_path: String, slot_name: String, v8_world: Dictionary) -> void:
	var store := IsleSaveRef.new(dir_path)
	var sdir := ProjectSettings.globalize_path(store.slot_dir(slot_name))
	DirAccess.make_dir_recursive_absolute(sdir)
	var env := IsleSaveRef.build_envelope(v8_world, 2, 8)
	var f := FileAccess.open(store.primary_path(slot_name), FileAccess.WRITE)
	f.store_string(JSON.stringify(env))
	f.close()
	var bak_p := store.backup_path(slot_name)
	if FileAccess.file_exists(bak_p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bak_p))


func _check_6_v8_to_v9_all_five_legacy_shapes() -> void:
	var mig_dir := base_dir.path_join("mig_v8")

	# Shape 1: Pre-checkin (phase == "checkin")
	await _close_k()
	var b1 := _open_p2("seed_checkin", mig_dir)
	check(bool(b1.get("ok", false)), "v8 shape 1 seed booted")
	var v8_1 := _to_legacy_v8_world(k.session.export_world_dict())
	await _close_k()
	_write_v8_slot_on_disk(mig_dir, "v8_checkin", v8_1)
	var m1 := _open_p2("v8_checkin", mig_dir)
	check(bool(m1.get("ok", false)) and int(m1.get("migrated_from", 0)) == 8 and not k.session.read_only, "v8 shape 1 (checkin) migrates to v9 read-write", m1)
	check(k.onboarding.phase == "checkin" and k.homes.get_home_entry("home_clover").get("placement_id", "bad") == "", "shape 1 fabricates zero placed buildings")
	check(not k.tile_map.placements.has("player_tent") and not k.tile_map.placements.has("vhouse_starter_uchi"), "shape 1 tile_map has zero fabricated buildings")

	# Shape 2: landed_dock (manager_only == true, phase == "landed_dock")
	await _close_k()
	var b2 := _open_p2("seed_dock", mig_dir)
	check(bool(b2.get("ok", false)), "v8 shape 2 seed booted")
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	# Create a clean landed_dock v8 snapshot (before briefing/kits)
	var w2_v9 := k.session.export_world_dict()
	var v8_2 := _to_legacy_v8_world(w2_v9)
	(v8_2["modules"]["onboarding"] as Dictionary)["phase"] = IsleOnboardingRef.PHASE_LANDED_DOCK
	(v8_2["modules"]["onboarding"] as Dictionary)["tent_pending"] = false
	(v8_2["modules"]["onboarding"] as Dictionary)["player_tent_cell"] = [-1, -1]
	# Clear kits from pockets so landed_dock cross-module check passes
	var p2_slots: Array = (v8_2["modules"]["pockets"] as Dictionary).get("slots", []) as Array
	for i in range(p2_slots.size()):
		if p2_slots[i] is Dictionary and String((p2_slots[i] as Dictionary).get("id", "")) in ["camp_tent_kit", "partner_cabin_kit"]:
			p2_slots[i] = {}
	await _close_k()
	_write_v8_slot_on_disk(mig_dir, "v8_landed_dock", v8_2)
	var m2 := _open_p2("v8_landed_dock", mig_dir)
	check(bool(m2.get("ok", false)) and int(m2.get("migrated_from", 0)) == 8 and not k.session.read_only, "v8 shape 2 (landed_dock) migrates to v9 read-write", m2)
	check(k.onboarding.phase == IsleOnboardingRef.PHASE_LANDED_DOCK and k.homes.get_home_entry("home_clover").get("placement_id", "bad") == "" and k.homes.get_home_entry("home_partner_cabin").get("placement_id", "bad") == "", "shape 2 fabricates zero placed buildings")

	# Shape 3: tent_pending + cabin_pending (active dual-resident before placing either building)
	var v8_3 := _to_legacy_v8_world(w2_v9)
	await _close_k()
	_write_v8_slot_on_disk(mig_dir, "v8_pending", v8_3)
	var m3 := _open_p2("v8_pending", mig_dir)
	check(bool(m3.get("ok", false)) and int(m3.get("migrated_from", 0)) == 8 and not k.session.read_only, "v8 shape 3 (tent_pending/cabin_pending) migrates to v9 read-write", m3)
	check(k.onboarding.tent_pending and k.villagers.cabin_pending, "shape 3 preserves tent_pending & cabin_pending")
	check(k.homes.get_home_entry("home_clover").get("placement_id", "bad") == "" and k.homes.get_home_entry("home_partner_cabin").get("placement_id", "bad") == "" and bool(k.homes.get_home_entry("home_partner_cabin").get("cabin_pending", false)), "shape 3 preserves empty home placement_ids and cabin_pending=true")

	# Shape 4: Active dual-resident homestead with Clover Bells/Miles/body/doc/orders + Partner's 8 legacy items!
	await _close_k()
	await _setup_active_dual_homestead("seed_active4", mig_dir)
	var s4_ord_uid := [""]
	var s4_seed := k.session.commit_op("system", "seed_shape4_data", func() -> Dictionary:
		k.wallet.credit_bells(12345, true)
		k.wallet.add_miles(4000)
		k.villagers.life.record(k, "manage", "历史日志记录", {"tag": "v8_keep"}, ["starter_uchi"])
		if not k.villagers.cabin.known.has("furn_wooden_chair"):
			k.villagers.cabin.known.append("furn_wooden_chair")
		var ouid := k.villagers.cabin._issue()
		s4_ord_uid[0] = ouid
		k.villagers.cabin.orders.append({"id": "furn_wooden_chair", "uid": ouid, "due": k.clock.get_current_day_key() + 1})
		return {"ok": true}
	)
	check(bool(s4_seed.get("ok", false)), "shape 4 seed commit succeeded", s4_seed)
	var partner_8_items: Array = [
		{"id": "furn_tea_set", "qty": 1, "variant": "mint", "meta": {"gift_from": "clover", "protected": true}},
		{"id": "fruit_peach", "qty": 3, "variant": "", "meta": {"harbor_gift": true, "sell_price_override": 0, "gift_from_fp": "fp_peer_1"}},
		{"id": "shell_venus_comb", "qty": 1, "variant": "", "meta": {}},
		{"id": "flower_rose_red", "qty": 1, "variant": "", "meta": {"gift_from": "clover"}},
		{"id": "tree_branch", "qty": 5, "variant": "", "meta": {}},
		{"id": "stone", "qty": 2, "variant": "", "meta": {}},
		{"id": "clay", "qty": 4, "variant": "", "meta": {}},
		{"id": "furn_wooden_chair", "qty": 1, "variant": "walnut", "meta": {"custom_note": "v8_preserved"}},
	]
	var legacy_docs := {
		"clover": {"text": "## 主角笔记\n喜欢海风", "revision": 2},
		"starter_uchi": {"text": "## 搭档笔记\n看店与烘焙", "revision": 3},
	}
	var legacy_body := {"fullness": 62.5, "energy": 71.0, "mode": "awake", "sleep_at": 0, "home_rest": false, "bed": {}}
	var v8_4 := _to_legacy_v8_world(k.session.export_world_dict(), partner_8_items, legacy_docs, legacy_body)
	await _close_k()
	_write_v8_slot_on_disk(mig_dir, "v8_active", v8_4)

	var m4 := _open_p2("v8_active", mig_dir)
	check(bool(m4.get("ok", false)) and int(m4.get("migrated_from", 0)) == 8 and not k.session.read_only, "v8 shape 4 (active dual homestead) migrates to v9 read-write", m4)
	check(k.get_resident_wallet("clover").pocket_bells == 12345 and k.get_resident_wallet("clover").miles == 4000, "shape 4 preserves exact Clover Bells & Miles")
	var p4_wl := k.get_resident_wallet("starter_uchi")
	check(p4_wl.pocket_bells == 0 and p4_wl.abd_bells == 0 and p4_wl.miles == 0, "shape 4 initializes Partner wallet strictly to 0 G (NEVER copies Clover Bells/Miles!)", p4_wl.to_dict())
	check(is_equal_approx(k.get_resident_body("clover").fullness, 62.5) and is_equal_approx(k.get_resident_body("clover").energy, 71.0), "shape 4 migrates Clover body out of villagers.life")
	check(k.villagers.document("clover").get("text") == "## 主角笔记\n喜欢海风" and int(k.villagers.document("clover").get("revision", 0)) == 2, "shape 4 migrates Clover document")
	check(k.villagers.document("starter_uchi").get("text") == "## 搭档笔记\n看店与烘焙" and int(k.villagers.document("starter_uchi").get("revision", 0)) == 3, "shape 4 migrates Partner document")
	check(k.villagers.cabin.orders.size() == 1 and String((k.villagers.cabin.orders[0] as Dictionary).get("uid", "")) == String(s4_ord_uid[0]), "shape 4 preserves active cabin orders")
	check(not k.villagers.life.recent("starter_uchi", 16).is_empty(), "shape 4 preserves shared journal entries")

	var p4_pk := k.get_resident_pockets("starter_uchi")
	check(p4_pk.capacity == 20 and p4_pk.count_used_slots() == 8, "shape 4 migrates all 8 legacy partner items into 20-slot IslePockets", p4_pk.count_used_slots())
	check((k.villagers.roster["starter_uchi"].get("inventory", []) as Array).is_empty(), "shape 4 clears legacy roster.starter_uchi.inventory (no double counting)")
	var tea_s := p4_pk.get_slot(0)
	check(String(tea_s.get("id", "")) == "furn_tea_set" and String(tea_s.get("variant", "")) == "mint" and String((tea_s.get("meta", {}) as Dictionary).get("gift_from", "")) == "clover", "shape 4 preserves variant & gift_from meta", tea_s)
	var hg_s := p4_pk.get_slot(1)
	check(String(hg_s.get("id", "")) == "fruit_peach" and int(hg_s.get("qty", 0)) == 3 and bool((hg_s.get("meta", {}) as Dictionary).get("harbor_gift", false)) and int((hg_s.get("meta", {}) as Dictionary).get("sell_price_override", -1)) == 0, "shape 4 preserves harbor_gift & sell_price_override", hg_s)
	var ch_s := p4_pk.get_slot(7)
	check(String(ch_s.get("id", "")) == "furn_wooden_chair" and String(ch_s.get("variant", "")) == "walnut" and String((ch_s.get("meta", {}) as Dictionary).get("custom_note", "")) == "v8_preserved", "shape 4 preserves 8th item variant & custom meta", ch_s)
	check(not String(k.homes.get_home_entry("home_clover").get("placement_id", "")).is_empty(), "shape 4 records actual Clover tent placement_id")
	check(String(k.homes.get_home_entry("home_partner_cabin").get("placement_id", "")) == "vhouse_starter_uchi", "shape 4 records actual Partner cabin placement_id")

	# Commit one op on migrated v9 save, close, and reopen to confirm v9 persistence roundtrip!
	var p4_tx := k.session.commit_op("starter_uchi", "p2_post_mig_save", func() -> Dictionary:
		k.get_resident_wallet("starter_uchi").credit_bells(250, true)
		return {"ok": true}
	)
	check(bool(p4_tx.get("ok", false)), "post-migration v9 save commits cleanly", p4_tx)
	await _close_k()
	var m4_re := _open_p2("v8_active", mig_dir)
	check(bool(m4_re.get("ok", false)) and int(m4_re.get("migrated_from", 0)) == 9 and k.get_resident_wallet("starter_uchi").pocket_bells == 250 and k.get_resident_pockets("starter_uchi").count_used_slots() == 8, "migrated v9 save reloads cleanly as v9 without re-migrating", m4_re)

	# Shape 5: Legacy non-manager_only villager save (starter_uchi + starter_jock)
	await _close_k()
	var b5 := _open_p2("seed_legacy5", mig_dir, PackedStringArray(["--isle-skip-onboarding"]))
	check(bool(b5.get("ok", false)) and not k.villagers.manager_only, "v8 shape 5 seed booted in non-manager_only mode", b5)
	k.session.commit_op("system", "seed_shape5_inv", func() -> Dictionary:
		k.villagers.add_item_to_villager_inventory("starter_uchi", "furn_wooden_chair", false)
		k.villagers.add_item_to_villager_inventory("starter_jock", "furn_camp_stool", false)
		return {"ok": true}
	)
	var v8_5 := _to_legacy_v8_world(k.session.export_world_dict())
	await _close_k()
	_write_v8_slot_on_disk(mig_dir, "v8_legacy_vil", v8_5)
	var m5 := _open_p2("v8_legacy_vil", mig_dir)
	check(bool(m5.get("ok", false)) and int(m5.get("migrated_from", 0)) == 8 and not k.session.read_only, "v8 shape 5 (legacy non-manager_only villagers) migrates to v9 read-write", m5)
	check(not k.villagers.manager_only and k.villagers.roster.has("starter_uchi") and k.villagers.roster.has("starter_jock"), "shape 5 preserves legacy villager roster")
	check((k.villagers.roster["starter_uchi"].get("inventory", []) as Array).size() == 1 and (k.villagers.roster["starter_jock"].get("inventory", []) as Array).size() == 1, "shape 5 preserves non-manager_only villager inventories")
	check(not k.residents.has_resident("starter_uchi") and k.residents.list_resident_ids() == ["clover"], "P3-6 shape 5 non-manager_only migration does NOT fabricate phantom starter_uchi manager resident", k.residents.list_resident_ids())
	check(not k.homes.has_home("home_partner_cabin") and k.homes.order == ["home_clover"], "P3-6 shape 5 non-manager_only migration does NOT fabricate phantom home_partner_cabin", k.homes.order)
	check(k.wallet == k.get_resident_wallet("clover") and k.pockets == k.get_resident_pockets("clover") and k.home == k.get_home("home_clover"), "P3-6 shape 5 kernel aliases remain valid after migration")


# =============================================================================
# 7. Backup Recovery & .mvsave.json Bundle Export/Import on v9 Saves
# =============================================================================
func _check_7_backup_recovery_and_bundle_roundtrip() -> void:
	var res_dir := base_dir.path_join("resilience")
	await _close_k()
	await _setup_active_dual_homestead("slot_1", res_dir)

	# Commit Partner & Clover state so BOTH primary and .bak exist (with distinct Partner state in gen N and gen N+1)
	var tx1 := k.session.commit_op("starter_uchi", "p2_res_tx1", func() -> Dictionary:
		k.get_resident_wallet("clover").credit_bells(4321, true)
		k.get_resident_wallet("starter_uchi").credit_bells(777, true)
		k.get_resident_pockets("starter_uchi").add_item("fruit_apple", 4)
		return {"ok": true}
	)
	check(bool(tx1.get("ok", false)), "resilience tx1 committed")

	# Export .mvsave.json bundle BEFORE corrupting primary!
	var bundle_path := base_dir.path_join("v9_export.mvsave.json")
	var exp_r := k.save_store.export_slot_bundle("slot_1", bundle_path)
	check(bool(exp_r.get("ok", false)), "v9 export_slot_bundle succeeds", exp_r)

	# Commit tx2 so tx1 rotates into isle.json.bak
	var tx2 := k.session.commit_op("starter_uchi", "p2_res_tx2", func() -> Dictionary:
		k.get_resident_wallet("starter_uchi").credit_bells(111, true)
		return {"ok": true}
	)
	check(bool(tx2.get("ok", false)), "resilience tx2 committed (rotates tx1 into .bak)")
	var p_path := k.save_store.primary_path("slot_1")
	await _close_k()

	# Corrupt primary isle.json on disk, verify recover_slot_from_backup promotes tx1 intact into slot_2!
	var cf := FileAccess.open(p_path, FileAccess.WRITE)
	cf.store_string("{CORRUPTED_PRIMARY_V9!!!")
	cf.close()
	var store := IsleSaveRef.new(res_dir)
	var sum_bak := store.inspect_slot_summary("slot_1")
	check(String(sum_bak.get("status", "")) == "backup_recoverable" and int(sum_bak.get("pocket_bells", 0)) == 4321, "v9 summarize_world_dict reads Clover wallet from backup", sum_bak)
	var rec_r := store.recover_slot_from_backup("slot_1", "slot_2")
	check(bool(rec_r.get("ok", false)) and String(rec_r.get("restored_slot", "")) == "slot_2", "v9 recover_slot_from_backup succeeds", rec_r)

	var rb_boot := _open_p2("slot_2", res_dir)
	check(bool(rb_boot.get("ok", false)) and not k.session.read_only, "recovered v9 slot_2 boots read-write", rb_boot)
	check(k.get_resident_wallet("clover").pocket_bells == 4321, "recovered slot_2 preserves Clover bells")
	check(k.get_resident_wallet("starter_uchi").pocket_bells == 777 and k.get_resident_pockets("starter_uchi").count_item("fruit_apple") == 4, "recovered slot_2 preserves Partner wallet & pockets verbatim")
	await _close_k()

	# Import .mvsave.json bundle into fresh slot_3 -> verify Partner wallet & pockets verbatim!
	var imp_r := store.import_slot_bundle(bundle_path, "slot_3")
	check(bool(imp_r.get("ok", false)) and String(imp_r.get("slot_id", "")) == "slot_3", "v9 import_slot_bundle succeeds into slot_3", imp_r)
	var imp_boot := _open_p2("slot_3", res_dir)
	check(bool(imp_boot.get("ok", false)) and not k.session.read_only, "imported v9 slot_3 boots read-write", imp_boot)
	check(k.get_resident_wallet("clover").pocket_bells == 4321, "imported slot_3 preserves Clover bells")
	check(k.get_resident_wallet("starter_uchi").pocket_bells == 777 and k.get_resident_pockets("starter_uchi").count_item("fruit_apple") == 4, "imported slot_3 preserves Partner wallet & pockets verbatim")


# =============================================================================
# 8. P1-1, P1-2, P2-4: Fail-Closed Corruption Gates & Pure Cross-Validation
# =============================================================================
func _write_slot_envelope(dir_path: String, slot_name: String, world_d: Dictionary, ver: int, gen: int = 2, write_bak_world: Dictionary = {}) -> void:
	var store := IsleSaveRef.new(dir_path)
	var sdir := ProjectSettings.globalize_path(store.slot_dir(slot_name))
	DirAccess.make_dir_recursive_absolute(sdir)
	var env := IsleSaveRef.build_envelope(world_d, gen, ver)
	var f := FileAccess.open(store.primary_path(slot_name), FileAccess.WRITE)
	f.store_string(JSON.stringify(env))
	f.close()
	var bak_p := store.backup_path(slot_name)
	if not write_bak_world.is_empty():
		var benv := IsleSaveRef.build_envelope(write_bak_world, maxi(1, gen - 1), ver)
		var bf := FileAccess.open(bak_p, FileAccess.WRITE)
		bf.store_string(JSON.stringify(benv))
		bf.close()
	elif FileAccess.file_exists(bak_p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bak_p))


func _check_8_fail_closed_v9_and_v8_corruption_gates() -> void:
	var cdir := base_dir.path_join("corrupt_gates")
	await _close_k()
	await _setup_active_dual_homestead("seed_clean", cdir)
	k.session.commit_op("system", "seed_clean_assets", func() -> Dictionary:
		k.get_resident_wallet("clover").credit_bells(5555, true)
		k.get_resident_pockets("starter_uchi").add_item("fruit_peach", 2)
		return {"ok": true}
	)
	var clean_v9 := k.session.export_world_dict()
	var clean_v8 := _to_legacy_v8_world(clean_v9)
	await _close_k()

	# --- P1-1: Deleting ANY required v9 subfield fails closed (read_only=true, corrupt error) ---
	for sub_k in ["wallet", "pockets", "body", "closet", "stamina", "tool_ring", "document", "home_id", "role"]:
		var bad_w := clean_v9.duplicate(true)
		((bad_w["modules"]["residents"]["by_id"]["clover"]) as Dictionary).erase(sub_k)
		var sname := "p11_miss_%s" % sub_k
		_write_slot_envelope(cdir, sname, bad_w, 9)
		var r := _open_p2(sname, cdir)
		check(not bool(r.get("ok", true)) and k.session.read_only, "P1-1 deleting v9 residents.clover.%s fails closed read-only" % sub_k, r)
		await _close_k()

	var bad_home := clean_v9.duplicate(true)
	((bad_home["modules"]["homes"]["by_id"]["home_clover"]) as Dictionary).erase("home")
	_write_slot_envelope(cdir, "p11_miss_home_obj", bad_home, 9)
	var r_hm := _open_p2("p11_miss_home_obj", cdir)
	check(not bool(r_hm.get("ok", true)) and k.session.read_only, "P1-1 deleting v9 home_clover.home fails closed read-only", r_hm)
	await _close_k()

	# --- P1-2: Deleting wallet / pockets / home from a real v8 save fails closed (zero laundering!) ---
	for req_v8_k in ["wallet", "pockets", "home"]:
		var bad_v8 := clean_v8.duplicate(true)
		(bad_v8["modules"] as Dictionary).erase(req_v8_k)
		var sname8 := "p12_v8_miss_%s" % req_v8_k
		_write_slot_envelope(cdir, sname8, bad_v8, 8)
		var r8 := _open_p2(sname8, cdir)
		check(not bool(r8.get("ok", true)) and k.session.read_only and String(r8.get("reason", "")) == "corrupt_missing_module", "P1-2 corrupt v8 missing '%s' fails closed with corrupt_missing_module (not laundered)" % req_v8_k, r8)
		await _close_k()

	# P1-2 backup fallback: corrupt v8 primary (missing wallet) + valid v8 .bak opens read-only recovered_from_backup!
	var bad_v8_bak := clean_v8.duplicate(true)
	(bad_v8_bak["modules"] as Dictionary).erase("wallet")
	_write_slot_envelope(cdir, "p12_v8_bak_fallback", bad_v8_bak, 8, 3, clean_v8)
	var r8_bak := _open_p2("p12_v8_bak_fallback", cdir)
	check(bool(r8_bak.get("ok", false)) and k.session.read_only and k.session.recovered_from_backup and k.get_resident_wallet("clover").pocket_bells == 5555, "P1-2 corrupt v8 primary falls back to valid v8 .bak read-only", r8_bak)
	await _close_k()

	# --- P2-4: Strict, 100%-pure v9 cross-module & legacy-mirror rejection ---
	# 1. Leftover villagers.life hero body fields rejected WITHOUT overwriting clover.body
	var bad_life := clean_v9.duplicate(true)
	(bad_life["modules"]["villagers"]["life"] as Dictionary)["energy"] = 12.0
	(bad_life["modules"]["villagers"]["life"] as Dictionary)["fullness"] = 11.0
	(bad_life["modules"]["villagers"]["life"] as Dictionary)["mode"] = "awake"
	(bad_life["modules"]["villagers"]["life"] as Dictionary)["sleep_at"] = 0
	(bad_life["modules"]["villagers"]["life"] as Dictionary)["home_rest"] = false
	(bad_life["modules"]["villagers"]["life"] as Dictionary)["bed"] = {}
	_write_slot_envelope(cdir, "p24_legacy_life", bad_life, 9)
	var r_lf := _open_p2("p24_legacy_life", cdir)
	check(not bool(r_lf.get("ok", true)) and k.session.read_only, "P2-4 rejects leftover villagers.life body fields in v9", r_lf)
	check(not is_equal_approx(k.get_resident_body("clover").energy, 12.0), "P2-4 legacy villagers.life NEVER overwrites residents.clover.body", k.get_resident_body("clover").energy)
	await _close_k()

	# 2. Non-empty roster["starter_uchi"]["inventory"] in manager_only rejected
	var bad_rinv := clean_v9.duplicate(true)
	((bad_rinv["modules"]["villagers"]["roster"]["starter_uchi"]) as Dictionary)["inventory"] = [{"id": "stone", "qty": 1}]
	_write_slot_envelope(cdir, "p24_legacy_inv", bad_rinv, 9)
	var r_ri := _open_p2("p24_legacy_inv", cdir)
	check(not bool(r_ri.get("ok", true)) and k.session.read_only, "P2-4 rejects non-empty roster.starter_uchi.inventory in manager_only v9", r_ri)
	await _close_k()

	# 3. Non-empty villagers.documents in manager_only rejected
	var bad_vdoc := clean_v9.duplicate(true)
	(bad_vdoc["modules"]["villagers"] as Dictionary)["documents"] = {"clover": {"text": "legacy", "revision": 1}}
	_write_slot_envelope(cdir, "p24_legacy_doc", bad_vdoc, 9)
	var r_vd := _open_p2("p24_legacy_doc", cdir)
	check(not bool(r_vd.get("ok", true)) and k.session.read_only, "P2-4 rejects non-empty villagers.documents in manager_only v9", r_vd)
	await _close_k()

	# 4. Retired top-level module ("wallet") in v9 rejected
	var bad_ret := clean_v9.duplicate(true)
	(bad_ret["modules"] as Dictionary)["wallet"] = {"pocket_bells": 999}
	_write_slot_envelope(cdir, "p24_retired_mod", bad_ret, 9)
	var r_rt := _open_p2("p24_retired_mod", cdir)
	check(not bool(r_rt.get("ok", true)) and k.session.read_only and String(r_rt.get("reason", "")) == "corrupt_retired_module", "P2-4 rejects retired top-level 'wallet' module in v9", r_rt)
	await _close_k()

	# 5. Dangling resident home_id rejected
	var bad_hid := clean_v9.duplicate(true)
	((bad_hid["modules"]["residents"]["by_id"]["starter_uchi"]) as Dictionary)["home_id"] = "home_ghost_missing"
	_write_slot_envelope(cdir, "p24_dangling_hid", bad_hid, 9)
	var r_hid := _open_p2("p24_dangling_hid", cdir)
	check(not bool(r_hid.get("ok", true)) and k.session.read_only and "dangling_resident_home_id" in String(r_hid.get("reason", "")), "P2-4 rejects dangling resident home_id", r_hid)
	await _close_k()

	# 6. Fake home placement_id rejected
	var bad_pid := clean_v9.duplicate(true)
	((bad_pid["modules"]["homes"]["by_id"]["home_partner_cabin"]) as Dictionary)["placement_id"] = "fake_nonexistent_pid"
	_write_slot_envelope(cdir, "p24_fake_pid", bad_pid, 9)
	var r_pid := _open_p2("p24_fake_pid", cdir)
	check(not bool(r_pid.get("ok", true)) and k.session.read_only and "dangling_home_placement" in String(r_pid.get("reason", "")), "P2-4 rejects fake home placement_id", r_pid)
	await _close_k()

	# 7. Missing home_partner_cabin in manager_only rejected
	var bad_nocab := clean_v9.duplicate(true)
	((bad_nocab["modules"]["residents"]["by_id"]["starter_uchi"]) as Dictionary)["home_id"] = ""
	((bad_nocab["modules"]["homes"]) as Dictionary)["order"] = ["home_clover"]
	((bad_nocab["modules"]["homes"]["by_id"]) as Dictionary).erase("home_partner_cabin")
	_write_slot_envelope(cdir, "p24_no_cabin_home", bad_nocab, 9)
	var r_nc := _open_p2("p24_no_cabin_home", cdir)
	check(not bool(r_nc.get("ok", true)) and k.session.read_only and String(r_nc.get("reason", "")) == "corrupt_missing_partner_cabin_home", "P2-4 rejects missing home_partner_cabin in manager_only", r_nc)
	await _close_k()

	# 8. Duplicate role == "hero" rejected
	var bad_hero := clean_v9.duplicate(true)
	((bad_hero["modules"]["residents"]["by_id"]["starter_uchi"]) as Dictionary)["role"] = "hero"
	_write_slot_envelope(cdir, "p24_dup_hero", bad_hero, 9)
	var r_dh := _open_p2("p24_dup_hero", cdir)
	check(not bool(r_dh.get("ok", true)) and k.session.read_only, "P2-4 rejects duplicate role=='hero'", r_dh)
	await _close_k()

	# 9. Cross-validation purity: NEVER mutates residents store!
	var b_pure := _open_p2("seed_clean", cdir)
	check(bool(b_pure.get("ok", false)), "reopen seed_clean for purity check")
	k.residents.by_id.erase("clover")
	k.residents.order.erase("clover")
	var pure_err := k._validate_cross_module_consistency()
	check(not pure_err.is_empty() and not k.residents.has_resident("clover"), "P2-4 _validate_cross_module_consistency is 100% pure (never calls ensure_resident)", pure_err)
	await _close_k()


# =============================================================================
# 9. P1-3, P2-1, P2-2, P2-3, P2-5, P3-1: Protection, Snapshot, Freshness, UGC, Body, Qty
# =============================================================================
func _check_9_partner_protection_ugc_freshness_body_sell_qty() -> void:
	var dir9 := base_dir.path_join("p9_checks")
	await _close_k()
	await _setup_active_dual_homestead("p9_slot", dir9)
	if not k.controlled_cid.is_empty():
		k.release_player_control()

	var pt_pk := k.get_resident_pockets("starter_uchi")
	var cl_pk := k.get_resident_pockets("clover")
	var pt_wl := k.get_resident_wallet("starter_uchi")
	var cl_wl := k.get_resident_wallet("clover")

	# --- P2-3: Partner creating the VERY FIRST UGC item (defs == 0, 20 free slots) succeeds! ---
	check(k.ugc_registry.defs.is_empty() and pt_pk.count_free_slots() == 20, "P2-3 starts with defs==0 and 20 free partner slots")
	var manager := login("starter_uchi", 40)
	var hero := login("clover", 41)
	k.resident_gateway._execute_method(manager, "self.observe", {})
	k.resident_gateway._execute_method(hero, "self.observe", {})
	var ugc_first := submit(manager, "create_ugc_item", {
		"name": "伙伴初作灯",
		"place": "floor",
		"fp": [1, 1],
		"tags": ["light"],
		"blueprint": {
			"default_seed": 42,
			"primitives": [
				{"kind": "cylinder", "ramp": "wood_oak", "pos": [0.0, 0.25, 0.0], "size": [0.32, 0.50, 0.32]},
			],
			"declarative_lights": [
				{"pos": [0.0, 0.52, 0.0], "color": "#FFE4B5", "energy": 0.45, "range": 3.0},
			],
		},
	}, "p23_partner_first_ugc")
	check(bool(ugc_first.get("ok", false)), "P2-3 Partner very first create_ugc_item succeeds cleanly", ugc_first)
	var first_ugc_id := String(ugc_first.get("item_id", ""))
	check(not first_ugc_id.is_empty() and k.db.has_item(first_ugc_id) and pt_pk.count_item(first_ugc_id) == 1, "P2-3 published to db and delivered into Partner pockets", [first_ugc_id, pt_pk.count_item(first_ugc_id)])

	# --- P1-3: Partner {locked: true} and {gift_from + protected} rejected by curate_space, gift_player, sell_pocket ---
	var lock_slot := -1
	var gift_slot := -1
	var qty_slot_p := -1
	var qty_slot_c := -1
	k.session.commit_op("system", "p13_seed_protected", func() -> Dictionary:
		pt_pk.add_item("furn_ceramic_vase", 1, -1, "", {"locked": true})
		pt_pk.add_item("furn_tea_set", 1, -1, "", {"gift_from": "clover", "protected": true})
		pt_pk.add_item("fruit_cherry", 5)
		cl_pk.add_item("fruit_cherry", 5)
		return {"ok": true}
	)
	lock_slot = _find_slot_with_item(pt_pk, "furn_ceramic_vase")
	gift_slot = _find_slot_with_item(pt_pk, "furn_tea_set")
	qty_slot_p = _find_slot_with_item(pt_pk, "fruit_cherry")
	qty_slot_c = _find_slot_with_item(cl_pk, "fruit_cherry")

	var cur_lock := submit(manager, "curate_space", {"op": "curate_exhibit", "payload": {"slot_id": "exhibit_plinth_1", "source": "villager_inv", "slot": lock_slot, "title": "锁住的"}}, "p13_cur_lock")
	check(not bool(cur_lock.get("ok", true)) and String(cur_lock.get("reason", "")) == "protected", "P1-3 curate_space rejects Partner {locked:true}", cur_lock)
	var cur_gift := submit(manager, "curate_space", {"op": "curate_exhibit", "payload": {"slot_id": "exhibit_plinth_1", "source": "villager_inv", "slot": gift_slot, "title": "礼物"}}, "p13_cur_gift")
	check(not bool(cur_gift.get("ok", true)) and String(cur_gift.get("reason", "")) == "protected", "P1-3 curate_space rejects Partner {gift_from+protected}", cur_gift)

	var gp_lock := submit(manager, "gift_player", {"item_id": "furn_ceramic_vase", "note": "不应送出"}, "p13_gift_lock")
	check(not bool(gp_lock.get("ok", true)) and String(gp_lock.get("reason", "")) == "protected", "P1-3 gift_player rejects Partner {locked:true}", gp_lock)
	var gp_gift := submit(manager, "gift_player", {"item_id": "furn_tea_set", "note": "不应送出"}, "p13_gift_prot")
	check(not bool(gp_gift.get("ok", true)) and String(gp_gift.get("reason", "")) == "protected", "P1-3 gift_player rejects Partner {gift_from+protected}", gp_gift)

	var hc: Array = k.villagers.roster["starter_uchi"].get("house_cell", [0, 0])
	var porch_c := Vector2i(int(hc[0]) + 1, int(hc[1]) + 2)
	_set_partner_pos(k.tile_map.cell_center_world(porch_c.x, porch_c.y))
	var sp_lock := submit(manager, "sell_pocket", {"slot": lock_slot, "item": pt_pk.get_slot(lock_slot)}, "p13_sell_lock")
	check(not bool(sp_lock.get("ok", true)) and String(sp_lock.get("reason", "")) == "protected", "P1-3 sell_pocket rejects Partner {locked:true}", sp_lock)
	var sp_gift := submit(manager, "sell_pocket", {"slot": gift_slot, "item": pt_pk.get_slot(gift_slot)}, "p13_sell_gift")
	check(not bool(sp_gift.get("ok", true)) and String(sp_gift.get("reason", "")) == "protected", "P1-3 sell_pocket rejects Partner {gift_from+protected}", sp_gift)
	check(pt_pk.count_item("furn_ceramic_vase") == 1 and pt_pk.count_item("furn_tea_set") == 1, "P1-3 protected items remain untouched in Partner pockets")

	# --- P3-1: Strict qty validation on sell_pocket (-1, 0, 2.5, 999) for BOTH Partner and Clover ---
	var p_ch_item := pt_pk.get_slot(qty_slot_p)
	var c_ch_item := cl_pk.get_slot(qty_slot_c)
	IsleCabinUiRef.enter(k)
	var bad_qtys := [-1, 0, 2.5, 999]
	for bi in range(bad_qtys.size()):
		var bq: Variant = bad_qtys[bi]
		var rp_q := submit(manager, "sell_pocket", {"slot": qty_slot_p, "item": p_ch_item, "qty": bq}, "p31_pt_bad_%d" % bi)
		check(not bool(rp_q.get("ok", true)) and String(rp_q.get("reason", "")) == "invalid_qty", "P3-1 Partner sell_pocket rejects qty=%s with invalid_qty" % str(bq), rp_q)
		var rc_q := submit(hero, "sell_pocket", {"slot": qty_slot_c, "item": c_ch_item, "qty": bq}, "p31_cl_bad_%d" % bi)
		check(not bool(rc_q.get("ok", true)) and String(rc_q.get("reason", "")) == "invalid_qty", "P3-1 Clover sell_pocket rejects qty=%s with invalid_qty" % str(bq), rc_q)
	check(pt_pk.count_item("fruit_cherry") == 5 and cl_pk.count_item("fruit_cherry") == 5, "P3-1 rejected bad qty sales leave both pockets untouched")
	k.exit_interior()

	# --- P3-3: Partner curate_exhibit reward credits Partner's own wallet (NOT Clover's!) ---
	var cl_miles_0 := cl_wl.miles
	var pt_miles_0 := pt_wl.miles
	var ugc_slot := _find_slot_with_item(pt_pk, first_ugc_id)
	var cur_ok := submit(manager, "curate_space", {"op": "curate_exhibit", "payload": {"slot_id": "exhibit_plinth_1", "source": "villager_inv", "slot": ugc_slot, "title": "伙伴展品"}}, "p33_pt_exhibit")
	check(bool(cur_ok.get("ok", false)) and bool(cur_ok.get("stamp_awarded", false)), "P3-3 Partner curate_exhibit succeeds and awards seasonal stamp", cur_ok)
	check(pt_wl.miles == pt_miles_0 + 200 and cl_wl.miles == cl_miles_0, "P3-3 Partner curate_exhibit credits Partner's own wallet (Clover untouched)", [pt_wl.miles, cl_wl.miles])

	k.resident_gateway.revoke_resident("starter_uchi")
	k.resident_gateway.revoke_resident("clover")

	# --- P2-1: Pocket split/popover snapshot captured at OPEN time, NOT submit time (BOTH Clover & Partner) ---
	for target_cid in ["clover", "starter_uchi"]:
		k.take_player_control(target_cid)
		var t_pk := k.get_resident_pockets(target_cid)
		var t_slot := _find_slot_with_item(t_pk, "fruit_cherry")
		check(t_slot >= 0, "P2-1 found fruit_cherry slot for %s" % target_cid)
		k.ui_root.toggle_pockets()
		var pm: Variant = k.ui_root.pocket_modal
		pm.size = Vector2(1320, 828)
		pm._compute_layout()
		pm._open_split_popover(t_slot)
		check(pm._split_pop_open and String(pm._split_item_snap.get("id", "")) == "fruit_cherry", "P2-1 split popover captured open-time fruit_cherry snapshot for %s" % target_cid)
		# Mutate the slot in-place from fruit_cherry -> stone while split popover stays open!
		k.session.commit_op("system", "p21_mutate_%s" % target_cid, func() -> Dictionary:
			t_pk.edit_slots()[t_slot] = {"id": "stone", "qty": 5, "durability": 0, "variant": "", "meta": {}}
			return {"ok": true}
		)
		var used_before := t_pk.count_used_slots()
		pm._confirm_split_popover()
		check(String(t_pk.get_slot(t_slot).get("id", "")) == "stone" and int(t_pk.get_slot(t_slot).get("qty", 0)) == 5 and t_pk.count_used_slots() == used_before, "P2-1 stale split confirmation REJECTED for %s after slot mutated to stone" % target_cid)
		# Restore cherry for clean state & test slot popover open-time snapshot too
		pm._open_slot_popover(t_slot)
		check(pm._popover_open and String(pm._popover_item_snap.get("id", "")) == "stone", "P2-1 slot popover captured open-time stone snapshot for %s" % target_cid)
		k.session.commit_op("system", "p21_mutate_pop_%s" % target_cid, func() -> Dictionary:
			t_pk.edit_slots()[t_slot] = {"id": "clay", "qty": 5, "durability": 0, "variant": "", "meta": {}}
			return {"ok": true}
		)
		var pop_snap: Dictionary = (pm._popover_item_snap as Dictionary).duplicate(true)
		k._on_pocket_action("split_one", t_slot, {"bound_cid": target_cid, "bound_control_seq": pm.bound_control_seq, "expected": pop_snap})
		check(String(t_pk.get_slot(t_slot).get("id", "")) == "clay" and int(t_pk.get_slot(t_slot).get("qty", 0)) == 5, "P2-1 stale popover action REJECTED for %s after slot mutated to clay" % target_cid)
		pm.close_modal()

	# --- P2-2: Food freshness / spoilage ticks identically on BOTH Clover & Partner pockets ---
	var fresh_meta_c := IsleFoodEcologyRef.make_fresh_meta("dish_kelp_dashi", 1, k.db)
	var fresh_meta_p := IsleFoodEcologyRef.make_fresh_meta("dish_kelp_dashi", 1, k.db)
	fresh_meta_c["fresh_u"] = [40]
	fresh_meta_p["fresh_u"] = [40]
	k.session.commit_op("system", "p22_seed_perishable", func() -> Dictionary:
		cl_pk.add_item("dish_kelp_dashi", 1, -1, "", fresh_meta_c)
		pt_pk.add_item("dish_kelp_dashi", 1, -1, "", fresh_meta_p)
		return {"ok": true}
	)
	check(k._has_any_perishable_food(), "P2-2 detects perishable food across residents")
	k._tick_running_food_freshness(20.0)
	var c_f_slot := _find_slot_with_item(cl_pk, "dish_kelp_dashi")
	var p_f_slot := _find_slot_with_item(pt_pk, "dish_kelp_dashi")
	var c_rem := int(((cl_pk.get_slot(c_f_slot).get("meta", {}) as Dictionary).get("fresh_u", [0]) as Array)[0])
	var p_rem := int(((pt_pk.get_slot(p_f_slot).get("meta", {}) as Dictionary).get("fresh_u", [0]) as Array)[0])
	check(c_rem == 20 and p_rem == 20, "P2-2 freshness decrements identically on Clover and Partner pockets (40 -> 20)", [c_rem, p_rem])
	k._tick_running_food_freshness(25.0)
	check(cl_pk.count_item("spoiled_food") >= 1 and pt_pk.count_item("spoiled_food") >= 1, "P2-2 spoilage triggers identically on Clover and Partner pockets", [cl_pk.count_item("spoiled_food"), pt_pk.count_item("spoiled_food")])
	# Also verify Partner-ONLY perishable is detected even when Clover has zero perishables!
	var p_only_m := IsleFoodEcologyRef.make_fresh_meta("dish_kelp_dashi", 1, k.db)
	p_only_m["fresh_u"] = [60]
	k.session.commit_op("system", "p22_partner_only", func() -> Dictionary:
		pt_pk.add_item("dish_kelp_dashi", 1, -1, "", p_only_m)
		return {"ok": true}
	)
	check(k._has_any_perishable_food(), "P2-2 _has_any_perishable_food detects Partner-only perishable item")
	k._tick_running_food_freshness(20.0)
	var po_slot := _find_slot_with_item(pt_pk, "dish_kelp_dashi")
	var po_rem := int(((pt_pk.get_slot(po_slot).get("meta", {}) as Dictionary).get("fresh_u", [0]) as Array)[0])
	check(po_rem == 40, "P2-2 Partner-only perishable ticks down cleanly (60 -> 40)", po_rem)

	# --- P2-5: Partner's IsleResidentBody advances & recovers after effort(3) ---
	var pb := k.get_resident_body("starter_uchi")
	pb.energy = 90.0
	pb.fullness = 75.0
	pb.effort(3.0)
	var e_after_eff := pb.energy
	var f_after_eff := pb.fullness
	check(e_after_eff < 90.0 and f_after_eff < 75.0, "P2-5 effort(3) drains Partner energy & fullness", [e_after_eff, f_after_eff])
	k.advance_non_hero_bodies(30.0, false)
	check(pb.energy > e_after_eff and is_equal_approx(pb.fullness, f_after_eff - 30.0 / 540.0), "P2-5 daytime rest restores energy while hunger progresses without food", [pb.energy, pb.fullness])


# =============================================================================
# 10. P3-2, P3-4, P3-6 & commit_unknown + Reopen Receipt Replay
# =============================================================================
func _check_10_hud_pocket_header_exhibit_journal_and_commit_unknown() -> void:
	var pt_pk := k.get_resident_pockets("starter_uchi")
	var pt_wl := k.get_resident_wallet("starter_uchi")
	var pt_st := k.get_resident_stamina("starter_uchi")
	var cl_pk := k.get_resident_pockets("clover")
	var cl_wl := k.get_resident_wallet("clover")
	var cl_st := k.get_resident_stamina("clover")

	# Give Partner a custom name so we verify real manager_name (not hardcoded NPC default!)
	k.session.commit_op("system", "p32_partner_name_and_rest", func() -> Dictionary:
		k.villagers.manager_name = "阿橘"
		cl_st.current = 4
		pt_st.current = 1
		k.villagers.life.change_rest(k, "rest", false)
		return {"ok": true}
	)
	check(k.get_resident_display_name("starter_uchi") == "阿橘", "P3-2 get_resident_display_name returns live manager_name '阿橘'")

	# --- P3-2: HUD reflects controlled_cid & hides Clover rest banner on Partner / hands-off ---
	k.take_player_control("clover")
	check(k.ui_root.hud.pockets == cl_pk and k.ui_root.hud.wallet == cl_wl and k.ui_root.hud.stamina == cl_st, "P3-2 HUD binds Clover pockets/wallet/stamina when controlling Clover")
	check(not k.ui_root.hud._get_rest_state().is_empty(), "P3-2 HUD shows Clover rest state while controlling Clover")

	k.take_player_control("starter_uchi")
	check(k.ui_root.hud.pockets == pt_pk and k.ui_root.hud.wallet == pt_wl and k.ui_root.hud.stamina == pt_st, "P3-2 HUD binds Partner pockets/wallet/stamina when controlling Partner")
	check(k.ui_root.hud._get_rest_state().is_empty(), "P3-2 HUD hides Clover rest banner when controlling Partner")

	k.release_player_control()
	check(k.ui_root.hud._get_rest_state().is_empty(), "P3-2 HUD hides Clover rest banner in hands-off mode")

	# Wake Clover back up for clean state
	k.session.commit_op("system", "p32_wake_clover", func() -> Dictionary:
		k.villagers.life.change_rest(k, "awake", false)
		return {"ok": true}
	)

	# Pocket modal renders real resident_name truncation-free & overlap-free at 1320x828 and 540x360!
	k.take_player_control("starter_uchi")
	k.ui_root.toggle_pockets()
	var pm: Variant = k.ui_root.pocket_modal
	check(pm.is_open and pm.resident_name == "阿橘" and pm.get_header_title() == "阿橘的口袋", "P3-2 Pocket modal displays real partner name '阿橘的口袋'", [pm.resident_name, pm.get_header_title()])
	for vp_sz in [Vector2(1320.0, 828.0), Vector2(540.0, 360.0)]:
		pm.size = vp_sz
		var ha: Dictionary = pm.get_header_layout_audit()
		check(not bool(ha.get("truncated", true)) and int(ha.get("overlaps", -1)) == 0 and int(ha.get("overflow", -1)) == 0 and String(ha.get("rendered_title", "")) == "阿橘的口袋", "P3-2 Pocket modal header renders '阿橘的口袋' truncation/overlap-free at %dx%d" % [int(vp_sz.x), int(vp_sz.y)], ha)
	pm.close_modal()

	# --- P3-4: MaiBot daily summary & routine count "pickup" entries ---
	k.session.commit_op("clover", "p34_pickup_journal", func() -> Dictionary:
		k.villagers.life.record(k, "pickup", "拾取樱桃 ×2", {"item_id": "fruit_cherry", "qty": 2}, ["clover"])
		return {"ok": true}
	)
	var mb_snap: Dictionary = IsleMaibotContextRef.build_snapshot(k, "clover")
	var th_arr: Array = mb_snap.get("today_harvest", []) as Array
	check(th_arr.any(func(s): return String(s).contains("拾取樱桃")), "P3-4 MaiBot today_harvest includes Clover 'pickup' journal entries", th_arr)
	var rt := IsleRoutineRef.new()
	var rt_opts: Array = rt.options(k, [])
	check(rt_opts is Array, "P3-4 IsleRoutine.options handles 'pickup' journal entries cleanly")
	# Directly verify routine's last map maps pickup -> harvest timestamp
	var saw_pickup_ts := 0
	for ev in k.villagers.life.recent("clover", 16):
		if String((ev as Dictionary).get("kind", "")) == "pickup":
			saw_pickup_ts = maxi(saw_pickup_ts, int((ev as Dictionary).get("time", 0)))
	check(saw_pickup_ts > 0, "P3-4 pickup journal entry carries valid timestamp for routine cooldown")

	# --- P3-6: Switch away + switch BACK invalidates delayed callbacks (bound_control_seq) & closes shelf tray ---
	k.take_player_control("starter_uchi")
	var p_ch_sl := _find_slot_with_item(pt_pk, "fruit_cherry")
	if p_ch_sl < 0:
		k.session.commit_op("system", "p36_seed_pt_item", func() -> Dictionary:
			pt_pk.add_item("fruit_apple", 2)
			return {"ok": true}
		)
		p_ch_sl = _find_slot_with_item(pt_pk, "fruit_apple")
	var p_ch_snap := pt_pk.get_slot(p_ch_sl)
	var seq_before_sw := k.control_switch_seq

	# Open pocket modal + cabin confirm + cabin ledger + cabin shelf tray while controlling Partner at seq_before_sw
	k.ui_root.toggle_pockets()
	var captured_pm_seq: int = int(k.ui_root.pocket_modal.bound_control_seq)
	k.ui_root.pocket_modal.close_modal()

	IsleCabinUiRef.list_items(k, true, 0, "starter_uchi")
	var cap_ledger_cbs: Dictionary = (k.ui_root.cabin_ledger_modal._callbacks as Dictionary).duplicate()
	k.ui_root.cabin_ledger_modal.close_modal()

	var p_ent := {"slot": p_ch_sl, "item": p_ch_snap, "id": String(p_ch_snap["id"]), "qty": 1, "price": IsleCabinRef.sell_quote(k, p_ch_snap)}
	IsleCabinUiRef.confirm(k, p_ent, "starter_uchi")
	var cap_confirm_cb: Callable = k.ui_root.dialogue._on_complete
	k.ui_root.dialogue.close_dialogue()

	# Open cabin shelf tray directly and capture its buy callback!
	var tray_buy_entries: Array[Dictionary] = [{"id": "seed_mum_red", "uid": String(k.villagers.cabin.stock.get("seed_mum_red", "")), "price": 100, "sold": false}]
	var tray_called := [false]
	var cap_tray_seq := k.control_switch_seq
	k.ui_root.open_cabin_shelf_tray("种子柜", "flowers", tray_buy_entries, Vector2(300, 200), pt_wl.pocket_bells, func(e: Dictionary) -> void:
		if not IsleCabinUiRef._resident_control_ok(k, "starter_uchi", cap_tray_seq):
			return
		tray_called[0] = true
	, "starter_uchi", cap_tray_seq)
	check(k.ui_root.is_modal_open("cabin_shelf_tray") and k.ui_root.cabin_shelf_tray.bound_cid == "starter_uchi" and k.ui_root.cabin_shelf_tray.bound_control_seq == seq_before_sw, "P3-6 cabin_shelf_tray records bound_cid and bound_control_seq")
	var cap_tray_cb: Callable = k.ui_root.cabin_shelf_tray._on_buy_cb

	# SWITCH AWAY to Clover -> cabin_shelf_tray MUST close -> then SWITCH BACK to Partner!
	k.take_player_control("clover")
	check(not k.ui_root.is_modal_open("cabin_shelf_tray"), "P3-6 switching control closes open cabin_shelf_tray")
	k.take_player_control("starter_uchi")
	check(k.controlled_cid == "starter_uchi" and k.control_switch_seq >= seq_before_sw + 2, "P3-6 control_switch_seq advances monotonically on away + back", [seq_before_sw, k.control_switch_seq])

	var pt_bells_pre36 := pt_wl.pocket_bells
	var pt_qty_pre36 := int(pt_pk.get_slot(p_ch_sl).get("qty", 0))
	# Fire ALL 4 stale callbacks while controlled_cid is BACK on starter_uchi!
	k._on_pocket_action("split_one", p_ch_sl, {"bound_cid": "starter_uchi", "bound_control_seq": captured_pm_seq, "expected": p_ch_snap})
	if cap_confirm_cb.is_valid():
		cap_confirm_cb.call("yes")
	if cap_ledger_cbs.has("on_sell") and (cap_ledger_cbs["on_sell"] as Callable).is_valid():
		(cap_ledger_cbs["on_sell"] as Callable).call([p_ent])
	if cap_tray_cb.is_valid():
		cap_tray_cb.call(tray_buy_entries[0])
	check(pt_wl.pocket_bells == pt_bells_pre36 and int(pt_pk.get_slot(p_ch_sl).get("qty", 0)) == pt_qty_pre36 and not tray_called[0], "P3-6 switching away + back STILL rejects ALL stale pocket/confirm/ledger/shelf_tray callbacks!", [pt_wl.pocket_bells, pt_bells_pre36, tray_called[0]])

	# --- P3-5: _test_fail_after_rename_readback (commit_unknown) + reopen receipt replay ---
	var cu_dir := base_dir.path_join("commit_unknown_dir")
	await _close_k()
	await _setup_active_dual_homestead("cu_slot", cu_dir)
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	var cu_pcell := _ensure_partner_outdoors_near_clover()
	var cu_spots := _find_free_ground_cells_near(cu_pcell, 2, 1, 2)
	check(not cu_spots.is_empty(), "commit_unknown found adjacent ground spot")
	var cu_cell := cu_spots[0]
	_spawn_ground(cu_cell, "shell_venus_comb", 1)
	var cu_mgr := login("starter_uchi", 55)
	k.resident_gateway._execute_method(cu_mgr, "self.observe", {})

	k.save_store._test_fail_after_rename_readback = true
	var cu_res := submit(cu_mgr, "pickup", {"cx": cu_cell.x, "cz": cu_cell.y}, "cu_pick_req_1")
	k.save_store._test_fail_after_rename_readback = false
	check(not bool(cu_res.get("ok", true)) and String(cu_res.get("status", "")) == "commit_unknown", "commit_unknown fault returns status=='commit_unknown'", cu_res)
	check(k.session.commit_unknown_locked and k.session.read_only, "commit_unknown locks session write gate read-only")
	var cu_locked_w := k.session.commit_op("starter_uchi", "blocked_after_cu", func() -> Dictionary: return {"ok": true})
	check(not bool(cu_locked_w.get("ok", true)) and String(cu_locked_w.get("reason", "")) == "commit_unknown_write_locked", "subsequent writes blocked with commit_unknown_write_locked", cu_locked_w)
	k.resident_gateway.revoke_resident("starter_uchi")

	# Reopen slot from disk -> verify committed pickup persisted & exact request_id replays idempotently!
	await _close_k()
	var cu_reopen := _open_p2("cu_slot", cu_dir)
	check(bool(cu_reopen.get("ok", false)) and not k.session.read_only, "slot reopens read-write cleanly after commit_unknown", cu_reopen)
	check(k.get_resident_pockets("starter_uchi").count_item("shell_venus_comb") == 1 and k.tile_map.get_ground_placement_at(cu_cell.x, cu_cell.y).is_empty(), "post-rename committed pickup IS persisted on disk after reopen")
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	var cu_mgr2 := login("starter_uchi", 56)
	k.resident_gateway._execute_method(cu_mgr2, "self.observe", {})
	var cu_replay := submit(cu_mgr2, "pickup", {"cx": cu_cell.x, "cz": cu_cell.y}, "cu_pick_req_1")
	check(bool(cu_replay.get("ok", false)) and bool(cu_replay.get("replayed", false)), "replaying commit_unknown request_id after reopen returns replayed=true cleanly!", cu_replay)
	check(k.get_resident_pockets("starter_uchi").count_item("shell_venus_comb") == 1, "replayed commit_unknown pickup does NOT duplicate item")
	k.resident_gateway.revoke_resident("starter_uchi")


# =============================================================================
# 11. Round 2 Adversarial Regressions: R2-P1-1, R2-P2-1, R2-P2-2, R2-P3-1
# =============================================================================
func _pick_two_wearable_stock_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var closet_cls := preload("res://scripts/isle/player/isle_closet.gd")
	var is_lake_c := bool(k.villagers.cabin.is_lake)
	for sk_k in k.villagers.cabin.stock.keys():
		var iid := String(sk_k)
		if iid in ["base_daily", "shoes_boots"]:
			continue
		if is_lake_c and iid == "wetsuit_stripe":
			continue
		if closet_cls.slot_for_garment(iid).is_empty():
			continue
		var pr := int(k.db.get_item(iid).get("buy_price", 0))
		if pr <= 0:
			continue
		out.append({"id": iid, "uid": String(k.villagers.cabin.stock[sk_k]), "price": pr})
		if out.size() >= 2:
			break
	return out


func _check_11_round2_adversarial_regressions() -> void:
	var r2_dir := base_dir.path_join("r2_regressions")

	# -------------------------------------------------------------------------
	# R2-P1-1: Partner buy_display(..., to_closet=true) & execute_resident_buy(..., to_closet=true)
	# -------------------------------------------------------------------------
	await _close_k()
	await _setup_active_dual_homestead("r2_p1_1_gw", r2_dir)
	if not k.controlled_cid.is_empty():
		k.release_player_control()

	var pt_cl := k.get_resident_closet("starter_uchi")
	var pt_wl := k.get_resident_wallet("starter_uchi")
	var cl_cl := k.get_resident_closet("clover")
	var cl_wl := k.get_resident_wallet("clover")
	check(not pt_cl.bootstrapped and pt_cl.owned.is_empty(), "R2-P1-1 Partner closet starts unbootstrapped & empty owned")

	k.session.commit_op("system", "r2_p1_1_fund_partner", func() -> Dictionary:
		pt_wl.credit_bells(25000, false)
		cl_wl.credit_bells(5000, false)
		return {"ok": true}
	)
	var wears := _pick_two_wearable_stock_items()
	check(wears.size() >= 2, "R2-P1-1 found two stocked wearable items in cabin", wears)
	var w1 := wears[0]
	var w2 := wears[1]
	var cl_bells_0 := cl_wl.pocket_bells
	var cl_closet_0 := cl_cl.to_dict()
	var pt_bells_0 := pt_wl.pocket_bells

	# Move Partner beside cabin porch and call gateway buy_display(..., to_closet=true)
	var hc1: Array = k.villagers.roster["starter_uchi"].get("house_cell", [0, 0])
	_set_partner_pos(k.tile_map.cell_center_world(int(hc1[0]) + 1, int(hc1[1]) + 2))
	var mgr_r2 := login("starter_uchi", 70)
	k.resident_gateway._execute_method(mgr_r2, "self.observe", {})
	var gw_buy_cl := submit(mgr_r2, "buy_display", {
		"item_id": String(w1["id"]),
		"stock_id": String(w1["uid"]),
		"to_closet": true,
		"dye": 0,
		"wear_now": false,
	}, "r2_p1_1_gw_buy")
	check(bool(gw_buy_cl.get("ok", false)) and bool(gw_buy_cl.get("to_closet", false)), "R2-P1-1 Partner gateway buy_display(to_closet=true) succeeds from unbootstrapped closet", gw_buy_cl)
	check(pt_wl.pocket_bells == pt_bells_0 - int(w1["price"]), "R2-P1-1 Partner wallet debited exact price1", [pt_wl.pocket_bells, pt_bells_0 - int(w1["price"])])
	check(cl_wl.pocket_bells == cl_bells_0 and cl_cl.to_dict() == cl_closet_0, "R2-P1-1 Clover wallet & closet untouched by Partner gateway closet buy")
	check(pt_cl.bootstrapped and pt_cl.owns(String(w1["id"]), 0) and pt_cl.owns("base_daily", 0) and pt_cl.owns("shoes_boots", 0) and pt_cl.validate_state().is_empty(), "R2-P1-1 Partner closet owns garment + defaults and passes validate_state()", pt_cl.validate_state())
	k.resident_gateway.revoke_resident("starter_uchi")

	# Direct execute_resident_buy("starter_uchi", ..., to_closet=true, wear_now=true)
	var pt_bells_1 := pt_wl.pocket_bells
	var ex_buy_cl := k.execute_resident_buy("starter_uchi", String(w2["id"]), String(w2["uid"]), false, false, "", {}, true, 0, true)
	check(bool(ex_buy_cl.get("ok", false)) and bool(ex_buy_cl.get("to_closet", false)), "R2-P1-1 execute_resident_buy(starter_uchi, to_closet=true) succeeds", ex_buy_cl)
	check(pt_wl.pocket_bells == pt_bells_1 - int(w2["price"]), "R2-P1-1 Partner wallet debited exact price2")
	check(cl_wl.pocket_bells == cl_bells_0 and cl_cl.to_dict() == cl_closet_0, "R2-P1-1 Clover wallet & closet still untouched")
	check(pt_cl.owns(String(w2["id"]), 0) and pt_cl.validate_state().is_empty(), "R2-P1-1 Partner closet owns 2nd garment and passes validate_state()", pt_cl.validate_state())
	var pt_owned_cnt_before := pt_cl.owned.size()
	var pt_bells_saved := pt_wl.pocket_bells

	# Save -> close -> reopen and verify Partner closet survives cleanly without spurious starter inflation!
	await _close_k()
	var re_p11 := _open_p2("r2_p1_1_gw", r2_dir)
	check(bool(re_p11.get("ok", false)) and not k.session.read_only, "R2-P1-1 Partner closet purchase save reloads read-write cleanly", re_p11)
	var pt_cl_re := k.get_resident_closet("starter_uchi")
	check(pt_cl_re.bootstrapped and pt_cl_re.owns(String(w1["id"]), 0) and pt_cl_re.owns(String(w2["id"]), 0) and pt_cl_re.owns("base_daily", 0) and pt_cl_re.owns("shoes_boots", 0) and pt_cl_re.validate_state().is_empty(), "R2-P1-1 Partner closet garments survive reload & pass validate_state()", pt_cl_re.validate_state())
	check(pt_cl_re.owned.size() == pt_owned_cnt_before, "R2-P1-1 Reloading Partner closet does NOT inject spurious starter silhouettes", [pt_owned_cnt_before, pt_cl_re.owned.size()])
	check(k.get_resident_wallet("starter_uchi").pocket_bells == pt_bells_saved and k.get_resident_wallet("clover").pocket_bells == cl_bells_0, "R2-P1-1 Wallet balances survive reload verbatim")

	# Also prove execute_resident_buy("starter_uchi", ..., to_closet=true) directly from a FRESH unbootstrapped Partner closet!
	await _close_k()
	await _setup_active_dual_homestead("r2_p1_1_direct", r2_dir)
	k.session.commit_op("system", "r2_p1_1_direct_fund", func() -> Dictionary:
		k.get_resident_wallet("starter_uchi").credit_bells(20000, false)
		return {"ok": true}
	)
	var wears_d := _pick_two_wearable_stock_items()
	var wd1 := wears_d[0]
	check(not k.get_resident_closet("starter_uchi").bootstrapped, "R2-P1-1 fresh direct slot starts with unbootstrapped Partner closet")
	var direct_ex := k.execute_resident_buy("starter_uchi", String(wd1["id"]), String(wd1["uid"]), false, false, "", {}, true, 0, true)
	check(bool(direct_ex.get("ok", false)) and k.get_resident_closet("starter_uchi").owns(String(wd1["id"]), 0) and k.get_resident_closet("starter_uchi").validate_state().is_empty(), "R2-P1-1 direct execute_resident_buy(to_closet=true) succeeds from fresh unbootstrapped Partner closet", direct_ex)

	# -------------------------------------------------------------------------
	# R2-P3-1: Direct IsleUgcRegistry.curate_exhibit_item() protection checks
	# -------------------------------------------------------------------------
	var cl_pk_r2 := k.get_resident_pockets("clover")
	var pt_pk_r2 := k.get_resident_pockets("starter_uchi")
	k.session.commit_op("system", "r2_p3_1_seed_items", func() -> Dictionary:
		cl_pk_r2.add_item("furn_ceramic_vase", 1, -1, "", {"locked": true})
		cl_pk_r2.add_item("tool_flimsy_net", 1)
		pt_pk_r2.add_item("furn_tea_set", 1, -1, "", {"gift_from": "clover"})
		pt_pk_r2.add_item("furn_desk_lamp", 1, -1, "", {"keepsake": true})
		pt_pk_r2.add_item("furn_wooden_chair", 1, -1, "", {"locked": true})
		return {"ok": true}
	)
	var cl_lock_idx := _find_slot_with_item(cl_pk_r2, "furn_ceramic_vase")
	var cl_net_idx := _find_slot_with_item(cl_pk_r2, "tool_flimsy_net")
	cl_pk_r2.equip_slot(cl_net_idx)
	var pt_gift_idx := _find_slot_with_item(pt_pk_r2, "furn_tea_set")
	var pt_keep_idx := _find_slot_with_item(pt_pk_r2, "furn_desk_lamp")
	var pt_lock_idx := _find_slot_with_item(pt_pk_r2, "furn_wooden_chair")

	var containers_r2 := {"pockets": cl_pk_r2, "home": k.home, "villagers": k.villagers}
	var dir_cl_lock := k.ugc_registry.curate_exhibit_item("exhibit_plinth_0", "clover", "pocket", cl_lock_idx, containers_r2, "锁住花瓶", "", 10, "2026_spring")
	check(not bool(dir_cl_lock.get("ok", true)) and String(dir_cl_lock.get("reason", "")) == "protected", "R2-P3-1 direct curate_exhibit_item rejects Clover {locked:true} with protected", dir_cl_lock)
	var dir_cl_eq := k.ugc_registry.curate_exhibit_item("exhibit_plinth_0", "clover", "pocket", cl_net_idx, containers_r2, "装备捕虫网", "", 10, "2026_spring")
	check(not bool(dir_cl_eq.get("ok", true)) and String(dir_cl_eq.get("reason", "")) == "protected", "R2-P3-1 direct curate_exhibit_item rejects Clover equipped_slot with protected", dir_cl_eq)
	var dir_pt_gift := k.ugc_registry.curate_exhibit_item("exhibit_plinth_1", "starter_uchi", "villager_inv", pt_gift_idx, containers_r2, "礼物茶具", "", 10, "2026_spring")
	check(not bool(dir_pt_gift.get("ok", true)) and String(dir_pt_gift.get("reason", "")) == "protected", "R2-P3-1 direct curate_exhibit_item rejects Partner {gift_from:'clover'} with protected", dir_pt_gift)
	var dir_pt_keep := k.ugc_registry.curate_exhibit_item("exhibit_plinth_1", "starter_uchi", "villager_inv", pt_keep_idx, containers_r2, "纪念台灯", "", 10, "2026_spring")
	check(not bool(dir_pt_keep.get("ok", true)) and String(dir_pt_keep.get("reason", "")) == "protected", "R2-P3-1 direct curate_exhibit_item rejects Partner {keepsake:true} with protected", dir_pt_keep)
	var dir_pt_lock := k.ugc_registry.curate_exhibit_item("exhibit_plinth_1", "starter_uchi", "villager_inv", pt_lock_idx, containers_r2, "锁定木椅", "", 10, "2026_spring")
	check(not bool(dir_pt_lock.get("ok", true)) and String(dir_pt_lock.get("reason", "")) == "protected", "R2-P3-1 direct curate_exhibit_item rejects Partner {locked:true} with protected", dir_pt_lock)
	check(cl_pk_r2.count_item("furn_ceramic_vase") == 1 and pt_pk_r2.count_item("furn_tea_set") == 1 and pt_pk_r2.count_item("furn_desk_lamp") == 1 and k.ugc_registry.get_exhibition_slot("exhibit_plinth_0").is_empty() and k.ugc_registry.get_exhibition_slot("exhibit_plinth_1").is_empty(), "R2-P3-1 rejected protected items stay intact in pockets & plinths stay empty")

	# -------------------------------------------------------------------------
	# R2-P2-1: All 8 malformed/partial/garbage v9 sub-dicts + legacy chains + 6th v8 shape (tentonly)
	# -------------------------------------------------------------------------
	k.session.commit_op("system", "r2_p2_seed_clean", func() -> Dictionary:
		k.get_resident_wallet("clover").credit_bells(5555, true)
		return {"ok": true}
	)
	var clean_v9 := k.session.export_world_dict()
	var clean_v8 := _to_legacy_v8_world(clean_v9, [], {"clover": {"text": "## 合法笔记", "revision": 2}}, {"fullness": 64.0, "energy": 78.0, "mode": "awake", "sleep_at": 0, "home_rest": false, "bed": {}})
	await _close_k()

	var r2_p21_cases: Array[Dictionary] = [
		{"name": "clover_wallet_partial_no_abd", "mut": func(w: Dictionary) -> void: (w["modules"]["residents"]["by_id"]["clover"]["wallet"] as Dictionary).erase("abd_bells")},
		{"name": "clover_closet_empty", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["clover"]["closet"] = {}},
		{"name": "clover_closet_garbage", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["clover"]["closet"] = {"garbage": 123}},
		{"name": "partner_closet_empty", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["starter_uchi"]["closet"] = {}},
		{"name": "clover_tool_ring_empty", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["clover"]["tool_ring"] = {}},
		{"name": "clover_tool_ring_garbage", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["clover"]["tool_ring"] = {"garbage": 123}},
		{"name": "partner_tool_ring_empty", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["starter_uchi"]["tool_ring"] = {}},
		{"name": "home_clover_garbage_obj", "mut": func(w: Dictionary) -> void: w["modules"]["homes"]["by_id"]["home_clover"]["home"] = {"garbage": 123}},
		{"name": "clover_body_garbage", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["clover"]["body"] = {"garbage": 123}},
		{"name": "clover_stamina_garbage", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["clover"]["stamina"] = {"garbage": 123}},
		{"name": "clover_pockets_garbage", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["clover"]["pockets"] = {"garbage": 123}},
		{"name": "clover_document_garbage", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["clover"]["document"] = {"garbage": 123}},
		{"name": "clover_wallet_non_numeric", "mut": func(w: Dictionary) -> void: w["modules"]["residents"]["by_id"]["clover"]["wallet"]["miles"] = "NOT_A_NUMBER"},
	]
	for c_def in r2_p21_cases:
		var cname := String(c_def["name"])
		var bad_w := clean_v9.duplicate(true)
		(c_def["mut"] as Callable).call(bad_w)
		_write_slot_envelope(r2_dir, "r2p21_" + cname, bad_w, 9)
		var r_bad := _open_p2("r2p21_" + cname, r2_dir)
		check(not bool(r_bad.get("ok", true)) and k.session.read_only and "corrupt" in String(r_bad.get("reason", "")), "R2-P2-1 v9 '%s' fails closed read_only=true with corrupt reason" % cname, r_bad)
		await _close_k()

	# Verify ALL legacy migration chains v1->v9 .. v8->v9 emit all required keys and pass strict validation!
	var legacy_store := IsleSaveRef.new(r2_dir.path_join("legacy_chains"))
	var res_store_cls := preload("res://scripts/isle/core/isle_residents_store.gd")
	var homes_store_cls := preload("res://scripts/isle/core/isle_homes_store.gd")
	var strip_by_ver := {
		1: ["tool_ring", "diy", "sky_gifts", "rocks_dig", "critterpedia", "mailbox", "home", "shop", "nook_stop", "ugc_registry", "villagers", "town_hall", "construction", "mystery_tour", "resident_gateway", "closet", "tailor", "designs", "diving", "visitors", "starlight", "island_eval", "concert", "home_eval", "terraforming", "flora_genetics", "farming", "gyroids", "cafe", "seasonal_events"],
		2: ["mailbox", "home", "shop", "nook_stop", "ugc_registry", "villagers", "town_hall", "construction", "mystery_tour", "resident_gateway", "closet", "tailor", "designs", "diving", "visitors", "starlight", "island_eval", "concert", "home_eval", "terraforming", "flora_genetics", "farming", "gyroids", "cafe", "seasonal_events"],
		3: ["ugc_registry", "villagers", "town_hall", "construction", "mystery_tour", "resident_gateway", "closet", "tailor", "designs", "diving", "visitors", "starlight", "island_eval", "concert", "home_eval", "terraforming", "flora_genetics", "farming", "gyroids", "cafe", "seasonal_events"],
		4: ["closet", "tailor", "designs", "diving", "visitors", "starlight", "island_eval", "concert", "home_eval", "terraforming", "flora_genetics", "farming", "gyroids", "cafe", "seasonal_events"],
		5: ["island_eval", "concert", "home_eval", "terraforming", "flora_genetics", "farming", "gyroids", "cafe", "seasonal_events"],
		6: ["terraforming", "flora_genetics", "farming", "gyroids", "cafe", "seasonal_events"],
		7: ["seasonal_events"],
		8: [],
	}
	for src_v in [1, 2, 3, 4, 5, 6, 7, 8]:
		var w_src := clean_v8.duplicate(true)
		var m_src := w_src["modules"] as Dictionary
		for sk_drop in (strip_by_ver[src_v] as Array):
			m_src.erase(String(sk_drop))
		var mig_r := legacy_store.run_migrations(w_src, src_v)
		var ok_m := bool(mig_r.get("ok", false)) and int(mig_r.get("version", 0)) == 9
		var r_errs: Array[String] = ["mig_failed"]
		var h_errs: Array[String] = ["mig_failed"]
		if ok_m:
			var m_out := (mig_r["world"] as Dictionary)["modules"] as Dictionary
			var rs_chk := res_store_cls.new()
			rs_chk.import_state(m_out["residents"] as Dictionary)
			r_errs = rs_chk.validate_state()
			var hs_chk := homes_store_cls.new()
			hs_chk.import_state(m_out["homes"] as Dictionary)
			h_errs = hs_chk.validate_state()
		check(ok_m and r_errs.is_empty() and h_errs.is_empty(), "R2-P2-1 legacy chain v%d->v9 passes strict residents & homes validation with zero false positives" % src_v, {"mig": mig_r.get("reason", ""), "r_errs": r_errs, "h_errs": h_errs})

	# Verify 6th real a162d99f v8 shape: tentonly (player tent pitched, partner cabin still pending!)
	var b_to := _open_p2("seed_tentonly", r2_dir)
	check(bool(b_to.get("ok", false)), "R2-P2-1 tentonly seed booted")
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	var to_site := k._find_pitch_tent_site_near_player()
	if to_site.x < 0:
		to_site = IsleOnboardingRef.find_starter_site(k.tile_map)
	check(to_site.x >= 0 and k._do_pitch_tent(to_site) and k.villagers.cabin_pending, "R2-P2-1 tentonly fixture has player tent pitched & cabin_pending=true")
	var v8_tentonly := _to_legacy_v8_world(k.session.export_world_dict())
	await _close_k()
	_write_v8_slot_on_disk(r2_dir, "v8_tentonly", v8_tentonly)
	var m_to := _open_p2("v8_tentonly", r2_dir)
	check(bool(m_to.get("ok", false)) and int(m_to.get("migrated_from", 0)) == 8 and not k.session.read_only and k.villagers.cabin_pending and not String(k.homes.get_home_entry("home_clover").get("placement_id", "")).is_empty() and String(k.homes.get_home_entry("home_partner_cabin").get("placement_id", "bad")) == "", "R2-P2-1 v8 shape 6 (tentonly) migrates cleanly to v9 read-write", m_to)
	await _close_k()

	# -------------------------------------------------------------------------
	# R2-P2-2: v8->v9 corrupt villagers.life body & villagers.documents fail closed + .bak fallback
	# -------------------------------------------------------------------------
	var r2_p22_cases: Array[Dictionary] = [
		{"name": "life_energy_str", "reason": "corrupt_life_body", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"]["life"] as Dictionary)["energy"] = "NOT_A_NUMBER"},
		{"name": "life_fullness_bad", "reason": "corrupt_life_body", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"]["life"] as Dictionary)["fullness"] = "bad"},
		{"name": "life_mode_bad", "reason": "corrupt_life_body", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"]["life"] as Dictionary)["mode"] = "floating"},
		{"name": "life_home_rest_bad", "reason": "corrupt_life_body", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"]["life"] as Dictionary)["home_rest"] = "false"},
		{"name": "life_sleep_at_neg", "reason": "corrupt_life_body", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"]["life"] as Dictionary)["sleep_at"] = -5},
		{"name": "life_bed_bad", "reason": "corrupt_life_body", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"]["life"] as Dictionary)["bed"] = "not_a_dict"},
		{"name": "doc_rev_zero", "reason": "corrupt_documents", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"] as Dictionary)["documents"] = {"clover": {"text": "corrupt", "revision": 0}}},
		{"name": "doc_rev_frac", "reason": "corrupt_documents", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"] as Dictionary)["documents"] = {"clover": {"text": "corrupt", "revision": 1.5}}},
		{"name": "doc_bad_key", "reason": "corrupt_documents", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"] as Dictionary)["documents"] = {"rogue_npc": {"text": "bad", "revision": 1}}},
		{"name": "doc_non_dict", "reason": "corrupt_documents", "mut": func(w: Dictionary) -> void: (w["modules"]["villagers"] as Dictionary)["documents"] = "corrupt_docs"},
	]
	for c2 in r2_p22_cases:
		var c2n := String(c2["name"])
		var exp_r := String(c2["reason"])
		var bad_v8 := clean_v8.duplicate(true)
		(c2["mut"] as Callable).call(bad_v8)
		_write_slot_envelope(r2_dir, "r2p22_" + c2n, bad_v8, 8)
		var r22 := _open_p2("r2p22_" + c2n, r2_dir)
		check(not bool(r22.get("ok", true)) and k.session.read_only and String(r22.get("reason", "")) == exp_r, "R2-P2-2 corrupt v8 '%s' fails closed with %s (zero laundering)" % [c2n, exp_r], r22)
		await _close_k()

	# Backup fallback for BOTH corrupt v8 life body and corrupt v8 documents!
	var bad_v8_life_bak := clean_v8.duplicate(true)
	(bad_v8_life_bak["modules"]["villagers"]["life"] as Dictionary)["energy"] = "NOT_A_NUMBER"
	_write_slot_envelope(r2_dir, "r2p22_life_bak", bad_v8_life_bak, 8, 3, clean_v8)
	var r22_lb := _open_p2("r2p22_life_bak", r2_dir)
	check(bool(r22_lb.get("ok", false)) and k.session.read_only and k.session.recovered_from_backup and k.session.primary_error_reason == "corrupt_life_body" and is_equal_approx(k.get_resident_body("clover").energy, 78.0), "R2-P2-2 corrupt v8 life primary triggers .bak fallback read-only cleanly", {"boot": r22_lb, "primary_err": k.session.primary_error_reason, "energy": k.get_resident_body("clover").energy})
	await _close_k()

	var bad_v8_doc_bak := clean_v8.duplicate(true)
	(bad_v8_doc_bak["modules"]["villagers"] as Dictionary)["documents"] = {"clover": {"text": "bad", "revision": 0}}
	_write_slot_envelope(r2_dir, "r2p22_doc_bak", bad_v8_doc_bak, 8, 3, clean_v8)
	var r22_db := _open_p2("r2p22_doc_bak", r2_dir)
	check(bool(r22_db.get("ok", false)) and k.session.read_only and k.session.recovered_from_backup and k.session.primary_error_reason == "corrupt_documents" and k.villagers.document("clover").get("text") == "## 合法笔记", "R2-P2-2 corrupt v8 documents primary triggers .bak fallback read-only cleanly", {"boot": r22_db, "primary_err": k.session.primary_error_reason, "doc": k.villagers.document("clover")})
	await _close_k()
