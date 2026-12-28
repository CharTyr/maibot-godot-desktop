extends SceneTree
## MaiValley r34 Worktree C Verification Suite (Items 10–15):
##   Item 10: Silent characters when no Agent / MaiBot is connected
##   Item 11: Delete "设为观赏" (ornamental) & refine autonomous flower/crop rules
##   Item 12: Pocket drag-outside-panel directly drops item (island, harbor, blocked guards)
##   Item 13: Shovel clears & harvests IsleAmbientFlora first (zero-shift quota), 2nd shovel digs hole
##   Item 14: Obvious wet soil 3D visual (even vs dry lush!) & rainy-day immediate crop watering
##   Item 15: Retire tool_ladder / diy_ladder while preserving bare-footed 1-tier cliff hopping

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IslePlant3DScript = preload("res://scripts/isle/world/isle_plant_3d.gd")
const IsleFarmingScript = preload("res://scripts/isle/activities/isle_farming.gd")
const IsleRocksAndDigScript = preload("res://scripts/isle/activities/isle_rocks_and_dig.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleCabinScript = preload("res://scripts/isle/facilities/isle_cabin.gd")
const IslePocketModalScript = preload("res://scripts/isle/ui/isle_pocket_modal.gd")
const IsleMaiBotClientScript = preload("res://scripts/isle/agents/isle_maibot_client.gd")
const IsleAgentLivingScript = preload("res://scripts/isle/agents/isle_agent_living.gd")
const IsleHousekeepingScript = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")

class FakeReadyClient extends IsleMaiBotClientScript:
	func is_ready() -> bool:
		return state == ConnState.READY and not connection_id.is_empty()

var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String, detail: Variant = null) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		printerr("  [FAIL] %s%s" % [msg, "" if detail == null else (" | " + str(detail))])


func _init() -> void:
	call_deferred("_run")


func _find_open_grass_cell(tm: IsleTileMapScript, avoid_home: Vector2i, min_dist: int = 12) -> Vector2i:
	var po := tm.get_plaza_origin()
	for cz in range(20, IsleTileMapScript.HEIGHT - 20):
		for cx in range(18, IsleTileMapScript.WIDTH - 18):
			if abs(cx - po.x) < 12 and abs(cz - po.y) < 12:
				continue
			if avoid_home.x >= 0 and absi(cx - avoid_home.x) + absi(cz - avoid_home.y) < min_dist:
				continue
			if tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS \
				and tm.get_path(cx, cz) == IsleTileMapScript.PathKind.NONE \
				and tm.get_any_placement_at(cx, cz).is_empty() \
				and not tm.is_boundary_ridge(cx, cz) \
				and not tm.is_gatehouse_cell(cx, cz) \
				and not tm.is_plaza_curb_clearance_cell(cx, cz) \
				and not tm.is_building_doorway_or_apron_cell(cx, cz) \
				and not tm.is_bridge_cell(cx, cz) \
				and tm.get_ramp_at(cx, cz).is_empty():
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _run() -> void:
	print("=== MaiValley r34 Gameplay, Ecology, Silence & Pocket Drop Verification ===")
	var tmp_root := "user://isle_r34_check_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var k := IsleKernelScript.new()
	root.add_child(k)
	var bres := k.boot(null, PackedStringArray(["--isle-slot=r34_c", "--no-startup-save-select", "--no-resident-gateway"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "0.1 Kernel boots cleanly", bres)
	await process_frame
	if k.onboarding.phase == "checkin":
		k.ui_root.onboarding_ui.chosen_lake = false
		k._on_checkin_completed("麦麦", "clover", "north", 0)
		k.ui_root.dialogue.close_dialogue()
		if k.villagers.cabin_pending:
			k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		k.teleport_player_to_cell(k._get_initial_spawn_cell())
		await process_frame
	k.ui_root.close_all_modals(true)
	k._startup_select_mode = false
	_assert(IsleSaveScript.CURRENT_VERSION == 9, "0.2 IsleSave.CURRENT_VERSION == 9", IsleSaveScript.CURRENT_VERSION)
	_assert(k.session._modules.size() == 34, "0.3 IsleSession persisted modules count is 34 (v9 residents+homes)", k.session._modules.size())

	await _test_item_10_agent_silence(k)
	_test_item_11_ornamental_and_auto_farming(k)
	_test_item_12_pocket_outside_drop(k)
	_test_item_13_ambient_flora_shovel(k)
	_test_item_14_wet_soil_and_rain_watering(k)
	_test_item_15_ladder_retirement(k)

	k.queue_free()
	await process_frame
	print("=== r34 Worktree C Results: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _test_item_10_agent_silence(k: IsleKernelScript) -> void:
	print("-- Item 10: Offline Agent Silence --")
	var comp: Variant = k.maibot_companion
	_assert(comp != null, "10.1 maibot_companion exists")
	comp.proactive_cooldown_sec = 0.0
	comp.proactive_after_chat_quiet_sec = 0.0
	comp._last_proactive_sec = -999.0
	comp._last_chat_activity_sec = -999.0
	comp.client.state = IsleMaiBotClientScript.ConnState.DISCONNECTED
	k.player_actor.clear_pixel_bubble()
	var msgs_before: int = comp.get_messages().size()
	var unread_before: int = comp.unread_count
	var serial_before: int = int(k.villagers.life.serial)
	k.villagers.life.record(k, "fish", "离线在河边钓起一条鲫鱼", {}, ["clover"])
	var serial_after_off: int = int(k.villagers.life.serial)
	comp._poll_real_island_moments()
	_assert(not comp.has_live_agent_connection(), "10.2 Disconnected companion reports has_live_agent_connection() == false")
	_assert(serial_after_off > serial_before, "10.2b Offline life event actually recorded (manager_only=%s)" % str(k.villagers.manager_only))
	_assert(comp.get_messages().size() == msgs_before and comp.unread_count == unread_before, "10.3 Offline life event emits 0 moment messages and 0 unread bumps")
	_assert(k.player_actor.active_bubble_info.is_empty(), "10.4 Offline life event shows 0 unprompted dialogue text bubbles")
	_assert(comp._last_seen_life_serial == int(k.villagers.life.serial), "10.5 Offline poll advances _last_seen_life_serial silently")

	# Connected MaiBot client restores moment emission
	var orig_cli: Variant = comp.client
	var fake_cli := FakeReadyClient.new()
	fake_cli.state = IsleMaiBotClientScript.ConnState.READY
	fake_cli.connection_id = "r34-test-conn"
	comp.client = fake_cli
	_assert(comp.has_live_agent_connection(), "10.6 Connected MaiBot client reports has_live_agent_connection() == true")
	k.villagers.life.record(k, "fish", "连线后在海边钓到一条红鲷鱼", {}, ["clover"])
	comp._poll_real_island_moments()
	_assert(comp.get_messages().size() == msgs_before + 1, "10.7 Connected MaiBot emits proactive moment cleanly", {"msgs": comp.get_messages().size(), "before": msgs_before, "serial": k.villagers.life.serial, "seen": comp._last_seen_life_serial, "phase": k.onboarding.phase, "mgr_only": k.villagers.manager_only, "startup": k._startup_select_mode, "proactive": comp.proactive_enabled})
	comp.client = orig_cli
	k.player_actor.clear_pixel_bubble()

	# Resident gateway online for bound resident also enables live connection
	var gw: Variant = k.resident_gateway
	var cd_c := {"id": 91}
	var creds_c: Dictionary = gw.issue_credential("clover")
	var auth_c: Dictionary = gw._handle_authenticate(cd_c, {"char_id": "clover", "token": String(creds_c.get("token", "")), "lease_ttl_ms": 60000}, Time.get_ticks_msec())
	_assert(bool(auth_c.get("ok", false)) and comp.has_live_agent_connection(), "10.8 Online Resident Gateway AI enables has_live_agent_connection()", auth_c)

	# IsleAgentLiving: offline listener NEVER speaks text lines (pixel emote only!)
	if k.autonomy != null:
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 30.0)
	var mgr: ValleyResidentActor = k.world_props.get_npc_actor("starter_uchi")
	_assert(mgr != null, "10.9 Manager actor present for living talk check")
	if mgr != null:
		mgr.visible = true
		var prev_pc_proc := k.player_controller.is_processing()
		k.player_controller.set_process(false)
		var orig_p: Vector3 = k.player_actor.global_position
		var orig_anc: Vector3 = k.player_actor.current_anchor_pos
		var beside_mgr: Vector3 = mgr.global_position + Vector3.RIGHT
		k.player_actor.current_anchor_pos = beside_mgr
		k.player_actor.global_position = beside_mgr
		mgr.clear_pixel_bubble()
		var t_res := IsleAgentLivingScript.talk(k, "clover", {"text": "衣服可以试穿吗？"})
		_assert(bool(t_res.get("ok", false)) and not t_res.has("reply") and not String(t_res.get("reply_emote", "")).is_empty(), "10.10 Offline manager talk() emits reply_emote only, never fallback text reply", t_res)
		IsleAgentLivingScript.show_turn(k, t_res)
		await create_timer(1.7).timeout
		_assert(String(mgr.active_bubble_info.get("full_text", "")) == "" and not String(mgr.active_bubble_info.get("emote", "")).is_empty(), "10.11 Offline manager show_turn() renders silent pixel emote with empty text", {"bub": mgr.active_bubble_info, "can_talk": IsleAgentLivingScript.can_talk(k), "blocked": k.hero_life.blocked(k)})
		k.player_actor.current_anchor_pos = orig_anc
		k.player_actor.global_position = orig_p
		k.player_controller.set_process(prev_pc_proc)
	gw.revoke_resident("clover")
	_assert(not comp.has_live_agent_connection(), "10.12 Revoking gateway returns companion to offline silence")

	# 10.13 Late/in-flight async reply arriving AFTER disconnect or bound-resident mismatch is dropped cleanly!
	comp.client.state = IsleMaiBotClientScript.ConnState.DISCONNECTED
	k.player_actor.clear_pixel_bubble()
	var msgs_pre_late: int = comp.get_messages().size()
	comp._on_client_command_received({
		"id": "late_cmd_1",
		"type": "reply",
		"message_id": "late_msg_1",
		"parts": [{"type": "text", "text": "断连后迟到的回复"}],
	})
	_assert(
		comp.get_messages().size() == msgs_pre_late and k.player_actor.active_bubble_info.is_empty(),
		"10.13a Late reply arriving after disconnect is dropped with zero message & zero bubble"
	)
	var late_cli := FakeReadyClient.new()
	late_cli.state = IsleMaiBotClientScript.ConnState.READY
	late_cli.connection_id = "active-conn-2"
	var saved_c2: Variant = comp.client
	comp.client = late_cli
	comp._on_client_command_received({
		"id": "late_cmd_2",
		"type": "reply",
		"message_id": "late_msg_2",
		"connection_id": "stale-conn-1",
		"parts": [{"type": "text", "text": "旧连接迟到回复"}],
	})
	comp._on_client_command_received({
		"id": "late_cmd_3",
		"type": "reply",
		"message_id": "late_msg_3",
		"resident_id": "starter_uchi",
		"parts": [{"type": "text", "text": "错误居民回复"}],
	})
	_assert(
		comp.get_messages().size() == msgs_pre_late and k.player_actor.active_bubble_info.is_empty(),
		"10.13b Stale connection_id or mismatched resident_id reply is dropped cleanly"
	)
	# 10.14 Switching bound_resident_id resets presenter and clears owned bubble on old resident
	comp._apply_presenter_reply("连线中的一句对话")
	_assert(not k.player_actor.active_bubble_info.is_empty(), "10.14a Connected presenter displays reply bubble on bound resident")
	comp.set_bound_resident("starter_uchi")
	_assert(k.player_actor.active_bubble_info.is_empty(), "10.14b Switching bound_resident_id resets presenter and clears old resident bubble")
	comp.set_bound_resident("clover")
	comp.client = saved_c2


func _test_item_11_ornamental_and_auto_farming(k: IsleKernelScript) -> void:
	print("-- Item 11: Delete Ornamental & Autonomous Flora/Crop Rules --")
	k.pockets.unequip()
	var c_flw := _find_open_grass_cell(k.tile_map, k.onboarding.player_tent_cell, 14)
	var c_crop := Vector2i(c_flw.x + 1, c_flw.y)
	_assert(c_flw.x >= 0, "11.1 Found open grass cells for flower & crop")

	# Plant a real Mendelian flower and a mature crop with legacy meta.ornamental = true
	var flw_res: Dictionary = k.flora_genetics.plant_flower_from_item("flower_rose_red", c_flw, k.tile_map, k.db, 100, {})
	var flw_pid := String(flw_res.get("placement_id", ""))
	if not flw_pid.is_empty() and k.tile_map.placements.has(flw_pid):
		var flw_upd := (k.tile_map.placements[flw_pid] as Dictionary).duplicate(true)
		var flw_md: Dictionary = (flw_upd.get("meta", {}) as Dictionary).duplicate(true)
		flw_md["ornamental"] = true
		flw_upd["meta"] = flw_md
		k.tile_map.update_placement(flw_pid, flw_upd)
	k.tile_map.add_placement({
		"id": "r34_test_crop_player", "kind": "crop", "item_id": "start_tomato",
		"cx": c_crop.x, "cz": c_crop.y, "w": 1, "h": 1, "blocking": false,
		"meta": {"crop_type": "tomato", "produce_id": "crop_tomato", "stage": 3, "yield_count": 2, "watered_days": 1, "ornamental": true},
	})

	var ret_op := k.toggle_plant_ornamental_op(c_crop)
	_assert(not bool(ret_op.get("ok", true)) and String(ret_op.get("reason", "")) == "ornamental_retired", "11.2 toggle_plant_ornamental_op returns retired no-op", ret_op)

	var flw_acts := k._build_outdoor_ground_actions(k.tile_map, k.tile_map.get_ground_placement_at(c_flw.x, c_flw.y), c_flw)
	var crop_acts := k._build_outdoor_ground_actions(k.tile_map, k.tile_map.get_ground_placement_at(c_crop.x, c_crop.y), c_crop)
	_assert(flw_acts.is_empty(), "11.3 Bare-handed flower exposes zero toggle_ornamental or clutter actions", flw_acts)
	_assert(crop_acts.size() == 1 and String(crop_acts[0].get("kind", "")) == "harvest_crop", "11.4 Bare-handed legacy-ornamental mature crop is clean 1-click harvest_crop", crop_acts)

	# Player crop outside home auto-garden is NEVER auto-harvested by Clover!
	var p_crop := k.tile_map.placements["r34_test_crop_player"] as Dictionary
	k.villagers.life.fullness = 80.0
	_assert(not IsleHousekeepingScript.can_auto_harvest_crop(k, p_crop), "11.5 Player-planted distant crop is NOT eligible for autonomous harvest")
	var tgts_p := k.hero_life.targets(k, 40)
	var has_flower_tgt := false
	var has_player_crop_tgt := false
	for tv in tgts_p:
		var td := tv as Dictionary
		if String(td.get("pid", "")) == flw_pid:
			has_flower_tgt = true
		if String(td.get("pid", "")) == "r34_test_crop_player":
			has_player_crop_tgt = true
	_assert(not has_flower_tgt, "11.6 Autonomous hero_life.targets() NEVER targets flowers for picking/harvesting")
	_assert(not has_player_crop_tgt, "11.7 Autonomous hero_life.targets() skips player-planted mature crop outside auto-garden")

	# Legacy ornamental crop still harvests cleanly via farming.harvest_crop_at(..., true)
	var hv_leg := k.farming.harvest_crop_at(c_crop, k.tile_map, k.pockets, null, true, false)
	_assert(bool(hv_leg.get("ok", false)) and String(hv_leg.get("produce_id", "")) == "crop_tomato", "11.8 Legacy meta.ornamental=true crop harvests cleanly", hv_leg)

	# Autonomous House.plant stamps auto_plot=true & obeys stock/hunger rules!
	var auto_cell := _find_open_grass_cell(k.tile_map, Vector2i(-1, -1), 0)
	k.teleport_player_to_cell(Vector2i(auto_cell.x, auto_cell.y + 1))
	k.pockets.add_item("start_wheat", 1)
	var seed_slot := -1
	for i in range(k.pockets.capacity):
		if String(k.pockets.get_slot(i).get("id", "")) == "start_wheat":
			seed_slot = i; break
	var p_plan := {"cell": auto_cell, "stand": Vector2i(auto_cell.x, auto_cell.y + 1), "seed": {"slot": seed_slot, "id": "start_wheat", "item": k.pockets.get_slot(seed_slot).duplicate(true)}}
	var hp_res := IsleHousekeepingScript.plant(k, p_plan)
	_assert(bool(hp_res.get("ok", false)), "11.9 IsleHousekeeping.plant succeeds", hp_res)
	var ap_pid := String(hp_res.get("placement_id", ""))
	var ap_rec := (k.tile_map.placements.get(ap_pid, {}) as Dictionary).duplicate(true)
	var ap_md: Dictionary = (ap_rec.get("meta", {}) as Dictionary).duplicate(true)
	_assert(bool(ap_md.get("auto_plot", false)), "11.10 IsleHousekeeping.plant stamps auto_plot=true in crop meta")

	# Mature auto_plot crop: eligible when stock < reserve, skipped when pantry stocked & full, re-enabled when hungry!
	ap_md["stage"] = 3
	ap_rec["meta"] = ap_md
	k.tile_map.update_placement(ap_pid, ap_rec)
	k.villagers.life.fullness = 85.0
	_assert(IsleHousekeepingScript.can_auto_harvest_crop(k, k.tile_map.placements[ap_pid]), "11.11 Mature auto_plot crop eligible when stock below reserve")
	k.home.fridge_items.append({"id": "crop_wheat", "qty": 6, "meta": {}})
	_assert(not IsleHousekeepingScript.can_auto_harvest_crop(k, k.tile_map.placements[ap_pid]), "11.12 Mature auto_plot crop skipped when fridge+pockets >= reserve and not hungry")
	k.villagers.life.fullness = 20.0
	_assert(IsleHousekeepingScript.can_auto_harvest_crop(k, k.tile_map.placements[ap_pid]), "11.13 Mature auto_plot crop re-enabled when Clover is hungry")
	k.villagers.life.fullness = 80.0
	k.home.fridge_items.clear()

	# 11.14 Arrival-time re-check in hero_life.work(): if fridge refills mid-walk before arrival, cancels without harvesting!
	k.home.fridge_items.append({"id": "crop_wheat", "qty": 8, "meta": {}})
	k.teleport_player_to_cell(Vector2i(auto_cell.x, auto_cell.y + 1))
	var work_cancel := k.hero_life.work(k, ap_pid, true, "harvest_crop")
	var stg_still: int = int(((k.tile_map.placements[ap_pid] as Dictionary).get("meta", {}) as Dictionary).get("stage", 0))
	_assert(
		not bool(work_cancel.get("ok", true)) and String(work_cancel.get("reason", "")) == "not_auto_harvestable" and stg_still == 3,
		"11.14 hero_life.work() re-checks can_auto_harvest_crop on arrival and aborts cleanly when fridge was refilled",
		{"res": work_cancel, "stage": stg_still}
	)
	k.home.fridge_items.clear()


func _test_item_12_pocket_outside_drop(k: IsleKernelScript) -> void:
	print("-- Item 12: Pocket Drag-Outside-Panel Drop --")
	var pm: IslePocketModal = IslePocketModalScript.new()
	pm.size = Vector2(1320.0, 828.0)
	root.add_child(pm)
	pm.setup(k.db, k.pockets, k.wallet, k.onboarding, null)
	pm.open_modal()
	pm._compute_layout()

	var emitted: Array[Dictionary] = []
	pm.action_requested.connect(func(act: String, sidx: int, extra: Dictionary) -> void:
		emitted.append({"action": act, "slot": sidx, "extra": extra})
	)

	pm.set_anchors_preset(Control.PRESET_TOP_LEFT)
	pm.size = Vector2(440, 276)
	for capacity in [20, 30, 40]:
		k.pockets.setup(k.db, capacity)
		pm._compute_layout()
		var panel := pm._panel_rect
		var fits := Rect2(Vector2.ZERO, pm.size).encloses(panel) and panel.encloses(pm._close_btn.get_rect()) and panel.encloses(pm._sort_btn.get_rect())
		for slot in pm._slot_rects:
			fits = fits and panel.encloses(slot) and not slot.intersects(pm._bells_bar_rect) and not slot.intersects(pm._close_btn.get_rect())
		_assert(fits and pm._slot_rects.size() == capacity, "440x276 pocket fits %d slots and controls" % capacity)
	k.pockets.add_item("fruit_apple", 8)
	pm._open_slot_popover(0)
	var send := func(pt: Vector2, down: bool, canceled: bool = false) -> void:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = pt
		ev.pressed = down
		ev.canceled = canceled
		pm._gui_input(ev)
	var drop_pt: Vector2 = pm._popover_btn_rects.back().get_center()
	send.call(drop_pt, true)
	_assert(emitted.is_empty() and pm._popover_open, "press alone does not drop an item")
	send.call(pm._popover_btn_rects[0].get_center(), false)
	_assert(emitted.is_empty() and pm._popover_open, "release on a different action cancels")
	send.call(drop_pt, true)
	send.call(drop_pt, false, true)
	_assert(emitted.is_empty() and pm._popover_open, "canceled pointer leaves item intact")
	send.call(drop_pt, true)
	send.call(drop_pt, false)
	_assert(emitted.size() == 1 and emitted[0].action == "drop", "matching release emits one drop", emitted)
	emitted.clear()
	pm._open_split_popover(0)
	var plus: Vector2 = pm._split_btn_rects.plus.get_center()
	var confirm: Vector2 = pm._split_btn_rects.confirm.get_center()
	send.call(plus, true)
	send.call(plus, false)
	send.call(confirm, true)
	send.call(plus, false)
	_assert(pm._split_qty == 5 and emitted.is_empty(), "leaving confirm preserves the split amount")
	send.call(confirm, true)
	send.call(confirm, false)
	_assert(emitted.size() == 1 and emitted[0].action == "split_slot" and emitted[0].extra.qty == 5, "split confirms once at the chosen quantity", emitted)
	emitted.clear()
	var purse := pm._bells_bar_rect.get_center()
	send.call(purse, true)
	send.call(purse, false)
	_assert(pm._bells_pop_open, "matching purse release opens money bag menu")
	pm._close_popovers()
	pm.size = Vector2(1320, 828)

	# Prepare test slots: normal wood, locked stone, key item harbor_pass
	k.pockets.reset_fresh(20)
	k.pockets.add_item("wood_normal", 2) # slot 0
	k.pockets.add_item("stone", 1, -1, "", {"locked": true}) # slot 1
	k.pockets.add_item("harbor_pass", 1) # slot 2
	pm.refresh()

	var s0_center := pm._slot_rects[0].get_center()
	var margin_pt := Vector2(pm._panel_rect.end.x + 5.0, pm._panel_rect.get_center().y) # inside 10px buffer!
	var outside_pt := Vector2(pm._panel_rect.end.x + 48.0, pm._panel_rect.get_center().y)

	# Helper to simulate drag from slot_idx -> release_pt
	var do_drag := func(sidx: int, dst_pt: Vector2) -> Dictionary:
		emitted.clear()
		var start_pt := pm._slot_rects[sidx].get_center()
		var dn := InputEventMouseButton.new()
		dn.button_index = MOUSE_BUTTON_LEFT; dn.pressed = true; dn.position = start_pt
		pm._gui_input(dn)
		var mv := InputEventMouseMotion.new()
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT; mv.position = dst_pt
		pm._gui_input(mv)
		var state := pm._resolve_outside_drop_state(sidx, dst_pt)
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT; up.pressed = false; up.position = dst_pt
		pm._gui_input(up)
		return state

	# 1. Within 10px margin around panel -> safe no-op!
	var st_margin: Dictionary = do_drag.call(0, margin_pt)
	_assert(st_margin.is_empty() and emitted.is_empty(), "12.1 Release inside 10px panel safety buffer does NOT drop", {"st": st_margin, "em": emitted})

	# 2. Outside panel on Main Island -> drop with keep_open=true!
	pm.on_harbor_mode = false; pm.in_harbor_interior = false; pm.in_interior = false; pm.is_swimming = false
	var st_drop: Dictionary = do_drag.call(0, outside_pt)
	_assert(String(st_drop.get("mode", "")) == "drop" and String(st_drop.get("badge", "")) == "松开放下", "12.2 Outside drag on island resolves to drop / 松开放下", st_drop)
	_assert(emitted.size() == 1 and String(emitted[0]["action"]) == "drop" and bool((emitted[0]["extra"] as Dictionary).get("keep_open", false)), "12.3 Releasing outside emits drop with keep_open=true", emitted)

	# Execute via real kernel._on_pocket_action("drop") and verify item drops on ground while pocket stays open!
	var drop_cell := _find_open_grass_cell(k.tile_map, k.onboarding.player_tent_cell, 10)
	k.teleport_player_to_cell(drop_cell)
	var wood_before := k.pockets.count_item("wood_normal")
	k._on_pocket_action("drop", 0, {"keep_open": true})
	_assert(k.pockets.count_item("wood_normal") == 0 and wood_before == 2 and pm.is_open, "12.4 Kernel drops item to island ground while keeping pocket modal open", {"after": k.pockets.count_item("wood_normal"), "before": wood_before, "val_errs": k.session.validate_all_modules()})

	# 3. Locked item -> blocked + toast, item untouched!
	var st_lock: Dictionary = do_drag.call(1, outside_pt)
	_assert(String(st_lock.get("mode", "")) == "blocked" and String(st_lock.get("badge", "")) == "已锁定", "12.5 Locked item resolves to blocked / 已锁定", st_lock)
	_assert(emitted.size() == 1 and String(emitted[0]["action"]) == "drop_blocked_toast" and k.pockets.count_item("stone") == 1, "12.6 Locked item emits drop_blocked_toast without dropping", emitted)

	# 4. Key item (harbor_pass) -> blocked!
	var st_key: Dictionary = do_drag.call(2, outside_pt)
	_assert(String(st_key.get("mode", "")) == "blocked" and String(st_key.get("badge", "")) == "不可丢出" and emitted.size() == 1 and String(emitted[0]["action"]) == "drop_blocked_toast", "12.7 Key item harbor_pass blocked on outside drag", {"st": st_key, "em": emitted})

	# 5. Indoors & Swimming -> blocked!
	k.pockets.add_item("fruit_apple", 1) # slot 0 (freed)
	pm.refresh()
	pm.in_interior = true
	var st_in: Dictionary = do_drag.call(0, outside_pt)
	_assert(String(st_in.get("mode", "")) == "blocked" and String(st_in.get("badge", "")) == "室内不可丢" and emitted.size() == 1 and String(emitted[0]["action"]) == "drop_blocked_toast", "12.8 Indoor outside drag blocked cleanly", st_in)
	pm.in_interior = false; pm.is_swimming = true
	var st_sw: Dictionary = do_drag.call(0, outside_pt)
	_assert(String(st_sw.get("mode", "")) == "blocked" and String(st_sw.get("badge", "")) == "海面不可丢", "12.9 Swimming outside drag blocked cleanly", st_sw)

	# 6. Harbor outdoors -> harbor_drop with keep_open=true; Harbor indoors -> blocked!
	pm.is_swimming = false; pm.on_harbor_mode = true; pm.in_harbor_interior = false
	var st_hb: Dictionary = do_drag.call(0, outside_pt)
	_assert(String(st_hb.get("mode", "")) == "harbor_drop" and String(st_hb.get("badge", "")) == "松开分享", "12.10 Harbor outdoors resolves to harbor_drop / 松开分享", st_hb)
	_assert(emitted.size() == 1 and String(emitted[0]["action"]) == "harbor_drop" and bool((emitted[0]["extra"] as Dictionary).get("keep_open", false)), "12.11 Harbor outdoors emits harbor_drop with keep_open=true", emitted)
	pm.in_harbor_interior = true
	var st_hbi: Dictionary = do_drag.call(0, outside_pt)
	_assert(String(st_hbi.get("mode", "")) == "blocked" and String(st_hbi.get("badge", "")) == "室内不可放", "12.12 Harbor indoors blocks outside drop", st_hbi)

	# 7. Hardening: protected & keepsake meta flags blocked in BOTH UI & kernel drop_from_pocket!
	pm.on_harbor_mode = false; pm.in_harbor_interior = false; pm.in_interior = false; pm.is_swimming = false
	k.pockets.reset_fresh(20)
	k.pockets.add_item("wood_normal", 1, -1, "", {"protected": true}) # slot 0
	k.pockets.add_item("stone", 1, -1, "", {"keepsake": true}) # slot 1
	k.pockets.add_item("tool_shovel", 1) # slot 2
	k.pockets.equip_slot(2)
	pm.refresh()
	var st_prot: Dictionary = do_drag.call(0, outside_pt)
	var st_keep: Dictionary = do_drag.call(1, outside_pt)
	var kr_prot := k.trees.drop_from_pocket(0, drop_cell, Vector2i(0, 1))
	var kr_keep := k.trees.drop_from_pocket(1, drop_cell, Vector2i(0, 1))
	_assert(
		String(st_prot.get("mode", "")) == "blocked" and String(st_keep.get("mode", "")) == "blocked"
		and not bool(kr_prot.get("ok", true)) and String(kr_prot.get("reason", "")) == "item_protected"
		and not bool(kr_keep.get("ok", true)) and String(kr_keep.get("reason", "")) == "item_protected"
		and k.pockets.count_item("wood_normal") == 1 and k.pockets.count_item("stone") == 1,
		"12.13 protected & keepsake slots are blocked in both UI drag-outside and kernel drop_from_pocket",
		{"prot": kr_prot, "keep": kr_keep}
	)

	# 8. Hardening: Mid-drag slot fingerprint verification cancels drop if inventory changes mid-drag!
	k.pockets.add_item("fruit_apple", 2) # slot 3
	pm.refresh()
	emitted.clear()
	var start_s3 := pm._slot_rects[3].get_center()
	var dn_fp := InputEventMouseButton.new()
	dn_fp.button_index = MOUSE_BUTTON_LEFT; dn_fp.pressed = true; dn_fp.position = start_s3
	pm._gui_input(dn_fp)
	var mv_fp := InputEventMouseMotion.new()
	mv_fp.button_mask = MOUSE_BUTTON_MASK_LEFT; mv_fp.position = outside_pt
	pm._gui_input(mv_fp)
	# Mutate slot 3 mid-drag (e.g. inventory sorted or replaced) BEFORE mouse release!
	k.pockets.slots[3] = {"id": "fruit_peach", "qty": 1, "durability": 0, "variant": "", "meta": {}}
	var up_fp := InputEventMouseButton.new()
	up_fp.button_index = MOUSE_BUTTON_LEFT; up_fp.pressed = false; up_fp.position = outside_pt
	pm._gui_input(up_fp)
	_assert(
		emitted.is_empty() and k.pockets.count_item("fruit_peach") == 1,
		"12.14 Mid-drag slot change fails fingerprint check and cancels drop without dropping wrong item",
		emitted
	)

	# 9. Hardening: Dropping an equipped tool clears equipped_slot cleanly; failed drop leaves state intact!
	var eq_drop_cell := _find_open_grass_cell(k.tile_map, k.onboarding.player_tent_cell, 12)
	k.teleport_player_to_cell(eq_drop_cell)
	k._on_pocket_action("drop", 2, {"keep_open": true})
	_assert(
		k.pockets.equipped_slot == -1 and k.pockets.get_slot(2).is_empty(),
		"12.15 Dropping equipped tool clears equipped_slot safely"
	)

	# Surrounded by blocked placements -> drop fails atomically without altering pocket qty or equipped_slot!
	k.pockets.add_item("tool_net", 1) # slot 2
	k.pockets.equip_slot(2)
	var blk_c := _find_open_grass_cell(k.tile_map, k.onboarding.player_tent_cell, 15)
	var blk_pids: Array[String] = []
	for dz_b in range(-2, 3):
		for dx_b in range(-2, 3):
			var bc := Vector2i(blk_c.x + dx_b, blk_c.y + dz_b)
			if k.tile_map.in_bounds(bc.x, bc.y) and k.tile_map.get_any_placement_at(bc.x, bc.y).is_empty():
				var bpid := "r34_blk_%d_%d" % [bc.x, bc.y]
				if k.tile_map.add_placement({"id": bpid, "kind": "hole", "cx": bc.x, "cz": bc.y, "w": 1, "h": 1, "blocking": false}):
					blk_pids.append(bpid)
	var fail_drop := k.trees.drop_from_pocket(2, blk_c, Vector2i(0, 1))
	for bpid_r in blk_pids:
		k.tile_map.remove_placement(bpid_r)
	_assert(
		not bool(fail_drop.get("ok", true))
		and String(fail_drop.get("reason", "")) == "no_space_around"
		and k.pockets.count_item("tool_net") == 1
		and k.pockets.equipped_slot == 2,
		"12.16 Failed drop when surrounded leaves pocket quantity and equipped_slot completely intact",
		fail_drop
	)

	pm.queue_free()
	var _s0_keep := s0_center # keep static warning silent


func _test_item_13_ambient_flora_shovel(k: IsleKernelScript) -> void:
	print("-- Item 13: Shovel Ambient Flora First, Then Dig Hole --")
	var tm := k.tile_map
	var season_s := k.clock.get_season_id()
	# Find an acre with >= 2 ambient flora cells so we can verify zero-shift stability!
	var target_acre := Vector2i(-1, -1)
	var before_map: Dictionary = {}
	var target_cell := Vector2i(-1, -1)
	var target_idx := -1
	var target_entry: Dictionary = {}
	for az in range(1, IsleTileMapScript.ACRES_Z - 1):
		for ax in range(1, IsleTileMapScript.ACRES_X - 1):
			var fm := IsleWorldPropsScript.collect_acre_ambient_flora(tm, ax, az, season_s, k.rocks_dig.cleared_ambient_flora)
			if fm.size() >= 2:
				for fk in fm.keys():
					var fd := fm[fk] as Dictionary
					var fc: Vector2i = fd["cell"] as Vector2i
					if tm.get_ground(fc.x, fc.y) == IsleTileMapScript.Ground.GRASS \
						and tm.get_any_placement_at(fc.x, fc.y).is_empty() \
						and not tm.is_boundary_ridge(fc.x, fc.y) \
						and not tm.is_plaza_curb_clearance_cell(fc.x, fc.y) \
						and not tm.is_building_doorway_or_apron_cell(fc.x, fc.y):
						target_acre = Vector2i(ax, az)
						before_map = fm
						target_idx = int(fk)
						target_cell = fc
						target_entry = fd
						break
			if target_cell.x >= 0:
				break
		if target_cell.x >= 0:
			break
	_assert(target_cell.x >= 0, "13.1 Found grass ambient flora cell in multi-flora acre")
	var exp_iid := String(target_entry.get("harvest_item_id", ""))
	_assert(k.db.has_item(exp_iid), "13.2 Mapped ambient flora harvest item exists in ContentDB", exp_iid)

	# Without shovel: resolve_world_actions does NOT offer shovel_cell
	k.pockets.reset_fresh(20)
	k.pockets.add_item("tool_shovel", 1)
	k.pockets.unequip()
	var hit_af := {"ok": true, "indoor": false, "cell": target_cell, "pos": tm.cell_center_world(target_cell.x, target_cell.y)}
	var acts_bare := k.resolve_world_actions(hit_af, false)
	var bare_has_shovel := false
	for a_v in acts_bare:
		if String((a_v as Dictionary).get("kind", "")) == "shovel_cell":
			bare_has_shovel = true
	_assert(not bare_has_shovel, "13.3 Ambient flora exposes zero shovel_cell action when bare-handed", acts_bare)

	# With shovel: single-action direct shovel_cell with flora label!
	k.pockets.equip_slot(0)
	var acts_sh := k.resolve_world_actions(hit_af, false)
	_assert(acts_sh.size() == 1 and String(acts_sh[0].get("kind", "")) == "shovel_cell" and String(acts_sh[0].get("icon", "")) == "leaf", "13.4 Holding shovel offers single-click ambient flora clear action", acts_sh)

	# Full pocket guard: must fail cleanly without clearing!
	for _fi in range(19):
		k.pockets.add_item("tool_rod", 1)
	_assert(k.pockets.count_free_slots() == 0, "13.5 Pocket filled for full-pocket guard")
	var full_r := k.rocks_dig.shovel_interact(target_cell, tm, k.pockets, k.stamina, k.wallet, k.db, k.nook_miles, k.gyroids, season_s)
	_assert(not bool(full_r.get("ok", true)) and String(full_r.get("reason", "")) == "pocket_full" and not k.rocks_dig.cleared_ambient_flora.has(target_idx), "13.6 Full pocket refuses to clear ambient flora", full_r)

	# Free space -> 1st shovel clears & harvests without digging hole, and zero shift in other acre flora!
	k.pockets.remove_slot(1, 1)
	var before_count := k.pockets.count_item(exp_iid)
	var sh1 := k.rocks_dig.shovel_interact(target_cell, tm, k.pockets, k.stamina, k.wallet, k.db, k.nook_miles, k.gyroids, season_s)
	_assert(bool(sh1.get("ok", false)) and String(sh1.get("action", "")) == "cleared_ambient_flora" and String(sh1.get("item_id", "")) == exp_iid, "13.7 1st shovel clears & harvests ambient flora", sh1)
	_assert(k.pockets.count_item(exp_iid) == before_count + 1, "13.8 Harvested flora item added to pockets")
	_assert(tm.get_any_placement_at(target_cell.x, target_cell.y).is_empty(), "13.9 1st shovel does NOT dig a hole yet")
	var after_clear_map := IsleWorldPropsScript.collect_acre_ambient_flora(tm, target_acre.x, target_acre.y, season_s, k.rocks_dig.cleared_ambient_flora)
	var no_shift_1 := (after_clear_map.size() == before_map.size() - 1) and not after_clear_map.has(target_idx)
	for ak in after_clear_map.keys():
		if not before_map.has(ak):
			no_shift_1 = false
	_assert(no_shift_1, "13.10 Zero-shift invariant: clearing 1 tuft never shifts placed<14 quota to pop a new tuft")

	# 2nd shovel on SAME grass cell digs hole AND still preserves zero-shift invariant!
	var sh2 := k.rocks_dig.shovel_interact(target_cell, tm, k.pockets, k.stamina, k.wallet, k.db, k.nook_miles, k.gyroids, season_s)
	_assert(bool(sh2.get("ok", false)) and String(sh2.get("action", "")) == "dug_hole" and String(tm.get_ground_placement_at(target_cell.x, target_cell.y).get("kind", "")) == "hole", "13.11 2nd shovel on cleared grass cell digs hole", sh2)
	var after_hole_map := IsleWorldPropsScript.collect_acre_ambient_flora(tm, target_acre.x, target_acre.y, season_s, k.rocks_dig.cleared_ambient_flora)
	var no_shift_2 := (after_hole_map.size() == after_clear_map.size())
	for ak in after_hole_map.keys():
		if not after_clear_map.has(ak):
			no_shift_2 = false
	_assert(no_shift_2, "13.12 Zero-shift invariant holds after digging hole on cleared cell")

	# Save/load round-trip persistence in IsleRocksAndDig
	var rd_dict := k.rocks_dig.to_dict()
	var rd_copy := IsleRocksAndDigScript.new()
	rd_copy.from_dict(rd_dict)
	_assert(rd_copy.cleared_ambient_flora.has(target_idx) and rd_copy.ambient_flora_revision > 0, "13.13 IsleRocksAndDig to_dict/from_dict persists cleared_ambient_flora", rd_dict.get("cleared_ambient_flora", []))

	# Mystery Tour cleared override does NOT pollute Main Island rocks_dig.cleared_ambient_flora!
	var other_idx := -1
	var other_cell := Vector2i(-1, -1)
	for ak in after_hole_map.keys():
		other_idx = int(ak)
		other_cell = (after_hole_map[ak] as Dictionary)["cell"] as Vector2i
		break
	var tour_cleared := {}
	k.pockets.remove_slot(2, 1)
	var sh_tour := k.rocks_dig.shovel_interact(other_cell, tm, k.pockets, k.stamina, k.wallet, k.db, k.nook_miles, k.gyroids, season_s, tour_cleared)
	_assert(bool(sh_tour.get("ok", false)) and tour_cleared.has(other_idx) and not k.rocks_dig.cleared_ambient_flora.has(other_idx), "13.14 Mystery Tour cleared override never pollutes Main Island cleared_ambient_flora")

	# Harbor protection: query_ambient_flora_at_cell returns empty on Harbor maps
	var hb_res := IsleHarborGenScript.generate_harbor_map(k.db)
	var hb_map: IsleTileMapScript = hb_res["tile_map"] as IsleTileMapScript
	var hb_any := false
	for hz in range(20, 90):
		for hx in range(20, 90):
			if not IsleWorldPropsScript.query_ambient_flora_at_cell(hb_map, hx, hz, "summer", {}).is_empty():
				hb_any = true
				break
		if hb_any:
			break
	_assert(not hb_any, "13.15 Harbor map disables ambient flora shovel queries cleanly")

	# Real placements ALWAYS take priority over ambient flora, and cleared flora stays cleared across season changes!
	var prio_cell := Vector2i(-1, -1)
	for ak_p in after_hole_map.keys():
		var cand_c := (after_hole_map[ak_p] as Dictionary)["cell"] as Vector2i
		if cand_c != other_cell and tm.get_ground(cand_c.x, cand_c.y) == IsleTileMapScript.Ground.GRASS and tm.get_any_placement_at(cand_c.x, cand_c.y).is_empty():
			prio_cell = cand_c
			break
	if prio_cell.x >= 0:
		k.flora_genetics.plant_flower_from_item("flower_rose_red", prio_cell, tm, k.db, 100, {})
		k.pockets.reset_fresh(20)
		k.pockets.add_item("tool_shovel", 1)
		k.pockets.equip_slot(0)
		var sh_prio := k.rocks_dig.shovel_interact(prio_cell, tm, k.pockets, k.stamina, k.wallet, k.db, k.nook_miles, k.gyroids, season_s)
		_assert(
			bool(sh_prio.get("ok", false)) and String(sh_prio.get("action", "")) == "dug_flower",
			"13.16 Real flower placement takes priority over ambient flora on same cell",
			sh_prio
		)
	var stay_cleared_seasons := true
	for sea_chk in ["spring", "summer", "autumn", "winter"]:
		if not IsleWorldPropsScript.query_ambient_flora_at_cell(tm, target_cell.x, target_cell.y, sea_chk, k.rocks_dig.cleared_ambient_flora).is_empty():
			stay_cleared_seasons = false
	_assert(stay_cleared_seasons, "13.17 Cleared ambient flora stays cleared across all 4 seasons")


func _test_item_14_wet_soil_and_rain_watering(k: IsleKernelScript) -> void:
	print("-- Item 14: Wet Soil 3D Craft & Rainy-Day Crop Watering --")
	IslePlant3DScript.clear_cache()
	var dry_lush := IslePlant3DScript.build_planted_crop("tomato", 2, 2, false, "", false, true, null)
	var wet_lush := IslePlant3DScript.build_planted_crop("tomato", 2, 2, true, "", false, true, null)
	var dry_soil := dry_lush.get_node_or_null("SoilBedMesh") as MeshInstance3D
	var wet_soil := wet_lush.get_node_or_null("SoilBedMesh") as MeshInstance3D
	_assert(dry_soil != null and wet_soil != null, "14.1 Both dry_lush and wet_lush crops build SoilBedMesh")
	if dry_soil != null and wet_soil != null:
		var dry_sr := String(dry_soil.get_meta("soil_ramp", ""))
		var dry_tr := String(dry_soil.get_meta("top_ramp", ""))
		var wet_sr := String(wet_soil.get_meta("soil_ramp", ""))
		var wet_tr := String(wet_soil.get_meta("top_ramp", ""))
		_assert(dry_sr != "wood_dark" and dry_tr != "wood_dark", "14.2 Dry lush crop NEVER uses wood_dark on side or top soil", [dry_sr, dry_tr])
		_assert(dry_sr != wet_sr and dry_tr != wet_tr, "14.3 Dry vs watered soil use completely distinct side & top ramps", [dry_sr, dry_tr, wet_sr, wet_tr])
		_assert(dry_soil.material_override == null, "14.4 Dry soil keeps standard palette material (no wet override)")
		_assert(wet_soil.material_override is StandardMaterial3D, "14.5 Watered soil applies dedicated damp StandardMaterial3D override")
		if wet_soil.material_override is StandardMaterial3D:
			var wm := wet_soil.material_override as StandardMaterial3D
			var c_sum := wm.albedo_color.r + wm.albedo_color.g + wm.albedo_color.b
			_assert(c_sum > 0.15 and wm.roughness <= 0.45, "14.6 Damp wet soil color is non-pure-black rich dark brown with damp sheen", [wm.albedo_color, wm.roughness])
		_assert(dry_lush.get_node_or_null("WetMoistureSkirtMesh") == null and dry_lush.get_node_or_null("WetDewDropsMesh") == null, "14.7 Dry crop has zero wet skirt or dew meshes")
		_assert(wet_lush.get_node_or_null("WetMoistureSkirtMesh") != null and wet_lush.get_node_or_null("WetDewDropsMesh") != null, "14.8 Watered crop adds WetMoistureSkirtMesh and glistening WetDewDropsMesh")
	dry_lush.free()
	wet_lush.free()

	# Rainy-day plant_crop_at, harvest_crop_at, and sync_rain_watering!
	var c_rain_p := _find_open_grass_cell(k.tile_map, k.onboarding.player_tent_cell, 16)
	var c_rain_d := Vector2i(c_rain_p.x + 1, c_rain_p.y)
	var pr_rain := k.farming.plant_crop_at("start_carrot", c_rain_p, k.tile_map, k.db, k.session.world_seed, 120, true)
	_assert(bool(pr_rain.get("ok", false)), "14.9 plant_crop_at(..., raining_now=true) succeeds", pr_rain)
	var md_rp: Dictionary = k.tile_map.get_ground_placement_at(c_rain_p.x, c_rain_p.y).get("meta", {}) as Dictionary
	_assert(bool(md_rp.get("watered_today", false)) and not bool(md_rp.get("wilted", true)), "14.10 Crop planted in rain starts immediately watered_today=true", md_rp)

	# Mature & harvest in rain -> stage 1 regrowth stays immediately watered_today=true!
	var gp_rp := k.tile_map.get_ground_placement_at(c_rain_p.x, c_rain_p.y).duplicate(true)
	var gp_rp_m := (gp_rp["meta"] as Dictionary).duplicate(true)
	gp_rp_m["stage"] = 3
	gp_rp_m["watered_today"] = false
	gp_rp["meta"] = gp_rp_m
	k.tile_map.update_placement(String(gp_rp["id"]), gp_rp)
	k.pockets.reset_fresh(20)
	var hr_rain := k.farming.harvest_crop_at(c_rain_p, k.tile_map, k.pockets, null, false, true)
	var md_after_hr: Dictionary = k.tile_map.get_ground_placement_at(c_rain_p.x, c_rain_p.y).get("meta", {}) as Dictionary
	_assert(bool(hr_rain.get("ok", false)) and int(md_after_hr.get("stage", 0)) == 1 and bool(md_after_hr.get("watered_today", false)), "14.11 Crop harvested in rain resets to stage 1 with watered_today=true immediately", md_after_hr)

	# Dry & wilted crop -> sync_rain_watering turns it watered_today=true, dry_days=0, wilted=false!
	var pr_dry := k.farming.plant_crop_at("start_potato", c_rain_d, k.tile_map, k.db, k.session.world_seed, 120, false)
	_assert(bool(pr_dry.get("ok", false)), "14.12 Dry plant_crop_at succeeds")
	var gp_dry := k.tile_map.get_ground_placement_at(c_rain_d.x, c_rain_d.y).duplicate(true)
	var md_dry := (gp_dry["meta"] as Dictionary).duplicate(true)
	md_dry["watered_today"] = false; md_dry["dry_days"] = 3; md_dry["wilted"] = true
	gp_dry["meta"] = md_dry
	k.tile_map.update_placement(String(gp_dry["id"]), gp_dry)
	_assert(IsleFarmingScript.has_unwatered_or_wilted_crop(k.tile_map), "14.13 has_unwatered_or_wilted_crop detects dry/wilted crop")
	var touched_ac := k.farming.sync_rain_watering(k.tile_map)
	var md_synced: Dictionary = k.tile_map.get_ground_placement_at(c_rain_d.x, c_rain_d.y).get("meta", {}) as Dictionary
	_assert(not touched_ac.is_empty() and bool(md_synced.get("watered_today", false)) and int(md_synced.get("dry_days", 9)) == 0 and not bool(md_synced.get("wilted", true)), "14.14 sync_rain_watering immediately waters & revives outdoor crops", md_synced)

	# 14.15 Rainy-day live transition via _sync_isle_atmosphere waters crops and keeps watered_today=true after rain stops, while winter snow does not trigger is_currently_raining()!
	var found_rain_sec := -1
	var found_dry_after_sec := -1
	var found_snow_sec := -1
	var base_sec: int = k.clock.get_local_unix_sec()
	for day_off in range(0, 365):
		var probe_day_sec := base_sec + day_off * 86400
		var smp := IsleWeatherScript.sample_at(k.session.world_seed, probe_day_sec, k.clock.hemisphere, k.tile_map.is_lake())
		if found_rain_sec < 0 and String(smp.get("precipitation", "")) == "rain" and int(smp.get("precip_start_sec", -1)) > 0:
			var pdk := int(smp["day_key"])
			var mid_t := pdk * 86400 + int(smp["precip_start_sec"]) + 1800
			var after_t := pdk * 86400 + int(smp["precip_end_sec"]) + 1800
			var smp_mid := IsleWeatherScript.sample_at(k.session.world_seed, mid_t, k.clock.hemisphere, k.tile_map.is_lake())
			var smp_aft := IsleWeatherScript.sample_at(k.session.world_seed, after_t, k.clock.hemisphere, k.tile_map.is_lake())
			if bool(smp_mid.get("is_raining_liquid", false)) and not bool(smp_aft.get("is_raining_liquid", true)):
				found_rain_sec = mid_t
				found_dry_after_sec = after_t
		if found_snow_sec < 0 and String(smp.get("precipitation", "")) == "snow" and int(smp.get("precip_start_sec", -1)) > 0:
			var sdk := int(smp["day_key"])
			var snow_t := sdk * 86400 + int(smp["precip_start_sec"]) + 1800
			var smp_sn := IsleWeatherScript.sample_at(k.session.world_seed, snow_t, k.clock.hemisphere, k.tile_map.is_lake())
			if bool(smp_sn.get("is_snowing", false)):
				found_snow_sec = snow_t
		if found_rain_sec >= 0 and found_snow_sec >= 0:
			break
	if found_rain_sec >= 0 and found_snow_sec >= 0:
		var orig_sim_utc: int = k.clock.sim_now_utc_override
		var tz_off: int = k.clock.timezone_offset_sec + k.clock.fixed_offset_sec
		# Set crop dry before rain transition
		var gp_tr := k.tile_map.get_ground_placement_at(c_rain_d.x, c_rain_d.y).duplicate(true)
		var md_tr := (gp_tr["meta"] as Dictionary).duplicate(true)
		md_tr["watered_today"] = false
		gp_tr["meta"] = md_tr
		k.tile_map.update_placement(String(gp_tr["id"]), gp_tr)
		# Transition into liquid rain hour
		k.clock.sim_now_utc_override = found_rain_sec - tz_off
		k._sync_isle_atmosphere(true)
		var rain_flag_on := k.is_currently_raining()
		var wet_on_rain := bool((k.tile_map.get_ground_placement_at(c_rain_d.x, c_rain_d.y).get("meta", {}) as Dictionary).get("watered_today", false))
		# Rain stops later same day -> watered_today stays true!
		k.clock.sim_now_utc_override = found_dry_after_sec - tz_off
		k._sync_isle_atmosphere(true)
		var rain_flag_off := k.is_currently_raining()
		var wet_after_stop := bool((k.tile_map.get_ground_placement_at(c_rain_d.x, c_rain_d.y).get("meta", {}) as Dictionary).get("watered_today", false))
		# Winter snow hour -> is_currently_raining() == false
		k.clock.sim_now_utc_override = found_snow_sec - tz_off
		var snow_rain_flag := k.is_currently_raining()
		k.clock.sim_now_utc_override = orig_sim_utc
		k._sync_isle_atmosphere(true)
		_assert(
			rain_flag_on and wet_on_rain and not rain_flag_off and wet_after_stop and not snow_rain_flag,
			"14.15 Liquid rain transition waters crops immediately, stays wet after rain stops, and winter snow returns is_currently_raining()==false",
			{"on": rain_flag_on, "wet_on": wet_on_rain, "off": rain_flag_off, "wet_aft": wet_after_stop, "snow": snow_rain_flag}
		)


func _test_item_15_ladder_retirement(k: IsleKernelScript) -> void:
	print("-- Item 15: Retire tool_ladder / diy_ladder --")
	_assert(not k.db.has_item("tool_ladder"), "15.1 tool_ladder removed from ContentDB")
	_assert(k.db.get_recipe("diy_ladder").is_empty(), "15.2 diy_ladder removed from DIY recipes")
	_assert(IsleDiyScript.RETIRED_RECIPES.has("diy_ladder"), "15.3 IsleDiy.RETIRED_RECIPES includes diy_ladder")
	var diy_t := IsleDiyScript.new()
	diy_t.setup(k.db)
	var lr_lad := diy_t.learn_recipe("diy_ladder")
	_assert(not bool(lr_lad.get("ok", true)) and String(lr_lad.get("reason", "")) == "retired_recipe", "15.4 IsleDiy.learn_recipe rejects diy_ladder", lr_lad)
	diy_t.from_dict({"learned_recipes": ["diy_flimsy_rod", "diy_ladder"]})
	_assert(not diy_t.is_learned("diy_ladder"), "15.5 IsleDiy.from_dict strips legacy diy_ladder")

	_assert(not IsleToolRingScript.DEFAULT_KIND_ORDER.has("ladder") and IsleToolRingScript.RETIRED_TOOL_IDS.has("tool_ladder"), "15.6 IsleToolRing retired ladder kind & tool_ladder ID")
	var tr_t := IsleToolRingScript.new()
	_assert(not tr_t.bind_ring_slot(0, "tool_ladder", k.db), "15.7 IsleToolRing.bind_ring_slot rejects tool_ladder")
	tr_t.from_dict({"ring_slots": ["tool_ladder", "tool_rod", "", "", "", "", "", ""]})
	_assert(tr_t.ring_slots[0] == "" and tr_t.ring_slots[1] == "tool_rod", "15.8 IsleToolRing.from_dict strips tool_ladder")

	var pk_t := IslePocketsScript.new()
	pk_t.setup(k.db, 20)
	pk_t.from_dict({"capacity": 20, "equipped_slot": 0, "slots": [{"id": "tool_ladder", "qty": 1}, {"id": "tool_rod", "qty": 1}]})
	_assert(pk_t.get_slot(0).is_empty() and pk_t.equipped_slot == -1 and pk_t.count_item("tool_rod") == 1, "15.9 IslePockets.from_dict strips tool_ladder & clears equipped_slot")

	var hm_t := IsleHomeScript.new()
	hm_t.from_dict({"stage": 1, "storage_items": [{"id": "tool_ladder", "qty": 1}, {"id": "wood_normal", "qty": 3}], "migration_overflow": [{"id": "tool_ladder", "qty": 1}]})
	_assert(hm_t.storage_items.size() == 1 and String(hm_t.storage_items[0].get("id", "")) == "wood_normal" and hm_t.migration_overflow.is_empty(), "15.10 IsleHome.from_dict strips tool_ladder from storage & migration_overflow")

	var tm_d: Dictionary = k.tile_map.export_state()
	(tm_d["placements"] as Dictionary)["legacy_lad_drop"] = {"id": "legacy_lad_drop", "kind": "ground_item", "item_id": "tool_ladder", "cx": 40, "cz": 40, "w": 1, "h": 1, "blocking": false}
	var tm_t := IsleTileMapScript.new()
	tm_t.import_state(tm_d)
	_assert(not tm_t.placements.has("legacy_lad_drop"), "15.11 IsleTileMap.import_state strips legacy ground tool_ladder")

	var cab_t := IsleCabinScript.new()
	cab_t.rooms["tools"][0] = "tool_ladder"
	cab_t.stock["tool_ladder"] = "stk_lad_1"
	cab_t._migrate_retired_items()
	_assert(not cab_t.rooms["tools"].has("tool_ladder") and not cab_t.stock.has("tool_ladder"), "15.12 IsleCabin._migrate_retired_items cleans legacy tool_ladder")

	# Bare-footed 1-tier cliff navigation still works!
	var nav_t := IsleTileNavScript.new()
	nav_t.setup(k.tile_map)
	var cliff_pass := false
	for cz in range(12, 70):
		for cx in range(14, 98):
			if k.tile_map.get_walkable_land(cx, cz) and k.tile_map.in_bounds(cx, cz - 1) and k.tile_map.get_walkable_land(cx, cz - 1) and absi(k.tile_map.get_height(cx, cz - 1) - k.tile_map.get_height(cx, cz)) == 1:
				var pr := nav_t.find_path_world(k.tile_map.cell_center_world(cx, cz), k.tile_map.cell_center_world(cx, cz - 1), false, true)
				if bool(pr.get("ok", false)):
					cliff_pass = true
					break
		if cliff_pass:
			break
	_assert(cliff_pass and k.player_controller.allow_ladder_nav, "15.13 Bare-footed 1-tier cliff navigation works cleanly with allow_ladder_nav=true")
