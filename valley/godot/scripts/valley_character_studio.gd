extends PanelContainer
## 麦谷体素角色工坊 · 支持分层素体/脸部/前后侧发/基础与主题服饰/头身比选择与 2D+3D 实时绘制。

signal canceled
signal applied(recipe: Dictionary, display_name: String, make_copy: bool)
signal applied_cohab(recipe: Dictionary, display_name: String)

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Book = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Actor = preload("res://scripts/voxel_character/voxel_actor_rig.gd")
const Patch = preload("res://scripts/voxel_character/voxel_patch_mesh.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const StageCtrl = preload("res://scripts/voxel_character/voxel_studio_stage.gd")
const ZOOM := 7

const PALETTE: Array[String] = [
	"422932", "724336", "c07352", "f99852", "ffce85",
	"fff0c4", "fffdf4", "efb5ae", "e77a7a", "bc4452",
	"812b44", "754da2", "d99ada", "48528e", "447ab7",
	"77c8e3", "366756", "579d79", "a4cc79", "e6dc7a",
]
const HEADINGS: Array[String] = ["微侧", "右侧", "右后", "背面", "左后", "左侧", "左微侧", "正面"]
const POSES: Array[String] = ["站立", "走路", "挥右手", "欢呼", "坐下", "挥左手"]
const DEFAULT_YAW_DEG := 24.0
const YAW_STEPS: Array[float] = [24.0, 68.0, 134.0, 180.0, -134.0, -68.0, -24.0, 0.0]
const STYLE_SLOTS: Array[String] = ["bangs", "sides", "rear", "locks", "top", "bottom", "shoes", "hat", "back", "pin"]
const STYLE_LABELS: Array[String] = ["前发", "侧发", "后发", "发束", "上装", "下装", "鞋子", "头饰", "背饰", "配饰"]
const PRESET_SHORT: Array[String] = ["麦麦", "星猫", "暖阳", "白龙", "星兰", "夜狼"]
const TOOL_IDS: Array[String] = ["brush", "erase", "fill", "pick"]
const TOOL_LABELS: Array[String] = ["画笔", "橡皮", "填充", "取色"]
const SIDE_SHORT: Array[String] = ["前", "背", "左", "右", "顶", "底"]
const SUGGESTIONS: Array[String] = ["小满", "知夏", "阿栗", "薄荷", "小麦", "青禾", "南星", "柚子", "小桔", "云朵"]

var maker: Maker = null
var recipe: Dictionary = {}
var original: Dictionary = {}
var source_id: String = ""
var source_scene: String = ""
var editing: bool = false
var original_name: String = "麦麦"

var book: Book = Book.new()
var actor: Actor = Actor.new()
var stage_ctrl: StageCtrl = StageCtrl.new()
var view: SubViewport = SubViewport.new()
var cam: Camera3D = Camera3D.new()
var display: TextureRect = TextureRect.new()

var name_input: LineEdit = null
var message: Label = null
var confirm: UI.PocketKeyButton = null
var copy_button: UI.PocketKeyButton = null
var cohab_button: UI.PocketKeyButton = null
var undo: UI.PocketKeyButton = null
var redo: UI.PocketKeyButton = null

var _starter_only: bool = false
var _unlocked_ids: Dictionary = {}
var _is_compact: bool = false
var _layout_tier: int = 2 # 0 = tiny (<=580), 1 = compact (<=760), 2 = full (>760)
var _right_mode: int = 0 # 0 = 造型, 1 = 手绘

var _layer: String = "face"
var _part: String = "睁眼"
var _side: int = 0
var _focus: Dictionary = {
	"face": ["睁眼", 0], "hat": ["帽身", 0], "skin": ["头部", 0], "hair": ["前发", 0],
	"top": ["衣身", 0], "bottom": ["下摆", 0], "shoes": ["右鞋", 0], "back": ["主体", 0],
}
var _grid: bool = true
var _mirror: bool = false
var _tool: String = "brush"
var _radius: int = 0
var _brush: Color = Color("422932")
var _recent: Array[Color] = []
var _palette_colors: Array[Color] = []
var _solo: bool = false
var _model_draw: bool = true
var _zoom: bool = false
var _yaw: float = DEFAULT_YAW_DEG
var _pitch_deg: float = StageCtrl.PITCH
var _turn_tween: Tween = null
var _uv: Rect2i = Rect2i()

var _drawing: bool = false
var _painting_model: bool = false
var _stroke_tool: String = "brush"
var _press_btn: int = 0
var _rotate_drag: bool = false
var _drag_btn: int = 0
var _drag_begin: Vector2 = Vector2.ZERO
var _drag_last: Vector2 = Vector2.ZERO
var _drag_moved: bool = false

var _root_col: VBoxContainer = null
var _top_row: HBoxContainer = null
var _body_row: HBoxContainer = null
var _left_col: VBoxContainer = null
var _stage_bar: HBoxContainer = null
var _stage_wrap: PanelContainer = null
var _turn_row: HBoxContainer = null
var _btn_turn_l: Button = null
var _btn_turn_r: Button = null
var _preset_grid: GridContainer = null
var _right_col: VBoxContainer = null
var _mode_row: HBoxContainer = null
var _style_page: Control = null
var _style_box: VBoxContainer = null
var _ratio_row: HBoxContainer = null
var _ratio_lbl: Label = null
var _skin_row: HBoxContainer = null
var _skin_lbl: Label = null
var _hair_row: HBoxContainer = null
var _hair_lbl: Label = null
var _slot_grid: GridContainer = null
var _slot_labels: Array[Label] = []
var _slot_prev_btns: Array[Button] = []
var _slot_next_btns: Array[Button] = []
var _paint_page: Control = null
var _lay_row: HBoxContainer = null
var _sub_row: HBoxContainer = null
var _paint_split: HBoxContainer = null
var _side_tools: VBoxContainer = null
var _tool_grid: GridContainer = null
var _sz_row: HBoxContainer = null
var _opt_row: HBoxContainer = null
var _chip_grid: GridContainer = null
var _rec_row: HBoxContainer = null
var _foot_row: HBoxContainer = null
var _name_lbl: Label = null
var _board: _VoxelPixelBoard = null

var _title_lbl: Label = null
var _btn_import: UI.PocketKeyButton = null
var _btn_export: UI.PocketKeyButton = null
var _btn_reset: UI.PocketKeyButton = null
var _btn_close: UI.PocketKeyButton = null
var _btn_spin: Button = null
var _btn_draw: Button = null
var _btn_render: Button = null
var _btn_zoom: Button = null
var _btn_turn: Button = null
var _btn_pose: Button = null
var _tab_style: Button = null
var _tab_paint: Button = null

var _preset_btns: Array[Button] = []
var _ratio_btns: Array[Button] = []
var _skin_btns: Array[Button] = []
var _hair_dye_btns: Array[Button] = []
var _slot_btns: Dictionary = {}
var _layer_btns: Dictionary = {}
var _part_btn: Button = null
var _side_btns: Array[Button] = []
var _hair_part_btns: Array[Button] = []
var _face_expr_btns: Array[Button] = []
var _btn_both_faces: Button = null
var _btn_solo: Button = null
var _btn_clear_ov: Button = null
var _tool_btns: Dictionary = {}
var _size_btns: Array[Button] = []
var _btn_mirror: Button = null
var _btn_grid: Button = null
var _picker: ColorPickerButton = null
var _chip_btns: Array[Button] = []
var _recent_btns: Array[Button] = []
var _selector: PopupMenu = PopupMenu.new()
var _file_dlg: FileDialog = FileDialog.new()
var _menu_cb: Callable = Callable()


class _VoxelPixelBoard extends Control:
	var owner_studio: PanelContainer = null
	var pitch_px: int = 16
	var board_bounds: Rect2i = Rect2i()
	var hover_px: Vector2i = Vector2i(-1, -1)

	func _init(p_owner: PanelContainer) -> void:
		owner_studio = p_owner
		mouse_filter = Control.MOUSE_FILTER_STOP
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		custom_minimum_size = Vector2(140.0, 140.0)

	func recalc_bounds(uv: Rect2i) -> void:
		if not uv.has_area() or size.x < 16.0 or size.y < 16.0:
			board_bounds = Rect2i()
			return
		var avail := Vector2i(int(size.x) - 12, int(size.y) - 12)
		pitch_px = maxi(3, mini(36, mini(int(avail.x / maxi(1, uv.size.x)), int(avail.y / maxi(1, uv.size.y)))))
		var ext := uv.size * pitch_px
		var org := Vector2i((int(size.x) - ext.x) / 2, (int(size.y) - ext.y) / 2)
		board_bounds = Rect2i(org, ext)
		queue_redraw()

	func pixel_at(local_pos: Vector2, uv: Rect2i) -> Vector2i:
		if not Rect2(board_bounds).has_point(local_pos) or pitch_px <= 0:
			return Vector2i(-1, -1)
		return uv.position + Vector2i((local_pos - Vector2(board_bounds.position)) / float(pitch_px))

	func _draw() -> void:
		if owner_studio == null:
			return
		var uv: Rect2i = owner_studio.get("_uv")
		var bk: Book = owner_studio.get("book")
		var lay: String = String(owner_studio.get("_layer"))
		var show_grid: bool = bool(owner_studio.get("_grid"))
		var show_mirror: bool = bool(owner_studio.get("_mirror"))
		var cur_tool: String = String(owner_studio.get("_tool"))
		var cur_rad: int = int(owner_studio.get("_radius"))
		var cur_brush: Color = owner_studio.get("_brush")
		draw_rect(Rect2(Vector2.ZERO, size), Color("f4efe4"))
		draw_rect(Rect2(Vector2.ZERO, size), Color("d5c7b2"), false, 1.0)
		if not uv.has_area() or bk == null:
			return
		if not board_bounds.has_area():
			recalc_bounds(uv)
		if not board_bounds.has_area():
			return
		var img: Image = bk.images.get(lay) as Image
		if img == null:
			return
		var org := Vector2(board_bounds.position)
		var ext := Vector2(board_bounds.size)
		for j in uv.size.y:
			for i in uv.size.x:
				var cell := Rect2(org + Vector2(i * pitch_px, j * pitch_px), Vector2(pitch_px, pitch_px))
				var c := img.get_pixelv(uv.position + Vector2i(i, j))
				if c.a < 0.5:
					if lay == "face":
						c = (bk.images["skin"] as Image).get_pixelv(P.rect("skin", "头部").position + Vector2i(i, j))
					else:
						c = Color("e6dfd5") if ((i + j) % 2 == 0) else Color("f5efe6")
				draw_rect(cell, c)
		if show_grid and pitch_px >= 6:
			var line_c := Color(0.30, 0.19, 0.14, 0.16)
			for i in range(1, uv.size.x):
				var vx := org.x + float(i * pitch_px)
				draw_line(Vector2(vx, org.y), Vector2(vx, org.y + ext.y), line_c)
			for j in range(1, uv.size.y):
				var vy := org.y + float(j * pitch_px)
				draw_line(Vector2(org.x, vy), Vector2(org.x + ext.x, vy), line_c)
		draw_rect(Rect2(board_bounds), Color("bfa98f"), false, 1.0)
		if show_mirror:
			var mx := org.x + ext.x * 0.5
			draw_dashed_line(Vector2(mx, org.y), Vector2(mx, org.y + ext.y), Color("d96b55"), 2.0, 5.0)
		if uv.has_point(hover_px):
			var cell_p := hover_px - uv.position
			var r := cur_rad if cur_tool in ["brush", "erase"] else 0
			for pass_i in (2 if show_mirror else 1):
				var reg := Rect2i(cell_p - Vector2i.ONE * r, Vector2i.ONE * (2 * r + 1)).intersection(Rect2i(Vector2i.ZERO, uv.size))
				var b_rect := Rect2(org + Vector2(reg.position * pitch_px), Vector2(reg.size * pitch_px))
				if cur_tool == "brush":
					draw_rect(b_rect, Color(cur_brush.r, cur_brush.g, cur_brush.b, 0.35))
				draw_rect(b_rect, Color("422a2d"), false, 2.0)
				draw_rect(b_rect.grow(-1.0), Color("fffaf0"), false, 1.0)
				cell_p.x = uv.size.x - 1 - cell_p.x

	func _gui_input(ev: InputEvent) -> void:
		if owner_studio != null:
			owner_studio.call("_on_board_gui_input", ev)


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_CENTER)
	_build_ui()
	adapt_to_viewport(Vector2(1320.0, 828.0))
	_sync_all_ui()


func _ready() -> void:
	if get_window() != null:
		get_window().focus_exited.connect(_end_input)
		get_window().files_dropped.connect(_on_files_dropped)
	visibility_changed.connect(_on_visibility_changed)
	_on_visibility_changed()


func _on_visibility_changed() -> void:
	if view != null:
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	if visible:
		_update_camera()
		if _board != null:
			_board.recalc_bounds(_uv)


func _style_btn(b: Button, tone: String = "paper", radius: int = 8) -> void:
	var bg := Color("fffaf0")
	var hover := Color("f6ecdc")
	var border := Color("cbb99f")
	var fg := Color("422a2d")
	match tone:
		"active":
			bg = Color("d86b58")
			hover = Color("c95c49")
			border = Color("a94435")
			fg = Color("fffdf8")
		"light":
			bg = Color("f3dec0")
			hover = Color("ebd0aa")
			border = Color("b98d5c")
			fg = Color("422a2d")
		"off":
			bg = Color("efe7d8")
			hover = Color("e6dac6")
			border = Color("d2c3ac")
			fg = Color("6b564e")
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(mini(radius, 6) if _layout_tier < 2 else radius)
	var mh := 2 if _layout_tier == 0 else (3 if _layout_tier == 1 else 4)
	var mv := 1 if _layout_tier < 2 else 4
	sb.content_margin_left = mh
	sb.content_margin_right = mh
	sb.content_margin_top = mv
	sb.content_margin_bottom = mv
	var sb_h := sb.duplicate() as StyleBoxFlat
	sb_h.bg_color = hover
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb_h)
	b.add_theme_stylebox_override("pressed", sb_h)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", fg)


func _tint_swatch(b: Button, c: Color, selected: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.border_color = Color("422a2d") if selected else Color("bfa98f")
	sb.set_border_width_all(3 if selected else 1)
	sb.set_corner_radius_all(6)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	b.add_theme_stylebox_override("pressed", sb)


func _make_btn(label_s: String, cb: Callable, min_sz: Vector2, font_px: int = 12, tone: String = "paper") -> Button:
	var b := Button.new()
	b.text = label_s
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = min_sz
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_size_override("font_size", font_px)
	_style_btn(b, tone)
	b.pressed.connect(cb)
	return b


func _build_ui() -> void:
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 14, 12))

	_root_col = VBoxContainer.new()
	_root_col.add_theme_constant_override("separation", 8)
	add_child(_root_col)

	# --- Header Row ---
	_top_row = HBoxContainer.new()
	_top_row.add_theme_constant_override("separation", 6)
	_root_col.add_child(_top_row)

	_title_lbl = UI.make_label("角色工坊", UI.COL_INK, 18)
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_row.add_child(_title_lbl)

	undo = UI.PocketKeyButton.new("undo", "撤销", false, "paper", Vector2(56, 26), false, "撤销")
	undo.pressed.connect(_history.bind(false))
	_top_row.add_child(undo)

	redo = UI.PocketKeyButton.new("redo", "重做", false, "paper", Vector2(56, 26), false, "重做")
	redo.pressed.connect(_history.bind(true))
	_top_row.add_child(redo)

	_btn_import = UI.PocketKeyButton.new("bag", "导入画稿", false, "paper", Vector2(56, 26), false, "导入")
	_btn_import.pressed.connect(_open_import_file)
	_top_row.add_child(_btn_import)

	_btn_export = UI.PocketKeyButton.new("save", "导出画稿", false, "paper", Vector2(56, 26), false, "导出")
	_btn_export.pressed.connect(_open_export_menu)
	_top_row.add_child(_btn_export)

	_btn_reset = UI.PocketKeyButton.new("refresh", "重置选项", false, "paper", Vector2(56, 26), false, "重置")
	_btn_reset.pressed.connect(_open_reset_menu)
	_top_row.add_child(_btn_reset)

	_btn_close = UI.PocketKeyButton.new("close", "关闭", false, "paper", Vector2(28, 26), true, "")
	_btn_close.pressed.connect(_on_cancel)
	_top_row.add_child(_btn_close)

	# --- Body Split (Left 3D Stage | Right Styling / Painting) ---
	_body_row = HBoxContainer.new()
	_body_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_row.add_theme_constant_override("separation", 12)
	_root_col.add_child(_body_row)

	# Left Column
	_left_col = VBoxContainer.new()
	_left_col.custom_minimum_size = Vector2(310, 0)
	_left_col.add_theme_constant_override("separation", 6)
	_body_row.add_child(_left_col)

	_stage_bar = HBoxContainer.new()
	_stage_bar.add_theme_constant_override("separation", 4)
	_left_col.add_child(_stage_bar)
	_btn_spin = _make_btn("转动", _set_model_draw.bind(false), Vector2(54, 26), 12)
	_btn_draw = _make_btn("绘制", _set_model_draw.bind(true), Vector2(54, 26), 12)
	_btn_render = _make_btn("像素", _toggle_render_mode, Vector2(64, 26), 12)
	_btn_zoom = _make_btn("放大", _toggle_zoom, Vector2(54, 26), 12)
	for sb_b in [_btn_spin, _btn_draw, _btn_render, _btn_zoom]:
		sb_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_stage_bar.add_child(sb_b)

	_stage_wrap = PanelContainer.new()
	_stage_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_wrap.custom_minimum_size = Vector2(160, 160)
	var st_sb := StyleBoxFlat.new()
	st_sb.bg_color = Color("92b858")
	st_sb.border_color = Color("bfa98f")
	st_sb.set_border_width_all(2)
	st_sb.set_corner_radius_all(12)
	_stage_wrap.add_theme_stylebox_override("panel", st_sb)
	_stage_wrap.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_left_col.add_child(_stage_wrap)

	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	view.add_child(cam)
	view.add_child(actor)
	actor.setup(book)

	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_SCALE
	display.texture = view.get_texture()
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	display.mouse_filter = Control.MOUSE_FILTER_STOP
	display.gui_input.connect(_on_stage_gui_input)
	display.resized.connect(_update_camera)
	_stage_wrap.add_child(display)
	stage_ctrl.prepare(view, cam, display)

	# Turn & Pose Row
	_turn_row = HBoxContainer.new()
	_turn_row.add_theme_constant_override("separation", 4)
	_left_col.add_child(_turn_row)
	_btn_turn_l = _make_btn("左转", _rotate_step.bind(-1), Vector2(46, 26), 12)
	_turn_row.add_child(_btn_turn_l)
	_btn_turn = _make_btn(HEADINGS[0], _front_view, Vector2(56, 26), 12)
	_btn_turn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_turn_row.add_child(_btn_turn)
	_btn_turn_r = _make_btn("右转", _rotate_step.bind(1), Vector2(46, 26), 12)
	_turn_row.add_child(_btn_turn_r)
	_btn_pose = _make_btn("站立", _cycle_pose, Vector2(68, 26), 12)
	_turn_row.add_child(_btn_pose)

	# 6 Quick Character Presets Row (preserves user face & skin!)
	_preset_grid = GridContainer.new()
	_preset_grid.columns = 6
	_preset_grid.add_theme_constant_override("h_separation", 4)
	_preset_grid.add_theme_constant_override("v_separation", 4)
	_left_col.add_child(_preset_grid)
	for pi in range(P.PRESETS.size()):
		var pb := _make_btn(PRESET_SHORT[pi], _apply_preset.bind(pi), Vector2(42, 26), 12)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.tooltip_text = String(P.PRESETS[pi]["name"])
		_preset_grid.add_child(pb)
		_preset_btns.append(pb)

	# Right Column (Tabbed: 造型搭配 | 像素手绘)
	_right_col = VBoxContainer.new()
	_right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_col.add_theme_constant_override("separation", 6)
	_body_row.add_child(_right_col)

	_mode_row = HBoxContainer.new()
	_mode_row.add_theme_constant_override("separation", 6)
	_right_col.add_child(_mode_row)
	_tab_style = _make_btn("造型搭配", _set_right_mode.bind(0), Vector2(84, 26), 13, "active")
	_tab_paint = _make_btn("像素手绘", _set_right_mode.bind(1), Vector2(84, 26), 13, "off")
	_tab_style.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_paint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_row.add_child(_tab_style)
	_mode_row.add_child(_tab_paint)

	_build_style_page()
	_build_paint_page()

	# --- Footer Row ---
	_foot_row = HBoxContainer.new()
	_foot_row.add_theme_constant_override("separation", 8)
	_root_col.add_child(_foot_row)

	_name_lbl = UI.make_label("名字", UI.COL_INK, 13)
	_foot_row.add_child(_name_lbl)
	name_input = LineEdit.new()
	name_input.text = "麦麦"
	name_input.max_length = 12
	name_input.custom_minimum_size = Vector2(108, 28)
	name_input.add_theme_font_size_override("font_size", 13)
	var le_norm := StyleBoxFlat.new()
	le_norm.bg_color = Color("fffaf0")
	le_norm.border_color = Color("cbb99f")
	le_norm.set_border_width_all(1)
	le_norm.set_corner_radius_all(6)
	le_norm.content_margin_left = 6
	le_norm.content_margin_right = 6
	le_norm.content_margin_top = 2
	le_norm.content_margin_bottom = 2
	var le_focus := le_norm.duplicate() as StyleBoxFlat
	le_focus.border_color = Color("d86b58")
	le_focus.set_border_width_all(2)
	name_input.add_theme_stylebox_override("normal", le_norm)
	name_input.add_theme_stylebox_override("focus", le_focus)
	name_input.add_theme_stylebox_override("read_only", le_norm)
	name_input.add_theme_color_override("font_color", Color("422a2d"))
	name_input.add_theme_color_override("font_selected_color", Color("422a2d"))
	name_input.add_theme_color_override("selection_color", Color("f3dec0"))
	name_input.add_theme_color_override("caret_color", Color("d86b58"))
	_foot_row.add_child(name_input)

	message = UI.make_label("", Color("6b564e"), 12)
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_foot_row.add_child(message)

	cohab_button = UI.PocketKeyButton.new("heart", "设为同住居民", false, "paper", Vector2(68, 28), false, "同住")
	cohab_button.visible = false
	cohab_button.pressed.connect(_on_apply_cohab)
	_foot_row.add_child(cohab_button)

	copy_button = UI.PocketKeyButton.new("save", "另存新角色", false, "paper", Vector2(68, 28), false, "另存")
	copy_button.visible = false
	copy_button.pressed.connect(_on_apply.bind(true))
	_foot_row.add_child(copy_button)

	confirm = UI.PocketKeyButton.new("check", "保存应用", false, "coral", Vector2(88, 28), false, "保存应用")
	confirm.pressed.connect(_on_apply.bind(false))
	_foot_row.add_child(confirm)

	# Popups
	add_child(_selector)
	_selector.id_pressed.connect(func(idx: int) -> void:
		if _menu_cb.is_valid():
			_menu_cb.call(idx)
	)
	_file_dlg.access = FileDialog.ACCESS_FILESYSTEM
	_file_dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dlg.use_native_dialog = true
	_file_dlg.filters = PackedStringArray(["*.png ; PNG"])
	_file_dlg.file_selected.connect(func(p: String) -> void: _on_files_dropped(PackedStringArray([p])))
	add_child(_file_dlg)


func _build_style_page() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_right_col.add_child(scroll)
	_style_page = scroll

	_style_box = VBoxContainer.new()
	_style_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_style_box)

	# Ratio selector (1:1.00 .. 1:1.25)
	_ratio_row = HBoxContainer.new()
	_ratio_row.add_theme_constant_override("separation", 4)
	_style_box.add_child(_ratio_row)
	_ratio_lbl = UI.make_label("头身比", UI.COL_INK, 12)
	_ratio_row.add_child(_ratio_lbl)
	for ri in range(P.OPTIONS["ratio"].size()):
		var rb := _make_btn(String(P.OPTIONS["ratio"][ri]), _select_style.bind(ri, "ratio"), Vector2(54, 26), 12)
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_ratio_row.add_child(rb)
		_ratio_btns.append(rb)

	# Skin Tone Row
	_skin_row = HBoxContainer.new()
	_skin_row.add_theme_constant_override("separation", 4)
	_style_box.add_child(_skin_row)
	_skin_lbl = UI.make_label("肤色", UI.COL_INK, 12)
	_skin_row.add_child(_skin_lbl)
	for si in range(P.TONES.size()):
		var sb := _make_btn("", _pick_skin_tone.bind(si), Vector2(26, 24), 12)
		_skin_row.add_child(sb)
		_skin_btns.append(sb)

	# Hair Dye Row
	_hair_row = HBoxContainer.new()
	_hair_row.add_theme_constant_override("separation", 4)
	_style_box.add_child(_hair_row)
	_hair_lbl = UI.make_label("发色", UI.COL_INK, 12)
	_hair_row.add_child(_hair_lbl)
	for hi in range(P.DYES.size()):
		var hb := _make_btn("", _pick_hair_dye.bind(hi), Vector2(26, 24), 12)
		_hair_row.add_child(hb)
		_hair_dye_btns.append(hb)

	# Hair & Wardrobe Slots (2-column compact grid with prev / dropdown / next!)
	_slot_grid = GridContainer.new()
	_slot_grid.columns = 2
	_slot_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slot_grid.add_theme_constant_override("h_separation", 8)
	_slot_grid.add_theme_constant_override("v_separation", 6)
	_style_box.add_child(_slot_grid)

	for i in range(STYLE_SLOTS.size()):
		var sk: String = STYLE_SLOTS[i]
		var cell := HBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 3)
		_slot_grid.add_child(cell)
		var lbl := UI.make_label(STYLE_LABELS[i], UI.COL_INK, 12)
		lbl.custom_minimum_size = Vector2(32, 0)
		cell.add_child(lbl)
		_slot_labels.append(lbl)
		var prev_b := _make_btn("‹", _cycle_slot.bind(sk, -1), Vector2(22, 28), 12)
		cell.add_child(prev_b)
		_slot_prev_btns.append(prev_b)
		var main_b := _make_btn("", _open_slot_menu.bind(sk), Vector2(96, 28), 12)
		main_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_child(main_b)
		var next_b := _make_btn("›", _cycle_slot.bind(sk, 1), Vector2(22, 28), 12)
		cell.add_child(next_b)
		_slot_next_btns.append(next_b)
		_slot_btns[sk] = main_b


func _build_paint_page() -> void:
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 6)
	wrap.visible = false
	_right_col.add_child(wrap)
	_paint_page = wrap

	# Layer Tabs Row (8 layers)
	_lay_row = HBoxContainer.new()
	_lay_row.add_theme_constant_override("separation", 3)
	wrap.add_child(_lay_row)
	for lk: String in Book.LAYERS:
		var lb := _make_btn(String(P.TITLES[lk]), _select_layer.bind(lk), Vector2(44, 26), 12)
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_lay_row.add_child(lb)
		_layer_btns[lk] = lb

	# Sub-region Row (Face expr / Hair part / Body-Garment part + 6 sides + Solo + Clear)
	_sub_row = HBoxContainer.new()
	_sub_row.add_theme_constant_override("separation", 4)
	wrap.add_child(_sub_row)

	_part_btn = _make_btn("头部", _open_part_menu, Vector2(68, 26), 12)
	_sub_row.add_child(_part_btn)
	for si in range(6):
		var sb := _make_btn(SIDE_SHORT[si], _set_side.bind(si), Vector2(28, 26), 12)
		_sub_row.add_child(sb)
		_side_btns.append(sb)
	for hi in range(P.PARTS.size()):
		var hpb := _make_btn(String(P.PARTS[hi]), _select_hair_part.bind(hi), Vector2(48, 26), 12)
		_sub_row.add_child(hpb)
		_hair_part_btns.append(hpb)
	var expr_names: Array[String] = ["睁眼", "闭眼", "眨眼"]
	for ei in range(3):
		var eb := _make_btn(expr_names[ei], _set_face_expr.bind(ei), Vector2(48, 26), 12)
		_sub_row.add_child(eb)
		_face_expr_btns.append(eb)
	_btn_both_faces = _make_btn("同步", _toggle_both_faces, Vector2(48, 26), 12)
	_sub_row.add_child(_btn_both_faces)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sub_row.add_child(spacer)

	_btn_solo = _make_btn("单独", _toggle_solo, Vector2(48, 26), 12)
	_sub_row.add_child(_btn_solo)
	_btn_clear_ov = _make_btn("清除", _clear_active_region, Vector2(48, 26), 12)
	_sub_row.add_child(_btn_clear_ov)

	# Board + Tool Sidebar Split
	_paint_split = HBoxContainer.new()
	_paint_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_paint_split.add_theme_constant_override("separation", 8)
	wrap.add_child(_paint_split)

	_board = _VoxelPixelBoard.new(self)
	_board.resized.connect(func() -> void: _board.recalc_bounds(_uv))
	_paint_split.add_child(_board)

	_side_tools = VBoxContainer.new()
	_side_tools.custom_minimum_size = Vector2(146, 0)
	_side_tools.add_theme_constant_override("separation", 5)
	_paint_split.add_child(_side_tools)

	_tool_grid = GridContainer.new()
	_tool_grid.columns = 2
	_tool_grid.add_theme_constant_override("h_separation", 4)
	_tool_grid.add_theme_constant_override("v_separation", 4)
	_side_tools.add_child(_tool_grid)
	for ti in range(TOOL_IDS.size()):
		var tb := _make_btn(TOOL_LABELS[ti], _set_tool.bind(TOOL_IDS[ti]), Vector2(64, 26), 12)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tool_grid.add_child(tb)
		_tool_btns[TOOL_IDS[ti]] = tb

	_sz_row = HBoxContainer.new()
	_sz_row.add_theme_constant_override("separation", 3)
	_side_tools.add_child(_sz_row)
	for ri in range(3):
		var szb := _make_btn("%d格" % (ri * 2 + 1), _set_radius.bind(ri), Vector2(42, 24), 12)
		szb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_sz_row.add_child(szb)
		_size_btns.append(szb)

	_opt_row = HBoxContainer.new()
	_opt_row.add_theme_constant_override("separation", 4)
	_side_tools.add_child(_opt_row)
	_btn_mirror = _make_btn("镜像", _toggle_mirror, Vector2(64, 24), 12)
	_btn_grid = _make_btn("网格", _toggle_grid, Vector2(64, 24), 12)
	_btn_mirror.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_row.add_child(_btn_mirror)
	_opt_row.add_child(_btn_grid)

	_picker = ColorPickerButton.new()
	_picker.custom_minimum_size = Vector2(138, 26)
	_picker.edit_alpha = false
	_picker.color = _brush
	_picker.color_changed.connect(_set_brush)
	_side_tools.add_child(_picker)

	_chip_grid = GridContainer.new()
	_chip_grid.columns = 5
	_chip_grid.add_theme_constant_override("h_separation", 3)
	_chip_grid.add_theme_constant_override("v_separation", 3)
	_side_tools.add_child(_chip_grid)
	for ci in range(20):
		var cb := _make_btn("", _pick_chip.bind(ci), Vector2(24, 22), 12)
		_chip_grid.add_child(cb)
		_chip_btns.append(cb)

	_rec_row = HBoxContainer.new()
	_rec_row.add_theme_constant_override("separation", 3)
	_side_tools.add_child(_rec_row)
	for qi in range(5):
		var qb := _make_btn("", _pick_recent.bind(qi), Vector2(24, 22), 12)
		qb.visible = false
		_rec_row.add_child(qb)
		_recent_btns.append(qb)


func _set_btn_size_font(b: Button, min_sz: Vector2, font_px: int) -> void:
	if b == null:
		return
	b.custom_minimum_size = min_sz
	b.add_theme_font_size_override("font_size", font_px)


func adapt_to_viewport(win_sz: Vector2) -> void:
	var tier := 2
	if win_sz.x <= 580.0 or win_sz.y <= 380.0:
		tier = 0
	elif win_sz.x <= 760.0 or win_sz.y <= 480.0:
		tier = 1
	_layout_tier = tier
	_is_compact = (tier < 2)

	var pad_outer := 12.0 if _is_compact else 16.0
	var max_hw: float = maxf(240.0, floorf((win_sz.x - pad_outer) * 0.5))
	var max_hh: float = maxf(160.0, floorf((win_sz.y - pad_outer) * 0.5))
	var target_hw := 324.0 if _is_compact else 518.0
	var target_hh := 201.0 if _is_compact else 348.0
	var half_w: float = minf(target_hw, max_hw)
	var half_h: float = minf(target_hh, max_hh)
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)

	var pad_in := 6 if tier == 0 else (8 if tier == 1 else 14)
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 8 if _is_compact else 14, pad_in, 6 if tier == 0 else (8 if tier == 1 else 12)))

	var f_sm := 10 if tier == 0 else (11 if tier == 1 else 12)
	var f_md := 11 if tier == 0 else (12 if tier == 1 else 13)

	if _root_col != null:
		_root_col.add_theme_constant_override("separation", 4 if tier == 0 else (5 if tier == 1 else 8))
	if _top_row != null:
		_top_row.add_theme_constant_override("separation", 3 if tier == 0 else (4 if tier == 1 else 6))
	if _title_lbl != null:
		_title_lbl.add_theme_font_size_override("font_size", 12 if tier == 0 else (14 if tier == 1 else 18))

	var hdr_h := 22.0 if tier == 0 else (24.0 if tier == 1 else 28.0)
	var hdr_w := 50.0 if tier == 0 else (56.0 if tier == 1 else 62.0)
	for hb in [undo, redo, _btn_import, _btn_export, _btn_reset]:
		if hb != null:
			hb.custom_minimum_size = Vector2(hdr_w, hdr_h)
	if _btn_close != null:
		_btn_close.custom_minimum_size = Vector2(24.0 if tier == 0 else (26.0 if tier == 1 else 30.0), hdr_h)
	var show_io := win_sz.x >= 470.0
	if _btn_import != null:
		_btn_import.visible = show_io
	if _btn_export != null:
		_btn_export.visible = show_io
	if _btn_reset != null:
		_btn_reset.visible = show_io

	if _body_row != null:
		_body_row.add_theme_constant_override("separation", 6 if tier == 0 else (8 if tier == 1 else 12))
	if _left_col != null:
		_left_col.custom_minimum_size.x = 152.0 if tier == 0 else (188.0 if tier == 1 else 316.0)
		_left_col.add_theme_constant_override("separation", 4 if _is_compact else 6)
	if _stage_bar != null:
		_stage_bar.add_theme_constant_override("separation", 2 if tier == 0 else (3 if tier == 1 else 4))
	var st_btn_w := 32.0 if tier == 0 else (40.0 if tier == 1 else 54.0)
	var st_btn_h := 20.0 if tier == 0 else (22.0 if tier == 1 else 26.0)
	for sb_b in [_btn_spin, _btn_draw, _btn_render, _btn_zoom]:
		_set_btn_size_font(sb_b, Vector2(st_btn_w, st_btn_h), f_sm)
	if _stage_wrap != null:
		_stage_wrap.custom_minimum_size = Vector2(120.0, 120.0) if _is_compact else Vector2(160.0, 160.0)

	if _turn_row != null:
		_turn_row.add_theme_constant_override("separation", 2 if tier == 0 else (3 if tier == 1 else 4))
	if _btn_turn_l != null:
		_btn_turn_l.text = "‹" if tier == 0 else "左转"
		_set_btn_size_font(_btn_turn_l, Vector2(22.0 if tier == 0 else (34.0 if tier == 1 else 46.0), st_btn_h), f_sm)
	if _btn_turn != null:
		_set_btn_size_font(_btn_turn, Vector2(40.0 if tier == 0 else (44.0 if tier == 1 else 56.0), st_btn_h), f_sm)
	if _btn_turn_r != null:
		_btn_turn_r.text = "›" if tier == 0 else "右转"
		_set_btn_size_font(_btn_turn_r, Vector2(22.0 if tier == 0 else (34.0 if tier == 1 else 46.0), st_btn_h), f_sm)
	if _btn_pose != null:
		_set_btn_size_font(_btn_pose, Vector2(40.0 if tier == 0 else (44.0 if tier == 1 else 68.0), st_btn_h), f_sm)

	if _preset_grid != null:
		_preset_grid.columns = 3 if _is_compact else 6
		_preset_grid.add_theme_constant_override("h_separation", 3 if _is_compact else 4)
		_preset_grid.add_theme_constant_override("v_separation", 3 if _is_compact else 4)
	for pb in _preset_btns:
		_set_btn_size_font(pb, Vector2(42.0 if tier == 0 else (54.0 if tier == 1 else 42.0), 20.0 if tier == 0 else (22.0 if tier == 1 else 26.0)), f_sm)

	if _right_col != null:
		_right_col.add_theme_constant_override("separation", 4 if _is_compact else 6)
	if _mode_row != null:
		_mode_row.add_theme_constant_override("separation", 4 if _is_compact else 6)
	_set_btn_size_font(_tab_style, Vector2(72.0 if _is_compact else 96.0, 22.0 if tier == 0 else (24.0 if tier == 1 else 28.0)), f_md)
	_set_btn_size_font(_tab_paint, Vector2(72.0 if _is_compact else 96.0, 22.0 if tier == 0 else (24.0 if tier == 1 else 28.0)), f_md)

	# Style Page sizing
	if _style_box != null:
		_style_box.add_theme_constant_override("separation", 5 if _is_compact else 8)
	if _ratio_row != null:
		_ratio_row.add_theme_constant_override("separation", 2 if tier == 0 else (3 if tier == 1 else 4))
	if _ratio_lbl != null:
		_ratio_lbl.add_theme_font_size_override("font_size", f_sm)
	for ri in range(_ratio_btns.size()):
		var full_r := String(P.OPTIONS["ratio"][ri])
		_ratio_btns[ri].text = full_r.substr(2) if tier == 0 else full_r
		_set_btn_size_font(_ratio_btns[ri], Vector2(36.0 if tier == 0 else (44.0 if tier == 1 else 54.0), 20.0 if tier == 0 else (22.0 if tier == 1 else 26.0)), f_sm)
	var sw_sz := Vector2(18.0, 18.0) if tier == 0 else (Vector2(22.0, 20.0) if tier == 1 else Vector2(26.0, 24.0))
	if _skin_lbl != null:
		_skin_lbl.add_theme_font_size_override("font_size", f_sm)
	if _hair_lbl != null:
		_hair_lbl.add_theme_font_size_override("font_size", f_sm)
	for sb in _skin_btns:
		sb.custom_minimum_size = sw_sz
	for hb in _hair_dye_btns:
		hb.custom_minimum_size = sw_sz
	if _slot_grid != null:
		_slot_grid.columns = 2
		_slot_grid.add_theme_constant_override("h_separation", 4 if tier == 0 else (6 if tier == 1 else 8))
		_slot_grid.add_theme_constant_override("v_separation", 4 if _is_compact else 6)
	var sl_h := 22.0 if tier == 0 else (24.0 if tier == 1 else 28.0)
	var sl_arr_w := 16.0 if tier == 0 else (18.0 if tier == 1 else 22.0)
	var sl_main_w := 68.0 if tier == 0 else (84.0 if tier == 1 else 96.0)
	for lbl in _slot_labels:
		lbl.custom_minimum_size.x = 24.0 if tier == 0 else (28.0 if tier == 1 else 32.0)
		lbl.add_theme_font_size_override("font_size", f_sm)
	for pb in _slot_prev_btns:
		_set_btn_size_font(pb, Vector2(sl_arr_w, sl_h), f_sm)
	for nb in _slot_next_btns:
		_set_btn_size_font(nb, Vector2(sl_arr_w, sl_h), f_sm)
	for sk: String in _slot_btns:
		_set_btn_size_font(_slot_btns[sk] as Button, Vector2(sl_main_w, sl_h), f_sm)

	# Paint Page sizing
	if _lay_row != null:
		_lay_row.add_theme_constant_override("separation", 2 if tier == 0 else 3)
	for lk: String in _layer_btns:
		_set_btn_size_font(_layer_btns[lk] as Button, Vector2(34.0 if tier == 0 else (38.0 if tier == 1 else 44.0), 20.0 if tier == 0 else (22.0 if tier == 1 else 26.0)), f_sm)
	if _sub_row != null:
		_sub_row.add_theme_constant_override("separation", 2 if tier == 0 else (3 if tier == 1 else 4))
	var sub_h := 20.0 if tier == 0 else (22.0 if tier == 1 else 26.0)
	_set_btn_size_font(_part_btn, Vector2(44.0 if tier == 0 else (52.0 if tier == 1 else 68.0), sub_h), f_sm)
	for sb in _side_btns:
		_set_btn_size_font(sb, Vector2(19.0 if tier == 0 else (22.0 if tier == 1 else 28.0), sub_h), f_sm)
	for hpb in _hair_part_btns:
		_set_btn_size_font(hpb, Vector2(34.0 if tier == 0 else (40.0 if tier == 1 else 48.0), sub_h), f_sm)
	for eb in _face_expr_btns:
		_set_btn_size_font(eb, Vector2(34.0 if tier == 0 else (40.0 if tier == 1 else 48.0), sub_h), f_sm)
	_set_btn_size_font(_btn_both_faces, Vector2(34.0 if tier == 0 else (40.0 if tier == 1 else 48.0), sub_h), f_sm)
	_set_btn_size_font(_btn_solo, Vector2(32.0 if tier == 0 else (38.0 if tier == 1 else 48.0), sub_h), f_sm)
	_set_btn_size_font(_btn_clear_ov, Vector2(32.0 if tier == 0 else (38.0 if tier == 1 else 48.0), sub_h), f_sm)

	if _paint_split != null:
		_paint_split.add_theme_constant_override("separation", 5 if tier == 0 else (6 if tier == 1 else 8))
	if _board != null:
		_board.custom_minimum_size = Vector2(96.0, 96.0) if _is_compact else Vector2(140.0, 140.0)
	if _side_tools != null:
		_side_tools.custom_minimum_size.x = 110.0 if tier == 0 else (124.0 if tier == 1 else 146.0)
		_side_tools.add_theme_constant_override("separation", 2 if tier == 0 else (4 if tier == 1 else 5))
	var t_bw := 48.0 if tier == 0 else (54.0 if tier == 1 else 64.0)
	var t_bh := 19.0 if tier == 0 else (21.0 if tier == 1 else 26.0)
	for tk: String in _tool_btns:
		_set_btn_size_font(_tool_btns[tk] as Button, Vector2(t_bw, t_bh), f_sm)
	for szb in _size_btns:
		_set_btn_size_font(szb, Vector2(31.0 if tier == 0 else (36.0 if tier == 1 else 42.0), 19.0 if tier == 0 else (20.0 if tier == 1 else 24.0)), f_sm)
	_set_btn_size_font(_btn_mirror, Vector2(t_bw, t_bh), f_sm)
	_set_btn_size_font(_btn_grid, Vector2(t_bw, t_bh), f_sm)
	if _picker != null:
		_picker.custom_minimum_size = Vector2(102.0 if tier == 0 else (116.0 if tier == 1 else 138.0), 18.0 if tier == 0 else (22.0 if tier == 1 else 26.0))
	if _chip_grid != null:
		_chip_grid.add_theme_constant_override("h_separation", 2 if tier == 0 else 3)
		_chip_grid.add_theme_constant_override("v_separation", 2 if tier == 0 else 3)
	var ch_sz := Vector2(18.0, 14.0) if tier == 0 else (Vector2(20.0, 18.0) if tier == 1 else Vector2(24.0, 22.0))
	for cb in _chip_btns:
		cb.custom_minimum_size = ch_sz
	for qb in _recent_btns:
		qb.custom_minimum_size = ch_sz

	# Footer sizing
	if _foot_row != null:
		_foot_row.add_theme_constant_override("separation", 5 if _is_compact else 8)
	if _name_lbl != null:
		_name_lbl.add_theme_font_size_override("font_size", f_md)
	if name_input != null:
		name_input.custom_minimum_size = Vector2(78.0 if tier == 0 else (96.0 if tier == 1 else 108.0), 24.0 if _is_compact else 28.0)
		name_input.add_theme_font_size_override("font_size", f_md)
	if confirm != null:
		confirm.custom_minimum_size = Vector2(80.0 if tier == 0 else (86.0 if tier == 1 else 92.0), 24.0 if _is_compact else 30.0)
	if copy_button != null:
		copy_button.custom_minimum_size = Vector2(62.0 if _is_compact else 74.0, 24.0 if _is_compact else 30.0)
	if cohab_button != null:
		cohab_button.custom_minimum_size = Vector2(62.0 if _is_compact else 74.0, 24.0 if _is_compact else 30.0)

	_sync_all_ui()
	if _board != null:
		_board.recalc_bounds(_uv)
	_update_camera()


func set_wardrobe_access(starter_only: bool, unlocked_ids: Dictionary = {}) -> void:
	_starter_only = starter_only
	_unlocked_ids = unlocked_ids.duplicate(true)


func show_wardrobe() -> void:
	_set_right_mode(0)


func dismiss_picker() -> bool:
	var closed_any := false
	if _selector != null and _selector.visible:
		_selector.hide()
		closed_any = true
	if _file_dlg != null and _file_dlg.visible:
		_file_dlg.hide()
		closed_any = true
	if _picker != null and _picker.get_popup() != null and _picker.get_popup().visible:
		_picker.get_popup().hide()
		closed_any = true
	return closed_any


func begin(reg: ValleyCharacterRegistry, cid: String, scene_path: String = "") -> void:
	maker = reg.character_maker() if reg != null else Maker.new()
	source_id = cid
	source_scene = scene_path
	set_wardrobe_access(false)
	var rec := reg.get_character_record(cid, false) if reg != null else {}
	var is_custom := (reg != null and not reg.is_builtin(cid) and not rec.is_empty())
	editing = is_custom
	if is_custom:
		var pr: Variant = rec.get("part_recipe", null)
		var parsed := Maker.read_recipe(pr) if pr is Dictionary else {}
		if parsed.is_empty():
			parsed = Maker.read_spec(rec.get("spec", {}) as Dictionary)
		recipe = parsed if not parsed.is_empty() else Bridge.default_maimai_recipe()
		original_name = String((rec.get("spec", {}) as Dictionary).get("name", cid))
	else:
		recipe = Bridge.default_maimai_recipe()
		original_name = SUGGESTIONS[absi(cid.hash()) % SUGGESTIONS.size()]
	original = recipe.duplicate(true)
	_load_book_from_recipe(recipe, cid if is_custom else "clover")
	name_input.text = original_name
	copy_button.visible = editing
	cohab_button.visible = true
	_set_right_mode(0)
	show()


func begin_isle_player(
	p_maker: Maker,
	initial_recipe: Dictionary,
	p_display_name: String,
	p_starter_only: bool = true,
	p_unlocked_ids: Dictionary = {}
) -> void:
	maker = p_maker if p_maker != null else Maker.new()
	source_id = "isle_player_live"
	source_scene = ""
	editing = true
	set_wardrobe_access(p_starter_only, p_unlocked_ids)
	var clean_r := Maker.read_recipe(initial_recipe) if not initial_recipe.is_empty() else {}
	if clean_r.is_empty():
		clean_r = Bridge.default_maimai_recipe()
	var clean_name := p_display_name.strip_edges()
	if clean_name.is_empty():
		clean_name = "麦麦"
	original_name = clean_name
	name_input.text = clean_name
	recipe = clean_r.duplicate(true)
	original = clean_r.duplicate(true)
	_load_book_from_recipe(recipe, "clover")
	copy_button.visible = false
	cohab_button.visible = false
	_set_right_mode(0)
	show()


func _load_book_from_recipe(r: Dictionary, cid: String = "") -> void:
	_end_input()
	book = Bridge.book_from_recipe(r, cid)
	actor.apply_book(book)
	actor.set_expression(2)
	actor.mode = 0
	_solo = false
	_layer = "face"
	_part = "睁眼"
	_side = 0
	_pitch_deg = StageCtrl.PITCH
	_orient(DEFAULT_YAW_DEG)
	actor.painting_mode = (_right_mode == 1)
	_sync_recipe_from_book()
	_update_grid()
	_sync_all_ui()
	_update_camera()


func _sync_recipe_from_book() -> void:
	recipe = Bridge.recipe_from_book(book, recipe)


func _set_right_mode(m: int) -> void:
	_right_mode = clampi(m, 0, 1)
	if actor != null:
		actor.painting_mode = (_right_mode == 1)
	if _style_page != null:
		_style_page.visible = (_right_mode == 0)
	if _paint_page != null:
		_paint_page.visible = (_right_mode == 1)
	if _tab_style != null:
		_style_btn(_tab_style, "active" if _right_mode == 0 else "off")
	if _tab_paint != null:
		_style_btn(_tab_paint, "active" if _right_mode == 1 else "off")
	if _right_mode == 1 and _board != null:
		_board.recalc_bounds(_uv)


func _process(delta: float) -> void:
	if not visible:
		return
	if not _painting_model and actor != null:
		actor.pose(delta)


func _update_camera() -> void:
	if stage_ctrl == null or actor == null:
		return
	actor.set_pixel_perfect_mode(not stage_ctrl.detail, _pitch_deg)
	var dh: float = float(actor.metrics.get("body_h", 8.0)) - 8.0
	var ys: float = actor.scale.y
	var center := Vector3(0.0, (1.42 + dh * 0.52 * Patch.UNIT_M) * ys, 0.0)
	var dist := 3.45 + dh * 0.14
	if _zoom and stage_ctrl.detail:
		if _layer in ["face", "hair", "hat"] or (_layer == "skin" and _part == "头部"):
			center.y = 1.54 + dh * Patch.UNIT_M
			dist = 1.92
		else:
			center.y = (0.64 if _layer != "shoes" else 0.30) + dh * 0.35 * Patch.UNIT_M
			dist = 1.68 + dh * 0.12
	stage_ctrl.frame(_pitch_deg, _zoom, center, dist)
	if _btn_render != null:
		_btn_render.text = "精细" if stage_ctrl.detail else "像素"
	if _btn_zoom != null:
		_btn_zoom.text = "还原" if _zoom else "放大"


func _set_model_draw(en: bool) -> void:
	_model_draw = en
	_sync_all_ui()


func _toggle_render_mode() -> void:
	stage_ctrl.detail = not stage_ctrl.detail
	if not stage_ctrl.detail:
		_pitch_deg = StageCtrl.PITCH
	_update_camera()


func _toggle_zoom() -> void:
	_zoom = not _zoom
	_update_camera()


func _nearest_yaw_step(deg: float) -> int:
	var best_i := 0
	var best_d := 999.0
	for i in range(YAW_STEPS.size()):
		var d := absf(wrapf(deg - YAW_STEPS[i], -180.0, 180.0))
		if d < best_d:
			best_d = d
			best_i = i
	return best_i


func _orient(deg: float) -> void:
	_yaw = deg
	actor.rotation_degrees.y = _yaw
	if _btn_turn != null:
		_btn_turn.text = HEADINGS[_nearest_yaw_step(_yaw)]


func _rotate_to(deg: float, animate: bool) -> void:
	if _turn_tween != null:
		_turn_tween.kill()
	if animate and is_inside_tree():
		_turn_tween = create_tween()
		_turn_tween.tween_method(_orient, _yaw, _yaw + wrapf(deg - _yaw, -180.0, 180.0), 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		_orient(deg)


func _rotate_step(dir_s: int) -> void:
	_rotate_to(YAW_STEPS[posmod(_nearest_yaw_step(_yaw) + dir_s, YAW_STEPS.size())], true)


func _front_view() -> void:
	_pitch_deg = StageCtrl.PITCH
	_zoom = false
	_rotate_to(DEFAULT_YAW_DEG, true)
	_update_camera()


func _cycle_pose() -> void:
	actor.mode = (actor.mode + 1) % POSES.size()
	if _btn_pose != null:
		_btn_pose.text = POSES[actor.mode]


func _apply_preset(idx: int) -> void:
	_end_input()
	book.apply_preset(idx)
	actor.refresh()
	_solo = false
	_ensure_visible_selection()
	_sync_recipe_from_book()
	_update_grid()
	_sync_all_ui()
	_update_camera()
	if message != null:
		message.text = String(P.PRESETS[idx]["name"])


func _select_style(idx: int, key: String) -> void:
	_end_input()
	if int(book.settings.get(key, -1)) != idx:
		book.style(key, idx)
		actor.refresh(key)
	_sync_recipe_from_book()
	_ensure_visible_selection()
	_update_grid()
	_sync_all_ui()
	_update_camera()


func _cycle_slot(key: String, delta_i: int) -> void:
	var opts: Array = P.OPTIONS[key]
	var cur := int(book.settings.get(key, 0))
	_select_style(posmod(cur + delta_i, opts.size()), key)


func _open_popup_menu(anchor: Control, items: Array, cur_idx: int, cb: Callable) -> void:
	_end_input()
	_selector.clear()
	_menu_cb = cb
	for i in range(items.size()):
		var prefix := "✓ " if i == cur_idx else "   "
		_selector.add_item(prefix + String(items[i]), i)
	_selector.reset_size()
	var gpos := anchor.global_position + Vector2(0.0, anchor.size.y + 2.0)
	_selector.position = Vector2i(gpos)
	_selector.popup()


func _open_slot_menu(key: String) -> void:
	var anchor: Control = _slot_btns.get(key) as Control
	if anchor == null:
		return
	_open_popup_menu(anchor, P.OPTIONS[key] as Array, int(book.settings.get(key, 0)), _select_style.bind(key))


func _pick_skin_tone(idx: int) -> void:
	_end_input()
	book.recolor(true, Color(String(P.TONES[idx])))
	actor.repaint("skin", _part)
	_sync_recipe_from_book()
	_sync_all_ui()


func _pick_hair_dye(idx: int) -> void:
	_end_input()
	book.recolor(false, Color(String(P.DYES[idx])))
	actor.repaint("hair", _part)
	_sync_recipe_from_book()
	_sync_all_ui()


func _visible_parts() -> Array:
	if _layer in ["skin", "face"]:
		return (P.MAP[_layer] as Dictionary).keys()
	if _layer == "hair":
		var out: Array = []
		for p_name: String in P.PARTS:
			if P.enabled(p_name, int(book.settings[P.hair_slot(p_name)])):
				out.append(p_name)
		return out
	var names: Array = []
	for node_v in actor.clothes.get(_layer, []):
		var mi := node_v as MeshInstance3D
		if mi != null and mi.has_meta("faces"):
			var f_arr: Array = mi.get_meta("faces")
			if not f_arr.is_empty():
				var title := String((f_arr[0] as Array)[4])
				if title not in names:
					names.append(title)
	return names


func _ensure_visible_selection() -> void:
	var names := _visible_parts()
	if names.is_empty():
		_layer = "face"
		_part = String((_focus["face"] as Array)[0])
		_side = 0
	elif _part not in names:
		_part = String(names[0])
		_side = 0


func _select_layer(k: String) -> void:
	_end_input()
	if k in P.Wardrobe.EMPTY and int(book.settings[k]) == int(P.Wardrobe.EMPTY[k]):
		_open_slot_menu(k)
		return
	if k == "hair" and (book.images["hair"] as Image).is_invisible():
		_open_slot_menu("bangs")
		return
	_solo = (k == "skin")
	_layer = k
	_part = String((_focus[k] as Array)[0])
	_side = int((_focus[k] as Array)[1])
	_ensure_visible_selection()
	_change_region(true)


func _open_part_menu() -> void:
	var names := _visible_parts()
	if names.is_empty():
		return
	_open_popup_menu(_part_btn, names, names.find(_part), func(i: int) -> void:
		_part = String(names[i])
		_side = 0
		_change_region(true)
	)


func _set_side(s: int) -> void:
	_side = clampi(s, 0, 5)
	_change_region(true)


func _select_hair_part(idx: int) -> void:
	var p_name: String = P.PARTS[idx]
	var slot_k := P.hair_slot(p_name)
	if not P.enabled(p_name, int(book.settings[slot_k])):
		_open_popup_menu(_hair_part_btns[idx], P.OPTIONS[slot_k] as Array, int(book.settings[slot_k]), _select_style.bind(slot_k))
		return
	if _part == "头顶":
		_solo = false
	_part = p_name
	_side = 0
	_change_region(true)


func _set_face_expr(expr_i: int) -> void:
	_end_input()
	actor.set_expression(expr_i)
	_part = "闭眼" if expr_i == 1 else "睁眼"
	_side = 0
	_change_region(false)


func _toggle_both_faces() -> void:
	book.both_faces = not book.both_faces
	_sync_all_ui()


func _toggle_solo() -> void:
	_solo = not _solo
	_sync_all_ui()


func _clear_active_region() -> void:
	_end_input()
	book.clear_region(_layer, _uv)
	actor.repaint(_layer, _part)
	_sync_recipe_from_book()
	_sync_all_ui()


func _change_region(turn_cam: bool) -> void:
	_focus[_layer] = [_part, _side]
	_update_grid()
	if turn_cam:
		var side_yaws: Array[float] = [0.0, 180.0, -90.0, 90.0, 0.0, 0.0]
		var target_y := side_yaws[_side]
		_pitch_deg = [-13.0, -13.0, -10.0, -10.0, -81.0, 77.0][_side]
		if _layer == "hair":
			var p_i := P.PARTS.find(_part)
			target_y = [0.0, 90.0, 180.0, 0.0, 40.0][maxi(0, p_i)]
			_pitch_deg = -81.0 if _part == "头顶" else -16.0
		elif _layer == "back" and _side == 0:
			target_y = 145.0
		if not stage_ctrl.detail and ((_layer == "hair" and _part != "头顶") or (_layer != "hair" and _side < 4)):
			_pitch_deg = StageCtrl.PITCH
		if _layer == "skin":
			_solo = true
		if _layer == "hair" and _part == "头顶":
			_solo = true
		if _layer == "bottom" and int(book.settings["top"]) in P.FULL_DRESS_TOPS:
			_solo = true
		_rotate_to(target_y, true)
	_sync_all_ui()
	_update_camera()


func _update_grid() -> void:
	_uv = P.rect(_layer, _part, _side)
	if _layer == "hair" and book.bases.has("hair"):
		var active: Rect2i = (book.bases["hair"] as Image).get_region(_uv).get_used_rect()
		if active.has_area():
			_uv = Rect2i(_uv.position + active.position, active.size)
	if _board != null:
		_board.hover_px = Vector2i(-1, -1)
		_board.recalc_bounds(_uv)


func _set_tool(t: String) -> void:
	_tool = t
	_sync_all_ui()


func _set_radius(r: int) -> void:
	_radius = clampi(r, 0, 2)
	_sync_all_ui()


func _toggle_mirror() -> void:
	_mirror = not _mirror
	_sync_all_ui()


func _toggle_grid() -> void:
	_grid = not _grid
	_sync_all_ui()


func _set_brush(c: Color) -> void:
	_brush = Color8(c.r8, c.g8, c.b8)
	if _picker != null:
		_picker.color = _brush
	if _tool in ["pick", "erase"]:
		_tool = "brush"
	_sync_all_ui()


func _pick_chip(idx: int) -> void:
	if idx >= 0 and idx < _palette_colors.size():
		_set_brush(_palette_colors[idx])


func _pick_recent(idx: int) -> void:
	if idx >= 0 and idx < _recent.size():
		_set_brush(_recent[idx])


func _sync_all_ui() -> void:
	if _btn_spin != null:
		_style_btn(_btn_spin, "active" if not _model_draw else "paper")
	if _btn_draw != null:
		_style_btn(_btn_draw, "active" if _model_draw else "paper")
	if undo != null:
		undo.disabled = book.past.is_empty()
	if redo != null:
		redo.disabled = book.future.is_empty()
	if _btn_pose != null:
		_btn_pose.text = POSES[actor.mode]

	for pi in range(_preset_btns.size()):
		var p_set: Dictionary = P.PRESETS[pi]["settings"]
		var matched := true
		for pk: String in p_set:
			if pk != "ratio" and int(book.settings.get(pk, -1)) != int(p_set[pk]):
				matched = false
				break
		_style_btn(_preset_btns[pi], "light" if matched else "paper")

	for ri in range(_ratio_btns.size()):
		_style_btn(_ratio_btns[ri], "active" if int(book.settings.get("ratio", 0)) == ri else "paper")
	for si in range(_skin_btns.size()):
		var sc := Color(String(P.TONES[si]))
		_tint_swatch(_skin_btns[si], sc, book.tone.to_rgba32() == sc.to_rgba32())
	for hi in range(_hair_dye_btns.size()):
		var hc := Color(String(P.DYES[hi]))
		_tint_swatch(_hair_dye_btns[hi], hc, book.dye.to_rgba32() == hc.to_rgba32())
	for sk: String in _slot_btns:
		var opts: Array = P.OPTIONS[sk]
		var idx := clampi(int(book.settings.get(sk, 0)), 0, opts.size() - 1)
		(_slot_btns[sk] as Button).text = String(opts[idx])

	for lk: String in _layer_btns:
		_style_btn(_layer_btns[lk] as Button, "active" if lk == _layer else "off")
	var show_sides := _layer not in ["hair", "face"]
	if _part_btn != null:
		_part_btn.visible = show_sides
		_part_btn.text = _part
	for si in range(_side_btns.size()):
		_side_btns[si].visible = show_sides
		_style_btn(_side_btns[si], "light" if _side == si else "paper")
	for hi in range(_hair_part_btns.size()):
		var p_name: String = P.PARTS[hi]
		var slot_k := P.hair_slot(p_name)
		var avail := P.enabled(p_name, int(book.settings[slot_k]))
		_hair_part_btns[hi].visible = (_layer == "hair")
		_hair_part_btns[hi].text = p_name if avail else ("+" + p_name)
		_style_btn(_hair_part_btns[hi], "light" if _part == p_name else "paper")
	for ei in range(_face_expr_btns.size()):
		_face_expr_btns[ei].visible = (_layer == "face")
		_style_btn(_face_expr_btns[ei], "light" if actor.expression == ei else "paper")
	if _btn_both_faces != null:
		_btn_both_faces.visible = (_layer == "face")
		_style_btn(_btn_both_faces, "active" if book.both_faces else "paper")
	if _btn_solo != null:
		_style_btn(_btn_solo, "active" if _solo else "paper")

	for tk: String in _tool_btns:
		_style_btn(_tool_btns[tk] as Button, "active" if _tool == tk else "paper")
	for ri in range(_size_btns.size()):
		_style_btn(_size_btns[ri], "light" if _radius == ri else "paper")
	if _btn_mirror != null:
		_style_btn(_btn_mirror, "light" if _mirror else "paper")
	if _btn_grid != null:
		_style_btn(_btn_grid, "light" if _grid else "paper")

	actor.isolated = _layer if _solo else ""
	actor.show_layers()
	_refresh_palette()
	if _board != null:
		_board.queue_redraw()


func _refresh_palette() -> void:
	_palette_colors.clear()
	var counts: Dictionary = {}
	var img: Image = book.images.get(_layer) as Image
	if img != null and _uv.has_area():
		for y in range(_uv.position.y, _uv.end.y):
			for x in range(_uv.position.x, _uv.end.x):
				var v := img.get_pixel(x, y)
				if v.a > 0.5:
					counts[v] = int(counts.get(v, 0)) + 1
	var arr: Array = counts.keys()
	arr.sort_custom(func(a: Color, b: Color) -> bool: return int(counts[a]) > int(counts[b]))
	for c_v in arr.slice(0, 10):
		_palette_colors.append(c_v as Color)
	for hex_s: String in PALETTE:
		var c := Color(hex_s)
		if c not in _palette_colors:
			_palette_colors.append(c)
	for ci in range(_chip_btns.size()):
		if ci < _palette_colors.size():
			var c := _palette_colors[ci]
			_tint_swatch(_chip_btns[ci], c, c.to_rgba32() == _brush.to_rgba32())
	for qi in range(_recent_btns.size()):
		_recent_btns[qi].visible = (qi < _recent.size())
		if _recent_btns[qi].visible:
			_tint_swatch(_recent_btns[qi], _recent[qi], false)


func _history(is_redo: bool) -> void:
	_end_input()
	if not book.undo(is_redo):
		return
	actor.refresh()
	_ensure_visible_selection()
	_sync_recipe_from_book()
	_change_region(false)


func _end_input() -> void:
	actor.editing_face = false
	_rotate_drag = false
	_drawing = false
	_painting_model = false
	_press_btn = 0
	if book.commit():
		if _stroke_tool in ["brush", "fill"]:
			_recent.erase(_brush)
			_recent.push_front(_brush)
			if _recent.size() > 5:
				_recent.pop_back()
		_sync_recipe_from_book()
		_sync_all_ui()


func _model_hit(stage_local: Vector2) -> Dictionary:
	var cell := stage_ctrl.pixel_at(stage_local)
	var hit := Patch.pick(actor.surfaces, book.images, cam.project_ray_origin(cell), cam.project_ray_normal(cell))
	if String(hit.get("key", "")) == "skin" and String(hit.get("part", "")) == "头部" and int(hit.get("side", -1)) == 0 and actor.isolated != "skin":
		hit["key"] = "face"
		hit["part"] = String((_focus["face"] as Array)[0])
		hit["pixel"] = (hit["pixel"] as Vector2i) + P.rect("face", String(hit["part"])).position - P.rect("skin", "头部").position
	return hit


func _on_sheet(hit: Dictionary) -> bool:
	return String(hit.get("key", "")) == _layer and String(hit.get("part", "")) == _part and int(hit.get("side", -1)) == _side


func _focus_hit(hit: Dictionary) -> void:
	if _on_sheet(hit):
		return
	_layer = String(hit["key"])
	_part = String(hit["part"])
	_side = int(hit["side"])
	_focus[_layer] = [_part, _side]
	_update_grid()
	_sync_all_ui()


func _mark_pixel(p: Vector2i) -> void:
	if not _uv.has_point(p) or not book.editable(_layer, p):
		book.origin = Vector2i(-1, -1)
		return
	if p == book.origin:
		return
	book.stroke(_layer, _uv, p, _stroke_tool, _brush, _mirror, _radius)
	if book.edited:
		actor.repaint(_layer, _part)
		if _board != null:
			_board.queue_redraw()


func _on_stage_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.pressed:
			if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				if (mb.button_index == MOUSE_BUTTON_WHEEL_UP) != _zoom:
					_toggle_zoom()
				return
			if mb.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
				return
			var hit := _model_hit(mb.position)
			var pick_now := mb.alt_pressed or _tool == "pick"
			var spin_now := mb.button_index == MOUSE_BUTTON_MIDDLE or Input.is_key_pressed(KEY_SPACE)
			if spin_now or hit.is_empty() or (not _model_draw and not pick_now and mb.button_index == MOUSE_BUTTON_LEFT):
				_rotate_to(_yaw, false)
				_rotate_drag = true
				_drag_btn = mb.button_index
				_drag_begin = mb.position
				_drag_last = mb.position
				_drag_moved = spin_now
				return
			if mb.button_index == MOUSE_BUTTON_MIDDLE or String(hit.get("key", "")).is_empty():
				return
			_rotate_to(_yaw, false)
			_focus_hit(hit)
			var pt: Vector2i = hit["pixel"]
			if pick_now:
				var c := (book.images[_layer] as Image).get_pixelv(pt)
				if c.a < 0.5 and _layer == "face":
					c = (book.images["skin"] as Image).get_pixelv(P.rect("skin", "头部").position + pt - _uv.position)
				if c.a > 0.5:
					_set_brush(c)
				return
			_stroke_tool = "erase" if mb.button_index == MOUSE_BUTTON_RIGHT else _tool
			_press_btn = mb.button_index
			_drawing = true
			_painting_model = true
			if _layer == "face":
				actor.editing_face = true
				if actor.expression == 2 and actor.closed:
					actor.set_expression(2)
			book.begin()
			_mark_pixel(pt)
		else:
			if _rotate_drag and mb.button_index == _drag_btn:
				if not _drag_moved and mb.position.distance_to(_drag_begin) < 4.0:
					var hit2 := _model_hit(mb.position)
					if not String(hit2.get("key", "")).is_empty():
						_focus_hit(hit2)
				_end_input()
			elif _drawing and _painting_model and mb.button_index == _press_btn:
				_end_input()
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if _rotate_drag:
			if not _drag_moved and mm.position.distance_to(_drag_begin) < 4.0:
				return
			_drag_moved = true
			var delta_m := mm.position - _drag_last
			_orient(_yaw + delta_m.x * 0.62)
			_pitch_deg = clampf(_pitch_deg - delta_m.y * 0.42, -88.0, 83.0)
			_drag_last = mm.position
			_update_camera()
		elif _drawing and _painting_model and _stroke_tool != "fill":
			var hit3 := _model_hit(mm.position)
			_mark_pixel(hit3["pixel"] if _on_sheet(hit3) else Vector2i(-1, -1))


func _on_board_gui_input(ev: InputEvent) -> void:
	if _board == null:
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.pressed:
			if mb.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
				return
			var pt := _board.pixel_at(mb.position, _uv)
			if not _uv.has_point(pt):
				return
			if mb.alt_pressed or _tool == "pick":
				var c := (book.images[_layer] as Image).get_pixelv(pt)
				if c.a < 0.5 and _layer == "face":
					c = (book.images["skin"] as Image).get_pixelv(P.rect("skin", "头部").position + pt - _uv.position)
				if c.a > 0.5:
					_set_brush(c)
				return
			_stroke_tool = "erase" if mb.button_index == MOUSE_BUTTON_RIGHT else _tool
			_press_btn = mb.button_index
			_drawing = true
			_painting_model = false
			if _layer == "face":
				actor.editing_face = true
			book.begin()
			_mark_pixel(pt)
		else:
			if _drawing and not _painting_model and mb.button_index == _press_btn:
				_end_input()
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		var pt := _board.pixel_at(mm.position, _uv)
		if _uv.has_point(pt) and not book.editable(_layer, pt):
			pt = Vector2i(-1, -1)
		if _board.hover_px != pt:
			_board.hover_px = pt
			_board.queue_redraw()
		if _drawing and not _painting_model and _stroke_tool != "fill":
			_mark_pixel(pt)


func _open_import_file() -> void:
	_end_input()
	_file_dlg.popup_centered_ratio(0.65)


func _on_files_dropped(paths: PackedStringArray) -> void:
	if not visible:
		return
	_end_input()
	var loaded := ""
	for p in paths:
		var k := book.import_file(p)
		if not k.is_empty():
			loaded = k
	if loaded.is_empty():
		if message != null:
			message.text = "格式不匹配"
		return
	actor.refresh()
	_layer = loaded
	if _layer == "face":
		actor.set_expression(2)
		_focus["face"] = ["睁眼", 0]
	_part = String((_focus[_layer] as Array)[0])
	_side = int((_focus[_layer] as Array)[1])
	_ensure_visible_selection()
	_solo = false
	_sync_recipe_from_book()
	_change_region(true)
	if message != null:
		message.text = "已导入" + String(P.TITLES[_layer])


func _open_export_menu() -> void:
	var names: Array[String] = []
	for k: String in Book.LAYERS:
		names.append("导出" + String(P.TITLES[k]))
	names.append("导出全部图层")
	_open_popup_menu(_btn_export, names, Book.LAYERS.find(_layer), _export_by_idx)


func _export_by_idx(idx: int) -> void:
	_end_input()
	var dest := OS.get_user_data_dir().path_join("voxel_exports")
	DirAccess.make_dir_recursive_absolute(dest)
	var targets: Array = Book.LAYERS if idx >= Book.LAYERS.size() else [Book.LAYERS[idx]]
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var ok_cnt := 0
	for k_v in targets:
		var k := String(k_v)
		var out_p := dest.path_join("%s_%s.png" % [String(P.TITLES[k]), stamp])
		if book.export_layer(k).save_png(out_p) == OK:
			ok_cnt += 1
	if message != null:
		message.text = "已导出 %d 张" % ok_cnt


func _open_reset_menu() -> void:
	var items := ["清除当前叠画", "还原默认麦麦", "清空脸部表情", "取下全部头发"]
	_open_popup_menu(_btn_reset, items, -1, _apply_reset_choice)


func _apply_reset_choice(which: int) -> void:
	_end_input()
	book.begin()
	match which:
		1:
			book.restore(Book.new().snapshot())
			_layer = "face"
			_part = "睁眼"
			actor.set_expression(2)
			_solo = false
		2:
			book.images["face"] = P.blank("face")
			_layer = "face"
			_part = "睁眼"
			actor.set_expression(0)
		3:
			for sk: String in P.HAIR_SLOTS:
				book.stash(sk)
				book.settings[sk] = 0 if sk == "locks" else (P.OPTIONS[sk] as Array).size() - 1
			book.overlays["hair"] = P.blank("hair")
			book.rebuild("hair")
		_:
			if _layer == "skin":
				book.tone = Color(String(P.TONES[0]))
				book.images["skin"] = P.bare(book.tone)
			elif _layer == "face":
				book.images["face"] = P.faces()
			elif book.overlays.has(_layer):
				book.overlays[_layer] = P.blank(_layer)
				book.rebuild(_layer)
	book.edited = true
	book.commit()
	actor.refresh()
	_ensure_visible_selection()
	_sync_recipe_from_book()
	_change_region(false)


func _on_apply(make_copy: bool) -> void:
	_end_input()
	var disp := name_input.text.strip_edges() if name_input != null else ""
	if disp.is_empty():
		if message != null:
			message.text = "请先填写名字"
		return
	_sync_recipe_from_book()
	hide()
	applied.emit(recipe.duplicate(true), disp, make_copy)


func _on_apply_cohab() -> void:
	_end_input()
	var disp := name_input.text.strip_edges() if name_input != null else ""
	if disp.is_empty():
		if message != null:
			message.text = "请先填写名字"
		return
	_sync_recipe_from_book()
	hide()
	applied_cohab.emit(recipe.duplicate(true), disp)


func _on_cancel() -> void:
	_end_input()
	dismiss_picker()
	hide()
	canceled.emit()
