extends Control
class_name IsleAirportModal
## Cozy Rounded Millennium Water Terminal Boarding Modal (水上航站 · 素材远行).
## 3-Tier responsive (Desktop 660x414+, Wide-Short 640x360, Compact 540x360), <= 2 Layers,
## crisp 12px integer typography, tactile KeycapState, biome-neutral for Island & Lake District.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleMysteryTourScript = preload("res://scripts/isle/facilities/isle_mystery_tour.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")

signal depart_tour_requested()
signal return_home_requested()
signal closed()

var pockets: IslePocketsScript
var mystery_tour: IsleMysteryTourScript
var villagers: IsleVillagersScript
var tile_map: Variant = null

var is_open: bool = false
var _tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


func setup(p_pockets: IslePocketsScript, p_tour: IsleMysteryTourScript, p_vil: IsleVillagersScript, p_tile_map: Variant = null) -> void:
	pockets = p_pockets
	mystery_tour = p_tour
	villagers = p_vil
	if p_tile_map != null:
		tile_map = p_tile_map


func open_modal() -> void:
	is_open = true
	visible = true
	_kstate.reset(self)
	_layout_dirty = true
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	IsleMotionScript.animate_modal_open(self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _collect_hit_rects() -> Dictionary:
	return {
		"close": _close_rect,
		"cta": _cta_rect,
	}


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 860.0 and vs.y >= 520.0)
	var pw := minf(vs.x - 16.0, 492.0 if _is_compact else (540.0 if _tier == M.TIER_WIDE_SHORT else (580.0 if is_large else 548.0)))
	var ph := minf(vs.y - 16.0, 290.0 if _is_compact else (306.0 if _tier == M.TIER_WIDE_SHORT else (336.0 if is_large else 318.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else (14.0 if not is_large else 16.0)
	var cw := 26.0 if not is_large else 32.0
	var ch := 24.0 if not is_large else 30.0
	_close_rect = Rect2(px + pw - pad - cw, py + (8.0 if not is_large else 10.0), cw, ch)

	var top_y := py + (44.0 if not is_large else 58.0)
	var foot_h := 28.0 if not is_large else 34.0
	var foot_y := py + ph - pad - foot_h
	_lcd_rect = Rect2(px + pad, top_y, pw - pad * 2.0, foot_y - top_y - (8.0 if not is_large else 12.0))
	var cta_w := 148.0 if _is_compact else (164.0 if not is_large else 184.0)
	_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)
	_layout_dirty = false
	_layout_vp_size = vs


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			ValleyPocketUiTheme.play_sfx("close", self)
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
				ValleyPocketUiTheme.play_sfx("deny", self)
			accept_event()


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 520.0)
	var pr := _panel_rect
	var close_r := _close_rect
	var lcd_r := _lcd_rect
	var cta_r := _cta_rect

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, pr, true, M.COL_PANEL)
	var on_tour := (mystery_tour != null and mystery_tour.is_active)
	var is_lake: bool = (tile_map != null and tile_map.has_method("is_lake") and bool(tile_map.call("is_lake"))) or (villagers != null and villagers.cabin != null and bool(villagers.cabin.is_lake))
	M.draw_module_header(self, pr, "湖畔渡船" if is_lake else "水上飞机", f, not is_large, close_r.position.x - 10.0, true, is_large)
	M.draw_icon_keycap(self, close_r, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, lcd_r, false, true)
	var pad_x := 14.0 if not is_large else 20.0
	var px0 := lcd_r.position.x + pad_x
	var rw := lcd_r.size.x - pad_x * 2.0

	var t_cnt := pockets.count_item("nook_miles_ticket") if pockets != null else 0
	var is_manager_only := (villagers != null and villagers.manager_only)
	var has_plot := (not is_manager_only) and villagers != null and villagers.has_empty_plot()

	if on_tour:
		var iname := String(mystery_tour.tour_info.get("name", "素材秘境"))
		var med_sz := 42.0 if not is_large else 48.0
		var stack_h := med_sz + 10.0 + 18.0 + 6.0 + 16.0
		var sy0 := roundf(lcd_r.position.y + (lcd_r.size.y - stack_h) * 0.5)
		var med_r := Rect2(roundf(lcd_r.position.x + (lcd_r.size.x - med_sz) * 0.5), sy0, med_sz, med_sz)
		M.draw_cozy_card(self, med_r, Color("#EAF4FA"), Color("#94BFD8"), Color("#C5DFEE"), 4.0)
		var ic_p := M.get_duotone_icon("plane", 24, false)
		if ic_p != null:
			draw_texture(ic_p, Vector2(roundf(med_r.position.x + (med_sz - 24.0) * 0.5), roundf(med_r.position.y + (med_sz - 24.0) * 0.5)))
		M.draw_text(self, f, Vector2(px0, M.text_baseline_y(med_r.end.y + 10.0, 18.0, 12)), iname, HORIZONTAL_ALIGNMENT_CENTER, rw, 12, M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(px0, M.text_baseline_y(med_r.end.y + 32.0, 16.0, 12)), "随时可乘渡船返回家园" if is_lake else "随时可搭乘水上飞机返回家园", HORIZONTAL_ALIGNMENT_CENTER, rw, 12, M.COL_SCREEN_DIM)
		var foot_pill := Rect2(lcd_r.position.x, cta_r.position.y, cta_r.position.x - lcd_r.position.x - 10.0, cta_r.size.y)
		M.draw_badge_pill(self, foot_pill, "plane", "远行途中 · 可随时返航", Color("#EAF4FA"), Color("#94BFD8"), M.COL_INK_DEEP)
		M.draw_icon_keycap(self, cta_r, "home", "返航", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
	else:
		var hdr_h := 28.0 if not is_large else 32.0
		var g1 := 10.0 if not is_large else 14.0
		var g2 := 12.0 if not is_large else 16.0
		var sh := 56.0 if not is_large else 68.0
		var total_h := hdr_h + g1 + 1.0 + g2 + sh
		var sy0 := roundf(lcd_r.position.y + (lcd_r.size.y - total_h) * 0.5)

		var ic_r := M.get_duotone_icon("plane", 24, false)
		if ic_r != null:
			draw_texture(ic_r, Vector2(px0, roundf(sy0 + (hdr_h - 24.0) * 0.5)))
		M.draw_text(self, f, Vector2(px0 + 32.0, M.text_baseline_y(sy0, hdr_h, 12)), "前往素材岛" if not is_lake else "乘船去素材岛", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		var sub_r := Rect2(lcd_r.end.x - pad_x - 138.0, sy0 + 3.0, 138.0, hdr_h - 6.0)
		M.draw_badge_pill(self, sub_r, "sparkle", "采集稀缺资源", Color("#F7F2E2"), M.COL_RULE, M.COL_SCREEN_DIM)

		var hl_y := sy0 + hdr_h + g1
		M.draw_hairline(self, px0, hl_y, rw)

		var stat_y := hl_y + 1.0 + g2
		var sw := floorf((rw - 12.0) * 0.5)
		M.draw_stat_tile(self, Rect2(px0, stat_y, sw, sh), "ticket", "远行券", "%d 张" % t_cnt, M.COL_ACCENT_TEXT if t_cnt > 0 else M.COL_HOT_SIDE, _is_compact)
		if is_manager_only:
			M.draw_stat_tile(self, Rect2(px0 + sw + 12.0, stat_y, rw - sw - 12.0, sh), "map", "出行目的", "素材岛 · 可出发", M.COL_ACCENT_TEXT, _is_compact)
		else:
			M.draw_stat_tile(self, Rect2(px0 + sw + 12.0, stat_y, rw - sw - 12.0, sh), "home", "宅地空位", "空宅地" if has_plot else "已住满", M.COL_ACCENT_TEXT if has_plot else M.COL_SCREEN_DIM, _is_compact)

		var foot_pill := Rect2(lcd_r.position.x, cta_r.position.y, cta_r.position.x - lcd_r.position.x - 10.0, cta_r.size.y)
		var tip_s := ("消耗 1 张远行券立即启程" if is_lake else "消耗 1 张远行券立即起飞") if t_cnt > 0 else "需持有远行券方可出发"
		M.draw_badge_pill(self, foot_pill, "ticket", tip_s, Color("#F3EFE2"), M.COL_RULE, M.COL_SCREEN_INK if t_cnt > 0 else M.COL_SCREEN_DIM)
		M.draw_icon_keycap(self, cta_r, "plane", "出发", "coral" if t_cnt > 0 else "locked", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
