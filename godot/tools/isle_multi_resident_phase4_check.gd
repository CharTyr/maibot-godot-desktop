extends "res://tools/isle_household_check.gd"
## Phase 4A regression gate for docs/archive/multi-resident-plan.md ("4. 多栋住宅、合住和共同出资").
##
## Proves:
##   1. Multi-home creation (`build_new_home_op`) & full isolation:
##      - Designer permission gate, disk-fault rollback (zero leak), zero startup supply re-grant
##      - Both `home_clover` and `home_000001` have `"main"` rooms; upgrading, repainting, renovating `home_000001`
##        never mutates `home_clover` (`stage`, `rooms`, `roof_color`, `tile_map`, `onboarding.player_tent_cell`) and vice versa
##      - Distinct non-overlapping personal yards & world prop rendering, plus v9 save/close/reopen roundtrip
##   2. 0-resident empty home preservation across save/close/reopen & re-entry
##   3. Co-living, runtime invites, atomic moving, personal vs. household asset split, stale old-home guard, bed release
##   4. Joint funding (>40 contributions overflowing display log), per-order procurement & partial delivery,
##      post-move exact refunds on revise & cancel, all-or-nothing wallet+ABD precheck, rollback & request_id idempotency
##   5. v9 tamper / fail-closed security gates (unregistered extra placement, shared placement_id,
##      invalid/case-colliding home_id, refundable_bells_by_cid sum mismatch)
##   6. UI Dual-Res gate (`IsleVillagerModal` with multi-homes at 1320x828 & 540x360: >=12px, 0 truncation, 0 overlap)

const IsleSaveRef = preload("res://scripts/isle/core/isle_save.gd")
const IsleHomesStoreRef = preload("res://scripts/isle/core/isle_homes_store.gd")
const IsleIndoorWorldRef = preload("res://scripts/isle/core/isle_indoor_world.gd")
const IsleResidentBodyRef = preload("res://scripts/isle/core/isle_resident_body.gd")
const IsleHomeRef = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleHouseBlueprintRef = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleHouseRenovationRef = preload("res://scripts/isle/facilities/isle_house_renovation.gd")
const IsleFoodEcologyRef = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleHabitatsRef = preload("res://scripts/isle/activities/isle_habitats.gd")
const IsleAgentSceneRef = preload("res://scripts/isle/agents/isle_agent_scene.gd")
const IsleAgentNavigationRef = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const IsleOnboardingRef = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IslePersonalYardRef = preload("res://scripts/isle/world/isle_personal_yard.gd")
const MakerRef = preload("res://scripts/valley_character_maker.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

var base_dir := ""
var now := 1781488800


func _open_p4(slot_name: String, dir_path: String, extra_args: PackedStringArray = PackedStringArray()) -> Dictionary:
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
		if k.resident_gateway != null and k.resident_gateway.vision != null:
			k.resident_gateway.vision.dispose_all()
		k.shutdown_kernel()
		k.queue_free()
		k = null
	await process_frame
	await process_frame


func _sample_recipe(seed_i: int) -> Dictionary:
	return MakerRef.read_recipe(MakerRef.from_seed(seed_i, true))


func _click(pos: Vector2) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = pos
	return ev


func _write_slot_envelope(dir_path: String, slot_name: String, world_d: Dictionary, ver: int = 9, gen: int = 2) -> void:
	var store := IsleSaveRef.new(dir_path)
	var sdir := ProjectSettings.globalize_path(store.slot_dir(slot_name))
	DirAccess.make_dir_recursive_absolute(sdir)
	var env := IsleSaveRef.build_envelope(world_d, gen, ver)
	var f := FileAccess.open(store.primary_path(slot_name), FileAccess.WRITE)
	f.store_string(JSON.stringify(env))
	f.close()
	var bak_p := store.backup_path(slot_name)
	if FileAccess.file_exists(bak_p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bak_p))


func _setup_active_tri_homestead(slot_name: String, dir_path: String) -> String:
	var boot_r := _open_p4(slot_name, dir_path)
	check(bool(boot_r.get("ok", false)), "boot fresh slot %s" % slot_name, boot_r)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		var cb_r := k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		check(bool(cb_r.get("ok", false)), "place partner cabin on plaza", cb_r)
	var site := k._find_pitch_tent_site_near_player()
	if site.x < 0:
		site = IsleOnboardingRef.find_starter_site(k.tile_map)
	check(site.x >= 0 and k._do_pitch_tent(site), "pitch hero starter tent")
	await physics_frame
	await physics_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	var cr := k.create_resident("阿青", _sample_recipe(404), "classic", "home_clover")
	check(bool(cr.get("ok", false)), "create 3rd resident 阿青", cr)
	return String(cr.get("char_id", ""))


func _find_new_home_site(initial_stage: int = 0, avoid_cells: Array[Vector2i] = []) -> Vector2i:
	var bp0: Dictionary = IsleHouseBlueprintRef.default_blueprint_for_stage(initial_stage, "terracotta")
	var fw := 3 if initial_stage == 0 else int(bp0.get("footprint_w", 3))
	var fh := 3 if initial_stage == 0 else int(bp0.get("footprint_h", 3))
	var hero_cell := k.onboarding.player_tent_cell
	var best := Vector2i(-1, -1)
	var best_d := 999999
	for z in range(6, k.tile_map.HEIGHT - 8):
		for x in range(6, k.tile_map.WIDTH - 8):
			var too_close := false
			for ac in avoid_cells:
				if absi(x - ac.x) + absi(z - ac.y) < 8:
					too_close = true
					break
			if too_close:
				continue
			var ok_site := false
			if initial_stage == 0:
				ok_site = IsleOnboardingRef.can_pitch_tent_at(k.tile_map, x, z)
			else:
				var chk := IsleHouseBlueprintRef.check_outdoor_footprint_site(
					k.tile_map, x, z, -1, -1, 0, 0, fw, fh, true, bp0, ""
				)
				ok_site = bool(chk.get("ok", false))
			if ok_site:
				var d := absi(x - hero_cell.x) + absi(z - hero_cell.y)
				if d >= 7 and d < best_d:
					best_d = d
					best = Vector2i(x, z)
	return best


func _total_bells(cid: String) -> int:
	var w := k.get_resident_wallet(cid)
	if w == null:
		return -1
	return int(w.pocket_bells) + int(w.abd_bells)


func _count_item_across(pk: IslePockets, hm: IsleHomeRef, iid: String) -> int:
	var n := 0
	if pk != null:
		n += pk.count_item(iid)
	if hm != null:
		for si_v in hm.storage_items:
			var si := si_v as Dictionary
			if String(si.get("id", "")) == iid:
				n += maxi(1, int(si.get("qty", 1)))
		for rk in hm.rooms.keys():
			var rd := hm.rooms[rk] as Dictionary
			for it_v in (rd.get("items", []) as Array):
				if String((it_v as Dictionary).get("id", "")) == iid:
					n += 1
	return n


func _run() -> void:
	base_dir = OS.get_user_data_dir().path_join("p4_multires_%d" % Time.get_ticks_usec())

	var ctx := await _check_1_multi_home_creation_isolation_and_roundtrip()
	await _check_2_zero_resident_empty_home_preservation(ctx)
	await _check_3_coliving_invites_personal_assets_and_guards(ctx)
	await _check_4_joint_funding_over_40_post_move_refund_and_faults(ctx)
	await _check_5_v9_tamper_fail_closed_security(ctx)
	await _check_6_ui_dual_res_gate(ctx)
	await _close_k()

	# Phase 4B: Concurrent multi-room indoor life, 4-tuple occupancy, view switching, off-stage observe/look, & reload
	var p4b_ctx := await _check_7_concurrent_multi_home_indoor_life_and_4tuple_occupancy()
	await _check_8_zero_interruption_and_view_switch_materialization(p4b_ctx)
	await _check_9_offstage_observe_and_look_camera_invariance(p4b_ctx)
	await _check_10_multi_home_sleep_save_reload_roundtrip(p4b_ctx)
	await _close_k()

	# Round 1 Adversarial Regression Suite covering ALL 20 findings (P0-1, P1-1..7, P2-1..9, P3-1..3)
	await _check_11_round1_adversarial_regressions()

	# Round 2 Adversarial Regression Suite covering ALL 13 findings (R2-P0-1..2, R2-P1-1..5, R2-P2-1..4, R2-P3-1..2)
	await _check_12_round2_adversarial_regressions()

	# Round 3 Adversarial Regression Suite covering ALL 8 findings (R3-P0-1..2, R3-P1-1..4, R3-P2-1..2)
	await _check_13_round3_adversarial_regressions()

	# Round 4 Adversarial Regression Suite covering ALL 5 findings (R4-P0-1..2, R4-P1-1, R4-P2-1..2)
	await _check_14_round4_adversarial_regressions()
	await _check_15_round5_adversarial_regressions()

	await _close_k()
	print("[SUMMARY] multi_resident_phase4 passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


# =============================================================================
# 1. Multi-Home Creation, Isolation, Personal Yards & v9 Save/Reload Roundtrip
# =============================================================================
func _check_1_multi_home_creation_isolation_and_roundtrip() -> Dictionary:
	var slot_dir := base_dir.path_join("main")
	var slot_name := "p4_main"
	var cid3 := await _setup_active_tri_homestead(slot_name, slot_dir)

	var site2 := _find_new_home_site(0)
	check(site2.x >= 0, "P4-1 found valid free 3x3 site for 2nd home", site2)

	# 1a. Permission gate: when island_designer_unlocked == false, build_new_home_op must reject!
	var prev_designer_unlocked := k.island_eval.island_designer_unlocked
	k.island_eval.island_designer_unlocked = false
	var r_locked := k.build_new_home_op(site2, 0, "", "溪边小屋")
	check(not bool(r_locked.get("ok", false)) and String(r_locked.get("reason", "")) == "designer_not_unlocked", "P4-1 build_new_home_op enforces island_designer_unlocked", r_locked)
	k.island_eval.island_designer_unlocked = prev_designer_unlocked

	# Ensure designer unlocked for Phase 4A multi-home building
	if not k.island_eval.island_designer_unlocked:
		k.session.commit_op("system", "p4_unlock_designer", func() -> Dictionary:
			k.island_eval.island_designer_unlocked = true
			k.onboarding.unlock_app("designer")
			return {"ok": true}
		)

	# 1b. Invalid display_name rejected cleanly
	var r_bad_nm := k.build_new_home_op(site2, 0, "", "非法\n屋名")
	check(not bool(r_bad_nm.get("ok", false)) and String(r_bad_nm.get("reason", "")) == "invalid_display_name", "P4-1 build_new_home_op rejects control chars in display_name", r_bad_nm)

	# 1c. Disk-fault rollback BEFORE rename -> zero tile_map / homes / journal leak!
	var pl_count_before := k.tile_map.placements.size()
	var homes_before := k.list_player_home_ids().duplicate()
	var life_before := k.villagers.life.to_dict()
	k.save_store._test_fail_before_rename = true
	var r_fault := k.build_new_home_op(site2, 0, "", "回滚小屋")
	k.save_store._test_fail_before_rename = false
	check(not bool(r_fault.get("ok", false)) and String(r_fault.get("status", "")) == "rolled_back", "P4-1 disk-faulted build_new_home_op rolls back cleanly", r_fault)
	check(k.tile_map.placements.size() == pl_count_before and k.list_player_home_ids() == homes_before, "P4-1 rollback leaks ZERO placement or home registry entry", [k.tile_map.placements.size(), k.list_player_home_ids()])
	check(k.villagers.life.to_dict() == life_before, "P4-1 rollback leaks ZERO journal entry")

	# 1d. Genuine build_new_home_op -> NO startup supplies re-granted!
	var cot_before := _count_item_across(k.pockets, k.home, "camp_cot")
	var lan_before := _count_item_across(k.pockets, k.home, "camp_lantern")
	var kit_before := _count_item_across(k.pockets, k.home, "camp_tent_kit")
	var r_build := k.build_new_home_op(site2, 0, "", "溪边小屋")
	check(bool(r_build.get("ok", false)), "P4-1 build_new_home_op builds 2nd home cleanly", r_build)
	var hid2 := String(r_build.get("home_id", ""))
	var pid2 := String(r_build.get("placement_id", ""))
	check(hid2.begins_with("home_") and hid2 != "home_clover" and pid2 == "player_" + hid2, "P4-1 allocated stable home_* & player_home_*", [hid2, pid2])
	check(k.list_player_home_ids() == ["home_clover", hid2], "P4-1 list_player_home_ids contains both homes", k.list_player_home_ids())
	var h1 := k.get_home_by_id("home_clover")
	var h2 := k.get_home_by_id(hid2)
	check(h1 != null and h2 != null and h1 != h2, "P4-1 home_clover and home_000001 have distinct IsleHome instances")
	check(h1.bound_home_id == "home_clover" and h2.bound_home_id == hid2 and h2.bound_placement_id == pid2, "P4-1 runtime bound_home_id & bound_placement_id bound accurately")
	check(h1.rooms.has("main") and h2.rooms.has("main"), "P4-1 BOTH home_clover and home_000001 have independent 'main' rooms")
	check(
		_count_item_across(k.pockets, h1, "camp_cot") == cot_before
		and _count_item_across(k.pockets, h1, "camp_lantern") == lan_before
		and _count_item_across(k.pockets, h1, "camp_tent_kit") == kit_before
		and _count_item_across(null, h2, "camp_cot") == 0
		and _count_item_across(null, h2, "camp_lantern") == 0
		and _count_item_across(null, h2, "camp_tent_kit") == 0,
		"P4-1 building new home NEVER re-grants startup supplies (camp_cot/camp_lantern/camp_tent_kit)"
	)

	# 1e. Isolation proof: upgrade, repaint, furnish, store, and renovate home_000001 -> home_clover 100% UNTOUCHED!
	var h1_stage_0 := h1.stage
	var h1_roof_0 := h1.roof_color
	var h1_rooms_0 := JSON.stringify(h1.rooms)
	var h1_pl_0 := JSON.stringify(k.tile_map.placements.get(h1.bound_placement_id, {}))
	var ob_cell_0 := k.onboarding.player_tent_cell

	var mut2 := k.session.commit_op("player", "p4_mutate_home2", func() -> Dictionary:
		# Upgrade home_000001 tent -> stage 1 house
		var up_req := h2.request_house_upgrade(k.onboarding, false, k.tile_map, k.nook_miles)
		if not bool(up_req.get("ok", false)):
			return up_req
		var up_done := h2.complete_pending_upgrade(k.tile_map, k.nook_miles, k.db)
		if not bool(up_done.get("ok", false)):
			return up_done
		# Repaint home_000001 roof -> berry_red
		var rp_r := h2.apply_interior_op({"kind": "set_roof_color", "roof_color": "berry_red"}, k.pockets, k.db, Vector2i(99999, 99999), k.tile_map, k.nook_miles)
		if not bool(rp_r.get("ok", false)):
			return rp_r
		# Place furniture in home_000001's "main" room & store item in storage & fridge
		var rd2 := (h2.rooms["main"] as Dictionary).duplicate(true)
		var its2: Array = (rd2.get("items", []) as Array).duplicate(true)
		its2.append({"uid": "h2_tbl_1", "id": "furn_wooden_table", "x2": 2, "z2": 2, "rot": 0, "variant": "", "meta": {}})
		rd2["items"] = its2
		h2.rooms["main"] = rd2
		h2._append_or_merge_storage("wood_normal", 5, 0, "", {}, k.db)
		h2.fridge_items.append({"id": "pear", "qty": 3, "durability": 0, "variant": "", "meta": {}})
		return {"ok": true}
	)
	check(bool(mut2.get("ok", false)), "P4-1 upgraded, repainted, furnished & stored in home_000001", mut2)
	check(h2.stage == 1 and h2.roof_color == "berry_red", "P4-1 home_000001 updated to stage 1 / berry_red", [h2.stage, h2.roof_color])
	check(String((k.tile_map.placements[pid2] as Dictionary).get("kind", "")) == "player_house" and String((k.tile_map.placements[pid2] as Dictionary).get("roof_color", "")) == "berry_red", "P4-1 tile_map placement for home_000001 updated accurately")
	check(
		h1.stage == h1_stage_0
		and h1.roof_color == h1_roof_0
		and JSON.stringify(h1.rooms) == h1_rooms_0
		and JSON.stringify(k.tile_map.placements.get(h1.bound_placement_id, {})) == h1_pl_0
		and k.onboarding.player_tent_cell == ob_cell_0,
		"P4-1 mutating home_000001 left home_clover (stage/roof/rooms/placement/onboarding_cell) 100% UNTOUCHED"
	)

	# Full structural renovation cycle on home_000001 (add back room + slate_blue roof) & kernel-wide delivery!
	var bp_h2 := h2.get_effective_blueprint()
	(bp_h2["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
	bp_h2["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_h2["rooms"] as Dictionary).keys())
	(bp_h2["exterior"] as Dictionary)["roof_color"] = "slate_blue"
	var cr_proj2 := k.renovation_create_project_op("二屋扩建换青瓦", bp_h2, Vector2i(-999, -999), null, hid2)
	check(bool(cr_proj2.get("ok", false)), "P4-1 created structural renovation project on home_000001", cr_proj2)
	var req_h2_mats: Dictionary = h2.renovation.active_project.get("required_materials", {}) as Dictionary
	var fee_h2 := int(h2.renovation.active_project.get("fee_bells", 0))
	k.session.commit_op("system", "p4_fund_clover_h2", func() -> Dictionary:
		k.wallet.credit_bells(maxi(50000, fee_h2 + 20000))
		for mk in req_h2_mats.keys():
			var need_q := int(req_h2_mats[mk])
			if need_q > 0:
				k.pockets.add_item(String(mk), need_q)
		return {"ok": true}
	)
	for mk in req_h2_mats.keys():
		var need_q := int(req_h2_mats[mk])
		if need_q > 0:
			k.renovation_deposit_materials_op(String(mk), need_q, hid2, "clover")
	var qh2 := String(h2.renovation.active_project.get("quote_hash", ""))
	var st_c2 := k.renovation_start_construction_op(qh2, false, hid2, "clover")
	check(bool(st_c2.get("ok", false)) and h2.renovation.is_under_construction(), "P4-1 started construction on home_000001", st_c2)
	check(not h1.renovation.has_active_project(), "P4-1 home_clover has ZERO renovation project while home_000001 builds")
	var ready_utc2 := int(h2.renovation.active_project.get("finish_utc", 0))
	var jump2 := maxi(60, ready_utc2 - k.clock.get_effective_utc_sec() + 60)
	k.clock.advance_simulated_seconds(jump2)
	var deliv2 := k.check_and_deliver_house_renovation()
	check(bool(deliv2.get("delivered", false)) and String(deliv2.get("home_id", "")) == hid2, "P4-1 kernel check_and_deliver_house_renovation delivered home_000001 independently", deliv2)
	check(h2.roof_color == "slate_blue" and h2.rooms.has("back") and String((k.tile_map.placements[pid2] as Dictionary).get("roof_color", "")) == "slate_blue", "P4-1 home_000001 delivered slate_blue roof & back room cleanly")
	check(
		h1.stage == h1_stage_0
		and h1.roof_color == h1_roof_0
		and JSON.stringify(h1.rooms) == h1_rooms_0
		and JSON.stringify(k.tile_map.placements.get(h1.bound_placement_id, {})) == h1_pl_0
		and k.onboarding.player_tent_cell == ob_cell_0,
		"P4-1 renovating & delivering home_000001 left home_clover 100% UNTOUCHED"
	)

	# Reverse isolation proof: upgrade & repaint home_clover -> home_000001 100% UNTOUCHED!
	var h2_stage_snap := h2.stage
	var h2_roof_snap := h2.roof_color
	var h2_rooms_snap := JSON.stringify(h2.rooms)
	var h2_pl_snap := JSON.stringify(k.tile_map.placements.get(pid2, {}))
	var mut1 := k.session.commit_op("player", "p4_mutate_home1", func() -> Dictionary:
		k.onboarding.relocation_paid = true
		var u1 := h1.request_house_upgrade(k.onboarding, false, k.tile_map, k.nook_miles)
		if not bool(u1.get("ok", false)):
			return u1
		var d1 := h1.complete_pending_upgrade(k.tile_map, k.nook_miles, k.db)
		if not bool(d1.get("ok", false)):
			return d1
		return h1.apply_interior_op({"kind": "set_roof_color", "roof_color": "moss_green"}, k.pockets, k.db, Vector2i(99999, 99999), k.tile_map, k.nook_miles)
	)
	check(bool(mut1.get("ok", false)) and h1.stage == 1 and h1.roof_color == "moss_green", "P4-1 upgraded & repainted home_clover to stage 1 / moss_green", mut1)
	check(
		h2.stage == h2_stage_snap
		and h2.roof_color == h2_roof_snap
		and JSON.stringify(h2.rooms) == h2_rooms_snap
		and JSON.stringify(k.tile_map.placements.get(pid2, {})) == h2_pl_snap,
		"P4-1 mutating home_clover left home_000001 100% UNTOUCHED"
	)

	# Personal yards & world props check
	var yards := IslePersonalYardRef.derive(k.tile_map, k.homes)
	check(yards.has("hero") and yards.has("partner") and yards.has(hid2), "P4-1 IslePersonalYard.derive produces hero, partner, and home_000001 yards", yards.keys())
	var y_seen := {}
	var y_overlap := false
	for yk in yards.keys():
		var yd := yards[yk] as Dictionary
		for ck in (yd.get("cells", {}) as Dictionary).keys():
			if y_seen.has(ck):
				y_overlap = true
			y_seen[ck] = yk
	check(not y_overlap, "P4-1 multi-home personal yards resolve overlaps with ZERO shared cells")
	k.world_props.rebuild_landmarks(k.onboarding, k.town_hall, k.villagers)
	check(k.world_props.get_child_count() > 0, "P4-1 world_props renders multiple distinct player houses cleanly")

	# v9 save / close / reopen roundtrip
	await _close_k()
	var re1 := _open_p4(slot_name, slot_dir)
	check(bool(re1.get("ok", false)) and not k.session.read_only, "P4-1 v9 multi-home save reopens cleanly (not read-only)", re1)
	var h1_re := k.get_home_by_id("home_clover")
	var h2_re := k.get_home_by_id(hid2)
	check(k.list_player_home_ids() == ["home_clover", hid2], "P4-1 player_home_ids preserved across reload", k.list_player_home_ids())
	check(h1_re.stage == 1 and h1_re.roof_color == "moss_green" and h2_re.stage == 1 and h2_re.roof_color == "slate_blue", "P4-1 both homes' distinct stage & roof_color persisted across reload")
	check(k.get_home_display_name(hid2) == "溪边小屋", "P4-1 custom display_name survived v9 reload", k.get_home_display_name(hid2))
	check(h2_re.bound_home_id == hid2 and h2_re.bound_placement_id == pid2, "P4-1 runtime placement bindings restored accurately on reload")
	check(not (h2_re.rooms["main"]["items"] as Array).is_empty() and h2_re.storage_items.size() == 1 and h2_re.fridge_items.size() == 1, "P4-1 home_000001 furniture, storage & fridge persisted across reload")

	return {"slot_dir": slot_dir, "slot_name": slot_name, "cid3": cid3, "hid2": hid2, "pid2": pid2}


# =============================================================================
# 2. 0-Resident Empty Home Preservation Across Save/Reload & Re-Entry
# =============================================================================
func _check_2_zero_resident_empty_home_preservation(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var hid2 := String(ctx["hid2"])
	var pid2 := String(ctx["pid2"])
	var slot_dir := String(ctx["slot_dir"])
	var slot_name := String(ctx["slot_name"])

	# Move cid3 into home_000001, then move cid3 back out so home_000001 has 0 residents!
	var mv_in := k.housing.move_resident_home(k, "clover", cid3, hid2, true)
	check(bool(mv_in.get("ok", false)) and k.get_home_residents(hid2) == [cid3], "P4-2 moved cid3 into home_000001", mv_in)
	var h2 := k.get_home_by_id(hid2)
	var furn_snap := JSON.stringify(h2.rooms)
	var stor_snap := JSON.stringify(h2.storage_items)
	var frid_snap := JSON.stringify(h2.fridge_items)

	var mv_out := k.housing.move_resident_home(k, "clover", cid3, "home_clover", true)
	check(bool(mv_out.get("ok", false)) and k.get_home_residents(hid2).is_empty(), "P4-2 moved last resident out -> home_000001 has 0 residents", mv_out)
	check(k.tile_map.placements.has(pid2), "P4-2 0-resident home keeps outdoor tile_map placement")
	check(JSON.stringify(h2.rooms) == furn_snap and JSON.stringify(h2.storage_items) == stor_snap and JSON.stringify(h2.fridge_items) == frid_snap, "P4-2 0-resident home preserves ALL furniture, storage & fridge")

	# Close & reopen with 0 residents in home_000001!
	await _close_k()
	var re2 := _open_p4(slot_name, slot_dir)
	check(bool(re2.get("ok", false)) and not k.session.read_only, "P4-2 0-resident empty home save reopens cleanly", re2)
	var h2_re := k.get_home_by_id(hid2)
	check(k.get_home_residents(hid2).is_empty() and k.tile_map.placements.has(pid2), "P4-2 empty home still has 0 residents & valid placement after reload")
	check(JSON.stringify(h2_re.rooms) == furn_snap and JSON.stringify(h2_re.storage_items) == stor_snap and JSON.stringify(h2_re.fridge_items) == frid_snap, "P4-2 empty home furniture, storage & fridge survived reload 100% intact")

	# Move cid3 back in -> everything still there!
	var mv_back := k.housing.move_resident_home(k, "clover", cid3, hid2, true)
	check(bool(mv_back.get("ok", false)) and k.get_home_residents(hid2) == [cid3], "P4-2 moved cid3 back into previously empty home cleanly", mv_back)
	check(JSON.stringify(h2_re.rooms) == furn_snap and JSON.stringify(h2_re.storage_items) == stor_snap and JSON.stringify(h2_re.fridge_items) == frid_snap, "P4-2 re-entered home retains 100% of furniture, storage & fridge")
	# Move cid3 back to home_clover for Check 3
	k.housing.move_resident_home(k, "clover", cid3, "home_clover", true)


# =============================================================================
# 3. Co-living, Invites, Personal vs. Household Asset Split & Stale-Home Guard
# =============================================================================
func _check_3_coliving_invites_personal_assets_and_guards(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var hid2 := String(ctx["hid2"])
	var gw := k.resident_gateway
	var ag_a := login("clover", 1101)
	var ag_b := login("starter_uchi", 1102)
	var ag_c := login(cid3, 1103)

	# Move B (starter_uchi) into home_000001 via gateway move_home!
	var mv_b := submit(ag_b, "move_home", {"home_id": hid2}, "p4_b_move_h2")
	check(bool(mv_b.get("ok", false)) and k.get_resident_home_id("starter_uchi") == hid2, "P4-3 B moves into home_000001 via gateway move_home", mv_b)

	# B invites C to home_000001
	var inv_r := submit(ag_b, "home_invite", {"target": cid3, "home_id": hid2}, "p4_b_inv_c")
	check(bool(inv_r.get("ok", false)) and not String(inv_r.get("invite_id", "")).is_empty(), "P4-3 B invites C to home_000001", inv_r)
	var inv_id := String(inv_r.get("invite_id", ""))

	# Privacy check: A (third party) CANNOT see B<->C invite in observe; B and C BOTH see it!
	var obs_a: Dictionary = gw._execute_method(ag_a, "self.observe", {}) as Dictionary
	var obs_b: Dictionary = gw._execute_method(ag_b, "self.observe", {}) as Dictionary
	var obs_c: Dictionary = gw._execute_method(ag_c, "self.observe", {}) as Dictionary
	var a_invs: Array = ((obs_a.get("isle", {}) as Dictionary).get("homes", {}) as Dictionary).get("pending_home_invites", []) as Array
	var b_invs: Array = ((obs_b.get("isle", {}) as Dictionary).get("homes", {}) as Dictionary).get("pending_home_invites", []) as Array
	var c_invs: Array = ((obs_c.get("isle", {}) as Dictionary).get("homes", {}) as Dictionary).get("pending_home_invites", []) as Array
	check(a_invs.is_empty(), "P4-3 third party Clover sees ZERO B<->C home invites (privacy isolated)", a_invs)
	check(b_invs.size() == 1 and c_invs.size() == 1 and String((c_invs[0] as Dictionary).get("invite_id", "")) == inv_id, "P4-3 inviter B & target C both see pending invite in observe")

	# Strict authorization: Clover CANNOT answer invite on C's behalf!
	var unauth := submit(ag_a, "home_respond", {"invite_id": inv_id, "accept": true}, "p4_a_spoof_resp")
	check(not bool(unauth.get("ok", true)) and String(unauth.get("reason", "")) == "unauthorized_actor", "P4-3 third party Clover rejected with unauthorized_actor when answering C's invite", unauth)
	check(k.housing.list_invites_for(cid3).size() == 1, "P4-3 invite preserved after unauthorized response attempt")

	# Seed 3 personal items for C in home_clover (room, storage, fridge) + household items (no owner meta)
	var h1 := k.get_home_by_id("home_clover")
	var h2 := k.get_home_by_id(hid2)
	var pk_c := k.get_resident_pockets(cid3)
	var h2_stor_backup: Array[Dictionary] = []
	var pk_c_backup: Dictionary = {}
	k.session.commit_op("system", "p4_seed_personal_and_full_dest", func() -> Dictionary:
		# Household items in home_clover (MUST stay behind!)
		var rd1 := (h1.rooms["main"] as Dictionary).duplicate(true)
		var its1: Array = (rd1.get("items", []) as Array).duplicate(true)
		its1.append({"uid": "hh_shared_1", "id": "furn_wooden_table", "x2": -2, "z2": -2, "rot": 0, "variant": "", "meta": {}})
		# Personal placed item owned by C
		its1.append({"uid": "c_pers_chair", "id": "furn_wooden_chair", "x2": 2, "z2": 0, "rot": 0, "variant": "birch", "meta": {"personal_owner": cid3, "tag": "c_chair"}})
		rd1["items"] = its1
		h1.rooms["main"] = rd1
		# Household public storage & fridge
		h1._append_or_merge_storage("stone", 4, 0, "", {}, k.db)
		h1.fridge_items.append({"id": "fruit_apple", "qty": 2, "durability": 0, "variant": "", "meta": {}})
		# Personal storage & fridge items owned by C
		h1.storage_items.append({"id": "furn_wooden_table", "qty": 1, "durability": 9, "variant": "", "meta": {"owner_cid": cid3, "tag": "c_table"}})
		h1.fridge_items.append({"id": "fruit_pear", "qty": 2, "durability": 0, "variant": "", "meta": {"gift_to": cid3, "tag": "c_pear"}})
		# Backup & COMPLETELY FILL destination storage (h2) AND C's pockets so transfer MUST reject!
		h2_stor_backup = h2.storage_items.duplicate(true)
		pk_c_backup = pk_c.to_dict()
		var cap2 := h2.get_storage_capacity()
		while h2.storage_items.size() < cap2:
			h2.storage_items.append({"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {"fill_idx": h2.storage_items.size()}})
		for si in range(pk_c.capacity):
			if pk_c.get_slot(si).is_empty():
				pk_c.slots[si] = {"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {"fill_p": si}}
		return {"ok": true}
	)

	# Attempt accept with ZERO destination space -> MUST reject personal_items_need_space with ZERO mutations!
	var h1_rooms_before_fail := JSON.stringify(h1.rooms)
	var h1_stor_before_fail := JSON.stringify(h1.storage_items)
	var h1_frid_before_fail := JSON.stringify(h1.fridge_items)
	var no_space := submit(ag_c, "home_respond", {"invite_id": inv_id, "accept": true}, "p4_c_accept_full")
	check(
		not bool(no_space.get("ok", true))
		and String(no_space.get("reason", "")) == "personal_items_need_space"
		and int(no_space.get("count", 0)) == 3,
		"P4-3 move aborts with personal_items_need_space when destination has no room",
		no_space
	)
	check(
		k.get_resident_home_id(cid3) == "home_clover"
		and JSON.stringify(h1.rooms) == h1_rooms_before_fail
		and JSON.stringify(h1.storage_items) == h1_stor_before_fail
		and JSON.stringify(h1.fridge_items) == h1_frid_before_fail
		and k.housing.list_invites_for(cid3).size() == 1,
		"P4-3 rejected move leaves ZERO mutations, ZERO item loss & keeps invite alive"
	)

	# Restore h2 storage & C's pockets so destination has ample room!
	k.session.commit_op("system", "p4_free_dest_space", func() -> Dictionary:
		h2.storage_items.assign(h2_stor_backup.duplicate(true))
		pk_c.from_dict(pk_c_backup)
		return {"ok": true}
	)

	# Fault-injected rollback on home_respond (with personal items!) -> 100% rolled back!
	k.save_store._test_fail_before_rename = true
	var mv_fault := submit(ag_c, "home_respond", {"invite_id": inv_id, "accept": true}, "p4_c_accept_fault")
	k.save_store._test_fail_before_rename = false
	check(
		not bool(mv_fault.get("ok", true))
		and k.get_resident_home_id(cid3) == "home_clover"
		and JSON.stringify(h1.rooms) == h1_rooms_before_fail
		and JSON.stringify(h1.storage_items) == h1_stor_before_fail
		and JSON.stringify(h1.fridge_items) == h1_frid_before_fail
		and k.housing.list_invites_for(cid3).size() == 1,
		"P4-3 disk-faulted home_respond rolls back home_id, personal items & invite cleanly",
		mv_fault
	)

	# Genuine accept -> atomic co-living & personal vs. household asset split!
	var acc_ok := submit(ag_c, "home_respond", {"invite_id": inv_id, "accept": true}, "p4_c_accept_ok")
	check(bool(acc_ok.get("ok", false)) and bool(acc_ok.get("accepted", false)) and int(acc_ok.get("moved_personal_items", 0)) == 3, "P4-3 C accepts invite and atomically moves 3 personal items", acc_ok)
	var occ2 := k.get_home_residents(hid2)
	check(occ2.has("starter_uchi") and occ2.has(cid3), "P4-3 B & C now co-live in home_000001", occ2)
	check(k.housing.list_invites_for(cid3).is_empty(), "P4-3 invite cleared after successful move")

	# Duplicate request_id replay & conflict check on home_respond / move_home!
	var acc_replay := submit(ag_c, "home_respond", {"invite_id": inv_id, "accept": true}, "p4_c_accept_ok")
	check(bool(acc_replay.get("ok", false)) and bool(acc_replay.get("replayed", false)), "P4-3 duplicate request_id on home_respond replays idempotently", acc_replay)
	var acc_conflict := submit(ag_c, "home_respond", {"invite_id": inv_id, "accept": false}, "p4_c_accept_ok")
	check(not bool(acc_conflict.get("ok", true)) and String(acc_conflict.get("reason", "")) == "request_id_conflict", "P4-3 mismatched payload on same request_id returns request_id_conflict", acc_conflict)

	# Verify exact personal item fidelity in h2 storage & household preservation in h1!
	var found_chair := false
	var found_table := false
	var found_pear := false
	for st2_v in h2.storage_items:
		var st2 := st2_v as Dictionary
		var md2: Dictionary = st2.get("meta", {}) as Dictionary if st2.get("meta") is Dictionary else {}
		if String(md2.get("tag", "")) == "c_chair" and String(st2.get("variant", "")) == "birch" and String(md2.get("personal_owner", "")) == cid3:
			found_chair = true
		elif String(md2.get("tag", "")) == "c_table" and int(st2.get("durability", 0)) == 9 and String(md2.get("owner_cid", "")) == cid3:
			found_table = true
		elif String(md2.get("tag", "")) == "c_pear" and int(st2.get("qty", 0)) == 2 and String(md2.get("gift_to", "")) == cid3:
			found_pear = true
	check(found_chair and found_table and found_pear, "P4-3 ALL 3 personal items arrived in h2 storage preserving variant, durability & meta", [found_chair, found_table, found_pear])

	# Verify personal items removed from h1 while household furniture/storage/fridge stayed!
	var h1_has_hh_furn := false
	var h1_has_c_pers := false
	for it1_v in (h1.rooms["main"]["items"] as Array):
		var it1 := it1_v as Dictionary
		if String(it1.get("uid", "")) == "hh_shared_1":
			h1_has_hh_furn = true
		if String(it1.get("uid", "")) == "c_pers_chair":
			h1_has_c_pers = true
	var h1_has_hh_stone := false
	var h1_has_c_stor := false
	for st1_v in h1.storage_items:
		var st1 := st1_v as Dictionary
		if String(st1.get("id", "")) == "stone" and int(st1.get("qty", 0)) >= 4:
			h1_has_hh_stone = true
		if String((st1.get("meta", {}) as Dictionary).get("tag", "")) == "c_table":
			h1_has_c_stor = true
	var h1_has_hh_apple := false
	var h1_has_c_frid := false
	for fr1_v in h1.fridge_items:
		var fr1 := fr1_v as Dictionary
		if String(fr1.get("id", "")) == "fruit_apple" and int(fr1.get("qty", 0)) >= 2:
			h1_has_hh_apple = true
		if String((fr1.get("meta", {}) as Dictionary).get("tag", "")) == "c_pear":
			h1_has_c_frid = true
	check(h1_has_hh_furn and h1_has_hh_stone and h1_has_hh_apple, "P4-3 household furniture, public storage & fridge STAYED in old home_clover")
	check(not h1_has_c_pers and not h1_has_c_stor and not h1_has_c_frid, "P4-3 ALL 3 personal items removed cleanly from old home_clover")

	# Stale old-home action guard: C can NO LONGER store/decorate in home_clover, CAN store in home_000001!
	k.session.commit_op("system", "p4_seed_c_stone", func() -> Dictionary:
		pk_c.add_item("stone", 2)
		return {"ok": true}
	)
	var stone_slot := -1
	for si in range(pk_c.capacity):
		if String(pk_c.get_slot(si).get("id", "")) == "stone":
			stone_slot = si
			break
	check(stone_slot >= 0, "P4-3 seeded stone in C's pockets for stale-home guard test")
	var stale_store := submit(ag_c, "store_item", {"mode": "deposit", "slot": stone_slot, "qty": 1, "home_id": "home_clover"}, "p4_c_stale_store")
	check(not bool(stale_store.get("ok", true)) and String(stale_store.get("reason", "")) == "not_home_resident", "P4-3 stale old-home store_item rejected with not_home_resident", stale_store)
	var stale_dec := submit(ag_b, "decorate", {"room": "main", "kind": "stow", "home_id": "home_clover"}, "p4_b_stale_dec")
	check(not bool(stale_dec.get("ok", true)) and String(stale_dec.get("reason", "")) == "not_home_resident", "P4-3 stale old-home decorate rejected with not_home_resident", stale_dec)
	var outdoor_store := submit(ag_c, "store_item", {"mode": "deposit", "slot": stone_slot, "qty": 1, "home_id": hid2}, "p4_c_outdoor_store")
	check(not bool(outdoor_store.get("ok", true)) and String(outdoor_store.get("reason", "")) == "must_be_at_home", "P4-3 / P3-1 C outdoors rejected from store_item with must_be_at_home", outdoor_store)
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	var ent_c_st := submit(ag_c, "enter_home", {"home_id": hid2, "room_id": "main"}, "p4_c_enter_store")
	check(bool(ent_c_st.get("ok", false)), "P4-3 C enters new home home_000001 to access storage", ent_c_st)
	var valid_store := submit(ag_c, "store_item", {"mode": "deposit", "slot": stone_slot, "qty": 1, "home_id": hid2}, "p4_c_valid_store")
	check(bool(valid_store.get("ok", false)), "P4-3 C stores item cleanly in new home home_000001", valid_store)
	submit(ag_c, "leave_home", {}, "p4_c_leave_store")

	# Old bed occupancy release when moving out!
	var bd_c := k.get_resident_body(cid3)
	var sl_r := k.session.commit_op("system", "p4_sleep_c_in_h2", func() -> Dictionary:
		return bd_c.change_rest(k, "sleep", true, {"room": "main", "uid": "h2_bed_1", "slot": 0}, cid3)
	)
	check(bool(sl_r.get("ok", false)) and bd_c.mode == "sleep" and bd_c.home_rest, "P4-3 seeded valid sleeping state in old bed", sl_r)
	var mv_wake := k.housing.move_resident_home(k, "clover", cid3, "home_clover", true)
	check(bool(mv_wake.get("ok", false)) and bool(mv_wake.get("woke_old_bed", false)), "P4-3 moving sleeping resident succeeds & flags woke_old_bed", mv_wake)
	check(bd_c.mode == "awake" and not bd_c.home_rest and bd_c.bed.is_empty(), "P4-3 old bed occupancy & sleep state released cleanly on move")

	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())


# =============================================================================
# 4. Joint Funding (>40 Deposits) + Post-Move Refund + Procurement + Faults
# =============================================================================
func _check_4_joint_funding_over_40_post_move_refund_and_faults(ctx: Dictionary) -> void:
	var hid2 := String(ctx["hid2"])
	var gw := k.resident_gateway
	var ag_a := login("clover", 1201)
	var ag_b := login("starter_uchi", 1202)

	# Move B into home_clover first so B & A are co-funding home_clover (then we'll move B OUT before revise/cancel!)
	k.housing.move_resident_home(k, "clover", "starter_uchi", "home_clover", true)

	# Fund A and B wallets generously
	k.session.commit_op("system", "p4_fund_joint_wallets", func() -> Dictionary:
		var wa_init := k.get_resident_wallet("clover")
		var wb_init := k.get_resident_wallet("starter_uchi")
		wa_init.pocket_bells = 0
		wa_init.abd_bells = 250000
		wb_init.pocket_bells = 0
		wb_init.abd_bells = 250000
		return {"ok": true}
	)
	var w_a0 := _total_bells("clover")
	var w_b0 := _total_bells("starter_uchi")

	# Build a large 5x4 2-floor blueprint on home_clover requiring high Bells + materials
	var h1 := k.get_home_by_id("home_clover")
	var big_bp := h1.get_effective_blueprint()
	big_bp["footprint_w"] = 5
	big_bp["footprint_h"] = 4
	big_bp["floors"] = 2
	(big_bp["rooms"] as Dictionary)["upstairs"] = {}
	(big_bp["rooms"] as Dictionary)["back"] = {}
	big_bp["connections"] = IsleHouseBlueprintRef.build_default_connections((big_bp["rooms"] as Dictionary).keys())
	var q_big := k.renovation_quote(big_bp, Vector2i(-999, -999), "home_clover")
	var pref_orig := Vector2i(-999, -999)
	if not bool(q_big.get("ok", false)) and (q_big.get("suggested_origin", []) as Array).size() == 2:
		var sa := q_big["suggested_origin"] as Array
		pref_orig = Vector2i(int(sa[0]), int(sa[1]))
		q_big = k.renovation_quote(big_bp, pref_orig, "home_clover")
	check(bool(q_big.get("ok", false)) and int(q_big.get("fee_bells", 0)) >= 60000, "P4-4 quoted large joint-funded renovation cleanly", q_big)
	var cr_j := k.renovation_create_project_op("合资大改建", big_bp, pref_orig, null, "home_clover")
	check(bool(cr_j.get("ok", false)) and h1.renovation.is_preparing(), "P4-4 created preparing project on home_clover", cr_j)

	# 4a. >40 separate deposits: 25 x 1000 G from A (= 25,000 G) + 25 x 1200 G from B (= 30,000 G) = 50 deposits (55,000 G)!
	var dep_ok_all := true
	for i in range(25):
		var ra := submit(ag_a, "renovation", {"op": "deposit_funds", "home_id": "home_clover", "amount": 1000}, "p4_dep_a_%d" % i)
		var rb := submit(ag_b, "renovation", {"op": "deposit_funds", "home_id": "home_clover", "amount": 1200}, "p4_dep_b_%d" % i)
		if not bool(ra.get("ok", false)) or not bool(rb.get("ok", false)):
			dep_ok_all = false
			break
	check(dep_ok_all, "P4-4 all 50 separate deposits (25 from A + 25 from B) succeeded via gateway")
	var ap := h1.renovation.active_project
	var contribs: Array = ap.get("contributions", []) as Array
	var ref_map: Dictionary = ap.get("refundable_bells_by_cid", {}) as Dictionary
	check(contribs.size() == 40, "P4-4 display contributions log capped at 40 entries (evicted earliest 10!)", contribs.size())
	check(int(ap.get("reserve_bells", 0)) == 55000 and int(ref_map.get("clover", 0)) == 25000 and int(ref_map.get("starter_uchi", 0)) == 30000, "P4-4 authoritative refundable_bells_by_cid tracks exact 25000/30000 beyond 40-entry log!", ref_map)

	# 4b. Write-failure rollback & duplicate request_id idempotency on deposit_funds!
	var a_bells_pre_f := _total_bells("clover")
	k.save_store._test_fail_before_rename = true
	var df_fault := submit(ag_a, "renovation", {"op": "deposit_funds", "home_id": "home_clover", "amount": 500}, "p4_dep_fault")
	k.save_store._test_fail_before_rename = false
	check(
		not bool(df_fault.get("ok", true))
		and _total_bells("clover") == a_bells_pre_f
		and int(h1.renovation.active_project.get("reserve_bells", 0)) == 55000
		and int((h1.renovation.active_project.get("refundable_bells_by_cid", {}) as Dictionary).get("clover", 0)) == 25000,
		"P4-4 disk-faulted deposit_funds rolls back wallet, reserve_bells & refundable_bells_by_cid 100%",
		df_fault
	)
	var df_idem1 := submit(ag_a, "renovation", {"op": "deposit_funds", "home_id": "home_clover", "amount": 100}, "p4_dep_idem_1")
	var df_idem2 := submit(ag_a, "renovation", {"op": "deposit_funds", "home_id": "home_clover", "amount": 100}, "p4_dep_idem_1")
	var df_idem_c := submit(ag_a, "renovation", {"op": "deposit_funds", "home_id": "home_clover", "amount": 200}, "p4_dep_idem_1")
	check(bool(df_idem1.get("ok", false)) and bool(df_idem2.get("ok", false)) and bool(df_idem2.get("replayed", false)), "P4-4 duplicate request_id on deposit_funds replays idempotently", [df_idem1, df_idem2])
	check(not bool(df_idem_c.get("ok", true)) and String(df_idem_c.get("reason", "")) == "request_id_conflict", "P4-4 mismatched payload on same request_id returns request_id_conflict", df_idem_c)
	check(int(h1.renovation.active_project.get("reserve_bells", 0)) == 55100 and int((h1.renovation.active_project.get("refundable_bells_by_cid", {}) as Dictionary).get("clover", 0)) == 25100, "P4-4 idempotent replay deducted 100 G ONLY ONCE (A=25100, B=30000)")

	# 4c. Separate procurement orders from A and B + partial morning boat delivery!
	var req_mats: Dictionary = h1.renovation.active_project.get("required_materials", {}) as Dictionary
	var mat_a := ""
	var mat_b := ""
	for mk in ["wood_hard", "wood_normal", "stone", "clay", "iron_nugget"]:
		if int(req_mats.get(mk, 0)) >= 6:
			if mat_a.is_empty():
				mat_a = mk
			elif mat_b.is_empty():
				mat_b = mk
				break
	check(not mat_a.is_empty() and not mat_b.is_empty(), "P4-4 project requires >=6 of two distinct materials for A & B procurement", [mat_a, mat_b, req_mats])
	var ord_qty_a := mini(10, int(req_mats.get(mat_a, 0)))
	var ord_qty_b := mini(10, int(req_mats.get(mat_b, 0)))
	var pr_a := submit(ag_a, "renovation", {"op": "commission_procurement", "home_id": "home_clover", "item_id": mat_a, "qty": ord_qty_a}, "p4_proc_a")
	var pr_b := submit(ag_b, "renovation", {"op": "commission_procurement", "home_id": "home_clover", "item_id": mat_b, "qty": ord_qty_b}, "p4_proc_b")
	check(bool(pr_a.get("ok", false)) and bool(pr_b.get("ok", false)), "P4-4 A & B commissioned separate procurement orders via gateway", [pr_a, pr_b])
	check(String((pr_a.get("order", {}) as Dictionary).get("payer_cid", "")) == "clover" and String((pr_b.get("order", {}) as Dictionary).get("payer_cid", "")) == "starter_uchi", "P4-4 procurement orders record exact payer_cid")

	# Clear cabin boat bookings & settle 1 morning boat -> partial delivery (<=8 total, leaving undelivered remainder!)
	var next_day := k.clock.high_water_day_key + 1
	k.villagers.cabin.inbound.clear()
	k.villagers.cabin.orders.clear()
	var boat_r := h1.renovation.settle_boat_deliveries(next_day, k.villagers.cabin)
	var deliv_a := 0
	var deliv_b := 0
	for po_v in (h1.renovation.active_project.get("procurement_orders", []) as Array):
		var po := po_v as Dictionary
		if String(po.get("payer_cid", "")) == "clover":
			deliv_a += int(po.get("qty_delivered", 0))
		elif String(po.get("payer_cid", "")) == "starter_uchi":
			deliv_b += int(po.get("qty_delivered", 0))
	check(int(boat_r.get("delivered_total", 0)) > 0 and (deliv_a + deliv_b) < (ord_qty_a + ord_qty_b), "P4-4 morning boat delivered partial batch (%d+%d / %d+%d)" % [deliv_a, deliv_b, ord_qty_a, ord_qty_b], boat_r)
	var price_a := int(IsleHouseBlueprintRef.MATERIAL_UNIT_PRICE_G.get(mat_a, 0))
	var price_b := int(IsleHouseBlueprintRef.MATERIAL_UNIT_PRICE_G.get(mat_b, 0))
	var cost_deliv_a := deliv_a * price_a
	var cost_deliv_b := deliv_b * price_b

	# 4d. MOVE B OUT TO ANOTHER HOUSE BEFORE REVISE & CANCEL!
	var mv_b_out := submit(ag_b, "move_home", {"home_id": hid2}, "p4_b_leave_before_refund")
	check(bool(mv_b_out.get("ok", false)) and k.get_resident_home_id("starter_uchi") == hid2, "P4-4 B moved to home_000001 BEFORE revise & cancel", mv_b_out)

	# 4e. REVISE (price reduction): smaller structural blueprint (add back room only -> fee < 55,100 G, trims excess materials!)
	var small_bp := h1.get_effective_blueprint()
	(small_bp["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
	small_bp["connections"] = IsleHouseBlueprintRef.build_default_connections((small_bp["rooms"] as Dictionary).keys())
	(small_bp["exterior"] as Dictionary)["roof_color"] = "honey_ochre"
	var q_sm := k.renovation_quote(small_bp, Vector2i(-999, -999), "home_clover")
	check(bool(q_sm.get("ok", false)) and int(q_sm.get("fee_bells", 0)) < 55100, "P4-4 smaller structural blueprint fee (%d G) triggers reserve excess refund" % int(q_sm.get("fee_bells", 0)), q_sm)

	# All-or-nothing precheck failure on REVISE: cap B's wallet + ABD -> MUST abort with ZERO mutations!
	var wb := k.get_resident_wallet("starter_uchi")
	var wb_p_bak := wb.pocket_bells
	var wb_a_bak := wb.abd_bells
	var wa_pre_rev_fail := _total_bells("clover")
	var ap_pre_rev_fail := JSON.stringify(h1.renovation.active_project)
	wb.pocket_bells = wb.POCKET_BELLS_CAP
	wb.abd_bells = wb.ABD_CAP
	var rev_blocked := k.renovation_revise_project_op(small_bp, Vector2i(-999, -999), false, "home_clover")
	check(
		not bool(rev_blocked.get("ok", true))
		and String(rev_blocked.get("reason", "")) == "wallet_and_abd_full"
		and String(rev_blocked.get("blocked_cid", "")) == "starter_uchi",
		"P4-4 revise all-or-nothing precheck blocks when B's wallet+ABD full",
		rev_blocked
	)
	check(
		_total_bells("clover") == wa_pre_rev_fail
		and JSON.stringify(h1.renovation.active_project) == ap_pre_rev_fail,
		"P4-4 blocked revise mutates ZERO wallets and ZERO project state"
	)
	wb.pocket_bells = wb_p_bak
	wb.abd_bells = wb_a_bak

	# Genuine REVISE: refunds proportional excess reserve + undelivered procurement to BOTH A and moved-out B!
	var wa_before_rev := _total_bells("clover")
	var wb_before_rev := _total_bells("starter_uchi")
	var rev_ok := k.renovation_revise_project_op(small_bp, Vector2i(-999, -999), false, "home_clover")
	check(bool(rev_ok.get("ok", false)), "P4-4 revise to smaller scope succeeded cleanly", rev_ok)
	var rev_refunds: Dictionary = rev_ok.get("refunds_by_cid", {}) as Dictionary
	var got_rev_a := _total_bells("clover") - wa_before_rev
	var got_rev_b := _total_bells("starter_uchi") - wb_before_rev
	check(got_rev_a == int(rev_refunds.get("clover", 0)) and got_rev_a > 0, "P4-4 A received exact revise refund (%d G)" % got_rev_a, rev_refunds)
	check(got_rev_b == int(rev_refunds.get("starter_uchi", 0)) and got_rev_b > 0, "P4-4 moved-out B received exact revise refund (%d G)" % got_rev_b, rev_refunds)
	check(h1.renovation.validate_state().is_empty(), "P4-4 post-revise refundable_bells_by_cid sum == reserve_bells invariant holds", h1.renovation.validate_state())
	check(int(h1.renovation.owned_building_materials.get(mat_a, 0)) == deliv_a and int(h1.renovation.owned_building_materials.get(mat_b, 0)) == deliv_b, "P4-4 delivered materials preserved in owned_building_materials without double-refund")

	# 4f. CANCEL: first test all-or-nothing precheck failure when B's wallet+ABD full!
	wb_p_bak = wb.pocket_bells
	wb_a_bak = wb.abd_bells
	var wa_pre_c_fail := _total_bells("clover")
	var ap_pre_c_fail := JSON.stringify(h1.renovation.active_project)
	wb.pocket_bells = wb.POCKET_BELLS_CAP
	wb.abd_bells = wb.ABD_CAP
	var canc_blocked := k.renovation_cancel_project_op("home_clover")
	check(
		not bool(canc_blocked.get("ok", true))
		and String(canc_blocked.get("reason", "")) == "wallet_and_abd_full"
		and String(canc_blocked.get("blocked_cid", "")) == "starter_uchi",
		"P4-4 cancel all-or-nothing precheck blocks when B's wallet+ABD full",
		canc_blocked
	)
	check(
		_total_bells("clover") == wa_pre_c_fail
		and JSON.stringify(h1.renovation.active_project) == ap_pre_c_fail
		and h1.renovation.is_preparing(),
		"P4-4 blocked cancel mutates ZERO wallets and preserves active_project"
	)
	wb.pocket_bells = wb_p_bak
	wb.abd_bells = wb_a_bak

	# Genuine CANCEL -> EXACT TO-THE-BELL CONSERVATION FOR BOTH A AND MOVED-OUT B!
	var canc_ok := k.renovation_cancel_project_op("home_clover")
	check(bool(canc_ok.get("ok", false)) and not h1.renovation.has_active_project(), "P4-4 cancel cleared active_project cleanly", canc_ok)
	var w_a_final := _total_bells("clover")
	var w_b_final := _total_bells("starter_uchi")
	check(w_a_final == w_a0 - cost_deliv_a, "P4-4 A exact to-the-Bell conservation after >40 deposits + revise + cancel (zero double-refund!)", [w_a_final, w_a0 - cost_deliv_a, cost_deliv_a])
	check(w_b_final == w_b0 - cost_deliv_b, "P4-4 moved-out B exact to-the-Bell conservation after >40 deposits + post-move revise + cancel!", [w_b_final, w_b0 - cost_deliv_b, cost_deliv_b])

	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())


# =============================================================================
# 5. v9 Tamper / Fail-Closed Security Gates
# =============================================================================
func _check_5_v9_tamper_fail_closed_security(ctx: Dictionary) -> void:
	var hid2 := String(ctx["hid2"])
	var tamper_dir := base_dir.path_join("tamper")

	# Seed a clean active structural project with refundable_bells_by_cid on home_clover so our baseline world_dict exercises it too
	var h1 := k.get_home_by_id("home_clover")
	var t_bp := h1.get_effective_blueprint()
	(t_bp["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
	t_bp["connections"] = IsleHouseBlueprintRef.build_default_connections((t_bp["rooms"] as Dictionary).keys())
	(t_bp["exterior"] as Dictionary)["roof_color"] = "berry_red"
	var cr_t := k.renovation_create_project_op("校验草案", t_bp, Vector2i(-999, -999), null, "home_clover")
	check(bool(cr_t.get("ok", false)), "P4-5 seeded structural project for tamper baseline", cr_t)
	k.renovation_deposit_funds_op(1000, "home_clover", "clover")
	var good_wd := k.session.export_world_dict()
	k.renovation_cancel_project_op("home_clover")

	# Direct store unit checks for invalid & case-colliding home_ids
	check(IsleHomesStoreRef.is_valid_home_id("home_000001") and IsleHomesStoreRef.is_valid_home_id("a-b_9"), "P4-5 is_valid_home_id accepts valid lowercase ids")
	for bad_id in ["", "../evil", "HOME_UPPER", "bad id", "bad/slash", "a".repeat(65)]:
		check(not IsleHomesStoreRef.is_valid_home_id(bad_id), "P4-5 is_valid_home_id rejects '%s'" % bad_id)

	var st_case := IsleHomesStoreRef.new()
	st_case.import_state({
		"order": ["home_clover", "home_000001", "HOME_000001"],
		"by_id": {
			"home_clover": {"kind": "player_home", "placement_id": "p1", "home": IsleHomeRef.new().to_dict()},
			"home_000001": {"kind": "player_home", "placement_id": "p2", "home": IsleHomeRef.new().to_dict()},
			"HOME_000001": {"kind": "player_home", "placement_id": "p3", "home": IsleHomeRef.new().to_dict()},
		},
	})
	var case_err := st_case.validate_state()
	check(not case_err.is_empty(), "P4-5 IsleHomesStore.import_state + validate_state fails closed on invalid/case-colliding home_id", case_err)

	# Close live kernel cleanly before loading tampered v9 slots
	await _close_k()

	# Tamper A: Unregistered extra player_house placement in tile_map -> corrupt_duplicate_player_home_placement
	var wd_a := good_wd.duplicate(true)
	var tm_a: Dictionary = (wd_a["modules"] as Dictionary)["tile_map"] as Dictionary
	var pls_a: Dictionary = (tm_a["placements"] as Dictionary).duplicate(true)
	pls_a["player_rogue_99"] = {"id": "player_rogue_99", "kind": "player_house", "home_id": "home_rogue", "cx": 12, "cz": 12, "w": 3, "h": 3, "blocking": true, "house_stage": 1}
	tm_a["placements"] = pls_a
	_write_slot_envelope(tamper_dir, "tamp_unreg_pl", wd_a)
	var ra := _open_p4("tamp_unreg_pl", tamper_dir)
	var ra_failed: bool = (not bool(ra.get("ok", false))) or (k != null and k.session.read_only)
	check(ra_failed, "P4-5 unregistered duplicate player_house placement fails closed", ra)
	await _close_k()

	# Tamper B: Duplicate placement_id shared by 2 player_homes -> fails closed!
	var wd_b := good_wd.duplicate(true)
	var hm_b: Dictionary = ((wd_b["modules"] as Dictionary)["homes"] as Dictionary)["by_id"] as Dictionary
	var pid_hero := String((hm_b["home_clover"] as Dictionary).get("placement_id", ""))
	(hm_b[hid2] as Dictionary)["placement_id"] = pid_hero
	_write_slot_envelope(tamper_dir, "tamp_shared_pid", wd_b)
	var rb := _open_p4("tamp_shared_pid", tamper_dir)
	var rb_failed: bool = (not bool(rb.get("ok", false))) or (k != null and k.session.read_only)
	check(rb_failed, "P4-5 duplicate placement_id shared by 2 homes fails closed", rb)
	await _close_k()

	# Tamper C: Invalid home_id injected into homes module -> fails closed!
	var wd_c := good_wd.duplicate(true)
	var hm_c_mod: Dictionary = (wd_c["modules"] as Dictionary)["homes"] as Dictionary
	var ord_c: Array = (hm_c_mod["order"] as Array).duplicate(true)
	ord_c.append("../EvilHome")
	hm_c_mod["order"] = ord_c
	(hm_c_mod["by_id"] as Dictionary)["../EvilHome"] = {"kind": "player_home", "placement_id": "", "home": IsleHomeRef.new().to_dict()}
	_write_slot_envelope(tamper_dir, "tamp_bad_hid", wd_c)
	var rc := _open_p4("tamp_bad_hid", tamper_dir)
	var rc_failed: bool = (not bool(rc.get("ok", false))) or (k != null and k.session.read_only)
	check(rc_failed, "P4-5 invalid home_id in v9 save fails closed", rc)
	await _close_k()

	# Tamper D: refundable_bells_by_cid sum != reserve_bells -> fails closed (corrupt_project_refundable_bells_mismatch)!
	var wd_d := good_wd.duplicate(true)
	var h1_d: Dictionary = ((((wd_d["modules"] as Dictionary)["homes"] as Dictionary)["by_id"] as Dictionary)["home_clover"] as Dictionary)["home"] as Dictionary
	var ren_d: Dictionary = h1_d["renovation"] as Dictionary
	var ap_d: Dictionary = ren_d["active_project"] as Dictionary
	ap_d["refundable_bells_by_cid"] = {"clover": 9999} # reserve_bells is 1000!
	# Direct validator check
	var ren_chk := IsleHouseRenovationRef.new()
	ren_chk.from_dict(ren_d, 1, "moss_green")
	var ren_errs := ren_chk.validate_state()
	check(ren_errs.has("corrupt_project_refundable_bells_mismatch"), "P4-5 IsleHouseRenovation.validate_state catches refundable_bells_by_cid mismatch", ren_errs)
	# Also mirror to legacy home module if present
	if (wd_d["modules"] as Dictionary).has("home"):
		((wd_d["modules"] as Dictionary)["home"] as Dictionary)["renovation"] = ren_d.duplicate(true)
	_write_slot_envelope(tamper_dir, "tamp_ref_sum", wd_d)
	var rd_open := _open_p4("tamp_ref_sum", tamper_dir)
	var rd_failed: bool = (not bool(rd_open.get("ok", false))) or (k != null and k.session.read_only)
	check(rd_failed, "P4-5 tampered refundable_bells_by_cid sum != reserve_bells fails closed on reload", rd_open)
	await _close_k()

	# Reopen clean main slot for Check 6 (UI Gate)
	var re_clean := _open_p4(String(ctx["slot_name"]), String(ctx["slot_dir"]))
	check(bool(re_clean.get("ok", false)) and not k.session.read_only, "P4-5 clean main slot reopened for UI gate", re_clean)


# =============================================================================
# 6. UI Dual-Res Gate: IsleVillagerModal with Multiple Homes (1320x828 & 540x360)
# =============================================================================
func _check_6_ui_dual_res_gate(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var hid2 := String(ctx["hid2"])
	var vm = k.ui_root.villager_modal
	vm.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)

	# 6a. Signal wiring checks (+ 建新屋 & 搬家)
	var build_emitted := [false]
	var move_emitted := ["", ""]
	var cb_build := func(_m_cid: String) -> void: build_emitted[0] = true
	var cb_move := func(v_id: String, t_hid: String) -> void:
		move_emitted[0] = v_id
		move_emitted[1] = t_hid
	vm.build_home_requested.connect(cb_build)
	vm.move_home_requested.connect(cb_move)

	vm.open_modal(cid3)
	vm.set_anchors_preset(Control.PRESET_TOP_LEFT)
	vm.position = Vector2.ZERO
	vm.size = Vector2(1320, 828)
	vm._layout_dirty = true
	vm._compute_layout()
	vm.queue_redraw()
	await process_frame
	await process_frame
	check(vm._build_home_rect.has_area() and vm._move_home_rect.has_area(), "P4-6 VillagerModal exposes '+ 建新屋' and '搬家' rects with multiple homes")

	# Clicking '搬家' with 1 alternate player_home for cid3 (home_000001) emits move_home_requested directly!
	vm._gui_input(_click(vm._move_home_rect.get_center()))
	check(move_emitted[0] == cid3 and move_emitted[1] == hid2, "P4-6 clicking '搬家' emits move_home_requested(cid3, home_000001)", move_emitted)
	# Clicking '+ 建新屋' emits build_home_requested!
	vm.open_modal(cid3)
	vm._layout_dirty = true
	vm._compute_layout()
	vm.queue_redraw()
	await process_frame
	vm._gui_input(_click(vm._build_home_rect.get_center()))
	check(build_emitted[0], "P4-6 clicking '+ 建新屋' emits build_home_requested")
	vm.build_home_requested.disconnect(cb_build)
	vm.move_home_requested.disconnect(cb_move)

	# 6b. Dual-res pixel-crisp audit (3 residents & 8 long-name residents at 1320x828 & 540x360)
	check(vm.BODY_FS >= 12 and M.snap_font_size(8) >= 12, "P4-6 resident labels retain the pixel font size floor", [vm.BODY_FS, M.snap_font_size(8)])
	for stage_lbl in ["3res", "8res"]:
		if stage_lbl == "8res":
			for ni in range(4, 9):
				k.create_resident("长名测试居民第%d号" % ni, _sample_recipe(800 + ni), "classic", hid2 if ni % 2 == 0 else "home_clover")
		vm.open_modal(cid3)
		for vp in [Vector2(1320, 828), Vector2(540, 360)]:
			vm.set_anchors_preset(Control.PRESET_TOP_LEFT)
			vm.position = Vector2.ZERO
			vm.size = vp
			vm._layout_dirty = true
			vm._compute_layout()
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "p4_vm_%s_%dx%d" % [stage_lbl, int(vp.x), int(vp.y)]
			M.truncation_audit_enabled = true
			vm.queue_redraw()
			for _f in range(3):
				await process_frame
			M.truncation_audit_enabled = false
			var hits: Array = M.truncation_audit_hits.duplicate(true)
			M.truncation_audit_hits.clear()
			var rects: Array[Rect2] = [
				vm._close_rect, vm._build_home_rect, vm._follow_rect, vm._control_rect,
				vm._chat_rect, vm._cfg_rect, vm._cta_rect, vm._move_home_rect,
				vm._page_prev_rect, vm._page_next_rect,
			]
			var ov := false
			var inside := true
			for i in range(rects.size()):
				var ri := rects[i]
				if not ri.has_area():
					continue
				if not vm._panel_rect.grow(1.0).encloses(ri):
					inside = false
				for j in range(i + 1, rects.size()):
					if rects[j].has_area() and ri.grow(-0.5).intersects(rects[j].grow(-0.5)):
						ov = true
			for th in vm._tile_hits:
				var tr: Rect2 = th["rect"] as Rect2
				if not vm._lcd_rect.grow(1.0).encloses(tr):
					inside = false
				if (vm._page_prev_rect.has_area() and tr.grow(-0.5).intersects(vm._page_prev_rect.grow(-0.5))) \
					or (vm._page_next_rect.has_area() and tr.grow(-0.5).intersects(vm._page_next_rect.grow(-0.5))):
					ov = true
			check(
				hits.is_empty() and inside and not ov,
				"P4-6 VillagerModal (%s, multi-home) crisp at %dx%d (>=12px, 0 truncation, 0 overlap)" % [stage_lbl, int(vp.x), int(vp.y)],
				{"hits": hits, "inside": inside, "overlap": ov, "panel": vm._panel_rect, "move": vm._move_home_rect, "build": vm._build_home_rect}
			)
		vm.close_modal(true)


# =============================================================================
# Phase 4B Helpers
# =============================================================================
func _place_resident_near_cell(cid: String, cell: Vector2i) -> void:
	var wp: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y)
	if cid == "clover":
		if k.player_actor != null and is_instance_valid(k.player_actor):
			k.player_actor.current_anchor_pos = wp
			k.player_actor.position = wp
			k.player_actor.visible = true
	else:
		var act: Variant = k._outdoor_resident_actor(cid)
		if act != null and is_instance_valid(act):
			act.current_anchor_pos = wp
			act.position = wp
			act.visible = true


func _upgrade_home_to_stage_3(h: IsleHomeRef) -> void:
	k.session.commit_op("system", "p4b_upgrade_" + h.bound_home_id, func() -> Dictionary:
		k.onboarding.relocation_paid = true
		while h.stage < 3:
			h.loan_balance = 0
			var r_up := h.request_house_upgrade(k.onboarding, false, k.tile_map, k.nook_miles)
			if not bool(r_up.get("ok", false)):
				return r_up
			var d_up := h.complete_pending_upgrade(k.tile_map, k.nook_miles, k.db)
			if not bool(d_up.get("ok", false)):
				return d_up
		h.loan_balance = 0
		return {"ok": true}
	)


func _seed_identical_room_furniture(h: IsleHomeRef) -> void:
	k.session.commit_op("system", "p4b_seed_furn_" + h.bound_home_id, func() -> Dictionary:
		var main_rd := (h.rooms["main"] as Dictionary).duplicate(true)
		main_rd["items"] = [
			{"uid": "shared_chair_1", "id": "furn_wooden_chair", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {}},
			{"uid": "shared_bed_1", "id": "camp_cot", "x2": 4, "z2": -4, "rot": 0, "variant": "", "meta": {}},
			{"uid": "shared_shelf_1", "id": "furn_bookshelf", "x2": -4, "z2": -6, "rot": 0, "variant": "", "meta": {}},
			{"uid": "shared_lamp_1", "id": "camp_lantern", "x2": 4, "z2": 2, "rot": 0, "variant": "", "meta": {"light_on": true}},
			{"uid": "shared_table_1", "id": "furn_wooden_table", "x2": 0, "z2": -4, "rot": 0, "variant": "", "meta": {}},
		]
		h.rooms["main"] = main_rd
		if h.rooms.has("back"):
			var back_rd := (h.rooms["back"] as Dictionary).duplicate(true)
			back_rd["items"] = [
				{"uid": "back_chair_1", "id": "furn_wooden_chair", "x2": -2, "z2": -2, "rot": 0, "variant": "", "meta": {}},
				{"uid": "back_shelf_1", "id": "furn_bookshelf", "x2": -2, "z2": -5, "rot": 0, "variant": "", "meta": {}},
				{"uid": "back_bed_1", "id": "camp_cot", "x2": 3, "z2": -2, "rot": 0, "variant": "", "meta": {}},
			]
			h.rooms["back"] = back_rd
		return {"ok": true}
	)


# =============================================================================
# 7. Phase 4B: Concurrent Multi-Home Indoor Life & 4-Tuple Occupancy
# =============================================================================
func _check_7_concurrent_multi_home_indoor_life_and_4tuple_occupancy() -> Dictionary:
	var slot_dir := base_dir.path_join("p4b_indoor")
	var slot_name := "p4b_main"
	var cid3 := await _setup_active_tri_homestead(slot_name, slot_dir)
	var p4b_cat := ValleyCatalog.new()
	if k.world_props != null and k.world_props.catalog == null:
		k.world_props.catalog = p4b_cat
	if k.interior_stage != null and k.interior_stage.catalog == null:
		k.interior_stage.catalog = p4b_cat

	# Unlock designer and build a second player_home
	k.session.commit_op("system", "p4b_unlock_designer", func() -> Dictionary:
		k.island_eval.island_designer_unlocked = true
		k.onboarding.unlock_app("designer")
		return {"ok": true}
	)
	var site2 := _find_new_home_site(0)
	var rb := k.build_new_home_op(site2, 0, "", "竹影小居")
	check(bool(rb.get("ok", false)), "P4B-7 built 2nd home cleanly", rb)
	var hid2 := String(rb.get("home_id", ""))
	var h1 := k.get_home_by_id("home_clover")
	var h2 := k.get_home_by_id(hid2)
	_upgrade_home_to_stage_3(h1)
	_upgrade_home_to_stage_3(h2)
	check(h1.stage >= 3 and h2.stage >= 3 and h1.rooms.has("back") and h2.rooms.has("back"), "P4B-7 BOTH homes upgraded to stage >=3 with 'main' and 'back' rooms", [h1.stage, h2.stage])
	_seed_identical_room_furniture(h1)
	_seed_identical_room_furniture(h2)

	# Move cid3 into hid2 so Clover+Partner live in home_clover and cid3 lives in hid2
	var mv_c := k.housing.move_resident_home(k, "clover", cid3, hid2, true)
	check(bool(mv_c.get("ok", false)) and k.get_resident_home_id(cid3) == hid2, "P4B-7 cid3 assigned to 2nd home %s" % hid2, mv_c)

	# Canonical site_id contract
	check(IsleIndoorWorldRef.canonical_home_site_id("home_clover") == "home:player", "P4B-7 canonical site_id for home_clover is 'home:player'")
	check(IsleIndoorWorldRef.canonical_home_site_id(hid2) == "home:" + hid2, "P4B-7 canonical site_id for secondary home is 'home:<hid>'")
	check(IsleIndoorWorldRef.is_player_home_site("home:player") and IsleIndoorWorldRef.is_player_home_site("home:" + hid2) and not IsleIndoorWorldRef.is_player_home_site("shop:cabin"), "P4B-7 is_player_home_site distinguishes player homes vs cabin")
	check(IsleIndoorWorldRef.home_id_from_site_id("home:player") == "home_clover" and IsleIndoorWorldRef.home_id_from_site_id("home:" + hid2) == hid2, "P4B-7 home_id_from_site_id roundtrips cleanly")

	# Lease agents for Clover (A), starter_uchi (B), and cid3 (C)
	var ag_a := login("clover", 2101)
	var ag_b := login("starter_uchi", 2102)
	var ag_c := login(cid3, 2103)

	var door1: Vector2i = k.get_home_door_cell("home_clover")
	var door2: Vector2i = k.get_home_door_cell(hid2)
	check(door1.x >= 0 and door2.x >= 0 and door1 != door2, "P4B-7 both homes expose distinct outdoor door cells", [door1, door2])

	# 7a. Door reach enforcement: cid3 far away cannot enter_home
	var far_cell := Vector2i(clampi(door2.x + 14, 4, k.tile_map.WIDTH - 5), clampi(door2.y + 10, 4, k.tile_map.HEIGHT - 5))
	if Vector2(far_cell - door2).length() < 6.0:
		far_cell = Vector2i(clampi(door2.x - 14, 4, k.tile_map.WIDTH - 5), clampi(door2.y - 10, 4, k.tile_map.HEIGHT - 5))
	_place_resident_near_cell(cid3, far_cell)
	var r_far := submit(ag_c, "enter_home", {"home_id": hid2, "room_id": "main"}, "p4b_far_enter")
	check(not bool(r_far.get("ok", true)) and String(r_far.get("reason", "")) == "too_far_from_door", "P4B-7 enter_home rejects resident too far from door", r_far)

	# 7b. Place residents at doors & enter BOTH homes simultaneously
	_place_resident_near_cell("clover", door1)
	_place_resident_near_cell("starter_uchi", door1)
	_place_resident_near_cell(cid3, door2)

	var ent_a := submit(ag_a, "enter_home", {"home_id": "home_clover", "room_id": "main"}, "p4b_enter_a")
	var ent_c := submit(ag_c, "enter_home", {"home_id": hid2, "room_id": "main"}, "p4b_enter_c")
	check(bool(ent_a.get("ok", false)) and bool(ent_c.get("ok", false)), "P4B-7 Clover enters home_clover/main and C enters home_000001/main concurrently", [ent_a, ent_c])
	check(k.is_interior_active() and k.interior_stage.site_id == "home:player" and k.interior_stage.room_id == "main", "P4B-7 ONLY player's currently viewed room (home_clover/main) mounts full 3D stage")
	check(k.indoor_world.is_in_room("clover", "home_clover", "main") and k.indoor_world.is_in_room(cid3, hid2, "main"), "P4B-7 indoor_world tracks both residents in their respective rooms")
	var out_c: Variant = k._outdoor_resident_actor(cid3)
	check(out_c != null and not out_c.visible, "P4B-7 off-stage indoor resident C has outdoor actor hidden")

	# 7c. 4-tuple seat occupancy: identical (room="main", uid="shared_chair_1") in DIFFERENT homes NEVER collides!
	var sit_a := submit(ag_a, "sit", {"uid": "shared_chair_1"}, "p4b_sit_a")
	var sit_c := submit(ag_c, "sit", {"uid": "shared_chair_1"}, "p4b_sit_c")
	check(bool(sit_a.get("ok", false)) and bool(sit_c.get("ok", false)), "P4B-7 A & C sit on identical UID 'shared_chair_1' in different homes' 'main' rooms with ZERO collision", [sit_a, sit_c])
	check(
		k.indoor_world.get_slot_occupant("home_clover", "main", "shared_chair_1", 0) == "clover"
		and k.indoor_world.get_slot_occupant(hid2, "main", "shared_chair_1", 0) == cid3,
		"P4B-7 4-tuple occupancy distinguishes (home_clover, main, shared_chair_1, 0) vs (home_000001, main, shared_chair_1, 0)"
	)

	# 7d. Same (home_id, room_id, furn_uid, slot) strictly exclusive (`seat_occupied`)!
	var ent_b := submit(ag_b, "enter_home", {"home_id": "home_clover", "room_id": "main"}, "p4b_enter_b")
	check(bool(ent_b.get("ok", false)) and k.interior_stage._indoor_npc_actors.has("starter_uchi"), "P4B-7 Partner B enters home_clover/main and materializes on active stage", ent_b)
	var sit_b_dup := submit(ag_b, "sit", {"uid": "shared_chair_1"}, "p4b_sit_b_dup")
	check(not bool(sit_b_dup.get("ok", true)) and String(sit_b_dup.get("reason", "")) == "seat_occupied", "P4B-7 2nd resident in SAME (home, room, uid, slot) rejected with seat_occupied", sit_b_dup)

	# 7e. Off-stage occupied furniture lock: h2.apply_interior_op stow & move blocked while C sits off-stage!
	var stow_occ := h2.apply_interior_op({"kind": "stow", "room_id": "main", "uid": "shared_chair_1"}, k.pockets, k.db)
	var move_occ := h2.apply_interior_op({"kind": "move", "room_id": "main", "uid": "shared_chair_1", "x2": 2, "z2": 2, "rot": 0}, k.pockets, k.db)
	check(not bool(stow_occ.get("ok", true)) and String(stow_occ.get("reason", "")) == "occupied", "P4B-7 off-stage occupied chair cannot be stowed via apply_interior_op", stow_occ)
	check(not bool(move_occ.get("ok", true)) and String(move_occ.get("reason", "")) == "occupied", "P4B-7 off-stage occupied chair cannot be moved via apply_interior_op", move_occ)

	# 7f. Off-stage set_light in C's own home without touching active stage (home_clover)
	var light_c := submit(ag_c, "set_light", {"room": "main", "uid": "shared_lamp_1", "on": false}, "p4b_light_c")
	check(bool(light_c.get("ok", false)) and not bool(light_c.get("is_on", true)), "P4B-7 off-stage set_light toggles lamp inside C's own home", light_c)
	var h1_lamp_on: bool = h1.get_lamp_state("main", "shared_lamp_1", true)
	var h2_lamp_on: bool = h2.get_lamp_state("main", "shared_lamp_1", true)
	check(h1_lamp_on == true and h2_lamp_on == false, "P4B-7 off-stage set_light mutated ONLY h2's lamp and left h1 untouched", [h1_lamp_on, h2_lamp_on])

	# 7g. Off-stage go_room releases old seat + off-stage room walk + off-stage decorate while standing!
	var go_back_c := submit(ag_c, "go_room", {"room_id": "back"}, "p4b_go_back_c")
	check(bool(go_back_c.get("ok", false)) and k.indoor_world.is_in_room(cid3, hid2, "back"), "P4B-7 off-stage go_room moves C from main -> back", go_back_c)
	check(not k.indoor_world.is_furniture_occupied(hid2, "main", "shared_chair_1"), "P4B-7 leaving main room released C's 4-tuple seat occupancy")
	var pos_back_0: Vector3 = (k.indoor_world.get_presence(cid3) as Dictionary).get("local_pos", Vector3.ZERO) as Vector3
	var walk_r := k.indoor_world.walk_in_room_for(k, cid3, Vector3(1.8, 0.0, -1.6))
	check(bool(walk_r.get("ok", false)), "P4B-7 off-stage walk_in_room_for builds walkable path in back room", walk_r)
	for _s in range(60):
		k.indoor_world.tick(k, 0.05)
	var pos_back_1: Vector3 = (k.indoor_world.get_presence(cid3) as Dictionary).get("local_pos", Vector3.ZERO) as Vector3
	check(pos_back_1.distance_to(pos_back_0) > 0.35, "P4B-7 off-stage indoor_world.tick advanced C smoothly along room layout", [pos_back_0, pos_back_1])
	var go_main_c := submit(ag_c, "go_room", {"room_id": "main"}, "p4b_go_main_c")
	check(bool(go_main_c.get("ok", false)) and k.indoor_world.is_in_room(cid3, hid2, "main"), "P4B-7 off-stage go_room moves C back to main", go_main_c)
	var dec_c := submit(ag_c, "decorate", {"kind": "move", "room": "main", "uid": "shared_table_1", "x2": 2, "z2": -2, "rot": 90}, "p4b_dec_c")
	check(bool(dec_c.get("ok", false)) and k.interior_stage.site_id == "home:player", "P4B-7 off-stage decorate in C's own home succeeds without disturbing player stage", dec_c)

	return {
		"slot_dir": slot_dir,
		"slot_name": slot_name,
		"cid3": cid3,
		"hid2": hid2,
		"ag_a": ag_a,
		"ag_b": ag_b,
		"ag_c": ag_c,
	}


# =============================================================================
# 8. Phase 4B: Zero Interruption on Player Exit & Camera View Switching
# =============================================================================
func _check_8_zero_interruption_and_view_switch_materialization(p4b: Dictionary) -> void:
	var cid3 := String(p4b["cid3"])
	var hid2 := String(p4b["hid2"])
	var ag_b = p4b["ag_b"]
	var ag_c = p4b["ag_c"]

	# 8a. C reads book in off-stage (hid2, "main"); B moves to (home_clover, "back") and reads book
	var read_c := submit(ag_c, "read_book", {"bookshelf_uid": "shared_shelf_1", "seat_uid": "shared_chair_1"}, "p4b_read_c")
	check(bool(read_c.get("ok", false)) and String(read_c.get("activity", "")) == "read", "P4B-8 C starts reading book off-stage in (home_000001, main)", read_c)
	var go_b_back := submit(ag_b, "go_room", {"room_id": "back"}, "p4b_b_go_back")
	var read_b := submit(ag_b, "read_book", {"bookshelf_uid": "back_shelf_1", "seat_uid": "back_chair_1"}, "p4b_read_b")
	check(bool(go_b_back.get("ok", false)) and bool(read_b.get("ok", false)), "P4B-8 Partner B moves to (home_clover, back) and reads book", [go_b_back, read_b])

	var c_pres_before: Dictionary = k.indoor_world.get_presence(cid3)
	var b_pres_before: Dictionary = k.indoor_world.get_presence("starter_uchi")

	# 8b. Player (Clover) exits home_clover -> outdoors, re-enters, switches room, exits again!
	k._stand_up_if_seated(true)
	var ex1 := k.exit_interior()
	check(bool(ex1.get("ok", false)) and not k.is_interior_active(), "P4B-8 Clover exits home_clover to outdoors", ex1)
	check(
		k.indoor_world.is_in_room(cid3, hid2, "main")
		and String((k.indoor_world.get_presence(cid3) as Dictionary).get("activity", "")) == "read"
		and k.indoor_world.get_slot_occupant(hid2, "main", "shared_chair_1", 0) == cid3,
		"P4B-8 CRITICAL: player exiting home NEVER interrupts or unseats reading Agent C in other house!"
	)
	check(
		k.indoor_world.is_in_room("starter_uchi", "home_clover", "back")
		and String((k.indoor_world.get_presence("starter_uchi") as Dictionary).get("activity", "")) == "read"
		and k.indoor_world.get_slot_occupant("home_clover", "back", "back_chair_1", 0) == "starter_uchi",
		"P4B-8 CRITICAL: player exiting home NEVER interrupts or evicts Partner B reading in back room!"
	)
	check((k.indoor_world.get_presence(cid3) as Dictionary).get("local_pos") == c_pres_before.get("local_pos"), "P4B-8 C exact local_pos preserved across player exit")
	check((k.indoor_world.get_presence("starter_uchi") as Dictionary).get("local_pos") == b_pres_before.get("local_pos"), "P4B-8 B exact local_pos preserved across player exit")

	# 8c. Clover enters secondary home (hid2, "main") -> C materialized in reading posture; exit lands at hid2's door!
	var ent_h2 := k.enter_player_home("main", hid2)
	check(bool(ent_h2.get("ok", false)) and k.interior_stage.site_id == "home:" + hid2 and k.get_active_stage_home() == k.get_home_by_id(hid2), "P4B-8 Clover enters secondary home (home_000001/main) & stage binds h2", ent_h2)
	var c_in_act: Variant = k.interior_stage._indoor_npc_actors.get(cid3, null)
	check(
		c_in_act != null and is_instance_valid(c_in_act) and c_in_act.visible
		and String(c_in_act.active_activity_posture) == "reading"
		and String(c_in_act.equipped_prop_id) == "book"
		and (c_in_act.current_anchor_pos as Vector3).distance_to(c_pres_before.get("local_pos", Vector3.ZERO) as Vector3) < 0.05,
		"P4B-8 entering hid2 materializes C at exact seated reading pose with book prop",
		{
			"valid": c_in_act != null and is_instance_valid(c_in_act),
			"vis": c_in_act.visible if (c_in_act != null and is_instance_valid(c_in_act)) else false,
			"posture": String(c_in_act.active_activity_posture) if (c_in_act != null and is_instance_valid(c_in_act)) else "",
			"prop": String(c_in_act.equipped_prop_id) if (c_in_act != null and is_instance_valid(c_in_act)) else "",
			"pos": c_in_act.current_anchor_pos if (c_in_act != null and is_instance_valid(c_in_act)) else Vector3.ZERO,
			"want": c_pres_before.get("local_pos", Vector3.ZERO),
		}
	)
	var ex_h2 := k.exit_interior()
	var door2_w: Vector3 = k.tile_map.cell_center_world(k.get_home_door_cell(hid2).x, k.get_home_door_cell(hid2).y)
	var door1_w: Vector3 = k.tile_map.cell_center_world(k.get_home_door_cell("home_clover").x, k.get_home_door_cell("home_clover").y)
	check(
		bool(ex_h2.get("ok", false))
		and k.player_actor.current_anchor_pos.distance_to(door2_w) < 3.5
		and k.player_actor.current_anchor_pos.distance_to(door2_w) < k.player_actor.current_anchor_pos.distance_to(door1_w),
		"P4B-8 exiting secondary home lands Clover at secondary home's front door, NOT home_clover",
		[k.player_actor.current_anchor_pos, door2_w, door1_w]
	)
	check(
		k.indoor_world.is_in_room(cid3, hid2, "main")
		and String((k.indoor_world.get_presence(cid3) as Dictionary).get("activity", "")) == "read",
		"P4B-8 exiting hid2 still preserves C's seated reading state inside hid2"
	)

	# 8d. Seamless camera view switch: Clover stays outdoors while camera views C inside hid2/main!
	var clover_out_pos := k.player_actor.current_anchor_pos
	check(not k.indoor_world.is_indoors("clover") and k.player_actor.visible, "P4B-8 Clover cleanly outdoors before set_view_resident(cid3)")
	k.set_view_resident(cid3, true)
	check(
		k.is_interior_active()
		and k.interior_stage.site_id == "home:" + hid2
		and k.interior_stage.room_id == "main",
		"P4B-8 set_view_resident(cid3) smoothly mounts (home_000001, main) stage"
	)
	var c_view_act: Variant = k.interior_stage._indoor_npc_actors.get(cid3, null)
	check(
		c_view_act != null and is_instance_valid(c_view_act) and c_view_act.visible
		and String(c_view_act.active_activity_posture) == "reading"
		and String(c_view_act.equipped_prop_id) == "book",
		"P4B-8 set_view_resident(cid3) preserves & renders C's seated reading posture",
		{
			"valid": c_view_act != null and is_instance_valid(c_view_act),
			"posture": String(c_view_act.active_activity_posture) if (c_view_act != null and is_instance_valid(c_view_act)) else "",
			"prop": String(c_view_act.equipped_prop_id) if (c_view_act != null and is_instance_valid(c_view_act)) else "",
		}
	)
	check(
		not k.indoor_world.is_indoors("clover")
		and not k.player_actor.visible
		and k.player_actor.current_anchor_pos.distance_to(clover_out_pos) < 0.01,
		"P4B-8 CRITICAL: viewing C indoors NEVER teleports Clover into hid2!"
	)
	# Switch camera view back to Clover -> unmounts stage back outdoors without interrupting C!
	k.set_view_resident("clover", true)
	check(
		not k.is_interior_active()
		and k.player_actor.visible
		and k.player_actor.current_anchor_pos.distance_to(clover_out_pos) < 0.01,
		"P4B-8 set_view_resident('clover') unmounts stage & restores Clover outdoor view cleanly"
	)
	check(
		k.indoor_world.is_in_room(cid3, hid2, "main")
		and String((k.indoor_world.get_presence(cid3) as Dictionary).get("activity", "")) == "read"
		and k.indoor_world.get_slot_occupant(hid2, "main", "shared_chair_1", 0) == cid3,
		"P4B-8 switching camera back to Clover leaves C seated/reading with exact 4-tuple occupancy"
	)


# =============================================================================
# 9. Phase 4B: Off-Stage `observe` & `look` with 0.000m Player Camera Delta
# =============================================================================
func _check_9_offstage_observe_and_look_camera_invariance(p4b: Dictionary) -> void:
	var cid3 := String(p4b["cid3"])
	var hid2 := String(p4b["hid2"])

	# Snapshot player camera & stage BEFORE off-stage observe & look
	var cam_des_0: Vector3 = k.camera_rig.desired_target_pos
	var cam_lck_0: Vector3 = k.camera_rig.locked_target_pos
	var stg_act_0: bool = k.is_interior_active()
	var stg_site_0: String = String(k.interior_stage.site_id)
	var stg_room_0: String = String(k.interior_stage.room_id)

	# 9a. Off-stage AgentScene.snapshot AND gateway self.observe for indoor C while player is outdoors
	var gw := k.resident_gateway
	var ag_a = p4b["ag_a"]
	var ag_c = p4b["ag_c"]
	var obs_c_gw: Dictionary = gw._execute_method(ag_c, "self.observe", {}) as Dictionary
	var snap_c: Dictionary = (obs_c_gw.get("isle", {}) as Dictionary).get("scene", {}) as Dictionary
	check(
		String(snap_c.get("site", "")) == "home:" + hid2
		and String(snap_c.get("home_id", "")) == hid2
		and String(snap_c.get("room", "")) == "main",
		"P4B-9 off-stage observe reports accurate site/home_id/room for C in hid2/main",
		[snap_c.get("site"), snap_c.get("home_id"), snap_c.get("room")]
	)
	var lay_c: Dictionary = snap_c.get("layout", {}) as Dictionary
	check(lay_c.has("floor") and lay_c.has("self") and lay_c.has("storage"), "P4B-9 off-stage observe includes room layout and household-gated storage for C", lay_c.keys())
	var furn_c: Array = snap_c.get("furniture", []) as Array
	var found_chair_occ := false
	var found_bed_c := false
	for fv in furn_c:
		var fd := fv as Dictionary
		var occ_v: Variant = fd.get("occupied_by", {})
		var occ_has_c: bool = (occ_v is Dictionary and (occ_v as Dictionary).values().has(cid3)) or (occ_v is String and String(occ_v) == cid3)
		if String(fd.get("uid", "")) == "shared_chair_1" and occ_has_c and fd.has("distance_m"):
			found_chair_occ = true
		if String(fd.get("uid", "")) == "shared_bed_1":
			found_bed_c = true
	check(found_chair_occ and found_bed_c, "P4B-9 off-stage observe lists room furniture with distance_m and occupied_by", furn_c)

	# Outdoor Clover observe MUST NOT list indoor C or indoor B in scene.people!
	var obs_a_gw: Dictionary = gw._execute_method(ag_a, "self.observe", {}) as Dictionary
	var snap_a_out: Dictionary = (obs_a_gw.get("isle", {}) as Dictionary).get("scene", {}) as Dictionary
	var out_ids: Array[String] = []
	for pv in (snap_a_out.get("people", []) as Array):
		out_ids.append(String((pv as Dictionary).get("char_id", (pv as Dictionary).get("id", ""))))
	check(not out_ids.has(cid3) and not out_ids.has("starter_uchi"), "P4B-9 outdoor observe NEVER lists indoor residents as outdoors", out_ids)

	# 9b. Off-stage Vision capture mode & scene construction (zero player camera movement!)
	var vis = gw.vision
	var mode_c_off: Dictionary = vis.describe_capture_mode(k, cid3)
	var mode_a_out: Dictionary = vis.describe_capture_mode(k, "clover")
	check(String(mode_c_off.get("mode", "")) == "offstage_indoor", "P4B-9 Vision capture mode for off-stage indoor C is 'offstage_indoor'", mode_c_off)
	check(String(mode_a_out.get("mode", "")) == "outdoor_shared", "P4B-9 Vision capture mode for outdoor Clover (stage inactive) is 'outdoor_shared'", mode_a_out)

	var cap: Dictionary = vis.build_offstage_indoor_capture_scene(k, cid3, hid2, "main")
	check(
		bool(cap.get("ok", false))
		and cap.get("root") != null
		and int(cap.get("furn_count", 0)) >= 4
		and int(cap.get("resident_count", 0)) >= 1
		and (cap.get("markers", []) as Array).size() >= 1
		and cap.get("cam_transform") is Transform3D,
		"P4B-9 build_offstage_indoor_capture_scene renders target room shell + furniture + resident + markers cleanly",
		cap
	)
	if cap.get("root") != null and is_instance_valid(cap["root"]):
		(cap["root"] as Node).free()

	# Assert ZERO delta on player camera & interior stage!
	check(
		k.camera_rig.desired_target_pos.distance_to(cam_des_0) == 0.0
		and k.camera_rig.locked_target_pos.distance_to(cam_lck_0) == 0.0
		and k.is_interior_active() == stg_act_0
		and String(k.interior_stage.site_id) == stg_site_0
		and String(k.interior_stage.room_id) == stg_room_0,
		"P4B-9 CRITICAL: off-stage observe & look leave player camera_rig & interior_stage 0.000m unchanged!"
	)

	# Also check capture modes when stage views hid2/main (C is on-stage, Clover is offstage_outdoor)
	k.set_view_resident(cid3, true)
	var mode_c_on: Dictionary = vis.describe_capture_mode(k, cid3)
	var mode_a_off: Dictionary = vis.describe_capture_mode(k, "clover")
	check(String(mode_c_on.get("mode", "")) == "indoor_stage_shared", "P4B-9 Vision capture mode for on-stage C is 'indoor_stage_shared'", mode_c_on)
	check(String(mode_a_off.get("mode", "")) == "offstage_outdoor", "P4B-9 Vision capture mode for outdoor Clover while viewing C indoors is 'offstage_outdoor'", mode_a_off)
	k.set_view_resident("clover", true)


# =============================================================================
# 10. Phase 4B: Multi-Home Sleep Occupancy Save/Reload & Body Bed Validation
# =============================================================================
func _check_10_multi_home_sleep_save_reload_roundtrip(p4b: Dictionary) -> void:
	var slot_dir := String(p4b["slot_dir"])
	var slot_name := String(p4b["slot_name"])
	var cid3 := String(p4b["cid3"])
	var hid2 := String(p4b["hid2"])
	var ag_a = p4b["ag_a"]
	var ag_b = p4b["ag_b"]
	var ag_c = p4b["ag_c"]

	# 10a. IsleResidentBody.restore() & validate_state() backward-compat & rejection checks
	var body_legacy := IsleResidentBodyRef.new()
	var ok_leg := body_legacy.restore({"mode": "sleep", "sleep_at": 1700000000, "home_rest": true, "fullness": 80.0, "energy": 60.0, "bed": {"room": "main", "uid": "shared_bed_1", "slot": 0}})
	check(ok_leg and body_legacy.validate_state().is_empty(), "P4B-10 IsleResidentBody accepts legacy bed dict without home_id", [ok_leg, body_legacy.validate_state()])
	var body_mh := IsleResidentBodyRef.new()
	var ok_mh := body_mh.restore({"mode": "sleep", "sleep_at": 1700000000, "home_rest": true, "fullness": 80.0, "energy": 60.0, "bed": {"home_id": hid2, "room": "main", "uid": "shared_bed_1", "slot": 0}})
	check(ok_mh and body_mh.validate_state().is_empty() and String(body_mh.bed.get("home_id", "")) == hid2, "P4B-10 IsleResidentBody accepts valid bed.home_id", [ok_mh, body_mh.bed, body_mh.validate_state()])
	var body_bad := IsleResidentBodyRef.new()
	body_bad.from_dict({"mode": "sleep", "sleep_at": 1700000000, "home_rest": true, "fullness": 80.0, "energy": 60.0, "bed": {"home_id": "../evil", "room": "main", "uid": "shared_bed_1", "slot": 0}})
	check(not body_bad.validate_state().is_empty(), "P4B-10 IsleResidentBody.validate_state rejects invalid bed.home_id", body_bad.validate_state())

	# 10b. Clover enters home_clover/main and sleeps on 'shared_bed_1'; C sleeps off-stage on 'shared_bed_1' in hid2/main
	var door1: Vector2i = k.get_home_door_cell("home_clover")
	_place_resident_near_cell("clover", door1)
	var ent_a2 := submit(ag_a, "enter_home", {"home_id": "home_clover", "room_id": "main"}, "p4b_enter_a_sleep")
	check(bool(ent_a2.get("ok", false)), "P4B-10 Clover enters home_clover/main for bedtime", ent_a2)

	var sl_a := submit(ag_a, "set_rest", {"mode": "sleep", "bed_uid": "shared_bed_1"}, "p4b_sleep_a")
	var sl_c := submit(ag_c, "set_rest", {"mode": "sleep", "bed_uid": "shared_bed_1"}, "p4b_sleep_c")
	check(bool(sl_a.get("ok", false)) and bool(sl_c.get("ok", false)), "P4B-10 Clover & C sleep concurrently on identical UID 'shared_bed_1' in different homes!", [sl_a, sl_c])
	var bd_c: Variant = k.get_resident_body(cid3)
	check(
		k.villagers.life.mode == "sleep"
		and String(k.villagers.life.bed.get("home_id", "")) == "home_clover"
		and String(k.villagers.life.bed.get("uid", "")) == "shared_bed_1",
		"P4B-10 Clover bed stores home_id='home_clover' + room + uid + slot",
		k.villagers.life.bed
	)
	check(
		bd_c != null and bd_c.mode == "sleep" and bd_c.home_rest
		and String(bd_c.bed.get("home_id", "")) == hid2
		and String(bd_c.bed.get("uid", "")) == "shared_bed_1",
		"P4B-10 C bed stores home_id='%s' + room + uid + slot" % hid2,
		bd_c.bed if bd_c != null else {}
	)
	check(
		k.indoor_world.get_slot_occupant("home_clover", "main", "shared_bed_1", 0) == "clover"
		and k.indoor_world.get_slot_occupant(hid2, "main", "shared_bed_1", 0) == cid3,
		"P4B-10 4-tuple bed occupancy holds BOTH sleepers cleanly before save"
	)

	# Release leases before closing kernel
	var gw = k.resident_gateway
	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())

	# 10c. Close kernel & reopen fresh kernel from disk!
	await _close_k()
	var re := _open_p4(slot_name, slot_dir)
	check(bool(re.get("ok", false)) and not k.session.read_only, "P4B-10 fresh kernel booted cleanly from saved multi-home sleep state", re)
	var bd_c2: Variant = k.get_resident_body(cid3)
	check(
		k.villagers.life.mode == "sleep"
		and String(k.villagers.life.bed.get("home_id", "")) == "home_clover"
		and String(k.villagers.life.bed.get("uid", "")) == "shared_bed_1"
		and k.indoor_world.is_in_room("clover", "home_clover", "main")
		and k.indoor_world.get_slot_occupant("home_clover", "main", "shared_bed_1", 0) == "clover",
		"P4B-10 reload restored Clover's sleep state, indoor room & 4-tuple bed occupancy"
	)
	check(
		bd_c2 != null and bd_c2.mode == "sleep" and bd_c2.home_rest
		and String(bd_c2.bed.get("home_id", "")) == hid2
		and String(bd_c2.bed.get("uid", "")) == "shared_bed_1"
		and k.indoor_world.is_in_room(cid3, hid2, "main")
		and k.indoor_world.get_slot_occupant(hid2, "main", "shared_bed_1", 0) == cid3,
		"P4B-10 reload restored C's off-stage sleep state, indoor room & 4-tuple bed occupancy"
	)
	var h2_re := k.get_home_by_id(hid2)
	var stow_after_reload := h2_re.apply_interior_op({"kind": "stow", "room_id": "main", "uid": "shared_bed_1"}, k.pockets, k.db)
	check(not bool(stow_after_reload.get("ok", true)) and String(stow_after_reload.get("reason", "")) == "occupied", "P4B-10 off-stage bed in hid2 remains stow-locked as occupied after reload!", stow_after_reload)

	# 10d. C leaves home via gateway -> wakes cleanly, releases 4-tuple bed, emerges at hid2 door!
	var ag_c2 := login(cid3, 2104)
	var lv_c := submit(ag_c2, "leave_home", {}, "p4b_leave_c")
	var door2_re: Vector2i = k.get_home_door_cell(hid2)
	var door2_re_w: Vector3 = k.tile_map.cell_center_world(door2_re.x, door2_re.y)
	var out_c2: Variant = k._outdoor_resident_actor(cid3)
	check(
		bool(lv_c.get("ok", false))
		and not k.indoor_world.is_indoors(cid3)
		and not k.indoor_world.is_furniture_occupied(hid2, "main", "shared_bed_1")
		and bd_c2.mode == "awake"
		and bd_c2.bed.is_empty()
		and out_c2 != null and out_c2.visible
		and (out_c2.current_anchor_pos as Vector3).distance_to(door2_re_w) < 3.5,
		"P4B-10 leave_home wakes C, releases bed, & restores outdoor actor at hid2's front door",
		lv_c
	)
	k.resident_gateway._handle_release(ag_c2, cid3, {"lease_id": ag_c2.lease_id}, Time.get_ticks_msec())


# =============================================================================
# 11. Round 1 Adversarial Code Review Regressions (ALL 20 Findings!)
# =============================================================================
func _find_beach_swim_pair() -> Dictionary:
	if k == null or k.sea_field == null or k.tile_map == null or k.tile_nav == null:
		return {}
	for z in range(2, k.tile_map.HEIGHT - 2):
		for x in range(2, k.tile_map.WIDTH - 2):
			var c := Vector2i(x, z)
			if k.sea_field.is_entry_cell(c) and k.tile_nav.is_walkable(x, z):
				var sc: Vector2i = k.sea_field.get_entry_sea_cell(c)
				if sc.x >= 0 and k.sea_field.is_swimmable(sc.x, sc.y):
					return {"land": c, "sea": sc}
	return {}


func _check_11_round1_adversarial_regressions() -> void:
	var slot_dir := base_dir.path_join("r1_reg")
	var slot_name := "p4_r1"
	var boot_r := _open_p4(slot_name, slot_dir)
	check(bool(boot_r.get("ok", false)), "R1-boot fresh ocean island slot for Round 1 regressions", boot_r)
	# Use ocean island so sea_field has swimmable ocean entry cells!
	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	var site1 := k._find_pitch_tent_site_near_player()
	if site1.x < 0:
		site1 = IsleOnboardingRef.find_starter_site(k.tile_map)
	check(site1.x >= 0 and k._do_pitch_tent(site1), "R1-setup pitched hero tent on ocean island")
	await physics_frame
	await physics_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	var cr3 := k.create_resident("阿青", _sample_recipe(515), "classic", "home_clover")
	check(bool(cr3.get("ok", false)), "R1-setup created resident cid3", cr3)
	var cid3 := String(cr3.get("char_id", ""))

	# Unlock designer + build 2nd home (hid2, stage 1 with back room) and 3rd empty home (hid3, stage 1)
	k.session.commit_op("system", "r1_prep_island", func() -> Dictionary:
		k.island_eval.island_designer_unlocked = true
		k.onboarding.unlock_app("designer")
		k.onboarding.relocation_paid = true
		k.wallet.credit_bells(500000)
		var w_c := k.get_resident_wallet(cid3)
		if w_c != null:
			w_c.credit_bells(200000)
		# Upgrade home_clover to stage 1
		var u1 := k.home.request_house_upgrade(k.onboarding, false, k.tile_map, k.nook_miles)
		if bool(u1.get("ok", false)):
			k.home.complete_pending_upgrade(k.tile_map, k.nook_miles, k.db)
		# Equip wetsuits for clover & cid3 so swim tests work cleanly
		k.closet.grant_garment("wetsuit_stripe", 0)
		k.closet.equip_garment("outfit", "wetsuit_stripe", 0)
		var cl3 := k.get_resident_closet(cid3)
		if cl3 != null:
			if not cl3.bootstrapped:
				cl3.bootstrap_from_recipe(k.get_resident_recipe(cid3), true)
			cl3.grant_garment("wetsuit_stripe", 0)
			cl3.equip_garment("outfit", "wetsuit_stripe", 0)
		# Ensure clover has furniture & materials in home_clover
		var rd1 := (k.home.rooms["main"] as Dictionary).duplicate(true)
		rd1["items"] = [
			{"uid": "shared_bed_1", "id": "furn_bed_wide", "x2": -4, "z2": -4, "rot": 0, "variant": "", "meta": {}},
			{"uid": "shared_chair_1", "id": "furn_wooden_chair", "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			{"uid": "same_uid_chair", "id": "furn_wooden_chair", "x2": 4, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			{"uid": "bs_1", "id": "furn_bookshelf", "x2": -4, "z2": 0, "rot": 0, "variant": "", "meta": {}},
		]
		k.home.rooms["main"] = rd1
		return {"ok": true}
	)
	var site2 := _find_new_home_site(1)
	var b2 := k.build_new_home_op(site2, 1, cid3, "海风长名居所第2号")
	check(bool(b2.get("ok", false)), "R1-setup built hid2 for cid3", b2)
	var hid2 := String(b2.get("home_id", ""))
	var pid2 := String(b2.get("placement_id", ""))
	var site3 := _find_new_home_site(1, [site2])
	var b3 := k.build_new_home_op(site3, 1, "", "空置观海屋第3号")
	check(bool(b3.get("ok", false)), "R1-setup built empty hid3", b3)
	var hid3 := String(b3.get("home_id", ""))

	# Furnish hid2 (with main + back rooms, bed, chair, personal chair, workbench) & hid3 (gyroid, same_uid_chair)
	var h2 := k.get_home_by_id(hid2)
	var h3 := k.get_home_by_id(hid3)
	var fr_r := k.session.commit_op("system", "r1_furnish_homes", func() -> Dictionary:
		h2.rooms["main"] = {
			"theme": "oak_warm",
			"items": [
				{"uid": "shared_bed_1", "id": "furn_bed_wide", "x2": -4, "z2": -4, "rot": 0, "variant": "", "meta": {}},
				{"uid": "own_chair_c", "id": "furn_wooden_chair", "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {"personal_owner": cid3}},
				{"uid": "h2_wb_1", "id": "furn_diy_workbench", "x2": 4, "z2": -4, "rot": 0, "variant": "", "meta": {}},
				{"uid": "h2_bs_1", "id": "furn_bookshelf", "x2": -4, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			],
		}
		var bp2 := h2.get_effective_blueprint()
		(bp2["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
		bp2["connections"] = IsleHouseBlueprintRef.build_default_connections((bp2["rooms"] as Dictionary).keys())
		h2.renovation.current_blueprint = bp2
		h2.renovation.blueprint_rev = maxi(1, h2.renovation.blueprint_rev + 1)
		h2.renovation.invalidate_cache()
		h2.rooms["back"] = {
			"theme": "oak_warm",
			"items": [
				{"uid": "back_bed_1", "id": "furn_bed_wide", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			],
		}
		h3.rooms["main"] = {
			"theme": "oak_warm",
			"items": [
				{"uid": "sec_gyr_1", "id": "gyroid_chimebell", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {"muted": false}},
				{"uid": "same_uid_chair", "id": "furn_wooden_chair", "x2": 4, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			],
		}
		# Ensure diy_flimsy_rod learned & cid3 has tree_branch + apple for pocket tests
		if not k.diy.learned_recipes.has("diy_flimsy_rod"):
			k.diy.learned_recipes.append("diy_flimsy_rod")
		var pk3 := k.get_resident_pockets(cid3)
		pk3.add_item("tree_branch", 10)
		pk3.add_item("fruit_apple", 3)
		k.pockets.add_item("wood_normal", 5)
		return {"ok": true}
	)
	check(bool(fr_r.get("ok", false)), "R1-setup r1_furnish_homes committed cleanly", fr_r)
	k.tile_nav.setup(k.tile_map)
	if k.sea_field != null:
		k.sea_field.rebuild(k.tile_map, k.tile_nav)
	k._sync_main_island_npcs()

	var gw = k.resident_gateway
	var ag_a := login("clover", 3101)
	var ag_b := login("starter_uchi", 3102)
	var ag_c := login(cid3, 3103)

	# --- P0-1: View/Control isolation, swim survival, indoor click gating, hero physical indoor guard ---
	var door2 := k.get_home_door_cell(hid2)
	_place_resident_near_cell(cid3, door2)
	var ent_c := submit(ag_c, "enter_home", {"home_id": hid2, "room_id": "main"}, "r1_p0_enter_c")
	check(bool(ent_c.get("ok", false)), "P0-1 setup: cid3 enters hid2/main", ent_c)

	var beach := _find_beach_swim_pair()
	check(not beach.is_empty(), "P0-1 setup: found ocean swim entry cell", beach)
	if not beach.is_empty():
		_place_resident_near_cell("clover", beach["land"] as Vector2i)
		var sw_cl := k.enter_water(beach["sea"] as Vector2i)
		check(bool(sw_cl.get("ok", false)) and k.swim_state.is_in_water(), "P0-1 Clover entered ocean swim cleanly", sw_cl)
		# Viewing indoor cid3 while Clover swims MUST NOT cancel Clover's swim or bind interior_walk!
		k.set_view_resident(cid3, true)
		check(
			k.interior_stage.is_active
			and not k.interior_stage.player_actor_placed
			and k.swim_state.is_in_water()
			and k.player_controller.interior_walk == null,
			"P0-1 viewing indoor resident preserves outdoor Clover's swim & mover without binding interior_walk"
		)
		# Exiting view-only stage back to Clover MUST NOT cancel Clover's swim!
		k.set_view_resident("clover", true)
		check(not k.interior_stage.is_active and k.swim_state.is_in_water(), "P0-1 exiting view-only stage preserves Clover's active ocean swim")
		k.force_land_from_swim()

	# With Clover outdoors (controlled_cid == "clover"), view cid3 in hid2/main:
	k.controlled_cid = "clover"
	k.set_view_resident(cid3, true)
	var bed_ent: Dictionary = k.interior_stage.get_furniture_entry("shared_bed_1") as Dictionary
	var bed_wp: Vector3 = bed_ent.get("world_pos", Vector3.ZERO) as Vector3
	var acts_view_only := k.resolve_world_actions({"ok": true, "indoor": true, "pos": bed_wp})
	check(acts_view_only.is_empty(), "P0-1 resolve_world_actions exposes ZERO indoor actions while outdoor Clover views hid2", acts_view_only)
	k._dispatch_rimworld_action({"kind": "indoor_furniture", "sub": "rest", "uid": "shared_bed_1", "immediate": true})
	check(k.villagers.life.mode == "awake" and k.villagers.life.bed.is_empty(), "P0-1 _dispatch_rimworld_action refuses to put outdoor Clover to sleep in viewed home")

	# P0-1 Hero gateway physical indoor guard decoupled from interior_stage:
	var rdy_cl_out_view_in: Dictionary = gw._require_hero_ready("clover", false)
	check(bool(rdy_cl_out_view_in.get("ok", false)), "P0-1 _require_hero_ready('clover', false) allows outdoor Clover while camera views hid2", rdy_cl_out_view_in)
	# P3-3 Clover outdoor label while viewing cid3 indoors must NOT say "在家中"
	check(k.get_resident_activity_label("clover") != "在家中", "P3-3 outdoor Clover label is NOT '在家中' while viewing cid3 indoors", k.get_resident_activity_label("clover"))

	k.set_view_resident("clover", true)
	var door1 := k.get_home_door_cell("home_clover")
	_place_resident_near_cell("clover", door1)
	var ent_cl := k.enter_player_home("main", "home_clover")
	check(bool(ent_cl.get("ok", false)), "P0-1 Clover enters home_clover/main", ent_cl)
	k.set_view_resident("starter_uchi", true)
	var rdy_cl_in_view_out: Dictionary = gw._require_hero_ready("clover", false)
	check(not bool(rdy_cl_in_view_out.get("ok", true)) and String(rdy_cl_in_view_out.get("reason", "")) == "must_be_outdoors", "P0-1 _require_hero_ready('clover', false) blocks indoor Clover while camera views outdoor partner", rdy_cl_in_view_out)
	# P3-3 Clover indoor label while viewing outdoor partner MUST say "在家中"
	check(k.get_resident_activity_label("clover") == "在家中", "P3-3 indoor Clover label says '在家中' even when camera views outdoor partner", k.get_resident_activity_label("clover"))
	k.set_view_resident("clover", true)
	k.exit_interior()

	# --- P1-1: Indoor residents blocked from ALL outdoor-only verbs & ocean entry ---
	var r_shake := submit(ag_c, "shake_tree", {"cx": 40, "cz": 40}, "r1_p1_shake")
	var r_wflw := submit(ag_c, "water_flower", {"cx": 41, "cz": 40}, "r1_p1_wflw")
	var r_wcrp := submit(ag_c, "water_crop", {"cx": 41, "cz": 40}, "r1_p1_wcrp")
	var r_pkp := submit(ag_c, "pickup", {"pid": "r1_drop_1"}, "r1_p1_pkp")
	var r_chop := submit(ag_c, "chop_tree", {"pid": "r1_tree_1"}, "r1_p1_chop")
	var r_ew_gw := submit(ag_c, "enter_water", {}, "r1_p1_ew")
	var r_ew_k := k.enter_water_for(cid3, beach.get("sea", Vector2i(-1, -1)) as Vector2i)
	check(not bool(r_shake.get("ok", true)) and String(r_shake.get("reason", "")) == "must_be_outdoors", "P1-1 indoor resident blocked from shake_tree", r_shake)
	check(not bool(r_wflw.get("ok", true)) and String(r_wflw.get("reason", "")) == "must_be_outdoors", "P1-1 indoor resident blocked from water_flower", r_wflw)
	check(not bool(r_wcrp.get("ok", true)) and String(r_wcrp.get("reason", "")) == "must_be_outdoors", "P1-1 indoor resident blocked from water_crop", r_wcrp)
	check(not bool(r_pkp.get("ok", true)) and String(r_pkp.get("reason", "")) == "must_be_outdoors", "P1-1 indoor resident blocked from pickup", r_pkp)
	check(not bool(r_chop.get("ok", true)) and String(r_chop.get("reason", "")) == "must_be_outdoors", "P1-1 indoor resident blocked from chop_tree", r_chop)
	check(not bool(r_ew_gw.get("ok", true)) and String(r_ew_gw.get("reason", "")) == "must_be_outdoors", "P1-1 indoor resident blocked from gateway enter_water", r_ew_gw)
	check(not bool(r_ew_k.get("ok", true)) and String(r_ew_k.get("reason", "")) == "in_interior" and not k.is_resident_swimming(cid3), "P1-1 direct enter_water_for rejects indoor resident with in_interior", r_ew_k)

	# --- P2-5: Non-hero indoor resident crafts DIY at own indoor workbench ---
	var r_craft := submit(ag_c, "craft_diy", {"recipe_id": "diy_flimsy_rod"}, "r1_p25_craft")
	check(bool(r_craft.get("ok", false)) and String(r_craft.get("output", "")) == "tool_flimsy_rod", "P2-5 non-hero indoor resident crafts DIY at own indoor workbench", r_craft)

	# --- P3-3: Non-hero indoor activity labels reflect indoor_world ---
	check(k.get_resident_activity_label(cid3) == "在家中", "P3-3 non-hero standing indoors reports '在家中'", k.get_resident_activity_label(cid3))
	var r_sit_c := submit(ag_c, "sit", {"uid": "own_chair_c"}, "r1_p33_sit")
	check(bool(r_sit_c.get("ok", false)) and k.get_resident_activity_label(cid3) == "正在坐下歇脚", "P3-3 non-hero seated indoors reports '正在坐下歇脚'", [r_sit_c, k.get_resident_activity_label(cid3)])
	var r_rd_c := submit(ag_c, "read_book", {"bookshelf_uid": "h2_bs_1", "seat_uid": "own_chair_c"}, "r1_p33_read")
	check(bool(r_rd_c.get("ok", false)) and k.get_resident_activity_label(cid3) == "正在读书", "P3-3 non-hero reading indoors reports '正在读书'", [r_rd_c, k.get_resident_activity_label(cid3)])

	# --- P2-2: Moving resident sitting on their OWN personal chair succeeds & vacates cleanly ---
	k._sync_all_home_runtime_occupied_uids()
	var mv_own_chair := k.housing.move_resident_home(k, "clover", cid3, "home_clover", true)
	check(
		bool(mv_own_chair.get("ok", false))
		and k.get_resident_home_id(cid3) == "home_clover"
		and not k.indoor_world.is_indoors(cid3)
		and k.indoor_world.get_slot_occupant(hid2, "main", "own_chair_c", 0).is_empty(),
		"P2-2 moving resident seated on own personal chair succeeds without item_occupied and vacates seat",
		mv_own_chair
	)
	# Move cid3 back to hid2 for remaining tests
	k.housing.move_resident_home(k, "clover", cid3, hid2, true)

	# --- P3-1: _exec_store_item enforces must_be_at_home for non-hero residents ---
	var st_out := submit(ag_c, "store_item", {"mode": "deposit", "slot": 0}, "r1_p31_out")
	check(not bool(st_out.get("ok", true)) and String(st_out.get("reason", "")) == "must_be_at_home", "P3-1 non-hero resident outdoors blocked from store_item with must_be_at_home", st_out)
	_place_resident_near_cell(cid3, door2)
	submit(ag_c, "enter_home", {"home_id": hid2, "room_id": "main"}, "r1_p31_in")
	var st_in := submit(ag_c, "store_item", {"mode": "deposit", "slot": 0}, "r1_p31_ok")
	check(bool(st_in.get("ok", false)), "P3-1 non-hero resident indoors in own home succeeds at store_item", st_in)

	# --- P1-2: Secondary-home indoor player interactions bind to active home + permission check ---
	# Case A: Empty secondary home hid3 (Clover can manage it)
	var ent_cl_h3 := k.enter_player_home("main", hid3)
	check(bool(ent_cl_h3.get("ok", false)), "P1-2 Clover enters empty secondary home hid3", ent_cl_h3)
	k.ui_root.open_decor_mode()
	check(k.ui_root.decor_ui.home == h3, "P1-2 open_decor_mode binds decor_ui.home to active secondary home hid3 (not home_clover)")
	k.ui_root.decor_ui.close_mode()
	var h1_st_before := k.home.storage_items.size()
	var h3_st_before := h3.storage_items.size()
	var pk_slot_wood := -1
	for ps in range(k.pockets.capacity):
		if String(k.pockets.get_slot(ps).get("id", "")) == "wood_normal":
			pk_slot_wood = ps
			break
	check(pk_slot_wood >= 0, "P1-2 found wood_normal in Clover pockets")
	k._on_home_deposit(pk_slot_wood)
	check(k.home.storage_items.size() == h1_st_before and h3.storage_items.size() == h3_st_before + 1, "P1-2 _on_home_deposit mutates hid3 (zero leak into home_clover)", [k.home.storage_items.size(), h3.storage_items.size()])
	var ceil_before_h3 := h3.is_ceiling_light_on("main")
	var ceil_before_h1 := k.home.is_ceiling_light_on("main")
	k._on_toggle_room_ceiling_light()
	check(h3.is_ceiling_light_on("main") != ceil_before_h3 and k.home.is_ceiling_light_on("main") == ceil_before_h1, "P1-2 _on_toggle_room_ceiling_light toggles hid3 only")
	var gyr_r := k.toggle_indoor_gyroid_mute_op("sec_gyr_1")
	check(bool(gyr_r.get("ok", false)) and bool(gyr_r.get("muted", false)), "P1-2 toggle_indoor_gyroid_mute_op works in secondary home hid3", gyr_r)
	k.home.set_runtime_occupied_uid("main", "same_uid_chair", true)
	check(k._can_show_indoor_stow_action("main", "same_uid_chair"), "P1-2 _can_show_indoor_stow_action checks active_h occupancy (home_clover occupancy never false-blocks hid3)")
	k.home.set_runtime_occupied_uid("main", "same_uid_chair", false)
	k.exit_interior()

	# Case B: Occupied secondary home hid2 (owned by cid3, not Clover) -> decor/renovation/upgrade blocked,
	# while Phase 2A shared homestead storage deposit succeeds cleanly with depositor provenance!
	k.enter_player_home("main", hid2)
	var h1_st_b2 := k.home.storage_items.size()
	var h2_st_b2 := h2.storage_items.size()
	k.ui_root.open_decor_mode()
	check(not k.ui_root.is_modal_open("decor_ui"), "P1-2 open_decor_mode blocks non-resident Clover in cid3's home hid2")
	k.ui_root.open_home("upgrade", hid2)
	check(not k.ui_root.is_modal_open("home_modal"), "P1-2 open_home('upgrade', hid2) blocks non-resident Clover in cid3's home hid2")
	k.ui_root.open_renovation("structure", hid2)
	check(not k.ui_root.is_modal_open("renovation_modal"), "P1-2 open_renovation blocks non-resident Clover in cid3's home hid2")
	k.pockets.add_item("stone", 2)
	var st_slot := -1
	for ps in range(k.pockets.capacity):
		if String(k.pockets.get_slot(ps).get("id", "")) == "stone":
			st_slot = ps
			break
	if st_slot >= 0:
		k._on_home_deposit(st_slot)
	check(k.home.storage_items.size() == h1_st_b2 and h2.storage_items.size() == h2_st_b2 + 1, "P1-2 Phase 2A shared storage allows Clover deposit into active hid2 without touching home_clover", [k.home.storage_items.size(), h2.storage_items.size()])
	k.exit_interior()

	# --- P1-3 & P2-4: Secondary-home renovation waking off-stage resident NEVER unseats awake Clover in home_clover, AND clears stale waypoints ---
	k.enter_player_home("main", "home_clover")
	var ch1_ent: Dictionary = k.interior_stage.get_furniture_entry("shared_chair_1") as Dictionary
	k._handle_indoor_furniture_interact({"kind": "indoor_furniture", "sub": "sit", "uid": "shared_chair_1", "item_id": "furn_wooden_chair", "seat_hint": ch1_ent.get("world_pos", Vector3.ZERO)})
	check(k._indoor_seated and k.indoor_world.get_slot_occupant("home_clover", "main", "shared_chair_1", 0) == "clover", "P1-3 setup: Clover seated in home_clover/main")

	# Move cid3 into hid2/back, set stale waypoints & put cid3 to sleep on back_bed_1
	var sw_bk := submit(ag_c, "go_room", {"room_id": "back"}, "r1_p13_goback")
	check(bool(sw_bk.get("ok", false)), "P1-3 setup: cid3 enters hid2/back", sw_bk)
	var rec_c_bk := k.indoor_world._presence[cid3] as Dictionary
	rec_c_bk["waypoints"] = [Vector3(2.0, 0.0, -2.0)]
	rec_c_bk["wp_idx"] = 0
	rec_c_bk["pending_arrival"] = {"kind": "sit", "uid": "back_bed_1"}
	rec_c_bk["activity"] = "walk"
	k.indoor_world._presence[cid3] = rec_c_bk
	var sl_bk := submit(ag_c, "set_rest", {"mode": "sleep", "bed_uid": "back_bed_1"}, "r1_p13_slbk")
	check(bool(sl_bk.get("ok", false)), "P1-3 setup: cid3 sleeping on back_bed_1 in hid2/back", sl_bk)
	# Re-seed stale waypoint after sit_for to verify P2-4 clearing during room removal!
	rec_c_bk = k.indoor_world._presence[cid3] as Dictionary
	rec_c_bk["waypoints"] = [Vector3(2.0, 0.0, -2.0)]
	rec_c_bk["pending_arrival"] = {"kind": "sit"}
	k.indoor_world._presence[cid3] = rec_c_bk

	# Renovate hid2 to remove "back" room & deliver!
	var bp_rm_bk := h2.get_effective_blueprint()
	(bp_rm_bk["rooms"] as Dictionary).erase("back")
	bp_rm_bk["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_rm_bk["rooms"] as Dictionary).keys())
	var cr_rm := k.renovation_create_project_op("拆除后室", bp_rm_bk, Vector2i(-999, -999), null, hid2)
	check(bool(cr_rm.get("ok", false)), "P1-3 created back-removal project on hid2", cr_rm)
	var req_rm: Dictionary = h2.renovation.active_project.get("required_materials", {}) as Dictionary
	k.session.commit_op("system", "r1_mats_rm", func() -> Dictionary:
		for mk in req_rm.keys():
			if int(req_rm[mk]) > 0:
				k.pockets.add_item(String(mk), int(req_rm[mk]))
		return {"ok": true}
	)
	for mk in req_rm.keys():
		if int(req_rm[mk]) > 0:
			k.renovation_deposit_materials_op(String(mk), int(req_rm[mk]), hid2, "clover")
	var st_rm := k.renovation_start_construction_op(String(h2.renovation.active_project.get("quote_hash", "")), false, hid2, "clover")
	check(bool(st_rm.get("ok", false)), "P1-3 started construction on hid2", st_rm)
	var fin_rm := int(h2.renovation.active_project.get("finish_utc", 0))
	k.clock.advance_simulated_seconds(maxi(60, fin_rm - k.clock.get_effective_utc_sec() + 60))
	var deliv_rm := k.check_and_deliver_house_renovation(hid2)
	check(bool(deliv_rm.get("delivered", false)), "P1-3 delivered back-room removal on hid2", deliv_rm)
	var bd_c_after := k.get_resident_body(cid3)
	var rec_c_after := k.indoor_world.get_presence(cid3)
	check(
		bd_c_after.mode == "awake" and bd_c_after.bed.is_empty()
		and k._indoor_seated
		and k.indoor_world.get_slot_occupant("home_clover", "main", "shared_chair_1", 0) == "clover",
		"P1-3 waking cid3 in hid2 NEVER interrupts or unseats awake Clover in home_clover!",
		{"clover_seated": k._indoor_seated, "occ_h1": k.indoor_world.get_slot_occupant("home_clover", "main", "shared_chair_1", 0), "c_mode": bd_c_after.mode}
	)
	check(
		String(rec_c_after.get("room_id", "")) == "main"
		and (rec_c_after.get("waypoints", []) as Array).is_empty()
		and int(rec_c_after.get("wp_idx", -1)) == 0
		and (rec_c_after.get("pending_arrival", {}) as Dictionary).is_empty(),
		"P2-4 reconcile_home_after_mutation cleared stale waypoints, wp_idx & pending_arrival on room removal",
		rec_c_after
	)
	k.exit_interior()

	# --- P1-6: build_new_home_op(..., move_resident_cid) releases 4-tuple bed occupancy cleanly ---
	var sl_p16 := submit(ag_c, "set_rest", {"mode": "sleep", "bed_uid": "shared_bed_1"}, "r1_p16_sl")
	check(bool(sl_p16.get("ok", false)) and k.indoor_world.get_slot_occupant(hid2, "main", "shared_bed_1", 0) == cid3, "P1-6 setup: cid3 sleeping on shared_bed_1 in hid2", sl_p16)
	var site4 := _find_new_home_site(0, [k.onboarding.player_tent_cell, site2])
	var b4 := k.build_new_home_op(site4, 0, cid3, "海风长名居所第4号")
	check(bool(b4.get("ok", false)), "P1-6 build_new_home_op moved sleeping cid3 into new home", b4)
	var hid4 := String(b4.get("home_id", ""))
	check(
		k.get_resident_home_id(cid3) == hid4
		and k.indoor_world.get_slot_occupant(hid2, "main", "shared_bed_1", 0).is_empty()
		and not k.indoor_world.is_indoors(cid3)
		and k.get_resident_body(cid3).mode == "awake",
		"P1-6 build_new_home_op cleanly released 4-tuple bed occupancy & indoor_world presence in old home"
	)
	# Move cid3 back to hid2
	k.housing.move_resident_home(k, "clover", cid3, hid2, true)

	# --- P1-4: observe_renovation privacy filter + P2-3: renovation_withdraw_escrow_op residence permission ---
	var bp_h1_p := k.home.get_effective_blueprint()
	(bp_h1_p["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
	bp_h1_p["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_h1_p["rooms"] as Dictionary).keys())
	var q_h1_p := k.home.renovation.quote_blueprint(bp_h1_p, k.home, k.tile_map, k.onboarding, k.db)
	var pref_h1_p := Vector2i(-999, -999)
	if not bool(q_h1_p.get("ok", false)) and (q_h1_p.get("suggested_origin", []) as Array).size() >= 2:
		var sgh1: Array = q_h1_p["suggested_origin"] as Array
		pref_h1_p = Vector2i(int(sgh1[0]), int(sgh1[1]))
	var cr_h1_p := k.renovation_create_project_op("主宅扩建隐私测", bp_h1_p, pref_h1_p, null, "home_clover")
	check(bool(cr_h1_p.get("ok", false)), "P1-4 created privacy test project on home_clover", cr_h1_p)
	k.session.commit_op("system", "r1_seed_priv_h1", func() -> Dictionary:
		k.home.loan_balance = 12345
		k.home.renovation.owned_building_materials["wood_hard"] = 7
		k.home.renovation.temp_escrow_items.append({"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {}})
		return {"ok": true}
	)
	var obs_priv_other := submit(ag_c, "renovation", {"op": "observe_renovation", "home_id": "home_clover"}, "r1_p14_other")
	var ren_other: Dictionary = obs_priv_other.get("renovation", {}) as Dictionary
	var ap_other: Dictionary = ren_other.get("active_project", {}) as Dictionary
	check(
		bool(obs_priv_other.get("ok", false))
		and not ren_other.has("loan_balance")
		and not ren_other.has("owned_building_materials")
		and not ren_other.has("storage_capacity")
		and not ren_other.has("storage_used")
		and not ren_other.has("temp_escrow_count")
		and not ren_other.has("room_drafts")
		and not ap_other.has("refundable_bells_by_cid")
		and not ap_other.has("procurement_orders"),
		"P1-4 observe_renovation strips ALL private finances & ledgers for non-residents",
		ren_other
	)
	# Co-fund 500G from cid3 -> cid3 sees ONLY own my_refundable_bells, still zero private fields!
	submit(ag_c, "renovation", {"op": "deposit_funds", "home_id": "home_clover", "amount": 500}, "r1_p14_fund")
	var obs_cofund := submit(ag_c, "renovation", {"op": "observe_renovation", "home_id": "home_clover"}, "r1_p14_cof")
	var ren_cof: Dictionary = obs_cofund.get("renovation", {}) as Dictionary
	var ap_cof: Dictionary = ren_cof.get("active_project", {}) as Dictionary
	check(
		int(ap_cof.get("my_refundable_bells", 0)) == 500
		and not ren_cof.has("loan_balance")
		and not ap_cof.has("refundable_bells_by_cid"),
		"P1-4 co-funder sees only own my_refundable_bells without leaking private ledgers",
		ap_cof
	)
	var obs_priv_self := submit(ag_a, "renovation", {"op": "observe_renovation", "home_id": "home_clover"}, "r1_p14_self")
	check(int((obs_priv_self.get("renovation", {}) as Dictionary).get("loan_balance", 0)) == 12345, "P1-4 resident Clover sees own home private loan_balance", obs_priv_self)

	# P2-3: non-resident cid3 blocked from withdrawing home_clover's escrow
	var esc_n_before := k.home.renovation.temp_escrow_items.size()
	var wd_denied := k.renovation_withdraw_escrow_op(0, false, "home_clover", cid3)
	check(not bool(wd_denied.get("ok", true)) and String(wd_denied.get("reason", "")) == "not_home_resident" and k.home.renovation.temp_escrow_items.size() == esc_n_before, "P2-3 renovation_withdraw_escrow_op rejects non-resident cid3", wd_denied)
	var wd_ok := k.renovation_withdraw_escrow_op(0, true, "home_clover", "clover")
	check(bool(wd_ok.get("ok", false)) and k.home.renovation.temp_escrow_items.size() == esc_n_before - 1, "P2-3 resident Clover withdraws own home escrow cleanly", wd_ok)
	k.renovation_cancel_project_op("home_clover")

	# --- P1-7: Sleeping (outdoor) and swimming residents blocked from renovation / home_invite / home_respond / move_home ---
	var inv_p17 := submit(ag_a, "home_invite", {"target": cid3, "home_id": "home_clover"}, "r1_p17_inv_setup")
	var inv_id_p17 := String(inv_p17.get("invite_id", ""))
	# Put cid3 to sleep OUTDOORS (home_rest == false)
	k.session.commit_op("system", "r1_p17_sleep_out", func() -> Dictionary:
		return k.get_resident_body(cid3).change_rest(k, "sleep", false, {}, cid3)
	)
	var sl_ren := submit(ag_c, "renovation", {"op": "deposit_funds", "home_id": hid2, "amount": 100}, "r1_p17_sl_ren")
	var sl_inv := submit(ag_c, "home_invite", {"target": "starter_uchi", "home_id": hid2}, "r1_p17_sl_inv")
	var sl_rsp := submit(ag_c, "home_respond", {"invite_id": inv_id_p17, "accept": true}, "r1_p17_sl_rsp")
	var sl_mov := submit(ag_c, "move_home", {"home_id": "home_clover"}, "r1_p17_sl_mov")
	var sl_mov_ov := k.housing.move_resident_home(k, "clover", cid3, "home_clover", true)
	check(not bool(sl_ren.get("ok", true)) and String(sl_ren.get("reason", "")) == "sleeping", "P1-7 outdoor sleeping resident blocked from renovation", sl_ren)
	check(not bool(sl_inv.get("ok", true)) and String(sl_inv.get("reason", "")) == "sleeping", "P1-7 outdoor sleeping resident blocked from home_invite", sl_inv)
	check(not bool(sl_rsp.get("ok", true)) and String(sl_rsp.get("reason", "")) == "sleeping", "P1-7 outdoor sleeping resident blocked from home_respond", sl_rsp)
	check(not bool(sl_mov.get("ok", true)) and String(sl_mov.get("reason", "")) == "sleeping", "P1-7 outdoor sleeping resident blocked from move_home", sl_mov)
	check(not bool(sl_mov_ov.get("ok", true)) and String(sl_mov_ov.get("reason", "")) == "sleeping", "P1-7 move_resident_home rejects outdoor sleeping even with player_override", sl_mov_ov)
	k.session.commit_op("system", "r1_p17_wake_c", func() -> Dictionary:
		return k.get_resident_body(cid3).change_rest(k, "awake", false, {}, cid3)
	)
	# Put cid3 swimming in ocean
	if not beach.is_empty():
		_place_resident_near_cell(cid3, beach["land"] as Vector2i)
		var sw_c := k.enter_water_for(cid3, beach["sea"] as Vector2i)
		check(bool(sw_c.get("ok", false)) and k.is_resident_swimming(cid3), "P1-7 setup: cid3 swimming in ocean", sw_c)
		var sw_ren := submit(ag_c, "renovation", {"op": "deposit_funds", "home_id": hid2, "amount": 100}, "r1_p17_sw_ren")
		var sw_inv := submit(ag_c, "home_invite", {"target": "starter_uchi", "home_id": hid2}, "r1_p17_sw_inv")
		var sw_rsp := submit(ag_c, "home_respond", {"invite_id": inv_id_p17, "accept": true}, "r1_p17_sw_rsp")
		var sw_mov := submit(ag_c, "move_home", {"home_id": "home_clover"}, "r1_p17_sw_mov")
		check(not bool(sw_ren.get("ok", true)) and String(sw_ren.get("reason", "")) == "in_water", "P1-7 swimming resident blocked from renovation", sw_ren)
		check(not bool(sw_inv.get("ok", true)) and String(sw_inv.get("reason", "")) == "in_water", "P1-7 swimming resident blocked from home_invite", sw_inv)
		check(not bool(sw_rsp.get("ok", true)) and String(sw_rsp.get("reason", "")) == "in_water", "P1-7 swimming resident blocked from home_respond", sw_rsp)
		check(not bool(sw_mov.get("ok", true)) and String(sw_mov.get("reason", "")) == "in_water", "P1-7 swimming resident blocked from move_home", sw_mov)
		k.force_land_all_non_hero_swims()

	# --- P2-8: Multi-home settle_boat_deliveries shares 24-slot boat cap & accumulates delivery summary ---
	var bp_b1 := k.home.get_effective_blueprint()
	(bp_b1["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
	bp_b1["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_b1["rooms"] as Dictionary).keys())
	var q_b1 := k.home.renovation.quote_blueprint(bp_b1, k.home, k.tile_map, k.onboarding, k.db)
	var pref_b1 := Vector2i(-999, -999)
	if not bool(q_b1.get("ok", false)) and (q_b1.get("suggested_origin", []) as Array).size() >= 2:
		var sg1: Array = q_b1["suggested_origin"] as Array
		pref_b1 = Vector2i(int(sg1[0]), int(sg1[1]))
	var cr_b1 := k.renovation_create_project_op("船运测试1", bp_b1, pref_b1, null, "home_clover")
	var bp_b2 := h2.get_effective_blueprint()
	(bp_b2["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
	bp_b2["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_b2["rooms"] as Dictionary).keys())
	var q_b2 := h2.renovation.quote_blueprint(bp_b2, h2, k.tile_map, k.onboarding, k.db)
	var pref_b2 := Vector2i(-999, -999)
	if not bool(q_b2.get("ok", false)) and (q_b2.get("suggested_origin", []) as Array).size() >= 2:
		var sg2: Array = q_b2["suggested_origin"] as Array
		pref_b2 = Vector2i(int(sg2[0]), int(sg2[1]))
	var cr_b2 := k.renovation_create_project_op("船运测试2", bp_b2, pref_b2, null, hid2)
	check(bool(cr_b1.get("ok", false)) and bool(cr_b2.get("ok", false)), "P2-8 created boat projects on home_clover and hid2", [cr_b1, cr_b2])
	var cur_dk := k.clock.get_current_day_key()
	var next_dk := cur_dk + 1
	# Seed 16 cabin slots already booked on next_dk (so only 24 - 16 = 8 free slots on boat!)
	var p28_r := k.session.commit_op("system", "r1_p28_orders", func() -> Dictionary:
		k.home.renovation.last_boat_settled_day = cur_dk
		h2.renovation.last_boat_settled_day = cur_dk
		k.home.renovation.active_project["procurement_orders"] = [{
			"id": "ord_h1", "item_id": "wood_hard", "qty_ordered": 6, "qty_delivered": 0, "refunded_qty": 0,
			"unit_price": int(IsleHouseBlueprintRef.MATERIAL_UNIT_PRICE_G["wood_hard"]),
			"next_due_day": next_dk, "payer_cid": "clover",
		}]
		h2.renovation.active_project["procurement_orders"] = [{
			"id": "ord_h2", "item_id": "stone", "qty_ordered": 6, "qty_delivered": 0, "refunded_qty": 0,
			"unit_price": int(IsleHouseBlueprintRef.MATERIAL_UNIT_PRICE_G["stone"]),
			"next_due_day": next_dk, "payer_cid": cid3,
		}]
		k.villagers.cabin.inbound.clear()
		k.villagers.cabin.quantities.clear()
		k.villagers.cabin.orders.clear()
		k.villagers.cabin.request_stock("tool_flimsy_rod", cur_dk, 16)
		return {"ok": true}
	)
	check(bool(p28_r.get("ok", false)), "P2-8 r1_p28_orders committed cleanly", p28_r)
	k.clock.advance_simulated_seconds(86400)
	var ro_r := k.check_and_apply_day_rollover(false)
	var ro_sum: Dictionary = ro_r.get("summary", {}) as Dictionary
	var ren_deliv_map: Dictionary = ro_sum.get("renovation_materials_delivered", {}) as Dictionary
	var h1_deliv := int(ren_deliv_map.get("wood_hard", 0))
	var h2_deliv := int(ren_deliv_map.get("stone", 0))
	check(
		h1_deliv == 6 and h2_deliv == 2 and (16 + h1_deliv + h2_deliv) <= 24,
		"P2-8 multi-home boat deliveries share 24-slot cap (16 cabin + 6 h1 + 2 h2 == 24) and merge summary additively!",
		{"ren_deliv": ren_deliv_map, "ro_r": ro_r, "cur_dk": cur_dk, "hw_dk": k.clock.high_water_day_key, "now_dk": k.clock.get_current_day_key()}
	)
	k.renovation_cancel_project_op("home_clover")
	k.renovation_cancel_project_op(hid2)

	# --- P2-9: Secondary-home food freshness decays, RenovationModal binds target home, Clover move updates AgentScene ---
	var fresh_apple := {"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": IsleFoodEcologyRef.make_fresh_meta("fruit_apple", 1, k.db)}
	var orig_fresh_u := int(((fresh_apple["meta"] as Dictionary)["fresh_u"] as Array)[0])
	k.session.commit_op("system", "r1_p29_food", func() -> Dictionary:
		h2.storage_items.append(fresh_apple.duplicate(true))
		return {"ok": true}
	)
	check(k._has_any_perishable_food(), "P2-9 _has_any_perishable_food detects perishable food in secondary home hid2")
	k._freshness_tick_acc = 0.0
	k._tick_running_food_freshness(20.0)
	var after_fresh_u := -1
	for sit_v in h2.storage_items:
		if String((sit_v as Dictionary).get("id", "")) == "fruit_apple":
			var md_a: Dictionary = (sit_v as Dictionary).get("meta", {}) as Dictionary
			if md_a.get("fresh_u") is Array and not (md_a["fresh_u"] as Array).is_empty():
				after_fresh_u = int((md_a["fresh_u"] as Array)[0])
	check(after_fresh_u >= 0 and after_fresh_u < orig_fresh_u, "P2-9 _tick_running_food_freshness decays food inside secondary home hid2", [orig_fresh_u, after_fresh_u])

	# Renovation modal binds hid2 cleanly
	var rm = k.ui_root.renovation_modal
	rm.open_modal("structure", hid2)
	check(rm._resolve_bound_home_id() == hid2 and rm._resolve_bound_home() == h2, "P2-9 IsleHouseRenovationModal binds target secondary home hid2")
	rm.close_modal()

	# Move Clover to hid2 -> AgentScene reflects hid2's rooms (not hardcoded home_clover)
	k.session.commit_op("system", "r1_p29_h2_left", func() -> Dictionary:
		var bp_l := h2.get_effective_blueprint()
		(bp_l["rooms"] as Dictionary)["left"] = {"width_m": 12.0, "depth_m": 9.0}
		bp_l["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_l["rooms"] as Dictionary).keys())
		h2.renovation.current_blueprint = bp_l
		h2.renovation.blueprint_rev = maxi(1, h2.renovation.blueprint_rev + 1)
		h2.renovation.invalidate_cache()
		h2.rooms["left"] = {"theme": "oak_warm", "items": []}
		return {"ok": true}
	)
	k.housing.move_resident_home(k, "clover", "clover", hid2, true)
	var sc_cl_moved: Dictionary = IsleAgentSceneRef.snapshot(k, "clover", {}, k.clock.get_datetime())
	check((sc_cl_moved.get("home_rooms", []) as Array).has("left"), "P2-9 AgentScene resolves Clover's moved home hid2 (sees 'left' room)", sc_cl_moved.get("home_rooms", []))
	k.housing.move_resident_home(k, "clover", "clover", "home_clover", true)

	# --- P2-6: IsleVillagerModal move-home picker exposes ALL >3 homes via pagination with 0 truncation & 0 overlap ---
	var site5 := _find_new_home_site(0)
	var b5 := k.build_new_home_op(site5, 0, "", "青岚观潮别院第5号")
	var site6 := _find_new_home_site(0)
	var b6 := k.build_new_home_op(site6, 0, "", "松影林间木屋第6号")
	check(bool(b5.get("ok", false)) and bool(b6.get("ok", false)), "P2-6 built 6 homes total for move-picker test", [b5, b6])
	var vm = k.ui_root.villager_modal
	vm.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	var elig_c: Array = vm._eligible_move_homes(cid3)
	check(elig_c.size() >= 5, "P2-6 cid3 has >=5 eligible move destinations", elig_c)
	for vp_sz in [Vector2(1320, 828), Vector2(540, 360)]:
		vm.open_modal(cid3)
		vm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		vm.position = Vector2.ZERO
		vm.size = vp_sz
		vm._layout_dirty = true
		vm._compute_layout()
		vm.queue_redraw()
		await process_frame
		await process_frame
		# Open move-home picker!
		vm._gui_input(_click(vm._move_home_rect.get_center()))
		var seen_hids: Dictionary = {}
		var any_trunc := []
		var any_ov := false
		var all_inside := true
		for pg_guard in range(6):
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "r1_p26_%dx%d_p%d" % [int(vp_sz.x), int(vp_sz.y), pg_guard]
			M.truncation_audit_enabled = true
			vm.queue_redraw()
			await process_frame
			await process_frame
			M.truncation_audit_enabled = false
			for thit in M.truncation_audit_hits:
				any_trunc.append(thit)
			M.truncation_audit_hits.clear()
			var p_rects: Array[Rect2] = [vm._move_home_rect, vm._move_prev_rect, vm._move_next_rect]
			for mch in vm._move_choice_hits:
				seen_hids[String(mch["home_id"])] = true
				p_rects.append(mch["rect"] as Rect2)
			for i in range(p_rects.size()):
				var ri := p_rects[i]
				if not ri.has_area():
					continue
				if not vm._lcd_rect.grow(1.0).encloses(ri):
					all_inside = false
				for j in range(i + 1, p_rects.size()):
					if p_rects[j].has_area() and ri.grow(-0.5).intersects(p_rects[j].grow(-0.5)):
						any_ov = true
			if seen_hids.size() >= elig_c.size() or not vm._move_next_rect.has_area():
				break
			vm._gui_input(_click(vm._move_next_rect.get_center()))
		check(
			seen_hids.size() == elig_c.size() and any_trunc.is_empty() and not any_ov and all_inside,
			"P2-6 move-home picker reaches ALL %d homes at %dx%d with 0 truncation & 0 overlap" % [elig_c.size(), int(vp_sz.x), int(vp_sz.y)],
			{"seen": seen_hids.size(), "elig": elig_c.size(), "trunc": any_trunc, "ov": any_ov, "inside": all_inside}
		)
		vm.close_modal(true)

	# --- P3-2: IsleAgentVision.clear unconditionally resets own_world_3d & world_3d ---
	var vis = gw.vision
	var vp_v := SubViewport.new()
	vp_v.own_world_3d = true
	vp_v.world_3d = World3D.new()
	check(vp_v.own_world_3d and vp_v.world_3d != null, "P3-2 setup: viewport has isolated own_world_3d")
	# Simulate mid-job mode flip where job.isolated_world == false on an isolated viewport
	vis._requests[cid3] = {"ticket": "flip_t", "viewport": vp_v, "isolated_world": false}
	vis.clear(cid3)
	check(not vp_v.own_world_3d and vp_v.world_3d == null, "P3-2 IsleAgentVision.clear unconditionally resets own_world_3d=false & world_3d=null")
	vp_v.free()

	# Release leases before tamper tests
	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())

	# --- P1-5 & P2-1: All 6 v9 save-tamper invariants fail closed (read_only == true) ---
	var clean_world: Dictionary = k.session.export_world_dict()
	await _close_k()

	# P1-5a: unknown contributor in refundable_bells_by_cid
	var t_p15a: Dictionary = clean_world.duplicate(true)
	var h1_d := (((((t_p15a["modules"] as Dictionary)["homes"] as Dictionary)["by_id"] as Dictionary)["home_clover"] as Dictionary)["home"] as Dictionary)
	var r1_d := (h1_d.get("renovation", {}) as Dictionary).duplicate(true)
	r1_d["active_project"] = {
		"id": "proj_tamper_1", "title": "篡改", "status": "preparing", "author": "clover",
		"blueprint": IsleHouseBlueprintRef.default_blueprint_for_stage(1, "terracotta"),
		"fee_bells": 2000, "reserve_bells": 1000, "min_loan_down_payment": 600,
		"refundable_bells_by_cid": {"ghost_999": 1000},
		"required_materials": {}, "reserve_materials": {}, "procurement_orders": [],
		"duration_sec": 60, "quote_hash": "abc",
	}
	h1_d["renovation"] = r1_d
	var td_p15a := base_dir.path_join("r1_t_p15a")
	_write_slot_envelope(td_p15a, "t_p15a", t_p15a)
	_open_p4("t_p15a", td_p15a)
	check(k.session.read_only, "P1-5 tampered refundable_bells_by_cid unknown cid fails closed (read_only=true)")
	await _close_k()

	# P1-5b: unknown payer_cid in procurement_orders
	var t_p15b: Dictionary = clean_world.duplicate(true)
	var h1_db := (((((t_p15b["modules"] as Dictionary)["homes"] as Dictionary)["by_id"] as Dictionary)["home_clover"] as Dictionary)["home"] as Dictionary)
	var r1_db := (h1_db.get("renovation", {}) as Dictionary).duplicate(true)
	r1_db["active_project"] = {
		"id": "proj_tamper_2", "title": "篡改", "status": "preparing", "author": "clover",
		"blueprint": IsleHouseBlueprintRef.default_blueprint_for_stage(1, "terracotta"),
		"fee_bells": 2000, "reserve_bells": 0, "min_loan_down_payment": 600,
		"refundable_bells_by_cid": {},
		"required_materials": {"wood_hard": 4}, "reserve_materials": {},
		"procurement_orders": [{
			"id": "ord_t", "item_id": "wood_hard", "qty_ordered": 2, "qty_delivered": 0, "refunded_qty": 0,
			"unit_price": int(IsleHouseBlueprintRef.MATERIAL_UNIT_PRICE_G["wood_hard"]),
			"next_due_day": 10, "payer_cid": "ghost_888",
		}],
		"duration_sec": 60, "quote_hash": "abc",
	}
	h1_db["renovation"] = r1_db
	var td_p15b := base_dir.path_join("r1_t_p15b")
	_write_slot_envelope(td_p15b, "t_p15b", t_p15b)
	_open_p4("t_p15b", td_p15b)
	check(k.session.read_only, "P1-5 tampered procurement_orders[].payer_cid unknown cid fails closed (read_only=true)")
	await _close_k()

	# P2-1a: ordinary resident tampered into home_partner_cabin
	var t_p21a: Dictionary = clean_world.duplicate(true)
	((((t_p21a["modules"] as Dictionary)["residents"] as Dictionary)["by_id"] as Dictionary)[cid3] as Dictionary)["home_id"] = "home_partner_cabin"
	var td_p21a := base_dir.path_join("r1_t_p21a")
	_write_slot_envelope(td_p21a, "t_p21a", t_p21a)
	_open_p4("t_p21a", td_p21a)
	check(k.session.read_only, "P2-1 ordinary resident in home_partner_cabin fails closed (read_only=true)")
	await _close_k()

	# P2-1b: mismatched tile_map.placements[pid2].home_id != hid2
	var t_p21b: Dictionary = clean_world.duplicate(true)
	((((t_p21b["modules"] as Dictionary)["tile_map"] as Dictionary)["placements"] as Dictionary)[pid2] as Dictionary)["home_id"] = "home_clover"
	var td_p21b := base_dir.path_join("r1_t_p21b")
	_write_slot_envelope(td_p21b, "t_p21b", t_p21b)
	_open_p4("t_p21b", td_p21b)
	check(k.session.read_only, "P2-1 mismatched placement.home_id fails closed (read_only=true)")
	await _close_k()

	# P2-1c: dangling body.bed.home_id
	var t_p21c: Dictionary = clean_world.duplicate(true)
	var bd_t: Dictionary = ((((t_p21c["modules"] as Dictionary)["residents"] as Dictionary)["by_id"] as Dictionary)[cid3] as Dictionary).get("body", {}) as Dictionary
	bd_t["mode"] = "sleep"
	bd_t["home_rest"] = true
	bd_t["bed"] = {"home_id": "home_ghost_99", "room": "main", "uid": "shared_bed_1", "slot": 0}
	((((t_p21c["modules"] as Dictionary)["residents"] as Dictionary)["by_id"] as Dictionary)[cid3] as Dictionary)["body"] = bd_t
	var td_p21c := base_dir.path_join("r1_t_p21c")
	_write_slot_envelope(td_p21c, "t_p21c", t_p21c)
	_open_p4("t_p21c", td_p21c)
	check(k.session.read_only, "P2-1 dangling body.bed.home_id fails closed (read_only=true)")
	await _close_k()

	# P2-1d: home_clover tampered to kind="partner_cabin"
	var t_p21d: Dictionary = clean_world.duplicate(true)
	var hc_row: Dictionary = ((((t_p21d["modules"] as Dictionary)["homes"] as Dictionary)["by_id"] as Dictionary)["home_clover"] as Dictionary)
	hc_row["kind"] = "partner_cabin"
	hc_row["cabin_pending"] = false
	hc_row.erase("home")
	var hs_unit := IsleHomesStoreRef.new()
	hs_unit.import_state((t_p21d["modules"] as Dictionary)["homes"] as Dictionary)
	check(not hs_unit.validate_state().is_empty(), "P2-1 IsleHomesStore.validate_state rejects home_clover with kind='partner_cabin'", hs_unit.validate_state())
	var td_p21d := base_dir.path_join("r1_t_p21d")
	_write_slot_envelope(td_p21d, "t_p21d", t_p21d)
	_open_p4("t_p21d", td_p21d)
	check(k.session.read_only, "P2-1 tampered home_clover kind='partner_cabin' fails closed (read_only=true)")
	await _close_k()


# =============================================================================
# 12. Round 2 Adversarial Regression Suite (ALL 13 Findings)
# =============================================================================
func _sync_obs(cd: Dictionary, cid: String) -> Dictionary:
	var gw := k.resident_gateway
	var obs: Dictionary = gw._handle_observe(cid)
	if not (cd.get("observed_control_gen") is Dictionary):
		cd["observed_control_gen"] = {}
	(cd["observed_control_gen"] as Dictionary)[cid] = gw._get_resident_control_gen(cid)
	return obs


func _check_12_round2_adversarial_regressions() -> void:
	var slot_dir := base_dir.path_join("r2_reg")
	var boot_r := _open_p4("p4_r2_reg", slot_dir)
	check(bool(boot_r.get("ok", false)), "R2-boot fresh ocean island slot for Round 2 regressions", boot_r)
	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	var site1 := k._find_pitch_tent_site_near_player()
	if site1.x < 0:
		site1 = IsleOnboardingRef.find_starter_site(k.tile_map)
	check(site1.x >= 0 and k._do_pitch_tent(site1), "R2-setup pitched hero tent on ocean island")
	await physics_frame
	await physics_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	var cr3 := k.create_resident("阿青", _sample_recipe(616), "classic", "home_clover")
	check(bool(cr3.get("ok", false)), "R2-setup created resident cid3", cr3)
	var cid3 := String(cr3.get("char_id", ""))
	k.island_eval.island_designer_unlocked = true

	# Upgrade home_clover to stage 1 and build stage-2 secondary home hid2 for cid3!
	var h1 := k.get_home_by_id("home_clover")
	k.session.commit_op("system", "r2_prep_h1", func() -> Dictionary:
		k.onboarding.unlock_app("designer")
		k.onboarding.relocation_paid = true
		var u1 := h1.request_house_upgrade(k.onboarding, false, k.tile_map, k.nook_miles)
		if bool(u1.get("ok", false)):
			h1.complete_pending_upgrade(k.tile_map, k.nook_miles, k.db)
		h1.rooms["main"]["items"] = [
			{"id": "camp_cot", "uid": "h1_cot_1", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {}},
			{"id": "furn_desk_lamp", "uid": "h1_lamp_1", "x2": 4, "z2": -2, "rot": 0, "variant": "", "meta": {}},
		]
		h1.rooms["main"]["lamps"] = {"h1_lamp_1": true}
		h1.storage_items.append({"id": "wood_normal", "qty": 10, "durability": 0, "variant": "", "meta": {}})
		k.wallet.abd_bells = 300000
		k.get_resident_wallet("starter_uchi").abd_bells = 200000
		k.get_resident_wallet(cid3).abd_bells = 200000
		k.get_resident_pockets(cid3).add_item("wood_normal", 5)
		k.get_resident_pockets(cid3).add_item("fruit_apple", 2)
		var cl3 := k.get_resident_closet(cid3)
		if cl3 != null:
			if not cl3.bootstrapped:
				cl3.bootstrap_from_recipe(k.get_resident_recipe(cid3), true)
			cl3.grant_garment("wetsuit_stripe", 0)
			cl3.equip_garment("outfit", "wetsuit_stripe", 0)
		return {"ok": true}
	)
	var site2 := _find_new_home_site(2, [k.onboarding.player_tent_cell])
	var b2 := k.build_new_home_op(site2, 2, cid3, "海风别墅")
	check(bool(b2.get("ok", false)), "R2 setup: built stage-2 hid2 and moved cid3 in", b2)
	var hid2 := String(b2.get("home_id", ""))
	var h2 := k.get_home_by_id(hid2)
	k.session.commit_op("system", "r2_prep_h2", func() -> Dictionary:
		h2.rooms["main"]["items"] = [
			{"id": "furn_wooden_chair", "uid": "h2_chair_1", "x2": -4, "z2": 0, "rot": 0, "variant": "", "meta": {}},
			{"id": "camp_cot", "uid": "h2_bed_1", "x2": 4, "z2": -3, "rot": 0, "variant": "", "meta": {}},
			{"id": "furn_desk_lamp", "uid": "h2_lamp_1", "x2": -5, "z2": -4, "rot": 0, "variant": "", "meta": {}},
			{"id": "furn_wooden_chest", "uid": "h2_chest_1", "x2": 5, "z2": 2, "rot": 0, "variant": "", "meta": {}},
			{"id": "furn_retro_fridge", "uid": "h2_fridge_1", "x2": -6, "z2": 2, "rot": 0, "variant": "", "meta": {}},
		]
		h2.rooms["main"]["lamps"] = {"h2_lamp_1": true}
		if not h2.rooms.has("back"):
			var bp2 := h2.get_effective_blueprint()
			(bp2["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
			bp2["connections"] = IsleHouseBlueprintRef.build_default_connections((bp2["rooms"] as Dictionary).keys())
			h2.renovation.current_blueprint = bp2
			h2.renovation.blueprint_rev = maxi(1, h2.renovation.blueprint_rev + 1)
			h2.renovation.invalidate_cache()
			h2.rooms["back"] = {"theme": "oak_warm", "items": []}
		return {"ok": true}
	)

	var gw := k.resident_gateway
	var ag_a := login("clover", 4201)
	var ag_b := login("starter_uchi", 4202)
	var ag_c := login(cid3, 4203)

	# --- R2-P0-1: Outdoor Clover Agent leave_home NEVER evicts player-controlled non-hero resident ---
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	var ent_c0 := submit(ag_c, "enter_home", {"home_id": hid2, "room_id": "main"}, "r2_p01_ent_c")
	check(bool(ent_c0.get("ok", false)), "R2-P0-1 setup: cid3 enters hid2/main", ent_c0)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	check(k.is_interior_active() and not k.is_clover_physically_indoors() and not k.is_clover_on_active_stage(), "R2-P0-1 setup: stage shows hid2/main for controlled cid3 while Clover is outdoors")
	var lh_bad := submit(ag_a, "leave_home", {}, "r2_p01_clover_leave")
	check(
		not bool(lh_bad.get("ok", true))
		and String(lh_bad.get("reason", "")) == "not_in_home"
		and k.indoor_world.is_in_room(cid3, hid2, "main")
		and k.is_interior_active(),
		"R2-P0-1 outdoor Clover leave_home rejects with not_in_home and NEVER evicts cid3 or unmounts stage!",
		lh_bad
	)

	# --- R2-P1-1: Non-hero controlled_cid full indoor play + outdoor click-enter home ---
	check(k.is_resident_on_active_stage(cid3) and k.is_controlled_resident_on_active_stage(), "R2-P1-1 is_controlled_resident_on_active_stage is true for cid3 in hid2/main")
	# Floor click walks cid3 indoors and advances live 3D actor!
	var in_act_c := k.get_resident_actor(cid3)
	var pos_c0 := in_act_c.current_anchor_pos
	var floor_goal := Vector3(0.0, 0.0, 1.8)
	if pos_c0.distance_to(floor_goal) < 1.2:
		floor_goal = Vector3(1.8, 0.0, 0.2)
	k._on_partner_world_clicked(Vector2(200, 200), {"ok": true, "indoor": true, "pos": floor_goal})
	check(k.indoor_world.is_resident_walking_indoors(cid3) and k.is_resident_moving(cid3), "R2-P1-1 floor click starts indoor walk for non-hero controlled cid3")
	for _i in range(6):
		k.indoor_world.tick(k, 0.1)
	check(in_act_c.current_anchor_pos.distance_to(pos_c0) > 0.1, "R2-P1-1 indoor_world.tick advances live 3D stage actor for cid3")
	# Furniture action resolution & execution for cid3 indoors
	var chair_ent: Dictionary = k.interior_stage.get_furniture_entry("h2_chair_1")
	var bed_ent: Dictionary = k.interior_stage.get_furniture_entry("h2_bed_1")
	var lamp_ent: Dictionary = k.interior_stage.get_furniture_entry("h2_lamp_1")
	var chest_ent: Dictionary = k.interior_stage.get_furniture_entry("h2_chest_1")
	var fridge_ent: Dictionary = k.interior_stage.get_furniture_entry("h2_fridge_1")
	var ch_acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": chair_ent.world_pos})
	var bd_acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": bed_ent.world_pos})
	var lp_acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": lamp_ent.world_pos})
	var st_acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": chest_ent.world_pos})
	var fr_acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": fridge_ent.world_pos})
	check(
		not ch_acts.is_empty() and not bd_acts.is_empty() and not lp_acts.is_empty() and not st_acts.is_empty() and not fr_acts.is_empty(),
		"R2-P1-1 resolve_world_actions exposes chair/bed/lamp/chest/fridge indoor actions for non-hero controlled cid3",
		[ch_acts.size(), bd_acts.size(), lp_acts.size(), st_acts.size(), fr_acts.size()]
	)
	# Sit on chair
	k._dispatch_rimworld_action(ch_acts[0])
	check(k.indoor_world.get_slot_occupant(hid2, "main", "h2_chair_1", 0) == cid3, "R2-P1-1 non-hero controlled cid3 sits on indoor chair via _dispatch_rimworld_action")
	# Toggle lamp
	var lamp_before := h2.get_lamp_state("main", "h2_lamp_1", true)
	k._dispatch_rimworld_action(lp_acts[0])
	check(h2.get_lamp_state("main", "h2_lamp_1", true) != lamp_before, "R2-P1-1 non-hero controlled cid3 toggles indoor lamp")
	# Toggle ceiling light on hid2 (not home_clover!)
	var c_h2_b := h2.is_ceiling_light_on("main")
	var c_h1_b := h1.is_ceiling_light_on("main")
	k._on_toggle_room_ceiling_light()
	check(h2.is_ceiling_light_on("main") != c_h2_b and h1.is_ceiling_light_on("main") == c_h1_b, "R2-P1-1 non-hero controlled cid3 toggles ceiling light on own hid2 only")
	# Sleep on bed & self-click wake indoors!
	k._dispatch_rimworld_action(bd_acts[0])
	var bd_c3 := k.get_resident_body(cid3)
	check(bd_c3.mode != "awake" and k.indoor_world.get_slot_occupant(hid2, "main", "h2_bed_1", 0) == cid3, "R2-P1-1 non-hero controlled cid3 rests on indoor bed")
	var bed_actor_pos := k.get_resident_actor(cid3).current_anchor_pos
	k._on_partner_world_clicked(Vector2(200, 200), {"ok": true, "indoor": true, "pos": bed_actor_pos})
	check(bd_c3.mode == "awake" and k.indoor_world.get_slot_occupant(hid2, "main", "h2_bed_1", 0).is_empty(), "R2-P1-1 clicking resting non-hero cid3 indoors wakes them & releases bed slot")
	# Open storage/fridge/decor/renovation for cid3's OWN home hid2 (bound to cid3's pockets!)
	k.ui_root.open_home("storage")
	check(k.ui_root.is_modal_open("home_modal") and k.ui_root.home_modal.home == h2 and k.ui_root.home_modal.pockets == k.get_resident_pockets(cid3), "R2-P1-1 open_home binds cid3's OWN pockets & hid2")
	var c3_pk := k.get_resident_pockets(cid3)
	var c3_w_slot := -1
	for si in range(c3_pk.capacity):
		if String(c3_pk.get_slot(si).get("id", "")) == "wood_normal":
			c3_w_slot = si
			break
	var h2_st_b := h2.storage_items.size()
	var h1_st_b := h1.storage_items.size()
	k._on_home_deposit(c3_w_slot)
	check(h2.storage_items.size() == h2_st_b + 1 and h1.storage_items.size() == h1_st_b, "R2-P1-1 _on_home_deposit transfers from cid3 pockets into hid2 storage only")
	k.ui_root.close_all_modals(true)
	k.ui_root.open_decor_mode()
	check(k.ui_root.is_modal_open("decor_ui") and k.ui_root.decor_ui.home == h2 and k.ui_root.decor_ui.pockets == c3_pk, "R2-P1-1 open_decor_mode opens for cid3 in own hid2 with cid3 pockets")
	k.ui_root.close_all_modals(true)
	k.ui_root.open_renovation("structure", hid2)
	check(k.ui_root.is_modal_open("renovation_modal"), "R2-P1-1 open_renovation opens for cid3 on own hid2")
	k.ui_root.close_all_modals(true)
	# Switch room & exit front door!
	k._dispatch_rimworld_action({"kind": "switch_room", "actor_cid": cid3, "target_room": "back", "entry": "front"})
	check(k.indoor_world.is_in_room(cid3, hid2, "back") and k.interior_stage.room_id == "back", "R2-P1-1 non-hero controlled cid3 switches room & stage follows into back")
	k._dispatch_rimworld_action({"kind": "switch_room", "actor_cid": cid3, "target_room": "main", "entry": "back"})
	var exit_c: Vector2 = (k.interior_stage.current_mask_info.get("exit_rect", Rect2()) as Rect2).get_center()
	var ex_acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": Vector3(exit_c.x, 0.0, exit_c.y)})
	check(not ex_acts.is_empty() and String(ex_acts[0].get("kind", "")) == "exit_interior", "R2-P1-1 exit mat resolves exit_interior for cid3", ex_acts)
	k._dispatch_rimworld_action(ex_acts[0])
	check(not k.indoor_world.is_indoors(cid3) and not k.is_interior_active(), "R2-P1-1 non-hero controlled cid3 exits front door outdoors & unmounts stage")
	# Outdoors click-enter home for non-hero controlled cid3!
	var h2_pl: Dictionary = k.homes.get_home_placement(hid2, k.tile_map)
	var h2_cell := Vector2i(int(h2_pl.get("cx", 0)), int(h2_pl.get("cz", 0)))
	var out_h_acts := k.resolve_world_actions({"ok": true, "indoor": false, "cell": h2_cell, "pos": k.tile_map.cell_center_world(h2_cell.x, h2_cell.y)})
	check(not out_h_acts.is_empty() and String(out_h_acts[0].get("kind", "")) == "home_hub" and String(out_h_acts[0].get("home_id", "")) == hid2, "R2-P1-1 outdoor house click resolves home_hub for non-hero controlled cid3", out_h_acts)
	k._execute_partner_world_action(cid3, out_h_acts[0])
	check(k.indoor_world.is_in_room(cid3, hid2, "main") and k.is_interior_active() and k.get_active_stage_home_id() == hid2, "R2-P1-1 executing outdoor home_hub enters hid2/main and mounts stage for cid3")
	# Hands-off (controlled_cid == "") strictly blocks indoor actions (preserves P0-1!)
	k.release_player_control()
	check(k.resolve_world_actions({"ok": true, "indoor": true, "pos": bed_ent.world_pos}).is_empty(), "R2-P1-1 hands-off controlled_cid=='' blocks all indoor world actions")
	k.take_player_control("clover")

	# --- R2-P1-2: Complete P0-1 decoupling (hero_life.busy, set_rest, Living.set_light/decorate, _update_indoor_context_prompt) ---
	# Case A: Clover OUTDOORS while viewing cid3 indoors in hid2/main
	k.set_view_resident(cid3, true)
	k.release_player_control()
	check(k.is_interior_active() and not k.is_clover_physically_indoors(), "R2-P1-2 setup: Clover outdoors while viewing cid3 in hid2/main")
	check(not k.hero_life.busy(k), "R2-P1-2 hero_life.busy is FALSE for outdoor Clover while viewing another resident indoors")
	var obs_cl_a: Dictionary = _sync_obs(ag_a, "clover")
	check(not ((obs_cl_a.get("isle", {}) as Dictionary).get("targets", []) as Array).is_empty(), "R2-P1-2 observe().isle.targets is non-empty for outdoor Clover while viewing cid3 indoors")
	var w_ok_out := submit(ag_a, "walk", {"destination": "plaza"}, "r2_p12_out_walk_ok")
	check(bool(w_ok_out.get("ok", false)), "R2-P1-2 outdoor Clover Agent walk(plaza) succeeds while viewing cid3 indoors", w_ok_out)
	k.player_controller.cancel_click_walk(true)
	k.hero_life.interrupt(k, false)
	var sr_out := submit(ag_a, "set_rest", {"mode": "sleep"}, "r2_p12_out_rest")
	check(bool(sr_out.get("ok", false)) and not k.villagers.life.home_rest, "R2-P1-2 outdoor Clover set_rest NEVER sets home_rest=true while viewing cid3 indoors", [sr_out, k.villagers.life.home_rest])
	submit(ag_a, "set_rest", {"mode": "awake"}, "r2_p12_out_wake")
	# Move cid3 temporarily into home_clover/main while Clover stays OUTDOORS -> Clover Agent MUST NOT toggle light or stow in home_clover!
	k.indoor_world.exit_home_for(k, cid3, true)
	k.indoor_world.enter_home_for(k, cid3, "home_clover", "main", "front", true)
	k.set_view_resident(cid3, true)
	_sync_obs(ag_a, "clover")
	var sl_rem := submit(ag_a, "set_light", {"room": "main", "uid": "h1_lamp_1", "on": false}, "r2_p12_rem_light")
	var dec_rem := submit(ag_a, "decorate", {"room": "main", "kind": "stow", "uid": "h1_lamp_1"}, "r2_p12_rem_stow")
	check(not bool(sl_rem.get("ok", true)) and String(sl_rem.get("reason", "")) == "wrong_location", "R2-P1-2 outdoor Clover blocked from Living.set_light while viewing cid3 in home_clover", sl_rem)
	check(not bool(dec_rem.get("ok", true)) and String(dec_rem.get("reason", "")) == "wrong_location", "R2-P1-2 outdoor Clover blocked from Living.decorate while viewing cid3 in home_clover", dec_rem)
	k.indoor_world.exit_home_for(k, cid3, true)
	# Case B: Clover INDOORS in home_clover/main while viewing outdoor starter_uchi -> hero_life.busy MUST be true & outdoor walk blocked!
	k.indoor_world.enter_home_for(k, "clover", "home_clover", "main", "front", true)
	k.set_view_resident("starter_uchi", true)
	check(not k.is_interior_active() and k.is_clover_physically_indoors() and k.hero_life.busy(k), "R2-P1-2 indoor Clover stays hero_life.busy==true even when viewing outdoor starter_uchi")
	var w_blocked := submit(ag_a, "walk", {"destination": "plaza"}, "r2_p12_in_walk_blk")
	check(not bool(w_blocked.get("ok", true)), "R2-P1-2 indoor Clover blocked from outdoor walk(plaza) while viewing outdoor starter_uchi", w_blocked)
	# Case C: _update_indoor_context_prompt leaks ZERO prompts when Clover is in home_clover while viewing cid3 in hid2!
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	k.take_player_control("clover")
	k.set_view_resident(cid3, true)
	k._indoor_ctx_prompt_sig = ""
	k._update_indoor_context_prompt(1.0)
	check(k._nearby_entries.is_empty(), "R2-P1-2 _update_indoor_context_prompt pushes [] when controlled Clover is off-stage viewing hid2", k._nearby_entries)

	# --- R2-P0-2: Moving Clover or viewed resident while on active stage cleanly unmounts stage + fixes is_clover_on_active_stage() ---
	# Case B1a: moving viewed cid3 out of hid2 while stage shows hid2/main
	var mv_b1a := k.housing.move_resident_home(k, "clover", cid3, "home_clover", true)
	var c3_out_act := k.get_resident_actor(cid3)
	check(
		bool(mv_b1a.get("ok", false))
		and not k.is_interior_active()
		and not k.indoor_world.is_indoors(cid3)
		and c3_out_act != null and c3_out_act.visible
		and k.camera_rig.target_actor == c3_out_act,
		"R2-P0-2 moving viewed cid3 from active stage cleanly unmounts stage & binds camera to visible outdoor actor",
		mv_b1a
	)
	# Case B1b: moving Clover out of home_clover while Clover is physically on active stage home_clover/main!
	k.set_view_resident("clover", true)
	check(k.is_interior_active() and k.is_clover_on_active_stage(), "R2-P0-2 setup: Clover mounted on active stage home_clover/main")
	var mv_b1b := k.housing.move_resident_home(k, "clover", "clover", hid2, true)
	check(
		bool(mv_b1b.get("ok", false))
		and not k.is_interior_active()
		and not k.interior_stage.player_actor_placed
		and not k.is_clover_on_active_stage()
		and not k.indoor_world.is_indoors("clover")
		and k.player_actor.visible,
		"R2-P0-2 moving Clover from active stage unmounts stage, restores player_actor.visible & is_clover_on_active_stage()==false!",
		mv_b1b
	)

	# --- R2-P1-5: Non-resident Clover CANNOT drain another resident's home storage via renovation_deposit_materials_op ---
	# Right now Clover lives in hid2 and cid3 lives in home_clover (which has 10 wood_normal in storage, Clover has 0 in pockets)!
	k.session.commit_op("system", "r2_p15_clear_cl_wood", func() -> Dictionary:
		for si in range(k.pockets.capacity):
			if String(k.pockets.get_slot(si).get("id", "")) == "wood_normal":
				k.pockets.slots[si] = {}
		return {"ok": true}
	)
	var bp_h1_r := h1.get_effective_blueprint()
	(bp_h1_r["rooms"] as Dictionary)["left"] = {"width_m": 12.0, "depth_m": 9.0}
	bp_h1_r["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_h1_r["rooms"] as Dictionary).keys())
	var q_h1_r := k.renovation_quote(bp_h1_r, Vector2i(-999, -999), "home_clover")
	var p_h1_r := Vector2i(-999, -999)
	if not bool(q_h1_r.get("ok", false)) and (q_h1_r.get("suggested_origin", []) as Array).size() >= 2:
		var sgr: Array = q_h1_r["suggested_origin"] as Array
		p_h1_r = Vector2i(int(sgr[0]), int(sgr[1]))
	var cr_p15 := k.renovation_create_project_op("防盗储物测试", bp_h1_r, p_h1_r, null, "home_clover")
	check(bool(cr_p15.get("ok", false)), "R2-P1-5 setup: created preparing project on home_clover", cr_p15)
	var h1_wood_before := 0
	for si_v in h1.storage_items:
		if String((si_v as Dictionary).get("id", "")) == "wood_normal":
			h1_wood_before += int((si_v as Dictionary).get("qty", 1))
	var drain_r := k.renovation_deposit_materials_op("wood_normal", 5, "home_clover")
	var h1_wood_after := 0
	for si_v in h1.storage_items:
		if String((si_v as Dictionary).get("id", "")) == "wood_normal":
			h1_wood_after += int((si_v as Dictionary).get("qty", 1))
	check(
		int(drain_r.get("from_storage", 0)) == 0 and h1_wood_after == h1_wood_before,
		"R2-P1-5 non-resident Clover CANNOT drain cid3's home_clover storage via renovation_deposit_materials_op!",
		{"drain_r": drain_r, "before": h1_wood_before, "after": h1_wood_after}
	)

	# --- R2-P2-2: IsleHouseRenovationModal blocks unauthorized revise_project (and allows resident on own home!) ---
	var rm = k.ui_root.renovation_modal
	# Right now Clover lives in hid2 and cid3 lives in home_clover; switch control to Clover and try to revise home_clover!
	k.take_player_control("clover")
	rm.open_modal("structure", "home_clover")
	var bp_rev_try := (h1.renovation.active_project["blueprint"] as Dictionary).duplicate(true)
	(bp_rev_try["rooms"] as Dictionary).erase("left")
	(bp_rev_try["rooms"] as Dictionary)["right"] = {"width_m": 12.0, "depth_m": 9.0}
	bp_rev_try["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_rev_try["rooms"] as Dictionary).keys())
	rm._working_bp = bp_rev_try
	rm._handle_button("revise_project", null)
	var h1_proj_rooms: Dictionary = (h1.renovation.active_project["blueprint"] as Dictionary)["rooms"] as Dictionary
	check(h1_proj_rooms.has("left") and not h1_proj_rooms.has("right"), "R2-P2-2 unauthorized controlled resident blocked from revise_project on another resident's home!", h1_proj_rooms.keys())
	rm.close_modal()
	# Positive check: cid3 controls own home_clover -> CAN revise_project!
	k.take_player_control(cid3)
	rm.open_modal("structure", "home_clover")
	check(rm._can_mutate_bound_home(), "R2-P2-2 resident cid3 authorized to mutate own home_clover")
	rm._working_bp = bp_rev_try
	rm._handle_button("revise_project", null)
	var h1_proj_rooms_ok: Dictionary = (h1.renovation.active_project["blueprint"] as Dictionary)["rooms"] as Dictionary
	check(h1_proj_rooms_ok.has("right") and not h1_proj_rooms_ok.has("left"), "R2-P2-2 resident cid3 succeeds on revise_project for own home_clover", h1_proj_rooms_ok.keys())
	rm.close_modal()
	k.renovation_cancel_project_op("home_clover")
	k.take_player_control("clover")

	# --- R2-P2-3: All 7 home_clover hardcodes fixed after Clover moves to hid2 ---
	# Right now Clover lives in hid2 (stage 2), cid3 lives in home_clover (stage 1)!
	var h1_pl_m: Dictionary = k.homes.get_home_placement("home_clover", k.tile_map)
	var h1_c_m := Vector2i(int(h1_pl_m.get("cx", 0)), int(h1_pl_m.get("cz", 0)))
	var h1_acts_cl := k.resolve_world_actions({"ok": true, "indoor": false, "cell": h1_c_m, "pos": k.tile_map.cell_center_world(h1_c_m.x, h1_c_m.y)})
	var h2_acts_cl := k.resolve_world_actions({"ok": true, "indoor": false, "cell": h2_cell, "pos": k.tile_map.cell_center_world(h2_cell.x, h2_cell.y)})
	var h1_kinds := h1_acts_cl.map(func(a): return String(a.get("kind", "")))
	var h2_kinds := h2_acts_cl.map(func(a): return String(a.get("kind", "")))
	check(not h1_kinds.has("open_home_storage") and not h1_kinds.has("open_home_upgrade"), "R2-P2-3 moved Clover does NOT get storage/upgrade actions on cid3's home_clover", h1_kinds)
	check(h2_kinds.has("open_home_storage") and h2_kinds.has("open_home_upgrade") and String(h2_acts_cl[0].get("label", "")) == "进入：我的家", "R2-P2-3 moved Clover gets '进入：我的家', storage & upgrade on own hid2", h2_acts_cl)
	# Roof color changes hid2 (NOT home_clover!)
	var h1_roof_b := h1.roof_color
	k._on_home_roof_color("slate_blue")
	check(h2.roof_color == "slate_blue" and h1.roof_color == h1_roof_b, "R2-P2-3 _on_home_roof_color paints Clover's moved home hid2 (not home_clover)", [h1.roof_color, h2.roof_color])
	# hero_life.home_door & AgentNavigation.landmarks.home follow Clover's moved home hid2!
	var hd_w: Vector3 = k.hero_life.home_door(k)
	var hd_cl := k.tile_map.world_to_cell(hd_w.x, hd_w.z)
	var lm_cl: Dictionary = IsleAgentNavigationRef.landmarks(k, "clover")
	var expected_h2_door := k.get_home_door_cell(hid2)
	check(hd_cl.distance_to(expected_h2_door) <= 2.0, "R2-P2-3 hero_life.home_door resolves Clover's moved home hid2", [hd_cl, expected_h2_door])
	check(lm_cl.get("home", []) == [expected_h2_door.x, expected_h2_door.y], "R2-P2-3 AgentNavigation.landmarks(k, 'clover').home resolves Clover's moved home hid2", [lm_cl.get("home", []), expected_h2_door])
	# starter_uchi moved into hid2 observes hid2 renovation (NOT home_clover!)
	k.housing.move_resident_home(k, "clover", "starter_uchi", hid2, true)
	var obs_b_ren: Dictionary = ((gw._handle_observe("starter_uchi").get("isle", {}) as Dictionary).get("renovation", {}) as Dictionary)
	check(String(obs_b_ren.get("home_id", "")) == hid2, "R2-P2-3 starter_uchi observe().isle.renovation reflects own moved home hid2", obs_b_ren.get("home_id", ""))
	# _tick_active_habitats ticks habitats inside secondary home hid2!
	k.session.commit_op("system", "r2_p23_habitat", func() -> Dictionary:
		var hab_meta := IsleHabitatsRef.init_habitat_meta("furn_aquarium_tabletop", {}, k.db)
		hab_meta["occupants"] = [{"id": "fish_sea_bass", "variant": "normal", "meta": {}}]
		h2.rooms["main"]["items"].append({"id": "furn_aquarium_tabletop", "uid": "h2_hab_1", "x2": 0, "z2": -4, "rot": 0, "variant": "", "meta": hab_meta})
		return {"ok": true}
	)
	var hab_before := JSON.stringify(h2.find_room_item("main", "h2_hab_1").get("meta", {}))
	k._habitat_tick_acc = 0.0
	k._tick_active_habitats(35.0)
	var hab_after := JSON.stringify(h2.find_room_item("main", "h2_hab_1").get("meta", {}))
	check(hab_after != hab_before, "R2-P2-3 _tick_active_habitats ticks habitats in secondary home hid2")
	# _on_world_hovered respects controlled_cid (when controlling cid3, hovering cid3's house shows '进入：我的家' for cid3!)
	k.take_player_control(cid3)
	k._on_world_hovered(Vector2(200, 200), {"ok": true, "indoor": false, "cell": h1_c_m, "pos": k.tile_map.cell_center_world(h1_c_m.x, h1_c_m.y)})
	var hov_txt := String(k.ui_root.context_menu._hover_text) if (k.ui_root != null and k.ui_root.context_menu != null) else ""
	check(hov_txt == "进入：我的家", "R2-P2-3 _on_world_hovered resolves for controlled cid3 (not Clover)", hov_txt)
	k.take_player_control("clover")
	# Move Clover back to home_clover and cid3 back to hid2 for remaining checks
	k.housing.move_resident_home(k, "clover", "clover", "home_clover", true)
	k.housing.move_resident_home(k, "clover", cid3, hid2, true)

	# --- R2-P2-4: IsleHouseRenovationModal has ZERO spurious move_yard button & ZERO 540x360 truncation ---
	# Create a draft & preparing project on unmoved stage-2 hid2 and audit all 5 tab/subtab views at 1320x828 & 540x360!
	k.take_player_control(cid3)
	var bp_h2_t := h2.get_effective_blueprint()
	(bp_h2_t["rooms"] as Dictionary)["left"] = {"width_m": 12.0, "depth_m": 9.0}
	bp_h2_t["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_h2_t["rooms"] as Dictionary).keys())
	k.renovation_save_draft_op("", "海风扩建草案", "测试", bp_h2_t, Vector2i(-999, -999), hid2, cid3)
	k.renovation_create_project_op("海风工程", bp_h2_t, Vector2i(-999, -999), null, hid2)
	var r2_p24_spurious := false
	var r2_p24_truncs: Array = []
	for vp_rm in [Vector2(1320, 828), Vector2(540, 360)]:
		for tab_spec in [["structure", "build"], ["exterior", "build"], ["drafts", "build"], ["project", "build"], ["project", "assets"]]:
			rm.open_modal(String(tab_spec[0]), hid2)
			rm._project_subtab = String(tab_spec[1])
			rm.set_anchors_preset(Control.PRESET_TOP_LEFT)
			rm.position = Vector2.ZERO
			rm.size = vp_rm
			rm._layout_dirty = true
			rm._compute_layout_and_buttons()
			for b_v in rm._buttons:
				if String((b_v as Dictionary).get("action", "")) == "move_yard":
					r2_p24_spurious = true
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "r2_p24_%dx%d_%s_%s" % [int(vp_rm.x), int(vp_rm.y), String(tab_spec[0]), String(tab_spec[1])]
			M.truncation_audit_enabled = true
			rm.queue_redraw()
			await process_frame
			await process_frame
			M.truncation_audit_enabled = false
			for th_r in M.truncation_audit_hits:
				r2_p24_truncs.append(th_r)
			M.truncation_audit_hits.clear()
			rm.close_modal()
	check(not r2_p24_spurious, "R2-P2-4 unmoved secondary home hid2 NEVER shows spurious '连同庭院移走' button across all tabs")
	check(r2_p24_truncs.is_empty(), "R2-P2-4 IsleHouseRenovationModal has ZERO truncation at 1320x828 & 540x360 across all 5 tabs/subtabs", r2_p24_truncs)
	k.renovation_cancel_project_op(hid2)
	k.take_player_control("clover")

	# --- R2-P2-1: Bed slot collision prevention (multi-slot fallback + full-bed rejection) ---
	k.enter_player_home("main", "home_clover")
	k.indoor_world.enter_home_for(k, cid3, "home_clover", "main", "front", true)
	var sl_c3_0 := k.indoor_world.rest_for(k, cid3, "sleep", "h1_cot_1", 0, cid3)
	check(bool(sl_c3_0.get("ok", false)) and k.indoor_world.get_slot_occupant("home_clover", "main", "h1_cot_1", 0) == cid3, "R2-P2-1 setup: cid3 occupies h1_cot_1 slot 0", sl_c3_0)
	var cot_ent: Dictionary = k.interior_stage.get_furniture_entry("h1_cot_1")
	var cl_rest_1 := k.hero_life.request_rest(k, "sleep", false, "h1_cot_1", cot_ent.world_pos)
	check(
		bool(cl_rest_1.get("ok", false))
		and int(k.villagers.life.bed.get("slot", -1)) == 1
		and k.indoor_world.get_slot_occupant("home_clover", "main", "h1_cot_1", 0) == cid3
		and k.indoor_world.get_slot_occupant("home_clover", "main", "h1_cot_1", 1) == "clover",
		"R2-P2-1 Clover requesting occupied slot-0 of 2-slot cot picks free slot-1 (ZERO collision!)",
		[cl_rest_1, k.villagers.life.bed]
	)
	k.hero_life.request_rest(k, "awake")
	# Occupy BOTH slots of h1_cot_1 (cid3 on slot 0, starter_uchi on slot 1) -> Clover MUST be rejected with bed_occupied!
	k.indoor_world.enter_home_for(k, "starter_uchi", "home_clover", "main", "front", true)
	var sl_b_1 := k.indoor_world.rest_for(k, "starter_uchi", "sleep", "h1_cot_1", 1, "starter_uchi")
	check(bool(sl_b_1.get("ok", false)), "R2-P2-1 setup: starter_uchi occupies h1_cot_1 slot 1", sl_b_1)
	var cl_rest_full := k.hero_life.request_rest(k, "sleep", false, "h1_cot_1", cot_ent.world_pos)
	check(
		not bool(cl_rest_full.get("ok", true))
		and String(cl_rest_full.get("reason", "")) == "bed_occupied"
		and k.villagers.life.mode == "awake",
		"R2-P2-1 Clover rejected cleanly with bed_occupied when all slots on h1_cot_1 are occupied!",
		cl_rest_full
	)
	k.wake_resident(cid3, "system")
	k.wake_resident("starter_uchi", "system")
	k.indoor_world.exit_home_for(k, cid3, true)
	k.indoor_world.exit_home_for(k, "starter_uchi", true)
	k.exit_interior()

	# --- R2-P1-4: Legacy contribute_renovation & propose_renovation sleep/swim gates + build_new_home_op outdoor sleeper guard ---
	var bp_p14 := h2.get_effective_blueprint()
	(bp_p14["rooms"] as Dictionary)["right"] = {"width_m": 12.0, "depth_m": 9.0}
	bp_p14["connections"] = IsleHouseBlueprintRef.build_default_connections((bp_p14["rooms"] as Dictionary).keys())
	k.renovation_create_project_op("状态门控测试", bp_p14, Vector2i(-999, -999), null, hid2)
	k.release_player_control()
	_sync_obs(ag_a, "clover")
	_sync_obs(ag_c, cid3)
	# Put cid3 sleeping outdoors
	k.session.commit_op("system", "r2_p14_sleep_c", func() -> Dictionary:
		return k.get_resident_body(cid3).change_rest(k, "sleep", false, {}, cid3)
	)
	var sl_contrib := submit(ag_c, "contribute_renovation", {"home_id": hid2, "bells": 500}, "r2_p14_sl_c")
	var sl_prop := submit(ag_c, "propose_renovation", {"home_id": hid2, "blueprint": bp_p14, "title": "梦游草案"}, "r2_p14_sl_p")
	check(not bool(sl_contrib.get("ok", true)) and String(sl_contrib.get("reason", "")) == "sleeping", "R2-P1-4 sleeping cid3 blocked from legacy contribute_renovation", sl_contrib)
	check(not bool(sl_prop.get("ok", true)) and String(sl_prop.get("reason", "")) == "sleeping", "R2-P1-4 sleeping cid3 blocked from legacy propose_renovation", sl_prop)
	var site_b_sl := _find_new_home_site(0, [k.onboarding.player_tent_cell, site2])
	var b_out_sl := k.build_new_home_op(site_b_sl, 0, cid3, "不应建")
	check(not bool(b_out_sl.get("ok", true)) and String(b_out_sl.get("reason", "")) == "sleeping", "R2-P1-4 build_new_home_op rejects moving outdoor sleeping cid3", b_out_sl)
	k.wake_resident(cid3, "system")
	# Put Clover sleeping outdoors -> blocked from contribute_renovation & propose_renovation too!
	k.session.commit_op("system", "r2_p14_sleep_cl", func() -> Dictionary:
		return k.villagers.life.change_rest(k, "sleep", false, {}, "clover")
	)
	var cl_sl_contrib := submit(ag_a, "contribute_renovation", {"home_id": hid2, "bells": 500}, "r2_p14_cl_sl_c")
	var cl_sl_prop := submit(ag_a, "propose_renovation", {"home_id": hid2, "blueprint": bp_p14, "title": "主角梦游"}, "r2_p14_cl_sl_p")
	check(not bool(cl_sl_contrib.get("ok", true)) and String(cl_sl_contrib.get("reason", "")) == "sleeping", "R2-P1-4 sleeping Clover blocked from contribute_renovation", cl_sl_contrib)
	check(not bool(cl_sl_prop.get("ok", true)) and String(cl_sl_prop.get("reason", "")) == "sleeping", "R2-P1-4 sleeping Clover blocked from propose_renovation", cl_sl_prop)
	k.wake_resident("clover", "system")
	# Put cid3 swimming -> blocked from contribute_renovation & propose_renovation!
	var beach_r2 := _find_beach_swim_pair()
	check(not beach_r2.is_empty(), "R2-P1-4 setup: found ocean beach entry cell", beach_r2)
	if not beach_r2.is_empty():
		_place_resident_near_cell(cid3, beach_r2["land"] as Vector2i)
		var sw_r2 := k.enter_water_for(cid3, beach_r2["sea"] as Vector2i)
		check(bool(sw_r2.get("ok", false)) and k.is_resident_swimming(cid3), "R2-P1-4 setup: cid3 swimming", sw_r2)
		var sw_contrib := submit(ag_c, "contribute_renovation", {"home_id": hid2, "bells": 500}, "r2_p14_sw_c")
		var sw_prop := submit(ag_c, "propose_renovation", {"home_id": hid2, "blueprint": bp_p14, "title": "水中草案"}, "r2_p14_sw_p")
		check(not bool(sw_contrib.get("ok", true)) and String(sw_contrib.get("reason", "")) == "in_water", "R2-P1-4 swimming cid3 blocked from contribute_renovation", sw_contrib)
		check(not bool(sw_prop.get("ok", true)) and String(sw_prop.get("reason", "")) == "in_water", "R2-P1-4 swimming cid3 blocked from propose_renovation", sw_prop)
		k.force_land_all_non_hero_swims()
	k.renovation_cancel_project_op(hid2)

	# --- R2-P1-3: Day Rollover (05:00), Mystery Tour, and Harbor Excursion preserve indoor_world invariants ---
	k.indoor_world.enter_home_for(k, "starter_uchi", hid2, "main", "front", true)
	k.indoor_world.rest_for(k, "starter_uchi", "sleep", "h2_bed_1", 0, "starter_uchi")
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	# 1. Day rollover (05:00): sleeping starter_uchi stays in indoor_world with in_cabin==false and outdoor actor hidden!
	k.clock.advance_simulated_seconds(86400)
	k.check_and_apply_day_rollover(false)
	var mgr_out_ro := k._outdoor_resident_actor("starter_uchi")
	var c3_out_ro := k._outdoor_resident_actor(cid3)
	check(
		k.indoor_world.is_indoors("starter_uchi")
		and not k.autonomy.is_partner_in_cabin("starter_uchi")
		and (mgr_out_ro == null or not mgr_out_ro.visible)
		and (c3_out_ro == null or not c3_out_ro.visible),
		"R2-P1-3 day rollover keeps indoor_world starter_uchi out of partner_cabin & hides indoor residents' outdoor actors"
	)
	# 2. Mystery Tour depart & return: starter_uchi cleanly exits indoor_world to join tour; cid3 stays indoors & hidden on return!
	k.session.commit_op("system", "r2_p13_tour_ticket", func() -> Dictionary:
		k.pockets.add_item("nook_miles_ticket", 1)
		return {"ok": true}
	)
	var dep_t := k.depart_mystery_tour()
	check(
		bool(dep_t.get("ok", false))
		and not k.indoor_world.is_indoors("starter_uchi")
		and k.get_resident_body("starter_uchi").mode == "awake"
		and k.indoor_world.is_indoors(cid3),
		"R2-P1-3 Mystery Tour departure wakes & exits starter_uchi from indoor_world while preserving stay-behind cid3",
		dep_t
	)
	var ret_t := k.return_from_mystery_tour()
	var c3_out_ret_t := k._outdoor_resident_actor(cid3)
	check(
		bool(ret_t.get("ok", false))
		and k.indoor_world.is_indoors(cid3)
		and (c3_out_ret_t == null or not c3_out_ret_t.visible),
		"R2-P1-3 Mystery Tour return keeps stay-behind indoor cid3's outdoor actor hidden",
		ret_t
	)
	# 3. Harbor Excursion depart & return: BOTH stay-behind starter_uchi and cid3 stay in indoor_world with hidden outdoor actors & consistent runtime location!
	k.indoor_world.enter_home_for(k, "starter_uchi", hid2, "main", "front", true)
	k.session.commit_op("system", "r2_p13_harbor_pass", func() -> Dictionary:
		if not k.nook_stop.redeemed_once.has("harbor_pass"):
			k.nook_stop.redeemed_once.append("harbor_pass")
		return {"ok": true}
	)
	var dep_h := k.depart_to_harbor(true)
	check(bool(dep_h.get("ok", false)) and k.indoor_world.is_indoors("starter_uchi") and k.indoor_world.is_indoors(cid3), "R2-P1-3 Harbor departure preserves indoor_world for stay-behind residents", dep_h)
	var ret_h := k.return_from_harbor()
	var mgr_out_rh := k._outdoor_resident_actor("starter_uchi")
	var c3_out_rh := k._outdoor_resident_actor(cid3)
	check(
		bool(ret_h.get("ok", false))
		and k.indoor_world.is_indoors("starter_uchi")
		and k.indoor_world.is_indoors(cid3)
		and String(k.get_resident_runtime("starter_uchi").get("location", "")) == "indoors"
		and (mgr_out_rh == null or not mgr_out_rh.visible)
		and (c3_out_rh == null or not c3_out_rh.visible),
		"R2-P1-3 Harbor return preserves indoor_world, keeps runtime location=='indoors' & hides outdoor actors",
		{"ret_h": ret_h, "mgr_loc": k.get_resident_runtime("starter_uchi").get("location", "")}
	)
	k.indoor_world.exit_home_for(k, "starter_uchi", true)
	k.indoor_world.exit_home_for(k, cid3, true)

	# --- R2-P3-2: IsleVillagerModal move-home picker renders 20-CJK-char home names with 0 truncation & 0 overlap at 540x360 ---
	var site_long1 := _find_new_home_site(0, [k.onboarding.player_tent_cell, site2])
	var b_long1 := k.build_new_home_op(site_long1, 0, "", "碧海星砂椰林观澜海风长名居所测试二十字")
	var site_long2 := _find_new_home_site(0, [k.onboarding.player_tent_cell, site2, site_long1])
	var b_long2 := k.build_new_home_op(site_long2, 0, "", "松影竹风听涛云栖山谷木屋二十字超长测名")
	check(bool(b_long1.get("ok", false)) and bool(b_long2.get("ok", false)), "R2-P3-2 setup: built 20-CJK-char named homes", [b_long1, b_long2])
	var vm = k.ui_root.villager_modal
	vm.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	var elig_r2: Array = vm._eligible_move_homes("clover")
	for vp_l in [Vector2(1320, 828), Vector2(540, 360)]:
		vm.open_modal("clover")
		vm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		vm.position = Vector2.ZERO
		vm.size = vp_l
		vm._layout_dirty = true
		vm._compute_layout()
		vm.queue_redraw()
		await process_frame
		await process_frame
		vm._gui_input(_click(vm._move_home_rect.get_center()))
		var seen_l: Dictionary = {}
		var trunc_l: Array = []
		var ov_l := false
		var in_l := true
		for pg_l in range(6):
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "r2_p32_%dx%d_p%d" % [int(vp_l.x), int(vp_l.y), pg_l]
			M.truncation_audit_enabled = true
			vm.queue_redraw()
			await process_frame
			await process_frame
			M.truncation_audit_enabled = false
			for th_l in M.truncation_audit_hits:
				trunc_l.append(th_l)
			M.truncation_audit_hits.clear()
			var r_list: Array[Rect2] = [vm._move_home_rect, vm._move_prev_rect, vm._move_next_rect]
			for mch_l in vm._move_choice_hits:
				seen_l[String(mch_l["home_id"])] = true
				r_list.append(mch_l["rect"] as Rect2)
			for i in range(r_list.size()):
				var ri := r_list[i]
				if not ri.has_area():
					continue
				if not vm._lcd_rect.grow(1.0).encloses(ri):
					in_l = false
				for j in range(i + 1, r_list.size()):
					if r_list[j].has_area() and ri.grow(-0.5).intersects(r_list[j].grow(-0.5)):
						ov_l = true
			if seen_l.size() >= elig_r2.size() or not vm._move_next_rect.has_area():
				break
			vm._gui_input(_click(vm._move_next_rect.get_center()))
		check(
			seen_l.size() == elig_r2.size() and trunc_l.is_empty() and not ov_l and in_l,
			"R2-P3-2 move-home picker renders 20-CJK-char home names with 0 truncation & 0 overlap at %dx%d" % [int(vp_l.x), int(vp_l.y)],
			{"seen": seen_l.size(), "elig": elig_r2.size(), "trunc": trunc_l, "ov": ov_l, "inside": in_l}
		)
		vm.close_modal(true)

	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())

	# --- R2-P3-1: v9 cross-module validator rejects home_partner_cabin pointing at non-cabin/tree placement ---
	var clean_r2_wd: Dictionary = k.session.export_world_dict()
	await _close_k()
	var t_p31 := clean_r2_wd.duplicate(true)
	var tm_p31: Dictionary = (t_p31["modules"] as Dictionary)["tile_map"] as Dictionary
	var pls_p31: Dictionary = tm_p31["placements"] as Dictionary
	var tree_pid := ""
	for pk_v in pls_p31.keys():
		if String((pls_p31[pk_v] as Dictionary).get("kind", "")).find("tree") >= 0:
			tree_pid = String(pk_v)
			break
	if tree_pid.is_empty():
		tree_pid = "tamper_tree_99"
		pls_p31[tree_pid] = {"id": tree_pid, "kind": "tree", "cx": 10, "cz": 10, "w": 1, "h": 1, "blocking": true}
	((((t_p31["modules"] as Dictionary)["homes"] as Dictionary)["by_id"] as Dictionary)["home_partner_cabin"] as Dictionary)["placement_id"] = tree_pid
	var td_p31 := base_dir.path_join("r2_t_p31")
	_write_slot_envelope(td_p31, "t_p31", t_p31)
	var r_p31 := _open_p4("t_p31", td_p31)
	check((not bool(r_p31.get("ok", false))) or (k != null and k.session.read_only), "R2-P3-1 v9 validator fails closed on home_partner_cabin pointing at tree placement", r_p31)
	await _close_k()


# =============================================================================
# 13. Round 3 Adversarial Regression Suite (All 8 Findings: 2 P0, 4 P1, 2 P2)
# =============================================================================
func _check_13_round3_adversarial_regressions() -> void:
	var slot_dir := base_dir.path_join("r3_adv")
	var cid3 := await _setup_active_tri_homestead("p4_r3_adv", slot_dir)
	k.session.commit_op("system", "r3_setup_unlock_and_resources", func() -> Dictionary:
		k.island_eval.island_designer_unlocked = true
		k.onboarding.unlock_app("designer")
		k.wallet.pocket_bells = 300000
		k.get_resident_wallet(cid3).pocket_bells = 300000
		k.get_resident_wallet("starter_uchi").pocket_bells = 300000
		return {"ok": true}
	)

	var site2 := _find_new_home_site(2, [k.onboarding.player_tent_cell])
	check(site2.x >= 0, "R3 setup: found free site for hid2", site2)
	var b2 := k.build_new_home_op(site2, 2, cid3, "海风别墅")
	check(bool(b2.get("ok", false)), "R3 setup: built hid2 stage 2 for cid3", b2)
	var hid2 := String(b2.get("home_id", ""))
	var h1 := k.get_home_by_id("home_clover")
	var h2 := k.get_home_by_id(hid2)
	var site3 := _find_new_home_site(1, [k.onboarding.player_tent_cell, site2])
	check(site3.x >= 0, "R3 setup: found free site for empty hid3", site3)
	var b3 := k.build_new_home_op(site3, 1, "", "空置海景房")
	check(bool(b3.get("ok", false)), "R3 setup: built empty hid3 stage 1", b3)
	var hid3 := String(b3.get("home_id", ""))

	# Upgrade h1 to stage 1 and unlock "back" room + furniture on h2
	k.session.commit_op("system", "r3_setup_homes_and_furniture", func() -> Dictionary:
		if h1.stage < 1:
			var u1 := h1.request_house_upgrade(k.onboarding, false, k.tile_map, k.nook_miles)
			if bool(u1.get("ok", false)):
				h1.complete_pending_upgrade(k.tile_map, k.nook_miles, k.db)
		if not h2.rooms.has("back"):
			var bp2 := h2.get_effective_blueprint()
			(bp2["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
			bp2["connections"] = IsleHouseBlueprintRef.build_default_connections((bp2["rooms"] as Dictionary).keys())
			h2.renovation.current_blueprint = bp2
			h2.renovation.blueprint_rev = maxi(1, h2.renovation.blueprint_rev + 1)
			h2.renovation.invalidate_cache()
			h2.rooms["back"] = {"theme": "oak_warm", "items": []}
		h2.rooms["main"]["items"] = [
			{"uid": "r3_bed_1", "id": "camp_cot", "x2": -5, "z2": -3, "rot": 0, "variant": "", "meta": {}},
			{"uid": "r3_chair_1", "id": "furn_wooden_chair", "x2": 3, "z2": -2, "rot": 0, "variant": "", "meta": {}},
		]
		return {"ok": true}
	)

	var gw := k.resident_gateway
	var ag_a := login("clover", 4301)
	var ag_b := login("starter_uchi", 4302)
	var ag_c := login(cid3, 4303)

	# --- R3-P1-1 (Case A): view_cid Agent enter_home from outdoors mounts stage & binds valid visible actor ---
	k.release_player_control()
	k.set_view_resident(cid3, true)
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	check(not k.is_interior_active() and k.controlled_cid.is_empty() and k.view_cid == cid3, "R3-P1-1 setup: hands-off spectating outdoor cid3")
	var r_ent_c := submit(ag_c, "enter_home", {"home_id": hid2, "room_id": "main"}, "r3_p11_ent_c")
	var live_c_in := k.get_resident_actor(cid3)
	check(
		bool(r_ent_c.get("ok", false))
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and live_c_in != null and is_instance_valid(live_c_in) and live_c_in.is_visible_in_tree()
		and k.camera_rig.target_actor == live_c_in
		and k.ui_root.hud.player_actor_ref == live_c_in,
		"R3-P1-1 viewed non-hero Agent enter_home from outdoors mounts stage & binds visible indoor actor",
		r_ent_c
	)

	# --- R3-P0-1: Non-hero room switch (both spectator view_cid AND controlled_cid) leaves ZERO <Freed Object> refs ---
	var old_actor_id := live_c_in.get_instance_id()
	var r_go_bk := submit(ag_c, "go_room", {"room_id": "back"}, "r3_p01_go_bk")
	var new_c_bk := k.get_resident_actor(cid3)
	check(
		bool(r_go_bk.get("ok", false))
		and k.is_interior_active()
		and k.interior_stage.room_id == "back"
		and new_c_bk != null and is_instance_valid(new_c_bk)
		and new_c_bk.get_instance_id() != old_actor_id
		and is_instance_valid(k.camera_rig.target_actor)
		and is_instance_valid(k.ui_root.hud.player_actor_ref)
		and k.camera_rig.target_actor == new_c_bk
		and k.ui_root.hud.player_actor_ref == new_c_bk
		and k.camera_rig.target_actor.is_visible_in_tree(),
		"R3-P0-1 spectator view_cid Agent go_room rebinds camera_rig.target_actor & hud.player_actor_ref (0 Freed Object)",
		r_go_bk
	)
	# Controlled non-hero clicking doorway -> _execute_partner_indoor_action switch_room -> 0 Freed Object!
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	k._execute_partner_indoor_action(cid3, {"kind": "switch_room", "target_room": "main", "entry": "back"})
	var new_c_main := k.get_resident_actor(cid3)
	check(
		k.interior_stage.room_id == "main"
		and new_c_main != null and is_instance_valid(new_c_main)
		and is_instance_valid(k.camera_rig.target_actor)
		and is_instance_valid(k.ui_root.hud.player_actor_ref)
		and k.camera_rig.target_actor == new_c_main
		and k.ui_root.hud.player_actor_ref == new_c_main,
		"R3-P0-1 controlled non-hero switch_room rebinds camera_rig.target_actor & hud.player_actor_ref (0 Freed Object)"
	)

	# --- R3-P0-2: Clover Agent enter_home / go_room / leave_home NEVER hijacks or tears down cid3's stage ---
	_place_resident_near_cell("clover", k.get_home_door_cell(hid2))
	var r_cl_ent_same := submit(ag_a, "enter_home", {"home_id": hid2, "room_id": "main"}, "r3_p02_cl_in_hid2")
	check(
		bool(r_cl_ent_same.get("ok", false))
		and k.indoor_world.is_in_room("clover", hid2, "main")
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and k.player_actor.visible,
		"R3-P0-2 Clover Agent entering cid3's active room materializes on stage without hijacking",
		r_cl_ent_same
	)
	var r_cl_go_bk := submit(ag_a, "go_room", {"room_id": "back"}, "r3_p02_cl_go_bk")
	check(
		bool(r_cl_go_bk.get("ok", false))
		and k.indoor_world.is_in_room("clover", hid2, "back")
		and k.indoor_world.is_in_room(cid3, hid2, "main")
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and not k.player_actor.visible
		and k.get_resident_actor(cid3).visible,
		"R3-P0-2 Clover Agent go_room NEVER hijacks controlled cid3's stage room!",
		r_cl_go_bk
	)
	var r_cl_go_m := submit(ag_a, "go_room", {"room_id": "main"}, "r3_p02_cl_go_m")
	check(bool(r_cl_go_m.get("ok", false)) and k.player_actor.visible, "R3-P0-2 Clover Agent returning to cid3's room re-appears on stage", r_cl_go_m)
	var r_cl_lv := submit(ag_a, "leave_home", {}, "r3_p02_cl_lv")
	check(
		bool(r_cl_lv.get("ok", false))
		and not k.indoor_world.is_indoors("clover")
		and k.indoor_world.is_in_room(cid3, hid2, "main")
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and not k.player_actor.visible
		and k.player_controller.interior_walk == null,
		"R3-P0-2 Clover Agent leave_home NEVER tears down controlled cid3's stage!",
		r_cl_lv
	)
	# Controlled cid3 indoors with FREE camera (view_cid == "") -> Clover Agent enter_home("home_clover") MUST NOT hijack!
	k.set_view_resident("", false)
	_place_resident_near_cell("clover", k.get_home_door_cell("home_clover"))
	var r_cl_ent_fc := submit(ag_a, "enter_home", {"home_id": "home_clover", "room_id": "main"}, "r3_p02_cl_ent_fc")
	check(
		bool(r_cl_ent_fc.get("ok", false))
		and k.indoor_world.is_in_room("clover", "home_clover", "main")
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2,
		"R3-P0-2 Clover Agent enter_home NEVER hijacks stage when controlling cid3 with free camera!",
		r_cl_ent_fc
	)
	submit(ag_a, "leave_home", {}, "r3_p02_cl_lv_fc")
	k.set_view_resident(cid3, true)

	# --- R3-P1-1 (Case B): Viewed non-hero leaves a room STILL occupied by Clover -> stage unmounts cleanly, Clover stays indoors ---
	_place_resident_near_cell("clover", k.get_home_door_cell(hid2))
	submit(ag_a, "enter_home", {"home_id": hid2, "room_id": "main"}, "r3_p11_cl_join")
	k.release_player_control()
	k.set_view_resident(cid3, true)
	_sync_obs(ag_c, cid3)
	check(k.indoor_world.is_in_room("clover", hid2, "main") and k.indoor_world.is_in_room(cid3, hid2, "main"), "R3-P1-1 Case B setup: both Clover and viewed cid3 in hid2/main")
	var r_c3_lv_shared := submit(ag_c, "leave_home", {}, "r3_p11_c3_lv_shared")
	var c3_out_b := k._outdoor_resident_actor(cid3)
	check(
		bool(r_c3_lv_shared.get("ok", false))
		and not k.is_interior_active()
		and k._outdoor_root.visible
		and not k.indoor_world.is_indoors(cid3)
		and k.indoor_world.is_in_room("clover", hid2, "main")
		and not k.player_actor.visible
		and c3_out_b != null and is_instance_valid(c3_out_b) and c3_out_b.is_visible_in_tree()
		and k.camera_rig.target_actor == c3_out_b
		and k.camera_rig.target_actor.is_visible_in_tree(),
		"R3-P1-1 viewed cid3 leave_home unmounts stage even when Clover stays inside, keeping Clover indoors & camera on visible outdoor cid3!",
		r_c3_lv_shared
	)
	submit(ag_a, "leave_home", {}, "r3_p11_cl_out")
	# Controlled cid3 OUTDOORS -> Clover Agent enter_home("home_clover") MUST NOT hijack outdoor view!
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	_place_resident_near_cell("clover", k.get_home_door_cell("home_clover"))
	var r_cl_ent_out := submit(ag_a, "enter_home", {"home_id": "home_clover", "room_id": "main"}, "r3_p02_cl_ent_out")
	check(
		bool(r_cl_ent_out.get("ok", false))
		and k.indoor_world.is_in_room("clover", "home_clover", "main")
		and not k.is_interior_active(),
		"R3-P0-2 Clover Agent enter_home NEVER hijacks stage while player controls outdoor cid3!",
		r_cl_ent_out
	)
	submit(ag_a, "leave_home", {}, "r3_p02_cl_lv_out")
	# Hands-off free camera -> Clover Agent enter_home MUST NOT hijack!
	k.release_player_control()
	k.set_view_resident("", false)
	var r_cl_ent_hf := submit(ag_a, "enter_home", {"home_id": "home_clover", "room_id": "main"}, "r3_p02_cl_ent_hf")
	check(
		bool(r_cl_ent_hf.get("ok", false))
		and k.indoor_world.is_in_room("clover", "home_clover", "main")
		and not k.is_interior_active(),
		"R3-P0-2 Clover Agent enter_home NEVER hijacks hands-off free camera!",
		r_cl_ent_hf
	)
	submit(ag_a, "leave_home", {}, "r3_p02_cl_lv_hf")

	# --- R3-P1-2: Mid-decor-mode control switch closes decor_ui cleanly (no stale pockets/actor, no stage trap) ---
	k.housing.move_resident_home(k, "clover", "starter_uchi", hid2, true)
	k.session.commit_op("system", "r3_p12_distinct_slot0", func() -> Dictionary:
		var pk_c := k.get_resident_pockets(cid3)
		var pk_m := k.get_resident_pockets("starter_uchi")
		for si in range(pk_c.capacity):
			pk_c.slots[si] = {}
		for si in range(pk_m.capacity):
			pk_m.slots[si] = {}
		pk_c.slots[0] = {"id": "furn_wooden_chair", "qty": 1}
		pk_m.slots[0] = {"id": "furn_desk_lamp", "qty": 1}
		return {"ok": true}
	)
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	k.indoor_world.enter_home_for(k, "starter_uchi", hid2, "main", "front", true)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	k.ui_root.open_decor_mode()
	check(
		k.ui_root.is_modal_open("decor_ui")
		and k.interior_stage.decor_mode
		and k.ui_root.decor_ui.pockets == k.get_resident_pockets(cid3),
		"R3-P1-2 setup: decor_ui open for cid3 with cid3 pockets"
	)
	# Switch to co-living roommate starter_uchi -> decor_ui MUST close!
	k.take_player_control("starter_uchi")
	check(
		not k.ui_root.is_modal_open("decor_ui") and not k.interior_stage.decor_mode,
		"R3-P1-2 switching control from cid3 to roommate starter_uchi mid-decor closes decor_ui & exits decor_mode"
	)
	# Reopen for cid3, then switch to outdoor non-resident Clover -> decor_ui closes AND stage unmounts (no stage trap!)
	k.take_player_control(cid3)
	k.ui_root.open_decor_mode()
	check(k.ui_root.is_modal_open("decor_ui"), "R3-P1-2 setup: decor_ui reopened for cid3")
	k.take_player_control("clover")
	check(
		not k.ui_root.is_modal_open("decor_ui")
		and not k.is_interior_active()
		and k.player_actor.visible
		and k.camera_rig.target_actor == k.player_actor,
		"R3-P1-2 switching control mid-decor to outdoor Clover closes decor_ui & unmounts stage cleanly!"
	)
	# Reopen for cid3, then release_player_control -> decor_ui closes!
	k.take_player_control(cid3)
	k.ui_root.open_decor_mode()
	check(k.ui_root.is_modal_open("decor_ui"), "R3-P1-2 setup: decor_ui open before release_player_control")
	k.release_player_control()
	check(
		not k.ui_root.is_modal_open("decor_ui") and not k.interior_stage.decor_mode,
		"R3-P1-2 release_player_control mid-decor closes decor_ui & exits decor_mode"
	)

	# --- R3-P1-3 + R3-P2-2: Non-hero indoor HUD controls (nearby wake pill, decor room switcher, HUD exit) & _is_resident_resting ---
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	var rest_c3 := k.indoor_world.rest_for(k, cid3, "sleep", "r3_bed_1", 0, "player")
	check(bool(rest_c3.get("ok", false)) and k.get_resident_body(cid3).mode == "sleep", "R3-P1-3/P2-2 setup: cid3 sleeping on r3_bed_1", rest_c3)
	# R3-P2-2: _is_resident_resting(cid3) MUST be true while sleeping!
	check(k._is_resident_resting(cid3), "R3-P2-2 _is_resident_resting returns TRUE for sleeping non-hero resident")
	# R3-P1-3: Indoor nearby wake pill works for controlled cid3!
	k._indoor_ctx_prompt_sig = ""
	k._update_indoor_context_prompt(1.0)
	check(
		not k._nearby_entries.is_empty() and String(k._nearby_entries[0].get("label", "")) == "唤醒",
		"R3-P1-3 _update_indoor_context_prompt exposes '唤醒' pill for sleeping controlled cid3",
		k._nearby_entries
	)
	k._on_nearby_entry_selected(0, Vector2.ZERO)
	check(
		k.get_resident_body(cid3).mode == "awake"
		and not k._is_resident_resting(cid3)
		and k.indoor_world.get_slot_occupant(hid2, "main", "r3_bed_1", 0).is_empty(),
		"R3-P1-3/P2-2 clicking '唤醒' nearby pill wakes non-hero cid3, releases bed slot, and _is_resident_resting becomes false!"
	)
	# R3-P1-3: Decor Room Switcher (interior_room_switch_requested) works for controlled cid3 & keeps live actor refs!
	k.ui_root.open_decor_mode()
	check(k.ui_root.is_modal_open("decor_ui") and k.interior_stage.decor_mode, "R3-P1-3 setup: decor_ui open for cid3 room switch")
	k.ui_root.interior_room_switch_requested.emit("back")
	check(
		k.interior_stage.room_id == "back"
		and k.indoor_world.is_in_room(cid3, hid2, "back")
		and k.ui_root.is_modal_open("decor_ui")
		and k.interior_stage.decor_mode
		and is_instance_valid(k.camera_rig.target_actor)
		and is_instance_valid(k.ui_root.hud.player_actor_ref)
		and is_instance_valid(k.ui_root.decor_ui.player_actor),
		"R3-P1-3 interior_room_switch_requested switches room for non-hero cid3 in decor_mode with 0 Freed Object refs!"
	)
	k.ui_root.decor_ui.close_mode()
	k.ui_root.interior_room_switch_requested.emit("main")
	check(k.interior_stage.room_id == "main" and k.indoor_world.is_in_room(cid3, hid2, "main"), "R3-P1-3 interior_room_switch_requested switches non-hero cid3 back to main")
	# R3-P1-3: HUD Exit (exit_interior_requested) exits controlled non-hero cid3 cleanly!
	k.ui_root.exit_interior_requested.emit()
	check(
		not k.indoor_world.is_indoors(cid3) and not k.is_interior_active(),
		"R3-P1-3 exit_interior_requested cleanly exits controlled non-hero cid3 outdoors & unmounts stage!"
	)
	k.indoor_world.exit_home_for(k, "starter_uchi", true)

	# --- R3-P1-4: IsleHouseRenovationModal closes on control switch, gates _move_home_rect & begin_home_relocation ---
	k.take_player_control(cid3)
	k.ui_root.open_renovation("structure", hid2)
	var rm = k.ui_root.renovation_modal
	rm.size = Vector2(1320, 828)
	rm._layout_dirty = true
	rm._compute_layout_and_buttons()
	check(k.ui_root.is_modal_open("renovation_modal") and rm._move_home_rect.has_area(), "R3-P1-4 authorized resident cid3 sees '住宅迁移' button on own hid2")
	# Switching control to non-resident Clover MUST close renovation_modal!
	k.take_player_control("clover")
	check(not k.ui_root.is_modal_open("renovation_modal"), "R3-P1-4 switching control closes IsleHouseRenovationModal")
	# Even if forced open for non-resident Clover on hid2, _move_home_rect is hidden & begin_home_relocation is blocked!
	rm.open_modal("structure", hid2)
	rm.size = Vector2(1320, 828)
	rm._layout_dirty = true
	rm._compute_layout_and_buttons()
	check(not rm._move_home_rect.has_area(), "R3-P1-4 '住宅迁移' rect is hidden for unauthorized non-resident Clover")
	k.begin_home_relocation(hid2)
	check(not k.is_building_place_mode(), "R3-P1-4 begin_home_relocation blocks unauthorized non-resident Clover on hid2")
	rm.close_modal()
	# Hands-off (controlled_cid == "") MUST block begin_home_relocation AND _commit_building_place_at_cursor!
	k.release_player_control()
	k.begin_home_relocation(hid2)
	check(not k.is_building_place_mode(), "R3-P1-4 begin_home_relocation blocks hands-off controlled_cid==''")
	# Authorized cid3 enters move_home for hid2, then control switch cancels move_home placement mode!
	k.take_player_control(cid3)
	k.begin_home_relocation(hid2)
	check(
		k.is_building_place_mode()
		and String(k._building_place_mode.get("kind", "")) == "move_home"
		and String(k._building_place_mode.get("target_home_id", "")) == hid2,
		"R3-P1-4 authorized cid3 enters move_home placement mode targeting hid2",
		k._building_place_mode
	)
	k.release_player_control()
	check(not k.is_building_place_mode(), "R3-P1-4 release_player_control cancels active move_home placement mode")
	# Direct commit guard when unauthorized (forged placement state while hands-off)
	var h2_cell_before := Vector2i(int(k.homes.get_home_placement(hid2, k.tile_map).get("cx", -1)), int(k.homes.get_home_placement(hid2, k.tile_map).get("cz", -1)))
	var h1_cell_before := k.onboarding.player_tent_cell
	var reloc_site := _find_new_home_site(2, [k.onboarding.player_tent_cell, site2, site3])
	check(reloc_site.x >= 0, "R3-P1-4 setup: found valid relocation target cell for hid2", reloc_site)
	var fp_h2 := k._get_home_footprint(hid2)
	k._building_place_mode = {
		"kind": "move_home",
		"is_relocate": true,
		"move_yard": true,
		"home_id": hid2,
		"target_home_id": hid2,
		"site": reloc_site,
		"footprint": Rect2i(reloc_site, Vector2i(int(fp_h2["w"]), int(fp_h2["h"]))),
		"valid": true,
		"reason": "",
	}
	var bad_commit: Dictionary = k._commit_building_place_at_cursor()
	var h2_pl_after_bad: Dictionary = k.homes.get_home_placement(hid2, k.tile_map)
	check(
		not bool(bad_commit.get("ok", true))
		and String(bad_commit.get("reason", "")) == "forbidden"
		and Vector2i(int(h2_pl_after_bad.get("cx", -1)), int(h2_pl_after_bad.get("cz", -1))) == h2_cell_before,
		"R3-P1-4 _commit_building_place_at_cursor rejects unauthorized hands-off relocation with forbidden & preserves hid2 cell",
		bad_commit
	)
	# Authorized cid3 commits relocation of hid2 -> moves ONLY hid2 (NOT home_clover)!
	k.take_player_control(cid3)
	k.begin_home_relocation(hid2)
	k._building_place_mode["site"] = reloc_site
	k._building_place_mode["footprint"] = Rect2i(reloc_site, Vector2i(int(fp_h2["w"]), int(fp_h2["h"])))
	k._building_place_mode["valid"] = true
	var reloc_focus_w: Vector3 = k.tile_map.cell_center_world(reloc_site.x + int(fp_h2["w"]) / 2, reloc_site.y + int(fp_h2["h"]) / 2)
	k.camera_rig.snap_immediate(reloc_focus_w + Vector3(0.0, 0.0, 2.8))
	await process_frame
	await process_frame
	var ok_commit: Dictionary = k._commit_building_place_at_cursor()
	var h2_pl_after_ok: Dictionary = k.homes.get_home_placement(hid2, k.tile_map)
	check(
		bool(ok_commit.get("ok", false))
		and Vector2i(int(h2_pl_after_ok.get("cx", -1)), int(h2_pl_after_ok.get("cz", -1))) == reloc_site
		and k.onboarding.player_tent_cell == h1_cell_before,
		"R3-P1-4 authorized cid3 relocates specific hid2 without touching home_clover!",
		{"ok_commit": ok_commit, "h2_pl": h2_pl_after_ok, "h1_cell": k.onboarding.player_tent_cell}
	)

	# --- R3-P2-1: Outdoor nearby prompts, room-draft apply/discard, & home_modal -> open_renovation ---
	# Move Clover to hid2 and cid3 to home_clover (Clover owns hid2; cid3 owns home_clover; hid3 is empty)
	k.housing.move_resident_home(k, "clover", "clover", hid2, true)
	k.housing.move_resident_home(k, "clover", cid3, "home_clover", true)
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	# 1. Outdoor nearby prompts at cid3's home_clover: NOT "我的家", NO storage/upgrade, home_id == "home_clover"
	var h1_door := k.get_home_door_cell("home_clover")
	_place_resident_near_cell("clover", h1_door)
	k._ctx_prompt_sig = ""
	k._update_context_prompt(h1_door, 1.0)
	var ph1_ent: Dictionary = {}
	for e_v in k._nearby_entries:
		if String((e_v as Dictionary).get("key", "")) == "player_home":
			ph1_ent = e_v as Dictionary
			break
	var ph1_acts: Array = ph1_ent.get("actions", []) as Array
	var ph1_kinds := ph1_acts.map(func(a): return String((a as Dictionary).get("kind", "")))
	check(
		not ph1_ent.is_empty()
		and String(ph1_ent.get("label", "")) != "我的家"
		and not ph1_kinds.has("open_home_storage")
		and not ph1_kinds.has("open_home_upgrade")
		and String((ph1_acts[0] as Dictionary).get("home_id", "")) == "home_clover",
		"R3-P2-1 outdoor nearby prompt at cid3's home_clover omits storage/upgrade, avoids '我的家', and tags home_id",
		ph1_ent
	)
	# 2. Outdoor nearby prompts at Clover's OWN moved hid2: "我的家" + storage + upgrade, ALL tagged home_id == hid2
	var h2_door := k.get_home_door_cell(hid2)
	_place_resident_near_cell("clover", h2_door)
	k._ctx_prompt_sig = ""
	k._update_context_prompt(h2_door, 1.0)
	var ph2_ent: Dictionary = {}
	for e_v in k._nearby_entries:
		if String((e_v as Dictionary).get("key", "")) == "player_home_" + hid2:
			ph2_ent = e_v as Dictionary
			break
	var ph2_acts: Array = ph2_ent.get("actions", []) as Array
	var ph2_kinds := ph2_acts.map(func(a): return String((a as Dictionary).get("kind", "")))
	var ph2_all_tagged := not ph2_acts.is_empty()
	for a_v in ph2_acts:
		if String((a_v as Dictionary).get("home_id", "")) != hid2:
			ph2_all_tagged = false
	check(
		not ph2_ent.is_empty()
		and String(ph2_ent.get("label", "")) == "我的家"
		and ph2_kinds.has("open_home_storage")
		and ph2_kinds.has("open_home_upgrade")
		and ph2_all_tagged,
		"R3-P2-1 outdoor nearby prompt at Clover's moved hid2 shows '我的家' + storage + upgrade all tagged with hid2",
		ph2_ent
	)
	# 3. Room-draft apply & discard act on active stage home (hid2) & enforce _require_home_management_control!
	k.enter_player_home("main", hid2)
	var seed_rd_r: Dictionary = k.session.commit_op("system", "r3_p21_seed_room_drafts", func() -> Dictionary:
		h2.renovation.room_drafts.clear()
		var r_dd := h2.renovation.add_room_draft("clover", "main", "舍弃草案", "", [{"kind": "move", "uid": "r3_chair_1", "x2": 1, "z2": -2, "rot": 0}], h2, k.db, {}, k.clock)
		var r_da := h2.renovation.add_room_draft("clover", "main", "应用草案", "", [{"kind": "move", "uid": "r3_chair_1", "x2": 1, "z2": -2, "rot": 0}], h2, k.db, {}, k.clock)
		h1.renovation.room_drafts.clear()
		h1.renovation.add_room_draft("clover", "main", "保留主屋草案", "", [], h1, k.db, {"theme": "oak_warm"}, k.clock)
		return {
			"ok": true,
			"disc_id": String((r_dd.get("room_draft", {}) as Dictionary).get("id", "")),
			"app_id": String((r_da.get("room_draft", {}) as Dictionary).get("id", "")),
		}
	)
	var rd_disc_id := String(seed_rd_r.get("disc_id", ""))
	var rd_app_id := String(seed_rd_r.get("app_id", ""))
	check(not rd_disc_id.is_empty() and not rd_app_id.is_empty() and h1.renovation.room_drafts.size() == 1, "R3-P2-1 setup: seeded room drafts on h2 & h1", [rd_disc_id, rd_app_id, h1.renovation.room_drafts.size()])
	# Unauthorized non-resident cid3 cannot discard or apply hid2's room draft
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	k.take_player_control(cid3)
	k._on_room_draft_discard_requested(rd_disc_id)
	k._on_room_draft_apply_requested(rd_app_id, {})
	check(h2.renovation.room_drafts.size() == 2, "R3-P2-1 unauthorized non-resident cid3 blocked from discarding/applying hid2 room drafts", h2.renovation.room_drafts.size())
	# Authorized non-hero roommate starter_uchi CAN discard hid2's room draft (not player_only rejected!)
	k.indoor_world.enter_home_for(k, "starter_uchi", hid2, "main", "front", true)
	k.take_player_control("starter_uchi")
	k._on_room_draft_discard_requested(rd_disc_id)
	check(h2.renovation.room_drafts.size() == 1 and h1.renovation.room_drafts.size() == 1, "R3-P2-1 authorized non-hero roommate starter_uchi discards room draft on active stage hid2 only", [h2.renovation.room_drafts.size(), h1.renovation.room_drafts.size()])
	k.indoor_world.exit_home_for(k, "starter_uchi", true)
	# Authorized Clover applies hid2's room draft without touching h1!
	k.take_player_control("clover")
	k._on_room_draft_apply_requested(rd_app_id, {})
	var ch_moved := h2.find_room_item("main", "r3_chair_1")
	var rd_apply_rec: Dictionary = h2.renovation.get_room_draft(rd_app_id)
	check(
		String(rd_apply_rec.get("status", "")) == "applied"
		and h1.renovation.room_drafts.size() == 1
		and int(ch_moved.get("x2", 99)) == 1,
		"R3-P2-1 _on_room_draft_apply_requested applies on active stage hid2 without touching home_clover",
		{"rd_apply": rd_apply_rec, "h1_drafts": h1.renovation.room_drafts.size(), "chair": ch_moved}
	)
	k.indoor_world.exit_home_for(k, cid3, true)
	k.exit_interior()
	# 4. home_modal -> open_renovation passes m.home.bound_home_id (opening hid3, NOT home_clover/hid2!)
	k.ui_root.open_home("storage", hid3)
	check(k.ui_root.is_modal_open("home_modal") and k.ui_root.home_modal.home.bound_home_id == hid3, "R3-P2-1 setup: home_modal bound to empty secondary home hid3")
	k.ui_root.home_modal.open_renovation_requested.emit("structure")
	check(
		k.ui_root.is_modal_open("renovation_modal")
		and k.ui_root.renovation_modal._resolve_bound_home_id() == hid3,
		"R3-P2-1 home_modal -> open_renovation opens renovation_modal bound to hid3 (not hardcoded home_clover)!",
		k.ui_root.renovation_modal._resolve_bound_home_id()
	)
	k.ui_root.close_all_modals(true)

	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())
	await _close_k()


# =============================================================================
# 14. Round 4 Adversarial Regression Suite (All 5 Findings: 2 P0, 1 P1, 2 P2)
# =============================================================================
func _key_ev(code: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	return ev


func _check_14_round4_adversarial_regressions() -> void:
	var slot_dir := base_dir.path_join("r4_adv")
	var cid3 := await _setup_active_tri_homestead("p4_r4_adv", slot_dir)
	var r4_setup_r: Dictionary = k.session.commit_op("system", "r4_setup_unlock_and_resources", func() -> Dictionary:
		k.island_eval.island_designer_unlocked = true
		k.onboarding.unlock_app("designer")
		k.wallet.abd_bells = 300000
		k.get_resident_wallet(cid3).abd_bells = 300000
		k.get_resident_wallet("starter_uchi").abd_bells = 300000
		if not k.nook_stop.redeemed_once.has("harbor_pass"):
			k.nook_stop.redeemed_once.append("harbor_pass")
		return {"ok": true}
	)
	check(bool(r4_setup_r.get("ok", false)), "R4 setup: committed designer/bells/harbor_pass", r4_setup_r)

	var site2 := _find_new_home_site(2, [k.onboarding.player_tent_cell])
	check(site2.x >= 0, "R4 setup: found free site for hid2", site2)
	var b2 := k.build_new_home_op(site2, 2, cid3, "海风别墅")
	check(bool(b2.get("ok", false)), "R4 setup: built hid2 stage 2 for cid3", b2)
	var hid2 := String(b2.get("home_id", ""))

	var site3 := _find_new_home_site(1, [k.onboarding.player_tent_cell, site2])
	check(site3.x >= 0, "R4 setup: found free site for hid3", site3)
	var b3 := k.build_new_home_op(site3, 1, "", "向阳新居")
	check(bool(b3.get("ok", false)), "R4 setup: built hid3 stage 1", b3)
	var hid3 := String(b3.get("home_id", ""))

	var h1 := k.get_home_by_id("home_clover")
	var h2 := k.get_home_by_id(hid2)
	var h3 := k.get_home_by_id(hid3)
	k.session.commit_op("system", "r4_setup_homes_and_furniture", func() -> Dictionary:
		if h1.stage < 1:
			var u1 := h1.request_house_upgrade(k.onboarding, false, k.tile_map, k.nook_miles)
			if bool(u1.get("ok", false)):
				h1.complete_pending_upgrade(k.tile_map, k.nook_miles, k.db)
		if not h2.rooms.has("back"):
			var bp2 := h2.get_effective_blueprint()
			(bp2["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
			bp2["connections"] = IsleHouseBlueprintRef.build_default_connections((bp2["rooms"] as Dictionary).keys())
			h2.renovation.current_blueprint = bp2
			h2.renovation.blueprint_rev = maxi(1, h2.renovation.blueprint_rev + 1)
			h2.renovation.invalidate_cache()
			h2.rooms["back"] = {"theme": "oak_warm", "items": []}
		h1.rooms["main"]["items"] = [
			{"uid": "r4_h1_bed", "id": "camp_cot", "x2": -4, "z2": -3, "rot": 0, "variant": "", "meta": {}},
			{"uid": "r4_h1_chair", "id": "furn_wooden_chair", "x2": 3, "z2": -2, "rot": 0, "variant": "", "meta": {}},
		]
		h2.rooms["main"]["items"] = [
			{"uid": "r4_h2_bed", "id": "camp_cot", "x2": -5, "z2": -3, "rot": 0, "variant": "", "meta": {}},
			{"uid": "r4_h2_chair", "id": "furn_wooden_chair", "x2": 3, "z2": -2, "rot": 0, "variant": "", "meta": {}},
		]
		h2.rooms["back"]["items"] = [
			{"uid": "r4_h2_back_bed", "id": "camp_cot", "x2": -3, "z2": -2, "rot": 0, "variant": "", "meta": {}},
			{"uid": "r4_h2_back_chair", "id": "furn_wooden_chair", "x2": 3, "z2": -2, "rot": 0, "variant": "", "meta": {}},
		]
		h3.rooms["main"]["items"] = [
			{"uid": "r4_h3_bed", "id": "camp_cot", "x2": -4, "z2": -3, "rot": 0, "variant": "", "meta": {}},
			{"uid": "r4_h3_chair", "id": "furn_wooden_chair", "x2": 3, "z2": -2, "rot": 0, "variant": "", "meta": {}},
		]
		return {"ok": true}
	)

	# Co-live starter_uchi in hid2 so we can test P6A (roommate spectating) cleanly
	k.housing.move_resident_home(k, "clover", "starter_uchi", hid2, true)
	var gw := k.resident_gateway
	var ag_a := login("clover", 4401)
	var ag_c := login(cid3, 4403)

	# =========================================================================
	# R4-P0-1 (P3A..P3D): Clover hero_life, Agent start_activity, & stage signals
	# =========================================================================
	# --- P3A: Moved Clover autonomous arrive({"rest": "sleep"}) enters hid3 off-stage, NEVER hijacks cid3's hid2/main ---
	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	k.housing.move_resident_home(k, "clover", "clover", hid3, true)
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	check(
		k.is_interior_active() and k.get_active_stage_home_id() == hid2 and k.interior_stage.room_id == "main",
		"R4-P0-1 P3A setup: controlled cid3 mounted in hid2/main"
	)
	var h3_door := k.get_home_door_cell(hid3)
	_place_resident_near_cell("clover", h3_door)
	k.hero_life.generation += 1
	k.hero_life.walking = true
	k.hero_life._active_local_rest = true
	k.hero_life.arrive(k, {"rest": "sleep", "generation": k.hero_life.generation})
	check(
		k.indoor_world.is_in_home("clover", hid3)
		and k.indoor_world.get_home_id("clover") == hid3
		and k.villagers.life.mode == "sleep"
		and String(k.villagers.life.bed.get("home_id", "")) == hid3
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and k.indoor_world.is_in_room(cid3, hid2, "main"),
		"R4-P0-1 P3A autonomous Clover arrive(rest) enters moved home hid3 off-stage (never home_clover, zero hijack of cid3 stage!)",
		{"cl_hid": k.indoor_world.get_home_id("clover"), "stage_hid": k.get_active_stage_home_id(), "bed": k.villagers.life.bed}
	)
	k.wake_resident("clover", "system")
	k.hero_life.leave_home = true
	k.hero_life.player_hold = 0.0
	k.hero_life.tick(k, 0.05)
	check(
		not k.indoor_world.is_indoors("clover")
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.indoor_world.is_in_room(cid3, hid2, "main"),
		"R4-P0-1 P3A off-stage Clover tick(leave_home) exits hid3 cleanly without unmounting cid3's stage"
	)

	# --- P3B: Autonomous Clover _enter(home) & _enter(shop) NEVER hijack cid3's indoor/outdoor view ---
	k.hero_life._enter(k, {"kind": "sit", "room": "main", "uid": "r4_h3_chair"})
	check(
		k.indoor_world.is_in_home("clover", hid3)
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main",
		"R4-P0-1 P3B autonomous Clover _enter(home) enters hid3 off-stage without hijacking cid3's hid2 stage",
		{"cl_hid": k.indoor_world.get_home_id("clover"), "stage_site": k.interior_stage.site_id}
	)
	k.exit_interior_for_clover()
	# Now move cid3 outdoors and test _enter(shop)
	k.indoor_world.exit_home_for(k, cid3, false)
	check(not k.is_interior_active() and k.controlled_cid == cid3 and k.view_cid == cid3, "R4-P0-1 P3B setup: cid3 controlled outdoors")
	k.hero_life._enter(k, {"kind": "shop", "room": "left"})
	check(
		not k.is_interior_active(),
		"R4-P0-1 P3B autonomous Clover _enter(shop) does NOT hijack outdoor cid3 into manager_cabin"
	)

	# --- P3C: Shared hid2/main room (with Clover placed on stage first, then controlled cid3) — tick(leave_home), arrive(browse/bedroom), & stage signals NEVER hijack ---
	k.housing.move_resident_home(k, "clover", "clover", "home_clover", true)
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	k.enter_player_home("main", hid2)
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	check(
		k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and k.interior_stage.player_actor_placed
		and k.indoor_world.is_in_room("clover", hid2, "main")
		and k.indoor_world.is_in_room(cid3, hid2, "main"),
		"R4-P0-1 P3C setup: Clover (player_actor_placed=true) & controlled cid3 share hid2/main"
	)
	# (1) arrive(browse) to back room
	k.hero_life.generation += 1
	k.hero_life.walking = true
	k.hero_life.indoors = true
	k.hero_life.arrive(k, {"browse": {"kind": "sit", "room": "back", "uid": "r4_h2_back_chair"}, "site": "home:" + hid2, "room": "back", "entry": "front", "generation": k.hero_life.generation})
	check(
		k.indoor_world.is_in_room("clover", hid2, "back")
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and k.indoor_world.is_in_room(cid3, hid2, "main"),
		"R4-P0-1 P3C arrive(browse) moves only Clover to back without switching cid3's stage!"
	)
	# (2) arrive(bedroom) from shared main -> back
	k.hero_life.interrupt(k, false)
	k.indoor_world.switch_room_for(k, "clover", "main", "back")
	k.hero_life.generation += 1
	k.hero_life.walking = true
	k.hero_life.walking_to_bed = true
	k.hero_life._active_local_rest = true
	k.hero_life.arrive(k, {"bedroom": "back", "entry": "front", "rest": "sleep", "generation": k.hero_life.generation})
	check(
		k.indoor_world.is_in_room("clover", hid2, "back")
		and k.villagers.life.mode == "sleep"
		and k.is_interior_active()
		and k.interior_stage.room_id == "main"
		and k.indoor_world.is_in_room(cid3, hid2, "main"),
		"R4-P0-1 P3C arrive(bedroom) puts Clover to sleep in back off-stage without switching cid3's stage!"
	)
	k.wake_resident("clover", "system")
	# (3) tick(leave_home) while sharing hid2/main
	k.indoor_world.switch_room_for(k, "clover", "main", "back")
	k.hero_life.leave_home = true
	k.hero_life.player_hold = 0.0
	k.hero_life.tick(k, 0.05)
	check(
		not k.indoor_world.is_indoors("clover")
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and k.indoor_world.is_in_room(cid3, hid2, "main"),
		"R4-P0-1 P3C tick(leave_home) removes only Clover without unmounting cid3's stage!"
	)
	# (4) Direct interior_stage room_switch_requested & exit_requested signals while sharing hid2/main
	k.indoor_world.enter_home_for(k, "clover", hid2, "main", "front", true)
	k.interior_stage.room_switch_requested.emit("back", "front")
	check(
		k.indoor_world.is_in_room("clover", hid2, "back")
		and k.is_interior_active()
		and k.interior_stage.room_id == "main"
		and k.indoor_world.is_in_room(cid3, hid2, "main"),
		"R4-P0-1 P3C room_switch_requested signal moves only Clover without switching cid3's stage!"
	)
	k.indoor_world.switch_room_for(k, "clover", "main", "back")
	k.interior_stage.exit_requested.emit()
	check(
		not k.indoor_world.is_indoors("clover")
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and k.indoor_world.is_in_room(cid3, hid2, "main"),
		"R4-P0-1 P3C exit_requested signal exits only Clover without unmounting cid3's stage!"
	)
	# (5) interior_stage.tick() mat trigger with player_actor_placed == true while stage follows cid3
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	k.enter_player_home("main", hid2)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	var ex_rect_r4: Rect2 = k.interior_stage.current_mask_info.get("exit_rect", Rect2()) as Rect2
	if ex_rect_r4.has_area():
		k.interior_stage._entry_cooldown_s = 0.0
		k.player_actor.current_anchor_pos = Vector3(ex_rect_r4.get_center().x, 0.0, ex_rect_r4.get_center().y)
		k.player_actor.position = k.player_actor.current_anchor_pos
		var prev_pc: Variant = k.interior_stage.player_controller
		k.interior_stage.player_controller = null
		k.interior_stage.tick(0.05)
		k.interior_stage.player_controller = prev_pc
		check(
			not k.indoor_world.is_indoors("clover")
			and k.is_interior_active()
			and k.get_active_stage_home_id() == hid2
			and k.interior_stage.room_id == "main"
			and k.indoor_world.is_in_room(cid3, hid2, "main"),
			"R4-P0-1 P3C interior_stage.tick exit_rect trigger exits only Clover without unmounting cid3's stage!"
		)

	# --- P3D: Clover Agent start_activity("sit") while cid3 controlled indoors in hid2/main NEVER hijacks ---
	ag_a = login("clover", 4402)
	_sync_obs(ag_a, "clover")
	var h1_door_r4 := k.get_home_door_cell("home_clover")
	_place_resident_near_cell("clover", h1_door_r4)
	k.player_actor.current_anchor_pos = k.hero_life.home_door(k)
	k.player_actor.position = k.player_actor.current_anchor_pos
	var sa_res := submit(ag_a, "start_activity", {"kind": "sit"}, "r4_p3d_start_act")
	check(
		bool(sa_res.get("ok", false))
		and k.indoor_world.is_in_home("clover", "home_clover")
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.interior_stage.room_id == "main"
		and k.indoor_world.is_in_room(cid3, hid2, "main"),
		"R4-P0-1 P3D Clover Agent start_activity('sit') enters home_clover off-stage without hijacking cid3's hid2 stage!",
		{"sa_res": sa_res, "cl_hid": k.indoor_world.get_home_id("clover"), "stage_hid": k.get_active_stage_home_id()}
	)
	k.hero_life.interrupt(k, false)
	k.exit_interior_for_clover()
	k.indoor_world.exit_home_for(k, cid3, false)

	# =========================================================================
	# R4-P1-1 (P4A..P4B): Explicit-control cross-resident view_cid follows outdoor resident indoors
	# =========================================================================
	# --- P4A: Explicit Clover control, view_cid == cid3 outdoors -> cid3 enters hid2 -> stage mounts & camera visible! ---
	k.take_player_control("clover")
	k.set_view_resident(cid3, true)
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	check(
		not k.is_interior_active()
		and k.controlled_cid == "clover"
		and k.has_explicit_player_control("clover")
		and k.view_cid == cid3
		and IsleIndoorWorldRef.stage_follows_resident(k, cid3),
		"R4-P1-1 P4A setup: explicit Clover control spectating outdoor cid3 reports stage_follows_resident(cid3)==true"
	)
	_sync_obs(ag_c, cid3)
	var p4a_ent := submit(ag_c, "enter_home", {"home_id": hid2, "room_id": "main"}, "r4_p4a_ent")
	check(
		bool(p4a_ent.get("ok", false))
		and k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and k.camera_rig.target_actor != null
		and is_instance_valid(k.camera_rig.target_actor)
		and k.camera_rig.target_actor.visible
		and k.camera_rig.target_actor.is_visible_in_tree(),
		"R4-P1-1 P4A spectated outdoor cid3 entering hid2 mounts stage & keeps camera_rig.target_actor visible!",
		p4a_ent
	)
	var p4a_lv := submit(ag_c, "leave_home", {}, "r4_p4a_lv")
	check(
		bool(p4a_lv.get("ok", false))
		and not k.is_interior_active()
		and k.camera_rig.target_actor != null
		and is_instance_valid(k.camera_rig.target_actor)
		and k.camera_rig.target_actor.visible,
		"R4-P1-1 P4A spectated cid3 leaving hid2 unmounts stage & keeps outdoor camera target visible",
		p4a_lv
	)

	# --- P4B: Explicit cid3 control, view_cid == "clover" outdoors -> Clover enters home_clover -> stage mounts & camera visible! ---
	k.take_player_control(cid3)
	k.set_view_resident("clover", true)
	_place_resident_near_cell("clover", k.get_home_door_cell("home_clover"))
	check(
		not k.is_interior_active()
		and k.controlled_cid == cid3
		and k.view_cid == "clover"
		and IsleIndoorWorldRef.stage_follows_resident(k, "clover"),
		"R4-P1-1 P4B setup: explicit cid3 control spectating outdoor Clover reports stage_follows_resident('clover')==true"
	)
	_sync_obs(ag_a, "clover")
	var p4b_ent := submit(ag_a, "enter_home", {"home_id": "home_clover", "room_id": "main"}, "r4_p4b_ent")
	check(
		bool(p4b_ent.get("ok", false))
		and k.is_interior_active()
		and k.get_active_stage_home_id() == "home_clover"
		and k.camera_rig.target_actor == k.player_actor
		and k.player_actor.visible
		and k.player_actor.is_visible_in_tree(),
		"R4-P1-1 P4B spectated outdoor Clover entering home_clover mounts stage & keeps player_actor visible!",
		p4b_ent
	)
	var p4b_lv := submit(ag_a, "leave_home", {}, "r4_p4b_lv")
	check(
		bool(p4b_lv.get("ok", false))
		and not k.is_interior_active()
		and k.camera_rig.target_actor == k.player_actor
		and k.player_actor.visible,
		"R4-P1-1 P4B spectated Clover leaving home_clover unmounts stage & keeps outdoor player_actor visible",
		p4b_lv
	)

	# =========================================================================
	# R4-P0-2 (P5A..P5D): begin_home_relocation, depart_mystery_tour, depart_to_harbor
	# =========================================================================
	# --- P5A: begin_home_relocation(hid2) while controlled cid3 shares hid2/main with Clover ---
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	k.enter_player_home("main", hid2)
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	k.begin_home_relocation(hid2)
	check(
		k.is_building_place_mode()
		and String(k._building_place_mode.get("kind", "")) == "move_home"
		and String(k._building_place_mode.get("target_home_id", "")) == hid2
		and not k.is_interior_active()
		and k._outdoor_root.visible
		and not k.indoor_world.is_indoors(cid3)
		and k.indoor_world.is_in_home("clover", hid2),
		"R4-P0-2 P5A begin_home_relocation(hid2) enters placement mode, exits ONLY cid3, unmounts stage & NEVER evicts Clover!",
		{"placing": k.is_building_place_mode(), "stage": k.is_interior_active(), "cid3_in": k.indoor_world.is_indoors(cid3), "cl_in": k.indoor_world.is_indoors("clover")}
	)
	k.cancel_building_place_mode(true)
	check(
		k.camera_rig.target_actor != null
		and is_instance_valid(k.camera_rig.target_actor)
		and k.camera_rig.target_actor.visible
		and k.camera_rig.target_actor.is_visible_in_tree(),
		"R4-P0-2 P5A cancelling relocation leaves camera_rig.target_actor valid & visible"
	)
	k.indoor_world.exit_home_for(k, "clover", true)

	# --- P5B: begin_home_relocation(hid2) for indoor cid3 ALONE, then cancel -> camera_rig.target_actor visible! ---
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", false)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	check(k.is_interior_active() and k.indoor_world.is_in_home(cid3, hid2), "R4-P0-2 P5B setup: cid3 alone in hid2/main")
	k.begin_home_relocation(hid2)
	check(k.is_building_place_mode() and not k.is_interior_active(), "R4-P0-2 P5B enters placement mode & unmounts stage")
	k.cancel_building_place_mode(true)
	check(
		not k.is_interior_active()
		and not k.indoor_world.is_indoors(cid3)
		and k.camera_rig.target_actor != null
		and is_instance_valid(k.camera_rig.target_actor)
		and k.camera_rig.target_actor.visible
		and k.camera_rig.target_actor.is_visible_in_tree(),
		"R4-P0-2 P5B cancelling relocation leaves cid3 outdoors with visible camera_rig.target_actor!"
	)

	# --- P5C: depart_mystery_tour() & depart_to_harbor(true) when Clover & controlled cid3 share hid2/main ---
	k.session.commit_op("system", "r4_p5_tickets", func() -> Dictionary:
		k.pockets.add_item("nook_miles_ticket", 2)
		return {"ok": true}
	)
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	k.enter_player_home("main", hid2)
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	var dep_p5c_t := k.depart_mystery_tour()
	check(
		bool(dep_p5c_t.get("ok", false))
		and k.mystery_tour.is_active
		and not k.is_interior_active()
		and k._outdoor_root.visible
		and not k.indoor_world.is_indoors("clover")
		and k.player_actor.visible
		and k.indoor_world.is_indoors(cid3)
		and k.controlled_cid == "clover"
		and k.view_cid == "clover",
		"R4-P0-2 P5C depart_mystery_tour from shared room unmounts stage, evacuates Clover, keeps _outdoor_root & player_actor visible!",
		dep_p5c_t
	)
	k.return_from_mystery_tour()

	# Same P5C for depart_to_harbor(true, "clover") (Phase 5B defaults empty explicit_cid to controlled_cid!)
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	k.enter_player_home("main", hid2)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	var dep_p5c_h := k.depart_to_harbor(true, "clover")
	check(
		bool(dep_p5c_h.get("ok", false))
		and k.is_on_harbor()
		and not k.is_interior_active()
		and k._outdoor_root.visible
		and not k.indoor_world.is_indoors("clover")
		and k.player_actor.visible
		and k.indoor_world.is_indoors(cid3)
		and k.controlled_cid == "clover"
		and k.view_cid == "clover",
		"R4-P0-2 P5C depart_to_harbor from shared room unmounts stage, evacuates Clover, keeps _outdoor_root & player_actor visible!",
		dep_p5c_h
	)
	k.return_from_harbor()
	k.indoor_world.exit_home_for(k, cid3, true)

	# --- P5D: depart_mystery_tour() & depart_to_harbor(true) when Clover is off-stage indoors while controlling outdoor cid3 ---
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	k.indoor_world.enter_home_for(k, "clover", "home_clover", "main", "front", false)
	check(
		not k.is_interior_active() and k.indoor_world.is_indoors("clover") and not k.player_actor.visible,
		"R4-P0-2 P5D setup: Clover off-stage indoors while controlling outdoor cid3"
	)
	var dep_p5d_t := k.depart_mystery_tour()
	check(
		bool(dep_p5d_t.get("ok", false))
		and k.mystery_tour.is_active
		and not k.is_interior_active()
		and not k.indoor_world.is_indoors("clover")
		and k.player_actor.visible
		and k.controlled_cid == "clover",
		"R4-P0-2 P5D depart_mystery_tour evacuates off-stage indoor Clover & restores player_actor.visible!",
		dep_p5d_t
	)
	k.return_from_mystery_tour()

	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	k.indoor_world.enter_home_for(k, "clover", "home_clover", "main", "front", false)
	var dep_p5d_h := k.depart_to_harbor(true, "clover")
	check(
		bool(dep_p5d_h.get("ok", false))
		and k.is_on_harbor()
		and not k.is_interior_active()
		and not k.indoor_world.is_indoors("clover")
		and k.player_actor.visible
		and k.controlled_cid == "clover",
		"R4-P0-2 P5D depart_to_harbor evacuates off-stage indoor Clover & restores player_actor.visible!",
		dep_p5d_h
	)
	k.return_from_harbor()

	# =========================================================================
	# R4-P2-1 (P6A): open_decor_mode() off-stage guard + KEY_H/KEY_L non-hero parity
	# =========================================================================
	k.indoor_world.enter_home_for(k, "starter_uchi", hid2, "main", "front", true)
	k.take_player_control(cid3)
	k.set_view_resident("starter_uchi", true)
	check(
		k.is_interior_active()
		and k.get_active_stage_home_id() == hid2
		and not k.is_controlled_resident_on_active_stage(),
		"R4-P2-1 P6A setup: outdoor controlled cid3 spectating roommate starter_uchi in hid2/main"
	)
	k.ui_root.open_decor_mode()
	check(
		not k.ui_root.is_modal_open("decor_ui"),
		"R4-P2-1 P6A open_decor_mode refuses off-stage outdoor controlled cid3 spectating roommate room"
	)
	var h2_ceil_p6a := h2.is_ceiling_light_on("main")
	k.ui_root.hud.in_interior = true
	k.ui_root.hud.interior_editable = true
	k.ui_root._unhandled_input(_key_ev(KEY_H))
	k.ui_root._unhandled_input(_key_ev(KEY_L))
	check(
		not k.ui_root.is_modal_open("decor_ui") and h2.is_ceiling_light_on("main") == h2_ceil_p6a,
		"R4-P2-1 P6A KEY_H and KEY_L both refused when controlled cid3 is off-stage"
	)
	# Positive check: when controlled cid3 IS physically on active stage hid2/main, KEY_L & KEY_H both work!
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", false)
	k.set_view_resident(cid3, true)
	check(k.is_controlled_resident_on_active_stage(), "R4-P2-1 positive setup: controlled cid3 physically on active stage hid2/main")
	k.ui_root.hud.in_interior = true
	k.ui_root.hud.interior_editable = true
	k.ui_root._unhandled_input(_key_ev(KEY_L))
	check(
		h2.is_ceiling_light_on("main") != h2_ceil_p6a,
		"R4-P2-1 positive KEY_L toggles ceiling light for non-hero controlled cid3 on active stage"
	)
	k.ui_root._unhandled_input(_key_ev(KEY_H))
	var cid3_stage_act := k.get_resident_actor(cid3)
	check(
		k.ui_root.is_modal_open("decor_ui")
		and k.ui_root.decor_ui.home == h2
		and k.ui_root.decor_ui.player_actor == cid3_stage_act
		and cid3_stage_act != k._outdoor_resident_actor(cid3),
		"R4-P2-1 positive KEY_H opens decor_ui for on-stage non-hero cid3 bound to indoor actor"
	)
	k.ui_root.decor_ui.close_mode()
	k.indoor_world.exit_home_for(k, cid3, false)
	k.indoor_world.exit_home_for(k, "starter_uchi", true)

	# =========================================================================
	# R4-P2-2 (P6B): _update_context_prompt & _on_nearby_entry_selected consistency
	# =========================================================================
	# Place cid3 outdoors at home_clover door; place Clover outdoors at hid2 door!
	var d_h1 := k.get_home_door_cell("home_clover")
	var d_h2 := k.get_home_door_cell(hid2)
	_place_resident_near_cell(cid3, d_h1)
	_place_resident_near_cell("clover", d_h2)
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	k._ctx_prompt_sig = ""
	k._update_context_prompt(k.get_player_cell(), 1.0)
	var p6b_keys := k._nearby_entries.map(func(e): return String((e as Dictionary).get("key", "")))
	var p6b_h1: Dictionary = {}
	for e_v in k._nearby_entries:
		if String((e_v as Dictionary).get("key", "")) == "player_home":
			p6b_h1 = e_v as Dictionary
			break
	var p6b_h1_kinds := (p6b_h1.get("actions", []) as Array).map(func(a): return String((a as Dictionary).get("kind", "")))
	check(
		not p6b_keys.has("player_home_" + hid2)
		and not p6b_h1.is_empty()
		and String(p6b_h1.get("label", "")) != "我的家"
		and p6b_h1_kinds == ["home_hub"]
		and String(((p6b_h1.get("actions", []) as Array)[0] as Dictionary).get("home_id", "")) == "home_clover"
		and String(((p6b_h1.get("actions", []) as Array)[0] as Dictionary).get("actor_cid", "")) == cid3,
		"R4-P2-2 P6B outdoor _update_context_prompt evaluates cid3's own outdoor position (no hid2 bleed, no Clover pills)!",
		{"keys": p6b_keys, "h1_ent": p6b_h1}
	)
	# Selecting that outdoor home_hub pill dispatches cleanly for cid3 -> cid3 enters home_clover!
	var h1_idx := p6b_keys.find("player_home")
	k._on_nearby_entry_selected(h1_idx, Vector2.ZERO)
	check(
		k.indoor_world.is_in_home(cid3, "home_clover") and not k.indoor_world.is_indoors("clover"),
		"R4-P2-2 P6B _on_nearby_entry_selected dispatches outdoor home_hub for controlled cid3 (zero rejection, zero Clover touch!)"
	)
	k.indoor_world.exit_home_for(k, cid3, false)

	# Now place cid3 at OWN hid2 door & Clover at home_clover door -> cid3 gets "我的家" + storage + upgrade for hid2!
	_place_resident_near_cell(cid3, d_h2)
	_place_resident_near_cell("clover", d_h1)
	k._ctx_prompt_sig = ""
	k._update_context_prompt(k.get_player_cell(), 1.0)
	var p6b_h2: Dictionary = {}
	for e_v in k._nearby_entries:
		if String((e_v as Dictionary).get("key", "")) == "player_home_" + hid2:
			p6b_h2 = e_v as Dictionary
			break
	var p6b_h2_kinds := (p6b_h2.get("actions", []) as Array).map(func(a): return String((a as Dictionary).get("kind", "")))
	check(
		not p6b_h2.is_empty()
		and String(p6b_h2.get("label", "")) == "我的家"
		and p6b_h2_kinds.has("home_hub")
		and p6b_h2_kinds.has("open_home_storage")
		and p6b_h2_kinds.has("open_home_upgrade"),
		"R4-P2-2 P6B outdoor cid3 at own hid2 door receives '我的家' + storage + upgrade for hid2",
		p6b_h2
	)

	# Hands-off (controlled_cid == "") -> outdoor prompts cleared!
	k.release_player_control()
	k._ctx_prompt_sig = ""
	k._update_context_prompt(k.get_player_cell(), 1.0)
	check(k._nearby_entries.is_empty(), "R4-P2-2 hands-off outdoor _update_context_prompt clears nearby entries", k._nearby_entries)

	# Controlled Clover indoors off-stage while viewing outdoor cid3 -> outdoor prompts cleared!
	k.take_player_control("clover")
	k.enter_player_home("main", "home_clover")
	k.set_view_resident(cid3, true)
	check(not k.is_interior_active() and k.is_clover_physically_indoors(), "R4-P2-2 setup: controlled Clover indoors while viewing outdoor cid3")
	k._ctx_prompt_sig = ""
	k._update_context_prompt(k.get_player_cell(), 1.0)
	check(k._nearby_entries.is_empty(), "R4-P2-2 indoor controlled resident clears outdoor _update_context_prompt", k._nearby_entries)
	k.indoor_world.exit_home_for(k, "clover", true)

	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())
	await _close_k()


func _check_15_round5_adversarial_regressions() -> void:
	var slot_dir := base_dir.path_join("r5_adv")
	var cid3 := await _setup_active_tri_homestead("p4_r5_adv", slot_dir)
	k.session.commit_op("system", "r5_setup_unlock_and_resources", func() -> Dictionary:
		k.island_eval.island_designer_unlocked = true
		k.onboarding.unlock_app("designer")
		k.wallet.abd_bells = 300000
		k.get_resident_wallet(cid3).abd_bells = 300000
		k.get_resident_wallet("starter_uchi").abd_bells = 300000
		return {"ok": true}
	)
	var spot2 := _find_new_home_site(3, [k.onboarding.player_tent_cell])
	var b2 := k.build_new_home_op(spot2, 3, cid3, "阿青海景屋")
	var hid2 := String(b2.get("home_id", ""))
	var spot3 := _find_new_home_site(3, [k.onboarding.player_tent_cell, spot2])
	var b3 := k.build_new_home_op(spot3, 3, "", "静谧林屋")
	var hid3 := String(b3.get("home_id", ""))
	check(bool(b2.get("ok", false)) and bool(b3.get("ok", false)), "R5 setup: built hid2 and hid3")
	var h2_obj := k.get_home_by_id(hid2)
	var h3_obj := k.get_home_by_id(hid3)
	k.session.commit_op("system", "r5_seed_beds", func() -> Dictionary:
		if h2_obj != null and not h2_obj.rooms.has("back"):
			var bp2 := h2_obj.get_effective_blueprint()
			(bp2["rooms"] as Dictionary)["back"] = {"width_m": 12.0, "depth_m": 9.0}
			bp2["connections"] = IsleHouseBlueprintRef.build_default_connections((bp2["rooms"] as Dictionary).keys())
			h2_obj.renovation.current_blueprint = bp2
			h2_obj.renovation.blueprint_rev = maxi(1, h2_obj.renovation.blueprint_rev + 1)
			h2_obj.renovation.invalidate_cache()
			h2_obj.rooms["back"] = {"theme": "oak_warm", "items": []}
		if h2_obj != null and h2_obj.rooms.has("main"):
			(h2_obj.rooms["main"]["items"] as Array).append({"uid": "r5_bed_h2", "id": "camp_cot", "x2": -4, "z2": -3, "rot": 0, "variant": "", "meta": {}})
		if h3_obj != null and h3_obj.rooms.has("main"):
			(h3_obj.rooms["main"]["items"] as Array).append({"uid": "r5_bed_h3", "id": "camp_cot", "x2": -4, "z2": -3, "rot": 0, "variant": "", "meta": {}})
		return {"ok": true}
	)

	# --- R5-P0-1: Clover joining an already-mounted view-only stage binds player_actor_placed & interior_walk ---
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	k.indoor_world.enter_home_for(k, cid3, hid2, "main")
	check(k.is_interior_active() and not bool(k.interior_stage.player_actor_placed) and k.player_controller.interior_walk == null, "R5-P0-1 setup: hid2/main mounted for cid3 with player_actor_placed=false")
	_place_resident_near_cell("clover", k.get_home_door_cell(hid2))
	var r5_cl_join := k.indoor_world.enter_home_for(k, "clover", hid2, "main")
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	check(
		bool(r5_cl_join.get("ok", false))
		and bool(k.interior_stage.player_actor_placed)
		and k.player_controller.interior_walk == k.interior_stage.walk
		and k.player_controller._use_indoor_floor_raycast()
		and k.hero_life._clover_can_walk_on_stage(k),
		"R5-P0-1 Clover joining already-mounted stage sets player_actor_placed=true & binds interior_walk!",
		r5_cl_join
	)
	var r5_walk_ok := k.player_controller.walk_to_world_point(Vector3(1.2, 0.0, 0.4))
	check(r5_walk_ok, "R5-P0-1 controlled Clover can walk indoors after joining already-mounted stage")
	k.player_controller.cancel_click_walk(true)
	# Leaving the room clears player_actor_placed & interior_walk cleanly when cid3 remains on stage
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	k.indoor_world.exit_home_for(k, "clover", false)
	check(not bool(k.interior_stage.player_actor_placed) and k.player_controller.interior_walk == null, "R5-P0-1 Clover leaving cid3's mounted stage clears player_actor_placed & interior_walk")
	k.indoor_world.exit_home_for(k, cid3, false)

	# --- R5-P1-1: Explicit control of A while spectating outdoor B (view_cid == B) NEVER hijacks stage when A enters/switches rooms ---
	k.take_player_control(cid3)
	k.set_view_resident("clover", true)
	_place_resident_near_cell("clover", k.tile_map.get_plaza_origin() + Vector2i(2, 2))
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	check(not k.is_interior_active() and k.view_cid == "clover" and k.player_actor.visible, "R5-P1-1 setup: controlling cid3 while spectating outdoor Clover")
	var r5_a_ent := k.indoor_world.enter_home_for(k, cid3, hid2, "main")
	var r5_a_sw := k.indoor_world.switch_room_for(k, cid3, "back")
	check(
		bool(r5_a_ent.get("ok", false))
		and bool(r5_a_sw.get("ok", false))
		and not k.is_interior_active()
		and k._outdoor_root.visible
		and k.player_actor.visible
		and k.camera_rig.target_actor == k.player_actor
		and k.camera_rig.target_actor.is_visible_in_tree(),
		"R5-P1-1 controlled cid3 entering/switching rooms off-stage NEVER hijacks outdoor spectated Clover!",
		[r5_a_ent, r5_a_sw]
	)
	k.indoor_world.exit_home_for(k, cid3, false)

	# --- R5-P1-2: begin_home_relocation(hid2) exits actor_cid even when actor_cid is indoors visiting ANOTHER house (hid3) ---
	_place_resident_near_cell("starter_uchi", k.get_home_door_cell(hid2))
	k.housing.move_resident_home(k, "player", "starter_uchi", hid2, true)
	k.indoor_world.enter_home_for(k, "starter_uchi", hid2, "main")
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid3))
	k.indoor_world.enter_home_for(k, cid3, hid3, "main")
	k.take_player_control(cid3)
	k.set_view_resident("starter_uchi", true)
	check(k.is_interior_active() and k.get_active_stage_home_id() == hid2 and k.indoor_world.is_in_home(cid3, hid3), "R5-P1-2 setup: cid3 in hid3 while spectating starter_uchi in hid2")
	k.begin_home_relocation(hid2)
	k.cancel_building_place_mode(true)
	var c3_act_rel := k._outdoor_resident_actor(cid3)
	check(
		not k.is_interior_active()
		and not k.indoor_world.is_indoors(cid3)
		and c3_act_rel != null and is_instance_valid(c3_act_rel) and c3_act_rel.visible and c3_act_rel.is_visible_in_tree()
		and k.camera_rig.target_actor == c3_act_rel,
		"R5-P1-2 begin_home_relocation evacuates actor_cid from other house hid3 and keeps camera target visible!"
	)
	k.indoor_world.exit_home_for(k, "starter_uchi", false)

	# --- R5-P2-1: exit_interior() lands Clover at home_clover's NEW door after a roommate relocates home_clover ---
	k.housing.move_resident_home(k, "player", cid3, "home_clover", true)
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	_place_resident_near_cell("clover", k.get_home_door_cell("home_clover"))
	k.enter_player_home("main", "home_clover")
	var old_h1_door := k.get_home_door_cell("home_clover")
	var reloc_spot := _find_new_home_site(1, [k.onboarding.player_tent_cell, spot2, spot3])
	var h1_obj := k.get_home_by_id("home_clover")
	var reloc_r := k.session.commit_op("player", "r5_reloc_h1", func() -> Dictionary:
		var rr := h1_obj.renovation.relocate_home(h1_obj, k.tile_map, k.onboarding, reloc_spot, false)
		k._sync_residents_and_homes_metadata()
		return rr
	)
	var new_h1_door := k.get_home_door_cell("home_clover")
	check(bool(reloc_r.get("ok", false)) and Vector2(new_h1_door - old_h1_door).length() > 4.0, "R5-P2-1 relocated home_clover while Clover was inside", [old_h1_door, new_h1_door])
	k.exit_interior()
	var cl_after_exit := k.get_player_cell()
	check(Vector2(cl_after_exit - new_h1_door).length() <= 3.0, "R5-P2-1 Clover exiting relocated home_clover lands at NEW door (got %s vs door %s)" % [str(cl_after_exit), str(new_h1_door)])
	k.housing.move_resident_home(k, "player", cid3, hid2, true)

	# --- R5-P2-2: Off-stage indoor Clover advances autonomous hero_life.tick() and rests in bed cleanly ---
	k.housing.move_resident_home(k, "player", "clover", hid3, true)
	_place_resident_near_cell("clover", k.get_home_door_cell(hid3))
	k.release_player_control()
	k.set_view_resident(cid3, true)
	k.indoor_world.enter_home_for(k, "clover", hid3, "main")
	check(not k.is_interior_active() and k.indoor_world.is_in_room("clover", hid3, "main"), "R5-P2-2 setup: autonomous Clover indoors off-stage in hid3/main")
	k.villagers.life.energy = 5.0
	k.villagers.life.fullness = 80.0
	k.hero_life.leave_home = false
	for _ti in range(30):
		k.hero_life.tick(k, 2.0)
	check(
		k.villagers.life.mode in ["rest", "sleep"]
		and k.villagers.life.home_rest
		and String(k.villagers.life.bed.get("home_id", "")) == hid3,
		"R5-P2-2 off-stage indoor Clover unfreezes hero_life.tick() and finds bed in hid3!",
		{"mode": k.villagers.life.mode, "bed": k.villagers.life.bed}
	)
	k.wake_resident("clover", "test")
	k.indoor_world.exit_home_for(k, "clover", false)
	k.housing.move_resident_home(k, "player", "clover", "home_clover", true)

	# --- R6-P1-1: Shared-room switch_room / exit_home with explicit_ctl && ctl != view_cid realigns view_cid & keeps camera target visible (all 4 combinations H2A..H2D) ---
	# H2A: ctl == cid3, view_cid == "clover", both in hid2/main -> cid3 switch_room_for("back")
	_place_resident_near_cell("clover", k.get_home_door_cell(hid2))
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	k.indoor_world.enter_home_for(k, cid3, hid2, "main")
	k.indoor_world.enter_home_for(k, "clover", hid2, "main")
	k.set_view_resident("clover", false)
	k.indoor_world.switch_room_for(k, cid3, "back")
	check(
		k.view_cid == cid3 and k.camera_rig.target_actor != null and is_instance_valid(k.camera_rig.target_actor) and k.camera_rig.target_actor.visible and k.camera_rig.target_actor.is_visible_in_tree(),
		"R6-P1-1 H2A shared-room non-hero ctl switch_room realigns view_cid & keeps camera target visible!"
	)
	# H2B: ctl == cid3, view_cid == "clover", both in hid2/main -> cid3 exit_home_for(false)
	k.indoor_world.switch_room_for(k, cid3, "main")
	k.set_view_resident("clover", false)
	k.indoor_world.exit_home_for(k, cid3, false)
	check(
		not k.is_interior_active() and k.view_cid == cid3 and k.camera_rig.target_actor != null and is_instance_valid(k.camera_rig.target_actor) and k.camera_rig.target_actor.visible and k.camera_rig.target_actor.is_visible_in_tree(),
		"R6-P1-1 H2B shared-room non-hero ctl exit_home realigns view_cid & keeps camera target visible!"
	)
	# H2C: ctl == "clover", view_cid == cid3, both in hid2/main -> Clover switch_room_for("back")
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	k.enter_player_home("main", hid2)
	k.indoor_world.enter_home_for(k, cid3, hid2, "main")
	k.set_view_resident(cid3, false)
	k.indoor_world.switch_room_for(k, "clover", "back")
	check(
		k.view_cid == "clover" and k.camera_rig.target_actor == k.player_actor and k.player_actor.visible and k.player_actor.is_visible_in_tree(),
		"R6-P1-1 H2C shared-room Clover ctl switch_room realigns view_cid & keeps camera target visible!"
	)
	# H2D: ctl == "clover", view_cid == cid3, both in hid2/main -> Clover exit_home_for(false)
	k.indoor_world.switch_room_for(k, "clover", "main")
	k.set_view_resident(cid3, false)
	k.indoor_world.exit_home_for(k, "clover", false)
	check(
		not k.is_interior_active() and k.view_cid == "clover" and k.camera_rig.target_actor == k.player_actor and k.player_actor.visible and k.player_actor.is_visible_in_tree(),
		"R6-P1-1 H2D shared-room Clover ctl exit_home realigns view_cid & keeps camera target visible!"
	)
	k.indoor_world.exit_home_for(k, cid3, false)

	# --- R6-P1-2: Short relocation (<= 3.5 cells, overlapping old door!) of home_clover while Clover is inside never traps Clover inside building footprint ---
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	_place_resident_near_cell("clover", k.get_home_door_cell("home_clover"))
	k.enter_player_home("main", "home_clover")
	var cur_h1_pl: Dictionary = k.homes.get_home_placement("home_clover", k.tile_map)
	var cur_h1_orig := Vector2i(int(cur_h1_pl.get("cx", -1)), int(cur_h1_pl.get("cz", -1)))
	var short_site := Vector2i(-1, -1)
	for dz_s in range(-2, 3):
		for dx_s in range(-2, 3):
			if dx_s == 0 and dz_s == 0:
				continue
			var cand_s := cur_h1_orig + Vector2i(dx_s, dz_s)
			var chk_s := h1_obj.renovation.relocation_site(h1_obj, k.tile_map, k.onboarding, cand_s)
			if bool(chk_s.get("ok", false)):
				short_site = cand_s
				break
		if short_site.x >= 0:
			break
	check(short_site.x >= 0, "R6-P1-2 found valid short-distance (<=2.83 cells) relocation site for home_clover", [cur_h1_orig, short_site])
	var r6_short_rel := k.session.commit_op("player", "r6_short_reloc_h1", func() -> Dictionary:
		var rr := h1_obj.renovation.relocate_home(h1_obj, k.tile_map, k.onboarding, short_site, false)
		k._sync_residents_and_homes_metadata()
		return rr
	)
	k.tile_nav.setup(k.tile_map)
	var new_short_door := k.get_home_door_cell("home_clover")
	k.exit_interior()
	var cl_short_exit := k.get_player_cell()
	check(
		bool(r6_short_rel.get("ok", false))
		and k.tile_map.get_walkable_land(cl_short_exit.x, cl_short_exit.y)
		and k.tile_nav.is_walkable(cl_short_exit.x, cl_short_exit.y)
		and Vector2(cl_short_exit - new_short_door).length() <= 2.0,
		"R6-P1-2 short-relocated home_clover lands exiting Clover on walkable new door cell (got %s vs door %s)" % [str(cl_short_exit), str(new_short_door)]
	)

	# --- R6-P2-1: Clover seated on-stage -> stage unmounted -> off-stage switch_room clears seated state & does not freeze hero_life.tick() ---
	k.session.commit_op("system", "r6_seed_h2_chair_back_bed", func() -> Dictionary:
		(h2_obj.rooms["main"]["items"] as Array).append({"uid": "r6_chair_h2", "id": "furn_wooden_chair", "x2": 3, "z2": -2, "rot": 0, "variant": "", "meta": {}})
		(h2_obj.rooms["back"]["items"] as Array).append({"uid": "r6_bed_back", "id": "camp_cot", "x2": -4, "z2": -3, "rot": 0, "variant": "", "meta": {}})
		return {"ok": true}
	)
	k.housing.move_resident_home(k, "player", "clover", hid2, true)
	_place_resident_near_cell("clover", k.get_home_door_cell(hid2))
	k.enter_player_home("main", hid2)
	k._handle_indoor_furniture_interact({"sub": "sit", "uid": "r6_chair_h2", "automatic": true})
	check(k.player_actor.is_seated_or_seating(), "R6-P2-1 setup: Clover seated on-stage in hid2/main")
	k.release_player_control()
	k.hero_life.player_hold = 0.0
	k.hero_life.wake_grace = 0.0
	k.set_view_resident(cid3, true)
	var r6_sw_off := k.indoor_world.switch_room_for(k, "clover", "back")
	check(
		bool(r6_sw_off.get("ok", false))
		and not k.player_actor.is_seated_or_seating()
		and k.player_actor.active_activity_posture == ""
		and not k.hero_life.interrupts(k),
		"R6-P2-1 off-stage switch_room clears hidden player_actor seated state/posture & interrupts(k)==false!",
		{"sw": r6_sw_off, "seated": k.player_actor.is_seated_or_seating(), "posture": k.player_actor.active_activity_posture, "intr": k.hero_life.interrupts(k)}
	)
	k.villagers.life.energy = 5.0
	k.villagers.life.fullness = 80.0
	k.hero_life.leave_home = false
	for _t6 in range(30):
		k.hero_life.tick(k, 2.0)
	check(
		k.villagers.life.mode in ["rest", "sleep"]
		and String(k.villagers.life.bed.get("home_id", "")) == hid2
		and String(k.villagers.life.bed.get("room", "")) == "back",
		"R6-P2-1 off-stage Clover ticks hero_life & finds bed in hid2/back after standing up from on-stage chair!",
		{"mode": k.villagers.life.mode, "bed": k.villagers.life.bed}
	)
	k.wake_resident("clover", "test")
	k.indoor_world.exit_home_for(k, "clover", false)
	k.housing.move_resident_home(k, "player", "clover", "home_clover", true)

	# --- R6-P2-2: InputEventScreenTouch tap uses indoor floor raycast on non-hero active stage ---
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	k.take_player_control(cid3)
	k.set_view_resident(cid3, true)
	k.indoor_world.enter_home_for(k, cid3, hid2, "main")
	var mock_g_sc := GDScript.new()
	mock_g_sc.source_code = "extends Node\nvar pixel_cam: Camera3D = null\nfunc screen_to_sub_vp(p: Vector2) -> Vector2:\n\treturn p\n"
	mock_g_sc.reload()
	var mock_g: Node = mock_g_sc.new()
	var mock_cam := Camera3D.new()
	mock_g.add_child(mock_cam)
	k.add_child(mock_g)
	mock_cam.look_at_from_position(Vector3(0.0, 10.0, 6.0), Vector3.ZERO, Vector3.UP)
	mock_g.set("pixel_cam", mock_cam)
	var prev_pc_game: Node = k.player_controller.game
	k.player_controller.game = mock_g
	k.player_controller.input_blocked = false
	k.player_controller.camera_framing_only = false
	var r6_tap_hits: Array[Dictionary] = []
	var r6_tap_cb := func(_spos: Vector2, hit: Dictionary) -> void:
		r6_tap_hits.append(hit)
	k.player_controller.world_left_clicked.connect(r6_tap_cb)
	var vp_c := Vector2(200.0, 150.0)
	var td_ev := InputEventScreenTouch.new()
	td_ev.index = 0
	td_ev.pressed = true
	td_ev.position = vp_c
	k.player_controller._unhandled_input(td_ev)
	var tu_ev := InputEventScreenTouch.new()
	tu_ev.index = 0
	tu_ev.pressed = false
	tu_ev.position = vp_c
	k.player_controller._unhandled_input(tu_ev)
	k.player_controller.world_left_clicked.disconnect(r6_tap_cb)
	k.player_controller.game = prev_pc_game
	mock_g.free()
	check(
		k.is_interior_active()
		and k.player_controller.interior_walk == null
		and k.player_controller._use_indoor_floor_raycast()
		and r6_tap_hits.size() == 1
		and bool(r6_tap_hits[0].get("indoor", false)),
		"R6-P2-2 non-hero stage InputEventScreenTouch tap emits indoor:true floor hit!",
		r6_tap_hits
	)

	# --- R6-P2-3: sync_stage_residents NEVER snaps already-placed walking Clover back to stale local_pos ---
	k.indoor_world.exit_home_for(k, cid3, false)
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	_place_resident_near_cell("clover", k.get_home_door_cell(hid2))
	k.enter_player_home("main", hid2)
	var adv_pos: Vector3 = k.interior_stage.walk.clamp_to_nearest_walkable(Vector3(1.8, 0.0, -1.2)) as Vector3
	k.player_actor.current_anchor_pos = adv_pos
	k.player_actor.position = adv_pos
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	k.indoor_world.enter_home_for(k, cid3, hid2, "main")
	check(k.player_actor.current_anchor_pos.distance_to(adv_pos) < 0.05, "R6-P2-3 sync_stage_residents preserves live on-stage Clover position (0.00m snap-back)!")

	# --- R7-P2-1: Free camera (`view_cid == ""`) is preserved across non-hero UI exit mat / HUD Exit, enter_player_home, and switch_interior_room ---
	k.indoor_world.exit_home_for(k, "clover", false)
	k.take_player_control(cid3)
	k.set_view_resident("", false)
	check(k.view_cid == "" and k.camera_rig.target_actor == null and not k.camera_rig.follow_actor, "R7-P2-1 setup: free camera active on cid3 stage")
	k._execute_partner_indoor_action(cid3, {"kind": "exit_interior"})
	check(
		not k.is_interior_active()
		and k.view_cid == ""
		and k.camera_rig.target_actor == null
		and not k.camera_rig.follow_actor,
		"R7-P2-1 non-hero UI exit_interior preserves free camera (`view_cid == \"\"`, `follow_actor == false`)!"
	)
	k.take_player_control("clover")
	k.set_view_resident("", false)
	_place_resident_near_cell("clover", k.get_home_door_cell(hid2))
	k.enter_player_home("main", hid2)
	check(k.view_cid == "" and k.camera_rig.target_actor == null and not k.camera_rig.follow_actor, "R7-P2-1 enter_player_home preserves free camera follow_actor == false")
	k.switch_interior_room("back", "front")
	check(k.view_cid == "" and k.camera_rig.target_actor == null and not k.camera_rig.follow_actor, "R7-P2-1 switch_interior_room preserves free camera follow_actor == false")
	k.exit_interior()

	# --- R7-P2-2: Off-stage stand_up_for clears `"reading"` posture, unequips `"book"`, NEVER equips outdoor fishing rod while Clover is indoors, and off-stage wake stands instantly ---
	k.session.commit_op("system", "r7_seed_shelf_and_rod", func() -> Dictionary:
		(h2_obj.rooms["main"]["items"] as Array).append({"uid": "r7_shelf_h2", "id": "furn_bookshelf", "x2": -2, "z2": 2, "rot": 0, "variant": "", "meta": {}})
		k.pockets.add_item("tool_flimsy_rod", 1)
		for si in range(k.pockets.capacity):
			if String(k.pockets.get_slot(si).get("id", "")) == "tool_flimsy_rod":
				k.pockets.equip_slot(si)
				break
		return {"ok": true}
	)
	var tmp_cat := ValleyCatalog.new()
	k.world_props.catalog = tmp_cat
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	_place_resident_near_cell("clover", k.get_home_door_cell(hid2))
	k.enter_player_home("main", hid2)
	k.interior_stage.catalog = tmp_cat
	var r7_rd := k.indoor_world.read_book_for(k, "clover", "r7_shelf_h2", "r6_chair_h2")
	check(bool(r7_rd.get("ok", false)) and k.player_actor.active_activity_posture == "reading", "R7-P2-2 setup: Clover reading on-stage in hid2/main", r7_rd)
	k.set_view_resident(cid3, true)
	k.indoor_world.stand_up_for(k, "clover", true)
	check(
		not k.is_interior_active()
		and k.indoor_world.is_indoors("clover")
		and k.player_actor.active_activity_posture == ""
		and String(k.player_actor.equipped_prop_id) == "",
		"R7-P2-2 off-stage stand_up_for clears reading posture, unequips book, and never equips outdoor fishing rod while Clover is indoors!",
		{"posture": k.player_actor.active_activity_posture, "prop": k.player_actor.equipped_prop_id}
	)
	# Also verify off-stage wake from on-stage rest does NOT leave hidden player_actor in transient HOPPING_TO_STAND
	k.set_view_resident("clover", true)
	k.indoor_world.rest_for(k, "clover", "rest", "r5_bed_h2", -1, "player")
	k.set_view_resident(cid3, true)
	k.wake_resident("clover", "player")
	check(not k.player_actor.is_getting_up() and not k.player_actor.is_seated_or_seating(), "R7-P2-2 off-stage wake_resident stands hidden Clover instantly (0s HOPPING_TO_STAND)!")

	# --- R7-P2-3: Standing read_book_for fallback & reconcile_home_after_mutation apply intentional Clover relocation on active stage ---
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	var far_walk_p: Vector3 = k.interior_stage.walk.clamp_to_nearest_walkable(Vector3(2.8, 0.0, 2.0)) as Vector3
	k.player_actor.current_anchor_pos = far_walk_p
	k.player_actor.position = far_walk_p
	k.indoor_world.sync_clover_from_stage(k)
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	k.indoor_world.enter_home_for(k, cid3, hid2, "main")
	k.indoor_world.sit_for(k, cid3, "r6_chair_h2", 0, "sit", "", false)
	var r7_stand_rd := k.indoor_world.read_book_for(k, "clover", "r7_shelf_h2", "")
	var exp_stand_p: Vector3 = r7_stand_rd.get("local_pos", Vector3.INF) as Vector3
	check(
		bool(r7_stand_rd.get("ok", false))
		and int(r7_stand_rd.get("slot", 99)) == -1
		and k.player_actor.current_anchor_pos.distance_to(exp_stand_p) < 0.05,
		"R7-P2-3 on-stage standing read_book_for fallback moves Clover beside bookshelf!",
		{"actual": k.player_actor.current_anchor_pos, "expected": exp_stand_p}
	)
	k.indoor_world.stand_up_for(k, "clover", true)
	var unwalk_p := Vector3(-99.0, 0.0, -99.0)
	var crec_mut: Dictionary = k.indoor_world._presence["clover"] as Dictionary
	crec_mut["local_pos"] = unwalk_p
	crec_mut["stand_pos"] = unwalk_p
	k.indoor_world._presence["clover"] = crec_mut
	k.player_actor.current_anchor_pos = unwalk_p
	k.player_actor.position = unwalk_p
	k.indoor_world.reconcile_home_after_mutation(k, hid2)
	check(
		k.interior_stage.walk.is_point_walkable(k.player_actor.current_anchor_pos.x, k.player_actor.current_anchor_pos.z, 0.16)
		and k.player_actor.current_anchor_pos.distance_to((k.indoor_world.get_presence("clover").get("local_pos", Vector3.ZERO) as Vector3)) < 0.05,
		"R7-P2-3 reconcile_home_after_mutation clamps on-stage Clover onto walkable floor!",
		{"actor": k.player_actor.current_anchor_pos, "iw": k.indoor_world.get_presence("clover").get("local_pos")}
	)

	# --- R8-P2-1: Off-stage exit_home_for clears book/book_source & restores outdoor tool; off-stage enter_home_for stows outdoor tool indoors ---
	k.indoor_world.exit_home_for(k, cid3, false)
	k.indoor_world.read_book_for(k, "clover", "r7_shelf_h2", "r6_chair_h2")
	k.hero_life.book_source = "r7_shelf_h2"
	check(String(k.player_actor.equipped_prop_id) == "book", "R8-P2-1 setup: Clover holding book on stage")
	k.set_view_resident(cid3, true)
	var r8_ex := k.indoor_world.exit_home_for(k, "clover", false)
	check(
		bool(r8_ex.get("ok", false))
		and not k.indoor_world.is_indoors("clover")
		and k.hero_life.book_source == ""
		and k.player_actor.active_activity_posture == ""
		and String(k.player_actor.equipped_prop_id) != "book"
		and String(k.player_actor.equipped_prop_id) == "fishing_rod_flimsy",
		"R8-P2-1 off-stage exit_home_for clears book/book_source and restores Clover outdoor fishing rod!",
		{"prop": k.player_actor.equipped_prop_id, "bs": k.hero_life.book_source}
	)
	var r8_ent := k.indoor_world.enter_home_for(k, "clover", hid2, "main")
	check(
		bool(r8_ent.get("ok", false))
		and String(k.player_actor.equipped_prop_id) == "",
		"R8-P2-1 off-stage enter_home_for immediately stows Clover outdoor fishing rod indoors!",
		{"prop": k.player_actor.equipped_prop_id}
	)
	k.set_view_resident("clover", true)
	check(
		k.is_interior_active()
		and String(k.player_actor.equipped_prop_id) == "",
		"R8-P2-1 viewing Clover after off-stage enter_home_for shows empty hands (no outdoor rod indoors)!"
	)
	# House-to-house off-stage switch while reading never carries book or outdoor rod into destination house
	k.indoor_world.read_book_for(k, "clover", "r7_shelf_h2", "r6_chair_h2")
	k.set_view_resident(cid3, true)
	var r8_h2h := k.indoor_world.enter_home_for(k, "clover", hid3, "main")
	check(
		bool(r8_h2h.get("ok", false))
		and k.indoor_world.is_in_room("clover", hid3, "main")
		and k.player_actor.active_activity_posture == ""
		and String(k.player_actor.equipped_prop_id) == "",
		"R8-P2-1 house-to-house off-stage enter_home_for from reading clears book and keeps hands empty indoors!",
		{"prop": k.player_actor.equipped_prop_id, "posture": k.player_actor.active_activity_posture}
	)

	# --- R9-P2-1: On-stage reading teardown symmetry across exit_interior, switch_interior_room, floor-click walk, and standing walk_in_room_for ---
	k.indoor_world.exit_home_for(k, "clover", false)
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	_place_resident_near_cell("clover", k.get_home_door_cell(hid2))
	k.enter_player_home("main", hid2)
	k.interior_stage.catalog = tmp_cat
	# (1) On-stage seated read_book_for -> exit_home_for / exit_interior clears "reading" posture outdoors
	k.indoor_world.read_book_for(k, "clover", "r7_shelf_h2", "r6_chair_h2")
	check(k.player_actor.active_activity_posture == "reading" and String(k.player_actor.equipped_prop_id) == "book", "R9-P2-1 (1) setup: seated reading on stage")
	var r9_ex_on := k.indoor_world.exit_home_for(k, "clover", false)
	check(
		bool(r9_ex_on.get("ok", false))
		and not k.is_interior_active()
		and k.player_actor.active_activity_posture == ""
		and String(k.player_actor.equipped_prop_id) == "fishing_rod_flimsy",
		"R9-P2-1 (1) on-stage exit_home_for/exit_interior clears reading posture outdoors!",
		{"posture": k.player_actor.active_activity_posture, "prop": k.player_actor.equipped_prop_id}
	)
	# (2) On-stage reading (hero_life + read_book_for) -> switch_interior_room("back") clears reading/book/book_source/activity
	k.enter_player_home("main", hid2)
	k.interior_stage.catalog = tmp_cat
	k.indoor_world.read_book_for(k, "clover", "r7_shelf_h2", "r6_chair_h2")
	k.hero_life.activity = "read"
	k.hero_life.book_source = "r7_shelf_h2"
	var r9_sw_on := k.switch_interior_room("back", "front")
	for _t10 in range(10):
		k.hero_life.tick(k, 0.25)
		k.indoor_world.tick(k, 0.25)
	check(
		bool(r9_sw_on.get("ok", false))
		and k.is_interior_active()
		and k.indoor_world.is_in_room("clover", hid2, "back")
		and not k.hero_life.leave_home
		and k.hero_life.activity == ""
		and k.hero_life.book_source == ""
		and String(k.indoor_world.get_presence("clover").get("activity", "")) == ""
		and String(k.indoor_world.get_presence("clover").get("book_source", "")) == ""
		and k.player_actor.active_activity_posture == ""
		and String(k.player_actor.equipped_prop_id) == "",
		"R9-P2-1 / R10-P2-1 (2) switch_interior_room clears reading state, keeps leave_home=false, and NEVER ejects Clover outdoors on next hero_life.tick!",
		{"pres": k.indoor_world.get_presence("clover"), "leave_home": k.hero_life.leave_home, "stage": k.is_interior_active()}
	)
	# Also verify off-stage switch_room_for during hero_life take_book / read keeps leave_home=false across hero_life.tick()
	k.switch_interior_room("main", "front")
	k.hero_life.activity = "take_book"
	k.hero_life.remaining = 0.85
	k.hero_life.book_source = "r7_shelf_h2"
	k.set_view_resident(cid3, true)
	var r10_off_sw := k.indoor_world.switch_room_for(k, "clover", "back")
	for _t10b in range(10):
		k.hero_life.tick(k, 0.25)
		k.indoor_world.tick(k, 0.25)
	check(
		bool(r10_off_sw.get("ok", false))
		and k.indoor_world.is_in_room("clover", hid2, "back")
		and not k.hero_life.leave_home
		and k.hero_life.activity == ""
		and k.hero_life.book_source == ""
		and String(k.player_actor.equipped_prop_id) == "",
		"R10-P2-1 off-stage switch_room_for during take_book clears take_book/book_source and NEVER ejects Clover outdoors!",
		{"leave_home": k.hero_life.leave_home, "hl_act": k.hero_life.activity, "in_back": k.indoor_world.is_in_room("clover", hid2, "back")}
	)
	k.set_view_resident("clover", true)
	# (3) On-stage read_book_for -> player floor-click walk -> roommate enter_home_for does NOT re-equip book
	k.switch_interior_room("main", "front")
	k.interior_stage.catalog = tmp_cat
	k.indoor_world.read_book_for(k, "clover", "r7_shelf_h2", "r6_chair_h2")
	var walk_dst_r9: Vector3 = k.interior_stage.walk.clamp_to_nearest_walkable(Vector3(1.5, 0.0, 1.2)) as Vector3
	k._dispatch_rimworld_action({"kind": "walk", "stand_pos": walk_dst_r9})
	k.player_controller.cancel_click_walk(true)
	_place_resident_near_cell(cid3, k.get_home_door_cell(hid2))
	k.indoor_world.enter_home_for(k, cid3, hid2, "main")
	check(
		String(k.indoor_world.get_presence("clover").get("activity", "")) == ""
		and String(k.indoor_world.get_presence("clover").get("book_source", "")) == ""
		and k.player_actor.active_activity_posture == ""
		and String(k.player_actor.equipped_prop_id) == "",
		"R9-P2-1 (3) player floor-click walk clears indoor_world read state and roommate entry never re-equips book!",
		{"pres": k.indoor_world.get_presence("clover"), "posture": k.player_actor.active_activity_posture, "prop": k.player_actor.equipped_prop_id}
	)
	# (4) Standing read_book_for (slot == -1) -> walk_in_room_for clears reading/book/book_source for BOTH Clover and non-hero cid3
	k.indoor_world.sit_for(k, cid3, "r6_chair_h2", 0, "sit", "", false)
	var r9_cl_st_rd := k.indoor_world.read_book_for(k, "clover", "r7_shelf_h2", "")
	check(int(r9_cl_st_rd.get("slot", 99)) == -1 and String(k.player_actor.equipped_prop_id) == "book", "R9-P2-1 (4a) Clover standing read setup")
	k.indoor_world.walk_in_room_for(k, "clover", walk_dst_r9)
	check(
		String(k.indoor_world.get_presence("clover").get("book_source", "")) == ""
		and k.player_actor.active_activity_posture == ""
		and String(k.player_actor.equipped_prop_id) == "",
		"R9-P2-1 (4a) Clover walk_in_room_for after standing read clears reading posture, book, and book_source!"
	)
	k.indoor_world.stand_up_for(k, cid3, true)
	k.indoor_world.sit_for(k, "clover", "r6_chair_h2", 0, "sit", "", false)
	var r9_c3_st_rd := k.indoor_world.read_book_for(k, cid3, "r7_shelf_h2", "")
	var c3_in_act := k.get_resident_actor(cid3)
	check(int(r9_c3_st_rd.get("slot", 99)) == -1 and c3_in_act != null and String(c3_in_act.equipped_prop_id) == "book", "R9-P2-1 (4b) non-hero standing read setup")
	k.indoor_world.walk_in_room_for(k, cid3, walk_dst_r9)
	check(
		String(k.indoor_world.get_presence(cid3).get("book_source", "")) == ""
		and c3_in_act.active_activity_posture == ""
		and String(c3_in_act.equipped_prop_id) == "",
		"R9-P2-1 (4b) non-hero walk_in_room_for after standing read clears reading posture, book, and book_source!"
	)
	# --- Playtest 2027-01-01 regressions (B-01 photo journal, B-02 env parity, A-01 cabin leave_home, B-04 walk_state) ---
	k.indoor_world.exit_home_for(k, cid3, false)
	k.indoor_world.exit_home_for(k, "clover", false)
	var gw_pt := k.resident_gateway
	# B-01: Bird photo never credited as starter_uchi duo photo; 3rd-resident duo photo credits actual participants
	k._on_camera_polaroid_captured({
		"photo_kind": "bird",
		"is_duo_shot": false,
		"subjects": ["clover", cid3],
		"bird_subject": {"uid": "b1", "member": 0, "kind": "wild", "action": "幼鸭列队"},
		"birds": [{"uid": "b1", "member": 0, "kind": "wild", "action": "幼鸭列队"}],
		"site": "outdoors",
		"room": "",
		"photo_file": "user://isles/photos/reg_bird.png",
	})
	var j_bird: Dictionary = (k.villagers.life.recent("clover", 4) as Array)[0] as Dictionary
	check(
		String(j_bird.get("kind", "")) == "photo"
		and "野鸭" in String(j_bird.get("summary", ""))
		and not ("双人拍立得合照" in String(j_bird.get("summary", "")))
		and (j_bird.get("participants", []) as Array) == ["clover"]
		and String((j_bird.get("details", {}) as Dictionary).get("photo_kind", "")) == "bird",
		"Playtest B-01: Bird photo records bird-watching fact for clover only",
		j_bird
	)
	k._on_camera_polaroid_captured({
		"photo_kind": "duo",
		"is_duo_shot": true,
		"subjects": ["clover", cid3],
		"site": "outdoors",
		"room": "",
		"photo_file": "user://isles/photos/reg_duo_c3.png",
	})
	var j_duo_c3: Dictionary = (k.villagers.life.recent("clover", 4) as Array)[0] as Dictionary
	check(
		String(j_duo_c3.get("kind", "")) == "photo"
		and (j_duo_c3.get("participants", []) as Array) == ["clover", cid3]
		and "双人拍立得合照" in String(j_duo_c3.get("summary", "")),
		"Playtest B-01: Non-bird duo photo credits actual framed residents (clover + cid3, never starter_uchi)",
		j_duo_c3
	)
	# B-02(B): Top-level environment, isle.environment, and isle.scene.weather stay consistent
	var winter_dt := {"year": 2027, "month": 1, "day": 1, "hour": 15, "minute": 55, "second": 0}
	k.clock.sim_now_utc_override = Time.get_unix_time_from_datetime_dict(winter_dt) - int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var obs_w: Dictionary = gw_pt._handle_observe("clover")
	var env_top: Dictionary = obs_w.get("environment", {}) as Dictionary
	var env_isle: Dictionary = (obs_w.get("isle", {}) as Dictionary).get("environment", {}) as Dictionary
	var sc_isle: Dictionary = (obs_w.get("isle", {}) as Dictionary).get("scene", {}) as Dictionary
	var exp_sc_w := "snow" if bool(env_isle.get("is_snowing", false)) else ("rain" if bool(env_isle.get("is_raining_liquid", false)) else String(env_isle.get("sky", "clear")))
	check(
		String(env_top.get("season", "")) == "winter"
		and String(env_isle.get("season", "")) == "winter"
		and bool(env_top.get("is_snowing", true)) == bool(env_isle.get("is_snowing", false))
		and String(env_top.get("weather", "")) == String(env_isle.get("weather_id", ""))
		and String(sc_isle.get("weather", "")) == exp_sc_w,
		"Playtest B-02(B): Top-level environment, isle.environment & isle.scene.weather stay in lockstep on winter days",
		{"top": env_top, "isle_env": env_isle, "scene_w": sc_isle.get("weather", "")}
	)
	# A-01: Partner in partner_cabin can exit cleanly via leave_home{}
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 10, "main", false)
	var lh_cab_pt: Dictionary = gw_pt._exec_leave_home("starter_uchi", {})
	var lh_out_pt: Dictionary = gw_pt._exec_leave_home("starter_uchi", {})
	check(
		bool(lh_cab_pt.get("ok", false))
		and String(lh_cab_pt.get("from_site", "")) == "partner_cabin"
		and not k.autonomy.is_partner_in_cabin("starter_uchi")
		and (not bool(lh_out_pt.get("ok", true))) and String(lh_out_pt.get("reason", "")) == "not_in_home",
		"Playtest A-01: Partner in partner_cabin exits via leave_home{} and rejects when already outdoors",
		{"cab": lh_cab_pt, "out": lh_out_pt}
	)
	# B-04: walk_state stays running while moving even across direct walk_to_world_point and stale outcomes
	var pc_pt := k.get_player_cell()
	var wd_pt := Vector2i(-1, -1)
	for dx_p in range(-6, 7):
		for dz_p in range(-6, 7):
			if absi(dx_p) + absi(dz_p) < 4:
				continue
			var cand_p := pc_pt + Vector2i(dx_p, dz_p)
			if k.tile_map.in_bounds(cand_p.x, cand_p.y) and k.tile_nav.is_walkable(cand_p.x, cand_p.y):
				if bool(k.tile_nav.find_path_cells(pc_pt, cand_p).get("ok", false)):
					wd_pt = cand_p
					break
		if wd_pt.x >= 0:
			break
	if wd_pt.x >= 0:
		k._record_resident_outcome("clover", 1, "done", "prev")
		var ok_w_pt := k.player_controller.walk_to_world_point(k.tile_map.cell_center_world(wd_pt.x, wd_pt.y), false, true, false, "agent")
		var live_eid_pt := int(k.get_resident_runtime("clover").get("active_execution_id", 0))
		k._record_resident_outcome("clover", maxi(1, live_eid_pt - 1), "done", "stale")
		var obs_w_pt: Dictionary = gw_pt._handle_observe("clover")
		var act_w_pt: Dictionary = gw_pt._handle_activity("clover")
		check(
			ok_w_pt
			and bool((obs_w_pt.get("isle", {}) as Dictionary).get("moving", false))
			and String((obs_w_pt.get("isle", {}) as Dictionary).get("walk_state", "")) == "running"
			and String(act_w_pt.get("walk_state", "")) == "running",
			"Playtest B-04: walk_state stays running while moving across direct walk & stale outcomes"
		)
		k.player_controller.cancel_resident_walk("clover", true, "pt_cleanup")
	await _close_k()
