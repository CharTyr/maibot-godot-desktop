extends SceneTree
## Headless Functional & Multi-Resolution Layout Verification for IslePassportModal:
## - Biome-adaptive hardcover editions (Lake Valley forest green vs Ocean Island harbor navy)
## - True 3D VoxelActorRig / VoxelPaintBook portrait (zero deprecated 2D character sprites, click & drag 3D yaw rotation)
## - Direct two-column unlocked Prefix x Suffix word selector toggled directly from the Gold-Foil Title Plaque (zero blind cycle buttons).

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IslePassportModalScript = preload("res://scripts/isle/ui/isle_passport_modal.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

const TEST_RES: Array[Vector2i] = [
	Vector2i(1320, 828),
	Vector2i(800, 500),
	Vector2i(660, 414),
	Vector2i(640, 360),
	Vector2i(640, 320),
	Vector2i(540, 360),
	Vector2i(440, 276),
]

var _pass: int = 0
var _fail: int = 0
var _tmp_root: String = ""


class PassportTestHost extends Control:
	var catalog: ValleyCatalog = null
	var scene_loader: ValleySceneLoader = null
	var weather_system: ValleyWeatherSystem = null
	var nature: Node3D = null
	var sub_viewport: SubViewport = null
	var pixel_cam: Camera3D = null
	var sun_light: DirectionalLight3D = null
	var world_env: WorldEnvironment = null
	var isle_kernel: Node = null
	var isle_mode_active: bool = true
	var cam_pitch_deg: float = -28.5
	var cam_yaw_deg: float = 0.0
	var cam_base_yaw_deg: float = 0.0
	var cam_desired_target_pos: Vector3 = Vector3.ZERO
	var cam_target_pos: Vector3 = Vector3.ZERO
	var solar_hour: float = 11.0
	var last_visual_render_hour: float = 11.0
	var perf_tier: String = "quality"

	func setup_host() -> void:
		size = Vector2(1320.0, 828.0)
		catalog = ValleyCatalog.new()
		catalog.load_all()
		sub_viewport = SubViewport.new()
		sub_viewport.size = Vector2i(330, 207)
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(sub_viewport)
		pixel_cam = Camera3D.new()
		pixel_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		pixel_cam.size = 16.0
		pixel_cam.position = Vector3(0.0, 14.0, 24.0)
		pixel_cam.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, 0.0)
		pixel_cam.current = true
		sub_viewport.add_child(pixel_cam)
		sun_light = DirectionalLight3D.new()
		sub_viewport.add_child(sun_light)
		world_env = WorldEnvironment.new()
		sub_viewport.add_child(world_env)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("[PASS] ", label)
	else:
		_fail += 1
		push_error("[FAIL] " + label)


func _rm_rf(dir_path: String) -> void:
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		return
	var da := DirAccess.open(dir_path)
	if da != null:
		da.list_dir_begin()
		var entry := da.get_next()
		while not entry.is_empty():
			if entry != "." and entry != "..":
				var full := dir_path.path_join(entry)
				if da.current_is_dir():
					_rm_rf(full)
				else:
					DirAccess.remove_absolute(full)
			entry = da.get_next()
		da.list_dir_end()
	DirAccess.remove_absolute(dir_path)


func _send_click(ctrl: Control, pos: Vector2, btn: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = btn
	mb.pressed = true
	mb.position = pos
	ctrl._gui_input(mb)
	var mb_up := InputEventMouseButton.new()
	mb_up.button_index = btn
	mb_up.pressed = false
	mb_up.position = pos
	ctrl._gui_input(mb_up)


func _send_drag_x(ctrl: Control, start_pos: Vector2, delta_x: float) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = start_pos
	ctrl._gui_input(mb)

	var mm := InputEventMouseMotion.new()
	mm.position = start_pos + Vector2(delta_x, 0.0)
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	ctrl._gui_input(mm)

	var mb_up := InputEventMouseButton.new()
	mb_up.button_index = MOUSE_BUTTON_LEFT
	mb_up.pressed = false
	mb_up.position = start_pos + Vector2(delta_x, 0.0)
	ctrl._gui_input(mb_up)


func _send_wheel(ctrl: Control, pos: Vector2, down: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.position = pos
	ctrl._gui_input(mb)


func _send_hover(ctrl: Control, pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	ctrl._gui_input(mm)


func _audit_truncation(tag: String, ctrl: Control, ui_sz: Vector2) -> Array[Dictionary]:
	ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ctrl.position = Vector2.ZERO
	ctrl.size = ui_sz
	if ctrl.get("_layout_dirty") != null:
		ctrl.set("_layout_dirty", true)
	if ctrl.has_method("_compute_layout"):
		ctrl.call("_compute_layout")
	M.truncation_audit_hits.clear()
	M.truncation_audit_tag = tag
	M.truncation_audit_enabled = true
	ctrl.queue_redraw()
	await process_frame
	await process_frame
	M.truncation_audit_enabled = false
	var hits: Array[Dictionary] = []
	for h in M.truncation_audit_hits:
		hits.append(h as Dictionary)
	M.truncation_audit_hits.clear()
	return hits


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var base_tmp := OS.get_environment("TMPDIR")
	if base_tmp.is_empty():
		base_tmp = "/tmp"
	_tmp_root = base_tmp.trim_suffix("/").path_join("maivalley_passport_check_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(_tmp_root)

	var host := PassportTestHost.new()
	root.add_child(host)
	host.setup_host()

	var kernel := IsleKernelScript.new()
	host.add_child(kernel)
	host.isle_kernel = kernel
	var boot_res: Dictionary = kernel.boot(
		host,
		PackedStringArray(["--isle", "--isle-slot=pass_chk", "--isle-seed=20260518", "--isle-skip-onboarding", "--isle-sim-utc=1779075000", "--no-resident-gateway"]),
		_tmp_root
	)
	_assert(bool(boot_res.get("ok", false)), "boot_isle_kernel_ok")
	await process_frame
	await process_frame

	var seed_op := kernel.session.commit_op("player", "unlock_extra_titles_test", func() -> Dictionary:
		for pw in ["悠闲漫步的", "星光下的", "湖畔吹风的", "热爱手作的", "早起泡茶的", "自在生长的", "追逐微风的"]:
			if not kernel.nook_miles.unlocked_prefixes.has(pw):
				kernel.nook_miles.unlocked_prefixes.append(pw)
		for sw in ["谷主", "生活家", "园艺师", "钓鱼人", "旅伴", "造梦者", "收藏家"]:
			if not kernel.nook_miles.unlocked_suffixes.has(sw):
				kernel.nook_miles.unlocked_suffixes.append(sw)
		return {"ok": true}
	)
	_assert(bool(seed_op.get("ok", false)), "seed_extra_title_words_via_session")

	var pm: IslePassportModalScript = kernel.ui_root.passport_modal
	kernel.ui_root.open_passport()
	_assert(pm.is_open, "passport_opens_via_ui_root")
	_assert(pm.tile_map == kernel.tile_map and pm.clock == kernel.clock and pm.town_hall == kernel.town_hall, "passport_extended_context_bound")
	_assert(pm.player_actor == kernel.player_actor and pm._active_book == kernel.player_actor.voxel_book, "passport_binds_true_3d_voxel_book")
	_assert(pm._headless_3d_tex != null and pm._headless_3d_tex.get_width() >= 42, "headless_3d_voxel_rig_rasterized_cleanly")

	# 1. Verify Lake vs Island Biome Hardcover Editions
	pm.biome_override = "island"
	var ct_island := pm.get_cover_theme()
	pm.biome_override = "lake"
	var ct_lake := pm.get_cover_theme()
	_assert(String(ct_island["id"]) == "island" and String(ct_lake["id"]) == "lake", "biome_cover_theme_switches_island_vs_lake")
	_assert((ct_island["cover_face"] as Color) != (ct_lake["cover_face"] as Color), "island_navy_vs_lake_forest_cover_distinct")
	pm.biome_override = ""

	# 2. Multi-resolution layout audits across BOTH biomes & BOTH modes (Visa Spread + Direct Word Selector)
	for b_mode in ["island", "lake"]:
		pm.biome_override = b_mode
		for res in TEST_RES:
			var rtag := "%s_%dx%d" % [b_mode, res.x, res.y]
			pm.set_anchors_preset(Control.PRESET_TOP_LEFT)
			pm.position = Vector2.ZERO
			pm.size = Vector2(float(res.x), float(res.y))
			pm.open_modal()
			var a_visa := pm.get_layout_audit()
			_assert(int(a_visa.get("overflow", -1)) == 0 and int(a_visa.get("internal_overlaps", -1)) == 0, "layout_audit_visa_%s" % rtag)

			pm._toggle_word_tray()
			var a_tray := pm.get_layout_audit()
			_assert(bool(a_tray.get("word_tray_open", false)) and int(a_tray.get("overflow", -1)) == 0 and int(a_tray.get("internal_overlaps", -1)) == 0, "layout_audit_words_%s" % rtag)
	pm.biome_override = ""

	# 3. 3D Voxel Portrait Click-Step & Horizontal Drag Turntable without mutating live_portrait_tex
	pm.size = Vector2(660.0, 414.0)
	pm.open_modal()
	var saved_front := pm.live_portrait_tex
	var yaw0 := pm._yaw_deg
	_send_click(pm, pm._portrait_rect.get_center())
	_assert(pm._yaw_step_idx == 1 and absf(pm._yaw_deg - yaw0) > 10.0, "portrait_click_steps_3d_yaw")
	var yaw_before_drag := pm._yaw_deg
	_send_drag_x(pm, pm._portrait_rect.get_center(), 36.0)
	_assert(absf(pm._yaw_deg - yaw_before_drag) > 20.0, "portrait_drag_rotates_3d_voxel_character")
	_assert(pm.live_portrait_tex == saved_front, "live_portrait_tex_unchanged_after_3d_rotation")

	# 4. Gold-Foil Title Plaque Toggles Direct Two-Column Word Selector (zero blind cycle buttons!)
	_assert(pm.get("_pref_btn") == null and pm.get("_suff_btn") == null, "legacy_blind_cycle_buttons_removed")
	_assert(not pm._word_tray_open, "starts_in_visa_mode")
	_send_click(pm, pm._title_plaque_rect.get_center())
	_assert(pm._word_tray_open, "title_plaque_click_opens_word_selector")
	_assert(pm._pref_max_scroll > 0.0 and pm._suff_max_scroll > 0.0, "word_columns_compute_positive_scroll_range")

	_send_wheel(pm, pm._word_col_rects[0].get_center(), true)
	_send_wheel(pm, pm._word_col_rects[1].get_center(), true)
	_assert(pm._pref_scroll_y > 0.0 and pm._suff_scroll_y > 0.0, "mouse_wheel_scrolls_both_word_columns")

	var target_pref := ""
	var target_suff := ""
	for ch in pm._chip_hits:
		var hid := String(ch["id"])
		var vr: Rect2 = pm._hit_rects.get(hid, Rect2()) as Rect2
		if bool(ch["is_prefix"]) and vr.size.y >= 18.0 and String(ch["word"]) != kernel.nook_miles.equipped_prefix:
			target_pref = String(ch["word"])
			_send_click(pm, vr.get_center())
			break
	for ch in pm._chip_hits:
		var hid := String(ch["id"])
		var vr: Rect2 = pm._hit_rects.get(hid, Rect2()) as Rect2
		if not bool(ch["is_prefix"]) and vr.size.y >= 18.0 and String(ch["word"]) != kernel.nook_miles.equipped_suffix:
			target_suff = String(ch["word"])
			_send_click(pm, vr.get_center())
			break
	_assert((not target_pref.is_empty()) and kernel.nook_miles.equipped_prefix == target_pref, "direct_prefix_chip_click_persists_to_nook_miles")
	_assert((not target_suff.is_empty()) and kernel.nook_miles.equipped_suffix == target_suff, "direct_suffix_chip_click_persists_to_nook_miles")

	# 5. Live 16x16 Island Flag Cache Auto-Refresh + Profile Booklet Link
	var tex_a := pm._get_flag_texture()
	_assert(tex_a != null and tex_a.get_width() == 16 and tex_a.get_height() == 16, "woven_island_flag_16x16_texture_valid")
	var flag_op := kernel.session.commit_op("player", "update_flag_test", func() -> Dictionary:
		return kernel.town_hall.set_flag_pixels(IsleTownHallScript.build_preset_flag(1))
	)
	_assert(bool(flag_op.get("ok", false)), "town_hall_flag_updated")
	var tex_b := pm._get_flag_texture()
	_assert(tex_b != null and tex_b != tex_a, "passport_flag_texture_refreshes_on_pixel_change")

	pm._on_profile_pressed()
	_assert(kernel.ui_root.dialogue.visible, "profile_button_opens_resident_profile_selector")
	kernel.ui_root.close_all_modals(true)

	# 6. Zero-truncation audit & hover-hint verification on Passport across 440x276, 640x320, 660x414
	for b_mode in ["island", "lake"]:
		pm.biome_override = b_mode
		for vp_sz in [Vector2(440, 276), Vector2(640, 320), Vector2(660, 414)]:
			var ttag := "passport_%s_%dx%d" % [b_mode, int(vp_sz.x), int(vp_sz.y)]
			pm.open_modal()
			var hits_v := await _audit_truncation(ttag + "_visa", pm, vp_sz)
			_assert(hits_v.is_empty(), "zero_truncation_%s_visa %s" % [ttag, str(hits_v.slice(0, 2))])
			pm._toggle_word_tray()
			var hits_w := await _audit_truncation(ttag + "_words", pm, vp_sz)
			_assert(hits_w.is_empty(), "zero_truncation_%s_words %s" % [ttag, str(hits_w.slice(0, 2))])
	pm.biome_override = "island"
	pm.open_modal()
	var _h_init := await _audit_truncation("passport_hover_init", pm, Vector2(440, 276))
	for i in range(4):
		_send_hover(pm, pm._info_card_rects[i].get_center())
		await process_frame
		var hid := "visa_%d" % i
		var hentry: Dictionary = pm._hover_hint_entries.get(hid, {}) as Dictionary
		var htxt := String(hentry.get("text", ""))
		_assert(pm._hover_info_id == hid and not htxt.is_empty() and M.measure_text_px(htxt, 12) + 14.0 <= 428.0, "passport_440_hover_hint_%s" % hid)
	_send_hover(pm, pm._island_tag_rect.get_center())
	await process_frame
	_assert(pm._hover_info_id == "island_tag" and String((pm._hover_hint_entries.get("island_tag", {}) as Dictionary).get("text", "")).contains("半球"), "passport_440_hover_hint_island_tag")
	_send_hover(pm, pm._arrival_pill_rect.get_center())
	await process_frame
	_assert(pm._hover_info_id == "arrival_pill" and String((pm._hover_hint_entries.get("arrival_pill", {}) as Dictionary).get("text", "")).contains("抵达"), "passport_440_hover_hint_arrival_pill")
	pm.biome_override = ""
	kernel.ui_root.close_all_modals(true)

	# 7. Zero-truncation audit & hover-hint verification on Airport across 440x276, 640x320, 660x414
	kernel.ui_root.open_airport()
	var am = kernel.ui_root.airport_modal
	for vp_sz in [Vector2(440, 276), Vector2(640, 320), Vector2(660, 414)]:
		for r_idx in range(3):
			am.select_route(r_idx)
			var ahits := await _audit_truncation("airport_r%d_%dx%d" % [r_idx, int(vp_sz.x), int(vp_sz.y)], am, vp_sz)
			_assert(ahits.is_empty(), "zero_truncation_airport_r%d_%dx%d %s" % [r_idx, int(vp_sz.x), int(vp_sz.y), str(ahits.slice(0, 2))])
		am.select_harbor_route()
		var hhits := await _audit_truncation("airport_hb_%dx%d" % [int(vp_sz.x), int(vp_sz.y)], am, vp_sz)
		_assert(hhits.is_empty(), "zero_truncation_airport_harbor_%dx%d %s" % [int(vp_sz.x), int(vp_sz.y), str(hhits.slice(0, 2))])
	am.select_route(0)
	var _ah_init := await _audit_truncation("airport_hover_init", am, Vector2(440, 276))
	_send_hover(am, am._harbor_rect.get_center())
	await process_frame
	_assert(am._hover_hint_entries.has("harbor_card"), "airport_440_hover_hint_harbor")
	_send_hover(am, am._desc_rect.get_center())
	await process_frame
	_assert(am._hover_info_id == "desc_bar" and am._hover_hint_entries.has("desc_bar"), "airport_440_hover_hint_desc")
	_send_hover(am, am._foot_pill_rect.get_center())
	await process_frame
	_assert(am._hover_info_id == "foot_pill" and am._hover_hint_entries.has("foot_pill"), "airport_440_hover_hint_foot")
	kernel.ui_root.close_all_modals(true)

	host.queue_free()
	await process_frame
	_rm_rf(_tmp_root)
	print("ISLE_PASSPORT_BOOKLET_CHECK_SUMMARY pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
