extends Control
class_name IsleHud
## MaiBot Millennium (千禧) Hardware Resting HUD (>95% open viewport, ZERO Coral buttons in resting state!):
## - Top-left: Chunky mechanical NookPhone keycap w/ glowing green claimable-miles LED
##             + conditional Stamina Millennium chassis w/ 10-segment LCD meter (hidden when 0!)
## - Bottom-left: Authentic Millennium Dark Oscilloscope Clock/Date/Season bezel (#403C37 + mint phosphor)
## - Bottom-right: Molded beige chassis pixel minimap (1320 only) + mechanical Pockets & Tool keycaps
##                 + Mint contextual action keycap when near an interactable object/NPC.
## - Top-center: Clean Millennium LCD toast & Day-1 onboarding whisper strip.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

signal phone_pressed()
signal pockets_pressed()
signal tools_pressed()
signal map_pressed()
signal context_action_pressed()

var db: IsleContentDBScript
var tile_map: IsleTileMapScript
var clock: IsleClockScript
var stamina: IsleStaminaScript
var nook_miles: IsleNookMilesScript
var onboarding: IsleOnboardingScript
var pockets: IslePocketsScript

var minimap_mode: int = 0 # 0=always, 1=while_moving, 2=hidden
var player_cell: Vector2i = Vector2i(56, 60)
var player_moving: bool = false
var context_prompt_label: String = ""
var modal_blocking: bool = false
var dialogue_open: bool = false

var _phone_btn: MBtn
var _pockets_btn: MBtn
var _tools_btn: MBtn
var _ctx_btn: MBtn

var _minimap_tex: ImageTexture = null
var _minimap_rect: Rect2 = Rect2()
var _toast_text: String = ""
var _toast_ttl: float = 0.0
var _idle_sec: float = 0.0
var _chrome_alpha: float = 1.0
var _last_mouse_pos: Vector2 = Vector2.ZERO
var _is_compact: bool = false
var _last_layout_size: Vector2 = Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()

	_phone_btn = MBtn.new("phone", "晴风手机", "normal", Vector2(40, 40), true, "")
	_phone_btn.show_led = true
	_phone_btn.pressed.connect(func() -> void: phone_pressed.emit())
	add_child(_phone_btn)

	_pockets_btn = MBtn.new("bag", "随身口袋", "normal", Vector2(62, 34), false, "口袋")
	_pockets_btn.pressed.connect(func() -> void: pockets_pressed.emit())
	add_child(_pockets_btn)

	_tools_btn = MBtn.new("tool_ring", "工具轮盘", "normal", Vector2(62, 34), false, "工具")
	_tools_btn.pressed.connect(func() -> void: tools_pressed.emit())
	add_child(_tools_btn)

	_ctx_btn = MBtn.new("sparkle", "", "mint", Vector2(94, 34), false, "")
	_ctx_btn.visible = false
	_ctx_btn.pressed.connect(func() -> void: context_action_pressed.emit())
	add_child(_ctx_btn)


func setup(p_db: IsleContentDBScript, p_map: IsleTileMapScript, p_clock: IsleClockScript, p_stamina: IsleStaminaScript, p_miles: IsleNookMilesScript, p_onb: IsleOnboardingScript, p_pockets: IslePocketsScript) -> void:
	db = p_db
	tile_map = p_map
	clock = p_clock
	stamina = p_stamina
	nook_miles = p_miles
	onboarding = p_onb
	pockets = p_pockets
	rebuild_minimap_texture()
	_layout_controls()


func rebuild_minimap_texture() -> void:
	if tile_map == null:
		return
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var col_sea := Color("#73B4C2")
	var col_river := Color("#69ABC2")
	var col_beach := Color("#EAD8A8")
	var col_rock := Color("#8B8A8E")
	var col_l1 := Color("#B8D29B")
	var col_l2 := Color("#9FC07F")
	var col_l3 := Color("#87AB6B")
	var col_plaza := Color("#D8A886")
	var col_dock := Color("#B89268")
	var col_path := Color("#D9C59A")
	var col_tent := Color("#F08A5D")

	for z in range(h):
		for x in range(w):
			var g := tile_map.get_ground(x, z)
			var lv := tile_map.get_height(x, z)
			var c := col_sea
			if g == IsleTileMapScript.Ground.SEA:
				c = col_sea
			elif g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND or g == IsleTileMapScript.Ground.WATERFALL:
				c = col_river
			elif g == IsleTileMapScript.Ground.BEACH:
				c = col_beach
			elif g == IsleTileMapScript.Ground.ROCK_SHORE:
				c = col_rock
			elif g == IsleTileMapScript.Ground.PLAZA:
				c = col_plaza
			elif g == IsleTileMapScript.Ground.AIRPORT_DOCK:
				c = col_dock
			else:
				c = col_l3 if lv >= 3 else (col_l2 if lv == 2 else col_l1)
				if tile_map.get_path(x, z) != IsleTileMapScript.PathKind.NONE:
					c = col_path
			img.set_pixel(x, z, c)

	for p_v in tile_map.placements.values():
		var p := p_v as Dictionary
		var k := String(p.get("kind", ""))
		if k == "player_tent" or k == "villager_tent":
			var px := int(p.get("cx", 0))
			var pz := int(p.get("cz", 0))
			for dz in range(3):
				for dx in range(3):
					if tile_map.in_bounds(px + dx, pz + dz):
						img.set_pixel(px + dx, pz + dz, col_tent if k == "player_tent" else Color("#E4A876"))

	_minimap_tex = ImageTexture.create_from_image(img)
	queue_redraw()


func show_toast(msg: String, duration: float = 2.6) -> void:
	_toast_text = msg
	_toast_ttl = duration
	queue_redraw()


func set_context_prompt(label: String) -> void:
	if context_prompt_label == label:
		return
	context_prompt_label = label
	if label.is_empty() or modal_blocking or dialogue_open:
		_ctx_btn.visible = false
	else:
		_ctx_btn.display_label = label
		_ctx_btn.visible = true
		_layout_controls()


func _layout_controls() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_last_layout_size = vs
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var m := 8.0 if _is_compact else 16.0

	var phone_unlocked := onboarding == null or onboarding.phone_unlocked
	_phone_btn.visible = phone_unlocked and not modal_blocking and not dialogue_open
	if _is_compact:
		_phone_btn.set_key_size(Vector2(30.0, 30.0))
		_phone_btn.position = Vector2(m, m)
	else:
		_phone_btn.set_key_size(Vector2(40.0, 40.0))
		_phone_btn.position = Vector2(m, m)

	var hide_bottom := modal_blocking or dialogue_open
	_pockets_btn.visible = not hide_bottom
	_tools_btn.visible = not hide_bottom
	if _is_compact:
		_pockets_btn.icon_only = true
		_tools_btn.icon_only = true
		_tools_btn.set_key_size(Vector2(30.0, 30.0))
		_pockets_btn.set_key_size(Vector2(30.0, 30.0))
		_tools_btn.position = Vector2(vs.x - m - 30.0, vs.y - m - 30.0)
		_pockets_btn.position = Vector2(vs.x - m - 66.0, vs.y - m - 30.0)
		_minimap_rect = Rect2()
	else:
		_pockets_btn.icon_only = false
		_tools_btn.icon_only = false
		var bw := 62.0
		var bh := 34.0
		_tools_btn.set_key_size(Vector2(bw, bh))
		_pockets_btn.set_key_size(Vector2(bw, bh))
		_tools_btn.position = Vector2(vs.x - m - bw, vs.y - m - bh)
		_pockets_btn.position = Vector2(vs.x - m - bw * 2.0 - 6.0, vs.y - m - bh)
		_minimap_rect = Rect2(vs.x - m - 130.0, vs.y - m - bh - 106.0, 130.0, 98.0)

	if _ctx_btn.visible and not context_prompt_label.is_empty():
		var f := ValleyPocketUiTheme.get_pixel_font()
		var tw := f.get_string_size(context_prompt_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x if f != null else 64.0
		var cw := roundf(maxf(92.0, tw + 38.0))
		var ch := 30.0 if _is_compact else 34.0
		var cy := (_pockets_btn.position.y - ch - 8.0) if _is_compact else (_minimap_rect.position.y - ch - 10.0)
		_ctx_btn.set_key_size(Vector2(cw, ch))
		_ctx_btn.position = Vector2(roundf(vs.x - m - cw), roundf(cy))


func _process(delta: float) -> void:
	if size != _last_layout_size:
		_layout_controls()
	if _toast_ttl > 0.0:
		_toast_ttl = maxf(0.0, _toast_ttl - delta)
		if _toast_ttl <= 0.0:
			_toast_text = ""
	var mp := get_viewport().get_mouse_position()
	if mp.distance_to(_last_mouse_pos) > 8.0 or modal_blocking or dialogue_open or player_moving:
		_idle_sec = 0.0
		_last_mouse_pos = mp
	else:
		_idle_sec += delta
	var target_a := 1.0
	if _is_compact and _idle_sec >= 5.0 and not modal_blocking and not dialogue_open:
		target_a = 0.0
	_chrome_alpha = move_toward(_chrome_alpha, target_a, delta * (4.0 if target_a > _chrome_alpha else 2.4))
	_phone_btn.led_active = (nook_miles != null and nook_miles.count_claimable_total() > 0)
	_phone_btn.modulate.a = _chrome_alpha
	_pockets_btn.modulate.a = _chrome_alpha
	_tools_btn.modulate.a = _chrome_alpha
	_ctx_btn.modulate.a = _chrome_alpha
	_ctx_btn.visible = (not context_prompt_label.is_empty()) and (not modal_blocking) and (not dialogue_open)
	_phone_btn.visible = (onboarding == null or onboarding.phone_unlocked) and (not modal_blocking) and (not dialogue_open)
	_pockets_btn.visible = not modal_blocking and not dialogue_open
	_tools_btn.visible = not modal_blocking and not dialogue_open
	queue_redraw()


func _input(event: InputEvent) -> void:
	if modal_blocking or dialogue_open or _is_compact:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and _minimap_rect.size.x > 10.0 and _minimap_rect.has_point(mb.position):
			if _should_draw_minimap():
				map_pressed.emit()
				get_viewport().set_input_as_handled()


func _should_draw_minimap() -> bool:
	if _is_compact or modal_blocking or dialogue_open or _minimap_tex == null:
		return false
	if minimap_mode == 2:
		return false
	if minimap_mode == 1 and not player_moving:
		return false
	return true


func _draw() -> void:
	if modal_blocking:
		return
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	var vs := size
	var m := 8.0 if _is_compact else 16.0

	# 1. Conditional Fruit Stamina Millennium Meter Module (STRICTLY hidden when stamina == 0!)
	if not dialogue_open and stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
		var sx := (_phone_btn.position.x + _phone_btn.size.x + 8.0) if _phone_btn.visible else m
		var sy := m
		var sw := 104.0 if _is_compact else 156.0
		var sh := 30.0 if _is_compact else 40.0
		var r := Rect2(roundf(sx), roundf(sy), sw, sh)
		M.draw_chassis(self, r, false, M.COL_PANEL)
		var ic := M.get_duotone_icon("apple", 12, false)
		if ic != null:
			draw_texture(ic, Vector2(roundf(r.position.x + 8.0), roundf(r.position.y + (sh - 12.0) * 0.5)))
		var stxt := "%d/10" % stamina.current
		var ty := roundf(r.position.y + (sh + f.get_ascent(12) - f.get_descent(12)) * 0.5)
		draw_string(f, Vector2(roundf(r.position.x + 24.0), ty), stxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		if not _is_compact:
			M.draw_segmented_meter(self, Rect2(roundf(r.position.x + 68.0), roundf(r.position.y + 13.0), 78.0, 14.0), float(stamina.current) / 10.0, 10, M.COL_METER)

	# 2. Day-1 gentle onboarding objective whisper inside Millennium LCD bezel
	if not dialogue_open and onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE and onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		var hint := onboarding.get_current_objective_hint(pockets)
		if not hint.is_empty():
			var hw := roundf(f.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 38.0)
			var hx := roundf((vs.x - hw) * 0.5)
			var hr := Rect2(hx, m, hw, 28.0)
			M.draw_chassis(self, hr, false, M.COL_PANEL)
			M.draw_led(self, Vector2(hr.position.x + 8.0, hr.position.y + 10.0), true)
			var lcd_h := Rect2(hr.position.x + 20.0, hr.position.y + 4.0, hw - 26.0, 20.0)
			M.draw_lcd_screen(self, lcd_h, false, false)
			var hy := roundf(lcd_h.position.y + (20.0 + f.get_ascent(12) - f.get_descent(12)) * 0.5)
			draw_string(f, Vector2(roundf(lcd_h.position.x + 7.0), hy), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)

	# 3. Bottom-left Millennium Dark Oscilloscope Clock / Date / Weather Console!
	if not dialogue_open and clock != null:
		var dt := clock.get_datetime()
		var hm := clock.get_time_hm_string()
		var mon := int(dt.get("month", 6))
		var day_n := int(dt.get("day", 1))
		var wd := db.get_weekday_zh(int(dt.get("weekday", 0))) if db != null else ""
		var band := clock.get_time_band()
		var w_icon := "moon" if band == "night" else ("snow" if clock.get_season_id() == "winter" else "sun")
		var w_col := Color("#8FB8E6") if band == "night" else M.COL_GOLD
		if _is_compact:
			var clk_a := maxf(0.58, _chrome_alpha)
			var label := "%s · %d/%d %s" % [hm, mon, day_n, wd.substr(1) if wd.length() > 1 else wd]
			var cw := roundf(maxf(138.0, f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 36.0))
			var cr := Rect2(m, roundf(vs.y - m - 30.0), cw, 30.0)
			if clk_a >= 0.9:
				M.draw_chassis(self, cr, false, M.COL_PANEL)
			var sc := Rect2(cr.position.x + 4.0, cr.position.y + 4.0, cr.size.x - 8.0, cr.size.y - 8.0)
			M.draw_lcd_screen(self, sc, true, false)
			var ic := M.get_duotone_icon(w_icon, 12, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(sc.position.x + 6.0), roundf(sc.position.y + 5.0)), Color(1, 1, 1, clk_a))
			var ty := roundf(sc.position.y + (sc.size.y + f.get_ascent(12) - f.get_descent(12)) * 0.5)
			draw_string(f, Vector2(roundf(sc.position.x + 22.0), ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(M.COL_SCOPE_INK.r, M.COL_SCOPE_INK.g, M.COL_SCOPE_INK.b, clk_a))
		else:
			var cr := Rect2(m, roundf(vs.y - m - 62.0), 208.0, 58.0)
			M.draw_chassis(self, cr, false, M.COL_PANEL)
			var sc := Rect2(cr.position.x + 6.0, cr.position.y + 6.0, cr.size.x - 12.0, cr.size.y - 12.0)
			M.draw_lcd_screen(self, sc, true, true)
			draw_string(f, Vector2(roundf(sc.position.x + 10.0), roundf(sc.position.y + 25.0)), hm, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, M.COL_SCOPE_INK)
			var ic := M.get_duotone_icon(w_icon, 12, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(sc.end.x - 20.0), roundf(sc.position.y + 8.0)))
			var date_s := "%d月%d日 %s" % [mon, day_n, wd]
			draw_string(f, Vector2(roundf(sc.position.x + 10.0), roundf(sc.position.y + 40.0)), date_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON)
			M.draw_led(self, Vector2(roundf(sc.end.x - 16.0), roundf(sc.end.y - 14.0)), true)

	# 4. Bottom-right Live Clickable Pixel Minimap in Millennium Hardware Bezel (1320 only!)
	if _should_draw_minimap() and _chrome_alpha > 0.05:
		M.draw_chassis(self, _minimap_rect, false, M.COL_PANEL)
		var screen_r := Rect2(_minimap_rect.position + Vector2(6.0, 6.0), _minimap_rect.size - Vector2(12.0, 12.0))
		M.draw_lcd_screen(self, screen_r, true, false)
		var inner := Rect2(screen_r.position + Vector2(2.0, 2.0), screen_r.size - Vector2(4.0, 4.0))
		draw_texture_rect(_minimap_tex, inner, false)
		var px := roundf(inner.position.x + (float(player_cell.x) / float(IsleTileMapScript.WIDTH)) * inner.size.x)
		var py := roundf(inner.position.y + (float(player_cell.y) / float(IsleTileMapScript.HEIGHT)) * inner.size.y)
		draw_rect(Rect2(px - 3.0, py - 3.0, 6.0, 6.0), M.COL_LINE, true)
		draw_rect(Rect2(px - 2.0, py - 2.0, 4.0, 4.0), M.COL_HOT, true)

	# 5. Top-center Millennium LCD Toast Notification
	if _toast_ttl > 0.0 and not _toast_text.is_empty():
		var tw := roundf(f.get_string_size(_toast_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 36.0)
		var ty_top := m + (34.0 if (onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE) else 2.0)
		var tr := Rect2(roundf((vs.x - tw) * 0.5), ty_top, tw, 30.0)
		M.draw_chassis(self, tr, true, M.COL_PANEL)
		M.draw_led(self, Vector2(tr.position.x + 8.0, tr.position.y + 11.0), true)
		var base_y := roundf(tr.position.y + (30.0 + f.get_ascent(12) - f.get_descent(12)) * 0.5)
		draw_string(f, Vector2(roundf(tr.position.x + 22.0), base_y), _toast_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
