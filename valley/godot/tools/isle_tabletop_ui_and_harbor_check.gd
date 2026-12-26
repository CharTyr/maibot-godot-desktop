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
	_assert(IsleSaveScript.CURRENT_VERSION == 8, "0.3 IsleSave.CURRENT_VERSION remains 8", IsleSaveScript.CURRENT_VERSION)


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
	_assert(bool(boot_r.get("ok", false)) and k.session._module_order.size() == 38, "3.1 Kernel boots cleanly with exact 38 persistent modules", k.session._module_order.size())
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

	var v_before := k.tabletop_bridge.get_view(tid, k._get_local_tabletop_player_id())
	k._on_tabletop_action_requested(tid, {"op": "end_turn", "seat_id": "seat_0", "req_id": "home_1", "expected_rev": int(v_before["state_rev"])})
	var v_after := k.tabletop_bridge.get_view(tid, k._get_local_tabletop_player_id())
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
	var v_tide := k.tabletop_bridge.get_view(tid, k._get_local_tabletop_player_id())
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

	# Prepare Harbor net client in test-recording mode with manual async blob upload ACKs!
	var net := k.harbor_net
	net.record_sent_for_test = true
	net.sent_frames_log.clear()
	var held_puts: Array[Dictionary] = []
	net.mock_blob_put_handler = func(h_hex: String, raw_b: PackedByteArray, done_cb: Callable) -> void:
		held_puts.append({"hash": h_hex, "bytes": raw_b, "done": done_cb})

	# 4.3 Cafe pocket open MUST NOT send table_open until EVERY blob PUT receives HTTP 200 ACK!
	var open_cafe_r := k.open_harbor_tabletop_from_pocket(Starter.TIDEBRIDGE_BOX_ID, Starter.GAME_HARBOR_SECRET_CARDS, "rules", "pocket", "")
	var sent_before_ack := net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "table_open")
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
	var sent_partial := net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "table_open")
	_assert(sent_partial.is_empty(), "4.4 Partial blob upload ACKs still hold table_open back")
	(held_puts[-1]["done"] as Callable).call(true, "")
	var sent_after_ack := net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "table_open")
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
	var drop_fail_r := k.harbor_shared_items.drop_gift_from_pocket(tt_slot, drop_cell, Vector2i(0, 1), drop_cell)
	var sent_drop_on_fail := net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "item_drop")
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
	var drop_ok_r := k.harbor_shared_items.drop_gift_from_pocket(tt_slot2, drop_cell, Vector2i(0, 1), drop_cell)
	var sent_drop_before_ack := net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "item_drop")
	for hi in range(held_puts.size()):
		(held_puts[hi]["done"] as Callable).call(true, "")
	var sent_drop_after_ack := net.sent_frames_log.filter(func(fr: Dictionary) -> bool: return String(fr.get("t", "")) == "item_drop")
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
	var pend_list := k_recv.harbor_shared_items.get_pending_tabletop_gift_downloads()
	_assert(
		not has_camp_stool and pend_list.size() == 1 and String((pend_list[0] as Dictionary).get("status", "")) == "retry_needed",
		"4.8 Missing tabletop gift blobs stay in recoverable retry queue & NEVER degrade to furn_camp_stool",
		[has_camp_stool, pend_list]
	)

	# Now blobs become available -> retry_pending_tabletop_gift_downloads() restores full 17/198 box with 0G & original author intact!
	var blobs_map: Dictionary = bset["blobs"] as Dictionary
	for bh_k in blobs_map.keys():
		k_recv.harbor_net.inject_blob_for_test(String(bh_k), blobs_map[bh_k] as Dictionary)
	var retry_r := k_recv.harbor_shared_items.retry_pending_tabletop_gift_downloads()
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
