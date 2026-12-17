extends Control
class_name IsleCritterpediaModal
## Cozy Rounded MaiBot Millennium 3-Tab Critterpedia App (Fish / Bugs / Sea Creatures).
## Features real 3D model specimen thumbnails, 12-month seasonal availability matrix,
## 24-hour active band with live Coral clock needle, museum owl stamp, and 4 color-variant dots!
## Strictly zero-overflow at both 1320x828 and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")

signal closed()

const TABS: Array[Dictionary] = [
	{"id": "fish", "label": "鱼类", "icon": "fish"},
	{"id": "bug", "label": "昆虫", "icon": "butterfly"},
	{"id": "sea", "label": "海产", "icon": "snorkel"},
]

const HABITAT_ZH := {
	"river": "溪流",
	"pond": "池塘",
	"clifftop": "悬崖河",
	"river_mouth": "河口",
	"sea": "大海",
	"pier": "栈桥",
	"deep_sea": "全岛外海",
	"flying": "空中飞行",
	"flowers": "花丛",
	"trees": "树干",
	"stumps": "树桩",
	"rocks": "岩石",
	"water_surface": "水面",
	"ground": "草地地面",
}

const VARIANT_COLORS: Array[Color] = [
	Color("#7EA88E"),
	Color("#E6B84C"),
	Color("#E892A2"),
	Color("#5B78A8"),
]

var db: IsleContentDBScript
var critterpedia: IsleCritterpediaScript
var clock: IsleClockScript
var thumb_baker: Variant = null

var is_open: bool = false
var _tab_id: String = "fish"
var _selected_id: String = ""
var _scroll_row: int = 0
var _is_compact: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _cell_rects: Array[Dictionary] = []
var _scroll_up_rect: Rect2 = Rect2()
var _scroll_dn_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: IsleContentDBScript, p_critterpedia: IsleCritterpediaScript, p_clock: IsleClockScript, p_baker: Variant = null) -> void:
	db = p_db
	critterpedia = p_critterpedia
	clock = p_clock
	thumb_baker = p_baker


func open_modal(initial_tab: String = "fish") -> void:
	_tab_id = initial_tab if initial_tab in ["fish", "bug", "sea"] else "fish"
	is_open = true
	visible = true
	_scroll_row = 0
	_ensure_selection()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _current_list() -> Array:
	if db == null:
		return []
	if _tab_id == "fish":
		return db.fish
	if _tab_id == "bug":
		return db.bugs
	return db.sea_creatures


func _ensure_selection() -> void:
	var arr := _current_list()
	for x in arr:
		if String((x as Dictionary).get("id", "")) == _selected_id:
			return
	_selected_id = String((arr[0] as Dictionary).get("id", "")) if not arr.is_empty() else ""


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := 512.0 if _is_compact else 846.0
	var ph := 336.0 if _is_compact else 524.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 26.0 if _is_compact else 32.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h - 2.0)

	_tab_rects.clear()
	var tx := px + pad
	var ty := py + pad + hdr_h + 4.0
	var tw := 88.0 if _is_compact else 120.0
	var th := 22.0 if _is_compact else 26.0
	for _i in range(TABS.size()):
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + 6.0

	var body_y := ty + th + 6.0
	var body_h := py + ph - pad - body_y
	var left_w := 248.0 if _is_compact else 468.0

	_cell_rects.clear()
	var list := _current_list()
	var cols := 4 if _is_compact else 6
	var rows_vis := 4 if _is_compact else 5
	var max_scroll := maxi(0, int(ceil(float(list.size()) / float(cols))) - rows_vis)
	_scroll_row = clampi(_scroll_row, 0, max_scroll)
	var gap := 4.0 if _is_compact else 6.0
	var grid_w := left_w - 28.0
	var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((body_h - 12.0 - gap * float(rows_vis - 1)) / float(rows_vis))
	for r_i in range(rows_vis):
		for c_i in range(cols):
			var idx := (_scroll_row + r_i) * cols + c_i
			if idx >= list.size():
				break
			var cd := list[idx] as Dictionary
			_cell_rects.append({
				"rect": Rect2(px + pad + 6.0 + float(c_i) * (cw + gap), body_y + 6.0 + float(r_i) * (ch + gap), cw, ch),
				"id": String(cd["id"]),
			})
	_scroll_up_rect = Rect2(px + pad + left_w - 20.0, body_y + 6.0, 16.0, 24.0)
	_scroll_dn_rect = Rect2(px + pad + left_w - 20.0, body_y + body_h - 30.0, 16.0, 24.0)


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll_row = maxi(0, _scroll_row - 1); queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_row += 1; queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_tab_id = String(TABS[ti]["id"])
				_scroll_row = 0
				_ensure_selection()
				queue_redraw()
				accept_event()
				return
		if _scroll_up_rect.has_point(mp):
			_scroll_row = maxi(0, _scroll_row - 1); queue_redraw(); accept_event(); return
		if _scroll_dn_rect.has_point(mp):
			_scroll_row += 1; queue_redraw(); accept_event(); return
		for c in _cell_rects:
			if (c["rect"] as Rect2).has_point(mp):
				_selected_id = String(c["id"])
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw()
				accept_event()
				return


func _draw() -> void:
	if not is_open or db == null or critterpedia == null:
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
	var pw := _panel_rect.size.x
	var ph := _panel_rect.size.y

	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 4.0), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 32.0, py + pad + (16.0 if _is_compact else 19.0)), "生物图鉴", HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP, true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "neutral")

	# 3 Category Tabs with caught counters
	for ti in range(TABS.size()):
		var tid := String(TABS[ti]["id"])
		var active := (tid == _tab_id)
		var tf := M.draw_keycap(self, _tab_rects[ti], "mint" if active else "neutral", false, false)
		var icon_t := M.get_duotone_icon(String(TABS[ti]["icon"]), 12)
		draw_texture_rect(icon_t, Rect2(tf.position.x + 5.0, tf.position.y + 3.0, 12.0, 12.0), false)
		var tot := db.fish.size() if tid == "fish" else (db.bugs.size() if tid == "bug" else db.sea_creatures.size())
		var got := critterpedia.count_caught_in_category(tid)
		var lbl := "%s %d/%d" % [String(TABS[ti]["label"]), got, tot] if tot > 0 else String(TABS[ti]["label"])
		M.draw_text(self, f, Vector2(tf.position.x + 20.0, tf.position.y + 13.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, tf.size.x - 22.0, 12, M.COL_ON_INK if active else M.COL_INK)

	var body_y := _tab_rects[0].end.y + 6.0
	var body_h := py + ph - pad - body_y
	var left_w := 248.0 if _is_compact else 468.0
	var left_r := Rect2(px + pad, body_y, left_w, body_h)
	M.draw_lcd_screen(self, left_r, false, true)

	var right_x := left_r.end.x + (8.0 if _is_compact else 14.0)
	var right_r := Rect2(right_x, body_y, px + pw - pad - right_x, body_h)
	M.draw_lcd_screen(self, right_r, false, true)

	# Specimen Grid
	for c in _cell_rects:
		var cr := c["rect"] as Rect2
		var cid := String(c["id"])
		var caught := critterpedia.has_caught(cid)
		var donated := critterpedia.is_donated(cid)
		var is_sel := (cid == _selected_id)
		var cf := M.draw_keycap(self, cr, "mint" if is_sel else "neutral", false, false)
		if caught:
			var th: Texture2D = thumb_baker.get_thumb(cid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				var tsz := floorf(minf(cf.size.x - 4.0, cf.size.y - 4.0))
				draw_texture_rect(th, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + (cf.size.y - tsz) * 0.5), tsz, tsz), false)
			if donated:
				# Crisp golden owl museum stamp pip in top-right corner
				draw_rect(Rect2(cf.end.x - 9.0, cf.position.y + 3.0, 6.0, 6.0), M.COL_GOLD, true)
				draw_rect(Rect2(cf.end.x - 8.0, cf.position.y + 4.0, 4.0, 4.0), M.COL_LINE, false, 1.0)
		else:
			M.draw_text(self, f, Vector2(cf.position.x, roundf(cf.position.y + cf.size.y * 0.62)), "?", HORIZONTAL_ALIGNMENT_CENTER, cf.size.x, 12, M.COL_VENT)

	var suf := M.draw_keycap(self, _scroll_up_rect, "neutral", false, false)
	M.draw_text(self, f, Vector2(suf.position.x, suf.position.y + 13.0), "▲", HORIZONTAL_ALIGNMENT_CENTER, suf.size.x, 12, M.COL_INK)
	var sdf := M.draw_keycap(self, _scroll_dn_rect, "neutral", false, false)
	M.draw_text(self, f, Vector2(sdf.position.x, sdf.position.y + 13.0), "▼", HORIZONTAL_ALIGNMENT_CENTER, sdf.size.x, 12, M.COL_INK)

	# Detail Pane
	if _selected_id.is_empty():
		return
	var def := db.get_fish(_selected_id) if _tab_id == "fish" else (db.get_bug(_selected_id) if _tab_id == "bug" else db.get_sea_creature(_selected_id))
	var caught_sel := critterpedia.has_caught(_selected_id)
	var entry := critterpedia.get_entry(_selected_id)
	var rx := right_r.position.x + 8.0
	var ry := right_r.position.y + 8.0
	var rw := right_r.size.x - 16.0

	var pbox := 48.0 if _is_compact else 72.0
	draw_rect(Rect2(rx, ry, pbox, pbox), M.COL_SHELL, true)
	draw_rect(Rect2(rx, ry, pbox, pbox), M.COL_RULE, false, 1.0)
	if caught_sel:
		var thb: Texture2D = thumb_baker.get_thumb(_selected_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		if thb != null:
			draw_texture_rect(thb, Rect2(rx + 2.0, ry + 2.0, pbox - 4.0, pbox - 4.0), false)
	else:
		M.draw_text(self, f, Vector2(rx, ry + pbox * 0.60), "?", HORIZONTAL_ALIGNMENT_CENTER, pbox, 12, M.COL_VENT)

	var disp_nm := String(def.get("name", _selected_id)) if caught_sel else "未遇见"
	M.draw_text(self, f, Vector2(rx + pbox + 8.0, ry + 15.0), disp_nm, HORIZONTAL_ALIGNMENT_LEFT, rw - pbox - 8.0, 12, M.COL_SCREEN_INK)
	var hab_s := String(HABITAT_ZH.get(String(def.get("habitat", "deep_sea" if _tab_id == "sea" else "")), "全岛外海" if _tab_id == "sea" else "海岛"))
	var price_s := "%d 铃钱" % int(def.get("price", 0)) if caught_sel else ("栖息：%s" % hab_s)
	if _tab_id == "sea" and not caught_sel:
		var spd_arr: Array[String] = ["静止", "慢速", "中速", "快速"]
		var spd_zh: String = spd_arr[clampi(int(def.get("speed", 1)), 0, 3)]
		var bub_zh := "单泡" if String(def.get("bubble", "pulse")) == "trickle" else ("连泡" if String(def.get("bubble", "pulse")) == "pulse" else "急泡")
		price_s = "线索：%s · %s" % [spd_zh, bub_zh]
	M.draw_text(self, f, Vector2(rx + pbox + 8.0, ry + 31.0), M.fit_text_px(price_s, rw - pbox - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, rw - pbox - 8.0, 12, M.COL_SCREEN_DIM)
	if caught_sel:
		var don_txt := "已捐赠博物馆" if bool(entry.get("donated", false)) else ("最大 %.1f cm · %s" % [float(entry.get("max_cm", 0.0)), hab_s])
		if _tab_id == "sea":
			var spd_arr2: Array[String] = ["静止", "慢速", "中速", "快速"]
			var spd_zh2: String = spd_arr2[clampi(int(def.get("speed", 1)), 0, 3)]
			don_txt = "最大 %.1f cm · %s" % [float(entry.get("max_cm", 0.0)), spd_zh2]
		M.draw_text(self, f, Vector2(rx + pbox + 8.0, ry + 46.0 if not _is_compact else ry + 44.0), M.fit_text_px(don_txt, rw - pbox - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, rw - pbox - 8.0, 12, M.COL_ACCENT_TEXT if bool(entry.get("donated", false)) else M.COL_SCREEN_DIM)

	# 12-Month Seasonal Matrix (6x2)
	var my := ry + pbox + (14.0 if _is_compact else 20.0)
	M.draw_text(self, f, Vector2(rx, my), "出现月份", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	my += 6.0
	var hemi := clock.hemisphere if clock != null else "north"
	var cur_month := int(clock.get_datetime().get("month", 6)) if clock != null else 6
	var cur_hour := int(clock.get_datetime().get("hour", 10)) if clock != null else 10
	var active_ms := IsleContentDBScript.effective_months(def, hemi)
	var mcw := floorf((rw - 15.0) / 6.0)
	var mch := 16.0 if _is_compact else 22.0
	for mi in range(12):
		var m_num := mi + 1
		var col_i := mi % 6
		var row_i := mi / 6
		var mr := Rect2(rx + float(col_i) * (mcw + 3.0), my + float(row_i) * (mch + 3.0), mcw, mch)
		var is_act := active_ms.has(m_num)
		draw_rect(mr, M.COL_ON if is_act else M.COL_SHELL, true)
		draw_rect(mr, M.COL_HOT if m_num == cur_month else M.COL_RULE, false, 2.0 if m_num == cur_month else 1.0)
		M.draw_text(self, f, Vector2(mr.position.x, mr.position.y + (12.0 if _is_compact else 15.0)), "%d" % m_num, HORIZONTAL_ALIGNMENT_CENTER, mr.size.x, 12, M.COL_ON_INK if is_act else M.COL_SCREEN_DIM)

	# 24-Hour Active Band + Live Coral Hour Needle
	var hy := my + (mch + 3.0) * 2.0 + (11.0 if _is_compact else 16.0)
	var hrs := def.get("hours", [0, 24]) as Array
	var hr_lbl := "出现时段 · 全天" if (hrs.size() >= 2 and int(hrs[0]) == 0 and int(hrs[1]) >= 24) else ("出现时段 · %02d:00–%02d:00" % [int(hrs[0]), int(hrs[1])])
	M.draw_text(self, f, Vector2(rx, hy), hr_lbl, HORIZONTAL_ALIGNMENT_LEFT, rw, 12, M.COL_SCREEN_DIM)
	hy += 6.0
	var band_h := 14.0 if _is_compact else 18.0
	var seg_w := rw / 24.0
	for h in range(24):
		var on_h := IsleContentDBScript.is_hour_in_window(h, hrs)
		draw_rect(Rect2(rx + float(h) * seg_w, hy, maxf(1.0, seg_w - 1.0), band_h), M.COL_METER if on_h else M.COL_METER_TRACK, true)
	var needle_x := roundf(rx + (float(cur_hour) + 0.5) * seg_w)
	draw_rect(Rect2(needle_x - 1.0, hy - 2.0, 2.0, band_h + 4.0), M.COL_HOT, true)

	# 4-Variant Collector Pips
	if caught_sel:
		var vy := hy + band_h + (12.0 if _is_compact else 18.0)
		M.draw_text(self, f, Vector2(rx, vy + 10.0), "花纹收集", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		var vars: Array = entry.get("variants", []) as Array
		for vi in range(IsleCritterpediaScript.VARIANT_IDS.size()):
			var has_v := vars.has(IsleCritterpediaScript.VARIANT_IDS[vi])
			var vx := rx + 58.0 + float(vi) * 18.0
			draw_rect(Rect2(vx, vy + 1.0, 12.0, 12.0), VARIANT_COLORS[vi] if has_v else M.COL_SHELL, true)
			draw_rect(Rect2(vx, vy + 1.0, 12.0, 12.0), M.COL_LINE, false, 1.0)
