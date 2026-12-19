extends Control
class_name IsleNookPhone
## MaiValley Cozy Rounded Millennium Symmetric Dual-Screen Clamshell Handheld (晴风双屏掌机):
## - Symmetric clamshell proportions: upper lid & lower deck share exact width,
##   and BOTH recessed LCD screens share IDENTICAL width cleanly aligned top-to-bottom!
## - Upper Lid: Compact symmetrical speaker dot grilles, 4-stripe retro emblem, and recessed
##   TOP DISPLAY showing live status bar (w/ optional live clothed player portrait badge)
##   + dynamic contextual preview for the focused App.
## - Central Cylindrical Hinge Barrel: Sleek molded knuckles, mic dot, and glowing green Power LED.
## - Lower Touch Deck: Matching-width recessed 5x3 Touch LCD w/ 14 rounded duotone-icon app tiles
##   (incl. 晴风晨报, 终端直购, 拍立得集, 系统设置) + 3 sleek bottom hardware micro-buttons.
## - Supports mouse hover/press keycap feedback + silent keyboard navigation;
##   strictly zero-overflow at 1320x828, 800x500, and 540x360!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleMapModalScript = preload("res://scripts/isle/ui/isle_map_modal.gd")

signal app_selected(app_id: String)
signal app_launched(app_id: String)
signal closed()

const GRID_COLS: int = 5
const GRID_ROWS: int = 3

const APPS := [
	{"id": "camera", "short": "拍照", "icon": "camera", "bg": "#E1F0F8"},
	{"id": "nook_miles", "short": "里程", "icon": "nook_stamp", "bg": "#DEF2E4"},
	{"id": "critterpedia", "short": "图鉴", "icon": "butterfly", "bg": "#FAF0D0"},
	{"id": "diy", "short": "配方", "icon": "diy_card", "bg": "#F8E5D4"},
	{"id": "designs", "short": "设计", "icon": "shirt_pen", "bg": "#F9E2E8"},
	{"id": "map", "short": "地图", "icon": "map", "bg": "#E6F3D8"},
	{"id": "passport", "short": "护照", "icon": "passport", "bg": "#E8EED8"},
	{"id": "neighbors", "short": "伙伴", "icon": "users", "bg": "#EFE8F6"},
	{"id": "designer", "short": "施工", "icon": "hardhat", "bg": "#FCEAC0"},
	{"id": "shopping", "short": "网购", "icon": "shop", "bg": "#FAE8D2"},
	{"id": "journal", "short": "晨报", "icon": "newspaper", "bg": "#E6F2E8"},
	{"id": "album", "short": "相册", "icon": "camera_album", "bg": "#F7EBD8"},
	{"id": "settings", "short": "设置", "icon": "sliders", "bg": "#EAE6DE"},
	{"id": "rescue", "short": "救援", "icon": "flag", "bg": "#E2EFF8"},
]

var clock: IsleClockScript
var nook_miles: IsleNookMilesScript
var onboarding: IsleOnboardingScript
var wallet: IsleWalletScript
var tile_map: IsleTileMapScript
var live_portrait_tex: Texture2D = null

var is_open: bool = false
var _phone_rect: Rect2 = Rect2()
var _top_shell: Rect2 = Rect2()
var _hinge_rect: Rect2 = Rect2()
var _bot_shell: Rect2 = Rect2()
var _top_lcd: Rect2 = Rect2()
var _bot_lcd: Rect2 = Rect2()
var _app_rects: Array[Rect2] = []
var _pill_miles_rect: Rect2 = Rect2()
var _pill_mute_rect: Rect2 = Rect2()
var _pill_close_rect: Rect2 = Rect2()
var _mini_map_tex: ImageTexture = null

var _focus_idx: int = 1
var _hover_idx: int = -1
var _is_compact: bool = false
var _open_anim_t: float = 1.0 # 0.0 -> 1.0 over 0.28s (clamshell hinge open + LCD backlight wake!)
var _animating_open: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_clock: IsleClockScript, p_miles: IsleNookMilesScript, p_onb: IsleOnboardingScript, p_wallet: IsleWalletScript = null, p_tile_map: IsleTileMapScript = null) -> void:
	clock = p_clock
	nook_miles = p_miles
	onboarding = p_onb
	wallet = p_wallet
	tile_map = p_tile_map
	if tile_map != null:
		_mini_map_tex = IsleMapModalScript.render_tile_map_texture(tile_map)


func set_live_portrait(tex: Texture2D) -> void:
	live_portrait_tex = tex
	if is_open:
		queue_redraw()


func open_phone() -> void:
	is_open = true
	visible = true
	_hover_idx = -1
	_kstate.reset(self)
	_open_anim_t = 1.0 if DisplayServer.get_name() == "headless" else 0.0
	_animating_open = (DisplayServer.get_name() != "headless")
	ValleyPocketUiTheme.play_sfx("drawer", self)
	if tile_map != null:
		_mini_map_tex = IsleMapModalScript.render_tile_map_texture(tile_map)
	_compute_layout()
	queue_redraw()


func finish_open_animation_immediately() -> void:
	_open_anim_t = 1.0
	_animating_open = false
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open or not _animating_open:
		return
	_open_anim_t = minf(1.0, _open_anim_t + delta / 0.28)
	if _open_anim_t >= 1.0:
		_open_anim_t = 1.0
		_animating_open = false
	queue_redraw()


func close_phone() -> void:
	if not is_open:
		return
	is_open = false
	_animating_open = false
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _active_idx() -> int:
	return _hover_idx if _hover_idx >= 0 else _focus_idx


func _is_app_unlocked(aid: String) -> bool:
	if onboarding == null:
		return true
	if not onboarding.phone_unlocked:
		return false
	if aid in ["journal", "shopping", "album", "settings"]:
		return true
	return onboarding.is_app_unlocked(aid)


func _launch_idx(idx: int) -> void:
	if idx < 0 or idx >= APPS.size():
		return
	var aid := String((APPS[idx] as Dictionary)["id"])
	if _is_app_unlocked(aid):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		close_phone()
		app_selected.emit(aid)
		app_launched.emit(aid)
	else:
		ValleyPocketUiTheme.play_sfx("tab", self)


func _move_cursor(dx: int, dy: int) -> void:
	var c := _focus_idx % GRID_COLS
	var r := _focus_idx / GRID_COLS
	var next_r := posmod(r + dy, GRID_ROWS)
	var next_c := posmod(c + dx, GRID_COLS)
	var cand := next_r * GRID_COLS + next_c
	if cand >= APPS.size():
		cand = APPS.size() - 1
	_focus_idx = clampi(cand, 0, APPS.size() - 1)
	_hover_idx = -1
	ValleyPocketUiTheme.play_sfx("press", self)
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"pill_miles": _pill_miles_rect,
		"pill_mute": _pill_mute_rect,
		"pill_close": _pill_close_rect,
	}
	for i in range(_app_rects.size()):
		hits["app_%d" % i] = _app_rects[i]
	return hits


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y < 590.0)
	if _is_compact:
		# Symmetric Compact Dual-Screen Clamshell at 540x360 & 800x500 (388x340 centered, zero overflow!)
		var pw := 388.0
		var top_h := 96.0
		var hinge_h := 14.0
		var bot_h := 228.0
		var total_h := top_h + hinge_h + bot_h
		var px := roundf((vs.x - pw) * 0.5)
		var py := roundf((vs.y - total_h) * 0.5)
		_top_shell = Rect2(px, py, pw, top_h)
		_hinge_rect = Rect2(px - 2.0, py + top_h - 2.0, pw + 4.0, hinge_h + 4.0)
		_bot_shell = Rect2(px, py + top_h + hinge_h, pw, bot_h)
		_phone_rect = Rect2(px - 2.0, py, pw + 4.0, total_h)
		# Identical width for BOTH upper & lower screens!
		var lcd_w := 320.0
		var lcd_x := roundf(px + (pw - lcd_w) * 0.5)
		_top_lcd = Rect2(lcd_x, py + 10.0, lcd_w, top_h - 20.0)
		_bot_lcd = Rect2(lcd_x, _bot_shell.position.y + 10.0, lcd_w, bot_h - 42.0)
		var py_b := _bot_lcd.end.y + 6.0
		_pill_miles_rect = Rect2(lcd_x, py_b, 108.0, 22.0)
		_pill_mute_rect = Rect2(lcd_x + 116.0, py_b, 120.0, 22.0)
		_pill_close_rect = Rect2(lcd_x + lcd_w - 76.0, py_b, 76.0, 22.0)
	else:
		# Classic Symmetric Clamshell at 1320x828 (396x568 on left-center!)
		var pw := 396.0
		var top_h := 228.0
		var hinge_h := 20.0
		var bot_h := 316.0
		var total_h := top_h + hinge_h + bot_h
		var px := 48.0
		var py := roundf((vs.y - total_h) * 0.5)
		_top_shell = Rect2(px, py, pw, top_h)
		_hinge_rect = Rect2(px - 4.0, py + top_h - 2.0, pw + 8.0, hinge_h + 4.0)
		_bot_shell = Rect2(px, py + top_h + hinge_h, pw, bot_h)
		_phone_rect = Rect2(px - 4.0, py, pw + 8.0, total_h)
		# Exact clamshell symmetry: upper screen & lower touch screen share identical 328px width!
		var lcd_w := 328.0
		var lcd_x := roundf(px + (pw - lcd_w) * 0.5)
		_top_lcd = Rect2(lcd_x, py + 24.0, lcd_w, 186.0)
		_bot_lcd = Rect2(lcd_x, _bot_shell.position.y + 16.0, lcd_w, 250.0)
		var py_b := _bot_lcd.end.y + 10.0
		_pill_miles_rect = Rect2(lcd_x, py_b, 114.0, 28.0)
		_pill_mute_rect = Rect2(lcd_x + 122.0, py_b, 122.0, 28.0)
		_pill_close_rect = Rect2(lcd_x + lcd_w - 76.0, py_b, 76.0, 28.0)

	# 5x3 Touch-Screen App Grid cleanly centered inside _bot_lcd (14 apps, zero overflow!)
	_app_rects.clear()
	var pad_x := 6.0 if _is_compact else 8.0
	var pad_y := 5.0 if _is_compact else 8.0
	var cell_w := floorf((_bot_lcd.size.x - pad_x * 2.0) / float(GRID_COLS))
	var cell_h := floorf((_bot_lcd.size.y - pad_y * 2.0) / float(GRID_ROWS))
	var gx0 := roundf(_bot_lcd.position.x + (_bot_lcd.size.x - cell_w * float(GRID_COLS)) * 0.5)
	var gy0 := roundf(_bot_lcd.position.y + (_bot_lcd.size.y - cell_h * float(GRID_ROWS)) * 0.5)
	for i in range(APPS.size()):
		var c := i % GRID_COLS
		var r := i / GRID_COLS
		_app_rects.append(Rect2(gx0 + float(c) * cell_w, gy0 + float(r) * cell_h, cell_w, cell_h))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var mp: Vector2 = (event as InputEventMouseMotion).position
		var hi := -1
		for i in range(_app_rects.size()):
			if _app_rects[i].has_point(mp):
				hi = i
				break
		if hi != _hover_idx:
			_hover_idx = hi
			if hi >= 0:
				_focus_idx = hi
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_phone()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		# 1. Bottom sleek hardware micro-buttons
		if _pill_miles_rect.has_point(mb.position):
			_launch_idx(1)
			accept_event()
			return
		if _pill_mute_rect.has_point(mb.position):
			ValleyPocketUiTheme.sfx_muted = not ValleyPocketUiTheme.sfx_muted
			var restore_sfx := ValleyPocketUiTheme.sfx_volume_level if (not ValleyPocketUiTheme.sfx_volume_level.is_empty() and ValleyPocketUiTheme.sfx_volume_level != "off") else "soft"
			ValleyPocketUiTheme.apply_bus_volume_levels(ValleyPocketUiTheme.ambience_volume_level, "off" if ValleyPocketUiTheme.sfx_muted else restore_sfx)
			if not ValleyPocketUiTheme.sfx_muted:
				ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _pill_close_rect.has_point(mb.position):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_phone()
			accept_event()
			return
		# 2. Touch-screen app icon click
		for i in range(_app_rects.size()):
			if _app_rects[i].has_point(mb.position):
				_focus_idx = i
				_launch_idx(i)
				accept_event()
				return
		# 3. Click outside clamshell closes it
		if not _phone_rect.has_point(mb.position):
			close_phone()
			accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc: int = (event as InputEventKey).keycode
		match kc:
			KEY_UP, KEY_W:
				_move_cursor(0, -1)
				get_viewport().set_input_as_handled()
			KEY_DOWN, KEY_S:
				_move_cursor(0, 1)
				get_viewport().set_input_as_handled()
			KEY_LEFT, KEY_A:
				_move_cursor(-1, 0)
				get_viewport().set_input_as_handled()
			KEY_RIGHT, KEY_D:
				_move_cursor(1, 0)
				get_viewport().set_input_as_handled()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_E:
				_launch_idx(_focus_idx)
				get_viewport().set_input_as_handled()


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	if _app_rects.size() < APPS.size():
		return
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return

	var t := clampf(_open_anim_t, 0.0, 1.0)
	var lid_t := 1.0 - pow(1.0 - clampf(t / 0.68, 0.0, 1.0), 3.0) # Snappy 190ms ease-out cubic lid unfold
	var max_slide := maxf(0.0, size.y - _bot_shell.end.y - 6.0)
	var slide_y := minf(max_slide, roundf((1.0 - lid_t) * (8.0 if _is_compact else 16.0)))
	var lcd_wake := clampf((t - 0.45) / 0.55, 0.0, 1.0) # 140ms->280ms crisp LCD backlight wake!

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.18, 0.16, 0.14, 0.36 * lid_t), true)

	# Compute animated clamshell lid rect unfolding upward around central hinge barrel!
	var hinge_r := Rect2(_hinge_rect.position + Vector2(0.0, slide_y), _hinge_rect.size)
	var bot_r := Rect2(_bot_shell.position + Vector2(0.0, slide_y), _bot_shell.size)
	var cur_top_h := roundf(maxf(20.0, _top_shell.size.y * (0.14 + 0.86 * lid_t)))
	var top_r := Rect2(_top_shell.position.x, hinge_r.position.y + 2.0 - cur_top_h, _top_shell.size.x, cur_top_h)

	# === 1. UPPER CLAMSHELL LID (Unfolds from central hinge!) ===
	M.draw_chassis(self, top_r, true, M.COL_PANEL)
	if lid_t >= 0.88:
		var spk_y := roundf(_top_lcd.position.y + slide_y + _top_lcd.size.y * 0.5 - 9.0)
		M.draw_speaker_dots(self, Vector2(top_r.position.x + 11.0, spk_y), 2, 3)
		M.draw_speaker_dots(self, Vector2(top_r.end.x - 21.0, spk_y), 2, 3)
		if not _is_compact:
			M.draw_rainbow_emblem(self, Vector2(_top_lcd.position.x, top_r.position.y + 7.0), 8.0)
			M.draw_vent_louvers(self, _top_lcd.end.x, top_r.position.y + 8.0, 5, 8.0)
		var anim_top_lcd := Rect2(_top_lcd.position + Vector2(0.0, slide_y), _top_lcd.size)
		M.draw_lcd_screen(self, anim_top_lcd, false, true)
		if slide_y == 0.0:
			_draw_top_screen_content(f)
		if lcd_wake < 1.0:
			var flash_a := (1.0 - lcd_wake) * 0.72
			draw_rect(Rect2(anim_top_lcd.position + Vector2(3.0, 3.0), anim_top_lcd.size - Vector2(6.0, 6.0)), Color(0.98, 0.97, 0.92, flash_a), true)
			var scan_y := roundf(anim_top_lcd.position.y + 4.0 + (anim_top_lcd.size.y - 10.0) * lcd_wake)
			draw_rect(Rect2(anim_top_lcd.position.x + 4.0, scan_y, anim_top_lcd.size.x - 8.0, 3.0), Color(0.56, 0.84, 0.63, 0.75 * (1.0 - lcd_wake)), true)

	# === 2. LOWER TOUCH DECK (Exact matching width!) ===
	M.draw_chassis(self, bot_r, true, M.COL_SHELL)

	# === 3. CENTRAL ROUNDED CLAMSHELL HINGE BARREL ===
	M.draw_chassis(self, hinge_r, false, Color("#CFC5AF"))
	draw_rect(Rect2(hinge_r.position.x + 30.0, hinge_r.position.y + 2.0, 1.0, hinge_r.size.y - 4.0), M.COL_LINE, true)
	draw_rect(Rect2(hinge_r.position.x + 31.0, hinge_r.position.y + 2.0, 1.0, hinge_r.size.y - 4.0), Color("#F6F1E3", 0.72), true)
	draw_rect(Rect2(hinge_r.end.x - 32.0, hinge_r.position.y + 2.0, 1.0, hinge_r.size.y - 4.0), M.COL_LINE, true)
	draw_rect(Rect2(hinge_r.end.x - 31.0, hinge_r.position.y + 2.0, 1.0, hinge_r.size.y - 4.0), Color("#F6F1E3", 0.72), true)
	draw_rect(Rect2(roundf(hinge_r.position.x + hinge_r.size.x * 0.5 - 2.0), roundf(hinge_r.position.y + hinge_r.size.y * 0.5 - 2.0), 4.0, 4.0), M.COL_LINE, true)
	M.draw_led(self, Vector2(hinge_r.end.x - 22.0, roundf(hinge_r.position.y + (hinge_r.size.y - 6.0) * 0.5)), t > 0.15)

	# === 4. LOWER TOUCH-SCREEN LCD (Exact same width as Upper Screen!) ===
	var anim_bot_lcd := Rect2(_bot_lcd.position + Vector2(0.0, slide_y), _bot_lcd.size)
	M.draw_lcd_screen(self, anim_bot_lcd, false, true)
	if slide_y > 0.0:
		draw_rect(Rect2(anim_bot_lcd.position + Vector2(3.0, 3.0), anim_bot_lcd.size - Vector2(6.0, 6.0)), Color(0.98, 0.97, 0.92, 0.85), true)
		return
	var active_i := _active_idx()
	for i in range(APPS.size()):
		var ad: Dictionary = APPS[i] as Dictionary
		var aid := String(ad["id"])
		var unlocked := _is_app_unlocked(aid)
		var r := _app_rects[i]
		var is_act := (i == active_i)
		var ak := "app_%d" % i
		var is_down := _kstate.is_pressed(ak)
		var card_sz := 36.0 if _is_compact else 48.0
		var cr := Rect2(roundf(r.position.x + (r.size.x - card_sz) * 0.5), roundf(r.position.y + (2.0 if _is_compact else 4.0)), card_sz, card_sz)
		var face: Rect2
		if not unlocked:
			face = M.draw_keycap(self, cr, "locked", false, false)
		elif is_act:
			face = M.draw_keycap(self, cr, "mint", is_down, true)
			M.draw_focus_brackets(self, cr, 0.0, M.COL_HOT)
		else:
			face = M.draw_tinted_keycap(self, cr, Color.html(String(ad["bg"])), is_down, _kstate.is_hovered(ak))
		var ic_px := 24
		var ic := M.get_duotone_icon(String(ad["icon"]), ic_px, not unlocked)
		if ic != null:
			draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - float(ic_px)) * 0.5), roundf(face.position.y + (face.size.y - float(ic_px)) * 0.5)))
		if aid == "nook_miles" and unlocked and nook_miles != null and nook_miles.count_claimable_total() > 0:
			M.draw_led(self, Vector2(cr.end.x - 7.0, cr.position.y - 2.0), true)
		var lbl := String(ad["short"])
		var lw := M.measure_text_px(lbl, 12)
		var lbl_band_y := cr.end.y + 1.0
		var lbl_band_h := maxf(14.0, r.end.y - lbl_band_y)
		M.draw_text(self, f, Vector2(roundf(r.position.x + (r.size.x - lw) * 0.5), M.text_baseline_y(lbl_band_y, lbl_band_h, 12)), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK if unlocked else M.COL_SCREEN_DIM)
	if lcd_wake < 1.0:
		var flash_b := (1.0 - lcd_wake) * 0.72
		draw_rect(Rect2(anim_bot_lcd.position + Vector2(3.0, 3.0), anim_bot_lcd.size - Vector2(6.0, 6.0)), Color(0.98, 0.97, 0.92, flash_b), true)
		var scan_yb := roundf(anim_bot_lcd.position.y + 4.0 + (anim_bot_lcd.size.y - 10.0) * lcd_wake)
		draw_rect(Rect2(anim_bot_lcd.position.x + 4.0, scan_yb, anim_bot_lcd.size.x - 8.0, 3.0), Color(0.56, 0.84, 0.63, 0.75 * (1.0 - lcd_wake)), true)

	# === 5. SLEEK BOTTOM HARDWARE MICRO-BUTTONS (Quick Miles / Real SFX Toggle / Close Lid) ===
	var has_claim := nook_miles != null and nook_miles.count_claimable_total() > 0
	var f_m := M.draw_keycap(self, _pill_miles_rect, "coral" if has_claim else "normal", _kstate.is_pressed("pill_miles"), _kstate.is_hovered("pill_miles"))
	var m_txt := "领里程" if has_claim else "里程"
	var m_tw := M.measure_text_px(m_txt, 12)
	M.draw_text(self, f, Vector2(roundf(f_m.position.x + (f_m.size.x - m_tw) * 0.5), M.text_baseline_y(f_m.position.y, f_m.size.y, 12)), m_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_HOT_INK if has_claim else M.COL_INK_DEEP)

	var is_muted := ValleyPocketUiTheme.sfx_muted
	var f_s := M.draw_keycap(self, _pill_mute_rect, "locked" if is_muted else "normal", _kstate.is_pressed("pill_mute"), _kstate.is_hovered("pill_mute"))
	var s_txt := "音效 关" if is_muted else "音效 开"
	var s_led_sz := 8.0
	var s_gap := 6.0
	var s_unit_w := s_led_sz + s_gap + M.measure_text_px(s_txt, 12)
	var s_ux := roundf(f_s.position.x + maxf(8.0, (f_s.size.x - s_unit_w) * 0.5))
	M.draw_led(self, Vector2(s_ux, roundf(f_s.position.y + (f_s.size.y - s_led_sz) * 0.5)), not is_muted)
	M.draw_text(self, f, Vector2(s_ux + s_led_sz + s_gap, M.text_baseline_y(f_s.position.y, f_s.size.y, 12)), s_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM if is_muted else M.COL_INK_DEEP)

	var f_c := M.draw_keycap(self, _pill_close_rect, "normal", _kstate.is_pressed("pill_close"), _kstate.is_hovered("pill_close"))
	var c_txt := "合盖"
	var c_tw := M.measure_text_px(c_txt, 12)
	M.draw_text(self, f, Vector2(roundf(f_c.position.x + (f_c.size.x - c_tw) * 0.5), M.text_baseline_y(f_c.position.y, f_c.size.y, 12)), c_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)


func _draw_top_screen_content(f: Font) -> void:
	var sb_h := 20.0 if _is_compact else 24.0
	var sbar := Rect2(_top_lcd.position.x + 4.0, _top_lcd.position.y + 4.0, _top_lcd.size.x - 8.0, sb_h)
	M._draw_round_box(self, sbar, M.COL_SCOPE, Color(0, 0, 0, 0), 0, 7)
	var bar_top := roundf(sbar.position.y + (sb_h - 10.0) * 0.5)
	for b in range(3):
		var bh := 4.0 + float(b) * 3.0
		draw_rect(Rect2(sbar.position.x + 7.0 + float(b) * 4.0, bar_top + (10.0 - bh), 2.0, bh), M.COL_ON, true)
	var iname := onboarding.island_name if onboarding != null else "晴风岛"
	var hm := clock.get_time_hm_string() if clock != null else "10:00"
	var status_s := "%s  %s" % [iname, hm]
	if clock != null and not _is_compact:
		var dt := clock.get_datetime()
		status_s = "%s  %d/%d %s" % [iname, int(dt.get("month", 1)), int(dt.get("day", 1)), hm]
	var sw := M.measure_text_px(status_s, 12)
	M.draw_text(self, f, Vector2(roundf(sbar.position.x + (sbar.size.x - sw) * 0.5), M.text_baseline_y(sbar.position.y, sb_h, 12)), status_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCOPE_INK)
	if live_portrait_tex != null:
		# Inset top-right player face badge with exact 3px margin from top, bottom, and right of dark bar!
		var av_outer := maxf(10.0, sb_h - 6.0)
		var av_outer_r := Rect2(roundf(sbar.end.x - av_outer - 3.0), roundf(sbar.position.y + 3.0), av_outer, av_outer)
		M._draw_round_box(self, av_outer_r, M.COL_ON, Color(0, 0, 0, 0), 0, 4)
		draw_texture_rect(live_portrait_tex, Rect2(av_outer_r.position + Vector2(1.0, 1.0), av_outer_r.size - Vector2(2.0, 2.0)), false)
	else:
		var leaf_ic := M.get_duotone_icon("leaf", 12, false)
		if leaf_ic != null:
			draw_texture(leaf_ic, Vector2(roundf(sbar.end.x - 12.0 - 5.0), roundf(sbar.position.y + (sb_h - 12.0) * 0.5)))

	var body_top_gap := 4.0 if _is_compact else 6.0
	var body_bot_pad := 4.0 if _is_compact else 10.0
	var body := Rect2(_top_lcd.position.x + 8.0, sbar.end.y + body_top_gap, _top_lcd.size.x - 16.0, _top_lcd.end.y - sbar.end.y - body_top_gap - body_bot_pad)
	var idx := clampi(_active_idx(), 0, APPS.size() - 1)
	var ad: Dictionary = APPS[idx] as Dictionary
	var aid := String(ad["id"])
	var app_nm := String(ad["short"])
	var unlocked := _is_app_unlocked(aid)
	var bells_n := wallet.pocket_bells if wallet != null else 0
	var miles_n := wallet.miles if wallet != null else 0
	var claim_n := nook_miles.count_claimable_total() if nook_miles != null else 0
	var coin_ic := M.get_duotone_icon("coin", 12, false)
	var mile_ic := M.get_duotone_icon("nook_stamp", 12, false)

	if _is_compact:
		if aid == "passport" and live_portrait_tex != null:
			var pv_r := Rect2(roundf(body.position.x + 2.0), roundf(body.position.y + (body.size.y - 28.0) * 0.5), 28.0, 28.0)
			M.draw_cozy_card(self, pv_r, Color("#FAF6EA"), M.COL_RULE, Color(0, 0, 0, 0), 2.0)
			draw_texture_rect(live_portrait_tex, Rect2(pv_r.position + Vector2(2.0, 2.0), pv_r.size - Vector2(4.0, 4.0)), false)
		else:
			var ic := M.get_duotone_icon(String(ad["icon"]), 24, not unlocked)
			if ic != null:
				draw_texture(ic, Vector2(roundf(body.position.x + 4.0), roundf(body.position.y + (body.size.y - 24.0) * 0.5)))
		var half_bh := body.size.y * 0.5
		var rx := roundf(body.position.x + 36.0)
		var rw := body.end.x - rx - 2.0
		M.draw_text(self, f, Vector2(rx, M.text_baseline_y(body.position.y, half_bh, 12)), app_nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if unlocked else M.COL_SCREEN_DIM)
		var badge_c := ""
		var badge_col := M.COL_SCREEN_DIM
		if not unlocked:
			badge_c = "未解锁"
		elif aid == "nook_miles" and claim_n > 0:
			badge_c = "%d 项可领" % claim_n
			badge_col = M.COL_HOT_SIDE
		if not badge_c.is_empty():
			M.draw_text(self, f, Vector2(rx, M.text_baseline_y(body.position.y, half_bh, 12)), badge_c, HORIZONTAL_ALIGNMENT_RIGHT, rw, 12, badge_col)
		var r2_y := body.position.y + half_bh
		var bx_c := rx
		if coin_ic != null:
			draw_texture(coin_ic, Vector2(bx_c, roundf(r2_y + (half_bh - 12.0) * 0.5)))
			bx_c += 15.0
		var b_s := IsleWalletScript.format_number(bells_n)
		M.draw_text(self, f, Vector2(bx_c, M.text_baseline_y(r2_y, half_bh, 12)), b_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
		var mx_c := bx_c + M.measure_text_px(b_s, 12) + 14.0
		if mile_ic != null:
			draw_texture(mile_ic, Vector2(mx_c, roundf(r2_y + (half_bh - 12.0) * 0.5)))
			mx_c += 15.0
		var m_s := IsleWalletScript.format_number(miles_n)
		M.draw_text(self, f, Vector2(mx_c, M.text_baseline_y(r2_y, half_bh, 12)), m_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		return

	# Standard 1320x828 Balanced Dual-Column Upper Screen (124px Live Preview + Right Clean Status)
	var left_w := 124.0
	var preview_box := Rect2(body.position.x, body.position.y + 2.0, left_w, body.size.y - 4.0)
	var tx := roundf(preview_box.end.x + 12.0)

	if aid == "map" and _mini_map_tex != null:
		M.draw_lcd_screen(self, preview_box, true, false)
		var map_h := minf(preview_box.size.y - 10.0, (preview_box.size.x - 10.0) * 96.0 / 112.0)
		var map_w := roundf(map_h * 112.0 / 96.0)
		draw_texture_rect(_mini_map_tex, Rect2(roundf(preview_box.position.x + (left_w - map_w) * 0.5), roundf(preview_box.position.y + (preview_box.size.y - map_h) * 0.5), map_w, map_h), false)
	elif aid == "passport":
		M.draw_lcd_screen(self, preview_box, false, false)
		var face_tex: Texture2D = live_portrait_tex
		if face_tex == null:
			var preset := onboarding.player_preset if onboarding != null else "clover"
			face_tex = ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), preset)
		if face_tex != null:
			var fsz := minf(88.0, preview_box.size.y - 14.0)
			draw_texture_rect(face_tex, Rect2(roundf(preview_box.position.x + (left_w - fsz) * 0.5), roundf(preview_box.position.y + (preview_box.size.y - fsz) * 0.5), fsz, fsz), false)
	else:
		M.draw_lcd_screen(self, preview_box, true, true)
		var ic := M.get_duotone_icon(String(ad["icon"]), 24, not unlocked)
		var stack_h := 50.0 if unlocked else 70.0
		var y0 := roundf(preview_box.position.y + (preview_box.size.y - stack_h) * 0.5)
		if ic != null:
			draw_texture(ic, Vector2(roundf(preview_box.position.x + (left_w - 24.0) * 0.5), y0))
		var bw := M.measure_text_px(app_nm, 12)
		M.draw_text(self, f, Vector2(roundf(preview_box.position.x + (left_w - bw) * 0.5), M.text_baseline_y(y0 + 34.0, 16.0, 12)), app_nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCOPE_INK)
		if not unlocked:
			var lk_s := "未解锁"
			var lkw := M.measure_text_px(lk_s, 12)
			M.draw_text(self, f, Vector2(roundf(preview_box.position.x + (left_w - lkw) * 0.5), M.text_baseline_y(y0 + 54.0, 16.0, 12)), lk_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	var max_rw := body.end.x - tx - 2.0
	var title_band_y := body.position.y + 4.0
	M.draw_text(self, f, Vector2(tx, M.text_baseline_y(title_band_y, 20.0, 15)), app_nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, M.COL_INK_DEEP if unlocked else M.COL_SCREEN_DIM)
	if not unlocked:
		M.draw_text(self, f, Vector2(tx, M.text_baseline_y(title_band_y, 20.0, 12)), "未解锁", HORIZONTAL_ALIGNMENT_RIGHT, max_rw, 12, M.COL_SCREEN_DIM)
	elif claim_n > 0:
		M.draw_text(self, f, Vector2(tx, M.text_baseline_y(title_band_y, 20.0, 12)), "%d 项可领" % claim_n, HORIZONTAL_ALIGNMENT_RIGHT, max_rw, 12, M.COL_HOT_SIDE)
	var div_y := title_band_y + 20.0 + 8.0
	M.draw_hairline(self, tx, div_y, max_rw)

	var rem_y := div_y + 10.0
	var rem_h := body.end.y - rem_y
	var row_h := 24.0
	var rows_tot := row_h * 2.0 + 8.0
	var ry0 := roundf(rem_y + maxf(0.0, (rem_h - rows_tot) * 0.5))
	if coin_ic != null:
		draw_texture(coin_ic, Vector2(tx, roundf(ry0 + (row_h - 12.0) * 0.5)))
	M.draw_text(self, f, Vector2(tx + 18.0, M.text_baseline_y(ry0, row_h, 12)), IsleWalletScript.format_number(bells_n), HORIZONTAL_ALIGNMENT_LEFT, max_rw - 18.0, 12, M.COL_SCREEN_INK)
	var ry1 := ry0 + row_h + 8.0
	if mile_ic != null:
		draw_texture(mile_ic, Vector2(tx, roundf(ry1 + (row_h - 12.0) * 0.5)))
	M.draw_text(self, f, Vector2(tx + 18.0, M.text_baseline_y(ry1, row_h, 12)), IsleWalletScript.format_number(miles_n), HORIZONTAL_ALIGNMENT_LEFT, max_rw - 18.0, 12, M.COL_ACCENT_TEXT)
