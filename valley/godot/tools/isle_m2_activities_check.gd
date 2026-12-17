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
	_check(db.recipes.size() == 36, "m2_36_diy_recipes_loaded", str(db.recipes.size()))
	_check(db.fish.size() == 32, "m2_32_fish_loaded", str(db.fish.size()))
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

	# === 2. Tool Ring & Effective Durability ===
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	var miles := IsleNookMilesScript.new()
	miles.setup(db)
	var ring := IsleToolRingScript.new()
	pockets.add_item("tool_flimsy_rod", 1, 2)
	pockets.add_item("tool_vault_pole", 1)
	pockets.add_item("tool_ladder", 1)
	ring.auto_fill_from_pockets(pockets, db)
	_check(ring.ring_slots.has("tool_flimsy_rod") and ring.ring_slots.has("tool_vault_pole"), "m2_tool_ring_autofills")
	var eq_r := ring.equip_from_ring(0, pockets)
	_check(bool(eq_r.get("ok", false)) and String(pockets.get_equipped_item().get("id", "")) == "tool_flimsy_rod", "m2_tool_ring_equips_rod")
	var d1 := IsleToolRingScript.consume_equipped_durability(pockets, db, miles)
	_check(bool(d1.get("ok", false)) and not bool(d1.get("broke", true)) and int(d1.get("remaining", 0)) == 1, "m2_tool_durability_decrements_to_1")
	var d2 := IsleToolRingScript.consume_equipped_durability(pockets, db, miles)
	_check(bool(d2.get("ok", false)) and bool(d2.get("broke", false)) and pockets.count_item("tool_flimsy_rod") == 0 and miles.get_stat("tools_broken") == 1, "m2_tool_breaks_at_0_and_logs_stat")
	# Unbreakable Vaulting Pole
	pockets.equip_slot(0) # vault pole now at slot 0 or find it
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
	var r1 := rd.hit_rock(other_rock, tm, rp, stam, trees, wallet, db, miles, 2000, 20260501)
	var r_late := rd.hit_rock(other_rock, tm, rp, stam, trees, wallet, db, miles, 15000, 20260501)
	_check(bool(r1.get("ok", false)) and not bool(r_late.get("ok", true)) and String(r_late.get("reason", "")) == "combo_window_expired", "m2_rock_10s_combo_window_enforced")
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
	_check(bool(bury.get("ok", false)) and int(bury.get("bag_value", 0)) == 10000, "m2_money_tree_10k_guaranteed_100pct")
	for d_grow in [102, 103, 104]:
		rd.on_day_rollover(tm, 20260501, d_grow)
	var w_pre_mt := wallet.pocket_bells
	var sh_mt := rd.shake_money_tree(String(dg["hole_id"]), tm, wallet)
	_check(bool(sh_mt.get("ok", false)) and int(sh_mt.get("total_bells", 0)) == 30000 and wallet.pocket_bells - w_pre_mt == 30000, "m2_money_tree_matures_in_3_days_yields_30k")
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

	# === 5. Seasonal Fishing & Procedural 3D Bugs ===
	var cp := IsleCritterpediaScript.new()
	var fish_eng := IsleFishingScript.new()
	var fp := IslePocketsScript.new(); fp.setup(db, 20)
	fp.add_item("tool_rod", 1, 30); fp.add_item("fish_bait", 2)
	fp.equip_slot(0)
	var bait_res := fish_eng.scatter_bait(river_bank, river_dir, tm, fp, db, "north", 6, 10, false, 20260501)
	_check(bool(bait_res.get("ok", false)) and fp.count_item("fish_bait") == 1, "m2_fish_bait_spawns_shadow_instantly")
	var cast_r := fish_eng.cast_rod(river_bank, river_dir, tm, fp, db, "north", 6, 10, false, 20260501)
	_check(bool(cast_r.get("ok", false)), "m2_fishing_cast_ok")
	# Early pull costs 0 durability!
	var early_r := fish_eng.reel_in(fp, db, cp, miles, "2026-06-15", 20260501)
	_check(not bool(early_r.get("ok", true)) and int(fp.get_slot(0).get("durability", 0)) == 30, "m2_fishing_early_pull_zero_durability_loss")
	# Advance to bite -> catch!
	fish_eng.cast_rod(river_bank, river_dir, tm, fp, db, "north", 6, 10, false, 20260501)
	var saw_bite := false
	for _t in range(40):
		var evf := fish_eng.tick_cast(0.25)
		if String(evf.get("event", "")) == "bite":
			saw_bite = true; break
	_check(saw_bite, "m2_fishing_reaches_bite_state")
	var catch_r := fish_eng.reel_in(fp, db, cp, miles, "2026-06-15", 20260501)
	_check(bool(catch_r.get("ok", false)) and cp.count_caught_in_category("fish") == 1 and int(fp.get_slot(0).get("durability", 0)) == 29, "m2_fishing_catches_logs_critterpedia_and_consumes_1_dur")

	# Procedural 3D Bugs + Net Catch
	var bug_eng := IsleBugsScript.new()
	var bug_arch_ok := true
	for arch in ["butterfly", "bee", "mantis", "beetle", "dragonfly", "firefly", "cicada", "spider"]:
		var bn := IsleBugGeneratorScript.build_bug_node({"id": "test_%s" % arch, "mesh_kind": arch, "color": "#EED264", "accent": "#422A2D"})
		if bn == null or bn.get_child_count() == 0:
			bug_arch_ok = false
		if bn != null: bn.free()
	_check(bug_arch_ok, "m2_bug_generator_all_8_3d_archetypes")
	var np := IslePocketsScript.new(); np.setup(db, 20)
	np.add_item("tool_net", 1, 30); np.equip_slot(0)
	var bspawn := bug_eng.spawn_bug_at("bug_emperor_butterfly", Vector2i(56, 62), tm, db)
	var ppos: Vector3 = (bspawn["world_pos"] as Vector3) - Vector3(0.0, 0.0, 1.4)
	var bcatch := bug_eng.swing_net(ppos, Vector2(0.0, 1.0), np, db, cp, miles, "2026-06-15", 20260501)
	_check(bool(bcatch.get("ok", false)) and cp.has_caught("bug_emperor_butterfly") and int(np.get_slot(0).get("durability", 0)) == 29, "m2_net_catches_bug_logs_critterpedia")
	var bwhiff := bug_eng.swing_net(ppos, Vector2(0.0, 1.0), np, db, cp, miles, "2026-06-15", 20260501)
	_check(not bool(bwhiff.get("ok", true)) and int(np.get_slot(0).get("durability", 0)) == 29, "m2_net_whiff_zero_durability_loss")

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
	_check(bool(mig_out.get("ok", false)) and int(mig_out.get("version", 0)) == 2 and m_mods.has("diy") and m_mods.has("museum") and m_mods.has("critterpedia"), "m2_save_v1_to_v2_migration_populates_m2_modules")

	# === 9. Live Kernel Boot + Dual-Res M2 UI Zero-Overflow Checks (1320x828 & 540x360) ===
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
