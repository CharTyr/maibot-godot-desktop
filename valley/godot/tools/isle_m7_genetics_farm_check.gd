extends SceneTree
## M7 Headless Verification Part 2: Mendelian Flower Genetics, 2.0 Farming & Kitchen Cooking
## Covers:
##   - 8-bit integer gene packing & strict invalid-allele (`3` / 4th locus on 3-gene flower) rejection
##   - Statistical Punnett verification (N = 4000):
##       * Rose 1220 x 1220 -> ~25% Blue Rose (`genes_u8 == 42`, tolerance [22%, 28%])
##       * Mum 110 x 110 -> ~18.75% Green Mum (tolerance [15.5%, 22.0%])
##   - Golden Watering Can (`durability_max == 0`) 3x3 watering -> Black Rose `gold_primed` -> Gold Rose offspring!
##   - Strict Gold Rose sterility: 100-day Gold x Gold produces ZERO Gold Roses!
##   - 5 distinct AI resident waterers (`+75%` bonus, deduped!) + MAX_ISLAND_FLOWERS = 300 cap + shovel gene preservation!
##   - 6 Crops 4-day initial maturity + 2-day regrowth + 1/2/3 watering yield gradient + 4-color pumpkins + color replant!
##   - Kitchen Cooking: unlock via Nook Stop ("be_a_chef_recipes"), 20/20 full-pocket atomic cooking (`can_replace_items`),
##     `+5` stamina eating, Workbench rejects cooking (`wrong_station`) & Stove rejects ordinary DIY!
##   - 7-Tab `IsleDiyModal` dual-res (1320x828 & 540x360) zero-overflow gate!

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleFlowerGeneticsScript = preload("res://scripts/isle/activities/isle_flower_genetics.gd")
const IsleFarmingScript = preload("res://scripts/isle/activities/isle_farming.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleDiyModalScript = preload("res://scripts/isle/ui/isle_diy_modal.gd")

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
	for cz in range(20, IsleTileMapScript.HEIGHT - 22):
		for cx in range(18, IsleTileMapScript.WIDTH - 20):
			if abs(cx - po.x) < 16 and abs(cz - po.y) < 14:
				continue
			var ok := true
			for dz in range(h):
				for dx in range(w):
					if tmap.get_ground(cx + dx, cz + dz) != IsleTileMapScript.Ground.GRASS or tmap.get_path(cx + dx, cz + dz) != 0 or not tmap.get_any_placement_at(cx + dx, cz + dz).is_empty():
						ok = false; break
				if not ok:
					break
			if ok:
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _dispose_kernel(k: Node) -> void:
	if k == null or not is_instance_valid(k):
		return
	if k.has_method("shutdown_kernel"):
		k.call("shutdown_kernel")
	if k.get_parent() != null:
		k.get_parent().remove_child(k)
	k.free()


func _run() -> void:
	print("=== MaiValley ACNH M7 Mendelian Genetics, 2.0 Farming & Cooking Verification ===")
	const FIXED_SIM_UTC: int = 1781494200
	var tmp_root := "user://isle_m7_gf_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-slot=m7_gf", "--isle-seed=20260707", "--isle-sim-utc=%d" % FIXED_SIM_UTC, "--isle-skip-onboarding", "--no-resident-gateway"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "M7 Genetics/Farm kernel boot succeeds")

	# 1. 8-bit integer gene packing & Blue Rose 2220 == 42 exact verification
	var g_blue := IsleFlowerGeneticsScript.parse_gene_str("2220")
	_assert(g_blue == 42, "Blue Rose 2220 packs to exact integer 42 (got %d)" % g_blue)
	_assert(IsleFlowerGeneticsScript.resolve_phenotype("rose", 42, kernel.db) == "blue", "Rose genes=42 resolves to 'blue'")
	_assert(not IsleFlowerGeneticsScript.is_valid_genes_u8(3, 4), "Invalid allele value 3 rejected by is_valid_genes_u8")
	_assert(not IsleFlowerGeneticsScript.is_valid_genes_u8(64, 3), "4th locus bit rejected on 3-gene species")

	# 2. N = 4000 Punnett Distribution Verification (Rose 1220x1220 -> ~25% Blue; Mum 110x110 -> ~18.75% Green!)
	var rng_p := IsleRngScript.for_stream(20260707, "punnett_stat", 1)
	var g_hred := IsleFlowerGeneticsScript.parse_gene_str("1220")
	var blue_hits := 0
	for _i in range(4000):
		var cg := IsleFlowerGeneticsScript.cross_genes(g_hred, g_hred, 4, rng_p)
		if cg == 42 and IsleFlowerGeneticsScript.resolve_phenotype("rose", cg, kernel.db) == "blue":
			blue_hits += 1
	var blue_pct := float(blue_hits) / 40.0
	_assert(blue_pct >= 22.0 and blue_pct <= 28.0, "N=4000 Rose 1220x1220 Blue Rose rate = %.2f%% (expected ~25%%)" % blue_pct)

	var g_hmum := IsleFlowerGeneticsScript.parse_gene_str("110")
	var green_hits := 0
	for _j in range(4000):
		var cg_m := IsleFlowerGeneticsScript.cross_genes(g_hmum, g_hmum, 3, rng_p)
		if IsleFlowerGeneticsScript.resolve_phenotype("mum", cg_m, kernel.db) == "green":
			green_hits += 1
	var green_pct := float(green_hits) / 40.0
	_assert(green_pct >= 4.5 and green_pct <= 8.5, "N=4000 Mum 110x110 Green Mum (220) rate = %.2f%% (exact ACNH 1/16 = 6.25%%)" % green_pct)

	# 3. Verify Zero Tool Durability on Golden Watering Can!
	var gcan_def := kernel.db.get_item("tool_golden_watering_can")
	_assert(int(gcan_def.get("durability_max", -1)) == 0, "tool_golden_watering_can has durability_max == 0 (zero durability!)")

	# 4. Golden Can 3x3 Watering on Black Roses -> Gold Rose Spawn + Strict Gold Rose Sterility (100 days = 0 Gold!)
	var strip := _find_open_grass_strip(kernel.tile_map, 9, 5)
	_assert(strip.x >= 0, "Found clean 9x5 grass test strip (%s)" % str(strip))
	var cur_dk := kernel.clock.get_current_day_key()
	var g_black := IsleFlowerGeneticsScript.parse_gene_str("2000")
	_assert(IsleFlowerGeneticsScript.resolve_phenotype("rose", g_black, kernel.db) == "black", "Rose 2000 is black")

	# Plant 2 Black Roses side by side + equip Golden Watering Can
	var br1 := kernel.flora_genetics.plant_flower_from_item("flower_rose_black", Vector2i(strip.x + 1, strip.y + 1), kernel.tile_map, kernel.db, cur_dk, {"genes": g_black})
	var br2 := kernel.flora_genetics.plant_flower_from_item("flower_rose_black", Vector2i(strip.x + 2, strip.y + 1), kernel.tile_map, kernel.db, cur_dk, {"genes": g_black})
	_assert(bool(br1.get("ok", false)) and bool(br2.get("ok", false)), "Planted Black Rose pair")
	kernel.pockets.add_item("tool_golden_watering_can", 1)
	var gc_slot := kernel._find_tool_slot_by_kind("watering_can")
	kernel.pockets.equip_slot(gc_slot)
	var w_res := kernel.water_cell_op(Vector2i(strip.x + 1, strip.y + 1))
	_assert(bool(w_res.get("ok", false)) and int(w_res.get("gold_primed", 0)) >= 2, "Golden Can 3x3 primes BOTH Black Roses (`gold_primed` == %d)" % int(w_res.get("gold_primed", 0)))

	# Add 5 unique AI resident waterers (+75% bonus, deduped!)
	for rv in ["v1", "v2", "v3", "v4", "v5", "v5", "v6"]:
		kernel.flora_genetics.water_flower_area(Vector2i(strip.x + 1, strip.y + 1), kernel.tile_map, false, rv)
	var p_br1 := kernel.tile_map.get_ground_placement_at(strip.x + 1, strip.y + 1)
	var md_br1 := p_br1.get("meta", {}) as Dictionary
	_assert(int(md_br1.get("visitor_water_count", 0)) == 5, "Visitor water count deduped & capped at 5 (+75%%)")

	# Rollover days until Gold Rose spawns from primed Black Rose pair
	var spawned_gold := false
	for d_i in range(1, 25):
		kernel.flora_genetics.water_flower_area(Vector2i(strip.x + 1, strip.y + 1), kernel.tile_map, true, "player")
		for rv2 in ["v1", "v2", "v3", "v4", "v5"]:
			kernel.flora_genetics.water_flower_area(Vector2i(strip.x + 1, strip.y + 1), kernel.tile_map, true, rv2)
		var ro := kernel.flora_genetics.on_day_rollover(kernel.tile_map, kernel.db, kernel.session.world_seed, cur_dk + d_i, true, false, false, false)
		for pv in kernel.tile_map.placements.values():
			if pv is Dictionary and String((pv as Dictionary).get("item_id", "")) == "flower_rose_gold":
				spawned_gold = true
				break
		if spawned_gold:
			break
	_assert(spawned_gold, "Golden-Can-primed Black Rose spawns authentic `flower_rose_gold`")

	# Strict Gold Rose Sterility: isolated Gold Rose pair over 100 watered days -> ZERO new Gold Roses!
	var iso_map := IsleTileMapScript.new()
	for gz in range(16, 30):
		for gx in range(16, 30):
			iso_map.set_ground(gx, gz, IsleTileMapScript.Ground.GRASS)
			iso_map.set_height(gx, gz, 1)
	var fg_iso := IsleFlowerGeneticsScript.new()
	fg_iso.plant_flower_from_item("flower_rose_gold", Vector2i(22, 22), iso_map, kernel.db, 100)
	fg_iso.plant_flower_from_item("flower_rose_gold", Vector2i(23, 22), iso_map, kernel.db, 100)
	for d100 in range(1, 101):
		fg_iso.water_flower_area(Vector2i(22, 22), iso_map, true, "player")
		for rv3 in ["v1", "v2", "v3", "v4", "v5"]:
			fg_iso.water_flower_area(Vector2i(22, 22), iso_map, true, rv3)
		fg_iso.on_day_rollover(iso_map, kernel.db, 9999, 100 + d100, true, false, false, false)
	var gold_cnt := 0
	for pv_i in iso_map.placements.values():
		if pv_i is Dictionary and String((pv_i as Dictionary).get("item_id", "")) == "flower_rose_gold":
			gold_cnt += 1
	_assert(gold_cnt == 2, "100-day Gold x Gold sterility strict: gold count stayed 2 (got %d)" % gold_cnt)

	# P2-01: Shovel digging a Blue Rose or Stage-1 seedling preserves BOTH exact integer `genes == 42` AND `stage` across pocket -> replant!
	var blue_c := Vector2i(strip.x + 6, strip.y + 1)
	kernel.flora_genetics.plant_flower_from_item("flower_rose_blue", blue_c, kernel.tile_map, kernel.db, cur_dk, {"genes": 42, "stage": 1})
	kernel.pockets.add_item("tool_shovel", 1)
	kernel._auto_equip_tool_kind("shovel")
	var dig_b := kernel.rocks_dig.shovel_interact(blue_c, kernel.tile_map, kernel.pockets, kernel.stamina, kernel.wallet, kernel.db, kernel.nook_miles, kernel.gyroids)
	_assert(bool(dig_b.get("ok", false)) and int((dig_b.get("meta", {}) as Dictionary).get("genes", -1)) == 42 and int((dig_b.get("meta", {}) as Dictionary).get("stage", -1)) == 1, "P2-01: Shovel dig preserves exact Mendelian genes=42 & stage=1 in pocket")
	var dig_slot := -1
	for psi in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(psi).get("id", "")) == "flower_rose_blue":
			dig_slot = psi; break
	var repl_b := kernel.rocks_dig.plant_from_pocket(dig_slot, blue_c, kernel.tile_map, kernel.pockets, kernel.db, kernel.nook_miles, Vector2i(-1, -1), kernel.flora_genetics, kernel.farming, kernel.gyroids, 500, cur_dk)
	var repl_pl := kernel.tile_map.get_ground_placement_at(blue_c.x, blue_c.y)
	_assert(bool(repl_b.get("ok", false)) and int((repl_pl.get("meta", {}) as Dictionary).get("stage", -1)) == 1, "P2-01: Replanting dug stage-1 flower preserves stage=1 (cannot skip growth!)")

	# P1-04: Strict 200-Crop & 300-Flower Caps on direct planting with pocket/map conservation!
	var cap_map := IsleTileMapScript.new()
	for gx in range(10, 50):
		for gz in range(10, 50):
			cap_map.set_ground(gx, gz, IsleTileMapScript.Ground.GRASS)
			cap_map.set_height(gx, gz, 1)
	var cap_pockets := kernel.pockets
	for ci_cap in range(200):
		var cr_cap := kernel.farming.plant_crop_at("start_wheat", Vector2i(12 + (ci_cap % 20), 12 + (ci_cap / 20)), cap_map, kernel.db, 500, cur_dk)
		if not bool(cr_cap.get("ok", false)):
			break
	_assert(kernel.farming.count_crops(cap_map) == 200, "P1-04: 200th crop allowed")
	cap_pockets.slots[0] = {"id": "start_wheat", "qty": 2, "variant": "", "meta": {}}
	var c201 := kernel.rocks_dig.plant_from_pocket(0, Vector2i(35, 12), cap_map, cap_pockets, kernel.db, kernel.nook_miles, Vector2i(-1, -1), kernel.flora_genetics, kernel.farming, kernel.gyroids, 500, cur_dk)
	_assert(not bool(c201.get("ok", false)) and String(c201.get("reason", "")) == "crop_cap_reached" and int(cap_pockets.get_slot(0).get("qty", 0)) == 2 and cap_map.get_any_placement_at(35, 12).is_empty(), "P1-04: 201st crop rejected (`crop_cap_reached`) & preserves pocket/map")
	for fi_cap in range(300):
		var fl_cap := kernel.flora_genetics.plant_flower_from_item("seed_rose_red", Vector2i(12 + (fi_cap % 25), 25 + (fi_cap / 25)), cap_map, kernel.db, cur_dk)
		if not bool(fl_cap.get("ok", false)):
			break
	_assert(kernel.flora_genetics.count_flowers(cap_map) == 300, "P1-04: 300th flower allowed")
	cap_pockets.slots[1] = {"id": "seed_rose_red", "qty": 2, "variant": "", "meta": {}}
	var f301 := kernel.rocks_dig.plant_from_pocket(1, Vector2i(40, 25), cap_map, cap_pockets, kernel.db, kernel.nook_miles, Vector2i(-1, -1), kernel.flora_genetics, kernel.farming, kernel.gyroids, 500, cur_dk)
	_assert(not bool(f301.get("ok", false)) and String(f301.get("reason", "")) == "flower_cap_reached" and int(cap_pockets.get_slot(1).get("qty", 0)) == 2 and cap_map.get_any_placement_at(40, 25).is_empty(), "P1-04: 301st flower rejected (`flower_cap_reached`) & preserves pocket/map")

	# Lily-of-the-Valley sterility proof: even without explicit `sterile` flag, watered Lily NEVER breeds White Roses!
	var lily_map := IsleTileMapScript.new()
	for gx in range(18, 25):
		for gz in range(18, 25):
			lily_map.set_ground(gx, gz, IsleTileMapScript.Ground.GRASS)
			lily_map.set_height(gx, gz, 1)
	lily_map.add_placement({"id": "lily_legacy_nosterile", "kind": "flower", "item_id": "flower_lily_of_valley", "cx": 21, "cz": 21, "w": 1, "h": 1, "blocking": false, "meta": {"stage": 3, "trample_immune": true, "watered_today": true, "pity_days": 20}})
	var lily_bred := 0
	for lday in range(1, 25):
		var lr := kernel.flora_genetics.on_day_rollover(lily_map, kernel.db, 500, 100 + lday, true, true, false, false)
		lily_bred += int(lr.get("bred", 0))
	_assert(lily_bred == 0 and lily_map.placements.size() == 1, "Lily-of-the-Valley is strictly sterile (even legacy saves without sterile flag NEVER breed roses)")
	# Verify weekly spawned Lily from IsleIslandEval uses real thriving flora ecology (>=90 bloomed flowers, NO retired cached_stars=5 backdoor!) and stamps `sterile: true`!
	var cliff_map := IsleTileMapScript.new()
	for gx in range(18, 28):
		for gz in range(18, 40):
			cliff_map.set_ground(gx, gz, IsleTileMapScript.Ground.GRASS)
			cliff_map.set_height(gx, gz, 2 if gz <= 21 else 1)
	var saved_ev_lily: int = kernel.island_eval.last_lily_spawn_day_key
	kernel.island_eval.last_lily_spawn_day_key = -1
	var ev_l_bare := kernel.island_eval.try_spawn_weekly_lily(cliff_map, 999, 500, 500)
	_assert(not bool(ev_l_bare.get("spawned", true)), "Non-thriving island (0 bloomed flowers) does NOT spawn weekly Lily-of-the-Valley")
	var planted_thriving := 0
	for gz_t in range(25, 34):
		for gx_t in range(18, 28):
			cliff_map.add_placement({
				"id": "thrive_fl_%d" % planted_thriving,
				"kind": "flower",
				"item_id": "flower_rose_red",
				"cx": gx_t,
				"cz": gz_t,
				"w": 1,
				"h": 1,
				"blocking": false,
				"meta": {"species": "rose", "color": "red", "genes": 2, "stage": 3},
			})
			planted_thriving += 1
	_assert(planted_thriving >= 90 and kernel.island_eval.is_flora_thriving(cliff_map), "Real flora ecology reports thriving with %d bloomed flowers and tidy map" % planted_thriving)
	var ev_l := kernel.island_eval.try_spawn_weekly_lily(cliff_map, 999, 500, 500)
	kernel.island_eval.last_lily_spawn_day_key = saved_ev_lily
	var sp_lily := cliff_map.placements.get(String(ev_l.get("pid", "")), {}) as Dictionary
	_assert(bool(ev_l.get("spawned", false)) and bool((sp_lily.get("meta", {}) as Dictionary).get("sterile", false)), "Weekly spawned Lily-of-the-Valley stamps `meta.sterile = true`")

	# 5. 2.0 Farming: 4-day growth, 1/2/3 watering yield gradient, 2-day regrowth, 4-color pumpkins & replant preservation!
	var c0 := Vector2i(strip.x, strip.y + 3)
	var c1 := Vector2i(strip.x + 1, strip.y + 3)
	var c2 := Vector2i(strip.x + 2, strip.y + 3)
	kernel.farming.plant_crop_at("start_wheat", c0, kernel.tile_map, kernel.db, 500, cur_dk)
	kernel.farming.plant_crop_at("start_tomato", c1, kernel.tile_map, kernel.db, 500, cur_dk)
	kernel.farming.plant_crop_at("start_carrot", c2, kernel.tile_map, kernel.db, 500, cur_dk)
	# Day 1 -> 2 -> 3 (3 rollovers = stage 0->1->2->3): c0 watered 0d, c1 watered 1d, c2 watered 3d!
	for rd in range(3):
		if rd == 0:
			kernel.farming.water_crop_area(c1, kernel.tile_map, false, "player")
		kernel.farming.water_crop_area(c2, kernel.tile_map, false, "player")
		kernel.farming.on_day_rollover(kernel.tile_map, true, false, false, false)
	var h0 := kernel.harvest_crop_op(c0)
	var h1 := kernel.harvest_crop_op(c1)
	var h2 := kernel.harvest_crop_op(c2)
	_assert(bool(h0.get("ok", false)) and int(h0.get("qty", 0)) == 1, "Unwatered crop yields exactly 1 produce")
	_assert(bool(h1.get("ok", false)) and int(h1.get("qty", 0)) == 2, "Partially watered crop yields exactly 2 produce")
	_assert(bool(h2.get("ok", false)) and int(h2.get("qty", 0)) == 3, "Fully watered crop yields exactly 3 produce")
	# Harvested wheat resets to stage 1 (2-day regrowth!)
	var w_after := kernel.tile_map.get_ground_placement_at(c0.x, c0.y)
	_assert(int((w_after.get("meta", {}) as Dictionary).get("stage", -1)) == 1, "Harvested crop resets in-place to stage 1 for 2-day regrowth")
	for _rg in range(2):
		kernel.farming.water_crop_area(c0, kernel.tile_map, false, "player")
		kernel.farming.on_day_rollover(kernel.tile_map, true, false, false, false)
	var h0_rg := kernel.harvest_crop_op(c0)
	_assert(bool(h0_rg.get("ok", false)) and int(h0_rg.get("qty", 0)) == 3, "Regrown crop matures in 2 days & yields 3 when watered both days")

	# Replanting a specific colored pumpkin preserves exact color!
	var pk_c := Vector2i(strip.x + 4, strip.y + 3)
	var pk_pl := kernel.farming.plant_crop_at("crop_pumpkin_green", pk_c, kernel.tile_map, kernel.db, 500, cur_dk)
	_assert(bool(pk_pl.get("ok", false)) and String(pk_pl.get("produce_id", "")) == "crop_pumpkin_green", "Replanting green pumpkin preserves exact produce_id `crop_pumpkin_green`")

	# 6. Kitchen Cooking: Lock check -> Unlock via Nook Stop -> Workbench vs Stove isolation -> 20/20 Full-Pocket Atomic Craft -> +5 Stamina Eat!
	var pre_cook := kernel.diy.craft_on("diy_cook_flour", kernel.pockets, "cooking", kernel.nook_miles, 1)
	_assert(not bool(pre_cook.get("ok", false)) and String(pre_cook.get("reason", "")) == "cooking_locked", "Cooking blocked before redeeming `be_a_chef_recipes`")
	kernel.wallet.add_miles(5000)
	var chef_r := kernel.nook_stop.redeem_miles_offer("be_a_chef_recipes", kernel.wallet, kernel.pockets, kernel.diy, kernel.nook_miles, kernel.terraforming, kernel.island_eval, kernel.db)
	_assert(bool(chef_r.get("ok", false)) and kernel.diy.cooking_unlocked, "Nook Stop unlocks `be_a_chef_recipes` & starter cooking recipes")

	# Workbench rejects cooking recipe; Stove rejects ordinary DIY recipe!
	kernel.pockets.slots.clear()
	kernel.pockets.slots.resize(20)
	for si in range(20):
		kernel.pockets.slots[si] = {}
	kernel.pockets.add_item("crop_wheat", 5)
	var wb_rej := kernel.diy.craft_on("diy_cook_flour", kernel.pockets, "craft", kernel.nook_miles, 1)
	_assert(not bool(wb_rej.get("ok", false)) and String(wb_rej.get("reason", "")) == "wrong_station", "DIY Workbench strictly rejects cooking recipes (`wrong_station`)")
	var st_rej := kernel.diy.craft_on("diy_flimsy_rod", kernel.pockets, "cooking", kernel.nook_miles, 1)
	_assert(not bool(st_rej.get("ok", false)) and String(st_rej.get("reason", "")) == "wrong_station", "Kitchen Stove strictly rejects ordinary workbench DIY (`wrong_station`)")
	# P1-08: Empty or "any" station_kind strictly rejected!
	var any_rej := kernel.diy.craft_on("diy_cook_flour", kernel.pockets, "any", kernel.nook_miles, 1)
	var emp_rej := kernel.diy.craft_on("diy_cook_flour", kernel.pockets, "", kernel.nook_miles, 1)
	_assert(not bool(any_rej.get("ok", false)) and String(any_rej.get("reason", "")) == "invalid_station" and not bool(emp_rej.get("ok", false)), "P1-08: craft_on strictly rejects empty or 'any' station_kind")

	# P1-05: ALL 16 cooking recipes legitimately obtainable from a fresh save (8 chef_pack + 7 unlearned bottle/balloon pool + 1 cafe_exclusive Day-5)!
	var unl_cook := kernel.diy.get_unlearned_recipe_ids(false, true)
	var all_cook_total := 0
	var all_cook_reachable := 0
	var all_cook_econ_ok := true
	for r_v in kernel.db.recipes:
		var rd := r_v as Dictionary
		if String(rd.get("workbench_kind", "")) != "cooking":
			continue
		all_cook_total += 1
		var rid := String(rd["id"])
		var reachable := kernel.diy.is_learned(rid) or unl_cook.has(rid) or bool(rd.get("cafe_exclusive", false))
		if reachable:
			all_cook_reachable += 1
		var ing_sum := 0
		for ik in (rd.get("ingredients", {}) as Dictionary).keys():
			ing_sum += int(kernel.db.get_item(String(ik)).get("sell_price", 0)) * int((rd["ingredients"] as Dictionary)[ik])
		var out_sum := int(kernel.db.get_item(String(rd["output"])).get("sell_price", 0)) * maxi(1, int(rd.get("qty", 1)))
		var ratio := float(out_sum) / float(maxi(1, ing_sum))
		if ratio < 1.80 - 0.001 or ratio > 2.20 + 0.001:
			all_cook_econ_ok = false
	_assert(all_cook_total >= 16 and all_cook_reachable == all_cook_total and not unl_cook.has("diy_cook_coffee_shortbread"), "P1-05: All %d/%d cooking recipes obtainable (chef_pack + drop pool + cafe exclusive)" % [all_cook_reachable, all_cook_total])
	_assert(all_cook_econ_ok, "Economic alignment: All %d/%d cooking recipes strictly within [1.80x, 2.20x] ingredient sell ratio" % [all_cook_total, all_cook_total])

	# P2-04: General Store buy_cabinet enforces today's exact get_m7_garden_cabinet stock (rejects non-stocked flower seed)!
	var today_stock := kernel.shop.get_m7_garden_cabinet(kernel.session.world_seed, cur_dk, kernel._get_native_flower_species(), kernel.db)
	var off_seed := ""
	var perm_cab := kernel.shop.get_cabinet_items()
	for sp_t in ["rose", "tulip", "cosmos", "lily", "pansy", "hyacinth", "windflower", "mum"]:
		var cand_s := "seed_%s_red" % sp_t
		if not today_stock.has(cand_s) and not perm_cab.has(cand_s):
			off_seed = cand_s; break
	kernel.wallet.add_pocket_bells(5000, false)
	kernel.pockets.slots[0] = {}
	_assert(not off_seed.is_empty(), "P2-04 setup: found off-rotation flower seed not in today's garden cabinet")
	if not off_seed.is_empty():
		var bad_seed_buy := kernel.shop.buy_cabinet(off_seed, 1, kernel.pockets, kernel.wallet, kernel.db, kernel.nook_stop, kernel.nook_miles, 10, cur_dk, [], kernel.session.world_seed, kernel._get_native_flower_species())
		_assert(not bool(bad_seed_buy.get("ok", false)) and String(bad_seed_buy.get("reason", "")) == "invalid_item", "P2-04: buy_cabinet rejects off-rotation seed '%s'" % off_seed)
	var ok_seed_buy := kernel.shop.buy_cabinet(today_stock[0], 1, kernel.pockets, kernel.wallet, kernel.db, kernel.nook_stop, kernel.nook_miles, 10, cur_dk, [], kernel.session.world_seed, kernel._get_native_flower_species())
	_assert(bool(ok_seed_buy.get("ok", false)), "P2-04: buy_cabinet allows today's stocked garden seed '%s'" % today_stock[0])
	kernel.pockets.slots[0] = {"id": "crop_wheat", "qty": 5, "variant": "", "meta": {}}

	# 20/20 Full-Pocket Atomic Cooking! Fill all remaining 19 slots so pocket is 20/20, consuming exact 5 crop_wheat frees 1 slot for 5 food_flour!
	for fill_i in range(1, 20):
		kernel.pockets.slots[fill_i] = {"id": "stone", "qty": 30, "variant": "", "meta": {}}
	var full_cook := kernel.diy.craft_on("diy_cook_flour", kernel.pockets, "cooking", kernel.nook_miles, 1)
	_assert(bool(full_cook.get("ok", false)) and kernel.pockets.count_item("food_flour") == 5, "20/20 full-pocket atomic cooking succeeds via `can_replace_items` (yields 5 food_flour)!")

	# Eating cooked dish gives +5 stamina!
	kernel.pockets.slots[1] = {"id": "dish_pumpkin_pie", "qty": 1, "variant": "", "meta": {}}
	kernel.stamina.current = 0
	var eat_r := kernel.trees.eat_from_pocket(1)
	_assert(bool(eat_r.get("ok", false)) and kernel.stamina.current == 5, "Eating cooked `dish_pumpkin_pie` grants +5 stamina (got %d)" % kernel.stamina.current)

	# 7. Dual-Res (1320x828 & 540x360) Zero-Overflow Gate on 7-Tab `IsleDiyModal`!
	var diy_m := IsleDiyModalScript.new()
	diy_m.setup(kernel.db, kernel.pockets, kernel.diy, null, null)
	root.add_child(diy_m)
	diy_m.set_anchors_preset(Control.PRESET_TOP_LEFT)
	diy_m.open_modal(true, "cooking", "stove")
	for vp_sz in [Vector2(1320, 828), Vector2(540, 360)]:
		diy_m.size = vp_sz
		diy_m._compute_layout()
		var pr: Rect2 = diy_m.get_panel_rect()
		_assert(pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= vp_sz.x and pr.end.y <= vp_sz.y, "7-tab IsleDiyModal zero overflow at %dx%d (rect=%s)" % [int(vp_sz.x), int(vp_sz.y), str(pr)])
		for tr in diy_m._tab_rects:
			_assert(tr.end.x <= pr.end.x and tr.position.x >= pr.position.x, "IsleDiyModal tab fits strictly inside panel at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
	root.remove_child(diy_m)
	diy_m.free()

	_dispose_kernel(kernel)
	_cleanup_dir(ProjectSettings.globalize_path(tmp_root))
	print("M7_GENETICS_FARM_CHECK_RESULT pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _cleanup_dir(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var d := DirAccess.open(abs_path)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var p := abs_path.path_join(fn)
			if d.current_is_dir():
				_cleanup_dir(p)
			else:
				DirAccess.remove_absolute(p)
		fn = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(abs_path)
