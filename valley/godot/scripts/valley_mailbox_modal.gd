extends PanelContainer
class_name ValleyMailboxModal
## Mai Valley · Stage 8 Pillar 1: Morning Mailbox & 「每日晨报」 Modal
## 2-column warm parchment newspaper & parcel modal:
##   - Left column: Today's Morning Almanac (weather, tonight phenomenon & tomorrow rain forecast,
##     2-3 real yesterday journal facts, daily shop highlight with 3D baked preview).
##   - Right column: ALL parcels, online Resident Agent letters, and guest visit postcards (no 24-entry cap).
##     Scrollable long-letter preview strip (full 280 chars readable), individual claim for selected parcel
##     + neutral secondary batch-claim button (strictly ONE Coral primary CTA per modal), centered icons.
## Strictly obeys 1320x828 & 540x360 zero-overflow, pure_black_px == 0, TEXTURE_FILTER_NEAREST.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const BackpackGridView = preload("res://scripts/valley_backpack_grid_view.gd")
const MailboxService = preload("res://scripts/valley_mailbox_service.gd")

signal closed
signal mail_claimed(mail_id: String, result: Dictionary)

class NewspaperDashedRuleControl extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(0, 4)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _draw() -> void:
		var w := int(roundf(size.x))
		if w <= 0:
			return
		for x in range(0, w, 10):
			var dw := mini(6, w - x)
			draw_rect(Rect2(x, 1, dw, 2), Color("#C4B9A5"), true)
			draw_rect(Rect2(x, 3, dw, 1), Color("#FFFDF8"), true)


var game: Control = null
var _is_compact: bool = false
var _selected_mail_id: String = ""
var _status_msg: String = ""
var _is_refreshing: bool = false

var _root_v: VBoxContainer = null
var _masthead_panel: PanelContainer = null
var _season_icon_rect: TextureRect = null
var _title_lbl: Label = null
var _day_lbl: Label = null
var _weather_pill: PanelContainer = null
var _weather_icon_rect: TextureRect = null
var _weather_lbl: Label = null
var _close_btn: UI.PocketKeyButton = null

var _body_box: BoxContainer = null
var _almanac_lcd: UI.PocketLcdPanel = null
var _almanac_scroll: ScrollContainer = null
var _almanac_vbox: VBoxContainer = null

var _parcels_panel: PanelContainer = null
var _parcels_head_lbl: Label = null
var _parcels_scroll: ScrollContainer = null
var _parcels_vbox: VBoxContainer = null
var _letter_preview_panel: PanelContainer = null
var _letter_preview_scroll: ScrollContainer = null
var _letter_preview_lbl: Label = null
var _status_lbl: Label = null
var _action_hbox: HBoxContainer = null
var _claim_btn: UI.PocketKeyButton = null
var _claim_all_btn: UI.PocketKeyButton = null
var _bound_baker: UgcThumbnailBaker = null


func _init() -> void:
	name = "ValleyMailboxModal"
	visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 14, 12))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -280.0
	offset_right = 280.0
	offset_top = -205.0
	offset_bottom = 205.0
	pivot_offset = Vector2(280.0, 205.0)

	_root_v = VBoxContainer.new()
	_root_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_v.add_theme_constant_override("separation", 8)
	add_child(_root_v)

	# 1. Masthead strip
	_masthead_panel = PanelContainer.new()
	_masthead_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_masthead_panel.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(Color("#FAF8F0"), Color("#D6D0C0"), Color("#FFFFFF"), 6)
	)
	_root_v.add_child(_masthead_panel)

	var mh := HBoxContainer.new()
	mh.alignment = BoxContainer.ALIGNMENT_CENTER
	mh.add_theme_constant_override("separation", 6)
	_masthead_panel.add_child(mh)

	_season_icon_rect = TextureRect.new()
	_season_icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_season_icon_rect.custom_minimum_size = Vector2(24, 24)
	_season_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_season_icon_rect.texture = UI.get_icon("sakura", Color("#D97E8A"), 24)
	mh.add_child(_season_icon_rect)

	_title_lbl = UI.make_label("每日晨报", UI.COL_LIGHT_TEXT, 24)
	mh.add_child(_title_lbl)

	_day_lbl = UI.make_label("· 第1日", UI.COL_LIGHT_DIM, 12)
	_day_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_day_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mh.add_child(_day_lbl)

	_weather_pill = PanelContainer.new()
	_weather_pill.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_weather_pill.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#D6D0C0"), Color("#FFFDF8"), 4)
	)
	mh.add_child(_weather_pill)

	var wp_h := HBoxContainer.new()
	wp_h.alignment = BoxContainer.ALIGNMENT_CENTER
	wp_h.add_theme_constant_override("separation", 4)
	_weather_pill.add_child(wp_h)

	_weather_icon_rect = TextureRect.new()
	_weather_icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_weather_icon_rect.custom_minimum_size = Vector2(12, 12)
	_weather_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_weather_icon_rect.texture = UI.get_icon("sun", Color("#CF8B34"), 12)
	wp_h.add_child(_weather_icon_rect)

	_weather_lbl = UI.make_label("晴朗", UI.COL_LIGHT_TEXT, 12)
	wp_h.add_child(_weather_lbl)

	_close_btn = UI.PocketKeyButton.new("close", "合上信箱", false, "normal", Vector2(68, 30), false, "关闭")
	_close_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_close_btn.pressed.connect(func() -> void: closed.emit())
	mh.add_child(_close_btn)

	# 2. Dashed newspaper cut rule
	_root_v.add_child(NewspaperDashedRuleControl.new())

	# 3. 2-column body
	var body_h := HBoxContainer.new()
	body_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_theme_constant_override("separation", 8)
	_body_box = body_h
	_root_v.add_child(body_h)

	# 3a. Left column: Morning Almanac
	_almanac_lcd = UI.PocketLcdPanel.new(false, 10, 8, 8)
	_almanac_lcd.custom_minimum_size = Vector2.ZERO
	_almanac_lcd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_almanac_lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_almanac_lcd.size_flags_stretch_ratio = 1.06
	body_h.add_child(_almanac_lcd)

	_almanac_scroll = ScrollContainer.new()
	_almanac_scroll.custom_minimum_size = Vector2.ZERO
	_almanac_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_almanac_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_almanac_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_almanac_lcd.add_child(_almanac_scroll)

	_almanac_vbox = VBoxContainer.new()
	_almanac_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_almanac_vbox.add_theme_constant_override("separation", 6)
	_almanac_scroll.add_child(_almanac_vbox)

	# 3b. Right column: Parcels & Letters stack
	_parcels_panel = PanelContainer.new()
	_parcels_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_parcels_panel.custom_minimum_size = Vector2.ZERO
	_parcels_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_parcels_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_parcels_panel.size_flags_stretch_ratio = 0.98
	_parcels_panel.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#D6D0C0"), Color("#FFFFFF"), 8)
	)
	body_h.add_child(_parcels_panel)

	var pv := VBoxContainer.new()
	pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv.add_theme_constant_override("separation", 5)
	_parcels_panel.add_child(pv)

	var ph := HBoxContainer.new()
	ph.alignment = BoxContainer.ALIGNMENT_CENTER
	ph.add_theme_constant_override("separation", 5)
	pv.add_child(ph)

	var p_ic := TextureRect.new()
	p_ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	p_ic.custom_minimum_size = Vector2(12, 12)
	p_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	p_ic.texture = UI.get_icon("package", UI.COL_LIGHT_TEXT, 12)
	ph.add_child(p_ic)

	_parcels_head_lbl = UI.make_label("信件与包裹 (0)", UI.COL_LIGHT_TEXT, 12)
	_parcels_head_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_parcels_head_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ph.add_child(_parcels_head_lbl)

	_parcels_scroll = ScrollContainer.new()
	_parcels_scroll.custom_minimum_size = Vector2.ZERO
	_parcels_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_parcels_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_parcels_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv.add_child(_parcels_scroll)

	_parcels_vbox = VBoxContainer.new()
	_parcels_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_parcels_vbox.add_theme_constant_override("separation", 5)
	_parcels_scroll.add_child(_parcels_vbox)

	# Scrollable letter/postcard body preview strip (reads full 280 chars cleanly; strictly hidden for offline parcels)
	_letter_preview_panel = PanelContainer.new()
	_letter_preview_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_letter_preview_panel.visible = false
	_letter_preview_panel.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(Color("#FAF8F0"), Color("#D6D0C0"), Color("#FFFFFF"), 5)
	)
	pv.add_child(_letter_preview_panel)

	_letter_preview_scroll = ScrollContainer.new()
	_letter_preview_scroll.custom_minimum_size = Vector2(0, 56)
	_letter_preview_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_letter_preview_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_letter_preview_panel.add_child(_letter_preview_scroll)

	_letter_preview_lbl = UI.make_label("", UI.COL_LIGHT_TEXT, 12)
	_letter_preview_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_letter_preview_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_letter_preview_scroll.add_child(_letter_preview_lbl)

	_status_lbl = UI.make_label("", Color("#A04D36"), 12)
	_status_lbl.visible = false
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(_status_lbl)

	# Bottom action bar: strictly ONE Coral primary CTA + optional neutral secondary batch button
	_action_hbox = HBoxContainer.new()
	_action_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action_hbox.add_theme_constant_override("separation", 6)
	pv.add_child(_action_hbox)

	_claim_btn = UI.PocketKeyButton.new("check", "收取信箱包裹", false, "normal", Vector2(104, 30), false, "信箱已收妥")
	_claim_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_claim_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_claim_btn.pressed.connect(_on_claim_primary_pressed)
	_action_hbox.add_child(_claim_btn)

	_claim_all_btn = UI.PocketKeyButton.new("gift", "一键收下全部包裹", false, "normal", Vector2(76, 30), false, "全收")
	_claim_all_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_claim_all_btn.visible = false
	_claim_all_btn.pressed.connect(_on_claim_all_pressed)
	_action_hbox.add_child(_claim_all_btn)


func setup(p_game: Control) -> void:
	game = p_game


func _get_runtime() -> ValleyGameplayRuntime:
	if game == null:
		return null
	return game.get("gameplay_runtime") as ValleyGameplayRuntime


func _get_thumb_baker() -> UgcThumbnailBaker:
	if game == null:
		return null
	var wb: Variant = game.get("workbench")
	if wb != null and wb.get("thumb_baker") is UgcThumbnailBaker:
		var baker: UgcThumbnailBaker = wb.get("thumb_baker") as UgcThumbnailBaker
		if _bound_baker != baker:
			_bound_baker = baker
			if baker.has_signal("thumbnails_ready") and not baker.thumbnails_ready.is_connected(_on_thumbs_ready):
				baker.thumbnails_ready.connect(_on_thumbs_ready)
		return baker
	return null


func _on_thumbs_ready(_stats: Dictionary) -> void:
	if visible and not _is_refreshing:
		refresh()


func adapt_to_viewport(win_sz: Vector2) -> void:
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	_is_compact = compact
	var max_hw: float = maxf(180.0, floorf((win_sz.x - 16.0) * 0.5))
	var max_hh: float = maxf(130.0, floorf((win_sz.y - 16.0) * 0.5))
	var half_w: float = minf(258.0 if compact else 280.0, max_hw)
	var half_h: float = minf(170.0 if compact else 205.0, max_hh)
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)

	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 10 if compact else 14, 8 if compact else 12))
	if _root_v != null:
		_root_v.add_theme_constant_override("separation", 5 if compact else 8)
	if _masthead_panel != null:
		_masthead_panel.add_theme_stylebox_override(
			"panel",
			UI.make_pixel_tile_style(Color("#FAF8F0"), Color("#D6D0C0"), Color("#FFFFFF"), 4 if compact else 6)
		)
	if _season_icon_rect != null:
		_season_icon_rect.custom_minimum_size = Vector2(12, 12) if compact else Vector2(24, 24)
	if _title_lbl != null:
		_title_lbl.add_theme_font_size_override("font_size", 12 if compact else 24)
	if _close_btn != null:
		_close_btn.custom_minimum_size = Vector2(54, 24) if compact else Vector2(68, 30)
		_close_btn.queue_redraw()
	if _body_box != null:
		_body_box.add_theme_constant_override("separation", 6 if compact else 8)
	if _parcels_panel != null:
		_parcels_panel.add_theme_stylebox_override(
			"panel",
			UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#D6D0C0"), Color("#FFFFFF"), 6 if compact else 8)
		)
	if _letter_preview_scroll != null:
		_letter_preview_scroll.custom_minimum_size = Vector2(0, 40) if compact else Vector2(0, 58)
	if _claim_btn != null:
		_claim_btn.custom_minimum_size = Vector2(96, 26) if compact else Vector2(114, 30)
		_claim_btn.queue_redraw()
	if _claim_all_btn != null:
		_claim_all_btn.custom_minimum_size = Vector2(68, 26) if compact else Vector2(78, 30)
		_claim_all_btn.queue_redraw()


func _season_icon_spec(season_s: String) -> Dictionary:
	match season_s.strip_edges().to_lower():
		"summer":
			return {"icon": "leaf", "color": Color("#5C9468")}
		"autumn":
			return {"icon": "maple", "color": Color("#C96B49")}
		"winter":
			return {"icon": "snowflake", "color": Color("#6D98AB")}
		_:
			return {"icon": "sakura", "color": Color("#D97E8A")}


func _weather_icon_spec(weather_id: String) -> Dictionary:
	if MailboxService.is_rain_weather(weather_id):
		return {"icon": "rain", "color": Color("#5C88A8")}
	if MailboxService.is_snow_weather(weather_id):
		return {"icon": "snow", "color": Color("#6D98AB")}
	if MailboxService.is_autumn_leaf_weather(weather_id):
		return {"icon": "maple", "color": Color("#C96B49")}
	return {"icon": "sun", "color": Color("#CF8B34")}


func on_modal_opened() -> void:
	## Called ONCE by HUD when opening the mailbox modal (never called recursively from refresh!).
	_status_msg = ""
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.mailbox == null:
		return
	if rt.has_method("flush_pending_guest_return_postcards"):
		rt.call("flush_pending_guest_return_postcards")
	if rt.mailbox.get_latest_almanac().is_empty():
		rt.ensure_morning_almanac()
	var latest_a: Dictionary = rt.mailbox.get_latest_almanac()
	if not latest_a.is_empty() and not bool(latest_a.get("read", false)):
		rt.mark_mailbox_read_op("")
	# Auto-mark the first entry as read if it is auto-previewed with visible text and no unclaimed attachment
	var non_almanac: Array[Dictionary] = rt.mailbox.list_entries(0, false)
	if not non_almanac.is_empty():
		var first_e: Dictionary = non_almanac[0]
		if _selected_mail_id.is_empty() or rt.mailbox.get_entry(_selected_mail_id).is_empty():
			_selected_mail_id = String(first_e.get("mail_id", ""))
		var sel_e: Dictionary = rt.mailbox.get_entry(_selected_mail_id)
		var sel_k: String = String(sel_e.get("kind", ""))
		var sel_body: String = String(sel_e.get("body_text", "")).strip_edges()
		if sel_k != "parcel" and not sel_body.is_empty() and not bool(sel_e.get("read", false)):
			rt.mark_mailbox_read_op(_selected_mail_id)
	refresh()


func select_mail(mail_id: String) -> void:
	_on_mail_row_clicked(mail_id)


func refresh(_mark_almanac_seen: bool = false) -> void:
	if _is_refreshing:
		return
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.mailbox == null:
		return
	_is_refreshing = true

	var almanac: Dictionary = rt.mailbox.get_latest_almanac()
	var non_almanac: Array[Dictionary] = rt.mailbox.list_entries(0, false)
	var baker: UgcThumbnailBaker = _get_thumb_baker()

	# Pre-bake all 3D item icons shown inside the modal
	if baker != null:
		var bake_items: Array = []
		var feat: Dictionary = almanac.get("featured_shop", {}) if almanac.get("featured_shop", null) is Dictionary else {}
		if not feat.is_empty():
			bake_items.append(feat)
		for entry in non_almanac:
			var att: Dictionary = entry.get("attached_item_spec", {}) if entry.get("attached_item_spec", null) is Dictionary else {}
			if not att.is_empty():
				bake_items.append(att)
		if not bake_items.is_empty():
			BackpackGridView.ensure_items_baked(baker, bake_items)

	# 1. Masthead
	var season_s: String = String(almanac.get("season", "spring"))
	var s_spec: Dictionary = _season_icon_spec(season_s)
	var ic_sz: int = 12 if _is_compact else 24
	if _season_icon_rect != null:
		_season_icon_rect.custom_minimum_size = Vector2(ic_sz, ic_sz)
		_season_icon_rect.texture = UI.get_icon(String(s_spec["icon"]), s_spec["color"] as Color, ic_sz)
	var island_nm: String = String(almanac.get("island_name", "MaiValley")).strip_edges()
	if _title_lbl != null:
		_title_lbl.text = "%s晨报" % (island_nm.left(4) if island_nm.length() > 4 else island_nm)
	if _day_lbl != null:
		_day_lbl.text = "· %s" % String(almanac.get("date_label", "第%d日" % int(almanac.get("day_serial", 1))))
	var w_id: String = String(almanac.get("weather_id", "clear_pollen"))
	var w_spec: Dictionary = _weather_icon_spec(w_id)
	if _weather_icon_rect != null:
		_weather_icon_rect.texture = UI.get_icon(String(w_spec["icon"]), w_spec["color"] as Color, 12)
	if _weather_lbl != null:
		_weather_lbl.text = String(almanac.get("weather_label", "晴朗"))

	# 2. Left column: Morning Almanac
	_rebuild_almanac_column(almanac, baker)

	# 3. Right column: Parcels & Letters
	_rebuild_parcels_column(non_almanac, baker)
	_is_refreshing = false


func _rebuild_almanac_column(almanac: Dictionary, baker: UgcThumbnailBaker) -> void:
	for ch in _almanac_vbox.get_children():
		_almanac_vbox.remove_child(ch)
		ch.queue_free()

	# 2a. Tonight phenomenon & tomorrow rain card
	var fc_card := PanelContainer.new()
	fc_card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	fc_card.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#D6D0C0"), Color("#FFFDF8"), 5 if _is_compact else 6)
	)
	_almanac_vbox.add_child(fc_card)

	var fc_v := VBoxContainer.new()
	fc_v.add_theme_constant_override("separation", 4)
	fc_card.add_child(fc_v)

	var phenom_id: String = String(almanac.get("tonight_phenomenon", "")).strip_edges()
	var fc_row1 := HBoxContainer.new()
	fc_row1.add_theme_constant_override("separation", 5)
	fc_v.add_child(fc_row1)

	var fc_ic1 := TextureRect.new()
	fc_ic1.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	fc_ic1.custom_minimum_size = Vector2(12, 12)
	fc_ic1.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	fc_ic1.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	fc_ic1.texture = UI.get_icon("star" if not phenom_id.is_empty() else "sparkle", Color("#C68B34"), 12)
	fc_row1.add_child(fc_ic1)

	var fc_txt1 := UI.make_label(
		String(almanac.get("tonight_forecast_zh", "今日风和日丽，适合在岛上慢逛")),
		UI.COL_LIGHT_TEXT,
		12
	)
	fc_txt1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fc_txt1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fc_row1.add_child(fc_txt1)

	var tm_hint: String = String(almanac.get("tomorrow_hint_zh", "")).strip_edges()
	if not tm_hint.is_empty():
		var tm_rain: bool = bool(almanac.get("tomorrow_rained", false))
		var fc_row2 := HBoxContainer.new()
		fc_row2.add_theme_constant_override("separation", 5)
		fc_v.add_child(fc_row2)

		var fc_ic2 := TextureRect.new()
		fc_ic2.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		fc_ic2.custom_minimum_size = Vector2(12, 12)
		fc_ic2.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		fc_ic2.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		fc_ic2.texture = UI.get_icon("rain" if tm_rain else "dawn", Color("#5B7E68") if tm_rain else UI.COL_LIGHT_DIM, 12)
		fc_row2.add_child(fc_ic2)

		var fc_txt2 := UI.make_label(tm_hint, Color("#5B7E68") if tm_rain else UI.COL_LIGHT_DIM, 12)
		fc_txt2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fc_txt2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		fc_row2.add_child(fc_txt2)

	# 2b. Yesterday real highlights
	var hl_head := UI.make_label("昨日小记", UI.COL_LIGHT_DIM, 12)
	_almanac_vbox.add_child(hl_head)

	var highlights: Array = almanac.get("yesterday_highlights", []) if almanac.get("yesterday_highlights", null) is Array else []
	if highlights.is_empty():
		highlights = ["小岛安宁如常"]
	for h_v in highlights:
		var h_row := HBoxContainer.new()
		h_row.add_theme_constant_override("separation", 6)
		_almanac_vbox.add_child(h_row)

		var dot_holder := MarginContainer.new()
		dot_holder.add_theme_constant_override("margin_top", 5)
		dot_holder.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		h_row.add_child(dot_holder)

		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(4, 4)
		dot.color = Color("#8AC795")
		dot_holder.add_child(dot)

		var h_lbl := UI.make_label(String(h_v), UI.COL_LIGHT_TEXT, 12)
		h_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		h_row.add_child(h_lbl)

	# 2c. Daily featured shop item
	var feat: Dictionary = almanac.get("featured_shop", {}) if almanac.get("featured_shop", null) is Dictionary else {}
	if not feat.is_empty():
		var sh_card := PanelContainer.new()
		sh_card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sh_card.add_theme_stylebox_override(
			"panel",
			UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#D6D0C0"), Color("#FFFDF8"), 5)
		)
		_almanac_vbox.add_child(sh_card)

		var sh_h := HBoxContainer.new()
		sh_h.alignment = BoxContainer.ALIGNMENT_CENTER
		sh_h.add_theme_constant_override("separation", 6)
		sh_card.add_child(sh_h)

		var art := BackpackGridView.ItemArtPreview.new(Vector2(30, 30) if _is_compact else Vector2(34, 34))
		art.set_item(feat, baker)
		sh_h.add_child(art)

		var sh_v := VBoxContainer.new()
		sh_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sh_v.add_theme_constant_override("separation", 2)
		sh_h.add_child(sh_v)

		var sh_title := UI.make_label(String(feat.get("title", "今日小摊精选")), UI.COL_LIGHT_TEXT, 12)
		sh_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sh_v.add_child(sh_title)

		var sh_price := UI.make_label("小摊今日 %d 风铃币" % int(feat.get("price", feat.get("buy_price", 0))), Color("#8F5E1E"), 12)
		sh_price.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sh_v.add_child(sh_price)


func _rebuild_parcels_column(entries: Array[Dictionary], baker: UgcThumbnailBaker) -> void:
	for ch in _parcels_vbox.get_children():
		_parcels_vbox.remove_child(ch)
		ch.queue_free()

	if _parcels_head_lbl != null:
		_parcels_head_lbl.text = "信件与包裹 (%d)" % entries.size()

	# Keep selection valid or auto-pick first entry
	var selected_entry: Dictionary = {}
	if not _selected_mail_id.is_empty():
		for e in entries:
			if String(e.get("mail_id", "")) == _selected_mail_id:
				selected_entry = e
				break
	if selected_entry.is_empty() and not entries.is_empty():
		selected_entry = entries[0]
		_selected_mail_id = String(selected_entry.get("mail_id", ""))

	var unclaimed_ids: Array[String] = []
	for e in entries:
		var att_check: Dictionary = e.get("attached_item_spec", {}) if e.get("attached_item_spec", null) is Dictionary else {}
		if not att_check.is_empty() and not bool(e.get("claimed", false)):
			unclaimed_ids.append(String(e.get("mail_id", "")))

	var sel_att: Dictionary = selected_entry.get("attached_item_spec", {}) if selected_entry.get("attached_item_spec", null) is Dictionary else {}
	var selected_claimable: bool = (not selected_entry.is_empty()) and (not sel_att.is_empty()) and (not bool(selected_entry.get("claimed", false)))

	if entries.is_empty():
		var empty_lbl := UI.make_label("今日还没有新的信件与包裹", UI.COL_LIGHT_DIM, 12)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_parcels_vbox.add_child(empty_lbl)
	else:
		for e in entries:
			_parcels_vbox.add_child(_build_mail_row(e, baker))

	# Scrollable letter/postcard body preview strip (strictly hidden for offline parcels)
	var sel_kind: String = String(selected_entry.get("kind", ""))
	var sel_body: String = String(selected_entry.get("body_text", "")).strip_edges()
	if _letter_preview_panel != null and _letter_preview_lbl != null:
		if sel_kind != "parcel" and not sel_body.is_empty():
			_letter_preview_panel.visible = true
			_letter_preview_lbl.text = sel_body
			if _letter_preview_scroll != null:
				_letter_preview_scroll.scroll_vertical = 0
		else:
			_letter_preview_panel.visible = false
			_letter_preview_lbl.text = ""

	if _status_lbl != null:
		_status_lbl.visible = not _status_msg.is_empty()
		_status_lbl.text = _status_msg

	# Single Coral primary CTA rule + strict separation between individual selected claim and batch claim
	if _claim_btn != null and _claim_all_btn != null:
		if selected_claimable and unclaimed_ids.size() >= 2:
			_claim_btn.tone = "coral"
			_claim_btn.icon_name = "package"
			_claim_btn.display_label = "拆开这件"
			_claim_btn.disabled = false
			_claim_all_btn.visible = true
			_claim_all_btn.tone = "normal"
			_claim_all_btn.display_label = "全收(%d)" % unclaimed_ids.size()
			_claim_all_btn.disabled = false
		elif selected_claimable:
			_claim_btn.tone = "coral"
			_claim_btn.icon_name = "package"
			_claim_btn.display_label = "拆开收进背包"
			_claim_btn.disabled = false
			_claim_all_btn.visible = false
		elif unclaimed_ids.size() >= 1:
			# Selected row is text-only or already claimed -> disable individual button; offer explicit batch CTA as sole Coral
			_claim_btn.tone = "normal"
			_claim_btn.icon_name = "check"
			_claim_btn.display_label = "本封已收妥" if (not sel_att.is_empty()) else "本封无包裹"
			_claim_btn.disabled = true
			_claim_all_btn.visible = true
			_claim_all_btn.tone = "coral"
			_claim_all_btn.display_label = ("全收(%d)" % unclaimed_ids.size()) if unclaimed_ids.size() >= 2 else "收待领包裹"
			_claim_all_btn.disabled = false
		else:
			_claim_btn.tone = "normal"
			_claim_btn.icon_name = "check"
			_claim_btn.display_label = "信箱已收妥"
			_claim_btn.disabled = true
			_claim_all_btn.visible = false
		_claim_btn.queue_redraw()
		_claim_all_btn.queue_redraw()


func _build_mail_row(entry: Dictionary, baker: UgcThumbnailBaker) -> PanelContainer:
	var mid: String = String(entry.get("mail_id", ""))
	var kind: String = String(entry.get("kind", "parcel"))
	var att: Dictionary = entry.get("attached_item_spec", {}) if entry.get("attached_item_spec", null) is Dictionary else {}
	var has_attach: bool = not att.is_empty()
	var is_claimed: bool = bool(entry.get("claimed", not has_attach))
	var is_unread: bool = (not bool(entry.get("read", false))) or (has_attach and not is_claimed)
	var is_selected: bool = (mid == _selected_mail_id)

	var bg: Color = Color("#FAF8F0") if (is_unread or is_selected) else Color("#EFE7DA")
	var bd: Color = Color("#7EA386") if is_selected else (Color("#8F7A60") if is_unread else Color("#D6D0C0"))

	var card := PanelContainer.new()
	card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.focus_mode = Control.FOCUS_ALL
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.custom_minimum_size = Vector2(0, 44 if _is_compact else 50)
	card.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(bg, bd, Color("#FFFFFF"), 4 if _is_compact else 5)
	)
	card.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_on_mail_row_clicked(mid)
		elif ev is InputEventKey and ev.pressed and not ev.echo:
			var kc: Key = (ev as InputEventKey).keycode
			if kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_SPACE:
				_on_mail_row_clicked(mid)
	)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)

	var slot_sz: int = 34 if _is_compact else 38
	var slot_box := PanelContainer.new()
	slot_box.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	slot_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot_box.custom_minimum_size = Vector2(slot_sz, slot_sz)
	slot_box.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#D6D0C0"), Color("#FFFDF8"), 3)
	)
	row.add_child(slot_box)

	if has_attach:
		var art := BackpackGridView.ItemArtPreview.new(Vector2(slot_sz - 6, slot_sz - 6))
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.set_item(att, baker)
		slot_box.add_child(art)
	else:
		# Centered fixed-size pixel icon with generous inner margin (eliminates 0px border touch!)
		var cen := CenterContainer.new()
		cen.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cen.size_flags_vertical = Control.SIZE_EXPAND_FILL
		slot_box.add_child(cen)

		var ic_r := TextureRect.new()
		ic_r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic_r.expand_mode = TextureRect.EXPAND_KEEP_SIZE
		ic_r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		var ic_px: int = 12 if _is_compact else 24
		var ic_name := "ticket" if kind == "postcard" else "chat"
		ic_r.custom_minimum_size = Vector2(ic_px, ic_px)
		ic_r.texture = UI.get_icon(ic_name, Color("#5E8266"), ic_px)
		cen.add_child(ic_r)

	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 2)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(tv)

	var t_lbl := UI.make_label(String(entry.get("title_zh", "岛上信件")), UI.COL_LIGHT_TEXT, 12)
	t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tv.add_child(t_lbl)

	var sub_h := HBoxContainer.new()
	sub_h.alignment = BoxContainer.ALIGNMENT_CENTER
	sub_h.add_theme_constant_override("separation", 4)
	sub_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(sub_h)

	var sub_ic_id: String = String(entry.get("icon_id", "heart" if kind == "parcel" else "chat"))
	var sub_ic := TextureRect.new()
	sub_ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sub_ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_ic.custom_minimum_size = Vector2(12, 12)
	sub_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sub_ic.texture = UI.get_icon(sub_ic_id, Color("#C87654") if sub_ic_id == "heart" else Color("#5E8266"), 12)
	sub_h.add_child(sub_ic)

	var sub_txt := ""
	if kind == "parcel":
		sub_txt = "随信小礼" if not is_claimed else "已收进背包"
	elif kind == "postcard":
		sub_txt = "附带茶礼" if (has_attach and not is_claimed) else "串门明信片"
	else:
		sub_txt = "附带小礼" if (has_attach and not is_claimed) else "来信"

	var sub_lbl := UI.make_label(sub_txt, Color("#8F5E1E") if (has_attach and not is_claimed) else UI.COL_LIGHT_DIM, 12)
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sub_h.add_child(sub_lbl)

	return card


func _on_mail_row_clicked(mail_id: String) -> void:
	_selected_mail_id = mail_id
	_status_msg = ""
	UI.play_sfx("tab", self)
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt != null and rt.mailbox != null:
		var e: Dictionary = rt.mailbox.get_entry(mail_id)
		if not e.is_empty() and not bool(e.get("read", false)):
			rt.mark_mailbox_read_op(mail_id)
	refresh()


func _on_claim_primary_pressed() -> void:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.mailbox == null or _selected_mail_id.is_empty():
		return
	# Strictly claims ONLY the currently selected entry (never falls back to batch-claiming unselected parcels)
	var sel: Dictionary = rt.mailbox.get_entry(_selected_mail_id)
	var sel_att: Dictionary = sel.get("attached_item_spec", {}) if sel.get("attached_item_spec", null) is Dictionary else {}
	if sel.is_empty() or sel_att.is_empty() or bool(sel.get("claimed", false)):
		return
	var one_res: Dictionary = rt.claim_mailbox_attachment_op(_selected_mail_id, "player")
	if bool(one_res.get("ok", false)):
		UI.play_sfx("success", self)
		_status_msg = "已收进小岛行囊"
		mail_claimed.emit(_selected_mail_id, one_res)
	else:
		UI.play_sfx("tab", self)
		if String(one_res.get("reason", "")) == "backpack_full":
			_status_msg = "口袋已满，请先腾出空位"
		else:
			_status_msg = String(one_res.get("reason_zh", "暂时无法领取"))
	refresh()


func _on_claim_all_pressed() -> void:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.mailbox == null:
		return
	var entries: Array[Dictionary] = rt.mailbox.list_entries(0, false)
	var unclaimed: Array[String] = []
	for e in entries:
		var att: Dictionary = e.get("attached_item_spec", {}) if e.get("attached_item_spec", null) is Dictionary else {}
		if not att.is_empty() and not bool(e.get("claimed", false)):
			unclaimed.append(String(e.get("mail_id", "")))
	if unclaimed.is_empty():
		return

	var claimed_cnt: int = 0
	var fail_reason: String = ""
	var fail_reason_zh: String = ""
	for mid in unclaimed:
		var res: Dictionary = rt.claim_mailbox_attachment_op(mid, "player")
		if bool(res.get("ok", false)):
			claimed_cnt += 1
			mail_claimed.emit(mid, res)
		else:
			fail_reason = String(res.get("reason", "claim_failed"))
			fail_reason_zh = String(res.get("reason_zh", "暂时无法领取"))
			break

	var remain_cnt: int = unclaimed.size() - claimed_cnt
	if claimed_cnt > 0 and remain_cnt == 0:
		UI.play_sfx("success", self)
		_status_msg = "已全部收进小岛行囊" if claimed_cnt >= 2 else "已收进小岛行囊"
	elif claimed_cnt > 0 and remain_cnt > 0:
		UI.play_sfx("tab", self)
		var why_s := "口袋满了" if fail_reason == "backpack_full" else fail_reason_zh
		_status_msg = "已收下 %d 件，余 %d 件留在信箱（%s）" % [claimed_cnt, remain_cnt, why_s]
	elif fail_reason == "backpack_full":
		UI.play_sfx("tab", self)
		_status_msg = "口袋已满，请先腾出空位"
	else:
		UI.play_sfx("tab", self)
		_status_msg = fail_reason_zh if not fail_reason_zh.is_empty() else "暂时无法领取"

	refresh()
