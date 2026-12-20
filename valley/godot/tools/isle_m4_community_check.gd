extends SceneTree
## Headless Automated Verification Gate for MaiValley ACNH M4 (Community, Town Hall,
## Bridges & Inclines, Mystery Tours, AI-Native UGC S0-S7, Offline Autonomy & v1->v4 Migration).
## Covers ALL 5 Opus M4 Invariants + Dual-Res (1320x828 & 540x360) Zero-Overflow UI checks!

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleConstructionScript = preload("res://scripts/isle/facilities/isle_construction.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	call_deferred("_run_all")


func _ok(name_s: String, cond: bool, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % name_s)
	else:
		_failed += 1
		push_error("[FAIL] %s: %s" % [name_s, detail])
		print("[FAIL] %s: %s" % [name_s, detail])


func _find_slot(pockets: Variant, item_id: String) -> int:
	for i in range(pockets.slots.size()):
		var sd := pockets.get_slot(i) as Dictionary
		if String(sd.get("id", "")) == item_id:
			return i
	return -1


func _make_valid_lamp_args() -> Dictionary:
	return {
		"name": "松木小台灯",
		"place": "floor",
		"fp": [2, 2],
		"tags": ["light"],
		"blueprint": {
			"default_seed": 101,
			"primitives": [
				{"kind": "cylinder", "ramp": "wood_oak", "pos": [0.0, 0.08, 0.0], "size": [0.42, 0.16, 0.42]},
				{"kind": "cylinder", "ramp": "wood_cedar", "pos": [0.0, 0.56, 0.0], "size": [0.12, 0.80, 0.12]},
				{"kind": "chamfer_box", "ramp": "fabric_cream", "pos": [0.0, 1.08, 0.0], "size": [0.52, 0.36, 0.52]},
			],
			"declarative_lights": [
				{"pos": [0.0, 1.02, 0.0], "color": "#FFB866", "energy": 0.45, "range": 3.2}
			],
		},
	}


func _run_all() -> void:
	var save_root := "user://isle_m4_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var cat := ValleyCatalog.new()
	cat.load_all()

	# =========================================================================
	# 1. AI-Native Procedural UGC Pipeline S0-S7 & Opus Invariant #2
	# =========================================================================
	var good_args := _make_valid_lamp_args()
	var val_ok := IsleUgcValidatorScript.validate(cat, good_args)
	_ok("ugc_valid_lamp_passes_s0_to_s7", bool(val_ok.get("ok", false)), str(val_ok))
	_ok("ugc_valid_preview_zero_black_and_solid", int((val_ok.get("preview", {}) as Dictionary).get("pure_black_px", 99)) == 0 and int((val_ok.get("preview", {}) as Dictionary).get("solid_px", 0)) >= 24, str(val_ok.get("preview", {})))
	_ok("ugc_valid_tri_budget_le_3000", int(val_ok.get("triangle_count", 9999)) > 0 and int(val_ok.get("triangle_count", 9999)) <= 3000, str(val_ok))

	# Adversarial nested repeat DoS (depth<=8, 32*32*3 = 3072 > 2048 visits w/ when:false) must be rejected by S1 in < 5ms!
	var dos_args := {
		"name": "DoS炸弹",
		"place": "floor",
		"fp": [2, 2],
		"tags": [],
		"blueprint": {
			"primitives": [
				{
					"kind": "repeat_linear", "count": 32, "step": [0.1, 0, 0], "when": false,
					"children": [
						{
							"kind": "repeat_linear", "count": 32, "step": [0, 0.1, 0], "when": false,
							"children": [
								{"kind": "box", "ramp": "wood_oak", "pos": [0, 0.5, 0], "size": [0.5, 0.5, 0.5]},
								{"kind": "box", "ramp": "wood_cedar", "pos": [0, 0.7, 0], "size": [0.4, 0.4, 0.4]}
							]
						}
					]
				}
			]
		}
	}
	var t0_us := Time.get_ticks_usec()
	var val_dos := IsleUgcValidatorScript.validate(cat, dos_args)
	var dos_ms := float(Time.get_ticks_usec() - t0_us) / 1000.0
	_ok("ugc_nested_repeat_dos_rejected_under_5ms", not bool(val_dos.get("ok", true)) and String(val_dos.get("reason", "")) == "ugc_visit_budget" and dos_ms < 5.0, "ms=%.2f res=%s" % [dos_ms, str(val_dos)])

	# Bad ramp (outline forbidden)
	var bad_ramp := _make_valid_lamp_args()
	((bad_ramp["blueprint"] as Dictionary)["primitives"] as Array)[0]["ramp"] = "outline"
	var vr_ramp := IsleUgcValidatorScript.validate(cat, bad_ramp)
	_ok("ugc_outline_ramp_rejected_s2", not bool(vr_ramp.get("ok", true)) and String(vr_ramp.get("reason", "")) == "ugc_bad_ramp", str(vr_ramp))

	# Pure black light rejected
	var bad_light := _make_valid_lamp_args()
	((bad_light["blueprint"] as Dictionary)["declarative_lights"] as Array)[0]["color"] = "#050505"
	var vr_blk := IsleUgcValidatorScript.validate(cat, bad_light)
	_ok("ugc_dark_light_rejected_s3", not bool(vr_blk.get("ok", true)) and String(vr_blk.get("reason", "")) == "ugc_pure_black", str(vr_blk))

	# Tag contract rejected (seat without seat socket)
	var bad_tag := _make_valid_lamp_args()
	bad_tag["tags"] = ["light", "seat"]
	var vr_tag := IsleUgcValidatorScript.validate(cat, bad_tag)
	_ok("ugc_missing_seat_socket_rejected_s6", not bool(vr_tag.get("ok", true)) and String(vr_tag.get("reason", "")) == "ugc_tag_contract", str(vr_tag))

	# Out of bounds rejected (oversized chamfer_box width 4.5m > [2,2] footprint!)
	var bad_oob := _make_valid_lamp_args()
	((bad_oob["blueprint"] as Dictionary)["primitives"] as Array)[2]["size"] = [4.5, 0.5, 0.5]
	var vr_oob := IsleUgcValidatorScript.validate(cat, bad_oob)
	_ok("ugc_oob_rejected_s5", not bool(vr_oob.get("ok", true)) and String(vr_oob.get("reason", "")) == "ugc_out_of_bounds", str(vr_oob))

	# =========================================================================
	# 2. Boot Full Kernel (Persistent Disk Slot!) + UGC Gateway + Save/Reload + Quarantine
	# =========================================================================
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_r := k.boot(null, PackedStringArray(["--isle-slot=m4_main", "--isle-seed=20260404", "--isle-skip-onboarding", "--no-resident-gateway"]), save_root)
	_ok("kernel_m4_boot_ok", bool(boot_r.get("ok", false)), str(boot_r))
	k.ugc_registry.catalog = cat
	_ok("m4_starter_villagers_bootstrapped", k.villagers.get_villager_count() >= 2 and k.villagers.roster.has("starter_uchi") and k.villagers.roster.has("starter_jock"))
	_ok("m4_campsite_bootstrapped", bool(k.villagers.campsite.get("built", false)) and int(k.villagers.campsite.get("cx", -1)) >= 0)

	# Resident Gateway direct in-process UGC dry_run -> commit -> dedupe -> gift_player!
	var dry_args := _make_valid_lamp_args()
	dry_args["dry_run"] = true
	var dry_r := k.resident_gateway._execute_resident_verb("starter_uchi", "create_ugc_item", dry_args)
	_ok("gateway_ugc_dry_run_ok_no_state_mutated", bool(dry_r.get("ok", false)) and bool(dry_r.get("dry_run", false)) and k.ugc_registry.defs.is_empty(), str(dry_r))

	k.resident_gateway._active_req_id = "req_lamp_01"
	k.resident_gateway._active_req_epoch = 1
	var cr_r := k.resident_gateway._execute_resident_verb("starter_uchi", "create_ugc_item", _make_valid_lamp_args())
	var ugc_id := String(cr_r.get("item_id", ""))
	_ok("gateway_ugc_commit_created", bool(cr_r.get("ok", false)) and ugc_id.begins_with("ugc_") and not bool(cr_r.get("deduped", true)), str(cr_r))
	_ok("ugc_excluded_from_drop_pool_g5", not k.db.get_furniture_drop_pool().has(ugc_id))
	_ok("ugc_zero_sell_price_anti_mint", k.db.get_sell_price(ugc_id) == 0)

	# Dedupe by content-addressed ID
	k.resident_gateway._active_req_id = "req_lamp_02"
	var cr_dup := k.resident_gateway._execute_resident_verb("starter_uchi", "create_ugc_item", _make_valid_lamp_args())
	_ok("gateway_ugc_content_dedupe", bool(cr_dup.get("ok", false)) and String(cr_dup.get("item_id", "")) == ugc_id and bool(cr_dup.get("deduped", false)), str(cr_dup))

	# Gift UGC item from villager -> player pockets & verify zero bell sell quote
	k.resident_gateway._active_req_id = "req_gift_01"
	var g_r := k.resident_gateway._execute_resident_verb("starter_uchi", "gift_player", {"item_id": ugc_id, "note": "送你的手作松木小台灯"})
	_ok("gateway_gift_ugc_to_player_pockets", bool(g_r.get("ok", false)) and k.pockets.count_item(ugc_id) == 1, str(g_r))
	var ugc_slot := _find_slot(k.pockets, ugc_id)
	_ok("ugc_shop_sell_quote_is_zero", k.shop.quote_slot_sell(k.pockets.get_slot(ugc_slot), k.db, k.onboarding.native_fruit) == 0)

	# Verify receipt strips heavy preview payload (Opus §1.5)
	k.resident_gateway._record_receipt("starter_uchi", 1, "req_prev_test", "action.submit", "fp1", {"ok": true, "item_id": ugc_id, "preview": {"png_base64": "HEAVY"}})
	var rec_map: Dictionary = (k.resident_gateway._resident_receipts.get("starter_uchi", {}) as Dictionary).get("map", {}) as Dictionary
	var saved_rec: Dictionary = (rec_map.get("1::req_prev_test", {}) as Dictionary).get("result", {}) as Dictionary
	_ok("gateway_receipt_strips_preview", not saved_rec.has("preview"))

	# Reload fresh kernel on SAME disk slot -> verify UGC survives in pockets & DB (Opus G4)!
	var bp_hash := String((k.ugc_registry.defs[ugc_id] as Dictionary).get("bp_hash", ""))
	k.queue_free()
	await process_frame

	var k2 := IsleKernelScript.new()
	root.add_child(k2)
	var boot_r2 := k2.boot(null, PackedStringArray(["--isle-slot=m4_main", "--no-resident-gateway"]), save_root)
	_ok("kernel_reload_with_ugc_in_pockets_ok", bool(boot_r2.get("ok", false)) and not k2.session.read_only, str(boot_r2))
	_ok("ugc_item_survived_reload_in_pockets", k2.pockets.count_item(ugc_id) == 1 and k2.db.has_item(ugc_id))

	# Corrupt UGC side file -> reload must quarantine into crate stand-in WITHOUT dropping item!
	var blob_path := k2.save_store.ugc_blob_path("m4_main", bp_hash)
	var f_cor := FileAccess.open(blob_path, FileAccess.WRITE)
	if f_cor != null:
		f_cor.store_string("{\"corrupted\": true}")
		f_cor.close()
	k2.queue_free()
	await process_frame

	var k3 := IsleKernelScript.new()
	root.add_child(k3)
	var boot_r3 := k3.boot(null, PackedStringArray(["--isle-slot=m4_main", "--no-resident-gateway"]), save_root)
	_ok("corrupt_ugc_blob_quarantines_without_loss", bool(boot_r3.get("ok", false)) and k3.pockets.count_item(ugc_id) == 1 and String((k3.ugc_registry.defs[ugc_id] as Dictionary).get("status", "")) == "quarantined", str(k3.ugc_registry.defs.get(ugc_id, {})))

	# =========================================================================
	# 3. Bridges & Inclines Validation, Nav Sync & Opus Invariant #3
	# =========================================================================
	k3.wallet.add_abd_bells(900000)
	k3.wallet.add_pocket_bells(50000, false)
	var b_site := IsleConstructionScript.auto_find_bridge_site(k3.tile_map)
	_ok("auto_find_bridge_site_found", bool(b_site.get("ok", false)), str(b_site))
	var bcx := int(b_site["cx"]); var bcz := int(b_site["cz"]); var bdir := String(b_site["dir"]); var bspan := int(b_site["span"])

	var br_start := k3.session.commit_op("player", "test_bridge_start", func() -> Dictionary:
		return k3.construction.start_bridge_project("stone_bridge", bcx, bcz, bdir, bspan, k3.tile_map, k3.db)
	)
	_ok("bridge_project_started_with_donation_post", bool(br_start.get("ok", false)) and not k3.construction.active_project.is_empty(), str(br_start))

	var br_don_part := k3.session.commit_op("player", "test_bridge_donate_part", func() -> Dictionary:
		return k3.construction.donate_to_project(1000, k3.wallet, k3.nook_miles)
	)
	_ok("bridge_partial_donation_reports_remaining", bool(br_don_part.get("ok", false)) and int(br_don_part.get("remaining", 0)) == int(br_don_part.get("cost", 0)) - 1000 and not bool(br_don_part.get("funded", true)), str(br_don_part))

	# P1-09: Verify ALL 4 bridge bank anchor cells (including far bank!) are reserved during construction!
	var b_chk_anchors := IsleConstructionScript.validate_bridge_site(k3.tile_map, bcx, bcz, bdir, bspan)
	var proj_pids: Array = k3.construction.active_project.get("site_pids", []) as Array
	var far_anchor_blocked := true
	var b_dx := 1 if bdir == "east" else 0
	var b_dz := 0 if bdir == "east" else 1
	var end_a := Vector2i(bcx - b_dx, bcz - b_dz)
	var end_b := Vector2i(bcx + b_dx * bspan, bcz + b_dz * bspan)
	far_anchor_blocked = not k3.tile_map.add_placement({"id": "far_bank_blocker", "kind": "furniture", "item_id": "camp_cot", "cx": end_b.x, "cz": end_b.y, "w": 1, "h": 1, "blocking": true})
	_ok("p1_09_bridge_reserves_all_4_anchors_and_span", proj_pids.size() == 4 + bspan * 2 and far_anchor_blocked, "pids=%d far_blocked=%s" % [proj_pids.size(), str(far_anchor_blocked)])

	var br_don := k3.session.commit_op("player", "test_bridge_donate", func() -> Dictionary:
		return k3.construction.donate_to_project(200000, k3.wallet, k3.nook_miles)
	)
	_ok("bridge_project_fully_funded", bool(br_don.get("ok", false)) and bool(br_don.get("funded", false)) and int(br_don.get("remaining", -1)) == 0, str(br_don))

	# Real 05:00 day rollover completes funded bridge AND runs production tile_nav.patch_acres()!
	k3.clock.sim_now_utc_override = k3.clock.get_effective_utc_sec() + 86400
	var roll_br := k3.check_and_apply_day_rollover()
	_ok("bridge_completed_on_real_rollover_and_nav_synced", bool(roll_br.get("ok", false)) and k3.construction.built_bridges.size() == 1 and k3.tile_nav.built_revision == k3.tile_map.terrain_revision, str(roll_br))

	# A* across bridge in BOTH directions — AND real negative check when bridge is temporarily demolished!
	var path_ab := k3.tile_nav.find_path_cells(end_a, end_b)
	var path_ba := k3.tile_nav.find_path_cells(end_b, end_a)
	var cells_ab: Array = path_ab.get("cells", []) as Array
	var cells_ba: Array = path_ba.get("cells", []) as Array
	var bridge_c := Vector2i(bcx, bcz)
	var b_del_id := String(k3.construction.built_bridges[0]["id"])
	k3.tile_map.remove_bridge(b_del_id)
	k3.tile_nav.rebuild_all()
	var path_without_bridge := k3.tile_nav.find_path_cells(end_a, end_b)
	var still_crosses_deleted := bool(path_without_bridge.get("ok", false)) and (path_without_bridge.get("cells", []) as Array).has(bridge_c)
	k3.tile_map.add_bridge(b_del_id, bcx, bcz, bdir, bspan, "stone_bridge")
	k3.tile_nav.rebuild_all()
	_ok("astar_crosses_bridge_both_ways_and_blocks_without_bridge", bool(path_ab.get("ok", false)) and bool(path_ba.get("ok", false)) and cells_ab.has(bridge_c) and cells_ba.has(bridge_c) and (not still_crosses_deleted), "ab=%s ba=%s del=%s" % [str(path_ab.get("ok")), str(path_ba.get("ok")), str(still_crosses_deleted)])

	# P0-03: Dropping an item facing a bridge/ramp cell MUST NEVER delete items from pockets (assert add_item succeeded first)!
	var add_peach_r := k3.pockets.add_item("fruit_peach", 5)
	var pre_peach := k3.pockets.count_item("fruit_peach")
	var drop_br := k3.trees.drop_from_pocket(_find_slot(k3.pockets, "fruit_peach"), end_a, Vector2i(b_dx, b_dz))
	var post_peach := k3.pockets.count_item("fruit_peach")
	var landed_on_bridge := bool(drop_br.get("ok", false)) and (drop_br.get("cell", Vector2i(-1, -1)) as Vector2i) == bridge_c
	var ground_peach := int((k3.tile_map.get_ground_placement_at((drop_br.get("cell", Vector2i(-1, -1)) as Vector2i).x, (drop_br.get("cell", Vector2i(-1, -1)) as Vector2i).y)).get("qty", 0)) if bool(drop_br.get("ok", false)) else 0
	_ok("p0_03_drop_near_bridge_conserves_items", bool(add_peach_r.get("ok", false)) and pre_peach >= 5 and (not landed_on_bridge) and (post_peach + ground_peach == pre_peach), "add=%s drop=%s pre=%d post=%d ground=%d" % [str(add_peach_r), str(drop_br), pre_peach, post_peach, ground_peach])

	# Opus G3: add_placement on bridge cell must be REFUSED!
	_ok("placement_on_bridge_cell_refused_g3", not k3.tile_map.add_placement({"id": "illegal_bridge_prop", "kind": "furniture", "item_id": "camp_cot", "cx": bcx, "cz": bcz, "w": 1, "h": 1, "blocking": true}))

	# Incline: validate, fund, complete, check A* along axis AND reject side-climbing!
	var i_site := IsleConstructionScript.auto_find_incline_site(k3.tile_map)
	_ok("auto_find_incline_site_found", bool(i_site.get("ok", false)), str(i_site))
	var icx := int(i_site["cx"]); var icz := int(i_site["cz"]); var idir := String(i_site["dir"])
	k3.session.commit_op("player", "test_incline", func() -> Dictionary:
		var s := k3.construction.start_incline_project("brick_staircase", icx, icz, idir, k3.tile_map, k3.db)
		if not bool(s.get("ok", false)): return s
		k3.construction.donate_to_project(300000, k3.wallet, k3.nook_miles)
		return k3.construction.complete_funded_project(k3.tile_map)
	)
	k3.tile_nav.setup(k3.tile_map)
	_ok("incline_built_and_nav_synced", k3.construction.built_inclines.size() == 1 and k3.tile_nav.built_revision == k3.tile_map.terrain_revision)
	var i_step := Vector2i(0, -1) if idir == "north" else (Vector2i(0, 1) if idir == "south" else (Vector2i(1, 0) if idir == "east" else Vector2i(-1, 0)))
	var i_side := Vector2i(1, 0) if (idir == "north" or idir == "south") else Vector2i(0, 1)
	var rc_v := Vector2i(icx, icz)
	var foot_c := rc_v - i_step
	var top_c := rc_v + i_step
	_ok("nav_allows_climbing_incline_along_axis", k3.tile_nav.can_step_between_cells(k3.tile_map, foot_c, rc_v, false) == "walk" and k3.tile_nav.can_step_between_cells(k3.tile_map, rc_v, top_c, false) == "walk")
	# Check perpendicular side-entry onto ramp cell is REJECTED (Opus G3)!
	var side_outside := rc_v - i_side
	_ok("nav_rejects_side_entry_onto_ramp_g3", k3.tile_nav.can_step_between_cells(k3.tile_map, side_outside, rc_v, false) == "")
	_ok("placement_on_ramp_cell_refused_g3", not k3.tile_map.add_placement({"id": "illegal_ramp_prop", "kind": "furniture", "item_id": "camp_cot", "cx": icx, "cz": icz, "w": 1, "h": 1, "blocking": true}))

	# =========================================================================
	# 4. Town Hall, Island Tune/Flag & Bell Boom Integer Math (Opus Invariant #4)
	# =========================================================================
	k3.town_hall.stage = 1 # Upgraded Resident Services Hall
	var t_set := k3.town_hall.set_tune([3, 5, 7, 10, 8, 7, 5, 3, 5, 7, 8, 10, 7, 13, 14, 15])
	_ok("town_hall_tune_saved", bool(t_set.get("ok", false)) and k3.town_hall.tune[0] == 3)
	var flag_img := k3.town_hall.build_flag_image()
	var flag_black := 0
	for fy in range(16):
		for fx in range(16):
			var c_px := flag_img.get_pixel(fx, fy)
			if c_px.r8 == 0 and c_px.g8 == 0 and c_px.b8 == 0:
				flag_black += 1
	_ok("town_hall_flag_zero_pure_black", flag_black == 0)

	# Enact Bell Boom -> pending until next 05:00 rollover!
	var cur_dk := k3.clock.get_current_day_key()
	var ord_r := k3.town_hall.enact_ordinance("bell_boom", cur_dk, k3.wallet, k3.nook_miles, false)
	_ok("bell_boom_scheduled_for_next_day", bool(ord_r.get("ok", false)) and k3.town_hall.active_ordinance == "" and k3.town_hall.pending_ordinance == "bell_boom")
	_ok("bell_boom_not_active_before_rollover", k3.shop.effective_buy_price(101) == 101)
	k3.town_hall.on_day_rollover(cur_dk + 1, 3, 1)
	_ok("bell_boom_active_after_rollover", k3.town_hall.active_ordinance == "bell_boom")
	_ok("bell_boom_exact_integer_buy_ceil", k3.shop.effective_buy_price(101) == 122 and k3.shop.effective_buy_price(100) == 120)
	_ok("bell_boom_exact_integer_sell_floor", k3.town_hall.apply_sell_unit_price(101) == 121 and k3.town_hall.apply_sell_unit_price(100) == 120 and k3.shop.quote_slot_sell({"id": "fruit_apple", "qty": 1}, k3.db, "fruit_apple") == 120)

	# Early Bird & Night Owl live store hours
	k3.town_hall.active_ordinance = "early_bird"
	_ok("ordinance_early_bird_hours_07_to_22", k3.shop.is_store_open_now(7) and not k3.shop.is_store_open_now(22))
	k3.town_hall.active_ordinance = "night_owl"
	_ok("ordinance_night_owl_hours_08_to_23", not k3.shop.is_store_open_now(7) and k3.shop.is_store_open_now(22) and not k3.shop.is_store_open_now(23))
	k3.town_hall.active_ordinance = ""

	# =========================================================================
	# 5. Villager 0-255 Friendship, Gift Wrap +1, Framed Photo RNG & Full-Pocket Mail
	# =========================================================================
	var talk1 := k3.villagers.talk_to_villager("starter_uchi", cur_dk, k3.db, 101, k3.nook_miles)
	var talk2 := k3.villagers.talk_to_villager("starter_uchi", cur_dk, k3.db, 101, k3.nook_miles)
	_ok("villager_talk_daily_plus_1_only_once", int(talk1.get("pts_added", 0)) == 1 and int(talk2.get("pts_added", 0)) == 0 and int(talk2.get("friendship", 0)) == 26)

	# Gift blocked below friendship 30!
	k3.pockets.add_item("furn_wooden_table", 1)
	var low_gift := k3.villagers.give_gift("starter_uchi", _find_slot(k3.pockets, "furn_wooden_table"), false, cur_dk, k3.pockets, k3.wallet, k3.db, k3.onboarding.native_fruit, 101, k3.mailbox)
	_ok("villager_gift_locked_below_30", not bool(low_gift.get("ok", true)) and String(low_gift.get("reason", "")) == "friendship_too_low", str(low_gift))

	# Raise to 35 + give wrapped furniture (+3 + 1 wrap = +4 -> 39)!
	(k3.villagers.roster["starter_uchi"] as Dictionary)["friendship"] = 35
	k3.pockets.add_item("wrapping_paper", 2)
	var wrap_gift := k3.villagers.give_gift("starter_uchi", _find_slot(k3.pockets, "furn_wooden_table"), true, cur_dk, k3.pockets, k3.wallet, k3.db, k3.onboarding.native_fruit, 101, k3.mailbox)
	_ok("villager_wrapped_furniture_gives_plus_4", bool(wrap_gift.get("ok", false)) and int(wrap_gift.get("delta_pts", 0)) == 4 and int(wrap_gift.get("friendship", 0)) == 39, str(wrap_gift))

	# Second gift same day rejected
	k3.pockets.add_item("fruit_apple", 1)
	var dup_gift := k3.villagers.give_gift("starter_uchi", _find_slot(k3.pockets, "fruit_apple"), false, cur_dk, k3.pockets, k3.wallet, k3.db, k3.onboarding.native_fruit, 101, k3.mailbox)
	_ok("villager_one_gift_per_day_enforced", not bool(dup_gift.get("ok", true)) and String(dup_gift.get("reason", "")) == "already_gifted_today", str(dup_gift))

	# Framed Photo RNG at friendship 255 with >=750 Bell gift (test deterministic seed sweep until hit + full-pocket mail!)
	(k3.villagers.roster["starter_uchi"] as Dictionary)["friendship"] = 255
	var got_photo := false
	for trial_d in range(1, 80):
		(k3.villagers.roster["starter_uchi"] as Dictionary)["last_gift_day"] = -1
		(k3.villagers.roster["starter_uchi"] as Dictionary)["photo_given"] = false
		# Use an expensive fish (>= 750 Bells, e.g. fish_oarfish = 9000 Bells!)
		k3.pockets.add_item("fish_oarfish", 1)
		var g_ph := k3.villagers.give_gift("starter_uchi", _find_slot(k3.pockets, "fish_oarfish"), false, cur_dk + trial_d, k3.pockets, k3.wallet, k3.db, k3.onboarding.native_fruit, 20260404, k3.mailbox)
		if bool(g_ph.get("got_photo", false)):
			got_photo = true
			break
	_ok("villager_framed_photo_awarded_at_max_friendship", got_photo and k3.pockets.count_item("photo_starter_uchi") >= 1)

	# Buy housing plot + recruit villager + verify 3D house entry!
	var pl_r := k3.villagers.buy_housing_plot(k3.tile_map, k3.wallet)
	_ok("buy_housing_plot_ok", bool(pl_r.get("ok", false)) and k3.villagers.has_empty_plot(), str(pl_r))
	var rec_r := k3.villagers.recruit_villager("vil_maisui", k3.db, k3.tile_map, cur_dk, true)
	_ok("recruit_villager_moves_in", bool(rec_r.get("ok", false)) and k3.villagers.roster.has("vil_maisui") and k3.villagers.get_villager_count() == 3, str(rec_r))
	k3._on_visit_villager_house("vil_maisui")
	_ok("enter_villager_house_3d_interior_ok", k3.interior_stage.is_active and k3.interior_stage.site_id == "villager:vil_maisui")
	k3.exit_interior()

	# =========================================================================
	# 6. Mystery Island Tour + write_fence + Bit-Exact Main Island Checksum (Opus #1)
	# =========================================================================
	k3.pockets.add_item("nook_miles_ticket", 1)
	var pre_tour_cs := IsleSaveScript.canonical_checksum(k3.tile_map.export_state())
	var dep_r := k3.depart_mystery_tour("money_rock_isle")
	_ok("mystery_tour_depart_consumes_ticket_and_fences_main", bool(dep_r.get("ok", false)) and k3.mystery_tour.is_active and k3.tile_map.write_fence and k3.pockets.count_item("nook_miles_ticket") == 0, str(dep_r))
	_ok("mystery_tour_session_not_ephemeral_g11", not k3.session.is_ephemeral_scene)
	_ok("main_tile_map_write_fence_blocks_mutations", not k3.tile_map.add_placement({"id": "fenced_bad", "kind": "weed", "cx": 50, "cz": 50, "w": 1, "h": 1, "blocking": false}))
	_ok("rollover_deferred_during_tour", bool(k3.check_and_apply_day_rollover().get("deferred_on_tour", false)))
	# Agent gift_player blocked while player away!
	var away_r := k3.resident_gateway._execute_resident_verb("starter_uchi", "gift_player", {"item_id": "fruit_apple"})
	_ok("gateway_blocks_player_targeted_verb_while_away", not bool(away_r.get("ok", true)) and String(away_r.get("reason", "")) == "player_away", str(away_r))
	var ret_r := k3.return_from_mystery_tour()
	var post_tour_cs := IsleSaveScript.canonical_checksum(k3.tile_map.export_state())
	_ok("mystery_tour_return_bit_exact_main_island", bool(ret_r.get("ok", false)) and bool(ret_r.get("main_island_intact", false)) and not k3.tile_map.write_fence and pre_tour_cs == post_tour_cs)

	# =========================================================================
	# 7. Offline Autonomy control_gen & Lease Handoff (Opus Invariant #5)
	# =========================================================================
	var c_auto := k3.autonomy.claim("starter_uchi", "autonomy")
	var g_auto := int(c_auto["gen"])
	var g_agent := k3.autonomy.on_agent_lease_acquired("starter_uchi", "lease_1")
	_ok("autonomy_agent_preempts_autonomy_and_bumps_gen", g_agent > g_auto and not k3.autonomy.is_gen_current("starter_uchi", g_auto) and k3.autonomy.get_owner("starter_uchi") == "agent")
	var c_fail_auto := k3.autonomy.claim("starter_uchi", "autonomy")
	_ok("autonomy_cannot_preempt_active_agent", not bool(c_fail_auto.get("ok", true)))
	var c_player := k3.autonomy.claim("starter_uchi", "player")
	_ok("player_preempts_agent", bool(c_player.get("ok", false)) and k3.autonomy.get_owner("starter_uchi") == "player")
	# P1-08: Releasing player while active agent lease_1 still holds MUST fall back to agent (NOT autonomy!)
	k3.autonomy.release("starter_uchi", "player", int(c_player["gen"]), 14, cur_dk, 101, k3.tile_map)
	_ok("p1_08_player_release_falls_back_to_live_agent", k3.autonomy.get_owner("starter_uchi") == "agent")
	# Stale lease_id cannot end live lease_1!
	_ok("p1_08_stale_lease_release_rejected", not k3.autonomy.on_agent_lease_ended("starter_uchi", 14, cur_dk, 101, k3.tile_map, "stale_lease_0") and k3.autonomy.get_owner("starter_uchi") == "agent")
	# Ending real lease_1 restores autonomy & replans for current clock hour!
	k3.autonomy.on_agent_lease_ended("starter_uchi", 14, cur_dk, 101, k3.tile_map, "lease_1")
	_ok("autonomy_resumes_and_replans_for_current_hour", k3.autonomy.get_owner("starter_uchi") == "autonomy" and int((k3.autonomy.plans["starter_uchi"] as Dictionary).get("slot_hour", -1)) == 14)

	# =========================================================================
	# 7b. Astra Security & Regression Hardening Suite (P0-01..P0-New, P1-01..P1-12, P2)
	# =========================================================================
	# P0-01: group/items outline, inline repeat DoS, keystone_ramp outline, expression ramp, & glass-only slot mismatch!
	var bad_items_bp := {"primitives": [{"kind": "group", "items": [{"kind": "chamfer_box", "ramp": "outline", "pos": [0, 0.2, 0], "size": [0.4, 0.4, 0.4]}]}]}
	var r_bad_items := IsleUgcValidatorScript.validate(cat, {"name": "非法色带", "place": "floor", "fp": [2, 2], "tags": [], "blueprint": bad_items_bp})
	_ok("p0_01_group_items_outline_ramp_rejected", not bool(r_bad_items.get("ok", true)) and String(r_bad_items.get("reason", "")) == "ugc_bad_ramp", str(r_bad_items))
	var bad_inline_dos := {"primitives": [{"kind": "repeat_linear", "count": 20, "items": [{"kind": "chamfer_box", "ramp": "wood_oak", "repeat_linear": {"count": 20, "span": 1.0}, "pos": [0, 0.2, 0], "size": [0.1, 0.1, 0.1]}]}]}
	var r_inline_dos := IsleUgcValidatorScript.validate(cat, {"name": "内联压测", "place": "floor", "fp": [2, 2], "tags": [], "blueprint": bad_inline_dos})
	_ok("p0_01_inline_repeat_dos_rejected", not bool(r_inline_dos.get("ok", true)) and String(r_inline_dos.get("reason", "")) == "ugc_visit_budget", str(r_inline_dos))
	var bad_keystone_bp := {"primitives": [{"kind": "arch", "ramp": "wood_oak", "keystone": true, "keystone_ramp": "outline", "pos": [0, 0.5, 0], "size": [0.8, 0.8, 0.3]}]}
	var r_bad_ks := IsleUgcValidatorScript.validate(cat, {"name": "非法拱心石", "place": "floor", "fp": [2, 2], "tags": [], "blueprint": bad_keystone_bp})
	_ok("p0_01_arch_keystone_outline_ramp_rejected", not bool(r_bad_ks.get("ok", true)) and String(r_bad_ks.get("reason", "")) == "ugc_bad_ramp", str(r_bad_ks))
	var bad_expr_bp := {"primitives": [{"kind": "chamfer_box", "ramp": "$secret", "pos": [0, 0.2, 0], "size": [0.4, 0.4, 0.4]}]}
	var r_bad_expr := IsleUgcValidatorScript.validate(cat, {"name": "表达式色带", "place": "floor", "fp": [2, 2], "tags": [], "blueprint": bad_expr_bp})
	var bad_glass_bp := {"primitives": [{"kind": "chamfer_box", "ramp": "window_day", "slot": "solid", "pos": [0, 0.2, 0], "size": [0.4, 0.4, 0.4]}]}
	var r_bad_glass := IsleUgcValidatorScript.validate(cat, {"name": "错槽玻璃", "place": "floor", "fp": [2, 2], "tags": [], "blueprint": bad_glass_bp})
	var ok_glass_bp := {"primitives": [{"kind": "chamfer_box", "ramp": "window_day", "slot": "glass", "pos": [0, 0.2, 0], "size": [0.4, 0.4, 0.4]}]}
	var r_ok_glass := IsleUgcValidatorScript.validate(cat, {"name": "合规玻璃", "place": "floor", "fp": [2, 2], "tags": [], "blueprint": ok_glass_bp})
	var upper_glass_bp := {"primitives": [{"kind": "chamfer_box", "ramp": "window_day", "slot": "GLASS", "pos": [0, 0.2, 0], "size": [0.4, 0.4, 0.4]}]}
	var r_upper_glass := IsleUgcValidatorScript.validate(cat, {"name": "大写玻璃槽", "place": "floor", "fp": [2, 2], "tags": [], "blueprint": upper_glass_bp})
	var canon_slot := String((((r_upper_glass.get("bp", {}) as Dictionary).get("primitives", [{}]) as Array)[0] as Dictionary).get("slot", "")) if bool(r_upper_glass.get("ok", false)) else ""
	_ok("p0_01_expr_and_real_window_day_glass_slot_contract", (not bool(r_bad_expr.get("ok", true))) and String(r_bad_expr.get("reason", "")) == "ugc_bad_ramp" and (not bool(r_bad_glass.get("ok", true))) and String(r_bad_glass.get("reason", "")) == "ugc_bad_ramp" and bool(r_ok_glass.get("ok", false)) and bool(r_upper_glass.get("ok", false)) and canon_slot == "glass", "bad=%s ok=%s up=%s slot=%s" % [str(r_bad_glass.get("reason")), str(r_ok_glass.get("ok")), str(r_upper_glass.get("ok")), canon_slot])

	# P0-02: Money tree shake strictly refused when tile_map.write_fence is set (assert tree created first)!
	var mt_cell := Vector2i(42, 42)
	for try_x in range(40, 50):
		if k3.tile_map.get_any_placement_at(try_x, 42).is_empty() and k3.tile_map.get_ground(try_x, 42) == IsleTileMapScript.Ground.GRASS:
			mt_cell = Vector2i(try_x, 42); break
	var mt_added := k3.tile_map.add_placement({"id": "test_mt_fence", "kind": "money_tree", "bags_left": 3, "bag_value": 1000, "cx": mt_cell.x, "cz": mt_cell.y, "w": 1, "h": 1, "blocking": true})
	k3.tile_map.write_fence = true
	var b_before_mt := k3.wallet.pocket_bells + k3.wallet.abd_bells
	var mt_fenced := k3.rocks_dig.shake_money_tree("test_mt_fence", k3.tile_map, k3.wallet)
	k3.tile_map.write_fence = false
	_ok("p0_02_write_fence_blocks_money_tree_exploit", mt_added and (not bool(mt_fenced.get("ok", true))) and String(mt_fenced.get("reason", "")) == "map_write_fenced" and (k3.wallet.pocket_bells + k3.wallet.abd_bells == b_before_mt), str(mt_fenced))

	# P1-01 + P1-02 + P0-02 + P0-New: Tour save-fail conservation, tour_map rollback conservation, bottle pickup, duplicate recruit block, money rock flag!
	# Free plenty of pocket slots so tour items/bottle/shovel/gifts have guaranteed room!
	for f_idx in range(k3.pockets.slots.size()):
		var fsd := k3.pockets.get_slot(f_idx)
		var fiid := String(fsd.get("id", ""))
		if not fiid.is_empty() and not fiid.begins_with("ugc_") and fiid != "tool_shovel":
			k3.pockets.remove_slot(f_idx, int(fsd.get("qty", 1)))
		if k3.pockets.count_free_slots() >= 8:
			break
	k3.pockets.add_item("nook_miles_ticket", 2)
	var pre_tix := k3.pockets.count_item("nook_miles_ticket")
	k3.session.store._test_fail_before_rename = true
	var dep_fail := k3.depart_mystery_tour("money_rock_isle")
	k3.session.store._test_fail_before_rename = false
	_ok("p1_02_tour_depart_save_fail_zero_runtime_leak", (not bool(dep_fail.get("ok", true))) and String(dep_fail.get("reason", "")) == "tmp_verify_failed" and k3.pockets.count_item("nook_miles_ticket") == pre_tix and (not k3.mystery_tour.is_active) and (not k3.tile_map.write_fence), str(dep_fail))

	k3.villagers.buy_housing_plot(k3.tile_map, k3.wallet)
	k3.villagers.buy_housing_plot(k3.tile_map, k3.wallet)
	var dep_ok2 := k3.depart_mystery_tour("money_rock_isle")
	var tmap_live := k3.mystery_tour.tour_map
	# P0-New: Fault-injected drop on Mystery Island MUST roll back BOTH pockets AND tour_map (zero item dupe/loss)!
	var add_tp := k3.pockets.add_item("fruit_peach", 5)
	var pre_tp := k3.pockets.count_item("fruit_peach")
	var tp_slot := _find_slot(k3.pockets, "fruit_peach")
	var drop_c_t := Vector2i(56, 60)
	var pre_tmap_count := tmap_live.placements.size()
	k3.session.store._test_fail_before_rename = true
	var t_drop_fail := k3.session.commit_op("player", "tour_drop_fault", func() -> Dictionary:
		return k3.trees.drop_from_pocket(tp_slot, drop_c_t, Vector2i(0, -1))
	)
	k3.session.store._test_fail_before_rename = false
	_ok("p0_new_tour_map_tx_rollback_conserves_items", bool(add_tp.get("ok", false)) and (not bool(t_drop_fail.get("ok", true))) and String(t_drop_fail.get("reason", "")) == "tmp_verify_failed" and k3.pockets.count_item("fruit_peach") == pre_tp and tmap_live.placements.size() == pre_tmap_count, "reason=%s pre=%d post=%d tmap=%d/%d" % [String(t_drop_fail.get("reason", "")), pre_tp, k3.pockets.count_item("fruit_peach"), tmap_live.placements.size(), pre_tmap_count])

	# P0-02: On tour, clicking tour bottle resolves & picks up cleanly; home plaza, keyboard balloon, & phone roster house/gift are ALL blocked!
	var bottle_pid := ""
	var bottle_cell := Vector2i(-1, -1)
	for tk in tmap_live.placements.keys():
		var td := tmap_live.placements[tk] as Dictionary
		if String(td.get("kind", "")) == "message_bottle":
			bottle_pid = String(tk); bottle_cell = Vector2i(int(td["cx"]), int(td["cz"])); break
	var b_acts := k3.resolve_world_actions({"ok": true, "pos": tmap_live.cell_center_world(bottle_cell.x, bottle_cell.y), "cell": bottle_cell})
	var b_has_pickup := false
	for ba in b_acts:
		if String((ba as Dictionary).get("kind", "")) == "pickup_bottle": b_has_pickup = true
	var po_main := k3.tile_map.get_plaza_origin()
	var home_atm_acts := k3.resolve_world_actions({"ok": true, "pos": tmap_live.cell_center_world(po_main.x + 1, po_main.y + 1), "cell": Vector2i(po_main.x + 1, po_main.y + 1)})
	var leaked_atm := false
	for ha in home_atm_acts:
		if String((ha as Dictionary).get("kind", "")) == "nook_stop": leaked_atm = true
	var pb_tour := k3.session.commit_op("player", "tour_pickup_bottle", func() -> Dictionary:
		return k3.sky_gifts.pickup_bottle(bottle_pid, k3._active_outdoor_map(), k3.pockets)
	)
	# Keyboard balloon & phone roster visit/gift MUST be blocked while on Mystery Island!
	k3.sky_gifts.balloon_active = true
	k3.sky_gifts.balloon_cell_f = Vector2(56.0, 65.0)
	k3.pockets.add_item("tool_slingshot", 1)
	k3.pockets.equip_slot(_find_slot(k3.pockets, "tool_slingshot"))
	k3._update_context_prompt(Vector2i(56, 65))
	var kb_no_balloon := String(k3._last_context_target.get("kind", "")) != "shoot_balloon"
	var pre_pop := k3.sky_gifts.balloons_popped
	k3._last_context_target = {"kind": "shoot_balloon"}
	k3._on_world_interact()
	var balloon_unpopped := (k3.sky_gifts.balloons_popped == pre_pop and k3.sky_gifts.balloon_active)
	k3.sky_gifts.balloon_active = false
	k3._on_visit_villager_house("starter_uchi")
	var visit_blocked := (k3.interior_stage == null or not k3.interior_stage.is_active)
	k3.ui_root.open_gift_picker("starter_uchi", "朝霞")
	var gift_ui_blocked = not k3.ui_root.gift_picker_modal.is_open
	_ok("p0_02_tour_resolves_tour_map_and_blocks_home_facilities", b_has_pickup and (not leaked_atm) and bool(pb_tour.get("ok", false)) and kb_no_balloon and balloon_unpopped and visit_blocked and gift_ui_blocked, "has_b=%s leak=%s pb=%s kbb=%s pop=%s vis=%s gft=%s" % [str(b_has_pickup), str(leaked_atm), str(pb_tour.get("ok")), str(kb_no_balloon), str(balloon_unpopped), str(visit_blocked), str(gift_ui_blocked)])

	# P1-07: Money Rock Isle tour rocks honor money_rock flag!
	var t_rock_pid := ""
	for tk2 in tmap_live.placements.keys():
		var td2 := tmap_live.placements[tk2] as Dictionary
		if String(td2.get("kind", "")) == "rock" and bool(td2.get("money_rock", false)):
			t_rock_pid = String(tk2); break
	var sh_sl := _find_slot(k3.pockets, "tool_shovel")
	if sh_sl < 0:
		k3.pockets.add_item("tool_shovel", 1); sh_sl = _find_slot(k3.pockets, "tool_shovel")
	k3.pockets.equip_slot(sh_sl)
	k3.stamina.current = 0
	var tr_hit := k3.rocks_dig.hit_rock(t_rock_pid, tmap_live, k3.pockets, k3.stamina, k3.trees, k3.wallet, k3.db, k3.nook_miles, 50000, k3.session.world_seed)
	_ok("p1_07_money_rock_isle_pays_bells_via_flag", (not t_rock_pid.is_empty()) and bool(tr_hit.get("ok", false)) and bool(tr_hit.get("is_money_rock", false)), str(tr_hit))

	# P1-01: Duplicate tour recruitment of same villager blocked; return settles house cleanly via s_res!
	var rec_vid := String(dep_ok2.get("recruit_vid", "vil_migan"))
	if rec_vid.is_empty(): rec_vid = "vil_migan"
	var rec1 := k3.session.commit_op("player", "rec_1", func() -> Dictionary:
		return k3.villagers.recruit_villager(rec_vid, k3.db, k3.tile_map, cur_dk, false)
	)
	var rec2 := k3.session.commit_op("player", "rec_2", func() -> Dictionary:
		return k3.villagers.recruit_villager(rec_vid, k3.db, k3.tile_map, cur_dk, false)
	)
	var ret_ok2 := k3.return_from_mystery_tour()
	var settled_arr: Array = ret_ok2.get("settled_recruits", []) as Array
	_ok("p1_01_tour_recruit_dedup_and_builds_real_house_on_return", bool(rec1.get("ok", false)) and (not bool(rec2.get("ok", true))) and String(rec2.get("reason", "")) == "already_recruited_pending" and bool(ret_ok2.get("ok", false)) and settled_arr.has(rec_vid) and k3.villagers.roster.has(rec_vid) and k3.tile_map.placements.has("vhouse_%s" % rec_vid), "r2=%s ret=%s" % [str(rec2), str(ret_ok2)])

	# P1-07: Negative AI donation rejected, daily budget enforced w/ exact deduction, AND fenced cancel fails safely!
	var b_site2 := IsleConstructionScript.auto_find_bridge_site(k3.tile_map)
	_ok("p1_07_second_bridge_site_found", bool(b_site2.get("ok", false)), str(b_site2))
	var start2 := k3.construction.start_bridge_project("log_bridge", int(b_site2["cx"]), int(b_site2["cz"]), String(b_site2["dir"]), int(b_site2["span"]), k3.tile_map, k3.db)
	var neg_don := k3.resident_gateway._execute_resident_verb("starter_uchi", "donate_project", {"bells": -500})
	_ok("p1_07_negative_ai_donation_rejected", bool(start2.get("ok", false)) and (not bool(neg_don.get("ok", true))), str(neg_don))
	var ok_don := k3.resident_gateway._execute_resident_verb("starter_uchi", "donate_project", {"bells": 1500})
	var over_don := k3.resident_gateway._execute_resident_verb("starter_uchi", "donate_project", {"bells": 600})
	_ok("p1_07_ai_daily_donation_budget_enforced", bool(ok_don.get("ok", false)) and int(ok_don.get("donated_added", 0)) == 1500 and int(ok_don.get("budget_remaining", -1)) == 500 and (not bool(over_don.get("ok", true))), "ok=%s over=%s" % [str(ok_don), str(over_don)])
	k3.tile_map.write_fence = true
	var cancel_fenced := k3.construction.cancel_active_project(k3.tile_map)
	k3.tile_map.write_fence = false
	var cancel_ok := k3.construction.cancel_active_project(k3.tile_map)
	_ok("p0_02_fenced_cancel_project_rejected_and_preserved", (not bool(cancel_fenced.get("ok", true))) and String(cancel_fenced.get("reason", "")) == "map_write_fenced" and bool(cancel_ok.get("ok", false)) and k3.construction.active_project.is_empty())

	# P1-07 + P1-11: water_flower uses meta.watered_today, resets next day, & Beautiful Island auto-waters!
	var fl_cell := Vector2i(43, 43)
	for fx_i in range(40, 52):
		if k3.tile_map.get_any_placement_at(fx_i, 43).is_empty() and k3.tile_map.get_ground(fx_i, 43) == IsleTileMapScript.Ground.GRASS:
			fl_cell = Vector2i(fx_i, 43); break
	var red_cos_g := k3.flora_genetics.get_seed_genes_u8("cosmos", "red", k3.db)
	k3.tile_map.add_placement({"id": "test_fl_01", "kind": "flower", "item_id": "flower_cosmos_red", "cx": fl_cell.x, "cz": fl_cell.y, "w": 1, "h": 1, "blocking": false, "meta": {"species": "cosmos", "color": "red", "genes": red_cos_g, "stage": 3, "watered_today": false, "waterers": [], "visitor_water_count": 0}})
	var wf_r := k3.resident_gateway._execute_resident_verb("starter_uchi", "water_flower", {"__req_ctx": {"request_id": "wf_req_1", "epoch": 1}})
	var wf_pid := String(wf_r.get("flower_pid", ""))
	var wf_set := bool(((k3.tile_map.placements.get(wf_pid, {}) as Dictionary).get("meta", {}) as Dictionary).get("watered_today", false))
	var wf_rep := k3.resident_gateway._execute_resident_verb("starter_uchi", "water_flower", {"__req_ctx": {"request_id": "wf_req_1", "epoch": 1}})
	_ok("p1_06_07_water_flower_uses_meta_and_replays_cleanly", bool(wf_r.get("ok", false)) and wf_set and bool(wf_rep.get("ok", false)) and bool(wf_rep.get("replayed", false)) and String(wf_rep.get("flower_pid", "")) == wf_pid, "r=%s rep=%s" % [str(wf_r), str(wf_rep)])

	# P1-08: Real Gift Picker UI lifecycle holds player > agent priority across open -> stay -> close!
	k3.autonomy.on_agent_lease_acquired("starter_uchi", "agent_live_lease_9")
	k3.ui_root.open_gift_picker("starter_uchi", "朝霞")
	var blocked_while_picker_open := k3.resident_gateway._execute_resident_verb("starter_uchi", "say", {"text": "hello"})
	k3.ui_root.gift_picker_modal.close_modal()
	var fallback_owner := k3.autonomy.get_owner("starter_uchi")
	var after_release_ok := k3.resident_gateway._execute_resident_verb("starter_uchi", "say", {"text": "hello again"})
	k3.autonomy.on_agent_lease_ended("starter_uchi", 10, cur_dk, k3.session.world_seed, k3.tile_map, "agent_live_lease_9")
	_ok("p1_08_live_player_priority_blocks_agent_then_falls_back", (not bool(blocked_while_picker_open.get("ok", true))) and String(blocked_while_picker_open.get("reason", "")) == "player_priority_active" and fallback_owner == "agent" and bool(after_release_ok.get("ok", false)))

	# P1-03: Distinct pure-Chinese UGC names produce distinct item_ids & ALWAYS deliver to villager inventory!
	var stool_bp := {"primitives": [{"kind": "chamfer_box", "ramp": "wood_oak", "pos": [0.0, 0.25, 0.0], "size": [0.46, 0.50, 0.46]}]}
	var ugc_zh1 := k3.resident_gateway._execute_resident_verb("starter_jock", "create_ugc_item", {"name": "木质圆凳", "place": "floor", "fp": [2, 2], "tags": ["storage_decor"], "blueprint": stool_bp, "__req_ctx": {"request_id": "zh_u1", "epoch": 1}})
	var ugc_zh2 := k3.resident_gateway._execute_resident_verb("starter_jock", "create_ugc_item", {"name": "星海方凳", "place": "floor", "fp": [2, 2], "tags": ["storage_decor"], "blueprint": stool_bp, "__req_ctx": {"request_id": "zh_u2", "epoch": 1}})
	var ugc_zh_dup := k3.resident_gateway._execute_resident_verb("starter_jock", "create_ugc_item", {"name": "木质圆凳", "place": "floor", "fp": [2, 2], "tags": ["storage_decor"], "blueprint": stool_bp, "__req_ctx": {"request_id": "zh_u3", "epoch": 1}})
	var jock_inv_sz := ((k3.villagers.roster["starter_jock"] as Dictionary).get("inventory", []) as Array).size()
	_ok("p1_03_distinct_chinese_ugc_ids_and_delivery_guaranteed", bool(ugc_zh1.get("ok", false)) and bool(ugc_zh2.get("ok", false)) and bool(ugc_zh_dup.get("ok", false)) and String(ugc_zh1["item_id"]) != String(ugc_zh2["item_id"]) and jock_inv_sz >= 3, "inv=%d u1=%s u2=%s" % [jock_inv_sz, str(ugc_zh1.get("item_id")), str(ugc_zh2.get("item_id"))])

	# P1-10: IsleMotor rejects sideways ramp entry just like A*!
	var motor_test := preload("res://scripts/isle/player/isle_motor.gd").new()
	var ramp_world := k3.tile_map.cell_center_world(rc_v.x, rc_v.y)
	_ok("p1_10_motor_rejects_sideways_ramp_entry", not motor_test._is_point_walkable_from(k3.tile_map, side_outside, ramp_world.x, ramp_world.z))

	# P1-11: Duplicate pending ordinance no double-charge, Early Bird/Night Owl sell_slots & Beautiful Island auto-watering!
	var pre_dup_ord_b := k3.wallet.pocket_bells + k3.wallet.abd_bells
	var o1 := k3.town_hall.enact_ordinance("beautiful", cur_dk, k3.wallet, k3.nook_miles, false)
	var o2 := k3.town_hall.enact_ordinance("beautiful", cur_dk, k3.wallet, k3.nook_miles, false)
	_ok("p1_11_duplicate_pending_ordinance_no_double_charge", bool(o1.get("ok", false)) and (not bool(o2.get("ok", true))) and (k3.wallet.pocket_bells + k3.wallet.abd_bells == pre_dup_ord_b - 20000))
	# Roll over 1 day -> Beautiful Island activates AND auto-waters flowers!
	k3.clock.sim_now_utc_override = k3.clock.get_effective_utc_sec() + 86400
	k3.check_and_apply_day_rollover()
	cur_dk = k3.clock.get_current_day_key()
	var fl_auto_w := bool(((k3.tile_map.placements.get("test_fl_01", {}) as Dictionary).get("meta", {}) as Dictionary).get("watered_today", false))
	_ok("p1_11_beautiful_island_auto_waters_flowers", k3.town_hall.active_ordinance == "beautiful" and fl_auto_w)
	# Early Bird 07:00 allows sell_slots counter sale!
	k3.shop.open_t1_store(k3.tile_map)
	k3.town_hall.active_ordinance = "early_bird"
	k3.pockets.add_item("fruit_peach", 1)
	var eb_sell := k3.shop.sell_slots([_find_slot(k3.pockets, "fruit_peach")], k3.pockets, k3.wallet, k3.db, k3.onboarding.native_fruit, false, k3.nook_miles, 7, k3.town_hall)
	_ok("p1_11_early_bird_sell_slots_open_at_07", bool(eb_sell.get("ok", false)), str(eb_sell))

	# P1-12: UGC 65-day prune floor & villager donation 65-day prune floor BOTH survive to_dict->from_dict reload AND tx rollback!
	var q_d := k3.ugc_registry.get_remaining_quota("starter_uchi", cur_dk)
	k3.ugc_registry.register_validated_creation({"item_id": "ugc_rb_test_01", "bp_hash": "a".repeat(64), "name": "回拨测试", "place": "floor", "fp": [2, 2], "tags": [], "color": "#C99862", "bp": {}}, "starter_uchi", cur_dk)
	k3.ugc_registry.register_validated_creation({"item_id": "ugc_rb_test_02", "bp_hash": "b".repeat(64), "name": "回拨测试二", "place": "floor", "fp": [2, 2], "tags": [], "color": "#C99862", "bp": {}}, "starter_uchi", cur_dk - 1)
	_ok("p1_12_rollback_does_not_reset_ugc_quota", k3.ugc_registry.get_remaining_quota("starter_uchi", cur_dk) == q_d - 1)
	# Prune UGC daily history past 64 days, reload via to_dict->from_dict, & verify pruned day stays at 0 quota!
	for ud_i in range(66):
		k3.ugc_registry.register_validated_creation({"item_id": "ugc_pr_%03d" % ud_i, "bp_hash": IsleSaveScript.canonical_checksum({"pr": ud_i}), "name": "裁剪%d" % ud_i, "place": "floor", "fp": [2, 2], "tags": [], "color": "#C99862", "bp": {}}, "vil_maisui", cur_dk + 500 + ud_i)
	var ugc_snap := k3.ugc_registry.to_dict()
	k3.ugc_registry.from_dict(ugc_snap)
	var ugc_pruned_q := k3.ugc_registry.get_remaining_quota("vil_maisui", cur_dk + 500)
	for dd_i in range(66):
		k3.villagers.spend_villager_daily_budget("starter_jock", cur_dk + 500 + dd_i, 100)
	var vil_snap := k3.villagers.to_dict()
	k3.villagers.from_dict(vil_snap)
	var don_pruned_r := k3.villagers.spend_villager_daily_budget("starter_jock", cur_dk + 500, 100)
	_ok("p1_12_ugc_and_donation_65_day_prune_floor_survives_reload", ugc_pruned_q == 0 and (not bool(don_pruned_r.get("ok", true))), "ugc_q=%d don=%s" % [ugc_pruned_q, str(don_pruned_r)])
	_ok("p1_12_wrapped_trash_gets_wrap_bonus", IsleVillagersScript.compute_gift_friendship_points("weed_clump", true, k3.db) == -1 and IsleVillagersScript.compute_gift_friendship_points("weed_clump", false, k3.db) == -2)
	# Real villager gift rollback + 65-day prune floor!
	(k3.villagers.roster["starter_uchi"] as Dictionary)["friendship"] = 80
	for gd_off in range(66):
		k3.pockets.add_item("fruit_apple", 1)
		var g_s := _find_slot(k3.pockets, "fruit_apple")
		k3.villagers.give_gift("starter_uchi", g_s, false, cur_dk + 100 + gd_off, k3.pockets, k3.wallet, k3.db, k3.onboarding.native_fruit, k3.session.world_seed, k3.mailbox, k3.nook_miles)
	k3.pockets.add_item("fruit_apple", 1)
	var rb_gift := k3.villagers.give_gift("starter_uchi", _find_slot(k3.pockets, "fruit_apple"), false, cur_dk + 100, k3.pockets, k3.wallet, k3.db, k3.onboarding.native_fruit, k3.session.world_seed, k3.mailbox, k3.nook_miles)
	_ok("p1_12_gift_65_day_prune_floor_blocks_old_day_rollback", (not bool(rb_gift.get("ok", true))) and String(rb_gift.get("reason", "")) == "already_gifted_today", str(rb_gift))
	# P1-12: Exact 500-Bell return gift when wallet & ABD are BOTH full mails exact 500 Bells AND claiming credits EXACTLY +500!
	var saved_pb := k3.wallet.pocket_bells
	var saved_ab := k3.wallet.abd_bells
	k3.wallet.pocket_bells = IsleWalletScript.POCKET_BELLS_CAP
	k3.wallet.abd_bells = IsleWalletScript.ABD_CAP
	var found_500_mail := false
	var claimed_exact_500 := false
	var foreign_f := "fruit_orange" if k3.onboarding.native_fruit != "fruit_orange" else "fruit_cherry"
	for try_dk in range(cur_dk + 300, cur_dk + 340):
		if k3.pockets.count_free_slots() < 1:
			var cl_s := k3.pockets.get_slot(k3.pockets.slots.size() - 1)
			if not cl_s.is_empty():
				k3.pockets.remove_slot(k3.pockets.slots.size() - 1, int(cl_s.get("qty", 1)))
		k3.pockets.add_item(foreign_f, 1) # guaranteed non-native fruit = 500 Bells (<1500 -> 500 Bell return gift when Bells rolled!)
		var g500 := k3.villagers.give_gift("starter_uchi", _find_slot(k3.pockets, foreign_f), false, try_dk, k3.pockets, k3.wallet, k3.db, k3.onboarding.native_fruit, k3.session.world_seed, k3.mailbox, k3.nook_miles)
		if bool(g500.get("ok", false)) and int(g500.get("return_bells", 0)) == 500 and bool(g500.get("mailed_return", false)):
			var latest_l := k3.mailbox.letters[0] as Dictionary
			var att500 := latest_l.get("attachment", {}) as Dictionary
			found_500_mail = (int(att500.get("bells", 0)) == 500 and String(att500.get("item_id", "")).is_empty())
			k3.wallet.pocket_bells = 1000
			k3.wallet.abd_bells = 0
			var claim_r := k3.mailbox.claim_attachment(String(latest_l["id"]), k3.pockets, k3.wallet)
			claimed_exact_500 = bool(claim_r.get("ok", false)) and k3.wallet.pocket_bells == 1500 and k3.wallet.abd_bells == 0
			break
	k3.wallet.pocket_bells = saved_pb
	k3.wallet.abd_bells = saved_ab
	_ok("p1_12_500_bell_return_gift_mails_and_claims_exact_500_bells", found_500_mail and claimed_exact_500)

	# P0-04: REAL primary + backup blob union preservation + non-hex file preservation + orphan cleanup!
	var pl_p := {"p": 1}
	var pl_b := {"b": 2}
	var pl_o := {"o": 3}
	var hash_p := IsleSaveScript.canonical_checksum(pl_p)
	var hash_b := IsleSaveScript.canonical_checksum(pl_b)
	var hash_o := IsleSaveScript.canonical_checksum(pl_o)
	var u_store := IsleSaveScript.new(save_root + "_union")
	var u_slot := "union_slot"
	var u_blob_dir: String = u_store.ugc_blob_path(u_slot, hash_p).get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(u_blob_dir))
	u_store.write_blob_atomic(u_slot, hash_p, pl_p)
	u_store.write_blob_atomic(u_slot, hash_b, pl_b)
	u_store.write_blob_atomic(u_slot, hash_o, pl_o)
	var non_hex_p: String = u_blob_dir.path_join("readme.json")
	var f_nh := FileAccess.open(non_hex_p, FileAccess.WRITE); f_nh.store_string("{}"); f_nh.close()
	var w_p := {"world_id": "wp", "world_seed": 1, "world_revision": 2, "next_seq": 1, "receipts": {}, "modules": {"ugc_registry": {"defs": {"ugc_p": {"bp_hash": hash_p}}}}}
	var w_b := {"world_id": "wp", "world_seed": 1, "world_revision": 1, "next_seq": 1, "receipts": {}, "modules": {"ugc_registry": {"defs": {"ugc_b": {"bp_hash": hash_b}}}}}
	var fp_u := FileAccess.open(u_store.primary_path(u_slot), FileAccess.WRITE); fp_u.store_string(JSON.stringify(IsleSaveScript.build_envelope(w_p, 2, IsleSaveScript.CURRENT_VERSION))); fp_u.close()
	var fb_u := FileAccess.open(u_store.backup_path(u_slot), FileAccess.WRITE); fb_u.store_string(JSON.stringify(IsleSaveScript.build_envelope(w_b, 1, IsleSaveScript.CURRENT_VERSION))); fb_u.close()
	var sw_cnt := u_store.sweep_orphan_ugc_blobs(u_slot, {hash_p: true})
	_ok("p0_04_primary_backup_union_and_non_hex_preserved", sw_cnt == 1 and FileAccess.file_exists(u_store.ugc_blob_path(u_slot, hash_p)) and FileAccess.file_exists(u_store.ugc_blob_path(u_slot, hash_b)) and FileAccess.file_exists(non_hex_p) and (not FileAccess.file_exists(u_store.ugc_blob_path(u_slot, hash_o))), "swept=%d" % sw_cnt)

	# P1-04: Multi-cell non-blocking rug preserves FULL footprint across REAL export_state->import_state reload AND multi-tile blocking furniture NEVER overlaps player cell!
	var rug_ok1 := k3.tile_map.add_placement({"id": "rug_a", "kind": "furniture", "item_id": "camp_cot", "cx": 44, "cz": 44, "w": 2, "h": 2, "blocking": false})
	var tm_export := k3.tile_map.export_state()
	k3.tile_map.import_state(tm_export)
	var rug_ok2 := k3.tile_map.add_placement({"id": "rug_b", "kind": "furniture", "item_id": "camp_cot", "cx": 45, "cz": 45, "w": 1, "h": 1, "blocking": true})
	# Player places fp=[4,2] (2x1 tile) blocking furniture facing West from clear grass cell -> anchor shifts West to avoid trapping player!
	var p_stand := Vector2i(-1, -1)
	for pz_i in range(36, 62):
		for px_i in range(38, 74):
			if k3.tile_map.can_place_footprint(px_i - 3, pz_i, 4, 2, true, false):
				p_stand = Vector2i(px_i, pz_i); break
		if p_stand.x >= 0:
			break
	var sofa_ok := false
	if p_stand.x >= 0:
		if k3.pockets.count_free_slots() < 1:
			var cl2 := k3.pockets.get_slot(k3.pockets.slots.size() - 1)
			if not cl2.is_empty(): k3.pockets.remove_slot(k3.pockets.slots.size() - 1, int(cl2.get("qty", 1)))
		k3.pockets.add_item("furn_plush_sofa", 1)
		var pl_sofa := k3.trees.place_furniture_from_pocket(_find_slot(k3.pockets, "furn_plush_sofa"), p_stand, Vector2i(-1, 0))
		sofa_ok = bool(pl_sofa.get("ok", false)) and k3.tile_map.get_walkable_land(p_stand.x, p_stand.y)
	_ok("p1_04_rug_full_footprint_survives_reload_and_furniture_never_traps_player", rug_ok1 and (not rug_ok2) and k3.tile_map.placements.has("rug_a") and sofa_ok, "p_stand=%s sofa=%s" % [str(p_stand), str(sofa_ok)])
	# P1-04 (v4): Agent place_item MUST reject blocking furniture overlapping player's current cell WITHOUT removing villager inventory!
	var agent_overlap_ok := false
	var ag_spot := Vector2i(-1, -1)
	for az_i in range(36, 62):
		for ax_i in range(38, 74):
			if k3.tile_map.can_place_footprint(ax_i, az_i, 3, 2, false, false) and k3.tile_map.get_walkable_land(ax_i + 1, az_i + 1):
				ag_spot = Vector2i(ax_i, az_i); break
		if ag_spot.x >= 0:
			break
	var ag_diag := ""
	if ag_spot.x >= 0 and k3.resident_gateway != null:
		k3.teleport_player_to_cell(Vector2i(ag_spot.x + 1, ag_spot.y + 1))
		var vil_inv_before: int = (k3.villagers.roster["starter_uchi"].get("inventory", []) as Array).size()
		if vil_inv_before >= 8:
			(k3.villagers.roster["starter_uchi"]["inventory"] as Array).pop_back()
		k3.villagers.add_item_to_villager_inventory("starter_uchi", "furn_plush_sofa", true)
		var inv_with_sofa: int = (k3.villagers.roster["starter_uchi"].get("inventory", []) as Array).size()
		var ag_pl_r: Dictionary = k3.resident_gateway._exec_place_item("starter_uchi", {"item_id": "furn_plush_sofa", "cx": ag_spot.x, "cz": ag_spot.y})
		var inv_after_rej: int = (k3.villagers.roster["starter_uchi"].get("inventory", []) as Array).size()
		agent_overlap_ok = (not bool(ag_pl_r.get("ok", true))) and String(ag_pl_r.get("reason", "")) == "overlaps_player" and inv_after_rej == inv_with_sofa
		ag_diag = "spot=%s pc=%s r=%s inv=%d->%d" % [str(ag_spot), str(k3.get_player_cell()), str(ag_pl_r), inv_with_sofa, inv_after_rej]
	_ok("p1_04_agent_place_item_rejects_player_overlap_without_consuming_inv", agent_overlap_ok, ag_diag)
	# P0-02 (v4): Tour transitions clear outdoor fishing/bug runtime state AND _process fishing.tick_cast uses tour_map!
	var tour_critter_iso_ok := false
	k3.pockets.add_item("nook_miles_ticket", 1)
	k3.fishing.active_shadows["stale_main_fish"] = {"uid": "stale_main_fish", "world_pos": Vector3.ZERO, "facing": 0.0, "target_facing": 0.0}
	k3.fishing.cast_state = "floating"
	k3.bugs.active_bugs["stale_main_bug"] = {"uid": "stale_main_bug", "world_pos": Vector3.ZERO}
	var dep_iso := k3.depart_mystery_tour("spiral")
	if bool(dep_iso.get("ok", false)):
		var cleared_on_dep: bool = k3.fishing.active_shadows.is_empty() and k3.fishing.cast_state == "idle" and k3.bugs.active_bugs.is_empty()
		# Find two adjacent horizontal water cells on tour_map where diff_water is NOT water on main tile_map (so tick_cast only succeeds on tour_map!)
		var tmap_iso: IsleTileMapScript = k3.mystery_tour.tour_map
		var diff_water := Vector2i(-1, -1)
		for wz in range(24, 88):
			for wx in range(24, 95):
				if tmap_iso.is_water_cell(wx, wz) and tmap_iso.is_water_cell(wx + 1, wz) and not k3.tile_map.is_water_cell(wx, wz):
					diff_water = Vector2i(wx, wz); break
			if diff_water.x >= 0:
				break
		var tick_uses_tour := false
		if diff_water.x >= 0:
			var wpos_d := tmap_iso.cell_center_world(diff_water.x, diff_water.y)
			var start_fp := wpos_d + Vector3(1.5, 0.0, 0.0)
			k3.fishing.cast_state = "approaching"
			k3.fishing.cast_habitat = "river"
			k3.fishing.cast_bobber_cell = diff_water
			k3.fishing.cast_bobber_pos = wpos_d
			k3.fishing.hooked_shadow_uid = "tour_test_fish"
			k3.fishing.active_shadows["tour_test_fish"] = {
				"uid": "tour_test_fish", "fish_id": "fish_crucian_carp", "habitat": "river",
				"cell": Vector2i(diff_water.x + 1, diff_water.y), "shadow": 2, "price": 160,
				"world_pos": start_fp, "home_pos": start_fp,
				"facing": -PI * 0.5, "target_facing": -PI * 0.5,
				"turn_timer": 1.0, "ai_state": "approaching", "nibble_lunge": 0.0,
			}
			k3._process(0.05)
			var sh_after: Dictionary = k3.fishing.active_shadows.get("tour_test_fish", {}) as Dictionary
			var after_fp: Vector3 = sh_after.get("world_pos", start_fp) as Vector3
			tick_uses_tour = (k3.fishing.cast_state == "approaching") and (not sh_after.is_empty()) and (after_fp.distance_to(wpos_d) < start_fp.distance_to(wpos_d))
		k3.bugs.active_bugs["stale_tour_bug"] = {"uid": "stale_tour_bug", "world_pos": Vector3.ZERO}
		k3.return_from_mystery_tour()
		var cleared_on_ret: bool = k3.fishing.active_shadows.is_empty() and k3.fishing.cast_state == "idle" and k3.bugs.active_bugs.is_empty()
		tour_critter_iso_ok = cleared_on_dep and diff_water.x >= 0 and tick_uses_tour and cleared_on_ret
	_ok("p0_02_tour_transition_clears_critters_and_tick_cast_uses_tour_map", tour_critter_iso_ok)

	# P2: UGC OmniLight3D honors BOTH declarative_lights `offset` AND lights-only `pos` without shadowing, AND 16-beat sustain schedule!
	var off_lamp_bp := {
		"default_seed": 77,
		"primitives": [{"kind": "chamfer_box", "ramp": "wood_oak", "pos": [0.0, 0.3, 0.0], "size": [0.4, 0.6, 0.4]}],
		"declarative_lights": [{"offset": [0.25, 1.15, -0.10], "color": "#FFB866", "energy": 0.8, "range": 3.5}],
	}
	var l_val := IsleUgcValidatorScript.validate(cat, {"name": "偏位暖灯", "place": "floor", "fp": [2, 2], "tags": ["light"], "blueprint": off_lamp_bp})
	var l_iid := String(l_val.get("item_id", ""))
	if k3.ugc_registry.catalog == null:
		k3.ugc_registry.catalog = cat
	k3.ugc_registry.register_validated_creation(l_val, "starter_uchi", cur_dk + 5)
	k3.ugc_registry.publish_runtime_item(l_iid)
	var l_node := preload("res://scripts/isle/world/isle_item_model_forge.gd").build_item_model(l_iid, k3.db, k3.ugc_registry.catalog)
	var found_ol: OmniLight3D = null
	var stack_n: Array[Node] = [l_node]
	while not stack_n.is_empty():
		var cn: Node = stack_n.pop_back()
		if cn is OmniLight3D:
			found_ol = cn as OmniLight3D; break
		for ch in cn.get_children():
			stack_n.append(ch)
	var lights_only_bp := {
		"default_seed": 78,
		"primitives": [{"kind": "chamfer_box", "ramp": "wood_oak", "pos": [0.0, 0.3, 0.0], "size": [0.4, 0.6, 0.4]}],
		"lights": [{"pos": [0.15, 0.95, 0.05], "color": "#FFE4B5", "energy": 0.7, "range": 3.0}],
	}
	var lo_val := IsleUgcValidatorScript.validate(cat, {"name": "纯灯光台灯", "place": "floor", "fp": [2, 2], "tags": ["light"], "blueprint": lights_only_bp})
	var lo_iid := String(lo_val.get("item_id", ""))
	k3.ugc_registry.register_validated_creation(lo_val, "starter_uchi", cur_dk + 6)
	k3.ugc_registry.publish_runtime_item(lo_iid)
	var lo_node := preload("res://scripts/isle/world/isle_item_model_forge.gd").build_item_model(lo_iid, k3.db, k3.ugc_registry.catalog)
	var found_lo: OmniLight3D = null
	var stack_lo: Array[Node] = [lo_node]
	while not stack_lo.is_empty():
		var cn2: Node = stack_lo.pop_back()
		if cn2 is OmniLight3D:
			found_lo = cn2 as OmniLight3D; break
		for ch2 in cn2.get_children():
			stack_lo.append(ch2)
	_ok("p2_ugc_light_offset_and_lights_only_match_node_position", found_ol != null and found_ol.position.distance_to(Vector3(0.25, 1.15, -0.10)) < 0.02 and found_lo != null and found_lo.position.distance_to(Vector3(0.15, 0.95, 0.05)) < 0.02, "ol=%s lo=%s" % [str(found_ol.position if found_ol != null else Vector3.ZERO), str(found_lo.position if found_lo != null else Vector3.ZERO)])
	l_node.free()
	lo_node.free()
	var tune_ev := IsleTownHallScript.build_tune_playback_events([3, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13], 0.22)
	_ok("p2_05_tune_16_beat_sustain_schedule", tune_ev.size() == 1 and absf(float(tune_ev[0]["hz"]) - 261.63) < 0.1 and absf(float(tune_ev[0]["duration_sec"]) - 3.52) < 0.02, str(tune_ev))

	# =========================================================================
	# 8. Single v1 -> v4 and v3 -> v4 Migration Chain Verification
	# =========================================================================
	var mig_store := IsleSaveScript.new(save_root + "_mig")
	var v1_world := {
		"world_id": "w_v1", "world_seed": 12345, "world_revision": 1, "next_seq": 5, "receipts": {},
		"modules": {"tile_map": k3.tile_map.export_state(), "clock": k3.clock.to_dict(), "wallet": k3.wallet.to_dict(), "stamina": k3.stamina.to_dict(), "pockets": k3.pockets.to_dict(), "trees": k3.trees.to_dict(), "nook_miles": k3.nook_miles.to_dict(), "onboarding": k3.onboarding.to_dict()},
	}
	var p_v1 := mig_store.primary_path("slot_v1_mig")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(p_v1.get_base_dir()))
	var env_v1 := IsleSaveScript.build_envelope(v1_world, 1, 1)
	var fv1 := FileAccess.open(p_v1, FileAccess.WRITE)
	fv1.store_string(JSON.stringify(env_v1))
	fv1.close()
	var open_v1 := mig_store.open_slot("slot_v1_mig")
	var m_mods: Dictionary = ((open_v1.get("world", {}) as Dictionary).get("modules", {}) as Dictionary)
	_ok("v1_to_v4_migration_chain_complete", bool(open_v1.get("ok", false)) and int(open_v1.get("migrated_from", 0)) == 1 and m_mods.has("ugc_registry") and m_mods.has("villagers") and m_mods.has("town_hall") and m_mods.has("construction") and m_mods.has("mystery_tour") and m_mods.has("resident_gateway"), str(open_v1.get("reason", "")))

	# =========================================================================
	# 9. Dual-Resolution (1320x828 & 540x360) Zero-Overflow Check for ALL 5 M4 Modals!
	# =========================================================================
	var modals_to_check := [
		["town_hall", k3.ui_root.town_hall_modal],
		["reactions", k3.ui_root.reactions_ui],
		["villager", k3.ui_root.villager_modal],
		["gift_picker", k3.ui_root.gift_picker_modal],
		["airport", k3.ui_root.airport_modal],
	]
	for vp_sz: Vector2 in [Vector2(1320, 828), Vector2(540, 360)]:
		for md_pair in modals_to_check:
			var mname := String(md_pair[0])
			var ctrl: Control = md_pair[1] as Control
			ctrl.size = vp_sz
			var pr: Rect2 = ctrl.call("get_panel_rect") as Rect2
			var fits: bool = (pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= vp_sz.x and pr.end.y <= vp_sz.y)
			_ok("ui_zero_overflow_%s_%dx%d" % [mname, int(vp_sz.x), int(vp_sz.y)], fits, "rect=%s vp=%s" % [str(pr), str(vp_sz)])

	print("\n=== ISLE M4 COMMUNITY CHECK: %d/%d PASS (%d FAIL) ===" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)
