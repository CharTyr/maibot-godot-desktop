extends PanelContainer
class_name ValleySettingsModal
## Mai Valley · Consumer Island Settings Modal
## Controls island name, north/south hemisphere, 7-day cooldown time offset,
## ambience/SFX mute toggles, and per-resident Agent connection token management.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

signal closed
signal settings_changed

var game: Control = null
var _title_lbl: Label = null
var _island_name_edit: LineEdit = null
var _btn_hemi_north: Button = null
var _btn_hemi_south: Button = null
var _offset_lbl: Label = null
var _offset_hours: int = 0
var _btn_amb_mute: Button = null
var _btn_sfx_mute: Button = null
var _btn_tier_quality: Button = null
var _btn_tier_turbo: Button = null
var _tokens_vbox: VBoxContainer = null
var _feedback_lbl: Label = null
var _body_vbox: VBoxContainer = null


func _init() -> void:
	name = "ValleySettingsModal"
	visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 14, 12))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -268.0
	offset_right = 268.0
	offset_top = -196.0
	offset_bottom = 196.0
	pivot_offset = Vector2(268.0, 196.0)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 10)
	add_child(root_v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	root_v.add_child(head)

	var ic := TextureRect.new()
	ic.custom_minimum_size = Vector2(24, 24)
	ic.texture = UI.get_icon("gear", UI.COL_LIGHT_TEXT, 24)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(ic)

	_title_lbl = UI.make_label("小岛设置", UI.COL_LIGHT_TEXT, 24)
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_title_lbl)

	var close_btn := UI.PocketKeyButton.new("close", "关闭设置", false, "normal", Vector2(68, 30), false, "关闭")
	close_btn.pressed.connect(func() -> void: closed.emit())
	head.add_child(close_btn)

	var lcd := UI.PocketLcdPanel.new(false, 10, 10, 10)
	lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(lcd)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lcd.add_child(scroll)

	var body := VBoxContainer.new()
	_body_vbox = body
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)

	# 1. Island Name
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	name_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	body.add_child(name_row)
	var lbl_r1 := UI.make_label("小岛名称", UI.COL_LIGHT_TEXT, 12)
	lbl_r1.custom_minimum_size = Vector2(64, 0)
	name_row.add_child(lbl_r1)
	_island_name_edit = LineEdit.new()
	_island_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_island_name_edit.max_length = 16
	var pf: Font = UI.get_pixel_font()
	if pf != null:
		_island_name_edit.add_theme_font_override("font", pf)
	_island_name_edit.add_theme_font_size_override("font_size", 12)
	_island_name_edit.add_theme_color_override("font_color", UI.COL_LIGHT_TEXT)
	_island_name_edit.add_theme_color_override("font_placeholder_color", UI.COL_LIGHT_DIM)
	_island_name_edit.add_theme_stylebox_override("normal", UI.make_pixel_tile_style(UI.COL_LIGHT_KEY, UI.COL_LIGHT_LCD_RULE, UI.COL_LIGHT_KEY_HI, 4))
	name_row.add_child(_island_name_edit)
	var save_name_btn := UI.PocketKeyButton.new("check", "保存岛名", false, "mint", Vector2(64, 26), false, "保存")
	save_name_btn.pressed.connect(_on_save_island_name)
	name_row.add_child(save_name_btn)

	# 2. Hemisphere
	var hemi_row := HBoxContainer.new()
	hemi_row.add_theme_constant_override("separation", 8)
	hemi_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	body.add_child(hemi_row)
	var lbl_r2 := UI.make_label("季节半球", UI.COL_LIGHT_TEXT, 12)
	lbl_r2.custom_minimum_size = Vector2(64, 0)
	hemi_row.add_child(lbl_r2)
	_btn_hemi_north = _make_toggle_btn("北半球", func() -> void: _set_hemisphere("north"))
	_btn_hemi_south = _make_toggle_btn("南半球", func() -> void: _set_hemisphere("south"))
	hemi_row.add_child(_btn_hemi_north)
	hemi_row.add_child(_btn_hemi_south)

	# 3. 7-day cooldown time offset
	var off_row := HBoxContainer.new()
	off_row.add_theme_constant_override("separation", 6)
	off_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	body.add_child(off_row)
	var lbl_r3 := UI.make_label("时差偏移", UI.COL_LIGHT_TEXT, 12)
	lbl_r3.custom_minimum_size = Vector2(64, 0)
	off_row.add_child(lbl_r3)
	var minus_btn := UI.PocketKeyButton.new("", "减少一小时", false, "normal", Vector2(46, 26), false, "-1时")
	minus_btn.pressed.connect(func() -> void: _step_offset(-1))
	var plus_btn := UI.PocketKeyButton.new("", "增加一小时", false, "normal", Vector2(46, 26), false, "+1时")
	plus_btn.pressed.connect(func() -> void: _step_offset(1))
	_offset_lbl = UI.make_label("0 时", UI.COL_LIGHT_TEXT, 12)
	_offset_lbl.custom_minimum_size = Vector2(52, 20)
	_offset_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var apply_off_btn := UI.PocketKeyButton.new("", "预约时差", false, "normal", Vector2(64, 26), false, "应用")
	apply_off_btn.pressed.connect(_apply_time_offset)
	off_row.add_child(minus_btn)
	off_row.add_child(_offset_lbl)
	off_row.add_child(plus_btn)
	off_row.add_child(apply_off_btn)

	# 4. Audio white-noise & SFX volume levels (cycle: 轻柔 / 适中 / 充盈 / 关)
	var audio_row := HBoxContainer.new()
	audio_row.add_theme_constant_override("separation", 8)
	audio_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	body.add_child(audio_row)
	var lbl_r4 := UI.make_label("声音调节", UI.COL_LIGHT_TEXT, 12)
	lbl_r4.custom_minimum_size = Vector2(64, 0)
	audio_row.add_child(lbl_r4)
	_btn_amb_mute = _make_toggle_btn("环境音：轻柔", _toggle_ambience)
	_btn_amb_mute.custom_minimum_size = Vector2(104, 26)
	_btn_sfx_mute = _make_toggle_btn("音效：轻柔", _toggle_sfx)
	_btn_sfx_mute.custom_minimum_size = Vector2(92, 26)
	audio_row.add_child(_btn_amb_mute)
	audio_row.add_child(_btn_sfx_mute)

	# 4b. Graphics & power efficiency tier
	var perf_row := HBoxContainer.new()
	perf_row.add_theme_constant_override("separation", 8)
	perf_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	body.add_child(perf_row)
	var lbl_r5 := UI.make_label("画面模式", UI.COL_LIGHT_TEXT, 12)
	lbl_r5.custom_minimum_size = Vector2(64, 0)
	perf_row.add_child(lbl_r5)
	_btn_tier_quality = _make_toggle_btn("细腻画质", func() -> void: _set_perf_tier("quality"))
	_btn_tier_turbo = _make_toggle_btn("轻快省电", func() -> void: _set_perf_tier("turbo"))
	perf_row.add_child(_btn_tier_quality)
	perf_row.add_child(_btn_tier_turbo)

	# 5. Resident Agent Credentials
	body.add_child(UI.make_label("伙伴接入令牌", UI.COL_LIGHT_DIM, 12))
	_tokens_vbox = VBoxContainer.new()
	_tokens_vbox.add_theme_constant_override("separation", 6)
	body.add_child(_tokens_vbox)

	_feedback_lbl = UI.make_label("", UI.COL_LIGHT_DIM, 12)
	root_v.add_child(_feedback_lbl)


func setup(p_game: Control) -> void:
	game = p_game


func adapt_to_viewport(win_sz: Vector2) -> void:
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	var max_hw: float = maxf(180.0, floorf((win_sz.x - 16.0) * 0.5))
	var max_hh: float = maxf(120.0, floorf((win_sz.y - 16.0) * 0.5))
	var half_w: float = minf(268.0, max_hw)
	var half_h: float = minf(196.0, max_hh)
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)
	if _title_lbl != null:
		_title_lbl.add_theme_font_size_override("font_size", 12 if compact else 24)
	if _body_vbox != null:
		_body_vbox.add_theme_constant_override("separation", 5 if compact else 8)


func _make_toggle_btn(lbl: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(84, 28)
	btn.text = lbl
	var pf: Font = UI.get_pixel_font()
	if pf != null:
		btn.add_theme_font_override("font", pf)
	btn.add_theme_font_size_override("font_size", 12)
	btn.pressed.connect(cb)
	return btn


func _style_toggle(btn: Button, active: bool) -> void:
	var fill_c: Color = Color("#D7EBCE") if active else UI.COL_LIGHT_KEY
	var edge_c: Color = Color("#4E7859") if active else UI.COL_LIGHT_LCD_RULE
	for st in ["normal", "hover", "pressed"]:
		var sb: StyleBox = UI.make_pixel_tile_style(fill_c, UI.COL_INK if st != "normal" else edge_c, UI.COL_LIGHT_KEY_HI, 4)
		btn.add_theme_stylebox_override(st, sb)
		btn.add_theme_color_override("font_color" if st == "normal" else ("font_" + st + "_color"), UI.COL_LIGHT_TEXT)


func refresh() -> void:
	if game == null:
		return
	var ws = game.get("world_session")
	var rt: ValleyGameplayRuntime = game.get("gameplay_runtime") as ValleyGameplayRuntime
	if ws == null:
		return

	_island_name_edit.text = String(ws.island_name)
	var hemi: String = String(ws.settings.get("hemisphere", "north"))
	_style_toggle(_btn_hemi_north, hemi == "north")
	_style_toggle(_btn_hemi_south, hemi == "south")

	if ws.world_clock != null:
		var cur_sec: int = int(ws.world_clock.pending_offset_sec) if bool(ws.world_clock.has_pending_offset) else int(ws.world_clock.fixed_offset_sec)
		_offset_hours = int(roundf(float(cur_sec) / 3600.0))
	_update_offset_label()

	var amb_lv: String = _resolve_volume_level(ws.settings, "ambience_volume", "ambience_muted")
	var sfx_lv: String = _resolve_volume_level(ws.settings, "sfx_volume", "sfx_muted")
	var amb_names: Dictionary = {"off": "关", "soft": "轻柔", "medium": "适中", "full": "充盈"}
	var sfx_names: Dictionary = {"off": "关", "soft": "轻柔", "medium": "适中", "full": "清脆"}
	_btn_amb_mute.text = "环境音：%s" % String(amb_names.get(amb_lv, "轻柔"))
	_btn_sfx_mute.text = "音效：%s" % String(sfx_names.get(sfx_lv, "轻柔"))
	_style_toggle(_btn_amb_mute, amb_lv != "off")
	_style_toggle(_btn_sfx_mute, sfx_lv != "off")
	var cur_tier: String = String(game.get("performance_tier")) if game.get("performance_tier") != null else String(ws.settings.get("performance_tier", "quality"))
	_style_toggle(_btn_tier_quality, cur_tier != "turbo")
	_style_toggle(_btn_tier_turbo, cur_tier == "turbo")

	for ch in _tokens_vbox.get_children():
		_tokens_vbox.remove_child(ch)
		ch.queue_free()

	var hud = game.get("pocket_hud")
	var resident_ids: Array[String] = []
	if rt != null and rt.household != null:
		resident_ids = rt.household.get_residents_on_island()
	if resident_ids.is_empty():
		resident_ids = ["clover"]

	for cid in resident_ids:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var disp_name: String = String(hud.call("_char_display_name", cid)) if (hud != null and hud.has_method("_char_display_name")) else cid
		var online: bool = rt != null and rt.is_agent_online(cid)
		var has_cred: bool = rt != null and rt.gateway != null and bool(rt.gateway.has_credential(cid))
		var st_zh: String = "在线" if online else ("已发令牌" if has_cred else "未接入")
		var nm_lbl := UI.make_label("%s · %s" % [disp_name, st_zh], UI.COL_LIGHT_TEXT, 12)
		nm_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm_lbl)

		var cap_cid: String = cid
		var issue_btn := UI.PocketKeyButton.new("copy", "生成并复制令牌", false, "normal", Vector2(72, 26), false, "生成令牌")
		issue_btn.pressed.connect(func() -> void: _issue_token_for(cap_cid))
		row.add_child(issue_btn)

		if has_cred:
			var rev_btn := UI.PocketKeyButton.new("close", "吊销令牌", false, "normal", Vector2(54, 26), false, "吊销")
			rev_btn.pressed.connect(func() -> void: _revoke_token_for(cap_cid))
			row.add_child(rev_btn)
		_tokens_vbox.add_child(row)


func _update_offset_label() -> void:
	_offset_lbl.text = ("%+d 时" % _offset_hours) if _offset_hours != 0 else "0 时"


func _step_offset(delta_h: int) -> void:
	_offset_hours = clampi(_offset_hours + delta_h, -12, 12)
	_update_offset_label()


func _apply_time_offset() -> void:
	if game == null:
		return
	var ws = game.get("world_session")
	if ws == null or ws.world_clock == null:
		return
	var now_u: int = int(Time.get_unix_time_from_system())
	var res: Dictionary = ws.world_clock.schedule_offset(_offset_hours * 3600, now_u)
	if bool(res.get("ok", false)):
		_feedback_lbl.text = "已预约，将在下次凌晨 5 时生效"
		UI.play_sfx("success", self)
		if game.has_method("save_world") and ws.store != null:
			game.call("save_world")
	else:
		_feedback_lbl.text = "时差修改仍在七日冷却中"
	settings_changed.emit()


func _set_hemisphere(hemi: String) -> void:
	if game == null:
		return
	var ws = game.get("world_session")
	if ws == null:
		return
	ws.set_hemisphere(hemi)
	var rt: ValleyGameplayRuntime = game.get("gameplay_runtime") as ValleyGameplayRuntime
	if rt != null:
		rt.sync_deterministic_weather_and_phenomena()
	_feedback_lbl.text = "已切换为%s" % ("北半球" if hemi == "north" else "南半球")
	UI.play_sfx("tab", self)
	if game.has_method("save_world") and ws.store != null:
		game.call("save_world")
	refresh()
	settings_changed.emit()


func _set_perf_tier(tier: String) -> void:
	if game == null:
		return
	var ws = game.get("world_session")
	if ws != null:
		ws.set_setting("performance_tier", tier)
	if game.has_method("set_performance_tier"):
		game.call("set_performance_tier", tier)
	_feedback_lbl.text = "已切换为轻快省电模式" if tier == "turbo" else "已切换为细腻画质模式"
	UI.play_sfx("tab", self)
	if ws != null and game.has_method("save_world") and ws.store != null:
		game.call("save_world")
	refresh()
	settings_changed.emit()


static func _resolve_volume_level(settings: Dictionary, vol_key: String, mute_key: String) -> String:
	if bool(settings.get(mute_key, false)):
		return "off"
	var lv: String = String(settings.get(vol_key, "soft")).strip_edges().to_lower()
	return lv if lv in ["off", "soft", "medium", "full"] else "soft"


static func _next_volume_level(cur: String) -> String:
	var order: Array[String] = ["soft", "medium", "full", "off"]
	var idx: int = order.find(cur)
	return order[(idx + 1) % order.size()] if idx >= 0 else "soft"


func _toggle_ambience() -> void:
	if game == null:
		return
	var ws = game.get("world_session")
	if ws == null:
		return
	var cur_lv: String = _resolve_volume_level(ws.settings, "ambience_volume", "ambience_muted")
	var next_lv: String = _next_volume_level(cur_lv)
	ws.set_setting("ambience_volume", next_lv)
	ws.set_setting("ambience_muted", next_lv == "off")
	if game.has_method("_apply_saved_audio_settings"):
		game.call("_apply_saved_audio_settings")
	if game.has_method("save_world") and ws.store != null:
		game.call("save_world")
	refresh()
	settings_changed.emit()


func _toggle_sfx() -> void:
	if game == null:
		return
	var ws = game.get("world_session")
	if ws == null:
		return
	var cur_lv: String = _resolve_volume_level(ws.settings, "sfx_volume", "sfx_muted")
	var next_lv: String = _next_volume_level(cur_lv)
	ws.set_setting("sfx_volume", next_lv)
	ws.set_setting("sfx_muted", next_lv == "off")
	if game.has_method("_apply_saved_audio_settings"):
		game.call("_apply_saved_audio_settings")
	if next_lv != "off":
		UI.play_sfx("tab", self)
	if game.has_method("save_world") and ws.store != null:
		game.call("save_world")
	refresh()
	settings_changed.emit()


func _on_save_island_name() -> void:
	if game == null:
		return
	var ws = game.get("world_session")
	if ws == null:
		return
	var clean: String = _island_name_edit.text.strip_edges()
	if clean.is_empty():
		_feedback_lbl.text = "请输入小岛名称"
		return
	ws.island_name = clean
	ws.set_setting("onboarded", true)
	if game.has_method("save_world") and ws.store != null:
		game.call("save_world")
	_feedback_lbl.text = "已更名为 %s" % clean
	UI.play_sfx("success", self)
	settings_changed.emit()


func _issue_token_for(cid: String) -> void:
	var rt: ValleyGameplayRuntime = game.get("gameplay_runtime") as ValleyGameplayRuntime if game != null else null
	if rt == null or rt.gateway == null:
		return
	var res: Dictionary = rt.gateway.issue_credential(cid)
	if bool(res.get("ok", false)):
		if not rt.gateway.is_listening:
			rt.gateway.start_listening()
		var tok: String = String(res.get("token", ""))
		if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
			DisplayServer.clipboard_set(tok)
		_feedback_lbl.text = "令牌已复制到剪贴板"
		UI.play_sfx("success", self)
	refresh()


func _revoke_token_for(cid: String) -> void:
	var rt: ValleyGameplayRuntime = game.get("gameplay_runtime") as ValleyGameplayRuntime if game != null else null
	if rt == null or rt.gateway == null:
		return
	rt.gateway.revoke_resident(cid, "user_revoked")
	_feedback_lbl.text = "已吊销旧令牌"
	UI.play_sfx("tab", self)
	refresh()
