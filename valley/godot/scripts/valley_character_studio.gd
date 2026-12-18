extends PanelContainer
## 捏人小屋。只保存草稿，确认后交给角色卡切换居民。

signal canceled
signal applied(recipe: Dictionary, display_name: String, make_copy: bool)
signal applied_cohab(recipe: Dictionary, display_name: String)

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Stride = preload("res://scripts/resident_stride.gd")
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Ink = preload("res://scripts/valley_character_ink.gd")
const Palette = preload("res://scripts/valley_character_palette.gd")
const Limbs = preload("res://scripts/valley_character_limbs.gd")
const ZOOM := 7
const HAIR_PARTS := ["hair", "bangs", "locks", "ears"]
const BODY_INK_SLOTS := ["", "eye", "front_hair", "back_hair"]
const SECTIONS := ["发型", "面容", "衣橱", "配饰", "手绘"]
const PAGES := [
	["hair_color", "tips", "dye", "ear_color"],
	["skin", "eye_shape", "eyes", "right_eye", "left_eye", "brows", "eye_gap", "eye_level", "face"],
	["outfit", "fabric", "trim", "bottom", "bottom_color", "shoes", "boots"],
	["hat", "hat_color", "glasses", "clip", "clip_color"],
	[],
]
const FIELDS := {"hat": "帽子", "hat_color": "帽色", "glasses": "眼镜", "hair": "后发", "brows": "眉形", "eye_gap": "眼距", "eye_level": "眼位", "bangs": "前发", "bottom": "下装", "bottom_color": "下装色", "locks": "发束", "hair_color": "发色", "clip": "发饰", "skin": "肤色",
	"eyes": "瞳色", "mouth": "嘴型", "face": "脸颊", "outfit": "套装", "fabric": "主色",
	"tips": "副发色", "dye": "染法", "eye_shape": "眼型", "right_eye": "右瞳", "left_eye": "左瞳", "trim": "辅色",
	"shoes": "鞋款", "boots": "鞋色", "ears": "耳角", "ear_color": "耳色", "clip_color": "饰色"}
const ANGLES := ["正面", "右前", "右侧", "背面", "左侧", "左前"]
const SUGGESTIONS := ["小满", "知夏", "阿栗", "薄荷", "小麦", "青禾", "南星", "柚子", "小桔", "云朵"]

var maker: Maker
var recipe: Dictionary
var original: Dictionary
var source_id := ""
var source_scene := ""
var editing := false
var original_name := ""
var pose := 0
var walking := false
var _direction := 0
var _time := 0.0
var _idle: Texture2D
var _blink: Texture2D
var _steps: Array[Texture2D] = []
var _previous: Array[Dictionary] = []
var choices := {}
var pages: Array[Control] = []
var tabs: Array[Button] = []
var pickers := {}
var _section := 0
var _future: Array[Dictionary] = []
var redo: UI.PocketKeyButton
var _color_start: Dictionary
var _palette_panel: Control
var palette: Palette
var _color_field := ""
var _brush: Button
var _brush_color := UI.COL_INK
var _brush_start: Color
var _hair_part := "hair"
var _hair_grids := {}
var _hair_tabs := {}
var _hair_rows := {}
var _field_grids := {}
var _icon_tints := {}
var _tools: Array[Button] = []
var _tool := 0
var _pixel_view: Control
var _drawing := false
var _stroke_start: Dictionary
var _last_point := Vector2i(-1, -1)
var _check_grid := true
var _mirror := false
var _copy_pose: UI.PocketKeyButton
var _pose_label: Label
var _views: Array[Button] = []
var _ink_status: Label
var _ink_slot := ""
var _ink_tabs := {}
var _ink_layer: Ink.Layer
var _lock_shape: UI.PocketKeyButton
var _shape_locked := true
var _clear: UI.PocketKeyButton
var _frame: Image
var preview: Control
var portrait: TextureRect
var angle: Label
var name_input: LineEdit
var message: Label
var confirm: UI.PocketKeyButton
var copy_button: UI.PocketKeyButton
var cohab_button: UI.PocketKeyButton
var undo: UI.PocketKeyButton
var walk: UI.PocketKeyButton
var sit: UI.PocketKeyButton
var _zoom: int = ZOOM
var _is_compact := false
var _root_col: VBoxContainer
var _top_row: HBoxContainer
var _title_icon: TextureRect
var _title_lbl: Label
var _btn_copy_code: UI.PocketKeyButton
var _btn_paste_code: UI.PocketKeyButton
var _btn_restore: UI.PocketKeyButton
var _btn_rand: UI.PocketKeyButton
var _btn_close: UI.PocketKeyButton
var _body_row: HBoxContainer
var _left_col: VBoxContainer
var _preview_ctrl_row: HBoxContainer
var _btn_turn_l: UI.PocketKeyButton
var _btn_turn_r: UI.PocketKeyButton
var _wardrobe_col: VBoxContainer
var _nav_row: HBoxContainer
var _page_scrolls: Array[ScrollContainer] = []
var _page_rows: Array[VBoxContainer] = []
var _field_labels: Array[Label] = []
var _footer_row: HBoxContainer
var _name_lbl: Label
var _btn_undress: UI.PocketKeyButton
var _btn_body_code: UI.PocketKeyButton
var _starter_only := false
var _unlocked_ids: Dictionary = {}
var _btn_ink_grid: UI.PocketKeyButton
var _btn_ink_mirror: UI.PocketKeyButton
var _ink_swatches: Array[Button] = []


func _ready() -> void:
	get_window().focus_exited.connect(_finish_stroke)


func adapt_to_viewport(win_sz: Vector2) -> void:
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	var max_hw: float = maxf(240.0, floorf((win_sz.x - 16.0) * 0.5))
	var max_hh: float = maxf(160.0, floorf((win_sz.y - 16.0) * 0.5))
	var half_w: float = minf(318.0 if compact else 504.0, max_hw)
	var half_h: float = minf(196.0 if compact else 340.0, max_hh)
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)
	_apply_layout_density(compact)


func _apply_layout_density(compact: bool) -> void:
	_is_compact = compact
	_zoom = 3 if compact else ZOOM
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 10 if compact else 14, 8 if compact else 18, 8 if compact else 15))
	if _root_col != null:
		_root_col.add_theme_constant_override("separation", 6 if compact else 12)
	if _top_row != null:
		_top_row.add_theme_constant_override("separation", 4 if compact else 8)
	if _title_icon != null:
		_title_icon.visible = not compact
	if _title_lbl != null:
		_title_lbl.text = "角色自定义"
		_title_lbl.add_theme_font_size_override("font_size", 12 if compact else 24)
	if _btn_copy_code != null:
		_btn_copy_code.visible = not compact
	if _btn_paste_code != null:
		_btn_paste_code.visible = not compact
	if _btn_restore != null:
		_btn_restore.visible = not compact
	if undo != null:
		undo.custom_minimum_size = Vector2(56, 24) if compact else Vector2(74, 32)
	if redo != null:
		redo.custom_minimum_size = Vector2(56, 24) if compact else Vector2(74, 32)
	if _btn_rand != null:
		_btn_rand.custom_minimum_size = Vector2(56, 24) if compact else Vector2(82, 32)
	if _btn_close != null:
		_btn_close.custom_minimum_size = Vector2(26, 24) if compact else Vector2(34, 32)
	if _body_row != null:
		_body_row.add_theme_constant_override("separation", 8 if compact else 20)
	if _left_col != null:
		_left_col.custom_minimum_size.x = 148 if compact else 368
		_left_col.add_theme_constant_override("separation", 4 if compact else 10)
	if preview != null:
		preview.custom_minimum_size = Vector2(134, 152) if compact else Vector2(348, 392)
		preview.queue_redraw()
	if _preview_ctrl_row != null:
		_preview_ctrl_row.add_theme_constant_override("separation", 2 if compact else 8)
	if _btn_turn_l != null:
		_btn_turn_l.custom_minimum_size = Vector2(22, 26) if compact else Vector2(36, 40)
	if _btn_turn_r != null:
		_btn_turn_r.custom_minimum_size = Vector2(22, 26) if compact else Vector2(36, 40)
	if angle != null:
		angle.custom_minimum_size.y = 26 if compact else 40
	if walk != null:
		walk.custom_minimum_size = Vector2(32, 26) if compact else Vector2(82, 40)
		walk.display_label = ("停" if walking else "走") if compact else ("停下" if walking else "走走")
		walk.queue_redraw()
	if sit != null:
		sit.icon_name = "" if compact else "seat"
		sit.custom_minimum_size = Vector2(32, 26) if compact else Vector2(88, 40)
		sit.display_label = ("起" if pose == 6 else "坐") if compact else ("站起" if pose == 6 else "坐下")
		sit.queue_redraw()
	if _wardrobe_col != null:
		_wardrobe_col.add_theme_constant_override("separation", 4 if compact else 10)
	if _nav_row != null:
		_nav_row.add_theme_constant_override("separation", 3 if compact else 6)
	for tb in tabs:
		tb.custom_minimum_size = Vector2(44, 26) if compact else Vector2(80, 44)
	for pg in pages:
		if pg is PanelContainer:
			(pg as PanelContainer).add_theme_stylebox_override("panel", UI.make_lcd_style(false, 8 if compact else 10, 8 if compact else 16, 8 if compact else 16))
	for si_p in range(_page_scrolls.size()):
		var sc_p: ScrollContainer = _page_scrolls[si_p]
		sc_p.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	for pi_r in range(_page_rows.size()):
		_page_rows[pi_r].add_theme_constant_override("separation", (3 if pi_r == 4 else 4) if compact else (6 if pi_r in [0, 1] else (8 if pi_r == 2 else 12)))
	for fg_key in _field_grids:
		var fg: GridContainer = _field_grids[fg_key]
		fg.columns = 3 if compact else (4 if fg_key == "eye_shape" else 5)
		fg.add_theme_constant_override("h_separation", 4 if compact else 5)
		fg.add_theme_constant_override("v_separation", 4 if compact else 5)
	for field in HAIR_PARTS:
		if _hair_grids.has(field):
			var g: GridContainer = _hair_grids[field]
			g.columns = 2 if field == "ears" else (4 if compact else 6)
			g.add_theme_constant_override("h_separation", 4 if compact else 6)
			g.add_theme_constant_override("v_separation", 4 if compact else 5)
		if _hair_tabs.has(field):
			(_hair_tabs[field] as Button).custom_minimum_size = Vector2(54, 24) if compact else Vector2(27, 32)
		if choices.has(field):
			for tile in choices[field]:
				(tile as Button).custom_minimum_size = Vector2(68, 66) if compact else Vector2(78, 82)
	for fl in _field_labels:
		fl.custom_minimum_size.x = 34 if compact else 50
	for field in choices:
		if field in HAIR_PARTS:
			continue
		for b_raw in choices[field]:
			var b: Button = b_raw
			if field in Maker.COLOR_FIELDS:
				b.custom_minimum_size = Vector2(18, 22) if compact else Vector2(32, 34)
				b.queue_redraw()
			elif field in ["outfit", "shoes", "hat", "clip", "glasses", "eye_shape"]:
				var tall_h := 66 if field in ["outfit", "hat"] else (74 if field not in ["glasses", "shoes", "eye_shape"] else 52)
				b.custom_minimum_size = Vector2(64, 52 if field not in ["glasses", "shoes", "eye_shape"] else 44) if compact else Vector2(76, tall_h)
			else:
				b.custom_minimum_size = Vector2(22, 26) if compact else Vector2(27, 34)
	for field in pickers:
		var pk: Button = pickers[field]
		pk.custom_minimum_size = Vector2(54, 24) if compact else Vector2(82, 34)
		for st_pk in ["normal", "pressed", "hover", "hover_pressed"]:
			pk.get_theme_stylebox(st_pk).content_margin_left = 6 if compact else 10
			pk.get_theme_stylebox(st_pk).content_margin_right = 6 if compact else 8
		pk.add_theme_constant_override("h_separation", 4 if compact else 8)
		if not recipe.is_empty() and recipe.get(field) is String:
			_set_picker_sample(pk, Maker.swatch(recipe, field))
		else:
			pk.icon = UI.get_icon("palette", UI.COL_INK, 12 if compact else 24)
	if _brush != null:
		_brush.custom_minimum_size = Vector2(54, 24) if compact else Vector2(84, 38)
		for st_b in ["normal", "pressed", "hover", "hover_pressed"]:
			_brush.get_theme_stylebox(st_b).content_margin_left = 6 if compact else 10
			_brush.get_theme_stylebox(st_b).content_margin_right = 6 if compact else 8
		_brush.add_theme_constant_override("h_separation", 4 if compact else 8)
		_set_picker_sample(_brush, _brush_color)
	for sw_btn in _ink_swatches:
		sw_btn.custom_minimum_size = Vector2(18, 22) if compact else Vector2(30, 32)
		sw_btn.queue_redraw()
	if _lock_shape != null:
		_lock_shape.custom_minimum_size = Vector2(66, 22) if compact else Vector2(98, 32)
	if _btn_ink_grid != null:
		_btn_ink_grid.custom_minimum_size = Vector2(46, 22) if compact else Vector2(72, 32)
	if _btn_ink_mirror != null:
		_btn_ink_mirror.custom_minimum_size = Vector2(54, 22) if compact else Vector2(82, 32)
	for t_btn in _tools:
		(t_btn as Control).custom_minimum_size = Vector2(40, 22) if compact else Vector2(64, 32)
	for ik in _ink_tabs:
		(_ink_tabs[ik] as Control).custom_minimum_size = Vector2(34, 22) if compact else Vector2(54 if ik in BODY_INK_SLOTS else 46, 32)
	for vw in _views:
		(vw as Control).custom_minimum_size = Vector2(34, 40) if compact else Vector2(55, 64)
	if _copy_pose != null:
		_copy_pose.custom_minimum_size = Vector2(76, 24) if compact else Vector2(142, 32)
	if _clear != null:
		_clear.custom_minimum_size = Vector2(64, 24) if compact else Vector2(142, 32)
	if _btn_undress != null:
		_btn_undress.custom_minimum_size = Vector2(96, 26) if compact else Vector2(196, 32)
	if _btn_body_code != null:
		_btn_body_code.custom_minimum_size = Vector2(78, 26) if compact else Vector2(134, 32)
	if _footer_row != null:
		_footer_row.add_theme_constant_override("separation", 6 if compact else 10)
	if _name_lbl != null:
		_name_lbl.visible = not compact
	if name_input != null:
		name_input.custom_minimum_size = Vector2(104, 28) if compact else Vector2(252, 36)
	if copy_button != null:
		copy_button.custom_minimum_size = Vector2(78, 28) if compact else Vector2(120, 32)
	if cohab_button != null:
		cohab_button.custom_minimum_size = Vector2(92, 28) if compact else Vector2(124, 32)
	if confirm != null:
		confirm.custom_minimum_size = Vector2(90, 28) if compact else Vector2(168, 40)
	_place_portrait()
	if _pixel_view != null:
		_pixel_view.queue_redraw()


func _init() -> void:
	name = "CharacterStudio"
	visible = false
	clip_contents = true
	set_process(false)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = UI.get_root_theme()
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 22, 18))
	set_anchors_preset(Control.PRESET_CENTER)
	offset_left = -516
	offset_right = 516
	offset_top = -346
	offset_bottom = 346
	pivot_offset = Vector2(516, 346)
	visibility_changed.connect(func() -> void:
		set_process(is_visible_in_tree())
		if not is_visible_in_tree():
			_finish_stroke()
	)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	add_child(column)
	_root_col = column
	var top := _row(column, 8)
	_top_row = top
	var icon := TextureRect.new()
	icon.texture = UI.get_icon("leaf", Color("528062"), 24)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	top.add_child(icon)
	_title_icon = icon
	var title := UI.make_label("角色自定义", UI.COL_LIGHT_TEXT, 24)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_title_lbl = title
	_btn_copy_code = _key(top, "copy", "复制造型码", 126, _copy_code)
	_btn_paste_code = _key(top, "folder", "导入造型码", 126, _paste_code)
	undo = _key(top, "undo", "撤销", 74, _undo)
	redo = _key(top, "redo", "重做", 74, _redo)
	_btn_restore = _key(top, "", "还原", 66, _restore)
	_btn_rand = _key(top, "dice", "随机", 82, _randomize)
	_btn_close = _key(top, "close", "", 34, canceled.emit)
	_btn_close.tooltip_text = ""
	var body := _row(column, 20)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_row = body
	_build_preview(body)
	var wardrobe := VBoxContainer.new()
	wardrobe.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wardrobe.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wardrobe.add_theme_constant_override("separation", 10)
	body.add_child(wardrobe)
	_wardrobe_col = wardrobe
	var nav := _row(wardrobe, 6)
	_nav_row = nav
	for i in SECTIONS.size():
		var icon_name: String = ["leaf", "users", "hanger", "sparkle", "palette"][i]
		var button := _key(nav, icon_name, SECTIONS[i], 80, _select_page.bind(i))
		button.custom_minimum_size.y = 44
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.append(button)
		var panel := UI.PocketLcdPanel.new(false, 10, 14, 14)
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.clip_contents = true
		wardrobe.add_child(panel)
		pages.append(panel)
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		panel.add_child(scroll)
		_page_scrolls.append(scroll)
		var rows := VBoxContainer.new()
		rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
		rows.add_theme_constant_override("separation", 6 if i in [0, 1] else (8 if i == 2 else 12))
		scroll.add_child(rows)
		_page_rows.append(rows)
		if i == 0:
			_build_hair(rows)
		for field in PAGES[i]:
			var row := _build_field(rows, field)
			if i == 0:
				_hair_rows[field] = row
		if i == 4:
			_build_ink_tools(rows)
		if i == 2:
			var actions := _row(rows, 8)
			_btn_undress = _key(actions, "hanger", "还原穿搭", 196, _unequip_all)
			_btn_undress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_btn_body_code = _key(actions, "copy", "复制本体码", 134, _copy_code.bind(true))
			_btn_body_code.tooltip_text = ""
	_palette_panel = UI.PocketLcdPanel.new(false, 10, 18, 18)
	_palette_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_palette_panel.clip_contents = true
	wardrobe.add_child(_palette_panel)
	var pal_scroll := ScrollContainer.new()
	pal_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pal_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pal_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_palette_panel.add_child(pal_scroll)
	palette = Palette.new()
	palette.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	palette.previewed.connect(_preview_color)
	palette.finished.connect(_finish_color)
	pal_scroll.add_child(palette)
	_palette_panel.hide()
	_select_hair("hair")
	_select_page(0)
	_build_footer(column)


func _row(parent: Control, spacing: int) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", spacing)
	parent.add_child(box)
	return box


func _key(parent: Control, icon: String, text: String, width: int, action: Callable) -> UI.PocketKeyButton:
	var key := UI.PocketKeyButton.new(icon, text, false, "normal", Vector2(width, 32), text.is_empty(), text)
	key.pressed.connect(action)
	parent.add_child(key)
	return key


func _build_preview(parent: Control) -> void:
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.custom_minimum_size.x = 368
	parent.add_child(left)
	_left_col = left
	var frame := UI.PocketLcdPanel.new(false, 10, 6, 6)
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.clip_contents = true
	left.add_child(frame)
	preview = Control.new()
	preview.custom_minimum_size = Vector2(348, 392)
	preview.clip_contents = true
	preview.draw.connect(_draw_meadow)
	frame.add_child(preview)
	portrait = TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_SCALE
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.add_child(portrait)
	_pixel_view = Control.new()
	_pixel_view.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_pixel_view.draw.connect(_draw_grid)
	_pixel_view.gui_input.connect(_paint_input)
	preview.add_child(_pixel_view)
	preview.resized.connect(_place_portrait)
	var controls := _row(left, 8)
	_preview_ctrl_row = controls
	_btn_turn_l = _key(controls, "chevron_left", "", 36, _turn.bind(-1))
	_btn_turn_l.tooltip_text = ""
	angle = UI.make_label("正面", UI.COL_LIGHT_TEXT, 12)
	angle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	angle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	angle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(angle)
	_btn_turn_r = _key(controls, "chevron_right", "", 36, _turn.bind(1))
	_btn_turn_r.tooltip_text = ""
	walk = _key(controls, "", "走走", 82, _walk)
	sit = _key(controls, "seat", "坐下", 88, _sit)
	for button in controls.get_children():
		button.custom_minimum_size.y = 40


func _draw_meadow() -> void:
	var z: int = maxi(2, _zoom)
	var w := ceili(preview.size.x / float(z))
	var ground := floori(preview.size.y / float(z)) - 9
	preview.draw_rect(Rect2(Vector2.ZERO, preview.size), Color("f9e8c9"))
	for band in [0,1,2,3]:
		preview.draw_rect(Rect2(0, 0, preview.size.x, (ground - 14 - band * 7) * z), Color(["f8ebd3", "f3ecd8", "e7ebd9", "dae9de"][band]))
	for cloud in [Vector3i(2, 8, 12), Vector3i(w-15, 13, 11), Vector3i(5, 24, 6), Vector3i(w-10, 28, 8)]:
		for line in 3:
			var width: int = cloud.z - 3 * line
			if width > 0:
				preview.draw_rect(Rect2((cloud.x + line) * z, (cloud.y-line) * z, width * z, z), Color("fff9e6"))
	for x in w:
		var hill := ground - 14 + roundi(sin(x * 0.14 - 1.2) * 5.0)
		var ridge := ground - 8 + roundi(sin(x * 0.22 + 0.8) * 3.0)
		var grass := ground - 2 + roundi(sin(x * 0.23))
		var width := minf(float(z), preview.size.x - x * z)
		for edge in [[hill, "dadcb5"], [ridge, "bdce9f"], [grass, "d5d99c"], [grass + 3, "c2cd8e"]]:
			preview.draw_rect(Rect2(x * z, edge[0] * z, width, preview.size.y - edge[0] * z), Color(edge[1]))
	for p in [Vector2i(2,-3), Vector2i(7,2), Vector2i(12,6), Vector2i(w-13,4), Vector2i(w-8,-3), Vector2i(w-5,1)]:
		var pos := Vector2(p.x, ground + p.y) * float(z)
		preview.draw_rect(Rect2(pos, Vector2(z, z*2)), Color("8ca269"))
		preview.draw_rect(Rect2(pos + Vector2(z, z), Vector2(z,z)), Color("8ca269"))
		preview.draw_rect(Rect2(pos - Vector2(0, z), Vector2(z,z)), Color("fff9dc") if p.x%2 else Color("f2a886"))
	var cx := roundi(preview.size.x * 0.5)
	for i in 5:
		var half := (11 - absi(2-i)*2) * z
		preview.draw_rect(Rect2(cx - half, (ground+i) * z, half*2, z), Color("9eab70"))


func _place_portrait() -> void:
	if portrait == null or portrait.texture == null or preview == null:
		return
	var z: float = float(maxi(2, _zoom))
	portrait.size = portrait.texture.get_size() * z
	var ground_y: float = (floorf(preview.size.y / z) - (5.0 if _is_compact else 7.0)) * z
	portrait.position = Vector2(roundf((preview.size.x - portrait.size.x) * 0.5), maxf(2.0, ground_y - portrait.size.y))
	_pixel_view.position = portrait.position
	_pixel_view.size = portrait.size


func _option_button() -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(27, 34)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.toggle_mode = true
	button.add_theme_stylebox_override("normal", UI.make_pixel_tile_style(UI.COL_LIGHT_KEY, UI.COL_LIGHT_LCD_RULE, UI.COL_LIGHT_KEY_HI, 2))
	button.add_theme_stylebox_override("hover", UI.make_pixel_tile_style(UI.COL_LIGHT_KEY_HOVER, UI.COL_LIGHT_DIM, UI.COL_LIGHT_KEY_HI, 2))
	var chosen := UI.make_pixel_tile_style(Color("#d7ebce"), Color("#4e7859"), Color("#fbfff3"), 2)
	button.add_theme_stylebox_override("pressed", chosen)
	button.add_theme_stylebox_override("hover_pressed", chosen)
	for attr in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(attr, UI.COL_LIGHT_TEXT)
	return button


func _set_tile_label(button: Button, caption: String) -> void:
	# 缩略图高度不同，统一预留文字基线并加左右 3px 安全边距与裁剪保护，防止文字穿出卡片边框。
	button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	button.clip_contents = true
	button.text = ""
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for state in ["normal", "pressed", "hover", "hover_pressed"]:
		button.get_theme_stylebox(state).content_margin_bottom = 18
	var label := UI.make_label(caption, UI.COL_LIGHT_TEXT, 12)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_left = 3
	label.offset_right = -3
	label.offset_top = -18
	label.offset_bottom = -3


func _build_hair(rows: VBoxContainer) -> void:
	var nav := _row(rows, 6)
	for field in HAIR_PARTS:
		var button := _option_button()
		button.text = FIELDS[field]
		button.custom_minimum_size.y = 32
		button.pressed.connect(_select_hair.bind(field))
		_hair_tabs[field] = button
		nav.add_child(button)
		var grid := GridContainer.new()
		grid.columns = 2 if field == "ears" else 6
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 5)
		grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
		rows.add_child(grid)
		_hair_grids[field] = grid
		choices[field] = []
		for i in Maker.OPTIONS[field].size():
			var tile := _option_button()
			tile.custom_minimum_size = Vector2(78, 82)
			tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_set_tile_label(tile, Maker.OPTIONS[field][i])
			tile.pressed.connect(_choose.bind(field, i))
			choices[field].append(tile)
			grid.add_child(tile)
	var rule := ColorRect.new()
	rule.color = UI.COL_LIGHT_LCD_RULE
	rule.custom_minimum_size.y = 2
	rows.add_child(rule)


func _select_hair(field: String) -> void:
	_hair_part = field
	for key in HAIR_PARTS:
		_hair_grids[key].visible = key == field
		_hair_tabs[key].set_pressed_no_signal(key == field)
	for key in _hair_rows:
		_hair_rows[key].visible = key == "hair_color" or (key == "ear_color") == (field == "ears")
	if maker != null and not recipe.is_empty():
		_refresh_icons()


func _refresh_icons() -> void:
	for field in [_hair_part, "eye_shape", "outfit", "shoes", "hat", "clip", "glasses"]:
		var tint: Variant = [recipe.eyes, recipe.get("right_eye", 0), recipe.left_eye] if field == "eye_shape" else (recipe.hair_color if field in HAIR_PARTS else 0)
		if field == "ears" and recipe.ear_color:
			tint = recipe.ear_color
		var rear: bool = field == "hair" and pose == 3
		var variant_key := [tint, recipe.tips, recipe.dye] if rear else [tint]
		if _icon_tints.get(field) == variant_key:
			continue
		_icon_tints[field] = variant_key
		for i in choices[field].size():
			var key: Button = choices[field][i]
			if i == 0 and field in ["locks", "ears", "hat", "clip", "glasses"]:
				key.icon = UI.get_icon("close", UI.COL_LIGHT_DIM, 24)
			elif rear:
				key.icon = maker.back_hair_thumbnail(i, recipe)
			else:
				key.icon = maker.thumbnail(field, i, tint)


func _build_field(rows: VBoxContainer, field: String) -> HBoxContainer:
	var row := _row(rows, 6)
	if field not in PAGES[0]:
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var label := UI.make_label(FIELDS[field], UI.COL_LIGHT_TEXT, 12)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size.x = 54
	row.add_child(label)
	_field_labels.append(label)
	var options: Array = Maker.OPTIONS[field]
	choices[field] = []
	var slot_host: Control = row
	if field not in Maker.COLOR_FIELDS and (options.size() > 8 or (field in ["outfit", "shoes", "hat", "clip", "glasses", "eye_shape"] and options.size() > 3)):
		var grid := GridContainer.new()
		grid.columns = 3 if _is_compact else (4 if field == "eye_shape" else 5)
		grid.add_theme_constant_override("h_separation", 5)
		grid.add_theme_constant_override("v_separation", 5)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_child(grid)
		_field_grids[field] = grid
		slot_host = grid
	for i in options.size():
		var button := _option_button()
		button.name = "%s_%d" % [field, i]
		button.tooltip_text = options[i]
		if field in Maker.COLOR_FIELDS:
			button.custom_minimum_size = Vector2(32, 34)
			button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			for state in ["normal", "pressed", "hover", "hover_pressed"]:
				button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
			if i == 0:
				button.tooltip_text = {"right_eye": "跟随瞳色", "left_eye": "跟随瞳色", "tips": "单色", "ear_color": "跟随发色"}.get(field, "原色")
			button.draw.connect(_draw_field_color.bind(button, field, i))
		else:
			button.text = options[i]
			button.custom_minimum_size.y = 34
			if field in ["outfit", "shoes", "hat", "clip", "glasses", "eye_shape"]:
				button.custom_minimum_size.y = 66 if field in ["outfit", "hat"] else (74 if field not in ["glasses", "shoes", "eye_shape"] else 52)
				_set_tile_label(button, options[i])
		button.pressed.connect(_choose.bind(field, i))
		choices[field].append(button)
		slot_host.add_child(button)
	if field in Maker.COLOR_FIELDS:
		pickers[field] = _make_picker(row, field)
	return row


func _make_picker(parent: Control, field: String) -> Button:
	var picker := _option_button()
	picker.toggle_mode = false
	picker.custom_minimum_size = Vector2(84, 38)
	picker.size_flags_horizontal = Control.SIZE_SHRINK_END
	picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picker.text = "调色"
	picker.icon = UI.get_icon("palette", UI.COL_INK, 24)
	picker.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	picker.alignment = HORIZONTAL_ALIGNMENT_CENTER
	for state in ["normal", "pressed", "hover", "hover_pressed"]:
		picker.get_theme_stylebox(state).content_margin_left = 10
		picker.get_theme_stylebox(state).content_margin_right = 8
	picker.add_theme_constant_override("h_separation", 8)
	picker.pressed.connect(_open_picker.bind(field))
	parent.add_child(picker)
	return picker


func _open_picker(field: String) -> void:
	_finish_stroke()
	_color_start = recipe
	_color_field = field
	_brush_start = _brush_color
	var brush := field == "brush"
	palette.begin("画笔" if brush else FIELDS[field], _brush_color if brush else Maker.swatch(recipe, field))
	pages[_section].hide()
	_palette_panel.show()
	_pixel_view.hide()


func dismiss_picker() -> bool:
	if not _palette_panel.visible:
		return false
	_finish_color(true)
	return true


func _preview_color(color: Color) -> void:
	if _color_field == "brush":
		_brush_color = color
	else:
		recipe = _change_field(_color_field, color.to_html(false))
		_sync_wardrobe_visibility()
	_refresh_preview()


func _finish_color(keep: bool) -> void:
	if not _palette_panel.visible:
		return
	_palette_panel.hide()
	pages[_section].show()
	if not keep:
		recipe = _color_start
		_brush_color = _brush_start
	elif recipe != _color_start or _brush_color != _brush_start:
		palette.remember()
		if _color_field == "brush":
			_pick_color(_brush_color)
		else:
			_remember(_color_start)
	_color_field = ""
	_color_start = {}
	_set_recipe(recipe, false)


func _select_page(i: int) -> void:
	dismiss_picker()
	_finish_stroke()
	_section = i
	for j in SECTIONS.size():
		pages[j].visible = j == i
		tabs[j].set_active_mint(j == i)
	_pixel_view.visible = i == 4
	if i == 4:
		walking = false
	if maker != null and not recipe.is_empty():
		_sync_wardrobe_visibility()
		_refresh_preview()


func show_wardrobe() -> void:
	_select_page(SECTIONS.find("衣橱"))


func _copy_code(body_only: bool = false) -> void:
	dismiss_picker()
	var code := Ink.to_code(Wardrobe.share(recipe, body_only))
	DisplayServer.clipboard_set(code)
	message.text = "已复制"


func _paste_code() -> void:
	_import_code(DisplayServer.clipboard_get())


func _import_code(text: String) -> void:
	dismiss_picker()
	var imported: Variant = Ink.decode(text.strip_edges())
	var next := Maker.read_spec(imported) if imported is Dictionary else {}
	if next.is_empty():
		message.text = "造型码无效"
		return
	var body_only: bool = not imported.has("wardrobe")
	_set_recipe(Wardrobe.try_on(recipe, next, body_only))
	message.text = "已导入"


func _draw_field_color(key: Button, field: String, i: int) -> void:
	if recipe.is_empty():
		return
	if i == 0 and field in ["right_eye", "left_eye", "tips", "ear_color"]:
		_draw_swatch(key, UI.COL_LIGHT_KEY, "undo")
	else:
		var draft := recipe.duplicate()
		draft[field] = i
		_draw_swatch(key, Maker.swatch(draft, field))


func _draw_swatch(key: Button, color: Color, symbol: String = "") -> void:
	var pos := (key.size * 0.5).floor()
	var selected := key.button_pressed
	var compact_sw: bool = key.size.x < 28.0 or key.size.y < 28.0
	if compact_sw:
		if selected or key.is_hovered():
			var edge := Color("477553") if selected else UI.COL_LIGHT_DIM
			key.draw_rect(Rect2(pos - Vector2(10, 11), Vector2(20, 22)), edge)
			key.draw_rect(Rect2(pos - Vector2(11, 10), Vector2(22, 20)), edge)
			key.draw_rect(Rect2(pos - Vector2(9, 9), Vector2(18, 18)), UI.COL_LIGHT_LCD)
		key.draw_rect(Rect2(pos - Vector2(7, 8), Vector2(14, 16)), color)
		key.draw_rect(Rect2(pos - Vector2(8, 7), Vector2(16, 14)), color)
		key.draw_rect(Rect2(pos + Vector2(-7, 5), Vector2(14, 3)), color.darkened(0.13))
		if selected or not symbol.is_empty():
			var ink := UI.COL_INK if color.get_luminance() > 0.38 else UI.COL_LIGHT_KEY_HOVER
			key.draw_texture(UI.get_icon(symbol if symbol else "check", ink, 12), pos - Vector2(6, 6))
		return
	if selected or key.is_hovered():
		var edge := Color("477553") if selected else UI.COL_LIGHT_DIM
		key.draw_rect(Rect2(pos-Vector2(16,18), Vector2(32,36)), edge)
		key.draw_rect(Rect2(pos-Vector2(18,16), Vector2(36,32)), edge)
		key.draw_rect(Rect2(pos-Vector2(16,16), Vector2(32,32)), UI.COL_LIGHT_LCD)
	key.draw_rect(Rect2(pos-Vector2(12,14), Vector2(24,28)), color)
	key.draw_rect(Rect2(pos-Vector2(14,12), Vector2(28,24)), color)
	key.draw_rect(Rect2(pos+Vector2(-12,10), Vector2(24,4)), color.darkened(0.13))
	if selected or not symbol.is_empty():
		var ink := UI.COL_INK if color.get_luminance() > 0.38 else UI.COL_LIGHT_KEY_HOVER
		key.draw_texture(UI.get_icon(symbol if symbol else "check", ink, 12), pos-Vector2(6,7))


func _build_footer(parent: Control) -> void:
	var footer := _row(parent, 12)
	_footer_row = footer
	_name_lbl = UI.make_label("名字", UI.COL_LIGHT_TEXT, 12)
	_name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	footer.add_child(_name_lbl)
	name_input = LineEdit.new()
	name_input.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	name_input.max_length = 10
	name_input.custom_minimum_size = Vector2(252, 36)
	name_input.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_input.placeholder_text = "名字"
	name_input.add_theme_stylebox_override("normal", UI.make_pixel_tile_style(UI.COL_LIGHT_LCD, Color("#8E8371"), UI.COL_LIGHT_LCD_SHADOW, 4))
	name_input.add_theme_stylebox_override("focus", UI.make_pixel_tile_style(UI.COL_LIGHT_LCD, Color("#4E7859"), UI.COL_LIGHT_LCD_SHADOW, 4))
	name_input.add_theme_color_override("font_color", UI.COL_LIGHT_TEXT)
	name_input.add_theme_color_override("font_placeholder_color", UI.COL_LIGHT_DIM)
	name_input.add_theme_color_override("caret_color", UI.COL_INK)
	name_input.add_theme_color_override("selection_color", UI.COL_MINT)
	name_input.add_theme_color_override("font_selected_color", UI.COL_INK)
	name_input.add_theme_font_size_override("font_size", 12)
	name_input.text_submitted.connect(func(_text: String) -> void: name_input.release_focus())
	footer.add_child(name_input)
	message = UI.make_label("", Color("#984031"))
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message.clip_text = true
	message.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	footer.add_child(message)
	cohab_button = _key(footer, "users", "创建并同住", 124, _submit_cohab)
	copy_button = _key(footer, "copy", "另存并切换", 120, _submit.bind(true))
	confirm = _key(footer, "check", "创建并切换", 168, _submit.bind(false))
	confirm.tone = "coral"
	confirm.custom_minimum_size.y = 40


func set_wardrobe_access(starter_only: bool, unlocked_ids: Dictionary = {}) -> void:
	_starter_only = starter_only
	_unlocked_ids = unlocked_ids.duplicate(true)
	_sync_wardrobe_visibility()


func _sync_wardrobe_visibility() -> void:
	if _hair_tabs.has("ears"):
		(_hair_tabs["ears"] as Control).visible = not _starter_only or (not recipe.is_empty() and int(recipe.get("ears", 0)) != 0)
		if _starter_only and _hair_part == "ears" and (recipe.is_empty() or int(recipe.get("ears", 0)) == 0):
			_select_hair("hair")
	for slot in Wardrobe.SLOTS:
		if not choices.has(slot):
			continue
		var ids: Array = Wardrobe.SLOTS[slot]
		var cur_idx: int = int(recipe.get(slot, 0)) if not recipe.is_empty() else 0
		for i in range(mini(ids.size(), (choices[slot] as Array).size())):
			var id_s: String = String(ids[i])
			var norm_id := Wardrobe.BASE if (slot == "outfit" and id_s.is_empty()) else (Wardrobe.BASE_SHOES if (slot == "shoes" and id_s.is_empty()) else id_s)
			var allow := (not _starter_only) or Wardrobe.is_starter_item(slot, id_s) or _unlocked_ids.has(id_s) or _unlocked_ids.has(norm_id) or (i == cur_idx)
			((choices[slot] as Array)[i] as Control).visible = allow


func begin(reg: ValleyCharacterRegistry, cid: String, scene_path: String) -> void:
	maker = reg.character_maker()
	source_id = cid
	source_scene = scene_path
	var record := reg.get_character_record(cid, false)
	var spec: Dictionary = record.get("spec", {})
	original = Maker.read_spec(spec)
	editing = record.get("source") == "user" and cid.begins_with("oc_") and not original.is_empty()
	if not editing:
		original = Maker.new_recipe()
	set_wardrobe_access(false)
	original_name = spec.name if editing else SUGGESTIONS.pick_random()
	copy_button.visible = editing
	cohab_button.visible = not editing
	confirm.display_label = "应用造型" if editing else "创建并切换"
	confirm.queue_redraw()
	_direction = 0
	pose = 0
	walking = false
	_section = 0
	_ink_slot = ""
	_shape_locked = true
	_lock_shape.set_active_mint(true)
	_reset()
	_select_hair("hair")
	_select_tool(0)
	_select_page(0)


func begin_isle_player(p_maker: Maker, initial_recipe: Dictionary, p_display_name: String, p_starter_only: bool = true, p_unlocked_ids: Dictionary = {}) -> void:
	maker = p_maker if p_maker != null else Maker.new()
	source_id = "isle_player_live"
	source_scene = "isle"
	var parsed_r := Maker.read_recipe(initial_recipe) if not initial_recipe.is_empty() else {}
	original = parsed_r if not parsed_r.is_empty() else Maker.new_recipe()
	editing = true
	var clean_nm := p_display_name.strip_edges()
	original_name = clean_nm if not clean_nm.is_empty() else "麦麦"
	copy_button.visible = false
	cohab_button.visible = false
	confirm.display_label = "保存形象"
	confirm.queue_redraw()
	_direction = 0
	pose = 0
	walking = false
	_section = 0
	_ink_slot = ""
	_shape_locked = true
	_lock_shape.set_active_mint(true)
	_starter_only = p_starter_only
	_unlocked_ids = p_unlocked_ids.duplicate(true)
	_reset()
	_sync_wardrobe_visibility()
	_select_hair("hair")
	_select_tool(0)
	_select_page(0)
	show()


func _reset() -> void:
	_drawing = false
	_previous.clear()
	_future.clear()
	_color_start = {}
	name_input.text = original_name
	_set_recipe(original.duplicate(), false)


func _restore() -> void:
	dismiss_picker()
	_set_recipe(original.duplicate())


func _remember(previous: Dictionary) -> void:
	_previous.append(previous)
	if _previous.size() > 48:
		_previous.pop_front()
	_future.clear()
	undo.disabled = false
	redo.disabled = true


func _set_recipe(next: Dictionary, remember: bool = true) -> void:
	_finish_stroke()
	if remember and recipe != next:
		_remember(recipe)
	recipe = next
	undo.disabled = _previous.is_empty()
	redo.disabled = _future.is_empty()
	message.text = ""
	for field in choices:
		for i in choices[field].size():
			var button: Button = choices[field][i]
			var selected: bool = not recipe[field] is String and recipe[field] == i
			if field == "dye" and not recipe.tips:
				selected = false
			button.set_pressed_no_signal(selected)
			if field in pickers and i == 0:
				button.queue_redraw()
		if field in pickers:
			var picker: Button = pickers[field]
			if recipe[field] is String:
				_set_picker_sample(picker, Maker.swatch(recipe, field))
			else:
				picker.icon = UI.get_icon("palette", UI.COL_INK, 12 if _is_compact else 24)
	_sync_wardrobe_visibility()
	_refresh_preview()


func _set_picker_sample(button: Button, tint: Color) -> void:
	if _is_compact:
		var image_s := Image.create(12, 12, false, Image.FORMAT_RGBA8)
		image_s.fill_rect(Rect2i(1, 0, 10, 12), tint)
		image_s.fill_rect(Rect2i(0, 1, 12, 10), tint)
		image_s.fill_rect(Rect2i(1, 10, 10, 2), tint.darkened(0.18))
		button.icon = ImageTexture.create_from_image(image_s)
		return
	var image := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	image.fill_rect(Rect2i(2,0,20,24), tint)
	image.fill_rect(Rect2i(0,2,24,20), tint)
	image.fill_rect(Rect2i(2,20,20,4), tint.darkened(0.18))
	button.icon = ImageTexture.create_from_image(image)


func _choose(field: String, i: int) -> void:
	UI.play_sfx("tab", self)
	_set_recipe(_change_field(field, i))


func _change_field(field: String, value: Variant) -> Dictionary:
	if Wardrobe.SLOTS.has(field):
		var eq := Wardrobe.equip(recipe, field, Wardrobe.SLOTS[field][value])
		if field == "hat" and int(value) in [6, 7, 13, 14] and int(eq.get("clip", 0)) != 0:
			eq = Wardrobe.equip(eq, "clip", "")
		return eq
	var next := recipe.duplicate()
	if value:
		if field == "bottom_color" and not next.bottom:
			next = Wardrobe.equip(next, "bottom", "skirt_pleated" if next.outfit in [2, 3] else "pants_long")
		elif field == "clip_color" and not next.clip:
			next = Wardrobe.equip(next, "clip", "pin_daisy")
		elif field == "hat_color" and not next.hat:
			next = Wardrobe.equip(next, "hat", "beret_clover")
		elif field == "ear_color" and not next.ears:
			next.ears = 1
	if field == "dye" and not next.tips:
		next.tips = 7 if str(next.hair_color) == "8" else 8
	next[field] = value
	return next


func _unequip_all() -> void:
	var next := recipe
	for slot in Wardrobe.SLOTS:
		next = Wardrobe.equip(next, slot, "")
	_set_recipe(next)


func _undo() -> void:
	_finish_stroke()
	dismiss_picker()
	if not _previous.is_empty():
		_future.append(recipe)
		_set_recipe(_previous.pop_back(), false)


func _redo() -> void:
	_finish_stroke()
	dismiss_picker()
	if not _future.is_empty():
		_previous.append(recipe)
		_set_recipe(_future.pop_back(), false)


func _randomize() -> void:
	dismiss_picker()
	var next := Maker.from_seed(randi(), _starter_only)
	# 随机只搭配部件和配色，不抹掉本体或衣橱中同一件物品的手绘。
	var current := recipe
	for slot in Wardrobe.SLOTS:
		current = Wardrobe.equip(current, slot, Wardrobe.SLOTS[slot][next[slot]])
	for field in ["styles", "pixels", "targets", "swaps", "body_layers"]:
		if current.has(field):
			next[field] = current[field]
	_set_recipe(next)


func _turn(step: int) -> void:
	_finish_stroke()
	_direction = posmod(_direction + step, ANGLES.size())
	pose = _direction
	_sync_wardrobe_visibility()
	_refresh_preview()


func _sit() -> void:
	_finish_stroke()
	walking = false
	pose = _direction if pose == 6 else 6
	_sync_wardrobe_visibility()
	_refresh_preview()


func _walk() -> void:
	pose = _direction
	walking = not walking
	_sync_wardrobe_visibility()
	_refresh_preview()


func angle_for_pose() -> String:
	return "坐姿" if pose == 6 else ANGLES[pose]


func _refresh_preview() -> void:
	if maker == null or recipe.is_empty():
		return
	_time = 0.0
	var in_ink := _section == 4
	if not in_ink and not _palette_panel.visible:
		_refresh_icons()
	if not _ink_slot.is_empty() and _ink_slot not in BODY_INK_SLOTS and Wardrobe.item(recipe, _ink_slot).is_empty():
		_ink_slot = ""
	if pose == 3 and _ink_slot in ["eye", "front_hair"]:
		_ink_slot = "back_hair"
	_ink_layer = Ink.Layer.new(_ink_slot) if in_ink else null
	var img := maker.render(recipe, pose, false, _ink_layer)
	_frame = img
	_idle = ImageTexture.create_from_image(img)
	_blink = ImageTexture.create_from_image(maker.render(recipe, pose, true)) if pose != 3 and _section != 4 else _idle
	portrait.texture = _idle
	if in_ink:
		_refresh_views()
	_place_portrait()
	angle.text = angle_for_pose()
	walk.disabled = in_ink
	_pixel_view.visible = in_ink and not _palette_panel.visible
	_pixel_view.queue_redraw()
	sit.set_active_mint(pose == 6)
	sit.display_label = ("起" if pose == 6 else "坐") if _is_compact else ("站起" if pose == 6 else "坐下")
	sit.queue_redraw()
	walk.set_active_mint(walking)
	walk.display_label = ("停" if walking else "走") if _is_compact else ("停下" if walking else "走走")
	walk.queue_redraw()
	_steps.clear()
	if walking:
		var walk_parts := Maker.build_character_parts(recipe)
		var p_slot: String = Maker.POSES[clampi(pose, 0, 5)]
		for step in Stride.POSES:
			var frame := Limbs.compose_articulated_walk(walk_parts[p_slot], clampi(pose, 0, 5), step, false)
			_steps.append(ImageTexture.create_from_image(frame))


func _process(delta: float) -> void:
	_time += delta
	if walking:
		portrait.texture = _steps[int(_time * 22.0) % _steps.size()]
	else:
		portrait.texture = _blink if fmod(_time, 3.8) > 3.65 else _idle


func _submit(make_copy: bool) -> void:
	dismiss_picker()
	_finish_stroke()
	var text := name_input.text.strip_edges()
	if text.is_empty():
		message.text = "请填写名字"
		name_input.grab_focus()
		return
	applied.emit(recipe, text, make_copy)


func _submit_cohab() -> void:
	dismiss_picker()
	_finish_stroke()
	var text := name_input.text.strip_edges()
	if text.is_empty():
		message.text = "请填写名字"
		name_input.grab_focus()
		return
	applied_cohab.emit(recipe, text)


func _build_ink_tools(rows: VBoxContainer) -> void:
	var header := _row(rows, 10)
	_pose_label = UI.make_label("", UI.COL_LIGHT_TEXT, 12)
	_pose_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_pose_label)
	_lock_shape = _key(header, "", "锁定轮廓", 98, _toggle_shape)
	_lock_shape.set_active_mint(_shape_locked)
	_lock_shape.tooltip_text = ""
	var grid := _key(header, "", "网格", 72, _toggle_grid)
	grid.set_active_mint(true)
	grid.pressed.connect(func() -> void: grid.set_active_mint(_check_grid))
	_btn_ink_grid = grid
	var mirror := _key(header, "mirror", "对称", 82, _toggle_mirror)
	mirror.pressed.connect(func() -> void: mirror.set_active_mint(_mirror))
	_btn_ink_mirror = mirror
	var tools := _row(rows, 6)
	for item in ["画笔", "取色", "橡皮", "还原笔", "换色"]:
		var tool := _key(tools, "", item, 64, _select_tool.bind(_tools.size()))
		tool.tooltip_text = ""
		tool.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tools.append(tool)
	_select_tool(0)
	var paints := _row(rows, 6)
	_brush = _make_picker(paints, "brush")
	_set_picker_sample(_brush, _brush_color)
	_brush.tooltip_text = ""
	for color in [UI.COL_INK, Color("#fff5db"), UI.COL_CORAL, Color("#ffd080"), Color("#cc6075"), Color("#5f927b"), Color("#59789f"), Color("#826599")]:
		var swatch := Button.new()
		swatch.custom_minimum_size = Vector2(30, 32)
		swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		swatch.focus_mode = Control.FOCUS_NONE
		swatch.flat = true
		swatch.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		swatch.draw.connect(_draw_swatch.bind(swatch, color))
		swatch.pressed.connect(_pick_color.bind(color))
		paints.add_child(swatch)
		_ink_swatches.append(swatch)
	var body_targets := _row(rows, 4)
	var body_labels := {"": "整体", "eye": "眼睛", "front_hair": "前发", "back_hair": "后发"}
	for slot in BODY_INK_SLOTS:
		var button := _key(body_targets, "", body_labels[slot], 54, _select_layer.bind(slot))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = ""
		_ink_tabs[slot] = button
	var targets := _row(rows, 4)
	for slot in ["outfit", "bottom", "shoes", "hat", "clip", "glasses"]:
		var text: String = "鞋" if slot == "shoes" else FIELDS[slot]
		var button := _key(targets, "", text, 46, _select_layer.bind(slot))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = ""
		_ink_tabs[slot] = button
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(space)
	_ink_status = UI.make_label("", UI.COL_LIGHT_DIM, 12)
	_ink_status.visible = false
	rows.add_child(_ink_status)
	var views := _row(rows, 4)
	for i in Maker.POSES.size():
		var view := _option_button()
		view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		view.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		view.custom_minimum_size = Vector2(55, 64)
		view.tooltip_text = "坐姿" if i == 6 else ANGLES[i]
		view.pressed.connect(_view_pose.bind(i))
		views.add_child(view)
		_views.append(view)
	var labels := _row(rows, 4)
	for view in _views:
		var label := UI.make_label(view.tooltip_text, UI.COL_LIGHT_TEXT, 12)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		labels.add_child(label)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(gap)
	var actions := _row(rows, 10)
	_copy_pose = _key(actions, "copy", "同步坐姿", 142, _sync_layer)
	_copy_pose.tooltip_text = ""
	_copy_pose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clear = _key(actions, "", "清空", 142, _clear_ink)
	_clear.tooltip_text = ""
	_clear.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _view_pose(i: int) -> void:
	_finish_stroke()
	pose = i
	if pose != 6:
		_direction = pose
	_sync_wardrobe_visibility()
	_refresh_preview()


func _select_layer(slot: String) -> void:
	_finish_stroke()
	_ink_slot = slot
	_sync_wardrobe_visibility()
	_refresh_preview()


func _ink_data(draft: Dictionary, create: bool = false) -> Dictionary:
	if _ink_slot.is_empty():
		return draft
	if _ink_slot in BODY_INK_SLOTS:
		var bl: Dictionary = draft.get("body_layers", {})
		var sub_d: Dictionary = bl.get(_ink_slot, {})
		if create:
			if not draft.has("body_layers"):
				draft["body_layers"] = bl
			bl[_ink_slot] = sub_d
		return sub_d
	var id := Wardrobe.item(draft, _ink_slot)
	var data: Dictionary = draft.styles.get(id, {})
	if create:
		draft.styles[id] = data
	return data


func _refresh_views() -> void:
	for slot in _ink_tabs:
		var key: UI.PocketKeyButton = _ink_tabs[slot]
		if slot in BODY_INK_SLOTS:
			key.disabled = (pose == 3 and slot in ["eye", "front_hair"])
		else:
			key.disabled = Wardrobe.item(recipe, slot).is_empty()
		key.set_active_mint(slot == _ink_slot)
	var data := _ink_data(recipe)
	var pixels: Dictionary = data.get("pixels", {})
	var current: Dictionary = pixels.get(Maker.POSES[pose], {})
	var dots := current.size()
	_pose_label.text = angle_for_pose()
	_ink_status.text = ""
	_ink_status.visible = false
	_clear.disabled = dots == 0
	_clear.tooltip_text = ""
	_copy_pose.disabled = pose == 3 or dots == 0
	_copy_pose.tooltip_text = ""
	_copy_pose.display_label = "同步坐姿" if pose == 0 else ("同步正面" if pose == 6 else "镜像同步")
	_copy_pose.queue_redraw()
	for i in _views.size():
		var view := _views[i]
		view.set_pressed_no_signal(i == pose)
		if i == pose:
			view.icon = _idle
		elif not _drawing:
			view.icon = ImageTexture.create_from_image(maker.render(recipe, i))


func _toggle_shape() -> void:
	_finish_stroke()
	_shape_locked = not _shape_locked
	_lock_shape.set_active_mint(_shape_locked)
	message.text = ""


func _toggle_grid() -> void:
	_check_grid = not _check_grid
	_pixel_view.queue_redraw()


func _toggle_mirror() -> void:
	_mirror = not _mirror
	_pixel_view.queue_redraw()


func _draw_grid() -> void:
	if not _check_grid:
		return
	var z: int = maxi(2, _zoom)
	var tint := Color(0.24, 0.14, 0.13, 0.15)
	for y in Ink.SIZE.y + 1:
		_pixel_view.draw_rect(Rect2(0, y * z, Ink.SIZE.x * z, 1), tint)
	for x in Ink.SIZE.x + 1:
		_pixel_view.draw_rect(Rect2(x * z, 0, 1, Ink.SIZE.y * z), UI.COL_CORAL if _mirror and x == 24 else tint)


func _select_tool(i: int) -> void:
	_tool = i
	for j in _tools.size():
		_tools[j].set_active_mint(i == j)


func _pick_color(color: Color) -> void:
	if color.a > 0.5:
		_brush_color = color
		_set_picker_sample(_brush, color)
		_select_tool(0)


# 一笔只复制当前朝向的两个字典，其他朝向和衣橱中未修改的部件共用历史快照。
func _editable_copy(slot: String) -> Dictionary:
	var next := recipe.duplicate()
	if _ink_slot in BODY_INK_SLOTS and not _ink_slot.is_empty():
		if recipe.has("body_layers"):
			next["body_layers"] = recipe["body_layers"].duplicate()
			if next["body_layers"].has(_ink_slot):
				next["body_layers"][_ink_slot] = next["body_layers"][_ink_slot].duplicate()
	elif not _ink_slot.is_empty():
		next.styles = recipe.styles.duplicate()
		var id := Wardrobe.item(recipe, _ink_slot)
		if next.styles.has(id):
			next.styles[id] = next.styles[id].duplicate()
	var data := _ink_data(next)
	for field in ["pixels", "targets"]:
		if data.has(field):
			data[field] = data[field].duplicate()
			if data[field].has(slot):
				data[field][slot] = data[field][slot].duplicate()
	return next


func _paint_input(event: InputEvent) -> void:
	if walking or _palette_panel.visible or _section != 4 or not event is InputEventMouse:
		return
	var pos := Vector2i((event.position / float(maxi(2, _zoom))).floor())
	var inside := Rect2i(Vector2i.ZERO, Ink.SIZE).has_point(pos)
	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		if not event.pressed:
			if _drawing and inside:
				_extend_stroke(pos)
			_finish_stroke()
			return
		_finish_stroke()
		if not inside:
			return
		message.text = ""
		if _tool == 1:
			_pick_color(_frame.get_pixelv(pos))
			return
		if _tool == 4:
			if not _ink_layer.visible_at(pos):
				return
			var data := _ink_data(recipe)
			var next := Ink.swap_color(data, _ink_layer.painted.get_pixelv(pos), _brush_color)
			if next == data:
				return
			if next.is_empty():
				message.text = "换色已满"
			elif _ink_slot.is_empty():
				_set_recipe(next)
			elif _ink_slot in BODY_INK_SLOTS:
				var draft := recipe.duplicate()
				var bl: Dictionary = recipe.get("body_layers", {}).duplicate()
				bl[_ink_slot] = next
				draft["body_layers"] = bl
				_set_recipe(draft)
			else:
				var draft := recipe.duplicate()
				draft.styles = recipe.styles.duplicate()
				draft.styles[Wardrobe.item(recipe, _ink_slot)] = next
				_set_recipe(draft)
			return
		_drawing = true
		_stroke_start = recipe
		recipe = _editable_copy(Maker.POSES[pose])
	elif event is InputEventMouseMotion and not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_finish_stroke()
		return
	if not _drawing:
		return
	if not inside:
		_last_point = Vector2i(-1, -1)
		return
	_extend_stroke(pos)
	_pixel_view.accept_event()


func _extend_stroke(pos: Vector2i) -> void:
	if pos == _last_point:
		return
	if _last_point.x < 0:
		_last_point = pos
	var delta := pos - _last_point
	var length := maxi(1, maxi(absi(delta.x), absi(delta.y)))
	var changed := false
	for i in range(1, length + 1):
		var p := Vector2i(Vector2(_last_point).lerp(Vector2(pos), float(i) / length).round())
		changed = _point(p) or changed
		if _mirror:
			changed = _point(Vector2i(Ink.SIZE.x - 1 - p.x, p.y)) or changed
	_last_point = pos
	if changed:
		message.text = ""
		_sync_wardrobe_visibility()
	_refresh_preview()


func _point(p: Vector2i) -> bool:
	var slot: String = Maker.POSES[pose]
	var key := str(p.x + p.y * Ink.SIZE.x)
	var data := _ink_data(recipe)
	var existing: Dictionary = data.get("pixels", {}).get(slot, {})
	var base := _ink_layer.target(p)
	if _ink_layer.cover.get_pixelv(p).a > 0:
		message.text = "已被遮挡"
		return false
	if _shape_locked and data.get("targets", {}).get(slot, {}).get(key, base) != base:
		return false
	var restore := _tool == 3 or (_tool == 2 and (_shape_locked or base.is_empty()))
	if restore:
		if not existing.has(key):
			return false
		Ink.set_point(data, slot, key, "", "")
		return true
	if p.y >= Ink.BOOT_ROW and (_tool == 2 or base.is_empty()):
		return false
	if _shape_locked and base.is_empty():
		return false
	var value := Ink.ERASE if _tool == 2 else _brush_color.to_html(false)
	var target := base if _shape_locked else ""
	if existing.get(key) == value and data.get("targets", {}).get(slot, {}).get(key, "") == target:
		return false
	Ink.set_point(_ink_data(recipe, true), slot, key, value, target)
	return true


func _finish_stroke() -> void:
	if not _drawing:
		return
	_drawing = false
	_last_point = Vector2i(-1, -1)
	_prune_empty_ink(recipe)
	if recipe != _stroke_start:
		_remember(_stroke_start)
	_stroke_start = {}


func _prune_empty_ink(draft: Dictionary) -> void:
	if _ink_slot.is_empty():
		return
	var data := _ink_data(draft)
	if data.get("pixels", {}).is_empty():
		data.erase("pixels")
	if _ink_slot in BODY_INK_SLOTS:
		if data.is_empty() and draft.has("body_layers"):
			draft["body_layers"].erase(_ink_slot)
			if (draft["body_layers"] as Dictionary).is_empty():
				draft.erase("body_layers")
		return
	if data.is_empty():
		draft.styles.erase(Wardrobe.item(draft, _ink_slot))


func _clear_ink() -> void:
	_finish_stroke()
	var slot: String = Maker.POSES[pose]
	var next := _editable_copy(slot)
	var data := _ink_data(next)
	data.get("pixels", {}).erase(slot)
	data.get("targets", {}).erase(slot)
	if data.get("targets", {}).is_empty():
		data.erase("targets")
	_prune_empty_ink(next)
	_set_recipe(next)


func _sync_layer() -> void:
	_finish_stroke()
	var from_slot: String = Maker.POSES[pose]
	var data := _ink_data(recipe)
	var layer: Dictionary = data.get("pixels", {}).get(from_slot, {})
	if layer.is_empty() or pose == 3:
		return
	var target: int = [6, 5, 4, 3, 2, 1, 0][pose]
	var slot: String = Maker.POSES[target]
	var next := _editable_copy(slot)
	var dest := _ink_data(next)
	var surface := Ink.Layer.new(_ink_slot)
	maker.render(recipe, target, false, surface)
	var skipped := 0
	var applied_count := 0
	for key in layer:
		var p := Vector2i(int(key) % Ink.SIZE.x, int(key) / Ink.SIZE.x)
		var bound: String = data.get("targets", {}).get(from_slot, {}).get(key, "")
		if not bound.is_empty() and _ink_layer.target(p) != bound:
			skipped += 1
			continue
		if pose not in [0, 6]:
			p.x = Ink.SIZE.x - 1 - p.x
		var to_key := str(p.y * Ink.SIZE.x + p.x)
		var part := surface.target(p)
		if dest.pixels.get(slot, {}).has(to_key) or (not bound.is_empty() and part != bound) \
				or (p.y >= Ink.BOOT_ROW and (layer[key] == Ink.ERASE or part.is_empty())):
			skipped += 1
			continue
		Ink.set_point(dest, slot, to_key, layer[key], bound)
		applied_count += 1
	if applied_count:
		_set_recipe(next)
		message.text = "已同步"
