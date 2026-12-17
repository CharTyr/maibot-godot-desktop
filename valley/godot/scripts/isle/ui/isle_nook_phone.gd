extends Control
class_name IsleNookPhone
## MaiValley Cozy Rounded Millennium × Nintendo DS Lite Symmetric Dual-Screen Handheld (晴风双屏掌机):
## - True DS Lite symmetric clamshell proportions: upper lid & lower deck share exact width,
##   and BOTH recessed LCD screens share IDENTICAL width cleanly aligned top-to-bottom!
## - Clean, clutter-free bezel (no bulky side D-pad/ABXY buttons):
##     * Upper Lid: Compact symmetrical speaker dot grilles, 4-stripe retro emblem, and recessed
##       TOP DISPLAY showing live status bar + dynamic contextual preview for the focused App
##       (live island radar minimap for Map, player avatar+title for Passport, live Miles+/Bells!).
##     * Central Cylindrical Hinge Barrel: Sleek molded knuckles, mic dot, and glowing green Power LED.
##     * Lower Touch Deck: Matching-width recessed 4x3 Touch LCD w/ 12 rounded duotone-icon app tiles
##       + 3 sleek bottom hardware micro-buttons (Quick Miles / Real SFX Mute LED / Close Lid).
## - Supports direct mouse touch + silent keyboard arrow/WASD navigation, zero overflow at 1320 & 540!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleMapModalScript = preload("res://scripts/isle/ui/isle_map_modal.gd")

signal app_selected(app_id: String)
signal closed()

const APPS := [
	{"id": "camera", "short": "拍照", "full": "海岛相机 · 定格留影", "desc": "拍下海岛风景与伙伴瞬间", "icon": "camera", "bg": "#E1F0F8"},
	{"id": "nook_miles", "short": "里程", "full": "晴风里程 & 每日里程+", "desc": "领取每日翻倍里数与印章", "icon": "nook_stamp", "bg": "#DEF2E4"},
	{"id": "critterpedia", "short": "图鉴", "full": "三栖生物图鉴", "desc": "查看鱼虫海产出没时段", "icon": "butterfly", "bg": "#FAF0D0"},
	{"id": "diy", "short": "配方", "full": "DIY 与料理手册", "desc": "查阅已学会的手作与料理", "icon": "diy_card", "bg": "#F8E5D4"},
	{"id": "designs", "short": "设计", "full": "我的设计像素画板", "desc": "绘制专属地砖与像素服饰", "icon": "shirt_pen", "bg": "#F9E2E8"},
	{"id": "map", "short": "地图", "full": "全岛地形与导航地图", "desc": "查看岛屿地貌与帐篷分布", "icon": "map", "bg": "#E6F3D8"},
	{"id": "passport", "short": "护照", "full": "岛民护照与称号", "desc": "查看档案并自由搭配称号", "icon": "passport", "bg": "#E8EED8"},
	{"id": "neighbors", "short": "伙伴", "full": "岛上伙伴名录", "desc": "认识每位伙伴的性格喜好", "icon": "users", "bg": "#EFE8F6"},
	{"id": "designer", "short": "施工", "full": "岛屿创作家工程许可", "desc": "铺路、垒崖、开河塑岛屿", "icon": "hardhat", "bg": "#FCEAC0"},
	{"id": "shopping", "short": "购物", "full": "随身海岛目录购物", "desc": "随身订购家具次日寄达", "icon": "shop", "bg": "#FAE8D2"},
	{"id": "journal", "short": "手帐", "full": "海岛生活手帐", "desc": "翻阅每日点滴与天气预告", "icon": "book", "bg": "#E6F2E8"},
	{"id": "rescue", "short": "救援", "full": "紧急救援 · 返回广场", "desc": "一键安全送回服务处广场", "icon": "flag", "bg": "#E2EFF8"},
]

var clock: IsleClockScript
var nook_miles: IsleNookMilesScript
var onboarding: IsleOnboardingScript
var wallet: IsleWalletScript
var tile_map: IsleTileMapScript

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


func open_phone() -> void:
	is_open = true
	visible = true
	_hover_idx = -1
	_open_anim_t = 0.0
	_animating_open = true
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
	visible = false
	closed.emit()


func _active_idx() -> int:
	return _hover_idx if _hover_idx >= 0 else _focus_idx


func _launch_idx(idx: int) -> void:
	if idx < 0 or idx >= APPS.size():
		return
	var aid := String((APPS[idx] as Dictionary)["id"])
	if onboarding == null or onboarding.is_app_unlocked(aid):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		close_phone()
		app_selected.emit(aid)
	else:
		ValleyPocketUiTheme.play_sfx("tab", self)


func _move_cursor(dx: int, dy: int) -> void:
	var cols := 4
	var rows := 3
	var c := posmod((_focus_idx % cols) + dx, cols)
	var r := posmod((_focus_idx / cols) + dy, rows)
	_focus_idx = r * cols + c
	_hover_idx = -1
	ValleyPocketUiTheme.play_sfx("hover", self)
	queue_redraw()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y < 590.0)
	if _is_compact:
		# Symmetric Compact DS Lite Clamshell at 540x360 (388x340 centered, zero overflow!)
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
		_pill_miles_rect = Rect2(lcd_x, py_b, 98.0, 22.0)
		_pill_mute_rect = Rect2(lcd_x + 108.0, py_b, 102.0, 22.0)
		_pill_close_rect = Rect2(lcd_x + lcd_w - 72.0, py_b, 72.0, 22.0)
	else:
		# Classic DS Lite Symmetric Clamshell at 1320x828 (396x568 on left-center!)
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
		# Exact DS Lite symmetry: upper screen & lower touch screen share identical 328px width!
		var lcd_w := 328.0
		var lcd_x := roundf(px + (pw - lcd_w) * 0.5)
		_top_lcd = Rect2(lcd_x, py + 24.0, lcd_w, 186.0)
		_bot_lcd = Rect2(lcd_x, _bot_shell.position.y + 16.0, lcd_w, 250.0)
		var py_b := _bot_lcd.end.y + 10.0
		_pill_miles_rect = Rect2(lcd_x, py_b, 118.0, 28.0)
		_pill_mute_rect = Rect2(lcd_x + 128.0, py_b, 114.0, 28.0)
		_pill_close_rect = Rect2(lcd_x + lcd_w - 76.0, py_b, 76.0, 28.0)

	# 4x3 Touch-Screen App Grid cleanly centered inside _bot_lcd
	_app_rects.clear()
	var cols := 4
	var rows := 3
	var pad_x := 8.0 if _is_compact else 10.0
	var pad_y := 6.0 if _is_compact else 8.0
	var cell_w := floorf((_bot_lcd.size.x - pad_x * 2.0) / float(cols))
	var cell_h := floorf((_bot_lcd.size.y - pad_y * 2.0) / float(rows))
	var gx0 := roundf(_bot_lcd.position.x + (_bot_lcd.size.x - cell_w * float(cols)) * 0.5)
	var gy0 := roundf(_bot_lcd.position.y + (_bot_lcd.size.y - cell_h * float(rows)) * 0.5)
	for i in range(APPS.size()):
		var c := i % cols
		var r := i / cols
		_app_rects.append(Rect2(gx0 + float(c) * cell_w, gy0 + float(r) * cell_h, cell_w, cell_h))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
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
			ValleyPocketUiTheme.apply_bus_volume_levels(ValleyPocketUiTheme.ambience_volume_level, "off" if ValleyPocketUiTheme.sfx_muted else "soft")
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
	draw_rect(Rect2(hinge_r.position.x + 30.0, hinge_r.position.y + 2.0, 2.0, hinge_r.size.y - 4.0), M.COL_LINE, true)
	draw_rect(Rect2(hinge_r.end.x - 32.0, hinge_r.position.y + 2.0, 2.0, hinge_r.size.y - 4.0), M.COL_LINE, true)
	draw_rect(Rect2(roundf(hinge_r.position.x + hinge_r.size.x * 0.5 - 2.0), roundf(hinge_r.position.y + hinge_r.size.y * 0.5 - 2.0), 4.0, 4.0), M.COL_LINE, true)
	M.draw_led(self, Vector2(hinge_r.end.x - 22.0, roundf(hinge_r.position.y + (hinge_r.size.y - 8.0) * 0.5)), t > 0.15)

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
		var unlocked := (onboarding == null or onboarding.is_app_unlocked(aid))
		var r := _app_rects[i]
		var is_act := (i == active_i)
		var card_sz := 38.0 if _is_compact else 52.0
		var cr := Rect2(roundf(r.position.x + (r.size.x - card_sz) * 0.5), roundf(r.position.y + (2.0 if _is_compact else 4.0) + (-1.0 if is_act else 0.0)), card_sz, card_sz)
		var key_tone := "locked" if not unlocked else ("mint" if is_act else "normal")
		var face := M.draw_keycap(self, cr, key_tone, is_act and unlocked, is_act and unlocked)
		if unlocked and not is_act:
			draw_rect(Rect2(face.position.x + 1.0, face.position.y + 1.0, face.size.x - 2.0, face.size.y - 2.0), Color.html(String(ad["bg"])), true)
		var ic_px := 12 if _is_compact else 24
		var ic := M.get_duotone_icon(String(ad["icon"]), ic_px, not unlocked)
		if ic != null:
			draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - float(ic_px)) * 0.5), roundf(face.position.y + (face.size.y - float(ic_px)) * 0.5)))
		if aid == "nook_miles" and unlocked and nook_miles != null and nook_miles.count_claimable_total() > 0:
			M.draw_led(self, Vector2(cr.end.x - 7.0, cr.position.y - 2.0), true)
		var lbl := String(ad["short"])
		var lw := f.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		M.draw_text(self, f, Vector2(roundf(r.position.x + (r.size.x - lw) * 0.5), roundf(cr.end.y + (13.0 if _is_compact else 15.0))), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK if unlocked else M.COL_SCREEN_DIM)
	if lcd_wake < 1.0:
		var flash_b := (1.0 - lcd_wake) * 0.72
		draw_rect(Rect2(anim_bot_lcd.position + Vector2(3.0, 3.0), anim_bot_lcd.size - Vector2(6.0, 6.0)), Color(0.98, 0.97, 0.92, flash_b), true)
		var scan_yb := roundf(anim_bot_lcd.position.y + 4.0 + (anim_bot_lcd.size.y - 10.0) * lcd_wake)
		draw_rect(Rect2(anim_bot_lcd.position.x + 4.0, scan_yb, anim_bot_lcd.size.x - 8.0, 3.0), Color(0.56, 0.84, 0.63, 0.75 * (1.0 - lcd_wake)), true)

	# === 5. SLEEK BOTTOM HARDWARE MICRO-BUTTONS (Quick Miles / Real SFX Toggle / Close Lid) ===
	var has_claim := nook_miles != null and nook_miles.count_claimable_total() > 0
	var f_m := M.draw_keycap(self, _pill_miles_rect, "coral" if has_claim else "normal", false, false)
	var m_txt := "领里程" if _is_compact else ("里程 · 可领" if has_claim else "快捷里程")
	var m_tw := f.get_string_size(m_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	M.draw_text(self, f, Vector2(roundf(f_m.position.x + (f_m.size.x - m_tw) * 0.5), roundf(f_m.position.y + (f_m.size.y + f.get_ascent(12) - f.get_descent(12)) * 0.5)), m_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_HOT_INK if has_claim else M.COL_INK_DEEP)

	var is_muted := ValleyPocketUiTheme.sfx_muted
	var f_s := M.draw_keycap(self, _pill_mute_rect, "locked" if is_muted else "normal", is_muted, false)
	M.draw_led(self, Vector2(f_s.position.x + 6.0, roundf(f_s.position.y + (f_s.size.y - 8.0) * 0.5)), not is_muted)
	var s_txt := "已静音" if is_muted else ("音效开" if _is_compact else "音效 · 开")
	M.draw_text(self, f, Vector2(roundf(f_s.position.x + 18.0), roundf(f_s.position.y + (f_s.size.y + f.get_ascent(12) - f.get_descent(12)) * 0.5)), s_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM if is_muted else M.COL_INK_DEEP)

	var f_c := M.draw_keycap(self, _pill_close_rect, "normal", false, false)
	var c_txt := "合盖"
	var c_tw := f.get_string_size(c_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	M.draw_text(self, f, Vector2(roundf(f_c.position.x + (f_c.size.x - c_tw) * 0.5), roundf(f_c.position.y + (f_c.size.y + f.get_ascent(12) - f.get_descent(12)) * 0.5)), c_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)


func _draw_top_screen_content(f: Font) -> void:
	var sb_h := 18.0 if _is_compact else 22.0
	var sbar := Rect2(_top_lcd.position.x + 4.0, _top_lcd.position.y + 4.0, _top_lcd.size.x - 8.0, sb_h)
	draw_rect(sbar, M.COL_SCOPE, true)
	for b in range(3):
		var bh := 4.0 + float(b) * 3.0
		draw_rect(Rect2(sbar.position.x + 7.0 + float(b) * 4.0, sbar.position.y + 4.0 + (10.0 - bh), 2.0, bh), M.COL_ON, true)
	var iname := onboarding.island_name if onboarding != null else "晴风岛"
	var hm := clock.get_time_hm_string() if clock != null else "10:00"
	var status_s := "%s · %s" % [iname, hm]
	var sw := f.get_string_size(status_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	M.draw_text(self, f, Vector2(roundf(sbar.position.x + (sbar.size.x - sw) * 0.5), roundf(sbar.position.y + (sb_h + f.get_ascent(12) - f.get_descent(12)) * 0.5)), status_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCOPE_INK)
	var leaf_ic := M.get_duotone_icon("leaf", 12, false)
	if leaf_ic != null:
		draw_texture(leaf_ic, Vector2(roundf(sbar.end.x - 18.0), roundf(sbar.position.y + (sb_h - 12.0) * 0.5)))

	var body := Rect2(_top_lcd.position.x + 8.0, sbar.end.y + 5.0, _top_lcd.size.x - 16.0, _top_lcd.end.y - sbar.end.y - 10.0)
	var idx := clampi(_active_idx(), 0, APPS.size() - 1)
	var ad: Dictionary = APPS[idx] as Dictionary
	var aid := String(ad["id"])
	var unlocked := (onboarding == null or onboarding.is_app_unlocked(aid))

	if _is_compact:
		var ic := M.get_duotone_icon(String(ad["icon"]), 24, not unlocked)
		if ic != null:
			draw_texture(ic, Vector2(roundf(body.position.x + 4.0), roundf(body.position.y + (body.size.y - 24.0) * 0.5)))
		var title_s := String(ad["full"]) if unlocked else ("%s（随岛屿成长解锁）" % String(ad["short"]))
		M.draw_text(self, f, Vector2(roundf(body.position.x + 36.0), roundf(body.position.y + 18.0)), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
		var sub_s := String(ad["desc"])
		if aid == "nook_miles" and wallet != null:
			sub_s = "余额 %s 里 · 可领 %d 项" % [IsleWalletScript.format_number(wallet.miles), nook_miles.count_claimable_total() if nook_miles != null else 0]
		elif wallet != null:
			sub_s = "铃钱 %s · 里数 %s" % [IsleWalletScript.format_number(wallet.pocket_bells), IsleWalletScript.format_number(wallet.miles)]
		M.draw_text(self, f, Vector2(roundf(body.position.x + 36.0), roundf(body.position.y + 38.0)), sub_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if unlocked else M.COL_SCREEN_DIM)
		return

	# Standard 1320x828 Balanced Dual-Column Upper Screen (124px Live Preview + Right Telemetry!)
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
		var preset := onboarding.player_preset if onboarding != null else "clover"
		var face_tex := ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), preset)
		if face_tex != null:
			var fsz := minf(88.0, preview_box.size.y - 14.0)
			draw_texture_rect(face_tex, Rect2(roundf(preview_box.position.x + (left_w - fsz) * 0.5), roundf(preview_box.position.y + (preview_box.size.y - fsz) * 0.5), fsz, fsz), false)
	else:
		M.draw_lcd_screen(self, preview_box, true, true)
		var ic := M.get_duotone_icon(String(ad["icon"]), 24, not unlocked)
		if ic != null:
			draw_texture(ic, Vector2(roundf(preview_box.position.x + (left_w - 24.0) * 0.5), roundf(preview_box.position.y + 24.0)))
		var badge_s := String(ad["short"])
		var bw := f.get_string_size(badge_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		M.draw_text(self, f, Vector2(roundf(preview_box.position.x + (left_w - bw) * 0.5), roundf(preview_box.position.y + 68.0)), badge_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCOPE_INK)
		var st_tag := "准备就绪" if unlocked else "待解锁"
		var stw := f.get_string_size(st_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		M.draw_text(self, f, Vector2(roundf(preview_box.position.x + (left_w - stw) * 0.5), roundf(preview_box.end.y - 16.0)), st_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON if unlocked else M.COL_SCREEN_DIM)

	var max_rw := body.end.x - tx - 2.0
	var title_str := String(ad["full"])
	while title_str.length() > 4 and f.get_string_size(title_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > max_rw:
		title_str = title_str.substr(0, title_str.length() - 1)
	M.draw_text(self, f, Vector2(tx, roundf(body.position.y + 20.0)), title_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
	draw_rect(Rect2(tx, roundf(body.position.y + 28.0), max_rw, 1.0), M.COL_RULE, true)

	var desc_str := String(ad["desc"])
	while desc_str.length() > 4 and f.get_string_size(desc_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > max_rw:
		desc_str = desc_str.substr(0, desc_str.length() - 1)
	M.draw_text(self, f, Vector2(tx, roundf(body.position.y + 46.0)), desc_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	var bells_n := wallet.pocket_bells if wallet != null else 0
	var miles_n := wallet.miles if wallet != null else 0
	var claim_n := nook_miles.count_claimable_total() if nook_miles != null else 0
	M.draw_text(self, f, Vector2(tx, roundf(body.position.y + 78.0)), "铃钱：%s" % IsleWalletScript.format_number(bells_n), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
	M.draw_text(self, f, Vector2(tx, roundf(body.position.y + 100.0)), "里数：%s 里" % IsleWalletScript.format_number(miles_n), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
	var foot_s := ("待领：%d 项里程" % claim_n) if claim_n > 0 else "轻点下屏图标启动"
	M.draw_text(self, f, Vector2(tx, roundf(body.end.y - 10.0)), foot_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#C45E34") if claim_n > 0 else M.COL_SCREEN_DIM)
