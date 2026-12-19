extends Control
class_name IsleMapModal
## MaiBot Millennium (千禧) Hardware Island Radar Map Console (1320x828 & 540x360 zero-overflow):
## - Molded beige plastic chassis w/ 4-stripe retro emblem, cooling vents & engraved header
## - Dark oscilloscope bezel housing live 112x96 pixel terrain radar + Coral position beacon
## - Recessed dot-matrix LCD legend panel + Mint mechanical minimap toggle keycap.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

signal minimap_mode_changed(mode: int)
signal closed()

var tile_map: IsleTileMapScript
var onboarding: IsleOnboardingScript
var player_cell: Vector2i = Vector2i(56, 60)
var minimap_mode: int = 0
var is_open: bool = false

var _map_tex: ImageTexture = null
var _panel_rect: Rect2 = Rect2()
var _map_rect: Rect2 = Rect2()
var _is_compact: bool = false
var _close_btn: MBtn
var _mode_btn: MBtn
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()

	_close_btn = MBtn.new("close", "关闭", "normal", Vector2(32, 30), true, "")
	_close_btn.pressed.connect(func() -> void: close_modal())
	add_child(_close_btn)

	_mode_btn = MBtn.new("map", "小地图", "mint", Vector2(180, 34), false, "常驻")
	_mode_btn.pressed.connect(func() -> void:
		minimap_mode = (minimap_mode + 1) % 3
		ValleyPocketUiTheme.play_sfx("tab", self)
		_sync_mode_label()
		minimap_mode_changed.emit(minimap_mode)
	)
	add_child(_mode_btn)


func setup(p_map: IsleTileMapScript, p_onb: IsleOnboardingScript) -> void:
	tile_map = p_map
	onboarding = p_onb
	_sync_mode_label()


func _sync_mode_label() -> void:
	if _mode_btn == null:
		return
	var labels := ["常驻", "移动", "隐藏"]
	_mode_btn.display_label = labels[clampi(minimap_mode, 0, 2)]
	_mode_btn.queue_redraw()


func open_modal(p_cell: Vector2i) -> void:
	player_cell = p_cell
	is_open = true
	visible = true
	_kstate.reset(self)
	rebuild_texture()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func rebuild_texture() -> void:
	if tile_map == null:
		return
	_map_tex = render_tile_map_texture(tile_map)


static func render_tile_map_texture(tm: IsleTileMapScript) -> ImageTexture:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var is_lk := tm.is_lake()
	var col_sea := Color("#54968E") if is_lk else Color("#6CA8C8")
	var col_river := Color("#6CB4A8") if is_lk else Color("#7BBFD6")
	var col_beach := Color("#B8B8A4") if is_lk else Color("#E8D8A8")
	var col_rock := Color("#7E8E86") if is_lk else Color("#8E969C")
	var col_l1 := Color("#72A670") if is_lk else Color("#86BA6E")
	var col_l2 := Color("#5D9062") if is_lk else Color("#72A860")
	var col_l3 := Color("#4A7856") if is_lk else Color("#5E9454")
	var col_plaza := Color("#C9A688") if is_lk else Color("#D8A886")
	var col_dock := Color("#9E7B56") if is_lk else Color("#B89268")
	var col_path := Color("#D6C6A4") if is_lk else Color("#DFC9A0")
	for z in range(h):
		for x in range(w):
			var g := tm.get_ground(x, z)
			var lv := tm.get_height(x, z)
			var c := col_sea
			match g:
				IsleTileMapScript.Ground.SEA: c = col_sea
				IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.POND, IsleTileMapScript.Ground.WATERFALL: c = col_river
				IsleTileMapScript.Ground.BEACH: c = col_beach
				IsleTileMapScript.Ground.ROCK_SHORE: c = col_rock
				IsleTileMapScript.Ground.PLAZA: c = col_plaza
				IsleTileMapScript.Ground.AIRPORT_DOCK: c = col_dock
				_:
					c = col_l3 if lv >= 3 else (col_l2 if lv == 2 else col_l1)
					if tm.get_path(x, z) != IsleTileMapScript.PathKind.NONE:
						c = col_path
			if tm.is_boundary_ridge(x, z):
				c = Color("#567465") if lv >= 3 else Color("#6B8976")
			img.set_pixel(x, z, c)
	for p_v in tm.placements.values():
		var p := p_v as Dictionary
		var k := String(p.get("kind", ""))
		if tm.is_lake() and k.ends_with("_tree"):
			img.set_pixel(int(p.cx), int(p.cz), Color("#548865"))
		if k == "player_tent" or k == "villager_tent":
			var px := int(p.get("cx", 0))
			var pz := int(p.get("cz", 0))
			var tc := Color("#F08A5D") if k == "player_tent" else Color("#E4A876")
			for dz in range(3):
				for dx in range(3):
					if tm.in_bounds(px + dx, pz + dz):
						img.set_pixel(px + dx, pz + dz, tc)
	return ImageTexture.create_from_image(img)


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := minf(vs.x - 16.0, 516.0 if _is_compact else 756.0)
	var ph := minf(vs.y - 16.0, 336.0 if _is_compact else 498.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)
	var pad := 10.0 if _is_compact else 16.0

	if _is_compact:
		_close_btn.icon_only = true
		_close_btn.set_key_size(Vector2(28.0, 26.0))
		_close_btn.position = Vector2(roundf(px + pw - pad - 28.0), roundf(py + 6.0))
		_map_rect = Rect2(roundf(px + pad), roundf(py + 45.0), 312.0, minf(265.0, ph - 55.0))
		_mode_btn.set_key_size(Vector2(166.0, 30.0))
		_mode_btn.position = Vector2(roundf(_map_rect.end.x + 10.0), roundf(py + ph - pad - 30.0))
	else:
		_close_btn.icon_only = true
		_close_btn.set_key_size(Vector2(32.0, 30.0))
		_close_btn.position = Vector2(roundf(px + pw - pad - 32.0), roundf(py + 10.0))
		var mh := minf(390.0, ph - 84.0)
		var mw := minf(456.0, roundf(mh * 112.0 / 96.0))
		_map_rect = Rect2(roundf(px + pad), roundf(py + 62.0), mw, mh)
		var mode_w := minf(218.0, px + pw - pad - (_map_rect.end.x + 16.0))
		_mode_btn.set_key_size(Vector2(maxf(120.0, mode_w), 36.0))
		_mode_btn.position = Vector2(roundf(_map_rect.end.x + 16.0), roundf(py + ph - pad - 38.0))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, {"map": _map_rect})
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or (mb.button_index == MOUSE_BUTTON_LEFT and not _panel_rect.has_point(mb.position)):
			close_modal()
			accept_event()


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var pad := 10.0 if _is_compact else 16.0
	var iname := onboarding.island_name if onboarding != null else "MaiValley"
	M.draw_module_header(self, _panel_rect, iname, f, _is_compact, _close_btn.position.x, true, true)

	# Dark Oscilloscope Radar Bezel around Live Terrain Map
	M.draw_lcd_screen(self, _map_rect, true, false)
	if _map_tex != null:
		var inner := Rect2(_map_rect.position + Vector2(5.0, 5.0), _map_rect.size - Vector2(10.0, 10.0))
		draw_texture_rect(_map_tex, inner, false)
		var px := roundf(inner.position.x + (float(player_cell.x) / float(IsleTileMapScript.WIDTH)) * inner.size.x)
		var py := roundf(inner.position.y + (float(player_cell.y) / float(IsleTileMapScript.HEIGHT)) * inner.size.y)
		M._draw_round_box(self, Rect2(px - 5.0, py - 5.0, 10.0, 10.0), Color("#FFFDF4"), M.COL_LINE, 1, 5)
		draw_rect(Rect2(px - 2.0, py - 2.0, 4.0, 4.0), M.COL_HOT, true)

	# Right Recessed Dot-Matrix LCD Legend Panel
	var lx := roundf(_map_rect.end.x + (10.0 if _is_compact else 16.0))
	var ly := roundf(_map_rect.position.y)
	var lw := roundf(_panel_rect.end.x - pad - lx)
	var lh := roundf(_mode_btn.position.y - ly - 10.0)
	M.draw_lcd_screen(self, Rect2(lx, ly, lw, lh), false, true)
	var entries := [
		{"c": M.COL_HOT, "t": "位置"},
		{"c": Color("#D8A886"), "t": "广场"},
		{"c": Color("#B89268"), "t": "航空港"},
		{"c": Color("#F08A5D"), "t": "我的帐篷"},
		{"c": Color("#E4A876"), "t": "伙伴帐篷"},
		{"c": Color("#87AB6B"), "t": "高崖"},
	]
	var row_h := 24.0 if _is_compact else 30.0
	for i in range(entries.size()):
		var ey := ly + 12.0 + float(i) * row_h
		if ey + 14.0 > ly + lh:
			break
		var ed: Dictionary = entries[i] as Dictionary
		M._draw_round_box(self, Rect2(lx + 10.0, ey + 2.0, 10.0, 10.0), ed["c"] as Color, M.COL_LINE, 1, 3)
		M.draw_text(self, f, Vector2(lx + 26.0, M.text_baseline_y(ey, 14.0, 12)), String(ed["t"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
