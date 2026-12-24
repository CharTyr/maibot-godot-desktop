extends Control
## Player and bound agent edit the same versioned Markdown profile, separately for each resident.
## Upgraded to Rounded Millennium Pixel Hardware chassis w/ live character limit badge & recessed LCD bezel.
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Key = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

const DOCUMENT_LIMIT: int = 8192

var editor := TextEdit.new()
var close_btn := Key.new("close", "关闭", "normal", Vector2(28, 26), true)
var cancel := Key.new("chevron_left", "返回", "normal", Vector2(86, 28), false, "返回")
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


func _init() -> void:
	add_child(editor)
	add_child(close_btn)
	add_child(cancel)
	add_child(apply)


func _ready() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	close_btn.pressed.connect(_request_close)
	cancel.pressed.connect(_request_close)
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
	editor.text_changed.connect(_on_text_changed)
	resized.connect(_layout)
	_layout()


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


func close_immediate() -> void:
	is_open = false
	_closing = false
	_discard_armed = false
	_save_err_hint = ""
	on_save = Callable()
	if editor.has_focus():
		editor.release_focus()
	if has_meta("_isle_motion_tw"):
		var tw: Variant = get_meta("_isle_motion_tw")
		if tw is Tween and (tw as Tween).is_valid():
			(tw as Tween).kill()
	if has_meta("_isle_motion_prev_mf"):
		mouse_filter = int(get_meta("_isle_motion_prev_mf")) as Control.MouseFilter
		remove_meta("_isle_motion_prev_mf")
	scale = Vector2.ONE
	modulate.a = 1.0
	hide()


func _request_close() -> void:
	if not is_open or _closing:
		return
	if editor.text != _initial_text and not _discard_armed:
		_discard_armed = true
		ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	is_open = false
	_closing = true
	_discard_armed = false
	_save_err_hint = ""
	on_save = Callable()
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
	cancel.set_key_size(Vector2(btn_w, footer_h))
	apply.set_key_size(Vector2(btn_w + 8.0, footer_h))
	cancel.position = Vector2(roundf(card.position.x + pad), footer_y)
	apply.position = Vector2(roundf(card.end.x - pad - apply.size.x), footer_y)
	queue_redraw()


func open(name_text: String, markdown: String, save: Callable) -> void:
	title = name_text + "的档案"
	on_save = save
	is_open = true
	_closing = false
	_discard_armed = false
	_save_err_hint = ""
	_initial_text = markdown
	editor.text = markdown
	editor.clear_undo_history()
	apply.disabled = markdown.length() > DOCUMENT_LIMIT
	show()
	_layout()
	IsleMotionScript.animate_modal_open(self, 0.165)
	ValleyPocketUiTheme.play_sfx("open", self)
	editor.grab_focus()


func _gui_input(event: InputEvent) -> void:
	if not is_open or _closing or not visible:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or (mb.button_index == MOUSE_BUTTON_LEFT and not card.has_point(mb.position)):
			_request_close()
			accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or _closing or not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var ek := event as InputEventKey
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

	# Header badges right of title: character counter pill + optional modified pill
	var char_cnt := editor.text.length()
	var over_lim := char_cnt > DOCUMENT_LIMIT
	var near_lim := char_cnt >= 7600
	var cnt_txt := "%d / %d" % [char_cnt, DOCUMENT_LIMIT]
	var cnt_w := roundf(M.measure_text_px(cnt_txt, 12) + 22.0)
	var pill_h := 22.0 if is_desk else 20.0
	var pill_y := roundf(card.position.y + (_header_h - pill_h) * 0.5)
	var cnt_r := Rect2(roundf(close_btn.position.x - 8.0 - cnt_w), pill_y, cnt_w, pill_h)
	var cnt_bg := Color("#FDEBE6") if over_lim else (Color("#FAF3DF") if near_lim else Color("#F3EFE2"))
	var cnt_bd := M.COL_DANGER if over_lim else (M.COL_GOLD if near_lim else M.COL_RULE)
	var cnt_fg := M.COL_DANGER if over_lim else (Color("#7A591E") if near_lim else M.COL_SCREEN_DIM)
	M._draw_round_box(self, cnt_r, cnt_bg, cnt_bd, 1, 9)
	M.draw_text(self, f, Vector2(cnt_r.position.x, M.text_baseline_y(cnt_r.position.y, pill_h, 12)), cnt_txt, HORIZONTAL_ALIGNMENT_CENTER, cnt_w, 12, cnt_fg)

	var right_lim := cnt_r.position.x - 6.0
	var is_dirty := editor.text != _initial_text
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

	# Recessed hardware LCD surround behind TextEdit
	M.draw_lcd_screen(self, _editor_bezel, false, false)

	# Center footer helper text (biome-neutral, concise)
	var mid_x0 := cancel.position.x + cancel.size.x + 10.0
	var mid_w := apply.position.x - 10.0 - mid_x0
	if mid_w >= 88.0:
		var hint := "字数已超出上限，请精简后再保存" if over_lim else (_save_err_hint if not _save_err_hint.is_empty() else ("有未保存修改 · 再点一次放弃" if _discard_armed else "支持 Markdown 分段，与伙伴同步查阅"))
		var h_col := M.COL_DANGER if (over_lim or _discard_armed or not _save_err_hint.is_empty()) else M.COL_SCREEN_DIM
		M.draw_text(self, f, Vector2(mid_x0, M.text_baseline_y(cancel.position.y, cancel.size.y, 12)), M.fit_text_px(hint, mid_w, 12), HORIZONTAL_ALIGNMENT_CENTER, mid_w, 12, h_col)
