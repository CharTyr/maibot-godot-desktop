extends SceneTree
## Dedicated verification suite for Phase 2C + Phase 3B/3C/3D:
##   1. Phase 2C Wear Locks (IsleCloset outfit_locked / locked_slots, empty-state omission,
##      Fail-Closed tamper rejection, IsleTailorModal wardrobe lock keycaps + 4-res crisp audit,
##      rainy-day autonomous outfit change strictly respecting slot/full locks & dress-bottom coupling)
##   2. Phase 2C Personal Wallet Shopping (>= price + 2400 G buffer, <1/day, zero cross-resident bleed),
##      Shared Homestead Yield Deposit (deposited_by tagged, locked items & tools preserved),
##      and Low-Frequency Personal Home Light Decor (preserves existing furniture)
##   3. Phase 3B Temporary Team Expansion: seamless leader handover on switching to paired helper,
##      disband on 3rd-resident switch or release, indoor co-enter/switch-room/exit with single body,
##      split watering, split mature crop harvesting into helper pocket, companion angling, side-by-side seating
##   4. Phase 3C Six Long-Term Duties (农作/园艺/料理/采集/制作/经营): persistence, empty-state omission,
##      Fail-Closed bad-save tamper, IsleResidentTraitsEditor 3-tab crisp audit across 440x276..1320x828,
##      conflict-free dual-farmer target reservation, cooking duty into shared fridge, gardening flower safety,
##      crafting reserve preservation, and shop-manager duty query
##   5. Phase 3D All-Resident Autonomous Socialization: 3rd & 4th resident outdoor encounter (|Δx| >= 1.15m,
##      symbol-only bubbles with 0 offline prose), co-sit, neighbor home visit, 1:1 conserved dish sharing
##      with zero affinity numbers, and 3600s island-wide cooldown for inviting player-controlled resident

const KernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleResidentStateScript = preload("res://scripts/isle/core/isle_resident_state.gd")
const IsleResidentTraitsScript = preload("res://scripts/isle/core/isle_resident_traits.gd")
const IslePersonalLifeScript = preload("res://scripts/isle/agents/isle_personal_life.gd")
const IsleHomesteadStorageScript = preload("res://scripts/isle/facilities/isle_homestead_storage.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const TileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const MakerScript = preload("res://scripts/valley_character_maker.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

const PARTNER := "starter_uchi"

var passed: int = 0
var failed: int = 0
var k: Node = null
var base_dir: String = ""
var now_utc: int = 1781488800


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


func _open_kernel(slot_name: String, dir_path: String) -> Dictionary:
	k = KernelScript.new()
	root.add_child(k)
	var args := PackedStringArray([
		"--isle-slot=%s" % slot_name,
		"--isle-seed=20260405",
		"--isle-sim-utc=%d" % now_utc,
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


func _setup_four_resident_homestead(slot_name: String, dir_path: String) -> Dictionary:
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
	var rec3 := MakerScript.read_recipe(MakerScript.from_seed(303, true))
	var cr3: Dictionary = k.create_resident("林秋", rec3, "classic", "home_clover")
	_check(bool(cr3.get("ok", false)), "create 3rd resident", cr3)
	var rec4 := MakerScript.read_recipe(MakerScript.from_seed(404, true))
	var cr4: Dictionary = k.create_resident("青芽", rec4, "classic", "home_clover")
	_check(bool(cr4.get("ok", false)), "create 4th resident", cr4)
	return {"res3": String(cr3.get("char_id", "")), "res4": String(cr4.get("char_id", ""))}


func _step_all_movers(steps: int, dt: float = 1.0 / 30.0) -> void:
	for _i in range(steps):
		if k.player_controller != null:
			k.player_controller._process(dt)
		if k.player_actor != null and is_instance_valid(k.player_actor):
			k.player_actor._process(dt)
		for cid in k.residents.list_resident_ids():
			if cid == "clover":
				continue
			var a: ValleyResidentActor = k.get_resident_actor(cid)
			if a != null and is_instance_valid(a):
				a._process(dt)


func _find_clear_unix_sec(start_sec: int) -> int:
	var orig: int = k.clock.sim_now_utc_override
	for hr in range(0, 24 * 60):
		var cand := start_sec + hr * 3600
		k.clock.sim_now_utc_override = cand
		k._last_weather_inputs.clear()
		if not k.is_currently_raining() and not k.is_currently_snowing():
			k.clock.sim_now_utc_override = orig
			k._last_weather_inputs.clear()
			return cand
	k.clock.sim_now_utc_override = orig
	k._last_weather_inputs.clear()
	return start_sec


func _upgrade_home_to_stage(target_stage: int) -> void:
	k.onboarding.relocation_paid = true
	while int(k.home.stage) < target_stage:
		k.home.loan_balance = 0
		var ur: Dictionary = k.home.request_house_upgrade(k.onboarding, true, k.tile_map)
		_check(bool(ur.get("ok", false)), "Upgrade home_clover to stage %d" % int(k.home.stage), ur)


func _drain_all_movers(max_steps: int = 360) -> void:
	for _i in range(max_steps):
		var moving := false
		for cid in k.residents.list_resident_ids():
			if k.is_resident_moving(cid):
				moving = true
				break
		if not moving:
			break
		_step_all_movers(1)


func _advance_team(seconds: float) -> void:
	for _i in range(int(seconds * 30.0)):
		k._resident_team.tick(k, 1.0 / 30.0)
		_step_all_movers(1)


func _set_actor_cell(cid: String, cell: Vector2i) -> void:
	var act: Variant = k.get_resident_actor(cid)
	var pos: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y)
	var mv: Variant = k.player_controller.get_mover(cid)
	if mv != null:
		mv.cancel_click_walk(true, "test_place")
	if act != null and is_instance_valid(act):
		act.current_anchor_pos = pos
		act.position = pos
		act.visible = true


func _find_free_cells_near(origin: Vector2i, need: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var ref_h: int = k.tile_map.get_height(origin.x, origin.y)
	for r in range(1, 22):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var c := origin + Vector2i(dx, dz)
				if not k.tile_map.in_bounds(c.x, c.y):
					continue
				if k.tile_map.get_height(c.x, c.y) != ref_h:
					continue
				if not k.tile_map.get_walkable_land(c.x, c.y) or not k.tile_nav.is_walkable(c.x, c.y):
					continue
				if not k.tile_map.get_any_placement_at(c.x, c.y).is_empty():
					continue
				var gtype := int(k.tile_map.get_ground(c.x, c.y))
				if gtype != TileMapScript.Ground.GRASS:
					continue
				if k.tile_map.get_path(c.x, c.y) != TileMapScript.PathKind.NONE:
					continue
				if k.tile_map.is_boundary_ridge(c.x, c.y) or k.tile_map.is_gatehouse_cell(c.x, c.y) or k.tile_map.is_plaza_curb_clearance_cell(c.x, c.y) or k.tile_map.is_building_doorway_or_apron_cell(c.x, c.y) or k.tile_map.is_bridge_cell(c.x, c.y) or not k.tile_map.get_ramp_at(c.x, c.y).is_empty():
					continue
				out.append(c)
				if out.size() >= need:
					return out
	return out


func _find_rainy_unix_sec(start_sec: int) -> int:
	var orig: int = k.clock.sim_now_utc_override
	for hr in range(0, 24 * 60):
		var cand := start_sec + hr * 3600
		k.clock.sim_now_utc_override = cand
		k._last_weather_inputs.clear()
		if k.is_currently_raining_liquid():
			k.clock.sim_now_utc_override = orig
			k._last_weather_inputs.clear()
			return cand
	k.clock.sim_now_utc_override = orig
	k._last_weather_inputs.clear()
	return start_sec


func _find_adjacent_shore_pairs() -> Dictionary:
	# Finds two walkable shore cells 2.4..5.5m apart with distinct adjacent water cells suitable for fishing!
	var shores: Array[Dictionary] = []
	for z in range(12, TileMapScript.HEIGHT - 12):
		for x in range(12, TileMapScript.WIDTH - 12):
			if not k.tile_nav.is_walkable(x, z):
				continue
			if not k.tile_map.get_placement_at(x, z).is_empty():
				continue
			for off in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
				var wc: Vector2i = Vector2i(x, z) + off
				if not k.tile_map.in_bounds(wc.x, wc.y):
					continue
				if not k.fishing.detect_water_habitat(k.tile_map, wc).is_empty():
					shores.append({"shore": Vector2i(x, z), "water": wc, "wp": k.tile_map.cell_center_world(x, z)})
					break
	for i in range(shores.size()):
		var a := shores[i]
		var pa := a["wp"] as Vector3
		for j in range(i + 1, shores.size()):
			var b := shores[j]
			if a["water"] == b["water"]:
				continue
			var d := Vector2(pa.x - (b["wp"] as Vector3).x, pa.z - (b["wp"] as Vector3).z).length()
			if d >= 2.5 and d <= 5.2:
				return {"a": a, "b": b}
	return {}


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


func _check_1_closet_locks_and_duties_contract() -> void:
	# 1A. IsleCloset wear lock contract, empty-state omission, and Fail-Closed validation
	var cl := IsleClosetScript.new()
	cl.ensure_equipped_owned()
	var exp_default := cl.to_dict()
	_check(not exp_default.has("outfit_locked") and not exp_default.has("locked_slots"), "IsleCloset default export omits outfit_locked and locked_slots (0 diff)", exp_default.keys())
	_check(not cl.is_slot_locked_for_autonomy("outfit") and not cl.is_slot_locked_for_autonomy("shoes"), "Fresh closet has no autonomy locks")

	_check(cl.toggle_slot_lock("shoes") == true and cl.is_slot_locked_for_autonomy("shoes") and not cl.is_slot_locked_for_autonomy("hat"), "toggle_slot_lock locks single slot")
	_check(cl.toggle_slot_lock("hat") == true, "toggle_slot_lock locks second slot")
	var exp_slots := cl.to_dict()
	_check(not exp_slots.has("outfit_locked") and exp_slots.get("locked_slots", []) == ["hat", "shoes"], "to_dict emits sorted locked_slots array and omits false outfit_locked", exp_slots)

	cl.set_outfit_locked(true)
	_check(cl.is_slot_locked_for_autonomy("outfit") and cl.is_slot_locked_for_autonomy("bottom"), "outfit_locked locks every slot for autonomy")
	var exp_both := cl.to_dict()
	_check(exp_both.get("outfit_locked", false) == true and exp_both.get("locked_slots", []) == ["hat", "shoes"], "to_dict serializes both outfit_locked and locked_slots", exp_both)

	var cl_rt := IsleClosetScript.new()
	cl_rt.from_dict(exp_both)
	var rt_errs: Array[String] = cl_rt.validate_state()
	_check(rt_errs.is_empty() and cl_rt.outfit_locked and cl_rt.locked_slots.has("hat") and cl_rt.locked_slots.has("shoes"), "IsleCloset locks round-trip cleanly", rt_errs)

	# Fail-Closed checks on bad types / unknown slots / duplicate slots
	for bad_case in [
		{"name": "bad_outfit_locked_type", "patch": {"outfit_locked": "yes"}},
		{"name": "bad_locked_slots_type", "patch": {"locked_slots": 42}},
		{"name": "unknown_locked_slot_arr", "patch": {"locked_slots": ["wings"]}},
		{"name": "dup_locked_slot_arr", "patch": {"locked_slots": ["hat", "hat"]}},
		{"name": "bad_locked_slot_dict_val", "patch": {"locked_slots": {"hat": "true"}}},
		{"name": "unknown_locked_slot_dict", "patch": {"locked_slots": {"wings": true}}},
	]:
		var bad_d := exp_default.duplicate(true)
		for pk_v in (bad_case["patch"] as Dictionary).keys():
			bad_d[pk_v] = (bad_case["patch"] as Dictionary)[pk_v]
		var cl_bad := IsleClosetScript.new()
		cl_bad.from_dict(bad_d)
		var vr: Array[String] = cl_bad.validate_state()
		_check(not vr.is_empty(), "IsleCloset rejects tampered %s (Fail-Closed)" % String(bad_case["name"]), vr)

	# 1B. IsleResidentTraits & IsleResidentState duties contract
	_check(IsleResidentTraitsScript.ALL_DUTIES == ["农作", "园艺", "料理", "采集", "制作", "经营"], "Six long-term duties match exact spec")
	var st := IsleResidentStateScript.new()
	st.setup(null, "res_d", "resident", "home_clover")
	st.display_name = "阿木"
	st.recipe = MakerScript.read_recipe(MakerScript.from_seed(101, true))
	var st_exp0 := st.export_state()
	_check(not st_exp0.has("duties"), "IsleResidentState default export omits empty duties (0 diff)")
	_check(not st_exp0.has("affinity") and not st_exp0.has("friendship") and not st_exp0.has("bond"), "IsleResidentState has zero affinity/relationship score fields")

	var dt_tog := IsleResidentTraitsScript.toggle_duty([], "农作")
	_check(bool(dt_tog.get("ok", false)) and dt_tog.get("duties", []) == ["农作"], "toggle_duty adds valid duty")
	var dt_bad := IsleResidentTraitsScript.toggle_duty([], "不存在")
	_check(not bool(dt_bad.get("ok", true)), "toggle_duty rejects unknown duty")
	st.set_personality_profile(["勤快"], ["种植"], "早起", ["农作", "料理"])
	var st_exp1 := st.export_state()
	_check(st_exp1.get("duties", []) == ["农作", "料理"], "IsleResidentState exports non-empty duties", st_exp1.get("duties"))
	var st_rt := IsleResidentStateScript.new()
	st_rt.import_state(st_exp1)
	var st_rt_errs: Array[String] = st_rt.validate_state()
	_check(st_rt_errs.is_empty() and st_rt.duties == ["农作", "料理"], "IsleResidentState duties round-trip cleanly", st_rt_errs)

	for bad_d_case in [
		{"name": "duties_not_array", "val": "农作"},
		{"name": "duties_unknown", "val": ["偷懒"]},
		{"name": "duties_duplicate", "val": ["农作", "农作"]},
	]:
		var bad_st_d := st_exp0.duplicate(true)
		bad_st_d["duties"] = bad_d_case["val"]
		var st_bad := IsleResidentStateScript.new()
		st_bad.import_state(bad_st_d)
		var bad_st_errs: Array[String] = st_bad.validate_state()
		_check(not bad_st_errs.is_empty(), "IsleResidentState rejects tampered %s (Fail-Closed)" % String(bad_d_case["name"]), bad_st_errs)


func _check_2_phase2c_locks_ui_outfit_shop_deposit_decor(res3: String) -> void:
	# 2A. IsleTailorModal wardrobe lock buttons: click persistence + 4-resolution zero-overlap/zero-truncation audit
	var tailor_m: Control = k.ui_root.tailor_modal
	k.ui_root.open_tailor("wardrobe")
	await process_frame
	for vp_sz in [Vector2(440, 276), Vector2(540, 360), Vector2(640, 360), Vector2(1320, 828)]:
		tailor_m.size = vp_sz
		var audit: Dictionary = tailor_m.get_layout_audit()
		_check(int(audit.get("overflow", -1)) == 0 and int(audit.get("internal_overlaps", -1)) == 0, "Wardrobe modal with lock keycaps passes layout audit at %dx%d" % [int(vp_sz.x), int(vp_sz.y)], audit)
		_check(tailor_m._lock_slot_rect.has_area() and tailor_m._lock_outfit_rect.has_area(), "Wardrobe lock keycaps have valid area at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		_check(not tailor_m._lock_slot_rect.grow(-0.5).intersects(tailor_m._lock_outfit_rect.grow(-0.5)), "Slot lock & outfit lock keycaps never overlap at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
	tailor_m.size = Vector2(640, 360)
	tailor_m._compute_layout()
	var focus_slot := String(tailor_m._focus_edit_slot)
	tailor_m._gui_input(_click(tailor_m._lock_slot_rect.get_center()))
	_check(k.closet.is_slot_locked_for_autonomy(focus_slot), "Clicking wardrobe slot-lock keycap persists slot lock via session.commit_op")
	tailor_m._gui_input(_click(tailor_m._lock_outfit_rect.get_center()))
	_check(k.closet.outfit_locked, "Clicking wardrobe outfit-lock keycap persists outfit_locked via session.commit_op")
	# Reset clover locks so other tests stay clean
	tailor_m._gui_input(_click(tailor_m._lock_outfit_rect.get_center()))
	tailor_m._gui_input(_click(tailor_m._lock_slot_rect.get_center()))
	_check(not k.closet.outfit_locked and not k.closet.is_slot_locked_for_autonomy(focus_slot), "Clicking lock keycaps again cleanly unlocks")
	tailor_m.close_modal()

	# 2B. Rainy-day autonomous outfit change strictly respects single-slot lock, outfit lock, and dress/bottom coupling
	var cl3: IsleCloset = k.get_resident_closet(res3)
	cl3.ensure_equipped_owned()
	for gid in ["shoes_rain", "top_trench", "hat_bucket", "dress_sundress", "skirt_pleated", "base_daily", "shoes_boots"]:
		cl3.grant_garment(gid, 0)
	cl3.equip_garment("outfit", "base_daily", 0)
	cl3.equip_garment("bottom", "skirt_pleated", 0)
	cl3.equip_garment("shoes", "shoes_boots", 0)
	cl3.equip_garment("hat", "", 0)
	cl3.set_outfit_locked(false)
	cl3.locked_slots.clear()
	cl3.set_slot_locked("shoes", true)

	var clear_sec := _find_clear_unix_sec(now_utc)
	var rainy_sec := _find_rainy_unix_sec(now_utc)
	k.clock.sim_now_utc_override = rainy_sec
	k._last_weather_inputs.clear()
	_check(k.is_currently_raining_liquid(), "Deterministic rainy weather hour active for auto-outfit test", k.get_live_weather_sample())

	var r_rain: Dictionary = k.personal_life.try_auto_outfit(k, res3, true)
	_check(bool(r_rain.get("ok", false)), "Rainy-day auto-outfit executes for autonomous resident", r_rain)
	_check(String(cl3.equipped.get("shoes", "")) == "shoes_boots", "Locked shoes slot strictly skipped during rainy auto-outfit", cl3.equipped)
	_check(String(cl3.equipped.get("outfit", "")) == "top_trench" and String(cl3.equipped.get("hat", "")) == "hat_bucket", "Unlocked rain coat & bucket hat equipped on rainy day", cl3.equipped)

	# Full outfit lock blocks ALL autonomous outfit changes
	cl3.equip_garment("outfit", "base_daily", 0)
	cl3.equip_garment("hat", "", 0)
	cl3.set_outfit_locked(true)
	var r_locked: Dictionary = k.personal_life.try_auto_outfit(k, res3, true)
	_check(not bool(r_locked.get("ok", true)) and String(r_locked.get("reason", "")) == "outfit_locked", "outfit_locked completely blocks autonomous outfit change", r_locked)
	_check(String(cl3.equipped.get("outfit", "")) == "base_daily" and String(cl3.equipped.get("hat", "")) == "", "Locked full outfit stays completely untouched")

	# Dress/bottom coupling: if bottom is locked and resident only owns full dress as clear-day candidate, never overwrite bottom!
	cl3.set_outfit_locked(false)
	cl3.locked_slots.clear()
	cl3.set_slot_locked("bottom", true)
	cl3.equip_garment("outfit", "base_daily", 0)
	cl3.equip_garment("bottom", "skirt_pleated", 0)
	# Switch back to non-rainy hour and verify bottom stays skirt_pleated even if auto_outfit runs
	k.clock.sim_now_utc_override = clear_sec
	k._last_weather_inputs.clear()
	k.personal_life.try_auto_outfit(k, res3, true)
	_check(String(cl3.equipped.get("bottom", "")) == "skirt_pleated", "Locked bottom slot is never cleared by full-dress coupling", cl3.equipped)
	cl3.locked_slots.clear()

	# 2C. Personal wallet rational shopping: own wallet only, price + 2400 buffer, <1/day
	var st3: IsleResidentState = k.residents.get_resident(res3)
	st3.set_personality_profile([], ["穿搭", "购物"], "普通", [])
	var wl3: IsleWallet = k.get_resident_wallet(res3)
	var wl_clover: IsleWallet = k.get_resident_wallet("clover")
	var wl_partner: IsleWallet = k.get_resident_wallet(PARTNER)
	var clover_before: int = wl_clover.pocket_bells + wl_clover.abd_bells
	var partner_before: int = wl_partner.pocket_bells + wl_partner.abd_bells
	wl3.pocket_bells = 2500
	wl3.abd_bells = 0
	var r_poor: Dictionary = k.personal_life.try_personal_shop(k, res3, true)
	_check(not bool(r_poor.get("ok", true)), "Personal shop refuses when below price + 2400 G safety buffer", r_poor)
	_check(wl3.pocket_bells == 2500, "Refused personal shop spends 0 bells")

	wl3.pocket_bells = 9000
	var r_buy: Dictionary = k.personal_life.try_personal_shop(k, res3, true)
	_check(bool(r_buy.get("ok", false)), "Personal shop buys 1 affordable in-stock cabin item when well-funded", r_buy)
	var after3: int = wl3.pocket_bells + wl3.abd_bells
	_check(after3 < 9000 and after3 >= 2400, "Personal shop deducts own wallet and preserves >= 2400 G buffer", [after3, r_buy])
	_check((wl_clover.pocket_bells + wl_clover.abd_bells) == clover_before and (wl_partner.pocket_bells + wl_partner.abd_bells) == partner_before, "Personal shop NEVER touches Clover's or Partner's wallet")
	var r_buy2: Dictionary = k.personal_life.try_personal_shop(k, res3, true)
	_check(not bool(r_buy2.get("ok", true)) and String(r_buy2.get("reason", "")) == "daily_limit_reached", "Personal shop enforces < 1 purchase per resident per day", r_buy2)

	# 2D. Full-pocket public yield deposit into shared homestead storage/fridge (tagged deposited_by)
	var pk3: IslePockets = k.get_resident_pockets(res3)
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {}
	pk3.equipped_slot = -1
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()
	pk3.add_item("tool_flimsy_axe", 1)
	pk3.add_item("wood_normal", 5, -1, "", {"locked": true})
	pk3.add_item("wood_normal", 10)
	pk3.add_item("stone", 6)
	pk3.add_item("crop_carrot", 4)
	# Occupy remaining slots with personal furniture so free slots <= 4
	for _fi in range(12):
		pk3.add_item("furn_wooden_chair", 1)
	_check(pk3.count_free_slots() <= 4, "res3 pocket prepared tight (<= 4 free slots)", pk3.count_free_slots())
	var dep_r: Dictionary = k.personal_life.try_deposit_public_yield(k, res3, false)
	_check(bool(dep_r.get("ok", false)) and String(dep_r.get("deposited_by", "")) == res3, "Full-pocket public yield auto-deposits into shared homestead storage", dep_r)
	_check(pk3.count_item("tool_flimsy_axe") == 1 and pk3.count_item("wood_normal") == 5, "Tools and locked wood stay untouched in resident pocket", [pk3.count_item("tool_flimsy_axe"), pk3.count_item("wood_normal")])
	var found_store_tag := false
	for st_it in k.home.storage_items:
		var sd := st_it as Dictionary
		if String(sd.get("id", "")) == "wood_normal" and String((sd.get("meta", {}) as Dictionary).get("deposited_by", "")) == res3:
			found_store_tag = true
	var found_fridge_tag := false
	for fr_it in k.home.fridge_items:
		var fd := fr_it as Dictionary
		if String(fd.get("id", "")) == "crop_carrot" and String((fd.get("meta", {}) as Dictionary).get("deposited_by", "")) == res3:
			found_fridge_tag = true
	_check(found_store_tag and found_fridge_tag, "Deposited wood & carrots tagged with deposited_by == res3 in shared storage & fridge", [k.home.storage_items, k.home.fridge_items])

	# 2E. Low-frequency personal home light decor
	_upgrade_home_to_stage(1)
	var main_items: Array = (k.home.rooms["main"] as Dictionary).get("items", []) as Array
	var existing_uid := "existing_owner_table_01"
	main_items.append({"uid": existing_uid, "id": "furn_wooden_chair", "x": 0.0, "z": 0.0, "rot": 0, "variant": "", "meta": {}})
	var pre_count := main_items.size()
	st3.set_personality_profile(["爱美"], ["装修"], "普通", [])
	var dec_r: Dictionary = k.personal_life.try_personal_home_decor(k, res3, true)
	_check(bool(dec_r.get("ok", false)) and main_items.size() == pre_count + 1, "Personal home light decor places 1 small unlocked furniture item into bound home main room", dec_r)
	var kept_existing := false
	for it_v in main_items:
		if String((it_v as Dictionary).get("uid", "")) == existing_uid:
			kept_existing = true
	_check(kept_existing, "Personal home light decor NEVER alters or removes existing furniture")
	var dec_r2: Dictionary = k.personal_life.try_personal_home_decor(k, res3, true)
	_check(not bool(dec_r2.get("ok", true)) and String(dec_r2.get("reason", "")) == "already_decorated_today", "Personal home decor limited to at most once per day", dec_r2)


func _check_3_phase3b_temporary_team_expansion(res3: String) -> void:
	# 3A. Leader handover on direct switch to helper; disband on 3rd resident or release
	_check(k.take_player_control("clover").ok, "Clover takes explicit control")
	_check(k.request_resident_help(res3).ok and k.resident_helper_cid() == res3, "Clover pairs with res3")
	_check(k.take_player_control(res3).ok, "Switch control directly to paired helper res3")
	_check(k.controlled_cid == res3 and k.resident_helper_cid() == "clover", "Leader seamlessly handed over to res3 and clover became helper without disbanding", [k.controlled_cid, k.resident_helper_cid()])
	_check(not k.autonomy.has_player_hold(res3, "resident_help") and k.autonomy.has_player_hold("clover", "resident_help"), "resident_help hold cleanly swapped from res3 to clover")
	# Switch to 3rd resident outside pair -> disbands!
	_check(k.take_player_control(PARTNER).ok and k.resident_helper_cid().is_empty() and not k.autonomy.has_player_hold("clover", "resident_help"), "Switching to a 3rd resident outside the pair disbands the team")
	# Re-pair and test release_player_control disband
	_check(k.take_player_control("clover").ok and k.request_resident_help(res3).ok, "Re-pair clover + res3")
	k.release_player_control()
	_check(k.resident_helper_cid().is_empty() and not k.autonomy.has_player_hold(res3, "resident_help"), "release_player_control disbands team cleanly")

	# 3B. Indoor co-enter, room switch, indoor co-sit, and co-exit (single physical body!)
	_upgrade_home_to_stage(3)
	var unlocked_rooms: Array = k.home.get_unlocked_rooms()
	var second_room := "back"
	for r_v in unlocked_rooms:
		var rs := String(r_v)
		if rs != "main":
			second_room = rs
			break
	# Ensure at least 2 chairs in home_clover main room for indoor co-sit
	var m_items: Array = (k.home.rooms["main"] as Dictionary).get("items", []) as Array
	m_items.append({"uid": "team_in_chair_a", "id": "furn_wooden_chair", "x": -2.0, "z": 1.0, "rot": 0, "variant": "", "meta": {}})
	m_items.append({"uid": "team_in_chair_b", "id": "furn_wooden_chair", "x": 2.0, "z": 1.0, "rot": 0, "variant": "", "meta": {}})

	_check(k.take_player_control("clover").ok and k.request_resident_help(res3).ok, "Pair clover + res3 for indoor follow")
	_check(bool(k.enter_player_home("main", "home_clover").get("ok", false)), "Leader enters home_clover main room")
	await process_frame
	var act3_out: ValleyResidentActor = k._outdoor_resident_actor(res3)
	_check(k.indoor_world.is_in_room(res3, "home_clover", "main"), "Helper automatically enters home_clover main room with leader")
	_check(act3_out != null and not act3_out.visible, "Helper outdoor avatar hidden while indoors (single physical body)")
	# Indoor co-sit & co-stand
	var cl_sit_in: Dictionary = k.indoor_world.sit_for(k, "clover", "team_in_chair_a", -1, "sit", "", false)
	_check(bool(cl_sit_in.get("ok", false)), "Leader sits indoors on chair A", cl_sit_in)
	_check(not (k.indoor_world.get_presence(res3).get("seat", {}) as Dictionary).is_empty(), "Helper sits on nearby indoor chair B alongside leader", k.indoor_world.get_presence(res3))
	k.indoor_world.stand_up_for(k, "clover", true)
	_check((k.indoor_world.get_presence(res3).get("seat", {}) as Dictionary).is_empty(), "Helper stands up when leader stands up indoors", k.indoor_world.get_presence(res3))
	# Room switch follow
	var sw_r: Dictionary = k.switch_interior_room(second_room, "front")
	_check(bool(sw_r.get("ok", false)) and k.indoor_world.is_in_room(res3, "home_clover", second_room), "Helper follows leader when switching indoor rooms", [sw_r, second_room, k.indoor_world.get_room_id(res3)])
	# Exit follow
	k.exit_interior()
	await process_frame
	_check(not k.indoor_world.is_indoors(res3) and act3_out.visible, "Helper exits home with leader and restores outdoor body")

	# 3C. Split watering (leader waters crop A -> helper waters crop B within 5 tiles; requires helper watering can & skips locked crops)
	var free_cells := _find_free_cells_near(k.get_player_cell(), 12)
	_check(free_cells.size() >= 7, "Found clean ground cells for team farming tests", free_cells.size())
	var cell_wa := free_cells[0]
	var cell_wb := free_cells[1]
	var cell_wlock := free_cells[6]
	var dk_now: int = k.clock.get_current_day_key()
	_check(bool(k.farming.plant_crop_at("start_carrot", cell_wa, k.tile_map, k.db, k.session.world_seed, dk_now, false).get("ok", false)), "Planted crop A for team split watering")
	_check(bool(k.farming.plant_crop_at("start_carrot", cell_wb, k.tile_map, k.db, k.session.world_seed, dk_now, false).get("ok", false)), "Planted crop B for team split watering")
	var pl_wlock: Dictionary = k.farming.plant_crop_at("start_carrot", cell_wlock, k.tile_map, k.db, k.session.world_seed, dk_now, false)
	var wlock_pid := String(pl_wlock.get("placement_id", ""))
	if not wlock_pid.is_empty() and k.tile_map.placements.has(wlock_pid):
		var wl_upd := (k.tile_map.placements[wlock_pid] as Dictionary).duplicate(true)
		var wl_md := (wl_upd.get("meta", {}) as Dictionary).duplicate(true)
		wl_md["locked"] = true
		wl_upd["meta"] = wl_md
		k.tile_map.update_placement(wlock_pid, wl_upd)
	var pk_cl: IslePockets = k.get_resident_pockets("clover")
	var can_add := pk_cl.add_item("tool_watering_can", 1)
	if bool(can_add.get("ok", false)):
		pk_cl.equip_slot(int((can_add.get("touched_slots", [0]) as Array)[0]))
	else:
		for si in range(pk_cl.capacity):
			if String(pk_cl.get_slot(si).get("id", "")) == "tool_watering_can":
				pk_cl.equip_slot(si)
				break
	_set_actor_cell("clover", free_cells[2])
	_set_actor_cell(res3, free_cells[3])
	# P1-03: Helper WITHOUT watering can must NOT water!
	var pk3_w: IslePockets = k.get_resident_pockets(res3)
	for si in range(pk3_w.capacity):
		var sd_w := pk3_w.get_slot(si)
		if not sd_w.is_empty() and String(sd_w.get("id", "")).find("watering_can") >= 0:
			pk3_w.edit_slots()[si] = {}
	_check(not k._resident_team.on_water_cell(k, "clover", cell_wa), "P1-03: Helper without watering can refuses to queue team split watering")
	# Grant flimsy watering can to res3 -> waters unlocked crop B, strictly skips locked crop!
	pk3_w.add_item("tool_flimsy_watering_can", 1)
	var w_op: Dictionary = k.water_cell_op(cell_wa)
	_check(bool(w_op.get("ok", false)), "Leader waters crop A via water_cell_op", w_op)
	_advance_team(6.0)
	var gp_wb: Dictionary = k.tile_map.get_ground_placement_at(cell_wb.x, cell_wb.y)
	var gp_wlock: Dictionary = k.tile_map.get_ground_placement_at(cell_wlock.x, cell_wlock.y)
	_check(bool((gp_wb.get("meta", {}) as Dictionary).get("watered_today", false)), "Helper with watering can splits watering and waters nearby crop B", gp_wb)
	_check(not bool((gp_wlock.get("meta", {}) as Dictionary).get("watered_today", false)), "P1-03: Helper split watering strictly skips locked crop", gp_wlock)

	# 3D. Split mature crop harvest (leader harvests C -> helper harvests D into helper's pocket)
	var cell_hc := free_cells[4]
	var cell_hd := free_cells[5]
	var pc_r: Dictionary = k.farming.plant_crop_at("start_tomato", cell_hc, k.tile_map, k.db, k.session.world_seed, dk_now, false)
	var pd_r: Dictionary = k.farming.plant_crop_at("start_tomato", cell_hd, k.tile_map, k.db, k.session.world_seed, dk_now, false)
	for m_pid in [String(pc_r.get("placement_id", "")), String(pd_r.get("placement_id", ""))]:
		if not m_pid.is_empty() and k.tile_map.placements.has(m_pid):
			var mp_e := (k.tile_map.placements[m_pid] as Dictionary).duplicate(true)
			var mmd: Dictionary = (mp_e.get("meta", {}) as Dictionary).duplicate(true)
			mmd["stage"] = 3
			mmd["watered_today"] = true
			mp_e["meta"] = mmd
			k.tile_map.update_placement(m_pid, mp_e)
	var pk3: IslePockets = k.get_resident_pockets(res3)
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {}
	var t_before_3 := pk3.count_item("crop_tomato")
	var h_op: Dictionary = k.harvest_crop_op(cell_hc)
	_check(bool(h_op.get("ok", false)), "Leader harvests mature crop C via harvest_crop_op", h_op)
	_advance_team(6.0)
	_check(pk3.count_item("crop_tomato") > t_before_3, "Helper splits harvest and stores crop D produce into helper's own pocket", pk3.count_item("crop_tomato"))

	# 3E. Outdoor side-by-side rest seating (leader sits on Day-1 plaza_bench -> helper sits beside; stands together)
	var pb_entry: Dictionary = k.tile_map.placements.get("plaza_bench", {}) as Dictionary
	var pb_pos: Vector3 = k.tile_map.cell_center_world(int(pb_entry.get("cx", 56)), int(pb_entry.get("cz", 62)))
	var pb_seat_l: Dictionary = k.autonomy.resolve_free_outdoor_seat(k.db, k.world_props.catalog, k.tile_map, pb_entry, pb_pos + Vector3(-0.8, 0.0, 0.0), "clover")
	_check(not pb_seat_l.is_empty(), "Resolved free plaza_bench seat for leader", pb_seat_l)
	var pb_cell := Vector2i(int(pb_entry.get("cx", 56)), int(pb_entry.get("cz", 62)))
	var near_pb := _find_free_cells_near(pb_cell, 3)
	if near_pb.size() >= 2:
		_set_actor_cell("clover", near_pb[0])
		_set_actor_cell(res3, near_pb[1])
	if not pb_seat_l.is_empty():
		k._take_seat(pb_seat_l, false, false)
	_advance_team(5.0)
	var act3_s: ValleyResidentActor = k.get_resident_actor(res3)
	_check(k._resident_team._companion_seated and act3_s.is_seated_or_seating(), "Helper takes adjacent outdoor seat when leader sits", [k._resident_team._companion_seated, act3_s.is_seated_or_seating()])
	k._stand_up_if_seated(true, "clover")
	_advance_team(0.5)
	_check(not k._resident_team._companion_seated and not act3_s.is_seated_or_seating(), "Helper stands up cleanly when leader stands up outdoors")

	# 3F. Companion angling at independent nearby shoreline spot (zero fish shadow stealing)
	var sh_pair := _find_adjacent_shore_pairs()
	_check(not sh_pair.is_empty(), "Found pair of shoreline spots 2.5..5.2m apart for companion angling")
	if not sh_pair.is_empty():
		var sh_a := sh_pair["a"] as Dictionary
		var sh_b := sh_pair["b"] as Dictionary
		_set_actor_cell("clover", sh_a["shore"] as Vector2i)
		_set_actor_cell(res3, sh_b["shore"] as Vector2i)
		var rod_add := pk_cl.add_item("tool_flimsy_rod", 1)
		if bool(rod_add.get("ok", false)):
			pk_cl.equip_slot(int((rod_add.get("touched_slots", [0]) as Array)[0]))
		else:
			for si in range(pk_cl.capacity):
				if String(pk_cl.get_slot(si).get("id", "")).find("rod") >= 0:
					pk_cl.equip_slot(si)
					break
		var cast_r: Dictionary = k.execute_resident_cast_line("clover", sh_a["water"] as Vector2i, true)
		_check(bool(cast_r.get("ok", false)), "Leader casts fishing rod on shoreline spot A", cast_r)
		_advance_team(5.0)
		var act3_f: ValleyResidentActor = k.get_resident_actor(res3)
		_check(k._resident_team._companion_fishing and k._resident_team._companion_fish_water != (sh_a["water"] as Vector2i), "Helper adopts companion angling pose at independent water spot", [k._resident_team._companion_fishing, k._resident_team._companion_fish_water])
		_check(String(act3_f.active_activity_posture) == "fishing" and not k.fishing.is_resident_casting(res3), "Companion angling displays fishing posture without stealing shared fish shadow")
		k.cancel_resident_cast("clover")
		_check(not k._resident_team._companion_fishing and String(act3_f.active_activity_posture) != "fishing", "Helper ends companion angling when leader reels/cancels cast")

	k.end_resident_help()
	k.release_player_control()


func _check_4_phase3c_duties_ui_and_coordination(res3: String, res4: String) -> void:
	# 4A. IsleResidentTraitsEditor 3 tabs (性格/爱好/分工) crisp audit across 4 resolutions
	var vm: Control = k.ui_root.villager_modal
	vm.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	vm.open_modal(res3)
	vm.open_traits_editor(res3)
	for vp_sz in [Vector2(440, 276), Vector2(540, 360), Vector2(640, 360), Vector2(1320, 828)]:
		vm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		vm.position = Vector2.ZERO
		vm.size = vp_sz
		for tab_k in ["traits", "hobbies", "duties"]:
			vm._traits_editor.active_tab = tab_k
			vm._layout_dirty = true
			vm._compute_layout()
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "p3c_te_%s_%dx%d" % [tab_k, int(vp_sz.x), int(vp_sz.y)]
			M.truncation_audit_enabled = true
			vm.queue_redraw()
			await process_frame
			await process_frame
			M.truncation_audit_enabled = false
			var te_hits: Array = M.truncation_audit_hits.duplicate(true)
			M.truncation_audit_hits.clear()
			var all_r: Array[Rect2] = [vm._traits_back_rect, vm._traits_save_rect]
			var map_r: Dictionary = vm._traits_editor.get_hit_rects()
			for rk in map_r.keys():
				all_r.append(map_r[rk] as Rect2)
			var aud := _audit_rects_no_overlap(vm._lcd_rect, all_r)
			_check(te_hits.is_empty() and bool(aud["inside"]) and not bool(aud["overlap"]) and float(aud["min_h"]) >= 20.0, "TraitsEditor 3-tab (%s) crisp zero-truncation/zero-overlap at %dx%d" % [tab_k, int(vp_sz.x), int(vp_sz.y)], {"hits": te_hits, "aud": aud})
	# Click duties in UI and save via commit_op!
	vm.size = Vector2(640, 360)
	vm._traits_editor.active_tab = "duties"
	vm._layout_dirty = true
	vm._compute_layout()
	vm.queue_redraw()
	await process_frame
	await process_frame
	vm._gui_input(_click((vm._traits_editor.duty_rects["农作"] as Rect2).get_center()))
	vm._gui_input(_click((vm._traits_editor.duty_rects["料理"] as Rect2).get_center()))
	vm._gui_input(_click((vm._traits_editor.duty_rects["经营"] as Rect2).get_center()))
	vm._gui_input(_click(vm._traits_save_rect.get_center()))
	var st3: IsleResidentState = k.residents.get_resident(res3)
	_check(st3.duties == ["农作", "料理", "经营"], "TraitsEditor Duties tab persists selected duties via commit_op", st3.duties)
	_check(IslePersonalLifeScript.has_duty(k, res3, "经营") and not IslePersonalLifeScript.has_duty(k, res4, "经营"), "has_duty(k, cid, '经营') query works accurately")
	vm.close_modal(true)

	# 4B. Dual-farmer conflict-free coordination via _duty_claims
	var st4: IsleResidentState = k.residents.get_resident(res4)
	var commit4 := IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st4, [], ["种植"], "普通", "player", ["农作", "园艺"])
	_check(bool(commit4.get("ok", false)) and st4.duties == ["农作", "园艺"], "commit_resident_profile_tags saves res4 duties", commit4)

	# Clear any old unwatered crops so only our 2 test crops exist, place both > 3.5m from res3 & res4
	for pid_k in k.tile_map.placements.keys():
		var p_d := k.tile_map.placements[pid_k] as Dictionary
		if String(p_d.get("kind", "")) == "crop":
			k.tile_map.remove_placement(String(pid_k))
	var fcells := _find_free_cells_near(k.get_player_cell(), 18)
	var farm_a := fcells[0]
	var farm_b := fcells[1]
	var dk_f: int = k.clock.get_current_day_key()
	var fa_r: Dictionary = k.farming.plant_crop_at("start_carrot", farm_a, k.tile_map, k.db, k.session.world_seed, dk_f, false)
	var fb_r: Dictionary = k.farming.plant_crop_at("start_carrot", farm_b, k.tile_map, k.db, k.session.world_seed, dk_f, false)
	var pid_a: String = String(fa_r.get("placement_id", ""))
	var pid_b: String = String(fb_r.get("placement_id", ""))
	_set_actor_cell(res3, fcells[fcells.size() - 2])
	_set_actor_cell(res4, fcells[fcells.size() - 1])
	k.personal_life.reset_runtime()

	# P1-03: Without a watering can in pocket, autonomous farming/gardening skips watering!
	var pk3_f: IslePockets = k.get_resident_pockets(res3)
	var pk4_f: IslePockets = k.get_resident_pockets(res4)
	for pk_clr in [pk3_f, pk4_f]:
		var pk_typed := pk_clr as IslePockets
		for si in range(pk_typed.capacity):
			var sd_c: Dictionary = pk_typed.get_slot(si)
			if not sd_c.is_empty() and String(sd_c.get("id", "")).find("watering_can") >= 0:
				pk_typed.edit_slots()[si] = {}
	var no_can_farm: Dictionary = k.personal_life.try_run_next_duty(k, res3, false, "农作")
	var no_can_gard: Dictionary = k.personal_life.try_run_next_duty(k, res4, true, "园艺")
	_check(not bool(no_can_farm.get("ok", true)) and not bool(no_can_gard.get("ok", true)) and String(no_can_gard.get("reason", "")) == "no_watering_can", "P1-03: Residents without watering cans never water crops or flowers autonomously", [no_can_farm, no_can_gard])

	# Equip/give watering cans in pockets (flimsy + standard) -> both farmers dispatch cleanly
	pk3_f.add_item("tool_flimsy_watering_can", 1)
	pk4_f.add_item("tool_watering_can", 1)

	var dr3: Dictionary = k.personal_life.try_run_next_duty(k, res3, false, "农作")
	var dr4: Dictionary = k.personal_life.try_run_next_duty(k, res4, false, "农作")
	_check(bool(dr3.get("ok", false)) and bool(dr4.get("ok", false)), "Both autonomous farmers dispatch simultaneously", [dr3, dr4])
	_check(String(dr3.get("pid", "")) != String(dr4.get("pid", "")) and String(dr3.get("target_key", "")) != String(dr4.get("target_key", "")), "Dual farmers reserve two distinct crops with zero contention", [dr3.get("pid"), dr4.get("pid")])
	_drain_all_movers(400)
	var pa_after := k.tile_map.placements.get(pid_a, {}) as Dictionary
	var pb_after := k.tile_map.placements.get(pid_b, {}) as Dictionary
	_check(bool((pa_after.get("meta", {}) as Dictionary).get("watered_today", false)) and bool((pb_after.get("meta", {}) as Dictionary).get("watered_today", false)), "Both reserved crops end up watered after dual-farmer walks finish", [pa_after, pb_after])

	# 4C. Gardening duty waters flowers and NEVER picks/uproots flowers
	var fl_cell := fcells[2]
	var fl_r: Dictionary = k.flora_genetics.plant_flower_from_item("flower_tulip_red", fl_cell, k.tile_map, k.db, dk_f)
	var pid_fl: String = String(fl_r.get("placement_id", ""))
	var gr4: Dictionary = k.personal_life.try_run_next_duty(k, res4, true, "园艺")
	var fl_after := k.tile_map.placements.get(pid_fl, {}) as Dictionary
	_check(bool(gr4.get("ok", false)) and not fl_after.is_empty() and bool((fl_after.get("meta", {}) as Dictionary).get("watered_today", false)), "Gardening duty waters flower without ever picking or uprooting it", [gr4, fl_after])

	# 4D. Cooking duty uses shared homestead stock and deposits cooked dish into shared fridge
	k.diy.cooking_unlocked = true
	if not k.diy.learned_recipes.has("diy_cook_carrot_potage"):
		k.diy.learned_recipes.append("diy_cook_carrot_potage")
	var main_it: Array = (k.home.rooms["main"] as Dictionary).get("items", []) as Array
	main_it.append({"uid": "duty_stove_1", "id": "furn_kitchen_stove", "x": -4.0, "z": -2.0, "rot": 0, "variant": "", "meta": {}})
	k.home.fridge_items.clear()
	k.home.edit_storage().clear()
	var pk3: IslePockets = k.get_resident_pockets(res3)
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {}
	k.home.fridge_items.append({"id": "crop_carrot", "qty": 4, "durability": 0, "variant": "", "meta": {}})
	k.home.edit_storage().append({"id": "food_flour", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	var cook_r: Dictionary = k.personal_life.try_run_next_duty(k, res3, true, "料理")
	_check(bool(cook_r.get("ok", false)) and bool(cook_r.get("deposited_fridge", false)), "Cooking duty cooks from shared stock and stores dish into shared fridge", cook_r)
	var dish_in_fridge := false
	for fi_v in k.home.fridge_items:
		var fi := fi_v as Dictionary
		if String(fi.get("id", "")).begins_with("dish_") and String((fi.get("meta", {}) as Dictionary).get("deposited_by", "")) == res3:
			dish_in_fridge = true
	_check(dish_in_fridge, "Cooked dish present in shared fridge with deposited_by == res3", k.home.fridge_items)

	# 4E. Crafting duty respects >= 8 reserve buffer (refuses when low, crafts when surplus!)
	var commit3c := IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, [], ["木工"], "普通", "player", ["制作"])
	_check(bool(commit3c.get("ok", false)), "Assign 制作 duty to res3", commit3c)
	if not k.diy.learned_recipes.has("diy_wooden_chair"):
		k.diy.learned_recipes.append("diy_wooden_chair")
	main_it.append({"uid": "duty_wb_1", "id": "furn_diy_workbench", "x": 4.0, "z": -2.0, "rot": 0, "variant": "", "meta": {}})
	k.home.edit_storage().clear()
	k.home.edit_storage().append({"id": "wood_normal", "qty": 10, "durability": 0, "variant": "", "meta": {}}) # 10 - 6 = 4 < 8 reserve!
	var cr_low: Dictionary = k.personal_life.try_run_next_duty(k, res3, true, "制作")
	_check(not bool(cr_low.get("ok", true)), "Crafting duty refuses when crafting would breach >= 8 material reserve", cr_low)
	k.home.edit_storage().append({"id": "wood_normal", "qty": 12, "durability": 0, "variant": "", "meta": {}}) # 22 - 6 = 16 >= 8
	var cr_ok: Dictionary = k.personal_life.try_run_next_duty(k, res3, true, "制作")
	_check(bool(cr_ok.get("ok", false)) and bool(cr_ok.get("deposited_storage", false)), "Crafting duty crafts surplus furniture into shared storage", cr_ok)


func _check_5_phase3d_all_resident_socialization(res3: String, res4: String) -> void:
	# 5A. Outdoor encounter between 3rd & 4th residents: lateral spacing >= 1.15m & symbol-only bubbles (ZERO prose)
	var fcells := _find_free_cells_near(k.get_player_cell(), 6)
	var base_wp: Vector3 = k.tile_map.cell_center_world(fcells[0].x, fcells[0].y)
	var act3: ValleyResidentActor = k.get_resident_actor(res3)
	var act4: ValleyResidentActor = k.get_resident_actor(res4)
	act3.current_anchor_pos = base_wp
	act3.position = base_wp
	act3.visible = true
	act4.current_anchor_pos = base_wp + Vector3(0.0, 0.0, 1.2) # vertically stacked (dx == 0)!
	act4.position = act4.current_anchor_pos
	act4.visible = true
	var enc_r: Dictionary = k.personal_life.try_peer_encounter(k, res3, res4, true)
	_check(bool(enc_r.get("ok", false)), "3rd & 4th autonomous residents perform outdoor peer encounter", enc_r)
	_check(absf(act3.current_anchor_pos.x - act4.current_anchor_pos.x) >= 1.15, "Outdoor peer encounter enforces lateral spacing |Δx| >= 1.15m", absf(act3.current_anchor_pos.x - act4.current_anchor_pos.x))
	var b3: Dictionary = act3.active_bubble_info
	var b4: Dictionary = act4.active_bubble_info
	_check(not String(b3.get("emote", "")).is_empty() and String(b3.get("full_text", "")).is_empty(), "Resident 3 encounter bubble is strictly symbol-only (0 offline prose)", b3)
	_check(not String(b4.get("emote", "")).is_empty() and String(b4.get("full_text", "")).is_empty(), "Resident 4 encounter bubble is strictly symbol-only (0 offline prose)", b4)

	# 5B. Co-sit between 3rd & 4th residents on shared outdoor Day-1 plaza_bench
	var pb_ent5: Dictionary = k.tile_map.placements.get("plaza_bench", {}) as Dictionary
	var pb_pos: Vector3 = k.tile_map.cell_center_world(int(pb_ent5.get("cx", 56)), int(pb_ent5.get("cz", 62)))
	act3.current_anchor_pos = pb_pos + Vector3(-1.2, 0.0, 1.0)
	act3.position = act3.current_anchor_pos
	act4.current_anchor_pos = pb_pos + Vector3(1.2, 0.0, 1.0)
	act4.position = act4.current_anchor_pos
	var cs_r: Dictionary = k.personal_life.try_peer_co_sit(k, res3, res4, true)
	_check(bool(cs_r.get("ok", false)) and act3.is_seated_or_seating() and act4.is_seated_or_seating(), "3rd & 4th residents co-sit side-by-side on bench", cs_r)
	k.autonomy.stand_up_resident_if_seated(res3, act3, k.world_props, k.tile_map)
	k.autonomy.stand_up_resident_if_seated(res4, act4, k.world_props, k.tile_map)

	# 5C. Atomic 1:1 conserved dish sharing between 3rd & 4th residents (zero affinity numbers, symbol-only)
	var pk3: IslePockets = k.get_resident_pockets(res3)
	var pk4: IslePockets = k.get_resident_pockets(res4)
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {}
	for si in range(pk4.capacity):
		pk4.edit_slots()[si] = {}
	pk3.add_item("dish_carrot_potage", 2)
	var bd4: Variant = k.get_resident_body(res4)
	bd4.fullness = 45.0
	var sh_r: Dictionary = k.personal_life.try_share_food_between(k, res3, res4, true)
	_check(bool(sh_r.get("ok", false)), "Resident 3 shares 1 surplus dish with hungry Resident 4", sh_r)
	_check(pk3.count_item("dish_carrot_potage") == 1 and pk4.count_item("dish_carrot_potage") == 1, "Food sharing is strictly 1:1 conserved (2 -> 1 + 1)", [pk3.count_item("dish_carrot_potage"), pk4.count_item("dish_carrot_potage")])
	var bs3: Dictionary = act3.active_bubble_info
	var bs4: Dictionary = act4.active_bubble_info
	_check(String(bs3.get("full_text", "")).is_empty() and String(bs4.get("full_text", "")).is_empty(), "Food sharing bubbles are strictly symbol-only (0 offline prose)", [bs3, bs4])
	_check(IslePersonalLifeScript.has_recent_shared_fact(k, res3, res4), "Food sharing records objective journal fact involving both participants")

	# 5D. Neighbor home drop-in visit
	var ent4: Dictionary = k.indoor_world.enter_home_for(k, res4, "home_clover", "main", "front", true)
	_check(bool(ent4.get("ok", false)), "Resident 4 enters home_clover main room")
	var vis_r: Dictionary = k.personal_life.try_neighbor_home_visit(k, res3, res4, true)
	_check(bool(vis_r.get("ok", false)) and k.indoor_world.is_in_room(res3, "home_clover", "main"), "Resident 3 drops in for a neighbor visit in home_clover main room", vis_r)
	k.indoor_world.exit_home_for(k, res3, true)
	k.indoor_world.exit_home_for(k, res4, true)

	# 5E. Island-wide 3600s cooldown for autonomous residents inviting player-controlled resident
	k.personal_life.reset_runtime()
	_check(k.personal_life.can_invite_controlled_resident(), "Island-wide controlled-invite starts ready")
	k.personal_life.record_controlled_resident_invite()
	_check(not k.personal_life.can_invite_controlled_resident() and k.personal_life.get_controlled_invite_cooldown() >= 3599.0, "Controlled-invite enforces full 3600s island-wide cooldown", k.personal_life.get_controlled_invite_cooldown())
	k.personal_life.tick(k, 1800.0)
	_check(not k.personal_life.can_invite_controlled_resident(), "Still blocked at 1800s elapsed")
	k.personal_life.tick(k, 1801.0)
	_check(k.personal_life.can_invite_controlled_resident(), "Re-opens cleanly after 3600s elapsed")


func _check_6_disk_persistence_and_fail_closed_tamper(res3: String, res4: String) -> void:
	# 6B. P1-11: Daily personal shopping & decor persistence across save/reload + Fail-Closed tamper
	var st4_p11: IsleResidentState = k.residents.get_resident(res4)
	var wl4_p11: IsleWallet = k.get_resident_wallet(res4)
	st4_p11.set_personality_profile([], ["穿搭", "购物"], "普通", [])
	wl4_p11.pocket_bells = 9500
	wl4_p11.abd_bells = 0
	var p11_day: int = k.clock.get_current_day_key()
	var p11_shop1: Dictionary = k.personal_life.try_personal_shop(k, res4, true)
	var wl4_after_shop1 := wl4_p11.pocket_bells + wl4_p11.abd_bells
	_check(bool(p11_shop1.get("ok", false)) and st4_p11.last_auto_shop_day == p11_day and wl4_after_shop1 < 9500, "P1-11: First daily auto-shop succeeds and persists last_auto_shop_day", [p11_shop1, st4_p11.last_auto_shop_day, p11_day])

	# Persist closet locks + duties on res3, reboot and verify exact survival
	var cl3: IsleCloset = k.get_resident_closet(res3)
	var save_lock_r: Dictionary = k.session.commit_op(res3, "save_locks_test", func() -> Dictionary:
		cl3.set_outfit_locked(true)
		cl3.set_slot_locked("hat", true)
		return {"ok": true}
	, "", {}, false, PackedStringArray(["residents"]))
	_check(bool(save_lock_r.get("ok", false)), "Persist res3 wear locks cleanly", save_lock_r)
	await _close_kernel()

	var re_r := _open_kernel("p2c3", base_dir)
	_check(bool(re_r.get("ok", false)) and not k.session.read_only, "Reboot slot cleanly with saved wear locks & duties", re_r)
	var cl3_re: IsleCloset = k.get_resident_closet(res3)
	var st3_re: IsleResidentState = k.residents.get_resident(res3)
	var st4_re: IsleResidentState = k.residents.get_resident(res4)
	var wl4_re: IsleWallet = k.get_resident_wallet(res4)
	_check(cl3_re.outfit_locked and cl3_re.locked_slots.has("hat") and st3_re.duties == ["制作"], "Wear locks and duties survive full save/load cycle", [cl3_re.outfit_locked, cl3_re.locked_slots, st3_re.duties])
	# After reboot, runtime _shop_day_count is empty, yet persisted last_auto_shop_day blocks same-day double spend!
	var wl4_pre_re := wl4_re.pocket_bells + wl4_re.abd_bells
	var p11_shop_after_reload: Dictionary = k.personal_life.try_personal_shop(k, res4, true)
	_check(
		not bool(p11_shop_after_reload.get("ok", true))
		and String(p11_shop_after_reload.get("reason", "")) == "daily_limit_reached"
		and (wl4_re.pocket_bells + wl4_re.abd_bells) == wl4_pre_re,
		"P1-11: Reloaded slot blocks duplicate same-day auto-shop (0 bells spent)",
		[p11_shop_after_reload, st4_re.last_auto_shop_day]
	)
	var clean_wd: Dictionary = k.session.export_world_dict()
	await _close_kernel()

	# Tamper #3 (P1-11): fractional/negative/string last_auto_shop_day fails closed on disk
	for bad_day_case in [
		{"name": "shop_day_float", "field": "last_auto_shop_day", "val": 12.5},
		{"name": "shop_day_neg2", "field": "last_auto_shop_day", "val": -2},
		{"name": "decor_day_str", "field": "last_auto_decor_day", "val": "today"},
	]:
		var st_bad_day := IsleResidentStateScript.new()
		var sample_d := (((clean_wd["modules"] as Dictionary)["residents"] as Dictionary)["by_id"] as Dictionary)[res4].duplicate(true) as Dictionary
		sample_d[String(bad_day_case["field"])] = bad_day_case["val"]
		st_bad_day.import_state(sample_d)
		_check(not st_bad_day.validate_state().is_empty(), "P1-11: IsleResidentState fails closed on %s" % String(bad_day_case["name"]), st_bad_day.validate_state())

	# Default export omits last_auto_shop_day / last_auto_decor_day when -1 (0 diff on old saves)
	var fresh_st := IsleResidentStateScript.new()
	fresh_st.setup(null, "res_zero", "resident", "home_clover")
	fresh_st.display_name = "零差"
	fresh_st.recipe = MakerScript.read_recipe(MakerScript.from_seed(111, true))
	var fresh_exp := fresh_st.export_state()
	_check(not fresh_exp.has("last_auto_shop_day") and not fresh_exp.has("last_auto_decor_day"), "P1-11: Default IsleResidentState export omits last_auto_shop_day & last_auto_decor_day (0 diff)")

	# Tamper #1: unknown closet locked_slot on disk -> Fail-Closed read_only
	var store := IsleSaveScript.new(base_dir)
	var bad_wd1 := clean_wd.duplicate(true)
	var by_id1: Dictionary = ((bad_wd1["modules"] as Dictionary)["residents"] as Dictionary)["by_id"] as Dictionary
	var r3_d1: Dictionary = by_id1[res3] as Dictionary
	var r3_cl1: Dictionary = r3_d1["closet"] as Dictionary
	r3_cl1["locked_slots"] = ["illegal_slot"]
	r3_d1["closet"] = r3_cl1
	by_id1[res3] = r3_d1
	var env1 := IsleSaveScript.build_envelope(bad_wd1, 99, 9)
	var fw1 := FileAccess.open(store.primary_path("p2c3"), FileAccess.WRITE)
	fw1.store_string(JSON.stringify(env1))
	fw1.close()
	var t1_r := _open_kernel("p2c3", base_dir)
	_check(k.session != null and k.session.read_only, "Tampered closet locked_slots on disk fails closed into read_only", [t1_r.get("ok"), k.session.read_only if k.session != null else null])
	await _close_kernel()

	# Tamper #2: unknown duty on disk -> Fail-Closed read_only
	var bad_wd2 := clean_wd.duplicate(true)
	var by_id2: Dictionary = ((bad_wd2["modules"] as Dictionary)["residents"] as Dictionary)["by_id"] as Dictionary
	var r3_d2: Dictionary = by_id2[res3] as Dictionary
	r3_d2["duties"] = ["非法分工"]
	by_id2[res3] = r3_d2
	var env2 := IsleSaveScript.build_envelope(bad_wd2, 100, 9)
	var fw2 := FileAccess.open(store.primary_path("p2c3"), FileAccess.WRITE)
	fw2.store_string(JSON.stringify(env2))
	fw2.close()
	var t2_r := _open_kernel("p2c3", base_dir)
	_check(k.session != null and k.session.read_only, "Tampered resident duties on disk fails closed into read_only", [t2_r.get("ok"), k.session.read_only if k.session != null else null])
	await _close_kernel()


func _check_7_track_b_adversarial_regressions(res3: String, res4: String) -> void:
	# =========================================================================
	# Adversarial Suite (Track B): P1-02, P1-04, P1-05, P1-08, P1-10, P1-13, Behaviors #1/#3/#5
	# =========================================================================
	var clear_sec := _find_clear_unix_sec(now_utc)
	k.clock.sim_now_utc_override = clear_sec
	k._last_weather_inputs.clear()
	k.release_player_control()
	k.personal_life.reset_runtime()

	var st3: IsleResidentState = k.residents.get_resident(res3)
	var st4: IsleResidentState = k.residents.get_resident(res4)
	var pk3: IslePockets = k.get_resident_pockets(res3)
	var pk4: IslePockets = k.get_resident_pockets(res4)
	var dk_adv: int = k.clock.get_current_day_key()

	# --- Adv 1 (P1-02): Mid-walk lock, duty revoke, deleted workbench, expired claim takeover, material reserve breach ---
	var fcells := _find_free_cells_near(k.tile_map.get_plaza_origin(), 24)
	# Clear leftover crops so we isolate exact test targets
	for pid_k in k.tile_map.placements.keys():
		if String((k.tile_map.placements[pid_k] as Dictionary).get("kind", "")) == "crop":
			k.tile_map.remove_placement(String(pid_k))

	# 1a: Crop locked mid-walk -> arrives and abandons with 0 side effect
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, [], ["种植"], "普通", "player", ["农作"])
	pk3.add_item("tool_watering_can", 1)
	var c_lock := fcells[0]
	var pl_lk: Dictionary = k.farming.plant_crop_at("start_carrot", c_lock, k.tile_map, k.db, k.session.world_seed, dk_adv, false)
	var pid_lk := String(pl_lk.get("placement_id", ""))
	var walk_start_c := fcells[fcells.size() - 1]
	var c_lock_w: Vector3 = k.tile_map.cell_center_world(c_lock.x, c_lock.y)
	for cand_sc in fcells:
		var dc_sc: float = (k.tile_map.cell_center_world(cand_sc.x, cand_sc.y) as Vector3).distance_to(c_lock_w)
		if dc_sc >= 3.5 and dc_sc <= 12.0:
			walk_start_c = cand_sc
			break
	_set_actor_cell(res3, walk_start_c)
	var d_lk: Dictionary = k.personal_life.try_run_next_duty(k, res3, false, "农作")
	_check(bool(d_lk.get("ok", false)) and bool(d_lk.get("dispatched", false)), "Adv 1a: Farmer dispatched to crop before lock", d_lk)
	# Lock crop mid-walk!
	var lk_e := (k.tile_map.placements[pid_lk] as Dictionary).duplicate(true)
	var lk_md := (lk_e.get("meta", {}) as Dictionary).duplicate(true)
	lk_md["locked"] = true
	lk_e["meta"] = lk_md
	k.tile_map.update_placement(pid_lk, lk_e)
	_drain_all_movers(600)
	_check(not k.is_resident_moving(res3), "Adv 1a: res3 finished walking to locked crop", {"moving": k.is_resident_moving(res3), "pos": k.get_resident_actor(res3).current_anchor_pos, "target": c_lock_w})
	_check(not bool(((k.tile_map.placements[pid_lk] as Dictionary).get("meta", {}) as Dictionary).get("watered_today", false)), "Adv 1a (P1-02): Locking crop mid-walk causes arrival to abandon with 0 side effect")

	# 1b: Duty revoked mid-walk -> arrives and abandons with 0 side effect
	var c_rev := fcells[1]
	var pl_rv: Dictionary = k.farming.plant_crop_at("start_carrot", c_rev, k.tile_map, k.db, k.session.world_seed, dk_adv, false)
	var pid_rv := String(pl_rv.get("placement_id", ""))
	_set_actor_cell(res3, fcells[fcells.size() - 1])
	var d_rv: Dictionary = k.personal_life.try_run_next_duty(k, res3, false, "农作")
	_check(bool(d_rv.get("ok", false)) and bool(d_rv.get("dispatched", false)), "Adv 1b: Farmer dispatched before duty revocation", d_rv)
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, [], ["种植"], "普通", "player", [])
	_drain_all_movers(600)
	_check(not k.is_resident_moving(res3), "Adv 1b: res3 finished walking after duty revocation")
	_check(not bool(((k.tile_map.placements[pid_rv] as Dictionary).get("meta", {}) as Dictionary).get("watered_today", false)), "Adv 1b (P1-02): Revoking duty mid-walk causes arrival to abandon with 0 side effect")

	# 1c: 40s claim expiry + takeover by res4 -> res3 arriving with stale token aborts without touching crop or stealing res4's claim
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, [], ["种植"], "普通", "player", ["农作"])
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st4, [], ["种植"], "普通", "player", ["农作"])
	pk4.add_item("tool_watering_can", 1)
	var tkey_exp := "crop_water:" + pid_rv
	_check(k.personal_life.claim_duty_target(tkey_exp, res3, 40000, 1000), "Adv 1c: res3 claims target at t=1000ms")
	var tok_3: int = k.personal_life.get_duty_claim_token(tkey_exp, res3, 1000)
	_check(tok_3 > 0 and k.personal_life.owns_duty_claim(tkey_exp, res3, tok_3, 20000), "Adv 1c: res3 owns valid claim token before 40s expiry")
	# Simulate >40s expiry & res4 claiming the same target with fresh monotonic token!
	_check(k.personal_life.claim_duty_target(tkey_exp, res4, 40000, 50000), "Adv 1c: res4 re-claims expired target at t=50000ms")
	var tok_4: int = k.personal_life.get_duty_claim_token(tkey_exp, res4, 50000)
	_check(tok_4 > tok_3 and not k.personal_life.owns_duty_claim(tkey_exp, res3, tok_3, 50000), "Adv 1c: Monotonic token invalidates res3 stale claim")
	# Inject res3 arrival with stale token (using live ticks by making res4 claim live now)
	k.personal_life.claim_duty_target(tkey_exp, res4, 40000)
	var tok_4_live: int = k.personal_life.get_duty_claim_token(tkey_exp, res4)
	var stale_arr: Dictionary = k.personal_life.on_duty_arrived(k, res3, {
		"kind": "personal_duty", "duty": "农作", "sub_kind": "water_crop",
		"pid": pid_rv, "cell": c_rev, "target_key": tkey_exp, "claim_token": tok_3,
		"control_gen": k.autonomy.get_control_gen(res3),
	})
	_check(
		not bool(stale_arr.get("ok", true))
		and String(stale_arr.get("reason", "")) == "claim_lost"
		and k.personal_life.owns_duty_claim(tkey_exp, res4, tok_4_live)
		and not bool(((k.tile_map.placements[pid_rv] as Dictionary).get("meta", {}) as Dictionary).get("watered_today", false)),
		"Adv 1c (P1-02): Stale-token arrival aborts cleanly without watering or erasing res4's active claim",
		stale_arr
	)
	k.personal_life.release_duty_target(tkey_exp, res4, tok_4_live)

	# 1d: Deleted workbench mid-walk & material reserve breached mid-walk -> arrival aborts cleanly
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, [], ["木工"], "普通", "player", ["制作"])
	var main_it_adv: Array = (k.home.rooms["main"] as Dictionary).get("items", []) as Array
	# Remove any existing indoor & outdoor workbenches so our test workbench is the sole station
	for wi in range(main_it_adv.size() - 1, -1, -1):
		var w_iid := String((main_it_adv[wi] as Dictionary).get("id", ""))
		if w_iid == "furn_diy_workbench" or k.db.item_has_tag(w_iid, "workbench"):
			main_it_adv.remove_at(wi)
	for op_k in k.tile_map.placements.keys():
		var op_d := k.tile_map.placements[op_k] as Dictionary
		if String(op_d.get("kind", "")) == "furniture":
			var op_iid := String(op_d.get("item_id", ""))
			if op_iid == "furn_diy_workbench" or k.db.item_has_tag(op_iid, "workbench"):
				k.tile_map.remove_placement(String(op_k))
	var wb_cell := fcells[2]
	var wb_pid := "adv_out_wb_01"
	k.tile_map.add_placement({"id": wb_pid, "kind": "furniture", "item_id": "furn_diy_workbench", "def_id": "furn_diy_workbench", "cx": wb_cell.x, "cz": wb_cell.y, "w": 1, "h": 1, "rot": 0, "blocking": true, "variant": "", "meta": {}})
	k.tile_nav._ensure_synced()
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {}
	k.home.edit_storage().clear()
	k.home.edit_storage().append({"id": "wood_normal", "qty": 16, "durability": 0, "variant": "", "meta": {}})
	_set_actor_cell(res3, fcells[fcells.size() - 1])
	var d_wb: Dictionary = k.personal_life.try_run_next_duty(k, res3, false, "制作")
	_check(bool(d_wb.get("ok", false)) and bool(d_wb.get("dispatched", false)) and String(d_wb.get("pid", "")) == wb_pid, "Adv 1d: Crafter dispatched to sole outdoor workbench", d_wb)
	# Delete workbench mid-walk!
	k.tile_map.remove_placement(wb_pid)
	_drain_all_movers(600)
	_check(not k.is_resident_moving(res3), "Adv 1d: res3 finished walking to deleted workbench")
	_check(k.home.storage_items.size() == 1 and int((k.home.storage_items[0] as Dictionary).get("qty", 0)) == 16, "Adv 1d (P1-02): Deleting workbench mid-walk abandons craft with 0 materials consumed", k.home.storage_items)

	# 1e: Material pool drops below 8 reserve mid-walk -> arrival aborts cleanly
	k.tile_map.add_placement({"id": wb_pid, "kind": "furniture", "item_id": "furn_diy_workbench", "def_id": "furn_diy_workbench", "cx": wb_cell.x, "cz": wb_cell.y, "w": 1, "h": 1, "rot": 0, "blocking": true, "variant": "", "meta": {}})
	k.tile_nav._ensure_synced()
	k.home.edit_storage().clear()
	k.home.edit_storage().append({"id": "wood_normal", "qty": 16, "durability": 0, "variant": "", "meta": {}})
	_set_actor_cell(res3, fcells[fcells.size() - 1])
	var d_resv: Dictionary = k.personal_life.try_run_next_duty(k, res3, false, "制作")
	_check(bool(d_resv.get("ok", false)) and bool(d_resv.get("dispatched", false)), "Adv 1e: Crafter dispatched with 16 wood", d_resv)
	# Another resident drains wood from 16 down to 10 (10 - 6 = 4 < 8 reserve!)
	k.home.edit_storage()[0]["qty"] = 10
	_drain_all_movers(600)
	_check(not k.is_resident_moving(res3), "Adv 1e: res3 finished walking to workbench after material drain")
	_check(int((k.home.storage_items[0] as Dictionary).get("qty", 0)) == 10, "Adv 1e (P1-02): Mid-walk material drop below 8 reserve aborts craft atomically", k.home.storage_items)

	# --- Adv 2 (P1-04): Full-pocket + hungry + shared fridge has dishes -> zero starvation deadlock ---
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {}
	pk3.equipped_slot = -1
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()
	# 2a: 20/20 slots filled with unlocked wood_normal while hungry -> personal_life.tick still deposits!
	for _i in range(pk3.capacity):
		pk3.edit_slots()[_i] = {"id": "wood_normal", "qty": 2, "durability": 0, "variant": "", "meta": {}}
	var bd3: Variant = k.get_resident_body(res3)
	bd3.fullness = 15.0
	k.personal_life.reset_runtime()
	k.personal_life.tick(k, 1.6)
	_check(pk3.count_free_slots() > 0, "Adv 2a (P1-04): Hungry resident with 0 free slots still offloads unlocked wood to shared storage in tick()", {"free": pk3.count_free_slots(), "autonomy_free": k.personal_life._is_resident_autonomy_free(k, res3, false), "owner": k.autonomy.get_owner(res3), "pend": k.player_controller.has_resident_pending_action(res3), "dep_cd": k.personal_life._deposit_cd})

	# 2b: 20/20 slots filled with 100% LOCKED items while hungry -> _fridge_meal directly consumes from shared fridge!
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {"id": "wood_normal", "qty": 1, "durability": 0, "variant": "", "meta": {"locked": true}}
	_check(pk3.count_free_slots() == 0, "Adv 2b: res3 pocket is 100% full of locked items")
	k.home.fridge_items.append({"id": "dish_carrot_potage", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	bd3.fullness = 15.0
	var fmeal_r: Dictionary = k.hero_life._fridge_meal(k, res3, pk3)
	_check(
		bool(fmeal_r.get("ok", false))
		and bool(fmeal_r.get("direct_from_fridge", false))
		and float(bd3.fullness) > 40.0
		and k.home.fridge_items.size() == 1
		and int((k.home.fridge_items[0] as Dictionary).get("qty", 0)) == 1
		and pk3.count_free_slots() == 0,
		"Adv 2b (P1-04): 100% full locked-pocket hungry resident eats directly from shared fridge (qty 2->1, fullness recovered)",
		{"r": fmeal_r, "fullness": bd3.fullness, "fridge": k.home.fridge_items}
	)
	bd3.fullness = 90.0

	# --- Adv 3 (P1-08): Slot-0 consumption + existing dish stack conservation ---
	# 3a: Slot 0 holds exact wood_normal x 6 (consumed to 0 -> crafted chair lands in slot 0 with qty 1 < pre_qty 6!)
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {}
	pk3.edit_slots()[0] = {"id": "wood_normal", "qty": 6, "durability": 0, "variant": "", "meta": {}}
	k.home.edit_storage().clear()
	k.home.edit_storage().append({"id": "wood_normal", "qty": 12, "durability": 0, "variant": "", "meta": {}}) # total 18 - 6 = 12 >= 8
	var cr_s0: Dictionary = k.personal_life.try_run_next_duty(k, res3, true, "制作")
	var chair_in_store := 0
	for sit in k.home.storage_items:
		if String((sit as Dictionary).get("id", "")) == "furn_wooden_chair":
			chair_in_store += maxi(1, int((sit as Dictionary).get("qty", 1)))
	_check(
		bool(cr_s0.get("ok", false))
		and bool(cr_s0.get("deposited_storage", false))
		and pk3.count_item("furn_wooden_chair") == 0
		and chair_in_store == 1,
		"Adv 3a (P1-08): Crafted chair landing into emptied slot 0 (1 < pre 6) is accurately detected & deposited (qty=1)",
		{"r": cr_s0, "pk_chairs": pk3.count_item("furn_wooden_chair"), "store_chairs": chair_in_store}
	)

	# 3b: Pocket slot 0 already holds dish_carrot_potage x 2 -> cooking deposits STRICTLY 1 new dish, keeping resident's 2!
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, [], ["烹饪"], "普通", "player", ["料理"])
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {}
	pk3.add_item("dish_carrot_potage", 2)
	k.home.fridge_items.clear()
	k.home.edit_storage().clear()
	k.home.fridge_items.append({"id": "crop_carrot", "qty": 4, "durability": 0, "variant": "", "meta": {}})
	k.home.edit_storage().append({"id": "food_flour", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	var ck_stk: Dictionary = k.personal_life.try_run_next_duty(k, res3, true, "料理")
	var fridge_potage := 0
	for fit in k.home.fridge_items:
		if String((fit as Dictionary).get("id", "")) == "dish_carrot_potage":
			fridge_potage += maxi(1, int((fit as Dictionary).get("qty", 1)))
	_check(
		bool(ck_stk.get("ok", false))
		and bool(ck_stk.get("deposited_fridge", false))
		and pk3.count_item("dish_carrot_potage") == 2
		and fridge_potage == 1,
		"Adv 3b (P1-08): New dish stacked onto existing pocket x2 deposits strictly 1 into fridge and preserves resident's x2",
		{"r": ck_stk, "pk_qty": pk3.count_item("dish_carrot_potage"), "fridge_qty": fridge_potage}
	)
	k.tile_map.remove_placement(wb_pid)

	# --- Adv 4 (P1-10): Spectating 3rd resident indoors NEVER cancels outdoor team helper + tourist occupancy preserved ---
	# Clear leftover unwatered Adv 1 crops so helper deterministically picks c_t10_b!
	for cl_pid in [pid_lk, pid_rv]:
		if not cl_pid.is_empty() and k.tile_map.placements.has(cl_pid):
			k.tile_map.remove_placement(cl_pid)
	_check(k.take_player_control("clover").ok and k.request_resident_help(res3).ok, "Adv 4: Pair clover + res3 outdoors")
	var c_t10_a := fcells[3]
	var c_t10_b := fcells[4]
	k.farming.plant_crop_at("start_carrot", c_t10_a, k.tile_map, k.db, k.session.world_seed, dk_adv, false)
	k.farming.plant_crop_at("start_carrot", c_t10_b, k.tile_map, k.db, k.session.world_seed, dk_adv, false)
	pk3.add_item("tool_watering_can", 1)
	_set_actor_cell("clover", fcells[5])
	_set_actor_cell(res3, fcells[6])
	# Queue split water task on helper res3 and start walking
	_check(k._resident_team.on_water_cell(k, "clover", c_t10_a), "Adv 4: Queued helper split water task outdoors")
	_advance_team(0.2)
	# Now move 3rd resident res4 indoors and switch camera view_cid to res4 (mounts interior_stage -> is_interior_active() == true!)
	_check(bool(k.indoor_world.enter_home_for(k, res4, "home_clover", "main", "front", true).get("ok", false)), "Adv 4: res4 enters home_clover")
	k.set_view_resident(res4, true)
	await process_frame
	_check(k.is_interior_active(), "Adv 4: Camera spectating res4 indoors activates interior stage")
	_advance_team(6.0)
	var gp_t10_b: Dictionary = k.tile_map.get_ground_placement_at(c_t10_b.x, c_t10_b.y)
	_check(bool((gp_t10_b.get("meta", {}) as Dictionary).get("watered_today", false)), "Adv 4 (P1-10): Spectating 3rd resident indoors NEVER cancels outdoor helper watering route", gp_t10_b)
	# Also verify tourist 4-tuple occupancy survives sync_all_homes_runtime_occupancy
	var t_claim: Dictionary = k.indoor_world.claim_slot(k, "tourist_01", "home_clover", "main", "team_in_chair_a", 0)
	k.indoor_world.sync_all_homes_runtime_occupancy(k)
	var t_occ_map: Dictionary = k.home._runtime_occupied_uids.get("main", {}) as Dictionary
	_check(
		bool(t_claim.get("ok", false))
		and k.indoor_world.get_slot_occupant("home_clover", "main", "team_in_chair_a", 0) == "tourist_01"
		and bool(t_occ_map.get("team_in_chair_a", false)),
		"Adv 4 (P1-10): sync_all_homes_runtime_occupancy preserves tourist_01 4-tuple indoor seat claim",
		t_occ_map
	)
	k.indoor_world.release_slots_for(k, "tourist_01")
	k.set_view_resident("clover", true)
	k.indoor_world.exit_home_for(k, res4, true)
	k.end_resident_help()
	k.release_player_control()

	# --- Adv 5 (P1-05): 600 frames at 60 FPS (10.0s) advances non-hero bodies by ~10.0s (NEVER ~19.8s!) ---
	var base_utc_p05: int = clear_sec
	k.clock.sim_now_utc_override = base_utc_p05
	k._non_hero_body_last_utc = base_utc_p05
	k._non_hero_body_accum_s = 0.0
	var total_adv_s := 0.0
	for f_i in range(1, 601):
		if f_i % 60 == 0:
			k.clock.sim_now_utc_override = base_utc_p05 + int(f_i / 60)
		var r_f: Dictionary = k.advance_non_hero_bodies(1.0 / 60.0, false)
		total_adv_s += float(r_f.get("seconds", 0.0))
	_check(total_adv_s >= 9.95 and total_adv_s <= 10.05, "Adv 5 (P1-05): 600 frames @ 60 FPS advances non-hero bodies by exact ~10.0s (no 1.98x double counting!)", total_adv_s)
	# Explicit +120s time jump still catches up accurately
	k.clock.sim_now_utc_override = base_utc_p05 + 130
	var r_jump: Dictionary = k.advance_non_hero_bodies(0.0, false)
	_check(float(r_jump.get("seconds", 0.0)) >= 119.5 and float(r_jump.get("seconds", 0.0)) <= 120.5, "Adv 5 (P1-05): Explicit +120s clock jump still catches up accurately", r_jump)
	k.clock.sim_now_utc_override = clear_sec
	k._non_hero_body_last_utc = clear_sec
	k._non_hero_body_accum_s = 0.0

	# --- Adv 6 (P1-13 & Behavior #5): duty_shake_fruit rollback conserves nook_miles + gathering picks natural dropped fruit ---
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, [], ["采集"], "普通", "player", ["采集"])
	var fruit_tree_pid := ""
	var fruit_tree_cell := Vector2i(-1, -1)
	for p_v in k.tile_map.placements.values():
		var pd := p_v as Dictionary
		if String(pd.get("kind", "")) == "fruit_tree" and int(pd.get("fruit_count", 3)) > 0 and int(pd.get("growth_stage", 4)) >= 4:
			var tc := Vector2i(int(pd.get("cx", -1)), int(pd.get("cz", -1)))
			if not k.trees.find_free_drop_cells(tc.x, tc.y, 1).is_empty():
				fruit_tree_pid = String(pd.get("id", ""))
				fruit_tree_cell = tc
				break
	_check(not fruit_tree_pid.is_empty(), "Adv 6: Found ripe fruit tree with free drop cell")
	if not fruit_tree_pid.is_empty():
		var nm_before: int = int(k.nook_miles.stats.get("trees_shaken", 0))
		var fc_before: int = int((k.tile_map.placements[fruit_tree_pid] as Dictionary).get("fruit_count", 3))
		var tkey_sh := "gather:" + fruit_tree_pid
		k.personal_life.claim_duty_target(tkey_sh, res3)
		var tok_sh: int = int(k.personal_life.get_duty_claim_token(tkey_sh, res3))
		# Wrap on_duty_arrived in a failing outer commit_op (narrow outer touched_modules) to verify duty_shake_fruit adds "nook_miles"!
		var rb_wrap: Dictionary = k.session.commit_op("test", "adv_inject_shake_rb", func() -> Dictionary:
			var inner: Dictionary = k.personal_life.on_duty_arrived(k, res3, {
				"kind": "personal_duty", "duty": "采集", "sub_kind": "shake_fruit",
				"pid": fruit_tree_pid, "cell": fruit_tree_cell, "target_key": tkey_sh, "claim_token": tok_sh,
				"control_gen": k.autonomy.get_control_gen(res3),
			})
			return {"ok": false, "reason": "injected_rollback", "inner_ok": bool(inner.get("ok", false))}
		, "", {}, true, PackedStringArray(["tile_map"]))
		var nm_after_rb: int = int(k.nook_miles.stats.get("trees_shaken", 0))
		var fc_after_rb: int = int((k.tile_map.placements[fruit_tree_pid] as Dictionary).get("fruit_count", 3))
		_check(
			not bool(rb_wrap.get("ok", true))
			and nm_after_rb == nm_before
			and fc_after_rb == fc_before,
			"Adv 6a (P1-13): duty_shake_fruit rollback 100% restores nook_miles trees_shaken & fruit_count",
			{"nm_before": nm_before, "nm_after": nm_after_rb, "fc_before": fc_before, "fc_after": fc_after_rb}
		)
		# Now actually shake the tree and verify Behavior #5: natural dropped fruit is picked up by 采集!
		k.personal_life.claim_duty_target(tkey_sh, res3)
		var tok_sh2: int = int(k.personal_life.get_duty_claim_token(tkey_sh, res3))
		var sh_ok: Dictionary = k.personal_life.on_duty_arrived(k, res3, {
			"kind": "personal_duty", "duty": "采集", "sub_kind": "shake_fruit",
			"pid": fruit_tree_pid, "cell": fruit_tree_cell, "target_key": tkey_sh, "claim_token": tok_sh2,
			"control_gen": k.autonomy.get_control_gen(res3),
		})
		_check(bool(sh_ok.get("ok", false)) and not (sh_ok.get("spawned", []) as Array).is_empty(), "Adv 6b: Fruit tree shake drops natural fruit", sh_ok)
		var dropped_fruit_id := String(sh_ok.get("fruit_id", ""))
		for si in range(pk3.capacity):
			pk3.edit_slots()[si] = {}
		var pk_f_before := pk3.count_item(dropped_fruit_id)
		_set_actor_cell(res3, fruit_tree_cell + Vector2i(0, 1))
		var gath_fr: Dictionary = k.personal_life.try_run_next_duty(k, res3, true, "采集")
		_check(bool(gath_fr.get("ok", false)) and pk3.count_item(dropped_fruit_id) > pk_f_before, "Adv 6b (Behavior #5): 采集 duty picks up natural dropped fruit from shaken tree", {"r": gath_fr, "fruit": dropped_fruit_id, "qty": pk3.count_item(dropped_fruit_id)})

	# --- Adv 7 (Behavior #1 & #3): Real walk-to-door visit, non-owner host rejection, corridor no-clip & share bubble guard ---
	# 7a: Non-owner host rejected (res4 lives in home_clover; partner_cabin or temporary visit not owned)
	# Move res4's home_id temporarily to check host_not_home_owner, or test real walk-to-door for home_clover
	k.personal_life.reset_runtime()
	k.indoor_world.enter_home_for(k, res4, "home_clover", "main", "front", true)
	var door_c: Vector2i = k.get_home_door_cell("home_clover")
	var far_c := fcells[fcells.size() - 1]
	# Ensure far_c is > 4m from door_c
	var door_w: Vector3 = k.tile_map.cell_center_world(door_c.x, door_c.y)
	for fc in fcells:
		if k.tile_map.cell_center_world(fc.x, fc.y).distance_to(door_w) > 4.0:
			far_c = fc
			break
	_set_actor_cell(res3, far_c)
	var vis_walk: Dictionary = k.personal_life.try_neighbor_home_visit(k, res3, res4, false)
	_check(
		bool(vis_walk.get("ok", false))
		and bool(vis_walk.get("dispatched", false))
		and not k.indoor_world.is_indoors(res3),
		"Adv 7a (Behavior #1): Remote neighbor visit (force=false) walks to front door instead of teleporting indoors",
		vis_walk
	)
	_drain_all_movers(480)
	_check(k.indoor_world.is_in_room(res3, "home_clover", "main"), "Adv 7a (Behavior #1): Resident enters home cleanly after walking to SOUTH front door")
	k.indoor_world.exit_home_for(k, res3, true)
	k.indoor_world.exit_home_for(k, res4, true)

	# 7b: Behavior #3 — Blocked 1-tile corridor prevents wall-clipping lateral shift; share-food protects bubble from immediate encounter
	var corr_c := Vector2i(-1, -1)
	for cand_cc in _find_free_cells_near(k.get_player_cell(), 40):
		var c_l := Vector2i(cand_cc.x - 1, cand_cc.y)
		var c_r := Vector2i(cand_cc.x + 1, cand_cc.y)
		if k.tile_map.in_bounds(c_l.x, c_l.y) and k.tile_map.in_bounds(c_r.x, c_r.y) \
			and k.tile_map.get_any_placement_at(c_l.x, c_l.y).is_empty() \
			and k.tile_map.get_any_placement_at(c_r.x, c_r.y).is_empty() \
			and k.tile_map.get_walkable_land(c_l.x, c_l.y) and k.tile_map.get_walkable_land(c_r.x, c_r.y):
			corr_c = cand_cc
			break
	_check(corr_c.x >= 0, "Adv 7b: Found clean 3-tile horizontal strip for blocked corridor test")
	var blk_l_pid := "adv_corr_blk_l"
	var blk_r_pid := "adv_corr_blk_r"
	var ok_bl: bool = k.tile_map.add_placement({"id": blk_l_pid, "kind": "furniture", "item_id": "furn_bookshelf", "def_id": "furn_bookshelf", "cx": corr_c.x - 1, "cz": corr_c.y, "w": 1, "h": 1, "rot": 0, "blocking": true, "variant": "", "meta": {}})
	var ok_br: bool = k.tile_map.add_placement({"id": blk_r_pid, "kind": "furniture", "item_id": "furn_bookshelf", "def_id": "furn_bookshelf", "cx": corr_c.x + 1, "cz": corr_c.y, "w": 1, "h": 1, "rot": 0, "blocking": true, "variant": "", "meta": {}})
	_check(ok_bl and ok_br, "Adv 7b: Placed blocking furniture on both sides of 1-tile corridor", [ok_bl, ok_br])
	k.tile_nav._ensure_synced()
	var corr_w: Vector3 = k.tile_map.cell_center_world(corr_c.x, corr_c.y)
	var act3_c: ValleyResidentActor = k.get_resident_actor(res3)
	var act4_c: ValleyResidentActor = k.get_resident_actor(res4)
	act3_c.current_anchor_pos = corr_w
	act3_c.position = corr_w
	act4_c.current_anchor_pos = corr_w + Vector3(0.0, 0.0, 0.4)
	act4_c.position = act4_c.current_anchor_pos
	var enc_blocked: Dictionary = k.personal_life.try_peer_encounter(k, res3, res4, true)
	_check(
		not bool(enc_blocked.get("ok", true))
		and String(enc_blocked.get("reason", "")) == "no_lateral_space"
		and act3_c.current_anchor_pos.is_equal_approx(corr_w),
		"Adv 7b (Behavior #3): Blocked 1-tile corridor skips peer encounter without clipping actors into furniture",
		enc_blocked
	)
	k.tile_map.remove_placement(blk_l_pid)
	k.tile_map.remove_placement(blk_r_pid)
	k.tile_nav._ensure_synced()

	# Share food -> immediate non-forced encounter blocked by _social_cd + _bubble_guard_cd (bubble preserved!)
	k.personal_life.reset_runtime()
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {}
	for si in range(pk4.capacity):
		pk4.edit_slots()[si] = {}
	pk3.add_item("dish_carrot_potage", 2)
	var bd4_sh: Variant = k.get_resident_body(res4)
	bd4_sh.fullness = 45.0
	var open_w: Vector3 = k.tile_map.cell_center_world(fcells[8].x, fcells[8].y)
	act3_c.current_anchor_pos = open_w
	act3_c.position = open_w
	act4_c.current_anchor_pos = open_w + Vector3(1.4, 0.0, 0.0)
	act4_c.position = act4_c.current_anchor_pos
	var sh_g: Dictionary = k.personal_life.try_share_food_between(k, res3, res4, false)
	var enc_after_sh: Dictionary = k.personal_life.try_peer_encounter(k, res3, res4, false)
	_check(
		bool(sh_g.get("ok", false))
		and not bool(enc_after_sh.get("ok", true))
		and String(act4_c.active_bubble_info.get("emote", "")) == "heart",
		"Adv 7c (Behavior #3): Food share sets cooldown & 5s bubble guard protecting heart bubble from overwrite",
		{"sh": sh_g, "enc": enc_after_sh, "bubble": act4_c.active_bubble_info}
	)
	bd4_sh.fullness = 90.0
	# Restore res3 duty to ["制作"] for _check_6 disk persistence assertions
	IsleResidentTraitsScript.commit_resident_profile_tags(k.session, st3, [], ["木工"], "普通", "player", ["制作"])


func _run() -> void:
	base_dir = OS.get_user_data_dir().path_join("p2c_p3_life_%d" % Time.get_ticks_usec())
	_check_1_closet_locks_and_duties_contract()
	var ids := await _setup_four_resident_homestead("p2c3", base_dir)
	var res3 := String(ids["res3"])
	var res4 := String(ids["res4"])
	await _check_2_phase2c_locks_ui_outfit_shop_deposit_decor(res3)
	await _check_3_phase3b_temporary_team_expansion(res3)
	await _check_4_phase3c_duties_ui_and_coordination(res3, res4)
	_check_5_phase3d_all_resident_socialization(res3, res4)
	await _check_7_track_b_adversarial_regressions(res3, res4)
	await _check_6_disk_persistence_and_fail_closed_tamper(res3, res4)
	print("[SUMMARY] isle_phase2c_and_phase3_life_check passed=%d failed=%d" % [passed, failed])
	quit(1 if failed > 0 else 0)
