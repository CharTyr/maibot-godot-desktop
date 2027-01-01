extends SceneTree
## End-to-End Automated Verification Suite for MaiValley Homestead Save System:
##   1. Startup Save Selection (`--isle-save-select`) & canceling Boarding Pass Step 0 without orphan draft slots.
##   2. Multi-slot creation (Island + Lake), clothed 3D voxel portrait rendering differentiation, metadata accuracy,
##      and live 3D vista biome morphing behind Save Selection cards.
##   3. Manual Save (`manual_save_now`), Auto-Save HUD whisper indicator, `last_active_slot` persistence,
##      Day-1 HUD `_saves_btn` + NookPhone `"saves"` App unlock.
##   4. Hot slot switching via full `MainValleyV3` host (`sub_viewport` node leak check + Resident Gateway TCP port release/re-bind)
##      and verification that reload spawn follows existing MaiValley spawn rules.
##   5. Two-step inline delete confirmation (preventing active-slot self-deletion and single-click misclick deletion).
##   6. Corrupt primary + valid `.bak`: zero-overwrite forensic preservation + one-click writable recovery promotion
##      (both from Startup Save Selection and In-Game read-only recovery session).
##   7. Portable `.mvsave.json` bundle export & cross-store import including custom 3D UGC sidecar blueprints (`ugc/<sha256>.json`),
##      plus checksum tamper rejection (both outer bundle checksum and inner UGC SHA-256 hash).
##   8. Tri-resolution layout audit (`660x414`, `640x360`, `800x500`, `540x360`) across startup, ingame, delete-confirm & import subviews.

const MainValleyV3Script = preload("res://scripts/main_valley_v3.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IsleNookPhoneScript = preload("res://scripts/isle/ui/isle_nook_phone.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_root: String = ""
var _tmp_import_root: String = ""


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


static func _count_world_roots(sub_vp: SubViewport) -> int:
	if sub_vp == null:
		return 0
	var cnt := 0
	for ch in sub_vp.get_children():
		if ch is Node3D and (String(ch.name).begins_with("IsleWorldRoot") or ch.find_child("IsleOutdoorRoot", true, false) != null):
			cnt += 1
	return cnt


func _click_settings_return(settings: IsleSettingsModal) -> void:
	var point: Vector2 = settings.get_global_transform_with_canvas() * settings._return_rect.get_center()
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = point
		click.global_position = point
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		settings.get_viewport().push_input(click, true)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	var stamp := "%d_%d" % [int(Time.get_unix_time_from_system()), int(Time.get_ticks_usec() % 100000)]
	_tmp_root = OS.get_user_data_dir().path_join("mv_save_sys_%s" % stamp)
	_tmp_import_root = OS.get_user_data_dir().path_join("mv_save_imp_%s" % stamp)
	DirAccess.make_dir_recursive_absolute(_tmp_root)
	DirAccess.make_dir_recursive_absolute(_tmp_import_root)

	var test_port := 29480 + int(Time.get_ticks_usec() % 400)
	var game := MainValleyV3Script.new()
	game.name = "MainValleySaveTestHost"
	game._isle_custom_save_root = _tmp_root
	root.add_child(game)
	await process_frame

	# Configure isolated save root + dedicated loopback TCP port on host
	game._isle_base_args = PackedStringArray(["--resident-port=%d" % test_port, "--isle-sim-utc=1781488800"])
	var boot0: Dictionary = game.open_isle_startup_save_select("", _tmp_root)
	await process_frame

	var k: IsleKernelScript = game.isle_kernel as IsleKernelScript
	_assert(bool(boot0.get("ok", false)) and bool(boot0.get("startup_save_select", false)), "1.1 Startup save select boots cleanly", boot0)
	_assert(k != null and k._startup_select_mode and k.ui_root.save_manager_modal.is_open and k.ui_root.save_manager_modal.mode == "startup", "1.2 SaveManagerModal opens in startup mode")
	var empty_cnt_0 := 0
	for sl0 in k.ui_root.save_manager_modal.slots:
		if not bool((sl0 as Dictionary).get("exists", true)):
			empty_cnt_0 += 1
	_assert(k.ui_root.save_manager_modal.slots.size() == 3 and empty_cnt_0 == 3, "1.3 Empty save root lists 3 fixed empty slots", k.ui_root.save_manager_modal.slots.size())
	_assert(not k.resident_gateway.is_listening, "1.4 Resident Gateway TCP does not bind during startup save select screen")

	# Reject a structurally incomplete save and keep the selector usable.
	var broken := k.session.export_world_dict()
	broken.modules.erase("onboarding")
	_assert(k.save_store.save_slot_atomic("slot_2", broken, 1, 0).ok, "Seed missing-module slot")
	var prompt: IsleSaveManagerModal = k.ui_root.save_manager_modal
	prompt.refresh_slots("slot_2")
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	k.ui_root.ui_sub_viewport.push_input(enter, true)
	_assert(k.is_inside_tree() and prompt._slot_transition_pending, "Enter captures the slot without tearing down the dispatching viewport")
	prompt._activate_hit("card_0")
	await process_frame
	k = game.isle_kernel as IsleKernelScript
	prompt = k.ui_root.save_manager_modal
	_assert(k._startup_select_mode and prompt.is_open and prompt._feedback_is_error and "corrupt_missing_module" in prompt._feedback_text and "onboarding" in prompt._feedback_text, "Failed switch returns to a working selector with module diagnostics", prompt._feedback_text)
	_assert(not k.save_store.slot_exists("slot_1") and k.save_store.slot_exists("slot_2"), "Second click is ignored and the broken slot remains intact")
	_assert(k.save_store.delete_slot("slot_2").ok, "Remove fixture")
	prompt.refresh_slots("slot_1")
	prompt._activate_hit("card_2")
	prompt.open_startup("slot_1")
	await process_frame
	_assert(game.isle_kernel == k and not k.save_store.slot_exists("slot_3"), "Reopening cancels a queued slot request")

	# 1.5 Create new slot -> Boarding Pass Step 0 -> Cancel back to save select cleans up draft slot!
	var create_draft: Dictionary = k.request_create_new_slot()
	await process_frame
	k = game.isle_kernel as IsleKernelScript
	var draft_slot := String(k.session.slot_name)
	_assert(bool(create_draft.get("ok", false)) and k.onboarding.phase == "checkin" and k.ui_root.onboarding_ui.visible and k.ui_root.onboarding_ui.can_return_to_saves, "1.5 New homestead opens Boarding Pass Step 0 with return-to-saves enabled", draft_slot)
	k.ui_root.onboarding_ui._on_back()
	await process_frame
	k = game.isle_kernel as IsleKernelScript
	_assert(k._startup_select_mode and k.save_store.list_slots().is_empty(), "1.6 Returning from Boarding Pass Step 0 discards unstarted checkin draft slot cleanly")

	# 2. Create Slot A (Island homestead: 小满 · 海风岛)
	k.request_create_new_slot()
	await process_frame
	k = game.isle_kernel as IsleKernelScript
	var slot_a := String(k.session.slot_name)
	_assert(k.resident_gateway.is_listening and k.resident_gateway.active_port == test_port, "2.1 Entering real slot binds Resident Gateway TCP port", k.resident_gateway.active_port)
	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("小满", "clover", "north", 0)
	k.ui_root.dialogue.close_dialogue()
	_assert((not k.ui_root.hud._saves_btn.visible) and k.ui_root.nook_phone._is_app_unlocked("saves"), "2.2 Top-left Save button moved into NookPhone handheld menu and unlocked")

	# Give 小满 distinct funds, island name, and hoodie outfit
	var mod_a := k.session.commit_op("player", "setup_slot_a", func() -> Dictionary:
		k.onboarding.island_name = "海风岛"
		k.tile_map.island_name = "海风岛"
		k.wallet.add_pocket_bells(4500, false)
		k.closet.bootstrap_from_recipe(k._get_player_base_recipe())
		k.closet.grant_garment("hoodie_casual", 2)
		k.closet.equip_garment("outfit", "hoodie_casual", 2)
		return {"ok": true}
	)
	_assert(bool(mod_a.get("ok", false)), "2.3 Slot A setup transaction commits")
	_assert(k.ui_root.hud.is_autosave_visible() and k.ui_root.hud._autosave_label == "已自动保存", "2.4 Gameplay transaction triggers HUD auto-save whisper indicator")

	# Test Manual Save on Slot A
	var gen_before_ms := int(k.session.save_generation)
	var ms_res: Dictionary = k.manual_save_now()
	_assert(bool(ms_res.get("ok", false)) and int(k.session.save_generation) == gen_before_ms + 1, "2.5 manual_save_now increments save_generation and writes verified checkpoint")
	_assert(k.ui_root.hud._autosave_label == "已手动保存", "2.6 Manual save updates HUD indicator to 已手动保存")

	# 3. Create Slot B (Lake homestead: 阿麦 · 松影湖 + custom AI 3D UGC item!)
	k.open_save_manager()
	_assert(k.ui_root.save_manager_modal.is_open and k.ui_root.save_manager_modal.mode == "ingame", "3.1 In-game Save Manager opens cleanly")
	k.save_store._test_fail_before_rename = true
	k.ui_root.save_manager_modal._activate_hit("card_2")
	await process_frame
	_assert(game.isle_kernel == k and not k.save_store.slot_exists("slot_3") and "tmp_verify_failed" in k.ui_root.save_manager_modal._feedback_text, "A failed manual save blocks switching even when no deferred writes are pending")
	k.save_store._test_fail_before_rename = false
	k.ui_root.save_manager_modal._activate_hit("card_2")
	k.ui_root.save_manager_modal._activate_hit("card_1")
	await process_frame
	k = game.isle_kernel as IsleKernelScript
	var slot_b := String(k.session.slot_name)
	_assert(slot_b == "slot_3" and _count_world_roots(game.sub_viewport) == 1, "3.2 Creating Slot B tears down old IsleWorldRoot with zero sub_viewport leak")
	_assert(k.resident_gateway.is_listening and k.resident_gateway.active_port == test_port, "3.3 New kernel re-binds same Resident Gateway TCP port cleanly after hot switch")

	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("阿麦", "clover", "north", 2)
	k.ui_root.dialogue.close_dialogue()

	# Craft & persist a real 3D UGC item blueprint in Slot B
	var ugc_args := {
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
				{"pos": [0.0, 1.02, 0.0], "color": "#FFE4B5", "energy": 0.45, "range": 3.2},
			],
		},
	}
	var val_ugc := IsleUgcValidatorScript.validate(game.catalog, ugc_args)
	_assert(bool(val_ugc.get("ok", false)), "3.4 Custom 3D UGC blueprint validates", val_ugc)
	var bp_hash := String(val_ugc.get("bp_hash", ""))
	var ugc_item_id := String(val_ugc.get("item_id", ""))
	var sf_ugc := k.ugc_registry.write_blueprint_side_file(bp_hash, val_ugc["bp"] as Dictionary)
	_assert(bool(sf_ugc.get("ok", false)), "3.5 UGC sidecar blob written to slot_b/ugc/", sf_ugc)

	var mod_b_ugc: Dictionary = k.session.commit_op("player", "register_slot_b_ugc", func() -> Dictionary:
		return k.ugc_registry.register_validated_creation(val_ugc, "clover", k.clock.get_current_day_key())
	)
	_assert(bool(mod_b_ugc.get("ok", false)), "3.5b UGC item definition commits", mod_b_ugc)
	k.ugc_registry.publish_runtime_item(ugc_item_id)

	var mod_b: Dictionary = k.session.commit_op("player", "setup_slot_b", func() -> Dictionary:
		k.onboarding.island_name = "松影湖"
		k.tile_map.island_name = "松影湖"
		k.onboarding.phone_unlocked = true
		k.wallet.add_pocket_bells(9800, false)
		k.wallet.abd_bells = 3000
		k.closet.bootstrap_from_recipe(k._get_player_base_recipe())
		k.closet.grant_garment("coat_post", 5)
		k.closet.equip_garment("outfit", "coat_post", 5)
		return k.pockets.add_item(ugc_item_id, 1)
	)
	_assert(bool(mod_b.get("ok", false)), "3.6 Slot B setup + UGC item pocket grant commits", mod_b)

	# Verify NookPhone 'saves' app is unlocked & launches Save Manager
	k.ui_root.nook_phone.open_phone()
	var saves_app_idx := -1
	for ai in range(IsleNookPhoneScript.APPS.size()):
		if String((IsleNookPhoneScript.APPS[ai] as Dictionary).get("id", "")) == "saves":
			saves_app_idx = ai
			break
	_assert(saves_app_idx >= 0 and k.ui_root.nook_phone._is_app_unlocked("saves"), "3.7 NookPhone exposes unlocked 'saves' app on Page 2")
	k.ui_root.nook_phone._launch_idx(saves_app_idx)
	_assert(k.ui_root.save_manager_modal.is_open and k.ui_root.save_manager_modal.active_slot_id == slot_b, "3.8 Launching 'saves' from NookPhone opens Save Manager on active slot")

	# 4. Return to Startup Save Selection & verify 3D portraits, metadata, and live biome preview morphing
	k.ui_root.open_settings()
	await process_frame
	var settings: IsleSettingsModal = k.ui_root.settings_modal
	k.session.commit_unknown_locked = true
	_click_settings_return(settings)
	_assert(k.is_inside_tree() and settings._return_pending, "Settings defers the return until after input dispatch")
	await process_frame
	_assert(game.isle_kernel == k and settings.is_open and not settings._return_pending and settings._return_error == "进度未保存", "A blocked save keeps settings open and allows retry")
	k.session.commit_unknown_locked = false
	k.save_store._test_fail_before_rename = true
	_click_settings_return(settings)
	_assert(settings._return_pending and settings._return_error.is_empty(), "Retry clears the previous save warning")
	await process_frame
	_assert(game.isle_kernel == k and settings.is_open and not settings._return_pending and settings._return_error == "进度未保存", "Failed writes prevent leaving the active game via settings")
	k.save_store._test_fail_before_rename = false
	settings.set_active_tab(1)
	_click_settings_return(settings)
	_click_settings_return(settings)
	await process_frame
	k = game.isle_kernel as IsleKernelScript
	var sm: IsleSaveManagerModal = k.ui_root.save_manager_modal
	_assert(k._startup_select_mode and sm.get_selected_slot_id() == slot_b, "Settings returns from the companion tab with the current slot selected")
	var occupied_4: Array[Dictionary] = []
	for sl4 in sm.slots:
		if bool((sl4 as Dictionary).get("exists", false)):
			occupied_4.append(sl4 as Dictionary)
	_assert(k._startup_select_mode and sm.is_open and sm.slots.size() == 3 and occupied_4.size() == 2, "4.1 Returning to Startup Save Selection lists 3 fixed slots (2 occupied, 1 empty)", [sm.slots.size(), occupied_4.size()])
	var s_a: Dictionary = {}
	var s_b: Dictionary = {}
	for sl4 in occupied_4:
		if String(sl4.get("slot_id", "")) == slot_a:
			s_a = sl4
		elif String(sl4.get("slot_id", "")) == slot_b:
			s_b = sl4
	_assert(String(s_b.get("slot_id", "")) == slot_b and bool(s_b.get("is_last_active", false)), "4.2 Most recently active Slot B is marked is_last_active")
	_assert(bool(s_b.get("is_lake", false)) and int(s_b.get("total_bells", 0)) == 12800 and int(s_b.get("ugc_count", 0)) == 1, "4.3 Slot B card shows Lake biome, 12,800 G total bells, and 1 UGC item", s_b)
	_assert(String(s_a.get("slot_id", "")) == slot_a and not bool(s_a.get("is_lake", true)) and int(s_a.get("total_bells", 0)) == 4500, "4.4 Slot A card shows Island biome and 4,500 G total bells", s_a)

	var port_b: ImageTexture = sm._get_slot_portrait(s_b)
	var port_a: ImageTexture = sm._get_slot_portrait(s_a)
	_assert(port_b != null and port_a != null and port_b.get_image().get_data() != port_a.get_image().get_data(), "4.5 Clothed 3D voxel portraits render distinctly for different slot outfits")

	sm.select_slot_by_id(slot_b)
	_assert(k.tile_map.is_lake(), "4.6 Selecting Lake slot morphs live 3D startup backdrop to Lake vista")
	sm.select_slot_by_id(slot_a)
	_assert(not k.tile_map.is_lake(), "4.7 Selecting Island slot morphs live 3D startup backdrop to Island Harbor vista")

	# 5. Export Bundle (with UGC!), Tamper Rejection & Cross-Machine Import
	sm.select_slot_by_id(slot_b)
	var exp_res: Dictionary = sm.trigger_export_selected()
	var bundle_path := String(exp_res.get("abs_path", ""))
	_assert(bool(exp_res.get("ok", false)) and int(exp_res.get("ugc_count", 0)) == 1 and FileAccess.file_exists(bundle_path), "5.1 Export packages Slot B world + UGC sidecar blueprint into .mvsave.json", exp_res)
	_assert(k.save_store.list_exported_bundles().size() == 1, "5.2 list_exported_bundles discovers exported .mvsave.json")

	# Tamper test 1: Modify world bells without updating checksum
	var raw_bundle := FileAccess.get_file_as_string(bundle_path)
	var tampered_path := "%s/tampered_bells.mvsave.json" % _tmp_import_root
	var ft1 := FileAccess.open(tampered_path, FileAccess.WRITE)
	ft1.store_string(raw_bundle.replace("9800", "999999"))
	ft1.close()
	var imp_store := IsleSaveScript.new(_tmp_import_root)
	var rej1 := imp_store.import_slot_bundle(tampered_path)
	_assert(not bool(rej1.get("ok", true)) and imp_store.list_slots().is_empty(), "5.3 Tampered bundle bells rejected by checksum with zero partial slot created", rej1)

	# Tamper test 2: Corrupt inner UGC blob content while recomputing outer bundle_checksum
	var parsed_b: Dictionary = JSON.parse_string(raw_bundle) as Dictionary
	var pay_t: Dictionary = (parsed_b["payload"] as Dictionary).duplicate(true)
	var blobs_t: Dictionary = (pay_t["ugc_blobs"] as Dictionary).duplicate(true)
	(blobs_t[bp_hash] as Dictionary)["tampered_extra"] = true
	pay_t["ugc_blobs"] = blobs_t
	parsed_b["payload"] = pay_t
	parsed_b["bundle_checksum"] = IsleSaveScript.canonical_checksum(pay_t)
	var tampered_ugc_path := "%s/tampered_ugc.mvsave.json" % _tmp_import_root
	var ft2 := FileAccess.open(tampered_ugc_path, FileAccess.WRITE)
	ft2.store_string(JSON.stringify(parsed_b))
	ft2.close()
	var rej2 := imp_store.import_slot_bundle(tampered_ugc_path)
	_assert(not bool(rej2.get("ok", true)) and String(rej2.get("reason", "")) == "ugc_blob_hash_mismatch" and imp_store.list_slots().is_empty(), "5.4 Tampered UGC sidecar blob rejected by SHA-256 verification", rej2)

	# Valid import into separate store + boot full kernel on imported slot!
	var imp_ok := imp_store.import_slot_bundle(bundle_path)
	var imp_slot := String(imp_ok.get("slot_id", ""))
	_assert(bool(imp_ok.get("ok", false)) and not imp_slot.is_empty() and bool(imp_store.read_blob_verified(imp_slot, bp_hash).get("ok", false)), "5.5 Valid bundle imports into fresh slot with verified UGC blob on disk", imp_ok)

	var k_imp := IsleKernelScript.new()
	root.add_child(k_imp)
	var b_imp := k_imp.boot(null, PackedStringArray(["--isle-slot=%s" % imp_slot, "--no-resident-gateway"]), _tmp_import_root)
	_assert(bool(b_imp.get("ok", false)) and k_imp.onboarding.player_name == "阿麦" and k_imp.onboarding.island_name == "松影湖" and k_imp.tile_map.is_lake() and k_imp.pockets.count_item(ugc_item_id) == 1 and k_imp.db.has_item(ugc_item_id), "5.6 Imported slot boots with player, Lake map, 12,800 G, and live custom 3D UGC item in pocket!")
	k_imp.shutdown_kernel()
	root.remove_child(k_imp)
	k_imp.free()

	# 6. Hot-switch into Slot A, test reload spawn rule & two-step deletion protection
	sm.select_slot_by_id(slot_a)
	sm._activate_hit("primary_cta")
	await process_frame
	k = game.isle_kernel as IsleKernelScript
	_assert(not k._startup_select_mode and k.session.slot_name == slot_a and _count_world_roots(game.sub_viewport) == 1, "6.1 Entering Slot A from Startup Save Selection hot-switches cleanly")
	var expected_spawn: Vector2i = k._get_initial_spawn_cell()
	var actual_cell: Vector2i = k.get_player_cell()
	_assert(actual_cell.distance_to(expected_spawn) <= 1, "6.2 Reload spawn preserves existing front-door/dock spawn rule", [actual_cell, expected_spawn])

	# Walk away, manual save, switch to Slot B and back to Slot A -> confirm outdoor arbitrary position is NOT persisted as spawn
	var moved_c := Vector2i(expected_spawn.x + 3, expected_spawn.y)
	_assert(k.tile_map.in_bounds(moved_c.x, moved_c.y), "6.2b Arbitrary outdoor move cell is in bounds", moved_c)
	if k.tile_map.in_bounds(moved_c.x, moved_c.y):
		k.teleport_player_to_cell(moved_c)
	k.manual_save_now()
	var previous_session: WeakRef = weakref(k.session)
	var previous_map: WeakRef = weakref(k.tile_map)
	game.switch_isle_slot(slot_b, PackedStringArray(), _tmp_root)
	await process_frame
	game.switch_isle_slot(slot_a, PackedStringArray(), _tmp_root)
	await process_frame
	_assert(previous_session.get_ref() == null and previous_map.get_ref() == null, "6.2d Switching slots releases the previous session and map")
	k = game.isle_kernel as IsleKernelScript
	var reloaded_spawn: Vector2i = k._get_initial_spawn_cell()
	var reloaded_cell: Vector2i = k.get_player_cell()
	_assert(reloaded_cell.distance_to(reloaded_spawn) <= 1 and reloaded_cell != moved_c, "6.2c Reloading Slot A restores canonical spawn rather than arbitrary outdoor position", [reloaded_cell, reloaded_spawn, moved_c])
	k.open_save_manager()
	sm = k.ui_root.save_manager_modal
	sm.select_slot_by_id(slot_a)
	_assert(not sm.request_delete_selected(), "6.3 Active live slot refuses self-deletion while in-game")

	# Two-step delete test on an imported third slot in _tmp_root
	var imp_local := sm.trigger_import_path(bundle_path)
	var slot_c := String(imp_local.get("slot_id", ""))
	_assert(bool(imp_local.get("ok", false)) and sm.slots.size() == 3, "6.4 In-game import adds Slot C without clobbering Slot A or B")
	sm.select_slot_by_id(slot_c)
	_assert(sm.request_delete_selected() and sm._confirm_delete_slot == slot_c and k.save_store.slot_exists(slot_c), "6.5 First delete click only arms inline confirmation without deleting files")
	sm.cancel_delete_confirm()
	_assert(sm._confirm_delete_slot.is_empty() and k.save_store.slot_exists(slot_c), "6.6 Cancel disarms delete confirmation safely")
	sm.request_delete_selected()
	var del_r: Dictionary = sm.confirm_delete_selected()
	_assert(bool(del_r.get("ok", false)) and not k.save_store.slot_exists(slot_c) and not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(k.save_store.slot_dir(slot_c))), "6.7 Confirm delete removes Slot C and its UGC directory completely")

	# 7. Corrupt Primary + Valid Backup -> Zero-Overwrite Read-Only Open & One-Click Writable Recovery Promotion!
	var corrupt_bytes := "CORRUPT_PRIMARY_EVIDENCE_DO_NOT_OVERWRITE_{bad_json".to_utf8_buffer()
	var p_slot_b_abs := ProjectSettings.globalize_path(k.save_store.primary_path(slot_b))
	_assert(FileAccess.file_exists(k.save_store.backup_path(slot_b)), "7.1 Slot B has a valid .bak from prior commits")
	var cf := FileAccess.open(p_slot_b_abs, FileAccess.WRITE)
	cf.store_buffer(corrupt_bytes)
	cf.close()

	sm.refresh_slots(slot_b)
	var sb_info := sm.get_selected_slot()
	_assert(String(sb_info.get("status", "")) == "backup_recoverable", "7.2 Save Manager detects corrupt primary with valid backup as backup_recoverable", sb_info)

	# Boot directly into corrupt Slot B -> opens read-only from backup -> one-click recover in-game hot-switches to writable slot!
	game.switch_isle_slot(slot_b, PackedStringArray(), _tmp_root)
	await process_frame
	k = game.isle_kernel as IsleKernelScript
	_assert(k.session.read_only and k.session.recovered_from_backup, "7.3 Corrupt Slot B opens in strict read-only backup preview mode")
	k.open_save_manager()
	sm = k.ui_root.save_manager_modal
	sm.select_slot_by_id(slot_b)
	var rec_cta: Dictionary = sm._primary_cta_spec(sm.get_selected_slot())
	_assert(String(rec_cta.get("action", "")) == "recover", "7.4 Read-only backup slot primary CTA offers one-click recovery", rec_cta)
	sm._activate_hit("primary_cta")
	await process_frame
	k = game.isle_kernel as IsleKernelScript
	var restored_slot := String(k.session.slot_name)
	_assert(restored_slot != slot_b and not k.session.read_only and k.onboarding.island_name == "松影湖" and k.pockets.count_item(ugc_item_id) == 1, "7.5 One-click recovery promotes backup + UGC into new writable slot and hot-switches into it!", restored_slot)
	_assert(FileAccess.get_file_as_bytes(p_slot_b_abs) == corrupt_bytes, "7.6 Corrupted primary file on disk remains 100% untouched (zero overwrite!)")
	var post_rec_write := k.session.commit_op("player", "verify_writable_after_recovery", func() -> Dictionary:
		k.wallet.add_pocket_bells(200, false)
		return {"ok": true}
	)
	_assert(bool(post_rec_write.get("ok", false)), "7.7 Recovered homestead slot accepts new atomic gameplay saves normally")

	# 8. Tri-Resolution Layout Audit across all modes & subviews
	k.open_save_manager()
	sm = k.ui_root.save_manager_modal
	for res_sz: Vector2 in [Vector2(660, 414), Vector2(640, 360), Vector2(800, 500), Vector2(540, 360)]:
		var rtag := "%dx%d" % [int(res_sz.x), int(res_sz.y)]
		sm.size = res_sz
		sm.mode = "ingame"
		sm._sub_mode = "slots"
		sm._confirm_delete_slot = ""
		var a1: Dictionary = sm.get_layout_audit()
		_assert(int(a1.get("overflow", -1)) == 0 and int(a1.get("internal_overlaps", -1)) == 0, "8.1 SaveManager ingame slots layout clean at %s" % rtag, a1)

		sm._confirm_delete_slot = slot_a
		sm.select_slot_by_id(slot_a)
		sm._confirm_delete_slot = slot_a
		var a2: Dictionary = sm.get_layout_audit()
		_assert(int(a2.get("overflow", -1)) == 0 and int(a2.get("internal_overlaps", -1)) == 0, "8.2 SaveManager two-step delete bar clean at %s" % rtag, a2)
		sm._confirm_delete_slot = ""

		sm._sub_mode = "import"
		sm.refresh_bundles()
		var a3: Dictionary = sm.get_layout_audit()
		_assert(int(a3.get("overflow", -1)) == 0 and int(a3.get("internal_overlaps", -1)) == 0, "8.3 SaveManager import subview clean at %s" % rtag, a3)

		sm.mode = "startup"
		sm._sub_mode = "slots"
		var a4: Dictionary = sm.get_layout_audit()
		_assert(int(a4.get("overflow", -1)) == 0 and int(a4.get("internal_overlaps", -1)) == 0, "8.4 SaveManager startup selection layout clean at %s" % rtag, a4)

	sm.mode = "startup"
	sm._sub_mode = "slots"
	sm._compute_layout()
	var mm_ev := InputEventMouseMotion.new()
	mm_ev.position = sm._btn_new_rect.get_center()
	sm._gui_input(mm_ev)
	_assert(sm._kstate.is_hovered("new_slot"), "8.5 SaveManager pointer hover updates KeycapState without errors")

	# 9. Three-Slot Cap, Full-Slot Import/Recovery Guard (Zero Hidden 'default' Write!), Legacy homestead_N Migration, Coalesced Deferred Write & Read-Only Ceiling Light Safety
	# At this point _tmp_root has all 3 slots filled (slot_1 = Slot A, slot_2 = recovered Slot B, slot_3 = corrupt Slot B)!
	_assert(k.save_store.alloc_new_slot_id().is_empty(), "9.1 alloc_new_slot_id returns empty string when all 3 fixed slots are occupied")
	var imp_full := k.save_store.import_slot_bundle(bundle_path)
	_assert(not bool(imp_full.get("ok", true)) and String(imp_full.get("reason", "")) == "slots_full" and not k.save_store.slot_exists("default"), "9.2 Full 3-slot store refuses bundle import cleanly without writing hidden default slot", imp_full)
	var rec_full := k.save_store.recover_slot_from_backup(slot_b)
	_assert(not bool(rec_full.get("ok", true)) and String(rec_full.get("reason", "")) == "slots_full" and not k.save_store.slot_exists("default"), "9.3 Full 3-slot store refuses backup recovery cleanly without writing hidden default slot", rec_full)

	# Coalesced deferred write test: defer_disk_write=true updates in-memory state immediately, defers disk generation bump until flush_pending_save!
	var gen_pre_def := int(k.session.save_generation)
	var def_op := k.session.commit_op("player", "deferred_coalesce_test", func() -> Dictionary:
		k.wallet.add_pocket_bells(50, false)
		return {"ok": true}
	, "", {}, true)
	_assert(bool(def_op.get("ok", false)) and k.session.dirty_unflushed and int(k.session.save_generation) == gen_pre_def, "9.4 Deferred commit_op coalesces disk write without immediate generation bump", [def_op, k.session.save_generation, gen_pre_def])
	var flush_res := k.session.flush_pending_save(false, "manual_flush_test")
	_assert(bool(flush_res.get("ok", false)) and not k.session.dirty_unflushed and int(k.session.save_generation) == gen_pre_def + 1, "9.5 flush_pending_save commits coalesced state atomically to disk", flush_res)

	# Legacy homestead_N migration into slot_1..slot_3
	var leg_root := OS.get_user_data_dir().path_join("mv_save_leg_%s" % stamp)
	DirAccess.make_dir_recursive_absolute(leg_root)
	var leg_store := IsleSaveScript.new(leg_root)
	var src_w: Dictionary = k.save_store.open_slot(slot_a)
	var leg_world: Dictionary = src_w.get("world", {}) as Dictionary
	leg_store.save_slot_atomic("homestead_1", leg_world, 1, 0)
	leg_store.save_slot_atomic("homestead_2", leg_world, 1, 0)
	leg_store.set_last_active_slot("homestead_2")
	var fixed_after := leg_store.list_fixed_slots()
	var s1_occ := bool((fixed_after[0] as Dictionary).get("exists", false))
	var s2_occ := bool((fixed_after[1] as Dictionary).get("exists", false))
	var s3_empty := not bool((fixed_after[2] as Dictionary).get("exists", true))
	_assert(s1_occ and s2_occ and s3_empty and leg_store.get_last_active_slot() == "slot_1" and not leg_store.slot_exists("homestead_1") and not leg_store.slot_exists("homestead_2"), "9.6 Legacy homestead_N directories migrate cleanly into slot_1..slot_3 preserving last_active_slot", [s1_occ, s2_occ, s3_empty, leg_store.get_last_active_slot()])
	_rm_tree(leg_root)

	# Read-only ceiling light toggle MUST NOT mutate room state before commit!
	k.ui_root.close_all_modals(true)
	if k.onboarding.player_tent_cell.x < 0:
		k.onboarding.tent_pending = false
		k.onboarding.player_tent_cell = Vector2i(50, 50)
	var ent_h := k.enter_player_home("main")
	_assert(bool(ent_h.get("ok", false)), "9.6b Enter player home succeeds before read-only ceiling light test", ent_h)
	if bool(ent_h.get("ok", false)):
		var pre_light := k.home.is_ceiling_light_on("main")
		k.session.read_only = true
		k._on_toggle_room_ceiling_light()
		_assert(k.home.is_ceiling_light_on("main") == pre_light, "9.7 Read-only save blocks ceiling light mutation before touching room visuals")
		k.session.read_only = false
		var snapshot := k.session.export_world_dict()
		k.session.mark_dirty(int(Time.get_unix_time_from_system()) - 15)
		k.save_store._test_fail_before_rename = true
		k._on_toggle_room_ceiling_light()
		k.save_store._test_fail_before_rename = false
		_assert(k.session.export_world_dict() == snapshot and k.session.dirty_unflushed, "Failed ceiling-light save restores the complete world and keeps pending edits")
		_assert(k.session.flush_pending_save().ok, "Flush after injected failure")
		k._on_toggle_room_ceiling_light()
		_assert(k.home.is_ceiling_light_on("main") != pre_light, "9.8 Writable save commits ceiling light toggle cleanly")
		k.exit_interior()
	else:
		_assert(false, "Skipped 9.7/9.8 ceiling light assertions because enter_player_home failed", ent_h)

	# Cleanup
	if game.isle_kernel != null and game.isle_kernel.has_method("shutdown_kernel"):
		game.isle_kernel.call("shutdown_kernel")
	root.remove_child(game)
	game.free()
	_assert(_check_days_played_summary_contract(), "Summary days_played Day-0/Day-1/Day-2/legacy contract holds")
	_assert(_check_legacy_user_dir_migration(_tmp_root.path_join("legacy_dir_mig")), "Legacy Mai Valley -> MaiValley copy-migration preserves source and never overwrites")
	_assert(_check_same_day_bootstrap(_tmp_root.path_join("same_day")), "Same-day migration checks completed")
	_rm_tree(_tmp_root)
	_rm_tree(_tmp_import_root)

	if _fail == 0:
		print("ISLE_SAVE_SYSTEM_PASS pass=%d fail=0" % _pass)
		quit(0)
	else:
		print("ISLE_SAVE_SYSTEM_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  SUMMARY_FAIL: %s" % f_msg)
		quit(1)


func _check_same_day_bootstrap(path: String) -> bool:
	const UTC := 1781524800
	var store := IsleSaveScript.new(path)
	var prev_gen := 0
	var prev_revision := 0
	for step in 6:
		var k := IsleKernelScript.new()
		root.add_child(k)
		var day := UTC + (86400 if step >= 4 else 0)
		var args := PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260808", "--isle-sim-utc=%d" % day, "--no-resident-gateway"])
		var before := _save_digests(store) if step > 0 else []
		var boot := k.boot(null, args, path)
		if not boot.ok:
			_assert(false, "Open same-day test world", boot)
			k.free()
			return false
		k.set_process(false)
		if step == 0:
			k._on_checkin_completed("小满", "clover", "north", 1)
			k.ui_root.dialogue.close_dialogue()
			_assert(k.villagers.manager_only and k.onboarding.phase == "active", "Finish two-resident check-in")
			var init := k.session.commit_op("system", "cleared_mailbox", func() -> Dictionary:
				k.mailbox.deliver_letter("服务处", "来信", "同日清空信箱", k.clock.get_current_day_key())
				k.mailbox.letters.clear()
				k.shop.stock_day_key = -1
				k.tailor.stock_day_key = -1
				k.visitors.plan_week_id = -1
				return {"ok": true}
			)
			_assert(init.ok, "Persist cleared mailbox and inactive shops")
		elif step == 3 or step == 4:
			_assert(k.session.save_generation == prev_gen + 1 and k.session.world_revision == prev_revision + 1, "Legacy migration or day change saves once at step %d" % step)
			_assert(k.nook_stop.daily_specials_day == k.clock.get_current_day_key() and k.home.migration_overflow.is_empty(), "Stock and migrated packages settled")
			_assert(k.mailbox.letters.filter(func(letter): return letter.sender == "服务处搬家队").size() == 1, "Migration package delivered exactly once")
		else:
			_assert(k.session.save_generation == prev_gen and k.session.world_revision == prev_revision and _save_digests(store) == before, "Stable open keeps both save digests and versions at step %d" % step)
		if step == 1:
			_assert(k.mailbox.letters.is_empty() and k.tailor.stock_day_key < 0 and k.visitors.plan_week_id < 0, "Empty mailbox and disabled shops require no bootstrap")
			_assert(k.session.commit_op("system", "never_mailed", func() -> Dictionary:
				k.mailbox.reset_fresh()
				return {"ok": true}
			).ok, "Persist a mailbox with no prior deliveries")
		if step == 2:
			_assert(k.mailbox.letters.is_empty() and k.mailbox._mail_seq == 0, "An unissued first letter stays unissued")
			_assert(k.session.commit_op("system", "legacy_stock", func() -> Dictionary:
				k.nook_stop.daily_specials_day = -1
				k.home.migration_overflow.append({"id": "furn_desk_lamp", "qty": 1})
				return {"ok": true}
			).ok, "Persist a pending legacy migration")
		prev_gen = k.session.save_generation
		prev_revision = k.session.world_revision
		k.shutdown_kernel()
		k.free()
		if step == 0:
			var sum_d1: Dictionary = store.inspect_slot_summary("slot_1")
			_assert(int(sum_d1.get("days_played", -1)) == 1, "Fresh Day-1 active save summary reports 第 1 天 (days_played == 1, never 2)", sum_d1)
		elif step == 4:
			var sum_d2: Dictionary = store.inspect_slot_summary("slot_1")
			_assert(int(sum_d2.get("days_played", -1)) == 2, "Day-2 rollover save summary reports 第 2 天 (days_played == 2)", sum_d2)
	return true


func _check_days_played_summary_contract() -> bool:
	var cases := [
		{"name": "checkin_day0", "phase": "checkin", "elapsed": 1, "visited": 0, "expect": 0},
		{"name": "active_fresh_d1_v0", "phase": "active", "elapsed": 1, "visited": 0, "expect": 1},
		{"name": "active_fresh_d1_v1", "phase": "active", "elapsed": 1, "visited": 1, "expect": 1},
		{"name": "active_rollover_d2", "phase": "active", "elapsed": 2, "visited": 2, "expect": 2},
		{"name": "active_visited_higher", "phase": "active", "elapsed": 3, "visited": 5, "expect": 5},
		{"name": "active_legacy_zero", "phase": "active", "elapsed": 0, "visited": 0, "expect": 1},
	]
	var ok_all := true
	for c in cases:
		var w := {
			"modules": {
				"onboarding": {"phase": c["phase"], "player_name": "麦麦", "island_name": "晴原"},
				"clock": {"days_elapsed": c["elapsed"], "hemisphere": "north"},
				"nook_miles": {"stats": {"days_visited": c["visited"]}},
			}
		}
		var s: Dictionary = IsleSaveScript.summarize_world_dict(w, 1781524800)
		var got := int(s.get("days_played", -1))
		var exp := int(c["expect"])
		if got != exp:
			ok_all = false
		_assert(got == exp, "summarize_world_dict days_played [%s] == %d" % [c["name"], exp], {"got": got, "expect": exp})
	return ok_all


static func _save_digests(store: IsleSaveScript) -> Array:
	return [FileAccess.get_sha256(store.primary_path("slot_1")), FileAccess.get_sha256(store.backup_path("slot_1"))]


func _check_legacy_user_dir_migration(base_path: String) -> bool:
	var legacy_root := base_path.path_join("Mai Valley").path_join("isles")
	var new_root := base_path.path_join("MaiValley").path_join("isles")
	var legacy_store := IsleSaveScript.new(legacy_root, base_path.path_join("rec_old"))
	var old_world := {
		"modules": {
			"onboarding": {"phase": "active", "player_name": "茶渡", "island_name": "双溪湖"},
			"clock": {"days_elapsed": 3, "hemisphere": "north"},
			"residents": {"list": {"clover": {"wallet": {"pocket_bells": 4321}}}},
			"homes": {},
			"tile_map": {"island_name": "双溪湖"},
		}
	}
	var save_old := legacy_store.save_slot_atomic("slot_1", old_world, 2, 0)
	_assert(bool(save_old.get("ok", false)), "Legacy migration: seed legacy Mai Valley/isles slot_1", save_old)
	legacy_store.set_last_active_slot("slot_1")
	# Seed a transient .tmp scratch file that must NOT be copied.
	var scratch_p := legacy_store.slot_dir("slot_1").path_join("stale.tmp")
	var sf := FileAccess.open(scratch_p, FileAccess.WRITE)
	if sf != null:
		sf.store_string("scratch")
		sf.close()
	var old_sha_before := FileAccess.get_sha256(legacy_store.primary_path("slot_1"))

	# 1. Empty target dir (even with an empty _save_index.json) migrates cleanly by copy.
	var new_store := IsleSaveScript.new(new_root, base_path.path_join("rec_new"))
	new_store.write_index({"last_active_slot": "", "slot_order": []})
	var mig_res := new_store.migrate_legacy_user_dir_if_needed(legacy_root)
	_assert(bool(mig_res.get("migrated", false)) and int(mig_res.get("copied", 0)) >= 2, "Legacy migration: empty target copies legacy files", mig_res)
	var old_sha_after := FileAccess.get_sha256(legacy_store.primary_path("slot_1"))
	var new_sha := FileAccess.get_sha256(new_store.primary_path("slot_1"))
	_assert(old_sha_before == old_sha_after and new_sha == old_sha_before, "Legacy migration: source untouched and copied file byte-identical")
	_assert(not FileAccess.file_exists(new_store.slot_dir("slot_1").path_join("stale.tmp")), "Legacy migration: transient .tmp skipped")
	_assert(new_store.get_last_active_slot() == "slot_1", "Legacy migration: empty index updated with legacy last_active_slot")
	var opened := new_store.open_slot("slot_1")
	_assert(bool(opened.get("ok", false)) and not bool(opened.get("is_new", true)), "Legacy migration: migrated slot_1 opens cleanly", opened)
	var opened_w := opened.get("world", {}) as Dictionary
	var bells_v := int((((opened_w.get("modules", {}) as Dictionary).get("residents", {}) as Dictionary).get("list", {}) as Dictionary).get("clover", {}).get("wallet", {}).get("pocket_bells", 0))
	_assert(bells_v == 4321, "Legacy migration: migrated slot_1 preserves bells == 4321", bells_v)

	# 2. Target with an existing slot MUST NOT be overwritten by legacy saves.
	var guard_root := base_path.path_join("MaiValley_existing").path_join("isles")
	var guard_store := IsleSaveScript.new(guard_root, base_path.path_join("rec_guard"))
	var fresh_world := {
		"modules": {
			"onboarding": {"phase": "active", "player_name": "新玩家", "island_name": "新晴原"},
			"clock": {"days_elapsed": 1, "hemisphere": "north"},
			"residents": {"list": {"clover": {"wallet": {"pocket_bells": 999}}}},
			"homes": {},
			"tile_map": {"island_name": "新晴原"},
		}
	}
	_assert(bool(guard_store.save_slot_atomic("slot_1", fresh_world, 1, 0).get("ok", false)), "Legacy migration: seed existing target slot_1")
	var guard_sha_before := FileAccess.get_sha256(guard_store.primary_path("slot_1"))
	var no_overwrite := guard_store.migrate_legacy_user_dir_if_needed(legacy_root)
	_assert(not bool(no_overwrite.get("migrated", true)) and String(no_overwrite.get("reason", "")) == "target_has_slots", "Legacy migration: refuses to overwrite non-empty target", no_overwrite)
	_assert(FileAccess.get_sha256(guard_store.primary_path("slot_1")) == guard_sha_before, "Legacy migration: existing target slot_1 untouched")
	return true
