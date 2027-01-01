extends Button
class_name IsleMillenniumButton
## Authentic MaiBot Millennium (千禧) 3D Mechanical Keycap Button.
## Sharp 0px hardware silhouette, 5px extruded keycap skirt, 2px glossy top-left bevel,
## physical 2px press sink, optional green status LED, and crisp 12px integer pixel text.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

var icon_name: String = ""
var display_label: String = ""
var hover_label: String = "":
	set(value):
		hover_label = value
		accessibility_description = value
		if _hint_layer != null:
			_hint_layer.queue_redraw()
var external_hint := false
var _hint_layer: Control
var tone: String = "normal" # "normal" | "mint" | "coral" | "danger" | "gold" | "locked"
var icon_only: bool = false
var is_active_pressed: bool = false
var show_led: bool = false
var led_active: bool = false
var show_more_dots: bool = false
var show_toggle_switch: bool = false
var toggle_on: bool = false

const HINT_COLD_DELAY_S: float = 0.200
const HINT_WARM_WINDOW_MS: int = 150

static var _hint_warm_active: bool = false
static var _hint_last_hide_ms: int = -10000

var _anim_tw: Tween = null
var _hint_delay_tw: Tween = null
var _hint_visible_for_self: bool = false
var _is_hovered_ptr: bool = false
var _press_t: float = 0.0
var _press_px_cached: int = 0


func _init(p_icon: String = "", p_tip: String = "", p_tone: String = "normal", p_size: Vector2 = Vector2(72, 32), p_icon_only: bool = false, p_label: String = "") -> void:
	icon_name = p_icon
	hover_label = p_tip
	tone = p_tone
	icon_only = p_icon_only
	display_label = p_label
	custom_minimum_size = p_size
	size = p_size
	pivot_offset = (p_size * 0.5).round()
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	flat = true
	clip_text = true
	var empty_sb := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(st, empty_sb)
	var trans := Color(0.2, 0.2, 0.2, 0.0)
	for ck in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		add_theme_color_override(ck, trans)
	resized.connect(_sync_pivot)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	button_down.connect(_on_button_down)
	button_up.connect(_on_button_up)
	visibility_changed.connect(_on_visibility_changed)


func _ready() -> void:
	_sync_pivot()


func _sync_pivot() -> void:
	pivot_offset = (size * 0.5).round()


func _is_touch_emulated() -> bool:
	return Input.is_emulating_touch_from_mouse() or OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")


func _kill_anim_tw() -> void:
	if _anim_tw != null and _anim_tw.is_valid():
		_anim_tw.kill()
	_anim_tw = null


func _kill_hint_tw() -> void:
	if _hint_delay_tw != null and _hint_delay_tw.is_valid():
		_hint_delay_tw.kill()
	_hint_delay_tw = null


func _quantize_press_px(v: float) -> int:
	if v >= 0.75:
		return 2
	if v >= 0.25:
		return 1
	return 0


func _set_press_t(v: float) -> void:
	_press_t = clampf(v, 0.0, 1.0)
	var next_px := _quantize_press_px(_press_t)
	if next_px != _press_px_cached:
		_press_px_cached = next_px
		queue_redraw()


func _draw_hover_hint() -> void:
	if hover_label.is_empty() or (not icon_only and hover_label == get_fitted_label()):
		return
	var bounds := get_viewport_rect().size
	var label := M.fit_text_px(hover_label, bounds.x - 26.0, 12)
	var anchor := Rect2(get_global_rect().get_center() - size * 0.5, size)
	M.draw_key_hint_box(_hint_layer, M.key_hint_rect(bounds, anchor, label), label)


func _present_hover_hint_now() -> void:
	if external_hint or hover_label.is_empty() or _is_touch_emulated() or disabled or not _is_hovered_ptr or not is_visible_in_tree():
		return
	if _hint_layer == null:
		# Keep pixel text independent of parent clipping.
		_hint_layer = Control.new()
		_hint_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hint_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_hint_layer.top_level = true
		_hint_layer.z_index = 1
		add_child(_hint_layer)
		_hint_layer.draw.connect(_draw_hover_hint)
		item_rect_changed.connect(_hint_layer.queue_redraw)
	_hint_visible_for_self = true
	_hint_warm_active = true
	_hint_layer.show()
	_hint_layer.queue_redraw()


func _show_hover_hint() -> void:
	_kill_hint_tw()
	if external_hint or hover_label.is_empty() or _is_touch_emulated() or disabled:
		return
	var now_ms := Time.get_ticks_msec()
	var is_warm := _hint_warm_active or (now_ms - _hint_last_hide_ms <= HINT_WARM_WINDOW_MS)
	if DisplayServer.get_name() == "headless" or not is_inside_tree() or is_warm:
		_present_hover_hint_now()
		return
	_hint_delay_tw = create_tween()
	_hint_delay_tw.tween_interval(HINT_COLD_DELAY_S)
	_hint_delay_tw.tween_callback(_present_hover_hint_now)


func _hide_hover_hint() -> void:
	_kill_hint_tw()
	if _hint_visible_for_self:
		_hint_visible_for_self = false
		_hint_warm_active = false
		_hint_last_hide_ms = Time.get_ticks_msec()
	if _hint_layer != null:
		_hint_layer.hide()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		_hide_hover_hint()
		_is_hovered_ptr = false
		_kill_anim_tw()
		_set_press_t(0.0)
		scale = Vector2.ONE


func _on_mouse_entered() -> void:
	scale = Vector2.ONE
	if disabled or _is_touch_emulated():
		_is_hovered_ptr = false
		return
	_is_hovered_ptr = true
	_show_hover_hint()
	queue_redraw()


func _on_mouse_exited() -> void:
	_hide_hover_hint()
	_is_hovered_ptr = false
	scale = Vector2.ONE
	queue_redraw()


func _on_button_down() -> void:
	_hide_hover_hint()
	scale = Vector2.ONE
	if disabled:
		return
	ValleyPocketUiTheme.play_sfx("press", self)
	if DisplayServer.get_name() == "headless" or not is_inside_tree() or IsleMotionScript.is_reduced_motion():
		_kill_anim_tw()
		_set_press_t(0.0)
		queue_redraw()
		return
	_kill_anim_tw()
	_anim_tw = create_tween()
	_anim_tw.tween_method(_set_press_t, _press_t, 1.0, 0.045).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)


func _on_button_up() -> void:
	scale = Vector2.ONE
	if DisplayServer.get_name() == "headless" or disabled or not is_inside_tree() or IsleMotionScript.is_reduced_motion():
		_kill_anim_tw()
		_set_press_t(0.0)
		queue_redraw()
		return
	_kill_anim_tw()
	var hold_tap := _press_t < 0.75
	if hold_tap:
		_set_press_t(1.0)
	_anim_tw = create_tween()
	if hold_tap:
		_anim_tw.tween_interval(0.040)
	_anim_tw.tween_method(_set_press_t, _press_t, 0.0, 0.095).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)


func set_key_size(sz: Vector2) -> void:
	if custom_minimum_size == sz and size == sz:
		_sync_pivot()
		return
	custom_minimum_size = sz
	size = sz
	_sync_pivot()
	queue_redraw()


func get_fitted_label() -> String:
	if icon_only or display_label.is_empty():
		return ""
	var face_w := maxf(6.0, roundf(size.x) - 2.0)
	if show_toggle_switch:
		var sw_space := 32.0
		var gap_sw := 16.0 if not icon_name.is_empty() else 0.0
		var max_sw_w := maxf(8.0, face_w - gap_sw - sw_space - 10.0)
		return M.fit_text_px(display_label, max_sw_w, 12)
	var led_space := 9.0 if show_led else 0.0
	var dots_space := 11.0 if show_more_dots else 0.0
	var gap := 16.0 if not icon_name.is_empty() else 0.0
	var max_lbl_w := maxf(8.0, face_w - gap - led_space - dots_space - 8.0)
	return M.fit_text_px(display_label, max_lbl_w, 12)


func _draw() -> void:
	if scale != Vector2.ONE:
		scale = Vector2.ONE
	if disabled and (_press_px_cached != 0 or _press_t > 0.0):
		_is_hovered_ptr = false
		_kill_anim_tw()
		_press_t = 0.0
		_press_px_cached = 0
	var want_cursor := Control.CURSOR_ARROW if disabled else Control.CURSOR_POINTING_HAND
	if mouse_default_cursor_shape != want_cursor:
		mouse_default_cursor_shape = want_cursor
	var dm := get_draw_mode()
	var is_down := (not disabled) and (dm == BaseButton.DRAW_PRESSED or dm == BaseButton.DRAW_HOVER_PRESSED)
	var is_hov := (not disabled) and (not _is_touch_emulated()) and (dm == BaseButton.DRAW_HOVER or dm == BaseButton.DRAW_HOVER_PRESSED)
	var eff_tone := "mint" if is_active_pressed else tone
	if disabled:
		eff_tone = "locked"
	var press_px := 0
	if not disabled:
		if IsleMotionScript.is_reduced_motion() or DisplayServer.get_name() == "headless":
			press_px = 1 if is_down else 0
		else:
			press_px = 2 if is_down else _press_px_cached
	var key_rect := Rect2(Vector2.ZERO, size)
	if press_px >= 2 and size.y >= 12.0:
		key_rect = Rect2(0.0, 1.0, size.x, size.y - 1.0)
	var face_r: Rect2 = M.draw_keycap(self, key_rect, eff_tone, press_px >= 1, is_hov)
	var ink: Color = M.COL_INK_DEEP
	if eff_tone == "mint" or eff_tone == "on":
		ink = M.COL_ON_INK
	elif eff_tone == "coral" or eff_tone == "hot":
		ink = M.COL_HOT_INK
	elif eff_tone == "danger":
		ink = Color("#FFF9F2")
	elif eff_tone == "locked":
		ink = M.COL_SCREEN_DIM

	var f := ValleyPocketUiTheme.get_pixel_font()
	var show_txt := (not icon_only) and (not display_label.is_empty())
	var led_space := 9.0 if show_led else 0.0
	var dots_space := 11.0 if (show_more_dots and show_txt) else 0.0
	var use_custom_ink := (eff_tone == "coral" or eff_tone == "hot" or eff_tone == "danger")
	if show_txt and f != null and show_toggle_switch:
		var sw_w := 24.0
		var sw_h := 12.0
		var track := Rect2(roundf(face_r.end.x - sw_w - 6.0), roundf(face_r.position.y + (face_r.size.y - sw_h) * 0.5), sw_w, sw_h)
		var sx_sw := roundf(face_r.position.x + 6.0)
		if not icon_name.is_empty():
			var ic_sw := M.get_duotone_icon(icon_name, 12, disabled)
			if ic_sw != null:
				draw_texture(ic_sw, Vector2(sx_sw, roundf(face_r.position.y + (face_r.size.y - 12.0) * 0.5)))
				sx_sw += 16.0
		var avail_sw := maxf(8.0, track.position.x - sx_sw - 4.0)
		var fit_sw := M.fit_text_px(display_label, avail_sw, 12)
		var ty_sw := M.text_baseline_y(face_r.position.y, face_r.size.y, 12)
		M.draw_text(self, f, Vector2(sx_sw, ty_sw), fit_sw, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
		M.draw_toggle_switch(self, track, 1.0 if toggle_on else 0.0)
	elif show_txt and f != null:
		var ic_px := 12
		var ic_tex: Texture2D = null
		if not icon_name.is_empty():
			if use_custom_ink:
				ic_tex = M.get_duotone_icon(icon_name, ic_px, disabled, ink, Color("#FFF3DC"))
			else:
				ic_tex = M.get_duotone_icon(icon_name, ic_px, disabled)
		var gap := float(ic_px + 4) if ic_tex != null else 0.0
		var max_lbl_w := maxf(8.0, face_r.size.x - gap - led_space - dots_space - 8.0)
		var fit_lbl := M.fit_text_px(display_label, max_lbl_w, 12)
		var tw := M.measure_text_px(fit_lbl, 12)
		var content_w := tw + gap + led_space + dots_space
		var sx := roundf(face_r.position.x + maxf(4.0, (face_r.size.x - content_w) * 0.5))
		if show_led:
			M.draw_led(self, Vector2(sx, roundf(face_r.position.y + (face_r.size.y - 6.0) * 0.5)), led_active)
			sx += 9.0
		if ic_tex != null:
			draw_texture(ic_tex, Vector2(sx, roundf(face_r.position.y + (face_r.size.y - float(ic_px)) * 0.5)))
			sx += gap
		var ty := M.text_baseline_y(face_r.position.y, face_r.size.y, 12)
		M.draw_text(self, f, Vector2(sx, ty), fit_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
		if show_more_dots:
			var dx0 := roundf(sx + tw + 4.0)
			var dy0 := roundf(face_r.position.y + (face_r.size.y - 2.0) * 0.5)
			var dcol := Color(ink.r, ink.g, ink.b, 0.72)
			for di in range(3):
				draw_rect(Rect2(dx0 + float(di) * 3.0, dy0, 2.0, 2.0), dcol, true)
	elif not icon_name.is_empty():
		var ic_sz := 12 if minf(face_r.size.x, face_r.size.y) <= 32.0 else 24
		if OS.has_feature("android") and minf(face_r.size.x, face_r.size.y) >= 28.0:
			ic_sz = 24
		var ic_tex: Texture2D = M.get_duotone_icon(icon_name, ic_sz, disabled, ink if use_custom_ink else Color(0, 0, 0, 0), Color("#FFF3DC") if use_custom_ink else Color(0, 0, 0, 0))
		if ic_tex != null:
			draw_texture(ic_tex, Vector2(roundf(face_r.position.x + (face_r.size.x - float(ic_sz)) * 0.5), roundf(face_r.position.y + (face_r.size.y - float(ic_sz)) * 0.5)))
	if show_led and icon_only and led_active:
		M.draw_led(self, Vector2(roundf(size.x - 7.0), 1.0 + float(press_px)), true)
