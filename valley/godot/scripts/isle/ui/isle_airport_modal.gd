extends Control
class_name IsleAirportModal
## Cozy Rounded Millennium Harbor Seaplane Boarding Modal (晴风航空港 · 海燕机长).
## Dual-res (1320x828: 560x316; 540x360: 492x284), <= 2 Layers, single Coral CTA, zero dev jargon!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleMysteryTourScript = preload("res://scripts/isle/facilities/isle_mystery_tour.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")

signal depart_tour_requested()
signal return_home_requested()
signal closed()

var pockets: IslePocketsScript
var mystery_tour: IsleMysteryTourScript
var villagers: IsleVillagersScript

var is_open: bool = false
var _is_compact: bool = false
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_pockets: IslePocketsScript, p_tour: IsleMysteryTourScript, p_vil: IsleVillagersScript) -> void:
	pockets = p_pockets
	mystery_tour = p_tour
	villagers = p_vil


func open_modal() -> void:
	is_open = true
	visible = true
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


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := 492.0 if _is_compact else 560.0
	var ph := 284.0 if _is_compact else 316.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)
	var pad := 10.0 if _is_compact else 16.0
	var cw := 26.0 if _is_compact else 32.0
	var ch := 24.0 if _is_compact else 30.0
	_close_rect = Rect2(px + pw - pad - cw, py + (6.0 if _is_compact else 10.0), cw, ch)
	var top_y := py + (40.0 if _is_compact else 56.0)
	var foot_h := 28.0 if _is_compact else 36.0
	var foot_y := py + ph - pad - foot_h
	_lcd_rect = Rect2(px + pad, top_y, pw - pad * 2.0, foot_y - top_y - (8.0 if _is_compact else 12.0))
	var cta_w := 148.0 if _is_compact else 188.0
	_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		if _cta_rect.has_point(mp):
			var on_tour := (mystery_tour != null and mystery_tour.is_active)
			if on_tour:
				ValleyPocketUiTheme.play_sfx("confirm", self)
				close_modal()
				return_home_requested.emit()
			elif pockets != null and pockets.count_item("nook_miles_ticket") >= 1:
				ValleyPocketUiTheme.play_sfx("confirm", self)
				close_modal()
				depart_tour_requested.emit()
			else:
				ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event()


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	var on_tour := (mystery_tour != null and mystery_tour.is_active)
	var hdr := "返航登机" if on_tour else "晴风航空港"
	M.draw_module_header(self, _panel_rect, hdr, f, _is_compact, _close_rect.position.x - 10.0, true, not _is_compact)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal")

	M.draw_lcd_screen(self, _lcd_rect, false, true)
	var px0 := _lcd_rect.position.x + (12.0 if _is_compact else 18.0)
	var py0 := _lcd_rect.position.y + (12.0 if _is_compact else 18.0)
	var rw := _lcd_rect.size.x - (24.0 if _is_compact else 36.0)

	var t_cnt := pockets.count_item("nook_miles_ticket") if pockets != null else 0
	var tours_n := mystery_tour.tours_taken if mystery_tour != null else 0
	var has_plot := villagers != null and villagers.has_empty_plot()

	if on_tour:
		var iname := String(mystery_tour.tour_info.get("name", "素材离岛"))
		M.draw_text(self, f, Vector2(px0, py0 + 20.0), iname, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP)
		M.draw_badge_pill(self, Rect2(px0, py0 + 48.0, rw, 26.0), "plane", "海燕机长待命", Color("#EDF6EE"), M.COL_METER, M.COL_ACCENT_TEXT)
		M.draw_badge_pill(self, Rect2(_lcd_rect.position.x, _cta_rect.position.y, _cta_rect.position.x - _lcd_rect.position.x - 8.0, _cta_rect.size.y), "home", "返航", Color("#F3EFE2"), M.COL_RULE, M.COL_INK_DEEP)
		M.draw_icon_keycap(self, _cta_rect, "home", "返回本岛", "coral")
	else:
		M.draw_text(self, f, Vector2(px0, py0 + 18.0), "素材离岛航线", HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP)
		var stat_y := _lcd_rect.end.y - (52.0 if _is_compact else 64.0)
		var sw := floorf((rw - 10.0) * 0.5)
		var sh := 42.0 if _is_compact else 50.0
		M.draw_stat_tile(self, Rect2(px0, stat_y, sw, sh), "ticket", "旅行券", "%d 张" % t_cnt, M.COL_ACCENT_TEXT if t_cnt > 0 else M.COL_HOT_SIDE, _is_compact)
		M.draw_stat_tile(self, Rect2(px0 + sw + 10.0, stat_y, sw, sh), "plane", "离岛航次", "%d 次 · %s" % [tours_n, "空宅地" if has_plot else "已满"], M.COL_INK_DEEP, _is_compact)

		var foot_txt := "需旅行券（2,000 里）" if t_cnt == 0 else "随时起飞"
		M.draw_badge_pill(self, Rect2(_lcd_rect.position.x, _cta_rect.position.y, _cta_rect.position.x - _lcd_rect.position.x - 8.0, _cta_rect.size.y), "ticket", foot_txt, Color("#F3EFE2"), M.COL_RULE, M.COL_SCREEN_INK)
		M.draw_icon_keycap(self, _cta_rect, "plane", "凭券起飞", "coral" if t_cnt > 0 else "locked")
