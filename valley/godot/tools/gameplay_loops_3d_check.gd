extends SceneTree
## Stage 5A Regression: Tool Preconditions (fishing_rod, watering_can, seeds),
## 3D World Visuals (apples, swimming fish shadows, 3D bobber/line, 3D garden crops),
## Shaking/Harvesting, Shore-Wait Fishing, Garden Smart-Click & Live Campfire Cooking.
## Run:
##   Godot --headless --audio-driver Dummy --fixed-fps 30 --path valley/godot --script res://tools/gameplay_loops_3d_check.gd -- --volatile-world

var checks := 0
var failures := 0


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--volatile-world"):
		print("Run with -- --volatile-world")
		quit(1)
		return
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + label)


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _wait_until(pred: Callable, max_frames: int = 360) -> bool:
	for _i in range(max_frames):
		if pred.call():
			return true
		await process_frame
	return false


func _run() -> void:
	var game_scn := load("res://scenes/main.tscn") as PackedScene
	var g = game_scn.instantiate()
	root.add_child(g)
	await _frames(8)
	await physics_frame
	g.autonomy_director.set_enabled(false)

	var ws = g.world_session
	var rt = g.gameplay_runtime
	var ci = g.command_input
	var hud = g.pocket_hud
	var life = g.autonomy_director
	var loader = g.scene_loader

	ws.world_mode = "formal"
	g.load_formal_starter_scene()
	await _frames(10)
	await physics_frame
	g.ensure_nav_graph_baked_now()

	var clover: ValleyResidentActor = loader.resident_actors[0] if not loader.resident_actors.is_empty() else null
	_check(clover != null and rt != null and rt.world_visuals != null, "formal scene loaded with Clover and ValleyWorldVisuals")

	# -------------------------------------------------------------------------
	# 1. Verify 3D fish shadows & 3D tree apples exist visually
	# -------------------------------------------------------------------------
	_check(rt.world_visuals._fish_swim_agents.size() >= 1, "3D swimming fish shadows spawned (%d)" % rt.world_visuals._fish_swim_agents.size())
	_check(rt.world_visuals._fruits_root.get_child_count() >= 1, "3D apples rendered on apple trees (%d)" % rt.world_visuals._fruits_root.get_child_count())

	var rod_mesh := ValleyPropForge.build_handheld_prop_node(loader.catalog, "fishing_rod")
	var apple_mesh := ValleyPropForge.build_handheld_prop_node(loader.catalog, "apple_fruit")
	_check(rod_mesh != null and String(rod_mesh.get_meta("prop_id", "")) == "fishing_rod", "ValleyPropForge builds dedicated fishing_rod handheld prop")
	_check(apple_mesh != null and String(apple_mesh.get_meta("prop_id", "")) == "apple_fruit", "ValleyPropForge builds dedicated apple_fruit handheld prop")
	if rod_mesh != null:
		rod_mesh.free()
	if apple_mesh != null:
		apple_mesh.free()

	# -------------------------------------------------------------------------
	# 2. Strict Fishing Rod Tool Precondition + Shore-Wait Timing
	# -------------------------------------------------------------------------
	var fish_cell: Vector2i = rt.world_visuals._fish_swim_agents[0]["cell"]
	_check(not rt.has_accessible_tool("clover", "fishing_rod"), "fresh ledger has no fishing_rod initially")

	ci._start_fishing_at_water_cell(fish_cell)
	await _frames(2)
	_check(rt.fishing.get_active_cast_for("clover").is_empty(), "fishing blocked cleanly when no fishing_rod in item_ledger")

	var denied_fish: Dictionary = life.execute_player_command("clover", {"verb": "fish", "target_pos": [0.0, 0.0, 2.0]}, "replace", "player")
	_check(not bool((denied_fish.get("dispatch", {}) as Dictionary).get("ok", true)) or rt.fishing.get_active_cast_for("clover").is_empty(), "autonomy fish command also blocked without fishing_rod")

	# Buy/grant real fishing_rod -> place Clover slightly inland -> click fish shadow -> must start walking_to_shore first!
	ws.item_ledger.create_item({
		"definition_id": "fishing_rod",
		"title": "轻木溪畔鱼竿",
		"kind": "tool",
		"block_id": "prop_fishing_rod",
		"handheld_prop": "fishing_rod",
		"owner_id": "player",
		"owner_scope": "public",
		"location": {"kind": "backpack", "holder_id": "player", "slot_idx": 0},
		"state": {"tool_type": "fishing_rod"},
	})
	_check(rt.has_accessible_tool("clover", "fishing_rod"), "has_accessible_tool finds real fishing_rod")

	clover.current_anchor_pos = Vector3(1.0, 0.0, 2.0)
	clover.global_position = Vector3(1.0, 0.0, 2.0)
	ci._start_fishing_at_water_cell(fish_cell)
	await _frames(2)
	var pre_cast: Dictionary = rt.fishing.get_active_cast_for("clover")
	_check(not pre_cast.is_empty() and String(pre_cast.get("phase", "")) == "walking_to_shore", "fishing starts in walking_to_shore while resident walks to water edge")

	var reached_shore := await _wait_until(func() -> bool:
		var cd: Dictionary = rt.fishing.get_active_cast_for("clover")
		return String(cd.get("phase", "")) in ["casting", "waiting", "nibbling", "biting", "reeling", "landed"]
	, 400)
	_check(reached_shore, "resident walks to shore and transitions cast to casting/waiting only on arrival")
	_check(clover.equipped_prop_id == "fishing_rod", "resident equips real 3D fishing_rod at water edge")
	await _frames(2)
	_check(rt.world_visuals._bobbers_root.get_child_count() >= 1, "3D fishing line and bobber spawned at water surface")
	life.execute_player_command("clover", {"verb": "stop"}, "replace", "player")
	await _frames(2)

	# -------------------------------------------------------------------------
	# 3. Tree Shake + Ground Pickup + Campfire Cooking Roasted Apple
	# -------------------------------------------------------------------------
	_check(ci._try_handle_special_asset_left_click("starter_tree_apple_01"), "left-click apple tree shakes tree cleanly")
	await _frames(2)
	var fallen_list: Array[Dictionary] = rt.foraging.list_fruits_in_scene(loader.current_scene_path, "world_ground")
	_check(fallen_list.size() == 1, "shaking tree drops 1 apple to world_ground")
	var fallen_uid: String = String(fallen_list[0].get("fruit_uid", ""))
	_check(ci._pickup_fruit_by_uid(fallen_uid), "clicking fallen apple harvests into player backpack")
	var player_apples: Array[Dictionary] = []
	for bit in ws.item_ledger.get_backpack_items_for("player"):
		if String(bit.get("kind", "")) == "fruit":
			player_apples.append(bit)
	_check(player_apples.size() == 1, "harvest_apple landed in player backpack")

	# Spawn campfire and open ValleyCookingModal
	loader.spawn_block_from_entry({
		"id": "prop_campfire_warm",
		"inst_uid": "test_campfire_01",
		"pos": [0.5, 0.0, 2.2],
		"rot_y": 0.0,
	}, false)
	await _frames(4)
	_check(ci._try_handle_special_asset_left_click("test_campfire_01"), "clicking campfire opens cooking modal")
	await _frames(2)
	_check(hud.active_modal == "cooking" and hud.cooking_modal.visible and hud.cooking_modal.station_kind == "campfire", "ValleyCookingModal opens in campfire mode")
	hud.open_modal("")

	var cook_res: Dictionary = rt.start_player_cooking("roasted_apple", "test_campfire_01", "clover")
	_check(bool(cook_res.get("ok", false)), "start_player_cooking succeeds with picked apple (%s)" % str(cook_res))
	var did: String = String(cook_res.get("dish_id", ""))
	for _ck in range(80):
		rt._tick_active_cooking(0.1)
		if String(rt.cooking.get_semi_finished_dish(did).get("status", "")) == "completed":
			break
	var fin_dish: Dictionary = rt.cooking.get_semi_finished_dish(did)
	_check(String(fin_dish.get("status", "")) == "completed", "campfire dish roasted_apple finishes cooking")
	var found_dish_item := false
	for pit in ws.item_ledger.get_backpack_items_for("player"):
		if String(pit.get("definition_id", "")) == "dish_roasted_apple":
			found_dish_item = true
			break
	_check(found_dish_item, "finished dish_roasted_apple saved into player backpack")
	_check(not ws.journal_ledger.query_entries("player", 20, "cooking").is_empty(), "finished cooking records real journal entry")

	# -------------------------------------------------------------------------
	# 4. Strict Watering Can Tool Precondition + 3D Garden Plant/Water/Harvest
	# -------------------------------------------------------------------------
	# Plant a carrot seed first
	ws.item_ledger.create_item({
		"definition_id": "seed_carrot",
		"title": "胡萝卜种子包",
		"kind": "seed",
		"block_id": "prop_seed_packet",
		"variant": "carrot",
		"owner_id": "player",
		"owner_scope": "private",
		"location": {"kind": "backpack", "holder_id": "player", "slot_idx": 1},
		"state": {"plant_species_id": "carrot", "consumable": true},
	})
	_check(ci._try_handle_special_asset_left_click("starter_garden_01"), "clicking empty garden bed with seed plants carrot cleanly")
	var plot_plants: Array[Dictionary] = rt.garden.list_plants_in_plot("starter_garden_01")
	_check(plot_plants.size() == 1 and rt.world_visuals._garden_root.get_child_count() >= 1, "planted carrot renders 3D sprout in garden bed")

	var pid: String = String(plot_plants[0].get("plant_id", ""))
	# Advance 1 day so plant needs watering today (day 2), but NO watering_can yet!
	rt.garden.advance_day_range(2, 2, {2: "clear"}, {2: "autumn"})
	if ws.world_clock != null:
		ws.world_clock.day_serial = 2
	ci._try_handle_special_asset_left_click("starter_garden_01")
	_check(int(rt.garden.get_plant(pid).get("last_watered_day", -999)) < 2, "watering garden blocked cleanly without watering_can")
	var denied_water: Dictionary = life.execute_player_command("clover", {"verb": "water", "target_uid": "starter_garden_01"}, "replace", "player")
	_check(int(rt.garden.get_plant(pid).get("last_watered_day", -999)) < 2 and not bool((denied_water.get("dispatch", {}) as Dictionary).get("ok", true)), "autonomy water command blocked cleanly without watering_can")

	# Grant real watering_can -> now watering succeeds!
	var can_cr: Dictionary = ws.item_ledger.create_item({
		"definition_id": "watering_can",
		"title": "红铜细嘴洒水壶",
		"kind": "tool",
		"block_id": "prop_watering_can",
		"handheld_prop": "watering_can",
		"owner_id": "player",
		"owner_scope": "public",
		"location": {"kind": "backpack", "holder_id": "player", "slot_idx": int(ws.item_ledger.find_free_backpack_slot("player"))},
		"state": {"tool_type": "watering_can"},
	})
	var water_click_ok: bool = ci._try_handle_special_asset_left_click("starter_garden_01")
	_check(int(rt.garden.get_plant(pid).get("last_watered_day", -999)) == 2, "watering garden succeeds once real watering_can exists (cr=%s click=%s plant=%s)" % [str(can_cr.get("ok")), str(water_click_ok), str(rt.garden.get_plant(pid))])

	# Advance days to maturity -> clicking harvests crop!
	rt.garden.advance_day_range(3, 5, {3: "clear", 4: "clear", 5: "clear"}, {3: "autumn", 4: "autumn", 5: "autumn"})
	if ws.world_clock != null:
		ws.world_clock.day_serial = 5
	ci._try_handle_special_asset_left_click("starter_garden_01")
	var got_carrot := false
	for pit2 in ws.item_ledger.get_backpack_items_for("player"):
		if String(pit2.get("definition_id", "")) == "harvest_carrot":
			got_carrot = true
			break
	_check(got_carrot, "clicking mature garden harvests real harvest_carrot into backpack")

	print("GAMEPLAY_LOOPS_3D_CHECK checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
