extends Control
## Player and bound agent edit the same versioned Markdown profile, separately for each resident.
## Upgraded to Rounded Millennium Pixel Hardware chassis w/ live character limit badge & recessed LCD bezel.
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Key = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleResidentTraitsScript = preload("res://scripts/isle/core/isle_resident_traits.gd")
const IsleResidentTraitsEditorScript = preload("res://scripts/isle/ui/isle_resident_traits_editor.gd")

const DOCUMENT_LIMIT: int = 8192
const TAB_TEXT := "text"
const TAB_TRAITS := "traits"

var editor := TextEdit.new()
var close_btn := Key.new("close", "关闭", "normal", Vector2(28, 26), true)
var apply := Key.new("check", "保存档案", "coral", Vector2(96, 28), false, "保存")
var title := ""
var card := Rect2()
var on_save: Callable
var is_open: bool = false

var _closing: bool = false
var _discard_armed: bool = false
var _save_err_hint: String = ""
var _initial_text: String = ""
var _ui_tier: int = M.TIER_DESKTOP
var _header_h: float = 40.0
var _editor_bezel: Rect2 = Rect2()
var _active_tab: String = TAB_TEXT
var _bound_cid: String = ""
var _bound_kernel: Variant = null
var _bound_state: IsleResidentState = null
var _traits_editor: IsleResidentTraitsEditorScript = IsleResidentTraitsEditorScript.new()
var _kstate: M.KeycapState = M.KeycapState.new()
var _tab_text_rect: Rect2 = Rect2()
var _tab_traits_rect: Rect2 = Rect2()


func _init() -> void:
	add_child(editor)
	add_child(close_btn)
	add_child(apply)


func _ready() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	close_btn.pressed.connect(_request_close)
	apply.pressed.connect(_try_save)
	editor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	editor.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	editor.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	editor.add_theme_font_size_override("font_size", 12)
	editor.add_theme_constant_override("line_spacing", 4)
	editor.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	editor.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	editor.add_theme_color_override("selection_color", Color("#86D69D", 0.45))
	editor.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FCF9F1"), 10, 8))
	editor.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FCF9F1"), 10, 8))
	M.apply_read_only_input_style(editor, 10, 8)
	editor.text_changed.connect(_on_text_changed)
	resized.connect(_layout)
	_layout()


func _has_traits_dirty() -> bool:
	return _bound_state != null and _traits_editor.is_dirty()


func set_active_tab(tab_id: String) -> void:
	if tab_id == TAB_TRAITS and _bound_state == null:
		return
	if tab_id != TAB_TEXT and tab_id != TAB_TRAITS:
		return
	_active_tab = tab_id
	editor.visible = (_active_tab == TAB_TEXT)
	if _active_tab == TAB_TRAITS:
		if editor.has_focus():
			editor.release_focus()
	elif is_open and visible:
		editor.grab_focus()
	_layout()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	if _tab_text_rect.has_area():
		hits["tab_text"] = _tab_text_rect
	if _tab_traits_rect.has_area():
		hits["tab_traits"] = _tab_traits_rect
	if _active_tab == TAB_TRAITS and _bound_state != null:
		var te_hits := _traits_editor.get_hit_rects()
		for tk in te_hits.keys():
			hits[String(tk)] = te_hits[tk]
	return hits


func _on_text_changed() -> void:
	_discard_armed = false
	_save_err_hint = ""
	var too_long := editor.text.length() > DOCUMENT_LIMIT
	apply.disabled = too_long
	apply.queue_redraw()
	queue_redraw()


func _try_save() -> void:
	if not is_open or _closing:
		return
	if editor.text.length() > DOCUMENT_LIMIT:
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	var text_dirty := (editor.text != _initial_text)
	var traits_dirty := _has_traits_dirty()
	if not traits_dirty:
		if on_save.is_valid() and bool(on_save.call(editor.text)):
			ValleyPocketUiTheme.play_sfx("success", self)
			_initial_text = editor.text
			_discard_armed = false
			_save_err_hint = ""
			close_immediate()
		else:
			ValleyPocketUiTheme.play_sfx("deny", self)
			_save_err_hint = "保存未完成，档案可能已更新，请重新打开"
			queue_redraw()
		return

	var sess: IsleSession = _bound_kernel.session if is_instance_valid(_bound_kernel) else null
	var habits_dirty := _traits_editor.is_habits_dirty()
	var habit_arg: Variant = null
	var count_arg: Variant = null
	if habits_dirty:
		habit_arg = _traits_editor.draft_learned_habits
		count_arg = _traits_editor.draft_habit_counts
	if not text_dirty:
		var tr_res := IsleResidentTraitsScript.commit_resident_profile_tags(
			sess,
			_bound_state,
			_traits_editor.draft_traits,
			_traits_editor.draft_hobbies,
			_traits_editor.draft_chronotype,
			"player",
			_traits_editor.draft_duties,
			habit_arg,
			count_arg
		)
		if bool(tr_res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("success", self)
			_traits_editor.mark_saved()
			_discard_armed = false
			_save_err_hint = ""
			close_immediate()
		else:
			ValleyPocketUiTheme.play_sfx("deny", self)
			var r_s := String(tr_res.get("reason", ""))
			_save_err_hint = "只读存档无法保存" if r_s in ["read_only_session", "ephemeral_scene_read_only", "commit_unknown_write_locked"] else "特质保存未完成"
			queue_redraw()
		return

	if sess == null:
		ValleyPocketUiTheme.play_sfx("deny", self)
		_save_err_hint = "保存未完成"
		queue_redraw()
		return
	var clean_t := IsleResidentTraitsScript.copy_clean_strings(_traits_editor.draft_traits)
	var clean_h := IsleResidentTraitsScript.copy_clean_strings(_traits_editor.draft_hobbies)
	var clean_d := IsleResidentTraitsScript.copy_clean_strings(_traits_editor.draft_duties)
	var clean_lh := IsleResidentTraitsScript.copy_clean_strings(_traits_editor.draft_learned_habits)
	var clean_hc := IsleResidentTraitsScript.copy_clean_habit_counts(_traits_editor.draft_habit_counts)
	var clean_c := _traits_editor.draft_chronotype
	var save_both := func() -> Dictionary:
		if not on_save.is_valid() or not bool(on_save.call(editor.text)):
			return {"ok": false, "reason": "document_save_failed"}
		var pr := _bound_state.set_personality_profile(clean_t, clean_h, clean_c, clean_d)
		if not bool(pr.get("ok", false)):
			return pr
		if not habits_dirty:
			return pr
		return _bound_state.set_learned_habits(clean_lh, clean_hc)
	var both_res := sess.commit_op("player", "edit_profile_and_traits", save_both)
	if bool(both_res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		_initial_text = editor.text
		_traits_editor.mark_saved()
		_discard_armed = false
		_save_err_hint = ""
		close_immediate()
	else:
		ValleyPocketUiTheme.play_sfx("deny", self)
		var r_b := String(both_res.get("reason", ""))
		if r_b in ["read_only_session", "ephemeral_scene_read_only", "commit_unknown_write_locked"]:
			_save_err_hint = "只读存档无法保存"
		else:
			_save_err_hint = "保存未完成，档案可能已更新，请重新打开"
		queue_redraw()


func close_editor() -> void:
	_request_close()


func close_immediate() -> void:
	is_open = false
	_closing = false
	_discard_armed = false
	_save_err_hint = ""
	on_save = Callable()
	_active_tab = TAB_TEXT
	_bound_cid = ""
	_bound_kernel = null
	_bound_state = null
	_tab_text_rect = Rect2()
	_tab_traits_rect = Rect2()
	_traits_editor.clear_layout()
	_kstate.reset(self)
	editor.visible = true
	if editor.has_focus():
		editor.release_focus()
	IsleMotionScript.cancel_motion(self, true, false)
	hide()


func _request_close() -> void:
	if not is_open or _closing:
		return
	if (editor.text != _initial_text or _has_traits_dirty()) and not _discard_armed:
		_discard_armed = true
		ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	is_open = false
	_closing = true
	_discard_armed = false
	_save_err_hint = ""
	on_save = Callable()
	_active_tab = TAB_TEXT
	_bound_cid = ""
	_bound_kernel = null
	_bound_state = null
	_tab_text_rect = Rect2()
	_tab_traits_rect = Rect2()
	_traits_editor.clear_layout()
	_kstate.reset(self)
	editor.visible = true
	if editor.has_focus():
		editor.release_focus()
	ValleyPocketUiTheme.play_sfx("close", self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		_closing = false
	)


func _layout() -> void:
	if size.x < 10.0 or size.y < 10.0:
		return
	_ui_tier = M.ui_tier(size)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var target_w := 564.0 if not is_tiny else 516.0
	var target_h := 378.0 if is_desk else 336.0
	var sz := Vector2(minf(size.x - 16.0, target_w), minf(size.y - 16.0, target_h))
	card = Rect2(((size - sz) * 0.5).round(), sz)

	var pad := 14.0 if is_desk else 10.0
	_header_h = 40.0 if is_desk else 36.0
	var footer_h := 28.0 if is_desk else 26.0
	var close_sz := Vector2(28.0, 26.0) if is_desk else Vector2(26.0, 24.0)
	close_btn.set_key_size(close_sz)
	close_btn.position = Vector2(roundf(card.end.x - pad - close_sz.x), roundf(card.position.y + (_header_h - close_sz.y) * 0.5))

	var body_y := roundf(card.position.y + _header_h + 8.0)
	var footer_y := roundf(card.end.y - pad - footer_h)
	var body_h := maxf(80.0, footer_y - body_y - 8.0)
	_editor_bezel = Rect2(roundf(card.position.x + pad), body_y, roundf(card.size.x - pad * 2.0), body_h)
	editor.position = _editor_bezel.position + Vector2(3.0, 3.0)
	editor.size = _editor_bezel.size - Vector2(6.0, 6.0)

	var btn_w := 86.0 if is_desk else 78.0
	apply.set_key_size(Vector2(btn_w + 8.0, footer_h))
	apply.position = Vector2(roundf(card.end.x - pad - apply.size.x), footer_y)
	if _bound_state != null:
		var tab_w := 48.0 if is_desk else 44.0
		_tab_text_rect = Rect2(roundf(card.position.x + pad), footer_y, tab_w, footer_h)
		_tab_traits_rect = Rect2(roundf(_tab_text_rect.end.x + 4.0), footer_y, tab_w, footer_h)
	else:
		_tab_text_rect = Rect2()
		_tab_traits_rect = Rect2()
	queue_redraw()


func open(name_text: String, markdown: String, save: Callable, p_cid: String = "", p_kernel: Variant = null) -> void:
	title = name_text + "的档案"
	on_save = save
	is_open = true
	_closing = false
	_discard_armed = false
	_save_err_hint = ""
	_initial_text = markdown
	_bound_kernel = p_kernel
	_bound_cid = p_cid.strip_edges().to_lower()
	_bound_state = p_kernel.get_resident_state(_bound_cid) if is_instance_valid(p_kernel) and not _bound_cid.is_empty() else null
	_active_tab = TAB_TEXT
	if _bound_state != null:
		_traits_editor.load_from_state(_bound_state)
	else:
		_traits_editor.clear_layout()
		_traits_editor.load_values([], [], IsleResidentTraitsScript.DEFAULT_CHRONOTYPE)
	_kstate.reset(self)
	editor.visible = true
	editor.text = markdown
	editor.clear_undo_history()
	apply.disabled = markdown.length() > DOCUMENT_LIMIT
	show()
	_layout()
	IsleMotionScript.animate_modal_open(self, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	ValleyPocketUiTheme.play_sfx("open", self)
	editor.grab_focus()


func _gui_input(event: InputEvent) -> void:
	if not is_open or _closing or not visible:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or (mb.button_index == MOUSE_BUTTON_LEFT and not card.has_point(mb.position)):
			_request_close()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _tab_text_rect.has_area() and _tab_text_rect.has_point(mp):
			if _active_tab != TAB_TEXT:
				ValleyPocketUiTheme.play_sfx("tab", self)
				set_active_tab(TAB_TEXT)
			accept_event()
			return
		if _tab_traits_rect.has_area() and _tab_traits_rect.has_point(mp):
			if _active_tab != TAB_TRAITS:
				ValleyPocketUiTheme.play_sfx("tab", self)
				set_active_tab(TAB_TRAITS)
			accept_event()
			return
		if _active_tab == TAB_TRAITS and _bound_state != null:
			var hres := _traits_editor.handle_click(mp, self)
			if bool(hres.get("handled", false)):
				if bool(hres.get("changed", false)):
					_discard_armed = false
					_save_err_hint = ""
				queue_redraw()
				accept_event()
				return


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or _closing or not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var ek := event as InputEventKey
		if ek.keycode == KEY_ESCAPE:
			_request_close()
			var vp_esc := get_viewport()
			if vp_esc != null:
				vp_esc.set_input_as_handled()
			return
		if ek.keycode == KEY_S and (ek.ctrl_pressed or ek.meta_pressed):
			_try_save()
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func _draw() -> void:
	if not visible:
		return
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, card, true, M.COL_PANEL)

	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var pad := 14.0 if is_desk else 10.0

	# Header badges right of title: character counter pill (text tab) + optional modified pill
	var char_cnt := editor.text.length()
	var over_lim := char_cnt > DOCUMENT_LIMIT
	var near_lim := char_cnt >= 7600
	var pill_h := 22.0 if is_desk else 20.0
	var pill_y := roundf(card.position.y + (_header_h - pill_h) * 0.5)
	var right_lim := close_btn.position.x - 8.0
	if _active_tab == TAB_TEXT:
		var cnt_txt := "%d / %d" % [char_cnt, DOCUMENT_LIMIT]
		var cnt_w := roundf(M.measure_text_px(cnt_txt, 12) + 22.0)
		var cnt_r := Rect2(roundf(right_lim - cnt_w), pill_y, cnt_w, pill_h)
		var cnt_bg := Color("#FDEBE6") if over_lim else (Color("#FAF3DF") if near_lim else Color("#F3EFE2"))
		var cnt_bd := M.COL_DANGER if over_lim else (M.COL_GOLD if near_lim else M.COL_RULE)
		var cnt_fg := M.COL_DANGER if over_lim else (Color("#7A591E") if near_lim else M.COL_SCREEN_DIM)
		M._draw_round_box(self, cnt_r, cnt_bg, cnt_bd, 1, 9)
		M.draw_text(self, f, Vector2(cnt_r.position.x, M.text_baseline_y(cnt_r.position.y, pill_h, 12)), cnt_txt, HORIZONTAL_ALIGNMENT_CENTER, cnt_w, 12, cnt_fg)
		right_lim = cnt_r.position.x - 6.0

	var is_dirty := (editor.text != _initial_text) or _has_traits_dirty()
	if is_dirty:
		var mod_w := 56.0
		var mod_r := Rect2(roundf(right_lim - mod_w), pill_y, mod_w, pill_h)
		M._draw_round_box(self, mod_r, Color("#FAF3DF"), M.COL_GOLD, 1, 9)
		M.draw_colored_led(self, Vector2(mod_r.position.x + 6.0, roundf(mod_r.position.y + (pill_h - 6.0) * 0.5)), true, M.COL_HOT, Color("#FFE2D2"))
		M.draw_text(self, f, Vector2(mod_r.position.x + 16.0, M.text_baseline_y(mod_r.position.y, pill_h, 12)), "已改", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A591E"))
		right_lim = mod_r.position.x - 6.0

	# Header left: Rainbow emblem + passport icon + title + engraved groove
	var hx := roundf(card.position.x + pad)
	var y_mid := roundf(card.position.y + _header_h * 0.5)
	var eh := 12.0 if is_desk else 10.0
	var ew := M.draw_rainbow_emblem(self, Vector2(hx, roundf(y_mid - (eh + 2.0) * 0.5)), eh)
	hx += ew + 7.0
	var ic := M.get_duotone_icon("passport", 12, false)
	if ic != null:
		draw_texture(ic, Vector2(hx, roundf(y_mid - 6.0)))
		hx += 17.0
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(card.position.y, _header_h, 12)), M.fit_text_px(title, maxf(48.0, right_lim - hx - 4.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_engraved_groove(self, card.position.x + 10.0, roundf(card.position.y + _header_h), card.size.x - 20.0)

	# Recessed hardware LCD surround behind TextEdit or Traits Editor
	M.draw_lcd_screen(self, _editor_bezel, false, false)
	if _active_tab == TAB_TRAITS and _bound_state != null:
		var inset := 8.0 if is_desk else 6.0
		var tr_bounds := Rect2(_editor_bezel.position + Vector2(inset, inset), _editor_bezel.size - Vector2(inset * 2.0, inset * 2.0))
		_traits_editor.draw_into(self, f, tr_bounds, is_desk, _kstate)

	# Footer left tabs (文本 | 特质) when bound to a resident state
	if _tab_text_rect.has_area():
		var is_t := (_active_tab == TAB_TEXT)
		var f_t := M.draw_keycap(self, _tab_text_rect, "mint" if is_t else "normal", _kstate.is_pressed("tab_text"), _kstate.is_hovered("tab_text") or is_t)
		M.draw_text(self, f, Vector2(f_t.position.x, M.text_baseline_y(f_t.position.y, f_t.size.y, 12)), "文本", HORIZONTAL_ALIGNMENT_CENTER, f_t.size.x, 12, M.COL_ON_INK if is_t else M.COL_INK_DEEP)
	if _tab_traits_rect.has_area():
		var is_tr := (_active_tab == TAB_TRAITS)
		var f_tr := M.draw_keycap(self, _tab_traits_rect, "mint" if is_tr else "normal", _kstate.is_pressed("tab_traits"), _kstate.is_hovered("tab_traits") or is_tr)
		M.draw_text(self, f, Vector2(f_tr.position.x, M.text_baseline_y(f_tr.position.y, f_tr.size.y, 12)), "特质", HORIZONTAL_ALIGNMENT_CENTER, f_tr.size.x, 12, M.COL_ON_INK if is_tr else M.COL_INK_DEEP)

	# Center footer state warning (only drawn when actionable warning/error exists)
	var mid_x0 := (_tab_traits_rect.end.x + 8.0) if _tab_traits_rect.has_area() else (card.position.x + pad)
	var mid_w := apply.position.x - 8.0 - mid_x0
	if mid_w >= 88.0:
		var hint := "字数已超出上限，请精简后再保存" if over_lim else (_save_err_hint if not _save_err_hint.is_empty() else ("有未保存修改 · 再点一次放弃" if _discard_armed else ""))
		if not hint.is_empty():
			M.draw_text(self, f, Vector2(mid_x0, M.text_baseline_y(apply.position.y, apply.size.y, 12)), M.fit_text_px(hint, mid_w, 12), HORIZONTAL_ALIGNMENT_LEFT, mid_w, 12, M.COL_DANGER)
