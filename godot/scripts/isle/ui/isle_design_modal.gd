extends Control
class_name IsleDesignModal
## MaiValley Pro Custom Pixel Pattern Studio (Universal All-Clothing Adaptation + Tactile Pixel UX).
## - Works seamlessly with ALL owned garments across ALL 5 wearable slots (上装 / 下装 / 头饰 / 鞋子 / 背饰),
##   rendering real-time 3D voxel shading-preserving projection on a drag-to-spin 6-angle mannequin.
## - Pro pixel studio tools: Bresenham continuous Brush (1x/2x), live-preview Line, Flood Fill,
##   Eyedropper (+ instant RMB), Mirror X with center guide, 16x16 <-> 32x32 toggle, Undo/Redo, Clear,
##   editable pattern name, hover pixel reticle, keyboard shortcuts, and adaptive per-slot UV guides.
## - Strictly zero-overflow and zero-overlap across 1320x828, 660x414, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Limbs = preload("res://scripts/valley_character_limbs.gd")
const VoxelBridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const VoxelBaker = preload("res://scripts/voxel_character/voxel_portrait_baker.gd")
const VoxelPatterns = preload("res://scripts/voxel_character/voxel_patterns.gd")
const McSkinImporter = preload("res://scripts/voxel_character/voxel_mc_skin_importer.gd")
const FittingStage = preload("res://scripts/isle/ui/isle_voxel_fitting_stage.gd")

signal design_saved(design_id: String, kind: String, design_name: String, pixels: PackedInt32Array)
signal design_wear_requested(design_id: String)
signal design_clear_wear_requested(slot_id: String)
signal design_ground_requested(design_id: String)
signal design_flag_requested(design_id: String)
signal closed()

const SLOT_TABS: Array[Dictionary] = [
	{"slot": "outfit", "short": "上", "label": "上装", "icon": "shirt"},
	{"slot": "bottom", "short": "下", "label": "下装", "icon": "pants"},
	{"slot": "hat", "short": "头", "label": "头饰", "icon": "hat"},
	{"slot": "shoes", "short": "鞋", "label": "鞋子", "icon": "shoes"},
	{"slot": "back", "short": "背", "label": "背饰", "icon": "wear_back"},
]

const GARMENT_LABEL_OVERRIDES: Dictionary = {
	"canvas_tee": "自制短衫",
	"canvas_coat": "自制卫衣",
	"canvas_dress": "自制长裙",
	"canvas_cap": "自制便帽",
	"base_daily": "日常打底衫",
	"coat_clover": "四叶开衫",
	"coat_school": "学院开衫",
	"coat_post": "邮差外套",
	"coat_check": "格纹大衣",
	"coat_asya": "翻领大衣",
	"coat_marina": "海洋风衣",
	"tee_stripe": "条纹短衫",
	"hoodie_casual": "连帽卫衣",
	"dress_sundress": "夏日连衣裙",
	"dress_whale": "蓝鲸连衣裙",
	"dress_whale_maid": "蓝鲸女仆装",
	"vest_shirt": "衬衫马甲",
	"top_tank": "清爽背心",
	"top_long_tee": "长袖圆领衫",
	"top_sailor": "水手学院衫",
	"top_puff_blouse": "泡泡袖衬衫",
	"top_trench": "宽松风衣",
	"top_halter": "挂脖露肩衫",
	"dress_starcat": "星夜猫礼服",
	"dress_scholar": "暖阳学者袍",
	"dress_dragon": "白龙圣女裙",
	"dress_lady": "星兰广袖裙",
	"dress_maid": "哥特女仆裙",
	"dress_silver_rose": "霜蔷旗袍裙",
	"top_poncho": "旅人斗篷披肩",
	"dress_overalls": "工装背带长裤",
	"top_scarf_knit": "暖绒围巾毛衣",
	"top_haori": "敞襟和风羽织",
	"top_apron_shirt": "工匠围裙衬衫",
	"top_cropped_jacket": "短款露腰夹克",
	"top_off_shoulder": "一字露肩荷叶衫",
	"top_asymmetric": "斜肩单袖披衫",
	"pants_cargo": "束脚工装哈伦裤",
	"pants_flare": "微喇喇叭长裤",
	"pants_pumpkin": "蓬蓬南瓜短裤",
	"pants_skort": "不对称斜片裙裤",
	"skirt_mermaid": "鱼尾修身长裙",
	"skirt_highlow": "前短后长燕尾裙",
	"wetsuit_stripe": "条纹潜水服",
	"wetsuit_leaf": "树叶潜水服",
	"beret_clover": "四叶贝雷帽",
	"cap_casual": "休闲鸭舌帽",
	"hat_straw": "编织草帽",
	"hat_beanie": "针织毛线帽",
	"band_lace": "蕾丝蝴蝶结",
	"hat_bucket": "垂檐渔夫帽",
	"hat_headphones": "头戴大耳机",
	"hat_aviator": "飞行员护目帽",
	"hat_bunny_floppy": "垂耳兔耳箍",
	"hat_bamboo_cone": "竹编圆锥斗笠",
	"hat_crown": "迷你小皇冠",
	"shoes_boots": "麦麦短靴",
	"shoes_canvas": "帆布鞋",
	"shoes_sandals": "凉鞋",
	"shoes_mid_boots": "中筒骑士靴",
	"shoes_knee_socks": "长袜皮鞋",
	"shoes_geta": "双齿日式木屐",
	"shoes_snow_boots": "厚毛领雪地靴",
	"shoes_slippers": "毛绒室内拖",
	"shoes_lace_sandals": "小腿绑带鞋",
	"back_bow": "后腰蝴蝶结",
	"back_cape": "轻盈短披风",
	"back_backpack": "双肩小书包",
	"back_satchel": "斜挎邮差包",
	"back_windup_key": "人偶大发条",
	"back_guitar": "斜背木吉他",
	"back_bunny_tail": "毛绒小兔尾",
}

const PREVIEW_ANGLE_LABELS: Array[String] = ["正面", "右前", "右侧", "背面", "左侧", "左前"]

var designs: IsleDesignsScript
var closet: Variant = null
var _base_recipe: Dictionary = {}
var is_open: bool = false
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _selected_slot_idx: int = 0
var _selected_design_id: String = ""
var _slot_page: int = 0
var _active_kind: String = "s16"
var _active_name: String = "自制图案"
var _active_pixels: PackedInt32Array = PackedInt32Array()
var _active_color_idx: int = 2
var _tool_mode: String = "brush" # "brush" | "line" | "fill" | "eyedrop"
var _prev_draw_tool: String = "brush"
var _brush_size: int = 1 # 1 or 2
var _mirror_x: bool = false
var _painting: bool = false
var _last_paint_cell: Vector2i = Vector2i(-1, -1)
var _line_start_cell: Vector2i = Vector2i(-1, -1)
var _line_end_cell: Vector2i = Vector2i(-1, -1)
var _hover_cell: Vector2i = Vector2i(-1, -1)
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _status_msg: String = ""

# Universal 5-slot garment selector state
var _active_slot_tab_idx: int = 0
var _garment_choices: Array[Dictionary] = [] # [{id, slot, label}]
var _garment_idx: int = 0
var _preview_pose: int = 1 # Subtle 3/4 turn ("右前") by default so front never looks flat
var _preview_walking: bool = false
var _walk_phase: int = 0
var _walk_accum: float = 0.0
var _mannequin_dragging: bool = false
var _mannequin_drag_start_x: float = 0.0
var _mannequin_drag_start_pose: int = 0
var _mannequin_drag_moved: bool = false

var _canvas_dirty: bool = true
var _canvas_img: Image = null
var _canvas_tex: ImageTexture = null
var _slot_tex_cache: Dictionary = {}
var _mannequin_dirty: bool = true
var _mannequin_live_layer_only: bool = false
var _mannequin_loaded_key: String = ""
var _mannequin_tex: ImageTexture = null
var _mannequin_parts: Dictionary = {}
var _mannequin_book: Variant = null
var _mannequin_recipe: Dictionary = {}
var _fitting_stage: FittingStage = null
var _pending_stage_reaction: String = ""
var _maker: Maker = Maker.new()
var _kstate: M.KeycapState = M.KeycapState.new()
var _name_edit: LineEdit = null

# Layout rectangles
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _name_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _canvas_rect: Rect2 = Rect2()
var _pal_rects: Array[Rect2] = []
var _tool_rects: Dictionary = {}
const TOOL_ICONS := {
	"brush": "paint_brush", "line": "paint_line", "fill": "paint_fill", "eyedrop": "paint_pick",
	"mirror": "paint_mirror", "undo": "undo", "redo": "redo",
}
const TOOL_NAMES := {
	"brush": "画笔", "line": "直线", "fill": "填充", "eyedrop": "取色",
	"mirror": "左右对称", "undo": "撤销", "redo": "重做", "clear": "用当前色铺满画布",
	"size": "笔触大小", "precision": "切换画布尺寸",
}
var _slot_rects: Array[Rect2] = []
var _slot_prev_rect: Rect2 = Rect2()
var _slot_next_rect: Rect2 = Rect2()
var _cat_tab_rects: Array[Rect2] = []
var _mannequin_rect: Rect2 = Rect2()
var _garment_prev_rect: Rect2 = Rect2()
var _garment_next_rect: Rect2 = Rect2()
var _garment_label_rect: Rect2 = Rect2()
var _wear_rect: Rect2 = Rect2()
var _clear_wear_rect: Rect2 = Rect2()
var _ground_rect: Rect2 = Rect2()
var _flag_rect: Rect2 = Rect2()
var _import_mc_rect: Rect2 = Rect2()
var _save_rect: Rect2 = Rect2()
var _file_dlg: Node = null
var _web_png_cb: Variant = null


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(_on_resized)
	if get_window() != null:
		get_window().files_dropped.connect(_on_window_files_dropped)

	_name_edit = LineEdit.new()
	_name_edit.max_length = 14
	_name_edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name_edit.context_menu_enabled = false
	_name_edit.visible = false
	_style_name_edit()
	_name_edit.text_changed.connect(func(new_t: String) -> void:
		var clean := new_t.strip_edges()
		_active_name = clean if not clean.is_empty() else "自制图案"
	)
	_name_edit.text_submitted.connect(func(_t: String) -> void:
		if _name_edit != null:
			_name_edit.release_focus()
	)
	_fitting_stage = FittingStage.new(Color("#EFE8DA"))
	_fitting_stage.visible = false
	_fitting_stage.yaw_changed.connect(func(_deg: float) -> void:
		if is_open:
			queue_redraw()
	)
	add_child(_fitting_stage)
	add_child(_name_edit)
	_name_edit.placeholder_text = "图案名称"
	_rebuild_garment_choices()


func _style_name_edit() -> void:
	if _name_edit == null:
		return
	var f := M.get_body_font()
	if f != null:
		_name_edit.add_theme_font_override("font", f)
	_name_edit.add_theme_font_size_override("font_size", 12)
	_name_edit.add_theme_color_override("font_color", M.COL_INK_DEEP)
	_name_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_name_edit.add_theme_color_override("caret_color", M.COL_HOT)
	_name_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FAF6EB"), 7, 2))
	_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FFFDF7"), 7, 2))
	M.apply_read_only_input_style(_name_edit, 7, 2)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_designs: IsleDesignsScript, p_closet: Variant = null) -> void:
	designs = p_designs
	closet = p_closet
	_rebuild_garment_choices()


func get_wear_slot_id() -> String:
	var idx := clampi(_active_slot_tab_idx, 0, SLOT_TABS.size() - 1)
	return String(SLOT_TABS[idx]["slot"])


func get_wear_garment_id() -> String:
	if _garment_choices.is_empty():
		_rebuild_garment_choices()
	if _garment_choices.is_empty():
		return "canvas_tee"
	var idx := clampi(_garment_idx, 0, _garment_choices.size() - 1)
	return String(_garment_choices[idx]["id"])


func get_wear_garment_label() -> String:
	if _garment_choices.is_empty():
		_rebuild_garment_choices()
	if _garment_choices.is_empty():
		return "自制短衫"
	var idx := clampi(_garment_idx, 0, _garment_choices.size() - 1)
	return String(_garment_choices[idx]["label"])


static func friendly_garment_name(slot_id: String, gid: String) -> String:
	if GARMENT_LABEL_OVERRIDES.has(gid):
		return String(GARMENT_LABEL_OVERRIDES[gid])
	var mid := IsleClosetScript.maker_id_for_garment(gid)
	var vox_idx := -1
	var opt_key := ""
	match slot_id:
		"outfit":
			vox_idx = int(VoxelBridge.OUTFIT_ID_TO_TOP.get(mid, -1))
			opt_key = "top"
		"bottom":
			vox_idx = int(VoxelBridge.BOTTOM_ID_TO_VOXEL.get(mid, -1))
			opt_key = "bottom"
		"hat":
			vox_idx = int(VoxelBridge.HAT_ID_TO_VOXEL.get(mid, -1))
			opt_key = "hat"
		"shoes":
			vox_idx = int(VoxelBridge.SHOES_ID_TO_VOXEL.get(mid, -1))
			opt_key = "shoes"
		"back":
			vox_idx = int(VoxelBridge.BACK_ID_TO_VOXEL.get(mid, -1))
			opt_key = "back"
	if not opt_key.is_empty() and vox_idx >= 0 and VoxelPatterns.OPTIONS.has(opt_key):
		var arr: Array = VoxelPatterns.OPTIONS[opt_key] as Array
		if vox_idx < arr.size():
			var nm := String(arr[vox_idx])
			if not nm.is_empty() and not nm.begins_with("无"):
				return nm
	return gid


func _rebuild_garment_choices(prefer_gid: String = "") -> void:
	var slot_id := get_wear_slot_id()
	var seen: Dictionary = {}
	var ordered_ids: Array[String] = []
	var eq_gid := ""
	if closet != null and closet.get("equipped") is Dictionary:
		eq_gid = String((closet.get("equipped") as Dictionary).get(slot_id, ""))
	var target_pref := prefer_gid if not prefer_gid.is_empty() else eq_gid

	# 1. Currently equipped garment in this slot comes first for immediate try-on!
	if not eq_gid.is_empty() and eq_gid != "shoes_barefoot":
		if IsleClosetScript.slot_for_garment(eq_gid) == slot_id:
			seen[eq_gid] = true
			ordered_ids.append(eq_gid)

	# 2. Blank canvas starters (always available on outfit & hat)
	if slot_id == "outfit":
		for cg in ["canvas_tee", "canvas_coat", "canvas_dress"]:
			if not seen.has(cg):
				seen[cg] = true
				ordered_ids.append(cg)
	elif slot_id == "hat":
		for hg in ["canvas_cap", "beret_clover"]:
			if not seen.has(hg):
				seen[hg] = true
				ordered_ids.append(hg)

	# 3. Every owned garment in this slot from the player's closet (or starter fallback in standalone tests)
	var owned_pool: Array[String] = []
	if closet != null and closet.get("owned") is Dictionary and not (closet.get("owned") as Dictionary).is_empty():
		for ok_v in (closet.get("owned") as Dictionary).keys():
			var gid := String(ok_v)
			if gid == "shoes_barefoot" or seen.has(gid):
				continue
			if IsleClosetScript.slot_for_garment(gid) == slot_id:
				owned_pool.append(gid)
	else:
		for sg in IsleClosetScript.STARTER_GARMENTS:
			if sg == "shoes_barefoot" or seen.has(sg):
				continue
			if IsleClosetScript.slot_for_garment(sg) == slot_id:
				owned_pool.append(sg)
	owned_pool.sort()
	for gid in owned_pool:
		seen[gid] = true
		ordered_ids.append(gid)

	_garment_choices.clear()
	for gid in ordered_ids:
		_garment_choices.append({
			"id": gid,
			"slot": slot_id,
			"label": friendly_garment_name(slot_id, gid),
		})
	if _garment_choices.is_empty():
		_garment_choices.append({"id": "canvas_tee", "slot": "outfit", "label": "自制短衫"})
	_garment_idx = 0
	if not target_pref.is_empty():
		for i in range(_garment_choices.size()):
			if String(_garment_choices[i]["id"]) == target_pref:
				_garment_idx = i
				break


func _slot_has_worn_design(slot_id: String) -> bool:
	if closet == null or not (closet.get("worn_design") is Dictionary):
		return false
	return not String((closet.get("worn_design") as Dictionary).get(slot_id, "")).is_empty()


func open_modal(p_base_recipe: Dictionary = {}) -> void:
	if not p_base_recipe.is_empty():
		_base_recipe = p_base_recipe.duplicate(true)
	if designs != null:
		designs.ensure_presets()
	_active_slot_tab_idx = 0
	_rebuild_garment_choices()
	_slot_page = 0
	_slot_tex_cache.clear()
	_load_slot(0)
	_status_msg = ""
	_tool_mode = "brush"
	_prev_draw_tool = "brush"
	_painting = false
	_last_paint_cell = Vector2i(-1, -1)
	_line_start_cell = Vector2i(-1, -1)
	_line_end_cell = Vector2i(-1, -1)
	_hover_cell = Vector2i(-1, -1)
	_mannequin_dragging = false
	_preview_pose = 1
	_walk_phase = 0
	_walk_accum = 0.0
	_canvas_dirty = true
	_mannequin_dirty = true
	_mannequin_live_layer_only = false
	_mannequin_loaded_key = ""
	_pending_stage_reaction = ""
	_kstate.reset(self)
	is_open = true
	visible = true
	if _fitting_stage != null:
		_fitting_stage.zoom_in = false
		_fitting_stage.set_yaw_immediate(22.0)
		_fitting_stage.set_focus_slot(get_wear_slot_id(), false)
	set_process(false)
	_compute_layout()
	_rebuild_canvas_tex_if_needed()
	_rebuild_mannequin_if_needed()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_painting = false
	_mannequin_dragging = false
	_line_start_cell = Vector2i(-1, -1)
	_slot_tex_cache.clear()
	_mannequin_loaded_key = ""
	if _fitting_stage != null:
		_fitting_stage.visible = false
	if _name_edit != null:
		_name_edit.release_focus()
		_name_edit.visible = false
	set_process(false)
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _process(delta: float) -> void:
	if not is_open or not _preview_walking or not _mannequin_rect.has_area() or DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_walk_accum += delta
	if _walk_accum >= 0.095:
		_walk_accum = fmod(_walk_accum, 0.095)
		_walk_phase = (_walk_phase + 1) % Limbs.POSES
		_update_mannequin_frame()
		queue_redraw()


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [
		_panel_rect, _close_rect, _body_rect, _canvas_rect,
		_ground_rect, _flag_rect, _save_rect,
	]
	var interactive: Array[Rect2] = [
		_close_rect, _canvas_rect,
		_ground_rect, _flag_rect, _save_rect,
	]
	if _import_mc_rect.has_area():
		rects.append(_import_mc_rect)
		interactive.append(_import_mc_rect)
	if _name_rect.has_area():
		rects.append(_name_rect)
		interactive.append(_name_rect)
	if _mannequin_rect.has_area():
		rects.append(_mannequin_rect)
		interactive.append(_mannequin_rect)
	for cr in _cat_tab_rects:
		rects.append(cr)
		interactive.append(cr)
	if _garment_prev_rect.has_area():
		rects.append(_garment_prev_rect)
		interactive.append(_garment_prev_rect)
	if _garment_next_rect.has_area():
		rects.append(_garment_next_rect)
		interactive.append(_garment_next_rect)
	if _slot_prev_rect.has_area():
		rects.append(_slot_prev_rect)
		interactive.append(_slot_prev_rect)
	if _slot_next_rect.has_area():
		rects.append(_slot_next_rect)
		interactive.append(_slot_next_rect)
	for pr in _pal_rects:
		rects.append(pr)
		interactive.append(pr)
	for tr_v in _tool_rects.values():
		var tr := tr_v as Rect2
		rects.append(tr)
		interactive.append(tr)
	for sr in _slot_rects:
		rects.append(sr)
		interactive.append(sr)
	var overflow := 0
	for r in rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var internal_overlaps := 0
	for i in range(interactive.size()):
		for j in range(i + 1, interactive.size()):
			if interactive[i].grow(-0.5).intersects(interactive[j].grow(-0.5)):
				internal_overlaps += 1
	return {
		"compact": _is_compact,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"panel_rect": _panel_rect,
	}


func _current_slot_id() -> String:
	if not _selected_design_id.is_empty():
		return _selected_design_id
	if designs != null and _selected_slot_idx < designs.slots.size():
		return String(designs.slots[_selected_slot_idx].get("id", "des_slot_%d" % _selected_slot_idx))
	return "des_custom_%d" % _selected_slot_idx


func _sync_selected_slot_index_after_save(saved_id: String) -> void:
	if designs == null or saved_id.is_empty():
		return
	for i in range(designs.slots.size()):
		if String(designs.slots[i].get("id", "")) == saved_id:
			_selected_slot_idx = i
			_selected_design_id = saved_id
			_slot_page = i / 8
			return


func _max_slot_count() -> int:
	return IsleDesignsScript.MAX_S16_SLOTS + IsleDesignsScript.MAX_P32_SLOTS


func _total_slot_pages() -> int:
	var used := designs.slots.size() if designs != null else 0
	var shown := mini(_max_slot_count(), maxi(8, ((used / 8) + 2) * 8))
	return maxi(1, int(ceil(float(shown) / 8.0)))


func _load_slot(idx: int) -> void:
	_selected_slot_idx = clampi(idx, 0, _max_slot_count() - 1)
	_slot_page = _selected_slot_idx / 8
	_undo_stack.clear()
	_redo_stack.clear()
	if designs != null and _selected_slot_idx < designs.slots.size():
		var sl := designs.slots[_selected_slot_idx]
		_selected_design_id = String(sl.get("id", "des_slot_%d" % _selected_slot_idx))
		_active_kind = String(sl.get("kind", "s16"))
		_active_name = String(sl.get("name", "自制图案"))
		var dim := 32 if _active_kind == "p32" else 16
		_active_pixels = IsleDesignsScript.hex_to_px_arr(String(sl.get("px", "")), dim)
	else:
		_selected_design_id = "des_custom_%d" % _selected_slot_idx
		_active_kind = "s16"
		_active_name = "新图案 %d" % (_selected_slot_idx + 1)
		_active_pixels = PackedInt32Array()
		_active_pixels.resize(256)
		_active_pixels.fill(0)
	if _name_edit != null and _name_edit.text != _active_name:
		_name_edit.text = _active_name
	_canvas_dirty = true
	_mannequin_dirty = true
	_mannequin_live_layer_only = true


func _rebuild_canvas_tex_if_needed() -> void:
	if not _canvas_dirty and _canvas_tex != null:
		return
	_canvas_dirty = false
	var dim := 32 if _active_kind == "p32" else 16
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var need_new := (_canvas_img == null or _canvas_img.get_width() != dim or _canvas_img.get_height() != dim)
	if need_new:
		_canvas_img = Image.create_empty(dim, dim, false, Image.FORMAT_RGBA8)
	for y in range(dim):
		for x in range(dim):
			var ii := y * dim + x
			var ci := clampi(int(_active_pixels[ii]) if ii < _active_pixels.size() else 0, 0, 15)
			_canvas_img.set_pixel(x, y, Color(pal[ci]))
	if need_new or _canvas_tex == null:
		_canvas_tex = ImageTexture.create_from_image(_canvas_img)
	else:
		_canvas_tex.update(_canvas_img)


func _get_slot_thumb_tex(sl: Dictionary) -> ImageTexture:
	var key := "%s:%d:%s" % [String(sl.get("id", "")), int(sl.get("rev", 1)), String(sl.get("kind", "s16"))]
	if _slot_tex_cache.has(key):
		return _slot_tex_cache[key] as ImageTexture
	var s_dim := 32 if String(sl.get("kind", "s16")) == "p32" else 16
	var s_px := IsleDesignsScript.hex_to_px_arr(String(sl.get("px", "")), s_dim)
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var img := Image.create_empty(s_dim, s_dim, false, Image.FORMAT_RGBA8)
	for y in range(s_dim):
		for x in range(s_dim):
			var ci := clampi(int(s_px[y * s_dim + x]), 0, 15)
			img.set_pixel(x, y, Color(pal[ci]))
	var tex := ImageTexture.create_from_image(img)
	_slot_tex_cache[key] = tex
	return tex


func _push_undo() -> void:
	_undo_stack.append({"kind": _active_kind, "pixels": _active_pixels.duplicate()})
	if _undo_stack.size() > 32:
		_undo_stack.pop_front()
	_redo_stack.clear()


func _do_undo() -> void:
	if _undo_stack.is_empty():
		return
	_redo_stack.append({"kind": _active_kind, "pixels": _active_pixels.duplicate()})
	var prev := _undo_stack.pop_back() as Dictionary
	_active_kind = String(prev["kind"])
	_active_pixels = prev["pixels"] as PackedInt32Array
	_canvas_dirty = true
	_mannequin_dirty = true
	_mannequin_live_layer_only = true
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _do_redo() -> void:
	if _redo_stack.is_empty():
		return
	_undo_stack.append({"kind": _active_kind, "pixels": _active_pixels.duplicate()})
	var nxt := _redo_stack.pop_back() as Dictionary
	_active_kind = String(nxt["kind"])
	_active_pixels = nxt["pixels"] as PackedInt32Array
	_canvas_dirty = true
	_mannequin_dirty = true
	_mannequin_live_layer_only = true
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _rebuild_mannequin_if_needed() -> void:
	var is_headless := (DisplayServer.get_name() == "headless")
	if not _mannequin_dirty and ((not is_headless and _fitting_stage != null) or _mannequin_tex != null):
		return
	_mannequin_dirty = false
	var dim := 32 if _active_kind == "p32" else 16
	if _active_pixels.size() < dim * dim:
		return
	var hex_s := IsleDesignsScript._px_arr_to_hex(_active_pixels, dim)
	var slot_k := get_wear_slot_id()
	var gid := get_wear_garment_id()
	var load_key := "%s|%s" % [slot_k, gid]

	# 60x fast-path: update ONLY the single painted layer ImageTexture in-place (0 mesh rebuilds, 0 PaintBook allocs!)
	if not is_headless and _fitting_stage != null and _mannequin_live_layer_only and _mannequin_loaded_key == load_key and _pending_stage_reaction.is_empty():
		var is_split := (slot_k == "outfit") and IsleClosetScript.is_full_dress(gid)
		if _fitting_stage.update_live_ugc_layer(slot_k, {"kind": _active_kind, "px": hex_s}, IsleTownHallScript.FLAG_PALETTE_HEX, is_split):
			_mannequin_live_layer_only = false
			return
	_mannequin_live_layer_only = false

	var mid := IsleClosetScript.maker_id_for_garment(gid)
	var r: Dictionary
	if closet != null and closet.has_method("apply_to_recipe"):
		r = closet.call("apply_to_recipe", _base_recipe, designs) as Dictionary
	else:
		r = _base_recipe.duplicate(true) if not _base_recipe.is_empty() else Maker.new_recipe()
	r = Maker.read_recipe(r)
	if r.is_empty():
		r = Maker.new_recipe()

	var arr: Array = Wardrobe.SLOTS.get(slot_k, []) as Array
	var lookup := "" if ((slot_k == "outfit" and mid == "base_daily") or (slot_k == "shoes" and mid == "shoes_boots")) else mid
	var w_idx := arr.find(lookup)
	if w_idx >= 0:
		r[slot_k] = w_idx
	if slot_k == "outfit" and IsleClosetScript.is_full_dress(gid):
		var b_arr: Array = Wardrobe.SLOTS.get("bottom", []) as Array
		var empty_bi := b_arr.find("")
		if empty_bi >= 0:
			r["bottom"] = empty_bi

	var rendered_item_id := Wardrobe.item(r, slot_k)
	if rendered_item_id.is_empty():
		rendered_item_id = mid
	var styles: Dictionary = (r.get("styles", {}) as Dictionary).duplicate(true)
	var cur_st: Dictionary = (styles.get(rendered_item_id, {}) as Dictionary).duplicate(true)
	cur_st["ugc"] = {"kind": _active_kind, "px": hex_s}
	cur_st.erase("pixels")
	styles[rendered_item_id] = cur_st
	r["styles"] = styles

	var pose_idx := clampi(_preview_pose, 0, 5)
	_mannequin_parts.clear()
	_mannequin_recipe = r
	_mannequin_loaded_key = load_key
	var react := _pending_stage_reaction
	_pending_stage_reaction = ""
	if _fitting_stage != null:
		_fitting_stage.apply_preview_recipe(r, react)
	if is_headless or _fitting_stage == null:
		_mannequin_book = VoxelBridge.book_from_recipe(r)
		_update_mannequin_frame(r, pose_idx)
	if _file_dlg != null and not is_open and _file_dlg.visible:
		_file_dlg.hide()


func _update_mannequin_frame(fallback_recipe: Dictionary = {}, p_pose: int = -1) -> void:
	var pose_idx := clampi(p_pose if p_pose >= 0 else _preview_pose, 0, 5)
	var walk_swing := sin(float(_walk_phase) / float(maxi(1, Limbs.POSES)) * TAU) if _preview_walking else 0.0
	var im: Image = null
	if _mannequin_book != null:
		im = VoxelBaker.render_book_pose(_mannequin_book, pose_idx, false, Vector2i(VoxelBaker.PORTRAIT_W, VoxelBaker.PORTRAIT_H), walk_swing)
	elif not _mannequin_recipe.is_empty():
		im = VoxelBaker.render_recipe_pose(_mannequin_recipe, pose_idx, false, "", walk_swing)
	elif not fallback_recipe.is_empty():
		im = VoxelBaker.render_recipe_pose(fallback_recipe, pose_idx, false, "", walk_swing)
	if im != null and not im.is_empty():
		_mannequin_tex = ImageTexture.create_from_image(im)


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier != M.TIER_DESKTOP)
	var is_tiny := (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 860.0 and vs.y >= 540.0)
	var pw: float = minf(vs.x - 12.0, 528.0 if is_tiny else (636.0 if _tier == M.TIER_WIDE_SHORT else (884.0 if is_large else 644.0)))
	var ph: float = minf(vs.y - 12.0, 348.0 if is_tiny else (348.0 if _tier == M.TIER_WIDE_SHORT else (548.0 if is_large else 400.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 6.0 if is_tiny else (14.0 if is_large else 8.0)
	var hdr_h := 22.0 if _tier != M.TIER_DESKTOP else (30.0 if is_large else 24.0)
	var close_w := 26.0 if _tier != M.TIER_DESKTOP else (32.0 if is_large else 26.0)
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h)

	# Header editable pattern name box cleanly placed between title and precision badge
	var dim_lbl := "32×32" if _active_kind == "p32" else "16×16"
	var dim_w := maxf(80.0, M.measure_text_px(dim_lbl, 12) + 46.0)
	var badge_x := _close_rect.position.x - dim_w - 6.0
	var title_end_x := px + pad + 28.0 + M.measure_text_px("图案工坊", 12) + 12.0
	var name_avail := badge_x - title_end_x - 8.0
	if name_avail >= 76.0:
		var nw := minf(name_avail, 210.0 if is_large else 156.0)
		_name_rect = Rect2(roundf(title_end_x), roundf(py + pad + 1.0), roundf(nw), hdr_h - 2.0)
	else:
		_name_rect = Rect2()
	if _name_edit != null:
		_name_edit.visible = is_open and _name_rect.has_area()
		if _name_rect.has_area():
			_name_edit.position = _name_rect.position
			_name_edit.size = _name_rect.size

	var foot_h := 24.0 if is_tiny else (32.0 if is_large else 26.0)
	var body_gap := 4.0 if is_tiny else (8.0 if is_large else 6.0)
	var body_y := py + pad + hdr_h + body_gap
	var body_h := (py + ph - pad - foot_h - body_gap) - body_y
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	# Left pane: exact-integer canvas (320 / 224 / 192 — all divisible by BOTH 16 & 32!)
	var left_w := 198.0 if is_tiny else (202.0 if _tier == M.TIER_WIDE_SHORT else (340.0 if is_large else 232.0))
	var c_sz := 192.0 if _tier != M.TIER_DESKTOP else (320.0 if is_large else 224.0)
	_canvas_rect = Rect2(
		_body_rect.position.x + floorf((left_w - c_sz) * 0.5),
		body_y + floorf((body_h - c_sz) * 0.5),
		c_sz,
		c_sz
	)

	var col_gap := 6.0 if is_tiny else (12.0 if is_large else 8.0)
	var right_x := _body_rect.position.x + left_w + col_gap
	var right_end := _body_rect.end.x - (4.0 if is_tiny else (10.0 if is_large else 6.0))
	var right_w := right_end - right_x

	var man_gap := 5.0 if is_tiny else (10.0 if is_large else 6.0)
	var man_w := 112.0 if is_tiny else (136.0 if _tier == M.TIER_WIDE_SHORT else (208.0 if is_large else 136.0))
	var ctrl_w := right_w - man_w - man_gap
	if ctrl_w < 176.0:
		man_w = maxf(92.0, right_w - 176.0 - man_gap)
		ctrl_w = right_w - man_w - man_gap

	# 8x2 Warm Zero-Black Palette
	_pal_rects.clear()
	var pal_g := 2.0 if is_tiny else (5.0 if is_large else 3.0)
	var pal_w := floorf((ctrl_w - 7.0 * pal_g) / 8.0)
	var pal_h := 15.0 if is_tiny else (26.0 if is_large else 18.0)
	var pal_y0 := body_y + (6.0 if is_tiny else (12.0 if is_large else 8.0))
	for pi in range(16):
		var col := pi % 8
		var row := pi / 8
		_pal_rects.append(Rect2(right_x + float(col) * (pal_w + pal_g), pal_y0 + float(row) * (pal_h + pal_g), pal_w, pal_h))

	# Tool Row 1 (4 primary draw tools): Brush, Line, Fill, Eyedropper
	_tool_rects.clear()
	var t1_y := pal_y0 + (pal_h + pal_g) * 2.0 + (4.0 if is_tiny else (10.0 if is_large else 6.0))
	var t1_g := 3.0 if is_tiny else (5.0 if is_large else 4.0)
	var tools1 := ["brush", "line", "fill", "eyedrop"]
	var tools2 := ["size", "mirror", "precision", "undo", "redo", "clear"]
	var th := 20.0 if is_tiny else (26.0 if is_large else 22.0)
	var t2_g := 2.0 if is_tiny else (4.0 if is_large else 3.0)
	# Move Clear to the footer when its two-character label would crowd the tool row.
	var clear_in_footer := (ctrl_w - 5.0 * t2_g) / 6.0 < 38.0
	if clear_in_footer:
		tools2.pop_back()
	var t2_y := t1_y + th + (3.0 if is_tiny else (6.0 if is_large else 4.0))
	_layout_key_row(tools1, right_x, t1_y, ctrl_w, th, t1_g)
	# Tool Row 2 (modifiers/actions): [1x/2x Size], Mirror X, 16/32, Undo, Redo, Clear
	_layout_key_row(tools2, right_x, t2_y, ctrl_w, th, t2_g)

	# 4x2 Pattern Slot Deck + Page Strip
	_slot_rects.clear()
	var sy := t2_y + th + (4.0 if is_tiny else (10.0 if is_large else 6.0))
	var sg := 3.0 if not is_large else 6.0
	var sw := floorf((ctrl_w - 3.0 * sg) / 4.0)
	var pag_h := 18.0 if is_tiny else (24.0 if is_large else 20.0)
	var pag_gap := 4.0 if is_tiny else (6.0 if is_large else 5.0)
	var bot_pad := 6.0 if is_tiny else (10.0 if is_large else 8.0)
	var deck_avail_h := (_body_rect.end.y - bot_pad - pag_h - pag_gap) - sy
	var sh := clampf(floorf((deck_avail_h - sg) * 0.5), 20.0, 82.0 if is_large else 62.0)
	for si in range(8):
		var sc := si % 4
		var sr := si / 4
		_slot_rects.append(Rect2(right_x + float(sc) * (sw + sg), sy + float(sr) * (sh + sg), sw, sh))

	var pag_y := sy + sh * 2.0 + sg + pag_gap
	var pb_w := 28.0 if is_tiny else (38.0 if is_large else 32.0)
	_slot_prev_rect = Rect2(right_x, pag_y, pb_w, pag_h)
	_slot_next_rect = Rect2(right_x + ctrl_w - pb_w, pag_y, pb_w, pag_h)

	# Right Column: 5 Slot Tabs + Live Drag-to-Spin 3D Mannequin + Garment Selector Bar
	var man_x := right_x + ctrl_w + man_gap
	var man_bot := pag_y + pag_h
	_cat_tab_rects.clear()
	var tab_h := 20.0 if is_tiny else (24.0 if is_large else 22.0)
	var tab_g := 1.0 if is_tiny else (3.0 if is_large else 2.0)
	var tab_w := floorf((man_w - float(SLOT_TABS.size() - 1) * tab_g) / float(SLOT_TABS.size()))
	for ci in range(SLOT_TABS.size()):
		var tx := man_x + float(ci) * (tab_w + tab_g)
		var tw_c := (man_x + man_w - tx) if ci == SLOT_TABS.size() - 1 else tab_w
		_cat_tab_rects.append(Rect2(tx, pal_y0, tw_c, tab_h))

	var gbar_h := 20.0 if is_tiny else (26.0 if is_large else 22.0)
	var gbar_y := man_bot - gbar_h
	# Tiny tier: slimmer chevrons leave room for a full 4-glyph outfit name (e.g. 学院开衫) instead of 学院..
	var gbtn_w := 16.0 if is_tiny else (26.0 if is_large else 22.0)
	_garment_prev_rect = Rect2(man_x, gbar_y, gbtn_w, gbar_h)
	_garment_next_rect = Rect2(man_x + man_w - gbtn_w, gbar_y, gbtn_w, gbar_h)
	_garment_label_rect = Rect2(_garment_prev_rect.end.x + 2.0, gbar_y, maxf(24.0, _garment_next_rect.position.x - _garment_prev_rect.end.x - 4.0), gbar_h)

	var m_top := pal_y0 + tab_h + (4.0 if is_tiny else 6.0)
	var m_h := (gbar_y - (4.0 if is_tiny else 6.0)) - m_top
	if man_w >= 80.0 and m_h >= 64.0:
		_mannequin_rect = Rect2(man_x, m_top, man_w, m_h)
	else:
		_mannequin_rect = Rect2()
	if _fitting_stage != null:
		_fitting_stage.visible = is_open and _mannequin_rect.has_area()
		if _mannequin_rect.has_area():
			_fitting_stage.position = _mannequin_rect.position
			_fitting_stage.size = _mannequin_rect.size

	# Bottom Footer: Pure Pattern Studio Actions (铺地面 + 设旗帜 + 状态提示 + 保存图案)
	var fy := py + ph - pad - foot_h
	var ag := 5.0 if is_tiny else (8.0 if is_large else 6.0)
	var gnd_w := 68.0 if is_tiny else (96.0 if is_large else 76.0)
	var flg_w := 68.0 if is_tiny else (96.0 if is_large else 76.0)
	_wear_rect = Rect2()
	_clear_wear_rect = Rect2()
	_ground_rect = Rect2(px + pad, fy, gnd_w, foot_h)
	_flag_rect = Rect2(_ground_rect.end.x + ag, fy, flg_w, foot_h)
	if clear_in_footer:
		_tool_rects["clear"] = Rect2(_flag_rect.end.x + ag, fy, 52.0, foot_h)
	var save_w := 92.0 if is_tiny else (132.0 if is_large else 108.0)
	_save_rect = Rect2(px + pw - pad - save_w, fy, save_w, foot_h)
	var after_left_x := ((_tool_rects["clear"] as Rect2).end.x if clear_in_footer else _flag_rect.end.x) + ag
	var imp_w := 56.0 if is_tiny else (96.0 if is_large else 78.0)
	if _save_rect.position.x - after_left_x - ag >= imp_w:
		_import_mc_rect = Rect2(after_left_x, fy, imp_w, foot_h)
	else:
		_import_mc_rect = Rect2()


func _layout_key_row(keys: Array, x0: float, y: float, row_w: float, h: float, gap: float) -> void:
	var step := (row_w + gap) / float(keys.size())
	for i in keys.size():
		var left := roundf(float(i) * step)
		var right := roundf(float(i + 1) * step) - gap
		_tool_rects[keys[i]] = Rect2(x0 + left, y, right - left, h)


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
		"ground": _ground_rect,
		"flag": _flag_rect,
		"save": _save_rect,
		"slot_prev": _slot_prev_rect,
		"slot_next": _slot_next_rect,
		"garment_prev": _garment_prev_rect,
		"garment_next": _garment_next_rect,
	}
	for pi in range(_pal_rects.size()):
		hits["pal_%d" % pi] = _pal_rects[pi]
	for tk in _tool_rects.keys():
		hits["tool_%s" % String(tk)] = _tool_rects[tk] as Rect2
	for si in range(_slot_rects.size()):
		if _slot_page * 8 + si < _max_slot_count():
			hits["slot_%d" % si] = _slot_rects[si]
	for ci in range(_cat_tab_rects.size()):
		hits["cat_%d" % ci] = _cat_tab_rects[ci]
	if _mannequin_rect.has_area():
		hits["mannequin"] = _mannequin_rect
	if _import_mc_rect.has_area():
		hits["import_mc"] = _import_mc_rect
	return hits


func _point_to_cell(mp: Vector2) -> Vector2i:
	if not _canvas_rect.has_point(mp):
		return Vector2i(-1, -1)
	var dim := 32 if _active_kind == "p32" else 16
	var cell_px := _canvas_rect.size.x / float(dim)
	var cx := clampi(int((mp.x - _canvas_rect.position.x) / cell_px), 0, dim - 1)
	var cy := clampi(int((mp.y - _canvas_rect.position.y) / cell_px), 0, dim - 1)
	return Vector2i(cx, cy)


func _stamp_brush_cell(cx: int, cy: int) -> bool:
	var dim := 32 if _active_kind == "p32" else 16
	var changed := false
	for oy in range(_brush_size):
		for ox in range(_brush_size):
			var px := cx + ox
			var py := cy + oy
			if px < 0 or py < 0 or px >= dim or py >= dim:
				continue
			var ii := py * dim + px
			if _active_pixels[ii] != _active_color_idx:
				_active_pixels[ii] = _active_color_idx
				changed = true
			if _mirror_x:
				var mx := dim - 1 - px
				var mi := py * dim + mx
				if _active_pixels[mi] != _active_color_idx:
					_active_pixels[mi] = _active_color_idx
					changed = true
	return changed


func _bresenham_cells(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var pts: Array[Vector2i] = []
	var x0 := a.x
	var y0 := a.y
	var x1 := b.x
	var y1 := b.y
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	while true:
		pts.append(Vector2i(x0, y0))
		if x0 == x1 and y0 == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
	return pts


func _flood_fill_at(cx: int, cy: int) -> void:
	var dim := 32 if _active_kind == "p32" else 16
	var idx := cy * dim + cx
	if idx < 0 or idx >= _active_pixels.size():
		return
	var orig := int(_active_pixels[idx])
	if orig == _active_color_idx:
		return
	var q: Array[Vector2i] = [Vector2i(cx, cy)]
	var head := 0
	while head < q.size():
		var cur := q[head]; head += 1
		var ci := cur.y * dim + cur.x
		if int(_active_pixels[ci]) != orig:
			continue
		_active_pixels[ci] = _active_color_idx
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = cur.x + d.x
			var ny: int = cur.y + d.y
			if nx >= 0 and ny >= 0 and nx < dim and ny < dim and int(_active_pixels[ny * dim + nx]) == orig:
				q.append(Vector2i(nx, ny))


func _paint_at(mp: Vector2, is_eyedrop: bool = false, is_initial_press: bool = false) -> void:
	var cell := _point_to_cell(mp)
	if cell.x < 0:
		return
	var dim := 32 if _active_kind == "p32" else 16
	var idx := cell.y * dim + cell.x
	if idx < 0 or idx >= _active_pixels.size():
		return
	if is_eyedrop or _tool_mode == "eyedrop":
		_active_color_idx = clampi(int(_active_pixels[idx]), 0, 15)
		if _tool_mode == "eyedrop":
			_tool_mode = _prev_draw_tool
		ValleyPocketUiTheme.play_sfx("press", self)
		queue_redraw()
		return
	if _tool_mode == "fill":
		_flood_fill_at(cell.x, cell.y)
		if _mirror_x:
			_flood_fill_at(dim - 1 - cell.x, cell.y)
	elif _tool_mode == "line":
		if is_initial_press:
			_line_start_cell = cell
			_line_end_cell = cell
		elif cell != _line_end_cell:
			_line_end_cell = cell
		else:
			return
		queue_redraw()
		return
	else:
		# Early-exit on MouseMotion when pointer stays inside the same pixel cell!
		if not is_initial_press and cell == _last_paint_cell:
			return
		var changed := false
		if is_initial_press or _last_paint_cell.x < 0:
			changed = _stamp_brush_cell(cell.x, cell.y)
		else:
			for pt in _bresenham_cells(_last_paint_cell, cell):
				if _stamp_brush_cell(pt.x, pt.y):
					changed = true
		_last_paint_cell = cell
		if not changed:
			return
	_canvas_dirty = true
	_mannequin_dirty = true
	_mannequin_live_layer_only = true
	queue_redraw()


func _commit_line_tool() -> void:
	if _line_start_cell.x < 0 or _line_end_cell.x < 0:
		_line_start_cell = Vector2i(-1, -1)
		_line_end_cell = Vector2i(-1, -1)
		return
	_push_undo()
	for pt in _bresenham_cells(_line_start_cell, _line_end_cell):
		_stamp_brush_cell(pt.x, pt.y)
	_line_start_cell = Vector2i(-1, -1)
	_line_end_cell = Vector2i(-1, -1)
	_canvas_dirty = true
	_mannequin_dirty = true
	_mannequin_live_layer_only = true
	queue_redraw()


func _select_category_tab(ci: int) -> void:
	var prev_slot := get_wear_slot_id()
	_active_slot_tab_idx = clampi(ci, 0, SLOT_TABS.size() - 1)
	var new_slot := get_wear_slot_id()
	_rebuild_garment_choices()
	# Thoughtful UX: switching to Back auto-turns 3D fitting stage to rear view; leaving Back turns back to front!
	if new_slot == "back" and prev_slot != "back":
		_preview_pose = 3
	elif prev_slot == "back" and new_slot != "back" and _preview_pose == 3:
		_preview_pose = 1
	if _fitting_stage != null:
		_fitting_stage.set_focus_slot(new_slot, true)
	_pending_stage_reaction = new_slot
	_mannequin_dirty = true
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var ek := event as InputEventKey
		var editing_name := _name_edit != null and _name_edit.has_focus()
		if ek.keycode == KEY_ESCAPE:
			if editing_name:
				_name_edit.release_focus()
			else:
				close_modal()
			get_viewport().set_input_as_handled()
			return
		if editing_name:
			return
		var mod := ek.ctrl_pressed or ek.meta_pressed
		if mod and ek.keycode == KEY_Z:
			if ek.shift_pressed:
				_do_redo()
			else:
				_do_undo()
			get_viewport().set_input_as_handled()
			return
		if mod and ek.keycode == KEY_Y:
			_do_redo()
			get_viewport().set_input_as_handled()
			return
		if not mod:
			match ek.keycode:
				KEY_B:
					_tool_mode = "brush"; _prev_draw_tool = "brush"; queue_redraw(); get_viewport().set_input_as_handled(); return
				KEY_L:
					_tool_mode = "line"; _prev_draw_tool = "line"; queue_redraw(); get_viewport().set_input_as_handled(); return
				KEY_G:
					_tool_mode = "fill"; _prev_draw_tool = "fill"; queue_redraw(); get_viewport().set_input_as_handled(); return
				KEY_I:
					_tool_mode = "eyedrop"; queue_redraw(); get_viewport().set_input_as_handled(); return
				KEY_M:
					_mirror_x = not _mirror_x; queue_redraw(); get_viewport().set_input_as_handled(); return
				KEY_BRACKETLEFT:
					_brush_size = 1; queue_redraw(); get_viewport().set_input_as_handled(); return
				KEY_BRACKETRIGHT:
					_brush_size = 2; queue_redraw(); get_viewport().set_input_as_handled(); return


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if (_painting or _mannequin_dragging) and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			if _painting and _tool_mode == "line" and _line_start_cell.x >= 0:
				_commit_line_tool()
			_painting = false
			_last_paint_cell = Vector2i(-1, -1)
			_mannequin_dragging = false
			_mannequin_drag_moved = false
			return
		if _mannequin_dragging:
			var dx := mm.position.x - _mannequin_drag_start_x
			if absf(dx) >= 12.0:
				_mannequin_drag_moved = true
				var step := int(round(dx / 28.0))
				var next_pose := posmod(_mannequin_drag_start_pose - step, PREVIEW_ANGLE_LABELS.size())
				if next_pose != _preview_pose:
					_preview_pose = next_pose
					_update_mannequin_frame()
					queue_redraw()
			accept_event(); return
		var next_h := _point_to_cell(mm.position)
		if next_h != _hover_cell:
			_hover_cell = next_h
			queue_redraw()
		if _painting:
			_paint_at(mm.position, false, false)
			accept_event()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if _painting and _tool_mode == "line" and _line_start_cell.x >= 0:
					_commit_line_tool()
				_painting = false
				_last_paint_cell = Vector2i(-1, -1)
				if _mannequin_dragging:
					var was_drag := _mannequin_drag_moved
					_mannequin_dragging = false
					_mannequin_drag_moved = false
					if not was_drag and _mannequin_rect.has_area() and _mannequin_rect.has_point(mb.position):
						var footer_split_y := _mannequin_rect.end.y - 24.0
						if mb.position.y >= footer_split_y:
							var dir_step := -1 if mb.position.x < _mannequin_rect.get_center().x else 1
							_preview_pose = posmod(_preview_pose + dir_step, PREVIEW_ANGLE_LABELS.size())
							_update_mannequin_frame()
						else:
							_preview_walking = not _preview_walking
							set_process(_preview_walking and DisplayServer.get_name() != "headless")
							_update_mannequin_frame()
						ValleyPocketUiTheme.play_sfx("tab", self)
						queue_redraw()
			return
		var mp := mb.position
		if _name_edit != null and _name_edit.has_focus() and not _name_rect.has_point(mp):
			_name_edit.release_focus()
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if not _painting and _total_slot_pages() > 1:
				var next_sp := clampi(_slot_page + (-1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1), 0, _total_slot_pages() - 1)
				if next_sp != _slot_page:
					_slot_page = next_sp
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _canvas_rect.has_point(mp):
				_paint_at(mp, true, true)
			elif not _panel_rect.has_point(mp):
				close_modal()
			accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		if _canvas_rect.has_point(mp):
			if _tool_mode != "eyedrop" and _tool_mode != "line":
				_push_undo()
			_painting = (_tool_mode in ["brush", "line"])
			_last_paint_cell = Vector2i(-1, -1)
			_paint_at(mp, false, true)
			accept_event(); return
		# 5 Wearable Category Tabs
		for ci in range(_cat_tab_rects.size()):
			if _cat_tab_rects[ci].has_point(mp):
				_select_category_tab(ci)
				accept_event(); return
		# Garment Picker < / >
		if _garment_prev_rect.has_point(mp) and _garment_choices.size() > 1:
			_garment_idx = posmod(_garment_idx - 1, _garment_choices.size())
			_pending_stage_reaction = get_wear_slot_id()
			_mannequin_dirty = true
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if _garment_next_rect.has_point(mp) and _garment_choices.size() > 1:
			_garment_idx = posmod(_garment_idx + 1, _garment_choices.size())
			_pending_stage_reaction = get_wear_slot_id()
			_mannequin_dirty = true
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		# Drag-to-spin 3D Mannequin
		if _mannequin_rect.has_area() and _mannequin_rect.has_point(mp):
			_mannequin_dragging = true
			_mannequin_drag_start_x = mp.x
			_mannequin_drag_start_pose = _preview_pose
			_mannequin_drag_moved = false
			accept_event(); return
		# 16-Color Palette
		for pi in range(_pal_rects.size()):
			if _pal_rects[pi].has_point(mp):
				_active_color_idx = pi
				if _tool_mode == "eyedrop":
					_tool_mode = _prev_draw_tool
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw(); accept_event(); return
		# Tool Row 1
		if (_tool_rects.get("brush", Rect2()) as Rect2).has_point(mp):
			_tool_mode = "brush"; _prev_draw_tool = "brush"; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		if (_tool_rects.get("line", Rect2()) as Rect2).has_point(mp):
			_tool_mode = "line"; _prev_draw_tool = "line"; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		if (_tool_rects.get("fill", Rect2()) as Rect2).has_point(mp):
			_tool_mode = "fill"; _prev_draw_tool = "fill"; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		if (_tool_rects.get("eyedrop", Rect2()) as Rect2).has_point(mp):
			_tool_mode = "eyedrop"; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		# Tool Row 2
		if (_tool_rects.get("size", Rect2()) as Rect2).has_point(mp):
			_brush_size = 2 if _brush_size == 1 else 1
			ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		if (_tool_rects.get("mirror", Rect2()) as Rect2).has_point(mp):
			_mirror_x = not _mirror_x; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		if (_tool_rects.get("precision", Rect2()) as Rect2).has_point(mp):
			_push_undo()
			if _active_kind == "s16":
				_active_kind = "p32"
				_active_pixels = IsleDesignsScript.upscale_16_to_32(_active_pixels)
			else:
				_active_kind = "s16"
				_active_pixels = IsleDesignsScript.downsample_32_to_16(_active_pixels)
			_canvas_dirty = true
			_mannequin_dirty = true
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if (_tool_rects.get("undo", Rect2()) as Rect2).has_point(mp):
			_do_undo(); accept_event(); return
		if (_tool_rects.get("redo", Rect2()) as Rect2).has_point(mp):
			_do_redo(); accept_event(); return
		if (_tool_rects.get("clear", Rect2()) as Rect2).has_point(mp):
			_push_undo()
			_active_pixels.fill(_active_color_idx)
			_canvas_dirty = true
			_mannequin_dirty = true
			_mannequin_live_layer_only = true
			ValleyPocketUiTheme.play_sfx("tab", self)
			set_status("已用当前色填充画布")
			queue_redraw(); accept_event(); return
		# Slot Deck Pagination & Selection
		if _slot_prev_rect.has_point(mp):
			if _slot_page > 0:
				_slot_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event(); return
		if _slot_next_rect.has_point(mp):
			if _slot_page < _total_slot_pages() - 1:
				_slot_page += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event(); return
		for si in range(_slot_rects.size()):
			if _slot_rects[si].has_point(mp):
				var global_si := _slot_page * 8 + si
				if global_si < _max_slot_count():
					_load_slot(global_si)
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
		# Footer Actions
		if _save_rect.has_point(mp):
			_slot_tex_cache.clear()
			var sid_s := _current_slot_id()
			design_saved.emit(sid_s, _active_kind, _active_name, _active_pixels.duplicate())
			var saved_ok := (designs == null) or not designs.get_slot_by_id(sid_s).is_empty()
			if saved_ok:
				_sync_selected_slot_index_after_save(sid_s)
				ValleyPocketUiTheme.play_sfx("confirm", self)
				if _fitting_stage != null:
					_fitting_stage.trigger_reaction("confirm")
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
			queue_redraw()
			accept_event(); return
		if _ground_rect.has_point(mp):
			_slot_tex_cache.clear()
			var sid_g := _current_slot_id()
			design_saved.emit(sid_g, _active_kind, _active_name, _active_pixels.duplicate())
			var saved_g_ok := (designs == null) or not designs.get_slot_by_id(sid_g).is_empty()
			if saved_g_ok:
				_sync_selected_slot_index_after_save(sid_g)
				ValleyPocketUiTheme.play_sfx("confirm", self)
				design_ground_requested.emit(sid_g)
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
			queue_redraw()
			accept_event(); return
		if _import_mc_rect.has_area() and _import_mc_rect.has_point(mp):
			_open_mc_import_dialog()
			accept_event(); return
		if _flag_rect.has_point(mp):
			_slot_tex_cache.clear()
			var sid_f := _current_slot_id()
			design_saved.emit(sid_f, _active_kind, _active_name, _active_pixels.duplicate())
			var saved_f_ok := (designs == null) or not designs.get_slot_by_id(sid_f).is_empty()
			if saved_f_ok:
				_sync_selected_slot_index_after_save(sid_f)
				ValleyPocketUiTheme.play_sfx("confirm", self)
				design_flag_requested.emit(sid_f)
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
			queue_redraw()
			accept_event(); return


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	_rebuild_canvas_tex_if_needed()
	_rebuild_mannequin_if_needed()
	var f := M.get_body_font()
	if f == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_tiny := (_tier == M.TIER_TINY)
	var is_desk_hdr := (_tier == M.TIER_DESKTOP and size.x >= 600.0 and size.y >= 380.0)
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 540.0)
	var pad := 6.0 if is_tiny else (14.0 if is_large else 8.0)
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var eh_d := 12.0 if is_desk_hdr else 10.0
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - (eh_d + 2.0)) * 0.5)), eh_d)
	M.draw_text(self, f, Vector2(px + pad + 28.0, M.text_baseline_y(py + pad, _close_rect.size.y, 12)), "图案工坊", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var dim_lbl := "32×32" if _active_kind == "p32" else "16×16"
	var dim_w := maxf(80.0, M.measure_text_px(dim_lbl, 12) + 46.0)
	M.draw_badge_pill(self, Rect2(_close_rect.position.x - dim_w - 6.0, py + pad + 1.0, dim_w, _close_rect.size.y - 2.0), "sparkle", dim_lbl, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, _body_rect, false, true)
	var left_w := 198.0 if is_tiny else (202.0 if _tier == M.TIER_WIDE_SHORT else (340.0 if is_large else 232.0))
	M.draw_hairline(self, _body_rect.position.x + left_w, _body_rect.position.y + 8.0, _body_rect.size.y - 16.0, true)

	# Pixel Canvas + Grid + Mirror Guide + Adaptive UV Guides + Line Preview + Hover Reticle
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var dim := 32 if _active_kind == "p32" else 16
	var cell_px := _canvas_rect.size.x / float(dim)
	if _canvas_tex != null:
		draw_texture_rect(_canvas_tex, _canvas_rect, false)
	for g in range(1, dim):
		var is_mid := (g == dim / 2)
		var gc := Color(0.35, 0.33, 0.29, 0.24 if is_mid else 0.12)
		var gx := roundf(_canvas_rect.position.x + float(g) * cell_px)
		var gy := roundf(_canvas_rect.position.y + float(g) * cell_px)
		draw_rect(Rect2(gx, _canvas_rect.position.y, 1.0, _canvas_rect.size.y), gc, true)
		draw_rect(Rect2(_canvas_rect.position.x, gy, _canvas_rect.size.x, 1.0), gc, true)
	_draw_template_uv_guides()
	if _mirror_x:
		var mx_x := roundf(_canvas_rect.position.x + _canvas_rect.size.x * 0.5)
		_draw_dashed_seg(Vector2(mx_x, _canvas_rect.position.y + 2.0), Vector2(mx_x, _canvas_rect.end.y - 2.0), Color("#D85B49", 0.72), Color("#FFFBF0", 0.65))
	# Live Line Tool Preview before release
	if _painting and _tool_mode == "line" and _line_start_cell.x >= 0 and _line_end_cell.x >= 0:
		var prev_col := Color(pal[_active_color_idx])
		prev_col.a = 0.85
		for pt in _bresenham_cells(_line_start_cell, _line_end_cell):
			for oy in range(_brush_size):
				for ox in range(_brush_size):
					var px_c := pt.x + ox
					var py_c := pt.y + oy
					if px_c >= 0 and py_c >= 0 and px_c < dim and py_c < dim:
						draw_rect(Rect2(_canvas_rect.position.x + float(px_c) * cell_px, _canvas_rect.position.y + float(py_c) * cell_px, cell_px, cell_px), prev_col, true)
						if _mirror_x:
							var m_px := dim - 1 - px_c
							draw_rect(Rect2(_canvas_rect.position.x + float(m_px) * cell_px, _canvas_rect.position.y + float(py_c) * cell_px, cell_px, cell_px), prev_col, true)
	# Hover Pixel Reticle
	if _hover_cell.x >= 0 and _hover_cell.x < dim and _hover_cell.y >= 0 and _hover_cell.y < dim:
		var bs := _brush_size if _tool_mode in ["brush", "line"] else 1
		var hr_w := minf(float(bs), float(dim - _hover_cell.x)) * cell_px
		var hr_h := minf(float(bs), float(dim - _hover_cell.y)) * cell_px
		var hr := Rect2(_canvas_rect.position.x + float(_hover_cell.x) * cell_px, _canvas_rect.position.y + float(_hover_cell.y) * cell_px, hr_w, hr_h)
		draw_rect(hr, Color("#FFFBF0", 0.92), false, 2.0)
		draw_rect(hr.grow(-1.0), M.COL_HOT if _tool_mode == "eyedrop" else M.COL_INK_DEEP, false, 1.0)
		if _mirror_x and _tool_mode in ["brush", "line"]:
			var mx_c := maxi(0, dim - _hover_cell.x - bs)
			var mhr := Rect2(_canvas_rect.position.x + float(mx_c) * cell_px, hr.position.y, hr_w, hr_h)
			draw_rect(mhr, Color("#D85B49", 0.60), false, 1.0)
	draw_rect(_canvas_rect, M.COL_LINE, false, 2.0)

	# 16 Warm Colors Palette
	for pi in range(_pal_rects.size()):
		var pr := _pal_rects[pi]
		var is_sel_c := (pi == _active_color_idx)
		var is_hov_c := _kstate.is_hovered("pal_%d" % pi)
		var bd_c := M.COL_HOT if is_sel_c else (M.COL_INK if is_hov_c else M.COL_LINE)
		draw_rect(pr, bd_c, true)
		draw_rect(pr.grow(-2.0 if is_sel_c else -1.0), Color(pal[pi]), true)
		if is_sel_c:
			draw_rect(Rect2(pr.position.x + 2.0, pr.position.y + 2.0, pr.size.x - 4.0, 1.0), Color("#FFFBF0"), true)

	# Compact tool strip. Keep values and the destructive action legible.
	for key: String in _tool_rects:
		var tr := _tool_rects[key] as Rect2
		var active := key == _tool_mode or (key == "mirror" and _mirror_x) or (key == "size" and _brush_size == 2)
		var enabled := not ((key == "undo" and _undo_stack.is_empty()) or (key == "redo" and _redo_stack.is_empty()))
		var tone := "locked" if not enabled else ("mint" if active else "normal")
		var id := "tool_" + key
		var label := ""
		match key:
			"size": label = "%d×" % _brush_size
			"precision": label = "32" if _active_kind == "s16" else "16"
			"clear": label = "清空"
		M.draw_icon_keycap(self, tr, TOOL_ICONS.get(key, ""), label, tone, enabled and _kstate.is_pressed(id), enabled and _kstate.is_hovered(id))

	# 4x2 Pattern Slot Deck
	for si in range(_slot_rects.size()):
		var sr := _slot_rects[si]
		var global_si := _slot_page * 8 + si
		if global_si >= _max_slot_count():
			continue
		var active_s := (global_si == _selected_slot_idx)
		var sk := "slot_%d" % si
		var sf := M.draw_keycap(self, sr, "mint" if active_s else "normal", _kstate.is_pressed(sk), _kstate.is_hovered(sk))
		if active_s:
			M.draw_led(self, Vector2(sf.end.x - 8.0, sf.position.y + 3.0), true)
		if designs != null and global_si < designs.slots.size():
			var sl := designs.slots[global_si]
			var stex := _get_slot_thumb_tex(sl)
			var show_nm := (sf.size.y >= 54.0 and sf.size.x >= 52.0)
			var avail_h := sf.size.y - (18.0 if show_nm else 6.0)
			var p_sz := minf(sf.size.x - 8.0, avail_h)
			p_sz = 32.0 if p_sz >= 32.0 else 16.0
			var ox := floorf(sf.position.x + (sf.size.x - p_sz) * 0.5)
			var oy := floorf(sf.position.y + (avail_h - p_sz) * 0.5 + 2.0)
			draw_texture_rect(stex, Rect2(ox, oy, p_sz, p_sz), false)
			draw_rect(Rect2(ox, oy, p_sz, p_sz), M.COL_LINE, false, 1.0)
			if show_nm:
				M.draw_text(self, f, Vector2(sf.position.x + 1.0, sf.end.y - 3.0), M.fit_text_px(String(sl.get("name", "")), sf.size.x - 2.0, 12), HORIZONTAL_ALIGNMENT_CENTER, sf.size.x - 2.0, 12, M.COL_ON_INK if active_s else M.COL_INK_DEEP)
		else:
			M.draw_text(self, f, Vector2(sf.position.x, M.text_baseline_y(sf.position.y, sf.size.y, 12)), "+", HORIZONTAL_ALIGNMENT_CENTER, sf.size.x, 12, M.COL_VENT)

	# Slot Deck Pagination Strip
	var tot_p := _total_slot_pages()
	var can_prev := _slot_page > 0
	var can_next := _slot_page < tot_p - 1
	M.draw_icon_keycap(self, _slot_prev_rect, "chevron_left", "", "normal" if can_prev else "locked", can_prev and _kstate.is_pressed("slot_prev"), can_prev and _kstate.is_hovered("slot_prev"))
	M.draw_icon_keycap(self, _slot_next_rect, "chevron_right", "", "normal" if can_next else "locked", can_next and _kstate.is_pressed("slot_next"), can_next and _kstate.is_hovered("slot_next"))
	var mid_x := _slot_prev_rect.end.x + 4.0
	var mid_w := _slot_next_rect.position.x - mid_x - 4.0
	if mid_w >= 26.0:
		var pg_r := Rect2(mid_x, _slot_prev_rect.position.y, mid_w, _slot_prev_rect.size.y)
		M._draw_round_box(self, pg_r, Color("#F3EFE2"), M.COL_RULE, 1, 5)
		M.draw_text(self, f, Vector2(pg_r.position.x, M.text_baseline_y(pg_r.position.y, pg_r.size.y, 12)), "%d / %d" % [_slot_page + 1, tot_p], HORIZONTAL_ALIGNMENT_CENTER, pg_r.size.x, 12, M.COL_SCREEN_INK)

	# Right Column: 5 Wearable Category Tabs (上 / 下 / 头 / 鞋 / 背)
	for ci in range(_cat_tab_rects.size()):
		var cr := _cat_tab_rects[ci]
		var tab_d := SLOT_TABS[ci]
		var is_cur_t := (ci == _active_slot_tab_idx)
		var has_worn := _slot_has_worn_design(String(tab_d["slot"]))
		var id := "cat_%d" % ci
		M.draw_icon_keycap(self, cr, tab_d.icon, "", "mint" if is_cur_t else "normal", _kstate.is_pressed(id), _kstate.is_hovered(id))
		if has_worn:
			draw_rect(Rect2(cr.end.x - 5.0, cr.position.y + 2.0, 3.0, 3.0), Color("#FFFBF0") if is_cur_t else Color("#42A868"), true)

	# Live Interactive 360-degree 3D Voxel Fitting Stage (headless fallback draws baked 2D portrait underneath)
	if _mannequin_rect.has_area() and (DisplayServer.get_name() == "headless" or _fitting_stage == null):
		M.draw_cozy_card(self, _mannequin_rect, M.COL_SHELL, M.COL_RULE, Color("#E4DDD0"), 3.0)
		if _mannequin_tex != null:
			var avail_r := Rect2(_mannequin_rect.position.x + 4.0, _mannequin_rect.position.y + 8.0, _mannequin_rect.size.x - 8.0, maxf(32.0, _mannequin_rect.size.y - 16.0))
			M.draw_pixel_thumb(self, _mannequin_tex, avail_r)

	# All-Owned Garment Selector Bar (< 衣物名 >)
	var can_cycle_g := _garment_choices.size() > 1
	M.draw_icon_keycap(self, _garment_prev_rect, "chevron_left", "", "normal" if can_cycle_g else "locked", can_cycle_g and _kstate.is_pressed("garment_prev"), can_cycle_g and _kstate.is_hovered("garment_prev"))
	M.draw_icon_keycap(self, _garment_next_rect, "chevron_right", "", "normal" if can_cycle_g else "locked", can_cycle_g and _kstate.is_pressed("garment_next"), can_cycle_g and _kstate.is_hovered("garment_next"))
	M._draw_round_box(self, _garment_label_rect, Color("#FAF6EB"), M.COL_RULE, 1, 5)
	var g_lbl := get_wear_garment_label()
	if _garment_choices.size() > 1 and _garment_label_rect.size.x >= 110.0:
		g_lbl = "%s (%d/%d)" % [g_lbl, _garment_idx + 1, _garment_choices.size()]
	var g_in := 1.0 if is_tiny else 3.0
	M.draw_text(self, f, Vector2(_garment_label_rect.position.x + g_in, M.text_baseline_y(_garment_label_rect.position.y, _garment_label_rect.size.y, 12)), M.fit_text_px(g_lbl, _garment_label_rect.size.x - g_in * 2.0, 12), HORIZONTAL_ALIGNMENT_CENTER, _garment_label_rect.size.x - g_in * 2.0, 12, M.COL_INK_DEEP)

	# Bottom Footer: Ground + Flag + Import MC + Status + Primary Coral Save CTA
	M.draw_icon_keycap(self, _ground_rect, "roller", "铺地面" if not is_tiny else "铺地", "normal", _kstate.is_pressed("ground"), _kstate.is_hovered("ground"))
	M.draw_icon_keycap(self, _flag_rect, "flag", "设旗帜" if not is_tiny else "设旗", "normal", _kstate.is_pressed("flag"), _kstate.is_hovered("flag"))
	if _import_mc_rect.has_area():
		M.draw_icon_keycap(self, _import_mc_rect, "folder", "导入MC" if not is_tiny else "导入", "normal", _kstate.is_pressed("import_mc"), _kstate.is_hovered("import_mc"))
	if not _status_msg.is_empty():
		var clear_rect: Rect2 = _tool_rects["clear"]
		var left_anchor_end := _import_mc_rect.end.x if _import_mc_rect.has_area() else (clear_rect.end.x if clear_rect.position.y == _flag_rect.position.y else _flag_rect.end.x)
		var sx := left_anchor_end + 6.0
		var sw_s := _save_rect.position.x - sx - 6.0
		if sw_s > 30.0:
			M.draw_text(self, f, Vector2(sx, M.text_baseline_y(_save_rect.position.y, _save_rect.size.y, 12)), M.fit_text_px(_status_msg, sw_s, 12), HORIZONTAL_ALIGNMENT_CENTER, sw_s, 12, M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _save_rect, "check", "保存图案" if not is_tiny else "保存", "coral", _kstate.is_pressed("save"), _kstate.is_hovered("save"))

	if _kstate.hover_id.begins_with("tool_"):
		var tool := _kstate.hover_id.trim_prefix("tool_")
		M.draw_key_hint_box(self, _hint_rect(_tool_rects[tool], TOOL_NAMES[tool]), TOOL_NAMES[tool])
	for i in _cat_tab_rects.size():
		if _kstate.is_hovered("cat_%d" % i):
			var label: String = SLOT_TABS[i].label
			M.draw_key_hint_box(self, _hint_rect(_cat_tab_rects[i], label), label)


func _hint_rect(key: Rect2, label: String) -> Rect2:
	var hint := M.key_hint_rect(size, key, label)
	# The live fitting stage draws above the modal. Keep its tabs' hints above it.
	if hint.intersects(_mannequin_rect):
		if key.end.y <= _mannequin_rect.position.y:
			hint.position.y = key.position.y - hint.size.y - M.SP_4
			hint.position.x = minf(hint.position.x, _close_rect.position.x - hint.size.x - M.SP_4)
		else:
			hint.position.x = _mannequin_rect.position.x - hint.size.x - M.SP_4
	return hint


func _draw_template_uv_guides() -> void:
	## Adaptive tailor guides matching the active wearable slot & cut!
	var slot_k := get_wear_slot_id()
	var gid := get_wear_garment_id()
	var c0 := _canvas_rect.position
	var cw := _canvas_rect.size.x
	var ch := _canvas_rect.size.y
	var guide_col := Color(0.26, 0.16, 0.18, 0.24)
	var hi_col := Color(0.98, 0.96, 0.90, 0.28)
	if slot_k == "outfit":
		var neck_l := c0.x + cw * 0.34
		var neck_r := c0.x + cw * 0.66
		var neck_b := c0.y + ch * 0.13
		_draw_dashed_seg(Vector2(neck_l, c0.y + 2.0), Vector2(neck_l, neck_b), guide_col, hi_col)
		_draw_dashed_seg(Vector2(neck_l, neck_b), Vector2(neck_r, neck_b), guide_col, hi_col)
		_draw_dashed_seg(Vector2(neck_r, neck_b), Vector2(neck_r, c0.y + 2.0), guide_col, hi_col)
		if IsleClosetScript.is_full_dress(gid):
			var waist_y := c0.y + ch * 0.52
			_draw_dashed_seg(Vector2(c0.x + 2.0, waist_y), Vector2(c0.x + cw - 2.0, waist_y), guide_col, hi_col)
		else:
			var slv_y := c0.y + ch * 0.44
			_draw_dashed_seg(Vector2(c0.x + cw * 0.24, c0.y + 2.0), Vector2(c0.x + cw * 0.24, slv_y), guide_col, hi_col)
			_draw_dashed_seg(Vector2(c0.x + cw * 0.76, c0.y + 2.0), Vector2(c0.x + cw * 0.76, slv_y), guide_col, hi_col)
			var hem_y := c0.y + ch * 0.84
			_draw_dashed_seg(Vector2(c0.x + 2.0, hem_y), Vector2(c0.x + cw - 2.0, hem_y), guide_col, hi_col)
	elif slot_k == "bottom":
		var belt_y := c0.y + ch * 0.22
		var hem_y := c0.y + ch * 0.84
		_draw_dashed_seg(Vector2(c0.x + 2.0, belt_y), Vector2(c0.x + cw - 2.0, belt_y), guide_col, hi_col)
		_draw_dashed_seg(Vector2(c0.x + 2.0, hem_y), Vector2(c0.x + cw - 2.0, hem_y), guide_col, hi_col)
	elif slot_k == "hat":
		if gid == "beret_clover":
			_draw_dashed_seg(Vector2(c0.x + 2.0, c0.y + ch * 0.16), Vector2(c0.x + cw - 2.0, c0.y + ch * 0.16), guide_col, hi_col)
			_draw_dashed_seg(Vector2(c0.x + 2.0, c0.y + ch * 0.84), Vector2(c0.x + cw - 2.0, c0.y + ch * 0.84), guide_col, hi_col)
		else:
			var brim_y := c0.y + ch * 0.78
			_draw_dashed_seg(Vector2(c0.x + 2.0, brim_y), Vector2(c0.x + cw - 2.0, brim_y), guide_col, hi_col)
	elif slot_k == "shoes":
		var cuff_y := c0.y + ch * 0.44
		_draw_dashed_seg(Vector2(c0.x + 2.0, cuff_y), Vector2(c0.x + cw - 2.0, cuff_y), guide_col, hi_col)
	elif slot_k == "back":
		var inset_x := cw * 0.16
		var inset_y := ch * 0.16
		_draw_dashed_seg(Vector2(c0.x + inset_x, c0.y + inset_y), Vector2(c0.x + cw - inset_x, c0.y + inset_y), guide_col, hi_col)
		_draw_dashed_seg(Vector2(c0.x + inset_x, c0.y + ch - inset_y), Vector2(c0.x + cw - inset_x, c0.y + ch - inset_y), guide_col, hi_col)


func _open_mc_import_dialog() -> void:
	if OS.has_feature("web") and DisplayServer.get_name() != "headless":
		if _web_png_cb == null:
			_web_png_cb = JavaScriptBridge.create_callback(_on_web_mc_png_uploaded)
		var win := JavaScriptBridge.get_interface("window")
		if win != null:
			win._mvDesignMcPngCb = _web_png_cb
			JavaScriptBridge.eval("""
				(function(maxBytes){
					var inp = document.getElementById('_mv_design_mc_png_input');
					if (!inp && document.body) {
						inp = document.createElement('input');
						inp.id = '_mv_design_mc_png_input';
						inp.type = 'file';
						inp.accept = '.png,image/png';
						inp.style.display = 'none';
						inp.addEventListener('change', function(ev){
							var f = ev.target && ev.target.files && ev.target.files[0];
							if (!f || !window._mvDesignMcPngCb) return;
							if (typeof f.size === 'number' && (f.size <= 0 || f.size > maxBytes)) {
								window._mvDesignMcPngCb('');
								return;
							}
							var r = new FileReader();
							r.onload = function(){
								var s = String(r.result || '');
								var comma = s.indexOf(',');
								if (window._mvDesignMcPngCb) window._mvDesignMcPngCb(comma >= 0 ? s.slice(comma + 1) : '');
							};
							r.onerror = function(){ if (window._mvDesignMcPngCb) window._mvDesignMcPngCb(''); };
							r.readAsDataURL(f);
						});
						document.body.appendChild(inp);
					}
					if (inp) { inp.value = ''; inp.click(); }
				})(%d);
			""" % McSkinImporter.MAX_SKIN_FILE_BYTES, true)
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
		_file_dlg.set(&"filters", PackedStringArray(["*.png ; Minecraft Skin PNG"]))
		_file_dlg.connect(&"file_selected", func(p: String) -> void: _on_window_files_dropped(PackedStringArray([p])))
		add_child(_file_dlg)
	_file_dlg.call(&"popup_centered_ratio", 0.65)


func _on_web_mc_png_uploaded(args: Array) -> void:
	if not is_open or not visible or args.is_empty():
		return
	var b64 := String(args[0]).strip_edges()
	if b64.is_empty() or b64.length() > McSkinImporter.MAX_SKIN_FILE_BYTES * 2:
		set_status("非有效 MC 皮肤 PNG")
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	import_mc_skin_buffer(Marshalls.base64_to_raw(b64))


func _on_window_files_dropped(paths: PackedStringArray) -> void:
	if not is_open or not visible:
		return
	for p in paths:
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null or f.get_length() > McSkinImporter.MAX_SKIN_FILE_BYTES:
			continue
		if import_mc_skin_buffer(f.get_buffer(f.get_length())):
			return
	set_status("请拖入 64×64 或 64×32 MC 皮肤")
	ValleyPocketUiTheme.play_sfx("deny", self)


func import_mc_skin_buffer(buf: PackedByteArray) -> bool:
	var decoded := McSkinImporter.decode_png_buffer_safe(buf)
	if decoded == null:
		return false
	return import_mc_skin_image(decoded)


func import_mc_skin_image(raw: Image) -> bool:
	var slot_k := get_wear_slot_id()
	var prefer_k := "s16" if slot_k == "shoes" else "p32"
	var res := McSkinImporter.extract_slot_design_from_mc_skin(raw, slot_k, prefer_k)
	if not bool(res.get("ok", false)):
		return false
	_push_undo()
	_active_kind = String(res["kind"])
	_active_pixels = (res["pixels"] as PackedInt32Array).duplicate()
	var lbl := String(res.get("label", "MC图案"))
	# Never silently clobber one of the 4 built-in presets ("des_preset_0..3") when empty slots remain!
	if _selected_design_id.begins_with("des_preset_") and designs != null:
		var cap := designs.get_max_p32_slots() if _active_kind == "p32" else IsleDesignsScript.MAX_S16_SLOTS
		if designs.count_by_kind(_active_kind) < cap:
			_selected_slot_idx = designs.slots.size()
			_selected_design_id = ""
			_slot_page = _selected_slot_idx / 8
			_active_name = lbl
	if _active_name.begins_with("新图案") or _active_name == "自制图案" or _selected_design_id.is_empty():
		_active_name = lbl
	if _name_edit != null:
		_name_edit.text = _active_name
	var rec_gid := String(res.get("garment_id", ""))
	if not rec_gid.is_empty():
		for i in range(_garment_choices.size()):
			if String(_garment_choices[i]["id"]) == rec_gid:
				_garment_idx = i
				break
	_canvas_dirty = true
	_mannequin_dirty = true
	_pending_stage_reaction = slot_k
	ValleyPocketUiTheme.play_sfx("confirm", self)
	set_status("已提取%s图案" % lbl)
	queue_redraw()
	return true


func _draw_dashed_seg(a: Vector2, b: Vector2, c_dark: Color, c_light: Color) -> void:
	var dir := b - a
	var dist := dir.length()
	if dist < 2.0:
		return
	var u := dir / dist
	var t := 0.0
	var step := 6.0
	while t < dist:
		var t1 := minf(t + 3.0, dist)
		draw_line(a + u * t + Vector2(1.0, 1.0), a + u * t1 + Vector2(1.0, 1.0), c_light, 1.0)
		draw_line(a + u * t, a + u * t1, c_dark, 1.0)
		t += step
