extends PanelContainer
## MaiValley 角色工坊 · 千禧像素硬件风可视化角色自定义与 2D+3D 体素手绘工坊。
## - 左侧：纯正面默认 3D 实时展示台（造型模式左键直接流畅旋转、手绘模式支持 3D 直绘、自动镜头聚焦与姿态预览）
## - 右侧：四页千禧图标页签 [基础 / 发型 / 穿搭 / 手绘]：
##     * 基础：头身比滑条、7 档肤色、8 组双色像素瞳色、5 档腮红与眨眼表情试看
##     * 发型：顶部 9 色发色条 + [前发/侧发/后发/发束] 实时同色体素缩略图 4×2 卡片网格 + 翻页条
##     * 穿搭：[上装/下装/鞋子/头饰/背饰/配饰] 实时体素单品缩略图 4×2 卡片网格（严格遵循衣橱拥有权限）
##     * 手绘：完整 8 图层 2D+3D 体素像素画板、智能提取色板与 PNG 导入导出

signal canceled
signal applied(recipe: Dictionary, display_name: String, make_copy: bool)
signal applied_cohab(recipe: Dictionary, display_name: String)

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const Thumbs = preload("res://scripts/isle/ui/isle_character_studio_thumbs.gd")
const ColorPickerPop = preload("res://scripts/isle/ui/isle_millennium_color_picker.gd")
const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Book = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Actor = preload("res://scripts/voxel_character/voxel_actor_rig.gd")
const Patch = preload("res://scripts/voxel_character/voxel_patch_mesh.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const StageCtrl = preload("res://scripts/voxel_character/voxel_studio_stage.gd")
const McSkinImporter = preload("res://scripts/voxel_character/voxel_mc_skin_importer.gd")

const PALETTE: Array[String] = [
	"422932", "724336", "c07352", "f99852", "ffce85",
	"fff0c4", "fffdf4", "efb5ae", "e77a7a", "bc4452",
	"812b44", "754da2", "d99ada", "48528e", "447ab7",
	"77c8e3", "366756", "579d79", "a4cc79", "e6dc7a",
]
const HEADINGS: Array[String] = ["正面", "右前", "右侧", "右后", "背面", "左后", "左侧", "左前"]
const POSES: Array[String] = ["站立", "走路", "挥右手", "欢呼", "坐下", "挥左手"]
const DEFAULT_YAW_DEG := 0.0
const YAW_STEPS: Array[float] = [0.0, 36.0, 68.0, 134.0, 180.0, -134.0, -68.0, -36.0]

const TOP_TABS: Array[Dictionary] = [
	{"id": "base", "label": "基础", "icon": "users"},
	{"id": "hair", "label": "发型", "icon": "scissors"},
	{"id": "wardrobe", "label": "穿搭", "icon": "shirt"},
	{"id": "paint", "label": "手绘", "icon": "shirt_pen"},
]
const HAIR_SUBTABS: Array[Dictionary] = [
	{"slot": "bangs", "label": "前发"},
	{"slot": "sides", "label": "侧发"},
	{"slot": "rear", "label": "后发"},
	{"slot": "locks", "label": "发束"},
]
const WARDROBE_SUBTABS: Array[Dictionary] = [
	{"slot": "top", "label": "上装", "icon": "shirt"},
	{"slot": "bottom", "label": "下装", "icon": "pants"},
	{"slot": "shoes", "label": "鞋子", "icon": "shoes"},
	{"slot": "hat", "label": "头饰", "icon": "hat"},
	{"slot": "back", "label": "背饰", "icon": "wear_back"},
	{"slot": "pin", "label": "配饰", "icon": "hair_bow"},
]
const TOOL_IDS: Array[String] = ["brush", "erase", "fill", "pick"]
const PAINT_ICONS := {"brush": "paint_brush", "erase": "paint_eraser", "fill": "paint_fill", "pick": "paint_pick"}
const TOOL_LABELS: Array[String] = ["画笔", "橡皮", "填充", "取色"]
const SIDE_SHORT: Array[String] = ["前", "背", "左", "右", "顶", "底"]
const GROOMING_PAINT_LAYERS: Array[String] = ["face", "skin", "hair"]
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
var confirm: MBtn = null
var copy_button: MBtn = null
var cohab_button: MBtn = null
var undo: MBtn = null
var redo: MBtn = null

var _starter_only: bool = false
var _allow_full_wardrobe: bool = false
var _source_tag: String = ""
var _unlocked_ids: Dictionary = {}
var _choices: Dictionary = {}
var _is_compact: bool = false
var _layout_tier: int = 2 # 0 = tiny (<=580x380), 1 = compact (<=760x480), 2 = full (>760)
var _right_mode: int = 0 # 0 = 造型 (tabs 0..2), 1 = 手绘 (tab 3)
var _tab_idx: int = 0 # 0 = 基础, 1 = 发型, 2 = 穿搭, 3 = 手绘
var _last_style_tab: int = 0
var _hair_slot: String = "bangs"
var _wardrobe_slot: String = "top"
var _hair_page: int = 0
var _wardrobe_page: int = 0
var _tab_anim_t: float = 1.0
var _focus_phase: float = 0.0
var _name_sug_idx: int = 0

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
var _focus_zone: String = "full" # "full" | "face" | "head" | "hat" | "pin" | "torso" | "bottom" | "shoes" | "back"
var _cam_focus_y: float = 1.42
var _cam_detail_dist: float = 3.45
var _focus_tween: Tween = null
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
var _title_spacer: Control = null
var _body_row: HBoxContainer = null
var _left_col: VBoxContainer = null
var _stage_frame: _StageBezel = null
var _stage_overlay: _StageOverlay = null
var _turn_row: HBoxContainer = null
var _btn_turn_l: MBtn = null
var _btn_turn: MBtn = null
var _btn_turn_r: MBtn = null
var _btn_pose: MBtn = null
var _right_col: VBoxContainer = null
var _mode_row: HBoxContainer = null
var _tab_btns: Array[MBtn] = []
var _style_canvas: _StudioStyleCanvas = null
var _paint_page: _StudioPaintPanel = null
var _foot_row: HBoxContainer = null
var _name_lbl: Label = null
var _btn_rand_name: MBtn = null
var _board: _VoxelPixelBoard = null
var _color_picker: ColorPickerPop = null
var _cp_target: String = ""
var _cp_start_snap: Dictionary = {}
var _cp_dirty: bool = false

var _btn_random: MBtn = null
var _btn_more: MBtn = null
var _btn_close: MBtn = null

var _selector: _MillenniumPopupMenu = null
var _file_dlg: Node = null
var _menu_cb: Callable = Callable()
var _web_png_cb: Variant = null


# =============================================================================
# Bespoke Rounded Millennium Floating Menu (replaces native Godot PopupMenu!)
# =============================================================================
class _MillenniumPopupMenu extends Control:
	signal item_selected(idx: int)

	var _items: Array = []
	var _cur_idx: int = -1
	var _menu_rect: Rect2 = Rect2()
	var _item_rects: Array[Dictionary] = [] # [{idx, rect, label, is_cur}]
	var _sep_ys: Array[float] = []
	var _kstate: M.KeycapState = M.KeycapState.new()
	var _pop_elapsed: float = 1.0
	var _pop_origin_off: Vector2 = Vector2.ZERO

	func _init() -> void:
		visible = false
		top_level = true
		z_index = 180
		mouse_filter = Control.MOUSE_FILTER_STOP
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		set_anchors_preset(Control.PRESET_FULL_RECT)
		set_process(false)
		visibility_changed.connect(func() -> void:
			if not visible:
				set_process(false)
				modulate.a = 1.0
		)

	func open_at(gpos: Vector2, items: Array, cur_idx: int) -> void:
		_items = items.duplicate()
		_cur_idx = cur_idx
		_kstate.reset(self)
		var vp_sz := get_viewport_rect().size
		if vp_sz.x < 10.0 or vp_sz.y < 10.0:
			vp_sz = Vector2(660.0, 414.0)
		position = Vector2.ZERO
		size = vp_sz

		var max_tw := 88.0
		for raw_it in _items:
			var s := String(raw_it)
			if s != "---":
				max_tw = maxf(max_tw, M.measure_text_px(s, 12))
		var pad := 6.0
		var row_h := 24.0
		var row_gap := 3.0
		var sep_h := 7.0
		var has_check := (_cur_idx >= 0)
		var mw := clampf(roundf(max_tw + pad * 2.0 + (34.0 if has_check else 22.0)), 112.0, minf(220.0, vp_sz.x - 16.0))
		var total_h := pad * 2.0
		for i in range(_items.size()):
			var s := String(_items[i])
			if s == "---":
				total_h += sep_h
			else:
				total_h += row_h
				if i + 1 < _items.size() and String(_items[i + 1]) != "---":
					total_h += row_gap
		var mh := minf(total_h, vp_sz.y - 16.0)
		var mx := clampf(roundf(gpos.x), 8.0, maxf(8.0, vp_sz.x - mw - 8.0))
		var my := clampf(roundf(gpos.y), 8.0, maxf(8.0, vp_sz.y - mh - 8.0))
		_menu_rect = Rect2(mx, my, mw, mh)

		_item_rects.clear()
		_sep_ys.clear()
		var y_cur := my + pad
		for i in range(_items.size()):
			var s := String(_items[i])
			if s == "---":
				_sep_ys.append(roundf(y_cur + sep_h * 0.5))
				y_cur += sep_h
			else:
				_item_rects.append({
					"idx": i,
					"label": s,
					"is_cur": (i == _cur_idx),
					"rect": Rect2(mx + pad, y_cur, mw - pad * 2.0, row_h),
				})
				y_cur += row_h
				if i + 1 < _items.size() and String(_items[i + 1]) != "---":
					y_cur += row_gap

		var dv := gpos - _menu_rect.get_center()
		_pop_origin_off = (dv.normalized() * 4.0).round() if dv.length_squared() > 1.0 else Vector2(0.0, -4.0)
		visible = true
		if DisplayServer.get_name() == "headless" or not is_inside_tree():
			_pop_elapsed = IsleMotionScript.POPOVER_DUR_S
			modulate.a = 1.0
			set_process(false)
		else:
			_pop_elapsed = 0.0
			modulate.a = 0.0
			set_process(true)
		UI.play_sfx("tab", self)
		queue_redraw()

	func _process(delta: float) -> void:
		if not visible:
			modulate.a = 1.0
			set_process(false)
			return
		_pop_elapsed = minf(IsleMotionScript.POPOVER_DUR_S, _pop_elapsed + delta)
		var u := clampf(_pop_elapsed / IsleMotionScript.POPOVER_DUR_S, 0.0, 1.0)
		modulate.a = IsleMotionScript.ease_out_ui(u)
		queue_redraw()
		if _pop_elapsed >= IsleMotionScript.POPOVER_DUR_S:
			modulate.a = 1.0
			set_process(false)

	func _collect_hits() -> Dictionary:
		var hits: Dictionary = {}
		for it in _item_rects:
			hits["it_%d" % int(it["idx"])] = it["rect"] as Rect2
		return hits

	func _gui_input(event: InputEvent) -> void:
		if not visible:
			return
		if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
			if (event as InputEventKey).keycode == KEY_ESCAPE:
				hide()
				UI.play_sfx("close", self)
				accept_event()
				return
		var clicked := _kstate.update_click(self, event, _collect_hits())
		if event is InputEventMouseButton:
			if event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
				hide()
				UI.play_sfx("close", self)
				accept_event()
			elif event.button_index == MOUSE_BUTTON_LEFT:
				if clicked:
					for it in _item_rects:
						if (it.rect as Rect2).has_point(event.position):
							hide()
							UI.play_sfx("press", self)
							item_selected.emit(int(it.idx))
							break
				elif event.pressed and _kstate.pressed_id.is_empty():
					hide()
				accept_event()

	func _draw() -> void:
		if not visible:
			return
		var f := M.get_body_font()
		if f == null:
			return
		var pop_off := Vector2.ZERO
		if not IsleMotionScript.is_reduced_motion() and DisplayServer.get_name() != "headless" and _pop_elapsed < IsleMotionScript.POPOVER_DUR_S:
			var k := IsleMotionScript.ease_out_ui(clampf(_pop_elapsed / IsleMotionScript.POPOVER_DUR_S, 0.0, 1.0))
			pop_off = (_pop_origin_off * (1.0 - k)).round()
		if pop_off != Vector2.ZERO:
			draw_set_transform(pop_off, 0.0, Vector2.ONE)
		# Subtle drop shadow + molded Millennium chassis
		M._draw_round_box(self, Rect2(_menu_rect.position + Vector2(2.0, 4.0), _menu_rect.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 10)
		M.draw_chassis(self, _menu_rect, true, M.COL_PANEL)
		for sy in _sep_ys:
			M.draw_hairline(self, _menu_rect.position.x + 8.0, sy, _menu_rect.size.x - 16.0)
		for it in _item_rects:
			var r: Rect2 = it["rect"] as Rect2
			var idx := int(it["idx"])
			var is_cur := bool(it["is_cur"])
			var key := "it_%d" % idx
			var hov := _kstate.is_hovered(key)
			var prs := _kstate.is_pressed(key)
			var tone := "mint" if is_cur else ("mint" if hov else "normal")
			var cf := M.draw_keycap(self, r, tone, prs, hov)
			var tx := cf.position.x + 8.0
			if _cur_idx >= 0:
				if is_cur:
					M.draw_icon(self, Vector2(cf.position.x + 5.0, roundf(cf.position.y + (cf.size.y - 12.0) * 0.5)), "check", 12)
				tx = cf.position.x + 20.0
			var ink := M.COL_ON_INK if (is_cur or hov) else M.COL_INK_DEEP
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(cf.position.y, cf.size.y, 12)), M.fit_text_px(String(it["label"]), cf.end.x - tx - 6.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
		if pop_off != Vector2.ZERO:
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# =============================================================================
# Recessed Millennium 3D Stage Bezel + Floating Corner Controls
# =============================================================================
class _StageBezel extends Control:
	var disp_node: TextureRect = null
	var overlay_node: Control = null

	func _init(p_disp: TextureRect, p_ov: Control) -> void:
		disp_node = p_disp
		overlay_node = p_ov
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		custom_minimum_size = Vector2(140.0, 140.0)
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(disp_node)
		add_child(overlay_node)
		resized.connect(_layout_children)

	func _layout_children() -> void:
		if disp_node != null:
			disp_node.position = Vector2(2.0, 2.0)
			disp_node.size = Vector2(maxf(8.0, size.x - 4.0), maxf(8.0, size.y - 4.0))
		if overlay_node != null:
			overlay_node.position = Vector2.ZERO
			overlay_node.size = size
			overlay_node.queue_redraw()
		queue_redraw()

	func _draw() -> void:
		M.draw_lcd_screen(self, Rect2(Vector2.ZERO, size), false, false)


class _StageOverlay extends Control:
	var owner_studio: PanelContainer = null
	var kstate: M.KeycapState = M.KeycapState.new()
	var hits: Dictionary = {}

	func _init(p_owner: PanelContainer) -> void:
		owner_studio = p_owner
		mouse_filter = Control.MOUSE_FILTER_PASS
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _compute_hits() -> void:
		hits.clear()
		if owner_studio == null or size.x < 60.0 or size.y < 60.0:
			return
		var in_paint: bool = int(owner_studio.get("_tab_idx")) == 3
		var btn_h := 20.0
		# Top-right: Zoom icon + Pixel/Fine toggle (44px fits 2 CJK chars + padding cleanly!)
		var zoom_r := Rect2(roundf(size.x - 26.0), 5.0, 21.0, btn_h)
		var mode_w := 44.0
		var render_r := Rect2(roundf(zoom_r.position.x - mode_w - 3.0), 5.0, mode_w, btn_h)
		hits["zoom"] = zoom_r
		hits["render"] = render_r
		# Top-left (Paint tab ONLY): Spin / Direct-Draw toggle so Styling mode never paints accidentally!
		if in_paint:
			hits["draw_toggle"] = Rect2(5.0, 5.0, 44.0, btn_h)

	func _draw() -> void:
		if owner_studio == null:
			return
		_compute_hits()
		# Crisp 1px inner stepped frame rim over TextureRect corners
		M._draw_round_box(self, Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0), Color("#6E6557"), 1, 9)
		var zoomed: bool = bool(owner_studio.get("_zoom"))
		var st_ctrl: StageCtrl = owner_studio.get("stage_ctrl") as StageCtrl
		var is_detail: bool = (st_ctrl != null and st_ctrl.detail)
		if hits.has("zoom"):
			var zr: Rect2 = hits["zoom"] as Rect2
			M.draw_icon_keycap(self, zr, "zoom_in", "", "mint" if zoomed else "normal", kstate.is_pressed("zoom"), kstate.is_hovered("zoom"))
		if hits.has("render"):
			var rr: Rect2 = hits["render"] as Rect2
			M.draw_icon_keycap(self, rr, "", "精细" if is_detail else "像素", "mint" if is_detail else "normal", kstate.is_pressed("render"), kstate.is_hovered("render"))
		if hits.has("draw_toggle"):
			var dr: Rect2 = hits["draw_toggle"] as Rect2
			var md: bool = bool(owner_studio.get("_model_draw"))
			M.draw_icon_keycap(self, dr, "", "直绘" if md else "转动", "mint" if md else "normal", kstate.is_pressed("draw_toggle"), kstate.is_hovered("draw_toggle"))

	func _gui_input(ev: InputEvent) -> void:
		if owner_studio == null:
			return
		_compute_hits()
		var clicked := kstate.update_click(self, ev, hits)
		if not (ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT):
			return
		for key in hits:
			if not (hits[key] as Rect2).has_point(ev.position):
				continue
			accept_event()
			if clicked:
				ValleyPocketUiTheme.play_sfx("press", self)
				match key:
					"zoom":
						owner_studio.call("_toggle_zoom")
					"render":
						owner_studio.call("_toggle_render_mode")
					"draw_toggle":
						owner_studio.call("_set_model_draw", not bool(owner_studio.get("_model_draw")))
			return


# =============================================================================
# Visual-First Millennium Styling Canvas (基础 / 发型 / 穿搭)
# =============================================================================
class _StudioStyleCanvas extends Control:
	const RATIO_VALUE_W := 40.0
	const GLASSES := {"glasses_round": "圆框镜", "glasses_sunglasses": "墨镜", "glasses_half_rim": "半框镜", "glasses_monocle": "单片镜"}
	var owner_studio: PanelContainer = null
	var kstate: M.KeycapState = M.KeycapState.new()
	var items: Array[Dictionary] = [] # [{id, rect, kind, payload, ...}]
	var hit_map: Dictionary = {}
	var ratio_dragging := false
	var _ratio_knob_t: float = -1.0
	var _ratio_from_t: float = -1.0
	var _ratio_anim_t: float = 1.0
	var _last_seen_ratio: int = -1
	const RATIO_GLIDE_DUR_S: float = 0.09

	func _init(p_owner: PanelContainer) -> void:
		owner_studio = p_owner
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		custom_minimum_size = Vector2(220.0, 176.0)
		mouse_filter = Control.MOUSE_FILTER_STOP
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		set_process(false)

	func _add_item(id: String, r: Rect2, kind: String, payload: Variant = null, extra: Dictionary = {}) -> void:
		var d: Dictionary = {"id": id, "rect": r, "kind": kind, "payload": payload}
		for ek: String in extra:
			d[ek] = extra[ek]
		items.append(d)
		hit_map[id] = r

	func _rebuild_items() -> void:
		items.clear()
		hit_map.clear()
		if owner_studio == null or size.x < 40.0 or size.y < 40.0:
			return
		var tab_i: int = int(owner_studio.get("_tab_idx"))
		var pad := 7.0 if size.x < 360.0 else 9.0
		var ix := pad
		var iw := size.x - pad * 2.0
		var iy := pad
		var ih := size.y - pad * 2.0
		if tab_i == 0:
			_layout_base_tab(ix, iy, iw, ih)
		elif tab_i == 1:
			_layout_hair_tab(ix, iy, iw, ih)
		elif tab_i == 2:
			_layout_wardrobe_tab(ix, iy, iw, ih)

	func _layout_base_tab(ix: float, iy: float, iw: float, ih: float) -> void:
		var compact_h := ih < 252.0
		var lbl_w := 44.0 if iw >= 350.0 else 40.0
		var sec_gap := 4.0 if ih < 175.0 else (8.0 if compact_h else 12.0)
		var row_gap := sec_gap
		var gaps := sec_gap * 4.0 + row_gap * 2.0
		var row_h := clampf(floorf((ih - gaps) / 5.0), 20.0, 34.0)
		var total_h := row_h * 5.0 + gaps
		var y := iy + maxf(0.0, floorf((ih - total_h) * 0.45))

		# Band 1: Head-to-Body Ratio (1:1.00 .. 1:1.25)
		# One slider: contiguous stops keep a drag continuous, the value sits on the right.
		var ratio_n := (P.OPTIONS["ratio"] as Array).size()
		var track_x := ix + lbl_w + 4.0
		var track_w := iw - lbl_w - 4.0 - RATIO_VALUE_W - 6.0
		var left := track_x
		for ri in range(ratio_n):
			var right := roundf(track_x + track_w * float(ri + 1) / float(ratio_n))
			_add_item("ratio_%d" % ri, Rect2(left, y, right - left, row_h), "ratio", ri)
			left = right
		y += row_h + sec_gap
		items.append({"id": "_div_1", "rect": Rect2(ix, y, iw, 1.0), "kind": "divider"})
		y += sec_gap

		# Band 2: Skin Tone Swatches (7 presets + 1 custom color picker)
		var sk_n := P.TONES.size() + 1
		var sw_gap := 4.0 if iw >= 340.0 else 3.0
		var sk_w := minf(36.0, floorf((iw - lbl_w - sw_gap * float(sk_n - 1)) / float(sk_n)))
		for si in range(P.TONES.size()):
			_add_item("skin_%d" % si, Rect2(ix + lbl_w + float(si) * (sk_w + sw_gap), y, sk_w, row_h), "skin", si)
		_add_item("skin_custom", Rect2(ix + lbl_w + float(P.TONES.size()) * (sk_w + sw_gap), y, sk_w, row_h), "skin_custom", null)
		y += row_h + row_gap

		# Band 3: Eye Color Dual-Tone Swatches (8 presets + 1 custom color picker)
		var eye_n := Thumbs.EYE_PRESETS.size() + 1
		var eye_w := minf(32.0, floorf((iw - lbl_w - sw_gap * float(eye_n - 1)) / float(eye_n)))
		for ei in range(Thumbs.EYE_PRESETS.size()):
			_add_item("eye_%d" % ei, Rect2(ix + lbl_w + float(ei) * (eye_w + sw_gap), y, eye_w, row_h), "eye", ei)
		_add_item("eye_custom", Rect2(ix + lbl_w + float(Thumbs.EYE_PRESETS.size()) * (eye_w + sw_gap), y, eye_w, row_h), "eye_custom", null)
		y += row_h + row_gap

		# Band 4: Blush Swatches (5 presets + 1 custom color picker)
		var bl_n := Thumbs.BLUSH_PRESETS.size() + 1
		var bl_w := minf(36.0, floorf((iw - lbl_w - sw_gap * float(bl_n - 1)) / float(bl_n)))
		for bi in range(Thumbs.BLUSH_PRESETS.size()):
			_add_item("blush_%d" % bi, Rect2(ix + lbl_w + float(bi) * (bl_w + sw_gap), y, bl_w, row_h), "blush", bi)
		_add_item("blush_custom", Rect2(ix + lbl_w + float(Thumbs.BLUSH_PRESETS.size()) * (bl_w + sw_gap), y, bl_w, row_h), "blush_custom", null)
		y += row_h + sec_gap
		items.append({"id": "_div_2", "rect": Rect2(ix, y, iw, 1.0), "kind": "divider"})
		y += sec_gap

		# Band 5: Live Expression Preview (睁眼 / 闭眼 / 眨眼)
		var e_gap := 5.0 if iw >= 350.0 else 4.0
		var e_w := minf(76.0, floorf((iw - lbl_w - e_gap * 2.0) / 3.0))
		for xi in range(3):
			_add_item("expr_%d" % xi, Rect2(ix + lbl_w + float(xi) * (e_w + e_gap), y, e_w, row_h), "expr", xi)

	func _layout_hair_tab(ix: float, iy: float, iw: float, ih: float) -> void:
		var compact_h := ih < 252.0
		# Top Band: Hair Dye Swatches (15 presets + 1 custom color picker in clean 2x8 grid)
		var d_n := P.DYES.size() + 1
		var d_cols := 8 if d_n > 10 else d_n
		var d_rows := int(ceil(float(d_n) / float(d_cols)))
		var dye_h := (15.0 if compact_h else 19.0) if d_rows > 1 else (22.0 if compact_h else 24.0)
		var r_gap := 2.0 if compact_h else 3.0
		var dye_band_h := float(d_rows) * dye_h + float(maxi(0, d_rows - 1)) * r_gap
		var lbl_w := 34.0
		var d_gap := 2.0 if iw < 360.0 else 3.0
		var d_w := minf(30.0, floorf((iw - lbl_w - d_gap * float(d_cols - 1)) / float(d_cols)))
		for hi in range(P.DYES.size()):
			var col := hi % d_cols
			var row := hi / d_cols
			var sx := ix + lbl_w + float(col) * (d_w + d_gap)
			var sy := iy + float(row) * (dye_h + r_gap)
			_add_item("hair_dye_%d" % hi, Rect2(sx, sy, d_w, dye_h), "hair_dye", hi, {"band_h": dye_band_h})
		var cust_i := P.DYES.size()
		var cust_x := ix + lbl_w + float(cust_i % d_cols) * (d_w + d_gap)
		var cust_y := iy + float(cust_i / d_cols) * (dye_h + r_gap)
		_add_item("hair_custom", Rect2(cust_x, cust_y, d_w, dye_h), "hair_custom", null)

		# Sub-tab Row: 4 Hair Slots (前发 / 侧发 / 后发 / 发束)
		var sub_y := iy + dye_band_h + (5.0 if compact_h else 6.0)
		var sub_h := 22.0 if compact_h else 24.0
		var s_gap := 4.0
		var s_w := floorf((iw - s_gap * 3.0) / 4.0)
		for si in range(HAIR_SUBTABS.size()):
			var sl := String(HAIR_SUBTABS[si]["slot"])
			_add_item("hsub_%s" % sl, Rect2(ix + float(si) * (s_w + s_gap), sub_y, s_w, sub_h), "hair_sub", sl, {"label": String(HAIR_SUBTABS[si]["label"])})

		# 4x2 Visual Hairstyle Thumbnail Grid + Pagination Bar
		var cur_slot := String(owner_studio.get("_hair_slot"))
		var grid_y := sub_y + sub_h + (5.0 if compact_h else 7.0)
		var pag_h := 22.0
		var grid_h := (iy + ih) - grid_y - pag_h - 4.0
		_layout_card_grid(cur_slot, ix, grid_y, iw, grid_h, pag_h, int(owner_studio.get("_hair_page")), true)

	func _layout_wardrobe_tab(ix: float, iy: float, iw: float, ih: float) -> void:
		var compact_h := ih < 252.0
		var cur_slot := String(owner_studio.get("_wardrobe_slot"))
		var dye_info: Dictionary = owner_studio.call("_wardrobe_dye_options_for_current") as Dictionary
		var allowed_dyes: Array = dye_info.get("allowed", []) as Array
		var show_dye_row := bool(dye_info.get("supported", false)) and allowed_dyes.size() > 1
		var top_y := iy
		if show_dye_row:
			var dye_h := 22.0 if compact_h else 24.0
			var lbl_w := 34.0
			var d_n := Maker.DYES.size()
			var d_gap := 2.0 if iw < 360.0 else 3.0
			var d_w := minf(30.0, floorf((iw - lbl_w - d_gap * float(d_n - 1)) / float(d_n)))
			for di in range(d_n):
				_add_item("ward_dye_%d" % di, Rect2(ix + lbl_w + float(di) * (d_w + d_gap), top_y, d_w, dye_h), "ward_dye", di, {"allowed": (di in allowed_dyes), "current": int(dye_info.get("current", 0))})
			top_y += dye_h + (5.0 if compact_h else 6.0)

		# Sub-tab Row: 6 Wardrobe Slots
		var sub_h := 22.0 if compact_h else 24.0
		var s_gap := 3.0 if iw < 360.0 else 4.0
		var n_sub := WARDROBE_SUBTABS.size()
		var s_w := floorf((iw - s_gap * float(n_sub - 1)) / float(n_sub))
		for si in range(n_sub):
			var st := WARDROBE_SUBTABS[si]
			var sl := String(st["slot"])
			_add_item("wsub_%s" % sl, Rect2(ix + float(si) * (s_w + s_gap), top_y, s_w, sub_h), "ward_sub", sl, {"label": String(st["label"]), "icon": String(st["icon"])})

		# 4x2 Visual Garment Thumbnail Grid + Pagination Bar
		var grid_y := top_y + sub_h + (5.0 if compact_h else 7.0)
		var pag_h := 22.0
		var grid_h := (iy + ih) - grid_y - pag_h - 4.0
		_layout_card_grid(cur_slot, ix, grid_y, iw, grid_h, pag_h, int(owner_studio.get("_wardrobe_page")), false)
		if cur_slot == "pin":
			var gl_list: Array = owner_studio.call("_available_pin_glasses_ids") as Array
			if gl_list.size() > 1:
				var cols_g := 4
				var gap_xg := 5.0 if iw >= 350.0 else 4.0
				var gap_yg := 5.0 if grid_h >= 150.0 else 4.0
				var cw_g := floorf((iw - gap_xg * float(cols_g - 1)) / float(cols_g))
				var ch_g := floorf((grid_h - gap_yg) * 0.5)
				var row1_y := grid_y + ch_g + gap_yg
				for gi in range(mini(cols_g, gl_list.size())):
					var gid_g := String(gl_list[gi])
					var gr := Rect2(ix + float(gi) * (cw_g + gap_xg), row1_y, cw_g, ch_g)
					_add_item("pin_gl_%s" % gid_g, gr, "pin_glasses", gid_g)

	func _layout_card_grid(slot: String, gx: float, gy: float, gw: float, gh: float, pag_h: float, cur_page: int, is_hair: bool) -> void:
		var avail_indices: Array[int] = owner_studio.call("_available_indices_for_slot", slot)
		var cols := 4
		var rows := 2
		var per_page := cols * rows
		var total_pages := maxi(1, int(ceil(float(avail_indices.size()) / float(per_page))))
		var pg := clampi(cur_page, 0, total_pages - 1)
		if is_hair:
			owner_studio.set("_hair_page", pg)
		else:
			owner_studio.set("_wardrobe_page", pg)
		var gap_x := 5.0 if gw >= 350.0 else 4.0
		var gap_y := 5.0 if gh >= 150.0 else 4.0
		var cw := floorf((gw - gap_x * float(cols - 1)) / float(cols))
		var ch := floorf((gh - gap_y * float(rows - 1)) / float(rows))
		for i in range(per_page):
			var pos_i := pg * per_page + i
			if pos_i >= avail_indices.size():
				break
			var opt_idx := avail_indices[pos_i]
			var r_i := i / cols
			var c_i := i % cols
			var cr := Rect2(gx + float(c_i) * (cw + gap_x), gy + float(r_i) * (ch + gap_y), cw, ch)
			_add_item("card_%s_%d" % [slot, opt_idx], cr, "style_card", [slot, opt_idx], {"slot": slot, "idx": opt_idx, "is_hair": is_hair})
		var pag_r := Rect2(gx, gy + gh + 4.0, gw, pag_h)
		if total_pages > 1:
			var compact_pag := gw < 360.0
			var btn_w := 22.0 if compact_pag else 28.0
			var mid_w := 48.0 if compact_pag else 58.0
			var tot_w := btn_w * 2.0 + mid_w + 8.0
			var px0 := roundf(pag_r.end.x - tot_w)
			var draw_pag_r := Rect2(px0, pag_r.position.y, tot_w, pag_h)
			_add_item("pag_prev", Rect2(px0, pag_r.position.y, btn_w, pag_h), "grid_page", -1, {"is_hair": is_hair, "pag_rect": pag_r, "draw_pag_rect": draw_pag_r, "compact_pag": compact_pag, "page": pg, "total": total_pages})
			_add_item("pag_next", Rect2(px0 + btn_w + 4.0 + mid_w + 4.0, pag_r.position.y, btn_w, pag_h), "grid_page", 1, {"is_hair": is_hair, "pag_rect": pag_r, "draw_pag_rect": draw_pag_r, "compact_pag": compact_pag, "page": pg, "total": total_pages})
		else:
			items.append({"id": "_pag_meta", "rect": Rect2(), "kind": "pag_meta", "pag_rect": pag_r, "draw_pag_rect": pag_r, "compact_pag": gw < 360.0, "page": 0, "total": 1, "is_hair": is_hair})

	func _draw_swatch_tile(r: Rect2, col: Color, selected: bool, hovered: bool, empty_slash: bool = false) -> void:
		var x := roundf(r.position.x)
		var y := roundf(r.position.y)
		var w := roundf(r.size.x)
		var h := roundf(r.size.y)
		var rim := M.COL_HOT if selected else (M.COL_INK_DEEP if hovered else M.COL_LINE)
		var fill := Color("#EFE8DA") if empty_slash else col
		M._draw_round_box(self, Rect2(x, y + 1.0, w, h - 1.0), fill.darkened(0.22), rim, 1, 5)
		M._draw_round_box(self, Rect2(x, y, w, h - 2.0), fill, rim, 1, 5)
		if empty_slash:
			var ic := M.get_duotone_icon("close", 12, true)
			if ic != null:
				draw_texture(ic, Vector2(roundf(x + (w - 12.0) * 0.5), roundf(y + (h - 14.0) * 0.5)))
		elif w >= 12.0:
			draw_rect(Rect2(x + 3.0, y + 1.0, w - 6.0, 1.0), Color(1.0, 0.99, 0.96, 0.52), true)
		if selected:
			M.draw_focus_brackets(self, Rect2(x, y, w, h - 1.0), 0.0, M.COL_HOT)

	func _draw_eye_tile(r: Rect2, top_c: Color, bot_c: Color, selected: bool, hovered: bool) -> void:
		var x := roundf(r.position.x)
		var y := roundf(r.position.y)
		var w := roundf(r.size.x)
		var h := roundf(r.size.y)
		var rim := M.COL_HOT if selected else (M.COL_INK_DEEP if hovered else M.COL_LINE)
		M._draw_round_box(self, Rect2(x, y + 1.0, w, h - 1.0), top_c.darkened(0.25), rim, 1, 5)
		M._draw_round_box(self, Rect2(x, y, w, h - 2.0), top_c, rim, 1, 5)
		var inner_h := maxf(4.0, h - 5.0)
		var half_h := floorf(inner_h * 0.5)
		draw_rect(Rect2(x + 2.0, y + 2.0 + half_h, w - 4.0, inner_h - half_h), bot_c, true)
		# Crisp pixel anime catchlight glint
		draw_rect(Rect2(x + 3.0, y + 3.0, 3.0, 3.0), Color("#FFFDF8"), true)
		draw_rect(Rect2(x + w - 5.0, y + h - 6.0, 2.0, 2.0), Color("#FFFDF8", 0.85), true)
		if selected:
			M.draw_focus_brackets(self, Rect2(x, y, w, h - 1.0), 0.0, M.COL_HOT)

	func _draw_custom_color_tile(r: Rect2, active_col: Color, is_custom_active: bool, hovered: bool, eye_bot_col: Color = Color.TRANSPARENT) -> void:
		var x := roundf(r.position.x)
		var y := roundf(r.position.y)
		var w := roundf(r.size.x)
		var h := roundf(r.size.y)
		if is_custom_active:
			if eye_bot_col.a >= 0.5:
				_draw_eye_tile(r, active_col, eye_bot_col, true, hovered)
			else:
				_draw_swatch_tile(r, active_col, true, hovered, false)
			# Miniature 4-pixel rainbow prism badge in bottom-right corner marks custom shade
			var bx := x + w - 7.0
			var by := y + h - 8.0
			draw_rect(Rect2(bx - 1.0, by - 1.0, 6.0, 6.0), Color("#FFFDF8"), true)
			draw_rect(Rect2(bx, by, 2.0, 2.0), M.RAINBOW_STRIPES[0], true)
			draw_rect(Rect2(bx + 2.0, by, 2.0, 2.0), M.RAINBOW_STRIPES[1], true)
			draw_rect(Rect2(bx, by + 2.0, 2.0, 2.0), M.RAINBOW_STRIPES[2], true)
			draw_rect(Rect2(bx + 2.0, by + 2.0, 2.0, 2.0), M.RAINBOW_STRIPES[3], true)
			return
		var rim := M.COL_INK_DEEP if hovered else M.COL_LINE
		M._draw_round_box(self, Rect2(x, y + 1.0, w, h - 1.0), Color("#DDD3BF"), rim, 1, 5)
		M._draw_round_box(self, Rect2(x, y, w, h - 2.0), Color("#FBF6EA"), rim, 1, 5)
		# Crisp 4-quadrant Millennium rainbow prism swatch + centered pixel '+'
		var ix0 := x + 3.0
		var iy0 := y + 3.0
		var iw := maxf(6.0, w - 6.0)
		var ih := maxf(6.0, h - 8.0)
		var hw := floorf(iw * 0.5)
		var hh := floorf(ih * 0.5)
		draw_rect(Rect2(ix0, iy0, hw, hh), M.RAINBOW_STRIPES[0], true)
		draw_rect(Rect2(ix0 + hw, iy0, iw - hw, hh), M.RAINBOW_STRIPES[1], true)
		draw_rect(Rect2(ix0, iy0 + hh, hw, ih - hh), M.RAINBOW_STRIPES[2], true)
		draw_rect(Rect2(ix0 + hw, iy0 + hh, iw - hw, ih - hh), M.RAINBOW_STRIPES[3], true)
		var cx := roundf(ix0 + iw * 0.5)
		var cy := roundf(iy0 + ih * 0.5)
		draw_rect(Rect2(cx - 3.0, cy - 1.0, 7.0, 3.0), M.COL_INK_DEEP, true)
		draw_rect(Rect2(cx - 1.0, cy - 3.0, 3.0, 7.0), M.COL_INK_DEEP, true)
		draw_rect(Rect2(cx - 2.0, cy, 5.0, 1.0), Color("#FFFDF8"), true)
		draw_rect(Rect2(cx, cy - 2.0, 1.0, 5.0), Color("#FFFDF8"), true)

	func _draw() -> void:
		if owner_studio == null:
			return
		_rebuild_items()
		var f := M.get_body_font()
		var bk: Book = owner_studio.get("book") as Book
		var act: Actor = owner_studio.get("actor") as Actor
		var tab_i: int = int(owner_studio.get("_tab_idx"))
		var pad := 7.0 if size.x < 360.0 else 9.0
		var ix := pad
		var iw := size.x - pad * 2.0
		var anim_t: float = float(owner_studio.get("_tab_anim_t"))
		var dy_anim := IsleMotionScript.calc_tab_switch_offset_y(anim_t)
		var phase_s: float = float(owner_studio.get("_focus_phase"))

		M.draw_lcd_screen(self, Rect2(Vector2.ZERO, size), false, true)
		if bk == null or f == null:
			return

		if tab_i == 0:
			var cur_eye_i := Thumbs.detect_eye_preset_index(bk)
			var cur_blush_i := Thumbs.detect_blush_preset_index(bk)
			var cur_ratio := int(bk.settings.get("ratio", 0))
			for it in items:
				var id := String(it["id"])
				var r := (it["rect"] as Rect2)
				r.position.y += dy_anim
				var kind := String(it["kind"])
				var hov := kstate.is_hovered(id)
				var prs := kstate.is_pressed(id)
				match kind:
					"divider":
						M.draw_hairline(self, r.position.x, r.position.y, r.size.x, false, M.COL_RULE)
					"ratio":
						if int(it["payload"]) == 0:
							M.draw_text(self, f, Vector2(ix, M.text_baseline_y(r.position.y, r.size.y, 12)), "头身比", HORIZONTAL_ALIGNMENT_LEFT, 44.0, 12, M.COL_INK)
							_draw_ratio_slider(f, dy_anim, cur_ratio)
					"skin":
						var si := int(it["payload"])
						if si == 0:
							M.draw_text(self, f, Vector2(ix, M.text_baseline_y(r.position.y, r.size.y, 12)), "肤色", HORIZONTAL_ALIGNMENT_LEFT, 44.0, 12, M.COL_INK)
						var sc := Color(String(P.TONES[si]))
						_draw_swatch_tile(r, sc, bk.tone.to_rgba32() == sc.to_rgba32(), hov)
					"skin_custom":
						var is_skin_preset := false
						for th in P.TONES:
							if Color(String(th)).to_rgba32() == bk.tone.to_rgba32():
								is_skin_preset = true
								break
						_draw_custom_color_tile(r, bk.tone, not is_skin_preset, hov)
					"eye":
						var ei := int(it["payload"])
						if ei == 0:
							M.draw_text(self, f, Vector2(ix, M.text_baseline_y(r.position.y, r.size.y, 12)), "瞳色", HORIZONTAL_ALIGNMENT_LEFT, 44.0, 12, M.COL_INK)
						var ep: Dictionary = Thumbs.EYE_PRESETS[ei]
						_draw_eye_tile(r, Color(String(ep["top"])), Color(String(ep["bot"])), cur_eye_i == ei, hov)
					"eye_custom":
						var eye_pair := Thumbs.get_current_eye_pair(bk)
						_draw_custom_color_tile(r, eye_pair[0], cur_eye_i < 0, hov, eye_pair[1])
					"blush":
						var bi := int(it["payload"])
						if bi == 0:
							M.draw_text(self, f, Vector2(ix, M.text_baseline_y(r.position.y, r.size.y, 12)), "腮红", HORIZONTAL_ALIGNMENT_LEFT, 44.0, 12, M.COL_INK)
						var bh := String(Thumbs.BLUSH_PRESETS[bi]["hex"])
						_draw_swatch_tile(r, Color(bh) if not bh.is_empty() else Color("#EFE8DA"), cur_blush_i == bi, hov, bh.is_empty())
					"blush_custom":
						_draw_custom_color_tile(r, Thumbs.get_current_blush_color(bk), cur_blush_i < 0, hov)
					"expr":
						var xi := int(it["payload"])
						if xi == 0:
							M.draw_text(self, f, Vector2(ix, M.text_baseline_y(r.position.y, r.size.y, 12)), "表情", HORIZONTAL_ALIGNMENT_LEFT, 44.0, 12, M.COL_INK)
						var e_lbls: Array[String] = ["睁眼", "闭眼", "眨眼"]
						var e_act := (act != null and act.expression == xi)
						M.draw_icon_keycap(self, r, "", e_lbls[xi], "mint" if e_act else "normal", prs, hov)
			return

		# Tab 1 (发型) & Tab 2 (穿搭)
		var active_slot := String(owner_studio.get("_hair_slot")) if tab_i == 1 else String(owner_studio.get("_wardrobe_slot"))
		var pag_drawn := false
		var options: Array = P.OPTIONS[active_slot]
		var chosen := int(bk.settings.get(active_slot, 0))
		var caption := String(options[chosen]) if chosen >= 0 and chosen < options.size() else ""
		var hovering_style := false
		if active_slot == "pin" and chosen >= 2:
			caption = GLASSES.get(bk.glasses_id, caption)
		for item in items:
			if kstate.is_hovered(item.id):
				hovering_style = item.kind in ["style_card", "pin_glasses"]
				if item.kind == "style_card":
					caption = options[item.idx]
				elif item.kind == "pin_glasses":
					caption = GLASSES.get(item.payload, "眼镜")
				break
		for it in items:
			var id := String(it["id"])
			var kind := String(it["kind"])
			var r := (it["rect"] as Rect2)
			var hov := kstate.is_hovered(id)
			var prs := kstate.is_pressed(id)
			match kind:
				"hair_dye":
					var hi := int(it["payload"])
					if hi == 0:
						var bh := float(it.get("band_h", r.size.y))
						M.draw_text(self, f, Vector2(ix, M.text_baseline_y(r.position.y, bh, 12)), "发色", HORIZONTAL_ALIGNMENT_LEFT, 34.0, 12, M.COL_INK)
					var hc := Color(String(P.DYES[hi]))
					_draw_swatch_tile(r, hc, bk.dye.to_rgba32() == hc.to_rgba32(), hov)
				"hair_custom":
					var is_hair_preset := false
					for hh in P.DYES:
						if Color(String(hh)).to_rgba32() == bk.dye.to_rgba32():
							is_hair_preset = true
							break
					_draw_custom_color_tile(r, bk.dye, not is_hair_preset, hov)
				"hair_sub":
					var sl := String(it["payload"])
					M.draw_icon_keycap(self, r, "", String(it["label"]), "mint" if sl == active_slot else "normal", prs, hov)
				"ward_dye":
					var wdi := int(it["payload"])
					if wdi == 0:
						M.draw_text(self, f, Vector2(ix, M.text_baseline_y(r.position.y, r.size.y, 12)), "配色", HORIZONTAL_ALIGNMENT_LEFT, 34.0, 12, M.COL_INK)
					var sw_c := Color("#D8CEBE")
					if wdi > 0 and wdi < Maker.RAMPS.size() and not (Maker.RAMPS[wdi] as Array).is_empty():
						var hx_i := int((Maker.RAMPS[wdi] as Array)[2])
						sw_c = Color.hex((hx_i << 8) | 255)
					var w_allow := bool(it.get("allowed", true))
					if not w_allow:
						sw_c = sw_c.lerp(Color("#D4CEC0"), 0.68)
					_draw_swatch_tile(r, sw_c, int(it.get("current", 0)) == wdi, w_allow and hov, false)
				"pin_glasses":
					r.position.y += dy_anim
					var gl_gid := String(it["payload"])
					var is_gl_sel := (int(bk.settings.get("pin", 0)) >= 2 and bk.glasses_id == gl_gid)
					var face_g := M.draw_keycap(self, r, "mint" if is_gl_sel else "normal", prs, hov)
					var gname_y := face_g.end.y - 4.0
					var inline_name := r.size.y >= 44.0 and r.size.x >= 66.0
					var gthumb_h := face_g.size.y - (16.0 if inline_name else 2.0)
					var gthumb_r := Rect2(face_g.position.x + 2.0, face_g.position.y + 1.0, face_g.size.x - 4.0, gthumb_h)
					var gtex := Thumbs.get_wardrobe_thumb("pin", 2, "", bk.clip_id, bk.clip_dye, gl_gid)
					if gtex != null:
						var gtsz := minf(gthumb_r.size.x, gthumb_r.size.y)
						draw_texture_rect(gtex, Rect2(roundf(gthumb_r.position.x + (gthumb_r.size.x - gtsz) * 0.5), roundf(gthumb_r.position.y + (gthumb_r.size.y - gtsz) * 0.5), gtsz, gtsz), false)
					if is_gl_sel:
						M.draw_focus_brackets(self, r, phase_s, M.COL_HOT)
					if not inline_name:
						continue
					var gl_lbl := String(GLASSES.get(gl_gid, "眼镜"))
					M.draw_text(self, f, Vector2(face_g.position.x + 2.0, gname_y), M.fit_text_px(gl_lbl, face_g.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, face_g.size.x - 4.0, 12, M.COL_ON_INK if is_gl_sel else M.COL_INK_DEEP)
				"ward_sub":
					var sl := String(it["payload"])
					var show_ic := r.size.x >= 64.0
					M.draw_icon_keycap(self, r, String(it["icon"]) if show_ic else "", String(it["label"]), "mint" if sl == active_slot else "normal", prs, hov)
				"style_card":
					r.position.y += dy_anim
					var sl := String(it["slot"])
					var idx := int(it["idx"])
					var is_hair_c := bool(it["is_hair"])
					var is_sel := int(bk.settings.get(sl, -1)) == idx
					var face := M.draw_keycap(self, r, "mint" if is_sel else "normal", prs, hov)
					var name_y := face.end.y - 4.0
					var inline_name := r.size.y >= 44.0 and r.size.x >= 66.0
					var thumb_avail_h := face.size.y - (16.0 if inline_name else 2.0)
					var thumb_rect := Rect2(face.position.x + 2.0, face.position.y + 1.0, face.size.x - 4.0, thumb_avail_h)
					if Thumbs.is_empty_style(sl, idx):
						var ic_e := M.get_duotone_icon("close", 12, true)
						if ic_e != null:
							draw_texture(ic_e, Vector2(roundf(thumb_rect.position.x + (thumb_rect.size.x - 12.0) * 0.5), roundf(thumb_rect.position.y + (thumb_rect.size.y - 12.0) * 0.5)))
					else:
						var tex: ImageTexture = null
						if is_hair_c:
							tex = Thumbs.get_hair_thumb(sl, idx, bk.dye)
						else:
							var dye_s := String(bk.dyes.get(sl, "")) if is_sel else ""
							tex = Thumbs.get_wardrobe_thumb(sl, idx, dye_s, bk.clip_id, bk.clip_dye, bk.glasses_id)
						if tex != null:
							var tsz := minf(thumb_rect.size.x, thumb_rect.size.y)
							draw_texture_rect(tex, Rect2(roundf(thumb_rect.position.x + (thumb_rect.size.x - tsz) * 0.5), roundf(thumb_rect.position.y + (thumb_rect.size.y - tsz) * 0.5), tsz, tsz), false)
					if is_sel:
						M.draw_focus_brackets(self, r, phase_s, M.COL_HOT)
					if not inline_name:
						continue
					var opts: Array = P.OPTIONS.get(sl, []) as Array
					var opt_name := String(opts[idx]) if idx >= 0 and idx < opts.size() else ""
					var lbl_w := face.size.x - 2.0
					if lbl_w < 77.0:
						if opt_name == "荷叶袜玛丽珍":
							opt_name = "荷叶玛丽珍"
						elif opt_name == "条纹袜白短靴":
							opt_name = "条纹白短靴"
					M.draw_text(self, f, Vector2(face.position.x + 1.0, name_y), M.fit_text_px(opt_name, lbl_w, 12), HORIZONTAL_ALIGNMENT_CENTER, lbl_w, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
				"grid_page", "pag_meta":
					if not pag_drawn:
						pag_drawn = true
						var pr := it["pag_rect"] as Rect2
						var dpr := it.get("draw_pag_rect", pr) as Rect2
						var compact_pag := bool(it.get("compact_pag", pr.size.x < 360.0))
						var pg_i := int(it["page"])
						var tot_i := int(it["total"])
						if tot_i > 1:
							M.draw_pagination_bar(self, dpr, pg_i, tot_i, compact_pag, kstate)
						var hint_w := (dpr.position.x - pr.position.x - 8.0) if tot_i > 1 else pr.size.x
						var text := caption if hovering_style else "已选 · %s" % caption
						M.draw_text(self, f, Vector2(pr.position.x, M.text_baseline_y(pr.position.y, pr.size.y, 12)), M.fit_text_px(text, hint_w, 12), HORIZONTAL_ALIGNMENT_LEFT, hint_w, 12, M.COL_SCREEN_INK)

	func _ratio_track() -> Rect2:
		var out := Rect2()
		for it in items:
			if String(it["kind"]) == "ratio":
				out = (it["rect"] as Rect2) if not out.has_area() else out.merge(it["rect"] as Rect2)
		return out

	func _ratio_stops(track: Rect2) -> Array[float]:
		var n := (P.OPTIONS["ratio"] as Array).size()
		var out: Array[float] = []
		for i in n:
			out.append(roundf(track.position.x + 7.0 + (track.size.x - 14.0) * float(i) / float(n - 1)))
		return out

	func _ratio_at(x: float) -> int:
		var stops := _ratio_stops(_ratio_track())
		var best := 0
		for i in stops.size():
			if absf(x - stops[i]) < absf(x - stops[best]):
				best = i
		return best

	func _stop_x_at(stops: Array[float], t: float) -> float:
		if stops.is_empty():
			return 0.0
		var cl := clampf(t, 0.0, float(stops.size() - 1))
		var i0 := int(floorf(cl))
		var i1 := mini(stops.size() - 1, i0 + 1)
		return lerpf(stops[i0], stops[i1], cl - float(i0))

	func _kick_ratio_glide(prev_idx: int, next_idx: int) -> void:
		_last_seen_ratio = next_idx
		if prev_idx == next_idx or not is_visible_in_tree() or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
			_ratio_knob_t = float(next_idx)
			_ratio_from_t = _ratio_knob_t
			_ratio_anim_t = 1.0
			set_process(false)
			return
		_ratio_from_t = _ratio_knob_t if _ratio_knob_t >= 0.0 else float(prev_idx)
		_ratio_anim_t = 0.0
		set_process(true)

	func _process(delta: float) -> void:
		if not is_visible_in_tree() or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
			_ratio_anim_t = 1.0
			set_process(false)
			queue_redraw()
			return
		_ratio_anim_t = minf(1.0, _ratio_anim_t + maxf(delta, 0.0) / RATIO_GLIDE_DUR_S)
		queue_redraw()
		if _ratio_anim_t >= 1.0:
			set_process(false)

	func _draw_ratio_slider(f: Font, dy: float, cur: int) -> void:
		var track := _ratio_track()
		track.position.y += dy
		var stops := _ratio_stops(track)
		if _last_seen_ratio < 0 or _ratio_knob_t < 0.0:
			_last_seen_ratio = cur
			_ratio_knob_t = float(cur)
			_ratio_from_t = float(cur)
			_ratio_anim_t = 1.0
		elif cur != _last_seen_ratio:
			_kick_ratio_glide(_last_seen_ratio, cur)
		var draw_t := float(cur)
		if _ratio_anim_t < 1.0 and _ratio_from_t >= 0.0 and not IsleMotionScript.is_reduced_motion():
			draw_t = lerpf(_ratio_from_t, float(cur), IsleMotionScript.ease_out_ui(_ratio_anim_t))
		_ratio_knob_t = draw_t
		var draw_x := roundf(_stop_x_at(stops, draw_t))
		var hovered := false
		for it in items:
			if String(it["kind"]) == "ratio":
				hovered = hovered or kstate.is_hovered(String(it["id"]))
		var mid := roundf(track.get_center().y)
		var rail := Rect2(stops[0], mid - 2.0, stops.back() - stops[0], 4.0)
		M._draw_round_box(self, rail.grow(1.0), M.COL_METER_TRACK, M.COL_RULE, 1, 2)
		if draw_x > rail.position.x:
			draw_rect(Rect2(rail.position, Vector2(draw_x - rail.position.x, rail.size.y)), M.COL_METER)
		for i in stops.size():
			if absf(stops[i] - draw_x) > 4.0:
				draw_rect(Rect2(stops[i] - 1.0, mid - 5.0, 2.0, 10.0), M.COL_METER if stops[i] <= draw_x else M.COL_LO)
		var knob_h := minf(track.size.y - 4.0, 20.0)
		M.draw_keycap(self, Rect2(draw_x - 7.0, roundf(mid - knob_h * 0.5), 14.0, knob_h), "mint", ratio_dragging, hovered and not ratio_dragging)
		M.draw_text(self, f, Vector2(track.end.x + 6.0, M.text_baseline_y(track.position.y, track.size.y, 12)), String(P.OPTIONS["ratio"][cur]), HORIZONTAL_ALIGNMENT_LEFT, RATIO_VALUE_W, 12, M.COL_ACCENT_TEXT)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
			_last_seen_ratio = -1
			_ratio_anim_t = 1.0
			set_process(false)
			if ratio_dragging:
				ratio_dragging = false
				owner_studio.call("_end_ratio_drag")

	func _cur_ratio() -> int:
		var bk: Variant = owner_studio.get("book")
		return int(bk.settings.get("ratio", 0)) if bk != null else 0

	func _play_ratio_tick(idx: int, volume_offset_db: float = 0.0) -> void:
		var n := (P.OPTIONS["ratio"] as Array).size()
		var norm := float(idx) / float(maxi(1, n - 1))
		ValleyPocketUiTheme.play_slider_tick(norm, self, idx == 0 or idx == n - 1, volume_offset_db)

	## Drag the head-to-body slider: the model follows live, release commits one undo step.
	func _handle_ratio_drag(ev: InputEvent) -> bool:
		if int(owner_studio.get("_tab_idx")) != 0:
			return false
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := ev as InputEventMouseButton
			if mb.pressed and not mb.canceled and not ratio_dragging:
				if not _ratio_track().has_point(mb.position):
					return false
				ratio_dragging = true
				var prev := _cur_ratio()
				owner_studio.call("_begin_ratio_drag")
				var target := _ratio_at(mb.position.x)
				if target != prev:
					owner_studio.call("_preview_ratio", target)
					_play_ratio_tick(target)
				else:
					_play_ratio_tick(target, -3.5)
				queue_redraw()
				return true
			if not ratio_dragging:
				return false
			ratio_dragging = false
			owner_studio.call("_end_ratio_drag", mb.canceled)
			queue_redraw()
			return true
		if ev is InputEventMouseMotion and ratio_dragging:
			var idx := _ratio_at((ev as InputEventMouseMotion).position.x)
			if idx != _cur_ratio():
				_play_ratio_tick(idx)
				owner_studio.call("_preview_ratio", idx)
				queue_redraw()
			return true
		return false

	func _gui_input(ev: InputEvent) -> void:
		if owner_studio == null:
			return
		_rebuild_items()
		if _handle_ratio_drag(ev):
			kstate.update(self, ev, hit_map)
			accept_event()
			return
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				var tab_i := int(owner_studio.get("_tab_idx"))
				if tab_i in [1, 2]:
					var d := -1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1
					owner_studio.call("_step_grid_page", tab_i == 1, d)
					accept_event()
					return
		if kstate.update_click(self, ev, hit_map):
			for it in items:
				if hit_map.has(it.id) and (it.rect as Rect2).has_point(ev.position):
					_activate_item(it)
					accept_event()
					return

	func _activate_item(it: Dictionary) -> void:
		var kind := String(it["kind"])
		match kind:
			"ratio":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_select_style", int(it["payload"]), "ratio")
			"skin":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_pick_skin_tone", int(it["payload"]))
			"skin_custom":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_open_custom_color", "skin")
			"eye":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_pick_eye_preset", int(it["payload"]))
			"eye_custom":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_open_custom_color", "eye")
			"blush":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_pick_blush_preset", int(it["payload"]))
			"blush_custom":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_open_custom_color", "blush")
			"expr":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_set_face_expr", int(it["payload"]))
			"hair_dye":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_pick_hair_dye", int(it["payload"]))
			"hair_custom":
				ValleyPocketUiTheme.play_sfx("press", self)
				owner_studio.call("_open_custom_color", "hair")
			"hair_sub":
				ValleyPocketUiTheme.play_sfx("tab", self)
				owner_studio.call("_select_hair_subtab", String(it["payload"]))
			"ward_sub":
				ValleyPocketUiTheme.play_sfx("tab", self)
				owner_studio.call("_select_wardrobe_subtab", String(it["payload"]))
			"ward_dye":
				if bool(it.get("allowed", false)):
					ValleyPocketUiTheme.play_sfx("press", self)
					owner_studio.call("select_wardrobe_dye", int(it["payload"]))
				else:
					ValleyPocketUiTheme.play_sfx("deny", self)
			"pin_glasses":
				ValleyPocketUiTheme.play_sfx("confirm", self)
				owner_studio.call("select_wardrobe_garment", "glasses", String(it["payload"]), 0)
			"style_card":
				ValleyPocketUiTheme.play_sfx("confirm", self)
				var pair: Array = it["payload"] as Array
				owner_studio.call("_select_style", int(pair[1]), String(pair[0]))
			"grid_page":
				ValleyPocketUiTheme.play_sfx("tab", self)
				owner_studio.call("_step_grid_page", bool(it.get("is_hair", false)), int(it["payload"]))


# =============================================================================
# Recessed Pixel Canvas Board + Millennium Paint Atelier Panel
# =============================================================================
class _VoxelPixelBoard extends Control:
	var owner_studio: PanelContainer = null
	var pitch_px: int = 16
	var board_bounds: Rect2i = Rect2i()
	var hover_px: Vector2i = Vector2i(-1, -1)

	func _init(p_owner: PanelContainer) -> void:
		owner_studio = p_owner
		mouse_filter = Control.MOUSE_FILTER_STOP
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		custom_minimum_size = Vector2(96.0, 96.0)

	func recalc_bounds(uv: Rect2i) -> void:
		if not uv.has_area() or size.x < 16.0 or size.y < 16.0:
			board_bounds = Rect2i()
			return
		var avail := Vector2i(int(size.x) - 10, int(size.y) - 10)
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
		var bk: Book = owner_studio.get("book") as Book
		var lay: String = String(owner_studio.get("_layer"))
		var show_grid: bool = bool(owner_studio.get("_grid"))
		var show_mirror: bool = bool(owner_studio.get("_mirror"))
		var cur_tool: String = String(owner_studio.get("_tool"))
		var cur_rad: int = int(owner_studio.get("_radius"))
		var cur_brush: Color = owner_studio.get("_brush")
		M._draw_round_box(self, Rect2(Vector2.ZERO, size), Color("#F4EFE4"), Color("#B9AD96"), 1, 5)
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
						c = Color("#E7E0D3") if ((i + j) % 2 == 0) else Color("#F6F1E6")
				draw_rect(cell, c)
		if show_grid and pitch_px >= 6:
			var line_c := Color(0.30, 0.19, 0.14, 0.16)
			for i in range(1, uv.size.x):
				var vx := org.x + float(i * pitch_px)
				draw_line(Vector2(vx, org.y), Vector2(vx, org.y + ext.y), line_c)
			for j in range(1, uv.size.y):
				var vy := org.y + float(j * pitch_px)
				draw_line(Vector2(org.x, vy), Vector2(org.x + ext.x, vy), line_c)
		draw_rect(Rect2(board_bounds), Color("#8C7E6A"), false, 1.0)
		if show_mirror:
			var mx := org.x + ext.x * 0.5
			draw_dashed_line(Vector2(mx, org.y), Vector2(mx, org.y + ext.y), M.COL_HOT, 2.0, 5.0)
		if uv.has_point(hover_px):
			var cell_p := hover_px - uv.position
			var r := cur_rad if cur_tool in ["brush", "erase"] else 0
			for _pass_i in (2 if show_mirror else 1):
				var reg := Rect2i(cell_p - Vector2i.ONE * r, Vector2i.ONE * (2 * r + 1)).intersection(Rect2i(Vector2i.ZERO, uv.size))
				var b_rect := Rect2(org + Vector2(reg.position * pitch_px), Vector2(reg.size * pitch_px))
				if cur_tool == "brush":
					draw_rect(b_rect, Color(cur_brush.r, cur_brush.g, cur_brush.b, 0.35))
				draw_rect(b_rect, M.COL_INK_DEEP, false, 2.0)
				draw_rect(b_rect.grow(-1.0), Color("#FFFAF0"), false, 1.0)
				cell_p.x = uv.size.x - 1 - cell_p.x

	func _gui_input(ev: InputEvent) -> void:
		if owner_studio != null:
			owner_studio.call("_on_board_gui_input", ev)


class _StudioPaintPanel extends Control:
	var owner_studio: PanelContainer = null
	var board: _VoxelPixelBoard = null
	var kstate: M.KeycapState = M.KeycapState.new()
	var items: Array[Dictionary] = []
	var hit_map: Dictionary = {}

	func _init(p_owner: PanelContainer, p_board: _VoxelPixelBoard) -> void:
		owner_studio = p_owner
		board = p_board
		visible = false
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		custom_minimum_size = Vector2(220.0, 176.0)
		mouse_filter = Control.MOUSE_FILTER_STOP
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(board)
		mouse_exited.connect(func() -> void:
			if kstate.set_hover("", self):
				queue_redraw()
		)
		resized.connect(_layout_all)

	func _add_item(id: String, r: Rect2, kind: String, payload: Variant = null, extra: Dictionary = {}) -> void:
		var d: Dictionary = {"id": id, "rect": r, "kind": kind, "payload": payload}
		for ek: String in extra:
			d[ek] = extra[ek]
		items.append(d)
		hit_map[id] = r

	func _layout_all() -> void:
		items.clear()
		hit_map.clear()
		if owner_studio == null or size.x < 40.0 or size.y < 40.0:
			return
		var pad := 6.0 if size.x < 360.0 else 8.0
		var ix := pad
		var iw := size.x - pad * 2.0
		var y := pad
		var row_h := 18.0 if size.y < 180.0 else (21.0 if size.y < 260.0 else 23.0)
		var lay: String = String(owner_studio.get("_layer"))
		var bk: Book = owner_studio.get("book") as Book

		# Row 1: Layer Tabs (3 facial/hair grooming layers in hero vanity/profile mode, all 8 in full studio)
		var grooming_only := owner_studio != null and owner_studio.has_method("_is_hero_grooming_only") and bool(owner_studio.call("_is_hero_grooming_only"))
		var active_layers: Array = GROOMING_PAINT_LAYERS if grooming_only else Book.LAYERS
		var l_gap := 2.0 if iw < 350.0 else 3.0
		var layer_space: float = iw - l_gap * (active_layers.size() - 1)
		var compact_layers := layer_space < 36.0 * active_layers.size() and not grooming_only
		var layer_x := ix
		for li in range(active_layers.size()):
			var lk: String = String(active_layers[li])
			var lbl := String(P.TITLES[lk])
			var icon := ""
			var width := floorf(layer_space / float(active_layers.size() - li))
			if compact_layers:
				# Reserve space for the three facial and hair labels. Wearables share the wardrobe icons.
				if lk in GROOMING_PAINT_LAYERS:
					width = 36.0
				else:
					for part in WARDROBE_SUBTABS:
						if part.slot == lk:
							icon = part.icon
							break
			_add_item("lay_%s" % lk, Rect2(layer_x, y, width, row_h), "layer", lk, {"label": lbl, "icon": icon})
			layer_x += width + l_gap
			layer_space -= width
		y += row_h + 4.0

		# Row 2: Contextual Sub-region Controls + Right Solo/Clear (40px guarantees crisp 2 CJK chars at 540x360!)
		var act_w := 34.0 if iw < 280.0 else (40.0 if iw < 380.0 else 44.0)
		var clr_r := Rect2(ix + iw - act_w, y, act_w, row_h)
		var solo_r := Rect2(clr_r.position.x - act_w - 3.0, y, act_w, row_h)
		_add_item("p_solo", solo_r, "solo", null, {"label": "单独"})
		_add_item("p_clear", clr_r, "clear", null, {"label": "清除"})
		var sub_max_w := solo_r.position.x - ix - 4.0

		if lay == "face":
			var expr_names: Array[String] = ["睁眼", "闭眼", "眨眼", "同步"]
			var bw := clampf(floorf((sub_max_w - 9.0) / 4.0), 34.0, 44.0)
			for ei in range(3):
				_add_item("f_expr_%d" % ei, Rect2(ix + float(ei) * (bw + 3.0), y, bw, row_h), "f_expr", ei, {"label": expr_names[ei]})
			_add_item("f_both", Rect2(ix + 3.0 * (bw + 3.0), y, bw, row_h), "f_both", null, {"label": expr_names[3]})
		elif lay == "hair":
			var hp_n := P.PARTS.size()
			var bw := minf(44.0, floorf((sub_max_w - 2.0 * float(hp_n - 1)) / float(hp_n)))
			for hi in range(hp_n):
				var p_name := String(P.PARTS[hi])
				var avail := bk != null and P.enabled(p_name, int(bk.settings[P.hair_slot(p_name)]))
				_add_item("h_part_%d" % hi, Rect2(ix + float(hi) * (bw + 2.0), y, bw, row_h), "h_part", hi, {"label": p_name if avail else ("+" + p_name.left(1))})
		else:
			var part_w := clampf(sub_max_w - 6.0 * 22.0 - 12.0, 42.0, 68.0)
			_add_item("p_part", Rect2(ix, y, part_w, row_h), "part_menu", null, {"label": String(owner_studio.get("_part"))})
			var sx0 := ix + part_w + 3.0
			var side_w := minf(26.0, floorf((sub_max_w - part_w - 3.0 - 10.0) / 6.0))
			for si in range(6):
				_add_item("p_side_%d" % si, Rect2(sx0 + float(si) * (side_w + 2.0), y, side_w, row_h), "side", si, {"label": SIDE_SHORT[si]})
		y += row_h + 5.0

		# On short screens keep the palette beside the tools, including all five recent colors.
		var body_h := size.y - pad - y
		var beside := body_h < 176.0
		var tools_w := clampf(floorf(iw * 0.36), 92.0, 112.0) if beside else clampf(floorf(iw * 0.36), 112.0, 146.0)
		var palette_w := minf(104.0, iw - tools_w - 96.0 - 2 * M.SP_4) if beside else tools_w
		var board_w := iw - tools_w - M.SP_4
		if beside:
			board_w -= palette_w + M.SP_4
		if board != null:
			board.position = Vector2(ix, y)
			board.size = Vector2(board_w, body_h)
			board.recalc_bounds(owner_studio.get("_uv"))

		var tx := ix + board_w + M.SP_4
		var ty := y
		var tgap := 2.0 if body_h < 120.0 else 3.0
		var th := minf(20.0 if body_h < 200.0 else 22.0, floorf((body_h - 4.0 * tgap - 1.0) / 5.0))
		var half_tw := floorf((tools_w - tgap) * 0.5)
		# 2x2 Tools
		for ti in range(4):
			var r_i := ti / 2
			var c_i := ti % 2
			_add_item("tool_%s" % TOOL_IDS[ti], Rect2(tx + float(c_i) * (half_tw + tgap), ty + float(r_i) * (th + tgap), half_tw, th), "tool", TOOL_IDS[ti], {"label": TOOL_LABELS[ti]})
		ty += (th + tgap) * 2.0
		# 3 Brush Sizes
		var sz_w := floorf((tools_w - tgap * 2.0) / 3.0)
		for ri in range(3):
			_add_item("rad_%d" % ri, Rect2(tx + float(ri) * (sz_w + tgap), ty, sz_w, th), "radius", ri, {"label": "%d格" % (ri * 2 + 1)})
		ty += th + tgap
		# Mirror & Grid
		_add_item("p_mirror", Rect2(tx, ty, half_tw, th), "mirror", null, {"label": "镜像"})
		_add_item("p_grid", Rect2(tx + half_tw + tgap, ty, half_tw, th), "grid", null, {"label": "网格"})
		ty += th + tgap + 1.0
		# Bespoke Millennium Custom Brush Color Button (replaces Godot default ColorPickerButton!)
		var pick_h := th
		_add_item("p_color", Rect2(tx, ty, tools_w, pick_h), "custom_brush", null)
		ty += pick_h + tgap + 1.0
		if beside:
			tx += tools_w + M.SP_4
			ty = y
		var rec_arr: Array = owner_studio.get("_recent") as Array
		var cols := 4 if palette_w < 74.0 else 5
		var rows := 20 / cols
		var rem_h := y + body_h - ty
		var sw_gap := 2.0 if rem_h < 88.0 or cols == 4 else 3.0
		var sw_w := floorf((palette_w - sw_gap * (cols - 1)) / cols)
		var sw_h := minf(20.0, floorf((rem_h - sw_gap * (rows - 1) - M.SP_4) / (rows + 1)))
		for ci in range(20):
			var r := Rect2(tx + (ci % cols) * (sw_w + sw_gap), ty + (ci / cols) * (sw_h + sw_gap), sw_w, sw_h)
			_add_item("chip_%d" % ci, r, "chip", ci)
		var rec_y := ty + rows * (sw_h + sw_gap) - sw_gap + M.SP_4
		var rec_w := floorf((palette_w - sw_gap * 4) / 5.0)
		for qi in range(mini(5, rec_arr.size())):
			_add_item("rec_%d" % qi, Rect2(tx + qi * (rec_w + sw_gap), rec_y, rec_w, sw_h), "recent", qi)

	func _draw_mini_swatch(r: Rect2, c: Color, selected: bool, hovered: bool) -> void:
		var rim := M.COL_HOT if selected else (M.COL_INK_DEEP if hovered else M.COL_LINE)
		M._draw_round_box(self, r, c, rim, 2 if selected else 1, 3)

	func _draw() -> void:
		if owner_studio == null or not visible:
			return
		_layout_all()
		M.draw_lcd_screen(self, Rect2(Vector2.ZERO, size), false, true)
		var lay := String(owner_studio.get("_layer"))
		var cur_part := String(owner_studio.get("_part"))
		var cur_side := int(owner_studio.get("_side"))
		var cur_tool := String(owner_studio.get("_tool"))
		var cur_rad := int(owner_studio.get("_radius"))
		var cur_brush: Color = owner_studio.get("_brush")
		var is_mirror := bool(owner_studio.get("_mirror"))
		var is_grid := bool(owner_studio.get("_grid"))
		var is_solo := bool(owner_studio.get("_solo"))
		var bk: Book = owner_studio.get("book") as Book
		var act: Actor = owner_studio.get("actor") as Actor
		var f := M.get_body_font()
		var pal: Array = owner_studio.get("_palette_colors") as Array
		var hint := ""
		var rec: Array = owner_studio.get("_recent") as Array

		for it in items:
			var id := String(it["id"])
			var kind := String(it["kind"])
			var r := it["rect"] as Rect2
			var hov := kstate.is_hovered(id)
			var prs := kstate.is_pressed(id)
			match kind:
				"layer":
					var active := String(it["payload"]) == lay
					var icon := String(it.icon)
					M.draw_icon_keycap(self, r, icon, it.label if icon.is_empty() else "", "mint" if active else "normal", prs, hov)
					if hov and not icon.is_empty():
						hint = it.label
				"solo":
					M.draw_icon_keycap(self, r, "", String(it["label"]), "mint" if is_solo else "normal", prs, hov)
				"clear":
					M.draw_icon_keycap(self, r, "", String(it["label"]), "normal", prs, hov)
				"f_expr":
					var ei := int(it["payload"])
					M.draw_icon_keycap(self, r, "", String(it["label"]), "mint" if (act != null and act.expression == ei) else "normal", prs, hov)
				"f_both":
					M.draw_icon_keycap(self, r, "", String(it["label"]), "mint" if (bk != null and bk.both_faces) else "normal", prs, hov)
				"h_part":
					var p_nm := String(P.PARTS[int(it["payload"])])
					M.draw_icon_keycap(self, r, "", String(it["label"]), "mint" if cur_part == p_nm else "normal", prs, hov)
				"part_menu":
					M.draw_icon_keycap(self, r, "", String(it["label"]), "gold", prs, hov)
				"side":
					M.draw_icon_keycap(self, r, "", String(it["label"]), "mint" if cur_side == int(it["payload"]) else "normal", prs, hov)
				"tool":
					M.draw_icon_keycap(self, r, PAINT_ICONS[it.payload], "", "mint" if cur_tool == it.payload else "normal", prs, hov)
					if hov:
						hint = it.label
				"radius":
					M.draw_icon_keycap(self, r, "", String(it["label"]), "mint" if cur_rad == int(it["payload"]) else "normal", prs, hov)
				"mirror":
					M.draw_icon_keycap(self, r, "", String(it["label"]), "mint" if is_mirror else "normal", prs, hov)
				"grid":
					M.draw_icon_keycap(self, r, "", String(it["label"]), "mint" if is_grid else "normal", prs, hov)
				"custom_brush":
					var face_c := M.draw_keycap(self, r, "normal", prs, hov)
					var sw_sz := maxf(10.0, face_c.size.y - 4.0)
					var sw_r := Rect2(face_c.position.x + 3.0, roundf(face_c.position.y + (face_c.size.y - sw_sz) * 0.5), sw_sz + 4.0, sw_sz)
					M._draw_round_box(self, sw_r, cur_brush, M.COL_LINE, 1, 3)
					# Right rainbow prism indicator
					var prx := face_c.end.x - 10.0
					var pry := roundf(face_c.position.y + (face_c.size.y - 6.0) * 0.5)
					draw_rect(Rect2(prx, pry, 3.0, 3.0), M.RAINBOW_STRIPES[0], true)
					draw_rect(Rect2(prx + 3.0, pry, 3.0, 3.0), M.RAINBOW_STRIPES[1], true)
					draw_rect(Rect2(prx, pry + 3.0, 3.0, 3.0), M.RAINBOW_STRIPES[2], true)
					draw_rect(Rect2(prx + 3.0, pry + 3.0, 3.0, 3.0), M.RAINBOW_STRIPES[3], true)
					var hex_s := "#" + cur_brush.to_html(false).to_upper()
					var hx := sw_r.end.x + 4.0
					var hw := maxf(24.0, prx - hx - 3.0)
					M.draw_text(self, f, Vector2(hx, M.text_baseline_y(face_c.position.y, face_c.size.y, 12)), M.fit_text_px(hex_s, hw, 12), HORIZONTAL_ALIGNMENT_LEFT, hw, 12, M.COL_INK_DEEP)
				"chip":
					var ci := int(it["payload"])
					if ci < pal.size():
						var c := pal[ci] as Color
						_draw_mini_swatch(r, c, c.to_rgba32() == cur_brush.to_rgba32(), hov)
				"recent":
					var qi := int(it["payload"])
					if qi < rec.size():
						var c := rec[qi] as Color
						_draw_mini_swatch(r, c, c.to_rgba32() == cur_brush.to_rgba32(), hov)

		if not hint.is_empty():
			M.draw_key_hint(self, hit_map[kstate.hover_id], hint)

	func _gui_input(ev: InputEvent) -> void:
		if owner_studio == null or not visible:
			return
		if kstate.update_click(self, ev, hit_map):
			for it in items:
				if hit_map.has(it.id) and (it.rect as Rect2).has_point(ev.position):
					_activate(it)
					accept_event()
					return

	func _activate(it: Dictionary) -> void:
		var kind := String(it["kind"])
		var r := it["rect"] as Rect2
		ValleyPocketUiTheme.play_sfx("press", self)
		match kind:
			"layer":
				owner_studio.call("_select_layer", String(it["payload"]))
			"solo":
				owner_studio.call("_toggle_solo")
			"clear":
				owner_studio.call("_clear_active_region")
			"f_expr":
				owner_studio.call("_set_face_expr", int(it["payload"]))
			"f_both":
				owner_studio.call("_toggle_both_faces")
			"h_part":
				owner_studio.call("_select_hair_part_at", int(it["payload"]), global_position + Vector2(r.position.x, r.end.y + 2.0))
			"part_menu":
				owner_studio.call("_open_part_menu_at", global_position + Vector2(r.position.x, r.end.y + 2.0))
			"side":
				owner_studio.call("_set_side", int(it["payload"]))
			"tool":
				owner_studio.call("_set_tool", String(it["payload"]))
			"radius":
				owner_studio.call("_set_radius", int(it["payload"]))
			"mirror":
				owner_studio.call("_toggle_mirror")
			"grid":
				owner_studio.call("_toggle_grid")
			"custom_brush":
				owner_studio.call("_open_custom_color", "brush")
			"chip":
				owner_studio.call("_pick_chip", int(it["payload"]))
			"recent":
				owner_studio.call("_pick_recent", int(it["payload"]))


# =============================================================================
# Lifecycle & Millennium Chassis Build
# =============================================================================
func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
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


func _sync_stage_renderer_parity() -> void:
	var is_gl_compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	if cam != null and cam.environment != null:
		cam.environment.ambient_light_energy = 0.52 * (0.05 if is_gl_compat else 1.0)
	if stage_ctrl != null and stage_ctrl.get("post") != null:
		var post_mesh := stage_ctrl.get("post") as MeshInstance3D
		if post_mesh != null and post_mesh.material_override is ShaderMaterial:
			var sm := post_mesh.material_override as ShaderMaterial
			sm.set_shader_parameter("hd2d_enabled", false)
			sm.set_shader_parameter("turbo_mode", false)


func _on_visibility_changed() -> void:
	if view != null:
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	if visible:
		_sync_stage_renderer_parity()
		_update_camera()
		if _board != null:
			_board.recalc_bounds(_uv)
		queue_redraw()
	else:
		_end_input()
		dismiss_picker()
		_cp_target = ""
		_cp_start_snap = {}
		_cp_dirty = false
		if _focus_tween != null:
			_focus_tween.kill()
			_focus_tween = null
		if _turn_tween != null:
			_turn_tween.kill()
			_turn_tween = null


func _is_hero_grooming_only() -> bool:
	return _source_tag in ["vanity", "hero"] and not _allow_full_wardrobe


func _context_title() -> String:
	match _source_tag:
		"onboarding": return "角色自定义"
		"vanity": return "梳妆台"
		"tailor": return "造型工坊"
		"hero": return "全服饰造型" if _allow_full_wardrobe else "外观造型"
		"manager": return "外观造型"
		_: return "角色工坊"


func _context_hint() -> String:
	return ""


func _draw() -> void:
	if size.x < 16.0 or size.y < 16.0:
		return
	M.draw_chassis(self, Rect2(Vector2.ZERO, size), true, M.COL_PANEL)
	var pad := 6.0 if _layout_tier == 0 else (8.0 if _layout_tier == 1 else 12.0)
	var hdr_h := 24.0 if _layout_tier == 0 else (26.0 if _layout_tier == 1 else 30.0)
	var f := M.get_body_font()
	var eh := 10.0 if _layout_tier < 2 else 12.0
	var ew := M.draw_rainbow_emblem(self, Vector2(pad + 2.0, roundf(pad + (hdr_h - (eh + 2.0)) * 0.5)), eh)
	var tx := pad + 2.0 + ew + 6.0
	# Compute exact header right boundary even before first HBoxContainer sort pass!
	var sep_h := 3.0 if _layout_tier == 0 else (4.0 if _layout_tier == 1 else 6.0)
	var buttons_w := 0.0
	for hb in [undo, redo, _btn_random, _btn_more, _btn_close]:
		if hb != null and hb.visible:
			buttons_w += maxf(hb.size.x, hb.custom_minimum_size.x) + sep_h
	var right_lim := (undo.position.x + pad - 8.0) if (undo != null and undo.position.x > 80.0) else (size.x - pad - buttons_w - 8.0)
	var title := _context_title()
	var title_w := M.measure_text_px(title, 12)
	M.draw_text(self, f, Vector2(tx, M.text_baseline_y(pad, hdr_h, 12)), M.fit_text_px(title, maxf(64.0, right_lim - tx), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var hint := _context_hint()
	var hint_x := tx + title_w + 10.0
	if not hint.is_empty() and right_lim - hint_x >= M.measure_text_px(hint, 12):
		M.draw_text(self, f, Vector2(hint_x, M.text_baseline_y(pad, hdr_h, 12)), M.fit_text_px(hint, right_lim - hint_x, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var groove_y := roundf(pad + hdr_h + 3.0)
	M.draw_engraved_groove(self, pad, groove_y, size.x - pad * 2.0)
	if _foot_row != null:
		var foot_groove_y := roundf(_foot_row.position.y + pad - 4.0)
		if foot_groove_y > groove_y + 20.0:
			M.draw_engraved_groove(self, pad, foot_groove_y, size.x - pad * 2.0)


func _build_ui() -> void:
	var pad_sb := StyleBoxEmpty.new()
	pad_sb.content_margin_left = 12.0
	pad_sb.content_margin_right = 12.0
	pad_sb.content_margin_top = 12.0
	pad_sb.content_margin_bottom = 12.0
	add_theme_stylebox_override("panel", pad_sb)

	_root_col = VBoxContainer.new()
	_root_col.add_theme_constant_override("separation", 8)
	add_child(_root_col)

	# --- Header Row (Left custom-drawn Rainbow Emblem + Title | Right Millennium Keycaps) ---
	_top_row = HBoxContainer.new()
	_top_row.add_theme_constant_override("separation", 4)
	_top_row.sort_children.connect(queue_redraw)
	_root_col.add_child(_top_row)

	_title_spacer = Control.new()
	_title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_spacer.custom_minimum_size = Vector2(96.0, 24.0)
	_title_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_row.add_child(_title_spacer)

	undo = MBtn.new("undo", "撤销", "normal", Vector2(28, 24), true, "撤销")
	undo.pressed.connect(_history.bind(false))
	_top_row.add_child(undo)

	redo = MBtn.new("redo", "重做", "normal", Vector2(28, 24), true, "重做")
	redo.pressed.connect(_history.bind(true))
	_top_row.add_child(redo)

	_btn_random = MBtn.new("dice", "随机搭配", "normal", Vector2(28, 24), true, "")
	_btn_random.pressed.connect(_randomize_look)
	_top_row.add_child(_btn_random)

	_btn_more = MBtn.new("folder", "画稿与重置", "normal", Vector2(28, 24), true, "画稿")
	_btn_more.pressed.connect(_open_more_menu)
	_top_row.add_child(_btn_more)

	_btn_close = MBtn.new("close", "关闭", "normal", Vector2(26, 24), true, "")
	_btn_close.pressed.connect(_on_cancel)
	_top_row.add_child(_btn_close)

	# --- Body Split (Left 3D Hero Turntable | Right 4-Tab Visual Atelier) ---
	_body_row = HBoxContainer.new()
	_body_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_row.add_theme_constant_override("separation", 8)
	_root_col.add_child(_body_row)

	# Left Column: Clean 3D Stage + Sleek Bottom Turntable Bar
	_left_col = VBoxContainer.new()
	_left_col.custom_minimum_size = Vector2(204, 0)
	_left_col.add_theme_constant_override("separation", 8)
	_body_row.add_child(_left_col)

	view.own_world_3d = true
	view.positional_shadow_atlas_size = 0
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	view.add_child(cam)
	view.add_child(actor)
	actor.setup(book)

	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_SCALE
	display.texture = view.get_texture()
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.mouse_filter = Control.MOUSE_FILTER_STOP
	display.gui_input.connect(_on_stage_gui_input)
	display.resized.connect(_update_camera)
	stage_ctrl.prepare(view, cam, display)
	_sync_stage_renderer_parity()

	_stage_overlay = _StageOverlay.new(self)
	_stage_frame = _StageBezel.new(display, _stage_overlay)
	_left_col.add_child(_stage_frame)

	_turn_row = HBoxContainer.new()
	_turn_row.add_theme_constant_override("separation", 4)
	_left_col.add_child(_turn_row)
	_btn_turn_l = MBtn.new("chevron_left", "向左转", "normal", Vector2(24, 24), true, "")
	_btn_turn_l.pressed.connect(_rotate_step.bind(-1))
	_turn_row.add_child(_btn_turn_l)
	_btn_turn = MBtn.new("", "回正正面", "normal", Vector2(44, 24), false, HEADINGS[0])
	_btn_turn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_turn.pressed.connect(_front_view)
	_turn_row.add_child(_btn_turn)
	_btn_turn_r = MBtn.new("chevron_right", "向右转", "normal", Vector2(24, 24), true, "")
	_btn_turn_r.pressed.connect(_rotate_step.bind(1))
	_turn_row.add_child(_btn_turn_r)
	_btn_pose = MBtn.new("", "切换动作预览", "normal", Vector2(54, 24), false, POSES[0])
	_btn_pose.pressed.connect(_cycle_pose)
	_turn_row.add_child(_btn_pose)

	# Right Column: 4 Icon-Led Millennium Tabs + Visual Canvas / Paint Atelier
	_right_col = VBoxContainer.new()
	_right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_col.add_theme_constant_override("separation", 8)
	_body_row.add_child(_right_col)

	_mode_row = HBoxContainer.new()
	_mode_row.add_theme_constant_override("separation", 4)
	_right_col.add_child(_mode_row)
	for ti in range(TOP_TABS.size()):
		var td := TOP_TABS[ti]
		var tb := MBtn.new(String(td["icon"]), String(td["label"]), "normal", Vector2(58, 24), false, String(td["label"]))
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(_set_tab.bind(ti))
		_mode_row.add_child(tb)
		_tab_btns.append(tb)

	_style_canvas = _StudioStyleCanvas.new(self)
	_right_col.add_child(_style_canvas)

	_board = _VoxelPixelBoard.new(self)
	_paint_page = _StudioPaintPanel.new(self, _board)
	_right_col.add_child(_paint_page)

	# --- Footer Row (Pixel Name Input + Dice + Feedback + Optional Legacy Buttons + Single Coral CTA) ---
	_foot_row = HBoxContainer.new()
	_foot_row.add_theme_constant_override("separation", 8)
	_root_col.add_child(_foot_row)

	_name_lbl = Label.new()
	_name_lbl.text = ""
	_name_lbl.visible = false
	_foot_row.add_child(_name_lbl)

	name_input = LineEdit.new()
	name_input.max_length = 12
	name_input.custom_minimum_size = Vector2(92, 26)
	name_input.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	name_input.add_theme_font_override("font", M.get_body_font())
	name_input.add_theme_font_size_override("font_size", 12)
	name_input.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, M.COL_SCREEN, 6, 2))
	name_input.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, M.COL_SCREEN, 6, 2))
	name_input.add_theme_stylebox_override("read_only", M.make_pixel_input_style(false, M.COL_SCREEN, 6, 2))
	name_input.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	name_input.add_theme_color_override("font_selected_color", M.COL_SCREEN_INK)
	name_input.add_theme_color_override("selection_color", Color("#F3DEC0"))
	name_input.add_theme_color_override("caret_color", M.COL_HOT)
	_foot_row.add_child(name_input)
	name_input.text = "麦麦"
	name_input.placeholder_text = "称呼"

	_btn_rand_name = MBtn.new("sparkle", "随机名字", "normal", Vector2(26, 26), true, "")
	_btn_rand_name.pressed.connect(_cycle_random_name)
	_foot_row.add_child(_btn_rand_name)

	message = Label.new()
	message.text = ""
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message.add_theme_font_override("font", M.get_body_font())
	message.add_theme_font_size_override("font_size", 12)
	message.add_theme_color_override("font_color", M.COL_SCREEN_DIM)
	_foot_row.add_child(message)

	cohab_button = MBtn.new("heart", "设为同住居民", "normal", Vector2(62, 26), false, "同住")
	cohab_button.visible = false
	cohab_button.pressed.connect(_on_apply_cohab)
	_foot_row.add_child(cohab_button)

	copy_button = MBtn.new("save", "另存新角色", "normal", Vector2(62, 26), false, "另存")
	copy_button.visible = false
	copy_button.pressed.connect(_on_apply.bind(true))
	_foot_row.add_child(copy_button)

	confirm = MBtn.new("check", "保存应用", "coral", Vector2(88, 26), false, "保存应用")
	confirm.pressed.connect(_on_apply.bind(false))
	_foot_row.add_child(confirm)

	# Popups (Bespoke Rounded Millennium Floating Menu — zero native Godot PopupMenu!)
	_selector = _MillenniumPopupMenu.new()
	add_child(_selector)
	_selector.item_selected.connect(func(idx: int) -> void:
		if _menu_cb.is_valid():
			_menu_cb.call(idx)
	)
	# FileDialog allocated lazily on demand to avoid idle 1320x828 Window Viewport allocation

	# Bespoke Millennium Color Picker Popover (mounts over right half, keeps 3D character visible!)
	_color_picker = ColorPickerPop.new()
	_color_picker.live_color_changed.connect(_on_custom_color_live)
	_color_picker.color_confirmed.connect(_on_custom_color_confirmed)
	_color_picker.color_canceled.connect(_on_custom_color_canceled)
	add_child(_color_picker)


func adapt_to_viewport(win_sz: Vector2) -> void:
	var tier := 2
	if win_sz.x <= 580.0 or win_sz.y <= 380.0:
		tier = 0
	elif win_sz.x <= 760.0 or win_sz.y <= 480.0:
		tier = 1
	_layout_tier = tier
	_is_compact = (tier < 2)

	var pad_outer := 12.0 if _is_compact else 20.0
	var max_hw: float = maxf(212.0, floorf((win_sz.x - pad_outer) * 0.5))
	var max_hh: float = maxf(126.0, floorf((win_sz.y - pad_outer) * 0.5))
	var target_hw := 324.0 if _is_compact else 470.0
	var target_hh := 201.0 if _is_compact else 315.0
	var half_w: float = minf(target_hw, max_hw)
	var half_h: float = minf(target_hh, max_hh)
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)

	var panel_w := half_w * 2.0
	var pad_in := 6.0 if tier == 0 else (8.0 if tier == 1 else 12.0)
	var pad_sb := StyleBoxEmpty.new()
	pad_sb.content_margin_left = pad_in
	pad_sb.content_margin_right = pad_in
	pad_sb.content_margin_top = pad_in
	pad_sb.content_margin_bottom = pad_in
	add_theme_stylebox_override("panel", pad_sb)

	if _root_col != null:
		_root_col.add_theme_constant_override("separation", 8 if tier != 2 else 12)
	if _top_row != null:
		_top_row.add_theme_constant_override("separation", 4 if tier != 2 else 8)

	var hdr_h := 24.0 if tier == 0 else (24.0 if tier == 1 else 28.0)
	if _title_spacer != null:
		_title_spacer.custom_minimum_size = Vector2(88.0 if tier == 0 else 108.0, hdr_h)
	for key in [undo, redo, _btn_random, _btn_more, _btn_close]:
		if key != null:
			key.set_key_size(Vector2(26.0 if tier < 2 else 30.0, hdr_h))

	if _body_row != null:
		_body_row.add_theme_constant_override("separation", 8 if tier == 0 else (12 if tier == 1 else 16))
	var left_w := 212.0 if panel_w < 740.0 else 304.0
	if panel_w < 580.0:
		left_w = 148.0 if panel_w < 520.0 else 168.0
	if _left_col != null:
		_left_col.custom_minimum_size.x = left_w
		_left_col.add_theme_constant_override("separation", 4 if _is_compact else 8)
	if _stage_frame != null:
		_stage_frame.custom_minimum_size = Vector2(120.0, 120.0) if _is_compact else Vector2(160.0, 160.0)

	var turn_h := 24.0 if tier < 2 else 28.0
	if _btn_turn_l != null:
		_btn_turn_l.set_key_size(Vector2(22.0 if tier == 0 else 26.0, turn_h))
	if _btn_turn != null:
		_btn_turn.set_key_size(Vector2(42.0 if tier == 0 else 52.0, turn_h))
	if _btn_turn_r != null:
		_btn_turn_r.set_key_size(Vector2(22.0 if tier == 0 else 26.0, turn_h))
	if _btn_pose != null:
		_btn_pose.set_key_size(Vector2(48.0 if tier == 0 else (56.0 if tier == 1 else 68.0), turn_h))

	if _right_col != null:
		_right_col.add_theme_constant_override("separation", 4 if tier == 0 else 8)
	if _mode_row != null:
		_mode_row.add_theme_constant_override("separation", 4)
	var tab_h := 24.0 if tier < 2 else 28.0
	for tb in _tab_btns:
		tb.set_key_size(Vector2(56.0 if tier == 0 else (68.0 if tier == 1 else 84.0), tab_h))

	var canvas_min := Vector2(200.0, 148.0) if tier == 0 else (Vector2(220.0, 176.0) if tier == 1 else Vector2(300.0, 240.0))
	if _style_canvas != null:
		_style_canvas.custom_minimum_size = canvas_min
	if _paint_page != null:
		_paint_page.custom_minimum_size = canvas_min

	var foot_h := 24.0 if tier < 2 else 28.0
	if _foot_row != null:
		_foot_row.add_theme_constant_override("separation", 4 if tier == 0 else 8)
	if name_input != null:
		name_input.custom_minimum_size = Vector2(74.0 if tier == 0 else (92.0 if tier == 1 else 120.0), foot_h)
	if _btn_rand_name != null:
		_btn_rand_name.set_key_size(Vector2(24.0 if tier == 0 else 26.0, foot_h))
	if confirm != null:
		confirm.set_key_size(Vector2(82.0 if tier == 0 else (88.0 if tier == 1 else 104.0), foot_h))
	if copy_button != null:
		copy_button.set_key_size(Vector2(58.0 if _is_compact else 74.0, foot_h))
	if cohab_button != null:
		cohab_button.set_key_size(Vector2(58.0 if _is_compact else 74.0, foot_h))

	_sync_all_ui()
	if _board != null:
		_board.recalc_bounds(_uv)
	_update_camera()
	queue_redraw()


# =============================================================================
# Public API & Backend Ownership Contracts (100% Preserved)
# =============================================================================
func set_wardrobe_access(starter_only: bool, unlocked_ids: Dictionary = {}) -> void:
	_starter_only = starter_only
	_unlocked_ids = unlocked_ids.duplicate(true)
	_choices.clear()


func show_wardrobe() -> void:
	_set_tab(2)


func dismiss_picker() -> bool:
	var closed_any := false
	if _color_picker != null and _color_picker.is_open:
		_color_picker.close_cancel()
		closed_any = true
	if _selector != null and _selector.visible:
		_selector.hide()
		closed_any = true
	if _file_dlg != null and _file_dlg.visible:
		_file_dlg.hide()
		closed_any = true
	return closed_any


func begin(reg: ValleyCharacterRegistry, cid: String, scene_path: String = "") -> void:
	_end_input()
	dismiss_picker()
	_cp_target = ""
	_cp_start_snap = {}
	_cp_dirty = false
	_source_tag = ""
	_allow_full_wardrobe = false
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
	if message != null:
		message.text = ""
	if confirm != null:
		confirm.display_label = "保存应用"
	copy_button.visible = editing
	cohab_button.visible = true
	_set_tab(0)
	show()
	queue_redraw()


func begin_isle_player(
	p_maker: Maker,
	initial_recipe: Dictionary,
	p_display_name: String,
	p_starter_only: bool = true,
	p_unlocked_ids: Dictionary = {},
	source_tag: String = "",
	p_allow_full_wardrobe: bool = false
) -> void:
	_end_input()
	dismiss_picker()
	_cp_target = ""
	_cp_start_snap = {}
	_cp_dirty = false
	_source_tag = source_tag
	_allow_full_wardrobe = p_allow_full_wardrobe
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
	if message != null:
		message.text = ""
	recipe = clean_r.duplicate(true)
	original = clean_r.duplicate(true)
	if _starter_only:
		if _unlocked_ids.is_empty():
			_unlocked_ids = Closet.starter_access()
		_choices = Closet.studio_choices(_unlocked_ids, original)
	_load_book_from_recipe(recipe, "clover")
	if confirm != null:
		confirm.display_label = "创建居民" if _source_tag == "create_resident" else ("确认形象" if _source_tag == "onboarding" else "保存应用")
	copy_button.visible = false
	cohab_button.visible = false
	_set_tab(0)
	show()
	queue_redraw()


func _load_book_from_recipe(r: Dictionary, cid: String = "") -> void:
	_end_input()
	book = Bridge.book_from_recipe(r, cid)
	book.ugc_styles.clear()
	if r.get("styles") is Dictionary:
		var styles_in := r["styles"] as Dictionary
		for slot_k in ["outfit", "bottom", "shoes", "hat", "back"]:
			var eq_gid := Closet.Wardrobe.item(r, slot_k)
			if not eq_gid.is_empty() and styles_in.get(eq_gid) is Dictionary:
				var st_in := styles_in[eq_gid] as Dictionary
				if st_in.get("ugc") is Dictionary:
					book.ugc_styles[slot_k] = {
						"garment_id": eq_gid,
						"ugc": (st_in["ugc"] as Dictionary).duplicate(true),
					}
	if _starter_only:
		_keep_owned_layers(Book.new().snapshot())
	_sync_recipe_from_book()
	actor.apply_book(book)
	actor.set_expression(2)
	actor.mode = 0
	_solo = false
	_zoom = false
	_focus_zone = "full"
	_layer = "face"
	_part = "睁眼"
	_side = 0
	_hair_page = 0
	_wardrobe_page = 0
	_pitch_deg = StageCtrl.PITCH
	_orient(DEFAULT_YAW_DEG)
	_focus_camera_zone("full", DEFAULT_YAW_DEG, false)
	actor.painting_mode = (_right_mode == 1)
	_update_grid()
	_sync_all_ui()
	_update_camera()


func _sync_recipe_from_book() -> void:
	recipe = Bridge.recipe_from_book(book, recipe)
	if _starter_only:
		Closet.sync_studio_outfit(recipe, book, original, _choices, _unlocked_ids)
	McSkinImporter.inject_mc_ugc_into_recipe_styles(recipe, book.ugc_styles)


func _style_available(key: String, idx: int) -> bool:
	if not _choices.has(key) or _choices[key].has(idx):
		return true
	if key != "bottom":
		return false
	var gid: String = _choices.top.get(book.settings.top, "")
	return idx == Bridge.OUTFIT_SIGNATURE_EXTRAS.get(gid, {}).get("bottom", -1)


func _available_indices_for_slot(key: String) -> Array[int]:
	var out: Array[int] = []
	var opts: Array = P.OPTIONS.get(key, []) as Array
	for i in range(opts.size()):
		if _style_available(key, i):
			out.append(i)
	return out


func _keep_owned_layers(previous: Dictionary) -> void:
	if not _starter_only:
		return
	for layer: String in _choices:
		if _style_available(layer, book.settings[layer]):
			continue
		var old: int = previous.settings[layer]
		if not _style_available(layer, old):
			book.settings[layer] = P.Wardrobe.EMPTY[layer]
			continue
		book.settings[layer] = old
		if previous.dyes.has(layer):
			book.dyes[layer] = previous.dyes[layer]
		if previous.overlays.has(layer):
			book.overlays[layer] = previous.overlays[layer]
	book.rebuild()


# =============================================================================
# Tab & Sub-Tab Navigation with Contextual Auto-Framing
# =============================================================================
func _set_tab(ti: int) -> void:
	if _color_picker != null and _color_picker.is_open:
		_color_picker.close_confirm()
	var prev := _tab_idx
	var target_ti := clampi(ti, 0, TOP_TABS.size() - 1)
	if _is_hero_grooming_only() and target_ti == 2:
		target_ti = 0
	_tab_idx = target_ti
	if _is_hero_grooming_only() and _tab_idx == 3 and _layer not in GROOMING_PAINT_LAYERS:
		_layer = "face"
		_part = String((_focus["face"] as Array)[0])
		_side = 0
		_solo = false
		_update_grid()
	if _tab_idx < 3:
		_last_style_tab = _tab_idx
	_right_mode = 1 if _tab_idx == 3 else 0
	if actor != null:
		actor.painting_mode = (_right_mode == 1)
	if _style_canvas != null:
		_style_canvas.visible = (_right_mode == 0)
	if _paint_page != null:
		_paint_page.visible = (_right_mode == 1)
	if prev != _tab_idx:
		_tab_anim_t = 1.0 if DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion() else 0.0
		ValleyPocketUiTheme.play_sfx("tab", self)
		_auto_frame_for_current_tab()
	if _right_mode == 1 and _board != null:
		_board.recalc_bounds(_uv)
	_sync_all_ui()


func _set_right_mode(m: int) -> void:
	if clampi(m, 0, 1) == 1:
		_set_tab(3)
	else:
		_set_tab(_last_style_tab if _last_style_tab < 3 else 0)


func _auto_frame_for_current_tab() -> void:
	if _tab_idx == 0:
		_focus_camera_zone("full", DEFAULT_YAW_DEG, true)
	elif _tab_idx == 1:
		_auto_frame_hair_slot(_hair_slot)
	elif _tab_idx == 2:
		_auto_frame_wardrobe_slot(_wardrobe_slot)
	elif _tab_idx == 3:
		_change_region(true)


func _auto_frame_hair_slot(sl: String) -> void:
	match sl:
		"bangs": _focus_camera_zone("head", 28.0, true)
		"sides": _focus_camera_zone("head", 46.0, true)
		"rear": _focus_camera_zone("head", 138.0, true)
		"locks":
			var cur_l := int(book.settings.get("locks", 0))
			var lock_yaw := 142.0 if cur_l in Thumbs.REAR_LOCKS_INDICES else (-28.0 if cur_l in Thumbs.RIGHT_SIDE_LOCKS_INDICES else 32.0)
			_focus_camera_zone("hat", lock_yaw, true)


func _auto_frame_wardrobe_slot(sl: String) -> void:
	match sl:
		"top": _focus_camera_zone("torso", 16.0, true)
		"bottom": _focus_camera_zone("bottom", -16.0, true)
		"shoes": _focus_camera_zone("shoes", 24.0, true)
		"hat": _focus_camera_zone("hat", 20.0, true)
		"back": _focus_camera_zone("back", 146.0, true)
		"pin": _focus_camera_zone("pin", -18.0, true)
		_: _focus_camera_zone("full", DEFAULT_YAW_DEG, true)


func _select_hair_subtab(sl: String) -> void:
	if _hair_slot == sl:
		return
	_hair_slot = sl
	_hair_page = _page_for_current_selection(sl)
	_tab_anim_t = 1.0 if DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion() else 0.0
	_auto_frame_hair_slot(sl)
	_sync_all_ui()


func _select_wardrobe_subtab(sl: String) -> void:
	if _wardrobe_slot == sl:
		return
	_wardrobe_slot = sl
	_wardrobe_page = _page_for_current_selection(sl)
	_tab_anim_t = 1.0 if DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion() else 0.0
	_auto_frame_wardrobe_slot(sl)
	_sync_all_ui()


func _page_for_current_selection(sl: String) -> int:
	var avail := _available_indices_for_slot(sl)
	var cur := int(book.settings.get(sl, 0))
	var pos := avail.find(cur)
	return maxi(0, pos / 8) if pos >= 0 else 0


func _step_grid_page(is_hair: bool, delta_p: int) -> void:
	var sl := _hair_slot if is_hair else _wardrobe_slot
	var avail := _available_indices_for_slot(sl)
	var total := maxi(1, int(ceil(float(avail.size()) / 8.0)))
	if is_hair:
		_hair_page = clampi(_hair_page + delta_p, 0, total - 1)
	else:
		_wardrobe_page = clampi(_wardrobe_page + delta_p, 0, total - 1)
	if _style_canvas != null:
		_style_canvas.queue_redraw()


# =============================================================================
# Frame Tick, 3D Stage Camera & Turntable Controls
# =============================================================================
func _process(delta: float) -> void:
	if not visible:
		return
	if not _painting_model and actor != null:
		actor.pose(delta)
	var dirty_style := false
	if _tab_anim_t < IsleMotionScript.TAB_SWITCH_DUR_S:
		_tab_anim_t += delta
		dirty_style = true
	if _right_mode == 0 and DisplayServer.get_name() != "headless" and not IsleMotionScript.is_reduced_motion():
		var prev_p := _focus_phase
		_focus_phase = fmod(_focus_phase + delta, 16.0)
		if int(floorf(prev_p * 6.0)) != int(floorf(_focus_phase * 6.0)):
			dirty_style = true
	if dirty_style and _style_canvas != null:
		_style_canvas.queue_redraw()


func _zone_target_framing(zone: String) -> Vector2:
	## Returns Vector2(target_y_unscaled, detail_ortho_height) calibrated for both Pixel 2x zoom and Fine 3D framing.
	var dh: float = float(actor.metrics.get("body_h", 8.0)) - 8.0 if actor != null else 0.0
	match zone:
		"face":
			return Vector2(1.50 + dh * Patch.UNIT_M, 1.82)
		"head":
			return Vector2(1.56 + dh * Patch.UNIT_M, 2.02)
		"hat":
			return Vector2(1.80 + dh * Patch.UNIT_M, 2.12)
		"pin":
			return Vector2(1.54 + dh * Patch.UNIT_M, 1.88)
		"torso":
			return Vector2(0.92 + dh * 0.56 * Patch.UNIT_M, 2.10 + dh * 0.10)
		"back":
			return Vector2(1.00 + dh * 0.56 * Patch.UNIT_M, 2.25 + dh * 0.10)
		"bottom":
			return Vector2(0.56 + dh * 0.34 * Patch.UNIT_M, 1.98 + dh * 0.08)
		"shoes":
			return Vector2(0.22 + dh * 0.14 * Patch.UNIT_M, 1.68 + dh * 0.06)
		_:
			return Vector2(1.42 + dh * 0.52 * Patch.UNIT_M, 3.45 + dh * 0.14)


func _set_cam_focus_y(v: float) -> void:
	_cam_focus_y = v
	_update_camera()


func _set_cam_detail_dist(v: float) -> void:
	_cam_detail_dist = v
	_update_camera()


func _focus_camera_zone(zone: String, target_yaw_deg: float, animate: bool) -> void:
	_focus_zone = zone
	_zoom = (zone != "full")
	var tgt := _zone_target_framing(zone)
	if _focus_tween != null:
		_focus_tween.kill()
	if animate and is_inside_tree() and DisplayServer.get_name() != "headless" and not IsleMotionScript.is_reduced_motion():
		_focus_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_focus_tween.tween_method(_set_cam_focus_y, _cam_focus_y, tgt.x, 0.24)
		_focus_tween.tween_method(_set_cam_detail_dist, _cam_detail_dist, tgt.y, 0.24)
	else:
		_cam_focus_y = tgt.x
		_cam_detail_dist = tgt.y
	_rotate_to(target_yaw_deg, animate)
	_update_camera()


func _update_camera() -> void:
	if stage_ctrl == null or actor == null:
		return
	actor.set_pixel_perfect_mode(not stage_ctrl.detail, _pitch_deg)
	var ys: float = actor.scale.y
	# When focus tween is idle, stay synced with current body_h ratio changes
	if _focus_tween == null or not _focus_tween.is_running():
		var tgt := _zone_target_framing(_focus_zone if _zoom else "full")
		_cam_focus_y = tgt.x
		_cam_detail_dist = tgt.y
	var center := Vector3(0.0, _cam_focus_y * ys, 0.0)
	stage_ctrl.frame(_pitch_deg, _zoom, center, _cam_detail_dist)
	if _stage_overlay != null:
		_stage_overlay.queue_redraw()


func _set_model_draw(en: bool) -> void:
	_model_draw = en
	_sync_all_ui()


func _toggle_render_mode() -> void:
	stage_ctrl.detail = not stage_ctrl.detail
	if not stage_ctrl.detail:
		_pitch_deg = StageCtrl.PITCH
	_update_camera()


func _toggle_zoom() -> void:
	if _zoom:
		_focus_camera_zone("full", _yaw, true)
	else:
		var z := "head"
		if _tab_idx == 2:
			match _wardrobe_slot:
				"top": z = "torso"
				"bottom": z = "bottom"
				"shoes": z = "shoes"
				"hat": z = "hat"
				"back": z = "back"
				"pin": z = "pin"
		elif _tab_idx == 3:
			z = _zone_for_paint_layer(_layer, _part)
		elif _tab_idx == 0:
			z = "face"
		_focus_camera_zone(z, _yaw, true)


func _zone_for_paint_layer(lay: String, part_name: String) -> String:
	match lay:
		"face": return "face"
		"hair": return "head"
		"hat": return "hat"
		"top": return "torso"
		"bottom": return "bottom"
		"shoes": return "shoes"
		"back": return "back"
		"skin":
			if part_name == "头部": return "head"
			if part_name in ["右腿", "左腿"]: return "bottom"
			return "torso"
		_: return "full"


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
		_btn_turn.display_label = HEADINGS[_nearest_yaw_step(_yaw)]
		_btn_turn.queue_redraw()


func _rotate_to(deg: float, animate: bool) -> void:
	if _turn_tween != null:
		_turn_tween.kill()
	if animate and is_inside_tree() and DisplayServer.get_name() != "headless" and not IsleMotionScript.is_reduced_motion():
		_turn_tween = create_tween()
		_turn_tween.tween_method(_orient, _yaw, _yaw + wrapf(deg - _yaw, -180.0, 180.0), 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		_orient(deg)


func _rotate_step(dir_s: int) -> void:
	_rotate_to(YAW_STEPS[posmod(_nearest_yaw_step(_yaw) + dir_s, YAW_STEPS.size())], true)


func _front_view() -> void:
	_pitch_deg = StageCtrl.PITCH
	_focus_camera_zone("full", DEFAULT_YAW_DEG, true)


func _cycle_pose() -> void:
	actor.mode = (actor.mode + 1) % POSES.size()
	if _btn_pose != null:
		_btn_pose.display_label = POSES[actor.mode]
		_btn_pose.queue_redraw()


# =============================================================================
# Styling Actions (Presets, Randomize, Skin, Eyes, Blush, Hair, Wardrobe)
# =============================================================================
func _apply_preset(idx: int) -> void:
	_end_input()
	if idx < 0 or idx >= P.PRESETS.size():
		return
	var previous := book.snapshot()
	book.apply_preset(idx)
	var desired: Dictionary = book.settings.duplicate()
	_keep_owned_layers(previous)
	var kept_locked := false
	if _starter_only:
		for layer: String in _choices:
			if int(book.settings.get(layer, -1)) != int(desired.get(layer, -1)):
				kept_locked = true
				break
	_sync_recipe_from_book()
	actor.refresh()
	_solo = false
	_ensure_visible_selection()
	_update_grid()
	_sync_all_ui()
	_focus_camera_zone("full", DEFAULT_YAW_DEG, true)
	if message != null:
		var pname := String(P.PRESETS[idx]["name"])
		if kept_locked:
			message.text = "已套用「%s」，未拥有的衣物保留原穿搭" % pname
		else:
			message.text = "已套用「%s」" % pname


## Head-to-body slider drag. book.style() commits every step, so only the first
## step's history entry is kept: the whole drag undoes in one go.
var _ratio_drag_origin := -1
var _ratio_drag_changed := false


func _begin_ratio_drag() -> void:
	_end_input()
	_ratio_drag_origin = int(book.settings.get("ratio", 0))
	_ratio_drag_changed = false


func _preview_ratio(idx: int) -> void:
	if int(book.settings.get("ratio", -1)) == idx or not _style_available("ratio", idx):
		return
	var before := book.past.size()
	book.style("ratio", idx)
	if book.past.size() > before or book.past.size() == Book.MAX_HISTORY:
		if _ratio_drag_changed:
			book.past.pop_back()
		_ratio_drag_changed = true
	actor.refresh("ratio")
	if _style_canvas != null:
		_style_canvas.queue_redraw()


func _end_ratio_drag(cancel: bool = false) -> void:
	if cancel and _ratio_drag_origin >= 0:
		_preview_ratio(_ratio_drag_origin)
	if _ratio_drag_changed and int(book.settings.get("ratio", 0)) == _ratio_drag_origin:
		book.past.pop_back()
	_ratio_drag_origin = -1
	_ratio_drag_changed = false
	_sync_recipe_from_book()
	_sync_all_ui()
	_focus_camera_zone("full", DEFAULT_YAW_DEG, true)


func _select_style(idx: int, key: String) -> void:
	if not _style_available(key, idx):
		return
	_end_input()
	var cleared_bottom := false
	if int(book.settings.get(key, -1)) != idx:
		book.style(key, idx)
		if key == "top" and _starter_only and not _style_available("bottom", book.settings.bottom):
			book.settings.bottom = P.Wardrobe.EMPTY.bottom
			book.overlays.bottom = P.blank("bottom")
			book.rebuild("bottom")
			cleared_bottom = true
	_sync_recipe_from_book()
	if cleared_bottom:
		actor.refresh("bottom")
	actor.refresh(key)
	_ensure_visible_selection()
	_update_grid()
	_sync_all_ui()
	if key == "ratio":
		_focus_camera_zone("full", DEFAULT_YAW_DEG, true)
	elif key == "locks":
		_focus_camera_zone("hat", 142.0 if idx in Thumbs.REAR_LOCKS_INDICES else 32.0, true)
	else:
		_update_camera()


func _available_pin_glasses_ids() -> Array[String]:
	var out: Array[String] = []
	for gid_v in Closet.Wardrobe.SLOTS.get("glasses", []):
		var gid := String(gid_v)
		if gid.is_empty():
			continue
		if not _starter_only or not _unlocked_ids.get(gid, []).is_empty():
			out.append(gid)
	return out


func _wardrobe_dye_options_for_current() -> Dictionary:
	var sl := _wardrobe_slot
	if sl == "back":
		return {"supported": false, "slot": "back", "layer": "back", "gid": "", "allowed": [], "current": 0}
	var closet_slot := "outfit" if sl == "top" else ("clip" if sl == "pin" else sl)
	var gid := ""
	var cur_hex := ""
	if sl == "pin":
		if (int(book.settings.get("pin", 0)) % 2) != 1:
			return {"supported": false, "slot": "clip", "layer": "pin", "gid": "", "allowed": [], "current": 0}
		gid = book.clip_id
		cur_hex = book.clip_dye
	else:
		gid = Closet.garment_from_recipe(recipe, closet_slot)
		if gid.is_empty():
			return {"supported": false, "slot": closet_slot, "layer": sl, "gid": "", "allowed": [], "current": 0}
		cur_hex = String(book.dyes.get(sl, ""))
	var allowed: Array = Closet.all_dye_indices() if not _starter_only else (_unlocked_ids.get(gid, [0]) as Array).duplicate()
	var cur_idx := Bridge.MAKER_DYE_HEX.find(cur_hex.strip_edges().trim_prefix("#").to_lower())
	if cur_idx < 0:
		cur_idx = 0
	return {
		"supported": true,
		"slot": closet_slot,
		"layer": sl,
		"gid": gid,
		"allowed": allowed,
		"current": cur_idx,
	}


func select_wardrobe_dye(dye_idx: int) -> bool:
	var info := _wardrobe_dye_options_for_current()
	if not bool(info.get("supported", false)):
		return false
	var dv := clampi(dye_idx, 0, Maker.DYES.size() - 1)
	var allowed: Array = info.get("allowed", []) as Array
	if not (dv in allowed):
		return false
	_end_input()
	var closet_slot := String(info["slot"])
	var layer := String(info["layer"])
	var gid := String(info["gid"])
	var hex := String(Bridge.MAKER_DYE_HEX[dv])
	book.begin()
	if closet_slot == "clip":
		book.clip_dye = hex
	elif dv == 0:
		book.dyes.erase(layer)
	else:
		book.dyes[layer] = hex
	if dv == 0 and gid == Closet.garment_from_recipe(original, closet_slot):
		var dk := Closet._primary_dye_key(closet_slot)
		if not dk.is_empty():
			original[dk] = 0
	if closet_slot != "clip":
		book.rebuild(layer)
	book.edited = true
	book.commit()
	_sync_recipe_from_book()
	actor.refresh(layer)
	_sync_all_ui()
	return true


func select_wardrobe_garment(closet_slot: String, gid: String, dye_idx: int = -1) -> bool:
	if not (closet_slot in Closet.VALID_SLOTS):
		return false
	if _starter_only and not gid.is_empty():
		var allowed_g: Array = _unlocked_ids.get(gid, []) as Array
		if allowed_g.is_empty():
			return false
		if dye_idx >= 0 and not (dye_idx in allowed_g):
			return false
	_end_input()
	if closet_slot == "glasses":
		book.begin()
		if gid.is_empty():
			book.settings["pin"] = int(book.settings.get("pin", 0)) & 1
		else:
			book.glasses_id = gid
			book.settings["pin"] = int(book.settings.get("pin", 0)) | 2
		book.edited = true
		book.commit()
		_sync_recipe_from_book()
		actor.refresh("pin")
		_sync_all_ui()
		return true
	if closet_slot == "clip":
		var prev_clip := book.clip_id
		book.begin()
		if gid.is_empty():
			book.settings["pin"] = int(book.settings.get("pin", 0)) & 2
			book.clip_dye = ""
			original["clip_color"] = 0
		else:
			book.clip_id = gid
			book.settings["pin"] = int(book.settings.get("pin", 0)) | 1
			if dye_idx >= 0:
				var dv := clampi(dye_idx, 0, Maker.DYES.size() - 1)
				book.clip_dye = String(Bridge.MAKER_DYE_HEX[dv])
				if dv == 0:
					original["clip_color"] = 0
			elif gid != prev_clip:
				book.clip_dye = ""
				if gid == Closet.garment_from_recipe(original, "clip"):
					original["clip_color"] = 0
		book.edited = true
		book.commit()
		_sync_recipe_from_book()
		actor.refresh("pin")
		_sync_all_ui()
		return true
	var layer := "top" if closet_slot == "outfit" else closet_slot
	var ids_map: Dictionary = Closet.STUDIO_LAYERS.get(layer, {}) as Dictionary
	var mid := Closet.maker_id_for_garment(gid)
	var target_idx := int(P.Wardrobe.EMPTY.get(layer, 0)) if gid.is_empty() else int(ids_map.get(mid, -1))
	if target_idx < 0:
		return false
	if _choices.has(layer) and not gid.is_empty():
		_choices[layer][target_idx] = gid
	_wardrobe_slot = layer
	_select_style(target_idx, layer)
	if not gid.is_empty() and dye_idx >= 0 and not Closet._primary_dye_key(closet_slot).is_empty():
		return select_wardrobe_dye(dye_idx)
	return true


func _pick_skin_tone(idx: int) -> void:
	_end_input()
	book.recolor(true, Color(String(P.TONES[idx])))
	actor.repaint("skin", _part)
	_sync_recipe_from_book()
	_sync_all_ui()
	if _tab_idx == 0:
		_focus_camera_zone("full", DEFAULT_YAW_DEG, true)


func _pick_hair_dye(idx: int) -> void:
	_end_input()
	book.recolor(false, Color(String(P.DYES[idx])))
	actor.repaint("hair", _part)
	_sync_recipe_from_book()
	_sync_all_ui()


func _pick_eye_preset(idx: int) -> void:
	_end_input()
	if Thumbs.apply_eye_preset_to_book(book, idx):
		actor.repaint("face", _part)
		_sync_recipe_from_book()
		_sync_all_ui()
		if _tab_idx == 0:
			_focus_camera_zone("face", 10.0, true)
		if message != null:
			message.text = "瞳色 · %s" % String(Thumbs.EYE_PRESETS[idx]["name"])


func _pick_blush_preset(idx: int) -> void:
	_end_input()
	if Thumbs.apply_blush_preset_to_book(book, idx):
		actor.repaint("face", _part)
		_sync_recipe_from_book()
		_sync_all_ui()
		if _tab_idx == 0:
			_focus_camera_zone("face", -10.0, true)


func _open_custom_color(target: String) -> void:
	if _color_picker == null:
		return
	_end_input()
	_cp_target = target
	_cp_dirty = false
	_cp_start_snap = {} if target == "brush" else book.snapshot()
	var title_s := "自定义颜色"
	var start_c := _brush
	match target:
		"skin":
			title_s = "自定义肤色"
			start_c = book.tone
			_focus_camera_zone("head", 16.0, true)
		"hair":
			title_s = "自定义发色"
			start_c = book.dye
		"eye":
			title_s = "自定义瞳色"
			start_c = Thumbs.get_current_eye_color(book)
			_focus_camera_zone("face", 10.0, true)
		"blush":
			title_s = "自定义腮红"
			start_c = Thumbs.get_current_blush_color(book)
			_focus_camera_zone("face", -10.0, true)
		"brush":
			title_s = "自定义画笔色"
			start_c = _brush
	_color_picker.open_picker(target, title_s, start_c, _right_col)


func _apply_custom_target_live(c: Color) -> void:
	var safe := P.Atlas.sanitize_non_black(Color.from_rgba8(c.r8, c.g8, c.b8))
	match _cp_target:
		"brush":
			_set_brush(safe)
		"skin":
			if not _cp_start_snap.is_empty():
				var orig_skin: Image = _cp_start_snap["skin"] as Image
				var orig_tone: Color = _cp_start_snap["tone"]
				var work_skin: Image = orig_skin.duplicate()
				var orig_u32 := orig_tone.to_rgba32()
				for y in work_skin.get_height():
					for x in work_skin.get_width():
						if work_skin.get_pixel(x, y).to_rgba32() == orig_u32:
							work_skin.set_pixel(x, y, safe)
				book.images["skin"] = work_skin
				book.tone = safe
				actor.repaint("skin", _part)
		"hair":
			book.dye = safe
			book.rebuild("hair")
			actor.repaint("hair", _part)
		"eye":
			if not _cp_start_snap.is_empty():
				book.images["face"] = (_cp_start_snap["face"] as Image).duplicate()
			Thumbs.apply_custom_eye_color(book, safe, false)
			actor.repaint("face", _part)
		"blush":
			if not _cp_start_snap.is_empty():
				book.images["face"] = (_cp_start_snap["face"] as Image).duplicate()
			Thumbs.apply_custom_blush_color(book, safe, false, false)
			actor.repaint("face", _part)


func _on_custom_color_live(c: Color) -> void:
	_cp_dirty = true
	_apply_custom_target_live(c)
	# Keep hair card grid from re-baking 8 3D thumbnails mid-drag; other tabs update instantaneously!
	if _cp_target != "hair" and _style_canvas != null and _style_canvas.visible:
		_style_canvas.queue_redraw()


func _on_custom_color_confirmed(c: Color) -> void:
	var target := _cp_target
	var had_change := _cp_dirty
	var snap := _cp_start_snap
	_cp_target = ""
	_cp_start_snap = {}
	_cp_dirty = false
	var safe := P.Atlas.sanitize_non_black(Color.from_rgba8(c.r8, c.g8, c.b8))
	if target == "brush":
		_set_brush(safe)
		_recent.erase(_brush)
		_recent.push_front(_brush)
		if _recent.size() > 5:
			_recent.pop_back()
		_sync_all_ui()
		return
	if had_change and not snap.is_empty():
		_cp_target = target
		_cp_start_snap = snap
		_apply_custom_target_live(safe)
		_cp_target = ""
		_cp_start_snap = {}
		book.past.append(snap)
		if book.past.size() > Book.MAX_HISTORY:
			book.past.pop_front()
		book.future.clear()
		_sync_recipe_from_book()
		_sync_all_ui()
		if message != null:
			var label_map := {"skin": "肤色", "hair": "发色", "eye": "瞳色", "blush": "腮红"}
			message.text = "已应用自定义%s #%s" % [String(label_map.get(target, "颜色")), safe.to_html(false).to_upper()]


func _on_custom_color_canceled(orig: Color) -> void:
	var target := _cp_target
	var snap := _cp_start_snap
	_cp_target = ""
	_cp_start_snap = {}
	_cp_dirty = false
	if target == "brush":
		_set_brush(orig)
		return
	if not snap.is_empty():
		book.restore(snap)
		actor.refresh()
		actor.repaint("face", _part)
		_sync_recipe_from_book()
		_sync_all_ui()


func _randomize_look() -> void:
	_end_input()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	book.begin()
	# Pick harmonious non-empty hair combo + dye + ratio
	for h_slot: String in ["bangs", "sides", "rear"]:
		var opts_h: Array = P.OPTIONS[h_slot] as Array
		if opts_h.size() > 1:
			book.settings[h_slot] = rng.randi_range(0, opts_h.size() - 2)
	var locks_n := (P.OPTIONS["locks"] as Array).size()
	book.settings["locks"] = 0 if rng.randf() < 0.45 else rng.randi_range(1, maxi(1, locks_n - 1))
	book.dye = Color(String(P.DYES[rng.randi_range(0, P.DYES.size() - 1)]))
	book.overlays["hair"] = P.blank("hair")
	book.settings["ratio"] = rng.randi_range(0, P.RATIOS.size() - 1)
	# Randomize owned wardrobe pieces only in full studio / onboarding / partner modes (never overwrite hero closet at vanity!)
	if not _is_hero_grooming_only():
		for w_slot: String in ["top", "bottom", "shoes", "hat", "back"]:
			var avail := _available_indices_for_slot(w_slot)
			if avail.is_empty():
				continue
			if w_slot in ["hat", "back"] and rng.randf() < 0.50:
				book.settings[w_slot] = 0
			else:
				var non_empty: Array[int] = []
				for idx_a in avail:
					if not Thumbs.is_empty_style(w_slot, idx_a):
						non_empty.append(idx_a)
				var pool := non_empty if (w_slot in ["top", "shoes"] and not non_empty.is_empty()) else avail
				book.settings[w_slot] = pool[rng.randi_range(0, pool.size() - 1)]
			book.dyes.erase(w_slot)
			book.ugc_styles.erase("outfit" if w_slot == "top" else w_slot)
			if book.overlays.has(w_slot):
				book.overlays[w_slot] = P.blank(w_slot)
	book.rebuild()
	# Also randomize eye color cleanly inside the same single undo transaction
	var ei := rng.randi_range(0, Thumbs.EYE_PRESETS.size() - 1)
	var eye_top := Color(String(Thumbs.EYE_PRESETS[ei]["top"]))
	var eye_bot := Color(String(Thumbs.EYE_PRESETS[ei]["bot"]))
	Thumbs.apply_custom_eye_color(book, eye_top.lerp(eye_bot, 0.48), false)
	book.edited = true
	book.commit()
	_sync_recipe_from_book()
	actor.refresh()
	actor.repaint("face", _part)
	_solo = false
	_ensure_visible_selection()
	_update_grid()
	_sync_all_ui()
	_update_camera()
	ValleyPocketUiTheme.play_sfx("confirm", self)
	if message != null:
		message.text = "已随机搭配"


func _cycle_random_name() -> void:
	if name_input == null or SUGGESTIONS.is_empty():
		return
	_name_sug_idx = (_name_sug_idx + 1) % SUGGESTIONS.size()
	if SUGGESTIONS[_name_sug_idx] == name_input.text.strip_edges():
		_name_sug_idx = (_name_sug_idx + 1) % SUGGESTIONS.size()
	name_input.text = SUGGESTIONS[_name_sug_idx]
	ValleyPocketUiTheme.play_sfx("press", self)


# =============================================================================
# Paint Atelier Actions (Preserved 100%)
# =============================================================================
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
			for fi in range(0, f_arr.size(), 6):
				if f_arr[fi] is Array and (f_arr[fi] as Array).size() > 4:
					var title := String((f_arr[fi] as Array)[4])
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
	if _is_hero_grooming_only() and k not in GROOMING_PAINT_LAYERS:
		return
	if k in P.Wardrobe.EMPTY and int(book.settings[k]) == int(P.Wardrobe.EMPTY[k]):
		_set_tab(2)
		_select_wardrobe_subtab(k)
		if message != null:
			message.text = "请先在穿搭中选好款式再手绘"
		return
	if k == "hair" and (book.images["hair"] as Image).is_invisible():
		_set_tab(1)
		if message != null:
			message.text = "请先在发型中选好款式再手绘"
		return
	_solo = (k == "skin")
	_layer = k
	_part = String((_focus[k] as Array)[0])
	_side = int((_focus[k] as Array)[1])
	_ensure_visible_selection()
	_change_region(true)


func _open_popup_menu_at(gpos: Vector2, items: Array, cur_idx: int, cb: Callable) -> void:
	_end_input()
	_menu_cb = cb
	if _selector != null:
		_selector.open_at(gpos, items, cur_idx)


func _open_part_menu_at(gpos: Vector2) -> void:
	var names := _visible_parts()
	if names.is_empty():
		return
	_open_popup_menu_at(gpos, names, names.find(_part), func(i: int) -> void:
		_part = String(names[i])
		_side = 0
		_change_region(true)
	)


func _set_side(s: int) -> void:
	_side = clampi(s, 0, 5)
	_change_region(true)


func _select_hair_part_at(idx: int, gpos: Vector2) -> void:
	var p_name: String = P.PARTS[idx]
	var slot_k := P.hair_slot(p_name)
	if not P.enabled(p_name, int(book.settings[slot_k])):
		_open_popup_menu_at(gpos, P.OPTIONS[slot_k] as Array, int(book.settings[slot_k]), _select_style.bind(slot_k))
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
	if _tab_idx == 0:
		_focus_camera_zone("face", 8.0, true)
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
		var pz := _zone_for_paint_layer(_layer, _part)
		_focus_camera_zone(pz, target_y, true)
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
	_brush = P.Atlas.sanitize_non_black(Color.from_rgba8(c.r8, c.g8, c.b8))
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
	if undo != null:
		undo.disabled = book.past.is_empty()
		undo.queue_redraw()
	if redo != null:
		redo.disabled = book.future.is_empty()
		redo.queue_redraw()
	if _btn_pose != null:
		_btn_pose.display_label = POSES[actor.mode]
		_btn_pose.queue_redraw()
	if _btn_turn != null:
		_btn_turn.display_label = HEADINGS[_nearest_yaw_step(_yaw)]
		_btn_turn.queue_redraw()
	var hide_ward_tab := _is_hero_grooming_only()
	for ti in range(_tab_btns.size()):
		if ti == 2:
			_tab_btns[ti].visible = not hide_ward_tab
		_tab_btns[ti].is_active_pressed = (_tab_idx == ti)
		_tab_btns[ti].queue_redraw()
	actor.isolated = _layer if (_solo and _right_mode == 1) else ""
	actor.show_layers()
	_refresh_palette()
	if _stage_overlay != null:
		_stage_overlay.queue_redraw()
	if _style_canvas != null:
		_style_canvas.queue_redraw()
	if _paint_page != null:
		_paint_page.queue_redraw()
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


func _history(is_redo: bool) -> void:
	_end_input()
	if not book.undo(is_redo):
		return
	_sync_recipe_from_book()
	actor.refresh()
	_ensure_visible_selection()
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
			# In Styling tabs (基础/发型/穿搭), dragging the 3D stage ALWAYS orbits smoothly — zero accidental painting!
			var allow_paint := (_right_mode == 1) and _model_draw
			var hit := _model_hit(mb.position) if (_right_mode == 1) else {}
			if _is_hero_grooming_only() and not hit.is_empty() and String(hit.get("key", "")) not in GROOMING_PAINT_LAYERS:
				hit = {}
			var pick_now := (_right_mode == 1) and (mb.alt_pressed or _tool == "pick")
			var spin_now := (_right_mode == 0) or mb.button_index == MOUSE_BUTTON_MIDDLE or Input.is_key_pressed(KEY_SPACE)
			if spin_now or hit.is_empty() or (not allow_paint and not pick_now and mb.button_index == MOUSE_BUTTON_LEFT):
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
				if _right_mode == 1 and not _drag_moved and mb.position.distance_to(_drag_begin) < 4.0:
					var hit2 := _model_hit(mb.position)
					var hk2 := String(hit2.get("key", ""))
					if not hk2.is_empty() and (not _is_hero_grooming_only() or hk2 in GROOMING_PAINT_LAYERS):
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
			if stage_ctrl.detail:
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


# =============================================================================
# Compact Header Menu: Import / Export / Reset
# =============================================================================
func _open_more_menu() -> void:
	if _btn_more == null:
		return
	var gpos := _btn_more.global_position + Vector2(-42.0, _btn_more.size.y + 2.0)
	var items := [
		"导入画稿 / MC皮肤",
		"导出当前图层",
		"导出全部图层",
		"---",
		"清除当前叠画",
		"还原默认麦麦",
		"清空脸部表情",
		"取下全部头发",
	]
	_open_popup_menu_at(gpos, items, -1, _on_more_menu_choice)


func _on_more_menu_choice(idx: int) -> void:
	match idx:
		0: _open_import_file()
		1: _export_by_idx(Book.LAYERS.find(_layer))
		2: _export_by_idx(Book.LAYERS.size())
		4: _apply_reset_choice(0)
		5: _apply_reset_choice(1)
		6: _apply_reset_choice(2)
		7: _apply_reset_choice(3)


func _open_import_file() -> void:
	_end_input()
	if OS.has_feature("web") and DisplayServer.get_name() != "headless":
		_open_web_png_picker()
		return
	if _file_dlg == null:
		if not ClassDB.class_exists(&"FileDialog"):
			return
		_file_dlg = ClassDB.instantiate(&"FileDialog") as Node
		if _file_dlg == null:
			return
		_file_dlg.set(&"access", 2) # FileDialog.ACCESS_FILESYSTEM
		_file_dlg.set(&"file_mode", 0) # FileDialog.FILE_MODE_OPEN_FILE
		_file_dlg.set(&"use_native_dialog", true)
		_file_dlg.set(&"filters", PackedStringArray(["*.png ; PNG / Minecraft Skin"]))
		_file_dlg.connect(&"file_selected", func(p: String) -> void: _on_files_dropped(PackedStringArray([p])))
		add_child(_file_dlg)
	_file_dlg.call(&"popup_centered_ratio", 0.65)


func _open_web_png_picker() -> void:
	if not OS.has_feature("web"):
		return
	if _web_png_cb == null:
		_web_png_cb = JavaScriptBridge.create_callback(_on_web_png_uploaded)
	var win := JavaScriptBridge.get_interface("window")
	if win == null:
		return
	win._mvStudioPngCb = _web_png_cb
	JavaScriptBridge.eval("""
		(function(maxBytes){
			var inp = document.getElementById('_mv_studio_png_input');
			if (!inp && document.body) {
				inp = document.createElement('input');
				inp.id = '_mv_studio_png_input';
				inp.type = 'file';
				inp.accept = '.png,image/png';
				inp.style.display = 'none';
				inp.addEventListener('change', function(ev){
					var f = ev.target && ev.target.files && ev.target.files[0];
					if (!f || !window._mvStudioPngCb) return;
					if (typeof f.size === 'number' && (f.size <= 0 || f.size > maxBytes)) {
						window._mvStudioPngCb('');
						return;
					}
					var r = new FileReader();
					r.onload = function(){
						var s = String(r.result || '');
						var comma = s.indexOf(',');
						if (window._mvStudioPngCb) window._mvStudioPngCb(comma >= 0 ? s.slice(comma + 1) : '');
					};
					r.onerror = function(){ if (window._mvStudioPngCb) window._mvStudioPngCb(''); };
					r.readAsDataURL(f);
				});
				document.body.appendChild(inp);
			}
			if (inp) { inp.value = ''; inp.click(); }
		})(%d);
	""" % McSkinImporter.MAX_SKIN_FILE_BYTES, true)


func _on_web_png_uploaded(args: Array) -> void:
	if not visible or args.is_empty():
		return
	var b64 := String(args[0]).strip_edges()
	if b64.is_empty() or b64.length() > McSkinImporter.MAX_SKIN_FILE_BYTES * 2:
		if message != null:
			message.text = "格式不匹配"
		return
	import_png_buffer(Marshalls.base64_to_raw(b64))


func import_png_buffer(buf: PackedByteArray) -> String:
	var decoded := McSkinImporter.decode_png_buffer_safe(buf)
	if decoded == null:
		return ""
	return _apply_decoded_import_image(decoded, true)


func import_mc_skin_image(raw: Image) -> bool:
	return _apply_decoded_import_image(raw, true) == "mc_skin"


func _apply_decoded_import_image(decoded: Image, finalize_ui: bool) -> String:
	if decoded == null:
		return ""
	var previous := book.snapshot()
	var k := book.load_layer(decoded, false)
	if k.is_empty():
		return ""
	if k == "mc_skin":
		# Sync _choices so starter/owned basic cuts chosen by MC importer pass sync_studio_outfit cleanly
		if _starter_only:
			for slot_pair in [["outfit", "top"], ["bottom", "bottom"], ["shoes", "shoes"], ["hat", "hat"], ["back", "back"]]:
				var sl_k: String = slot_pair[0]
				var lay_k: String = slot_pair[1]
				var st_entry: Variant = book.ugc_styles.get(sl_k, null)
				var want_gid := String((st_entry as Dictionary).get("garment_id", "")) if st_entry is Dictionary else String(book.garment_ids.get(sl_k, ""))
				if sl_k == "shoes" and want_gid.is_empty() and int(book.settings.get("shoes", 0)) == 16:
					want_gid = "shoes_barefoot"
				if not want_gid.is_empty() and not (_unlocked_ids.get(want_gid, []) as Array).is_empty() and _choices.has(lay_k):
					(_choices[lay_k] as Dictionary)[int(book.settings.get(lay_k, 0))] = want_gid
			if _choices.has("pin") and _choices["pin"] is Dictionary:
				var pin_ch := _choices["pin"] as Dictionary
				if not book.clip_id.is_empty() and not (_unlocked_ids.get(book.clip_id, []) as Array).is_empty():
					pin_ch[1] = book.clip_id
					pin_ch[3] = book.clip_id
				if not book.glasses_id.is_empty() and not (_unlocked_ids.get(book.glasses_id, []) as Array).is_empty():
					pin_ch[2] = book.glasses_id
		_keep_owned_layers(previous)
		book.past.append(previous)
		if book.past.size() > Book.MAX_HISTORY:
			book.past.pop_front()
		book.future.clear()
		if finalize_ui:
			_finalize_imported_layer("mc_skin")
		return "mc_skin"
	if _is_hero_grooming_only() and k not in GROOMING_PAINT_LAYERS:
		book.restore(previous)
		return ""
	_keep_owned_layers(previous)
	book.past.append(previous)
	if book.past.size() > Book.MAX_HISTORY:
		book.past.pop_front()
	book.future.clear()
	if finalize_ui:
		_finalize_imported_layer(k)
	return k


func _finalize_imported_layer(loaded: String) -> void:
	_sync_recipe_from_book()
	actor.refresh()
	if loaded == "mc_skin":
		_layer = "face"
		actor.set_expression(2)
		_focus["face"] = ["睁眼", 0]
		_part = "睁眼"
		_side = 0
		_ensure_visible_selection()
		_solo = false
		_update_grid()
		_focus_camera_zone("full", DEFAULT_YAW_DEG, true)
		_sync_all_ui()
		_update_camera()
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if message != null:
			message.text = "已导入 MC 皮肤与服饰印花"
		return
	_layer = loaded
	if _layer == "face":
		actor.set_expression(2)
		_focus["face"] = ["睁眼", 0]
	_part = String((_focus[_layer] as Array)[0])
	_side = int((_focus[_layer] as Array)[1])
	_ensure_visible_selection()
	_solo = false
	_change_region(true)
	if message != null:
		message.text = "已导入" + String(P.TITLES[_layer])


func _on_files_dropped(paths: PackedStringArray) -> void:
	if not visible:
		return
	_end_input()
	var loaded := ""
	for p in paths:
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null or f.get_length() > McSkinImporter.MAX_SKIN_FILE_BYTES:
			continue
		var decoded := McSkinImporter.decode_png_buffer_safe(f.get_buffer(f.get_length()))
		var k := _apply_decoded_import_image(decoded, false)
		if not k.is_empty():
			loaded = k
	if loaded.is_empty():
		if message != null:
			message.text = "格式不匹配"
		return
	_finalize_imported_layer(loaded)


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


func _apply_reset_choice(which: int) -> void:
	_end_input()
	book.begin()
	match which:
		1:
			var previous := book.snapshot()
			if _is_hero_grooming_only():
				var def_b := Book.new()
				book.tone = def_b.tone
				book.dye = def_b.dye
				book.images["face"] = (def_b.images["face"] as Image).duplicate()
				book.images["skin"] = (def_b.images["skin"] as Image).duplicate()
				book.settings["ratio"] = int(def_b.settings["ratio"])
				for sk: String in P.HAIR_SLOTS:
					book.settings[sk] = int(def_b.settings[sk])
				book.overlays["hair"] = P.blank("hair")
				book.rebuild("hair")
			else:
				book.restore(Book.new().snapshot())
				_keep_owned_layers(previous)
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
	_sync_recipe_from_book()
	actor.refresh()
	_ensure_visible_selection()
	_change_region(false)


# =============================================================================
# Confirm / Cancel
# =============================================================================
func _on_apply(make_copy: bool) -> void:
	if _color_picker != null and _color_picker.is_open:
		_color_picker.close_confirm()
	_end_input()
	var disp := name_input.text.strip_edges() if name_input != null else ""
	if disp.is_empty():
		if message != null:
			message.text = "请先填写名字"
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	_sync_recipe_from_book()
	hide()
	applied.emit(recipe.duplicate(true), disp, make_copy)


func _on_apply_cohab() -> void:
	if _color_picker != null and _color_picker.is_open:
		_color_picker.close_confirm()
	_end_input()
	var disp := name_input.text.strip_edges() if name_input != null else ""
	if disp.is_empty():
		if message != null:
			message.text = "请先填写名字"
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	_sync_recipe_from_book()
	hide()
	applied_cohab.emit(recipe.duplicate(true), disp)


func _on_cancel() -> void:
	_end_input()
	dismiss_picker()
	hide()
	canceled.emit()
