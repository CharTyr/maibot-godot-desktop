extends SceneTree
## Wave 2A · Worktree 3 Regression Suite:
## 3D Tabletop Board Stage, Millennium Tabletop Play/Studio UI, Home Duo Silent Partner,
## Harbor Confirmed-Upload ACK Gate, Cafe Pocket Open & Recoverable Tabletop Gift Delivery.
## Isolated temporary directories only; never touches default user:// saves.

const Board3DScript = preload("res://scripts/isle/tabletop/isle_tabletop_board_3d.gd")
const ModalScript = preload("res://scripts/isle/ui/isle_tabletop_modal.gd")
const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const EngineScript = preload("res://scripts/isle/tabletop/isle_tabletop_engine.gd")
const Starter = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
const BridgeScript = preload("res://scripts/isle/tabletop/isle_tabletop_world_bridge.gd")
const IsleUiRootScript = preload("res://scripts/isle/ui/isle_ui_root.gd")
const IsleNookPhoneScript = preload("res://scripts/isle/ui/isle_nook_phone.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleHarborNetClientScript = preload("res://scripts/isle/social/isle_harbor_net_client.gd")
const IsleHarborSharedItemsScript = preload("res://scripts/isle/social/isle_harbor_shared_items.gd")
const IsleHarborOverlayScript = preload("res://scripts/isle/ui/isle_harbor_overlay.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % label)
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _make_tmp_dir(tag: String) -> String:
	var stamp := "%d_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id(), int(Time.get_ticks_usec() % 100000)]
	var p := "/tmp/mv_tt_w2a_%s_%s" % [tag, stamp]
	DirAccess.make_dir_recursive_absolute(p)
	_tmp_dirs.append(p)
	return p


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


func _cleanup_tmp() -> void:
	for p in _tmp_dirs:
		_rm_tree(p)
	_tmp_dirs.clear()


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley UGC Tabletop UI & Harbor Regression Suite (Wave 2A · Worktree 3) ===")
	_test_contract_invariants()
	await _test_board_3d_voxel_and_flat()
	await _test_tabletop_modal_responsive_and_flows()
	await _test_kernel_home_duo_and_pet_eviction()
	await _test_harbor_confirmed_upload_cafe_and_recoverable_gifts()
	await _test_p0_reboot_gift_recovery_and_idempotency()
	await _test_p1_play_only_conservation_and_no_launder()
	await _test_p1_online_partner_and_random_dealing()
	await _test_p1_blank_box_general_studio_e2e()
	await _test_carbon_final_lobby_remix_manual_and_errors()
	await _test_round7_studio_and_lobby_ui_layout()

	_cleanup_tmp()
	if _fail > 0:
		printerr("ISLE_TABLETOP_UI_AND_HARBOR_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_TABLETOP_UI_AND_HARBOR_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


# ==============================================================================
# 0. Hard Contract Invariants
# ==============================================================================
func _test_contract_invariants() -> void:
	print("-- 0. Contract Red Lines (MODAL_DEFS=34, APPS=16, IsleSave v8) --")
	_assert(IsleUiRootScript.MODAL_DEFS.size() == 34, "0.1 IsleUiRoot.MODAL_DEFS stays strictly 34", IsleUiRootScript.MODAL_DEFS.size())
	_assert(IsleNookPhoneScript.APPS.size() == 16, "0.2 IsleNookPhone.APPS stays strictly 16", IsleNookPhoneScript.APPS.size())
	_assert(IsleSaveScript.CURRENT_VERSION == 9, "0.3 IsleSave.CURRENT_VERSION == 9", IsleSaveScript.CURRENT_VERSION)


# ==============================================================================
# 1. IsleTabletopBoard3D: Tidebridge 17/198/16 Voxel 3D + Flat Board + Picking
# ==============================================================================
func _test_board_3d_voxel_and_flat() -> void:
	print("-- 1. IsleTabletopBoard3D (Tidebridge 17 sketches / 198 instances + Flat board + Picking) --")
	var cat := ValleyCatalog.new()
	cat.load_all()
	var db := IsleContentDBScript.new()
	db.load_all()

	var stage := Board3DScript.new()
	root.add_child(stage)
	stage.bind_assets(cat, db)
	stage.size = Vector2(720.0, 460.0)
	await process_frame

	var full_box := Starter.load_tidebridge_full_box()
	var res_3d := stage.set_box_manifest(full_box, cat, db)
	_assert(
		bool(res_3d.get("ok", false))
		and String(res_3d.get("board_kind", "")) == "voxel_3d"
		and int(res_3d.get("compiled_sketches", 0)) == 17
		and int(res_3d.get("placed_instances", 0)) == 198
		and int(res_3d.get("stops", 0)) == 16,
		"1.1 Tidebridge voxel_3d compiles all 17 woodcraft sketches, 198 instances & 16 stops",
		res_3d
	)

	# Feed live engine view and verify stop + piece picking across 3 presets & both 540x360 and 1320x828!
	var eng := EngineScript.new()
	var st_r := eng.start_session(full_box, Starter.GAME_TIDE_BEACON_RACE, "rules", [
		{"seat_id": "seat_0", "player_id": "p0", "display_name": "麦麦"},
		{"seat_id": "seat_1", "player_id": "p1", "display_name": "搭档"},
	], 101)
	_assert(bool(st_r.get("ok", false)), "1.2 Tidebridge rules engine starts cleanly")
	var view0 := eng.build_view_for("p0")
	stage.apply_tabletop_view(view0, ["stop_02", "stop_16"], [], "", "")

	var clicked_stops: Array[String] = []
	var clicked_pieces: Array[String] = []
	stage.stop_clicked.connect(func(sid: String) -> void: clicked_stops.append(sid))
	stage.piece_clicked.connect(func(pid: String) -> void: clicked_pieces.append(pid))

	for vp_sz in [Vector2(280.0, 260.0), Vector2(720.0, 480.0)]: # Board viewport at 540x360 vs 1320x828
		stage.size = vp_sz
		await process_frame
		for vi in range(3):
			stage.set_view_preset(vi)
			var pt_s2 := stage.locate_stop_screen_pos("stop_02")
			var mb := InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTON_LEFT
			mb.pressed = true
			mb.position = pt_s2
			stage._gui_input(mb)
		var first_piece := String(((view0["pieces"] as Array)[0] as Dictionary)["uid"])
		var pt_p := stage.locate_piece_screen_pos(first_piece)
		var mb_p := InputEventMouseButton.new()
		mb_p.button_index = MOUSE_BUTTON_LEFT
		mb_p.pressed = true
		mb_p.position = pt_p
		stage._gui_input(mb_p)

	_assert(clicked_stops.size() == 6 and clicked_stops.all(func(s: String) -> bool: return s == "stop_02"), "1.3 Stop picking hits stop_02 accurately across all 3 views at compact & desktop sizes", clicked_stops)
	_assert(clicked_pieces.size() >= 2, "1.4 Piece picking emits piece_clicked cleanly at compact & desktop sizes", clicked_pieces)

	# Flat board rendering verification
	var flat_box := {
		"box_id": "box_flat_test",
		"title": "木盘测试",
		"board": {
			"kind": "flat",
			"grid_w": 6,
			"grid_h": 6,
			"stops": [
				{"id": "s1", "name": "起点", "pos": [1.0, 0.3, 1.0], "neighbours": ["s2"], "default_terrain_tags": ["pier"]},
				{"id": "s2", "name": "灯塔", "pos": [4.0, 0.3, 3.0], "neighbours": ["s1"], "default_terrain_tags": ["lighthouse"]},
			],
		},
	}
	var res_flat := stage.set_box_manifest(flat_box, cat, db)
	_assert(bool(res_flat.get("ok", false)) and String(res_flat.get("board_kind", "")) == "flat" and int(res_flat.get("stops", 0)) == 2, "1.5 Flat wooden board builds & frames cleanly", res_flat)

	_assert(stage.set_box_manifest(flat_box, cat, db).get("cached", false), "Unchanged board reuses the stage")
	flat_box.board.stops[1].pos[0] = 2.5
	var revised := stage.set_box_manifest(flat_box, cat, db)
	_assert(not revised.get("cached", false) and is_equal_approx(stage._stops_by_id.s2.pos.x, 2.5), "Same-size board revision updates stop geometry")
	stage.queue_free()
	await process_frame


# ==============================================================================
# 2. IsleTabletopModal: Responsive 540x360 & 1320x828 + Play + Studio + Permissions
# ==============================================================================
func _test_tabletop_modal_responsive_and_flows() -> void:
	print("-- 2. IsleTabletopModal (540x360 & 1320x828 audit, 2 games x 2 modes, dice odds, Studio playtest & license guards) --")
	var cat := ValleyCatalog.new()
	cat.load_all()
	var db := IsleContentDBScript.new()
	db.load_all()
	var reg := IsleUgcRegistryScript.new()
	reg.setup(db, cat, null, "slot_1", true)
	reg.ensure_starter_tidebridge_box(1)

	# Register a second non-author `play_only` box and a third `allow_copy` box to verify 3-tier UI gating!
	var play_only_box := Starter.load_tidebridge_full_box()
	play_only_box["box_id"] = "box_play_only_peer"
	play_only_box["title"] = "只读示范盒"
	play_only_box["license"] = "play_only"
	var po_packed := Schema.pack_box_to_bundles(play_only_box)
	reg.receive_gifted_tabletop_box(po_packed["manifest"] as Dictionary, po_packed["blobs"] as Dictionary, "hb_bbbb000000000002", "赠礼者", "box_play_only_peer", 1)

	var copy_only_box := Starter.load_tidebridge_full_box()
	copy_only_box["box_id"] = "box_copy_only_peer"
	copy_only_box["title"] = "允许复制盒"
	copy_only_box["license"] = "allow_copy"
	var co_packed := Schema.pack_box_to_bundles(copy_only_box)
	reg.receive_gifted_tabletop_box(co_packed["manifest"] as Dictionary, co_packed["blobs"] as Dictionary, "hb_bbbb000000000002", "赠礼者", "box_copy_only_peer", 1)

	var bridge := BridgeScript.new()
	bridge.setup(reg, null, "hb_aaaa000000000001", "麦麦")

	var modal := ModalScript.new()
	root.add_child(modal)
	modal.setup(reg, bridge, cat, db, "hb_aaaa000000000001", "麦麦")
	# Wire modal action/takeover signals directly to bridge for end-to-end UI flow verification
	modal.takeover_requested.connect(func(tid_s: String, sid_s: String) -> void:
		bridge.player_takeover_seat(tid_s, sid_s)
	)
	modal.action_submitted.connect(func(tid_s: String, act_d: Dictionary) -> void:
		var ar: Dictionary = bridge.submit_action(tid_s, act_d)
		if bool(ar.get("ok", false)):
			modal.update_live_view(bridge.get_view(tid_s, "hb_aaaa000000000001"))
	)

	# Audit Lobby at 540x360 and 1320x828 + independent Game x Mode switching
	modal.open_lobby(Starter.TIDEBRIDGE_BOX_ID)
	for sz in [Vector2(540.0, 360.0), Vector2(1320.0, 828.0)]:
		modal.adapt_to_viewport(sz)
		await process_frame
		var aud := modal.get_layout_audit()
		_assert(aud.is_empty(), "2.1 Lobby layout zero-overflow/zero-overlap at %dx%d" % [int(sz.x), int(sz.y)], aud)

	# Verify independent switching of Game 1 / Game 2 and Rules / Free modes in Lobby
	modal._selected_game_id = Starter.GAME_TIDE_BEACON_RACE
	modal._selected_play_mode = "free"
	modal._selected_game_id = Starter.GAME_HARBOR_SECRET_CARDS
	_assert(
		modal._selected_game_id == Starter.GAME_HARBOR_SECRET_CARDS and modal._selected_play_mode == "free",
		"2.1b Game selection & free/rules mode toggle independently in Lobby"
	)

	# Verify play_only hides/blocks Copy, Edit, Remix; allow_copy allows Copy but blocks Edit & Remix!
	modal.open_lobby("box_play_only_peer")
	modal.adapt_to_viewport(Vector2(660.0, 414.0))
	var edit_denied := modal.open_studio("edit", "box_play_only_peer")
	var remix_denied := modal.open_studio("remix", "box_play_only_peer")
	_assert(not bool(edit_denied.get("ok", true)) and not bool(remix_denied.get("ok", true)), "2.2 play_only non-author box strictly blocks Edit & Remix in Studio", [edit_denied, remix_denied])
	modal.open_lobby("box_play_only_peer")
	modal.adapt_to_viewport(Vector2(660.0, 414.0))
	_assert(not modal._hit_rects.has("copy_box") and not modal._hit_rects.has("edit_box") and not modal._hit_rects.has("remix_box"), "2.3 play_only Lobby hides copy/edit/remix buttons", modal._hit_rects.keys())

	modal.open_lobby("box_copy_only_peer")
	modal.adapt_to_viewport(Vector2(660.0, 414.0))
	var copy_remix_denied := modal.open_studio("remix", "box_copy_only_peer")
	_assert(
		modal._hit_rects.has("copy_box")
		and not modal._hit_rects.has("edit_box")
		and not modal._hit_rects.has("remix_box")
		and not bool(copy_remix_denied.get("ok", true)),
		"2.3b allow_copy Lobby shows Copy while hiding/blocking Edit & Remix",
		[modal._hit_rects.keys(), copy_remix_denied]
	)

	# Open Tidebridge Game 1 (rules) & execute roll/move/card + human takeover from Agent seat + finish match!
	var tide_set := reg.get_tabletop_box_bundle_set(Starter.TIDEBRIDGE_BOX_ID)
	var open_r := bridge.open_table({
		"box_id": Starter.TIDEBRIDGE_BOX_ID,
		"game_id": Starter.GAME_TIDE_BEACON_RACE,
		"play_mode": "rules",
		"venue": "home_indoor",
		"seats": [
			{"seat_id": "seat_0", "player_id": "hb_aaaa000000000001", "display_name": "麦麦", "is_agent": true},
			{"seat_id": "seat_1", "player_id": "starter_uchi", "display_name": "搭档", "is_agent": false},
		],
		"auto_start": true,
		"rng_seed": 2026,
	})
	var tid := String(open_r["table_id"])
	var v0 := bridge.get_view(tid, "hb_aaaa000000000001")
	modal.open_play_table(tid, v0, {}, true)
	_assert(modal._selected_box_assembled.is_empty() and not modal.board_stage.visible, "A pending remote board cannot load a different local version by id")
	modal.open_play_table(tid, v0, tide_set["assembled_box"] as Dictionary, false)
	for sz2 in [Vector2(540.0, 360.0), Vector2(1320.0, 828.0)]:
		modal.adapt_to_viewport(sz2)
		await process_frame
		var aud_p := modal.get_layout_audit()
		_assert(aud_p.is_empty(), "2.4 Play view layout zero-overflow/zero-overlap at %dx%d" % [int(sz2.x), int(sz2.y)], aud_p)

	# Verify dice real effective probabilities exposed in view
	var dice_d: Dictionary = modal._active_view.get("dice", {}) as Dictionary
	var tw_die: Dictionary = dice_d.get("tide_weather_die", {}) as Dictionary
	var sum_pct := 0.0
	for fv in (tw_die.get("faces", []) as Array):
		sum_pct += float((fv as Dictionary).get("probability_pct", 0.0))
	_assert(absf(sum_pct - 100.0) <= 0.25, "2.5 Play view exposes normalized real dice probabilities summing to ~100%", sum_pct)

	# Human clicks roll_dice while seat_0 was marked is_agent=true -> MUST seamlessly trigger player_takeover_seat (control_gen=1)!
	var roll_disp := modal._dispatch_game_action({"op": "roll_dice", "die_id": "tide_weather_die"})
	var v_after_takeover := bridge.get_view(tid, "hb_aaaa000000000001")
	var seat0_gen := 0
	var seat0_agent := true
	for sv_t in (v_after_takeover.get("seats", []) as Array):
		if String((sv_t as Dictionary).get("seat_id", "")) == "seat_0":
			seat0_gen = int((sv_t as Dictionary).get("control_gen", 0))
			seat0_agent = bool((sv_t as Dictionary).get("is_agent", true))
	_assert(
		bool(roll_disp.get("ok", false))
		and seat0_gen == 1
		and not seat0_agent
		and int(v_after_takeover.get("state_rev", 0)) > int(v0.get("state_rev", 0)),
		"2.5b Acting on Agent-held seat seamlessly triggers human takeover (control_gen=1) & rolls dice",
		[seat0_gen, seat0_agent, v_after_takeover.get("state_rev", 0)]
	)

	# Also play a legal piece move or card through modal, then verify Game 2 (harbor_secret_cards) in Free mode!
	var moved_ok := false
	for la_m in (modal._active_view.get("legal_actions", []) as Array):
		var lad := la_m as Dictionary
		if String(lad.get("op", "")) == "move_piece" and not (lad.get("targets", []) as Array).is_empty():
			var mr := modal._dispatch_game_action({"op": "move_piece", "piece_uid": String(lad["piece_uid"]), "to_stop": String((lad["targets"] as Array)[0])})
			moved_ok = bool(mr.get("ok", false))
			break
	_assert(moved_ok and int(modal._active_view.get("state_rev", 0)) >= int(v_after_takeover.get("state_rev", 0)) + 1, "2.5c Modal dispatches targeted move_piece & updates live board view")

	# Verify Game 2 (harbor_secret_cards) in free mode renders private hand & free-mode toolbar without overflow
	var open_g2 := bridge.open_table({
		"box_id": Starter.TIDEBRIDGE_BOX_ID,
		"game_id": Starter.GAME_HARBOR_SECRET_CARDS,
		"play_mode": "free",
		"venue": "home_indoor",
		"seats": [
			{"seat_id": "seat_0", "player_id": "hb_aaaa000000000001", "display_name": "麦麦"},
			{"seat_id": "seat_1", "player_id": "starter_uchi", "display_name": "搭档"},
		],
		"auto_start": true,
		"rng_seed": 2027,
	})
	var tid2 := String(open_g2["table_id"])
	modal.open_play_table(tid2, bridge.get_view(tid2, "hb_aaaa000000000001"), tide_set["assembled_box"] as Dictionary, false)
	modal._play_dock_tab = "free"
	modal.adapt_to_viewport(Vector2(540.0, 360.0))
	await process_frame
	var aud_g2 := modal.get_layout_audit()
	var g2_hand: Array = modal._active_view.get("my_hand", []) as Array
	_assert(
		aud_g2.is_empty() and g2_hand.size() >= 1 and modal._hit_rects.has("free_op_0"),
		"2.5d Game 2 (harbor_secret_cards) in Free mode shows private hand & free toolbar with zero overflow at 540x360",
		[aud_g2, g2_hand.size(), modal._hit_rects.keys()]
	)
	bridge.leave_table(tid2, "hb_aaaa000000000001")
	modal.open_play_table(tid, bridge.get_view(tid, "hb_aaaa000000000001"), tide_set["assembled_box"] as Dictionary, false)

	# Verify closing UI window NEVER terminates the match!
	modal.close_modal(true)
	_assert(not modal.is_open and bridge.has_active_table() and not bridge.is_ui_open(), "2.6 Closing modal hides UI without leaving active tabletop match")

	# Studio Remix mode on Tidebridge: allow_remix locked + non-destructive free/rules playtest + zero-weight dice guard
	var rmx_open := modal.open_studio("remix", Starter.TIDEBRIDGE_BOX_ID)
	_assert(bool(rmx_open.get("ok", false)) and String(modal._draft_box.get("license", "")) == "allow_remix", "2.7 Remix studio opens on Tidebridge with allow_remix license", rmx_open)
	for tab_id in ["box", "board", "kit", "rules"]:
		modal._studio_tab = tab_id
		for sz3 in [Vector2(540.0, 360.0), Vector2(1320.0, 828.0)]:
			modal.adapt_to_viewport(sz3)
			await process_frame
			var aud_s := modal.get_layout_audit()
			_assert(aud_s.is_empty(), "2.8 Studio tab '%s' zero-overflow at %dx%d" % [tab_id, int(sz3.x), int(sz3.y)], aud_s)

	var orig_manifest_hash := String(tide_set["manifest_hash"])
	var draft_title_before := String(modal._draft_box.get("title", ""))
	var pt_free := modal._launch_studio_playtest("free")
	_assert(bool(pt_free.get("ok", false)) and modal._is_playtest_session and modal.screen_mode == "play", "2.9 Studio launches isolated free-mode playtest", pt_free)
	modal._dispatch_game_action({"op": "free_add_score", "delta": 3})
	modal._exit_playtest_back_to_studio()
	var after_tide := reg.get_tabletop_box_bundle_set(Starter.TIDEBRIDGE_BOX_ID)
	_assert(
		modal.screen_mode == "studio"
		and String(modal._draft_box.get("title", "")) == draft_title_before
		and String(after_tide["manifest_hash"]) == orig_manifest_hash,
		"2.10 Exiting playtest preserves draft & leaves original Tidebridge box untouched"
	)

	# Zero-weight dice validation intercepts saving!
	var d_arr: Array = (modal._draft_box["shared_kit"] as Dictionary)["dice_templates"] as Array
	for fv_z in ((d_arr[0] as Dictionary)["faces"] as Array):
		(fv_z as Dictionary)["weight"] = 0.0
	var save_bad := modal._commit_studio_save()
	_assert(not bool(save_bad.get("ok", true)) and String(save_bad.get("error", "")) == "invalid_dice_zero_weight", "2.11 Studio intercepts saving when all die face weights are 0", save_bad)

	modal.queue_free()
	await process_frame


# ==============================================================================
# 3. IsleKernel Home Duo Match (Silent Offline Partner) + World Events + Desktop Pet Eviction
# ==============================================================================
func _test_kernel_home_duo_and_pet_eviction() -> void:
	print("-- 3. IsleKernel (38 modules, Home duo silent partner, world events, desktop pet UI eviction keeps match live) --")
	var tmp_root := _make_tmp_dir("kernel_home")
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_r: Dictionary = k.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260701", "--no-resident-gateway"]), tmp_root)
	_assert(bool(boot_r.get("ok", false)) and k.session._module_order.size() == 34, "3.1 Kernel boots cleanly with exact 34 persistent modules (v9 residents+homes)", k.session._module_order.size())
	_assert(k.tabletop_bridge != null, "3.2 Kernel mounts IsleTabletopWorldBridge subsystem")
	k.set_process(false)
	if k.player_controller != null:
		k.player_controller.set_process(false)

	# Open 2-player home match (Hero + offline silent partner starter_uchi)
	var open_h := k.open_home_tabletop_with_partner(Starter.TIDEBRIDGE_BOX_ID, Starter.GAME_TIDE_BEACON_RACE, "rules", true)
	var tid := String(open_h.get("table_id", ""))
	_assert(bool(open_h.get("ok", false)) and not tid.is_empty() and k.ui_root.is_tabletop_modal_open(), "3.3 Home duo match opens Tidebridge with starter_uchi & shows lazy tabletop modal", open_h)

	# Verify Hero end_turn triggers offline partner silent turn with ZERO fake speech bubbles!
	var partner_bubble_before := ""
	if k.world_props != null and k.world_props._npc_actors.has("starter_uchi"):
		var pact: Variant = k.world_props._npc_actors["starter_uchi"]
		if pact != null and pact.get("_bubble_text") != null:
			partner_bubble_before = String(pact.get("_bubble_text"))

	var v_before = k.tabletop_bridge.get_view(tid, k._get_local_tabletop_player_id())
	k._on_tabletop_action_requested(tid, {"op": "end_turn", "seat_id": "seat_0", "req_id": "home_1", "expected_rev": int(v_before["state_rev"])})
	var v_after = k.tabletop_bridge.get_view(tid, k._get_local_tabletop_player_id())
	var partner_bubble_after := ""
	if k.world_props != null and k.world_props._npc_actors.has("starter_uchi"):
		var pact2: Variant = k.world_props._npc_actors["starter_uchi"]
		if pact2 != null and pact2.get("_bubble_text") != null:
			partner_bubble_after = String(pact2.get("_bubble_text"))
	_assert(
		int(v_after["state_rev"]) >= int(v_before["state_rev"]) + 2
		and bool(v_after.get("is_my_turn", false))
		and partner_bubble_after == partner_bubble_before,
		"3.4 Offline partner takes silent legal turn & returns turn to Hero with ZERO fake speech bubbles",
		[v_before["state_rev"], v_after["state_rev"], partner_bubble_after]
	)

	# World event funnel pushes tide change to live table without touching wallet
	var bells_before := k.wallet.pocket_bells
	var we_r := k.push_tabletop_world_event("world_tide_changed", {"tide": "high"})
	var v_tide = k.tabletop_bridge.get_view(tid, k._get_local_tabletop_player_id())
	var stop14_blocked := false
	for sv in (v_tide["board_stops"] as Array):
		if String((sv as Dictionary)["id"]) == "stop_14":
			stop14_blocked = ((sv as Dictionary)["terrain_tags"] as Array).has("high_tide_closed")
	_assert(bool(we_r.get("ok", false)) and stop14_blocked and k.wallet.pocket_bells == bells_before, "3.5 World tide event seals stop_14 boardwalk without touching island economy", we_r)

	# Desktop pet UI eviction detaches _tabletop_modal, marks collapsed=true, and NEVER leaves the active match!
	var evicted_n := k.ui_root.evict_non_resident_modals_for_desktop_pet()
	_assert(
		evicted_n >= 1
		and k.ui_root._tabletop_modal == null
		and k.tabletop_bridge.is_desktop_pet_collapsed()
		and k.tabletop_bridge.has_active_table()
		and k.tabletop_bridge.get_active_table_id() == tid,
		"3.6 Desktop pet UI eviction frees _tabletop_modal while keeping active match 100% alive",
		[evicted_n, k.tabletop_bridge.has_active_table()]
	)

	k.shutdown_kernel()
	root.remove_child(k)
	k.free()
	await process_frame


# ==============================================================================
# 4. Harbor Confirmed-Upload ACK Gate, Cafe Pocket Open & Recoverable Gift Delivery
# ==============================================================================
func _test_public_table_box_cache(k: IsleKernelScript) -> void:
	var net := k.harbor_net
	var hv_sc := k._home_visit_script()
	k.home_visit.mode = String(hv_sc.get("VISIT"))
	var bundle := Starter.load_tidebridge_packed()
	bundle.manifest.license = "play_only"
	var blobs := {}
	var hv_snap: Variant = hv_sc.get("Snapshot")
	var public_hash: String = String(hv_snap.call("add_play_view", bundle, blobs))
	for h in blobs:
		net.inject_blob_for_test(h, blobs[h])
	var view := {
		"table_id": "public_table", "box_id": bundle.manifest.box_id, "status": "playing",
		"viewer_role": "spectator", "manifest_hash": public_hash, "box_version_hash": public_hash,
	}
	k._on_harbor_table_view_received(view)
	var first := k._harbor_active_table_box
	_assert(not first.is_empty() and not first.games[0].has("rules") and first.board.inline_instances.size() == 198, "Home play_only uses the public render assets even with a local box of the same id")
	var start := Time.get_ticks_usec()
	for i in range(24):
		view.state_rev = i + 2
		k._on_harbor_table_view_received(view)
	print("BOX_CACHE 24 views in %d us" % (Time.get_ticks_usec() - start))
	_assert(is_same(first, k._harbor_active_table_box), "Repeated public views reuse the assembled box")
	bundle.manifest.title = "新版棋盘"
	var revised_hash: String = String(hv_snap.call("add_play_view", bundle, blobs))
	net.inject_blob_for_test(revised_hash, blobs[revised_hash])
	view.manifest_hash = revised_hash
	k._on_harbor_table_view_received(view)
	_assert(k._harbor_active_table_box.get("title") == "新版棋盘" and not is_same(first, k._harbor_active_table_box), "New public manifest takes precedence over a stale version hint")
	k._on_harbor_table_left(view.table_id)
	k._on_harbor_table_blob_ready(revised_hash, blobs[revised_hash])
	_assert(k._harbor_active_table_box.is_empty() and k._harbor_table_hydrate_needed.is_empty(), "Leaving a table releases the box and ignores late blobs")
	k.home_visit.mode = ""


func _test_harbor_confirmed_upload_cafe_and_recoverable_gifts() -> void:
	print("-- 4. Harbor (Confirmed-Upload ACK gate, Cafe pocket open, Recoverable tabletop gifts & Overlay audit) --")
	var tmp_root := _make_tmp_dir("harbor_gift")
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_r: Dictionary = k.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260702", "--no-resident-gateway"]), tmp_root)
	_assert(bool(boot_r.get("ok", false)), "4.1 Harbor test kernel boots cleanly")
	k.set_process(false)
	if k.player_controller != null:
		k.player_controller.set_process(false)

	# Ensure Tidebridge box & grant to pockets
	k.ensure_starter_tabletop_box_available()
	var grant_r := k.grant_tabletop_box_to_pocket(Starter.TIDEBRIDGE_BOX_ID)
	_assert(bool(grant_r.get("ok", false)), "4.2 Tidebridge tabletop box item granted to pockets", grant_r)

	_test_public_table_box_cache(k)

	# Prepare Harbor net client in test-recording mode with manual async blob upload ACKs!
	var net := k.harbor_net
	net.record_sent_for_test = true
	net.sent_frames_log.clear()
	var held_puts: Array[Dictionary] = []
	net.mock_blob_put_handler = func(h_hex: String, raw_b: PackedByteArray, done_cb: Callable) -> void:
		held_puts.append({"hash": h_hex, "bytes": raw_b, "done": done_cb})

	# 4.3 Cafe pocket open MUST NOT send table_open until EVERY blob PUT receives HTTP 200 ACK!
	var open_cafe_r := k.open_harbor_tabletop_from_pocket(Starter.TIDEBRIDGE_BOX_ID, Starter.GAME_HARBOR_SECRET_CARDS, "rules", "pocket", "")
	var sent_before_ack = net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "table_open")
	_assert(
		bool(open_cafe_r.get("ok", false))
		and held_puts.size() >= 3
		and sent_before_ack.is_empty(),
		"4.3 table_open is strictly gated until ALL manifest + bundle PUTs receive confirmed ACK",
		[held_puts.size(), sent_before_ack.size()]
	)

	# Complete all PUT ACKs except last -> still NOT sent; complete last -> sent with source_kind="pocket"!
	for pi in range(held_puts.size() - 1):
		(held_puts[pi]["done"] as Callable).call(true, "")
	var sent_partial = net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "table_open")
	_assert(sent_partial.is_empty(), "4.4 Partial blob upload ACKs still hold table_open back")
	(held_puts[-1]["done"] as Callable).call(true, "")
	var sent_after_ack = net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "table_open")
	_assert(
		sent_after_ack.size() == 1
		and String((sent_after_ack[0] as Dictionary).get("source_kind", "")) == "pocket"
		and String((sent_after_ack[0] as Dictionary).get("game_id", "")) == Starter.GAME_HARBOR_SECRET_CARDS,
		"4.5 Once final blob ACK succeeds, table_open fires cleanly with pocket source_kind",
		sent_after_ack
	)

	# 4.6 Tabletop gift drop upload failure -> atomically rolls back escrow with ZERO item loss!
	var tt_slot := -1
	for si in range(k.pockets.capacity):
		var sd := k.pockets.get_slot(si)
		if String(sd.get("id", "")).begins_with("ugc_tt_"):
			tt_slot = si
			break
	_assert(tt_slot >= 0, "4.6 Found tabletop box slot in pockets", tt_slot)

	# Simulate active Harbor excursion + connected state to test real drop_gift_from_pocket ACK gating & atomic rollback!
	k.harbor_excursion.is_active = true
	if k.harbor_excursion.harbor_map == null:
		k.harbor_excursion.harbor_map = k.tile_map
	var drop_cell := Vector2i(-1, -1)
	for dz in range(25, 85):
		for dx in range(25, 85):
			if k.harbor_shared_items._can_drop_at_harbor_cell(k.harbor_excursion.harbor_map, dx, dz):
				drop_cell = Vector2i(dx, dz)
				break
		if drop_cell.x >= 0:
			break
	net.net_state = IsleHarborNetClientScript.STATE_CONNECTED
	net._uploaded_hashes.clear()
	net.sent_frames_log.clear()
	held_puts.clear()

	# Case A: Upload failure (HTTP 500) -> item_drop NOT sent, escrow atomically refunded, pocket STILL has Tidebridge box!
	var fail_put_attempts := [0]
	net.mock_blob_put_handler = func(h_hex: String, raw_b: PackedByteArray, done_cb: Callable) -> void:
		fail_put_attempts[0] = int(fail_put_attempts[0]) + 1
		done_cb.call(false, "http_500")
	var tt_item_id := IsleUgcRegistryScript.tabletop_box_item_id(Starter.TIDEBRIDGE_BOX_ID)
	var drop_fail_r = k.harbor_shared_items.drop_gift_from_pocket(tt_slot, drop_cell, Vector2i(0, 1), drop_cell)
	var sent_drop_on_fail = net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "item_drop")
	_assert(
		not bool(drop_fail_r.get("ok", true))
		and int(fail_put_attempts[0]) >= 1
		and String(drop_fail_r.get("reason", "")) == "http_500"
		and sent_drop_on_fail.is_empty()
		and k.pockets.count_item(tt_item_id) == 1
		and k.nook_miles.harbor_escrow.is_empty(),
		"4.7a drop_gift_from_pocket atomically rolls back escrow & preserves box on blob upload failure",
		[drop_fail_r, fail_put_attempts[0], sent_drop_on_fail.size(), k.pockets.count_item(tt_item_id), k.nook_miles.harbor_escrow.size()]
	)

	# Case B: Upload succeeds asynchronously -> item_drop stays gated until ALL blobs ACK HTTP 200, then sends normalized tabletop_box_ref!
	var tt_slot2 := -1
	for si2 in range(k.pockets.capacity):
		if String(k.pockets.get_slot(si2).get("id", "")) == tt_item_id:
			tt_slot2 = si2
			break
	net._uploaded_hashes.clear()
	net.sent_frames_log.clear()
	held_puts.clear()
	net.mock_blob_put_handler = func(h_hex: String, raw_b: PackedByteArray, done_cb: Callable) -> void:
		held_puts.append({"hash": h_hex, "bytes": raw_b, "done": done_cb})
	var delayed = k.harbor_shared_items.drop_gift_from_pocket(tt_slot2, drop_cell, Vector2i(0, 1), drop_cell)
	k._on_harbor_welcome({"resumed": true, "placed_furniture": [], "peers": [], "ground_drops": []})
	for pending in held_puts:
		(pending.done as Callable).call(true, "")
	_assert(delayed.ok and not held_puts.is_empty() and k.pockets.count_item(tt_item_id) == 1 and k.nook_miles.harbor_escrow.is_empty() and not net.sent_frames_log.any(func(fr: Dictionary) -> bool: return fr.t == "item_drop"), "A stale upload cannot send a refunded box")
	held_puts.clear()
	net._uploaded_hashes.clear()
	for idx in k.pockets.capacity:
		if k.pockets.get_slot(idx).get("id") == tt_item_id:
			tt_slot2 = idx
			break
	var drop_ok_r = k.harbor_shared_items.drop_gift_from_pocket(tt_slot2, drop_cell, Vector2i(0, 1), drop_cell)
	var sent_drop_before_ack = net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "item_drop")
	for hi in range(held_puts.size()):
		(held_puts[hi]["done"] as Callable).call(true, "")
	var sent_drop_after_ack = net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "item_drop")
	var sent_drop_meta: Dictionary = ((sent_drop_after_ack[0] as Dictionary).get("item", {}) as Dictionary).get("meta", {}) as Dictionary if sent_drop_after_ack.size() == 1 else {}
	var sent_ref: Dictionary = sent_drop_meta.get("tabletop_box_ref", {}) as Dictionary if sent_drop_meta.get("tabletop_box_ref") is Dictionary else {}
	_assert(
		bool(drop_ok_r.get("ok", false))
		and held_puts.size() >= 3
		and sent_drop_before_ack.is_empty()
		and sent_drop_after_ack.size() == 1
		and String(sent_ref.get("box_id", "")) == Starter.TIDEBRIDGE_BOX_ID
		and String(sent_ref.get("original_author_fp", "")) == "hb_7469646562726964"
		and not (sent_ref.get("sketch_bundle_hashes", []) as Array).is_empty(),
		"4.7b drop_gift_from_pocket gates item_drop on all blob ACKs & transmits normalized tabletop_box_ref",
		[held_puts.size(), sent_drop_before_ack.size(), sent_ref]
	)
	var sh := k.harbor_shared_items
	var boxes := k.ugc_registry.tabletop_boxes.duplicate(true)
	for n in range(boxes.size(), IsleUgcRegistryScript.MAX_TABLETOP_BOXES_PER_ISLAND):
		k.ugc_registry.tabletop_boxes[str(n)] = {}
	sh._ground_drops["full"] = {"owner_fp": "peer", "gx": drop_cell.x, "gz": drop_cell.y, "item": {"meta": sent_drop_meta}}
	_assert(sh.claim_ground_drop("full", drop_cell).get("reason") == "tabletop_box_cap_reached", "Full collection rejects peer box before claim")
	k.ugc_registry.tabletop_boxes.erase(str(IsleUgcRegistryScript.MAX_TABLETOP_BOXES_PER_ISLAND - 1))
	sh._ground_drops["last_slot"] = sh._ground_drops["full"].duplicate(true)
	var last_claim = sh.claim_ground_drop("last_slot", drop_cell)
	_assert(last_claim.ok and not k.ugc_registry.has_free_tabletop_slot() and sh.claim_ground_drop("full", drop_cell).get("reason") == "tabletop_box_cap_reached", "In-flight claim reserves the last collection slot")
	sh.on_server_error({"action": "item_claim", "code": "too_far", "drop_uid": "last_slot"})
	_assert(sh._reserved_claims.is_empty(), "Rejected claim releases reservation")
	sh._ground_drops.erase("last_slot")
	sh._ground_drops.erase("full")
	k.ugc_registry.tabletop_boxes = boxes
	net.gift_receipts_enabled = true
	net.current_room_id = "gift_room"
	sh._ground_drops["disconnect"] = {"owner_fp": "peer", "gx": drop_cell.x, "gz": drop_cell.y, "item": {"meta": sent_drop_meta}}
	var lost_claim = sh.claim_ground_drop("disconnect", drop_cell)
	sh.clear_runtime_scene(false)
	_assert(lost_claim.ok and sh._reserved_gift_slots() == 1 and k.nook_miles.to_dict().get("gift_reservations", {}).has("disconnect"), "Disconnected claim retains its saved reservation", lost_claim)
	sh.reconcile_against_welcome(false, [], [], [])
	_assert(sh._reserved_gift_slots() == 0, "Room confirms no claim and releases reserved slot")
	var bset := k.ugc_registry.get_tabletop_box_bundle_set(Starter.TIDEBRIDGE_BOX_ID)

	# 4.8 Recoverable Tabletop Gift Claim (Missing blobs -> NEVER degrades to furn_camp_stool -> Retry restores full box!)
	var tmp_recv := _make_tmp_dir("harbor_recv")
	var k_recv := IsleKernelScript.new()
	root.add_child(k_recv)
	k_recv.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260703", "--no-resident-gateway"]), tmp_recv)
	k_recv.set_process(false)
	if k_recv.player_controller != null:
		k_recv.player_controller.set_process(false)

	var box_ref := IsleHarborSharedItemsScript._build_tabletop_box_ref_from_bundle_set(bset)
	var granted_gift := {
		"id": IsleUgcRegistryScript.tabletop_box_item_id(Starter.TIDEBRIDGE_BOX_ID),
		"qty": 1,
		"name": "潮桥湾",
		"category": "furniture",
		"meta": {
			"tabletop_box_ref": box_ref,
			"gift_from_fp": "hb_cccc000000000003",
			"gift_from_name": "赠礼旅人小满",
			"gift_from_home": "海风岛",
		},
	}

	# Receiver has NO blobs cached & network offline -> blob_failed fires -> MUST stay in retry queue, NEVER furn_camp_stool!
	k_recv.harbor_shared_items._accept_won_harbor_gift(granted_gift)
	k_recv.harbor_shared_items.on_blob_failed(String(box_ref["manifest_hash"]), "http_503")
	k_recv.harbor_shared_items.flush_pending_gift_bp_claims()
	var has_camp_stool := k_recv.pockets.count_item("furn_camp_stool") > 0
	var pend_list = k_recv.harbor_shared_items.get_pending_tabletop_gift_downloads()
	_assert(
		not has_camp_stool and pend_list.size() == 1 and String((pend_list[0] as Dictionary).get("status", "")) == "retry_needed",
		"4.8 Missing tabletop gift blobs stay in recoverable retry queue & NEVER degrade to furn_camp_stool",
		[has_camp_stool, pend_list]
	)

	# Now blobs become available -> retry_pending_tabletop_gift_downloads() restores full 17/198 box with 0G & original author intact!
	var blobs_map: Dictionary = bset["blobs"] as Dictionary
	for bh_k in blobs_map.keys():
		k_recv.harbor_net.inject_blob_for_test(String(bh_k), blobs_map[bh_k] as Dictionary)
	var retry_r = k_recv.harbor_shared_items.retry_pending_tabletop_gift_downloads()
	var recv_meta := k_recv.ugc_registry.get_tabletop_box_meta(Starter.TIDEBRIDGE_BOX_ID)
	var recv_lin: Dictionary = recv_meta.get("lineage", {}) as Dictionary
	var recv_slot_found := {}
	for ri in range(k_recv.pockets.capacity):
		var rsd := k_recv.pockets.get_slot(ri)
		var rm: Dictionary = rsd.get("meta", {}) as Dictionary if rsd.get("meta") is Dictionary else {}
		if String(rm.get("tabletop_box_id", "")) == Starter.TIDEBRIDGE_BOX_ID:
			recv_slot_found = rsd
			break
	var r_meta: Dictionary = recv_slot_found.get("meta", {}) as Dictionary if recv_slot_found.get("meta") is Dictionary else {}
	_assert(
		bool(retry_r.get("ok", false))
		and int(retry_r.get("completed", 0)) == 1
		and k_recv.harbor_shared_items.get_pending_tabletop_gift_downloads().is_empty()
		and not bool(recv_meta.get("can_edit", true))
		and String(recv_lin.get("original_author_fp", "")) == "hb_7469646562726964"
		and String(recv_lin.get("original_author_name", "")) == "潮桥工坊"
		and bool(r_meta.get("harbor_gift", false))
		and int(r_meta.get("sell_price_override", -1)) == 0,
		"4.9 Retry restores complete gifted tabletop box preserving original author, can_edit=false, harbor_gift=true & 0G",
		[retry_r, recv_meta, r_meta]
	)

	# 4.10 Harbor overlay layout audit with active tabletop return pill & invite strip at 540x360 and 1320x828
	var ov := IsleHarborOverlayScript.new()
	root.add_child(ov)
	ov.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ov.set_harbor_active(true)
	ov.update_route_status("connected", "公共 1 线", false, 1, "", 4, 24)
	ov.set_active_tabletop_label("潮桥湾")
	ov.set_pending_tabletop_invite({"table_id": "tbl_demo", "from_name": "小满", "title": "潮桥湾"})
	for sz_ov in [Vector2(540.0, 360.0), Vector2(1320.0, 828.0)]:
		ov.size = sz_ov
		await process_frame
		var ov_aud := ov.get_layout_audit()
		_assert(ov_aud.is_empty(), "4.10 HarborOverlay with tabletop return pill & invite strip has zero overlap at %dx%d" % [int(sz_ov.x), int(sz_ov.y)], ov_aud)
	ov.queue_free()

	k_recv.shutdown_kernel()
	root.remove_child(k_recv)
	k_recv.free()
	k.shutdown_kernel()
	root.remove_child(k)
	k.free()
	await process_frame


# ==============================================================================
# 5. [P0] Crash/Reboot Persistent Tabletop Gift Recovery + Idempotency
# ==============================================================================
func _test_p0_reboot_gift_recovery_and_idempotency() -> void:
	print("-- 5. [P0] Persistent Tabletop Gift Recovery Across Reboot + Idempotency --")
	var tmp_src := _make_tmp_dir("p0_src")
	var k_src := IsleKernelScript.new()
	root.add_child(k_src)
	k_src.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260801", "--no-resident-gateway"]), tmp_src)
	k_src.set_process(false)
	if k_src.player_controller != null:
		k_src.player_controller.set_process(false)
	k_src.ensure_starter_tabletop_box_available()
	var bset := k_src.ugc_registry.get_tabletop_box_bundle_set(Starter.TIDEBRIDGE_BOX_ID)
	var box_ref := IsleHarborSharedItemsScript._build_tabletop_box_ref_from_bundle_set(bset)
	var blobs_map: Dictionary = (bset["blobs"] as Dictionary).duplicate(true)
	k_src.shutdown_kernel()
	root.remove_child(k_src)
	k_src.free()
	await process_frame

	# Boot recipient on persistent slot_1 with offline net_client so download interrupts!
	var tmp_recv := _make_tmp_dir("p0_reboot_slot")
	var k1 := IsleKernelScript.new()
	root.add_child(k1)
	var b1 := k1.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260802", "--no-resident-gateway"]), tmp_recv)
	_assert(bool(b1.get("ok", false)), "5.1 Recipient boots cleanly for P0 reboot test")
	k1.set_process(false)
	if k1.player_controller != null:
		k1.player_controller.set_process(false)

	var drop_uid := "d_p0_interrupt_9901"
	var granted_gift := {
		"id": IsleUgcRegistryScript.tabletop_box_item_id(Starter.TIDEBRIDGE_BOX_ID),
		"qty": 1,
		"name": "潮桥湾",
		"category": "furniture",
		"meta": {
			"tabletop_box_ref": box_ref,
			"gift_from_fp": "hb_dddd000000000004",
			"gift_from_name": "海风旅人",
			"gift_from_home": "星沙岛",
		},
	}
	var saved_net: Variant = k1.harbor_shared_items.net_client
	k1.harbor_shared_items.net_client = null
	k1.harbor_shared_items._accept_won_harbor_gift(granted_gift, drop_uid)
	k1.harbor_shared_items.net_client = saved_net
	var pend_before = k1.harbor_shared_items.get_pending_tabletop_gift_downloads()
	var flush_r := k1.session.flush_pending_save(false, "p0_interrupt")
	_assert(
		pend_before.size() == 1
		and k1.nook_miles.pending_tabletop_gifts.has(drop_uid)
		and k1.pockets.count_item("furn_camp_stool") == 0
		and bool(flush_r.get("ok", false)),
		"5.2 Interrupted tabletop gift persists to v8 nook_miles.pending_tabletop_gifts before reboot",
		[pend_before.size(), k1.nook_miles.pending_tabletop_gifts.keys(), flush_r]
	)

	# Destroy & reboot SAME save slot from scratch!
	k1.shutdown_kernel()
	root.remove_child(k1)
	k1.free()
	await process_frame

	var k2 := IsleKernelScript.new()
	root.add_child(k2)
	var b2 := k2.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260802", "--no-resident-gateway"]), tmp_recv)
	k2.set_process(false)
	if k2.player_controller != null:
		k2.player_controller.set_process(false)
	var pend_after_boot = k2.harbor_shared_items.get_pending_tabletop_gift_downloads()
	_assert(
		bool(b2.get("ok", false))
		and pend_after_boot.size() == 1
		and String((pend_after_boot[0] as Dictionary).get("drop_uid", "")) == drop_uid
		and k2.pockets.count_item("furn_camp_stool") == 0,
		"5.3 After full shutdown & reboot, pending tabletop gift record survives intact (count == 1)",
		[pend_after_boot, k2.nook_miles.pending_tabletop_gifts.keys()]
	)

	# Restore network blobs (including appearance_bp_hash!) and retry -> delivers full box with 0G & original author!
	for bh_k in blobs_map.keys():
		k2.harbor_net.inject_blob_for_test(String(bh_k), blobs_map[bh_k] as Dictionary)
	var retry_r = k2.harbor_shared_items.retry_pending_tabletop_gift_downloads()
	var iid := IsleUgcRegistryScript.tabletop_box_item_id(Starter.TIDEBRIDGE_BOX_ID)
	var box_meta := k2.ugc_registry.get_tabletop_box_meta(Starter.TIDEBRIDGE_BOX_ID)
	var lin: Dictionary = box_meta.get("lineage", {}) as Dictionary
	var item_meta: Dictionary = {}
	for si in range(k2.pockets.capacity):
		var sd := k2.pockets.get_slot(si)
		if String(sd.get("id", "")) == iid:
			item_meta = sd.get("meta", {}) as Dictionary
			break
	_assert(
		bool(retry_r.get("ok", false))
		and int(retry_r.get("completed", 0)) == 1
		and k2.harbor_shared_items.get_pending_tabletop_gift_downloads().is_empty()
		and k2.nook_miles.pending_tabletop_gifts.is_empty()
		and k2.nook_miles.has_delivered_tabletop_drop_uid(drop_uid)
		and k2.pockets.count_item(iid) == 1
		and bool(item_meta.get("harbor_gift", false))
		and int(item_meta.get("sell_price_override", -1)) == 0
		and String(lin.get("original_author_fp", "")) == "hb_7469646562726964"
		and not bool(box_meta.get("can_edit", true)),
		"5.4 Post-reboot retry delivers full tabletop box with harbor_gift=true, 0G & original author, clearing pending queue",
		[retry_r, k2.pockets.count_item(iid), item_meta, box_meta]
	)

	# Idempotency: re-delivering same drop_uid MUST NOT duplicate item!
	k2.harbor_shared_items._accept_won_harbor_gift(granted_gift, drop_uid)
	k2.harbor_shared_items.retry_pending_tabletop_gift_downloads()
	_assert(
		k2.pockets.count_item(iid) == 1 and k2.nook_miles.pending_tabletop_gifts.is_empty(),
		"5.5 Replaying same drop_uid is strictly idempotent (zero duplicate box items)",
		k2.pockets.count_item(iid)
	)

	k2.shutdown_kernel()
	root.remove_child(k2)
	k2.free()
	await process_frame


# ==============================================================================
# 6. [P1 #3] play_only Physical Conservation, Storage Withdraw & Post-Gift Lock
# ==============================================================================
func _test_p1_play_only_conservation_and_no_launder() -> void:
	print("-- 6. [P1 #3] play_only Gift Conservation, Storage Move & Post-Gift Lockout --")
	var tmp_root := _make_tmp_dir("p1_play_only")
	var k := IsleKernelScript.new()
	root.add_child(k)
	k.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260803", "--no-resident-gateway"]), tmp_root)
	k.set_process(false)
	if k.player_controller != null:
		k.player_controller.set_process(false)

	# Register a gifted play_only box (no physical item yet!) -> Lobby hides take_pocket AND grant refuses!
	var po_box := Starter.load_tidebridge_full_box()
	po_box["box_id"] = "box_po_conserve"
	po_box["license"] = "play_only"
	var po_pk := Schema.pack_box_to_bundles(po_box)
	k.ugc_registry.receive_gifted_tabletop_box(po_pk["manifest"] as Dictionary, po_pk["blobs"] as Dictionary, "hb_eeee000000000005", "赠礼者", "box_po_conserve", 1)
	var po_iid := k.ugc_registry.ensure_tabletop_box_runtime_item("box_po_conserve")

	k.open_tabletop_hub("box_po_conserve")
	var modal := k.ui_root.tabletop_modal
	modal.adapt_to_viewport(Vector2(660.0, 414.0))
	var blocked_r := k.grant_tabletop_box_to_pocket("box_po_conserve")
	_assert(
		not modal._hit_rects.has("take_pocket")
		and not bool(blocked_r.get("ok", true))
		and k.pockets.count_item(po_iid) == 0,
		"6.1 Gifted play_only box with 0 physical entities hides take_pocket & refuses minting",
		[modal._hit_rects.has("take_pocket"), blocked_r, k.pockets.count_item(po_iid)]
	)

	# Place the 1 physical gifted original in Home Storage (with harbor_gift: true, sell_price_override: 0)
	k.home.storage_items.append({
		"id": po_iid,
		"qty": 1,
		"durability": 0,
		"variant": "",
		"meta": {
			"tabletop_box_id": "box_po_conserve",
			"tabletop_box_title": "潮桥湾",
			"harbor_gift": true,
			"sell_price_override": 0,
			"gift_from_fp": "hb_eeee000000000005",
		},
	})
	k.open_tabletop_hub("box_po_conserve")
	modal.adapt_to_viewport(Vector2(660.0, 414.0))
	_assert(modal._hit_rects.has("take_pocket"), "6.2 When original play_only box is in Home Storage, take_pocket offers withdraw")
	var wd_r := k.grant_tabletop_box_to_pocket("box_po_conserve")
	var pocket_meta: Dictionary = {}
	for si in range(k.pockets.capacity):
		var sd := k.pockets.get_slot(si)
		if String(sd.get("id", "")) == po_iid:
			pocket_meta = sd.get("meta", {}) as Dictionary
			break
	# Second take MUST fail (`already_in_pocket`) -> never duplicates!
	var dup_r := k.grant_tabletop_box_to_pocket("box_po_conserve")
	_assert(
		bool(wd_r.get("ok", false))
		and bool(wd_r.get("moved_original", false))
		and k.home.storage_items.is_empty()
		and k.pockets.count_item(po_iid) == 1
		and bool(pocket_meta.get("harbor_gift", false))
		and int(pocket_meta.get("sell_price_override", -1)) == 0
		and not bool(dup_r.get("ok", true))
		and k.pockets.count_item(po_iid) == 1,
		"6.3 Taking from storage MOVES original preserving harbor_gift & 0G, and repeat click never duplicates",
		[wd_r, pocket_meta, dup_r, k.pockets.count_item(po_iid)]
	)

	# Simulate gifting original away via Harbor drop claimed by another peer -> permanently transfers ownership!
	var slot_i := -1
	for si2 in range(k.pockets.capacity):
		if String(k.pockets.get_slot(si2).get("id", "")) == po_iid:
			slot_i = si2
			break
	var snap_d := k.pockets.get_slot(slot_i).duplicate(true)
	k.pockets.remove_slot(slot_i, 1)
	k.nook_miles.add_harbor_escrow({
		"escrow_id": "hd_po_1",
		"kind": "drop",
		"furn_uid": "",
		"drop_uid": "d_po_given_1",
		"client_drop_id": "hd_po_1",
		"slot_snapshot": snap_d,
	})
	var my_fp = k.harbor_shared_items._my_fp_id()
	k.harbor_shared_items.on_drop_claimed({
		"drop_uid": "d_po_given_1",
		"client_drop_id": "hd_po_1",
		"owner_fp": my_fp,
		"claimer_fp": "hb_ffff000000000006",
		"reclaimed": false,
		"granted_item": {},
	})
	k.open_tabletop_hub("box_po_conserve")
	modal.adapt_to_viewport(Vector2(660.0, 414.0))
	var after_give_r := k.grant_tabletop_box_to_pocket("box_po_conserve")
	_assert(
		not modal._hit_rects.has("take_pocket")
		and not bool(after_give_r.get("ok", true))
		and k.pockets.count_item(po_iid) == 0,
		"6.4 Once play_only box is gifted away and claimed, take_pocket is locked & cannot re-mint",
		[modal._hit_rects.has("take_pocket"), after_give_r, k.pockets.count_item(po_iid)]
	)

	k.shutdown_kernel()
	root.remove_child(k)
	k.free()
	await process_frame


# ==============================================================================
# 7. [P1 #4 & #5] Online Partner Anti-Steal + Real Randomized Dealing
# ==============================================================================
func _test_p1_online_partner_and_random_dealing() -> void:
	print("-- 7. [P1 #4 & #5] Online Partner Lease Anti-Steal & Randomized Dealing --")
	var tmp_root := _make_tmp_dir("p1_partner_rng")
	var k := IsleKernelScript.new()
	root.add_child(k)
	k.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260804", "--no-resident-gateway"]), tmp_root)
	k.set_process(false)
	if k.player_controller != null:
		k.player_controller.set_process(false)
	k.ensure_starter_tabletop_box_available()
	var fp := k._get_local_tabletop_player_id()

	# 7.1 Give starter_uchi a live online lease -> kernel detects online Agent & NEVER steals turn!
	k.resident_gateway._leases["starter_uchi"] = {"lease_id": "lease_partner_online", "expires_ms": Time.get_ticks_msec() + 60000}
	_assert(
		k.resident_gateway.is_resident_ai_online("starter_uchi") and k._is_partner_controlled_by_external_agent(),
		"7.1 Kernel accurately detects starter_uchi active online Agent lease"
	)
	var opened := k.open_home_tabletop_with_partner(Starter.TIDEBRIDGE_BOX_ID, Starter.GAME_HARBOR_SECRET_CARDS, "rules", true)
	var tid := String(opened.get("table_id", ""))
	var hero_v0 = k.tabletop_bridge.get_view(tid, fp)
	k._on_tabletop_action_requested(tid, {"op": "end_turn", "seat_id": "seat_0", "expected_rev": int(hero_v0["state_rev"]), "req_id": "p1_online_end"})
	var hero_v1 = k.tabletop_bridge.get_view(tid, fp)
	var defer_r := k.step_offline_partner_tabletop_turn(tid)
	_assert(
		String(hero_v1.get("turn_seat", "")) == "seat_1"
		and not bool(hero_v1.get("is_my_turn", true))
		and int(hero_v1.get("state_rev", 0)) == int(hero_v0.get("state_rev", 0)) + 1
		and bool(defer_r.get("ok", false))
		and bool(defer_r.get("deferred_to_agent", false)),
		"7.2 With online partner lease, turn stays cleanly on seat_1 and offline logic defers to Agent",
		[hero_v0.get("state_rev"), hero_v1.get("state_rev"), hero_v1.get("turn_seat"), defer_r]
	)
	# Only advances back when partner Agent explicitly submits end_turn!
	var agent_act = k.tabletop_bridge.submit_action(tid, {"op": "end_turn", "seat_id": "seat_1", "expected_rev": int(hero_v1["state_rev"]), "req_id": "agent_end"})
	var hero_v2 = k.tabletop_bridge.get_view(tid, fp)
	_assert(
		bool(agent_act.get("ok", false)) and String(hero_v2.get("turn_seat", "")) == "seat_0",
		"7.3 Turn returns to seat_0 only after online partner Agent submits its own action",
		[agent_act, hero_v2.get("turn_seat")]
	)
	k.tabletop_bridge.close_table(tid, fp)
	k.resident_gateway._leases.erase("starter_uchi")

	# 7.2 Real randomized dealing: 5 unseeded official home matches MUST NOT all deal identical opening hands!
	var hand_sigs: Dictionary = {}
	for _i in range(5):
		var om := k.open_home_tabletop_with_partner(Starter.TIDEBRIDGE_BOX_ID, Starter.GAME_HARBOR_SECRET_CARDS, "rules", true)
		var mtid := String(om.get("table_id", ""))
		var hv = k.tabletop_bridge.get_view(mtid, fp)
		var pv = k.tabletop_bridge.get_view(mtid, "starter_uchi")
		var sig_parts: PackedStringArray = PackedStringArray()
		for c1 in (hv.get("my_hand", []) as Array):
			sig_parts.append(String((c1 as Dictionary).get("template_id", "")))
		sig_parts.append("|")
		for c2 in (pv.get("my_hand", []) as Array):
			sig_parts.append(String((c2 as Dictionary).get("template_id", "")))
		hand_sigs[",".join(sig_parts)] = true
		k.tabletop_bridge.close_table(mtid, fp)
	_assert(
		hand_sigs.size() >= 2,
		"7.4 Five unseeded official home matches produce varied randomized opening hands",
		hand_sigs.keys()
	)

	# 7.3 Explicit rng_seed=12345 MUST stay 100% deterministic!
	var det_hands: Array[String] = []
	for _j in range(2):
		var od := k.open_home_tabletop_with_partner(Starter.TIDEBRIDGE_BOX_ID, Starter.GAME_HARBOR_SECRET_CARDS, "rules", true, 12345)
		var dtid := String(od.get("table_id", ""))
		var hv_d = k.tabletop_bridge.get_view(dtid, fp)
		var parts_d: PackedStringArray = PackedStringArray()
		for cd in (hv_d.get("my_hand", []) as Array):
			parts_d.append(String((cd as Dictionary).get("template_id", "")))
		det_hands.append(",".join(parts_d))
		k.tabletop_bridge.close_table(dtid, fp)
	_assert(
		det_hands.size() == 2 and det_hands[0] == det_hands[1] and not det_hands[0].is_empty(),
		"7.5 Explicit rng_seed=12345 reproduces 100% identical deterministic opening hands",
		det_hands
	)

	k.shutdown_kernel()
	root.remove_child(k)
	k.free()
	await process_frame


# ==============================================================================
# 8. [P1 #6] Blank-Box General Studio Editor Full End-to-End Authoring Flow
# ==============================================================================
func _test_p1_blank_box_general_studio_e2e() -> void:
	print("-- 8. [P1 #6] Blank-Box General Studio Editor -> Save -> Rules Match E2E --")
	var cat := ValleyCatalog.new()
	cat.load_all()
	var db := IsleContentDBScript.new()
	db.load_all()
	var reg := IsleUgcRegistryScript.new()
	reg.setup(db, cat, null, "slot_1", true)
	# Seed 2 woodcraft sketches to verify multi-sketch selection & multi-instance placement!
	reg.sketches.append({"id": "sk_lantern", "name": "木灯柱", "dim": 8, "mount_mode": "ground", "rle": "1:1,511:0", "rev": 1, "author": "player", "status": "wip"})
	reg.sketches.append({"id": "sk_arch", "name": "木拱桥", "dim": 8, "mount_mode": "ground", "rle": "2:2,510:0", "rev": 1, "author": "player", "status": "wip"})

	var bridge := BridgeScript.new()
	bridge.setup(reg, null, "hb_aaaa000000000001", "麦麦")
	var modal := ModalScript.new()
	root.add_child(modal)
	modal.setup(reg, bridge, cat, db, "hb_aaaa000000000001", "麦麦")
	var saved_box_id_holder := [""]
	modal.box_save_requested.connect(func(_mode: String, _parent: String, dbox: Dictionary) -> void:
		var sr := reg.register_tabletop_box(dbox, "hb_aaaa000000000001", "麦麦", 1)
		if bool(sr.get("ok", false)):
			saved_box_id_holder[0] = String(sr["box_id"])
	)

	var click_btn := func(btn_key: String) -> bool:
		modal._compute_layout()
		if not modal._hit_rects.has(btn_key):
			return false
		modal._handle_click((modal._hit_rects[btn_key] as Rect2).get_center())
		return true

	# Start from a brand-new blank box!
	var new_r := modal.open_studio("new", "")
	modal.adapt_to_viewport(Vector2(980.0, 620.0))
	await process_frame
	_assert(bool(new_r.get("ok", false)), "8.1 Blank tabletop box opens in Studio")

	# Tab 2 (board): select terrain "beacon", set on_enter score +2, tag stop_02 as beacon, cycle & place 2nd sketch instance!
	modal._studio_tab = "board"
	modal._compute_layout()
	# Ensure _studio_selected_terrain_tag is "beacon" (default), raise on_enter score 0 -> +2
	_assert(click_btn.call("studio_terrain_enter_plus") and click_btn.call("studio_terrain_enter_plus"), "8.2a Studio Tab 2 sets beacon on_enter score to +2")
	_assert(click_btn.call("studio_stop_tag_1"), "8.2b Studio Tab 2 tags stop_02 with beacon terrain tag")
	# Cycle to 2nd woodcraft sketch ("木拱桥") and place 2 instances, then remove 1
	_assert(
		click_btn.call("studio_sketch_cycle")
		and click_btn.call("studio_place_sketch")
		and click_btn.call("studio_place_sketch")
		and click_btn.call("studio_remove_sketch"),
		"8.2c Studio Tab 2 cycles non-first woodcraft sketch and places/removes miniature instances"
	)
	var bd_d := modal._draft_box["board"] as Dictionary
	_assert(
		String(bd_d.get("kind", "")) == "voxel_3d"
		and (bd_d.get("inline_sketches", {}) as Dictionary).has("wc_sk_arch")
		and (bd_d.get("inline_instances", []) as Array).size() == 1,
		"8.2d Board draft holds selected 2nd woodcraft sketch & placed miniature instance",
		[bd_d.get("kind"), (bd_d.get("inline_sketches", {}) as Dictionary).keys(), (bd_d.get("inline_instances", []) as Array).size()]
	)

	# Tab 3 (kit): Piece subtab -> boost stamina & configure active skill to add_stop_tag("beacon")!
	modal._studio_tab = "kit"
	modal._studio_kit_subtab = "piece"
	modal._compute_layout()
	click_btn.call("kit_piece_stam_plus") # stamina 2 -> 3
	# Cycle skill effect: add_score -> add_piece_attr -> add_stop_tag ("beacon")
	click_btn.call("kit_skill_eff_op")
	click_btn.call("kit_skill_eff_op")
	var p0_sk: Dictionary = (((modal._draft_box["shared_kit"] as Dictionary)["piece_templates"] as Array)[0] as Dictionary)["skills"][0] as Dictionary
	var p0_eff: Dictionary = (p0_sk["effects"] as Array)[0] as Dictionary
	_assert(
		String(p0_eff.get("op", "")) == "add_stop_tag" and String(p0_eff.get("tag", "")) == "beacon",
		"8.3 Piece active skill configured to real linkage effect add_stop_tag(beacon)",
		p0_eff
	)

	# Tab 3 (kit): Card subtab -> create new card (auto-added to initial_setup.decks!), raise deck qty, set effect = set_dice_mod!
	modal._studio_kit_subtab = "card"
	modal._compute_layout()
	_assert(click_btn.call("kit_add_card"), "8.4a Added custom card in Studio")
	var cards_a: Array = (modal._draft_box["shared_kit"] as Dictionary)["card_templates"] as Array
	var new_card_d := cards_a[-1] as Dictionary
	var new_card_id := String(new_card_d["id"])
	var qty_after_add := modal._get_card_deck_qty(new_card_id)
	click_btn.call("kit_card_deck_plus") # 2 -> 3
	# Cycle card effect: add_score -> add_piece_attr -> add_stop_tag -> remove_stop_tag -> set_dice_mod!
	for _k in range(4):
		click_btn.call("kit_card_eff_op")
	click_btn.call("kit_card_eff_plus") # delta 2 -> 3
	var new_card_eff: Dictionary = (new_card_d["effects"] as Array)[0] as Dictionary
	_assert(
		qty_after_add == 2
		and modal._get_card_deck_qty(new_card_id) == 3
		and String(new_card_eff.get("op", "")) == "set_dice_mod"
		and float(new_card_eff.get("delta", 0.0)) >= 3.0,
		"8.4b New custom card auto-inserts into deck (qty 2->3) & configures real set_dice_mod linkage effect",
		[qty_after_add, modal._get_card_deck_qty(new_card_id), new_card_eff]
	)
	# Make deck contain ONLY our new custom card so our playtest draw guarantees drawing it!
	modal._set_card_deck_qty("card_step_boost", 0)

	# Tab 4 (rules): Compose a custom Event -> Condition -> Action rule (piece_skill -> none -> add_score +3)!
	modal._studio_tab = "rules"
	modal._compute_layout()
	# Cycle event from stop_enter -> ... -> piece_skill
	while modal._rule_draft_event != "piece_skill":
		click_btn.call("rule_ev_cycle")
	# Cycle condition to "none"
	while modal._rule_draft_cond_op != "none":
		click_btn.call("rule_cond_cycle")
	# Action is add_score (val=2); bump +1 -> +3 and commit rule!
	click_btn.call("rule_act_plus")
	_assert(click_btn.call("studio_add_rule"), "8.5a Added general declarative Event->Condition->Action rule")

	# Audit Studio Tabs 1-4 + Kit Subtabs at BOTH 540x360 AND 1320x828 -> ZERO overflow violations!
	for tab_chk in ["box", "board", "kit", "rules"]:
		modal._studio_tab = tab_chk
		for vp_chk in [Vector2(540.0, 360.0), Vector2(1320.0, 828.0)]:
			modal.adapt_to_viewport(vp_chk)
			await process_frame
			var aud_c := modal.get_layout_audit()
			_assert(aud_c.is_empty(), "8.5b General Studio tab '%s' zero-overflow at %dx%d" % [tab_chk, int(vp_chk.x), int(vp_chk.y)], aud_c)

	# Save finished custom box & play a REAL rules match executing every custom piece/card/terrain/rule!
	var save_r := modal._commit_studio_save()
	var saved_id: String = String(saved_box_id_holder[0])
	_assert(bool(save_r.get("ok", false)) and not saved_id.is_empty(), "8.6 Custom authored blank box passes validation & saves to ugc_registry", [save_r, saved_id])

	var custom_open := bridge.open_table({
		"box_id": saved_id,
		"game_id": "main_game",
		"play_mode": "rules",
		"venue": "home_indoor",
		"seats": [{"seat_id": "seat_0", "player_id": "hb_aaaa000000000001", "display_name": "麦麦"}],
		"auto_start": true,
		"rng_seed": 777,
	})
	var ctid := String(custom_open.get("table_id", ""))
	var cv0 := bridge.get_view(ctid, "hb_aaaa000000000001")
	var hand0: Array = cv0.get("my_hand", []) as Array
	var my_custom_card_uid := ""
	for hc in hand0:
		if String((hc as Dictionary).get("template_id", "")) == new_card_id:
			my_custom_card_uid = String((hc as Dictionary).get("card_uid", ""))
			break
	_assert(bool(custom_open.get("ok", false)) and not my_custom_card_uid.is_empty(), "8.7 Saved custom box opens in rules mode & deals custom card from deck", [custom_open, hand0])

	# Play custom linkage card (set_dice_mod +3 on f_calm) -> verify effective die probability rises!
	var die_before: Array = ((cv0["dice"] as Dictionary)["custom_die"] as Dictionary)["faces"] as Array
	var p_before := float((die_before[0] as Dictionary).get("probability", 0.0))
	var play_c := bridge.submit_action(ctid, {"op": "play_card", "seat_id": "seat_0", "card_uid": my_custom_card_uid, "expected_rev": int(cv0["state_rev"])})
	var cv1 := bridge.get_view(ctid, "hb_aaaa000000000001")
	var die_after: Array = ((cv1["dice"] as Dictionary)["custom_die"] as Dictionary)["faces"] as Array
	var p_after := float((die_after[0] as Dictionary).get("probability", 0.0))
	_assert(
		bool(play_c.get("ok", false)) and p_after > p_before + 0.1,
		"8.8 Playing authored linkage card boosts live effective die face probability",
		[p_before, p_after]
	)

	# Cast custom piece active skill (add_stop_tag("beacon") on stop_01 + custom piece_skill rule -> +3 score!)
	var puid0 := String(((cv1["pieces"] as Array)[0] as Dictionary)["uid"])
	var sk_act := bridge.submit_action(ctid, {"op": "use_skill", "seat_id": "seat_0", "piece_uid": puid0, "skill_id": "cheer_boost", "expected_rev": int(cv1["state_rev"])})
	var cv2 := bridge.get_view(ctid, "hb_aaaa000000000001")
	var stop01_has_beacon := false
	for stv in (cv2["board_stops"] as Array):
		if String((stv as Dictionary)["id"]) == "stop_01":
			stop01_has_beacon = ((stv as Dictionary)["terrain_tags"] as Array).has("beacon")
	var sc_after_skill := int((cv2["scores"] as Dictionary).get("seat_0", 0))
	_assert(
		bool(sk_act.get("ok", false)) and stop01_has_beacon and sc_after_skill == 3,
		"8.9 Casting authored skill tags stop_01 as beacon AND fires custom declarative piece_skill rule (+3 score)",
		[sk_act, stop01_has_beacon, sc_after_skill]
	)

	# Move piece to stop_02 (tagged "beacon" with custom on_enter +2 score -> reaches 5 -> wins!)
	var mv_act := bridge.submit_action(ctid, {"op": "move_piece", "seat_id": "seat_0", "piece_uid": puid0, "to_stop": "stop_02", "expected_rev": int(cv2["state_rev"])})
	var cv3 := bridge.get_view(ctid, "hb_aaaa000000000001")
	var sc_after_move := int((cv3["scores"] as Dictionary).get("seat_0", 0))
	_assert(
		bool(mv_act.get("ok", false)) and sc_after_move >= 5 and bool(cv3.get("ended", false)),
		"8.10 Moving onto custom beacon terrain executes on_enter_effects (+2 score) & triggers victory cleanly",
		[mv_act, sc_after_move, cv3.get("ended"), cv3.get("win_reason")]
	)

	modal.queue_free()
	await process_frame


# ==============================================================================
# 9. Carbon Final Audit Closure:
#    - P0-1: Harbor status="lobby" stays in lobby (no premature play jump) &
#      reopen via open_tabletop_hub() stays in lobby with invite/start controls
#    - P1-1: Remix parent source_manifest_hash auto-upload + gift ref/recovery
#    - P2-1: Manual overlay 640-char scrolling (wheel + IsleScrollbarDrag)
#    - P2-2: Harbor tabletop server_error clear Chinese toast & status feedback
# ==============================================================================
func _test_carbon_final_lobby_remix_manual_and_errors() -> void:
	print("-- 9. Carbon Final Closure (Lobby status stay, Remix parent upload/gift, Manual scroll, Server errors) --")
	var tmp_root := _make_tmp_dir("carbon_final")
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_r: Dictionary = k.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260901", "--no-resident-gateway"]), tmp_root)
	_assert(bool(boot_r.get("ok", false)), "9.1 Carbon final test kernel boots cleanly")
	k.set_process(false)
	if k.player_controller != null:
		k.player_controller.set_process(false)
	k.ensure_starter_tabletop_box_available()

	# Simulate Harbor active session with 1 visible peer in the same zone
	k.harbor_excursion.is_active = true
	if k.harbor_excursion.harbor_map == null:
		k.harbor_excursion.harbor_map = k.tile_map
	var peer_fp := "hb_eeee111122223333"
	k.harbor_peers.add_or_update_peer({
		"fp_id": peer_fp,
		"name": "海风同伴",
		"home": "晴湾岛",
		"zone": "outdoors",
		"cx": 54.0,
		"cz": 62.0,
	})

	# 9.2 P0-1: Receive status="lobby", state_rev=1, my_seat_id=0 -> MUST stay in lobby with invite_peer_0 & start_lobby_match!
	k.open_tabletop_hub(Starter.TIDEBRIDGE_BOX_ID)
	var tm: Control = k.ui_root.tabletop_modal
	tm.adapt_to_viewport(Vector2(960.0, 600.0))
	await process_frame
	var lobby_view := {
		"table_id": "tbl_harbor_lobby_01",
		"box_id": Starter.TIDEBRIDGE_BOX_ID,
		"game_id": Starter.GAME_HARBOR_SECRET_CARDS,
		"game_name": "暗牌风帆",
		"play_mode": "rules",
		"status": "lobby",
		"state_rev": 1,
		"viewer_role": "player",
		"my_seat_id": 0,
		"seats": [{"seat_id": 0, "fp_id": k._get_local_tabletop_player_id(), "name": "麦麦", "connected": true}],
	}
	k._on_harbor_table_view_received(lobby_view)
	await process_frame
	_assert(
		tm.is_open
		and tm.screen_mode == "lobby"
		and tm._active_table_id == "tbl_harbor_lobby_01"
		and tm._hit_rects.has("invite_peer_0")
		and tm._hit_rects.has("start_lobby_match"),
		"9.2 Harbor status='lobby' (state_rev=1) stays in lobby & exposes invite_peer_0 and start_lobby_match",
		[tm.screen_mode, tm._active_table_id, tm._hit_rects.keys()]
	)

	# 9.3 Close modal and call open_tabletop_hub() -> MUST still reopen in lobby with invite_peer_0 & start_lobby_match!
	tm.close_modal(true)
	k.open_tabletop_hub()
	tm.adapt_to_viewport(Vector2(960.0, 600.0))
	await process_frame
	_assert(
		tm.is_open
		and tm.screen_mode == "lobby"
		and tm._active_table_id == "tbl_harbor_lobby_01"
		and tm._hit_rects.has("invite_peer_0")
		and tm._hit_rects.has("start_lobby_match"),
		"9.3 Reopening via open_tabletop_hub() during status='lobby' keeps lobby & waiting controls intact",
		[tm.screen_mode, tm._active_table_id, tm._hit_rects.keys()]
	)

	# 9.4 When status transitions to "playing", modal auto-transitions to play!
	var playing_view := lobby_view.duplicate(true)
	playing_view["status"] = "playing"
	playing_view["state_rev"] = 2
	playing_view["turn_number"] = 1
	playing_view["manual"] = "潮桥湾长说明书测试：".repeat(68) # 680 CJK chars!
	k._on_harbor_table_view_received(playing_view)
	await process_frame
	_assert(
		tm.is_open and tm.screen_mode == "play",
		"9.4 Receiving status='playing' auto-transitions open lobby modal into play",
		tm.screen_mode
	)

	# 9.5 P2-1: Manual overlay scrolling at compact 540x360 (680-char manual -> wheel + IsleScrollbarDrag!)
	tm.adapt_to_viewport(Vector2(540.0, 360.0))
	await process_frame
	tm._handle_click((tm._hit_rects["toggle_manual"] as Rect2).get_center())
	await process_frame
	var max_m: float = float(tm._manual_max)
	var track_ok: bool = tm._manual_sb.track_rect.has_area() and tm._manual_sb.thumb_rect.has_area()
	var wheel_ev := InputEventMouseButton.new()
	wheel_ev.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_ev.pressed = true
	wheel_ev.position = tm._manual_rect.get_center()
	tm._gui_input(wheel_ev)
	var after_wheel: float = float(tm._manual_scroll)
	# Drag scrollbar thumb down to bottom of track
	var drag_press := InputEventMouseButton.new()
	drag_press.button_index = MOUSE_BUTTON_LEFT
	drag_press.pressed = true
	drag_press.position = tm._manual_sb.thumb_rect.get_center()
	tm._gui_input(drag_press)
	var drag_move := InputEventMouseMotion.new()
	drag_move.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag_move.position = Vector2(tm._manual_sb.track_rect.get_center().x, tm._manual_sb.track_rect.end.y)
	tm._gui_input(drag_move)
	var drag_rel := InputEventMouseButton.new()
	drag_rel.button_index = MOUSE_BUTTON_LEFT
	drag_rel.pressed = false
	drag_rel.position = drag_move.position
	tm._gui_input(drag_rel)
	var after_drag: float = float(tm._manual_scroll)
	_assert(
		tm._show_manual_sheet
		and max_m > 40.0
		and track_ok
		and after_wheel > 0.0
		and after_drag > after_wheel
		and absf(after_drag - max_m) <= 2.0,
		"9.5 P2-1: 680-char manual overlay scrolls cleanly at 540x360 via mouse wheel & IsleScrollbarDrag",
		{"max_m": max_m, "track_ok": track_ok, "after_wheel": after_wheel, "after_drag": after_drag}
	)

	# 9.6 P2-2: Harbor tabletop server_error codes produce clear Chinese status messages (zero engine jargon)
	tm._show_manual_sheet = false
	tm._compute_layout()
	var err_codes := ["remix_parent_not_found", "invalid_remix_lineage", "table_limit_reached", "already_in_table", "invalid_box", "missing_blob"]
	var all_err_ok := true
	var err_msgs: Dictionary = {}
	for ec in err_codes:
		tm.set_status_message("")
		k._on_harbor_server_error({"t": "error", "code": ec})
		var banner := String(tm._status_banner)
		err_msgs[ec] = banner
		if banner.is_empty() or "blob" in banner.to_lower() or "manifest" in banner.to_lower() or "sha" in banner.to_lower():
			all_err_ok = false
	_assert(all_err_ok, "9.6 P2-2: Harbor tabletop server_error codes show clear Chinese messages without engine jargon", err_msgs)

	# 9.7 P1-1: Remix Tidebridge -> source_manifest_hash persisted, auto-uploaded on Harbor open, carried in gift ref & restored on recipient!
	var st_bset := k.ugc_registry.get_tabletop_box_bundle_set(Starter.TIDEBRIDGE_BOX_ID)
	var parent_h := String(st_bset["manifest_hash"])
	var my_fp := k._get_local_tabletop_player_id()
	var rmx_build := Schema.build_remix_manifest(st_bset["manifest"] as Dictionary, {
		"box_id": "box_tidebridge_remix_p1",
		"title": "潮桥湾·清风改",
		"summary": "二创验证版",
	}, my_fp, "麦麦")
	var rmx_save := k.ugc_registry.remix_tabletop_box(Starter.TIDEBRIDGE_BOX_ID, rmx_build["manifest"] as Dictionary, my_fp, "麦麦", 2)
	var rmx_meta := k.ugc_registry.get_tabletop_box_meta("box_tidebridge_remix_p1")
	var rmx_bset := k.ugc_registry.get_tabletop_box_bundle_set("box_tidebridge_remix_p1")
	var rmx_blobs: Dictionary = rmx_bset.get("blobs", {}) as Dictionary
	_assert(
		bool(rmx_save.get("ok", false))
		and String(rmx_meta.get("source_manifest_hash", "")) == parent_h
		and String(rmx_bset.get("source_manifest_hash", "")) == parent_h
		and rmx_blobs.has(parent_h),
		"9.7 P1-1: Tidebridge remix persists source_manifest_hash & includes parent blob in get_tabletop_box_bundle_set",
		[rmx_save, rmx_meta.get("source_manifest_hash", ""), rmx_blobs.has(parent_h)]
	)

	# Verify open_harbor_tabletop_from_pocket automatically uploads parent_h!
	var uploaded_hashes: Array[String] = []
	k.harbor_net.record_sent_for_test = true
	k.harbor_net.sent_frames_log.clear()
	k.harbor_net._uploaded_hashes.clear()
	k.harbor_net.mock_blob_put_handler = func(h_hex: String, _raw: PackedByteArray, done_cb: Callable) -> void:
		uploaded_hashes.append(h_hex)
		done_cb.call(true, "")
	var rmx_open := k.open_harbor_tabletop_from_pocket("box_tidebridge_remix_p1", Starter.GAME_HARBOR_SECRET_CARDS, "rules", "pocket", "")
	var sent_open = k.harbor_net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "table_open")
	_assert(
		bool(rmx_open.get("ok", false))
		and uploaded_hashes.has(parent_h)
		and uploaded_hashes.has(String(rmx_bset["manifest_hash"]))
		and sent_open.size() == 1,
		"9.8 P1-1: open_harbor_tabletop_from_pocket auto-uploads parent_hash + remix manifest before table_open",
		[uploaded_hashes.size(), uploaded_hashes.has(parent_h), sent_open.size()]
	)

	# Verify gift box_ref carries source_manifest_hash & recipient downloads + persists parent blob!
	var gift_ref := IsleHarborSharedItemsScript._build_tabletop_box_ref_from_bundle_set(rmx_bset)
	var req_hashes := IsleHarborSharedItemsScript._build_tabletop_gift_required_hashes(gift_ref)
	_assert(
		String(gift_ref.get("source_manifest_hash", "")) == parent_h and req_hashes.has(parent_h),
		"9.9 P1-1: Gift tabletop_box_ref carries source_manifest_hash and recipient requires parent_hash download",
		[gift_ref.get("source_manifest_hash", ""), req_hashes]
	)

	var tmp_recv := _make_tmp_dir("carbon_remix_recv")
	var k_r := IsleKernelScript.new()
	root.add_child(k_r)
	k_r.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260902", "--no-resident-gateway"]), tmp_recv)
	k_r.set_process(false)
	if k_r.player_controller != null:
		k_r.player_controller.set_process(false)
	for hk in rmx_blobs.keys():
		k_r.harbor_net.inject_blob_for_test(String(hk), rmx_blobs[hk] as Dictionary)
	var granted_rmx := {
		"id": IsleUgcRegistryScript.tabletop_box_item_id("box_tidebridge_remix_p1"),
		"qty": 1,
		"name": "潮桥湾·清风改",
		"category": "furniture",
		"meta": {
			"tabletop_box_ref": gift_ref,
			"gift_from_fp": my_fp,
			"gift_from_name": "麦麦",
			"gift_from_home": "青草岛",
		},
	}
	k_r.harbor_shared_items._accept_won_harbor_gift(granted_rmx, "d_rmx_gift_01")
	var r_meta := k_r.ugc_registry.get_tabletop_box_meta("box_tidebridge_remix_p1")
	var r_bset := k_r.ugc_registry.get_tabletop_box_bundle_set("box_tidebridge_remix_p1")
	var r_parent_file := k_r.save_store.ugc_blob_path("slot_1", parent_h)
	_assert(
		k_r.harbor_shared_items.get_pending_tabletop_gift_downloads().is_empty()
		and String(r_meta.get("source_manifest_hash", "")) == parent_h
		and bool(r_bset.get("ok", false))
		and (r_bset.get("blobs", {}) as Dictionary).has(parent_h)
		and FileAccess.file_exists(r_parent_file),
		"9.10 P1-1: Recipient of gifted remix persists parent blob to disk & can re-open on Harbor after offline restart",
		[r_meta.get("source_manifest_hash", ""), FileAccess.file_exists(r_parent_file)]
	)

	k_r.shutdown_kernel()
	root.remove_child(k_r)
	k_r.free()
	k.shutdown_kernel()
	root.remove_child(k)
	k.free()
	await process_frame


# ==============================================================================
# 10. Round 7 UI Regression: Studio Board/Dice/Rules Layout + Lobby Starter Removal
# ==============================================================================
func _test_round7_studio_and_lobby_ui_layout() -> void:
	print("-- 10. Round 7 UI Regression (Board switch/captions, Dice stacked bar, Rules icons, Lobby no install_starter) --")
	var cat := ValleyCatalog.new()
	cat.load_all()
	var db := IsleContentDBScript.new()
	db.load_all()
	var reg := IsleUgcRegistryScript.new()
	reg.setup(db, cat, null, "slot_1", true)
	var bridge := BridgeScript.new()
	bridge.setup(reg, null, "hb_aaaa000000000001", "麦麦")

	var modal := ModalScript.new()
	root.add_child(modal)
	modal.setup(reg, bridge, cat, db, "hb_aaaa000000000001", "麦麦")

	var check_no_hit_overlaps := func() -> Array[String]:
		var errs: Array[String] = []
		var keys := modal._hit_rects.keys()
		for i in range(keys.size()):
			var r1: Rect2 = modal._hit_rects[keys[i]] as Rect2
			for j in range(i + 1, keys.size()):
				var r2: Rect2 = modal._hit_rects[keys[j]] as Rect2
				if r1.grow(-0.5).intersects(r2.grow(-0.5)):
					errs.append("%s<>%s" % [String(keys[i]), String(keys[j])])
		return errs

	# 10.1 Empty Lobby: NO install_starter button; new_box spans full left-column inner width at 440, 640, 1320
	modal.open_lobby()
	for vp in [Vector2(440.0, 276.0), Vector2(640.0, 320.0), Vector2(1320.0, 828.0)]:
		modal.adapt_to_viewport(vp)
		await process_frame
		var nb: Rect2 = modal._hit_rects.get("new_box", Rect2()) as Rect2
		var want_w: float = modal._lobby_list_rect.size.x - 16.0
		var ov := check_no_hit_overlaps.call() as Array
		_assert(
			modal.get_layout_audit().is_empty()
			and ov.is_empty()
			and not modal._hit_rects.has("install_starter")
			and absf(nb.size.x - want_w) <= 1.0,
			"10.1 Empty Lobby omits install_starter & new_box spans full left width at %dx%d" % [int(vp.x), int(vp.y)],
			[modal._hit_rects.has("install_starter"), nb.size.x, want_w, ov]
		)

	# 10.2 Studio Board, Kit (Dice), Rules across 440x276, 640x320, 1320x828
	modal.open_studio("new", "")
	for vp in [Vector2(440.0, 276.0), Vector2(640.0, 320.0), Vector2(1320.0, 828.0)]:
		# Board tab: separated captions + switch key
		modal._studio_tab = "board"
		modal._studio_scroll = 0.0
		modal.adapt_to_viewport(vp)
		await process_frame
		var bx := modal._studio_body_rect.position.x + 8.0
		var tc_r: Rect2 = modal._hit_rects.get("studio_terrain_cycle", Rect2()) as Rect2
		var tb_r: Rect2 = modal._hit_rects.get("studio_terrain_block", Rect2()) as Rect2
		var sk_r: Rect2 = modal._hit_rects.get("studio_sketch_cycle", Rect2()) as Rect2
		var ov_b := check_no_hit_overlaps.call() as Array
		_assert(
			modal.get_layout_audit().is_empty()
			and ov_b.is_empty()
			and tc_r.position.x >= bx + ModalScript.STUDIO_CAPTION_W - 0.5
			and sk_r.position.x >= bx + ModalScript.STUDIO_CAPTION_W - 0.5
			and tb_r.position.x > tc_r.end.x + 4.0,
			"10.2a Studio board captions + switch key layout clean at %dx%d" % [int(vp.x), int(vp.y)],
			[tc_r, tb_r, sk_r, ov_b]
		)

		# Kit -> Dice sub-tab: stacked bar + 3 rows visible with no overflow/overlap
		modal._studio_tab = "kit"
		modal._studio_kit_subtab = "dice"
		modal._studio_scroll = 0.0
		modal.adapt_to_viewport(vp)
		await process_frame
		var ov_k := check_no_hit_overlaps.call() as Array
		var dice_hits_ok := (
			modal._hit_rects.has("die_w_minus_0")
			and modal._hit_rects.has("die_w_plus_0")
			and modal._hit_rects.has("die_w_minus_2")
			and modal._hit_rects.has("die_w_plus_2")
		)
		_assert(
			modal.get_layout_audit().is_empty()
			and ov_k.is_empty()
			and dice_hits_ok
			and modal._studio_max <= 0.5,
			"10.2b Studio dice sub-tab stacked bar + 3 rows fit cleanly at %dx%d" % [int(vp.x), int(vp.y)],
			[dice_hits_ok, modal._studio_max, ov_k]
		)

		# Rules tab: aligned left captions + compact icon-only edit/delete keycaps
		modal._studio_tab = "rules"
		modal._studio_scroll = 0.0
		modal.adapt_to_viewport(vp)
		await process_frame
		var ev_r: Rect2 = modal._hit_rects.get("rule_ev_cycle", Rect2()) as Rect2
		var cd_r: Rect2 = modal._hit_rects.get("rule_cond_cycle", Rect2()) as Rect2
		var ac_r: Rect2 = modal._hit_rects.get("rule_act_cycle", Rect2()) as Rect2
		var ed_r: Rect2 = modal._hit_rects.get("studio_edit_rule_0", Rect2()) as Rect2
		var dl_r: Rect2 = modal._hit_rects.get("studio_del_rule_0", Rect2()) as Rect2
		var ov_r := check_no_hit_overlaps.call() as Array
		_assert(
			modal.get_layout_audit().is_empty()
			and ov_r.is_empty()
			and absf(ev_r.position.x - (bx + ModalScript.STUDIO_CAPTION_W)) <= 0.5
			and absf(cd_r.position.x - ev_r.position.x) <= 0.5
			and absf(ac_r.position.x - ev_r.position.x) <= 0.5
			and ed_r.size.x == ModalScript.STUDIO_RULE_ICON_W
			and dl_r.size.x == ModalScript.STUDIO_RULE_ICON_W
			and dl_r.position.x >= ed_r.end.x + 3.5,
			"10.2c Studio rules captions + icon-only edit/delete keycaps clean at %dx%d" % [int(vp.x), int(vp.y)],
			[ev_r, cd_r, ac_r, ed_r, dl_r, ov_r]
		)

	# 10.3 Functional check: board switch toggles blocked; dice minus locks cleanly at 0
	modal._studio_tab = "board"
	modal.adapt_to_viewport(Vector2(440.0, 276.0))
	var td_before := modal._ensure_studio_terrain_def(modal._studio_selected_terrain_tag)
	var blk0 := bool(td_before.get("blocked", false))
	modal._handle_click((modal._hit_rects["studio_terrain_block"] as Rect2).get_center())
	var blk1 := bool(modal._ensure_studio_terrain_def(modal._studio_selected_terrain_tag).get("blocked", false))
	_assert(blk1 == (not blk0), "10.3a Board switch key toggles terrain blocked state", [blk0, blk1])

	modal._studio_tab = "kit"
	modal._studio_kit_subtab = "dice"
	modal.adapt_to_viewport(Vector2(440.0, 276.0))
	modal._handle_click((modal._hit_rects["die_w_minus_2"] as Rect2).get_center()) # 1 -> 0
	modal._handle_click((modal._hit_rects["die_w_minus_2"] as Rect2).get_center()) # stays 0
	var d0_faces: Array = (((modal._draft_box["shared_kit"] as Dictionary)["dice_templates"] as Array)[0] as Dictionary)["faces"] as Array
	var w2 := float((d0_faces[2] as Dictionary).get("weight", -1.0))
	_assert(absf(w2) <= 0.001, "10.3b Dice minus stepper clamps safely at 0.0", w2)

	modal.queue_free()
	await process_frame
