extends SceneTree
## Headless UX Verification Suite for Worktree B:
##   1. Crystal-clear Life Marks (`nook_miles.json`) task & milestone descriptions + legacy save hydration (`import_save_dict`).
##   2. Removal of preachy filler copy & `心仪兑换签` in `IsleNookMilesModal` + numeric Today progress & Stamp tier target display.
##   3. Multi-resolution layout bounds across 1320x828, 800x500, 540x360, and 440x276.
##   4. Click-and-hold draggable scrollbar (mid-thumb no-jump, smooth drag 0 -> mid -> max, track click-jump, off-window release fallback)
##      across IsleNookMilesModal, IslePassportModal (prefix & suffix), IsleCompanionChatModal (_stick_to_bottom latch), and IsleMailboxModal.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleScrollbarDragScript = preload("res://scripts/isle/ui/isle_scrollbar_drag.gd")

const TEST_RES: Array[Vector2i] = [
	Vector2i(1320, 828),
	Vector2i(800, 500),
	Vector2i(540, 360),
	Vector2i(440, 276),
]

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_root: String = ""


class UxTestHost extends Control:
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


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("[PASS] %s" % label)
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		push_error("[FAIL] " + msg)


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


func _send_mouse_down(ctrl: Control, pos: Vector2, btn: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = btn
	mb.pressed = true
	mb.position = pos
	ctrl._gui_input(mb)


func _send_mouse_move(ctrl: Control, pos: Vector2, mask: int = MOUSE_BUTTON_MASK_LEFT) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.button_mask = mask
	ctrl._gui_input(mm)


func _send_mouse_up(ctrl: Control, pos: Vector2, btn: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = btn
	mb.pressed = false
	mb.position = pos
	ctrl._gui_input(mb)


func _set_res(ctrl: Control, res: Vector2i) -> void:
	ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ctrl.position = Vector2.ZERO
	ctrl.size = Vector2(float(res.x), float(res.y))


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_data_and_legacy_hydration()
	_test_copy_contract_audit()
	_test_scrollbar_helper_unit()

	var base_tmp := OS.get_environment("TMPDIR")
	if base_tmp.is_empty():
		base_tmp = "/tmp"
	_tmp_root = base_tmp.trim_suffix("/").path_join("maivalley_miles_sb_check_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(_tmp_root)

	var host := UxTestHost.new()
	root.add_child(host)
	host.setup_host()

	var kernel := IsleKernelScript.new()
	host.add_child(kernel)
	host.isle_kernel = kernel
	var boot_res: Dictionary = kernel.boot(
		host,
		PackedStringArray(["--isle", "--isle-slot=ux_b_chk", "--isle-seed=20260522", "--isle-skip-onboarding", "--isle-sim-utc=1779420600", "--no-resident-gateway"]),
		_tmp_root
	)
	_assert(bool(boot_res.get("ok", false)), "boot_isolated_kernel_ok", boot_res)
	await process_frame
	await process_frame

	await _test_multi_res_layouts(kernel)
	_test_nook_miles_scrollbar_drag(kernel)
	_test_passport_scrollbars_drag(kernel)
	_test_companion_chat_scrollbar_drag(kernel)
	_test_mailbox_scrollbar_drag(kernel)
	await _test_round7_misc_ui_polish(kernel)

	kernel.ui_root.close_all_modals(true)
	host.queue_free()
	await process_frame
	_rm_rf(_tmp_root)

	print("[SUMMARY] isle_miles_and_scrollbar_ux_check: passed=%d failed=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _test_data_and_legacy_hydration() -> void:
	var db := IsleContentDBScript.new()
	_assert(db.load_all(), "content_db_loads_updated_nook_miles_json")
	_assert(db.arrival_guide_steps.size() == 6, "arrival_guide_has_6_steps", db.arrival_guide_steps.size())
	_assert(db.miles_plus_pool.size() == 23, "miles_plus_pool_has_23_tasks", db.miles_plus_pool.size())
	_assert(db.milestones.size() >= 27, "milestones_loaded", db.milestones.size())

	var vague_phrases: Array[String] = [
		"随手理理草坪",
		"林间拾几根落枝",
		"摇摇树冠听风声",
		"追着花间小虫挥一网",
		"迎蝶蜂停花润泽花圃",
		"挑块顺眼的草坪",
		"带点山谷特产去小屋换零花",
	]
	var bad_hits: Array[String] = []
	for ag_v in db.arrival_guide_steps:
		var ag := ag_v as Dictionary
		var t := String(ag.get("title", "")).strip_edges()
		if t.length() < 8:
			bad_hits.append("short_ag:%s" % String(ag.get("id", "")))
		for vp in vague_phrases:
			if t.find(vp) >= 0:
				bad_hits.append("vague_ag:%s" % t)
	for mp_v in db.miles_plus_pool:
		var mp := mp_v as Dictionary
		var t := String(mp.get("title", "")).strip_edges()
		if t.length() < 8:
			bad_hits.append("short_mp:%s" % String(mp.get("id", "")))
		var tgt := int(mp.get("target", 1))
		if t.find(str(tgt)) < 0:
			bad_hits.append("missing_target_num:%s=%s" % [String(mp.get("id", "")), t])
		for vp in vague_phrases:
			if t.find(vp) >= 0:
				bad_hits.append("vague_mp:%s" % t)
	for ms_v in db.milestones:
		var ms := ms_v as Dictionary
		var dsc := String(ms.get("desc", "")).strip_edges()
		if dsc.length() < 8:
			bad_hits.append("short_ms_desc:%s" % String(ms.get("id", "")))
	_assert(bad_hits.is_empty(), "all_life_marks_descriptions_crystal_clear_with_targets", bad_hits)

	# Verify focus_sessions_completed milestone & daily task describe completing Pomodoro focus (not merely opening)
	var focus_ms_ok := false
	for ms_f in db.milestones:
		var mfd := ms_f as Dictionary
		if String(mfd.get("stat", "")) == "focus_sessions_completed":
			var fdsc := String(mfd.get("desc", ""))
			focus_ms_ok = ("完成" in fdsc or "完整结束" in fdsc) and ("番茄" in fdsc or "专注" in fdsc)
	var focus_mp_ok := false
	for mp_f in db.miles_plus_pool:
		var mpd := mp_f as Dictionary
		if String(mpd.get("stat", "")) == "focus_sessions_completed":
			var ft := String(mpd.get("title", ""))
			focus_mp_ok = ("完成" in ft) and ("番茄" in ft or "专注" in ft)
	_assert(focus_ms_ok and focus_mp_ok, "focus_sessions_completed_copy_accurately_requires_completion")

	# Verify existing save import_save_dict hydrates stale card titles/places from nook_miles.json!
	var nm := IsleNookMilesScript.new()
	nm.setup(db)
	nm.import_save_dict({
		"plus_day_key": 205,
		"active_plus_cards": [
			{"slot": 0, "id": "mp_weeds_5", "title": "随手理理草坪", "place": "草坪", "stat": "weeds_picked", "start_val": 0, "target": 3, "reward": 200, "mult": 1, "claimed": false},
			{"slot": 1, "id": "mp_branches_5", "title": "林间拾几根落枝", "place": "林间", "stat": "branches_picked", "start_val": 0, "target": 3, "reward": 200, "mult": 1, "claimed": false},
			{"slot": 2, "id": "mp_sell_500", "title": "带点山货去小屋换零花", "place": "小屋", "stat": "bells_earned", "start_val": 0, "target": 100, "reward": 200, "mult": 1, "claimed": false},
		],
	})
	_assert(nm.active_plus_cards.size() == 3, "legacy_save_keeps_3_cards")
	var c0 := nm.active_plus_cards[0] as Dictionary
	var c1 := nm.active_plus_cards[1] as Dictionary
	var c2 := nm.active_plus_cards[2] as Dictionary
	_assert(String(c0.get("title", "")) == "在户外拔除 3 丛地面杂草" and String(c0.get("place", "")) == "草地", "import_save_dict_hydrates_mp_weeds_5", c0)
	_assert(String(c1.get("title", "")) == "在树下捡起 3 根掉落的树枝" and String(c1.get("place", "")) == "树林", "import_save_dict_hydrates_mp_branches_5", c1)
	_assert(String(c2.get("title", "")) == "出售物品累计赚取 100 G" and String(c2.get("place", "")) == "管理小屋", "import_save_dict_hydrates_mp_sell_500", c2)

	# Verify sanitize_active_cards_for_context also refreshes stale titles directly
	c0["title"] = "随手理理草坪"
	nm.active_plus_cards[0] = c0
	nm.sanitize_active_cards_for_context(42, {"is_lake": false})
	_assert(String((nm.active_plus_cards[0] as Dictionary).get("title", "")) == "在户外拔除 3 丛地面杂草", "sanitize_refreshes_stale_card_title")


func _test_copy_contract_audit() -> void:
	var miles_src := FileAccess.get_file_as_string("res://scripts/isle/ui/isle_nook_miles_modal.gd")
	var forbidden_miles: Array[String] = [
		"心仪兑换签",
		"顺其自然的足迹",
		"日子还长，顺其自然就好",
		"已加入心仪兑换",
		"慢慢安顿",
		"湖畔时光",
		"海岛时光",
		"生活特权与配方",
		"次点滴",
		"等待第一枚纪念印",
	]
	var leaks: Array[String] = []
	for bad in forbidden_miles:
		if miles_src.find(bad) >= 0:
			leaks.append(bad)
	_assert(leaks.is_empty(), "nook_miles_modal_zero_preachy_filler_and_zero_pinned_tag", leaks)
	_assert(miles_src.find("pinned_offer_id") < 0 and miles_src.find("\"pin_offer\"") < 0, "nook_miles_modal_zero_dead_pinned_offer_refs")
	_assert(miles_src.find("signal pin_offer_requested") >= 0, "nook_miles_modal_preserves_pin_offer_signal")
	_assert(miles_src.find("还差 %s 印记") >= 0, "nook_miles_modal_redeem_counter_shows_deficit_pill")
	_assert(miles_src.find("当前累计：%s") >= 0, "nook_miles_modal_stamp_inspector_shows_factual_total")
	_assert(miles_src.find("达 %s G") >= 0 and miles_src.find("达 %s") >= 0, "nook_miles_modal_stamp_inspector_shows_tier_targets")
	_assert(miles_src.find("%d/%d G") >= 0 and miles_src.find("%d/%d") >= 0, "nook_miles_modal_today_cards_show_numeric_progress")

	var mail_src := FileAccess.get_file_as_string("res://scripts/isle/ui/isle_mailbox_modal.gd")
	var mail_leaks: Array[String] = []
	for mbad in ["适合围炉叙旧", "适合海边漫步", "适合打理家园"]:
		if mail_src.find(mbad) >= 0:
			mail_leaks.append(mbad)
	_assert(mail_leaks.is_empty(), "mailbox_modal_zero_preachy_filler_copy", mail_leaks)


func _test_scrollbar_helper_unit() -> void:
	var sb := IsleScrollbarDragScript.new()
	sb.configure(Rect2(100.0, 20.0, 4.0, 120.0), 480.0, 120.0, 0.0, 360.0, 18.0, 6.0)
	_assert(sb.hit_rect.size.x >= 16.0, "scrollbar_hit_rect_expanded_to_16px", sb.hit_rect)
	_assert(sb.thumb_rect.size.y >= 18.0 and is_equal_approx(sb.thumb_rect.position.y, 20.0), "scrollbar_thumb_starts_at_top", sb.thumb_rect)

	# Mid-thumb grab must NOT jump scroll
	var press_ev := InputEventMouseButton.new()
	press_ev.button_index = MOUSE_BUTTON_LEFT
	press_ev.pressed = true
	press_ev.position = Vector2(102.0, sb.thumb_rect.position.y + sb.thumb_rect.size.y * 0.6)
	var r0 := sb.handle_event(press_ev, Vector2.ZERO, 0.0, 360.0)
	_assert(bool(r0["consumed"]) and sb.is_dragging and is_equal_approx(float(r0["scroll"]), 0.0) and not bool(r0["changed"]), "scrollbar_mid_thumb_grab_zero_jump", r0)

	# Off-window mouse release safety fallback (motion with button_mask == 0)
	var lost_ev := InputEventMouseMotion.new()
	lost_ev.position = Vector2(102.0, 80.0)
	lost_ev.button_mask = 0
	var r_lost := sb.handle_event(lost_ev, Vector2.ZERO, 0.0, 360.0)
	_assert(not sb.is_dragging and bool(r_lost["redraw"]), "scrollbar_button_mask_zero_auto_releases", r_lost)


func _test_multi_res_layouts(kernel: Node) -> void:
	var mm: Control = kernel.ui_root.miles_modal
	var pm: Control = kernel.ui_root.passport_modal
	var cm: Control = kernel.ui_root.companion_chat_modal
	var mbm: Control = kernel.ui_root.mailbox_modal

	for res in TEST_RES:
		var rtag := "%dx%d" % [res.x, res.y]
		for tab in ["today", "stamps", "redeem"]:
			_set_res(mm, res)
			mm.open_modal(tab)
			var mr: Rect2 = mm._panel_rect
			var ok_m := mr.position.x >= -0.5 and mr.position.y >= -0.5 and mr.end.x <= float(res.x) + 0.5 and mr.end.y <= float(res.y) + 0.5
			_assert(ok_m, "miles_modal_bounds_%s_%s" % [tab, rtag], mr)
		if res.x >= 800:
			mm.open_modal("today")
			mm.queue_redraw()
			await process_frame
			await process_frame
			var has_ov_redeem := false
			var has_ov_stamps := false
			var has_dead_pin := false
			for rh in mm._right_hit_items:
				var rk := String((rh as Dictionary).get("kind", ""))
				var rid := String((rh as Dictionary).get("id", ""))
				if rk == "pin_offer":
					has_dead_pin = true
				elif rid == "ov_goto_redeem":
					has_ov_redeem = true
				elif rid == "ov_goto_stamps":
					has_ov_stamps = true
			_assert(not has_ov_redeem and not has_ov_stamps and not has_dead_pin, "miles_today_right_page_overview_omits_duplicate_tab_jumps_and_pin_%s" % rtag, mm._right_hit_items)
		mm.close_modal()

		_set_res(pm, res)
		pm.open_modal()
		var pa: Dictionary = pm.get_layout_audit()
		_assert(int(pa.get("overflow", -1)) == 0 and int(pa.get("internal_overlaps", -1)) == 0, "passport_modal_bounds_%s" % rtag, pa)
		pm.close_modal()

		_set_res(cm, res)
		cm.open_modal()
		var ca: Dictionary = cm.get_layout_audit()
		_assert(bool(ca.get("ok", false)), "companion_chat_modal_bounds_%s" % rtag, ca)
		cm.close_modal()

		_set_res(mbm, res)
		mbm.open_modal(0)
		var br: Rect2 = mbm.get_panel_rect()
		var ok_b := br.position.x >= -0.5 and br.position.y >= -0.5 and br.end.x <= float(res.x) + 0.5 and br.end.y <= float(res.y) + 0.5
		_assert(ok_b, "mailbox_modal_bounds_%s" % rtag, br)
		mbm.close_modal()


func _test_nook_miles_scrollbar_drag(kernel: Node) -> void:
	var mm: Control = kernel.ui_root.miles_modal
	_set_res(mm, Vector2i(800, 500))
	mm.open_modal("stamps")
	_assert(mm._max_scroll > 50.0, "miles_stamps_has_positive_scroll_range", mm._max_scroll)
	_assert(mm._scrollbar.track_rect.has_area() and mm._scrollbar.thumb_rect.has_area(), "miles_scrollbar_geometry_configured", mm._scrollbar.track_rect)

	var tr: Rect2 = mm._scrollbar.track_rect
	var th: Rect2 = mm._scrollbar.thumb_rect
	var cx := tr.position.x + tr.size.x * 0.5
	var grab_y := th.position.y + th.size.y * 0.65

	# Hover cursor check
	_send_mouse_move(mm, Vector2(cx, grab_y), 0)
	_assert(mm._scrollbar.is_hovered and mm.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "miles_scrollbar_hover_sets_pointing_hand")

	# 1. Mid-thumb grab -> zero jump
	_send_mouse_down(mm, Vector2(cx, grab_y))
	_assert(mm._scrollbar.is_dragging and is_equal_approx(mm._scroll_y, 0.0), "miles_scrollbar_mid_thumb_grab_no_jump", mm._scroll_y)

	# 2. Drag to middle
	var travel := tr.size.y - th.size.y
	var mid_y := grab_y + travel * 0.5
	_send_mouse_move(mm, Vector2(cx, mid_y), MOUSE_BUTTON_MASK_LEFT)
	_assert(mm._scroll_y > mm._max_scroll * 0.35 and mm._scroll_y < mm._max_scroll * 0.65, "miles_scrollbar_drag_to_mid", [mm._scroll_y, mm._max_scroll])

	# 3. Drag to bottom (max_scroll)
	var bot_y := grab_y + travel + 10.0
	_send_mouse_move(mm, Vector2(cx, bot_y), MOUSE_BUTTON_MASK_LEFT)
	_assert(absf(mm._scroll_y - mm._max_scroll) <= 1.5, "miles_scrollbar_drag_to_max", [mm._scroll_y, mm._max_scroll])

	# 4. Release
	_send_mouse_up(mm, Vector2(cx, bot_y))
	_assert(not mm._scrollbar.is_dragging, "miles_scrollbar_release_clears_dragging")

	# 5. Track click jump near top
	var top_click_y := tr.position.y + 4.0
	_send_mouse_down(mm, Vector2(cx, top_click_y))
	_assert(mm._scrollbar.is_dragging and mm._scroll_y < mm._max_scroll * 0.25, "miles_scrollbar_track_click_jumps_up", [mm._scroll_y, mm._max_scroll])
	_send_mouse_up(mm, Vector2(cx, top_click_y))
	mm.close_modal()


func _test_passport_scrollbars_drag(kernel: Node) -> void:
	for pw in ["悠闲漫步的", "星光下的", "湖畔吹风的", "热爱手作的", "早起泡茶的", "自在生长的", "追逐微风的", "听雨的", "晒太阳的", "看云的"]:
		if not kernel.nook_miles.unlocked_prefixes.has(pw):
			kernel.nook_miles.unlocked_prefixes.append(pw)
	for sw in ["谷主", "生活家", "园艺师", "钓鱼人", "旅伴", "造梦者", "收藏家", "漫游者", "木匠", "观察者"]:
		if not kernel.nook_miles.unlocked_suffixes.has(sw):
			kernel.nook_miles.unlocked_suffixes.append(sw)

	var pm: Control = kernel.ui_root.passport_modal
	_set_res(pm, Vector2i(800, 500))
	pm.open_modal()
	pm._toggle_word_tray()
	pm._pref_scroll_y = 0.0
	pm._suff_scroll_y = 0.0
	pm._rebuild_interactive_hits()

	_assert(pm._pref_max_scroll > 20.0 and pm._suff_max_scroll > 20.0, "passport_both_columns_scrollable", [pm._pref_max_scroll, pm._suff_max_scroll])
	_assert(pm._pref_scrollbar.track_rect.has_area() and pm._suff_scrollbar.track_rect.has_area(), "passport_both_scrollbars_configured")

	# Prefix column: mid-thumb no-jump -> mid -> max -> release -> track click up
	var ptr: Rect2 = pm._pref_scrollbar.track_rect
	var pth: Rect2 = pm._pref_scrollbar.thumb_rect
	var pcx := ptr.position.x + ptr.size.x * 0.5
	var pgrab := pth.position.y + pth.size.y * 0.6
	var ptravel := ptr.size.y - pth.size.y
	_send_mouse_down(pm, Vector2(pcx, pgrab))
	_assert(pm._pref_scrollbar.is_dragging and is_equal_approx(pm._pref_scroll_y, 0.0), "passport_pref_mid_thumb_no_jump", pm._pref_scroll_y)
	_send_mouse_move(pm, Vector2(pcx, pgrab + ptravel * 0.5), MOUSE_BUTTON_MASK_LEFT)
	_assert(pm._pref_scroll_y > pm._pref_max_scroll * 0.3 and pm._pref_scroll_y < pm._pref_max_scroll * 0.7 and is_equal_approx(pm._suff_scroll_y, 0.0), "passport_pref_drag_mid_isolated", [pm._pref_scroll_y, pm._suff_scroll_y])
	_send_mouse_move(pm, Vector2(pcx, pgrab + ptravel + 8.0), MOUSE_BUTTON_MASK_LEFT)
	_assert(absf(pm._pref_scroll_y - pm._pref_max_scroll) <= 1.5, "passport_pref_drag_max", [pm._pref_scroll_y, pm._pref_max_scroll])
	_send_mouse_up(pm, Vector2(pcx, pgrab + ptravel + 8.0))
	_send_mouse_down(pm, Vector2(pcx, ptr.position.y + 3.0))
	_assert(pm._pref_scroll_y < pm._pref_max_scroll * 0.25, "passport_pref_track_click_up", pm._pref_scroll_y)
	_send_mouse_up(pm, Vector2(pcx, ptr.position.y + 3.0))

	# Suffix column: mid-thumb no-jump -> mid -> max -> release -> track click up
	var str_r: Rect2 = pm._suff_scrollbar.track_rect
	var sth: Rect2 = pm._suff_scrollbar.thumb_rect
	var scx := str_r.position.x + str_r.size.x * 0.5
	var sgrab := sth.position.y + sth.size.y * 0.6
	var stravel := str_r.size.y - sth.size.y
	var pref_before_s: float = float(pm._pref_scroll_y)
	_send_mouse_down(pm, Vector2(scx, sgrab))
	_assert(pm._suff_scrollbar.is_dragging and is_equal_approx(pm._suff_scroll_y, 0.0), "passport_suff_mid_thumb_no_jump", pm._suff_scroll_y)
	_send_mouse_move(pm, Vector2(scx, sgrab + stravel * 0.5), MOUSE_BUTTON_MASK_LEFT)
	_assert(pm._suff_scroll_y > pm._suff_max_scroll * 0.3 and pm._suff_scroll_y < pm._suff_max_scroll * 0.7 and is_equal_approx(pm._pref_scroll_y, pref_before_s), "passport_suff_drag_mid_isolated", [pm._suff_scroll_y, pm._pref_scroll_y])
	_send_mouse_move(pm, Vector2(scx, sgrab + stravel + 8.0), MOUSE_BUTTON_MASK_LEFT)
	_assert(absf(pm._suff_scroll_y - pm._suff_max_scroll) <= 1.5, "passport_suff_drag_max", [pm._suff_scroll_y, pm._suff_max_scroll])
	_send_mouse_up(pm, Vector2(scx, sgrab + stravel + 8.0))
	_send_mouse_down(pm, Vector2(scx, str_r.position.y + 3.0))
	_assert(pm._suff_scroll_y < pm._suff_max_scroll * 0.25, "passport_suff_track_click_up", pm._suff_scroll_y)
	_send_mouse_up(pm, Vector2(scx, str_r.position.y + 3.0))
	pm.close_modal()


func _test_companion_chat_scrollbar_drag(kernel: Node) -> void:
	var comp: Variant = kernel.maibot_companion
	comp._messages.clear()
	for i in range(24):
		comp._messages.append({
			"id": "sb_msg_%d" % i,
			"who": "me" if (i % 2 == 0) else "bot",
			"text": "测试第 %d 条聊天消息，用于检验对话窗口垂直滑条拖动与贴底状态联动。" % (i + 1),
			"timestamp_unix": 1700000000 + i,
			"pending": false,
		})

	var cm: Control = kernel.ui_root.companion_chat_modal
	_set_res(cm, Vector2i(800, 500))
	cm.open_modal()
	_assert(cm._max_scroll > 80.0 and cm._stick_to_bottom and absf(cm._scroll_offset - cm._max_scroll) <= 1.0, "chat_starts_latched_at_bottom", [cm._scroll_offset, cm._max_scroll, cm._stick_to_bottom])
	_assert(cm._scrollbar.track_rect.has_area() and cm._scrollbar.thumb_rect.has_area(), "chat_scrollbar_configured")

	var tr: Rect2 = cm._scrollbar.track_rect
	var th: Rect2 = cm._scrollbar.thumb_rect
	var cx := tr.position.x + tr.size.x * 0.5
	var grab_y := th.position.y + th.size.y * 0.55
	var travel := tr.size.y - th.size.y

	# 1. Grab mid-thumb at bottom -> zero jump
	_send_mouse_down(cm, Vector2(cx, grab_y))
	_assert(cm._scrollbar.is_dragging and absf(cm._scroll_offset - cm._max_scroll) <= 1.0, "chat_scrollbar_mid_thumb_grab_no_jump", [cm._scroll_offset, cm._max_scroll])

	# 2. Drag UP to middle -> unlatches _stick_to_bottom!
	_send_mouse_move(cm, Vector2(cx, grab_y - travel * 0.5), MOUSE_BUTTON_MASK_LEFT)
	_assert(cm._scroll_offset > cm._max_scroll * 0.25 and cm._scroll_offset < cm._max_scroll * 0.75 and not cm._stick_to_bottom, "chat_scrollbar_drag_up_unlatches_stick_to_bottom", [cm._scroll_offset, cm._max_scroll, cm._stick_to_bottom])

	# 3. Drag UP to top (0.0)
	_send_mouse_move(cm, Vector2(cx, grab_y - travel - 10.0), MOUSE_BUTTON_MASK_LEFT)
	_assert(cm._scroll_offset <= 1.5 and not cm._stick_to_bottom, "chat_scrollbar_drag_to_top", [cm._scroll_offset, cm._stick_to_bottom])
	_send_mouse_up(cm, Vector2(cx, grab_y - travel - 10.0))

	# 4. New incoming message while unlatched must NOT snap back to bottom!
	comp._messages.append({"id": "sb_msg_new", "who": "bot", "text": "新来的一条消息，不应把用户拉回底部。", "timestamp_unix": 1700000100, "pending": false})
	cm._on_companion_messages_changed()
	_assert(cm._scroll_offset <= 1.5 and not cm._stick_to_bottom, "chat_unlatched_stays_at_top_on_new_message", [cm._scroll_offset, cm._stick_to_bottom])

	# 5. Drag back down to bottom -> re-latches _stick_to_bottom!
	var th_top: Rect2 = cm._scrollbar.thumb_rect
	var grab_top := th_top.position.y + th_top.size.y * 0.5
	var travel2: float = float(cm._scrollbar.track_rect.size.y) - th_top.size.y
	_send_mouse_down(cm, Vector2(cx, grab_top))
	_send_mouse_move(cm, Vector2(cx, grab_top + travel2 + 10.0), MOUSE_BUTTON_MASK_LEFT)
	_assert(absf(cm._scroll_offset - cm._max_scroll) <= 1.5 and cm._stick_to_bottom, "chat_scrollbar_drag_to_bottom_relatches_stick", [cm._scroll_offset, cm._max_scroll, cm._stick_to_bottom])
	_send_mouse_up(cm, Vector2(cx, grab_top + travel2 + 10.0))

	# 6. Track click near top jumps up and unlatches
	_send_mouse_down(cm, Vector2(cx, tr.position.y + 4.0))
	_assert(cm._scroll_offset < cm._max_scroll * 0.25 and not cm._stick_to_bottom, "chat_scrollbar_track_click_jumps_and_unlatches", [cm._scroll_offset, cm._stick_to_bottom])
	_send_mouse_up(cm, Vector2(cx, tr.position.y + 4.0))
	cm.close_modal()


func _test_mailbox_scrollbar_drag(kernel: Node) -> void:
	var dk: int = kernel.clock.get_current_day_key()
	kernel.mailbox.letters.clear()
	var long_body := ""
	for li in range(28):
		long_body += "这是信件正文第 %d 行内容，用来验证长信件阅读器右侧滑条的拖动与点击跳转表现。\n" % (li + 1)
	kernel.mailbox.deliver_letter("麦叔", "长信件滚动测试", long_body, dk, {})

	var mbm: Control = kernel.ui_root.mailbox_modal
	_set_res(mbm, Vector2i(800, 500))
	mbm.open_modal(0)
	_assert(mbm._body_max_scroll >= 6, "mailbox_long_letter_has_scroll_lines", mbm._body_max_scroll)
	_assert(mbm._body_scrollbar.track_rect.has_area() and mbm._body_scrollbar.thumb_rect.has_area(), "mailbox_scrollbar_configured")

	var tr: Rect2 = mbm._body_scrollbar.track_rect
	var th: Rect2 = mbm._body_scrollbar.thumb_rect
	var cx := tr.position.x + tr.size.x * 0.5
	var grab_y := th.position.y + th.size.y * 0.6
	var travel := tr.size.y - th.size.y

	# 1. Mid-thumb grab -> zero jump
	_send_mouse_down(mbm, Vector2(cx, grab_y))
	_assert(mbm._body_scrollbar.is_dragging and mbm._body_scroll_line == 0, "mailbox_scrollbar_mid_thumb_no_jump", mbm._body_scroll_line)

	# 2. Drag to middle
	_send_mouse_move(mbm, Vector2(cx, grab_y + travel * 0.5), MOUSE_BUTTON_MASK_LEFT)
	_assert(mbm._body_scroll_line > 0 and mbm._body_scroll_line < mbm._body_max_scroll, "mailbox_scrollbar_drag_mid", [mbm._body_scroll_line, mbm._body_max_scroll])

	# 3. Drag to bottom (max line)
	_send_mouse_move(mbm, Vector2(cx, grab_y + travel + 10.0), MOUSE_BUTTON_MASK_LEFT)
	_assert(mbm._body_scroll_line == mbm._body_max_scroll, "mailbox_scrollbar_drag_max", [mbm._body_scroll_line, mbm._body_max_scroll])

	# 4. Release
	_send_mouse_up(mbm, Vector2(cx, grab_y + travel + 10.0))
	_assert(not mbm._body_scrollbar.is_dragging, "mailbox_scrollbar_release_clears_dragging")

	# 5. Track click near top jumps back toward 0
	_send_mouse_down(mbm, Vector2(cx, tr.position.y + 4.0))
	_assert(mbm._body_scroll_line < mbm._body_max_scroll / 2, "mailbox_scrollbar_track_click_jumps_up", [mbm._body_scroll_line, mbm._body_max_scroll])
	_send_mouse_up(mbm, Vector2(cx, tr.position.y + 4.0))
	mbm.close_modal()


func _test_round7_misc_ui_polish(kernel: Node) -> void:
	# 1. Bulletin board empty state + live disabled/enabled state for 贴留言 and 删除所选
	kernel.mailbox.bulletin_notes.clear()
	var mbm: Control = kernel.ui_root.mailbox_modal
	_set_res(mbm, Vector2i(440, 276))
	kernel.ui_root.open_bulletin()
	_assert(mbm._active_tab == 2 and mbm._board_empty != null and mbm._board_empty.visible, "bulletin_empty_state_visible_when_no_notes")
	_assert(mbm._post_btn != null and mbm._post_btn.disabled, "bulletin_post_btn_disabled_when_empty")
	_assert(mbm._delete_btn != null and mbm._delete_btn.disabled, "bulletin_delete_btn_disabled_without_selection")

	# Whitespace-only must stay disabled
	mbm._text.text = "   \t  "
	mbm._text.text_changed.emit(mbm._text.text)
	_assert(mbm._post_btn.disabled, "bulletin_post_btn_disabled_on_whitespace_only")

	# Real text enables 贴留言 live via text_changed
	mbm._text.text = "欢迎来小岛做客！"
	mbm._text.text_changed.emit(mbm._text.text)
	_assert(not mbm._post_btn.disabled, "bulletin_post_btn_enabled_on_text_changed")

	# Clearing text disables 贴留言 again
	mbm._text.text = ""
	mbm._text.text_changed.emit("")
	_assert(mbm._post_btn.disabled, "bulletin_post_btn_redisabled_on_clear")

	# Add a note and check selection enables/disables 删除所选
	kernel.mailbox.append_note({
		"note_id": "n_r7_1",
		"text": "留言测试",
		"author_fp": "hb_self_test",
		"author_home": "小岛",
		"author_name": "麦麦",
		"game_date_label": "2026-04-11",
	})
	mbm.refresh_notes()
	_assert(not mbm._board_empty.visible, "bulletin_empty_state_hidden_when_notes_exist")
	_assert(mbm._delete_btn.disabled, "bulletin_delete_btn_disabled_before_selecting_note")
	mbm._notes.select(0)
	mbm._notes.item_selected.emit(0)
	_assert(not mbm._delete_btn.disabled, "bulletin_delete_btn_enabled_when_deletable_note_selected")
	mbm._notes.deselect_all()
	mbm._sync_board_buttons()
	_assert(mbm._delete_btn.disabled, "bulletin_delete_btn_disabled_after_deselect")
	mbm.close_modal()
	kernel.mailbox.bulletin_notes.clear()

	# 2. Nook Miles unified tabs & warm light pills (no dark #3A3631 charcoal pills)
	var miles_src := FileAccess.get_file_as_string("res://scripts/isle/ui/isle_nook_miles_modal.gd")
	_assert(miles_src.find("#3A3631") < 0, "miles_modal_no_dark_charcoal_price_pills")
	_assert(miles_src.find("M.draw_icon_keycap(self, tr") >= 0, "miles_modal_uses_unified_draw_icon_keycap_tabs")
	var mm: Control = kernel.ui_root.miles_modal
	for res_m in [Vector2i(440, 276), Vector2i(640, 320), Vector2i(660, 414), Vector2i(1320, 828)]:
		_set_res(mm, res_m)
		mm.open_modal("redeem")
		var tab_end: float = (mm._tab_rects[2] as Rect2).end.x if mm._tab_rects.size() >= 3 else 0.0
		var odo_x: float = (mm._odometer_rect as Rect2).position.x
		_assert(tab_end < odo_x - 2.0, "miles_header_tabs_clear_of_odometer_%dx%d" % [res_m.x, res_m.y], [tab_end, odo_x])
		mm.close_modal()

	# 3. Photo album responsive grid (3x2 at 440x276, 4x2 at 640x320, 4x3 at 660x414 & 1320x828) + lightbox roundtrip
	var photo_dir := _tmp_root.path_join("r7_album_photos")
	DirAccess.make_dir_recursive_absolute(photo_dir)
	var img_p := Image.create(32, 20, false, Image.FORMAT_RGBA8)
	img_p.fill(Color("#D8A679"))
	for pi in range(14):
		img_p.save_png(photo_dir.path_join("photo_%d_000001.png" % (1775900000 + pi * 60)))
	var alb: Control = kernel.ui_root.photo_album_modal
	alb.photos_dir_override = photo_dir
	alb.open_modal()
	for spec in [
		{"res": Vector2i(440, 276), "want": 6},
		{"res": Vector2i(640, 320), "want": 8},
		{"res": Vector2i(660, 414), "want": 12},
		{"res": Vector2i(1320, 828), "want": 12},
	]:
		var r_a: Vector2i = spec["res"]
		var want_n: int = int(spec["want"])
		_set_res(alb, r_a)
		alb._selected_idx = -1
		alb._compute_layout()
		var ga: Dictionary = alb.get_layout_audit()
		_assert(alb._card_entries.size() == want_n and int(ga["overflow"]) == 0 and int(ga["internal_overlaps"]) == 0, "album_responsive_grid_%dx%d_shows_%d" % [r_a.x, r_a.y, want_n], [alb._card_entries.size(), ga])
		# Click first thumbnail -> enters lightbox
		var c0: Vector2 = ((alb._card_entries[0] as Dictionary)["rect"] as Rect2).get_center()
		_send_mouse_down(alb, c0)
		_send_mouse_up(alb, c0)
		var lba: Dictionary = alb.get_layout_audit()
		_assert(alb._selected_idx == 0 and int(lba["overflow"]) == 0 and int(lba["internal_overlaps"]) == 0, "album_lightbox_open_clean_%dx%d" % [r_a.x, r_a.y], lba)
		# Right-click returns to grid
		_send_mouse_down(alb, Vector2(12.0, 12.0), MOUSE_BUTTON_RIGHT)
		_assert(alb._selected_idx == -1 and alb.is_open, "album_right_click_returns_to_grid_%dx%d" % [r_a.x, r_a.y])
	alb.close_modal()
	alb.photos_dir_override = ""

	# 4. Fishing Tourney derby modal: never shows "0 / 0", disabled actions non-interactive in hit rects, live derby enables CTA
	var ev_views_src := FileAccess.get_file_as_string("res://scripts/isle/ui/isle_event_modal_views.gd")
	_assert(ev_views_src.find("\"%d / %d\" % [bal, lt]") < 0, "event_modal_views_removed_0_slash_0_bal_lt_format")
	var evm: Control = kernel.ui_root.event_modal
	# Set clock to 2nd Saturday of April 2026 (2026-04-11 10:00 local) -> Fishing Tourney active derby window
	var tz_e: int = kernel.clock.timezone_offset_sec
	var apr11_utc: int = Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 4, "day": 11, "hour": 10, "minute": 0, "second": 0}) - tz_e
	kernel.clock.initialize_fresh("north", apr11_utc)
	kernel.seasonal_events.fish_pts_balance = 0
	kernel.seasonal_events.fish_pts_lifetime = 0
	kernel.seasonal_events.fish_derby_box.clear()
	kernel.seasonal_events.derby_active = false
	_set_res(evm, Vector2i(440, 276))
	evm.open_modal("fishing_tourney", 0)
	var hits: Dictionary = evm._collect_hit_rects()
	_assert(hits.has("cta") and evm._is_btn_enabled("cta"), "fishing_tourney_live_cta_enabled_and_interactive")
	_assert(not hits.has("sec1") and not hits.has("sec2") and not hits.has("sec3"), "fishing_tourney_locked_buttons_excluded_from_hit_rects", hits.keys())
	evm.close_modal()
	await process_frame
