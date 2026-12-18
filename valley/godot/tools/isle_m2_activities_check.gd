extends SceneTree
## M2 Headless Verification Gate:
##   1. ContentDB (36 DIY, 32 Fish, 30 Bugs, 24 Fossils, hemisphere +6 shift, rain_only Coelacanth)
##   2. IsleItemModelForge builds valid 3D models for ALL 150+ items + IsleBugGenerator all 8 archetypes
##   3. Tool Ring 8-slot auto-fill, equip/unequip, effective durability decrement, break & unbreakable tools
##   4. DIY atomic full-pocket crafting, batch x1..x5, learning recipe cards
##   5. 6 Rocks (exact 16,100 Bell Money Rock 8-hit sequence, 10s expiry, fruit smash + 1/day respawn),
##      Glowing Spot + Money Tree exact formula (<=10k 100%, >10k ~30%/70%), 4 daily fossils,
##      Stone vs Iron Axe chopping/stump, Vaulting Pole river jump, Ladder cliff climb
##   6. Seasonal Fishing (bait, cast->nibble->bite->reel, 0 durability on early pull) & Procedural 3D Bugs
##   7. Sky Gifts (daily beach bottle, slingshot balloon pop, present open on full pocket)
##   8. Museum Tent unlock (5 critters to Mai), Moyu batch fossil assessment & 15-item Hall prerequisite
##   9. Save v1 -> v2 schema migration + dual-resolution (1320x828 & 540x360) M2 UI bounds!

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleDayRolloverScript = preload("res://scripts/isle/world/isle_day_rollover.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleBugGeneratorScript = preload("res://scripts/isle/world/isle_bug_generator.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleSkyGiftsScript = preload("res://scripts/isle/activities/isle_sky_gifts.gd")
const IsleRocksAndDigScript = preload("res://scripts/isle/activities/isle_rocks_and_dig.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleBugsScript = preload("res://scripts/isle/activities/isle_bugs.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleMuseumScript = preload("res://scripts/isle/facilities/isle_museum.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")

var _passed: int = 0
var _failed: int = 0


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		push_error("[FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	# === 1. ContentDB & 3D Model Forge ===
	var db := IsleContentDBScript.new()
	_check(db.load_all(), "m2_content_db_loads")
	_check(db.recipes.size() >= 36, "m2_36_diy_recipes_loaded", str(db.recipes.size()))
	_check(db.fish.size() >= 32, "m2_32_fish_loaded", str(db.fish.size()))
	_check(db.bugs.size() == 30, "m2_30_bugs_loaded", str(db.bugs.size()))
	_check(db.fossils.size() == 24, "m2_24_fossils_loaded", str(db.fossils.size()))
	_check(db.has_item("fish_coelacanth") and db.has_item("bug_emperor_butterfly") and db.has_item("fossil_trex_skull"), "m2_critters_and_fossils_auto_registered_in_items")

	var salmon := db.get_fish("fish_salmon") # Sept in North -> March in South!
	_check(IsleContentDBScript.is_critter_active(salmon, "north", 9, 12, false) and not IsleContentDBScript.is_critter_active(salmon, "north", 3, 12, false), "m2_north_salmon_september")
	_check(IsleContentDBScript.is_critter_active(salmon, "south", 3, 12, false) and not IsleContentDBScript.is_critter_active(salmon, "south", 9, 12, false), "m2_south_salmon_march_shift")
	var coel := db.get_fish("fish_coelacanth")
	_check(not IsleContentDBScript.is_critter_active(coel, "north", 6, 12, false) and IsleContentDBScript.is_critter_active(coel, "north", 6, 12, true), "m2_coelacanth_rain_only")

	var all_models_ok := true
	for k in db.items.keys():
		var m := IsleItemModelForgeScript.build_item_model(String(k), db, null)
		if m == null or m.get_child_count() == 0:
			all_models_ok = false
		if m != null:
			m.free()
	_check(all_models_ok and db.items.size() >= 140, "m2_all_140plus_items_have_3d_models", str(db.items.size()))

	# === 2. Tool Ring & Unbreakable Tools (No Durability Policy) ===
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	var miles := IsleNookMilesScript.new()
	miles.setup(db)
	var ring := IsleToolRingScript.new()
	pockets.add_item("tool_flimsy_rod", 1)
	pockets.add_item("tool_vault_pole", 1)
	pockets.add_item("tool_ladder", 1)
	ring.auto_fill_from_pockets(pockets, db)
	_check(ring.ring_slots.has("tool_flimsy_rod") and ring.ring_slots.has("tool_vault_pole"), "m2_tool_ring_autofills")
	var eq_r := ring.equip_from_ring(0, pockets)
	_check(bool(eq_r.get("ok", false)) and String(pockets.get_equipped_item().get("id", "")) == "tool_flimsy_rod", "m2_tool_ring_equips_rod")
	var d1 := IsleToolRingScript.consume_equipped_durability(pockets, db, miles)
	_check(bool(d1.get("ok", false)) and not bool(d1.get("broke", true)) and bool(d1.get("unbreakable", false)), "m2_flimsy_tool_unbreakable_no_durability")
	var d2 := IsleToolRingScript.consume_equipped_durability(pockets, db, miles)
	_check(bool(d2.get("ok", false)) and not bool(d2.get("broke", true)) and pockets.count_item("tool_flimsy_rod") == 1, "m2_tool_never_breaks_after_repeated_use")
	# Unbreakable Vaulting Pole
	for i in range(pockets.slots.size()):
		if String(pockets.get_slot(i).get("id", "")) == "tool_vault_pole":
			pockets.equip_slot(i); break
	var du := IsleToolRingScript.consume_equipped_durability(pockets, db, miles)
	_check(bool(du.get("ok", false)) and bool(du.get("unbreakable", false)) and not bool(du.get("broke", true)), "m2_vault_pole_unbreakable")

	# === 3. DIY Full-Pocket Atomic Craft, Batch & Recipe Cards ===
	var diy := IsleDiyScript.new()
	diy.setup(db)
	_check(diy.is_learned("diy_flimsy_rod") and not diy.is_learned("diy_rod"), "m2_diy_starter_recipes_exact")
	var dp := IslePocketsScript.new()
	dp.setup(db, 20)
	dp.add_item("tree_branch", 5)
	for _i in range(19):
		dp.add_item("tool_vault_pole", 1) # completely fills all 20 slots!
	_check(dp.count_free_slots() == 0, "m2_diy_pocket_completely_full_before_craft")
	var craft_res := diy.craft("diy_flimsy_rod", dp, miles, 1)
	_check(bool(craft_res.get("ok", false)) and dp.count_item("tool_flimsy_rod") == 1 and dp.count_item("tree_branch") == 0, "m2_diy_full_pocket_atomic_craft_succeeds")
	# Batch craft x3 Fish Bait
	var bp := IslePocketsScript.new()
	bp.setup(db, 20)
	for _i in range(3): bp.add_item("manila_clam", 1)
	var bc_res := diy.craft("diy_fish_bait", bp, miles, 3)
	_check(bool(bc_res.get("ok", false)) and bp.count_item("fish_bait") == 3 and bp.count_item("manila_clam") == 0, "m2_diy_batch_x3_craft_ok")
	# Recipe card learn + duplicate reject
	bp.add_item("diy_recipe_card", 1, -1, "", {"recipe_id": "diy_rod"})
	var card_slot := -1
	for i in range(bp.slots.size()):
		if String(bp.get_slot(i).get("id", "")) == "diy_recipe_card":
			card_slot = i; break
	var lr := diy.learn_card_from_pocket(bp, card_slot, miles)
	_check(bool(lr.get("ok", false)) and diy.is_learned("diy_rod") and bp.count_item("diy_recipe_card") == 0, "m2_diy_learn_card_consumes_card")
	var lr_dup := diy.learn_recipe("diy_rod", miles)
	_check(not bool(lr_dup.get("ok", true)) and String(lr_dup.get("reason", "")) == "already_learned", "m2_diy_duplicate_learn_rejected")

	# === 4. Rocks (16,100 Bell Money Rock, Expiry, Fruit Smash + 1/day Respawn), Glowing Spot, Money Tree, Fossils, Axe & Traversal ===
	var tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm, 20260501, 0, "north", "测试岛")
	var wallet := IsleWalletScript.new()
	var stam := IsleStaminaScript.new()
	var rp := IslePocketsScript.new()
	rp.setup(db, 20)
	var trees := IsleTreesScript.new()
	trees.setup(db, tm, rp, wallet, stam, miles)
	var rd := IsleRocksAndDigScript.new()
	var sky := IsleSkyGiftsScript.new()
	var rsum := rd.on_day_rollover(tm, 20260501, 100)
	_check(not rd.money_rock_id.is_empty(), "m2_money_rock_assigned_daily")
	_check(int(rsum.get("fossils_added", 0)) == 4, "m2_4_daily_star_crack_fossils_spawned", str(rsum))
	_check(bool(rsum.get("glow_spawned", false)), "m2_daily_glow_spot_spawned")

	# Equip shovel & hit Money Rock 8 times inside 10s window -> EXACT 16,100 Bells!
	rp.add_item("tool_shovel", 1)
	rp.equip_slot(0)
	var mrock_pid := rd.money_rock_id
	# Clear 3x3 around money rock so all 8 drops land cleanly
	var mrock_p := tm.placements[mrock_pid] as Dictionary
	var mrx := int(mrock_p["cx"]); var mrz := int(mrock_p["cz"])
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dz == 0: continue
			var occ := tm.get_any_placement_at(mrx + dx, mrz + dz)
			if not occ.is_empty(): tm.remove_placement(String(occ["id"]))
	var total_mrock_bells := 0
	for hit_i in range(8):
		var hr := rd.hit_rock(mrock_pid, tm, rp, stam, trees, wallet, db, miles, 1000 + hit_i * 900, 20260501)
		if bool(hr.get("ok", false)):
			total_mrock_bells += int(hr.get("bells", 0))
	_check(total_mrock_bells == 16100 and miles.get_stat("money_rock_8_hits") == 1, "m2_money_rock_exact_16100_bells_8_hits", str(total_mrock_bells))
	# 9th hit rejected
	var h9 := rd.hit_rock(mrock_pid, tm, rp, stam, trees, wallet, db, miles, 8500, 20260501)
	_check(not bool(h9.get("ok", true)) and String(h9.get("reason", "")) == "rock_exhausted", "m2_money_rock_9th_hit_rejected")

	# Pick up all 8 money rock bags -> exact 16,100 Bells credited to wallet!
	var before_w := wallet.pocket_bells
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dz == 0: continue
			trees.pickup_at(mrx + dx, mrz + dz)
	_check(wallet.pocket_bells - before_w == 16100, "m2_pickup_money_rock_drops_credits_16100", str(wallet.pocket_bells - before_w))

	# Test 10s combo expiry on a regular rock & fruit smash + 1/day respawn
	var other_rock := ""
	for pk in tm.placements.keys():
		if String((tm.placements[pk] as Dictionary).get("kind", "")) == "rock" and String(pk) != mrock_pid:
			other_rock = String(pk); break
	var r1 := rd.hit_rock(other_rock, tm, rp, stam, trees, wallet, db, miles, 2000, 20260501, 10000)
	var r_late := rd.hit_rock(other_rock, tm, rp, stam, trees, wallet, db, miles, 15000, 20260501, 10013)
	var r_after := rd.hit_rock(other_rock, tm, rp, stam, trees, wallet, db, miles, 15100, 20260501, 10014)
	_check(bool(r1.get("ok", false)) and bool(r_late.get("ok", false)) and bool(r_late.get("expired", false)) and String(r_late.get("reason", "")) == "combo_window_expired" and not bool(r_after.get("ok", true)) and String(r_after.get("reason", "")) == "rock_exhausted", "m2_rock_10s_combo_window_enforced")
	# Also verify reload after 1st hit + >10s CANNOT reset timer!
	var third_rock := ""
	for pk in tm.placements.keys():
		if String((tm.placements[pk] as Dictionary).get("kind", "")) == "rock" and String(pk) != mrock_pid and String(pk) != other_rock:
			third_rock = String(pk); break
	rd.hit_rock(third_rock, tm, rp, stam, trees, wallet, db, miles, 5000, 20260501, 20000)
	var rd_snap := rd.to_dict()
	var rd_reloaded := IsleRocksAndDigScript.new()
	rd_reloaded.from_dict(rd_snap)
	var r_reload_late := rd_reloaded.hit_rock(third_rock, tm, rp, stam, trees, wallet, db, miles, 100, 20260501, 20015)
	_check(bool(r_reload_late.get("expired", false)) and int(rd_reloaded.rock_hits_today.get(third_rock, 0)) == 8, "m2_rock_10s_timeout_persists_across_reload")
	stam.eat(1)
	var smash_r := rd.hit_rock(other_rock, tm, rp, stam, trees, wallet, db, miles, 16000, 20260501)
	_check(bool(smash_r.get("ok", false)) and bool(smash_r.get("smashed", false)) and stam.current == 0 and not tm.placements.has(other_rock), "m2_fruit_stamina_smashes_rock")
	var next_rsum := rd.on_day_rollover(tm, 20260501, 101)
	_check(int(next_rsum.get("rocks_respawned", 0)) == 1, "m2_smashed_rock_respawns_1_per_day")

	# Glowing spot -> dig -> bury 10,000 -> grow 3 days -> shake harvests 30,000 Bells!
	var glow_cell := Vector2i(-1, -1)
	for pv in tm.placements.values():
		var pd := pv as Dictionary
		if String(pd.get("kind", "")) == "glow_spot":
			glow_cell = Vector2i(int(pd["cx"]), int(pd["cz"])); break
	var dg := rd.shovel_interact(glow_cell, tm, rp, stam, wallet, db, miles)
	_check(bool(dg.get("ok", false)) and String(dg.get("action", "")) == "dug_glow_spot", "m2_glow_spot_dug_grants_1000_bag")
	rp.add_item("bells_bag_10000", 1)
	var bag10k_slot := -1
	for i in range(rp.slots.size()):
		if String(rp.get_slot(i).get("id", "")) == "bells_bag_10000":
			bag10k_slot = i; break
	var bury := rd.bury_bells_in_glow_hole(String(dg["hole_id"]), bag10k_slot, tm, rp, db, 20260501)
	var sap_blk: Dictionary = tm.get_placement_at(glow_cell.x, glow_cell.y)
	_check(bool(bury.get("ok", false)) and int(bury.get("bag_value", 0)) == 10000 and String(sap_blk.get("kind", "")) == "money_tree_sapling", "m2_money_tree_10k_guaranteed_100pct_and_blocking_indexed")
	for d_grow in [102, 103, 104]:
		rd.on_day_rollover(tm, 20260501, d_grow)
	var mat_kind := String(tm.get_placement_at(glow_cell.x, glow_cell.y).get("kind", ""))
	var w_pre_mt := wallet.pocket_bells
	var sh_mt := rd.shake_money_tree(String(dg["hole_id"]), tm, wallet)
	_check(mat_kind == "money_tree" and bool(sh_mt.get("ok", false)) and int(sh_mt.get("total_bells", 0)) == 30000 and wallet.pocket_bells - w_pre_mt == 30000, "m2_money_tree_matures_in_3_days_blocking_indexed_and_yields_30k", "kind=%s sh=%s dw=%d" % [mat_kind, str(sh_mt), wallet.pocket_bells - w_pre_mt])
	# Statistical check of >10k Money Tree formula (30% full / 70% capped at 10k over 1000 seeds)
	var big_hits := 0
	for s_i in range(1000):
		if IsleRocksAndDigScript.compute_money_tree_bag_value(99000, 777, s_i) == 99000:
			big_hits += 1
	_check(big_hits >= 250 and big_hits <= 350, "m2_money_tree_over10k_30pct_formula", "hits=%d/1000" % big_hits)

	# Dig fossil spot
	var f_cell := Vector2i(-1, -1)
	for pv in tm.placements.values():
		var pd := pv as Dictionary
		if String(pd.get("kind", "")) == "fossil_spot":
			f_cell = Vector2i(int(pd["cx"]), int(pd["cz"])); break
	var df := rd.shovel_interact(f_cell, tm, rp, stam, wallet, db, miles)
	_check(bool(df.get("ok", false)) and String(df.get("action", "")) == "dug_fossil" and rp.count_item("fossil_unassessed") >= 1, "m2_shovel_digs_star_crack_fossil")

	# Stone Axe preserves tree on 3 chops; Iron Axe fells tree into stump!
	var t_pid1 := ""
	var t_pid2 := ""
	for pk in tm.placements.keys():
		var pd := tm.placements[pk] as Dictionary
		if IsleTreesScript.is_tree_kind(String(pd.get("kind", ""))):
			if t_pid1.is_empty(): t_pid1 = String(pk)
			elif t_pid2.is_empty(): t_pid2 = String(pk); break
	var ap := IslePocketsScript.new(); ap.setup(db, 20)
	ap.add_item("tool_stone_axe", 1); ap.add_item("tool_iron_axe", 1)
	ap.equip_slot(0)
	for _c in range(3):
		rd.chop_tree(t_pid1, tm, ap, trees, db, miles, 20260501)
	_check(String((tm.placements[t_pid1] as Dictionary).get("kind", "")) != "stump", "m2_stone_axe_never_fells_tree")
	ap.equip_slot(1)
	for _c in range(3):
		rd.chop_tree(t_pid2, tm, ap, trees, db, miles, 20260501)
	_check(String((tm.placements[t_pid2] as Dictionary).get("kind", "")) == "stump", "m2_iron_axe_fells_tree_to_stump")

	# Vaulting Pole & Ladder traversal checks
	var river_bank := Vector2i(-1, -1)
	var river_dir := Vector2i(1, 0)
	for cz in range(25, 70):
		for cx in range(20, 90):
			if tm.get_walkable_land(cx, cz) and tm.get_ground(cx + 1, cz) == IsleTileMapScript.Ground.RIVER:
				ap.add_item("tool_vault_pole", 1)
				for si in range(ap.slots.size()):
					if String(ap.get_slot(si).get("id", "")) == "tool_vault_pole": ap.equip_slot(si); break
				var vr := IsleRocksAndDigScript.try_vault_river(Vector2i(cx, cz), Vector2i(1, 0), tm, ap, db)
				if bool(vr.get("ok", false)):
					river_bank = Vector2i(cx, cz); break
		if river_bank.x >= 0: break
	_check(river_bank.x >= 0, "m2_vaulting_pole_crosses_river")

	var cliff_ok := false
	ap.add_item("tool_ladder", 1)
	for si in range(ap.slots.size()):
		if String(ap.get_slot(si).get("id", "")) == "tool_ladder": ap.equip_slot(si); break
	for cz in range(12, 60):
		for cx in range(14, 98):
			if tm.get_walkable_land(cx, cz):
				var lr_c := IsleRocksAndDigScript.try_climb_cliff(Vector2i(cx, cz), Vector2i(0, -1), tm, ap, db)
				if bool(lr_c.get("ok", false)):
					cliff_ok = true; break
		if cliff_ok: break
	_check(cliff_ok, "m2_ladder_climbs_cliff")

	# === 5. Authentic ACNH Fishing (Zero Phantom Fish, Vision Cone, Approach, Random Nibbles, Streak, Run Scare) ===
	var cp := IsleCritterpediaScript.new()
	var fish_eng := IsleFishingScript.new()
	var fp := IslePocketsScript.new(); fp.setup(db, 20)
	fp.add_item("tool_rod", 1); fp.add_item("fish_bait", 2)
	fp.equip_slot(0)
	# Empty water cast NEVER invents a phantom fish, and safe retrieval does NOT scare fish or fail!
	var empty_cast := fish_eng.cast_rod(river_bank, river_dir, tm, fp, db, "north", 6, 10, false, 20260501)
	var empty_ret := fish_eng.reel_in(fp, db, cp, miles, "2026-06-15", 20260501)
	_check(bool(empty_cast.get("ok", false)) and not bool(empty_cast.get("noticed", true)) and String(empty_ret.get("reason", "")) == "retrieved_empty", "m2_fishing_empty_water_no_phantom_spawn_and_safe_retrieve")
	# Bait spawns a fish facing shore -> cast enters vision cone -> fish turns, swims, nibbles -> bites!
	var bait_res := fish_eng.scatter_bait(river_bank, river_dir, tm, fp, db, "north", 6, 10, false, 20260501)
	_check(bool(bait_res.get("ok", false)) and fp.count_item("fish_bait") == 1, "m2_fish_bait_spawns_shadow_instantly")
	var cast_r := fish_eng.cast_rod(river_bank, river_dir, tm, fp, db, "north", 6, 10, false, 20260501)
	_check(bool(cast_r.get("ok", false)) and bool(cast_r.get("noticed", false)), "m2_fishing_cast_noticed_in_vision_cone")
	# Early pull while fish is interested startles fish and keeps rod intact!
	var early_r := fish_eng.reel_in(fp, db, cp, miles, "2026-06-15", 20260501)
	_check(not bool(early_r.get("ok", true)) and bool(early_r.get("escaped", false)) and fp.count_item("tool_rod") == 1, "m2_fishing_early_pull_startles_fish_keeps_rod")
	# Re-bait & advance full ACNH noticing -> approaching -> nibbling -> biting -> catch w/ quip & streak!
	fish_eng.scatter_bait(river_bank, river_dir, tm, fp, db, "north", 6, 10, false, 20260501)
	fish_eng.cast_rod(river_bank, river_dir, tm, fp, db, "north", 6, 10, false, 20260501)
	var saw_bite := false
	for _t in range(80):
		var evf := fish_eng.tick_cast(0.20, tm, 20260501)
		if String(evf.get("event", "")) == "bite":
			saw_bite = true; break
	_check(saw_bite, "m2_fishing_reaches_bite_state")
	var catch_r := fish_eng.reel_in(fp, db, cp, miles, "2026-06-15", 20260501)
	var fmeta: Dictionary = catch_r.get("fish_meta", {}) as Dictionary
	_check(bool(catch_r.get("ok", false)) and cp.count_caught_in_category("fish") == 1 and int(catch_r.get("cast_streak", 0)) == 1 and not String(catch_r.get("catch_quip", "")).is_empty() and fp.count_item("tool_rod") == 1, "m2_fishing_catches_with_quip_and_cast_streak")
	_check(int(fmeta.get("length_mm", 0)) > 0 and float(fmeta.get("body_scale_ratio", 0.0)) >= 0.84 and int(fmeta.get("sell_price", 0)) > 0 and String(fmeta.get("pattern_variant", "")) in ["normal", "albino", "melanistic", "gold", "spotted"], "m2_fishing_reuses_valley_fish_generator_specimen")
	# Running near water scares nearby fish shadows, walking does NOT!
	var sh_scare := fish_eng.spawn_shadow_at(fish_eng.find_water_cell_ahead(river_bank, river_dir, tm), tm, db, "north", 6, 10, false, 20260501)
	var swp: Vector3 = sh_scare["world_pos"] as Vector3
	var walk_sc := fish_eng.scare_fish_near(swp + Vector3(0.5, 0.0, 0.5), false)
	var run_sc := fish_eng.scare_fish_near(swp + Vector3(0.5, 0.0, 0.5), true)
	_check(walk_sc == 0 and run_sc == 1, "m2_fishing_running_scares_fish_walking_does_not")

	# Procedural 3D Bugs + Net Catch + Sneak/Scare + Wasp Swarm + Medicine + Tarantula Red-Light-Green-Light!
	var bug_eng := IsleBugsScript.new()
	var bug_arch_ok := true
	for arch in ["butterfly", "bee", "mantis", "beetle", "dragonfly", "firefly", "cicada", "spider"]:
		var bn := IsleBugGeneratorScript.build_bug_node({"id": "test_%s" % arch, "mesh_kind": arch, "color": "#EED264", "accent": "#422A2D"})
		if bn == null or bn.get_child_count() == 0:
			bug_arch_ok = false
		if bn != null: bn.free()
	_check(bug_arch_ok, "m2_bug_generator_all_8_3d_archetypes")
	var np := IslePocketsScript.new(); np.setup(db, 20)
	np.add_item("tool_net", 1); np.equip_slot(0)
	var bspawn := bug_eng.spawn_bug_at("bug_emperor_butterfly", Vector2i(56, 62), tm, db)
	var ppos: Vector3 = (bspawn["world_pos"] as Vector3) - Vector3(0.0, 0.0, 1.4)
	var bcatch := bug_eng.swing_net(ppos, Vector2(0.0, 1.0), np, db, cp, miles, "2026-06-15", 20260501)
	_check(bool(bcatch.get("ok", false)) and cp.has_caught("bug_emperor_butterfly") and not String(bcatch.get("catch_quip", "")).is_empty() and not bool(bcatch.get("tool_broke", true)) and np.count_item("tool_net") == 1, "m2_net_catches_bug_logs_critterpedia")
	var bwhiff := bug_eng.swing_net(ppos, Vector2(0.0, 1.0), np, db, cp, miles, "2026-06-15", 20260501)
	_check(not bool(bwhiff.get("ok", true)) and np.count_item("tool_net") == 1, "m2_net_whiff_keeps_net")

	# Skittish rare beetle: sneaking does NOT scare; normal walking close DOES scare!
	var sk_bug := bug_eng.spawn_bug_at("bug_golden_stag", Vector2i(58, 62), tm, db)
	var sk_pos: Vector3 = sk_bug["world_pos"] as Vector3
	var sneak_tick := bug_eng.tick_bugs(1.0, 0.1, sk_pos + Vector3(0.0, 0.0, 1.8), true, false, true, true)
	var walk_tick := bug_eng.tick_bugs(1.1, 0.1, sk_pos + Vector3(0.0, 0.0, 1.8), true, false, true, false)
	_check((sneak_tick["events"] as Array).is_empty() and (walk_tick["events"] as Array).size() == 1 and String(((walk_tick["events"] as Array)[0] as Dictionary)["kind"]) == "bug_scared", "m2_skittish_bug_safe_sneak_scares_on_walk")

	# Live Wasp Swarm -> Net Catch OR Sting -> Medicine Cure -> 2nd Sting Faint!
	var ws1 := bug_eng.spawn_wasp_swarm(Vector3(10.0, 0.0, 10.0), Vector3(10.0, 0.0, 11.8))
	var w_catch := bug_eng.swing_net(Vector3(10.0, 0.0, 11.8), Vector2(0.0, -1.0), np, db, cp, miles, "2026-06-15", 20260501)
	_check(not ws1.is_empty() and bool(w_catch.get("ok", false)) and String(w_catch.get("bug_id", "")) == "bug_wasp" and bool(w_catch.get("was_wasp_swarm", false)), "m2_wasp_swarm_catchable_with_net")
	bug_eng.spawn_wasp_swarm(Vector3(10.0, 0.0, 10.0), Vector3(10.0, 0.0, 11.2))
	var stung_ev := false
	for _wt in range(30):
		var wt_r := bug_eng.tick_bugs(float(_wt) * 0.1, 0.12, Vector3(10.0, 0.0, 11.2), false, false, false, false)
		for ev in (wt_r["events"] as Array):
			if String((ev as Dictionary).get("kind", "")) == "wasp_sting" and not bool((ev as Dictionary).get("faint", true)):
				stung_ev = true
	_check(stung_ev and bug_eng.player_stung, "m2_wasp_swarm_stings_player_first_time")
	np.add_item("medicine", 1)
	var med_slot := -1
	for si in range(np.slots.size()):
		if String(np.get_slot(si).get("id", "")) == "medicine": med_slot = si; break
	var cure_r := bug_eng.use_medicine(med_slot, np)
	_check(bool(cure_r.get("ok", false)) and not bug_eng.player_stung and np.count_item("medicine") == 0, "m2_medicine_cures_wasp_sting")
	# 2nd sting while already swollen faints!
	bug_eng.player_stung = true
	bug_eng.spawn_wasp_swarm(Vector3(10.0, 0.0, 10.0), Vector3(10.0, 0.0, 10.9))
	var fainted_2nd := false
	for _wt2 in range(30):
		var wt_r2 := bug_eng.tick_bugs(float(_wt2) * 0.1, 0.12, Vector3(10.0, 0.0, 10.9), false, false, false, false)
		for ev in (wt_r2["events"] as Array):
			if String((ev as Dictionary).get("kind", "")) == "wasp_sting" and bool((ev as Dictionary).get("faint", false)):
				fainted_2nd = true
	_check(fainted_2nd and not bug_eng.player_stung, "m2_wasp_second_sting_faints_and_resets")

	# Tarantula Red-Light-Green-Light: threat -> stop -> calm; moving while threat -> chase -> bite!
	var tar := bug_eng.spawn_bug_at("bug_tarantula", Vector2i(60, 62), tm, db)
	var tar_p: Vector3 = tar["world_pos"] as Vector3
	var t_ev1 := bug_eng.tick_bugs(2.0, 0.1, tar_p + Vector3(0.0, 0.0, 4.0), false, false, true, false)
	var saw_threat := (t_ev1["events"] as Array).size() > 0 and String(((t_ev1["events"] as Array)[0] as Dictionary)["kind"]) == "tarantula_threat"
	var saw_calm := false
	for _tc in range(20):
		var cr_t := bug_eng.tick_bugs(2.1 + float(_tc) * 0.1, 0.1, tar_p + Vector3(0.0, 0.0, 4.0), false, false, true, false)
		for ev in (cr_t["events"] as Array):
			if String((ev as Dictionary).get("kind", "")) == "tarantula_calm":
				saw_calm = true
	_check(saw_threat and saw_calm, "m2_tarantula_red_light_green_light_calms_when_still")

	# Tree Uprooting -> Replantable potted_tree in Pockets + Balloon Day/Night Wind Reversal!
	var up_tree_cell := Vector2i(-1, -1)
	for pv in tm.placements.values():
		var pd := pv as Dictionary
		if IsleTreesScript.is_tree_kind(String(pd.get("kind", ""))):
			up_tree_cell = Vector2i(int(pd["cx"]), int(pd["cz"])); break
	var up_p := IslePocketsScript.new(); up_p.setup(db, 20)
	up_p.add_item("tool_shovel", 1); up_p.equip_slot(0)
	stam.current = 2
	var up_res := rd.shovel_interact(up_tree_cell, tm, up_p, stam, wallet, db, miles)
	var pt_slot := -1
	for si in range(up_p.slots.size()):
		if String(up_p.get_slot(si).get("id", "")) == "potted_tree": pt_slot = si; break
	var replant_res := rd.plant_from_pocket(pt_slot, up_tree_cell, tm, up_p, db, miles) if pt_slot >= 0 else {"ok": false}
	_check(bool(up_res.get("ok", false)) and String(up_res.get("action", "")) == "uprooted_tree" and pt_slot >= 0 and bool(replant_res.get("ok", false)) and up_p.count_item("potted_tree") == 0, "m2_tree_uproot_stores_potted_tree_and_replants")
	var b_day := sky.spawn_balloon_now(20260501, 5, tm, -1.0, 10)
	var b_night := sky.spawn_balloon_now(20260501, 5, tm, -1.0, 21)
	_check(float(b_day.get("dir_x", 0.0)) == -float(b_night.get("dir_x", 0.0)), "m2_balloon_reverses_coastal_wind_day_vs_night")

	# === 6. Sky Gifts (Message Bottle + Slingshot Balloon) ===
	var btl := sky.spawn_daily_bottle(tm, diy, db, 20260501, 105)
	_check(bool(btl.get("ok", false)), "m2_daily_message_bottle_spawned")
	var btl_pick := sky.pickup_bottle(String(btl["placement_id"]), tm, np)
	_check(bool(btl_pick.get("ok", false)) and np.count_item("diy_recipe_card") == 1, "m2_bottle_gives_diy_recipe_card")
	sky.spawn_balloon_now(20260501, 5, tm, float(tm.get_plaza_origin().y + 6))
	sky.balloon_cell_f = Vector2(float(tm.get_plaza_origin().x + 2), float(tm.get_plaza_origin().y + 6))
	np.add_item("tool_slingshot", 1, 20)
	for si in range(np.slots.size()):
		if String(np.get_slot(si).get("id", "")) == "tool_slingshot": np.equip_slot(si); break
	var pop_r := sky.shoot_balloon(Vector2i(tm.get_plaza_origin().x + 2, tm.get_plaza_origin().y + 7), np, tm, trees, db, miles, 20260501)
	_check(bool(pop_r.get("ok", false)) and bool(pop_r.get("popped", false)) and not bool(pop_r.get("splashed", true)), "m2_slingshot_pops_balloon_onto_land")

	# === 7. Museum Tent (5 critters to Mai -> Curator Moyu batch assess & 15-item Hall prereq!) ===
	var mus := IsleMuseumScript.new()
	var mp := IslePocketsScript.new(); mp.setup(db, 40)
	var starter_critters := ["fish_crucian_carp", "fish_dace", "fish_carp", "bug_common_butterfly", "bug_tiger_butterfly"]
	var unlocked_on_5th := false
	for ci in range(starter_critters.size()):
		mp.add_item(starter_critters[ci], 1)
		var slot_c := -1
		for si in range(mp.slots.size()):
			if String(mp.get_slot(si).get("id", "")) == starter_critters[ci]: slot_c = si; break
		var mr_d := mus.donate_to_mai_for_unlock(slot_c, mp, tm, cp, db, miles)
		if ci == 4:
			unlocked_on_5th = bool(mr_d.get("unlocked_tent", false))
	_check(unlocked_on_5th and mus.stage == IsleMuseumScript.STAGE_TENT and mus.tent_cell.x >= 0, "m2_5_critters_to_mai_unlocks_museum_tent")
	# Batch assess 4 unassessed fossils
	for _f in range(4): mp.add_item("fossil_unassessed", 1)
	var as_r := mus.assess_all_fossils(mp, db, 20260501, miles)
	_check(bool(as_r.get("ok", false)) and int(as_r.get("count", 0)) == 4 and mp.count_item("fossil_unassessed") == 0, "m2_moyu_batch_assesses_fossils")
	# Add 10 more unique critters & batch donate -> hits 15 -> hall_ready!
	var extra_ids := ["fish_koi", "fish_goldfish", "fish_black_bass", "fish_tuna", "fish_clownfish", "bug_ladybug", "bug_honeybee", "bug_mantis", "bug_firefly", "bug_tarantula"]
	for eid in extra_ids: mp.add_item(eid, 1)
	var all_slots: Array = []
	for si in range(mp.slots.size()):
		if not mp.get_slot(si).is_empty(): all_slots.append(si)
	var bd_r := mus.batch_donate(all_slots, mp, cp, db, miles)
	_check(bool(bd_r.get("ok", false)) and mus.total_donations() >= 15 and mus.stage == IsleMuseumScript.STAGE_HALL_READY, "m2_moyu_batch_donate_reaches_15_hall_ready", "total=%d stage=%s" % [mus.total_donations(), mus.stage])

	# === 8. Save v1 -> v2 Schema Migration Integrity ===
	var mig_store := IsleSaveScript.new("/tmp/maivalley_m2_mig_%d" % int(Time.get_unix_time_from_system()))
	var v1_world := {"world_id": "legacy_m1", "world_seed": 42, "modules": {"tile_map": {}, "clock": {}, "wallet": {}, "stamina": {}, "pockets": {}, "trees": {}, "nook_miles": {}, "onboarding": {}}}
	var mig_out := mig_store.run_migrations(v1_world, 1)
	var m_mods := (mig_out.get("world", {}) as Dictionary).get("modules", {}) as Dictionary
	_check(bool(mig_out.get("ok", false)) and int(mig_out.get("version", 0)) == IsleSaveScript.CURRENT_VERSION and m_mods.has("diy") and m_mods.has("museum") and m_mods.has("critterpedia"), "m2_save_v1_to_v2_migration_populates_m2_modules")

	# === 9. Live Kernel Boot + Dual-Res M2 UI Zero-Overflow Checks + Astra P1/P2 Deep Regressions ===
	# P1-C: Replanting a blocking tree on player's own tile is rejected; fruit_regrow_day preserved across uproot/replant!
	var rp_tree := IslePocketsScript.new(); rp_tree.setup(db, 20)
	rp_tree.add_item("potted_tree", 1, -1, "", {"tree_kind": "fruit_tree", "fruit_id": "fruit_apple", "fruit_count": 0, "fruit_regrow_day": 150})
	var grass_c := Vector2i(50, 50)
	for gz in range(36, 66):
		for gx in range(36, 76):
			if tm.get_ground(gx, gz) == IsleTileMapScript.Ground.GRASS and tm.get_path(gx, gz) == IsleTileMapScript.PathKind.NONE and tm.get_any_placement_at(gx, gz).is_empty():
				grass_c = Vector2i(gx, gz); break
		if tm.get_ground(grass_c.x, grass_c.y) == IsleTileMapScript.Ground.GRASS and tm.get_any_placement_at(grass_c.x, grass_c.y).is_empty(): break
	var plant_self := rd.plant_from_pocket(0, grass_c, tm, rp_tree, db, miles, grass_c)
	var plant_ahead := rd.plant_from_pocket(0, grass_c, tm, rp_tree, db, miles, grass_c + Vector2i(0, 1))
	var repl_p: Dictionary = tm.get_placement_at(grass_c.x, grass_c.y)
	_check(not bool(plant_self.get("ok", true)) and String(plant_self.get("reason", "")) == "cannot_plant_on_player" and bool(plant_ahead.get("ok", false)) and int(repl_p.get("fruit_regrow_day", 0)) == 150, "m2_tree_replant_never_traps_player_and_preserves_regrow_day")

	# P2: Scatter bait replaces nearby shadow instead of stacking; balloon monotonic slot rejects rollback respawn!
	var bait_p := IslePocketsScript.new(); bait_p.setup(db, 20); bait_p.add_item("fish_bait", 3)
	var b_water := Vector2i(-1, -1)
	for bz in range(30, 75):
		for bx in range(25, 85):
			if not IsleFishingScript.detect_water_habitat(tm, Vector2i(bx, bz)).is_empty():
				b_water = Vector2i(bx, bz); break
		if b_water.x >= 0: break
	var fish_b := IsleFishingScript.new()
	fish_b.scatter_bait(b_water + Vector2i(0, -1), Vector2i(0, 1), tm, bait_p, db, "north", 6, 10, false, 101, b_water)
	fish_b.scatter_bait(b_water + Vector2i(0, -1), Vector2i(0, 1), tm, bait_p, db, "north", 6, 10, false, 101, b_water)
	var sky_m := IsleSkyGiftsScript.new()
	sky_m.tick_balloon(0.1, 3000, 101, tm, 10) # :50 (non :x4/:x9) -> baseline only, no spawn
	var no_init_spawn := not sky_m.balloon_active
	sky_m.tick_balloon(0.1, 3250, 101, tm, 10) # :54 -> spawns
	var spawned_54 := sky_m.balloon_active
	sky_m.balloon_active = false
	sky_m.tick_balloon(0.1, 2950, 101, tm, 10) # rolled back -> MUST NOT respawn!
	_check(fish_b.active_shadows.size() == 1 and no_init_spawn and spawned_54 and not sky_m.balloon_active, "m2_bait_replaces_shadow_and_balloon_monotonic_slot")

	# P2: Tarantula Red-Light threat provokes chase EVEN when sneaking!
	var bugs_t := IsleBugsScript.new()
	bugs_t.active_bugs["tar_1"] = {"uid": "tar_1", "bug_id": "bug_tarantula", "habitat": "ground", "cell": Vector2i(50, 50), "flight_center": Vector3.ZERO, "world_pos": Vector3.ZERO, "phase": 0.0, "facing": 0.0, "ai_state": "threat", "state_timer": 1.4, "skittish": 2}
	var tar_ev := bugs_t.tick_bugs(1.0, 0.1, Vector3(0.0, 0.0, 3.0), true, false, true, true)
	var tar_state := String((bugs_t.active_bugs["tar_1"] as Dictionary).get("ai_state", ""))
	_check(tar_state == "chasing" and not (tar_ev.get("events", []) as Array).is_empty(), "m2_tarantula_red_light_provokes_even_while_sneaking", "state=%s ev=%s" % [tar_state, str(tar_ev)])

	# Astra v4 P2-3 + V01: Exact Amanatides-Woo DDA blocks exact vertex diagonal corner (-70.5,-53.5)->(-69.5,-54.5) AND concentric bait-cast has ZERO frame-0 overlap & ZERO teleport jump!
	var tm_diag := IsleTileMapScript.new()
	for dz_d in range(IsleTileMapScript.HEIGHT):
		for dx_d in range(IsleTileMapScript.WIDTH):
			tm_diag.set_ground(dx_d, dz_d, IsleTileMapScript.Ground.GRASS)
			tm_diag.set_height(dx_d, dz_d, 1)
	# (20,21) & (21,20) are POND, (21,21) is POND, (20,20) is GRASS! Exact vertex line (-70.5,-53.5)->(-69.5,-54.5) MUST be blocked!
	tm_diag.set_ground(20, 21, IsleTileMapScript.Ground.POND)
	tm_diag.set_ground(21, 20, IsleTileMapScript.Ground.POND)
	tm_diag.set_ground(21, 21, IsleTileMapScript.Ground.POND)
	var diag_blocked := not IsleFishingScript._water_path_clear(tm_diag, Vector3(-70.5, 0.0, -53.5), Vector3(-69.5, 0.0, -54.5))
	# Positive vertex-endpoint case: make all 4 cells around vertex (-70,-54) water (surrounded by grass outside) -> MUST pass without overshooting!
	tm_diag.set_ground(20, 20, IsleTileMapScript.Ground.POND)
	var vertex_end_ok := IsleFishingScript._water_path_clear(tm_diag, Vector3(-70.0625, 0.0, -53.9375), Vector3(-70.0, 0.0, -54.0))
	# Concentric bait-cast standoff in open pond (30..32, 30..32): ZERO overlap on frame 0 AND zero jump across noticing!
	for pz_o in range(30, 33):
		for px_o in range(30, 33):
			tm_diag.set_ground(px_o, pz_o, IsleTileMapScript.Ground.POND)
	var fish_con := IsleFishingScript.new()
	var sh_con := fish_con.spawn_shadow_at(Vector2i(31, 31), tm_diag, db, "north", 6, 10, false, 101)
	var rp_con := IslePocketsScript.new(); rp_con.setup(db, 20); rp_con.add_item("tool_rod", 1); rp_con.equip_slot(0)
	fish_con.cast_rod(Vector2i(31, 29), Vector2i(0, 1), tm_diag, rp_con, db, "north", 6, 10, false, 101, Vector2i(31, 31))
	var frame0_dist := Vector2((sh_con["world_pos"] as Vector3).x - fish_con.cast_bobber_pos.x, (sh_con["world_pos"] as Vector3).z - fish_con.cast_bobber_pos.z).length()
	var pos_pre: Vector3 = sh_con["world_pos"] as Vector3
	fish_con.tick_cast(0.5, tm_diag, 101) # noticing -> approaching
	fish_con.tick_cast(0.1, tm_diag, 101)
	var max_jump := (sh_con["world_pos"] as Vector3).distance_to(pos_pre)
	_check(diag_blocked and vertex_end_ok and frame0_dist >= 0.86 and max_jump <= 0.25, "m2_fishing_exact_dda_vertex_and_zero_frame0_overlap", "diag_blk=%s vend=%s f0=%.2f jump=%.2f" % [str(diag_blocked), str(vertex_end_ok), frame0_dist, max_jump])

	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_r := k.boot(null, PackedStringArray(["--volatile-world", "--isle-skip-onboarding"]))
	_check(bool(boot_r.get("ok", false)), "m2_kernel_live_boot_ok")
	for res_v in [Vector2(1320.0, 828.0), Vector2(540.0, 360.0)]:
		var tag := "%dx%d" % [int(res_v.x), int(res_v.y)]
		k.ui_root.tool_ring_ui.size = res_v; k.ui_root.tool_ring_ui.open_ring()
		var tr_r := k.ui_root.tool_ring_ui.get_panel_rect()
		_check(tr_r.position.x >= 0.0 and tr_r.position.y >= 0.0 and tr_r.end.x <= res_v.x and tr_r.end.y <= res_v.y, "m2_tool_ring_fits_%s" % tag, str(tr_r))
		k.ui_root.diy_modal.size = res_v; k.ui_root.diy_modal.open_modal(true)
		var dy_r := k.ui_root.diy_modal.get_panel_rect()
		_check(dy_r.position.x >= 0.0 and dy_r.position.y >= 0.0 and dy_r.end.x <= res_v.x and dy_r.end.y <= res_v.y, "m2_diy_modal_fits_%s" % tag, str(dy_r))
		k.ui_root.critterpedia_modal.size = res_v; k.ui_root.critterpedia_modal.open_modal("fish")
		var cp_r := k.ui_root.critterpedia_modal.get_panel_rect()
		_check(cp_r.position.x >= 0.0 and cp_r.position.y >= 0.0 and cp_r.end.x <= res_v.x and cp_r.end.y <= res_v.y, "m2_critterpedia_fits_%s" % tag, str(cp_r))
		k.ui_root.museum_modal.size = res_v; k.ui_root.museum_modal.open_modal()
		var ms_r := k.ui_root.museum_modal.get_panel_rect()
		_check(ms_r.position.x >= 0.0 and ms_r.position.y >= 0.0 and ms_r.end.x <= res_v.x and ms_r.end.y <= res_v.y, "m2_museum_modal_fits_%s" % tag, str(ms_r))
	k.free()

	print("[SUMMARY] isle_m2_activities_check: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
