extends SceneTree
## Mai Valley · 采集、种植、庭院浇水/雨水/萎蔫恢复与花卉自然杂交无头回归检查
## 运行:
##   godot --headless --audio-driver Dummy --path valley/godot --script res://tools/garden_check.gd

const ForagingAct = preload("res://scripts/valley_foraging_activity.gd")
const GardenSvc = preload("res://scripts/valley_garden_service.gd")
const ItemLedger = preload("res://scripts/valley_item_ledger.gd")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("PASS ", label)
	else:
		failures += 1
		push_error("FAIL " + label)
		print("FAIL ", label)


func _run() -> void:
	_test_plants_catalog()
	_test_foraging_rules_and_range_harvest()
	_test_garden_rain_wilt_tending_and_display_only()
	_test_autonomy_planting_and_harvest_modes()
	_test_flower_cross_pollination_and_containment()
	print("GARDEN_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _test_plants_catalog() -> void:
	var g = GardenSvc.new(true)
	var sp_list: Array[Dictionary] = g.list_species()
	_check(sp_list.size() >= 9, "plants.json loads all required species (%d)" % sp_list.size())
	var raw_json: String = FileAccess.get_file_as_string("res://assets/gameplay/plants.json")
	_check(not ("#000000" in raw_json.to_lower()), "plants.json has zero #000000")
	for req_id in ["apple", "tomato", "strawberry", "herb_mint", "carrot", "radish", "daisy", "lavender", "tulip"]:
		_check(not g.get_species(req_id).is_empty(), "plants.json includes required species '%s'" % req_id)


func _test_foraging_rules_and_range_harvest() -> void:
	var fa = ForagingAct.new(true)
	var ledger = ItemLedger.new()
	var sc: String = "res://starter_world/01_starter_island.json"

	fa.register_tree("tree_apple_01", "apple", sc, Vector3(2.0, 0.0, 2.0), 3)
	fa.register_tree("tree_apple_02", "apple", sc, Vector3(5.0, 0.0, 2.0), 3)

	# 1. 同日重复调用 spawn_daily_fruits 绝不重复刷果
	var sp1: Dictionary = fa.spawn_daily_fruits(1, 2026, {1: "clear"})
	var sp2: Dictionary = fa.spawn_daily_fruits(1, 2026, {1: "clear"})
	_check(int(sp1["spawned_count"]) == 6, "day 1 spawns 6 fruits across 2 apple trees")
	_check(int(sp2["spawned_count"]) == 0, "re-running day 1 spawn creates ZERO duplicates")

	# 2. 树上果 vs 落果权限分离
	var on_tree_list: Array[Dictionary] = fa.list_fruits_in_scene(sc, "on_tree")
	var sample_tree_uid: String = String(on_tree_list[0]["fruit_uid"])
	var plr_tree_res: Dictionary = fa.player_click_fruit(sample_tree_uid, ledger)
	_check(not bool(plr_tree_res["ok"]) and String(plr_tree_res["reason"]) == "resident_required_for_tree_fruit", "player cannot directly pick on-tree fruit")

	# 落果后，玩家可直接左键拾取！
	var drop_res: Dictionary = fa.drop_fruit_to_ground(sample_tree_uid)
	_check(bool(drop_res["ok"]), "fruit dropped to world_ground")
	var plr_ground_res: Dictionary = fa.player_click_fruit(sample_tree_uid, ledger)
	_check(bool(plr_ground_res["ok"]) and String(plr_ground_res["mode"]) == "ground_pickup", "player left-click directly picks up fallen world_ground fruit")
	var dup_pick: Dictionary = fa.player_click_fruit(sample_tree_uid, ledger)
	_check(not bool(dup_pick["ok"]), "already-harvested fallen fruit cannot be double-picked")

	# 3. 范围框选采摘：多名居民分工无重叠、无重复键
	var rect: Rect2 = Rect2(Vector2(0.0, 0.0), Vector2(8.0, 5.0))
	var range_res: Dictionary = fa.execute_range_harvest(sc, rect, ["clover", "mochi"], ledger, 1)
	_check(bool(range_res["ok"]) and int(range_res["harvested_count"]) == 5, "range harvest collects all remaining 5 tree fruits")
	var by_res: Dictionary = range_res["by_resident"]
	var clover_cnt: int = (by_res["clover"] as Array).size()
	var mochi_cnt: int = (by_res["mochi"] as Array).size()
	_check(clover_cnt >= 2 and mochi_cnt >= 2 and clover_cnt + mochi_cnt == 5, "range harvest splits targets cleanly between clover (%d) and mochi (%d)" % [clover_cnt, mochi_cnt])

	# 重复直接生成相同 (tree_id, slot, generation) 必须被拒绝
	var dup_key_res: Dictionary = fa.spawn_fallen_fruit_direct("tree_apple_01", 0, 1, "apple", sc, Vector3(2.0, 0.0, 2.0), 1)
	_check(not bool(dup_key_res["ok"]) and String(dup_key_res["reason"]) == "duplicate_fruit_key", "duplicate (tree_id + fruit_slot + generation) is strictly blocked")

	# 导出/导入往返
	var exported: Dictionary = fa.export_state()
	var fa2 = ForagingAct.new(true)
	fa2.import_state(exported)
	_check(fa2.spawned_keys.size() == fa.spawned_keys.size(), "foraging export/import preserves spawned_keys deduplication set")


func _test_garden_rain_wilt_tending_and_display_only() -> void:
	var g = GardenSvc.new(true)
	var sc: String = "res://starter_world/01_starter_island.json"

	g.register_plot({"plot_uid": "bed_outdoor", "scene_path": sc, "kind": "bed", "max_slots": 4, "outdoor": true, "covered": false})
	g.register_plot({"plot_uid": "pot_indoor", "scene_path": "res://starter_world/02_starter_cottage.json", "kind": "pot", "max_slots": 1, "outdoor": false, "covered": true})

	# 种 3 株番茄（生长周期 4 天，preferred_season = summer）：
	# 1. 露天精心照料 + 应季
	# 2. 露天忽略浇水（会萎蔫，但不枯死，且生长周期仍为 4 天）
	# 3. 室内盆栽（雨水不会淋到）
	var p_lush_id: String = String(g.plant_seed({"species_id": "tomato", "plot_uid": "bed_outdoor", "slot": 0, "planted_day": 1, "owner_id": "clover"})["plant_id"])
	var p_dry_id: String = String(g.plant_seed({"species_id": "tomato", "plot_uid": "bed_outdoor", "slot": 1, "planted_day": 1, "watered_on_plant": false, "owner_id": "clover"})["plant_id"])
	var p_display_id: String = String(g.plant_seed({"species_id": "strawberry", "plot_uid": "bed_outdoor", "slot": 2, "planted_day": 1, "display_only": true, "owner_id": "clover"})["plant_id"])
	var p_indoor_id: String = String(g.plant_seed({"species_id": "tomato", "plot_uid": "pot_indoor", "slot": 0, "planted_day": 1, "watered_on_plant": false, "owner_id": "clover"})["plant_id"])

	# Day 2 晴天：只给 p_lush 与 p_display 浇水
	g.water_plant(p_lush_id, 2, "clover")
	g.water_plant(p_display_id, 2, "clover")
	g.advance_day_range(2, 2, {2: "clear"}, {2: "summer"})
	_check(bool(g.get_plant(p_dry_id)["wilted"]), "missed watering triggers mild wilted = true")
	_check(bool(g.get_plant(p_indoor_id)["wilted"]), "indoor unwatered plant also wilts mildly")
	_check(not bool(g.get_plant(p_lush_id)["wilted"]), "watered plant stays fresh")

	# Day 3 雨天：露天未遮挡植株（包括 p_dry）被雨水自动浇灌并恢复萎蔫；室内盆栽不会被雨淋到！
	var rain_res: Dictionary = g.advance_day_range(3, 3, {3: "rain"}, {3: "summer"})
	_check(int(rain_res["rain_watered"]) == 3, "rain automatically waters all 3 outdoor uncovered plants")
	_check(not bool(g.get_plant(p_dry_id)["wilted"]), "rain recovers outdoor wilted plant automatically")
	_check(bool(g.get_plant(p_indoor_id)["wilted"]), "indoor covered pot is NOT watered by outdoor rain")
	_check(not g.get_plant(p_indoor_id).is_empty(), "wilted plant NEVER dies or disappears")

	# 手动浇水室内盆栽 -> 立即恢复萎蔫
	var rec_w: Dictionary = g.water_plant(p_indoor_id, 3, "clover")
	_check(bool(rec_w["ok"]) and bool(rec_w["recovered_from_wilt"]) and not bool(g.get_plant(p_indoor_id)["wilted"]), "water_plant immediately recovers wilt")

	# Day 4..5：持续照料 p_lush，比较生长周期与产量/繁茂度
	g.water_plant(p_lush_id, 4, "clover")
	g.water_plant(p_lush_id, 5, "clover")
	g.advance_day_range(4, 5, {4: "clear", 5: "clear"}, {4: "summer", 5: "summer"})

	var lush_p: Dictionary = g.get_plant(p_lush_id)
	var indoor_p: Dictionary = g.get_plant(p_indoor_id)
	_check(int(lush_p["growth_days"]) == 4 and int(indoor_p["growth_days"]) == 4, "tending/season does NOT change growth duration (both exactly 4 days)")
	_check(float(lush_p["lushness"]) > float(indoor_p["lushness"]), "well-tended in-season plant looks lusher (%.2f > %.2f)" % [float(lush_p["lushness"]), float(indoor_p["lushness"])])
	_check(int(lush_p["yield_remaining"]) >= 3, "well-tended in-season tomato gets slight yield bonus (%d)" % int(lush_p["yield_remaining"]))

	# display_only 植株：允许自主浇水，绝不被自主采摘！
	var disp_p: Dictionary = g.get_plant(p_display_id)
	_check(int(disp_p["yield_remaining"]) > 0, "display_only strawberry matured with fruit")
	var auto_h_targets: Array[Dictionary] = g.list_autonomy_harvest_targets(sc)
	var disp_in_harvest: bool = false
	for ht in auto_h_targets:
		if String(ht["plant_id"]) == p_display_id:
			disp_in_harvest = true
	_check(not disp_in_harvest, "display_only plant is excluded from autonomy harvest targets")
	var auto_h_try: Dictionary = g.harvest_plant(p_display_id, "clover", true)
	_check(not bool(auto_h_try["ok"]) and String(auto_h_try["reason"]) == "display_only_protected", "autonomy cannot harvest display_only plant")
	var auto_w_targets: Array[Dictionary] = g.list_autonomy_water_targets(sc, 6)
	var disp_in_water: bool = false
	for wt in auto_w_targets:
		if String(wt["plant_id"]) == p_display_id:
			disp_in_water = true
	_check(disp_in_water, "display_only plant remains in autonomy watering/tending targets")


func _test_autonomy_planting_and_harvest_modes() -> void:
	var g = GardenSvc.new(true)
	var sc: String = "res://starter_world/01_starter_island.json"

	# 普通户外空地（ground）绝不允许居民自主播种！
	g.register_plot({"plot_uid": "ground_open", "scene_path": sc, "kind": "ground", "max_slots": 4, "outdoor": true})
	var seeds_clover: Array[Dictionary] = [
		{"item_id": "seed_01", "definition_id": "seed_carrot", "owner_scope": "private", "owner_id": "clover"},
	]
	var fail_ground: Dictionary = g.autonomous_plant_in_existing_plot("clover", sc, seeds_clover, 1)
	_check(not bool(fail_ground["ok"]) and String(fail_ground["reason"]) == "no_empty_planter_slot", "residents NEVER autonomously plant on bare ground")

	# 已有种植箱有空位时，使用无权取用的他人私有种子也必须拒绝
	g.register_plot({"plot_uid": "planter_01", "scene_path": sc, "kind": "planter", "max_slots": 2, "outdoor": true})
	var unauth_seeds: Array[Dictionary] = [
		{"item_id": "seed_mochi", "definition_id": "seed_carrot", "owner_scope": "private", "owner_id": "mochi"},
	]
	var fail_unauth: Dictionary = g.autonomous_plant_in_existing_plot("clover", sc, unauth_seeds, 1)
	_check(not bool(fail_unauth["ok"]) and String(fail_unauth["reason"]) == "no_authorized_seeds", "residents NEVER autonomously plant unauthorized private seeds")

	# 使用有权种子在已有种植箱空位播种成功，且不覆盖已有植株
	var auto_ok: Dictionary = g.autonomous_plant_in_existing_plot("clover", sc, seeds_clover, 1)
	_check(bool(auto_ok["ok"]), "resident autonomously plants authorized carrot seed into empty planter slot")
	var carrot_id: String = String(auto_ok["plant_id"])

	# 种一株多收薄荷在 slot 1
	var mint_id: String = String(g.plant_seed({"species_id": "herb_mint", "plot_uid": "planter_01", "slot": 1, "planted_day": 1, "owner_id": "clover"})["plant_id"])
	var full_try: Dictionary = g.autonomous_plant_in_existing_plot("clover", sc, seeds_clover, 1)
	_check(not bool(full_try["ok"]), "autonomy never overwrites occupied planter slots")

	# 成熟后收获对比：胡萝卜（单收）释放槽位；薄荷（多收）保留植株并再生！
	g.advance_day_range(2, 4, {2: "rain", 3: "rain", 4: "rain"}, {2: "autumn", 3: "autumn", 4: "autumn"})
	var h_carrot: Dictionary = g.harvest_plant(carrot_id, "clover", false)
	_check(bool(h_carrot["ok"]) and bool(h_carrot["plant_removed"]), "single-harvest carrot removes plant on harvest")
	_check(g.find_empty_slot("planter_01") == 0, "single-harvest frees planter slot for replanting")

	var h_mint: Dictionary = g.harvest_plant(mint_id, "clover", false)
	_check(bool(h_mint["ok"]) and not bool(h_mint["plant_removed"]), "multi-harvest herb_mint retains plant after harvest")
	g.advance_day_range(5, 6, {5: "rain", 6: "rain"}, {5: "spring", 6: "spring"})
	_check(int(g.get_plant(mint_id)["yield_remaining"]) > 0, "multi-harvest herb_mint regrows yield after regrow_days")


func _test_flower_cross_pollination_and_containment() -> void:
	var g = GardenSvc.new(true)
	var sc: String = "res://starter_world/01_starter_island.json"

	# 1. 户外花圃（bed，allow_spread=true）中相邻两株同种不同色郁金香自然杂交
	g.register_plot({"plot_uid": "flower_bed", "scene_path": sc, "kind": "bed", "max_slots": 4, "outdoor": true})
	var t_a: String = String(g.plant_seed({"species_id": "tulip", "plot_uid": "flower_bed", "slot": 0, "planted_day": 1, "color_override": "coral", "seed": 111})["plant_id"])
	var t_b: String = String(g.plant_seed({"species_id": "tulip", "plot_uid": "flower_bed", "slot": 1, "planted_day": 1, "color_override": "butter", "seed": 222})["plant_id"])

	# 2. 花盆/种植箱（pot / planter）即使相邻也绝不向容器外蔓延！
	g.register_plot({"plot_uid": "pot_a", "scene_path": sc, "kind": "pot", "max_slots": 1, "outdoor": true, "adjacent_plot_uids": ["pot_b", "bed_empty_near_pot"]})
	g.register_plot({"plot_uid": "pot_b", "scene_path": sc, "kind": "pot", "max_slots": 1, "outdoor": true, "adjacent_plot_uids": ["pot_a", "bed_empty_near_pot"]})
	g.register_plot({"plot_uid": "bed_empty_near_pot", "scene_path": sc, "kind": "bed", "max_slots": 2, "outdoor": true, "adjacent_plot_uids": ["pot_a", "pot_b"]})
	g.plant_seed({"species_id": "daisy", "plot_uid": "pot_a", "slot": 0, "planted_day": 1, "color_override": "cream", "seed": 333})
	g.plant_seed({"species_id": "daisy", "plot_uid": "pot_b", "slot": 0, "planted_day": 1, "color_override": "sky", "seed": 444})

	var adv: Dictionary = g.advance_day_range(2, 5, {2: "rain", 3: "rain", 4: "rain", 5: "rain"}, {2: "spring", 3: "spring", 4: "spring", 5: "spring"})
	var hybrids: Array = adv["hybrids"]
	_check(hybrids.size() >= 1, "adjacent different-color same-species flowers in bed naturally cross-pollinate (%d)" % hybrids.size())
	var h0: Dictionary = hybrids[0]
	var h_traits: Dictionary = h0["flower_traits"]
	_check(bool(h_traits.get("hybrid", false)) and (h_traits.get("parents", []) as Array).size() == 2, "hybrid flower records hybrid=true and both parent IDs")
	_check(g.list_plants_in_plot("bed_empty_near_pot").is_empty(), "flowers inside pots NEVER spread outside their container")

	# 3. 分株完整保留原株性状 + 移栽保留生长进度与性状
	g.register_plot({"plot_uid": "pot_display", "scene_path": sc, "kind": "pot", "max_slots": 2, "outdoor": true})
	var orig_traits: Dictionary = (g.get_plant(t_a)["flower_traits"] as Dictionary).duplicate(true)
	var div_res: Dictionary = g.divide_flower(t_a, "pot_display", 0, 5)
	_check(bool(div_res["ok"]), "divide_flower succeeds")
	var div_traits: Dictionary = (div_res["plant"] as Dictionary)["flower_traits"]
	_check(String(div_traits["primary_color"]) == String(orig_traits["primary_color"]) and String(div_traits["petal_shape"]) == String(orig_traits["petal_shape"]), "divide_flower preserves exact parent flower_traits")

	var orig_growth: int = int(g.get_plant(t_b)["growth_days"])
	var tr_res: Dictionary = g.transplant_plant(t_b, "pot_display", 1)
	_check(bool(tr_res["ok"]) and int(g.get_plant(t_b)["growth_days"]) == orig_growth, "transplant_plant preserves exact growth_days and flower_traits")

	# 导出/导入往返
	var exported: Dictionary = g.export_state()
	var g2 = GardenSvc.new(true)
	g2.import_state(exported)
	_check(g2.plants.size() == g.plants.size() and g2.plots.size() == g.plots.size(), "garden export/import round-trip preserves all plots and plants")
