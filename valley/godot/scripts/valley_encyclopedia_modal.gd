extends PanelContainer
class_name ValleyEncyclopediaModal
## Mai Valley · Island-Wide Shared Fish Encyclopedia Modal
## Displays all fish species, discovery stats, first catcher, max length record (cm), and representative specimen.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

signal closed

var game: Control = null
var _progress_lbl: Label = null
var _grid: GridContainer = null


func _init() -> void:
	name = "ValleyEncyclopediaModal"
	visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 14, 12))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -290.0
	offset_right = 290.0
	offset_top = -196.0
	offset_bottom = 196.0
	pivot_offset = Vector2(290.0, 196.0)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 10)
	add_child(root_v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	root_v.add_child(head)

	var ic := TextureRect.new()
	ic.custom_minimum_size = Vector2(24, 24)
	ic.texture = UI.get_icon("fish", UI.COL_LIGHT_TEXT, 24)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(ic)

	var title := UI.make_label("全岛鱼类图鉴", UI.COL_LIGHT_TEXT, 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)

	_progress_lbl = UI.make_label("已收录 0 / 0", UI.COL_LIGHT_DIM, 12)
	head.add_child(_progress_lbl)

	var close_btn := UI.PocketKeyButton.new("close", "关闭图鉴", false, "normal", Vector2(68, 30), false, "关闭")
	close_btn.pressed.connect(func() -> void: closed.emit())
	head.add_child(close_btn)

	var lcd := UI.PocketLcdPanel.new(false, 10, 10, 10)
	lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(lcd)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lcd.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)


func setup(p_game: Control) -> void:
	game = p_game


func adapt_to_viewport(win_sz: Vector2) -> void:
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	var half_w: float = roundf(minf(290.0, maxf(218.0, win_sz.x * 0.45))) if compact else 290.0
	var half_h: float = roundf(minf(196.0, maxf(138.0, win_sz.y * 0.43))) if compact else 196.0
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)
	if _grid != null:
		_grid.columns = 1 if compact else 2


func refresh() -> void:
	if _grid == null:
		return
	for ch in _grid.get_children():
		_grid.remove_child(ch)
		ch.queue_free()

	var rt: ValleyGameplayRuntime = game.get("gameplay_runtime") as ValleyGameplayRuntime if game != null else null
	if rt == null or rt.fish_generator == null or rt.encyclopedia == null:
		_grid.add_child(UI.make_label("图鉴尚未整理完成", UI.COL_LIGHT_DIM, 12))
		return

	var all_sp: Array[Dictionary] = rt.fish_generator.list_species()
	var stats: Dictionary = rt.encyclopedia.get_completion_stats(all_sp.size())
	_progress_lbl.text = "已收录 %d / %d" % [int(stats.get("discovered", 0)), int(stats.get("total", all_sp.size()))]

	var hud = game.get("pocket_hud")
	for sp in all_sp:
		var sp_id: String = String(sp.get("species_id", sp.get("id", "")))
		var rec: Dictionary = rt.encyclopedia.get_entry(sp_id)
		var known: bool = not rec.is_empty()

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var fill_c: Color = Color("#FAF6EB") if known else Color("#ECE6D6")
		var edge_c: Color = Color("#7EA386") if known else UI.COL_LIGHT_LCD_RULE
		var sb: StyleBox = UI.make_pixel_tile_style(fill_c, edge_c, UI.COL_LIGHT_KEY_HI, 6)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		card.add_theme_stylebox_override("panel", sb)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		hbox.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(hbox)

		var fish_ic := TextureRect.new()
		fish_ic.custom_minimum_size = Vector2(24, 24)
		fish_ic.texture = UI.get_icon("fish", Color("#4D918C") if known else UI.COL_LIGHT_DIM, 24)
		fish_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hbox.add_child(fish_ic)

		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 2)
		hbox.add_child(col)

		var title_s: String = String(sp.get("name_zh", "未知鱼种")) if known else "未遇见"
		col.add_child(UI.make_label(title_s, UI.COL_LIGHT_TEXT if known else UI.COL_LIGHT_DIM, 12))

		if known:
			var max_cm: float = float(rec.get("max_length_mm", 0)) / 10.0
			var first_id: String = String(rec.get("first_catcher", ""))
			var catcher_zh: String = String(hud.call("_char_display_name", first_id)) if (hud != null and hud.has_method("_char_display_name") and not first_id.is_empty()) else first_id
			var sub_s: String = "最大 %.1f cm · 首钓 %s" % [max_cm, catcher_zh]
			col.add_child(UI.make_label(sub_s, UI.COL_LIGHT_DIM, 12))
		else:
			var water_zh: String = _water_label(sp.get("waters", []))
			col.add_child(UI.make_label("出没于%s" % water_zh, UI.COL_LIGHT_DIM, 12))

		_grid.add_child(card)


static func _water_label(waters: Variant) -> String:
	if waters is Array and not (waters as Array).is_empty():
		var w0: String = String((waters as Array)[0]).to_lower()
		match w0:
			"pond":
				return "池塘"
			"river":
				return "溪流"
			"waterfall":
				return "瀑布"
			"coast", "sea":
				return "海湾"
	return "岛上水域"
