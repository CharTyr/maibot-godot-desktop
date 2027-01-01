extends SceneTree
## r34 Worktree A UX & Performance Overhaul Headless Regression Suite:
## 1. Stationary FPS stability in both "quality" and "turbo" modes + unfocused/Desktop Pet Engine.max_fps hygiene
##    + Desktop Pet chat drawer scrollbar drag.
## 2. Zero button truncation audit across HUD, Harbor overlay, DailyBook, Settings, Pockets, SaveManager,
##    Home, DIY (incl. 440x276 batch buttons), Tailor, Airport, and ContextMenu fitting ticket across
##    1320x828 (2x=660x414 & 1x), 800x500, 540x360, and 440x276.
## 3. Top-left HUD cleanup (_focus_btn hidden, book_btn icon-only w/ instant hover chip, zero OS tooltip_text)
##    + NookPhone 16 apps ("focus" on Page 2 before "desktop_pet"), centered single "聊天" bottom button, Escape close.
## 4. Tool Ring UI central hub removes redundant "轻巧工具" / "常用工具" / "金色工坊" filler copy.
## 5. Fast double-click world object directly executes first interaction (Tree -> 取木), 4th double-click after
##    3 chops gently toasts without felling the tree, and Cabin showroom tickets / confirm_menu never auto-dispatch.

const MainScript = preload("res://scripts/main_valley_v3.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMillenniumButtonScript = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleNookPhoneScript = preload("res://scripts/isle/ui/isle_nook_phone.gd")
const IsleHomeModalScript = preload("res://scripts/isle/ui/isle_home_modal.gd")
const IsleDiyModalScript = preload("res://scripts/isle/ui/isle_diy_modal.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")

var _pass: int = 0
var _fail: int = 0
var _temp_save_dir: String = ""


func _assert(cond: bool, msg: String, detail: Variant = null) -> void:
	if cond:
		_pass += 1
		print("[PASS] ", msg)
	else:
		_fail += 1
		var extra := (" :: " + str(detail)) if detail != null else ""
		push_error("[FAIL] " + msg + extra)


func _cleanup_temp_dir(path: String) -> void:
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
				_cleanup_temp_dir(full)
			else:
				DirAccess.remove_absolute(full)
		fn = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(path)


func _check_keycap_fit(surface: String, tag: String, nm: String, r: Rect2, icon: String, label: String) -> bool:
	if label.is_empty() or not r.has_area():
		return true
	var face_w := maxf(6.0, roundf(r.size.x) - 2.0)
	var ic_gap := 16.0 if not icon.is_empty() else 0.0
	var avail := maxf(8.0, face_w - ic_gap - M.SP_4 * 2.0)
	var fitted := M.fit_text_px(label, avail, 12)
	if fitted != label:
		push_error("[TRUNC] %s @ %s | %s: '%s' -> '%s' (w=%.1f avail=%.1f need=%.1f icon=%s)" % [
			surface, tag, nm, label, fitted, r.size.x, avail, M.measure_text_px(label, 12), icon
		])
		return false
	return true


func _check_mbtn_subtree_fit(surface: String, tag: String, node: Node) -> bool:
	var ok := true
	for ch in node.get_children():
		if ch is IsleMillenniumButtonScript:
			var b := ch as IsleMillenniumButtonScript
			if b.visible and not b.icon_only and not b.display_label.is_empty():
				var fitted := b.get_fitted_label()
				if fitted != b.display_label:
					push_error("[TRUNC-MBTN] %s @ %s | %s: '%s' -> '%s' (w=%.1f icon=%s led=%s)" % [
						surface, tag, b.display_label, b.display_label, fitted, b.size.x, b.icon_name, str(b.show_led)
					])
					ok = false
		if not _check_mbtn_subtree_fit(surface, tag, ch):
			ok = false
	return ok


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_temp_save_dir = OS.get_temp_dir().path_join("maivalley_r34_ux_perf_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_temp_save_dir)

	var game: Control = MainScript.new()
	game.name = "MainValleyV3"
	root.add_child(game)
	await process_frame

	var boot_res: Dictionary = game.boot_isle_kernel(
		PackedStringArray([
			"--isle",
			"--isle-slot=slot_1",
			"--isle-seed=20261226",
			"--no-startup-save-select",
			"--no-resident-gateway",
		]),
		_temp_save_dir
	)
	_assert(bool(boot_res.get("ok", false)), "0.1 Isolated MainValleyV3 + IsleKernel booted cleanly")
	var k: Node = game.isle_kernel
	await process_frame
	if k.onboarding.phase == "checkin":
		k.ui_root.onboarding_ui.chosen_lake = false
		k._on_checkin_completed("麦麦", "clover", "north", 0)
		k.ui_root.dialogue.close_dialogue()
		if k.villagers.cabin_pending:
			k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		k.teleport_player_to_cell(k._get_initial_spawn_cell())
		await process_frame

	await _test_1_stationary_fps_and_focus_pet_hygiene(game, k)
	await _test_2_button_truncation_audit(k)
	_test_handheld_layout_and_clicks(k)
	await _test_3_hud_cleanup_hover_and_nook_phone(k)
	await _test_4_tool_ring_clean_copy(k)
	await _test_5_fast_double_click_and_tree_safety(k)
	_test_6_craft_feedback(k)

	k.shutdown_kernel()
	game.queue_free()
	await process_frame
	_cleanup_temp_dir(_temp_save_dir)
	print("ISLE_HUD_PHONE_DBLCLICK_R34_CHECK pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _test_6_craft_feedback(k: Node) -> void:
	k.teleport_player_to_cell(k.tile_map.get_plaza_origin() + Vector2i(4, 3))
	k.pockets.unequip()
	for i in k.pockets.slots.size():
		k.pockets.slots[i] = {}
	k.home.storage_items.clear()
	k.pockets.add_item("tree_branch", 7)
	k.pockets.add_item("stone", 2)
	k.ui_root.open_diy(true)
	var ui = k.ui_root.diy_modal
	ui._selected_recipe_id = "diy_flimsy_axe"
	ui.refresh()
	k.ui_root.hud.clear_toast()
	var requests := []
	ui.craft_requested.connect(func(rid: String, qty: int) -> void: requests.append([rid, qty]))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = ui._craft_btn_rect.get_center()
	ui._gui_input(_left_button(click.position, true))
	ui._gui_input(_left_button(click.position, false))
	ui._process(0.6)
	ui._process(0.6)
	_assert(requests.size() == 1 and k.pockets.count_item("tool_flimsy_axe") == 1
		and k.pockets.count_item("tree_branch") == 2 and k.pockets.count_item("stone") == 1,
		"6.1 One click crafts exactly one axe, leaving two branches and one stone", [requests, k.ui_root.hud._toast_text])
	var state: Dictionary = ui._craft_button_state()
	_assert(k.ui_root.hud._toast_text.is_empty() and state.label == "已制作 ×1" and not state.enabled,
		"6.2 The completed axe takes precedence over the next batch's material check")
	ui._gui_input(_left_button(click.position, true))
	ui._gui_input(_left_button(click.position, false))
	ui._process(0.6)
	_assert(requests.size() == 1, "6.3 The exhausted recipe cannot submit another craft")
	k.pockets.add_item("tree_branch", 18)
	k.pockets.add_item("stone", 3)
	ui.refresh()
	ui._gui_input(_left_button(ui._batch_inc_rect.get_center(), true))
	ui._gui_input(_left_button(ui._batch_inc_rect.get_center(), false))
	_assert(ui._batch_qty == 2 and ui._craft_success.is_empty(), "6.4 Changing quantity checks the new batch normally")
	ui._gui_input(_left_button(click.position, true))
	ui._gui_input(_left_button(click.position, false))
	ui._process(0.6)
	state = ui._craft_button_state()
	_assert(state.enabled and state.label == "再次制作" and k.pockets.count_item("tool_flimsy_axe") == 3,
		"6.5 A second batch stays available when materials suffice")
	ui._gui_input(_left_button(click.position, true))
	ui._gui_input(_left_button(click.position, false))
	ui._process(0.6)
	_assert(ui._craft_button_state().label == "已制作 ×2" and k.pockets.count_item("tool_flimsy_axe") == 5,
		"6.6 Finishing the last batch reports the actual output quantity")
	ui.close_modal()


func _test_1_stationary_fps_and_focus_pet_hygiene(game: Control, k: Node) -> void:
	# 1.1 Quality mode keeps SubViewport.UPDATE_ALWAYS while stationary
	game.set_performance_tier("quality")
	for _i in range(6):
		game._process(0.016)
	_assert(
		game.sub_viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS
		and game.sun_light.shadow_enabled,
		"1.1 Quality mode maintains UPDATE_ALWAYS while stationary and keeps sun shadows enabled"
	)

	# 1.2 Turbo mode keeps real GPU savings BUT NEVER freezes 3D SubViewport to UPDATE_DISABLED/UPDATE_ONCE!
	game.set_performance_tier("turbo")
	for _j in range(12):
		game._process(0.016)
	var ground_turbo: bool = bool(game.mat_ground_shared.get_shader_parameter("turbo_mode")) if game.mat_ground_shared != null else true
	var hd2d_off: bool = game.catalog.outline_post_mat != null and not bool(game.catalog.outline_post_mat.get_shader_parameter("hd2d_enabled"))
	_assert(
		game.sub_viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS
		and not game.sun_light.shadow_enabled
		and ground_turbo
		and hd2d_off
		and (game.world_env == null or game.world_env.environment == null or not game.world_env.environment.glow_enabled),
		"1.2 Turbo mode keeps GPU shader/shadow/glow savings while keeping SubViewport.UPDATE_ALWAYS when stationary"
	)

	var start_yaw: float = game.cam_yaw_deg
	game.cam_latched_yaw_offset_deg = 12.0
	game._process(0.016)
	var first_yaw: float = game.cam_yaw_deg
	game._process(0.016)
	_assert(first_yaw > start_yaw and game.cam_yaw_deg > first_yaw
		and game.sub_viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
		"1.2b Turbo continues animating successive camera frames after idling")
	game.cam_latched_yaw_offset_deg = 0.0
	game._process(1.0)

	# 1.3 Unfocused window -> Desktop Pet -> Focus returns during Pet -> Exit Pet restores Engine.max_fps == 0 & UPDATE_ALWAYS!
	game._unfocused_fps_throttled = true
	Engine.max_fps = game.UNFOCUSED_BG_MAX_FPS
	_assert(game.UNFOCUSED_BG_MAX_FPS == 30, "1.3a Unfocused background FPS cap raised to 30 FPS")
	var pet: Variant = k.desktop_pet_mode
	pet.allow_headless_sim_for_test = true
	var ent: Dictionary = k.enter_desktop_pet_mode() as Dictionary
	_assert(
		bool(ent.get("ok", false))
		and game.sub_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED
		and int(pet._saved_win.get("max_fps", -1)) == 0,
		"1.3b Desktop Pet stops island 3D SubViewport and saves baseline max_fps=0 instead of transient unfocused cap",
		pet._saved_win
	)

	# Focus returns while in Desktop Pet Mode -> clears _unfocused_fps_throttled immediately without overwriting pet FPS
	game._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	game.set_performance_tier("quality")
	game.set_performance_tier("turbo")
	_assert(not game._unfocused_fps_throttled and game.sub_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED,
		"1.3c Focus and tier changes leave the island paused during Desktop Pet")

	# 1.3d Desktop Pet chat drawer scrollbar drag moves scroll offset without triggering window drag
	var comp: Variant = k.maibot_companion
	for mi in range(18):
		comp._messages.append({"id": "r34_sb_%d" % mi, "who": "bot" if (mi % 2 == 0) else "me", "text": "桌宠滚动条测试消息 #%d 确认长对话可以流畅拖动查看" % mi, "timestamp_unix": 1700001000 + mi, "pending": false})
	pet.open_chat_drawer()
	await process_frame
	pet._update_chat_scrollbar_metrics()
	var sb_track: Rect2 = pet._chat_sb_track_ui
	var sb_thumb: Rect2 = pet._chat_sb_thumb_ui
	var scroll_before: float = pet._chat_scroll_offset
	var sb_ok: bool = sb_track.has_area() and sb_thumb.has_area() and float(pet._chat_max_scroll) > 10.0
	if sb_ok:
		var mb_down := InputEventMouseButton.new()
		mb_down.button_index = MOUSE_BUTTON_LEFT
		mb_down.pressed = true
		mb_down.position = sb_thumb.get_center() * pet._ui_scale_f
		pet._on_overlay_gui_input(mb_down)
		var mm_up := InputEventMouseMotion.new()
		mm_up.button_mask = MOUSE_BUTTON_MASK_LEFT
		mm_up.position = Vector2(sb_track.get_center().x, sb_track.position.y + 2.0) * pet._ui_scale_f
		pet._on_overlay_gui_input(mm_up)
		var mb_up := InputEventMouseButton.new()
		mb_up.button_index = MOUSE_BUTTON_LEFT
		mb_up.pressed = false
		mb_up.position = mm_up.position
		pet._on_overlay_gui_input(mb_up)
	_assert(
		sb_ok and pet._chat_scroll_offset < scroll_before - 5.0 and not pet._chat_sb_dragging and not pet._dragging and not pet._lmb_down,
		"1.3d Desktop Pet chat drawer scrollbar drags smoothly without starting window drag",
		{"max_scroll": pet._chat_max_scroll, "before": scroll_before, "after": pet._chat_scroll_offset}
	)
	# 1.3e Mid-thumb zero-jump + off-control release via _input + track click jump never sets _lmb_down/_dragging
	if sb_ok:
		pet._update_chat_scrollbar_metrics()
		var sc_mid_before: float = pet._chat_scroll_offset
		var th_now: Rect2 = pet._chat_sb_thumb_ui
		var dn_mid := InputEventMouseButton.new()
		dn_mid.button_index = MOUSE_BUTTON_LEFT
		dn_mid.pressed = true
		dn_mid.position = Vector2(th_now.get_center().x, th_now.position.y + th_now.size.y * 0.65) * pet._ui_scale_f
		pet._on_overlay_gui_input(dn_mid)
		var no_jump_ok: bool = bool(pet._chat_sb_dragging) and is_equal_approx(float(pet._chat_scroll_offset), sc_mid_before) and not bool(pet._lmb_down) and not bool(pet._dragging)
		var rel_off := InputEventMouseButton.new()
		rel_off.button_index = MOUSE_BUTTON_LEFT
		rel_off.pressed = false
		rel_off.position = Vector2(-20.0, -20.0)
		pet._input(rel_off)
		_assert(
			no_jump_ok and not pet._chat_sb_dragging and not pet._lmb_down and not pet._dragging,
			"1.3e Desktop Pet IsleScrollbarDrag preserves mid-thumb grab with zero jump and releases cleanly off-control",
			{"no_jump_ok": no_jump_ok, "sb_drag": pet._chat_sb_dragging, "lmb": pet._lmb_down}
		)
	# 1.3f Offline Desktop Pet never emits unprompted thinking/speech bubbles even if stale flag set
	var prev_think := bool(comp.get("is_thinking"))
	comp.is_thinking = true
	var off_bub: Dictionary = pet._resolve_active_bubble_info(k.player_actor)
	comp.is_thinking = prev_think
	_assert(
		off_bub.is_empty() or String(off_bub.get("full_text", "")).is_empty(),
		"1.3f Offline Desktop Pet emits zero unprompted speech/thinking text bubbles",
		off_bub
	)
	pet.close_chat_drawer()

	# Exit Desktop Pet while focused -> restores Engine.max_fps == 0 AND UPDATE_ALWAYS even in turbo mode!
	k.exit_desktop_pet_mode(true)
	await process_frame
	_assert(
		Engine.max_fps == 0
		and not game._unfocused_fps_throttled
		and game.sub_viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
		"1.4 Exiting Desktop Pet while focused restores Engine.max_fps=0 and SubViewport.UPDATE_ALWAYS in turbo mode",
		{"max_fps": Engine.max_fps, "unfocused": game._unfocused_fps_throttled, "mode": game.sub_viewport.render_target_update_mode}
	)

	# 1.5 If still unfocused when exiting Desktop Pet, restores 30 FPS cap until FOCUS_IN returns it to 0
	game._unfocused_fps_throttled = true
	k.enter_desktop_pet_mode()
	k.exit_desktop_pet_mode(true)
	var unfocused_exit_fps := Engine.max_fps
	game._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_assert(
		unfocused_exit_fps == 30 and Engine.max_fps == 0 and not game._unfocused_fps_throttled,
		"1.5 Exiting Desktop Pet while genuinely unfocused restores 30 FPS until FOCUS_IN resets to 0",
		{"exit_fps": unfocused_exit_fps, "after_focus_fps": Engine.max_fps}
	)
	game.set_performance_tier("quality")


func _test_2_button_truncation_audit(k: Node) -> void:
	k.pockets.add_item("fruit_apple", 5)
	k.pockets.add_item("tool_flimsy_axe", 1)
	k.home.stage = 1
	k.diy.learn_recipe("diy_stone_axe")

	var cases := [
		{"tag": "1320x828(2x=660x414)", "ui": Vector2(660, 414), "win": Vector2(1320, 828), "sc": 2},
		{"tag": "1320x828(1x)", "ui": Vector2(1320, 828), "win": Vector2(1320, 828), "sc": 1},
		{"tag": "800x500", "ui": Vector2(800, 500), "win": Vector2(800, 500), "sc": 1},
		{"tag": "540x360", "ui": Vector2(540, 360), "win": Vector2(540, 360), "sc": 1},
		{"tag": "440x276", "ui": Vector2(440, 276), "win": Vector2(440, 276), "sc": 1},
	]
	var all_hud_ok := true
	var all_harbor_ok := true
	var all_modals_ok := true

	for c in cases:
		var tag := String(c["tag"])
		var sz := c["ui"] as Vector2
		var hud = k.ui_root.hud
		hud.set_host_window_size(c["win"] as Vector2, int(c["sc"]))
		hud.size = sz
		hud.book_enabled = true
		hud.modal_blocking = false
		hud.dialogue_open = false
		hud.in_interior = false
		hud._layout_controls()
		if not _check_mbtn_subtree_fit("IsleHud(out)", tag, hud):
			all_hud_ok = false
		if tag == "1320x828(2x=660x414)":
			var pk_fit: String = hud._pockets_btn.get_fitted_label()
			var tl_fit: String = hud._tools_btn.get_fitted_label()
			var flush_ok := (
				is_equal_approx(hud._minimap_rect.position.x, hud._pockets_btn.position.x)
				and is_equal_approx(hud._minimap_rect.end.x, hud._tools_btn.position.x + hud._tools_btn.size.x)
			)
			var mm_inner: Rect2 = hud._minimap_inner_rect(hud._minimap_rect, 4.0)
			var mm_ratio := mm_inner.size.x / maxf(1.0, mm_inner.size.y)
			var map_ratio := 112.0 / 96.0
			_assert(
				pk_fit == "口袋" and tl_fit == "工具" and hud._pockets_btn.size.x == 64.0 and flush_ok,
				"2.1 1320x828 (2x) HUD [口袋] & [工具] render untruncated at 64px flush with minimap (132px)",
				{"pk": pk_fit, "tl": tl_fit, "pk_w": hud._pockets_btn.size.x, "mm_r": hud._minimap_rect}
			)
			_assert(
				absf(mm_ratio - map_ratio) < 0.02 and hud._minimap_rect.size.y >= 110.0,
				"2.1b Bottom-right minimap preserves 112:96 aspect ratio without squishing (inner=%s ratio=%.4f vs %.4f)" % [str(mm_inner.size), mm_ratio, map_ratio],
				{"mm_r": hud._minimap_rect, "inner": mm_inner}
			)

		hud.in_interior = true
		hud.interior_editable = true
		hud.home_stage = 1
		hud._layout_controls()
		if not _check_mbtn_subtree_fit("IsleHud(in)", tag, hud):
			all_hud_ok = false
		hud.in_interior = false
		var empty_nearby: Array[Dictionary] = []
		hud.set_nearby_entries(empty_nearby)
		hud._layout_controls()

		# Harbor overlay zero-overlap with widened [口袋][工具] + button fit
		var ho = k.ui_root.harbor_overlay
		ho.hud_ref = hud
		ho.size = sz
		ho.harbor_active = true
		ho.suppressed_by_ui = false
		ho.visible = true
		ho.is_private_room = true
		ho.current_passcode = "SUNNY88"
		ho.status_mode = "connected"
		ho.on_photo_stage = true
		ho._route_panel_open = true
		ho._compute_layout()
		var ho_v: Array = ho.get_layout_audit()
		if not ho_v.is_empty():
			push_error("[OVERLAP] IsleHarborOverlay @ %s: %s" % [tag, str(ho_v)])
			all_harbor_ok = false
		if M.measure_text_px("复制暗号", 12) > ho._copy_code_rect.size.x - 4.0:
			all_harbor_ok = false
		if M.fit_text_px("身边对话", ho._log_toggle_rect.size.x - 4.0, 12) != "身边对话":
			all_harbor_ok = false
		ho.set_harbor_active(false)

		# DailyBook
		var dbk = k.ui_root.daily_book
		dbk.size = sz
		dbk.open(k)
		dbk._layout()
		if not _check_mbtn_subtree_fit("IsleDailyBook", tag, dbk):
			all_modals_ok = false
		dbk.close_immediate()

		# SettingsModal (Tab 0 & Tab 1)
		var sm = k.ui_root.settings_modal
		sm.size = sz
		sm.dev_free_wardrobe = true
		sm.open_modal("general")
		sm._compute_layout()
		all_modals_ok = all_modals_ok and _check_keycap_fit("Settings", tag, "tab_gen", sm._tab_general_rect, "", "常规")
		all_modals_ok = all_modals_ok and _check_keycap_fit("Settings", tag, "tab_mb", sm._tab_maibot_rect, "chat", "麦麦接入")
		if sm._quick_wardrobe_rect.has_area():
			all_modals_ok = all_modals_ok and _check_keycap_fit("Settings", tag, "quick_wardrobe", sm._quick_wardrobe_rect, "shirt", "")
		sm.open_modal("maibot")
		sm._compute_layout()
		all_modals_ok = all_modals_ok and _check_keycap_fit("Settings(mb)", tag, "issue", sm._issue_rect, "copy", "签发令牌")
		if sm._revoke_rect.has_area():
			all_modals_ok = all_modals_ok and _check_keycap_fit("Settings(mb)", tag, "revoke", sm._revoke_rect, "close", "吊销")
		all_modals_ok = all_modals_ok and _check_keycap_fit("Settings(mb)", tag, "open_chat", sm._mb_open_chat_rect, "chat", "岛内聊天")
		all_modals_ok = all_modals_ok and _check_keycap_fit("Settings(mb)", tag, "open_pet", sm._mb_open_pet_rect, "desktop_pet", "进入桌宠")
		if sm._mb_read_screen_rect.has_area():
			all_modals_ok = all_modals_ok and _check_keycap_fit("Settings(mb)", tag, "read_screen", sm._mb_read_screen_rect, "camera", "查看屏幕")
		all_modals_ok = all_modals_ok and _check_keycap_fit("Settings(mb)", tag, "token", sm._mb_token_rect, "copy", "伴随令牌")
		sm._mb_perms_expanded = true
		sm._compute_layout()
		all_modals_ok = all_modals_ok and _check_keycap_fit("Settings(mb)", tag, "revoke_desk", sm._mb_revoke_desktop_rect, "close", "撤回桌面")
		sm.close_modal()

		# PocketModal popovers
		var pm = k.ui_root.pocket_modal
		pm.size = sz
		pm.open_modal()
		pm._open_slot_popover(0)
		for pi in range(pm._popover_btn_rects.size()):
			var pad := pm._popover_actions[pi] as Dictionary
			all_modals_ok = all_modals_ok and _check_keycap_fit("Pocket", tag, String(pad.get("id", "")), pm._popover_btn_rects[pi], "pin", String(pad.get("label", "")))
		pm._open_split_popover(0)
		if pm._split_btn_rects.has("confirm"):
			all_modals_ok = all_modals_ok and _check_keycap_fit("Pocket", tag, "split_ok", pm._split_btn_rects["confirm"] as Rect2, "check", "确认拆分")
		pm.close_modal()

		# SaveManagerModal
		var svm = k.ui_root.save_manager_modal
		svm.size = sz
		svm.setup(k.save_store)
		svm.open_ingame(k.session.slot_name, false, false, Callable(), k.session.volatile_mode)
		svm._compute_layout()
		var save_key: Rect2 = svm._header_save_rect
		all_modals_ok = all_modals_ok and save_key.size.x >= 24 and save_key.size.y >= 20 and not save_key.intersects(svm._header_title_return_rect)
		all_modals_ok = all_modals_ok and Rect2(Vector2.ZERO, sz).encloses(M.key_hint_rect(sz, save_key, "立即保存"))
		all_modals_ok = all_modals_ok and _check_keycap_fit("SaveMgr", tag, "hdr_ret", svm._header_title_return_rect, "logout", "选档页")
		all_modals_ok = all_modals_ok and _check_keycap_fit("SaveMgr", tag, "new", svm._btn_new_rect, "sparkle", "新建家园")
		all_modals_ok = all_modals_ok and _check_keycap_fit("SaveMgr", tag, "import", svm._btn_import_rect, "folder", "导入存档")
		all_modals_ok = all_modals_ok and _check_keycap_fit("SaveMgr", tag, "delete", svm._btn_delete_rect, "" if svm._btn_delete_rect.size.x < 60.0 else "trash", "删除")
		all_modals_ok = all_modals_ok and _check_keycap_fit("SaveMgr", tag, "export", svm._btn_export_rect, "" if svm._btn_export_rect.size.x < 60.0 else "package", "导出")
		all_modals_ok = all_modals_ok and _check_keycap_fit("SaveMgr", tag, "primary", svm._btn_primary_rect, "home", "继续游戏")
		svm.close_modal()

		# HomeModal
		var hm = k.ui_root.home_modal
		hm.size = sz
		hm.open_modal("storage")
		hm._compute_layout()
		for ti in range(IsleHomeModalScript.TABS.size()):
			var tl := String(IsleHomeModalScript.TABS[ti]["short"]) if hm._is_compact else String(IsleHomeModalScript.TABS[ti]["label"])
			all_modals_ok = all_modals_ok and _check_keycap_fit("Home", tag, "tab_%d" % ti, hm._tab_rects[ti], String(IsleHomeModalScript.TABS[ti]["icon"]), tl)
		all_modals_ok = all_modals_ok and _check_keycap_fit("Home", tag, "enter_3d", hm._enter_3d_rect, "sofa", "布置" if hm._is_compact else "布置房间")
		hm.open_modal("upgrade")
		hm._compute_layout()
		all_modals_ok = all_modals_ok and _check_keycap_fit("Home", tag, "cta", hm._cta_rect, "house_edit", "打开改建工坊")
		hm.close_modal()

		# DiyModal (incl. batch x1..x5 at 440x276!)
		var dm = k.ui_root.diy_modal
		dm.size = sz
		dm.open_modal(true, "tools", "workbench")
		dm._compute_layout()
		var is_tiny := (M.ui_tier(sz) == M.TIER_TINY)
		all_modals_ok = all_modals_ok and _check_keycap_fit("DIY", tag, "studio", dm._studio_btn_rect, "cube_plus", "木雕" if is_tiny else "自由木雕")
		all_modals_ok = all_modals_ok and _check_keycap_fit("DIY", tag, "filter", dm._filter_rect, "check", "" if is_tiny else "可制")
		for bi in range(dm._batch_rects.size()):
			all_modals_ok = all_modals_ok and _check_keycap_fit("DIY", tag, "batch_%d" % bi, dm._batch_rects[bi], "", "×%d" % (bi + 1))
		all_modals_ok = all_modals_ok and _check_keycap_fit("DIY", tag, "craft", dm._craft_btn_rect, "hammer", "制作")
		dm.close_modal()

		# TailorModal
		var tm = k.ui_root.tailor_modal
		tm.size = sz
		tm.open_modal("fitting", k._get_player_base_recipe())
		tm._compute_layout()
		var undo_key: Rect2 = tm._undo_rect
		all_modals_ok = all_modals_ok and undo_key.size.x >= 24 and undo_key.size.y >= 20 and tm._body_rect.encloses(tm._rot_mid_rect)
		all_modals_ok = all_modals_ok and Rect2(Vector2.ZERO, sz).encloses(M.key_hint_rect(sz, undo_key, "还原穿搭"))
		for ti in tm._tab_rects.size():
			var tab: Rect2 = tm._tab_rects[ti]
			var spec: Dictionary = tm._tab_defs[ti]
			all_modals_ok = all_modals_ok and M.get_duotone_icon(spec.icon) != null and not tab.intersects(M.key_hint_rect(sz, tab, spec.label))
		all_modals_ok = all_modals_ok and _check_keycap_fit("Tailor", tag, "sec_cta", tm._secondary_cta_rect, "package", "收入衣柜")
		all_modals_ok = all_modals_ok and _check_keycap_fit("Tailor", tag, "cta", tm._cta_rect, "check", "换上买下")
		tm.close_modal()

		# AirportModal
		var am = k.ui_root.airport_modal
		am.size = sz
		am.open_modal()
		am._compute_layout()
		all_modals_ok = all_modals_ok and _check_keycap_fit("Airport", tag, "cta", am._cta_rect, "plane", "前往海港")
		am.close_modal()

		# ContextMenu fitting ticket (穿上买下 at 82..88px)
		var cm = k.ui_root.context_menu
		cm.size = sz
		var tk_acts: Array[Dictionary] = [{"kind": "cabin_buy", "label": "穿上买下"}, {"kind": "cabin_buy", "label": "入柜"}]
		cm.open_at(sz * 0.5, tk_acts, {
			"name": "新到 · 小雏菊连衣裙",
			"price": "1,200 G",
			"balance": "持有 5,000 G",
			"views": [],
			"dyes": [0, 1, 2],
			"on_open_fitting": func(_d): pass,
		})
		all_modals_ok = all_modals_ok and _check_keycap_fit("Ticket", tag, "prim", cm._row_rects[0], "shirt", "穿上买下")
		cm.close_menu()

	_assert(all_hud_ok, "2.2 All HUD buttons have zero '..' truncation across all 5 resolution profiles")
	_assert(all_harbor_ok, "2.3 IsleHarborOverlay has zero overlap with widened [口袋][工具] and zero button truncation")
	_assert(all_modals_ok, "2.4 All audited modals (DailyBook/Settings/Pocket/SaveMgr/Home/DIY/Tailor/Airport/Ticket) have zero static button truncation")


func _left_button(at: Vector2, down: bool, canceled: bool = false) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = at
	ev.pressed = down
	ev.canceled = canceled
	return ev


func _test_handheld_layout_and_clicks(k: Node) -> void:
	var sm = k.ui_root.settings_modal
	var phone: IsleNookPhoneScript = k.ui_root.nook_phone
	sm.open_modal()
	for sz in [Vector2(440, 276), Vector2(440, 320), Vector2(540, 319), Vector2(640, 320), Vector2(640, 340), Vector2(540, 360), Vector2(640, 381), Vector2(660, 396), Vector2(660, 414), Vector2(800, 500), Vector2(1320, 828)]:
		sm.size = sz
		for tab in [0, 1]:
			sm.set_active_tab(tab)
			var audit: Dictionary = sm.get_layout_audit()
			_assert(audit.ok and sm._mb_info_rect.size.y >= 16.0 and sm._mb_bot_mid_rect.size.x >= M.measure_text_px("登录后选择 Bot", 12) + 12.0, "Settings tab %d fits %s with room for feedback" % [tab, sz], audit.issues)
		phone.size = sz
		phone._compute_layout()
		var fits := Rect2(Vector2.ZERO, sz).encloses(phone._phone_rect) and phone._bot_shell.encloses(phone._pill_chat_rect)
		fits = fits and phone._bot_lcd.end.y < phone._pill_chat_rect.position.y
		for cell in phone._app_rects:
			var needed := phone._card_sz + (0.0 if phone._inline_labels else 14.0)
			fits = fits and phone._bot_lcd.encloses(cell) and cell.size.y >= needed
			fits = fits and cell.end.y < phone._page_prev_rect.position.y
			if phone._inline_labels:
				fits = fits and cell.size.x >= phone._card_sz + M.SP_4 + M.measure_text_px("设置", 12)
		_assert(fits, "Phone tiles, captions, pager and chat fit %s" % sz)
	sm.set_active_tab(0)
	var tab_pt: Vector2 = sm._tab_maibot_rect.get_center()
	sm._gui_input(_left_button(tab_pt, true))
	_assert(sm._active_tab == 0 and sm._kstate.is_pressed("tab_maibot"), "Settings press gives feedback before changing tabs")
	sm._gui_input(_left_button(sm._close_rect.get_center(), false))
	_assert(sm.is_open and sm._active_tab == 0, "Sliding onto Close and releasing cancels both actions")
	sm._gui_input(_left_button(tab_pt, true))
	sm._gui_input(_left_button(tab_pt, false, true))
	_assert(sm._active_tab == 0 and sm._kstate.pressed_id.is_empty(), "Canceled mouse release has no effect")
	sm._gui_input(_left_button(tab_pt, true))
	sm._gui_input(_left_button(tab_pt, false))
	_assert(sm._active_tab == 1, "Releasing on the pressed tab switches to MaiBot")
	sm.close_modal()
	phone.open_phone()
	var target := phone._page_next_rect.get_center()
	phone._gui_input(_left_button(target, true))
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.position = phone._pill_chat_rect.get_center()
	phone._gui_input(drag)
	_assert(phone._page == 0 and phone._kstate.pressed_id.is_empty(), "Dragging away lifts the page key")
	drag.position = target
	phone._gui_input(drag)
	_assert(phone._kstate.is_pressed("page_next"), "Dragging back restores page key feedback")
	phone._gui_input(_left_button(target, false))
	_assert(phone._page == 1, "Releasing over the original key advances the page")
	var app := phone._app_rects[4].get_center()
	phone._gui_input(_left_button(app, true))
	phone._gui_input(_left_button(phone._app_rects[5].get_center(), false))
	_assert(phone.is_open and not sm.is_open, "Dragging from settings to rescue launches neither")
	phone._set_page(0)
	_assert(phone._page_slide_dir < 0.0, "Returning to the previous page reverses the animation")
	phone.close_phone()


func _test_3_hud_cleanup_hover_and_nook_phone(k: Node) -> void:
	var hud = k.ui_root.hud
	hud.set_host_window_size(Vector2(1320, 828), 2)
	hud.size = Vector2(660, 414)
	hud.book_enabled = true
	hud.modal_blocking = false
	hud.dialogue_open = false
	hud.in_interior = false
	hud._chrome_alpha = 1.0
	hud._process(0.016)
	hud._layout_controls()

	# 3.1 Top-left HUD hides _focus_btn, makes book_btn square icon-only, clears OS tooltip_text
	var no_os_tooltips := true
	for hb in [hud._phone_btn, hud._settings_btn, hud.book_btn, hud._recenter_btn, hud._exit_in_btn, hud._pockets_btn, hud._tools_btn, hud._decor_btn, hud._storage_btn, hud._room_light_btn]:
		if hb != null and not hb.tooltip_text.is_empty():
			no_os_tooltips = false
	_assert(
		not hud._focus_btn.visible
		and hud.book_btn.visible
		and hud.book_btn.icon_only
		and hud.book_btn.display_label.is_empty()
		and is_equal_approx(hud.book_btn.size.x, hud.book_btn.size.y)
		and no_os_tooltips,
		"3.1 Top-left HUD permanently hides _focus_btn, renders book_btn icon-only square, and clears OS tooltip_text"
	)

	# 3.2 Hovering book_btn displays instant "状态" hover chip; moving away clears it
	_assert(hud.get_active_hover_label_info().is_empty(), "3.2a Resting HUD displays no hover label chip")
	var mm_book := InputEventMouseMotion.new()
	mm_book.position = Rect2(hud.book_btn.position, hud.book_btn.size).get_center()
	hud._input(mm_book)
	var hov_book: Dictionary = hud.get_active_hover_label_info()
	var hov_book_r: Rect2 = hov_book.get("rect", Rect2()) as Rect2
	_assert(
		String(hov_book.get("label", "")) == "状态"
		and hov_book_r.has_area()
		and hov_book_r.position.y >= hud.book_btn.position.y + hud.book_btn.size.y
		and Rect2(Vector2.ZERO, hud.size).encloses(hov_book_r),
		"3.2b Hovering book_btn displays crisp '状态' hover chip cleanly below button",
		hov_book
	)

	# Hover _phone_btn, _settings_btn, _recenter_btn
	var mm_ph := InputEventMouseMotion.new()
	mm_ph.position = Rect2(hud._phone_btn.position, hud._phone_btn.size).get_center()
	hud._input(mm_ph)
	var lbl_ph := String(hud.get_active_hover_label_info().get("label", ""))
	var mm_set := InputEventMouseMotion.new()
	mm_set.position = Rect2(hud._settings_btn.position, hud._settings_btn.size).get_center()
	hud._input(mm_set)
	var lbl_set := String(hud.get_active_hover_label_info().get("label", ""))
	var mm_out := InputEventMouseMotion.new()
	mm_out.position = Vector2(330, 207)
	hud._input(mm_out)
	_assert(
		lbl_ph == "掌机" and lbl_set == "设置" and hud.get_active_hover_label_info().is_empty(),
		"3.2c Hover chips switch cleanly for 掌机 / 设置 and disappear when cursor leaves",
		{"ph": lbl_ph, "set": lbl_set}
	)

	# Compact mode bottom button hover chip flips cleanly ABOVE button inside viewport
	hud.set_host_window_size(Vector2(540, 360), 1)
	hud.size = Vector2(540, 360)
	hud._layout_controls()
	var mm_pk := InputEventMouseMotion.new()
	mm_pk.position = Rect2(hud._pockets_btn.position, hud._pockets_btn.size).get_center()
	hud._input(mm_pk)
	var hov_pk: Dictionary = hud.get_active_hover_label_info()
	var hov_pk_r: Rect2 = hov_pk.get("rect", Rect2()) as Rect2
	_assert(
		hud._pockets_btn.icon_only
		and String(hov_pk.get("label", "")) == "口袋"
		and hov_pk_r.end.y <= hud._pockets_btn.position.y
		and Rect2(Vector2.ZERO, hud.size).encloses(hov_pk_r),
		"3.2d Compact icon-only bottom button hover chip places '口袋' cleanly ABOVE button without clipping",
		hov_pk
	)
	hud._input(mm_out)

	# 3.2e Same-width nearby pill transition ("铲除野花" -> "挖起幼苗") updates display_label and triggers redraw without idle redraws
	var prev_k_proc := k.is_processing()
	k.set_process(false)
	hud.set_host_window_size(Vector2(1320, 828), 2)
	hud.size = Vector2(660, 414)
	var nearby_wildflower: Array[Dictionary] = [{"key": "wildflower_0", "label": "铲除野花", "icon": "shovel", "multi": false, "disabled": false}]
	var nearby_sprout: Array[Dictionary] = [{"key": "sprout_0", "label": "挖起幼苗", "icon": "shovel", "multi": false, "disabled": false}]
	var nearby_clear: Array[Dictionary] = []
	hud.set_nearby_entries(nearby_wildflower)
	await process_frame
	await process_frame
	var nb0 = hud._nearby_btns[0]
	var w_before: float = nb0.size.x
	var nb0_draws := {"count": 0}
	var nb0_draw_cb := func() -> void:
		nb0_draws["count"] = int(nb0_draws["count"]) + 1
	nb0.draw.connect(nb0_draw_cb)
	hud.set_nearby_entries(nearby_sprout)
	await process_frame
	await process_frame
	var draws_after_change: int = int(nb0_draws["count"])
	hud._layout_controls()
	await process_frame
	await process_frame
	var draws_after_noop: int = int(nb0_draws["count"])
	nb0.draw.disconnect(nb0_draw_cb)
	_assert(
		is_equal_approx(nb0.size.x, w_before)
		and nb0.display_label == "挖起幼苗"
		and draws_after_change >= 1
		and draws_after_noop == draws_after_change,
		"3.2e Same-width nearby pill transition ('铲除野花' -> '挖起幼苗') updates display_label and triggers redraw cleanly without idle redraws",
		{"w_before": w_before, "w_after": nb0.size.x, "lbl": nb0.display_label, "draws_change": draws_after_change, "draws_noop": draws_after_noop}
	)
	hud.set_nearby_entries(nearby_clear)
	k.set_process(prev_k_proc)
	await process_frame

	# 3.3 NookPhone 16 apps ("focus" on Page 2 before "desktop_pet"), single centered "聊天" bottom button, Escape close
	var phone: IsleNookPhoneScript = k.ui_root.nook_phone
	var focus_idx := IsleNookPhoneScript.APPS.find_custom(func(a): return String(a.get("id", "")) == "focus")
	var pet_idx := IsleNookPhoneScript.APPS.find_custom(func(a): return String(a.get("id", "")) == "desktop_pet")
	_assert(
		IsleNookPhoneScript.APPS.size() == 16
		and focus_idx == 14
		and pet_idx == 15
		and phone._is_app_unlocked("focus"),
		"3.3 NookPhone has 16 apps with unlocked 'focus' at Page 2 slot 7 (idx 14) right before 'desktop_pet' (idx 15)"
	)

	phone.size = Vector2(660, 414)
	phone.open_phone()
	phone.finish_open_animation_immediately()
	_assert(
		phone._pill_chat_rect.has_area()
		and absf(phone._pill_chat_rect.get_center().x - phone._bot_lcd.get_center().x) <= 1.5
		and not phone._pill_miles_rect.has_area()
		and not phone._pill_mute_rect.has_area()
		and not phone._pill_close_rect.has_area()
		and not phone._collect_hit_rects().has("pill_miles")
		and not phone._collect_hit_rects().has("pill_mute")
		and not phone._collect_hit_rects().has("pill_close"),
		"3.4 NookPhone bottom bar removes 印记/音效/合盖 and centers single 聊天 button"
	)

	# Escape closes NookPhone reliably
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	phone._unhandled_input(esc)
	await process_frame
	_assert(not phone.is_open, "3.5 Pressing Escape closes IsleNookPhone cleanly")

	# Launching "focus" app opens miles_modal on "today" tab
	phone.open_phone()
	phone._launch_idx(focus_idx)
	await process_frame
	_assert(
		not phone.is_open
		and k.ui_root.miles_modal.is_open
		and k.ui_root.miles_modal.active_tab == "today",
		"3.6 Launching NookPhone 'focus' app opens Life Marks 'today' tab with Pomodoro focus card"
	)
	k.ui_root.miles_modal.close_modal()
	await process_frame


func _test_4_tool_ring_clean_copy(k: Node) -> void:
	k.pockets.unequip()
	for i in range(k.pockets.slots.size()):
		k.pockets.slots[i] = {}
	k.pockets.add_item("tool_flimsy_axe", 1)
	k.pockets.add_item("tool_stone_axe", 1)
	k.pockets.add_item("tool_golden_axe", 1)
	# Clear durability fields to test pure tier-label absence
	for s_i in range(3):
		var sd: Dictionary = k.pockets.get_slot(s_i) as Dictionary
		sd.erase("durability")
		k.pockets.slots[s_i] = sd
	k.pockets.equip_slot(0)

	var ring = k.ui_root.tool_ring_ui
	ring.size = Vector2(660, 414)
	ring.open_ring()

	# Locate the ring slot corresponding to pockets.equipped_slot and the unequipped ring slots
	var eq_ring_idx := -1
	var uneq_ring_idxs: Array[int] = []
	for ri in range(8):
		var ps_i: int = k.tool_ring.resolve_pocket_slot_for_ring(ri, k.pockets)
		if ps_i == k.pockets.equipped_slot:
			eq_ring_idx = ri
		elif ps_i >= 0:
			uneq_ring_idxs.append(ri)

	# Equipped slot -> shows "当前手持", never tier filler
	ring._hover_idx = eq_ring_idx
	var eq_lines: Dictionary = ring.get_hub_display_lines()
	_assert(
		eq_ring_idx >= 0 and String(eq_lines.get("subtitle", "")) == "当前手持",
		"4.1 Tool ring hub shows '当前手持' for equipped tool without durability",
		{"eq_ring_idx": eq_ring_idx, "lines": eq_lines}
	)

	# Unequipped tools -> empty subtitle (ZERO "轻巧工具" / "常用工具" / "金色工坊"!)
	var banned := ["轻巧工具", "常用工具", "金色工坊"]
	var clean_subs := not uneq_ring_idxs.is_empty()
	for r_idx in uneq_ring_idxs:
		ring._hover_idx = r_idx
		var lines: Dictionary = ring.get_hub_display_lines()
		var sub := String(lines.get("subtitle", ""))
		if not sub.is_empty():
			clean_subs = false
		for b_txt in banned:
			if b_txt in sub:
				clean_subs = false
	# Also unequip slot 0 and verify flimsy tool has empty subtitle
	k.pockets.unequip()
	ring._hover_idx = eq_ring_idx
	var flimsy_lines: Dictionary = ring.get_hub_display_lines()
	_assert(
		clean_subs and String(flimsy_lines.get("subtitle", "")).is_empty(),
		"4.2 Tool ring hub completely removes redundant '轻巧工具' / '常用工具' / '金色工坊' copy for unequipped tools",
		flimsy_lines
	)
	ring.close_ring()


func _tap_pan_key(k: Node, key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		if pressed:
			k.player_controller._process(0.05)


func _release_left(k: Node, point: Vector2) -> void:
	var release := InputEventMouseButton.new()
	release.position = point
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	k.ui_root.get_ui_viewport().push_input(release, true)


func _test_5_fast_double_click_and_tree_safety(k: Node) -> void:
	# Equip stone axe (non-felling wood-harvesting axe: 3 chops harvest wood, 4th must NEVER fall through to fell_tree!)
	k.pockets.unequip()
	for i in range(k.pockets.slots.size()):
		k.pockets.slots[i] = {}
	k.pockets.add_item("tool_stone_axe", 1)
	k.pockets.equip_slot(0)

	# Find a live tree on the island with a walkable adjacent tile
	var tree_pid := ""
	var tree_cell := Vector2i(-1, -1)
	var stand_cell := Vector2i(-1, -1)
	for pid_k in k.tile_map.placements.keys():
		var pd := k.tile_map.placements[pid_k] as Dictionary
		if not IsleTreesScript.is_tree_kind(String(pd.get("kind", ""))):
			continue
		var tc := Vector2i(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
		for off in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
			var sc: Vector2i = tc + off
			if k.tile_map.in_bounds(sc.x, sc.y) and k.tile_map.get_walkable_land(sc.x, sc.y):
				tree_pid = String(pid_k)
				tree_cell = tc
				stand_cell = sc
				break
		if not tree_pid.is_empty():
			break

	_assert(not tree_pid.is_empty(), "5.0 Located live island tree (%s) with walkable adjacent tile" % tree_pid)
	if tree_pid.is_empty():
		return

	k.teleport_player_to_cell(stand_cell)
	k.rocks_dig.tree_chops_today.erase(tree_pid)
	var tree_wp: Vector3 = k.tile_map.cell_center_world(tree_cell.x, tree_cell.y)
	var hit := {"ok": true, "indoor": false, "cell": tree_cell, "pos": tree_wp}
	var cm = k.ui_root.context_menu
	cm.size = Vector2(660, 414)
	var screen_pt := Vector2(330.0, 207.0)
	var ui_pt: Vector2 = k.ui_root.screen_to_ui(screen_pt)

	# A touch is already up when the controller dispatches. No simulated mouse hold.
	k._on_world_left_clicked(screen_pt, hit.merged({"touch_tap": true}))
	cm._update_hold(Time.get_ticks_msec(), false)
	_assert(cm.is_open and not cm._drag_select and cm._actions.size() >= 2
		and cm._actions[0].kind == "chop_tree" and not k.rocks_dig.tree_chops_today.has(tree_pid),
		"Touch release opens tree choices without executing an axe action")
	cm.close_menu()

	# Short taps stay quiet, but the second tap can still harvest wood.
	var second_hit := hit.merged({"is_double_click": true})
	for chop_n in range(1, 4):
		k._on_world_left_clicked(screen_pt, hit)
		cm._update_hold(cm._hold_started_ms + cm.HOLD_MS - 1, true)
		_assert(not cm.is_open and cm._actions.size() >= 2 and String(cm._actions[0].get("kind", "")) == "chop_tree", "5.%da Click #1 on tree waits without opening the menu" % chop_n)
		_release_left(k, ui_pt)
		_assert(not cm.is_open and cm._hold_started_ms < 0, "Short release cancels the pending ring")
		k._on_world_left_clicked(screen_pt, second_hit)
		_release_left(k, ui_pt)
		await process_frame
		var chops_now: int = int(k.rocks_dig.tree_chops_today.get(tree_pid, 0))
		_assert(
			not cm.is_open
			and chops_now == chop_n
			and k.tile_map.placements.has(tree_pid)
			and IsleTreesScript.is_tree_kind(String((k.tile_map.placements[tree_pid] as Dictionary).get("kind", ""))),
			"5.%db Fast double-click #%d directly executes 取木 without felling tree (chops=%d)" % [chop_n, chop_n, chops_now]
		)

	# 4th fast double-click after 3 wood harvests MUST NOT fell the tree; instead toasts "这棵树今天已经取满木材了"!
	k.ui_root.hud.clear_toast()
	k._on_world_left_clicked(screen_pt, hit)
	var a0_4th: Dictionary = cm._actions[0] if not cm._actions.is_empty() else {}
	var a1_4th: Dictionary = cm._actions[1] if cm._actions.size() >= 2 else {}
	_assert(
		not cm.is_open
		and bool(a0_4th.get("disabled", false))
		and String(a0_4th.get("label", "")) == "今日已取满"
		and String(a1_4th.get("kind", "")) == "fell_tree"
		and bool(a1_4th.get("no_double_click", false)),
		"5.4a After 3 chops, actions[0] is disabled '今日已取满' and '砍断' carries no_double_click=true",
		{"a0": a0_4th, "a1": a1_4th}
	)
	_release_left(k, ui_pt)
	k._on_world_left_clicked(screen_pt, second_hit)
	_release_left(k, ui_pt)
	await process_frame
	_assert(
		not cm.is_open
		and k.ui_root.hud._toast_text == "这棵树今天已经取满木材了"
		and k.tile_map.placements.has(tree_pid)
		and IsleTreesScript.is_tree_kind(String((k.tile_map.placements[tree_pid] as Dictionary).get("kind", ""))),
		"5.4b 4th fast double-click gently toasts depletion message and protects the tree from being felled",
		{"toast": k.ui_root.hud._toast_text, "kind": String((k.tile_map.placements.get(tree_pid, {}) as Dictionary).get("kind", ""))}
	)
	k._on_world_left_clicked(screen_pt, hit)
	cm._update_hold(cm._hold_started_ms + cm.HOLD_MS, true)
	_assert(cm._drag_row_at(cm._row_rects[0].get_center()) == -1, "A disabled action cannot receive a drag")
	var fell_button: Vector2 = cm._row_rects[1].get_center()
	_assert(cm._drag_row_at(fell_button) == 1 and cm._drag_row_at(ui_pt.move_toward(fell_button, 20.0)) == -1, "Felling requires a direct hit, even when dragging in its direction")
	_release_left(k, ui_pt)

	# 5.5 Cabin showroom price ticket MUST NEVER auto-buy on fast double-click!
	var ticket_dispatched := {"count": 0}
	var td_cb := func(_act: Dictionary) -> void: ticket_dispatched["count"] += 1
	cm.action_selected.connect(td_cb)
	var tk_buy_acts: Array[Dictionary] = [{"kind": "cabin_buy", "label": "买下"}]
	cm.open_at(Vector2(300, 220), tk_buy_acts, {
		"name": "复古台灯",
		"price": "800 G",
		"balance": "持有 5,000 G",
		"footprint": Vector2i(1, 1),
	})
	await process_frame
	var ticket_cam: Vector3 = k.camera_rig.desired_target_pos
	_tap_pan_key(k, KEY_D)
	_assert(cm.is_open and k.camera_rig.desired_target_pos == ticket_cam, "5.5a Price tickets still block keyboard camera pan")
	var mb_tk := InputEventMouseButton.new()
	mb_tk.button_index = MOUSE_BUTTON_LEFT
	mb_tk.pressed = true
	mb_tk.double_click = true
	mb_tk.position = Vector2(300, 220)
	cm._input(mb_tk)
	_assert(
		int(ticket_dispatched["count"]) == 0,
		"5.5 Fast double-click on Cabin showroom price ticket NEVER auto-buys"
	)
	cm.close_menu()

	# 5.6 confirm_menu actions (e.g. return_from_harbor) MUST NOT auto-dispatch on fast double-click!
	var conf_acts: Array[Dictionary] = [{"kind": "return_from_harbor", "label": "返航回家", "confirm_menu": true}]
	cm.open_at(Vector2(300, 220), conf_acts)
	cm._input(mb_tk)
	_assert(
		int(ticket_dispatched["count"]) == 0 and not cm.is_open,
		"5.6 Fast double-click on confirm_menu action never auto-dispatches"
	)

	# 5.7 Far-away double_click (>28px from _anchor_pos) MUST NOT trigger first action even when mb.double_click==true!
	var safe_acts: Array[Dictionary] = [
		{"kind": "chop_tree", "label": "取木"},
		{"kind": "tree", "label": "摇树"},
	]
	cm.open_at(Vector2(300, 220), safe_acts)
	var mb_far := InputEventMouseButton.new()
	mb_far.button_index = MOUSE_BUTTON_LEFT
	mb_far.pressed = true
	mb_far.double_click = true
	mb_far.position = Vector2(360, 220) # 60px away (> 28px)
	cm._input(mb_far)
	_assert(
		int(ticket_dispatched["count"]) == 0 and not cm.is_open,
		"5.7 Far-away mb.double_click (>28px from anchor) closes menu without auto-executing"
	)

	# 5.8 fell_tree & return_from_harbor & trade_otter blocked by kind even if flags omitted!
	for blk_act in [
		{"kind": "fell_tree", "label": "砍断"},
		{"kind": "return_from_harbor", "label": "返航回家"},
		{"kind": "trade_otter", "label": "送扇贝给浪哲"},
	]:
		var ba_arr: Array[Dictionary] = [blk_act]
		cm.open_at(Vector2(300, 220), ba_arr)
		cm._input(mb_tk)
	cm.action_selected.disconnect(td_cb)
	_assert(
		int(ticket_dispatched["count"]) == 0,
		"5.8 fell_tree, return_from_harbor, and trade_otter NEVER auto-dispatch on double-click even without flags",
		ticket_dispatched
	)

	# With a shovel, the second action transplants the tree. Observe dispatch
	# without removing the target needed for the camera and right-click tests.
	k.pockets.unequip()
	var bare: Array = k.resolve_world_actions(hit)
	_assert(bare.size() == 1 and bare[0].kind == "tree", "Bare hands offer only shake on a mature tree")
	k.stamina.current = 1
	k.pockets.add_item("tool_shovel", 1)
	k.pockets.equip_slot(1)
	var listeners: Array = cm.action_selected.get_connections()
	for listener in listeners:
		cm.action_selected.disconnect(listener.callable)
	var picked: Array = []
	var observe := func(action: Dictionary) -> void: picked.append(action)
	cm.action_selected.connect(observe)
	k.camera_rig.focus_world_pos(tree_wp, true)
	k._on_world_left_clicked(screen_pt, hit)
	cm._update_hold(cm._hold_started_ms + cm.HOLD_MS, true)
	_assert(cm.is_open and cm._drag_select and cm._radial_layout, "Holding opens a directional action ring")
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.position = ui_pt + Vector2(36, 0)
	k.ui_root.get_ui_viewport().push_input(drag, true)
	_assert(cm._hover_row == 1, "Dragging toward the right action highlights it before reaching its button")
	_release_left(k, ui_pt)
	_assert(not cm.is_open and picked.is_empty(), "Releasing at the origin cancels the gesture")
	k._on_world_left_clicked(screen_pt, hit)
	cm._update_hold(cm._hold_started_ms + cm.HOLD_MS, true)
	_release_left(k, drag.position)
	_assert(not cm.is_open and picked.size() == 1 and picked[0].kind == "shovel_cell" and picked[0].cell == tree_cell, "Releasing toward the second action selects transplant once")
	k._on_world_left_clicked(screen_pt, hit)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	k.ui_root.get_ui_viewport().push_input(esc, true)
	_assert(not cm.is_open and cm._hold_started_ms < 0, "Escape cancels the hold before opening")
	k._on_world_right_clicked(screen_pt, hit)
	_assert(cm.is_open and not cm._drag_select, "Right click still opens a persistent action menu")
	await process_frame
	var before_actor: Vector3 = k.player_actor.global_position
	var before_anchor: Vector2 = cm._anchor_pos
	var before_pan: Vector3 = k.camera_rig.desired_target_pos
	var editor := LineEdit.new()
	k.ui_root.get_ui_viewport().add_child(editor)
	editor.grab_focus()
	_tap_pan_key(k, KEY_D)
	_assert(editor.has_focus() and k.camera_rig.desired_target_pos == before_pan, "5.8a Typing in a focused editor still blocks camera pan")
	editor.release_focus()
	editor.queue_free()
	_tap_pan_key(k, KEY_D)
	_assert(
		cm.is_open and k.player_controller.input_blocked and not k.player_controller.camera_framing_only
		and k.camera_rig.desired_target_pos.x > before_pan.x
		and k.player_actor.global_position.is_equal_approx(before_actor),
		"5.8b D pans the camera with tree actions open, without moving the actor or enabling world clicks"
	)
	# Allow a full UI pixel of travel even on the small headless viewport.
	k.camera_rig._process(0.1)
	await process_frame
	_assert(cm.is_open and cm._anchor_pos.x < before_anchor.x, "5.8c The action menu follows the clicked point as the camera pans")
	_tap_pan_key(k, KEY_A)
	_tap_pan_key(k, KEY_W)
	var moved_up: bool = k.camera_rig.desired_target_pos.z < before_pan.z
	_tap_pan_key(k, KEY_S)
	_assert(moved_up and k.camera_rig.desired_target_pos.is_equal_approx(before_pan) and cm.is_open, "5.8d A, W and S also pan without selecting an action")
	if cm.is_open and cm._row_rects.size() == 2:
		var select := InputEventMouseButton.new()
		select.button_index = MOUSE_BUTTON_LEFT
		select.pressed = true
		select.position = cm._row_rects[1].get_center()
		cm._input(select)
	_assert(not cm.is_open and picked.size() == 2 and picked[1].kind == "shovel_cell" and picked[1].cell == tree_cell, "5.8e The moved transplant button still targets the original tree")
	cm.action_selected.disconnect(observe)
	for listener in listeners:
		cm.action_selected.connect(listener.callable, listener.flags)
	k.pockets.unequip()
	k.stamina.current = 0

	k.camera_rig.focus_world_pos(tree_wp, true)
	k._on_world_right_clicked(Vector2(1.0, screen_pt.y), hit)
	var opened_at_edge: bool = cm.is_open
	cm.action_selected.connect(td_cb)
	_tap_pan_key(k, KEY_D)
	k.camera_rig._process(0.1)
	await process_frame
	cm.action_selected.disconnect(td_cb)
	_assert(opened_at_edge and not cm.is_open and ticket_dispatched.count == 0, "5.8f Panning a right-click target off screen dismisses the menu without acting")
	cm.close_menu()

	# 5.9 Single-option double-click dedup: double-clicking a single-option bare-handed mature crop harvests ONCE and never triggers a 2nd action!
	var c_dbl := Vector2i(-1, -1)
	var c_stand := Vector2i(-1, -1)
	for cz in range(25, 85):
		for cx in range(25, 85):
			if k.tile_map.get_ground(cx, cz) == 1 and k.tile_map.get_any_placement_at(cx, cz).is_empty() and k.tile_map.get_walkable_land(cx, cz + 1):
				c_dbl = Vector2i(cx, cz)
				c_stand = Vector2i(cx, cz + 1)
				break
		if c_dbl.x >= 0:
			break
	if c_dbl.x >= 0:
		k.tile_map.add_placement({
			"id": "r34_dbl_single_crop",
			"kind": "crop",
			"item_id": "start_tomato",
			"cx": c_dbl.x,
			"cz": c_dbl.y,
			"w": 1,
			"h": 1,
			"blocking": false,
			"meta": {"crop_type": "tomato", "produce_id": "crop_tomato", "stage": 3, "yield_count": 1, "watered_days": 0},
		})
		k.teleport_player_to_cell(c_stand)
		var crop_wp: Vector3 = k.tile_map.cell_center_world(c_dbl.x, c_dbl.y)
		var hit_c1 := {"ok": true, "indoor": false, "cell": c_dbl, "pos": crop_wp, "is_double_click": false}
		var hit_c2 := {"ok": true, "indoor": false, "cell": c_dbl, "pos": crop_wp, "is_double_click": true}
		var before_tom: int = k.pockets.count_item("crop_tomato")
		k._on_world_left_clicked(Vector2(330, 207), hit_c1)
		var stage_after_1: int = int(((k.tile_map.placements["r34_dbl_single_crop"] as Dictionary).get("meta", {}) as Dictionary).get("stage", 0))
		k._on_world_left_clicked(Vector2(330, 207), hit_c2)
		_assert(
			k.pockets.count_item("crop_tomato") == before_tom + 1
			and stage_after_1 == 1
			and not k.player_controller.is_moving()
			and not cm.is_open,
			"5.9 Single-option double-click executes harvest once on click #1 and swallows duplicate click #2 without walking or opening menu",
			{"tom": k.pockets.count_item("crop_tomato"), "stage": stage_after_1, "moving": k.player_controller.is_moving(), "menu": cm.is_open}
		)
