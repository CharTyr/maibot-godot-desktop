extends Control
class_name IsleMapModal
## MaiBot Millennium (千禧) Hardware Home Radar Map Console (Biome-Neutral: Ocean Island & Lake District):
## - Molded beige plastic chassis w/ 4-stripe retro emblem, cooling vents & engraved header
## - Dark oscilloscope bezel housing live 112x96 pixel terrain radar + Coral position beacon + coordinates
## - Recessed dot-matrix LCD legend panel + mechanical minimap mode toggle keycap.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const Raster = preload("res://scripts/isle/ui/isle_map_raster.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

signal minimap_mode_changed(mode: int)
signal closed()

const Yard = preload("res://scripts/isle/world/isle_personal_yard.gd")
const LANDMARKS = Raster.LANDMARKS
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
var _inspecting := false
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)
var _close_btn: MBtn
var _mode_btn: MBtn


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

	_mode_btn = MBtn.new("map", "小地图显示模式", "normal", Vector2(168, 30), false, "小地图：常驻")
	_mode_btn.pressed.connect(func() -> void:
		minimap_mode = (minimap_mode + 1) % 3
		ValleyPocketUiTheme.play_sfx("tab", self)
		_sync_mode_label()
		minimap_mode_changed.emit(minimap_mode)
	)
	add_child(_mode_btn)
	_yard_btn = MBtn.new("", "显示庭院", "normal", Vector2(76, 24), false, "庭院")
	_yard_btn.show_toggle_switch = true
	_yard_btn.toggle_on = show_yards
	_acre_btn = MBtn.new("", "区块线", "normal", Vector2(76, 24), false, "区块线")
	_acre_btn.show_toggle_switch = true
	_acre_btn.toggle_on = show_acres
	add_child(_yard_btn)
	add_child(_acre_btn)
	_yard_btn.pressed.connect(func():
		show_yards = not show_yards
		_yard_btn.toggle_on = show_yards
		_yard_btn.queue_redraw()
		queue_redraw()
	)
	_acre_btn.pressed.connect(func():
		show_acres = not show_acres
		_acre_btn.toggle_on = show_acres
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
	if tile_map != p_map:
		selection = Vector2i(-1, -1)
		_inspecting = false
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
	_inspecting = false
	rebuild_texture()
	_layout_dirty = true
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	set_process(false)
	_inspecting = false
	ValleyPocketUiTheme.play_sfx("close", self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


static func _pack_tile_map_rgba(tm: IsleTileMapScript, buf: PackedByteArray, season_id: String = "") -> PackedByteArray:
	Raster.paint_tiles(tm, buf, null, season_id)
	return buf


func _current_season_id() -> String:
	## Same source as the HUD minimap: the Harbor clock while on the Harbor, otherwise the island clock.
	if kernel_ref == null or not is_instance_valid(kernel_ref):
		return ""
	if kernel_ref.has_method("get_display_clock_snapshot"):
		var snap: Dictionary = kernel_ref.call("get_display_clock_snapshot") as Dictionary
		if snap.has("season_id"):
			return String(snap["season_id"])
	var clk: Variant = kernel_ref.get("clock")
	if clk != null and clk.has_method("get_season_id"):
		return String(clk.call("get_season_id"))
	return ""


func rebuild_texture() -> void:
	if tile_map == null:
		return
	var season_id := _current_season_id()
	var rev_key := "%d|%d|%d|%d|%d|%s|%s" % [
		tile_map.get_instance_id(),
		tile_map.terrain_revision,
		tile_map.nav_revision,
		tile_map.semantic_revision,
		tile_map.placements.size(),
		"B" if tile_map.is_harbor_bay() else ("L" if tile_map.is_lake() else "I"),
		season_id,
	]
	if rev_key == _cached_map_rev and _map_tex != null:
		return
	_cached_map_rev = rev_key
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	_map_bytes = _pack_tile_map_rgba(tile_map, _map_bytes, season_id)
	if _map_img == null:
		_map_img = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, _map_bytes)
	else:
		_map_img.set_data(w, h, false, Image.FORMAT_RGBA8, _map_bytes)
	if _map_tex == null:
		_map_tex = ImageTexture.create_from_image(_map_img)
	else:
		_map_tex.update(_map_img)


static func render_tile_map_texture(tm: IsleTileMapScript) -> ImageTexture:
	return Raster.tile_texture(_pack_tile_map_rgba(tm, PackedByteArray()))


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


func radar_rect() -> Rect2:
	return Rect2(_map_rect.position + Vector2(5, 5), _map_rect.size - Vector2(10, 28))


func select_cell(at: Vector2, double_click: bool) -> void:
	var r := radar_rect()
	if tile_map == null or not r.has_point(at):
		return
	selection = Vector2i((at - r.position) / r.size * Vector2(IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT))
	queue_redraw()
	var k := kernel_ref
	if k == null or k.is_interior_active() or k.ui_root.dialogue.is_open or k.ui_root._room_wipe_active or k._startup_select_mode or k._checkin_vista_active:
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
					draw_line(mid - d, mid + d, Yard.color_for(String(who)), 1.5)


func _cell_center(c: Vector2i) -> Vector2:
	var r := radar_rect()
	return r.position + (Vector2(c) + Vector2(0.5, 0.5)) * r.size / Vector2(IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT)


func _describe_area(c: Vector2i) -> String:
	## Human-readable place name for the bottom scope bar (replaces raw tile coordinates).
	if tile_map == null:
		return "家园"
	var is_hb := tile_map.is_harbor_bay()
	var is_lk := tile_map.is_lake()
	var g := tile_map.get_ground(c.x, c.y)
	if is_hb:
		if g == IsleTileMapScript.Ground.PLAZA:
			return "海港广场"
		if g == IsleTileMapScript.Ground.AIRPORT_DOCK:
			return "双泊位栈桥"
		if g == IsleTileMapScript.Ground.BEACH:
			return "潮汐沙滩"
		if g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND:
			return "山涧溪潭"
		if tile_map.get_height(c.x, c.y) >= 2:
			return "北西松林山"
		return "海港湾区"
	if is_tour_map:
		var dock_t := tile_map.get_airport_tile()
		if absi(c.x - dock_t.x) + absi(c.y - dock_t.y) <= 6 or g == IsleTileMapScript.Ground.AIRPORT_DOCK:
			return "返航渡口附近" if is_lk else "停靠码头附近"
		return feature(c)

	var best_lbl := ""
	var best_d := 9999
	for pv in tile_map.placements.values():
		var pd := pv as Dictionary
		var kk := String(pd.get("kind", ""))
		var iid := String(pd.get("item_id", ""))
		var pc := Vector2i(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
		var fw := maxi(1, int(pd.get("w", 1)))
		var fd := maxi(1, int(pd.get("d", 1)))
		var center := Vector2i(pc.x + fw / 2, pc.y + fd / 2)
		var dist := absi(c.x - center.x) + absi(c.y - center.y)
		if kk == "player_house" or kk == "player_tent":
			if dist <= 7 and dist < best_d:
				best_d = dist
				best_lbl = "我的住所附近"
		elif kk == "shop_t1" or kk == "cabin":
			if dist <= 7 and dist < best_d:
				best_d = dist
				best_lbl = "搭档小屋附近"
		elif kk == "villager_house":
			if dist <= 7 and dist < best_d:
				best_d = dist
				best_lbl = "伙伴住所附近"
		elif LANDMARKS.has(iid) and dist <= 4 and dist < best_d:
			best_d = dist
			best_lbl = "%s附近" % String(LANDMARKS[iid])
	if not best_lbl.is_empty():
		return best_lbl

	if g == IsleTileMapScript.Ground.PLAZA:
		return "家园广场"
	var plaza_o := tile_map.get_plaza_origin() + Vector2i(4, 3)
	if absi(c.x - plaza_o.x) + absi(c.y - plaza_o.y) <= 9:
		return "家园广场附近"
	var dock_c := tile_map.get_airport_tile()
	if g == IsleTileMapScript.Ground.AIRPORT_DOCK or absi(c.x - dock_c.x) + absi(c.y - dock_c.y) <= 7:
		return "湖畔渡口附近" if is_lk else "海湾码头附近"

	var dir_s := ""
	if c.y < 32:
		dir_s = "北侧"
	elif c.y > 68:
		dir_s = "南侧"
	elif c.x < 38:
		dir_s = "西侧"
	elif c.x > 74:
		dir_s = "东侧"
	var elev: int = tile_map.get_height(c.x, c.y)
	if elev >= 2:
		return dir_s + ("林地山脊" if is_lk else "台地高崖")
	return dir_s + feature(c)


func _draw_map_badge(at: Vector2, icon_name: String, bg: Color, rim: Color) -> void:
	var c := at.round()
	var br := Rect2(c - Vector2(7.0, 7.0), Vector2(14.0, 14.0))
	M._draw_round_box(self, br, bg, rim, 1, 4)
	var ic := M.get_duotone_icon(icon_name, 12, false)
	if ic != null:
		draw_texture(ic, (c - Vector2(6.0, 6.0)).round())


func _draw_map_landmarks(inner: Rect2, is_hb: bool, is_lk: bool, is_tour: bool) -> void:
	if tile_map == null:
		return
	var limits := inner.grow(-8.0)
	var plaza_o := tile_map.get_plaza_origin() + Vector2i(4, 3)
	if not is_tour and tile_map.in_bounds(plaza_o.x, plaza_o.y):
		var pp := _cell_center(plaza_o).clamp(limits.position, limits.end)
		_draw_map_badge(pp, "flag", Color("#FBF4E4"), Color("#8C6239"))
	var dock_c := tile_map.get_airport_tile()
	if tile_map.in_bounds(dock_c.x, dock_c.y):
		var dp := _cell_center(dock_c).clamp(limits.position, limits.end)
		_draw_map_badge(dp, "plane", Color("#EAF4FA"), Color("#4A7898"))
	if is_hb or is_tour:
		return
	for pv in tile_map.placements.values():
		var pd := pv as Dictionary
		var kk := String(pd.get("kind", ""))
		if kk not in ["player_house", "player_tent", "shop_t1", "cabin", "villager_house"]:
			continue
		var fw := maxi(1, int(pd.get("w", 1)))
		var fd := maxi(1, int(pd.get("d", 1)))
		var center := Vector2i(int(pd.get("cx", 0)) + fw / 2, int(pd.get("cz", 0)) + fd / 2)
		var bp := _cell_center(center).clamp(limits.position, limits.end)
		if kk == "player_house" or kk == "player_tent":
			_draw_map_badge(bp, "home", Color("#FDECE4"), Color("#B85A32"))
		elif kk == "shop_t1" or kk == "cabin":
			_draw_map_badge(bp, "shop", Color("#EAF3F8"), Color("#4A768F"))
		else:
			_draw_map_badge(bp, "tent", Color("#FBF2E2"), Color("#9A6B3A"))


func _draw_player_marker(at: Vector2) -> void:
	var center := at.round()
	M._draw_round_box(self, Rect2(center - Vector2(5, 5), Vector2(10, 10)), Color("#FFFDF4"), M.COL_INK_DEEP, 1, 5)
	draw_rect(Rect2(center - Vector2(2, 2), Vector2(4, 4)), M.COL_HOT)


func _draw_target(at: Vector2) -> void:
	# The hollow corners stay distinct even when the player occupies the selected cell.
	var center := at.round()
	var limits := radar_rect().grow(2)
	for dir in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var corner := Vector2(center + dir * 7.0).clamp(limits.position, limits.end - Vector2.ONE)
		var h := Rect2(corner, Vector2(-dir.x * 4, 0)).abs()
		var v := Rect2(corner, Vector2(0, -dir.y * 4)).abs()
		h.size += Vector2.ONE
		v.size += Vector2.ONE
		draw_rect(h.grow(1), M.COL_INK_DEEP)
		draw_rect(v.grow(1), M.COL_INK_DEEP)
		draw_rect(h, Color("#FFE68C"))
		draw_rect(v, Color("#FFE68C"))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseMotion and _inspecting:
		_inspecting = (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		if _inspecting and radar_rect().has_point(event.position):
			select_cell(event.position, false)
			accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_inspecting = false
		if mb.canceled or not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and radar_rect().has_point(mb.position):
			_inspecting = true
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
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(_panel_rect.position.y, hdr_h, 12)), M.fit_text_px(iname, maxf(48.0, bio_r.position.x - hx - 8.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_engraved_groove(self, _panel_rect.position.x + 10.0, roundf(_panel_rect.position.y + hdr_h), _panel_rect.size.x - 20.0)

	# Dark Oscilloscope Radar Bezel around Live Terrain Map
	M.draw_lcd_screen(self, _map_rect, true, false)
	var inner := radar_rect()
	var clamped_pc := Vector2i(clampi(player_cell.x, 0, IsleTileMapScript.WIDTH - 1), clampi(player_cell.y, 0, IsleTileMapScript.HEIGHT - 1))
	if _map_tex != null:
		draw_texture_rect(_map_tex, inner, false)
		_draw_grid(inner)
		_draw_map_landmarks(inner, is_hb, is_lk, is_tour_map)
		_draw_player_marker(_cell_center(clamped_pc))
		if selection.x >= 0:
			_draw_target(_cell_center(selection))

	# Bottom oscilloscope place-name bar (replaces raw tile coordinates with human-readable area name)
	var foot_y := inner.end.y + 2.0
	M.draw_led(self, Vector2(inner.position.x + 2.0, roundf(foot_y + 5.0)), true)
	var area_s := "当前 · %s" % _describe_area(clamped_pc)
	var area_ink := Color("#9AE0AE")
	if selection.x >= 0:
		area_s = "选中 · %s" % _describe_area(selection)
		area_ink = Color("#FFE68C")
	M.draw_text(self, f, Vector2(inner.position.x + 12.0, M.text_baseline_y(foot_y, 16.0, 12)), M.fit_text_px(area_s, maxf(64.0, inner.size.x - 42.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, area_ink)
	M.draw_text(self, f, Vector2(inner.position.x, M.text_baseline_y(foot_y, 16.0, 12)), "N ↑", HORIZONTAL_ALIGNMENT_RIGHT, inner.size.x - 2.0, 12, M.COL_SCOPE_INK)

	# Right Recessed Dot-Matrix LCD Legend Panel
	M.draw_lcd_screen(self, _legend_rect, false, true)
	var sea_id := _current_season_id()
	var cliff_col := Color("#567465") if is_lk else (Color("#B8C8DC") if sea_id == "winter" else (Color("#C49D5E") if sea_id == "autumn" else (Color("#AACA84") if sea_id == "spring" else Color("#72A860"))))
	var beach_col := (Color("#CFCBC0") if is_lk else Color("#DFD8C6")) if sea_id == "winter" else (Color("#B8B8A4") if is_lk else Color("#E8D8A8"))
	var water_col := (Color("#669EB0") if is_lk else Color("#6FA4BA")) if sea_id == "winter" else (Color("#6CB4A8") if is_lk else Color("#7BBFD6"))
	var entries: Array[Dictionary] = []
	if is_hb:
		entries = [
			{"c": M.COL_HOT, "t": "当前位置"},
			{"ic": "flag", "bg": Color("#FBF4E4"), "rim": Color("#8C6239"), "t": "海港广场"},
			{"ic": "plane", "bg": Color("#EAF4FA"), "rim": Color("#4A7898"), "t": "双泊位栈桥"},
			{"c": beach_col, "t": "潮汐沙滩"},
			{"c": water_col, "t": "山涧溪潭"},
			{"c": Color("#567465"), "t": "北西松林山"},
		]
	elif is_tour_map:
		entries = [
			{"c": M.COL_HOT, "t": "当前位置"},
			{"ic": "plane", "bg": Color("#EAF4FA"), "rim": Color("#4A7898"), "t": "返航渡口" if is_lk else "停靠码头"},
			{"c": beach_col, "t": "湖岸浅滩" if is_lk else "海湾沙滩"},
			{"c": water_col, "t": "河道湖泊"},
			{"c": cliff_col, "t": "林地山脊" if is_lk else "台地高崖"},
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
			{"ic": "flag", "bg": Color("#FBF4E4"), "rim": Color("#8C6239"), "t": "家园广场"},
			{"ic": "plane", "bg": Color("#EAF4FA"), "rim": Color("#4A7898"), "t": "湖畔渡口" if is_lk else "海湾码头"},
			{"ic": "home", "bg": Color("#FDECE4"), "rim": Color("#B85A32"), "t": "我的住所"},
			{"ic": "shop" if (has_cabin or is_lk) else "tent", "bg": Color("#EAF3F8") if (has_cabin or is_lk) else Color("#FBF2E2"), "rim": Color("#4A768F") if (has_cabin or is_lk) else Color("#9A6B3A"), "t": "搭档小屋" if (has_cabin or is_lk) else "伙伴住所"},
			{"c": cliff_col, "t": "林地山脊" if is_lk else "台地高崖"},
		]
	var lx := _legend_rect.position.x
	var ly := _legend_rect.position.y
	var lw := _legend_rect.size.x
	var lh := _legend_rect.size.y
	var heading := "图例" if selection.x < 0 else "选中 · %s" % feature(selection)
	M.draw_text(self, f, Vector2(lx + 10.0, M.text_baseline_y(ly + 6.0, 18.0, 12)), M.fit_text_px(heading, lw - 20.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_hairline(self, lx + 10.0, ly + 26.0, lw - 20.0, false, Color("#E3DCC9"))

	var rows_top := ly + 32.0
	var avail_rows_h := maxf(40.0, lh - 38.0)
	var row_h := clampf(floorf(avail_rows_h / float(entries.size())), 15.0, 30.0)
	for i in range(entries.size()):
		var ey := roundf(rows_top + float(i) * row_h)
		if ey + 14.0 > ly + lh - 4.0:
			break
		var ed: Dictionary = entries[i]
		if i == 0:
			_draw_player_marker(Vector2(lx + 16.0, ey + row_h * 0.5))
		elif ed.has("ic"):
			_draw_map_badge(Vector2(lx + 16.0, ey + row_h * 0.5), String(ed["ic"]), ed["bg"] as Color, ed["rim"] as Color)
		else:
			M._draw_round_box(self, Rect2(lx + 11.0, roundf(ey + (row_h - 10.0) * 0.5), 10.0, 10.0), ed["c"] as Color, M.COL_LINE, 1, 3)
		M.draw_text(self, f, Vector2(lx + 28.0, M.text_baseline_y(ey, row_h, 12)), M.fit_text_px(String(ed["t"]), lw - 36.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
