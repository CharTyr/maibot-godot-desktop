extends Control
class_name IsleReactionsUi
## Cozy Rounded MaiBot Millennium 8-Slot Radial Reactions Wheel (`表情动作轮盘`):
## - True 3-tier pixel scaling (`M.ui_tier`), native 20x20 multi-color pixel reaction icons
## - Unoccluded Coral diamond pointer rendered cleanly in the radial channel on ALL 8 directions
## - Pixel chevron pagination (`chevron_left` / `chevron_right`), full `M.KeycapState` + keyboard shortcuts.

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
var _ui_tier: int = M.TIER_DESKTOP
var _center_pos: Vector2 = Vector2.ZERO
var _ring_radius: float = 114.0
var _slot_radius: float = 27.0
var _center_radius: float = 54.0
var _slot_centers: Array[Vector2] = []
var _slot_rects: Array[Rect2] = []
var _hub_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _prev_rect: Rect2 = Rect2()
var _next_rect: Rect2 = Rect2()
var _page: int = 0
var _selected_idx: int = 0
var _open_t: float = 1.0
var _animating: bool = false
var _hover_pop: Array[float] = []
var _layout_vp_size: Vector2 = Vector2.ZERO
var _kstate: M.KeycapState = M.KeycapState.new()
var _cached_all_reactions: Array[String] = []
var _cached_page_reactions: Array[String] = []
var _cached_reactions_page: int = -1


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_reset_hover_pop()
	set_process(false)
	resized.connect(_compute_layout)


func _reset_hover_pop() -> void:
	_hover_pop.resize(PAGE_SIZE)
	for i in range(PAGE_SIZE):
		_hover_pop[i] = 0.0


func _wake_hover_spring() -> void:
	if not is_open or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		return
	set_process(true)


func setup(p_db: IsleContentDBScript, p_villagers: IsleVillagersScript) -> void:
	db = p_db
	villagers = p_villagers


func _refresh_reaction_cache() -> void:
	_cached_all_reactions = _build_all_wheel_reactions()
	var pages := maxi(1, int(ceil(float(_cached_all_reactions.size()) / float(PAGE_SIZE))))
	_page = clampi(_page, 0, pages - 1)
	_rebuild_page_slice()


func _rebuild_page_slice() -> void:
	_cached_reactions_page = _page
	_cached_page_reactions.clear()
	var start_i := _page * PAGE_SIZE
	var end_i := mini(_cached_all_reactions.size(), start_i + PAGE_SIZE)
	for i in range(start_i, end_i):
		_cached_page_reactions.append(_cached_all_reactions[i])


func open_wheel(instant: bool = false) -> void:
	IsleMotionScript.cancel_motion(self, true, false)
	mouse_filter = Control.MOUSE_FILTER_STOP
	scale = Vector2.ONE
	position = Vector2.ZERO
	is_open = true
	visible = true
	_hover_idx = -1
	_refresh_reaction_cache()
	_selected_idx = 0
	_reset_hover_pop()
	var skip_anim := instant or DisplayServer.get_name() == "headless"
	var reduced := IsleMotionScript.is_reduced_motion()
	_open_t = 1.0 if skip_anim else 0.0
	_animating = not skip_anim
	modulate.a = 0.0 if (reduced and not skip_anim) else 1.0
	set_process(_animating)
	_kstate.reset(self)
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func finish_open_immediately() -> void:
	_open_t = 1.0
	_animating = false
	modulate.a = 1.0
	_reset_hover_pop()
	set_process(false)
	_compute_layout()
	queue_redraw()


func close_wheel(instant: bool = false) -> void:
	if not is_open:
		return
	is_open = false
	_animating = false
	_reset_hover_pop()
	set_process(false)
	_kstate.reset(self)
	var prev_imm := IsleMotionScript.force_immediate_close
	if instant:
		IsleMotionScript.force_immediate_close = true
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)
	IsleMotionScript.force_immediate_close = prev_imm


func get_panel_rect() -> Rect2:
	_compute_layout()
	var ext := _ring_radius + _slot_radius + 8.0
	return Rect2(_center_pos - Vector2(ext, ext), Vector2(ext * 2.0, ext * 2.0))


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	var reduced := IsleMotionScript.is_reduced_motion()
	var dirty := false
	if _animating:
		var open_dur := 0.14 if reduced else 0.170
		_open_t = minf(1.0, _open_t + delta / open_dur)
		if _open_t >= 1.0:
			_open_t = 1.0
			_animating = false
		dirty = true
	if _hover_pop.size() != PAGE_SIZE:
		_reset_hover_pop()
	var eq := _equipped_list()
	var active_i := clampi(_hover_idx if _hover_idx >= 0 else _selected_idx, 0, eq.size() - 1) if not eq.is_empty() else -1
	var k_pop := 1.0 - exp(-22.0 * delta)
	var any_pop_moving := false
	for i in range(PAGE_SIZE):
		var target := 1.0 if ((not reduced) and i == active_i) else 0.0
		var cur := _hover_pop[i]
		if absf(target - cur) > 0.002:
			var nxt := lerpf(cur, target, k_pop)
			if absf(target - nxt) <= 0.002:
				nxt = target
			else:
				any_pop_moving = true
			_hover_pop[i] = nxt
			dirty = true
		elif cur != target:
			_hover_pop[i] = target
			dirty = true
	if reduced:
		modulate.a = IsleMotionScript.ease_out_ui(_open_t)
	if dirty:
		queue_redraw()
	if not _animating and not any_pop_moving:
		set_process(false)


func _build_all_wheel_reactions() -> Array[String]:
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


func _all_wheel_reactions() -> Array[String]:
	if _cached_all_reactions.is_empty():
		_cached_all_reactions = _build_all_wheel_reactions()
	return _cached_all_reactions


func get_page_count() -> int:
	var total := _all_wheel_reactions().size()
	return maxi(1, int(ceil(float(total) / float(PAGE_SIZE))))


func get_page_reactions() -> Array[String]:
	if _cached_all_reactions.is_empty():
		_refresh_reaction_cache()
	elif _cached_reactions_page != _page:
		_rebuild_page_slice()
	return _cached_page_reactions


func next_page() -> void:
	var pages := get_page_count()
	if pages <= 1:
		return
	_page = (_page + 1) % pages
	_rebuild_page_slice()
	_selected_idx = 0
	_hover_idx = -1
	_compute_layout()
	_wake_hover_spring()
	queue_redraw()


func prev_page() -> void:
	var pages := get_page_count()
	if pages <= 1:
		return
	_page = posmod(_page - 1, pages)
	_rebuild_page_slice()
	_selected_idx = 0
	_hover_idx = -1
	_compute_layout()
	_wake_hover_spring()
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
	_ui_tier = M.ui_tier(vs)
	var is_hi_raw := (vs.x >= 960.0 and vs.y >= 600.0)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	if is_hi_raw:
		_ring_radius = 142.0
		_slot_radius = 34.0
		_center_radius = 68.0
	elif is_desk:
		_ring_radius = 116.0
		_slot_radius = 27.0
		_center_radius = 56.0
	else:
		_ring_radius = 104.0
		_slot_radius = 24.0
		_center_radius = 52.0
	# Keep focus brackets and the +6px hover spoke pop inside short viewports (e.g. 440x276).
	_ring_radius = minf(_ring_radius, maxf(68.0, floorf(minf(vs.x, vs.y) * 0.5 - _slot_radius - 18.0)))
	_center_pos = Vector2(roundf(vs.x * 0.5), roundf(vs.y * 0.5))
	# Resting hitboxes are ALWAYS active on frame 1 (zero input delay during starburst!)
	_slot_centers.clear()
	_slot_rects.clear()
	for i in range(PAGE_SIZE):
		var ang := -PI * 0.5 + float(i) * TAU / float(PAGE_SIZE)
		var sc := Vector2(
			roundf(_center_pos.x + cos(ang) * _ring_radius),
			roundf(_center_pos.y + sin(ang) * _ring_radius)
		)
		_slot_centers.append(sc)
		_slot_rects.append(Rect2(roundf(sc.x - _slot_radius), roundf(sc.y - _slot_radius), roundf(_slot_radius * 2.0), roundf(_slot_radius * 2.0)))

	var hw := 148.0 if is_hi_raw else (130.0 if is_desk else 116.0)
	var hh := 102.0 if is_hi_raw else (88.0 if is_desk else 82.0)
	_hub_rect = Rect2(roundf(_center_pos.x - hw * 0.5), roundf(_center_pos.y - hh * 0.5), hw, hh)
	var cw := 24.0 if is_hi_raw else 22.0
	_close_rect = Rect2(_hub_rect.end.x - cw - 5.0, _hub_rect.position.y + 4.0, cw, cw - 2.0)
	var cta_h := 24.0 if is_hi_raw else 22.0
	var cta_y := _hub_rect.end.y - cta_h - 6.0
	var multi_p := get_page_count() > 1
	if multi_p:
		var pw := 24.0 if is_hi_raw else 22.0
		_prev_rect = Rect2(_hub_rect.position.x + 6.0, cta_y, pw, cta_h)
		_next_rect = Rect2(_hub_rect.end.x - pw - 6.0, cta_y, pw, cta_h)
		_cta_rect = Rect2(_prev_rect.end.x + 4.0, cta_y, _next_rect.position.x - _prev_rect.end.x - 8.0, cta_h)
	else:
		_prev_rect = Rect2()
		_next_rect = Rect2()
		_cta_rect = Rect2(_hub_rect.position.x + 8.0, cta_y, _hub_rect.size.x - 16.0, cta_h)
	_layout_vp_size = vs


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect, "cta": _cta_rect}
	if _prev_rect.has_area():
		hits["prev"] = _prev_rect
	if _next_rect.has_area():
		hits["next"] = _next_rect
	var eq := _equipped_list()
	for i in range(mini(eq.size(), _slot_rects.size())):
		hits["slot_%d" % i] = _slot_rects[i]
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	var eq := _equipped_list()
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		var hi := -1
		for i in range(mini(eq.size(), _slot_rects.size())):
			if _slot_rects[i].has_point(mp):
				hi = i
				break
		if hi != _hover_idx:
			_hover_idx = hi
			if hi >= 0:
				_selected_idx = hi
				ValleyPocketUiTheme.play_sfx("select", self)
			_wake_hover_spring()
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if get_page_count() > 1:
				prev_page()
				ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if get_page_count() > 1:
				next_page()
				ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			ValleyPocketUiTheme.play_sfx("close", self)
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
		if _prev_rect.has_area() and _prev_rect.has_point(mp):
			prev_page()
			ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event()
			return
		if _next_rect.has_area() and _next_rect.has_point(mp):
			next_page()
			ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event()
			return
		if _cta_rect.has_point(mp) and not eq.is_empty():
			var pick_i := clampi(_hover_idx if _hover_idx >= 0 else _selected_idx, 0, eq.size() - 1)
			var rid_c := eq[pick_i]
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_wheel(true)
			reaction_triggered.emit(rid_c)
			accept_event()
			return
		for i in range(mini(eq.size(), _slot_rects.size())):
			if _slot_rects[i].has_point(mp):
				_selected_idx = i
				var rid := eq[i]
				ValleyPocketUiTheme.play_sfx("confirm", self)
				close_wheel(true)
				reaction_triggered.emit(rid)
				accept_event()
				return
		ValleyPocketUiTheme.play_sfx("close", self)
		close_wheel()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	var eq := _equipped_list()
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc >= KEY_1 and kc <= KEY_8:
			var idx := kc - KEY_1
			if idx < eq.size():
				ValleyPocketUiTheme.play_sfx("confirm", self)
				var rid := eq[idx]
				close_wheel(true)
				reaction_triggered.emit(rid)
			get_viewport().set_input_as_handled()
			return
		if kc == KEY_RIGHT or kc == KEY_D:
			if not eq.is_empty():
				_selected_idx = posmod(_selected_idx + 1, eq.size())
				_hover_idx = _selected_idx
				ValleyPocketUiTheme.play_sfx("select", self)
				_wake_hover_spring()
				queue_redraw()
			get_viewport().set_input_as_handled()
			return
		if kc == KEY_LEFT or kc == KEY_A:
			if not eq.is_empty():
				_selected_idx = posmod(_selected_idx - 1, eq.size())
				_hover_idx = _selected_idx
				ValleyPocketUiTheme.play_sfx("select", self)
				_wake_hover_spring()
				queue_redraw()
			get_viewport().set_input_as_handled()
			return
		if kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_SPACE:
			if not eq.is_empty():
				var rid2 := eq[clampi(_selected_idx, 0, eq.size() - 1)]
				ValleyPocketUiTheme.play_sfx("confirm", self)
				close_wheel(true)
				reaction_triggered.emit(rid2)
			get_viewport().set_input_as_handled()
			return


func _draw() -> void:
	if not is_open and not IsleMotionScript.is_closing(self):
		return
	if _slot_rects.is_empty() or _layout_vp_size != size:
		_compute_layout()
	if _slot_rects.is_empty():
		return
	var f := M.get_body_font()
	if f == null:
		return
	var reduced := IsleMotionScript.is_reduced_motion()
	var alpha_f := 1.0 if reduced else clampf(_open_t / 0.78, 0.0, 1.0)
	if _hover_pop.size() != PAGE_SIZE:
		_reset_hover_pop()
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var eq := _equipped_list()
	var pages := get_page_count()
	var active_i := clampi(_hover_idx if _hover_idx >= 0 else _selected_idx, 0, maxi(0, eq.size() - 1))

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.18, 0.16, 0.14, 0.30 * alpha_f), true)
	var track_w := 18.0 if is_desk else 15.0
	var cur_rad := _ring_radius
	if not reduced and _open_t < 0.999:
		var track_u := clampf(_open_t / 0.80, 0.0, 1.0)
		cur_rad = _ring_radius * lerpf(0.48, 1.0, IsleMotionScript.ease_out_toybox_pop(track_u))
	M.draw_pixel_ring(self, _center_pos, cur_rad, track_w, Color(0.92, 0.89, 0.82, 0.84 * alpha_f), Color(0.35, 0.33, 0.29, 0.70 * alpha_f))

	# 8 Radial Native 20x20 Multi-Color Reaction Keycaps (staggered starburst 0.42x -> 1.08x -> 1.0x + +6px spoke pop)
	# Drawn before hub chassis so tucked slots burst cleanly outward from behind the hub!
	for i in range(PAGE_SIZE):
		var ang := -PI * 0.5 + float(i) * TAU / float(PAGE_SIZE)
		var spoke := Vector2(cos(ang), sin(ang))
		var r_mult := 1.0
		if not reduced and _open_t < 0.999:
			var slot_u := clampf((_open_t - float(i) * 0.055) / 0.62, 0.0, 1.0)
			r_mult = lerpf(0.42, 1.0, IsleMotionScript.ease_out_toybox_pop(slot_u))
		var pop_px := 0.0 if reduced else (_hover_pop[i] * 6.0)
		var draw_dist := _ring_radius * r_mult + pop_px
		var sc_draw := Vector2(
			roundf(_center_pos.x + spoke.x * draw_dist),
			roundf(_center_pos.y + spoke.y * draw_dist)
		)
		var sr := Rect2(
			roundf(sc_draw.x - _slot_radius),
			roundf(sc_draw.y - _slot_radius),
			roundf(_slot_radius * 2.0),
			roundf(_slot_radius * 2.0)
		)
		if i >= eq.size():
			M.draw_slot_keytile(self, sr, false, false, false, false)
			continue
		var rid := eq[i]
		var rdef: Dictionary = db.get_reaction_def(rid) if db != null else {"icon": "sparkle", "name": rid}
		var sk := "slot_%d" % i
		var is_hov := (i == _hover_idx) or _kstate.is_hovered(sk)
		var is_prs := _kstate.is_pressed(sk)
		var is_sel_r := (i == active_i)
		var face := M.draw_keycap(self, sr, "mint" if (is_hov or is_sel_r) else "normal", is_prs, is_hov)
		if is_hov or is_sel_r:
			M.draw_focus_brackets(self, sr, 0.0, M.COL_HOT)
		var ic := M.get_duotone_icon(String(rdef.get("icon", "sparkle")), 24)
		if ic != null:
			draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - 24.0) * 0.5), roundf(face.position.y + (face.size.y - 24.0) * 0.5)))

	# Central Hub Chassis (drawn AFTER slots so starburst emerges cleanly, BEFORE pointer so pointer is NEVER occluded!)
	M.draw_chassis(self, _hub_rect, true, M.COL_SHELL)
	var lcd_r := Rect2(_hub_rect.position.x + 6.0, _close_rect.end.y + 4.0, _hub_rect.size.x - 12.0, maxf(24.0, _cta_rect.position.y - (_close_rect.end.y + 8.0)))
	M.draw_lcd_screen(self, lcd_r, false, true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	var title_s := "表情动作"
	if active_i < eq.size() and db != null:
		var rdef_h: Dictionary = db.get_reaction_def(eq[active_i])
		title_s = String(rdef_h.get("name", eq[active_i]))
	var hdr_lbl := ("表情 %d/%d" % [_page + 1, pages]) if pages > 1 else "表情轮盘"
	M.draw_text(self, f, Vector2(_hub_rect.position.x + 8.0, M.text_baseline_y(_close_rect.position.y, _close_rect.size.y, 12)), M.fit_text_px(hdr_lbl, _close_rect.position.x - _hub_rect.position.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(lcd_r.position.x + 4.0, M.text_baseline_y(lcd_r.position.y, lcd_r.size.y, 12)), M.fit_text_px(title_s, lcd_r.size.x - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, lcd_r.size.x - 8.0, 12, M.COL_SCREEN_INK)
	if _prev_rect.has_area():
		M.draw_icon_keycap(self, _prev_rect, "chevron_left", "", "normal", _kstate.is_pressed("prev"), _kstate.is_hovered("prev"))
	if _next_rect.has_area():
		M.draw_icon_keycap(self, _next_rect, "chevron_right", "", "normal", _kstate.is_pressed("next"), _kstate.is_hovered("next"))
	M.draw_icon_keycap(self, _cta_rect, "sparkle", "释放" if (pages > 1 or not is_desk) else "释放表情", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))

	# Unoccluded Coral diamond pointer rendered cleanly in the channel between hub & active slot!
	if active_i >= 0 and active_i < mini(eq.size(), _slot_centers.size()):
		var dir_p := (_slot_centers[active_i] - _center_pos).normalized()
		var ptr_r_mult := 1.0
		if not reduced and _open_t < 0.999:
			var ptr_u := clampf((_open_t - float(active_i) * 0.055) / 0.62, 0.0, 1.0)
			ptr_r_mult = lerpf(0.42, 1.0, IsleMotionScript.ease_out_toybox_pop(ptr_u))
		var ptr_pop := 0.0 if reduced else (_hover_pop[active_i] * 4.0)
		var ptr_dist := _ring_radius * ptr_r_mult - _slot_radius - 6.0 + ptr_pop
		if ptr_dist > 18.0:
			M.draw_pixel_pointer(self, _center_pos, dir_p, ptr_dist, M.COL_HOT, M.COL_LINE)
