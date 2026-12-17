extends Control
class_name IslePassportModal
## MaiBot Millennium (千禧) Hardware Resident ID Terminal (岛民护照):
## - Molded beige plastic chassis w/ 4-stripe retro emblem, vents & engraved header
## - Recessed LCD portrait bay (full uncropped avatar face!) + dark oscilloscope island badge
## - Recessed dot-matrix LCD resident data sheet + chunky mechanical prefix/suffix keycaps.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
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

var is_open: bool = false
var _panel_rect: Rect2 = Rect2()
var _is_compact: bool = false
var _close_btn: MBtn
var _pref_btn: MBtn
var _suff_btn: MBtn


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()

	_close_btn = MBtn.new("close", "关闭", "normal", Vector2(32, 30), true, "")
	_close_btn.pressed.connect(func() -> void: close_modal())
	add_child(_close_btn)

	_pref_btn = MBtn.new("sparkle", "切换称号前缀", "normal", Vector2(104, 32), false, "更换前缀")
	_pref_btn.pressed.connect(_cycle_prefix)
	add_child(_pref_btn)

	_suff_btn = MBtn.new("sparkle", "切换称号后缀", "normal", Vector2(104, 32), false, "更换后缀")
	_suff_btn.pressed.connect(_cycle_suffix)
	add_child(_suff_btn)


func setup(p_db: IsleContentDBScript, p_onb: IsleOnboardingScript, p_miles: IsleNookMilesScript, p_wallet: IsleWalletScript) -> void:
	db = p_db
	onboarding = p_onb
	nook_miles = p_miles
	wallet = p_wallet


func open_modal() -> void:
	is_open = true
	visible = true
	_compute_layout()
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func _cycle_prefix() -> void:
	if nook_miles == null or nook_miles.unlocked_prefixes.is_empty():
		return
	var idx := nook_miles.unlocked_prefixes.find(nook_miles.equipped_prefix)
	var nxt := nook_miles.unlocked_prefixes[(idx + 1) % nook_miles.unlocked_prefixes.size()]
	title_changed.emit(nxt, nook_miles.equipped_suffix)
	queue_redraw()


func _cycle_suffix() -> void:
	if nook_miles == null or nook_miles.unlocked_suffixes.is_empty():
		return
	var idx := nook_miles.unlocked_suffixes.find(nook_miles.equipped_suffix)
	var nxt := nook_miles.unlocked_suffixes[(idx + 1) % nook_miles.unlocked_suffixes.size()]
	title_changed.emit(nook_miles.equipped_prefix, nxt)
	queue_redraw()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := 508.0 if _is_compact else 660.0
	var ph := 320.0 if _is_compact else 408.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)
	var pad := 12.0 if _is_compact else 20.0
	if _is_compact:
		_close_btn.icon_only = true
		_close_btn.set_key_size(Vector2(28.0, 26.0))
		_close_btn.position = Vector2(roundf(px + pw - pad - 28.0), roundf(py + 6.0))
		_pref_btn.set_key_size(Vector2(96.0, 28.0))
		_suff_btn.set_key_size(Vector2(96.0, 28.0))
		_pref_btn.position = Vector2(roundf(px + 146.0), roundf(py + ph - pad - 30.0))
		_suff_btn.position = Vector2(roundf(px + 250.0), roundf(py + ph - pad - 30.0))
	else:
		_close_btn.icon_only = true
		_close_btn.set_key_size(Vector2(32.0, 30.0))
		_close_btn.position = Vector2(roundf(px + pw - pad - 32.0), roundf(py + 10.0))
		_pref_btn.set_key_size(Vector2(114.0, 34.0))
		_suff_btn.set_key_size(Vector2(114.0, 34.0))
		_pref_btn.position = Vector2(roundf(px + 208.0), roundf(py + ph - pad - 36.0))
		_suff_btn.position = Vector2(roundf(px + 332.0), roundf(py + ph - pad - 36.0))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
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

	var pad := 12.0 if _is_compact else 20.0
	var body_y: float = M.draw_module_header(self, _panel_rect, "岛民护照", f, _is_compact, _close_btn.position.x, true, true)

	# Left Portrait LCD Bay + Dark Oscilloscope Island Tag
	var port_sz := 118.0 if _is_compact else 168.0
	var pr := Rect2(roundf(_panel_rect.position.x + pad), roundf(body_y + 4.0), port_sz, port_sz)
	M.draw_lcd_screen(self, pr, false, true)
	var preset := onboarding.player_preset if onboarding != null else "clover"
	var face_tex := ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), preset)
	if face_tex != null:
		var ds := 96.0 if _is_compact else 128.0
		draw_texture_rect(face_tex, Rect2(roundf(pr.position.x + (port_sz - ds) * 0.5), roundf(pr.position.y + (port_sz - ds) * 0.5), ds, ds), false)

	var i_name := onboarding.island_name if onboarding != null else "晴风岛"
	var tag_r := Rect2(pr.position.x, pr.end.y + 8.0, port_sz, 26.0 if _is_compact else 30.0)
	M.draw_lcd_screen(self, tag_r, true, false)
	M.draw_led(self, Vector2(tag_r.position.x + 8.0, roundf(tag_r.position.y + (tag_r.size.y - 8.0) * 0.5)), true)
	var max_tag_w := tag_r.size.x - 28.0
	var disp_in := i_name
	if f.get_string_size(disp_in, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > max_tag_w:
		while disp_in.length() > 2 and f.get_string_size(disp_in + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > max_tag_w:
			disp_in = disp_in.substr(0, disp_in.length() - 1)
		disp_in += "…"
	var itw := f.get_string_size(disp_in, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	M.draw_text(self, f, Vector2(roundf(tag_r.position.x + 22.0 + maxf(0.0, (max_tag_w - itw) * 0.5)), roundf(tag_r.position.y + (tag_r.size.y + f.get_ascent(12) - f.get_descent(12)) * 0.5)), disp_in, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON)

	# Right Recessed Dot-Matrix LCD Info Sheet
	var ix := roundf(pr.end.x + (14.0 if _is_compact else 20.0))
	var iy := pr.position.y
	var iw := roundf(_panel_rect.end.x - pad - ix)
	var ih := roundf(_pref_btn.position.y - iy - 12.0)
	M.draw_lcd_screen(self, Rect2(ix, iy, iw, ih), false, true)

	var p_name := onboarding.player_name if onboarding != null else "四叶"
	var title_s := nook_miles.get_full_title() if nook_miles != null else "初来乍到的岛民"
	var fruit_s := db.get_item_name(onboarding.native_fruit) if (db != null and onboarding != null) else "苹果"
	var hemi_s := "南半球" if (onboarding != null and onboarding.hemisphere == "south") else "北半球"
	var arr_s := onboarding.arrival_date if onboarding != null else "2026-12-17"
	var bells_s := IsleWalletScript.format_number(wallet.pocket_bells + wallet.abd_bells) if wallet != null else "0"
	var miles_s := IsleWalletScript.format_number(wallet.miles) if wallet != null else "0"

	var rows := [
		"称号：%s" % title_s,
		"姓名：%s" % p_name,
		"岛屿：%s（%s）" % [i_name, hemi_s],
		"特产：%s · 登岛：%s" % [fruit_s, arr_s],
		"资产：%s 铃钱 · %s 里" % [bells_s, miles_s],
	]
	var rh := 26.0 if _is_compact else 36.0
	for i in range(rows.size()):
		var ty := roundf(iy + 24.0 + float(i) * rh)
		if ty < iy + ih - 4.0:
			M.draw_text(self, f, Vector2(roundf(ix + 14.0), ty), rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK if i <= 1 else M.COL_SCREEN_DIM)
			if i < rows.size() - 1:
				draw_rect(Rect2(ix + 10.0, ty + 8.0, iw - 20.0, 1.0), M.COL_RULE, true)
