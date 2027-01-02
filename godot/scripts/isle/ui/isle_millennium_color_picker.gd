extends Control
class_name IsleMillenniumColorPicker
## Bespoke Rounded Millennium Pixel Hardware Color Picker Popover for MaiValley.
## Replaces Godot's default ColorPickerButton completely with a crisp pixel-stepped HSV square,
## rainbow hue slider, old/new comparison chip, curated contextual swatches, live #HEX input,
## and live 3D preview callbacks — strictly zero #000000 and strict 12px integer pixel typography.

signal live_color_changed(color: Color)
signal color_confirmed(color: Color)
signal color_canceled(initial_color: Color)

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")

const SV_RES := 28
const HUE_RES := 36

# Contextual mini-palettes (8 curated shades per color category)
const QUICK_PRESETS: Dictionary = {
	"skin": ["fff0e4", "ffdbc0", "f4c39e", "e6a77e", "cf8d65", "b4704f", "8d533c", "6c4234"],
	"hair": ["46374b", "7d4c3b", "d68b52", "f2cb6e", "f09ab2", "9f82d8", "6ea8e2", "68ba99"],
	"eye": ["3568cc", "c97a32", "3c9c64", "e05c88", "7c5ce0", "d95b4e", "58b4cc", "788ea6"],
	"blush": ["f9b5a0", "f28d9b", "f8b884", "e39bc5", "f07a72", "e89f71", "d97aa0", "f5c9b8"],
	"brush": ["422932", "724336", "f99852", "fffdf4", "e77a7a", "754da2", "447ab7", "579d79"],
}

var is_open: bool = false
var title_text: String = "自定义颜色"
var slot_kind: String = "brush"
var initial_color: Color = Color("422932")
var current_color: Color = Color("422932")
var _h: float = 0.0
var _s: float = 0.5
var _v: float = 0.8

var _card_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _sv_rect: Rect2 = Rect2()
var _hue_rect: Rect2 = Rect2()
var _old_chip_rect: Rect2 = Rect2()
var _new_chip_rect: Rect2 = Rect2()
var _hex_box_rect: Rect2 = Rect2()
var _btn_close_rect: Rect2 = Rect2()
var _btn_cancel_rect: Rect2 = Rect2()
var _btn_ok_rect: Rect2 = Rect2()
var _quick_rects: Array[Dictionary] = []
var _hit_map: Dictionary = {}
var _kstate: M.KeycapState = M.KeycapState.new()

var _dragging: String = "" # "" | "sv" | "hue"
var _last_hue_detent: int = -1
var _anchor_node: Control = null
var _sv_img: Image = null
var _sv_tex: ImageTexture = null
var _sv_cached_hue: float = -1.0
var _hue_tex: ImageTexture = null
var _hex_input: LineEdit = null
var _hex_syncing: bool = false
var _layout_dirty: bool = true
var _last_layout_key: String = ""
var _pop_elapsed: float = 1.0
var _pop_origin_off: Vector2 = Vector2.ZERO


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(false)
	_build_textures()
	_build_hex_input()
	resized.connect(func() -> void:
		_layout_dirty = true
		if is_open:
			_recompute_layout()
			queue_redraw()
	)


func _build_textures() -> void:
	_sv_img = Image.create_empty(SV_RES, SV_RES, false, Image.FORMAT_RGBA8)
	_sv_tex = ImageTexture.create_from_image(_sv_img)
	var him := Image.create_empty(4, HUE_RES, false, Image.FORMAT_RGBA8)
	for y in range(HUE_RES):
		var hv := float(y) / float(maxi(1, HUE_RES - 1))
		var col := Atlas.sanitize_non_black(Color.from_hsv(hv, 0.90, 0.96))
		for x in range(4):
			him.set_pixel(x, y, col)
	_hue_tex = ImageTexture.create_from_image(him)


func _rebuild_sv_texture() -> void:
	if _sv_img == null or _sv_tex == null:
		return
	if absf(_sv_cached_hue - _h) < 0.002:
		return
	_sv_cached_hue = _h
	for y in range(SV_RES):
		var vv := 1.0 - float(y) / float(maxi(1, SV_RES - 1))
		for x in range(SV_RES):
			var ss := float(x) / float(maxi(1, SV_RES - 1))
			var col := Atlas.sanitize_non_black(Color.from_hsv(_h, ss, vv))
			_sv_img.set_pixel(x, y, col)
	_sv_tex.update(_sv_img)


func _build_hex_input() -> void:
	_hex_input = LineEdit.new()
	_hex_input.max_length = 7
	_hex_input.placeholder_text = "RRGGBB"
	_hex_input.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hex_input.caret_blink = true
	_hex_input.add_theme_font_override("font", M.get_body_font())
	_hex_input.add_theme_font_size_override("font_size", 12)
	_hex_input.add_theme_color_override("font_color", M.COL_INK_DEEP)
	_hex_input.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_hex_input.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	_hex_input.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#F6F1E4"), 4, 2))
	_hex_input.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FFFDF7"), 4, 2))
	M.apply_read_only_input_style(_hex_input, 4, 2)
	_hex_input.text_changed.connect(_on_hex_text_changed)
	_hex_input.text_submitted.connect(_on_hex_submitted)
	add_child(_hex_input)


func open_picker(p_slot_kind: String, p_title: String, p_color: Color, p_anchor_node: Control = null) -> void:
	slot_kind = p_slot_kind
	title_text = p_title
	initial_color = Atlas.sanitize_non_black(Color.from_rgba8(p_color.r8, p_color.g8, p_color.b8))
	current_color = initial_color
	_anchor_node = p_anchor_node
	_h = initial_color.h
	_s = initial_color.s
	_v = initial_color.v
	_sv_cached_hue = -1.0
	_rebuild_sv_texture()
	_sync_hex_input()
	_dragging = ""
	_kstate.reset(self)
	_layout_dirty = true
	is_open = true
	visible = true
	_recompute_layout()
	_pop_origin_off = Vector2(0.0, 4.0)
	if _anchor_node != null and is_instance_valid(_anchor_node) and _anchor_node.size.x <= 80.0:
		var anc_c := (_anchor_node.global_position - global_position) + _anchor_node.size * 0.5
		var dv := anc_c - _card_rect.get_center()
		if dv.length_squared() > 1.0:
			_pop_origin_off = (dv.normalized() * 4.0).round()
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		_pop_elapsed = IsleMotionScript.POPOVER_DUR_S
		modulate.a = 1.0
		set_process(false)
	else:
		_pop_elapsed = 0.0
		modulate.a = 0.0
		set_process(true)
	if _hex_input != null:
		_hex_input.position = _hex_box_rect.position + _current_pop_offset()
	queue_redraw()


func _current_pop_offset() -> Vector2:
	if IsleMotionScript.is_reduced_motion() or DisplayServer.get_name() == "headless" or _pop_elapsed >= IsleMotionScript.POPOVER_DUR_S:
		return Vector2.ZERO
	var k := IsleMotionScript.ease_out_ui(clampf(_pop_elapsed / IsleMotionScript.POPOVER_DUR_S, 0.0, 1.0))
	return (_pop_origin_off * (1.0 - k)).round()


func _process(delta: float) -> void:
	if not is_open or not visible:
		modulate.a = 1.0
		set_process(false)
		return
	_pop_elapsed = minf(IsleMotionScript.POPOVER_DUR_S, _pop_elapsed + delta)
	var u := clampf(_pop_elapsed / IsleMotionScript.POPOVER_DUR_S, 0.0, 1.0)
	modulate.a = IsleMotionScript.ease_out_ui(u)
	if _hex_input != null:
		_hex_input.position = _hex_box_rect.position + _current_pop_offset()
	queue_redraw()
	if _pop_elapsed >= IsleMotionScript.POPOVER_DUR_S:
		modulate.a = 1.0
		if _hex_input != null:
			_hex_input.position = _hex_box_rect.position
		set_process(false)


func _resolved_anchor_rect() -> Rect2:
	if _anchor_node != null and is_instance_valid(_anchor_node) and _anchor_node.size.x > 60.0 and _anchor_node.size.y > 60.0:
		return Rect2(_anchor_node.global_position - global_position, _anchor_node.size)
	return Rect2()


func close_confirm() -> void:
	if not is_open:
		return
	var chosen := current_color
	is_open = false
	visible = false
	modulate.a = 1.0
	set_process(false)
	_dragging = ""
	_kstate.reset(self)
	if _hex_input != null and _hex_input.has_focus():
		_hex_input.release_focus()
	color_confirmed.emit(chosen)


func close_cancel() -> void:
	if not is_open:
		return
	var orig := initial_color
	is_open = false
	visible = false
	modulate.a = 1.0
	set_process(false)
	_dragging = ""
	_kstate.reset(self)
	if _hex_input != null and _hex_input.has_focus():
		_hex_input.release_focus()
	color_canceled.emit(orig)


func _apply_hsv(h: float, s: float, v: float) -> void:
	_h = clampf(h, 0.0, 0.9999)
	_s = clampf(s, 0.0, 1.0)
	_v = clampf(v, 0.0, 1.0)
	_rebuild_sv_texture()
	var col := Atlas.sanitize_non_black(Color.from_hsv(_h, _s, _v))
	col = Color.from_rgba8(col.r8, col.g8, col.b8)
	if col.to_rgba32() != current_color.to_rgba32():
		current_color = col
		_sync_hex_input()
		live_color_changed.emit(current_color)
	queue_redraw()


func _apply_direct_color(col: Color) -> void:
	var safe := Atlas.sanitize_non_black(Color.from_rgba8(col.r8, col.g8, col.b8))
	current_color = safe
	if safe.s > 0.01:
		_h = safe.h
	_s = safe.s
	_v = safe.v
	_rebuild_sv_texture()
	_sync_hex_input()
	live_color_changed.emit(current_color)
	queue_redraw()


func _sync_hex_input() -> void:
	if _hex_input == null or _hex_input.has_focus():
		return
	_hex_syncing = true
	_hex_input.text = "#" + current_color.to_html(false).to_upper()
	_hex_syncing = false


func _on_hex_text_changed(new_text: String) -> void:
	if _hex_syncing or not is_open:
		return
	var clean := new_text.strip_edges().trim_prefix("#")
	if clean.length() == 6 and clean.is_valid_hex_number(false):
		var c := Atlas.sanitize_non_black(Color(clean))
		current_color = Color.from_rgba8(c.r8, c.g8, c.b8)
		if current_color.s > 0.01:
			_h = current_color.h
		_s = current_color.s
		_v = current_color.v
		_rebuild_sv_texture()
		live_color_changed.emit(current_color)
		queue_redraw()


func _on_hex_submitted(_txt: String) -> void:
	if _hex_input != null and _hex_input.has_focus():
		_hex_input.release_focus()
	_sync_hex_input()


func _recompute_layout() -> void:
	if size.x < 120.0 or size.y < 120.0:
		return
	var compact := size.x < 560.0 or size.y < 365.0
	var cw := 234.0 if compact else 264.0
	var ch := 204.0 if compact else 226.0
	cw = minf(cw, size.x - 16.0)
	ch = minf(ch, size.y - 16.0)

	# Keep popover cleanly positioned over the RIGHT customization half so the LEFT 3D stage stays 100% visible!
	var anchor_r := _resolved_anchor_rect()
	var cx: float
	var cy: float
	if anchor_r.has_area():
		cx = roundf(anchor_r.position.x + (anchor_r.size.x - cw) * 0.5)
		cy = roundf(anchor_r.position.y + (anchor_r.size.y - ch) * 0.5)
	else:
		cx = roundf(size.x - cw - 12.0)
		cy = roundf((size.y - ch) * 0.5)
	cx = clampf(cx, 8.0, maxf(8.0, size.x - cw - 8.0))
	cy = clampf(cy, 8.0, maxf(8.0, size.y - ch - 8.0))
	_card_rect = Rect2(cx, cy, cw, ch)

	var pad := 7.0 if compact else 9.0
	var hdr_h := 20.0 if compact else 22.0
	_btn_close_rect = Rect2(_card_rect.end.x - pad - 20.0, _card_rect.position.y + pad, 20.0, hdr_h)

	var groove_y := roundf(_card_rect.position.y + pad + hdr_h + 2.0)
	var groove_clearance := 6.0 if compact else 9.0
	var lcd_y := groove_y + 2.0 + groove_clearance
	var foot_h := 22.0 if compact else 24.0
	var foot_y := _card_rect.end.y - pad - foot_h
	var lcd_h := maxf(86.0, foot_y - lcd_y - 6.0)
	var lcd_r := Rect2(_card_rect.position.x + pad, lcd_y, cw - pad * 2.0, lcd_h)
	_lcd_rect = lcd_r

	var in_p := 6.0
	var hue_w := 16.0 if compact else 18.0
	var right_w := 74.0 if compact else 86.0
	var sv_w := maxf(76.0, lcd_r.size.x - in_p * 2.0 - hue_w - right_w - 12.0)
	var sv_h := maxf(72.0, lcd_r.size.y - in_p * 2.0)
	_sv_rect = Rect2(lcd_r.position.x + in_p, lcd_r.position.y + in_p, sv_w, sv_h)
	_hue_rect = Rect2(_sv_rect.end.x + 6.0, _sv_rect.position.y, hue_w, sv_h)

	var rx := _hue_rect.end.x + 6.0
	var ry := _sv_rect.position.y
	var chip_h := 24.0 if compact else 28.0
	var half_rw := floorf(right_w * 0.5)
	_old_chip_rect = Rect2(rx, ry, half_rw, chip_h)
	_new_chip_rect = Rect2(rx + half_rw, ry, right_w - half_rw, chip_h)

	_quick_rects.clear()
	var q_y := ry + chip_h + (15.0 if compact else 17.0)
	var q_avail_h := maxf(30.0, (_sv_rect.end.y) - q_y)
	var q_gap := 3.0
	var q_cols := 4
	var q_rows := 2
	var qw := floorf((right_w - q_gap * float(q_cols - 1)) / float(q_cols))
	var qh := clampf(floorf((q_avail_h - q_gap * float(q_rows - 1)) / float(q_rows)), 12.0, 20.0)
	var presets: Array = QUICK_PRESETS.get(slot_kind, QUICK_PRESETS["brush"]) as Array
	for qi in range(mini(8, presets.size())):
		var r_i := qi / q_cols
		var c_i := qi % q_cols
		var qr := Rect2(rx + float(c_i) * (qw + q_gap), q_y + float(r_i) * (qh + q_gap), qw, qh)
		_quick_rects.append({"id": "q_%d" % qi, "rect": qr, "color": Color(String(presets[qi]))})

	var ok_w := 48.0 if compact else 54.0
	_btn_ok_rect = Rect2(_card_rect.end.x - pad - ok_w, foot_y, ok_w, foot_h)
	_btn_cancel_rect = Rect2()
	var hex_w := maxf(68.0, _btn_ok_rect.position.x - (_card_rect.position.x + pad) - 6.0)
	_hex_box_rect = Rect2(_card_rect.position.x + pad, foot_y, hex_w, foot_h)
	if _hex_input != null:
		_hex_input.position = _hex_box_rect.position + _current_pop_offset()
		_hex_input.size = _hex_box_rect.size

	_hit_map.clear()
	_hit_map["close"] = _btn_close_rect
	_hit_map["ok"] = _btn_ok_rect
	_hit_map["old_chip"] = _old_chip_rect
	for qd in _quick_rects:
		_hit_map[String(qd["id"])] = qd["rect"]
	_layout_dirty = false
	_last_layout_key = "%d|%d|%s|%d|%d|%d|%d" % [
		int(size.x), int(size.y), slot_kind,
		int(anchor_r.position.x), int(anchor_r.position.y), int(anchor_r.size.x), int(anchor_r.size.y)
	]


func _draw() -> void:
	if not is_open:
		return
	var anchor_r := _resolved_anchor_rect()
	var lk := "%d|%d|%s|%d|%d|%d|%d" % [
		int(size.x), int(size.y), slot_kind,
		int(anchor_r.position.x), int(anchor_r.position.y), int(anchor_r.size.x), int(anchor_r.size.y)
	]
	if _layout_dirty or lk != _last_layout_key or not _card_rect.has_area():
		_recompute_layout()
	# Subtle veil aligned pixel-accurately over the right customization column only (left 3D stage stays crystal bright!)
	var veil_r := anchor_r if anchor_r.has_area() else Rect2(Vector2.ZERO, size)
	M._draw_round_box(self, veil_r, Color(0.18, 0.14, 0.12, 0.22), Color(0, 0, 0, 0), 0, 6)

	var pop_off := _current_pop_offset()
	if pop_off != Vector2.ZERO:
		draw_set_transform(pop_off, 0.0, Vector2.ONE)

	M.draw_chassis(self, _card_rect, true, M.COL_PANEL)
	var f := M.get_body_font()
	var compact := _card_rect.size.x < 248.0
	var pad := 7.0 if compact else 9.0
	var hdr_h := 20.0 if compact else 22.0
	var hy := _card_rect.position.y + pad
	var ew := M.draw_rainbow_emblem(self, Vector2(_card_rect.position.x + pad, roundf(hy + (hdr_h - 12.0) * 0.5)), 10.0)
	var tx := _card_rect.position.x + pad + ew + 5.0
	var tw := _btn_close_rect.position.x - tx - 4.0
	M.draw_text(self, f, Vector2(tx, M.text_baseline_y(hy, hdr_h, 12)), M.fit_text_px(title_text, tw, 12), HORIZONTAL_ALIGNMENT_LEFT, tw, 12, M.COL_INK_DEEP, true)
	M.draw_icon_keycap(self, _btn_close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))
	M.draw_engraved_groove(self, _card_rect.position.x + pad, roundf(hy + hdr_h + 2.0), _card_rect.size.x - pad * 2.0)

	# Recessed LCD Workspace (>= 6px compact / >= 9px desktop breathing clearance below header groove!)
	M.draw_lcd_screen(self, _lcd_rect, false, true)

	# SV Spectrum Square + Pixel Crosshair
	M._draw_round_box(self, _sv_rect.grow(1.0), Color("#E6DFD0"), M.COL_LINE, 1, 3)
	if _sv_tex != null:
		draw_texture_rect(_sv_tex, _sv_rect, false)
	var cx_sv := roundf(_sv_rect.position.x + _s * (_sv_rect.size.x - 1.0))
	var cy_sv := roundf(_sv_rect.position.y + (1.0 - _v) * (_sv_rect.size.y - 1.0))
	draw_rect(Rect2(cx_sv - 4.0, cy_sv - 4.0, 9.0, 9.0), M.COL_INK_DEEP, false, 1.0)
	draw_rect(Rect2(cx_sv - 3.0, cy_sv - 3.0, 7.0, 7.0), Color("#FFFDF8"), false, 1.0)
	draw_rect(Rect2(cx_sv - 2.0, cy_sv - 2.0, 5.0, 5.0), current_color, true)

	# Vertical Rainbow Hue Bar + Tactile Pixel Pointer
	M._draw_round_box(self, _hue_rect.grow(1.0), Color("#E6DFD0"), M.COL_LINE, 1, 3)
	if _hue_tex != null:
		draw_texture_rect(_hue_tex, _hue_rect, false)
	var hy_cur := roundf(_hue_rect.position.y + _h * (_hue_rect.size.y - 1.0))
	draw_rect(Rect2(_hue_rect.position.x - 2.0, hy_cur - 2.0, _hue_rect.size.x + 4.0, 5.0), M.COL_INK_DEEP, true)
	draw_rect(Rect2(_hue_rect.position.x - 1.0, hy_cur - 1.0, _hue_rect.size.x + 2.0, 3.0), Color("#FFFDF8"), true)
	draw_rect(Rect2(_hue_rect.position.x + 1.0, hy_cur, _hue_rect.size.x - 2.0, 1.0), Color.from_hsv(_h, 0.90, 0.96), true)

	# Before / After Split Comparison Chip
	var chip_all := _old_chip_rect.merge(_new_chip_rect)
	M._draw_round_box(self, chip_all.grow(1.0), Color("#E6DFD0"), M.COL_LINE, 1, 4)
	draw_rect(_old_chip_rect, initial_color, true)
	draw_rect(_new_chip_rect, current_color, true)
	draw_rect(Rect2(_new_chip_rect.position.x, _new_chip_rect.position.y, 1.0, _new_chip_rect.size.y), Color("#FFFDF8", 0.72), true)
	if _kstate.is_hovered("old_chip"):
		draw_rect(_old_chip_rect, M.COL_HOT, false, 1.0)
	M.draw_text(self, f, Vector2(_old_chip_rect.position.x, _old_chip_rect.end.y + 11.0), "原色", HORIZONTAL_ALIGNMENT_CENTER, _old_chip_rect.size.x, 12, M.COL_SCREEN_DIM)
	M.draw_text(self, f, Vector2(_new_chip_rect.position.x, _new_chip_rect.end.y + 11.0), "当前", HORIZONTAL_ALIGNMENT_CENTER, _new_chip_rect.size.x, 12, M.COL_INK)

	# Contextual 4x2 Quick Swatches
	for qd in _quick_rects:
		var qid := String(qd["id"])
		var qr: Rect2 = qd["rect"] as Rect2
		var qc: Color = qd["color"]
		var is_match := qc.to_rgba32() == current_color.to_rgba32()
		var rim := M.COL_HOT if is_match else (M.COL_INK_DEEP if _kstate.is_hovered(qid) else M.COL_LINE)
		M._draw_round_box(self, qr, qc, rim, 2 if is_match else 1, 3)

	# Footer Confirm Keycap (Esc / right-click / outside-click cancels cleanly)
	M.draw_icon_keycap(self, _btn_ok_rect, "", "确定", "coral", _kstate.is_pressed("ok"), _kstate.is_hovered("ok"))
	if pop_off != Vector2.ZERO:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _unhandled_input(ev: InputEvent) -> void:
	if not is_open or not visible:
		return
	if ev is InputEventKey and (ev as InputEventKey).pressed and not (ev as InputEventKey).echo:
		var kc := (ev as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			if _hex_input != null and _hex_input.has_focus():
				_hex_input.release_focus()
				_sync_hex_input()
			else:
				ValleyPocketUiTheme.play_sfx("close", self)
				close_cancel()
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func _update_sv_from_pos(pos: Vector2) -> void:
	var sx := clampf((pos.x - _sv_rect.position.x) / maxf(1.0, _sv_rect.size.x - 1.0), 0.0, 1.0)
	var sy := clampf((pos.y - _sv_rect.position.y) / maxf(1.0, _sv_rect.size.y - 1.0), 0.0, 1.0)
	_apply_hsv(_h, sx, 1.0 - sy)


func _update_hue_from_pos(pos: Vector2, force_tick: bool = false) -> void:
	var hy := clampf((pos.y - _hue_rect.position.y) / maxf(1.0, _hue_rect.size.y - 1.0), 0.0, 0.999)
	_apply_hsv(hy, _s, _v)
	var detent := int(floorf(hy * 18.0))
	if force_tick or detent != _last_hue_detent:
		_last_hue_detent = detent
		ValleyPocketUiTheme.play_slider_tick(hy, self, false, -3.5)


func _gui_input(ev: InputEvent) -> void:
	if not is_open:
		return
	if ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if not _dragging.is_empty() and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_dragging = ""
		if _dragging == "sv":
			_update_sv_from_pos(mm.position)
			accept_event()
			return
		if _dragging == "hue":
			_update_hue_from_pos(mm.position)
			accept_event()
			return
		_kstate.update(self, ev, _hit_map)
		if _sv_rect.grow(2.0).has_point(mm.position) or _hue_rect.grow(2.0).has_point(mm.position):
			mouse_default_cursor_shape = Control.CURSOR_CROSS
		elif not _kstate.hover_id.is_empty():
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		else:
			mouse_default_cursor_shape = Control.CURSOR_ARROW
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				ValleyPocketUiTheme.play_sfx("close", self)
				close_cancel()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			accept_event()
			return
		if mb.pressed:
			if not _card_rect.has_point(mb.position):
				ValleyPocketUiTheme.play_sfx("close", self)
				close_cancel()
				accept_event()
				return
			if _hex_input != null and _hex_input.has_focus() and not _hex_box_rect.has_point(mb.position):
				_hex_input.release_focus()
				_sync_hex_input()
			if _sv_rect.grow(2.0).has_point(mb.position):
				_dragging = "sv"
				_update_sv_from_pos(mb.position)
				accept_event()
				return
			if _hue_rect.grow(2.0).has_point(mb.position):
				_dragging = "hue"
				_update_hue_from_pos(mb.position, true)
				accept_event()
				return
			_kstate.update(self, ev, _hit_map)
			accept_event()
			return
		# Mouse release
		if not _dragging.is_empty():
			_dragging = ""
			accept_event()
			return
		var prev_p := _kstate.pressed_id
		_kstate.update(self, ev, _hit_map)
		if not prev_p.is_empty() and _hit_map.has(prev_p) and (_hit_map[prev_p] as Rect2).has_point(mb.position):
			if prev_p == "close":
				ValleyPocketUiTheme.play_sfx("close", self)
				close_cancel()
			elif prev_p == "ok":
				ValleyPocketUiTheme.play_sfx("confirm", self)
				close_confirm()
			elif prev_p == "old_chip":
				ValleyPocketUiTheme.play_sfx("press", self)
				_apply_direct_color(initial_color)
			elif prev_p.begins_with("q_"):
				for qd in _quick_rects:
					if String(qd["id"]) == prev_p:
						ValleyPocketUiTheme.play_sfx("press", self)
						_apply_direct_color(qd["color"])
						break
		accept_event()
