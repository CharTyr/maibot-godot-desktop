extends Control
class_name IsleDialogueBox
## MaiBot Millennium (千禧) Hardware Dialogue Terminal:
## - Molded beige plastic floating chassis w/ cooling vent louvers and recessed dot-matrix LCD
## - Overlapping mechanical Speaker Nameplate keycap tinted with NPC signature color + green talk LED
## - Crisp integer pixel typewriter reveal (up to 4 wrapped lines) + page progress indicator + bouncing Coral cursor
## - Right-floating Millennium branching Choice Console with viewport-clamped dynamic width & Mint active selection.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

signal dialogue_finished(choice_id: String)

var db: IsleContentDBScript
var is_open: bool = false
var _pages: Array = []
var _page_idx: int = 0
var _full_text: String = ""
var _tokens: Array[Dictionary] = []
var _shown_chars: float = 0.0
var _text_done: bool = false
var _choices: Array = [] # [{id, label}]
var _choice_idx: int = 0
var _speaker_name: String = ""
var _menu_mode: bool = false
var _menu_title: String = ""
var _menu_close_rect: Rect2 = Rect2()
var _nameplate_bg: Color = Color("#7D513B")
var _nameplate_fg: Color = Color("#FAF8F0")
var _on_complete: Callable = Callable()
var _bob_t: float = 0.0
var _choice_pop_t: float = 1.0
var _choice_pop_started: bool = false
var _box_rect: Rect2 = Rect2()
var _choices_panel_rect: Rect2 = Rect2()
var _choice_rects: Array[Rect2] = []
var _choice_vis_indices: Array[int] = []
var _choice_scroll: int = 0
var _choice_vis_cap: int = 6
var _scroll_up_rect: Rect2 = Rect2()
var _scroll_dn_rect: Rect2 = Rect2()
var _pan_accum: float = 0.0
var _is_compact: bool = false
var _ui_tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()
var _last_bob_px: int = -999
var _last_nudge_px: int = -999
var _cached_wrap_key: String = ""
var _cached_rich_lines: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(func() -> void:
		if is_open:
			_cached_wrap_key = ""
			compute_choice_layout()
			queue_redraw()
	)


func setup(p_db: IsleContentDBScript) -> void:
	db = p_db


func open_pages(pages: Array, on_complete: Callable = Callable()) -> void:
	if pages.is_empty():
		return
	_pages = pages.duplicate(true)
	_page_idx = 0
	_on_complete = on_complete
	is_open = true
	visible = true
	_kstate.reset(self)
	_load_current_page()
	IsleMotionScript.animate_modal_open(self, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)


func close_dialogue(choice_id: String = "") -> void:
	if not is_open:
		return
	is_open = false
	set_process(false)
	IsleMotionScript.cancel_motion(self, true)
	_kstate.reset(self)
	_pages.clear()
	_choices.clear()
	_choice_rects.clear()
	_choice_vis_indices.clear()
	_choice_scroll = 0
	_cached_wrap_key = ""
	_cached_rich_lines.clear()
	var cb := _on_complete
	_on_complete = Callable()
	visible = false
	scale = Vector2.ONE
	modulate.a = 1.0
	dialogue_finished.emit(choice_id)
	if cb.is_valid():
		cb.call(choice_id)


func _load_current_page() -> void:
	if _page_idx >= _pages.size():
		close_dialogue("")
		return
	var pg: Dictionary = _pages[_page_idx] as Dictionary
	_menu_mode = bool(pg.get("menu_mode", false))
	_menu_title = String(pg.get("title", "")) if _menu_mode else ""
	_menu_close_rect = Rect2()
	var sid := String(pg.get("speaker_id", "steward_mai"))
	if _menu_mode:
		_speaker_name = ""
	elif db != null and not db.get_npc(sid).is_empty():
		var nd := db.get_npc(sid)
		_speaker_name = String(nd.get("name", sid))
		_nameplate_bg = Color.html(String(nd.get("nameplate_bg", "#7D513B")))
		_nameplate_fg = Color.html(String(nd.get("nameplate_fg", "#FAF8F0")))
	else:
		_speaker_name = String(pg.get("speaker_name", sid))
		_nameplate_bg = Color("#7D513B")
		_nameplate_fg = Color("#FAF8F0")
	_full_text = "" if _menu_mode else String(pg.get("text", ""))
	_tokens = M.tokenize_rich_text(_full_text)
	# Wrapping omits newlines and leading spaces. Keep their time in the reveal sequence.
	for i in _tokens.size():
		_tokens[i]["reveal_index"] = i
	_shown_chars = float(_tokens.size()) if _menu_mode else 0.0
	_text_done = _menu_mode or _tokens.is_empty()
	_choices = (pg.get("choices", []) as Array).duplicate(true)
	_choice_idx = 0
	_choice_scroll = 0
	_pan_accum = 0.0
	_choice_pop_started = _text_done and not _choices.is_empty()
	_choice_pop_t = 1.0 if (DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion()) else 0.0
	_cached_wrap_key = ""
	_cached_rich_lines.clear()
	_last_bob_px = -999
	_last_nudge_px = -999
	_kstate.reset(self)
	set_process(DisplayServer.get_name() != "headless" and not (_text_done and IsleMotionScript.is_reduced_motion()))
	compute_choice_layout()
	queue_redraw()


func advance_or_select() -> void:
	if not is_open:
		return
	if not _text_done:
		_shown_chars = float(_tokens.size())
		_text_done = true
		compute_choice_layout()
		queue_redraw()
		return
	if not _choices.is_empty():
		var cid := String((_choices[_choice_idx] as Dictionary).get("id", ""))
		ValleyPocketUiTheme.play_sfx("confirm", self)
		close_dialogue(cid)
		return
	ValleyPocketUiTheme.play_sfx("press", self)
	_page_idx += 1
	if _page_idx >= _pages.size():
		close_dialogue("")
	else:
		_load_current_page()


func finish_reveal_immediately() -> void:
	_shown_chars = float(_tokens.size())
	_text_done = true
	compute_choice_layout()
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open or not visible:
		set_process(false)
		return
	_bob_t += delta
	var dirty := false
	if not _text_done:
		var prev_i := int(_shown_chars)
		_shown_chars = minf(float(_tokens.size()), _shown_chars + delta * 34.0)
		var cur_i := int(_shown_chars)
		if cur_i > prev_i:
			dirty = true
			if (cur_i % 3 == 0):
				ValleyPocketUiTheme.play_sfx("blip", self)
		if cur_i >= _tokens.size():
			_text_done = true
			compute_choice_layout()
			dirty = true
	if _text_done and IsleMotionScript.is_reduced_motion():
		_choice_pop_started = not _choices.is_empty()
		_choice_pop_t = 1.0
		_last_bob_px = 0
		_last_nudge_px = 0
		if dirty:
			compute_choice_layout()
			queue_redraw()
		set_process(false)
		return
	if _text_done and not _choices.is_empty():
		if not _choice_pop_started:
			_choice_pop_started = true
			_choice_pop_t = 1.0 if DisplayServer.get_name() == "headless" else 0.0
			dirty = true
		elif _choice_pop_t < 1.0:
			_choice_pop_t = minf(1.0, _choice_pop_t + delta / 0.150)
			dirty = true
		var cur_nudge := int(roundf(sin(_bob_t * TAU * 3.0) * 1.0))
		if cur_nudge != _last_nudge_px:
			_last_nudge_px = cur_nudge
			dirty = true
	elif _text_done and _choices.is_empty():
		var cur_bob := int(roundf(sin(_bob_t * TAU * 2.8) * 2.0))
		if cur_bob != _last_bob_px:
			_last_bob_px = cur_bob
			dirty = true
	if dirty:
		queue_redraw()


func compute_choice_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_hi_raw := (vs.x >= 960.0 and vs.y >= 600.0)
	var bw := 748.0 if is_hi_raw else (minf(vs.x - 32.0, 588.0) if is_desk else (564.0 if _ui_tier == M.TIER_WIDE_SHORT else minf(vs.x - 16.0, 508.0)))
	var bh := 156.0 if is_hi_raw else (108.0 if is_desk else 98.0)
	var bx := roundf((vs.x - bw) * 0.5)
	var by := roundf(vs.y - bh - (24.0 if is_hi_raw else (14.0 if is_desk else 10.0)))
	_box_rect = Rect2(bx, by, bw, bh)
	_choice_rects.clear()
	_choice_vis_indices.clear()
	_choices_panel_rect = Rect2()
	_scroll_up_rect = Rect2()
	_scroll_dn_rect = Rect2()
	_menu_close_rect = Rect2()
	if _menu_mode:
		_box_rect = Rect2()
		if _choices.is_empty():
			return
		var max_lbl_m := maxf(128.0, M.measure_text_px(_menu_title, 12) + 56.0)
		for c_m in _choices:
			max_lbl_m = maxf(max_lbl_m, M.measure_text_px(String((c_m as Dictionary).get("label", "")), 12) + 46.0)
		var mw := clampf(roundf(max_lbl_m + 24.0), 220.0 if not is_hi_raw else 260.0, minf(vs.x - 24.0, 320.0 if not is_hi_raw else 360.0))
		var hdr_m := 34.0 if not is_hi_raw else 38.0
		var pad_m := 10.0 if not is_hi_raw else 12.0
		var max_avail_m := maxf(96.0, vs.y - 24.0 - hdr_m - pad_m * 2.0)
		var min_rh_m := float(M.H_KEY_SM) + 4.0
		var pref_rh_m := 34.0 if is_hi_raw else (30.0 if is_desk else 28.0)
		var raw_cap_m := maxi(2, int(floorf(max_avail_m / min_rh_m)))
		var scr_m := _choices.size() > raw_cap_m
		var bp_m := 14.0 if scr_m else 0.0
		_choice_vis_cap = clampi(int(floorf((max_avail_m - bp_m * 2.0) / min_rh_m)), 2, _choices.size()) if scr_m else _choices.size()
		_ensure_choice_idx_visible()
		var rh_m := clampf(floorf((max_avail_m - bp_m * 2.0) / float(maxi(1, _choice_vis_cap))), min_rh_m, pref_rh_m)
		var mh := hdr_m + 8.0 + float(_choice_vis_cap) * rh_m + pad_m * 2.0 + bp_m * 2.0
		var mx := roundf((vs.x - mw) * 0.5)
		var my := roundf((vs.y - mh) * 0.5)
		_choices_panel_rect = Rect2(mx, my, mw, mh)
		var csz_m := 24.0 if not is_hi_raw else 26.0
		_menu_close_rect = Rect2(roundf(mx + mw - pad_m - csz_m), roundf(my + (hdr_m - csz_m) * 0.5 + 2.0), csz_m, csz_m)
		var list_y0 := my + hdr_m + 8.0 + pad_m
		if scr_m:
			_scroll_up_rect = Rect2(mx + pad_m, list_y0, mw - pad_m * 2.0, bp_m)
			_scroll_dn_rect = Rect2(mx + pad_m, my + mh - pad_m - bp_m, mw - pad_m * 2.0, bp_m)
		for vi in range(_choice_vis_cap):
			var g_i := _choice_scroll + vi
			if g_i >= _choices.size():
				break
			_choice_rects.append(Rect2(mx + pad_m, list_y0 + bp_m + float(vi) * rh_m, mw - pad_m * 2.0, rh_m - 4.0))
			_choice_vis_indices.append(g_i)
		return
	if not _text_done or _choices.is_empty():
		return
	var max_lbl_w := 120.0
	for c_v in _choices:
		max_lbl_w = maxf(max_lbl_w, M.measure_text_px(String((c_v as Dictionary).get("label", "")), 12))
	var cw := clampf(roundf(max_lbl_w + 46.0), 172.0 if not is_hi_raw else 210.0, minf(bw * 0.62, 284.0 if not is_hi_raw else 340.0))
	var max_avail_ch := maxf(96.0, by - 16.0)
	var min_row_h := float(M.H_KEY_SM) + 4.0
	var pref_row_h := 34.0 if is_hi_raw else (30.0 if is_desk else 28.0)
	var raw_cap := maxi(2, int(floorf((max_avail_ch - 16.0) / min_row_h)))
	var scrolling := _choices.size() > raw_cap
	var bar_pad := 14.0 if scrolling else 0.0
	_choice_vis_cap = clampi(int(floorf((max_avail_ch - 16.0 - bar_pad * 2.0) / min_row_h)), 2, _choices.size()) if scrolling else _choices.size()
	_ensure_choice_idx_visible()
	var row_h := clampf(floorf((max_avail_ch - 16.0 - bar_pad * 2.0) / float(maxi(1, _choice_vis_cap))), min_row_h, pref_row_h)
	var ch := float(_choice_vis_cap) * row_h + 16.0 + bar_pad * 2.0
	var pop_k := 1.0 if (DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion()) else IsleMotionScript.ease_out_ui(_choice_pop_t)
	var pop_dy := roundf((1.0 - pop_k) * 6.0)
	var cx := roundf(bx + bw - cw - 6.0)
	var cy := maxf(8.0, roundf(by - ch - 8.0 + pop_dy))
	_choices_panel_rect = Rect2(cx, cy, cw, ch)
	if scrolling:
		_scroll_up_rect = Rect2(cx + 8.0, cy + 4.0, cw - 16.0, bar_pad)
		_scroll_dn_rect = Rect2(cx + 8.0, cy + ch - 4.0 - bar_pad, cw - 16.0, bar_pad)
	for vi in range(_choice_vis_cap):
		var g_i := _choice_scroll + vi
		if g_i >= _choices.size():
			break
		_choice_rects.append(Rect2(cx + 8.0, cy + 8.0 + bar_pad + float(vi) * row_h, cw - 16.0, row_h - 4.0))
		_choice_vis_indices.append(g_i)


func _ensure_choice_idx_visible() -> void:
	if _choices.size() <= _choice_vis_cap:
		_choice_scroll = 0
		return
	if _choice_idx < _choice_scroll:
		_choice_scroll = _choice_idx
	elif _choice_idx >= _choice_scroll + _choice_vis_cap:
		_choice_scroll = _choice_idx - _choice_vis_cap + 1
	_choice_scroll = clampi(_choice_scroll, 0, maxi(0, _choices.size() - _choice_vis_cap))


func _scroll_choices_by(delta_rows: int) -> bool:
	if not _text_done or _choices.size() <= _choice_vis_cap or delta_rows == 0:
		return false
	var max_sc := maxi(0, _choices.size() - _choice_vis_cap)
	var next_sc := clampi(_choice_scroll + delta_rows, 0, max_sc)
	if next_sc == _choice_scroll:
		return false
	_choice_scroll = next_sc
	_choice_idx = clampi(_choice_idx, _choice_scroll, _choice_scroll + _choice_vis_cap - 1)
	compute_choice_layout()
	ValleyPocketUiTheme.play_sfx("select", self)
	queue_redraw()
	return true


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	if _menu_mode and _menu_close_rect.has_area():
		hits["menu_close"] = _menu_close_rect
	if _text_done and not _choices.is_empty():
		for i in range(_choice_rects.size()):
			hits["choice_%d" % _choice_vis_indices[i]] = _choice_rects[i]
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventPanGesture and _text_done and _choices.size() > _choice_vis_cap:
		var pg := event as InputEventPanGesture
		_pan_accum += pg.delta.y
		if absf(_pan_accum) >= 0.65:
			var steps: int = int(_pan_accum / 0.65)
			_pan_accum -= float(steps) * 0.65
			_scroll_choices_by(steps)
		accept_event()
		return
	if event is InputEventMouseMotion:
		var mp: Vector2 = (event as InputEventMouseMotion).position
		if _text_done and not _choices.is_empty():
			for i in range(_choice_rects.size()):
				var g_idx: int = _choice_vis_indices[i]
				if _choice_rects[i].has_point(mp) and _choice_idx != g_idx:
					_choice_idx = g_idx
					ValleyPocketUiTheme.play_sfx("select", self)
					queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and _scroll_choices_by(-1):
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and _scroll_choices_by(1):
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and _menu_mode:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_dialogue("")
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if _menu_mode:
				if (_menu_close_rect.has_area() and _menu_close_rect.has_point(mb.position)) or not _choices_panel_rect.has_point(mb.position):
					ValleyPocketUiTheme.play_sfx("close", self)
					close_dialogue("")
					accept_event()
					return
			if _text_done and not _choices.is_empty():
				if _scroll_up_rect.has_area() and _scroll_up_rect.has_point(mb.position):
					_scroll_choices_by(-1)
					accept_event()
					return
				if _scroll_dn_rect.has_area() and _scroll_dn_rect.has_point(mb.position):
					_scroll_choices_by(1)
					accept_event()
					return
				for i in range(_choice_rects.size()):
					if _choice_rects[i].has_point(mb.position):
						_choice_idx = _choice_vis_indices[i]
						advance_or_select()
						accept_event()
						return
				# Consume clicks outside choice rows when branching choices are active so stray clicks never pick option 0!
				accept_event()
				return
			advance_or_select()
			accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc: int = (event as InputEventKey).keycode
		if _menu_mode and kc == KEY_ESCAPE:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_dialogue("")
			get_viewport().set_input_as_handled()
			return
		if _text_done and not _choices.is_empty():
			if kc == KEY_UP or kc == KEY_W:
				_choice_idx = posmod(_choice_idx - 1, _choices.size())
				_ensure_choice_idx_visible()
				compute_choice_layout()
				ValleyPocketUiTheme.play_sfx("select", self)
				queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if kc == KEY_DOWN or kc == KEY_S:
				_choice_idx = posmod(_choice_idx + 1, _choices.size())
				_ensure_choice_idx_visible()
				compute_choice_layout()
				ValleyPocketUiTheme.play_sfx("select", self)
				queue_redraw()
				get_viewport().set_input_as_handled()
				return
		if kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_SPACE or kc == KEY_E:
			advance_or_select()
			get_viewport().set_input_as_handled()


func _visible_line(line: Array) -> Array:
	if line.is_empty() or _text_done:
		return line
	var count := int(_shown_chars) - int(line[0].reveal_index)
	if count <= 0:
		return []
	return line if count >= line.size() else line.slice(0, count)


func _draw() -> void:
	if not is_open:
		return
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	compute_choice_layout()
	_is_compact = (_ui_tier != M.TIER_DESKTOP)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_hi_raw := (vs.x >= 960.0 and vs.y >= 600.0)
	var bx := _box_rect.position.x
	var by := _box_rect.position.y
	var bw := _box_rect.size.x
	var bh := _box_rect.size.y

	var f := M.get_body_font()
	if f == null:
		return

	if _menu_mode:
		draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
		if _choices_panel_rect.has_area():
			M.draw_chassis(self, _choices_panel_rect, true, M.COL_PANEL)
			var pad_m := 10.0 if not is_hi_raw else 12.0
			var hdr_m := 34.0 if not is_hi_raw else 38.0
			var hx_m := roundf(_choices_panel_rect.position.x + pad_m)
			var hy_m := roundf(_choices_panel_rect.position.y + 2.0)
			var ew_m := M.draw_rainbow_emblem(self, Vector2(hx_m, roundf(hy_m + (hdr_m - 12.0) * 0.5)), 10.0)
			var title_max_m := maxf(40.0, _menu_close_rect.position.x - (hx_m + ew_m + 7.0) - 6.0)
			M.draw_text(self, f, Vector2(hx_m + ew_m + 7.0, M.text_baseline_y(hy_m, hdr_m, 12)), M.fit_text_px(_menu_title, title_max_m, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
			M.draw_icon_keycap(self, _menu_close_rect, "close", "", "normal", _kstate.is_pressed("menu_close"), _kstate.is_hovered("menu_close"))
			M.draw_engraved_groove(self, _choices_panel_rect.position.x + pad_m, roundf(_choices_panel_rect.position.y + hdr_m + 2.0), _choices_panel_rect.size.x - pad_m * 2.0)
			if _scroll_up_rect.has_area() and _scroll_dn_rect.has_area():
				var can_up := _choice_scroll > 0
				var can_dn := (_choice_scroll + _choice_vis_cap) < _choices.size()
				var mid_x := roundf(_choices_panel_rect.position.x + _choices_panel_rect.size.x * 0.5)
				var up_col := M.COL_INK_DEEP if can_up else M.COL_SCREEN_DIM
				var dn_col := M.COL_INK_DEEP if can_dn else M.COL_SCREEN_DIM
				var uy := roundf(_scroll_up_rect.position.y + 4.0)
				draw_rect(Rect2(mid_x - 1.0, uy, 2.0, 2.0), up_col, true)
				draw_rect(Rect2(mid_x - 3.0, uy + 2.0, 6.0, 2.0), up_col, true)
				draw_rect(Rect2(mid_x - 5.0, uy + 4.0, 10.0, 2.0), up_col, true)
				var dy_s := roundf(_scroll_dn_rect.position.y + 3.0)
				draw_rect(Rect2(mid_x - 5.0, dy_s, 10.0, 2.0), dn_col, true)
				draw_rect(Rect2(mid_x - 3.0, dy_s + 2.0, 6.0, 2.0), dn_col, true)
				draw_rect(Rect2(mid_x - 1.0, dy_s + 4.0, 2.0, 2.0), dn_col, true)
			for vi in range(_choice_rects.size()):
				var g_i := _choice_vis_indices[vi]
				if g_i >= _choices.size():
					break
				var cd: Dictionary = _choices[g_i] as Dictionary
				var rr := _choice_rects[vi]
				var ck := "choice_%d" % g_i
				var sel := (g_i == _choice_idx)
				var is_hov := _kstate.is_hovered(ck)
				var is_prs := _kstate.is_pressed(ck)
				var face := M.draw_keycap(self, rr, "mint" if sel else "normal", is_prs, is_hov or sel)
				if sel:
					var nudge := 0.0 if IsleMotionScript.is_reduced_motion() else roundf(sin(_bob_t * TAU * 3.0) * 1.0)
					var ax := roundf(face.position.x + 6.0 + nudge)
					var ay := roundf(face.position.y + (face.size.y - 8.0) * 0.5)
					draw_rect(Rect2(ax, ay, 2.0, 8.0), M.COL_HOT, true)
					draw_rect(Rect2(ax + 2.0, ay + 2.0, 2.0, 4.0), M.COL_HOT, true)
					draw_rect(Rect2(ax + 4.0, ay + 3.0, 2.0, 2.0), M.COL_HOT, true)
				var lbl := String(cd.get("label", ""))
				var ly := M.text_baseline_y(face.position.y, face.size.y, 12)
				M.draw_text(self, f, Vector2(roundf(face.position.x + 18.0), ly), M.fit_text_px(lbl, face.size.x - 24.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
		return

	# Molded Beige Plastic Dialogue Console Chassis
	M.draw_chassis(self, _box_rect, true, M.COL_PANEL)

	# Top-right cooling vent louvers on console bezel
	if is_hi_raw or is_desk:
		M.draw_vent_louvers(self, bx + bw - 12.0, by + 6.0, 5 if not is_hi_raw else 6, 7.0 if not is_hi_raw else 10.0)

	# Deeply Recessed Dot-Matrix LCD Speech Screen
	var lcd_pad_x := 14.0 if is_hi_raw else 10.0
	var lcd_top := 22.0 if is_hi_raw else 16.0
	var lcd_bot := 12.0 if is_hi_raw else 9.0
	var lcd_r := Rect2(bx + lcd_pad_x, by + lcd_top, bw - lcd_pad_x * 2.0, bh - lcd_top - lcd_bot)
	M.draw_lcd_screen(self, lcd_r, false, true)

	# Overlapping Pixel-Rounded Mechanical Nameplate Pill w/ active green LED
	if not _speaker_name.is_empty():
		var np_h := 28.0 if is_hi_raw else 23.0
		var np_pad := 14.0 if is_hi_raw else 11.0
		var name_w := M.measure_text_px(_speaker_name, 12)
		var np_w := roundf(maxf(72.0, name_w + np_pad * 2.0 + 14.0))
		var np_r := Rect2(bx + (20.0 if is_hi_raw else 14.0), by - (14.0 if is_hi_raw else 11.0), np_w, np_h)
		var np_rim := _nameplate_bg.darkened(0.45).lerp(M.COL_LINE, 0.4)
		M._draw_round_box(self, Rect2(np_r.position.x, np_r.position.y + 2.0, np_w, np_h), _nameplate_bg.darkened(0.28), np_rim, 1, 9)
		M._draw_round_box(self, np_r, _nameplate_bg, np_rim, 1, 9)
		draw_rect(Rect2(np_r.position.x + 3.0, np_r.position.y + 1.0, np_w - 6.0, 1.0), _nameplate_bg.lightened(0.26), true)
		M.draw_led(self, Vector2(np_r.position.x + 8.0, roundf(np_r.position.y + (np_h - 6.0) * 0.5)), true)
		var ny := M.text_baseline_y(np_r.position.y, np_h, 12)
		M.draw_text(self, f, Vector2(roundf(np_r.position.x + 19.0), ny), _speaker_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, _nameplate_fg)

	# Dialogue text inside recessed LCD (cached rich wrap avoids per-frame HarfBuzz shaping!)
	var fsz := 24 if is_hi_raw else 12
	var pad_x := 16.0 if is_hi_raw else 12.0
	var pad_top := 14.0 if is_hi_raw else 9.0
	var line_h := 34.0 if is_hi_raw else (19.0 if is_desk else 18.0)
	var max_lines := 3 if is_hi_raw else 4
	var max_w := lcd_r.size.x - pad_x * 2.0 - 22.0
	var wrap_k := "%d|%d|%d" % [_page_idx, int(max_w), fsz]
	if wrap_k != _cached_wrap_key:
		_cached_wrap_key = wrap_k
		_cached_rich_lines = M.wrap_rich_tokens(_tokens, max_w, fsz)
	var use_f := M.get_bold_font() if fsz >= 24 else f
	for i in range(mini(_cached_rich_lines.size(), max_lines)):
		var line := _visible_line(_cached_rich_lines[i])
		if line.is_empty():
			continue
		var ty := roundf(lcd_r.position.y + pad_top + float(i) * line_h + use_f.get_ascent(fsz))
		M.draw_rich_text_line(self, use_f, Vector2(roundf(lcd_r.position.x + pad_x), ty), line, fsz, M.COL_SCREEN_INK)

	# Page counter & bouncing Coral continuation pixel triangle
	if _pages.size() > 1:
		var pg_s := "%d/%d" % [_page_idx + 1, _pages.size()]
		var pg_x := lcd_r.end.x - (50.0 if (_text_done and _choices.is_empty()) else 32.0)
		M.draw_text(self, f, Vector2(pg_x, lcd_r.end.y - 6.0), pg_s, HORIZONTAL_ALIGNMENT_RIGHT, 28.0, 12, M.COL_SCREEN_DIM)

	if _text_done and _choices.is_empty():
		var bob := 0.0 if IsleMotionScript.is_reduced_motion() else roundf(sin(_bob_t * TAU * 2.8) * 2.0)
		var tx := roundf(lcd_r.end.x - 18.0)
		var ty := roundf(lcd_r.end.y - 13.0 + bob)
		draw_rect(Rect2(tx - 1.0, ty - 1.0, 12.0, 3.0), M.COL_LINE, true)
		draw_rect(Rect2(tx + 1.0, ty + 2.0, 8.0, 2.0), M.COL_LINE, true)
		draw_rect(Rect2(tx + 3.0, ty + 4.0, 4.0, 2.0), M.COL_LINE, true)
		draw_rect(Rect2(tx, ty, 10.0, 2.0), M.COL_HOT, true)
		draw_rect(Rect2(tx + 2.0, ty + 2.0, 6.0, 2.0), M.COL_HOT, true)
		draw_rect(Rect2(tx + 4.0, ty + 4.0, 2.0, 2.0), M.COL_HOT, true)

	# Right-floating Millennium Branching Choice Pills (uses unified compute_choice_layout rects!)
	if _text_done and not _choices.is_empty() and _choices_panel_rect.has_area():
		M.draw_chassis(self, _choices_panel_rect, true, M.COL_PANEL)
		if _scroll_up_rect.has_area() and _scroll_dn_rect.has_area():
			var can_up := _choice_scroll > 0
			var can_dn := (_choice_scroll + _choice_vis_cap) < _choices.size()
			var mid_x := roundf(_choices_panel_rect.position.x + _choices_panel_rect.size.x * 0.5)
			var up_col := M.COL_INK_DEEP if can_up else M.COL_SCREEN_DIM
			var dn_col := M.COL_INK_DEEP if can_dn else M.COL_SCREEN_DIM
			var uy := roundf(_scroll_up_rect.position.y + 4.0)
			draw_rect(Rect2(mid_x - 1.0, uy, 2.0, 2.0), up_col, true)
			draw_rect(Rect2(mid_x - 3.0, uy + 2.0, 6.0, 2.0), up_col, true)
			draw_rect(Rect2(mid_x - 5.0, uy + 4.0, 10.0, 2.0), up_col, true)
			var dy := roundf(_scroll_dn_rect.position.y + 3.0)
			draw_rect(Rect2(mid_x - 5.0, dy, 10.0, 2.0), dn_col, true)
			draw_rect(Rect2(mid_x - 3.0, dy + 2.0, 6.0, 2.0), dn_col, true)
			draw_rect(Rect2(mid_x - 1.0, dy + 4.0, 2.0, 2.0), dn_col, true)
		for vi in range(_choice_rects.size()):
			var g_i := _choice_vis_indices[vi]
			if g_i >= _choices.size():
				break
			var cd: Dictionary = _choices[g_i] as Dictionary
			var rr := _choice_rects[vi]
			var ck := "choice_%d" % g_i
			var sel := (g_i == _choice_idx)
			var is_hov := _kstate.is_hovered(ck)
			var is_prs := _kstate.is_pressed(ck)
			var face := M.draw_keycap(self, rr, "mint" if sel else "normal", is_prs, is_hov or sel)
			if sel:
				var nudge := 0.0 if IsleMotionScript.is_reduced_motion() else roundf(sin(_bob_t * TAU * 3.0) * 1.0)
				var ax := roundf(face.position.x + 6.0 + nudge)
				var ay := roundf(face.position.y + (face.size.y - 8.0) * 0.5)
				draw_rect(Rect2(ax, ay, 2.0, 8.0), M.COL_HOT, true)
				draw_rect(Rect2(ax + 2.0, ay + 2.0, 2.0, 4.0), M.COL_HOT, true)
				draw_rect(Rect2(ax + 4.0, ay + 3.0, 2.0, 2.0), M.COL_HOT, true)
			var lbl := String(cd.get("label", ""))
			var ly := M.text_baseline_y(face.position.y, face.size.y, 12)
			M.draw_text(self, f, Vector2(roundf(face.position.x + 18.0), ly), M.fit_text_px(lbl, face.size.x - 24.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)


func _wrap_text(_f: Font, txt: String, fsz: int, max_w: float) -> Array[String]:
	var out: Array[String] = []
	for ln in M.wrap_text_px(txt, max_w, fsz):
		out.append(ln)
	return out
