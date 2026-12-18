extends Control
class_name IsleReactionsUi
## Carbon's 8-Slot Rounded Millennium Radial Reactions Wheel (表情动作轮盘).
## Shares exact cartridge ring geometry with IsleToolRingUi (126/36/60 desktop; 84/28/44 compact),
## 150ms $animate ease-out (1 - (1-t)^4) radial unfold from 0.82 -> 1.0, immediately interruptible!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")

signal reaction_triggered(reaction_id: String)
signal closed()

var db: IsleContentDBScript
var villagers: IsleVillagersScript

const PAGE_SIZE := 8

var is_open: bool = false
var _hover_idx: int = -1
var _center_pos: Vector2 = Vector2.ZERO
var _ring_radius: float = 126.0
var _slot_radius: float = 36.0
var _center_radius: float = 60.0
var _slot_centers: Array[Vector2] = []
var _close_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _prev_rect: Rect2 = Rect2()
var _next_rect: Rect2 = Rect2()
var _page: int = 0
var _selected_idx: int = 0
var _open_t: float = 1.0
var _animating: bool = false


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_db: IsleContentDBScript, p_villagers: IsleVillagersScript) -> void:
	db = p_db
	villagers = p_villagers


func open_wheel() -> void:
	is_open = true
	visible = true
	_hover_idx = -1
	_page = clampi(_page, 0, maxi(0, get_page_count() - 1))
	_selected_idx = 0
	_open_t = 0.0
	_animating = true
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func finish_open_immediately() -> void:
	_open_t = 1.0
	_animating = false
	queue_redraw()


func close_wheel() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_animating = false
	closed.emit()


func get_panel_rect() -> Rect2:
	_compute_layout()
	var ext := _ring_radius + _slot_radius + 8.0
	return Rect2(_center_pos - Vector2(ext, ext), Vector2(ext * 2.0, ext * 2.0))


func _process(delta: float) -> void:
	if not is_open or not _animating:
		return
	_open_t = minf(1.0, _open_t + delta / 0.15) # 150ms crisp ease-out!
	if _open_t >= 1.0:
		_open_t = 1.0
		_animating = false
	queue_redraw()


func _all_wheel_reactions() -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	if villagers != null:
		for rid in villagers.equipped_reactions:
			var s := String(rid).strip_edges()
			if not s.is_empty() and not seen.has(s):
				seen[s] = true
				out.append(s)
		for rid2 in villagers.unlocked_reactions:
			var s2 := String(rid2).strip_edges()
			if not s2.is_empty() and not seen.has(s2):
				seen[s2] = true
				out.append(s2)
	if out.is_empty():
		return ["wave", "joy", "clap", "love", "shock", "curious", "shy", "sleepy"]
	return out


func get_page_count() -> int:
	var total := _all_wheel_reactions().size()
	return maxi(1, int(ceil(float(total) / float(PAGE_SIZE))))


func get_page_reactions() -> Array[String]:
	var all_r := _all_wheel_reactions()
	var pages := get_page_count()
	_page = clampi(_page, 0, pages - 1)
	var start_i := _page * PAGE_SIZE
	var end_i := mini(all_r.size(), start_i + PAGE_SIZE)
	var slice: Array[String] = []
	for i in range(start_i, end_i):
		slice.append(all_r[i])
	return slice


func next_page() -> void:
	var pages := get_page_count()
	if pages <= 1:
		return
	_page = (_page + 1) % pages
	_selected_idx = 0
	_hover_idx = -1
	queue_redraw()


func prev_page() -> void:
	var pages := get_page_count()
	if pages <= 1:
		return
	_page = posmod(_page - 1, pages)
	_selected_idx = 0
	_hover_idx = -1
	queue_redraw()


func get_button_rect(btn_id: String) -> Rect2:
	_compute_layout()
	match btn_id:
		"close": return _close_rect
		"cta": return _cta_rect
		"prev_page": return _prev_rect
		"next_page": return _next_rect
	return Rect2()


func _equipped_list() -> Array[String]:
	return get_page_reactions()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	var compact := (vs.x <= 760.0 or vs.y <= 480.0)
	_ring_radius = 106.0 if compact else 142.0
	_slot_radius = 24.0 if compact else 34.0
	_center_radius = 52.0 if compact else 68.0
	_center_pos = Vector2(roundf(vs.x * 0.5), roundf(vs.y * 0.5))
	var ease_f := IsleMotionScript.ease_out_ui(_open_t)
	var cur_rad := _ring_radius * lerpf(0.82, 1.0, ease_f)
	_slot_centers.clear()
	for i in range(PAGE_SIZE):
		var ang := -PI * 0.5 + float(i) * TAU / float(PAGE_SIZE)
		_slot_centers.append(Vector2(
			roundf(_center_pos.x + cos(ang) * cur_rad),
			roundf(_center_pos.y + sin(ang) * cur_rad)
		))
	var hub_sc := lerpf(0.94, 1.0, ease_f)
	var hw := roundf((114.0 if compact else 148.0) * hub_sc)
	var hh := roundf((80.0 if compact else 104.0) * hub_sc)
	var hub_r := Rect2(roundf(_center_pos.x - hw * 0.5), roundf(_center_pos.y - hh * 0.5), hw, hh)
	var cw := 20.0 if compact else 24.0
	_close_rect = Rect2(hub_r.end.x - cw - 5.0, hub_r.position.y + 4.0, cw, cw - 2.0)
	var cta_h := 20.0 if compact else 24.0
	var cta_y := hub_r.end.y - cta_h - 6.0
	var multi_p := get_page_count() > 1
	if multi_p:
		var pw := 20.0 if compact else 24.0
		_prev_rect = Rect2(hub_r.position.x + 6.0, cta_y, pw, cta_h)
		_next_rect = Rect2(hub_r.end.x - pw - 6.0, cta_y, pw, cta_h)
		_cta_rect = Rect2(_prev_rect.end.x + 4.0, cta_y, _next_rect.position.x - _prev_rect.end.x - 8.0, cta_h)
	else:
		_prev_rect = Rect2()
		_next_rect = Rect2()
		_cta_rect = Rect2(hub_r.position.x + 8.0, cta_y, hub_r.size.x - 16.0, cta_h)


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	var eq := _equipped_list()
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		var hi := -1
		for i in range(mini(eq.size(), _slot_centers.size())):
			if mp.distance_to(_slot_centers[i]) <= _slot_radius + 4.0:
				hi = i
				break
		if hi != _hover_idx:
			_hover_idx = hi
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			prev_page()
			ValleyPocketUiTheme.play_sfx("hover", self)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			next_page()
			ValleyPocketUiTheme.play_sfx("hover", self)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_wheel()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_wheel()
			accept_event()
			return
		if _prev_rect.size.x > 0.0 and _prev_rect.has_point(mp):
			prev_page()
			ValleyPocketUiTheme.play_sfx("hover", self)
			accept_event()
			return
		if _next_rect.size.x > 0.0 and _next_rect.has_point(mp):
			next_page()
			ValleyPocketUiTheme.play_sfx("hover", self)
			accept_event()
			return
		if _cta_rect.has_point(mp) and not eq.is_empty():
			var pick_i := clampi(_hover_idx if _hover_idx >= 0 else _selected_idx, 0, eq.size() - 1)
			var rid_c := eq[pick_i]
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_wheel()
			reaction_triggered.emit(rid_c)
			accept_event()
			return
		for i in range(mini(eq.size(), _slot_centers.size())):
			if mp.distance_to(_slot_centers[i]) <= _slot_radius + 4.0:
				_selected_idx = i
				var rid := eq[i]
				ValleyPocketUiTheme.play_sfx("confirm", self)
				close_wheel()
				reaction_triggered.emit(rid)
				accept_event()
				return
		close_wheel()
		accept_event()


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return
	var ease_f := IsleMotionScript.ease_out_ui(_open_t)
	var alpha_f := clampf(_open_t / 0.80, 0.0, 1.0)
	var compact := (size.x <= 760.0 or size.y <= 480.0)
	var eq := _equipped_list()
	var pages := get_page_count()

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.18, 0.16, 0.14, 0.30 * alpha_f), true)
	var track_w := 20.0 if compact else 26.0
	var cur_rad := _ring_radius * lerpf(0.82, 1.0, ease_f)
	draw_arc(_center_pos, cur_rad, 0.0, TAU, 64, Color(0.35, 0.33, 0.29, 0.65 * alpha_f), track_w + 4.0, false)
	draw_arc(_center_pos, cur_rad, 0.0, TAU, 64, Color(0.92, 0.89, 0.82, 0.78 * alpha_f), track_w, false)

	if _hover_idx >= 0 and _hover_idx < mini(eq.size(), _slot_centers.size()):
		var dir_p := (_slot_centers[_hover_idx] - _center_pos).normalized()
		var perp := Vector2(-dir_p.y, dir_p.x)
		var tip := _center_pos + dir_p * (_center_radius + 14.0)
		var b1 := _center_pos + dir_p * (_center_radius + 3.0) + perp * 7.0
		var b2 := _center_pos + dir_p * (_center_radius + 3.0) - perp * 7.0
		draw_colored_polygon(PackedVector2Array([tip, b1, b2]), M.COL_HOT)
		draw_polyline(PackedVector2Array([tip, b1, b2, tip]), M.COL_LINE, 1.5)

	var hub_sc := lerpf(0.94, 1.0, ease_f)
	var hw := roundf((114.0 if compact else 148.0) * hub_sc)
	var hh := roundf((80.0 if compact else 104.0) * hub_sc)
	var hub_r := Rect2(roundf(_center_pos.x - hw * 0.5), roundf(_center_pos.y - hh * 0.5), hw, hh)
	M.draw_chassis(self, hub_r, true, M.COL_SHELL)
	var lcd_r := Rect2(hub_r.position.x + 6.0, _close_rect.end.y + 3.0, hub_r.size.x - 12.0, _cta_rect.position.y - (_close_rect.end.y + 6.0))
	M.draw_lcd_screen(self, lcd_r, false, true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal")

	var active_i := clampi(_hover_idx if _hover_idx >= 0 else _selected_idx, 0, maxi(0, eq.size() - 1))
	var title_s := "表情动作"
	if active_i < eq.size() and db != null:
		var rdef: Dictionary = db.get_reaction_def(eq[active_i])
		title_s = String(rdef.get("name", eq[active_i]))
	var hdr_lbl := ("表情 %d/%d" % [_page + 1, pages]) if pages > 1 else ("表情" if compact else "表情轮盘")
	M.draw_text(self, f, Vector2(hub_r.position.x + 8.0, _close_rect.position.y + (13.0 if compact else 15.0)), hdr_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(lcd_r.position.x + 3.0, roundf(lcd_r.position.y + lcd_r.size.y * 0.72)), M.fit_text_px(title_s, lcd_r.size.x - 6.0, 12), HORIZONTAL_ALIGNMENT_CENTER, lcd_r.size.x - 6.0, 12, M.COL_SCREEN_INK)
	if _prev_rect.size.x > 0.0:
		M.draw_icon_keycap(self, _prev_rect, "", "<", "normal")
	if _next_rect.size.x > 0.0:
		M.draw_icon_keycap(self, _next_rect, "", ">", "normal")
	M.draw_icon_keycap(self, _cta_rect, "sparkle", "释放" if (compact or pages > 1) else "释放表情", "coral")

	for i in range(mini(eq.size(), _slot_centers.size())):
		var rid := eq[i]
		var rdef: Dictionary = db.get_reaction_def(rid) if db != null else {"icon": "sparkle", "name": rid}
		var sc := _slot_centers[i]
		var is_hov := (i == _hover_idx)
		if is_hov:
			sc += (sc - _center_pos).normalized() * 3.0
		var sr := Rect2(roundf(sc.x - _slot_radius), roundf(sc.y - _slot_radius), roundf(_slot_radius * 2.0), roundf(_slot_radius * 2.0))
		var face := M.draw_keycap(self, sr, "mint" if is_hov else "normal", is_hov, is_hov)
		var ic_px := 12 if compact else 24
		var ic := M.get_duotone_icon(String(rdef.get("icon", "sparkle")), ic_px)
		if ic != null:
			draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - float(ic_px)) * 0.5), roundf(face.position.y + (face.size.y - float(ic_px)) * 0.5)))
