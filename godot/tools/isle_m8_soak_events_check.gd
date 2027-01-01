extends SceneTree
## M8 Headless Verification Suite (Hardened for Astra v2 Sign-Off):
##   1. Real Disk v7 -> v8 Save Migration Proof
##   2. Calendar Math, Leap Year (2026 & 2028) & Exact Dec 31 -> Jan 1 00:00..05:00 Transitions
##   3. Full 365-Day Day-by-Day Rollover Soak (Day 1..366) Exercising ALL 8 Seasonal Events,
##      REAL reel_fish/swing_net Derby Paths, 40/40 Box-Full & Wallet-Full Conservation,
##      Clock Rollback Fences, Off-Island Isolation & Return Rebuild, Real Reaction Unlocks,
##      Design Delete CUSTOM Tile Cascade, October Shop Candy, & Bounded Caps
##   4. 20 Interleaved Disk Fault-Injection Stress Rounds + Comprehensive Corruption Validator Traps
##   5. Tri-Resolution (1320x828, 800x500, 540x360) Zero-Overflow & Zero-Internal-Overlap Audit
##      across ALL 8 IsleEventModal views (+ Fireworks Tab 1 & Locked-Button Guard) + Real HUD Rect Disjointness!

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleSeasonalEventsScript = preload("res://scripts/isle/facilities/isle_seasonal_events.gd")
const IsleEventModalScript = preload("res://scripts/isle/ui/isle_event_modal.gd")
const IsleHudScript = preload("res://scripts/isle/ui/isle_hud.gd")
const IsleReactionsUiScript = preload("res://scripts/isle/ui/isle_reactions_ui.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleCritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")

var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		printerr("  [FAIL] %s" % msg)


func _unix_for_local_ymd_hms(y: int, m: int, d: int, hh: int, mm: int, ss: int, tz_off: int) -> int:
	var yy := y - (1 if m <= 2 else 0)
	var era := int(floor(float(yy) / 400.0))
	var yoe := yy - era * 400
	var mp := m + (-3 if m > 2 else 9)
	var doy := int((153 * mp + 2) / 5) + d - 1
	var doe := yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
	var days := era * 146097 + doe - 719468
	var local_sec := days * 86400 + hh * 3600 + mm * 60 + ss
	return local_sec - tz_off


func _set_clock_local(k: Node, y: int, m: int, d: int, hh: int, mm: int = 0, ss: int = 0, advance_hw: bool = true) -> void:
	var clk: IsleClockScript = k.clock
	var utc := _unix_for_local_ymd_hms(y, m, d, hh, mm, ss, clk.timezone_offset_sec)
	clk.sim_now_utc_override = utc
	if advance_hw:
		var dk := clk.get_current_day_key()
		clk.last_day_key = dk
		clk.high_water_day_key = maxi(clk.high_water_day_key, dk)
		clk.last_observed_utc_sec = utc
		clk.high_water_utc_sec = maxi(clk.high_water_utc_sec, utc)
		clk.last_seen_local_sec = utc + clk.timezone_offset_sec


func _has_item_in_pockets_or_mailbox(k: Node, item_id: String) -> bool:
	if k.pockets.count_item(item_id) > 0:
		return true
	for l_v in k.mailbox.letters:
		var ld := l_v as Dictionary
		var att_v: Variant = ld.get("attachment", {})
		if att_v is Dictionary and String((att_v as Dictionary).get("item_id", "")) == item_id:
			return true
		if String(ld.get("item_id", "")) == item_id:
			return true
	return false


func _setup_biting_fish(k: Node, fish_id: String, uid: String) -> void:
	var pc: Vector2i = k.get_player_cell()
	var wpos: Vector3 = k.tile_map.cell_center_world(pc.x, pc.y + 1)
	k.fishing.active_shadows[uid] = {
		"uid": uid,
		"fish_id": fish_id,
		"habitat": "sea",
		"cell": Vector2i(pc.x, pc.y + 1),
		"shadow": 4,
		"price": k.db.get_sell_price(fish_id),
		"world_pos": wpos,
		"home_pos": wpos,
		"facing": Vector2(0.0, -1.0),
		"target_facing": Vector2(0.0, -1.0),
		"turn_timer": 1.0,
		"ai_state": "biting",
		"nibble_lunge": 0.36,
	}
	k.fishing.cast_state = "biting"
	k.fishing.cast_habitat = "sea"
	k.fishing.cast_bobber_cell = Vector2i(pc.x, pc.y + 1)
	k.fishing.cast_bobber_pos = wpos
	k.fishing.hooked_shadow_uid = uid
	k.fishing.state_timer = 1.2


func _setup_catchable_bug(k: Node, bug_id: String, uid: String) -> void:
	var fd: Vector2i = k._get_facing_cell_dir()
	var ppos: Vector3 = k.player_actor.current_anchor_pos
	var bpos := ppos + Vector3(float(fd.x) * 1.15, 0.25, float(fd.y) * 1.15)
	k.bugs.active_bugs[uid] = {
		"uid": uid,
		"bug_id": bug_id,
		"habitat": "flying",
		"cell": IsleTileMapScript.world_to_cell(bpos.x, bpos.z),
		"world_pos": bpos,
		"home_pos": bpos,
		"ai_state": "idle",
		"skittish": 0,
		"is_swarm": false,
		"phase": 0.0,
	}


func _dispose_kernel(k: Node) -> void:
	if k == null or not is_instance_valid(k):
		return
	if k.has_method("shutdown_kernel"):
		k.call("shutdown_kernel")
	if k.get_parent() != null:
		k.get_parent().remove_child(k)
	k.free()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== MaiValley ACNH M8 Seasonal Events, 365-Day Soak, Fault-Injection & Tri-Res Check ===")
	var tmp_root := "user://tmp_m8_soak_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tmp_root))
	var boot_tz_off := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var boot_start_utc := _unix_for_local_ymd_hms(2026, 1, 1, 10, 0, 0, boot_tz_off)

	# === 1. Real Disk v7 -> v8 Save Migration Proof ===
	var k_seed := IsleKernelScript.new()
	root.add_child(k_seed)
	var b_seed := k_seed.boot(null, PackedStringArray(["--isle", "--isle-slot=mig_v7", "--isle-seed=20260808", "--isle-sim-utc=%d" % boot_start_utc, "--isle-skip-onboarding", "--no-resident-gateway"]), tmp_root)
	_assert(bool(b_seed.get("ok", false)), "M8 seed island boots cleanly")
	var snap_v8: Dictionary = k_seed.session.export_world_dict()
	var mods_v7: Dictionary = (snap_v8["modules"] as Dictionary).duplicate(true)
	mods_v7.erase("seasonal_events")
	snap_v8["modules"] = mods_v7
	var v7_dir := ProjectSettings.globalize_path(tmp_root + "/mig_v7")
	var v7_path := v7_dir.path_join("isle.json")
	var v7_env := IsleSaveScript.build_envelope(snap_v8, 2, 7)
	var f_v7 := FileAccess.open(v7_path, FileAccess.WRITE)
	f_v7.store_string(JSON.stringify(v7_env))
	f_v7.close()
	var bak_p := v7_dir.path_join("isle.json.bak")
	if FileAccess.file_exists(bak_p):
		DirAccess.remove_absolute(bak_p)
	_dispose_kernel(k_seed)

	var k_mig := IsleKernelScript.new()
	root.add_child(k_mig)
	var b_mig := k_mig.boot(null, PackedStringArray(["--isle", "--isle-slot=mig_v7", "--isle-sim-utc=%d" % boot_start_utc, "--no-resident-gateway"]), tmp_root)
	_assert(bool(b_mig.get("ok", false)) and not k_mig.session.read_only, "Real disk v7 save migrates cleanly to v8 read-write")
	_assert(int(b_mig.get("migrated_from", 0)) == 7 and IsleSaveScript.CURRENT_VERSION == 9, "Migration reports migrated_from=7 -> CURRENT_VERSION=9")
	_assert(k_mig._validate_cross_module_consistency() == "", "Migrated v7 -> v8 save passes cross-module consistency")
	_dispose_kernel(k_mig)

	# === 2. Calendar Math, Leap Year (2026 & 2028) & Midnight Countdown Boundary Proofs ===
	_assert(not IsleSeasonalEventsScript.is_leap_year(2026) and IsleSeasonalEventsScript.is_leap_year(2028), "Leap-year math: 2026 common, 2028 leap")
	_assert(IsleSeasonalEventsScript.days_in_month(2026, 2) == 28 and IsleSeasonalEventsScript.days_in_month(2028, 2) == 29, "Feb days exact for 2026 (28) & 2028 (29)")
	_assert(IsleSeasonalEventsScript.gregorian_weekday(2028, 2, 29) == 2 and IsleSeasonalEventsScript.gregorian_weekday(2028, 3, 1) == 3, "Leap day 2028-02-29 (Tue) -> 2028-03-01 (Wed) contiguous")
	_assert(IsleSeasonalEventsScript.nth_weekday_of_month(2026, 1, 6, 2) == 10, "2026 Jan 2nd Saturday = Jan 10")
	_assert(IsleSeasonalEventsScript.nth_weekday_of_month(2026, 4, 6, 2) == 11, "2026 Apr 2nd Saturday = Apr 11")
	_assert(IsleSeasonalEventsScript.nth_weekday_of_month(2026, 7, 6, 2) == 11, "2026 Jul 2nd Saturday = Jul 11")
	_assert(IsleSeasonalEventsScript.nth_weekday_of_month(2026, 10, 6, 2) == 10, "2026 Oct 2nd Saturday = Oct 10")
	_assert(IsleSeasonalEventsScript.nth_weekday_of_month(2026, 6, 6, 4) == 27, "2026 Jun 4th Saturday = Jun 27")
	_assert(IsleSeasonalEventsScript.nth_weekday_of_month(2026, 11, 4, 4) == 26, "2026 Nov 4th Thursday = Nov 26")

	var tz := 28800
	var ev_pre_mid := IsleSeasonalEventsScript.evaluate_event_for_local_sec(_unix_for_local_ymd_hms(2026, 12, 31, 23, 59, 59, tz) + tz, "north", false)
	var ev_at_mid := IsleSeasonalEventsScript.evaluate_event_for_local_sec(_unix_for_local_ymd_hms(2027, 1, 1, 0, 0, 0, tz) + tz, "north", false)
	var ev_end_mid := IsleSeasonalEventsScript.evaluate_event_for_local_sec(_unix_for_local_ymd_hms(2027, 1, 1, 0, 59, 59, tz) + tz, "north", false)
	var ev_post_01 := IsleSeasonalEventsScript.evaluate_event_for_local_sec(_unix_for_local_ymd_hms(2027, 1, 1, 1, 0, 0, tz) + tz, "north", false)
	var ev_jan1_05 := IsleSeasonalEventsScript.evaluate_event_for_local_sec(_unix_for_local_ymd_hms(2027, 1, 1, 5, 0, 0, tz) + tz, "north", false)
	_assert(String(ev_pre_mid["id"]) == "nye_countdown" and String(ev_pre_mid["phase"]) == "countdown" and String(ev_pre_mid["countdown_text"]) == "00:00:01", "Dec 31 23:59:59 -> countdown 00:00:01")
	_assert(String(ev_at_mid["id"]) == "nye_countdown" and String(ev_at_mid["phase"]) == "celebration" and String(ev_at_mid["countdown_text"]) == "2027" and int(ev_at_mid["celebration_year"]) == 2027, "Jan 1 00:00:00 -> celebration 2027")
	_assert(String(ev_end_mid["id"]) == "nye_countdown" and String(ev_end_mid["phase"]) == "celebration", "Jan 1 00:59:59 -> still celebration")
	_assert(not bool(ev_post_01["active"]), "Jan 1 01:00:00 -> NYE concluded cleanly")
	_assert(not bool(ev_jan1_05["active"]) and int(ev_jan1_05["year"]) == 2027 and int(ev_jan1_05["month"]) == 1 and int(ev_jan1_05["day"]) == 1, "Jan 1 05:00:00 -> new 2027 game-day")
	# Flagship Spring Festival Lunar Calendar Proofs (2026 丙午马年 & 2027 丁未羊年)
	var ev_cny_eve := IsleSeasonalEventsScript.evaluate_event_for_local_sec(_unix_for_local_ymd_hms(2026, 2, 16, 20, 0, 0, tz) + tz, "north", false)
	var ev_cny_d1 := IsleSeasonalEventsScript.evaluate_event_for_local_sec(_unix_for_local_ymd_hms(2026, 2, 17, 10, 0, 0, tz) + tz, "north", false)
	var ev_cny_2027 := IsleSeasonalEventsScript.evaluate_event_for_local_sec(_unix_for_local_ymd_hms(2027, 2, 6, 10, 0, 0, tz) + tz, "north", false)
	_assert(String(ev_cny_eve["id"]) == "spring_festival" and String(ev_cny_eve["phase"]) == "eve" and String(ev_cny_eve["lunar_label"]) == "丙午马年" and bool(ev_cny_eve["fireworks_evening"]), "2026-02-16 20:00 -> Spring Festival Eve (丙午马年) with evening fireworks")
	_assert(String(ev_cny_d1["id"]) == "spring_festival" and String(ev_cny_d1["phase"]) == "new_year_day" and int(ev_cny_d1["spring_day_index"]) == 1, "2026-02-17 10:00 -> Spring Festival Day 1 (正月初一)")
	_assert(String(ev_cny_2027["id"]) == "spring_festival" and String(ev_cny_2027["lunar_label"]) == "丁未羊年", "2027-02-06 10:00 -> 2027 Spring Festival (丁未羊年)")

	# === 3. Full 365-Day Day-by-Day Rollover Soak (2026-01-01 -> 2027-01-01) + All 8 Seasonal Events ===
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bk := kernel.boot(null, PackedStringArray(["--isle", "--isle-slot=soak_365", "--isle-seed=20260808", "--isle-skip-onboarding", "--no-resident-gateway", "--isle-sim-utc=%d" % boot_start_utc]), tmp_root)
	_assert(bool(bk.get("ok", false)), "Soak island booted cleanly")
	# Drop-pool isolation proof: M8 seasonal_event furniture excluded from ordinary furniture drop pool!
	var drop_pool := kernel.db.get_furniture_drop_pool()
	var leak_m8 := false
	for d_iid in drop_pool:
		if kernel.db.item_has_tag(d_iid, "seasonal_event"):
			leak_m8 = true; break
	_assert(not leak_m8, "Opus G5: M8 seasonal_event furniture strictly excluded from ordinary drop pool")
	var ord_diys := kernel.diy.get_unlearned_recipe_ids(false, false)
	_assert(not ord_diys.has("diy_outdoor_picnic_set") and not ord_diys.has("diy_harvest_chair") and not ord_diys.has("diy_gift_pile"), "Seasonal DIYs strictly excluded from ordinary year-round bottle pool")

	var tz_k: int = kernel.clock.timezone_offset_sec
	var start_utc := _unix_for_local_ymd_hms(2026, 1, 1, 10, 0, 0, tz_k)
	kernel.clock.initialize_fresh("north", start_utc)
	kernel.wallet.add_pocket_bells(50000, false)

	var seen_events: Dictionary = {}
	var max_weeds := 0
	var max_flowers := 0
	var max_gyroids := 0
	var max_letters := 0
	var soak_consist_ok := true
	var tested_cherry := false
	var tested_spring := false
	var tested_fish := false
	var tested_bug := false
	var tested_fireworks := false
	var tested_oct_candy := false
	var tested_pumpkin := false
	var tested_harvest := false
	var tested_winter := false
	var tested_dec25 := false
	var tested_nye := false

	for day_off in range(366):
		var day_utc := start_utc + day_off * 86400
		kernel.clock.sim_now_utc_override = day_utc
		var ro_r := kernel.check_and_apply_day_rollover()
		if not bool(ro_r.get("ok", false)):
			soak_consist_ok = false
			break
		var cur_dk := kernel.clock.get_current_day_key()
		var gdt := IsleClockScript.get_game_day_datetime(cur_dk)
		var gy := int(gdt["year"]); var gm := int(gdt["month"]); var gd := int(gdt["day"])

		for probe_h in [10, 19, 23]:
			var probe_ev := IsleSeasonalEventsScript.evaluate_event_for_local_sec(_unix_for_local_ymd_hms(gy, gm, gd, probe_h, 30, 0, tz_k) + tz_k, "north", false)
			if bool(probe_ev.get("active", false)):
				seen_events[String(probe_ev["id"])] = true

		# Flagship Event 9: Spring Festival (2026-02-16 Eve 20:00 -> Red Envelope, Full-Roster 拜年 + bow_new_year, 6-item 年货抽签!)
		if not tested_spring and gm == 2 and gd == 16:
			tested_spring = true
			var prev_u_sp := kernel.clock.sim_now_utc_override
			_set_clock_local(kernel, 2026, 2, 16, 20, 0, 0, false)
			kernel.pockets.unequip()
			kernel.pockets.slots.fill({})
			# Wallet+ABD full guard: red envelope MUST refuse without consuming yearly claim!
			var sp_old_p := kernel.wallet.pocket_bells
			var sp_old_a := kernel.wallet.abd_bells
			kernel.wallet.pocket_bells = IsleWalletScript.POCKET_BELLS_CAP
			kernel.wallet.abd_bells = IsleWalletScript.ABD_CAP
			var sp_env_full := kernel.claim_spring_red_envelope_op()
			_assert(not bool(sp_env_full.get("ok", true)) and String(sp_env_full.get("reason", "")) == "wallet_and_abd_full" and kernel.seasonal_events.spring_envelope_max_year < 2026, "Spring Festival red envelope refuses at wallet+ABD cap without consuming claim")
			kernel.wallet.pocket_bells = sp_old_p
			kernel.wallet.abd_bells = sp_old_a
			var sp_env_1 := kernel.claim_spring_red_envelope_op()
			var sp_env_2 := kernel.claim_spring_red_envelope_op()
			_assert(bool(sp_env_1.get("ok", false)) and kernel.wallet.pocket_bells == sp_old_p + 1688 and _has_item_in_pockets_or_mailbox(kernel, "item_red_envelope") and _has_item_in_pockets_or_mailbox(kernel, "item_spring_lantern_hand"), "Spring Festival red envelope credits 1,688 Bells + red envelope + glowing palace lantern")
			_assert(not bool(sp_env_2.get("ok", true)) and String(sp_env_2.get("reason", "")) == "red_envelope_already_claimed", "Spring Festival red envelope strictly once per lunar year")
			# Reject forged villager ID outside roster!
			var sp_bad_v := kernel.greet_spring_villager_op("ghost_villager_99")
			_assert(not bool(sp_bad_v.get("ok", true)) and String(sp_bad_v.get("reason", "")) == "invalid_villager", "Spring Festival 拜年 rejects unknown villager ID")
			# Greet all island residents -> unlocks furn_spring_lion_arch, +1000 Miles & persists bow_new_year reaction!
			var sp_miles_pre := kernel.wallet.miles
			var sp_all_done := false
			for svid_k in kernel.villagers.roster.keys():
				var sgr := kernel.greet_spring_villager_op(String(svid_k))
				if bool(sgr.get("all_done", false)):
					sp_all_done = true
			_assert(sp_all_done and kernel.wallet.miles == sp_miles_pre + 1000 and _has_item_in_pockets_or_mailbox(kernel, "furn_spring_lion_arch") and kernel.villagers.unlocked_reactions.has("bow_new_year"), "Spring Festival full-roster 拜年 awards +1,000 Miles, furn_spring_lion_arch & persists 'bow_new_year' reaction")
			# 6-item Spring Fair draw -> 6 UNIQUE items with zero duplicates in 1 cycle!
			var sf_seen: Dictionary = {}
			for _sfi in range(6):
				var sfr := kernel.draw_spring_fair_op()
				if bool(sfr.get("ok", false)):
					sf_seen[String(sfr.get("item_id", ""))] = true
			_assert(sf_seen.size() == 6, "Spring Festival fair draws all 6 unique festive items in 1 cycle (got %d)" % sf_seen.size())
			kernel.clock.sim_now_utc_override = prev_u_sp

		# Exercise Event 1: Cherry Blossom (Apr 3) — Normal catch, clock rollback block, balloon rollback guard, off-island isolation!
		if not tested_cherry and gm == 4 and gd == 3:
			tested_cherry = true
			_assert(kernel.diy.is_learned("diy_outdoor_picnic_set"), "Cherry Blossom rollover auto-grants `diy_outdoor_picnic_set`")
			var ppos_c: Vector3 = kernel.player_actor.current_anchor_pos
			kernel.seasonal_events.spawn_petal_at(ppos_c + Vector3(0.0, 0.0, 1.2))
			var catch_p := kernel.seasonal_events.try_catch_petal_with_net(ppos_c, Vector2(0.0, 1.0), kernel.clock, kernel.pockets, kernel.nook_miles)
			_assert(bool(catch_p.get("ok", false)) and kernel.pockets.count_item("cherry_blossom_petal") >= 1, "Cherry Blossom net catches swirling 3D sakura petal")
			# Clock rollback MUST block petal catching AND Cherry Blossom balloon DIY boost!
			var saved_cb_u := kernel.clock.sim_now_utc_override
			var saved_cb_hw := kernel.clock.high_water_day_key
			kernel.clock.high_water_day_key = cur_dk + 5
			kernel.seasonal_events.spawn_petal_at(ppos_c + Vector3(0.0, 0.0, 1.1))
			var rb_pet := kernel.seasonal_events.try_catch_petal_with_net(ppos_c, Vector2(0.0, 1.0), kernel.clock, kernel.pockets, kernel.nook_miles)
			_assert(not bool(rb_pet.get("ok", false)) and String(rb_pet.get("reason", "")) == "clock_rolled_back", "Clock rollback strictly blocks Cherry Blossom petal catching")
			var rb_diy_hits := 0
			kernel.pockets.unequip()
			for _bi_rb in range(12):
				kernel.pockets.slots[0] = {"id": "balloon_present", "qty": 1, "variant": "", "meta": {"color": "red", "loot_seed": 700 + _bi_rb * 19}}
				var b_rew := kernel.sky_gifts.open_present(0, kernel.pockets, kernel.wallet, kernel.diy, kernel.db, kernel.session.world_seed + _bi_rb * 19, kernel.seasonal_events, kernel.clock)
				var r_md: Dictionary = b_rew.get("meta", {}) as Dictionary
				var rid_rb := String(r_md.get("recipe_id", ""))
				if String(b_rew.get("reward_id", "")) == "diy_recipe_card" and not rid_rb.is_empty() and bool(kernel.db.get_recipe(rid_rb).get("seasonal_locked", false)):
					rb_diy_hits += 1
			_assert(rb_diy_hits == 0, "Clock rollback strictly blocks Cherry Blossom balloon DIY drop boost (hits=%d)" % rb_diy_hits)
			kernel.clock.high_water_day_key = saved_cb_hw
			kernel.clock.sim_now_utc_override = saved_cb_u
			# Off-island isolation: mystery tour clears active petals & blocks swing_net petal catch!
			kernel.seasonal_events.spawn_petal_at(ppos_c + Vector3(0.0, 0.0, 1.1))
			kernel._clear_outdoor_critter_runtime()
			_assert(kernel.seasonal_events.active_petals.is_empty() and kernel.seasonal_events.live_bursts.is_empty(), "_clear_outdoor_critter_runtime clears active_petals & live_bursts")
			var fd_cb: Vector2i = kernel._get_facing_cell_dir()
			kernel.mystery_tour.is_active = true
			kernel.seasonal_events.spawn_petal_at(ppos_c + Vector3(float(fd_cb.x) * 1.1, 0.0, float(fd_cb.y) * 1.1))
			var pet_before_tour := kernel.pockets.count_item("cherry_blossom_petal")
			kernel._last_context_target = {"kind": "swing_net"}
			kernel._on_world_interact()
			_assert(kernel.pockets.count_item("cherry_blossom_petal") == pet_before_tour, "Off-island swing_net cannot catch main-island sakura petals")
			var off_derby := kernel.start_seasonal_derby_op("fish")
			_assert(not bool(off_derby.get("ok", true)) and String(off_derby.get("reason", "")) == "must_be_main_island_outdoor", "Off-island blocks main-island M8 plaza derby start")
			kernel.mystery_tour.is_active = false
			kernel.seasonal_events.active_petals.clear()
			# Craft all 6 Cherry Blossom DIYs!
			kernel.pockets.unequip()
			kernel.pockets.slots.fill({})
			kernel.pockets.add_item("cherry_blossom_petal", 40)
			kernel.pockets.add_item("wood_hard", 10)
			kernel.pockets.add_item("clay", 10)
			kernel.pockets.add_item("tree_branch", 10)
			kernel.pockets.add_item("stone", 15)
			var cb_crafted := 0
			for cb_rid in (kernel.db.get_seasonal_event("cherry_blossom").get("diy_pool", []) as Array):
				kernel.diy.learn_recipe(String(cb_rid))
				var cr_cb := kernel.diy.craft_on(String(cb_rid), kernel.pockets, "craft", kernel.nook_miles, 1)
				if bool(cr_cb.get("ok", false)):
					cb_crafted += 1
			_assert(cb_crafted == 6, "All 6 Cherry Blossom seasonal DIYs craft cleanly (crafted=%d)" % cb_crafted)

		# Exercise Event 2: Fishing Tourney (Apr 11 2nd Sat, 10:00) — REAL reel_fish path, 40/40 box-full, wallet-full sell reject, claim & rollback!
		if not tested_fish and gm == 4 and gd == 11:
			tested_fish = true
			kernel.pockets.unequip()
			kernel.pockets.slots.fill({})
			var add_rod1 := kernel.pockets.add_item("tool_rod", 1)
			_assert(bool(add_rod1.get("ok", false)) and kernel.pockets.count_item("tool_rod") == 1, "Equipped valid catalog fishing rod 'tool_rod' for Fishing Tourney derby 1")
			kernel.pockets.equipped_slot = 0
			var b_before := kernel.wallet.pocket_bells
			var st1 := kernel.start_seasonal_derby_op("fish")
			_assert(bool(st1.get("ok", false)) and int(st1.get("fee", -1)) == 0 and kernel.wallet.pocket_bells == b_before, "Fishing Tourney 1st derby entry is FREE")
			# REAL reel_fish catches (3 catches) -> go straight into fish_derby_box without touching pockets AND pass strict validator!
			var pock_fish_before := kernel.pockets.count_item("fish_red_snapper")
			for rci in range(3):
				_setup_biting_fish(kernel, "fish_red_snapper", "m8_real_f_%d" % rci)
				kernel._last_context_target = {"kind": "reel_fish"}
				kernel._on_world_interact()
			_assert(kernel.seasonal_events.fish_derby_box.size() == 3 and kernel.pockets.count_item("fish_red_snapper") == pock_fish_before, "REAL reel_fish diverts 3 caught fish straight to fish_derby_box with ZERO pocket consumption bugs")
			_assert(kernel.seasonal_events.validate_state(kernel.designs, kernel.db).is_empty(), "Real procedural fish in fish_derby_box (incl. small 0.90x or rare variants) pass strict validate_state")
			# Claim all 3 fish back to pockets and verify EXACT 3-fish multiset of (length_mm, variant) preserved!
			var expected_sig: Array[String] = []
			for bf_v in kernel.seasonal_events.fish_derby_box:
				var bf := bf_v as Dictionary
				var bmd := bf.get("meta", {}) as Dictionary
				expected_sig.append("%d|%s" % [int(bmd.get("length_mm", -1)), String(bf.get("variant", ""))])
			expected_sig.sort()
			var claim_1 := kernel.empty_seasonal_derby_box_op("fish", "claim")
			_assert(bool(claim_1.get("ok", false)) and int(claim_1.get("moved", 0)) == 3 and kernel.pockets.count_item("fish_red_snapper") == 3, "Derby box 'claim' transfers all 3 fish back into pockets preserving instance metadata")
			var claimed_sig: Array[String] = []
			for sl in kernel.pockets.slots:
				if sl is Dictionary and String((sl as Dictionary).get("id", "")) == "fish_red_snapper":
					var smd: Dictionary = (sl as Dictionary).get("meta", {}) as Dictionary
					var s_var := String((sl as Dictionary).get("variant", ""))
					claimed_sig.append("%d|%s" % [int(smd.get("length_mm", -1)), s_var])
			claimed_sig.sort()
			_assert(claimed_sig == expected_sig and claimed_sig.size() == 3, "Claimed derby fish retains EXACT 3-fish multiset of procedural (length_mm, variant)")
			var set1 := kernel.settle_seasonal_derby_op()
			_assert(bool(set1.get("ok", false)) and int(set1.get("points_earned", 0)) == 5 and int(set1.get("bonus", 0)) == 2, "3 real reel_fish catches awards exactly 5 pts (3 + 2 bonus)")

			# 2nd derby charges 500 Bells + 40/40 BOX-FULL REAL CATCH CONSERVATION TEST!
			kernel.pockets.unequip()
			kernel.pockets.slots.fill({})
			var add_rod2 := kernel.pockets.add_item("tool_rod", 1)
			_assert(bool(add_rod2.get("ok", false)) and kernel.pockets.count_item("tool_rod") == 1, "Equipped valid catalog fishing rod 'tool_rod' for Fishing Tourney derby 2")
			kernel.pockets.equipped_slot = 0
			var st2 := kernel.start_seasonal_derby_op("fish")
			_assert(bool(st2.get("ok", false)) and int(st2.get("fee", 0)) == 500 and kernel.wallet.pocket_bells == b_before - 500, "Fishing Tourney 2nd entry charges 500 Bells")
			for f40 in range(40):
				kernel.seasonal_events.record_derby_catch("fish", "fish_sea_bass", 400, {}, "normal", kernel.db)
			_assert(kernel.seasonal_events.fish_derby_box.size() == 40 and not kernel.seasonal_events.can_box_derby_catch("fish"), "Derby box fills cleanly to 40/40")
			var rounds_pre_41 := kernel.seasonal_events.derby_catches_round
			_setup_biting_fish(kernel, "fish_red_snapper", "m8_real_f_41")
			kernel._last_context_target = {"kind": "reel_fish"}
			kernel._on_world_interact()
			_assert(kernel.seasonal_events.fish_derby_box.size() == 40 and kernel.pockets.count_item("fish_red_snapper") == 1 and kernel.seasonal_events.derby_catches_round == rounds_pre_41 + 1, "P0-03: 41st real catch when derby box is 40/40 lands safely in pockets & still increments round catches")
			kernel.settle_seasonal_derby_op()

			# P0-02: Wallet + ABD FULL -> sell_premium MUST FAIL AND KEEP ALL 40 FISH IN BOX!
			var old_pb := kernel.wallet.pocket_bells
			var old_ab := kernel.wallet.abd_bells
			kernel.wallet.pocket_bells = IsleWalletScript.POCKET_BELLS_CAP
			kernel.wallet.abd_bells = IsleWalletScript.ABD_CAP
			var full_sell := kernel.empty_seasonal_derby_box_op("fish", "sell_premium")
			_assert(not bool(full_sell.get("ok", true)) and kernel.seasonal_events.fish_derby_box.size() == 40, "P0-02: Full wallet+ABD rejects derby box sell with ZERO lost items (box stays 40/40)")
			kernel.wallet.pocket_bells = old_pb
			kernel.wallet.abd_bells = old_ab

			# Clock rollback MUST block derby box sell_premium too!
			var saved_u := kernel.clock.sim_now_utc_override
			kernel.clock.sim_now_utc_override = saved_u - 86400 * 2
			kernel.clock.evaluate_rollover()
			var rb_sell := kernel.empty_seasonal_derby_box_op("fish", "sell_premium")
			_assert(not bool(rb_sell.get("ok", true)) and String(rb_sell.get("reason", "")) == "clock_rolled_back" and kernel.seasonal_events.fish_derby_box.size() == 40, "Clock rollback strictly blocks derby box sell_premium")
			var rb_st := kernel.start_seasonal_derby_op("fish")
			_assert(not bool(rb_st.get("ok", false)) and String(rb_st.get("reason", "")) == "clock_rolled_back", "Clock rollback blocks Fishing Tourney derby entry")
			kernel.clock.sim_now_utc_override = saved_u
			kernel.clock.clock_rollback_event_id = 0

			# Normal 1.5x sell of 40 sea bass (40 * 400 * 1.5 = 24,000 Bells)!
			var sell_b := kernel.empty_seasonal_derby_box_op("fish", "sell_premium")
			_assert(bool(sell_b.get("ok", false)) and int(sell_b.get("bells", 0)) == 24000 and kernel.seasonal_events.fish_derby_box.is_empty(), "Fishing Tourney 40-fish box sells at exact 1.5x (24,000 Bells)")

			# Push to 305 pts with FULL 20/20 pockets -> Bronze/Silver/Gold trophies auto-mailed + 8 unique swag items!
			kernel.pockets.unequip()
			for pi in range(kernel.pockets.capacity):
				kernel.pockets.slots[pi] = {"id": "stone", "qty": 30, "variant": "", "meta": {}}
			kernel.seasonal_events.fish_pts_balance = 295
			kernel.seasonal_events.fish_pts_lifetime = 295
			kernel.start_seasonal_derby_op("fish")
			for _ci2 in range(4):
				kernel.seasonal_events.record_derby_catch("fish", "fish_sea_bass", 400, {}, "normal", kernel.db)
			var set_tr := kernel.settle_seasonal_derby_op()
			var ntr: Array = set_tr.get("new_trophies", []) as Array
			_assert(ntr.size() == 3 and kernel.seasonal_events.fish_trophies_awarded == ["bronze", "silver", "gold"], "Crossing 100/200/300 awards Bronze/Silver/Gold Fishing Trophies (got ntr=%d ok=%s reason=%s)" % [ntr.size(), str(set_tr.get("ok", false)), String(set_tr.get("reason", ""))])
			_assert(not ntr.is_empty() and String((ntr[0] as Dictionary).get("delivered_to", "")) == "mailbox", "Full-pocket Fishing Trophy safely delivered to IsleMailbox")
			var swag_seen: Dictionary = {}
			for _swi in range(8):
				var swr := kernel.redeem_seasonal_swag_op("fish")
				if bool(swr.get("ok", false)):
					swag_seen[String(swr.get("item_id", ""))] = true
			_assert(swag_seen.size() == 8, "80 Fishing Tourney pts redeem 8 unique swag items with zero duplicates (got %d)" % swag_seen.size())
			kernel.empty_seasonal_derby_box_op("fish", "sell_premium")
			kernel.pockets.unequip()
			kernel.pockets.slots.fill({})

		# Exercise Event 3: Bug-Off (Jun 27 4th Sat, 10:00) — REAL swing_net derby path!
		if not tested_bug and gm == 6 and gd == 27:
			tested_bug = true
			kernel.pockets.unequip()
			kernel.pockets.slots.fill({})
			kernel.pockets.add_item("tool_net", 1)
			kernel.pockets.equipped_slot = 0
			var bs1 := kernel.start_seasonal_derby_op("bug")
			_assert(bool(bs1.get("ok", false)) and int(bs1.get("fee", -1)) == 0, "Bug-Off 1st entry is FREE")
			for bi_r in range(3):
				_setup_catchable_bug(kernel, "bug_common_butterfly", "m8_real_b_%d" % bi_r)
				kernel._last_context_target = {"kind": "swing_net"}
				kernel._on_world_interact()
			_assert(kernel.seasonal_events.bug_derby_box.size() == 3 and kernel.pockets.count_item("bug_common_butterfly") == 0, "REAL swing_net diverts 3 caught bugs straight to bug_derby_box without touching pockets")
			var bset := kernel.settle_seasonal_derby_op()
			_assert(bool(bset.get("ok", false)) and int(bset.get("points_earned", 0)) == 5, "Bug-Off 3 real catches awards 5 pts (3 + 2 bonus)")
			kernel.seasonal_events.bug_pts_balance = 295
			kernel.seasonal_events.bug_pts_lifetime = 295
			kernel.start_seasonal_derby_op("bug")
			for _bi2 in range(4):
				kernel.seasonal_events.record_derby_catch("bug", "bug_common_butterfly", 160, {"cm": 6.0}, "classic", kernel.db)
			kernel.settle_seasonal_derby_op()
			_assert(kernel.seasonal_events.bug_trophies_awarded == ["bronze", "silver", "gold"], "Bug-Off awards Bronze/Silver/Gold trophies at 100/200/300")
			kernel.empty_seasonal_derby_box_op("bug", "sell_premium")

		# Exercise Event 4: August Fireworks Show (Aug 2 Sun, 20:15) — ZERO skipped queue slots + CUSTOM tile delete cascade + Mystery Island return stage rebuild!
		if not tested_fireworks and gm == 8 and gd == 2:
			tested_fireworks = true
			var prev_u_fw := kernel.clock.sim_now_utc_override
			_set_clock_local(kernel, 2026, 8, 2, 20, 15, 0, false)
			var r_seen: Dictionary = {}
			for _ri in range(8):
				var rr := kernel.draw_firework_raffle_op()
				if bool(rr.get("ok", false)):
					r_seen[String(rr.get("item_id", ""))] = true
			_assert(r_seen.size() == 8, "August Fireworks raffle draws all 8 unique toys in 1 cycle (got %d)" % r_seen.size())
			while kernel.designs.slots.size() < 5:
				var di_n := kernel.designs.slots.size()
				kernel.designs.save_slot("fw_slot_%d" % di_n, "s16", "星花%d" % (di_n + 1), PackedInt32Array())
			# Prove 4-slot queue emits ALL 4 slots [0,1,2,3] without skipping odd indices!
			kernel.set_firework_queue_op([0, 1, 2, 3])
			kernel.seasonal_events.firework_cursor = 0
			kernel.seasonal_events.live_bursts.clear()
			var emitted_custom_slots: Array[int] = []
			for _bseq in range(8):
				var b_d := kernel.seasonal_events.spawn_firework_burst(Vector3.ZERO, kernel.designs, false)
				if int(b_d.get("mode", 0)) == 1:
					emitted_custom_slots.append(int(b_d.get("slot_idx", -1)))
			_assert(emitted_custom_slots == [0, 1, 2, 3], "Fireworks custom queue emits ALL 4 custom patterns [0,1,2,3] with zero skipped slots (got %s)" % str(emitted_custom_slots))
			# Queue 10 slots + paint a CUSTOM tile referencing slot #2 -> delete slot #2 -> verify BOTH queue cascade AND tile_map CUSTOM tile cleanup!
			var q_res := kernel.set_firework_queue_op([0, 1, 2, 3, 4, 0, 1, 2, 3, 4])
			_assert(bool(q_res.get("ok", false)) and kernel.seasonal_events.firework_queue.size() == 10, "Fireworks queue accepts 10 valid IsleDesigns slots")
			var del_id := String((kernel.designs.slots[2] as Dictionary).get("id", ""))
			var test_c := kernel.tile_map.get_plaza_origin() + Vector2i(0, 7)
			kernel.designs.ground["%d,%d" % [test_c.x, test_c.y]] = del_id
			kernel.tile_map.set_path(test_c.x, test_c.y, IsleTileMapScript.PathKind.CUSTOM)
			var del_r := kernel.delete_design_slot_op(del_id)
			_assert(bool(del_r.get("ok", false)) and kernel.seasonal_events.validate_state(kernel.designs, kernel.db).is_empty() and kernel.seasonal_events.firework_queue.size() == 8 and kernel.tile_map.get_path(test_c.x, test_c.y) == IsleTileMapScript.PathKind.NONE, "Deleting design slot cascades firework_queue AND clears painted CUSTOM tiles on tile_map")
			# Prove WorldProps rebuild_landmarks hides festival stage on Mystery Island and restores it on return!
			var wp_test := kernel.world_props
			var ev_fw_live := kernel.seasonal_events.evaluate_active_event(kernel.clock, kernel.db)
			wp_test.sync_m8_festival_props(ev_fw_live, kernel.seasonal_events, kernel.designs, kernel.clock.get_season_id())
			var had_stage_1 := wp_test._m8_festival_root != null and is_instance_valid(wp_test._m8_festival_root) and (wp_test._events_root == null or wp_test._events_root.visible)
			wp_test.rebuild_landmarks(kernel.onboarding, kernel.town_hall, kernel.villagers, true)
			var hidden_on_tour := wp_test._events_root != null and not wp_test._events_root.visible
			wp_test.rebuild_landmarks(kernel.onboarding, kernel.town_hall, kernel.villagers, false)
			wp_test.sync_m8_festival_props(ev_fw_live, kernel.seasonal_events, kernel.designs, kernel.clock.get_season_id())
			var had_stage_2 := wp_test._m8_festival_root != null and is_instance_valid(wp_test._m8_festival_root) and (wp_test._events_root == null or wp_test._events_root.visible)
			_assert(had_stage_1 and hidden_on_tour and had_stage_2, "WorldProps.rebuild_landmarks hides festival stage on Mystery Island and cleanly restores it on return")
			kernel.clock.sim_now_utc_override = prev_u_fw

		# Exercise Event 5a: October Daily Candy Limit (Oct 15)
		if not tested_oct_candy and gm == 10 and gd == 15:
			tested_oct_candy = true
			kernel.pockets.unequip()
			kernel.pockets.slots.fill({})
			var c1 := kernel.buy_october_candy_op()
			var c2 := kernel.buy_october_candy_op()
			_assert(bool(c1.get("ok", false)) and not bool(c2.get("ok", false)) and String(c2.get("reason", "")) == "daily_candy_limit_reached", "October shop enforces 1 item_candy per day")

		# Exercise Event 5b: Pumpkin Night (Oct 31, 19:30) + REAL villager reaction persistence!
		if not tested_pumpkin and gm == 10 and gd == 31:
			tested_pumpkin = true
			var prev_u_p := kernel.clock.sim_now_utc_override
			_set_clock_local(kernel, 2026, 10, 31, 19, 30, 0, false)
			kernel.pockets.add_item("item_candy", 4)
			var vil_k := String(kernel.villagers.roster.keys()[0]) if not kernel.villagers.roster.is_empty() else "starter_uchi"
			var tr_v := kernel.trade_pumpkin_candy_op(vil_k, "item_candy")
			_assert(bool(tr_v.get("ok", false)) and String(tr_v.get("reward_item", "")) == "item_lollipop" and kernel.villagers.unlocked_reactions.has("haunt"), "Pumpkin Night villager candy trade yields item_lollipop & persists 'haunt' in villagers.unlocked_reactions")
			var tr_h1 := kernel.trade_pumpkin_candy_op("host_nanguajue", "item_lollipop")
			kernel.pockets.add_item("item_lollipop", 1)
			var tr_h2 := kernel.trade_pumpkin_candy_op("host_nanguajue", "item_lollipop")
			_assert(bool(tr_h1.get("ok", false)) and String(tr_h1.get("reward_item", "")) == "furn_spooky_carriage", "Pumpkin Night host lollipop tier 1 awards furn_spooky_carriage")
			_assert(bool(tr_h2.get("ok", false)) and String(tr_h2.get("reward_item", "")) == "furn_pumpkin_throne" and kernel.villagers.unlocked_reactions.has("scare"), "Pumpkin Night host lollipop tier 2 awards furn_pumpkin_throne & persists 'scare' in villagers.unlocked_reactions")
			kernel.clock.sim_now_utc_override = prev_u_p

		# Exercise Event 6: Harvest Feast (Nov 26 4th Thu, 12:00) — ALL 4 DIYs + Full-Pocket Barter Conservation!
		if not tested_harvest and gm == 11 and gd == 26:
			tested_harvest = true
			kernel.pockets.unequip()
			kernel.pockets.slots.fill({})
			kernel.pockets.add_item("manila_clam", 2)
			kernel.pockets.add_item("crop_potato", 2)
			kernel.pockets.add_item("crop_wheat", 5)
			kernel.pockets.add_item("crop_pumpkin_orange", 3)
			kernel.pockets.add_item("crop_pumpkin_yellow", 3)
			kernel.pockets.add_item("crop_carrot", 2)
			kernel.pockets.add_item("crop_tomato", 2)
			kernel.pockets.add_item("fish_sea_bass", 1)
			kernel.pockets.add_item("fish_red_snapper", 2)
			var c_ok := 0
			var last_hr := {}
			var pie_hr := {}
			for hcid in IsleSeasonalEventsScript.VALID_HARVEST_COURSES:
				if hcid == "course_pumpkin_pie":
					# Fill remaining pocket slots with stones; stackable crop consumption keeps 20/20 slots full -> reward MUST overflow to mailbox!
					var extra_stones: Array[int] = []
					for pi_h in range(kernel.pockets.capacity):
						if kernel.pockets.get_slot(pi_h).is_empty():
							kernel.pockets.slots[pi_h] = {"id": "stone", "qty": 30, "variant": "", "meta": {}}
							extra_stones.append(pi_h)
					pie_hr = kernel.submit_harvest_course_op(hcid)
					last_hr = pie_hr
					for es_i in extra_stones:
						kernel.pockets.slots[es_i] = {}
				else:
					last_hr = kernel.submit_harvest_course_op(hcid)
				if bool(last_hr.get("ok", false)):
					c_ok += 1
			_assert(String(pie_hr.get("reward_item", "")) == "furn_harvest_casserole" and String(pie_hr.get("delivered_to", "")) == "mailbox", "P1-5: Harvest Feast submit returns exact reward_item & delivered_to='mailbox' when pockets stay full")
			_assert(c_ok == 4 and bool(last_hr.get("grand_complete", false)) and String(last_hr.get("grand_bonus_item", "")) == "furn_harvest_feast_table", "Harvest Feast completes all 4 M7-crop collaborative courses & reports grand bonus item")
			var all_4_diys := kernel.diy.is_learned("diy_harvest_chair") and kernel.diy.is_learned("diy_harvest_table_setting") and kernel.diy.is_learned("diy_harvest_hearth") and kernel.diy.is_learned("diy_harvest_platter")
			_assert(all_4_diys and _has_item_in_pockets_or_mailbox(kernel, "furn_harvest_feast_table"), "Harvest Feast grand completion teaches ALL 4 Harvest DIYs & delivers furn_harvest_feast_table")
			# Full-pocket barter on qty==2 slot MUST fail cleanly with zero lost apples!
			kernel.pockets.unequip()
			for pi_b in range(kernel.pockets.capacity):
				kernel.pockets.slots[pi_b] = {"id": "stone", "qty": 30, "variant": "", "meta": {}}
			kernel.pockets.slots[0] = {"id": "fruit_apple", "qty": 2, "variant": "", "meta": {}}
			var bar_full := kernel.seasonal_events.barter_feast_ingredient("starter_uchi", 0, kernel.clock, kernel.session.world_seed, kernel.pockets, kernel.db)
			_assert(not bool(bar_full.get("ok", true)) and String(bar_full.get("reason", "")) == "pocket_full" and kernel.pockets.count_item("fruit_apple") == 2, "Harvest Feast barter preserves apples on full pocket with qty>1 slot")
			# Full-pocket barter on qty==1 slot frees that exact slot and succeeds!
			kernel.pockets.slots[0] = {"id": "fruit_apple", "qty": 1, "variant": "", "meta": {}}
			var bar_ok := kernel.barter_feast_ingredient_op("starter_uchi")
			_assert(bool(bar_ok.get("ok", false)) and not String(bar_ok.get("received_item", "")).is_empty(), "Harvest Feast player barter op succeeds via qty==1 slot conservation")

		# Exercise Event 7a: Winter Gift Eve (Dec 24) — Full-Pocket Sack Anti-Dup, Invalid Vid Guard, Sack Requirement, Actual 3-Furniture Delivery!
		if not tested_winter and gm == 12 and gd == 24:
			tested_winter = true
			# Fill 20/20 pockets -> sack mailed to mailbox -> 2nd claim MUST be blocked by winter_sack_claimed_year!
			kernel.pockets.unequip()
			for pi_w in range(kernel.pockets.capacity):
				kernel.pockets.slots[pi_w] = {"id": "stone", "qty": 30, "variant": "", "meta": {}}
			var sk_1 := kernel.claim_winter_gift_sack_op()
			var sk_2 := kernel.claim_winter_gift_sack_op()
			_assert(bool(sk_1.get("ok", false)) and String(sk_1.get("delivered_to", "")) == "mailbox", "Full-pocket Winter sack delivered safely to mailbox")
			_assert(not bool(sk_2.get("ok", true)) and String(sk_2.get("reason", "")) == "sack_already_claimed", "Winter sack cannot be duplicated when mailed to mailbox")
			# Delivering without holding sack in pockets MUST be rejected!
			var first_vid := String(kernel.villagers.roster.keys()[0])
			var no_sack_d := kernel.deliver_winter_gift_op(first_vid)
			_assert(not bool(no_sack_d.get("ok", true)) and String(no_sack_d.get("reason", "")) == "missing_gift_sack", "Winter delivery rejected when player is not carrying magic gift sack")
			# Put sack into clean pockets, reject fake villager ID, then deliver to actual roster!
			kernel.pockets.unequip()
			kernel.pockets.slots.fill({})
			kernel.pockets.add_item("item_magic_gift_sack", 1)
			var fake_v := kernel.deliver_winter_gift_op("nonexistent_villager_99")
			_assert(not bool(fake_v.get("ok", true)) and String(fake_v.get("reason", "")) == "invalid_villager", "Winter delivery rejects forged villager ID outside roster")
			var all_done := false
			for vid_w in kernel.villagers.roster.keys():
				var dr_w := kernel.deliver_winter_gift_op(String(vid_w))
				if bool(dr_w.get("all_done", false)):
					all_done = true
			var got_3_winter := _has_item_in_pockets_or_mailbox(kernel, "furn_festive_wreath") \
				and _has_item_in_pockets_or_mailbox(kernel, "furn_festive_stocking") \
				and _has_item_in_pockets_or_mailbox(kernel, "furn_festive_sleigh")
			_assert(all_done and got_3_winter and kernel.seasonal_events.winter_completed_max_year == 2026 and kernel.diy.is_learned("diy_gift_pile"), "Winter Gift Eve full-roster delivery actually delivers Wreath, Stocking, Sleigh & learns diy_gift_pile")

		# Exercise Event 7b: Dec 25 Stocking Claim!
		if not tested_dec25 and gm == 12 and gd == 25:
			tested_dec25 = true
			var d25_1 := kernel.claim_dec25_stocking_op()
			var d25_2 := kernel.claim_dec25_stocking_op()
			_assert(bool(d25_1.get("ok", false)) and _has_item_in_pockets_or_mailbox(kernel, "photo_xueling") and _has_item_in_pockets_or_mailbox(kernel, "toy_winter_music_box") and not bool(d25_2.get("ok", false)), "Dec 25 stocking delivers photo_xueling & toy_winter_music_box exactly once per year")

		# Exercise Event 8: NYE Countdown (Dec 31 23:55 -> Jan 1 00:05) — Miles cap conservation + arch + real 'cheers' reaction!
		if not tested_nye and gm == 12 and gd == 31:
			tested_nye = true
			var prev_u_n := kernel.clock.sim_now_utc_override
			_set_clock_local(kernel, 2026, 12, 31, 23, 55, 0, false)
			var pk_n := kernel.claim_nye_party_pack_op()
			var hat_n := kernel.buy_nye_silk_hat_op()
			var pre_toast := kernel.claim_nye_midnight_toast_op()
			_assert(bool(pk_n.get("ok", false)) and bool(hat_n.get("ok", false)), "NYE pre-midnight grants lightstick/cider & sells 500-Bell silk hat")
			_assert(not bool(pre_toast.get("ok", false)) and String(pre_toast.get("reason", "")) == "not_midnight_celebration", "NYE midnight toast strictly blocked before 00:00")
			_set_clock_local(kernel, 2027, 1, 1, 0, 5, 0, false)
			# Miles cap guard: at MILES_CAP, toast MUST fail cleanly WITHOUT consuming nye_toast_max_year!
			var saved_miles := kernel.wallet.miles
			kernel.wallet.miles = IsleWalletScript.MILES_CAP
			var cap_toast := kernel.claim_nye_midnight_toast_op()
			_assert(not bool(cap_toast.get("ok", true)) and String(cap_toast.get("reason", "")) == "miles_cap_reached" and kernel.seasonal_events.nye_toast_max_year < 2027, "NYE midnight toast refuses at MILES_CAP without consuming yearly claim")
			kernel.wallet.miles = saved_miles
			var mid_toast := kernel.claim_nye_midnight_toast_op()
			var mid_dup := kernel.claim_nye_midnight_toast_op()
			_assert(bool(mid_toast.get("ok", false)) and kernel.wallet.miles == saved_miles + 1000 and int(mid_toast.get("celebration_year", 0)) == 2027 and _has_item_in_pockets_or_mailbox(kernel, "furn_new_year_arch") and kernel.villagers.unlocked_reactions.has("cheers"), "NYE 00:05 midnight toast awards +1,000 Miles, delivers furn_new_year_arch & persists 'cheers' reaction")
			_assert(not bool(mid_dup.get("ok", false)) and String(mid_dup.get("reason", "")) == "toast_already_claimed", "NYE midnight toast strictly once per celebration year")
			kernel.clock.sim_now_utc_override = prev_u_n

		# Periodic bounded cap & consistency checks every 30 days + final day
		if day_off % 30 == 0 or day_off == 365:
			var w_c := 0; var f_c := 0; var g_c := 0
			for pv in kernel.tile_map.placements.values():
				var pk := String((pv as Dictionary).get("kind", ""))
				if pk == "weed": w_c += 1
				elif pk == "flower": f_c += 1
				elif pk == "gyroid_spot": g_c += 1
			max_weeds = maxi(max_weeds, w_c)
			max_flowers = maxi(max_flowers, f_c)
			max_gyroids = maxi(max_gyroids, g_c)
			max_letters = maxi(max_letters, kernel.mailbox.letters.size())
			if kernel._validate_cross_module_consistency() != "":
				soak_consist_ok = false

	_assert(soak_consist_ok, "365-day continuous rollover soak maintained 100% cross-module consistency")
	_assert(tested_spring and tested_cherry and tested_fish and tested_bug and tested_fireworks and tested_oct_candy and tested_pumpkin and tested_harvest and tested_winter and tested_dec25 and tested_nye, "All 11 seasonal event verification blocks executed during 365-day soak (no silent skips)")
	_assert(max_weeds <= 150 and max_flowers <= 300 and max_gyroids <= 4 and max_letters <= 80, "365-day soak respected ALL bounded caps (weeds=%d/150, flowers=%d/300, gyroids=%d/4, letters=%d/80)" % [max_weeds, max_flowers, max_gyroids, max_letters])
	for req_ev in ["spring_festival", "cherry_blossom", "fishing_tourney", "bug_off", "fireworks_show", "pumpkin_night", "harvest_feast", "winter_gift_eve", "nye_countdown"]:
		_assert(seen_events.has(req_ev), "365-day calendar fired seasonal event '%s'" % req_ev)

	# === 4. 20 Interleaved Disk Fault-Injection Stress Rounds + Hardened Corruption Validator Traps ===
	var fi_k := IsleKernelScript.new()
	root.add_child(fi_k)
	fi_k.boot(null, PackedStringArray(["--isle", "--isle-slot=fault_stress", "--isle-skip-onboarding", "--no-resident-gateway", "--isle-sim-utc=%d" % _unix_for_local_ymd_hms(2026, 8, 2, 20, 30, 0, boot_tz_off)]), tmp_root)
	var tz_fi: int = fi_k.clock.timezone_offset_sec
	fi_k.clock.initialize_fresh("north", _unix_for_local_ymd_hms(2026, 8, 2, 20, 30, 0, tz_fi))
	fi_k.wallet.add_pocket_bells(20000, false)
	var fi_ok_count := 0
	for r_i in range(20):
		var bells_before := fi_k.wallet.pocket_bells
		var draws_before := fi_k.seasonal_events.raffle_draws_total
		if r_i % 2 == 0:
			fi_k.save_store._test_fail_before_rename = true
			var fail_r := fi_k.draw_firework_raffle_op()
			fi_k.save_store._test_fail_before_rename = false
			if not bool(fail_r.get("ok", true)) and String(fail_r.get("reason", "")) == "tmp_verify_failed" and fi_k.wallet.pocket_bells == bells_before and fi_k.seasonal_events.raffle_draws_total == draws_before:
				fi_ok_count += 1
		else:
			var ok_r := fi_k.draw_firework_raffle_op()
			if bool(ok_r.get("ok", false)) and fi_k.wallet.pocket_bells == bells_before - 500 and fi_k.seasonal_events.raffle_draws_total == draws_before + 1:
				fi_ok_count += 1
	_assert(fi_ok_count == 20, "20 interleaved disk fault-injection & recovery commit rounds passed 20/20 (got %d)" % fi_ok_count)

	_set_clock_local(fi_k, 2026, 10, 10, 10, 0, 0, true)
	fi_k.save_store._test_fail_before_rename = true
	var derby_fault := fi_k.start_seasonal_derby_op("fish")
	fi_k.save_store._test_fail_before_rename = false
	_assert(not bool(derby_fault.get("ok", true)) and String(derby_fault.get("reason", "")) == "tmp_verify_failed" and not fi_k.seasonal_events.derby_active, "Failed disk write atomically rolls back ephemeral `seasonal_events_rt` derby_active")

	fi_k.save_store._test_fail_after_rename_readback = true
	var cu_r := fi_k.start_seasonal_derby_op("fish")
	fi_k.save_store._test_fail_after_rename_readback = false
	_assert(not bool(cu_r.get("ok", true)) and String(cu_r.get("reason", "")) == "readback_failed_after_replace" and fi_k.session.commit_unknown_locked and fi_k.session.read_only, "After-rename readback failure locks session `commit_unknown_locked`")
	_assert(not fi_k.flush_for_quit().ok and not fi_k.request_return_to_startup().ok, "Unknown commit blocks exit even without deferred changes")
	var blocked_after_cu := fi_k.start_seasonal_derby_op("fish")
	_assert(not bool(blocked_after_cu.get("ok", true)) and String(blocked_after_cu.get("reason", "")) == "commit_unknown_write_locked", "Write fence strictly rejects subsequent mutations after commit_unknown")

	# Hardened Corruption Validator Traps!
	var bad1 := IsleSeasonalEventsScript.new()
	bad1.from_dict({"fish_pts_lifetime": 100.0001, "fish_pts_balance": 100})
	_assert(not bad1.validate_state().is_empty(), "Validator rejects near-integer float 100.0001 in fish_pts_lifetime")
	var bad2 := IsleSeasonalEventsScript.new()
	bad2.from_dict({"fish_pts_lifetime": 300, "fish_pts_balance": 0, "fish_trophies_awarded": ["silver"]})
	_assert(not bad2.validate_state().is_empty(), "Validator rejects non-contiguous trophy list ['silver']")
	var bad3 := IsleSeasonalEventsScript.new()
	bad3.from_dict({"firework_queue": [99]})
	_assert(not bad3.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects out-of-range firework_queue slot [99]")
	var empty_des := IsleDesignsScript.new()
	empty_des.slots.clear()
	var bad3b := IsleSeasonalEventsScript.new()
	bad3b.from_dict({"firework_queue": [0]})
	_assert(not bad3b.validate_state(empty_des, fi_k.db).is_empty(), "Validator rejects non-empty firework_queue [0] when 0 design slots exist")
	var bad4 := IsleSeasonalEventsScript.new()
	bad4.from_dict({"fish_derby_box": [{"id": "gyroid_beidou", "sell_price": 9999}]})
	_assert(not bad4.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects forged non-fish item 'gyroid_beidou' inside fish_derby_box")
	var bad5 := IsleSeasonalEventsScript.new()
	bad5.from_dict({"fish_derby_box": [{"id": "fish_sea_bass", "variant": "normal", "sell_price": 999999}]})
	_assert(not bad5.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects forged inflated fish sell_price=999999 in fish_derby_box")
	var bad5b := IsleSeasonalEventsScript.new()
	bad5b.from_dict({"fish_derby_box": [{"id": "fish_sea_bass", "variant": "normal", "sell_price": 400.5}]})
	_assert(not bad5b.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects non-integer fish sell_price=400.5 in fish_derby_box")
	var bad5c := IsleSeasonalEventsScript.new()
	bad5c.from_dict({"fish_derby_box": [{"id": "fish_sea_bass", "variant": "normal", "sell_price": 400, "meta": {"forged_key": 1}}]})
	_assert(not bad5c.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects arbitrary untrusted meta key in fish_derby_box")
	var bad6 := IsleSeasonalEventsScript.new()
	bad6.from_dict({"raffle_cycle_rem": ["toy_red_sparkler", "toy_red_sparkler"]})
	_assert(bad6.validate_state(fi_k.designs, fi_k.db).has("invalid_raffle_cycle_rem"), "Validator rejects duplicate valid raffle item ['toy_red_sparkler', 'toy_red_sparkler'] in raffle_cycle_rem")
	var bad6b := IsleSeasonalEventsScript.new()
	bad6b.from_dict({"fish_swag_cycle_rem": ["forged_swag_item"]})
	_assert(not bad6b.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects unknown membership in fish_swag_cycle_rem")
	var bad7 := IsleSeasonalEventsScript.new()
	bad7.from_dict({"nye_toast_max_year": -5})
	_assert(not bad7.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects invalid negative nye_toast_max_year=-5")
	var bad8 := IsleSeasonalEventsScript.new()
	bad8.from_dict({"winter_completed_max_year": 2026, "winter_delivery_year": 2026, "winter_delivered_vids": []})
	_assert(not bad8.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects winter_completed_max_year=2026 with empty winter_delivered_vids")
	var bad8b := IsleSeasonalEventsScript.new()
	bad8b.from_dict({"winter_completed_max_year": 2026, "winter_delivery_year": -1, "winter_delivered_vids": []})
	_assert(not bad8b.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects winter_completed_max_year=2026 with unset winter_delivery_year=-1")
	var bad9 := IsleSeasonalEventsScript.new()
	bad9.from_dict({"spring_completed_max_year": 2026, "spring_year": 2026, "spring_greeted_vids": []})
	_assert(not bad9.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects spring_completed_max_year=2026 with empty spring_greeted_vids")
	var bad9b := IsleSeasonalEventsScript.new()
	bad9b.from_dict({"spring_fair_cycle_rem": ["forged_spring_item"]})
	_assert(not bad9b.validate_state(fi_k.designs, fi_k.db).is_empty(), "Validator rejects unknown membership in spring_fair_cycle_rem")
	# P1-4: Roster-aware validator traps (unknown villager ID, forged 1-of-2 completion, AND legitimate post-event villager recruitment!)
	var bad_v1 := IsleSeasonalEventsScript.new()
	bad_v1.from_dict({"spring_year": 2026, "spring_greeted_vids": ["ghost_villager_99"]})
	_assert(not bad_v1.validate_state(fi_k.designs, fi_k.db, fi_k.villagers).is_empty(), "P1-4: Validator rejects nonexistent villager ID in spring_greeted_vids")
	var bad_v2 := IsleSeasonalEventsScript.new()
	bad_v2.from_dict({"spring_year": 2026, "spring_completed_max_year": 2026, "spring_greeted_vids": ["starter_uchi"]})
	_assert(not bad_v2.validate_state(fi_k.designs, fi_k.db, fi_k.villagers).is_empty(), "P1-4: Validator rejects forged 1-of-2 partial-roster Spring completion")
	var bad_v3 := IsleSeasonalEventsScript.new()
	bad_v3.from_dict({"winter_delivery_year": 2026, "winter_completed_max_year": 2026, "winter_delivered_vids": ["starter_uchi"]})
	_assert(not bad_v3.validate_state(fi_k.designs, fi_k.db, fi_k.villagers).is_empty(), "P1-4: Validator rejects forged 1-of-2 partial-roster Winter completion")
	var ok_post := IsleSeasonalEventsScript.new()
	var lny26_dk := IsleSeasonalEventsScript.lunar_new_year_day_key(2026)
	ok_post.from_dict({"spring_year": 2026, "spring_completed_max_year": 2026, "spring_completed_dk": lny26_dk, "spring_greeted_vids": ["starter_uchi", "starter_jock"]})
	var v_post_clone := IsleVillagersScript.new()
	v_post_clone.from_dict(fi_k.villagers.to_dict())
	v_post_clone.roster["v_maple_late"] = {"id": "v_maple_late", "joined_day": lny26_dk + 30, "joined_seq": 1}
	v_post_clone.next_join_seq = 2
	_assert(ok_post.validate_state(fi_k.designs, fi_k.db, v_post_clone).is_empty(), "P1-4: Legitimate post-festival villager recruitment (joined_day > completed_dk) stays valid")
	# P1-4-B & P1-1 & P1-2: Forged starter joined_day, deleted starter villager, missing/-1 winter_completed_dk & future winter_delivery_year bypass traps!
	var bad_v_start := IsleVillagersScript.new()
	bad_v_start.from_dict(fi_k.villagers.to_dict())
	(bad_v_start.roster["starter_uchi"] as Dictionary)["joined_day"] = lny26_dk + 5
	_assert(bad_v_start.validate_state(fi_k.clock, fi_k.tile_map).has("forged_starter_join_meta_starter_uchi"), "P1-4-B: Villagers validator rejects forged starter joined_day > 0")
	var bad_v_fut := IsleVillagersScript.new()
	bad_v_fut.from_dict(fi_k.villagers.to_dict())
	bad_v_fut.plots["plot_fut"] = {"id": "plot_fut", "cx": 40, "cz": 40, "state": "occupied", "vid": "v_maple"}
	bad_v_fut.roster["v_maple"] = {"id": "v_maple", "plot_id": "plot_fut", "house_cell": [40, 40], "joined_day": fi_k.clock.high_water_day_key + 10, "joined_seq": 1}
	bad_v_fut.next_join_seq = 2
	_assert(bad_v_fut.validate_state(fi_k.clock).has("future_joined_day_v_maple"), "P1-4-B: Villagers validator rejects future joined_day > clock.high_water_day_key")

	# P1-2: Deleting starter_jock from roster (while plot & villager_house remain on island) MUST fail both Villagers & Kernel cross-module validation!
	var bad_del_starter := IsleVillagersScript.new()
	bad_del_starter.from_dict(fi_k.villagers.to_dict())
	bad_del_starter.roster.erase("starter_jock")
	var del_v_errs := bad_del_starter.validate_state(fi_k.clock, fi_k.tile_map)
	_assert(del_v_errs.has("missing_starter_villager_starter_jock") and del_v_errs.has("orphan_occupied_plot_plot_starter_jock") and del_v_errs.has("orphan_villager_house_starter_jock"), "P1-2: Deleting starter_jock from formal save is rejected for missing starter + orphan plot + orphan house (got=%s)" % str(del_v_errs))
	var orig_fi_jock := (fi_k.villagers.roster["starter_jock"] as Dictionary).duplicate(true)
	fi_k.villagers.roster.erase("starter_jock")
	var del_k_err := fi_k._validate_cross_module_consistency()
	fi_k.villagers.roster["starter_jock"] = orig_fi_jock
	_assert(del_k_err.begins_with("corrupt_villagers_"), "P1-2: Kernel cross-module consistency rejects deleted starter_jock even if remaining roster completed festival (got=%s)" % del_k_err)

	# P1-2 (housing_plot reverse index): Tampered sold-plot coords, empty-plot non-empty vid, and orphan housing_plot MUST fail!
	fi_k.wallet.add_pocket_bells(50000, false)
	var p12_bp := fi_k.villagers.buy_housing_plot(fi_k.tile_map, fi_k.wallet)
	var p12_pid := String(p12_bp.get("plot_id", ""))
	var bad_empty_vid := IsleVillagersScript.new()
	bad_empty_vid.from_dict(fi_k.villagers.to_dict())
	(bad_empty_vid.plots[p12_pid] as Dictionary)["vid"] = "v_ghost"
	_assert(bad_empty_vid.validate_state(fi_k.clock, fi_k.tile_map).has("empty_plot_has_vid_%s" % p12_pid), "P1-2: Empty plot with non-empty vid is rejected")
	var bad_sold_coord := IsleVillagersScript.new()
	bad_sold_coord.from_dict(fi_k.villagers.to_dict())
	var jock_hc: Array = (fi_k.villagers.roster["starter_jock"] as Dictionary).get("house_cell", [0, 0]) as Array
	(bad_sold_coord.plots[p12_pid] as Dictionary)["state"] = "sold"
	(bad_sold_coord.plots[p12_pid] as Dictionary)["vid"] = "v_maple"
	(bad_sold_coord.plots[p12_pid] as Dictionary)["cx"] = int(jock_hc[0])
	(bad_sold_coord.plots[p12_pid] as Dictionary)["cz"] = int(jock_hc[1])
	_assert(bad_sold_coord.validate_state(fi_k.clock, fi_k.tile_map).has("housing_plot_mismatch_%s" % p12_pid), "P1-2: Sold plot with corrupted coords colliding starter_jock house is rejected by housing_plot reverse index")
	var bad_orphan_hp := IsleVillagersScript.new()
	bad_orphan_hp.from_dict(fi_k.villagers.to_dict())
	bad_orphan_hp.plots.erase(p12_pid)
	_assert(bad_orphan_hp.validate_state(fi_k.clock, fi_k.tile_map).has("orphan_housing_plot_%s" % p12_pid), "P1-2: Orphan housing_plot on tile_map without matching plots entry is rejected")
	# Strict integer coordinate validation (reject fractional cx=12.5 & both-missing cx!)
	var bad_frac_coord := IsleVillagersScript.new()
	bad_frac_coord.from_dict(fi_k.villagers.to_dict())
	var orig_p12_cx := int((bad_frac_coord.plots[p12_pid] as Dictionary)["cx"])
	(bad_frac_coord.plots[p12_pid] as Dictionary)["cx"] = float(orig_p12_cx) + 0.5
	_assert(bad_frac_coord.validate_state(fi_k.clock, fi_k.tile_map).has("invalid_plot_coords_%s" % p12_pid), "P1-2: Fractional plot coordinate (cx=%s) is rejected without int() truncation" % str(float(orig_p12_cx) + 0.5))
	var bad_miss_coord := IsleVillagersScript.new()
	bad_miss_coord.from_dict(fi_k.villagers.to_dict())
	(bad_miss_coord.plots[p12_pid] as Dictionary).erase("cx")
	var tm_hp_key := "house_%s" % p12_pid
	var orig_hp_p := (fi_k.tile_map.placements[tm_hp_key] as Dictionary).duplicate(true)
	(fi_k.tile_map.placements[tm_hp_key] as Dictionary).erase("cx")
	var miss_errs := bad_miss_coord.validate_state(fi_k.clock, fi_k.tile_map)
	fi_k.tile_map.placements[tm_hp_key] = orig_hp_p
	_assert(miss_errs.has("invalid_plot_coords_%s" % p12_pid) and miss_errs.has("invalid_housing_plot_coords_%s" % p12_pid), "P1-2: Simultaneously missing cx on BOTH plot & tile_map housing_plot is rejected (errs=%s)" % str(miss_errs))
	fi_k.villagers.plots.erase(p12_pid)
	fi_k.tile_map.remove_placement("house_%s" % p12_pid)

	var dec25_clk := IsleClockScript.new()
	dec25_clk.initialize_fresh("north", _unix_for_local_ymd_hms(2026, 12, 25, 10, 0, 0, tz_fi))
	var bad_w_fut := IsleSeasonalEventsScript.new()
	bad_w_fut.from_dict({"winter_delivery_year": 2027, "winter_completed_max_year": 2026, "winter_delivered_vids": []})
	var bad_w_errs := bad_w_fut.validate_state(fi_k.designs, fi_k.db, fi_k.villagers, dec25_clk)
	var bad_w_claim := bad_w_fut.claim_dec25_stocking(dec25_clk, fi_k.pockets, fi_k.mailbox)
	_assert(not bad_w_errs.is_empty() and not bool(bad_w_claim.get("ok", true)), "P1-4-B: Forged future winter_delivery_year=2027 + empty winter_delivered_vids rejected by BOTH validator AND claim_dec25_stocking")

	# P1-1: Missing winter_completed_dk AND explicit -1 with full starter roster MUST fail BOTH validator AND claim_dec25_stocking!
	var bad_w_missing_dk := IsleSeasonalEventsScript.new()
	bad_w_missing_dk.from_dict({"winter_delivery_year": 2026, "winter_completed_max_year": 2026, "winter_delivered_vids": ["starter_uchi", "starter_jock"]})
	var err_w_miss := bad_w_missing_dk.validate_state(fi_k.designs, fi_k.db, fi_k.villagers, dec25_clk)
	var clm_w_miss := bad_w_missing_dk.claim_dec25_stocking(dec25_clk, fi_k.pockets, fi_k.mailbox)
	_assert(err_w_miss.has("invalid_winter_completed_dk") and not bool(clm_w_miss.get("ok", true)), "P1-1: Missing winter_completed_dk rejected by BOTH validator AND claim_dec25_stocking (errs=%s)" % str(err_w_miss))
	var bad_w_neg1_dk := IsleSeasonalEventsScript.new()
	bad_w_neg1_dk.from_dict({"winter_delivery_year": 2026, "winter_completed_max_year": 2026, "winter_completed_dk": -1, "winter_delivered_vids": ["starter_uchi", "starter_jock"]})
	var err_w_neg1 := bad_w_neg1_dk.validate_state(fi_k.designs, fi_k.db, fi_k.villagers, dec25_clk)
	var clm_w_neg1 := bad_w_neg1_dk.claim_dec25_stocking(dec25_clk, fi_k.pockets, fi_k.mailbox)
	_assert(err_w_neg1.has("invalid_winter_completed_dk") and not bool(clm_w_neg1.get("ok", true)), "P1-1: Explicit winter_completed_dk=-1 rejected by BOTH validator AND claim_dec25_stocking (errs=%s)" % str(err_w_neg1))
	var bad_sp_neg1_dk := IsleSeasonalEventsScript.new()
	bad_sp_neg1_dk.from_dict({"spring_year": 2026, "spring_completed_max_year": 2026, "spring_completed_dk": -1, "spring_greeted_vids": ["starter_uchi", "starter_jock"]})
	_assert(bad_sp_neg1_dk.validate_state(fi_k.designs, fi_k.db, fi_k.villagers, dec25_clk).has("invalid_spring_completed_dk"), "P1-1: Explicit spring_completed_dk=-1 rejected by validator when spring_completed_max_year=2026")

	# P1-4-A: Same-day post-completion recruitment (BOTH Spring Festival & Winter Gift Eve: direct + Mystery Island return settle + strict cold disk reload!)
	var sd_k := IsleKernelScript.new()
	root.add_child(sd_k)
	sd_k.boot(null, PackedStringArray(["--isle", "--isle-slot=sameday_recruit", "--isle-skip-onboarding", "--no-resident-gateway", "--isle-sim-utc=%d" % _unix_for_local_ymd_hms(2026, 2, 16, 19, 30, 0, boot_tz_off)]), tmp_root)
	var tz_sd: int = sd_k.clock.timezone_offset_sec
	sd_k.clock.initialize_fresh("north", _unix_for_local_ymd_hms(2026, 2, 16, 19, 30, 0, tz_sd))
	sd_k.wallet.add_pocket_bells(120000, false)
	sd_k.wallet.add_miles(10000)
	sd_k.town_hall.stage = 1
	for s_vid in sd_k.villagers.roster.keys():
		var gr_sd := sd_k.greet_spring_villager_op(String(s_vid))
		_assert(bool(gr_sd.get("ok", false)), "P1-4-A setup: greet %s on Spring Festival Eve (got=%s)" % [String(s_vid), str(gr_sd)])
	var sp_done_dk := sd_k.seasonal_events.spring_completed_dk
	var sp_done_seq := sd_k.seasonal_events.spring_completed_join_seq
	_assert(sd_k.seasonal_events.spring_completed_max_year == 2026 and sp_done_dk >= 0 and sp_done_seq >= 0, "P1-4-A setup: Spring Festival full-roster completed on Feb 16 w/ dk & join_seq")
	var sd_pool := sd_k.villagers.get_unrecruited_pool(sd_k.db)
	var direct_vid := String(sd_pool[0]) if not sd_pool.is_empty() else ""
	var sd_plot1 := sd_k.session.commit_op("player", "sd_buy_plot1", func() -> Dictionary:
		return sd_k.villagers.buy_housing_plot(sd_k.tile_map, sd_k.wallet)
	)
	var sd_rec1 := sd_k.session.commit_op("player", "sd_recruit_direct", func() -> Dictionary:
		return sd_k.villagers.recruit_villager(direct_vid, sd_k.db, sd_k.tile_map, sd_k.clock.get_current_day_key(), true)
	)
	_assert(not direct_vid.is_empty() and bool(sd_plot1.get("ok", false)) and bool(sd_rec1.get("ok", false)) and sd_k.villagers.roster.has(direct_vid), "P1-4-A (Spring): Same-day post-completion direct villager recruitment succeeds without validation rollback")
	var sd_plot2 := sd_k.session.commit_op("player", "sd_buy_plot2", func() -> Dictionary:
		return sd_k.villagers.buy_housing_plot(sd_k.tile_map, sd_k.wallet)
	)
	sd_k.pockets.add_item("nook_miles_ticket", 1)
	var sd_dep := sd_k.depart_mystery_tour("standard")
	var tour_vid := String(sd_k.mystery_tour.tour_info.get("recruit_vid", "")) if sd_k.mystery_tour != null else ""
	var sd_rec2 := {"ok": false}
	if not tour_vid.is_empty():
		sd_rec2 = sd_k.session.commit_op("player", "sd_recruit_tour", func() -> Dictionary:
			return sd_k.villagers.recruit_villager(tour_vid, sd_k.db, sd_k.tile_map, sd_k.clock.get_current_day_key(), false)
		)
	var sd_ret := sd_k.return_from_mystery_tour()
	_assert(bool(sd_plot2.get("ok", false)) and bool(sd_dep.get("ok", false)) and bool(sd_rec2.get("ok", false)) and bool(sd_ret.get("ok", false)) and sd_k.villagers.roster.has(tour_vid) and sd_k._validate_cross_module_consistency() == "", "P1-4-A (Spring): Same-day Mystery Tour recruitment + return settle succeeds with 100% consistency")
	_dispose_kernel(sd_k)
	var sd_reload := IsleKernelScript.new()
	root.add_child(sd_reload)
	var sd_boot := sd_reload.boot(null, PackedStringArray(["--isle", "--isle-slot=sameday_recruit", "--no-resident-gateway", "--isle-sim-utc=%d" % _unix_for_local_ymd_hms(2026, 2, 16, 19, 35, 0, boot_tz_off)]), tmp_root)
	_assert(bool(sd_boot.get("ok", false)) and not sd_reload.session.read_only and sd_reload.villagers.roster.has(direct_vid) and sd_reload.villagers.roster.has(tour_vid) and sd_reload.seasonal_events.spring_completed_max_year == 2026 and sd_reload.seasonal_events.spring_completed_dk == sp_done_dk and sd_reload.seasonal_events.spring_completed_join_seq == sp_done_seq and sd_reload._validate_cross_module_consistency() == "", "P1-4-A (Spring): Cold disk reload boot() returns ok=true & preserves completion year/dk/join_seq + same-day recruits")
	_dispose_kernel(sd_reload)

	# P1-4-A (Winter Gift Eve Dec 24): Complete full-roster deliveries -> same-day direct + Mystery Tour recruit -> strict cold disk reload!
	var w_k := IsleKernelScript.new()
	root.add_child(w_k)
	w_k.boot(null, PackedStringArray(["--isle", "--isle-slot=sameday_winter", "--isle-skip-onboarding", "--no-resident-gateway", "--isle-sim-utc=%d" % _unix_for_local_ymd_hms(2026, 12, 24, 18, 0, 0, boot_tz_off)]), tmp_root)
	var tz_w: int = w_k.clock.timezone_offset_sec
	w_k.clock.initialize_fresh("north", _unix_for_local_ymd_hms(2026, 12, 24, 18, 0, 0, tz_w))
	w_k.wallet.add_pocket_bells(120000, false)
	w_k.wallet.add_miles(10000)
	w_k.town_hall.stage = 1
	var w_sack := w_k.claim_winter_gift_sack_op()
	_assert(bool(w_sack.get("ok", false)), "P1-4-A (Winter) setup: claim gift sack on Dec 24")
	for w_vid in w_k.villagers.roster.keys():
		var w_del := w_k.deliver_winter_gift_op(String(w_vid))
		_assert(bool(w_del.get("ok", false)), "P1-4-A (Winter) setup: deliver gift to %s (got=%s)" % [String(w_vid), str(w_del)])
	var w_done_dk := w_k.seasonal_events.winter_completed_dk
	var w_done_seq := w_k.seasonal_events.winter_completed_join_seq
	_assert(w_k.seasonal_events.winter_completed_max_year == 2026 and w_done_dk == IsleSeasonalEventsScript.civil_day_key(2026, 12, 24) and w_done_seq >= 0, "P1-4-A (Winter) setup: Winter full-roster completed on Dec 24 w/ exact dk & join_seq")
	var w_pool := w_k.villagers.get_unrecruited_pool(w_k.db)
	var w_dir_vid := String(w_pool[0]) if not w_pool.is_empty() else ""
	var w_plot1 := w_k.session.commit_op("player", "w_buy_plot1", func() -> Dictionary:
		return w_k.villagers.buy_housing_plot(w_k.tile_map, w_k.wallet)
	)
	var w_rec1 := w_k.session.commit_op("player", "w_recruit_direct", func() -> Dictionary:
		return w_k.villagers.recruit_villager(w_dir_vid, w_k.db, w_k.tile_map, w_k.clock.get_current_day_key(), true)
	)
	var w_plot2 := w_k.session.commit_op("player", "w_buy_plot2", func() -> Dictionary:
		return w_k.villagers.buy_housing_plot(w_k.tile_map, w_k.wallet)
	)
	w_k.pockets.add_item("nook_miles_ticket", 1)
	var w_dep := w_k.depart_mystery_tour("standard")
	var w_tour_vid := String(w_k.mystery_tour.tour_info.get("recruit_vid", "")) if w_k.mystery_tour != null else ""
	var w_rec2 := {"ok": false}
	if not w_tour_vid.is_empty():
		w_rec2 = w_k.session.commit_op("player", "w_recruit_tour", func() -> Dictionary:
			return w_k.villagers.recruit_villager(w_tour_vid, w_k.db, w_k.tile_map, w_k.clock.get_current_day_key(), false)
		)
	var w_ret := w_k.return_from_mystery_tour()
	_assert(bool(w_plot1.get("ok", false)) and bool(w_rec1.get("ok", false)) and bool(w_plot2.get("ok", false)) and bool(w_dep.get("ok", false)) and bool(w_rec2.get("ok", false)) and bool(w_ret.get("ok", false)) and w_k.villagers.roster.has(w_dir_vid) and w_k.villagers.roster.has(w_tour_vid) and w_k._validate_cross_module_consistency() == "", "P1-4-A (Winter): Same-day direct + Mystery Tour recruitment succeeds without validation rollback")
	_dispose_kernel(w_k)
	var w_reload := IsleKernelScript.new()
	root.add_child(w_reload)
	var w_boot := w_reload.boot(null, PackedStringArray(["--isle", "--isle-slot=sameday_winter", "--no-resident-gateway", "--isle-sim-utc=%d" % _unix_for_local_ymd_hms(2026, 12, 24, 18, 5, 0, boot_tz_off)]), tmp_root)
	_assert(bool(w_boot.get("ok", false)) and not w_reload.session.read_only and w_reload.villagers.roster.has(w_dir_vid) and w_reload.villagers.roster.has(w_tour_vid) and w_reload.seasonal_events.winter_completed_max_year == 2026 and w_reload.seasonal_events.winter_completed_dk == w_done_dk and w_reload.seasonal_events.winter_completed_join_seq == w_done_seq and w_reload._validate_cross_module_consistency() == "", "P1-4-A (Winter): Cold disk reload boot() returns ok=true & preserves Dec 24 completion year/dk/join_seq + same-day recruits")
	_dispose_kernel(w_reload)

	# P1-5: Harvest Feast 4th-course grand completion destination matrix (0, 1, 2 free slots) — verify actual item location + REAL emitted UI modal feedback!
	var hf_k := IsleKernelScript.new()
	root.add_child(hf_k)
	var hf_boot := hf_k.boot(null, PackedStringArray(["--isle", "--isle-slot=hf_split_matrix", "--isle-skip-onboarding", "--no-resident-gateway", "--isle-sim-utc=%d" % _unix_for_local_ymd_hms(2026, 11, 26, 15, 0, 0, boot_tz_off)]), tmp_root)
	_assert(bool(hf_boot.get("ok", false)) and hf_k.ui_root != null, "P1-5 setup: hf_k booted cleanly with single mounted ui_root")
	var tz_hf: int = hf_k.clock.timezone_offset_sec
	hf_k.clock.initialize_fresh("north", _unix_for_local_ymd_hms(2026, 11, 26, 15, 0, 0, tz_hf))
	hf_k.ui_root.open_event_modal("harvest_feast", 0)
	for free_n in [0, 1, 2]:
		hf_k.seasonal_events.harvest_year = 2026
		hf_k.seasonal_events.harvest_max_year_done = -1
		hf_k.seasonal_events.harvest_courses_done.assign(["course_clam_chowder", "course_herb_gratin", "course_grand_meuniere"])
		hf_k.mailbox.letters.clear()
		hf_k.pockets.unequip()
		hf_k.pockets.slots.fill({})
		# Put qty=2 of each stackable crop for course_pumpkin_pie (crop_wheat:1, crop_pumpkin_orange:1, crop_pumpkin_yellow:1) so consuming 1 leaves qty=1 -> exact free_n slots!
		hf_k.pockets.slots[0] = {"id": "crop_wheat", "qty": 2, "variant": "", "meta": {}}
		hf_k.pockets.slots[1] = {"id": "crop_pumpkin_orange", "qty": 2, "variant": "", "meta": {}}
		hf_k.pockets.slots[2] = {"id": "crop_pumpkin_yellow", "qty": 2, "variant": "", "meta": {}}
		for si_f in range(3, hf_k.pockets.capacity - free_n):
			hf_k.pockets.slots[si_f] = {"id": "stone", "qty": 30, "variant": "", "meta": {}}
		hf_k.ui_root.event_modal._fb_text = ""
		var res_hf := hf_k.submit_harvest_course_op("course_pumpkin_pie")
		var actual_fb = String(hf_k.ui_root.event_modal._fb_text)
		var r_del := String(res_hf.get("delivered_to", ""))
		var g_del := String(res_hf.get("grand_bonus_delivered_to", ""))
		var in_pock_r := hf_k.pockets.count_item("furn_harvest_casserole") == 1
		var in_pock_g := hf_k.pockets.count_item("furn_harvest_feast_table") == 1
		var in_mail_r := false
		var in_mail_g := false
		for lt_v in hf_k.mailbox.letters:
			var ltd := lt_v as Dictionary
			var att_d: Variant = ltd.get("attachment", {})
			var att := String((att_d as Dictionary).get("item_id", "")) if att_d is Dictionary else String(ltd.get("item_id", ""))
			if att == "furn_harvest_casserole": in_mail_r = true
			if att == "furn_harvest_feast_table": in_mail_g = true
		if free_n == 0:
			_assert(r_del == "mailbox" and g_del == "mailbox" and not in_pock_r and not in_pock_g and in_mail_r and in_mail_g and ("均已入信箱" in actual_fb), "P1-5 (0 free slots): both Harvest grand rewards land in mailbox & real UI feedback says 均已入信箱 (got: %s)" % actual_fb)
		elif free_n == 1:
			_assert(r_del == "pockets" and g_del == "mailbox" and in_pock_r and not in_pock_g and not in_mail_r and in_mail_g and ("「丰收铜锅暖汤」已入口袋，「丰收感恩长宴桌」已入信箱" in actual_fb), "P1-5 (1 free slot): split destination (course->pockets, feast_table->mailbox) verified in storage & real UI feedback (got: %s)" % actual_fb)
		else:
			_assert(r_del == "pockets" and g_del == "pockets" and in_pock_r and in_pock_g and not in_mail_r and not in_mail_g and ("均已入口袋" in actual_fb), "P1-5 (2 free slots): both Harvest grand rewards land in pockets & real UI feedback says 均已入口袋 (got: %s)" % actual_fb)
	_dispose_kernel(hf_k)
	_dispose_kernel(fi_k)

	# === 4b. P1-1 Spring Fair Bell-Sink, P1-2 Glowing Handheld Props, P1-3 Reactions Wheel Pagination & Cross-Year Reset ===
	var sf_def: Dictionary = kernel.db.get_seasonal_event("spring_festival")
	var sf_pool: Array = sf_def.get("fair_pool", []) as Array
	var sf_sum_boom := 0
	var sf_all_below_fee := true
	for sf_iid_v in sf_pool:
		var sp_norm := int(kernel.db.get_item(String(sf_iid_v)).get("sell_price", 0))
		var sp_boom := int(round(float(sp_norm) * 1.2))
		sf_sum_boom += sp_boom
		if sp_boom >= 500:
			sf_all_below_fee = false
	_assert(sf_pool.size() == 6 and sf_all_below_fee and sf_sum_boom < 3000, "P1-1: Spring Fair 6-item pool is strictly a Bell sink even under 1.2x Bell Boom (sum=%d < 3000)" % sf_sum_boom)

	var h_lantern_pid := IsleItemModelForgeScript.resolve_handheld_prop_id("item_spring_lantern_hand", kernel.db)
	var h_stick_pid := IsleItemModelForgeScript.resolve_handheld_prop_id("item_glow_lightstick", kernel.db)
	var h_sack_pid := IsleItemModelForgeScript.resolve_handheld_prop_id("item_magic_gift_sack", kernel.db)
	var lantern_mod: Node3D = IsleItemModelForgeScript.build_item_model("item_spring_lantern_hand", kernel.db, null)
	var lantern_is_3d_voxel := bool(lantern_mod.get_meta("voxel_tool_3d", false)) and not lantern_mod.find_children("*", "MeshInstance3D", true, false).is_empty()
	var lantern_emissive := bool(lantern_mod.get_meta("emissive_glow", false)) and not lantern_mod.find_children("*", "OmniLight3D", true, false).is_empty()
	lantern_mod.free()
	_assert(h_lantern_pid == "spring_lantern_hand" and h_stick_pid == "glow_lightstick" and h_sack_pid == "gift_sack" and lantern_is_3d_voxel and lantern_emissive, "P1-2: Spring lantern & NYE lightstick resolve real handheld prop_ids AND lantern is a true 3D voxel model with emissive OmniLight3D")

	# 2D Procedural Character-Asset Forge verification (Fish & wearables -> crisp pixel art, ZERO pure black!)
	var sample_2d_ids := ["fish_koi", "fish_red_snapper", "fish_great_white_shark", "hat_lion_dance_hood", "hat_nye_silk_top", "wetsuit_stripe"]
	var forge_2d_ok := true
	for s2id in sample_2d_ids:
		if not IsleCritterSpriteForgeScript.is_2d_character_asset(s2id, kernel.db):
			forge_2d_ok = false
			printerr("  [2D_FORGE_FAIL] not classified 2D: %s" % s2id)
			continue
		var tex2: ImageTexture = IsleCritterSpriteForgeScript.build_critter_texture(s2id, kernel.db)
		var exp_px := IsleCritterSpriteForgeScript.get_preferred_canvas_px(s2id, kernel.db, false)
		if tex2 == null or tex2.get_width() != exp_px or tex2.get_height() != exp_px:
			forge_2d_ok = false
			continue
		var img2: Image = tex2.get_image()
		var non_empty := 0
		var pure_black := 0
		for py in range(img2.get_height()):
			for px in range(img2.get_width()):
				var c2: Color = img2.get_pixel(px, py)
				if c2.a > 0.5:
					non_empty += 1
					if c2.r8 == 0 and c2.g8 == 0 and c2.b8 == 0:
						pure_black += 1
		if non_empty < 30 or pure_black > 0:
			forge_2d_ok = false
			printerr("  [2D_FORGE_FAIL] %s non_empty=%d pure_black=%d" % [s2id, non_empty, pure_black])
	_assert(forge_2d_ok, "IsleCritterSpriteForge builds crisp 2D pixel sprites (ZERO pure black) across fish (incl. dynamic giant canvases) & wearables")
	# 3D Voxel Tools & Festival Handhelds verification (matching 3D VoxelActorRig grain, ArrayMesh, ZERO BoxMesh!)
	var sample_voxel_tools := ["tool_flimsy_rod", "tool_rod", "tool_golden_rod", "tool_net", "tool_iron_axe", "tool_shovel", "tool_watering_can", "tool_star_wand", "item_spring_lantern_hand", "item_glow_lightstick"]
	var voxel_tool_ok := true
	for vtid in sample_voxel_tools:
		if IsleCritterSpriteForgeScript.is_2d_character_asset(vtid, kernel.db):
			voxel_tool_ok = false
			printerr("  [3D_TOOL_FAIL] wrongly classified 2D: %s" % vtid)
			continue
		var tm3 := IsleItemModelForgeScript.build_item_model(vtid, kernel.db, null)
		var is_vt := bool(tm3.get_meta("voxel_tool_3d", false))
		var tm_cnt := 0
		var tm_box := false
		for ch_t in tm3.find_children("*", "MeshInstance3D", true, false):
			var mit := ch_t as MeshInstance3D
			if mit.mesh is BoxMesh:
				tm_box = true
			if mit.mesh is ArrayMesh and (mit.mesh as ArrayMesh).get_surface_count() > 0:
				tm_cnt += 1
		tm3.free()
		if not is_vt or tm_cnt == 0 or tm_box:
			voxel_tool_ok = false
			printerr("  [3D_TOOL_FAIL] %s is_vt=%s tm_cnt=%d tm_box=%s" % [vtid, str(is_vt), tm_cnt, str(tm_box)])
	_assert(voxel_tool_ok, "IsleVoxelToolForge builds true 3D voxel ArrayMesh models (ZERO BoxMesh) across tools & festival handhelds")
	# Non-fish critters (all 30 bugs & 32 sea creatures) -> Procedural 3D sculpted ArrayMesh models (ZERO BoxMesh)!
	var sample_3d_ids := ["bug_monarch_butterfly", "bug_wasp", "bug_horned_dynastid", "bug_tarantula", "sea_scallop", "sea_octopus", "sea_spider_crab", "sea_chambered_nautilus"]
	var forge_3d_ok := true
	for s3id in sample_3d_ids:
		if IsleCritterSpriteForgeScript.is_2d_character_asset(s3id, kernel.db):
			forge_3d_ok = false
			printerr("  [3D_CRITTER_FAIL] wrongly classified 2D: %s" % s3id)
			continue
		var cat_m3: ValleyCatalog = kernel.world_props.catalog if (kernel.world_props != null) else null
		var m3 := IsleItemModelForgeScript.build_item_model(s3id, kernel.db, cat_m3)
		var mesh_cnt := 0
		var bad_box := false
		for ch in m3.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			if mi.mesh is BoxMesh:
				bad_box = true
			if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).get_surface_count() > 0:
				mesh_cnt += 1
		m3.free()
		if mesh_cnt == 0 or bad_box:
			forge_3d_ok = false
			printerr("  [3D_CRITTER_FAIL] %s mesh_cnt=%d bad_box=%s" % [s3id, mesh_cnt, str(bad_box)])
	_assert(forge_3d_ok, "Non-fish creatures (bugs & sea creatures) build sculpted procedural 3D ArrayMesh models with ZERO BoxMesh")
	# P2-3: Distinct fish morphology (including 0.001-scale body_scale_ratio 1.041 vs 1.042!) MUST produce distinct cached textures & rendered pixels!
	var tex_koi_sm: ImageTexture = IsleCritterSpriteForgeScript.build_critter_texture("fish_koi", kernel.db, "normal", {"pattern_variant": "normal", "color_shift": 0.0, "body_scale_ratio": 0.90, "fin_scale_ratio": 0.88})
	var tex_koi_lg: ImageTexture = IsleCritterSpriteForgeScript.build_critter_texture("fish_koi", kernel.db, "normal", {"pattern_variant": "normal", "color_shift": 0.0, "body_scale_ratio": 1.12, "fin_scale_ratio": 1.16})
	var tex_koi_41: ImageTexture = IsleCritterSpriteForgeScript.build_critter_texture("fish_koi", kernel.db, "normal", {"pattern_variant": "normal", "color_shift": 0.0, "body_scale_ratio": 1.041, "fin_scale_ratio": 1.0})
	var tex_koi_42: ImageTexture = IsleCritterSpriteForgeScript.build_critter_texture("fish_koi", kernel.db, "normal", {"pattern_variant": "normal", "color_shift": 0.0, "body_scale_ratio": 1.042, "fin_scale_ratio": 1.0})
	_assert(tex_koi_sm != tex_koi_lg and tex_koi_sm.get_image().get_data() != tex_koi_lg.get_image().get_data() and tex_koi_41 != tex_koi_42 and tex_koi_41.get_image().get_data() != tex_koi_42.get_image().get_data(), "P2-3: Fish texture cache key preserves full 0.001-precision morphology (both broad range AND 1.041 vs 1.042 pixel-distinct koi!)")

	# P1-3: Ordinary friendship talk must NEVER unlock seasonal_locked reactions; Reactions Wheel pages to unlocked seasonal reactions!
	var seasonal_locked_ok := true
	for sr_id in ["haunt", "scare", "cheers", "bow_new_year"]:
		if not bool(kernel.db.get_reaction_def(sr_id).get("seasonal_locked", false)):
			seasonal_locked_ok = false
	var tv_test := IsleVillagersScript.new()
	tv_test.roster["starter_uchi"] = {"id": "starter_uchi", "friendship": 60, "last_talk_day": -1, "unlocked_reaction_given": false}
	for r_ord in kernel.db.reactions:
		var r_ord_d := r_ord as Dictionary
		if not bool(r_ord_d.get("seasonal_locked", false)):
			tv_test.unlock_reaction(String(r_ord_d.get("id", "")))
	var ord_talk := tv_test.talk_to_villager("starter_uchi", 100, kernel.db, 12345)
	_assert(seasonal_locked_ok and String(ord_talk.get("new_reaction", "")) == "", "P1-3: Ordinary villager friendship talk skips seasonal_locked reactions")

	var rw_ui := IsleReactionsUiScript.new()
	rw_ui.setup(kernel.db, kernel.villagers)
	root.add_child(rw_ui)
	rw_ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	rw_ui.size = Vector2(800, 500)
	rw_ui.open_wheel()
	rw_ui.finish_open_immediately()
	var rw_pages := rw_ui.get_page_count()
	rw_ui.next_page()
	var p2_list := rw_ui.get_page_reactions()
	var triggered_rids: Array[String] = []
	rw_ui.reaction_triggered.connect(func(r_id: String) -> void: triggered_rids.append(r_id))
	var bow_i := p2_list.find("bow_new_year")
	_assert(bow_i >= 0, "P1-3 setup: 'bow_new_year' found on reactions wheel page 2")
	if bow_i >= 0:
		rw_ui._selected_idx = bow_i
		var mb_ev := InputEventMouseButton.new()
		mb_ev.button_index = MOUSE_BUTTON_LEFT
		mb_ev.pressed = true
		mb_ev.position = rw_ui.get_button_rect("cta").get_center()
		rw_ui._gui_input(mb_ev)
	_assert(rw_pages >= 2 and p2_list.has("cheers") and p2_list.has("bow_new_year") and triggered_rids.has("bow_new_year"), "P1-3: Reactions Wheel paginates to unlocked seasonal reactions & triggers 'bow_new_year'")
	root.remove_child(rw_ui)
	rw_ui.free()

	# === 5. Tri-Resolution (1320x828, 800x500, 540x360) Zero-Overflow & Zero-Internal-Overlap Audit (w/ 10 Villagers, 40/40 Box & 12 Designs!) ===
	var ev_m := IsleEventModalScript.new()
	ev_m.setup(kernel.db, kernel.seasonal_events, kernel.clock, kernel.wallet, kernel.pockets, kernel.designs, kernel.villagers, null)
	root.add_child(ev_m)
	ev_m.set_anchors_preset(Control.PRESET_TOP_LEFT)
	# Cross-year Year 2 reset verification BEFORE adding mock roster!
	_set_clock_local(kernel, 2027, 11, 25, 16, 0, 0, false)
	ev_m.open_modal("harvest_feast", 0)
	var harv_2027_enabled := ev_m._is_btn_enabled("cta")
	_set_clock_local(kernel, 2027, 2, 6, 14, 0, 0, false)
	var sp_2027_eff := kernel.seasonal_events.get_effective_spring_greeted_vids(2027)
	_assert(harv_2027_enabled and sp_2027_eff.is_empty(), "P1-4: Cross-year Year 2 cleanly resets effective Harvest Feast & Spring Festival UI state without manual barter")

	# Populate stress state: 10-villager full roster, 40/40 derby box, 12 custom design slots!
	var orig_roster := kernel.villagers.roster.duplicate(true)
	var all_v_keys := kernel.db.villagers_by_id.keys()
	for vk_10 in all_v_keys:
		if kernel.villagers.roster.size() >= 10:
			break
		if not kernel.villagers.roster.has(String(vk_10)):
			kernel.villagers.roster[String(vk_10)] = {"id": String(vk_10), "joined_day": 0}
	var orig_box := kernel.seasonal_events.fish_derby_box.duplicate(true)
	kernel.seasonal_events.fish_derby_box.clear()
	for _b40 in range(40):
		kernel.seasonal_events.fish_derby_box.append({"id": "fish_red_snapper", "variant": "normal", "meta": {}, "sell_price": 3000})
	var orig_designs_n := kernel.designs.slots.size()
	while kernel.designs.slots.size() < 12:
		var cp_slot: Dictionary = (kernel.designs.slots[0] as Dictionary).duplicate(true)
		cp_slot["id"] = "design_extra_%d" % kernel.designs.slots.size()
		cp_slot["name"] = "礼花%d" % (kernel.designs.slots.size() + 1)
		kernel.designs.slots.append(cp_slot)

	var all_tri_ok := true
	for vp_sz in [Vector2(1320, 828), Vector2(800, 500), Vector2(540, 360)]:
		root.content_scale_size = Vector2i(int(vp_sz.x), int(vp_sz.y))
		root.size = Vector2i(int(vp_sz.x), int(vp_sz.y))
		ev_m.size = vp_sz
		for eid in ["spring_festival", "cherry_blossom", "fishing_tourney", "bug_off", "fireworks_show", "pumpkin_night", "harvest_feast", "winter_gift_eve", "nye_countdown"]:
			var subtabs: Array = [0, 1] if eid == "fireworks_show" else [0]
			for st_i_v in subtabs:
				var st_i := int(st_i_v)
				ev_m.open_modal(eid, st_i)
				var aud := ev_m.get_layout_audit()
				if int(aud.get("overflow", 1)) != 0 or int(aud.get("internal_overlaps", 1)) != 0:
					all_tri_ok = false
					printerr("  [LAYOUT_FAIL] IsleEventModal %s(tab=%d) at %dx%d: %s" % [eid, st_i, int(vp_sz.x), int(vp_sz.y), str(aud)])
	_assert(all_tri_ok, "Tri-resolution (1320x828 / 800x500 / 540x360) zero overflow & zero internal_overlaps across ALL 9 events w/ 10 villagers, 40/40 box & 12 designs")

	# Verify Derby 40/40 pagination, Fireworks 12-design pagination, and 10-villager 540x360 roster pagination!
	ev_m.size = Vector2(1320, 828)
	ev_m.open_modal("fishing_tourney", 0)
	ev_m.handle_click(ev_m.get_button_rect("derby_page_next").get_center())
	var derby_paged := (ev_m.get_page_index("derby") == 1)
	ev_m.open_modal("fireworks_show", 1)
	ev_m.handle_click(ev_m.get_button_rect("fw_design_page_next").get_center())
	var fw_paged := (ev_m.get_page_index("fw_design") == 1)
	var fw_has_slot8 := false
	for ir_fw in ev_m.get_item_rects():
		if String(ir_fw.get("kind", "")) == "fw_design" and int(ir_fw.get("slot_idx", -1)) == 8:
			fw_has_slot8 = true
	ev_m.open_modal("spring_festival", 0)
	var sp_10_desktop := 0
	for ir_sp in ev_m.get_item_rects():
		if String(ir_sp.get("kind", "")) == "spring_villager":
			sp_10_desktop += 1
	ev_m.size = Vector2(540, 360)
	ev_m.open_modal("spring_festival", 0)
	ev_m.handle_click(ev_m.get_button_rect("roster_page_next").get_center())
	var sp_540_paged := (ev_m.get_page_index("roster") == 1)
	_assert(derby_paged and fw_paged and fw_has_slot8 and sp_10_desktop == 10 and sp_540_paged, "UI Pagination & 10-Villager Roster: Derby 40/40 pages, Fireworks slot #9 selectable, Spring shows all 10 villagers (desktop) & paginates (540x360)")

	# Restore clean roster / box / designs
	kernel.villagers.roster = orig_roster
	kernel.seasonal_events.fish_derby_box = orig_box
	while kernel.designs.slots.size() > orig_designs_n:
		kernel.designs.slots.pop_back()

	# Real click + unified locked-button guard test!
	var sig_clicks: Array[String] = []
	ev_m.draw_raffle_requested.connect(func() -> void: sig_clicks.append("raffle"))
	ev_m.start_derby_requested.connect(func(k_s: String) -> void: sig_clicks.append("start_" + k_s))
	# Set clock cleanly to active Fireworks Show (Aug 2 20:15) so raffle CTA is enabled!
	kernel.clock.initialize_fresh("north", _unix_for_local_ymd_hms(2026, 8, 2, 20, 15, 0, tz_k))
	root.content_scale_size = Vector2i(800, 500)
	root.size = Vector2i(800, 500)
	ev_m.size = Vector2(800, 500)
	ev_m.open_modal("fireworks_show", 1)
	ev_m.handle_click(ev_m.get_button_rect("tab0").get_center())
	ev_m.handle_click(ev_m.get_button_rect("cta").get_center())
	_assert(ev_m.active_subtab == 0 and sig_clicks.has("raffle"), "IsleEventModal real click switches Fireworks tab & emits raffle CTA when active")
	# Now open fishing_tourney while clock is Aug 2 (inactive!) -> locked CTA MUST NOT emit signal!
	ev_m.open_modal("fishing_tourney", 0)
	ev_m.handle_click(ev_m.get_button_rect("cta").get_center())
	_assert(not sig_clicks.has("start_fish"), "IsleEventModal locked button guard blocks click & signal emission when derby inactive")
	# P2-4: Now set clock to ACTIVE Fishing Tourney (Apr 11 10:30) with FULL 40/40 derby box -> clicking locked CTA MUST emit 0 signals & explain box-full!
	kernel.clock.initialize_fresh("north", _unix_for_local_ymd_hms(2026, 4, 11, 10, 30, 0, tz_k))
	var saved_box_act := kernel.seasonal_events.fish_derby_box.duplicate(true)
	kernel.seasonal_events.derby_active = false
	kernel.seasonal_events.fish_derby_box.clear()
	for _fb40 in range(40):
		kernel.seasonal_events.fish_derby_box.append({"id": "fish_red_snapper", "variant": "normal", "meta": {}, "sell_price": 3000})
	ev_m.open_modal("fishing_tourney", 0)
	ev_m._fb_text = ""
	ev_m.handle_click(ev_m.get_button_rect("cta").get_center())
	var act_full_sigs := sig_clicks.count("start_fish")
	var act_full_fb := String(ev_m._fb_text)
	kernel.seasonal_events.fish_derby_box = saved_box_act
	_assert(act_full_sigs == 0 and not act_full_fb.is_empty(), "P2-4: Active Fishing Tourney w/ 40/40 full box emits 0 start_derby_requested signals & displays box-full explanation (sigs=%d fb=%s)" % [act_full_sigs, act_full_fb])
	root.remove_child(ev_m)
	ev_m.free()

	# Real HUD Derby Pill vs Catch Card disjointness & zero-overflow proof across all 3 resolutions!
	var hud_t := IsleHudScript.new()
	hud_t.setup(kernel.db, kernel.tile_map, kernel.clock, kernel.stamina, kernel.nook_miles, kernel.onboarding, kernel.pockets)
	hud_t.seasonal_events = kernel.seasonal_events
	kernel.seasonal_events.derby_active = true
	kernel.seasonal_events.derby_kind = "fish"
	kernel.seasonal_events.derby_time_left_s = 142.0
	kernel.seasonal_events.derby_catches_round = 3
	hud_t.show_catch_card("fish_red_snapper", "鲷鱼", 42.5, "红彤彤的真喜庆！", true, 3, null, false)
	root.add_child(hud_t)
	hud_t.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var hud_tri_ok := true
	for vp_h in [Vector2(1320, 828), Vector2(800, 500), Vector2(540, 360)]:
		hud_t.size = vp_h
		hud_t._layout_controls()
		var dp_r: Rect2 = hud_t.get_derby_pill_rect()
		var cc_r: Rect2 = hud_t.get_catch_card_rect()
		if dp_r.size.x <= 0.0 or dp_r.position.x < 0.0 or dp_r.end.x > vp_h.x or dp_r.end.y > vp_h.y:
			hud_tri_ok = false
		if cc_r.size.x <= 0.0 or cc_r.position.x < 0.0 or cc_r.end.x > vp_h.x or cc_r.end.y > vp_h.y:
			hud_tri_ok = false
		if dp_r.intersects(cc_r):
			hud_tri_ok = false
			printerr("  [HUD_OVERLAP] at %dx%d: derby=%s catch=%s" % [int(vp_h.x), int(vp_h.y), str(dp_r), str(cc_r)])
	_assert(hud_tri_ok, "IsleHud real Derby Pill & Catch Card rects are zero-overflow and strictly disjoint across 1320x828 / 800x500 / 540x360")
	root.remove_child(hud_t)
	hud_t.free()

	# === 6. Live UX Regressions: Single-Click Direct Dispatch, Multi-Option & Trade Guard, 3D Ray Picking (2F Roof + Cafe Counter), Front-Door Pathing & Legacy Wall-Decor Migration ===
	var ux_k := IsleKernelScript.new()
	root.add_child(ux_k)
	ux_k.boot(null, PackedStringArray(["--isle", "--isle-slot=ux_verify", "--isle-seed=20260808", "--isle-sim-utc=%d" % boot_start_utc, "--isle-skip-onboarding", "--no-resident-gateway"]), tmp_root)
	# 6a. Spacious tent & house dimensions + P2-2 Legacy Tent wall-clock migration & unified wall-band snap!
	ux_k.home.stage = 0
	var sp_tent := ux_k.home.get_room_spec("main")
	ux_k.home.stage = 1
	var sp_h1 := ux_k.home.get_room_spec("main")
	ux_k.home.stage = 2
	var sp_h2 := ux_k.home.get_room_spec("main")
	ux_k.home.stage = 0
	_assert(float(sp_tent.get("width_m", 0.0)) >= 9.0 and float(sp_tent.get("depth_m", 0.0)) >= 7.0 and float(sp_h1.get("width_m", 0.0)) >= 12.0 and float(sp_h2.get("width_m", 0.0)) >= 15.0, "UX-3: Tent and both house sizes interiors are spaciously scaled")
	const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
	const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
	var mig_home := IsleHomeScript.new()
	mig_home.from_dict({
		"_v": 2,
		"stage": 0,
		"rooms": {
			"main": {
				"theme": "oak_warm",
				"items": [
					{"uid": "legacy_wc", "id": "furn_wall_clock", "x2": -1, "z2": -4, "rot": 0, "variant": "", "meta": {}},
				],
			}
		},
	})
	var mig_items: Array = (mig_home.rooms["main"] as Dictionary).get("items", []) as Array
	var mig_wc: Dictionary = mig_items[0] as Dictionary if not mig_items.is_empty() else {}
	var tent_spec_m := mig_home.get_room_spec("main")
	var tent_mask_m := mig_home.get_room_mask_info("main")
	var mig_fp := IsleRoomLayoutScript.get_item_footprint("furn_wall_clock", ux_k.db, 0)
	var mig_anchored := IsleRoomLayoutScript.is_wall_item_anchored(int(mig_wc.get("x2", 0)), int(mig_wc.get("z2", 0)), mig_fp, tent_mask_m)
	var mig_wpos := IsleRoomLayoutScript.compute_wall_world_pos(int(mig_wc.get("x2", 0)), int(mig_wc.get("z2", 0)), mig_fp, tent_spec_m, 0)
	# Check the innermost cell of the 1 m wall band. The second rotated cell lies outside it.
	var back_z := -float(tent_spec_m.depth_m) * 0.5
	var edge_z2 := floori((back_z + 1.0) / 0.5 - 0.5)
	var edge_pos := IsleRoomLayoutScript.compute_wall_world_pos(0, edge_z2, Vector2i.ONE, tent_spec_m, 0)
	var rot90_fp := IsleRoomLayoutScript.get_item_footprint("furn_wall_clock", ux_k.db, 90)
	var rot90_chk := IsleRoomLayoutScript.can_place([], tent_mask_m, "furn_wall_clock", -1, edge_z2, 90, ux_k.db)
	var rot90_pos := IsleRoomLayoutScript.compute_wall_world_pos(-1, edge_z2, rot90_fp, tent_spec_m, 90)
	var detached := IsleRoomLayoutScript.can_place([], tent_mask_m, "furn_wall_clock", -1, edge_z2 + 1, 90, ux_k.db)
	_assert(mig_anchored and is_equal_approx(mig_wpos.z, back_z + 0.14) and is_equal_approx(edge_pos.z, back_z + 0.14) and rot90_chk.ok and not detached.ok and is_equal_approx(rot90_pos.z, back_z + 0.14), "P2-2: Legacy tent clock and rotated wall-band edge snap to the back wall, one cell farther is rejected")
	var old_spec := {"width_m": 9.6, "depth_m": 7.4}
	var old_pos := IsleRoomLayoutScript.compute_wall_world_pos(-1, -6, rot90_fp, old_spec, 90)
	_assert(is_equal_approx(old_pos.z, -3.56), "P2-2: Legacy 7.4 m tent keeps its original wall snap")

	# 6b. Front-door pathing invariant: entering player house OR villager house ALWAYS targets SOUTH doorway (z >= bz + bh), NEVER behind!
	var tc_u := ux_k.onboarding.player_tent_cell
	var p_door_w := ux_k._find_building_front_door_pos(ux_k.tile_map, tc_u.x, tc_u.y, 3, 3)
	var p_door_c := IsleTileMapScript.world_to_cell(p_door_w.x, p_door_w.z)
	var v_front_ok := true
	for vk_u in ux_k.villagers.roster.keys():
		var vr_u := ux_k.villagers.roster[vk_u] as Dictionary
		var hca: Array = vr_u.get("house_cell", [-1, -1]) as Array
		if hca.size() == 2 and int(hca[0]) >= 0:
			var vhx := int(hca[0]); var vhz := int(hca[1])
			var v_acts := ux_k.resolve_world_actions({"ok": true, "indoor": false, "pos": ux_k.tile_map.cell_center_world(vhx, vhz), "cell": Vector2i(vhx, vhz)})
			if v_acts.is_empty():
				v_front_ok = false
			else:
				var vst := IsleTileMapScript.world_to_cell((v_acts[0]["stand_pos"] as Vector3).x, (v_acts[0]["stand_pos"] as Vector3).z)
				if vst.y < vhz + 3:
					v_front_ok = false
	_assert(p_door_c.y >= tc_u.y + 3 and v_front_ok, "UX-4: Building entrance pathing ALWAYS targets SOUTH front doorway (never walks behind houses)")

	# 6c. Exact 3D ray-vs-AABB volume picking: tall tree canopy + S6 2-story house roof + Café counter BOTH ends & NPC-vs-furniture depth sorting!
	var rd_28 := Vector3(0.0, -sin(deg_to_rad(28.5)), -cos(deg_to_rad(28.5))).normalized()
	var tree_c := Vector2i(-1, -1)
	for pk_t in ux_k.tile_map.placements.keys():
		var pt_d := ux_k.tile_map.placements[pk_t] as Dictionary
		if String(pt_d.get("kind", "")) in ["fruit_tree", "hardwood_tree", "cedar_tree"]:
			tree_c = Vector2i(int(pt_d["cx"]), int(pt_d["cz"]))
			break
	var ray_tree_ok := false
	if tree_c.x >= 0:
		var tw := ux_k.tile_map.cell_center_world(tree_c.x, tree_c.y)
		var canopy_pt := Vector3(tw.x, tw.y + 3.0, tw.z)
		var ro_canopy := canopy_pt - rd_28 * 30.0
		var ground_behind_c := Vector2i(tree_c.x, maxi(0, tree_c.y - 3))
		var v_pick := ux_k._pick_outdoor_volume_target(ro_canopy, rd_28, ux_k.tile_map, false, ground_behind_c)
		ray_tree_ok = (String(v_pick.get("type", "")) == "placement" and (v_pick.get("cell", Vector2i(-1, -1)) as Vector2i) == tree_c)
	_assert(ray_tree_ok, "UX-2: 3D ray-vs-AABB picking hits tree canopy at -28.5 deg pitch even when ground ray lands 3 tiles behind")
	# P2-1a: S6 2-story house roof center at y = house_y + 8.6m MUST hit player_home!
	var orig_ux_stage := ux_k.home.stage
	ux_k.home.stage = 6
	var h_center := ux_k.tile_map.cell_center_world(tc_u.x + 1, tc_u.y + 1)
	var roof_2f_pt := Vector3(h_center.x, h_center.y + 8.6, h_center.z)
	var ro_roof2f := roof_2f_pt - rd_28 * 35.0
	var pick_roof2f := ux_k._pick_outdoor_volume_target(ro_roof2f, rd_28, ux_k.tile_map, false, Vector2i(tc_u.x + 1, maxi(0, tc_u.y - 7)))
	ux_k.home.stage = orig_ux_stage
	_assert(String(pick_roof2f.get("type", "")) == "player_home", "P2-1: 3D picking hits S6/S7 2-story house roof at y=+8.6m (got=%s)" % str(pick_roof2f))
	# P2-1b: Café curved counter BOTH ends (x=-2.2 & x=+2.2, y=1.02, z=-0.47) + foreground counter beats behind-counter NPC!
	var orig_cafe_open := ux_k.cafe.is_open
	ux_k.cafe.is_open = true
	var cf_enter := ux_k.enter_cafe_shop()
	var cf_node_ok := ux_k.interior_stage.get_furniture_node("cf_counter") != null
	var ro_cr := Vector3(2.2, 1.02, -0.47) - rd_28 * 12.0
	var ro_cl := Vector3(-2.2, 1.02, -0.47) - rd_28 * 12.0
	var hit_cr = ux_k.interior_stage.pick_placed_item_hit_by_ray(ro_cr, rd_28)
	var hit_cl = ux_k.interior_stage.pick_placed_item_hit_by_ray(ro_cl, rd_28)
	# Aim ray straight through front counter top (0.15, 0.90, -0.05) toward Beidou standing behind counter at (0.15, 0.0, -1.72)
	var ray_to_beidou := (Vector3(0.15, 0.85, -1.72) - Vector3(0.15, 1.00, -0.05)).normalized()
	var ro_front := Vector3(0.15, 1.00, -0.05) - ray_to_beidou * 8.0
	var cf_f_hit = ux_k.interior_stage.pick_placed_item_hit_by_ray(ro_front, ray_to_beidou)
	var cf_n_hit = ux_k.interior_stage.pick_indoor_npc_by_ray(ro_front, ray_to_beidou)
	var counter_beats_beidou = (not cf_f_hit.is_empty()) and (not cf_n_hit.is_empty()) and float(cf_f_hit["t"]) < float(cf_n_hit["t"])
	ux_k.exit_interior()
	ux_k.cafe.is_open = orig_cafe_open
	_assert(bool(cf_enter.get("ok", false)) and cf_node_ok and String(hit_cr.get("uid", "")) == "cf_counter" and String(hit_cl.get("uid", "")) == "cf_counter" and counter_beats_beidou, "P2-1: Café curved counter hits at BOTH right (2.2) & left (-2.2) ends and foreground counter beats behind-counter NPC (r=%s l=%s f=%s n=%s)" % [str(hit_cr), str(hit_cl), str(cf_f_hit), str(cf_n_hit)])

	# 6d. P1-3 & P2-4: Single-option REAL multi-meter walk via _process() arrives & opens Nook Stop modal (zero zero-distance shortcut!)
	var po_u := ux_k.tile_map.get_plaza_origin()
	var atm_start_c := Vector2i(po_u.x + 1, po_u.y + 6) # 4 tiles (8.0m) south of ATM stand_pos (po_u.x+1, po_u.y+2)!
	ux_k.teleport_player_to_cell(atm_start_c)
	var atm_start_pos := ux_k.player_actor.current_anchor_pos
	var atm_hit := {"ok": true, "indoor": false, "pos": ux_k.tile_map.cell_center_world(po_u.x + 1, po_u.y + 1), "cell": Vector2i(po_u.x + 1, po_u.y + 1)}
	var atm_acts := ux_k.resolve_world_actions(atm_hit)
	ux_k._on_world_left_clicked(Vector2(200, 200), atm_hit)
	var atm_closed_before_walk = (not ux_k.ui_root.nook_stop_modal.is_open) and (not ux_k.ui_root.context_menu.is_open) and ux_k.player_controller.is_moving()
	for _step_i in range(160):
		if ux_k.ui_root.nook_stop_modal.is_open:
			break
		ux_k.player_controller._process(0.05)
	var atm_walked_dist := ux_k.player_actor.current_anchor_pos.distance_to(atm_start_pos)
	var atm_actually_opened = ux_k.ui_root.nook_stop_modal.is_open
	ux_k.ui_root.close_all_modals()
	_assert(atm_acts.size() == 1 and String(atm_acts[0].get("kind", "")) == "nook_stop" and atm_closed_before_walk and atm_walked_dist >= 6.0 and atm_actually_opened, "UX-1 & P2-4: Single-option ATM click starts closed, walks %.2fm via _process(), and opens NookStop on arrival" % atm_walked_dist)

	# Multi-option 1: Diggable grass while carrying a shovel -> 2 options [walk, shovel_cell], left-click opens context menu!
	ux_k.pockets.unequip()
	ux_k.pockets.slots.fill({})
	ux_k.pockets.add_item("tool_shovel", 1)
	ux_k.pockets.equipped_slot = 0
	var grass_c := Vector2i(-1, -1)
	for gz_s in range(po_u.y + 4, po_u.y + 12):
		for gx_s in range(po_u.x - 4, po_u.x + 12):
			if ux_k.tile_map.in_bounds(gx_s, gz_s) and ux_k.tile_map.get_ground(gx_s, gz_s) == IsleTileMapScript.Ground.GRASS and ux_k.tile_map.get_walkable_land(gx_s, gz_s) and ux_k.tile_map.get_placement_at(gx_s, gz_s).is_empty() and ux_k.tile_map.get_ground_placement_at(gx_s, gz_s).is_empty():
				grass_c = Vector2i(gx_s, gz_s)
				break
		if grass_c.x >= 0:
			break
	_assert(grass_c.x >= 0, "P1-3 setup: located diggable grass cell near plaza")
	var grass_hit := {"ok": true, "indoor": false, "pos": ux_k.tile_map.cell_center_world(grass_c.x, grass_c.y), "cell": grass_c}
	var grass_acts := ux_k.resolve_world_actions(grass_hit)
	ux_k._on_world_left_clicked(Vector2(220, 220), grass_hit)
	ux_k.ui_root.context_menu._update_hold(Time.get_ticks_msec() + 300, true)
	var grass_menu_opened := ux_k.ui_root.context_menu.is_open
	ux_k.ui_root.close_context_menu()
	_assert(grass_acts.size() == 2 and grass_menu_opened, "P1-3: Diggable grass + shovel produces 2 actions [walk, shovel_cell] on hold (n=%d)" % grass_acts.size())

	# Multi-option 2 & Otter Trade Guard: Swimming ocean -> 2 options [swim_to, dive] opens menu; clicking near Langzhe w/ scallop opens menu & does NOT consume scallop until explicitly chosen!
	var sea_c := Vector2i(-1, -1)
	for sz_o in range(IsleTileMapScript.HEIGHT):
		for sx_o in range(IsleTileMapScript.WIDTH):
			if ux_k.sea_field.is_swimmable(sx_o, sz_o):
				sea_c = Vector2i(sx_o, sz_o)
				break
		if sea_c.x >= 0:
			break
	_assert(sea_c.x >= 0, "P1-3 setup: located swimmable sea cell for ocean action menu check")
	ux_k.swim_state.begin_enter(sea_c)
	ux_k.swim_state.tick(1.0)
	ux_k.player_actor.current_anchor_pos = ux_k.tile_map.cell_center_world(sea_c.x, sea_c.y)
	var sea_hit := {"ok": true, "indoor": false, "pos": ux_k.tile_map.cell_center_world(sea_c.x, sea_c.y), "cell": sea_c}
	var sea_acts := ux_k.resolve_world_actions(sea_hit)
	ux_k._on_world_left_clicked(Vector2(240, 240), sea_hit)
	ux_k.ui_root.context_menu._update_hold(Time.get_ticks_msec() + 300, true)
	var sea_menu_opened := ux_k.ui_root.context_menu.is_open
	ux_k.ui_root.close_context_menu()
	_assert(sea_acts.size() == 2 and sea_menu_opened, "P1-3: Swimmable ocean while swimming produces 2 actions [swim_to, dive] on hold (n=%d)" % sea_acts.size())

	ux_k.pockets.add_item("sea_scallop", 1)
	var scallops_before := ux_k.pockets.count_item("sea_scallop")
	var otter_pos := ux_k.tile_map.cell_center_world(sea_c.x, sea_c.y)
	ux_k.diving.otter_visible = true
	ux_k.diving.otter_active_pos = otter_pos
	ux_k.diving.otter_spawn_dk = ux_k.clock.get_current_day_key()
	ux_k.diving.otter_traded_dk = -1
	var otter_hit := {"ok": true, "indoor": false, "pos": otter_pos + Vector3(0.5, 0.0, 0.0), "cell": sea_c}
	ux_k._on_world_left_clicked(Vector2(260, 260), otter_hit)
	ux_k.ui_root.context_menu._update_hold(Time.get_ticks_msec() + 300, true)
	var otter_menu_opened := ux_k.ui_root.context_menu.is_open
	var scallops_after_click := ux_k.pockets.count_item("sea_scallop")
	# Now explicitly select trade_otter from menu -> consumes scallop!
	var otter_acts := ux_k.resolve_world_actions(otter_hit)
	ux_k._dispatch_rimworld_action(otter_acts[0])
	var scallops_after_confirm := ux_k.pockets.count_item("sea_scallop")
	_assert(otter_menu_opened and scallops_after_click == scallops_before and scallops_after_confirm == scallops_before - 1, "P1-3: Holding near Langzhe opens the menu WITHOUT consuming scallop (before=%d after_click=%d after_confirm=%d)" % [scallops_before, scallops_after_click, scallops_after_confirm])
	_dispose_kernel(ux_k)

	_dispose_kernel(kernel)
	_cleanup_dir(ProjectSettings.globalize_path(tmp_root))
	print("M8_SOAK_EVENTS_CHECK_RESULT pass=%d fail=%d" % [_pass, _fail])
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
