extends SceneTree
## M6 Headless Verification Part 1 (Hardened v2):
## - Real v5-on-disk Save Boot -> Auto-Migration -> v6 Reload & Non-Empty M6 Reward Roundtrip
## - P1-01 Golden Watering Can Progression Gate (excluded from bottles, balloons, empty pool, pocket card before 5★)
## - Pure Integer Centi-Point 1-5 Star Island Eval + Exact Boundaries:
##     * Dropped fences & player-dropped branches strictly count as clutter (P2-01)
##     * Natural branches strictly exempt
##     * Congestion exact boundary: 44/64 PASS vs 45/64 PENALTY
##     * Tree cap exact boundary: 220 PASS vs 221 PENALTY
##     * Weed scoring exact boundary: 100 (+30) vs 101 (+29) vs 130 (0)
##     * First Golden Can claim rejected if stars drop 5★ -> 4★ before claim
## - 5-Star Weekly Cliff-Edge Lily-of-the-Valley: 4-neighbor height drop, 7-day gate, 15-lily cap,
##   rollback immune, trample immune, shovel uproot & indoor decor placement (P2-02)
## - P1-03 Transactional Flower Trample (session revision increments, read_only blocked, failed commit rolls back)
## - P2-05 Pure Read-Only TownHall Rating Tab Draw (zero mutation!) & P1-06 Corrupt State Rejection
## - Dual-Res (1320x828 & 540x360) Zero-Overflow UI Gate for Town Hall "rating" 5th Tab.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandEvalScript = preload("res://scripts/isle/meta/isle_island_eval.gd")
const IsleConcertScript = preload("res://scripts/isle/facilities/isle_concert.gd")
const IsleHomeEvalScript = preload("res://scripts/isle/meta/isle_home_eval.gd")
const IsleTownHallModalScript = preload("res://scripts/isle/ui/isle_town_hall_modal.gd")
const IsleInteriorDecorUiScript = preload("res://scripts/isle/ui/isle_interior_decor_ui.gd")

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


func _run() -> void:
	print("=== MaiValley ACNH M6 Island Rating, Lily-of-the-Valley & v6 Migration Check (v2) ===")
	var tmp_root := "user://isle_m6_rating_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]

	# 1. Save migration chain v1/v3/v4/v5 -> current & future_version rejection
	var sv := IsleSaveScript.new(tmp_root)
	_assert(IsleSaveScript.CURRENT_VERSION >= 6, "IsleSave.CURRENT_VERSION >= 6")
	for src_ver in [1, 3, 4, 5]:
		var sample := {
			"schema": IsleSaveScript.SCHEMA,
			"version": src_ver,
			"world_seed": 20260601,
			"modules": {
				"tile_map": {}, "clock": {"high_water_day_key": 20600}, "wallet": {}, "stamina": {},
				"pockets": {}, "trees": {}, "nook_miles": {}, "onboarding": {"phone_unlocked": true, "unlocked_apps": ["camera", "diy"]},
			},
		}
		var mres: Dictionary = sv.run_migrations(sample, src_ver)
		_assert(bool(mres.get("ok", false)) and int(mres.get("version", 0)) == IsleSaveScript.CURRENT_VERSION, "Migration v%d -> current succeeds" % src_ver)
		var mmods: Dictionary = (mres.get("world", {}) as Dictionary).get("modules", {}) as Dictionary
		for rk in ["island_eval", "concert", "home_eval"]:
			_assert(mmods.has(rk), "v%d -> current includes '%s'" % [src_ver, rk])

	var fut_v := IsleSaveScript.CURRENT_VERSION + 1
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(sv.slot_dir("future_m6")))
	var fp := sv.primary_path("future_m6")
	var f_out := FileAccess.open(fp, FileAccess.WRITE)
	f_out.store_string(JSON.stringify(IsleSaveScript.build_envelope({"modules": {}}, 1, fut_v)))
	f_out.close()
	var fut_res := sv.parse_and_validate_file(fp)
	_assert(not bool(fut_res.get("ok", false)) and String(fut_res.get("reason", "")) == "future_version", "v%d save rejected as future_version" % fut_v)

	# Empty from_dict({}) passes validate_state() on all 3 M6 modules
	for m_obj in [IsleIslandEvalScript.new(), IsleConcertScript.new(), IsleHomeEvalScript.new()]:
		m_obj.from_dict({})
		_assert(m_obj.validate_state().is_empty(), "%s from_dict({}) passes validate_state()" % m_obj.get_script().get_global_name())

	# 2. Boot kernel & test REAL v5 save on disk -> live boot migration -> v6 reload!
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-skip-onboarding", "--no-resident-gateway", "--isle-slot=m6_r1", "--isle-seed=20260601"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "Kernel boots cleanly for M6 rating check")
	if not bool(bres.get("ok", false)):
		_finish(kernel)
		return

	# Synthesize a REAL complete v5 save file on disk (strip M6 modules & stamp version=5), boot a fresh kernel on it!
	var v5_world := kernel.session.export_world_dict()
	var v5_mods := v5_world["modules"] as Dictionary
	v5_mods.erase("island_eval")
	v5_mods.erase("concert")
	v5_mods.erase("home_eval")
	v5_world["version"] = 5
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(sv.slot_dir("real_v5_slot")))
	var v5_path := sv.primary_path("real_v5_slot")
	var f_v5 := FileAccess.open(v5_path, FileAccess.WRITE)
	f_v5.store_string(JSON.stringify(IsleSaveScript.build_envelope(v5_world, 3, 5)))
	f_v5.close()
	var k_mig := IsleKernelScript.new()
	root.add_child(k_mig)
	var mig_boot := k_mig.boot(null, PackedStringArray(["--no-resident-gateway", "--isle-slot=real_v5_slot"]), tmp_root)
	_assert(bool(mig_boot.get("ok", false)) and not k_mig.session.read_only, "Real full v5 save on disk boots & auto-migrates cleanly without read_only")
	_assert(k_mig.island_eval.bootstrapped, "Migrated v5 save bootstraps island_eval automatically")
	# Write a commit on migrated slot and reboot a 2nd time to prove v6 disk reload works cleanly!
	var post_mig_ev := k_mig.evaluate_island_op(true)
	_assert(bool(post_mig_ev.get("ok", false)), "Post-migration v6 commit succeeds on disk")
	k_mig.queue_free()
	var k_mig2 := IsleKernelScript.new()
	root.add_child(k_mig2)
	var mig_reboot := k_mig2.boot(null, PackedStringArray(["--no-resident-gateway", "--isle-slot=real_v5_slot"]), tmp_root)
	_assert(bool(mig_reboot.get("ok", false)) and not k_mig2.session.read_only, "Reloading migrated v6 save from disk succeeds cleanly")
	k_mig2.queue_free()

	# Verify Golden Watering Can tool has durability_max == 0 & Lily-of-the-Valley exists in DB
	var gcan := kernel.db.get_item("tool_golden_watering_can")
	_assert(not gcan.is_empty() and int(gcan.get("durability_max", -1)) == 0, "tool_golden_watering_can has durability_max == 0")
	var lily_def := kernel.db.get_item("flower_lily_of_valley")
	_assert(not lily_def.is_empty() and String(lily_def.get("category", "")) == "flower", "flower_lily_of_valley loaded in ContentDB")

	# P1-01: Golden Watering Can DIY STRICTLY excluded from bottles, balloons, empty pool & pocket card learning!
	_assert(not kernel.diy.get_unlearned_recipe_ids(false).has("diy_golden_watering_can"), "P1-01: diy_golden_watering_can excluded from unlearned droppable pool")
	_assert(not kernel.diy.get_all_droppable_recipe_ids().has("diy_golden_watering_can"), "P1-01: diy_golden_watering_can excluded from all droppable fallback pool")
	# Learn EVERY OTHER recipe so only diy_golden_watering_can remains unlearned -> bottle & balloon MUST NOT drop it!
	var saved_learned: Array[String] = kernel.diy.learned_recipes.duplicate()
	for r_v in kernel.db.recipes:
		var rid := String((r_v as Dictionary).get("id", ""))
		if rid != "diy_golden_watering_can" and not kernel.diy.learned_recipes.has(rid):
			kernel.diy.learned_recipes.append(rid)
	_assert(kernel.diy.get_unlearned_recipe_ids(false).is_empty(), "P1-01: unlearned droppable pool empty when only progression-locked recipe remains")
	var b_test := kernel.sky_gifts.spawn_daily_bottle(kernel.tile_map, kernel.diy, kernel.db, 999, 20260601)
	if bool(b_test.get("ok", false)):
		var b_rid := String(b_test.get("recipe_id", ""))
		_assert(b_rid != "diy_golden_watering_can", "P1-01: Message bottle NEVER drops diy_golden_watering_can even on empty pool fallback")
	# Balloon present empty-pool test: open 16 red presents when ONLY diy_golden_watering_can is unlearned -> NEVER granted!
	var balloon_leaked_gold := false
	for bp_i in range(16):
		kernel.pockets.slots[18] = {"id": "balloon_present", "qty": 1, "meta": {"color": "red", "loot_seed": 500 + bp_i}}
		var op_r := kernel.sky_gifts.open_present(18, kernel.pockets, kernel.wallet, kernel.diy, kernel.db, 20260601)
		if String((op_r.get("meta", {}) as Dictionary).get("recipe_id", "")) == "diy_golden_watering_can":
			balloon_leaked_gold = true
		kernel.pockets.slots[18] = {}
	_assert(not balloon_leaked_gold, "P1-01: Balloon presents NEVER drop diy_golden_watering_can even when unlearned pool only contains it")
	# Directly forging a pocket recipe card for diy_golden_watering_can MUST be rejected by learn_card_from_pocket!
	var fake_slot: int = 19
	kernel.pockets.slots[fake_slot] = {"id": "diy_recipe_card", "qty": 1, "meta": {"recipe_id": "diy_golden_watering_can"}}
	var card_res := kernel.diy.learn_card_from_pocket(kernel.pockets, fake_slot)
	_assert(not bool(card_res.get("ok", false)) and String(card_res.get("reason", "")) == "progression_locked_recipe", "P1-01: Pocket recipe card refuses progression-locked diy_golden_watering_can")
	kernel.pockets.slots[fake_slot] = {}
	kernel.diy.learned_recipes.assign(saved_learned)

	# Verify 12 songs loaded and excluded from furniture drop pool
	_assert(kernel.db.get_all_songs().size() == 12, "Exactly 12 original acoustic songs loaded")
	var fpool := kernel.db.get_furniture_drop_pool()
	var leaked := false
	for iid_p in fpool:
		if iid_p.begins_with("music_") or iid_p.begins_with("hha_"):
			leaked = true
			break
	_assert(not leaked, "music_record and hha_trophy strictly excluded from furniture drop pool")

	# 3. Connected-component incline counting: 2 adjacent ramp cells count as 1 incline (NOT 2!)
	kernel.tile_map.ramps.clear()
	kernel.tile_map.ramps["40,40"] = {"dir": "north", "style": "natural_ramp"}
	kernel.tile_map.ramps["41,40"] = {"dir": "north", "style": "natural_ramp"}
	kernel.tile_map.ramps["50,40"] = {"dir": "north", "style": "stone_staircase"}
	kernel.tile_map.ramps["51,40"] = {"dir": "north", "style": "stone_staircase"}
	_assert(IsleIslandEvalScript.count_connected_inclines(kernel.tile_map) == 2, "2 pairs of 2-cell-wide ramps count strictly as 2 inclines")

	# 4. Fresh starter island starts below 3 stars (few villagers) -> Kui asks for more residents
	var rep0 := kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)
	_assert(int(rep0["stars"]) < 3, "Fresh starter island with 2 residents is below 3 stars (got %d)" % int(rep0["stars"]))
	_assert("常驻居民" in String(rep0["advice"]), "Kui advice identifies missing villagers as bottleneck")

	# 5. Build up to 5★ cleanly across distinct 8x8 blocks (using 100% REAL villager plots/houses & canonical furniture IDs!)
	kernel.wallet.add_pocket_bells(120000, false)
	var v_pool := kernel.db.villagers_pool
	for vd_v in v_pool:
		if kernel.villagers.get_villager_count() >= 8:
			break
		var vid := String((vd_v as Dictionary).get("id", ""))
		if not vid.is_empty() and not kernel.villagers.roster.has(vid):
			var bp := kernel.villagers.buy_housing_plot(kernel.tile_map, kernel.wallet)
			if bool(bp.get("ok", false)):
				kernel.villagers.recruit_villager(vid, kernel.db, kernel.tile_map, kernel.clock.get_current_day_key(), true)
	_assert(kernel.villagers.get_villager_count() >= 8, "Island populated with 8 residents for 5-star check")

	kernel.town_hall.stage = 1
	kernel.tile_map.add_placement({"id": "m6_shop_t2", "kind": "shop_t2", "cx": 24, "cz": 24, "w": 4, "h": 3, "blocking": true})
	kernel.tile_map.add_placement({"id": "m6_tailor", "kind": "tailor_shop", "cx": 30, "cz": 24, "w": 4, "h": 3, "blocking": true})
	for bi in range(8):
		kernel.tile_map.bridges["m6_b_%d" % bi] = {"cx": 20 + bi * 5, "cz": 30, "dir": "east", "span": 3, "style": "stone_bridge"}
	for ii in range(6):
		kernel.tile_map.ramps["%d,34" % (20 + ii * 6)] = {"dir": "north", "style": "stone_staircase"}
		kernel.tile_map.ramps["%d,34" % (21 + ii * 6)] = {"dir": "north", "style": "stone_staircase"}

	var furn_ids := ["furn_plush_sofa", "furn_dining_table", "furn_wooden_chair", "furn_bookshelf", "furn_wardrobe", "furn_desk_lamp", "furn_diy_workbench", "furn_picnic_basket", "furn_tea_set", "furn_potted_plant", "furn_record_player", "furn_ceramic_vase"]
	for blk_i in range(18):
		var bx := 2 + (blk_i % 9)
		var bz := 2 + (blk_i / 9)
		for k in range(10):
			var fx := bx * 8 + 1 + (k % 5)
			var fz := bz * 8 + 1 + (k / 5) * 2
			var fid: String = furn_ids[k % furn_ids.size()]
			if kernel.tile_map.get_any_placement_at(fx, fz).is_empty():
				kernel.tile_map.add_placement({"id": "m6_f_%d_%d" % [blk_i, k], "kind": "furniture", "item_id": fid, "cx": fx, "cz": fz, "w": 1, "h": 1, "blocking": true})
	var placed_fl := 0
	var placed_tr := 0
	for cz in range(16, 78):
		if placed_fl >= 235 and placed_tr >= 25:
			break
		for cx in range(14, 96):
			if placed_fl >= 235 and placed_tr >= 25:
				break
			if kernel.tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and kernel.tile_map.get_any_placement_at(cx, cz).is_empty():
				if placed_fl < 235:
					var red_cg := kernel.flora_genetics.get_seed_genes_u8("cosmos", "red", kernel.db)
					kernel.tile_map.add_placement({"id": "m6_fl_%d" % placed_fl, "kind": "flower", "item_id": "flower_cosmos_red", "cx": cx, "cz": cz, "w": 1, "h": 1, "blocking": false, "meta": {"species": "cosmos", "color": "red", "genes": red_cg, "stage": 3, "waterers": [], "visitor_water_count": 0}})
					placed_fl += 1
				elif placed_tr < 25 and (cx % 2 == 0) and (cz % 2 == 0):
					kernel.tile_map.add_placement({"id": "m6_tr_%d" % placed_tr, "kind": "hardwood_tree", "cx": cx, "cz": cz, "w": 1, "h": 1, "blocking": true, "player_planted": true})
					placed_tr += 1
	var to_rem: Array[String] = []
	for pid_k in kernel.tile_map.placements.keys():
		var pd := kernel.tile_map.placements[pid_k] as Dictionary
		if String(pd.get("kind", "")) == "weed" or IsleIslandEvalScript.is_clutter_placement(pd):
			to_rem.append(String(pid_k))
	for rpid in to_rem:
		kernel.tile_map.remove_placement(rpid)

	var ev5 := kernel.evaluate_island_op(true)
	_assert(bool(ev5.get("ok", false)), "evaluate_island_op succeeds")
	_assert(int(ev5.get("stars", 0)) == 5, "Richly developed island reaches 5★ (got %d★, dev=%d, scn=%d)" % [int(ev5.get("stars", 0)), int(ev5.get("dev_pts", 0)), int(ev5.get("scenery_pts", 0))])
	_assert(kernel.concert.unlocked and kernel.concert.debut_pending, "Reaching >= 3★ automatically unlocks concert with debut_pending")

	# 6. Clutter tests: natural branches exempt; player-dropped branches & DROPPED FENCES (P2-01) count strictly as clutter!
	for ni in range(18):
		kernel.tile_map.add_placement({"id": "m6_nat_br_%d" % ni, "kind": "ground_item", "item_id": "tree_branch", "cx": 10 + ni, "cz": 14, "w": 1, "h": 1, "blocking": false, "player_dropped": false})
	var ev_nat := kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)
	_assert(int(ev_nat["stars"]) == 5 and int(ev_nat["clutter_count"]) == 0, "Natural fallen tree branches are exempt from clutter penalty")
	for ni in range(18):
		kernel.tile_map.remove_placement("m6_nat_br_%d" % ni)

	# 16 player-dropped tree branches -> clutter penalty!
	for pb in range(16):
		kernel.tile_map.add_placement({"id": "m6_pbr_%d" % pb, "kind": "ground_item", "item_id": "tree_branch", "cx": 10 + pb, "cz": 14, "w": 1, "h": 1, "blocking": false, "player_dropped": true})
	var ev_pbr := kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)
	_assert(int(ev_pbr["stars"]) == 4 and bool(ev_pbr["penalty_clutter"]) and int(ev_pbr["clutter_count"]) == 16, "16 player-dropped tree branches trigger clutter penalty -> 4★")
	for pb in range(16):
		kernel.tile_map.remove_placement("m6_pbr_%d" % pb)

	# P2-01: 16 dropped FENCES on the ground MUST count as clutter (0 dev/scenery pts, caps 5★ -> 4★)!
	var dev_base_pts := int(ev_nat["dev_pts"])
	for df in range(16):
		kernel.tile_map.add_placement({"id": "m6_dfence_%d" % df, "kind": "ground_item", "item_id": "fence_simple_wood", "cx": 10 + df, "cz": 14, "w": 1, "h": 1, "blocking": false, "player_dropped": true})
	var ev_df := kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)
	_assert(int(ev_df["stars"]) == 4 and bool(ev_df["penalty_clutter"]) and int(ev_df["clutter_count"]) == 16 and int(ev_df["dev_pts"]) == dev_base_pts, "P2-01: 16 dropped fences strictly count as clutter and add 0 dev pts")
	# First Golden Can claim while dropped to 4★ MUST BE REJECTED!
	var gc_drop := kernel.claim_golden_can_diy_op()
	_assert(not bool(gc_drop.get("ok", false)) and String(gc_drop.get("reason", "")) == "need_five_stars", "First Golden Can claim strictly rejected when stars drop 5★ -> 4★")
	for df in range(16):
		kernel.tile_map.remove_placement("m6_dfence_%d" % df)

	# 7. Exact Congestion Boundary: 44/64 PASS vs 45/64 PENALTY in clean block (1, 1) -> x in [8..15], z in [8..15]
	var prev_in_b11: Array[String] = []
	for pk_b in kernel.tile_map.placements.keys():
		var pb_d := kernel.tile_map.placements[pk_b] as Dictionary
		if int(pb_d.get("cx", 0)) >= 8 and int(pb_d.get("cx", 0)) < 16 and int(pb_d.get("cz", 0)) >= 8 and int(pb_d.get("cz", 0)) < 16:
			prev_in_b11.append(String(pk_b))
	for rpb in prev_in_b11:
		kernel.tile_map.remove_placement(rpb)
	var cong_ids: Array[String] = []
	for idx_c in range(44):
		var cx_c := 8 + (idx_c % 8)
		var cz_c := 8 + (idx_c / 8)
		var cid_c := "m6_cong_%d" % idx_c
		kernel.tile_map.add_placement({"id": cid_c, "kind": "furniture", "item_id": "furn_desk_lamp", "cx": cx_c, "cz": cz_c, "w": 1, "h": 1, "blocking": true})
		cong_ids.append(cid_c)
	var ev_c44 := kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)
	_assert(not bool(ev_c44["penalty_congestion"]) and int(ev_c44["stars"]) == 5, "Congestion boundary: 44/64 blocking tiles in 8x8 block does NOT penalize")
	kernel.tile_map.add_placement({"id": "m6_cong_44", "kind": "furniture", "item_id": "furn_desk_lamp", "cx": 12, "cz": 13, "w": 1, "h": 1, "blocking": true})
	cong_ids.append("m6_cong_44")
	var ev_c45 := kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)
	_assert(bool(ev_c45["penalty_congestion"]) and int(ev_c45["stars"]) == 4, "Congestion boundary: 45/64 blocking tiles triggers penalty_congestion -> 4★")
	for cid_rm in cong_ids:
		kernel.tile_map.remove_placement(cid_rm)

	# 8. Exact Tree Boundary (220 PASS vs 221 PENALTY) & Exact Weed Boundary (100/+30, 101/+29, 130/0)!
	var existing_trees := int(kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction).get("adult_tree_count", 0))
	var need_to_220 := maxi(0, 220 - existing_trees)
	var extra_trees: Array[String] = []
	var ti_placed := 0
	for tz in range(8, 88, 2):
		if ti_placed >= need_to_220 + 1:
			break
		for tx in range(8, 104, 2):
			if ti_placed >= need_to_220 + 1:
				break
			if kernel.tile_map.get_any_placement_at(tx, tz).is_empty():
				var tid_x := "m6_xt_%d" % ti_placed
				kernel.tile_map.add_placement({"id": tid_x, "kind": "hardwood_tree", "cx": tx, "cz": tz, "w": 1, "h": 1, "blocking": true})
				extra_trees.append(tid_x)
				ti_placed += 1
				if ti_placed == need_to_220:
					var ev_t220 := kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)
					_assert(int(ev_t220["adult_tree_count"]) == 220 and not bool(ev_t220["penalty_overgrown_trees"]), "Tree boundary: 220 adult trees has NO penalty")
	var ev_t221 := kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)
	_assert(int(ev_t221["adult_tree_count"]) == 221 and bool(ev_t221["penalty_overgrown_trees"]) and int(ev_t221["stars"]) == 4, "Tree boundary: 221 adult trees triggers penalty_overgrown_trees -> 4★")
	for trm in extra_trees:
		kernel.tile_map.remove_placement(trm)

	# Weed boundary: 100 (+30), 101 (+29), 130 (0)
	var base_scn := int(kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)["scenery_pts"])
	var extra_weeds: Array[String] = []
	var pre_weeds := int(kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)["weed_count"])
	for wz in range(12, 86):
		if pre_weeds + extra_weeds.size() >= 130:
			break
		for wx in range(12, 96):
			if pre_weeds + extra_weeds.size() >= 130:
				break
			if not kernel.tile_map.get_any_placement_at(wx, wz).is_empty():
				continue
			var wid_x := "m6_xw_%d" % extra_weeds.size()
			if kernel.tile_map.add_placement({"id": wid_x, "kind": "weed", "item_id": "weed_clump", "cx": wx, "cz": wz, "w": 1, "h": 1, "blocking": false}):
				extra_weeds.append(wid_x)
				var total_w := pre_weeds + extra_weeds.size()
				if total_w == 100:
					var s100 := int(kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)["scenery_pts"])
					_assert(s100 == base_scn, "Weed boundary: 100 weeds retains full +30 weed scenery bonus")
				elif total_w == 101:
					var s101 := int(kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)["scenery_pts"])
					_assert(s101 == base_scn - 1, "Weed boundary: 101 weeds drops scenery by exactly 1 pt (+29)")
	var s130 := int(kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)["scenery_pts"])
	_assert(s130 == base_scn - 30, "Weed boundary: 130 weeds reduces weed scenery bonus to 0 (base - 30)")
	for wrm in extra_weeds:
		kernel.tile_map.remove_placement(wrm)

	kernel.evaluate_island_op(true)
	_assert(kernel.island_eval.cached_stars == 5, "Restoring clean island restores 5★")

	# 9. 5-Star Golden Watering Can DIY claim (now 5★ -> succeeds & second claim idempotent!)
	var gc1 := kernel.claim_golden_can_diy_op()
	_assert(bool(gc1.get("ok", false)) and kernel.diy.is_learned("diy_golden_watering_can"), "5★ grants diy_golden_watering_can recipe")
	_assert(kernel.island_eval.golden_can_diy_granted, "golden_can_diy_granted flag persisted")
	var gc2 := kernel.claim_golden_can_diy_op()
	_assert(bool(gc2.get("ok", false)) and bool(gc2.get("already_granted", false)), "Second claim is cleanly idempotent (already_granted=true)")

	# 10. Weekly cliff-edge Lily-of-the-Valley: 4-neighbor drop, 7-day gate, 15-lily cap, shovel uproot & indoor decor (P2-02)!
	var cur_dk := kernel.clock.get_current_day_key()
	var l_rb := kernel.island_eval.try_spawn_weekly_lily(kernel.tile_map, kernel.session.world_seed, cur_dk - 1, cur_dk)
	_assert(not bool(l_rb.get("spawned", false)), "Clock rollback strictly blocks Lily-of-the-Valley spawn")

	var l1 := kernel.island_eval.try_spawn_weekly_lily(kernel.tile_map, kernel.session.world_seed, cur_dk, cur_dk)
	_assert(bool(l1.get("spawned", false)), "5★ forward day spawns cliff-edge Lily-of-the-Valley")
	var l_cell: Vector2i = l1.get("cell", Vector2i(-1, -1)) as Vector2i
	var lh := kernel.tile_map.get_height(l_cell.x, l_cell.y)
	var has_cliff_drop := false
	for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nc: Vector2i = l_cell + (d4 as Vector2i)
		if kernel.tile_map.in_bounds(nc.x, nc.y) and kernel.tile_map.get_height(nc.x, nc.y) < lh:
			has_cliff_drop = true
			break
	_assert(l_cell.x >= 0 and lh >= 2 and has_cliff_drop, "Lily spawns strictly on elevation >= 2 with real 4-neighbor height drop")
	var l_early := kernel.island_eval.try_spawn_weekly_lily(kernel.tile_map, kernel.session.world_seed, cur_dk + 3, cur_dk + 3)
	_assert(not bool(l_early.get("spawned", false)), "Second Lily blocked within 7-day cooldown")

	# Spawn up to 15 lilies across 14 more weeks -> 15th succeeds, 16th strictly hits cap_reached!
	var spawned_ok := 1
	for wk_l in range(1, 15):
		var lw := kernel.island_eval.try_spawn_weekly_lily(kernel.tile_map, kernel.session.world_seed, cur_dk + wk_l * 7, cur_dk + wk_l * 7)
		if bool(lw.get("spawned", false)):
			spawned_ok += 1
	_assert(spawned_ok == 15 and IsleIslandEvalScript.count_lilies_on_island(kernel.tile_map) == 15, "Spawns up to exact 15-lily island cap (got %d)" % spawned_ok)
	var l16 := kernel.island_eval.try_spawn_weekly_lily(kernel.tile_map, kernel.session.world_seed, cur_dk + 16 * 7, cur_dk + 16 * 7)
	_assert(not bool(l16.get("spawned", false)) and String(l16.get("reason", "")) == "cap_reached", "16th Lily strictly blocked by 15-lily cap")

	# P2-02: Equip shovel -> Uproot Lily-of-the-Valley with Shovel -> enters pockets -> passes DecorUI filter -> places indoors via real apply_interior_op!
	kernel.pockets.slots.fill({})
	kernel.pockets.add_item("tool_shovel", 1)
	kernel.pockets.equipped_slot = 0
	var sh_lily := kernel.rocks_dig.shovel_interact(l_cell, kernel.tile_map, kernel.pockets, kernel.stamina, kernel.wallet, kernel.db, kernel.nook_miles)
	_assert(bool(sh_lily.get("ok", false)) and String(sh_lily.get("action", "")) == "dug_flower" and kernel.pockets.count_item("flower_lily_of_valley") == 1, "P2-02: Shovel uproots Lily-of-the-Valley cleanly into pockets")
	var dec_ui := IsleInteriorDecorUiScript.new()
	dec_ui.db = kernel.db
	_assert(dec_ui._matches_shelf_filter("flower_lily_of_valley"), "P2-02: IsleInteriorDecorUI shelf filter accepts flower_lily_of_valley")
	dec_ui.free()
	kernel.home.pending_upgrade_stage = 1
	kernel.home.complete_pending_upgrade(kernel.tile_map)
	var lily_slot := -1
	for pi in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(pi).get("id", "")) == "flower_lily_of_valley":
			lily_slot = pi
			break
	var pl_lily := kernel.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": lily_slot, "x2": 0, "z2": 0, "rot": 0}, kernel.pockets, kernel.db)
	_assert(bool(pl_lily.get("ok", false)), "P2-02: Uprooted Lily-of-the-Valley places indoors via real home.apply_interior_op")
	# P2-02: Verify digging BOTH a seeded flower (`seed_id`) AND a native island flower (`def_id`) works cleanly & action label NEVER mislabels as Lily!
	var c_seed_fl := Vector2i(26, 26)
	var c_nat_fl := Vector2i(27, 26)
	kernel.tile_map.remove_placement(String(kernel.tile_map.get_any_placement_at(c_seed_fl.x, c_seed_fl.y).get("id", "")))
	kernel.tile_map.remove_placement(String(kernel.tile_map.get_any_placement_at(c_nat_fl.x, c_nat_fl.y).get("id", "")))
	var yel_tg := kernel.flora_genetics.get_seed_genes_u8("tulip", "yellow", kernel.db)
	var yel_rg := kernel.flora_genetics.get_seed_genes_u8("rose", "yellow", kernel.db)
	kernel.tile_map.add_placement({"id": "m6_seed_fl", "kind": "flower", "seed_id": "seed_tulip_yellow", "cx": c_seed_fl.x, "cz": c_seed_fl.y, "w": 1, "h": 1, "blocking": false, "meta": {"species": "tulip", "color": "yellow", "genes": yel_tg, "stage": 3}})
	kernel.tile_map.add_placement({"id": "m6_nat_fl", "kind": "flower", "def_id": "flower_rose_yellow", "cx": c_nat_fl.x, "cz": c_nat_fl.y, "w": 1, "h": 1, "blocking": false, "meta": {"species": "rose", "color": "yellow", "genes": yel_rg, "stage": 3}})
	var sh_seed := kernel.rocks_dig.shovel_interact(c_seed_fl, kernel.tile_map, kernel.pockets, kernel.stamina, kernel.wallet, kernel.db, kernel.nook_miles)
	var sh_nat := kernel.rocks_dig.shovel_interact(c_nat_fl, kernel.tile_map, kernel.pockets, kernel.stamina, kernel.wallet, kernel.db, kernel.nook_miles)
	_assert(bool(sh_seed.get("ok", false)) and String(sh_seed.get("item_id", "")) == "seed_tulip_yellow", "P2-02: Shovel cleanly digs seeded flower using seed_id")
	_assert(bool(sh_nat.get("ok", false)) and String(sh_nat.get("item_id", "")) == "flower_rose_yellow", "P2-02: Shovel cleanly digs native island flower using def_id -> flower_rose_yellow")
	var resolved_ord := kernel.rocks_dig.resolve_flower_dig_item_id({"kind": "flower", "def_id": "flower_cosmos_white", "meta": {"species": "cosmos"}}, kernel.db)
	_assert(resolved_ord == "flower_cosmos_white" and not ("铃兰" in kernel.db.get_item_name(resolved_ord)), "P2-02: Ordinary flower never mislabeled as Lily-of-the-Valley")
	# P2-02: Verify ALL 8 native flower species from IsleIslandGen map 1-to-1 to their fixed canonical M7 flower/seed IDs!
	var all_8_expected := {
		"rose": "flower_rose_yellow",
		"tulip": "flower_tulip_yellow",
		"cosmos": "flower_cosmos_yellow",
		"lily": "flower_lily_yellow",
		"hyacinth": "flower_hyacinth_yellow",
		"pansy": "flower_pansy_yellow",
		"mum": "flower_mum_yellow",
		"windflower": "seed_windflower_red",
	}
	for sp_k in all_8_expected.keys():
		var cand_fl := "flower_%s_yellow" % sp_k
		var sp_exp := String(all_8_expected[sp_k])
		var sp_res := kernel.rocks_dig.resolve_flower_dig_item_id({"kind": "flower", "def_id": cand_fl, "meta": {"species": sp_k, "color": "yellow", "stage": 3}}, kernel.db)
		_assert(sp_res == sp_exp and kernel.db.has_item(sp_res), "P2-02: Native flower species '%s' resolves strictly to '%s' (got '%s')" % [sp_k, sp_exp, sp_res])

	# 11. P1-03: Transactional Flower Trample (revision increments, read_only blocked, failed commit rolls back!)
	# Find a remaining spawned lily to verify trample immunity
	var rem_lily_c := Vector2i(-1, -1)
	for pk_l in kernel.tile_map.placements.keys():
		var pld := kernel.tile_map.placements[pk_l] as Dictionary
		if String(pld.get("kind", "")) == "flower" and String(pld.get("item_id", "")) == "flower_lily_of_valley":
			rem_lily_c = Vector2i(int(pld.get("cx", -1)), int(pld.get("cz", -1)))
			break
	_assert(rem_lily_c.x >= 0 and not IsleIslandEvalScript.can_trample_flower_at(kernel.tile_map, rem_lily_c.x, rem_lily_c.y), "Lily-of-the-Valley strictly immune to sprinting trample")

	var ord_fl := kernel.tile_map.placements.get("m6_fl_0", {}) as Dictionary
	var ord_c := Vector2i(int(ord_fl.get("cx", 20)), int(ord_fl.get("cz", 20)))
	var ord_fl2 := kernel.tile_map.placements.get("m6_fl_1", {}) as Dictionary
	var ord_c2 := Vector2i(int(ord_fl2.get("cx", 21)), int(ord_fl2.get("cz", 20)))
	# Read-only session MUST NOT trample!
	kernel.session.read_only = true
	var rev_ro: int = int(kernel.session.world_revision)
	kernel._last_sprint_cell = Vector2i(-99, -99)
	var ro_commit := kernel.session.commit_op("player", "trample_flower", func() -> Dictionary:
		return IsleIslandEvalScript.try_trample_flower_at(kernel.tile_map, ord_c.x, ord_c.y, true)
	)
	_assert(not bool(ro_commit.get("ok", false)) and int(kernel.session.world_revision) == rev_ro and int((kernel.tile_map.placements["m6_fl_0"]["meta"] as Dictionary).get("stage", 3)) == 3, "P1-03: Read-only session blocks flower trample")
	kernel.session.read_only = false

	# Real disk save failure (`_test_fail_before_rename = true`) during flower trample MUST roll back flower to stage 3!
	kernel.save_store._test_fail_before_rename = true
	var disk_fail_tr := kernel.session.commit_op("player", "trample_flower_disk_fail", func() -> Dictionary:
		var tr_df := IsleIslandEvalScript.try_trample_flower_at(kernel.tile_map, ord_c.x, ord_c.y, true)
		tr_df["ok"] = bool(tr_df.get("trampled", false))
		return tr_df
	)
	kernel.save_store._test_fail_before_rename = false
	_assert(not bool(disk_fail_tr.get("ok", false)) and int((kernel.tile_map.placements["m6_fl_0"]["meta"] as Dictionary).get("stage", 0)) == 3, "P1-03: Real disk save failure cleanly rolls back trampled flower to stage 3")

	# Normal transactional trample increments world_revision & regresses 3 -> 2!
	var rev_before: int = int(kernel.session.world_revision)
	var ok_tr := kernel.session.commit_op("player", "trample_flower", func() -> Dictionary:
		var tr := IsleIslandEvalScript.try_trample_flower_at(kernel.tile_map, ord_c2.x, ord_c2.y, true)
		tr["ok"] = bool(tr.get("trampled", false))
		return tr
	)
	_assert(bool(ok_tr.get("ok", false)) and int(kernel.session.world_revision) == rev_before + 1 and int((kernel.tile_map.placements["m6_fl_1"]["meta"] as Dictionary).get("stage", 0)) == 2, "P1-03: Successful trample commits atomically and increments session.world_revision")

	# 12. P1-06: Corrupt state validation (int OOB, float 5.9, reverse designer-without-debut) & non-empty reward roundtrip!
	var bad_ie := IsleIslandEvalScript.new()
	bad_ie.from_dict({"bootstrapped": true, "cached_stars": 99})
	_assert(not bad_ie.validate_state().is_empty(), "P1-06: Corrupt cached_stars=99 rejected by validate_state()")
	var bad_ie_f := IsleIslandEvalScript.new()
	bad_ie_f.from_dict({"bootstrapped": true, "cached_stars": 5.9})
	_assert(not bad_ie_f.validate_state().is_empty(), "P1-06: Non-integer float cached_stars=5.9 rejected by validate_state()")
	var bad_ie_eps := IsleIslandEvalScript.new()
	bad_ie_eps.from_dict({"bootstrapped": true, "cached_stars": 5.000001})
	_assert(not bad_ie_eps.validate_state().is_empty(), "P1-06: Near-integer float cached_stars=5.000001 strictly rejected by validate_state()")
	# Temporarily break golden_can_diy_granted vs diy.learned_recipes consistency
	kernel.diy.learned_recipes.erase("diy_golden_watering_can")
	_assert(kernel._validate_cross_module_consistency() == "corrupt_golden_can_diy_missing", "P1-06: Cross-module validator rejects golden_can_diy_granted without learned recipe")
	kernel.diy.learned_recipes.append("diy_golden_watering_can")
	# Roundtrip non-empty M6 rewards cleanly on disk
	var exp_nonempty := kernel.session.export_world_dict()
	var cs_a := IsleSaveScript.canonical_checksum(exp_nonempty)
	kernel.session.import_world_dict(exp_nonempty)
	var cs_b := IsleSaveScript.canonical_checksum(kernel.session.export_world_dict())
	_assert(cs_a == cs_b and kernel.island_eval.golden_can_diy_granted and kernel.diy.is_learned("diy_golden_watering_can"), "Non-empty M6 rewards roundtrip with identical canonical_checksum")

	# 13. P2-05 & Dual-Res (1320x828 & 540x360) Zero-Overflow UI Check for Town Hall 5th Tab ("rating")
	var thm := IsleTownHallModalScript.new()
	root.add_child(thm)
	thm.setup(kernel.db, kernel.town_hall, kernel.construction, kernel.wallet, kernel.villagers, kernel.thumb_baker)
	thm.setup_m6(kernel.island_eval, kernel.concert, kernel.diy)
	thm.tile_map = kernel.tile_map
	thm.set_anchors_preset(Control.PRESET_TOP_LEFT)
	# Verify compute_report does NOT mutate cached_stars / last_report & CTA click matches live stars (P2-05)!
	kernel.island_eval.cached_stars = 1
	kernel.island_eval.last_report = {}
	var pure_rep := kernel.island_eval.compute_report(kernel.tile_map, kernel.db, kernel.villagers, kernel.town_hall, kernel.construction)
	_assert(int(pure_rep["stars"]) == 5 and kernel.island_eval.cached_stars == 1 and kernel.island_eval.last_report.is_empty(), "P2-05: compute_report() is strictly pure read-only (zero mutation of cached_stars/last_report)")
	kernel.island_eval.golden_can_diy_granted = false
	var cta_state := {"claimed": false, "refreshed": false}
	thm.claim_golden_can_requested.connect(func() -> void: cta_state["claimed"] = true)
	thm.refresh_rating_requested.connect(func() -> void: cta_state["refreshed"] = true)
	thm.active_tab = "rating"
	_assert(thm._is_golden_can_claimable_live(), "P2-05: Live claimable check returns true even when cached_stars is stale (1) on 5★ island")
	thm._trigger_primary_cta()
	_assert(bool(cta_state["claimed"]) and not bool(cta_state["refreshed"]), "P2-05: Clicking rating CTA emits claim_golden_can_requested matching live button label")
	kernel.island_eval.golden_can_diy_granted = true
	for sz in [Vector2(1320.0, 828.0), Vector2(540.0, 360.0)]:
		thm.size = sz
		thm.open_modal("rating")
		var pr := thm.get_panel_rect()
		_assert(pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= sz.x and pr.end.y <= sz.y, "TownHall rating panel fits inside %dx%d" % [int(sz.x), int(sz.y)])
		_assert(thm._tab_rects.size() == 5, "TownHall renders all 5 tabs")
		var last_tab: Rect2 = thm._tab_rects[4]
		_assert(last_tab.end.x <= pr.end.x - 8.0, "TownHall 5th tab fits cleanly inside panel at %dx%d" % [int(sz.x), int(sz.y)])
		_assert(thm._cta_rect.end.x <= pr.end.x and thm._cta_rect.end.y <= pr.end.y, "TownHall rating CTA inside panel at %dx%d" % [int(sz.x), int(sz.y)])
	thm.queue_free()

	_finish(kernel)


func _finish(kernel: Node) -> void:
	if kernel != null and is_instance_valid(kernel):
		kernel.queue_free()
	print("M6_RATING_CHECK_RESULT pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
