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
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

signal phone_pressed()
signal book_pressed()
signal focus_pressed()
signal pockets_pressed()
signal tools_pressed()
signal map_pressed()
signal context_action_pressed()
signal nearby_entry_pressed(index: int, anchor_ui_pos: Vector2)
signal decor_mode_pressed()
signal home_storage_pressed()
signal room_light_toggle_pressed()
signal exit_interior_pressed()
signal recenter_camera_pressed()
signal settings_pressed()
signal saves_pressed()
signal wake_requested()
signal cancel_building_place_requested()

var db: IsleContentDBScript
var tile_map: IsleTileMapScript
var clock: IsleClockScript
var stamina: IsleStaminaScript
var nook_miles: IsleNookMilesScript
var onboarding: IsleOnboardingScript
var pockets: IslePocketsScript
var villagers: Variant = null
var seasonal_events: Variant = null
var _derby_pill_rect: Rect2 = Rect2()
var _sleep_pill_rect: Rect2 = Rect2()
var _place_banner: Dictionary = {}
var _place_banner_tokens: Array = []
var _place_banner_rect: Rect2 = Rect2()
var _fish_charge_state: Dictionary = {} # {active, ratio, valid, dist_m}
var _last_catch_card_rect: Rect2 = Rect2()
var _last_toast_rect: Rect2 = Rect2()
var _last_whisper_rect: Rect2 = Rect2()
var _last_fish_charge_rect: Rect2 = Rect2()

var minimap_mode: int = 0 # 0=always, 1=while_moving, 2=hidden
var is_raining: bool = false
var player_cell: Vector2i = Vector2i(56, 60)
var player_moving: bool = false
var context_prompt_label: String = ""
var modal_blocking: bool = false
var dialogue_open: bool = false
var in_interior: bool = false
var interior_editable: bool = false
var room_light_on: bool = true
var home_stage: int = 0

var _phone_btn: MBtn
var _pockets_btn: MBtn
var _tools_btn: MBtn
var _ctx_btn: MBtn
var _nearby_btns: Array[MBtn] = []
var _nearby_entries: Array[Dictionary] = []
var _nearby_sig: String = ""
var _last_minimap_drawn: bool = false
const MAX_NEARBY_BTNS: int = 6
var _decor_btn: MBtn
var _storage_btn: MBtn
var _room_light_btn: MBtn
var _exit_in_btn: MBtn
var _recenter_btn: MBtn
var _settings_btn: MBtn
var _saves_btn: MBtn
var book_enabled := false
var book_btn: MBtn
var _focus_btn: MBtn
var _cached_focus_active: bool = false
var _cached_focus_rem_sec: int = 0
var _wake_btn: MBtn
var _place_cancel_btn: MBtn

var _minimap_tex: ImageTexture = null
var _minimap_img: Image = null
var _minimap_bytes: PackedByteArray = PackedByteArray()
var _minimap_ver_sig: String = ""
var _minimap_rect: Rect2 = Rect2()
var _toast_text: String = ""
var _toast_tokens: Array = []
var _toast_ttl: float = 0.0
var _toast_vis_t: float = 0.0
var _autosave_label: String = "已自动保存"
var _autosave_ttl: float = 0.0
var _autosave_vis_t: float = 0.0
var _last_autosave_rect: Rect2 = Rect2()
var _catch_card: Dictionary = {}
var _catch_card_ttl: float = 0.0
var _catch_vis_t: float = 0.0
var _thumb_baker_ref: Variant = null
var _idle_sec: float = 0.0
var _mouse_outside_window: bool = false
var _chrome_alpha: float = 1.0
var _last_mouse_pos: Vector2 = Vector2.ZERO
var _is_compact: bool = false
var _is_tiny_window: bool = false
var _host_window_size: Vector2 = Vector2(1320.0, 828.0)
var _ui_pixel_scale: int = 1
var _last_layout_size: Vector2 = Vector2.ZERO
var _last_draw_sig: int = -1
var _last_applied_chrome_alpha: float = -1.0
var _last_room_light_on: bool = true
var _miles_led_check_acc: float = 1.0
var _cached_miles_led: bool = false
var _top_left_next_x: float = 16.0
var _banners_dirty: bool = true


func set_host_window_size(win_sz: Vector2, px_scale: int) -> void:
	_host_window_size = win_sz
	_ui_pixel_scale = maxi(1, px_scale)
	_is_tiny_window = (win_sz.x <= 760.0 or win_sz.y <= 480.0)


func set_mouse_outside_window(outside: bool) -> void:
	_mouse_outside_window = outside
	if outside:
		_idle_sec = maxf(_idle_sec, 0.0)
	else:
		_idle_sec = 0.0


func _is_pixel_desktop() -> bool:
	return _ui_pixel_scale >= 2 and size.x >= 580.0 and not _is_tiny_window


func _compute_stamina_rect() -> Rect2:
	var px_desk := _is_pixel_desktop()
	var m := M.SP_8 if _is_compact else M.SP_16
	var sx := maxf(m, _top_left_next_x)
	var sw := 120.0 if px_desk else (96.0 if _is_compact else 156.0)
	var sh := 24.0 if px_desk else (28.0 if _is_compact else 36.0)
	return Rect2(roundf(sx), roundf(m), sw, sh)


func get_derby_pill_rect() -> Rect2:
	return _derby_pill_rect


func get_catch_card_rect() -> Rect2:
	return _last_catch_card_rect


func _get_top_left_buttons() -> Array[MBtn]:
	return [_phone_btn, book_btn, _focus_btn, _recenter_btn, _decor_btn, _storage_btn, _room_light_btn, _exit_in_btn, _settings_btn, _saves_btn]


func _compute_clock_rect() -> Rect2:
	if clock == null:
		return Rect2()
	var m := M.SP_8 if _is_compact else M.SP_16
	if _is_pixel_desktop():
		return Rect2(m, roundf(size.y - m - 40.0), 128.0, 40.0)
	if _is_compact:
		var dt := clock.get_datetime()
		var hm := clock.get_time_hm_string()
		var mon := int(dt.get("month", 6))
		var day_n := int(dt.get("day", 1))
		var wd := db.get_weekday_zh(int(dt.get("weekday", 0))) if db != null else ""
		var label := "%s · %d/%d %s" % [hm, mon, day_n, wd.substr(1) if wd.length() > 1 else wd]
		var cw := roundf(maxf(140.0, M.measure_text_px(label, 12) + 38.0))
		return Rect2(m, roundf(size.y - m - 30.0), cw, 30.0)
	return Rect2(m, roundf(size.y - m - 66.0), 214.0, 66.0)


func get_obstacle_rects() -> Array[Rect2]:
	## Returns currently visible HUD button/module rectangles so IsleWorldBubbleOverlay avoids overlapping UI chrome.
	var out: Array[Rect2] = []
	if modal_blocking:
		return out
	if _chrome_alpha > 0.15:
		for b in _get_top_left_buttons():
			if b != null and b.visible and b.size.x > 1.0 and b.size.y > 1.0:
				out.append(Rect2(b.position, b.size))
		for b2 in [_pockets_btn, _tools_btn, _wake_btn, _place_cancel_btn]:
			if b2 != null and b2.visible and b2.size.x > 1.0 and b2.size.y > 1.0:
				out.append(Rect2(b2.position, b2.size))
		for nb in _nearby_btns:
			if nb != null and nb.visible and nb.size.x > 1.0 and nb.size.y > 1.0:
				out.append(Rect2(nb.position, nb.size))
		if stamina != null and stamina.current > 0 and not dialogue_open:
			out.append(_compute_stamina_rect())
		if _should_draw_minimap() and _minimap_rect.has_area():
			out.append(_minimap_rect)
	if not dialogue_open and clock != null:
		var clk_r := _compute_clock_rect()
		if clk_r.has_area():
			out.append(clk_r)
	if _derby_pill_rect.has_area():
		out.append(_derby_pill_rect)
	if _sleep_pill_rect.has_area():
		out.append(_sleep_pill_rect)
	if _place_banner_rect.has_area():
		out.append(_place_banner_rect)
	if _last_catch_card_rect.has_area():
		out.append(_last_catch_card_rect)
	if _last_toast_rect.has_area():
		out.append(_last_toast_rect)
	if _last_whisper_rect.has_area():
		out.append(_last_whisper_rect)
	if _last_fish_charge_rect.has_area():
		out.append(_last_fish_charge_rect)
	if _last_autosave_rect.has_area():
		out.append(_last_autosave_rect)
	return out


func compute_derby_pill_rect_for_size(vp_sz: Vector2) -> Rect2:
	var compact := (vp_sz.x <= 760.0 or vp_sz.y <= 480.0)
	var m := M.SP_8 if compact else M.SP_16
	var dp_w := 148.0 if compact else 196.0
	var dp_h := 28.0 if compact else 32.0
	return Rect2(roundf((vp_sz.x - dp_w) * 0.5), m, dp_w, dp_h)


func get_top_left_layout_audit() -> Dictionary:
	_layout_controls()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = []
	for b in _get_top_left_buttons():
		if b != null and b.visible:
			rects.append(Rect2(b.position, b.size))
	if not dialogue_open and stamina != null and stamina.current > 0:
		rects.append(_compute_stamina_rect())
	var overlaps := 0
	var overflows := 0
	for i in range(rects.size()):
		var r := rects[i]
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflows += 1
		for j in range(i + 1, rects.size()):
			if r.intersects(rects[j]):
				overlaps += 1
	return {"compact": _is_compact, "count": rects.size(), "overlaps": overlaps, "overflows": overflows, "stamina_rect": _compute_stamina_rect()}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()

	_phone_btn = MBtn.new("phone", "掌机", "normal", Vector2(40, 40), true, "")
	_phone_btn.show_led = false
	_phone_btn.led_active = false
	_phone_btn.pressed.connect(func() -> void: phone_pressed.emit())
	add_child(_phone_btn)

	_pockets_btn = MBtn.new("bag", "随身口袋", "normal", Vector2(76, 36), false, "口袋")
	_pockets_btn.show_led = true
	_pockets_btn.pressed.connect(func() -> void: pockets_pressed.emit())
	add_child(_pockets_btn)

	_tools_btn = MBtn.new("tool_ring", "工具轮盘", "normal", Vector2(76, 36), false, "工具")
	_tools_btn.pressed.connect(func() -> void: tools_pressed.emit())
	add_child(_tools_btn)

	_nearby_btns.clear()
	for ni in range(MAX_NEARBY_BTNS):
		var nb := MBtn.new("sparkle", "", "mint", Vector2(94, 34), false, "")
		nb.visible = false
		var idx_cap := ni
		nb.pressed.connect(func() -> void:
			if idx_cap < _nearby_entries.size():
				var btn_ref := _nearby_btns[idx_cap]
				nearby_entry_pressed.emit(idx_cap, Vector2(btn_ref.position.x, btn_ref.position.y + 4.0))
			else:
				context_action_pressed.emit()
		)
		add_child(nb)
		_nearby_btns.append(nb)
	_ctx_btn = _nearby_btns[0]

	_decor_btn = MBtn.new("house_edit", "布置房间", "mint", Vector2(66, 34), false, "布置")
	_decor_btn.visible = false
	_decor_btn.pressed.connect(func() -> void: decor_mode_pressed.emit())
	add_child(_decor_btn)

	_storage_btn = MBtn.new("package", "居家仓库", "normal", Vector2(66, 34), false, "仓库")
	_storage_btn.visible = false
	_storage_btn.pressed.connect(func() -> void: home_storage_pressed.emit())
	add_child(_storage_btn)

	_room_light_btn = MBtn.new("lamp", "总灯开关", "mint", Vector2(66, 34), false, "关灯")
	_room_light_btn.visible = false
	_room_light_btn.pressed.connect(func() -> void: room_light_toggle_pressed.emit())
	add_child(_room_light_btn)

	_exit_in_btn = MBtn.new("logout", "走出家门", "normal", Vector2(36, 34), true, "")
	_exit_in_btn.visible = false
	_exit_in_btn.pressed.connect(func() -> void: exit_interior_pressed.emit())
	add_child(_exit_in_btn)

	_recenter_btn = MBtn.new("pin", "镜头居中角色", "normal", Vector2(36, 34), true, "")
	_recenter_btn.visible = false
	_recenter_btn.pressed.connect(func() -> void: recenter_camera_pressed.emit())
	add_child(_recenter_btn)

	_settings_btn = MBtn.new("gear", "系统设置", "normal", Vector2(36, 34), true, "")
	_settings_btn.visible = false
	_settings_btn.pressed.connect(func() -> void: settings_pressed.emit())
	add_child(_settings_btn)

	_saves_btn = MBtn.new("save_card", "家园存档", "normal", Vector2(36, 34), true, "")
	_saves_btn.visible = false
	_saves_btn.pressed.connect(func() -> void: saves_pressed.emit())
	add_child(_saves_btn)

	book_btn = MBtn.new("status_heart", "角色状态", "normal", Vector2(36, 34), false, "状态")
	book_btn.hide()
	book_btn.pressed.connect(func() -> void: book_pressed.emit())
	add_child(book_btn)

	_focus_btn = MBtn.new("clock", "番茄专注", "normal", Vector2(56, 34), false, "专注")
	_focus_btn.hide()
	_focus_btn.pressed.connect(func() -> void: focus_pressed.emit())
	add_child(_focus_btn)

	_wake_btn = MBtn.new("sun", "唤醒角色", "mint", Vector2(58, 24), false, "唤醒")
	_wake_btn.hide()
	_wake_btn.pressed.connect(func() -> void: wake_requested.emit())
	add_child(_wake_btn)

	_place_cancel_btn = MBtn.new("close", "取消选址", "normal", Vector2(58, 24), false, "取消")
	_place_cancel_btn.hide()
	_place_cancel_btn.pressed.connect(func() -> void: cancel_building_place_requested.emit())
	add_child(_place_cancel_btn)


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


func rebuild_minimap_texture(force: bool = false) -> void:
	if tile_map == null:
		return
	var is_lk := tile_map.is_lake()
	var season_id := clock.get_season_id() if clock != null else "summer"
	var ver_sig := "%d|%d|%d|%d|%d|%d|%s" % [
		tile_map.get_instance_id(),
		tile_map.terrain_revision,
		tile_map.nav_revision,
		tile_map.semantic_revision,
		tile_map.placements.size(),
		1 if is_lk else 0,
		season_id,
	]
	if not force and _minimap_tex != null and ver_sig == _minimap_ver_sig:
		return
	_minimap_ver_sig = ver_sig

	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var byte_len := w * h * 4
	if _minimap_bytes.size() != byte_len:
		_minimap_bytes.resize(byte_len)
	var col_sea := Color("#54968E") if is_lk else Color("#73B4C2")
	var col_river := Color("#6CB4A8") if is_lk else Color("#69ABC2")
	var col_beach := Color("#B8B8A4") if is_lk else Color("#EAD8A8")
	var col_rock := Color("#7E8E86") if is_lk else Color("#8B8A8E")
	var col_l1 := Color("#76AA74") if is_lk else Color("#B8D29B")
	var col_l2 := Color("#609364") if is_lk else Color("#9FC07F")
	var col_l3 := Color("#4B7B57") if is_lk else Color("#87AB6B")
	var col_plaza := Color("#C9A688") if is_lk else Color("#D8A886")
	var col_dock := Color("#9E7B56") if is_lk else Color("#B89268")
	var col_path := Color("#D6C6A4") if is_lk else Color("#D9C59A")
	var col_tent := Color("#F08A5D")
	var col_shop := Color("#5F8EA8")
	var col_vil := Color("#E4A876")
	var col_tree := Color("#548865")
	var col_ridge_hi := Color("#567465")
	var col_ridge_lo := Color("#6B8976")
	if season_id == "winter":
		col_sea = Color("#588A9E") if is_lk else Color("#6B9BB2")
		col_river = Color("#669EB0") if is_lk else Color("#6FA4BA")
		col_beach = Color("#CFCBC0") if is_lk else Color("#DFD8C6")
		col_l1 = Color("#D6E0EC") if is_lk else Color("#E2E9F2")
		col_l2 = Color("#C2D0E0") if is_lk else Color("#CEDAE8")
		col_l3 = Color("#ABBCCF") if is_lk else Color("#B8C8DC")
		col_path = Color("#CDBFA4")
	elif season_id == "autumn":
		col_l1 = Color("#C5A46A") if is_lk else Color("#D8B87A")
		col_l2 = Color("#B08C52") if is_lk else Color("#C49D5E")
		col_l3 = Color("#987440") if is_lk else Color("#AD8246")
	elif season_id == "spring":
		col_l1 = Color("#86BC7C") if is_lk else Color("#C4DE9F")
		col_l2 = Color("#6FA36B") if is_lk else Color("#AACA84")
		col_l3 = Color("#598A5B") if is_lk else Color("#8FB46A")

	var buf := _minimap_bytes
	for z in range(h):
		var row_off := z * w * 4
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
			if tile_map.is_boundary_ridge(x, z):
				c = col_ridge_hi if lv >= 3 else col_ridge_lo
			var o := row_off + x * 4
			buf[o] = c.r8
			buf[o + 1] = c.g8
			buf[o + 2] = c.b8
			buf[o + 3] = 255

	for p_v in tile_map.placements.values():
		var p := p_v as Dictionary
		var k := String(p.get("kind", ""))
		if is_lk and k.ends_with("_tree"):
			var tx_i := int(p.get("cx", 0))
			var tz_i := int(p.get("cz", 0))
			if tile_map.in_bounds(tx_i, tz_i):
				var ot := (tz_i * w + tx_i) * 4
				buf[ot] = col_tree.r8
				buf[ot + 1] = col_tree.g8
				buf[ot + 2] = col_tree.b8
				buf[ot + 3] = 255
		if k in ["player_tent", "player_house", "villager_tent", "villager_house", "shop_t1", "cabin"]:
			var px := int(p.get("cx", 0))
			var pz := int(p.get("cz", 0))
			var sz_i := 4 if k in ["player_house", "shop_t1", "cabin"] else 3
			var mc := col_tent if (k == "player_tent" or k == "player_house") else (col_shop if (k == "shop_t1" or k == "cabin") else col_vil)
			var mr := mc.r8
			var mg := mc.g8
			var mb := mc.b8
			for dz in range(sz_i):
				for dx in range(sz_i):
					var bx := px + dx
					var bz := pz + dz
					if tile_map.in_bounds(bx, bz):
						var ob := (bz * w + bx) * 4
						buf[ob] = mr
						buf[ob + 1] = mg
						buf[ob + 2] = mb
						buf[ob + 3] = 255

	_minimap_bytes = buf
	if _minimap_img == null:
		_minimap_img = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, _minimap_bytes)
	else:
		_minimap_img.set_data(w, h, false, Image.FORMAT_RGBA8, _minimap_bytes)
	if _minimap_tex == null:
		_minimap_tex = ImageTexture.create_from_image(_minimap_img)
	else:
		_minimap_tex.update(_minimap_img)
	queue_redraw()


func pulse_autosave(label: String = "已自动保存", duration: float = 1.35) -> void:
	_autosave_label = label if not label.is_empty() else "已自动保存"
	_autosave_ttl = maxf(_autosave_ttl, duration)
	if DisplayServer.get_name() == "headless":
		_autosave_vis_t = 1.0
	queue_redraw()


func is_autosave_visible() -> bool:
	return _autosave_ttl > 0.0 or _autosave_vis_t > 0.02


func show_toast(msg: String, duration: float = 2.6) -> void:
	if _toast_text != msg:
		_toast_text = msg
		_toast_tokens = M.tokenize_rich_text(msg) if not msg.is_empty() else []
	_toast_ttl = duration
	_banners_dirty = true
	queue_redraw()


func clear_toast() -> void:
	_toast_text = ""
	_toast_tokens.clear()
	_toast_ttl = 0.0
	_last_toast_rect = Rect2()
	_catch_card.clear()
	_catch_card_ttl = 0.0
	_last_catch_card_rect = Rect2()
	_banners_dirty = true
	queue_redraw()


func show_catch_card(item_id: String, disp_name: String, cm_val: float, quip: String, is_new: bool, streak: int, thumb_baker: Variant = null, full_pocket: bool = false, variant_badge: String = "", variant: String = "") -> void:
	_thumb_baker_ref = thumb_baker
	_catch_card = {
		"item_id": item_id,
		"name": disp_name,
		"cm": cm_val,
		"quip": quip,
		"is_new": is_new,
		"streak": streak,
		"full_pocket": full_pocket,
		"variant_badge": variant_badge,
		"variant": variant,
	}
	_catch_card_ttl = 4.0
	_toast_text = ""
	_toast_tokens.clear()
	_toast_ttl = 0.0
	_last_toast_rect = Rect2()
	_banners_dirty = true
	queue_redraw()


func set_context_prompt(label: String) -> void:
	var eff := "" if (in_interior and label == "走出家门") else label
	if eff.is_empty():
		set_nearby_entries([])
	else:
		set_nearby_entries([{"key": "legacy:%s" % eff, "label": eff, "icon": "sparkle", "multi": false, "disabled": false, "legacy": true}])


func set_nearby_entries(entries: Array[Dictionary]) -> void:
	var filtered: Array[Dictionary] = []
	for ev in entries:
		var lbl := String(ev.get("label", "")).strip_edges()
		if lbl.is_empty():
			continue
		if in_interior and lbl == "走出家门":
			continue
		filtered.append(ev)
		if filtered.size() >= MAX_NEARBY_BTNS:
			break
	var sig_parts: PackedStringArray = PackedStringArray()
	for fv in filtered:
		sig_parts.append("%s|%s|%s|%d|%d" % [
			String(fv.get("key", "")),
			String(fv.get("label", "")),
			String(fv.get("icon", "")),
			1 if bool(fv.get("multi", false)) else 0,
			1 if bool(fv.get("disabled", false)) else 0,
		])
	var next_sig := ";".join(sig_parts)
	var next_primary := String(filtered[0].get("label", "")) if not filtered.is_empty() else ""
	if next_sig == _nearby_sig and context_prompt_label == next_primary:
		return
	_nearby_sig = next_sig
	_nearby_entries = filtered
	context_prompt_label = next_primary
	_last_applied_chrome_alpha = -1.0
	_layout_controls()


func _layout_controls() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_last_layout_size = vs
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var px_desk := _is_pixel_desktop()
	var m := M.SP_8 if _is_compact else M.SP_16

	var phone_unlocked := onboarding == null or onboarding.phone_unlocked
	_phone_btn.visible = phone_unlocked and not modal_blocking and not dialogue_open
	var in_h := M.H_KEY_SM if px_desk else (M.H_KEY_MD if _is_compact else M.H_KEY_LG)
	var sq_w := in_h
	var pill_w := 56.0 if px_desk else (sq_w if _is_compact else 68.0)
	var in_y := roundf(m)
	var gap_intra := M.SP_4 if (px_desk or _is_compact) else M.SP_8
	var gap_group := M.SP_12 if (px_desk or _is_compact) else M.SP_16

	# Group 1 (System & Meta Anchor): [掌机] + [设置] + [状态] stay fixed indoors & outdoors (Nintendo muscle-memory rule!)
	var in_x := roundf(m)
	var has_sys_group := false
	_phone_btn.set_key_size(Vector2(sq_w, in_h))
	_phone_btn.position = Vector2(in_x, in_y)
	if _phone_btn.visible:
		in_x = _phone_btn.position.x + _phone_btn.size.x + gap_intra
		has_sys_group = true
	_settings_btn.visible = phone_unlocked and not modal_blocking and not dialogue_open
	if _settings_btn.visible:
		_settings_btn.icon_only = true
		_settings_btn.display_label = ""
		_settings_btn.set_key_size(Vector2(sq_w, in_h))
		_settings_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _settings_btn.position.x + _settings_btn.size.x + gap_intra
		has_sys_group = true
	_saves_btn.visible = false
	book_btn.visible = book_enabled and _settings_btn.visible
	if book_btn.visible:
		book_btn.icon_only = _is_compact and not px_desk
		book_btn.set_key_size(Vector2(56.0 if px_desk else (sq_w if _is_compact else 72.0), in_h))
		book_btn.position = Vector2(roundf(in_x), in_y)
		in_x = book_btn.position.x + book_btn.size.x + gap_intra
		has_sys_group = true
	if _focus_btn != null:
		var show_foc := phone_unlocked and (onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN) and not modal_blocking and not dialogue_open
		_focus_btn.visible = show_foc
		if show_foc:
			var f_act := (nook_miles != null and nook_miles.focus_active)
			_focus_btn.tone = "mint" if f_act else "normal"
			if f_act:
				_focus_btn.icon_only = false
				_focus_btn.display_label = nook_miles.format_focus_mm_ss()
				var fw_act := 66.0 if (px_desk or _is_compact) else 84.0
				_focus_btn.set_key_size(Vector2(fw_act, in_h))
			else:
				var foc_icon_only := _is_compact and not px_desk
				_focus_btn.icon_only = foc_icon_only
				_focus_btn.display_label = "" if foc_icon_only else "专注"
				var fw_idle := 56.0 if px_desk else (sq_w if _is_compact else 72.0)
				_focus_btn.set_key_size(Vector2(fw_idle, in_h))
			_focus_btn.position = Vector2(roundf(in_x), in_y)
			in_x = _focus_btn.position.x + _focus_btn.size.x + gap_intra
			has_sys_group = true
	if has_sys_group:
		in_x = in_x - gap_intra + gap_group

	# Group 2 (Spatial / Room Context): Outdoor [镜头居中] OR Indoor [布置 + 仓库 + 关灯] + 12/16px quarantine + [走出家门]
	var show_in := in_interior and not modal_blocking and not dialogue_open
	var has_spatial_group := false
	_recenter_btn.visible = (not in_interior) and (onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN) and not modal_blocking and not dialogue_open
	if _recenter_btn.visible:
		_recenter_btn.icon_only = true
		_recenter_btn.set_key_size(Vector2(sq_w, in_h))
		_recenter_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _recenter_btn.position.x + _recenter_btn.size.x + gap_intra
		has_spatial_group = true
	var has_room_edit := false
	_decor_btn.visible = show_in and interior_editable
	if _decor_btn.visible:
		_decor_btn.icon_only = _is_compact and not px_desk
		_decor_btn.display_label = "" if (_is_compact and not px_desk) else "布置"
		_decor_btn.set_key_size(Vector2(pill_w, in_h))
		_decor_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _decor_btn.position.x + _decor_btn.size.x + gap_intra
		has_room_edit = true
		has_spatial_group = true
	_storage_btn.visible = show_in and interior_editable and home_stage >= 1
	if _storage_btn.visible:
		_storage_btn.icon_only = _is_compact and not px_desk
		_storage_btn.display_label = "" if (_is_compact and not px_desk) else "仓库"
		_storage_btn.set_key_size(Vector2(pill_w, in_h))
		_storage_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _storage_btn.position.x + _storage_btn.size.x + gap_intra
		has_room_edit = true
		has_spatial_group = true
	_room_light_btn.visible = show_in and interior_editable
	if _room_light_btn.visible:
		_room_light_btn.icon_only = _is_compact and not px_desk
		_room_light_btn.display_label = "" if (_is_compact and not px_desk) else ("关灯" if room_light_on else "开灯")
		_room_light_btn.tone = "mint" if room_light_on else "normal"
		_room_light_btn.set_key_size(Vector2(pill_w, in_h))
		_room_light_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _room_light_btn.position.x + _room_light_btn.size.x + gap_intra
		has_room_edit = true
		has_spatial_group = true
	_exit_in_btn.visible = show_in
	if _exit_in_btn.visible:
		if has_room_edit:
			in_x = in_x - gap_intra + gap_group
		_exit_in_btn.icon_only = true
		_exit_in_btn.display_label = ""
		_exit_in_btn.set_key_size(Vector2(sq_w, in_h))
		_exit_in_btn.position = Vector2(roundf(in_x), in_y)
		in_x = _exit_in_btn.position.x + _exit_in_btn.size.x + gap_intra
		has_spatial_group = true
	if has_spatial_group:
		in_x = in_x - gap_intra + gap_group
	# Group 3 (Read-only Fruit Stamina Meter): strictly separated by gap_group from interactive buttons
	_top_left_next_x = roundf(in_x)

	# Bottom-Right Column: Unified right & left alignment rail across [口袋 + 工具] pair & Minimap bezel!
	var hide_bottom := modal_blocking or dialogue_open
	_pockets_btn.visible = not hide_bottom
	_tools_btn.visible = not hide_bottom
	if px_desk:
		_pockets_btn.icon_only = false
		_tools_btn.icon_only = false
		var bw_d := 56.0
		var bh_d := M.H_KEY_SM
		var pair_w_d := bw_d * 2.0 + M.SP_4 # 116px unified column width
		var mm_h_d := 64.0
		_tools_btn.set_key_size(Vector2(bw_d, bh_d))
		_pockets_btn.set_key_size(Vector2(bw_d, bh_d))
		_tools_btn.position = Vector2(vs.x - m - bw_d, vs.y - m - bh_d)
		_pockets_btn.position = Vector2(vs.x - m - pair_w_d, vs.y - m - bh_d)
		_minimap_rect = Rect2(vs.x - m - pair_w_d, vs.y - m - bh_d - M.SP_8 - mm_h_d, pair_w_d, mm_h_d)
	elif _is_compact:
		_pockets_btn.icon_only = true
		_tools_btn.icon_only = true
		_tools_btn.set_key_size(Vector2(M.H_KEY_MD, M.H_KEY_MD))
		_pockets_btn.set_key_size(Vector2(M.H_KEY_MD, M.H_KEY_MD))
		_tools_btn.position = Vector2(vs.x - m - M.H_KEY_MD, vs.y - m - M.H_KEY_MD)
		_pockets_btn.position = Vector2(vs.x - m - M.H_KEY_MD * 2.0 - M.SP_4, vs.y - m - M.H_KEY_MD)
		_minimap_rect = Rect2()
	else:
		_pockets_btn.icon_only = false
		_tools_btn.icon_only = false
		var bw := 76.0
		var bh := M.H_KEY_LG
		var pair_w := bw * 2.0 + M.SP_8 # 160px unified column width
		var mm_h := 104.0
		_tools_btn.set_key_size(Vector2(bw, bh))
		_pockets_btn.set_key_size(Vector2(bw, bh))
		_tools_btn.position = Vector2(vs.x - m - bw, vs.y - m - bh)
		_pockets_btn.position = Vector2(vs.x - m - pair_w, vs.y - m - bh)
		_minimap_rect = Rect2(vs.x - m - pair_w, vs.y - m - bh - M.SP_8 - mm_h, pair_w, mm_h)

	var show_nearby := (not _nearby_entries.is_empty()) and (not hide_bottom)
	var draw_mm := _should_draw_minimap() and _minimap_rect.has_area()
	_last_minimap_drawn = draw_mm
	var stack_bottom_y := (_minimap_rect.position.y - M.SP_12) if draw_mm else (_pockets_btn.position.y - M.SP_12)
	var stack_top_limit := m + (M.SP_32 if px_desk else M.SP_48)
	var n_ch := M.H_KEY_SM if px_desk else (M.H_KEY_MD if _is_compact else M.H_KEY_LG)
	var n_gap := M.SP_4
	var n_min_w := 76.0 if px_desk else (84.0 if _is_compact else 102.0)
	var n_max_w := 148.0 if px_desk else (136.0 if _is_compact else 182.0)
	var cur_y_bot := stack_bottom_y
	for ni in range(_nearby_btns.size()):
		var nb := _nearby_btns[ni]
		if show_nearby and ni < _nearby_entries.size() and (cur_y_bot - n_ch) >= stack_top_limit:
			var ent := _nearby_entries[ni]
			var raw_lbl := String(ent.get("label", ""))
			var is_multi := bool(ent.get("multi", false))
			var pad_w := (34.0 if px_desk else 42.0) + (11.0 if is_multi else 0.0)
			var fit_lbl := M.fit_text_px(raw_lbl, n_max_w - pad_w, 12)
			var tw := M.measure_text_px(fit_lbl, 12)
			var cw := roundf(clampf(tw + pad_w, n_min_w, n_max_w))
			var cy := roundf(cur_y_bot - n_ch)
			nb.icon_name = String(ent.get("icon", "sparkle"))
			nb.display_label = fit_lbl
			nb.show_more_dots = is_multi
			nb.disabled = bool(ent.get("disabled", false))
			nb.tone = "mint"
			nb.set_key_size(Vector2(cw, n_ch))
			nb.position = Vector2(roundf(vs.x - m - cw), cy)
			nb.visible = true
			cur_y_bot = cy - n_gap
		else:
			nb.visible = false
	_compute_top_banners()


func set_building_place_banner(info: Dictionary) -> void:
	_place_banner = info.duplicate(true)
	var pb_txt := String(_place_banner.get("text", ""))
	_place_banner_tokens = M.tokenize_rich_text(pb_txt) if not pb_txt.is_empty() else []
	_compute_top_banners()
	queue_redraw()


func is_building_place_active() -> bool:
	return not _place_banner.is_empty()


func set_fishing_charge_state(active: bool, ratio: float = 0.0, valid_water: bool = false, dist_m: float = 0.0) -> void:
	if not active:
		if not _fish_charge_state.is_empty():
			_fish_charge_state.clear()
			queue_redraw()
		return
	_fish_charge_state = {
		"active": true,
		"ratio": clampf(ratio, 0.0, 1.0),
		"valid": valid_water,
		"dist_m": dist_m,
	}
	queue_redraw()


func _get_rest_state() -> Dictionary:
	if villagers == null or not bool(villagers.get("manager_only")):
		return {}
	var life: Variant = villagers.get("life")
	if life == null:
		return {}
	var mode := String(life.get("mode"))
	if mode == "awake" or mode.is_empty():
		return {}
	var body: Dictionary = life.call("body") if life.has_method("body") else {}
	return {"mode": mode, "energy": clampi(roundi(float(body.get("energy", 100.0))), 0, 100)}


func _compute_top_banners() -> void:
	_banners_dirty = false
	var vs := size
	var m := M.SP_8 if _is_compact else M.SP_16
	var top_btns := _get_top_left_buttons()
	_derby_pill_rect = Rect2()
	if seasonal_events != null and bool(seasonal_events.get("derby_active")) and not modal_blocking:
		var dp_w := 148.0 if _is_compact else 196.0
		var dp_h := 28.0 if _is_compact else 32.0
		_derby_pill_rect = Rect2(roundf((vs.x - dp_w) * 0.5), m, dp_w, dp_h)
	var top_banner_base := (_derby_pill_rect.end.y + M.SP_8) if _derby_pill_rect.size.y > 0.0 else m

	# Live Resting / Sleeping status pill with direct 1-click [唤醒] keycap right on HUD!
	_sleep_pill_rect = Rect2()
	var rst := _get_rest_state()
	if not rst.is_empty() and not modal_blocking and not dialogue_open:
		var is_sleep := String(rst["mode"]) == "sleep"
		var ene := int(rst["energy"])
		var txt := ("睡梦中 · 精力 %d/100" if is_sleep else "休息中 · 精力 %d/100") % ene
		var wk_w := 56.0 if _is_compact else 64.0
		var wk_h := 20.0 if _is_compact else 24.0
		var sp_w := minf(vs.x - m * 2.0, roundf(M.measure_text_px(txt, 12) + wk_w + 40.0))
		var sp_h := 28.0 if _is_compact else 32.0
		var sp_y := top_banner_base
		var cand := Rect2(roundf((vs.x - sp_w) * 0.5), sp_y, sp_w, sp_h)
		for tb in top_btns:
			if tb != null and tb.visible and cand.intersects(Rect2(tb.position, tb.size).grow(M.SP_4)):
				cand.position.y = maxf(cand.position.y, roundf(tb.position.y + tb.size.y + M.SP_8))
		if stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
			var sr_st0 := _compute_stamina_rect()
			if cand.intersects(sr_st0.grow(M.SP_4)):
				cand.position.y = maxf(cand.position.y, roundf(sr_st0.end.y + M.SP_8))
		_sleep_pill_rect = cand
		if _wake_btn != null:
			_wake_btn.visible = true
			_wake_btn.display_label = "唤醒" if is_sleep else "起身"
			_wake_btn.set_key_size(Vector2(wk_w, wk_h))
			_wake_btn.position = Vector2(roundf(_sleep_pill_rect.end.x - wk_w - M.SP_4), roundf(_sleep_pill_rect.position.y + (sp_h - wk_h) * 0.5))
		top_banner_base = _sleep_pill_rect.end.y + M.SP_8
	elif _wake_btn != null:
		_wake_btn.visible = false

	# Live Direct-Mouse Building Placement Banner with inline pixel keycaps + [取消] button
	_place_banner_rect = Rect2()
	if not _place_banner.is_empty() and not modal_blocking and not dialogue_open:
		var cb_w := 56.0 if _is_compact else 60.0
		var cb_h := 24.0
		var pb_w := minf(vs.x - m * 2.0, roundf(M.measure_rich_tokens_px(_place_banner_tokens, 12) + cb_w + 40.0))
		var pb_h := 32.0
		var cand_p := Rect2(roundf((vs.x - pb_w) * 0.5), top_banner_base, pb_w, pb_h)
		for tb in top_btns:
			if tb != null and tb.visible and cand_p.intersects(Rect2(tb.position, tb.size).grow(M.SP_4)):
				cand_p.position.y = maxf(cand_p.position.y, roundf(tb.position.y + tb.size.y + M.SP_8))
		if stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
			var sr_st_p := _compute_stamina_rect()
			if cand_p.intersects(sr_st_p.grow(M.SP_4)):
				cand_p.position.y = maxf(cand_p.position.y, roundf(sr_st_p.end.y + M.SP_8))
		_place_banner_rect = cand_p
		if _place_cancel_btn != null:
			_place_cancel_btn.visible = true
			_place_cancel_btn.set_key_size(Vector2(cb_w, cb_h))
			_place_cancel_btn.position = Vector2(roundf(_place_banner_rect.end.x - cb_w - M.SP_4), roundf(_place_banner_rect.position.y + (pb_h - cb_h) * 0.5))
		top_banner_base = _place_banner_rect.end.y + M.SP_8
	elif _place_cancel_btn != null:
		_place_cancel_btn.visible = false

	_last_catch_card_rect = Rect2()
	if _catch_card_ttl > 0.0 and not _catch_card.is_empty():
		var c_ease := IsleMotionScript.ease_out_ui(maxf(0.15, _catch_vis_t))
		var c_slide := roundf((1.0 - c_ease) * (8.0 if _derby_pill_rect.size.y > 0.0 else -14.0))
		var has_sub_c := bool(_catch_card.get("full_pocket", false))
		var cw_c := (312.0 if _is_compact else 380.0) if not has_sub_c else (336.0 if _is_compact else 412.0)
		var ch_c := (52.0 if _is_compact else 58.0) if not has_sub_c else (62.0 if _is_compact else 70.0)
		var c_rect := Rect2(roundf((vs.x - cw_c) * 0.5), top_banner_base + c_slide, cw_c, ch_c)
		if not dialogue_open and stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
			var sr_st := _compute_stamina_rect()
			if c_rect.intersects(sr_st.grow(4.0)):
				c_rect.position.y = roundf(sr_st.end.y + 6.0) + c_slide
		_last_catch_card_rect = c_rect


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_outside_window = true
		_idle_sec = maxf(_idle_sec, 0.0)
	elif what == NOTIFICATION_WM_MOUSE_ENTER:
		_mouse_outside_window = false
		_idle_sec = 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	if size != _last_layout_size or book_btn.visible != (book_enabled and _settings_btn.visible):
		_layout_controls()
	if _autosave_ttl > 0.0:
		_autosave_ttl = maxf(0.0, _autosave_ttl - delta)
		_autosave_vis_t = move_toward(_autosave_vis_t, 1.0, delta / 0.14)
	else:
		_autosave_vis_t = move_toward(_autosave_vis_t, 0.0, delta / 0.14)
		if _autosave_vis_t <= 0.01:
			_last_autosave_rect = Rect2()
	if _toast_ttl > 0.0:
		_toast_ttl = maxf(0.0, _toast_ttl - delta)
		_toast_vis_t = move_toward(_toast_vis_t, 1.0, delta / 0.17)
		if _toast_ttl <= 0.0:
			_toast_text = ""
			_toast_tokens.clear()
			_last_toast_rect = Rect2()
	else:
		_toast_vis_t = move_toward(_toast_vis_t, 0.0, delta / 0.13)
	if _catch_card_ttl > 0.0:
		_catch_card_ttl = maxf(0.0, _catch_card_ttl - delta)
		_catch_vis_t = move_toward(_catch_vis_t, 1.0, delta / 0.19)
		if _catch_card_ttl <= 0.0:
			_catch_card.clear()
			_last_catch_card_rect = Rect2()
	else:
		_catch_vis_t = move_toward(_catch_vis_t, 0.0, delta / 0.14)
	var vp_hud := get_viewport()
	var mp := vp_hud.get_mouse_position() if vp_hud != null else _last_mouse_pos
	if (not _mouse_outside_window and mp.distance_to(_last_mouse_pos) > 8.0) or modal_blocking or dialogue_open or player_moving:
		_idle_sec = 0.0
		_last_mouse_pos = mp
	else:
		_idle_sec += delta
	var quiet_threshold := 1.2 if _mouse_outside_window else 5.0
	var target_a := 1.0
	if _is_tiny_window and _is_compact and _idle_sec >= quiet_threshold and not modal_blocking and not dialogue_open:
		target_a = 0.0
	_chrome_alpha = move_toward(_chrome_alpha, target_a, delta * (4.0 if target_a > _chrome_alpha else 2.4))
	_phone_btn.led_active = false
	var cur_f_act := (nook_miles != null and nook_miles.focus_active)
	var cur_f_rem := nook_miles.get_focus_remaining_sec() if cur_f_act else 0
	var focus_state_changed := (cur_f_act != _cached_focus_active) or (cur_f_rem != _cached_focus_rem_sec)
	if focus_state_changed:
		var mode_flipped := (cur_f_act != _cached_focus_active)
		_cached_focus_active = cur_f_act
		_cached_focus_rem_sec = cur_f_rem
		if mode_flipped:
			_layout_controls()
		elif _focus_btn != null and _focus_btn.visible and cur_f_act:
			_focus_btn.display_label = nook_miles.format_focus_mm_ss()
			_focus_btn.queue_redraw()
	if not is_equal_approx(_chrome_alpha, _last_applied_chrome_alpha):
		_last_applied_chrome_alpha = _chrome_alpha
		for tb_a in _get_top_left_buttons():
			if tb_a != null:
				tb_a.modulate.a = _chrome_alpha
		_pockets_btn.modulate.a = _chrome_alpha
		_tools_btn.modulate.a = _chrome_alpha
		for nb in _nearby_btns:
			if nb != null:
				nb.modulate.a = _chrome_alpha
	var want_nearby_vis := (not _nearby_entries.is_empty()) and (not modal_blocking) and (not dialogue_open)
	var cur_mm_drawn := _should_draw_minimap() and _minimap_rect.has_area()
	var nearby_vis_changed := (_ctx_btn.visible != want_nearby_vis) or (cur_mm_drawn != _last_minimap_drawn)
	var next_phone_vis := (onboarding == null or onboarding.phone_unlocked) and (not modal_blocking) and (not dialogue_open)
	var next_recenter_vis := (not in_interior) and (onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN) and (not modal_blocking) and (not dialogue_open)
	var next_settings_vis := (onboarding == null or onboarding.phone_unlocked) and (not modal_blocking) and (not dialogue_open)
	var next_saves_vis := false
	var next_book_vis := book_enabled and next_settings_vis
	var next_focus_vis := next_phone_vis and (onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN)
	var show_in := in_interior and not modal_blocking and not dialogue_open
	var next_decor_vis := show_in and interior_editable
	var next_storage_vis := show_in and interior_editable and home_stage >= 1
	var next_light_vis := show_in and interior_editable
	var light_state_changed := (room_light_on != _last_room_light_on)
	var tl_changed := (
		_phone_btn.visible != next_phone_vis
		or _recenter_btn.visible != next_recenter_vis
		or _settings_btn.visible != next_settings_vis
		or _saves_btn.visible != next_saves_vis
		or book_btn.visible != next_book_vis
		or (_focus_btn != null and _focus_btn.visible != next_focus_vis)
		or _decor_btn.visible != next_decor_vis
		or _storage_btn.visible != next_storage_vis
		or (_room_light_btn != null and _room_light_btn.visible != next_light_vis)
		or _exit_in_btn.visible != show_in
		or light_state_changed
	)
	_last_room_light_on = room_light_on
	_phone_btn.visible = next_phone_vis
	_recenter_btn.visible = next_recenter_vis
	_settings_btn.visible = next_settings_vis
	_saves_btn.visible = next_saves_vis
	book_btn.visible = next_book_vis
	if _focus_btn != null:
		_focus_btn.visible = next_focus_vis
	_pockets_btn.visible = not modal_blocking and not dialogue_open
	_pockets_btn.led_active = (onboarding != null and onboarding.tent_pending) or (villagers != null and bool(villagers.get("manager_only")) and bool(villagers.get("cabin_pending")))
	_tools_btn.visible = not modal_blocking and not dialogue_open
	_decor_btn.visible = next_decor_vis
	_storage_btn.visible = next_storage_vis
	if _room_light_btn != null:
		_room_light_btn.visible = next_light_vis
	_exit_in_btn.visible = show_in
	if tl_changed or nearby_vis_changed:
		_layout_controls()

	# Include clock minute, season/band, room light, minimap ping, autosave LED, derby, fishing charge & posture in dirty sig!
	var now_ms := Time.get_ticks_msec()
	var clock_sig: int = 0
	if clock != null and not dialogue_open:
		var dt_c := clock.get_datetime()
		clock_sig = (int(dt_c.get("month", 1)) * 44640 + int(dt_c.get("day", 1)) * 1440 + int(dt_c.get("hour", 0)) * 60 + int(dt_c.get("minute", 0))) ^ (clock.get_season_id().hash() * 3) ^ (clock.get_time_band().hash() * 5)
	var ping_bit: int = ((int(now_ms / 480) & 1) * 131071) if (cur_mm_drawn and _chrome_alpha > 0.05) else 0
	var autosave_led_bit: int = ((int(now_ms / 220) & 1) * 262143) if (_autosave_vis_t > 0.02 and not dialogue_open) else 0
	var derby_sig: int = 0
	if seasonal_events != null and bool(seasonal_events.get("derby_active")) and not modal_blocking:
		derby_sig = (int(maxf(0.0, float(seasonal_events.get("derby_time_left_s")))) * 37) ^ (int(seasonal_events.get("derby_catches_round")) * 101) ^ 524287
	var fish_sig: int = 0
	if bool(_fish_charge_state.get("active", false)):
		fish_sig = (int(roundf(float(_fish_charge_state.get("ratio", 0.0)) * 100.0)) * 41) ^ (int(roundf(float(_fish_charge_state.get("dist_m", 0.0)) * 10.0)) * 13) ^ (1 if bool(_fish_charge_state.get("valid", false)) else 2)
	var rst_sig: Dictionary = _get_rest_state()
	var rst_h: int = (String(rst_sig.get("mode", "")).hash() * 17) ^ int(rst_sig.get("energy", -1)) ^ (String(_place_banner.get("text", "")).hash() * 7) ^ (1 if bool(_place_banner.get("valid", false)) else 0)
	var stam_cur: int = stamina.current if stamina != null else 0
	var hint_h: int = onboarding.get_current_objective_hint(pockets).hash() if (onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE and onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN) else 0
	var anim_active: bool = (_autosave_vis_t > 0.001 and _autosave_vis_t < 0.999) or (_toast_vis_t > 0.001 and _toast_vis_t < 0.999) or (_catch_vis_t > 0.001 and _catch_vis_t < 0.999) or not is_equal_approx(_chrome_alpha, target_a)
	var sig: int = (
		(stam_cur * 31) ^ hint_h ^ rst_h ^ clock_sig ^ ping_bit ^ autosave_led_bit ^ derby_sig ^ fish_sig
		^ (int(roundf(_chrome_alpha * 100.0)) * 97)
		^ (int(roundf(_autosave_vis_t * 100.0)) * 193)
		^ (int(roundf(_toast_vis_t * 100.0)) * 389)
		^ _toast_text.hash()
		^ (int(roundf(_catch_vis_t * 100.0)) * 769)
		^ (player_cell.x * 1543) ^ (player_cell.y * 3079)
		^ (1 if player_moving else 0) ^ (2 if is_raining else 0) ^ (4 if in_interior else 0)
		^ (8 if modal_blocking else 0) ^ (16 if dialogue_open else 0) ^ (32 if room_light_on else 0)
		^ (minimap_mode * 6151) ^ int(size.x) ^ (int(size.y) * 12289)
	)
	if anim_active or _banners_dirty or sig != _last_draw_sig:
		_last_draw_sig = sig
		_compute_top_banners()
		queue_redraw()


func _input(event: InputEvent) -> void:
	if modal_blocking or dialogue_open or (_is_compact and not _is_pixel_desktop()):
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and _minimap_rect.size.x > 10.0 and _minimap_rect.has_point(mb.position):
			if _should_draw_minimap():
				map_pressed.emit()
				var vp_in := get_viewport()
				if vp_in != null:
					vp_in.set_input_as_handled()


func _should_draw_minimap() -> bool:
	if in_interior or (_is_compact and not _is_pixel_desktop()) or modal_blocking or dialogue_open or _minimap_tex == null:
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

	# 1. Conditional Fruit Stamina Millennium Meter Module (STRICTLY hidden when stamina == 0, NEVER overlaps quick buttons!)
	if not dialogue_open and stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
		var r := _compute_stamina_rect()
		var sh := r.size.y
		M.draw_chassis(self, r, false, M.COL_PANEL)
		var ic := M.get_duotone_icon("apple", 12, false)
		if ic != null:
			draw_texture(ic, Vector2(roundf(r.position.x + 8.0), roundf(r.position.y + (sh - 12.0) * 0.5)))
		var stxt := "%d/10" % stamina.current
		var ty := M.text_baseline_y(r.position.y, sh, 12)
		M.draw_text(self, f, Vector2(roundf(r.position.x + (23.0 if _is_pixel_desktop() else 24.0)), ty), stxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		if _is_pixel_desktop():
			M.draw_segmented_meter(self, Rect2(roundf(r.position.x + 60.0), roundf(r.position.y + 7.0), 52.0, 10.0), float(stamina.current) / 10.0, 10, M.COL_METER)
		elif not _is_compact:
			M.draw_segmented_meter(self, Rect2(roundf(r.position.x + 68.0), roundf(r.position.y + 13.0), 78.0, 14.0), float(stamina.current) / 10.0, 10, M.COL_METER)

	# 2. Day-1 gentle onboarding objective whisper inside Millennium LCD bezel
	_last_whisper_rect = Rect2()
	if not dialogue_open and onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE and onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		var hint := onboarding.get_current_objective_hint(pockets)
		if not hint.is_empty():
			var hw := roundf(f.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 38.0)
			var hx := roundf((vs.x - hw) * 0.5)
			var hr := Rect2(hx, m, hw, 28.0)
			_last_whisper_rect = hr
			M.draw_chassis(self, hr, false, M.COL_PANEL)
			M.draw_led(self, Vector2(hr.position.x + 8.0, hr.position.y + 10.0), true)
			var lcd_h := Rect2(hr.position.x + 20.0, hr.position.y + 4.0, hw - 26.0, 20.0)
			M.draw_lcd_screen(self, lcd_h, false, false)
			var hy := roundf(lcd_h.position.y + (20.0 + f.get_ascent(12) - f.get_descent(12)) * 0.5)
			M.draw_text(self, f, Vector2(roundf(lcd_h.position.x + 7.0), hy), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)

	# 3. Bottom-left Warm Light Millennium Clock / Date / Weather Console (cozy daylight/snow harmony!)
	if not dialogue_open and clock != null:
		var dt := clock.get_datetime()
		var hm := clock.get_time_hm_string()
		var mon := int(dt.get("month", 6))
		var day_n := int(dt.get("day", 1))
		var wd := db.get_weekday_zh(int(dt.get("weekday", 0))) if db != null else ""
		var band := clock.get_time_band()
		var is_winter := clock.get_season_id() == "winter"
		var w_icon := "rain" if (is_raining and not is_winter) else ("snow" if is_winter else ("moon" if band == "night" else "sun"))
		if _is_pixel_desktop():
			var cr := Rect2(m, roundf(vs.y - m - 40.0), 128.0, 40.0)
			M.draw_chassis(self, cr, false, M.COL_PANEL)
			var sc := Rect2(cr.position.x + 4.0, cr.position.y + 4.0, cr.size.x - 8.0, cr.size.y - 8.0)
			M.draw_lcd_screen(self, sc, false, false)
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 7.0), roundf(sc.position.y + 13.0)), hm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			var w_bg := Color("#EBF4FA") if is_winter else (Color("#EBF0F8") if band == "night" else Color("#FDF5DF"))
			var w_bd := Color("#B8D2E2") if is_winter else (Color("#B4C2DC") if band == "night" else Color("#E2CA88"))
			var wr := Rect2(roundf(sc.end.x - 21.0), roundf(sc.position.y + 3.0), 18.0, 16.0)
			M._draw_round_box(self, wr, w_bg, w_bd, 1, 5)
			var ic := M.get_duotone_icon(w_icon, 12, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(wr.position.x + 3.0), roundf(wr.position.y + 2.0)))
			M.draw_hairline(self, sc.position.x + 6.0, sc.position.y + 16.0, sc.size.x - 32.0, false, Color("#E5DEC9"))
			var date_s := "%d/%d %s" % [mon, day_n, wd]
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 7.0), roundf(sc.position.y + 27.0)), date_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
			M.draw_led(self, Vector2(roundf(sc.end.x - 10.0), roundf(sc.end.y - 9.0)), true)
		elif _is_compact:
			var clk_a := maxf(0.66, _chrome_alpha)
			var label := "%s · %d/%d %s" % [hm, mon, day_n, wd.substr(1) if wd.length() > 1 else wd]
			var cw := roundf(maxf(140.0, M.measure_text_px(label, 12) + 38.0))
			var cr := Rect2(m, roundf(vs.y - m - 30.0), cw, 30.0)
			if clk_a >= 0.85:
				M.draw_chassis(self, cr, false, M.COL_PANEL)
			var sc := Rect2(cr.position.x + 4.0, cr.position.y + 4.0, cr.size.x - 8.0, cr.size.y - 8.0)
			M.draw_lcd_screen(self, sc, false, false)
			var ic := M.get_duotone_icon(w_icon, 12, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(sc.position.x + 6.0), roundf(sc.position.y + 5.0)), Color(1, 1, 1, clk_a))
			var ty := M.text_baseline_y(sc.position.y, sc.size.y, 12)
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 24.0), ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(M.COL_INK_DEEP.r, M.COL_INK_DEEP.g, M.COL_INK_DEEP.b, clk_a))
		else:
			var cr := Rect2(m, roundf(vs.y - m - 66.0), 214.0, 66.0)
			M.draw_chassis(self, cr, false, M.COL_PANEL)
			var sc := Rect2(cr.position.x + 6.0, cr.position.y + 6.0, cr.size.x - 12.0, cr.size.y - 12.0)
			M.draw_lcd_screen(self, sc, false, true)
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 12.0), roundf(sc.position.y + 26.0)), hm, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, M.COL_INK_DEEP)
			var ic := M.get_duotone_icon(w_icon, 12, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(sc.end.x - 22.0), roundf(sc.position.y + 10.0)))
			var date_s := "%d月%d日 %s" % [mon, day_n, wd]
			M.draw_text(self, f, Vector2(roundf(sc.position.x + 12.0), roundf(sc.position.y + 44.0)), date_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
			M.draw_led(self, Vector2(roundf(sc.end.x - 18.0), roundf(sc.end.y - 16.0)), true)

	# 4. Bottom-right Live Clickable Pixel Minimap in Millennium Hardware Bezel (desktop!)
	if _should_draw_minimap() and _chrome_alpha > 0.05:
		M.draw_chassis(self, _minimap_rect, false, M.COL_PANEL)
		var inset_m := 4.0 if _is_pixel_desktop() else 6.0
		var screen_r := Rect2(_minimap_rect.position + Vector2(inset_m, inset_m), _minimap_rect.size - Vector2(inset_m * 2.0, inset_m * 2.0))
		M._draw_round_box(self, screen_r, Color("#607E8E"), Color("#686054"), 1, 5)
		var inner := Rect2(screen_r.position + Vector2(2.0, 2.0), screen_r.size - Vector2(4.0, 4.0))
		draw_texture_rect(_minimap_tex, inner, false)
		var px := roundf(inner.position.x + (float(player_cell.x) / float(IsleTileMapScript.WIDTH)) * inner.size.x)
		var py := roundf(inner.position.y + (float(player_cell.y) / float(IsleTileMapScript.HEIGHT)) * inner.size.y)
		var ping := (int(Time.get_ticks_msec() / 480) % 2) == 0
		if ping:
			draw_rect(Rect2(px - 3.0, py - 3.0, 6.0, 6.0), Color("#FFFDF4", 0.85), true)
		draw_rect(Rect2(px - 2.0, py - 2.0, 4.0, 4.0), M.COL_LINE, true)
		draw_rect(Rect2(px - 1.0, py - 1.0, 2.0, 2.0), M.COL_HOT, true)

	# 5. M8 Compact Top-Center Dark Oscilloscope Derby Timer Pill (ONLY while Fishing Tourney / Bug-Off derby runs!)
	if _banners_dirty:
		_compute_top_banners()
	if _derby_pill_rect.size.y > 0.0:
		var d_kind := String(seasonal_events.get("derby_kind"))
		var d_tl := maxf(0.0, float(seasonal_events.get("derby_time_left_s")))
		var d_cat := int(seasonal_events.get("derby_catches_round"))
		var dp_h := _derby_pill_rect.size.y
		M.draw_lcd_screen(self, _derby_pill_rect, true, false)
		var d_ic := M.get_duotone_icon("fish" if d_kind == "fish" else "butterfly", 12, false)
		if d_ic != null:
			draw_texture(d_ic, Vector2(_derby_pill_rect.position.x + 7.0, roundf(_derby_pill_rect.position.y + (dp_h - 12.0) * 0.5)))
		var mm_d := int(d_tl) / 60
		var ss_d := int(d_tl) % 60
		var bonus_s := " +2" if d_cat >= 3 else ""
		var d_txt := "%02d:%02d · %d%s" % [mm_d, ss_d, d_cat, bonus_s]
		var d_col := Color("#F08A5D") if d_tl <= 20.0 else Color("#8FD6A0")
		M.draw_text(self, f, Vector2(_derby_pill_rect.position.x + 24.0, M.text_baseline_y(_derby_pill_rect.position.y, dp_h, 12)), d_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, d_col)

	# 5b. Live Resting / Sleeping Status Pill with direct 1-click [唤醒] keycap
	if _sleep_pill_rect.size.y > 0.0:
		var rst_d := _get_rest_state()
		var is_slp := String(rst_d.get("mode", "rest")) == "sleep"
		var ene_d := int(rst_d.get("energy", 100))
		var sl_bg := Color("#ECF0F8") if is_slp else Color("#FAF3DF")
		var sl_bd := Color("#9FB1D4") if is_slp else Color("#DFB553")
		var sl_fg := Color("#42567A") if is_slp else Color("#7A591E")
		var sl_led := Color("#7C9CD6") if is_slp else Color("#E6B84C")
		var sl_hi := Color("#E6F0FF") if is_slp else Color("#FFF7CC")
		M.draw_chassis(self, _sleep_pill_rect, true, M.COL_PANEL)
		var sl_in := Rect2(_sleep_pill_rect.position.x + 4.0, _sleep_pill_rect.position.y + 4.0, maxf(24.0, (_wake_btn.position.x - _sleep_pill_rect.position.x) - 8.0), _sleep_pill_rect.size.y - 8.0)
		M._draw_round_box(self, sl_in, sl_bg, sl_bd, 1, 7)
		M.draw_colored_led(self, Vector2(sl_in.position.x + 7.0, roundf(sl_in.position.y + (sl_in.size.y - 6.0) * 0.5)), true, sl_led, sl_hi)
		var sl_txt := ("睡梦中 · 精力 %d/100" if is_slp else "休息中 · 精力 %d/100") % ene_d
		M.draw_text(self, f, Vector2(sl_in.position.x + 17.0, M.text_baseline_y(sl_in.position.y, sl_in.size.y, 12)), M.fit_text_px(sl_txt, sl_in.size.x - 22.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, sl_fg)

	# 5c. Live Direct-Mouse Building Placement Banner
	if _place_banner_rect.size.y > 0.0 and not _place_banner.is_empty():
		var pb_ok := bool(_place_banner.get("valid", false))
		var pb_bg := Color("#EDF6EE") if pb_ok else Color("#FBECE9")
		var pb_bd := Color("#88C499") if pb_ok else Color("#DF9E92")
		var pb_fg := Color("#26754B") if pb_ok else M.COL_DANGER
		var pb_led := Color("#4FD07A") if pb_ok else Color("#E26A5B")
		var pb_hi := Color("#D8FFE4") if pb_ok else Color("#FFD7D2")
		M.draw_chassis(self, _place_banner_rect, true, M.COL_PANEL)
		var pb_in := Rect2(_place_banner_rect.position.x + 4.0, _place_banner_rect.position.y + 4.0, maxf(24.0, (_place_cancel_btn.position.x - _place_banner_rect.position.x) - 8.0), _place_banner_rect.size.y - 8.0)
		M._draw_round_box(self, pb_in, pb_bg, pb_bd, 1, 7)
		M.draw_colored_led(self, Vector2(pb_in.position.x + 7.0, roundf(pb_in.position.y + (pb_in.size.y - 6.0) * 0.5)), true, pb_led, pb_hi)
		M.draw_rich_text_line(self, f, Vector2(pb_in.position.x + 18.0, M.text_baseline_y(pb_in.position.y, pb_in.size.y, 12)), _place_banner_tokens, 12, pb_fg)

	# 5d. Live Hold-to-Charge Fishing Rod Gauge Pill
	_last_fish_charge_rect = Rect2()
	if bool(_fish_charge_state.get("active", false)) and not modal_blocking and not dialogue_open:
		var fc_ok := bool(_fish_charge_state.get("valid", false))
		var fc_r := clampf(float(_fish_charge_state.get("ratio", 0.0)), 0.0, 1.0)
		var fc_d := float(_fish_charge_state.get("dist_m", 2.0))
		var fc_w := minf(vs.x - m * 2.0, 266.0 if _is_compact else 304.0)
		var fc_h := 30.0 if _is_compact else 34.0
		var fc_y := (_place_banner_rect.end.y + 6.0) if _place_banner_rect.size.y > 0.0 else ((_sleep_pill_rect.end.y + 6.0) if _sleep_pill_rect.size.y > 0.0 else (m + 42.0 if not _is_compact else m + 36.0))
		var fc_rect := Rect2(roundf((vs.x - fc_w) * 0.5), roundf(fc_y), fc_w, fc_h)
		_last_fish_charge_rect = fc_rect
		M.draw_chassis(self, fc_rect, true, M.COL_PANEL)
		var fc_in := Rect2(fc_rect.position.x + 4.0, fc_rect.position.y + 4.0, fc_rect.size.x - 8.0, fc_rect.size.y - 8.0)
		var fc_bg := Color("#EDF6EE") if fc_ok else Color("#FBECE9")
		var fc_bd := Color("#88C499") if fc_ok else Color("#DF9E92")
		var fc_fg := Color("#246E44") if fc_ok else M.COL_DANGER
		M._draw_round_box(self, fc_in, fc_bg, fc_bd, 1, 7)
		M.draw_colored_led(self, Vector2(fc_in.position.x + 7.0, roundf(fc_in.position.y + (fc_in.size.y - 6.0) * 0.5)), true, Color("#4FD07A") if fc_ok else Color("#E26A5B"), Color("#D8FFE4") if fc_ok else Color("#FFD7D2"))
		var fc_lbl := "松开抛竿" if fc_ok else "瞄准水面"
		M.draw_text(self, f, Vector2(fc_in.position.x + 17.0, M.text_baseline_y(fc_in.position.y, fc_in.size.y, 12)), fc_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fc_fg)
		var dist_s := "%.1fm" % fc_d
		var dist_w := M.measure_text_px(dist_s, 12) + 8.0
		M.draw_text(self, f, Vector2(fc_in.end.x - dist_w - 4.0, M.text_baseline_y(fc_in.position.y, fc_in.size.y, 12)), dist_s, HORIZONTAL_ALIGNMENT_RIGHT, dist_w, 12, fc_fg)
		# Crisp segmented pixel power bar
		var bar_x := fc_in.position.x + 72.0
		var bar_w := maxf(48.0, fc_in.end.x - dist_w - 10.0 - bar_x)
		var bar_h := 10.0
		var bar_y := roundf(fc_in.position.y + (fc_in.size.y - bar_h) * 0.5)
		M._draw_round_box(self, Rect2(bar_x, bar_y, bar_w, bar_h), Color("#E3DDD0"), Color("#B9B09A"), 1, 4)
		var fill_w := maxf(4.0, roundf((bar_w - 4.0) * fc_r))
		var fill_col := (Color("#59C97E").lerp(Color("#E6A93B"), fc_r)) if fc_ok else Color("#E27D6D")
		M._draw_round_box(self, Rect2(bar_x + 2.0, bar_y + 2.0, fill_w, bar_h - 4.0), fill_col, Color(0, 0, 0, 0), 0, 2)

	# 6. Top-center ACNH Catch Showcase Card OR Millennium LCD Toast Notification ($animate smooth ease-out glide!)
	var top_banner_base := (_place_banner_rect.end.y + 6.0) if _place_banner_rect.size.y > 0.0 else ((_sleep_pill_rect.end.y + 6.0) if _sleep_pill_rect.size.y > 0.0 else ((_derby_pill_rect.end.y + 8.0) if _derby_pill_rect.size.y > 0.0 else (m + 2.0)))
	if _last_catch_card_rect.size.y > 0.0:
		var cr_c := _last_catch_card_rect
		var full_pk_c := bool(_catch_card.get("full_pocket", false))
		M.draw_chassis(self, cr_c, true, M.COL_PANEL)
		var lcd_c := Rect2(cr_c.position.x + 6.0, cr_c.position.y + 6.0, cr_c.size.x - 12.0, cr_c.size.y - 12.0)
		M.draw_lcd_screen(self, lcd_c, false, true)
		var tsz_c := (34.0 if _is_compact else 40.0) if not full_pk_c else (42.0 if _is_compact else 50.0)
		var tx_c := lcd_c.position.x + 6.0
		var ty_c := roundf(lcd_c.position.y + (lcd_c.size.y - tsz_c) * 0.5)
		var is_new_c := bool(_catch_card.get("is_new", false))
		M._draw_round_box(self, Rect2(tx_c, ty_c, tsz_c, tsz_c), Color("#FCF5E2") if is_new_c else Color("#F5F0E2"), M.COL_GOLD if is_new_c else M.COL_RULE, 1, 9)
		var c_iid := String(_catch_card.get("item_id", ""))
		var c_var := String(_catch_card.get("variant", ""))
		var c_th: Texture2D = _thumb_baker_ref.get_thumb(c_iid, c_var) if (_thumb_baker_ref != null and _thumb_baker_ref.has_method("get_thumb")) else null
		if c_th != null:
			M.draw_pixel_thumb(self, c_th, Rect2(tx_c + 2.0, ty_c + 2.0, tsz_c - 4.0, tsz_c - 4.0))
		var ix_c := tx_c + tsz_c + 10.0
		var avail_c := lcd_c.end.x - ix_c - 8.0
		var title_c := "%s · %.1fcm" % [String(_catch_card.get("name", "")), float(_catch_card.get("cm", 0.0))]
		var v_badge := String(_catch_card.get("variant_badge", ""))
		var badge_txt := ""
		var badge_ic := "sparkle"
		var badge_bg := Color("#FDF4DF")
		var badge_bd := Color("#DFB553")
		var badge_fg := Color("#845E18")
		if not v_badge.is_empty():
			badge_txt = v_badge
		elif is_new_c:
			badge_txt = "新图鉴"
			badge_bg = Color("#FDF3E7")
			badge_bd = Color("#E6B08E")
			badge_fg = M.COL_HOT_SIDE
		elif int(_catch_card.get("streak", 0)) >= 2:
			badge_txt = "连钓 %d" % int(_catch_card.get("streak", 0))
			badge_ic = "fish"
			badge_bg = Color("#EDF6EE")
			badge_bd = Color("#A9D2B2")
			badge_fg = M.COL_ACCENT_TEXT
		var badge_w := roundf(M.measure_text_px(badge_txt, 12) + 46.0) if not badge_txt.is_empty() else 0.0
		if full_pk_c:
			M.draw_text(self, f, Vector2(ix_c, lcd_c.position.y + (18.0 if _is_compact else 21.0)), M.fit_text_px(title_c, avail_c - (badge_w + 8.0 if badge_w > 0.0 else 4.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			if badge_w > 0.0:
				M.draw_badge_pill(self, Rect2(lcd_c.end.x - badge_w - 6.0, lcd_c.position.y + 5.0, badge_w, 18.0), badge_ic, badge_txt, badge_bg, badge_bd, badge_fg)
			M.draw_text(self, f, Vector2(ix_c, lcd_c.end.y - (8.0 if _is_compact else 12.0)), M.fit_text_px("口袋已满，已收录图鉴并放生", avail_c, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		else:
			var title_y := M.text_baseline_y(lcd_c.position.y, lcd_c.size.y, 12)
			M.draw_text(self, f, Vector2(ix_c, title_y), M.fit_text_px(title_c, avail_c - (badge_w + 8.0 if badge_w > 0.0 else 4.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			if badge_w > 0.0:
				M.draw_badge_pill(self, Rect2(lcd_c.end.x - badge_w - 6.0, roundf(lcd_c.position.y + (lcd_c.size.y - 20.0) * 0.5), badge_w, 20.0), badge_ic, badge_txt, badge_bg, badge_bd, badge_fg)
	elif _toast_ttl > 0.0 and not _toast_text.is_empty():
		var t_ease := IsleMotionScript.ease_out_ui(maxf(0.15, _toast_vis_t))
		var t_slide := roundf((1.0 - t_ease) * -8.0)
		var tw := roundf(M.measure_rich_tokens_px(_toast_tokens, 12) + 32.0)
		var th := 24.0 if _is_pixel_desktop() else 30.0
		var ty_top := maxf(top_banner_base, m + (30.0 if (onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE) else 2.0)) + t_slide
		var tr := Rect2(roundf((vs.x - tw) * 0.5), ty_top, tw, th)
		# Keep long toast banners cleanly below ALL top-left toolbar buttons so nothing overlaps!
		var top_clear_y := ty_top
		for tb in _get_top_left_buttons():
			if tb != null and tb.visible:
				var tb_r := Rect2(tb.position, tb.size).grow(4.0)
				if tr.intersects(tb_r):
					top_clear_y = maxf(top_clear_y, roundf(tb.position.y + tb.size.y + 6.0) + t_slide)
		tr.position.y = top_clear_y
		if not dialogue_open and stamina != null and stamina.current > 0 and _chrome_alpha > 0.05:
			var sr_st := _compute_stamina_rect()
			if tr.intersects(sr_st.grow(4.0)):
				tr.position.y = maxf(tr.position.y, roundf(sr_st.end.y + 6.0) + t_slide)
		_last_toast_rect = tr
		M.draw_chassis(self, tr, true, M.COL_PANEL)
		M.draw_led(self, Vector2(tr.position.x + 8.0, roundf(tr.position.y + (th - 6.0) * 0.5)), true)
		var base_y := M.text_baseline_y(tr.position.y, th, 12)
		M.draw_rich_text_line(self, f, Vector2(roundf(tr.position.x + 19.0), base_y), _toast_tokens, 12, M.COL_INK_DEEP)
	else:
		_last_toast_rect = Rect2()

	# 7. Quiet Top-Right Millennium Auto-Save Whisper Pill ($animate 140ms retargetable ease-out, zero input blocking!)
	_last_autosave_rect = Rect2()
	if _autosave_vis_t > 0.02 and not dialogue_open:
		var a_ease := IsleMotionScript.ease_out_ui(_autosave_vis_t)
		var a_slide := roundf((1.0 - a_ease) * -3.0)
		var aw := roundf(M.measure_text_px(_autosave_label, 12) + 34.0)
		var ah := 22.0 if (_is_pixel_desktop() or _is_compact) else 26.0
		var ar := Rect2(roundf(vs.x - m - aw), roundf(m + a_slide), aw, ah)
		_last_autosave_rect = ar
		var prev_mod := modulate
		var bg_c := Color(0.96, 0.94, 0.88, 0.94 * a_ease)
		var bd_c := Color(0.42, 0.39, 0.34, 0.88 * a_ease)
		M._draw_round_box(self, ar, bg_c, bd_c, 1, 7)
		var led_on := (int(Time.get_ticks_msec() / 220) % 2) == 0 or _autosave_ttl > 0.4
		var led_c := Color(M.COL_LED.r, M.COL_LED.g, M.COL_LED.b, a_ease)
		M._draw_round_box(self, Rect2(roundf(ar.position.x + 6.0), roundf(ar.position.y + (ah - 6.0) * 0.5), 6.0, 6.0), led_c if led_on else Color(0.55, 0.72, 0.60, a_ease), bd_c, 1, 2)
		var ic_s := M.get_duotone_icon("save_card", 12, false)
		if ic_s != null:
			draw_texture(ic_s, Vector2(roundf(ar.position.x + 15.0), roundf(ar.position.y + (ah - 12.0) * 0.5)), Color(1.0, 1.0, 1.0, a_ease))
		var aty := M.text_baseline_y(ar.position.y, ah, 12)
		var ink_c := Color(M.COL_INK_DEEP.r, M.COL_INK_DEEP.g, M.COL_INK_DEEP.b, a_ease)
		M.draw_text(self, f, Vector2(roundf(ar.position.x + 30.0), aty), _autosave_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink_c)
		modulate = prev_mod
