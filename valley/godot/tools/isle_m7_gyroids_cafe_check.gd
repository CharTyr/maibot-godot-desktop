extends SceneTree
## M7 Headless Verification Part 3: Rainy-Day Musical Gyroids, 3★ Seaside Café,
## Real Disk v6 -> v7 Save Migration, Atomic Rollback, AI Gateway 3-Way Parity & Dual-Res Café UI!
## Covers:
##   - Real v6-on-disk Save -> live boot auto-migration -> v7 reload + legacy flower gene backfill!
##   - Strict float rejection (`5.000001` in M7 modules) & bidirectional `cafe.is_open <-> cafe_cabin` corruption trap!
##   - Gyroid Fragment bury in hole -> water -> 05:00 mature into `gyroid_spot` -> shovel dig into musical Gyroid
##   - Post-rain wild 1-2 `gyroid_spot` spawn (strict cap 4 un-dug spots)
##   - 16-step `evaluate_music_step` indoor sync + `toggle_indoor_gyroid_mute_op`!
##   - 3★ Seaside Café auto-build (`cafe_cabin`), `enter_cafe_shop()`, 200-Bell dine-in (+1 stamina),
##     anti-rollback 7-tier milestones (3/5/10/15/20/30/51 -> `gyroid_beidou`), full-pocket mailbox fallback,
##     3-sip takeout coffee cup (3 -> 2 -> 1 -> removed, +1 stamina/sip, 3/day cap), & real `_test_fail_before_rename` rollback!
##   - AI Gateway `observe` 8 M7 public keys + `water_crop` + `water_flower` execution!
##   - Dual-res (1320x828 & 540x360) Zero-Overflow Gate on `IsleCafeModal`!

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleGyroidsScript = preload("res://scripts/isle/activities/isle_gyroids.gd")
const IsleCafeScript = preload("res://scripts/isle/facilities/isle_cafe.gd")
const IsleCafeModalScript = preload("res://scripts/isle/ui/isle_cafe_modal.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleDayRolloverScript = preload("res://scripts/isle/world/isle_day_rollover.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const ValleySceneLoaderScript = preload("res://scripts/valley_scene_loader.gd")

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


func _find_open_grass_cell(tmap: IsleTileMapScript) -> Vector2i:
	var po := tmap.get_plaza_origin()
	for cz in range(20, IsleTileMapScript.HEIGHT - 22):
		for cx in range(18, IsleTileMapScript.WIDTH - 20):
			if abs(cx - po.x) < 16 and abs(cz - po.y) < 14:
				continue
			if tmap.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tmap.get_path(cx, cz) == 0 and tmap.get_any_placement_at(cx, cz).is_empty():
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _run() -> void:
	print("=== MaiValley ACNH M7 Gyroids, Seaside Café, v6->v7 Migration & AI Gateway Check ===")
	var tmp_root := "user://isle_m7_gc_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]

	# 1. Real v6-on-disk Save -> Live Boot Auto-Migration -> v7 Reload + Legacy Flower Gene Backfill!
	var k_seed := IsleKernelScript.new()
	root.add_child(k_seed)
	var b0 := k_seed.boot(null, PackedStringArray(["--isle-slot=v6_mig", "--isle-skip-onboarding", "--no-resident-gateway"]), tmp_root)
	_assert(bool(b0.get("ok", false)), "Seed kernel booted cleanly")
	var legacy_fc := _find_open_grass_cell(k_seed.tile_map)
	k_seed.tile_map.add_placement({"id": "legacy_fl_1", "kind": "flower", "def_id": "flower_hyacinth_yellow", "cx": legacy_fc.x, "cz": legacy_fc.y, "w": 1, "h": 1, "blocking": false})
	var world_v6 := k_seed.session.export_world_dict()
	var mods_v6 := world_v6.get("modules", {}) as Dictionary
	for m7k in ["terraforming", "flora_genetics", "farming", "gyroids", "cafe"]:
		mods_v6.erase(m7k)
	world_v6["version"] = 6
	var sv := IsleSaveScript.new(tmp_root)
	var v6_env := IsleSaveScript.build_envelope(world_v6, 1, 6)
	var f_v6 := FileAccess.open(sv.primary_path("v6_mig"), FileAccess.WRITE)
	f_v6.store_string(JSON.stringify(v6_env))
	f_v6.close()
	k_seed.queue_free()

	var k_mig := IsleKernelScript.new()
	root.add_child(k_mig)
	var b_mig := k_mig.boot(null, PackedStringArray(["--isle-slot=v6_mig", "--no-resident-gateway"]), tmp_root)
	_assert(bool(b_mig.get("ok", false)) and not k_mig.session.read_only, "Real v6-on-disk save migrated cleanly to v7 & booted read-write")
	var mig_fl := k_mig.tile_map.get_ground_placement_at(legacy_fc.x, legacy_fc.y)
	var mig_md := mig_fl.get("meta", {}) as Dictionary
	_assert(mig_md.has("genes") and String(mig_md.get("species", "")) == "hyacinth" and String(mig_md.get("color", "")) == "yellow", "Legacy v6 flower without genes automatically backfilled (hyacinth/yellow/int genes)")
	# P1-02: Even after cafe.bootstrapped == true on <3★ island, reaching 3★ later retries café opening cleanly via ensure_m7_bootstrap!
	_assert(k_mig.cafe.bootstrapped and not k_mig.cafe.is_open, "P1-02: 1★ island completes m7_bootstrap with cafe.bootstrapped=true, is_open=false")
	k_mig.island_eval.cached_stars = 3
	var retry_cf := IsleDayRolloverScript.ensure_m7_bootstrap(k_mig.clock, k_mig.db, k_mig._m3_bundle(), k_mig.tile_map, k_mig.get_player_cell(), k_mig._collect_active_npc_cells())
	_assert(bool(retry_cf.get("ok", false)) and k_mig.cafe.is_open and k_mig.tile_map.placements.has("cafe_cabin"), "P1-02: 3★ island retries & opens cafe_cabin even when cafe.bootstrapped was already true")
	k_mig.queue_free()

	# 2. Boot main M7 test kernel
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-slot=m7_gc", "--isle-skip-onboarding", "--no-resident-gateway"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "Main M7 Gyroid/Café kernel booted cleanly")
	var cur_dk := kernel.clock.get_current_day_key()

	# 3. Gyroid Fragment lifecycle: dig hole -> bury fragment -> water -> rollover -> gyroid_spot -> shovel dig!
	var gc := _find_open_grass_cell(kernel.tile_map)
	_assert(gc.x >= 0, "Found clean grass cell for gyroid test")
	kernel.pockets.add_item("tool_shovel", 1)
	kernel.pockets.add_item("tool_watering_can", 1)
	kernel.pockets.add_item("gyroid_fragment", 1)
	kernel._auto_equip_tool_kind("shovel")
	var dh := kernel.rocks_dig.shovel_interact(gc, kernel.tile_map, kernel.pockets, kernel.stamina, kernel.wallet, kernel.db, kernel.nook_miles, kernel.gyroids)
	_assert(bool(dh.get("ok", false)) and String(dh.get("action", "")) == "dug_hole", "Dug hole for gyroid fragment")
	var frag_slot := -1
	for i in range(kernel.pockets.slots.size()):
		if String((kernel.pockets.slots[i] as Dictionary).get("id", "")) == "gyroid_fragment":
			frag_slot = i; break
	var bf := kernel.rocks_dig.plant_from_pocket(frag_slot, gc, kernel.tile_map, kernel.pockets, kernel.db, kernel.nook_miles, Vector2i(-1, -1), kernel.flora_genetics, kernel.farming, kernel.gyroids, kernel.session.world_seed, cur_dk, false)
	_assert(bool(bf.get("ok", false)) and String(kernel.tile_map.get_ground_placement_at(gc.x, gc.y).get("kind", "")) == "gyroid_buried_fragment", "Buried gyroid_fragment into hole")
	var wg := kernel.water_cell_op(gc)
	_assert(bool(wg.get("ok", false)) and int(wg.get("gyroids", 0)) == 1, "Watered buried gyroid fragment (steaming)")

	# Next-day rollover matures fragment into gyroid_spot + rainy-day spawns 1-2 wild spots (cap 4)!
	var gr_ro := kernel.gyroids.on_day_rollover(kernel.tile_map, kernel.db, kernel.session.world_seed, cur_dk + 1, true, true, false)
	_assert(int(gr_ro.get("matured", 0)) == 1, "Buried watered fragment matured into `gyroid_spot` at 05:00")
	_assert(int(gr_ro.get("wild_spawned", 0)) >= 1 and int(gr_ro.get("wild_spawned", 0)) <= 2, "Post-rain wild spawn added 1-2 `gyroid_spot`s")
	for extra_d in range(2, 10):
		kernel.gyroids.on_day_rollover(kernel.tile_map, kernel.db, kernel.session.world_seed, cur_dk + extra_d, true, true, false)
	var spot_cnt := 0
	for pv in kernel.tile_map.placements.values():
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) == "gyroid_spot":
			spot_cnt += 1
	_assert(spot_cnt <= IsleGyroidsScript.MAX_WILD_GYROID_SPOTS, "Un-dug gyroid_spot count strictly capped at <= 4 (got %d)" % spot_cnt)

	# Shovel dig matured gyroid_spot into pockets!
	kernel._auto_equip_tool_kind("shovel")
	var dg := kernel.rocks_dig.shovel_interact(gc, kernel.tile_map, kernel.pockets, kernel.stamina, kernel.wallet, kernel.db, kernel.nook_miles, kernel.gyroids)
	_assert(bool(dg.get("ok", false)) and String(dg.get("action", "")) == "dug_gyroid" and kernel.gyroids.total_dug == 1, "Shovel dug musical gyroid `%s` cleanly" % String(dg.get("item_id", "")))

	# 4. Indoor 16-step Gyroid music sync + mute toggle!
	var dug_id := String(dg.get("item_id", "gyroid_bubbloid"))
	kernel.home.rooms["main"]["items"].append({"uid": "gyr_1", "id": dug_id, "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}})
	var any_hit := false
	for st_i in range(16):
		var trig := kernel.gyroids.evaluate_music_step(st_i, {"root_hz": 261.63}, kernel.home.rooms["main"]["items"], kernel.db, null)
		if not trig.is_empty():
			any_hit = true
	_assert(any_hit, "Unmuted indoor gyroid triggers percussion pulses across 16-step beat cycle")
	kernel.enter_player_home("main")
	var mt := kernel.toggle_indoor_gyroid_mute_op("gyr_1")
	_assert(bool(mt.get("ok", false)) and bool(mt.get("muted", false)), "Indoor gyroid mute toggle commits cleanly")
	var muted_hits := 0
	for st_m in range(16):
		muted_hits += kernel.gyroids.evaluate_music_step(st_m, {"root_hz": 261.63}, kernel.home.rooms["main"]["items"], kernel.db, null).size()
	_assert(muted_hits == 0, "Muted indoor gyroid emits 0 triggers across all 16 steps")
	kernel.exit_interior()

	# 5. 3★ Seaside Café Auto-Build (`cafe_cabin`), Interior Entry, Anti-Rollback 7-Tier Milestones & Full-Pocket Mailbox Fallback!
	var open_cf := kernel.session.commit_op("player", "open_cafe_3star", func() -> Dictionary:
		return kernel.cafe.try_open_seaside_cabin(kernel.tile_map, 3, cur_dk, kernel.mailbox, kernel.get_player_cell())
	)
	_assert(bool(open_cf.get("ok", false)) and bool(open_cf.get("opened_now", false)) and kernel.cafe.is_open, "3★ Seaside Café Cabin (`cafe_cabin`) opens cleanly")
	_assert(kernel.tile_map.placements.has("cafe_cabin"), "`cafe_cabin` 4x3 placement exists on tile_map")

	var ent_cf := kernel.enter_cafe_shop()
	_assert(bool(ent_cf.get("ok", false)) and kernel.interior_stage.site_id == "cafe_shop", "Player enters 3D Seaside Café (`cafe_shop`)")

	# Dine-in Day 1 (+1 stamina, -200 Bells, patron_days=1), same-day second cup does NOT increment patron_days!
	kernel.wallet.add_pocket_bells(50000, false)
	kernel.stamina.current = 0
	var c_d1 := kernel.cafe_order_dine_in_op("cafe_blend_tide", "hot")
	_assert(bool(c_d1.get("ok", false)) and kernel.cafe.patron_days == 1 and kernel.stamina.current == 1, "Day 1 dine-in coffee: patron_days=1, stamina=+1")
	var c_d1b := kernel.cafe_order_dine_in_op("cafe_oat_latte", "cool")
	_assert(bool(c_d1b.get("ok", false)) and kernel.cafe.patron_days == 1 and not bool(c_d1b.get("patron_incremented", true)), "Same-day 2nd coffee does NOT increment patron_days")

	# Clock rollback MUST NOT increment patron_days!
	var rb_cup := kernel.cafe.order_dine_in_coffee("cafe_blend_tide", kernel.wallet, kernel.stamina, kernel.pockets, kernel.diy, kernel.mailbox, cur_dk - 1, cur_dk, true)
	_assert(bool(rb_cup.get("ok", false)) and kernel.cafe.patron_days == 1, "Rolled-back clock blocks patron_days progression")

	# Advance monotonically through all 51 patron days -> verify ALL 7 milestones (3, 5, 10, 15, 20, 30, 51=`gyroid_beidou`)!
	# Fill pockets to 20/20 on Day 51 so `gyroid_beidou` tests automatic Mailbox fallback!
	for d_p in range(2, 52):
		if d_p == 51:
			for si in range(kernel.pockets.slots.size()):
				kernel.pockets.slots[si] = {"id": "stone", "qty": 30, "variant": "", "meta": {}}
		kernel.cafe.order_dine_in_coffee("cafe_blend_tide", kernel.wallet, kernel.stamina, kernel.pockets, kernel.diy, kernel.mailbox, cur_dk + d_p, cur_dk + d_p, false)
	_assert(kernel.cafe.patron_days == 51 and kernel.cafe.claimed_milestones.size() == 7, "All 7 patron milestones granted across 51 monotonic days (%d/7)" % kernel.cafe.claimed_milestones.size())
	_assert(kernel.cafe.takeout_unlocked and kernel.diy.is_learned("diy_cook_coffee_shortbread"), "Day 3 takeout & Day 5 coffee shortbread recipe unlocked")
	var mail_has_beidou := false
	for ml in kernel.mailbox.letters:
		var att := (ml as Dictionary).get("attachment", {}) as Dictionary
		if String(att.get("item_id", "")) == "gyroid_beidou":
			mail_has_beidou = true
	_assert(mail_has_beidou, "Full-pocket Day-51 `gyroid_beidou` safely delivered via Mailbox (never dropped!)")

	# 3-sip takeout coffee cup + 3/day cap!
	kernel.pockets.slots[0] = {}
	kernel.stamina.current = 0
	var to1 := kernel.cafe.order_takeout_coffee("cafe_citrus_brew", kernel.wallet, kernel.pockets, cur_dk + 51, cur_dk + 51, false)
	_assert(bool(to1.get("ok", false)) and String((kernel.pockets.slots[0] as Dictionary).get("id", "")) == "cafe_takeout_coffee", "Ordered 3-sip takeout coffee cup (-300 Bells)")
	kernel.trees.eat_from_pocket(0)
	_assert(int(((kernel.pockets.slots[0] as Dictionary).get("meta", {}) as Dictionary).get("sips_left", 0)) == 2 and kernel.stamina.current == 1, "1st sip: sips_left 3->2, stamina +1")
	kernel.trees.eat_from_pocket(0)
	_assert(int(((kernel.pockets.slots[0] as Dictionary).get("meta", {}) as Dictionary).get("sips_left", 0)) == 1 and kernel.stamina.current == 2, "2nd sip: sips_left 2->1, stamina +1")
	kernel.trees.eat_from_pocket(0)
	_assert((kernel.pockets.slots[0] as Dictionary).is_empty() and kernel.stamina.current == 3, "3rd sip: cup consumed & removed, stamina +1")
	# 2nd & 3rd takeout succeed; 4th hits daily_takeout_limit!
	kernel.pockets.slots[1] = {}; kernel.pockets.slots[2] = {}; kernel.pockets.slots[3] = {}
	_assert(bool(kernel.cafe.order_takeout_coffee("cafe_blend_tide", kernel.wallet, kernel.pockets, cur_dk + 51, cur_dk + 51, false).get("ok", false)), "2nd daily takeout succeeds")
	_assert(bool(kernel.cafe.order_takeout_coffee("cafe_blend_tide", kernel.wallet, kernel.pockets, cur_dk + 51, cur_dk + 51, false).get("ok", false)), "3rd daily takeout succeeds")
	var to4 := kernel.cafe.order_takeout_coffee("cafe_blend_tide", kernel.wallet, kernel.pockets, cur_dk + 51, cur_dk + 51, false)
	_assert(not bool(to4.get("ok", false)) and String(to4.get("reason", "")) == "daily_takeout_limit", "4th daily takeout blocked by MAX_TAKEOUT_PER_DAY=3")
	# 6. P1-08 + P2-05 + Real Disk Failure Rollback Test (`_test_fail_before_rename`) INSIDE active café!
	# Test full-stamina coffee reports stamina_added == 0 & ABD bank payment works when pocket_bells == 0!
	kernel.stamina.current = 10
	var full_st_cup := kernel.cafe.order_dine_in_coffee("cafe_blend_tide", kernel.wallet, kernel.stamina, kernel.pockets, kernel.diy, kernel.mailbox, cur_dk + 51, cur_dk + 51, false)
	_assert(bool(full_st_cup.get("ok", false)) and int(full_st_cup.get("stamina_added", -1)) == 0, "P2-05: Full-stamina dine-in coffee accurately reports stamina_added=0")
	kernel.stamina.current = 4
	var bells_before := kernel.wallet.pocket_bells
	var abd_before := kernel.wallet.abd_bells
	var cups_before := kernel.cafe.total_cups_served
	var pdays_before := kernel.cafe.patron_days
	var stam_before := kernel.stamina.current
	var mails_before := kernel.mailbox.letters.size()
	kernel.save_store._test_fail_before_rename = true
	var fail_op := kernel.cafe_order_dine_in_op("cafe_blend_tide", "hot")
	kernel.save_store._test_fail_before_rename = false
	_assert(not bool(fail_op.get("ok", false)) and String(fail_op.get("reason", "")) != "not_in_cafe" and kernel.wallet.pocket_bells == bells_before and kernel.wallet.abd_bells == abd_before and kernel.cafe.total_cups_served == cups_before and kernel.cafe.patron_days == pdays_before and kernel.stamina.current == stam_before and kernel.mailbox.letters.size() == mails_before, "Real disk save failure INSIDE cafe atomically rolls back bells, bank, cups, patron_days, stamina & mailbox")
	kernel.exit_interior()
	# P1-08: Café orders strictly rejected once player leaves café interior!
	var out_order := kernel.cafe_order_dine_in_op("cafe_blend_tide", "hot")
	var out_take := kernel.cafe_order_takeout_op("cafe_blend_tide")
	_assert(not bool(out_order.get("ok", false)) and String(out_order.get("reason", "")) == "not_in_cafe" and not bool(out_take.get("ok", false)) and String(out_take.get("reason", "")) == "not_in_cafe", "P1-08: Café dine-in & takeout rejected outside café interior (`not_in_cafe`)")

	# 7. P1-01 + P1-03: Wild-Only Cafe Clear Protection + Strict Tampered Save Rejection (Crop/Gyroid/Flower/Cafe)!
	var prot_map := IsleTileMapScript.new()
	for gx in range(10, 100):
		for gz in range(10, 86):
			prot_map.set_ground(gx, gz, IsleTileMapScript.Ground.GRASS)
			prot_map.set_height(gx, gz, 1)
	prot_map.landmarks["plaza_origin"] = [52, 42]
	prot_map.add_placement({"id": "rare_blue_rose", "kind": "flower", "item_id": "flower_rose_blue", "cx": 40, "cz": 50, "w": 1, "h": 1, "blocking": false, "meta": {"species": "rose", "color": "blue", "genes": 42, "stage": 3}})
	prot_map.add_placement({"id": "tree_replant_1", "kind": "fruit_tree", "cx": 41, "cz": 50, "w": 1, "h": 1, "blocking": true, "player_planted": true})
	var can_ov_fl := IsleBuildingSitesScript.can_place_4x3(prot_map, 40, 50, Vector2i(-1, -1), true)
	_assert(not can_ov_fl, "P1-01: Auto-build site finder strictly protects player flowers & player-planted trees even in wild-clear mode")
	# P1-01b: Explicit wild ground_item whitelist protects balloon gifts, bells bags & shaken furniture while clearing wild twigs!
	_assert(not IsleBuildingSitesScript.is_clearable_wild({"kind": "ground_item", "item_id": "bells_bag_1000", "player_dropped": false}), "P1-01: Wild clear protects ground bells bags")
	_assert(not IsleBuildingSitesScript.is_clearable_wild({"kind": "ground_item", "item_id": "furn_wooden_chair", "player_dropped": false}), "P1-01: Wild clear protects shaken furniture / balloon gifts")
	_assert(IsleBuildingSitesScript.is_clearable_wild({"kind": "ground_item", "item_id": "tree_branch", "player_dropped": false}), "P1-01: Wild clear permits genuine wild tree_branch")
	_assert(not IsleBuildingSitesScript.is_clearable_wild({"kind": "ground_item", "item_id": "tree_branch", "player_dropped": true}), "P1-01: Wild clear protects player-dropped tree_branch")
	# P1-01c: Non-no_4x3_site cafe auto-open failure propagates through REAL kernel.check_and_apply_day_rollover() and atomically rolls back clock & session!
	var prev_eval_ref: Variant = kernel.island_eval
	var prev_cafe_open: bool = kernel.cafe.is_open
	var prev_cafe_cell: Vector2i = kernel.cafe.building_cell
	var prev_sim_ro: int = kernel.clock.sim_now_utc_override
	var pre_ro_last_dk: int = kernel.clock.last_day_key
	var pre_ro_hw_dk: int = kernel.clock.high_water_day_key
	var pre_ro_seq: int = kernel.session.next_seq
	var eval_stub_scr := GDScript.new()
	eval_stub_scr.source_code = "extends \"res://scripts/isle/meta/isle_island_eval.gd\"\nfunc recompute(_a = null, _b = null, _c = null, _d = null, _e = null) -> Dictionary:\n\tcached_stars = 4\n\treturn {\"stars\": 4}\n"
	eval_stub_scr.reload()
	var eval_stub: Variant = eval_stub_scr.new()
	eval_stub.cached_stars = 4
	kernel.island_eval = eval_stub
	kernel.cafe.is_open = false
	kernel.cafe.building_cell = Vector2i(-1, -1)
	kernel.tile_map.write_fence = true
	kernel.clock.sim_now_utc_override = (pre_ro_hw_dk + 2) * 86400 + 43200 - kernel.clock.timezone_offset_sec
	var real_ro_res := kernel.check_and_apply_day_rollover()
	kernel.tile_map.write_fence = false
	kernel.island_eval = prev_eval_ref
	kernel.cafe.is_open = prev_cafe_open
	kernel.cafe.building_cell = prev_cafe_cell
	kernel.clock.sim_now_utc_override = prev_sim_ro
	_assert(not bool(real_ro_res.get("ok", true)) and String(real_ro_res.get("reason", "")) == "map_unavailable", "P1-01: Real kernel.check_and_apply_day_rollover() rejects non-no_4x3_site cafe failure (`map_unavailable`)")
	_assert(kernel.clock.last_day_key == pre_ro_last_dk and kernel.clock.high_water_day_key == pre_ro_hw_dk and kernel.session.next_seq == pre_ro_seq, "P1-01: Failed day_rollover atomically rolls back clock watermarks & session sequence")
	# P1-03a: Tampered crop produce_id = gyroid_beidou
	var t_map := IsleTileMapScript.new()
	t_map.add_placement({"id": "bad_crop", "kind": "crop", "cx": 20, "cz": 20, "w": 1, "h": 1, "blocking": false, "meta": {"crop_type": "wheat", "stage": 3, "yield_count": 3, "produce_id": "gyroid_beidou"}})
	_assert(not kernel.farming.validate_state(t_map).is_empty(), "P1-03: Farming validator rejects tampered produce_id='gyroid_beidou' on wheat crop")
	# P1-03b: Tampered wild gyroid_spot with exclusive gyroid_beidou
	var t_map2 := IsleTileMapScript.new()
	t_map2.add_placement({"id": "bad_gyr", "kind": "gyroid_spot", "item_id": "gyroid_beidou", "cx": 21, "cz": 20, "w": 1, "h": 1, "blocking": false, "meta": {"family_id": "gyroid_beidou"}})
	_assert(not kernel.gyroids.validate_state(t_map2).is_empty(), "P1-03: Gyroids validator rejects exclusive 'gyroid_beidou' in wild gyroid_spot")
	# P1-03c: Tampered flower missing genes, sterile bypass, forged item_id='gyroid_beidou', AND duplicate waterers!
	var t_map3 := IsleTileMapScript.new()
	t_map3.add_placement({"id": "bad_fl", "kind": "flower", "item_id": "flower_rose_blue", "cx": 22, "cz": 20, "w": 1, "h": 1, "blocking": false, "meta": {"species": "rose", "color": "blue", "sterile": true}})
	_assert(not kernel.flora_genetics.validate_state(t_map3, kernel.db).is_empty(), "P1-03: Flower validator rejects sterile bypass & missing genes")
	var t_map4 := IsleTileMapScript.new()
	t_map4.add_placement({"id": "forged_fl", "kind": "flower", "item_id": "gyroid_beidou", "cx": 23, "cz": 20, "w": 1, "h": 1, "blocking": false, "meta": {"species": "rose", "color": "blue", "genes": 42, "stage": 3}})
	_assert(not kernel.flora_genetics.validate_state(t_map4, kernel.db).is_empty(), "P1-03: Flower validator rejects forged item_id='gyroid_beidou' mismatched with species/phenotype")
	var dig_forged := kernel.rocks_dig.resolve_flower_dig_item_id({"kind": "flower", "item_id": "gyroid_beidou", "meta": {"species": "rose", "color": "red"}}, kernel.db)
	_assert(dig_forged != "gyroid_beidou" and dig_forged.begins_with("flower_"), "P1-03: resolve_flower_dig_item_id NEVER returns non-flower item 'gyroid_beidou' (got '%s')" % dig_forged)
	var t_map5 := IsleTileMapScript.new()
	t_map5.add_placement({"id": "dup_w_fl", "kind": "flower", "item_id": "flower_rose_blue", "cx": 24, "cz": 20, "w": 1, "h": 1, "blocking": false, "meta": {"species": "rose", "color": "blue", "genes": 42, "stage": 3, "visitor_water_count": 2, "waterers": ["starter_uchi", "starter_uchi"]}})
	_assert(not kernel.flora_genetics.validate_state(t_map5, kernel.db).is_empty(), "P1-03: Flower validator rejects duplicate entries in `waterers`")
	var t_map6 := IsleTileMapScript.new()
	t_map6.add_placement({"id": "ghost_vwc_fl", "kind": "flower", "item_id": "flower_rose_blue", "cx": 25, "cz": 20, "w": 1, "h": 1, "blocking": false, "meta": {"species": "rose", "color": "blue", "genes": 42, "stage": 3, "visitor_water_count": 5}})
	_assert(not kernel.flora_genetics.validate_state(t_map6, kernel.db).is_empty(), "P1-03: Flower validator rejects visitor_water_count=5 when `waterers` array is omitted")
	var t_map7 := IsleTileMapScript.new()
	t_map7.add_placement({"id": "masked_seed_fl", "kind": "flower", "def_id": "flower_rose_blue", "seed_id": "gyroid_beidou", "cx": 26, "cz": 20, "w": 1, "h": 1, "blocking": false, "meta": {"species": "rose", "color": "blue", "genes": 42, "stage": 3}})
	_assert(not kernel.flora_genetics.validate_state(t_map7, kernel.db).is_empty(), "P1-03: Flower validator rejects forged seed_id even when def_id is valid")
	# P2-06: Sunny winter day with seasonal `soft_snow` scene_weather does NOT falsely mark `is_currently_raining()`!
	var sunny_winter_dk := -1
	for wd in range(20454, 20510): # Jan-Feb northern hemisphere winter
		if not IsleWeatherScript.is_precipitating(kernel.session.world_seed, wd, "north"):
			sunny_winter_dk = wd; break
	if sunny_winter_dk > 0:
		var saved_sim_utc: int = kernel.clock.sim_now_utc_override
		kernel.clock.sim_now_utc_override = sunny_winter_dk * 86400 + 43200 - kernel.clock.timezone_offset_sec
		var sl_stub := ValleySceneLoaderScript.new()
		sl_stub.scene_weather = "soft_snow"
		var prev_game: Variant = kernel.game
		var game_stub := Node.new()
		var stub_scr := GDScript.new()
		stub_scr.source_code = "extends Node\nvar scene_loader = null\nvar weather_system = null\n"
		stub_scr.reload()
		game_stub.set_script(stub_scr)
		game_stub.set("scene_loader", sl_stub)
		kernel.game = game_stub
		_assert(not kernel.is_currently_raining(), "P2-06: Sunny winter day with seasonal `soft_snow` returns is_currently_raining() == false")
		sl_stub.scene_weather = "rain_shower"
		_assert(kernel.is_currently_raining(), "P2-06: Active rain_shower override still returns is_currently_raining() == true")
		kernel.game = prev_game
		sl_stub.free()
		game_stub.free()
		kernel.clock.sim_now_utc_override = saved_sim_utc
	# P1-03d: Tampered cafe patron_days=50, total_cups_served=0, claimed_milestones=[]
	var bad_cf := IsleCafeScript.new()
	bad_cf.from_dict({"patron_days": 5.000001, "is_open": false, "building_cell": [-1, -1]})
	_assert(not bad_cf.validate_state().is_empty(), "Cafe strict int validator rejects near-integer float 5.000001")
	var bad_cf2 := IsleCafeScript.new()
	bad_cf2.from_dict({"is_open": true, "building_cell": [30, 30]})
	_assert(not bad_cf2.validate_state(IsleTileMapScript.new()).is_empty(), "Cafe bidirectional check catches open cafe missing `cafe_cabin` placement")
	var bad_cf3 := IsleCafeScript.new()
	bad_cf3.from_dict({"is_open": false, "building_cell": [-1, -1], "patron_days": 50, "total_cups_served": 0, "last_coffee_day_key": -1, "high_water_coffee_day_key": -1, "claimed_milestones": []})
	_assert(not bad_cf3.validate_state().is_empty(), "P1-03: Cafe validator rejects tampered patron_days=50 with 0 cups & empty milestones")

	# 8. AI Resident Gateway `observe` 8 M7 Public Keys + `water_crop` + P1-07 `target_changed` guard!
	var v_keys := kernel.villagers.roster.keys()
	var res_cid := String(v_keys[0]) if not v_keys.is_empty() else "starter_uchi"
	var obs := kernel.resident_gateway._handle_observe(res_cid)
	var isle_obs := obs.get("isle", {}) as Dictionary
	for obs_k in ["terraforming_unlocked", "terraforming_active", "cafe_open", "cafe_cell", "cafe_cameo_resident_id", "unwatered_flowers_count", "unwatered_crops_count", "nearest_unwatered_flora"]:
		_assert(isle_obs.has(obs_k), "AI Gateway observe exposes M7 key '%s'" % obs_k)
	var crop_c := _find_open_grass_cell(kernel.tile_map)
	kernel.farming.plant_crop_at("start_carrot", crop_c, kernel.tile_map, kernel.db, 777, cur_dk)
	var crop_c2 := _find_open_grass_cell(kernel.tile_map)
	kernel.farming.plant_crop_at("start_tomato", crop_c2, kernel.tile_map, kernel.db, 777, cur_dk)
	var wc_gw := kernel.resident_gateway._execute_resident_verb(res_cid, "water_crop", {"cx": crop_c.x, "cz": crop_c.y})
	var crop_after := kernel.tile_map.get_ground_placement_at(crop_c.x, crop_c.y)
	_assert(bool(wc_gw.get("ok", false)) and String(wc_gw.get("activity", "")) == "water_crop" and bool((crop_after.get("meta", {}) as Dictionary).get("watered_today", false)), "AI Gateway `water_crop` waters explicit crop atomically for resident")
	# P1-07: Remove crop_c and call water_crop on stale (crop_c) -> MUST return target_changed and NOT water crop_c2!
	kernel.tile_map.remove_placement(String(crop_after.get("id", "")))
	var wc_stale := kernel.resident_gateway._execute_resident_verb(res_cid, "water_crop", {"cx": crop_c.x, "cz": crop_c.y})
	var crop2_after := kernel.tile_map.get_ground_placement_at(crop_c2.x, crop_c2.y)
	_assert(not bool(wc_stale.get("ok", false)) and String(wc_stale.get("reason", "")) == "target_changed" and not bool((crop2_after.get("meta", {}) as Dictionary).get("watered_today", false)), "P1-07: Stale explicit coordinate returns `target_changed` without silently watering another crop")
	# Sterile Lily-of-the-Valley skipped by BOTH auto-target Gateway `water_flower` AND `flora_genetics.water_flower_area()`!
	var lily_only_map := IsleTileMapScript.new()
	for gx in range(20, 26):
		for gz in range(20, 26):
			lily_only_map.set_ground(gx, gz, IsleTileMapScript.Ground.GRASS)
			lily_only_map.set_height(gx, gz, 1)
	lily_only_map.add_placement({"id": "lily_auto_skip", "kind": "flower", "item_id": "flower_lily_of_valley", "cx": 22, "cz": 22, "w": 1, "h": 1, "blocking": false, "meta": {"stage": 3, "trample_immune": true}})
	var direct_lw := kernel.flora_genetics.water_flower_area(Vector2i(22, 22), lily_only_map, false, res_cid)
	var lily_after_w := lily_only_map.get_ground_placement_at(22, 22)
	_assert(not bool(direct_lw.get("ok", false)) and not (lily_after_w.get("meta", {}) as Dictionary).has("watered_today"), "water_flower_area strictly skips sterile Lily-of-the-Valley")
	var saved_tm_l := kernel.tile_map
	kernel.tile_map = lily_only_map
	var gw_auto_lily := kernel.resident_gateway._execute_resident_verb(res_cid, "water_flower", {})
	var gw_exp_lily := kernel.resident_gateway._execute_resident_verb(res_cid, "water_flower", {"cx": 22, "cz": 22})
	kernel.tile_map = saved_tm_l
	_assert(not bool(gw_auto_lily.get("ok", false)) and String(gw_auto_lily.get("reason", "")) == "no_unwatered_flower", "Auto-target Gateway `water_flower` skips sterile Lily-of-the-Valley (`no_unwatered_flower`)")
	_assert(not bool(gw_exp_lily.get("ok", false)) and String(gw_exp_lily.get("reason", "")) == "target_changed", "Explicit-coord Gateway `water_flower` rejects sterile Lily-of-the-Valley (`target_changed`)")
	# Legacy v6 `flower_windflower_yellow` backfills cleanly to authentic `flower_windflower_orange` (genes 020)!
	var wf_map := IsleTileMapScript.new()
	wf_map.add_placement({"id": "leg_wf", "kind": "flower", "def_id": "flower_windflower_yellow", "cx": 30, "cz": 30, "w": 1, "h": 1, "blocking": false, "meta": {"species": "windflower", "color": "yellow", "stage": 3}})
	kernel.flora_genetics.backfill_legacy_flowers(wf_map, kernel.db)
	var wf_out := wf_map.placements.get("leg_wf", {}) as Dictionary
	var wf_md := wf_out.get("meta", {}) as Dictionary
	_assert(String(wf_out.get("item_id", "")) == "flower_windflower_orange" and String(wf_out.get("def_id", "")) == "flower_windflower_orange" and String(wf_md.get("color", "")) == "orange" and int(wf_md.get("genes", -1)) == kernel.flora_genetics.pack_genes(0, 2, 0), "Legacy windflower_yellow migrates strictly to authentic windflower_orange (genes=020)")

	# 9. Tri-Resolution (1320x828, 800x500 & 540x360) Zero-Overflow Gate on `IsleCafeModal`!
	var cf_m := IsleCafeModalScript.new()
	cf_m.setup(kernel.db, kernel.cafe, kernel.wallet, kernel.pockets, null)
	root.add_child(cf_m)
	cf_m.set_anchors_preset(Control.PRESET_TOP_LEFT)
	cf_m.open_modal("dine_in")
	for vp_sz in [Vector2(1320, 828), Vector2(800, 500), Vector2(540, 360)]:
		cf_m.size = vp_sz
		cf_m._compute_layout()
		var pr: Rect2 = cf_m.get_panel_rect()
		_assert(pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= vp_sz.x and pr.end.y <= vp_sz.y, "IsleCafeModal zero overflow at %dx%d (rect=%s)" % [int(vp_sz.x), int(vp_sz.y), str(pr)])
	cf_m.queue_free()

	kernel.queue_free()
	_cleanup_dir(ProjectSettings.globalize_path(tmp_root))
	print("M7_GYROIDS_CAFE_CHECK_RESULT pass=%d fail=%d" % [_pass, _fail])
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
