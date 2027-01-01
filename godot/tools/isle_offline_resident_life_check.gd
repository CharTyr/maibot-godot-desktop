extends SceneTree
## Comprehensive isolated headless regression suite for the 5 Offline Resident Life Perfection pillars:
##   1. Non-hero bedtime & fatigue real home sleep, bed occupancy, reload restoration, morning exit & stale control_gen guard
##   2. All-resident indoor micro-theatre (easel/instrument/bookshelf/mirror), real autonomous hobby fishing (cast_rod_for + reel_in_for + preemption cancel), & 4th-wall glance
##   3. All 16 trait behavioral modifiers cleanly differentiated (zero mood/affinity scores)
##   4. Seated dining meal arc (diner purchase & eat + Bells conservation) & autonomous player stall shopping (self-buy guard + 2400 G buffer + daily persistence)
##   5. Phase 1D learned habits: strict player/agent-only source guard (autonomy rejected), promotion/cap<=3, empty-state omission, fail-closed tamper rejection, & 4-viewport UI audit (440x276..1320x828)

const KernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleResidentStateScript = preload("res://scripts/isle/core/isle_resident_state.gd")
const IsleResidentTraitsScript = preload("res://scripts/isle/core/isle_resident_traits.gd")
const IslePersonalityQuirksScript = preload("res://scripts/isle/agents/isle_personality_quirks.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IslePlayerCommerceScript = preload("res://scripts/isle/facilities/isle_player_commerce.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleReservationsScript = preload("res://scripts/isle/agents/isle_reservations.gd")
const IsleLifePickerScript = preload("res://scripts/isle/agents/isle_life_picker.gd")
const IsleActivitySlotScript = preload("res://scripts/isle/agents/isle_activity_slot.gd")
const MakerScript = preload("res://scripts/valley_character_maker.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

var passed: int = 0
var failed: int = 0
var k: Node = null
var base_dir: String = ""
var now_utc: int = 1781488800 # daytime UTC anchor


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		passed += 1
		print("[PASS] ", label)
	else:
		failed += 1
		printerr("[FAIL] ", label, (" :: " + str(detail)) if str(detail) != "" else "")


func _click(pos: Vector2, button: int = MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.position = pos
	return ev


func _open_kernel(slot_name: String, dir_path: String, utc_sec: int = -1) -> Dictionary:
	k = KernelScript.new()
	root.add_child(k)
	var use_utc := utc_sec if utc_sec > 0 else now_utc
	var args := PackedStringArray([
		"--isle-slot=%s" % slot_name,
		"--isle-seed=20260404",
		"--isle-sim-utc=%d" % use_utc,
		"--no-resident-gateway",
	])
	var res: Dictionary = k.boot(null, args, dir_path)
	if bool(res.get("ok", false)):
		k.set_process(false)
		if k.player_controller != null:
			k.player_controller.set_process(false)
	return res


func _close_kernel() -> void:
	if k != null and is_instance_valid(k):
		k.shutdown_kernel()
		k.queue_free()
		k = null
	await process_frame
	await process_frame


func _find_build_site_near(origin: Vector2i, w: int = 4, h: int = 3) -> Vector2i:
	for r in range(2, 22):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var cx := origin.x + dx
				var cz := origin.y + dz
				if cx < 10 or cz < 12 or cx + w >= 102 or cz + h >= 86:
					continue
				var ok := true
				var h0: int = k.tile_map.get_height(cx, cz)
				for zz in range(cz - 1, cz + h + 2):
					for xx in range(cx - 1, cx + w + 1):
						if not k.tile_map.in_bounds(xx, zz) or not k.tile_map.get_walkable_land(xx, zz) or k.tile_map.get_height(xx, zz) != h0:
							ok = false
							break
						if not k.tile_map.get_placement_at(xx, zz).is_empty():
							ok = false
							break
					if not ok:
						break
				if ok:
					return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _find_buildable_sites(want_count: int) -> Array[Vector2i]:
	k.tile_nav._ensure_synced()
	var tm: IsleTileMap = k.tile_map
	var bp1: Dictionary = IsleHouseBlueprintScript.default_blueprint_for_stage(1, "terracotta")
	var plaza_o: Vector2i = tm.get_plaza_origin()
	var cands: Array[Vector2i] = []
	for cz in range(16, IsleTileMap.HEIGHT - 20, 2):
		for cx in range(14, IsleTileMap.WIDTH - 16, 2):
			cands.append(Vector2i(cx, cz))
	cands.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(plaza_o) < b.distance_squared_to(plaza_o)
	)
	var picked: Array[Vector2i] = []
	for cand in cands:
		var too_close := false
		for ex in picked:
			if absf(float(cand.x - ex.x)) < 5.0 and absf(float(cand.y - ex.y)) < 5.0:
				too_close = true
				break
		if too_close:
			continue
		var chk: Dictionary = IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, cand.x, cand.y, -1, -1, 0, 0, 3, 3, true, bp1, "", k.homes)
		if bool(chk.get("ok", false)):
			picked.append(cand)
			if picked.size() >= want_count:
				break
	return picked


func _build_ready_player_home(site: Vector2i, display_name: String = "") -> String:
	k.island_eval.island_designer_unlocked = true
	var br: Dictionary = k.build_new_home_op(site, 1, "", display_name)
	if not bool(br.get("ok", false)):
		return ""
	k.tile_nav._ensure_synced()
	return String(br.get("home_id", ""))


func _setup_world(slot_name: String, dir_path: String) -> Dictionary:
	var boot_r := _open_kernel(slot_name, dir_path)
	_check(bool(boot_r.get("ok", false)), "boot fresh slot %s" % slot_name, boot_r)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		var cb_r: Dictionary = k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		_check(bool(cb_r.get("ok", false)), "place partner cabin", cb_r)
	var site: Vector2i = k._find_pitch_tent_site_near_player()
	if site.x < 0:
		site = IsleOnboardingScript.find_starter_site(k.tile_map)
	_check(site.x >= 0 and k._do_pitch_tent(site), "pitch hero tent")
	await physics_frame
	await physics_frame

	# Build a dedicated home for res3 and a vacant dining venue
	var sites := _find_buildable_sites(2)
	_check(sites.size() == 2, "found 2 valid stage-1 building sites", sites.size())
	var hid3 := _build_ready_player_home(sites[0], "小鹿之家") if sites.size() >= 1 else ""
	_check(not hid3.is_empty(), "build player home for res3", hid3)
	var hid_diner := _build_ready_player_home(sites[1], "暖风食肆") if sites.size() >= 2 else ""
	_check(not hid_diner.is_empty(), "build vacant dining venue", hid_diner)

	var rec3 := MakerScript.read_recipe(MakerScript.from_seed(303, true))
	var cr3: Dictionary = k.create_resident("林间小鹿", rec3, "classic", hid3)
	_check(bool(cr3.get("ok", false)), "create res3 bound to hid3", cr3)
	var cid3 := String(cr3.get("char_id", ""))

	var rec4 := MakerScript.read_recipe(MakerScript.from_seed(404, true))
	var cr4: Dictionary = k.create_resident("海风阿青", rec4, "classic", hid3)
	_check(bool(cr4.get("ok", false)), "create res4", cr4)
	var cid4 := String(cr4.get("char_id", ""))

	return {"cid3": cid3, "cid4": cid4, "hid3": hid3, "hid_diner": hid_diner}


func _audit_rects_no_overlap(bounds: Rect2, rects: Array[Rect2]) -> Dictionary:
	var inside := true
	var overlap := false
	var min_w := 9999.0
	var min_h := 9999.0
	var detail := ""
	for i in range(rects.size()):
		var ri := rects[i]
		if not ri.has_area():
			continue
		min_w = minf(min_w, ri.size.x)
		min_h = minf(min_h, ri.size.y)
		if not bounds.grow(1.0).encloses(ri):
			inside = false
			detail = "outside bounds=%s rect=%s" % [str(bounds), str(ri)]
			break
		for j in range(i + 1, rects.size()):
			var rj := rects[j]
			if rj.has_area() and ri.grow(-0.5).intersects(rj.grow(-0.5)):
				overlap = true
				detail = "overlap %s vs %s" % [str(ri), str(rj)]
				break
		if overlap:
			break
	return {"inside": inside, "overlap": overlap, "min_w": min_w, "min_h": min_h, "detail": detail}


func _run() -> void:
	base_dir = OS.get_user_data_dir().path_join("offline_life_chk_%d" % Time.get_ticks_usec())
	_check_1_sixteen_trait_modifiers()
	await _check_2_non_hero_home_sleep_and_morning_exit()
	await _check_3_indoor_vignettes_and_hobby_fishing()
	await _check_4_seated_dining_and_player_stall_commerce()
	await _check_5_learned_habits_source_guard_persistence_and_4vp_ui()
	await _check_6_five_approved_ai_upgrades()
	await _close_kernel()
	print("[SUMMARY] ISLE_OFFLINE_RESIDENT_LIFE_CHECK passed=%d failed=%d" % [passed, failed])
	quit(1 if failed > 0 else 0)


# =============================================================================
# 1. All 16 Trait Behavioral Modifiers (Pure, Observable, Zero Mood Scores)
# =============================================================================
func _check_1_sixteen_trait_modifiers() -> void:
	var st_dil := IsleResidentStateScript.new()
	st_dil.setup(null, "res_dil", "resident", "home_1")
	st_dil.set_personality_profile(["勤快", "外向", "规律", "好奇", "活泼"], ["钓鱼"], "早起")

	var st_laz := IsleResidentStateScript.new()
	st_laz.setup(null, "res_laz", "resident", "home_1")
	st_laz.set_personality_profile(["慵懒", "内向", "随性", "恋家", "悠闲"], ["阅读"], "夜猫子")

	var st_care := IsleResidentStateScript.new()
	st_care.setup(null, "res_care", "resident", "home_1")
	st_care.set_personality_profile(["细心", "体贴", "专注", "贪吃", "爱玩"], ["美食"], "普通")

	_check(IslePersonalityQuirksScript.duty_cooldown_scale(st_dil) < 0.75 and IslePersonalityQuirksScript.duty_cooldown_scale(st_laz) > 1.35, "16-trait: 勤快 vs 慵懒 duty cooldowns diverge", [IslePersonalityQuirksScript.duty_cooldown_scale(st_dil), IslePersonalityQuirksScript.duty_cooldown_scale(st_laz)])
	_check(IslePersonalityQuirksScript.seat_duration_scale(st_dil) < 0.75 and IslePersonalityQuirksScript.seat_duration_scale(st_laz) > 1.50, "16-trait: 勤快/活泼 vs 慵懒/悠闲 seat duration diverge")
	_check(IslePersonalityQuirksScript.walk_speed_scale(st_dil) > 1.08 and IslePersonalityQuirksScript.walk_speed_scale(st_laz) < 0.85, "16-trait: 活泼/勤快 vs 悠闲/慵懒 walk speed diverge")
	_check(IslePersonalityQuirksScript.social_cooldown_scale(st_dil) < 0.65 and IslePersonalityQuirksScript.social_cooldown_scale(st_laz) > 1.50, "16-trait: 外向 vs 内向 social cooldown diverge")
	_check(IslePersonalityQuirksScript.bedtime_energy_threshold(st_dil) >= 95.0 and IslePersonalityQuirksScript.bedtime_energy_threshold(st_laz) <= 75.0, "16-trait: 规律 vs 随性 bedtime energy threshold diverge")
	_check(IslePersonalityQuirksScript.roam_radius_scale(st_dil) > 1.25 and IslePersonalityQuirksScript.roam_radius_scale(st_laz) < 0.70, "16-trait: 好奇 vs 恋家 roam radius diverge")
	_check(IslePersonalityQuirksScript.curiosity_weight_mult(st_dil) >= 2.0, "16-trait: 好奇 curiosity multiplier active")
	_check(IslePersonalityQuirksScript.prefers_home_stay(st_laz) and not IslePersonalityQuirksScript.prefers_home_stay(st_dil), "16-trait: 恋家/内向 prefers home stay")
	_check(IslePersonalityQuirksScript.deposit_free_slots_threshold(st_care) == 6, "16-trait: 细心 deposits earlier (threshold=6)")
	_check(IslePersonalityQuirksScript.share_food_recipient_fullness(st_care) >= 75.0 and IslePersonalityQuirksScript.share_food_cooldown_scale(st_care) < 0.75, "16-trait: 体贴 shares food earlier & more warmly")
	_check(IslePersonalityQuirksScript.focus_duration_scale(st_care) >= 1.50, "16-trait: 专注+细心 extends focused dwell time")
	_check(IslePersonalityQuirksScript.hungry_seek_threshold(st_care) == 48.0, "16-trait: 贪吃 seeks meal earlier at fullness<=48")
	_check(IslePersonalityQuirksScript.prefers_duo_play(st_care), "16-trait: 爱玩 prefers duo play")


# =============================================================================
# 2. Non-Hero Real Home Sleep, Stale Control-Gen Guard, Reload & Morning Exit
# =============================================================================
func _check_2_non_hero_home_sleep_and_morning_exit() -> void:
	var slot_dir := base_dir.path_join("sleep_flow")
	var ctx := await _setup_world("offline_sleep", slot_dir)
	var cid3 := String(ctx["cid3"])
	var hid3 := String(ctx["hid3"])
	var st3: IsleResidentState = k.residents.get_resident(cid3)
	var h3: IsleHome = k.homes.get_home(hid3)

	# Place a real bed inside hid3/main
	var place_bed_r: Dictionary = k.session.commit_op("player", "place_test_bed", func() -> Dictionary:
		var pk3: IslePockets = k.get_resident_pockets(cid3)
		pk3.add_item("furn_bed_wide", 1)
		var slot_i := -1
		for i in range(pk3.capacity):
			if String(pk3.get_slot(i).get("id", "")) == "furn_bed_wide":
				slot_i = i
				break
		return h3.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": slot_i, "x2": -2, "z2": -2, "rot": 0}, pk3, k.db, Vector2i(99999, 99999), null, null)
	)
	_check(bool(place_bed_r.get("ok", false)), "place real bed in res3 home", place_bed_r)
	k.indoor_world.invalidate_room_walk(hid3, "main")

	# Set clock to 23:00 (night for 普通 chronotype) and energy = 65.0
	var dt0: Dictionary = k.clock.get_datetime()
	var cur_hr := int(dt0.get("hour", 10))
	var delta_hr := posmod(23 - cur_hr, 24)
	k.clock.sim_now_utc_override = int(k.clock.get_effective_utc_sec()) + delta_hr * 3600
	var bd3: Variant = k.get_resident_body(cid3)
	bd3.energy = 65.0

	# Stale control_gen arrival guard: if player took over mid-walk, late arrival MUST NOT put res3 to sleep!
	var gen_before: int = k.autonomy.get_control_gen(cid3)
	k.autonomy.claim(cid3, "player", "", "test_hold")
	var stale_r: Dictionary = k.personal_life.on_duty_arrived(k, cid3, {
		"kind": "personal_duty",
		"duty": "",
		"sub_kind": "go_home_sleep:%s:sleep" % hid3,
		"home_id": hid3,
		"sleep_mode": "sleep",
		"control_gen": gen_before,
	})
	_check(not bool(stale_r.get("ok", false)) and bd3.mode == "awake", "stale control_gen sleep arrival rejected during player takeover", [stale_r, bd3.mode])
	k.autonomy.release(cid3, "player", -1, 23, k.clock.get_current_day_key(), k.session.world_seed, k.tile_map, "", "test_hold")

	# Mega-P0 (plan_seq == -1): Verify personal_life outdoor walk is NEVER cancelled as "replanned" by autonomy.tick!
	var door_w3: Vector3 = k.personal_life._resolve_home_front_door_pos(k, hid3)
	var act3_sl: ValleyResidentActor = k.get_resident_actor(cid3)
	var walk_start := Vector3.INF
	for rx in range(-10, 11):
		for rz in range(4, 12):
			var c_try := IsleTileMapScript.world_to_cell(door_w3.x, door_w3.z) + Vector2i(rx, rz)
			if k.tile_map.in_bounds(c_try.x, c_try.y) and k.tile_nav.is_walkable(c_try.x, c_try.y):
				var w_try: Vector3 = k.tile_map.cell_center_world(c_try.x, c_try.y)
				if Vector2(w_try.x - door_w3.x, w_try.z - door_w3.z).length() >= 4.0 and k.tile_nav.are_cells_connected(c_try, IsleTileMapScript.world_to_cell(door_w3.x, door_w3.z)):
					walk_start = w_try
					break
		if walk_start.is_finite():
			break
	if act3_sl != null and walk_start.is_finite():
		act3_sl.current_anchor_pos = walk_start
		act3_sl.position = walk_start
		act3_sl.visible = true
		# Ensure villager_autonomy has a live outdoor plan with replan_seq >= 1 before dispatch!
		k.autonomy.tick(0.05, k.villagers, k.world_props, k.tile_map, 23, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, k.world_props.catalog, true)
		var disp_sl: Dictionary = k.personal_life.try_go_home_sleep_or_rest(k, cid3, false)
		_check(bool(disp_sl.get("ok", false)) and bool(disp_sl.get("dispatched", false)), "non-hero outdoor sleep walk dispatches via mover", disp_sl)
		var mv3_sl: Variant = k.player_controller.get_mover(cid3)
		var tag3_sl: Dictionary = mv3_sl.get_autonomy_tag() if mv3_sl != null else {}
		_check(String(tag3_sl.get("personal_duty", "")) == "go_home_sleep", "mover autonomy tag preserves personal_duty provenance", tag3_sl)
		# Run autonomy.tick + mover stepping together for 10 frames -> walk MUST survive (NOT cancelled as replanned!)
		for _f in range(10):
			k.autonomy.tick(0.05, k.villagers, k.world_props, k.tile_map, 23, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, k.world_props.catalog, true)
			k.player_controller._process(0.05)
		_check(k.is_resident_moving(cid3), "Mega-P0: villager_autonomy.tick NEVER cancels live personal_life walk as replanned")
		if mv3_sl != null:
			mv3_sl.cancel_click_walk(true, "sleep_test_cleanup")
		k.personal_life._sleep_walk_cd.erase(cid3)

	# Complete bedtime home sleep into real bed
	var sl_r: Dictionary = k.personal_life.try_go_home_sleep_or_rest(k, cid3, true)
	_check(bool(sl_r.get("ok", false)) and bool(sl_r.get("used_bed", false)), "non-hero resident enters own home and sleeps in real bed", sl_r)
	_check(bd3.mode == "sleep" and bd3.home_rest and not bd3.bed.is_empty(), "non-hero body persisted sleep + home_rest + bed", [bd3.mode, bd3.home_rest, bd3.bed])
	_check(k.indoor_world.is_in_home(cid3, hid3) and not ((k.indoor_world._presence.get(cid3, {}) as Dictionary).get("seat", {}) as Dictionary).is_empty(), "indoor_world tracks non-hero sleeping in own home bed")

	# Full disk reload restores non-hero sleeping in bed!
	var saved_utc: int = k.clock.get_effective_utc_sec()
	await _close_kernel()
	var reopen_r := _open_kernel("offline_sleep", slot_dir, saved_utc)
	_check(bool(reopen_r.get("ok", false)), "reopen slot with sleeping non-hero resident", reopen_r)
	var bd3_re: Variant = k.get_resident_body(cid3)
	_check(bd3_re.mode == "sleep" and bd3_re.home_rest and k.indoor_world.is_in_home(cid3, hid3), "disk reload restores non-hero resident sleeping in own bed", [bd3_re.mode, k.indoor_world.is_in_home(cid3, hid3)])

	# Experiential #1 + Opus P2-2: Night sleep stays asleep even after energy reaches 100 while still night!
	bd3_re.energy = 100.0
	bd3_re.advance(k, 1.0, false, cid3)
	_check(bd3_re.mode == "sleep", "night home sleep stays asleep at energy=100 while still night (chronotype intact)", bd3_re.mode)
	_check(k.indoor_world.is_in_home(cid3, hid3), "sleeping resident stays indoors during night")

	# Opus P0-1: Pure reload morning wake & exit WITHOUT any manual _auto_home_sleep_cids seeding!
	_check(not k.personal_life._auto_home_sleep_cids.has(cid3), "pure reload has empty volatile _auto_home_sleep_cids")
	var dt_n: Dictionary = k.clock.get_datetime()
	var to_morn := posmod(8 - int(dt_n.get("hour", 23)), 24)
	k.clock.sim_now_utc_override = int(k.clock.get_effective_utc_sec()) + to_morn * 3600
	bd3_re.advance(k, 1.0, false, cid3)
	_check(bd3_re.mode == "awake", "non-hero wakes cleanly once morning arrives after reload", bd3_re.mode)
	k.personal_life._sim_clock_s += 1.0
	k.personal_life._tick_auto_home_sleep_and_wake(k, k.residents.list_resident_ids(), 1.0)
	k.personal_life._sim_clock_s += 3.0
	k.personal_life._tick_auto_home_sleep_and_wake(k, k.residents.list_resident_ids(), 3.0)
	_check(not k.indoor_world.is_indoors(cid3), "Opus P0-1: resident exits own home outdoors in the morning after pure reload without manual map injection")
	await _close_kernel()


# =============================================================================
# 3. All-Resident Indoor Micro-Theatre, Prop Cleanup & Real Hobby Fishing
# =============================================================================
func _check_3_indoor_vignettes_and_hobby_fishing() -> void:
	var slot_dir := base_dir.path_join("vignette_fish_flow")
	var ctx := await _setup_world("offline_vig_fish", slot_dir)
	var cid3 := String(ctx["cid3"])
	var hid3 := String(ctx["hid3"])
	var st3: IsleResidentState = k.residents.get_resident(cid3)
	var h3: IsleHome = k.homes.get_home(hid3)
	var pk3: IslePockets = k.get_resident_pockets(cid3)

	# Place easel, piano, bookshelf, and vanity inside hid3/main
	var place_r: Dictionary = k.session.commit_op("player", "place_vignette_props", func() -> Dictionary:
		var coords: Array[Array] = [
			["furn_artist_easel_canvas", -4, -4],
			["furn_piano_upright", 2, -4],
			["furn_bookshelf", -4, 0],
			["furn_vanity_mirror_desk", 2, 0],
		]
		for spec in coords:
			var iid := String(spec[0])
			pk3.add_item(iid, 1)
			var si := -1
			for i in range(pk3.capacity):
				if String(pk3.get_slot(i).get("id", "")) == iid:
					si = i
					break
			if si >= 0:
				h3.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": si, "x2": int(spec[1]), "z2": int(spec[2]), "rot": 0}, pk3, k.db, Vector2i(99999, 99999), null, null)
		return {"ok": true}
	)
	_check(bool(place_r.get("ok", false)), "place indoor vignette furniture in hid3")
	k.indoor_world.invalidate_room_walk(hid3, "main")

	# Set hobby = 绘画 -> enters hid3 -> chooses easel vignette + paintbrush prop!
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, ["专注"], ["绘画"], "普通", "player")
	k.indoor_world.enter_home_for(k, cid3, hid3, "main", "front", true)
	var v_paint: Dictionary = k.personal_life.try_indoor_vignette(k, cid3, true)
	_check(bool(v_paint.get("ok", false)) and String(v_paint.get("kind", "")) == "easel", "绘画 resident selects indoor easel vignette", v_paint)
	var rec_in := k.indoor_world._presence.get(cid3, {}) as Dictionary
	_check(String(rec_in.get("prop", "")) == "paintbrush", "easel vignette equips paintbrush prop in indoor_world", rec_in.get("prop", ""))
	# Opus P2-1: control takeover cleanly clears indoor vignette prop so standing resident never holds paintbrush forever!
	k.autonomy.claim(cid3, "player", "", "prop_clear_chk")
	var rec_after_tk := k.indoor_world._presence.get(cid3, {}) as Dictionary
	_check(String(rec_after_tk.get("prop", "")).is_empty(), "Opus P2-1: player takeover clears indoor vignette prop", rec_after_tk.get("prop", ""))
	k.autonomy.release(cid3, "player", -1, 12, k.clock.get_current_day_key(), k.session.world_seed, k.tile_map, "", "prop_clear_chk")

	# Set hobby = 音乐 -> selects piano instrument vignette!
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, ["活泼"], ["音乐"], "普通", "player")
	var v_mus: Dictionary = k.personal_life.try_indoor_vignette(k, cid3, true)
	_check(bool(v_mus.get("ok", false)) and String(v_mus.get("kind", "")) == "instrument", "音乐 resident selects indoor instrument vignette", v_mus)

	# Set hobby = 阅读 -> selects bookshelf reading vignette!
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, ["专注"], ["阅读"], "普通", "player")
	var v_rd: Dictionary = k.personal_life.try_indoor_vignette(k, cid3, true)
	_check(bool(v_rd.get("ok", false)) and String(v_rd.get("kind", "")) == "bookshelf", "阅读 resident selects indoor bookshelf vignette", v_rd)

	# Research Bug #4: Autonomous indoor vignette (force=false) in a 4-item room uses weighted top-3 selection (no A-B-A-B ping-pong!)
	var seen_v_kinds: Dictionary = {}
	for _vi in range(20):
		var v_auto: Dictionary = k.personal_life.try_indoor_vignette(k, cid3, false)
		if bool(v_auto.get("ok", false)):
			var vk_a := String(v_auto.get("kind", ""))
			if not vk_a.is_empty():
				seen_v_kinds[vk_a] = int(seen_v_kinds.get(vk_a, 0)) + 1
				var vst_cur := k.personal_life._indoor_vignette_state.get(cid3, {}) as Dictionary
				vst_cur["last_kind"] = vk_a
				k.personal_life._indoor_vignette_state[cid3] = vst_cur
		if k.indoor_world.is_resident_walking_indoors(cid3):
			var rec_w := k.indoor_world._presence.get(cid3, {}) as Dictionary
			rec_w["waypoints"] = []
			rec_w["wp_idx"] = 0
			rec_w["pending_action"] = {}
			k.indoor_world._presence[cid3] = rec_w
	_check(seen_v_kinds.size() >= 3, "Research Bug #4: 20 autonomous indoor vignette picks visit >= 3 distinct kinds (no A-B ping-pong)", seen_v_kinds)

	# Research Bug #1: Strict tag/tool_kind classification (no substring false positives!)
	_check(k.personal_life._classify_indoor_vignette_item("furn_mermaid_vanity", k.db) == "mirror", "Research Bug #1: furn_mermaid_vanity tagged vanity -> mirror vignette")
	_check(k.hero_life.classify_vignette_item(k, "furn_piano_bench_velvet") == "", "Research Bug #1: furn_piano_bench_velvet is NOT misclassified as instrument")
	_check(k.hero_life.classify_vignette_item(k, "furn_piano_upright") == "instrument", "Research Bug #1: furn_piano_upright still classified as instrument")
	# Ensure autonomy has bound villagers/db context just like live frame 1
	k.autonomy.tick(0.02, k.villagers, k.world_props, k.tile_map, 10, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, k.world_props.catalog, true)
	k.session.commit_op("player", "give_cabinet_no_net", func() -> Dictionary:
		for si_c in range(pk3.capacity):
			pk3.edit_slots()[si_c] = {}
		return pk3.add_item("furn_hutch_china_cabinet", 1)
	, "", {}, false, PackedStringArray(["residents"]))
	_check(not k.autonomy._resident_owns_tool_kind(cid3, "net"), "Research Bug #1: furn_hutch_china_cabinet NEVER falsely matches net tool_kind")
	k.session.commit_op("player", "give_real_net", func() -> Dictionary:
		return pk3.add_item("tool_flimsy_net", 1)
	, "", {}, false, PackedStringArray(["residents"]))
	_check(k.autonomy._resident_owns_tool_kind(cid3, "net"), "Research Bug #1: tool_flimsy_net matches net tool_kind")

	# Research Bug #2: Player takeover immediately releases personal_life duty claims!
	_check(k.personal_life.claim_duty_target("crop_water:test_claim_bug2", cid3), "claim duty target before takeover")
	k.autonomy.claim(cid3, "player", "", "claim_release_bug2")
	_check(k.personal_life.get_duty_target_owner("crop_water:test_claim_bug2").is_empty(), "Research Bug #2: takeover immediately releases all duty claims for resident")
	k.autonomy.release(cid3, "player", -1, 12, k.clock.get_current_day_key(), k.session.world_seed, k.tile_map, "", "claim_release_bug2")

	# Exit outdoors for hourly seat retention + real hobby fishing test!
	k.indoor_world.exit_home_for(k, cid3, true)

	# Research Bug #3: Seated outdoor resident stays seated across exact hour rollover (no hourly mass stand-up!)
	var act3_seat: ValleyResidentActor = k.get_resident_actor(cid3)
	var plaza_mid: Vector3 = k.tile_map.cell_center_world(k.tile_map.get_plaza_origin().x + 3, k.tile_map.get_plaza_origin().y + 3)
	var seat_cands: Array[Dictionary] = k.autonomy._collect_outdoor_seat_candidates(cid3, plaza_mid, k.tile_map, k.tile_nav, k.db, k.world_props, 28.0)
	_check(not seat_cands.is_empty(), "found real outdoor seat for hourly rollover retention check")
	if not seat_cands.is_empty() and act3_seat != null:
		var sc0: Dictionary = seat_cands[0]
		var seated_ok: bool = k.autonomy.seat_resident_at_outdoor_socket(cid3, act3_seat, String(sc0["pid"]), sc0["seat"] as Dictionary, k.world_props, k.tile_map)
		_check(seated_ok, "seated res3 on real outdoor bench before hour rollover")
		var p_pre := k.autonomy.plans.get(cid3, {}) as Dictionary
		p_pre["day_key"] = k.clock.get_current_day_key()
		p_pre["slot_hour"] = 10
		p_pre["seat_timer"] = 25.0
		k.autonomy.plans[cid3] = p_pre
		k.autonomy.tick(0.05, k.villagers, k.world_props, k.tile_map, 11, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, k.world_props.catalog, true)
		var p_after_hr: Dictionary = k.autonomy.plans.get(cid3, {}) as Dictionary
		_check(String(p_after_hr.get("mode", "")) == "seated" and int(p_after_hr.get("slot_hour", -1)) == 11, "Research Bug #3: seated resident stays seated across hour rollover (10->11)", p_after_hr)
		k.autonomy.stand_up_resident_if_seated(cid3, act3_seat, k.world_props, k.tile_map)
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, ["专注"], ["钓鱼"], "普通", "player")
	k.session.commit_op("player", "give_res3_rod", func() -> Dictionary:
		return pk3.add_item("tool_flimsy_rod", 1)
	, "", {}, false, PackedStringArray(["residents"]))

	# Find a real shoreline water cell + adjacent walkable land cell, place actor & spawn live shadow
	var water_c := Vector2i(-1, -1)
	var land_c := Vector2i(-1, -1)
	for z in range(16, 80):
		for x in range(16, 96):
			if k.fishing.detect_water_habitat(k.tile_map, Vector2i(x, z)).is_empty():
				continue
			for off in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
				var lc: Vector2i = Vector2i(x, z) + off
				if k.tile_map.in_bounds(lc.x, lc.y) and k.tile_nav.is_walkable(lc.x, lc.y):
					water_c = Vector2i(x, z)
					land_c = lc
					break
			if water_c.x >= 0:
				break
		if water_c.x >= 0:
			break
	_check(water_c.x >= 0 and land_c.x >= 0, "found real walkable shoreline + water cell for hobby fishing")
	var act3: ValleyResidentActor = k.get_resident_actor(cid3)
	var stand_w: Vector3 = k.tile_map.cell_center_world(land_c.x, land_c.y)
	act3.current_anchor_pos = stand_w
	act3.position = stand_w
	act3.visible = true
	var dt_f: Dictionary = k.clock.get_datetime()
	var sh_res: Dictionary = k.fishing.spawn_shadow_at(water_c, k.tile_map, k.db, k.clock.hemisphere, int(dt_f.get("month", 6)), int(dt_f.get("hour", 12)), false, k.session.world_seed)
	var sh_uid := String(sh_res.get("uid", ""))
	_check(not sh_uid.is_empty(), "spawned real fish shadow at water cell", sh_res)

	var pre_fish_slots := pk3.count_free_slots()
	var prev_eq := pk3.equipped_slot
	var cast_r: Dictionary = k.personal_life.try_hobby_fishing(k, cid3, true)
	_check(bool(cast_r.get("ok", false)) and k.fishing.is_resident_casting(cid3), "non-hero 钓鱼 resident casts real bobber via cast_rod_for", cast_r)
	_check(not k.fishing.is_resident_casting("clover"), "non-hero fishing does not disturb Clover cast state")

	# Simulate bite -> tick reels in real fish into res3's pockets & restores equipped slot!
	var cs3: Dictionary = k.fishing.get_cast_state(cid3)
	cs3["cast_state"] = "biting"
	cs3["hooked_uid"] = sh_uid
	k.personal_life._tick_resident_fishing(k, 0.1)
	_check(not k.fishing.is_resident_casting(cid3), "non-hero fishing ends cleanly after reel-in")
	_check(pk3.count_free_slots() == pre_fish_slots - 1, "real caught fish lands in non-hero pockets", [pre_fish_slots, pk3.count_free_slots()])
	_check(pk3.equipped_slot == prev_eq, "borrowed fishing rod restores previous equipped slot", [prev_eq, pk3.equipped_slot])
	_check(String(act3.equipped_prop_id) != "fishing_rod", "Opus P1-1: fishing_rod handheld prop cleanly unequipped after reel-in", act3.equipped_prop_id)
	_check(String(act3.active_bubble_info.get("text", "")).is_empty(), "offline fishing catch bubble has ZERO prose text")

	# Opus P1-2: Failed reel-in MUST STILL restore borrowed rod slot outside the rolled-back reel transaction!
	var sh_res_fail: Dictionary = k.fishing.spawn_shadow_at(water_c, k.tile_map, k.db, k.clock.hemisphere, int(dt_f.get("month", 6)), int(dt_f.get("hour", 12)), false, k.session.world_seed + 9)
	k.personal_life._fish_hobby_cd.erase(cid3)
	var cast_fail_r: Dictionary = k.personal_life.try_hobby_fishing(k, cid3, true)
	_check(bool(cast_fail_r.get("ok", false)), "cast started for failed-reel slot restoration check", [sh_res_fail, cast_fail_r])
	var cs_fail: Dictionary = k.fishing.get_cast_state(cid3)
	cs_fail["cast_state"] = "biting"
	cs_fail["hooked_uid"] = "nonexistent_shadow_uid_for_rollback"
	k.personal_life._tick_resident_fishing(k, 0.1)
	_check(not k.fishing.is_resident_casting(cid3), "failed reel ends casting state")
	_check(pk3.equipped_slot == prev_eq, "Opus P1-2: failed reel STILL restores borrowed rod equipped slot", [prev_eq, pk3.equipped_slot])
	_check(String(act3.equipped_prop_id) != "fishing_rod", "Opus P1-1: fishing_rod unequipped after failed reel", act3.equipped_prop_id)

	# Preemption check: starting another cast then player takeover immediately cancels autonomous fishing & unequips rod!
	var sh_res2: Dictionary = k.fishing.spawn_shadow_at(water_c, k.tile_map, k.db, k.clock.hemisphere, int(dt_f.get("month", 6)), int(dt_f.get("hour", 12)), false, k.session.world_seed + 1)
	var sh_uid2 := String(sh_res2.get("uid", ""))
	k.personal_life._fish_hobby_cd.erase(cid3)
	var cast_r2: Dictionary = k.personal_life.try_hobby_fishing(k, cid3, true)
	_check(bool(cast_r2.get("ok", false)) and k.fishing.is_resident_casting(cid3), "second hobby cast started for preemption test", [sh_uid2, cast_r2])
	k.autonomy.claim(cid3, "player", "", "preempt_fish")
	_check(not k.fishing.is_resident_casting(cid3), "player takeover immediately cancels autonomous hobby fishing")
	_check(String(act3.equipped_prop_id) != "fishing_rod", "Opus P1-1: preemption cancel unequips fishing_rod cleanly", act3.equipped_prop_id)
	k.autonomy.release(cid3, "player", -1, 12, k.clock.get_current_day_key(), k.session.world_seed, k.tile_map, "", "preempt_fish")

	# Verify Tomodachi Life 7-group purge on personal_life (no fourth-wall trigger)
	_check(not k.personal_life.has_method("trigger_resident_fourth_wall"), "Tomodachi purge: trigger_resident_fourth_wall removed from IslePersonalLife")
	await _close_kernel()


# =============================================================================
# 4. Seated Dining Meal Arc & Autonomous Player Venue / Outdoor Stall Commerce
# =============================================================================
func _check_4_seated_dining_and_player_stall_commerce() -> void:
	var slot_dir := base_dir.path_join("dining_commerce_flow")
	var ctx := await _setup_world("offline_dining", slot_dir)
	var cid3 := String(ctx["cid3"])
	var cid4 := String(ctx["cid4"])
	var hid_diner := String(ctx["hid_diner"])
	var st3: IsleResidentState = k.residents.get_resident(cid3)
	var st4: IsleResidentState = k.residents.get_resident(cid4)
	var h_diner: IsleHome = k.homes.get_home(hid_diner)

	# Furnish vacant dining venue with chair + table + listed edible dish_fruit_tart owned by clover (120 G)
	var dish_uid := ""
	var setup_diner: Dictionary = k.session.commit_op("player", "furnish_diner", func() -> Dictionary:
		var pkc: IslePockets = k.pockets
		pkc.add_item("furn_wooden_chair", 1)
		var ch_i := -1
		for i in range(pkc.capacity):
			if String(pkc.get_slot(i).get("id", "")) == "furn_wooden_chair":
				ch_i = i
				break
		h_diner.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": ch_i, "x2": -2, "z2": 0, "rot": 0}, pkc, k.db, Vector2i(99999, 99999), null, null)
		pkc.add_item("furn_wooden_table", 1)
		var tb_i := -1
		for i in range(pkc.capacity):
			if String(pkc.get_slot(i).get("id", "")) == "furn_wooden_table":
				tb_i = i
				break
		h_diner.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": tb_i, "x2": 2, "z2": 0, "rot": 0}, pkc, k.db, Vector2i(99999, 99999), null, null)
		pkc.add_item("dish_fruit_tart", 1)
		var fd_i := -1
		for i in range(pkc.capacity):
			if String(pkc.get_slot(i).get("id", "")) == "dish_fruit_tart":
				fd_i = i
				break
		var fp_r: Dictionary = h_diner.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": fd_i, "x2": 2, "z2": 0, "rot": 0}, pkc, k.db, Vector2i(99999, 99999), null, null)
		return fp_r
	)
	dish_uid = String((setup_diner.get("placed", {}) as Dictionary).get("uid", ""))
	_check(bool(setup_diner.get("ok", false)) and not dish_uid.is_empty(), "furnished diner with chair + food", setup_diner)
	k.indoor_world.invalidate_room_walk(hid_diner, "main")

	var list_in_r: Dictionary = IslePlayerCommerceScript.list_indoor_item(k.session, k.homes, k.tile_map, k.db, hid_diner, "main", dish_uid, 120, "clover", false, "consumable", {"residents_store": k.residents})
	_check(bool(list_in_r.get("ok", false)), "listed diner food for 120 G by clover", list_in_r)

	# Give res3 贪吃 trait, 5000 G wallet, fullness = 40.0 -> try_seated_meal buys, sits, eats & conserves Bells!
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, ["贪吃"], ["美食"], "普通", "player")
	k.session.commit_op("player", "fund_res3", func() -> Dictionary:
		k.get_resident_wallet(cid3).credit_bells(5000, true)
		return {"ok": true}
	, "", {}, false, PackedStringArray(["residents"]))
	var bd3: Variant = k.get_resident_body(cid3)
	bd3.fullness = 40.0
	var clover_b0: int = int(k.wallet.pocket_bells) + int(k.wallet.abd_bells)
	var res3_b0: int = int(k.get_resident_wallet(cid3).pocket_bells) + int(k.get_resident_wallet(cid3).abd_bells)

	var meal_r: Dictionary = k.personal_life.try_seated_meal(k, cid3, true)
	var clover_b1: int = int(k.wallet.pocket_bells) + int(k.wallet.abd_bells)
	var res3_b1: int = int(k.get_resident_wallet(cid3).pocket_bells) + int(k.get_resident_wallet(cid3).abd_bells)
	_check(bool(meal_r.get("ok", false)) and bool(meal_r.get("seated", false)) and bool(meal_r.get("bought_at_venue", false)), "hungry 贪吃 resident dines seated at player venue and buys meal", meal_r)
	_check(k.indoor_world.is_in_home(cid3, hid_diner) and not ((k.indoor_world._presence.get(cid3, {}) as Dictionary).get("seat", {}) as Dictionary).is_empty(), "resident physically seated inside player diner")
	_check(bd3.fullness > 60.0, "seated meal restores fullness", bd3.fullness)
	_check(clover_b1 == clover_b0 + 120 and res3_b1 == res3_b0 - 120, "diner purchase conserves Bells 1:1", [clover_b0, clover_b1, res3_b0, res3_b1])
	_check(st3.last_auto_shop_day == k.clock.get_current_day_key(), "diner purchase stamps persisted last_auto_shop_day")

	# Outdoor stall self-buy guard + 2400 G buffer guard + valid purchase + daily limit!
	var stall_cell := _find_build_site_near(k.tile_map.get_plaza_origin() + Vector2i(0, 6), 2, 2)
	var own_pid := "test_out_own_chair"
	var clover_pid := "test_out_clover_chair"
	k.session.commit_op("player", "place_outdoor_goods", func() -> Dictionary:
		var ok1: bool = k.tile_map.add_placement({
			"id": own_pid, "kind": "furniture", "item_id": "furn_wooden_chair", "def_id": "furn_wooden_chair",
			"cx": stall_cell.x, "cz": stall_cell.y, "w": 1, "h": 1, "rot": 0, "blocking": true, "variant": "", "meta": {},
		})
		var ok2: bool = k.tile_map.add_placement({
			"id": clover_pid, "kind": "furniture", "item_id": "furn_wooden_chair", "def_id": "furn_wooden_chair",
			"cx": stall_cell.x + 1, "cz": stall_cell.y, "w": 1, "h": 1, "rot": 0, "blocking": true, "variant": "", "meta": {},
		})
		return {"ok": ok1 and ok2}
	, "", {}, false, PackedStringArray(["tile_map"]))
	IslePlayerCommerceScript.list_outdoor_item(k.session, k.tile_map, k.db, own_pid, 200, cid4, false, "consumable", {"residents_store": k.residents})
	IslePlayerCommerceScript.list_outdoor_item(k.session, k.tile_map, k.db, clover_pid, 300, "clover", false, "consumable", {"residents_store": k.residents})

	# Opus P1-3: Hungry resident with 0 G and NO food in pockets/fridge skips dining venue cleanly (no empty-chair looping)!
	var bd4_empty: Variant = k.get_resident_body(cid4)
	bd4_empty.fullness = 20.0
	var empty_dine_r: Dictionary = k.personal_life.try_seated_meal(k, cid4, true)
	_check(not bool(empty_dine_r.get("ok", false)) and String(empty_dine_r.get("reason", "")) == "no_dining_destination", "Opus P1-3: broke hungry resident with no food skips dining venue instead of looping empty seats", empty_dine_r)
	bd4_empty.fullness = 80.0

	# Fund res4 with 450 G (< 300 * 2 relative half-wallet reserve): must NOT buy own item AND must NOT buy clover item below reserve!
	k.session.commit_op("player", "fund_res4_low", func() -> Dictionary:
		k.get_resident_wallet(cid4).credit_bells(450, true)
		return {"ok": true}
	, "", {}, false, PackedStringArray(["residents"]))
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st4, ["爱美"], ["购物"], "普通", "player")
	var low_buf_r: Dictionary = k.personal_life.try_browse_player_stall(k, cid4, true)
	_check(not bool(low_buf_r.get("ok", false)), "outdoor stall browsing rejects self-buy and enforces relative half-wallet reserve", low_buf_r)

	# Raise res4 to 700 G (>= 300 * 2, realistic early/mid-game budget!) -> buys clover's 300 G item (NOT own 200 G item!), second attempt blocked same day!
	k.session.commit_op("player", "fund_res4_ok", func() -> Dictionary:
		k.get_resident_wallet(cid4).credit_bells(250, true)
		return {"ok": true}
	, "", {}, false, PackedStringArray(["residents"]))
	# Astra P1-11: hosting_home pauses tourists, duties & stall browsing!
	k.session.hosting_home = true
	var host_blk_r: Dictionary = k.personal_life.try_browse_player_stall(k, cid4, true)
	_check(not bool(host_blk_r.get("ok", false)) and String(host_blk_r.get("reason", "")) == "world_unavailable", "Astra P1-11: hosting_home blocks autonomous stall browsing", host_blk_r)
	_check(not k.island_tourists.is_island_ready_for_tourists(k), "Astra P1-11: hosting_home pauses island tourists")
	k.session.hosting_home = false
	var cb_out0: int = int(k.wallet.pocket_bells) + int(k.wallet.abd_bells)
	var r4_out0: int = int(k.get_resident_wallet(cid4).pocket_bells) + int(k.get_resident_wallet(cid4).abd_bells)
	var ok_buy_r: Dictionary = k.personal_life.try_browse_player_stall(k, cid4, true)
	var cb_out1: int = int(k.wallet.pocket_bells) + int(k.wallet.abd_bells)
	var r4_out1: int = int(k.get_resident_wallet(cid4).pocket_bells) + int(k.get_resident_wallet(cid4).abd_bells)
	_check(bool(ok_buy_r.get("ok", false)) and String(ok_buy_r.get("payee_cid", "")) == "clover", "resident buys other resident's outdoor stall item", ok_buy_r)
	_check(cb_out1 == cb_out0 + 300 and r4_out1 == r4_out0 - 300, "outdoor stall purchase conserves Bells 1:1")
	_check(k.tile_map.placements.has(own_pid), "resident NEVER buys their own outdoor stall listing")
	var repeat_r: Dictionary = k.personal_life.try_browse_player_stall(k, cid4, false)
	_check(not bool(repeat_r.get("ok", false)) and String(repeat_r.get("reason", "")) == "daily_limit_reached", "same-day second autonomous player-stall purchase blocked", repeat_r)
	await _close_kernel()


# =============================================================================
# 5. Phase 1D Learned Habits (Source Guard, Fail-Closed, 4-Viewport UI Audit)
# =============================================================================
func _check_5_learned_habits_source_guard_persistence_and_4vp_ui() -> void:
	# 5a. Pure model & strict source guard (autonomy NEVER writes habits!)
	var st_u := IsleResidentStateScript.new()
	st_u.setup(null, "clover", "hero", "home_clover")
	var aut_rej := st_u.record_learned_habit("morning", "fish", "autonomy")
	_check(not bool(aut_rej.get("ok", false)) and String(aut_rej.get("reason", "")) == "autonomy_cannot_learn_habit", "autonomy source hard-rejected from writing habits", aut_rej)
	_check(st_u.learned_habits.is_empty() and st_u.habit_counts.is_empty(), "rejected autonomy call leaves state untouched")
	_check(not st_u.export_state().has("learned_habits") and not st_u.export_state().has("habit_counts"), "empty learned_habits/habit_counts omitted on export")

	# Player & Agent observations promote at count==3, cap at MAX_LEARNED_HABITS==3
	for _i in range(3):
		st_u.record_learned_habit("morning", "fish", "player")
	for _i in range(3):
		st_u.record_learned_habit("afternoon", "cook", "agent")
	for _i in range(3):
		st_u.record_learned_habit("evening", "read", "player")
	_check(st_u.learned_habits.size() == 3 and st_u.learned_habits.has("morning|fish") and st_u.learned_habits.has("afternoon|cook") and st_u.learned_habits.has("evening|read"), "3 player/agent habits promote cleanly", st_u.learned_habits)

	# 4th habit reaching count=4 replaces one while keeping size == 3
	for _i in range(4):
		st_u.record_learned_habit("evening", "campfire", "player")
	_check(st_u.learned_habits.size() == 3 and st_u.learned_habits.has("evening|campfire"), "4th higher-count habit promotes while enforcing cap==3", st_u.learned_habits)

	# Roundtrip + Fail-Closed tamper checks
	var exp_h := st_u.export_state()
	var st_rt := IsleResidentStateScript.new()
	st_rt.import_state(exp_h)
	_check(st_rt.validate_state().is_empty() and st_rt.learned_habits == st_u.learned_habits, "learned_habits roundtrip clean")

	var bad_habit_patches: Array[Dictionary] = [
		{"name": "bad_key", "patch": {"learned_habits": ["midnight|fly"]}},
		{"name": "too_many", "patch": {"learned_habits": ["morning|fish", "afternoon|cook", "evening|read", "evening|campfire"]}},
		{"name": "dup_habit", "patch": {"learned_habits": ["morning|fish", "morning|fish"]}},
		{"name": "float_count", "patch": {"habit_counts": {"morning|fish": 2.5}}},
		{"name": "zero_count", "patch": {"habit_counts": {"morning|fish": 0}}},
		{"name": "bad_count_key", "patch": {"habit_counts": {"noon|nap": 3}}},
	]
	for bp in bad_habit_patches:
		var bd := exp_h.duplicate(true)
		var patch := bp["patch"] as Dictionary
		for pk in patch.keys():
			bd[pk] = patch[pk]
		var st_bad := IsleResidentStateScript.new()
		st_bad.import_state(bd)
		_check(not st_bad.validate_state().is_empty(), "fail-closed rejects corrupt habit: %s" % String(bp["name"]), st_bad.validate_state())

	# 5b. Live kernel + 4-viewport UI audit & clear flows in VillagerModal + ProfileEditor
	var slot_dir := base_dir.path_join("habits_ui")
	var ctx := await _setup_world("offline_habits_ui", slot_dir)
	var cid3 := String(ctx["cid3"])
	var st3: IsleResidentState = k.residents.get_resident(cid3)

	# Kernel guard rejects autonomy habit recording
	var k_aut: Dictionary = k.record_resident_learned_habit(cid3, "fish", "autonomy")
	_check(not bool(k_aut.get("ok", false)), "kernel record_resident_learned_habit rejects autonomy")

	# Populate 3 habits via transactional player/agent recording
	k.session.commit_op("player", "seed_habits_ui", func() -> Dictionary:
		for _i in range(3):
			st3.record_learned_habit("morning", "fish", "player")
			st3.record_learned_habit("afternoon", "garden", "agent")
			st3.record_learned_habit("evening", "stroll_shore", "player")
		return {"ok": true}
	, "", {}, false, PackedStringArray(["residents"]))
	_check(st3.learned_habits.size() == 3, "seeded 3 learned habits for 4-viewport UI audit", st3.learned_habits)

	var vm = k.ui_root.villager_modal
	vm.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	var vps: Array[Vector2] = [Vector2(440, 276), Vector2(540, 360), Vector2(640, 360), Vector2(1320, 828)]

	for vp in vps:
		vm.open_modal(cid3)
		vm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		vm.position = Vector2.ZERO
		vm.size = vp
		vm.open_traits_editor(cid3)
		for tab_name in ["traits", "hobbies", "duties", "habits"]:
			vm._traits_editor.active_tab = tab_name
			vm._layout_dirty = true
			vm._compute_layout()
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "vm_4tab_%s_%dx%d" % [tab_name, int(vp.x), int(vp.y)]
			M.truncation_audit_enabled = true
			vm.queue_redraw()
			await process_frame
			await process_frame
			M.truncation_audit_enabled = false
			var hits: Array = M.truncation_audit_hits.duplicate(true)
			M.truncation_audit_hits.clear()
			var all_r: Array[Rect2] = [vm._traits_back_rect, vm._traits_save_rect]
			var hmap: Dictionary = vm._traits_editor.get_hit_rects()
			for hk in hmap.keys():
				all_r.append(hmap[hk] as Rect2)
			var geom := _audit_rects_no_overlap(vm._lcd_rect, all_r)
			_check(hits.is_empty() and bool(geom["inside"]) and not bool(geom["overlap"]) and float(geom["min_h"]) >= 20.0, "VillagerModal 4-tab (%s) crisp at %dx%d" % [tab_name, int(vp.x), int(vp.y)], {"hits": hits, "geom": geom})
		vm.close_modal(true)

		var pe = k.ui_root.profile_editor
		pe.open(k.get_resident_display_name(cid3), k.villagers.document(cid3).text, func(_md: String) -> bool: return true, cid3, k)
		pe.set_anchors_preset(Control.PRESET_TOP_LEFT)
		pe.position = Vector2.ZERO
		pe.size = vp
		pe.set_active_tab("traits")
		for tab_name in ["traits", "hobbies", "duties", "habits"]:
			pe._traits_editor.active_tab = tab_name
			pe._layout()
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "pe_4tab_%s_%dx%d" % [tab_name, int(vp.x), int(vp.y)]
			M.truncation_audit_enabled = true
			pe.queue_redraw()
			await process_frame
			await process_frame
			M.truncation_audit_enabled = false
			var phits: Array = M.truncation_audit_hits.duplicate(true)
			M.truncation_audit_hits.clear()
			var prects: Array[Rect2] = [pe._tab_text_rect, pe._tab_traits_rect, Rect2(pe.apply.position, pe.apply.size), Rect2(pe.close_btn.position, pe.close_btn.size)]
			var pmap: Dictionary = pe._traits_editor.get_hit_rects()
			for pk in pmap.keys():
				prects.append(pmap[pk] as Rect2)
			var pgeom := _audit_rects_no_overlap(pe.card, prects)
			_check(phits.is_empty() and bool(pgeom["inside"]) and not bool(pgeom["overlap"]) and float(pgeom["min_h"]) >= 20.0, "ProfileEditor 4-tab (%s) crisp at %dx%d" % [tab_name, int(vp.x), int(vp.y)], {"hits": phits, "geom": pgeom})
		pe.close_immediate()

	# Interactive click test: remove 1 habit via X, save, then clear all habits via 清除习惯, save & reload!
	vm.open_modal(cid3)
	vm.size = Vector2(660, 414)
	vm.open_traits_editor(cid3)
	vm._traits_editor.active_tab = "habits"
	vm._layout_dirty = true
	vm._compute_layout()
	vm.queue_redraw()
	await process_frame
	var rm0_r := vm._traits_editor.get_hit_rects().get("tr_habit_rm_0", Rect2()) as Rect2
	_check(rm0_r.has_area(), "single-habit remove button visible on habits tab")
	vm._gui_input(_click(rm0_r.get_center()))
	vm._gui_input(_click(vm._traits_save_rect.get_center()))
	_check(st3.learned_habits.size() == 2, "clicking single-habit remove + Save persists 2 remaining habits", st3.learned_habits)

	vm.open_traits_editor(cid3)
	vm._traits_editor.active_tab = "habits"
	vm._layout_dirty = true
	vm._compute_layout()
	vm.queue_redraw()
	await process_frame
	var clh_r := vm._traits_editor.get_hit_rects().get("tr_clear_habits", Rect2()) as Rect2
	_check(clh_r.has_area(), "clear-all habits button visible on habits tab")
	vm._gui_input(_click(clh_r.get_center()))
	vm._gui_input(_click(vm._traits_save_rect.get_center()))
	_check(st3.learned_habits.is_empty() and st3.habit_counts.is_empty(), "clicking 清除习惯 + Save clears all habits & counters", [st3.learned_habits, st3.habit_counts])
	_check(not st3.export_state().has("learned_habits") and not st3.export_state().has("habit_counts"), "cleared habits omitted cleanly on export")
	vm.close_modal(true)
	await _close_kernel()


# =============================================================================
# 6. Approved 5-Item AI Upgrades (Clover Overnight Sleep, ACNH Pacing, 3B Cap,
#    Subtle Camera Glance, Unified Reservations / LifePicker / ActivitySlot)
# =============================================================================
func _check_6_five_approved_ai_upgrades() -> void:
	var slot_dir := base_dir.path_join("approved_ai_5")
	var ctx := await _setup_world("offline_ai_5", slot_dir)
	var cid3 := String(ctx["cid3"])
	var hid3 := String(ctx["hid3"])

	# --- Item 1: Clover autonomous overnight sleep retention + anytime player/Agent wake ---
	var dt0: Dictionary = k.clock.get_datetime()
	var to_23 := posmod(23 - int(dt0.get("hour", 10)), 24)
	k.clock.sim_now_utc_override += to_23 * 3600
	k.autonomy.release("clover", "player", -1, 23, k.clock.get_current_day_key(), k.session.world_seed, k.tile_map, "", "")
	_check(k.enter_player_home("main", "home_clover").ok, "Item 1: Clover enters home_clover at 23:00")
	k.villagers.life.energy = 60.0
	var sleep_r: Dictionary = k.hero_life.request_rest(k, "sleep", true)
	_check(bool(sleep_r.get("ok", false)) and k.villagers.life.mode == "sleep" and k.villagers.life.home_rest, "Item 1: Clover starts autonomous home sleep at 23:00", sleep_r)
	# Advance 10 full minutes (600s) while still 23:10 night -> energy hits 100 but Clover stays asleep!
	k.clock.sim_now_utc_override += 600
	k.villagers.life.advance(k, 600.0, false, "clover")
	_check(k.villagers.life.mode == "sleep" and is_equal_approx(k.villagers.life.energy, 100.0), "Item 1: Clover stays asleep overnight even after energy reaches 100", [k.villagers.life.mode, k.villagers.life.energy])
	# Taking control / holding lease without waking NEVER startles a sleeping resident awake 2s later!
	k.autonomy.claim("clover", "player", "", "night_hold_chk")
	k.villagers.life.advance(k, 5.0, false, "clover")
	_check(k.villagers.life.mode == "sleep", "Item 1: taking control without explicit wake keeps Clover asleep overnight")
	k.autonomy.release("clover", "player", -1, 23, k.clock.get_current_day_key(), k.session.world_seed, k.tile_map, "", "night_hold_chk")
	# Player / Agent can wake Clover at ANY time (e.g. 23:10)!
	var wake_early: Dictionary = k.hero_life.request_rest(k, "awake")
	_check(bool(wake_early.get("ok", false)) and k.villagers.life.mode == "awake", "Item 1: player/Agent can wake Clover anytime at night", wake_early)
	# Re-enter autonomous night sleep and advance to 07:00 morning -> auto-wakes cleanly!
	k.villagers.life.energy = 50.0
	_check(bool(k.hero_life.request_rest(k, "sleep", true).get("ok", false)), "Item 1: Clover re-enters autonomous night sleep")
	var dt_n2: Dictionary = k.clock.get_datetime()
	var to_07 := posmod(7 - int(dt_n2.get("hour", 23)), 24)
	k.clock.sim_now_utc_override += to_07 * 3600
	k.villagers.life.advance(k, 120.0, false, "clover")
	_check(k.villagers.life.mode == "awake" and is_equal_approx(k.villagers.life.energy, 100.0), "Item 1: Clover automatically wakes up at 07:00 morning", [k.villagers.life.mode, k.villagers.life.energy])
	if k.is_interior_active():
		k.exit_interior()

	# Non-hero sleeping while Clover is awake MUST still recover on morning resume()!
	var bd3_res: Variant = k.get_resident_body(cid3)
	bd3_res.mode = "sleep"
	bd3_res.home_rest = true
	bd3_res.energy = 40.0
	bd3_res.sleep_at = int(k.clock.get_effective_utc_sec()) - 3600
	k.hero_life.resume(k)
	_check(bd3_res.mode == "awake" and is_equal_approx(bd3_res.energy, 100.0), "Item 1 (P1-6): non-hero sleeping while Clover awake recovers on morning resume()", [bd3_res.mode, bd3_res.energy])

	# --- Item 2: ACNH slow indoor & outdoor pacing ---
	var st3_i2: IsleResidentState = k.residents.get_resident(cid3)
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3_i2, [], ["阅读"], "普通", "player")
	var h3: IsleHome = k.homes.get_home(hid3)
	h3.rooms["main"]["items"].append({"uid": "ai5_shelf", "id": "furn_bookshelf", "x2": 2, "z2": 2, "rot": 0})
	k.indoor_world.enter_home_for(k, cid3, hid3, "main", "front", true)
	var v_res: Dictionary = k.personal_life.try_indoor_vignette(k, cid3, true)
	var vs: Dictionary = k.personal_life._indoor_vignette_state.get(cid3, {}) as Dictionary
	var v_cd := float(vs.get("cd", 0.0))
	var v_beat := float(vs.get("beat_cd", 0.0))
	_check(bool(v_res.get("ok", false)) and String(v_res.get("kind", "")) == "bookshelf" and v_cd >= 45.0 and v_cd <= 120.0, "Item 2: indoor main hobby vignette duration is 45..120s", [v_res.get("kind", ""), v_cd])
	_check(v_beat >= 10.0 and v_beat <= 16.0, "Item 2: indoor vignette beat interval is 10..16s", v_beat)
	k.indoor_world.exit_home_for(k, cid3, false)

	# Outdoor wish timer rolls into [70, 140]
	var act3: ValleyResidentActor = k.get_resident_actor(cid3)
	k.autonomy.tick(0.05, k.villagers, k.world_props, k.tile_map, 10, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, k.world_props.catalog, true)
	var p3: Dictionary = k.autonomy.plans.get(cid3, {}) as Dictionary
	p3["mode"] = "idle"
	p3["wish_timer"] = 0.01
	k.autonomy.plans[cid3] = p3
	k.autonomy.tick(0.05, k.villagers, k.world_props, k.tile_map, 10, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, k.world_props.catalog, true)
	var next_wish := float((k.autonomy.plans.get(cid3, {}) as Dictionary).get("wish_timer", 0.0))
	_check(next_wish >= 70.0 and next_wish <= 140.0, "Item 2: outdoor daydream wish_timer uses calm 70..140s cadence", next_wish)

	# --- Item 3B: Softer optional outing cadence + hourly soft cap <= 6 ---
	var st3: IsleResidentState = k.residents.get_resident(cid3)
	_check(k.personal_life.OUTING_QUIET_MIN_SEC >= 180.0 and k.personal_life.MAX_OPTIONAL_OUTINGS_PER_HOUR == 6, "Item 3B: relaxed outing quiet gap and hourly soft cap == 6")
	k.personal_life._outing_hour_stamps.erase(cid3)
	k.personal_life._next_outing_s.erase(cid3)
	for oi in range(6):
		k.personal_life._sim_clock_s += 550.0
		k.personal_life._mark_outing_quiet(k, cid3, st3, "venue")
	# Advance past single quiet gap (550s) but still within 3600s rolling hour of 1st outing (5*550 + 550 = 3300 < 3600)
	k.personal_life._sim_clock_s += 550.0
	_check(not k.personal_life._can_take_optional_outing(cid3), "Item 3B: 7th optional outing within rolling 1h blocked by soft cap")
	k.personal_life._sim_clock_s += 3605.0
	_check(k.personal_life._can_take_optional_outing(cid3), "Item 3B: optional outing re-opens cleanly after rolling 1h window passes")

	# --- Item 4: Shared restrained minute-cooldown camera glance (look_at_curiosity ONLY) ---
	act3.clear_curiosity_gaze()
	act3.clear_pixel_bubble()
	k.personal_life._cam_glance_cd.erase(cid3)
	k.personal_life._cam_glance_global_cd = 0.0
	# Back-turned resident must NOT burn cooldown!
	act3.face_towards_world_pos(act3.current_anchor_pos + Vector3(0.0, 0.0, -5.0), 100.0)
	act3._world_facing_xz = Vector2(0.0, -1.0)
	act3._has_world_facing = true
	var g_back: Dictionary = k.personal_life.try_subtle_camera_glance_for(k, cid3, false)
	_check(not bool(g_back.get("ok", false)) and String(g_back.get("reason", "")) == "facing_away" and not k.personal_life._cam_glance_cd.has(cid3), "Item 4 (P1-5): back-turned resident rejected without burning cooldown", g_back)
	# Facing camera -> genuinely glances UPWARD (gaze_target.y > standing head_y 1.55)
	act3._world_facing_xz = Vector2(0.0, 1.0)
	act3._has_world_facing = true
	var g1: Dictionary = k.personal_life.try_subtle_camera_glance_for(k, cid3, false)
	var gt1: Vector3 = g1.get("gaze_target", Vector3.ZERO) as Vector3
	_check(bool(g1.get("ok", false)) and act3.has_curiosity_gaze() and gt1.y > act3.current_anchor_pos.y + 1.85, "Item 4 (P0-2): subtle close-camera glance aims UPWARD toward camera", [g1, act3.current_anchor_pos.y])
	_check(not act3.is_tool_action_active() and act3.active_bubble_info.is_empty(), "Item 4: subtle camera glance adds zero flashy actions or bubbles")
	var g2: Dictionary = k.personal_life.try_subtle_camera_glance_for(k, cid3, false)
	_check(not bool(g2.get("ok", false)) and String(g2.get("reason", "")) == "cooldown", "Item 4: subtle camera glance enforces minute-scale cooldown", g2)
	_check(float(k.personal_life._cam_glance_cd.get(cid3, 0.0)) >= 110.0, "Item 4: per-resident camera glance cooldown >= 110s")

	# --- Item 5: Unified IsleReservations + IsleLifePicker + IsleActivitySlot ---
	_check(k.reservations != null and k.autonomy._reservations == k.reservations and k.indoor_world._reservations == k.reservations and k.personal_life._reservations == k.reservations, "Item 5: autonomy, indoor_world & personal_life share one IsleReservations hub")
	# Tourist public visitor API writes to shared IsleReservations without touching private dicts, and evict_seat clears visitors too!
	_check(k.autonomy.claim_outdoor_seat_for_visitor("bench_test:0", "tourist_1"), "Item 5: visitor outdoor seat claim succeeds via public API")
	_check(k.reservations.get_owner(IsleReservationsScript.PREFIX_OUTDOOR_SEAT + "bench_test:0") == "tourist_1", "Item 5: visitor outdoor seat synced to IsleReservations")
	_check(not k.autonomy.claim_outdoor_seat_for_visitor("bench_test:0", "tourist_2"), "Item 5: double-claiming visitor outdoor seat rejected")
	_check(k.autonomy.evict_seat("bench_test"), "Item 5 (P0-3): evict_seat evicts seated tourist cleanly")
	_check(k.reservations.get_owner(IsleReservationsScript.PREFIX_OUTDOOR_SEAT + "bench_test:0") == "" and not k.autonomy._occupied_seats.has("bench_test:0"), "Item 5 (P0-3): evicted tourist seat cleared from BOTH _occupied_seats & IsleReservations")

	var in_cl: Dictionary = k.indoor_world.claim_seat_for_visitor(k, hid3, "main", "ai5_shelf", 0, "tourist_9")
	_check(bool(in_cl.get("ok", false)) and k.reservations.get_owner(IsleReservationsScript.PREFIX_INDOOR_SEAT + String(in_cl.get("occ_key", ""))) == "tourist_9", "Item 5: visitor indoor 4-tuple seat synced to IsleReservations", in_cl)
	k.indoor_world.release_seat_for_visitor(k, hid3, "main", "ai5_shelf", 0, "tourist_9")
	_check(k.reservations.get_owner(IsleReservationsScript.PREFIX_INDOOR_SEAT + String(in_cl.get("occ_key", ""))) == "", "Item 5: visitor indoor 4-tuple seat cleanly released")

	# LifePicker fatigue & ambient bubble rate-limiting
	var lp := IsleLifePickerScript.new()
	_check(is_equal_approx(lp.fatigue_multiplier(cid3, "easel"), 1.0), "Item 5: fresh fatigue multiplier == 1.0")
	lp.record_activity(cid3, "easel", 0.55)
	_check(lp.fatigue_multiplier(cid3, "easel") <= 0.2, "Item 5: high fatigue (>=0.5) throttles category weight", lp.fatigue_multiplier(cid3, "easel"))
	lp.decay(2000.0, 0.00025)
	_check(is_equal_approx(lp.fatigue_multiplier(cid3, "easel"), 1.0), "Item 5: fatigue decays back below 0.3 to 1.0", lp.fatigue_multiplier(cid3, "easel"))
	_check(lp.allow_ambient_bubble(cid3, "wish", 100.0, 60.0), "Item 5: first ambient bubble allowed")
	_check(not lp.allow_ambient_bubble(cid3, "wish", 130.0, 60.0), "Item 5: ambient bubble blocked inside min gap")
	_check(lp.allow_ambient_bubble(cid3, "wish", 165.0, 60.0), "Item 5: ambient bubble allowed after min gap")

	# ActivitySlot replacement cleanup & preemption single cleanup exit (using exact 4th hold_id param!)
	var tok_slot1: int = k.reservations.claim(IsleReservationsScript.PREFIX_DUTY + "slot_probe_old", cid3, 40000)
	var res_old: Array[Dictionary] = [{"key": IsleReservationsScript.PREFIX_DUTY + "slot_probe_old", "token": tok_slot1}]
	_check(k.personal_life.begin_activity_slot(k, cid3, "probe_old", k.autonomy.get_control_gen(cid3), res_old, "", "", 5.0), "Item 5: ActivitySlot begin_activity_slot succeeds")
	var tok_slot2: int = k.reservations.claim(IsleReservationsScript.PREFIX_DUTY + "slot_probe_1", cid3, 40000)
	var res_new: Array[Dictionary] = [{"key": IsleReservationsScript.PREFIX_DUTY + "slot_probe_1", "token": tok_slot2}]
	_check(k.personal_life.begin_activity_slot(k, cid3, "probe_duty", k.autonomy.get_control_gen(cid3), res_new, "", "", 5.0), "Item 5 (P1-8): overwriting ActivitySlot finishes previous slot cleanly")
	_check(k.reservations.get_owner(IsleReservationsScript.PREFIX_DUTY + "slot_probe_old") == "", "Item 5 (P1-8): previous slot reservation released on overwrite")
	var sl_obj: IsleActivitySlotScript = k.personal_life.get_activity_slot(cid3)
	_check(sl_obj.still_valid(k, 102.0, true), "Item 5: ActivitySlot valid under autonomy")
	k.autonomy.claim(cid3, "player", "", "slot_test")
	_check(not sl_obj.is_active(), "Item 5: preemption finishes ActivitySlot via single cleanup exit")
	_check(k.reservations.get_owner(IsleReservationsScript.PREFIX_DUTY + "slot_probe_1") == "", "Item 5: ActivitySlot finish releases bound reservation cleanly")
	var rel_ok: bool = bool(k.autonomy.release(cid3, "player", -1, 10, k.clock.get_current_day_key(), k.session.world_seed, k.tile_map, "", "slot_test"))
	_check(rel_ok and k.autonomy.get_owner(cid3) == "autonomy", "Item 5 (P1-10): player hold cleanly released back to autonomy")

	# --- Dot Playtest Regressions: DailyBook defaults to controlled resident + vitals & no English activity leak ---
	k.villagers.life.fullness = 75.0
	k.villagers.life.energy = 90.0
	var bd3: Variant = k.get_resident_body(cid3)
	bd3.fullness = 42.0
	bd3.energy = 58.0
	var ctl_r: Dictionary = k.take_player_control(cid3)
	_check(bool(ctl_r.get("ok", false)) and k.get_controlled_cid() == cid3, "DailyBook regression: switch control to cid3", ctl_r)
	k.ui_root.daily_book.open(k)
	_check(k.ui_root.daily_book._current_scope() == cid3, "DailyBook opens on currently controlled resident cid3 instead of hero", k.ui_root.daily_book._current_scope())
	_check(int(k.ui_root.daily_book.cached.get("fullness", -1)) == 42 and int(k.ui_root.daily_book.cached.get("energy", -1)) == 58, "DailyBook shows controlled non-hero resident's real fullness & energy", k.ui_root.daily_book.cached)
	k.ui_root.daily_book.close_immediate()
	k.take_player_control("clover")
	k.ui_root.daily_book.open(k)
	_check(k.ui_root.daily_book._current_scope() == "clover", "DailyBook opens back on hero when hero is controlled", k.ui_root.daily_book._current_scope())
	_check(int(k.ui_root.daily_book.cached.get("fullness", -1)) == 75 and int(k.ui_root.daily_book.cached.get("energy", -1)) == 90, "DailyBook shows hero's real fullness & energy", k.ui_root.daily_book.cached)
	k.ui_root.daily_book.close_immediate()

	var prev_hero_act := String(k.hero_life.activity)
	k.hero_life.activity = "micro_stroll"
	var lbl_ms: String = String(k.get_resident_activity_label("clover"))
	_check(lbl_ms == "在附近散步" and not ("micro_stroll" in lbl_ms), "Hero activity label translates micro_stroll cleanly without English leak", lbl_ms)
	k.hero_life.activity = "unknown_internal_action"
	var lbl_unk: String = String(k.get_resident_activity_label("clover"))
	_check(not ("unknown_internal_action" in lbl_unk) and not lbl_unk.is_empty(), "Hero activity label never leaks unknown raw English IDs", lbl_unk)
	k.hero_life.activity = prev_hero_act
	var mb_ctx := preload("res://scripts/isle/agents/isle_maibot_context.gd")
	_check(String(mb_ctx.ACTIVITY_ZH.get("micro_stroll", "")) == "在附近散步", "MaiBotContext ACTIVITY_ZH includes micro_stroll")
	await _close_kernel()
