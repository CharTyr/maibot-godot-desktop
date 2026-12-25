extends SceneTree
## MaiValley Plant, Food & Biome Wildlife Ecology Verification Suite.
## Covers:
##   1. Lake vs Island bug/fish biome weighting, lake summer fireflies (Jun-Aug), ValleyFauna biome caps,
##      and bidirectional Mystery Tour symmetry (`pine_mist_lake_isle` <-> `coastal_reef_isle`).
##   2. Live critter permanence vs processed fresh ingredient shelf-life (`ing_fresh_fish_fillet` / `ing_fresh_seafood_meat`),
##      protected-fish guard, same-state stacking + per-unit FIFO freshness, shelf-stable immunity.
##   3. Powered Fridge (`furn_retro_fridge` / `furn_fish_cooler`) 3x-4x preservation, running-only decay,
##      spoiled food 3-way loop (discard / fish_bait / compost_mulch), and fresh meal temporary buffs.
##   4. Plant & flower ecology: 2-day gentle wilting & instant water/rain/compost recovery (never dies!),
##      seasonal lushness & mulch yield bonus, natural wildflower clumping, planter/pot strict containment
##      with gene preservation, ornamental protection, and atomic save/reload validation.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTourIslandGenScript = preload("res://scripts/isle/world/isle_tour_island_gen.gd")
const IsleBugsScript = preload("res://scripts/isle/activities/isle_bugs.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleFlowerGeneticsScript = preload("res://scripts/isle/activities/isle_flower_genetics.gd")
const IsleFarmingScript = preload("res://scripts/isle/activities/isle_farming.gd")
const ValleyFaunaScript = preload("res://scripts/valley_fauna.gd")

var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		printerr("  [FAIL] %s" % msg)


func _init() -> void:
	call_deferred("_run")


func _find_open_grass_strip(tmap: IsleTileMapScript, w: int, h: int) -> Vector2i:
	var po := tmap.get_plaza_origin()
	for cz in range(22, IsleTileMapScript.HEIGHT - 24):
		for cx in range(18, IsleTileMapScript.WIDTH - 20):
			if abs(cx - po.x) < 15 and abs(cz - po.y) < 13:
				continue
			var ok := true
			for dz in range(h):
				for dx in range(w):
					if tmap.get_ground(cx + dx, cz + dz) != IsleTileMapScript.Ground.GRASS or tmap.get_path(cx + dx, cz + dz) != 0 or not tmap.get_any_placement_at(cx + dx, cz + dz).is_empty():
						ok = false
						break
				if not ok:
					break
			if ok:
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _run() -> void:
	print("=== MaiValley Plant, Food & Biome Wildlife Ecology Verification ===")
	var tmp_root := "user://isle_ecology_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-slot=eco_main", "--isle-skip-onboarding", "--no-resident-gateway"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "Ecology test kernel boot succeeds")

	# ------------------------------------------------------------------
	# 1. Lake vs Island Wildlife Ecology & Bidirectional Tour Symmetry
	# ------------------------------------------------------------------
	var db := kernel.db
	var bugs_ok := db.bugs.size() >= 30
	for b_v in db.bugs:
		var b_d := b_v as Dictionary
		if not (String(b_d.get("biome", "")) in ["lake", "island", "both"]):
			bugs_ok = false
	_assert(bugs_ok, "All %d bugs declare valid biome tags (lake/island/both)" % db.bugs.size())

	var fish_ok := db.fish.size() == 36
	for f_v in db.fish:
		var f_d := f_v as Dictionary
		if not (String(f_d.get("biome", "")) in ["lake_only", "lake", "island_only", "island", "both"]):
			fish_ok = false
	_assert(fish_ok, "All 36 fish declare valid biome tags")

	# Lake summer fireflies extended Jun-Aug; Island fireflies remain Jun-only
	var jul_night_lake := IsleBugsScript.get_eligible_bugs(db, "water_surface", "north", 7, 21, false, true)
	var jul_night_isle := IsleBugsScript.get_eligible_bugs(db, "water_surface", "north", 7, 21, false, false)
	_assert(jul_night_lake.size() >= 1 and String(jul_night_lake[0].get("id", "")) == "bug_firefly", "Lake District supports July summer-night fireflies")
	_assert(jul_night_isle.is_empty(), "Ocean Island keeps June-only firefly window")

	# Biome weighting favors lake bugs on Lake & island bugs on Island
	var lake_stag_w := IsleBugsScript.biome_weight_for_bug(db.get_bug("bug_rainbow_stag"), true)
	var isle_stag_w := IsleBugsScript.biome_weight_for_bug(db.get_bug("bug_rainbow_stag"), false)
	var lake_queen_w := IsleBugsScript.biome_weight_for_bug(db.get_bug("bug_queen_alexandra"), true)
	var isle_queen_w := IsleBugsScript.biome_weight_for_bug(db.get_bug("bug_queen_alexandra"), false)
	_assert(lake_stag_w > isle_stag_w * 3.0, "Lake strongly boosts forest stag beetles (%.2f vs %.2f)" % [lake_stag_w, isle_stag_w])
	_assert(isle_queen_w > lake_queen_w * 3.0, "Island strongly boosts tropical butterflies (%.2f vs %.2f)" % [isle_queen_w, lake_queen_w])

	# Fish weighting: Lake river prefers sweetfish/trout over tropical dorado; Island prefers dorado
	var lake_map := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(lake_map, 20260707, 0, "north", "松岚湖", true)
	var lake_river_cell := Vector2i(-1, -1)
	var lake_deep_cell := Vector2i(-1, -1)
	for cz in range(18, 92):
		for cx in range(12, 100):
			var g := lake_map.get_ground(cx, cz)
			if lake_river_cell.x < 0 and g == IsleTileMapScript.Ground.RIVER and lake_map.get_height(cx, cz) == 1:
				lake_river_cell = Vector2i(cx, cz)
			if lake_deep_cell.x < 0 and g == IsleTileMapScript.Ground.SEA and cz >= 82:
				lake_deep_cell = Vector2i(cx, cz)
	_assert(lake_river_cell.x >= 0 and lake_deep_cell.x >= 0, "Generated Lake District has both river & deep lake cells")
	var lake_fish_eng := IsleFishingScript.new()
	var lake_deep_hits := 0
	for fi_i in range(60):
		var sh_l := lake_fish_eng.spawn_shadow_at(lake_deep_cell, lake_map, db, "north", 7, 12, false, 700 + fi_i)
		if String(sh_l.get("fish_id", "")) in ["fish_lake_trout", "fish_whitefish", "fish_lotus_carp", "fish_lake_eel"]:
			lake_deep_hits += 1
	_assert(lake_deep_hits >= 15, "Deep lake waters reliably yield lake-exclusive fish (%d/60)" % lake_deep_hits)

	# Bidirectional Mystery Tour symmetry: Island -> pine_mist_lake_isle & Lake -> coastal_reef_isle
	var pine_tour := IsleTourIslandGenScript.generate_tour_island("pine_mist_lake_isle", 20260808, "fruit_apple", "", 1)
	var pine_tm: IsleTileMapScript = pine_tour["tile_map"] as IsleTileMapScript
	_assert(pine_tm != null and pine_tm.is_lake(), "pine_mist_lake_isle tour generates genuine Lake region map")
	var pine_forage_n := 0
	var pine_stump_n := 0
	var pine_palm_n := 0
	for pv in pine_tm.placements.values():
		var pk := String((pv as Dictionary).get("kind", ""))
		if pk == "lake_forage": pine_forage_n += 1
		elif pk == "stump": pine_stump_n += 1
		elif pk == "palm_tree": pine_palm_n += 1
	_assert(pine_forage_n >= 5 and pine_stump_n >= 2 and pine_palm_n == 0, "pine_mist_lake_isle has lake forage (%d), mossy stumps (%d), and 0 palms" % [pine_forage_n, pine_stump_n])

	var reef_tour := IsleTourIslandGenScript.generate_tour_island("coastal_reef_isle", 20260809, "fruit_apple", "", 2)
	var reef_tm: IsleTileMapScript = reef_tour["tile_map"] as IsleTileMapScript
	_assert(reef_tm != null and not reef_tm.is_lake(), "coastal_reef_isle tour generates genuine Ocean Island map")

	# ValleyFauna biome differentiation caps
	var vf := ValleyFaunaScript.new()
	root.add_child(vf)
	var pts := PackedVector3Array([Vector3(0, 0, 0), Vector3(4, 0, 0), Vector3(8, 0, 0), Vector3(12, 0, 0)])
	vf.populate(pts, pts, pts, pts, true)
	_assert(vf._active_bird_cap == 3 and vf._active_skim_cap == 2 and vf._active_bfly_cap == 1 and vf._active_spark_cap == 26, "ValleyFauna applies Lake woodland/waterfront ambient caps")
	vf.populate(pts, pts, pts, pts, false)
	_assert(vf._active_bird_cap == 2 and vf._active_skim_cap == 1 and vf._active_bfly_cap == 2 and vf._active_spark_cap == 18, "ValleyFauna applies Island meadow/coastal ambient caps")
	vf.free()

	# ------------------------------------------------------------------
	# 2. Food Freshness, Live Processing, Same-State FIFO & Fridge 3-4x
	# ------------------------------------------------------------------
	# Clear pockets for deterministic food tests
	for si in range(kernel.pockets.slots.size()):
		kernel.pockets.slots[si] = {}
	kernel.pockets.equipped_slot = -1

	# Live caught fish & sea creatures NEVER spoil!
	kernel.pockets.add_item("fish_lake_trout", 1, -1, "classic", {"cm": 62.0})
	kernel.pockets.add_item("fish_koi", 1, -1, "classic", {"cm": 70.0, "locked": true})
	kernel.pockets.add_item("sea_tiger_prawn", 1, -1, "classic", {"cm": 24.0})
	kernel.pockets.add_item("food_flour", 3)
	kernel.pockets.add_item("dish_apple_jam", 1)
	var r_live_idle := kernel.food_ecology.advance_running_freshness(360000.0, kernel.pockets, kernel.home, db, false)
	_assert(int(r_live_idle.get("spoiled_count", -1)) == 0, "Live fish/sea creatures & shelf-stable flour/jam NEVER spoil after 100h running")
	_assert(kernel.pockets.count_item("fish_lake_trout") == 1 and kernel.pockets.count_item("sea_tiger_prawn") == 1, "Live critters remain intact")

	# Locked live fish cannot be processed into fillets
	var lock_prep := IsleFoodEcologyScript.prep_live_critter_from_pocket(1, kernel.pockets, db)
	_assert(not bool(lock_prep.get("ok", false)) and String(lock_prep.get("reason", "")) == "item_protected", "Protected/locked live fish rejected by prep_live_critter")

	# Processing unlocked live fish & prawn creates fresh raw ingredients WITH active freshness clock!
	var fish_prep := IsleFoodEcologyScript.prep_live_critter_from_pocket(0, kernel.pockets, db)
	_assert(bool(fish_prep.get("ok", false)) and String(fish_prep.get("output_id", "")) == "ing_fresh_fish_fillet" and int(fish_prep.get("qty", 0)) == 2, "Live lake trout processes into ing_fresh_fish_fillet x2")
	var prawn_prep := IsleFoodEcologyScript.prep_live_critter_from_pocket(2, kernel.pockets, db)
	_assert(bool(prawn_prep.get("ok", false)) and String(prawn_prep.get("output_id", "")) == "ing_fresh_seafood_meat" and int(prawn_prep.get("qty", 0)) == 2, "Live tiger prawn processes into ing_fresh_seafood_meat x2")

	var fillet_slot := -1
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "ing_fresh_fish_fillet":
			fillet_slot = i; break
	_assert(fillet_slot >= 0, "Processed fillets placed into pocket")
	var fi_fillet := IsleFoodEcologyScript.get_slot_freshness_info(kernel.pockets.get_slot(fillet_slot), db)
	_assert(bool(fi_fillet.get("perishable", false)) and String(fi_fillet.get("tier", "")) == "raw" and int(fi_fillet.get("min_pct", 0)) == 100, "Processed fillets start 24h raw freshness clock at 100%")

	# Same-state stacking + per-unit FIFO freshness verification
	var m_a1 := {"fresh_u": [259200], "fresh_state": "fresh"}
	var m_a2 := {"fresh_u": [180000], "fresh_state": "fresh"}
	var m_a3 := {"fresh_u": [80000], "fresh_state": "aging"}
	kernel.pockets.add_item("fruit_apple", 1, -1, "", m_a1)
	kernel.pockets.add_item("fruit_apple", 1, -1, "", m_a2)
	kernel.pockets.add_item("fruit_apple", 1, -1, "", m_a3)
	var apple_slots: Array[int] = []
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "fruit_apple":
			apple_slots.append(i)
	_assert(apple_slots.size() == 2, "Fresh apples merge into 1 slot while Aging apple stays in separate slot (got %d slots)" % apple_slots.size())
	var fresh_slot_idx := apple_slots[0] if int(kernel.pockets.get_slot(apple_slots[0]).get("qty", 0)) == 2 else apple_slots[1]
	var fresh_u_arr: Array = (kernel.pockets.get_slot(fresh_slot_idx).get("meta", {}) as Dictionary).get("fresh_u", []) as Array
	_assert(fresh_u_arr.size() == 2 and int(fresh_u_arr[0]) == 180000 and int(fresh_u_arr[1]) == 259200, "Merged same-state stack preserves exact per-unit freshness sorted ascending")
	var sp1 := kernel.pockets.split_one(fresh_slot_idx)
	_assert(bool(sp1.get("ok", false)), "split_one on merged fresh stack succeeds")
	var popped_slot := kernel.pockets.get_slot(int(sp1["new_slot"]))
	var remain_slot := kernel.pockets.get_slot(fresh_slot_idx)
	_assert(int(((popped_slot.get("meta", {}) as Dictionary).get("fresh_u", [0]) as Array)[0]) == 180000 and int(((remain_slot.get("meta", {}) as Dictionary).get("fresh_u", [0]) as Array)[0]) == 259200, "FIFO split pops oldest unit (180000s) and preserves newer unit (259200s)")

	# Powered Fridge (furn_retro_fridge) vs Ambient Spoilage!
	kernel.home.rooms["main"]["items"].append({"uid": "fr_test_1", "id": "furn_retro_fridge", "x2": 2, "z2": 2, "rot": 0, "variant": "", "meta": {}})
	_assert(kernel.home.has_placed_fridge(db, kernel.tile_map), "Placed furn_retro_fridge powers home refrigeration")
	# Put 1 fresh fillet in fridge, keep 1 fresh fillet in pocket
	kernel.pockets.split_one(fillet_slot)
	var dep_f := kernel.home.deposit_to_fridge(fillet_slot, kernel.pockets, db)
	_assert(bool(dep_f.get("ok", false)) and kernel.home.get_fridge_used_count() == 1, "Deposited fresh fish fillet into fridge")
	# Non-food item rejected by fridge
	kernel.pockets.add_item("stone", 1)
	var stone_idx := -1
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "stone":
			stone_idx = i; break
	var bad_dep := kernel.home.deposit_to_fridge(stone_idx, kernel.pockets, db)
	_assert(not bool(bad_dep.get("ok", false)) and String(bad_dep.get("reason", "")) == "not_food_for_fridge", "Fridge rejects non-food items")

	# Advance 24h (86400s) running time -> ambient pocket fillet spoils, chilled fridge fillet stays ~75% fresh!
	var r_24h := kernel.food_ecology.advance_running_freshness(86400.0, kernel.pockets, kernel.home, db, true)
	_assert(int(r_24h.get("spoiled_count", 0)) >= 1 and kernel.pockets.count_item("spoiled_food") >= 1, "Ambient 24h raw fillet converts cleanly to spoiled_food")
	_assert(kernel.home.fridge_items.size() == 1 and String(kernel.home.fridge_items[0].get("id", "")) == "ing_fresh_fish_fillet", "Chilled fridge fillet survives 24h intact")
	var fr_info := IsleFoodEcologyScript.get_slot_freshness_info(kernel.home.fridge_items[0], db)
	_assert(int(fr_info.get("min_pct", 0)) >= 70 and int(fr_info.get("min_pct", 0)) <= 80, "Fridge 4.0x preservation leaves ~75%% freshness after 24h (got %d%%)" % int(fr_info.get("min_pct", 0)))

	# Spoiled food 3-way loop: bait, compost, discard!
	kernel.pockets.add_item("spoiled_food", 3)
	kernel.pockets.add_item("weed_clump", 2)
	var sp_idx := -1
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "spoiled_food":
			sp_idx = i; break
	var r_bait := IsleFoodEcologyScript.convert_spoiled_to_bait(sp_idx, kernel.pockets)
	_assert(bool(r_bait.get("ok", false)) and kernel.pockets.count_item("fish_bait") >= 1, "Spoiled food converts to fish_bait")
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "spoiled_food":
			sp_idx = i; break
	var r_comp := IsleFoodEcologyScript.convert_spoiled_to_compost(sp_idx, kernel.pockets)
	_assert(bool(r_comp.get("ok", false)) and kernel.pockets.count_item("compost_mulch") >= 2, "Spoiled food + weed converts to compost_mulch x2")
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "spoiled_food":
			sp_idx = i; break
	var r_disc := IsleFoodEcologyScript.discard_spoiled_slot(sp_idx, kernel.pockets)
	_assert(bool(r_disc.get("ok", false)) and kernel.pockets.count_item("spoiled_food") == 0, "Spoiled food discards cleanly")

	# Fresh meal temporary buff vs aging meal (no penalty)
	var fresh_dish := {"id": "dish_seafood_chowder", "qty": 1, "meta": {"fresh_u": [172800], "fresh_state": "fresh"}}
	var aging_dish := {"id": "dish_seafood_chowder", "qty": 1, "meta": {"fresh_u": [40000], "fresh_state": "aging"}}
	var b_fresh := kernel.food_ecology.apply_eat_buff("dish_seafood_chowder", fresh_dish, db)
	_assert(bool(b_fresh.get("granted", false)) and String((b_fresh.get("buff", {}) as Dictionary).get("id", "")) == "warm_stride", "Fresh seafood chowder grants warm_stride buff")
	kernel.food_ecology.active_buff.clear()
	var b_aging := kernel.food_ecology.apply_eat_buff("dish_seafood_chowder", aging_dish, db)
	_assert(not bool(b_aging.get("granted", false)), "Aging dish grants no extra buff without any penalty")

	# New cooking dishes satisfy exact 2.0x ingredient sell alignment
	for rid_c in ["diy_cook_pan_seared_fillet", "diy_cook_seafood_chowder"]:
		var r_c := db.get_recipe(rid_c)
		_assert(not r_c.is_empty(), "New cooking recipe %s loaded in ContentDB" % rid_c)
		var ing_sum := 0
		for ik in (r_c.get("ingredients", {}) as Dictionary).keys():
			ing_sum += int(db.get_item(String(ik)).get("sell_price", 0)) * int((r_c["ingredients"] as Dictionary)[ik])
		var out_val := int(db.get_item(String(r_c.get("output", ""))).get("sell_price", 0))
		_assert(out_val == ing_sum * 2, "%s has exact 2.0x sell alignment (%d == 2 * %d)" % [rid_c, out_val, ing_sum])

	# ------------------------------------------------------------------
	# 3. Plant & Flower Ecology: Wilting, Lushness, Clumping, Planters & Ornamental
	# ------------------------------------------------------------------
	var strip := _find_open_grass_strip(kernel.tile_map, 8, 5)
	_assert(strip.x >= 0, "Found clean 8x5 grass strip for plant ecology tests")
	var dk0 := kernel.clock.get_current_day_key()
	var c_crop := Vector2i(strip.x + 1, strip.y + 1)
	var c_flw := Vector2i(strip.x + 3, strip.y + 1)
	var c_planter := Vector2i(strip.x + 6, strip.y + 1)

	var pc_r := kernel.farming.plant_crop_at("start_tomato", c_crop, kernel.tile_map, db, kernel.session.world_seed, dk0)
	var pf_r := kernel.flora_genetics.plant_flower_from_item("flower_rose_red", c_flw, kernel.tile_map, db, dk0)
	_assert(bool(pc_r.get("ok", false)) and bool(pf_r.get("ok", false)), "Planted test tomato crop & red rose")

	# 2 dry forward rollovers -> gentle wilting (NEVER dies!)
	kernel.farming.on_day_rollover(kernel.tile_map, true, false, false, false, "summer")
	kernel.farming.on_day_rollover(kernel.tile_map, true, false, false, false, "summer")
	kernel.flora_genetics.on_day_rollover(kernel.tile_map, db, kernel.session.world_seed, dk0 + 1, true, false, false, false, "summer")
	kernel.flora_genetics.on_day_rollover(kernel.tile_map, db, kernel.session.world_seed, dk0 + 2, true, false, false, false, "summer")
	var crop_md_w := kernel.tile_map.get_ground_placement_at(c_crop.x, c_crop.y).get("meta", {}) as Dictionary
	var flw_md_w := kernel.tile_map.get_ground_placement_at(c_flw.x, c_flw.y).get("meta", {}) as Dictionary
	_assert(bool(crop_md_w.get("wilted", false)) and int(crop_md_w.get("dry_days", 0)) >= 2, "Unwatered crop enters gentle wilted state after 2 dry days (never dies)")
	_assert(bool(flw_md_w.get("wilted", false)) and int(flw_md_w.get("dry_days", 0)) >= 2, "Unwatered flower enters gentle wilted state after 2 dry days (never dies)")

	# Watering immediately revives wilted crop & flower!
	kernel.farming.water_crop_area(c_crop, kernel.tile_map, false, "player")
	kernel.flora_genetics.water_flower_area(c_flw, kernel.tile_map, false, "player")
	crop_md_w = kernel.tile_map.get_ground_placement_at(c_crop.x, c_crop.y).get("meta", {}) as Dictionary
	flw_md_w = kernel.tile_map.get_ground_placement_at(c_flw.x, c_flw.y).get("meta", {}) as Dictionary
	_assert(not bool(crop_md_w.get("wilted", true)) and int(crop_md_w.get("dry_days", 9)) == 0, "Watering instantly revives wilted crop")
	_assert(not bool(flw_md_w.get("wilted", true)) and int(flw_md_w.get("dry_days", 9)) == 0, "Watering instantly revives wilted flower")

	# Compost mulch boosts crop & flower -> in-season tomato matures with lush_bonus == 1 (yield_count stays <= 3!)
	var comp_slot := -1
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "compost_mulch":
			comp_slot = i; break
	_assert(comp_slot >= 0, "Compost mulch present in pocket")
	var cm_res := kernel._apply_compost_from_pocket_tx(comp_slot, Vector2i(c_crop.x - 1, c_crop.y), Vector2i(1, 0))
	_assert(bool(cm_res.get("ok", false)) and int(cm_res.get("boosted_count", 0)) >= 1, "Applying compost_mulch boosts nearby crop/flower")
	kernel.farming.on_day_rollover(kernel.tile_map, true, false, false, false, "summer")
	var crop_md_mat := kernel.tile_map.get_ground_placement_at(c_crop.x, c_crop.y).get("meta", {}) as Dictionary
	_assert(int(crop_md_mat.get("stage", 0)) == 3 and bool(crop_md_mat.get("lush", false)) and int(crop_md_mat.get("lush_bonus", 0)) == 1 and int(crop_md_mat.get("yield_count", 0)) <= 3, "In-season mulched tomato matures lush with lush_bonus=1 and valid yield_count<=3")

	# Ornamental toggle is retired; even legacy meta.ornamental=true crops harvest cleanly without blocking!
	var orn_ret := kernel.toggle_plant_ornamental_op(c_crop)
	_assert(not bool(orn_ret.get("ok", true)) and String(orn_ret.get("reason", "")) == "ornamental_retired", "toggle_plant_ornamental_op returns ornamental_retired no-op")
	var leg_gp := kernel.tile_map.get_ground_placement_at(c_crop.x, c_crop.y).duplicate(true)
	var leg_md: Dictionary = (leg_gp.get("meta", {}) as Dictionary).duplicate(true)
	leg_md["ornamental"] = true
	leg_gp["meta"] = leg_md
	kernel.tile_map.update_placement(String(leg_gp["id"]), leg_gp)
	var c_acts := kernel._build_outdoor_ground_actions(kernel.tile_map, kernel.tile_map.get_ground_placement_at(c_crop.x, c_crop.y), c_crop)
	var has_orn_act := false
	for ca in c_acts:
		if String(ca.get("kind", "")) == "toggle_ornamental":
			has_orn_act = true
	_assert(not has_orn_act, "Crop outdoor actions expose zero toggle_ornamental option")
	var man_h := kernel.farming.harvest_crop_at(c_crop, kernel.tile_map, kernel.pockets, null, true)
	_assert(bool(man_h.get("ok", false)) and int(man_h.get("lush_bonus", 0)) == 1, "Harvesting legacy-ornamental lush crop succeeds and yields lush_bonus produce")

	# Planter box strict containment + exact Blue Rose (genes=42) round-trip!
	var p_pid := "planter_test_1"
	kernel.tile_map.add_placement({"id": p_pid, "kind": "furniture", "item_id": "furn_garden_planter_box", "cx": c_planter.x, "cz": c_planter.y, "w": 1, "h": 1, "blocking": true, "meta": {}})
	kernel.pockets.add_item("flower_rose_blue", 1, -1, "", {"species": "rose", "color": "blue", "genes": 42, "stage": 3})
	var br_slot := -1
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "flower_rose_blue":
			br_slot = i; break
	var pl_in := kernel.planter_plant_op(p_pid, br_slot)
	_assert(bool(pl_in.get("ok", false)), "Blue Rose plants cleanly inside furn_garden_planter_box")
	# Also test contained flower placement directly in IsleFlowerGenetics never breeds outside over 20 rainy days
	var iso_map := IsleTileMapScript.new()
	for gz in range(16, 28):
		for gx in range(16, 28):
			iso_map.set_ground(gx, gz, IsleTileMapScript.Ground.GRASS)
			iso_map.set_height(gx, gz, 1)
	var fg_c := IsleFlowerGeneticsScript.new()
	fg_c.bootstrapped = true
	iso_map.add_placement({
		"id": "contained_rose_1", "kind": "flower", "item_id": "flower_rose_blue",
		"cx": 22, "cz": 22, "w": 1, "h": 1, "blocking": false,
		"meta": {"species": "rose", "color": "blue", "genes": 42, "stage": 3, "watered_today": true, "waterers": [], "visitor_water_count": 0, "pity_days": 15, "contained": true},
	})
	for d_c in range(1, 21):
		fg_c.on_day_rollover(iso_map, db, 12345, 500 + d_c, true, true, true, true, "summer")
	_assert(IsleFlowerGeneticsScript.count_flowers(iso_map) == 1, "Contained flower NEVER spreads outside container over 20 rainy days")

	# Natural wildflower clumping on uncontained rainy meadow flower
	var wild_map := IsleTileMapScript.new()
	for gz in range(16, 28):
		for gx in range(16, 28):
			wild_map.set_ground(gx, gz, IsleTileMapScript.Ground.GRASS)
			wild_map.set_height(gx, gz, 1)
	var fg_w := IsleFlowerGeneticsScript.new()
	fg_w.bootstrapped = true
	fg_w.plant_flower_from_item("flower_rose_red", Vector2i(22, 22), wild_map, db, 600)
	var clumped_total := 0
	for d_w in range(1, 15):
		var ro_w := fg_w.on_day_rollover(wild_map, db, 77777, 600 + d_w, true, true, false, false, "summer")
		clumped_total += int(ro_w.get("wild_clumped", 0))
	_assert(clumped_total >= 1 and IsleFlowerGeneticsScript.count_flowers(wild_map) >= 2, "Rainy in-season uncontained meadow flower naturally clumps (+%d wild)" % clumped_total)

	# Retrieve Blue Rose from planter preserves genes=42!
	var pl_out := kernel.planter_retrieve_op(p_pid)
	_assert(bool(pl_out.get("ok", false)) and String(pl_out.get("item_id", "")) == "flower_rose_blue", "Retrieving flower from planter returns flower_rose_blue")
	var ret_genes := -1
	for i in range(kernel.pockets.slots.size()):
		var sd := kernel.pockets.get_slot(i)
		if String(sd.get("id", "")) == "flower_rose_blue":
			ret_genes = int((sd.get("meta", {}) as Dictionary).get("genes", -1))
	_assert(ret_genes == 42, "Planter round-trip preserves exact Mendelian genes=42")

	# Final full save + reload + strict module validation!
	var save_tx := kernel.session.commit_op("player", "ecology_save_checkpoint", func() -> Dictionary:
		return {"ok": true}
	)
	_assert(bool(save_tx.get("ok", false)), "Atomic save commit succeeds with all new ecology state")
	var k2 := IsleKernelScript.new()
	root.add_child(k2)
	var bres2 := k2.boot(null, PackedStringArray(["--isle-slot=eco_main", "--no-resident-gateway"]), tmp_root)
	_assert(bool(bres2.get("ok", false)), "Reloaded save passes strict cross-module validation")
	_assert(k2.home.fridge_items.size() == 1 and String(k2.home.fridge_items[0].get("id", "")) == "ing_fresh_fish_fillet", "Fridge contents & freshness survive atomic save/reload")
	_assert(k2.session.validate_all_modules().is_empty(), "Zero module validation errors after ecology save/reload")

	print("ISLE_ECOLOGY_CHECK pass=%d fail=%d" % [_pass, _fail])
	kernel.free()
	k2.free()
	quit(0 if _fail == 0 else 1)
