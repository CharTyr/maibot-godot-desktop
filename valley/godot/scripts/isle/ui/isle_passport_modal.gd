extends Control
class_name IslePassportModal
## MaiBot Millennium (千禧) Hardware Resident ID Terminal (岛民护照):
## - Molded beige plastic chassis w/ 4-stripe retro emblem, vents & engraved header
## - Recessed LCD portrait bay displaying live clothed player sprite (or preset face fallback)
## - Rounded icon-led cozy resident badges & KPI cards (zero raw colon text dumps, zero raw draw_rect dividers)
## - Chunky mechanical prefix/suffix keycaps with tri-res fit (1320x828 / 800x500 / 540x360).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

signal title_changed(prefix: String, suffix: String)
signal closed()

var db: IsleContentDBScript
var onboarding: IsleOnboardingScript
var nook_miles: IsleNookMilesScript
var wallet: IsleWalletScript
var live_portrait_tex: Texture2D = null

var is_open: bool = false
var _panel_rect: Rect2 = Rect2()
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _close_btn: MBtn
var _pref_btn: MBtn
var _suff_btn: MBtn

var _portrait_rect: Rect2 = Rect2()
var _island_tag_rect: Rect2 = Rect2()
var _arrival_pill_rect: Rect2 = Rect2()
var _hero_card_rect: Rect2 = Rect2()
var _info_card_rects: Array[Rect2] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()

	_close_btn = MBtn.new("close", "关闭", "normal", Vector2(32, 30), true, "")
	_close_btn.pressed.connect(func() -> void: close_modal())
	add_child(_close_btn)

	_pref_btn = MBtn.new("sparkle", "换前缀", "normal", Vector2(104, 32), false, "换前缀")
	_pref_btn.pressed.connect(_cycle_prefix)
	add_child(_pref_btn)

	_suff_btn = MBtn.new("sparkle", "换后缀", "normal", Vector2(104, 32), false, "换后缀")
	_suff_btn.pressed.connect(_cycle_suffix)
	add_child(_suff_btn)
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_onb: IsleOnboardingScript, p_miles: IsleNookMilesScript, p_wallet: IsleWalletScript) -> void:
	db = p_db
	onboarding = p_onb
	nook_miles = p_miles
	wallet = p_wallet


func set_live_portrait_texture(tex: Texture2D) -> void:
	live_portrait_tex = tex
	if is_open:
		queue_redraw()


func open_modal() -> void:
	is_open = true
	visible = true
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var btn_rects: Array[Rect2] = [
		Rect2(_close_btn.position, _close_btn.size),
		Rect2(_pref_btn.position, _pref_btn.size),
		Rect2(_suff_btn.position, _suff_btn.size),
	]
	var all_rects: Array[Rect2] = [_panel_rect, _portrait_rect, _island_tag_rect, _arrival_pill_rect, _hero_card_rect]
	for ic in _info_card_rects:
		all_rects.append(ic)
	for br in btn_rects:
		all_rects.append(br)
	var overflow := 0
	for r in all_rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var internal_overlaps := 0
	var check_cards: Array[Rect2] = [_portrait_rect, _island_tag_rect, _arrival_pill_rect, _hero_card_rect]
	for ic in _info_card_rects:
		check_cards.append(ic)
	for br in btn_rects:
		check_cards.append(br)
	for i in range(check_cards.size()):
		for j in range(i + 1, check_cards.size()):
			if _rects_overlap(check_cards[i], check_cards[j]):
				internal_overlaps += 1
	return {
		"compact": _is_compact,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"panel_rect": _panel_rect,
		"portrait_rect": _portrait_rect,
	}


func _cycle_prefix() -> void:
	if nook_miles == null or nook_miles.unlocked_prefixes.is_empty():
		return
	var idx := nook_miles.unlocked_prefixes.find(nook_miles.equipped_prefix)
	var nxt := nook_miles.unlocked_prefixes[(idx + 1) % nook_miles.unlocked_prefixes.size()]
	ValleyPocketUiTheme.play_sfx("tab", self)
	title_changed.emit(nxt, nook_miles.equipped_suffix)
	queue_redraw()


func _cycle_suffix() -> void:
	if nook_miles == null or nook_miles.unlocked_suffixes.is_empty():
		return
	var idx := nook_miles.unlocked_suffixes.find(nook_miles.equipped_suffix)
	var nxt := nook_miles.unlocked_suffixes[(idx + 1) % nook_miles.unlocked_suffixes.size()]
	ValleyPocketUiTheme.play_sfx("tab", self)
	title_changed.emit(nook_miles.equipped_prefix, nxt)
	queue_redraw()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 760.0 and vs.y >= 460.0)
	var pw: float = minf(vs.x - 16.0, 512.0 if _is_compact else (588.0 if _tier == M.TIER_WIDE_SHORT else (660.0 if is_large else 606.0)))
	var ph: float = minf(vs.y - 16.0, 326.0 if _is_compact else (332.0 if _tier == M.TIER_WIDE_SHORT else (412.0 if is_large else 366.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 12.0 if not is_large else 20.0
	var header_h := 36.0 if not is_large else 50.0
	var body_y := roundf(py + header_h + 10.0)

	var close_w := 28.0 if not is_large else 32.0
	var close_h := 24.0 if not is_large else 30.0
	_close_btn.icon_only = true
	_close_btn.set_key_size(Vector2(close_w, close_h))
	_close_btn.position = Vector2(roundf(px + pw - pad - close_w), roundf(py + (header_h - close_h) * 0.5))

	# Left Portrait Column (aligned cleanly to bottom margin!)
	var port_sz := 124.0 if _is_compact else (132.0 if _tier == M.TIER_WIDE_SHORT else (168.0 if is_large else 148.0))
	var left_gap := 6.0 if not is_large else 8.0
	_portrait_rect = Rect2(roundf(px + pad), body_y, port_sz, port_sz)
	var tag_h := 22.0 if not is_large else 26.0
	_island_tag_rect = Rect2(_portrait_rect.position.x, _portrait_rect.end.y + left_gap, port_sz, tag_h)
	var arr_h := 22.0 if not is_large else 26.0
	_arrival_pill_rect = Rect2(_portrait_rect.position.x, roundf(py + ph - pad - arr_h), port_sz, arr_h)

	# Right Column: Hero Identity Card + 2x2 Rounded Info Cards + Aligned Prefix/Suffix Keycaps
	var ix := roundf(_portrait_rect.end.x + (12.0 if not is_large else 20.0))
	var iw := roundf(px + pw - pad - ix)
	var btn_h := 26.0 if not is_large else 32.0
	var btn_gap := 8.0 if not is_large else 10.0
	var btn_w := floorf((iw - btn_gap) * 0.5)
	_pref_btn.display_label = "换前缀"
	_suff_btn.display_label = "换后缀"
	_pref_btn.set_key_size(Vector2(btn_w, btn_h))
	_suff_btn.set_key_size(Vector2(iw - btn_w - btn_gap, btn_h))
	_pref_btn.position = Vector2(ix, roundf(py + ph - pad - btn_h))
	_suff_btn.position = Vector2(ix + btn_w + btn_gap, roundf(py + ph - pad - btn_h))

	var right_bottom := _pref_btn.position.y - (8.0 if not is_large else 12.0)
	var hero_h := 56.0 if _is_compact else (62.0 if not is_large else 74.0)
	_hero_card_rect = Rect2(ix, body_y, iw, hero_h)

	var grid_y := _hero_card_rect.end.y + (8.0 if not is_large else 10.0)
	var grid_h := maxf(80.0, right_bottom - grid_y)
	var gap := 8.0 if not is_large else 10.0
	var cw := floorf((iw - gap) * 0.5)
	var ch := floorf((grid_h - gap) * 0.5)
	_info_card_rects.clear()
	for i in range(4):
		var col_i := i % 2
		var row_i := i / 2
		_info_card_rects.append(Rect2(roundf(ix + float(col_i) * (cw + gap)), roundf(grid_y + float(row_i) * (ch + gap)), cw, ch))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_modal(); accept_event(); return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or (mb.button_index == MOUSE_BUTTON_LEFT and not _panel_rect.has_point(mb.position)):
			close_modal()
			accept_event()


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 760.0 and size.y >= 460.0)

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	M.draw_module_header(self, _panel_rect, "住民护照", f, not is_large, _close_btn.position.x, true, is_large)

	# 1. Left Portrait LCD Bay (exact integer pixel scale via M.draw_pixel_thumb!)
	M.draw_lcd_screen(self, _portrait_rect, false, true)
	var preset := onboarding.player_preset if onboarding != null else "clover"
	var port_tex: Texture2D = live_portrait_tex
	if port_tex == null:
		port_tex = ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), preset)
	if port_tex != null:
		var pad_p := 6.0 if not is_large else 10.0
		M.draw_pixel_thumb(self, port_tex, _portrait_rect.grow(-pad_p))

	# Dark Oscilloscope Home Badge: optically center [6x6 LED + 6px gap + home_name] as one unit
	var i_name := onboarding.island_name if onboarding != null else "MaiValley"
	M.draw_lcd_screen(self, _island_tag_rect, true, false)
	var led_sz := 6.0
	var led_gap := 6.0
	var tag_side_pad := 8.0
	var max_tag_w := maxf(16.0, _island_tag_rect.size.x - tag_side_pad * 2.0 - led_sz - led_gap)
	var disp_in := M.fit_text_px(i_name, max_tag_w, 12)
	var itw := M.measure_text_px(disp_in, 12)
	var unit_w := led_sz + led_gap + itw
	var unit_x := roundf(_island_tag_rect.position.x + maxf(tag_side_pad, (_island_tag_rect.size.x - unit_w) * 0.5))
	M.draw_led(self, Vector2(unit_x, roundf(_island_tag_rect.position.y + (_island_tag_rect.size.y - led_sz) * 0.5)), true)
	M.draw_text(
		self,
		f,
		Vector2(unit_x + led_sz + led_gap, M.text_baseline_y(_island_tag_rect.position.y, _island_tag_rect.size.y, 12)),
		disp_in,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		M.COL_ON
	)

	# Arrival Date Capsule Pill
	var arr_s := onboarding.arrival_date if onboarding != null else "2026-12-17"
	M.draw_badge_pill(self, _arrival_pill_rect, "ticket", arr_s, Color("#F6F1E4"), Color("#D6CEBA"), M.COL_SCREEN_DIM)

	# 2. Right Hero Identity Card (Name + Golden Title Pill Badge, zero colons!)
	var p_name := onboarding.player_name if onboarding != null else "麦麦"
	var title_s := nook_miles.get_full_title() if nook_miles != null else "初来乍到的住民"
	var fruit_s := db.get_item_name(onboarding.native_fruit) if (db != null and onboarding != null) else "苹果"
	var hemi_s := "南半球" if (onboarding != null and onboarding.hemisphere == "south") else "北半球"
	var b_m := onboarding.birth_month if onboarding != null else 5
	var b_d := onboarding.birth_day if onboarding != null else 1
	var bday_s := "%d月%d日" % [b_m, b_d]
	var bells_s := IsleWalletScript.format_number(wallet.pocket_bells + wallet.abd_bells) if wallet != null else "0"
	var miles_s := IsleWalletScript.format_number(wallet.miles) if wallet != null else "0"

	M.draw_cozy_card(self, _hero_card_rect, Color("#FAF6EA"), Color("#D2C7B0"), Color("#DBD2BE"), 4.0)
	var h_pad := 10.0 if not is_large else 14.0
	var pill_h := 22.0 if not is_large else 26.0
	var pill_bot := 7.0 if not is_large else 10.0
	var pill_r := Rect2(
		_hero_card_rect.position.x + h_pad,
		_hero_card_rect.end.y - pill_h - pill_bot,
		_hero_card_rect.size.x - h_pad * 2.0,
		pill_h
	)
	var upper_y := _hero_card_rect.position.y + (5.0 if not is_large else 7.0)
	var upper_h := maxf(16.0, pill_r.position.y - upper_y - (4.0 if not is_large else 6.0))
	var p_ic := M.get_duotone_icon("passport", 12, false)
	if p_ic != null:
		draw_texture(p_ic, Vector2(_hero_card_rect.position.x + h_pad, roundf(upper_y + (upper_h - 12.0) * 0.5)))
	M.draw_text(
		self,
		f,
		Vector2(_hero_card_rect.position.x + h_pad + 18.0, M.text_baseline_y(upper_y, upper_h, 12)),
		M.fit_text_px(p_name, _hero_card_rect.size.x - h_pad * 2.0 - 18.0, 12),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		M.COL_INK_DEEP,
		true
	)
	M.draw_badge_pill(self, pill_r, "sparkle", title_s, Color("#FBF1CF"), Color("#D6B668"), M.COL_INK_DEEP, false)

	# 3. 2x2 Rounded Icon-Led Info Cards with shared horizontal typographic grid
	var cards_data: Array[Dictionary] = [
		{"icon": "map", "label": "半球", "val": hemi_s, "sub": "", "col": M.COL_ACCENT_TEXT},
		{"icon": "apple", "label": "特产", "val": fruit_s, "sub": "", "col": M.COL_INK_DEEP},
		{"icon": "gift", "label": "生日", "val": bday_s, "sub": "", "col": Color("#B85842")},
		{"icon": "bell_bag", "label": "资产", "val": "%s G" % bells_s, "sub": "%s 里" % miles_s, "col": M.COL_INK_DEEP},
	]
	for i in range(mini(_info_card_rects.size(), cards_data.size())):
		var cr := _info_card_rects[i]
		var cd := cards_data[i]
		M.draw_cozy_card(self, cr, Color("#F7F2E4"), Color("#D8CEB8"), Color("#E2D9C6"), 3.0)
		var cp := 9.0 if _is_compact else 14.0
		var hdr_y := cr.position.y + (6.0 if _is_compact else 8.0)
		var hdr_h := 18.0 if _is_compact else 22.0
		var ic_t := M.get_duotone_icon(String(cd["icon"]), 12, false)
		var lx := cr.position.x + cp
		if ic_t != null:
			draw_texture(ic_t, Vector2(lx, roundf(hdr_y + (hdr_h - 12.0) * 0.5)))
			lx += 18.0
		M.draw_text(
			self,
			f,
			Vector2(lx, M.text_baseline_y(hdr_y, hdr_h, 12)),
			M.fit_text_px(String(cd["label"]), cr.end.x - lx - cp, 12),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			12,
			M.COL_SCREEN_DIM
		)
		var val_s := String(cd["val"])
		var sub_s := String(cd["sub"])
		var val_col := cd["col"] as Color
		var vsz := 12 if _is_compact else 15
		var body_top := hdr_y + hdr_h
		var bot_pad := 8.0 if _is_compact else 12.0
		var avail_h := maxf(24.0, cr.end.y - bot_pad - body_top)
		if sub_s.is_empty():
			M.draw_text(
				self,
				f,
				Vector2(cr.position.x + cp, M.text_baseline_y(body_top, avail_h, vsz)),
				M.fit_text_px(val_s, cr.size.x - cp * 2.0, vsz),
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				vsz,
				val_col
			)
		else:
			var r1_h := minf(20.0 if _is_compact else 24.0, avail_h * 0.50)
			var r2_h := minf(18.0 if _is_compact else 20.0, avail_h * 0.44)
			var r1_y := body_top + (2.0 if _is_compact else 4.0)
			var r2_y := minf(cr.end.y - bot_pad - r2_h, r1_y + r1_h + (2.0 if _is_compact else 4.0))
			M.draw_text(
				self,
				f,
				Vector2(cr.position.x + cp, M.text_baseline_y(r1_y, r1_h, vsz)),
				M.fit_text_px(val_s, cr.size.x - cp * 2.0, vsz),
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				vsz,
				val_col
			)
			M.draw_text(
				self,
				f,
				Vector2(cr.position.x + cp, M.text_baseline_y(r2_y, r2_h, 12)),
				M.fit_text_px(sub_s, cr.size.x - cp * 2.0, 12),
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				12,
				M.COL_SCREEN_DIM
			)
