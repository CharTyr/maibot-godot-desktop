extends SceneTree
## Phase 5 end-to-end regression & benchmark suite for `docs/archive/multi-resident-plan.md`
## ("5. 接回桌宠、MaiBot、海港和串门").
##
## Covers:
##   1. Phase 5A: 3-way decoupling (controlled_cid, pet_resident_id, maibot_companion.bound_resident_id),
##      API + UI click switching, outdoor & off-stage indoor Desktop Pet mirroring (reading book + sleeping),
##      MaiBot per-resident/per-slot isolation, desktop permission & confirm revocation, gateway permission
##      pruning across N residents, IsleMaiBotContext multi-resident + traveling vs. stay-behind facts,
##      and tri-res (1320x828 / 800x500 / 540x360) 16-CJK-char layout audits (>=12px, 0 overlap/overflow).
##   2. Phase 5B: Stay-behind main-island isolation for BOTH (Clover travels, C stays) AND (C travels, Clover
##      & Partner stay) during BOTH VISIT_HOME and Harbor (observe, walk, enter_home, go_room, sit, read_book,
##      set_rest, stand_up, leave_home, eat_meal, wear, manage_pocket, off-stage indoor look w/ 0.000m camera
##      delta, and strict rejection of travel/remote/outdoor-look verbs with 0 frames/mutations leaked).
##   3. Phase 5B: Single-settlement `owner_cid` ownership across Harbor escrow, peer gifts (regular/UGC/tabletop),
##      Guest Island shop_buy & home_op_req, control_cid switch, duplicate replays, pocket-full overflow into
##      the resident's OWN home (`home_000002`), and fresh IsleKernel reboot recovery.
##   4. Tabletop multi-resident identity, seat `control_gen` takeover continuity, stay-behind rejection,
##      and main-island invitable peer list.
##   5. Public snapshot privacy (0 private canary bytes across serialized & base64-decoded blobs, root < 2048B)
##      and secondary home exterior parity on guest install with 0 `_homes_ref` bleed & unchanged `can_enter`.
##   6. v8 -> v9 save migration (legacy escrow/pending without `owner_cid`), Web platform guards,
##      and deterministic 120-frame performance benchmark (2 res vs 3 res vs 3 res in separate multi-room homes).

const MainScript = preload("res://scripts/main_valley_v3.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleHomeSnapshotScript = preload("res://scripts/isle/social/isle_home_snapshot.gd")
const IsleDesktopPetModeScript = preload("res://scripts/isle/ui/isle_desktop_pet_mode.gd")
const IsleCabinUiScript = preload("res://scripts/isle/ui/isle_cabin_ui.gd")
const IsleMaiBotContextScript = preload("res://scripts/isle/agents/isle_maibot_context.gd")
const IsleMaiBotClientScript = preload("res://scripts/isle/agents/isle_maibot_client.gd")
const IsleTabletopStarterScript = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
const IsleTabletopSchemaScript = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const IsleTabletopWorldBridgeScript = preload("res://scripts/isle/tabletop/isle_tabletop_world_bridge.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const ValleyDesktopCapsScript = preload("res://scripts/valley_desktop_caps.gd")
const ValleyResidentActorScript = preload("res://scripts/valley_resident_actor.gd")
const MakerScript = preload("res://scripts/valley_character_maker.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

const LONG_CJK_NAME := "一二三四五六七八九十甲乙丙丁戊己" # 16 CJK chars
const PEER_FP := "hb_peer_phase5_test01"

var _pass: int = 0
var _fail: int = 0
var _temp_root: String = ""
var _sim_utc: int = 1781600400
var _req_seq: int = 0


class FakeMaiBotClient extends IsleMaiBotClientScript:
	var acks: Array[Dictionary] = []

	func is_ready() -> bool:
		return state == ConnState.READY and not connection_id.is_empty()

	func send_ack(cmd_id: String, result: Variant = null, error_text: String = "") -> bool:
		acks.append({"id": cmd_id, "result": result, "error": error_text})
		return true


class FakeOnlineHarborNet extends IsleHarborNetClient:
	var force_online: bool = false

	func is_connected_online() -> bool:
		return force_online or super.is_connected_online()


func _assert(cond: bool, msg: String, detail: Variant = null) -> void:
	if cond:
		_pass += 1
		print("[PASS] ", msg)
	else:
		_fail += 1
		if detail != null:
			push_error("[FAIL] %s | detail=%s" % [msg, str(detail)])
		else:
			push_error("[FAIL] " + msg)


func _initialize() -> void:
	call_deferred("_run")


func _cleanup_dir(path: String) -> void:
	if path.is_empty() or not DirAccess.dir_exists_absolute(path):
		return
	var da := DirAccess.open(path)
	if da == null:
		return
	da.list_dir_begin()
	var fn := da.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var full := path.path_join(fn)
			if da.current_is_dir():
				_cleanup_dir(full)
			else:
				DirAccess.remove_absolute(full)
		fn = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(path)


func _sample_recipe(seed_i: int) -> Dictionary:
	return MakerScript.read_recipe(MakerScript.from_seed(seed_i, true))


func _click_left(pos: Vector2) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = pos
	return ev


func _mount_game_and_boot(save_dir: String, slot_id: String, seed_val: int = 20260505) -> Dictionary:
	var game: Control = MainScript.new()
	game.name = "MainValleyV3_P5_" + slot_id
	root.add_child(game)
	await process_frame
	var boot_res: Dictionary = game.boot_isle_kernel(
		PackedStringArray([
			"--isle",
			"--isle-slot=%s" % slot_id,
			"--isle-seed=%d" % seed_val,
			"--isle-sim-utc=%d" % _sim_utc,
			"--no-startup-save-select",
			"--no-resident-gateway",
		]),
		save_dir
	)
	await process_frame
	var k: IsleKernel = game.isle_kernel as IsleKernel
	if k != null:
		k.set_process(false)
		if k.player_controller != null:
			k.player_controller.set_process(false)
	return {"game": game, "k": k, "boot": boot_res}


func _teardown_game(game: Control) -> void:
	if game != null and is_instance_valid(game):
		var k: Node = game.get("isle_kernel")
		if k != null and is_instance_valid(k):
			if k.get("resident_gateway") != null and k.resident_gateway.get("vision") != null:
				k.resident_gateway.vision.dispose_all()
			if k.has_method("shutdown_kernel"):
				k.call("shutdown_kernel")
		game.queue_free()
	await process_frame
	await process_frame


func _find_new_home_site(k: IsleKernel, initial_stage: int = 1) -> Vector2i:
	var bp0: Dictionary = IsleHouseBlueprintScript.default_blueprint_for_stage(initial_stage, "terracotta")
	var fw := 3 if initial_stage == 0 else int(bp0.get("footprint_w", 3))
	var fh := 3 if initial_stage == 0 else int(bp0.get("footprint_h", 3))
	var hero_cell := k.onboarding.player_tent_cell
	var best := Vector2i(-1, -1)
	var best_d := 999999
	for z in range(6, k.tile_map.HEIGHT - 8):
		for x in range(6, k.tile_map.WIDTH - 8):
			var ok_site := false
			if initial_stage == 0:
				ok_site = IsleOnboardingScript.can_pitch_tent_at(k.tile_map, x, z)
			else:
				var chk := IsleHouseBlueprintScript.check_outdoor_footprint_site(
					k.tile_map, x, z, -1, -1, 0, 0, fw, fh, true, bp0, ""
				)
				ok_site = bool(chk.get("ok", false))
			if ok_site:
				var d := absi(x - hero_cell.x) + absi(z - hero_cell.y)
				if d >= 7 and d < best_d:
					best_d = d
					best = Vector2i(x, z)
	return best


func _setup_tri_resident_two_home_world(k: IsleKernel) -> Dictionary:
	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("小满", "clover", "north", 0)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		var cb_r := k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		_assert(bool(cb_r.get("ok", false)), "Setup: place partner cabin", cb_r)
	var site1 := k._find_pitch_tent_site_near_player()
	if site1.x < 0:
		site1 = IsleOnboardingScript.find_starter_site(k.tile_map)
	_assert(site1.x >= 0 and k._do_pitch_tent(site1), "Setup: pitch hero starter tent")
	await physics_frame
	await physics_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)

	# Unlock island designer + Harbor Pass + upgrade home_clover to stage 3 (multi-room) + credit wallets
	k.session.commit_op("system", "p5_setup_unlock", func() -> Dictionary:
		k.island_eval.island_designer_unlocked = true
		if k.nook_stop != null and not k.nook_stop.redeemed_once.has("harbor_pass"):
			k.nook_stop.redeemed_once.append("harbor_pass")
		k.home.stage = 3
		if not k.home.rooms.has("back"):
			k.home.rooms["back"] = k.home._default_room_dict("back")
		k.home.renovation.current_blueprint = IsleHouseBlueprintScript.default_blueprint_for_stage(3, "terracotta", k.home.rooms)
		k.home.renovation.invalidate_cache()
		# Ensure home_clover main has bed + chair + bookshelf
		var h1_items: Array = k.home.rooms["main"]["items"]
		h1_items.append({"uid": "p5_h1_bed", "id": "furn_bed_wide", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {}})
		h1_items.append({"uid": "p5_h1_chair", "id": "furn_wooden_chair", "x2": 2, "z2": 2, "rot": 0, "variant": "", "meta": {}})
		h1_items.append({"uid": "p5_h1_shelf", "id": "furn_bookshelf", "x2": -2, "z2": 2, "rot": 0, "variant": "", "meta": {}})
		k.pockets.add_item("fruit_apple", 5)
		k.pockets.add_item("furn_wooden_chair", 2)
		k.wallet.credit_bells(50000, false)
		return {"ok": true}
	)
	# Ensure primary house placement reflects stage 3
	var h1_pid := k.home.find_own_placement_key(k.tile_map)
	if not h1_pid.is_empty():
		var h1_p: Dictionary = (k.tile_map.placements[h1_pid] as Dictionary).duplicate(true)
		h1_p["kind"] = "player_house"
		h1_p["house_stage"] = 3
		k.tile_map.update_placement(h1_pid, h1_p)

	# Create 3rd resident "res_000001" ("小星")
	var cr := k.create_resident("小星", _sample_recipe(505), "classic", "home_clover")
	_assert(bool(cr.get("ok", false)) and String(cr.get("char_id", "")) == "res_000001", "Setup: create 3rd resident res_000001 (小星)", cr)
	var cid3 := String(cr.get("char_id", "res_000001"))

	# Build 2nd player home ("home_000002", "星海二号屋") and move res_000001 into it
	var site2 := _find_new_home_site(k, 3)
	_assert(site2.x >= 0, "Setup: found valid site for 2nd home")
	var bh := k.build_new_home_op(site2, 3, cid3, "星海二号屋")
	_assert(bool(bh.get("ok", false)), "Setup: build 2nd home 星海二号屋 and move res_000001", bh)
	var hid2 := String(bh.get("home_id", ""))
	_assert(hid2 == "home_000002" or hid2.begins_with("home_"), "Setup: 2nd home id allocated (%s)" % hid2, bh)

	var h2: IsleHome = k.get_home_by_id(hid2)
	k.session.commit_op("system", "p5_setup_h2_and_c", func() -> Dictionary:
		if not h2.rooms.has("back"):
			h2.rooms["back"] = h2._default_room_dict("back")
		h2.roof_color = "slate_blue"
		h2.siding_style = "sage_clapboard"
		h2.door_style = "oak_teal"
		var h2_items: Array = h2.rooms["main"]["items"]
		h2_items.append({"uid": "p5_h2_bed", "id": "furn_bed_wide", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {}})
		h2_items.append({"uid": "p5_h2_chair", "id": "furn_wooden_chair", "x2": 2, "z2": 2, "rot": 0, "variant": "", "meta": {}})
		h2_items.append({"uid": "p5_h2_shelf", "id": "furn_bookshelf", "x2": -2, "z2": 2, "rot": 0, "variant": "", "meta": {}})
		var pk3 := k.get_resident_pockets(cid3)
		var wl3 := k.get_resident_wallet(cid3)
		var cl3 := k.get_resident_closet(cid3)
		pk3.add_item("tool_flimsy_rod", 1)
		pk3.add_item("fruit_apple", 4)
		pk3.add_item("furn_wooden_chair", 3)
		pk3.add_item("furn_wooden_table", 2)
		wl3.credit_bells(30000, false)
		wl3.credit_bells(12000, true)
		cl3.bootstrap_from_recipe(k.get_resident_recipe(cid3), true)
		cl3.grant_garment("hoodie_casual", 0)
		cl3.grant_garment("tee_stripe", 0)
		cl3.equip_garment("outfit", "hoodie_casual", 0)
		var cl1 := k.get_resident_closet("clover")
		cl1.bootstrap_from_recipe(k.get_resident_recipe("clover"), true)
		cl1.grant_garment("hoodie_casual", 0)
		cl1.grant_garment("tee_stripe", 0)
		return {"ok": true}
	)
	k.refresh_resident_closet_appearance(cid3)
	k._sync_main_island_npcs()
	await physics_frame
	return {"cid3": cid3, "hid2": hid2}


func _place_resident_near_cell(k: IsleKernel, cid: String, c: Vector2i) -> void:
	var tm := k.get_main_tile_map()
	var wp := tm.cell_center_world(c.x, c.y)
	if k.is_on_harbor() or k.is_visiting_home():
		var sb := k.get_stay_behind_actor(cid)
		if sb != null and is_instance_valid(sb):
			sb.position = wp
			sb.current_anchor_pos = wp
			return
	if cid == "clover":
		k.teleport_player_to_cell(c)
	else:
		var act := k.world_props.get_npc_actor(cid) if k.world_props != null else null
		if act != null and is_instance_valid(act):
			act.position = wp
			act.current_anchor_pos = wp


func _find_walkable_offset(tm: IsleTileMap, nav: IsleTileNav, origin: Vector2i, min_d: int = 2, max_d: int = 5) -> Vector2i:
	for dz in range(-max_d, max_d + 1):
		for dx in range(-max_d, max_d + 1):
			var d := absi(dx) + absi(dz)
			if d < min_d or d > max_d:
				continue
			var c := origin + Vector2i(dx, dz)
			if tm.in_bounds(c.x, c.y) and nav.is_walkable(c.x, c.y):
				var p := nav.find_path_cells(origin, c)
				if bool(p.get("ok", false)):
					return c
	return Vector2i(-1, -1)


func _ensure_gw_lease(gw: Node, cid: String) -> Dictionary:
	var cred: Dictionary = gw.issue_credential(cid) as Dictionary
	var tok := String(cred.get("token", ""))
	var cd := {"id": 8000 + absi(cid.hash()) % 900}
	var auth_r: Dictionary = gw._handle_authenticate(cd, {"char_id": cid, "token": tok, "lease_ttl_ms": 60000}, Time.get_ticks_msec()) as Dictionary
	_assert(bool(auth_r.get("ok", false)), "Gateway auth+lease for %s" % cid, auth_r)
	return cd


func _gw_submit(gw: Node, cd: Dictionary, cid: String, verb: String, args: Dictionary, req_id: String = "") -> Dictionary:
	_req_seq += 1
	var params := {
		"request_id": req_id if not req_id.is_empty() else ("p5_req_%d_%s" % [_req_seq, verb]),
		"verb": verb,
		"args": args,
		"epoch": gw.get_world_epoch(),
		"control_gen": gw._get_resident_control_gen(cid),
		"lease_id": String(cd.get("lease_id", "")),
	}
	return gw._handle_action_submit(cd, cid, params, Time.get_ticks_msec()) as Dictionary


func _run() -> void:
	_temp_root = OS.get_temp_dir().path_join("mv_p5_check_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_temp_root)

	print("=== Phase 5A: 3-Way Decoupling, Desktop Pet Mirroring, MaiBot Isolation & Tri-Res UI ===")
	await _test_phase5a()

	print("=== Phase 5B-1: Stay-Behind Main-Island Isolation (VISIT_HOME & Harbor, Both Directions) ===")
	await _test_phase5b_stay_behind()

	print("=== Phase 5B-2: Single-Settlement owner_cid Across Reconnect, Control Switch & Boot Recovery ===")
	await _test_phase5b_ownership_settlement()

	print("=== Phase 5B-3: Tabletop Seat & control_gen Continuity ===")
	await _test_phase5b_tabletop()

	print("=== Phase 5B-4: Public Snapshot Privacy & Multi-Home Exterior Parity ===")
	await _test_phase5b_snapshot_privacy_and_exteriors()

	print("=== Phase 5C: v8->v9 Migration, Web Guards & Deterministic Performance Benchmark ===")
	await _test_migration_web_and_benchmark()

	print("=== Phase 5D: Round 1 Adversarial Regression Suite (All 18 Findings: P0-1..P3-2) ===")
	await _check_round1_adversarial_regressions()

	print("=== Phase 5E: Round 2 Adversarial Regression Suite (All 6 Findings: R2-P1-1..R2-P2-2) ===")
	await _check_round2_adversarial_regressions()

	print("=== Phase 5F: Round 3 Adversarial Regression Suite (R3-P2-1 & R3-P3-1) ===")
	await _check_round3_adversarial_regressions()

	_cleanup_dir(_temp_root)
	print("ISLE_MULTI_RESIDENT_PHASE5_CHECK pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


# =============================================================================
# 1. PHASE 5A: 3-Way Decoupling, Desktop Pet Mirroring, MaiBot & Tri-Res UI
# =============================================================================
func _test_phase5a() -> void:
	var save_dir := _temp_root.path_join("p5a")
	var env1 := await _mount_game_and_boot(save_dir, "slot_1", 20260501)
	var game: Control = env1["game"] as Control
	var k: IsleKernel = env1["k"] as IsleKernel
	_assert(bool((env1["boot"] as Dictionary).get("ok", false)), "5A.0 Booted isolated slot_1", env1["boot"])
	var setup := await _setup_tri_resident_two_home_world(k)
	var cid3 := String(setup["cid3"])
	var hid2 := String(setup["hid2"])

	var pet: IsleDesktopPetMode = k.desktop_pet_mode
	var comp: IsleMaiBotCompanion = k.maibot_companion
	var gw: Node = k.resident_gateway
	pet.allow_headless_sim_for_test = true
	comp.platform_caps_override = {"screen_capture_supported": true, "applications_supported": true}

	# Invalid resident rejected by enter_mode / set_pet_resident
	var bad_ent := k.enter_desktop_pet_mode("ghost_999")
	_assert(not bool(bad_ent.get("ok", true)) and String(bad_ent.get("reason", "")) == "unknown_resident", "5A.1 enter_desktop_pet_mode rejects unknown_resident", bad_ent)

	# Bind 3 distinct residents simultaneously: controlled="clover", pet="res_000001", maibot="starter_uchi"
	k.take_player_control("clover")
	comp.set_bound_resident("starter_uchi")
	var ent_ok := k.enter_desktop_pet_mode(cid3)
	_assert(bool(ent_ok.get("ok", false)) and pet.is_active, "5A.2 Entered Desktop Pet Mode targeting res_000001", ent_ok)
	_assert(
		k.controlled_cid == "clover" and pet.pet_resident_id == cid3 and comp.bound_resident_id == "starter_uchi",
		"5A.3 Simultaneous 3-way binding active (controlled=clover, pet=res_000001, maibot=starter_uchi)",
		[k.controlled_cid, pet.pet_resident_id, comp.bound_resident_id]
	)
	var dbg_pet := pet.get_debug_snapshot()
	_assert(
		String(dbg_pet.get("pet_resident_id", "")) == cid3
		and String(dbg_pet.get("pet_resident_name", "")) == "小星"
		and pet._mirror_actor != null
		and pet._mirror_actor.char_id == cid3,
		"5A.4 Desktop Pet debug snapshot & mirror actor bound to res_000001 (小星)",
		dbg_pet
	)

	# 3-way decoupling via API: changing each one NEVER mutates either of the other two!
	k.take_player_control("starter_uchi")
	_assert(pet.pet_resident_id == cid3 and comp.bound_resident_id == "starter_uchi", "5A.5a Changing controlled_cid leaves pet_resident_id and bound_resident_id unchanged")
	k.take_player_control("clover")
	pet.cycle_pet_resident(1)
	_assert(pet.pet_resident_id == "clover" and k.controlled_cid == "clover" and comp.bound_resident_id == "starter_uchi", "5A.5b cycle_pet_resident leaves controlled_cid and bound_resident_id unchanged")
	pet.set_pet_resident(cid3)
	comp.set_bound_resident("clover")
	_assert(comp.bound_resident_id == "clover" and k.controlled_cid == "clover" and pet.pet_resident_id == cid3, "5A.5c set_bound_resident leaves controlled_cid and pet_resident_id unchanged")
	comp.set_bound_resident("starter_uchi")

	# 3-way decoupling via UI clicks:
	# (a) Desktop Pet right-click context menu "cycle_pet_resident"
	pet._menu_open = true
	pet._build_context_menu_layout()
	var menu_items: Array[Dictionary] = pet._menu_items_ui
	var has_cycle_item := menu_items.any(func(it): return String((it as Dictionary).get("id", "")) == "cycle_pet_resident")
	_assert(has_cycle_item, "5A.6a Desktop Pet right-click menu exposes cycle_pet_resident when >1 playable residents")
	var pre_pet_ui := pet.pet_resident_id
	pet._execute_menu_action("cycle_pet_resident")
	_assert(
		pet.pet_resident_id != pre_pet_ui and k.controlled_cid == "clover" and comp.bound_resident_id == "starter_uchi",
		"5A.6b Clicking Desktop Pet menu cycle_pet_resident changes ONLY pet_resident_id"
	)
	pet.set_pet_resident(cid3)

	# (b) Desktop Pet chat drawer header `_chat_bind_rect_ui` click
	pet.open_chat_drawer()
	pet._compute_control_layout()
	_assert(pet._chat_bind_rect_ui.has_area(), "5A.6c Desktop Pet chat drawer header exposes _chat_bind_rect_ui")
	var pre_bind_drawer := comp.bound_resident_id
	pet._on_overlay_gui_input(_click_left(pet._chat_bind_rect_ui.get_center()))
	_assert(
		comp.bound_resident_id != pre_bind_drawer and pet.pet_resident_id == cid3 and k.controlled_cid == "clover",
		"5A.6d Clicking Desktop Pet chat drawer _chat_bind_rect_ui changes ONLY bound_resident_id",
		[pre_bind_drawer, comp.bound_resident_id, pet.pet_resident_id, k.controlled_cid]
	)
	pet.close_chat_drawer()

	# (c) IsleCompanionChatModal header `_bind_rect` click
	var chat_m: IsleCompanionChatModal = k.ui_root.companion_chat_modal
	chat_m.size = Vector2(1320.0, 828.0)
	chat_m.open_modal()
	chat_m._compute_layout()
	_assert(chat_m._bind_rect.has_area(), "5A.6e IsleCompanionChatModal exposes header _bind_rect")
	var pre_bind_chat := comp.bound_resident_id
	chat_m._gui_input(_click_left(chat_m._bind_rect.get_center()))
	_assert(
		comp.bound_resident_id != pre_bind_chat and pet.pet_resident_id == cid3 and k.controlled_cid == "clover",
		"5A.6f Clicking IsleCompanionChatModal _bind_rect changes ONLY bound_resident_id"
	)
	chat_m.close_modal()

	# (d) IsleSettingsModal MaiBot tab "mb_bind" click
	var set_m: IsleSettingsModal = k.ui_root.settings_modal
	set_m.size = Vector2(1320.0, 828.0)
	set_m.open_modal("maibot")
	set_m._compute_layout()
	_assert(set_m._mb_bind_rect.has_area(), "5A.6g IsleSettingsModal MaiBot tab exposes _mb_bind_rect")
	var pre_bind_set := comp.bound_resident_id
	set_m._handle_maibot_tab_click(set_m._mb_bind_rect.get_center())
	_assert(
		comp.bound_resident_id != pre_bind_set and pet.pet_resident_id == cid3 and k.controlled_cid == "clover",
		"5A.6h Clicking IsleSettingsModal mb_bind changes ONLY bound_resident_id"
	)
	set_m.close_modal()

	# Verify Desktop Pet outdoor mirroring of res_000001 (custom outfit + handheld fishing rod)
	var pk3 := k.get_resident_pockets(cid3)
	for si in range(pk3.capacity):
		if String(pk3.get_slot(si).get("id", "")) == "tool_flimsy_rod":
			pk3.equip_slot(si)
			break
	k.refresh_resident_closet_appearance(cid3)
	var out_act_3 := k.world_props.get_npc_actor(cid3)
	if out_act_3 != null:
		out_act_3.equip_handheld_prop(k.world_props.catalog, "fishing_rod_flimsy")
	pet.set_pet_resident(cid3)
	var src_out := pet._resolve_pet_source_actor()
	_assert(src_out != null and src_out.equipped_prop_id == "fishing_rod_flimsy", "5A.7a Desktop Pet outdoor source mirrors res_000001 handheld prop", src_out.equipped_prop_id if src_out != null else "null")

	# Verify Desktop Pet OFF-STAGE INDOOR mirroring of res_000001 inside home_000002 while camera stays outdoors on clover!
	k.take_player_control("clover")
	k.set_view_resident("clover", true)
	var h2_door := k.get_home_door_cell(hid2)
	_place_resident_near_cell(k, cid3, h2_door)
	var ent_h2 := k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	_assert(bool(ent_h2.get("ok", false)) and not k.is_interior_active() and k.indoor_world.is_in_home(cid3, hid2), "5A.7b res_000001 enters home_000002 off-stage while Clover remains outdoors", ent_h2)

	var rd_r := k.indoor_world.read_book_for(k, cid3, "p5_h2_shelf", "p5_h2_chair")
	_assert(bool(rd_r.get("ok", false)), "5A.7c Off-stage res_000001 starts reading book in home_000002", rd_r)
	var src_read := pet._resolve_pet_source_actor()
	_assert(
		src_read != null
		and src_read == pet._standby_source_actor
		and src_read.state == ValleyResidentActorScript.State.SITTING
		and src_read.active_activity_posture == "reading"
		and src_read.equipped_prop_id == "book",
		"5A.7d Desktop Pet mirrors off-stage indoor res_000001 reading book!",
		{"state": src_read.state if src_read != null else -1, "posture": src_read.active_activity_posture if src_read != null else "", "prop": src_read.equipped_prop_id if src_read != null else ""}
	)

	var slp_r := k.indoor_world.rest_for(k, cid3, "sleep", "p5_h2_bed", -1, "agent")
	_assert(bool(slp_r.get("ok", false)), "5A.7e Off-stage res_000001 sleeps on bed in home_000002", slp_r)
	var src_sleep := pet._resolve_pet_source_actor()
	_assert(
		src_sleep != null
		and src_sleep.state == ValleyResidentActorScript.State.SITTING
		and src_sleep.active_activity_posture == "napping"
		and bool(src_sleep.get_meta("resting_on_bed", false))
		and src_sleep.equipped_prop_id == "",
		"5A.7f Desktop Pet mirrors off-stage indoor res_000001 sleeping on bed!",
		{"posture": src_sleep.active_activity_posture if src_sleep != null else "", "bed": src_sleep.get_meta("resting_on_bed", false) if src_sleep != null else false}
	)

	# Verify MaiBot THINKING/TALKING & click notifications are strictly gated on bound_resident_id == pet_resident_id
	comp.set_bound_resident("clover")
	pet.set_pet_resident(cid3)
	_assert(not pet._is_companion_bound_to_pet(), "5A.8a _is_companion_bound_to_pet() false when bound=clover and pet=res_000001")
	comp.set_bound_resident(cid3)
	_assert(pet._is_companion_bound_to_pet(), "5A.8b _is_companion_bound_to_pet() true when bound==pet==res_000001")

	# Verify IsleMaiBotContext.build_snapshot for res_000001 (sleeping in 星海二号屋, then awake & reading)
	var snap_sleep: Dictionary = IsleMaiBotContextScript.build_snapshot(k, cid3)
	var snap_hdr: String = IsleMaiBotContextScript.format_context_header(snap_sleep)
	var loc_sleep := IsleMaiBotContextScript._describe_location(k, cid3)
	var act_sleep := IsleMaiBotContextScript._describe_activity(k, cid3)
	_assert(
		String(snap_sleep.get("resident_name", "")) == "小星"
		and loc_sleep.contains("星海二号屋")
		and act_sleep.contains("睡觉")
		and int(snap_sleep.get("bells", 0)) == 42000
		and snap_hdr.contains("小星"),
		"5A.9a IsleMaiBotContext reports res_000001 name, 星海二号屋, sleeping activity & pocket+bank bells (42000)",
		{"loc": loc_sleep, "act": act_sleep, "snap": snap_sleep}
	)
	k.wake_resident(cid3, "test")
	k.indoor_world.exit_home_for(k, cid3, true)

	# Verify MaiBot per-resident profile isolation, draft/permission/confirm revocation & N-resident gateway perm pruning
	comp.platform_caps_override = {"screen_capture_supported": true, "applications_supported": true}
	comp.set_bound_resident("clover")
	comp.signed_in = true
	comp.selected_bot_id = "11111111111111111111111111111111"
	comp.set_share_game_facts(true)
	comp.set_allow_game_actions(true)
	var sr_cl := comp.set_desktop_screen_read(true)
	var ar_cl := comp.set_desktop_app_read(true)
	_assert(bool(sr_cl.get("ok", false)) and bool(ar_cl.get("ok", false)), "5A.10_pre Enabled desktop screen/app read on clover", [sr_cl, ar_cl])
	comp._messages.append({"id": "m_cl_1", "who": "user", "text": "给小满的悄悄话", "timestamp_unix": 1000, "pending": false})
	comp._pending_drafts["draft_1"] = {"draft_id": "draft_1", "text": "未完成草稿"}
	comp._pending_desktop_confirm = {"kind": "screen", "cmd_id": "cmd_c1"}
	comp._save_resident_profile()
	comp._sync_gateway_permissions()
	_assert(
		bool(gw.get_companion_permissions("clover").get("allow_observe", false))
		and not bool(gw.get_companion_permissions("starter_uchi").get("allow_observe", true))
		and not bool(gw.get_companion_permissions(cid3).get("allow_observe", true)),
		"5A.10a Gateway permissions enabled ONLY on bound_resident_id=clover (cleared on starter_uchi & res_000001)"
	)

	comp.set_bound_resident(cid3)
	_assert(
		comp.get_messages().is_empty()
		and comp._pending_drafts.is_empty()
		and not comp.desktop_screen_read
		and not comp.desktop_app_read
		and comp._pending_desktop_confirm.is_empty(),
		"5A.10b Switching bound_resident_id to res_000001 isolates messages, clears drafts, revokes desktop screen/app & confirm!"
	)
	comp.signed_in = true
	comp.selected_bot_id = "22222222222222222222222222222222"
	comp.set_share_game_facts(true)
	comp.set_allow_game_actions(true)
	comp._messages.append({"id": "m_c3_1", "who": "user", "text": "给小星的专属消息", "timestamp_unix": 1001, "pending": false})
	comp._save_resident_profile()
	comp._sync_gateway_permissions()
	_assert(
		bool(gw.get_companion_permissions(cid3).get("allow_observe", false))
		and not bool(gw.get_companion_permissions("clover").get("allow_observe", true))
		and not bool(gw.get_companion_permissions("starter_uchi").get("allow_observe", true)),
		"5A.10c Gateway permissions shifted strictly to res_000001 (clover & starter_uchi cleared!)"
	)
	# Switch back to clover -> recovers clover's isolated message without seeing res_000001's message
	comp.set_bound_resident("clover")
	var clover_msgs := comp.get_messages()
	_assert(
		clover_msgs.size() == 1 and String(clover_msgs[0].get("text", "")) == "给小满的悄悄话",
		"5A.10d Switching back to clover restores clover's isolated history cleanly",
		clover_msgs
	)
	# Verify per-resident profile files exist on disk under slot_1
	var p_clover := comp._storage_path_for("clover")
	var p_c3 := comp._storage_path_for(cid3)
	_assert(FileAccess.file_exists(p_clover) and FileAccess.file_exists(p_c3) and p_clover != p_c3, "5A.10e Separate per-resident profile files exist on disk")
	comp.platform_caps_override = {}

	# Tri-res UI layout audits with 16-CJK-char resident name across 1320x828, 800x500, 540x360!
	k.residents.get_resident(cid3).display_name = LONG_CJK_NAME
	pet.set_pet_resident(cid3)
	comp.set_bound_resident(cid3)
	for res_sz in [Vector2(1320, 828), Vector2(800, 500), Vector2(540, 360)]:
		chat_m.size = res_sz
		chat_m.open_modal()
		chat_m._compute_layout()
		var ca := chat_m.get_layout_audit()
		_assert(
			bool(ca.get("ok", false))
			and int(ca.get("internal_overlaps", -1)) == 0
			and int(ca.get("overflow", -1)) == 0
			and chat_m._bind_rect.has_area(),
			"5A.11a IsleCompanionChatModal clean at %dx%d with 16-CJK name" % [int(res_sz.x), int(res_sz.y)],
			ca
		)
		chat_m.close_modal()

		set_m.size = res_sz
		set_m.open_modal("maibot")
		set_m._compute_layout()
		var sa := set_m.get_layout_audit()
		_assert(
			bool(sa.get("ok", false))
			and int(sa.get("internal_overlaps", -1)) == 0
			and int(sa.get("overflow_count", -1)) == 0,
			"5A.11b IsleSettingsModal MaiBot tab clean at %dx%d with 16-CJK name" % [int(res_sz.x), int(res_sz.y)],
			sa
		)
		set_m.close_modal()

	pet._menu_open = true
	pet.open_chat_drawer()
	pet._compute_control_layout()
	pet._build_context_menu_layout()
	var pa := pet.get_layout_audit()
	var cb_r: Rect2 = pa.get("chat_bind_rect", Rect2()) as Rect2
	_assert(
		bool(pa.get("ok", false))
		and int(pa.get("internal_overlaps", -1)) == 0
		and int(pa.get("overflow", -1)) == 0
		and cb_r.has_area(),
		"5A.11c IsleDesktopPetMode menu & chat drawer audit clean (>=12px, 0 overlap/overflow, 16-CJK name)",
		pa
	)
	pet.close_chat_drawer()
	pet._menu_open = false
	pet.exit_mode()

	# Save-slot isolation: boot slot_2 on SAME save_dir -> comp falls back to "clover" with clean empty history!
	await _teardown_game(game)
	var env2 := await _mount_game_and_boot(save_dir, "slot_2", 20260502)
	var game2: Control = env2["game"] as Control
	var k2: IsleKernel = env2["k"] as IsleKernel
	k2.ui_root.onboarding_ui.chosen_lake = false
	k2._on_checkin_completed("新岛主", "clover", "north", 0)
	k2.ui_root.dialogue.close_dialogue()
	_assert(
		k2.maibot_companion.bound_resident_id == "clover"
		and k2.maibot_companion.get_messages().is_empty()
		and not k2.maibot_companion.desktop_screen_read
		and k2.desktop_pet_mode.pet_resident_id == "clover",
		"5A.12 Save slot_2 cleanly isolates MaiBot & Desktop Pet (falls back to clover, 0 slot_1 bleed)"
	)
	await _teardown_game(game2)


# =============================================================================
# 2. PHASE 5B-1: Stay-Behind Main-Island Isolation (VISIT_HOME & Harbor)
# =============================================================================
func _test_phase5b_stay_behind() -> void:
	var save_dir := _temp_root.path_join("p5b_stay")
	var env := await _mount_game_and_boot(save_dir, "slot_1", 20260510)
	var game: Control = env["game"] as Control
	var k: IsleKernel = env["k"] as IsleKernel
	var setup := await _setup_tri_resident_two_home_world(k)
	var cid3 := String(setup["cid3"])
	var hid2 := String(setup["hid2"])
	var gw: Node = k.resident_gateway
	var main_island_name := String(k.tile_map.island_name)
	var main_tm := k.tile_map

	# Prepare a distinct guest snapshot packet ("远方客岛") for VISIT_HOME testing!
	var orig_name := k.tile_map.island_name
	k.tile_map.island_name = "远方客岛"
	var guest_packet := IsleHomeSnapshotScript.pack(k)
	k.tile_map.island_name = orig_name
	var guest_view := IsleHomeSnapshotScript.decode(guest_packet.manifest, guest_packet.blobs)
	_assert(not guest_view.is_empty(), "5B-1.0 Packed & decoded distinct guest snapshot (远方客岛)")

	# Acquire agent leases for clover & res_000001
	var cd_clover := _ensure_gw_lease(gw, "clover")
	var cd_c3 := _ensure_gw_lease(gw, cid3)

	# --- Direction A: Clover travels to Guest Island (VISIT_HOME), res_000001 stays on main island ---
	k.take_player_control("clover")
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.tier = "full"
	k.traveling_cid = "clover"
	k.harbor_net.current_room_id = "home-P5STAY1"
	k.harbor_net.record_sent_for_test = true
	k.harbor_net.sent_frames_log.clear()
	_assert(k.home_visit.scene.install(k, guest_view), "5B-1.1a Installed guest snapshot for Direction A (Clover travels, C stays)")
	k.home_visit.scene.bind_scene(k, true, true)
	var guest_tm_a := k.tile_map
	var guest_pl_before := guest_tm_a.placements.duplicate(true)
	var travel_actor_pos_before := k.player_actor.current_anchor_pos
	var cam_pos_before: Vector3 = (game.pixel_cam as Camera3D).global_position if game.pixel_cam != null else Vector3.ZERO

	# Control switch to stay-behind resident blocked during travel
	var sw_blk: Dictionary = k.take_player_control(cid3) as Dictionary
	_assert(not bool(sw_blk.get("ok", true)) and String(sw_blk.get("reason", "")) == "resident_control_unsupported_here" and k.controlled_cid == "clover", "5B-1.1b Switching controlled_cid to stay-behind resident blocked during VISIT_HOME", sw_blk)

	# Stay-behind C runs observe, walk, enter_home, go_room, sit, read_book, set_rest, stand_up, leave_home, eat_meal, wear, manage_pocket, off-stage look, and forbidden verbs!
	await _verify_stay_behind_suite(k, game, gw, cd_c3, cid3, hid2, main_island_name, "远方客岛", "5B-1A(Visit-C)")

	# Assert ZERO frames / ZERO guest map mutations / ZERO travel actor movement!
	_assert(k.harbor_net.sent_frames_log.is_empty(), "5B-1.1c Stay-behind C sent ZERO frames to harbor_net during VISIT_HOME", k.harbor_net.sent_frames_log)
	_assert(guest_tm_a.placements == guest_pl_before, "5B-1.1d Stay-behind C made ZERO mutations to guest tile_map")
	_assert(k.player_actor.current_anchor_pos.distance_to(travel_actor_pos_before) < 0.01, "5B-1.1e Stay-behind C walk did NOT move traveler player_actor")
	if game.pixel_cam != null:
		_assert(game.pixel_cam.global_position.distance_to(cam_pos_before) < 0.001, "5B-1.1f Stay-behind off-stage indoor look caused 0.000m travel camera delta!")

	# Record C's post-walk main-island cell before Clover returns
	var c3_sb_act := k.get_stay_behind_actor(cid3)
	var c3_pos_before_ret := c3_sb_act.current_anchor_pos if c3_sb_act != null else Vector3.ZERO
	k.home_visit.finish("结束串门")
	_assert(k.traveling_cid == "" and not k.is_visiting_home() and k.tile_map == main_tm, "5B-1.1g Clover returned cleanly from VISIT_HOME")
	var c3_main_after := k.world_props.get_npc_actor(cid3)
	_assert(
		c3_main_after != null and c3_main_after.current_anchor_pos.distance_to(c3_pos_before_ret) < 0.5,
		"5B-1.1h Stay-behind C's main-island position persisted intact after traveler returned!"
	)

	# --- Direction B: Non-hero res_000001 travels to Guest Island (VISIT_HOME), Clover & Partner stay on main island ---
	k.take_player_control(cid3)
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.tier = "full"
	k.traveling_cid = cid3
	k.controlled_cid = cid3
	k.view_cid = cid3
	k.harbor_net.current_room_id = "home-P5STAY2"
	k.harbor_net.record_sent_for_test = true
	k.harbor_net.sent_frames_log.clear()
	_assert(k.home_visit.scene.install(k, guest_view), "5B-1.2a Installed guest snapshot for Direction B (C travels, Clover stays)")
	k.home_visit.scene.bind_scene(k, true, true)
	k.bake_resident_appearance_onto_actor(k.player_actor, cid3)
	_assert(k.get_traveler_cid() == cid3 and k.is_traveling_resident(cid3) and not k.is_traveling_resident("clover"), "5B-1.2b Traveler pinned to res_000001; Clover is stay-behind")
	# Check IsleMaiBotContext reports Guest Island for traveler C and Main Island for stay-behind Clover!
	var ctx_trav := IsleMaiBotContextScript._describe_location(k, cid3)
	var ctx_sb_cl := IsleMaiBotContextScript._describe_location(k, "clover")
	_assert(ctx_trav.contains("做客") and not ctx_sb_cl.contains("做客") and not ctx_sb_cl.contains("海港"), "5B-1.2c MaiBotContext distinguishes traveling C (做客) vs stay-behind Clover (main island)", [ctx_trav, ctx_sb_cl])

	var travel_pos_b := k.player_actor.current_anchor_pos
	await _verify_stay_behind_suite(k, game, gw, cd_clover, "clover", "home_clover", main_island_name, "远方客岛", "5B-1B(Visit-Clover)")
	_assert(k.harbor_net.sent_frames_log.is_empty(), "5B-1.2d Stay-behind Clover sent ZERO frames to harbor_net during VISIT_HOME", k.harbor_net.sent_frames_log)
	_assert(k.player_actor.current_anchor_pos.distance_to(travel_pos_b) < 0.01, "5B-1.2e Stay-behind Clover walk did NOT move traveler C's player_actor!")
	var cl_sb_pos := k.get_stay_behind_actor("clover").current_anchor_pos if k.get_stay_behind_actor("clover") != null else Vector3.ZERO
	k.home_visit.finish("结束串门")
	_assert(
		k.traveling_cid == ""
		and k.controlled_cid == cid3
		and k.player_actor.current_anchor_pos.distance_to(cl_sb_pos) < 0.5,
		"5B-1.2f After C returns from VISIT_HOME: controlled_cid stays res_000001 & stay-behind Clover's main-island position restored cleanly!"
	)

	# --- Direction C & D: Harbor (`depart_to_harbor`) Both Directions ---
	# C: Clover departs to Harbor, res_000001 stays
	k.take_player_control("clover")
	k.harbor_net.record_sent_for_test = true
	k.harbor_net.sent_frames_log.clear()
	var dep_cl := k.depart_to_harbor(true, "clover")
	_assert(bool(dep_cl.get("ok", false)) and k.is_on_harbor() and k.get_traveler_cid() == "clover", "5B-1.3a Clover departs to Harbor", dep_cl)
	k.harbor_net.sent_frames_log.clear()
	var hb_pos_a := k.player_actor.current_anchor_pos
	await _verify_stay_behind_suite(k, game, gw, cd_c3, cid3, hid2, main_island_name, "海港", "5B-1C(Harbor-C)")
	_assert(k.harbor_net.sent_frames_log.is_empty(), "5B-1.3b Stay-behind C sent ZERO Harbor frames")
	_assert(k.player_actor.current_anchor_pos.distance_to(hb_pos_a) < 0.01, "5B-1.3c Stay-behind C did NOT move Clover on Harbor")
	k.return_from_harbor()

	# D: Non-hero res_000001 departs to Harbor (using controlled_cid default!), Clover stays
	k.take_player_control(cid3)
	var dep_c3 := k.depart_to_harbor(true)
	_assert(bool(dep_c3.get("ok", false)) and k.is_on_harbor() and k.get_traveler_cid() == cid3 and k.controlled_cid == cid3, "5B-1.4a Controlled res_000001 departs to Harbor with 0 explicit_cid", dep_c3)
	var prof_c3: Dictionary = k._build_harbor_self_profile()
	_assert(String(prof_c3.get("name", "")) == "小星", "5B-1.4b Harbor self profile emits traveling resident name (小星)", prof_c3)
	var ctx_hb_c3 := IsleMaiBotContextScript._describe_location(k, cid3)
	var ctx_hb_cl := IsleMaiBotContextScript._describe_location(k, "clover")
	_assert(ctx_hb_c3.contains("海港") and not ctx_hb_cl.contains("海港"), "5B-1.4c MaiBotContext reports 海港 for traveling C and main island for stay-behind Clover", [ctx_hb_c3, ctx_hb_cl])
	k.harbor_net.sent_frames_log.clear()
	var hb_pos_b := k.player_actor.current_anchor_pos
	await _verify_stay_behind_suite(k, game, gw, cd_clover, "clover", "home_clover", main_island_name, "海港", "5B-1D(Harbor-Clover)")
	_assert(k.harbor_net.sent_frames_log.is_empty(), "5B-1.4d Stay-behind Clover sent ZERO Harbor frames")
	_assert(k.player_actor.current_anchor_pos.distance_to(hb_pos_b) < 0.01, "5B-1.4e Stay-behind Clover did NOT move traveling C on Harbor")
	k.return_from_harbor()
	_assert(k.traveling_cid == "" and not k.is_on_harbor() and k.controlled_cid == cid3, "5B-1.4f res_000001 returned cleanly from Harbor")

	await _teardown_game(game)


func _verify_stay_behind_suite(
	k: IsleKernel,
	game: Control,
	gw: Node,
	cd: Dictionary,
	sb_cid: String,
	own_hid: String,
	main_island_name: String,
	away_name: String,
	tag: String
) -> void:
	# 1. self.observe -> main island, 0 guest/harbor leak
	var obs := gw._handle_observe(sb_cid) as Dictionary
	var isle_o: Dictionary = obs.get("isle", {}) as Dictionary
	_assert(
		bool(obs.get("ok", false))
		and String(isle_o.get("island_name", "")) == main_island_name
		and String(isle_o.get("island_name", "")) != away_name
		and not bool(isle_o.get("on_harbor", true))
		and bool(isle_o.get("stay_behind", false))
		and not isle_o.has("harbor")
		and not isle_o.has("home_visit"),
		"%s observe reports main island with 0 guest/harbor leak" % tag,
		{"island": isle_o.get("island_name", ""), "on_harbor": isle_o.get("on_harbor"), "sb": isle_o.get("stay_behind"), "has_hb": isle_o.has("harbor"), "has_hv": isle_o.has("home_visit")}
	)

	# 2. Outdoor look rejected with outdoor_look_unavailable_during_travel
	var lk_out := gw._handle_look(sb_cid, String(cd.get("lease_id", "")), {}) as Dictionary
	_assert(
		not bool(lk_out.get("ok", true)) and String(lk_out.get("reason", "")) == "outdoor_look_unavailable_during_travel",
		"%s outdoor look returns outdoor_look_unavailable_during_travel" % tag,
		lk_out
	)

	# 3. Walk on main island + step frames -> stay-behind actor moves on main map!
	var main_tm := k.get_main_tile_map()
	var main_nav := k.get_main_tile_nav()
	var door_c := k.get_home_door_cell(own_hid)
	_place_resident_near_cell(k, sb_cid, door_c)
	var dest_c := _find_walkable_offset(main_tm, main_nav, door_c, 2, 4)
	_assert(dest_c.x >= 0, "%s found walkable main-island walk target" % tag)
	var w_res := _gw_submit(gw, cd, sb_cid, "walk", {"cx": dest_c.x, "cz": dest_c.y})
	_assert(bool(w_res.get("ok", false)), "%s stay-behind walk accepted on main map" % tag, w_res)
	var sb_act := k.get_stay_behind_actor(sb_cid)
	var start_p := sb_act.current_anchor_pos if sb_act != null else Vector3.ZERO
	for _i in range(45):
		if k.player_controller != null:
			k.player_controller._process(1.0 / 30.0)
	var end_p := sb_act.current_anchor_pos if sb_act != null else Vector3.ZERO
	_assert(end_p.distance_to(start_p) > 0.5, "%s stay-behind actor moved on main map (%.2fm)" % [tag, end_p.distance_to(start_p)])
	var stop_r := _gw_submit(gw, cd, sb_cid, "stop", {})
	_assert(bool(stop_r.get("ok", false)), "%s stay-behind stop succeeds" % tag, stop_r)

	# 4. Enter own home, go_room, sit, read_book, off-stage indoor look (0.000m camera delta!), set_rest, stand_up, leave_home
	_place_resident_near_cell(k, sb_cid, door_c)
	var eh_r := _gw_submit(gw, cd, sb_cid, "enter_home", {"home_id": own_hid, "room_id": "main"})
	_assert(bool(eh_r.get("ok", false)) and k.indoor_world.is_in_home(sb_cid, own_hid) and not k.is_interior_active(), "%s enter_home enters off-stage without mounting travel stage" % tag, eh_r)

	var gr_r := _gw_submit(gw, cd, sb_cid, "go_room", {"room_id": "back"})
	_assert(bool(gr_r.get("ok", false)) and k.indoor_world.get_room_id(sb_cid) == "back", "%s go_room switches to back off-stage" % tag, gr_r)
	var gr_back := _gw_submit(gw, cd, sb_cid, "go_room", {"room_id": "main"})
	_assert(bool(gr_back.get("ok", false)) and k.indoor_world.get_room_id(sb_cid) == "main", "%s go_room returns to main" % tag, gr_back)

	var sit_r := _gw_submit(gw, cd, sb_cid, "sit", {})
	_assert(bool(sit_r.get("ok", false)), "%s sit off-stage succeeds" % tag, sit_r)

	var su_r := _gw_submit(gw, cd, sb_cid, "stand", {})
	_assert(bool(su_r.get("ok", false)), "%s stand off-stage succeeds" % tag, su_r)

	var rb_r := _gw_submit(gw, cd, sb_cid, "read_book", {})
	_assert(bool(rb_r.get("ok", false)), "%s read_book off-stage succeeds" % tag, rb_r)

	# Off-stage indoor look mode + isolated scene build (0.000m camera delta!)
	var cam_p0: Vector3 = (game.pixel_cam as Camera3D).global_position if game.pixel_cam != null else Vector3.ZERO
	var cap_m: Dictionary = gw.vision.describe_capture_mode(k, sb_cid)
	var cap_b: Dictionary = gw.vision.build_offstage_indoor_capture_scene(k, sb_cid, own_hid, "main")
	if bool(cap_b.get("ok", false)) and cap_b.get("root") is Node:
		(cap_b["root"] as Node).free()
	var cam_p1: Vector3 = (game.pixel_cam as Camera3D).global_position if game.pixel_cam != null else Vector3.ZERO
	_assert(
		String(cap_m.get("mode", "")) == "offstage_indoor"
		and bool(cap_b.get("ok", false))
		and cam_p0.distance_to(cam_p1) < 0.0001,
		"%s off-stage indoor look succeeds with 0.000m travel camera delta" % tag,
		cap_m
	)

	var rest_s := _gw_submit(gw, cd, sb_cid, "set_rest", {"mode": "sleep"})
	_assert(bool(rest_s.get("ok", false)), "%s set_rest(sleep) succeeds off-stage" % tag, rest_s)
	var rest_w := _gw_submit(gw, cd, sb_cid, "set_rest", {"mode": "awake"})
	_assert(bool(rest_w.get("ok", false)), "%s set_rest(awake) wakes cleanly" % tag, rest_w)

	var lh_r := _gw_submit(gw, cd, sb_cid, "leave_home", {})
	_assert(bool(lh_r.get("ok", false)) and not k.indoor_world.is_indoors(sb_cid), "%s leave_home returns to main outdoors" % tag, lh_r)

	# 5. eat_meal, wear, manage_pocket on main-island session
	var sb_bd := k.get_resident_body(sb_cid)
	sb_bd.fullness = 40.0
	var sb_pk := k.get_resident_pockets(sb_cid)
	var apple_slot := -1
	var apple_snap: Dictionary = {}
	for si in range(sb_pk.capacity):
		var it := sb_pk.get_slot(si)
		if String(it.get("id", "")) == "fruit_apple":
			apple_slot = si
			apple_snap = it.duplicate(true)
			break
	if apple_slot >= 0:
		var eat_r := _gw_submit(gw, cd, sb_cid, "eat_meal", {"slot": apple_slot, "item": apple_snap})
		_assert(bool(eat_r.get("ok", false)) and sb_bd.fullness > 40.0, "%s eat_meal commits on main session" % tag, eat_r)

	var wear_r := _gw_submit(gw, cd, sb_cid, "wear", {"part": "outfit", "garment_id": "tee_stripe", "dye": 0})
	_assert(bool(wear_r.get("ok", false)) and String(k.get_resident_closet(sb_cid).equipped.get("outfit", "")) == "tee_stripe", "%s wear commits on main session" % tag, wear_r)

	var pkt_r := _gw_submit(gw, cd, sb_cid, "manage_pocket", {"op": "sort"})
	_assert(bool(pkt_r.get("ok", false)), "%s manage_pocket(sort) commits on main session" % tag, pkt_r)

	# 6. Forbidden travel / remote verbs rejected cleanly!
	var r_shake := _gw_submit(gw, cd, sb_cid, "shake_tree", {})
	var r_buy := _gw_submit(gw, cd, sb_cid, "buy_display", {"item_id": "furn_wooden_chair", "stock_id": "fake"})
	var r_hchat: Dictionary = gw._handle_chat_send(cd, sb_cid, {"text": "hi", "harbor": true}, Time.get_ticks_msec()) as Dictionary
	var r_tt := _gw_submit(gw, cd, sb_cid, "tabletop", {"op": "open_table", "box_id": IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID})
	_assert(
		not bool(r_shake.get("ok", true)) and String(r_shake.get("reason", "")) == "unavailable_during_travel"
		and not bool(r_buy.get("ok", true)) and String(r_buy.get("reason", "")) == "unavailable_during_travel"
		and not bool(r_hchat.get("ok", true)) and String(r_hchat.get("reason", "")) == "not_at_harbor"
		and not bool(r_tt.get("ok", true)) and String(r_tt.get("reason", "")) == "not_traveling_resident",
		"%s forbidden/remote verbs strictly rejected" % tag,
		{"shake": r_shake, "buy": r_buy, "hchat": r_hchat, "tt": r_tt}
	)


# =============================================================================
# 3. PHASE 5B-2: Single-Settlement owner_cid Across Reconnect, Control Switch & Boot
# =============================================================================
func _test_phase5b_ownership_settlement() -> void:
	var save_dir := _temp_root.path_join("p5b_own")
	var env := await _mount_game_and_boot(save_dir, "slot_1", 20260520)
	var game: Control = env["game"] as Control
	var k: IsleKernel = env["k"] as IsleKernel
	var setup := await _setup_tri_resident_two_home_world(k)
	var cid3 := String(setup["cid3"])
	var hid2 := String(setup["hid2"])

	var pk1 := k.get_resident_pockets("clover")
	var pk3 := k.get_resident_pockets(cid3)
	var wl1 := k.get_resident_wallet("clover")
	var wl3 := k.get_resident_wallet(cid3)
	var h1 := k.get_home_by_id("home_clover")
	var h2 := k.get_home_by_id(hid2)

	# --- Part 1: Harbor Escrow + Peer Gifts (Regular, UGC, Tabletop) owned by res_000001 ---
	k.take_player_control(cid3)
	var dep := k.depart_to_harbor(true, cid3)
	_assert(bool(dep.get("ok", false)) and k.get_traveler_cid() == cid3, "5B-2.1 res_000001 departed to Harbor")
	# Global pointer invariant: k.pockets / k.wallet / k.closet / k.home NEVER swapped!
	_assert(k.pockets == pk1 and k.wallet == wl1 and k.closet == k.get_resident_closet("clover"), "5B-2.2 Global pointers k.pockets/k.wallet/k.closet NEVER swapped to non-Clover!")

	var cl_stool_0 := pk1.count_item("furn_wooden_chair")
	var c3_stool_0 := pk3.count_item("furn_wooden_chair")
	var c3_table_0 := pk3.count_item("furn_wooden_table")

	# Set HarborNet online-simulated so place/drop/claim record escrow & reservations cleanly
	var fake_net := FakeOnlineHarborNet.new()
	fake_net.force_online = true
	fake_net.net_state = IsleHarborNetClient.STATE_CONNECTED
	fake_net.current_room_id = "harbor-P5OWN"
	fake_net.record_sent_for_test = true
	var orig_net := k.harbor_net
	k.harbor_net = fake_net
	k.harbor_shared_items.net_client = fake_net
	k.harbor_identity.ensure_identity()
	var my_fp := String(k.harbor_identity.fp_id).strip_edges().to_lower()
	# Move traveler from pier onto Harbor Plaza meadow (a valid Harbor placement/drop zone!)
	var pc := Vector2i(56, 60)
	k.teleport_player_to_cell(pc)

	# Place furniture from res_000001's pocket
	var stool_slot := -1
	for si in range(pk3.capacity):
		if String(pk3.get_slot(si).get("id", "")) == "furn_wooden_chair":
			stool_slot = si
			break
	var pl_r: Dictionary = k.harbor_shared_items.place_furniture_from_pocket(stool_slot, pc, Vector2i(0, 1), Vector2i(-99999, -99999), 0, cid3) as Dictionary
	_assert(bool(pl_r.get("ok", false)) and pk3.count_item("furn_wooden_chair") == c3_stool_0 - 1 and pk1.count_item("furn_wooden_chair") == cl_stool_0, "5B-2.3 Harbor place_furniture deducts ONLY from res_000001", pl_r)

	# Drop gift from res_000001's pocket
	var tbl_slot := -1
	for si in range(pk3.capacity):
		if String(pk3.get_slot(si).get("id", "")) == "furn_wooden_table":
			tbl_slot = si
			break
	var dr_r: Dictionary = k.harbor_shared_items.drop_gift_from_pocket(tbl_slot, pc, Vector2i(1, 0), Vector2i(-99999, -99999), cid3) as Dictionary
	_assert(bool(dr_r.get("ok", false)) and pk3.count_item("furn_wooden_table") == c3_table_0 - 1, "5B-2.4 Harbor drop_gift deducts ONLY from res_000001", dr_r)

	# Verify harbor_escrow recorded owner_cid == res_000001 on both entries!
	var escrow_ok := k.nook_miles.harbor_escrow.size() >= 2
	for ee in k.nook_miles.harbor_escrow:
		if String((ee as Dictionary).get("owner_cid", "")) != cid3:
			escrow_ok = false
	_assert(escrow_ok, "5B-2.5 harbor_escrow records owner_cid=res_000001 on both placed & dropped items", k.nook_miles.harbor_escrow)

	# Claim 3 peer gifts while res_000001 is traveling:
	# (a) Regular peer gift ("fruit_peach")
	k.harbor_shared_items._ground_drops["drop_reg_1"] = {"drop_uid": "drop_reg_1", "owner_fp": PEER_FP, "owner_name": "旅人甲", "gx": pc.x, "gz": pc.y, "item_id": "fruit_peach", "qty": 1, "meta": {}}
	var cl_reg: Dictionary = k.harbor_shared_items.claim_ground_drop("drop_reg_1", pc, cid3) as Dictionary
	_assert(bool(cl_reg.get("ok", false)) and String(k.nook_miles.gift_owner_cids.get("drop_reg_1", "")) == cid3, "5B-2.6a Regular gift claim pins gift_owner_cids=res_000001", cl_reg)

	# (b) UGC peer gift (carryable UGC blueprint with pre-verified blueprint hash)
	var cat_ugc := k.world_props.catalog if k.world_props != null else null
	var ugc_val: Dictionary = IsleUgcValidatorScript.validate(cat_ugc, {
		"name": "海港小木鸭",
		"place": "surface",
		"fp": [1, 1],
		"tags": ["storage_decor"],
		"blueprint": {
			"default_seed": 77,
			"primitives": [
				{"kind": "chamfer_box", "pos": [0.0, 0.12, 0.0], "ramp": "wood_oak", "size": [0.36, 0.20, 0.30]},
			],
		},
	}) as Dictionary
	_assert(bool(ugc_val.get("ok", false)), "5B-2.6b Built valid UGC gift blueprint", ugc_val)
	var ugc_bp: Dictionary = ugc_val["bp"] as Dictionary
	var ugc_hash := String(ugc_val["bp_hash"])
	k.ugc_registry.write_blueprint_side_file(ugc_hash, ugc_bp)
	var ugc_reg := k.ugc_registry.register_validated_creation(ugc_val, "clover", k.clock.get_current_day_key())
	var ugc_iid := String(ugc_reg.get("item_id", ""))
	k.ugc_registry.publish_runtime_item(ugc_iid)
	k.harbor_shared_items._ground_drops["drop_ugc_1"] = {"drop_uid": "drop_ugc_1", "owner_fp": PEER_FP, "owner_name": "旅人乙", "gx": pc.x, "gz": pc.y, "item_id": ugc_iid, "qty": 1, "meta": {"bp_hash": ugc_hash}}
	var cl_ugc: Dictionary = k.harbor_shared_items.claim_ground_drop("drop_ugc_1", pc, cid3) as Dictionary
	_assert(bool(cl_ugc.get("ok", false)) and String(k.nook_miles.gift_owner_cids.get("drop_ugc_1", "")) == cid3, "5B-2.6c UGC gift claim pins gift_owner_cids=res_000001", cl_ugc)

	# (c) Tabletop box peer gift (bundled Tidebridge box!)
	var tb_pack: Dictionary = IsleTabletopStarterScript.load_tidebridge_packed() as Dictionary
	var tb_manifest: Dictionary = (tb_pack["manifest"] as Dictionary).duplicate(true)
	var tb_blobs: Dictionary = (tb_pack["blobs"] as Dictionary).duplicate(true)
	var tb_mhash := String(tb_pack["manifest_hash"])
	var tb_meta := {
		"tabletop_box_id": String(tb_manifest.get("box_id", "")),
		"box_version_hash": tb_mhash,
		"tabletop_box_ref": {
			"box_id": String(tb_manifest.get("box_id", "")),
			"title": String(tb_manifest.get("title", "潮桥")),
			"manifest_hash": tb_mhash,
			"blob_hashes": tb_blobs.keys(),
			"license": String(tb_manifest.get("license", "allow_remix")),
			"box_version": int(tb_manifest.get("box_version", 1)),
		},
	}
	k.harbor_shared_items._ground_drops["drop_tt_1"] = {"drop_uid": "drop_tt_1", "owner_fp": PEER_FP, "owner_name": "旅人丙", "gx": pc.x, "gz": pc.y, "item_id": "furn_wooden_chair", "qty": 1, "meta": tb_meta}
	var cl_tt: Dictionary = k.harbor_shared_items.claim_ground_drop("drop_tt_1", pc, cid3) as Dictionary
	_assert(bool(cl_tt.get("ok", false)) and String(k.nook_miles.gift_owner_cids.get("drop_tt_1", "")) == cid3, "5B-2.6d Tabletop gift claim pins gift_owner_cids=res_000001", cl_tt)

	# Return from Harbor -> switch controlled_cid to "clover" -> replay welcome/bye_ack/drop_claimed TWICE!
	fake_net.force_online = false
	fake_net.net_state = IsleHarborNetClient.STATE_OFFLINE
	k.return_from_harbor()
	k.take_player_control("clover")
	_assert(k.controlled_cid == "clover", "5B-2.7 Switched controlled_cid to clover on main island before settlement replays")

	var cl_peach_0 := pk1.count_item("fruit_peach")
	var c3_peach_0 := pk3.count_item("fruit_peach")
	var cl_ugc_0 := pk1.count_item(ugc_iid)
	var c3_ugc_0 := pk3.count_item(ugc_iid)

	# Replay bye_ack TWICE + welcome TWICE -> escrow refunds settle to res_000001 ONCE!
	k.harbor_shared_items.reconcile_against_bye_ack({"refunded_furn_uids": [], "refunded_drop_uids": []})
	k.harbor_shared_items.reconcile_against_bye_ack({"refunded_furn_uids": [], "refunded_drop_uids": []})
	k.harbor_shared_items.reconcile_against_welcome(false, [], [], [])
	k.harbor_shared_items.reconcile_against_welcome(false, [], [], [])
	_assert(
		pk3.count_item("furn_wooden_chair") == c3_stool_0
		and pk3.count_item("furn_wooden_table") == c3_table_0
		and pk1.count_item("furn_wooden_chair") == cl_stool_0
		and k.nook_miles.harbor_escrow.is_empty(),
		"5B-2.8 Duplicate bye_ack & welcome replays refunded Harbor escrow ONCE to res_000001 (0 to clover, 0 dupes!)",
		{"c3_stool": pk3.count_item("furn_wooden_chair"), "exp_stool": c3_stool_0, "c3_tbl": pk3.count_item("furn_wooden_table"), "exp_tbl": c3_table_0, "cl_stool": pk1.count_item("furn_wooden_chair")}
	)

	# Replay drop_claimed for Regular gift & UGC gift TWICE -> settle ONCE to res_000001 (0 to clover)!
	var reg_msg := {"drop_uid": "drop_reg_1", "owner_fp": PEER_FP, "claimer_fp": my_fp, "reclaimed": false, "granted_item": {"id": "fruit_peach", "qty": 1, "variant": "", "meta": {"gift_from": "旅人甲", "harbor_gift": true}}}
	k.harbor_shared_items.on_drop_claimed(reg_msg)
	k.harbor_shared_items.on_drop_claimed(reg_msg)
	_assert(
		pk3.count_item("fruit_peach") == c3_peach_0 + 1 and pk1.count_item("fruit_peach") == cl_peach_0,
		"5B-2.9 Duplicate regular gift drop_claimed settled ONCE to res_000001 (0 to clover!)",
		{"c3": pk3.count_item("fruit_peach"), "cl": pk1.count_item("fruit_peach")}
	)

	var ugc_msg := {"drop_uid": "drop_ugc_1", "owner_fp": PEER_FP, "claimer_fp": my_fp, "reclaimed": false, "granted_item": {"id": ugc_iid, "qty": 1, "variant": "", "meta": {"bp_hash": ugc_hash, "gift_from": "旅人乙", "harbor_gift": true}}}
	k.harbor_shared_items.on_drop_claimed(ugc_msg)
	k.harbor_shared_items.on_drop_claimed(ugc_msg)
	_assert(
		pk3.count_item(ugc_iid) == c3_ugc_0 + 1 and pk1.count_item(ugc_iid) == cl_ugc_0,
		"5B-2.10 Duplicate UGC gift drop_claimed settled ONCE to res_000001 (0 to clover!)",
		{"c3": pk3.count_item(ugc_iid), "cl": pk1.count_item(ugc_iid)}
	)

	# Tabletop gift: on_drop_claimed records pending_tabletop_gifts with owner_cid=res_000001; feed blobs & finalize TWICE -> ONCE to res_000001!
	var tt_msg := {"drop_uid": "drop_tt_1", "owner_fp": PEER_FP, "claimer_fp": my_fp, "reclaimed": false, "granted_item": {"id": "furn_wooden_chair", "qty": 1, "variant": "", "meta": tb_meta}}
	k.harbor_shared_items.on_drop_claimed(tt_msg)
	var ptg_rec := k.nook_miles.get_pending_tabletop_gift("drop_tt_1")
	_assert(String(ptg_rec.get("owner_cid", "")) == cid3, "5B-2.11a Tabletop gift pinned owner_cid=res_000001", ptg_rec)
	var tt_delivered_iid := ""
	if not ptg_rec.is_empty() and k.harbor_shared_items._pending_tabletop_gift_downloads.has("drop_tt_1"):
		var dl_rec: Dictionary = k.harbor_shared_items._pending_tabletop_gift_downloads["drop_tt_1"] as Dictionary
		dl_rec["collected_blobs"] = tb_blobs.duplicate(true)
		var fin1: Dictionary = k.harbor_shared_items._finalize_tabletop_gift_recovery("drop_tt_1") as Dictionary
		var fin2: Dictionary = k.harbor_shared_items._finalize_tabletop_gift_recovery("drop_tt_1") as Dictionary
		tt_delivered_iid = String(fin1.get("item_id", ""))
		_assert(
			bool(fin1.get("ok", false))
			and String(fin1.get("owner_cid", "")) == cid3
			and not tt_delivered_iid.is_empty()
			and not bool(fin2.get("ok", true)),
			"5B-2.11b Tabletop gift recovery finalizes ONCE to res_000001 on duplicate replay",
			[fin1, fin2]
		)
	k.harbor_shared_items.on_drop_claimed(tt_msg)
	_assert(
		not tt_delivered_iid.is_empty()
		and pk3.count_item(tt_delivered_iid) == 1
		and pk1.count_item(tt_delivered_iid) == 0,
		"5B-2.11c Tabletop box gift item (%s) settled ONCE to res_000001 (0 to clover!)" % tt_delivered_iid,
		{"c3": pk3.count_item(tt_delivered_iid), "cl": pk1.count_item(tt_delivered_iid)}
	)

	# --- Part 2: Pocket-full overflow into res_000001's OWN home (`home_000002`) storage (NEVER home_clover!) ---
	var saved_pk3_slots := pk3.slots.duplicate(true)
	var h1_st_0 := h1.storage_items.size()
	var h2_st_0 := h2.storage_items.size()
	for si in range(pk3.capacity):
		pk3.edit_slots()[si] = {"id": "tool_flimsy_rod", "qty": 1, "durability": 10, "variant": "", "meta": {}}
	var ov_r: Dictionary = k.harbor_shared_items._deliver_snapshot_to_pockets_or_storage({"id": "furn_wooden_chair", "qty": 1, "variant": "", "meta": {}}, cid3) as Dictionary
	_assert(
		bool(ov_r.get("ok", false))
		and String(ov_r.get("dest", "")) == "storage"
		and String(ov_r.get("owner_cid", "")) == cid3
		and h2.storage_items.size() == h2_st_0 + 1
		and h1.storage_items.size() == h1_st_0,
		"5B-2.12 Pocket-full overflow for res_000001 lands in home_000002 storage (0 to home_clover!)",
		{"ov": ov_r, "h2": h2.storage_items.size(), "h1": h1.storage_items.size()}
	)
	pk3.slots = saved_pk3_slots

	# --- Part 3: Guest Island (`VISIT_HOME`) shop_buy_req & home_op_req (`place` + `harvest`) owned by res_000001 ---
	var g_pkt := IsleHomeSnapshotScript.pack(k)
	var g_view := IsleHomeSnapshotScript.decode(g_pkt.manifest, g_pkt.blobs)
	k.take_player_control(cid3)
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.host_online = true
	k.home_visit.tier = "full"
	k.traveling_cid = cid3
	k.controlled_cid = cid3
	k.view_cid = cid3
	fake_net.force_online = true
	fake_net.net_state = IsleHarborNetClient.STATE_CONNECTED
	fake_net.current_room_id = "home-P5OPS1"
	_assert(k.home_visit.scene.install(k, g_view), "5B-2.13a Installed guest scene for home_ops ownership test")
	k.home_visit.scene.bind_scene(k, true, true)
	var room_scope: String = String(k.home_visit.ops._room())

	# Queue 2 shop_buy_req (one ok, one failed -> Bell refund!) & 2 home_op_req (`place` failed restore, `harvest` ok goods)
	var c3_bells_0 := int(wl3.pocket_bells) + int(wl3.abd_bells)
	var cl_bells_0 := int(wl1.pocket_bells) + int(wl1.abd_bells)
	var c3_cherry_0 := pk3.count_item("fruit_cherry")
	var cl_cherry_0 := pk1.count_item("fruit_cherry")
	var c3_stool_pre := pk3.count_item("furn_wooden_chair")

	var buy_ok_q: Dictionary = k.home_visit.ops._queue("tx_ok_1", {"t": "shop_buy_req", "tx_id": "tx_ok_1", "unit_id": "u_ok_1", "price_g": 800, "zone": "cabin:left"}, -1, "fruit_pear", cid3)
	var buy_fail_q: Dictionary = k.home_visit.ops._queue("tx_fail_1", {"t": "shop_buy_req", "tx_id": "tx_fail_1", "unit_id": "u_fail_1", "price_g": 1200, "zone": "cabin:left"}, -1, "fruit_orange", cid3)
	var pl_slot_op := -1
	for si in range(pk3.capacity):
		if String(pk3.get_slot(si).get("id", "")) == "furn_wooden_chair":
			pl_slot_op = si
			break
	var op_pl_q: Dictionary = k.home_visit.ops._queue("op_place_1", {"t": "home_op_req", "req_id": "op_place_1", "op": "place", "zone": "outdoors", "args": {"item_id": "furn_wooden_chair"}}, pl_slot_op, "", cid3)
	var op_hv_q: Dictionary = k.home_visit.ops._queue("op_harv_1", {"t": "home_op_req", "req_id": "op_harv_1", "op": "shake_tree", "zone": "outdoors", "args": {}}, -1, "", cid3)
	_assert(
		bool(buy_ok_q.get("ok", false)) and bool(buy_fail_q.get("ok", false)) and bool(op_pl_q.get("ok", false)) and bool(op_hv_q.get("ok", false))
		and int(wl3.pocket_bells) + int(wl3.abd_bells) == c3_bells_0 - 2000
		and int(wl1.pocket_bells) + int(wl1.abd_bells) == cl_bells_0
		and pk3.count_item("furn_wooden_chair") == c3_stool_pre - 1,
		"5B-2.13b home_pending reserved bells & item strictly from res_000001 (0 from clover!)",
		{"q": [buy_ok_q, buy_fail_q, op_pl_q, op_hv_q]}
	)

	# Return from Guest Island & switch controlled_cid to "clover", then replay ALL 4 ACKs TWICE!
	fake_net.force_online = false
	fake_net.net_state = IsleHarborNetClient.STATE_OFFLINE
	k.home_visit.finish("结束串门")
	k.take_player_control("clover")
	k.harbor_net.current_room_id = "home-P5OPS1"
	var ack_buy_ok := {"t": "shop_buy_ack", "guest_fp": k.harbor_identity.fp_id, "tx_id": "tx_ok_1", "ok": true, "unit_id": "u_ok_1", "price_g": 800, "item": {"id": "fruit_pear"}}
	var ack_buy_fail := {"t": "shop_buy_ack", "guest_fp": k.harbor_identity.fp_id, "tx_id": "tx_fail_1", "ok": false, "reason": "sold_out"}
	var ack_pl_fail := {"t": "home_op_ack", "guest_fp": k.harbor_identity.fp_id, "req_id": "op_place_1", "ok": false, "reason": "occupied"}
	var ack_hv_ok := {"t": "home_op_ack", "guest_fp": k.harbor_identity.fp_id, "req_id": "op_harv_1", "ok": true, "items": [{"id": "fruit_cherry", "qty": 2}]}
	for _rep in range(2):
		k.home_visit.ops.receive(ack_buy_ok)
		k.home_visit.ops.receive(ack_buy_fail)
		k.home_visit.ops.receive(ack_pl_fail)
		k.home_visit.ops.receive(ack_hv_ok)
	_assert(
		pk3.count_item("fruit_pear") == 1
		and pk1.count_item("fruit_pear") == 0
		and int(wl3.pocket_bells) + int(wl3.abd_bells) == c3_bells_0 - 800
		and int(wl1.pocket_bells) + int(wl1.abd_bells) == cl_bells_0
		and pk3.count_item("furn_wooden_chair") == c3_stool_pre
		and pk3.count_item("fruit_cherry") == c3_cherry_0 + 2
		and pk1.count_item("fruit_cherry") == cl_cherry_0
		and k.nook_miles.home_pending.is_empty(),
		"5B-2.14 Duplicate shop_buy_ack & home_op_ack replays settled goods, restored item & 1200G refund ONCE to res_000001 (0 to clover!)",
		{"pear3": pk3.count_item("fruit_pear"), "bells3": int(wl3.pocket_bells) + int(wl3.abd_bells), "exp_bells3": c3_bells_0 - 800, "stool3": pk3.count_item("furn_wooden_chair"), "cherry3": pk3.count_item("fruit_cherry")}
	)

	# --- Part 4: Fresh IsleKernel Reboot Recovery on the SAME save slot! ---
	var _count_tt_boxes := func(pk: Variant) -> int:
		var c := 0
		for si in range(pk.capacity):
			var sd := pk.get_slot(si) as Dictionary
			if String(sd.get("id", "")).begins_with("ugc_tt_") or (sd.get("meta", {}) is Dictionary and (sd.get("meta", {}) as Dictionary).has("tabletop_box_id")):
				c += maxi(1, int(sd.get("qty", 1)))
		return c
	var reboot_stool_before := pk3.count_item("furn_wooden_chair")
	var reboot_tt_before: int = _count_tt_boxes.call(pk3)
	var reboot_bells_before := int(wl3.pocket_bells) + int(wl3.abd_bells)
	var cl_stool_reboot_0 := pk1.count_item("furn_wooden_chair")
	var cl_tt_reboot_0: int = _count_tt_boxes.call(pk1)
	var cl_bells_reboot_0 := int(wl1.pocket_bells) + int(wl1.abd_bells)
	k.session.commit_op("system", "p5_seed_reboot_recovery", func() -> Dictionary:
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "esc_reboot_c3",
			"kind": "placed",
			"furn_uid": "furn_reboot_c3",
			"drop_uid": "",
			"client_drop_id": "",
			"gift_room": "",
			"owner_cid": cid3,
			"slot_snapshot": {"id": "furn_wooden_chair", "qty": 1, "variant": "", "meta": {}},
		})
		k.nook_miles.upsert_pending_tabletop_gift("drop_reboot_tt", {
			"drop_uid": "drop_reboot_tt",
			"owner_cid": cid3,
			"qty": 1,
			"variant": "",
			"claimed_ms": 12345,
			"status": "retry_needed",
			"last_error": "",
			"box_ref": tb_meta["tabletop_box_ref"],
			"meta": tb_meta,
			"granted_item": {"id": "furn_wooden_table", "qty": 1, "variant": "", "meta": tb_meta},
		})
		k.nook_miles.home_pending["tx_reboot_c3"] = {
			"room": room_scope,
			"room_id": "home-P5OPS1",
			"wire": {"t": "shop_buy_req", "tx_id": "tx_reboot_c3", "unit_id": "u_rb", "price_g": 650, "zone": "cabin:left"},
			"expected": "fruit_orange",
			"owner_cid": cid3,
		}
		return {"ok": true}
	)
	var nm_rt_1 := k.nook_miles.to_dict()
	var nm_chk := IsleNookMilesScript.new()
	nm_chk.setup(k.db)
	nm_chk.from_dict(nm_rt_1)
	_assert(nm_chk.validate_state().is_empty() and nm_chk.to_dict() == nm_rt_1, "5B-2.15a IsleNookMiles owner_cid round-trips to_dict()->from_dict()->to_dict() identically", nm_chk.validate_state())

	k.harbor_net = orig_net
	k.harbor_shared_items.net_client = orig_net
	fake_net.free()
	await _teardown_game(game)
	var env_rb := await _mount_game_and_boot(save_dir, "slot_1", 20260520)
	var game_rb: Control = env_rb["game"] as Control
	var k_rb: IsleKernel = env_rb["k"] as IsleKernel
	_assert(bool((env_rb["boot"] as Dictionary).get("ok", false)) and k_rb.controlled_cid == "clover", "5B-2.15b Fresh IsleKernel rebooted on slot_1 with controlled_cid=clover")
	var pk3_rb := k_rb.get_resident_pockets(cid3)
	var pk1_rb := k_rb.get_resident_pockets("clover")
	var wl3_rb := k_rb.get_resident_wallet(cid3)
	var wl1_rb := k_rb.get_resident_wallet("clover")
	# Boot may auto-reconcile harbor_escrow & pending_tabletop_gifts on boot or we trigger reconciliation explicitly if still pending
	if not k_rb.nook_miles.harbor_escrow.is_empty():
		k_rb.harbor_shared_items.reconcile_harbor_escrow()
	var ptg_rb := k_rb.nook_miles.get_pending_tabletop_gift("drop_reboot_tt")
	if not ptg_rb.is_empty():
		k_rb.harbor_shared_items.retry_pending_tabletop_gift_downloads()
		if k_rb.harbor_shared_items._pending_tabletop_gift_downloads.has("drop_reboot_tt"):
			var dl_rb: Dictionary = k_rb.harbor_shared_items._pending_tabletop_gift_downloads["drop_reboot_tt"] as Dictionary
			dl_rb["collected_blobs"] = tb_blobs.duplicate(true)
			k_rb.harbor_shared_items._finalize_tabletop_gift_recovery("drop_reboot_tt")
	var rb_tt_after: int = _count_tt_boxes.call(pk3_rb)
	var cl_tt_rb_after: int = _count_tt_boxes.call(pk1_rb)
	k_rb.harbor_net.current_room_id = "home-P5OPS1"
	k_rb.home_visit.ops.receive({"t": "shop_buy_ack", "guest_fp": k_rb.harbor_identity.fp_id, "tx_id": "tx_reboot_c3", "ok": false, "reason": "host_closed"})
	_assert(
		pk3_rb.count_item("furn_wooden_chair") == reboot_stool_before + 1
		and k_rb.nook_miles.has_delivered_tabletop_drop_uid("drop_reboot_tt")
		and rb_tt_after == reboot_tt_before + 1
		and cl_tt_rb_after == cl_tt_reboot_0
		and int(wl3_rb.pocket_bells) + int(wl3_rb.abd_bells) == reboot_bells_before + 650
		and pk1_rb.count_item("furn_wooden_chair") == cl_stool_reboot_0
		and int(wl1_rb.pocket_bells) + int(wl1_rb.abd_bells) == cl_bells_reboot_0,
		"5B-2.15c Fresh reboot recovery settled escrow + tabletop gift + 650G refund strictly to res_000001 (0 to clover!)",
		{"stool3": pk3_rb.count_item("furn_wooden_chair"), "exp_stool": reboot_stool_before + 1, "tt3": rb_tt_after, "exp_tt3": reboot_tt_before + 1, "tt1": cl_tt_rb_after, "deliv": k_rb.nook_miles.has_delivered_tabletop_drop_uid("drop_reboot_tt"), "bells3": int(wl3_rb.pocket_bells) + int(wl3_rb.abd_bells), "exp_bells": reboot_bells_before + 650}
	)
	await _teardown_game(game_rb)


# =============================================================================
# 4. PHASE 5B-3: Tabletop Seat & control_gen Continuity
# =============================================================================
func _test_phase5b_tabletop() -> void:
	var save_dir := _temp_root.path_join("p5b_tt")
	var env := await _mount_game_and_boot(save_dir, "slot_1", 20260530)
	var game: Control = env["game"] as Control
	var k: IsleKernel = env["k"] as IsleKernel
	var setup := await _setup_tri_resident_two_home_world(k)
	var cid3 := String(setup["cid3"])
	var gw: Node = k.resident_gateway

	# Main island: _collect_invitable_tabletop_peers lists ALL other playable residents
	k.take_player_control("clover")
	var inv_peers := k._collect_invitable_tabletop_peers()
	var inv_ids := inv_peers.map(func(p): return String((p as Dictionary).get("id", (p as Dictionary).get("peer_id", ""))))
	_assert(inv_ids.has("starter_uchi") and inv_ids.has(cid3) and not inv_ids.has("clover"), "5B-3.1 Main-island _collect_invitable_tabletop_peers lists starter_uchi & res_000001", inv_ids)

	# Non-hero traveler res_000001 departs to Harbor
	k.take_player_control(cid3)
	var dep := k.depart_to_harbor(true, cid3)
	_assert(bool(dep.get("ok", false)) and k.get_traveler_cid() == cid3, "5B-3.2 res_000001 departs to Harbor for tabletop check")
	_assert(k._get_local_tabletop_display_name() == "小星", "5B-3.3 Local tabletop display name resolves to traveler 小星")

	var info_c3: Dictionary = gw._resolve_tabletop_actor_info(cid3)
	var fp := String(k.harbor_identity.fp_id)
	_assert(
		String(info_c3.get("primary_id", "")) == fp and String(info_c3.get("display_name", "")) == "小星",
		"5B-3.4 Traveling res_000001 tabletop identity binds to harbor fp_id + 小星",
		info_c3
	)

	# Open local tabletop table as traveling res_000001 & verify seat control_gen takeover continuity
	var br: Variant = IsleTabletopWorldBridgeScript.new()
	br.setup(k.ugc_registry, k.harbor_identity, fp, "小星")
	gw._injected_tabletop_bridge = br
	var cd_c3 := _ensure_gw_lease(gw, cid3)
	var cd_cl := _ensure_gw_lease(gw, "clover")

	# Stay-behind Clover rejected on remote tabletop!
	var cl_blk := _gw_submit(gw, cd_cl, "clover", "tabletop", {"op": "open_table", "box_id": IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID})
	_assert(not bool(cl_blk.get("ok", true)) and String(cl_blk.get("reason", "")) == "not_traveling_resident", "5B-3.5 Stay-behind Clover rejected on tabletop during travel", cl_blk)

	# Release player control hold so traveling res_000001's Agent can drive tabletop actions!
	k.release_player_control()
	var op_r := _gw_submit(gw, cd_c3, cid3, "tabletop", {
		"op": "open_table",
		"box_id": IsleTabletopStarterScript.TIDEBRIDGE_BOX_ID,
		"play_mode": "rules",
		"auto_start": true,
		"rng_seed": 77,
		"seats": [
			{"seat_id": "seat_0", "player_id": fp, "display_name": "小星", "is_agent": true},
			{"seat_id": "seat_1", "player_id": PEER_FP, "display_name": "旅人", "is_agent": false},
		],
	})
	_assert(bool(op_r.get("ok", false)), "5B-3.6 Traveling res_000001 opens & starts tabletop match", op_r)
	var tid := String(op_r.get("table_id", ""))
	var obs_t := _gw_submit(gw, cd_c3, cid3, "tabletop", {"op": "observe_table", "table_id": tid})
	var gen0 := int(obs_t.get("control_gen", -1))
	var view0: Dictionary = obs_t.get("view", {}) as Dictionary
	var rev0 := int(view0.get("state_rev", 0))
	var legals: Array = view0.get("legal_actions", []) as Array
	_assert(gen0 >= 0 and not legals.is_empty(), "5B-3.7 Traveler res_000001 sees seat control_gen=%d and legal_actions" % gen0, obs_t)

	# Player takeover increments seat control_gen -> stale gen0 rejected, new gen1 accepted!
	var tk_r: Dictionary = br.player_takeover_seat(tid, "seat_0") as Dictionary
	var gen1 := int(tk_r.get("control_gen", -1))
	_assert(bool(tk_r.get("ok", false)) and gen1 == gen0 + 1, "5B-3.8a Player takeover increments seat control_gen (%d -> %d)" % [gen0, gen1], tk_r)
	if not legals.is_empty():
		var first_act: Dictionary = (legals[0] as Dictionary).duplicate(true)
		for lv in legals:
			if lv is Dictionary and String((lv as Dictionary).get("op", "")) in ["roll_dice", "end_turn", "draw_card"]:
				first_act = (lv as Dictionary).duplicate(true)
				break
		if String(first_act.get("op", "")) == "answer_prompt" or String(first_act.get("op", "")).contains("answer"):
			first_act["text"] = "晴天"
		var stale_r := _gw_submit(gw, cd_c3, cid3, "tabletop", {"op": "act", "table_id": tid, "req_id": "p5_stale", "expected_rev": rev0, "control_gen": gen0, "action": first_act})
		_assert(
			not bool(stale_r.get("ok", true)) and String(stale_r.get("reason", "")) in ["stale_control_gen", "preempted_by_player"],
			"5B-3.8b Stale control_gen rejected after takeover",
			stale_r
		)
		var fresh_r := _gw_submit(gw, cd_c3, cid3, "tabletop", {"op": "act", "table_id": tid, "req_id": "p5_fresh", "expected_rev": rev0, "control_gen": gen1, "action": first_act})
		_assert(bool(fresh_r.get("ok", false)), "5B-3.8c Current control_gen=%d accepted for traveling res_000001!" % gen1, fresh_r)

	gw._injected_tabletop_bridge = null
	k.return_from_harbor()
	await _teardown_game(game)


# =============================================================================
# 5. PHASE 5B-4: Public Snapshot Privacy & Multi-Home Exterior Parity
# =============================================================================
func _test_phase5b_snapshot_privacy_and_exteriors() -> void:
	var save_dir := _temp_root.path_join("p5b_priv")
	var env := await _mount_game_and_boot(save_dir, "slot_1", 20260540)
	var game: Control = env["game"] as Control
	var k: IsleKernel = env["k"] as IsleKernel
	var setup := await _setup_tri_resident_two_home_world(k)
	var cid3 := String(setup["cid3"])
	var hid2 := String(setup["hid2"])

	# Inject private canaries across residents, gateway tokens, documents, homes storage/fridge/overflow/renovation!
	var canaries: Array[String] = [
		"CANARY_RES_BIO_9911",
		"CANARY_GW_TOKEN_9922",
		"CANARY_DOC_SECRET_9933",
		"CANARY_H1_STORAGE_9944",
		"CANARY_H2_STORAGE_9955",
		"CANARY_H2_FRIDGE_9966",
		"CANARY_H2_OVERFLOW_9977",
		"CANARY_H2_REN_ORDER_9988",
		"CANARY_PKT3_META_9999",
	]
	k.residents.get_resident(cid3).document = {"text": canaries[0], "revision": 1}
	k.resident_gateway.issue_credential(cid3, canaries[1])
	k.villagers.documents[cid3] = {"text": canaries[2], "revision": 1}
	var h1 := k.get_home_by_id("home_clover")
	var h2 := k.get_home_by_id(hid2)
	h1.edit_storage().append({"id": "furn_wooden_chair", "qty": 1, "variant": "", "meta": {"secret": canaries[3]}})
	h2.edit_storage().append({"id": "furn_wooden_chair", "qty": 1, "variant": "", "meta": {"secret": canaries[4]}})
	h2.fridge_items.append({"id": "fruit_apple", "qty": 1, "variant": "", "meta": {"secret": canaries[5]}})
	h2.migration_overflow.append({"id": "furn_wooden_chair", "qty": 1, "variant": "", "meta": {"secret": canaries[6]}})
	h2.renovation.active_project = {
		"id": "proj_canary",
		"state": "preparing",
		"refundable_bells_by_cid": {cid3: 7777},
		"orders": [{"order_id": canaries[7], "item_id": "wood_soft", "qty": 3, "paid": 500}],
	}
	k.get_resident_pockets(cid3).add_item("fruit_apple", 1, -1, "", {"secret": canaries[8]})

	# Customize host's secondary home exterior distinctly
	h2.stage = 3
	h2.roof_color = "slate_blue"
	h2.siding_style = "sage_clapboard"
	h2.door_style = "oak_teal"

	var packet := IsleHomeSnapshotScript.pack(k)
	var root_bytes := JSON.stringify(packet.manifest).to_utf8_buffer().size()
	_assert(root_bytes < 2048, "5B-4.1 Public snapshot root size %d < 2048 bytes" % root_bytes, root_bytes)

	# Scan BOTH raw serialized JSON AND every base64-decoded blob for 0 canary bytes!
	var haystack := JSON.stringify(packet.manifest) + "\n" + JSON.stringify(packet.blobs)
	for bk in (packet.blobs as Dictionary).keys():
		var bv: Variant = (packet.blobs as Dictionary)[bk]
		if bv is String:
			var raw_b := Marshalls.base64_to_raw(String(bv))
			if not raw_b.is_empty():
				haystack += "\n" + raw_b.get_string_from_utf8()
	var leaked: Array[String] = []
	for c_str in canaries:
		if haystack.contains(c_str):
			leaked.append(c_str)
	_assert(leaked.is_empty(), "5B-4.2 ZERO private canary bytes leaked in serialized or base64-decoded snapshot blobs", leaked)

	# Decode & install on visitor scene after changing visitor's OWN local h2 to a DIFFERENT exterior (stage=1, terracotta)!
	var decoded := IsleHomeSnapshotScript.decode(packet.manifest, packet.blobs)
	_assert(not decoded.is_empty(), "5B-4.3 Snapshot decoded cleanly with public secondary exterior fields")
	h2.stage = 1
	h2.roof_color = "terracotta"
	h2.siding_style = "cream_wood"
	h2.door_style = "arched_oak"

	k.take_player_control("clover")
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.tier = "assist"
	k.traveling_cid = "clover"
	k.harbor_net.current_room_id = "home-P5EXT"
	_assert(k.home_visit.scene.install(k, decoded), "5B-4.4a Installed guest scene for multi-home exterior parity check")
	k.home_visit.scene.bind_scene(k, true, true)

	_assert(k.world_props._homes_ref == null, "5B-4.4b world_props._homes_ref is null during VISIT_HOME (0 local homes bleed!)")
	_assert(not k.world_props._npc_actors.has(cid3), "5B-4.4c Visitor's own stay-behind res_000001 did NOT spawn onto host's Guest Island!")

	# Verify secondary house placement preserved host's stage=3 / slate_blue / sage_clapboard / oak_teal
	var sec_p: Dictionary = {}
	var pri_p: Dictionary = {}
	for pid in k.tile_map.placements.keys():
		var pd := k.tile_map.placements[pid] as Dictionary
		if String(pd.get("kind", "")) in ["player_house", "player_tent"]:
			if String(pid) in ["player_tent", "player_house_main", "player_tent_main"]:
				pri_p = pd
			else:
				sec_p = pd
	_assert(
		not sec_p.is_empty()
		and int(sec_p.get("house_stage", 0)) == 3
		and String(sec_p.get("roof_color", "")) == "slate_blue"
		and String(sec_p.get("siding_style", "")) == "sage_clapboard"
		and String(sec_p.get("door_style", "")) == "oak_teal",
		"5B-4.5a Secondary house placement carries exact host public exterior fields",
		sec_p
	)
	var sec_res: Dictionary = k.world_props._resolve_home_for_placement(sec_p)
	var pri_res: Dictionary = k.world_props._resolve_home_for_placement(pri_p)
	_assert(
		sec_res.get("home") == null and not bool(sec_res.get("is_hero", true))
		and pri_res.get("home") == k.home and bool(pri_res.get("is_hero", false)),
		"5B-4.5b Secondary house renders strictly from public snapshot fields (home=null); primary house uses host k.home!",
		{"sec": sec_res, "pri": pri_res}
	)
	# Guest can_enter permissions unchanged (visitor blocked from private house, assist allowed in unlocked main/back but blocked from locked upstairs)
	k.home_visit.tier = "visitor"
	var vis_blk_home: bool = not bool(k.home_visit.can_enter("home:player", "main"))
	var vis_ok_cab: bool = bool(k.home_visit.can_enter(k.Cabin.SITE, "main"))
	k.home_visit.tier = "assist"
	var ast_ok_main: bool = bool(k.home_visit.can_enter("home:player", "main"))
	var ast_blk_up: bool = not bool(k.home_visit.can_enter("home:player", "upstairs"))
	_assert(vis_blk_home and vis_ok_cab and ast_ok_main and ast_blk_up, "5B-4.6 Guest home_visit.can_enter permissions unchanged across visitor & assist tiers", [vis_blk_home, vis_ok_cab, ast_ok_main, ast_blk_up])

	k.home_visit.finish("结束串门")
	_assert(k.world_props._homes_ref == k.homes, "5B-4.7 world_props._homes_ref restored to k.homes on return")
	await _teardown_game(game)


# =============================================================================
# 6. PHASE 5C: v8->v9 Migration, Web Guards & Deterministic Performance Benchmark
# =============================================================================
func _test_migration_web_and_benchmark() -> void:
	# --- 6A: v8 -> v9 Migration with legacy escrow/home_pending/pending_tabletop_gifts lacking owner_cid ---
	var mig_dir := _temp_root.path_join("p5_mig")
	var env0 := await _mount_game_and_boot(mig_dir, "slot_mig", 20260550)
	var game0: Control = env0["game"] as Control
	var k0: IsleKernel = env0["k"] as IsleKernel
	k0.ui_root.onboarding_ui.chosen_lake = false
	k0._on_checkin_completed("老岛主", "clover", "north", 0)
	k0.ui_root.dialogue.close_dialogue()
	k0.harbor_identity.ensure_identity()
	k0.harbor_net.current_room_id = "home-V8"
	var v8_room_scope: String = k0.home_visit.ops._room()
	k0.session.commit_op("system", "p5_ensure_v8_hid", func() -> Dictionary: return {"ok": true})
	var save_store := IsleSaveScript.new(mig_dir)
	var primary_p := save_store.primary_path("slot_mig")
	var raw_env := JSON.parse_string(FileAccess.get_file_as_string(primary_p)) as Dictionary
	var w_v8: Dictionary = (raw_env["world"] as Dictionary).duplicate(true)
	var mods_v8: Dictionary = (w_v8.get("modules", {}) as Dictionary).duplicate(true)
	mods_v8.erase("residents")
	mods_v8.erase("homes")
	mods_v8["wallet"] = k0.wallet.to_dict()
	mods_v8["pockets"] = k0.pockets.to_dict()
	mods_v8["stamina"] = k0.stamina.to_dict()
	mods_v8["closet"] = k0.closet.to_dict()
	mods_v8["tool_ring"] = k0.tool_ring.to_dict()
	mods_v8["home"] = k0.home.to_dict()
	if mods_v8.has("villagers") and mods_v8["villagers"] is Dictionary:
		var vil_v8: Dictionary = (mods_v8["villagers"] as Dictionary).duplicate(true)
		var life_v8: Dictionary = (vil_v8.get("life", {}) as Dictionary).duplicate(true)
		var cl_body_v8: Dictionary = k0.residents.get_resident("clover").body.to_dict()
		for bk in cl_body_v8.keys():
			life_v8[bk] = cl_body_v8[bk]
		vil_v8["life"] = life_v8
		mods_v8["villagers"] = vil_v8
	var nm_v8: Dictionary = (mods_v8.get("nook_miles", {}) as Dictionary).duplicate(true)
	var tb_pk: Dictionary = IsleTabletopStarterScript.load_tidebridge_packed() as Dictionary
	var tb_mh := String(tb_pk["manifest_hash"])
	nm_v8["harbor_escrow"] = [{
		"escrow_id": "legacy_esc_1",
		"kind": "placed",
		"furn_uid": "legacy_f_1",
		"drop_uid": "",
		"client_drop_id": "",
		"gift_room": "harbor-V8",
		"slot_snapshot": {"id": "furn_wooden_chair", "qty": 1, "variant": "", "meta": {}},
	}]
	nm_v8["home_pending"] = {
		"legacy_tx_1": {
			"room": v8_room_scope,
			"room_id": "home-V8",
			"wire": {"t": "shop_buy_req", "tx_id": "legacy_tx_1", "unit_id": "u_v8", "price_g": 450, "zone": "cabin:left"},
			"expected": "fruit_apple",
		}
	}
	nm_v8["pending_tabletop_gifts"] = {
		"legacy_tt_1": {
			"drop_uid": "legacy_tt_1",
			"qty": 1,
			"variant": "",
			"claimed_ms": 1000,
			"status": "retry_needed",
			"last_error": "",
			"box_ref": {"box_id": "tidebridge_chess", "manifest_hash": tb_mh, "blob_hashes": []},
			"meta": {},
			"granted_item": {"id": "furn_wooden_chair", "qty": 1, "variant": "", "meta": {}},
		}
	}
	mods_v8["nook_miles"] = nm_v8
	w_v8["modules"] = mods_v8
	# Verify IsleNookMiles legacy roundtrip (no owner_cid added or lost!)
	var nm_legacy := IsleNookMilesScript.new()
	nm_legacy.setup(k0.db)
	nm_legacy.from_dict(nm_v8)
	var nm_legacy_rt := nm_legacy.to_dict()
	var nm_legacy_2 := IsleNookMilesScript.new()
	nm_legacy_2.setup(k0.db)
	nm_legacy_2.from_dict(nm_legacy_rt)
	_assert(
		nm_legacy.validate_state().is_empty() and nm_legacy_2.to_dict() == nm_legacy_rt,
		"5C.1a Legacy v8 IsleNookMiles without owner_cid validates cleanly & round-trips identically",
		nm_legacy.validate_state()
	)
	await _teardown_game(game0)

	# Write v8 envelope to disk & boot -> migrates cleanly to v9 & settles legacy entries to "clover"!
	var env_v8 := IsleSaveScript.build_envelope(w_v8, 10, 8)
	var fw := FileAccess.open(primary_p, FileAccess.WRITE)
	fw.store_string(JSON.stringify(env_v8))
	fw.close()
	var bak_p := save_store.backup_path("slot_mig")
	if FileAccess.file_exists(bak_p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bak_p))

	var env_v9 := await _mount_game_and_boot(mig_dir, "slot_mig", 20260550)
	var game_v9: Control = env_v9["game"] as Control
	var k_v9: IsleKernel = env_v9["k"] as IsleKernel
	_assert(bool((env_v9["boot"] as Dictionary).get("ok", false)) and k_v9.nook_miles.validate_state().is_empty(), "5C.1b v8 -> v9 migration loaded cleanly with 0 errors", env_v9["boot"])
	var cl_bells_v9 := int(k_v9.wallet.pocket_bells) + int(k_v9.wallet.abd_bells)
	k_v9.harbor_net.current_room_id = "home-V8"
	k_v9.home_visit.ops.receive({"t": "shop_buy_ack", "guest_fp": k_v9.harbor_identity.fp_id, "tx_id": "legacy_tx_1", "ok": false, "reason": "host_closed"})
	_assert(
		int(k_v9.wallet.pocket_bells) + int(k_v9.wallet.abd_bells) == cl_bells_v9 + 450,
		"5C.1c Legacy home_pending without owner_cid defaulted cleanly to clover (+450G)",
		{"room_now": k_v9.home_visit.ops._room(), "v8_room": v8_room_scope, "pending": k_v9.nook_miles.home_pending}
	)

	# Web / Headless platform guard check
	_assert(not IsleDesktopPetModeScript.is_platform_supported(false), "5C.2a Desktop Pet platform guard returns false on headless/non-desktop")
	_assert(not ValleyDesktopCapsScript.is_screen_capture_supported_for("Web", "web", true, true) and not ValleyDesktopCapsScript.is_screen_capture_supported(), "5C.2b Desktop Caps platform guard returns false on Web & headless")
	await _teardown_game(game_v9)

	# --- 6B: Deterministic Same-Map Performance Benchmark (120 frames each) ---
	var bench_results: Array[Dictionary] = []

	# Scenario 1: 2 residents (clover + starter_uchi, 1 home)
	var b1_dir := _temp_root.path_join("bench_2res")
	var b1 := await _mount_game_and_boot(b1_dir, "slot_b1", 20260599)
	var g1: Control = b1["game"] as Control
	var k1: IsleKernel = b1["k"] as IsleKernel
	k1.ui_root.onboarding_ui.chosen_lake = false
	k1._on_checkin_completed("基准甲", "clover", "north", 0)
	k1.ui_root.dialogue.close_dialogue()
	if k1.villagers.cabin_pending:
		k1._do_place_partner_cabin(k1.tile_map.get_plaza_cabin_cell(), false)
	var s1 := k1._find_pitch_tent_site_near_player()
	if s1.x >= 0:
		k1._do_pitch_tent(s1)
	bench_results.append(_run_bench_scenario("2_residents_1_home", k1))
	await _teardown_game(g1)

	# Scenario 2: 3 residents (shared home)
	var b2_dir := _temp_root.path_join("bench_3res_shared")
	var b2 := await _mount_game_and_boot(b2_dir, "slot_b2", 20260599)
	var g2: Control = b2["game"] as Control
	var k2: IsleKernel = b2["k"] as IsleKernel
	k2.ui_root.onboarding_ui.chosen_lake = false
	k2._on_checkin_completed("基准乙", "clover", "north", 0)
	k2.ui_root.dialogue.close_dialogue()
	if k2.villagers.cabin_pending:
		k2._do_place_partner_cabin(k2.tile_map.get_plaza_cabin_cell(), false)
	var s2 := k2._find_pitch_tent_site_near_player()
	if s2.x >= 0:
		k2._do_pitch_tent(s2)
	k2.create_resident("小星", _sample_recipe(505), "classic", "home_clover")
	k2._sync_main_island_npcs()
	bench_results.append(_run_bench_scenario("3_residents_shared_home", k2))
	await _teardown_game(g2)

	# Scenario 3: 3 residents in separate multi-room homes (concurrent indoor_world ticking!)
	var b3_dir := _temp_root.path_join("bench_3res_multi_home")
	var b3 := await _mount_game_and_boot(b3_dir, "slot_b3", 20260599)
	var g3: Control = b3["game"] as Control
	var k3: IsleKernel = b3["k"] as IsleKernel
	var st3 := await _setup_tri_resident_two_home_world(k3)
	var c3_b := String(st3["cid3"])
	var h2_b := String(st3["hid2"])
	_place_resident_near_cell(k3, "clover", k3.get_home_door_cell("home_clover"))
	_place_resident_near_cell(k3, c3_b, k3.get_home_door_cell(h2_b))
	k3.indoor_world.enter_home_for(k3, "clover", "home_clover", "back", "front", true)
	k3.indoor_world.enter_home_for(k3, c3_b, h2_b, "main", "front", true)
	k3.indoor_world.read_book_for(k3, c3_b, "p5_h2_shelf", "p5_h2_chair")
	bench_results.append(_run_bench_scenario("3_residents_multi_room_homes", k3))
	await _teardown_game(g3)

	print("--- Phase 5 Performance Benchmark (120 frames @ 60Hz, same seed 20260599) ---")
	for br_d in bench_results:
		print("  [BENCH] %-30s | avg_frame=%.3f ms | mem=%.2f MB | save_flush=%.3f ms" % [
			String(br_d["name"]), float(br_d["avg_frame_ms"]), float(br_d["mem_mb"]), float(br_d["save_flush_ms"])
		])
		_assert(
			float(br_d["avg_frame_ms"]) < 50.0 and float(br_d["save_flush_ms"]) < 300.0,
			"5C.3 Benchmark %s within frame & save flush budgets" % String(br_d["name"]),
			br_d
		)


func _run_bench_scenario(label: String, k: IsleKernel) -> Dictionary:
	# Warmup 10 frames
	for _w in range(10):
		k._process(1.0 / 60.0)
	var t0 := Time.get_ticks_usec()
	for _f in range(120):
		k._process(1.0 / 60.0)
	var t1 := Time.get_ticks_usec()
	var avg_frame_ms := float(t1 - t0) / 120.0 / 1000.0
	var mem_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var s0 := Time.get_ticks_usec()
	k.session.commit_op("system", "bench_flush", func() -> Dictionary:
		k.wallet.credit_bells(1, false)
		return {"ok": true}
	)
	var s1 := Time.get_ticks_usec()
	var save_flush_ms := float(s1 - s0) / 1000.0
	return {
		"name": label,
		"avg_frame_ms": snappedf(avg_frame_ms, 0.001),
		"mem_mb": snappedf(mem_mb, 0.01),
		"save_flush_ms": snappedf(save_flush_ms, 0.001),
	}


# =============================================================================
# 7. ROUND 1 ADVERSARIAL REGRESSIONS (ALL 18 FINDINGS: P0-1..P3-2)
# =============================================================================
func _find_shore_and_water(amap: IsleTileMap, anav: IsleTileNav, fishing: Variant) -> Dictionary:
	for z in range(4, amap.HEIGHT - 4):
		for x in range(4, amap.WIDTH - 4):
			if not anav.is_walkable(x, z):
				continue
			for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
				var wc := Vector2i(x + d.x, z + d.y)
				if amap.in_bounds(wc.x, wc.y) and not String(fishing.detect_water_habitat(amap, wc)).is_empty():
					return {"stand": Vector2i(x, z), "water": wc}
	return {}


func _find_beach_swim_entry(amap: IsleTileMap, anav: IsleTileNav, sea_field: Variant) -> Dictionary:
	if amap == null or anav == null or sea_field == null:
		return {}
	for z in range(2, amap.HEIGHT - 2):
		for x in range(2, amap.WIDTH - 2):
			var c := Vector2i(x, z)
			if bool(sea_field.is_entry_cell(c)) and anav.is_walkable(x, z):
				var sc: Vector2i = sea_field.get_entry_sea_cell(c) as Vector2i
				if sc.x >= 0 and bool(sea_field.is_swimmable(sc.x, sc.y)):
					return {"beach": c, "sea": sc}
	return {}


func _check_round1_adversarial_regressions() -> void:
	var save_dir := _temp_root.path_join("p5_r1_reg")
	var env := await _mount_game_and_boot(save_dir, "slot_1", 20260588)
	var game: Control = env["game"] as Control
	var k: IsleKernel = env["k"] as IsleKernel
	var setup := await _setup_tri_resident_two_home_world(k)
	var cid3 := String(setup["cid3"])
	var hid2 := String(setup["hid2"])
	var gw: Node = k.resident_gateway
	var pet: IsleDesktopPetMode = k.desktop_pet_mode
	var comp: IsleMaiBotCompanion = k.maibot_companion
	pet.allow_headless_sim_for_test = true
	comp.platform_caps_override = {"screen_capture_supported": true, "applications_supported": true}

	# --- P1-1 & P3-2: Strict fail-closed owner_cid deserialization & canonical validation ---
	var tb_pk: Dictionary = IsleTabletopStarterScript.load_tidebridge_packed() as Dictionary
	var tb_mh := String(tb_pk["manifest_hash"])
	var bad_vals: Array = [123, null, ["clover"], true, {"a": 1}, "", "CLOVER", " clover ", "../bad"]
	for bi in range(bad_vals.size()):
		var bv: Variant = bad_vals[bi]
		var nm_he := IsleNookMilesScript.new()
		nm_he.setup(k.db)
		nm_he.from_dict({
			"harbor_escrow": [{
				"escrow_id": "esc_bad_%d" % bi,
				"kind": "placed",
				"furn_uid": "f_1",
				"slot_snapshot": {"id": "furn_wooden_chair", "qty": 1},
				"owner_cid": bv,
			}]
		})
		_assert(not nm_he.validate_state().is_empty() and nm_he.harbor_escrow.is_empty(), "R1.P1-1/P3-2 harbor_escrow fails closed on bad owner_cid #%d (%s)" % [bi, str(bv)], nm_he.validate_state())

		var nm_hp := IsleNookMilesScript.new()
		nm_hp.setup(k.db)
		nm_hp.from_dict({
			"home_pending": {
				"hp_bad_%d" % bi: {
					"room": "r1",
					"wire": {"t": "shop_buy_req", "tx_id": "hp_bad_%d" % bi, "price_g": 100},
					"owner_cid": bv,
				}
			}
		})
		_assert(not nm_hp.validate_state().is_empty() and not nm_hp.home_pending.has("hp_bad_%d" % bi), "R1.P1-1/P3-2 home_pending fails closed on bad owner_cid #%d (%s)" % [bi, str(bv)], nm_hp.validate_state())

		var nm_goc := IsleNookMilesScript.new()
		nm_goc.setup(k.db)
		nm_goc.from_dict({"gift_owner_cids": {"drop_bad_%d" % bi: bv}})
		_assert(not nm_goc.validate_state().is_empty() and not nm_goc.gift_owner_cids.has("drop_bad_%d" % bi), "R1.P1-1/P3-2 gift_owner_cids fails closed on bad owner_cid #%d (%s)" % [bi, str(bv)], nm_goc.validate_state())

		var nm_ptg := IsleNookMilesScript.new()
		nm_ptg.setup(k.db)
		nm_ptg.from_dict({
			"pending_tabletop_gifts": {
				"tt_bad_%d" % bi: {
					"drop_uid": "tt_bad_%d" % bi,
					"qty": 1,
					"box_ref": {"box_id": "tidebridge_chess", "manifest_hash": tb_mh, "blob_hashes": []},
					"owner_cid": bv,
				}
			}
		})
		_assert(not nm_ptg.validate_state().is_empty() and not nm_ptg.pending_tabletop_gifts.has("tt_bad_%d" % bi), "R1.P1-1/P3-2 pending_tabletop_gifts fails closed on bad owner_cid #%d (%s)" % [bi, str(bv)], nm_ptg.validate_state())

	var nm_ok := IsleNookMilesScript.new()
	nm_ok.setup(k.db)
	nm_ok.from_dict({
		"harbor_escrow": [{
			"escrow_id": "esc_ok_1", "kind": "placed", "furn_uid": "f_1",
			"slot_snapshot": {"id": "furn_wooden_chair", "qty": 1}, "owner_cid": cid3,
		}],
		"home_pending": {"tx_ok_1": {"room": "r1", "wire": {"t": "shop_buy_req", "tx_id": "tx_ok_1", "price_g": 100}, "owner_cid": cid3}},
		"gift_owner_cids": {"drop_ok_1": cid3},
		"pending_tabletop_gifts": {
			"tt_ok_1": {"drop_uid": "tt_ok_1", "qty": 1, "box_ref": {"box_id": "tidebridge_chess", "manifest_hash": tb_mh, "blob_hashes": []}, "owner_cid": cid3}
		},
	})
	var nm_ok_d1 := nm_ok.to_dict()
	var nm_ok2 := IsleNookMilesScript.new()
	nm_ok2.setup(k.db)
	nm_ok2.from_dict(nm_ok_d1)
	_assert(nm_ok.validate_state().is_empty() and nm_ok2.validate_state().is_empty() and nm_ok2.to_dict() == nm_ok_d1, "R1.P1-1/P3-2 canonical owner_cid round-trips losslessly")

	# --- P2-1 & P2-2: Desktop Pet 8-item menu across ALL 6 zoom presets + catalog handheld prop ID ---
	var pk3: IslePockets = k.get_resident_pockets(cid3)
	var rod_slot3 := -1
	for s_i in range(pk3.capacity):
		if String(pk3.get_slot(s_i).get("id", "")) == "tool_flimsy_rod":
			rod_slot3 = s_i
			break
	_assert(rod_slot3 >= 0, "R1.P2-2 res_000001 has tool_flimsy_rod in pockets")
	k.session.commit_op(cid3, "r1_equip_rod", func() -> Dictionary:
		pk3.equip_slot(rod_slot3)
		return {"ok": true}
	)
	var pet_prop := pet._tool_prop_id_for_resident(cid3)
	_assert(pet_prop == "fishing_rod_flimsy", "R1.P2-2 Desktop Pet _tool_prop_id_for_resident returns catalog prop ID (fishing_rod_flimsy)", pet_prop)

	comp.set_bound_resident(cid3)
	comp.host_address = "http://127.0.0.1:8001"
	comp.signed_in = true
	comp.selected_bot_id = "11111111111111111111111111111111"
	comp.set_desktop_screen_read(true)
	comp.set_desktop_app_read(true)
	var fake_mb := FakeMaiBotClient.new()
	fake_mb.state = IsleMaiBotClientScript.ConnState.READY
	fake_mb.connection_id = "r1_conn_pet"
	comp.client = fake_mb
	comp.remote_screen_enabled = true
	pet.enter_mode(cid3)
	for zi in range(IsleDesktopPetModeScript.BASE_SIZES.size()):
		if zi != pet.zoom_index:
			pet.step_zoom(zi - pet.zoom_index)
		pet._menu_open = true
		pet._menu_vis_t = 1.0
		pet._menu_anchor_ui = Vector2(IsleDesktopPetModeScript.BASE_SIZES[zi].x * 0.5, IsleDesktopPetModeScript.BASE_SIZES[zi].y * 0.5)
		pet._compute_control_layout()
		pet._build_context_menu_layout()
		var ma := pet.get_layout_audit()
		var vs_z := pet._get_overlay_size()
		var mr_z: Rect2 = ma.get("menu_rect", Rect2()) as Rect2
		_assert(
			bool(ma.get("ok", false))
			and int(ma.get("overflow", -1)) == 0
			and int(ma.get("internal_overlaps", -1)) == 0
			and pet._menu_items_ui.size() == 8
			and mr_z.end.y <= vs_z.y - 3.5,
			"R1.P2-1 Desktop Pet 8-item right-click menu zero overflow/overlap at zoom %d (%dx%d)" % [zi, int(vs_z.x), int(vs_z.y)],
			{"audit": ma, "items": pet._menu_items_ui.size(), "vs": vs_z}
		)
	pet._menu_open = false
	pet.exit_mode()
	comp.set_desktop_screen_read(false)
	comp.set_desktop_app_read(false)

	# --- P2-3 & P3-1: HOST_HOME _indoor explicit home_clover + refund without earned inflation ---
	var h1_main_items: Array = k.home.rooms["main"]["items"]
	var chair_uid_h1 := "p5_h1_chair"
	k.home_visit.mode = "HOST_HOME"
	k.home_visit.ready = true
	k.home_visit.tier = "full"
	k.session.hosting_home = true
	_place_resident_near_cell(k, "starter_uchi", k.get_home_door_cell("home_clover"))
	k.indoor_world.enter_home_for(k, "starter_uchi", "home_clover", "main", "front", true)
	var sit_h1 := k.indoor_world.sit_for(k, "starter_uchi", chair_uid_h1, 0, "sit", "", false)
	_assert(bool(sit_h1.get("ok", false)), "R1.P2-3 starter_uchi seated on p5_h1_chair in home_clover/main", sit_h1)
	# Switch host's active stage view to home_000002/main while hosting home_clover!
	_place_resident_near_cell(k, cid3, k.get_home_door_cell(hid2))
	k.indoor_world.enter_home_for(k, cid3, hid2, "main", "front", true)
	k.set_view_resident(cid3, true)
	_assert(k.is_interior_active() and k.get_active_stage_home_id() == hid2, "R1.P2-3 host active stage viewing home_000002")
	var ch_d := k.home.find_room_item("main", chair_uid_h1)
	var host_in_r: Dictionary = k.home_visit.ops._indoor({
		"zone": "home:main", "cx": float(ch_d.x2) * 0.5, "cz": float(ch_d.z2) * 0.5,
		"op": "stow", "args": {"pid": chair_uid_h1, "cx": 0.0, "cz": 0.0, "rot": 0},
	})
	_assert(not bool(host_in_r.get("ok", true)) and String(host_in_r.get("reason", "")) == "protected", "R1.P2-3 _indoor syncs explicit home_clover occupancy even when viewing home_000002", host_in_r)
	k._unmount_stage_for_outdoor_view()
	k.indoor_world.exit_home_for(k, "starter_uchi", true)
	k.indoor_world.exit_home_for(k, cid3, true)
	k.home_visit.mode = ""
	k.home_visit.ready = false
	k.session.hosting_home = false

	# P3-1: Refund with pocket_bells == 99,999 overflows to abd_bells with count_as_earned=false
	var wl3: IsleWallet = k.get_resident_wallet(cid3)
	var earned_before := int(wl3.total_bells_earned)
	k.session.commit_op("system", "r1_p3_1_setup", func() -> Dictionary:
		wl3.pocket_bells = 99999
		wl3.abd_bells = 1000
		k.harbor_net.current_room_id = "home-P3REF"
		var rscope: String = String(k.home_visit.ops._room())
		k.nook_miles.home_pending["tx_p3_ref"] = {
			"room": rscope, "room_id": "home-P3REF",
			"wire": {"t": "shop_buy_req", "tx_id": "tx_p3_ref", "unit_id": "u_ref", "price_g": 1500, "zone": "cabin:left"},
			"expected": "fruit_apple", "owner_cid": cid3,
		}
		return {"ok": true}
	)
	k.home_visit.ops.receive({"t": "shop_buy_ack", "guest_fp": k.harbor_identity.fp_id, "tx_id": "tx_p3_ref", "ok": false, "reason": "closed"})
	_assert(
		wl3.pocket_bells == 99999 and wl3.abd_bells == 2500 and int(wl3.total_bells_earned) == earned_before,
		"R1.P3-1 refund with 99,999 pocket bells credits abd_bells (+1500) without earned_bells inflation",
		{"pb": wl3.pocket_bells, "abd": wl3.abd_bells, "earned_before": earned_before, "earned_after": wl3.total_bells_earned}
	)

	# --- P1-7 (reading preserved + pet mirror) + P0-1 + P1-2 + P1-3 + P1-4 + P1-8 on Harbor ---
	# Save a chat message for res_000001 on main island first (for P1-11 test during VISIT_HOME later!)
	comp.set_bound_resident(cid3)
	comp._messages.append({"id": "r1_msg_p11", "who": "user", "text": "R1主岛私聊记录", "timestamp_unix": 2000, "pending": false})
	comp._save_resident_profile()
	comp.set_bound_resident("clover")

	# Prepare Clover indoors reading in home_clover/back (P1-7) AND give res_000001 wetsuit in pockets (P1-2)
	k.session.commit_op("system", "r1_hb_prep", func() -> Dictionary:
		k.home.rooms["back"]["items"].append({"uid": "p5_hb_chair", "id": "furn_wooden_chair", "x2": 2, "z2": 2, "rot": 0, "variant": "", "meta": {}})
		k.home.rooms["back"]["items"].append({"uid": "p5_hb_shelf", "id": "furn_bookshelf", "x2": -2, "z2": 2, "rot": 0, "variant": "", "meta": {}})
		k.home.rooms["back"]["items"].append({"uid": "p5_hb_bed", "id": "furn_bed_wide", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {}})
		# Ensure Clover has NO fishing rod (for P1-4 isolation test)
		for si in range(k.pockets.capacity):
			var sd := k.pockets.get_slot(si)
			if not sd.is_empty() and String(k.db.get_item(String(sd.get("id", ""))).get("tool_kind", "")) == "rod":
				k.pockets.remove_slot(si, int(sd.get("qty", 1)))
		pk3.add_item("wetsuit_stripe", 1)
		k.stamina.current = 0
		k.get_resident_stamina(cid3).current = 0
		return {"ok": true}
	)
	_place_resident_near_cell(k, "clover", k.get_home_door_cell("home_clover"))
	k.indoor_world.enter_home_for(k, "clover", "home_clover", "back", "front", true)
	var rb_cl := k.indoor_world.read_book_for(k, "clover", "p5_hb_shelf", "p5_hb_chair")
	_assert(bool(rb_cl.get("ok", false)), "R1.P1-7 setup Clover reading in home_clover/back", rb_cl)

	# Depart non-Clover res_000001 to Harbor!
	k.take_player_control(cid3)
	var dep_r1 := k.depart_to_harbor(true, cid3)
	_assert(bool(dep_r1.get("ok", false)) and k.is_on_harbor() and k.get_traveler_cid() == cid3, "R1.Harbor res_000001 departed cleanly", dep_r1)

	# P1-7: Stay-behind Clover's indoor reading preserved + Desktop Pet mirrors reading book!
	var cl_pres_hb: Dictionary = k.indoor_world.get_presence("clover")
	_assert(
		k.indoor_world.is_in_room("clover", "home_clover", "back")
		and String(cl_pres_hb.get("activity", "")) == "read"
		and not String(cl_pres_hb.get("book_source", "")).is_empty(),
		"R1.P1-7 non-Clover Harbor departure preserved stay-behind Clover's indoor reading!",
		cl_pres_hb
	)
	pet.enter_mode("clover")
	var pet_sb_src := pet._resolve_pet_source_actor(true)
	_assert(
		pet_sb_src != null
		and String(pet_sb_src.active_activity_posture) == "reading"
		and String(pet_sb_src.equipped_prop_id) == "book",
		"R1.P1-7 Desktop Pet mirrors off-stage stay-behind Clover reading book during c3 Harbor",
		{"posture": pet_sb_src.active_activity_posture if pet_sb_src != null else "", "prop": pet_sb_src.equipped_prop_id if pet_sb_src != null else ""}
	)
	pet.exit_mode()

	# P1-8: Stay-behind Clover sleeping does NOT force napping/dream bubble onto traveling c3's player_actor!
	k.session.commit_op("system", "r1_cl_sleep_hb", func() -> Dictionary:
		return k.villagers.life.change_rest(k, "sleep", true, {}, "clover")
	)
	k.hero_life.rest_bubble = 0.0
	k.player_actor.clear_activity_posture()
	k.player_actor.clear_pixel_bubble()
	for _t in range(10):
		k._process(0.5)
	_assert(
		String(k.player_actor.active_activity_posture) != "napping" and k.player_actor.active_bubble_info.is_empty(),
		"R1.P1-8 stay-behind Clover sleep does NOT force napping or dream bubble onto traveling c3",
		{"posture": k.player_actor.active_activity_posture, "bubble": k.player_actor.active_bubble_info}
	)

	# P0-1: Non-Clover traveler world click walk + indoor Cafe sit while stay-behind Clover is sleeping!
	var hmap := k._active_outdoor_map()
	var hnav := k._active_outdoor_nav()
	var cur_hb_c := k.get_player_cell()
	var walk_hb_c := _find_walkable_offset(hmap, hnav, cur_hb_c, 2, 4)
	_assert(walk_hb_c.x >= 0, "R1.P0-1 found Harbor walk target")
	var walk_hb_w := hmap.cell_center_world(walk_hb_c.x, walk_hb_c.y)
	var hb_hit := {"ok": true, "indoor": false, "cell": walk_hb_c, "pos": walk_hb_w}
	var hb_acts := k.resolve_world_actions(hb_hit)
	_assert(not hb_acts.is_empty() and String(hb_acts[0].get("kind", "")) == "walk", "R1.P0-1 resolve_world_actions resolves traveler walk on Harbor", hb_acts)
	k.ui_root.hud.clear_toast()
	k._dispatch_rimworld_action(hb_acts[0])
	_assert(
		k.player_controller.is_moving() and not String(k.ui_root.hud._toast_text).contains("暂不可由"),
		"R1.P0-1 non-Clover traveler outdoor walk click accepted on Harbor while Clover sleeps",
		{"moving": k.player_controller.is_moving(), "toast": k.ui_root.hud._toast_text}
	)
	k.player_controller.cancel_click_walk(true)

	# P0-1 + P1-3: Harbor Cafe active-stage checks, indoor sit, and Cafe dine-in / takeout billing to c3!
	var ent_cf := k.enter_cafe_shop()
	_assert(
		bool(ent_cf.get("ok", false))
		and k.is_active_actor_on_stage()
		and not k.is_clover_on_active_stage()
		and k.is_resident_on_active_stage(cid3)
		and k.is_controlled_resident_on_active_stage(),
		"R1.P0-1 non-Clover traveler enters Harbor Cafe with accurate active-stage predicates",
		ent_cf
	)
	var cafe_seat_uid := ""
	var cafe_seat_iid := ""
	for cf_it in k.interior_stage.get_room_items():
		if cf_it is Dictionary and k.db.item_has_tag(String((cf_it as Dictionary).get("id", "")), "seat"):
			cafe_seat_uid = String((cf_it as Dictionary).get("uid", ""))
			cafe_seat_iid = String((cf_it as Dictionary).get("id", ""))
			break
	k._dispatch_rimworld_action({"kind": "indoor_furniture", "sub": "sit", "uid": cafe_seat_uid, "item_id": cafe_seat_iid, "immediate": true})
	_assert(k._indoor_seated and k.villagers.life.mode == "sleep", "R1.P0-1 traveler sits in Harbor Cafe without interrupting stay-behind Clover", {"seat_uid": cafe_seat_uid, "seated": k._indoor_seated, "cl_mode": k.villagers.life.mode})
	var cl_bells_cf0 := int(k.wallet.pocket_bells) + int(k.wallet.abd_bells)
	var c3_bells_cf0 := int(wl3.pocket_bells) + int(wl3.abd_bells)
	var cl_stam_cf0 := int(k.stamina.current)
	var c3_stam_cf0 := int(k.get_resident_stamina(cid3).current)
	var cl_to_cf0 := k.pockets.count_item("cafe_takeout_coffee")
	var c3_to_cf0 := pk3.count_item("cafe_takeout_coffee")
	var dine_r := k.cafe_order_dine_in_op("cafe_blend_tide", "hot")
	var take_r := k.cafe_order_takeout_op("cafe_blend_tide")
	_assert(
		bool(dine_r.get("ok", false)) and bool(take_r.get("ok", false))
		and int(k.wallet.pocket_bells) + int(k.wallet.abd_bells) == cl_bells_cf0
		and int(wl3.pocket_bells) + int(wl3.abd_bells) == c3_bells_cf0 - 500
		and int(k.stamina.current) == cl_stam_cf0
		and int(k.get_resident_stamina(cid3).current) > c3_stam_cf0
		and k.pockets.count_item("cafe_takeout_coffee") == cl_to_cf0
		and pk3.count_item("cafe_takeout_coffee") == c3_to_cf0 + 1
		and String(k.player_actor.equipped_prop_id).begins_with("cafe_takeout"),
		"R1.P1-3 Harbor Cafe dine-in & takeout bill c3 wallet/stamina/pockets and equip cup (0 mutation to Clover!)",
		{"dine": dine_r, "take": take_r, "cl_b": int(k.wallet.pocket_bells) + int(k.wallet.abd_bells), "c3_b": int(wl3.pocket_bells) + int(wl3.abd_bells), "prop": k.player_actor.equipped_prop_id}
	)
	k.exit_interior()

	# P1-2: Traveler wear_wetsuit keeps c3 appearance & stay-behind Clover wear does NOT overwrite player_actor!
	var ws_slot3 := -1
	for s_i in range(pk3.capacity):
		if String(pk3.get_slot(s_i).get("id", "")) == "wetsuit_stripe":
			ws_slot3 = s_i
			break
	_assert(ws_slot3 >= 0, "R1.P1-2 c3 has wetsuit_stripe in pockets")
	k._on_pocket_action("wear_wetsuit", ws_slot3, {"bound_cid": cid3})
	var cl3: IsleCloset = k.get_resident_closet(cid3)
	_assert(
		cl3.is_wearing_wetsuit()
		and not k.closet.is_wearing_wetsuit()
		and String(k.player_actor.character_spec.get("name", "")) == "小星",
		"R1.P1-2 traveling c3 wear_wetsuit equips on c3 closet & keeps 小星 appearance (not Clover!)",
		{"spec_name": k.player_actor.character_spec.get("name", ""), "cl3_ws": cl3.is_wearing_wetsuit(), "cl1_ws": k.closet.is_wearing_wetsuit()}
	)
	var cd_cl := _ensure_gw_lease(gw, "clover")
	var cd_c3 := _ensure_gw_lease(gw, cid3)
	k.session.commit_op("system", "r1_cl_wake_hb", func() -> Dictionary:
		return k.villagers.life.change_rest(k, "awake", false, {}, "clover")
	)
	var book_before_sb_wear := JSON.stringify(k.player_actor.voxel_book.to_voxel_dict(false)) if (k.player_actor.voxel_book != null and k.player_actor.voxel_book.has_method("to_voxel_dict")) else ""
	var sb_wear_r := _gw_submit(gw, cd_cl, "clover", "wear", {"part": "outfit", "garment_id": "tee_stripe", "dye": 0})
	var book_after_sb_wear := JSON.stringify(k.player_actor.voxel_book.to_voxel_dict(false)) if (k.player_actor.voxel_book != null and k.player_actor.voxel_book.has_method("to_voxel_dict")) else ""
	_assert(
		bool(sb_wear_r.get("ok", false))
		and String(k.player_actor.character_spec.get("name", "")) == "小星"
		and book_after_sb_wear == book_before_sb_wear,
		"R1.P1-2 stay-behind Clover wear does NOT overwrite traveling c3 player_actor!",
		{"wear_r": sb_wear_r, "spec_name": k.player_actor.character_spec.get("name", "")}
	)

	# P1-4 (Harbor): Hold-charge, manual cast_rod, and Gateway cast_line for non-Clover traveler!
	k.session.commit_op(cid3, "r1_re_equip_rod", func() -> Dictionary:
		for si in range(pk3.capacity):
			if String(pk3.get_slot(si).get("id", "")) == "tool_flimsy_rod":
				pk3.equip_slot(si)
				break
		return {"ok": true}
	)
	k._sync_player_handheld_prop()
	var hb_fish_spot := _find_shore_and_water(hmap, hnav, k.fishing)
	_assert(not hb_fish_spot.is_empty(), "R1.P1-4 found Harbor shore+water cell")
	var hb_stand: Vector2i = hb_fish_spot["stand"] as Vector2i
	var hb_water: Vector2i = hb_fish_spot["water"] as Vector2i
	k.teleport_player_to_cell(hb_stand)
	k.player_controller.face_world_point(hmap.cell_center_world(hb_water.x, hb_water.y))
	_assert(k._can_hold_charge_fishing_rod(), "R1.P1-4 Harbor non-Clover traveler can hold-charge fishing rod while Clover has none")
	k._last_context_target = {"kind": "cast_rod", "water_cell": hb_water}
	k._execute_context_target_action(k._last_context_target)
	_assert(k.fishing.is_resident_casting(cid3) and not k.fishing.is_resident_casting("clover"), "R1.P1-4 Harbor manual cast_rod isolates cast into c3 slot (NOT clover)", {"c3": k.fishing.is_resident_casting(cid3), "cl": k.fishing.is_resident_casting("clover")})
	k.cancel_resident_cast(cid3)
	k.release_player_control()
	var hb_gw_cast := _gw_submit(gw, cd_c3, cid3, "cast_line", {"cx": hb_water.x, "cz": hb_water.y})
	_assert(bool(hb_gw_cast.get("ok", false)) and k.fishing.is_resident_casting(cid3), "R1.P1-4 Harbor Gateway cast_line works for non-Clover traveler", hb_gw_cast)
	k.cancel_resident_cast(cid3)

	# Return from Harbor -> P1-7 stay-behind Clover still indoors reading & player_actor hidden outdoors!
	k.return_from_harbor()
	var cl_pres_after_hb: Dictionary = k.indoor_world.get_presence("clover")
	_assert(
		k.indoor_world.is_in_room("clover", "home_clover", "back")
		and String(cl_pres_after_hb.get("activity", "")) == "read"
		and not k.player_actor.visible,
		"R1.P1-7 Harbor return preserves stay-behind Clover indoor reading and keeps outdoor player_actor hidden!",
		{"pres": cl_pres_after_hb, "pa_vis": k.player_actor.visible}
	)

	# --- P1-7 early VISIT_HOME abort (swapped == false) ---
	# Put stay-behind Clover to sleep on bed in home_clover/back
	k.indoor_world.stand_up_for(k, "clover", true)
	var cl_sleep_r := _gw_submit(gw, cd_cl, "clover", "set_rest", {"mode": "sleep", "uid": "p5_hb_bed"})
	_assert(bool(cl_sleep_r.get("ok", false)), "R1.P1-7 setup Clover sleeping in home_clover/back", cl_sleep_r)
	k.harbor_net.server_base_url = "http://127.0.0.1:19999"
	var early_start: Dictionary = k.home_visit.start(false, "ABCDEF", true, cid3)
	_assert(bool(early_start.get("ok", false)), "R1.P1-7 early VISIT_HOME start accepted", early_start)
	k.home_visit.finish("提前取消")
	k.harbor_net.server_base_url = ""
	var cl_pres_early: Dictionary = k.indoor_world.get_presence("clover")
	_assert(
		k.indoor_world.is_in_room("clover", "home_clover", "back")
		and String(cl_pres_early.get("activity", "")) == "sleep"
		and not k.player_actor.visible,
		"R1.P1-7 early VISIT_HOME abort preserves Clover indoor sleep and restores player_actor.visible=false!",
		{"pres": cl_pres_early, "pa_vis": k.player_actor.visible}
	)

	# --- P0-2, P1-4(VISIT), P1-5, P1-6, P1-7(install), P1-9, P1-10, P1-11 during VISIT_HOME ---
	# Put stay-behind starter_uchi indoors in home_clover/main to verify P0-2 never spawns our uchi in host house!
	_place_resident_near_cell(k, "starter_uchi", k.get_home_door_cell("home_clover"))
	k.indoor_world.enter_home_for(k, "starter_uchi", "home_clover", "main", "front", true)
	var orig_nm := k.tile_map.island_name
	k.tile_map.island_name = "远方客岛R1"
	# Ensure host cabin clothes stock has a wearable item
	var guest_pkt := IsleHomeSnapshotScript.pack(k)
	k.tile_map.island_name = orig_nm
	var guest_view := IsleHomeSnapshotScript.decode(guest_pkt.manifest, guest_pkt.blobs)

	k.take_player_control(cid3)
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.tier = "full"
	k.traveling_cid = cid3
	k.controlled_cid = cid3
	k.view_cid = cid3
	k.harbor_net.current_room_id = "home-P5R1"
	_assert(k.home_visit.scene.install(k, guest_view), "R1.VISIT installed guest scene")
	k.home_visit.scene.bind_scene(k, true, true)
	k.bake_resident_appearance_onto_actor(k.player_actor, cid3)
	k._sync_player_handheld_prop()

	# P1-7: IsleGuestScene.install preserved stay-behind Clover's sleep activity & bed seat!
	var cl_pres_inst: Dictionary = k.indoor_world.get_presence("clover")
	_assert(
		k.indoor_world.is_in_room("clover", "home_clover", "back")
		and String(cl_pres_inst.get("activity", "")) == "sleep"
		and not (cl_pres_inst.get("seat", {}) as Dictionary).is_empty(),
		"R1.P1-7 IsleGuestScene.install preserves stay-behind Clover sleep activity and bed seat!",
		cl_pres_inst
	)

	# P0-2: Entering, switching rooms, sitting, and exiting host house (home:player) during VISIT_HOME!
	var eh_guest := k.enter_player_home("main")
	_assert(
		bool(eh_guest.get("ok", false))
		and k.is_interior_active()
		and k.interior_stage.site_id == "home:player"
		and k.indoor_world.is_in_room("clover", "home_clover", "back")
		and not k.interior_stage._indoor_npc_actors.has("starter_uchi")
		and k.view_cid == cid3
		and k.controlled_cid == cid3,
		"R1.P0-2 entering guest home:player preserves Clover indoor_world, spawns 0 main NPCs, and keeps view_cid=c3",
		{"eh": eh_guest, "cl_room": k.indoor_world.get_room_id("clover"), "has_uchi": k.interior_stage._indoor_npc_actors.has("starter_uchi"), "view_cid": k.view_cid}
	)
	var sw_guest := k.switch_interior_room("back")
	_assert(
		bool(sw_guest.get("ok", false))
		and k.interior_stage.room_id == "back"
		and k.view_cid == cid3
		and k.indoor_world.is_in_room("clover", "home_clover", "back"),
		"R1.P0-2 switch_interior_room on guest home:player keeps view_cid=c3 & Clover untouched",
		sw_guest
	)
	var ex_guest := k.exit_interior()
	_assert(
		bool(ex_guest.get("ok", false))
		and not k.is_interior_active()
		and k.player_actor.visible
		and k.view_cid == cid3
		and k.controlled_cid == cid3
		and k.indoor_world.is_in_room("clover", "home_clover", "back"),
		"R1.P0-2 exiting guest home:player keeps player_actor visible, view_cid=c3, and Clover still indoors!",
		{"ex": ex_guest, "pa_vis": k.player_actor.visible, "view_cid": k.view_cid, "cl_in": k.indoor_world.is_indoors("clover")}
	)
	# Also verify Gateway enter_home / go_room / sit / stand_up / leave_home for traveling c3 on VISIT_HOME!
	k.release_player_control()
	var gw_eh_v := _gw_submit(gw, cd_c3, cid3, "enter_home", {"room_id": "main"})
	var gw_sit_v := _gw_submit(gw, cd_c3, cid3, "sit", {})
	var gw_su_v := _gw_submit(gw, cd_c3, cid3, "stand", {})
	var gw_gr_v := _gw_submit(gw, cd_c3, cid3, "go_room", {"room_id": "back"})
	var gw_lh_v := _gw_submit(gw, cd_c3, cid3, "leave_home", {})
	_assert(
		bool(gw_eh_v.get("ok", false))
		and bool(gw_sit_v.get("ok", false))
		and bool(gw_su_v.get("ok", false))
		and bool(gw_gr_v.get("ok", false))
		and bool(gw_lh_v.get("ok", false))
		and k.player_actor.visible
		and k.indoor_world.is_in_room("clover", "home_clover", "back"),
		"R1.P0-2 Gateway enter_home/sit/stand_up/go_room/leave_home work on guest home:player without touching indoor_world!",
		{"eh": gw_eh_v, "sit": gw_sit_v, "su": gw_su_v, "gr": gw_gr_v, "lh": gw_lh_v}
	)
	k.take_player_control(cid3)

	# P1-5: Non-Clover traveler ocean swimming on Guest Island uses c3's wetsuit & guest indoor state (NOT Clover's!)
	var sw_spot := _find_beach_swim_entry(k.tile_map, k.tile_nav, k.sea_field)
	_assert(not sw_spot.is_empty(), "R1.P1-5 found Guest Island beach swim entry")
	if not sw_spot.is_empty():
		var beach_c: Vector2i = sw_spot["beach"] as Vector2i
		var sea_c: Vector2i = sw_spot["sea"] as Vector2i
		k.teleport_player_to_cell(beach_c)
		var ew_r := k.enter_water(sea_c)
		_assert(
			bool(ew_r.get("ok", false))
			and k.is_resident_swimming(cid3)
			and not k.is_resident_swimming("clover"),
			"R1.P1-5 Guest Island enter_water uses c3 wetsuit (ignores stay-behind Clover indoor/closet) & isolates is_resident_swimming!",
			ew_r
		)
		# P1-10: While traveler swims, stay-behind Clover observe reports swimming.in_water=false!
		var obs_cl_sw: Dictionary = (gw._handle_observe("clover") as Dictionary).get("isle", {}) as Dictionary
		_assert(not bool((obs_cl_sw.get("swimming", {}) as Dictionary).get("in_water", true)), "R1.P1-10 stay-behind Clover observe does NOT leak traveler swimming state", obs_cl_sw.get("swimming", {}))
		for _sw_f in range(45):
			k._process(0.025)
		var exw_r := k.exit_water(beach_c)
		_assert(bool(exw_r.get("ok", false)), "R1.P1-5 Guest Island exit_water succeeds for traveling c3", exw_r)
		k.force_land_from_swim()

	# P1-4 (VISIT_HOME) + P1-10 (fishing_state + social_cue): Gateway cast_line + reel_in + stay-behind isolation!
	var v_fish_spot := _find_shore_and_water(k.tile_map, k.tile_nav, k.fishing)
	_assert(not v_fish_spot.is_empty(), "R1.P1-4 found Guest Island shore+water cell")
	if not v_fish_spot.is_empty():
		var vs_c: Vector2i = v_fish_spot["stand"] as Vector2i
		var vw_c: Vector2i = v_fish_spot["water"] as Vector2i
		k.teleport_player_to_cell(vs_c)
		k.release_player_control()
		var v_gw_cast := _gw_submit(gw, cd_c3, cid3, "cast_line", {"cx": vw_c.x, "cz": vw_c.y})
		_assert(bool(v_gw_cast.get("ok", false)) and k.fishing.is_resident_casting(cid3), "R1.P1-4 VISIT_HOME Gateway cast_line succeeds for non-Clover traveler!", v_gw_cast)
		# Also put manual cast active briefly to confirm stay-behind Clover observe NEVER leaks fishing_state!
		k.cancel_resident_cast(cid3)
		k.take_player_control(cid3)
		k._last_context_target = {"kind": "cast_rod", "water_cell": vw_c}
		k._execute_context_target_action(k._last_context_target)
		var obs_cl_f: Dictionary = (gw._handle_observe("clover") as Dictionary).get("isle", {}) as Dictionary
		_assert(String(obs_cl_f.get("fishing_state", "")) == "idle", "R1.P1-10 stay-behind Clover observe reports fishing_state=idle while traveler casts", obs_cl_f.get("fishing_state", ""))
		k.cancel_resident_cast(cid3)

	var sb_sc_r := _gw_submit(gw, cd_cl, "clover", "social_cue", {"op": "show", "ref_uid": "woodcraft"})
	_assert(not bool(sb_sc_r.get("ok", true)) and String(sb_sc_r.get("reason", "")) == "unavailable_during_travel", "R1.P1-10 stay-behind social_cue rejected with unavailable_during_travel", sb_sc_r)

	# P1-6: Non-Clover Guest Cabin shopping (quote uses c3 wallet while Clover has 0G; trade wearable + gateway buy_display!)
	var main_sess_v: IsleSession = k.get_main_session()
	main_sess_v.commit_op("system", "r1_p1_6_zero_cl", func() -> Dictionary:
		k.wallet.pocket_bells = 0
		k.wallet.abd_bells = 0
		wl3.pocket_bells = 25000
		return {"ok": true}
	)
	IsleCabinUiScript.enter(k)
	k.switch_interior_room("clothes")
	var cloth_iid := ""
	var cloth_uid := ""
	for g_id in k.villagers.cabin.rooms.get("clothes", []):
		var gid_s := String(g_id)
		if k.villagers.cabin.stock.has(gid_s) and not cl3.owns(gid_s, 0):
			cloth_iid = gid_s
			cloth_uid = String(k.villagers.cabin.stock[gid_s])
			break
	_assert(not cloth_iid.is_empty(), "R1.P1-6 found unowned wearable display in guest cabin:clothes")
	if not cloth_iid.is_empty():
		var q_c3 := IsleCabinUiScript._quote(k, {"id": cloth_iid, "uid": cloth_uid, "dye": 0})
		_assert(String(q_c3.get("status", "")) != "余额不足", "R1.P1-6 CabinUi._quote uses traveling c3 wallet (25,000 G), NOT Clover's 0 G!", q_c3)
		var bells_before_buy := int(wl3.pocket_bells) + int(wl3.abd_bells)
		IsleCabinUiScript.trade(k, {"id": cloth_iid, "uid": cloth_uid, "dye": 0, "wear_now": true, "price": int(k.db.get_item(cloth_iid).get("buy_price", 0))}, true, cid3)
		_assert(
			cl3.owns(cloth_iid, 0)
			and (int(wl3.pocket_bells) + int(wl3.abd_bells)) < bells_before_buy
			and String(k.player_actor.character_spec.get("name", "")) == "小星",
			"R1.P1-6 CabinUi.trade buys wearable into c3 closet, debits c3 wallet, and keeps 小星 appearance!",
			{"owns": cl3.owns(cloth_iid, 0), "bells": int(wl3.pocket_bells) + int(wl3.abd_bells), "spec_name": k.player_actor.character_spec.get("name", "")}
		)
	# Also verify Gateway buy_display wearable for traveling c3!
	var cloth_iid2 := ""
	var cloth_uid2 := ""
	for g_id2 in k.villagers.cabin.rooms.get("clothes", []):
		var gid_s2 := String(g_id2)
		if gid_s2 != cloth_iid and k.villagers.cabin.stock.has(gid_s2) and not cl3.owns(gid_s2, 0):
			cloth_iid2 = gid_s2
			cloth_uid2 = String(k.villagers.cabin.stock[gid_s2])
			break
	if not cloth_iid2.is_empty():
		k.release_player_control()
		var gw_buy_r := _gw_submit(gw, cd_c3, cid3, "buy_display", {"item_id": cloth_iid2, "stock_id": cloth_uid2, "to_closet": true, "wear_now": true, "dye": 0})
		_assert(bool(gw_buy_r.get("ok", false)) and cl3.owns(cloth_iid2, 0) and String(k.player_actor.character_spec.get("name", "")) == "小星", "R1.P1-6 Gateway buy_display wearable works for traveling c3 & keeps 小星 appearance!", gw_buy_r)
		k.take_player_control(cid3)
	k.exit_interior()

	# P1-9: Stay-behind set_rest & advance_non_hero_bodies use main clock & main villagers (NOT +8h guest clock/villagers!)
	var main_clk: IsleClock = k.get_main_module("clock") as IsleClock
	var main_vil: IsleVillagers = k.get_main_module("villagers") as IsleVillagers
	var main_utc_before := int(main_clk.get_effective_utc_sec())
	k.clock.fixed_offset_sec = int(main_clk.fixed_offset_sec) + 28800
	var guest_utc_now := int(k.clock.get_effective_utc_sec())
	var guest_serial_0 := int(k.villagers.life.serial)
	var main_serial_0 := int(main_vil.life.serial)
	var uchi_bd := k.get_resident_body("starter_uchi")
	uchi_bd.energy = 20.0
	var cd_uchi := _ensure_gw_lease(gw, "starter_uchi")
	var uchi_sleep_r := _gw_submit(gw, cd_uchi, "starter_uchi", "set_rest", {"mode": "sleep"})
	_assert(
		bool(uchi_sleep_r.get("ok", false))
		and int(k.villagers.life.serial) == guest_serial_0
		and int(main_vil.life.serial) > main_serial_0
		and absi(int(uchi_bd.sleep_at) - main_utc_before) < 60
		and absi(int(uchi_bd.sleep_at) - guest_utc_now) > 20000,
		"R1.P1-9 stay-behind set_rest writes main diary & main clock UTC (0 guest leak!)",
		{"r": uchi_sleep_r, "guest_s": k.villagers.life.serial, "main_s": main_vil.life.serial, "sleep_at": uchi_bd.sleep_at, "main_utc": main_utc_before, "guest_utc": guest_utc_now}
	)
	k._non_hero_body_last_utc = main_utc_before
	var adv_r := k.advance_non_hero_bodies(0.1, false)
	_assert(
		float(adv_r.get("seconds", 99999.0)) < 60.0
		and String(uchi_bd.mode) == "sleep"
		and float(uchi_bd.energy) < 50.0,
		"R1.P1-9 advance_non_hero_bodies uses main clock (NOT +8h host timezone jump!)",
		{"adv": adv_r, "mode": uchi_bd.mode, "energy": uchi_bd.energy}
	)

	# P1-11: IsleMaiBotCompanion loads saved resident profile & polls main villagers during VISIT_HOME!
	comp.set_bound_resident(cid3)
	var loaded_p11 := comp.get_messages()
	var found_p11 := false
	for mv in loaded_p11:
		if mv is Dictionary and String((mv as Dictionary).get("text", "")) == "R1主岛私聊记录":
			found_p11 = true
			break
	_assert(
		not comp._resolve_slot_name().is_empty()
		and not comp._storage_read_path_for(cid3).is_empty()
		and not comp._storage_path_for(cid3).is_empty()
		and found_p11,
		"R1.P1-11 IsleMaiBotCompanion loads & persists real main-slot profile during VISIT_HOME!",
		{"slot": comp._resolve_slot_name(), "read": comp._storage_read_path_for(cid3), "msgs": loaded_p11.size()}
	)
	comp._seed_life_serial_cursor()
	_assert(comp._last_seen_life_serial == int(main_vil.life.serial) and comp._last_seen_life_serial > 0, "R1.P1-11 MaiBotCompanion life cursor seeds from main-island villagers during VISIT_HOME", [comp._last_seen_life_serial, main_vil.life.serial])

	k.home_visit.finish("结束R1回归测试")
	await _teardown_game(game)


# =============================================================================
# 7. PHASE 5E: Round 2 Adversarial Regression Suite (All 6 Findings)
# =============================================================================
func _check_round2_adversarial_regressions() -> void:
	var save_dir := _temp_root.path_join("p5_r2_adv")
	var env := await _mount_game_and_boot(save_dir, "slot_1", 20260566)
	var game: Control = env["game"] as Control
	var k: IsleKernel = env["k"] as IsleKernel
	var setup := await _setup_tri_resident_two_home_world(k)
	var cid3 := String(setup["cid3"])
	var gw := k.resident_gateway
	var cd_cl := _ensure_gw_lease(gw, "clover")
	var pk1 := k.get_resident_pockets("clover")
	var pk3 := k.get_resident_pockets(cid3)

	# Give both Clover and cid3 rod + net + outdoor chair, set distinct island name, keep Clover OUTDOORS with rod equipped
	k.session.commit_op("system", "r2_prep", func() -> Dictionary:
		k.onboarding.island_name = "星尘主岛"
		k.tile_map.island_name = "星尘主岛"
		pk1.add_item("tool_flimsy_rod", 1)
		pk3.add_item("tool_flimsy_rod", 1)
		pk3.add_item("tool_flimsy_net", 1)
		pk3.add_item("furn_wooden_chair", 1)
		var cl_rod_sl := pk1.find_first_tool_slot("tool_flimsy_rod")
		if cl_rod_sl >= 0:
			pk1.equip_slot(cl_rod_sl)
		var c3_rod_sl := pk3.find_first_tool_slot("tool_flimsy_rod")
		if c3_rod_sl >= 0:
			pk3.equip_slot(c3_rod_sl)
		return {"ok": true}
	)
	k._sync_player_handheld_prop()

	# --- Part 1: Harbor Excursion as cid3 (R2-P1-1, R2-P1-2 Harbor, R2-P1-4 Harbor, R2-P2-1 Harbor, R2-P2-2 Desktop Pet) ---
	k.take_player_control(cid3)
	var dep := k.depart_to_harbor(true, cid3)
	_assert(bool(dep.get("ok", false)) and k.get_traveler_cid() == cid3, "R2.1 cid3 departed to Harbor while Clover stayed outdoors", dep)

	# R2-P2-2: Desktop Pet mirroring outdoor stay-behind Clover preserves equipped handheld catalog prop ("fishing_rod_flimsy") & bubble!
	var pet: IsleDesktopPetMode = k.desktop_pet_mode
	_assert(pet != null, "R2.P2-2 desktop_pet_mode available")
	pet.allow_headless_sim_for_test = true
	pet.set_pet_resident("clover")
	var sb_cl_act := k.get_stay_behind_actor("clover")
	if sb_cl_act != null:
		sb_cl_act.active_bubble_info = {"emote": "music", "text": "", "ttl": 2.0}
	var src_cl := pet._resolve_pet_source_actor(true)
	_assert(
		src_cl != null
		and src_cl != k.player_actor
		and String(src_cl.equipped_prop_id) == "fishing_rod_flimsy"
		and String(src_cl.active_bubble_info.get("emote", "")) == "music",
		"R2.P2-2 Desktop Pet mirroring outdoor stay-behind Clover syncs catalog prop fishing_rod_flimsy & bubble!",
		{"same_pa": src_cl == k.player_actor, "prop": src_cl.equipped_prop_id if src_cl != null else "", "bub": src_cl.active_bubble_info if src_cl != null else {}}
	)
	pet._ensure_stage_built()
	var pet_cat: ValleyCatalog = game.get("catalog") as ValleyCatalog
	pet._mirror_actor.sync_desktop_pet_mirror_from(src_cl, 0.0, pet_cat, 0, 0.0, 0.0, 0.0, 0.24, false, -12.0, true, true)
	_assert(
		String(pet._mirror_actor.equipped_prop_id) == "fishing_rod_flimsy",
		"R2.P2-2 Desktop Pet _mirror_actor equips fishing_rod_flimsy for outdoor stay-behind Clover!",
		pet._mirror_actor.equipped_prop_id
	)
	# Unequip Clover's rod -> standby & mirror clear prop cleanly!
	var cl_rod_slot_saved := pk1.equipped_slot
	pk1.equip_slot(-1)
	var src_cl_empty := pet._resolve_pet_source_actor(false)
	pet._mirror_actor.sync_desktop_pet_mirror_from(src_cl_empty, 0.0, pet_cat, 0, 0.0, 0.0, 0.0, 0.24, false, -12.0, true, true)
	_assert(
		String(src_cl_empty.equipped_prop_id).is_empty() and String(pet._mirror_actor.equipped_prop_id).is_empty(),
		"R2.P2-2 Desktop Pet clears standby & mirror prop when outdoor stay-behind Clover unequips rod",
		[src_cl_empty.equipped_prop_id, pet._mirror_actor.equipped_prop_id]
	)
	pk1.equip_slot(cl_rod_slot_saved)

	# R2-P1-1 (Harbor): Hold-charge, manual cast_rod, bobber rendering, context prompt, click-to-reel, tick_all_fishing_casts, harbor_net, cancel-on-walk, stay-behind Clover unblocked!
	var fake_net := FakeOnlineHarborNet.new()
	fake_net.force_online = true
	fake_net.net_state = IsleHarborNetClient.STATE_CONNECTED
	fake_net.current_room_id = "harbor-R2"
	fake_net.record_sent_for_test = true
	var orig_net := k.harbor_net
	k.harbor_net = fake_net
	k._harbor_net = fake_net

	var hmap: IsleTileMap = k.harbor_excursion.harbor_map
	var hnav: IsleTileNav = k.harbor_excursion.harbor_nav
	var hb_spot := _find_shore_and_water(hmap, hnav, k.fishing)
	_assert(not hb_spot.is_empty(), "R2.P1-1 found Harbor shore+water spot")
	var hb_stand: Vector2i = hb_spot["stand"] as Vector2i
	var hb_water: Vector2i = hb_spot["water"] as Vector2i
	var hb_water_w: Vector3 = hmap.cell_center_world(hb_water.x, hb_water.y)
	k.teleport_player_to_cell(hb_stand)
	k.player_controller.face_world_point(hb_water_w)

	# (a) Hold-charge cast -> isolated to cid3, bobber visible on primary node, harbor_net sends "cast", walk cancels cast!
	k._on_rod_charge_started(Vector2.ZERO, {"ok": true, "pos": hb_water_w, "cell": hb_water})
	k._fish_charge_valid = true
	k._fish_charge_target = hb_water_w
	k._on_rod_charge_released(Vector2.ZERO, {"ok": true, "pos": hb_water_w, "cell": hb_water})
	var sent_cast := false
	for sp_v in fake_net.sent_frames_log:
		var sp := sp_v as Dictionary
		if String(sp.get("t", "")) == "fish" and String(sp.get("phase", "")) == "cast":
			sent_cast = true
			break
	_assert(
		k.fishing.is_resident_casting(cid3)
		and not k.fishing.is_resident_casting("clover")
		and k.fishing.cast_state == "idle"
		and sent_cast
		and k.world_props._bobber_node != null
		and k.world_props._bobber_node.visible
		and k.world_props._extra_bobbers.is_empty(),
		"R2.P1-1a Harbor hold-charge cast isolates into cid3 slot, renders primary bobber, and sends harbor_net cast!",
		{"c3": k.fishing.is_resident_casting(cid3), "cl": k.fishing.is_resident_casting("clover"), "sent_cast": sent_cast, "bob": k.world_props._bobber_node != null and k.world_props._bobber_node.visible, "extra": k.world_props._extra_bobbers.size()}
	)
	# Cancel-on-walk clears cid3's cast and sends harbor_net "cancel"
	fake_net.sent_frames_log.clear()
	k._dispatch_rimworld_action({"kind": "walk", "stand_pos": hmap.cell_center_world(hb_stand.x, hb_stand.y)})
	var sent_cancel_walk := false
	for sp_w in fake_net.sent_frames_log:
		var spw := sp_w as Dictionary
		if String(spw.get("t", "")) == "fish" and String(spw.get("phase", "")) == "cancel":
			sent_cancel_walk = true
			break
	_assert(
		not k.fishing.is_resident_casting(cid3)
		and sent_cancel_walk
		and (k.world_props._bobber_node == null or not k.world_props._bobber_node.visible),
		"R2.P1-1b Walking aborts cid3 manual cast, hides bobber, and sends harbor_net cancel!",
		{"c3": k.fishing.is_resident_casting(cid3), "sent_cancel": sent_cancel_walk}
	)

	# (b) Manual cast_rod -> does NOT block stay-behind Clover enter_home, MaiBotContext accurate, context prompt + click-to-reel + bite hook + reel_fish!
	fake_net.sent_frames_log.clear()
	k.teleport_player_to_cell(hb_stand)
	k.player_controller.face_world_point(hb_water_w)
	k._last_context_target = {"kind": "cast_rod", "water_cell": hb_water}
	k._execute_context_target_action(k._last_context_target)
	var snap_c3_fish: Dictionary = IsleMaiBotContextScript.build_snapshot(k, cid3)
	var snap_cl_fish: Dictionary = IsleMaiBotContextScript.build_snapshot(k, "clover")
	_place_resident_near_cell(k, "clover", k.get_home_door_cell("home_clover"))
	var sb_cl_enter := _gw_submit(gw, cd_cl, "clover", "enter_home", {"home_id": "home_clover", "room_id": "main"})
	_assert(
		k.fishing.is_resident_casting(cid3)
		and not k.fishing.is_resident_casting("clover")
		and bool(sb_cl_enter.get("ok", false))
		and String(snap_c3_fish.get("activity", "")) == "正在水边钓鱼"
		and String(snap_cl_fish.get("activity", "")) != "正在水边钓鱼",
		"R2.P1-1c Harbor manual cast_rod isolates cid3 slot, keeps stay-behind Clover enter_home unblocked, and reports accurate MaiBotContext!",
		{"c3_cast": k.fishing.is_resident_casting(cid3), "cl_cast": k.fishing.is_resident_casting("clover"), "sb_enter": sb_cl_enter, "c3_act": snap_c3_fish.get("activity", ""), "cl_act": snap_cl_fish.get("activity", "")}
	)
	_gw_submit(gw, cd_cl, "clover", "leave_home", {})

	# Context prompt & world-click resolve "reel_fish" on cid3 cast
	k._ctx_prompt_sig = ""
	k._update_context_prompt(hb_stand, 0.2)
	var rw_acts := k.resolve_world_actions({"ok": true, "pos": hb_water_w, "cell": hb_water})
	_assert(
		not k._nearby_entries.is_empty()
		and String(k._nearby_entries[0].get("key", "")) == "reel_fish"
		and not rw_acts.is_empty()
		and String(rw_acts[0].get("kind", "")) == "reel_fish",
		"R2.P1-1d Context prompt & world click prioritize reel_fish for traveling cid3 manual cast",
		{"nearby": k._nearby_entries, "rw": rw_acts}
	)

	# Simulate nibble -> bite via tick_all_fishing_casts -> sends harbor_net "hook", then manual reel_fish lands in pk3!
	var sh_hb := k.fishing.spawn_shadow_at(hb_water, hmap, k.db, "north", 7, 14, false, k.session.world_seed)
	var sh_hb_uid := String(sh_hb.get("uid", ""))
	var sh_hb_fid := String(sh_hb.get("fish_id", ""))
	var cs_c3 := k.fishing.get_cast_state(cid3)
	cs_c3["cast_state"] = "waiting"
	cs_c3["hooked_shadow_uid"] = sh_hb_uid
	cs_c3["nibbles_remaining"] = 0
	cs_c3["state_timer"] = 0.01
	if k.fishing.active_shadows.has(sh_hb_uid):
		(k.fishing.active_shadows[sh_hb_uid] as Dictionary)["claimed_by_cid"] = cid3
		(k.fishing.active_shadows[sh_hb_uid] as Dictionary)["ai_state"] = "waiting"
	fake_net.sent_frames_log.clear()
	k.tick_all_fishing_casts(0.05, hmap)
	var sent_hook := false
	for sp_h in fake_net.sent_frames_log:
		var sph := sp_h as Dictionary
		if String(sph.get("t", "")) == "fish" and String(sph.get("phase", "")) == "hook":
			sent_hook = true
			break
	k._ctx_prompt_sig = ""
	k._update_context_prompt(hb_stand, 0.2)
	var bite_prompt_lbl := String(k._nearby_entries[0].get("label", "")) if not k._nearby_entries.is_empty() else ""
	_assert(
		sent_hook
		and String(k.fishing.get_cast_state(cid3).get("cast_state", "")) == "biting"
		and bite_prompt_lbl == "立即收杆！",
		"R2.P1-1e tick_all_fishing_casts emits harbor_net hook & biting prompt for non-Clover traveler!",
		{"sent_hook": sent_hook, "st": k.fishing.get_cast_state(cid3).get("cast_state", ""), "lbl": bite_prompt_lbl}
	)
	var c3_fish_0 := pk3.count_item(sh_hb_fid)
	var cl_fish_0 := pk1.count_item(sh_hb_fid)
	k._last_context_target = {"kind": "reel_fish"}
	k._execute_context_target_action(k._last_context_target)
	_assert(
		pk3.count_item(sh_hb_fid) == c3_fish_0 + 1
		and pk1.count_item(sh_hb_fid) == cl_fish_0
		and not k.fishing.is_resident_casting(cid3)
		and not k.fishing.is_resident_casting("clover"),
		"R2.P1-1f Manual reel_fish lands Harbor catch strictly into cid3 pockets (0 to clover)!",
		{"c3": pk3.count_item(sh_hb_fid), "cl": pk1.count_item(sh_hb_fid)}
	)

	# R2-P1-4 (Harbor): companion_moment blocked on Harbor
	k.hero_life.player_hold = 0.0
	k.companion_moment.cooldown_sec = 0.0
	_assert(
		not k.companion_moment.can_trigger_moment(k, "first_catch", true),
		"R2.P1-4a IsleCompanionMoment.can_trigger_moment returns false on Harbor"
	)

	# Restore net & return from Harbor -> R2-P2-1 diary entry attributes to cid3 (NOT clover!) & restores player_actor.char_id="clover"!
	k.harbor_net = orig_net
	k._harbor_net = orig_net
	fake_net.free()
	var ret_hb := k.return_from_harbor()
	_assert(bool(ret_hb.get("ok", false)), "R2.P2-1 returned from Harbor")
	var last_hb_entry: Dictionary = {}
	for ev_i in range(k.villagers.life.entries.size() - 1, -1, -1):
		var ev_d := k.villagers.life.entries[ev_i] as Dictionary
		if String(ev_d.get("kind", "")) == "harbor":
			last_hb_entry = ev_d
			break
	_assert(
		not last_hb_entry.is_empty()
		and (last_hb_entry.get("participants", []) as Array) == [cid3]
		and String(k.player_actor.char_id) == "clover",
		"R2.P2-1a return_from_harbor attributes Life Diary entry to returning cid3 (NOT clover!) & restores player_actor.char_id=clover",
		{"entry": last_hb_entry, "pa_cid": k.player_actor.char_id}
	)

	# --- Part 2: VISIT_HOME as cid3 (R2-P1-1 Guest, R2-P1-2 MaiBotContext, R2-P1-3 Outdoor Decor, R2-P1-4 Bug/Dive Moment, R2-P2-1 Finish Diary) ---
	var saved_island_nm := k.tile_map.island_name
	k.tile_map.island_name = "好友热带岛"
	var guest_pkt := IsleHomeSnapshotScript.pack(k)
	k.tile_map.island_name = saved_island_nm
	var guest_view := IsleHomeSnapshotScript.decode(guest_pkt.manifest, guest_pkt.blobs)

	k.take_player_control(cid3)
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.tier = "full"
	k.traveling_cid = cid3
	k.controlled_cid = cid3
	k.view_cid = cid3
	k.harbor_net.current_room_id = "home-P5R2"
	_assert(k.home_visit.scene.install(k, guest_view), "R2.2 installed VISIT_HOME guest scene")
	k.home_visit.scene.bind_scene(k, true, true)
	k.bake_resident_appearance_onto_actor(k.player_actor, cid3)
	k._sync_player_handheld_prop()

	# Shift host clock by +1 day +8 hours (+115200s) so BOTH hour AND date differ unmistakably from main island!
	var main_clk: IsleClock = k.get_main_module("clock") as IsleClock
	var main_dt := main_clk.get_datetime()
	var main_hh := "%02d:" % int(main_dt.get("hour", 0))
	var main_date_str := main_clk.get_date_key_string()
	k.clock.fixed_offset_sec = int(main_clk.fixed_offset_sec) + 115200
	var guest_dt := k.clock.get_datetime()
	var guest_hh := "%02d:" % int(guest_dt.get("hour", 0))
	var guest_date_str := k.clock.get_date_key_string()
	_assert(main_hh != guest_hh and main_date_str != guest_date_str, "R2.P1-2 setup distinct main vs guest hour & date", {"main": [main_date_str, main_hh], "guest": [guest_date_str, guest_hh]})

	# R2-P1-2: MaiBotContext during VISIT_HOME (host island name, stay-behind main clock, traveler activity)
	var snap_c3_v: Dictionary = IsleMaiBotContextScript.build_snapshot(k, cid3)
	var snap_cl_v: Dictionary = IsleMaiBotContextScript.build_snapshot(k, "clover")
	_assert(
		String(snap_c3_v.get("location", "")) == "做客·好友热带岛"
		and String(snap_c3_v.get("activity", "")) == "悠闲待机中"
		and String(snap_c3_v.get("time", "")).find(guest_hh) >= 0
		and String(snap_cl_v.get("time", "")).find(main_hh) >= 0
		and String(snap_cl_v.get("time", "")).find(guest_hh) < 0,
		"R2.P1-2a VISIT_HOME MaiBotContext reports host island name, traveler idle activity, guest clock for traveler, and MAIN clock for stay-behind Clover!",
		{"c3_loc": snap_c3_v.get("location"), "c3_act": snap_c3_v.get("activity"), "c3_t": snap_c3_v.get("time"), "cl_t": snap_cl_v.get("time")}
	)
	# Empty guest tile_map.island_name falls back to "好友岛屿" (NEVER visitor's own k.onboarding.island_name!)
	k.tile_map.island_name = ""
	var snap_c3_fb: Dictionary = IsleMaiBotContextScript.build_snapshot(k, cid3)
	k.tile_map.island_name = "好友热带岛"
	_assert(
		String(snap_c3_fb.get("location", "")) == "做客·好友岛屿",
		"R2.P1-2b Empty host island_name falls back to 做客·好友岛屿 (NEVER visitor's own island_name!)",
		snap_c3_fb.get("location", "")
	)

	# R2-P1-3: Outdoor workbench / place / edit bind outdoor_decor_ui.pockets to traveling cid3 & home to guest home!
	k.ui_root.open_outdoor_workbench()
	_assert(
		k.ui_root.outdoor_decor_ui.is_open
		and k.ui_root.outdoor_decor_ui.pockets == pk3
		and k.ui_root.outdoor_decor_ui.pockets != pk1
		and k.ui_root.outdoor_decor_ui.home == k.home
		and k.ui_root.outdoor_decor_ui.player_actor == k.player_actor,
		"R2.P1-3a open_outdoor_workbench binds outdoor_decor_ui.pockets to traveling cid3 (NOT Clover!)",
		{"open": k.ui_root.outdoor_decor_ui.is_open, "pk_is_c3": k.ui_root.outdoor_decor_ui.pockets == pk3, "pk_is_cl": k.ui_root.outdoor_decor_ui.pockets == pk1}
	)
	k.ui_root.outdoor_decor_ui.close_mode()
	var c3_chair_sl := -1
	for si in range(pk3.capacity):
		if String(pk3.get_slot(si).get("id", "")) == "furn_wooden_chair":
			c3_chair_sl = si
			break
	k.ui_root.open_outdoor_decor_place(c3_chair_sl, "furn_wooden_chair")
	_assert(
		k.ui_root.outdoor_decor_ui.pockets == pk3 and k.ui_root.outdoor_decor_ui.home == k.home,
		"R2.P1-3b open_outdoor_decor_place binds outdoor_decor_ui.pockets to traveling cid3!",
		{"pk_is_c3": k.ui_root.outdoor_decor_ui.pockets == pk3}
	)
	k.ui_root.outdoor_decor_ui.close_mode()
	k.ui_root.open_outdoor_decor_edit("nonexistent_pid")
	_assert(
		k.ui_root.outdoor_decor_ui.pockets == pk3 and k.ui_root.outdoor_decor_ui.home == k.home,
		"R2.P1-3c open_outdoor_decor_edit binds outdoor_decor_ui.pockets to traveling cid3!",
		{"pk_is_c3": k.ui_root.outdoor_decor_ui.pockets == pk3}
	)
	k.ui_root.outdoor_decor_ui.close_mode()

	# R2-P1-1 (Guest Island): manual cast_rod & reel_fish isolate cid3 slot and record MAIN clock date!
	var g_spot := _find_shore_and_water(k.tile_map, k.tile_nav, k.fishing)
	_assert(not g_spot.is_empty(), "R2.P1-1g found Guest Island shore+water spot")
	if not g_spot.is_empty():
		var gs_c: Vector2i = g_spot["stand"] as Vector2i
		var gw_c: Vector2i = g_spot["water"] as Vector2i
		k.teleport_player_to_cell(gs_c)
		k.player_controller.face_world_point(k.tile_map.cell_center_world(gw_c.x, gw_c.y))
		k._last_context_target = {"kind": "cast_rod", "water_cell": gw_c}
		k._execute_context_target_action(k._last_context_target)
		_assert(
			k.fishing.is_resident_casting(cid3) and not k.fishing.is_resident_casting("clover"),
			"R2.P1-1g Guest Island manual cast_rod isolates cid3 slot (NOT clover)"
		)
		var sh_g := k.fishing.spawn_shadow_at(gw_c, k.tile_map, k.db, "north", 6, 10, false, k.session.world_seed)
		var sh_g_uid := String(sh_g.get("uid", ""))
		var sh_g_fid := String(sh_g.get("fish_id", ""))
		var cs_g := k.fishing.get_cast_state(cid3)
		cs_g["cast_state"] = "biting"
		cs_g["hooked_shadow_uid"] = sh_g_uid
		if k.fishing.active_shadows.has(sh_g_uid):
			(k.fishing.active_shadows[sh_g_uid] as Dictionary)["claimed_by_cid"] = cid3
		var main_vil_r2: IsleVillagers = k.get_main_module("villagers") as IsleVillagers
		var c3_gf0 := pk3.count_item(sh_g_fid)
		var cl_gf0 := pk1.count_item(sh_g_fid)
		var main_stamp_exp := "%02d/%02d" % [int(main_dt.get("month", 1)), int(main_dt.get("day", 1))]
		k._last_context_target = {"kind": "reel_fish"}
		k._execute_context_target_action(k._last_context_target)
		var last_fish_ev: Dictionary = {}
		if main_vil_r2 != null and main_vil_r2.life != null:
			for ev_f in range(main_vil_r2.life.entries.size() - 1, -1, -1):
				var efd := main_vil_r2.life.entries[ev_f] as Dictionary
				if String(efd.get("kind", "")) == "fish":
					last_fish_ev = efd
					break
		_assert(
			pk3.count_item(sh_g_fid) == c3_gf0 + 1
			and pk1.count_item(sh_g_fid) == cl_gf0
			and not k.fishing.is_resident_casting(cid3)
			and not k.fishing.is_resident_casting("clover")
			and bool(k.home_visit.facts.get("钓鱼", false))
			and (last_fish_ev.get("participants", []) as Array) == [cid3]
			and String(last_fish_ev.get("stamp", "")).begins_with(main_stamp_exp)
			and not k.companion_moment.is_moment_active(),
			"R2.P1-1h Guest Island manual reel_fish delivers to cid3, stamps main-island diary for cid3, and never spawns companion_moment!",
			{"c3": pk3.count_item(sh_g_fid), "cl": pk1.count_item(sh_g_fid), "ev": last_fish_ev, "exp_stamp": main_stamp_exp, "cm": k.companion_moment.is_moment_active()}
		)

	# R2-P1-4 (VISIT_HOME): first-catch bug (swing_net) with player_hold=0 does NOT leak companion_moment & records MAIN clock date!
	k.hero_life.player_hold = 0.0
	k.companion_moment.cooldown_sec = 0.0
	_assert(
		not k.companion_moment.can_trigger_moment(k, "first_catch", true),
		"R2.P1-4b IsleCompanionMoment.can_trigger_moment returns false during VISIT_HOME"
	)
	var net_sl_c3 := pk3.find_first_tool_slot("tool_flimsy_net")
	k.session.commit_op(cid3, "equip_tool", func() -> Dictionary:
		pk3.equip_slot(net_sl_c3)
		return {"ok": true}
	)
	k._sync_player_handheld_prop()
	var bug_test_id := "bug_common_butterfly"
	k.critterpedia.entries.erase(bug_test_id)
	k.critterpedia._rebuild_category_counts()
	var p_pos_b := k.player_actor.current_anchor_pos
	var fdir_b := k._get_facing_cell_dir()
	var bug_pos := p_pos_b + Vector3(float(fdir_b.x) * 1.1, 0.25, float(fdir_b.y) * 1.1)
	k.bugs.active_bugs["r2_test_bug"] = {
		"uid": "r2_test_bug",
		"bug_id": bug_test_id,
		"world_pos": bug_pos,
		"cell": IsleTileMap.world_to_cell(bug_pos.x, bug_pos.z),
		"state": "idle",
		"alert": 0.0,
		"habitat": "air",
	}
	var c3_bug0 := pk3.count_item(bug_test_id)
	var cl_bug0 := pk1.count_item(bug_test_id)
	k._last_context_target = {"kind": "swing_net"}
	k._execute_context_target_action(k._last_context_target)
	var bug_rec_date := String((k.critterpedia.entries.get(bug_test_id, {}) as Dictionary).get("first_date", ""))
	_assert(
		pk3.count_item(bug_test_id) == c3_bug0 + 1
		and pk1.count_item(bug_test_id) == cl_bug0
		and not k.companion_moment.is_moment_active()
		and bug_rec_date == main_date_str,
		"R2.P1-4c Guest Island first-catch bug lands in cid3, records MAIN clock date, and NEVER leaks companion_moment!",
		{"c3": pk3.count_item(bug_test_id), "cl": pk1.count_item(bug_test_id), "cm": k.companion_moment.is_moment_active(), "date": bug_rec_date, "exp": main_date_str}
	)

	# R2-P2-1 (VISIT_HOME): home_visit.finish() attributes Life Diary entry to traveling cid3 (NOT clover!)
	k.home_visit.people["peer_host"] = "阿明"
	k.home_visit.finish("结束R2串门验证")
	var last_vh_entry: Dictionary = {}
	for ev_j in range(k.villagers.life.entries.size() - 1, -1, -1):
		var ev_dj := k.villagers.life.entries[ev_j] as Dictionary
		if String(ev_dj.get("kind", "")) == "harbor":
			last_vh_entry = ev_dj
			break
	_assert(
		not last_vh_entry.is_empty()
		and (last_vh_entry.get("participants", []) as Array) == [cid3]
		and String(last_vh_entry.get("summary", "")).find("好友热带岛") >= 0
		and String(k.player_actor.char_id) == "clover",
		"R2.P2-1b VISIT_HOME finish() attributes Life Diary entry to traveling cid3 (NOT clover!) & restores player_actor.char_id=clover",
		{"entry": last_vh_entry, "pa_cid": k.player_actor.char_id}
	)

	await _teardown_game(game)


# =============================================================================
# 8. PHASE 5F: Round 3 Adversarial Regression Suite (R3-P2-1 & R3-P3-1)
# =============================================================================
func _check_round3_adversarial_regressions() -> void:
	var save_dir := _temp_root.path_join("p5_r3_adv")
	var env := await _mount_game_and_boot(save_dir, "slot_1", 20260577)
	var game: Control = env["game"] as Control
	var k: IsleKernel = env["k"] as IsleKernel
	var setup := await _setup_tri_resident_two_home_world(k)
	var cid3 := String(setup["cid3"])
	var pk1 := k.get_resident_pockets("clover")
	var pk3 := k.get_resident_pockets(cid3)

	k.session.commit_op("system", "r3_prep", func() -> Dictionary:
		pk1.add_item("tool_flimsy_rod", 1)
		pk1.add_item("tool_flimsy_net", 1)
		pk3.add_item("tool_flimsy_rod", 1)
		var prep_cl_rod_sl := pk1.find_first_tool_slot("tool_flimsy_rod")
		if prep_cl_rod_sl >= 0:
			pk1.equip_slot(prep_cl_rod_sl)
		var prep_c3_rod_sl := pk3.find_first_tool_slot("tool_flimsy_rod")
		if prep_c3_rod_sl >= 0:
			pk3.equip_slot(prep_c3_rod_sl)
		return {"ok": true}
	)
	k._sync_player_handheld_prop()

	# --- R3-P3-1 (Main Island): CabinUi.enter(k) cancels active Clover cast & clears player_actor._fishing_phase ---
	k.take_player_control("clover")
	var m_spot := _find_shore_and_water(k.tile_map, k.tile_nav, k.fishing)
	_assert(not m_spot.is_empty(), "R3.P3-1a found Main Island shore+water spot")
	if not m_spot.is_empty():
		var ms_c: Vector2i = m_spot["stand"] as Vector2i
		var mw_c: Vector2i = m_spot["water"] as Vector2i
		k.teleport_player_to_cell(ms_c)
		k.player_controller.face_world_point(k.tile_map.cell_center_world(mw_c.x, mw_c.y))
		k._last_context_target = {"kind": "cast_rod", "water_cell": mw_c}
		k._execute_context_target_action(k._last_context_target)
		_assert(
			k.fishing.is_resident_casting("clover") and not k.player_actor._fishing_phase.is_empty(),
			"R3.P3-1a Main Island Clover cast active before CabinUi.enter(k)",
			{"casting": k.fishing.is_resident_casting("clover"), "phase": k.player_actor._fishing_phase}
		)
		IsleCabinUiScript.enter(k)
		_assert(
			k.is_interior_active()
			and not k.fishing.is_resident_casting("clover")
			and k.player_actor._fishing_phase.is_empty(),
			"R3.P3-1b Main Island CabinUi.enter(k) cancels active Clover cast & clears player_actor._fishing_phase!",
			{"in": k.is_interior_active(), "casting": k.fishing.is_resident_casting("clover"), "phase": k.player_actor._fishing_phase}
		)
		k.exit_interior()

	# --- R3-P2-1: Desktop Pet standby prop cycle (rod -> net -> "" -> book) + exit_mode() leaves 0 orphan nodes ---
	k.take_player_control(cid3)
	var dep := k.depart_to_harbor(true, cid3)
	_assert(bool(dep.get("ok", false)) and k.get_traveler_cid() == cid3, "R3.P2-1a cid3 departed to Harbor while Clover stays outdoors", dep)

	var pet: IsleDesktopPetMode = k.desktop_pet_mode
	var pet_cat: ValleyCatalog = game.get("catalog") as ValleyCatalog
	pet.allow_headless_sim_for_test = true
	await process_frame
	var orph_base: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var ent_pet := k.enter_desktop_pet_mode("clover")
	_assert(bool(ent_pet.get("ok", false)) and pet.is_active, "R3.P2-1b Entered Desktop Pet Mode mirroring stay-behind Clover", ent_pet)

	# Step 1: fishing_rod_flimsy
	var cl_rod_sl := pk1.find_first_tool_slot("tool_flimsy_rod")
	pk1.equip_slot(cl_rod_sl)
	var src1 := pet._resolve_pet_source_actor(true)
	pet._mirror_actor.sync_desktop_pet_mirror_from(src1, 0.0, pet_cat, 0, 0.0, 0.0, 0.0, 0.24, false, -12.0, true, true)
	_assert(
		src1 == pet._standby_source_actor
		and src1.equipped_prop_id == "fishing_rod_flimsy"
		and src1.equipped_prop_node == null
		and pet._mirror_actor.equipped_prop_id == "fishing_rod_flimsy",
		"R3.P2-1c Standby step 1 (fishing_rod_flimsy): mirror matches & off-tree standby builds 0 prop nodes",
		{"sb_prop": src1.equipped_prop_id if src1 != null else "", "sb_node": src1.equipped_prop_node if src1 != null else null, "mirror": pet._mirror_actor.equipped_prop_id}
	)

	# Step 2: bug_net_flimsy
	var cl_net_sl := pk1.find_first_tool_slot("tool_flimsy_net")
	pk1.equip_slot(cl_net_sl)
	var src2 := pet._resolve_pet_source_actor(false)
	pet._mirror_actor.sync_desktop_pet_mirror_from(src2, 0.0, pet_cat, 0, 0.0, 0.0, 0.0, 0.24, false, -12.0, true, true)
	_assert(
		src2 == pet._standby_source_actor
		and src2.equipped_prop_id == "bug_net_flimsy"
		and src2.equipped_prop_node == null
		and pet._mirror_actor.equipped_prop_id == "bug_net_flimsy",
		"R3.P2-1d Standby step 2 (bug_net_flimsy): mirror matches & off-tree standby builds 0 prop nodes",
		{"sb_prop": src2.equipped_prop_id if src2 != null else "", "sb_node": src2.equipped_prop_node if src2 != null else null, "mirror": pet._mirror_actor.equipped_prop_id}
	)

	# Step 3: "" (unequip)
	pk1.equip_slot(-1)
	var src3 := pet._resolve_pet_source_actor(false)
	pet._mirror_actor.sync_desktop_pet_mirror_from(src3, 0.0, pet_cat, 0, 0.0, 0.0, 0.0, 0.24, false, -12.0, true, true)
	_assert(
		src3 == pet._standby_source_actor
		and src3.equipped_prop_id == ""
		and src3.equipped_prop_node == null
		and pet._mirror_actor.equipped_prop_id == "",
		"R3.P2-1e Standby step 3 (''): mirror cleared & off-tree standby has 0 prop nodes",
		{"sb_prop": src3.equipped_prop_id if src3 != null else "", "sb_node": src3.equipped_prop_node if src3 != null else null, "mirror": pet._mirror_actor.equipped_prop_id}
	)

	# Step 4: "book" (off-stage indoor reading in home_clover)
	_place_resident_near_cell(k, "clover", k.get_home_door_cell("home_clover"))
	var cl_ent_h := k.indoor_world.enter_home_for(k, "clover", "home_clover", "main", "front", true)
	var cl_rd := k.indoor_world.read_book_for(k, "clover", "p5_h1_shelf", "p5_h1_chair")
	_assert(bool(cl_ent_h.get("ok", false)) and bool(cl_rd.get("ok", false)), "R3.P2-1f Stay-behind Clover starts off-stage reading book in home_clover", [cl_ent_h, cl_rd])
	var src4 := pet._resolve_pet_source_actor(false)
	pet._mirror_actor.sync_desktop_pet_mirror_from(src4, 0.0, pet_cat, 0, 0.0, 0.0, 0.0, 0.24, false, -12.0, true, true)
	_assert(
		src4 == pet._standby_source_actor
		and src4.equipped_prop_id == "book"
		and src4.equipped_prop_node == null
		and pet._mirror_actor.equipped_prop_id == "book",
		"R3.P2-1g Standby step 4 (book): mirror equips book & off-tree standby builds 0 prop nodes",
		{"sb_prop": src4.equipped_prop_id if src4 != null else "", "sb_node": src4.equipped_prop_node if src4 != null else null, "mirror": pet._mirror_actor.equipped_prop_id}
	)

	# Exit Desktop Pet Mode -> _standby_source_actor freed & orphan node delta == 0!
	pet.exit_mode()
	await process_frame
	var orph_after_exit: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(
		pet._standby_source_actor == null and (orph_after_exit - orph_base) == 0,
		"R3.P2-1h After standby prop cycle + exit_mode(): _standby_source_actor freed & OBJECT_ORPHAN_NODE_COUNT delta == 0!",
		{"sb_null": pet._standby_source_actor == null, "orph_base": orph_base, "orph_after_exit": orph_after_exit, "delta": orph_after_exit - orph_base}
	)

	# Switching pet target from standby Clover back to live traveling cid3 also frees _standby_source_actor immediately!
	k.enter_desktop_pet_mode("clover")
	_assert(pet._standby_source_actor != null, "R3.P2-1i Standby actor created when re-entering on stay-behind Clover")
	pet.set_pet_resident(cid3)
	await process_frame
	var orph_after_live: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(
		pet._standby_source_actor == null and (orph_after_live - orph_base) == 0,
		"R3.P2-1j Switching Desktop Pet back to live in-tree actor frees _standby_source_actor (orphan delta == 0)",
		{"sb_null": pet._standby_source_actor == null, "delta": orph_after_live - orph_base}
	)
	pet.exit_mode()
	await process_frame

	# Defense-in-depth: off-tree ValleyResidentActor.unequip_handheld_prop() synchronously frees unparented equipped_prop_node!
	var off_orph0: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var off_act: ValleyResidentActor = ValleyResidentActorScript.new()
	off_act.equip_handheld_prop(pet_cat, "book")
	off_act.unequip_handheld_prop(false)
	off_act.free()
	var off_orph1: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(
		off_orph1 == off_orph0,
		"R3.P2-1k Defense-in-depth: off-tree ValleyResidentActor.unequip_handheld_prop() frees unparented prop node with 0 orphan delta",
		{"before": off_orph0, "after": off_orph1}
	)

	k.indoor_world.exit_home_for(k, "clover", true)
	k.return_from_harbor()

	# --- R3-P3-1 (Guest Island VISIT_HOME): CabinUi.enter(k) cancels active traveler cast & clears player_actor._fishing_phase ---
	var saved_nm_r3 := k.tile_map.island_name
	k.tile_map.island_name = "客岛小屋测试岛"
	var gp_r3 := IsleHomeSnapshotScript.pack(k)
	k.tile_map.island_name = saved_nm_r3
	var gv_r3 := IsleHomeSnapshotScript.decode(gp_r3.manifest, gp_r3.blobs)

	k.take_player_control(cid3)
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.tier = "full"
	k.traveling_cid = cid3
	k.controlled_cid = cid3
	k.view_cid = cid3
	k.harbor_net.current_room_id = "home-P5R3"
	_assert(k.home_visit.scene.install(k, gv_r3), "R3.P3-1c Installed VISIT_HOME guest scene")
	k.home_visit.scene.bind_scene(k, true, true)
	k.bake_resident_appearance_onto_actor(k.player_actor, cid3)
	k._sync_player_handheld_prop()

	var g_spot_r3 := _find_shore_and_water(k.tile_map, k.tile_nav, k.fishing)
	_assert(not g_spot_r3.is_empty(), "R3.P3-1d found Guest Island shore+water spot")
	if not g_spot_r3.is_empty():
		var gs_c3: Vector2i = g_spot_r3["stand"] as Vector2i
		var gw_c3: Vector2i = g_spot_r3["water"] as Vector2i
		k.teleport_player_to_cell(gs_c3)
		k.player_controller.face_world_point(k.tile_map.cell_center_world(gw_c3.x, gw_c3.y))
		k._last_context_target = {"kind": "cast_rod", "water_cell": gw_c3}
		k._execute_context_target_action(k._last_context_target)
		_assert(
			k.fishing.is_resident_casting(cid3) and not k.player_actor._fishing_phase.is_empty(),
			"R3.P3-1e Guest Island cid3 cast active before CabinUi.enter(k)",
			{"casting": k.fishing.is_resident_casting(cid3), "phase": k.player_actor._fishing_phase}
		)
		IsleCabinUiScript.enter(k)
		_assert(
			k.is_interior_active()
			and not k.fishing.is_resident_casting(cid3)
			and not k.fishing.is_resident_casting("clover")
			and k.player_actor._fishing_phase.is_empty(),
			"R3.P3-1f Guest Island CabinUi.enter(k) cancels active traveler cast & clears player_actor._fishing_phase!",
			{"in": k.is_interior_active(), "casting": k.fishing.is_resident_casting(cid3), "phase": k.player_actor._fishing_phase}
		)
		k.exit_interior()

	k.home_visit.finish("结束R3回归测试")

	# --- Live Visual Regressions: guest arrival visibility when stay-behind Clover is indoors + pet drawer placeholder ---
	k.maibot_companion.set_bound_resident("starter_uchi")
	var pet_lv: IsleDesktopPetModeScript = k.desktop_pet_mode
	pet_lv.allow_headless_sim_for_test = true
	_assert(bool(k.enter_desktop_pet_mode(cid3).get("ok", false)), "LIVE.1 Entered Desktop Pet Mode mirroring cid3")
	pet_lv.open_chat_drawer()
	pet_lv._compute_control_layout()
	var uchi_nm := String(k.maibot_companion.call("get_bound_resident_name")).strip_edges()
	_assert(
		pet_lv._chat_composer != null and pet_lv._chat_composer.placeholder_text == ("和%s聊点什么" % uchi_nm),
		"LIVE.2 Desktop Pet chat drawer placeholder tracks bound resident name (starter_uchi)",
		{"ph": pet_lv._chat_composer.placeholder_text if pet_lv._chat_composer != null else ""}
	)
	k.maibot_companion.set_bound_resident(cid3)
	pet_lv._compute_control_layout()
	_assert(
		pet_lv._chat_composer != null and pet_lv._chat_composer.placeholder_text == "和小星聊点什么",
		"LIVE.3 Desktop Pet chat drawer placeholder updates when bound resident switches to cid3",
		{"ph": pet_lv._chat_composer.placeholder_text if pet_lv._chat_composer != null else ""}
	)
	pet_lv._cycle_companion_bound_resident()
	var after_cycle_nm := String(k.maibot_companion.call("get_bound_resident_name")).strip_edges()
	_assert(
		pet_lv._chat_composer != null and pet_lv._chat_composer.placeholder_text == ("和%s聊点什么" % after_cycle_nm),
		"LIVE.3b _cycle_companion_bound_resident eagerly updates placeholder synchronously",
		{"ph": pet_lv._chat_composer.placeholder_text if pet_lv._chat_composer != null else ""}
	)
	pet_lv.close_chat_drawer()
	k.exit_desktop_pet_mode(true)

	_assert(bool(k.indoor_world.enter_home_for(k, "clover", "home_clover", "main", "front_door", true).get("ok", false)), "LIVE.4 Stay-behind Clover enters home_clover indoors")
	k.player_actor.visible = false
	k.take_player_control(cid3)
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.tier = "full"
	k.traveling_cid = cid3
	k.controlled_cid = cid3
	k.view_cid = cid3
	k.harbor_net.current_room_id = "home-P5LIVE"
	k.harbor_net.record_sent_for_test = true
	k.harbor_net.sent_frames_log.clear()
	_assert(k.home_visit.scene.install(k, gv_r3), "LIVE.5 Installed VISIT_HOME while stay-behind Clover is indoors")
	k.home_visit.scene.bind_scene(k, true, true)
	_assert(
		k.player_actor.visible and k.player_actor.char_id == cid3 and k.harbor_net.sent_frames_log.is_empty(),
		"LIVE.6 Guest arrival restores player_actor.visible=true, bakes traveling non-Clover appearance, and emits ZERO spurious harbor_net state frames!",
		{"vis": k.player_actor.visible, "char_id": k.player_actor.char_id, "frames": k.harbor_net.sent_frames_log}
	)
	_assert(
		k.clock.sim_now_utc_override == k.get_main_module("clock").sim_now_utc_override,
		"LIVE.6b Guest IsleClock preserves original.clock.sim_now_utc_override (wall-clock immune)",
		{"guest_sim": k.clock.sim_now_utc_override, "main_sim": k.get_main_module("clock").sim_now_utc_override}
	)
	# R5-P1-1: live host terrain rebind while visiting guest is indoors in Guest Cabin & Guest home:player keeps player_actor.visible == true!
	IsleCabinUiScript.enter(k)
	k.harbor_net.sent_frames_log.clear()
	k.home_visit.scene.bind_scene(k, true, false)
	_assert(
		k.is_interior_active() and k.player_actor.visible and k.harbor_net.sent_frames_log.is_empty(),
		"LIVE.6c Live host terrain rebind while inside Guest Cabin preserves player_actor.visible=true and emits 0 state frames!",
		{"vis": k.player_actor.visible, "frames": k.harbor_net.sent_frames_log}
	)
	k.exit_interior()
	k.enter_player_home("main")
	k.harbor_net.sent_frames_log.clear()
	k.home_visit.scene.bind_scene(k, true, false)
	_assert(
		k.is_interior_active() and k.player_actor.visible and k.harbor_net.sent_frames_log.is_empty(),
		"LIVE.6d Live host terrain rebind while inside Guest home:player preserves player_actor.visible=true and emits 0 state frames!",
		{"vis": k.player_actor.visible, "frames": k.harbor_net.sent_frames_log}
	)
	# R6-P1-2 & R7-P3-1: Outdoor rebind + Guest home:player room_switch_requested + exit mat signals operate strictly on Guest house without touching stay-behind Clover!
	k.ui_root._room_wipe_active = false
	if k.home.get_unlocked_rooms().has("back"):
		k.interior_stage.room_switch_requested.emit("back", "front")
		await process_frame
		await process_frame
		_assert(
			k.is_interior_active() and k.interior_stage.room_id == "back" and k.indoor_world.is_indoors("clover") and k.indoor_world.get_room_id("clover") == "main",
			"LIVE.6d2 Guest home:player room_switch_requested switches guest room to back while stay-behind Clover stays in home_clover/main!"
		)
		k.switch_interior_room("main", "front")
	k.ui_root._room_wipe_active = false
	k.interior_stage._entry_cooldown_s = 0.0
	var g_exit_rect: Rect2 = k.interior_stage.current_mask_info.get("exit_rect", Rect2()) as Rect2
	if g_exit_rect.has_area():
		var g_ec: Vector2 = g_exit_rect.get_center()
		k.player_actor.current_anchor_pos = Vector3(g_ec.x, 0.0, g_ec.y)
		k.player_actor.position = k.player_actor.current_anchor_pos
		var saved_pc_r6: Variant = k.interior_stage.player_controller
		k.interior_stage.player_controller = null
		k.interior_stage.tick(0.05)
		k.interior_stage.player_controller = saved_pc_r6
		await process_frame
		await process_frame
	_assert(
		not k.is_interior_active() and k.player_actor.visible and k.indoor_world.is_indoors("clover") and k.indoor_world.get_room_id("clover") == "main",
		"LIVE.6e Walking onto Guest home:player exit mat exits the guest house cleanly while stay-behind Clover stays indoors in home_clover/main!",
		{"guest_in": k.is_interior_active(), "vis": k.player_actor.visible, "clover_in": k.indoor_world.is_indoors("clover"), "clover_room": k.indoor_world.get_room_id("clover")}
	)
	k.harbor_net.sent_frames_log.clear()
	k.home_visit.scene.bind_scene(k, true, false)
	_assert(
		k.player_actor.visible and k.harbor_net.sent_frames_log.is_empty(),
		"LIVE.6f Outdoor live host terrain rebind preserves player_actor.visible=true and emits 0 state frames!"
	)
	k.home_visit.finish("结束实机可见性回归测试")
	_assert(
		not k.player_actor.visible and k.indoor_world.is_indoors("clover"),
		"LIVE.7 Returning non-Clover from Guest Island re-hides outdoor Clover actor while Clover remains indoors!"
	)
	k.indoor_world.exit_home_for(k, "clover", true)
	await _teardown_game(game)
