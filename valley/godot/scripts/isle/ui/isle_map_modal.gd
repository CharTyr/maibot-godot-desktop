extends Control
class_name IsleMapModal
## MaiBot Millennium (千禧) Hardware Home Radar Map Console (Biome-Neutral: Ocean Island & Lake District):
## - Molded beige plastic chassis w/ 4-stripe retro emblem, cooling vents & engraved header
## - Dark oscilloscope bezel housing live 112x96 pixel terrain radar + pulsing Coral position beacon + coordinates
## - Recessed dot-matrix LCD legend panel + Mint mechanical minimap mode toggle keycap.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

signal minimap_mode_changed(mode: int)
signal closed()

const Yard = preload("res://scripts/isle/world/isle_personal_yard.gd")
const LANDMARKS := {"furn_plaza_stone_fountain": "石砌涌泉", "furn_south_wood_gazebo": "木敞亭", "furn_wisteria_pergola": "紫藤花廊", "furn_moss_stone_well": "古井", "furn_bamboo_water_spout": "竹筒石钵"}
var kernel_ref: Node
var show_yards := false
var show_acres := false
var selection := Vector2i(-1, -1)
var _yard_btn: MBtn
var _acre_btn: MBtn
var tile_map: IsleTileMapScript
var onboarding: IsleOnboardingScript
var is_tour_map: bool = false
var custom_island_name: String = ""
var player_cell: Vector2i = Vector2i(56, 60)
var minimap_mode: int = 0
var is_open: bool = false

var _map_tex: ImageTexture = null
var _map_img: Image = null
var _map_bytes: PackedByteArray = PackedByteArray()
var _cached_map_rev: String = ""
var _panel_rect: Rect2 = Rect2()
var _map_rect: Rect2 = Rect2()
var _legend_rect: Rect2 = Rect2()
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _pulse_t: float = 0.0
var _last_pulse_on: bool = true
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)
var _close_btn: MBtn
var _mode_btn: MBtn
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()
	set_process(false)

	_close_btn = MBtn.new("close", "关闭", "normal", Vector2(28, 26), true, "")
	_close_btn.pressed.connect(func() -> void: close_modal())
	add_child(_close_btn)

	_mode_btn = MBtn.new("map", "小地图显示模式", "mint", Vector2(168, 30), false, "小地图：常驻")
	_mode_btn.pressed.connect(func() -> void:
		minimap_mode = (minimap_mode + 1) % 3
		ValleyPocketUiTheme.play_sfx("tab", self)
		_sync_mode_label()
		minimap_mode_changed.emit(minimap_mode)
	)
	add_child(_mode_btn)
	_yard_btn = MBtn.new("", "显示庭院", "normal", Vector2(76, 24), false, "庭院:关")
	_acre_btn = MBtn.new("", "区块线", "normal", Vector2(76, 24), false, "区块线:关")
	add_child(_yard_btn)
	add_child(_acre_btn)
	_yard_btn.pressed.connect(func():
		show_yards = not show_yards
		_yard_btn.display_label = "庭院:开" if show_yards else "庭院:关"
		_yard_btn.queue_redraw()
		queue_redraw()
	)
	_acre_btn.pressed.connect(func():
		show_acres = not show_acres
		_acre_btn.display_label = "区块线:开" if show_acres else "区块线:关"
		_acre_btn.queue_redraw()
		queue_redraw()
	)
	resized.connect(func() -> void:
		_layout_dirty = true
		if is_open:
			_compute_layout()
			queue_redraw()
	)


func setup(p_map: IsleTileMapScript, p_onb: IsleOnboardingScript, p_is_tour: bool = false, p_custom_name: String = "") -> void:
	tile_map = p_map
	onboarding = p_onb
	is_tour_map = p_is_tour
	custom_island_name = p_custom_name
	_sync_mode_label()


func set_active_map(p_map: IsleTileMapScript, p_is_tour: bool = false, p_custom_name: String = "") -> void:
	tile_map = p_map
	is_tour_map = p_is_tour
	custom_island_name = p_custom_name
	if is_open:
		rebuild_texture()
		queue_redraw()


func _sync_mode_label() -> void:
	if _mode_btn == null:
		return
	var labels := ["小地图：常驻", "小地图：移动", "小地图：隐藏"]
	_mode_btn.display_label = labels[clampi(minimap_mode, 0, 2)]
	_mode_btn.queue_redraw()


func open_modal(p_cell: Vector2i) -> void:
	selection = Vector2i(-1, -1)
	player_cell = p_cell
	is_open = true
	visible = true
	_pulse_t = 0.0
	_last_pulse_on = true
	_kstate.reset(self)
	rebuild_texture()
	_layout_dirty = true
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
	ValleyPocketUiTheme.play_sfx("close", self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


static func _pack_tile_map_rgba(tm: IsleTileMapScript, buf: PackedByteArray) -> PackedByteArray:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var want_len := w * h * 4
	if buf.size() != want_len:
		buf.resize(want_len)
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
	var col_ridge3 := Color("#567465")
	var col_ridge2 := Color("#6B8976")
	var off := 0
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
				c = col_ridge3 if lv >= 3 else col_ridge2
			buf[off] = c.r8
			buf[off + 1] = c.g8
			buf[off + 2] = c.b8
			buf[off + 3] = 255
			off += 4
	var col_tree := Color("#548865")
	for p_v in tm.placements.values():
		var p := p_v as Dictionary
		var k := String(p.get("kind", ""))
		if is_lk and k.ends_with("_tree"):
			var tx_i := int(p.get("cx", 0))
			var tz_i := int(p.get("cz", 0))
			if tm.in_bounds(tx_i, tz_i):
				var toff := (tz_i * w + tx_i) * 4
				buf[toff] = col_tree.r8
				buf[toff + 1] = col_tree.g8
				buf[toff + 2] = col_tree.b8
				buf[toff + 3] = 255
		if LANDMARKS.has(p.get("item_id", "")):
			for dx in int(p.w):
				for dz in int(p.h):
					_pixel(buf, int(p.cx) + dx, int(p.cz) + dz, Color("#78D2DB") if p.item_id in ["furn_plaza_stone_fountain", "furn_bamboo_water_spout"] else Color("#AB7197"))
		if k in ["player_tent", "player_house", "villager_tent", "villager_house", "shop_t1", "shop_t2", "cabin", "tailor_shop", "cafe_cabin", "campsite"]:
			var px := int(p.get("cx", 0))
			var pz := int(p.get("cz", 0))
			var def_span := 4 if k in ["player_house", "shop_t1", "shop_t2", "cabin", "tailor_shop", "cafe_cabin"] else 3
			var bw := maxi(1, int(p.get("w", def_span)))
			var bh := maxi(1, int(p.get("h", def_span)))
			var tc := Color("#E4A876")
			if k == "player_tent" or k == "player_house":
				tc = Color("#F08A5D")
			elif k in ["shop_t1", "shop_t2", "cabin"] or (is_lk and k in ["villager_house", "villager_tent"]):
				tc = Color("#5F8EA8")
			elif k == "tailor_shop":
				tc = Color("#6E9B87")
			elif k == "cafe_cabin":
				tc = Color("#9E7652")
			elif k == "campsite":
				tc = Color("#D8A866")
			for dz in range(bh):
				for dx in range(bw):
					var bx := px + dx
					var bz := pz + dz
					if tm.in_bounds(bx, bz):
						var boff := (bz * w + bx) * 4
						buf[boff] = tc.r8
						buf[boff + 1] = tc.g8
						buf[boff + 2] = tc.b8
						buf[boff + 3] = 255
	for b in tm.bridges.values():
		var east: bool = b.dir in ["east", "west"]
		var deck := Color("#9EA4A8") if b.get("style", "") == "stone_bridge" else Color("#C89862")
		for i in clampi(int(b.span), 2, 5):
			for side in 2:
				var c := Yard.cell(b) + (Vector2i(i, side) if east else Vector2i(side, i))
				_pixel(buf, c.x, c.y, deck if side == 0 else deck.darkened(0.32))
	for r in tm.ramps.values():
		_pixel(buf, r.cx, r.cz, Color("#FFE3A3") if (int(r.cx) + int(r.cz)) % 2 == 0 else Color("#C59765"))
	return buf


static func _pixel(buf: PackedByteArray, x: int, z: int, color: Color) -> void:
	if IsleTileMapScript.in_bounds(x, z):
		var i := IsleTileMapScript.idx(x, z) * 4
		buf[i] = color.r8
		buf[i + 1] = color.g8
		buf[i + 2] = color.b8


func rebuild_texture() -> void:
	if tile_map == null:
		return
	var rev_key := "%d|%d|%d|%d|%d|%s" % [
		tile_map.get_instance_id(),
		tile_map.terrain_revision,
		tile_map.nav_revision,
		tile_map.semantic_revision,
		tile_map.placements.size(),
		"B" if tile_map.is_harbor_bay() else ("L" if tile_map.is_lake() else "I"),
	]
	if rev_key == _cached_map_rev and _map_tex != null:
		return
	_cached_map_rev = rev_key
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	_map_bytes = _pack_tile_map_rgba(tile_map, _map_bytes)
	if _map_img == null:
		_map_img = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, _map_bytes)
	else:
		_map_img.set_data(w, h, false, Image.FORMAT_RGBA8, _map_bytes)
	if _map_tex == null:
		_map_tex = ImageTexture.create_from_image(_map_img)
	else:
		_map_tex.update(_map_img)


static func render_tile_map_texture(tm: IsleTileMapScript) -> ImageTexture:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var bytes := _pack_tile_map_rgba(tm, PackedByteArray())
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes)
	return ImageTexture.create_from_image(img)


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	_is_compact = (_ui_tier != M.TIER_DESKTOP)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_tiny := (_ui_tier == M.TIER_TINY)

	var pw := minf(vs.x - 16.0, 516.0 if is_tiny else (588.0 if not is_desk else (720.0 if vs.x >= 780.0 else 612.0)))
	var ph := minf(vs.y - 16.0, 336.0 if not is_desk else (452.0 if vs.y >= 490.0 else 380.0))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if not is_desk else 14.0
	var hdr_h := 36.0 if not is_desk else 40.0
	var close_sz := Vector2(26.0, 24.0) if not is_desk else Vector2(28.0, 26.0)
	_close_btn.icon_only = true
	_close_btn.set_key_size(close_sz)
	_close_btn.position = Vector2(roundf(px + pw - pad - close_sz.x), roundf(py + (hdr_h - close_sz.y) * 0.5))

	var body_y := roundf(py + hdr_h + 8.0)
	var body_h := roundf(py + ph - pad - body_y)
	var gap := 10.0 if not is_desk else 12.0
	var min_leg_w := 158.0 if is_tiny else 184.0
	var max_mw := pw - pad * 2.0 - gap - min_leg_w
	# Preserve exact 112:96 aspect ratio for the inner radar map + 18px bottom scope readout strip
	var scope_footer := 18.0
	var avail_map_h := body_h - 10.0 - scope_footer
	var avail_map_w := max_mw - 10.0
	var scale_m := minf(avail_map_w / float(IsleTileMapScript.WIDTH), avail_map_h / float(IsleTileMapScript.HEIGHT))
	var inner_w := roundf(float(IsleTileMapScript.WIDTH) * scale_m)
	var inner_h := roundf(float(IsleTileMapScript.HEIGHT) * scale_m)
	var map_w := inner_w + 10.0
	var map_h := inner_h + 10.0 + scope_footer
	var map_y := roundf(body_y + (body_h - map_h) * 0.5)
	_map_rect = Rect2(roundf(px + pad), map_y, map_w, map_h)

	var lx := roundf(_map_rect.end.x + gap)
	var lw := roundf(px + pw - pad - lx)
	var btn_h := 28.0 if not is_desk else 30.0
	_mode_btn.set_key_size(Vector2(lw, btn_h))
	_mode_btn.position = Vector2(lx, roundf(py + ph - pad - btn_h))
	var split := floorf((lw - 4.0) / 2)
	_yard_btn.set_key_size(Vector2(split, 24))
	_acre_btn.set_key_size(Vector2(split, 24))
	_yard_btn.position = _mode_btn.position - Vector2(0, 28)
	_acre_btn.position = _yard_btn.position + Vector2(split + 4, 0)
	_legend_rect = Rect2(lx, body_y, lw, roundf(_yard_btn.position.y - body_y - 5.0))
	_layout_dirty = false
	_layout_vp_size = vs


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	var dt := minf(delta, 0.1)
	_pulse_t = fmod(_pulse_t + dt, 1024.0)
	var pulse_on := (int(floor(_pulse_t * 2.4)) % 2) == 0
	if pulse_on != _last_pulse_on:
		_last_pulse_on = pulse_on
		queue_redraw()


func radar_rect() -> Rect2:
	return Rect2(_map_rect.position + Vector2(5, 5), _map_rect.size - Vector2(10, 28))


func select_cell(at: Vector2, double_click: bool) -> void:
	var r := radar_rect()
	if tile_map == null or not r.has_point(at):
		return
	selection = Vector2i((at - r.position) / r.size * Vector2(IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT))
	queue_redraw()
	var k := kernel_ref
	if k == null or k.interior_stage.is_active or k.ui_root.dialogue.is_open or k.ui_root._room_wipe_active or k._startup_select_mode or k._checkin_vista_active:
		return
	if not double_click and not (k.terraforming.helmet_on or k.is_building_place_mode() or k.ui_root.is_modal_open("outdoor_decor_ui")):
		return
	k.camera_rig.set_follow_actor(false)
	k.camera_rig.focus_world_pos(tile_map.cell_center_world(selection.x, selection.y), false)
	close_modal()


func feature(c: Vector2i) -> String:
	if tile_map.is_bridge_cell(c.x, c.y):
		return "桥梁"
	if not tile_map.get_ramp_at(c.x, c.y).is_empty():
		return "坡道"
	var p := tile_map.get_any_placement_at(c.x, c.y)
	if not p.is_empty():
		var iid: String = p.get("item_id", "")
		if LANDMARKS.has(iid):
			return LANDMARKS[iid]
		if kernel_ref != null and kernel_ref.db.has_item(iid):
			return kernel_ref.db.get_item_name(iid)
		return {"player_tent":"帐篷", "player_house":"住宅", "villager_house":"搭档小屋", "rock":"矿石"}.get(p.kind, "林木" if p.kind.ends_with("_tree") else "地物")
	var g := tile_map.get_ground(c.x, c.y)
	return {IsleTileMapScript.Ground.SEA:"湖面" if tile_map.is_lake() else "海面", IsleTileMapScript.Ground.GRASS:"草地", IsleTileMapScript.Ground.BEACH:"沙滩", IsleTileMapScript.Ground.ROCK_SHORE:"礁岸", IsleTileMapScript.Ground.PLAZA:"广场", IsleTileMapScript.Ground.AIRPORT_DOCK:"码头", IsleTileMapScript.Ground.POND:"池塘", IsleTileMapScript.Ground.WATERFALL:"瀑布"}.get(g, "河流")


func _draw_grid(r: Rect2) -> void:
	var step := r.size / Vector2(IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT)
	if show_acres:
		var ink := Color("#FFF5D6", 0.65)
		for x in range(1, 7):
			var a := r.position + Vector2(step.x * 16 * x, 0)
			draw_dashed_line(a, a + Vector2(0, r.size.y), ink, 1, 2)
		for z in range(1, 6):
			var a := r.position + Vector2(0, step.y * 16 * z)
			draw_dashed_line(a, a + Vector2(r.size.x, 0), ink, 1, 2)
	if show_yards:
		var yards := Yard.derive(tile_map)
		for who in yards:
			var cells: Dictionary = yards[who].cells
			for c in cells:
				for dir in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					if cells.has(c + dir):
						continue
					var mid := r.position + (Vector2(c) + Vector2(0.5, 0.5) + Vector2(dir) * 0.5) * step
					var d := Vector2(-dir.y, dir.x) * step * 0.32
					draw_line(mid - d, mid + d, Yard.COLORS[who], 1.5)
	if selection.x >= 0:
		draw_rect(Rect2(r.position + Vector2(selection) * step, step).grow(1), Color("#FFF9D8"), false, 1)


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and radar_rect().has_point(mb.position):
			select_cell(mb.position, mb.double_click)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT or (mb.button_index == MOUSE_BUTTON_LEFT and not _panel_rect.has_point(mb.position)):
			close_modal()
			accept_event()


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_hb := tile_map != null and tile_map.is_harbor_bay()
	var is_lk := tile_map != null and tile_map.is_lake()
	var pad := 10.0 if not is_desk else 14.0
	var hdr_h := 36.0 if not is_desk else 40.0
	var iname := custom_island_name
	if iname.is_empty():
		if (is_tour_map or is_hb) and tile_map != null and not tile_map.island_name.is_empty():
			iname = tile_map.island_name
		elif onboarding != null and not onboarding.island_name.is_empty():
			iname = onboarding.island_name
		elif tile_map != null and not tile_map.island_name.is_empty():
			iname = tile_map.island_name
		else:
			iname = "MaiValley"

	# Biome tag pill right of title
	var bio_txt := ("海湾海港" if is_hb else ("素材离岛" if is_tour_map else ("湖区地貌" if is_lk else "海岛地貌")))
	var bio_w := roundf(M.measure_text_px(bio_txt, 12) + 46.0)
	var bio_h := 20.0 if not is_desk else 22.0
	var bio_r := Rect2(roundf(_close_btn.position.x - 8.0 - bio_w), roundf(_panel_rect.position.y + (hdr_h - bio_h) * 0.5), bio_w, bio_h)
	M.draw_badge_pill(self, bio_r, "passport" if is_hb else ("plane" if is_tour_map else ("water" if is_lk else "sun")), bio_txt, Color("#EAF4FA") if is_hb else (Color("#EBF5F2") if (is_lk or is_tour_map) else Color("#FDF5DF")), Color("#7EB0CE") if is_hb else (Color("#7DB5A8") if (is_lk or is_tour_map) else Color("#DEC27A")), Color("#285A7A") if is_hb else (Color("#2E645A") if (is_lk or is_tour_map) else Color("#7A591E")))

	# Header left: Rainbow emblem + title + groove
	var hx := roundf(_panel_rect.position.x + pad)
	var y_mid := roundf(_panel_rect.position.y + hdr_h * 0.5)
	var eh := 12.0 if is_desk else 10.0
	var ew := M.draw_rainbow_emblem(self, Vector2(hx, roundf(y_mid - (eh + 2.0) * 0.5)), eh)
	hx += ew + 7.0
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(_panel_rect.position.y, hdr_h, 12)), M.fit_text_px("%s · 地图" % iname, maxf(48.0, bio_r.position.x - hx - 8.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_engraved_groove(self, _panel_rect.position.x + 10.0, roundf(_panel_rect.position.y + hdr_h), _panel_rect.size.x - 20.0)

	# Dark Oscilloscope Radar Bezel around Live Terrain Map
	M.draw_lcd_screen(self, _map_rect, true, false)
	var inner := radar_rect()
	var clamped_pc := Vector2i(clampi(player_cell.x, 0, IsleTileMapScript.WIDTH - 1), clampi(player_cell.y, 0, IsleTileMapScript.HEIGHT - 1))
	if _map_tex != null:
		draw_texture_rect(_map_tex, inner, false)
		_draw_grid(inner)
		var px := roundf(inner.position.x + (float(clamped_pc.x) / float(IsleTileMapScript.WIDTH)) * inner.size.x)
		var py := roundf(inner.position.y + (float(clamped_pc.y) / float(IsleTileMapScript.HEIGHT)) * inner.size.y)
		var pulse_on := (int(floor(_pulse_t * 2.4)) % 2) == 0
		if pulse_on:
			M._draw_round_box(self, Rect2(px - 7.0, py - 7.0, 14.0, 14.0), Color("#FFFDF4", 0.35), Color("#FFFDF4", 0.72), 1, 7)
		M._draw_round_box(self, Rect2(px - 5.0, py - 5.0, 10.0, 10.0), Color("#FFFDF4"), M.COL_LINE, 1, 5)
		draw_rect(Rect2(px - 2.0, py - 2.0, 4.0, 4.0), M.COL_HOT, true)

	# Bottom oscilloscope coordinate bar
	var foot_y := inner.end.y + 2.0
	M.draw_led(self, Vector2(inner.position.x + 2.0, roundf(foot_y + 5.0)), true)
	var coord_s := "坐标 %02d, %02d" % [clamped_pc.x, clamped_pc.y]
	if selection.x >= 0:
		coord_s = M.fit_text_px("%d, %d · %s" % [selection.x, selection.y, feature(selection)], inner.size.x - 44, 12)
	M.draw_text(self, f, Vector2(inner.position.x + 12.0, M.text_baseline_y(foot_y, 16.0, 12)), coord_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#9AE0AE"))
	M.draw_text(self, f, Vector2(inner.position.x, M.text_baseline_y(foot_y, 16.0, 12)), "N ↑", HORIZONTAL_ALIGNMENT_RIGHT, inner.size.x - 2.0, 12, M.COL_SCOPE_INK)

	# Right Recessed Dot-Matrix LCD Legend Panel
	M.draw_lcd_screen(self, _legend_rect, false, true)
	var entries: Array[Dictionary] = []
	if is_hb:
		entries = [
			{"c": M.COL_HOT, "t": "当前位置"},
			{"c": Color("#D8A886"), "t": "海港广场"},
			{"c": Color("#B89268"), "t": "双泊位栈桥"},
			{"c": Color("#E8D8A8"), "t": "潮汐沙滩"},
			{"c": Color("#7BBFD6"), "t": "山涧溪潭"},
			{"c": Color("#567465"), "t": "北西松林山"},
		]
	elif is_tour_map:
		entries = [
			{"c": M.COL_HOT, "t": "当前位置"},
			{"c": Color("#9E7B56") if is_lk else Color("#B89268"), "t": "返航渡口" if is_lk else "停靠码头"},
			{"c": Color("#B8B8A4") if is_lk else Color("#E8D8A8"), "t": "湖岸浅滩" if is_lk else "海湾沙滩"},
			{"c": Color("#6CB4A8") if is_lk else Color("#7BBFD6"), "t": "河道湖泊"},
			{"c": Color("#567465") if is_lk else Color("#72A860"), "t": "林地山脊" if is_lk else "台地高崖"},
		]
	else:
		var has_cabin := false
		if tile_map != null:
			for pv in tile_map.placements.values():
				var kk := String((pv as Dictionary).get("kind", ""))
				if kk == "shop_t1" or kk == "cabin":
					has_cabin = true
					break
		entries = [
			{"c": M.COL_HOT, "t": "当前位置"},
			{"c": Color("#C9A688") if is_lk else Color("#D8A886"), "t": "家园广场"},
			{"c": Color("#9E7B56") if is_lk else Color("#B89268"), "t": "湖畔渡口" if is_lk else "海湾码头"},
			{"c": Color("#F08A5D"), "t": "我的住所"},
			{"c": Color("#5F8EA8") if (has_cabin or is_lk) else Color("#E4A876"), "t": "搭档小屋" if (has_cabin or is_lk) else "伙伴住所"},
			{"c": Color("#567465") if is_lk else Color("#72A860"), "t": "林地山脊" if is_lk else "台地高崖"},
		]
	var lx := _legend_rect.position.x
	var ly := _legend_rect.position.y
	var lw := _legend_rect.size.x
	var lh := _legend_rect.size.y
	M.draw_text(self, f, Vector2(lx + 10.0, M.text_baseline_y(ly + 6.0, 18.0, 12)), "图例说明", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	M.draw_hairline(self, lx + 10.0, ly + 26.0, lw - 20.0, false, Color("#E3DCC9"))

	var rows_top := ly + 32.0
	var avail_rows_h := maxf(40.0, lh - 38.0)
	var row_h := clampf(floorf(avail_rows_h / float(entries.size())), 15.0, 30.0)
	for i in range(entries.size()):
		var ey := roundf(rows_top + float(i) * row_h)
		if ey + 14.0 > ly + lh - 4.0:
			break
		var ed: Dictionary = entries[i]
		M._draw_round_box(self, Rect2(lx + 10.0, roundf(ey + (row_h - 10.0) * 0.5), 10.0, 10.0), ed["c"] as Color, M.COL_LINE, 1, 3)
		M.draw_text(self, f, Vector2(lx + 26.0, M.text_baseline_y(ey, row_h, 12)), M.fit_text_px(String(ed["t"]), lw - 34.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
