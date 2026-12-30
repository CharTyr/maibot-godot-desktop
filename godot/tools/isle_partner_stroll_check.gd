extends SceneTree
## Headless regression verification suite for Partner Guided Island Stroll ("带你走一走"),
## inline pixel keycap badges in IsleWorldBubbleOverlay & IsleHud, and 12-map spatial clearance.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IslePartnerStrollScript = preload("res://scripts/isle/agents/isle_partner_stroll.gd")
const ManagerLinesScript = preload("res://scripts/isle/social/isle_manager_lines.gd")
const CabinScript = preload("res://scripts/isle/facilities/isle_cabin.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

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
	await _test_1_arrival_invite_skip_vs_accept()
	await _test_2_twelve_map_spatial_matrix()
	await _test_3_full_4_stop_playthrough()
	await _test_4_replay_anti_exploit_indoor_and_cancel()
	await _test_5_rich_keycap_rendering_tiers()

	print("[SUMMARY] isle_partner_stroll_check: passed=%d failed=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _boot_fresh_checkin(slot_tag: String, is_lake: bool, layout_idx: int = 0) -> IsleKernelScript:
	var tmp_dir: String = OS.get_user_data_dir().path_join("stroll_%s_%d" % [slot_tag, Time.get_ticks_usec()])
	var args := PackedStringArray(["--isle-slot=%s" % slot_tag, "--isle-seed=20260404", "--isle-sim-utc=1781488800", "--no-resident-gateway"])
	var k := IsleKernelScript.new()
	root.add_child(k)
	var br: Dictionary = k.boot(null, args, tmp_dir)
	_check(bool(br.get("ok", false)), "boot_fresh_%s" % slot_tag, str(br))
	if k.ui_root != null and k.ui_root.has_modal_built("onboarding_ui"):
		k.ui_root.onboarding_ui.chosen_lake = is_lake
	k._on_checkin_completed("小满", "clover", "north", layout_idx)
	return k


func _partner_bubble_text(k: IsleKernelScript) -> String:
	var pa: ValleyResidentActor = k.world_props.get_npc_actor("starter_uchi") if k.world_props != null else null
	if pa == null:
		return ""
	return String(pa.active_bubble_info.get("full_text", pa.active_bubble_info.get("text", "")))


func _tick_partner_arrival(k: IsleKernelScript, max_steps: int = 80) -> void:
	var st: RefCounted = k.partner_stroll
	var pa: ValleyResidentActor = k.world_props.get_npc_actor("starter_uchi") if k.world_props != null else null
	for _i in range(max_steps):
		if not bool(st.get("_walking_to_goal")):
			break
		if pa != null and k.player_controller != null:
			var goal_w: Vector3 = st.get("_partner_goal_world") as Vector3
			pa.current_anchor_pos = goal_w
			pa.position = goal_w
		st.call("tick", k, 0.25)


func _test_1_arrival_invite_skip_vs_accept() -> void:
	# Island arrival -> skip_stroll
	var k_isl: IsleKernelScript = _boot_fresh_checkin("arr_isl", false, 0)
	var dlg_i: Variant = k_isl.ui_root.dialogue
	_check(bool(dlg_i.is_open) and (dlg_i._pages as Array).size() == 2, "t1_island_arrival_2_pages")
	var p0_i: Dictionary = (dlg_i._pages as Array)[0] as Dictionary
	var p1_i: Dictionary = (dlg_i._pages as Array)[1] as Dictionary
	_check(String(p0_i.get("text", "")) == ManagerLinesScript.ARRIVAL and String(p0_i.get("text", "")).contains("[Tab]"), "t1_arrival_page0_verbatim_tab")
	_check(String(p1_i.get("text", "")) == ManagerLinesScript.ARRIVAL_STROLL_INVITE_ISLAND, "t1_arrival_page1_island_verbatim")
	var c1_i: Array = p1_i.get("choices", []) as Array
	_check(
		c1_i.size() == 2
		and String((c1_i[0] as Dictionary).get("id", "")) == "start_stroll"
		and String((c1_i[0] as Dictionary).get("label", "")) == ManagerLinesScript.ARRIVAL_STROLL_CHOICE_YES
		and String((c1_i[1] as Dictionary).get("id", "")) == "skip_stroll"
		and String((c1_i[1] as Dictionary).get("label", "")) == ManagerLinesScript.ARRIVAL_STROLL_CHOICE_NO,
		"t1_arrival_choices_exact"
	)
	dlg_i.close_dialogue("skip_stroll")
	_check(
		k_isl.onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE
		and k_isl.pockets.count_item("camp_tent_kit") == 1
		and k_isl.pockets.count_item("camp_cot") == 1
		and k_isl.pockets.count_item("camp_lantern") == 1
		and k_isl.pockets.count_item("partner_cabin_kit") == 1,
		"t1_skip_grants_supplies_once"
	)
	_check(k_isl.get("_partner_stroll") == null or not bool(k_isl.partner_stroll.call("is_active")), "t1_skip_does_not_activate_stroll")
	_check(_partner_bubble_text(k_isl) == ManagerLinesScript.ARRIVAL_STROLL_SKIP_BUBBLE, "t1_skip_bubble_verbatim", _partner_bubble_text(k_isl))
	k_isl.shutdown_kernel()
	k_isl.queue_free()
	await process_frame

	# Lake arrival -> start_stroll
	var k_lake: IsleKernelScript = _boot_fresh_checkin("arr_lake", true, 1)
	var dlg_l: Variant = k_lake.ui_root.dialogue
	var p1_l: Dictionary = (dlg_l._pages as Array)[1] as Dictionary
	_check(String(p1_l.get("text", "")) == ManagerLinesScript.ARRIVAL_STROLL_INVITE_LAKE, "t1_arrival_page1_lake_verbatim", String(p1_l.get("text", "")))
	dlg_l.close_dialogue("start_stroll")
	_check(
		k_lake.onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE
		and k_lake.pockets.count_item("camp_tent_kit") == 1
		and k_lake.pockets.count_item("partner_cabin_kit") == 1,
		"t1_accept_grants_supplies_once"
	)
	_check(bool(k_lake.partner_stroll.call("is_active")) and String(k_lake.partner_stroll.call("get_step")) == IslePartnerStrollScript.STEP_TRAIL, "t1_accept_activates_trail_follow")
	_check(not _partner_bubble_text(k_lake).is_empty(), "t1_accept_shows_overhead_bubble", _partner_bubble_text(k_lake))
	_check(k_lake.get_partner_stroll_whisper() == IslePartnerStrollScript.WHISPER_TRAIL, "t1_accept_sets_hud_whisper", k_lake.get_partner_stroll_whisper())
	k_lake.shutdown_kernel()
	k_lake.queue_free()
	await process_frame


func _test_2_twelve_map_spatial_matrix() -> void:
	var k := IsleKernelScript.new()
	root.add_child(k)
	var br: Dictionary = k.boot(null, PackedStringArray(["--isle", "--volatile-world", "--isle-layout=0", "--no-resident-gateway"]))
	_check(bool(br.get("ok", false)), "t2_matrix_kernel_boot")
	var all_ok: int = 0
	for is_lake in [false, true]:
		for layout_idx in range(6):
			var region_s: String = "lake" if is_lake else "island"
			var sd: int = 20260501 + layout_idx * 17 + (100 if is_lake else 0)
			IsleIslandGenScript.generate_island(k.tile_map, sd, layout_idx, "north", "测%s%d" % [region_s, layout_idx], is_lake)
			k.tile_map.landmarks["open_plaza_center"] = true
			k._seed_movable_plaza_props(k.tile_map)
			k._tag_fruit_trees("fruit_apple")
			k.tile_nav.setup(k.tile_map)
			k.trees.roll_daily_tree_secrets(120, sd, true)
			var dock_c: Vector2i = k.tile_map.get_airport_tile() + Vector2i(0, 1)
			k.teleport_player_to_cell(dock_c)
			var plan: Dictionary = IslePartnerStrollScript.resolve_route_plan(k)
			var ok_plan: bool = bool(plan.get("ok", false))
			var t_pid: String = String(plan.get("tree_pid", ""))
			var t_cell: Vector2i = plan.get("tree_cell", Vector2i(-1, -1)) as Vector2i
			var tp_cell: Vector2i = plan.get("tree_partner_cell", Vector2i(-1, -1)) as Vector2i
			var wb_cell: Vector2i = plan.get("workbench_cell", Vector2i(-1, -1)) as Vector2i
			var wbp_cell: Vector2i = plan.get("workbench_partner_cell", Vector2i(-1, -1)) as Vector2i
			var ws_h: Vector2i = plan.get("waterside_hero_cell", Vector2i(-1, -1)) as Vector2i
			var ws_w: Vector2i = plan.get("waterside_water_cell", Vector2i(-1, -1)) as Vector2i
			var ws_p: Vector2i = plan.get("waterside_partner_cell", Vector2i(-1, -1)) as Vector2i
			var fin_p: Vector2i = plan.get("finale_partner_cell", Vector2i(-1, -1)) as Vector2i
			var po: Vector2i = plan.get("plaza_origin", Vector2i(-1, -1)) as Vector2i
			var non_wasp: bool = (not t_pid.is_empty()) and (not k.trees.daily_wasp_trees.has(t_pid))
			var lat_tree: bool = absi(tp_cell.x - t_cell.x) >= 1
			var lat_wb: bool = absi(wbp_cell.x - wb_cell.x) >= 1
			var lat_ws: bool = absi(ws_p.x - ws_h.x) >= 1 and ws_p != ws_h
			var lat_fin: bool = absi(fin_p.x - (po.x + 3)) >= 1
			var water_g: int = k.tile_map.get_ground(ws_w.x, ws_w.y)
			var valid_water: bool = water_g in [IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.POND, IsleTileMapScript.Ground.SEA]
			var map_good: bool = ok_plan and non_wasp and lat_tree and lat_wb and lat_ws and lat_fin and valid_water
			if map_good:
				all_ok += 1
			else:
				_check(false, "t2_map_%s_%d" % [region_s, layout_idx], "plan=%s non_wasp=%s lat=(%s,%s,%s,%s) water=%s" % [str(plan), str(non_wasp), str(lat_tree), str(lat_wb), str(lat_ws), str(lat_fin), str(valid_water)])
	_check(all_ok == 12, "t2_all_12_maps_valid_spatial_clearance", "ok=%d/12" % all_ok)
	k.shutdown_kernel()
	k.queue_free()
	await process_frame


func _test_3_full_4_stop_playthrough() -> void:
	var k: IsleKernelScript = _boot_fresh_checkin("playthrough", false, 0)
	k.ui_root.dialogue.close_dialogue("start_stroll")
	var st: RefCounted = k.partner_stroll
	var plan: Dictionary = st.call("get_plan") as Dictionary
	_check(bool(st.call("is_active")) and String(st.call("get_step")) == IslePartnerStrollScript.STEP_TRAIL, "t3_start_trail_follow")
	_check(k.autonomy.get_owner("starter_uchi") == "player", "t3_partner_held_by_player")

	# Stop 1: Partner arrives at trail waypoint, Hero approaches
	_tick_partner_arrival(k)
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_TRAIL_ARRIVED, "t3_stop1_arrival_bubble", _partner_bubble_text(k))
	var trail_c: Vector2i = plan["trail_cell"] as Vector2i
	k.teleport_player_to_cell(trail_c)
	st.call("tick", k, 0.25)
	_check(String(st.call("get_step")) == IslePartnerStrollScript.STEP_TREE, "t3_stop1_advances_to_tree", String(st.call("get_step")))

	# Stop 2: Partner arrives at tree, Hero shakes tree & picks up drop
	_tick_partner_arrival(k)
	var tree_c: Vector2i = plan["tree_cell"] as Vector2i
	var tree_b: String = _partner_bubble_text(k)
	_check(tree_b.contains("[左键]") and tree_b.contains("摇"), "t3_stop2_tree_bubble", tree_b)
	_check(k.get_partner_stroll_whisper() == IslePartnerStrollScript.WHISPER_TREE_BEFORE, "t3_stop2_whisper_before")
	var drops_before: Array[Vector2i] = k.trees.find_free_drop_cells(tree_c.x, tree_c.y, 4)
	k.teleport_player_to_cell(drops_before[0] if not drops_before.is_empty() else (plan["tree_partner_cell"] as Vector2i))
	k._execute_world_action({"kind": "tree", "cell": tree_c})
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_TREE_SHAKEN, "t3_stop2_shaken_bubble", _partner_bubble_text(k))
	_check(k.get_partner_stroll_whisper() == IslePartnerStrollScript.WHISPER_TREE_AFTER, "t3_stop2_whisper_after")
	# Find dropped ground item around tree & pick up
	var drop_cell := Vector2i(-1, -1)
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var gp: Dictionary = k.tile_map.get_ground_placement_at(tree_c.x + dx, tree_c.y + dz)
			if not gp.is_empty() and String(gp.get("kind", "")) == "ground_item":
				drop_cell = Vector2i(tree_c.x + dx, tree_c.y + dz)
				break
		if drop_cell.x >= 0:
			break
	_check(drop_cell.x >= 0, "t3_stop2_found_ground_drop")
	var pk_r: Dictionary = k.execute_resident_pickup("clover", drop_cell, "", "", {}, false)
	_check(bool(pk_r.get("ok", false)) and String(st.call("get_step")) == IslePartnerStrollScript.STEP_WORKBENCH, "t3_stop2_pickup_advances_to_workbench", str(pk_r))

	# Stop 3A: Set twigs to 2 (< 5) so one-time twig top-up triggers ONLY once Hero approaches Partner on the plaza -> craft diy_flimsy_rod
	var cur_tw: int = k.pockets.count_item("tree_branch")
	if cur_tw > 2:
		k.pockets.consume_items({"tree_branch": cur_tw - 2})
	elif cur_tw < 2:
		k.pockets.add_item("tree_branch", 2 - cur_tw)
	_tick_partner_arrival(k)
	var wb_c: Vector2i = plan["workbench_cell"] as Vector2i
	k.teleport_player_to_cell(wb_c + Vector2i(0, 1))
	st.call("tick", k, 0.25)
	_check(
		bool(k.tile_map.landmarks.get(IslePartnerStrollScript.TWIG_TOPUP_LANDMARK, false))
		and k.pockets.count_item("tree_branch") == 5
		and _partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_WB_TWIG_TOPUP,
		"t3_stop3a_twig_topup_and_bubble",
		"twigs=%d flag=%s bubble=%s" % [k.pockets.count_item("tree_branch"), str(k.tile_map.landmarks.get(IslePartnerStrollScript.TWIG_TOPUP_LANDMARK, false)), _partner_bubble_text(k)]
	)
	_check(k.get_partner_stroll_whisper() == IslePartnerStrollScript.WHISPER_WB_NEED_ROD, "t3_stop3a_whisper_need_rod")
	k._on_diy_craft("diy_flimsy_rod", 1)
	_check(k.pockets.count_item("tool_flimsy_rod") >= 1 and String(st.call("get_step")) == IslePartnerStrollScript.STEP_WATERSIDE, "t3_stop3a_craft_rod_advances_to_waterside")

	# Stop 3B: Partner arrives at waterside -> equip rod -> cast -> reel
	_tick_partner_arrival(k)
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_WATER_EQUIP_ROD, "t3_stop3b_equip_prompt", _partner_bubble_text(k))
	_check(k.get_partner_stroll_whisper() == IslePartnerStrollScript.WHISPER_WATER_EQUIP_ROD, "t3_stop3b_whisper_equip")
	var rod_slot: int = -1
	for i in range(k.pockets.capacity):
		if String(k.pockets.get_slot(i).get("id", "")) == "tool_flimsy_rod":
			rod_slot = i
			break
	_check(rod_slot >= 0, "t3_stop3b_rod_in_pockets")
	k.pockets.equip_slot(rod_slot)
	st.call("tick", k, 0.25)
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_WATER_HOLD_ROD, "t3_stop3b_hold_rod_updates_bubble", _partner_bubble_text(k))
	_check(k.get_partner_stroll_whisper() == IslePartnerStrollScript.WHISPER_WATER_HOLD_ROD, "t3_stop3b_whisper_hold_rod")
	var ws_h: Vector2i = plan["waterside_hero_cell"] as Vector2i
	var ws_w: Vector2i = plan["waterside_water_cell"] as Vector2i
	k.teleport_player_to_cell(ws_h)
	k._execute_world_action({"kind": "cast_rod", "water_cell": ws_w})
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_WATER_CAST, "t3_stop3b_cast_bubble", _partner_bubble_text(k))
	_check(k.get_partner_stroll_whisper() == IslePartnerStrollScript.WHISPER_WATER_CASTING, "t3_stop3b_whisper_casting")
	# Reel fish (simulate reel event through kernel)
	k._execute_world_action({"kind": "reel_fish"})
	var post_reel_b: String = _partner_bubble_text(k)
	_check(
		post_reel_b == IslePartnerStrollScript.BUBBLE_WATER_CAUGHT or post_reel_b == IslePartnerStrollScript.BUBBLE_WATER_REEL_MISS,
		"t3_stop3b_reel_bubble",
		post_reel_b
	)
	st.call("tick", k, 1.7)
	_check(String(st.call("get_step")) == IslePartnerStrollScript.STEP_FINALE, "t3_stop3b_advances_to_finale", String(st.call("get_step")))

	# Stop 4: Partner arrives back at plaza -> closing dialogue on unsettled homestead & hold release
	_tick_partner_arrival(k)
	var fin_c: Vector2i = plan["finale_partner_cell"] as Vector2i
	k.teleport_player_to_cell(fin_c)
	st.call("tick", k, 0.25)
	_check(not bool(st.call("is_active")), "t3_stop4_stroll_completed")
	_check(k.autonomy.get_owner("starter_uchi") == "autonomy", "t3_stop4_partner_released_to_autonomy", k.autonomy.get_owner("starter_uchi"))
	_check(k.ui_root.dialogue.is_open, "t3_stop4_unsettled_opens_closing_dialogue")
	var fp0: Dictionary = (k.ui_root.dialogue._pages as Array)[0] as Dictionary
	_check(String(fp0.get("text", "")) == IslePartnerStrollScript.DLG_FINALE_BOTH, "t3_stop4_closing_text_both", String(fp0.get("text", "")))
	k.ui_root.dialogue.close_dialogue("finish_free")
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_FINALE_FREE, "t3_stop4_finish_free_bubble", _partner_bubble_text(k))

	k.shutdown_kernel()
	k.queue_free()
	await process_frame


func _test_4_replay_anti_exploit_indoor_and_cancel() -> void:
	var k: IsleKernelScript = _boot_fresh_checkin("replay", false, 0)
	k.ui_root.dialogue.close_dialogue("skip_stroll")
	# Settle homestead: place Partner Cabin & pitch player tent
	var cab_slot: Vector2i = k.tile_map.get_plaza_cabin_cell()
	var cab_r: Dictionary = k.session.commit_op("player", "test_place_cabin", func() -> Dictionary:
		return k.villagers.place_partner_cabin(k.tile_map, k.pockets, cab_slot.x, cab_slot.y)
	)
	_check(bool(cab_r.get("ok", false)) and not k.villagers.cabin_pending, "t4_place_partner_cabin")
	var po: Vector2i = k.tile_map.get_plaza_origin()
	var tent_site := Vector2i(-1, -1)
	for dz in range(-12, 12):
		for dx in range(-12, 12):
			if IsleOnboardingScript.can_pitch_tent_at(k.tile_map, po.x + dx, po.y + dz):
				tent_site = po + Vector2i(dx, dz)
				break
		if tent_site.x >= 0:
			break
	var tent_r: Dictionary = k.session.commit_op("player", "test_pitch_tent", func() -> Dictionary:
		return k.onboarding.pitch_player_tent(k.tile_map, k.pockets, k.nook_miles, tent_site.x, tent_site.y)
	)
	_check(bool(tent_r.get("ok", false)) and not k.onboarding.tent_pending, "t4_pitch_player_tent")
	k.tile_nav.setup(k.tile_map)
	k._sync_main_island_npcs()

	# Give Hero a flimsy rod & mark top-up already done to test both recognition & anti-exploit
	k.pockets.add_item("tool_flimsy_rod", 1)
	k.tile_map.landmarks[IslePartnerStrollScript.TWIG_TOPUP_LANDMARK] = true

	# Enter Partner Cabin indoors and start stroll from Partner dialogue
	k.CabinUi.enter(k)
	_check(k.is_interior_active(), "t4_entered_cabin_indoors")
	k._open_partner_dialogue()
	var in_choices: Array = ((k.ui_root.dialogue._pages as Array)[0] as Dictionary).get("choices", []) as Array
	var has_stroll_opt: bool = false
	for ch_v in in_choices:
		var ch: Dictionary = ch_v as Dictionary
		if String(ch.get("id", "")) == "partner_stroll" and String(ch.get("label", "")) == IslePartnerStrollScript.CHOICE_STROLL_START:
			has_stroll_opt = true
			break
	_check(has_stroll_opt, "t4_indoor_dialogue_has_stroll_option")
	k.ui_root.dialogue.close_dialogue("partner_stroll")
	var stg_after: Variant = k.get("_interior_stage")
	var no_indoor_dup: bool = (stg_after == null) or (not bool(stg_after.is_active))
	var out_pa: ValleyResidentActor = k.world_props.get_npc_actor("starter_uchi")
	_check(not k.is_interior_active() and no_indoor_dup and out_pa != null and out_pa.visible, "t4_indoor_start_exits_and_emerges_cleanly")
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_START_INDOOR, "t4_indoor_start_bubble", _partner_bubble_text(k))

	# Advance straight to Stop 3A with existing rod -> recognizes rod, 0 twigs added, advances after 2.2s
	var st: RefCounted = k.partner_stroll
	var twigs_pre: int = k.pockets.count_item("tree_branch")
	st.call("_enter_step", k, IslePartnerStrollScript.STEP_WORKBENCH, false)
	_tick_partner_arrival(k)
	var plan: Dictionary = st.call("get_plan") as Dictionary
	k.teleport_player_to_cell(plan["workbench_partner_cell"] as Vector2i)
	st.call("tick", k, 0.25)
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_WB_HAS_ROD and k.pockets.count_item("tree_branch") == twigs_pre, "t4_stop3a_recognizes_rod_no_twigs", _partner_bubble_text(k))
	st.call("tick", k, 2.3)
	_check(String(st.call("get_step")) == IslePartnerStrollScript.STEP_WATERSIDE, "t4_stop3a_auto_advances_to_waterside")

	# Anti-exploit: remove rod & zero twigs, restart & reach Stop 3A -> flag blocks second top-up!
	k.pockets.consume_items({"tool_flimsy_rod": k.pockets.count_item("tool_flimsy_rod")})
	if k.pockets.count_item("tree_branch") > 0:
		k.pockets.consume_items({"tree_branch": k.pockets.count_item("tree_branch")})
	st.call("_enter_step", k, IslePartnerStrollScript.STEP_WORKBENCH, false)
	_tick_partner_arrival(k)
	k.teleport_player_to_cell(plan["workbench_partner_cell"] as Vector2i)
	st.call("tick", k, 0.25)
	_check(k.pockets.count_item("tree_branch") == 0 and _partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_WB_NEED_ROD, "t4_anti_exploit_zero_second_twig_topup", "twigs=%d" % k.pockets.count_item("tree_branch"))

	# Non-rod DIY fallback at Stop 3B: if player crafted flimsy net instead of rod, equipping net at shore cleanly completes Stop 3B!
	k.pockets.add_item("tool_flimsy_net", 1)
	st.call("_enter_step", k, IslePartnerStrollScript.STEP_WATERSIDE, false)
	_tick_partner_arrival(k)
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_WATER_FALLBACK_TOOL, "t4_non_rod_fallback_prompt", _partner_bubble_text(k))
	var net_slot: int = -1
	for ni in range(k.pockets.capacity):
		if String(k.pockets.get_slot(ni).get("id", "")) == "tool_flimsy_net":
			net_slot = ni
			break
	k.pockets.equip_slot(net_slot)
	k.teleport_player_to_cell(plan["waterside_hero_cell"] as Vector2i)
	st.call("tick", k, 0.25)
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_WATER_FALLBACK_DONE, "t4_non_rod_fallback_done_bubble", _partner_bubble_text(k))
	st.call("tick", k, 1.7)
	_check(String(st.call("get_step")) == IslePartnerStrollScript.STEP_FINALE, "t4_non_rod_fallback_advances_to_finale", String(st.call("get_step")))

	# Settled homestead Stop 4 finishes via bubble only (NO modal dialogue!)
	st.call("_enter_step", k, IslePartnerStrollScript.STEP_FINALE, false)
	_tick_partner_arrival(k)
	k.teleport_player_to_cell(plan["finale_partner_cell"] as Vector2i)
	st.call("tick", k, 0.25)
	_check(not bool(st.call("is_active")) and not k.ui_root.dialogue.is_open, "t4_settled_finale_no_modal_dialogue")
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_FINALE_SETTLED, "t4_settled_finale_bubble", _partner_bubble_text(k))

	# Mid-stroll Partner dialogue remind + stop
	st.call("start", k, false)
	_check(bool(st.call("is_active")), "t4_replay_started_for_cancel")
	k._open_partner_dialogue()
	var act_page: Dictionary = (k.ui_root.dialogue._pages as Array)[0] as Dictionary
	var act_choices: Array = act_page.get("choices", []) as Array
	_check(
		String(act_page.get("text", "")) == IslePartnerStrollScript.DLG_ACTIVE_INTRO
		and act_choices.size() >= 2
		and String((act_choices[0] as Dictionary).get("id", "")) == "stroll_remind"
		and String((act_choices[0] as Dictionary).get("label", "")) == IslePartnerStrollScript.CHOICE_STROLL_REMIND
		and String((act_choices[1] as Dictionary).get("id", "")) == "stroll_stop"
		and String((act_choices[1] as Dictionary).get("label", "")) == IslePartnerStrollScript.CHOICE_STROLL_STOP,
		"t4_active_stroll_dialogue_choices"
	)
	k.ui_root.dialogue.close_dialogue("stroll_stop")
	_check(
		not bool(st.call("is_active"))
		and k.get_partner_stroll_whisper().is_empty()
		and k.autonomy.get_owner("starter_uchi") == "autonomy"
		and _partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_STOP_CANCEL,
		"t4_mid_stroll_cancel_clean_release"
	)

	k.shutdown_kernel()
	k.queue_free()
	await process_frame


func _test_5_rich_keycap_rendering_tiers() -> void:
	# Verify tokenization of new [I] and [P] plus [左键] [WASD] [滚轮] [T] [Tab]
	var toks: Array[Dictionary] = M.tokenize_rich_text("按 [Tab] [I] [P] [T] [左键] [WASD] [滚轮]")
	var key_ids: Array[String] = []
	for tv in toks:
		if String(tv.get("kind", "")) == "key":
			key_ids.append(String(tv.get("id", "")))
	_check(key_ids == ["Tab", "I", "P", "T", "左键", "WASD", "滚轮"], "t5_tokenize_all_keycap_badges", str(key_ids))

	var k: IsleKernelScript = _boot_fresh_checkin("render_tiers", false, 0)
	k.ui_root.dialogue.close_dialogue("start_stroll")
	var pa: ValleyResidentActor = k.world_props.get_npc_actor("starter_uchi")
	if pa != null:
		pa.show_dialogue_bubble(IslePartnerStrollScript.BUBBLE_TRAIL_ARRIVED, 6.5)

	var hud: Control = k.ui_root.hud
	var bub: Control = k.ui_root.world_bubble_overlay
	var sizes: Array[Vector2] = [Vector2(1320, 828), Vector2(660, 414), Vector2(540, 360), Vector2(440, 276)]
	for sz in sizes:
		hud.size = sz
		bub.size = sz
		hud._compute_top_banners()
		hud.queue_redraw()
		bub.queue_redraw()
		await process_frame
		var wr: Rect2 = hud.get("_last_whisper_rect") as Rect2
		var in_bounds: bool = wr.has_area() and wr.position.x >= 0.0 and wr.end.x <= sz.x + 0.5 and wr.position.y >= 0.0 and wr.end.y <= sz.y
		var overlaps_btn: bool = false
		for tb_v in (hud.call("_get_top_left_buttons") as Array):
			var tb: Control = tb_v as Control
			if tb != null and tb.visible and wr.intersects(Rect2(tb.position, tb.size)):
				overlaps_btn = true
				break
		_check(in_bounds and not overlaps_btn, "t5_hud_whisper_clean_%dx%d" % [int(sz.x), int(sz.y)], "wr=%s overlap=%s" % [str(wr), str(overlaps_btn)])

	k.shutdown_kernel()
	k.queue_free()
	await process_frame
