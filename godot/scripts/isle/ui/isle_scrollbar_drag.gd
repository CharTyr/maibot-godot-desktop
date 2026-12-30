extends RefCounted
class_name IsleScrollbarDrag
## Reusable click-and-hold vertical scrollbar drag controller for MaiValley UI modals.
## - Expands sleek 3..4px visual scrollbars to a generous horizontal hit strip (`hit_rect`).
## - Preserves `_grab_offset_y` when grabbing anywhere on the thumb so scroll never jumps on press.
## - Centers the thumb smoothly when clicking on the track above or below the thumb.
## - Supports both mouse drag (with off-window release safety fallback) and touch drag.

var is_dragging: bool = false
var is_hovered: bool = false
var track_rect: Rect2 = Rect2()
var thumb_rect: Rect2 = Rect2()
var hit_rect: Rect2 = Rect2()

var _grab_offset_y: float = 0.0
var _touch_index: int = -1


func reset() -> void:
	is_dragging = false
	is_hovered = false
	_grab_offset_y = 0.0
	_touch_index = -1


func clear_geometry() -> void:
	track_rect = Rect2()
	thumb_rect = Rect2()
	hit_rect = Rect2()
	reset()


func configure(
	p_track_rect: Rect2,
	content_span: float,
	view_span: float,
	cur_scroll: float,
	max_scroll: float,
	min_thumb_h: float = 18.0,
	hit_pad_x: float = 6.0
) -> void:
	if max_scroll <= 0.5 or p_track_rect.size.y < 4.0 or p_track_rect.size.x < 1.0:
		clear_geometry()
		return
	track_rect = p_track_rect
	var safe_view := maxf(1.0, view_span)
	var safe_content := maxf(safe_view, content_span)
	var vis_ratio := clampf(safe_view / safe_content, 0.16, 0.92)
	var clamped_min := minf(min_thumb_h, track_rect.size.y)
	var thumb_h := clampf(roundf(track_rect.size.y * vis_ratio), clamped_min, track_rect.size.y)
	var travel := maxf(0.0, track_rect.size.y - thumb_h)
	var u := clampf(cur_scroll / maxf(0.0001, max_scroll), 0.0, 1.0)
	var thumb_y := roundf(track_rect.position.y + u * travel)
	thumb_rect = Rect2(track_rect.position.x, thumb_y, track_rect.size.x, thumb_h)
	hit_rect = track_rect.grow_individual(hit_pad_x, 2.0, hit_pad_x, 2.0)


func _sync_thumb_for_scroll(cur_scroll: float, max_scroll: float) -> void:
	if not track_rect.has_area() or not thumb_rect.has_area():
		return
	var travel := maxf(0.0, track_rect.size.y - thumb_rect.size.y)
	var u := clampf(cur_scroll / maxf(0.0001, max_scroll), 0.0, 1.0)
	thumb_rect.position.y = roundf(track_rect.position.y + u * travel)


func _scroll_from_y(pointer_y: float, max_scroll: float) -> float:
	if max_scroll <= 0.5 or not track_rect.has_area() or not thumb_rect.has_area():
		return 0.0
	var travel := track_rect.size.y - thumb_rect.size.y
	if travel <= 0.5:
		return 0.0
	var target_thumb_top := pointer_y - _grab_offset_y
	var u := clampf((target_thumb_top - track_rect.position.y) / travel, 0.0, 1.0)
	return u * max_scroll


func handle_event(event: InputEvent, local_offset: Vector2, cur_scroll: float, max_scroll: float) -> Dictionary:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var mp := mb.position - local_offset
			if mb.pressed:
				if max_scroll > 0.5 and hit_rect.has_area() and hit_rect.has_point(mp):
					is_dragging = true
					is_hovered = true
					var next_s := cur_scroll
					var changed := false
					if mp.y >= thumb_rect.position.y - 1.0 and mp.y <= thumb_rect.end.y + 1.0:
						_grab_offset_y = mp.y - thumb_rect.position.y
					else:
						_grab_offset_y = thumb_rect.size.y * 0.5
						next_s = _scroll_from_y(mp.y, max_scroll)
						changed = not is_equal_approx(next_s, cur_scroll)
						_sync_thumb_for_scroll(next_s, max_scroll)
					return {"consumed": true, "scroll": next_s, "changed": changed, "redraw": true}
			else:
				if is_dragging:
					is_dragging = false
					is_hovered = (max_scroll > 0.5 and hit_rect.has_area() and hit_rect.has_point(mp))
					return {"consumed": true, "scroll": cur_scroll, "changed": false, "redraw": true}
		return {"consumed": false, "scroll": cur_scroll, "changed": false, "redraw": false}

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var mp := mm.position - local_offset
		var prev_hov := is_hovered
		var now_hov := (max_scroll > 0.5 and hit_rect.has_area() and hit_rect.has_point(mp))
		if is_dragging:
			if max_scroll <= 0.5 or (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
				is_dragging = false
				is_hovered = now_hov
				return {"consumed": false, "scroll": cur_scroll, "changed": false, "redraw": true}
			is_hovered = true
			var next_s := _scroll_from_y(mp.y, max_scroll)
			var changed := not is_equal_approx(next_s, cur_scroll)
			_sync_thumb_for_scroll(next_s, max_scroll)
			return {"consumed": true, "scroll": next_s, "changed": changed, "redraw": changed}
		is_hovered = now_hov
		return {"consumed": false, "scroll": cur_scroll, "changed": false, "redraw": (prev_hov != now_hov)}

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		var tp := st.position - local_offset
		if st.pressed:
			if not is_dragging and max_scroll > 0.5 and hit_rect.has_area() and hit_rect.has_point(tp):
				is_dragging = true
				is_hovered = true
				_touch_index = st.index
				var next_s := cur_scroll
				var changed := false
				if tp.y >= thumb_rect.position.y - 2.0 and tp.y <= thumb_rect.end.y + 2.0:
					_grab_offset_y = tp.y - thumb_rect.position.y
				else:
					_grab_offset_y = thumb_rect.size.y * 0.5
					next_s = _scroll_from_y(tp.y, max_scroll)
					changed = not is_equal_approx(next_s, cur_scroll)
					_sync_thumb_for_scroll(next_s, max_scroll)
				return {"consumed": true, "scroll": next_s, "changed": changed, "redraw": true}
		else:
			if is_dragging and (_touch_index < 0 or st.index == _touch_index):
				is_dragging = false
				is_hovered = false
				_touch_index = -1
				return {"consumed": true, "scroll": cur_scroll, "changed": false, "redraw": true}
		return {"consumed": false, "scroll": cur_scroll, "changed": false, "redraw": false}

	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if is_dragging and (_touch_index < 0 or sd.index == _touch_index):
			var tp := sd.position - local_offset
			var next_s := _scroll_from_y(tp.y, max_scroll)
			var changed := not is_equal_approx(next_s, cur_scroll)
			_sync_thumb_for_scroll(next_s, max_scroll)
			return {"consumed": true, "scroll": next_s, "changed": changed, "redraw": changed}
		return {"consumed": false, "scroll": cur_scroll, "changed": false, "redraw": false}

	return {"consumed": false, "scroll": cur_scroll, "changed": false, "redraw": false}


func draw(
	ci: CanvasItem,
	track_col: Color,
	idle_thumb_col: Color,
	hover_thumb_col: Color,
	active_thumb_col: Color
) -> void:
	if ci == null or not track_rect.has_area() or not thumb_rect.has_area():
		return
	var engaged := is_hovered or is_dragging
	var tr := Rect2(
		roundf(track_rect.position.x),
		roundf(track_rect.position.y),
		roundf(track_rect.size.x),
		roundf(track_rect.size.y)
	)
	ci.draw_rect(tr, track_col, true)
	var th_x := roundf(thumb_rect.position.x - (1.0 if engaged else 0.0))
	var th_w := roundf(thumb_rect.size.x + (1.0 if engaged else 0.0))
	var th_y := roundf(thumb_rect.position.y)
	var th_h := roundf(thumb_rect.size.y)
	var col := active_thumb_col if is_dragging else (hover_thumb_col if is_hovered else idle_thumb_col)
	ci.draw_rect(Rect2(th_x, th_y, th_w, th_h), col, true)
	if engaged and th_h >= 16.0 and th_w >= 3.0:
		var mid_y := roundf(th_y + th_h * 0.5)
		var grip_c := Color(0.99, 0.98, 0.94, 0.65)
		ci.draw_rect(Rect2(th_x + 1.0, mid_y - 2.0, maxf(1.0, th_w - 2.0), 1.0), grip_c, true)
		ci.draw_rect(Rect2(th_x + 1.0, mid_y + 1.0, maxf(1.0, th_w - 2.0), 1.0), grip_c, true)


static func apply_cursor(ctrl: Control, drags: Array) -> void:
	if ctrl == null:
		return
	for d in drags:
		if d is IsleScrollbarDrag:
			var sb := d as IsleScrollbarDrag
			if sb.is_hovered or sb.is_dragging:
				if ctrl.mouse_default_cursor_shape != Control.CURSOR_POINTING_HAND:
					ctrl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				return
