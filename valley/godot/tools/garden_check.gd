extends SceneTree
## Mai Valley · 采集、种植、满包保护、真实扣种子、幂等杂交与持久化无头回归检查（G5）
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


func _check_ledger_valid(ledger, ctx: String) -> void:
	var v: Dictionary = ItemLedger.validate_items_dict(ledger.serialize_items())
	_check(bool(v.get("ok", false)), "ledger valid after %s (%s)" % [ctx, String(v.get("reason", ""))])


func _fill_backpack(ledger, holder_id: String, leave_free: int = 0) -> void:
	var fill_to: int = maxi(0, ItemLedger.BACKPACK_CAPACITY - leave_free)
	for s in range(fill_to):
		if not ledger.get_backpack_item_at_slot(holder_id, s).is_empty():
			continue
		ledger.create_item({
			"kind": "prop",
			"title": "占位小物_%d" % s,
			"block_id": "prop_book_stack",
			"owner_scope": "private",
			"owner_id": holder_id,
			"location": {"kind": "backpack", "holder_id": holder_id, "slot_idx": s},
			"state": {},
		})


func _run() -> void:
	_test_plants_catalog()
	_test_foraging_rules_full_backpack_and_range_harvest()
	_test_garden_rain_wilt_tending_and_display_only()
	_test_autonomy_real_seed_consume_and_full_backpack_harvest_guard()
	_test_flower_cross_pollination_idempotency_and_containment()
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


func _test_foraging_rules_full_backpack_and_range_harvest() -> void:
	var fa = ForagingAct.new(true)
	var ledger = ItemLedger.new()
	var sc: String = "res://starter_world/01_starter_island.json"

	fa.register_tree("tree_apple_01", "apple", sc, Vector3(2.0, 0.0, 2.0), 3)
	fa.register_tree("tree_apple_02", "apple", sc, Vector3(5.0, 0.0, 2.0), 3)

	var sp1: Dictionary = fa.spawn_daily_fruits(1, 2026, {1: "clear"})
	var sp2: Dictionary = fa.spawn_daily_fruits(1, 2026, {1: "clear"})
	_check(int(sp1["spawned_count"]) == 6, "day 1 spawns 6 fruits across 2 apple trees")
	_check(int(sp2["spawned_count"]) == 0, "re-running day 1 spawn creates ZERO duplicates")

	var on_tree_list: Array[Dictionary] = fa.list_fruits_in_scene(sc, "on_tree")
	var sample_tree_uid: String = String(on_tree_list[0]["fruit_uid"])
	var plr_tree_res: Dictionary = fa.player_click_fruit(sample_tree_uid, ledger)
	_check(not bool(plr_tree_res["ok"]) and String(plr_tree_res["reason"]) == "resident_required_for_tree_fruit", "player cannot directly pick on-tree fruit")

	# 满包拒绝摘果/拾取，且树上与地面落果零损耗！
	var full_ledger = ItemLedger.new()
	_fill_backpack(full_ledger, "clover", 0)
	_fill_backpack(full_ledger, "player", 0)
	var full_tree_try: Dictionary = fa.harvest_fruit(sample_tree_uid, "clover", false, full_ledger)
	_check(not bool(full_tree_try["ok"]) and String(full_tree_try["reason"]) == "backpack_full", "full backpack cleanly refuses tree harvest")
	_check(String((fa.fruits[sample_tree_uid] as Dictionary)["state"]) == "on_tree", "refused tree fruit stays intact on_tree")
	_check_ledger_valid(full_ledger, "refused full-backpack tree harvest")

	var drop_res: Dictionary = fa.drop_fruit_to_ground(sample_tree_uid)
	_check(bool(drop_res["ok"]), "fruit dropped to world_ground")
	var full_ground_try: Dictionary = fa.player_click_fruit(sample_tree_uid, full_ledger)
	_check(not bool(full_ground_try["ok"]) and String(full_ground_try["reason"]) == "backpack_full", "full backpack cleanly refuses ground pickup")
	_check(String((fa.fruits[sample_tree_uid] as Dictionary)["state"]) == "world_ground", "refused fallen fruit stays intact on world_ground")

	# 正常有空位背包拾取成功并通过账本校验
	var plr_ground_res: Dictionary = fa.player_click_fruit(sample_tree_uid, ledger)
	_check(bool(plr_ground_res["ok"]) and String(plr_ground_res["mode"]) == "ground_pickup", "player left-click directly picks up fallen fruit")
	_check_ledger_valid(ledger, "player ground fruit pickup")
	var dup_pick: Dictionary = fa.player_click_fruit(sample_tree_uid, ledger)
	_check(not bool(dup_pick["ok"]), "already-harvested fallen fruit cannot be double-picked")

	# 范围框选采摘
	var rect: Rect2 = Rect2(Vector2(0.0, 0.0), Vector2(8.0, 5.0))
	var range_res: Dictionary = fa.execute_range_harvest(sc, rect, ["clover", "mochi"], ledger, 1)
	_check(bool(range_res["ok"]) and int(range_res["harvested_count"]) == 5, "range harvest collects all remaining 5 tree fruits")
	_check_ledger_valid(ledger, "range harvest")
	var by_res: Dictionary = range_res["by_resident"]
	var clover_cnt: int = (by_res["clover"] as Array).size()
	var mochi_cnt: int = (by_res["mochi"] as Array).size()
	_check(clover_cnt >= 2 and mochi_cnt >= 2 and clover_cnt + mochi_cnt == 5, "range harvest splits targets cleanly between clover (%d) and mochi (%d)" % [clover_cnt, mochi_cnt])

	var dup_key_res: Dictionary = fa.spawn_fallen_fruit_direct("tree_apple_01", 0, 1, "apple", sc, Vector3(2.0, 0.0, 2.0), 1)
	_check(not bool(dup_key_res["ok"]) and String(dup_key_res["reason"]) == "duplicate_fruit_key", "duplicate (tree_id + fruit_slot + generation) is strictly blocked")

	# export_state / import_state（含空字典兼容）
	var exported: Dictionary = fa.export_state()
	var fa2 = ForagingAct.new(true)
	fa2.import_state({})
	_check(fa2.fruits.is_empty() and fa2.trees.is_empty(), "foraging import_state({}) clears cleanly")
	fa2.import_state(exported)
	_check(fa2.spawned_keys.size() == fa.spawned_keys.size() and fa2.trees.size() == fa.trees.size(), "foraging export/import round-trip exact")


func _test_garden_rain_wilt_tending_and_display_only() -> void:
	var g = GardenSvc.new(true)
	var sc: String = "res://starter_world/01_starter_island.json"

	g.register_plot({"plot_uid": "bed_outdoor", "scene_path": sc, "kind": "bed", "max_slots": 4, "outdoor": true, "covered": false})
	g.register_plot({"plot_uid": "pot_indoor", "scene_path": "res://starter_world/02_starter_cottage.json", "kind": "pot", "max_slots": 1, "outdoor": false, "covered": true})

	var p_lush_id: String = String(g.plant_seed({"species_id": "tomato", "plot_uid": "bed_outdoor", "slot": 0, "planted_day": 1, "owner_id": "clover"})["plant_id"])
	var p_dry_id: String = String(g.plant_seed({"species_id": "tomato", "plot_uid": "bed_outdoor", "slot": 1, "planted_day": 1, "watered_on_plant": false, "owner_id": "clover"})["plant_id"])
	var p_display_id: String = String(g.plant_seed({"species_id": "strawberry", "plot_uid": "bed_outdoor", "slot": 2, "planted_day": 1, "display_only": true, "owner_id": "clover"})["plant_id"])
	var p_indoor_id: String = String(g.plant_seed({"species_id": "tomato", "plot_uid": "pot_indoor", "slot": 0, "planted_day": 1, "watered_on_plant": false, "owner_id": "clover"})["plant_id"])

	g.water_plant(p_lush_id, 2, "clover")
	g.water_plant(p_display_id, 2, "clover")
	g.advance_day_range(2, 2, {2: "clear"}, {2: "summer"})
	_check(bool(g.get_plant(p_dry_id)["wilted"]) and bool(g.get_plant(p_indoor_id)["wilted"]), "missed watering triggers mild wilted = true")
	_check(not bool(g.get_plant(p_lush_id)["wilted"]), "watered plant stays fresh")

	var rain_res: Dictionary = g.advance_day_range(3, 3, {3: "rain"}, {3: "summer"})
	_check(int(rain_res["rain_watered"]) == 3 and not bool(g.get_plant(p_dry_id)["wilted"]), "rain waters outdoor uncovered plants and recovers wilt")
	_check(bool(g.get_plant(p_indoor_id)["wilted"]), "indoor covered pot is NOT watered by outdoor rain")

	var rec_w: Dictionary = g.water_plant(p_indoor_id, 3, "clover")
	_check(bool(rec_w["ok"]) and bool(rec_w["recovered_from_wilt"]) and not bool(g.get_plant(p_indoor_id)["wilted"]), "water_plant immediately recovers wilt")

	g.water_plant(p_lush_id, 4, "clover")
	g.water_plant(p_lush_id, 5, "clover")
	g.advance_day_range(4, 5, {4: "clear", 5: "clear"}, {4: "summer", 5: "summer"})

	var lush_p: Dictionary = g.get_plant(p_lush_id)
	var indoor_p: Dictionary = g.get_plant(p_indoor_id)
	_check(int(lush_p["growth_days"]) == 4 and int(indoor_p["growth_days"]) == 4, "tending/season does NOT change growth duration")
	_check(float(lush_p["lushness"]) > float(indoor_p["lushness"]) and int(lush_p["yield_remaining"]) >= 3, "well-tended in-season plant gets lushness & yield bonus")

	var auto_h_try: Dictionary = g.harvest_plant(p_display_id, "clover", true)
	_check(not bool(auto_h_try["ok"]) and String(auto_h_try["reason"]) == "display_only_protected", "autonomy cannot harvest display_only plant")
	var auto_w_targets: Array[Dictionary] = g.list_autonomy_water_targets(sc, 6)
	var disp_in_water: bool = false
	for wt in auto_w_targets:
		if String(wt["plant_id"]) == p_display_id:
			disp_in_water = true
	_check(disp_in_water, "display_only plant remains in autonomy watering targets")


func _test_autonomy_real_seed_consume_and_full_backpack_harvest_guard() -> void:
	var g = GardenSvc.new(true)
	var ledger = ItemLedger.new()
	var sc: String = "res://starter_world/01_starter_island.json"

	# 创建真实种子物品到账本
	var s_clv: Dictionary = ledger.create_item({
		"item_id": "seed_carrot_real_01",
		"kind": "seed",
		"definition_id": "seed_carrot",
		"title": "胡萝卜种子",
		"block_id": "prop_potted_herb",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 0},
		"state": {"species_id": "carrot"},
	})
	var s_mochi: Dictionary = ledger.create_item({
		"item_id": "seed_carrot_mochi_01",
		"kind": "seed",
		"definition_id": "seed_carrot",
		"title": "麻薯的胡萝卜种子",
		"block_id": "prop_potted_herb",
		"owner_scope": "private",
		"owner_id": "mochi",
		"location": {"kind": "backpack", "holder_id": "mochi", "slot_idx": 0},
		"state": {"species_id": "carrot"},
	})
	_check(bool(s_clv["ok"]) and bool(s_mochi["ok"]), "real seed items created in ledger")
	_check_ledger_valid(ledger, "seeds created")

	# 普通户外空地禁止自主播种（种子不得被扣！）
	g.register_plot({"plot_uid": "ground_open", "scene_path": sc, "kind": "ground", "max_slots": 4, "outdoor": true})
	var fail_ground: Dictionary = g.autonomous_plant_in_existing_plot("clover", sc, [ledger.get_item("seed_carrot_real_01")], 1, 101, ledger)
	_check(not bool(fail_ground["ok"]) and String(fail_ground["reason"]) == "no_empty_planter_slot", "residents NEVER autonomously plant on bare ground")
	_check(not ledger.get_item("seed_carrot_real_01").is_empty(), "seed preserved when bare-ground plant rejected")

	# 已有种植箱：他人私有种子被拒绝，本人真实种子通过 consume_item 真正扣减！
	g.register_plot({"plot_uid": "planter_01", "scene_path": sc, "kind": "planter", "max_slots": 2, "outdoor": true})
	var fail_unauth: Dictionary = g.autonomous_plant_in_existing_plot("clover", sc, [ledger.get_item("seed_carrot_mochi_01")], 1, 101, ledger)
	_check(not bool(fail_unauth["ok"]) and String(fail_unauth["reason"]) == "no_authorized_seeds", "unauthorized private seed rejected")
	_check(not ledger.get_item("seed_carrot_mochi_01").is_empty(), "mochi's seed untouched")

	var auto_ok: Dictionary = g.autonomous_plant_in_existing_plot("clover", sc, [], 1, 101, ledger)
	_check(bool(auto_ok["ok"]) and String(auto_ok["consumed_seed_item_id"]) == "seed_carrot_real_01", "autonomous planting consumes real seed from ledger")
	_check(ledger.get_item("seed_carrot_real_01").is_empty(), "consumed seed removed from ledger")
	_check_ledger_valid(ledger, "autonomous planting seed consumed")

	var carrot_id: String = String(auto_ok["plant_id"])
	var mint_id: String = String(g.plant_seed({"species_id": "herb_mint", "plot_uid": "planter_01", "slot": 1, "planted_day": 1, "owner_id": "clover"})["plant_id"])
	g.advance_day_range(2, 4, {2: "rain", 3: "rain", 4: "rain"}, {2: "spring", 3: "spring", 4: "spring"})

	# 满包拒绝收获单收胡萝卜与多收薄荷，且作物与产量 100% 完好！
	var full_ledger = ItemLedger.new()
	_fill_backpack(full_ledger, "clover", 0)
	var fail_h_carrot: Dictionary = g.harvest_plant(carrot_id, "clover", false, full_ledger, 4)
	_check(not bool(fail_h_carrot["ok"]) and String(fail_h_carrot["reason"]) == "backpack_full", "full backpack cleanly refuses carrot harvest")
	_check(not g.get_plant(carrot_id).is_empty() and int(g.get_plant(carrot_id)["yield_remaining"]) > 0, "refused carrot remains intact in plot")

	# 薄荷产出 >= 2 份，仅留 1 个空位也必须整步拒绝且薄荷 yield_remaining 不清零！
	var tight_ledger = ItemLedger.new()
	_fill_backpack(tight_ledger, "clover", 1)
	var mint_yield_before: int = int(g.get_plant(mint_id)["yield_remaining"])
	var fail_h_mint: Dictionary = g.harvest_plant(mint_id, "clover", false, tight_ledger, 4)
	_check(not bool(fail_h_mint["ok"]) and String(fail_h_mint["reason"]) == "backpack_full", "insufficient slots refuses multi-yield mint harvest cleanly")
	_check(int(g.get_plant(mint_id)["yield_remaining"]) == mint_yield_before, "refused mint yield_remaining untouched")
	_check_ledger_valid(tight_ledger, "refused tight-backpack mint harvest")

	# 正常空位收获通过账本校验
	var h_carrot: Dictionary = g.harvest_plant(carrot_id, "clover", false, ledger, 4)
	_check(bool(h_carrot["ok"]) and bool(h_carrot["plant_removed"]) and g.find_empty_slot("planter_01") == 0, "single-harvest carrot removes plant and deposits item into ledger")
	_check_ledger_valid(ledger, "carrot harvested")

	var h_mint: Dictionary = g.harvest_plant(mint_id, "clover", false, ledger, 4)
	_check(bool(h_mint["ok"]) and not bool(h_mint["plant_removed"]), "multi-harvest herb_mint retains plant and deposits items into ledger")
	_check_ledger_valid(ledger, "mint harvested")
	g.advance_day_range(5, 6, {5: "rain", 6: "rain"}, {5: "spring", 6: "spring"})
	_check(int(g.get_plant(mint_id)["yield_remaining"]) > 0, "multi-harvest herb_mint regrows after regrow_days")


func _test_flower_cross_pollination_idempotency_and_containment() -> void:
	var g = GardenSvc.new(true)
	var sc: String = "res://starter_world/01_starter_island.json"

	g.register_plot({"plot_uid": "flower_bed", "scene_path": sc, "kind": "bed", "max_slots": 6, "outdoor": true})
	var t_a: String = String(g.plant_seed({"species_id": "tulip", "plot_uid": "flower_bed", "slot": 0, "planted_day": 1, "color_override": "coral", "seed": 111})["plant_id"])
	var t_b: String = String(g.plant_seed({"species_id": "tulip", "plot_uid": "flower_bed", "slot": 1, "planted_day": 1, "color_override": "butter", "seed": 222})["plant_id"])

	g.register_plot({"plot_uid": "pot_a", "scene_path": sc, "kind": "pot", "max_slots": 1, "outdoor": true, "adjacent_plot_uids": ["pot_b", "bed_empty_near_pot"]})
	g.register_plot({"plot_uid": "pot_b", "scene_path": sc, "kind": "pot", "max_slots": 1, "outdoor": true, "adjacent_plot_uids": ["pot_a", "bed_empty_near_pot"]})
	g.register_plot({"plot_uid": "bed_empty_near_pot", "scene_path": sc, "kind": "bed", "max_slots": 2, "outdoor": true, "adjacent_plot_uids": ["pot_a", "pot_b"]})
	g.plant_seed({"species_id": "daisy", "plot_uid": "pot_a", "slot": 0, "planted_day": 1, "color_override": "cream", "seed": 333})
	g.plant_seed({"species_id": "daisy", "plot_uid": "pot_b", "slot": 0, "planted_day": 1, "color_override": "sky", "seed": 444})

	var adv1: Dictionary = g.advance_day_range(2, 5, {2: "rain", 3: "rain", 4: "rain", 5: "rain"}, {2: "spring", 3: "spring", 4: "spring", 5: "spring"})
	var count_after_first: int = g.plants.size()
	_check((adv1["hybrids"] as Array).size() >= 1, "adjacent different-color same-species flowers in bed naturally cross-pollinate")
	_check(g.list_plants_in_plot("bed_empty_near_pot").is_empty(), "flowers inside pots NEVER spread outside container")

	# G5-4 幂等校验：重复跨日调用绝不触发二次杂交！
	var adv_replay: Dictionary = g.advance_day_range(2, 5, {2: "rain", 3: "rain", 4: "rain", 5: "rain"}, {2: "spring", 3: "spring", 4: "spring", 5: "spring"})
	_check((adv_replay["hybrids"] as Array).is_empty() and g.plants.size() == count_after_first, "replaying advance_day_range(2, 5) produces ZERO duplicate cross-pollination")

	# 分株与移栽
	g.register_plot({"plot_uid": "pot_display", "scene_path": sc, "kind": "pot", "max_slots": 2, "outdoor": true})
	var orig_traits: Dictionary = (g.get_plant(t_a)["flower_traits"] as Dictionary).duplicate(true)
	var div_res: Dictionary = g.divide_flower(t_a, "pot_display", 0, 5)
	_check(bool(div_res["ok"]) and String((div_res["plant"] as Dictionary)["flower_traits"]["primary_color"]) == String(orig_traits["primary_color"]), "divide_flower preserves exact parent flower_traits")
	var orig_growth: int = int(g.get_plant(t_b)["growth_days"])
	var tr_res: Dictionary = g.transplant_plant(t_b, "pot_display", 1)
	_check(bool(tr_res["ok"]) and int(g.get_plant(t_b)["growth_days"]) == orig_growth, "transplant_plant preserves exact growth_days")

	# export_state / import_state（含空字典兼容与 last_pollinated_day_serial 持久）
	var exported: Dictionary = g.export_state()
	var g2 = GardenSvc.new(true)
	g2.import_state({})
	_check(g2.plants.is_empty() and g2.plots.is_empty(), "garden import_state({}) clears cleanly")
	g2.import_state(exported)
	_check(g2.plants.size() == g.plants.size() and g2.last_pollinated_day_serial == 5, "garden export/import preserves plants, plots, and last_pollinated_day_serial")
	var adv_post_reload: Dictionary = g2.advance_day_range(2, 5, {2: "rain", 3: "rain", 4: "rain", 5: "rain"}, {2: "spring", 3: "spring", 4: "spring", 5: "spring"})
	_check((adv_post_reload["hybrids"] as Array).is_empty(), "post-reload replay of days 2..5 still produces ZERO duplicate hybrids")
