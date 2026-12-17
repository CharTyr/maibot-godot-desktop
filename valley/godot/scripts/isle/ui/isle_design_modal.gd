extends Control
class_name IsleDesignModal
## Cozy Rounded MaiBot Millennium Custom Pixel Pattern Studio (Carbon M5 §4.2).
## Dual precision 16x16 & 32x32 integer pixel canvas (320x320 desktop / 192x192 compact),
## 16-color zero-black warm palette (IsleTownHall.FLAG_PALETTE_HEX), click-drag paint + RMB eyedropper,
## flood fill, mirror symmetry, 8-slot quick deck, 3 apply keycaps (Wear / Ground / Flag) + 1 Coral Save CTA.
## Strictly zero-overflow at both 1320x828 (848x528) and 540x360 (516x342).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")

signal design_saved(design_id: String, kind: String, design_name: String, pixels: PackedInt32Array)
signal design_wear_requested(design_id: String)
signal design_ground_requested(design_id: String)
signal design_flag_requested(design_id: String)
signal closed()

var designs: IsleDesignsScript
var is_open: bool = false
var _is_compact: bool = false
var _selected_slot_idx: int = 0
var _active_kind: String = "s16"
var _active_name: String = "晴风自制图案"
var _active_pixels: PackedInt32Array = PackedInt32Array()
var _active_color_idx: int = 2
var _tool_mode: String = "brush" # "brush" | "fill"
var _mirror_x: bool = false
var _painting: bool = false
var _undo_stack: Array[Dictionary] = []
var _status_msg: String = ""

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _canvas_rect: Rect2 = Rect2()
var _pal_rects: Array[Rect2] = []
var _tool_rects: Dictionary = {}
var _slot_rects: Array[Rect2] = []
var _wear_rect: Rect2 = Rect2()
var _ground_rect: Rect2 = Rect2()
var _flag_rect: Rect2 = Rect2()
var _save_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_designs: IsleDesignsScript) -> void:
	designs = p_designs


func open_modal() -> void:
	if designs != null:
		designs.ensure_presets()
	_load_slot(0)
	_status_msg = ""
	is_open = true
	visible = true
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_painting = false
	closed.emit()


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _current_slot_id() -> String:
	if designs != null and _selected_slot_idx < designs.slots.size():
		return String(designs.slots[_selected_slot_idx].get("id", "des_slot_%d" % _selected_slot_idx))
	return "des_custom_%d" % _selected_slot_idx


func _load_slot(idx: int) -> void:
	_selected_slot_idx = clampi(idx, 0, 7)
	_undo_stack.clear()
	if designs != null and _selected_slot_idx < designs.slots.size():
		var sl := designs.slots[_selected_slot_idx]
		_active_kind = String(sl.get("kind", "s16"))
		_active_name = String(sl.get("name", "自制图案"))
		var dim := 32 if _active_kind == "p32" else 16
		_active_pixels = IsleDesignsScript.hex_to_px_arr(String(sl.get("px", "")), dim)
	else:
		_active_kind = "s16"
		_active_name = "新图案 %d" % (_selected_slot_idx + 1)
		_active_pixels = PackedInt32Array()
		_active_pixels.resize(256)
		_active_pixels.fill(0)


func _push_undo() -> void:
	_undo_stack.append({"kind": _active_kind, "pixels": _active_pixels.duplicate()})
	if _undo_stack.size() > 24:
		_undo_stack.pop_front()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := 516.0 if _is_compact else 848.0
	var ph := 342.0 if _is_compact else 528.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 24.0 if _is_compact else 30.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h)

	var foot_h := 28.0 if _is_compact else 36.0
	var body_y := py + pad + hdr_h + (6.0 if _is_compact else 10.0)
	var body_h := (py + ph - pad - foot_h - (6.0 if _is_compact else 8.0)) - body_y
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	var left_w := 212.0 if _is_compact else 352.0
	var c_sz := 192.0 if _is_compact else 320.0
	_canvas_rect = Rect2(_body_rect.position.x + floorf((left_w - c_sz) * 0.5), body_y + floorf((body_h - c_sz) * 0.5), c_sz, c_sz)

	var right_x := _body_rect.position.x + left_w + (10.0 if _is_compact else 16.0)
	var right_w := _body_rect.end.x - right_x - (8.0 if _is_compact else 12.0)

	# 8x2 Warm Zero-Black Palette
	_pal_rects.clear()
	var pal_w := 22.0 if _is_compact else 36.0
	var pal_h := 18.0 if _is_compact else 28.0
	var pal_g := 4.0 if _is_compact else 6.0
	var pal_y0 := body_y + (8.0 if _is_compact else 14.0)
	for pi in range(16):
		var col := pi % 8
		var row := pi / 8
		_pal_rects.append(Rect2(right_x + float(col) * (pal_w + pal_g), pal_y0 + float(row) * (pal_h + pal_g), pal_w, pal_h))

	# 5 Drawing Tool Keycaps
	_tool_rects.clear()
	var ty := pal_y0 + (pal_h + pal_g) * 2.0 + (8.0 if _is_compact else 14.0)
	var tw := 48.0 if _is_compact else 78.0
	var th := 22.0 if _is_compact else 30.0
	var tg := 4.0 if _is_compact else 6.0
	var tools := ["brush", "fill", "mirror", "precision", "undo"]
	for ti in range(tools.size()):
		_tool_rects[tools[ti]] = Rect2(right_x + float(ti) * (tw + tg), ty, tw, th)

	# 4x2 Pattern Slot Deck
	_slot_rects.clear()
	var sy := ty + th + (10.0 if _is_compact else 18.0)
	var sw := 54.0 if _is_compact else 86.0
	var sh := 44.0 if _is_compact else 74.0
	var sg := 6.0 if _is_compact else 8.0
	for si in range(8):
		var sc := si % 4
		var sr := si / 4
		_slot_rects.append(Rect2(right_x + float(sc) * (sw + sg), sy + float(sr) * (sh + sg), sw, sh))

	# Bottom Footer: 3 Neutral Apply Keycaps + Single Coral Save CTA
	var fy := py + ph - pad - foot_h
	var aw := 82.0 if _is_compact else 116.0
	var ag := 6.0 if _is_compact else 8.0
	_wear_rect = Rect2(px + pad, fy, aw, foot_h)
	_ground_rect = Rect2(_wear_rect.end.x + ag, fy, aw, foot_h)
	_flag_rect = Rect2(_ground_rect.end.x + ag, fy, aw, foot_h)
	var save_w := 118.0 if _is_compact else 156.0
	_save_rect = Rect2(px + pw - pad - save_w, fy, save_w, foot_h)


func _paint_at(mp: Vector2, is_eyedrop: bool = false) -> void:
	if not _canvas_rect.has_point(mp):
		return
	var dim := 32 if _active_kind == "p32" else 16
	var cell_px := _canvas_rect.size.x / float(dim)
	var cx := clampi(int((mp.x - _canvas_rect.position.x) / cell_px), 0, dim - 1)
	var cy := clampi(int((mp.y - _canvas_rect.position.y) / cell_px), 0, dim - 1)
	var idx := cy * dim + cx
	if idx < 0 or idx >= _active_pixels.size():
		return
	if is_eyedrop:
		_active_color_idx = clampi(int(_active_pixels[idx]), 0, 15)
		queue_redraw()
		return
	if _tool_mode == "fill":
		var orig := int(_active_pixels[idx])
		if orig == _active_color_idx:
			return
		var q: Array[Vector2i] = [Vector2i(cx, cy)]
		var head := 0
		while head < q.size():
			var cur := q[head]; head += 1
			var ci := cur.y * dim + cur.x
			if int(_active_pixels[ci]) != orig:
				continue
			_active_pixels[ci] = _active_color_idx
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = cur.x + d.x
				var ny: int = cur.y + d.y
				if nx >= 0 and ny >= 0 and nx < dim and ny < dim and int(_active_pixels[ny * dim + nx]) == orig:
					q.append(Vector2i(nx, ny))
	else:
		_active_pixels[idx] = _active_color_idx
		if _mirror_x:
			_active_pixels[cy * dim + (dim - 1 - cx)] = _active_color_idx
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseMotion and _painting:
		_paint_at((event as InputEventMouseMotion).position, false)
		accept_event()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			_painting = false
			return
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _canvas_rect.has_point(mp):
				_paint_at(mp, true)
			else:
				close_modal()
			accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		if _canvas_rect.has_point(mp):
			_push_undo()
			_painting = true
			_paint_at(mp, false)
			accept_event(); return
		for pi in range(_pal_rects.size()):
			if _pal_rects[pi].has_point(mp):
				_active_color_idx = pi
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw(); accept_event(); return
		if (_tool_rects.get("brush", Rect2()) as Rect2).has_point(mp):
			_tool_mode = "brush"; queue_redraw(); accept_event(); return
		if (_tool_rects.get("fill", Rect2()) as Rect2).has_point(mp):
			_tool_mode = "fill"; queue_redraw(); accept_event(); return
		if (_tool_rects.get("mirror", Rect2()) as Rect2).has_point(mp):
			_mirror_x = not _mirror_x; queue_redraw(); accept_event(); return
		if (_tool_rects.get("precision", Rect2()) as Rect2).has_point(mp):
			_push_undo()
			if _active_kind == "s16":
				_active_kind = "p32"
				_active_pixels = IsleDesignsScript.upscale_16_to_32(_active_pixels)
			else:
				_active_kind = "s16"
				_active_pixels = IsleDesignsScript.downsample_32_to_16(_active_pixels)
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if (_tool_rects.get("undo", Rect2()) as Rect2).has_point(mp):
			if not _undo_stack.is_empty():
				var prev := _undo_stack.pop_back() as Dictionary
				_active_kind = String(prev["kind"])
				_active_pixels = prev["pixels"] as PackedInt32Array
				queue_redraw()
			accept_event(); return
		for si in range(_slot_rects.size()):
			if _slot_rects[si].has_point(mp):
				_load_slot(si)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw(); accept_event(); return
		if _save_rect.has_point(mp):
			design_saved.emit(_current_slot_id(), _active_kind, _active_name, _active_pixels.duplicate())
			accept_event(); return
		if _wear_rect.has_point(mp):
			design_saved.emit(_current_slot_id(), _active_kind, _active_name, _active_pixels.duplicate())
			design_wear_requested.emit(_current_slot_id())
			accept_event(); return
		if _ground_rect.has_point(mp):
			design_saved.emit(_current_slot_id(), _active_kind, _active_name, _active_pixels.duplicate())
			design_ground_requested.emit(_current_slot_id())
			accept_event(); return
		if _flag_rect.has_point(mp):
			design_saved.emit(_current_slot_id(), _active_kind, _active_name, _active_pixels.duplicate())
			design_flag_requested.emit(_current_slot_id())
			accept_event(); return


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var pad := 10.0 if _is_compact else 16.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 4.0), 10.0)
	var title := "图案工坊" if _is_compact else "我的设计 · 像素图案工坊"
	M.draw_text(self, f, Vector2(px + pad + 32.0, py + pad + (15.0 if _is_compact else 19.0)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP, true)
	var dim_lbl := "32×32 精细" if _active_kind == "p32" else "16×16 经典"
	M.draw_text(self, f, Vector2(_close_rect.position.x - 108.0, py + pad + (15.0 if _is_compact else 19.0)), dim_lbl, HORIZONTAL_ALIGNMENT_RIGHT, 98.0, 12, M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "neutral")

	M.draw_lcd_screen(self, _body_rect, false, true)
	var left_w := 212.0 if _is_compact else 352.0
	draw_line(Vector2(_body_rect.position.x + left_w, _body_rect.position.y + 8.0), Vector2(_body_rect.position.x + left_w, _body_rect.end.y - 8.0), M.COL_RULE, 1.0)

	# Pixel Canvas (100% integer cells!)
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var dim := 32 if _active_kind == "p32" else 16
	var cell_px := _canvas_rect.size.x / float(dim)
	for y in range(dim):
		for x in range(dim):
			var ci := clampi(int(_active_pixels[y * dim + x]) if (y * dim + x) < _active_pixels.size() else 0, 0, 15)
			draw_rect(Rect2(_canvas_rect.position.x + float(x) * cell_px, _canvas_rect.position.y + float(y) * cell_px, cell_px, cell_px), Color(pal[ci]), true)
	for g in range(1, dim):
		var is_mid := (g == dim / 2)
		var gc := Color(0.35, 0.33, 0.29, 0.28 if is_mid else 0.14)
		var gx := _canvas_rect.position.x + float(g) * cell_px
		var gy := _canvas_rect.position.y + float(g) * cell_px
		draw_line(Vector2(gx, _canvas_rect.position.y), Vector2(gx, _canvas_rect.end.y), gc, 1.0)
		draw_line(Vector2(_canvas_rect.position.x, gy), Vector2(_canvas_rect.end.x, gy), gc, 1.0)
	draw_rect(_canvas_rect, M.COL_LINE, false, 2.0)

	# 16 Warm Colors Palette
	for pi in range(_pal_rects.size()):
		draw_rect(_pal_rects[pi], Color(pal[pi]), true)
		draw_rect(_pal_rects[pi], M.COL_HOT if pi == _active_color_idx else M.COL_LINE, false, 2.0 if pi == _active_color_idx else 1.0)

	# 5 Tools
	M.draw_icon_keycap(self, _tool_rects["brush"] as Rect2, "shirt_pen", "笔" if _is_compact else "画笔", "mint" if _tool_mode == "brush" else "neutral")
	M.draw_icon_keycap(self, _tool_rects["fill"] as Rect2, "roller", "填" if _is_compact else "填充", "mint" if _tool_mode == "fill" else "neutral")
	M.draw_icon_keycap(self, _tool_rects["mirror"] as Rect2, "sliders", "轴" if _is_compact else "对称", "mint" if _mirror_x else "neutral")
	M.draw_icon_keycap(self, _tool_rects["precision"] as Rect2, "sparkle", "32" if _active_kind == "s16" else "16", "neutral")
	M.draw_icon_keycap(self, _tool_rects["undo"] as Rect2, "undo", "撤" if _is_compact else "撤销", "neutral")

	# 8 Pattern Slots with live miniature pixel previews
	for si in range(_slot_rects.size()):
		var sr := _slot_rects[si]
		var active_s := (si == _selected_slot_idx)
		var sf := M.draw_keycap(self, sr, "mint" if active_s else "neutral", false, false)
		if active_s:
			M.draw_led(self, Vector2(sf.end.x - 7.0, sf.position.y + 7.0), true)
		if designs != null and si < designs.slots.size():
			var sl := designs.slots[si]
			var s_dim := 32 if String(sl.get("kind", "s16")) == "p32" else 16
			var s_px := IsleDesignsScript.hex_to_px_arr(String(sl.get("px", "")), s_dim)
			var p_sz := 24.0 if _is_compact else 44.0
			var step_px := p_sz / 8.0
			var ox := floorf(sf.position.x + (sf.size.x - p_sz) * 0.5)
			var oy := sf.position.y + 4.0
			var ds := s_dim / 8
			for py_i in range(8):
				for px_i in range(8):
					var ci := clampi(int(s_px[(py_i * ds) * s_dim + (px_i * ds)]), 0, 15)
					draw_rect(Rect2(ox + float(px_i) * step_px, oy + float(py_i) * step_px, step_px, step_px), Color(pal[ci]), true)
			if not _is_compact:
				M.draw_text(self, f, Vector2(sf.position.x + 2.0, sf.end.y - 4.0), M.fit_text_px(String(sl.get("name", "")), sf.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, sf.size.x - 4.0, 12, M.COL_ON_INK if active_s else M.COL_INK)
		else:
			M.draw_text(self, f, Vector2(sf.position.x, sf.position.y + sf.size.y * 0.62), "+", HORIZONTAL_ALIGNMENT_CENTER, sf.size.x, 12, M.COL_VENT)

	# Bottom Bar: 3 Apply Keycaps + Status + Single Coral Save CTA
	M.draw_icon_keycap(self, _wear_rect, "shirt", "穿上身" if _is_compact else "穿在身上", "neutral")
	M.draw_icon_keycap(self, _ground_rect, "roller", "铺地面" if _is_compact else "铺设地面", "neutral")
	M.draw_icon_keycap(self, _flag_rect, "flag", "设岛旗" if _is_compact else "设为岛旗", "neutral")
	if not _status_msg.is_empty():
		var sx := _flag_rect.end.x + 8.0
		var sw := _save_rect.position.x - sx - 8.0
		if sw > 30.0:
			M.draw_text(self, f, Vector2(sx, _save_rect.position.y + _save_rect.size.y * 0.68), M.fit_text_px(_status_msg, sw, 12), HORIZONTAL_ALIGNMENT_CENTER, sw, 12, M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _save_rect, "check", "保存" if _is_compact else "保存图案", "coral")
