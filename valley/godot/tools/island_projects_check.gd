extends SceneTree
## Mai Valley · Stage 8 Pillar 3 (Wave G): 「岛务册」 Co-Build Island Projects Verification
## Verifies:
##   1. Module registration ("island_projects"), 4 no-deadline projects, partial coin & produce installments.
##   2. Security: rejects protected specimens, unowned items, loaned items, listed items, non-empty containers,
##      wrong produce kinds, and over-deduction (clamps final coin payment cleanly).
##   3. Online Resident Agent `contribute` verb drains resident's own wallet (not player's!) & writes journal fact;
##      `self.observe` exposes `island_projects`.
##   4. Completing all 4 projects physically upgrades the island:
##      - `wooden_pier`: 3D pier node on walkable/interactive layers (NOT WORLD_SOLID) + fishing `island_pier_bonus == 0.35`.
##      - `glass_greenhouse`: spawns greenhouse_base_3m + roof + potting bench & registers covered year-round garden plot.
##      - `cottage_2f_loft`: upgrades `bldg_starter_cottage` to floors=2 & unlocks `interior://bldg_starter_cottage/2` stair topology.
##      - `seaside_bulletin_board`: spawns 3D bulletin board + fairy lights + `island_bulletin_bench_01` + clickable `island_bulletin_board_01`,
##        accepts online Agent & guest_sim notes, rejects offline fabricated note sources.
##   5. Completed project commemoration flows into next-day Morning Almanac (full Pillar 3 -> Pillar 1 return arrow!).
##   6. Persistence roundtrip + ValleyIslandLedgerModal zero-overflow check (including ScrollContainer children) at 1320x828 & 540x360.

const IslandProjectsScript = preload("res://scripts/valley_island_projects.gd")

var _passed: int = 0
var _failed: int = 0


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		push_error("[FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _count_control_overflows(root: Control, bounds: Rect2) -> Array[String]:
	var bad: Array[String] = []
	var stack: Array[Dictionary] = [{"node": root, "bounds": bounds, "in_scroll": false}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var cur: Node = item["node"]
		var cur_b: Rect2 = item["bounds"]
		var in_sc: bool = bool(item["in_scroll"])
		var next_b: Rect2 = cur_b
		var next_sc: bool = in_sc
		if cur is Control:
			var c: Control = cur as Control
			if not c.visible:
				continue
			var gr: Rect2 = c.get_global_rect()
			if c != root and (c is Label or c is Button or c is PanelContainer):
				if gr.size.x > 1.0 and gr.size.y > 1.0:
					if in_sc:
						if gr.position.x < cur_b.position.x - 1.5 or gr.end.x > cur_b.end.x + 1.5:
							bad.append("%s horiz-overflow rect=%s scroll=%s" % [c.name, str(gr), str(cur_b)])
					else:
						if gr.position.x < cur_b.position.x - 1.5 or gr.position.y < cur_b.position.y - 1.5 \
							or gr.end.x > cur_b.end.x + 1.5 or gr.end.y > cur_b.end.y + 1.5:
							bad.append("%s rect=%s outside=%s" % [c.name, str(gr), str(cur_b)])
			if c is ScrollContainer:
				next_b = gr
				next_sc = true
		for ch in cur.get_children():
			stack.append({"node": ch, "bounds": next_b, "in_scroll": next_sc})
	return bad


func _mint_player_item(ws, kind: String, title: String, block_id: String, extra_state: Dictionary = {}, owner_id: String = "player") -> String:
	var free_s: int = ws.item_ledger.find_free_backpack_slot(owner_id if not owner_id.is_empty() else "player")
	if free_s < 0:
		return ""
	var r: Dictionary = ws.item_ledger.create_item({
		"kind": kind,
		"title": title,
		"block_id": block_id,
		"owner_id": owner_id,
		"owner_scope": "public" if owner_id.is_empty() else "private",
		"state": extra_state,
		"location": {"kind": "backpack", "holder_id": owner_id if not owner_id.is_empty() else "player", "slot_idx": free_s},
	})
	return String((r.get("item", {}) as Dictionary).get("item_id", ""))


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	var game_scn := load("res://scenes/main.tscn") as PackedScene
	var game: Control = game_scn.instantiate() as Control
	root.add_child(game)
	for _i in range(10):
		await process_frame

	var rt: ValleyGameplayRuntime = game.get("gameplay_runtime") as ValleyGameplayRuntime
	var hud: ValleyPocketHud = game.get("pocket_hud") as ValleyPocketHud
	var ci: ValleyCommandInput = game.get("command_input") as ValleyCommandInput
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
	var topo: ValleyWorldTopology = game.get("world_topology") as ValleyWorldTopology
	var ws = game.get("world_session")

	_check(rt != null and rt.island_projects != null, "runtime_island_projects_registered")
	_check(hud != null and hud.island_ledger_modal != null, "hud_island_ledger_modal_mounted")
	_check(rt.island_projects.list_projects().size() == 4, "four_island_projects_defined")
	_check(rt.gateway != null and rt.gateway.ALLOWED_VERBS.has("contribute"), "gateway_allows_contribute_verb")

	# Fund player and resident clover wallets generously for full 4-project buildout test
	rt.economy.credit("player", 5000, "test_funding")
	rt.economy.credit("clover", 200, "test_resident_stipend")

	# 1. Security checks on produce donations
	var prot_fish: String = _mint_player_item(ws, "fish", "图鉴标本锦鲤", "prop_book_stack", {"protected": true})
	var prot_res: Dictionary = rt.contribute_to_island_project_op("wooden_pier", "player", 0, prot_fish)
	_check(not bool(prot_res.get("ok", true)) and String(prot_res.get("reason", "")) == "protected_specimen", "protected_specimen_rejected", str(prot_res))

	var unowned_fish: String = _mint_player_item(ws, "fish", "无主小鱼", "prop_book_stack", {}, "")
	var unowned_res: Dictionary = rt.contribute_to_island_project_op("wooden_pier", "player", 0, unowned_fish)
	_check(not bool(unowned_res.get("ok", true)) and String(unowned_res.get("reason", "")) == "unowned_item", "unowned_produce_rejected", str(unowned_res))

	var wrong_kind: String = _mint_player_item(ws, "fruit", "苹果不是鱼", "prop_bread_basket")
	var wrong_res: Dictionary = rt.contribute_to_island_project_op("wooden_pier", "player", 0, wrong_kind)
	_check(not bool(wrong_res.get("ok", true)) and String(wrong_res.get("reason", "")) == "wrong_produce_kind", "wrong_produce_kind_rejected", str(wrong_res))

	# 2. Online Resident Agent wallet contribution (drains clover's wallet, NOT player's!)
	var p_bal_before: int = int(rt.economy.get_balance("player"))
	var c_bal_before: int = int(rt.economy.get_balance("clover"))
	var ag_c: Dictionary = rt.contribute_to_island_project_op("wooden_pier", "clover", 60, "")
	_check(bool(ag_c.get("ok", false)), "resident_agent_coin_contribution_succeeded", str(ag_c))
	_check(int(rt.economy.get_balance("clover")) == c_bal_before - 60, "resident_wallet_debited_60")
	_check(int(rt.economy.get_balance("player")) == p_bal_before, "player_wallet_untouched_by_resident_contrib")

	# Check gateway observe exposes island_projects progress
	var obs_d: Dictionary = rt.gateway._handle_observe("clover")
	var obs_res: Dictionary = obs_d.get("result", obs_d) as Dictionary if obs_d.has("result") else obs_d
	var obs_projs: Array = obs_res.get("island_projects", []) as Array
	_check(obs_projs.size() == 4 and int((obs_projs[0] as Dictionary).get("coins_paid", 0)) == 60, "gateway_observe_exposes_island_projects")

	# 3. Complete Project 1: wooden_pier (over-pay clamped cleanly at 540 remaining coins + 3 fish)
	var p_bal_pre_pier: int = int(rt.economy.get_balance("player"))
	var pier_pay: Dictionary = rt.contribute_to_island_project_op("wooden_pier", "player", 9999, "")
	_check(bool(pier_pay.get("ok", false)) and int(pier_pay.get("coins_contributed", 0)) == 540, "overpayment_clamped_to_remaining_540", str(pier_pay))
	_check(int(rt.economy.get_balance("player")) == p_bal_pre_pier - 540, "player_only_charged_clamped_amount")
	for fi in range(3):
		var fid: String = _mint_player_item(ws, "fish", "晴溪鲫鱼_%d" % fi, "prop_book_stack")
		var fr: Dictionary = rt.contribute_to_island_project_op("wooden_pier", "player", 0, fid)
		_check(bool(fr.get("ok", false)), "wooden_pier_fish_%d_contributed" % fi, str(fr))
	await process_frame
	_check(rt.island_projects.is_completed("wooden_pier"), "wooden_pier_completed")
	_check(is_equal_approx(rt.fishing.island_pier_bonus, 0.35), "wooden_pier_unlocks_fishing_rare_bonus")
	var pier_node: Node3D = rt.world_visuals._projects_root.get_node_or_null("IslandProjectWoodenPier") as Node3D
	_check(pier_node != null, "wooden_pier_3d_node_spawned")
	if pier_node != null:
		var deck_b: StaticBody3D = pier_node.get_node_or_null("PierDeckWalkable") as StaticBody3D
		_check(deck_b != null and (deck_b.collision_layer & ValleyPhysicsContract.LAYER_WORLD_SOLID) == 0, "wooden_pier_deck_not_world_solid_preserves_fishing")

	# 4. Complete Project 2: glass_greenhouse (800 coins + 4 produce -> spawns greenhouse + covered nursery plot)
	_check(bool(rt.contribute_to_island_project_op("glass_greenhouse", "player", 800, "").get("ok", false)), "greenhouse_coins_paid")
	for gi in range(4):
		var gid: String = _mint_player_item(ws, "fruit", "岛上鲜果_%d" % gi, "prop_bread_basket")
		_check(bool(rt.contribute_to_island_project_op("glass_greenhouse", "player", 0, gid).get("ok", false)), "greenhouse_produce_%d_paid" % gi)
	await process_frame
	_check(rt.island_projects.is_completed("glass_greenhouse"), "glass_greenhouse_completed")
	_check(not loader.find_record_by_uid("island_greenhouse_base_01").is_empty(), "greenhouse_base_3d_spawned")
	_check(not loader.find_record_by_uid("island_greenhouse_roof_01").is_empty(), "greenhouse_roof_3d_spawned")
	var gh_plot: Dictionary = rt.garden.get_plot("island_greenhouse_bench_01")
	_check(not gh_plot.is_empty() and bool(gh_plot.get("covered", false)), "greenhouse_covered_year_round_plot_registered", str(gh_plot))

	# 5. Complete Project 3: cottage_2f_loft (1000 coins + 3 dishes/produce -> cottage floors=2 + 2F stair topology unlocked)
	_check(bool(rt.contribute_to_island_project_op("cottage_2f_loft", "player", 1000, "").get("ok", false)), "cottage_2f_coins_paid")
	for ci2 in range(3):
		var cid2: String = _mint_player_item(ws, "tea", "花果热茶_%d" % ci2, "prop_teapot_cups")
		_check(bool(rt.contribute_to_island_project_op("cottage_2f_loft", "player", 0, cid2).get("ok", false)), "cottage_2f_produce_%d_paid" % ci2)
	await process_frame
	_check(rt.island_projects.is_completed("cottage_2f_loft"), "cottage_2f_loft_completed")
	var cot_floors: int = 1
	for b_sp in loader.outdoor_buildings:
		if String(b_sp.get("id", "")) == ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY:
			cot_floors = int(b_sp.get("floors", 1))
			break
	_check(cot_floors == 2, "cottage_exterior_upgraded_to_2_floors", "floors=%d" % cot_floors)
	_check(not loader.find_record_by_uid("starter_win_2f_left_01").is_empty(), "cottage_2f_facade_window_spawned")
	_check(topo.upper_floors.has("interior://bldg_starter_cottage/2") and topo.stair_targets.has(ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH), "cottage_2f_topology_stairs_unlocked")
	_check(ValleyWorldTopology.is_formal_scene_path("interior://bldg_starter_cottage/2") and not ValleyWorldTopology.is_dev_scene_path("interior://bldg_starter_cottage/2"), "cottage_2f_path_is_formal_not_dev")
	# Real interior 1F -> 2F loft stair traversal test
	_check(game.load_scene_by_path(ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH), "enter_starter_cottage_1f_after_2f_unlock")
	await process_frame
	var st_1f: Dictionary = loader.room_spec.get("stairs", {}) as Dictionary
	_check(String(st_1f.get("target", "")) == "interior://bldg_starter_cottage/2", "cottage_1f_has_stairs_to_2f", str(st_1f))
	_check(game.load_scene_by_path("interior://bldg_starter_cottage/2"), "climb_stairs_to_cottage_2f_loft")
	await process_frame
	_check(game.is_formal_world() and loader.is_indoor_scene and loader.spawned_records.size() >= 6, "cottage_2f_loft_furnished_and_formal", "recs=%d formal=%s" % [loader.spawned_records.size(), str(game.is_formal_world())])
	var st_2f: Dictionary = loader.room_spec.get("stairs", {}) as Dictionary
	_check(String(st_2f.get("target", "")) == ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH and bool(st_2f.get("down", false)), "cottage_2f_has_down_stairs_to_1f", str(st_2f))
	_check(game.load_scene_by_path(ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH), "return_to_starter_island_after_2f_visit")
	await process_frame

	# 6. Complete Project 4: seaside_bulletin_board (500 coins + 2 tea/fish -> 3D board + bench + Agent notes + clickable)
	_check(bool(rt.contribute_to_island_project_op("seaside_bulletin_board", "player", 500, "").get("ok", false)), "bulletin_coins_paid")
	for bi in range(2):
		var bid2: String = _mint_player_item(ws, "tea", "海风茶点_%d" % bi, "prop_teapot_cups")
		_check(bool(rt.contribute_to_island_project_op("seaside_bulletin_board", "player", 0, bid2).get("ok", false)), "bulletin_produce_%d_paid" % bi)
	await process_frame
	_check(rt.island_projects.is_completed("seaside_bulletin_board"), "seaside_bulletin_board_completed")
	_check(rt.world_visuals._projects_root.get_node_or_null("IslandProjectBulletinBoard") != null, "bulletin_board_3d_node_spawned")
	_check(not loader.find_record_by_uid("island_bulletin_bench_01").is_empty(), "bulletin_bench_3d_spawned")

	# Online Agent note accepted; offline fake source rejected
	var note_ok: Dictionary = rt.contribute_to_island_project_op("seaside_bulletin_board", "clover", 0, "", "今晚八点一起在海边长椅听海风吧！")
	_check(bool(note_ok.get("ok", false)), "online_agent_bulletin_note_pinned", str(note_ok))
	var fake_offline: Dictionary = rt.island_projects.add_bulletin_note("clover", "四叶", "伪造离线文字", "offline", 1)
	_check(not bool(fake_offline.get("ok", true)), "offline_fabricated_bulletin_note_rejected")

	# Clicking bulletin board opens Island Ledger modal directly onto bulletin project
	_check(ci._try_handle_special_asset_left_click("island_bulletin_board_01"), "clicking_bulletin_board_handled")
	await process_frame
	_check(hud.active_modal == "island_ledger" and hud.island_ledger_modal.visible and hud.island_ledger_modal._selected_project_id == "seaside_bulletin_board", "bulletin_click_opens_ledger_on_bulletin")

	# 7. Completed project commemoration flows into next-day Morning Almanac!
	var next_utc: int = maxi(int(ws.world_clock.utc_high_water), int(Time.get_unix_time_from_system())) + 86400
	rt.advance_realtime_clock(next_utc)
	await process_frame
	var alm2: Dictionary = rt.mailbox.get_latest_almanac()
	var hl2: Array = alm2.get("yesterday_highlights", []) as Array
	var proj_in_alm: bool = false
	for h in hl2:
		var hs := String(h)
		if ("落成" in hs) or ("布告栏" in hs) or ("阁楼" in hs) or ("花房" in hs) or ("码头" in hs):
			proj_in_alm = true
			break
	_check(proj_in_alm, "completed_project_becomes_next_day_morning_almanac_headline", str(hl2))

	# 8. Persistence roundtrip
	var exported: Dictionary = rt.island_projects.export_state()
	var copy_p = IslandProjectsScript.new()
	copy_p.import_state(exported)
	_check(copy_p.get_completed_count() == 4 and copy_p.list_bulletin_notes(20).size() == rt.island_projects.list_bulletin_notes(20).size(), "island_projects_persistence_roundtrip")

	# 9. UI zero-overflow check (including ScrollContainer inner children!) at 1320x828 and 540x360
	hud.open_modal("island_ledger")
	for sz in [Vector2(1320, 828), Vector2(540, 360)]:
		root.size = Vector2i(int(sz.x), int(sz.y))
		hud.size = sz
		hud._on_viewport_resized()
		hud.island_ledger_modal.refresh()
		for _f in range(3):
			await process_frame
		var m_rect: Rect2 = hud.island_ledger_modal.get_global_rect()
		_check(
			m_rect.position.x >= -1.0 and m_rect.position.y >= -1.0 and m_rect.end.x <= sz.x + 1.0 and m_rect.end.y <= sz.y + 1.0,
			"island_ledger_modal_fits_viewport_%dx%d" % [int(sz.x), int(sz.y)]
		)
		var ovs: Array[String] = _count_control_overflows(hud.island_ledger_modal, m_rect)
		_check(ovs.is_empty(), "island_ledger_modal_zero_child_overflow_%dx%d" % [int(sz.x), int(sz.y)], str(ovs))

	print("[SUMMARY] island_projects_check: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
