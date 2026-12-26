extends SceneTree
## M5 Ocean, Swimming, Diving, Sea Otter & Content Compliance Gate (Opus §4 Invariants #4 & #5).
## Headless automated check: zero real-save mutation (isolated temp save root).

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleSeaFieldScript = preload("res://scripts/isle/world/isle_sea_field.gd")
const IsleDivingScript = preload("res://scripts/isle/activities/isle_diving.gd")
const IsleSwimStateScript = preload("res://scripts/isle/player/isle_swim_state.gd")
const IsleCritterpediaModalScript = preload("res://scripts/isle/ui/isle_critterpedia_modal.gd")

var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		printerr("  [FAIL] %s" % msg)


func _nav_hash(nav: Variant) -> String:
	nav._ensure_synced()
	return PackedByteArray(nav._walkable_bits).hex_encode().sha256_text()


func _init() -> void:
	call_deferred("_run")


func _dispose_kernel(k: Node) -> void:
	if k == null or not is_instance_valid(k):
		return
	if k.has_method("shutdown_kernel"):
		k.call("shutdown_kernel")
	if k.get_parent() != null:
		k.get_parent().remove_child(k)
	k.free()


func _cleanup_dir(abs_path: String) -> void:
	if abs_path.is_empty() or not DirAccess.dir_exists_absolute(abs_path):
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


func _run() -> void:
	print("=== MaiValley ACNH M5 Ocean, Diving & Water/Land Boundary Check ===")
	const FIXED_SIM_UTC: int = 1781494200
	var tmp_root := "user://isle_m5_ocean_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-skip-onboarding", "--no-resident-gateway", "--isle-slot=ocean_s1", "--isle-seed=20260501", "--isle-sim-utc=%d" % FIXED_SIM_UTC]), tmp_root)
	_assert(bool(bres.get("ok", false)), "Kernel boots cleanly for M5 ocean test")
	if not bool(bres.get("ok", false)):
		_finish(kernel, tmp_root)
		return
	kernel.clock.timezone_offset_sec = 28800
	kernel.clock.sim_now_utc_override = FIXED_SIM_UTC
	var init_dk := kernel.clock.get_current_day_key()
	kernel.clock.high_water_day_key = init_dk
	kernel.clock.last_day_key = init_dk
	kernel.clock.last_observed_utc_sec = FIXED_SIM_UTC

	# 1. Sea content compliance (Opus §4 Invariant #5)
	_assert(kernel.db.sea_creatures.size() >= 30, "At least 30 deep-sea creatures loaded (got %d)" % kernel.db.sea_creatures.size())
	var seen_ids: Dictionary = {}
	var seen_sizes: Dictionary = {}
	var seen_speeds: Dictionary = {}
	var all_prefixed := true
	var any_donatable := false
	for sc_v in kernel.db.sea_creatures:
		var sc := sc_v as Dictionary
		var sid := String(sc.get("id", ""))
		if not sid.begins_with("sea_") or seen_ids.has(sid):
			all_prefixed = false
		seen_ids[sid] = true
		seen_sizes[int(sc.get("shadow", 0))] = true
		seen_speeds[int(sc.get("speed", -1))] = true
		if kernel.db.item_has_tag(sid, "donatable"):
			any_donatable = true
		var nm: Array = sc.get("months_n", []) as Array
		_assert(not nm.is_empty(), "Sea creature %s has valid north months" % sid)
	_assert(all_prefixed, "All sea creature IDs are unique and start with 'sea_'")
	_assert(seen_sizes.size() == 5, "All 5 shadow sizes (1..5) appear in sea creatures (got %d)" % seen_sizes.size())
	_assert(seen_speeds.size() == 4, "All 4 speed tiers (0..3) appear in sea creatures (got %d)" % seen_speeds.size())
	_assert(not any_donatable, "Zero sea_ items carry retired donatable tag")

	# 2. Sea field & TileNav isolation (Opus §4 Invariant #4)
	var nav_h0 := _nav_hash(kernel.tile_nav)
	_assert(kernel.sea_field != null and kernel.sea_field._entry_cells.size() > 0, "Sea field built with valid beach entry/exit points")

	# Find a beach entry cell and adjacent sea cell
	var entry_c: Vector2i = kernel.sea_field._entry_cells.keys()[0] as Vector2i
	var adj_sea: Vector2i = kernel.sea_field.get_entry_sea_cell(entry_c)
	_assert(kernel.tile_nav.is_walkable(entry_c.x, entry_c.y), "Beach entry cell is walkable in IsleTileNav")
	_assert(not kernel.tile_nav.is_walkable(adj_sea.x, adj_sea.y), "Ocean sea cell remains NON-walkable in IsleTileNav")
	_assert(kernel.sea_field.is_swimmable(adj_sea.x, adj_sea.y), "Ocean sea cell is swimmable in IsleSeaField")

	# Move player to entry cell WITHOUT wetsuit -> enter_water MUST reject need_wetsuit!
	kernel.teleport_player_to_cell(entry_c)
	var no_ws := kernel.enter_water(adj_sea)
	_assert(not bool(no_ws.get("ok", false)) and String(no_ws.get("reason", "")) == "need_wetsuit", "Entering sea without wetsuit rejected: need_wetsuit")

	# Equip wetsuit via closet op
	var eq_res := kernel.session.commit_op("player", "test_wear_wetsuit", func() -> Dictionary:
		kernel.closet.grant_garment("wetsuit_stripe", 0)
		return kernel.closet.equip_garment("outfit", "wetsuit_stripe", 0)
	)
	_assert(bool(eq_res.get("ok", false)) and kernel.closet.is_wearing_wetsuit(), "Player equips wetsuit cleanly in isolated closet")

	# Check non-adjacent remote sea entry rejected cleanly while standing on land!
	var far_sea := Vector2i(-1, -1)
	for sk_v in kernel.sea_field._sea_to_exit.keys():
		var sc_f := sk_v as Vector2i
		if absi(sc_f.x - entry_c.x) + absi(sc_f.y - entry_c.y) >= 3 and kernel.sea_field.is_swimmable(sc_f.x, sc_f.y):
			far_sea = sc_f
			break
	_assert(far_sea.x >= 0, "Found remote swimmable sea cell for adjacency rejection check")
	var far_en := kernel.enter_water(far_sea)
	_assert(not bool(far_en.get("ok", false)) and String(far_en.get("reason", "")) == "sea_cell_not_adjacent", "enter_water strictly rejects non-adjacent remote sea cell (got %s)" % String(far_en.get("reason", "")))

	# Check pure-runtime enter_water does NOT increment save_generation!
	var gen_before_swim := kernel.session.save_generation
	var ew := kernel.enter_water(adj_sea)
	_assert(bool(ew.get("ok", false)), "Player enters ocean from valid beach entry wearing wetsuit")
	_assert(kernel.session.save_generation == gen_before_swim, "enter_water is pure runtime (does NOT commit save)")
	_assert(kernel.get_player_mode() == "swimming", "get_player_mode() reports 'swimming'")
	_assert(kernel.player_controller.interior_walk == null and kernel.player_controller.swim_field != null, "interior_walk and swim_field are mutually exclusive")

	# Advance entering -> surface
	for _i in range(20):
		kernel.swim_state.tick(0.05)
		var pc_s := kernel.get_player_cell()
		_assert(kernel.sea_field.is_swimmable(pc_s.x, pc_s.y), "Every swimming tick remains inside _swim_bits")
	_assert(kernel.swim_state.is_surface(), "Swim state transitions ENTERING -> SURFACE")

	# Verify ALL Opus §2 op-level mutual exclusion rejections while swimming!
	_assert(String(kernel.enter_player_home().get("reason", "")) == "player_swimming", "enter_player_home rejected while swimming")
	_assert(String(kernel.enter_tailor_shop().get("reason", "")) == "player_swimming", "enter_tailor_shop rejected while swimming")
	_assert(String(kernel.depart_mystery_tour().get("reason", "")) == "player_swimming", "depart_mystery_tour rejected while swimming")
	_assert(String(kernel.open_home_wardrobe().get("reason", "")) == "player_swimming", "open_home_wardrobe rejected while swimming")
	_assert(String(kernel.open_tailor_fitting().get("reason", "")) == "player_swimming", "open_tailor_fitting rejected while swimming")
	_assert(String(kernel.wish_on_meteor(0, 100.0).get("reason", "")) == "player_swimming", "wish_on_meteor rejected while swimming")

	# Verify save export contains ZERO swim keys!
	var exported := kernel.session.export_world_dict()
	var exp_json := JSON.stringify(exported)
	_assert(exp_json.find("\"swim_state\"") < 0 and exp_json.find("\"swim_motor\"") < 0 and exp_json.find("\"sea_field\"") < 0, "Exported save contains ZERO swimming keys")

	# 3. Fast-shadow creep-dive rule & Server-derived catch + Anti-replay + Natural Pearl (NEVER in Critterpedia!)
	# Prepare live active spawns at player position for server-authoritative single-dive verification!
	var dt := kernel.clock.get_datetime()
	var dk := kernel.clock.get_current_day_key()
	var hr := int(dt.get("hour", 12))
	var m_now := int(dt.get("month", 6))
	var pearl_sid := ""
	var scallop_sid := ""
	var normal_sea_sid := ""
	var extra_sea_sid := ""
	for ser in range(IsleDivingScript.MAX_SERIAL_PER_HOUR):
		var sp := IsleDivingScript.derive_spawn_spec(kernel.session.world_seed, dk, hr, ser, kernel.db, kernel.clock.hemisphere, m_now)
		var iid := String(sp.get("item_id", ""))
		var sid := "%d:%d:%d" % [dk, hr, ser]
		if bool(sp.get("is_pearl", false)) and pearl_sid.is_empty():
			pearl_sid = sid
		elif iid == "sea_scallop" and scallop_sid.is_empty():
			scallop_sid = sid
		elif iid.begins_with("sea_") and iid != "sea_scallop":
			if normal_sea_sid.is_empty():
				normal_sea_sid = sid
			elif extra_sea_sid.is_empty():
				extra_sea_sid = sid
	# If this exact hour didn't contain pearl or scallop in serial 0..63, search forward hour offsets
	# deriving cand_dk/cand_hr/cand_m from the shifted clock BEFORE derive_spawn_spec so day-boundary wraps never desync!
	if pearl_sid.is_empty() or scallop_sid.is_empty() or normal_sea_sid.is_empty() or extra_sea_sid.is_empty():
		var base_utc := kernel.clock.get_effective_utc_sec()
		var base_fixed_off := kernel.clock.fixed_offset_sec
		for shift_h in range(1, 48):
			kernel.clock.fixed_offset_sec = base_fixed_off + shift_h * 3600
			var cand_dt := kernel.clock.get_datetime()
			var cand_dk := kernel.clock.get_current_day_key()
			var cand_hr := int(cand_dt.get("hour", 0))
			var cand_m := int(cand_dt.get("month", m_now))
			var p_c := ""
			var s_c := ""
			var n_c := ""
			var e_c := ""
			for ser in range(IsleDivingScript.MAX_SERIAL_PER_HOUR):
				var sp2 := IsleDivingScript.derive_spawn_spec(kernel.session.world_seed, cand_dk, cand_hr, ser, kernel.db, kernel.clock.hemisphere, cand_m)
				var iid2 := String(sp2.get("item_id", ""))
				var sid2 := "%d:%d:%d" % [cand_dk, cand_hr, ser]
				if bool(sp2.get("is_pearl", false)) and p_c.is_empty(): p_c = sid2
				elif iid2 == "sea_scallop" and s_c.is_empty(): s_c = sid2
				elif iid2.begins_with("sea_") and iid2 != "sea_scallop":
					if n_c.is_empty(): n_c = sid2
					elif e_c.is_empty(): e_c = sid2
			if not p_c.is_empty() and not s_c.is_empty() and not n_c.is_empty() and not e_c.is_empty():
				dt = cand_dt
				dk = cand_dk
				hr = cand_hr
				m_now = cand_m
				kernel.clock.high_water_day_key = maxi(kernel.clock.high_water_day_key, dk)
				kernel.clock.last_day_key = dk
				kernel.clock.last_observed_utc_sec = base_utc + shift_h * 3600
				pearl_sid = p_c
				scallop_sid = s_c
				normal_sea_sid = n_c
				extra_sea_sid = e_c
				break
	_assert(not normal_sea_sid.is_empty() and not extra_sea_sid.is_empty(), "Found deterministic current-hour sea creature spawn_ids")
	_assert(not pearl_sid.is_empty(), "Found deterministic current-hour natural_pearl spawn_id")
	_assert(not scallop_sid.is_empty(), "Found deterministic current-hour sea_scallop spawn_id")

	# Test fast shadow (speed 3) creep-dive rule: diving overhead within 0.9m suppresses flee!
	var fast_pos := kernel.player_actor.current_anchor_pos + Vector3(0.5, 0.0, 0.0)
	kernel.diving.active_spawns["test_fast"] = {"spawn_id": "test_fast", "speed": 3, "shadow": 4, "bubble": "burst", "world_pos": fast_pos, "cell": kernel.get_player_cell(), "phase": 0.0}
	kernel.diving.tick_shadows(0.1, kernel.player_actor.current_anchor_pos, false, true, kernel.sea_field)
	var after_dive_p: Vector3 = (kernel.diving.active_spawns["test_fast"] as Dictionary)["world_pos"] as Vector3
	_assert(Vector2(after_dive_p.x - fast_pos.x, after_dive_p.z - fast_pos.z).length() < 0.15, "ACNH speed-3 shadow does NOT flee during overhead dive within 0.9m")
	kernel.diving.active_spawns.erase("test_fast")

	# Place live active shadow directly underneath swimmer & verify 1-catch-per-dive + spoof/distance/hour rejection!
	var p_pos := kernel.player_actor.current_anchor_pos
	var p_cell := kernel.get_player_cell()
	kernel.diving.active_spawns.clear()
	kernel.diving.active_spawns[normal_sea_sid] = {"spawn_id": normal_sea_sid, "speed": 0, "shadow": 2, "bubble": "pulse", "world_pos": p_pos, "cell": p_cell, "phase": 0.0}
	kernel.diving.active_spawns[extra_sea_sid] = {"spawn_id": extra_sea_sid, "speed": 0, "shadow": 2, "bubble": "pulse", "world_pos": p_pos + Vector3(0.2, 0.0, 0.0), "cell": p_cell, "phase": 0.0}
	# Reject catching while still on surface (not diving!)
	var not_div_r := kernel.resolve_dive_catch_op()
	_assert(not bool(not_div_r.get("ok", false)) and String(not_div_r.get("reason", "")) == "not_diving", "resolve_dive_catch_op rejected when not diving")
	# Direct diving op rejects spoofed/non-active spawn, wrong hour, and out-of-range spawn!
	var spoof_r := kernel.diving.resolve_dive_catch("%d:%d:63" % [dk, hr], true, dk, dk, kernel.session.world_seed, kernel.clock.hemisphere, m_now, kernel.pockets, kernel.db, kernel.critterpedia, kernel.nook_miles, "6/15", p_pos, kernel.sea_field, hr)
	_assert(not bool(spoof_r.get("ok", false)) and String(spoof_r.get("reason", "")) == "spawn_not_active", "Direct resolve_dive_catch rejects non-active spoofed spawn_id")
	var wrong_hr_r := kernel.diving.resolve_dive_catch(normal_sea_sid, true, dk, dk, kernel.session.world_seed, kernel.clock.hemisphere, m_now, kernel.pockets, kernel.db, kernel.critterpedia, kernel.nook_miles, "6/15", p_pos, kernel.sea_field, (hr + 1) % 24)
	_assert(not bool(wrong_hr_r.get("ok", false)) and String(wrong_hr_r.get("reason", "")) == "stale_spawn_hour", "Direct resolve_dive_catch rejects wrong hour spawn_id")
	var far_r := kernel.diving.resolve_dive_catch(normal_sea_sid, true, dk, dk, kernel.session.world_seed, kernel.clock.hemisphere, m_now, kernel.pockets, kernel.db, kernel.critterpedia, kernel.nook_miles, "6/15", p_pos + Vector3(6.0, 0.0, 0.0), kernel.sea_field, hr)
	_assert(not bool(far_r.get("ok", false)) and String(far_r.get("reason", "")) == "too_far", "Direct resolve_dive_catch rejects out-of-range target")

	# Start dive #1 -> catch 1 sea creature, then verify 2nd catch in SAME dive is strictly rejected!
	_assert(bool(kernel.start_dive().get("ok", false)), "start_dive() succeeds on surface")
	var c1 := kernel.resolve_dive_catch_op()
	_assert(bool(c1.get("ok", false)) and not bool(c1.get("is_pearl", true)), "Caught live active server-derived sea creature cleanly")
	var caught_iid := String(c1.get("item_id", ""))
	var caught_sid := String(c1.get("spawn_id", ""))
	var cnt_after_1 := kernel.pockets.count_item(caught_iid)
	_assert(kernel.critterpedia.count_caught_in_category("sea") == 1, "Critterpedia Tab 3 count_caught_in_category('sea') == 1")
	var c1_second := kernel.resolve_dive_catch_op()
	_assert(not bool(c1_second.get("ok", false)) and String(c1_second.get("reason", "")) == "dive_already_consumed", "Second catch in same dive strictly rejected: dive_already_consumed")
	# Replay exact same canonical receipt directly -> returns replayed without duplicating!
	var c1_replay := kernel.session.commit_op("player", "dive_catch", func() -> Dictionary:
		return {"ok": false}
	, "dive:%s" % caught_sid, {"spawn_id": caught_sid})
	_assert(bool(c1_replay.get("replayed", false)) and kernel.pockets.count_item(caught_iid) == cnt_after_1, "Replaying canonical dive receipt NEVER duplicates item")

	# Dive #2: Full-pocket Pearl safety test (stacking with existing plain natural_pearl works; completely full without pearl fails WITHOUT swallowing spawn!)
	kernel.swim_state.mode = IsleSwimStateScript.Mode.SURFACE
	kernel.diving.active_spawns.clear()
	kernel.diving.active_spawns[pearl_sid] = {"spawn_id": pearl_sid, "speed": 0, "shadow": 1, "bubble": "glint", "world_pos": p_pos, "cell": p_cell, "phase": 0.0}
	# Fill remaining pocket slots with non-stackable fish_koi so pockets have 0 free slots, plus 1 plain natural_pearl stack!
	var saved_slots := kernel.pockets.to_dict()
	kernel.pockets.add_item("natural_pearl", 1, -1, "", {})
	while kernel.pockets.count_free_slots() > 0:
		kernel.pockets.add_item("fish_koi", 1, -1, "", {"cm": 12.0})
	_assert(kernel.pockets.count_free_slots() == 0 and kernel.pockets.count_item("natural_pearl") == 1, "Prepared full pocket with 1 existing natural_pearl")
	kernel.start_dive()
	var cp := kernel.resolve_dive_catch_op()
	_assert(bool(cp.get("ok", false)) and bool(cp.get("is_pearl", false)) and kernel.pockets.count_item("natural_pearl") == 2, "Natural Pearl stacks cleanly into full pocket without swallowing")
	_assert(kernel.critterpedia.count_caught_in_category("sea") == 1, "Natural Pearl is NEVER written to Critterpedia")

	# Full pocket with NO free slot for sea creature -> rejects pocket_full and preserves active_spawns!
	kernel.swim_state.mode = IsleSwimStateScript.Mode.SURFACE
	kernel.diving.active_spawns.clear()
	kernel.diving.active_spawns[extra_sea_sid] = {"spawn_id": extra_sea_sid, "speed": 0, "shadow": 2, "bubble": "pulse", "world_pos": p_pos, "cell": p_cell, "phase": 0.0}
	kernel.start_dive()
	var full_rej := kernel.resolve_dive_catch_op()
	_assert(not bool(full_rej.get("ok", false)) and String(full_rej.get("reason", "")) == "pocket_full" and kernel.diving.active_spawns.has(extra_sea_sid), "Full pocket rejects sea creature catch WITHOUT swallowing active spawn")
	kernel.pockets.from_dict(saved_slots)

	# Dive #3: Catch Scallop -> summons sea otter -> verify otter survives failed rollback!
	var summoned_for_reload := false
	if not scallop_sid.is_empty():
		kernel.swim_state.mode = IsleSwimStateScript.Mode.SURFACE
		kernel.diving.active_spawns.clear()
		kernel.diving.active_spawns[scallop_sid] = {"spawn_id": scallop_sid, "speed": 1, "shadow": 3, "bubble": "pulse", "world_pos": p_pos, "cell": p_cell, "phase": 0.0}
		kernel.start_dive()
		var cs := kernel.resolve_dive_catch_op()
		_assert(bool(cs.get("ok", false)) and bool(cs.get("summoned_otter", false)) and kernel.diving.otter_visible, "Daily first Scallop summons offshore sea otter otter_langzhe")
		summoned_for_reload = bool(cs.get("ok", false))
		# Trigger unrelated failed commit_op rollback -> otter MUST remain visible in swimmable water!
		var fail_rb := kernel.session.commit_op("player", "unrelated_fail", func() -> Dictionary:
			return {"ok": false, "reason": "simulated_rollback"}
		)
		_assert(not bool(fail_rb.get("ok", false)) and kernel.diving.otter_visible and kernel.sea_field.is_swimmable_world(kernel.diving.otter_active_pos.x, kernel.diving.otter_active_pos.z), "Untraded sea otter survives failed transaction rollback")

	# Test cross-hour serial reset (P2-1): exhaust 64 serials in hour H -> hour H+1 still spawns cleanly!
	kernel.diving._next_serial = IsleDivingScript.MAX_SERIAL_PER_HOUR
	kernel.diving.active_spawns.clear()
	kernel.diving.refresh_nearby_spawns(p_cell, kernel.sea_field, kernel.db, kernel.session.world_seed, dk, kernel.clock.hemisphere, m_now, (hr + 1) % 24)
	_assert(not kernel.diving.active_spawns.is_empty(), "Cross-hour refresh_nearby_spawns resets _next_serial and never exhausts ocean")

	# Test deferred exit while diving -> swimming away before surfacing does NOT teleport back ashore!
	kernel.swim_state.mode = IsleSwimStateScript.Mode.SURFACE
	kernel.start_dive()
	var def_ex := kernel.exit_water(entry_c)
	_assert(bool(def_ex.get("ok", false)) and kernel.swim_state.pending_exit_after_surface, "Queuing exit_water while diving arms pending_exit_after_surface")
	# Move swimmer away to remote swimmable sea cell BEFORE dive finishes
	var away_w := kernel.tile_map.cell_center_world(far_sea.x, far_sea.y)
	away_w.y = IsleTileMapScript.WATER_SURFACE_Y
	kernel.player_actor.current_anchor_pos = away_w
	kernel.player_actor.position = away_w
	for _td in range(36):
		kernel._tick_m5_outdoor_runtime(0.05, kernel.get_player_cell(), kernel.clock.get_datetime(), false)
	_assert(kernel.swim_state.is_surface() and not kernel.swim_state.pending_exit_after_surface and kernel.get_player_mode() == "swimming" and kernel.get_player_cell() == far_sea, "Deferred exit while diving returns cleanly to SURFACE with zero remote teleport after full 1.80s window")
	# Swim back adjacent to entry_c
	var back_w := kernel.tile_map.cell_center_world(adj_sea.x, adj_sea.y)
	back_w.y = IsleTileMapScript.WATER_SURFACE_Y
	kernel.player_actor.current_anchor_pos = back_w
	kernel.player_actor.position = back_w

	# Test exit_water strict 4-adjacency AND live beach furniture placement auto-rebuilds sea_field via real pocket action!
	kernel.swim_state.mode = IsleSwimStateScript.Mode.SURFACE
	var far_exit := Vector2i(entry_c.x + 4, entry_c.y)
	var bad_ex := kernel.exit_water(far_exit)
	_assert(not bool(bad_ex.get("ok", false)), "exit_water strictly rejects non-adjacent remote beach cell")
	# Exit onto beach, stand next to a second valid entry_c2 and place blocking furniture onto entry_c2 via REAL _on_pocket_action("place")!
	var ex_tmp := kernel.exit_water(entry_c)
	_assert(bool(ex_tmp.get("ok", false)), "Temporary exit onto entry_c to test real beach placement")
	for _jt in range(15):
		if kernel.swim_state.tick(0.05) == "exited_land":
			kernel._finish_exit_to_land(kernel.swim_state.target_exit_cell, false)
			break
	# Find another walkable beach cell right next to a walkable land cell so we can place blocking furniture onto it via REAL _on_pocket_action("place")!
	var blk_target := Vector2i(-1, -1)
	var stand_for_place := Vector2i(-1, -1)
	var place_facing := Vector2(0.0, 1.0)
	for ek_v in kernel.sea_field._entry_cells.keys():
		var cand_b := ek_v as Vector2i
		if cand_b == entry_c:
			continue
		if not kernel.tile_map.can_place_footprint(cand_b.x, cand_b.y, 1, 1, true, false, "", true):
			continue
		for d_land in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var adj_land_cand: Vector2i = cand_b + d_land
			if kernel.tile_map.in_bounds(adj_land_cand.x, adj_land_cand.y) and kernel.tile_nav.is_walkable(adj_land_cand.x, adj_land_cand.y):
				blk_target = cand_b
				stand_for_place = adj_land_cand
				place_facing = Vector2(float(cand_b.x - adj_land_cand.x), float(cand_b.y - adj_land_cand.y))
				break
		if blk_target.x >= 0:
			break
	_assert(blk_target.x >= 0, "Found second walkable beach entry cell for real placement rebuild check")
	if blk_target.x >= 0:
		kernel.teleport_player_to_cell(stand_for_place)
		kernel.player_controller.motor.facing_xz = place_facing
		var add_lan := kernel.pockets.add_item("camp_lantern", 1)
		var lan_slot := -1
		for si in range(kernel.pockets.slots.size()):
			if String(kernel.pockets.get_slot(si).get("id", "")) == "camp_lantern":
				lan_slot = si; break
		_assert(bool(add_lan.get("ok", false)) and lan_slot >= 0 and kernel.sea_field.is_exit_cell(blk_target), "Beach target cell is initially a valid sea_field exit cell with camp_lantern ready")
		# Real production pocket action — NO manual sea_field.rebuild()!
		kernel._on_pocket_action("place", lan_slot, {})
		_assert(not kernel.sea_field.is_exit_cell(blk_target) and not kernel.tile_nav.is_walkable(blk_target.x, blk_target.y), "Real pocket 'place' on beach automatically rebuilds sea_field and invalidates exit cell")
		# Remove placed item & restore nav/sea cleanly so baseline nav hash stays identical for later assertions
		var blk_p := kernel.tile_map.get_placement_at(blk_target.x, blk_target.y)
		if not blk_p.is_empty():
			kernel.tile_map.remove_placement(String(blk_p.get("id", "")))
			kernel.tile_nav.patch_acre(IsleTileMapScript.cell_to_acre(blk_target.x, blk_target.y).x, IsleTileMapScript.cell_to_acre(blk_target.x, blk_target.y).y)
			kernel.sea_field.rebuild(kernel.tile_map, kernel.tile_nav)
	# Re-enter at entry_c for clean exit + nav hash verification
	kernel.teleport_player_to_cell(entry_c)
	kernel.enter_water(adj_sea)
	for _ie in range(15):
		kernel.swim_state.tick(0.05)

	# Exit water -> lands cleanly on walkable beach cell & nav hash unchanged!
	var ex_r := kernel.exit_water(entry_c)
	_assert(bool(ex_r.get("ok", false)), "exit_water() begins beach landing")
	for _j in range(15):
		var ev_ex := kernel.swim_state.tick(0.05)
		if ev_ex == "exited_land":
			kernel._finish_exit_to_land(kernel.swim_state.target_exit_cell, false)
			break
	_assert(kernel.get_player_mode() == "land", "Player returned cleanly to 'land' mode")
	var land_c := kernel.get_player_cell()
	_assert(kernel.sea_field.is_exit_cell(land_c) and kernel.tile_nav.is_walkable(land_c.x, land_c.y), "Exit cell is valid beach exit AND walkable in IsleTileNav")
	_assert(_nav_hash(kernel.tile_nav) == nav_h0, "IsleTileNav._walkable_bits hash is 100% unchanged after swim/dive/exit")

	# Reload mid-swim -> spawns strictly on land AND restores untraded same-day otter for live trading!
	kernel.enter_water(adj_sea)
	_assert(kernel.get_player_mode() == "swimming", "Re-entered water before reload test")
	var reload_utc := kernel.clock.get_effective_utc_sec() - kernel.clock.fixed_offset_sec
	_dispose_kernel(kernel)
	kernel = null
	var kernel2 := IsleKernelScript.new()
	root.add_child(kernel2)
	var bres2 := kernel2.boot(null, PackedStringArray(["--no-resident-gateway", "--isle-slot=ocean_s1", "--isle-seed=20260501", "--isle-sim-utc=%d" % reload_utc]), tmp_root)
	_assert(bool(bres2.get("ok", false)) and kernel2.get_player_mode() == "land", "Reloading mid-swim save spawns player safely on land")
	_assert(_nav_hash(kernel2.tile_nav) == nav_h0, "Reloaded IsleTileNav hash matches exact baseline")
	_assert(summoned_for_reload, "Daily first Scallop summoned sea otter before reload verification")
	if summoned_for_reload:
		_assert(kernel2.diving.otter_visible and kernel2.sea_field.is_swimmable_world(kernel2.diving.otter_active_pos.x, kernel2.diving.otter_active_pos.z), "Untraded same-day sea otter survives full save reload in open sea")
		var ot1 := kernel2.trade_with_otter()
		_assert(bool(ot1.get("ok", false)), "Post-reload otter trade succeeds with Mermaid DIY or Natural Pearl (got %s)" % JSON.stringify(ot1))
		kernel2.pockets.add_item("sea_scallop", 1)
		var ot2 := kernel2.trade_with_otter()
		_assert(not bool(ot2.get("ok", false)) and String(ot2.get("reason", "")) == "already_traded_today", "Second otter trade same gate_dk rejected: already_traded_today (got %s)" % JSON.stringify(ot2))

	# 4. Dual-res UI zero-overflow check for Critterpedia Tab 3 ("sea")
	for vp_sz in [Vector2(1320.0, 828.0), Vector2(540.0, 360.0)]:
		var cm := IsleCritterpediaModalScript.new()
		root.add_child(cm)
		cm.setup(kernel2.db, kernel2.critterpedia, kernel2.clock, null)
		cm.size = vp_sz
		cm.open_modal("sea")
		cm._compute_layout()
		var pr: Rect2 = cm._panel_rect
		_assert(pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= vp_sz.x + 0.5 and pr.end.y <= vp_sz.y + 0.5, "Critterpedia Tab 3 ('sea') fits cleanly inside %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		root.remove_child(cm)
		cm.free()

	_dispose_kernel(kernel2)
	_finish(kernel, tmp_root)


func _finish(kernel: Node, tmp_root: String = "") -> void:
	_dispose_kernel(kernel)
	if not tmp_root.is_empty():
		_cleanup_dir(ProjectSettings.globalize_path(tmp_root))
	print("ISLE_M5_OCEAN_%s pass=%d fail=%d" % ["PASS" if _fail == 0 else "FAIL", _pass, _fail])
	quit(0 if _fail == 0 else 1)
