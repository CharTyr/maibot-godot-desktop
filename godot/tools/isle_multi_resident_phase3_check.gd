extends "res://tools/isle_household_check.gd"
## Phase 3A regression gate for docs/archive/multi-resident-plan.md ("3. 创建第三位居民，允许独立接入").
##
## Proves:
##   1. Atomic N-resident creation (`IsleKernel.create_resident`) + validation + disk-fault rollback (zero leak)
##   2. Save/close/reopen persistence (identity, pockets, wallet, closet, document, journal, 3D actor, original gateway token!)
##      + strict v9 fail-closed corruption gates (missing name, bad recipe, dangling home_id, dual-write injection, unknown journal participant)
##   3. Core 3-resident parallel scenario: A (Player) + B (Agent 1) + C (Agent 2)
##      - Spoofed char_id rejected (token-bound identity)
##      - Concurrent frame-by-frame walking to 3 distinct destinations
##      - Isolated ground pickups & cabin economy + identical request_id zero collision & idempotent replay
##      - Disconnect B releases only B while C continues uninterrupted
##      - Control swap: player takes C, walks & picks up, opens C's Pocket Modal, releases & takes B
##   4. Role-based authorization (`wrong_role`), privacy-isolated `observe`, N-resident `look` (zero SubViewport leak),
##      explicit-target / ambiguous-target `talk` & symmetric `gift` / `gift_player`
##   5. UI checks (`1320x828` & `540x360`): Villager Modal (3 & 8 residents, full-body portrait, "+ 新增居民"),
##      Settings Modal (dynamic list, 3-way MaiBot bind cycling, independent tokens), Daily Book tabs, HUD label, MAX_PLAYABLE_RESIDENTS cap

const IsleSaveRef = preload("res://scripts/isle/core/isle_save.gd")
const IsleResidentStateRef = preload("res://scripts/isle/core/isle_resident_state.gd")
const IsleVillagersRef = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleOnboardingRef = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleCabinUiRef = preload("res://scripts/isle/ui/isle_cabin_ui.gd")
const MakerRef = preload("res://scripts/valley_character_maker.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

var base_dir := ""
var now := 1781488800


func _open_p3(slot_name: String, dir_path: String, extra_args: PackedStringArray = PackedStringArray()) -> Dictionary:
	k = Kernel.new()
	root.add_child(k)
	var args := PackedStringArray([
		"--isle-slot=%s" % slot_name,
		"--isle-seed=20260404",
		"--isle-sim-utc=%d" % now,
		"--no-resident-gateway",
	])
	for ea in extra_args:
		args.append(ea)
	var res := k.boot(null, args, dir_path)
	if bool(res.get("ok", false)):
		k.set_process(false)
		if k.player_controller != null:
			k.player_controller.set_process(false)
	return res


func _close_k() -> void:
	if k != null and is_instance_valid(k):
		if k.resident_gateway != null and k.resident_gateway.vision != null:
			k.resident_gateway.vision.dispose_all()
		k.shutdown_kernel()
		k.queue_free()
		k = null
	await process_frame
	await process_frame


func _setup_active_dual_homestead(slot_name: String, dir_path: String) -> void:
	var boot_r := _open_p3(slot_name, dir_path)
	check(bool(boot_r.get("ok", false)), "boot fresh slot %s" % slot_name, boot_r)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		var cb_r := k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		check(bool(cb_r.get("ok", false)), "place partner cabin on plaza", cb_r)
	var site := k._find_pitch_tent_site_near_player()
	if site.x < 0:
		site = IsleOnboardingRef.find_starter_site(k.tile_map)
	check(site.x >= 0 and k._do_pitch_tent(site), "pitch player tent for active homestead")
	await physics_frame
	await physics_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)


func _step_all_movers(frames: int, dt: float = 1.0 / 30.0) -> void:
	for _i in range(frames):
		if k.player_controller != null:
			k.player_controller._process(dt)
		if k.player_actor != null and is_instance_valid(k.player_actor):
			k.player_actor._process(dt)
		for cid in k.list_resident_ids():
			if cid == "clover":
				continue
			var a := k.get_resident_actor(cid)
			if a != null and is_instance_valid(a):
				a._process(dt)


func _drain_all_movers(max_frames: int = 3600, dt: float = 1.0 / 30.0) -> void:
	for _i in range(max_frames):
		_step_all_movers(1, dt)
		var any_moving := false
		for cid in k.list_resident_ids():
			if k.player_controller.is_resident_moving(cid):
				any_moving = true
				break
		if not any_moving:
			return


func _find_free_ground_cells_near(origin: Vector2i, want: int = 6, min_dist: int = 1, max_r: int = 12, exclude: Array[Vector2i] = []) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for r in range(min_dist, max_r + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := Vector2i(origin.x + dx, origin.y + dz)
				if exclude.has(c) or out.has(c):
					continue
				if not k.tile_map.in_bounds(c.x, c.y):
					continue
				if not k.tile_map.get_walkable_land(c.x, c.y):
					continue
				if k.tile_map.get_height(c.x, c.y) != k.tile_map.get_height(origin.x, origin.y):
					continue
				if not k.tile_map.get_any_placement_at(c.x, c.y).is_empty():
					continue
				if not k.trees._can_drop_at(c.x, c.y):
					continue
				out.append(c)
				if out.size() >= want:
					return out
	return out


func _spawn_ground(cell: Vector2i, item_id: String, qty: int = 1) -> Dictionary:
	var r := k.session.commit_op("system", "p3_spawn_ground", func() -> Dictionary:
		var g := k.trees.spawn_ground_item(cell.x, cell.y, item_id, qty)
		if g.is_empty():
			return {"ok": false, "reason": "spawn_failed"}
		return {"ok": true, "pid": String(g.get("id", "")), "entry": g.duplicate(true)}
	)
	var out: Dictionary = r.get("entry", {}) as Dictionary if (r.get("entry") is Dictionary) else {}
	check(bool(r.get("ok", false)) and not out.is_empty(), "spawn ground item %s at %s" % [item_id, str(cell)], r)
	return out


func _find_slot_with_item(pk: IslePockets, item_id: String) -> int:
	if pk == null:
		return -1
	for i in range(pk.capacity):
		var sd := pk.get_slot(i)
		if String(sd.get("id", "")) == item_id:
			return i
	return -1


func _set_actor_cell(cid: String, cell: Vector2i) -> void:
	var wp := k.tile_map.cell_center_world(cell.x, cell.y)
	if cid == "clover":
		k.teleport_player_to_cell(cell)
		return
	var a := k.get_resident_actor(cid)
	if a != null and is_instance_valid(a):
		a.current_anchor_pos = wp
		a.position = wp
		a.visible = true


func _click(pos: Vector2) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = pos
	return ev


func _write_slot_envelope(dir_path: String, slot_name: String, world_d: Dictionary, ver: int = 9, gen: int = 2) -> void:
	var store := IsleSaveRef.new(dir_path)
	var sdir := ProjectSettings.globalize_path(store.slot_dir(slot_name))
	DirAccess.make_dir_recursive_absolute(sdir)
	var env := IsleSaveRef.build_envelope(world_d, gen, ver)
	var f := FileAccess.open(store.primary_path(slot_name), FileAccess.WRITE)
	f.store_string(JSON.stringify(env))
	f.close()
	var bak_p := store.backup_path(slot_name)
	if FileAccess.file_exists(bak_p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bak_p))


func _sample_recipe(seed_i: int) -> Dictionary:
	return MakerRef.read_recipe(MakerRef.from_seed(seed_i, true))


func _run() -> void:
	base_dir = OS.get_user_data_dir().path_join("p3_multires_%d" % Time.get_ticks_usec())

	var created_ctx := await _check_1_atomic_creation_and_rollback()
	await _check_2_persistence_reload_and_v9_validation(created_ctx)
	await _check_3_parallel_three_resident_and_control_swap(created_ctx)
	await _check_4_role_privacy_vision_and_social(created_ctx)
	await _check_5_ui_three_residents_and_cap(created_ctx)

	var p3b_ctx := await _setup_ocean_tri_homestead("p3b_ocean", base_dir.path_join("p3b_ocean"))
	await _check_6_phase3b_gathering_diy_wardrobe_eat_rest(p3b_ctx)
	await _check_7_phase3b_fishing_and_single_settlement(p3b_ctx)
	await _check_8_phase3b_swimming_diving_and_controller_parity(p3b_ctx)
	await _check_9_round1_adversarial_regressions(p3b_ctx)
	await _close_k()

	var r2_ctx := await _setup_ocean_tri_homestead("p3b_r2", base_dir.path_join("p3b_r2"))
	await _check_10_round2_adversarial_regressions(r2_ctx)
	await _close_k()

	var r3_ctx := await _setup_ocean_tri_homestead("p3b_r3", base_dir.path_join("p3b_r3"))
	await _check_11_round3_adversarial_regressions(r3_ctx)

	await _close_k()
	print("[SUMMARY] multi_resident_phase3 passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


# =============================================================================
# 1. Atomic N-Resident Creation, Validation & Disk-Fault Rollback
# =============================================================================
func _check_1_atomic_creation_and_rollback() -> Dictionary:
	var slot_dir := base_dir.path_join("main")
	await _setup_active_dual_homestead("p3_main", slot_dir)

	var rec_c := _sample_recipe(303)
	check(k.list_resident_ids() == ["clover", "starter_uchi"], "initial dual residents list has clover + starter_uchi", k.list_resident_ids())

	# Input validation rejections (zero side effects)
	var r_empty := k.create_resident("   ", rec_c, "classic", "home_clover")
	check(not bool(r_empty.get("ok", false)) and String(r_empty.get("reason", "")) == "invalid_display_name", "create_resident rejects empty display_name", r_empty)
	var r_long := k.create_resident("一二三四五六七八九十一二三四五六七八九十一二三四五", rec_c, "classic", "home_clover")
	check(not bool(r_long.get("ok", false)) and String(r_long.get("reason", "")) == "invalid_display_name", "create_resident rejects >24-char display_name", r_long)
	var r_ctrl := k.create_resident("三号\n坏字符", rec_c, "classic", "home_clover")
	check(not bool(r_ctrl.get("ok", false)) and String(r_ctrl.get("reason", "")) == "invalid_display_name", "create_resident rejects control chars in display_name", r_ctrl)
	var r_home := k.create_resident("小满三号", rec_c, "classic", "home_does_not_exist")
	check(not bool(r_home.get("ok", false)) and String(r_home.get("reason", "")) == "unknown_home", "create_resident rejects non-existent home_id", r_home)
	var r_bad_item := k.create_resident("小满三号", rec_c, "classic", "home_clover", [{"id": "nonexistent_item_xyz", "qty": 1}])
	check(not bool(r_bad_item.get("ok", false)) and String(r_bad_item.get("reason", "")) == "invalid_starter_item", "create_resident rejects invalid starter item", r_bad_item)
	check(k.list_resident_ids() == ["clover", "starter_uchi"], "rejected creates leave residents store completely untouched")

	# Fault-injected disk failure BEFORE rename -> atomic rollback with ZERO actor/mover/autonomy/journal leak!
	var life_before_fail := k.villagers.life.to_dict()
	var npc_keys_before := k.world_props._npc_actors.keys().duplicate()
	var movers_before := k.player_controller._movers.keys().duplicate()
	k.save_store._test_fail_before_rename = true
	var r_disk_fail := k.create_resident("回滚三号", rec_c, "classic", "home_clover")
	k.save_store._test_fail_before_rename = false
	check(not bool(r_disk_fail.get("ok", false)) and String(r_disk_fail.get("status", "")) == "rolled_back", "disk-faulted create_resident rolls back cleanly", r_disk_fail)
	check(k.list_resident_ids() == ["clover", "starter_uchi"], "rollback leaves ZERO resident in store", k.list_resident_ids())
	check(k.world_props._npc_actors.keys() == npc_keys_before, "rollback spawns ZERO 3D actor", k.world_props._npc_actors.keys())
	check(k.player_controller._movers.keys() == movers_before, "rollback binds ZERO mover", k.player_controller._movers.keys())
	check(k.villagers.life.to_dict() == life_before_fail, "rollback leaks ZERO journal entry")
	check(not k.autonomy.control.has("res_000001"), "rollback leaks ZERO autonomy control entry")

	# Genuine atomic creation of Resident #3 sharing home_clover (proving resident count != house count!)
	var r_ok := k.create_resident("小满三号", rec_c, "classic", "home_clover")
	check(bool(r_ok.get("ok", false)), "create_resident('小满三号') succeeds atomically", r_ok)
	var cid3 := String(r_ok.get("char_id", ""))
	check(cid3.begins_with("res_"), "created resident allocated stable res_* cid", cid3)
	check(k.list_resident_ids() == ["clover", "starter_uchi", cid3], "list_resident_ids includes third resident", k.list_resident_ids())
	check(k.is_playable_resident(cid3) and not k.is_shop_manager(cid3), "role helpers identify created resident as playable non-manager")
	check(k.get_resident_display_name(cid3) == "小满三号", "get_resident_display_name reads created resident name", k.get_resident_display_name(cid3))
	check(k.get_resident_preset(cid3) == "classic", "get_resident_preset reads created resident preset", k.get_resident_preset(cid3))
	check(not k.get_resident_recipe(cid3).is_empty(), "get_resident_recipe reads created resident recipe")

	var st3 := k.residents.get_resident(cid3)
	check(st3 != null and st3.role == "resident" and st3.home_id == "home_clover", "IsleResidentState stores role=='resident' & home_id=='home_clover'")
	check(st3.wallet != k.wallet and st3.wallet.pocket_bells == 0, "third resident owns independent 0 G wallet")
	check(st3.pockets != k.pockets and st3.pockets.count_used_slots() >= 3, "third resident owns independent pockets with starter items", st3.pockets.count_used_slots())
	check(st3.closet != k.closet and st3.closet.validate_state().is_empty(), "third resident closet bootstrapped & valid from day 1", st3.closet.validate_state())
	check(st3.body != k.get_resident_body("clover") and st3.body.mode == "awake", "third resident owns independent body")

	# 3D actor spawn & non-overlap verification + mover + autonomy + journal
	var act3 := k.get_resident_actor(cid3)
	check(act3 != null and is_instance_valid(act3) and act3.visible, "third resident 3D ValleyResidentActor spawned & visible")
	var c_cell := k.get_player_cell()
	var p_act := k.get_resident_actor("starter_uchi")
	var p_cell := IsleTileMap.world_to_cell(p_act.current_anchor_pos.x, p_act.current_anchor_pos.z)
	var r3_cell := IsleTileMap.world_to_cell(act3.current_anchor_pos.x, act3.current_anchor_pos.z)
	check(k.tile_map.get_walkable_land(r3_cell.x, r3_cell.y), "third resident spawned on walkable dry cell", r3_cell)
	check(r3_cell != c_cell and r3_cell != p_cell, "third resident spawn cell never overlaps Clover or Partner", [c_cell, p_cell, r3_cell])
	var reg := ValleyCharacterRegistry.get_shared(k.world_props.catalog)
	check(reg != null and not reg.get_character_record("isle_resident_" + cid3, false).is_empty(), "third resident baked unique ValleyCharacterRegistry record")
	check(k.get_resident_mover(cid3) != null, "third resident bound independent IsleResidentMover")
	check(k.autonomy.get_owner(cid3) == "autonomy", "third resident initialized in autonomy", k.autonomy.get_owner(cid3))
	var j3 := k.villagers.life.recent(cid3, 8)
	check(not j3.is_empty() and String((j3[0] as Dictionary).get("kind", "")) == "arrive", "arrival journal recorded for third resident", j3)

	# Exported v9 zero dual-write invariant check
	var wd := k.session.export_world_dict()
	var r_by: Dictionary = ((wd.get("modules", {}) as Dictionary).get("residents", {}) as Dictionary).get("by_id", {}) as Dictionary
	for legacy_cid in ["clover", "starter_uchi"]:
		var lent: Dictionary = r_by.get(legacy_cid, {}) as Dictionary
		check(not lent.has("display_name") and not lent.has("preset") and not lent.has("recipe"), "zero dual-write preserved for %s after creating 3rd resident" % legacy_cid)
	var ent3: Dictionary = r_by.get(cid3, {}) as Dictionary
	check(String(ent3.get("display_name", "")) == "小满三号" and String(ent3.get("preset", "")) == "classic" and (ent3.get("recipe") is Dictionary) and String(ent3.get("home_id", "")) == "home_clover", "created resident profile persisted cleanly inside residents.by_id[cid]", ent3.keys())

	return {"slot_dir": slot_dir, "slot_name": "p3_main", "cid3": cid3, "recipe3": rec_c}


# =============================================================================
# 2. Persistence, Reload, Original Gateway Token & Strict v9 Fail-Closed Gates
# =============================================================================
func _check_2_persistence_reload_and_v9_validation(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var slot_dir := String(ctx["slot_dir"])
	var slot_name := String(ctx["slot_name"])

	# Issue independent credentials for ALL 3 residents BEFORE closing
	var gw := k.resident_gateway
	var cr_a: Dictionary = gw.issue_credential("clover")
	var cr_b: Dictionary = gw.issue_credential("starter_uchi")
	var cr_c: Dictionary = gw.issue_credential(cid3)
	var tok_c := String(cr_c.get("token", ""))
	check(bool(cr_a.get("ok", false)) and bool(cr_b.get("ok", false)) and bool(cr_c.get("ok", false)) and not tok_c.is_empty(), "independent credentials issued for all 3 residents")
	check(tok_c != String(cr_a.get("token", "")) and tok_c != String(cr_b.get("token", "")), "third resident token is distinct from Clover and Partner")

	# Commit distinct personal state for C (wallet, pockets, document)
	var tx_c := k.session.commit_op(cid3, "p3_seed_c_state", func() -> Dictionary:
		k.get_resident_wallet(cid3).credit_bells(680, true)
		k.get_resident_pockets(cid3).add_item("fruit_apple", 3)
		k.villagers.write_document(cid3, "## 三号手帐\n最爱看星星", int(k.villagers.document(cid3).get("revision", 0)))
		return {"ok": true}
	)
	check(bool(tx_c.get("ok", false)), "committed personal wallet/pockets/document for third resident", tx_c)

	# Export a clean v9 snapshot for corruption gate clones below
	var clean_world := k.session.export_world_dict()

	# Full close + reopen from disk!
	await _close_k()
	var re := _open_p3(slot_name, slot_dir)
	check(bool(re.get("ok", false)) and not k.session.read_only, "3-resident v9 slot reopens read-write cleanly", re)
	check(k.list_resident_ids() == ["clover", "starter_uchi", cid3], "all 3 residents survive save/close/reopen", k.list_resident_ids())
	check(k.get_resident_display_name(cid3) == "小满三号" and k.get_resident_preset(cid3) == "classic", "third resident name & preset survive reload")
	check(k.residents.get_resident(cid3).home_id == "home_clover", "third resident home_id survives reload")
	check(k.get_resident_wallet(cid3).pocket_bells == 680, "third resident wallet (680G) survives reload", k.get_resident_wallet(cid3).pocket_bells)
	check(k.get_resident_pockets(cid3).count_item("fruit_apple") == 3, "third resident pockets survive reload")
	check(k.get_resident_closet(cid3).validate_state().is_empty(), "third resident closet valid after reload")
	check(String(k.villagers.document(cid3).get("text", "")) == "## 三号手帐\n最爱看星星", "third resident document survives reload", k.villagers.document(cid3))
	check(k.get_resident_actor(cid3) != null and is_instance_valid(k.get_resident_actor(cid3)), "third resident 3D actor respawned cleanly on reload")
	check(k.get_resident_mover(cid3) != null, "third resident mover rebound cleanly on reload")

	# Verify ORIGINAL token from BEFORE close/reopen authenticates C immediately!
	var cd_re := {"id": 201}
	var auth_re: Dictionary = k.resident_gateway._handle_authenticate(cd_re, {"char_id": cid3, "token": tok_c, "lease_ttl_ms": 60000}, Time.get_ticks_msec())
	check(bool(auth_re.get("ok", false)) and String(cd_re.get("char_id", "")) == cid3, "third resident reconnects with ORIGINAL persisted token after close/reopen!", auth_re)
	k.resident_gateway._handle_release(cd_re, cid3, {"lease_id": cd_re.get("lease_id", "")}, Time.get_ticks_msec())

	# --- Strict v9 fail-closed corruption tests on cloned saves ---
	var cdir := base_dir.path_join("corrupt_v9")
	var mut_bad_journal := func(w: Dictionary) -> void:
		var life_d: Dictionary = w["modules"]["villagers"]["life"] as Dictionary
		var entries: Array = life_d.get("entries", []) as Array
		var next_jid := int(life_d.get("serial", 0)) + 1
		life_d["serial"] = next_jid
		entries.append({
			"id": next_jid,
			"time": now,
			"stamp": "10:00",
			"kind": "arrive",
			"summary": "幽灵入住",
			"details": {},
			"participants": ["ghost_99"],
		})
		life_d["entries"] = entries
	var mut_second_manager := func(w: Dictionary) -> void:
		var res_c: Dictionary = w["modules"]["residents"]["by_id"][cid3] as Dictionary
		res_c["role"] = "manager"
		res_c.erase("display_name")
		res_c.erase("preset")
		res_c.erase("recipe")
		res_c["home_id"] = ""
	var mut_over_max_9 := func(w: Dictionary) -> void:
		var ord_a: Array = w["modules"]["residents"]["order"] as Array
		var by_d: Dictionary = w["modules"]["residents"]["by_id"] as Dictionary
		var tmpl: Dictionary = (by_d[cid3] as Dictionary).duplicate(true)
		var seq_idx := 2
		while ord_a.size() < 9:
			var nid := "res_%06d" % seq_idx
			seq_idx += 1
			if by_d.has(nid):
				continue
			var copy_r := tmpl.duplicate(true)
			copy_r["char_id"] = nid
			copy_r["display_name"] = "溢出居民%d" % seq_idx
			ord_a.append(nid)
			by_d[nid] = copy_r
	var mut_inject_bad_cid := func(bad_cid: String) -> Callable:
		return func(w: Dictionary) -> void:
			var ord_a: Array = w["modules"]["residents"]["order"] as Array
			var by_d: Dictionary = w["modules"]["residents"]["by_id"] as Dictionary
			var copy_r: Dictionary = (by_d[cid3] as Dictionary).duplicate(true)
			copy_r["char_id"] = bad_cid
			copy_r["role"] = "resident"
			copy_r["display_name"] = "恶意居民"
			ord_a.append(bad_cid)
			by_d[bad_cid] = copy_r
	check(IsleResidentStateRef.is_valid_char_id("clover") and IsleResidentStateRef.is_valid_char_id("starter_uchi") and IsleResidentStateRef.is_valid_char_id("res_000001") and IsleResidentStateRef.is_valid_char_id("a-b_9"), "R2-P1-03 is_valid_char_id accepts valid lowercase ASCII IDs")
	check(not IsleResidentStateRef.is_valid_char_id("Clover") and not IsleResidentStateRef.is_valid_char_id("STARTER_UCHI") and not IsleResidentStateRef.is_valid_char_id("../../pwned") and not IsleResidentStateRef.is_valid_char_id("res\tbad") and not IsleResidentStateRef.is_valid_char_id("res 001") and not IsleResidentStateRef.is_valid_char_id("") and not IsleResidentStateRef.is_valid_char_id("a".repeat(65)), "R2-P1-03 is_valid_char_id rejects uppercase, traversal, control chars, whitespace, empty, and >64 chars")
	var cases: Array[Dictionary] = [
		{"name": "res_missing_name", "mut": func(w: Dictionary) -> void: (w["modules"]["residents"]["by_id"][cid3] as Dictionary).erase("display_name")},
		{"name": "res_empty_name", "mut": func(w: Dictionary) -> void: (w["modules"]["residents"]["by_id"][cid3] as Dictionary)["display_name"] = "   "},
		{"name": "res_ctrl_name", "mut": func(w: Dictionary) -> void: (w["modules"]["residents"]["by_id"][cid3] as Dictionary)["display_name"] = "三号\t坏"},
		{"name": "res_bad_recipe", "mut": func(w: Dictionary) -> void: (w["modules"]["residents"]["by_id"][cid3] as Dictionary)["recipe"] = "not_a_dict"},
		{"name": "res_bad_home", "mut": func(w: Dictionary) -> void: (w["modules"]["residents"]["by_id"][cid3] as Dictionary)["home_id"] = "home_ghost_99"},
		{"name": "clover_dual_write", "mut": func(w: Dictionary) -> void: (w["modules"]["residents"]["by_id"]["clover"] as Dictionary)["display_name"] = "非法双写"},
		{"name": "partner_dual_write", "mut": func(w: Dictionary) -> void: (w["modules"]["residents"]["by_id"]["starter_uchi"] as Dictionary)["preset"] = "illegal"},
		{"name": "unknown_journal_participant", "mut": mut_bad_journal},
		{"name": "second_manager_role_bypass", "mut": mut_second_manager},
		{"name": "over_max_9_residents", "mut": mut_over_max_9},
		{"name": "r2_p1_03_case_clover", "mut": mut_inject_bad_cid.call("Clover")},
		{"name": "r2_p1_03_case_partner", "mut": mut_inject_bad_cid.call("STARTER_UCHI")},
		{"name": "r2_p1_03_path_traversal", "mut": mut_inject_bad_cid.call("../../pwned")},
		{"name": "r2_p1_03_ctrl_tab", "mut": mut_inject_bad_cid.call("res\tbad")},
		{"name": "r2_p1_03_whitespace", "mut": mut_inject_bad_cid.call("res 001")},
		{"name": "r2_p1_03_reserved_all", "mut": mut_inject_bad_cid.call("all")},
	]
	await _close_k()
	for tc in cases:
		var cname := String(tc["name"])
		var bad_w := clean_world.duplicate(true)
		(tc["mut"] as Callable).call(bad_w)
		_write_slot_envelope(cdir, "bad_" + cname, bad_w, 9)
		var r_bad := _open_p3("bad_" + cname, cdir)
		check(not bool(r_bad.get("ok", true)) and k.session.read_only, "v9 corrupt case '%s' fails closed read_only=true" % cname, r_bad)
		if cname == "unknown_journal_participant":
			check("unknown_participant" in String(r_bad.get("reason", "")) or "unknown_participant" in String(r_bad.get("error", "")), "P3-03 unknown_journal_participant reaches _validate_cross_module_consistency", r_bad)
		await _close_k()

	# Reopen main 3-resident slot cleanly for subsequent checks
	var re2 := _open_p3(slot_name, slot_dir)
	check(bool(re2.get("ok", false)) and not k.session.read_only, "reopen main 3-resident slot after corruption checks", re2)
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)


# =============================================================================
# 3. Core 3-Resident Parallel Scenario (A=Player, B=Agent 1, C=Agent 2) & Control Swap
# =============================================================================
func _check_3_parallel_three_resident_and_control_swap(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var gw := k.resident_gateway

	# Position A, B, C outdoors on 3 distinct nearby cells
	var base_c := k.get_player_cell()
	var start_spots := _find_free_ground_cells_near(base_c, 12, 1, 10)
	check(start_spots.size() >= 9, "found walkable spots for 3-resident parallel scenario", start_spots.size())
	_set_actor_cell("starter_uchi", start_spots[0])
	_set_actor_cell(cid3, start_spots[1])

	# A = Player, B = Agent 1, C = Agent 2
	k.take_player_control("clover")
	var ag_b := login("starter_uchi", 301)
	var ag_c := login(cid3, 302)
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	# Spoofed char_id MUST be rejected (server strictly uses token-bound identity)
	var spoof_obs: Dictionary = gw._execute_method(ag_c, "self.observe", {"char_id": "clover"})
	check(not bool(spoof_obs.get("ok", true)) and String(spoof_obs.get("reason", "")) in ["identity_mismatch", "forbidden_cross_resident_access"], "spoofed char_id on self.observe rejected cleanly", spoof_obs)
	var spoof_act: Dictionary = gw._execute_method(ag_c, "action.submit", {
		"char_id": "clover", "request_id": "spoof_walk_1", "verb": "say", "args": {"text": "伪造身份"},
		"epoch": gw.get_world_epoch(), "lease_id": ag_c.lease_id,
	})
	check(not bool(spoof_act.get("ok", true)) and String(spoof_act.get("reason", "")) in ["identity_mismatch", "forbidden_cross_resident_access"], "spoofed char_id on action.submit rejected cleanly", spoof_act)

	# 3-way parallel walking to 3 distinct destination cells!
	var dst_a: Vector2i = start_spots[3]
	var dst_b: Vector2i = start_spots[5]
	var dst_c: Vector2i = start_spots[7]
	var w_a: Dictionary = k.command_resident_walk("clover", k.tile_map.cell_center_world(dst_a.x, dst_a.y), false, "player")
	var w_b := submit(ag_b, "walk", {"cx": dst_b.x, "cz": dst_b.y}, "p3_par_walk_b")
	var w_c := submit(ag_c, "walk", {"cx": dst_c.x, "cz": dst_c.y}, "p3_par_walk_c")
	check(bool(w_a.get("ok", false)) and bool(w_b.get("ok", false)) and bool(w_c.get("ok", false)), "all 3 residents start walking concurrently", [w_a, w_b, w_c])
	var eid_b := int(w_b.get("execution_id", 0))
	var eid_c := int(w_c.get("execution_id", 0))
	check(eid_b > 0 and eid_c > 0, "B and C allocated valid independent walk execution_ids", [eid_b, eid_c])

	# Step 1 frame -> confirm frame-by-frame motion (no teleport)
	_step_all_movers(2)
	check(k.player_controller.is_resident_moving("clover") or k.get_player_cell() == dst_a, "A advances frame-by-frame")
	_drain_all_movers()
	var end_a := k.get_player_cell()
	var act_b := k.get_resident_actor("starter_uchi")
	var act_c := k.get_resident_actor(cid3)
	var end_b := IsleTileMap.world_to_cell(act_b.current_anchor_pos.x, act_b.current_anchor_pos.z)
	var end_c := IsleTileMap.world_to_cell(act_c.current_anchor_pos.x, act_c.current_anchor_pos.z)
	check(end_a == dst_a and end_b == dst_b and end_c == dst_c, "all 3 residents arrived at their own distinct destinations", [end_a, end_b, end_c])
	var out_b: Array = (gw._handle_observe("starter_uchi").get("isle", {}) as Dictionary).get("recent_outcomes", []) as Array
	var out_c: Array = (gw._handle_observe(cid3).get("isle", {}) as Dictionary).get("recent_outcomes", []) as Array
	var b_done: bool = out_b.any(func(o: Dictionary) -> bool: return int(o.get("execution_id", 0)) == eid_b and String(o.get("state", "")) == "done")
	var c_done: bool = out_c.any(func(o: Dictionary) -> bool: return int(o.get("execution_id", 0)) == eid_c and String(o.get("state", "")) == "done")
	check(b_done and c_done, "both Agent B and Agent C recorded terminal done outcome for their execution_id", [out_b, out_c])

	# Ground pickup isolation across A, B, C
	var g_a_spots := _find_free_ground_cells_near(end_a, 2, 1, 2)
	var g_b_spots := _find_free_ground_cells_near(end_b, 2, 1, 2, g_a_spots)
	var excl_ab: Array[Vector2i] = []
	excl_ab.append_array(g_a_spots)
	excl_ab.append_array(g_b_spots)
	var g_c_spots := _find_free_ground_cells_near(end_c, 2, 1, 2, excl_ab)
	check(not g_a_spots.is_empty() and not g_b_spots.is_empty() and not g_c_spots.is_empty(), "found adjacent ground item cells for A, B, C")
	_spawn_ground(g_a_spots[0], "shell_venus_comb", 1)
	_spawn_ground(g_b_spots[0], "shell_conch", 1)
	_spawn_ground(g_c_spots[0], "shell_coral", 1)

	var pk_a_r := k.execute_resident_pickup("clover", g_a_spots[0])
	var pk_b_r := submit(ag_b, "pickup", {"cx": g_b_spots[0].x, "cz": g_b_spots[0].y}, "shared_p3_pick")
	var pk_c_r := submit(ag_c, "pickup", {"cx": g_c_spots[0].x, "cz": g_c_spots[0].y}, "shared_p3_pick")
	check(bool(pk_a_r.get("ok", false)) and bool(pk_b_r.get("ok", false)) and bool(pk_c_r.get("ok", false)), "A, B, C each pick up own ground item (B & C using identical request_id!)", [pk_a_r, pk_b_r, pk_c_r])
	check(k.get_resident_pockets("clover").count_item("shell_venus_comb") >= 1 and k.get_resident_pockets("clover").count_item("shell_coral") == 0, "A pockets received ONLY A's shell")
	check(k.get_resident_pockets("starter_uchi").count_item("shell_conch") == 1 and k.get_resident_pockets("starter_uchi").count_item("shell_coral") == 0, "B pockets received ONLY B's shell")
	check(k.get_resident_pockets(cid3).count_item("shell_coral") == 1 and k.get_resident_pockets(cid3).count_item("shell_conch") == 0, "C pockets received ONLY C's shell")
	var pk_c_rep := submit(ag_c, "pickup", {"cx": g_c_spots[0].x, "cz": g_c_spots[0].y}, "shared_p3_pick")
	check(bool(pk_c_rep.get("ok", false)) and bool(pk_c_rep.get("replayed", false)) and k.get_resident_pockets(cid3).count_item("shell_coral") == 1, "C identical request_id replay is idempotent with zero duplication", pk_c_rep)

	# Cabin economy: move B & C beside cabin porch, test identical request_id sell & buy (including C to_closet+wear_now!)
	var hc: Array = k.villagers.roster["starter_uchi"].get("house_cell", [0, 0])
	var porch_b := Vector2i(int(hc[0]) + 1, int(hc[1]) + 2)
	var porch_c := Vector2i(int(hc[0]) + 2, int(hc[1]) + 2)
	_set_actor_cell("starter_uchi", porch_b)
	_set_actor_cell(cid3, porch_c)
	k.session.commit_op("system", "p3_fund_bc", func() -> Dictionary:
		k.get_resident_wallet("starter_uchi").credit_bells(4000, false)
		k.get_resident_wallet(cid3).credit_bells(4000, false)
		return {"ok": true}
	)
	var sl_b := _find_slot_with_item(k.get_resident_pockets("starter_uchi"), "shell_conch")
	var it_b := k.get_resident_pockets("starter_uchi").get_slot(sl_b)
	var sl_c := _find_slot_with_item(k.get_resident_pockets(cid3), "shell_coral")
	var it_c := k.get_resident_pockets(cid3).get_slot(sl_c)
	var wl_a_0 := k.get_resident_wallet("clover").pocket_bells
	var wl_b_0 := k.get_resident_wallet("starter_uchi").pocket_bells
	var wl_c_0 := k.get_resident_wallet(cid3).pocket_bells

	var sell_b := submit(ag_b, "sell_pocket", {"slot": sl_b, "item": it_b}, "shared_p3_sell")
	var sell_c := submit(ag_c, "sell_pocket", {"slot": sl_c, "item": it_c}, "shared_p3_sell")
	check(bool(sell_b.get("ok", false)) and bool(sell_c.get("ok", false)) and not bool(sell_c.get("replayed", false)), "B and C both sell_pocket with identical request_id (zero collision)", [sell_b, sell_c])
	check(k.get_resident_wallet("starter_uchi").pocket_bells > wl_b_0 and k.get_resident_wallet(cid3).pocket_bells > wl_c_0 and k.get_resident_wallet("clover").pocket_bells == wl_a_0, "B and C credited independently while A untouched")
	var sell_c_rep := submit(ag_c, "sell_pocket", {"slot": sl_c, "item": it_c}, "shared_p3_sell")
	check(bool(sell_c_rep.get("ok", false)) and bool(sell_c_rep.get("replayed", false)), "C sell_pocket replay is idempotent", sell_c_rep)

	# Buy display: B buys one item to pockets, C buys a wearable directly to_closet + wear_now!
	var buy_b_id := ""
	var buy_b_uid := ""
	var buy_c_wear_id := ""
	var buy_c_wear_uid := ""
	for sk_k in k.villagers.cabin.stock.keys():
		var iid := String(sk_k)
		var it_def: Dictionary = k.db.get_item(iid)
		var pr := int(it_def.get("buy_price", 0))
		if pr <= 0 or pr > 3500:
			continue
		if buy_c_wear_id.is_empty() and String(it_def.get("category", "")) == "clothing" and not k.get_resident_closet(cid3).owns_any_variant(iid):
			buy_c_wear_id = iid
			buy_c_wear_uid = String(k.villagers.cabin.stock[sk_k])
		elif buy_b_id.is_empty() and iid != buy_c_wear_id:
			buy_b_id = iid
			buy_b_uid = String(k.villagers.cabin.stock[sk_k])
	check(not buy_b_id.is_empty() and not buy_c_wear_id.is_empty(), "found stocked items for B pocket buy and C wearable closet buy", [buy_b_id, buy_c_wear_id])
	var bb_pre := k.get_resident_wallet("starter_uchi").pocket_bells
	var bc_pre := k.get_resident_wallet(cid3).pocket_bells
	var r_buy_b := submit(ag_b, "buy_display", {"item_id": buy_b_id, "stock_id": buy_b_uid}, "shared_p3_buy")
	var r_buy_c := submit(ag_c, "buy_display", {"item_id": buy_c_wear_id, "stock_id": buy_c_wear_uid, "to_closet": true, "wear_now": true}, "shared_p3_buy")
	check(bool(r_buy_b.get("ok", false)) and bool(r_buy_c.get("ok", false)), "B and C buy_display succeed with identical request_id", [r_buy_b, r_buy_c])
	check(k.get_resident_wallet("starter_uchi").pocket_bells < bb_pre and k.get_resident_wallet(cid3).pocket_bells < bc_pre and k.get_resident_wallet("clover").pocket_bells == wl_a_0, "B and C wallets debited independently while A untouched")
	check(k.get_resident_closet(cid3).owns_any_variant(buy_c_wear_id) and k.get_resident_closet(cid3).validate_state().is_empty(), "C buy_display(to_closet=true, wear_now=true) owns garment & stays valid")

	# Disconnect B -> ONLY B releases while C's lease & subsequent actions continue uninterrupted!
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	check(k.autonomy.get_owner("starter_uchi") == "autonomy" and k.autonomy.get_owner(cid3) == "agent", "dropping B releases ONLY B; C lease remains active")
	var c_say := submit(ag_c, "say", {"text": "搭档离线了我还在散步！"}, "p3_c_after_b_drop")
	check(bool(c_say.get("ok", false)), "C continues executing actions uninterrupted after B disconnects", c_say)

	# --- Player control swap to C (cid3): walk, pickup, open Pocket Modal, release, take B ---
	_set_actor_cell(cid3, end_c)
	var c_click_spots := _find_free_ground_cells_near(end_c, 3, 2, 4)
	check(not c_click_spots.is_empty(), "found ground cell for player-controlled C click walk")
	_spawn_ground(c_click_spots[0], "fruit_cherry", 2)

	k.set_view_resident(cid3, true)
	k.take_player_control(cid3)
	check(k.get_view_cid() == cid3 and k.get_controlled_cid() == cid3 and k.has_explicit_player_control(cid3), "player takes view & control of third resident C")
	var hit_c := {"ok": true, "indoor": false, "cell": c_click_spots[0], "pos": k.tile_map.cell_center_world(c_click_spots[0].x, c_click_spots[0].y)}
	k._on_partner_world_clicked(Vector2.ZERO, hit_c)
	check(k.player_controller.is_resident_moving(cid3), "player click walks third resident C to ground item")
	_drain_all_movers()
	check(k.get_resident_pockets(cid3).count_item("fruit_cherry") >= 2 and k.tile_map.get_ground_placement_at(c_click_spots[0].x, c_click_spots[0].y).is_empty(), "player-controlled C picked up fruit_cherry into C's own pockets")

	# Open Pocket Modal while controlling C -> verify real name + truncation-free header!
	k.ui_root.toggle_pockets()
	var pm: Variant = k.ui_root.pocket_modal
	check(pm.is_open and pm.bound_cid == cid3 and pm.resident_name == "小满三号" and pm.get_header_title() == "小满三号的口袋", "Pocket Modal for C displays '小满三号的口袋'", [pm.bound_cid, pm.resident_name, pm.get_header_title()])
	for vp_sz in [Vector2(1320, 828), Vector2(540, 360)]:
		pm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		pm.position = Vector2.ZERO
		pm.size = vp_sz
		pm._compute_layout()
		var ha: Dictionary = pm.get_header_layout_audit()
		check(not bool(ha.get("truncated", true)) and int(ha.get("overlaps", -1)) == 0 and int(ha.get("overflow", -1)) == 0, "C Pocket Modal header crisp at %dx%d" % [int(vp_sz.x), int(vp_sz.y)], ha)
	pm.close_modal()

	# Release C -> falls back to live Agent C; take B -> works identically
	k.release_player_control()
	check(k.get_controlled_cid() == "" and k.autonomy.get_owner(cid3) == "agent", "releasing C hands control cleanly back to C's live Agent")
	k.take_player_control("starter_uchi")
	check(k.get_controlled_cid() == "starter_uchi", "player can swap cleanly to Partner B")
	k.release_player_control()
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())


# =============================================================================
# 4. Role Boundaries, Privacy-Isolated Observe, Vision `look` & Social (`talk`/`gift`)
# =============================================================================
func _check_4_role_privacy_vision_and_social(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var gw := k.resident_gateway
	if not k.controlled_cid.is_empty():
		k.release_player_control()

	var ag_b := login("starter_uchi", 401)
	var ag_c := login(cid3, 402)
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	# Role-based authorization: C receives `wrong_role` on manager-only & hero-only verbs
	var forbidden_for_c := [
		["order_display", {"item_id": "furn_wooden_chair"}],
		["arrange_display", {"stock_id": "s1", "x": 1, "z": 1}],
		["curate_space", {"op": "set_cabin_theme", "payload": {"theme": "cozy"}}],
		["curate_space", {"op": "advise_renovation", "payload": {"note": "test"}}],
		["start_activity", {"kind": "read"}],
		["set_light", {"room": "main", "uid": "l1", "on": false}],
		["place_partner_cabin", {"cx": 10, "cz": 10}],
	]
	for idx in range(forbidden_for_c.size()):
		var vname := String(forbidden_for_c[idx][0])
		var vargs: Dictionary = forbidden_for_c[idx][1] as Dictionary
		var res_f := submit(ag_c, vname, vargs, "p3_role_forbid_%d" % idx)
		check(not bool(res_f.get("ok", true)) and String(res_f.get("reason", "")) == "wrong_role", "C rejected with wrong_role on %s" % vname, res_f)

	# Privacy-isolated observe(C)
	var obs_c_wrap: Dictionary = gw._handle_observe(cid3)
	var obs_c: Dictionary = obs_c_wrap.get("isle", {}) as Dictionary
	check(String(obs_c.get("name", "")) == "小满三号" and String(obs_c.get("role", "")) == "resident" and String(obs_c.get("home_id", "")) == "home_clover", "observe(C) returns C's own name/role/home_id", [obs_c.get("name"), obs_c.get("role"), obs_c.get("home_id")])
	check(int((obs_c.get("wallet", {}) as Dictionary).get("pocket_bells", -1)) == k.get_resident_wallet(cid3).pocket_bells, "observe(C) wallet matches C's own wallet")
	check(String((obs_c.get("document", {}) as Dictionary).get("text", "")) == "## 三号手帐\n最爱看星星", "observe(C) document matches C's own document")
	for priv_key in ["home", "wardrobe", "shop", "upstairs", "in_cabin", "visiting_home"]:
		check(not obs_c.has(priv_key) and not (obs_c.get("scene", {}) as Dictionary).has(priv_key), "observe(C) NEVER leaks private/manager key '%s'" % priv_key)

	# Place A, B, C together in earshot -> check scene.people + ambiguous/explicit talk + gift!
	var center_c := k.get_player_cell()
	var near_cells := _find_free_ground_cells_near(center_c, 6, 1, 3)
	check(near_cells.size() >= 2, "found nearby cells for 3-resident social test")
	_set_actor_cell("starter_uchi", near_cells[0])
	_set_actor_cell(cid3, near_cells[1])

	var obs_c_soc := gw._handle_observe(cid3).get("isle", {}) as Dictionary
	var people: Array = (obs_c_soc.get("scene", {}) as Dictionary).get("people", []) as Array
	var seen_ids := people.map(func(p: Dictionary) -> String: return String(p.get("char_id", "")))
	check("clover" in seen_ids and "starter_uchi" in seen_ids, "observe(C).scene.people lists both Clover and Partner with distances", people)

	# Vision `self.look` for C + SubViewport cleanup
	var look_c: Dictionary = gw._execute_method(ag_c, "self.look", {"lease_id": ag_c.lease_id})
	check(bool(look_c.get("ok", false)) or String(look_c.get("reason", "")) == "render_unavailable", "self.look(C) handles N-resident cleanly in headless/rendered mode", look_c)
	gw.vision.dispose_all()
	check(gw.vision._pool.is_empty() and gw.vision._requests.is_empty(), "vision.dispose_all() leaves zero leaked SubViewports")

	# 3-resident `talk`: ambiguous without target -> succeeds with explicit target -> auto-resolves when only 1 in earshot!
	var talk_amb := submit(ag_c, "talk", {"text": "大家好呀！"}, "p3_talk_amb")
	check(not bool(talk_amb.get("ok", true)) and String(talk_amb.get("reason", "")) == "ambiguous_target" and (talk_amb.get("candidates", []) as Array).size() >= 2, "3-resident talk without target returns ambiguous_target with candidates", talk_amb)
	var talk_exp := submit(ag_c, "talk", {"target": "starter_uchi", "text": "搭档今天店里忙吗？"}, "p3_talk_exp")
	check(bool(talk_exp.get("ok", false)) and String(talk_exp.get("listener", "")) == "starter_uchi", "talk with explicit target='starter_uchi' succeeds", talk_exp)

	# Move Clover far away (>10 cells) so ONLY Partner is in earshot of C -> talk without target auto-resolves!
	var far_spots := _find_free_ground_cells_near(center_c, 2, 12, 20)
	if not far_spots.is_empty():
		_set_actor_cell("clover", far_spots[0])
		var talk_auto := submit(ag_c, "talk", {"text": "现在只剩咱俩在聊啦"}, "p3_talk_auto")
		check(bool(talk_auto.get("ok", false)) and String(talk_auto.get("listener", "")) == "starter_uchi", "talk without target auto-resolves when only 1 other resident is in earshot", talk_auto)
		_set_actor_cell("clover", center_c)

	# Symmetric `gift` & legacy `gift_player`
	k.session.commit_op("system", "p3_seed_gifts", func() -> Dictionary:
		var pk_c := k.get_resident_pockets(cid3)
		pk_c.add_item("fruit_pear", 1, -1, "", {})
		pk_c.add_item("fruit_orange", 1, -1, "", {"locked": true})
		return {"ok": true}
	)
	var gift_amb := submit(ag_c, "gift", {"item_id": "fruit_pear", "note": "送给你"}, "p3_gift_amb")
	check(not bool(gift_amb.get("ok", true)) and String(gift_amb.get("reason", "")) == "ambiguous_target" and (gift_amb.get("candidates", []) as Array).size() >= 2, "3-resident gift without target returns ambiguous_target", gift_amb)
	var gift_locked := submit(ag_c, "gift", {"target": "starter_uchi", "item_id": "fruit_orange"}, "p3_gift_locked")
	check(not bool(gift_locked.get("ok", true)) and String(gift_locked.get("reason", "")) == "protected", "gift rejects locked/protected item", gift_locked)
	var b_pears_0 := k.get_resident_pockets("starter_uchi").count_item("fruit_pear")
	var gift_ok := submit(ag_c, "gift", {"target": "starter_uchi", "item_id": "fruit_pear", "note": "刚摘的梨"}, "p3_gift_ok")
	check(bool(gift_ok.get("ok", false)) and String(gift_ok.get("target", "")) == "starter_uchi", "symmetric gift from C -> B succeeds", gift_ok)
	check(k.get_resident_pockets(cid3).count_item("fruit_pear") == 0 and k.get_resident_pockets("starter_uchi").count_item("fruit_pear") == b_pears_0 + 1, "gift transferred pear from C pockets to B pockets")
	var b_pear_slot := _find_slot_with_item(k.get_resident_pockets("starter_uchi"), "fruit_pear")
	var b_pear_meta: Dictionary = k.get_resident_pockets("starter_uchi").get_slot(b_pear_slot).get("meta", {}) as Dictionary
	check(String(b_pear_meta.get("gift_from", "")) == cid3 and bool(b_pear_meta.get("protected", false)), "gifted item tagged gift_from=C and protected=true", b_pear_meta)

	# Legacy `gift_player` from C defaults to clover even with 3 residents!
	var gp_ok := submit(ag_c, "gift_player", {"item_id": "fruit_apple", "note": "给主角的苹果"}, "p3_gift_player_c")
	check(bool(gp_ok.get("ok", false)) and String(gp_ok.get("target", "")) == "clover", "legacy gift_player from C defaults cleanly to clover", gp_ok)

	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())



# =============================================================================
# 5. UI Checks (Villager Modal, Settings Modal, Daily Book, HUD) & MAX Cap
# =============================================================================
func _check_5_ui_three_residents_and_cap(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var ui: Node = k.ui_root

	# --- Villager Modal with 3 residents at 1320x828 & 540x360 ---
	ui.villager_modal.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	var vm = ui.villager_modal
	vm.open_modal(cid3)
	check(vm.is_open and vm._display_ids() == ["clover", "starter_uchi", cid3], "VillagerModal lists all 3 residents", vm._display_ids())
	check(vm._can_create_resident(), "VillagerModal enables '+ 新增居民' below MAX_PLAYABLE_RESIDENTS")

	for vp in [Vector2(1320, 828), Vector2(540, 360)]:
		vm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		vm.position = Vector2.ZERO
		vm.size = vp
		vm._layout_dirty = true
		vm._compute_layout()
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "p3_vm_%dx%d" % [int(vp.x), int(vp.y)]
		M.truncation_audit_enabled = true
		vm.queue_redraw()
		for _f in range(3):
			await process_frame
		M.truncation_audit_enabled = false
		var hits: Array = M.truncation_audit_hits.duplicate(true)
		M.truncation_audit_hits.clear()
		var rects: Array[Rect2] = [vm._close_rect, vm._add_resident_rect, vm._follow_rect, vm._control_rect, vm._chat_rect, vm._cfg_rect]
		if vp.x >= 540:
			rects.append(vm._cta_rect)
		var overlap := false
		var inside: bool = (vm._tile_hits.size() == 3) and bool(vm._add_resident_rect.has_area())
		for i in range(rects.size()):
			var r: Rect2 = rects[i]
			if not r.has_area():
				continue
			if not vm._panel_rect.grow(1.0).encloses(r):
				inside = false
			for j in range(i + 1, rects.size()):
				if rects[j].has_area() and r.grow(-0.5).intersects(rects[j].grow(-0.5)):
					overlap = true
		for th in vm._tile_hits:
			var tr: Rect2 = th["rect"] as Rect2
			if not vm._lcd_rect.grow(1.0).encloses(tr) or not tr.encloses(th["portrait"]) or not th["portrait"].has_area() or not (th["texture"] is Texture2D):
				inside = false
		check(hits.is_empty() and inside and not overlap, "VillagerModal 3-resident layout crisp at %dx%d (zero truncation/overlap)" % [int(vp.x), int(vp.y)], {"hits": hits, "inside": inside, "overlap": overlap, "tiles": vm._tile_hits.size()})

	# Full-body portrait distinctness + tile click view-only + "+ 新增居民" signal
	var reg_ui := ValleyCharacterRegistry.get_shared(k.world_props.catalog)
	var tex_a: Texture2D = vm._get_full_body_tex(reg_ui, "clover")
	var tex_b: Texture2D = vm._get_full_body_tex(reg_ui, "starter_uchi")
	var tex_c: Texture2D = vm._get_full_body_tex(reg_ui, cid3)
	check(tex_a != null and tex_b != null and tex_c != null and tex_c != tex_a and tex_c != tex_b, "VillagerModal resolves distinct full-body portrait texture for third resident")
	var ctl_before := k.get_controlled_cid()
	vm._gui_input(_click((vm._tile_hits[0]["rect"] as Rect2).get_center()))
	check(vm._selected_vid == "clover" and k.get_controlled_cid() == ctl_before, "clicking tile inspects resident without claiming control")
	var create_emitted := [false]
	var cb_cr := func() -> void: create_emitted[0] = true
	vm.create_resident_requested.connect(cb_cr)
	vm._gui_input(_click(vm._add_resident_rect.get_center()))
	vm.create_resident_requested.disconnect(cb_cr)
	check(bool(create_emitted[0]), "clicking '+ 新增居民' keycap emits create_resident_requested")
	vm.close_modal(true)

	# --- Settings Modal with 3 residents ---
	var sm = ui.settings_modal
	sm.setup(k.resident_gateway, k.villagers, k.db, k.onboarding, k.maibot_companion, k)
	sm.open_modal("system")
	check(sm._resident_ids() == ["clover", "starter_uchi", cid3], "SettingsModal lists all 3 residents dynamically", sm._resident_ids())
	check(sm._resident_display_name(cid3) == "小满三号", "SettingsModal resolves third resident real display name", sm._resident_display_name(cid3))
	# Cycle MaiBot bind across ALL 3 residents
	if k.maibot_companion != null:
		k.maibot_companion.set_bound_resident("clover")
		sm._toggle_maibot_bind_resident()
		var b1 := String(k.maibot_companion.bound_resident_id)
		sm._toggle_maibot_bind_resident()
		var b2 := String(k.maibot_companion.bound_resident_id)
		var b2_nm := String(k.maibot_companion.get_bound_resident_name())
		sm._toggle_maibot_bind_resident()
		var b3 := String(k.maibot_companion.bound_resident_id)
		check(b1 == "starter_uchi" and b2 == cid3 and b2_nm == "小满三号" and b3 == "clover", "SettingsModal MaiBot resident selector cycles cleanly across all 3 residents", [b1, b2, b2_nm, b3])
	# Select C in Settings system tab & audit layout at 1320x828 and 540x360
	sm._selected_resident_idx = 2
	for vp in [Vector2(1320, 828), Vector2(540, 360)]:
		sm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		sm.position = Vector2.ZERO
		sm.size = vp
		sm._compute_layout()
		var sa: Dictionary = sm.get_layout_audit()
		check(bool(sa.get("ok", false)), "SettingsModal layout clean with 3rd resident at %dx%d" % [int(vp.x), int(vp.y)], sa)
	# Independent credential revoke for C leaves A & B untouched
	var tok_b_keep := String(k.resident_gateway.issue_credential("starter_uchi").get("token", ""))
	var tok_c_tmp := String(k.resident_gateway.issue_credential(cid3).get("token", ""))
	k.resident_gateway.revoke_resident(cid3)
	var auth_c_rev: Dictionary = k.resident_gateway._handle_authenticate({"id": 501}, {"char_id": cid3, "token": tok_c_tmp, "lease_ttl_ms": 60000}, Time.get_ticks_msec())
	var cd_b_keep := {"id": 502}
	var auth_b_keep: Dictionary = k.resident_gateway._handle_authenticate(cd_b_keep, {"char_id": "starter_uchi", "token": tok_b_keep, "lease_ttl_ms": 60000}, Time.get_ticks_msec())
	check(not bool(auth_c_rev.get("ok", true)) and bool(auth_b_keep.get("ok", false)), "revoking C's credential never affects B's credential", [auth_c_rev, auth_b_keep])
	k.resident_gateway._handle_release(cd_b_keep, "starter_uchi", {"lease_id": cd_b_keep.get("lease_id", "")}, Time.get_ticks_msec())
	sm.close_modal()

	# --- Daily Book with 3 residents ---
	var dbk = ui.daily_book
	dbk.open(k)
	check(dbk._scope_modes() == ["clover", "starter_uchi", cid3, "all"], "DailyBook scope modes cover all 3 residents + 'all'", dbk._scope_modes())
	check(dbk._resident_name_for(cid3) == "小满三号", "DailyBook displays third resident real name", dbk._resident_name_for(cid3))
	# DailyBook opens aligned to the active controlled resident (cid3 here)
	check(dbk._current_scope() == cid3, "DailyBook opens aligned to controlled third resident tab", dbk._current_scope())
	dbk.queue_redraw()
	await process_frame
	dbk._cycle_scope()
	check(dbk._current_scope() == "all", "DailyBook cycles cleanly to 'all' tab", dbk._current_scope())
	dbk.queue_redraw()
	await process_frame
	dbk._cycle_scope()
	dbk._cycle_scope()
	dbk._cycle_scope()
	check(dbk._current_scope() == cid3, "DailyBook cycles cleanly back to third resident tab", dbk._current_scope())
	dbk.queue_redraw()
	await process_frame
	dbk.close_immediate()

	# --- HUD hover label when following C ---
	k.set_view_resident(cid3, true)
	var hud_lbl := String(ui.hud._camera_follow_hover_label())
	check("小满三号" in hud_lbl, "HUD camera follow label shows third resident real name", hud_lbl)

	# --- MAX_PLAYABLE_RESIDENTS (8) cap + VillagerModal pagination ---
	var added := 0
	for n in range(4, Kernel.MAX_PLAYABLE_RESIDENTS + 1):
		var cr_n := k.create_resident("小满%d号" % n, _sample_recipe(300 + n), "classic", "home_clover")
		if bool(cr_n.get("ok", false)):
			added += 1
	check(k.list_resident_ids().size() == Kernel.MAX_PLAYABLE_RESIDENTS and added == Kernel.MAX_PLAYABLE_RESIDENTS - 3, "can create residents up to MAX_PLAYABLE_RESIDENTS (%d)" % Kernel.MAX_PLAYABLE_RESIDENTS, k.list_resident_ids().size())
	var cr_over := k.create_resident("超员九号", _sample_recipe(999), "classic", "home_clover")
	check(not bool(cr_over.get("ok", true)) and String(cr_over.get("reason", "")) == "max_residents_reached", "creating beyond MAX_PLAYABLE_RESIDENTS rejected with max_residents_reached", cr_over)

	vm.open_modal("clover")
	check(not vm._can_create_resident(), "VillagerModal disables '+ 新增居民' at MAX_PLAYABLE_RESIDENTS cap")
	vm.size = Vector2(1320, 828)
	vm._layout_dirty = true
	vm._compute_layout()
	vm.queue_redraw()
	await process_frame
	check(vm._tile_hits.size() == 4 and vm._page_next_rect.has_area(), "VillagerModal paginates 8 residents into clean 2x2 tile pages", [vm._tile_hits.size(), vm._page_next_rect])
	vm._gui_input(_click(vm._page_next_rect.get_center()))
	await process_frame
	check(vm._list_page == 1 and vm._tile_hits.size() == 4, "VillagerModal next-page chevron navigates to residents 5..8 cleanly", [vm._list_page, vm._tile_hits.size()])
	vm.close_modal(true)


# =============================================================================
# Phase 3B Helpers & Ocean 3-Resident Fixture
# =============================================================================
func _setup_ocean_tri_homestead(slot_name: String, dir_path: String) -> Dictionary:
	await _close_k()
	var boot_r := _open_p3(slot_name, dir_path)
	check(bool(boot_r.get("ok", false)), "P3B boot fresh ocean slot %s" % slot_name, boot_r)
	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("小满", "clover", "north", 0)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		var cb_r := k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		check(bool(cb_r.get("ok", false)), "P3B place partner cabin on ocean plaza", cb_r)
	var site := k._find_pitch_tent_site_near_player()
	if site.x < 0:
		site = IsleOnboardingRef.find_starter_site(k.tile_map)
	check(site.x >= 0 and k._do_pitch_tent(site), "P3B pitch player tent for active ocean homestead")
	await physics_frame
	await physics_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	var cr := k.create_resident("海风三号", _sample_recipe(388), "classic", "home_clover")
	check(bool(cr.get("ok", false)), "P3B create ocean Resident #3", cr)
	var cid3 := String(cr.get("char_id", ""))
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	return {"slot": slot_name, "dir": dir_path, "cid3": cid3}


func _find_placement_by_kinds(kinds: Array[String]) -> Dictionary:
	for pid_k in k.tile_map.placements.keys():
		var pd := k.tile_map.placements[pid_k] as Dictionary
		if String(pd.get("kind", "")) in kinds:
			var cx := int(pd.get("cx", -1))
			var cz := int(pd.get("cz", -1))
			for off in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var sc: Vector2i = Vector2i(cx, cz) + off
				if k.tile_map.in_bounds(sc.x, sc.y) and k.tile_map.get_walkable_land(sc.x, sc.y) and k.tile_nav.is_walkable(sc.x, sc.y):
					return {"pid": String(pid_k), "cell": Vector2i(cx, cz), "stand": sc, "placement": pd}
	return {}


func _find_shore_water_pairs(want: int = 2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var used_water := {}
	for cz in range(4, IsleTileMap.HEIGHT - 4):
		for cx in range(4, IsleTileMap.WIDTH - 4):
			if not k.tile_map.get_walkable_land(cx, cz) or not k.tile_nav.is_walkable(cx, cz):
				continue
			for off in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var wc := Vector2i(cx + off.x, cz + off.y)
				if not k.tile_map.in_bounds(wc.x, wc.y) or used_water.has(wc):
					continue
				if k.fishing.detect_water_habitat(k.tile_map, wc).is_empty():
					continue
				var too_close := false
				for ex in out:
					var ew: Vector2i = ex["water"] as Vector2i
					if Vector2(wc - ew).length() < 5.0:
						too_close = true
						break
				if too_close:
					continue
				used_water[wc] = true
				out.append({"stand": Vector2i(cx, cz), "water": wc})
				if out.size() >= want:
					return out
	return out


func _find_ocean_entry_pair() -> Dictionary:
	if k.sea_field == null:
		return {}
	for cz in range(2, IsleTileMap.HEIGHT - 2):
		for cx in range(2, IsleTileMap.WIDTH - 2):
			var ec := Vector2i(cx, cz)
			if not k.sea_field.is_entry_cell(ec) or not k.tile_nav.is_walkable(ec.x, ec.y):
				continue
			var sc := k.sea_field.get_entry_sea_cell(ec)
			if sc.x < 0 or not k.sea_field.is_swimmable(sc.x, sc.y):
				continue
			if absi(sc.x - ec.x) + absi(sc.y - ec.y) != 1:
				continue
			# Also find a neighboring swimmable cell to swim to!
			var next_sc := Vector2i(-1, -1)
			for off in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var cand: Vector2i = sc + off
				if cand != ec and k.sea_field.is_swimmable(cand.x, cand.y):
					next_sc = cand
					break
			if next_sc.x >= 0:
				return {"entry": ec, "sea": sc, "next_sea": next_sc}
	return {}


# =============================================================================
# 6. Phase 3B Activities 1-5: Gathering, DIY Crafting, Wardrobe, Eating, Rest
# =============================================================================
func _check_6_phase3b_gathering_diy_wardrobe_eat_rest(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var gw := k.resident_gateway
	var ag_b := login("starter_uchi", 601)
	var ag_c := login(cid3, 602)
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	# --- 1. Gathering (chop_tree & hit_rock) ---
	var tree_t := _find_placement_by_kinds(["tree", "hardwood_tree", "cedar_tree", "fruit_tree", "palm_tree"])
	var rock_t := _find_placement_by_kinds(["rock"])
	check(not tree_t.is_empty() and not rock_t.is_empty(), "P3B found live tree and rock targets on island")
	k.session.commit_op("system", "p3b_seed_gather_tools", func() -> Dictionary:
		k.get_resident_pockets("starter_uchi").add_item("tool_flimsy_axe", 1)
		k.get_resident_pockets(cid3).add_item("tool_flimsy_axe", 1)
		k.get_resident_pockets(cid3).add_item("tool_flimsy_shovel", 1)
		return {"ok": true}
	)
	var cl_pk_before := JSON.stringify(k.pockets.to_dict())
	var cl_bd_before := k.get_resident_body("clover").to_dict()

	# Reach guard: far resident cannot chop_tree
	var far_c := _find_free_ground_cells_near(tree_t["stand"] as Vector2i, 1, 8, 18)
	if not far_c.is_empty():
		_set_actor_cell("starter_uchi", far_c[0])
		var far_r := submit(ag_b, "chop_tree", {"pid": tree_t["pid"]}, "p3b_chop_far")
		check(not bool(far_r.get("ok", true)) and String(far_r.get("reason", "")) == "too_far", "P3B chop_tree enforces reach check (too_far)", far_r)

	# Partner chops tree -> drops land strictly in Partner's pockets, body drains effort, Clover untouched
	_set_actor_cell("starter_uchi", tree_t["stand"] as Vector2i)
	var b_en_0 := k.get_resident_body("starter_uchi").energy
	var b_wood_0 := k.get_resident_pockets("starter_uchi").count_item("wood_normal") + k.get_resident_pockets("starter_uchi").count_item("wood_soft") + k.get_resident_pockets("starter_uchi").count_item("wood_hard")
	var chop1 := submit(ag_b, "chop_tree", {"pid": tree_t["pid"]}, "p3b_b_chop1")
	check(bool(chop1.get("ok", false)) and String(chop1.get("actor_cid", "")) == "starter_uchi", "P3B Partner chop_tree succeeds", chop1)
	var b_wood_1 := k.get_resident_pockets("starter_uchi").count_item("wood_normal") + k.get_resident_pockets("starter_uchi").count_item("wood_soft") + k.get_resident_pockets("starter_uchi").count_item("wood_hard")
	check(b_wood_1 > b_wood_0 and k.get_resident_body("starter_uchi").energy < b_en_0, "P3B Partner chop_tree lands wood in Partner pockets and drains Partner body effort", [b_wood_0, b_wood_1, b_en_0, k.get_resident_body("starter_uchi").energy])
	check(JSON.stringify(k.pockets.to_dict()) == cl_pk_before and k.get_resident_body("clover").to_dict() == cl_bd_before, "P3B Partner chop_tree leaves Clover pockets & body untouched")
	var chop_replay := submit(ag_b, "chop_tree", {"pid": tree_t["pid"]}, "p3b_b_chop1")
	check(bool(chop_replay.get("replayed", false)), "P3B chop_tree receipt idempotency replays cleanly", chop_replay)

	# Shared daily tree-chop limit (max 3 across ALL residents on the same tree!)
	_set_actor_cell(cid3, tree_t["stand"] as Vector2i)
	var chop2 := submit(ag_c, "chop_tree", {"pid": tree_t["pid"]}, "p3b_c_chop2")
	var chop3 := submit(ag_c, "chop_tree", {"pid": tree_t["pid"]}, "p3b_c_chop3")
	var chop4 := submit(ag_c, "chop_tree", {"pid": tree_t["pid"]}, "p3b_c_chop4")
	check(bool(chop2.get("ok", false)) and bool(chop3.get("ok", false)) and not bool(chop4.get("ok", true)), "P3B shared daily tree-chop cap enforced across B and C (3 max)", [chop2.get("ok"), chop3.get("ok"), chop4])

	# Resident #3 hits rock -> ore/stone lands strictly in C pockets, drains C body effort, Clover untouched
	_set_actor_cell(cid3, rock_t["stand"] as Vector2i)
	var c_en_0 := k.get_resident_body(cid3).energy
	var c_ore_0 := k.get_resident_pockets(cid3).count_item("stone") + k.get_resident_pockets(cid3).count_item("clay") + k.get_resident_pockets(cid3).count_item("iron_nugget") + k.get_resident_pockets(cid3).count_item("gold_nugget")
	var hit1 := submit(ag_c, "hit_rock", {"pid": rock_t["pid"]}, "p3b_c_rock1")
	check(bool(hit1.get("ok", false)) and String(hit1.get("actor_cid", "")) == cid3, "P3B Resident #3 hit_rock succeeds", hit1)
	var c_ore_1 := k.get_resident_pockets(cid3).count_item("stone") + k.get_resident_pockets(cid3).count_item("clay") + k.get_resident_pockets(cid3).count_item("iron_nugget") + k.get_resident_pockets(cid3).count_item("gold_nugget")
	check(c_ore_1 > c_ore_0 and k.get_resident_body(cid3).energy < c_en_0, "P3B Resident #3 hit_rock lands ore in C pockets and drains C body effort", [c_ore_0, c_ore_1])
	check(JSON.stringify(k.pockets.to_dict()) == cl_pk_before, "P3B hit_rock leaves Clover pockets untouched")

	# --- 2. DIY Crafting (craft_diy + locked item guard + DIY Modal binding) ---
	var wb_stand := k.tile_map.get_plaza_origin() + Vector2i(5, 2)
	_set_actor_cell("starter_uchi", wb_stand)
	_set_actor_cell(cid3, wb_stand)
	k.session.commit_op("system", "p3b_seed_diy", func() -> Dictionary:
		k.diy.learn_recipe("diy_flimsy_rod")
		k.get_resident_pockets("starter_uchi").add_item("tree_branch", 5)
		k.get_resident_pockets(cid3).add_item("tree_branch", 5, -1, "", {"locked": true})
		return {"ok": true}
	)
	var b_rods_0 := k.get_resident_pockets("starter_uchi").count_item("tool_flimsy_rod")
	var b_craft := submit(ag_b, "craft_diy", {"recipe_id": "diy_flimsy_rod", "qty": 1}, "p3b_b_diy")
	check(bool(b_craft.get("ok", false)) and String(b_craft.get("actor_cid", "")) == "starter_uchi", "P3B Partner craft_diy succeeds at workbench", b_craft)
	check(k.get_resident_pockets("starter_uchi").count_item("tool_flimsy_rod") == b_rods_0 + 1 and k.get_resident_pockets("starter_uchi").count_item("tree_branch") == 0, "P3B Partner craft_diy deducts Partner materials and places output in Partner pockets")
	check(JSON.stringify(k.pockets.to_dict()) == cl_pk_before, "P3B Partner craft_diy leaves Clover pockets untouched")

	# Locked ingredients refused for C, unlocked succeed
	var c_craft_locked := submit(ag_c, "craft_diy", {"recipe_id": "diy_flimsy_rod", "qty": 1}, "p3b_c_diy_locked")
	check(not bool(c_craft_locked.get("ok", true)), "P3B Resident #3 craft_diy refuses locked materials", c_craft_locked)
	k.session.commit_op("system", "p3b_seed_diy_c_unlocked", func() -> Dictionary:
		k.get_resident_pockets(cid3).add_item("tree_branch", 5)
		return {"ok": true}
	)
	var c_rods_0 := k.get_resident_pockets(cid3).count_item("tool_flimsy_rod")
	var c_craft_ok := submit(ag_c, "craft_diy", {"recipe_id": "diy_flimsy_rod", "qty": 1}, "p3b_c_diy_ok")
	check(bool(c_craft_ok.get("ok", false)) and k.get_resident_pockets(cid3).count_item("tool_flimsy_rod") == c_rods_0 + 1, "P3B Resident #3 craft_diy succeeds with own unlocked branches", c_craft_ok)

	# DIY Modal bound_cid + control_switch_seq safety
	k.take_player_control(cid3)
	k.ui_root.open_diy(true)
	var dm: Variant = k.ui_root.diy_modal
	check(dm.is_open and dm.bound_cid == cid3 and dm.bound_control_seq == k.control_switch_seq and dm.pockets == k.get_resident_pockets(cid3), "P3B DIY modal binds explicitly to controlled Resident #3 + control_switch_seq", dm.get_bound_context())
	var stale_seq: int = int(dm.bound_control_seq)
	k.take_player_control("starter_uchi")
	check(not dm.is_open, "P3B DIY modal auto-closes on control switch from C to B")
	# Simulate stale bound_control_seq submit attempt -> must reject without mutating anyone's pockets!
	dm.bound_cid = cid3
	dm.bound_control_seq = stale_seq
	var c_rods_before_stale := k.get_resident_pockets(cid3).count_item("tool_flimsy_rod")
	var b_rods_before_stale := k.get_resident_pockets("starter_uchi").count_item("tool_flimsy_rod")
	k._on_diy_craft("diy_flimsy_rod", 1)
	check(k.get_resident_pockets(cid3).count_item("tool_flimsy_rod") == c_rods_before_stale and k.get_resident_pockets("starter_uchi").count_item("tool_flimsy_rod") == b_rods_before_stale, "P3B stale DIY modal craft rejected cleanly on control_switch_seq mismatch")
	k.release_player_control()
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	# --- 3. Wardrobe (wear, wear_design, clear_design, try_on + reload persistence) ---
	var cl_closet_before := k.closet.to_dict()
	k.session.commit_op("system", "p3b_seed_wardrobe", func() -> Dictionary:
		k.get_resident_pockets(cid3).add_item("beret_clover", 1, -1, "", {"dye": 2})
		k.get_resident_pockets("starter_uchi").add_item("beret_clover", 1, -1, "", {"dye": 1})
		if k.designs.slots.is_empty():
			var px := PackedInt32Array()
			px.resize(16 * 16)
			px.fill(1)
			k.designs.save_slot("p3b_pat", "s16", "海浪格子", px)
		return {"ok": true}
	)
	var design_id := String((k.designs.slots[0] as Dictionary).get("id", ""))
	var c_beret_s := _find_slot_with_item(k.get_resident_pockets(cid3), "beret_clover")
	var c_beret_item := k.get_resident_pockets(cid3).get_slot(c_beret_s)
	var c_tex_before := k.get_resident_actor(cid3).tex_front
	var c_wear := submit(ag_c, "wear", {"slot": c_beret_s, "item": c_beret_item}, "p3b_c_wear")
	check(bool(c_wear.get("ok", false)) and k.get_resident_closet(cid3).equipped.get("hat", "") == "beret_clover" and int(k.get_resident_closet(cid3).equipped_variant.get("hat", -1)) == 2, "P3B Resident #3 wear from own pocket updates C closet with dye=2", c_wear)
	check(k.get_resident_actor(cid3).tex_front != null and k.get_resident_actor(cid3).tex_front != c_tex_before, "P3B Resident #3 live 3D actor texture re-baked after wear")
	check(k.closet.to_dict() == cl_closet_before, "P3B Resident #3 wear leaves Clover closet 100% untouched")

	var b_beret_s := _find_slot_with_item(k.get_resident_pockets("starter_uchi"), "beret_clover")
	var b_wear := submit(ag_b, "wear", {"slot": b_beret_s, "item": k.get_resident_pockets("starter_uchi").get_slot(b_beret_s)}, "p3b_b_wear")
	check(bool(b_wear.get("ok", false)) and k.get_resident_closet("starter_uchi").equipped.get("hat", "") == "beret_clover", "P3B Partner wear updates Partner closet cleanly", b_wear)

	# wear_design & clear_design per-resident isolation
	var c_wd := submit(ag_c, "wear_design", {"design_id": design_id, "garment_id": "canvas_tee", "slot": "outfit"}, "p3b_c_wd")
	var b_wd := submit(ag_b, "wear_design", {"design_id": design_id, "garment_id": "canvas_tee", "slot": "outfit"}, "p3b_b_wd")
	check(bool(c_wd.get("ok", false)) and bool(b_wd.get("ok", false)), "P3B both Partner & C wear custom design independently", [c_wd, b_wd])
	check(String(k.get_resident_closet(cid3).worn_design.get("outfit", "")) == design_id and String(k.get_resident_closet("starter_uchi").worn_design.get("outfit", "")) == design_id and String(k.closet.worn_design.get("outfit", "")) == "", "P3B worn_design stored per-resident without touching Clover")

	# Persist wardrobe & designs across save/reload!
	k.session.flush_pending_save(true, "p3b_wardrobe_save")
	var slot_nm := String(ctx["slot"])
	var slot_dir := String(ctx["dir"])
	await _close_k()
	var rb_w := _open_p3(slot_nm, slot_dir)
	check(bool(rb_w.get("ok", false)), "P3B reload after wardrobe changes", rb_w)
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	check(k.get_resident_closet(cid3).equipped.get("hat", "") == "beret_clover" and String(k.get_resident_closet(cid3).worn_design.get("outfit", "")) == design_id, "P3B Resident #3 outfit & worn_design persist across reload")
	check(k.get_resident_closet("starter_uchi").equipped.get("hat", "") == "beret_clover" and String(k.get_resident_closet("starter_uchi").worn_design.get("outfit", "")) == design_id, "P3B Partner outfit & worn_design persist across reload")
	check(k.closet.to_dict() == cl_closet_before, "P3B Clover closet still untouched after reload")

	gw = k.resident_gateway
	ag_b = login("starter_uchi", 603)
	ag_c = login(cid3, 604)
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})
	var c_clr := submit(ag_c, "clear_design", {"slot": "outfit"}, "p3b_c_clr")
	check(bool(c_clr.get("ok", false)) and String(k.get_resident_closet(cid3).worn_design.get("outfit", "")) == "" and String(k.get_resident_closet("starter_uchi").worn_design.get("outfit", "")) == design_id, "P3B clear_design clears ONLY C's worn_design, leaving B intact", c_clr)

	# --- 4. Eating (eat_meal via gateway & Pocket Modal "eat") ---
	k.session.commit_op("system", "p3b_seed_food", func() -> Dictionary:
		k.get_resident_pockets(cid3).add_item("fruit_apple", 2)
		k.get_resident_pockets("starter_uchi").add_item("fruit_apple", 2)
		k.get_resident_body(cid3).fullness = 40.0
		k.get_resident_body(cid3).energy = 50.0
		k.get_resident_body("starter_uchi").fullness = 42.0
		k.get_resident_body("starter_uchi").energy = 52.0
		return {"ok": true}
	)
	var cl_st_0 := k.stamina.current
	var cl_full_0 := k.villagers.life.fullness
	var cl_ap_0 := k.pockets.count_item("fruit_apple")

	var c_ap_s := _find_slot_with_item(k.get_resident_pockets(cid3), "fruit_apple")
	var c_st_0 := k.get_resident_stamina(cid3).current
	var c_eat := submit(ag_c, "eat_meal", {"slot": c_ap_s, "item": k.get_resident_pockets(cid3).get_slot(c_ap_s)}, "p3b_c_eat")
	check(bool(c_eat.get("ok", false)) and String(c_eat.get("actor_cid", "")) == cid3, "P3B Resident #3 eat_meal succeeds", c_eat)
	check(k.get_resident_pockets(cid3).count_item("fruit_apple") == 1 and k.get_resident_stamina(cid3).current == c_st_0 and k.get_resident_body(cid3).fullness > 40.0 and k.get_resident_body(cid3).energy > 50.0, "P3B Resident #3 eat_meal consumes C apple and raises C fullness/energy without arming rock-smash stamina")
	check(k.stamina.current == cl_st_0 and is_equal_approx(k.villagers.life.fullness, cl_full_0) and k.pockets.count_item("fruit_apple") == cl_ap_0, "P3B Resident #3 eat_meal leaves Clover untouched")

	# Player-controlled Partner eating via Pocket Modal action
	k.take_player_control("starter_uchi")
	var b_ap_s := _find_slot_with_item(k.get_resident_pockets("starter_uchi"), "fruit_apple")
	var b_st_0 := k.get_resident_stamina("starter_uchi").current
	k._on_partner_pocket_action("starter_uchi", k.get_resident_pockets("starter_uchi"), k.get_resident_wallet("starter_uchi"), "eat", b_ap_s, {"expected": k.get_resident_pockets("starter_uchi").get_slot(b_ap_s)})
	check(k.get_resident_pockets("starter_uchi").count_item("fruit_apple") == 1 and k.get_resident_stamina("starter_uchi").current > b_st_0 and k.get_resident_body("starter_uchi").fullness > 42.0, "P3B player-controlled Partner pocket 'eat' updates Partner stamina & fullness only")
	check(k.stamina.current == cl_st_0 and is_equal_approx(k.villagers.life.fullness, cl_full_0), "P3B Partner pocket 'eat' leaves Clover untouched")
	k.release_player_control()
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	# --- 5. Rest (set_rest) ---
	check(k.villagers.life.mode == "awake", "P3B Clover starts awake before non-hero rest")
	var c_sleep := submit(ag_c, "set_rest", {"mode": "sleep"}, "p3b_c_sleep")
	var b_rest := submit(ag_b, "set_rest", {"mode": "rest"}, "p3b_b_rest")
	check(bool(c_sleep.get("ok", false)) and k.get_resident_body(cid3).mode == "sleep", "P3B Resident #3 enters sleep cleanly", c_sleep)
	check(bool(b_rest.get("ok", false)) and k.get_resident_body("starter_uchi").mode == "rest", "P3B Partner enters rest cleanly", b_rest)
	check(k.villagers.life.mode == "awake" and k.get_resident_body("clover").mode == "awake", "P3B non-hero rest/sleep NEVER mutates Clover's mode or hero_life")
	var c_wake := submit(ag_c, "set_rest", {"mode": "awake"}, "p3b_c_wake")
	var b_wake := submit(ag_b, "set_rest", {"mode": "awake"}, "p3b_b_wake")
	check(bool(c_wake.get("ok", false)) and k.get_resident_body(cid3).mode == "awake" and bool(b_wake.get("ok", false)) and k.get_resident_body("starter_uchi").mode == "awake", "P3B both B and C wake cleanly")

	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())



# =============================================================================
# 7. Phase 3B Activity 6: Real Multi-Resident Fishing & Single-Settlement Race
# =============================================================================
func _check_7_phase3b_fishing_and_single_settlement(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var gw := k.resident_gateway
	var ag_b := login("starter_uchi", 701)
	var ag_c := login(cid3, 702)
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	# 1. Old instant "fish" cheat is REJECTED in manager_only mode!
	var b_fish_cheat := submit(ag_b, "fish", {}, "p3b_fish_cheat_b")
	var c_fish_cheat := submit(ag_c, "fish", {}, "p3b_fish_cheat_c")
	check(not bool(b_fish_cheat.get("ok", true)) and String(b_fish_cheat.get("reason", "")) == "use_cast_line", "P3B Partner instant 'fish' cheat rejected with use_cast_line", b_fish_cheat)
	check(not bool(c_fish_cheat.get("ok", true)) and String(c_fish_cheat.get("reason", "")) == "use_cast_line", "P3B Resident #3 instant 'fish' cheat rejected with use_cast_line", c_fish_cheat)

	# 2. Simultaneous real casts by B & C on shared IsleFishing.active_shadows
	var pairs := _find_shore_water_pairs(2)
	check(pairs.size() >= 2, "P3B found 2 distinct shore/water pairs for simultaneous fishing")
	var b_stand: Vector2i = pairs[0]["stand"] as Vector2i
	var b_water: Vector2i = pairs[0]["water"] as Vector2i
	var c_stand: Vector2i = pairs[1]["stand"] as Vector2i
	var c_water: Vector2i = pairs[1]["water"] as Vector2i
	_set_actor_cell("starter_uchi", b_stand)
	_set_actor_cell(cid3, c_stand)
	k.session.commit_op("system", "p3b_seed_rods", func() -> Dictionary:
		if k._find_tool_slot_by_kind_in(k.get_resident_pockets("starter_uchi"), "rod") < 0:
			k.get_resident_pockets("starter_uchi").add_item("tool_flimsy_rod", 1)
		if k._find_tool_slot_by_kind_in(k.get_resident_pockets(cid3), "rod") < 0:
			k.get_resident_pockets(cid3).add_item("tool_flimsy_rod", 1)
		return {"ok": true}
	)
	var b_cast := submit(ag_b, "cast_line", {"cx": b_water.x, "cz": b_water.y}, "p3b_b_cast")
	var c_cast := submit(ag_c, "cast_line", {"cx": c_water.x, "cz": c_water.y}, "p3b_c_cast")
	check(bool(b_cast.get("ok", false)) and bool(c_cast.get("ok", false)), "P3B both Partner & C cast real fishing lines simultaneously", [b_cast, c_cast])
	check(k.fishing.is_resident_casting("starter_uchi") and k.fishing.is_resident_casting(cid3) and not k.fishing.is_resident_casting("clover"), "P3B fishing cast states isolated per resident (B & C casting, Clover idle)")
	k.world_props.sync_living_critters_and_sky(k.fishing, k.bugs, null, k.player_actor)
	check(k.world_props._extra_bobbers.size() == 2, "P3B 3D world renders 2 independent non-hero bobbers simultaneously", k.world_props._extra_bobbers.size())
	var obs_b_f: Dictionary = gw._handle_observe("starter_uchi").get("isle", {}) as Dictionary
	var obs_c_f: Dictionary = gw._handle_observe(cid3).get("isle", {}) as Dictionary
	var obs_a_f: Dictionary = gw._handle_observe("clover").get("isle", {}) as Dictionary
	check(String(obs_b_f.get("fishing_state", "idle")) != "idle" and String(obs_c_f.get("fishing_state", "idle")) != "idle" and String(obs_a_f.get("fishing_state", "idle")) == "idle", "P3B observe().fishing_state reflects each resident's own cast")

	# 3. Single-settlement race: two residents CANNOT double-catch the same shadow uid!
	var dt_f := k.clock.get_datetime()
	k.fishing.refresh_nearby_shadows(b_water, k.tile_map, k.db, k.clock.hemisphere, int(dt_f.get("month", 6)), int(dt_f.get("hour", 10)), k.is_currently_raining(), k.session.world_seed, b_water)
	check(not k.fishing.active_shadows.is_empty(), "P3B shared active_shadows populated for race test")
	var race_uid := String(k.fishing.active_shadows.keys()[0])
	var b_cst := k.fishing.get_cast_state("starter_uchi")
	var c_cst := k.fishing.get_cast_state(cid3)
	b_cst["cast_state"] = "biting"
	b_cst["hooked_shadow_uid"] = race_uid
	(k.fishing.active_shadows[race_uid] as Dictionary)["claimed_by_cid"] = "starter_uchi"
	check(k.fishing._is_shadow_claimed_by_other(race_uid, cid3), "P3B shadow claimed by Partner cannot be hooked by Resident #3")

	# Even under a direct concurrent reel race targeting the same shadow uid, settle STRICTLY ONCE!
	c_cst["cast_state"] = "biting"
	c_cst["hooked_shadow_uid"] = race_uid
	var daily_before := k.fishing.daily_spawn_count
	var b_en_fish_0 := k.get_resident_body("starter_uchi").energy
	var c_en_fish_0 := k.get_resident_body(cid3).energy
	var b_fish_cnt_0 := _count_fish_in_pockets(k.get_resident_pockets("starter_uchi"))
	var c_fish_cnt_0 := _count_fish_in_pockets(k.get_resident_pockets(cid3))
	var cl_fish_cnt_0 := _count_fish_in_pockets(k.pockets)

	var r_win := k.execute_resident_reel_in("starter_uchi")
	var r_lose := k.execute_resident_reel_in(cid3)
	check(bool(r_win.get("ok", false)) and not bool(r_lose.get("ok", true)) and String(r_lose.get("reason", "")) == "already_caught", "P3B single-settlement fish race: winner succeeds, second attempt fails with already_caught", [r_win.get("ok"), r_lose])
	check(k.fishing.daily_spawn_count == daily_before + 1 and not k.fishing.active_shadows.has(race_uid), "P3B single-settlement increments daily_spawn_count ONCE and erases shadow")
	check(_count_fish_in_pockets(k.get_resident_pockets("starter_uchi")) == b_fish_cnt_0 + 1 and _count_fish_in_pockets(k.get_resident_pockets(cid3)) == c_fish_cnt_0 and _count_fish_in_pockets(k.pockets) == cl_fish_cnt_0, "P3B caught fish lands ONLY in winner's pockets")
	check(k.get_resident_body("starter_uchi").energy < b_en_fish_0 and is_equal_approx(k.get_resident_body(cid3).energy, c_en_fish_0), "P3B fishing effort & settlement apply ONLY to winner (C body untouched)", [b_en_fish_0, k.get_resident_body("starter_uchi").energy, c_en_fish_0, k.get_resident_body(cid3).energy])

	# 4. End-to-end real cast -> bite -> auto-reel via tick_all_fishing_casts for Resident #3 + reload persistence!
	var sh_e2e := k.fishing.spawn_shadow_at(c_water, k.tile_map, k.db, k.clock.hemisphere, int(dt_f.get("month", 6)), int(dt_f.get("hour", 10)), k.is_currently_raining(), k.session.world_seed, k.get_resident_actor(cid3).current_anchor_pos)
	check(not sh_e2e.is_empty(), "P3B spawned real water shadow at C's fishing spot")
	var c_cast2 := submit(ag_c, "cast_line", {"cx": c_water.x, "cz": c_water.y}, "p3b_c_cast_e2e")
	check(bool(c_cast2.get("ok", false)), "P3B Resident #3 e2e cast_line succeeds", c_cast2)
	var c_fish_pre := _count_fish_in_pockets(k.get_resident_pockets(cid3))
	# Advance flight + float + attract + nibbles + bite until auto-reel catches!
	for _t in range(420):
		k.tick_all_fishing_casts(0.05, k.tile_map)
		if _count_fish_in_pockets(k.get_resident_pockets(cid3)) > c_fish_pre:
			break
	check(_count_fish_in_pockets(k.get_resident_pockets(cid3)) == c_fish_pre + 1 and not k.fishing.is_resident_casting(cid3), "P3B Resident #3 end-to-end bite-to-catch lands fish in C pockets automatically")
	k.world_props.sync_living_critters_and_sky(k.fishing, k.bugs, null, k.player_actor)
	check(k.world_props._extra_bobbers.is_empty(), "P3B extra bobbers cleaned up cleanly when casts end")

	# Verify persistence across save/reload!
	var c_fish_saved := _count_fish_in_pockets(k.get_resident_pockets(cid3))
	var b_fish_saved := _count_fish_in_pockets(k.get_resident_pockets("starter_uchi"))
	k.session.flush_pending_save(true, "p3b_fish_save")
	await _close_k()
	var rb_f := _open_p3(String(ctx["slot"]), String(ctx["dir"]))
	check(bool(rb_f.get("ok", false)), "P3B reload after multi-resident fishing", rb_f)
	if not k.controlled_cid.is_empty():
		k.release_player_control()
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	check(_count_fish_in_pockets(k.get_resident_pockets(cid3)) == c_fish_saved and _count_fish_in_pockets(k.get_resident_pockets("starter_uchi")) == b_fish_saved, "P3B caught fish persist in each resident's pockets across reload")


func _count_fish_in_pockets(pk: IslePockets) -> int:
	var n := 0
	for i in range(pk.capacity):
		var sd := pk.get_slot(i)
		var iid := String(sd.get("id", ""))
		if not iid.is_empty() and k.db.get_item_category(iid) == "fish":
			n += int(sd.get("qty", 1))
	return n


func _count_sea_in_pockets(pk: IslePockets) -> int:
	var n := 0
	for i in range(pk.capacity):
		var sd := pk.get_slot(i)
		var iid := String(sd.get("id", ""))
		if not iid.is_empty() and (iid == "natural_pearl" or iid.begins_with("sea_")):
			n += int(sd.get("qty", 1))
	return n


# =============================================================================
# 8. Phase 3B Activity 7 (Swimming/Diving + Single-Settlement) & Controller-Swap Parity
# =============================================================================
func _check_8_phase3b_swimming_diving_and_controller_parity(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var gw := k.resident_gateway
	var ag_b := login("starter_uchi", 801)
	var ag_c := login(cid3, 802)
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	var pair := _find_ocean_entry_pair()
	check(not pair.is_empty(), "P3B found valid ocean beach entry + swimmable sea cell")
	var entry_c: Vector2i = pair["entry"] as Vector2i
	var sea_c: Vector2i = pair["sea"] as Vector2i
	var next_sea_c: Vector2i = pair["next_sea"] as Vector2i

	# 1. Without wetsuit -> enter_water rejected with need_wetsuit!
	_set_actor_cell(cid3, entry_c)
	var no_ws := submit(ag_c, "enter_water", {"cx": sea_c.x, "cz": sea_c.y}, "p3b_no_wetsuit")
	check(not bool(no_ws.get("ok", true)) and String(no_ws.get("reason", "")) == "need_wetsuit", "P3B Resident #3 without wetsuit rejected with need_wetsuit", no_ws)

	# 2. Equip wetsuit in C's own closet -> enter ocean water, Clover stays dry on land!
	k.session.commit_op("system", "p3b_seed_wetsuits", func() -> Dictionary:
		k.get_resident_pockets(cid3).add_item("wetsuit_stripe", 1)
		k.get_resident_pockets("starter_uchi").add_item("wetsuit_stripe", 1)
		return {"ok": true}
	)
	var c_ws_s := _find_slot_with_item(k.get_resident_pockets(cid3), "wetsuit_stripe")
	var c_wear_ws := submit(ag_c, "wear", {"slot": c_ws_s, "item": k.get_resident_pockets(cid3).get_slot(c_ws_s)}, "p3b_c_wear_ws")
	check(bool(c_wear_ws.get("ok", false)) and k.get_resident_closet(cid3).is_wearing_wetsuit() and not k.closet.is_wearing_wetsuit(), "P3B Resident #3 puts on wetsuit in own closet; Clover stays in normal clothes", c_wear_ws)

	var c_enter := submit(ag_c, "enter_water", {"cx": sea_c.x, "cz": sea_c.y}, "p3b_c_enter_water")
	check(bool(c_enter.get("ok", false)) and k.is_resident_swimming(cid3) and not k.swim_state.is_in_water(), "P3B Resident #3 enters ocean water while Clover stays dry on land", c_enter)
	k.tick_non_hero_swim_states(0.6, k.tile_map)
	check(k.get_resident_swim_state(cid3).is_surface(), "P3B Resident #3 reaches water surface cleanly")

	var obs_c_sw: Dictionary = gw._handle_observe(cid3).get("isle", {}) as Dictionary
	var obs_a_sw: Dictionary = gw._handle_observe("clover").get("isle", {}) as Dictionary
	check(bool((obs_c_sw.get("swimming", {}) as Dictionary).get("in_water", false)) and not bool((obs_a_sw.get("swimming", {}) as Dictionary).get("in_water", true)), "P3B observe().swimming isolates C in_water=true vs Clover in_water=false")

	# Wardrobe blocked while THIS resident is swimming
	var wear_in_w := submit(ag_c, "wear", {"part": "hat", "garment_id": ""}, "p3b_c_wear_in_water")
	check(not bool(wear_in_w.get("ok", true)) and String(wear_in_w.get("reason", "")) == "in_water", "P3B wardrobe change blocked while C is in water", wear_in_w)

	# Swim to adjacent water cell via walk verb!
	var c_swim := submit(ag_c, "walk", {"cx": next_sea_c.x, "cz": next_sea_c.y}, "p3b_c_swim_move")
	check(bool(c_swim.get("ok", false)), "P3B swimming Resident #3 can swim to adjacent ocean cell", c_swim)
	_drain_all_movers(600)

	# 3. Real dive catch into C's own pockets over shared IsleDiving spawns
	var dt_s := k.clock.get_datetime()
	var gate_dk := maxi(k.clock.get_current_day_key(), k.clock.high_water_day_key)
	k.diving.refresh_nearby_spawns(next_sea_c, k.sea_field, k.db, k.session.world_seed, gate_dk, k.clock.hemisphere, int(dt_s.get("month", 6)), int(dt_s.get("hour", 10)))
	check(not k.diving.active_spawns.is_empty(), "P3B shared IsleDiving.active_spawns populated")
	var sp1_id := String(k.diving.active_spawns.keys()[0])
	var sp1_wp: Vector3 = (k.diving.active_spawns[sp1_id] as Dictionary)["world_pos"] as Vector3
	k.get_resident_actor(cid3).current_anchor_pos = sp1_wp
	k.get_resident_actor(cid3).position = Vector3(sp1_wp.x, sp1_wp.y - 0.58, sp1_wp.z)
	var c_sea_0 := _count_sea_in_pockets(k.get_resident_pockets(cid3))
	var cl_sea_0 := _count_sea_in_pockets(k.pockets)
	var c_dive := submit(ag_c, "dive", {}, "p3b_c_dive1")
	check(bool(c_dive.get("ok", false)) and k.get_resident_swim_state(cid3).is_diving(), "P3B Resident #3 initiates dive cleanly", c_dive)
	k.tick_non_hero_swim_states(1.25, k.tile_map)
	check(_count_sea_in_pockets(k.get_resident_pockets(cid3)) == c_sea_0 + 1 and _count_sea_in_pockets(k.pockets) == cl_sea_0 and not k.diving.active_spawns.has(sp1_id) and k.diving.caught.has(sp1_id), "P3B Resident #3 dive catch lands strictly in C pockets, erases spawn, Clover untouched")

	# 4. Single-settlement dive race between Partner B and Resident #3 on the EXACT SAME spawn_id!
	var b_ws_s := _find_slot_with_item(k.get_resident_pockets("starter_uchi"), "wetsuit_stripe")
	check(bool(submit(ag_b, "wear", {"slot": b_ws_s, "item": k.get_resident_pockets("starter_uchi").get_slot(b_ws_s)}, "p3b_b_wear_ws").get("ok", false)), "P3B Partner equips wetsuit")
	_set_actor_cell("starter_uchi", entry_c)
	check(bool(submit(ag_b, "enter_water", {"cx": sea_c.x, "cz": sea_c.y}, "p3b_b_enter_water").get("ok", false)), "P3B Partner enters ocean water")
	k.tick_non_hero_swim_states(0.6, k.tile_map)
	if k.diving.active_spawns.is_empty():
		k.diving.refresh_nearby_spawns(sea_c, k.sea_field, k.db, k.session.world_seed, gate_dk, k.clock.hemisphere, int(dt_s.get("month", 6)), int(dt_s.get("hour", 10)))
	var race_sp_id := String(k.diving.active_spawns.keys()[0])
	var race_sp_wp: Vector3 = (k.diving.active_spawns[race_sp_id] as Dictionary)["world_pos"] as Vector3
	for r_id_d in [cid3, "starter_uchi"]:
		var a_d := k.get_resident_actor(r_id_d)
		a_d.current_anchor_pos = race_sp_wp
		a_d.position = Vector3(race_sp_wp.x, race_sp_wp.y - 0.58, race_sp_wp.z)
	var b_sea_pre := _count_sea_in_pockets(k.get_resident_pockets("starter_uchi"))
	var c_sea_pre := _count_sea_in_pockets(k.get_resident_pockets(cid3))
	check(bool(k.start_dive_for(cid3).get("ok", false)) and bool(k.start_dive_for("starter_uchi").get("ok", false)), "P3B both C and B dive directly over exact same spawn_id")
	var r_dive_c := k.resolve_dive_catch_for(cid3)
	var r_dive_b := k.resolve_dive_catch_for("starter_uchi")
	check(bool(r_dive_c.get("ok", false)) and not bool(r_dive_b.get("ok", true)), "P3B single-settlement dive race: first diver catches, second diver gets zero duplicate", [r_dive_c.get("ok"), r_dive_b])
	check(_count_sea_in_pockets(k.get_resident_pockets(cid3)) == c_sea_pre + 1 and _count_sea_in_pockets(k.get_resident_pockets("starter_uchi")) == b_sea_pre, "P3B dive race awards sea creature strictly ONCE to winner")
	# Finish dive timers cleanly
	k.tick_non_hero_swim_states(1.25, k.tile_map)

	# 5. Exit ocean water onto beach cleanly
	var sea_wp_exit := k.tile_map.cell_center_world(sea_c.x, sea_c.y)
	sea_wp_exit.y = IsleTileMap.WATER_SURFACE_Y
	for r_ex in [cid3, "starter_uchi"]:
		k.get_resident_actor(r_ex).current_anchor_pos = sea_wp_exit
		k.get_resident_actor(r_ex).position = Vector3(sea_wp_exit.x, sea_wp_exit.y - 0.58, sea_wp_exit.z)
	var c_exit := submit(ag_c, "exit_water", {"cx": entry_c.x, "cz": entry_c.y}, "p3b_c_exit")
	var b_exit := submit(ag_b, "exit_water", {"cx": entry_c.x, "cz": entry_c.y}, "p3b_b_exit")
	check(bool(c_exit.get("ok", false)) and bool(b_exit.get("ok", false)), "P3B both C and B begin exit_water onto beach", [c_exit, b_exit])
	k.tick_non_hero_swim_states(0.5, k.tile_map)
	check(not k.is_resident_swimming(cid3) and not k.is_resident_swimming("starter_uchi"), "P3B both C and B return to dry land cleanly")

	# --- 6. Controller-Swap Parity (Player vs Agent between Resident B and Resident C) ---
	var wb_c := k.tile_map.get_plaza_origin() + Vector2i(5, 2)
	_set_actor_cell("starter_uchi", wb_c)
	_set_actor_cell(cid3, wb_c)
	var cl_snap_parity := JSON.stringify(k.pockets.to_dict())
	var run_parity_round := func(player_cid: String, agent_cid: String, ag_sock: Dictionary, tag: String) -> Dictionary:
		k.session.commit_op("system", "p3b_parity_seed_%s" % tag, func() -> Dictionary:
			for xid in [player_cid, agent_cid]:
				var pkx := k.get_resident_pockets(xid)
				# Ensure clean slots for apple + 5 branches
				pkx.add_item("fruit_apple", 1)
				pkx.add_item("tree_branch", 5)
				k.get_resident_body(xid).fullness = 45.0
				k.get_resident_body(xid).energy = 55.0
			return {"ok": true}
		)
		var p_ap_0 := k.get_resident_pockets(player_cid).count_item("fruit_apple")
		var a_ap_0 := k.get_resident_pockets(agent_cid).count_item("fruit_apple")
		var p_rd_0 := k.get_resident_pockets(player_cid).count_item("tool_flimsy_rod")
		var a_rd_0 := k.get_resident_pockets(agent_cid).count_item("tool_flimsy_rod")
		var p_fl_0 := k.get_resident_body(player_cid).fullness
		var a_fl_0 := k.get_resident_body(agent_cid).fullness

		# Player controls player_cid: eat via Pocket Modal + craft via DIY Modal
		k.take_player_control(player_cid)
		var p_as := _find_slot_with_item(k.get_resident_pockets(player_cid), "fruit_apple")
		k._on_partner_pocket_action(player_cid, k.get_resident_pockets(player_cid), k.get_resident_wallet(player_cid), "eat", p_as, {"expected": k.get_resident_pockets(player_cid).get_slot(p_as)})
		k.ui_root.open_diy(true)
		k._on_diy_craft("diy_flimsy_rod", 1)
		k.ui_root.diy_modal.close_modal()
		k.release_player_control()

		# Agent controls agent_cid: eat via eat_meal + craft via craft_diy
		gw._execute_method(ag_sock, "self.observe", {})
		var a_as := _find_slot_with_item(k.get_resident_pockets(agent_cid), "fruit_apple")
		var a_eat := submit(ag_sock, "eat_meal", {"slot": a_as, "item": k.get_resident_pockets(agent_cid).get_slot(a_as)}, "p3b_par_eat_%s" % tag)
		var a_diy := submit(ag_sock, "craft_diy", {"recipe_id": "diy_flimsy_rod", "qty": 1}, "p3b_par_diy_%s" % tag)
		check(bool(a_eat.get("ok", false)) and bool(a_diy.get("ok", false)), "P3B parity round %s agent eat+craft ok" % tag, [a_eat, a_diy])
		return {
			"p_ap_delta": k.get_resident_pockets(player_cid).count_item("fruit_apple") - p_ap_0,
			"a_ap_delta": k.get_resident_pockets(agent_cid).count_item("fruit_apple") - a_ap_0,
			"p_rd_delta": k.get_resident_pockets(player_cid).count_item("tool_flimsy_rod") - p_rd_0,
			"a_rd_delta": k.get_resident_pockets(agent_cid).count_item("tool_flimsy_rod") - a_rd_0,
			"p_fl_up": k.get_resident_body(player_cid).fullness > p_fl_0,
			"a_fl_up": k.get_resident_body(agent_cid).fullness > a_fl_0,
		}
	var r1: Dictionary = run_parity_round.call("starter_uchi", cid3, ag_c, "r1")
	var r2: Dictionary = run_parity_round.call(cid3, "starter_uchi", ag_b, "r2")
	check(r1 == r2 and int(r1["p_ap_delta"]) == -1 and int(r1["a_ap_delta"]) == -1 and int(r1["p_rd_delta"]) == 1 and int(r1["a_rd_delta"]) == 1 and bool(r1["p_fl_up"]) and bool(r1["a_fl_up"]), "P3B controller-swap parity: Player/Agent outcomes identical across B<->C swap", [r1, r2])
	check(JSON.stringify(k.pockets.to_dict()) == cl_snap_parity, "P3B controller-swap parity leaves Clover 100% untouched")

	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())


# =============================================================================
# 9. Round 1 Adversarial Regressions (ALL 19 Findings: P1-01..P3-04)
# =============================================================================
func _check_9_round1_adversarial_regressions(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var slot_name := String(ctx["slot"])
	var slot_dir := String(ctx["dir"])
	var gw := k.resident_gateway
	var ag_b := login("starter_uchi", 901)
	var ag_c := login(cid3, 902)
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	# --- P1-03: IsleVillagerModal gift button & _on_villager_gift for created resident ---
	var vm = k.ui_root.villager_modal
	vm.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	vm.open_modal(cid3)
	vm.size = Vector2(1320, 828)
	vm._layout_dirty = true
	vm._compute_layout()
	vm.queue_redraw()
	await process_frame
	var gift_emitted := [""]
	var recruit_emitted := [""]
	var cb_g := func(v: String) -> void: gift_emitted[0] = v
	var cb_r := func(v: String) -> void: recruit_emitted[0] = v
	vm.gift_villager_requested.connect(cb_g)
	vm.recruit_camper_requested.connect(cb_r)
	vm._gui_input(_click(vm._cta_rect.get_center()))
	vm.gift_villager_requested.disconnect(cb_g)
	vm.recruit_camper_requested.disconnect(cb_r)
	check(gift_emitted[0] == cid3 and recruit_emitted[0].is_empty(), "P1-03 VillagerModal gift click on res_* emits gift_villager_requested (never recruit)", [gift_emitted[0], recruit_emitted[0]])
	vm.close_modal(true)

	k.take_player_control("clover")
	k.session.commit_op("system", "p1_03_seed_gift", func() -> Dictionary:
		k.pockets.add_item("fruit_cherry", 2)
		k.pockets.add_item("fruit_pear", 1, -1, "", {"locked": true})
		return {"ok": true}
	)
	var ch_slot := _find_slot_with_item(k.pockets, "fruit_cherry")
	var lk_slot := _find_slot_with_item(k.pockets, "fruit_pear")
	var c_ch_before := k.get_resident_pockets(cid3).count_item("fruit_cherry")
	var cl_ch_before := k.pockets.count_item("fruit_cherry")
	k._on_villager_gift(cid3, lk_slot, false)
	check(k.get_resident_pockets(cid3).count_item("fruit_pear") == 0, "P1-03 _on_villager_gift refuses locked item")
	k._on_villager_gift(cid3, ch_slot, false)
	check(k.get_resident_pockets(cid3).count_item("fruit_cherry") == c_ch_before + 1 and k.pockets.count_item("fruit_cherry") == cl_ch_before - 1, "P1-03 _on_villager_gift transfers cherry atomically to res_* pockets")
	var c_ch_slot := _find_slot_with_item(k.get_resident_pockets(cid3), "fruit_cherry")
	var c_ch_meta: Dictionary = k.get_resident_pockets(cid3).get_slot(c_ch_slot).get("meta", {}) as Dictionary
	check(String(c_ch_meta.get("gift_from", "")) == "clover" and bool(c_ch_meta.get("protected", false)), "P1-03 gifted item carries gift_from=clover & protected=true", c_ch_meta)
	var last_j: Dictionary = k.villagers.life.entries.back() if not k.villagers.life.entries.is_empty() else {}
	check(String(last_j.get("summary", "")).contains(k.get_resident_display_name(cid3)), "P1-03 gift journal uses real display_name of created resident", last_j)
	k.release_player_control()

	# --- P1-10: C <-> B talk NEVER credits Clover's Nook Miles or daily talk counters ---
	var pair_spots := _find_free_ground_cells_near(k.get_player_cell(), 4, 2, 10)
	var c_adj := _find_free_ground_cells_near(pair_spots[0], 1, 1, 2)
	_set_actor_cell("starter_uchi", pair_spots[0])
	_set_actor_cell(cid3, c_adj[0] if not c_adj.is_empty() else pair_spots[0])
	gw._execute_method(ag_c, "self.observe", {})
	var pc_before := int(k.nook_miles.stats.get("partner_chats", 0))
	var vt_before := int(k.nook_miles.stats.get("villagers_talked", 0))
	var cb_talk := submit(ag_c, "talk", {"target": "starter_uchi", "text": "今天海风真舒服呀"}, "p1_10_cb_talk")
	check(bool(cb_talk.get("ok", false)), "P1-10 C<->B talk succeeds", cb_talk)
	check(int(k.nook_miles.stats.get("partner_chats", 0)) == pc_before and int(k.nook_miles.stats.get("villagers_talked", 0)) == vt_before, "P1-10 C<->B talk does NOT credit Clover Nook Miles", [k.nook_miles.stats.get("partner_chats", 0), k.nook_miles.stats.get("villagers_talked", 0)])

	# --- P2-01: observe(C) strips Clover/Partner private fields; manager renovation strips loan/materials ---
	var prev_loan := k.home.loan_balance
	var prev_wh := int(k.home.renovation.owned_building_materials.get("wood_hard", 0))
	var had_wh := k.home.renovation.owned_building_materials.has("wood_hard")
	var had_inb := k.villagers.cabin.inbound.has("furn_wooden_chair")
	var prev_inb := int(k.villagers.cabin.inbound.get("furn_wooden_chair", 0))
	k.home.loan_balance = 42321
	k.home.renovation.owned_building_materials["wood_hard"] = 197
	k.villagers.cabin.inbound["furn_wooden_chair"] = 2
	var obs_c: Dictionary = gw._handle_observe(cid3).get("isle", {}) as Dictionary
	var obs_c_scene: Dictionary = obs_c.get("scene", {}) as Dictionary
	check(not obs_c.has("renovation"), "P2-01 observe(C) omits isle.renovation completely", obs_c.keys())
	check(not obs_c.has("inbound"), "P2-01 observe(C) omits isle.inbound completely")
	check(not obs_c_scene.has("room_drafts"), "P2-01 observe(C) omits scene.room_drafts completely")
	check(not obs_c_scene.has("cabin"), "P2-01 observe(C) omits scene.cabin completely")
	var obs_b: Dictionary = gw._handle_observe("starter_uchi").get("isle", {}) as Dictionary
	var obs_b_ren: Dictionary = obs_b.get("renovation", {}) as Dictionary
	check(obs_b.has("inbound") and not obs_b_ren.has("loan_balance") and not obs_b_ren.has("owned_building_materials") and not obs_b_ren.has("storage_used"), "P2-01 manager keeps inbound while stripping Clover loan_balance/owned_building_materials/storage_used", obs_b_ren.keys())
	var obs_a: Dictionary = gw._handle_observe("clover").get("isle", {}) as Dictionary
	var obs_a_ren: Dictionary = obs_a.get("renovation", {}) as Dictionary
	check(int(obs_a_ren.get("loan_balance", 0)) == 42321 and int((obs_a_ren.get("owned_building_materials", {}) as Dictionary).get("wood_hard", 0)) == 197, "P2-01 Clover still sees own private renovation fields")
	k.home.loan_balance = prev_loan
	if had_wh:
		k.home.renovation.owned_building_materials["wood_hard"] = prev_wh
	else:
		k.home.renovation.owned_building_materials.erase("wood_hard")
	if had_inb:
		k.villagers.cabin.inbound["furn_wooden_chair"] = prev_inb
	else:
		k.villagers.cabin.inbound.erase("furn_wooden_chair")

	# --- P2-04 (Gateway role guards): decorate(yard:hero), curate_space(propose_yard_layout), social_cue(respond) ---
	var dec_c := submit(ag_c, "decorate", {"room": "yard:hero", "kind": "place"}, "p2_04_dec_c")
	check(not bool(dec_c.get("ok", true)) and String(dec_c.get("reason", "")) == "wrong_role", "P2-04 decorate(room=yard:hero) by res_* returns wrong_role (not invalid_params)", dec_c)
	var py_c := submit(ag_c, "curate_space", {"op": "propose_yard_layout", "payload": {"ops": []}}, "p2_04_py_c")
	check(not bool(py_c.get("ok", true)) and String(py_c.get("reason", "")) == "wrong_role", "P2-04 curate_space(propose_yard_layout) by res_* returns wrong_role", py_c)
	var sc_c := submit(ag_c, "social_cue", {"op": "respond", "accept": true}, "p2_04_sc_c")
	check(not bool(sc_c.get("ok", true)) and String(sc_c.get("reason", "")) == "wrong_role", "P2-04 social_cue(respond) by res_* returns wrong_role", sc_c)

	# --- P2-03: Money Rock explicit hit_rock + right-click rock requires shovel (not axe) ---
	var mrock_pid := String(k.rocks_dig.money_rock_id)
	if not mrock_pid.is_empty() and k.tile_map.placements.has(mrock_pid):
		var mrp: Dictionary = k.tile_map.placements[mrock_pid] as Dictionary
		var mr_cell := Vector2i(int(mrp["cx"]), int(mrp["cz"]))
		var mr_stand := _find_free_ground_cells_near(mr_cell, 1, 1, 2)
		if not mr_stand.is_empty():
			_set_actor_cell(cid3, mr_stand[0])
			var pk_c := k.get_resident_pockets(cid3)
			# Clear shovels, leave only axe -> _resolve_partner_world_actions MUST NOT offer hit_rock!
			k.session.commit_op("system", "p2_03_axe_only", func() -> Dictionary:
				for si in range(pk_c.capacity):
					var sd := pk_c.get_slot(si)
					if not sd.is_empty() and String(k.db.get_item(String(sd.get("id", ""))).get("tool_kind", "")) in ["shovel", "axe"]:
						pk_c.remove_slot(si, int(sd.get("qty", 1)))
				pk_c.add_item("tool_stone_axe", 1)
				k.get_resident_stamina(cid3).current = 0
				return {"ok": true}
			)
			var mr_hit_ctx := {"ok": true, "indoor": false, "cell": mr_cell, "pos": k.tile_map.cell_center_world(mr_cell.x, mr_cell.y)}
			var acts_axe: Array = k._resolve_partner_world_actions(mr_hit_ctx, cid3)
			var has_hit_with_axe: bool = acts_axe.any(func(a: Dictionary) -> bool: return String(a.get("kind", "")) == "hit_rock")
			check(not has_hit_with_axe, "P2-03 right-click rock does NOT offer hit_rock with only an axe", acts_axe)
			# Grant shovel -> offers hit_rock AND hitting money rock credits bells strictly to cid3!
			k.session.commit_op("system", "p2_03_add_shovel", func() -> Dictionary:
				pk_c.add_item("tool_flimsy_shovel", 1)
				return {"ok": true}
			)
			var acts_sh: Array = k._resolve_partner_world_actions(mr_hit_ctx, cid3)
			var has_hit_with_sh: bool = acts_sh.any(func(a: Dictionary) -> bool: return String(a.get("kind", "")) == "hit_rock")
			check(has_hit_with_sh, "P2-03 right-click rock offers hit_rock when holding unlocked shovel", acts_sh)
			var cl_b0 := k.wallet.pocket_bells
			var c_b0 := k.get_resident_wallet(cid3).pocket_bells
			var mr_hit := submit(ag_c, "hit_rock", {"pid": mrock_pid}, "p2_03_mrock_hit")
			check(bool(mr_hit.get("ok", false)) and bool(mr_hit.get("is_money_rock", false)) and int(mr_hit.get("bells", 0)) > 0, "P2-03 non-hero hit_rock succeeds on Money Rock", mr_hit)
			check(k.get_resident_wallet(cid3).pocket_bells == c_b0 + int(mr_hit.get("bells", 0)) and k.wallet.pocket_bells == cl_b0, "P2-03 Money Rock credits bells strictly to executor wallet (zero Clover credit)")
			check(k.hero_life.targets(k).all(func(t: Dictionary) -> bool: return String(t.get("pid", "")) != mrock_pid), "P2-03 hero_life.targets still excludes money_rock_id")

	# --- P2-02, P1-05, P1-06, P1-07, P1-09, P3-04: Locked rod, rollback, real bobber_pos, distant shadows, autonomy & lease/cancel/walk ---
	var shore_pairs := _find_shore_water_pairs(1)
	var shore_spot: Dictionary = shore_pairs[0] if not shore_pairs.is_empty() else {"stand": k.get_player_cell(), "water": k.get_player_cell()}
	var shore_c: Vector2i = shore_spot["stand"] as Vector2i
	var water_c: Vector2i = shore_spot["water"] as Vector2i
	# Find a second shore spot far (>= 45 cells) from Clover for P1-07!
	var far_shore := shore_c
	var far_water := water_c
	var cl_c := k.get_player_cell()
	var best_d := 0.0
	for cz in range(4, IsleTileMap.HEIGHT - 4):
		for cx in range(4, IsleTileMap.WIDTH - 4):
			if not k.tile_map.get_walkable_land(cx, cz):
				continue
			var d_cl := Vector2(float(cx - cl_c.x), float(cz - cl_c.y)).length()
			if d_cl <= best_d:
				continue
			for off_w in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
				var wc: Vector2i = Vector2i(cx, cz) + off_w
				if k.tile_map.in_bounds(wc.x, wc.y) and not k.fishing.detect_water_habitat(k.tile_map, wc).is_empty():
					best_d = d_cl
					far_shore = Vector2i(cx, cz)
					far_water = wc
					break
	_set_actor_cell(cid3, far_shore)
	var pk_c2 := k.get_resident_pockets(cid3)
	k.session.commit_op("system", "p2_02_locked_rod_only", func() -> Dictionary:
		for si in range(pk_c2.capacity):
			var sd := pk_c2.get_slot(si)
			if not sd.is_empty() and String(k.db.get_item(String(sd.get("id", ""))).get("tool_kind", "")) == "rod":
				pk_c2.remove_slot(si, int(sd.get("qty", 1)))
		pk_c2.add_item("tool_flimsy_rod", 1, -1, "", {"locked": true})
		return {"ok": true}
	)
	var locked_cast := submit(ag_c, "cast_line", {"cx": far_water.x, "cz": far_water.y}, "p2_02_locked_cast")
	check(not bool(locked_cast.get("ok", true)) and String(locked_cast.get("reason", "")) == "need_rod", "P2-02 execute_resident_cast_line rejects locked rod", locked_cast)

	# Grant unlocked rod -> test P1-05 disk-failure rollback!
	k.session.commit_op("system", "p1_05_unlock_rod", func() -> Dictionary:
		pk_c2.add_item("tool_flimsy_rod", 1)
		return {"ok": true}
	)
	k.save_store._test_fail_before_rename = true
	var rb_cast := submit(ag_c, "cast_line", {"cx": far_water.x, "cz": far_water.y}, "p1_05_rb_cast")
	k.save_store._test_fail_before_rename = false
	check(not bool(rb_cast.get("ok", true)) and not k.fishing.is_resident_casting(cid3) and not k._resident_angling.has(cid3), "P1-05 disk-failure rollback cancels IsleFishing cast & leaves zero zombie state", [rb_cast, k.fishing.is_resident_casting(cid3)])

	# Real cast -> verify P1-06 JSON-safe real bobber_pos!
	var real_cast := submit(ag_c, "cast_line", {"cx": far_water.x, "cz": far_water.y}, "p1_06_real_cast")
	var bp_ret: Variant = real_cast.get("bobber_pos", null)
	var bp_live: Vector3 = k.fishing.get_cast_state(cid3).get("cast_bobber_pos", Vector3.ZERO) as Vector3
	check(bool(real_cast.get("ok", false)) and (bp_ret is Array) and (bp_ret as Array).size() == 3 and bp_live.length() > 0.1 and Vector3(float(bp_ret[0]), float(bp_ret[1]), float(bp_ret[2])).distance_to(bp_live) < 0.05, "P1-06 cast_line returns real non-zero JSON-safe [x,y,z] bobber_pos", [bp_ret, bp_live])

	# P1-07: Distant casting resident gets real fish shadows spawned near bobber!
	k.fishing.active_shadows.clear()
	k._trigger_critter_refresh(true)
	var near_far_cnt := k.fishing.count_shadows_near(far_water, 12.0)
	check(near_far_cnt >= 1, "P1-07 distant casting resident (dist=%.1f) gets fish shadow near bobber" % best_d, [near_far_cnt, k.fishing.active_shadows.size()])

	# P3-04 + P1-09: Lease release keeps cast alive & autonomy.tick does NOT walk casting resident away!
	var pos_cast_0 := k.get_resident_actor(cid3).current_anchor_pos
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())
	check(k.fishing.is_resident_casting(cid3) and k._resident_angling.has(cid3), "P3-04 lease release preserves in-flight cast for clean auto-reel/timeout")
	for _t in range(20):
		k.autonomy.tick(0.25, k.villagers, k.world_props, k.tile_map, 10, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, k.world_props.catalog, true)
	check(k.get_resident_actor(cid3).current_anchor_pos.distance_to(pos_cast_0) < 0.05 and k.fishing.is_resident_casting(cid3), "P1-09/P3-04 autonomy.tick does NOT drag casting resident away")
	# Re-login and verify explicit action.cancel cancels cast cleanly!
	ag_c = login(cid3, 903)
	gw._execute_method(ag_c, "self.observe", {})
	var canc_r: Dictionary = gw._execute_method(ag_c, "action.cancel", {"lease_id": ag_c.lease_id, "reason": "stop_fishing"})
	check(bool(canc_r.get("ok", false)) and bool(canc_r.get("cancelled", false)) and not k.fishing.is_resident_casting(cid3) and not k._resident_angling.has(cid3), "P3-04 explicit action.cancel cancels active non-hero cast cleanly", canc_r)
	# Re-cast and verify explicit walk cancels cast cleanly!
	var cast2 := submit(ag_c, "cast_line", {"cx": far_water.x, "cz": far_water.y}, "p3_04_cast2")
	check(bool(cast2.get("ok", false)) and k.fishing.is_resident_casting(cid3), "P3-04 second cast active before walk")
	var walk_near := _find_free_ground_cells_near(far_shore, 1, 1, 3)
	if not walk_near.is_empty():
		var w_canc := submit(ag_c, "walk", {"cx": walk_near[0].x, "cz": walk_near[0].y}, "p3_04_walk_cancel")
		check(bool(w_canc.get("ok", false)) and not k.fishing.is_resident_casting(cid3) and not k._resident_angling.has(cid3), "P3-04 explicit walk cancels active non-hero cast cleanly", w_canc)
		_drain_all_movers()

	# --- P1-09 + P1-04 (Sleeping): autonomy.tick does NOT drag sleeping resident; sleeping rejects talk/pickup/eat/gift/manage_pocket ---
	var sleep_r := submit(ag_c, "set_rest", {"mode": "sleep"}, "p1_09_sleep")
	check(bool(sleep_r.get("ok", false)) and k.get_resident_body(cid3).mode == "sleep", "P1-09 C enters sleep cleanly", sleep_r)
	var sleep_talk := submit(ag_c, "talk", {"target": "starter_uchi", "text": "梦话"}, "p1_04_sleep_talk")
	var sleep_mp := submit(ag_c, "manage_pocket", {"op": "sort"}, "p1_04_sleep_mp")
	check(not bool(sleep_talk.get("ok", true)) and String(sleep_talk.get("reason", "")) == "sleeping", "P1-04 sleeping non-hero rejected on talk", sleep_talk)
	check(not bool(sleep_mp.get("ok", true)) and String(sleep_mp.get("reason", "")) == "sleeping", "P1-04 sleeping non-hero rejected on manage_pocket", sleep_mp)
	# Release lease and tick autonomy -> MUST stay asleep and stationary!
	var pos_sleep_0 := k.get_resident_actor(cid3).current_anchor_pos
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())
	for _ts in range(25):
		k.autonomy.tick(0.25, k.villagers, k.world_props, k.tile_map, 10, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, k.world_props.catalog, true)
	check(k.get_resident_body(cid3).mode == "sleep" and not k.player_controller.is_resident_moving(cid3) and k.get_resident_actor(cid3).current_anchor_pos.distance_to(pos_sleep_0) < 0.05, "P1-09 autonomy.tick never walks sleeping non-hero resident")
	ag_c = login(cid3, 904)
	gw._execute_method(ag_c, "self.observe", {})
	var wake_r := submit(ag_c, "set_rest", {"mode": "awake"}, "p1_09_wake")
	check(bool(wake_r.get("ok", false)) and k.get_resident_body(cid3).mode == "awake", "P1-09 C wakes cleanly", wake_r)

	# --- P1-04 (Underwater rejection matrix) + P1-01 (Day rollover / Mystery Tour / Harbor swim landing + _extra_bobbers & _resident_angling cleanup) ---
	var beach := _find_ocean_entry_pair()
	var entry_c: Vector2i = beach["entry"] as Vector2i
	var sea_c: Vector2i = beach["sea"] as Vector2i
	_set_actor_cell(cid3, entry_c)
	_set_actor_cell("starter_uchi", entry_c)
	k.session.commit_op("system", "p1_04_swim_seed", func() -> Dictionary:
		var cl_c_sw := k.get_resident_closet(cid3)
		cl_c_sw.grant_garment("wetsuit_stripe", 0)
		cl_c_sw.equip_garment("outfit", "wetsuit_stripe", 0)
		var cl_b_sw := k.get_resident_closet("starter_uchi")
		cl_b_sw.grant_garment("wetsuit_stripe", 0)
		cl_b_sw.equip_garment("outfit", "wetsuit_stripe", 0)
		k.get_resident_pockets(cid3).add_item("fruit_apple", 2)
		k.get_resident_body(cid3).fullness = 40.0
		return {"ok": true}
	)
	var shore_item_cells := _find_free_ground_cells_near(entry_c, 1, 0, 2)
	var g_uw_cell: Vector2i = shore_item_cells[0] if not shore_item_cells.is_empty() else entry_c
	_spawn_ground(g_uw_cell, "shell_coral", 1)
	var ew_c := submit(ag_c, "enter_water", {"cx": sea_c.x, "cz": sea_c.y}, "p1_04_enter_water")
	k.tick_non_hero_swim_states(0.5, k.tile_map)
	check(bool(ew_c.get("ok", false)) and k.is_resident_swimming(cid3), "P1-04 C enters ocean surface for underwater matrix", ew_c)
	var ap_slot_uw := _find_slot_with_item(k.get_resident_pockets(cid3), "fruit_apple")
	var ap_cnt_uw0 := k.get_resident_pockets(cid3).count_item("fruit_apple")
	var uw_pick := submit(ag_c, "pickup", {"cx": g_uw_cell.x, "cz": g_uw_cell.y}, "p1_04_uw_pick")
	var uw_eat := submit(ag_c, "eat_meal", {"slot": ap_slot_uw, "item": k.get_resident_pockets(cid3).get_slot(ap_slot_uw)}, "p1_04_uw_eat")
	var uw_gift := submit(ag_c, "gift", {"target": "clover", "item_id": "fruit_apple"}, "p1_04_uw_gift")
	var uw_talk := submit(ag_c, "talk", {"target": "starter_uchi", "text": "水下说话"}, "p1_04_uw_talk")
	var uw_mp := submit(ag_c, "manage_pocket", {"op": "sort"}, "p1_04_uw_mp")
	var uw_kpick := k.execute_resident_pickup(cid3, g_uw_cell)
	check(not bool(uw_pick.get("ok", true)) and String(uw_pick.get("reason", "")) == "in_water", "P1-04 underwater pickup rejected", uw_pick)
	check(not bool(uw_eat.get("ok", true)) and String(uw_eat.get("reason", "")) == "in_water", "P1-04 underwater eat_meal rejected", uw_eat)
	check(not bool(uw_gift.get("ok", true)) and String(uw_gift.get("reason", "")) == "in_water", "P1-04 underwater gift rejected", uw_gift)
	check(not bool(uw_talk.get("ok", true)) and String(uw_talk.get("reason", "")) == "in_water", "P1-04 underwater talk rejected", uw_talk)
	check(not bool(uw_mp.get("ok", true)) and String(uw_mp.get("reason", "")) == "in_water", "P1-04 underwater manage_pocket rejected", uw_mp)
	check(not bool(uw_kpick.get("ok", true)) and String(uw_kpick.get("reason", "")) == "in_water", "P1-04 kernel execute_resident_pickup rejects underwater", uw_kpick)
	k._on_partner_pocket_action(cid3, k.get_resident_pockets(cid3), k.get_resident_wallet(cid3), "eat", ap_slot_uw, {"expected": k.get_resident_pockets(cid3).get_slot(ap_slot_uw)})
	check(k.get_resident_pockets(cid3).count_item("fruit_apple") == ap_cnt_uw0, "P1-04 player pocket UI _on_partner_pocket_action(eat) rejects underwater")

	# P1-01 (Day rollover): swimming non-hero lands cleanly!
	k.clock.advance_simulated_seconds(86400)
	var ro_sw := k.check_and_apply_day_rollover()
	check(bool(ro_sw.get("ok", false)) and not k.is_resident_swimming(cid3), "P1-01 day rollover force-lands swimming non-hero resident", [ro_sw, k.is_resident_swimming(cid3)])

	# P1-01 (Mystery Tour + _resident_angling + _extra_bobbers cleanup):
	_set_actor_cell(cid3, entry_c)
	k.enter_water_for(cid3, sea_c)
	k.tick_non_hero_swim_states(0.5, k.tile_map)
	check(k.is_resident_swimming(cid3), "P1-01 C swimming before Mystery Tour departure")
	# Also cast with B so _extra_bobbers & _resident_angling are populated before scene swap!
	_set_actor_cell("starter_uchi", shore_c)
	k.session.commit_op("system", "p1_01_b_rod_and_tickets", func() -> Dictionary:
		k.get_resident_pockets("starter_uchi").add_item("tool_flimsy_rod", 1)
		k.pockets.add_item("nook_miles_ticket", 1)
		k.pockets.add_item("harbor_pass", 1)
		return {"ok": true}
	)
	k.execute_resident_cast_line("starter_uchi", water_c, true)
	k.world_props.sync_living_critters_and_sky(k.fishing, k.bugs, null, k.player_actor)
	check(k._resident_angling.has("starter_uchi") and k.world_props._extra_bobbers.has("starter_uchi"), "P1-01 _resident_angling and _extra_bobbers populated before tour")
	var dep_t := k.depart_mystery_tour()
	check(bool(dep_t.get("ok", false)), "P1-01 depart_mystery_tour succeeds", dep_t)
	check(not k.is_resident_swimming(cid3), "P1-01 Mystery Tour departure force-lands swimming C")
	check(k._resident_angling.is_empty() and k.world_props._extra_bobbers.is_empty(), "P1-01 _clear_outdoor_critter_runtime clears _resident_angling & clear_dynamic_props clears _extra_bobbers")
	var ret_t := k.return_from_mystery_tour()
	check(bool(ret_t.get("ok", false)) and not k.is_resident_swimming(cid3) and not k.is_resident_swimming("starter_uchi"), "P1-01 return_from_mystery_tour leaves zero residents soft-locked in water", ret_t)

	# P1-01 (Harbor round-trip):
	_set_actor_cell(cid3, entry_c)
	k.enter_water_for(cid3, sea_c)
	k.tick_non_hero_swim_states(0.5, k.tile_map)
	check(k.is_resident_swimming(cid3), "P1-01 C swimming before Harbor departure")
	var dep_h := k.depart_to_harbor(true)
	check(bool(dep_h.get("ok", false)) and not k.is_resident_swimming(cid3), "P1-01 depart_to_harbor force-lands swimming C", dep_h)
	var ret_h := k.return_from_harbor()
	check(bool(ret_h.get("ok", false)) and not k.is_resident_swimming(cid3), "P1-01 return_from_harbor leaves C cleanly on dry land", ret_h)

	# --- P3-01 / R2-P2-04: IsleDiyModal.close_modal() resets explicit binding fields cleanly to clover default ---
	var dm = k.ui_root.diy_modal
	dm.open_modal_for(cid3, k.get_resident_pockets(cid3), "小满三号", 77, k.home, true)
	check(dm._has_explicit_bound_home and dm.bound_cid == cid3 and dm.bound_home == k.home and dm.bound_control_seq == 77, "P3-01 DIY modal bound before close")
	dm.close_modal()
	check(not dm._has_explicit_bound_home and dm.bound_cid == "clover" and dm.resident_name.is_empty() and dm.bound_home == null and dm.bound_control_seq == -1, "P3-01/R2-P2-04 DIY modal close_modal resets binding cleanly to clover default")

	# --- P1-08 & P3-02: worn_design survives save/reload + unified signature format ---
	var px_arr := PackedInt32Array()
	px_arr.resize(256)
	for pi in range(256):
		px_arr[pi] = 2 if ((pi / 16 + pi % 16) % 2 == 0) else 5
	var did_p108 := ""
	var d_mk := k.session.commit_op("player", "p1_08_mk_design", func() -> Dictionary:
		var ds: Dictionary = k.designs.save_slot("p1_08_pat", "s16", "菱格潮Tee", px_arr)
		return ds
	)
	if bool(d_mk.get("ok", false)):
		did_p108 = String((d_mk.get("slot", {}) as Dictionary).get("id", ""))
	if did_p108.is_empty() and not k.designs.slots.is_empty():
		did_p108 = String((k.designs.slots[0] as Dictionary).get("id", ""))
	check(not did_p108.is_empty(), "P1-08 created custom design slot", did_p108)
	var wd_r := submit(ag_c, "wear_design", {"design_id": did_p108, "garment_id": "canvas_tee", "slot": "outfit"}, "p1_08_wear_design")
	check(bool(wd_r.get("ok", false)), "P1-08 C equips custom design", wd_r)
	var act_c_before := k.get_resident_actor(cid3)
	var sig_after_refresh := String(act_c_before.get_meta("resident_sig", ""))
	k._sync_main_island_npcs()
	var sig_after_sync := String(k.get_resident_actor(cid3).get_meta("resident_sig", ""))
	check(not sig_after_refresh.is_empty() and sig_after_refresh == sig_after_sync, "P3-02 refresh_resident_closet_appearance and sync_npcs share identical signature", [sig_after_refresh, sig_after_sync])
	var before_hash := act_c_before.tex_front.get_image().save_png_to_buffer().hex_encode().sha256_text()
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())
	await _close_k()
	var re_p108 := _open_p3(slot_name, slot_dir)
	check(bool(re_p108.get("ok", false)) and not k.session.read_only, "P1-08 slot reopens cleanly for worn_design verification", re_p108)
	var act_c_reload := k.get_resident_actor(cid3)
	var reload_hash := act_c_reload.tex_front.get_image().save_png_to_buffer().hex_encode().sha256_text()
	check(before_hash == reload_hash, "P1-08 non-hero worn_design texture hash survives save/reload identically", [before_hash.left(12), reload_hash.left(12)])

	# --- P2-05: IsleVillagerModal 8 residents with 10-char names at 1320x828 & 540x360 (>=12px, zero truncation/overlap) ---
	for ni in range(4, 9):
		var cr_n := k.create_resident("长名字测试居民第%d号" % ni, _sample_recipe(700 + ni), "classic", "home_clover")
		check(bool(cr_n.get("ok", false)), "P2-05 create long-name resident #%d" % ni, cr_n)
	# Also rename cid3 to a 10-char name in-memory for the UI check (non-persisted visual check)
	k.residents.get_resident(cid3).display_name = "长名字测试居民第3号"
	var vm8 = k.ui_root.villager_modal
	vm8.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	check(vm8.BODY_FS >= 12 and M.snap_font_size(8) >= 12, "P2-05 VillagerModal strictly enforces >= 12px pixel-font floor", [vm8.BODY_FS, M.snap_font_size(8)])
	vm8.open_modal(cid3)
	for vp8 in [Vector2(1320, 828), Vector2(540, 360), Vector2(440, 276)]:
		vm8.set_anchors_preset(Control.PRESET_TOP_LEFT)
		vm8.position = Vector2.ZERO
		vm8.size = vp8
		vm8._layout_dirty = true
		vm8._compute_layout()
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "p2_05_vm8_%dx%d" % [int(vp8.x), int(vp8.y)]
		M.truncation_audit_enabled = true
		vm8.queue_redraw()
		for _f8 in range(3):
			await process_frame
		M.truncation_audit_enabled = false
		var hits8: Array = M.truncation_audit_hits.duplicate(true)
		M.truncation_audit_hits.clear()
		var rects8: Array[Rect2] = [vm8._close_rect, vm8._follow_rect, vm8._control_rect, vm8._chat_rect, vm8._cfg_rect, vm8._cta_rect, vm8._page_prev_rect, vm8._page_next_rect]
		var ov8 := false
		var in8: bool = (vm8._tile_hits.size() == 4)
		for i8 in range(rects8.size()):
			var r8 := rects8[i8]
			if not r8.has_area():
				continue
			if not vm8._panel_rect.grow(1.0).encloses(r8):
				in8 = false
			for j8 in range(i8 + 1, rects8.size()):
				if rects8[j8].has_area() and r8.grow(-0.5).intersects(rects8[j8].grow(-0.5)):
					ov8 = true
		var portrait_size := Vector2.ZERO
		for th8 in vm8._tile_hits:
			var tr8: Rect2 = th8["rect"] as Rect2
			var art: Rect2 = th8["portrait"]
			if not (th8["texture"] is Texture2D) or not art.has_area() or not tr8.encloses(art) or (portrait_size != Vector2.ZERO and art.size != portrait_size):
				in8 = false
			portrait_size = art.size
			for other in vm8._tile_hits:
				if other.vid != th8.vid and tr8.intersects(other.rect):
					ov8 = true
			if not vm8._lcd_rect.grow(1.0).encloses(tr8):
				in8 = false
			if tr8.grow(-0.5).intersects(vm8._page_prev_rect.grow(-0.5)) or tr8.grow(-0.5).intersects(vm8._page_next_rect.grow(-0.5)):
				ov8 = true
		check(hits8.is_empty() and in8 and not ov8, "P2-05 VillagerModal 8 long-name residents crisp at %dx%d (zero truncation/overlap, >=12px)" % [int(vp8.x), int(vp8.y)], {"hits": hits8, "inside": in8, "overlap": ov8, "tiles": vm8._tile_hits.size()})
	vm8.close_modal(true)


# =============================================================================
# 10. Round 2 Adversarial Regressions (ALL 11 Findings: R2-P1-01..05, R2-P2-01..04, R2-P3-01..02)
# =============================================================================
func _check_10_round2_adversarial_regressions(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var gw := k.resident_gateway
	var beach := _find_ocean_entry_pair()
	var entry_c: Vector2i = beach["entry"] as Vector2i
	var sea_c: Vector2i = beach["sea"] as Vector2i
	var shore_pairs := _find_shore_water_pairs(1)
	var shore_c: Vector2i = (shore_pairs[0]["stand"] as Vector2i) if not shore_pairs.is_empty() else k.get_player_cell()
	var water_c: Vector2i = (shore_pairs[0]["water"] as Vector2i) if not shore_pairs.is_empty() else k.get_player_cell()

	# Seed wetsuits, rods, and upgrade home stage >= 1 for home visit testing
	k.session.commit_op("system", "r2_seed_all", func() -> Dictionary:
		k.home.stage = maxi(1, int(k.home.stage))
		for r_id in ["starter_uchi", cid3]:
			var cl_r := k.get_resident_closet(r_id)
			if not cl_r.bootstrapped:
				cl_r.bootstrap_from_recipe(k.get_resident_recipe(r_id), true)
			cl_r.grant_garment("wetsuit_stripe", 0)
			cl_r.equip_garment("outfit", "wetsuit_stripe", 0)
			var pk_r := k.get_resident_pockets(r_id)
			pk_r.add_item("tool_flimsy_rod", 1)
			pk_r.add_item("tool_stone_axe", 1)
		return {"ok": true}
	)
	k.refresh_resident_closet_appearance("starter_uchi")
	k.refresh_resident_closet_appearance(cid3)

	# --- R2-P2-01: Partner indoor 3D cameos (Cabin & Home Visit) preserve closet outfits & custom designs ---
	var out_b_act := k._outdoor_resident_actor("starter_uchi")
	var out_b_hash := out_b_act.tex_front.get_image().save_png_to_buffer().hex_encode().sha256_text()
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 10, "main", false)
	IsleCabinUiRef.enter(k)
	check(k.is_interior_active() and k.interior_stage.site_id == k.Cabin.SITE, "R2-P2-01 entered Partner cabin for cameo check")
	k._sync_cabin_indoor_partner()
	var cab_b_act: ValleyResidentActor = k.interior_stage._indoor_npc_actors.get("starter_uchi", null) as ValleyResidentActor
	check(cab_b_act != null and is_instance_valid(cab_b_act), "R2-P2-01 cabin indoor partner actor spawned")
	if cab_b_act != null and is_instance_valid(cab_b_act):
		var cab_hash := cab_b_act.tex_front.get_image().save_png_to_buffer().hex_encode().sha256_text()
		check(cab_hash == out_b_hash, "R2-P2-01 cabin indoor partner preserves wetsuit closet appearance", [out_b_hash.left(12), cab_hash.left(12)])
	k.exit_interior()
	k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	var ent_hm0 := k.enter_player_home("main")
	check(bool(ent_hm0.get("ok", false)), "R2-P2-01 entered home:player for visiting cameo check", ent_hm0)
	var vis_b_act := k._sync_home_visiting_partner(true)
	check(vis_b_act != null and is_instance_valid(vis_b_act), "R2-P2-01 home-visiting indoor partner actor spawned")
	if vis_b_act != null and is_instance_valid(vis_b_act):
		var vis_hash := vis_b_act.tex_front.get_image().save_png_to_buffer().hex_encode().sha256_text()
		check(vis_hash == out_b_hash, "R2-P2-01 home-visiting indoor partner preserves wetsuit closet appearance", [out_b_hash.left(12), vis_hash.left(12)])
	k.exit_interior()

	# --- R2-P1-01: Partner swimming outdoors + Clover entering/exiting home:player NEVER softlocks on dry land ---
	var cur_hr_r2 := int(k.clock.get_datetime().get("hour", 10))
	var delta_to_20 := posmod(20 - cur_hr_r2, 24)
	if delta_to_20 > 0:
		k.clock.advance_simulated_seconds(delta_to_20 * 3600)
	_set_actor_cell("starter_uchi", entry_c)
	var b_ew := k.enter_water_for("starter_uchi", sea_c)
	k.tick_non_hero_swim_states(0.55, k.tile_map)
	check(bool(b_ew.get("ok", false)) and k.is_resident_swimming("starter_uchi"), "R2-P1-01 Partner enters ocean surface during 20:00 visit window", b_ew)
	check(k._is_partner_busy_outdoors_for_visit("starter_uchi"), "R2-P1-01 _is_partner_busy_outdoors_for_visit returns true while Partner is swimming")
	var ent_hm := k.enter_player_home("main")
	check(bool(ent_hm.get("ok", false)), "R2-P1-01 Clover enters home:player while Partner swims", ent_hm)
	check(not k.autonomy.is_partner_visiting_home("starter_uchi") and not k.interior_stage._indoor_npc_actors.has("starter_uchi"), "R2-P1-01 swimming Partner is NOT cloned into home:player")
	var ext_hm := k.exit_interior()
	check(bool(ext_hm.get("ok", false)), "R2-P1-01 Clover exits home:player cleanly", ext_hm)
	check(k.is_resident_swimming("starter_uchi"), "R2-P1-01 Partner remains validly in ocean after Clover exits home")
	var b_ex := k.exit_water_for("starter_uchi", entry_c)
	k.tick_non_hero_swim_states(0.55, k.tile_map)
	check(bool(b_ex.get("ok", false)) and not k.is_resident_swimming("starter_uchi"), "R2-P1-01 Partner exits water cleanly to beach (zero dry-land swim softlock)", b_ex)
	# Defensive porch relocation land guard: even a direct _end_partner_home_visit_to_porch clears swim state!
	_set_actor_cell("starter_uchi", entry_c)
	k.enter_water_for("starter_uchi", sea_c)
	k.tick_non_hero_swim_states(0.55, k.tile_map)
	check(k.is_resident_swimming("starter_uchi"), "R2-P1-01 Partner back in ocean before defensive porch test")
	k._end_partner_home_visit_to_porch("starter_uchi")
	check(not k.is_resident_swimming("starter_uchi"), "R2-P1-01 _end_partner_home_visit_to_porch defensively clears swim state before relocating to porch")

	# --- R2-P1-02: Clover indoors does NOT freeze outdoor non-hero swim state machine or fishing casts ---
	var ag_b := login("starter_uchi", 1001)
	var ag_c := login(cid3, 1002)
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})
	_set_actor_cell(cid3, entry_c)
	_set_actor_cell("starter_uchi", shore_c)
	var ent_in2 := k.enter_player_home("main")
	check(bool(ent_in2.get("ok", false)) and k.is_interior_active(), "R2-P1-02 Clover enters home:player", ent_in2)
	var c_ew_in := submit(ag_c, "enter_water", {"cx": sea_c.x, "cz": sea_c.y}, "r2_p1_02_c_enter")
	var b_cast_in := submit(ag_b, "cast_line", {"cx": water_c.x, "cz": water_c.y}, "r2_p1_02_b_cast")
	check(bool(c_ew_in.get("ok", false)) and k.get_resident_swim_state(cid3).mode_name() == "entering", "R2-P1-02 C starts in entering mode outdoors while Clover is indoors", c_ew_in)
	check(bool(b_cast_in.get("ok", false)) and k.fishing.is_resident_casting("starter_uchi"), "R2-P1-02 B casts fishing line outdoors while Clover is indoors", b_cast_in)
	var b_fish_before_in := k.get_resident_pockets("starter_uchi").count_free_slots()
	for _fr_in in range(90):
		k._process(1.0 / 30.0)
	var c_mode_after := k.get_resident_swim_state(cid3).mode_name()
	var b_cast_t_after := float(k.get_resident_angling_state("starter_uchi").get("cast_time", 0.0))
	var b_caught_while_in := (not k.fishing.is_resident_casting("starter_uchi")) and (k.get_resident_pockets("starter_uchi").count_free_slots() < b_fish_before_in)
	check(c_mode_after == "surface", "R2-P1-02 C advances from entering -> surface during indoor _process()", c_mode_after)
	var c_dive_in := submit(ag_c, "dive", {}, "r2_p1_02_c_dive")
	check(bool(c_dive_in.get("ok", false)), "R2-P1-02 C dive succeeds immediately after indoor _process() ticks", c_dive_in)
	check(b_cast_t_after >= 2.5 or b_caught_while_in, "R2-P1-02 B outdoor fishing cast advances during indoor _process() (not frozen at 0.0)", {"cast_time": b_cast_t_after, "caught": b_caught_while_in})
	k.cancel_resident_cast("starter_uchi")
	k._force_land_resident_swim_for(cid3)
	k.exit_interior()

	# --- R2-P2-02: execute_resident_reel_in stores JSON-safe [x, y, z] Array catch_pos in session._receipts ---
	_set_actor_cell(cid3, shore_c)
	var cast_r2 := k.execute_resident_cast_line(cid3, water_c, false)
	check(bool(cast_r2.get("ok", false)), "R2-P2-02 C casts rod for receipt JSON-purity check", cast_r2)
	var sh_uid_r2 := "r2_p2_02_sh_1"
	var wpos_r2 := k.tile_map.cell_center_world(water_c.x, water_c.y)
	wpos_r2.y = IsleTileMap.WATER_SURFACE_Y
	k.fishing.active_shadows[sh_uid_r2] = {
		"uid": sh_uid_r2,
		"fish_id": "fish_crucian_carp",
		"habitat": "river",
		"shadow": 2,
		"price": 160,
		"cell": water_c,
		"world_pos": wpos_r2,
		"ai_state": "biting",
		"claimed_by_cid": cid3,
		"facing": 0.0,
		"target_facing": 0.0,
		"turn_timer": 2.0,
		"nibble_lunge": 0.2,
	}
	var cs_r2 := k.fishing.get_cast_state(cid3)
	cs_r2["cast_state"] = "biting"
	cs_r2["hooked_shadow_uid"] = sh_uid_r2
	cs_r2["state_timer"] = 2.0
	var reel_r2 := k.execute_resident_reel_in(cid3, "r2_p2_02_reel_req", {"cid": cid3})
	check(bool(reel_r2.get("ok", false)), "R2-P2-02 execute_resident_reel_in succeeds", reel_r2)
	var rcpt_r2 := k.session._find_receipt_entry("r2_p2_02_reel_req")
	var rcpt_res_r2: Dictionary = rcpt_r2.get("result", {}) as Dictionary
	var cp_r2: Variant = rcpt_res_r2.get("catch_pos", null)
	var cp_rt_ok := false
	if cp_r2 is Array and (cp_r2 as Array).size() == 3:
		var parsed_rt: Variant = JSON.parse_string(JSON.stringify(rcpt_res_r2))
		cp_rt_ok = (parsed_rt is Dictionary) and ((parsed_rt as Dictionary).get("catch_pos") is Array) and (((parsed_rt as Dictionary).get("catch_pos") as Array).size() == 3)
	check(typeof(cp_r2) == TYPE_ARRAY and cp_rt_ok, "R2-P2-02 reel_in receipt catch_pos is JSON-safe [x, y, z] Array (never TYPE_VECTOR3)", [typeof(cp_r2), cp_r2])

	# --- R2-P3-02: IsleResidentBody._advance_non_hero() auto-wake clears 3D "napping" posture & "sleep" bubble ---
	var sl_r2 := submit(ag_c, "set_rest", {"mode": "sleep"}, "r2_p3_02_sleep")
	var act_c_r2 := k.get_resident_actor(cid3)
	check(bool(sl_r2.get("ok", false)) and k.get_resident_body(cid3).mode == "sleep", "R2-P3-02 C enters sleep", sl_r2)
	check(String(act_c_r2.active_activity_posture) == "napping" and String(act_c_r2.active_bubble_info.get("emote", "")) == "sleep", "R2-P3-02 sleeping C displays napping posture & sleep bubble", [act_c_r2.active_activity_posture, act_c_r2.active_bubble_info])
	k.get_resident_body(cid3).energy = 99.0
	k.advance_non_hero_bodies(5.0, false)
	check(k.get_resident_body(cid3).mode == "awake" and String(act_c_r2.active_activity_posture).is_empty() and String(act_c_r2.active_bubble_info.get("emote", "")) != "sleep", "R2-P3-02 auto-wake from sleep clears 3D napping posture & sleep bubble", [k.get_resident_body(cid3).mode, act_c_r2.active_activity_posture, act_c_r2.active_bubble_info])
	var rs_r2 := submit(ag_c, "set_rest", {"mode": "rest"}, "r2_p3_02_rest")
	check(bool(rs_r2.get("ok", false)) and k.get_resident_body(cid3).mode == "rest" and String(act_c_r2.active_activity_posture) == "napping", "R2-P3-02 C enters rest with napping posture", rs_r2)
	k.get_resident_body(cid3).energy = 87.5
	k.advance_non_hero_bodies(5.0, false)
	check(k.get_resident_body(cid3).mode == "awake" and String(act_c_r2.active_activity_posture).is_empty() and String(act_c_r2.active_bubble_info.get("emote", "")) != "sleep", "R2-P3-02 auto-wake from rest clears 3D napping posture & sleep bubble", [k.get_resident_body(cid3).mode, act_c_r2.active_activity_posture, act_c_r2.active_bubble_info])

	# --- R2-P1-04: Full sleeping & swimming non-hero guard matrix + R2-P3-01 error consistency ---
	# Seed an unwatered flower & crop for explicit/auto watering checks
	var flora_cells := _find_free_ground_cells_near(entry_c, 3, 2, 10)
	var fl_c: Vector2i = flora_cells[0] if flora_cells.size() >= 1 else entry_c
	var cr_c: Vector2i = flora_cells[1] if flora_cells.size() >= 2 else entry_c
	k.session.commit_op("system", "r2_p1_04_flora", func() -> Dictionary:
		k.tile_map.add_placement({"id": "r2_fl_1", "kind": "flower", "item_id": "flower_tulip_red", "cx": fl_c.x, "cz": fl_c.y, "w": 1, "h": 1, "blocking": false, "meta": {"species": "tulip", "color": "red", "stage": 3, "watered_today": false}})
		k.tile_map.add_placement({"id": "r2_cr_1", "kind": "crop", "item_id": "crop_carrot", "cx": cr_c.x, "cz": cr_c.y, "w": 1, "h": 1, "blocking": false, "meta": {"stage": 1, "watered_today": false}})
		return {"ok": true}
	)
	var walk_cells_r2 := _find_free_ground_cells_near(entry_c, 1, 2, 6)
	var w_tgt: Vector2i = walk_cells_r2[0] if not walk_cells_r2.is_empty() else entry_c
	_set_actor_cell(cid3, entry_c)
	submit(ag_c, "set_rest", {"mode": "sleep"}, "r2_p1_04_c_sleep")
	check(k.get_resident_body(cid3).mode == "sleep", "R2-P1-04 C asleep for sleep-bypass tests")
	var pos_sl0 := k.get_resident_actor(cid3).current_anchor_pos
	var sl_kwalk := k.command_resident_walk(cid3, k.tile_map.cell_center_world(w_tgt.x, w_tgt.y), false, "agent")
	var sl_gwalk := submit(ag_c, "walk", {"cx": w_tgt.x, "cz": w_tgt.y}, "r2_p1_04_sl_walk")
	var sl_ew := k.enter_water_for(cid3, sea_c)
	var sl_shake := submit(ag_c, "shake_tree", {}, "r2_p1_04_sl_shake")
	var sl_wf := submit(ag_c, "water_flower", {"cx": fl_c.x, "cz": fl_c.y}, "r2_p1_04_sl_wf")
	var sl_wc := submit(ag_c, "water_crop", {"cx": cr_c.x, "cz": cr_c.y}, "r2_p1_04_sl_wc")
	var sl_letter := submit(ag_c, "post_letter", {"title": "梦游信", "body": "睡着寄信"}, "r2_p1_04_sl_letter")
	var sl_celeb := submit(ag_c, "celebrate_event", {"style": "cheer"}, "r2_p1_04_sl_celeb")
	var ugc_min_args := {
		"name": "测试木灯",
		"place": "floor",
		"fp": [1, 1],
		"tags": ["light"],
		"blueprint": {
			"default_seed": 42,
			"primitives": [
				{"kind": "cylinder", "ramp": "wood_oak", "pos": [0.0, 0.25, 0.0], "size": [0.32, 0.50, 0.32]},
			],
			"declarative_lights": [
				{"pos": [0.0, 0.52, 0.0], "color": "#FFE4B5", "energy": 0.45, "range": 3.0},
			],
		},
	}
	var sl_ugc := submit(ag_c, "create_ugc_item", ugc_min_args, "r2_p1_04_sl_ugc")
	check(not bool(sl_kwalk.get("ok", true)) and String(sl_kwalk.get("reason", "")) == "sleeping", "R2-P1-04 command_resident_walk blocks sleeping non-hero", sl_kwalk)
	check(not bool(sl_gwalk.get("ok", true)) and String(sl_gwalk.get("reason", "")) == "sleeping", "R2-P1-04 gateway walk blocks sleeping non-hero", sl_gwalk)
	check(not bool(sl_ew.get("ok", true)) and String(sl_ew.get("reason", "")) == "sleeping" and not k.is_resident_swimming(cid3), "R2-P1-04 enter_water_for blocks sleeping non-hero", sl_ew)
	check(not bool(sl_shake.get("ok", true)) and String(sl_shake.get("reason", "")) == "sleeping", "R2-P1-04 shake_tree blocks sleeping non-hero", sl_shake)
	check(not bool(sl_wf.get("ok", true)) and String(sl_wf.get("reason", "")) == "sleeping", "R2-P1-04 water_flower blocks sleeping non-hero", sl_wf)
	check(not bool(sl_wc.get("ok", true)) and String(sl_wc.get("reason", "")) == "sleeping", "R2-P1-04 water_crop blocks sleeping non-hero", sl_wc)
	check(not bool(sl_letter.get("ok", true)) and String(sl_letter.get("reason", "")) == "sleeping", "R2-P1-04 post_letter blocks sleeping non-hero", sl_letter)
	check(not bool(sl_celeb.get("ok", true)) and String(sl_celeb.get("reason", "")) == "sleeping", "R2-P1-04 celebrate_event blocks sleeping non-hero", sl_celeb)
	check(not bool(sl_ugc.get("ok", true)) and String(sl_ugc.get("reason", "")) == "sleeping", "R2-P1-04 create_ugc_item blocks sleeping non-hero", sl_ugc)
	# Also verify _on_partner_world_clicked blocks clicks while controlling sleeping resident!
	k.take_player_control(cid3)
	k._on_partner_world_clicked(Vector2(200, 200), {"ok": true, "indoor": false, "cell": w_tgt, "pos": k.tile_map.cell_center_world(w_tgt.x, w_tgt.y)})
	check(not k.is_resident_moving(cid3) and k.get_resident_actor(cid3).current_anchor_pos.distance_to(pos_sl0) < 0.05, "R2-P1-04 _on_partner_world_clicked blocks sleeping controlled resident")
	k.release_player_control()
	gw._execute_method(ag_c, "self.observe", {})
	# Also verify mode == "rest" blocks command_resident_walk & enter_water_for with "resting"
	submit(ag_c, "set_rest", {"mode": "rest"}, "r2_p1_04_c_rest")
	var rs_kwalk := k.command_resident_walk(cid3, k.tile_map.cell_center_world(w_tgt.x, w_tgt.y), false, "agent")
	var rs_ew := k.enter_water_for(cid3, sea_c)
	check(not bool(rs_kwalk.get("ok", true)) and String(rs_kwalk.get("reason", "")) == "resting", "R2-P1-04 command_resident_walk blocks resting non-hero", rs_kwalk)
	check(not bool(rs_ew.get("ok", true)) and String(rs_ew.get("reason", "")) == "resting", "R2-P1-04 enter_water_for blocks resting non-hero", rs_ew)
	# Wake C back up
	var wk_c_r2 := submit(ag_c, "set_rest", {"mode": "awake"}, "r2_p1_04_c_wake")
	check(bool(wk_c_r2.get("ok", false)) and k.get_resident_body(cid3).mode == "awake", "R2-P1-04 C wakes cleanly before swimming guard matrix", wk_c_r2)

	# Swimming bypass tests for C & B
	_set_actor_cell(cid3, entry_c)
	_set_actor_cell("starter_uchi", entry_c)
	k.enter_water_for(cid3, sea_c)
	k.enter_water_for("starter_uchi", sea_c)
	k.tick_non_hero_swim_states(0.55, k.tile_map)
	check(k.is_resident_swimming(cid3) and k.is_resident_swimming("starter_uchi"), "R2-P1-04 C and B both swimming on surface")
	var sw_sem_walk := submit(ag_c, "walk", {"destination": "plaza"}, "r2_p1_04_sw_sem_walk")
	var sw_shake := submit(ag_c, "shake_tree", {}, "r2_p1_04_sw_shake")
	var sw_wf := submit(ag_c, "water_flower", {"cx": fl_c.x, "cz": fl_c.y}, "r2_p1_04_sw_wf")
	var sw_wc := submit(ag_c, "water_crop", {"cx": cr_c.x, "cz": cr_c.y}, "r2_p1_04_sw_wc")
	var sw_letter := submit(ag_c, "post_letter", {"title": "海底来信", "body": "水中寄信"}, "r2_p1_04_sw_letter")
	var sw_celeb := submit(ag_c, "celebrate_event", {"style": "cheer"}, "r2_p1_04_sw_celeb")
	var sw_ugc := submit(ag_c, "create_ugc_item", ugc_min_args, "r2_p1_04_sw_ugc")
	var sw_order := submit(ag_b, "order_display", {"item_id": "furn_wooden_chair", "quantity": 1}, "r2_p1_04_sw_order")
	var sw_arr := submit(ag_b, "arrange_display", {"department": "main", "slot": 0, "stock_id": "s1", "expected_uid": "u1"}, "r2_p1_04_sw_arr")
	var sw_dec := submit(ag_b, "decorate", {"room": "upstairs", "kind": "place", "item": "furn_wooden_chair", "cx": 1, "cz": 1}, "r2_p1_04_sw_dec")
	var sw_gather := k.execute_resident_gather(cid3, "chop_tree", "", entry_c)
	var sw_cast := k.execute_resident_cast_line(cid3, water_c, true)
	check(not bool(sw_sem_walk.get("ok", true)) and String(sw_sem_walk.get("reason", "")) == "in_water", "R2-P1-04 semantic land walk rejected with in_water while swimming", sw_sem_walk)
	check(not bool(sw_shake.get("ok", true)) and String(sw_shake.get("reason", "")) == "in_water", "R2-P1-04 shake_tree rejected while swimming", sw_shake)
	check(not bool(sw_wf.get("ok", true)) and String(sw_wf.get("reason", "")) == "in_water", "R2-P1-04 water_flower rejected while swimming", sw_wf)
	check(not bool(sw_wc.get("ok", true)) and String(sw_wc.get("reason", "")) == "in_water", "R2-P1-04 water_crop rejected while swimming", sw_wc)
	check(not bool(sw_letter.get("ok", true)) and String(sw_letter.get("reason", "")) == "in_water", "R2-P1-04 post_letter rejected while swimming", sw_letter)
	check(not bool(sw_celeb.get("ok", true)) and String(sw_celeb.get("reason", "")) == "in_water", "R2-P1-04 celebrate_event rejected while swimming", sw_celeb)
	check(not bool(sw_ugc.get("ok", true)) and String(sw_ugc.get("reason", "")) == "in_water", "R2-P1-04 create_ugc_item rejected while swimming", sw_ugc)
	check(not bool(sw_order.get("ok", true)) and String(sw_order.get("reason", "")) == "in_water", "R2-P1-04 order_display rejected while swimming", sw_order)
	check(not bool(sw_arr.get("ok", true)) and String(sw_arr.get("reason", "")) == "in_water", "R2-P1-04 arrange_display rejected while swimming", sw_arr)
	check(not bool(sw_dec.get("ok", true)) and String(sw_dec.get("reason", "")) == "in_water", "R2-P1-04 decorate rejected while swimming", sw_dec)
	check(not bool(sw_gather.get("ok", true)) and String(sw_gather.get("reason", "")) == "in_water" and not bool(sw_cast.get("ok", true)) and String(sw_cast.get("reason", "")) == "in_water", "R2-P3-01 gather & cast_line uniformly return in_water (dead swimming/already_casting branches removed)", [sw_gather, sw_cast])
	k._force_land_resident_swim_for(cid3)
	k._force_land_resident_swim_for("starter_uchi")

	# --- R2-P1-05: Shared ungiftable key-item blacklist blocks BOTH IsleVillagers.give_gift & gateway _exec_gift ---
	var ungiftables := ["camp_tent_kit", "partner_cabin_kit", "wrapping_paper", "harbor_pass", "nook_miles_ticket", "tailor_kit", "bells_bag_1000"]
	for ug_id in ungiftables:
		check(IsleVillagersRef.is_ungiftable_item_id(ug_id), "R2-P1-05 shared predicate blocks '%s'" % ug_id)
	check(not IsleVillagersRef.is_ungiftable_item_id("fruit_apple"), "R2-P1-05 shared predicate allows normal giftable item")
	k.session.commit_op("system", "r2_p1_05_seed_key_items", func() -> Dictionary:
		for ug_i in ungiftables:
			k.pockets.add_item(ug_i, 1)
		return {"ok": true}
	)
	var ag_a := login("clover", 1003)
	gw._execute_method(ag_a, "self.observe", {})
	for ug_i in ungiftables:
		var g_forb := submit(ag_a, "gift", {"target": cid3, "item_id": ug_i}, "r2_p1_05_gift_" + ug_i)
		check(not bool(g_forb.get("ok", true)) and String(g_forb.get("reason", "")) == "ungiftable_item", "R2-P1-05 gateway gift blocks ungiftable item '%s'" % ug_i, g_forb)
		check(k.pockets.count_item(ug_i) >= 1 and k.get_resident_pockets(cid3).count_item(ug_i) == 0, "R2-P1-05 Clover retains '%s' and C receives 0" % ug_i)
	var nmt_slot := _find_slot_with_item(k.pockets, "nook_miles_ticket")
	var tk_slot := _find_slot_with_item(k.pockets, "tailor_kit")
	var ui_nmt := k.villagers.give_gift(cid3, nmt_slot, false, k.clock.get_current_day_key(), k.pockets, k.wallet, k.db, k.onboarding.native_fruit, k.session.world_seed, k.mailbox, k.nook_miles, k.get_resident_pockets(cid3))
	var ui_tk := k.villagers.give_gift(cid3, tk_slot, false, k.clock.get_current_day_key(), k.pockets, k.wallet, k.db, k.onboarding.native_fruit, k.session.world_seed, k.mailbox, k.nook_miles, k.get_resident_pockets(cid3))
	check(not bool(ui_nmt.get("ok", true)) and String(ui_nmt.get("reason", "")) == "ungiftable_item" and not bool(ui_tk.get("ok", true)) and String(ui_tk.get("reason", "")) == "ungiftable_item", "R2-P1-05 IsleVillagers.give_gift also blocks nook_miles_ticket & tailor_kit", [ui_nmt, ui_tk])
	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())

	# --- R2-P2-04: IsleDiyModal close_modal() -> no-arg open_modal() preserves Clover crafting context ---
	var dm2 = k.ui_root.diy_modal
	dm2.open_modal_for(cid3, k.get_resident_pockets(cid3), "小满三号", 88, k.home, true)
	dm2.close_modal()
	dm2.open_modal(true)
	var bctx_after: Dictionary = dm2.get_bound_context()
	check(String(bctx_after.get("bound_cid", "")) == "clover" and int(bctx_after.get("bound_control_seq", 0)) == -1 and String(bctx_after.get("resident_name", "")) == "", "R2-P2-04 close_modal() + no-arg open_modal() returns clean clover context with empty resident_name", bctx_after)
	check(dm2.pockets == k.pockets, "R2-P2-04 close_modal() restores default hero pockets")
	dm2.bound_cid = ""
	dm2.open_modal(true)
	check(dm2.bound_cid == "clover", "R2-P2-04 open_modal() defaults empty bound_cid to clover")
	k.take_player_control("clover")
	var po_r2 := k.tile_map.get_plaza_origin()
	k.teleport_player_to_cell(Vector2i(po_r2.x + 4, po_r2.y + 2))
	k.session.commit_op("system", "r2_p2_04_diy_mats", func() -> Dictionary:
		k.diy.learn_recipe("diy_flimsy_rod")
		k.pockets.add_item("tree_branch", 5)
		return {"ok": true}
	)
	var rod_before_r2 := k.pockets.count_item("tool_flimsy_rod")
	k._on_diy_craft("diy_flimsy_rod", 1)
	check(k.pockets.count_item("tool_flimsy_rod") == rod_before_r2 + 1, "R2-P2-04 Clover crafts cleanly after open_modal_for(C) -> close_modal() -> open_modal()")
	dm2.close_modal()
	k.release_player_control()

	# --- R2-P2-03: 12px UI zero-truncation on IsleVillagerModal (540x360 w/ 10 pure CJK chars + follow LED) & IsleDailyBook (scope_btn) ---
	# 1. IsleDailyBook with standard 4-char name "小满三号" & 10-char name at 1320x828 and 540x360!
	var dbook = k.ui_root.daily_book
	dbook.open(k)
	var db_modes: Array = dbook._scope_modes()
	var c_sc_idx := db_modes.find(cid3)
	check(c_sc_idx >= 0, "R2-P2-03 IsleDailyBook scope modes include cid3", db_modes)
	for test_nm in ["小满三号", "长名字测试居民第三号"]:
		k.residents.get_resident(cid3).display_name = test_nm
		dbook.scope_idx = c_sc_idx
		for vpb in [Vector2(1320, 828), Vector2(540, 360)]:
			dbook.set_anchors_preset(Control.PRESET_TOP_LEFT)
			dbook.position = Vector2.ZERO
			dbook.size = vpb
			dbook._refresh(true)
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "r2_p2_03_book_%s_%dx%d" % [test_nm, int(vpb.x), int(vpb.y)]
			M.truncation_audit_enabled = true
			dbook.queue_redraw()
			dbook.scope_btn.queue_redraw()
			for _fb in range(3):
				await process_frame
			M.truncation_audit_enabled = false
			var b_hits: Array = M.truncation_audit_hits.duplicate(true)
			M.truncation_audit_hits.clear()
			var sc_rect := Rect2(dbook.scope_btn.position, dbook.scope_btn.size)
			var nx_rect := Rect2(dbook.next.position, dbook.next.size)
			var b_ok: bool = b_hits.is_empty() and String(dbook.scope_btn.display_label) == test_nm and (dbook.card as Rect2).grow(1.0).encloses(sc_rect) and not sc_rect.grow(-0.5).intersects(nx_rect.grow(-0.5))
			check(b_ok, "R2-P2-03 IsleDailyBook scope_btn fits '%s' at %dx%d with zero truncation/overlap" % [test_nm, int(vpb.x), int(vpb.y)], {"hits": b_hits, "lbl": dbook.scope_btn.display_label, "sc_rect": sc_rect, "card": dbook.card})
	dbook.close_immediate()

	# 2. IsleVillagerModal with 7 residents, 10 PURE CJK chars ("长名字测试居民第三号") + ACTIVE follow LED at 1320x828 & 540x360!
	for ni2 in range(4, 8):
		k.create_resident("长名字测试居民第%s号" % ["四", "五", "六", "七"][ni2 - 4], _sample_recipe(800 + ni2), "classic", "home_clover")
	k.residents.get_resident(cid3).display_name = "长名字测试居民第三号"
	k.set_view_resident(cid3, true)
	var vm7 = k.ui_root.villager_modal
	vm7.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	vm7.open_modal(cid3)
	check(vm7.is_camera_following_resident(cid3), "R2-P2-03 camera follow LED active on 10-pure-CJK resident")
	for vp7 in [Vector2(1320, 828), Vector2(540, 360)]:
		vm7.set_anchors_preset(Control.PRESET_TOP_LEFT)
		vm7.position = Vector2.ZERO
		vm7.size = vp7
		vm7._layout_dirty = true
		vm7._compute_layout()
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "r2_p2_03_vm7_%dx%d" % [int(vp7.x), int(vp7.y)]
		M.truncation_audit_enabled = true
		vm7.queue_redraw()
		for _f7 in range(3):
			await process_frame
		M.truncation_audit_enabled = false
		var hits7: Array = M.truncation_audit_hits.duplicate(true)
		M.truncation_audit_hits.clear()
		var rects7: Array[Rect2] = [vm7._close_rect, vm7._add_resident_rect, vm7._follow_rect, vm7._control_rect, vm7._chat_rect, vm7._cfg_rect, vm7._cta_rect, vm7._page_prev_rect, vm7._page_next_rect]
		var ov7 := false
		var in7 := true
		for i7 in range(rects7.size()):
			var r7 := rects7[i7]
			if not r7.has_area():
				continue
			if not vm7._panel_rect.grow(1.0).encloses(r7):
				in7 = false
			for j7 in range(i7 + 1, rects7.size()):
				if rects7[j7].has_area() and r7.grow(-0.5).intersects(rects7[j7].grow(-0.5)):
					ov7 = true
		check(hits7.is_empty() and in7 and not ov7, "R2-P2-03 VillagerModal 7 residents (10 pure CJK + follow LED) zero truncation/overlap at %dx%d" % [int(vp7.x), int(vp7.y)], {"hits": hits7, "inside": in7, "overlap": ov7})
	vm7.close_modal(true)


func _find_distant_ocean_entry_pairs(min_dist: float = 20.0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if k.sea_field == null:
		return out
	for cz in range(2, IsleTileMap.HEIGHT - 2):
		for cx in range(2, IsleTileMap.WIDTH - 2):
			var ec := Vector2i(cx, cz)
			if not k.sea_field.is_entry_cell(ec) or not k.tile_nav.is_walkable(ec.x, ec.y):
				continue
			var sc := k.sea_field.get_entry_sea_cell(ec)
			if sc.x < 0 or not k.sea_field.is_swimmable(sc.x, sc.y):
				continue
			if absi(sc.x - ec.x) + absi(sc.y - ec.y) != 1:
				continue
			var too_close := false
			for ex in out:
				var es: Vector2i = ex["sea"] as Vector2i
				if Vector2(sc - es).length() < min_dist:
					too_close = true
					break
			if too_close:
				continue
			var next_sc := Vector2i(-1, -1)
			for off in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var cand: Vector2i = sc + off
				if cand != ec and k.sea_field.is_swimmable(cand.x, cand.y):
					next_sc = cand
					break
			if next_sc.x >= 0:
				out.append({"entry": ec, "sea": sc, "next_sea": next_sc})
				if out.size() >= 2:
					return out
	return out


# =============================================================================
# 11. Round 3 Adversarial Regressions (1 P1 + 6 P2)
# =============================================================================
func _check_11_round3_adversarial_regressions(ctx: Dictionary) -> void:
	var cid3 := String(ctx["cid3"])
	var gw := k.resident_gateway
	var pairs_ocean := _find_distant_ocean_entry_pairs(20.0)
	check(pairs_ocean.size() >= 2, "R3 found 2 distant ocean entry pairs (>20 cells apart)", pairs_ocean)
	if pairs_ocean.size() < 2:
		return
	var pair_b: Dictionary = pairs_ocean[0]
	var pair_c: Dictionary = pairs_ocean[1]
	var entry_b: Vector2i = pair_b["entry"] as Vector2i
	var sea_b: Vector2i = pair_b["sea"] as Vector2i
	var entry_c: Vector2i = pair_c["entry"] as Vector2i
	var sea_c: Vector2i = pair_c["sea"] as Vector2i
	var next_c: Vector2i = pair_c["next_sea"] as Vector2i

	var pk_b := k.get_resident_pockets("starter_uchi")
	var pk_c := k.get_resident_pockets(cid3)
	var wl_c := k.get_resident_wallet(cid3)
	var bd_b := k.get_resident_body("starter_uchi")
	var bd_c := k.get_resident_body(cid3)
	var act_c := k.get_resident_actor(cid3)

	# Seed wetsuits, rods, apples, and DIY materials for B and C
	k.session.commit_op("system", "r3_seed_gear", func() -> Dictionary:
		k.get_resident_closet("starter_uchi").grant_garment("wetsuit_leaf", 0)
		k.get_resident_closet("starter_uchi").equip_garment("outfit", "wetsuit_leaf", 0)
		k.get_resident_closet(cid3).grant_garment("wetsuit_leaf", 0)
		k.get_resident_closet(cid3).equip_garment("outfit", "wetsuit_leaf", 0)
		k.diy.learn_recipe("diy_flimsy_rod")
		pk_c.add_item("tool_flimsy_rod", 1, 5)
		pk_c.add_item("fruit_apple", 2)
		pk_c.add_item("tree_branch", 10)
		pk_b.add_item("furn_wooden_chair", 1)
		return {"ok": true}
	)
	var ag_b := login("starter_uchi", 1101)
	var ag_c := login(cid3, 1102)
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	# --- R3-P1-01: Swimming NEVER auto-enters rest; water-exit recovers even if in_water && mode != awake; player wake via click-self & IsleDailyBook ---
	_set_actor_cell(cid3, entry_c)
	var ew_r3 := submit(ag_c, "enter_water", {"cx": sea_c.x, "cz": sea_c.y}, "r3_p1_01_enter")
	check(bool(ew_r3.get("ok", false)), "R3-P1-01 C enters water", ew_r3)
	for _i in range(40):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	check(k.is_resident_swimming(cid3) and k.get_resident_swim_state(cid3).is_surface(), "R3-P1-01 C swimming on surface")
	# Drop energy below TIRED (28.0) while actively swimming and advance body!
	bd_c.energy = 27.0
	var sw_mv := k.swim_to_for(cid3, next_c, false, "agent")
	check(bool(sw_mv.get("ok", false)) and k.player_controller.is_resident_moving(cid3), "R3-P1-01 C starts moving in water", sw_mv)
	k.advance_non_hero_bodies(5.0, false)
	check(bd_c.mode == "awake" and k.is_resident_swimming(cid3), "R3-P1-01 _advance_non_hero NEVER auto-enters rest while swimming", {"mode": bd_c.mode, "energy": bd_c.energy, "in_water": k.is_resident_swimming(cid3)})
	_drain_all_movers(240)
	_set_actor_cell(cid3, sea_c)

	# Simulate legacy/forced inconsistent state: in_water && mode == "sleep" -> gateway exit_water recovers cleanly!
	bd_c.mode = "sleep"
	bd_c.sleep_at = int(k.clock.get_effective_utc_sec())
	act_c.set_activity_posture("napping")
	act_c.show_pixel_bubble("sleep", "", 8.6)
	var gw_ex_rec := submit(ag_c, "exit_water", {"cx": entry_c.x, "cz": entry_c.y}, "r3_p1_01_gw_exit_recover")
	check(bool(gw_ex_rec.get("ok", false)) and bd_c.mode == "awake" and String(act_c.active_activity_posture) != "napping" and String(act_c.active_bubble_info.get("emote", "")) != "sleep", "R3-P1-01 gateway exit_water recovers from in_water+sleep and clears rest visuals", [gw_ex_rec, bd_c.mode, act_c.active_activity_posture])
	for _i in range(45):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	check(not k.is_resident_swimming(cid3), "R3-P1-01 C landed cleanly after gateway water-exit recovery")

	# Also verify _on_partner_world_clicked water-exit recovery when controlled non-hero is in_water && mode == "rest"
	_set_actor_cell(cid3, entry_c)
	k.enter_water_for(cid3, sea_c)
	for _i in range(40):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	bd_c.mode = "rest"
	act_c.set_activity_posture("napping")
	act_c.show_pixel_bubble("sleep", "", 8.6)
	k.take_player_control(cid3)
	k._on_partner_world_clicked(Vector2(200, 200), {"ok": true, "indoor": false, "cell": entry_c, "pos": k.tile_map.cell_center_world(entry_c.x, entry_c.y)})
	check(k.get_resident_swim_state(cid3).mode == IsleSwimState.Mode.EXITING and bd_c.mode == "awake" and String(act_c.active_activity_posture) != "napping", "R3-P1-01 _on_partner_world_clicked water-exit recovers from in_water+rest", [k.get_resident_swim_state(cid3).mode_name(), bd_c.mode])
	for _i in range(45):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	check(not k.is_resident_swimming(cid3), "R3-P1-01 C landed cleanly after player click water-exit recovery")
	k.release_player_control()
	gw._execute_method(ag_c, "self.observe", {})

	# Player wake path 1: clicking directly on sleeping controlled non-hero actor wakes cleanly & persists
	var sl_p1 := submit(ag_c, "set_rest", {"mode": "sleep"}, "r3_p1_01_sleep_click_self")
	check(bool(sl_p1.get("ok", false)) and bd_c.mode == "sleep" and String(act_c.active_activity_posture) == "napping", "R3-P1-01 C put to sleep for self-click wake test", sl_p1)
	k.take_player_control(cid3)
	var self_c := IsleTileMap.world_to_cell(act_c.current_anchor_pos.x, act_c.current_anchor_pos.z)
	k._on_partner_world_clicked(Vector2(200, 200), {"ok": true, "indoor": false, "cell": self_c, "pos": act_c.current_anchor_pos})
	check(bd_c.mode == "awake" and String(act_c.active_activity_posture).is_empty() and String(act_c.active_bubble_info.get("emote", "")) != "sleep", "R3-P1-01 clicking resting/sleeping controlled non-hero wakes cleanly and clears visuals", [bd_c.mode, act_c.active_activity_posture, act_c.active_bubble_info])
	k.release_player_control()
	gw._execute_method(ag_c, "self.observe", {})

	# Player wake path 2: IsleDailyBook wake button at 1320x828 & 540x360 (>=12px Zpix, 0 truncation, 0 overlap, persists)
	var sl_p2 := submit(ag_c, "set_rest", {"mode": "sleep"}, "r3_p1_01_sleep_book")
	check(bool(sl_p2.get("ok", false)) and bd_c.mode == "sleep" and String(act_c.active_activity_posture) == "napping", "R3-P1-01 C asleep for IsleDailyBook wake test", sl_p2)
	var dbook = k.ui_root.daily_book
	dbook.open(k)
	var c_sc_idx: int = (dbook._scope_modes() as Array).find(cid3)
	check(c_sc_idx >= 0, "R3-P1-01 IsleDailyBook includes cid3 scope")
	for test_nm in ["海风三号", "长名字测试居民第三号"]:
		k.residents.get_resident(cid3).display_name = test_nm
		dbook.scope_idx = c_sc_idx
		for vpb in [Vector2(1320, 828), Vector2(540, 360)]:
			dbook.set_anchors_preset(Control.PRESET_TOP_LEFT)
			dbook.position = Vector2.ZERO
			dbook.size = vpb
			dbook._refresh(true)
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "r3_p1_01_book_wake_%s_%dx%d" % [test_nm, int(vpb.x), int(vpb.y)]
			M.truncation_audit_enabled = true
			dbook.queue_redraw()
			dbook.scope_btn.queue_redraw()
			dbook.nap.queue_redraw()
			for _fb in range(3):
				await process_frame
			M.truncation_audit_enabled = false
			var b_hits: Array = M.truncation_audit_hits.duplicate(true)
			M.truncation_audit_hits.clear()
			var sc_rect := Rect2(dbook.scope_btn.position, dbook.scope_btn.size)
			var nx_rect := Rect2(dbook.next.position, dbook.next.size)
			var wk_rect := Rect2(dbook.nap.position, dbook.nap.size)
			var card_g := (dbook.card as Rect2).grow(1.0)
			var wake_lbl_ok: bool = String(dbook.nap.display_label) == "唤醒" and String(dbook.nap.get_fitted_label()) == "唤醒"
			var geom_ok: bool = bool(dbook.nap.visible) and not bool(dbook.sleep.visible) and card_g.encloses(wk_rect) and card_g.encloses(sc_rect) and not wk_rect.grow(-0.5).intersects(sc_rect.grow(-0.5)) and not sc_rect.grow(-0.5).intersects(nx_rect.grow(-0.5))
			check(b_hits.is_empty() and wake_lbl_ok and geom_ok, "R3-P1-01 IsleDailyBook wake button crisp (>=12px) & zero-overlap for '%s' at %dx%d" % [test_nm, int(vpb.x), int(vpb.y)], {"hits": b_hits, "lbl": dbook.nap.display_label, "fit": dbook.nap.get_fitted_label(), "wk": wk_rect, "sc": sc_rect, "card": dbook.card})
	k.residents.get_resident(cid3).display_name = "海风三号"
	dbook.nap.pressed.emit()
	check(bd_c.mode == "awake" and bd_c.sleep_at == 0 and String(act_c.active_activity_posture).is_empty() and String(act_c.active_bubble_info.get("emote", "")) != "sleep", "R3-P1-01 IsleDailyBook wake button wakes C and clears 3D napping/sleep visuals", [bd_c.mode, bd_c.sleep_at, act_c.active_activity_posture, act_c.active_bubble_info])
	check(not dbook.visible and not dbook.nap.visible, "R3-P1-01 IsleDailyBook closes and hides wake button after waking non-hero")
	k.session.flush_pending_save(true, "r3_p1_01_wake_persist")
	var saved_slot_r3: Dictionary = k.save_store.open_slot(String(ctx["slot"]))
	var saved_world_r3: Dictionary = saved_slot_r3.get("world", {}) as Dictionary
	var saved_mods_r3: Dictionary = saved_world_r3.get("modules", {}) as Dictionary
	var saved_c_body: Dictionary = (((saved_mods_r3.get("residents", {}) as Dictionary).get("by_id", {}) as Dictionary).get(cid3, {}) as Dictionary).get("body", {}) as Dictionary
	check(String(saved_c_body.get("mode", "")) == "awake" and int(saved_c_body.get("sleep_at", -1)) == 0, "R3-P1-01 IsleDailyBook wake persists mode='awake' to save slot", saved_c_body)
	# Reopen book while C is awake -> wake button stays hidden
	dbook.open(k)
	dbook.scope_idx = c_sc_idx
	dbook._refresh(true)
	check(not dbook.nap.visible and not dbook.sleep.visible, "R3-P1-01 IsleDailyBook hides wake button when non-hero is awake")
	dbook.close_immediate()

	# --- R3-P2-01: Indoor Clover + TWO distant (>18 cells apart) swimming non-hero residents BOTH get sea creature spawns ---
	_set_actor_cell("starter_uchi", entry_b)
	_set_actor_cell(cid3, entry_c)
	k.enter_water_for("starter_uchi", sea_b)
	k.enter_water_for(cid3, sea_c)
	for _i in range(40):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	check(k.is_resident_swimming("starter_uchi") and k.is_resident_swimming(cid3), "R3-P2-01 both distant swimmers B and C on water surface")
	var ent_r3_hm := k.enter_player_home("main")
	check(bool(ent_r3_hm.get("ok", false)) and k.is_interior_active(), "R3-P2-01 Clover indoors for two-swimmer spawn check", ent_r3_hm)
	k.diving.active_spawns.clear()
	k._m5_effect_acc = 1.6
	for _fr in range(120):
		k._process(1.0 / 30.0)
	var b_near_sp := 0
	var c_near_sp := 0
	for sp_v in k.diving.active_spawns.values():
		var sp_c: Vector2i = (sp_v as Dictionary).get("cell", Vector2i(-99, -99)) as Vector2i
		if Vector2(sp_c - sea_b).length() <= 15.0:
			b_near_sp += 1
		if Vector2(sp_c - sea_c).length() <= 15.0:
			c_near_sp += 1
	check(b_near_sp >= 1 and c_near_sp >= 1, "R3-P2-01 indoor Clover spawns sea creatures for BOTH distant swimmers (not just first)", {"b_near": b_near_sp, "c_near": c_near_sp, "total": k.diving.active_spawns.size(), "dist": Vector2(sea_b - sea_c).length()})
	k.exit_interior()
	k.exit_water_for("starter_uchi", entry_b)
	for _i in range(45):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	check(not k.is_resident_swimming("starter_uchi"), "R3-P2-01 B exited water cleanly")

	# --- R3-P2-02: _on_partner_world_clicked greet-Clover shortcut does NOT hijack exit_water or reel_fish ---
	# 2a. Clover stands directly on exit beach entry_c while C swims on sea_c; clicking entry_c MUST trigger exit_water!
	k.teleport_player_to_cell(entry_c)
	_set_actor_cell(cid3, sea_c)
	k.take_player_control(cid3)
	k._on_partner_world_clicked(Vector2(200, 200), {"ok": true, "indoor": false, "cell": entry_c, "pos": k.tile_map.cell_center_world(entry_c.x, entry_c.y)})
	check(k.get_resident_swim_state(cid3).mode == IsleSwimState.Mode.EXITING, "R3-P2-02 clicking exit beach with Clover standing on it triggers exit_water (not greet)", k.get_resident_swim_state(cid3).mode_name())
	for _i in range(45):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	check(not k.is_resident_swimming(cid3), "R3-P2-02 C landed cleanly onto beach")

	# 2b. C is casting a fishing line with Clover right beside; clicking near Clover MUST reel_fish (not greet-walk)!
	var shore_pairs_r3 := _find_shore_water_pairs(1)
	check(not shore_pairs_r3.is_empty(), "R3-P2-02 found fishing shore pair")
	var sh_stand: Vector2i = shore_pairs_r3[0]["stand"] as Vector2i
	var sh_water: Vector2i = shore_pairs_r3[0]["water"] as Vector2i
	_set_actor_cell(cid3, sh_stand)
	var rod_slot_c := _find_slot_with_item(pk_c, "tool_flimsy_rod")
	check(rod_slot_c >= 0 and pk_c.equip_slot(rod_slot_c), "R3-P2-02 C equips flimsy rod")
	var cast_r3 := k.execute_resident_cast_line(cid3, sh_water, false, "", {}, true)
	check(bool(cast_r3.get("ok", false)) and k.fishing.is_resident_casting(cid3), "R3-P2-02 C casts fishing line", cast_r3)
	k.teleport_player_to_cell(sh_stand)
	k._on_partner_world_clicked(Vector2(200, 200), {"ok": true, "indoor": false, "cell": sh_stand, "pos": k.player_actor.current_anchor_pos})
	check(not k.fishing.is_resident_casting(cid3) and not k.is_resident_moving(cid3), "R3-P2-02 clicking near Clover while casting reels in (not greet walk)", {"casting": k.fishing.is_resident_casting(cid3), "moving": k.is_resident_moving(cid3)})

	# --- R3-P2-03: Mid-cast pocket unequip/equip/move_slot/sort blocked (prevents infinite rod durability bypass) + resting equip/unequip blocked ---
	var rod_slot_d := _find_slot_with_item(pk_c, "tool_flimsy_rod")
	var apple_slot_d := _find_slot_with_item(pk_c, "fruit_apple")
	var free_slot_d := -1
	for si in range(pk_c.capacity):
		if pk_c.get_slot(si).is_empty():
			free_slot_d = si
			break
	pk_c.equip_slot(rod_slot_d)
	var cast_d := k.execute_resident_cast_line(cid3, sh_water, false, "", {}, true)
	check(bool(cast_d.get("ok", false)) and k.fishing.is_resident_casting(cid3) and pk_c.equipped_slot == rod_slot_d, "R3-P2-03 C casting with rod equipped at slot %d" % rod_slot_d, cast_d)
	k._on_partner_pocket_action(cid3, pk_c, wl_c, "unequip", rod_slot_d, {})
	check(pk_c.equipped_slot == rod_slot_d, "R3-P2-03 mid-cast pocket unequip blocked")
	k._on_partner_pocket_action(cid3, pk_c, wl_c, "equip", apple_slot_d, {})
	check(pk_c.equipped_slot == rod_slot_d, "R3-P2-03 mid-cast pocket equip blocked")
	if free_slot_d >= 0:
		k._on_partner_pocket_action(cid3, pk_c, wl_c, "move_slot", rod_slot_d, {"target_slot": free_slot_d})
		check(pk_c.equipped_slot == rod_slot_d and String(pk_c.get_slot(rod_slot_d).get("id", "")) == "tool_flimsy_rod", "R3-P2-03 mid-cast pocket move_slot blocked")
		k._on_partner_pocket_action(cid3, pk_c, wl_c, "move_or_merge", rod_slot_d, {"target_slot": free_slot_d})
		check(pk_c.equipped_slot == rod_slot_d and String(pk_c.get_slot(rod_slot_d).get("id", "")) == "tool_flimsy_rod", "R3-P2-03 mid-cast pocket move_or_merge blocked")
	k._on_partner_pocket_action(cid3, pk_c, wl_c, "sort", -1, {})
	check(pk_c.equipped_slot == rod_slot_d and String(pk_c.get_slot(rod_slot_d).get("id", "")) == "tool_flimsy_rod", "R3-P2-03 mid-cast pocket sort blocked")
	# Force bite & reel in -> rod remains equipped (no unequip bypass during reel settlement!)
	var dt_d := k.clock.get_datetime()
	var sh_d := k.fishing.spawn_shadow_at(sh_water, k.tile_map, k.db, k.clock.hemisphere, int(dt_d.get("month", 6)), int(dt_d.get("hour", 10)), k.is_currently_raining(), k.session.world_seed, act_c.current_anchor_pos)
	var c_cst_d := k.fishing.get_cast_state(cid3)
	c_cst_d["cast_state"] = "biting"
	c_cst_d["hooked_shadow_uid"] = String(sh_d.get("uid", ""))
	if not String(sh_d.get("uid", "")).is_empty() and k.fishing.active_shadows.has(String(sh_d["uid"])):
		(k.fishing.active_shadows[String(sh_d["uid"])] as Dictionary)["claimed_by_cid"] = cid3
	var reel_d := k.execute_resident_reel_in(cid3)
	var dur_chk_r3 := IsleToolRing.consume_equipped_durability(pk_c, k.db)
	check(bool(reel_d.get("ok", false)) and pk_c.equipped_slot == rod_slot_d and bool(dur_chk_r3.get("ok", false)) and String(dur_chk_r3.get("item_id", "")) == "tool_flimsy_rod", "R3-P2-03 reel_in settles with rod still equipped (no unequip bypass)", [reel_d, pk_c.equipped_slot, dur_chk_r3])
	# Resting also blocks equip & unequip
	bd_c.mode = "rest"
	k._on_partner_pocket_action(cid3, pk_c, wl_c, "unequip", rod_slot_d, {})
	check(pk_c.equipped_slot == rod_slot_d, "R3-P2-03 resting pocket unequip blocked")
	k._on_partner_pocket_action(cid3, pk_c, wl_c, "equip", apple_slot_d, {})
	check(pk_c.equipped_slot == rod_slot_d, "R3-P2-03 resting pocket equip blocked")
	bd_c.mode = "awake"

	# --- R3-P2-04: Player DIY modal (open_diy & _on_diy_craft) blocked while sleeping, swimming, and casting ---
	var po_r3 := k.tile_map.get_plaza_origin()
	var wb_cell := Vector2i(po_r3.x + 4, po_r3.y + 2)
	_set_actor_cell(cid3, wb_cell)
	k.take_player_control(cid3)
	var rods_pre_diy := pk_c.count_item("tool_flimsy_rod")
	# 4a. Sleeping
	bd_c.mode = "sleep"
	bd_c.sleep_at = int(k.clock.get_effective_utc_sec())
	k.ui_root.open_diy(true)
	check(not k.ui_root.is_modal_open("diy_modal"), "R3-P2-04 open_diy refuses sleeping non-hero")
	k._on_diy_craft("diy_flimsy_rod", 1)
	check(pk_c.count_item("tool_flimsy_rod") == rods_pre_diy, "R3-P2-04 _on_diy_craft refuses sleeping non-hero")
	bd_c.mode = "awake"
	bd_c.sleep_at = 0
	# 4b. Swimming
	_set_actor_cell(cid3, entry_c)
	k.enter_water_for(cid3, sea_c)
	for _i in range(40):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	k.ui_root.open_diy(true)
	check(not k.ui_root.is_modal_open("diy_modal"), "R3-P2-04 open_diy refuses swimming non-hero")
	k._on_diy_craft("diy_flimsy_rod", 1)
	check(pk_c.count_item("tool_flimsy_rod") == rods_pre_diy, "R3-P2-04 _on_diy_craft refuses swimming non-hero")
	k.exit_water_for(cid3, entry_c)
	for _i in range(45):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	# 4c. Casting
	_set_actor_cell(cid3, sh_stand)
	k.execute_resident_cast_line(cid3, sh_water, false, "", {}, true)
	check(k.fishing.is_resident_casting(cid3), "R3-P2-04 C casting for DIY cast-guard check")
	k.ui_root.open_diy(true)
	check(not k.ui_root.is_modal_open("diy_modal"), "R3-P2-04 open_diy refuses casting non-hero")
	k._on_diy_craft("diy_flimsy_rod", 1)
	check(pk_c.count_item("tool_flimsy_rod") == rods_pre_diy, "R3-P2-04 _on_diy_craft refuses casting non-hero")
	k.execute_resident_reel_in(cid3)
	# 4d. Hero sleeping also blocked from open_diy & _on_diy_craft
	k.take_player_control("clover")
	k.teleport_player_to_cell(wb_cell)
	k.villagers.life.mode = "sleep"
	k.villagers.life.sleep_at = int(k.clock.get_effective_utc_sec())
	k.ui_root.open_diy(true)
	check(not k.ui_root.is_modal_open("diy_modal"), "R3-P2-04 open_diy refuses sleeping Clover")
	var cl_rods_pre := k.pockets.count_item("tool_flimsy_rod")
	k._on_diy_craft("diy_flimsy_rod", 1)
	check(k.pockets.count_item("tool_flimsy_rod") == cl_rods_pre, "R3-P2-04 _on_diy_craft refuses sleeping Clover")
	k.villagers.life.mode = "awake"
	k.villagers.life.sleep_at = 0
	k.release_player_control()
	gw._execute_method(ag_b, "self.observe", {})
	gw._execute_method(ag_c, "self.observe", {})

	# --- R3-P2-05: Secondary gateway verbs (curate_space, sketch_studio, social_cue) enforce sleep & swim guards for non-hero ---
	var chair_slot_b := _find_slot_with_item(pk_b, "furn_wooden_chair")
	check(chair_slot_b >= 0, "R3-P2-05 B has wooden chair for curate_exhibit test")
	# 5a. Sleeping B & C
	submit(ag_b, "set_rest", {"mode": "sleep"}, "r3_p2_05_b_sleep")
	submit(ag_c, "set_rest", {"mode": "sleep"}, "r3_p2_05_c_sleep")
	check(bd_b.mode == "sleep" and bd_c.mode == "sleep", "R3-P2-05 B and C asleep")
	var sl_cur_place := submit(ag_b, "curate_space", {"op": "curate_exhibit", "payload": {"slot_id": "exhibit_plinth_1", "action": "place", "source": "villager_inv", "slot": chair_slot_b, "title": "梦游展品"}}, "r3_p2_05_sl_cur_place")
	var sl_cur_adm := submit(ag_c, "curate_space", {"op": "admire_exhibit", "payload": {"slot_id": "exhibit_plinth_1"}}, "r3_p2_05_sl_cur_adm")
	var sl_sk_com := submit(ag_b, "sketch_studio", {"op": "comment", "sketch_id": "sk_r3_dummy", "note": "睡梦批注"}, "r3_p2_05_sl_sk_com")
	var sl_sk_rev := submit(ag_b, "sketch_studio", {"op": "revise", "sketch_id": "sk_r3_dummy", "note": "睡梦修订", "delta": {}}, "r3_p2_05_sl_sk_rev")
	var sl_sk_ins := submit(ag_b, "sketch_studio", {"op": "inspect"}, "r3_p2_05_sl_sk_ins")
	var sl_sc_show := submit(ag_c, "social_cue", {"op": "show", "ref_uid": "woodcraft"}, "r3_p2_05_sl_sc_show")
	var sl_sc_inv := submit(ag_c, "social_cue", {"op": "invite", "ref_uid": "woodcraft"}, "r3_p2_05_sl_sc_inv")
	var sl_sc_resp := submit(ag_b, "social_cue", {"op": "respond", "ref_uid": "woodcraft", "accept": true}, "r3_p2_05_sl_sc_resp")
	check(not bool(sl_cur_place.get("ok", true)) and String(sl_cur_place.get("reason", "")) == "sleeping", "R3-P2-05 sleeping B blocked on curate_space(curate_exhibit)", sl_cur_place)
	check(not bool(sl_cur_adm.get("ok", true)) and String(sl_cur_adm.get("reason", "")) == "sleeping", "R3-P2-05 sleeping C blocked on curate_space(admire_exhibit)", sl_cur_adm)
	check(not bool(sl_sk_com.get("ok", true)) and String(sl_sk_com.get("reason", "")) == "sleeping", "R3-P2-05 sleeping B blocked on sketch_studio(comment)", sl_sk_com)
	check(not bool(sl_sk_rev.get("ok", true)) and String(sl_sk_rev.get("reason", "")) == "sleeping", "R3-P2-05 sleeping B blocked on sketch_studio(revise)", sl_sk_rev)
	check(bool(sl_sk_ins.get("ok", false)), "R3-P2-05 read-only sketch_studio(inspect) stays allowed while sleeping", sl_sk_ins)
	check(not bool(sl_sc_show.get("ok", true)) and String(sl_sc_show.get("reason", "")) == "sleeping", "R3-P2-05 sleeping C blocked on social_cue(show)", sl_sc_show)
	check(not bool(sl_sc_inv.get("ok", true)) and String(sl_sc_inv.get("reason", "")) == "sleeping", "R3-P2-05 sleeping C blocked on social_cue(invite)", sl_sc_inv)
	check(not bool(sl_sc_resp.get("ok", true)) and String(sl_sc_resp.get("reason", "")) == "sleeping", "R3-P2-05 sleeping B blocked on social_cue(respond)", sl_sc_resp)

	# 5b. Wake B & C, place exhibit while awake, then test swimming blocks curate_space(reclaim/admire), sketch_studio(comment/revise), social_cue(show/invite/respond)
	submit(ag_b, "set_rest", {"mode": "awake"}, "r3_p2_05_b_wake")
	submit(ag_c, "set_rest", {"mode": "awake"}, "r3_p2_05_c_wake")
	var ok_cur_place := submit(ag_b, "curate_space", {"op": "curate_exhibit", "payload": {"slot_id": "exhibit_plinth_1", "action": "place", "source": "villager_inv", "slot": chair_slot_b, "title": "清醒展品"}}, "r3_p2_05_ok_place")
	check(bool(ok_cur_place.get("ok", false)), "R3-P2-05 awake B can curate_exhibit normally", ok_cur_place)
	_set_actor_cell("starter_uchi", entry_b)
	_set_actor_cell(cid3, entry_c)
	k.enter_water_for("starter_uchi", sea_b)
	k.enter_water_for(cid3, sea_c)
	for _i in range(40):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	check(k.is_resident_swimming("starter_uchi") and k.is_resident_swimming(cid3), "R3-P2-05 B and C swimming for swim-guard check")
	var sw_cur_rec := submit(ag_b, "curate_space", {"op": "curate_exhibit", "payload": {"slot_id": "exhibit_plinth_1", "action": "reclaim"}}, "r3_p2_05_sw_cur_rec")
	var sw_cur_adm := submit(ag_c, "curate_space", {"op": "admire_exhibit", "payload": {"slot_id": "exhibit_plinth_1"}}, "r3_p2_05_sw_cur_adm")
	var sw_sk_com := submit(ag_b, "sketch_studio", {"op": "comment", "sketch_id": "sk_r3_dummy", "note": "水中批注"}, "r3_p2_05_sw_sk_com")
	var sw_sk_rev := submit(ag_b, "sketch_studio", {"op": "revise", "sketch_id": "sk_r3_dummy", "note": "水中修订", "delta": {}}, "r3_p2_05_sw_sk_rev")
	var sw_sc_show := submit(ag_c, "social_cue", {"op": "show", "ref_uid": "woodcraft"}, "r3_p2_05_sw_sc_show")
	var sw_sc_inv := submit(ag_c, "social_cue", {"op": "invite", "ref_uid": "woodcraft"}, "r3_p2_05_sw_sc_inv")
	var sw_sc_resp := submit(ag_b, "social_cue", {"op": "respond", "ref_uid": "woodcraft", "accept": true}, "r3_p2_05_sw_sc_resp")
	check(not bool(sw_cur_rec.get("ok", true)) and String(sw_cur_rec.get("reason", "")) == "in_water", "R3-P2-05 swimming B blocked on curate_space(reclaim)", sw_cur_rec)
	check(not bool(sw_cur_adm.get("ok", true)) and String(sw_cur_adm.get("reason", "")) == "in_water", "R3-P2-05 swimming C blocked on curate_space(admire_exhibit)", sw_cur_adm)
	check(not bool(sw_sk_com.get("ok", true)) and String(sw_sk_com.get("reason", "")) == "in_water", "R3-P2-05 swimming B blocked on sketch_studio(comment)", sw_sk_com)
	check(not bool(sw_sk_rev.get("ok", true)) and String(sw_sk_rev.get("reason", "")) == "in_water", "R3-P2-05 swimming B blocked on sketch_studio(revise)", sw_sk_rev)
	check(not bool(sw_sc_show.get("ok", true)) and String(sw_sc_show.get("reason", "")) == "in_water", "R3-P2-05 swimming C blocked on social_cue(show)", sw_sc_show)
	check(not bool(sw_sc_inv.get("ok", true)) and String(sw_sc_inv.get("reason", "")) == "in_water", "R3-P2-05 swimming C blocked on social_cue(invite)", sw_sc_inv)
	check(not bool(sw_sc_resp.get("ok", true)) and String(sw_sc_resp.get("reason", "")) == "in_water", "R3-P2-05 swimming B blocked on social_cue(respond)", sw_sc_resp)
	k.exit_water_for("starter_uchi", entry_b)
	k.exit_water_for(cid3, entry_c)
	for _i in range(45):
		k.tick_non_hero_swim_states(0.05, k.tile_map)

	# --- R3-P2-06: is_ungiftable_item_id links db.is_key_item() -> blocks communicator_part & ALL key items across give_gift, _exec_gift, _is_partner_displayable_gift ---
	check(k.db.is_key_item("communicator_part"), "R3-P2-06 db.is_key_item('communicator_part') is true")
	check(IsleVillagersRef.is_ungiftable_item_id("communicator_part", k.db), "R3-P2-06 is_ungiftable_item_id('communicator_part', db) is true")
	check(not IsleVillagersRef._is_partner_displayable_gift("communicator_part", {}, k.db), "R3-P2-06 _is_partner_displayable_gift rejects communicator_part with db")
	var leaked_keys: Array[String] = []
	for db_iid_v in k.db.items.keys():
		var db_iid := String(db_iid_v)
		if k.db.is_key_item(db_iid) and not IsleVillagersRef.is_ungiftable_item_id(db_iid, k.db):
			leaked_keys.append(db_iid)
	check(leaked_keys.is_empty(), "R3-P2-06 ZERO db.is_key_item() items leak past is_ungiftable_item_id(iid, db)", leaked_keys)
	k.session.commit_op("system", "r3_p2_06_seed_comm", func() -> Dictionary:
		k.pockets.add_item("communicator_part", 1)
		pk_c.add_item("communicator_part", 1)
		return {"ok": true}
	)
	var ag_a := login("clover", 1103)
	gw._execute_method(ag_a, "self.observe", {})
	var comm_slot_cl := _find_slot_with_item(k.pockets, "communicator_part")
	var ui_comm := k.villagers.give_gift(cid3, comm_slot_cl, false, k.clock.get_current_day_key(), k.pockets, k.wallet, k.db, k.onboarding.native_fruit, k.session.world_seed, k.mailbox, k.nook_miles, pk_c)
	var gw_cl_comm := submit(ag_a, "gift", {"target": cid3, "item_id": "communicator_part"}, "r3_p2_06_cl_gift_comm")
	var gw_c_comm := submit(ag_c, "gift_player", {"item_id": "communicator_part"}, "r3_p2_06_c_gift_comm")
	check(not bool(ui_comm.get("ok", true)) and String(ui_comm.get("reason", "")) == "ungiftable_item", "R3-P2-06 IsleVillagers.give_gift blocks communicator_part", ui_comm)
	check(not bool(gw_cl_comm.get("ok", true)) and String(gw_cl_comm.get("reason", "")) == "ungiftable_item", "R3-P2-06 gateway Clover gift blocks communicator_part", gw_cl_comm)
	check(not bool(gw_c_comm.get("ok", true)) and String(gw_c_comm.get("reason", "")) == "ungiftable_item", "R3-P2-06 gateway C gift_player blocks communicator_part", gw_c_comm)
	check(k.pockets.count_item("communicator_part") == 1 and pk_c.count_item("communicator_part") == 1, "R3-P2-06 communicator_part quantities remain unchanged on both sides")

	# --- R4-P2-01: Sequential distant swimmer sea-creature spawn recovery when pool is full (MAX_ACTIVE_SHADOWS = 5) ---
	# Case 1: Clover indoors, B enters sea_b first and fills all 5 shadows -> C enters distant sea_c (>20 tiles) without clearing pool -> C still gets >=1 nearby shadow!
	if k.is_interior_active():
		k.exit_interior()
	k.diving.active_spawns.clear()
	k.enter_player_home("main")
	check(k.is_interior_active(), "R4-P2-01 Clover enters home:player")
	_set_actor_cell("starter_uchi", entry_b)
	_set_actor_cell(cid3, entry_c)
	k.enter_water_for("starter_uchi", sea_b)
	for _i in range(240):
		k._process(1.0 / 30.0)
	check(k.diving.active_spawns.size() >= 5, "R4-P2-01 B fills ocean spawn pool to cap (%d)" % k.diving.active_spawns.size())
	k.enter_water_for(cid3, sea_c)
	for _i in range(240):
		k._process(1.0 / 30.0)
	var r4_c_near_in := 0
	for sid_v in k.diving.active_spawns.keys():
		var sd_i := k.diving.active_spawns[sid_v] as Dictionary
		var sc_i: Vector2i = sd_i.get("cell", Vector2i(-99, -99)) as Vector2i
		if Vector2(sc_i - sea_c).length() <= 15.0:
			r4_c_near_in += 1
	check(r4_c_near_in >= 1, "R4-P2-01 sequential distant indoor-Clover swimmer C gets >=1 shadow without pool clear (got %d)" % r4_c_near_in)
	k.exit_water_for("starter_uchi", entry_b)
	k.exit_water_for(cid3, entry_c)
	for _i in range(45):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	k.exit_interior()
	# Case 2: Clover outdoors on entry_b holds full 5-shadow pool near sea_b -> C enters distant sea_c -> C evicts 1 far shadow & gets >=1 nearby shadow!
	k.diving.active_spawns.clear()
	k.teleport_player_to_cell(entry_b)
	_set_actor_cell("starter_uchi", entry_b)
	k.enter_water_for("starter_uchi", sea_b)
	for _i in range(240):
		k._process(1.0 / 30.0)
	k.exit_water_for("starter_uchi", entry_b)
	for _i in range(45):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	check(k.diving.active_spawns.size() >= 5, "R4-P2-01 outdoor Clover holds full ocean spawn pool at cap (%d)" % k.diving.active_spawns.size())
	_set_actor_cell(cid3, entry_c)
	k.enter_water_for(cid3, sea_c)
	for _i in range(240):
		k._process(1.0 / 30.0)
	var r4_c_near_out := 0
	for sid_v in k.diving.active_spawns.keys():
		var sd_o := k.diving.active_spawns[sid_v] as Dictionary
		var sc_o: Vector2i = sd_o.get("cell", Vector2i(-99, -99)) as Vector2i
		if Vector2(sc_o - sea_c).length() <= 15.0:
			r4_c_near_out += 1
	check(r4_c_near_out >= 1, "R4-P2-01 distant swimmer C gets >=1 shadow while outdoor Clover holds full pool (got %d)" % r4_c_near_out)

	# --- R5-P2-01: 3-anchor full-pool eviction picks richest peer anchor (no thrashing between 2 distant swimmers) ---
	var r5_anchors: Array[Vector2i] = []
	for s_cand_v in k.sea_field._sea_to_exit.keys():
		var sc_cand: Vector2i = s_cand_v as Vector2i
		var far_enough := true
		for ex_a in r5_anchors:
			if Vector2(sc_cand - ex_a).length() < 24.0:
				far_enough = false
				break
		if far_enough:
			r5_anchors.append(sc_cand)
			if r5_anchors.size() >= 3:
				break
	check(r5_anchors.size() == 3, "R5-P2-01 found 3 distant swimmable anchors (>=24 tiles apart)")
	if r5_anchors.size() == 3:
		k.diving.active_spawns.clear()
		var r5_dk := maxi(k.clock.get_current_day_key(), k.clock.high_water_day_key)
		var r5_dt := k.clock.get_datetime()
		var r5_mo := int(r5_dt.get("month", 6))
		var r5_hr := int(r5_dt.get("hour", 10))
		var r5_scope := k._diving_caught_scope()
		for _t in range(6):
			k.diving.refresh_nearby_spawns(r5_anchors[0], k.sea_field, k.db, k.session.world_seed, r5_dk, k.clock.hemisphere, r5_mo, r5_hr, r5_anchors[0], r5_scope, r5_anchors)
		check(k.diving.active_spawns.size() == 5, "R5-P2-01 anchor 0 fills pool to 5 (got %d)" % k.diving.active_spawns.size())
		# Two rounds across all 3 anchors must give >=1 shadow to EVERY anchor and then stabilize with 0 thrashing!
		for _rd in range(2):
			for ra in r5_anchors:
				k.diving.refresh_nearby_spawns(ra, k.sea_field, k.db, k.session.world_seed, r5_dk, k.clock.hemisphere, r5_mo, r5_hr, r5_anchors[0], r5_scope, r5_anchors)
		var r5_counts := [0, 0, 0]
		for sid_v in k.diving.active_spawns.keys():
			var sc_r5: Vector2i = (k.diving.active_spawns[sid_v] as Dictionary).get("cell", Vector2i(-99, -99)) as Vector2i
			for ai in range(3):
				if Vector2(sc_r5 - r5_anchors[ai]).length() <= 15.0:
					r5_counts[ai] += 1
		check(r5_counts[0] >= 1 and r5_counts[1] >= 1 and r5_counts[2] >= 1, "R5-P2-01 all 3 distant anchors hold >=1 shadow concurrently", r5_counts)
		var r5_keys_before := k.diving.active_spawns.keys()
		r5_keys_before.sort()
		for _st in range(6):
			for ra in r5_anchors:
				k.diving.refresh_nearby_spawns(ra, k.sea_field, k.db, k.session.world_seed, r5_dk, k.clock.hemisphere, r5_mo, r5_hr, r5_anchors[0], r5_scope, r5_anchors)
		var r5_keys_after := k.diving.active_spawns.keys()
		r5_keys_after.sort()
		check(r5_keys_before == r5_keys_after, "R5-P2-01 3-anchor shadow pool stays 100% stable (zero eviction thrashing)", [r5_keys_before, r5_keys_after])

	# --- R4-P2-02: _exec_tabletop guards non-hero swimming & sleeping on write/open ops while keeping read-only & leave_table open ---
	var r4_sw_list := submit(ag_c, "tabletop", {"op": "list_boxes"}, "r4_p2_02_sw_list")
	var r4_sw_open := submit(ag_c, "tabletop", {"op": "open_table", "box_id": "box_tidebridge_v1"}, "r4_p2_02_sw_open")
	var r4_sw_crud := submit(ag_c, "tabletop", {"op": "create_box", "box": {}}, "r4_p2_02_sw_crud")
	check(bool(r4_sw_list.get("ok", false)), "R4-P2-02 swimming C can still read tabletop list_boxes", r4_sw_list)
	check(not bool(r4_sw_open.get("ok", true)) and String(r4_sw_open.get("reason", "")) == "in_water", "R4-P2-02 swimming C blocked on tabletop open_table", r4_sw_open)
	check(not bool(r4_sw_crud.get("ok", true)) and String(r4_sw_crud.get("reason", "")) == "in_water", "R4-P2-02 swimming C blocked on tabletop create_box", r4_sw_crud)
	k.exit_water_for(cid3, entry_c)
	for _i in range(45):
		k.tick_non_hero_swim_states(0.05, k.tile_map)
	k.get_resident_body(cid3).mode = "sleep"
	var r4_sl_list := submit(ag_c, "tabletop", {"op": "list_boxes"}, "r4_p2_02_sl_list")
	var r4_sl_open := submit(ag_c, "tabletop", {"op": "open_table", "box_id": "box_tidebridge_v1"}, "r4_p2_02_sl_open")
	var r4_sl_crud := submit(ag_c, "tabletop", {"op": "create_box", "box": {}}, "r4_p2_02_sl_crud")
	check(bool(r4_sl_list.get("ok", false)), "R4-P2-02 sleeping C can still read tabletop list_boxes", r4_sl_list)
	check(not bool(r4_sl_open.get("ok", true)) and String(r4_sl_open.get("reason", "")) == "sleeping", "R4-P2-02 sleeping C blocked on tabletop open_table", r4_sl_open)
	check(not bool(r4_sl_crud.get("ok", true)) and String(r4_sl_crud.get("reason", "")) == "sleeping", "R4-P2-02 sleeping C blocked on tabletop create_box", r4_sl_crud)
	k.wake_resident(cid3, "test")

	gw._handle_release(ag_a, "clover", {"lease_id": ag_a.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_b, "starter_uchi", {"lease_id": ag_b.lease_id}, Time.get_ticks_msec())
	gw._handle_release(ag_c, cid3, {"lease_id": ag_c.lease_id}, Time.get_ticks_msec())
