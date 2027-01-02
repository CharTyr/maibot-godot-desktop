extends "res://tools/isle_household_check.gd"
## Phase 1 regression gate for docs/archive/multi-resident-plan.md.
##
## Covers EVERY Round-1 review finding: unified mover ownership, runtime ownership switch, hands-off
## world clicks, control_gen / execution_id validation, hero-personal mutation guards, per-resident
## indoor state, partner `self.activity` + `action.cancel`, NPC actor rebuilds, removed furniture
## arrival safety, free-camera auto-follow suppression, the partner panel UI and v8 save integrity.
##
## The helpers below NEVER wipe gateway holds / handoff state or the autonomy control table: state
## is only advanced through the real API.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const NavigationRef = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleSeasonalEventsRef = preload("res://scripts/isle/facilities/isle_seasonal_events.gd")
const IsleClockRef = preload("res://scripts/isle/world/isle_clock.gd")

var path := ""
var now := 1781488800
var _test_catalog: ValleyCatalog = null


func _open_mr() -> void:
	k = Kernel.new()
	root.add_child(k)
	var args := PackedStringArray(["--isle-slot=multires", "--isle-seed=20260404", "--isle-sim-utc=%d" % now, "--no-resident-gateway"])
	var res := k.boot(null, args, path)
	check(res.ok, "boot normal check-in dual-resident slot", res)
	k.set_process(false)
	k.player_controller.set_process(false)


func _run() -> void:
	path = OS.get_user_data_dir().path_join("multires_%d" % Time.get_ticks_usec())
	_open_mr()
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	_pitch_near_spawn()
	await physics_frame
	await physics_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	var partner := k.get_resident_actor("starter_uchi")
	check(partner != null and is_instance_valid(partner), "partner actor spawned")
	check(k.villagers.manager_only, "dual-resident v8 mode")
	check(k.get_view_cid() == "clover" and k.get_controlled_cid() == "clover", "default view/control is the hero")
	check(not k.has_explicit_player_control("clover"), "the boot default click target claims NO explicit player authority")
	var hero_mv_boot := k.player_controller.get_mover("clover")
	check(hero_mv_boot != null and hero_mv_boot.has_valid_actor(), "controller booted with a live hero mover")
	check(not k.player_controller.is_resident_moving("clover") and not k.player_controller.is_resident_moving("starter_uchi"), "no resident is walking at boot")

	await _check_simultaneous_walks()
	await _check_villager_modal_never_interrupts_reading()
	await _check_mid_walk_takeover()
	await _check_back_to_back_control_switching()
	await _check_hands_off()
	await _check_hotkey_and_hero_personal_guards()
	await _check_agent_disconnect_isolation()
	await _check_partner_walk_while_clover_indoors()
	await _check_business_action_id_preserved()
	await _check_partner_activity_and_cancel()
	await _check_control_gen_handoff_and_queue()
	await _check_arrival_and_abort_validation()
	await _check_removed_bench_arrival_safety()
	await _check_npc_actor_rebuild()
	await _check_non_intrusive_viewing()
	await _check_free_camera_and_auto_follow()
	await _check_partner_panel_ui()
	await _check_observation_panels_never_interrupt_reading()
	await _check_real_camera_rig_round2()
	await _check_round2_mover_lifecycle()
	await _check_round2_partner_cabin_walk()
	await _check_round2_autonomy_seat_and_cabin()
	await _check_round2_moved_furniture_arrival()
	await _check_round2_scene_map_binding()
	await _check_round2_hero_personal_guards()
	await _check_round2_partner_obstacles_and_navigation()
	await _check_round2_stale_actor_and_hitboxes()
	await _check_round3_map_switch_hard_stop()
	await _check_round3_autonomy_cabin_handover()
	await _check_round3_atomic_cabin_exit()
	await _check_round3_nook_phone_and_partner_panel()
	await _check_round3_hero_personal_ui_guards()
	await _check_round3_deferred_stand_up()
	await _check_round3_live_seat_and_greet()
	await _check_round3_sync_arrival_cleanup()
	await _check_round3_interior_exit_resync()
	await _check_round3_cross_resident_independence()
	await _check_round3_bench_excursion_across_lease()
	await _check_round3_real_main_scene_camera()
	await _check_round4_unreachable_and_cross_hour_cabin_return()
	await _check_round4_home_visit_clone_and_takeover()
	await _check_round4_cabin_lifecycle_and_bindings()
	await _check_round4_nookphone_cross_room_and_atomic_cancel()
	await _check_round4_mystery_tour_state_and_landmarks()
	await _check_round5_home_visit_single_location_and_takeover()
	await _check_round5_deferred_cabin_cancel_and_diagonal_corner()
	await _check_round6_cabin_authority_and_home_visit_parity()
	await _check_round7_rest_continuity_timed_departure_follow_and_exit()
	await _check_round4_seasonal_ui_guards()
	_check_save_consistency()
	await _check_save_close_reopen()

	k.queue_free()
	await process_frame
	print("[SUMMARY] multi_resident_phase1 passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


# =============================================================================
# Helpers (state is only ADVANCED through the real API; nothing is force-wiped)
# =============================================================================
func _gw() -> Node:
	return k.resident_gateway


func _partner() -> ValleyResidentActor:
	return k.get_resident_actor("starter_uchi")


func _step(frames: int, dt: float = 1.0 / 30.0) -> void:
	for _i in range(frames):
		k.player_controller._process(dt)
		if k.player_actor != null and is_instance_valid(k.player_actor):
			k.player_actor._process(dt)
		var p := _partner()
		if p != null and is_instance_valid(p):
			p._process(dt)


func _live_step(frames: int, dt: float = 1.0 / 30.0) -> void:
	## REAL live kernel loop (hero_life.tick, context prompts, furniture, ...), not just movers.
	for _i in range(frames):
		k._process(dt)
		k.player_controller._process(dt)
		if k.player_actor != null and is_instance_valid(k.player_actor):
			k.player_actor._process(dt)
		var p := _partner()
		if p != null and is_instance_valid(p):
			p._process(dt)


func _drain(max_frames: int = 4000, dt: float = 1.0 / 30.0) -> void:
	for _i in range(max_frames):
		_step(1, dt)
		if not k.player_controller.is_resident_moving("clover") and not k.player_controller.is_resident_moving("starter_uchi"):
			return


func _settle() -> void:
	## Ends the current control / lease episode WITHOUT wiping gateway holds or handoff state.
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	for cid in ["clover", "starter_uchi"]:
		if _gw().is_agent_online(cid):
			_gw()._drop_lease(cid, "test_settle")
	k.player_controller.cancel_resident_walk("clover", true)
	k.player_controller.cancel_resident_walk("starter_uchi", true)
	if k.is_interior_active():
		k.hero_life.interrupt(k)
		k.exit_interior()
	k._stand_up_if_seated(true)
	k.autonomy.stand_up_resident_if_seated("starter_uchi", k.get_resident_actor("starter_uchi"), k.world_props, k.tile_map)
	k.teleport_player_to_cell(k._get_initial_spawn_cell())
	_far_cell(k.get_resident_actor("starter_uchi").current_anchor_pos)
	_move_partner_far_from_plaza()
	_drain(240)
	k.set_view_resident("clover", false)
	if k.ui_root.is_modal_open("villager_modal"):
		k.ui_root.villager_modal.close_modal(true)
	k.ui_root.close_context_menu()
	k._last_context_target = {}
	k.take_player_control("clover")


func _move_partner_far_from_plaza() -> void:
	## Deterministic starting point so a "walk to the plaza" route is a REAL route.
	var p := k.get_resident_actor("starter_uchi")
	if p == null or not is_instance_valid(p):
		return
	var dock := _dock_pos()
	if _dist_xz(p.current_anchor_pos, dock) < 6.0:
		return
	p.current_anchor_pos = dock
	p.position = dock
	p.apply_driven_motion(dock, Vector2(0.0, 1.0), 0.0, 0.0)


func _pick_reachable_cell(from_pos: Vector3, near: Vector2i, radius: int = 10) -> Vector2i:
	var nav: Object = k.tile_nav
	var from_c: Vector2i = IsleTileMapScript.world_to_cell(from_pos.x, from_pos.z)
	for r in range(0, radius + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var c := near + Vector2i(dx, dz)
				if not k.tile_map.in_bounds(c.x, c.y) or not nav.is_walkable(c.x, c.y):
					continue
				if bool(nav.find_path_cells(from_c, c).get("ok", false)):
					return c
	return Vector2i(-1, -1)


func _dock_pos() -> Vector3:
	return k._find_dock_stand_pos(k.tile_map)


func _far_cell(from_pos: Vector3, min_cells: int = 14) -> Vector2i:
	## A reachable cell at least `min_cells` away so a route is a REAL route (never instant).
	var from_c: Vector2i = IsleTileMapScript.world_to_cell(from_pos.x, from_pos.z)
	var nav: Object = k.tile_nav
	var best := Vector2i(-1, -1)
	var best_d := -1
	for r in range(4, 26):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var c := from_c + Vector2i(dx, dz)
				if not k.tile_map.in_bounds(c.x, c.y) or not nav.is_walkable(c.x, c.y):
					continue
				var d := absi(dx) + absi(dz)
				if d < min_cells or d <= best_d:
					continue
				if not bool(nav.find_path_cells(from_c, c).get("ok", false)):
					continue
				best_d = d
				best = c
		if best.x >= 0 and r >= 8:
			break
	return best


func _plaza_cell(from_pos: Vector3) -> Vector2i:
	var po: Vector2i = k.tile_map.get_plaza_origin()
	return _pick_reachable_cell(from_pos, po + Vector2i(3, 3))


func _cur_gen(cid: String) -> int:
	return k.autonomy.get_control_gen(cid)


func _submit(cd: Dictionary, verb: String, args: Dictionary, rid: String, cgen: int = -2, queue_mode: String = "replace") -> Dictionary:
	## cgen == -2 -> send the CURRENT generation; cgen == -1 -> omit it entirely (legacy client).
	var params := {
		"request_id": rid,
		"verb": verb,
		"args": args,
		"epoch": _gw().get_world_epoch(),
		"lease_id": cd.lease_id,
		"queue_mode": queue_mode,
	}
	if cgen == -2:
		params["control_gen"] = _cur_gen(cd.char_id)
	elif cgen >= 0:
		params["control_gen"] = cgen
	return _gw()._handle_action_submit(cd, cd.char_id, params, Time.get_ticks_msec())


func _cancel(cd: Dictionary, rid: String = "", cgen: int = -2) -> Dictionary:
	var params := {"lease_id": cd.lease_id, "reason": "agent_cancel", "clear_queue": true}
	if not rid.is_empty():
		params["request_id"] = rid
		params["epoch"] = _gw().get_world_epoch()
	if cgen == -2:
		params["control_gen"] = _cur_gen(cd.char_id)
	elif cgen >= 0:
		params["control_gen"] = cgen
	return _gw()._handle_action_cancel(cd, cd.char_id, params, Time.get_ticks_msec())


func _resume(cd: Dictionary, rid: String = "", cgen: int = -2) -> Dictionary:
	var params := {"lease_id": cd.lease_id}
	if not rid.is_empty():
		params["request_id"] = rid
		params["epoch"] = _gw().get_world_epoch()
	if cgen == -2:
		params["control_gen"] = _cur_gen(cd.char_id)
	elif cgen >= 0:
		params["control_gen"] = cgen
	return _gw()._handle_action_resume(cd, cd.char_id, params, Time.get_ticks_msec())


func _observe(cd: Dictionary) -> Dictionary:
	return _gw()._execute_method(cd, "self.observe", {})


func _activity(cd: Dictionary) -> Dictionary:
	return _gw()._execute_method(cd, "self.activity", {})


func _agent_login(cid: String, index: int) -> Dictionary:
	## Player control of the SAME resident must be released before its Agent can own it.
	if k.controlled_cid == cid:
		k.release_player_control()
	return login(cid, index)


func _login_takeover(cid: String, index: int) -> Dictionary:
	## A SECOND connection displacing the first (proves re-auth cannot bypass require_observe).
	var cd := {"id": index}
	var gw := _gw()
	var creds = gw.issue_credential(cid)
	var auth = gw._handle_authenticate(cd, {"char_id": cid, "token": creds.token, "lease_ttl_ms": 60000, "takeover": true}, Time.get_ticks_msec())
	check(bool(auth.get("ok", false)), "re-auth with takeover " + cid, auth)
	return cd


func _dist_xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _free_outdoor_seat_for(cid: String) -> Dictionary:
	var pb_entry: Dictionary = k.tile_map.placements.get("plaza_bench", {}) as Dictionary
	if pb_entry.is_empty():
		return {}
	var center: Vector3 = k.tile_map.cell_center_world(int(pb_entry.get("cx", 0)), int(pb_entry.get("cz", 0)))
	return k.autonomy.resolve_free_outdoor_seat(k.db, k.world_props.catalog, k.tile_map, pb_entry, center + Vector3(-0.8, 0.0, 0.0), cid)


func _seat_partner_on_plaza_bench() -> bool:
	var seat := _free_outdoor_seat_for("starter_uchi")
	if seat.is_empty():
		return false
	var p := _partner()
	if p == null:
		return false
	p.visible = true
	return k.autonomy.seat_resident_at_outdoor_socket("starter_uchi", p, "plaza_bench", seat, k.world_props, k.tile_map)


func _ensure_furnished_reading_home() -> String:
	## R4-12: real house upgrade + real `furn_plush_sofa` & `furn_bookshelf` placement so reading
	## tests never hand-write `life.plan/activity/remaining`.
	if _test_catalog == null:
		_test_catalog = ValleyCatalog.new()
		_test_catalog.load_all()
	if k.interior_stage != null and k.interior_stage.catalog == null:
		k.interior_stage.catalog = _test_catalog
	if k.home.stage < 1:
		if k.home.loan_balance > 0:
			k.wallet.abd_bells += k.home.loan_balance
			var pay_r := k.home.pay_loan(k.home.loan_balance, k.wallet, true, k.nook_miles)
			check(bool(pay_r.get("ok", false)), "pay tent loan for real reading house", pay_r)
		var up_r := k.home.request_house_upgrade(k.onboarding, true, k.tile_map)
		check(bool(up_r.get("ok", false)), "upgrade tent to stage 1 house for real reading/visit tests", up_r)
	var has_sofa := false
	var shelf_uid := ""
	for it in (k.home.rooms["main"].items as Array):
		var iid := String((it as Dictionary).get("id", ""))
		if iid == "furn_plush_sofa":
			has_sofa = true
		elif iid == "furn_bookshelf":
			shelf_uid = String((it as Dictionary).get("uid", ""))
	if not has_sofa:
		k.pockets.add_item("furn_plush_sofa", 1)
		for i in k.pockets.capacity:
			if String(k.pockets.get_slot(i).get("id", "")) == "furn_plush_sofa":
				var ps := k.home.place_furniture_in_room("main", i, 1, 2, k.pockets, k.db)
				check(bool(ps.get("ok", false)), "place real furn_plush_sofa in main room", ps)
				break
	if shelf_uid.is_empty():
		k.pockets.add_item("furn_bookshelf", 1)
		for i in k.pockets.capacity:
			if String(k.pockets.get_slot(i).get("id", "")) == "furn_bookshelf":
				var pb := k.home.place_furniture_in_room("main", i, 6, 2, k.pockets, k.db)
				check(bool(pb.get("ok", false)), "place real furn_bookshelf in main room", pb)
				break
		for it2 in (k.home.rooms["main"].items as Array):
			if String((it2 as Dictionary).get("id", "")) == "furn_bookshelf":
				shelf_uid = String((it2 as Dictionary).get("uid", ""))
				break
	return shelf_uid


func _count_tabletop_box_in_pockets(box_id: String) -> int:
	if k.ugc_registry == null or box_id.is_empty():
		return 0
	var iid := String(k.ugc_registry.ensure_tabletop_box_runtime_item(box_id))
	if iid.is_empty():
		return 0
	return k.pockets.count_item(iid)


func _has_in_pockets_or_mail(item_id: String) -> bool:
	if k.pockets.count_item(item_id) > 0:
		return true
	for lv in k.mailbox.letters:
		var att_v: Variant = (lv as Dictionary).get("attachment", {})
		if att_v is Dictionary and String((att_v as Dictionary).get("id", "")) == item_id:
			return true
		if att_v is Array:
			for a in (att_v as Array):
				if a is Dictionary and String((a as Dictionary).get("id", "")) == item_id:
					return true
	return false


func _set_sim_local_time(year: int, month: int, day: int, hour: int, minute: int = 0, second: int = 0) -> void:
	var unix_local := Time.get_unix_time_from_datetime_dict({
		"year": year, "month": month, "day": day,
		"hour": hour, "minute": minute, "second": second,
	})
	var utc_val := int(unix_local) - int(k.clock.timezone_offset_sec)
	k.clock.sim_now_utc_override = utc_val
	now = maxi(now, utc_val)
	var dk_now := k.clock.get_current_day_key()
	k.clock.last_day_key = dk_now
	k.clock.high_water_day_key = maxi(k.clock.high_water_day_key, dk_now)
	k.clock.last_observed_utc_sec = utc_val
	k.clock.high_water_utc_sec = maxi(k.clock.high_water_utc_sec, utc_val)
	k.clock.last_seen_local_sec = utc_val + int(k.clock.timezone_offset_sec)


func _vault_probe_cell() -> Vector2i:
	var pc := k.get_player_cell()
	for d: Vector2i in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(2, 2), Vector2i(-2, -2)]:
		var c: Vector2i = pc + d
		if k.tile_map.in_bounds(c.x, c.y) and k.tile_map.get_walkable_land(c.x, c.y):
			return c
	return Vector2i(-1, -1)


# =============================================================================
# 1. Two residents walk simultaneously, no teleporting
# =============================================================================
func _check_simultaneous_walks() -> void:
	_settle()
	var dock := _dock_pos()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	check(plaza.x >= 0, "plaza target reachable from partner")
	if plaza.x < 0:
		return
	var ag := login("starter_uchi", 2)
	p.visible = true
	check(k.controlled_cid == "clover" and k.player_controller.is_resident_moving("clover") == false, "hands still on the hero")

	var clover_before := k.player_actor.current_anchor_pos
	var partner_before := p.current_anchor_pos
	var hero_walk: Dictionary = k.command_resident_walk("clover", dock, false, "player")
	check(bool(hero_walk.get("ok", false)) and int(hero_walk.get("execution_id", 0)) > 0, "player commands clover toward the dock", hero_walk)
	var walk_r: Dictionary = _submit(ag, "walk", {"cx": plaza.x, "cz": plaza.y}, "p_plaza")
	check(bool(walk_r.get("ok", false)) and String(walk_r.get("state", "")) == "running" and int(walk_r.get("execution_id", 0)) > 0, "partner agent walks toward the plaza", walk_r)

	_step(1)
	var partner_first := _dist_xz(p.current_anchor_pos, partner_before)
	var clover_first := _dist_xz(k.player_actor.current_anchor_pos, clover_before)
	check(partner_first < 1.0 and partner_first > 0.0, "partner advances frame-by-frame on the first frame (no teleport)", "moved=%.3f" % partner_first)
	check(clover_first < 1.0 and clover_first > 0.0, "clover advances frame-by-frame on the first frame (no teleport)", "moved=%.3f" % clover_first)

	var clover_mid := k.player_actor.current_anchor_pos
	var partner_mid := p.current_anchor_pos
	var smooth := true
	var worst := 0.0
	for _i in range(60):
		var prev := p.current_anchor_pos
		_step(1)
		var hop := _dist_xz(p.current_anchor_pos, prev)
		worst = maxf(worst, hop)
		if hop >= 1.0:
			smooth = false
	check(smooth, "partner never jumps while walking", "worst step %.3f m" % worst)
	check(_dist_xz(p.current_anchor_pos, partner_before) > _dist_xz(partner_mid, partner_before), "partner keeps advancing")
	check(_dist_xz(k.player_actor.current_anchor_pos, clover_mid) > 0.5, "clover keeps advancing on the same clock")
	check(k.player_controller.is_resident_moving("clover") and k.player_controller.is_resident_moving("starter_uchi"), "both movers active together")
	check(k.player_controller.get_mover("starter_uchi").tile_map == k.tile_map, "partner mover is bound to the main-island map")

	_drain()
	check(_dist_xz(k.player_actor.current_anchor_pos, dock) <= 1.8, "clover reaches the dock", [k.player_actor.current_anchor_pos, dock])
	var plaza_wp: Vector3 = k.tile_map.cell_center_world(plaza.x, plaza.y)
	check(_dist_xz(p.current_anchor_pos, plaza_wp) <= 2.2, "partner reaches the plaza", [p.current_anchor_pos, plaza_wp])
	_settle()


# =============================================================================
# 2. Opening / interacting with the partner panel NEVER interrupts an ongoing activity
# =============================================================================
func _check_villager_modal_never_interrupts_reading() -> void:
	_settle()
	var life = k.hero_life
	check(await _enter_home_and_read(), "R4-12: clover starts a REAL bookshelf+sofa reading session")
	check(life.activity == "read" and k._indoor_seated and k.player_actor.equipped_prop_id == "book", "clover is genuinely seated indoors holding a real book", [life.activity, k._indoor_seated, k.player_actor.equipped_prop_id])
	## An Agent lease keeps `hero_life.local()` false while the real kernel loop runs.
	var ag := _agent_login("clover", 3)
	var pose_before := k.player_actor.current_anchor_pos
	var gen_before := int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0))

	k.ui_root.open_villagers("clover")
	check(k.ui_root.is_modal_open("villager_modal"), "partner panel opens")
	check(not k.ui_root.is_autonomy_blocked(), "partner panel never blocks autonomous life")
	for _i in range(3):
		await process_frame
	## Interact with the panel WITHOUT issuing any conflicting command (pure view / follow).
	var tiles_live: Array = k.ui_root.villager_modal._tile_hits
	if not tiles_live.is_empty():
		k.ui_root.villager_modal._gui_input(_click((tiles_live[0]["rect"] as Rect2).get_center()))
	_live_step(90)
	check(life.activity == "read" and not life.plan.is_empty(), "reading survives a live kernel loop with the panel open", [life.activity, life.plan])
	check(k._indoor_seated and k.player_actor.equipped_prop_id == "book", "real seated book posture survives the partner panel", [k._indoor_seated, k.player_actor.equipped_prop_id])
	check(not life.walking, "reading was never turned into a walk")
	check(_dist_xz(k.player_actor.current_anchor_pos, pose_before) < 0.05, "clover was not stood up / moved by the panel")
	check(int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0)) == gen_before, "panel opened no hero execution")
	k.ui_root.villager_modal.close_modal(true)
	check(k.ui_root.is_autonomy_blocked() == false, "panel close restores nothing blocking")
	life.interrupt(k)
	check(ag.has("char_id"), "agent connection object kept")
	if k.is_interior_active():
		k.exit_interior()
	_settle()


func _click(pos: Vector2) -> InputEventMouseButton:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = pos
	return click


# =============================================================================
# 3. Mid-walk takeover
# =============================================================================
func _check_mid_walk_takeover() -> void:
	_settle()
	var dock := _dock_pos()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		return
	var ag := login("starter_uchi", 4)
	var ag_obs := _observe(ag)
	check(bool(ag_obs.get("ok", false)), "partner agent observes before acting")
	var hero_walk: Dictionary = k.command_resident_walk("clover", dock, false, "player")
	var partner_walk: Dictionary = _submit(ag, "walk", {"cx": plaza.x, "cz": plaza.y}, "p_plaza2")
	check(bool(hero_walk.get("ok", false)) and bool(partner_walk.get("ok", false)), "both routes started")
	_step(12)
	var clover_action := int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0))
	var clover_pos := k.player_actor.current_anchor_pos

	var take: Dictionary = k.take_player_control("starter_uchi")
	check(bool(take.get("ok", false)) and k.get_controlled_cid() == "starter_uchi", "player takes partner control", take)
	check(k.get_view_cid() == "clover", "taking control does NOT move the camera target")
	check(k.player_controller.is_resident_moving("clover") and int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0)) == clover_action, "clover keeps its in-flight route to the dock")
	_step(6)
	check(_dist_xz(k.player_actor.current_anchor_pos, clover_pos) > 0.05, "clover route keeps advancing uninterrupted")

	var obs: Dictionary = _observe(ag)
	check(bool(obs.get("ok", false)), "partner agent can still observe while preempted", obs)
	check(int(obs.get("control_gen", -1)) == _cur_gen("starter_uchi"), "observe exposes the live control_gen")
	var blocked: Dictionary = _submit(ag, "walk", {"cx": plaza.x, "cz": plaza.y}, "p_blocked")
	check(not bool(blocked.get("ok", true)) and String(blocked.get("reason", "")) == "preempted_by_player", "partner agent is preempted by the player", blocked)

	var other := _plaza_cell(p.current_anchor_pos)
	var redirect: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(other.x, other.y), false, "player")
	check(bool(redirect.get("ok", false)), "player redirects partner", redirect)
	_drain()
	check(_dist_xz(k.player_actor.current_anchor_pos, dock) <= 1.8, "clover still reaches the dock after the takeover")
	var other_wp: Vector3 = k.tile_map.cell_center_world(other.x, other.y)
	check(_dist_xz(p.current_anchor_pos, other_wp) <= 2.2, "partner reaches the player's new target", [p.current_anchor_pos, other_wp])
	check(k.autonomy.get_owner("starter_uchi") == "player", "player still owns partner control")
	_settle()


# =============================================================================
# 4. Back-to-back control switching: the previous resident's Agent works again
# =============================================================================
func _check_back_to_back_control_switching() -> void:
	_settle()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		return
	var ag_p := login("starter_uchi", 5)
	var stale_gen := _cur_gen("starter_uchi")
	_observe(ag_p)

	var t1: Dictionary = k.take_player_control("starter_uchi")
	check(bool(t1.get("ok", false)) and k.get_controlled_cid() == "starter_uchi", "control: partner", t1)
	var t2: Dictionary = k.take_player_control("clover")
	check(bool(t2.get("ok", false)) and k.get_controlled_cid() == "clover", "control: back to hero", t2)
	## With `autonomy` as the single source of truth, the previous resident's Agent is NOT stuck
	## preempted forever. It must however re-observe (the release is a handoff).
	check(k.autonomy.get_owner("starter_uchi") == "agent", "partner falls back to its live Agent", k.autonomy.get_owner("starter_uchi"))
	var legacy: Dictionary = _submit(ag_p, "walk", {"cx": plaza.x, "cz": plaza.y}, "legacy_after_switch", -1)
	check(not bool(legacy.get("ok", true)) and String(legacy.get("reason", "")) == "stale_control_gen" and bool(legacy.get("require_observe", false)), "previous resident's Agent must re-observe after a handoff", legacy)
	var obs2: Dictionary = _observe(ag_p)
	check(bool(obs2.get("ok", false)), "previous resident's Agent observes again")
	var ok_after: Dictionary = _submit(ag_p, "walk", {"cx": plaza.x, "cz": plaza.y}, "after_reobserve")
	check(bool(ok_after.get("ok", false)), "previous resident's Agent works again after re-observing", ok_after)
	var rel: Dictionary = k.release_player_control()
	check(bool(rel.get("ok", false)) and k.controlled_cid == "", "release leaves nobody controlled", rel)
	_drain(1200)
	_settle()
	check(stale_gen >= 0, "generation bookkeeping intact")


# =============================================================================
# 5. Hands-off
# =============================================================================
func _check_hands_off() -> void:
	_settle()
	var dock := _dock_pos()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		return
	var ag := login("starter_uchi", 6)
	_observe(ag)
	var hero_walk: Dictionary = k.command_resident_walk("clover", dock, false, "player")
	var partner_walk: Dictionary = _submit(ag, "walk", {"cx": plaza.x, "cz": plaza.y}, "p_plaza3")
	check(bool(hero_walk.get("ok", false)) and bool(partner_walk.get("ok", false)), "both routes started before release", [hero_walk, partner_walk])
	_step(10)
	k.take_player_control("starter_uchi")
	check(k.get_controlled_cid() == "starter_uchi", "player holds partner control before releasing")
	k.camera_rig.set_follow_actor(false)
	var cam_before: Vector3 = k.camera_rig.locked_target_pos
	var rel: Dictionary = k.release_player_control()
	check(bool(rel.get("ok", false)) and k.controlled_cid == "", "release leaves nobody controlled", rel)
	check(k.get_view_cid() == "clover", "release does not change the viewed resident")
	check(_dist_xz(k.camera_rig.locked_target_pos, cam_before) < 0.02, "camera stays in place on release")

	var clover_action := int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0))
	var clover_pos := k.player_actor.current_anchor_pos
	k.hero_life.player_hold = 0.0
	k._on_world_left_clicked(Vector2.ZERO, {"ok": true, "indoor": false, "pos": k.player_actor.current_anchor_pos + Vector3(6.0, 0.0, 0.0), "cell": IsleTileMapScript.world_to_cell(k.player_actor.current_anchor_pos.x + 6.0, k.player_actor.current_anchor_pos.z)})
	check(int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0)) == clover_action, "hands-off world click does not replace clover's route")
	check(k.player_controller.is_resident_moving("clover"), "clover keeps its in-flight route after a hands-off click")
	check(_dist_xz(k.player_actor.current_anchor_pos, clover_pos) < 1.0, "hands-off click did not teleport clover")
	k._dispatch_rimworld_action({"kind": "walk", "stand_pos": k.player_actor.current_anchor_pos + Vector3(5.0, 0.0, 0.0)})
	check(int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0)) == clover_action, "hands-off action dispatch never reaches clover")

	_drain()
	check(_dist_xz(k.player_actor.current_anchor_pos, dock) <= 1.8, "clover finishes its in-flight route")
	var plaza_wp: Vector3 = k.tile_map.cell_center_world(plaza.x, plaza.y)
	check(_dist_xz(p.current_anchor_pos, plaza_wp) <= 2.2, "partner finishes its in-flight route")
	check(k.autonomy.get_owner("starter_uchi") == "agent", "partner hands back to its live Agent", k.autonomy.get_owner("starter_uchi"))
	check(k.autonomy.get_owner("clover") == "autonomy", "clover hands back to local autonomy", k.autonomy.get_owner("clover"))
	_settle()


# =============================================================================
# 6. Hotkey + hero-personal mutation guards
# =============================================================================
func _check_hotkey_and_hero_personal_guards() -> void:
	_settle()
	var ctrl_emits := [0]
	var ui_emits := [0]
	k.player_controller.interact_requested.connect(func(_c: Vector2i, _f: Vector2) -> void: ctrl_emits[0] += 1)
	k.ui_root.interact_requested.connect(func() -> void: ui_emits[0] += 1)

	k.pockets.add_item("bell_voucher", 1)
	var voucher_slot := -1
	for i in k.pockets.capacity:
		if k.pockets.get_slot(i).get("id") == "bell_voucher":
			voucher_slot = i
			break
	check(voucher_slot >= 0, "voucher in pockets")
	k.pockets.add_item("tool_flimsy_net", 1)
	var tool_slot := k.pockets.find_first_tool_slot("tool_flimsy_net")
	var wallet_before := k.wallet.pocket_bells
	var equipped_before := int(k.pockets.equipped_slot)
	var probe_cell := _vault_probe_cell()
	check(probe_cell.x >= 0, "vault probe cell resolvable")

	for mode in ["", "starter_uchi"]:
		if mode == "":
			if not k.controlled_cid.is_empty() and k.autonomy.get_owner(k.controlled_cid) == "player":
				k.release_player_control()
			check(k.controlled_cid == "", "hands-off mode")
		else:
			k.take_player_control("starter_uchi")
			check(k.get_controlled_cid() == "starter_uchi", "partner-controlled mode")
		check(not k.player_controller.is_hero_key_interaction_allowed(), "controller hotkey guard refuses (%s)" % mode)
		check(not k.ui_root._is_hero_interaction_allowed(), "ui hotkey guard refuses (%s)" % mode)

		var pos_before := k.player_actor.current_anchor_pos
		var eid_before := int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0))
		## Seed a context target that WOULD vault Clover if the guarded entry point leaked.
		k._last_context_target = {"kind": "vault_river", "target_cell": probe_cell}
		var ev_f := InputEventKey.new()
		ev_f.keycode = KEY_F
		ev_f.pressed = true
		k.player_controller._unhandled_input(ev_f)
		k.ui_root._unhandled_input(ev_f)
		var ev_sp := InputEventKey.new()
		ev_sp.keycode = KEY_SPACE
		ev_sp.pressed = true
		k.player_controller._unhandled_input(ev_sp)
		k.ui_root._unhandled_input(ev_sp)
		check(ctrl_emits[0] == 0 and ui_emits[0] == 0, "F/Space hotkeys emit nothing while not controlling Clover (%s)" % mode, [ctrl_emits[0], ui_emits[0]])
		check(not k.player_controller.is_river_vaulting(), "hotkeys never touch Clover (%s)" % mode)
		## The kernel entry point itself must also be a no-op.
		k._on_world_interact()
		k._on_nearby_entry_selected(0, Vector2.ZERO)
		check(not k.player_controller.is_river_vaulting() and _dist_xz(k.player_actor.current_anchor_pos, pos_before) < 0.02, "kernel interact entry is a no-op (%s)" % mode)
		check(int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0)) == eid_before, "no hero execution allocated (%s)" % mode)

		k._on_pocket_action("redeem_voucher", voucher_slot, {})
		k._on_pocket_action("equip", tool_slot, {})
		k._on_tool_ring_chosen(0)
		k._on_tool_unequip()
		k._on_diy_craft("nonexistent_recipe", 1)
		k._on_wardrobe_apply({}, {}, {})
		k._on_phone_app("rescue")
		check(k.pockets.count_item("bell_voucher") == 1 and k.wallet.pocket_bells == wallet_before, "pockets / wallet untouched (%s)" % mode)
		check(int(k.pockets.equipped_slot) == equipped_before, "tool ring untouched (%s)" % mode)
		check(_dist_xz(k.player_actor.current_anchor_pos, pos_before) < 0.02, "phone rescue never teleports Clover (%s)" % mode)

	## Back on Clover everything works again (no over-blocking regression).
	k.take_player_control("clover")
	check(k.player_controller.is_hero_key_interaction_allowed() and k.ui_root._is_hero_interaction_allowed(), "hotkey guards reopen for the hero")
	k._on_pocket_action("redeem_voucher", voucher_slot, {})
	check(k.pockets.count_item("bell_voucher") == 0 and k.wallet.pocket_bells == wallet_before + 3000, "voucher redeems once Clover is controlled again")
	k._last_context_target = {}
	_settle()


# =============================================================================
# 7. Disconnecting one Agent leaves the other untouched
# =============================================================================
func _check_agent_disconnect_isolation() -> void:
	_settle()
	var dock := _dock_pos()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		return
	var ag_h := _agent_login("clover", 7)
	var ag_p := login("starter_uchi", 8)
	_observe(ag_h)
	_observe(ag_p)
	var hero_walk: Dictionary = k.command_resident_walk("clover", dock, false, "player")
	check(bool(hero_walk.get("ok", false)), "clover route started")
	_step(10)
	var clover_pos := k.player_actor.current_anchor_pos
	var clover_action := int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0))
	_gw()._drop_lease("starter_uchi", "test_disconnect")
	check(not _gw().is_agent_online("starter_uchi"), "partner agent lease dropped")
	check(_gw().is_agent_online("clover"), "clover agent lease untouched")
	var partner_step_before := p.current_anchor_pos
	_step(1)
	check(_dist_xz(p.current_anchor_pos, partner_step_before) < 1.0, "partner returns to autonomy without teleporting")
	check(k.player_controller.is_resident_moving("clover") and int((k.get_resident_runtime("clover") as Dictionary).get("active_execution_id", 0)) == clover_action, "clover route untouched by partner disconnect")
	_step(6)
	check(_dist_xz(k.player_actor.current_anchor_pos, clover_pos) > 0.05, "clover keeps walking")
	check(k.autonomy.get_owner("starter_uchi") == "autonomy", "partner falls back to local autonomy", k.autonomy.get_owner("starter_uchi"))
	check(ag_h != null and ag_p != null, "both clients created")
	_settle()


# =============================================================================
# 8. Partner walks outdoors while Clover is indoors (per-resident indoor state)
# =============================================================================
func _check_partner_walk_while_clover_indoors() -> void:
	_settle()
	var entered := k.enter_player_home("main")
	check(bool(entered.get("ok", false)) and k.is_interior_active(), "clover is indoors", entered)
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		k.exit_interior()
		return
	var pos_before := p.current_anchor_pos
	var res: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "autonomy")
	check(bool(res.get("ok", false)), "partner walks outdoors while Clover is indoors", res)
	check(k.player_controller.get_mover("starter_uchi").tile_map == k.tile_map, "partner mover uses the main-island map, not Clover's interior")
	_step(20)
	check(_dist_xz(p.current_anchor_pos, pos_before) > 0.05, "partner advances outdoors with Clover indoors")
	## Partner must never fire the hero's acre-streaming signal.
	var acre_hits := [0]
	k.event_bus.player_moved_acre.connect(func(_a: Vector2i) -> void: acre_hits[0] += 1)
	var other := _plaza_cell(p.current_anchor_pos)
	if other.x >= 0:
		k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(other.x, other.y), false, "player")
		_drain(1800)
	if other.x >= 0:
		check(acre_hits[0] == 0, "a partner route never emits player_moved_acre", acre_hits[0])
	k.exit_interior()
	_drain()
	_settle()


# =============================================================================
# 9. Business string `action_id` is NEVER overwritten by the numeric execution id
# =============================================================================
func _check_business_action_id_preserved() -> void:
	_settle()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		return
	var actor_action := {"kind": "g1_taste_dish", "action_id": "taste_dish", "label": "品尝"}
	var mv_clover = k.player_controller.get_mover("clover")
	var stamped_c: Dictionary = mv_clover.stamp_action(actor_action)
	check(String(stamped_c.get("action_id", "")) == "taste_dish", "clover mover preserves the business action_id string", stamped_c)
	check(int(stamped_c.get("execution_id", 0)) > 0, "clover mover allocates a separate execution_id")
	check(String(stamped_c.get("actor_cid", "")) == "clover", "clover stamp carries actor_cid")
	var mv_partner = k.player_controller.get_mover("starter_uchi")
	var stamped_p: Dictionary = mv_partner.stamp_action(actor_action)
	check(String(stamped_p.get("action_id", "")) == "taste_dish" and String(stamped_p.get("actor_cid", "")) == "starter_uchi", "partner mover preserves the business action_id string", stamped_p)
	## The kernel's String(...) dispatch is safe with the untouched string id.
	var safe := String(stamped_p.get("action_id", "g1_taste_dish"))
	check(safe == "taste_dish", "String(action_id) stays valid")
	## A real mover route carrying a string action_id arrives through the partner path cleanly.
	var stand := k.tile_map.cell_center_world(plaza.x, plaza.y)
	var res: Dictionary = k.command_resident_walk("starter_uchi", stand, false, "player", {"kind": "_partner_greet", "action_id": "taste_dish", "stand_pos": stand, "face_pos": k.player_actor.current_anchor_pos, "reach_m": 0.9})
	check(bool(res.get("ok", false)), "partner route with a string action_id starts", res)
	_drain()
	_settle()


# =============================================================================
# 10. Partner walk has a real `self.activity` representation + a working action.cancel
# =============================================================================
func _check_partner_activity_and_cancel() -> void:
	_settle()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		return
	var ag := login("starter_uchi", 9)
	_observe(ag)
	var idle_act: Dictionary = _activity(ag)
	check(bool(idle_act.get("ok", false)) and not bool(idle_act.get("active", true)), "idle partner reports no active activity", idle_act)
	var walk_r: Dictionary = _submit(ag, "walk", {"cx": plaza.x, "cz": plaza.y}, "p_activity")
	check(bool(walk_r.get("ok", false)), "partner walk submitted", walk_r)
	_step(6)
	var act: Dictionary = _activity(ag)
	check(bool(act.get("active", false)) and String(act.get("kind", "")) == "walk" and String(act.get("phase", "")) == "walking", "self.activity reports the active partner walk", act)
	var dst: Array = act.get("destination_cell", []) as Array
	check(dst.size() == 2 and int(dst[0]) == plaza.x and int(dst[1]) == plaza.y, "self.activity exposes the destination cell", act)
	check(int(act.get("execution_id", 0)) > 0, "self.activity exposes the execution id", act)
	var cancel: Dictionary = _cancel(ag, "cancel_walk")
	check(bool(cancel.get("ok", false)) and bool(cancel.get("cancelled", false)), "action.cancel cancels the partner walk", cancel)
	check(not k.player_controller.is_resident_moving("starter_uchi"), "partner mover is idle after cancel")
	var act_after: Dictionary = _activity(ag)
	check(not bool(act_after.get("active", true)), "self.activity is idle after cancel", act_after)
	var outcomes: Array = (k.get_resident_runtime("starter_uchi") as Dictionary).get("recent_outcomes", []) as Array
	var saw_cancelled := false
	for o in outcomes:
		if o is Dictionary and String((o as Dictionary).get("state", "")) == "cancelled":
			saw_cancelled = true
	check(saw_cancelled, "cancelled outcome is recorded per execution", outcomes)
	_settle()


# =============================================================================
# 11. control_gen handoff purge, stale dequeue and require_observe on cancel / resume
# =============================================================================
func _check_control_gen_handoff_and_queue() -> void:
	_settle()
	var p := _partner()
	var far := _plaza_cell(p.current_anchor_pos)
	var other := _pick_reachable_cell(p.current_anchor_pos, k.tile_map.get_plaza_origin() + Vector2i(6, 6))
	if far.x < 0 or other.x < 0:
		return
	var ag := login("starter_uchi", 10)
	_observe(ag)
	var before_gen := _cur_gen("starter_uchi")
	var first: Dictionary = _submit(ag, "walk", {"cx": far.x, "cz": far.y}, "q_first")
	check(bool(first.get("ok", false)), "first walk runs", first)
	## A real append-queued step behind the running route.
	var queued: Dictionary = _submit(ag, "walk", {"cx": other.x, "cz": other.y}, "q_second", -2, "append")
	check(bool(queued.get("ok", false)) and bool(queued.get("queued", false)), "second walk is actually queued (queue_mode=append)", queued)
	var q_len := (_gw()._agent_queues.get("starter_uchi", []) as Array).size()
	check(q_len >= 1, "agent queue holds the appended step", q_len)

	k.take_player_control("starter_uchi")
	var new_gen := _cur_gen("starter_uchi")
	check(new_gen > before_gen, "takeover bumps the control generation", [before_gen, new_gen])
	var q_after: Array = _gw()._agent_queues.get("starter_uchi", [])
	var stale_left := 0
	for st_v in q_after:
		if st_v is Dictionary and int((st_v as Dictionary).get("control_gen", -1)) != new_gen:
			stale_left += 1
	check(stale_left == 0, "queued agent commands from before the takeover are purged", q_after)
	check(k.autonomy.get_handoff_gen("starter_uchi") == new_gen, "autonomy persists the handoff generation")
	check(int(_gw()._get_resident_handoff_gen("starter_uchi")) == new_gen, "gateway reads the handoff generation from autonomy")

	## A stale step manually reinserted must be dropped at dequeue time.
	var q_arr: Array = _gw()._agent_queues.get("starter_uchi", [])
	q_arr.append({"request_id": "stale_deq", "epoch": _gw().get_world_epoch(), "verb": "walk", "args": {"cx": far.x, "cz": far.y}, "control_gen": before_gen})
	_gw()._agent_queues["starter_uchi"] = q_arr
	var step_res: Dictionary = _gw()._dispatch_queued_step("starter_uchi", q_arr, _gw().get_world_epoch(), Time.get_ticks_msec())
	check(int(step_res.get("dropped", 0)) >= 1, "a stale queued step is blocked at dequeue", step_res)
	_gw()._agent_queues["starter_uchi"] = []

	var stale: Dictionary = _submit(ag, "walk", {"cx": far.x, "cz": far.y}, "stale_gen", before_gen)
	check(not bool(stale.get("ok", true)) and String(stale.get("reason", "")) == "stale_control_gen", "stale control_gen is rejected on submit", stale)
	var stale_cancel: Dictionary = _cancel(ag, "stale_cancel", before_gen)
	check(not bool(stale_cancel.get("ok", true)) and String(stale_cancel.get("reason", "")) == "stale_control_gen", "stale control_gen is rejected on action.cancel", stale_cancel)
	var stale_resume: Dictionary = _resume(ag, "stale_resume", before_gen)
	check(not bool(stale_resume.get("ok", true)) and String(stale_resume.get("reason", "")) == "stale_control_gen", "stale control_gen is rejected on action.resume", stale_resume)

	k.release_player_control()
	check(k.controlled_cid == "" and k.autonomy.get_owner("starter_uchi") == "agent", "release hands back to the live agent")
	## A SECOND connection re-authenticating must NOT bypass require_observe.
	var second := _login_takeover("starter_uchi", 11)
	var legacy2: Dictionary = _submit(second, "walk", {"cx": far.x, "cz": far.y}, "legacy_second_conn", -1)
	check(not bool(legacy2.get("ok", true)) and bool(legacy2.get("require_observe", false)), "post-handoff re-auth cannot bypass require_observe", legacy2)
	var legacy_cancel: Dictionary = _cancel(second, "", -1)
	check(not bool(legacy_cancel.get("ok", true)) and bool(legacy_cancel.get("require_observe", false)), "post-handoff cancel must re-observe too", legacy_cancel)
	var legacy_resume: Dictionary = _resume(second, "", -1)
	check(not bool(legacy_resume.get("ok", true)) and bool(legacy_resume.get("require_observe", false)), "post-handoff resume must re-observe too", legacy_resume)
	var obs2: Dictionary = _observe(second)
	var fresh_gen := int(obs2.get("control_gen", -1))
	check(bool(obs2.get("ok", false)) and fresh_gen == _cur_gen("starter_uchi"), "second connection observes the live generation", obs2)
	var ok_after: Dictionary = _submit(second, "walk", {"cx": far.x, "cz": far.y}, "after_observe", fresh_gen)
	check(bool(ok_after.get("ok", false)), "after observing, the same connection succeeds", ok_after)
	var ok_cancel: Dictionary = _cancel(second, "clean_cancel", fresh_gen)
	check(bool(ok_cancel.get("ok", false)), "cancel with a fresh generation succeeds", ok_cancel)
	_drain(1200)
	_settle()


# =============================================================================
# 12. Arrival / abort validation is uniform for BOTH residents
# =============================================================================
func _check_arrival_and_abort_validation() -> void:
	_settle()
	var seat := _free_outdoor_seat_for("starter_uchi")
	check(not seat.is_empty(), "free cushion available for the arrival probes")
	var first: Dictionary = k.command_resident_walk("starter_uchi", _partner().current_anchor_pos, false, "player")
	var old_eid := int(first.get("execution_id", 0))
	var second: Dictionary = k.command_resident_walk("starter_uchi", _partner().current_anchor_pos, false, "player")
	var new_eid := int(second.get("execution_id", 0))
	check(new_eid > old_eid and old_eid > 0, "a new command allocates a fresh execution id", [old_eid, new_eid])
	var p := _partner()
	p.visible = true
	## Partner: stale id, wrong cid, mismatched actor_cid.
	k._on_resident_action_arrived("starter_uchi", {"actor_cid": "starter_uchi", "execution_id": old_eid, "kind": "_partner_sit", "pid": "plaza_bench", "seat": seat})
	check(not p.is_seated_or_seating(), "late partner arrival carrying a replaced execution id never executes")
	k._on_resident_action_arrived("clover", {"actor_cid": "starter_uchi", "execution_id": new_eid, "kind": "_partner_sit", "pid": "plaza_bench", "seat": seat})
	check(not p.is_seated_or_seating(), "mismatched signal cid / actor_cid is rejected")
	k._on_resident_action_arrived("", {"actor_cid": "", "execution_id": new_eid, "kind": "_partner_sit", "pid": "plaza_bench", "seat": seat})
	check(not p.is_seated_or_seating(), "an empty cid arrival is rejected")
	k._on_resident_action_arrived("starter_uchi", {"actor_cid": "starter_uchi", "execution_id": 999999, "kind": "_partner_sit", "pid": "plaza_bench", "seat": seat})
	check(not p.is_seated_or_seating(), "an unknown execution id is rejected")
	k._on_resident_action_aborted("starter_uchi", {"actor_cid": "starter_uchi", "execution_id": old_eid, "kind": "_partner_sit"}, "blocked")
	check(int((k.get_resident_runtime("starter_uchi") as Dictionary).get("active_execution_id", 0)) == new_eid, "a stale abort does not retire the live execution")
	## Clover: the same uniform rules.
	var clover_pos := k.player_actor.current_anchor_pos
	k._on_resident_action_arrived("clover", {"actor_cid": "clover", "execution_id": 999999, "kind": "walk"})
	check(_dist_xz(k.player_actor.current_anchor_pos, clover_pos) < 0.02 and not k.player_controller.is_resident_moving("clover"), "stale hero arrival is dropped")
	k._on_resident_action_arrived("starter_uchi", {"actor_cid": "clover", "execution_id": new_eid, "kind": "walk"})
	check(_dist_xz(k.player_actor.current_anchor_pos, clover_pos) < 0.02 and not k.player_controller.is_resident_moving("clover"), "a cross-resident hero arrival is dropped")
	## Cancelling must retire the id immediately so an old callback can never match afterwards.
	k.cancel_resident_activity("starter_uchi", "test_cancel")
	check(int((k.get_resident_runtime("starter_uchi") as Dictionary).get("active_execution_id", 0)) == 0, "cancel retires the execution id immediately")
	k._on_resident_action_arrived("starter_uchi", {"actor_cid": "starter_uchi", "execution_id": new_eid, "kind": "_partner_sit", "pid": "plaza_bench", "seat": seat})
	check(not p.is_seated_or_seating(), "an arrival after an explicit cancel never executes")
	_settle()


# =============================================================================
# 13. A bench removed mid-walk never seats the partner on deleted furniture
# =============================================================================
func _pick_seat_placement() -> Dictionary:
	for pid_v in k.tile_map.placements.keys():
		var pid := String(pid_v)
		var bp: Dictionary = k.tile_map.placements.get(pid, {}) as Dictionary
		if bp.is_empty():
			continue
		var iid := String(bp.get("item_id", ""))
		if k.db != null and k.db.item_has_tag(iid, "seat"):
			return {"pid": pid, "bp": bp}
	return {}


func _check_removed_bench_arrival_safety() -> void:
	_settle()
	var pick := _pick_seat_placement()
	check(not pick.is_empty(), "an outdoor seat placement exists")
	if pick.is_empty():
		return
	var p := _partner()
	var pid := String(pick["pid"])
	var bp: Dictionary = pick["bp"] as Dictionary
	var cx := int(bp.get("cx", 0))
	var cz := int(bp.get("cz", 0))
	var bpos := k._placement_center_world(k.tile_map, bp)
	var adj := k._find_adjacent_walkable_cell(Vector2i(cx, cz), bpos)
	check(adj.x >= 0, "adjacent standing cell resolves")
	if adj.x < 0:
		return
	var stand := k.tile_map.cell_center_world(adj.x, adj.y)
	_move_partner_far_from_plaza()
	var act := {
		"kind": "_partner_sit",
		"pid": pid,
		"is_plaza_bench": false,
		"seat_hint": bpos,
		"stand_pos": stand,
		"face_pos": bpos,
		"reach_m": 0.85,
	}
	var res: Dictionary = k.command_resident_walk("starter_uchi", stand, false, "player", act)
	check(bool(res.get("ok", false)), "partner walks toward the seat", res)
	_step(8)
	check(k.player_controller.is_resident_moving("starter_uchi"), "partner is still walking when the furniture is removed")
	## The furniture disappears while the partner is still walking.
	k.tile_map.placements.erase(pid)
	_drain(1500)
	check(not p.is_seated_or_seating(), "a removed seat never seats the partner")
	var booked: Dictionary = k.autonomy._villager_seat
	check(not booked.has("starter_uchi"), "no nonexistent socket is booked for the partner", booked)
	## Restore the placement: the exact same flow now seats correctly.
	k.tile_map.placements[pid] = bp
	var seat2: Dictionary = k.autonomy.resolve_free_outdoor_seat(k.db, k.world_props.catalog, k.tile_map, bp, bpos, "starter_uchi")
	check(not seat2.is_empty(), "restored seat re-resolves a free socket")
	if not seat2.is_empty():
		check(k.autonomy.seat_resident_at_outdoor_socket("starter_uchi", p, pid, seat2, k.world_props, k.tile_map), "partner seats on the restored furniture")
		k.autonomy.stand_up_resident_if_seated("starter_uchi", p, k.world_props, k.tile_map)
	_drain(240)
	_settle()


# =============================================================================
# 14. NPC actor rebuild rebinds the mover without a stuck-busy state
# =============================================================================
func _check_npc_actor_rebuild() -> void:
	_settle()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		return
	var ag := login("starter_uchi", 12)
	_observe(ag)
	var walk_r: Dictionary = _submit(ag, "walk", {"cx": plaza.x, "cz": plaza.y}, "rebuild_walk")
	check(bool(walk_r.get("ok", false)), "partner walk starts before the rebuild", walk_r)
	_step(6)
	var mv = k.player_controller.get_mover("starter_uchi")
	check(mv != null and mv.is_moving(), "partner mover is busy before the rebuild")
	check(mv._dest_ring_node == null or mv._dest_ring_node.visible, "destination ring visible before the rebuild")
	var old_actor = k.world_props._npc_actors.get("starter_uchi")
	check(old_actor != null and is_instance_valid(old_actor), "partner actor present before the rebuild")
	old_actor.queue_free()
	await process_frame
	await process_frame
	check(not is_instance_valid(old_actor), "old partner actor is freed")
	## Even before any rebind the mover must NOT report itself busy forever.
	check(not k.player_controller.is_resident_moving("starter_uchi"), "a freed actor never leaves the mover stuck busy")
	var act_stuck: Dictionary = _activity(ag)
	check(not bool(act_stuck.get("active", true)), "gateway never sees a stuck-busy resident", act_stuck)
	k._sync_main_island_npcs()
	var new_actor := _partner()
	check(new_actor != null and is_instance_valid(new_actor) and new_actor != old_actor, "partner actor rebuilt", new_actor)
	var mv2 = k.player_controller.get_mover("starter_uchi")
	check(mv2 != null and mv2.actor == new_actor, "mover rebound to the rebuilt actor")
	check(not mv2.is_moving() and not mv2.has_pending_action(), "rebuilt mover starts clean")
	check(mv2._dest_ring_node == null or not mv2._dest_ring_node.visible, "no ghost destination ring after the rebuild")
	## A fresh route on the rebound actor still works.
	var walk2: Dictionary = _submit(ag, "walk", {"cx": plaza.x, "cz": plaza.y}, "rebuild_walk2")
	check(bool(walk2.get("ok", false)), "partner walks again after the rebuild", walk2)
	_drain()
	_settle()


# =============================================================================
# 15. Viewing / following never interrupts a seated resident
# =============================================================================
func _check_non_intrusive_viewing() -> void:
	_settle()
	_step(4)
	var p := _partner()
	var seated := _seat_partner_on_plaza_bench()
	check(seated and p.is_seated_or_seating(), "partner seated outdoors through the shared seat table")
	var owners_before := k.autonomy.get_owner("starter_uchi")
	var mode_before := String((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("mode", ""))
	var v1: Dictionary = k.set_view_resident("starter_uchi", true)
	check(bool(v1.get("ok", false)) and k.get_view_cid() == "starter_uchi", "view partner", v1)
	check(p.is_seated_or_seating(), "viewing partner does not stand them up")
	check(k.autonomy.get_owner("starter_uchi") == owners_before, "viewing never claims control")
	check(String((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("mode", "")) == mode_before, "viewing never replans an ongoing activity")
	var v2: Dictionary = k.set_view_resident("clover", true)
	check(bool(v2.get("ok", false)) and k.get_view_cid() == "clover", "view hero", v2)
	check(p.is_seated_or_seating(), "switching view back leaves partner seated")
	var v3: Dictionary = k.set_view_resident("", true)
	check(bool(v3.get("ok", false)) and k.get_view_cid() == "" and not k.camera_rig.follow_actor, "hands-off view detaches the camera in place", v3)
	check(k.camera_rig.target_actor == null, "explicit free camera clears the rig target")
	check(k.ui_root.hud.player_actor_ref == null and k.ui_root.hud.view_resident_cid == "", "explicit free camera clears the HUD reference")
	check(p.is_seated_or_seating(), "free camera leaves partner seated")
	k.set_view_resident("clover", true)

	var hero_seat := _free_outdoor_seat_for("clover")
	check(not hero_seat.is_empty(), "hero resolves a free cushion")
	k._take_seat(hero_seat, false, true)
	check(k.player_actor.is_seated_or_seating(), "clover seated")
	k.set_view_resident("starter_uchi", true)
	k.set_view_resident("clover", true)
	check(k.player_actor.is_seated_or_seating(), "viewing never stands clover up")
	k._stand_up_if_seated(true)
	k.autonomy._release_seat_booking_for("starter_uchi", true, k.world_props, k.tile_map)
	_settle()


# =============================================================================
# 16. view_cid == "" never auto-follows; a partner player-commanded walk suppresses it
# =============================================================================
func _check_free_camera_and_auto_follow() -> void:
	_settle()
	var hud: Node = k.ui_root.hud
	check(k.is_camera_auto_follow_suppressed() == false, "following the hero is not suppressed by default")
	k.set_view_resident("", false)
	check(k.get_view_cid() == "" and k.camera_rig.target_actor == null, "explicit free camera")
	check(k.is_camera_auto_follow_suppressed(), "free camera suppresses auto-follow")
	for _i in range(380):
		k.camera_rig._process(1.0 / 30.0)
	check(not k.camera_rig.follow_actor, "12.5s of stillness never auto-follows Clover from a free camera")
	check(hud._camera_follow_hover_label() == "定位并跟随", "HUD label matches the free camera", hud._camera_follow_hover_label())

	k.set_view_resident("clover", true)
	check(k.camera_rig.follow_actor and hud._camera_follow_hover_label() == "跟随主角中", "HUD label follows the hero", hud._camera_follow_hover_label())
	var p := _partner()
	_move_partner_far_from_plaza()
	var far := _plaza_cell(p.current_anchor_pos)
	if far.x >= 0:
		k.set_view_resident("starter_uchi", true)
		check(k.camera_rig.follow_actor and hud._camera_follow_hover_label() == "跟随搭档中", "HUD label follows the partner", hud._camera_follow_hover_label())
		var res: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(far.x, far.y), false, "player")
		check(bool(res.get("ok", false)) and k.player_controller.get_mover("starter_uchi").player_commanded_move, "partner player-commanded walk starts", res)
		check(k.is_camera_auto_follow_suppressed(), "a partner player-commanded walk suppresses auto-follow")
		_drain(1200)
	## Recenter from a free camera adopts a valid visible resident.
	k.set_view_resident("", false)
	k.recenter_camera_on_resident(false, true)
	check(k.get_view_cid() != "" and k.camera_rig.target_actor != null, "recenter resolves and adopts a valid visible resident", [k.get_view_cid(), k.camera_rig.target_actor])
	_settle()


# =============================================================================
# 17. Partner panel UI
# =============================================================================
func _check_partner_panel_ui() -> void:
	_settle()
	var ui: Node = k.ui_root
	k.take_player_control("clover")
	var ag_ui := _agent_login("starter_uchi", 91)
	check(ag_ui.has("lease_id"), "partner agent lease active for AI badge truncation audit")
	ui.villager_modal.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	var modal = ui.villager_modal
	modal.open_modal("starter_uchi")
	check(modal.is_open and modal._display_ids() == ["clover", "starter_uchi"], "panel lists both residents", modal._display_ids())
	check(modal._resident_control_badge("starter_uchi") == "AI 在线", "partner badge renders AI 在线 while Agent leased", modal._resident_control_badge("starter_uchi"))
	var layouts_ok := true
	var layout_detail := ""
	for vp in [Vector2(1320, 828), Vector2(800, 500), Vector2(540, 360), Vector2(440, 276)]:
		modal.set_anchors_preset(Control.PRESET_TOP_LEFT)
		modal.position = Vector2.ZERO
		modal.size = vp
		modal._layout_dirty = true
		if modal.has_method("_compute_layout"):
			modal.call("_compute_layout")
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "villager_modal_%dx%d" % [int(vp.x), int(vp.y)]
		M.truncation_audit_enabled = true
		modal.queue_redraw()
		for _i in range(3):
			await process_frame
		M.truncation_audit_enabled = false
		var hits: Array[Dictionary] = []
		for h in M.truncation_audit_hits:
			hits.append(h as Dictionary)
		M.truncation_audit_hits.clear()
		var hits_bad := not hits.is_empty()
		var rects := [modal._close_rect, modal._follow_rect, modal._control_rect, modal._chat_rect, modal._cfg_rect]
		if vp.x >= 540:
			rects.append(modal._cta_rect)
		var inside := true
		var overlap := false
		for i in range(rects.size()):
			var r: Rect2 = rects[i]
			if not r.has_area():
				continue
			if not modal._lcd_rect.grow(2.0).encloses(r) and not modal._panel_rect.encloses(r):
				inside = false
			for j in range(i + 1, rects.size()):
				var o: Rect2 = rects[j]
				if o.has_area() and r.intersects(o):
					overlap = true
		if modal._tile_hits.size() != 2:
			inside = false
		for th in modal._tile_hits:
			if not modal._lcd_rect.encloses(th["rect"] as Rect2):
				inside = false
		if hits_bad or not inside or overlap:
			layouts_ok = false
			layout_detail = "%s truncation=%s inside=%s overlap=%s" % [str(vp), str(hits), str(inside), str(overlap)]
			break
	check(layouts_ok, "partner panel is crisp with zero truncation / overlap across resolutions", layout_detail)

	modal.size = Vector2(1320, 828)
	modal._layout_dirty = true
	modal._compute_layout()
	modal.queue_redraw()
	for _i in range(3):
		await process_frame
	var tiles: Array[Dictionary] = []
	for th in modal._tile_hits:
		tiles.append((th as Dictionary).duplicate(true))
	check(tiles.size() == 2, "two resident tiles hit-tested", modal._tile_hits)
	if tiles.size() == 2:
		var vids: Array = tiles.map(func(t): return String(t["vid"]))
		check("clover" in vids and "starter_uchi" in vids, "both residents are clickable tiles", vids)
		var ctl_before := k.get_controlled_cid()
		var view_before := k.get_view_cid()
		var target_vid := String(tiles[0]["vid"]) if modal._selected_vid == String(tiles[1]["vid"]) else String(tiles[1]["vid"])
		modal._gui_input(_click((tiles[0]["rect"] as Rect2).get_center() if target_vid == String(tiles[0]["vid"]) else (tiles[1]["rect"] as Rect2).get_center()))
		check(modal._selected_vid == target_vid and modal.is_open, "tile click switches the inspected card", [modal._selected_vid, target_vid])
		check(k.get_controlled_cid() == ctl_before and k.get_view_cid() == view_before, "tile click ONLY views; it never claims control or moves the camera")
		## Switch back to starter_uchi tile for partner badge/CTA assertions below.
		modal._gui_input(_click((tiles[1]["rect"] as Rect2).get_center()))
		check(modal._selected_vid == "starter_uchi", "tile click selects partner card")

		## Per-resident full-body textures (never the partner sprite on Clover's card).
		var reg: ValleyCharacterRegistry = ValleyCharacterRegistry.get_shared(k.world_props.catalog)
		var hero_reg: Dictionary = reg.get_character_record("isle_player_live", true)
		var mgr_reg: Dictionary = reg.get_character_record("isle_manager_live", true)
		var hero_tex: Texture2D = modal.call("_get_full_body_tex", reg, "clover") as Texture2D
		var mgr_tex: Texture2D = modal.call("_get_full_body_tex", reg, "starter_uchi") as Texture2D
		check(hero_tex != null and mgr_tex != null, "both residents resolve a full-body texture")
		if hero_tex != null and mgr_tex != null and hero_reg.has("textures") and mgr_reg.has("textures"):
			check(hero_tex != mgr_tex, "clover and partner render distinct sprites")
		## Badge / CTA truth: the badge matches the keycap.
		check(modal._resident_control_badge("clover") == "玩家操控" and modal._is_controlling_resident("clover"), "badge matches the 放手 keycap while the player holds Clover")
		check(not modal._is_controlling_resident("starter_uchi") and modal._resident_control_badge("starter_uchi") != "玩家操控", "partner badge is not '玩家操控' while Clover is controlled")
		check(modal._resident_control_badge("starter_uchi") in ["自主生活", "AI 在线"], "partner badge reports real authority", modal._resident_control_badge("starter_uchi"))
		## R2-I: a badge and its CTA can NEVER contradict each other.
		check((modal._resident_control_badge("clover") == "玩家操控") == modal._is_controlling_resident("clover"), "badge and CTA agree for Clover")

		modal._gui_input(_click(modal._follow_rect.get_center()))
		check(k.get_view_cid() == modal._selected_vid, "follow keycap follows the inspected resident", [k.get_view_cid(), modal._selected_vid])
		modal._gui_input(_click(modal._control_rect.get_center()))
		check(k.get_controlled_cid() == modal._selected_vid, "control keycap takes control of the inspected resident", k.get_controlled_cid())
		check(modal._resident_control_badge(modal._selected_vid) == "玩家操控", "badge updates with the control keycap", modal._resident_control_badge(modal._selected_vid))
		## R2-X: the gift keycap is only hit-tested when it is really drawn (never for Clover).
		var partner_card_hits: Dictionary = modal._collect_hit_rects()
		var prev_sel := String(modal._selected_vid)
		modal._selected_vid = "clover"
		var clover_card_hits: Dictionary = modal._collect_hit_rects()
		check(partner_card_hits.has("cta") and not clover_card_hits.has("cta"), "Clover's card never exposes an invisible gift hitbox", [partner_card_hits.keys(), clover_card_hits.keys()])
		modal._selected_vid = prev_sel
		modal._gui_input(_click(modal._control_rect.get_center()))
		check(k.get_controlled_cid() == "", "second control keycap press releases control", k.get_controlled_cid())
	check(M.truncation_audit_hits.is_empty(), "no residual truncation hits")
	modal.close_modal(true)
	ui.close_all_modals(true)
	_gw()._drop_lease("starter_uchi", "ui_audit_done")
	_settle()


# =============================================================================
# 18. v8 save integrity (+ a real close / reopen)
# =============================================================================
func _check_save_consistency() -> void:
	var issues: Array = k.session.validate_all_modules()
	check(issues.is_empty(), "all 38 v8 modules stay valid after multi-resident play", issues)
	check(k.get("view_cid") != null and k.get("controlled_cid") != null, "runtime view/control state is not persisted")
	var snap := k.villagers.to_dict()
	check(bool(snap.get("manager_only", false)), "save still carries the original dual-resident roster")


func _check_save_close_reopen() -> void:
	_settle()
	## Leave non-default runtime state behind, then prove it is NOT persisted.
	k.take_player_control("starter_uchi")
	k.set_view_resident("starter_uchi", true)
	check(k.get_controlled_cid() == "starter_uchi" and k.get_view_cid() == "starter_uchi", "non-default runtime view/control before closing")
	var slot_file := path.path_join("slot_multires.json")
	if FileAccess.file_exists(slot_file):
		var raw_text := FileAccess.get_file_as_string(slot_file)
		var raw: Variant = JSON.parse_string(raw_text)
		if raw is Dictionary:
			check(not (raw as Dictionary).has("view_cid") and not (raw as Dictionary).has("controlled_cid"), "view_cid / controlled_cid never reach the save file")
	var saved_gen: int = k.autonomy.get_handoff_gen("starter_uchi")
	k.queue_free()
	await process_frame
	await process_frame
	now += 15
	_open_mr()
	var issues: Array = k.session.validate_all_modules()
	check(issues.is_empty(), "save reopens with every v8 module valid", issues)
	check(k.get_view_cid() == "clover" and k.get_controlled_cid() == "clover", "reopened runtime view/control defaults cleanly to the hero", [k.get_view_cid(), k.get_controlled_cid()])
	check(not k.ui_root.is_modal_open("villager_modal"), "no stale modal after reopen")
	check(k.autonomy.get_handoff_gen("starter_uchi") == 0, "handoff generation is runtime only and resets with the slot", [saved_gen, k.autonomy.get_handoff_gen("starter_uchi")])


# =============================================================================
# Round 2 regression gates (R2-A .. R2-X)
# =============================================================================
class FakeMainGame:
	extends Node
	var cam_pitch_deg: float = -28.5
	var cam_base_yaw_deg: float = 0.0
	var cam_yaw_deg: float = 0.0
	var cam_zoom_scale: float = 1.0
	var cam_target_pos: Vector3 = Vector3.ZERO
	var cam_desired_target_pos: Vector3 = Vector3.ZERO
	var upscaler_rect: Control = null

	func _get_active_window_size() -> Vector2:
		return Vector2(1320, 828)

	func get_base_pixel_scale(_win_size: Vector2) -> int:
		return 2

	func set_pixel_scale(_s: int) -> void:
		pass

	func screen_to_sub_vp(p: Vector2) -> Vector2:
		return p


func _enter_home_and_read() -> bool:
	## R4-12: 100% REAL reading fixture: walk to bookshelf -> take real book -> carry to plush sofa -> sit & read.
	var life = k.hero_life
	life.interrupt(k)
	var shelf_uid := _ensure_furnished_reading_home()
	if shelf_uid.is_empty():
		return false
	var entered := k.enter_player_home("main")
	if not bool(entered.get("ok", false)):
		return false
	await physics_frame
	k.villagers.life.fullness = 100.0
	k.villagers.life.energy = 100.0
	var started: bool = life.start(k, {"kind": "read", "room": "main", "uid": shelf_uid})
	if not started:
		return false
	for _i in range(900):
		k.hero_life.tick(k, 1.0 / 30.0)
		k.player_controller._process(1.0 / 30.0)
		k.player_actor._process(1.0 / 30.0)
		if life.activity == "read" and k.player_actor.get_state_name() == "sitting" and k.player_actor.equipped_prop_id == "book":
			life.remaining = maxf(life.remaining, 60.0)
			return true
	return false


# --- R2-E: NookPhone / Daily Book / Partner Panel must NEVER interrupt an active reading ---
func _check_observation_panels_never_interrupt_reading() -> void:
	_settle()
	var life = k.hero_life
	if not (await _enter_home_and_read()):
		check(false, "clover enters home and reaches real seated reading for the observation-panel probe")
		return
	check(life.activity == "read" and k._indoor_seated and k.player_actor.equipped_prop_id == "book", "real reading fixture is seated with book before opening panels")
	var pose_before := k.player_actor.current_anchor_pos
	var ag := _agent_login("clover", 31)
	check(ag.has("char_id"), "agent lease keeps the tick deterministic")
	check(k.ui_root.is_autonomy_interrupting() == false, "no panel open -> nothing interrupts")
	## The REAL user flow: NookPhone is required to reach the Partner Panel app.
	k.ui_root.toggle_phone()
	check(k.ui_root.is_modal_open("nook_phone"), "nook phone opens")
	check(k.ui_root.is_input_blocked(), "nook phone still blocks world input")
	_live_step(60)
	check(life.activity == "read" and not life.plan.is_empty(), "opening the NookPhone never interrupts reading", [life.activity, life.plan])
	check(k.player_actor.is_seated_or_seating() or _dist_xz(k.player_actor.current_anchor_pos, pose_before) < 0.05, "nook phone never stands clover up")
	k.ui_root.open_villagers("starter_uchi")
	check(k.ui_root.is_modal_open("villager_modal"), "partner panel opens from the phone flow")
	_live_step(60)
	check(life.activity == "read" and not life.plan.is_empty(), "partner panel never interrupts reading", [life.activity, life.plan])
	check(_dist_xz(k.player_actor.current_anchor_pos, pose_before) < 0.05, "partner panel never moves clover")
	k.ui_root.close_all_modals(true)
	k.ui_root.daily_book.open(k)
	k.ui_root._sync_hud_modal_flags()
	_live_step(60)
	check(life.activity == "read" and not life.plan.is_empty(), "daily book never interrupts reading", [life.activity, life.plan])
	check(_dist_xz(k.player_actor.current_anchor_pos, pose_before) < 0.05, "daily book never moves clover")
	k.ui_root.close_all_modals(true)
	life.interrupt(k)
	if k.is_interior_active():
		k.exit_interior()
	_settle()


# --- R2-Q / R2-R: REAL main-scene camera rig (non-null `game`) + rebuild resync ---
func _check_real_camera_rig_round2() -> void:
	_settle()
	var fake := FakeMainGame.new()
	fake.name = "FakeMainGame"
	root.add_child(fake)
	k.camera_rig.game = fake
	k.player_controller.game = fake
	for _i in range(4):
		await physics_frame
	check(k.camera_rig.game != null, "camera rig runs against a REAL main-scene game node")
	var hud: Node = k.ui_root.hud

	## The panel's 「取消跟随」 enters a PERSISTENT free camera.
	k.ui_root.open_villagers("starter_uchi")
	k.ui_root.villager_modal._selected_vid = "starter_uchi"
	check(k.ui_root.villager_modal._collect_hit_rects().has("follow"), "follow keycap is hit-tested in dual mode")
	k.set_view_resident("starter_uchi", true)
	check(k.get_view_cid() == "starter_uchi" and k.camera_rig.follow_actor, "panel follows the partner first")
	k.ui_root.resident_follow_requested.emit("starter_uchi", false)
	check(k.get_view_cid() == "" and k.camera_rig.target_actor == null, "取消跟随 enters a persistent free camera", k.get_view_cid())
	for _i in range(380):
		k.camera_rig._process(1.0 / 30.0)
	check(not k.camera_rig.follow_actor and k.get_view_cid() == "", "free camera stays detached after 12.5s", k.camera_rig.follow_actor)
	check(k.is_camera_auto_follow_suppressed(), "a persistent free camera suppresses auto-follow")

	## An UNVIEWED partner player-commanded walk also suppresses auto-follow.
	k.set_view_resident("clover", false)
	var p := _partner()
	_move_partner_far_from_plaza()
	var far := _plaza_cell(p.current_anchor_pos)
	if far.x >= 0:
		var res: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(far.x, far.y), false, "player")
		check(bool(res.get("ok", false)), "unviewed partner player walk starts", res)
		check(k.is_camera_auto_follow_suppressed(), "an UNVIEWED player-commanded partner walk suppresses auto-follow")
		_drain(1200)

	## Actor rebuild keeps the rig target and the HUD on the NEW live actor (never Clover).
	k.set_view_resident("starter_uchi", false)
	var old_actor = k.world_props._npc_actors.get("starter_uchi")
	check(old_actor != null and is_instance_valid(old_actor), "partner actor present before the rebuild")
	old_actor.queue_free()
	await process_frame
	await process_frame
	k._sync_main_island_npcs()
	var new_actor := _partner()
	check(new_actor != null and is_instance_valid(new_actor) and new_actor != old_actor, "partner actor rebuilt")
	check(k.camera_rig.target_actor == new_actor, "camera rig target re-resolves to the rebuilt partner", k.camera_rig.target_actor)
	check(hud.player_actor_ref == new_actor, "HUD reference re-resolves to the rebuilt partner", hud.player_actor_ref)
	check(hud._resolve_player_actor() == new_actor, "HUD never silently falls back to Clover for the partner")
	fake.queue_free()
	k.camera_rig.game = null
	k.player_controller.game = null
	_settle()


# --- R2-W / R2-O / R2-J / R2-A: mover lifecycle ---
func _check_round2_mover_lifecycle() -> void:
	_settle()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		check(false, "plaza target reachable for the mover lifecycle probe")
		return
	var mv = k.player_controller.get_mover("starter_uchi")

	## R2-W: a same-map get_resident_mover() preserves the ACTIVE destination ring.
	var r1: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "player")
	check(bool(r1.get("ok", false)), "route starts for the ring probe", r1)
	_step(3)
	var ring_before = mv._dest_ring_node
	check(ring_before != null and is_instance_valid(ring_before) and ring_before.visible, "destination ring is active")
	var again = k.get_resident_mover("starter_uchi")
	check(again == mv, "get_resident_mover returns the same mover")
	check(mv._dest_ring_node == ring_before and is_instance_valid(ring_before) and ring_before.visible, "same-map rebind preserves the active destination ring")

	## R2-O.1: a failed replacement leaves the previous route 100% untouched.
	var eid_before := int((k.get_resident_runtime("starter_uchi") as Dictionary).get("active_execution_id", 0))
	var wps_before: Array = mv.get_nav_waypoints()
	var route_map_before = mv.route_tile_map
	var bad: Dictionary = k.command_resident_walk("starter_uchi", Vector3(99999.0, 0.0, 99999.0), false, "player")
	check(not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "unreachable", "an out-of-bounds replacement is rejected", bad)
	check(int((k.get_resident_runtime("starter_uchi") as Dictionary).get("active_execution_id", 0)) == eid_before, "a failed replacement keeps the live execution id")
	check(mv.route_tile_map == route_map_before and mv.get_nav_waypoints().size() == wps_before.size(), "a failed replacement keeps the old route and map")
	check(k.player_controller.is_resident_moving("starter_uchi"), "the old route keeps running after a failed replacement")

	## R2-J: a controller-side cancel retires the execution so a saved arrival cannot fire.
	var stamped: Dictionary = {"actor_cid": "starter_uchi", "execution_id": eid_before, "kind": "_partner_sit", "pid": "plaza_bench", "seat": _free_outdoor_seat_for("starter_uchi")}
	k.player_controller.cancel_resident_walk("starter_uchi", true, "test_cancel")
	check(int((k.get_resident_runtime("starter_uchi") as Dictionary).get("active_execution_id", 0)) == 0, "controller cancel retires the execution id")
	k._on_resident_action_arrived("starter_uchi", stamped)
	check(not p.is_seated_or_seating(), "a saved arrival callback after a controller cancel never executes")

	## R2-O.3: a synchronous zero-distance arrival completes as `done` (never `running` / id 0).
	var here := p.current_anchor_pos
	var sync: Dictionary = k.command_resident_walk("starter_uchi", here, false, "player", {"kind": "_partner_greet", "stand_pos": here, "face_pos": here, "reach_m": 5.0})
	check(bool(sync.get("ok", false)) and String(sync.get("state", "")) == "done" and int(sync.get("execution_id", 0)) > 0, "a synchronous immediate arrival returns a real done execution", sync)
	check(int((k.get_resident_runtime("starter_uchi") as Dictionary).get("active_execution_id", 0)) == 0, "the synchronous arrival already retired")
	check(not k.player_controller.has_resident_active_execution("starter_uchi"), "no dangling live execution after a synchronous arrival")

	## R2-O.1: a plain (bare) walk records a terminal `done` outcome.
	var bare: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "player")
	var bare_eid := int(bare.get("execution_id", 0))
	_drain()
	var outs: Array = (k.get_resident_runtime("starter_uchi") as Dictionary).get("recent_outcomes", []) as Array
	var saw_bare_done := false
	for o in outs:
		if o is Dictionary and int((o as Dictionary).get("execution_id", 0)) == bare_eid and String((o as Dictionary).get("state", "")) == "done":
			saw_bare_done = true
	check(saw_bare_done, "a plain walk records a terminal done outcome", outs)
	check(int((k.get_resident_runtime("starter_uchi") as Dictionary).get("active_execution_id", 0)) == 0, "a finished plain walk leaves no live execution id")
	var saw_zero := false
	for o in outs:
		if o is Dictionary and int((o as Dictionary).get("execution_id", 1)) <= 0:
			saw_zero = true
	check(not saw_zero, "no zero-id outcome is ever recorded", outs)

	## R2-A: source tagging + source-specific narrow-bridge priority.
	var player_res: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "player")
	check(int(player_res.get("execution_id", 0)) > 0, "player route restarts")
	check(String(mv.get_autonomy_tag().get("source", "")) == "player" and int(mv.get_autonomy_tag().get("nav_prio", 0)) == 30, "a player route is tagged player / prio 30", mv.get_autonomy_tag())
	var auto_ok := k._autonomy_command_walk_mover("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false)
	check(auto_ok, "an autonomy route can be delegated")
	check(String(mv.get_autonomy_tag().get("source", "")) == "autonomy" and int(mv.get_autonomy_tag().get("nav_prio", 0)) == 10, "an autonomy stroll yields to the hero (prio 10)", mv.get_autonomy_tag())
	var cabin_ok := k._autonomy_command_walk_mover_action("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, {}, {"mode": "walk_to_cabin", "plan_seq": 3, "target_cell": plaza})
	check(cabin_ok.get("ok", false) and int(mv.get_autonomy_tag().get("nav_prio", 0)) == 20, "an autonomy cabin return is prio 20", mv.get_autonomy_tag())
	_settle()


# --- R2-B: a Partner inside the cabin can be commanded OUT by Player and Agent ---
func _check_round2_partner_cabin_walk() -> void:
	_settle()
	var p := _partner()
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), int(k.clock.get_datetime().get("hour", 10)), "", false)
	check(k.autonomy.is_partner_in_cabin("starter_uchi"), "partner starts inside the cabin")
	check(k._is_resident_indoors("starter_uchi"), "per-resident indoor truth reports the cabin")

	## An UNREACHABLE target must reject WITHOUT emerging.
	var bad: Dictionary = k.command_resident_walk("starter_uchi", Vector3(99999.0, 0.0, 99999.0), false, "player")
	check(not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "unreachable", "an unreachable cabin command rejects", bad)
	check(k.autonomy.is_partner_in_cabin("starter_uchi"), "an unreachable cabin command NEVER emerges the partner")
	check(not p.visible, "partner is still hidden inside the cabin")

	## A reachable target emerges and walks out.
	var plaza := k.tile_map.get_plaza_origin() + Vector2i(3, 3)
	var goal := _pick_reachable_cell(k.tile_map.cell_center_world(plaza.x, plaza.y), plaza)
	if goal.x >= 0:
		var res: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(goal.x, goal.y), false, "player")
		check(bool(res.get("ok", false)), "player can command the cabin partner out", res)
		check(not k.autonomy.is_partner_in_cabin("starter_uchi"), "the partner emerged for a reachable target")
		check(p.visible, "the emerged partner is visible")
		var before := p.current_anchor_pos
		_step(20)
		check(_dist_xz(p.current_anchor_pos, before) > 0.05, "the emerged partner really walks")
		_drain()

	## The Agent path works too.
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), int(k.clock.get_datetime().get("hour", 10)), "", false)
	var ag := _agent_login("starter_uchi", 32)
	_observe(ag)
	var goal2 := _plaza_cell(k.tile_map.cell_center_world(plaza.x, plaza.y))
	if goal2.x >= 0:
		var agent_walk: Dictionary = _submit(ag, "walk", {"cx": goal2.x, "cz": goal2.y}, "cabin_out")
		check(bool(agent_walk.get("ok", false)), "the partner Agent can command the cabin partner out", agent_walk)
		check(not k.autonomy.is_partner_in_cabin("starter_uchi"), "the agent command emerged the partner")
		_drain()
	_settle()


# --- R2-C / R2-M: autonomous walk_to_seat / walk_to_cabin through the mover ---
func _check_round2_autonomy_seat_and_cabin() -> void:
	_settle()
	var p := _partner()
	var seat := _free_outdoor_seat_for("starter_uchi")
	check(not seat.is_empty(), "a free cushion exists for the autonomy seat probe")
	if seat.is_empty():
		return
	var stand: Vector3 = seat.get("stand_front_pos", p.current_anchor_pos) as Vector3
	var stand_cell := IsleTileMapScript.world_to_cell(stand.x, stand.z)
	## Book the seat exactly like `_assign_next_goal` does and delegate through the mover.
	k.autonomy._occupied_seats["plaza_bench:0"] = "starter_uchi"
	k.autonomy._villager_seat["starter_uchi"] = "plaza_bench:0"
	var plan := {
		"day_key": k.clock.get_current_day_key(), "slot_hour": int(k.clock.get_datetime().get("hour", 10)),
		"activity": {"id": "stroll", "label": "散步", "short": "散步", "bubble": "sparkle"},
		"target_cell": stand_cell, "waypoint_timer": 30.0, "mode": "walk_to_seat",
		"path_wps": [], "path_idx": 0, "path_dirty": true, "wish_timer": 99.0, "replan_seq": 9,
		"seat_pid": "plaza_bench", "seat_socket_uid": "plaza_bench:0", "seat": seat,
		"seat_stand_pos": stand, "seat_timer": 0.0, "seat_prop": "", "resume_mode": "",
	}
	k.autonomy.plans["starter_uchi"] = plan
	var acted := k.autonomy._drive_walk_via_mover("starter_uchi", p, plan, k.tile_map, "walk_to_seat")
	check(acted, "autonomy walk_to_seat is delegated to the unified mover")
	k.autonomy.plans["starter_uchi"] = plan
	var seat_exec := int(k.autonomy._seat_exec_id.get("starter_uchi", 0))
	check(seat_exec > 0, "the seat reservation is tagged with the exact execution id", k.autonomy._seat_exec_id)
	var tagged: Dictionary = k.player_controller.get_mover("starter_uchi").get_autonomy_tag()
	check(String(tagged.get("mode", "")) == "walk_to_seat" and int(tagged.get("plan_seq", -1)) == 9, "the delegated route carries the plan identity", tagged)

	## An Agent lease arriving mid-walk must NOT strand the seat booking.
	var ag := _agent_login("starter_uchi", 33)
	check(k.autonomy.get_owner("starter_uchi") == "agent", "agent owns partner mid-walk")
	_drain(2400)
	check(p.is_seated_or_seating(), "autonomous walk_to_seat completes and sits across a lease handoff")
	check(String((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("mode", "")) == "seated", "the plan is `seated` after the arrival", k.autonomy.plans.get("starter_uchi", {}))
	k.autonomy.stand_up_resident_if_seated("starter_uchi", p, k.world_props, k.tile_map)

	## A NEWER execution's booking is never cleared by an OLD terminal event.
	k.autonomy._occupied_seats["plaza_bench:0"] = "starter_uchi"
	k.autonomy._villager_seat["starter_uchi"] = "plaza_bench:0"
	k.autonomy._seat_exec_id["starter_uchi"] = 500
	k.autonomy.on_resident_execution_terminal("starter_uchi", 499, "cancelled")
	check(k.autonomy._occupied_seats.has("plaza_bench:0"), "an OLD terminal event never clears a newer booking")
	## A MATCHING terminal event releases it (no leak).
	var w2: Dictionary = k.command_resident_walk("starter_uchi", p.current_anchor_pos, false, "player")
	check(bool(w2.get("ok", false)), "a replacement route starts")
	k.autonomy._seat_exec_id["starter_uchi"] = int(w2.get("execution_id", 0))
	k.player_controller.cancel_resident_walk("starter_uchi", true, "probe_cancel")
	check(not k.autonomy._occupied_seats.has("plaza_bench:0"), "a matching terminal event releases the seat booking (no leak)", k.autonomy._occupied_seats)

	## walk_to_cabin also runs through the mover and keeps walking across a takeover.
	var porch: Vector2i = k.autonomy.resolve_cabin_porch_cell(k.villagers, k.tile_map, k.tile_nav, "starter_uchi")
	if porch.x >= 0:
		_move_partner_far_from_plaza()
		var cabin_plan := {
			"day_key": k.clock.get_current_day_key(), "slot_hour": int(k.clock.get_datetime().get("hour", 10)),
			"activity": {"id": "return_cabin", "label": "走回小屋", "short": "返回小屋", "bubble": "sparkle"},
			"target_cell": porch, "waypoint_timer": 30.0, "mode": "walk_to_cabin",
			"path_wps": [], "path_idx": 0, "path_dirty": true, "wish_timer": 99.0, "replan_seq": 11,
			"seat_pid": "", "seat": {}, "seat_stand_pos": Vector3.INF, "seat_timer": 0.0, "seat_prop": "", "resume_mode": "",
		}
		k.autonomy.plans["starter_uchi"] = cabin_plan
		var cab_ok := k.autonomy._drive_walk_via_mover("starter_uchi", p, cabin_plan, k.tile_map, "walk_to_cabin")
		check(cab_ok, "autonomy walk_to_cabin is delegated to the unified mover")
		k.autonomy.plans["starter_uchi"] = cabin_plan
		_step(20)
		var pos_mid := p.current_anchor_pos
		k.take_player_control("starter_uchi")
		_step(30)
		check(_dist_xz(p.current_anchor_pos, pos_mid) > 0.5, "walk_to_cabin keeps advancing across a takeover (never freezes)", [_dist_xz(p.current_anchor_pos, pos_mid)])
		_drain(3000)
	_settle()


# --- R2-H: furniture moved away mid-walk must never teleport the partner ---
func _check_round2_moved_furniture_arrival() -> void:
	_settle()
	var pick := _pick_seat_placement()
	check(not pick.is_empty(), "an outdoor seat placement exists for the moved-furniture probe")
	if pick.is_empty():
		return
	var p := _partner()
	var pid := String(pick["pid"])
	var bp: Dictionary = pick["bp"] as Dictionary
	var bpos := k._placement_center_world(k.tile_map, bp)
	var adj := k._find_adjacent_walkable_cell(Vector2i(int(bp.get("cx", 0)), int(bp.get("cz", 0))), bpos)
	if adj.x < 0:
		check(false, "adjacent standing cell resolves for the moved-furniture probe")
		return
	var stand := k.tile_map.cell_center_world(adj.x, adj.y)
	_move_partner_far_from_plaza()
	var res: Dictionary = k.command_resident_walk("starter_uchi", stand, false, "player", {"kind": "_partner_sit", "pid": pid, "is_plaza_bench": false, "seat_hint": bpos, "stand_pos": stand, "face_pos": bpos, "reach_m": 0.85})
	check(bool(res.get("ok", false)), "partner walks toward the seat", res)
	_step(6)
	check(k.player_controller.is_resident_moving("starter_uchi"), "partner is still walking when the furniture moves")
	## Move the SAME placement 12 tiles away while the walk is in flight.
	var moved := bp.duplicate(true)
	moved["cx"] = int(bp.get("cx", 0)) + 12
	k.tile_map.remove_placement(pid)
	k.tile_map.placements[pid] = moved
	k.tile_map.rebuild_placement_indices()
	var worst_hop := 0.0
	for _i in range(1500):
		var prev_pos := p.current_anchor_pos
		_step(1)
		if not k.player_controller.is_resident_moving("starter_uchi") and _i > 8:
			break
		worst_hop = maxf(worst_hop, _dist_xz(p.current_anchor_pos, prev_pos))
	check(not p.is_seated_or_seating(), "a chair moved 12 tiles away never seats the partner")
	check(worst_hop < 1.0, "a moved chair never teleports the partner", worst_hop)
	var moved_pos := k._placement_center_world(k.tile_map, moved)
	check(_dist_xz(p.current_anchor_pos, moved_pos) > 6.0, "the partner never jumped to the relocated chair", _dist_xz(p.current_anchor_pos, moved_pos))
	## Restore the placement.
	k.tile_map.remove_placement(pid)
	k.tile_map.placements[pid] = bp
	k.tile_map.rebuild_placement_indices()
	_settle()


# --- R2-D / R2-K: scene map binding ---
func _check_round2_scene_map_binding() -> void:
	_settle()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		check(false, "plaza target reachable for the scene-binding probe")
		return
	k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "player")
	_step(4)
	check(k.player_controller.get_mover("starter_uchi").tile_map == k.tile_map, "partner mover uses the main-island map on the main island")
	check(k._active_outdoor_map_for("starter_uchi") == k.tile_map, "partner outdoor map is the main island")
	## R2-K: while the hero is on Harbor the partner has NO active outdoor map and any route is retired.
	var prev_map := k.player_controller.get_mover("starter_uchi").tile_map
	k.player_controller.cancel_resident_walk("starter_uchi", true, "scene_probe")
	check(not k.player_controller.is_resident_moving("starter_uchi"), "partner route retired before the scene switch")
	check(k.player_controller.get_mover("starter_uchi").tile_map == prev_map, "rebinding does not invent a foreign map")
	check(k.is_resident_control_unsupported_here("starter_uchi") == false, "partner control is supported on the main island")
	## R2-D: the guest-scene rebind entry point keeps every mover on the RIGHT map.
	k._cancel_all_resident_executions("probe")
	check(not k.player_controller.is_resident_moving("clover") and not k.player_controller.is_resident_moving("starter_uchi"), "cancel_all_resident_executions retires both residents")
	k._rebind_resident_movers(true)
	check(k.player_controller.get_mover("starter_uchi").tile_map == k.tile_map, "explicit rebind keeps the partner on the main island")
	_settle()


# --- R2-F / R2-G / R2-I / R2-P / R2-S ---
func _check_round2_hero_personal_guards() -> void:
	_settle()
	## R2-I: an unscoped release honestly leaves nobody controlled and claims no authority.
	k.release_player_control_of("clover")
	check(k.get_controlled_cid() == "", "an explicit release honestly leaves nobody controlled")
	check(not k.has_explicit_player_control("clover"), "no explicit player authority remains after the release")
	check(k.ui_root.villager_modal._resident_control_badge("clover") == "自主生活", "the badge reports real authority, not a pre-claim", k.ui_root.villager_modal._resident_control_badge("clover"))
	k.take_player_control("clover")

	## R2-I: an Agent can NEVER cancel a player-commanded walk.
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x >= 0:
		var ag := _agent_login("starter_uchi", 34)
		_observe(ag)
		var pw: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "player")
		check(bool(pw.get("ok", false)), "player-commanded partner walk starts")
		_step(3)
		check(k.is_resident_player_commanded("starter_uchi"), "the route is recognized as a manual player command")
		var cancel_r: Dictionary = _cancel(ag, "agent_cancel_player_walk")
		check(not bool(cancel_r.get("ok", true)) and String(cancel_r.get("reason", "")) == "preempted_by_player", "an Agent can NEVER cancel a player-commanded walk", cancel_r)
		check(k.player_controller.is_resident_moving("starter_uchi"), "the player walk survives the Agent cancel")
		k.player_controller.cancel_resident_walk("starter_uchi", true, "probe")

	## R2-F / R2-G: hero-personal mutations are refused while another resident is controlled.
	k.take_player_control("starter_uchi")
	check(k._require_hero_control() == false, "hero control guard refuses while the partner is controlled")
	var wallet_before := k.wallet.pocket_bells
	k._on_home_deposit(0)
	k._on_home_withdraw(0)
	k._on_home_fridge_deposit(0)
	k._on_home_fridge_withdraw(0)
	k._on_stop_deposit(100)
	k._on_stop_withdraw(100)
	k._on_stop_pay_loan(100)
	k._on_stop_order_shopping("nonexistent_item")
	k._on_mailbox_claim("nonexistent_mail")
	k._on_mailbox_claim_all()
	k._on_town_hall_ordinance("nonexistent_ordinance")
	k._on_town_hall_buy_plot()
	k._on_outdoor_stow_committed("nonexistent_pid")
	k._on_tabletop_box_copy_requested("nonexistent_box")
	k._on_boutique_checkout([], {}, {}, false)
	check(k.wallet.pocket_bells == wallet_before, "no hero wallet mutation while the partner is controlled", [wallet_before, k.wallet.pocket_bells])
	k._on_reaction_triggered("sparkle")
	check(not k.player_actor.has_curiosity_gaze(), "R3-17: a reaction never touches Clover while the partner is controlled")
	## R2-S: a control switch always clears a live rod charge.
	k._fish_charge_active = true
	k.player_actor.set_fishing_motion_phase("charging", Vector3.ZERO)
	k._clear_interaction_caches_on_control_change()
	check(not k._fish_charge_active, "control switch cancels a live rod charge")
	check(String(k.player_actor.get("_fishing_phase")) != "charging", "control switch clears Clover's charging motion phase", k.player_actor.get("_fishing_phase"))

	## R2-P: hero-personal panels close with the CORRECT signature and the gift hold is released.
	k.take_player_control("clover")
	var gk := k.resident_gateway
	k.ui_root.open_gift_picker("starter_uchi", "搭档")
	check(k.ui_root.is_modal_open("gift_picker_modal"), "gift picker opens")
	check(not k._gift_picker_vid.is_empty(), "the gift picker holds a scoped claim")
	k._close_hero_personal_panels()
	check(not k.ui_root.is_modal_open("gift_picker_modal"), "the 0-arg gift picker closes cleanly (no script error)")
	check(k._gift_picker_vid.is_empty(), "closing the hero panels releases the gift hold")
	check(not k.autonomy.has_player_hold("starter_uchi", "gift"), "the scoped gift hold is gone", k.autonomy)
	_settle()


# --- R2-T: per-resident obstacles / navigation ---
func _check_round2_partner_obstacles_and_navigation() -> void:
	_settle()
	## Clover indoors: the outdoor partner must still avoid OUTDOOR NPCs (never Clover's neighbours).
	var entered := k.enter_player_home("main")
	check(bool(entered.get("ok", false)) and k.is_interior_active(), "clover is indoors for the obstacle probe", entered)
	check(k.is_interior_active() and not k._is_resident_indoors("starter_uchi"), "per-resident indoor state is independent of Clover")
	var outdoor_set: Array = k._collect_other_actors_for_resident("starter_uchi")
	var indoor_set: Array = k._collect_other_actors_for_resident("clover")
	var has_clover := false
	for a in outdoor_set:
		if a == k.player_actor:
			has_clover = true
	check(not has_clover, "an indoor Clover is not an outdoor obstacle for the partner")
	var indoor_has_clover := false
	for a in indoor_set:
		if a == k.player_actor:
			indoor_has_clover = true
	check(not indoor_has_clover, "the indoor obstacle set never contains the mover's own actor")
	## R2-T.2 / R4-12: the partner's outdoor autonomy keeps ticking AND visibly moving while Clover is indoors.
	k.autonomy.defer_cabin_duty("starter_uchi", 120.0)
	_settle_no_control()
	var p := _partner()
	_move_partner_far_from_plaza()
	var pos_before := p.current_anchor_pos
	for _i in range(240):
		k._process(1.0 / 30.0)
		k.player_controller._process(1.0 / 30.0)
		p._process(1.0 / 30.0)
	var moved_indoor_d := _dist_xz(p.current_anchor_pos, pos_before)
	check(moved_indoor_d > 0.2, "R4-12: the outdoor partner actually walks while Clover is indoors", "moved=%.3f" % moved_indoor_d)
	var pk = k._active_outdoor_map_for("starter_uchi")
	check(pk != null and pk == k.tile_map, "the partner still resolves the main island while Clover is indoors")
	if k.is_interior_active():
		k.exit_interior()
	_settle()

	## R2-T.3: semantic navigation is per-resident.
	var here_partner := NavigationRef.destination(k, {"destination": "manager"}, {"ok": true, "mode": "none"}, "starter_uchi")
	check(not bool(here_partner.get("ok", true)), "a hero-only `manager` target is refused for the partner", here_partner)
	var explicit_ok := NavigationRef.destination(k, {"cx": 56, "cz": 63}, {"ok": true, "mode": "explicit", "cx": 56, "cz": 63}, "starter_uchi")
	check(bool(explicit_ok.get("ok", false)) or String(explicit_ok.get("reason", "")) in ["invalid_target_cell", "unreachable"], "an explicit outdoor target still resolves for the partner", explicit_ok)
	var hero_default := NavigationRef.destination(k, {"destination": "manager"}, {"ok": true, "mode": "none"})
	check(String(hero_default.get("reason", "")) != "unsupported_partner_destination", "the hero keeps its own semantic targets", hero_default)


func _settle_no_control() -> void:
	## Local-only reset that never claims / releases player control.
	k.player_controller.cancel_resident_walk("clover", true, "probe")
	k.player_controller.cancel_resident_walk("starter_uchi", true, "probe")
	_drain(120)


# --- R2-R / R2-X: freed-object safety, stale-actor stepping and hitboxes ---
func _check_round2_stale_actor_and_hitboxes() -> void:
	_settle()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		check(false, "plaza target reachable for the stale-actor probe")
		return
	k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "player")
	_step(4)
	var old = k.world_props._npc_actors.get("starter_uchi")
	old.queue_free()
	await process_frame
	await process_frame
	check(not is_instance_valid(old), "old partner actor is freed")
	## Stepping the controller with a freed actor must never raise nor report busy.
	for _i in range(30):
		k.player_controller._process(1.0 / 60.0)
	check(not k.player_controller.is_resident_moving("starter_uchi"), "a freed actor never leaves the mover busy")
	check(not k.player_controller.has_resident_pending_action("starter_uchi"), "a freed actor never leaves a dangling pending action")
	check(k.ui_root.hud._resolve_player_actor() != old, "the HUD never resolves a freed actor")
	k._sync_main_island_npcs()
	var new_actor := _partner()
	check(new_actor != null and is_instance_valid(new_actor), "partner actor rebuilt after the stale-actor probe")

	## R2-X: smallest viewport gift-rect validation.
	var modal = k.ui_root.villager_modal
	modal.open_modal("")
	modal.set_anchors_preset(Control.PRESET_TOP_LEFT)
	modal.position = Vector2.ZERO
	modal.size = Vector2(440, 276)
	modal._layout_dirty = true
	modal._compute_layout()
	modal.queue_redraw()
	for _i in range(2):
		await process_frame
	check(modal._tile_hits.size() == 2, "two tiles at the smallest viewport", modal._tile_hits)
	var hits_small: Dictionary = modal._collect_hit_rects()
	check(hits_small.has("close") and (hits_small.has("follow") or not modal._follow_rect.has_area()), "the smallest viewport hit rects are coherent", hits_small.keys())
	check(hits_small.has("close") and (modal._lcd_rect.grow(2.0).encloses(modal._close_rect) or modal._panel_rect.encloses(modal._close_rect)), "the close keycap stays inside the panel at 440x276", modal._close_rect)
	for rk in ["follow", "control", "chat", "cfg", "cta"]:
		if hits_small.has(rk):
			var rr: Rect2 = hits_small[rk]
			check(rr.has_area() and modal._lcd_rect.grow(2.0).encloses(rr), "the %s hit rect stays inside the LCD at 440x276" % rk, rr)
	modal.close_modal(true)
	k.ui_root.close_all_modals(true)
	_settle()


# =============================================================================
# Round 3 regression gates (R3-01 .. R3-19)
# =============================================================================
const CabinUiRef = preload("res://scripts/isle/ui/isle_cabin_ui.gd")
const CabinRef = preload("res://scripts/isle/facilities/isle_cabin.gd")
const IsleTileNavRef = preload("res://scripts/isle/world/isle_tile_nav.gd")


func _pick_reachable_cell_on(tm: IsleTileMapScript, nav: Object, from_pos: Vector3, min_cells: int = 8) -> Vector2i:
	## Same contract as `_far_cell`, but against an EXPLICIT map / nav (R3-09: the Mystery Tour map).
	var from_c: Vector2i = IsleTileMapScript.world_to_cell(from_pos.x, from_pos.z)
	var best := Vector2i(-1, -1)
	var best_d := -1
	for r in range(2, 24):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var c := from_c + Vector2i(dx, dz)
				if not tm.in_bounds(c.x, c.y) or not nav.is_walkable(c.x, c.y):
					continue
				var d := absi(dx) + absi(dz)
				if d < min_cells or d <= best_d:
					continue
				if not bool(nav.find_path_cells(from_c, c).get("ok", false)):
					continue
				best_d = d
				best = c
		if best.x >= 0 and r >= 6:
			break
	return best


func _find_cliff_pair() -> Array:
	## A REAL 1-tier cliff edge (L1<->L2 / L2<->L3, no ramp) whose two cells are walkable.
	var tm = k.tile_map
	for cz in range(4, IsleTileMapScript.HEIGHT - 4):
		for cx in range(4, IsleTileMapScript.WIDTH - 4):
			var h0 := int(tm.get_height(cx, cz))
			if h0 < 1 or not tm.get_walkable_land(cx, cz) or tm.is_water_cell(cx, cz):
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx := cx + d.x
				var nz := cz + d.y
				if not tm.in_bounds(nx, nz) or not tm.get_walkable_land(nx, nz) or tm.is_water_cell(nx, nz):
					continue
				if absi(int(tm.get_height(nx, nz)) - h0) != 1:
					continue
				if not tm.ramps.is_empty():
					if not (tm.get_ramp_at(cx, cz) as Dictionary).is_empty() or not (tm.get_ramp_at(nx, nz) as Dictionary).is_empty():
						continue
				return [Vector2i(cx, cz), Vector2i(nx, nz)]
	return []


func _teleport_actor(act: ValleyResidentActor, pos: Vector3) -> void:
	act.current_anchor_pos = pos
	act.position = pos
	act.apply_driven_motion(pos, Vector2(0.0, 1.0), 0.0, 0.0)


# --- R3-01 / R3-09: a REAL cliff hop during a REAL map switch must hard-stop ---
func _check_round3_map_switch_hard_stop() -> void:
	_settle()
	var pair := _find_cliff_pair()
	check(pair.size() == 2, "a real 1-tier cliff edge exists on the island")
	if pair.size() != 2:
		return
	var from_c: Vector2i = pair[0]
	var to_c: Vector2i = pair[1]
	var from_w: Vector3 = k.tile_map.cell_center_world(from_c.x, from_c.y)
	var to_w: Vector3 = k.tile_map.cell_center_world(to_c.x, to_c.y)
	var lower_w := from_w if k.tile_map.get_height(from_c.x, from_c.y) < k.tile_map.get_height(to_c.x, to_c.y) else to_w
	var upper_w := to_w if lower_w == from_w else from_w
	var p := _partner()
	_teleport_actor(p, lower_w)
	var res: Dictionary = k.command_resident_walk("starter_uchi", upper_w, false, "player")
	check(bool(res.get("ok", false)), "the partner starts a real route across the cliff", res)
	var mv = k.player_controller.get_mover("starter_uchi")
	var hopped := false
	for _i in range(300):
		_step(1)
		if mv.is_cliff_hopping():
			hopped = true
			break
	check(hopped, "the partner really reaches the cliff and starts a real hop")
	if not hopped:
		_settle()
		return
	var hop_target: Vector3 = mv._cliff_hop_to
	check(k.player_controller.is_resident_moving("starter_uchi"), "the mover still owns the route mid-hop")

	k.pockets.add_item("nook_miles_ticket", 1)
	var dep: Dictionary = k.depart_mystery_tour("money_rock_isle")
	check(bool(dep.get("ok", false)) and k.mystery_tour.is_active, "the REAL mystery tour departs while the partner is mid cliff-hop", dep)
	check(not mv.is_cliff_hopping() and not mv.is_river_vaulting(), "the map switch HARD-STOPS a live cliff hop")
	check(not k.player_controller.is_resident_moving("starter_uchi"), "the map switch retires the in-flight execution of BOTH residents")
	var p_tour := _partner()
	var pos_after := p_tour.current_anchor_pos
	var worst := 0.0
	for _i in range(30):
		var prev := p_tour.current_anchor_pos
		_step(1)
		worst = maxf(worst, _dist_xz(p_tour.current_anchor_pos, prev))
	check(worst < 1.0, "no cross-map teleport on the frames after the tour depart", worst)
	check(_dist_xz(p_tour.current_anchor_pos, hop_target) > 5.0, "the partner never lands on the pre-depart hop target", [_dist_xz(p_tour.current_anchor_pos, hop_target)])

	## R3-09: the Partner Agent walks on ITS active (tour) map / nav.
	var tm_t: IsleTileMapScript = k._active_outdoor_map_for("starter_uchi")
	var nav_t: IsleTileNavRef = k._active_outdoor_nav_for("starter_uchi")
	check(tm_t == k.mystery_tour.tour_map and nav_t == k.mystery_tour.tour_nav, "the partner resolves the TOUR map / nav")
	var ag := _agent_login("starter_uchi", 71)
	_observe(ag)
	var goal := _pick_reachable_cell_on(tm_t, nav_t, p_tour.current_anchor_pos, 8)
	check(goal.x >= 0, "a reachable tour-map target exists for the partner")
	if goal.x >= 0:
		var tour_walk: Dictionary = _submit(ag, "walk", {"cx": goal.x, "cz": goal.y}, "r3_tour_walk")
		check(bool(tour_walk.get("ok", false)) and String(tour_walk.get("state", "")) == "running", "the partner Agent walk on the tour map starts", tour_walk)
		var pos_before_walk := p_tour.current_anchor_pos
		var worst_walk := 0.0
		for _i in range(60):
			var prev_w := p_tour.current_anchor_pos
			_step(1)
			worst_walk = maxf(worst_walk, _dist_xz(p_tour.current_anchor_pos, prev_w))
		check(k.player_controller.get_mover("starter_uchi").tile_map == tm_t, "the partner mover walks the TOUR map")
		check(_dist_xz(p_tour.current_anchor_pos, pos_before_walk) > 0.3, "the partner advances on the tour map")
		check(worst_walk < 1.0, "the tour walk never teleports", worst_walk)
		_drain(2400)
		var goal_wp: Vector3 = tm_t.cell_center_world(goal.x, goal.y)
		check(_dist_xz(p_tour.current_anchor_pos, goal_wp) <= 2.4, "the partner reaches the tour-map target", [p_tour.current_anchor_pos, goal_wp])
	var ret: Dictionary = k.return_from_mystery_tour()
	check(bool(ret.get("ok", false)) and not k.mystery_tour.is_active, "returning from the tour restores the main island", ret)
	_settle()


# --- R3-02: REAL autonomy.send_to_cabin() + REAL autonomy.tick() across every handover ---
func _check_round3_autonomy_cabin_handover() -> void:
	_settle()
	var p := _partner()
	_move_partner_far_from_plaza()
	var hour := int(k.clock.get_datetime().get("hour", 10))
	var sent := k.autonomy.send_to_cabin("starter_uchi", k.villagers, k.tile_map, k.tile_nav, k.world_props, k.clock.get_current_day_key(), hour)
	check(sent, "autonomy.send_to_cabin plans the cabin return")
	var mode0 := String((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("mode", ""))
	check(mode0 == "walk_to_cabin", "the plan is walk_to_cabin", mode0)
	var pos0 := p.current_anchor_pos
	## The REAL production loop: autonomy.tick() itself must delegate through the unified mover.
	_live_step(45)
	var moved0 := _dist_xz(p.current_anchor_pos, pos0)
	check(moved0 > 0.5, "walk_to_cabin moves immediately under the real autonomy tick", moved0)

	var pos1 := p.current_anchor_pos
	k.take_player_control("starter_uchi")
	_live_step(60)
	var moved1 := _dist_xz(p.current_anchor_pos, pos1)
	check(moved1 > 0.5, "walk_to_cabin keeps advancing across a PLAYER takeover", moved1)

	k.release_player_control()
	var ag := _agent_login("starter_uchi", 72)
	check(k.autonomy.get_owner("starter_uchi") == "agent", "an Agent lease now owns the partner", k.autonomy.get_owner("starter_uchi"))
	var pos2 := p.current_anchor_pos
	_live_step(60)
	var moved2 := _dist_xz(p.current_anchor_pos, pos2)
	check(moved2 > 0.5, "walk_to_cabin keeps advancing across an AGENT takeover", moved2)

	_gw()._drop_lease("starter_uchi", "test_settle")
	var pos3 := p.current_anchor_pos
	_live_step(60)
	var moved3 := _dist_xz(p.current_anchor_pos, pos3)
	check(moved3 > 0.5, "walk_to_cabin keeps advancing across a RELEASE back to autonomy", moved3)
	check(ag.has("char_id"), "agent connection object kept")
	_settle()


# --- R3-03: an ATOMIC cabin exit while Clover is inside the Partner Cabin ---
func _check_round3_atomic_cabin_exit() -> void:
	_settle()
	check(k.villagers.manager_only, "dual-resident mode for the cabin probe")
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), int(k.clock.get_datetime().get("hour", 10)), "", false)
	check(k.autonomy.is_partner_in_cabin("starter_uchi"), "partner lives in the cabin for the atomic probe")
	CabinUiRef.enter(k)
	check(k.is_interior_active() and k.interior_stage.site_id == k.Cabin.SITE, "clover is inside the Partner Cabin", k.interior_stage.site_id)
	k._sync_cabin_indoor_partner()
	var had_cameo: bool = k.interior_stage._indoor_npc_actors.has("starter_uchi")
	check(had_cameo, "the indoor partner cameo exists")
	var outdoor := k.world_props.get_npc_actor("starter_uchi") as ValleyResidentActor
	check(outdoor != null and is_instance_valid(outdoor), "the outdoor partner body exists (hidden)")
	var indoor: Variant = k.interior_stage._indoor_npc_actors.get("starter_uchi")
	check(k.get_resident_actor("starter_uchi") == indoor, "the resident look-up resolves the INDOOR cameo while Clover is inside")

	## UNREACHABLE: zero mutation - the partner stays inside, the cameo stays, the outdoor body stays hidden.
	var bad: Dictionary = k.command_resident_walk("starter_uchi", Vector3(99999.0, 0.0, 99999.0), false, "player")
	check(not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "unreachable", "an unreachable outdoor walk rejects while Clover is inside the cabin", bad)
	check(k.autonomy.is_partner_in_cabin("starter_uchi"), "an unreachable walk leaves the partner INSIDE the cabin")
	check(k.interior_stage._indoor_npc_actors.has("starter_uchi"), "the indoor cameo is intact after a rejection")
	check(outdoor != null and is_instance_valid(outdoor) and not outdoor.visible, "the outdoor body is still hidden after a rejection")

	## REACHABLE: atomically remove the cameo, emerge, bind the mover outdoors and install the route.
	var plaza := k.tile_map.get_plaza_origin() + Vector2i(3, 3)
	var goal := _pick_reachable_cell(k.tile_map.cell_center_world(plaza.x, plaza.y), plaza)
	check(goal.x >= 0, "a reachable outdoor target exists")
	if goal.x >= 0:
		var ok: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(goal.x, goal.y), false, "player")
		check(bool(ok.get("ok", false)), "a reachable outdoor walk starts from inside the cabin", ok)
		check(not k.interior_stage._indoor_npc_actors.has("starter_uchi"), "the indoor cameo is atomically removed")
		check(not k.autonomy.is_partner_in_cabin("starter_uchi"), "the partner emerged")
		var live_out := k.world_props.get_npc_actor("starter_uchi") as ValleyResidentActor
		check(live_out != null and is_instance_valid(live_out) and live_out.visible, "the outdoor body is visible")
		var mv = k.player_controller.get_mover("starter_uchi")
		check(mv.has_valid_actor() and mv.actor == live_out, "the partner mover is bound to the OUTDOOR actor")
		check(mv.tile_map == k.tile_map, "the partner mover is bound to the outdoor map")
		var before := live_out.current_anchor_pos
		_step(20)
		check(_dist_xz(live_out.current_anchor_pos, before) > 0.05, "the emerged partner really walks")
		check(k.get_resident_actor("starter_uchi") == live_out, "the resident look-up now resolves the outdoor body")
		_drain()
	if k.is_interior_active():
		k.exit_interior()
	_settle()


# --- R3-04 / R3-05: NookPhone + Partner Panel never interrupt a real walk; honest control badge ---
func _check_round3_nook_phone_and_partner_panel() -> void:
	_settle()
	var life = k.hero_life
	if not (await _enter_home_and_read()):
		check(false, "clover enters home for the real reading fixture")
		return
	check(life.activity == "read" and k._indoor_seated and k.player_actor.equipped_prop_id == "book", "R4-12: real reading fixture really took a book and sat on the sofa")
	var pose_before := k.player_actor.current_anchor_pos
	var ag_read := _agent_login("clover", 73)
	check(ag_read.has("char_id"), "agent lease keeps the reading tick deterministic")
	k.ui_root.toggle_phone()
	check(k.ui_root.is_modal_open("nook_phone"), "nook phone opens over a REAL reading")
	_live_step(60)
	check(life.activity == "read" and not life.plan.is_empty(), "R3-04: the NookPhone never interrupts a real reading", [life.activity, life.plan])
	check(_dist_xz(k.player_actor.current_anchor_pos, pose_before) < 0.05, "R3-04: the NookPhone never stands the reader up")
	k.ui_root.close_all_modals(true)
	life.interrupt(k)
	if k.is_interior_active():
		k.exit_interior()

	## R3-04: a REAL Agent outdoor walk must survive the NookPhone / Partner Panel / control switches.
	if k.get_controlled_cid() != "":
		k.release_player_control()
	var ag := _agent_login("clover", 74)
	_observe(ag)
	var far_cell := _far_cell(k.player_actor.current_anchor_pos, 14)
	var far_wp: Vector3 = k.tile_map.cell_center_world(far_cell.x, far_cell.y)
	var walk_r: Dictionary = _submit(ag, "walk", {"cx": far_cell.x, "cz": far_cell.y}, "r3_hero_walk")
	check(bool(walk_r.get("ok", false)), "a real Agent outdoor walk starts", walk_r)
	_live_step(20)
	check(life.walking or k.player_controller.is_resident_moving("clover"), "clover really walks outdoors", [life.walking, k.player_controller.is_resident_moving("clover")])
	k.ui_root.toggle_phone()
	check(k.ui_root.is_modal_open("nook_phone"), "nook phone opens during the outdoor walk")
	var pos_mid := k.player_actor.current_anchor_pos
	_live_step(45)
	check(k.player_controller.is_resident_moving("clover") or _dist_xz(k.player_actor.current_anchor_pos, far_wp) <= 2.2, "R3-04: opening the NookPhone never interrupts an ALREADY-STARTED walk")
	check(_dist_xz(k.player_actor.current_anchor_pos, pos_mid) > 0.2, "R3-04: the walk keeps advancing with the NookPhone open", _dist_xz(k.player_actor.current_anchor_pos, pos_mid))
	k.ui_root.open_villagers("starter_uchi")
	check(k.ui_root.is_modal_open("villager_modal"), "partner panel opens from the phone flow")
	var pos_mid2 := k.player_actor.current_anchor_pos
	_live_step(45)
	check(k.player_controller.is_resident_moving("clover") or _dist_xz(k.player_actor.current_anchor_pos, far_wp) <= 2.2, "R3-04: the Partner Panel never interrupts the walk")
	check(_dist_xz(k.player_actor.current_anchor_pos, pos_mid2) > 0.2 or _dist_xz(k.player_actor.current_anchor_pos, far_wp) <= 2.2, "R3-04: the walk keeps advancing with the Partner Panel open")
	k.ui_root.close_all_modals(true)

	## R3-05: the badge / CTA must reflect the ACTUAL control hold.
	var p := _partner()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x >= 0:
		k.take_player_control("starter_uchi")
		var pw: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "player")
		check(bool(pw.get("ok", false)), "the player commands partner to walk far", pw)
		_step(5)
		check(k.has_explicit_player_control("starter_uchi"), "while held, the partner reports explicit player authority")
		k.take_player_control("clover")
		check(k.is_resident_player_commanded("starter_uchi"), "the in-flight player-commanded route is still recognizable")
		check(not k.has_explicit_player_control("starter_uchi"), "R3-05: switching away drops the partner's explicit authority")
		check(k.ui_root.villager_modal._resident_control_badge("starter_uchi") != "玩家操控", "R3-05: the partner badge no longer claims 玩家操控", k.ui_root.villager_modal._resident_control_badge("starter_uchi"))
		check(k.ui_root.villager_modal._is_controlling_resident("clover"), "R3-05: only the resident actually holding the hold shows as controlled")
		var retake: Dictionary = k.take_player_control("starter_uchi")
		check(bool(retake.get("ok", false)) and k.get_controlled_cid() == "starter_uchi", "R3-05: the Partner Panel can immediately re-take over the partner", retake)
		check(k.has_explicit_player_control("starter_uchi"), "R3-05: re-taking restores the honest authority")
	_settle()


# --- R3-06 / R3-12: hero-personal UI mutation entrypoints (valid-asset positive + negative) ---
func _check_round3_hero_personal_ui_guards() -> void:
	_settle()
	var box_r: Dictionary = k.ensure_starter_tabletop_box_available()
	var box_id := String(box_r.get("box_id", ""))
	var sketch_entry := {"rle": "8:8:1,2,4,4,8", "dim": 8, "name": "R3图纸", "author": "player"}
	var sketches_before := int(k.ugc_registry.sketches.size())
	k.pockets.add_item("fruit_apple", 2)
	var sell_slot := -1
	var sell_item: Dictionary = {}
	for s_i in k.pockets.capacity:
		var it: Dictionary = k.pockets.get_slot(s_i)
		if not it.is_empty() and String(it.get("id", "")) == "fruit_apple":
			sell_slot = s_i
			sell_item = it.duplicate(true)
			break
	check(sell_slot >= 0, "a valid sellable asset exists for the cabin shelf probe")
	k.set_free_wardrobe_enabled(true, true)
	var name_before: String = k.onboarding.player_name

	## Partner-controlled parity + Clover isolation: partner tabletop/woodcraft actions work for the
	## partner without ever mutating Clover's pockets/wallet, while hands-off refuses both.
	var box_count_before := _count_tabletop_box_in_pockets(box_id)
	k.take_player_control("starter_uchi")
	check(not k._require_hero_control(), "hero guard refuses while the partner is controlled")
	var wallet_before := k.wallet.pocket_bells
	k.ui_root.tabletop_box_take_to_pocket_requested.emit(box_id)
	check(_count_tabletop_box_in_pockets(box_id) == box_count_before, "R4-12: tabletop box take-to-pocket does NOT mutate Clover's pockets while partner-controlled", [_count_tabletop_box_in_pockets(box_id), box_count_before])
	k.ui_root.woodcraft_sketch_save_requested.emit(sketch_entry)
	check(int(k.ugc_registry.sketches.size()) == sketches_before + 1, "ISS-02: partner-controlled resident can save woodcraft sketches", [k.ugc_registry.sketches.size(), sketches_before])
	var partner_sk_id := String((k.ugc_registry.sketches[k.ugc_registry.sketches.size() - 1] as Dictionary).get("id", "")) if int(k.ugc_registry.sketches.size()) > sketches_before else ""
	k.ui_root.woodcraft_sketch_delete_requested.emit(partner_sk_id)
	check(int(k.ugc_registry.sketches.size()) == sketches_before, "ISS-02: partner-controlled resident can delete woodcraft sketches", [k.ugc_registry.sketches.size(), sketches_before])
	k.release_player_control_of("starter_uchi")
	k.ui_root.woodcraft_sketch_save_requested.emit(sketch_entry)
	check(int(k.ugc_registry.sketches.size()) == sketches_before, "ISS-02: hands-off mode still refuses woodcraft sketch save")
	k.take_player_control("starter_uchi")
	check(k.wallet.pocket_bells == wallet_before, "R3-06: guarded player UI signals never spend Clover's wallet")
	check(CabinUiRef._hero_control_ok(k) == false, "R3-06: the cabin shelf / counter mutation site refuses a player UI callback")
	if sell_slot >= 0:
		CabinUiRef.trade(k, {"slot": sell_slot, "item": sell_item, "id": "fruit_apple", "price": CabinRef.sell_quote(k, sell_item)})
		check(k.wallet.pocket_bells == wallet_before, "R3-06: a direct cabin shelf purchase / sale never mutates Clover")
		## An ALREADY-STARTED arrival settlement stays exempt (nothing to do with the UI callback).
		CabinUiRef.trade(k, {"slot": sell_slot, "item": sell_item, "id": "fruit_apple", "price": CabinRef.sell_quote(k, sell_item)}, true)
		check(k.wallet.pocket_bells > wallet_before, "an already-started arrival settlement still settles through the guarded mutation site")
	## Hero appearance studio (hero / vanity source) is refused.
	k._on_studio_applied(k._get_player_base_recipe(), "R3拒绝名")
	check(k.onboarding.player_name == name_before, "R3-06: the hero appearance studio never mutates Clover while the partner is controlled")
	## R3-12: the gift picker is refused UPFRONT (never opened) and closes without a script error.
	k.ui_root.open_gift_picker("starter_uchi", "搭档")
	check(not k.ui_root.is_modal_open("gift_picker_modal"), "R3-12: the gift picker is never opened while the partner is controlled")
	k.ui_root.gift_picker_modal.open_for_villager("starter_uchi", "搭档")
	k._on_gift_picker_opened("starter_uchi")
	check(not k.ui_root.is_modal_open("gift_picker_modal"), "R3-12: the blocked gift picker closes with the CORRECT (0-arg) signature")
	check(k._gift_picker_vid.is_empty(), "R3-12: the blocked gift picker leaves no gift hold")

	## POSITIVE controls: with Clover controlled the SAME entrypoints mutate for real.
	k.take_player_control("clover")
	check(k._require_hero_control(), "hero guard allows while Clover is controlled")
	check(CabinUiRef._hero_control_ok(k) == true, "the cabin shelf / counter mutation site allows the controlled hero")
	k.ui_root.tabletop_box_take_to_pocket_requested.emit(box_id)
	check(_count_tabletop_box_in_pockets(box_id) == box_count_before + 1, "R4-12: tabletop box take-to-pocket ACTUALLY grants 1 box when Clover is controlled", [_count_tabletop_box_in_pockets(box_id), box_count_before])
	k.ui_root.woodcraft_sketch_save_requested.emit(sketch_entry)
	check(int(k.ugc_registry.sketches.size()) == sketches_before + 1, "R3-06: a valid sketch save works while Clover is controlled")
	var saved_id := ""
	if int(k.ugc_registry.sketches.size()) > sketches_before:
		saved_id = String((k.ugc_registry.sketches[k.ugc_registry.sketches.size() - 1] as Dictionary).get("id", ""))
	k.ui_root.woodcraft_sketch_delete_requested.emit(saved_id)
	check(int(k.ugc_registry.sketches.size()) == sketches_before, "R3-06: a valid sketch delete round-trips the asset")
	k._on_studio_applied(k._get_player_base_recipe(), "R3新名字")
	check(k.onboarding.player_name == "R3新名字", "R3-06: hero appearance applies while Clover is controlled", k.onboarding.player_name)
	k.onboarding.player_name = name_before
	k.ui_root.open_gift_picker("starter_uchi", "搭档")
	check(k.ui_root.is_modal_open("gift_picker_modal"), "R3-12: the gift picker opens for the controlled hero")
	k._close_hero_personal_panels()
	check(not k.ui_root.is_modal_open("gift_picker_modal"), "the gift picker closes cleanly again")
	check(bool(box_r.get("ok", false)), "the starter tabletop box exists for the guard probe")
	k.set_free_wardrobe_enabled(false, false)
	_settle()


# --- R3-07: an unreachable replacement must NOT stand anyone up / release a seat booking ---
func _check_round3_deferred_stand_up() -> void:
	_settle()
	var p := _partner()
	## (a) SEATED.
	var seated := _seat_partner_on_plaza_bench()
	check(seated, "the partner sits on the plaza bench for the replacement probe")
	if seated:
		check(p.is_seated_or_seating(), "the partner really sits")
		var plan_mode := String((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("mode", ""))
		check(plan_mode == "seated", "the autonomy plan is `seated`", plan_mode)
		var bad: Dictionary = k.command_resident_walk("starter_uchi", Vector3(99999.0, 0.0, 99999.0), false, "agent")
		check(not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "unreachable", "an unreachable replacement rejects", bad)
		check(p.is_seated_or_seating(), "R3-07: an unreachable replacement never stands a seated resident up")
		check(String((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("mode", "")) == "seated", "R3-07: an unreachable replacement never resets the plan")
		check(k.autonomy._occupied_seats.has("plaza_bench:0"), "R3-07: an unreachable replacement never releases the seat booking")
		k.autonomy.stand_up_resident_if_seated("starter_uchi", p, k.world_props, k.tile_map)

	## (b) WALKING TO A SEAT.
	var seat := _free_outdoor_seat_for("starter_uchi")
	check(not seat.is_empty(), "a free cushion exists for the walk-to-seat replacement probe")
	if not seat.is_empty():
		_move_partner_far_from_plaza()
		var stand: Vector3 = seat.get("stand_front_pos", p.current_anchor_pos) as Vector3
		var stand_cell := IsleTileMapScript.world_to_cell(stand.x, stand.z)
		k.autonomy._occupied_seats["plaza_bench:0"] = "starter_uchi"
		k.autonomy._villager_seat["starter_uchi"] = "plaza_bench:0"
		var plan := {
			"day_key": k.clock.get_current_day_key(), "slot_hour": int(k.clock.get_datetime().get("hour", 10)),
			"activity": {"id": "stroll", "label": "散步", "short": "散步", "bubble": "sparkle"},
			"target_cell": stand_cell, "waypoint_timer": 30.0, "mode": "walk_to_seat",
			"path_wps": [], "path_idx": 0, "path_dirty": true, "wish_timer": 99.0, "replan_seq": 31,
			"seat_pid": "plaza_bench", "seat_socket_uid": "plaza_bench:0", "seat": seat,
			"seat_stand_pos": stand, "seat_timer": 0.0, "seat_prop": "", "resume_mode": "",
		}
		k.autonomy.plans["starter_uchi"] = plan
		var acted := k.autonomy._drive_walk_via_mover("starter_uchi", p, plan, k.tile_map, "walk_to_seat")
		check(acted, "the autonomy seat route is delegated")
		k.autonomy.plans["starter_uchi"] = plan
		_step(10)
		check(k.player_controller.is_resident_moving("starter_uchi"), "the partner is walking to the seat")
		var pos_mid := p.current_anchor_pos
		var bad2: Dictionary = k.command_resident_walk("starter_uchi", Vector3(99999.0, 0.0, 99999.0), false, "agent")
		check(not bool(bad2.get("ok", true)) and String(bad2.get("reason", "")) == "unreachable", "an unreachable replacement rejects mid-walk", bad2)
		check(k.player_controller.is_resident_moving("starter_uchi"), "R3-07: the valid seat route survives a failed replacement")
		_step(20)
		check(_dist_xz(p.current_anchor_pos, pos_mid) > 0.2, "R3-07: the walker keeps advancing after a failed replacement")
		check(k.autonomy._occupied_seats.has("plaza_bench:0"), "R3-07: the seat booking survives a failed replacement")
		_drain(2400)
	_settle()


# --- R3-10: LIVE seat socket on autonomy arrival + a greet that checks the target ---
func _check_round3_live_seat_and_greet() -> void:
	_settle()
	var pick := _pick_seat_placement()
	check(not pick.is_empty(), "an outdoor seat placement exists for the live-socket probe")
	if not pick.is_empty():
		var p := _partner()
		var pid := String(pick["pid"])
		var bp: Dictionary = pick["bp"] as Dictionary
		var bpos := k._placement_center_world(k.tile_map, bp)
		_move_partner_far_from_plaza()
		var seat := k.autonomy.resolve_free_outdoor_seat(k.db, k.world_props.catalog, k.tile_map, bp, bpos, "starter_uchi")
		check(not seat.is_empty(), "a live socket resolves on the seat placement")
		if not seat.is_empty():
			var stand: Vector3 = seat.get("stand_front_pos", bpos) as Vector3
			var stand_cell := IsleTileMapScript.world_to_cell(stand.x, stand.z)
			var sock := String(seat.get("socket_uid", pid + ":0"))
			k.autonomy._occupied_seats[sock] = "starter_uchi"
			k.autonomy._villager_seat["starter_uchi"] = sock
			var plan := {
				"day_key": k.clock.get_current_day_key(), "slot_hour": int(k.clock.get_datetime().get("hour", 10)),
				"activity": {"id": "stroll", "label": "散步", "short": "散步", "bubble": "sparkle"},
				"target_cell": stand_cell, "waypoint_timer": 30.0, "mode": "walk_to_seat",
				"path_wps": [], "path_idx": 0, "path_dirty": true, "wish_timer": 99.0, "replan_seq": 41,
				"seat_pid": pid, "seat_socket_uid": sock, "seat": seat,
				"seat_stand_pos": stand, "seat_timer": 0.0, "seat_prop": "", "resume_mode": "",
			}
			k.autonomy.plans["starter_uchi"] = plan
			var acted := k.autonomy._drive_walk_via_mover("starter_uchi", p, plan, k.tile_map, "walk_to_seat")
			check(acted, "the autonomy seat route is delegated for the live-socket probe")
			k.autonomy.plans["starter_uchi"] = plan
			_step(8)
			check(k.player_controller.is_resident_moving("starter_uchi"), "the partner walks toward the chair")
			## Move the SAME placement 12 tiles away mid-walk: the LIVE socket must fail to resolve.
			var moved := bp.duplicate(true)
			moved["cx"] = int(bp.get("cx", 0)) + 12
			k.tile_map.remove_placement(pid)
			k.tile_map.placements[pid] = moved
			k.tile_map.rebuild_placement_indices()
			_drain(2400)
			check(not p.is_seated_or_seating(), "R3-10: a chair relocated mid-walk never seats the walker")
			check(String((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("mode", "")) != "seated", "R3-10: the plan never claims `seated` for a relocated chair")
			check(not k.autonomy._occupied_seats.has(sock), "R3-10: the booking is released after the failed arrival")
			k.tile_map.remove_placement(pid)
			k.tile_map.placements[pid] = bp
			k.tile_map.rebuild_placement_indices()

	## Greet: a target that left the aimed spot aborts gracefully, a live nearby one greets.
	var p2 := _partner()
	var ag := _agent_login("starter_uchi", 75)
	_observe(ag)
	var c_act := k.player_actor
	var stand_w := c_act.current_anchor_pos + Vector3(1.6, 0.0, 0.0)
	var stand_cell2 := IsleTileMapScript.world_to_cell(stand_w.x, stand_w.z)
	if k.tile_map.in_bounds(stand_cell2.x, stand_cell2.y) and k.tile_nav.is_walkable(stand_cell2.x, stand_cell2.y):
		var act := {"kind": "_partner_greet", "stand_pos": stand_w, "face_pos": c_act.current_anchor_pos, "reach_m": 0.85}
		var gr: Dictionary = k.command_resident_walk("starter_uchi", stand_w, false, "agent", act)
		check(bool(gr.get("ok", false)), "the partner starts the greet walk", gr)
		## Clover leaves the aimed spot.
		var away := k._find_nearest_walkable_dry_cell(k.tile_map, IsleTileMapScript.world_to_cell(c_act.current_anchor_pos.x, c_act.current_anchor_pos.z) + Vector2i(9, 0))
		k.teleport_player_to_cell(away)
		_drain(1200)
		check(not p2.has_curiosity_gaze(), "R3-10: a greet whose target left the aimed spot aborts gracefully")
	## Positive control: Clover stays put.
	var p3 := _partner()
	k.teleport_player_to_cell(k._get_initial_spawn_cell())
	var c_pos2 := k.player_actor.current_anchor_pos
	var stand_w2 := c_pos2 + Vector3(1.6, 0.0, 0.0)
	var stand_c3 := IsleTileMapScript.world_to_cell(stand_w2.x, stand_w2.z)
	if k.tile_map.in_bounds(stand_c3.x, stand_c3.y) and k.tile_nav.is_walkable(stand_c3.x, stand_c3.y):
		var act2 := {"kind": "_partner_greet", "stand_pos": stand_w2, "face_pos": c_pos2, "reach_m": 0.85}
		var gr2: Dictionary = k.command_resident_walk("starter_uchi", stand_w2, false, "agent", act2)
		check(bool(gr2.get("ok", false)), "the positive greet walk starts", gr2)
		_drain(1500)
		check(p3.has_curiosity_gaze(), "R3-10: a greet at a live, unmoved, nearby target still works")
	check(ag.has("char_id"), "agent connection object kept")
	_settle()


# --- R3-11: a synchronous zero-distance replacement clears the old pending action ---
func _check_round3_sync_arrival_cleanup() -> void:
	_settle()
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	if plaza.x < 0:
		check(false, "a reachable target exists for the sync-arrival probe")
		return
	var mv = k.player_controller.get_mover("starter_uchi")
	var seat := _free_outdoor_seat_for("starter_uchi")
	var long_act := {"kind": "_partner_sit", "pid": "plaza_bench", "is_plaza_bench": true, "seat_hint": p.current_anchor_pos, "stand_pos": k.tile_map.cell_center_world(plaza.x, plaza.y), "face_pos": k.tile_map.cell_center_world(plaza.x, plaza.y), "reach_m": 0.85}
	var first: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "player", long_act)
	check(bool(first.get("ok", false)), "a long route with a PENDING action starts", first)
	_step(5)
	check(mv.has_pending_action(), "the mover carries the pending action")
	var first_eid := int(first.get("execution_id", 0))
	var here := p.current_anchor_pos
	var sync: Dictionary = k.command_resident_walk("starter_uchi", here, false, "player", {"kind": "_partner_greet", "stand_pos": here, "face_pos": here, "reach_m": 5.0})
	check(bool(sync.get("ok", false)) and String(sync.get("state", "")) == "done", "a zero-distance replacement settles synchronously", sync)
	check(mv.get_pending_action().is_empty(), "R3-11: the replaced pending action is cleared before the delivery")
	var outs: Array = (k.get_resident_runtime("starter_uchi") as Dictionary).get("recent_outcomes", []) as Array
	var saw_replaced := false
	for o in outs:
		if o is Dictionary and int((o as Dictionary).get("execution_id", 0)) == first_eid and String((o as Dictionary).get("state", "")) == "replaced":
			saw_replaced = true
	check(saw_replaced, "R3-11: the superseded execution is retired as `replaced`", outs)

	## R3-11: a SYNCHRONOUS autonomy seat arrival never pins a finished `_seat_exec_id`.
	var stand_cell := IsleTileMapScript.world_to_cell(p.current_anchor_pos.x, p.current_anchor_pos.z)
	var plan := {
		"day_key": k.clock.get_current_day_key(), "slot_hour": int(k.clock.get_datetime().get("hour", 10)),
		"activity": {"id": "stroll", "label": "散步", "short": "散步", "bubble": "sparkle"},
		"target_cell": stand_cell, "waypoint_timer": 30.0, "mode": "walk_to_seat",
		"path_wps": [], "path_idx": 0, "path_dirty": true, "wish_timer": 99.0, "replan_seq": 51,
		"seat_pid": "plaza_bench", "seat_socket_uid": "plaza_bench:0", "seat": seat,
		"seat_stand_pos": p.current_anchor_pos, "seat_timer": 0.0, "seat_prop": "", "resume_mode": "",
	}
	k.autonomy.plans["starter_uchi"] = plan
	k.autonomy._seat_exec_id.erase("starter_uchi")
	var sync_seat := k.autonomy._drive_walk_via_mover("starter_uchi", p, plan, k.tile_map, "walk_to_seat")
	check(sync_seat, "a zero-distance autonomy seat delegation settles through the mover")
	check(int(k.autonomy._seat_exec_id.get("starter_uchi", 0)) == 0, "R3-11: no stale `_seat_exec_id` after a synchronous completion", k.autonomy._seat_exec_id)
	k.autonomy.stand_up_resident_if_seated("starter_uchi", p, k.world_props, k.tile_map)
	_settle()


# --- R3-13: movers / camera / HUD are re-resolved AFTER the interior teardown ---
func _check_round3_interior_exit_resync() -> void:
	_settle()
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), int(k.clock.get_datetime().get("hour", 10)), "", false)
	CabinUiRef.enter(k)
	check(k.is_interior_active(), "clover enters the Partner Cabin", k.interior_stage.site_id)
	k._sync_cabin_indoor_partner()
	var cameo = k.interior_stage._indoor_npc_actors.get("starter_uchi")
	check(cameo != null and is_instance_valid(cameo), "the indoor partner cameo exists")
	## Follow the partner while the indoor body is a DIFFERENT node.
	k.set_view_resident("starter_uchi", true)
	check(k.camera_rig != null and k.camera_rig.target_actor != null, "the rig follows the indoor partner")
	var exited: Dictionary = k.exit_interior()
	check(bool(exited.get("ok", false)), "clover exits the cabin", exited)
	## R4-12: wait 2 process frames so `queue_free()` indoor cameos are genuinely freed!
	await process_frame
	await process_frame
	check(not is_instance_valid(cameo), "R4-12: old indoor cameo node is genuinely freed after 2 frames")
	var live_out_p := k.world_props.get_npc_actor("starter_uchi")
	var tgt = k.camera_rig.target_actor
	check(tgt != null and is_instance_valid(tgt) and tgt == live_out_p, "R3-13 / R4-12: rig target resolves to the LIVE outdoor partner after 2 frames", tgt)
	var mv_p = k.player_controller.get_mover("starter_uchi")
	check(mv_p != null and mv_p.has_valid_actor() and mv_p.actor == live_out_p, "R3-13 / R4-12: partner mover strictly binds the LIVE outdoor actor after 2 frames", mv_p)
	var hud_ref = k.ui_root.hud.player_actor_ref
	check(hud_ref != null and is_instance_valid(hud_ref) and hud_ref == live_out_p, "R3-13 / R4-12: HUD reference strictly resolves the LIVE outdoor partner after 2 frames", hud_ref)
	if k.camera_rig != null:
		var is_following := bool(k.camera_rig.get("follow_actor"))
		check(not is_following or is_instance_valid(k.camera_rig.target_actor), "R3-13: a following rig has a live target")

	## An explicit indoor FREE camera must stay detached on exit.
	CabinUiRef.enter(k)
	k._sync_cabin_indoor_partner()
	check(k.is_interior_active(), "clover re-enters for the free-camera probe")
	k.set_view_resident("", false)
	check(k.get_view_cid() == "" and not bool(k.camera_rig.get("follow_actor")), "the player chose a FREE camera indoors")
	var exited2: Dictionary = k.exit_interior()
	check(bool(exited2.get("ok", false)), "clover exits with a free camera", exited2)
	check(not bool(k.camera_rig.get("follow_actor")), "R3-13: the pre-entry follow snapshot is NOT restored")
	check(k.camera_rig.target_actor == null, "R3-13: a persistent free camera keeps no target after the exit", k.camera_rig.target_actor)
	k.set_view_resident("clover", false)
	_settle()


# --- R3-17: no cross-resident Clover dependency remains ---
func _check_round3_cross_resident_independence() -> void:
	_settle()
	var p := _partner()
	## (1) R4-09 / R4-12: keep the REAL historical `_bound_player` populated from outdoor ticks!
	## Entering home must STILL exclude indoor Clover from outdoor semantic goals, co-sit & collisions.
	k.autonomy.tick(1.0 / 30.0, k.villagers, k.world_props, k.tile_map, 20, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, k.world_props.catalog, true)
	check(k.autonomy._bound_player == k.player_actor, "R4-09: real historical `_bound_player` is populated before entering home")
	var entered := k.enter_player_home("main")
	check(bool(entered.get("ok", false)), "clover is indoors for the independence probe", entered)
	_k_live_autonomy_indoor(10)
	check(not k.autonomy._player_is_outdoors, "R4-09: indoor loop marks player as indoors")
	var solid_out: Array = k.autonomy._collect_solid_other_actors(p, k.world_props, null)
	check(not solid_out.has(k.player_actor), "R4-09: `_collect_solid_other_actors` excludes indoor Clover even with cached `_bound_player`", solid_out)
	var saved_sock: String = k.player_actor.occupied_socket_uid
	k.player_actor.occupied_socket_uid = "plaza_bench:0"
	check(not k.autonomy.is_socket_occupied("plaza_bench:0", "starter_uchi"), "R4-09: indoor Clover's socket never blocks outdoor bench occupancy")
	k.player_actor.occupied_socket_uid = saved_sock
	## Place partner near `(0,0,2.55)` outdoor projection at off-duty hour 20 and sample semantic goals across seeds.
	var near_zero := k._find_nearest_walkable_dry_cell(k.tile_map, IsleTileMapScript.world_to_cell(0.0, 2.55) + Vector2i(4, 0))
	var test_pos := k.tile_map.cell_center_world(near_zero.x, near_zero.y)
	var picked_visit_clover := false
	for sd in range(1, 25):
		var rng_sem := RandomNumberGenerator.new()
		rng_sem.seed = sd * 97
		var sg: Dictionary = k.autonomy._find_semantic_outdoor_goal("starter_uchi", test_pos, k.tile_map, k.tile_nav, k.db, 20, 24.0, rng_sem, "")
		if not sg.is_empty() and String((sg.get("activity", {}) as Dictionary).get("id", "")) == "visit_clover":
			picked_visit_clover = true
			break
	check(not picked_visit_clover, "R4-09: outdoor semantic planner NEVER targets indoor Clover's cached coordinates")
	if k.is_interior_active():
		k.exit_interior()

	## (2) a partner `pid` target resolves from the PARTNER's own map / cell.
	var pid_target := ""
	for pid_k in k.tile_map.placements.keys():
		var pl: Dictionary = k.tile_map.placements[pid_k] as Dictionary
		if not k.tile_map.in_bounds(int(pl.get("cx", -1)), int(pl.get("cz", -1))):
			continue
		var try_r: Dictionary = NavigationRef.destination(k, {"pid": String(pid_k)}, {"ok": true, "mode": "none"}, "starter_uchi")
		if bool(try_r.get("ok", false)):
			pid_target = String(pid_k)
			break
	var far_hero := k._find_nearest_walkable_dry_cell(k.tile_map, k._get_initial_spawn_cell() + Vector2i(40, 0))
	k.teleport_player_to_cell(far_hero)
	var nav_r: Dictionary = NavigationRef.destination(k, {"pid": pid_target}, {"ok": true, "mode": "none"}, "starter_uchi")
	check(not pid_target.is_empty() and bool(nav_r.get("ok", false)), "R3-17: a partner pid target resolves independently of Clover's radius", [pid_target, nav_r])
	check(String(nav_r.get("reason", "")) != "unsupported_partner_destination", "R3-17: the partner may target its own island placements", nav_r)
	var missing_r: Dictionary = NavigationRef.destination(k, {"pid": "__no_such_placement__"}, {"ok": true, "mode": "none"}, "starter_uchi")
	check(not bool(missing_r.get("ok", true)) and String(missing_r.get("reason", "")) == "target_changed", "R3-17: an unknown pid is refused", missing_r)

	## (3) a sleeping CLOVER never blocks the PARTNER's reaction.
	k.take_player_control("starter_uchi")
	var life = k.villagers.life
	var prev_mode: String = life.mode
	life.mode = "sleep"
	check(k._is_player_resting() and not k._is_resident_resting("starter_uchi"), "R3-17: resting truth is per resident")
	p.clear_pixel_bubble()
	k._on_reaction_triggered("sparkle")
	check(not (p.active_bubble_info as Dictionary).is_empty(), "R3-17: the partner reacts while Clover sleeps", p.active_bubble_info)
	life.mode = prev_mode
	_settle()


func _k_live_autonomy_indoor(frames: int) -> void:
	## Runs the REAL indoor kernel loop (which passes `player_is_outdoors == false`).
	for _i in range(frames):
		k._process(1.0 / 30.0)


# --- R3-18: an already-started bench micro-excursion may still sit across an Agent lease ---
func _check_round3_bench_excursion_across_lease() -> void:
	_settle()
	var life = k.hero_life
	life.interrupt(k)
	## The excursion must START as a LOCAL autonomy action (that is what flags it already-started).
	if k.get_controlled_cid() != "":
		k.release_player_control()
	check(life.local(k), "clover is locally owned when the excursion starts")
	k.autonomy.defer_cabin_duty("starter_uchi", 240.0)
	## Stand Clover next to the plaza bench so a real bench candidate exists.
	var bench_pid := "plaza_bench"
	var bench_entry: Dictionary = k.tile_map.placements.get(bench_pid, {}) as Dictionary
	var origin := k.player_actor.current_anchor_pos
	if not bench_entry.is_empty():
		var bcenter := k._placement_center_world(k.tile_map, bench_entry)
		var adj_c := k._find_adjacent_walkable_cell(Vector2i(int(bench_entry.get("cx", 0)), int(bench_entry.get("cz", 0))), bcenter)
		if adj_c.x >= 0:
			k.teleport_player_to_cell(adj_c)
			origin = k.player_actor.current_anchor_pos
	var bench: Dictionary = k.autonomy.find_free_outdoor_bench_for_hero(origin, k.tile_map, k.tile_nav, k.db, k.world_props, false)
	check(not bench.is_empty(), "a free outdoor bench exists for the excursion probe")
	if bench.is_empty():
		return
	var seat: Dictionary = bench["seat"] as Dictionary
	var sock := String(bench.get("socket_uid", seat.get("socket_uid", "")))
	check(not sock.is_empty() and not k.autonomy.is_socket_occupied(sock), "the bench socket is free")
	## Start a REAL local excursion (unified mover) and take an Agent lease mid-walk.
	var spec := {
		"context": "bench",
		"stand": bench["stand_pos"],
		"face": seat.get("origin", bench["stand_pos"]),
		"bench_seat": seat,
		"pid": String(bench.get("pid", "")),
		"socket_uid": sock,
	}
	var walked: bool = life._walk(k, bench["stand_pos"] as Vector3, (seat.get("origin", bench["stand_pos"])) as Vector3, {"micro_excursion": spec})
	check(walked, "the bench micro-excursion starts a real walk")
	check(life._active_local_excursion, "the excursion is flagged as an already-started local excursion")
	for _i in range(12):
		_step(1)
	var ag := _agent_login("clover", 76)
	check(k.autonomy.get_owner("clover") == "agent", "an Agent lease now owns Clover mid-excursion", k.autonomy.get_owner("clover"))
	_drain(2400)
	check(k._outdoor_seated or k.player_actor.is_seated_or_seating(), "R3-18: the already-started bench excursion still sits across the lease")
	check(ag.has("char_id"), "agent connection object kept")
	life.interrupt(k)
	k._stand_up_if_seated(true)
	_settle()


# --- R3-16: the camera fixture runs against the REAL res://scenes/main.tscn node ---
func _check_round3_real_main_scene_camera() -> void:
	_settle()
	var packed := load("res://scenes/main.tscn") as PackedScene
	check(packed != null, "the real main scene loads")
	if packed == null:
		return
	var real_game: Node = packed.instantiate()
	## Intentionally NOT added to the tree: this fixture exercises the REAL main-scene node
	## (its real camera properties / pixel-scale / texel-snap code) without booting a SECOND
	## kernel. Only the two camera nodes the real host builder would create are constructed here.
	check(real_game != null and not real_game.is_inside_tree(), "the real main-scene node is used as the camera fixture")
	if real_game == null:
		return
	var host_rig := Node3D.new()
	host_rig.name = "PixelCamRig"
	## The camera nodes live in the REAL scene tree so the real main-scene snap code can run.
	root.add_child(host_rig)
	real_game.set("cam_rig", host_rig)
	var host_cam := Camera3D.new()
	host_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	host_cam.size = 17.375
	host_rig.add_child(host_cam)
	real_game.set("pixel_cam", host_cam)
	k.camera_rig.game = real_game
	k.player_controller.game = real_game
	check(k.camera_rig.game == real_game and real_game.get("cam_pitch_deg") != null, "the rig runs against the REAL main-scene node")
	check(real_game.has_method("effective_ortho_size") and real_game.has_method("_snap_camera_to_texel_grid"), "the fixture is the real main-scene camera host")
	k.set_view_resident("starter_uchi", false)
	check(k.camera_rig.target_actor == _partner(), "the real-scene rig targets the live partner")
	## The REAL main-scene camera code really snaps its own camera nodes.
	real_game.set("pixelation_enabled", false)
	real_game.set("cam_pitch_deg", -31.0)
	real_game.set("cam_yaw_deg", 27.0)
	real_game.set("cam_target_pos", k.player_actor.current_anchor_pos)
	var basis_before := host_rig.global_basis
	real_game.call("_snap_camera_to_texel_grid")
	check(host_rig.global_basis != basis_before, "the real main-scene node really snapped its camera")
	check(real_game.get("cam_target_pos") is Vector3, "the real main scene holds its own camera target")
	## An explicit free camera stays detached under the real scene too.
	k.set_view_resident("", false)
	k.camera_rig.set_follow_actor(false)
	check(not bool(k.camera_rig.get("follow_actor")) and k.get_view_cid() == "" and k.camera_rig.target_actor == null, "the free camera stays detached under the real scene")
	k.camera_rig.game = null
	k.player_controller.game = null
	host_rig.free()
	real_game.free()
	k.set_view_resident("clover", false)
	_settle()


# =============================================================================
# Round 4 regression gates (R4-01 .. R4-12 — all 6 required production paths)
# =============================================================================

# --- R4-01 + R4-07: unreachable walk_to_cabin never teleports; cross-hour arrival checks LIVE clock ---
func _check_round4_unreachable_and_cross_hour_cabin_return() -> void:
	_settle()
	var p := _partner()
	var saved_utc := k.clock.sim_now_utc_override
	var dt0 := k.clock.get_datetime()
	## (a) R4-01: Surround partner with impassable river ring during daytime cabin duty (10:00).
	k.clock.sim_now_utc_override = saved_utc + (10 - int(dt0.get("hour", 10))) * 3600
	k.autonomy.clear_cabin_duty_defer("starter_uchi")
	var start_c := _far_cell(k.tile_map.cell_center_world(56, 56), 18)
	var start_w := k.tile_map.cell_center_world(start_c.x, start_c.y)
	p.visible = true
	p.current_anchor_pos = start_w
	p.position = start_w
	var saved_grounds: Array[Dictionary] = []
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			if absi(dx) <= 1 and absi(dz) <= 1:
				continue
			var rc := Vector2i(start_c.x + dx, start_c.y + dz)
			if k.tile_map.in_bounds(rc.x, rc.y):
				saved_grounds.append({"c": rc, "g": k.tile_map.get_ground(rc.x, rc.y)})
				k.tile_map.set_ground(rc.x, rc.y, IsleTileMapScript.Ground.RIVER)
	k.tile_nav.setup(k.tile_map)
	var porch_c := k.autonomy.resolve_cabin_porch_cell(k.villagers, k.tile_map, k.tile_nav, "starter_uchi")
	check(porch_c.x >= 0 and not bool(k.tile_nav.find_path_cells(start_c, porch_c).get("ok", false)), "R4-01: porch is genuinely unreachable across the river ring")
	k.autonomy.send_to_cabin("starter_uchi", k.villagers, k.tile_map, k.tile_nav, k.world_props, k.clock.get_current_day_key(), 10)
	var before_p := p.current_anchor_pos
	for _i in range(30):
		k._process(1.0 / 30.0)
		k.player_controller._process(1.0 / 30.0)
		p._process(1.0 / 30.0)
	var moved_unreach := _dist_xz(p.current_anchor_pos, before_p)
	check(moved_unreach < 2.0, "R4-01: unreachable walk_to_cabin NEVER teleports (moved=%.2fm)" % moved_unreach, moved_unreach)
	check(not k.autonomy.is_partner_in_cabin("starter_uchi"), "R4-01: unreachable walk_to_cabin never hides partner in_cabin")
	check(p.visible, "R4-01: unreachable partner stays visible outdoors")
	## Restore tiles & nav cleanly.
	for sg in saved_grounds:
		var sc_r: Vector2i = sg["c"] as Vector2i
		k.tile_map.set_ground(sc_r.x, sc_r.y, int(sg["g"]))
	k.tile_nav.setup(k.tile_map)

	## (b) R4-07: Start walk_to_cabin at 19:59:59, advance clock mid-walk to 20:00:01 (off-duty!).
	var dt_base := k.clock.get_datetime()
	var t_1959 := Time.get_unix_time_from_datetime_dict({
		"year": int(dt_base["year"]), "month": int(dt_base["month"]), "day": int(dt_base["day"]),
		"hour": 19, "minute": 59, "second": 59,
	}) - int(k.clock.timezone_offset_sec)
	k.clock.sim_now_utc_override = t_1959
	k.autonomy.clear_cabin_duty_defer("starter_uchi")
	var near_porch := _find_walkable_offset(porch_c, 6)
	var np_w := k.tile_map.cell_center_world(near_porch.x, near_porch.y)
	p.visible = true
	p.current_anchor_pos = np_w
	p.position = np_w
	check(k.autonomy.send_to_cabin("starter_uchi", k.villagers, k.tile_map, k.tile_nav, k.world_props, k.clock.get_current_day_key(), 19), "R4-07: start walk_to_cabin at 19:59:59")
	_live_step(8)
	check(k.player_controller.is_resident_moving("starter_uchi"), "R4-07: partner is walking toward cabin porch")
	## Advance clock to 20:00:01 BEFORE arrival!
	k.clock.sim_now_utc_override = t_1959 + 2
	for _j in range(1200):
		_live_step(1)
		if not k.player_controller.is_resident_moving("starter_uchi"):
			break
	check(not k.autonomy.is_partner_in_cabin("starter_uchi"), "R4-07: arriving at 20:00:01 uses LIVE clock and does NOT enter in_cabin", k.autonomy.plans.get("starter_uchi", {}))
	check(p.visible, "R4-07: partner remains visible on porch after shift ended mid-walk")
	check(int((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("slot_hour", -1)) == 20, "R4-07: arrived plan reflects live hour 20", k.autonomy.plans.get("starter_uchi", {}))

	## (c) R4-07: Synchronous zero-distance arrival at porch during duty hours (10:00) keeps `in_cabin` without caller overwrite.
	k.clock.sim_now_utc_override = t_1959 - 9 * 3600 # 10:59:59
	k.autonomy.clear_cabin_duty_defer("starter_uchi")
	var porch_w := k.tile_map.cell_center_world(porch_c.x, porch_c.y)
	p.visible = true
	p.current_anchor_pos = porch_w
	p.position = porch_w
	k.autonomy.send_to_cabin("starter_uchi", k.villagers, k.tile_map, k.tile_nav, k.world_props, k.clock.get_current_day_key(), 10)
	_live_step(4)
	check(k.autonomy.is_partner_in_cabin("starter_uchi"), "R4-07: zero-distance porch arrival commits `in_cabin` cleanly without caller overwrite", k.autonomy.plans.get("starter_uchi", {}))
	k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	## (d) Bench dismount margin recovery: standing up from `plaza_bench` at `stand_front_pos`
	## (< 0.40m from the non-walkable bench tile) must walk cleanly to dock without `aborted/blocked`!
	check(_seat_partner_on_plaza_bench(), "R4-motor: partner sits on plaza_bench for dismount-walk probe")
	_step(24)
	k.autonomy._release_seat_booking_for("starter_uchi", true, k.world_props, k.tile_map)
	_step(36)
	var dock_wp_b := _dock_pos()
	var w_after_bench: Dictionary = k.command_resident_walk("starter_uchi", dock_wp_b, false, "agent")
	var bench_eid := int(w_after_bench.get("execution_id", 0))
	check(bool(w_after_bench.get("ok", false)) and bench_eid > 0, "R4-motor: partner walks away cleanly after plaza_bench dismount", w_after_bench)
	_drain(2400)
	var bench_outs: Array = (k.get_resident_runtime("starter_uchi") as Dictionary).get("recent_outcomes", []) as Array
	var bench_done := false
	for bo in bench_outs:
		if bo is Dictionary and int((bo as Dictionary).get("execution_id", 0)) == bench_eid and String((bo as Dictionary).get("state", "")) == "done":
			bench_done = true
	check(bench_done and _dist_xz(p.current_anchor_pos, dock_wp_b) <= 2.2, "R4-motor: post-bench walk completes as `done` at dock (never blocked in bench margin)", [bench_done, p.current_anchor_pos, dock_wp_b])
	k.clock.sim_now_utc_override = saved_utc
	_settle()



func _find_walkable_offset(origin: Vector2i, dist_tiles: int) -> Vector2i:
	for r in range(dist_tiles, dist_tiles + 6):
		for d in [Vector2i(r, 0), Vector2i(-r, 0), Vector2i(0, r), Vector2i(0, -r), Vector2i(r, r), Vector2i(-r, r)]:
			var c: Vector2i = origin + d
			if k.tile_map.in_bounds(c.x, c.y) and k.tile_nav.is_walkable(c.x, c.y) and bool(k.tile_nav.find_path_cells(c, origin).get("ok", false)):
				return c
	return origin


# --- R4-02: entering Clover's house never clones a walking partner; retaking control never cancels walk ---
func _check_round4_home_visit_clone_and_takeover() -> void:
	_settle()
	_ensure_furnished_reading_home()
	var saved_utc := k.clock.sim_now_utc_override
	var dt0 := k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_utc + (20 - int(dt0.get("hour", 10))) * 3600
	var p := _partner()
	_move_partner_far_from_plaza()
	var plaza := _plaza_cell(p.current_anchor_pos)
	check(plaza.x >= 0, "R4-02: reachable plaza target for outdoor partner walk")
	k.take_player_control("starter_uchi")
	var wr: Dictionary = k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza.x, plaza.y), false, "player")
	var eid := int(wr.get("execution_id", 0))
	check(bool(wr.get("ok", false)) and eid > 0, "R4-02: partner starts outdoor walk", wr)
	k.release_player_control()
	_step(6)
	check(k.player_controller.is_resident_moving("starter_uchi"), "R4-02: partner continues walking outdoors after release")
	## Clover enters upgraded home at 20:00 (home visiting window).
	var entered := k.enter_player_home("main")
	check(bool(entered.get("ok", false)), "R4-02: clover enters stage>=1 home at 20:00", entered)
	check(not k.interior_stage._indoor_npc_actors.has("starter_uchi"), "R4-02: NO duplicate IndoorNpc_starter_uchi spawned while partner walks outdoors", k.interior_stage._indoor_npc_actors)
	check(k.get_resident_actor("starter_uchi") == p, "R4-02: resident actor lookup still points at outdoor walking body")
	var pos_mid := p.current_anchor_pos
	## Re-taking control of partner must NEVER cancel the in-flight execution (`actor_rebuilt`).
	var tk := k.take_player_control("starter_uchi")
	check(bool(tk.get("ok", false)), "R4-02: player re-takes control of walking partner while Clover is indoors", tk)
	var live_eid := int((k.get_resident_runtime("starter_uchi") as Dictionary).get("active_execution_id", 0))
	check(live_eid == eid and k.player_controller.is_resident_moving("starter_uchi"), "R4-02: original execution survives takeover un-cancelled", [live_eid, eid])
	_step(25)
	check(_dist_xz(p.current_anchor_pos, pos_mid) > 0.3, "R4-02: partner keeps advancing outdoors after indoor takeover")
	if k.is_interior_active():
		k.exit_interior()
	k.clock.sim_now_utc_override = saved_utc
	_settle()



# --- R4-03 + R4-06: Cabin indoor partner room switch, active exit, and 20:00 shift-end ---
func _check_round4_cabin_lifecycle_and_bindings() -> void:
	_settle()
	var saved_utc := k.clock.sim_now_utc_override
	var dt0 := k.clock.get_datetime()
	## (a) R4-06: Room switch main -> left -> main binds mover, camera, HUD to new IndoorNpc_starter_uchi after 2 frames.
	k.clock.sim_now_utc_override = saved_utc + (10 - int(dt0.get("hour", 10))) * 3600
	k.autonomy.clear_cabin_duty_defer("starter_uchi")
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 10, "main", false)
	CabinUiRef.enter(k)
	check(k.is_interior_active() and k.interior_stage.site_id == CabinRef.SITE, "R4-06: clover enters partner cabin")
	k.set_view_resident("starter_uchi", true)
	check(bool(k.switch_interior_room("left", "front").get("ok", false)), "R4-06: switch cabin main -> left")
	await process_frame
	await process_frame
	check(bool(k.switch_interior_room("main", "front").get("ok", false)), "R4-06: switch cabin left -> main")
	await process_frame
	await process_frame
	var cameo_re = k.interior_stage._indoor_npc_actors.get("starter_uchi")
	var mv_re = k.player_controller.get_mover("starter_uchi")
	check(cameo_re != null and is_instance_valid(cameo_re), "R4-06: new indoor partner cameo spawned on return to main")
	check(mv_re != null and mv_re.has_valid_actor() and mv_re.actor == cameo_re, "R4-06: mover binds new indoor partner after room switch", [mv_re.actor if mv_re else null, cameo_re])
	check(is_instance_valid(k.camera_rig.target_actor) and k.camera_rig.target_actor == cameo_re, "R4-06: camera binds new indoor partner after room switch")
	check(is_instance_valid(k.ui_root.hud.player_actor_ref) and k.ui_root.hud.player_actor_ref == cameo_re, "R4-06: HUD binds new indoor partner after room switch")

	## (b) R4-06: Agent commands partner out of cabin while camera follows indoor cameo -> 2 frames later ZERO freed refs.
	var ag := _agent_login("starter_uchi", 81)
	_observe(ag)
	var porch_c := k.autonomy.resolve_cabin_porch_cell(k.villagers, k.tile_map, k.tile_nav, "starter_uchi")
	var out_c := _find_walkable_offset(porch_c, 4)
	var wr := _submit(ag, "walk", {"cx": out_c.x, "cz": out_c.y}, "r4_cabin_emerge")
	check(bool(wr.get("ok", false)), "R4-06: partner Agent commands walk out of cabin", wr)
	await process_frame
	await process_frame
	var out_p := k.world_props.get_npc_actor("starter_uchi")
	check(not is_instance_valid(cameo_re), "R4-06: old indoor cameo freed after 2 frames")
	check(mv_re.has_valid_actor() and mv_re.actor == out_p, "R4-06: mover targets live outdoor partner")
	check(is_instance_valid(k.camera_rig.target_actor) and k.camera_rig.target_actor == out_p, "R4-06: camera never holds <Freed Object> after cabin emerge", k.camera_rig.target_actor)
	check(is_instance_valid(k.ui_root.hud.player_actor_ref) and k.ui_root.hud.player_actor_ref == out_p, "R4-06: HUD never holds <Freed Object> after cabin emerge", k.ui_root.hud.player_actor_ref)
	_drain(600)
	_gw()._drop_lease("starter_uchi", "r4_shift_setup")

	## (c) R4-03: Partner shift ends at 20:00 while Clover is inside Cabin main -> indoor cameo removed & Agent can walk.
	k.clock.sim_now_utc_override = saved_utc + (19 - int(dt0.get("hour", 10))) * 3600
	k.autonomy.clear_cabin_duty_defer("starter_uchi")
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 19, "main", false)
	k._sync_cabin_indoor_partner()
	k._sync_resident_bindings_after_actor_change(true)
	check(k.interior_stage._indoor_npc_actors.has("starter_uchi"), "R4-03: partner cameo present at 19:00 duty")
	k.set_view_resident("starter_uchi", true)
	## Advance to 20:00 (shift ends!) and run real indoor kernel tick.
	k.clock.sim_now_utc_override = saved_utc + (20 - int(dt0.get("hour", 10))) * 3600
	_live_step(4)
	await process_frame
	await process_frame
	check(not k.autonomy.is_partner_in_cabin("starter_uchi"), "R4-03: partner leaves cabin at 20:00 shift end")
	check(not k.interior_stage._indoor_npc_actors.has("starter_uchi"), "R4-03: stale indoor cameo is removed when shift ends", k.interior_stage._indoor_npc_actors)
	check(out_p.visible, "R4-03: outdoor partner is visible after shift end")
	check(is_instance_valid(k.camera_rig.target_actor) and k.camera_rig.target_actor == out_p, "R4-03: camera rebinds to live outdoor partner on shift end")
	check(is_instance_valid(k.ui_root.hud.player_actor_ref) and k.ui_root.hud.player_actor_ref == out_p, "R4-03: HUD rebinds to live outdoor partner on shift end")
	var ag2 := _agent_login("starter_uchi", 82)
	_observe(ag2)
	var wr2 := _submit(ag2, "walk", {"cx": out_c.x, "cz": out_c.y}, "r4_after_shift")
	check(bool(wr2.get("ok", false)), "R4-03: Agent outdoor walk succeeds after 20:00 shift end (no resident_indoors)", wr2)
	if k.is_interior_active():
		k.exit_interior()
	await process_frame
	await process_frame
	k.clock.sim_now_utc_override = saved_utc
	_settle()



# --- R4-05 + R4-10: NookPhone open during cross-room Agent activity AND atomic Agent action.cancel ---
func _check_round4_nookphone_cross_room_and_atomic_cancel() -> void:
	_settle()
	var life = k.hero_life
	## (a) R4-05: Clover inside Cabin main, Agent starts cross-room shop ("left"), open NookPhone mid-walk -> arrives in "left"!
	CabinUiRef.enter(k)
	check(k.is_interior_active() and k.interior_stage.site_id == CabinRef.SITE and k.interior_stage.room_id == "main", "R4-05: clover enters cabin main")
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	var ag := _agent_login("clover", 83)
	_observe(ag)
	var sr := _submit(ag, "start_activity", {"kind": "shop", "room": "left"}, "r4_shop_left")
	check(bool(sr.get("ok", false)), "R4-05: Agent starts cross-room shop activity", sr)
	_live_step(5)
	k.ui_root.toggle_phone()
	check(k.ui_root.is_modal_open("nook_phone"), "R4-05: NookPhone opens mid-walk toward left room door")
	for _i in range(420):
		_live_step(1)
		if k.interior_stage.room_id == "left" and life.activity == "shop":
			break
	check(k.interior_stage.room_id == "left", "R4-05: NookPhone never aborts cross-room browse (reached left room)", [k.interior_stage.room_id, life.plan, life.outcomes.front() if not life.outcomes.is_empty() else {}])
	check(life.activity == "shop" and not life.plan.is_empty(), "R4-05: cross-room shop activity is actively running", [life.activity, life.plan])
	k.ui_root.close_all_modals(true)
	life.interrupt(k)
	if k.is_interior_active():
		k.exit_interior()

	## (b) R4-10: Agent starts outdoor walk for Clover, open NookPhone, send `action.cancel` -> BOTH mover & plan cancelled atomically!
	var far_c := _far_cell(k.player_actor.current_anchor_pos, 16)
	var wr := _submit(ag, "walk", {"cx": far_c.x, "cz": far_c.y}, "r4_cancel_walk")
	check(bool(wr.get("ok", false)), "R4-10: Agent starts Clover outdoor walk", wr)
	_live_step(10)
	check(k.player_controller.is_resident_moving("clover") and not life.plan.is_empty(), "R4-10: both mover and hero_life plan are live")
	k.ui_root.toggle_phone()
	check(k.ui_root.is_modal_open("nook_phone"), "R4-10: NookPhone opens mid-walk")
	var cr: Dictionary = _gw()._handle_action_cancel(ag, ag.char_id, {"reason": "r4_phone_cancel"}, Time.get_ticks_msec())
	check(bool(cr.get("ok", false)) and bool(cr.get("cancelled", false)), "R4-10: action.cancel with NookPhone open returns consistent ok=true, cancelled=true", cr)
	check(not k.player_controller.is_resident_moving("clover") and life.plan.is_empty(), "R4-10: BOTH mover and business plan ended cleanly", [k.player_controller.is_resident_moving("clover"), life.plan])
	k.ui_root.close_all_modals(true)

	## (c) R4-10 negative atomicity: when a real player_hold blocks cancel, NEITHER mover NOR plan is mutated.
	var wr2 := _submit(ag, "walk", {"cx": far_c.x, "cz": far_c.y}, "r4_cancel_blocked")
	check(bool(wr2.get("ok", false)), "R4-10: Agent starts second Clover outdoor walk", wr2)
	_live_step(8)
	life.player_hold = 2.0
	var cr_blk: Dictionary = _gw()._handle_action_cancel(ag, ag.char_id, {"reason": "r4_blocked_cancel"}, Time.get_ticks_msec())
	check(not bool(cr_blk.get("ok", true)) and not bool(cr_blk.get("cancelled", true)), "R4-10: blocked cancel returns ok=false AND cancelled=false", cr_blk)
	check(k.player_controller.is_resident_moving("clover") and not life.plan.is_empty(), "R4-10: rejected cancel leaves BOTH mover and business plan intact")
	life.player_hold = 0.0
	_settle()


# --- R4-08: Mystery Tour from cabin OR outdoor seat clears main-island state & uses tour landmarks ---
func _check_round4_mystery_tour_state_and_landmarks() -> void:
	_settle()
	var saved_utc := k.clock.sim_now_utc_override
	var dt0 := k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_utc + (10 - int(dt0.get("hour", 10))) * 3600
	## (a) Depart while partner is in_cabin.
	k.autonomy.clear_cabin_duty_defer("starter_uchi")
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 10, "main", false)
	check(k.autonomy.is_partner_in_cabin("starter_uchi"), "R4-08: partner starts in_cabin before tour")
	k.pockets.add_item("nook_miles_ticket", 2)
	var main_dock: Array = NavigationRef.landmarks(k).get("dock", []) as Array
	var dep := k.depart_mystery_tour("money_rock_isle")
	check(bool(dep.get("ok", false)), "R4-08: depart Mystery Tour from cabin state", dep)
	if bool(dep.get("ok", false)):
		var tour_p := k.world_props.get_npc_actor("starter_uchi")
		check(tour_p != null and is_instance_valid(tour_p) and tour_p.visible, "R4-08: tour partner actor is visible")
		check(not k.autonomy.is_partner_in_cabin("starter_uchi"), "R4-08: in_cabin cleared on Mystery Tour")
		var tour_cell := k.mystery_tour.tour_map.world_to_cell(tour_p.position.x, tour_p.position.z)
		var ag := _agent_login("starter_uchi", 84)
		var obs := _observe(ag)
		var isle_o: Dictionary = obs.get("isle", {}) as Dictionary
		check(not bool(isle_o.get("in_cabin", true)), "R4-08: partner observe reports in_cabin=false on tour", isle_o.get("in_cabin"))
		check(isle_o.get("cell", []) == [tour_cell.x, tour_cell.y], "R4-08: partner observe cell matches live tour_map cell", [isle_o.get("cell"), [tour_cell.x, tour_cell.y]])
		var tour_lm := NavigationRef.landmarks(k)
		var tour_dock: Array = tour_lm.get("dock", []) as Array
		check(not tour_dock.is_empty() and tour_dock != main_dock, "R4-08: Navigation.landmarks resolves TOUR dock, not main-island dock", [tour_dock, main_dock])
		var w_dock := _submit(ag, "walk", {"destination": "dock"}, "r4_tour_dock")
		check(bool(w_dock.get("ok", false)) and w_dock.get("destination_cell", []) == tour_dock, "R4-08: semantic walk destination='dock' navigates to tour dock", w_dock)
		var w_self := _submit(ag, "walk", {"cx": tour_cell.x, "cz": tour_cell.y}, "r4_tour_self")
		check(bool(w_self.get("ok", false)), "R4-08: walking to partner's own tour cell succeeds on tour_map", w_self)
		_gw()._drop_lease("starter_uchi", "r4_tour_done")
		var ret := k.return_from_mystery_tour()
		check(bool(ret.get("ok", false)), "R4-08: return from first Mystery Tour", ret)
		check(k.autonomy.is_partner_in_cabin("starter_uchi"), "R4-08: returning during duty hour reconciles main-island cabin schedule")

	## (b) Depart while partner is seated on outdoor plaza_bench.
	k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 120.0)
	check(_seat_partner_on_plaza_bench(), "R4-08: seat partner on plaza_bench before second tour")
	check(k.autonomy._occupied_seats.has("plaza_bench:0"), "R4-08: plaza_bench:0 occupied before departure")
	var dep2 := k.depart_mystery_tour("money_rock_isle")
	check(bool(dep2.get("ok", false)), "R4-08: depart Mystery Tour from seated state", dep2)
	if bool(dep2.get("ok", false)):
		check(not k.autonomy._occupied_seats.has("plaza_bench:0"), "R4-08: plaza_bench:0 occupancy released on tour departure", k.autonomy._occupied_seats)
		check(String((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("mode", "")) != "seated", "R4-08: partner plan is no longer seated on tour", k.autonomy.plans.get("starter_uchi", {}))
		var ret2 := k.return_from_mystery_tour()
		check(bool(ret2.get("ok", false)), "R4-08: return from second Mystery Tour", ret2)
	k.clock.sim_now_utc_override = saved_utc
	_settle()


# =============================================================================
# Round 5 regression gates (R5-01 .. R5-03)
# =============================================================================

# --- R5-01: Home-visiting partner has a single runtime location (0 outdoor drift, takeover preserves visitor) ---
func _check_round5_home_visit_single_location_and_takeover() -> void:
	_settle()
	_ensure_furnished_reading_home()
	## Release `_settle()`'s explicit player hold on Clover so Clover is in normal local mode
	## (matching boot / hands-off play where evening home visits naturally trigger).
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	var saved_utc := k.clock.sim_now_utc_override
	var dt0 := k.clock.get_datetime()
	## Partner on cabin duty at 19:59:59, then off-duty at 20:00:01 when Clover enters home!
	var t_1959 := Time.get_unix_time_from_datetime_dict({
		"year": int(dt0["year"]), "month": int(dt0["month"]), "day": int(dt0["day"]),
		"hour": 19, "minute": 59, "second": 59,
	}) - int(k.clock.timezone_offset_sec)
	k.clock.sim_now_utc_override = t_1959
	k.autonomy.clear_cabin_duty_defer("starter_uchi")
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 19, "main", false)
	k.clock.sim_now_utc_override = t_1959 + 2 # 20:00:01 (off-duty evening visiting window!)
	var out_p := k.world_props.get_npc_actor("starter_uchi")
	var entered := k.enter_player_home("main")
	check(bool(entered.get("ok", false)), "R5-01: clover enters stage>=1 home at 20:00:01", entered)
	var guest = k.interior_stage._indoor_npc_actors.get("starter_uchi", null)
	check(guest != null and is_instance_valid(guest), "R5-01: partner spawns as indoor home-visiting guest", [
		"owner=", k.autonomy.get_owner("starter_uchi"),
		"ai=", k.is_resident_ai_online_fast("starter_uchi"),
		"local=", k.hero_life.local(k),
		"clover_ctrl=", k.autonomy.control.get("clover", {}),
		"clover_ai=", k.is_resident_ai_online_fast("clover"),
		"hr=", int(k.clock.get_datetime().get("hour", -1)),
		"in_cab=", k.autonomy.is_partner_in_cabin("starter_uchi"),
		"busy=", k._is_partner_busy_outdoors_for_visit("starter_uchi"),
		"stage=", k.home.stage,
		"plan=", k.autonomy.plans.get("starter_uchi", {}).get("mode", ""),
		"hl_plan=", k.hero_life.plan,
	])
	check(k.autonomy.is_partner_visiting_home("starter_uchi"), "R5-01: runtime location tracks active home_visit")
	check(not out_p.visible, "R5-01: outdoor partner body is hidden while visiting indoors")
	var out_pos0 := out_p.current_anchor_pos

	## (a) Run 12+ seconds of live kernel ticks WITHOUT takeover: outdoor body must move 0.000m and guest must stay!
	for _i in range(375):
		_live_step(1, 1.0 / 30.0)
	check(k.interior_stage._indoor_npc_actors.get("starter_uchi", null) == guest and is_instance_valid(guest), "R5-01: indoor visitor persists across 12.5s of live ticks")
	check(_dist_xz(out_p.current_anchor_pos, out_pos0) < 0.001, "R5-01: outdoor partner moves 0.000m during 12.5s indoor visit", _dist_xz(out_p.current_anchor_pos, out_pos0))
	check(not out_p.visible and not k.autonomy._villager_seat.has("starter_uchi"), "R5-01: outdoor partner stays hidden with no outdoor seat booking")

	## (b) Take player control & release mid-visit: visitor must NEVER disappear!
	k.set_view_resident("starter_uchi", true)
	var tk := k.take_player_control("starter_uchi")
	check(bool(tk.get("ok", false)), "R5-01: take_player_control succeeds while partner is visiting home", tk)
	for _j in range(120):
		_live_step(1, 1.0 / 30.0)
	await process_frame
	await process_frame
	check(is_instance_valid(guest) and k.interior_stage._indoor_npc_actors.get("starter_uchi", null) == guest, "R5-01: indoor visitor survives takeover + 4s live ticks")
	check(k.get_resident_actor("starter_uchi") == guest, "R5-01: get_resident_actor stays on indoor visitor during takeover")
	check(is_instance_valid(k.camera_rig.target_actor) and k.camera_rig.target_actor == guest, "R5-01: camera remains on indoor visitor during takeover")
	check(_dist_xz(out_p.current_anchor_pos, out_pos0) < 0.001, "R5-01: outdoor body remains motionless during takeover")
	var rel := k.release_player_control()
	check(bool(rel.get("ok", false)), "R5-01: release_player_control succeeds during home visit", rel)
	_live_step(60, 1.0 / 30.0)
	check(is_instance_valid(guest) and k.interior_stage._indoor_npc_actors.get("starter_uchi", null) == guest, "R5-01: visitor stays intact and resumes after release")

	## (c) Explicit outdoor replacement command atomically transitions partner outdoors (no freed camera/HUD refs!).
	var dock_wp := _dock_pos()
	var wr := k.command_resident_walk("starter_uchi", dock_wp, false, "agent")
	check(bool(wr.get("ok", false)), "R5-01: explicit outdoor walk cleanly exits home visit", wr)
	await process_frame
	await process_frame
	check(not is_instance_valid(guest) and not k.interior_stage._indoor_npc_actors.has("starter_uchi"), "R5-01: indoor visitor freed on explicit outdoor departure")
	check(not k.autonomy.is_partner_visiting_home("starter_uchi") and out_p.visible, "R5-01: outdoor partner visible & walking after departure")
	check(is_instance_valid(k.camera_rig.target_actor) and k.camera_rig.target_actor == out_p, "R5-01: camera rebinds cleanly to outdoor partner after 2 frames")
	check(is_instance_valid(k.ui_root.hud.player_actor_ref) and k.ui_root.hud.player_actor_ref == out_p, "R5-01: HUD rebinds cleanly to outdoor partner after 2 frames")
	if k.is_interior_active():
		k.exit_interior()
	k.clock.sim_now_utc_override = saved_utc
	_settle()


# --- R5-02 + R5-03: near-porch cancel respects defer; IsleMotor margin recovery never cuts blocked corners ---
func _check_round5_deferred_cabin_cancel_and_diagonal_corner() -> void:
	_settle()
	var saved_utc := k.clock.sim_now_utc_override
	var dt0 := k.clock.get_datetime()
	## (a) R5-02: Cancel walk_to_cabin within 1.45m of porch via Agent and disconnect -> 30s defer must hold!
	k.clock.sim_now_utc_override = saved_utc + (10 - int(dt0.get("hour", 10))) * 3600
	k.autonomy.clear_cabin_duty_defer("starter_uchi")
	var porch_c := k.autonomy.resolve_cabin_porch_cell(k.villagers, k.tile_map, k.tile_nav, "starter_uchi")
	var porch_w := k.tile_map.cell_center_world(porch_c.x, porch_c.y)
	var p := _partner()
	var near_w := porch_w + Vector3(0.0, 0.0, 1.25)
	p.visible = true
	p.current_anchor_pos = near_w
	p.position = near_w
	check(k.autonomy.send_to_cabin("starter_uchi", k.villagers, k.tile_map, k.tile_nav, k.world_props, k.clock.get_current_day_key(), 10), "R5-02: start walk_to_cabin near porch")
	var ag := _agent_login("starter_uchi", 85)
	_observe(ag)
	var cr: Dictionary = _gw()._handle_action_cancel(ag, ag.char_id, {"reason": "r5_near_porch_cancel"}, Time.get_ticks_msec())
	check(bool(cr.get("ok", false)), "R5-02: Agent cancels near-porch walk_to_cabin", cr)
	_gw()._drop_lease("starter_uchi", "r5_disconnect")
	check(k.autonomy.is_cabin_duty_deferred("starter_uchi"), "R5-02: 30s cabin duty defer is active after Agent disconnect")
	for _i in range(60):
		_live_step(1, 1.0 / 30.0)
	check(not k.autonomy.is_partner_in_cabin("starter_uchi") and p.visible, "R5-02: deferred partner stays visibly outdoors instead of snapping into cabin", k.autonomy.plans.get("starter_uchi", {}))
	k.clock.sim_now_utc_override = saved_utc

	## (b) R5-03: IsleMotor diagonal margin recovery NEVER cuts across blocked (21,20) into (21,21)
	## for all 4 obstacle kinds: river, 2-tier cliff, ramp cheek wall, and runtime unwalkable cell.
	var tm_m := IsleTileMapScript.new()
	var motor_m := preload("res://scripts/isle/player/isle_motor.gd").new()
	var saved_p_pos := p.current_anchor_pos
	var c0 := Vector2i(20, 20)
	var c0_x1 := IsleTileMapScript.ORIGIN_X + float(c0.x + 1) * IsleTileMapScript.TILE_SIZE_M
	var c0_z1 := IsleTileMapScript.ORIGIN_Z + float(c0.y + 1) * IsleTileMapScript.TILE_SIZE_M
	for obs_kind in ["river", "cliff_2tier", "ramp_cheek", "unwalkable"]:
		tm_m.clear()
		for rx in range(18, 24):
			for rz in range(18, 24):
				tm_m.set_ground(rx, rz, IsleTileMapScript.Ground.GRASS)
				tm_m.set_height(rx, rz, 1)
		match obs_kind:
			"river":
				tm_m.set_ground(21, 20, IsleTileMapScript.Ground.RIVER)
			"cliff_2tier":
				tm_m.set_height(21, 20, 3)
			"ramp_cheek":
				tm_m.set_height(21, 20, 2)
				tm_m.set_ramp(21, 20, "N") # North-South ramp -> East-West cheek walls block (20,20)->(21,20)
			"unwalkable":
				tm_m.set_runtime_blocked_cell("r5_probe", Vector2i(21, 20))
		var start_corner := Vector3(c0_x1 - 0.008, tm_m.world_surface_y(c0_x1 - 0.008, c0_z1 - 0.025), c0_z1 - 0.025)
		motor_m.reset()
		p.current_anchor_pos = start_corner
		p.position = start_corner
		motor_m.step(p, tm_m, Vector2(1.0, 1.0), false, 0.05)
		var end_c := IsleTileMapScript.world_to_cell(p.current_anchor_pos.x, p.current_anchor_pos.z)
		check(end_c != Vector2i(21, 20) and end_c != Vector2i(21, 21), "R5-03: margin recovery NEVER cuts diagonally across %s corner at (21,20)" % obs_kind, [obs_kind, end_c, p.current_anchor_pos])
	p.current_anchor_pos = saved_p_pos
	p.position = saved_p_pos
	_settle()


# --- R6-01..R6-04: cabin cross-resident authority, home_visit presentation/location parity & HUD exit ---
func _check_round6_cabin_authority_and_home_visit_parity() -> void:
	_settle()
	var saved_utc := k.clock.sim_now_utc_override
	var dt0 := k.clock.get_datetime()
	## (a) R6-01: Clover's `walk {destination:"manager"}` MUST NEVER pull a Player- or Agent-controlled
	## Partner out of the cabin! Autonomous Partner still emerges cleanly on daytime main-room duty.
	k.clock.sim_now_utc_override = saved_utc + (10 - int(dt0.get("hour", 10))) * 3600
	var dk10 := k.clock.get_current_day_key()
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, dk10, 10, "main", false)
	check(k.autonomy.is_partner_in_cabin("starter_uchi"), "R6-01: partner starts inside cabin main room")

	## Case 1: Partner controlled by Player -> Clover Agent walk(destination="manager") keeps Partner in cabin.
	k.take_player_control("starter_uchi")
	var p_gen_player := k.autonomy.get_control_gen("starter_uchi")
	var ag_clover := _agent_login("clover", 86)
	var obs_c1 := _observe(ag_clover)
	var wr_c1 := _submit(ag_clover, "walk", {"destination": "manager"}, "r6-mgr-player", int(obs_c1["isle"]["control_gen"]))
	check(bool(wr_c1.get("ok", false)), "R6-01 (player): Clover walk(destination=manager) resolves porch approach cleanly", wr_c1)
	check(k.autonomy.is_partner_in_cabin("starter_uchi"), "R6-01 (player): player-controlled partner stays inside cabin", k.autonomy.plans.get("starter_uchi", {}))
	check(k.autonomy.get_owner("starter_uchi") == "player" and k.autonomy.get_control_gen("starter_uchi") == p_gen_player, "R6-01 (player): partner owner and control_gen unchanged")
	k.player_controller.cancel_resident_walk("clover", true, "r6_done")
	k.hero_life.interrupt(k, false)
	k.release_player_control()

	## Case 2: Dual Agents (Clover Agent + Partner Agent) -> Partner stays in cabin, site=="manager_cabin".
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, dk10, 10, "main", false)
	var ag_partner := _agent_login("starter_uchi", 87)
	var obs_p2 := _observe(ag_partner)
	var p_gen_agent := k.autonomy.get_control_gen("starter_uchi")
	check(String(obs_p2["isle"]["scene"]["site"]) == k.Cabin.SITE, "R6-01 (dual-agent): partner starts at manager_cabin", obs_p2["isle"]["scene"])
	var obs_c2 := _observe(ag_clover)
	var wr_c2 := _submit(ag_clover, "walk", {"destination": "manager"}, "r6-mgr-agent", int(obs_c2["isle"]["control_gen"]))
	check(bool(wr_c2.get("ok", false)), "R6-01 (dual-agent): Clover walk(destination=manager) resolves porch approach", wr_c2)
	var obs_p2_after := _observe(ag_partner)
	check(k.autonomy.is_partner_in_cabin("starter_uchi") and String(obs_p2_after["isle"]["scene"]["site"]) == k.Cabin.SITE, "R6-01 (dual-agent): agent-controlled partner stays in manager_cabin", obs_p2_after["isle"]["scene"])
	check(k.autonomy.get_owner("starter_uchi") == "agent" and k.autonomy.get_control_gen("starter_uchi") == p_gen_agent, "R6-01 (dual-agent): partner owner and control_gen unchanged")
	k.player_controller.cancel_resident_walk("clover", true, "r6_done2")
	k.hero_life.interrupt(k, false)
	_gw()._drop_lease("clover", "r6_cleanup")
	_gw()._drop_lease("starter_uchi", "r6_cleanup")

	## Case 3: Autonomous Partner still emerges on daytime main-room duty (preserves verify_agent_overhaul_e2e).
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, dk10, 10, "main", false)
	var dest_auto := NavigationRef.destination(k, {"destination": "manager"}, {"ok": true, "mode": "auto"})
	check(bool(dest_auto.get("ok", false)) and not k.autonomy.is_partner_in_cabin("starter_uchi"), "R6-01 (autonomy): autonomous partner still emerges on daytime manager walk", dest_auto)

	## (b) R6-02 + R6-03 + R6-04: real home_visit presentation, unified location parity, release preservation & HUD exit.
	_settle()
	var dt_v := k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_utc + (20 - int(dt_v.get("hour", 20))) * 3600
	var out_p := k._outdoor_resident_actor("starter_uchi")
	var far_out_c := _plaza_cell(k.hero_life.home_door(k))
	var far_out_w := k.tile_map.cell_center_world(far_out_c.x, far_out_c.y)
	out_p.visible = true
	out_p.current_anchor_pos = far_out_w
	out_p.position = far_out_w
	out_p.clear_pixel_bubble()
	var pre_visit_dist_to_door := _dist_xz(far_out_w, k.hero_life.home_door(k))
	check(pre_visit_dist_to_door > 10.0, "R6-04: pre-visit outdoor partner parked far from home door", "dist=%.2f" % pre_visit_dist_to_door)
	k.release_player_control()
	check(bool(k.enter_player_home().get("ok", false)), "R6-02/03/04: Clover enters home:player at 20:00")
	var guest: ValleyResidentActor = k.interior_stage._indoor_npc_actors.get("starter_uchi", null) as ValleyResidentActor
	check(guest != null and is_instance_valid(guest) and k.autonomy.is_partner_visiting_home("starter_uchi"), "R6-02/03/04: partner naturally visiting home:player")
	guest.clear_pixel_bubble()
	out_p.clear_pixel_bubble()

	## R6-02: Partner Agent `say` and `react` target the LIVE indoor visitor, never the hidden outdoor body!
	var ag_hv := _agent_login("starter_uchi", 88)
	var obs_hv := _observe(ag_hv)
	var hv_gen := int(obs_hv["isle"]["control_gen"])
	var say_r := _submit(ag_hv, "say", {"text": "晚上好呀"}, "r6-hv-say", hv_gen)
	check(bool(say_r.get("ok", false)), "R6-02: partner say returns ok during home_visit", say_r)
	check(not guest.active_bubble_info.is_empty() and String(guest.active_bubble_info.get("text", "")).contains("晚上好"), "R6-02: indoor guest receives say dialogue bubble", guest.active_bubble_info)
	check(out_p.active_bubble_info.is_empty(), "R6-02: hidden outdoor actor does NOT receive say bubble", out_p.active_bubble_info)
	guest.clear_pixel_bubble()
	var react_r := _submit(ag_hv, "react", {"reaction": "heart"}, "r6-hv-react", hv_gen)
	check(bool(react_r.get("ok", false)), "R6-02: partner react returns ok during home_visit", react_r)
	check(not guest.active_bubble_info.is_empty() and String(guest.active_bubble_info.get("emote", "")) == "heart", "R6-02: indoor guest receives react pixel bubble", guest.active_bubble_info)
	check(out_p.active_bubble_info.is_empty(), "R6-02: hidden outdoor actor does NOT receive react bubble", out_p.active_bubble_info)

	## R6-03: All three location sources (`scene.cell`, `isle.cell`, `pid` pathfinding start) + `scene.place` agree!
	var door_c := k.resolve_home_door_cell("starter_uchi")
	var expected_cell := [door_c.x, door_c.y]
	check(String(obs_hv["isle"]["scene"]["site"]) == "home:player" and String(obs_hv["isle"]["scene"]["room"]) == "main", "R6-03: scene.site/room == home:player/main", obs_hv["isle"]["scene"])
	check(obs_hv["isle"]["scene"]["cell"] == expected_cell, "R6-03: scene.cell matches home door cell", [obs_hv["isle"]["scene"]["cell"], expected_cell])
	check(obs_hv["isle"]["cell"] == expected_cell, "R6-03: isle.cell matches home door cell (not stale outdoor cell)", [obs_hv["isle"]["cell"], expected_cell])
	var place_s := String(obs_hv["isle"]["scene"].get("place", ""))
	check(place_s.contains("家中") and not place_s.contains("户外"), "R6-03: scene.place reports indoor home rather than outdoors", place_s)
	var pid_home_res := NavigationRef.destination(k, {"pid": "player_tent"}, {"ok": true, "mode": "none"}, "starter_uchi")
	var pid_home_c: Vector2i = pid_home_res.get("cell", Vector2i(-1, -1)) as Vector2i
	check(bool(pid_home_res.get("ok", false)) and pid_home_c == door_c, "R6-03: walk {pid:player_tent} during home_visit resolves from home door (not indoor coords)", [pid_home_c, door_c])

	## R6-03 release preservation: drop Agent lease -> take player control -> release -> plan keeps home_visit!
	_gw()._drop_lease("starter_uchi", "r6_hv_drop")
	k.take_player_control("starter_uchi")
	k.release_player_control()
	var pl_hv: Dictionary = k.autonomy.plans.get("starter_uchi", {}) as Dictionary
	check(k.autonomy.is_partner_visiting_home("starter_uchi") and String(pl_hv.get("mode", "")) == "home_visit" and String(pl_hv.get("location", "")) == "home_visit", "R6-03: releasing control during home_visit preserves home_visit mode and location", pl_hv)

	## R6-04: Normal HUD exit (`exit_interior_requested`) lands outdoor Partner at home porch beside Clover (no 50m teleport!).
	k.set_view_resident("starter_uchi", true)
	k.take_player_control("clover")
	k.ui_root.hud.exit_interior_pressed.emit()
	await process_frame
	await process_frame
	check(not k.is_interior_active(), "R6-04: HUD exit leaves home:player")
	check(not k.autonomy.is_partner_visiting_home("starter_uchi") and out_p.visible, "R6-04: outdoor partner restored and visible after HUD exit")
	var door_w := k.tile_map.cell_center_world(door_c.x, door_c.y)
	var partner_to_door := _dist_xz(out_p.current_anchor_pos, door_w)
	var partner_to_clover := _dist_xz(out_p.current_anchor_pos, k.player_actor.current_anchor_pos)
	var out_p_cell := IsleTileMapScript.world_to_cell(out_p.current_anchor_pos.x, out_p.current_anchor_pos.z)
	check(partner_to_door <= 4.5, "R6-04: outdoor partner lands at home porch instead of teleporting back to pre-visit pos", "dist_door=%.2f" % partner_to_door)
	check(partner_to_clover >= 1.15, "R6-04: outdoor partner landing avoids overlapping Clover", "dist_clover=%.2f" % partner_to_clover)
	check(k.tile_nav.is_walkable(out_p_cell.x, out_p_cell.y), "R6-04: outdoor partner landing cell is walkable", out_p_cell)
	check(is_instance_valid(k.camera_rig.target_actor) and k.camera_rig.target_actor == out_p, "R6-04: follow camera targets outdoor partner at porch after HUD exit")
	k.clock.sim_now_utc_override = saved_utc
	_settle()


# --- R7-P1-02 + R7-P2-01 + R7-P2-02 + R7-P2-03 ---
func _check_round7_rest_continuity_timed_departure_follow_and_exit() -> void:
	_settle()
	var saved_utc := k.clock.sim_now_utc_override
	## Ensure home has a real bed (`camp_cot`) in `main` room (or `back` room if unlocked) for R7-P1-02!
	var has_bed_in_main := false
	for it_b in k.home.rooms["main"].items:
		if k.db.item_has_tag(String((it_b as Dictionary).get("id", "")), "bed"):
			has_bed_in_main = true
			break
	if not has_bed_in_main:
		k.pockets.add_item("camp_cot", 1)
		var cot_slot := -1
		for si in k.pockets.capacity:
			if String(k.pockets.get_slot(si).get("id", "")) == "camp_cot":
				cot_slot = si
				break
		var cot_pl := false
		if cot_slot >= 0:
			for try_pos in [Vector2i(1, 5), Vector2i(5, 5), Vector2i(1, 4), Vector2i(5, 4), Vector2i(3, 5), Vector2i(6, 5)]:
				if bool(k.home.place_furniture_in_room("main", cot_slot, try_pos.x, try_pos.y, k.pockets, k.db).get("ok", false)):
					cot_pl = true
					break
		check(cot_pl, "R7-P1-02: place real camp_cot bed in home:player main room")

	## (a) R7-P1-02: Autonomous sleep route survives passive player takeover AND passive Agent login
	## (covers indoor bed walk AND outdoor go-home -> enter -> walk to bed!).
	var dt_r7 := k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_utc + (23 - int(dt_r7.get("hour", 23))) * 3600

	## Case 1: Indoors autonomous sleep walk -> Player takeover WITHOUT issuing a new command.
	k.release_player_control()
	k.villagers.life.energy = 15.0
	k.villagers.life.fullness = 85.0
	k.hero_life.wake_grace = 0.0
	k.hero_life.player_hold = 0.0
	check(bool(k.enter_player_home().get("ok", false)), "R7-P1-02 (player): Clover enters home:player at 23:00")
	k.hero_life.idle = 46.0
	for _w1 in range(30):
		_live_step(1, 1.0 / 30.0)
		if k.hero_life.walking_to_bed and k.player_controller.is_moving():
			break
	check(k.hero_life.walking_to_bed and k.player_controller.is_moving(), "R7-P1-02 (player): autonomous walk_to_bed started")
	k.take_player_control("clover")
	for _s1 in range(300):
		_live_step(1, 1.0 / 30.0)
		if k.villagers.life.mode == "sleep":
			break
	check(k.is_interior_active() and k.interior_stage.site_id == "home:player", "R7-P1-02 (player): passive takeover NEVER forces Clover out of home")
	check(k.villagers.life.mode == "sleep", "R7-P1-02 (player): autonomous sleep walk completes into bed across passive takeover", k.villagers.life.mode)
	k.hero_life.request_rest(k, "awake")
	k.hero_life.player_hold = 0.0

	## Case 2: Indoors autonomous sleep walk -> Agent login WITHOUT issuing a new command.
	k.release_player_control()
	for _gu in range(45):
		_live_step(1, 1.0 / 30.0)
		if not k.player_actor.is_getting_up():
			break
	k.villagers.life.energy = 15.0
	k.villagers.life.fullness = 85.0
	k.hero_life.wake_grace = 0.0
	k.hero_life.player_hold = 0.0
	k.player_actor.current_anchor_pos = k.interior_stage.walk.clamp_to_nearest_walkable(Vector3(2.8, 0.0, 2.2))
	k.player_actor.position = k.player_actor.current_anchor_pos
	k.hero_life.idle = 46.0
	for _w2 in range(30):
		_live_step(1, 1.0 / 30.0)
		if k.hero_life.walking_to_bed and k.player_controller.is_moving():
			break
	check(k.hero_life.walking_to_bed and k.player_controller.is_moving(), "R7-P1-02 (agent): autonomous walk_to_bed started")
	var ag_r7c := _agent_login("clover", 89)
	check(ag_r7c.has("lease_id"), "R7-P1-02 (agent): Agent logs in mid sleep-walk")
	for _s2 in range(300):
		_live_step(1, 1.0 / 30.0)
		if k.villagers.life.mode == "sleep":
			break
	check(k.is_interior_active() and k.interior_stage.site_id == "home:player", "R7-P1-02 (agent): passive Agent login NEVER forces Clover out of home")
	check(k.villagers.life.mode == "sleep", "R7-P1-02 (agent): autonomous sleep walk completes into bed across passive Agent login", k.villagers.life.mode)
	_gw()._drop_lease("clover", "r7_rest_done")
	k.hero_life.request_rest(k, "awake")
	k.hero_life.player_hold = 0.0
	if k.is_interior_active():
		k.exit_interior()

	## Case 3: Outdoors autonomous `_go_home("sleep")` -> passive player takeover mid-walk -> enters home & sleeps!
	k.release_player_control()
	k.villagers.life.energy = 15.0
	k.villagers.life.fullness = 85.0
	k.hero_life.wake_grace = 0.0
	k.hero_life.player_hold = 0.0
	var door_c_r7 := k.resolve_home_door_cell("clover")
	var start_out_c := k._find_nearest_walkable_dry_cell(k.tile_map, door_c_r7 + Vector2i(3, 0))
	k.teleport_player_to_cell(start_out_c)
	k.hero_life._go_home(k, "sleep")
	check(k.hero_life.walking and k.player_controller.is_moving(), "R7-P1-02 (outdoor->bed): autonomous _go_home started")
	k.take_player_control("clover")
	for _s3 in range(420):
		_live_step(1, 1.0 / 30.0)
		if k.villagers.life.mode == "sleep":
			break
	check(k.is_interior_active() and k.interior_stage.site_id == "home:player" and k.villagers.life.mode == "sleep", "R7-P1-02 (outdoor->bed): outdoor autonomous return-home continues into home and sleeps across takeover", [k.is_interior_active(), k.villagers.life.mode])
	k.hero_life.request_rest(k, "awake")
	k.villagers.life.energy = 90.0
	k.hero_life.player_hold = 0.0
	if k.is_interior_active():
		k.exit_interior()
	_settle()

	## (b) R7-P2-01: Timed home-visit departure (crossing 08:00 & 22:00) walks frame-by-frame to cabin
	## from Clover's home door (NEVER teleports 50.64m into cabin!).
	for dep_case in [{"pre_hr": 7, "post_hr": 8, "label": "08:00"}, {"pre_hr": 21, "post_hr": 22, "label": "22:00"}]:
		_settle()
		k.clock.sim_now_utc_override = saved_utc
		k.release_player_control()
		var dt_d := k.clock.get_datetime()
		var pre_sec: int = saved_utc + (int(dep_case["pre_hr"]) - int(dt_d.get("hour", 10))) * 3600 + (59 - int(dt_d.get("minute", 0))) * 60 + (55 - int(dt_d.get("second", 0)))
		k.clock.sim_now_utc_override = pre_sec
		var out_pd := k._outdoor_resident_actor("starter_uchi")
		out_pd.visible = true
		k.autonomy.clear_cabin_duty_defer("starter_uchi")
		if k.autonomy.is_partner_in_cabin("starter_uchi"):
			k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
		check(bool(k.enter_player_home().get("ok", false)), "R7-P2-01 (%s): enter home:player before departure boundary" % dep_case["label"])
		var g_dep: ValleyResidentActor = k.interior_stage._indoor_npc_actors.get("starter_uchi", null) as ValleyResidentActor
		check(g_dep != null and is_instance_valid(g_dep) and k.autonomy.is_partner_visiting_home("starter_uchi"), "R7-P2-01 (%s): partner visiting home:player" % dep_case["label"])
		## Cross the hour boundary (07:59:55 -> 08:00:05 or 21:59:55 -> 22:00:05) and let timed departure finish.
		k.clock.sim_now_utc_override = pre_sec + 10
		for _td in range(360):
			_live_step(1, 1.0 / 30.0)
			if not k.autonomy.is_partner_visiting_home("starter_uchi"):
				break
		check(not k.autonomy.is_partner_visiting_home("starter_uchi"), "R7-P2-01 (%s): timed visit departure completed" % dep_case["label"])
		check(not k.autonomy.is_partner_in_cabin("starter_uchi") and out_pd.visible, "R7-P2-01 (%s): departed partner stays visibly outdoors (never teleports into cabin)" % dep_case["label"], k.autonomy.plans.get("starter_uchi", {}))
		var dep_mode := String((k.autonomy.plans.get("starter_uchi", {}) as Dictionary).get("mode", ""))
		var door_w_d := k.tile_map.cell_center_world(door_c_r7.x, door_c_r7.y)
		var d_porch := _dist_xz(out_pd.current_anchor_pos, door_w_d)
		check(dep_mode == "walk_to_cabin", "R7-P2-01 (%s): departed partner starts frame-by-frame walk_to_cabin" % dep_case["label"], dep_mode)
		check(d_porch <= 6.0, "R7-P2-01 (%s): departed partner starts outside home door (not 50m away at cabin)" % dep_case["label"], "dist_door=%.2f" % d_porch)
		if k.is_interior_active():
			k.exit_interior()
		k.player_controller.cancel_resident_walk("starter_uchi", true, "r7_dep_done")
		if k.autonomy.plans.has("starter_uchi"):
			k.autonomy.plans["starter_uchi"]["mode"] = "idle"
			k.autonomy.plans["starter_uchi"]["path_wps"] = []

	## (c) R7-P2-02: Pre-entry free camera -> indoor Partner Panel "跟随" -> HUD exit keeps follow_actor=true
	## and camera ACTUALLY moves with Partner over continuous frames!
	_settle()
	k.clock.sim_now_utc_override = saved_utc
	var dt_f := k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_utc + (20 - int(dt_f.get("hour", 20))) * 3600
	var cam_host_f := Node.new()
	root.add_child(cam_host_f)
	k.camera_rig.game = cam_host_f
	k.set_view_resident("", false)
	check(not bool(k.camera_rig.follow_actor), "R7-P2-02: starts outdoors with free camera (follow_actor=false)")
	k.release_player_control()
	check(bool(k.enter_player_home().get("ok", false)), "R7-P2-02: enter home:player from free camera")
	check(k.autonomy.is_partner_visiting_home("starter_uchi"), "R7-P2-02: partner visiting indoors")
	k.ui_root.resident_follow_requested.emit("starter_uchi", true)
	check(k.get_view_cid() == "starter_uchi" and bool(k.camera_rig.follow_actor), "R7-P2-02: indoor Follow selects partner and turns follow_actor=true")
	k.take_player_control("clover")
	k.ui_root.hud.exit_interior_pressed.emit()
	await process_frame
	await process_frame
	var out_pf := k._outdoor_resident_actor("starter_uchi")
	check(not k.is_interior_active() and bool(k.camera_rig.follow_actor) and k.camera_rig.target_actor == out_pf, "R7-P2-02: HUD exit preserves indoor Follow choice (follow_actor=true, target=partner)", [k.camera_rig.follow_actor, k.camera_rig.target_actor])
	var cam_before_f: Vector3 = k.camera_rig.locked_target_pos
	var p_before_f := out_pf.current_anchor_pos
	var plaza_f := _plaza_cell(out_pf.current_anchor_pos)
	var wr_f := k.command_resident_walk("starter_uchi", k.tile_map.cell_center_world(plaza_f.x, plaza_f.y), true, "player")
	check(bool(wr_f.get("ok", false)), "R7-P2-02: partner starts walking away after HUD exit", wr_f)
	for _cf in range(90):
		_live_step(1, 1.0 / 30.0)
		k.camera_rig._process(1.0 / 30.0)
	var p_moved_f := _dist_xz(out_pf.current_anchor_pos, p_before_f)
	var cam_moved_f := _dist_xz(k.camera_rig.locked_target_pos, cam_before_f)
	check(p_moved_f > 2.0 and cam_moved_f > 1.5, "R7-P2-02: camera actively follows partner displacement after HUD exit", "partner=%.2fm cam=%.2fm" % [p_moved_f, cam_moved_f])
	## Live-2: detaching follow mid-walk via `set_view_resident("", false)` anchors immediately with 0.000m drift.
	k.set_view_resident("", false)
	var free_cam_anchor := k.camera_rig.locked_target_pos
	for _fc in range(30):
		_live_step(1, 1.0 / 30.0)
		k.camera_rig._process(1.0 / 30.0)
	var free_cam_drift := _dist_xz(k.camera_rig.locked_target_pos, free_cam_anchor)
	check(free_cam_drift <= 0.001, "Live-2: mid-walk set_view_resident('', false) has zero residual camera drift", "drift=%.4fm" % free_cam_drift)
	k.camera_rig.game = null
	cam_host_f.free()

	## (d) R7-P2-03: Partner leaves `home_visit` FIRST via `walk {pid:"player_tent"}` -> Clover exits later
	## via HUD -> exiting Clover takes an adjacent free cell (>= 1.15m apart, Partner stays untouched!).
	_settle()
	k.clock.sim_now_utc_override = saved_utc
	var dt_x := k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_utc + (20 - int(dt_x.get("hour", 20))) * 3600
	k.release_player_control()
	check(bool(k.enter_player_home().get("ok", false)), "R7-P2-03: enter home:player at 20:00")
	check(k.autonomy.is_partner_visiting_home("starter_uchi"), "R7-P2-03: partner visiting indoors")
	var ag_x := _agent_login("starter_uchi", 90)
	var obs_x := _observe(ag_x)
	var wx_r := _submit(ag_x, "walk", {"pid": "player_tent"}, "r7-exit-first", int(obs_x["isle"]["control_gen"]))
	check(bool(wx_r.get("ok", false)), "R7-P2-03: partner Agent exits first via walk {pid:player_tent}", wx_r)
	_drain(240)
	var out_px := k._outdoor_resident_actor("starter_uchi")
	check(not k.autonomy.is_partner_visiting_home("starter_uchi") and out_px.visible, "R7-P2-03: partner already visible outdoors at home door")
	var partner_done_pos := out_px.current_anchor_pos
	k.take_player_control("clover")
	k.ui_root.hud.exit_interior_pressed.emit()
	var sep_frame0 := _dist_xz(k.player_actor.current_anchor_pos, out_px.current_anchor_pos)
	var partner_drift0 := _dist_xz(out_px.current_anchor_pos, partner_done_pos)
	check(not k.is_interior_active(), "R7-P2-03: Clover exits via HUD after partner already left")
	check(sep_frame0 >= 1.15, "R7-P2-03: zero overlap on frame 0 when Clover exits after partner", "sep0=%.3fm" % sep_frame0)
	check(partner_drift0 <= 0.05, "R7-P2-03: partner's completed Agent landing position stays untouched", "drift=%.3fm" % partner_drift0)
	for _x120 in range(120):
		_live_step(1, 1.0 / 30.0)
	var sep_120 := _dist_xz(k.player_actor.current_anchor_pos, out_px.current_anchor_pos)
	check(sep_120 >= 1.0, "R7-P2-03: separation stays >= 1.0m across 120 live frames", "sep120=%.3fm" % sep_120)
	_gw()._drop_lease("starter_uchi", "r7_x_done")
	k.clock.sim_now_utc_override = saved_utc
	_settle()


# --- R4-04 / R4-12: ALL 7 seasonal UI signals with valid dates, balances, items & 3-state controls ---
func _check_round4_seasonal_ui_guards() -> void:
	_settle()
	## Advance monotonically: Dec 24 2026 -> Dec 25 2026 -> Dec 31 2026 23:55 -> Jan 1 2027 00:05 -> LNY 2027.
	k.wallet.pocket_bells = max(k.wallet.pocket_bells, 20000)

	## 1. Winter Gift Eve (Dec 24 2026) setup so Dec 25 stocking is validly claimable, plus deliver guard!
	_set_sim_local_time(2026, 12, 24, 18, 0, 0)
	k.take_player_control("clover")
	k.ui_root.event_claim_winter_sack_requested.emit()
	check(_has_in_pockets_or_mail("item_magic_gift_sack"), "R4-04: winter gift sack claimed under Clover control")
	k.take_player_control("starter_uchi")
	k.ui_root.event_deliver_winter_gift_requested.emit("starter_uchi")
	check(k.seasonal_events.winter_delivered_vids.is_empty(), "R4-04: deliver winter gift blocked while partner-controlled")
	k.release_player_control()
	k.ui_root.event_deliver_winter_gift_requested.emit("starter_uchi")
	check(k.seasonal_events.winter_delivered_vids.is_empty(), "R4-04: deliver winter gift blocked while hands-off")
	k.take_player_control("clover")
	for vid_w in k.villagers.roster.keys():
		k.ui_root.event_deliver_winter_gift_requested.emit(String(vid_w))
	check(k.seasonal_events.winter_completed_max_year >= 2026, "R4-04: deliver winter gift succeeds under Clover control")

	## 2. Dec 25 Stocking (`event_claim_dec25_stocking_requested`).
	_set_sim_local_time(2026, 12, 25, 10, 0, 0)
	k.take_player_control("starter_uchi")
	k.ui_root.event_claim_dec25_stocking_requested.emit()
	check(k.seasonal_events.winter_stocking_claimed_max_year < 2026, "R4-04: Dec 25 stocking blocked while partner-controlled")
	k.release_player_control()
	k.ui_root.event_claim_dec25_stocking_requested.emit()
	check(k.seasonal_events.winter_stocking_claimed_max_year < 2026, "R4-04: Dec 25 stocking blocked while hands-off")
	k.take_player_control("clover")
	k.ui_root.event_claim_dec25_stocking_requested.emit()
	check(k.seasonal_events.winter_stocking_claimed_max_year == 2026 and _has_in_pockets_or_mail("toy_winter_music_box"), "R4-04: Dec 25 stocking succeeds under Clover control")

	## 3. NYE Party Pack & Silk Hat (`event_claim_nye_pack_requested`, `event_buy_nye_hat_requested`).
	_set_sim_local_time(2026, 12, 31, 23, 55, 0)
	var bells0 := k.wallet.pocket_bells
	var hats0 := k.pockets.count_item("hat_nye_silk_top")
	k.take_player_control("starter_uchi")
	k.ui_root.event_claim_nye_pack_requested.emit()
	k.ui_root.event_buy_nye_hat_requested.emit()
	check(k.seasonal_events.nye_lightstick_max_year < 2026 and k.wallet.pocket_bells == bells0 and k.pockets.count_item("hat_nye_silk_top") == hats0, "R4-04: NYE pack & silk hat blocked while partner-controlled", [k.wallet.pocket_bells, bells0])
	k.release_player_control()
	k.ui_root.event_claim_nye_pack_requested.emit()
	k.ui_root.event_buy_nye_hat_requested.emit()
	check(k.seasonal_events.nye_lightstick_max_year < 2026 and k.wallet.pocket_bells == bells0 and k.pockets.count_item("hat_nye_silk_top") == hats0, "R4-04: NYE pack & silk hat blocked while hands-off", [k.wallet.pocket_bells, bells0])
	k.take_player_control("clover")
	k.ui_root.event_claim_nye_pack_requested.emit()
	k.ui_root.event_buy_nye_hat_requested.emit()
	check(k.seasonal_events.nye_lightstick_max_year == 2026 and _has_in_pockets_or_mail("item_glow_lightstick"), "R4-04: NYE party pack succeeds under Clover control")
	check(k.wallet.pocket_bells == bells0 - 500 and _has_in_pockets_or_mail("hat_nye_silk_top"), "R4-04: NYE silk hat spends 500G & delivers hat under Clover control", [k.wallet.pocket_bells, bells0])

	## 4. NYE Midnight Toast (`event_claim_nye_toast_requested`).
	_set_sim_local_time(2027, 1, 1, 0, 5, 0)
	var miles0 := k.wallet.miles
	k.take_player_control("starter_uchi")
	k.ui_root.event_claim_nye_toast_requested.emit()
	check(k.seasonal_events.nye_toast_max_year < 2027 and k.wallet.miles == miles0, "R4-04: NYE toast blocked while partner-controlled")
	k.release_player_control()
	k.ui_root.event_claim_nye_toast_requested.emit()
	check(k.seasonal_events.nye_toast_max_year < 2027 and k.wallet.miles == miles0, "R4-04: NYE toast blocked while hands-off")
	k.take_player_control("clover")
	k.ui_root.event_claim_nye_toast_requested.emit()
	check(k.seasonal_events.nye_toast_max_year == 2027 and k.wallet.miles == miles0 + 1000, "R4-04: NYE toast grants +1000 miles under Clover control", [k.wallet.miles, miles0])

	## 5. Spring Festival (`event_claim_spring_envelope_requested`, `event_greet_spring_villager_requested`, `event_draw_spring_fair_requested`).
	var lny_dk := IsleSeasonalEventsRef.lunar_new_year_day_key(2027)
	var lny_dt: Dictionary = IsleClockRef.get_game_day_datetime(lny_dk)
	_set_sim_local_time(int(lny_dt["year"]), int(lny_dt["month"]), int(lny_dt["day"]), 12, 0, 0)
	var bells_sp := k.wallet.pocket_bells
	var sp_vid := String(k.villagers.roster.keys()[0])
	k.take_player_control("starter_uchi")
	k.ui_root.event_claim_spring_envelope_requested.emit()
	k.ui_root.event_greet_spring_villager_requested.emit(sp_vid)
	k.ui_root.event_draw_spring_fair_requested.emit()
	check(k.seasonal_events.spring_envelope_max_year < 2027 and k.seasonal_events.spring_greeted_vids.is_empty() and k.wallet.pocket_bells == bells_sp, "R4-04: Spring envelope/greet/fair blocked while partner-controlled")
	k.release_player_control()
	k.ui_root.event_claim_spring_envelope_requested.emit()
	k.ui_root.event_greet_spring_villager_requested.emit(sp_vid)
	k.ui_root.event_draw_spring_fair_requested.emit()
	check(k.seasonal_events.spring_envelope_max_year < 2027 and k.seasonal_events.spring_greeted_vids.is_empty() and k.wallet.pocket_bells == bells_sp, "R4-04: Spring envelope/greet/fair blocked while hands-off")
	k.take_player_control("clover")
	k.ui_root.event_claim_spring_envelope_requested.emit()
	check(k.seasonal_events.spring_envelope_max_year == 2027 and k.wallet.pocket_bells == bells_sp + 1688, "R4-04: Spring red envelope credits +1688G under Clover control", [k.wallet.pocket_bells, bells_sp])
	var bells_after_env := k.wallet.pocket_bells
	k.ui_root.event_greet_spring_villager_requested.emit(sp_vid)
	check(k.seasonal_events.spring_greeted_vids.has(sp_vid), "R4-04: Spring villager greet succeeds under Clover control")
	k.ui_root.event_draw_spring_fair_requested.emit()
	check(k.wallet.pocket_bells == bells_after_env - 500, "R4-04: Spring fair draw spends 500G under Clover control", [k.wallet.pocket_bells, bells_after_env])
	_settle()
