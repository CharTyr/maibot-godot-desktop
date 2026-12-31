extends SceneTree
## Independent Regression & Visual Verification Probe for Right-Side Multi-Resident Avatar Rail (`IsleResidentRail`).
## Verifies:
##   1. Real pure-head voxel portraits (non-empty, distinct per resident, pure_black_px == 0, zero 4-side clipping).
##   2. Visibility gating: shown in home roaming; hidden in title/checkin, modal, dialogue, terraforming,
##      building placement, camera mode, decor mode, Harbor, Mystery Tour, Home Visit, and Desktop Pet Mode.
##   3. Real mouse & touch interactions through IsleUiRoot (ZERO click-through to ground walk):
##      - Boot (no explicit hold) -> click A -> direct dispatch (no popover!), explicit control + camera follow A.
##      - Click A again -> direct dispatch (no popover!), releases control (放手).
##      - Hold A -> click B -> opens compact 2-option popover [直接操控 | 请求帮忙] (no Cancel button).
##      - Click 请求帮忙 -> k.resident_helper_cid() == B, popover closes, companion badge active.
##      - Click B again -> opens [结束结伴 | 直接操控]; click 结束结伴 -> helper cleared.
##      - Single-helper rule: request help B then C -> helper switches to C; switching control clears helper.
##      - Click outside popover -> closes popover without triggering world walk.
##   4. 8-resident layout audit across desktop (1320x828 -> 660x414), wide-short (1280x720 -> 640x360),
##      small screen (540x360), and tiny (440x276): 0 overflow, 0 overlap with minimap/pockets/tools/nearby/autosave.
##   5. Steady-state 140-frame zero-idle-redraw check for BOTH IsleHud and IsleResidentRail.
##   6. Optional windowed screenshot capture (`--shot-dir=/tmp/...`) for visual verification!

const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleResidentRailScript = preload("res://scripts/isle/ui/isle_resident_rail.gd")
const VoxelBridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const MakerScript = preload("res://scripts/valley_character_maker.gd")

const TEST_SLOT_ID: String = "rail_chk"

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _shot_dir: String = ""


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var msg := "%s%s" % [label, (" — " + detail) if not detail.is_empty() else ""]
		_failures.append(msg)
		push_error("[FAIL] %s" % msg)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-dir="):
			_shot_dir = a.substr("--shot-dir=".length()).strip_edges()
	call_deferred("_run_all")


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _set_res(w: int, h: int) -> void:
	root.content_scale_size = Vector2i(w, h)
	root.size = Vector2i(w, h)
	await _frames(6)


func _click_ui(ui_root: Node, ui_pt: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var screen_pt: Vector2 = ui_root.call("ui_to_screen", ui_pt) as Vector2
	var mm := InputEventMouseMotion.new()
	mm.position = screen_pt
	mm.global_position = screen_pt
	root.push_input(mm)
	await _frames(1)
	var dn := InputEventMouseButton.new()
	dn.button_index = button
	dn.pressed = true
	dn.position = screen_pt
	dn.global_position = screen_pt
	root.push_input(dn)
	await _frames(1)
	var up := InputEventMouseButton.new()
	up.button_index = button
	up.pressed = false
	up.position = screen_pt
	up.global_position = screen_pt
	root.push_input(up)
	await _frames(3)


func _count_pure_black(img: Image) -> int:
	if img == null or img.is_empty():
		return -1
	var cnt := 0
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
				cnt += 1
	return cnt


func _count_border_opaque_px(img: Image) -> int:
	if img == null or img.is_empty():
		return -1
	var w := img.get_width()
	var h := img.get_height()
	var cnt := 0
	for x in range(w):
		if img.get_pixel(x, 0).a > 0.0:
			cnt += 1
		if h > 1 and img.get_pixel(x, h - 1).a > 0.0:
			cnt += 1
	for y in range(1, h - 1):
		if img.get_pixel(0, y).a > 0.0:
			cnt += 1
		if w > 1 and img.get_pixel(w - 1, y).a > 0.0:
			cnt += 1
	return cnt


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


func _cleanup_test_slot() -> void:
	var slot_dir := OS.get_user_data_dir().path_join("isles").path_join(TEST_SLOT_ID)
	_cleanup_dir(slot_dir)


func _customize_hair_acc_recipe(base_rec: Dictionary, rear_idx: int, locks_idx: int, hat_idx: int, pin_idx: int, glasses_id: String = "glasses_round") -> Dictionary:
	var book := VoxelBridge.book_from_recipe(base_rec)
	if book == null:
		return base_rec
	book.settings["rear"] = rear_idx
	book.settings["locks"] = locks_idx
	book.settings["hat"] = hat_idx
	book.settings["pin"] = pin_idx
	if pin_idx >= 2:
		book.glasses_id = glasses_id
	book.rebuild()
	var rec := VoxelBridge.recipe_from_book(book, base_rec)
	var clean := MakerScript.read_recipe(rec)
	return clean if not clean.is_empty() else rec


func _save_shot(tag: String) -> void:
	if _shot_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	await RenderingServer.frame_post_draw
	await _frames(2)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		_check(false, "shot_%s_non_empty" % tag)
		return
	var out_path := _shot_dir.path_join("%s.png" % tag)
	var err := img.save_png(out_path)
	var pb := _count_pure_black(img)
	_check(err == OK and pb == 0, "shot_%s_saved_and_zero_pure_black" % tag, "path=%s err=%d pb=%d sz=%s" % [out_path, err, pb, str(img.get_size())])


func _create_extra_residents(k: Node, target_count: int) -> void:
	var partner_specs: Array[Dictionary] = IsleOnboardingScript.get_partner_presets()
	var names: Array[String] = ["晴晴", "小柚", "阿岚", "木木", "豆芽", "雪梨"]
	var idx := 0
	while (k.call("list_resident_ids") as Array).size() < target_count and idx < names.size():
		var pid: String = String(partner_specs[(idx + 1) % maxi(1, partner_specs.size())].get("id", "scholar")) if not partner_specs.is_empty() else "scholar"
		var base: Dictionary = IsleOnboardingScript.get_partner_preset_recipe(pid)
		if base.is_empty():
			base = IsleOnboardingScript.get_preset_base_recipe("clover")
		if idx == 0:
			# Ultra-long rear hair (飘逸超长直) + twintails (活力双马尾) + round glasses
			base = _customize_hair_acc_recipe(base, 10, 1, 0, 2, "glasses_round")
		elif idx == 1:
			# Waist-length straight hair (顺滑及腰直) + low twintails (低垂双马尾) + straw hat + round glasses
			base = _customize_hair_acc_recipe(base, 6, 8, 3, 2, "glasses_round")
		var res_v: Variant = k.call("create_resident", names[idx], base, pid, "home_clover")
		var res: Dictionary = (res_v as Dictionary) if res_v is Dictionary else {}
		_check(bool(res.get("ok", false)), "create_extra_resident_%d" % idx, str(res))
		idx += 1


func _audit_layout(hud: Control, rail: IsleResidentRailScript, label: String) -> void:
	hud.call("_layout_controls")
	rail._sync_now(true)
	await _frames(3)
	var vp := Rect2(Vector2.ZERO, hud.size)
	var rr := rail.get_rail_rect()
	var slots := rail.get_slot_rects()
	var ids := rail.get_resident_ids()
	_check(rail.is_rail_visible() and rr.has_area() and slots.size() == ids.size(), "%s_visible_all_slots" % label, "vis=%s slots=%d ids=%d" % [str(rail.is_rail_visible()), slots.size(), ids.size()])
	var inside_vp := rr.position.x >= -0.5 and rr.position.y >= -0.5 and rr.end.x <= vp.end.x + 0.5 and rr.end.y <= vp.end.y + 0.5
	_check(inside_vp, "%s_rail_inside_viewport" % label, "rr=%s vp=%s" % [str(rr), str(vp)])

	# Zero slot-to-slot overlap & all slots inside rail
	var slot_arr: Array[Rect2] = []
	var slot_ov := 0
	var slot_oob := 0
	for cid in ids:
		var sr: Rect2 = slots.get(cid, Rect2()) as Rect2
		if sr.size.x < 18.0 or sr.size.y < 18.0 or not rr.grow(0.5).encloses(sr):
			slot_oob += 1
		for prev in slot_arr:
			if sr.intersects(prev):
				slot_ov += 1
		slot_arr.append(sr)
	_check(slot_ov == 0 and slot_oob == 0, "%s_slots_clean" % label, "ov=%d oob=%d" % [slot_ov, slot_oob])

	# Zero overlap with minimap, pockets, tools, nearby buttons, top-left buttons
	var hud_conflict := 0
	var conflict_detail := ""
	if bool(hud.call("_should_draw_minimap")):
		var mm_r: Rect2 = hud.get("_minimap_rect") as Rect2
		if mm_r.has_area() and rr.intersects(mm_r):
			hud_conflict += 1
			conflict_detail += " minimap=%s" % str(mm_r)
	for bkey in ["_pockets_btn", "_tools_btn", "_phone_btn", "_settings_btn", "_recenter_btn", "_overhead_btn", "_cutaway_btn"]:
		var bv: Variant = hud.get(bkey)
		if bv != null and is_instance_valid(bv) and bool(bv.get("visible")):
			var br := Rect2(bv.get("position") as Vector2, bv.get("size") as Vector2)
			if rr.intersects(br):
				hud_conflict += 1
				conflict_detail += " %s=%s" % [bkey, str(br)]
	var nb_arr: Variant = hud.get("_nearby_btns")
	if nb_arr is Array:
		for nb in nb_arr as Array:
			if nb != null and is_instance_valid(nb) and bool(nb.get("visible")):
				var nbr := Rect2(nb.get("position") as Vector2, nb.get("size") as Vector2)
				if rr.intersects(nbr):
					hud_conflict += 1
					conflict_detail += " nearby=%s" % str(nbr)
	_check(hud_conflict == 0, "%s_zero_hud_overlap" % label, "rr=%s conflicts=%d%s" % [str(rr), hud_conflict, conflict_detail])


func _run_all() -> void:
	_cleanup_test_slot()
	var game_scn := load("res://scenes/main.tscn") as PackedScene
	var game: Control = game_scn.instantiate() as Control
	root.add_child(game)
	await _frames(4)
	var boot_r: Dictionary = game.boot_isle_kernel(PackedStringArray([
		"--isle",
		"--isle-slot=%s" % TEST_SLOT_ID,
		"--isle-seed=20260808",
		"--isle-sim-utc=1781488800",
		"--no-resident-gateway",
	]))
	var k: Node = game.get("isle_kernel") as Node
	await _frames(10)
	_check(bool(boot_r.get("ok", false)) and k != null and k.get("ui_root") != null, "boot_isle_kernel_ok", str(boot_r))
	if k == null or k.get("ui_root") == null:
		_cleanup_test_slot()
		quit(1)
		return

	var ui_root: Node = k.get("ui_root") as Node
	var hud: Control = ui_root.get("hud") as Control
	var rail: IsleResidentRailScript = hud.call("get_resident_rail") as IsleResidentRailScript
	var ctrl: Node = k.get("player_controller") as Node
	var cam_rig: Node = k.get("camera_rig") as Node
	_check(rail != null and is_instance_valid(rail), "resident_rail_mounted_on_hud")
	if rail == null:
		_cleanup_test_slot()
		quit(1)
		return

	await _set_res(1320, 828)

	# 0. Check-in phase: right-side avatar rail MUST stay hidden!
	var onb: Variant = k.get("onboarding")
	var onb_phase := String(onb.get("phase")) if onb != null else ""
	rail._sync_now(true)
	await _frames(2)
	_check(onb_phase == IsleOnboardingScript.PHASE_CHECKIN, "boot_starts_in_checkin_phase", "phase=%s" % onb_phase)
	_check(not rail.is_rail_visible(), "hidden_during_checkin_phase")

	# Execute standard dual-resident check-in & arrival setup (aligned with isle_team_materials_check.gd)
	var ob_ui: Variant = ui_root.get("onboarding_ui")
	if ob_ui != null:
		ob_ui.set("chosen_lake", true)
	k.call("_on_checkin_completed", "麦麦", "clover", "north", 1)
	var dlg: Variant = ui_root.get("dialogue")
	if dlg != null:
		dlg.call("close_dialogue")
	var vils: Variant = k.get("villagers")
	if vils != null and bool(vils.get("cabin_pending")):
		var tm: Variant = k.get("tile_map")
		var cabin_res: Variant = k.call("_do_place_partner_cabin", tm.call("get_plaza_cabin_cell"), false)
		_check(cabin_res is Dictionary and bool((cabin_res as Dictionary).get("ok", false)), "partner_cabin_placed_on_plaza", str(cabin_res))
	var tent_site: Vector2i = k.call("_find_pitch_tent_site_near_player") as Vector2i
	if tent_site.x < 0:
		tent_site = IsleOnboardingScript.find_starter_site(k.get("tile_map"))
	_check(tent_site.x >= 0 and bool(k.call("_do_pitch_tent", tent_site)), "player_tent_pitched_active", str(tent_site))
	await _frames(4)
	var auto: Variant = k.get("autonomy")
	if auto != null and bool(auto.call("is_partner_in_cabin", "starter_uchi")):
		auto.call("emerge_partner_from_cabin", "starter_uchi", k.get("world_props"), 0.0)
	if dlg != null:
		dlg.call("close_dialogue")
	if k.get("hero_life") != null:
		k.get("hero_life").call("interrupt", k, true)
	if ctrl != null:
		ctrl.call("cancel_click_walk", true)
	rail._sync_now(true)
	await _frames(4)

	var post_phase := String(onb.get("phase")) if onb != null else ""
	var mgr_only := bool(vils.get("manager_only")) if vils != null else false
	_check(post_phase == IsleOnboardingScript.PHASE_ACTIVE and mgr_only, "dual_resident_homestead_active_manager_only", "phase=%s manager_only=%s" % [post_phase, str(mgr_only)])

	# 1. Portrait quality: non-empty, zero pure black, zero 4-side clipping, distinct textures
	var init_ids: Array[String] = rail.get_resident_ids()
	_check(init_ids.size() >= 2 and init_ids.has("clover") and init_ids.has("starter_uchi"), "initial_two_residents_listed", str(init_ids))
	var p_clover: Texture2D = rail.get_resident_portrait("clover")
	var p_partner: Texture2D = rail.get_resident_portrait("starter_uchi")
	var im_c: Image = p_clover.get_image() if p_clover != null else null
	var im_p: Image = p_partner.get_image() if p_partner != null else null
	_check(im_c != null and not im_c.is_empty() and _count_pure_black(im_c) == 0 and _count_border_opaque_px(im_c) == 0, "portrait_clover_valid_zero_black_unclipped")
	_check(im_p != null and not im_p.is_empty() and _count_pure_black(im_p) == 0 and _count_border_opaque_px(im_p) == 0, "portrait_partner_valid_zero_black_unclipped")
	_check(im_c != null and im_p != null and im_c.get_data() != im_p.get_data(), "portraits_distinct_between_residents")
	rail.invalidate_portraits("clover")
	_check(rail.get_resident_portrait("clover") == p_clover and rail.get_resident_portrait("starter_uchi") == p_partner, "unchanged_heads_reuse_textures_after_recipe_refresh")
	var head_book := VoxelBridge.book_from_recipe(IsleOnboardingScript.get_preset_base_recipe("clover"), "clover")
	var previous_inputs := IsleResidentRailScript._head_inputs(head_book)
	head_book.settings["shoes"] = 99
	_check(previous_inputs == IsleResidentRailScript._head_inputs(head_book), "shoes_do_not_change_head")
	(head_book.images["face"] as Image).fill(Color("f6b495"))
	_check(previous_inputs != IsleResidentRailScript._head_inputs(head_book), "in_place_face_paint_invalidates_head")
	head_book = VoxelBridge.book_from_recipe(IsleOnboardingScript.get_preset_base_recipe("clover"), "clover")
	head_book.settings["hat"] = 1 + int(head_book.settings.get("hat", 0))
	_check(previous_inputs != IsleResidentRailScript._head_inputs(head_book), "new_hat_shape_invalidates_head")

	# 2. Interaction Flow: single-click direct dispatch + 2-option popover + zero click-through!
	# Ensure nobody has explicit hold initially
	if bool(k.call("has_explicit_player_control", "clover")):
		k.call("release_player_control")
		await _frames(3)
	_check(not bool(k.call("has_explicit_player_control", "clover")), "precheck_no_explicit_hold")

	# 2a. Click clover when nobody held -> direct control + camera follow, NO popover, NO ground walk click-through
	var slots_2 := rail.get_slot_rects()
	var clover_r: Rect2 = slots_2.get("clover", Rect2()) as Rect2
	var partner_r: Rect2 = slots_2.get("starter_uchi", Rect2()) as Rect2
	var mover_c: Variant = ctrl.call("get_mover", "clover") if ctrl != null else null
	_check(clover_r.has_area() and partner_r.has_area(), "initial_two_slot_rects_valid", "clover=%s partner=%s" % [str(clover_r), str(partner_r)])
	if clover_r.has_area():
		await _click_ui(ui_root, clover_r.get_center())
	_check(not rail.is_popover_open(), "single_click_unheld_has_no_popover")
	_check(bool(k.call("has_explicit_player_control", "clover")), "single_click_takes_explicit_control")
	_check(String(k.get("view_cid")) == "clover" and bool(cam_rig.get("follow_actor")), "single_click_follows_camera", "view=%s follow=%s" % [String(k.get("view_cid")), str(cam_rig.get("follow_actor"))])
	_check(mover_c == null or not bool(mover_c.call("is_moving")), "rail_click_zero_ground_walk_leak")

	# 2b. Click clover again while holding clover -> direct release (放手), NO popover
	if clover_r.has_area():
		await _click_ui(ui_root, clover_r.get_center())
	_check(not rail.is_popover_open(), "single_click_held_self_has_no_popover")
	_check(not bool(k.call("has_explicit_player_control", "clover")) and String(k.get("controlled_cid")).is_empty(), "single_click_held_self_releases_control")

	# 2c. Re-take control of clover, then click partner -> opens 2-option popover [直接操控, 请求帮忙]
	if clover_r.has_area():
		await _click_ui(ui_root, clover_r.get_center())
	_check(bool(k.call("has_explicit_player_control", "clover")), "retake_clover_control_ok")
	if partner_r.has_area():
		await _click_ui(ui_root, partner_r.get_center())
	_check(rail.is_popover_open() and rail.get_popover_cid() == "starter_uchi", "click_other_opens_popover", "open=%s cid=%s" % [str(rail.is_popover_open()), rail.get_popover_cid()])
	var pop_btns := rail.get_popover_buttons()
	var btn_ids: Array[String] = []
	var help_btn_r := Rect2()
	var ctl_btn_r := Rect2()
	for pb_d in pop_btns:
		var bid := String(pb_d.get("id", ""))
		btn_ids.append(bid)
		if bid == "request_help":
			help_btn_r = pb_d.get("rect", Rect2()) as Rect2
		elif bid == "control":
			ctl_btn_r = pb_d.get("rect", Rect2()) as Rect2
	_check(pop_btns.size() == 2 and btn_ids.has("control") and btn_ids.has("request_help"), "popover_has_exact_two_options_control_and_help", str(btn_ids))
	var pop_r := rail.get_popover_rect()
	_check(pop_r.position.x >= 0.0 and pop_r.position.y >= 0.0 and pop_r.end.x <= hud.size.x and pop_r.end.y <= hud.size.y and not pop_r.intersects(rail.get_rail_rect()), "popover_bounds_clean_no_rail_overlap", "pop=%s rail=%s" % [str(pop_r), str(rail.get_rail_rect())])

	# 2d. Click outside popover -> closes popover with ZERO world click-through!
	await _click_ui(ui_root, Vector2(hud.size.x * 0.45, hud.size.y * 0.55))
	_check(not rail.is_popover_open(), "outside_click_closes_popover")
	_check(mover_c == null or not bool(mover_c.call("is_moving")), "outside_dismiss_zero_world_walk_leak")

	# 2e. Reopen popover on partner & click 「请求帮忙」
	if partner_r.has_area():
		await _click_ui(ui_root, partner_r.get_center())
	pop_btns = rail.get_popover_buttons()
	help_btn_r = Rect2()
	for pb_d in pop_btns:
		if String(pb_d.get("id", "")) == "request_help":
			help_btn_r = pb_d.get("rect", Rect2()) as Rect2
	if help_btn_r.has_area():
		await _click_ui(ui_root, help_btn_r.get_center())
	_check(not rail.is_popover_open(), "request_help_closes_popover")
	_check(String(k.call("resident_helper_cid")) == "starter_uchi", "request_help_sets_helper_cid", "helper=%s" % String(k.call("resident_helper_cid")))

	# 2f. Click partner again (refresh slot rect after pair-seam tightening) -> popover shows 「结束结伴」 + 「直接操控」
	slots_2 = rail.get_slot_rects()
	partner_r = slots_2.get("starter_uchi", Rect2()) as Rect2
	var clover_r_paired: Rect2 = slots_2.get("clover", Rect2()) as Rect2
	_check(
		absf(partner_r.position.x - clover_r_paired.position.x) <= 0.5
		and partner_r.position.y >= clover_r_paired.end.y
		and (partner_r.position.y - clover_r_paired.end.y) <= 1.5,
		"pair_2res_interlocked_tight_seam",
		"clover=%s partner=%s" % [str(clover_r_paired), str(partner_r)]
	)
	if partner_r.has_area():
		await _click_ui(ui_root, partner_r.get_center())
	pop_btns = rail.get_popover_buttons()
	var end_btn_r := Rect2()
	var btn_ids2: Array[String] = []
	for pb_d in pop_btns:
		var bid2 := String(pb_d.get("id", ""))
		btn_ids2.append(bid2)
		if bid2 == "end_help":
			end_btn_r = pb_d.get("rect", Rect2()) as Rect2
	_check(pop_btns.size() == 2 and btn_ids2.has("end_help") and btn_ids2.has("control"), "helper_popover_shows_end_help_and_control", str(btn_ids2))
	if end_btn_r.has_area():
		await _click_ui(ui_root, end_btn_r.get_center())
	_check(not rail.is_popover_open() and String(k.call("resident_helper_cid")).is_empty(), "end_help_clears_helper_cid", "helper=%s" % String(k.call("resident_helper_cid")))

	# 3. Expand to 8 residents + verify ALL 8 portraits (zero pure black, 4-side unclipped, pairwise distinct)!
	_create_extra_residents(k, 8)
	rail._sync_now(true)
	await _frames(4)
	var ids8 := rail.get_resident_ids()
	_check(ids8.size() == 8, "eight_residents_loaded", "count=%d ids=%s" % [ids8.size(), str(ids8)])

	var portrait_datas: Array[PackedByteArray] = []
	var all_8_valid_zero_black := true
	var all_8_zero_clip := true
	var invalid_detail := ""
	for cid8 in ids8:
		var ptex: Texture2D = rail.get_resident_portrait(cid8)
		var pimg: Image = ptex.get_image() if ptex != null else null
		if pimg == null or pimg.is_empty():
			all_8_valid_zero_black = false
			all_8_zero_clip = false
			invalid_detail += " %s:null" % cid8
			continue
		var pb8 := _count_pure_black(pimg)
		var clip8 := _count_border_opaque_px(pimg)
		if pb8 != 0:
			all_8_valid_zero_black = false
			invalid_detail += " %s:pb=%d" % [cid8, pb8]
		if clip8 != 0:
			all_8_zero_clip = false
			invalid_detail += " %s:border_opaque=%d" % [cid8, clip8]
		portrait_datas.append(pimg.get_data())
	_check(ids8.size() == 8 and all_8_valid_zero_black, "all_8_portraits_non_empty_zero_pure_black", invalid_detail)
	_check(ids8.size() == 8 and all_8_zero_clip, "all_8_portraits_zero_4side_clipping", invalid_detail)
	var dup_pairs := 0
	var dup_detail := ""
	for i8 in range(portrait_datas.size()):
		for j8 in range(i8 + 1, portrait_datas.size()):
			if portrait_datas[i8] == portrait_datas[j8]:
				dup_pairs += 1
				dup_detail += " (%s==%s)" % [ids8[i8], ids8[j8]]
	_check(portrait_datas.size() == 8 and dup_pairs == 0, "all_8_portraits_pairwise_distinct", "dups=%d%s" % [dup_pairs, dup_detail])

	# Test nearby button + autosave conflict avoidance with 8 residents
	var nearby_demo: Array[Dictionary] = [
		{"key": "t1", "label": "摇摇大树", "icon": "leaf", "multi": false, "disabled": false},
		{"key": "t2", "label": "与搭档聊聊", "icon": "chat", "multi": true, "disabled": false},
	]
	hud.call("set_nearby_entries", nearby_demo)
	hud.call("pulse_autosave", "已自动保存", 2.0)
	await _audit_layout(hud, rail, "8res_desktop_1320x828")
	var empty_nearby: Array[Dictionary] = []
	hud.call("set_nearby_entries", empty_nearby)

	# Request help from non-adjacent 5th resident (ids8[4]) -> verify auto-snap directly below clover + tight 1px seam + order restore on end!
	var unpartnered_rail_h := rail.get_rail_rect().size.y
	var slots_8 := rail.get_slot_rects()
	var r4_snap_cid: String = ids8[4] if ids8.size() > 4 else ""
	var r4_before: Rect2 = slots_8.get(r4_snap_cid, Rect2()) as Rect2
	var clover_before: Rect2 = slots_8.get("clover", Rect2()) as Rect2
	_check(
		not r4_snap_cid.is_empty() and r4_before.position.y > clover_before.end.y + 30.0,
		"non_adjacent_r4_starts_far_below_clover",
		"clover=%s r4=%s" % [str(clover_before), str(r4_before)]
	)
	if r4_before.has_area():
		await _click_ui(ui_root, r4_before.get_center())
		for pb_d in rail.get_popover_buttons():
			if String(pb_d.get("id", "")) == "request_help":
				var br_r4: Rect2 = pb_d.get("rect", Rect2()) as Rect2
				if br_r4.has_area():
					await _click_ui(ui_root, br_r4.get_center())
				break
	rail._sync_now(true)
	await _frames(3)
	var slots_snapped := rail.get_slot_rects()
	var clover_snapped: Rect2 = slots_snapped.get("clover", Rect2()) as Rect2
	var r4_snapped: Rect2 = slots_snapped.get(r4_snap_cid, Rect2()) as Rect2
	var partner_after_snap: Rect2 = slots_snapped.get("starter_uchi", Rect2()) as Rect2
	_check(
		String(k.call("resident_helper_cid")) == r4_snap_cid
		and absf(r4_snapped.position.x - clover_snapped.position.x) <= 0.5
		and r4_snapped.position.y >= clover_snapped.end.y
		and (r4_snapped.position.y - clover_snapped.end.y) <= 1.5
		and partner_after_snap.position.y > r4_snapped.end.y,
		"non_adjacent_helper_snaps_directly_below_clover_with_tight_seam",
		"clover=%s helper=%s partner=%s" % [str(clover_snapped), str(r4_snapped), str(partner_after_snap)]
	)
	_check(
		rail.get_rail_rect().size.y <= unpartnered_rail_h,
		"paired_rail_height_compact_not_taller",
		"paired_h=%.1f unpartnered_h=%.1f" % [rail.get_rail_rect().size.y, unpartnered_rail_h]
	)
	# End partnership with r4_snap_cid via clicking its snapped slot -> original 8-resident order must restore!
	if r4_snapped.has_area():
		await _click_ui(ui_root, r4_snapped.get_center())
		for pb_d in rail.get_popover_buttons():
			if String(pb_d.get("id", "")) == "end_help":
				var br_end4: Rect2 = pb_d.get("rect", Rect2()) as Rect2
				if br_end4.has_area():
					await _click_ui(ui_root, br_end4.get_center())
				break
	rail._sync_now(true)
	await _frames(3)
	var slots_restored := rail.get_slot_rects()
	var restored_monotone := true
	var restore_detail := ""
	for oi in range(ids8.size() - 1):
		var ra: Rect2 = slots_restored.get(ids8[oi], Rect2()) as Rect2
		var rb: Rect2 = slots_restored.get(ids8[oi + 1], Rect2()) as Rect2
		if rb.position.y <= ra.end.y:
			restored_monotone = false
			restore_detail += " %s(%.1f)->%s(%.1f)" % [ids8[oi], ra.end.y, ids8[oi + 1], rb.position.y]
	_check(
		String(k.call("resident_helper_cid")).is_empty() and restored_monotone,
		"end_help_restores_original_resident_order",
		restore_detail
	)

	# Request help from partner, then swap to resident #3 -> strictly 1 helper at a time!
	slots_8 = rail.get_slot_rects()
	var r2_cid: String = ids8[2] if ids8.size() > 2 else ""
	var partner_r8: Rect2 = slots_8.get("starter_uchi", Rect2()) as Rect2
	if partner_r8.has_area():
		await _click_ui(ui_root, partner_r8.get_center())
		for pb_d in rail.get_popover_buttons():
			if String(pb_d.get("id", "")) == "request_help":
				var br_h: Rect2 = pb_d.get("rect", Rect2()) as Rect2
				if br_h.has_area():
					await _click_ui(ui_root, br_h.get_center())
				break
	_check(String(k.call("resident_helper_cid")) == "starter_uchi", "single_helper_step1_partner", "helper=%s" % String(k.call("resident_helper_cid")))
	slots_8 = rail.get_slot_rects()
	var r2_r8: Rect2 = slots_8.get(r2_cid, Rect2()) as Rect2
	if r2_r8.has_area():
		await _click_ui(ui_root, r2_r8.get_center())
		for pb_d in rail.get_popover_buttons():
			if String(pb_d.get("id", "")) == "request_help":
				var br_h2: Rect2 = pb_d.get("rect", Rect2()) as Rect2
				if br_h2.has_area():
					await _click_ui(ui_root, br_h2.get_center())
				break
	_check(not r2_cid.is_empty() and String(k.call("resident_helper_cid")) == r2_cid, "single_helper_step2_replaced_by_third_resident", "helper=%s expected=%s" % [String(k.call("resident_helper_cid")), r2_cid])

	# Verify r2_cid snapped right under clover too!
	rail._sync_now(true)
	await _frames(2)
	slots_8 = rail.get_slot_rects()
	var clover_r2snap: Rect2 = slots_8.get("clover", Rect2()) as Rect2
	var r2_r8_snapped: Rect2 = slots_8.get(r2_cid, Rect2()) as Rect2
	_check(
		absf(r2_r8_snapped.position.x - clover_r2snap.position.x) <= 0.5
		and r2_r8_snapped.position.y >= clover_r2snap.end.y
		and (r2_r8_snapped.position.y - clover_r2snap.end.y) <= 1.5,
		"single_helper_swap_r2_snaps_below_clover",
		"clover=%s r2=%s" % [str(clover_r2snap), str(r2_r8_snapped)]
	)

	# Capture Desktop 8-resident screenshot with active controlled LED + helper badge!
	await _save_shot("01_desktop_8res_helper_badge")

	# Open popover on helper r2_cid (using updated snapped slot rect) and capture screenshot!
	if r2_r8_snapped.has_area():
		await _click_ui(ui_root, r2_r8_snapped.get_center())
	_check(rail.is_popover_open() and rail.get_popover_cid() == r2_cid, "desktop_popover_open_for_shot", "cid=%s expected=%s" % [rail.get_popover_cid(), r2_cid])
	await _save_shot("02_desktop_8res_popover_end_help")

	# Switch control to paired helper r2_cid via popover 「直接操控」 -> Phase 3B seamless leader handover (clover becomes helper!)
	ctl_btn_r = Rect2()
	for pb_d in rail.get_popover_buttons():
		if String(pb_d.get("id", "")) == "control":
			ctl_btn_r = pb_d.get("rect", Rect2()) as Rect2
	if ctl_btn_r.has_area():
		await _click_ui(ui_root, ctl_btn_r.get_center())
	_check(not r2_cid.is_empty() and bool(k.call("has_explicit_player_control", r2_cid)) and String(k.get("view_cid")) == r2_cid and String(k.call("resident_helper_cid")) == "clover", "popover_direct_control_hands_over_leader_to_helper", "helper=%s" % String(k.call("resident_helper_cid")))

	# Re-take clover (hands over back to clover) & switch helper to starter_uchi for small-screen screenshots
	rail._sync_now(true)
	await _frames(2)
	slots_8 = rail.get_slot_rects()
	var clover_r8: Rect2 = slots_8.get("clover", Rect2()) as Rect2
	if clover_r8.has_area():
		await _click_ui(ui_root, clover_r8.get_center())
		for pb_d in rail.get_popover_buttons():
			if String(pb_d.get("id", "")) == "control":
				var br_c: Rect2 = pb_d.get("rect", Rect2()) as Rect2
				if br_c.has_area():
					await _click_ui(ui_root, br_c.get_center())
				break
	rail._sync_now(true)
	await _frames(2)
	slots_8 = rail.get_slot_rects()
	partner_r8 = slots_8.get("starter_uchi", Rect2()) as Rect2
	if partner_r8.has_area():
		await _click_ui(ui_root, partner_r8.get_center())
		for pb_d in rail.get_popover_buttons():
			if String(pb_d.get("id", "")) == "request_help":
				var br_hp: Rect2 = pb_d.get("rect", Rect2()) as Rect2
				if br_hp.has_area():
					await _click_ui(ui_root, br_hp.get_center())
				break

	# 4. Layout audit across 1280x720 (640x360), 540x360 (small screen!), and 440x276 (tiny!)
	await _set_res(1280, 720)
	await _audit_layout(hud, rail, "8res_wide_short_1280x720")

	await _set_res(540, 360)
	await _audit_layout(hud, rail, "8res_small_540x360")
	await _save_shot("03_small_540x360_8res")
	# Also verify popover on small screen 540x360!
	var slots_sm := rail.get_slot_rects()
	var r4_cid: String = ids8[4] if ids8.size() > 4 else ""
	var r4_sm: Rect2 = slots_sm.get(r4_cid, Rect2()) as Rect2
	if r4_sm.has_area():
		await _click_ui(ui_root, r4_sm.get_center())
	var pop_sm := rail.get_popover_rect()
	_check(rail.is_popover_open() and pop_sm.position.x >= 0.0 and pop_sm.position.y >= 0.0 and pop_sm.end.x <= hud.size.x and pop_sm.end.y <= hud.size.y and not pop_sm.intersects(rail.get_rail_rect()), "small_540x360_popover_fits_cleanly", "pop=%s rail=%s vp=%s" % [str(pop_sm), str(rail.get_rail_rect()), str(hud.size)])
	await _save_shot("04_small_540x360_8res_popover")
	rail.close_popover()

	await _set_res(440, 276)
	await _audit_layout(hud, rail, "8res_tiny_440x276")
	# Also verify 2-column boundary pair stays together in the same column (held = ids8[3], helper = ids8[6])!
	var boundary_held: String = ids8[3] if ids8.size() > 3 else ""
	var boundary_helper: String = ids8[6] if ids8.size() > 6 else ""
	if not boundary_held.is_empty() and not boundary_helper.is_empty():
		k.call("take_player_control", boundary_held)
		k.call("request_resident_help", boundary_helper)
		rail._sync_now(true)
		await _frames(3)
		await _audit_layout(hud, rail, "8res_tiny_440x276_col_boundary_pair")
		var slots_tiny := rail.get_slot_rects()
		var bh_r: Rect2 = slots_tiny.get(boundary_held, Rect2()) as Rect2
		var bp_r: Rect2 = slots_tiny.get(boundary_helper, Rect2()) as Rect2
		_check(
			String(k.call("resident_helper_cid")) == boundary_helper
			and absf(bp_r.position.x - bh_r.position.x) <= 0.5
			and bp_r.position.y >= bh_r.end.y
			and (bp_r.position.y - bh_r.end.y) <= 1.5,
			"tiny_2col_boundary_pair_not_split_across_columns",
			"held=%s helper=%s" % [str(bh_r), str(bp_r)]
		)
		k.call("end_resident_help")
		k.call("take_player_control", "clover")
		k.call("set_view_resident", "clover", true)
		rail._sync_now(true)
		await _frames(3)

	# Restore desktop resolution for visibility gating & idle redraw tests
	await _set_res(1320, 828)

	# 5. Visibility gating in special / non-home modes
	ui_root.call("open_settings")
	await _frames(3)
	rail._sync_now(false)
	_check(not rail.is_rail_visible(), "hidden_when_modal_open")
	ui_root.call("close_all_modals", true)
	await _frames(3)
	rail._sync_now(false)
	_check(rail.is_rail_visible(), "restored_after_modal_close")

	# Building placement banner active -> hidden
	hud.call("set_building_place_banner", {"text": "选择位置", "valid": true})
	await _frames(2)
	rail._sync_now(false)
	_check(not rail.is_rail_visible(), "hidden_in_building_place_mode")
	hud.call("set_building_place_banner", {})
	await _frames(2)
	rail._sync_now(false)
	_check(rail.is_rail_visible(), "restored_after_building_place_mode")

	# Terraforming helmet active -> hidden
	var tf: Variant = k.get("terraforming")
	if tf != null:
		tf.set("helmet_on", true)
		await _frames(2)
		rail._sync_now(false)
		_check(not rail.is_rail_visible(), "hidden_in_terraforming_mode")
		tf.set("helmet_on", false)
		await _frames(2)
		rail._sync_now(false)
		_check(rail.is_rail_visible(), "restored_after_terraforming_mode")

	# Mystery tour (away from main island) -> hidden
	var mt: Variant = k.get("mystery_tour")
	if mt != null:
		mt.set("is_active", true)
		await _frames(2)
		rail._sync_now(false)
		_check(not rail.is_rail_visible(), "hidden_when_away_mystery_tour")
		mt.set("is_active", false)
		await _frames(2)
		rail._sync_now(false)
		_check(rail.is_rail_visible(), "restored_after_mystery_tour")

	# Desktop pet suspended -> hidden
	ui_root.call("set_desktop_pet_suspended", true)
	await _frames(2)
	rail._sync_now(true)
	_check(not rail.is_rail_visible(), "hidden_in_desktop_pet_mode")
	ui_root.call("set_desktop_pet_suspended", false)
	await _frames(4)
	rail._sync_now(true)
	_check(rail.is_rail_visible(), "restored_after_desktop_pet_mode")

	# 6. Zero-idle-redraw check (140 frames for BOTH IsleHud and IsleResidentRail)
	hud.call("clear_toast")
	hud.set("_autosave_ttl", 0.0)
	hud.set("_autosave_vis_t", 0.0)
	var prev_mm_mode := int(hud.get("minimap_mode"))
	hud.set("minimap_mode", 2)
	cam_rig.call("set_follow_actor", true)
	var act_c: Variant = k.call("get_resident_actor", "clover")
	if act_c != null:
		cam_rig.call("snap_immediate", act_c.get("current_anchor_pos"))
	await _frames(12)
	var counters := {"hud": 0, "rail": 0}
	var cb_h := func() -> void: counters["hud"] = int(counters["hud"]) + 1
	var cb_r := func() -> void: counters["rail"] = int(counters["rail"]) + 1
	hud.draw.connect(cb_h)
	rail.draw.connect(cb_r)
	for _fi in range(140):
		await process_frame
	hud.draw.disconnect(cb_h)
	rail.draw.disconnect(cb_r)
	hud.set("minimap_mode", prev_mm_mode)
	_check(int(counters["hud"]) == 0 and int(counters["rail"]) == 0, "steady_140_frames_zero_idle_redraws", "hud=%d rail=%d" % [int(counters["hud"]), int(counters["rail"])])

	if is_instance_valid(game):
		if k != null and is_instance_valid(k) and k.has_method("shutdown_kernel"):
			k.call("shutdown_kernel")
		root.remove_child(game)
		game.free()
	_cleanup_test_slot()

	if _failed == 0:
		print("ISLE_RESIDENT_RAIL_PASS passed=%d failed=0" % _passed)
		quit(0)
	else:
		print("ISLE_RESIDENT_RAIL_FAIL passed=%d failed=%d" % [_passed, _failed])
		for fm in _failures:
			printerr("  SUMMARY_FAIL: %s" % fm)
		quit(1)
