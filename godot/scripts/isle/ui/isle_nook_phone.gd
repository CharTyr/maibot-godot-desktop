extends Control
class_name IsleNookPhone
## MaiValley Cozy Rounded Millennium Symmetric Dual-Screen Clamshell Handheld (双屏掌机):
## - Symmetric clamshell proportions: upper lid & lower deck share exact width,
##   and BOTH recessed LCD screens share IDENTICAL width cleanly aligned top-to-bottom!
## - Upper Lid: Compact symmetrical speaker dot grilles, 4-stripe retro emblem, and recessed
##   TOP DISPLAY showing live status bar (w/ optional live clothed player portrait badge)
##   + dynamic contextual preview for the focused App.
## - Central Cylindrical Hinge Barrel: Sleek molded knuckles, mic dot, and glowing green Power LED.
## - Lower Touch Deck: Matching-width recessed airy 4x2 two-page Touch LCD (16 rounded duotone-icon
##   app tiles: 8 on Page 1, 8 on Page 2, w/ tactile page strip) + centered companion chat hardware button.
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
signal companion_chat_requested()
signal companion_settings_requested()
signal closed()

const GRID_COLS: int = 4
const GRID_ROWS: int = 2
const APPS_PER_PAGE: int = GRID_COLS * GRID_ROWS

const APPS := [
	# Page 1: 8 core daily apps (full 4x2 grid!)
	{"id": "camera", "short": "拍照", "title": "拍立得相机", "desc": "拍下眼前的家园风景", "icon": "camera", "bg": "#E1F0F8"},
	{"id": "nook_miles", "short": "印记", "title": "生活印记", "desc": "盖章收集印记，兑换物品", "icon": "nook_stamp", "bg": "#DEF2E4"},
	{"id": "critterpedia", "short": "图鉴", "title": "生物图鉴", "desc": "查看鱼类、昆虫和水产", "icon": "butterfly", "bg": "#FAF0D0"},
	{"id": "diy", "short": "配方", "title": "工作台配方", "desc": "查看家具和料理配方", "icon": "diy_card", "bg": "#F8E5D4"},
	{"id": "map", "short": "地图", "title": "家园地图", "desc": "查看地形和当前位置", "icon": "map", "bg": "#E6F3D8"},
	{"id": "passport", "short": "护照", "title": "住民护照", "desc": "查看住民称号和家园特产", "icon": "passport", "bg": "#E8EED8"},
	{"id": "neighbors", "short": "伙伴", "title": "家园伙伴", "desc": "查看伙伴近况", "icon": "users", "bg": "#EFE8F6"},
	{"id": "journal", "short": "晨报", "title": "每日晨报", "desc": "查看今日天气和晨报", "icon": "newspaper", "bg": "#E6F2E8"},
	# Page 2: 8 creative & utility apps (Pattern Studio refactored for full wardrobe support!)
	{"id": "designs", "short": "图案", "title": "图案工坊", "desc": "为服饰和旗帜绘制图案", "icon": "shirt_pen", "bg": "#F9E2E8"},
	{"id": "designer", "short": "施工", "title": "地形施工", "desc": "铺设小径，改造水岸和地形", "icon": "hardhat", "bg": "#FCEAC0"},
	{"id": "album", "short": "相册", "title": "拍立得相册", "desc": "翻看收藏的照片", "icon": "camera_album", "bg": "#F7EBD8"},
	{"id": "saves", "short": "存档", "title": "家园存档", "desc": "保存、切换或备份家园", "icon": "save_card", "bg": "#E2F1F5"},
	{"id": "settings", "short": "设置", "title": "系统设置", "desc": "调整音量、画质和伙伴接入", "icon": "gear", "bg": "#EAE6DE"},
	{"id": "rescue", "short": "救援", "title": "紧急返家", "desc": "安全返回家门前", "icon": "lifebuoy", "bg": "#E2EFF8"},
	{"id": "focus", "short": "专注", "title": "番茄专注", "desc": "完成专注计时，获得印记", "icon": "focus_timer", "bg": "#E7F4EC"},
	{"id": "desktop_pet", "short": "桌宠", "title": "桌面陪伴", "desc": "让主角到桌面陪伴你", "icon": "desktop_pet", "bg": "#E1F2EE"},
]

var clock: IsleClockScript
var kernel_ref: Variant = null
var harbor_excursion: Variant = null
var nook_miles: IsleNookMilesScript
var onboarding: IsleOnboardingScript
var wallet: IsleWalletScript
var tile_map: IsleTileMapScript
var maibot_companion: Variant = null
var live_portrait_tex: Texture2D = null

var is_open: bool = false
var _phone_rect: Rect2 = Rect2()
var _top_shell: Rect2 = Rect2()
var _hinge_rect: Rect2 = Rect2()
var _bot_shell: Rect2 = Rect2()
var _top_lcd: Rect2 = Rect2()
var _bot_lcd: Rect2 = Rect2()
var _app_rects: Array[Rect2] = []
var _page_prev_rect: Rect2 = Rect2()
var _page_next_rect: Rect2 = Rect2()
var _page_dot_rects: Array[Rect2] = []
var _pill_chat_rect: Rect2 = Rect2()
var _pill_miles_rect: Rect2 = Rect2()
var _pill_mute_rect: Rect2 = Rect2()
var _pill_close_rect: Rect2 = Rect2()
var _top_companion_cfg_rect: Rect2 = Rect2()
var _mini_map_tex: ImageTexture = null
var _mini_map_sig: String = ""
var _last_audible_sfx_level: String = "medium"

var _focus_idx: int = 1
var _hover_idx: int = -1
var _page: int = 0
var _page_slide_t: float = 1.0
var _page_slide_dir: float = 1.0
var _tile_hop_t: float = 1.0
var _is_compact: bool = false
var _bezel_x: float = 26.0
var _card_sz: float = 36.0
var _inline_labels := false
var _open_anim_t: float = 1.0 # 0.0 -> 1.0 over 0.38s (dramatic clamshell hinge snap + double-stripe LCD wake + tile wave!)
var _animating_open: bool = false
var _layout_vp_size: Vector2 = Vector2.ZERO
var _last_focus_sec_drawn: int = -1
var _kstate: M.KeycapState = M.KeycapState.new()


static func _pop_back(t: float, c1: float = 2.05) -> float:
	var u := clampf(t, 0.0, 1.0)
	var c3 := c1 + 1.0
	var x := u - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


func _trigger_tile_hop() -> void:
	if DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		_tile_hop_t = 1.0
		return
	_tile_hop_t = 0.0
	set_process(true)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(func() -> void:
		if is_open:
			_compute_layout()
			queue_redraw()
	)


func setup(p_clock: IsleClockScript, p_miles: IsleNookMilesScript, p_onb: IsleOnboardingScript, p_wallet: IsleWalletScript = null, p_tile_map: IsleTileMapScript = null) -> void:
	clock = p_clock
	nook_miles = p_miles
	onboarding = p_onb
	wallet = p_wallet
	if tile_map != p_tile_map:
		tile_map = p_tile_map
		_mini_map_sig = ""
		_mini_map_tex = null


func _ensure_mini_map_tex() -> ImageTexture:
	if tile_map == null:
		return null
	var sig := "%d|%d|%d|%d" % [
		tile_map.get_instance_id(),
		int(tile_map.get("terrain_revision")) if tile_map.get("terrain_revision") != null else 0,
		int(tile_map.get("nav_revision")) if tile_map.get("nav_revision") != null else 0,
		tile_map.placements.size(),
	]
	if _mini_map_tex == null or sig != _mini_map_sig:
		_mini_map_sig = sig
		_mini_map_tex = IsleMapModalScript.render_tile_map_texture(tile_map)
	return _mini_map_tex


func set_live_portrait(tex: Texture2D) -> void:
	live_portrait_tex = tex
	if is_open:
		queue_redraw()


func open_phone() -> void:
	# Kill any in-flight close tween & restore input/visuals before reopening (prevents S1-P0-33 invisible deadlock!)
	IsleMotionScript.cancel_motion(self, true, false)
	mouse_filter = Control.MOUSE_FILTER_STOP
	scale = Vector2.ONE
	position.y = 0.0
	is_open = true
	visible = true
	_hover_idx = -1
	_page = clampi(_focus_idx / APPS_PER_PAGE, 0, _page_count() - 1)
	_page_slide_t = 1.0
	_tile_hop_t = 1.0
	_kstate.reset(self)
	var is_hl := DisplayServer.get_name() == "headless"
	_open_anim_t = 1.0 if is_hl else 0.0
	_animating_open = not is_hl
	modulate.a = 0.0 if (_animating_open and IsleMotionScript.is_reduced_motion()) else 1.0
	var f_act_open := (nook_miles != null and nook_miles.focus_active)
	_last_focus_sec_drawn = nook_miles.get_focus_remaining_sec() if f_act_open else -1
	set_process(_animating_open or f_act_open)
	ValleyPocketUiTheme.play_sfx("drawer", self)
	_compute_layout()
	queue_redraw()


func _page_count() -> int:
	return maxi(1, int(ceil(float(APPS.size()) / float(APPS_PER_PAGE))))


func _set_page(new_page: int) -> void:
	var np := posmod(new_page, _page_count())
	if np == _page:
		return
	_top_companion_cfg_rect = Rect2()
	_page_slide_dir = 1.0 if new_page > _page else -1.0
	_page = np
	_page_slide_t = 1.0 if (DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion()) else 0.0
	if _page_slide_t < 1.0:
		set_process(true)
	_hover_idx = -1
	var p_start := _page * APPS_PER_PAGE
	var p_end := mini(APPS.size() - 1, p_start + APPS_PER_PAGE - 1)
	if _focus_idx < p_start or _focus_idx > p_end:
		_focus_idx = p_start
		_trigger_tile_hop()
	ValleyPocketUiTheme.play_sfx("tab", self)
	_compute_layout()
	queue_redraw()


func finish_open_animation_immediately() -> void:
	_open_anim_t = 1.0
	_animating_open = false
	_page_slide_t = 1.0
	_tile_hop_t = 1.0
	modulate.a = 1.0
	set_process(is_open and nook_miles != null and nook_miles.focus_active)
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	var dirty := false
	var rm := IsleMotionScript.is_reduced_motion()
	if _animating_open:
		if rm:
			_open_anim_t = minf(1.0, _open_anim_t + delta / 0.16)
			modulate.a = IsleMotionScript.ease_out_ui(_open_anim_t)
		else:
			_open_anim_t = minf(1.0, _open_anim_t + delta / 0.38)
			if modulate.a < 1.0:
				modulate.a = 1.0
		if _open_anim_t >= 1.0:
			_open_anim_t = 1.0
			_animating_open = false
			modulate.a = 1.0
		dirty = true
	if _page_slide_t < 1.0:
		if rm:
			_page_slide_t = 1.0
		else:
			_page_slide_t = minf(1.0, _page_slide_t + delta / 0.21)
		dirty = true
	if _tile_hop_t < 1.0:
		if rm:
			_tile_hop_t = 1.0
		else:
			_tile_hop_t = minf(1.0, _tile_hop_t + delta / 0.15)
		dirty = true
	var f_act := (nook_miles != null and nook_miles.focus_active)
	if f_act:
		var f_rem := nook_miles.get_focus_remaining_sec()
		if f_rem != _last_focus_sec_drawn:
			_last_focus_sec_drawn = f_rem
			dirty = true
	elif _last_focus_sec_drawn != -1:
		_last_focus_sec_drawn = -1
		dirty = true
	if dirty:
		queue_redraw()
	if not _animating_open and _page_slide_t >= 1.0 and _tile_hop_t >= 1.0 and not f_act:
		set_process(false)


func close_phone(immediate: bool = false) -> void:
	if not is_open:
		return
	is_open = false
	_animating_open = false
	_tile_hop_t = 1.0
	set_process(false)
	_kstate.reset(self)
	if immediate or IsleMotionScript.force_immediate_close or DisplayServer.get_name() == "headless":
		IsleMotionScript.cancel_motion(self, true, false)
		visible = false
		modulate.a = 1.0
		closed.emit()
		return
	IsleMotionScript.animate_modal_close(self, func() -> void:
		modulate.a = 1.0
		closed.emit()
	)


func _active_idx() -> int:
	return _hover_idx if _hover_idx >= 0 else _focus_idx


func _is_app_unlocked(aid: String) -> bool:
	if aid in ["saves", "settings"]:
		return true
	if onboarding == null:
		return true
	if not onboarding.phone_unlocked:
		return false
	if aid in ["journal", "album", "focus"]:
		return true
	if aid == "desktop_pet":
		return onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE
	return onboarding.is_app_unlocked(aid)


func _launch_idx(idx: int) -> void:
	if idx < 0 or idx >= APPS.size():
		return
	var aid := String((APPS[idx] as Dictionary)["id"])
	if _is_app_unlocked(aid):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		# Synchronous close before launching target app prevents 115ms fade-over & reopen races!
		close_phone(true)
		app_selected.emit(aid)
		app_launched.emit(aid)
	else:
		ValleyPocketUiTheme.play_sfx("deny", self)


func _move_cursor(dx: int, dy: int) -> void:
	var local_i := clampi(_focus_idx - _page * APPS_PER_PAGE, 0, APPS_PER_PAGE - 1)
	var c := local_i % GRID_COLS
	var r := local_i / GRID_COLS
	var next_c := c + dx
	var next_r := posmod(r + dy, GRID_ROWS)
	var next_page := _page
	if next_c >= GRID_COLS:
		next_page = posmod(_page + 1, _page_count())
		next_c = 0
	elif next_c < 0:
		next_page = posmod(_page - 1, _page_count())
		next_c = GRID_COLS - 1
	var cand := next_page * APPS_PER_PAGE + next_r * GRID_COLS + next_c
	var page_max := mini(APPS.size() - 1, next_page * APPS_PER_PAGE + APPS_PER_PAGE - 1)
	if dx > 0 and next_page == _page and cand > page_max:
		next_page = posmod(_page + 1, _page_count())
		next_c = 0
		cand = next_page * APPS_PER_PAGE + next_r * GRID_COLS + next_c
		page_max = mini(APPS.size() - 1, next_page * APPS_PER_PAGE + APPS_PER_PAGE - 1)
	if cand > page_max:
		cand = page_max
	if next_page != _page:
		_page_slide_dir = 1.0 if dx > 0 else -1.0
		_page = next_page
		_page_slide_t = 1.0 if (DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion()) else 0.0
		if _page_slide_t < 1.0:
			set_process(true)
		ValleyPocketUiTheme.play_sfx("tab", self)
	else:
		ValleyPocketUiTheme.play_sfx("select", self)
	var next_focus := clampi(cand, 0, APPS.size() - 1)
	var focus_changed := (next_focus != _focus_idx)
	_focus_idx = next_focus
	_hover_idx = -1
	if focus_changed:
		_top_companion_cfg_rect = Rect2()
		_trigger_tile_hop()
	_compute_layout()
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"pill_chat": _pill_chat_rect,
		"page_prev": _page_prev_rect,
		"page_next": _page_next_rect,
	}
	for pi in range(_page_dot_rects.size()):
		hits["page_%d" % pi] = _page_dot_rects[pi]
	if _top_companion_cfg_rect.has_area():
		hits["top_companion_cfg"] = _top_companion_cfg_rect
	var p_start := _page * APPS_PER_PAGE
	for li in range(_app_rects.size()):
		hits["app_%d" % (p_start + li)] = _app_rects[li]
	return hits


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	# Authentic 1:1 Symmetric Nintendo DS Lite Clamshell:
	# Upper lid & lower deck ALWAYS share exact 1:1 height (top_h == bot_h) and identical LCD width,
	# so the upper screen NEVER gets squished at ANY viewport resolution (1320x828, 1280x720, 1920x1080, 540x360, 800x500)!
	_is_compact = (vs.x <= 760.0 or vs.y < 590.0)
	var pw: float
	var total_h: float
	var hinge_h: float
	var hinge_over: float
	var top_pad_t: float
	var top_pad_b: float
	var bot_pad_t: float
	var pill_h: float
	var pill_gap_top: float
	var pill_gap_bot: float

	if vs.y >= 600.0 and vs.x >= 800.0:
		# Generous Unscaled Desktop Clamshell (e.g. 1320x828 unscaled)
		total_h = clampf(roundf(vs.y - 56.0), 500.0, 560.0)
		hinge_h = 16.0
		pw = clampf(roundf(total_h * 0.80), 400.0, minf(448.0, vs.x - 40.0))
		_bezel_x = 32.0
		hinge_over = 4.0
		top_pad_t = 16.0
		top_pad_b = 12.0
		bot_pad_t = 12.0
		pill_h = 28.0
		pill_gap_top = 8.0
		pill_gap_bot = 12.0
	elif vs.y >= 396.0:
		# Primary 2x Pixel Desktop Clamshell (660x414 @ 1320x828 & 800x500!)
		total_h = clampf(roundf(vs.y - 40.0), 360.0, 424.0)
		hinge_h = 16.0
		pw = clampf(roundf(total_h * 0.96), 356.0, minf(384.0, vs.x - 24.0))
		_bezel_x = 24.0
		hinge_over = 4.0
		top_pad_t = 12.0
		top_pad_b = 8.0
		bot_pad_t = 8.0
		pill_h = 24.0
		pill_gap_top = 8.0
		pill_gap_bot = 8.0
	else:
		# Compact Short-Viewport Clamshell (640x360 @ 1080p/720p & 540x360!)
		total_h = minf(roundf(vs.y - 12.0), 344.0)
		hinge_h = 12.0
		pw = clampf(roundf(total_h * 1.02), 336.0, minf(356.0, vs.x - 16.0))
		_bezel_x = 24.0
		hinge_over = 4.0
		top_pad_t = 8.0
		top_pad_b = 8.0
		bot_pad_t = 8.0
		pill_h = 20.0
		pill_gap_top = 4.0
		pill_gap_bot = 4.0 if vs.y < 320.0 else 8.0

	# On short Android screens, keep two full rows of labels above the pager.
	var touch_pager := OS.has_feature("android") and vs.y < 360.0
	if touch_pager:
		total_h = minf(344.0, vs.y - 8.0)
	var top_h := floorf((total_h - hinge_h) * 0.5)
	if touch_pager:
		top_h = minf(top_h, total_h - hinge_h - 144.0)
	var bot_h := total_h - hinge_h - top_h
	var sum_h := top_h + hinge_h + bot_h
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - sum_h) * 0.5)
	_top_shell = Rect2(px, py, pw, top_h)
	_hinge_rect = Rect2(px - hinge_over, py + top_h - 2.0, pw + hinge_over * 2.0, hinge_h + 4.0)
	_bot_shell = Rect2(px, py + top_h + hinge_h, pw, bot_h)
	_phone_rect = Rect2(px - hinge_over, py, pw + hinge_over * 2.0, sum_h)

	# Identical LCD width on upper & lower shells (exact clamshell symmetry!)
	var lcd_w := roundf(pw - _bezel_x * 2.0)
	var lcd_x := roundf(px + (pw - lcd_w) * 0.5)
	_top_lcd = Rect2(lcd_x, py + top_pad_t, lcd_w, maxf(96.0, top_h - top_pad_t - top_pad_b))
	var bot_lcd_h := bot_h - bot_pad_t - pill_gap_top - pill_h - pill_gap_bot
	_bot_lcd = Rect2(lcd_x, _bot_shell.position.y + bot_pad_t, lcd_w, bot_lcd_h)

	# Single centered companion chat hardware button cleanly beneath lower touch LCD
	var py_b := roundf(_bot_lcd.end.y + pill_gap_top)
	var chat_w := clampf(roundf(lcd_w * 0.44), 112.0, 148.0)
	_pill_chat_rect = Rect2(lcd_x + roundf((lcd_w - chat_w) * 0.5), py_b, chat_w, pill_h)
	_pill_miles_rect = Rect2()
	_pill_mute_rect = Rect2()
	_pill_close_rect = Rect2()

	# Airy 4x2 Touch-Screen App Grid (4px micro-margins, clear separation from page indicator strip!)
	_app_rects.clear()
	var pager_h := 20.0
	var pager_bot := M.SP_4
	var pager_gap := M.SP_4
	var pad_x := M.SP_16 if _bot_lcd.size.x >= 300.0 else M.SP_12
	var pad_top := M.SP_4
	var grid_h := _bot_lcd.size.y - pad_top - pager_h - pager_bot - pager_gap
	if touch_pager:
		grid_h = _bot_lcd.size.y - pad_top * 2.0
	var cell_w := floorf((_bot_lcd.size.x - pad_x * 2.0) / float(GRID_COLS))
	var cell_h := floorf(grid_h / float(GRID_ROWS))
	# Switch to side-by-side icon and label before stacked captions would
	# collide with the next row or the page controls.
	_inline_labels = cell_h < 46.0
	var raw_card := clampf(cell_h - 18.0, 28.0, 46.0)
	if _inline_labels:
		raw_card = clampf(minf(cell_h - 4.0, cell_w - 38.0), 24.0, 32.0)
	_card_sz = floorf(raw_card * 0.5) * 2.0
	var gx0 := roundf(_bot_lcd.position.x + (_bot_lcd.size.x - cell_w * float(GRID_COLS)) * 0.5)
	var gy0 := roundf(_bot_lcd.position.y + pad_top + (grid_h - cell_h * float(GRID_ROWS)) * 0.5)
	var p_start := _page * APPS_PER_PAGE
	var p_cnt := mini(APPS_PER_PAGE, maxi(0, APPS.size() - p_start))
	for li in range(p_cnt):
		var c := li % GRID_COLS
		var r := li / GRID_COLS
		_app_rects.append(Rect2(gx0 + float(c) * cell_w, gy0 + float(r) * cell_h, cell_w, cell_h))

	# Centered tactile Nintendo page indicator ([◀]  ● ○  [▶]) at bottom of lower touch LCD
	var p_cnt_pages := _page_count()
	var py_pg := roundf(_bot_lcd.end.y - pager_h - pager_bot + 1.0)
	var arrow_w := 28.0
	var dots_span := 44.0
	var tot_pg_w := arrow_w * 2.0 + dots_span + 16.0
	var pg_x0 := roundf(_bot_lcd.position.x + (_bot_lcd.size.x - tot_pg_w) * 0.5)
	_page_prev_rect = Rect2(pg_x0, py_pg, arrow_w, pager_h)
	_page_next_rect = Rect2(pg_x0 + tot_pg_w - arrow_w, py_pg, arrow_w, pager_h)
	_page_dot_rects.clear()
	var dot_area_x := _page_prev_rect.end.x + 8.0
	var dot_step := dots_span / float(maxi(1, p_cnt_pages))
	for pi in range(p_cnt_pages):
		_page_dot_rects.append(Rect2(roundf(dot_area_x + float(pi) * dot_step), py_pg, roundf(dot_step), pager_h))
	if touch_pager:
		_page_prev_rect = Rect2(lcd_x, py_b, 36, pill_h)
		_page_next_rect = Rect2(_bot_lcd.end.x - 36.0, py_b, 36, pill_h)
		_page_dot_rects[0] = Rect2(_page_prev_rect.end.x + 6.0, py_b, 22, pill_h)
		_page_dot_rects[1] = Rect2(_page_next_rect.position.x - 28.0, py_b, 22, pill_h)
	_layout_vp_size = vs


var _app_touch_index := -1
var _app_touch_start := Vector2.ZERO


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	var clicked := _kstate.update_click(self, event, _collect_hit_rects())
	if OS.has_feature("android") and event is InputEventScreenTouch:
		if event.pressed:
			for rect in _app_rects:
				if rect.has_point(event.position):
					_app_touch_index = event.index
					_app_touch_start = event.position
					break
		elif event.index == _app_touch_index:
			_app_touch_index = -1
			var swipe: Vector2 = event.position - _app_touch_start
			if not event.canceled:
				if absf(swipe.x) >= 32.0 and absf(swipe.x) > absf(swipe.y):
					_set_page(_page + (1 if swipe.x < 0 else -1))
				elif swipe.length() < 12.0:
					for i in _app_rects.size():
						if _app_rects[i].has_point(_app_touch_start):
							_focus_idx = _page * APPS_PER_PAGE + i
							_launch_idx(_focus_idx)
							break
			accept_event()
		return
	if event is InputEventMouseMotion:
		var mp: Vector2 = (event as InputEventMouseMotion).position
		var hi := -1
		var p_start := _page * APPS_PER_PAGE
		for li in range(_app_rects.size()):
			if _app_rects[li].has_point(mp):
				hi = p_start + li
				break
		if hi != _hover_idx:
			_hover_idx = hi
			if hi >= 0:
				_top_companion_cfg_rect = Rect2()
				_focus_idx = hi
				_trigger_tile_hop()
			queue_redraw()
	elif event is InputEventMouseButton and (event.pressed or clicked) and not event.canceled:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_page(_page + 1)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_page(_page - 1)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_phone()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not clicked:
			if not _phone_rect.has_point(mb.position):
				close_phone()
			elif _kstate.pressed_id.begins_with("app_"):
				_focus_idx = _kstate.pressed_id.trim_prefix("app_").to_int()
				_hover_idx = -1
				queue_redraw()
			accept_event()
			return
		# 0. Page navigation controls (◀ / ● ○ / ▶)
		if _page_prev_rect.has_point(mb.position):
			_set_page(_page - 1)
			accept_event()
			return
		if _page_next_rect.has_point(mb.position):
			_set_page(_page + 1)
			accept_event()
			return
		for pi in range(_page_dot_rects.size()):
			if _page_dot_rects[pi].has_point(mb.position):
				_set_page(pi)
				accept_event()
				return
		# 0b. Top screen companion settings shortcut pill (when desktop_pet is focused)
		if _top_companion_cfg_rect.has_area() and _top_companion_cfg_rect.has_point(mb.position):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_phone()
			companion_settings_requested.emit()
			accept_event()
			return
		# 1. Bottom sleek centered companion chat hardware button
		if _pill_chat_rect.has_point(mb.position):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_phone()
			companion_chat_requested.emit()
			accept_event()
			return
		# 2. Touch-screen app icon click
		var p_start_c := _page * APPS_PER_PAGE
		for li in range(_app_rects.size()):
			if _app_rects[li].has_point(mb.position):
				if OS.has_feature("android") and mb.device == InputEvent.DEVICE_ID_EMULATION:
					accept_event()
					return
				var gi := p_start_c + li
				_focus_idx = gi
				_launch_idx(gi)
				accept_event()
				return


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
			KEY_ESCAPE:
				ValleyPocketUiTheme.play_sfx("close", self)
				close_phone()
				get_viewport().set_input_as_handled()


func _draw() -> void:
	if not is_open and not IsleMotionScript.is_closing(self):
		return
	if _app_rects.is_empty() or _layout_vp_size != size:
		_compute_layout()
	if _app_rects.is_empty():
		return
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return

	var t := clampf(_open_anim_t, 0.0, 1.0)
	var rm := IsleMotionScript.is_reduced_motion()
	var lid_t := 1.0
	var lid_h_scale := 1.0
	var slide_y := 0.0
	var lcd_wake := 1.0
	var lcd_flash_active := false
	if not rm:
		var lid_u := clampf(t / 0.58, 0.0, 1.0)
		var lid_back := _pop_back(lid_u, 1.65)
		lid_t = clampf(lid_back, 0.0, 1.07)
		lid_h_scale = clampf(0.08 + 0.92 * lid_back, 0.08, 1.07)
		var sweep_u := clampf(t / 0.62, 0.0, 1.0)
		var sweep_k := _pop_back(sweep_u, 2.05)
		var rise_px := 34.0 if _is_compact else 56.0
		var min_slide_y := maxf(-6.0, 2.0 - _top_shell.position.y)
		slide_y = clampf(roundf((1.0 - sweep_k) * rise_px), min_slide_y, rise_px)
		if t >= 0.42:
			lcd_wake = clampf((t - 0.42) / 0.30, 0.0, 1.0)
			lcd_flash_active = (t < 0.72)
		else:
			lcd_wake = 0.0

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.18, 0.16, 0.14, 0.36 * clampf(lid_t, 0.0, 1.0)), true)

	# Compute animated clamshell lid rect unfolding upward around central hinge barrel!
	var hinge_r := Rect2(_hinge_rect.position + Vector2(0.0, slide_y), _hinge_rect.size)
	var bot_r := Rect2(_bot_shell.position + Vector2(0.0, slide_y), _bot_shell.size)
	var max_top_h := maxf(_top_shell.size.y, hinge_r.position.y)
	var cur_top_h := minf(max_top_h, roundf(maxf(14.0, _top_shell.size.y * lid_h_scale)))
	var top_r := Rect2(_top_shell.position.x, hinge_r.position.y + 2.0 - cur_top_h, _top_shell.size.x, cur_top_h)

	# === 1. UPPER CLAMSHELL LID (Unfolds from central hinge!) ===
	M.draw_chassis(self, top_r, true, M.COL_PANEL)
	if lid_h_scale >= 0.90:
		var spk_y := roundf(_top_lcd.position.y + slide_y + _top_lcd.size.y * 0.5 - 6.0)
		var spk_lx := roundf(top_r.position.x + maxf(6.0, (_bezel_x - 6.0) * 0.5))
		var spk_rx := roundf(top_r.end.x - maxf(12.0, (_bezel_x + 6.0) * 0.5))
		M.draw_speaker_dots(self, Vector2(spk_lx, spk_y), 2, 3)
		M.draw_speaker_dots(self, Vector2(spk_rx, spk_y), 2, 3)
		if not _is_compact:
			M.draw_rainbow_emblem(self, Vector2(_top_lcd.position.x, top_r.position.y + 5.0), 8.0)
			M.draw_vent_louvers(self, _top_lcd.end.x, top_r.position.y + 6.0, 5, 8.0)
		var anim_top_lcd := Rect2(_top_lcd.position + Vector2(0.0, slide_y), _top_lcd.size)
		M.draw_lcd_screen(self, anim_top_lcd, false, true)
		if rm or t >= 0.42:
			if slide_y != 0.0:
				draw_set_transform(Vector2(0.0, slide_y), 0.0, Vector2.ONE)
			_draw_top_screen_content(f)
			if slide_y != 0.0:
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif not rm:
			draw_rect(Rect2(anim_top_lcd.position + Vector2(3.0, 3.0), anim_top_lcd.size - Vector2(6.0, 6.0)), Color(0.89, 0.92, 0.87, 0.84), true)
		if lcd_flash_active:
			var flash_a := pow(1.0 - lcd_wake, 1.35) * 0.86
			draw_rect(Rect2(anim_top_lcd.position + Vector2(3.0, 3.0), anim_top_lcd.size - Vector2(6.0, 6.0)), Color(0.93, 0.99, 0.94, flash_a), true)
			var scan_prog := IsleMotionScript.ease_out_ui(lcd_wake)
			var scan_y1 := roundf(anim_top_lcd.position.y + 4.0 + (anim_top_lcd.size.y - 12.0) * scan_prog)
			var scan_y2 := maxf(anim_top_lcd.position.y + 4.0, scan_y1 - 7.0)
			draw_rect(Rect2(anim_top_lcd.position.x + 4.0, scan_y1, anim_top_lcd.size.x - 8.0, 3.0), Color(0.46, 0.92, 0.62, 0.88 * (1.0 - lcd_wake)), true)
			draw_rect(Rect2(anim_top_lcd.position.x + 4.0, scan_y2, anim_top_lcd.size.x - 8.0, 2.0), Color(0.68, 0.98, 0.78, 0.62 * (1.0 - lcd_wake)), true)

	# === 2. LOWER TOUCH DECK (Exact matching width + subtle embossed DS tactile D-Pad / ABXY!) ===
	M.draw_chassis(self, bot_r, true, M.COL_SHELL)
	if _bezel_x >= 20.0:
		var ctrl_cy := roundf(_bot_lcd.position.y + slide_y + _bot_lcd.size.y * 0.5)
		var dpx := roundf(bot_r.position.x + _bezel_x * 0.5)
		var emb_s := Color("#C2B69E")
		var emb_hi := Color("#FBF6E9", 0.72)
		# Embossed tactile D-pad cross on left bezel
		draw_rect(Rect2(dpx - 6.0, ctrl_cy - 1.0, 12.0, 4.0), emb_hi, true)
		draw_rect(Rect2(dpx - 1.0, ctrl_cy - 6.0, 4.0, 12.0), emb_hi, true)
		draw_rect(Rect2(dpx - 6.0, ctrl_cy - 2.0, 12.0, 4.0), emb_s, true)
		draw_rect(Rect2(dpx - 2.0, ctrl_cy - 6.0, 4.0, 12.0), emb_s, true)
		draw_rect(Rect2(dpx - 1.0, ctrl_cy - 1.0, 2.0, 2.0), Color("#B0A48C"), true)
		# Embossed tactile ABXY diamond micro-dots on right bezel
		var abx := roundf(bot_r.end.x - _bezel_x * 0.5)
		for off: Vector2 in [Vector2(0, -5), Vector2(0, 5), Vector2(-5, 0), Vector2(5, 0)]:
			draw_rect(Rect2(abx + off.x - 1.0, ctrl_cy + off.y, 3.0, 3.0), emb_hi, true)
			draw_rect(Rect2(abx + off.x - 1.0, ctrl_cy + off.y - 1.0, 3.0, 3.0), emb_s, true)

	# === 3. CENTRAL ROUNDED CLAMSHELL HINGE BARREL ===
	M.draw_chassis(self, hinge_r, false, Color("#CFC5AF"))
	draw_rect(Rect2(hinge_r.position.x + 3.0, hinge_r.position.y + 2.0, hinge_r.size.x - 6.0, 1.0), Color("#F6F1E3", 0.78), true)
	draw_rect(Rect2(hinge_r.position.x + 28.0, hinge_r.position.y + 2.0, 1.0, hinge_r.size.y - 4.0), M.COL_LINE, true)
	draw_rect(Rect2(hinge_r.position.x + 29.0, hinge_r.position.y + 2.0, 1.0, hinge_r.size.y - 4.0), Color("#F6F1E3", 0.72), true)
	draw_rect(Rect2(hinge_r.end.x - 30.0, hinge_r.position.y + 2.0, 1.0, hinge_r.size.y - 4.0), M.COL_LINE, true)
	draw_rect(Rect2(hinge_r.end.x - 29.0, hinge_r.position.y + 2.0, 1.0, hinge_r.size.y - 4.0), Color("#F6F1E3", 0.72), true)
	var seam_x := roundf(hinge_r.position.x + (hinge_r.size.x - 18.0) * 0.5)
	var seam_y := roundf(hinge_r.position.y + hinge_r.size.y * 0.5 - 1.0)
	draw_rect(Rect2(seam_x, seam_y, 18.0, 1.0), M.COL_LINE, true)
	draw_rect(Rect2(seam_x, seam_y + 1.0, 18.0, 1.0), Color("#F6F1E3", 0.78), true)
	draw_rect(Rect2(seam_x + 2.0, seam_y + 2.0, 14.0, 1.0), Color("#B8AE98", 0.65), true)
	var led_pos := Vector2(hinge_r.end.x - 20.0, roundf(hinge_r.position.y + (hinge_r.size.y - 6.0) * 0.5))
	if not rm and t > 0.14 and t < 0.48:
		var halo_u := sin(clampf((t - 0.14) / 0.34, 0.0, 1.0) * PI)
		draw_rect(Rect2(led_pos - Vector2(3.0, 3.0), Vector2(12.0, 12.0)), Color(0.42, 0.94, 0.58, 0.32 * halo_u), true)
		draw_rect(Rect2(led_pos - Vector2(1.0, 1.0), Vector2(8.0, 8.0)), Color(0.75, 1.0, 0.82, 0.58 * halo_u), true)
	M.draw_led(self, led_pos, rm or t > 0.14)

	# === 4. LOWER TOUCH-SCREEN LCD (Exact same width as Upper Screen!) ===
	var anim_bot_lcd := Rect2(_bot_lcd.position + Vector2(0.0, slide_y), _bot_lcd.size)
	M.draw_lcd_screen(self, anim_bot_lcd, false, true)
	if not rm and t < 0.42:
		draw_rect(Rect2(anim_bot_lcd.position + Vector2(3.0, 3.0), anim_bot_lcd.size - Vector2(6.0, 6.0)), Color(0.89, 0.92, 0.87, 0.84), true)
	else:
		var active_i := _active_idx()
		var p_start_d := _page * APPS_PER_PAGE
		var slide_dx := 0.0
		if not rm and _page_slide_t < 1.0:
			var page_k := _pop_back(_page_slide_t, 1.85)
			# Limit travel to the LCD gutter so edge tiles stay visible and selectable.
			var travel := 8.0 if _inline_labels else 16.0
			slide_dx = roundf((1.0 - page_k) * travel) * _page_slide_dir
		var active_hop_y := 0.0
		if not rm and not _animating_open and _tile_hop_t < 1.0:
			if _tile_hop_t < 0.38:
				active_hop_y = -roundf(IsleMotionScript.ease_out_ui(_tile_hop_t / 0.38) * 4.0)
			else:
				var settle_u := (_tile_hop_t - 0.38) / 0.62
				active_hop_y = roundf(-4.0 * (1.0 - _pop_back(settle_u, 2.05)))
		var lcd_inner_l := anim_bot_lcd.position.x + 4.0
		var lcd_inner_r := anim_bot_lcd.end.x - 4.0
		var lcd_off := Vector2(0.0, slide_y)
		for li in range(_app_rects.size()):
			var i := p_start_d + li
			if i >= APPS.size():
				break
			var tile_dy := 0.0
			var tile_u := 1.0
			if not rm and t < 1.0:
				var col_i := li % GRID_COLS
				var row_i := li / GRID_COLS
				var diag := col_i + row_i
				var delay := float(diag) * 0.042
				tile_u = clampf((t - 0.44 - delay) / 0.38, 0.0, 1.0)
				if tile_u <= 0.001:
					continue
				tile_dy = roundf((1.0 - _pop_back(tile_u, 2.05)) * 20.0)
			var ad: Dictionary = APPS[i] as Dictionary
			var aid := String(ad["id"])
			var unlocked := _is_app_unlocked(aid)
			var base_r := _app_rects[li]
			var card_sz := _card_sz
			var lbl_h := 13.0
			var unit_h := card_sz if _inline_labels else card_sz + 1.0 + lbl_h
			var is_act := (i == active_i)
			var hop_dy := active_hop_y if is_act and not _kstate.is_pressed("app_%d" % i) else 0.0
			var base_unit_y := roundf(base_r.position.y + slide_y + maxf(1.0, floorf((base_r.size.y - unit_h) * 0.5)))
			var total_dy := tile_dy + hop_dy
			if total_dy > 0.0:
				var limit_y := _page_prev_rect.position.y - 2.0 if _animating_open else base_r.end.y
				var max_tile_dy := maxf(0.0, limit_y + slide_y - (base_unit_y + unit_h))
				total_dy = minf(total_dy, max_tile_dy)
			elif total_dy < 0.0:
				var min_tile_dy := minf(0.0, base_r.position.y + slide_y - 2.0 - base_unit_y)
				total_dy = maxf(total_dy, min_tile_dy)
			var r := Rect2(base_r.position + Vector2(slide_dx, slide_y + total_dy), base_r.size)
			var unit_y := roundf(r.position.y + maxf(1.0, floorf((r.size.y - unit_h) * 0.5)))
			var cr := Rect2(roundf(r.position.x + (r.size.x - card_sz) * 0.5), unit_y, card_sz, card_sz)
			var lbl := String(ad["short"])
			var lw := M.measure_text_px(lbl, 12)
			var lbl_x := roundf(r.position.x + (r.size.x - lw) * 0.5)
			if _inline_labels:
				cr.position.x = roundf(r.get_center().x - (card_sz + M.SP_4 + lw) * 0.5)
				lbl_x = cr.end.x + M.SP_4
			# Keep art within the lower LCD bezel during page flips
			var tile_min_x := minf(cr.position.x - (2.0 if is_act else 0.0), lbl_x)
			var tile_max_x := maxf(cr.end.x + (2.0 if is_act else 0.0), lbl_x + lw)
			if tile_min_x < lcd_inner_l or tile_max_x > lcd_inner_r:
				continue
			var ak := "app_%d" % i
			var is_down := _kstate.is_pressed(ak)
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
				draw_texture(ic, Vector2(floorf(face.position.x + (face.size.x - float(ic_px)) * 0.5), floorf(face.position.y + (face.size.y - float(ic_px)) * 0.5)))
			if not rm and t < 1.0 and tile_u > 0.75 and tile_u < 0.98:
				var glint_u := sin(((tile_u - 0.75) / 0.23) * PI)
				draw_rect(Rect2(face.position + Vector2(1.0, 1.0), face.size - Vector2(2.0, 2.0)), Color(1.0, 0.99, 0.94, 0.42 * glint_u), true)
				draw_rect(Rect2(face.position.x + 2.0, face.position.y + 1.0, maxf(2.0, face.size.x - 4.0), 2.0), Color(1.0, 1.0, 0.97, 0.78 * glint_u), true)
			if aid in ["focus", "nook_miles"] and unlocked and nook_miles != null and nook_miles.focus_active:
				M.draw_led(self, Vector2(cr.end.x - 7.0, cr.position.y - 2.0), true)
			var lbl_band_y := roundf(cr.get_center().y - lbl_h * 0.5) if _inline_labels else cr.end.y + 1.0
			M.draw_text(self, f, Vector2(lbl_x, M.text_baseline_y(lbl_band_y, lbl_h, 12)), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK if unlocked else M.COL_SCREEN_DIM)

		# Tactile Nintendo Page Strip ([◀]  ● ○  [▶]) inside bottom of lower touch LCD
		M.draw_icon_keycap(self, Rect2(_page_prev_rect.position + lcd_off, _page_prev_rect.size), "chevron_left", "", "normal", _kstate.is_pressed("page_prev"), _kstate.is_hovered("page_prev"))
		M.draw_icon_keycap(self, Rect2(_page_next_rect.position + lcd_off, _page_next_rect.size), "chevron_right", "", "normal", _kstate.is_pressed("page_next"), _kstate.is_hovered("page_next"))
		for pi in range(_page_dot_rects.size()):
			var dr := Rect2(_page_dot_rects[pi].position + lcd_off, _page_dot_rects[pi].size)
			var is_cur_p := (pi == _page)
			var dot_key := "page_%d" % pi
			var dw_d := 12.0 if is_cur_p else (10.0 if _kstate.is_hovered(dot_key) else 6.0)
			if _kstate.is_pressed(dot_key):
				dr.position.y += 1.0
			var dh_d := 6.0
			var dot_r := Rect2(roundf(dr.position.x + (dr.size.x - dw_d) * 0.5), roundf(dr.position.y + (dr.size.y - dh_d) * 0.5), dw_d, dh_d)
			M._draw_round_box(self, dot_r, M.COL_HOT if is_cur_p else Color("#C8BEA8"), M.COL_HOT_SIDE if is_cur_p else Color("#ACA28C"), 1, 3)
		if lcd_flash_active:
			var flash_b := pow(1.0 - lcd_wake, 1.35) * 0.86
			draw_rect(Rect2(anim_bot_lcd.position + Vector2(3.0, 3.0), anim_bot_lcd.size - Vector2(6.0, 6.0)), Color(0.93, 0.99, 0.94, flash_b), true)
			var scan_prog_b := IsleMotionScript.ease_out_ui(lcd_wake)
			var scan_yb1 := roundf(anim_bot_lcd.position.y + 4.0 + (anim_bot_lcd.size.y - 12.0) * scan_prog_b)
			var scan_yb2 := maxf(anim_bot_lcd.position.y + 4.0, scan_yb1 - 7.0)
			draw_rect(Rect2(anim_bot_lcd.position.x + 4.0, scan_yb1, anim_bot_lcd.size.x - 8.0, 3.0), Color(0.46, 0.92, 0.62, 0.88 * (1.0 - lcd_wake)), true)
			draw_rect(Rect2(anim_bot_lcd.position.x + 4.0, scan_yb2, anim_bot_lcd.size.x - 8.0, 2.0), Color(0.68, 0.98, 0.78, 0.62 * (1.0 - lcd_wake)), true)

	# === 5. CENTERED BOTTOM COMPANION CHAT HARDWARE BUTTON (Rides smoothly with bot_r from frame 1!) ===
	var pill_off := Vector2(0.0, slide_y)
	var mb_ready := maibot_companion != null and bool(maibot_companion.call("is_ready"))
	var mb_unread := int(maibot_companion.get("unread_count")) if maibot_companion != null else 0
	var f_ch := M.draw_keycap(self, Rect2(_pill_chat_rect.position + pill_off, _pill_chat_rect.size), "mint" if mb_ready else "normal", _kstate.is_pressed("pill_chat"), _kstate.is_hovered("pill_chat"))
	var ch_txt := "聊天"
	var ch_tw := M.measure_text_px(ch_txt, 12)
	var ch_led := mb_ready or mb_unread > 0
	var ch_ic := M.get_duotone_icon("chat", 12, false)
	var ch_ic_span := 16.0 if ch_ic != null else 0.0
	var ch_uw := (10.0 if ch_led else 0.0) + ch_ic_span + ch_tw
	var ch_ux := roundf(f_ch.position.x + maxf(4.0, (f_ch.size.x - ch_uw) * 0.5))
	if ch_led:
		M.draw_colored_led(self, Vector2(ch_ux, roundf(f_ch.position.y + (f_ch.size.y - 6.0) * 0.5)), true, M.COL_HOT if mb_unread > 0 else M.COL_LED, Color("#FFF0D8") if mb_unread > 0 else Color("#C9F7D9"))
		ch_ux += 10.0
	if ch_ic != null:
		draw_texture(ch_ic, Vector2(ch_ux, roundf(f_ch.position.y + (f_ch.size.y - 12.0) * 0.5)))
		ch_ux += ch_ic_span
	M.draw_text(self, f, Vector2(ch_ux, M.text_baseline_y(f_ch.position.y, f_ch.size.y, 12)), ch_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if mb_ready else M.COL_INK_DEEP)


func _get_phone_clock_snapshot() -> Dictionary:
	if kernel_ref != null and kernel_ref.has_method("get_display_clock_snapshot"):
		var k_snap: Dictionary = kernel_ref.call("get_display_clock_snapshot") as Dictionary
		if not k_snap.is_empty():
			return k_snap
	if harbor_excursion != null and bool(harbor_excursion.get("is_active")) and harbor_excursion.has_method("get_display_clock_snapshot"):
		var h_snap: Dictionary = harbor_excursion.call("get_display_clock_snapshot") as Dictionary
		if not h_snap.is_empty():
			return h_snap
	return {}


func _draw_top_screen_content(f: Font) -> void:
	var sb_h := 20.0 if _is_compact else 24.0
	var sbar := Rect2(_top_lcd.position.x + 4.0, _top_lcd.position.y + 4.0, _top_lcd.size.x - 8.0, sb_h)
	M._draw_round_box(self, sbar, M.COL_SCOPE, Color(0, 0, 0, 0), 0, 7)
	var bar_top := roundf(sbar.position.y + (sb_h - 10.0) * 0.5)
	for b in range(3):
		var bh := 4.0 + float(b) * 3.0
		draw_rect(Rect2(sbar.position.x + 7.0 + float(b) * 4.0, bar_top + (10.0 - bh), 2.0, bh), M.COL_ON, true)
	var iname := tile_map.island_name if (tile_map != null and not tile_map.island_name.is_empty()) else (onboarding.island_name if onboarding != null else "MaiValley")
	var disp_snap := _get_phone_clock_snapshot()
	var hm := String(disp_snap.get("hm", clock.get_time_hm_string() if clock != null else "10:00"))
	var dt: Dictionary = disp_snap.get("datetime", clock.get_datetime() if clock != null else {}) as Dictionary
	if bool(disp_snap.get("is_harbor", false)):
		iname = "海港"
	var time_txt := hm
	if (not dt.is_empty()) and not _is_compact:
		time_txt = "%d/%d %s" % [int(dt.get("month", 1)), int(dt.get("day", 1)), hm]
	var name_w := sbar.size.x - 48.0 - M.measure_text_px("  " + time_txt, 12)
	var status_s := "%s  %s" % [M.fit_text_px(iname, name_w, 12), time_txt]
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

	var body_top_gap := 5.0 if _is_compact else 7.0
	var body_bot_pad := 5.0 if _is_compact else 8.0
	var body := Rect2(_top_lcd.position.x + 7.0, sbar.end.y + body_top_gap, _top_lcd.size.x - 14.0, _top_lcd.end.y - sbar.end.y - body_top_gap - body_bot_pad)
	var idx := clampi(_active_idx(), 0, APPS.size() - 1)
	var ad: Dictionary = APPS[idx] as Dictionary
	var aid := String(ad["id"])
	var app_nm := String(ad.get("title", ad["short"]))
	var app_desc := String(ad.get("desc", ""))
	var unlocked := _is_app_unlocked(aid)
	var bells_n := wallet.pocket_bells if wallet != null else 0
	var miles_n := wallet.miles if wallet != null else 0
	var claim_n := nook_miles.count_claimable_total() if nook_miles != null else 0
	var coin_ic := M.get_duotone_icon("coin", 12, false)
	var mile_ic := M.get_duotone_icon("nook_stamp", 12, false)

	# Unified 1:1 Upper Display with full-width bottom wallet strip (zero 7-digit Bell / 6-digit Miles truncation)
	# and integer <=2x (48x48 uipx) emblem inside a sculpted 60x60 hardware medallion bezel!
	var wal_h := 20.0 if body.size.y < 96.0 else 22.0
	var wal_gap := 4.0 if _is_compact else 6.0
	var wal_y := roundf(body.end.y - wal_h)
	var top_pane_h := maxf(48.0, wal_y - wal_gap - body.position.y)
	var show_sz := clampf(floorf(minf(top_pane_h, body.size.x * 0.34)), 52.0, 92.0)
	var preview_box := Rect2(roundf(body.position.x), roundf(body.position.y + (top_pane_h - show_sz) * 0.5), show_sz, show_sz)
	var tx := roundf(preview_box.end.x + (10.0 if _is_compact else 14.0))
	var max_rw := maxf(48.0, body.end.x - tx - 2.0)

	if aid == "map" and _ensure_mini_map_tex() != null:
		M._draw_round_box(self, preview_box, Color("#607E8E"), Color("#686054"), 1, 9)
		var map_pad := 3.0
		var map_h := minf(preview_box.size.y - map_pad * 2.0, (preview_box.size.x - map_pad * 2.0) * 96.0 / 112.0)
		var map_w := roundf(map_h * 112.0 / 96.0)
		draw_texture_rect(_mini_map_tex, Rect2(roundf(preview_box.position.x + (show_sz - map_w) * 0.5), roundf(preview_box.position.y + (show_sz - map_h) * 0.5), map_w, map_h), false)
	elif aid == "passport":
		M.draw_cozy_card(self, preview_box, Color("#FAF6EA"), Color("#CFC4AE"), Color(0, 0, 0, 0), 3.5)
		var face_tex: Texture2D = live_portrait_tex
		if face_tex == null:
			var preset := onboarding.player_preset if onboarding != null else "clover"
			face_tex = ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), preset)
		if face_tex != null:
			var tw_p := float(maxi(1, face_tex.get_width()))
			var th_p := float(maxi(1, face_tex.get_height()))
			var inner_p := show_sz - 10.0
			var sc_p := floorf(minf(inner_p / tw_p, inner_p / th_p))
			if sc_p < 1.0:
				sc_p = minf(inner_p / tw_p, inner_p / th_p)
			var dw_p := roundf(tw_p * sc_p)
			var dh_p := roundf(th_p * sc_p)
			draw_texture_rect(face_tex, Rect2(roundf(preview_box.position.x + (show_sz - dw_p) * 0.5), roundf(preview_box.position.y + (show_sz - dh_p) * 0.5), dw_p, dh_p), false)
	else:
		var card_bg := Color.html(String(ad.get("bg", "#F3EEE1"))) if unlocked else Color("#E8E2D4")
		M.draw_cozy_card(self, preview_box, card_bg, card_bg.darkened(0.24), Color(0, 0, 0, 0), 3.5)
		var lg_p := M.get_lcd_grid_texture()
		if lg_p != null and show_sz >= 56.0:
			draw_texture_rect(lg_p, preview_box.grow(-3.0), true, Color(1.0, 1.0, 1.0, 0.30))
		var med_sz := minf(60.0, maxf(48.0, floorf((show_sz - 6.0) * 0.5) * 2.0))
		var med_r := Rect2((preview_box.get_center() - Vector2.ONE * med_sz * 0.5).round(), Vector2.ONE * med_sz)
		M._draw_round_box(self, med_r, Color("#FCF9F1", 0.90) if unlocked else Color("#EFE9DC"), card_bg.darkened(0.20), 1, 6)
		draw_rect(Rect2(med_r.position.x + 2.0, med_r.position.y + 1.0, med_r.size.x - 4.0, 1.0), Color("#FFFDF8", 0.85), true)
		var ic := M.get_duotone_icon(String(ad["icon"]), 24, not unlocked)
		if ic != null:
			var art_size := 48.0 if med_sz >= 50.0 else 24.0
			var art_pos := (med_r.get_center() - Vector2.ONE * art_size * 0.5).round()
			draw_texture_rect(ic, Rect2(art_pos, Vector2.ONE * art_size), false)

	# Right Column: Title + Status Badge + Hairline + Wrapped Description
	var row_top := body.position.y + 1.0
	var title_h := 16.0 if top_pane_h < 64.0 else 18.0
	_top_companion_cfg_rect = Rect2()
	var badge_s := ""
	var badge_bg := M.STATUS_WARN_BG
	var badge_bd := M.STATUS_WARN_BORDER
	var badge_fg := M.STATUS_WARN_FG
	if not unlocked:
		badge_s = "未解锁"
		badge_bg = Color("#EDE7DA")
		badge_bd = M.COL_RULE
		badge_fg = M.COL_SCREEN_DIM
	elif aid == "desktop_pet":
		var pet_ok := (maibot_companion != null and bool(maibot_companion.call("is_ready")))
		badge_s = "陪伴设置"
		badge_bg = M.STATUS_OK_BG if pet_ok else M.STATUS_WARN_BG
		badge_bd = M.STATUS_OK_BORDER if pet_ok else M.STATUS_WARN_BORDER
		badge_fg = M.STATUS_OK_FG if pet_ok else M.STATUS_WARN_FG
	elif aid == "focus":
		if nook_miles != null and nook_miles.focus_active:
			badge_s = "专注中 %s" % nook_miles.format_focus_mm_ss()
			badge_bg = M.STATUS_OK_BG
			badge_bd = M.STATUS_OK_BORDER
			badge_fg = M.STATUS_OK_FG
		elif nook_miles != null:
			badge_s = "%d 分钟" % nook_miles.preferred_focus_minutes
			badge_bg = M.STATUS_OK_BG
			badge_bd = M.STATUS_OK_BORDER
			badge_fg = M.STATUS_OK_FG
	elif aid == "nook_miles" and claim_n > 0:
		badge_s = "可盖章 ×%d" % claim_n
		badge_bg = M.STATUS_OK_BG
		badge_bd = M.STATUS_OK_BORDER
		badge_fg = M.STATUS_OK_FG
	var badge_w := roundf(M.measure_text_px(badge_s, 12) + 16.0) if not badge_s.is_empty() else 0.0
	var title_avail := max_rw - (badge_w + 6.0 if badge_w > 0.0 else 0.0)
	M.draw_text(self, f, Vector2(tx, M.text_baseline_y(row_top, title_h, 12)), M.fit_text_px(app_nm, title_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if unlocked else M.COL_SCREEN_DIM)
	if badge_w > 0.0:
		var br := Rect2(roundf(body.end.x - badge_w - 2.0), roundf(row_top + 1.0), badge_w, 16.0)
		if aid == "desktop_pet" and unlocked:
			_top_companion_cfg_rect = br.grow_individual(0.0, 2.0, 0.0, 2.0)
			br = M.draw_tinted_keycap(self, _top_companion_cfg_rect, badge_bg, _kstate.is_pressed("top_companion_cfg"), _kstate.is_hovered("top_companion_cfg"))
		else:
			M._draw_round_box(self, br, badge_bg, badge_bd, 1, 4)
		M.draw_text(self, f, Vector2(br.position.x, M.text_baseline_y(br.position.y, br.size.y, 12)), badge_s, HORIZONTAL_ALIGNMENT_CENTER, br.size.x, 12, badge_fg)

	var div_gap := 3.0 if top_pane_h < 64.0 else 5.0
	var div_y := roundf(row_top + title_h + div_gap)
	M.draw_hairline(self, tx, div_y, max_rw)

	var desc_top := div_y + div_gap
	var mid_h := (body.position.y + top_pane_h) - desc_top
	if mid_h >= 14.0 and not app_desc.is_empty():
		var desc_lines := M.wrap_text_px(app_desc, max_rw, 12)
		var dl_sp := 15.0 if mid_h < 32.0 else 16.0
		var max_dl := 2 if mid_h >= 29.0 else 1
		var shown_n := mini(max_dl, desc_lines.size())
		var dl_y0 := roundf(desc_top + maxf(0.0, (mid_h - float(shown_n) * dl_sp) * 0.5))
		for li in range(shown_n):
			var ln := desc_lines[li] if (li < max_dl - 1 or desc_lines.size() <= max_dl) else M.fit_text_px(desc_lines[li] + " " + desc_lines[li + 1], max_rw, 12)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(dl_y0 + float(li) * dl_sp, dl_sp, 12)), ln, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	# Full-Width Bottom Framed Dual Wallet Strip (G + 印记 — fits 9,999,999 G + 999,999 印记 untruncated at all tiers!)
	var wal_r := Rect2(body.position.x, wal_y, body.size.x, wal_h)
	M._draw_round_box(self, wal_r, Color("#F6F1E3"), Color("#DED5BE"), 1, 6)
	var b_s := "%s G" % IsleWalletScript.format_number(bells_n)
	var m_s := "%s 印记" % IsleWalletScript.format_number(miles_n)
	var bx_c := wal_r.position.x + 8.0
	if coin_ic != null:
		draw_texture(coin_ic, Vector2(bx_c, roundf(wal_y + (wal_h - 12.0) * 0.5)))
		bx_c += 15.0
	M.draw_text(self, f, Vector2(bx_c, M.text_baseline_y(wal_y, wal_h, 12)), M.fit_text_px(b_s, maxf(48.0, wal_r.size.x * 0.52 - 22.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
	var m_tot_w := (15.0 if mile_ic != null else 0.0) + M.measure_text_px(m_s, 12)
	var min_mx := bx_c + M.measure_text_px(b_s, 12) + 12.0
	var mx_c := roundf(maxf(min_mx, wal_r.end.x - 8.0 - m_tot_w))
	if mx_c + 24.0 <= wal_r.end.x - 4.0:
		var div_wx := roundf((bx_c + M.measure_text_px(b_s, 12) + mx_c) * 0.5)
		M.draw_hairline(self, div_wx, wal_y + 4.0, wal_h - 8.0, true, Color("#DED5BE"))
		if mile_ic != null:
			draw_texture(mile_ic, Vector2(mx_c, roundf(wal_y + (wal_h - 12.0) * 0.5)))
			mx_c += 15.0
		M.draw_text(self, f, Vector2(mx_c, M.text_baseline_y(wal_y, wal_h, 12)), M.fit_text_px(m_s, wal_r.end.x - mx_c - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
