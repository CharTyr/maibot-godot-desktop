extends SceneTree
## Headless regression verification suite for Partner Guided Island Stroll ("带你走一走"),
## inline pixel keycap badges in IsleWorldBubbleOverlay & IsleHud, and 12-map spatial clearance.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IslePartnerStrollScript = preload("res://scripts/isle/agents/isle_partner_stroll.gd")
const IslePartnerSmallTalkScript = preload("res://scripts/isle/social/isle_partner_small_talk.gd")
const IsleAgentHandoffScript = preload("res://scripts/isle/agents/isle_agent_handoff.gd")
const ManagerLinesScript = preload("res://scripts/isle/social/isle_manager_lines.gd")
const CabinScript = preload("res://scripts/isle/facilities/isle_cabin.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

var _pass: int = 0
var _fail: int = 0


class _FakeMaiBotCompanion extends Node:
	var bound_resident_id: String = "starter_uchi"
	var ready_flag: bool = true

	func is_ready() -> bool:
		return ready_flag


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
	await _test_6_offline_partner_small_talk_tips()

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


func _measure_line_font_ground_truth(line: Array, fsz: int) -> float:
	var sz: int = M.snap_font_size(fsz)
	var use_f: Font = M.get_bold_font() if sz >= 24 else M.get_body_font()
	var total: float = 0.0
	var run: String = ""
	for tv in line:
		var t: Dictionary = tv as Dictionary
		var kind_s: String = String(t.get("kind", "char"))
		if kind_s == "key":
			if not run.is_empty():
				total += use_f.get_string_size(run, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
				run = ""
			total += M.measure_pixel_key_badge(String(t.get("id", "")), sz)
		elif kind_s == "char":
			run += String(t.get("text", ""))
	if not run.is_empty():
		total += use_f.get_string_size(run, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	return total


func _tcp_rpc_call(
	peer: StreamPeerTCP,
	gw: Node,
	read_buf_ref: Array[String],
	req_id: int,
	method: String,
	params: Dictionary,
	timeout_ms: int = 3000
) -> Dictionary:
	var req: Dictionary = {"jsonrpc": "2.0", "id": req_id, "method": method, "params": params}
	var payload: PackedByteArray = (JSON.stringify(req) + "\n").to_utf8_buffer()
	var put_err: int = peer.put_data(payload)
	if put_err != OK:
		return {"_err": "put_data_%d" % put_err}
	var deadline: int = Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		gw.call("poll_once")
		peer.poll()
		var avail: int = peer.get_available_bytes()
		if avail > 0:
			var got: Array = peer.get_partial_data(avail)
			if int(got[0]) == OK:
				var bytes: PackedByteArray = got[1] as PackedByteArray
				read_buf_ref[0] += bytes.get_string_from_utf8()
		var nl_i: int = read_buf_ref[0].find("\n")
		while nl_i >= 0:
			var line_s: String = read_buf_ref[0].substr(0, nl_i).strip_edges()
			read_buf_ref[0] = read_buf_ref[0].substr(nl_i + 1)
			if not line_s.is_empty():
				var parsed: Variant = JSON.parse_string(line_s)
				if parsed is Dictionary:
					var msg: Dictionary = parsed as Dictionary
					if msg.has("id") and int(msg.get("id", -1)) == req_id:
						if msg.has("result") and msg["result"] is Dictionary:
							return msg["result"] as Dictionary
						return {"_err": str(msg.get("error", "rpc_error"))}
			nl_i = read_buf_ref[0].find("\n")
		OS.delay_msec(2)
	return {"_err": "timeout"}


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
	_check(
		"地面" in IslePartnerStrollScript.WHISPER_TRAIL
		and "地面" in IslePartnerStrollScript.BUBBLE_TRAIL_ARRIVED
		and "地面" in IslePartnerStrollScript.BUBBLE_TRAIL_IDLE,
		"t1_trail_copy_specifies_ground_click",
		str([IslePartnerStrollScript.WHISPER_TRAIL, IslePartnerStrollScript.BUBBLE_TRAIL_ARRIVED])
	)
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
	var f_pages: Array = k.ui_root.dialogue._pages as Array
	_check(f_pages.size() == 2, "t3_stop4_unsettled_2_pages_without_agent", "pages=%d" % f_pages.size())
	var fp0: Dictionary = f_pages[0] as Dictionary
	var fp1: Dictionary = f_pages[1] as Dictionary
	_check(String(fp0.get("text", "")) == IslePartnerStrollScript.DLG_FINALE_BOTH, "t3_stop4_closing_text_both", String(fp0.get("text", "")))
	_check(String(fp1.get("text", "")) == IslePartnerStrollScript.DLG_FINALE_AGENT_INVITE, "t3_stop4_page1_agent_invite_verbatim", String(fp1.get("text", "")))
	k.ui_root.dialogue.finish_reveal_immediately()
	k.ui_root.dialogue.advance_or_select()
	_check(int(k.ui_root.dialogue.get("_page_idx")) == 1, "t3_stop4_advances_to_page1", "page_idx=%d" % int(k.ui_root.dialogue.get("_page_idx")))
	var fp1_choices: Array = fp1.get("choices", []) as Array
	var fp1_has_cabin: bool = false
	var fp1_has_copy_partner: bool = false
	var fp1_has_copy_hero: bool = false
	var fp1_has_free: bool = false
	for ch_v in fp1_choices:
		var ch: Dictionary = ch_v as Dictionary
		var cid_s: String = String(ch.get("id", ""))
		var lbl_s: String = String(ch.get("label", ""))
		if cid_s == "place_cabin_now":
			fp1_has_cabin = true
		elif cid_s == "copy_partner_agent" and lbl_s == IslePartnerStrollScript.CHOICE_COPY_PARTNER_AGENT:
			fp1_has_copy_partner = true
		elif cid_s == "copy_hero_agent" and lbl_s == IslePartnerStrollScript.CHOICE_COPY_HERO_AGENT:
			fp1_has_copy_hero = true
		elif cid_s == "finish_free":
			fp1_has_free = true
	_check(
		fp1_choices.size() == 4 and fp1_has_cabin and fp1_has_copy_partner and fp1_has_copy_hero and fp1_has_free,
		"t3_stop4_page1_choices_exact",
		str(fp1_choices)
	)
	k.ui_root.dialogue.close_dialogue("finish_free")
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_FINALE_FREE, "t3_stop4_finish_free_bubble", _partner_bubble_text(k))

	# Re-trigger finale and choose "copy_partner_agent" -> generates self-contained handoff prompt & Partner bubble
	IsleAgentHandoffScript.last_generated_prompt = ""
	var pa_fin: ValleyResidentActor = k.world_props.get_npc_actor("starter_uchi")
	st.call("_complete_finale", k, pa_fin)
	_check(k.ui_root.dialogue.is_open, "t3_stop4_retrigger_opens_dialogue")
	k.ui_root.dialogue.close_dialogue("copy_partner_agent")
	var handoff_p: String = IsleAgentHandoffScript.last_generated_prompt
	_check(
		not handoff_p.is_empty()
		and handoff_p.contains("starter_uchi")
		and handoff_p.contains("mvr_")
		and handoff_p.contains("127.0.0.1:")
		and handoff_p.contains("mai_valley_mcp.py")
		and handoff_p.contains("session.authenticate")
		and handoff_p.contains("self.observe")
		and handoff_p.contains("action.submit"),
		"t3_stop4_copy_partner_agent_prompt_complete",
		"len=%d" % handoff_p.length()
	)
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_COPIED_AGENT, "t3_stop4_copy_partner_agent_bubble", _partner_bubble_text(k))

	# Verify Settings Modal Tab 1 ("伙伴接入") _issue_token_for_selected() generates handoff prompt AND preserves raw fallback file
	k.ui_root.open_settings("maibot")
	var sm: Control = k.ui_root.settings_modal
	sm.set("_selected_resident_idx", 0)
	IsleAgentHandoffScript.last_generated_prompt = ""
	sm.call("_issue_token_for_selected")
	var raw_clover_tok: String = FileAccess.get_file_as_string(OS.get_user_data_dir().path_join("issued_token_clover.txt")).strip_edges()
	var sm_fb: String = String(sm.get("_feedback_text"))
	_check(
		raw_clover_tok.begins_with("mvr_")
		and not raw_clover_tok.contains("\n")
		and IsleAgentHandoffScript.last_generated_prompt.contains(raw_clover_tok)
		and (sm_fb == "已复制接入说明" or sm_fb == "已存本地目录"),
		"t3_settings_modal_issue_generates_prompt_and_preserves_raw_token",
		"fb=%s tok_prefix=%s" % [sm_fb, raw_clover_tok.substr(0, 8)]
	)
	sm.call("close_modal")
	_check(not bool(sm.get("is_open")), "t3_stop4_settings_modal_closed")

	# Real Loopback TCP Socket E2E Proof: extract Python script from copied prompt & execute exact JSON-RPC calls live
	var gw_live: Node = k.resident_gateway
	var prev_tcp_dis: bool = bool(gw_live.get("tcp_disabled_by_flag"))
	gw_live.set("tcp_disabled_by_flag", false)
	var listen_ok: bool = bool(gw_live.call("start_listening_from_kernel", 0))
	var live_port: int = int(gw_live.get("active_port"))
	_check(listen_ok and live_port > 0, "t3_tcp_e2e_gateway_listening", "ok=%s port=%d" % [str(listen_ok), live_port])
	var cres_live: Dictionary = k.copy_coding_agent_connect_prompt("starter_uchi")
	var live_prompt: String = String(cres_live.get("prompt", ""))
	var live_tok: String = String(cres_live.get("token", ""))
	var py_start: int = live_prompt.find("```python\n")
	var py_end: int = live_prompt.find("\n```", py_start + 10) if py_start >= 0 else -1
	var py_code: String = live_prompt.substr(py_start + 10, py_end - (py_start + 10)) if (py_start >= 0 and py_end > py_start) else ""
	var py_file: String = OS.get_user_data_dir().path_join("handoff_prompt_probe.py")
	var py_syntax_ok: bool = false
	if not py_code.is_empty():
		var pf: FileAccess = FileAccess.open(py_file, FileAccess.WRITE)
		if pf != null:
			pf.store_string(py_code + "\n")
			pf.close()
			var py_out: Array = []
			var py_rc: int = OS.execute("python3", PackedStringArray(["-m", "py_compile", py_file]), py_out, true)
			py_syntax_ok = (py_rc == 0)
	_check(
		bool(cres_live.get("ok", false))
		and int(cres_live.get("port", 0)) == live_port
		and py_code.contains(live_tok)
		and py_code.contains("DEFAULT_PORT = %d" % live_port)
		and py_syntax_ok,
		"t3_tcp_e2e_extracted_python_compiles",
		"ok=%s port=%d py_len=%d py_syntax=%s" % [str(cres_live.get("ok", false)), int(cres_live.get("port", 0)), py_code.length(), str(py_syntax_ok)]
	)
	var tcp_peer := StreamPeerTCP.new()
	var conn_err: int = tcp_peer.connect_to_host("127.0.0.1", live_port)
	var conn_deadline: int = Time.get_ticks_msec() + 3000
	while conn_err == OK and Time.get_ticks_msec() < conn_deadline:
		gw_live.call("poll_once")
		tcp_peer.poll()
		if tcp_peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			break
		OS.delay_msec(2)
	var read_buf: Array[String] = [""]
	var auth_r: Dictionary = _tcp_rpc_call(tcp_peer, gw_live, read_buf, 1, "session.authenticate", {
		"char_id": "starter_uchi",
		"token": live_tok,
		"lease_ttl_ms": 60000,
	})
	var obs_r: Dictionary = _tcp_rpc_call(tcp_peer, gw_live, read_buf, 2, "self.observe", {})
	var act_r: Dictionary = _tcp_rpc_call(tcp_peer, gw_live, read_buf, 3, "action.submit", {
		"request_id": "hello_%d_1" % int(obs_r.get("world_epoch", 1)),
		"epoch": int(obs_r.get("world_epoch", 1)),
		"lease_id": String(auth_r.get("lease_id", "")),
		"control_gen": int(obs_r.get("control_gen", 0)),
		"verb": "react",
		"args": {"reaction": "happy"},
	})
	var rel_r: Dictionary = _tcp_rpc_call(tcp_peer, gw_live, read_buf, 4, "session.release", {
		"lease_id": String(auth_r.get("lease_id", "")),
	})
	tcp_peer.disconnect_from_host()
	gw_live.call("stop_listening")
	gw_live.set("tcp_disabled_by_flag", prev_tcp_dis)
	gw_live.call("revoke_resident", "starter_uchi")
	gw_live.call("revoke_resident", "clover")
	_check(
		bool(auth_r.get("ok", false))
		and not String(auth_r.get("lease_id", "")).is_empty()
		and int(obs_r.get("world_epoch", 0)) >= 1
		and String(obs_r.get("char_id", "")) == "starter_uchi"
		and bool(act_r.get("ok", false))
		and bool(rel_r.get("ok", false)),
		"t3_tcp_e2e_auth_observe_react_release_ok",
		"auth=%s obs_cid=%s act=%s rel=%s" % [str(auth_r), String(obs_r.get("char_id", "")), str(act_r), str(rel_r)]
	)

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

	# Settled homestead Stop 4:
	# (a) Without any Agent experience yet -> opens 1-page DLG_FINALE_SETTLED_AGENT_INVITE
	_check(not IslePartnerStrollScript._has_any_agent_experience(k), "t4_settled_no_agent_exp_initially")
	st.call("_enter_step", k, IslePartnerStrollScript.STEP_FINALE, false)
	_tick_partner_arrival(k)
	k.teleport_player_to_cell(plan["finale_partner_cell"] as Vector2i)
	st.call("tick", k, 0.25)
	_check(not bool(st.call("is_active")) and bool(k.ui_root.dialogue.is_open), "t4_settled_finale_no_agent_opens_invite_dialogue")
	var s_pages: Array = k.ui_root.dialogue._pages as Array
	var sp0: Dictionary = s_pages[0] as Dictionary if not s_pages.is_empty() else {}
	var sp0_choices: Array = sp0.get("choices", []) as Array
	_check(
		s_pages.size() == 1
		and String(sp0.get("text", "")) == IslePartnerStrollScript.DLG_FINALE_SETTLED_AGENT_INVITE
		and sp0_choices.size() == 3
		and String((sp0_choices[0] as Dictionary).get("id", "")) == "copy_partner_agent"
		and String((sp0_choices[0] as Dictionary).get("label", "")) == IslePartnerStrollScript.CHOICE_COPY_PARTNER_AGENT
		and String((sp0_choices[1] as Dictionary).get("id", "")) == "copy_hero_agent"
		and String((sp0_choices[1] as Dictionary).get("label", "")) == IslePartnerStrollScript.CHOICE_COPY_HERO_AGENT
		and String((sp0_choices[2] as Dictionary).get("id", "")) == "finish_free"
		and String((sp0_choices[2] as Dictionary).get("label", "")) == IslePartnerStrollScript.CHOICE_FINISH_FREE,
		"t4_settled_finale_invite_page_and_choices_exact",
		"pages=%d text=%s choices=%s" % [s_pages.size(), String(sp0.get("text", "")), str(sp0_choices)]
	)
	k.ui_root.dialogue.close_dialogue("finish_free")
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_FINALE_FREE, "t4_settled_finale_invite_finish_free_bubble", _partner_bubble_text(k))

	# (b) With an Agent credential issued -> finishes via bubble only (NO modal dialogue!)
	k.resident_gateway.call("issue_credential", "starter_uchi")
	_check(IslePartnerStrollScript._has_any_agent_experience(k), "t4_settled_credential_sets_agent_exp")
	st.call("start", k, false)
	st.call("_enter_step", k, IslePartnerStrollScript.STEP_FINALE, false)
	_tick_partner_arrival(k)
	var plan_settled_2: Dictionary = st.call("get_plan") as Dictionary
	k.teleport_player_to_cell(plan_settled_2["finale_partner_cell"] as Vector2i)
	st.call("tick", k, 0.25)
	_check(not bool(st.call("is_active")) and not k.ui_root.dialogue.is_open, "t4_settled_finale_with_agent_no_modal_dialogue")
	_check(_partner_bubble_text(k) == IslePartnerStrollScript.BUBBLE_FINALE_SETTLED, "t4_settled_finale_bubble", _partner_bubble_text(k))
	k.resident_gateway.call("revoke_resident", "starter_uchi")
	_check(not IslePartnerStrollScript._has_any_agent_experience(k), "t4_settled_revoke_restores_clean_state")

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


func _find_small_talk_tip_by_text(text_s: String) -> String:
	for entry: Dictionary in IslePartnerSmallTalkScript.TIPS:
		if String(entry.get("text", "")) == text_s:
			return String(entry.get("id", ""))
	return ""


func _find_small_talk_entry_by_id(tip_id: String) -> Dictionary:
	for entry: Dictionary in IslePartnerSmallTalkScript.TIPS:
		if String(entry.get("id", "")) == tip_id:
			return entry
	return {}


func _dialogue_has_choice(dlg: Control, choice_id: String, expected_label: String = "") -> bool:
	var pages: Array = dlg.get("_pages") as Array
	if pages.is_empty():
		return false
	var p0: Dictionary = pages[0] as Dictionary
	var choices: Array = p0.get("choices", []) as Array
	for ch_v in choices:
		var ch: Dictionary = ch_v as Dictionary
		if String(ch.get("id", "")) == choice_id:
			if expected_label.is_empty() or String(ch.get("label", "")) == expected_label:
				return true
	return false


func _test_6_offline_partner_small_talk_tips() -> void:
	# 1. Catalog & 5-Tier UI Layout Audit
	var tips: Array[Dictionary] = IslePartnerSmallTalkScript.TIPS
	_check(tips.size() == 29, "t6_catalog_has_29_tips", "size=%d" % tips.size())
	_check(
		IslePartnerSmallTalkScript.CHOICE_SMALL_TALK_ID == "small_talk"
		and IslePartnerSmallTalkScript.CHOICE_SMALL_TALK_LABEL == "随便聊聊"
		and IslePartnerSmallTalkScript.CHOICE_MORE_ID == "more_talk"
		and IslePartnerSmallTalkScript.CHOICE_MORE_LABEL == "再聊两句"
		and IslePartnerSmallTalkScript.CHOICE_END_ID == "end_talk"
		and IslePartnerSmallTalkScript.CHOICE_END_LABEL == "先聊到这",
		"t6_choice_constants_verbatim"
	)
	var uniq_ids: Dictionary = {}
	var all_non_empty: bool = true
	for entry: Dictionary in tips:
		var tid: String = String(entry.get("id", ""))
		var txt: String = String(entry.get("text", ""))
		if tid.is_empty() or txt.is_empty() or uniq_ids.has(tid):
			all_non_empty = false
		uniq_ids[tid] = true
	_check(all_non_empty and uniq_ids.size() == 29, "t6_all_29_ids_unique_and_non_empty", "uniq=%d" % uniq_ids.size())

	var k: IsleKernelScript = _boot_fresh_checkin("small_talk_isl", false, 0)
	k.ui_root.dialogue.close_dialogue("skip_stroll")
	var dlg: Control = k.ui_root.dialogue
	var tier_sizes: Array[Vector2] = [
		Vector2(1320, 828),
		Vector2(660, 414),
		Vector2(640, 360),
		Vector2(540, 360),
		Vector2(440, 276),
	]
	var audit_entries: Array[Dictionary] = []
	for entry: Dictionary in tips:
		audit_entries.append({
			"id": String(entry.get("id", "")),
			"text": String(entry.get("text", "")),
			"choices": [
				{"id": "more_talk", "label": "再聊两句"},
				{"id": "end_talk", "label": "先聊到这"},
			],
		})
	audit_entries.append({
		"id": "finale_agent_invite",
		"text": IslePartnerStrollScript.DLG_FINALE_AGENT_INVITE,
		"choices": [
			{"id": "place_cabin_now", "label": IslePartnerStrollScript.CHOICE_PLACE_CABIN},
			{"id": "copy_partner_agent", "label": IslePartnerStrollScript.CHOICE_COPY_PARTNER_AGENT},
			{"id": "copy_hero_agent", "label": IslePartnerStrollScript.CHOICE_COPY_HERO_AGENT},
			{"id": "finish_free", "label": IslePartnerStrollScript.CHOICE_FINISH_FREE},
		],
	})
	audit_entries.append({
		"id": "finale_settled_agent_invite",
		"text": IslePartnerStrollScript.DLG_FINALE_SETTLED_AGENT_INVITE,
		"choices": [
			{"id": "copy_partner_agent", "label": IslePartnerStrollScript.CHOICE_COPY_PARTNER_AGENT},
			{"id": "copy_hero_agent", "label": IslePartnerStrollScript.CHOICE_COPY_HERO_AGENT},
			{"id": "finish_free", "label": IslePartnerStrollScript.CHOICE_FINISH_FREE},
		],
	})
	audit_entries.append({
		"id": "finale_both",
		"text": IslePartnerStrollScript.DLG_FINALE_BOTH,
		"choices": [
			{"id": "place_cabin_now", "label": IslePartnerStrollScript.CHOICE_PLACE_CABIN},
			{"id": "finish_free", "label": IslePartnerStrollScript.CHOICE_FINISH_FREE},
		],
	})
	var layout_ok_count: int = 0
	var layout_fail_detail: String = ""
	var width_ok_count: int = 0
	var width_fail_detail: String = ""
	for sz: Vector2 in tier_sizes:
		dlg.size = sz
		var is_hi_raw: bool = (sz.x >= 960.0 and sz.y >= 600.0)
		var fsz: int = 24 if is_hi_raw else 12
		var pad_x: float = 16.0 if fsz == 24 else 12.0
		var lcd_pad_x: float = 14.0 if fsz == 24 else 10.0
		var max_lines: int = 3 if is_hi_raw else 4
		var bounds := Rect2(Vector2.ZERO, sz)
		for a_entry: Dictionary in audit_entries:
			var tid: String = String(a_entry.get("id", ""))
			k.ui_root.open_dialogue([{
				"speaker_id": "starter_uchi",
				"speaker_name": k.db.get_npc_name("starter_uchi"),
				"text": String(a_entry.get("text", "")),
				"choices": a_entry.get("choices", []) as Array,
			}])
			dlg.call("finish_reveal_immediately")
			dlg.queue_redraw()
			await process_frame
			var lines: Array = dlg.get("_cached_rich_lines") as Array
			var box_r: Rect2 = dlg.get("_box_rect") as Rect2
			var ch_r: Rect2 = dlg.get("_choices_panel_rect") as Rect2
			var lcd_w: float = box_r.size.x - lcd_pad_x * 2.0
			var max_inner_px: float = lcd_w - pad_x * 2.0 - 4.0
			var lines_ok: bool = (not lines.is_empty()) and lines.size() <= max_lines
			var ch_in_bounds: bool = ch_r.has_area() and ch_r.position.x >= -0.5 and ch_r.position.y >= -0.5 and ch_r.end.x <= bounds.end.x + 0.5 and ch_r.end.y <= bounds.end.y + 0.5
			var no_overlap: bool = not ch_r.intersects(box_r)
			var all_lines_width_ok: bool = true
			for li in range(lines.size()):
				var ln_toks: Array = lines[li] as Array
				var m_px: float = M.measure_rich_tokens_px(ln_toks, fsz)
				var font_px: float = _measure_line_font_ground_truth(ln_toks, fsz)
				if font_px > max_inner_px or absf(m_px - font_px) > 1.0:
					all_lines_width_ok = false
					if width_fail_detail.is_empty():
						width_fail_detail = "%s@%dx%d line[%d] m_px=%.1f font_px=%.1f max_inner=%.1f" % [tid, int(sz.x), int(sz.y), li, m_px, font_px, max_inner_px]
					break
			if all_lines_width_ok:
				width_ok_count += 1
			if lines_ok and ch_in_bounds and no_overlap:
				layout_ok_count += 1
			elif layout_fail_detail.is_empty():
				layout_fail_detail = "%s@%dx%d lines=%d/%d box=%s ch=%s" % [tid, int(sz.x), int(sz.y), lines.size(), max_lines, str(box_r), str(ch_r)]
		dlg.call("close_dialogue", "end_talk")
	_check(
		layout_ok_count == audit_entries.size() * tier_sizes.size(),
		"t6_all_32_prompts_fit_5_viewport_tiers",
		"ok=%d/%d %s" % [layout_ok_count, audit_entries.size() * tier_sizes.size(), layout_fail_detail]
	)
	_check(
		width_ok_count == audit_entries.size() * tier_sizes.size(),
		"t6_all_32_prompts_pixel_exact_right_edge_5_tiers",
		"ok=%d/%d %s" % [width_ok_count, audit_entries.size() * tier_sizes.size(), width_fail_detail]
	)

	# 2. Dialogue Menu & Multi-Turn Cycling ("随便聊聊" -> "再聊两句" x 15 -> "先聊到这")
	_check(k.get("_interior_stage") == null, "t6_interior_stage_unbuilt_before_dialogue")
	k._open_partner_dialogue()
	_check(bool(dlg.get("is_open")), "t6_partner_dialogue_opened_offline")
	_check(k.get("_interior_stage") == null, "t6_partner_dialogue_keeps_interior_stage_lazy_outdoors")
	_check(_dialogue_has_choice(dlg, "small_talk", "随便聊聊") and not _dialogue_has_choice(dlg, "greet"), "t6_offline_menu_has_small_talk_no_greet")
	var chats_before: int = int(k.nook_miles.stats.get("partner_chats", 0))
	k.partner_small_talk.call("reset_runtime")
	k.partner_small_talk.call("seed_for_test", 20260404)
	dlg.call("close_dialogue", "small_talk")
	var chats_after_start: int = int(k.nook_miles.stats.get("partner_chats", 0))
	_check(chats_after_start == chats_before + 1, "t6_small_talk_increments_partner_chats_once", "before=%d after=%d" % [chats_before, chats_after_start])
	_check(
		bool(dlg.get("is_open"))
		and _dialogue_has_choice(dlg, "more_talk", "再聊两句")
		and _dialogue_has_choice(dlg, "end_talk", "先聊到这"),
		"t6_small_talk_opens_with_more_and_end_choices"
	)
	_check(_partner_bubble_text(k).is_empty(), "t6_small_talk_overhead_bubble_symbol_only_turn0", _partner_bubble_text(k))
	var seen_ids: Dictionary = {}
	var first_tid: String = _find_small_talk_tip_by_text(String(dlg.get("_full_text")))
	_check(not first_tid.is_empty(), "t6_turn0_matches_verbatim_catalog")
	if not first_tid.is_empty():
		seen_ids[first_tid] = true
	var bubble_silent_all: bool = true
	for _turn in range(15):
		dlg.call("close_dialogue", "more_talk")
		if not _partner_bubble_text(k).is_empty():
			bubble_silent_all = false
		var tid_i: String = _find_small_talk_tip_by_text(String(dlg.get("_full_text")))
		if not tid_i.is_empty():
			seen_ids[tid_i] = true
	_check(seen_ids.size() == 16, "t6_16_turns_distinct_non_repeating_tips", "seen=%d" % seen_ids.size())
	_check(int(k.nook_miles.stats.get("partner_chats", 0)) == chats_before + 1, "t6_more_talk_does_not_reincrement_partner_chats", "chats=%d" % int(k.nook_miles.stats.get("partner_chats", 0)))
	_check(bubble_silent_all, "t6_all_15_more_turns_symbol_only_bubble")
	dlg.call("close_dialogue", "end_talk")
	_check(not bool(dlg.get("is_open")), "t6_end_talk_closes_dialogue_cleanly")

	# 3. Contextual Biome / Weather / Settlement Filtering
	var st: RefCounted = k.partner_small_talk
	var e_sea: Dictionary = _find_small_talk_entry_by_id("tip_island_sea")
	var e_lake: Dictionary = _find_small_talk_entry_by_id("tip_lake_region")
	var e_rain: Dictionary = _find_small_talk_entry_by_id("tip_rain")
	var e_morn: Dictionary = _find_small_talk_entry_by_id("tip_morning")
	var e_night: Dictionary = _find_small_talk_entry_by_id("tip_night")
	var e_cabin: Dictionary = _find_small_talk_entry_by_id("tip_cabin_fitting")
	var e_reloc: Dictionary = _find_small_talk_entry_by_id("tip_free_relocate")
	var e_tent: Dictionary = _find_small_talk_entry_by_id("tip_renovation_reserve")
	var e_house: Dictionary = _find_small_talk_entry_by_id("tip_rowhouse_facade")

	_check(
		bool(st.call("is_tip_eligible", e_sea, k)) and not bool(st.call("is_tip_eligible", e_lake, k)),
		"t6_biome_sea_island_only"
	)

	# Time-of-day & rain predicates via real IsleClock sim_now_utc_override
	var orig_utc: int = k.clock.sim_now_utc_override
	var day_base_utc: int = orig_utc - posmod(orig_utc + k.clock.timezone_offset_sec, 86400)
	k.clock.sim_now_utc_override = day_base_utc + 7 * 3600
	_check(bool(st.call("is_tip_eligible", e_morn, k)) and not bool(st.call("is_tip_eligible", e_night, k)), "t6_time_morning_eligible_night_false")
	k.clock.sim_now_utc_override = day_base_utc + 14 * 3600
	_check(not bool(st.call("is_tip_eligible", e_morn, k)) and not bool(st.call("is_tip_eligible", e_night, k)), "t6_time_afternoon_neither_morning_nor_night")
	k.clock.sim_now_utc_override = day_base_utc + 21 * 3600
	_check(bool(st.call("is_tip_eligible", e_night, k)) and not bool(st.call("is_tip_eligible", e_morn, k)), "t6_time_night_eligible_morning_false")

	var found_rain: bool = false
	var found_dry: bool = false
	var rain_utc: int = orig_utc
	var dry_utc: int = orig_utc
	for h_off in range(0, 240):
		var cand_utc: int = day_base_utc + h_off * 3600
		k.clock.sim_now_utc_override = cand_utc
		var is_r: bool = k.is_currently_raining_liquid()
		if is_r and not found_rain:
			found_rain = true
			rain_utc = cand_utc
		elif (not is_r) and not found_dry:
			found_dry = true
			dry_utc = cand_utc
		if found_rain and found_dry:
			break
	if found_rain:
		k.clock.sim_now_utc_override = rain_utc
		_check(bool(st.call("is_tip_eligible", e_rain, k)), "t6_rain_predicate_true_when_raining")
	else:
		_check(false, "t6_rain_predicate_true_when_raining", "no rain hour found in 240h scan")
	if found_dry:
		k.clock.sim_now_utc_override = dry_utc
		_check(not bool(st.call("is_tip_eligible", e_rain, k)), "t6_rain_predicate_false_when_dry")
	else:
		_check(false, "t6_rain_predicate_false_when_dry", "no dry hour found in 240h scan")
	k.clock.sim_now_utc_override = orig_utc

	# Settlement predicates: unsettled -> tent+cabin -> upgraded house
	_check(
		bool(st.call("is_tip_eligible", e_reloc, k))
		and not bool(st.call("is_tip_eligible", e_cabin, k))
		and not bool(st.call("is_tip_eligible", e_tent, k))
		and not bool(st.call("is_tip_eligible", e_house, k)),
		"t6_settlement_unsettled_predicates"
	)
	k.villagers.cabin_pending = false
	k.onboarding.tent_pending = false
	k.home.stage = 0
	_check(
		not bool(st.call("is_tip_eligible", e_reloc, k))
		and bool(st.call("is_tip_eligible", e_cabin, k))
		and bool(st.call("is_tip_eligible", e_tent, k))
		and not bool(st.call("is_tip_eligible", e_house, k)),
		"t6_settlement_tent_and_cabin_open_predicates"
	)
	k.home.stage = 1
	_check(
		not bool(st.call("is_tip_eligible", e_tent, k))
		and bool(st.call("is_tip_eligible", e_house, k)),
		"t6_settlement_has_house_predicates"
	)
	# Restore unsettled flags so subsequent commits/ticks stay save-valid without warnings
	k.home.stage = 0
	k.onboarding.tent_pending = true
	k.villagers.cabin_pending = true

	# 4. Live Agent / MaiBot Yield & Offline Silence Preservation
	var gw: Node = k.resident_gateway
	var creds: Dictionary = gw.call("issue_credential", "starter_uchi") as Dictionary
	var cd: Dictionary = {"id": 901}
	var auth: Dictionary = gw.call("_handle_authenticate", cd, {"char_id": "starter_uchi", "token": String(creds.get("token", "")), "lease_ttl_ms": 60000}, Time.get_ticks_msec()) as Dictionary
	_check(bool(auth.get("ok", false)) and k._is_partner_live_ai_online(), "t6_gateway_lease_sets_live_ai_online", str(auth))
	k._open_partner_dialogue()
	_check(
		_dialogue_has_choice(dlg, "greet", "打个招呼") and not _dialogue_has_choice(dlg, "small_talk"),
		"t6_gateway_online_yields_small_talk_to_greet"
	)
	dlg.call("close_dialogue", "")
	k._open_partner_small_talk(true)
	_check(not bool(dlg.get("is_open")), "t6_gateway_online_small_talk_is_noop")
	gw.call("revoke_resident", "starter_uchi")
	_check(not k._is_partner_live_ai_online(), "t6_gateway_revoke_restores_offline")
	k._open_partner_dialogue()
	_check(_dialogue_has_choice(dlg, "small_talk", "随便聊聊") and not _dialogue_has_choice(dlg, "greet"), "t6_gateway_revoke_restores_small_talk")
	dlg.call("close_dialogue", "")

	var fake_mb := _FakeMaiBotCompanion.new()
	fake_mb.bound_resident_id = "starter_uchi"
	fake_mb.ready_flag = true
	k._maibot_companion = fake_mb
	_check(k._is_partner_live_ai_online(), "t6_maibot_ready_bound_partner_sets_live_ai_online")
	k._open_partner_dialogue()
	_check(_dialogue_has_choice(dlg, "greet", "打个招呼") and not _dialogue_has_choice(dlg, "small_talk"), "t6_maibot_online_yields_small_talk_to_greet")
	dlg.call("close_dialogue", "")
	k._open_partner_small_talk(true)
	_check(not bool(dlg.get("is_open")), "t6_maibot_online_small_talk_is_noop")
	fake_mb.bound_resident_id = "clover"
	_check(not k._is_partner_live_ai_online(), "t6_maibot_bound_to_other_resident_keeps_partner_offline")
	fake_mb.bound_resident_id = "starter_uchi"
	fake_mb.ready_flag = false
	_check(not k._is_partner_live_ai_online(), "t6_maibot_not_ready_keeps_partner_offline")
	k._maibot_companion = null
	fake_mb.free()

	# Direct world quick-wave ("打招呼") stays non-modal symbol-only
	k._talk_to_npc("starter_uchi")
	_check(not bool(dlg.get("is_open")) and _partner_bubble_text(k).is_empty(), "t6_direct_world_wave_stays_non_modal_symbol_only")

	k.shutdown_kernel()
	k.queue_free()
	await process_frame

	# Lake biome check
	var k_lake: IsleKernelScript = _boot_fresh_checkin("small_talk_lake", true, 1)
	k_lake.ui_root.dialogue.close_dialogue("skip_stroll")
	var st_lake: RefCounted = k_lake.partner_small_talk
	_check(
		bool(st_lake.call("is_tip_eligible", e_lake, k_lake)) and not bool(st_lake.call("is_tip_eligible", e_sea, k_lake)),
		"t6_biome_lake_region_only"
	)
	k_lake.shutdown_kernel()
	k_lake.queue_free()
	await process_frame
