extends Control
class_name IsleContextMenu
## Bouncy Icon-Led Click-At-Spot World Action Popup & Hover Tag (Rounded Millennium Hardware UI).
## - Left-clicking ANY interactable object springs/bounces open compact duotone-icon option pills
##   fanned cleanly right around the clicked spot (zero enclosing bulky box, zero pure black!).
## - 220ms ease-out-back spring animation with 32ms per-pill stagger + subtle hover lift.
## - Automatic edge-aware clamping & top-flip so pills NEVER clip at 1320x828 or 540x360!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

signal action_selected(action: Dictionary)
signal menu_closed()

const POP_ITEM_DUR_S: float = 0.16
const POP_STAGGER_S: float = 0.032

var is_open: bool = false
var _actions: Array[Dictionary] = []
var _anchor_pos: Vector2 = Vector2.ZERO
var _flip_below: bool = false
var _panel_rect: Rect2 = Rect2() # Bounding box of all pills (for hit/bounds checks)
var _row_rects: Array[Rect2] = [] # Final integer-aligned pill rects
var _hover_row: int = -1
var _pop_elapsed: float = 0.0
var _pop_animating: bool = false
var _is_compact: bool = false

var _hover_text: String = ""
var _hover_icon: String = ""
var _hover_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	visible = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func set_hover_hint(screen_pos: Vector2, label: String, icon_name: String = "") -> void:
	if is_open:
		if not _hover_text.is_empty():
			_hover_text = ""
			queue_redraw()
		return
	var changed := (_hover_text != label or _hover_icon != icon_name or _hover_pos.distance_to(screen_pos) >= 3.0)
	_hover_text = label
	_hover_icon = icon_name
	_hover_pos = screen_pos
	DisplayServer.cursor_set_shape(DisplayServer.CURSOR_POINTING_HAND if not label.is_empty() else DisplayServer.CURSOR_ARROW)
	if changed:
		queue_redraw()


func clear_hover_hint() -> void:
	if not _hover_text.is_empty():
		_hover_text = ""
		_hover_icon = ""
		DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW)
		queue_redraw()


func finish_animation_immediately() -> void:
	_pop_elapsed = 2.0
	_pop_animating = false
	queue_redraw()


func get_popup_bounds() -> Rect2:
	return _panel_rect


func open_at(screen_pos: Vector2, actions: Array[Dictionary], _header: Dictionary = {}) -> void:
	if actions.is_empty():
		close_menu()
		return
	clear_hover_hint()
	_actions = actions.duplicate(true)
	_hover_row = -1
	var vs := size
	if vs.x < 64.0:
		vs = Vector2(1320.0, 828.0)
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	_anchor_pos = Vector2(clampf(roundf(screen_pos.x), 14.0, vs.x - 14.0), clampf(roundf(screen_pos.y), 14.0, vs.y - 14.0))
	_layout_bouncy_pills(vs)
	_pop_elapsed = 0.0
	_pop_animating = true
	is_open = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _layout_bouncy_pills(vs: Vector2) -> void:
	_row_rects.clear()
	var n := _actions.size()
	var pill_h := 26.0 if _is_compact else 30.0
	var gap_x := 6.0 if _is_compact else 8.0
	var gap_y := 6.0
	var pad_edge := 10.0
	var max_row_w := vs.x - pad_edge * 2.0

	# Measure each compact icon+verb pill cleanly
	var widths: Array[float] = []
	for act in _actions:
		var lbl := String(act.get("label", "前往"))
		var tw := M.measure_text_px(lbl, 12)
		var pw := roundf(clampf(tw + 32.0, 62.0 if _is_compact else 68.0, 148.0 if _is_compact else 168.0))
		widths.append(pw)

	# Split into 1 row (<=4 pills that fit cleanly) or 2 balanced rows
	var rows: Array[Array] = []
	var cur_row: Array[int] = []
	var cur_w := 0.0
	var max_per_row := 3 if _is_compact else 4
	for i in range(n):
		var add_w := widths[i] + (gap_x if not cur_row.is_empty() else 0.0)
		if not cur_row.is_empty() and (cur_row.size() >= max_per_row or cur_w + add_w > max_row_w):
			rows.append(cur_row)
			cur_row = [i]
			cur_w = widths[i]
		else:
			cur_row.append(i)
			cur_w += add_w
	if not cur_row.is_empty():
		rows.append(cur_row)

	var total_h := float(rows.size()) * pill_h + float(maxi(0, rows.size() - 1)) * gap_y
	var arch_px := 5.0 if (rows.size() == 1 and n >= 2 and n <= 4) else 0.0
	var clearance := 16.0 if _is_compact else 20.0
	var top_safe := 46.0 if _is_compact else 62.0
	_flip_below = (_anchor_pos.y - clearance - total_h - arch_px < top_safe)

	var base_y := 0.0
	if _flip_below:
		base_y = clampf(_anchor_pos.y + clearance, pad_edge, maxf(pad_edge, vs.y - total_h - arch_px - pad_edge))
	else:
		base_y = clampf(_anchor_pos.y - clearance - total_h, pad_edge + arch_px, maxf(pad_edge, vs.y - total_h - pad_edge))

	_row_rects.resize(n)
	var bounds := Rect2()
	var has_b := false
	for r_idx in range(rows.size()):
		var r_ids: Array = rows[r_idx]
		var rw := 0.0
		for k in range(r_ids.size()):
			rw += widths[int(r_ids[k])]
			if k > 0:
				rw += gap_x
		var start_x := roundf(clampf(_anchor_pos.x - rw * 0.5, pad_edge, maxf(pad_edge, vs.x - rw - pad_edge)))
		var ry := roundf(base_y + float(r_idx) * (pill_h + gap_y))
		var x_cur := start_x
		var r_cnt := r_ids.size()
		for k in range(r_cnt):
			var idx := int(r_ids[k])
			var arch_off := 0.0
			if arch_px > 0.0 and r_cnt >= 3:
				# Gentle playful arch: center pills lift slightly away from the clicked point!
				var norm := absf((float(k) - float(r_cnt - 1) * 0.5) / maxf(1.0, float(r_cnt - 1) * 0.5))
				var lift := roundf((1.0 - norm * norm) * arch_px)
				arch_off = lift if _flip_below else -lift
			var rect := Rect2(x_cur, ry + arch_off, widths[idx], pill_h)
			_row_rects[idx] = rect
			if not has_b:
				bounds = rect
				has_b = true
			else:
				bounds = bounds.merge(rect)
			x_cur += widths[idx] + gap_x
	_panel_rect = bounds.grow(2.0) if has_b else Rect2()


func close_menu() -> void:
	if not is_open:
		return
	is_open = false
	_pop_animating = false
	_actions.clear()
	_row_rects.clear()
	_hover_row = -1
	_panel_rect = Rect2()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_closed.emit()
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open or not _pop_animating:
		return
	_pop_elapsed += delta
	var total_dur := POP_ITEM_DUR_S + float(maxi(0, _actions.size() - 1)) * POP_STAGGER_S + 0.04
	if _pop_elapsed >= total_dur:
		_pop_animating = false
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_menu()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		var nh := -1
		for i in range(_row_rects.size()):
			if _row_rects[i].has_point(mp):
				nh = i
				break
		if nh != _hover_row:
			_hover_row = nh
			if nh >= 0:
				ValleyPocketUiTheme.play_sfx("hover", self)
			DisplayServer.cursor_set_shape(DisplayServer.CURSOR_POINTING_HAND if nh >= 0 else DisplayServer.CURSOR_ARROW)
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_LEFT:
			for i in range(_row_rects.size()):
				if _row_rects[i].has_point(mp):
					var chosen := _actions[i].duplicate(true)
					ValleyPocketUiTheme.play_sfx("confirm", self)
					close_menu()
					action_selected.emit(chosen)
					get_viewport().set_input_as_handled()
					return
		close_menu()
		if mb.button_index == MOUSE_BUTTON_LEFT:
			get_viewport().set_input_as_handled()


static func _ease_out_back(t: float) -> float:
	var c1 := 2.25
	var c3 := c1 + 1.0
	var x := clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


func _draw() -> void:
	var f := M.get_body_font()
	if f == null:
		return
	# 1. Unobtrusive floating hover tag above cursor when hovering an interactable world object
	if not is_open and not _hover_text.is_empty():
		var tw := M.measure_text_px(_hover_text, 12)
		var has_ic := not _hover_icon.is_empty()
		var pw := roundf(tw + (30.0 if has_ic else 16.0))
		var ph := 22.0
		var vs := size
		var hx := roundf(clampf(_hover_pos.x - pw * 0.5, 8.0, maxf(8.0, vs.x - pw - 8.0)))
		var hy := roundf(clampf(_hover_pos.y - 30.0, 8.0, maxf(8.0, vs.y - ph - 8.0)))
		var hr := Rect2(hx, hy, pw, ph)
		draw_rect(Rect2(hx + 2.0, hy + 2.0, pw, ph), M.COL_FLOAT_SHADOW, true)
		M.draw_lcd_screen(self, hr, false, false)
		var tx := hx + 8.0
		if has_ic:
			var ic := M.get_duotone_icon(_hover_icon, 12, false)
			if ic != null:
				draw_texture_rect(ic, Rect2(hx + 6.0, hy + 5.0, 12.0, 12.0), false)
			tx = hx + 22.0
		M.draw_text(self, f, Vector2(tx, hy + 15.0), _hover_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		return

	if not is_open or _actions.is_empty():
		return

	# 2. Crisp warm click-origin beacon dot right at the clicked object
	var dot_u := clampf(_pop_elapsed / 0.12, 0.0, 1.0)
	var dot_r := roundf(4.0 * _ease_out_back(dot_u))
	if dot_r >= 2.0:
		var a := _anchor_pos
		draw_rect(Rect2(a.x - dot_r + 1.0, a.y - dot_r + 1.0, dot_r * 2.0, dot_r * 2.0), M.COL_FLOAT_SHADOW, true)
		M._draw_chamfer_rect(self, a.x - dot_r, a.y - dot_r, dot_r * 2.0, dot_r * 2.0, 1.0, M.COL_HOT)
		draw_rect(Rect2(a.x - dot_r + 2.0, a.y - dot_r + 2.0, maxf(2.0, dot_r * 2.0 - 4.0), maxf(2.0, dot_r * 2.0 - 4.0)), M.COL_SCREEN, true)

	# 3. Staggered Spring-Bouncing Rounded Millennium Icon Pills!
	for i in range(_actions.size()):
		var act := _actions[i]
		var target_r := _row_rects[i]
		var raw_u := clampf((_pop_elapsed - float(i) * POP_STAGGER_S) / POP_ITEM_DUR_S, 0.0, 1.0)
		if raw_u <= 0.001:
			continue
		var is_settled := (raw_u >= 1.0)
		var b_val := 1.0 if is_settled else _ease_out_back(raw_u)
		var sc := 1.0 if is_settled else clampf(0.38 + 0.62 * b_val, 0.35, 1.12)
		var is_hov := (i == _hover_row)
		var is_dis := bool(act.get("disabled", false))
		var hov_lift := (-2.0 if not _flip_below else 2.0) if (is_hov and not is_dis and is_settled) else 0.0

		var tgt_c := target_r.get_center() + Vector2(0.0, hov_lift)
		var cur_c := tgt_c if is_settled else _anchor_pos.lerp(tgt_c, clampf(b_val, 0.0, 1.12))
		var draw_w := target_r.size.x if is_settled else maxf(24.0, roundf(target_r.size.x * sc))
		var draw_h := target_r.size.y if is_settled else maxf(16.0, roundf(target_r.size.y * sc))
		var r := Rect2(roundf(cur_c.x - draw_w * 0.5), roundf(cur_c.y - draw_h * 0.5), draw_w, draw_h)

		# Subtle warm floating shadow under each independent pill
		M._draw_chamfer_rect(self, r.position.x + 2.0, r.position.y + 3.0, r.size.x, r.size.y, 3.0, M.COL_FLOAT_SHADOW)
		var tone := "locked" if is_dis else ("coral" if (is_hov and i == 0) else ("mint" if is_hov else "normal"))
		var face := M.draw_keycap(self, r, tone, false, is_hov and not is_dis)

		if sc >= 0.72:
			var ic_name := String(act.get("icon", "pin"))
			var ic := M.get_duotone_icon(ic_name, 12, is_dis)
			var ic_y := roundf(face.position.y + (face.size.y - 12.0) * 0.5)
			if ic != null:
				draw_texture_rect(ic, Rect2(face.position.x + 6.0, ic_y, 12.0, 12.0), false)
			var lbl := M.fit_text_px(String(act.get("label", "前往")), face.size.x - 24.0, 12)
			var ink := M.COL_SCREEN_DIM if is_dis else (M.COL_ON_INK if is_hov else M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(face.position.x + 21.0, roundf(face.position.y + face.size.y * 0.5 + 4.0)), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
