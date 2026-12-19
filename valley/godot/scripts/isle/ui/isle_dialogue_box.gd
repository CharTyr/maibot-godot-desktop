extends Control
class_name IsleDialogueBox
## MaiBot Millennium (千禧) Hardware Dialogue Terminal:
## - Molded beige plastic floating chassis w/ 6px drop shadow, cooling vent louvers, and recessed dot-matrix LCD
## - Overlapping mechanical Speaker Nameplate keycap tinted with NPC signature color + green talk LED
## - 24px (1320) / 12px (540) typewriter text reveal + bouncing Coral indicator
## - Right-floating Millennium branching Choice Console with mechanical keycaps (Mint active selection).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

signal dialogue_finished(choice_id: String)

var db: IsleContentDBScript
var is_open: bool = false
var _pages: Array = []
var _page_idx: int = 0
var _full_text: String = ""
var _shown_chars: float = 0.0
var _text_done: bool = false
var _choices: Array = [] # [{id, label}]
var _choice_idx: int = 0
var _speaker_name: String = ""
var _nameplate_bg: Color = Color("#7D513B")
var _nameplate_fg: Color = Color("#FAF8F0")
var _on_complete: Callable = Callable()
var _bob_t: float = 0.0
var _choice_pop_t: float = 1.0
var _choice_pop_started: bool = false
var _box_rect: Rect2 = Rect2()
var _choice_rects: Array[Rect2] = []
var _is_compact: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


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
	IsleMotionScript.animate_modal_open(self, 0.150)


func close_dialogue(choice_id: String = "") -> void:
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	_pages.clear()
	_choices.clear()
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
	var sid := String(pg.get("speaker_id", "steward_mai"))
	if db != null and not db.get_npc(sid).is_empty():
		var nd := db.get_npc(sid)
		_speaker_name = String(nd.get("name", sid))
		_nameplate_bg = Color.html(String(nd.get("nameplate_bg", "#7D513B")))
		_nameplate_fg = Color.html(String(nd.get("nameplate_fg", "#FAF8F0")))
	else:
		_speaker_name = String(pg.get("speaker_name", sid))
		_nameplate_bg = Color("#7D513B")
		_nameplate_fg = Color("#FAF8F0")
	_full_text = String(pg.get("text", ""))
	_shown_chars = 0.0
	_text_done = _full_text.is_empty()
	_choices = (pg.get("choices", []) as Array).duplicate(true)
	_choice_idx = 0
	_choice_pop_started = _text_done and not _choices.is_empty()
	_choice_pop_t = 1.0 if DisplayServer.get_name() == "headless" else 0.0
	_kstate.reset(self)
	queue_redraw()


func advance_or_select() -> void:
	if not is_open:
		return
	if not _text_done:
		_shown_chars = float(_full_text.length())
		_text_done = true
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
	_shown_chars = float(_full_text.length())
	_text_done = true
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open:
		return
	_bob_t += delta
	if not _text_done:
		var prev_i := int(_shown_chars)
		_shown_chars = minf(float(_full_text.length()), _shown_chars + delta * 34.0)
		var cur_i := int(_shown_chars)
		if cur_i > prev_i and (cur_i % 3 == 0):
			ValleyPocketUiTheme.play_sfx("blip", self)
		if cur_i >= _full_text.length():
			_text_done = true
	if _text_done and not _choices.is_empty():
		if not _choice_pop_started:
			_choice_pop_started = true
			_choice_pop_t = 1.0 if DisplayServer.get_name() == "headless" else 0.0
		elif _choice_pop_t < 1.0:
			_choice_pop_t = minf(1.0, _choice_pop_t + delta / 0.150)
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	if _text_done and not _choices.is_empty():
		for i in range(_choice_rects.size()):
			hits["choice_%d" % i] = _choice_rects[i]
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var mp: Vector2 = (event as InputEventMouseMotion).position
		if _text_done and not _choices.is_empty():
			for i in range(_choice_rects.size()):
				if _choice_rects[i].has_point(mp) and _choice_idx != i:
					_choice_idx = i
					ValleyPocketUiTheme.play_sfx("select", self)
					queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if _text_done and not _choices.is_empty():
				for i in range(_choice_rects.size()):
					if _choice_rects[i].has_point(mb.position):
						_choice_idx = i
						advance_or_select()
						accept_event()
						return
			advance_or_select()
			accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc: int = (event as InputEventKey).keycode
		if _text_done and not _choices.is_empty():
			if kc == KEY_UP or kc == KEY_W:
				_choice_idx = posmod(_choice_idx - 1, _choices.size())
				queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if kc == KEY_DOWN or kc == KEY_S:
				_choice_idx = posmod(_choice_idx + 1, _choices.size())
				queue_redraw()
				get_viewport().set_input_as_handled()
				return
		if kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_SPACE or kc == KEY_E:
			advance_or_select()
			get_viewport().set_input_as_handled()


func _draw() -> void:
	if not is_open:
		return
	var vs := size
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var bw := 508.0 if _is_compact else 748.0
	var bh := 102.0 if _is_compact else 164.0
	var bx := roundf((vs.x - bw) * 0.5)
	var by := roundf(vs.y - bh - (12.0 if _is_compact else 28.0))
	_box_rect = Rect2(bx, by, bw, bh)

	# Molded Beige Plastic Dialogue Console Chassis
	M.draw_chassis(self, _box_rect, true, M.COL_PANEL)

	# Top-right cooling vent louvers + retro emblem on console bezel
	if not _is_compact:
		M.draw_vent_louvers(self, bx + bw - 14.0, by + 9.0, 6, 10.0)

	# Deeply Recessed Dot-Matrix LCD Speech Screen
	var lcd_pad_x := 10.0 if _is_compact else 16.0
	var lcd_top := 16.0 if _is_compact else 24.0
	var lcd_bot := 10.0 if _is_compact else 14.0
	var lcd_r := Rect2(bx + lcd_pad_x, by + lcd_top, bw - lcd_pad_x * 2.0, bh - lcd_top - lcd_bot)
	M.draw_lcd_screen(self, lcd_r, false, true)

	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return

	# Overlapping Pixel-Rounded Mechanical Nameplate Pill w/ active green LED
	if not _speaker_name.is_empty():
		var np_h := 24.0 if _is_compact else 30.0
		var np_pad := 12.0 if _is_compact else 16.0
		var name_w := M.measure_text_px(_speaker_name, 12)
		var np_w := roundf(maxf(74.0, name_w + np_pad * 2.0 + 14.0))
		var np_r := Rect2(bx + (14.0 if _is_compact else 24.0), by - (12.0 if _is_compact else 14.0), np_w, np_h)
		var np_rim := _nameplate_bg.darkened(0.45).lerp(M.COL_LINE, 0.4)
		M._draw_round_box(self, Rect2(np_r.position.x, np_r.position.y + 2.0, np_w, np_h), _nameplate_bg.darkened(0.28), np_rim, 1, 9)
		M._draw_round_box(self, np_r, _nameplate_bg, np_rim, 1, 9)
		draw_rect(Rect2(np_r.position.x + 3.0, np_r.position.y + 1.0, np_w - 6.0, 1.0), _nameplate_bg.lightened(0.26), true)
		M.draw_led(self, Vector2(np_r.position.x + 8.0, roundf(np_r.position.y + (np_h - 6.0) * 0.5)), true)
		var ny := M.text_baseline_y(np_r.position.y, np_h, 12)
		M.draw_text(self, f, Vector2(roundf(np_r.position.x + 20.0), ny), _speaker_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, _nameplate_fg)

	# Dialogue text inside recessed LCD (Chinese Kinsoku punctuation-safe wrap!)
	var fsz := 12 if _is_compact else 24
	var pad_x := 12.0 if _is_compact else 18.0
	var pad_top := 12.0 if _is_compact else 16.0
	var line_h := 20.0 if _is_compact else 34.0
	var max_w := lcd_r.size.x - pad_x * 2.0 - 20.0
	var shown_str := _full_text.substr(0, int(_shown_chars))
	var lines := M.wrap_text_px(shown_str, max_w, fsz)
	for i in range(mini(lines.size(), 3)):
		var ty := roundf(lcd_r.position.y + pad_top + float(i) * line_h + f.get_ascent(fsz))
		M.draw_text(self, f, Vector2(roundf(lcd_r.position.x + pad_x), ty), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, M.COL_SCREEN_INK)

	# Bouncing Coral continuation pixel triangle w/ crisp rim highlight
	if _text_done and _choices.is_empty():
		var bob := roundf(sin(_bob_t * TAU * 2.8) * 2.0)
		var tx := roundf(lcd_r.end.x - 20.0)
		var ty := roundf(lcd_r.end.y - 14.0 + bob)
		draw_rect(Rect2(tx - 1.0, ty - 1.0, 12.0, 3.0), M.COL_LINE, true)
		draw_rect(Rect2(tx + 1.0, ty + 2.0, 8.0, 2.0), M.COL_LINE, true)
		draw_rect(Rect2(tx + 3.0, ty + 4.0, 4.0, 2.0), M.COL_LINE, true)
		draw_rect(Rect2(tx, ty, 10.0, 2.0), M.COL_HOT, true)
		draw_rect(Rect2(tx + 2.0, ty + 2.0, 6.0, 2.0), M.COL_HOT, true)
		draw_rect(Rect2(tx + 4.0, ty + 4.0, 2.0, 2.0), M.COL_HOT, true)

	# Right-floating Millennium Branching Choice Pills w/ 150ms ease-out entrance & lifted Nintendo focus
	_choice_rects.clear()
	if _text_done and not _choices.is_empty():
		var pop_k := 1.0 if DisplayServer.get_name() == "headless" else IsleMotionScript.ease_out_ui(_choice_pop_t)
		var pop_dy := roundf((1.0 - pop_k) * 6.0)
		var cw := 188.0 if _is_compact else 242.0
		var row_h := 28.0 if _is_compact else 36.0
		var ch := float(_choices.size()) * row_h + 16.0
		var cx := roundf(bx + bw - cw - 6.0)
		var cy := roundf(by - ch - 12.0 + pop_dy)
		M.draw_chassis(self, Rect2(cx, cy, cw, ch), true, M.COL_PANEL)
		for i in range(_choices.size()):
			var cd: Dictionary = _choices[i] as Dictionary
			var rr := Rect2(cx + 8.0, cy + 8.0 + float(i) * row_h, cw - 16.0, row_h - 4.0)
			_choice_rects.append(rr)
			var ck := "choice_%d" % i
			var sel := (i == _choice_idx)
			var is_hov := _kstate.is_hovered(ck)
			var is_prs := _kstate.is_pressed(ck)
			var face := M.draw_keycap(self, rr, "mint" if sel else "normal", is_prs, is_hov or sel)
			if sel:
				var nudge := roundf(sin(_bob_t * TAU * 3.0) * 1.0)
				var ax := roundf(face.position.x + 6.0 + nudge)
				var ay := roundf(face.position.y + (face.size.y - 8.0) * 0.5)
				draw_rect(Rect2(ax, ay, 2.0, 8.0), M.COL_HOT, true)
				draw_rect(Rect2(ax + 2.0, ay + 2.0, 2.0, 4.0), M.COL_HOT, true)
				draw_rect(Rect2(ax + 4.0, ay + 3.0, 2.0, 2.0), M.COL_HOT, true)
			var lbl := String(cd.get("label", ""))
			var ly := M.text_baseline_y(face.position.y, face.size.y, 12)
			M.draw_text(self, f, Vector2(roundf(face.position.x + 18.0), ly), M.fit_text_px(lbl, face.size.x - 24.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)


func _wrap_text(f: Font, txt: String, fsz: int, max_w: float) -> Array[String]:
	var out: Array[String] = []
	for para in txt.split("\n"):
		var cur := ""
		for i in range(para.length()):
			var ch := para.substr(i, 1)
			var test := cur + ch
			if not cur.is_empty() and f.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x > max_w:
				out.append(cur)
				cur = ch
			else:
				cur = test
		out.append(cur)
	return out
