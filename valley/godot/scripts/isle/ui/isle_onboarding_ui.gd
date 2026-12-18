extends Control
class_name IsleOnboardingUi
## Tactile Warm-Cream Sea-Ticket Boarding Pass (`登岛船票`) +
## Spoiler-free opaque 3px-quantized Sea-Crossing Backdrop (morning sun disc, twin distant islets, gentle wave foam):
##   Step 0: Player Name, Birthday Steppers (月/日), Avatar Presets & "自由捏人" Studio shortcut
##   Step 1: Hemisphere & Real-Calendar Dynamic Season Preview (`ValleyWeatherModel.season_for_month`)
##   Step 2: Choose 1 of 4 live-generated 112x96 Islands (recessed LCD minimap cards)
##   Step 3: Boarding Pass Confirmation Stub (live portrait + route summary) -> Sail to island!
## Tri-res verified at 1320x828, 800x500, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleMapModalScript = preload("res://scripts/isle/ui/isle_map_modal.gd")
const WeatherModel = preload("res://scripts/valley_weather_model.gd")

signal checkin_completed(player_name: String, preset_id: String, hemisphere: String, layout_idx: int)
signal island_named(chosen_name: String)
signal open_studio_requested()

const SEASON_META: Dictionary = {
	"spring": {"tag": "春季", "icon": "sakura", "desc": "春风拂芽，百花初绽"},
	"summer": {"tag": "夏季", "icon": "leaf", "desc": "夏草茵茵，萤火微光"},
	"autumn": {"tag": "秋季", "icon": "maple", "desc": "枫叶微染，果熟风轻"},
	"winter": {"tag": "冬季", "icon": "snowflake", "desc": "初雪静落，暖炉生烟"},
}

var db: IsleContentDBScript
var world_seed: int = 20261217

var mode: String = "none" # "none" | "checkin" | "naming"
var step: int = 0
var chosen_name: String = "麦麦"
var chosen_preset: String = "clover"
var chosen_hemisphere: String = "north"
var chosen_layout: int = 0
var chosen_birth_month: int = 5
var chosen_birth_day: int = 1
var custom_player_preview_tex: Texture2D = null
var custom_player_recipe: Dictionary = {}

var _candidate_texs: Array[ImageTexture] = []
var _minimap_hemi: String = ""
var _card_rect: Rect2 = Rect2()
var _item_rects: Array[Rect2] = []
var _bday_rects: Dictionary = {} # "m_minus", "m_plus", "d_minus", "d_plus"
var _studio_rect: Rect2 = Rect2()
var _reset_avatar_rect: Rect2 = Rect2()
var _step0_port_rect: Rect2 = Rect2()
var _is_compact: bool = false
var _anim_t: float = 0.0
var _hover_tag: String = ""
var _pressed_tag: String = ""

var _name_edit: LineEdit
var _back_btn: MBtn
var _next_btn: MBtn


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()

	_name_edit = LineEdit.new()
	_name_edit.max_length = 10
	_name_edit.placeholder_text = "输入称呼"
	_name_edit.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	_name_edit.add_theme_font_size_override("font_size", 12)
	_name_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	var sb := StyleBoxFlat.new()
	sb.bg_color = M.COL_SCREEN
	sb.border_color = Color("#B8AC96")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	var sb_focus := sb.duplicate() as StyleBoxFlat
	sb_focus.border_color = M.COL_HOT
	_name_edit.add_theme_stylebox_override("normal", sb)
	_name_edit.add_theme_stylebox_override("focus", sb_focus)
	_name_edit.text_changed.connect(func(t: String) -> void:
		chosen_name = t
	)
	add_child(_name_edit)

	_back_btn = MBtn.new("chevron_left", "上一步", "normal", Vector2(96, 34), false, "上一步")
	_back_btn.pressed.connect(_on_back)
	add_child(_back_btn)

	_next_btn = MBtn.new("chevron_right", "下一步", "coral", Vector2(114, 34), false, "下一步")
	_next_btn.pressed.connect(_on_next)
	add_child(_next_btn)


func setup(p_db: IsleContentDBScript, p_seed: int) -> void:
	db = p_db
	world_seed = p_seed
	_build_candidate_minimaps()


func _build_candidate_minimaps() -> void:
	_candidate_texs.clear()
	_minimap_hemi = chosen_hemisphere
	for i in range(4):
		var tm := IsleTileMapScript.new()
		IsleIslandGenScript.generate_island(tm, world_seed, i, chosen_hemisphere, "晴风岛")
		_candidate_texs.append(IsleMapModalScript.render_tile_map_texture(tm))


func set_custom_player_preview(tex: Texture2D, recipe: Dictionary = {}) -> void:
	custom_player_preview_tex = tex
	if not recipe.is_empty():
		custom_player_recipe = recipe.duplicate(true)
	if visible:
		queue_redraw()


func open_checkin() -> void:
	mode = "checkin"
	step = 0
	chosen_name = "麦麦"
	chosen_preset = "clover"
	chosen_hemisphere = "north"
	chosen_layout = 0
	var dt := Time.get_datetime_dict_from_system()
	chosen_birth_month = clampi(int(dt.get("month", 5)), 1, 12)
	chosen_birth_day = clampi(int(dt.get("day", 1)), 1, _days_in_month(chosen_birth_month))
	_hover_tag = ""
	_pressed_tag = ""
	if _name_edit != null:
		_name_edit.text = chosen_name
	visible = true
	_sync_controls()
	queue_redraw()


func open_naming(default_island: String = "晴风岛") -> void:
	mode = "naming"
	chosen_name = default_island
	_hover_tag = ""
	_pressed_tag = ""
	if _name_edit != null:
		_name_edit.text = default_island
	visible = true
	_sync_controls()
	queue_redraw()


func close_ui() -> void:
	mode = "none"
	visible = false
	_hover_tag = ""
	_pressed_tag = ""


static func _days_in_month(m: int) -> int:
	if m == 2:
		return 29
	if m in [4, 6, 9, 11]:
		return 30
	return 31


static func _current_real_month() -> int:
	var dt: Dictionary = Time.get_datetime_dict_from_system()
	return clampi(int(dt.get("month", 6)), 1, 12)


static func _season_info_for(month: int, hemi: String) -> Dictionary:
	var sid: String = WeatherModel.season_for_month(month, hemi)
	var meta: Dictionary = SEASON_META.get(sid, SEASON_META["summer"]) as Dictionary
	return {
		"id": sid,
		"tag": String(meta.get("tag", "夏季")),
		"icon": String(meta.get("icon", "leaf")),
		"desc": String(meta.get("desc", "夏草茵茵，萤火微光")),
	}


func _on_back() -> void:
	if mode == "checkin" and step > 0:
		step -= 1
		ValleyPocketUiTheme.play_sfx("tab", self)
		_sync_controls()
		queue_redraw()


func _on_next() -> void:
	if mode == "naming":
		var clean := _name_edit.text.strip_edges()
		if clean.is_empty():
			clean = "晴风岛"
		ValleyPocketUiTheme.play_sfx("success", self)
		# Keep modal open until IsleKernel confirms atomic commit_op success (P1-04)!
		island_named.emit(clean)
		return
	if mode == "checkin":
		if step < 3:
			if step == 0:
				var cn := _name_edit.text.strip_edges()
				chosen_name = cn if not cn.is_empty() else "麦麦"
			step += 1
			if step == 2 and _minimap_hemi != chosen_hemisphere:
				_build_candidate_minimaps()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			_sync_controls()
			queue_redraw()
		else:
			ValleyPocketUiTheme.play_sfx("success", self)
			# Keep modal open until IsleKernel confirms atomic commit_op success (P1-04)!
			checkin_completed.emit(chosen_name, chosen_preset, chosen_hemisphere, chosen_layout)


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	_sync_controls()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [_card_rect, Rect2(_next_btn.position, _next_btn.size)]
	var interactive: Array[Rect2] = [Rect2(_next_btn.position, _next_btn.size)]
	if _back_btn.visible:
		var br := Rect2(_back_btn.position, _back_btn.size)
		rects.append(br)
		interactive.append(br)
	if _name_edit.visible:
		var nr := Rect2(_name_edit.position, _name_edit.size)
		rects.append(nr)
		interactive.append(nr)
	if _studio_rect.size.x > 0.0:
		rects.append(_studio_rect)
		interactive.append(_studio_rect)
	if _reset_avatar_rect.size.x > 0.0:
		rects.append(_reset_avatar_rect)
		interactive.append(_reset_avatar_rect)
	for bk in _bday_rects.keys():
		var bkr := _bday_rects[bk] as Rect2
		rects.append(bkr)
		interactive.append(bkr)
	for ir in _item_rects:
		rects.append(ir)
		interactive.append(ir)
	var overflow := 0
	for r in rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var internal_overlaps := 0
	for i in range(interactive.size()):
		for j in range(i + 1, interactive.size()):
			if _rects_overlap(interactive[i], interactive[j]):
				internal_overlaps += 1
	return {
		"compact": _is_compact,
		"mode": mode,
		"step": step,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"card_rect": _card_rect,
	}


func _sync_controls() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var cw := 496.0 if _is_compact else 596.0
	var ch := 334.0 if _is_compact else 412.0
	if mode == "naming":
		cw = 392.0 if _is_compact else 460.0
		ch = 198.0 if _is_compact else 226.0
	cw = minf(cw, vs.x - 16.0)
	ch = minf(ch, vs.y - 16.0)
	var cx := roundf((vs.x - cw) * 0.5)
	var cy := roundf((vs.y - ch) * 0.5)
	_card_rect = Rect2(cx, cy, cw, ch)

	var pad := 14.0 if _is_compact else 22.0
	_name_edit.visible = (mode == "naming") or (mode == "checkin" and step == 0)
	_bday_rects.clear()
	_studio_rect = Rect2()
	_reset_avatar_rect = Rect2()
	_step0_port_rect = Rect2()
	_item_rects.clear()

	var stub_y := cy + (40.0 if _is_compact else 50.0)
	var btn_h := 30.0 if _is_compact else 36.0
	var btn_y := roundf(cy + ch - pad - btn_h)

	if mode == "naming":
		_name_edit.position = Vector2(roundf(cx + pad), roundf(stub_y + 44.0))
		_name_edit.size = Vector2(roundf(cw - pad * 2.0), 34.0)
	elif mode == "checkin":
		if step == 0:
			# Spacious 2-Column Traveler Card: Left Portrait Bay (麦麦 / Custom) + Right Form Fields
			var body_top := roundf(stub_y + (12.0 if _is_compact else 18.0))
			var body_bot := roundf(btn_y - (10.0 if _is_compact else 16.0))
			var port_sz := 112.0 if _is_compact else 156.0
			var st_h := 28.0 if _is_compact else 34.0
			var left_total_h := port_sz + (8.0 if _is_compact else 12.0) + st_h
			var left_y0 := roundf(body_top + maxf(0.0, (body_bot - body_top - left_total_h) * 0.5))
			_step0_port_rect = Rect2(roundf(cx + pad), left_y0, port_sz, port_sz)
			_studio_rect = Rect2(roundf(cx + pad), roundf(left_y0 + port_sz + (8.0 if _is_compact else 12.0)), port_sz, st_h)

			var rx := roundf(_step0_port_rect.end.x + (14.0 if _is_compact else 24.0))
			var rw := roundf(cx + cw - pad - rx)
			var row_h := 28.0 if _is_compact else 34.0
			var lbl_gap := 18.0 if _is_compact else 22.0
			var sec_gap := 12.0 if _is_compact else 18.0

			var name_y := roundf(left_y0 + lbl_gap)
			_name_edit.position = Vector2(rx, name_y)
			_name_edit.size = Vector2(rw, row_h)

			var bday_y := roundf(name_y + row_h + sec_gap + lbl_gap)
			var step_w := 26.0 if _is_compact else 32.0
			var lbl_w := 44.0 if _is_compact else 56.0
			var grp_gap := 12.0 if _is_compact else 18.0
			_bday_rects["m_minus"] = Rect2(rx, bday_y, step_w, row_h)
			_bday_rects["m_plus"] = Rect2(rx + step_w + lbl_w, bday_y, step_w, row_h)
			var dx := rx + step_w * 2.0 + lbl_w + grp_gap
			_bday_rects["d_minus"] = Rect2(dx, bday_y, step_w, row_h)
			_bday_rects["d_plus"] = Rect2(dx + step_w + lbl_w, bday_y, step_w, row_h)

			if not custom_player_recipe.is_empty() or custom_player_preview_tex != null:
				var rst_y := roundf(bday_y + row_h + (12.0 if _is_compact else 18.0))
				var rst_w := 104.0 if _is_compact else 118.0
				if rst_y + row_h <= body_bot + 4.0:
					_reset_avatar_rect = Rect2(rx, rst_y, rst_w, row_h - 2.0)
		elif step == 1:
			var cards_y := stub_y + (28.0 if _is_compact else 38.0)
			var bh := 146.0 if _is_compact else 186.0
			var gap := 12.0 if _is_compact else 16.0
			var bw := floorf((cw - pad * 2.0 - gap) * 0.5)
			for i in range(2):
				_item_rects.append(Rect2(roundf(cx + pad + float(i) * (bw + gap)), roundf(cards_y), bw, bh))
		elif step == 2:
			var cards_y := stub_y + (26.0 if _is_compact else 34.0)
			var gap := 10.0 if _is_compact else 12.0
			var avail_h := btn_y - cards_y - (10.0 if _is_compact else 14.0)
			var bh := floorf((avail_h - gap) * 0.5)
			var bw := floorf((cw - pad * 2.0 - gap) * 0.5)
			for i in range(4):
				var col_i := i % 2
				var row_i := i / 2
				_item_rects.append(Rect2(roundf(cx + pad + float(col_i) * (bw + gap)), roundf(cards_y + float(row_i) * (bh + gap)), bw, bh))
		elif step == 3:
			var port_sz := 112.0 if _is_compact else 148.0
			var py0 := stub_y + (12.0 if _is_compact else 18.0)
			var st_h := 28.0 if _is_compact else 32.0
			_studio_rect = Rect2(roundf(cx + pad), roundf(py0 + port_sz + 10.0), port_sz, st_h)

	var back_w := 92.0 if _is_compact else 104.0
	var next_w := 108.0 if _is_compact else 122.0
	_back_btn.visible = (mode == "checkin" and step > 0)
	_back_btn.set_key_size(Vector2(back_w, btn_h))
	_back_btn.position = Vector2(roundf(cx + pad), btn_y)

	_next_btn.display_label = "定下岛名" if mode == "naming" else ("启程登岛" if step == 3 else "下一步")
	_next_btn.icon_name = "check" if (mode == "naming" or step == 3) else "chevron_right"
	_next_btn.set_key_size(Vector2(next_w, btn_h))
	_next_btn.position = Vector2(roundf(cx + cw - pad - next_w), btn_y)
	_next_btn.queue_redraw()


func _process(delta: float) -> void:
	if not visible:
		return
	_anim_t = fmod(_anim_t + minf(delta, 0.1), 1024.0)
	if mode == "checkin":
		queue_redraw()


func _hit_test_tag(pos: Vector2) -> String:
	if _studio_rect.size.x > 0.0 and _studio_rect.has_point(pos):
		return "studio"
	if _reset_avatar_rect.size.x > 0.0 and _reset_avatar_rect.has_point(pos):
		return "reset_avatar"
	for bk in _bday_rects.keys():
		if (_bday_rects[bk] as Rect2).has_point(pos):
			return "bday_" + String(bk)
	for i in range(_item_rects.size()):
		if _item_rects[i].has_point(pos):
			return "item_%d" % i
	return ""


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion:
		var nt := _hit_test_tag((event as InputEventMouseMotion).position)
		if nt != _hover_tag:
			_hover_tag = nt
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not nt.is_empty() else Control.CURSOR_ARROW
			queue_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			if not _pressed_tag.is_empty():
				_pressed_tag = ""
				queue_redraw()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var pos := mb.position
			_pressed_tag = _hit_test_tag(pos)
			if _studio_rect.size.x > 0.0 and _studio_rect.has_point(pos):
				ValleyPocketUiTheme.play_sfx("open", self)
				open_studio_requested.emit()
				queue_redraw()
				accept_event()
				return
			if _reset_avatar_rect.size.x > 0.0 and _reset_avatar_rect.has_point(pos):
				ValleyPocketUiTheme.play_sfx("tab", self)
				custom_player_preview_tex = null
				custom_player_recipe = {}
				chosen_preset = "clover"
				_sync_controls()
				queue_redraw()
				accept_event()
				return
			for bk in _bday_rects.keys():
				if (_bday_rects[bk] as Rect2).has_point(pos):
					ValleyPocketUiTheme.play_sfx("tab", self)
					match String(bk):
						"m_minus":
							chosen_birth_month = 12 if chosen_birth_month <= 1 else (chosen_birth_month - 1)
						"m_plus":
							chosen_birth_month = 1 if chosen_birth_month >= 12 else (chosen_birth_month + 1)
						"d_minus":
							var md1 := _days_in_month(chosen_birth_month)
							chosen_birth_day = md1 if chosen_birth_day <= 1 else (chosen_birth_day - 1)
						"d_plus":
							var md2 := _days_in_month(chosen_birth_month)
							chosen_birth_day = 1 if chosen_birth_day >= md2 else (chosen_birth_day + 1)
					chosen_birth_day = clampi(chosen_birth_day, 1, _days_in_month(chosen_birth_month))
					queue_redraw()
					accept_event()
					return
			for i in range(_item_rects.size()):
				if _item_rects[i].has_point(pos):
					ValleyPocketUiTheme.play_sfx("press", self)
					if mode == "checkin" and step == 0:
						var presets := db.get_player_presets() if db != null else []
						if i < presets.size():
							chosen_preset = String((presets[i] as Dictionary).get("id", "clover"))
					elif mode == "checkin" and step == 1:
						chosen_hemisphere = "north" if i == 0 else "south"
					elif mode == "checkin" and step == 2:
						chosen_layout = i
					queue_redraw()
					accept_event()
					return


func _draw_dashed_stub_rule(x0: float, y: float, w: float) -> void:
	var x := roundf(x0)
	var ry := roundf(y)
	var x_end := x + w
	while x < x_end:
		draw_rect(Rect2(x, ry, minf(6.0, x_end - x), 2.0), Color("#D6CEB8"), true)
		x += 10.0
	# Tactile semicircular boarding-pass punch notches at both sides of the stub line
	var notch_col := Color("#8CC8C6") if mode == "checkin" else Color("#5A544A")
	M._draw_round_box(self, Rect2(_card_rect.position.x - 4.0, ry - 4.0, 10.0, 10.0), notch_col, Color("#6E6050"), 1, 5)
	M._draw_round_box(self, Rect2(_card_rect.end.x - 6.0, ry - 4.0, 10.0, 10.0), notch_col, Color("#6E6050"), 1, 5)


func _draw() -> void:
	if not visible:
		return
	_sync_controls()
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return

	if mode == "checkin":
		_draw_sea_crossing_backdrop()
	else:
		draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)

	# Warm Cream Sea-Ticket Boarding Pass Card (`登岛船票`)
	M.draw_chassis(self, _card_rect, true, Color("#FAF5E8"))
	var pad := 14.0 if _is_compact else 22.0
	var cx := _card_rect.position.x
	var cy := _card_rect.position.y
	var cw := _card_rect.size.x
	var hdr_band_h := 40.0 if _is_compact else 50.0
	var stub_y := cy + hdr_band_h

	# Top-left ticket icon + Title (all header items aligned on one exact centerline!)
	var t_ic := M.get_duotone_icon("ticket" if mode == "checkin" else "fire", 12, false)
	if t_ic != null:
		draw_texture(t_ic, Vector2(roundf(cx + pad), roundf(cy + (hdr_band_h - 12.0) * 0.5)))
	var title := "海岛命名"
	if mode == "checkin":
		var titles := ["登岛船票 · 旅客", "登岛船票 · 半球", "登岛船票 · 航线", "登岛船票 · 启程"]
		title = titles[clampi(step, 0, 3)]
	var title_fsz := 12 if _is_compact else 15
	M.draw_text(self, f, Vector2(roundf(cx + pad + 20.0), M.text_baseline_y(cy, hdr_band_h, title_fsz)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_fsz, M.COL_INK_DEEP, not _is_compact)

	# Top-right Coral `NO.01` boarding pass stamp + step pill
	var stamp_txt := "NO.01" if mode == "checkin" else "篝火"
	var st_tw := M.measure_text_px(stamp_txt, 12)
	var st_w := roundf(st_tw + 18.0)
	var st_h := 22.0 if _is_compact else 24.0
	var badge_y := roundf(cy + (hdr_band_h - st_h) * 0.5)
	var right_x := roundf(cx + cw - pad)
	if mode == "checkin":
		var step_txt := "%d/4" % (step + 1)
		var step_w := roundf(M.measure_text_px(step_txt, 12) + 18.0)
		var step_r := Rect2(right_x - step_w, badge_y, step_w, st_h)
		M._draw_round_box(self, step_r, Color("#EFE8D6"), Color("#CFC5B0"), 1, 7)
		M.draw_text(self, f, Vector2(step_r.position.x, M.text_baseline_y(step_r.position.y, st_h, 12)), step_txt, HORIZONTAL_ALIGNMENT_CENTER, step_w, 12, M.COL_SCREEN_DIM)
		right_x = step_r.position.x - 8.0
	var st_r := Rect2(right_x - st_w, badge_y, st_w, st_h)
	M._draw_round_box(self, st_r, M.COL_HOT, Color("#A85432"), 1, 7)
	M.draw_text(self, f, Vector2(st_r.position.x, M.text_baseline_y(st_r.position.y, st_h, 12)), stamp_txt, HORIZONTAL_ALIGNMENT_CENTER, st_w, 12, M.COL_HOT_INK)

	# Perforated Dashed Stub Rule
	_draw_dashed_stub_rule(cx + 12.0, stub_y, cw - 24.0)

	if mode == "naming":
		M.draw_text(self, f, Vector2(roundf(cx + pad), roundf(stub_y + 28.0)), "为新海岛定下名字", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		return

	if step == 0:
		# Left Column: Recessed Portrait Frame showing starter 麦麦 (or custom sculpted avatar) + [捏自己的人] button
		M.draw_lcd_screen(self, _step0_port_rect, false, true)
		var has_custom := (custom_player_preview_tex != null) or (not custom_player_recipe.is_empty())
		var port_tex0: Texture2D = custom_player_preview_tex
		if port_tex0 == null:
			port_tex0 = ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), "clover")
		if port_tex0 != null:
			var tw0 := float(maxi(1, port_tex0.get_width()))
			var th0 := float(maxi(1, port_tex0.get_height()))
			var max_s0 := _step0_port_rect.size.x - (16.0 if _is_compact else 22.0)
			var sc0 := minf(max_s0 / tw0, max_s0 / th0)
			var dw0 := roundf(tw0 * sc0)
			var dh0 := roundf(th0 * sc0)
			draw_texture_rect(
				port_tex0,
				Rect2(roundf(_step0_port_rect.position.x + (_step0_port_rect.size.x - dw0) * 0.5), roundf(_step0_port_rect.position.y + (_step0_port_rect.size.y - dh0) * 0.5), dw0, dh0),
				false
			)
		M.draw_icon_keycap(
			self,
			_studio_rect,
			"palette",
			"角色自定义",
			"mint" if has_custom else "normal",
			_pressed_tag == "studio",
			_hover_tag == "studio"
		)

		# Right Column: Spacious Traveler Name + Birthday Steppers + Avatar Status
		var rx := _name_edit.position.x
		M.draw_text(self, f, Vector2(rx, roundf(_name_edit.position.y - 7.0)), "旅客称呼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

		var m_min: Rect2 = _bday_rects["m_minus"] as Rect2
		var m_pls: Rect2 = _bday_rects["m_plus"] as Rect2
		var d_min: Rect2 = _bday_rects["d_minus"] as Rect2
		var d_pls: Rect2 = _bday_rects["d_plus"] as Rect2
		M.draw_text(self, f, Vector2(rx, roundf(m_min.position.y - 7.0)), "生辰月日", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		var bday_base_y := M.text_baseline_y(m_min.position.y, m_min.size.y, 12)
		_draw_stepper_key(f, m_min, "-", "bday_m_minus")
		M.draw_text(self, f, Vector2(m_min.end.x, bday_base_y), "%d月" % chosen_birth_month, HORIZONTAL_ALIGNMENT_CENTER, m_pls.position.x - m_min.end.x, 12, M.COL_INK_DEEP)
		_draw_stepper_key(f, m_pls, "+", "bday_m_plus")
		_draw_stepper_key(f, d_min, "-", "bday_d_minus")
		M.draw_text(self, f, Vector2(d_min.end.x, bday_base_y), "%d日" % chosen_birth_day, HORIZONTAL_ALIGNMENT_CENTER, d_pls.position.x - d_min.end.x, 12, M.COL_INK_DEEP)
		_draw_stepper_key(f, d_pls, "+", "bday_d_plus")

		if _reset_avatar_rect.size.x > 0.0:
			M.draw_icon_keycap(self, _reset_avatar_rect, "undo", "恢复默认", "normal", _pressed_tag == "reset_avatar", _hover_tag == "reset_avatar")
		else:
			var tag_y := roundf(m_min.end.y + (14.0 if _is_compact else 20.0))
			var tag_h := 24.0 if _is_compact else 28.0
			var tag_w := minf(_name_edit.size.x, 198.0 if _is_compact else 232.0)
			if tag_y + tag_h <= _next_btn.position.y - 6.0:
				M.draw_badge_pill(self, Rect2(rx, tag_y, tag_w, tag_h), "sparkle", "默认形象 · 麦麦", Color("#F3EFE2"), Color("#D6CEB8"), M.COL_SCREEN_DIM)

	elif step == 1:
		var cur_m := _current_real_month()
		M.draw_text(self, f, Vector2(roundf(cx + pad), roundf(stub_y + (20.0 if _is_compact else 26.0))), "同步真实历法 · 选择海岛半球", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		var hemi_ids := ["north", "south"]
		for i in range(mini(2, _item_rects.size())):
			var hid: String = hemi_ids[i]
			var sinfo := _season_info_for(cur_m, hid)
			var r := _item_rects[i]
			var sel := (hid == chosen_hemisphere)
			var tag_i := "item_%d" % i
			var face := M.draw_keycap(self, r, "mint" if sel else "normal", _pressed_tag == tag_i, _hover_tag == tag_i)
			if sel:
				M.draw_led(self, Vector2(face.position.x + 10.0, face.position.y + 10.0), true)
			var ic := M.get_duotone_icon(String(sinfo["icon"]), 24, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - 24.0) * 0.5), roundf(face.position.y + (18.0 if _is_compact else 28.0))))
			var nm := "北半球" if hid == "north" else "南半球"
			var nm_fsz := 12 if _is_compact else 15
			M.draw_text(self, f, Vector2(face.position.x, roundf(face.position.y + (64.0 if _is_compact else 82.0))), nm, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, nm_fsz, M.COL_ON_INK if sel else M.COL_INK_DEEP)
			var tag_str := "%d月 · %s" % [cur_m, String(sinfo["tag"])]
			M.draw_text(self, f, Vector2(face.position.x, roundf(face.position.y + (88.0 if _is_compact else 110.0))), tag_str, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, M.COL_ON_INK if sel else M.COL_ACCENT_TEXT)
			M.draw_text(self, f, Vector2(face.position.x + 12.0, roundf(face.position.y + (112.0 if _is_compact else 138.0))), M.fit_text_px(String(sinfo["desc"]), face.size.x - 24.0, 12), HORIZONTAL_ALIGNMENT_CENTER, face.size.x - 24.0, 12, M.COL_ON_INK if sel else M.COL_SCREEN_DIM)

		# Live selected-hemisphere poetic preview pill
		var active_s := _season_info_for(cur_m, chosen_hemisphere)
		var pill_y := _item_rects[0].end.y + (10.0 if _is_compact else 14.0)
		var pill_r := Rect2(roundf(cx + pad), roundf(pill_y), roundf(cw - pad * 2.0), 26.0 if _is_compact else 30.0)
		M.draw_badge_pill(
			self,
			pill_r,
			String(active_s["icon"]),
			"%d月当下 · %s（%s）" % [cur_m, String(active_s["tag"]), String(active_s["desc"])],
			Color("#F3EFE2"),
			Color("#D6CEB8"),
			M.COL_SCREEN_INK
		)

	elif step == 2:
		M.draw_text(self, f, Vector2(roundf(cx + pad), roundf(stub_y + (18.0 if _is_compact else 24.0))), "挑选一座合眼缘的海岛地形", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		var layouts := db.get_island_layouts() if db != null else []
		for i in range(mini(4, _item_rects.size())):
			var r := _item_rects[i]
			var sel := (i == chosen_layout)
			var tag_i := "item_%d" % i
			var face := M.draw_keycap(self, r, "mint" if sel else "normal", _pressed_tag == tag_i, _hover_tag == tag_i)
			if i < _candidate_texs.size() and _candidate_texs[i] != null:
				var msz_h := face.size.y - 16.0
				var msz_w := roundf(msz_h * 112.0 / 96.0)
				var map_frame := Rect2(roundf(face.position.x + 8.0), roundf(face.position.y + 8.0), msz_w, msz_h)
				M.draw_lcd_screen(self, map_frame, true, false)
				draw_texture_rect(_candidate_texs[i], Rect2(map_frame.position + Vector2(3.0, 3.0), map_frame.size - Vector2(6.0, 6.0)), false)
				var tx := roundf(map_frame.end.x + 12.0)
				var tw_avail := face.end.x - tx - 10.0
				var lnm := String((layouts[i] as Dictionary).get("name", "候选海岛")) if i < layouts.size() else "候选海岛"
				var mid_cy := face.position.y + face.size.y * 0.5
				M.draw_text(self, f, Vector2(tx, roundf(mid_cy - 4.0)), M.fit_text_px(lnm, tw_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, tw_avail, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
				M.draw_text(self, f, Vector2(tx, roundf(mid_cy + 16.0)), "航线 %d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, tw_avail, 12, M.COL_ON_INK if sel else M.COL_SCREEN_DIM)

	elif step == 3:
		var port_sz := 112.0 if _is_compact else 148.0
		var py0 := stub_y + (12.0 if _is_compact else 18.0)
		var port_r := Rect2(roundf(cx + pad), roundf(py0), port_sz, port_sz)
		M.draw_lcd_screen(self, port_r, false, true)
		var port_tex: Texture2D = custom_player_preview_tex
		if port_tex == null:
			port_tex = ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), chosen_preset)
		if port_tex != null:
			var tw := float(maxi(1, port_tex.get_width()))
			var th := float(maxi(1, port_tex.get_height()))
			var max_s := port_sz - 16.0
			var sc := minf(max_s / tw, max_s / th)
			var dw := roundf(tw * sc)
			var dh := roundf(th * sc)
			draw_texture_rect(port_tex, Rect2(roundf(port_r.position.x + (port_sz - dw) * 0.5), roundf(port_r.position.y + (port_sz - dh) * 0.5), dw, dh), false)
		M.draw_icon_keycap(
			self,
			_studio_rect,
			"palette",
			"角色自定义",
			"normal",
			_pressed_tag == "studio",
			_hover_tag == "studio"
		)

		var sx := roundf(port_r.end.x + (12.0 if _is_compact else 16.0))
		var sw := roundf(cx + cw - pad - sx)
		var sh := roundf(_next_btn.position.y - py0 - (10.0 if _is_compact else 14.0))
		var stub_box := Rect2(sx, roundf(py0), sw, sh)
		M.draw_cozy_card(self, stub_box, Color("#FBF9F0"), Color("#D2C7B0"), Color("#E2D9C6"), 4.0)

		var layouts := db.get_island_layouts() if db != null else []
		var lnm := String((layouts[chosen_layout] as Dictionary).get("name", "晴风海岛")) if chosen_layout < layouts.size() else "晴风海岛"
		var cur_m := _current_real_month()
		var sinfo := _season_info_for(cur_m, chosen_hemisphere)
		var hemi_zh := "南半球" if chosen_hemisphere == "south" else "北半球"
		var summary_rows: Array[Dictionary] = [
			{"icon": "passport", "label": "旅客", "val": chosen_name},
			{"icon": "gift", "label": "生日", "val": "%d月%d日" % [chosen_birth_month, chosen_birth_day]},
			{"icon": String(sinfo["icon"]), "label": "季节", "val": "%s · %d月%s" % [hemi_zh, cur_m, String(sinfo["tag"])]},
			{"icon": "map", "label": "海岛", "val": lnm},
			{"icon": "tent", "label": "行装", "val": "露营帐篷包"},
		]
		var rh := floorf((sh - 16.0) / float(summary_rows.size()))
		for i in range(summary_rows.size()):
			var rd := summary_rows[i]
			var ry := roundf(stub_box.position.y + 8.0 + float(i) * rh)
			var ic := M.get_duotone_icon(String(rd["icon"]), 12, false)
			var tx := stub_box.position.x + 14.0
			if ic != null:
				draw_texture(ic, Vector2(tx, roundf(ry + (rh - 12.0) * 0.5)))
				tx += 18.0
			var ty := M.text_baseline_y(ry, rh, 12)
			M.draw_text(self, f, Vector2(tx, ty), String(rd["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			var vx := tx + 42.0
			M.draw_text(self, f, Vector2(vx, ty), M.fit_text_px(String(rd["val"]), stub_box.end.x - vx - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if i < 4 else M.COL_ACCENT_TEXT)
			if i < summary_rows.size() - 1:
				M.draw_hairline(self, stub_box.position.x + 12.0, ry + rh, stub_box.size.x - 24.0, false, Color("#E3DCC9"))


func _draw_stepper_key(f: Font, r: Rect2, glyph: String, tag: String) -> void:
	var face := M.draw_keycap(self, r, "normal", _pressed_tag == tag, _hover_tag == tag)
	var ty := M.text_baseline_y(face.position.y, face.size.y, 12)
	M.draw_text(self, f, Vector2(face.position.x, ty), glyph, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, M.COL_INK_DEEP)


func _q3(v: float) -> float:
	return floorf(v / 3.0) * 3.0


func _draw_pixel_cloud(x: float, y: float, w: float, h: float) -> void:
	var g := 3.0
	draw_rect(Rect2(x, y + g, w, h - g), Color("#FFF9EE"), true)
	draw_rect(Rect2(x + g * 3.0, y - g, w - g * 6.0, g * 3.0), Color("#FFF9EE"), true)
	draw_rect(Rect2(x + g, y + h - g, w - g * 2.0, g), Color("#E6D3BC"), true)


func _draw_sea_crossing_backdrop() -> void:
	# Upgraded TicketSeaBackdrop (3px-quantized, strictly opaque, ZERO island spoilers, ZERO pure black!)
	var vs := size
	var g := 3.0
	var hy := _q3(vs.y * 0.38)
	var sand_y := _q3(vs.y * 0.89)

	# 1. Warm pastel morning sky bands
	var s1 := _q3(hy * 0.42)
	var s2 := _q3(hy * 0.74)
	draw_rect(Rect2(0.0, 0.0, vs.x, s1), Color("#F6E9D2"), true)
	draw_rect(Rect2(0.0, s1, vs.x, s2 - s1), Color("#F4D6B8"), true)
	draw_rect(Rect2(0.0, s2, vs.x, hy - s2), Color("#F7DFB9"), true)

	# Warm morning sun disc on upper-left sky
	var sun_x := _q3(vs.x * 0.16)
	var sun_y := _q3(hy * 0.44)
	draw_rect(Rect2(sun_x - g * 6.0, sun_y - g * 4.0, g * 12.0, g * 8.0), Color("#FBEAC6"), true)
	draw_rect(Rect2(sun_x - g * 4.0, sun_y - g * 3.0, g * 8.0, g * 6.0), Color("#FFF5DD"), true)

	# 2. Two gentle drifting stepped pixel clouds
	var c1x := _q3(fposmod(vs.x * 0.14 + _anim_t * 4.0, vs.x + 120.0) - 60.0)
	_draw_pixel_cloud(c1x, _q3(hy * 0.24), g * 24.0, g * 6.0)
	var c2x := _q3(fposmod(vs.x * 0.68 + _anim_t * 2.8, vs.x + 140.0) - 70.0)
	_draw_pixel_cloud(c2x, _q3(hy * 0.46), g * 30.0, g * 7.0)

	# 3. Twin distant hazy islets on horizon (zero spoilers!)
	var ix0 := _q3(vs.x * 0.56)
	var iw := _q3(vs.x * 0.26)
	var bluff_h := _q3(maxf(g * 5.0, hy * 0.17))
	draw_rect(Rect2(ix0, hy - bluff_h, iw, bluff_h), Color("#6C8D8A"), true)
	draw_rect(Rect2(ix0 + g * 4.0, hy - bluff_h - g * 3.0, iw * 0.52, g * 3.0), Color("#7B9C97"), true)
	draw_rect(Rect2(ix0 + g * 2.0, hy - g * 2.0, iw - g * 4.0, g * 2.0), Color("#567573"), true)
	# Twin smaller distant islet to the left
	var ix2 := _q3(vs.x * 0.22)
	draw_rect(Rect2(ix2, hy - g * 3.0, g * 14.0, g * 3.0), Color("#7C9D98"), true)
	draw_rect(Rect2(ix2 + g * 3.0, hy - g * 5.0, g * 7.0, g * 2.0), Color("#8AA9A4"), true)

	# 4. Stepped turquoise sea bands & gentle drifting sun glints
	var sea_h := maxf(g * 4.0, sand_y - hy)
	var w1 := _q3(hy + sea_h * 0.34)
	var w2 := _q3(hy + sea_h * 0.70)
	draw_rect(Rect2(0.0, hy, vs.x, w1 - hy), Color("#8CC8C6"), true)
	draw_rect(Rect2(0.0, w1, vs.x, w2 - w1), Color("#6CA9BE"), true)
	draw_rect(Rect2(0.0, w2, vs.x, sand_y - w2), Color("#528BA3"), true)

	var row_step := g * 5.0
	var row_i := 0
	var ry := hy + g * 3.0
	while ry < sand_y - g * 3.0:
		var count_bars := 5 if (row_i % 2 == 0) else 4
		for bi in range(count_bars):
			var frac := (float(bi) + 0.35 + 0.18 * sin(float(row_i) * 2.1 + float(bi) * 1.7)) / float(count_bars)
			var drift := sin(_anim_t * 1.5 + float(row_i) * 1.9 + float(bi) * 2.3) * g * 5.0
			var bx := _q3(frac * vs.x + drift)
			var bw := g * (6.0 + float((row_i + bi) % 4) * 3.0)
			var gc := Color("#FFF6DF") if ((row_i + bi) % 3 == 0) else Color("#A8DCE0")
			draw_rect(Rect2(bx, _q3(ry), bw, g), gc, true)
		ry += row_step
		row_i += 1

	# 5. Warm sandy shore + gentle animated foam line & pebbled sand dots
	draw_rect(Rect2(0.0, sand_y, vs.x, vs.y - sand_y), Color("#E6D5B8"), true)
	var wave_shift := _q3(sin(_anim_t * 1.8) * g)
	draw_rect(Rect2(0.0, sand_y - g + wave_shift, vs.x, g * 2.0), Color("#FAF5E8"), true)
	var sx := g * 4.0
	var idx := 0
	while sx < vs.x - g * 4.0:
		var sy := sand_y + g * (3.0 + float((idx * 5) % 4))
		if sy < vs.y - g:
			draw_rect(Rect2(_q3(sx), _q3(sy), g * 2.0, g), Color("#D4C09F"), true)
		sx += g * 14.0
		idx += 1
