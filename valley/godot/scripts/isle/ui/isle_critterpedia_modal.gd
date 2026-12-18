extends Control
class_name IsleCritterpediaModal
## Cozy Rounded MaiBot Millennium 3-Tab Critterpedia App (Fish / Bugs / Sea Creatures).
## - Real 32x32 pixel silhouettes from IsleCritterSpriteForge for ALL uncaught species (zero sterile '?').
## - Living animated specimen showcase window (_process active ONLY while open):
##     * Caught Fish / Sea Creature: gentle sine swim bob + 3 slow rising translucent aqua bubbles
##     * Caught Bug: 4.5Hz 2-frame wing-flap animation + hover bob
## - Labeled fish morph pills (`常规/月白/墨影/流金`), unified Millennium pagination bar,
##   interactive KeycapState hover/press feedback, and tab SFX.
## - Strictly zero-overflow at 1320x828, 800x500, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleCritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")

signal closed()

const SILHOUETTE_MODULATE: Color = Color(0.26, 0.21, 0.19, 0.44)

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

const FISH_MORPH_PILLS: Array[Dictionary] = [
	{"label": "常规", "keys": ["classic", "normal"], "dot": Color("#7EA88E")},
	{"label": "月白", "keys": ["amber_sheen", "albino"], "dot": Color("#ECE7DA")},
	{"label": "墨影", "keys": ["midnight_gleam", "melanistic"], "dot": Color("#5B5754")},
	{"label": "流金", "keys": ["sakura_tint", "gold"], "dot": Color("#E4B64D")},
]

var db: IsleContentDBScript
var critterpedia: IsleCritterpediaScript
var clock: IsleClockScript
var thumb_baker: Variant = null

var is_open: bool = false
var _tab_id: String = "fish"
var _selected_id: String = ""
var _page: int = 0
var _is_compact: bool = false
var _anim_t: float = 0.0
var _tab_anim_elapsed: float = 1.0
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _cell_rects: Array[Dictionary] = []
var _pag_rects: Dictionary = {}


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)


func setup(p_db: IsleContentDBScript, p_critterpedia: IsleCritterpediaScript, p_clock: IsleClockScript, p_baker: Variant = null) -> void:
	db = p_db
	critterpedia = p_critterpedia
	clock = p_clock
	thumb_baker = p_baker


func open_modal(initial_tab: String = "fish") -> void:
	_tab_id = initial_tab if initial_tab in ["fish", "bug", "sea"] else "fish"
	is_open = true
	visible = true
	_page = 0
	_anim_t = 0.0
	_tab_anim_elapsed = 0.0
	_kstate.reset(self)
	_ensure_selection()
	_compute_layout()
	set_process(DisplayServer.get_name() != "headless")
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	set_process(false)
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _process(delta: float) -> void:
	if not is_open or not visible:
		set_process(false)
		return
	_anim_t += delta
	if _tab_anim_elapsed < IsleMotionScript.TAB_SWITCH_DUR_S:
		_tab_anim_elapsed += delta
	queue_redraw()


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


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	for ci in range(_cell_rects.size()):
		hits["cell_%d" % ci] = _cell_rects[ci]["rect"] as Rect2
	var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
	var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
	if pr.has_area():
		hits["pag_prev"] = pr
	if nr.has_area():
		hits["pag_next"] = nr
	return hits


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := minf(vs.x - 16.0, 512.0 if _is_compact else 846.0)
	var ph := minf(vs.y - 16.0, 336.0 if _is_compact else 524.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_y := py + pad
	var hdr_h := 24.0 if _is_compact else 30.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, hdr_y, close_w, hdr_h)

	var tab_gap_y := 7.0 if _is_compact else 10.0
	_tab_rects.clear()
	var tx := px + pad
	var ty := hdr_y + hdr_h + tab_gap_y
	var tw := 108.0 if _is_compact else 112.0
	var th := 24.0 if _is_compact else 28.0
	for _i in range(TABS.size()):
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + 8.0

	var body_y := ty + th + tab_gap_y
	var body_h := py + ph - pad - body_y
	var split_gap := 8.0 if _is_compact else 14.0
	var left_w := 248.0 if _is_compact else roundf((pw - pad * 2.0 - split_gap) * 0.57)

	_cell_rects.clear()
	var list := _current_list()
	var cols := 4 if _is_compact else 6
	var rows_vis := 4 if _is_compact else 5
	var per_page := cols * rows_vis
	var total_pages := maxi(1, int(ceil(float(list.size()) / float(per_page))))
	_page = clampi(_page, 0, total_pages - 1)
	var pag_reserve := (24.0 if _is_compact else 28.0) if total_pages > 1 else 0.0
	var gap := 4.0 if _is_compact else 6.0
	var lpad := 6.0 if _is_compact else 8.0
	var grid_w := left_w - lpad * 2.0
	var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((body_h - lpad * 2.0 - pag_reserve - gap * float(rows_vis - 1)) / float(rows_vis))
	var s0 := _page * per_page
	for k in range(mini(per_page, list.size() - s0)):
		var r_i := k / cols
		var c_i := k % cols
		var cd := list[s0 + k] as Dictionary
		_cell_rects.append({
			"rect": Rect2(px + pad + lpad + float(c_i) * (cw + gap), body_y + lpad + float(r_i) * (ch + gap), cw, ch),
			"id": String(cd["id"]),
		})


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_page += 1
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				var next_id := String(TABS[ti]["id"])
				if next_id != _tab_id:
					_tab_id = next_id
					_page = 0
					_tab_anim_elapsed = 0.0
					_ensure_selection()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event()
				return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp):
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		if nr.has_area() and nr.has_point(mp):
			_page += 1
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		for c in _cell_rects:
			if (c["rect"] as Rect2).has_point(mp):
				_selected_id = String(c["id"])
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw()
				accept_event()
				return


func _has_morph(collected: Array, keys: Array) -> bool:
	for k in keys:
		if collected.has(String(k)):
			return true
	return false


func _draw() -> void:
	if not is_open or db == null or critterpedia == null:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var pad := 10.0 if _is_compact else 16.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x
	var ph := _panel_rect.size.y

	var hdr_y := py + pad
	var hdr_h := 24.0 if _is_compact else 30.0
	var emb_h := 10.0 if _is_compact else 14.0
	var ew := M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(hdr_y + (hdr_h - (emb_h + 4.0)) * 0.5)), emb_h)
	var title_fsz := 12 if _is_compact else 16
	M.draw_text(self, f, Vector2(px + pad + ew + (8.0 if _is_compact else 10.0), M.text_baseline_y(hdr_y, hdr_h, title_fsz)), "生物图鉴", HORIZONTAL_ALIGNMENT_LEFT, -1, title_fsz, M.COL_INK_DEEP, true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# 3 Category Tabs with caught counters & level keycap feedback (never sunken for active)
	for ti in range(TABS.size()):
		var tid := String(TABS[ti]["id"])
		var active := (tid == _tab_id)
		var tk := "tab_%d" % ti
		var tot := db.fish.size() if tid == "fish" else (db.bugs.size() if tid == "bug" else db.sea_creatures.size())
		var got := critterpedia.count_caught_in_category(tid)
		var lbl := "%s %d/%d" % [String(TABS[ti]["label"]), got, tot] if tot > 0 else String(TABS[ti]["label"])
		M.draw_icon_keycap(
			self,
			_tab_rects[ti],
			String(TABS[ti]["icon"]),
			lbl,
			"mint" if active else "normal",
			_kstate.is_pressed(tk),
			_kstate.is_hovered(tk)
		)

	var tab_dy := IsleMotionScript.calc_tab_switch_offset_y(_tab_anim_elapsed)
	var tab_gap_y := 7.0 if _is_compact else 10.0
	var body_y := _tab_rects[0].end.y + tab_gap_y + tab_dy
	var body_h := py + ph - pad - (_tab_rects[0].end.y + tab_gap_y)
	var split_gap := 8.0 if _is_compact else 14.0
	var left_w := 248.0 if _is_compact else roundf((pw - pad * 2.0 - split_gap) * 0.57)
	var left_r := Rect2(px + pad, body_y, left_w, body_h)
	M.draw_lcd_screen(self, left_r, false, true)

	var right_x := left_r.end.x + split_gap
	var right_r := Rect2(right_x, body_y, px + pw - pad - right_x, body_h)
	M.draw_lcd_screen(self, right_r, false, true)

	# Specimen Grid: Real 32x32 Pixel Sprites (caught) & Authentic Warm Silhouettes (uncaught)!
	for ci in range(_cell_rects.size()):
		var c := _cell_rects[ci]
		var cr := Rect2((c["rect"] as Rect2).position + Vector2(0.0, tab_dy), (c["rect"] as Rect2).size)
		var cid := String(c["id"])
		var caught := critterpedia.has_caught(cid)
		var donated := critterpedia.is_donated(cid)
		var is_sel := (cid == _selected_id)
		var ck := "cell_%d" % ci
		var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		var tsz := floorf(minf(cf.size.x - 4.0, cf.size.y - 4.0))
		var trect := Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + (cf.size.y - tsz) * 0.5), tsz, tsz)
		if caught:
			var th: Texture2D = thumb_baker.get_thumb(cid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th == null:
				th = IsleCritterSpriteForgeScript.build_critter_texture(cid, db)
			if th != null:
				draw_texture_rect(th, trect, false)
			if donated:
				draw_rect(Rect2(cf.end.x - 9.0, cf.position.y + 3.0, 6.0, 6.0), M.COL_GOLD, true)
				draw_rect(Rect2(cf.end.x - 8.0, cf.position.y + 4.0, 4.0, 4.0), M.COL_LINE, false, 1.0)
		else:
			var sil_tex := IsleCritterSpriteForgeScript.build_critter_texture(cid, db)
			if sil_tex != null:
				draw_texture_rect(sil_tex, trect, false, SILHOUETTE_MODULATE)

	# Unified Millennium Hardware Pagination Bar
	var cols := 4 if _is_compact else 6
	var rows_vis := 4 if _is_compact else 5
	var total_pages := maxi(1, int(ceil(float(_current_list().size()) / float(cols * rows_vis))))
	var pag_h := 20.0 if _is_compact else 24.0
	_pag_rects = M.draw_pagination_bar(
		self,
		Rect2(left_r.position.x + 6.0, left_r.end.y - pag_h - 4.0, left_r.size.x - 12.0, pag_h),
		_page,
		total_pages,
		_is_compact,
		_kstate
	)

	# Right Living Specimen Showcase & Telemetry Pane
	if _selected_id.is_empty():
		return
	var def := db.get_fish(_selected_id) if _tab_id == "fish" else (db.get_bug(_selected_id) if _tab_id == "bug" else db.get_sea_creature(_selected_id))
	var caught_sel := critterpedia.has_caught(_selected_id)
	var entry := critterpedia.get_entry(_selected_id)
	var rpad := 10.0 if _is_compact else 16.0
	var sec_gap := 9.0 if _is_compact else 14.0
	var lbl_gap := 6.0
	var lbl_h := 12.0 if _is_compact else 14.0
	var rx := right_r.position.x + rpad
	var ry := right_r.position.y + rpad
	var rw := right_r.size.x - rpad * 2.0

	var pbox := 50.0 if _is_compact else 76.0
	var win_r := Rect2(rx, ry, pbox, pbox)
	_draw_living_specimen_window(win_r, _selected_id, caught_sel)

	var info_x := rx + pbox + (10.0 if _is_compact else 12.0)
	var info_w := rw - pbox - (10.0 if _is_compact else 12.0)
	var disp_nm := String(def.get("name", _selected_id)) if caught_sel else "未遇见"
	var name_sz := 12 if _is_compact else 16
	var nm_h := 16.0 if _is_compact else 24.0
	var sub_h := 16.0 if _is_compact else 20.0
	M.draw_text(self, f, Vector2(info_x, M.text_baseline_y(ry + (1.0 if _is_compact else 2.0), nm_h, name_sz)), M.fit_text_px(disp_nm, info_w, name_sz), HORIZONTAL_ALIGNMENT_LEFT, -1, name_sz, M.COL_INK_DEEP)
	var hab_s := String(HABITAT_ZH.get(String(def.get("habitat", "deep_sea" if _tab_id == "sea" else "")), "全岛外海" if _tab_id == "sea" else "海岛"))
	var price_s := "%d 铃钱" % int(def.get("price", 0)) if caught_sel else ("栖息：%s" % hab_s)
	if _tab_id == "sea" and not caught_sel:
		var spd_arr: Array[String] = ["静止", "慢速", "中速", "快速"]
		var spd_zh: String = spd_arr[clampi(int(def.get("speed", 1)), 0, 3)]
		var bub_zh := "单泡" if String(def.get("bubble", "pulse")) == "trickle" else ("连泡" if String(def.get("bubble", "pulse")) == "pulse" else "急泡")
		price_s = "线索：%s · %s" % [spd_zh, bub_zh]
	var l2_y := ry + (17.0 if _is_compact else 30.0)
	M.draw_text(self, f, Vector2(info_x, M.text_baseline_y(l2_y, sub_h, 12)), M.fit_text_px(price_s, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	if caught_sel:
		var don_txt := "已捐赠博物馆" if bool(entry.get("donated", false)) else ("最大 %.1f cm · %s" % [float(entry.get("max_cm", 0.0)), hab_s])
		if _tab_id == "sea":
			var spd_arr2: Array[String] = ["静止", "慢速", "中速", "快速"]
			var spd_zh2: String = spd_arr2[clampi(int(def.get("speed", 1)), 0, 3)]
			don_txt = "最大 %.1f cm · %s" % [float(entry.get("max_cm", 0.0)), spd_zh2]
		var l3_y := ry + (34.0 if _is_compact else 52.0)
		M.draw_text(self, f, Vector2(info_x, M.text_baseline_y(l3_y, sub_h, 12)), M.fit_text_px(don_txt, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if bool(entry.get("donated", false)) else M.COL_SCREEN_DIM)

	# 12-Month Seasonal Matrix (6x2)
	var m_lbl_y := ry + pbox + sec_gap
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(m_lbl_y, lbl_h, 12)), "出现月份", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var my := m_lbl_y + lbl_h + lbl_gap
	var hemi := clock.hemisphere if clock != null else "north"
	var cur_month := int(clock.get_datetime().get("month", 6)) if clock != null else 6
	var cur_hour := int(clock.get_datetime().get("hour", 10)) if clock != null else 10
	var active_ms := IsleContentDBScript.effective_months(def, hemi)
	var m_gap := 3.0 if _is_compact else 4.0
	var mcw := floorf((rw - m_gap * 5.0) / 6.0)
	var mch := 16.0 if _is_compact else 22.0
	for mi in range(12):
		var m_num := mi + 1
		var col_i := mi % 6
		var row_i := mi / 6
		var mr := Rect2(rx + float(col_i) * (mcw + m_gap), my + float(row_i) * (mch + m_gap), mcw, mch)
		var is_act := active_ms.has(m_num)
		draw_rect(mr, M.COL_ON if is_act else M.COL_SHELL, true)
		draw_rect(mr, M.COL_HOT if m_num == cur_month else M.COL_RULE, false, 2.0 if m_num == cur_month else 1.0)
		M.draw_text(self, f, Vector2(mr.position.x, M.text_baseline_y(mr.position.y, mr.size.y, 12)), "%d" % m_num, HORIZONTAL_ALIGNMENT_CENTER, mr.size.x, 12, M.COL_ON_INK if is_act else M.COL_SCREEN_DIM)

	# 24-Hour Active Band + Live Coral Hour Needle
	var h_lbl_y := my + mch * 2.0 + m_gap + sec_gap
	var hrs := def.get("hours", [0, 24]) as Array
	var hr_lbl := "出现时段 · 全天" if (hrs.size() >= 2 and int(hrs[0]) == 0 and int(hrs[1]) >= 24) else ("出现时段 · %02d:00–%02d:00" % [int(hrs[0]), int(hrs[1])])
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(h_lbl_y, lbl_h, 12)), M.fit_text_px(hr_lbl, rw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var hy := h_lbl_y + lbl_h + lbl_gap
	var band_h := 13.0 if _is_compact else 18.0
	var seg_w := rw / 24.0
	for h in range(24):
		var on_h := IsleContentDBScript.is_hour_in_window(h, hrs)
		draw_rect(Rect2(rx + float(h) * seg_w, hy, maxf(1.0, seg_w - 1.0), band_h), M.COL_METER if on_h else M.COL_METER_TRACK, true)
	var needle_x := roundf(rx + (float(cur_hour) + 0.5) * seg_w)
	draw_rect(Rect2(needle_x - 1.0, hy - 2.0, 2.0, band_h + 4.0), M.COL_HOT, true)

	# Labeled Fish Morph Pills (`常规 / 月白 / 墨影 / 流金`) + First-Caught / Museum Stamp Note
	var next_y := hy + band_h + sec_gap
	if caught_sel and _tab_id == "fish":
		var pill_h := 20.0 if _is_compact else 24.0
		if next_y + pill_h <= right_r.end.y - rpad + 2.0:
			var vars: Array = entry.get("variants", []) as Array
			var pgap := 4.0 if _is_compact else 6.0
			var pw_m := floorf((rw - pgap * 3.0) / 4.0)
			for vi in range(FISH_MORPH_PILLS.size()):
				var mp_d := FISH_MORPH_PILLS[vi]
				var has_v := _has_morph(vars, mp_d["keys"] as Array)
				var pr_m := Rect2(rx + float(vi) * (pw_m + pgap), next_y, pw_m, pill_h)
				var bg_c := Color("#FAF6EA") if has_v else Color("#ECE6D8")
				var bd_c := Color("#8AB896") if has_v else M.COL_RULE
				M._draw_round_box(self, pr_m, bg_c, bd_c, 1, int(pill_h * 0.45))
				var dot_c: Color = (mp_d["dot"] as Color) if has_v else Color("#C8C0AE")
				var dot_sz := 8.0
				var dot_gap := 6.0
				var lbl_m := M.fit_text_px(String(mp_d["label"]), maxf(12.0, pr_m.size.x - dot_sz - dot_gap - 6.0), 12)
				var unit_w := dot_sz + dot_gap + M.measure_text_px(lbl_m, 12)
				var dot_x := roundf(pr_m.position.x + maxf(3.0, (pr_m.size.x - unit_w) * 0.5))
				var dot_y := roundf(pr_m.position.y + (pill_h - dot_sz) * 0.5)
				draw_rect(Rect2(dot_x, dot_y, dot_sz, dot_sz), dot_c, true)
				draw_rect(Rect2(dot_x, dot_y, dot_sz, dot_sz), M.COL_LINE, false, 1.0)
				M.draw_text(
					self,
					f,
					Vector2(dot_x + dot_sz + dot_gap, M.text_baseline_y(pr_m.position.y, pill_h, 12)),
					lbl_m,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1.0,
					12,
					M.COL_INK_DEEP if has_v else M.COL_SCREEN_DIM
				)
			next_y += pill_h + sec_gap

	if caught_sel:
		var note_h := 20.0 if _is_compact else 24.0
		if next_y + note_h <= right_r.end.y - rpad + 2.0:
			var is_don := bool(entry.get("donated", false))
			var first_d := String(entry.get("first_caught_date", entry.get("first_caught", "")))
			var note_ic := "owl" if is_don else "stamp"
			var note_txt := "博物馆已收藏" if is_don else "首次遇见已收录"
			if not first_d.is_empty():
				note_txt = "%s · %s" % [note_txt, first_d]
			elif is_don and float(entry.get("max_cm", 0.0)) > 0.0:
				note_txt = "博物馆已收藏 · 最大 %.1f cm" % float(entry.get("max_cm", 0.0))
			M.draw_badge_pill(
				self,
				Rect2(rx, next_y, rw, note_h),
				note_ic,
				note_txt,
				Color("#EDF6EE") if is_don else Color("#F6F1E4"),
				Color("#A9D2B2") if is_don else Color("#D6CEBA"),
				M.COL_ACCENT_TEXT if is_don else M.COL_SCREEN_DIM,
				false
			)


func _draw_living_specimen_window(win_r: Rect2, cid: String, caught_sel: bool) -> void:
	var is_aqua := (_tab_id == "fish" or _tab_id == "sea")
	var bg_col := Color("#ECE5D4")
	var bd_col := M.COL_RULE
	if caught_sel:
		bg_col = Color("#D7EEF0") if is_aqua else Color("#E7F1DA")
		bd_col = Color("#8EBCC4") if is_aqua else Color("#9BB88A")
	M.draw_cozy_card(self, win_r, bg_col, bd_col, Color(0, 0, 0, 0), 3.0)

	if not caught_sel:
		var sil_t := IsleCritterSpriteForgeScript.build_critter_texture(cid, db)
		if sil_t != null:
			var pad_s := 5.0 if _is_compact else 8.0
			draw_texture_rect(sil_t, Rect2(win_r.position + Vector2(pad_s, pad_s), win_r.size - Vector2(pad_s * 2.0, pad_s * 2.0)), false, SILHOUETTE_MODULATE)
		return

	var pad_i := 5.0 if _is_compact else 8.0
	var sp_sz := win_r.size.x - pad_i * 2.0
	if is_aqua:
		# Subtle aqua water bands + 3 slow rising translucent pixel bubbles!
		draw_rect(Rect2(win_r.position.x + 3.0, win_r.position.y + 4.0, win_r.size.x - 6.0, 4.0), Color(0.95, 0.99, 1.0, 0.45), true)
		var bub_phases := [0.0, 0.36, 0.71]
		var bub_xs := [0.22, 0.74, 0.48]
		for bi in range(3):
			var u := fposmod(_anim_t * 0.34 + float(bub_phases[bi]), 1.0)
			var bx := roundf(win_r.position.x + win_r.size.x * float(bub_xs[bi]) + sin(_anim_t * 2.4 + float(bi) * 2.1) * 2.2)
			var by := roundf(win_r.end.y - 6.0 - u * (win_r.size.y - 12.0))
			var bsz := 3.0 if bi == 0 else 2.0
			var ba := clampf(sin(u * PI) * 0.72, 0.15, 0.72)
			draw_rect(Rect2(bx, by, bsz, bsz), Color(0.96, 0.99, 1.0, ba), true)

		var swim_y := sin(_anim_t * 2.6) * 2.5
		var swim_x := cos(_anim_t * 1.4) * 1.4
		var spr := IsleCritterSpriteForgeScript.build_critter_texture(cid, db)
		if spr != null:
			draw_texture_rect(
				spr,
				Rect2(roundf(win_r.position.x + pad_i + swim_x), roundf(win_r.position.y + pad_i + swim_y), sp_sz, sp_sz),
				false
			)
	else:
		# Caught Bug: 4.5Hz alternating 2-frame pixel wing-flap + gentle hover bob!
		var flap_frame := int(floor(_anim_t * 4.5)) % 2
		var hover_y := sin(_anim_t * 3.8) * 1.8
		var b_spr := IsleCritterSpriteForgeScript.build_critter_texture(cid, db, "", {}, flap_frame)
		if b_spr != null:
			draw_texture_rect(
				b_spr,
				Rect2(roundf(win_r.position.x + pad_i), roundf(win_r.position.y + pad_i + hover_y), sp_sz, sp_sz),
				false
			)
