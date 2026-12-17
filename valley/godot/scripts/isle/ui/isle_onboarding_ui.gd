extends Control
class_name IsleOnboardingUi
## Spoiler-free opaque 3px-quantized Sea-Crossing Pixel Backdrop +
## MaiBot Millennium (千禧) Hardware Boarding Terminal (4-step ACNH Check-In + Campfire Naming):
##   Step 0: Player Name & Avatar Preset (clover/marina/asya/whale uncropped portraits in keycap cards)
##   Step 1: Hemisphere & Season Preview (mechanical keycap cards)
##   Step 2: Choose 1 of 4 live-generated 112x96 Islands (recessed LCD minimap cards)
##   Step 3: Boarding Ticket Confirmation -> Fly to island!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleMapModalScript = preload("res://scripts/isle/ui/isle_map_modal.gd")

signal checkin_completed(player_name: String, preset_id: String, hemisphere: String, layout_idx: int)
signal island_named(chosen_name: String)

var db: IsleContentDBScript
var world_seed: int = 20261217

var mode: String = "none" # "none" | "checkin" | "naming"
var step: int = 0
var chosen_name: String = "四叶"
var chosen_preset: String = "clover"
var chosen_hemisphere: String = "north"
var chosen_layout: int = 0

var _candidate_texs: Array[ImageTexture] = []
var _card_rect: Rect2 = Rect2()
var _item_rects: Array[Rect2] = []
var _is_compact: bool = false
var _anim_t: float = 0.0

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
	_name_edit.placeholder_text = "输入名字"
	_name_edit.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	_name_edit.add_theme_font_size_override("font_size", 12)
	_name_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	var sb := StyleBoxFlat.new()
	sb.bg_color = M.COL_SCREEN
	sb.border_color = M.COL_LINE
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	_name_edit.add_theme_stylebox_override("normal", sb)
	_name_edit.add_theme_stylebox_override("focus", sb)
	_name_edit.text_changed.connect(func(t: String) -> void:
		chosen_name = t
	)
	add_child(_name_edit)

	_back_btn = MBtn.new("", "上一步", "normal", Vector2(88, 32), false, "上一步")
	_back_btn.pressed.connect(_on_back)
	add_child(_back_btn)

	_next_btn = MBtn.new("", "下一步", "coral", Vector2(102, 32), false, "下一步")
	_next_btn.pressed.connect(_on_next)
	add_child(_next_btn)


func setup(p_db: IsleContentDBScript, p_seed: int) -> void:
	db = p_db
	world_seed = p_seed
	_build_candidate_minimaps()


func _build_candidate_minimaps() -> void:
	_candidate_texs.clear()
	for i in range(4):
		var tm := IsleTileMapScript.new()
		IsleIslandGenScript.generate_island(tm, world_seed, i, chosen_hemisphere, "晴风岛")
		_candidate_texs.append(IsleMapModalScript.render_tile_map_texture(tm))


func open_checkin() -> void:
	mode = "checkin"
	step = 0
	chosen_name = "四叶"
	chosen_preset = "clover"
	chosen_hemisphere = "north"
	chosen_layout = 0
	if _name_edit != null:
		_name_edit.text = chosen_name
	visible = true
	_sync_controls()
	queue_redraw()


func open_naming(default_island: String = "晴风岛") -> void:
	mode = "naming"
	chosen_name = default_island
	if _name_edit != null:
		_name_edit.text = default_island
	visible = true
	_sync_controls()
	queue_redraw()


func close_ui() -> void:
	mode = "none"
	visible = false


func _on_back() -> void:
	if mode == "checkin" and step > 0:
		step -= 1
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
				chosen_name = cn if not cn.is_empty() else "四叶"
			step += 1
			ValleyPocketUiTheme.play_sfx("confirm", self)
			_sync_controls()
			queue_redraw()
		else:
			ValleyPocketUiTheme.play_sfx("success", self)
			# Keep modal open until IsleKernel confirms atomic commit_op success (P1-04)!
			checkin_completed.emit(chosen_name, chosen_preset, chosen_hemisphere, chosen_layout)


func _sync_controls() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var cw := 464.0 if _is_compact else 564.0
	var ch := 316.0 if _is_compact else 382.0
	if mode == "naming":
		cw = 392.0 if _is_compact else 460.0
		ch = 198.0 if _is_compact else 224.0
	var cx := roundf((vs.x - cw) * 0.5)
	var cy := roundf((vs.y - ch) * 0.5)
	_card_rect = Rect2(cx, cy, cw, ch)

	var pad := 14.0 if _is_compact else 20.0
	_name_edit.visible = (mode == "naming") or (mode == "checkin" and step == 0)
	if _name_edit.visible:
		if mode == "naming":
			_name_edit.position = Vector2(roundf(cx + pad), roundf(cy + 88.0))
			_name_edit.size = Vector2(roundf(cw - pad * 2.0), 32.0)
		else:
			_name_edit.position = Vector2(roundf(cx + pad + 68.0), roundf(cy + (52.0 if _is_compact else 62.0)))
			_name_edit.size = Vector2(roundf(cw - pad * 2.0 - 68.0), 28.0)

	var btn_h := 28.0 if _is_compact else 34.0
	var btn_y := roundf(cy + ch - pad - btn_h)
	_back_btn.visible = (mode == "checkin" and step > 0)
	_back_btn.set_key_size(Vector2(86.0, btn_h))
	_back_btn.position = Vector2(roundf(cx + pad), btn_y)

	_next_btn.display_label = "定下岛名" if mode == "naming" else ("登机出发" if step == 3 else "下一步")
	_next_btn.set_key_size(Vector2(102.0, btn_h))
	_next_btn.position = Vector2(roundf(cx + cw - pad - 102.0), btn_y)
	_next_btn.queue_redraw()


func _process(delta: float) -> void:
	if not visible:
		return
	_anim_t += delta
	if mode == "checkin":
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			for i in range(_item_rects.size()):
				if _item_rects[i].has_point(mb.position):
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

	# Molded Beige Millennium Boarding Terminal Chassis
	M.draw_chassis(self, _card_rect, true, M.COL_PANEL)
	var pad := 14.0 if _is_compact else 20.0
	var cx := _card_rect.position.x
	var cy := _card_rect.position.y
	var cw := _card_rect.size.x

	# Top-right stamped travel badge ("N°01" / "篝火") w/ generous inner padding (zero border collision!)
	var stamp_txt := "NO.01" if mode == "checkin" else "篝火"
	var st_tw := f.get_string_size(stamp_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var st_w := roundf(st_tw + 20.0)
	var st_h := 24.0 if _is_compact else 26.0
	var st_r := Rect2(roundf(cx + cw - pad - st_w), roundf(cy + (7.0 if _is_compact else 11.0)), st_w, st_h)
	M.draw_lcd_screen(self, st_r, true, false)
	M.draw_text(self, f, Vector2(roundf(st_r.position.x + (st_w - st_tw) * 0.5), roundf(st_r.position.y + (st_h + f.get_ascent(12) - f.get_descent(12)) * 0.5)), stamp_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON)

	# Top-left 4-stripe retro emblem + Title + Cooling vents + Engraved groove
	var eh := 10.0 if _is_compact else 12.0
	var ew: float = M.draw_rainbow_emblem(self, Vector2(cx + pad, cy + (11.0 if _is_compact else 16.0)), eh)
	var title := "为你的海岛定下名字"
	if mode == "checkin":
		var titles := ["无人岛登机登记 · 形象与姓名", "选择海岛所在半球", "挑选你的海岛地形（4 选 1）", "核对海风航空登机牌"]
		title = titles[clampi(step, 0, 3)]
	M.draw_text(self, f, Vector2(roundf(cx + pad + ew + 8.0), roundf(cy + (22.0 if _is_compact else 28.0))), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	if not _is_compact:
		M.draw_vent_louvers(self, st_r.position.x - 10.0, cy + 18.0, 5, 10.0)
	M.draw_engraved_groove(self, cx + 10.0, cy + (38.0 if _is_compact else 46.0), cw - 20.0)

	_item_rects.clear()
	if mode == "naming":
		M.draw_text(self, f, Vector2(roundf(cx + pad), roundf(cy + 72.0)), "大家正围坐在篝火旁期待着这座新岛的名字：", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		return

	if step == 0:
		var lbl_y := cy + (70.0 if _is_compact else 80.0)
		M.draw_text(self, f, Vector2(roundf(cx + pad), lbl_y), "你的名字", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK)
		M.draw_text(self, f, Vector2(roundf(cx + pad), lbl_y + 30.0), "选择登岛形象", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK)
		var presets := db.get_player_presets() if db != null else []
		var gap := 8.0
		var bw := floorf((cw - pad * 2.0 - gap * 3.0) / 4.0)
		var bh := 112.0 if _is_compact else 142.0
		var by := lbl_y + 42.0
		for i in range(mini(4, presets.size())):
			var pd: Dictionary = presets[i] as Dictionary
			var pid := String(pd.get("id", "clover"))
			var r := Rect2(roundf(cx + pad + float(i) * (bw + gap)), roundf(by), bw, bh)
			_item_rects.append(r)
			var sel := (pid == chosen_preset)
			var face := M.draw_keycap(self, r, "mint" if sel else "normal", sel, false)
			var lcd_p := Rect2(face.position.x + 6.0, face.position.y + 6.0, face.size.x - 12.0, face.size.y - 28.0)
			M.draw_lcd_screen(self, lcd_p, false, false)
			var face_tex := ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), pid)
			if face_tex != null:
				var fsz := minf(64.0, minf(lcd_p.size.x - 8.0, lcd_p.size.y - 8.0))
				draw_texture_rect(face_tex, Rect2(roundf(lcd_p.position.x + (lcd_p.size.x - fsz) * 0.5), roundf(lcd_p.position.y + (lcd_p.size.y - fsz) * 0.5), fsz, fsz), false)
			if sel:
				M.draw_led(self, Vector2(face.position.x + 5.0, face.end.y - 16.0), true)
			var nm := String(pd.get("name", pid))
			var nw := f.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			M.draw_text(self, f, Vector2(roundf(face.position.x + (face.size.x - nw) * 0.5), roundf(face.end.y - 7.0)), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)

	elif step == 1:
		M.draw_text(self, f, Vector2(roundf(cx + pad), roundf(cy + (60.0 if _is_compact else 72.0))), "季节与昆虫鱼类会随所在半球真实变化：", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		var gap := 14.0
		var bw := floorf((cw - pad * 2.0 - gap) * 0.5)
		var bh := 124.0 if _is_compact else 156.0
		var by := cy + (76.0 if _is_compact else 92.0)
		var hemis := [
			{"id": "north", "name": "北半球", "season": "当前：雪季暖冬", "icon": "snowflake", "col": Color("#5B8FA8")},
			{"id": "south", "name": "南半球", "season": "当前：繁茂盛夏", "icon": "leaf", "col": Color("#468558")},
		]
		for i in range(2):
			var hd: Dictionary = hemis[i] as Dictionary
			var r := Rect2(roundf(cx + pad + float(i) * (bw + gap)), roundf(by), bw, bh)
			_item_rects.append(r)
			var sel := (String(hd["id"]) == chosen_hemisphere)
			var face := M.draw_keycap(self, r, "mint" if sel else "normal", sel, false)
			if sel:
				M.draw_led(self, Vector2(face.position.x + 8.0, face.position.y + 8.0), true)
			var ic := M.get_duotone_icon(String(hd["icon"]), 24, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - 24.0) * 0.5), roundf(face.position.y + 20.0)))
			var nm := String(hd["name"])
			var nw := f.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			M.draw_text(self, f, Vector2(roundf(face.position.x + (face.size.x - nw) * 0.5), roundf(face.position.y + 70.0)), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
			var ss := String(hd["season"])
			var sw := f.get_string_size(ss, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			M.draw_text(self, f, Vector2(roundf(face.position.x + (face.size.x - sw) * 0.5), roundf(face.position.y + 94.0)), ss, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if sel else M.COL_SCREEN_DIM)

	elif step == 2:
		M.draw_text(self, f, Vector2(roundf(cx + pad), roundf(cy + (58.0 if _is_compact else 68.0))), "航站整理出四座天然海岛，选一座作为你的新家：", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		var layouts := db.get_island_layouts() if db != null else []
		var gap := 8.0
		var bw := floorf((cw - pad * 2.0 - gap) * 0.5)
		var bh := 92.0 if _is_compact else 112.0
		var by := cy + (68.0 if _is_compact else 80.0)
		for i in range(4):
			var col_i := i % 2
			var row_i := i / 2
			var r := Rect2(roundf(cx + pad + float(col_i) * (bw + gap)), roundf(by + float(row_i) * (bh + gap)), bw, bh)
			_item_rects.append(r)
			var sel := (i == chosen_layout)
			var face := M.draw_keycap(self, r, "mint" if sel else "normal", sel, false)
			if i < _candidate_texs.size() and _candidate_texs[i] != null:
				var msz_h := face.size.y - 12.0
				var msz_w := roundf(msz_h * 112.0 / 96.0)
				var map_frame := Rect2(roundf(face.position.x + 6.0), roundf(face.position.y + 6.0), msz_w, msz_h)
				M.draw_lcd_screen(self, map_frame, true, false)
				draw_texture_rect(_candidate_texs[i], Rect2(map_frame.position + Vector2(3.0, 3.0), map_frame.size - Vector2(6.0, 6.0)), false)
				var tx := roundf(map_frame.end.x + 8.0)
				var lnm := String((layouts[i] as Dictionary).get("name", "候选海岛")) if i < layouts.size() else "候选海岛"
				M.draw_text(self, f, Vector2(tx, roundf(face.position.y + 30.0)), lnm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
				M.draw_text(self, f, Vector2(tx, roundf(face.position.y + 52.0)), "方案 %d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if sel else M.COL_SCREEN_DIM)

	elif step == 3:
		var box := Rect2(roundf(cx + pad), roundf(cy + (54.0 if _is_compact else 64.0)), roundf(cw - pad * 2.0), 174.0 if _is_compact else 212.0)
		M.draw_lcd_screen(self, box, false, true)
		var layouts := db.get_island_layouts() if db != null else []
		var lnm := String((layouts[chosen_layout] as Dictionary).get("name", "晴风海岛")) if chosen_layout < layouts.size() else "晴风海岛"
		var rows := [
			"登机旅客：%s" % chosen_name,
			"所选半球：%s" % ("南半球（盛夏草坪）" if chosen_hemisphere == "south" else "北半球（暖冬雪原）"),
			"目的地形：%s" % lnm,
			"随行装备：露营帐篷包（抵岛后由麦叔发放）",
			"航程说明：水上飞机直抵海风航空港木栈道",
		]
		var rh := 28.0 if _is_compact else 34.0
		for i in range(rows.size()):
			var ry := roundf(box.position.y + 28.0 + float(i) * rh)
			M.draw_text(self, f, Vector2(roundf(box.position.x + 16.0), ry), rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK if i < 3 else M.COL_SCREEN_DIM)
			if i < rows.size() - 1:
				draw_rect(Rect2(box.position.x + 12.0, ry + 8.0, box.size.x - 24.0, 1.0), M.COL_RULE, true)


func _draw_sea_crossing_backdrop() -> void:
	# Opaque 3px-quantized warm sunset sea-crossing canvas (ZERO island spoilers, ZERO pure black!)
	var vs := size
	var hy := floorf(vs.y * 0.38 / 3.0) * 3.0
	draw_rect(Rect2(0.0, 0.0, vs.x, hy * 0.40), Color("#F6E9D2"), true)
	draw_rect(Rect2(0.0, hy * 0.40, vs.x, hy * 0.35), Color("#F4D6B8"), true)
	draw_rect(Rect2(0.0, hy * 0.75, vs.x, hy * 0.25), Color("#F7DFB9"), true)
	var drift := floorf(fmod(_anim_t * 6.0, vs.x + 120.0) / 3.0) * 3.0
	for c_off in [0.0, vs.x * 0.52]:
		var cl_x := fmod(c_off + drift, vs.x + 120.0) - 90.0
		var cl_y := floorf(hy * 0.28 / 3.0) * 3.0
		draw_rect(Rect2(cl_x + 12.0, cl_y, 60.0, 12.0), Color("#FFF9EE"), true)
		draw_rect(Rect2(cl_x, cl_y + 12.0, 84.0, 12.0), Color("#FFF9EE"), true)
		draw_rect(Rect2(cl_x + 6.0, cl_y + 24.0, 72.0, 6.0), Color("#E6D3BC"), true)
	var ix := floorf(vs.x * 0.56 / 3.0) * 3.0
	var iw := floorf(vs.x * 0.24 / 3.0) * 3.0
	draw_rect(Rect2(ix, hy - 12.0, iw, 12.0), Color("#6C8D8A"), true)
	draw_rect(Rect2(ix + 18.0, hy - 24.0, iw - 42.0, 12.0), Color("#6C8D8A"), true)
	draw_rect(Rect2(ix + 6.0, hy - 6.0, iw - 12.0, 6.0), Color("#567573"), true)
	var sea_h := vs.y - hy
	draw_rect(Rect2(0.0, hy, vs.x, sea_h * 0.30), Color("#8CC8C6"), true)
	draw_rect(Rect2(0.0, hy + sea_h * 0.30, vs.x, sea_h * 0.35), Color("#6CA9BE"), true)
	draw_rect(Rect2(0.0, hy + sea_h * 0.65, vs.x, sea_h * 0.25), Color("#528BA3"), true)
	for r in range(8):
		var gy := hy + 18.0 + float(r) * floorf(sea_h * 0.10 / 3.0) * 3.0
		var gx := floorf((fmod(float(r * 173 + 60) + sin(_anim_t * 1.4 + float(r)) * 18.0, vs.x - 48.0)) / 3.0) * 3.0
		draw_rect(Rect2(gx, gy, 24.0, 3.0), Color("#FFF6DF") if (r % 2 == 0) else Color("#A8DCE0"), true)
	var sand_y := floorf((vs.y - vs.y * 0.10) / 3.0) * 3.0
	draw_rect(Rect2(0.0, sand_y, vs.x, vs.y - sand_y), Color("#E6D5B8"), true)
	draw_rect(Rect2(0.0, sand_y, vs.x, 6.0), Color("#FAF5E8"), true)
