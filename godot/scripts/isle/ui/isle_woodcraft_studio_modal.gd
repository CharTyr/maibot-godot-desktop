extends Control
class_name IsleWoodcraftStudioModal
## Full-Screen 3D Voxel Woodcraft Studio Modal:
##   - Dedicated full-screen 3D orthographic carpenter turntable with direct 3D face raycasting (Amanatides & Woo DDA)
##   - 6 Tactile Sculpt Tools: 添块 (coplanar drag), 削凿 (chisel), 拉梁 (3D ghost beam), 推拉 (coplanar silhouette extrude/cut),
##     填色 (3D connected flood-fill recolor), 吸取 (material+shape+orientation eyedropper)
##   - 5 Carpenter Shapes (方木, 圆木, 斜楔, 圆拱, 抽屉) + 转向 + 单点/左右/四角对称 + 6向无损平移 + 32步撤销/重做
##   - 4 Functional Soul Voxels (坐垫·可坐, 台面·承物, 暖灯·夜光, 花簇·花叶) + 10 Structural Materials
##   - Built-in Blueprint Sketchbook Drawer (6 official craft examples + 24 persistent island save slots)
##   - Zero overflow & zero internal overlap across 540x360, 660x414, 800x450, and 1320x828.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const UgcBuilder = preload("res://scripts/ugc_procedural_asset_builder.gd")
const OutlinePostShader = preload("res://shaders/outline_post.gdshader")

signal custom_craft_requested(payload: Dictionary)
signal sketch_save_requested(entry: Dictionary)
signal sketch_delete_requested(sketch_id: String)
signal back_to_recipes_requested()
signal closed()

const TOOL_SPECS: Array[Dictionary] = [
	{"id": "add", "label": "添块", "icon": "cube_plus"},
	{"id": "carve", "label": "削凿", "icon": "scissors"},
	{"id": "beam", "label": "拉梁", "icon": "roller"},
	{"id": "extrude", "label": "推拉", "icon": "deposit"},
	{"id": "bucket", "label": "填色", "icon": "paint_fill"},
	{"id": "pick", "label": "吸取", "icon": "paint_pick"},
]

const SHAPE_ICON_OVERRIDES: Dictionary = {
	IsleCustomWoodcraftScript.SHAPE_BOX: "cube",
	IsleCustomWoodcraftScript.SHAPE_CYL: "piece",
}

const SYM_SPECS: Array[Dictionary] = [
	{"id": 0, "label": "单点"},
	{"id": 1, "label": "左右"},
	{"id": 2, "label": "四角"},
]

const NUDGE_SPECS: Array[Dictionary] = [
	{"id": "nx", "label": "左移", "short": "左", "delta": Vector3i(-1, 0, 0)},
	{"id": "px", "label": "右移", "short": "右", "delta": Vector3i(1, 0, 0)},
	{"id": "py", "label": "上移", "short": "上", "delta": Vector3i(0, 1, 0)},
	{"id": "ny", "label": "下移", "short": "下", "delta": Vector3i(0, -1, 0)},
	{"id": "pz", "label": "前移", "short": "前", "delta": Vector3i(0, 0, 1)},
	{"id": "nz", "label": "后移", "short": "后", "delta": Vector3i(0, 0, -1)},
]

const CAM_VIEW_ORDER: Array[String] = ["free", "front", "side", "top"]
const CAM_VIEW_SPECS: Dictionary = {
	"free": {"label": "自由", "yaw": -32.0, "pitch": 26.0},
	"front": {"label": "正视", "yaw": 0.0, "pitch": 8.0},
	"side": {"label": "侧视", "yaw": 90.0, "pitch": 8.0},
	"top": {"label": "顶视", "yaw": 0.0, "pitch": 78.0},
}

const MAX_UNDO_STEPS: int = 32

var db: IsleContentDBScript = null
var pockets: IslePocketsScript = null
var bound_helper_pockets: IslePocketsScript = null
var _has_explicit_bound_helper: bool = false
var catalog: ValleyCatalog = null
var thumb_baker: Variant = null
var onboarding_ref: Variant = null
var ugc_registry_ref: Variant = null
var clock_ref: Variant = null

var is_open: bool = false
var at_workbench: bool = true
var station_mode: String = "workbench"

# Active Voxel Model State
var _dim: int = IsleCustomWoodcraftScript.DIM_SMALL
var _mount_mode: String = "ground" # "ground" | "wall"
var _grid: PackedInt32Array = PackedInt32Array()
var _flower_id: String = ""
var _custom_name_text: String = "斜背软垫木椅"
var _active_sketch_id: String = ""

# Active Sculpt Tool & Brush State
var _tool_id: String = "add"
var _mat_id: int = IsleCustomWoodcraftScript.MAT_OAK
var _shape_id: int = IsleCustomWoodcraftScript.SHAPE_BOX
var _rot_q: int = 0
var _sym_mode: int = 1
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []

# Camera & Turntable State
var _cam_preset: String = "free"
var _cam_yaw_deg: float = -32.0
var _cam_pitch_deg: float = 26.0
var _cam_zoom_mul: float = 1.0
var _cam_focus: Vector3 = Vector3(0.0, 0.45, 0.0)
var _cam_ortho_size: float = 2.0

# Interactive 3D Pointer / Drag State
var _hover_hit: Dictionary = {"hit": false}
var _left_sculpting: bool = false
var _drag_plane_normal: Vector3i = Vector3i(0, 1, 0)
var _drag_plane_coord: int = 0
var _last_drag_cell: Vector3i = Vector3i(-1, -1, -1)
var _beam_start_cell: Vector3i = Vector3i(-1, -1, -1)
var _beam_end_cell: Vector3i = Vector3i(-1, -1, -1)

var _right_pressing: bool = false
var _orbit_dragging: bool = false
var _orbit_press_pos: Vector2 = Vector2.ZERO
var _orbit_last_pos: Vector2 = Vector2.ZERO

# Sketchbook Overlay Drawer State
var _sketchbook_open: bool = false
var _sketch_tab: String = "starter" # "starter" | "saved"
var _sketch_page: int = 0
var _selected_saved_sketch_id: String = ""
var _cached_saved_sketches: Array[Dictionary] = []
var _saved_sketches_dirty: bool = true
var _status_banner: String = ""
var _status_timer: float = 0.0

# Compiled Preview & Craft Payload State
var _stage_preview: Dictionary = {}
var _draft_cost: Dictionary = {}
var _draft_fp: Array[int] = [2, 2]
var _draft_place: String = "floor"
var _draft_filled: int = 0
var _draft_ok: bool = false
var _stage_mesh_dirty: bool = false
var _active_payload: Dictionary = {}
var _payload_dirty: bool = true
var _craft_anim_t: float = -1.0
var _pending_payload: Dictionary = {}

# Live 3D Studio SubViewport Nodes
var _studio_vp: SubViewport = null
var _studio_world: Node3D = null
var _board_holder: Node3D = null
var _model_holder: Node3D = null
var _ghost_holder: Node3D = null
var _studio_cam: Camera3D = null
var _outline_mat: ShaderMaterial = null
var _mat_pool: Dictionary = {}
var _ghost_mat_add: StandardMaterial3D = null
var _ghost_mat_carve: StandardMaterial3D = null
var _ghost_mat_paint: StandardMaterial3D = null
var _board_shader: Shader = null
var _cpu_preview_tex: ImageTexture = null
var _last_board_sig: String = ""
var _last_ghost_sig: String = ""

# Name LineEdit
var _name_edit: LineEdit = null
var _syncing_name_edit: bool = false

# Responsive Layout Rectangles
var _tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _back_recipes_rect: Rect2 = Rect2()
var _sketch_btn_rect: Rect2 = Rect2()
var _dim_btn_rect: Rect2 = Rect2()
var _mount_btn_rect: Rect2 = Rect2()
var _undo_btn_rect: Rect2 = Rect2()
var _redo_btn_rect: Rect2 = Rect2()
var _clear_btn_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()

var _left_pane_rect: Rect2 = Rect2()
var _stage_pane_rect: Rect2 = Rect2()
var _stage_rect: Rect2 = Rect2()
var _right_pane_rect: Rect2 = Rect2()

var _tool_btn_rects: Array[Dictionary] = []
var _shape_btn_rects: Array[Dictionary] = []
var _rot_shape_rect: Rect2 = Rect2()
var _sym_btn_rects: Array[Dictionary] = []
var _nudge_btn_rects: Array[Dictionary] = []
var _cam_btn_rects: Array[Dictionary] = []

var _func_mat_rects: Array[Dictionary] = []
var _struct_mat_rects: Array[Dictionary] = []
var _flower_btn_rect: Rect2 = Rect2()
var _name_rect: Rect2 = Rect2()
var _craft_btn_rect: Rect2 = Rect2()
# Short-window fit state (set by _compute_layout; desktop keeps the roomy defaults)
var _left_hdr_visible: bool = true
var _right_hdr_visible: bool = true
var _flower_inline: bool = false
var _cost_rect: Rect2 = Rect2()

# Sketchbook Overlay Rects
var _drawer_rect: Rect2 = Rect2()
var _drawer_tab_rects: Array[Dictionary] = []
var _drawer_save_new_rect: Rect2 = Rect2()
var _drawer_overwrite_rect: Rect2 = Rect2()
var _drawer_close_rect: Rect2 = Rect2()
var _drawer_item_rects: Array[Dictionary] = []
var _drawer_prev_rect: Rect2 = Rect2()
var _drawer_next_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(_on_resized)
	_build_name_edit()
	_ensure_default_starter_loaded()


func _exit_tree() -> void:
	_teardown_studio_viewport()


func _ensure_default_starter_loaded() -> void:
	if _grid.size() == _dim * _dim * _dim and IsleCustomWoodcraftScript.count_filled_cells(_grid) > 0:
		return
	_apply_starter_blueprint("chair_ergo", false)


func _build_name_edit() -> void:
	if _name_edit != null:
		return
	_name_edit = LineEdit.new()
	_name_edit.name = "WoodcraftNameEdit"
	_name_edit.max_length = 16
	_name_edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name_edit.context_menu_enabled = false
	_name_edit.visible = false
	var f := M.get_body_font()
	if f != null:
		_name_edit.add_theme_font_override("font", f)
	_name_edit.add_theme_font_size_override("font_size", 12)
	_name_edit.add_theme_color_override("font_color", M.COL_INK_DEEP)
	_name_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_name_edit.add_theme_color_override("caret_color", M.COL_HOT)
	_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FAF6EB"), 5, 2))
	_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FFFDF6"), 5, 2))
	M.apply_read_only_input_style(_name_edit, 5, 2)
	_name_edit.text = _custom_name_text
	_name_edit.text_changed.connect(func(new_t: String) -> void:
		if _syncing_name_edit:
			return
		_custom_name_text = new_t
		_payload_dirty = true
		queue_redraw()
	)
	_name_edit.text_submitted.connect(func(_t: String) -> void:
		if _name_edit != null and _name_edit.has_focus():
			_name_edit.release_focus()
	)
	add_child(_name_edit)
	_name_edit.placeholder_text = "家具名称"


func _set_name_programmatic(nm: String) -> void:
	_custom_name_text = nm.substr(0, 16)
	if _name_edit != null:
		_syncing_name_edit = true
		_name_edit.text = _custom_name_text
		_syncing_name_edit = false


func _sync_name_edit_rect() -> void:
	if _name_edit == null:
		return
	var show_edit := is_open and _name_rect.has_area()
	if not show_edit and _name_edit.has_focus():
		_name_edit.release_focus()
	_name_edit.visible = show_edit
	if show_edit:
		_name_edit.position = _name_edit.get_parent_control().get_local_mouse_position() * 0.0 + _name_rect.position
		_name_edit.size = _name_rect.size


func setup(
	p_db: IsleContentDBScript,
	p_pockets: IslePocketsScript,
	p_onboarding: Variant = null,
	p_ugc_registry: Variant = null,
	p_catalog: ValleyCatalog = null,
	p_baker: Variant = null,
	p_clock: Variant = null
) -> void:
	db = p_db
	pockets = p_pockets
	onboarding_ref = p_onboarding
	ugc_registry_ref = p_ugc_registry
	if p_catalog != null:
		catalog = p_catalog
	thumb_baker = p_baker
	clock_ref = p_clock


func _ensure_catalog() -> void:
	if catalog != null:
		return
	if ugc_registry_ref != null and ugc_registry_ref.get("catalog") is ValleyCatalog:
		catalog = ugc_registry_ref.get("catalog") as ValleyCatalog
	if catalog == null:
		catalog = ValleyCatalog.new()
		catalog.load_all()


func _resolve_author_name() -> String:
	if onboarding_ref != null:
		var nm := String(onboarding_ref.get("player_name")).strip_edges()
		if not nm.is_empty():
			return nm.substr(0, 10)
	return "麦麦"


func _current_day_key() -> int:
	if clock_ref != null and clock_ref.has_method("get_current_day_key"):
		return int(clock_ref.call("get_current_day_key"))
	return 1


func _flash_status(msg: String) -> void:
	_status_banner = msg
	_status_timer = 2.4
	set_process(true)
	queue_redraw()


func open_modal(p_at_workbench: bool = true, p_station_mode: String = "workbench") -> void:
	_ensure_default_starter_loaded()
	_ensure_catalog()
	at_workbench = p_at_workbench
	station_mode = p_station_mode if not p_station_mode.is_empty() else ("workbench" if p_at_workbench else "book")
	is_open = true
	visible = true
	_craft_anim_t = -1.0
	_pending_payload.clear()
	_left_sculpting = false
	_beam_start_cell = Vector3i(-1, -1, -1)
	_beam_end_cell = Vector3i(-1, -1, -1)
	_right_pressing = false
	_orbit_dragging = false
	_sketchbook_open = false
	_saved_sketches_dirty = true
	_stage_mesh_dirty = false
	_kstate.reset(self)
	_validate_flower_choice()
	_compute_layout()
	_sync_name_edit_rect()
	_refresh_stage_and_payload(true)
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func set_helper_pockets(p_helper: IslePocketsScript = null) -> void:
	bound_helper_pockets = p_helper
	_has_explicit_bound_helper = true
	if is_open:
		_validate_flower_choice()
		queue_redraw()


func _resolve_kernel_ref() -> Node:
	var cur: Node = get_parent()
	while cur != null:
		if cur.has_method("get_craft_helper_pockets") or cur.has_method("resident_helper_cid"):
			return cur
		var ctx_v: Variant = cur.get("_ctx")
		if ctx_v is Dictionary:
			var k_v: Variant = (ctx_v as Dictionary).get("kernel", null)
			if k_v is Node and is_instance_valid(k_v):
				return k_v as Node
		cur = cur.get_parent()
	return null


func _effective_helper_pockets() -> IslePocketsScript:
	if _has_explicit_bound_helper:
		return bound_helper_pockets if (bound_helper_pockets != null and bound_helper_pockets != pockets) else null
	var k_ref := _resolve_kernel_ref()
	if k_ref == null or not k_ref.has_method("get_craft_helper_pockets"):
		return null
	var res_v: Variant = k_ref.call("get_craft_helper_pockets", "clover")
	if res_v is IslePocketsScript:
		var h_pk := res_v as IslePocketsScript
		if h_pk != pockets:
			return h_pk
	return null


func _effective_shared_homes() -> Array:
	var k_ref := _resolve_kernel_ref()
	if k_ref != null and k_ref.has_method("get_shared_homes_for_materials"):
		return k_ref.call("get_shared_homes_for_materials", "clover") as Array
	return []


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	bound_helper_pockets = null
	_has_explicit_bound_helper = false
	_craft_anim_t = -1.0
	_pending_payload.clear()
	_left_sculpting = false
	_beam_start_cell = Vector3i(-1, -1, -1)
	_beam_end_cell = Vector3i(-1, -1, -1)
	_right_pressing = false
	_orbit_dragging = false
	_sketchbook_open = false
	_stage_mesh_dirty = false
	set_process(false)
	_kstate.reset(self)
	_sync_name_edit_rect()
	if _studio_vp != null:
		_studio_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	IsleMotionScript.animate_modal_close(self, func() -> void:
		if not is_open:
			_teardown_studio_viewport()
		closed.emit()
	)


func refresh() -> void:
	if not is_open:
		return
	var prev_flw := _flower_id
	_validate_flower_choice()
	_saved_sketches_dirty = true
	_compute_layout()
	_sync_name_edit_rect()
	if _flower_id != prev_flw:
		_refresh_stage_and_payload(false)
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		_sync_name_edit_rect()
		if _studio_vp != null and _stage_rect.has_area():
			var vp_w := maxi(160, int(round(_stage_rect.size.x)))
			var vp_h := maxi(120, int(round(_stage_rect.size.y)))
			if _studio_vp.size != Vector2i(vp_w, vp_h):
				_studio_vp.size = Vector2i(vp_w, vp_h)
		_update_camera_transform()
		_request_vp_render()
		queue_redraw()


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	var active_tick := false
	if _stage_mesh_dirty:
		_stage_mesh_dirty = false
		_refresh_stage_and_payload(false)
		queue_redraw()
	if _status_timer > 0.0:
		_status_timer = maxf(0.0, _status_timer - delta)
		if _status_timer <= 0.0:
			_status_banner = ""
			queue_redraw()
		else:
			active_tick = true
	if _craft_anim_t >= 0.0:
		_craft_anim_t += delta
		active_tick = true
		queue_redraw()
		if _craft_anim_t >= 0.50:
			_craft_anim_t = -1.0
			var pl := _pending_payload.duplicate(true)
			_pending_payload.clear()
			custom_craft_requested.emit(pl)
			queue_redraw()
	if not active_tick:
		set_process(false)


# ==============================================================================
# 1. Undo / Redo, Blueprint Loading & Persistent Sketchbook Operations
# ==============================================================================
func _capture_snapshot() -> Dictionary:
	return {
		"dim": _dim,
		"mount_mode": _mount_mode,
		"grid": _grid.duplicate(),
		"flower_id": _flower_id,
		"name": _custom_name_text,
		"active": _active_sketch_id,
		"selected": _selected_saved_sketch_id,
	}


func _push_undo() -> void:
	_undo_stack.append(_capture_snapshot())
	if _undo_stack.size() > MAX_UNDO_STEPS:
		_undo_stack.pop_front()
	_redo_stack.clear()


func _do_undo() -> void:
	if _undo_stack.is_empty():
		return
	_redo_stack.append(_capture_snapshot())
	var snap: Dictionary = _undo_stack.pop_back()
	_restore_snapshot(snap)
	ValleyPocketUiTheme.play_sfx("cursor", self)


func _do_redo() -> void:
	if _redo_stack.is_empty():
		return
	_undo_stack.append(_capture_snapshot())
	var snap: Dictionary = _redo_stack.pop_back()
	_restore_snapshot(snap)
	ValleyPocketUiTheme.play_sfx("cursor", self)


func _restore_snapshot(snap: Dictionary) -> void:
	_left_sculpting = false
	_beam_start_cell = Vector3i(-1, -1, -1)
	_beam_end_cell = Vector3i(-1, -1, -1)
	_pending_payload.clear()
	_dim = int(snap.get("dim", _dim))
	_mount_mode = String(snap.get("mount_mode", _mount_mode))
	if _mount_mode == "wall" and _sym_mode == 2:
		_sym_mode = 1
	_grid = (snap.get("grid", _grid) as PackedInt32Array).duplicate()
	_flower_id = String(snap.get("flower_id", _flower_id))
	_set_name_programmatic(String(snap["name"]))
	_active_sketch_id = String(snap["active"])
	_selected_saved_sketch_id = String(snap["selected"])
	if ugc_registry_ref != null:
		if ugc_registry_ref.get_woodcraft_sketch(_active_sketch_id).is_empty():
			_active_sketch_id = ""
		if ugc_registry_ref.get_woodcraft_sketch(_selected_saved_sketch_id).is_empty():
			_selected_saved_sketch_id = ""
	_last_board_sig = ""
	_last_ghost_sig = ""
	_refresh_stage_and_payload(true)
	queue_redraw()


func _apply_starter_blueprint(preset_id: String, record_undo: bool = true) -> void:
	if record_undo and not _grid.is_empty():
		_push_undo()
	var spec := IsleCustomWoodcraftScript.make_starter_blueprint(preset_id)
	_dim = int(spec.get("dim", 8))
	_mount_mode = String(spec.get("mount_mode", "ground"))
	if _mount_mode == "wall" and _sym_mode == 2:
		_sym_mode = 1
	_grid = (spec.get("grid", PackedInt32Array()) as PackedInt32Array).duplicate()
	_active_sketch_id = ""
	_selected_saved_sketch_id = ""
	_set_name_programmatic(String(spec.get("name", "手作木雕")))
	if _mount_mode == "wall":
		_cam_yaw_deg = -16.0
		_cam_pitch_deg = 16.0
	else:
		_cam_yaw_deg = -32.0
		_cam_pitch_deg = 26.0
	_cam_preset = "free"
	_cam_zoom_mul = 1.0
	_last_board_sig = ""
	_last_ghost_sig = ""
	if is_open:
		_refresh_stage_and_payload(true)
		queue_redraw()


func _load_saved_sketch(sk: Dictionary) -> void:
	# The picker already points at the incoming sketch, not the canvas being saved.
	_selected_saved_sketch_id = _active_sketch_id
	_push_undo()
	var d_new := IsleCustomWoodcraftScript.canvas_dim(int(sk.get("dim", 8)))
	var m_new := "wall" if String(sk.get("mount_mode", "ground")) == "wall" else "ground"
	var rle_s := String(sk.get("rle", ""))
	_dim = d_new
	_mount_mode = m_new
	_grid = IsleCustomWoodcraftScript.decode_grid_rle(rle_s, d_new)
	_flower_id = String(sk.get("flower_id", ""))
	_validate_flower_choice()
	_active_sketch_id = String(sk.get("id", ""))
	_selected_saved_sketch_id = _active_sketch_id
	_set_name_programmatic(String(sk.get("name", "木工图纸")))
	_last_board_sig = ""
	_last_ghost_sig = ""
	_sketchbook_open = false
	_refresh_stage_and_payload(true)
	_flash_status("已载入图纸：%s" % _custom_name_text)
	ValleyPocketUiTheme.play_sfx("open", self)


func _save_to_sketchbook(overwrite_active: bool) -> void:
	if overwrite_active and _selected_saved_sketch_id.is_empty():
		return
	if IsleCustomWoodcraftScript.count_filled_cells(_grid) <= 0:
		_flash_status("格盘为空，请先放置积木")
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	var entry := {
		"name": IsleCustomWoodcraftScript.sanitize_custom_name(_custom_name_text, "木工图纸"),
		"dim": _dim,
		"mount_mode": _mount_mode,
		"rle": IsleCustomWoodcraftScript.encode_grid_rle(_grid),
		"flower_id": _flower_id,
		"updated_day": _current_day_key(),
	}
	if overwrite_active and not _selected_saved_sketch_id.is_empty():
		entry["id"] = _selected_saved_sketch_id
	if not sketch_save_requested.get_connections().is_empty():
		sketch_save_requested.emit(entry)
		return
	if ugc_registry_ref == null or not ugc_registry_ref.has_method("save_woodcraft_sketch"):
		_flash_status("当前会话无法保存图纸")
		return
	var res: Dictionary = ugc_registry_ref.call("save_woodcraft_sketch", entry) as Dictionary
	notify_sketch_save_result(res)


func notify_sketch_save_result(res: Dictionary) -> void:
	_saved_sketches_dirty = true
	if bool(res.get("ok", false)):
		if _active_sketch_id != String(res.get("id", "")):
			# Save As preserves earlier canvases without restoring an old overwrite target.
			for snapshot in _undo_stack + _redo_stack:
				var target := String(res.get("id", "")) if snapshot.active == _active_sketch_id else ""
				snapshot["active"] = target
				snapshot["selected"] = target
		_active_sketch_id = String(res.get("id", ""))
		_selected_saved_sketch_id = _active_sketch_id
		_sketch_tab = "saved"
		_flash_status("图纸已存入图纸册")
		ValleyPocketUiTheme.play_sfx("success", self)
	else:
		var rsn := String(res.get("reason", ""))
		_flash_status("图纸册已满" if rsn == "sketchbook_full" else "保存图纸失败")
		ValleyPocketUiTheme.play_sfx("deny", self)
	if is_open:
		_compute_layout()
		queue_redraw()


func _delete_saved_sketch(sid: String) -> void:
	if sid.is_empty():
		return
	if not sketch_delete_requested.get_connections().is_empty():
		sketch_delete_requested.emit(sid)
		return
	if ugc_registry_ref == null or not ugc_registry_ref.has_method("delete_woodcraft_sketch"):
		return
	var ok := bool(ugc_registry_ref.call("delete_woodcraft_sketch", sid))
	notify_sketch_delete_result(sid, ok)


func notify_sketch_delete_result(sid: String, ok: bool) -> void:
	_saved_sketches_dirty = true
	if ok:
		if _selected_saved_sketch_id == sid:
			_selected_saved_sketch_id = ""
		if _active_sketch_id == sid:
			_active_sketch_id = ""
		_flash_status("已移除图纸")
		ValleyPocketUiTheme.play_sfx("close", self)
	if is_open:
		_compute_layout()
		queue_redraw()


func _get_saved_sketches() -> Array[Dictionary]:
	if _saved_sketches_dirty:
		_saved_sketches_dirty = false
		if ugc_registry_ref != null and ugc_registry_ref.has_method("list_woodcraft_sketches"):
			_cached_saved_sketches = ugc_registry_ref.call("list_woodcraft_sketches") as Array[Dictionary]
		else:
			_cached_saved_sketches = []
	return _cached_saved_sketches


func _validate_flower_choice() -> void:
	if _flower_id.is_empty():
		return
	if pockets == null or IsleCustomWoodcraftScript.count_custom_material(_flower_id, pockets, db, _effective_helper_pockets(), _effective_shared_homes()) <= 0:
		_flower_id = ""


# ==============================================================================
# 2. Live 3D Orthographic Turntable SubViewport, Carpenter Grid Board & 3D Ghosts
# ==============================================================================
func _ensure_studio_viewport() -> void:
	if _studio_vp != null:
		return
	_studio_vp = SubViewport.new()
	_studio_vp.name = "WoodcraftStudio3DViewport"
	_studio_vp.size = Vector2i(420, 320)
	_studio_vp.own_world_3d = true
	_studio_vp.transparent_bg = false
	_studio_vp.msaa_3d = Viewport.MSAA_DISABLED
	_studio_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_studio_vp.use_taa = false
	_studio_vp.use_debanding = false
	_studio_vp.positional_shadow_atlas_size = 0
	_studio_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_studio_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_studio_vp)

	_studio_world = Node3D.new()
	_studio_world.name = "WoodcraftStudioWorld"
	_studio_vp.add_child(_studio_world)

	var rm := RenderingServer.get_current_rendering_method()
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#EDE6D6")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_color = Color("#7E8C9E")
	env.ambient_light_energy = 0.62 * (0.05 if rm == "gl_compatibility" else 1.0)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = false
	env_node.environment = env
	_studio_world.add_child(env_node)

	# Single directional sun for toon_palette.gdshader (prevents 2x directional DIFFUSE_LIGHT blowout).
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -34.0, 0.0)
	sun.light_color = Color("#FFF6EB")
	sun.light_energy = 1.06
	sun.shadow_enabled = true
	sun.shadow_bias = 0.022
	sun.shadow_normal_bias = 0.86
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 22.0
	_studio_world.add_child(sun)

	_board_holder = Node3D.new()
	_board_holder.name = "GridBoardHolder"
	_studio_world.add_child(_board_holder)

	_model_holder = Node3D.new()
	_model_holder.name = "VoxelModelHolder"
	_studio_world.add_child(_model_holder)

	_ghost_holder = Node3D.new()
	_ghost_holder.name = "GhostCursorHolder"
	_studio_world.add_child(_ghost_holder)

	_studio_cam = Camera3D.new()
	_studio_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_studio_cam.size = 2.0
	_studio_cam.near = 0.2
	_studio_cam.far = 100.0
	_studio_world.add_child(_studio_cam)

	_ghost_mat_add = _make_ghost_material(Color(0.42, 0.88, 0.60, 0.48))
	_ghost_mat_carve = _make_ghost_material(Color(0.94, 0.44, 0.34, 0.46))
	_ghost_mat_paint = _make_ghost_material(Color(0.95, 0.78, 0.34, 0.46))

	if DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() in ["forward_plus", "gl_compatibility", "mobile"]:
		var oq := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(2.0, 2.0)
		oq.mesh = qm
		oq.extra_cull_margin = 16384.0
		oq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_outline_mat = ShaderMaterial.new()
		_outline_mat.shader = OutlinePostShader
		_outline_mat.render_priority = 0
		_outline_mat.set_shader_parameter("xray_active", false)
		_outline_mat.set_shader_parameter("xray_front_cutaway", false)
		_outline_mat.set_shader_parameter("indoor_mix", 0.0)
		_outline_mat.set_shader_parameter("rain_mix", 0.0)
		_outline_mat.set_shader_parameter("mist_far_strength", 0.0)
		_outline_mat.set_shader_parameter("mist_basin_strength", 0.0)
		_outline_mat.set_shader_parameter("dusk_mix", 0.0)
		_outline_mat.set_shader_parameter("night_mix", 0.0)
		_outline_mat.set_shader_parameter("hd2d_enabled", false)
		_outline_mat.set_shader_parameter("turbo_mode", false)
		oq.material_override = _outline_mat
		_studio_cam.add_child(oq)


func _make_ghost_material(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.cull_mode = BaseMaterial3D.CULL_BACK
	m.no_depth_test = false
	m.render_priority = 4
	return m


func _teardown_studio_viewport() -> void:
	_mat_pool.clear()
	if _studio_vp != null:
		_studio_vp.queue_free()
		_studio_vp = null
	_studio_world = null
	_board_holder = null
	_model_holder = null
	_ghost_holder = null
	_studio_cam = null
	_outline_mat = null


func _isolate_preview_materials(root_node: Node) -> void:
	var slot_lookup: Dictionary = {}
	if catalog != null and catalog.get("_mat_entries") is Array:
		for inf_v in (catalog.get("_mat_entries") as Array):
			if inf_v is Dictionary:
				var inf := inf_v as Dictionary
				var m_ref: Variant = inf.get("mat", null)
				if m_ref != null:
					slot_lookup[m_ref] = inf
	var _clone_mat := func(src_m: Material) -> Material:
		if not (src_m is ShaderMaterial):
			return src_m
		var pk := str(src_m.get_instance_id())
		var sm: ShaderMaterial
		if _mat_pool.has(pk):
			sm = _mat_pool[pk] as ShaderMaterial
		else:
			sm = (src_m as ShaderMaterial).duplicate() as ShaderMaterial
			_mat_pool[pk] = sm
		var inf: Dictionary = slot_lookup.get(src_m, {}) as Dictionary
		var slot_k := String(inf.get("slot_kind", "palette"))
		sm.set_shader_parameter("xray_active", false)
		sm.set_shader_parameter("xray_front_cutaway", false)
		sm.set_shader_parameter("indoor_gi_active", false)
		sm.set_shader_parameter("indoor_win_count", 0)
		sm.set_shader_parameter("wind_sway", false)
		sm.set_shader_parameter("shadow_floor", 0.36)
		sm.set_shader_parameter("time_of_day_shade_bias", 0.0)
		sm.set_shader_parameter("night_tint", Color.WHITE)
		sm.set_shader_parameter("emissive_strength", 0.45 if slot_k == "glass" else 0.0)
		return sm

	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.material_override is ShaderMaterial:
				mi.material_override = _clone_mat.call(mi.material_override) as Material
			if mi.mesh != null:
				for si in range(mi.mesh.get_surface_count()):
					var ov: Material = mi.get_surface_override_material(si)
					if ov is ShaderMaterial:
						mi.set_surface_override_material(si, _clone_mat.call(ov) as Material)
		for ch in cur.get_children():
			stack.append(ch)


func _make_board_material(col: Color, use_vcol: bool = false) -> ShaderMaterial:
	if _board_shader == null:
		_board_shader = Shader.new()
		_board_shader.code = """shader_type spatial;
render_mode ambient_light_disabled, specular_disabled, cull_back;
uniform vec4 base_col : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform bool use_vcol = false;
void fragment() {
	ALBEDO = use_vcol ? COLOR.rgb : base_col.rgb;
}
void light() {
	float ndl = 0.24 + 0.76 * max(dot(NORMAL, LIGHT), 0.0);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float sh = mix(0.71, 1.0, clamp(ATTENUATION, 0.0, 1.0));
	DIFFUSE_LIGHT += LIGHT_COLOR * (ndl * sh * 1.03);
#else
	float sh = mix(0.48, 1.0, clamp(ATTENUATION, 0.0, 1.0));
	DIFFUSE_LIGHT += LIGHT_COLOR * (ndl * sh * 0.90);
#endif
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = _board_shader
	sm.set_shader_parameter("base_col", col)
	sm.set_shader_parameter("use_vcol", use_vcol)
	return sm


func _rebuild_grid_board_if_needed() -> void:
	if _board_holder == null:
		return
	var sig := "%d|%s|%d" % [_dim, _mount_mode, _sym_mode]
	if sig == _last_board_sig:
		return
	_last_board_sig = sig
	for ch in _board_holder.get_children():
		_board_holder.remove_child(ch)
		ch.queue_free()

	var cm := IsleCustomWoodcraftScript.studio_cell_m(_dim)
	var org := IsleCustomWoodcraftScript.studio_grid_origin(_dim, cm)
	var z_lim := IsleCustomWoodcraftScript.active_z_limit(_dim, _mount_mode)
	var span_x := float(_dim) * cm
	var span_z := float(z_lim) * cm
	var center_z := org.z + span_z * 0.5

	# Carpenter Workbench Base Slab
	var base_mi := MeshInstance3D.new()
	var base_box := BoxMesh.new()
	base_box.size = Vector3(span_x + 0.10, 0.055, span_z + 0.10)
	base_mi.mesh = base_box
	base_mi.material_override = _make_board_material(Color("#C4B396"), false)
	base_mi.position = Vector3(0.0, -0.030, center_z)
	_board_holder.add_child(base_mi)

	# Front Coral Orientation Strip ("正面" +Z indicator on turntable)
	var front_mi := MeshInstance3D.new()
	var front_box := BoxMesh.new()
	front_box.size = Vector3(span_x * 0.48, 0.024, 0.036)
	front_mi.mesh = front_box
	front_mi.material_override = _make_board_material(Color("#EA865A"), false)
	front_mi.position = Vector3(0.0, -0.008, org.z + span_z + 0.032)
	_board_holder.add_child(front_mi)

	# Checkerboard Floor Cells via Vertex-Colored SurfaceTool
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c_even := Color("#EAE2CE")
	var c_odd := Color("#DCD2BA")
	for iz in range(z_lim):
		for ix in range(_dim):
			var col := c_even if ((ix + iz) % 2 == 0) else c_odd
			var x0 := org.x + float(ix) * cm + 0.003
			var x1 := org.x + float(ix + 1) * cm - 0.003
			var z0 := org.z + float(iz) * cm + 0.003
			var z1 := org.z + float(iz + 1) * cm - 0.003
			_st_add_quad(st, Vector3(x0, 0.0, z0), Vector3(x1, 0.0, z0), Vector3(x1, 0.0, z1), Vector3(x0, 0.0, z1), Vector3.UP, col)

	# Symmetry Guide Lines on Floor
	if _sym_mode >= 1:
		var sx0 := -0.009
		var sx1 := 0.009
		_st_add_quad(st, Vector3(sx0, 0.002, org.z), Vector3(sx1, 0.002, org.z), Vector3(sx1, 0.002, org.z + span_z), Vector3(sx0, 0.002, org.z + span_z), Vector3.UP, Color("#5FB87A"))
	if _sym_mode >= 2 and _mount_mode != "wall":
		var sz0 := center_z - 0.009
		var sz1 := center_z + 0.009
		_st_add_quad(st, Vector3(org.x, 0.002, sz0), Vector3(org.x + span_x, 0.002, sz0), Vector3(org.x + span_x, 0.002, sz1), Vector3(org.x, 0.002, sz1), Vector3.UP, Color("#5A9EC8"))

	# In Wall Mode: Wainscoting Vertical Grid Plane at z = org.z (iz = 0 back wall)
	if _mount_mode == "wall":
		var span_y := float(_dim) * cm
		var wall_mi := MeshInstance3D.new()
		var wall_box := BoxMesh.new()
		wall_box.size = Vector3(span_x + 0.10, span_y + 0.08, 0.045)
		wall_mi.mesh = wall_box
		wall_mi.material_override = _make_board_material(Color("#CEC3AC"), false)
		wall_mi.position = Vector3(0.0, span_y * 0.5, org.z - 0.026)
		_board_holder.add_child(wall_mi)

		var cw_even := Color("#F4EFE2")
		var cw_odd := Color("#E6DEC9")
		for iy in range(_dim):
			for ix in range(_dim):
				var wc := cw_even if ((ix + iy) % 2 == 0) else cw_odd
				var wx0 := org.x + float(ix) * cm + 0.003
				var wx1 := org.x + float(ix + 1) * cm - 0.003
				var wy0 := float(iy) * cm + 0.003
				var wy1 := float(iy + 1) * cm - 0.003
				var wz := org.z - 0.001
				_st_add_quad(st, Vector3(wx0, wy1, wz), Vector3(wx1, wy1, wz), Vector3(wx1, wy0, wz), Vector3(wx0, wy0, wz), Vector3(0, 0, 1), wc)

	var grid_mi := MeshInstance3D.new()
	grid_mi.mesh = st.commit()
	grid_mi.material_override = _make_board_material(Color.WHITE, true)
	grid_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_board_holder.add_child(grid_mi)


func _st_add_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, n: Vector3, col: Color) -> void:
	st.set_color(col)
	st.set_normal(n)
	st.add_vertex(v0)
	st.set_color(col)
	st.set_normal(n)
	st.add_vertex(v1)
	st.set_color(col)
	st.set_normal(n)
	st.add_vertex(v2)
	st.set_color(col)
	st.set_normal(n)
	st.add_vertex(v0)
	st.set_color(col)
	st.set_normal(n)
	st.add_vertex(v2)
	st.set_color(col)
	st.set_normal(n)
	st.add_vertex(v3)


func _update_camera_transform() -> void:
	var cm := IsleCustomWoodcraftScript.studio_cell_m(_dim)
	var z_lim := IsleCustomWoodcraftScript.active_z_limit(_dim, _mount_mode)
	var org := IsleCustomWoodcraftScript.studio_grid_origin(_dim, cm)
	var center_z := org.z + float(z_lim) * cm * 0.5
	var focus_y := float(_dim) * cm * (0.46 if _mount_mode == "wall" else 0.36)
	_cam_focus = Vector3(0.0, focus_y, center_z)

	var aspect := maxf(0.85, _stage_rect.size.x / maxf(1.0, _stage_rect.size.y)) if _stage_rect.has_area() else 1.25
	var full_span := float(_dim) * cm
	var base_ortho := maxf(full_span * 1.34, (full_span * 1.48) / aspect)
	_cam_ortho_size = clampf(base_ortho / clampf(_cam_zoom_mul, 0.65, 1.75), 0.72, 4.6)

	if _studio_cam != null:
		_studio_cam.size = _cam_ortho_size
		var basis_d := _compute_camera_basis()
		var cam_pos: Vector3 = basis_d["pos"] as Vector3
		var up_ref := Vector3(0.0, 0.0, -1.0) if _cam_pitch_deg > 84.0 else Vector3.UP
		_studio_cam.look_at_from_position(cam_pos, _cam_focus, up_ref)


func _compute_camera_basis() -> Dictionary:
	var yaw_r := deg_to_rad(_cam_yaw_deg)
	var pitch_r := deg_to_rad(clampf(_cam_pitch_deg, 6.0, 82.0))
	var dist := 14.0
	var cam_pos := _cam_focus + Vector3(
		sin(yaw_r) * cos(pitch_r) * dist,
		sin(pitch_r) * dist,
		cos(yaw_r) * cos(pitch_r) * dist
	)
	var fwd := (_cam_focus - cam_pos).normalized()
	var right := fwd.cross(Vector3.UP)
	if right.length_squared() < 1e-6:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	var up_v := right.cross(fwd).normalized()
	return {"pos": cam_pos, "fwd": fwd, "right": right, "up": up_v}


func project_stage_ray(ui_pos: Vector2) -> Dictionary:
	if not _stage_rect.has_area():
		return {"ok": false}
	var basis_d := _compute_camera_basis()
	var cam_pos: Vector3 = basis_d["pos"] as Vector3
	var fwd: Vector3 = basis_d["fwd"] as Vector3
	var right: Vector3 = basis_d["right"] as Vector3
	var up_v: Vector3 = basis_d["up"] as Vector3

	var uv := (ui_pos - _stage_rect.position) / _stage_rect.size
	var nx := uv.x * 2.0 - 1.0
	var ny := 1.0 - uv.y * 2.0
	var aspect := _stage_rect.size.x / maxf(1.0, _stage_rect.size.y)
	var ortho_h := _cam_ortho_size
	var ortho_w := ortho_h * aspect
	var ro := cam_pos + right * (nx * ortho_w * 0.5) + up_v * (ny * ortho_h * 0.5)
	return {"ok": true, "origin": ro, "dir": fwd}


func project_world_to_stage(world_pt: Vector3) -> Vector2:
	if not _stage_rect.has_area():
		return Vector2.ZERO
	var basis_d := _compute_camera_basis()
	var cam_pos: Vector3 = basis_d["pos"] as Vector3
	var right: Vector3 = basis_d["right"] as Vector3
	var up_v: Vector3 = basis_d["up"] as Vector3
	var aspect := _stage_rect.size.x / maxf(1.0, _stage_rect.size.y)
	var ortho_h := _cam_ortho_size
	var ortho_w := ortho_h * aspect
	var rel := world_pt - cam_pos
	var u := (rel.dot(right) / maxf(0.01, ortho_w * 0.5)) * 0.5 + 0.5
	var v := 0.5 - (rel.dot(up_v) / maxf(0.01, ortho_h * 0.5)) * 0.5
	return _stage_rect.position + Vector2(u * _stage_rect.size.x, v * _stage_rect.size.y)


func _refresh_stage_and_payload(force_vp: bool = false) -> void:
	## Lightweight live preview: builds ONLY the stage preview mesh + fast draft cost/footprint!
	## Full S0-S7 validation & 32x32 PNG bake (`compile_voxel_studio`) run strictly on craft commit.
	_ensure_catalog()
	_stage_preview = IsleCustomWoodcraftScript.build_studio_stage_preview(_grid, _dim, _mount_mode, _flower_id, db)
	_payload_dirty = true
	_draft_ok = bool(_stage_preview.get("ok", false))
	_draft_filled = int(_stage_preview.get("filled_count", IsleCustomWoodcraftScript.count_filled_cells(_grid)))
	if _draft_ok:
		_draft_cost = _stage_preview.get("cost", {}) as Dictionary
		_draft_place = String(_stage_preview.get("place", "floor"))
		var ext: Vector3 = _stage_preview.get("extents", Vector3.ONE) as Vector3
		_draft_fp = IsleCustomWoodcraftScript.compute_half_cell_footprint({"size": [ext.x, ext.y, ext.z]}, _draft_place)
	else:
		_draft_cost = {}
		_draft_place = "wall" if _mount_mode == "wall" else "floor"
		_draft_fp = [2, 2]

	if DisplayServer.get_name() == "headless":
		_cpu_preview_tex = null
		return

	_ensure_studio_viewport()
	if _studio_vp == null or _model_holder == null:
		return
	var vp_w := maxi(160, int(round(_stage_rect.size.x))) if _stage_rect.has_area() else 420
	var vp_h := maxi(120, int(round(_stage_rect.size.y))) if _stage_rect.has_area() else 320
	if _studio_vp.size != Vector2i(vp_w, vp_h):
		_studio_vp.size = Vector2i(vp_w, vp_h)

	_rebuild_grid_board_if_needed()
	_update_camera_transform()

	for ch in _model_holder.get_children():
		_model_holder.remove_child(ch)
		ch.queue_free()

	if catalog != null and _draft_ok:
		var bp_stage: Dictionary = _stage_preview.get("bp", {}) as Dictionary
		var pkg: Dictionary = UgcBuilder.instantiate_ugc_node(catalog, bp_stage, 101, {}, {}, false)
		var inst: Node3D = pkg.get("node", null) as Node3D
		if inst != null:
			_isolate_preview_materials(inst)
			_model_holder.add_child(inst)

	_rebuild_ghost_meshes(force_vp)
	_request_vp_render()


func _mark_stage_mesh_dirty() -> void:
	_stage_mesh_dirty = true
	_payload_dirty = true
	set_process(true)


func _rebuild_compiled_payload_if_needed() -> void:
	if not _payload_dirty:
		return
	_payload_dirty = false
	_ensure_catalog()
	if catalog == null:
		_active_payload = {"ok": false, "reason": "catalog_missing"}
		return
	_active_payload = IsleCustomWoodcraftScript.compile_voxel_studio(
		catalog, _grid, _dim, _mount_mode, _custom_name_text, _resolve_author_name(), _flower_id, db
	)


func _request_vp_render() -> void:
	if _studio_vp != null and DisplayServer.get_name() != "headless":
		_studio_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_studio_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _collect_ghost_cells() -> Dictionary:
	## Returns {"mode": "add"|"carve"|"paint"|"none", "items": [{cell: Vector3i, rot_q: int, shape_id: int}]}
	if _sketchbook_open or not bool(_hover_hit.get("hit", false)):
		if _tool_id == "beam" and _left_sculpting and _beam_start_cell.x >= 0 and _beam_end_cell.x >= 0:
			return _build_beam_ghost_items()
		return {"mode": "none", "items": []}

	if _tool_id == "beam" and _left_sculpting and _beam_start_cell.x >= 0 and _beam_end_cell.x >= 0:
		return _build_beam_ghost_items()

	var kind := String(_hover_hit.get("kind", ""))
	if _tool_id in ["add", "beam"]:
		if not bool(_hover_hit.get("place_valid", false)):
			return {"mode": "none", "items": []}
		var pc: Vector3i = _hover_hit["place_cell"] as Vector3i
		var pls := IsleCustomWoodcraftScript.resolve_symmetry_Placements(pc, _mat_id, _shape_id, _rot_q, _dim, _sym_mode, _mount_mode)
		var items: Array[Dictionary] = []
		for pl in pls:
			var cc: Vector3i = pl["cell"] as Vector3i
			if _grid[IsleCustomWoodcraftScript.vox_idx_dim(cc.x, cc.y, cc.z, _dim)] == 0:
				items.append({"cell": cc, "rot_q": int(pl["rot_q"]), "shape_id": _shape_id})
		return {"mode": "add", "items": items}

	if kind != "voxel":
		return {"mode": "none", "items": []}
	var hv: Vector3i = _hover_hit["voxel"] as Vector3i

	if _tool_id == "carve":
		var pls_c := IsleCustomWoodcraftScript.resolve_symmetry_Placements(hv, 0, IsleCustomWoodcraftScript.SHAPE_BOX, 0, _dim, _sym_mode, _mount_mode)
		var items_c: Array[Dictionary] = []
		for plc in pls_c:
			var cc2: Vector3i = plc["cell"] as Vector3i
			if _grid[IsleCustomWoodcraftScript.vox_idx_dim(cc2.x, cc2.y, cc2.z, _dim)] > 0:
				items_c.append({"cell": cc2, "rot_q": 0, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX, "inflate": 1.06})
		return {"mode": "carve", "items": items_c}

	if _tool_id == "extrude":
		var fn: Vector3i = _hover_hit.get("normal", Vector3i.UP) as Vector3i
		var dst_e := hv + fn
		if IsleCustomWoodcraftScript.in_studio_bounds(dst_e, _dim, _mount_mode):
			var sv := _grid[IsleCustomWoodcraftScript.vox_idx_dim(hv.x, hv.y, hv.z, _dim)]
			var sh_e := IsleCustomWoodcraftScript.unpack_shape(sv)
			var rq_e := IsleCustomWoodcraftScript.unpack_rot(sv)
			var pls_e := IsleCustomWoodcraftScript.resolve_symmetry_Placements(dst_e, _mat_id, sh_e, rq_e, _dim, _sym_mode, _mount_mode)
			var items_e: Array[Dictionary] = []
			for ple in pls_e:
				items_e.append({"cell": ple["cell"], "rot_q": int(ple["rot_q"]), "shape_id": sh_e})
			return {"mode": "add", "items": items_e}
		return {"mode": "carve", "items": [{"cell": hv, "rot_q": 0, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX, "inflate": 1.06}]}

	# bucket or pick
	return {"mode": "paint", "items": [{"cell": hv, "rot_q": 0, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX, "inflate": 1.05}]}


func _build_beam_ghost_items() -> Dictionary:
	var pts := IsleCustomWoodcraftScript.compute_3d_line_cells(_beam_start_cell, _beam_end_cell)
	var seen: Dictionary = {}
	var items: Array[Dictionary] = []
	for pt in pts:
		var pls := IsleCustomWoodcraftScript.resolve_symmetry_Placements(pt, _mat_id, _shape_id, _rot_q, _dim, _sym_mode, _mount_mode)
		for pl in pls:
			var cc: Vector3i = pl["cell"] as Vector3i
			var k := "%d,%d,%d" % [cc.x, cc.y, cc.z]
			if seen.has(k):
				continue
			seen[k] = true
			items.append({"cell": cc, "rot_q": int(pl["rot_q"]), "shape_id": _shape_id})
	return {"mode": "add", "items": items}


func _rebuild_ghost_meshes(force: bool = false) -> void:
	if _ghost_holder == null or DisplayServer.get_name() == "headless":
		return
	var ginfo := _collect_ghost_cells()
	var mode_s := String(ginfo.get("mode", "none"))
	var items: Array = ginfo.get("items", []) as Array
	var sig_parts: PackedStringArray = PackedStringArray([mode_s, str(_dim)])
	for it in items:
		var id_d := it as Dictionary
		var c: Vector3i = id_d["cell"] as Vector3i
		sig_parts.append("%d_%d_%d_%d_%d" % [c.x, c.y, c.z, int(id_d.get("shape_id", 0)), int(id_d.get("rot_q", 0))])
	var sig := "|".join(sig_parts)
	if not force and sig == _last_ghost_sig:
		return
	_last_ghost_sig = sig

	for ch in _ghost_holder.get_children():
		_ghost_holder.remove_child(ch)
		ch.queue_free()

	if mode_s == "none" or items.is_empty():
		_request_vp_render()
		return

	var cm := IsleCustomWoodcraftScript.studio_cell_m(_dim)
	var gmat: StandardMaterial3D = _ghost_mat_add if mode_s == "add" else (_ghost_mat_carve if mode_s == "carve" else _ghost_mat_paint)
	for it2 in items:
		var gd := it2 as Dictionary
		var gc: Vector3i = gd["cell"] as Vector3i
		var g_shape := int(gd.get("shape_id", 0))
		var g_rot := int(gd.get("rot_q", 0))
		var inf := float(gd.get("inflate", 1.01))
		var mi := MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.material_override = gmat
		if g_shape == IsleCustomWoodcraftScript.SHAPE_CYL and mode_s == "add":
			var cyl := CylinderMesh.new()
			cyl.top_radius = cm * 0.45 * inf
			cyl.bottom_radius = cm * 0.45 * inf
			cyl.height = cm * inf
			cyl.radial_segments = 10
			mi.mesh = cyl
		elif g_shape == IsleCustomWoodcraftScript.SHAPE_WEDGE and mode_s == "add":
			var pm := PrismMesh.new()
			pm.left_to_right = 0.0
			pm.size = Vector3(cm * inf, cm * inf, cm * inf)
			mi.mesh = pm
			var yaw_w := 0.0
			match g_rot:
				0: yaw_w = -90.0
				1: yaw_w = 0.0
				2: yaw_w = 90.0
				3: yaw_w = 180.0
			mi.rotation_degrees = Vector3(0.0, yaw_w, 0.0)
		else:
			var bm := BoxMesh.new()
			bm.size = Vector3(cm * inf, cm * inf, cm * inf)
			mi.mesh = bm
		mi.position = IsleCustomWoodcraftScript.studio_cell_center(gc, _dim)
		_ghost_holder.add_child(mi)
	_request_vp_render()


# ==============================================================================
# 3. Direct 3D Stage Raycast & Coplanar Sculpting Input Handling
# ==============================================================================
func _update_stage_hover(ui_pos: Vector2) -> void:
	if not _stage_rect.has_point(ui_pos) or _sketchbook_open:
		if bool(_hover_hit.get("hit", false)):
			_hover_hit = {"hit": false}
			_rebuild_ghost_meshes()
			queue_redraw()
		return
	var ray_d := project_stage_ray(ui_pos)
	if not bool(ray_d.get("ok", false)):
		return
	var ro: Vector3 = ray_d["origin"] as Vector3
	var rd: Vector3 = ray_d["dir"] as Vector3
	var nhit := IsleCustomWoodcraftScript.raycast_voxel_grid(_grid, _dim, _mount_mode, ro, rd)
	if nhit != _hover_hit:
		_hover_hit = nhit
		_rebuild_ghost_meshes()
		queue_redraw()


func _intersect_locked_drag_plane(ui_pos: Vector2) -> Vector3i:
	var ray_d := project_stage_ray(ui_pos)
	if not bool(ray_d.get("ok", false)):
		return Vector3i(-1, -1, -1)
	var ro: Vector3 = ray_d["origin"] as Vector3
	var rd: Vector3 = ray_d["dir"] as Vector3
	var cm := IsleCustomWoodcraftScript.studio_cell_m(_dim)
	var org := IsleCustomWoodcraftScript.studio_grid_origin(_dim, cm)
	var z_lim := IsleCustomWoodcraftScript.active_z_limit(_dim, _mount_mode)

	if _drag_plane_normal.y != 0:
		if absf(rd.y) < 1e-5:
			return Vector3i(-1, -1, -1)
		var py_w := org.y + (float(_drag_plane_coord) + 0.5) * cm
		var ty := (py_w - ro.y) / rd.y
		var hit_p := (ro + rd * ty - org) / cm
		var ix := int(floor(hit_p.x))
		var iz := int(floor(hit_p.z))
		if ix >= 0 and ix < _dim and iz >= 0 and iz < z_lim:
			return Vector3i(ix, _drag_plane_coord, iz)
	elif _drag_plane_normal.z != 0:
		if absf(rd.z) < 1e-5:
			return Vector3i(-1, -1, -1)
		var pz_w := org.z + (float(_drag_plane_coord) + 0.5) * cm
		var tz := (pz_w - ro.z) / rd.z
		var hit_pz := (ro + rd * tz - org) / cm
		var ix2 := int(floor(hit_pz.x))
		var iy2 := int(floor(hit_pz.y))
		if ix2 >= 0 and ix2 < _dim and iy2 >= 0 and iy2 < _dim:
			return Vector3i(ix2, iy2, _drag_plane_coord)
	elif _drag_plane_normal.x != 0:
		if absf(rd.x) < 1e-5:
			return Vector3i(-1, -1, -1)
		var px_w := org.x + (float(_drag_plane_coord) + 0.5) * cm
		var tx := (px_w - ro.x) / rd.x
		var hit_px := (ro + rd * tx - org) / cm
		var iy3 := int(floor(hit_px.y))
		var iz3 := int(floor(hit_px.z))
		if iy3 >= 0 and iy3 < _dim and iz3 >= 0 and iz3 < z_lim:
			return Vector3i(_drag_plane_coord, iy3, iz3)
	return Vector3i(-1, -1, -1)


func _begin_stage_left_action(ui_pos: Vector2) -> void:
	_update_stage_hover(ui_pos)
	if not bool(_hover_hit.get("hit", false)):
		return
	var kind := String(_hover_hit.get("kind", ""))
	var fn: Vector3i = _hover_hit.get("normal", Vector3i.UP) as Vector3i
	if fn == Vector3i.ZERO:
		fn = Vector3i.UP

	if _tool_id == "add":
		if not bool(_hover_hit.get("place_valid", false)):
			return
		var pc: Vector3i = _hover_hit["place_cell"] as Vector3i
		_push_undo()
		_left_sculpting = true
		_drag_plane_normal = fn
		_drag_plane_coord = pc.y if fn.y != 0 else (pc.z if fn.z != 0 else pc.x)
		_last_drag_cell = pc
		# Match drag loop & ghost preview: only place into empty cells (never overwrite occupied symmetry mirrors!)
		var pls_a := IsleCustomWoodcraftScript.resolve_symmetry_Placements(pc, _mat_id, _shape_id, _rot_q, _dim, _sym_mode, _mount_mode)
		var placed_n := 0
		for pl_a in pls_a:
			var cc_a: Vector3i = pl_a["cell"] as Vector3i
			var idx_a := IsleCustomWoodcraftScript.vox_idx_dim(cc_a.x, cc_a.y, cc_a.z, _dim)
			if _grid[idx_a] == 0:
				_grid[idx_a] = int(pl_a["packed"])
				placed_n += 1
		if placed_n > 0:
			ValleyPocketUiTheme.play_sfx("cursor", self)
			_refresh_stage_and_payload()
			_update_stage_hover(ui_pos)
			queue_redraw()
		else:
			_undo_stack.pop_back()
		return

	if _tool_id == "beam":
		if not bool(_hover_hit.get("place_valid", false)):
			return
		var pc_b: Vector3i = _hover_hit["place_cell"] as Vector3i
		_left_sculpting = true
		_drag_plane_normal = fn
		_drag_plane_coord = pc_b.y if fn.y != 0 else (pc_b.z if fn.z != 0 else pc_b.x)
		_beam_start_cell = pc_b
		_beam_end_cell = pc_b
		_rebuild_ghost_meshes(true)
		queue_redraw()
		return

	if kind != "voxel":
		return
	var hv: Vector3i = _hover_hit["voxel"] as Vector3i

	if _tool_id == "carve":
		_push_undo()
		_left_sculpting = true
		_drag_plane_normal = fn
		_drag_plane_coord = hv.y if fn.y != 0 else (hv.z if fn.z != 0 else hv.x)
		_last_drag_cell = hv
		if IsleCustomWoodcraftScript.apply_line_stroke(_grid, _dim, _mount_mode, hv, hv, 0, 0, 0, _sym_mode) > 0:
			ValleyPocketUiTheme.play_sfx("close", self)
			_refresh_stage_and_payload()
			_update_stage_hover(ui_pos)
			queue_redraw()
		return

	if _tool_id == "extrude":
		_push_undo()
		var n_ext := IsleCustomWoodcraftScript.apply_pullblox_extrude(_grid, _dim, _mount_mode, hv, fn, false, _sym_mode)
		if n_ext > 0:
			ValleyPocketUiTheme.play_sfx("cursor", self)
			_refresh_stage_and_payload()
			_update_stage_hover(ui_pos)
			queue_redraw()
		else:
			_undo_stack.pop_back()
			_flash_status("已触及格盘边界")
		return

	if _tool_id == "bucket":
		_push_undo()
		var n_fill := IsleCustomWoodcraftScript.apply_flood_paint(_grid, _dim, _mount_mode, hv, _mat_id)
		if n_fill > 0:
			ValleyPocketUiTheme.play_sfx("tab", self)
			_refresh_stage_and_payload()
			queue_redraw()
		else:
			_undo_stack.pop_back()
		return

	if _tool_id == "pick":
		_eyedrop_from_voxel(hv)


func _continue_stage_left_drag(ui_pos: Vector2) -> void:
	if not _left_sculpting:
		return
	var target_c := _intersect_locked_drag_plane(ui_pos)
	if target_c.x < 0:
		return
	if _tool_id == "beam":
		if target_c != _beam_end_cell:
			_beam_end_cell = target_c
			_rebuild_ghost_meshes(true)
			queue_redraw()
		return
	if target_c == _last_drag_cell:
		return
	if _tool_id == "add":
		# Fill only empty cells along the coplanar stroke so existing details aren't overwritten unintentionally
		var pts := IsleCustomWoodcraftScript.compute_3d_line_cells(_last_drag_cell, target_c)
		var changed := 0
		for pt in pts:
			var pls := IsleCustomWoodcraftScript.resolve_symmetry_Placements(pt, _mat_id, _shape_id, _rot_q, _dim, _sym_mode, _mount_mode)
			for pl in pls:
				var cc: Vector3i = pl["cell"] as Vector3i
				var idx := IsleCustomWoodcraftScript.vox_idx_dim(cc.x, cc.y, cc.z, _dim)
				if _grid[idx] == 0:
					_grid[idx] = int(pl["packed"])
					changed += 1
		_last_drag_cell = target_c
		if changed > 0:
			_mark_stage_mesh_dirty()
	elif _tool_id == "carve":
		var chg := IsleCustomWoodcraftScript.apply_line_stroke(_grid, _dim, _mount_mode, _last_drag_cell, target_c, 0, 0, 0, _sym_mode)
		_last_drag_cell = target_c
		if chg > 0:
			_mark_stage_mesh_dirty()


func _finish_stage_left_action(ui_pos: Vector2) -> void:
	if not _left_sculpting:
		return
	_left_sculpting = false
	if _tool_id == "beam" and _beam_start_cell.x >= 0 and _beam_end_cell.x >= 0:
		_push_undo()
		var n_b := IsleCustomWoodcraftScript.apply_line_stroke(_grid, _dim, _mount_mode, _beam_start_cell, _beam_end_cell, _mat_id, _shape_id, _rot_q, _sym_mode)
		_beam_start_cell = Vector3i(-1, -1, -1)
		_beam_end_cell = Vector3i(-1, -1, -1)
		if n_b > 0:
			ValleyPocketUiTheme.play_sfx("cursor", self)
			_refresh_stage_and_payload()
		else:
			_undo_stack.pop_back()
		_rebuild_ghost_meshes(true)
	_update_stage_hover(ui_pos)
	queue_redraw()


func _quick_stage_right_click(ui_pos: Vector2) -> void:
	## Quick RMB without orbit drag: instant single-voxel chisel (or -1 layer inward push when 推拉 tool is active!)
	_update_stage_hover(ui_pos)
	if not bool(_hover_hit.get("hit", false)) or String(_hover_hit.get("kind", "")) != "voxel":
		return
	var hv: Vector3i = _hover_hit["voxel"] as Vector3i
	_push_undo()
	var changed := 0
	if _tool_id == "extrude":
		var fn: Vector3i = _hover_hit.get("normal", Vector3i.UP) as Vector3i
		changed = IsleCustomWoodcraftScript.apply_pullblox_extrude(_grid, _dim, _mount_mode, hv, fn, true, _sym_mode)
	else:
		changed = IsleCustomWoodcraftScript.apply_line_stroke(_grid, _dim, _mount_mode, hv, hv, 0, 0, 0, _sym_mode)
	if changed > 0:
		ValleyPocketUiTheme.play_sfx("close", self)
		_refresh_stage_and_payload()
		_update_stage_hover(ui_pos)
		queue_redraw()
	else:
		_undo_stack.pop_back()


func _eyedrop_from_voxel(hv: Vector3i) -> void:
	if not IsleCustomWoodcraftScript.in_studio_bounds(hv, _dim, _mount_mode):
		return
	var val := _grid[IsleCustomWoodcraftScript.vox_idx_dim(hv.x, hv.y, hv.z, _dim)]
	if val <= 0:
		return
	_mat_id = IsleCustomWoodcraftScript.unpack_mat(val)
	_shape_id = IsleCustomWoodcraftScript.unpack_shape(val)
	_rot_q = IsleCustomWoodcraftScript.unpack_rot(val)
	if _tool_id == "pick":
		_tool_id = "add"
	ValleyPocketUiTheme.play_sfx("tab", self)
	_rebuild_ghost_meshes(true)
	queue_redraw()


# ==============================================================================
# 4. Responsive Multi-Tier Layout (540x360, 660x414, 800x450, 1320x828)
# ==============================================================================
func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier != M.TIER_DESKTOP or vs.y < 520.0)
	var is_tiny := (_tier == M.TIER_TINY)
	var is_large := (vs.x >= 960.0 and vs.y >= 600.0)

	var margin_x := 6.0 if is_tiny else (8.0 if vs.x < 760.0 else (12.0 if not is_large else 22.0))
	var margin_y := 6.0 if vs.y < 430.0 else (10.0 if not is_large else 18.0)
	var pw := minf(vs.x - margin_x * 2.0, 1260.0)
	var ph := minf(vs.y - margin_y * 2.0, 792.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 8.0 if is_tiny else (10.0 if _is_compact else 14.0)
	var hdr_h := 24.0 if _is_compact else 28.0
	var hy := py + pad

	# Header Left: Emblem + Title + Back-to-Recipes button
	var title_end_x := px + pad + (92.0 if is_tiny else 120.0)
	var back_w := 46.0 if is_tiny else 68.0
	_back_recipes_rect = Rect2(title_end_x, hy, back_w, hdr_h)

	# Header Right: Close, Clear, Redo, Undo, Mount, GridDim, Sketchbook
	var hgap := 4.0 if _is_compact else 6.0
	var close_w := 24.0 if is_tiny else 28.0
	var icon_btn_w := 24.0 if is_tiny else 28.0
	var cur_rx := px + pw - pad - close_w
	_close_rect = Rect2(cur_rx, hy, close_w, hdr_h)
	cur_rx -= (icon_btn_w + hgap)
	_clear_btn_rect = Rect2(cur_rx, hy, icon_btn_w, hdr_h)
	cur_rx -= (icon_btn_w + hgap)
	_redo_btn_rect = Rect2(cur_rx, hy, icon_btn_w, hdr_h)
	cur_rx -= (icon_btn_w + hgap)
	_undo_btn_rect = Rect2(cur_rx, hy, icon_btn_w, hdr_h)
	var mount_w := 42.0 if is_tiny else 54.0
	cur_rx -= (mount_w + hgap)
	_mount_btn_rect = Rect2(cur_rx, hy, mount_w, hdr_h)
	var dim_w := 38.0 if is_tiny else 48.0
	cur_rx -= (dim_w + hgap)
	_dim_btn_rect = Rect2(cur_rx, hy, dim_w, hdr_h)
	var sk_w := 50.0 if is_tiny else 68.0
	cur_rx -= (sk_w + hgap)
	_sketch_btn_rect = Rect2(cur_rx, hy, sk_w, hdr_h)

	# 3-Column Studio Workspace Body
	var body_y := hy + hdr_h + (6.0 if _is_compact else 8.0)
	var body_h := py + ph - pad - body_y
	var col_gap := 6.0 if is_tiny else (8.0 if _is_compact else 12.0)
	var inner_w := pw - pad * 2.0

	var left_w := 112.0 if is_tiny else (138.0 if vs.x < 600.0 else (146.0 if not is_large else 214.0))
	var right_w := 136.0 if is_tiny else (156.0 if vs.x < 600.0 else (168.0 if not is_large else 278.0))
	var stage_w := maxf(180.0, inner_w - left_w - right_w - col_gap * 2.0)

	_left_pane_rect = Rect2(px + pad, body_y, left_w, body_h)
	_stage_pane_rect = Rect2(_left_pane_rect.end.x + col_gap, body_y, stage_w, body_h)
	_right_pane_rect = Rect2(_stage_pane_rect.end.x + col_gap, body_y, px + pw - pad - (_stage_pane_rect.end.x + col_gap), body_h)

	# === Left Pane: 6 Tools (2x3) + 5 Shapes & Rotate (2x3) + Symmetry (1 Toggle) + 6-Way Nudge (2x3) ===
	_tool_btn_rects.clear()
	_shape_btn_rects.clear()
	_sym_btn_rects.clear()
	_nudge_btn_rects.clear()

	var lpad := 5.0 if is_tiny else (6.0 if _is_compact else 8.0)
	var lx := _left_pane_rect.position.x + lpad
	var lw := _left_pane_rect.size.x - lpad * 2.0
	var g_sm := 3.0 if _is_compact else 4.0
	var row_h := 23.0 if vs.y < 380.0 else (26.0 if _is_compact else 34.0)
	var half_lw := floorf((lw - g_sm) * 0.5)
	var sym_h := 21.0 if vs.y < 380.0 else (24.0 if _is_compact else 30.0)
	var nd_h := 20.0 if vs.y < 380.0 else (22.0 if _is_compact else 28.0)
	var lv_gap := g_sm
	var l_trail := 0.0
	var l_hdr1 := lpad
	var l_hdr2 := 7.0 if _is_compact else 8.0
	var l_gap_a := 6.0 if _is_compact else 8.0
	var l_gap_b := 6.0 if _is_compact else 8.0
	var l_avail := _left_pane_rect.size.y - lpad
	_left_hdr_visible = false
	var l_rows_h := 6.0 * row_h + sym_h + 2.0 * nd_h
	if l_hdr1 + l_rows_h + 5.0 * lv_gap + l_hdr2 + l_gap_a + l_gap_b > l_avail:
		lv_gap = 2.0
		l_hdr2 = 4.0
		l_gap_a = 4.0
		l_gap_b = 4.0
		var l_fixed := l_hdr1 + 5.0 * lv_gap + l_hdr2 + l_gap_a + l_gap_b
		if l_fixed + l_rows_h > l_avail:
			var l_fit := _fit_row_heights([row_h, sym_h, nd_h], [6.0, 1.0, 2.0], [18.0, 18.0, 18.0], l_avail - l_fixed)
			row_h = l_fit[0]
			sym_h = l_fit[1]
			nd_h = l_fit[2]
	var ly := _left_pane_rect.position.y + l_hdr1

	for ti in range(TOOL_SPECS.size()):
		var col_i := ti % 2
		var row_i := ti / 2
		var bx := lx + float(col_i) * (half_lw + g_sm)
		var bw := half_lw if col_i == 0 else (lx + lw - bx)
		var by := ly + float(row_i) * (row_h + lv_gap)
		_tool_btn_rects.append({"id": String(TOOL_SPECS[ti]["id"]), "rect": Rect2(bx, by, bw, row_h), "spec": TOOL_SPECS[ti]})

	ly += 3.0 * row_h + 2.0 * lv_gap + l_hdr2 + l_trail
	for si in range(6):
		var col_s := si % 2
		var row_s := si / 2
		var sx_b := lx + float(col_s) * (half_lw + g_sm)
		var sw_b := half_lw if col_s == 0 else (lx + lw - sx_b)
		var sy_b := ly + float(row_s) * (row_h + lv_gap)
		var r_s := Rect2(sx_b, sy_b, sw_b, row_h)
		if si < IsleCustomWoodcraftScript.VOXEL_SHAPES.size():
			var sh_d := IsleCustomWoodcraftScript.VOXEL_SHAPES[si]
			_shape_btn_rects.append({"id": int(sh_d["id"]), "rect": r_s, "spec": sh_d})
		else:
			_rot_shape_rect = r_s

	ly += 3.0 * row_h + 2.0 * lv_gap + l_gap_a + l_trail
	var third_lw := floorf((lw - g_sm * 2.0) / 3.0)
	_sym_btn_rects.append({"id": _sym_mode, "rect": Rect2(lx, ly, lw, sym_h)})

	ly += sym_h + l_gap_b
	for ni in range(NUDGE_SPECS.size()):
		var col_n := ni % 3
		var row_n := ni / 3
		var nbx := lx + float(col_n) * (third_lw + g_sm)
		var nbw := third_lw if col_n < 2 else (lx + lw - nbx)
		var nby := ly + float(row_n) * (nd_h + lv_gap)
		_nudge_btn_rects.append({"id": String(NUDGE_SPECS[ni]["id"]), "rect": Rect2(nbx, nby, nbw, nd_h), "spec": NUDGE_SPECS[ni]})

	# === Center Stage Pane: 4 Turntable Controls ([<] [视角] [远近] [>]) + Expansive 3D Turntable + Bottom Functional Status Bar ===
	_cam_btn_rects.clear()
	var spad := 6.0 if _is_compact else 10.0
	var cam_h := 21.0 if _is_compact else 26.0
	var status_h := 20.0 if _is_compact else 24.0
	var sx0 := _stage_pane_rect.position.x + spad
	var sw0 := _stage_pane_rect.size.x - spad * 2.0
	var sy0 := _stage_pane_rect.position.y + spad

	var cam_gap := 3.0 if _is_compact else 4.0
	var side_cw := 22.0 if _is_compact else 26.0
	var mid_tot := maxf(72.0, sw0 - side_cw * 2.0 - cam_gap * 3.0)
	var view_cw := floorf(mid_tot * 0.58)
	var zoom_cw := mid_tot - view_cw
	_cam_btn_rects.append({"id": "rot_l", "rect": Rect2(sx0, sy0, side_cw, cam_h)})
	_cam_btn_rects.append({"id": "view_cycle", "rect": Rect2(sx0 + side_cw + cam_gap, sy0, view_cw, cam_h)})
	_cam_btn_rects.append({"id": "zoom_toggle", "rect": Rect2(sx0 + side_cw + cam_gap + view_cw + cam_gap, sy0, zoom_cw, cam_h)})
	_cam_btn_rects.append({"id": "rot_r", "rect": Rect2(sx0 + sw0 - side_cw, sy0, side_cw, cam_h)})

	var st_top := sy0 + cam_h + 5.0
	var st_bot := _stage_pane_rect.end.y - spad - status_h - 4.0
	_stage_rect = Rect2(sx0, st_top, sw0, maxf(96.0, st_bot - st_top))

	# === Right Pane: 5 Functional Soul Voxels (3+2) + 10 Materials (2x5) + Flower/Author + Name + Cost + Craft CTA ===
	_func_mat_rects.clear()
	_struct_mat_rects.clear()
	var rpad := 5.0 if is_tiny else (6.0 if _is_compact else 8.0)
	var rx := _right_pane_rect.position.x + rpad
	var rw := _right_pane_rect.size.x - rpad * 2.0
	var half_rw := floorf((rw - g_sm) * 0.5)
	var func_h := 21.0 if vs.y < 380.0 else (23.0 if _is_compact else 30.0)
	var mat_h := 19.0 if vs.y < 380.0 else (21.0 if _is_compact else 27.0)
	var mat_vgap := 2.0 if vs.y < 380.0 else (3.0 if _is_compact else 4.0)
	var flw_h := 19.0 if vs.y < 380.0 else (21.0 if _is_compact else 25.0)
	var nm_h := 22.0 if _is_compact else 26.0
	var cta_h := 25.0 if vs.y < 380.0 else (28.0 if _is_compact else 36.0)
	var r_hdr := rpad
	var f_gap := 3.0
	var r_gap_a := 3.0 if _is_compact else 8.0
	var r_gap_b := 3.0 if _is_compact else 6.0
	var r_gap_c := 3.0 if _is_compact else 6.0
	var c_rows_r := 2.0
	var c_rh_r := 18.0
	var r_avail := _right_pane_rect.size.y - rpad
	_right_hdr_visible = false
	_flower_inline = false
	var r_need := r_hdr + 2.0 * (func_h + f_gap) + r_gap_a + 5.0 * (mat_h + mat_vgap) + r_gap_b + flw_h + r_gap_c + nm_h \
		+ r_gap_c + c_rows_r * c_rh_r + (c_rows_r - 1.0) * 2.0 + r_gap_c + cta_h
	if r_need > r_avail:
		_flower_inline = true
		f_gap = 2.0
		r_gap_a = 2.0
		r_gap_b = 2.0
		r_gap_c = 2.0
		mat_vgap = 2.0
		c_rh_r = 14.0
		nm_h = maxf(flw_h, nm_h)
		var r_keys_h := 2.0 * func_h + 5.0 * mat_h + nm_h + cta_h
		var r_fixed := r_hdr + 2.0 * f_gap + r_gap_a + 5.0 * mat_vgap + r_gap_b + r_gap_c * 2.0 + c_rows_r * c_rh_r + (c_rows_r - 1.0) * 2.0
		if r_fixed + r_keys_h > r_avail:
			_right_hdr_visible = false
			r_fixed -= r_hdr - rpad
			r_hdr = rpad
		if r_fixed + r_keys_h > r_avail:
			r_fixed -= c_rh_r + 2.0
			c_rows_r = 1.0
		if r_fixed + r_keys_h > r_avail:
			var r_fit := _fit_row_heights([func_h, mat_h, nm_h, cta_h], [2.0, 5.0, 1.0, 1.0], [18.0, 18.0, 20.0, 18.0], r_avail - r_fixed)
			func_h = r_fit[0]
			mat_h = r_fit[1]
			nm_h = r_fit[2]
			cta_h = r_fit[3]
	var ry := _right_pane_rect.position.y + r_hdr
	# Too narrow for name + labelled flower key: the flower key joins the 2nd functional row (next to 花簇).
	var flower_in_func := _flower_inline and (rw - 56.0 - g_sm) < 84.0

	var func_mats: Array[Dictionary] = []
	for md in IsleCustomWoodcraftScript.VOXEL_MATERIALS:
		if String(md["role"]) == "func":
			func_mats.append(md)
	var func_rows := 2
	for f_idx in range(func_mats.size()):
		var md := func_mats[f_idx]
		var fr := 0 if f_idx < 3 else 1
		var row_cols := 3 if (fr == 0 or flower_in_func) else maxi(1, func_mats.size() - 3)
		var fc := f_idx if fr == 0 else (f_idx - 3)
		var base_fw := floorf((rw - g_sm * float(row_cols - 1)) / float(row_cols))
		var fx := rx + float(fc) * (base_fw + g_sm)
		var fw := base_fw if fc < row_cols - 1 else (rx + rw - fx)
		var fy := ry + float(fr) * (func_h + f_gap)
		_func_mat_rects.append({"id": int(md["id"]), "rect": Rect2(fx, fy, fw, func_h), "spec": md})
	if flower_in_func:
		var ff_w := floorf((rw - g_sm * 2.0) / 3.0)
		var ff_x := rx + float(maxi(0, func_mats.size() - 3)) * (ff_w + g_sm)
		_flower_btn_rect = Rect2(ff_x, ry + func_h + f_gap, rx + rw - ff_x, func_h)

	ry += float(func_rows) * (func_h + f_gap) + r_gap_a
	var s_idx := 0
	for md2 in IsleCustomWoodcraftScript.VOXEL_MATERIALS:
		if String(md2["role"]) != "struct":
			continue
		var sc := s_idx % 2
		var sr := s_idx / 2
		var mx_b := rx + float(sc) * (half_rw + g_sm)
		var mw_b := half_rw if sc == 0 else (rx + rw - mx_b)
		var my_b := ry + float(sr) * (mat_h + mat_vgap)
		_struct_mat_rects.append({"id": int(md2["id"]), "rect": Rect2(mx_b, my_b, mw_b, mat_h), "spec": md2})
		s_idx += 1

	ry += 5.0 * (mat_h + mat_vgap) + r_gap_b
	_craft_btn_rect = Rect2(rx, _right_pane_rect.end.y - rpad - cta_h, rw, cta_h)
	if flower_in_func:
		_name_rect = Rect2(rx, ry, rw, nm_h)
	elif _flower_inline:
		# Name field + flower key share one row; the flower key keeps its short label when the
		# name still fits a 6-character furniture name, otherwise it collapses to the sakura icon.
		var fl_w := 56.0 if (rw - 56.0 - g_sm) >= 84.0 else 26.0
		_name_rect = Rect2(rx, ry, rw - fl_w - g_sm, nm_h)
		_flower_btn_rect = Rect2(_name_rect.end.x + g_sm, ry, rx + rw - (_name_rect.end.x + g_sm), nm_h)
	else:
		_flower_btn_rect = Rect2(rx, ry, rw, flw_h)
		var nm_y := ry + flw_h + r_gap_c
		_name_rect = Rect2(rx, nm_y, rw, nm_h)
	var cost_y := _name_rect.end.y + r_gap_c
	_cost_rect = Rect2(rx, cost_y, rw, maxf(0.0, _craft_btn_rect.position.y - r_gap_c - cost_y))

	# === Sketchbook Drawer Overlay Layout (when open) ===
	_drawer_tab_rects.clear()
	_drawer_item_rects.clear()
	_drawer_save_new_rect = Rect2()
	_drawer_overwrite_rect = Rect2()
	_drawer_close_rect = Rect2()
	_drawer_prev_rect = Rect2()
	_drawer_next_rect = Rect2()
	if _sketchbook_open:
		_drawer_rect = _stage_pane_rect.grow(-4.0)
		var dx := _drawer_rect.position.x + 8.0
		var dy := _drawer_rect.position.y + 8.0
		var dw := _drawer_rect.size.x - 16.0
		var dhdr := 24.0
		_drawer_close_rect = Rect2(dx + dw - 26.0, dy, 26.0, dhdr)
		var tab_w := 76.0 if not is_tiny else 62.0
		_drawer_tab_rects.append({"id": "starter", "label": "官方范例", "rect": Rect2(dx, dy, tab_w, dhdr)})
		_drawer_tab_rects.append({"id": "saved", "label": "我的图纸", "rect": Rect2(dx + tab_w + 4.0, dy, tab_w, dhdr)})

		var list_top := dy + dhdr + 6.0
		if _sketch_tab == "saved":
			var act_h := 22.0
			var half_dw := floorf((dw - 6.0) * 0.5)
			_drawer_save_new_rect = Rect2(dx, list_top, half_dw, act_h)
			_drawer_overwrite_rect = Rect2(dx + half_dw + 6.0, list_top, dw - half_dw - 6.0, act_h)
			list_top += act_h + 6.0

		var pag_h := 22.0
		var list_bot := _drawer_rect.end.y - 8.0 - (pag_h + 4.0 if _sketch_tab == "saved" else 0.0)
		var avail_lh := maxf(60.0, list_bot - list_top)

		if _sketch_tab == "starter":
			var n_st := IsleCustomWoodcraftScript.STARTER_BLUEPRINTS.size()
			var cols_d := 2 if dw >= 460.0 else 1
			var rows_d := int(ceil(float(n_st) / float(cols_d)))
			var card_gap_y := 3.0 if cols_d == 1 else 4.0
			var card_w := floorf((dw - 6.0) * 0.5) if cols_d == 2 else dw
			var card_h := floorf((avail_lh - float(maxi(0, rows_d - 1)) * card_gap_y) / float(maxi(1, rows_d)))
			for bi in range(n_st):
				var bc := bi % cols_d
				var br := bi / cols_d
				var bx_d := dx + float(bc) * (card_w + 6.0)
				var bw_d := card_w if (cols_d == 1 or bc == 0) else (dx + dw - bx_d)
				var by_d := list_top + float(br) * (card_h + card_gap_y)
				_drawer_item_rects.append({
					"kind": "starter",
					"id": String(IsleCustomWoodcraftScript.STARTER_BLUEPRINTS[bi]["id"]),
					"rect": Rect2(bx_d, by_d, bw_d, card_h),
					"spec": IsleCustomWoodcraftScript.STARTER_BLUEPRINTS[bi],
				})
		else:
			var saved_list := _get_saved_sketches()
			var per_p := 4
			var tot_p := maxi(1, int(ceil(float(saved_list.size()) / float(per_p))))
			_sketch_page = clampi(_sketch_page, 0, tot_p - 1)
			var row_sh := minf(34.0, floorf((avail_lh - 12.0) / float(per_p)))
			for i_s in range(per_p):
				var gi := _sketch_page * per_p + i_s
				if gi >= saved_list.size():
					break
				var sk_d := saved_list[gi]
				var ry_s := list_top + float(i_s) * (row_sh + 4.0)
				var del_w := 38.0
				var load_r := Rect2(dx, ry_s, dw - del_w - 4.0, row_sh)
				var del_r := Rect2(load_r.end.x + 4.0, ry_s, del_w, row_sh)
				_drawer_item_rects.append({
					"kind": "saved",
					"id": String(sk_d.get("id", "")),
					"rect": load_r,
					"del_rect": del_r,
					"spec": sk_d,
				})
			var py_pag := _drawer_rect.end.y - 8.0 - pag_h
			_drawer_prev_rect = Rect2(dx, py_pag, 52.0, pag_h)
			_drawer_next_rect = Rect2(dx + dw - 52.0, py_pag, 52.0, pag_h)


static func _fit_row_heights(bases: Array, counts: Array, mins: Array, avail: float) -> Array[float]:
	## Proportionally shrinks row heights so sum(base * count) fits avail, never below each row's min.
	var total := 0.0
	for i in range(bases.size()):
		total += float(bases[i]) * float(counts[i])
	var k := clampf(avail / maxf(1.0, total), 0.0, 1.0)
	var out: Array[float] = []
	for i in range(bases.size()):
		out.append(maxf(float(mins[i]), floorf(float(bases[i]) * k)))
	return out


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [
		_panel_rect, _back_recipes_rect, _sketch_btn_rect, _dim_btn_rect, _mount_btn_rect,
		_undo_btn_rect, _redo_btn_rect, _clear_btn_rect, _close_rect,
		_left_pane_rect, _stage_pane_rect, _stage_rect, _right_pane_rect,
		_rot_shape_rect, _flower_btn_rect, _name_rect, _craft_btn_rect,
	]
	var interactive: Array[Rect2] = [
		_back_recipes_rect, _sketch_btn_rect, _dim_btn_rect, _mount_btn_rect,
		_undo_btn_rect, _redo_btn_rect, _clear_btn_rect, _close_rect,
		_stage_rect, _rot_shape_rect, _flower_btn_rect, _name_rect, _craft_btn_rect,
	]
	for arr in [_tool_btn_rects, _shape_btn_rects, _sym_btn_rects, _nudge_btn_rects, _cam_btn_rects, _func_mat_rects, _struct_mat_rects]:
		for item in arr:
			var r: Rect2 = (item as Dictionary)["rect"] as Rect2
			rects.append(r)
			interactive.append(r)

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
		"stage_rect": _stage_rect,
	}


# ==============================================================================
# 5. GUI Input & Shortcut Handling
# ==============================================================================
func _hit_keycap_key(pt: Vector2) -> String:
	if _close_rect.has_point(pt): return "close"
	if _back_recipes_rect.has_point(pt): return "back_recipes"
	if _sketch_btn_rect.has_point(pt): return "sketchbook"
	if _dim_btn_rect.has_point(pt): return "dim"
	if _mount_btn_rect.has_point(pt): return "mount"
	if _undo_btn_rect.has_point(pt): return "undo"
	if _redo_btn_rect.has_point(pt): return "redo"
	if _clear_btn_rect.has_point(pt): return "clear"
	if _sketchbook_open and _drawer_rect.has_point(pt):
		if _drawer_close_rect.has_point(pt): return "drw_close"
		for dt in _drawer_tab_rects:
			if (dt["rect"] as Rect2).has_point(pt): return "drw_tab_" + String(dt["id"])
		if _drawer_save_new_rect.has_area() and _drawer_save_new_rect.has_point(pt): return "drw_save_new"
		if _drawer_overwrite_rect.has_area() and _drawer_overwrite_rect.has_point(pt): return "drw_overwrite"
		if _drawer_prev_rect.has_area() and _drawer_prev_rect.has_point(pt): return "drw_prev"
		if _drawer_next_rect.has_area() and _drawer_next_rect.has_point(pt): return "drw_next"
		for idx_d in range(_drawer_item_rects.size()):
			var di := _drawer_item_rects[idx_d]
			if di.has("del_rect") and (di["del_rect"] as Rect2).has_point(pt):
				return "drw_del_%d" % idx_d
			if (di["rect"] as Rect2).has_point(pt):
				return "drw_item_%d" % idx_d
		return ""
	for td in _tool_btn_rects:
		if (td["rect"] as Rect2).has_point(pt): return "tool_" + String(td["id"])
	for sd in _shape_btn_rects:
		if (sd["rect"] as Rect2).has_point(pt): return "shape_%d" % int(sd["id"])
	if _rot_shape_rect.has_point(pt): return "rot_shape"
	for smd in _sym_btn_rects:
		if (smd["rect"] as Rect2).has_point(pt): return "sym_cycle"
	for nd in _nudge_btn_rects:
		if (nd["rect"] as Rect2).has_point(pt): return "nudge_" + String(nd["id"])
	for cd in _cam_btn_rects:
		if (cd["rect"] as Rect2).has_point(pt): return "cam_" + String(cd["id"])
	for fmd in _func_mat_rects:
		if (fmd["rect"] as Rect2).has_point(pt): return "mat_%d" % int(fmd["id"])
	for smd2 in _struct_mat_rects:
		if (smd2["rect"] as Rect2).has_point(pt): return "mat_%d" % int(smd2["id"])
	if _flower_btn_rect.has_point(pt): return "flower"
	if _craft_btn_rect.has_point(pt): return "craft_cta"
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or _craft_anim_t >= 0.0:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if _name_edit != null and _name_edit.has_focus():
				if ke.keycode == KEY_ESCAPE:
					_name_edit.release_focus()
					get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_ESCAPE:
				if _sketchbook_open:
					_sketchbook_open = false
					_compute_layout()
					queue_redraw()
				else:
					close_modal()
				get_viewport().set_input_as_handled()
			elif ke.keycode == KEY_R:
				_rotate_active_shape()
				get_viewport().set_input_as_handled()
			elif ke.keycode == KEY_Z and (ke.ctrl_pressed or ke.meta_pressed):
				if ke.shift_pressed:
					_do_redo()
				else:
					_do_undo()
				get_viewport().set_input_as_handled()
			elif ke.keycode == KEY_Y and (ke.ctrl_pressed or ke.meta_pressed):
				_do_redo()
				get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not is_open or _craft_anim_t >= 0.0:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if (_orbit_dragging or _right_pressing) and (mm.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE)) == 0:
			_orbit_dragging = false
			_right_pressing = false
		if _left_sculpting and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_finish_stage_left_action(mm.position)
			return
		if _orbit_dragging or (_right_pressing and mm.position.distance_to(_orbit_press_pos) >= 5.0):
			_orbit_dragging = true
			var dpos := mm.position - _orbit_last_pos
			_orbit_last_pos = mm.position
			_cam_preset = "free"
			_cam_yaw_deg = fposmod(_cam_yaw_deg - dpos.x * 0.65 + 180.0, 360.0) - 180.0
			_cam_pitch_deg = clampf(_cam_pitch_deg + dpos.y * 0.45, 6.0, 82.0)
			_update_camera_transform()
			_request_vp_render()
			queue_redraw()
			return
		if _left_sculpting:
			_continue_stage_left_drag(mm.position)
			return
		_update_stage_hover(mm.position)
		if _kstate.set_hover(_hit_keycap_key(mm.position), self):
			queue_redraw()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if _name_edit != null and _name_edit.has_focus() and not _name_rect.has_point(mb.position):
			_name_edit.release_focus()

		if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if _stage_rect.has_point(mb.position) and not _sketchbook_open:
				var factor := 1.10 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else (1.0 / 1.10)
				_cam_zoom_mul = clampf(_cam_zoom_mul * factor, 0.65, 1.75)
				_update_camera_transform()
				_request_vp_render()
				queue_redraw()
				accept_event()
			return

		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed and _stage_rect.has_point(mb.position) and not _sketchbook_open:
				_update_stage_hover(mb.position)
				if bool(_hover_hit.get("hit", false)) and String(_hover_hit.get("kind", "")) == "voxel":
					_eyedrop_from_voxel(_hover_hit["voxel"] as Vector3i)
				else:
					_orbit_dragging = true
					_orbit_press_pos = mb.position
					_orbit_last_pos = mb.position
			elif not mb.pressed:
				_orbit_dragging = false
			accept_event()
			return

		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				if _stage_rect.has_point(mb.position) and not _sketchbook_open:
					_right_pressing = true
					_orbit_dragging = false
					_orbit_press_pos = mb.position
					_orbit_last_pos = mb.position
			else:
				if _right_pressing and not _orbit_dragging and _stage_rect.has_point(mb.position) and not _sketchbook_open:
					_quick_stage_right_click(mb.position)
				_right_pressing = false
				_orbit_dragging = false
			accept_event()
			return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if not mb.pressed:
				if _left_sculpting:
					_finish_stage_left_action(mb.position)
				if _kstate.set_pressed(""):
					queue_redraw()
				return

			if not _panel_rect.has_point(mb.position):
				close_modal()
				accept_event()
				return

			# Stage Direct 3D Sculpting Click
			if not _sketchbook_open and _stage_rect.has_point(mb.position):
				_begin_stage_left_action(mb.position)
				accept_event()
				return

			var hk := _hit_keycap_key(mb.position)
			_kstate.set_pressed(hk)
			if not hk.is_empty():
				_handle_button_click(hk)
				queue_redraw()
				accept_event()


func _rotate_active_shape() -> void:
	_rot_q = posmod(_rot_q + 1, 4)
	ValleyPocketUiTheme.play_sfx("cursor", self)
	_rebuild_ghost_meshes(true)
	queue_redraw()


func _handle_button_click(hk: String) -> void:
	match hk:
		"close":
			close_modal()
			return
		"back_recipes":
			back_to_recipes_requested.emit()
			return
		"sketchbook":
			_sketchbook_open = not _sketchbook_open
			_compute_layout()
			_rebuild_ghost_meshes(true)
			ValleyPocketUiTheme.play_sfx("tab", self)
			return
		"dim":
			_push_undo()
			var next_d := 12 if _dim == 8 else (16 if _dim == 12 else 8)
			_grid = IsleCustomWoodcraftScript.resize_grid_preserving_center(_grid, _dim, next_d, _mount_mode)
			_dim = next_d
			_last_board_sig = ""
			_last_ghost_sig = ""
			_refresh_stage_and_payload(true)
			_flash_status("已切换至 %d×%d×%d 格盘" % [_dim, _dim, _dim])
			ValleyPocketUiTheme.play_sfx("tab", self)
			return
		"mount":
			_push_undo()
			_mount_mode = "wall" if _mount_mode == "ground" else "ground"
			if _mount_mode == "wall" and _sym_mode == 2:
				_sym_mode = 1
			_grid = IsleCustomWoodcraftScript.clamp_grid_to_mount(_grid, _dim, _mount_mode)
			if _mount_mode == "wall":
				_cam_yaw_deg = -16.0
				_cam_pitch_deg = 16.0
			else:
				_cam_yaw_deg = -32.0
				_cam_pitch_deg = 26.0
			_last_board_sig = ""
			_last_ghost_sig = ""
			_refresh_stage_and_payload(true)
			_flash_status("已切换为壁挂模式" if _mount_mode == "wall" else "已切换为地面与桌面模式")
			ValleyPocketUiTheme.play_sfx("tab", self)
			return
		"undo":
			_do_undo()
			return
		"redo":
			_do_redo()
			return
		"clear":
			if IsleCustomWoodcraftScript.count_filled_cells(_grid) > 0:
				_push_undo()
				_grid = IsleCustomWoodcraftScript.make_empty_grid(_dim)
				_refresh_stage_and_payload(true)
				_flash_status("已清空格盘")
				ValleyPocketUiTheme.play_sfx("close", self)
			return
		"rot_shape":
			_rotate_active_shape()
			return
		"flower":
			var flws := IsleCustomWoodcraftScript.scan_pocket_flowers(pockets, db, _effective_helper_pockets())
			if flws.size() <= 1:
				_flower_id = ""
				_flash_status("口袋中有采摘鲜花时可为花簇配花色")
				ValleyPocketUiTheme.play_sfx("cursor", self)
			else:
				var cur_fi := 0
				for fi in range(flws.size()):
					if String(flws[fi]["id"]) == _flower_id:
						cur_fi = fi
						break
				var next_flw := flws[(cur_fi + 1) % flws.size()]
				_push_undo()
				_flower_id = String(next_flw["id"])
				_mat_id = IsleCustomWoodcraftScript.MAT_FUNC_PLANT
				_refresh_stage_and_payload(true)
				_flash_status("花簇配色：%s" % String(next_flw["name"]))
				ValleyPocketUiTheme.play_sfx("tab", self)
			return
		"craft_cta":
			_rebuild_compiled_payload_if_needed()
			var chk := IsleCustomWoodcraftScript.can_craft_custom(_active_payload, pockets, ugc_registry_ref, at_workbench, station_mode, _effective_helper_pockets(), db, _effective_shared_homes())
			if bool(chk.get("ok", false)):
				_pending_payload = _active_payload.duplicate(true)
				_craft_anim_t = 0.0
				set_process(true)
				ValleyPocketUiTheme.play_sfx("confirm", self)
			else:
				var rsn_c := String(chk.get("reason", ""))
				if not rsn_c.is_empty():
					_flash_status("无法打造：%s" % rsn_c)
				ValleyPocketUiTheme.play_sfx("deny", self)
			return
		"drw_close":
			_sketchbook_open = false
			_compute_layout()
			ValleyPocketUiTheme.play_sfx("close", self)
			return
		"drw_tab_starter":
			_sketch_tab = "starter"
			_compute_layout()
			ValleyPocketUiTheme.play_sfx("tab", self)
			return
		"drw_tab_saved":
			_sketch_tab = "saved"
			_saved_sketches_dirty = true
			_compute_layout()
			ValleyPocketUiTheme.play_sfx("tab", self)
			return
		"drw_save_new":
			_save_to_sketchbook(false)
			_compute_layout()
			return
		"drw_overwrite":
			if _selected_saved_sketch_id.is_empty():
				return
			_save_to_sketchbook(true)
			_compute_layout()
			return
		"drw_prev":
			if _sketch_page > 0:
				_sketch_page -= 1
				_compute_layout()
				ValleyPocketUiTheme.play_sfx("cursor", self)
			return
		"drw_next":
			var tot_sk_p := maxi(1, int(ceil(float(_get_saved_sketches().size()) / 4.0)))
			if _sketch_page + 1 < tot_sk_p:
				_sketch_page += 1
				_compute_layout()
				ValleyPocketUiTheme.play_sfx("cursor", self)
			return

	if hk.begins_with("drw_item_"):
		var idx_di := int(hk.trim_prefix("drw_item_"))
		if idx_di >= 0 and idx_di < _drawer_item_rects.size():
			var item_d := _drawer_item_rects[idx_di]
			if String(item_d["kind"]) == "starter":
				_apply_starter_blueprint(String(item_d["id"]), true)
				_sketchbook_open = false
				_compute_layout()
				_flash_status("已载入范例：%s" % _custom_name_text)
				ValleyPocketUiTheme.play_sfx("open", self)
			else:
				_load_saved_sketch(item_d["spec"] as Dictionary)
				_compute_layout()
		return

	if hk.begins_with("drw_del_"):
		var idx_del := int(hk.trim_prefix("drw_del_"))
		if idx_del >= 0 and idx_del < _drawer_item_rects.size():
			var del_id := String(_drawer_item_rects[idx_del].get("id", ""))
			_delete_saved_sketch(del_id)
			_compute_layout()
		return

	if hk.begins_with("tool_"):
		_tool_id = hk.trim_prefix("tool_")
		_rebuild_ghost_meshes(true)
		ValleyPocketUiTheme.play_sfx("tab", self)
		return

	if hk.begins_with("shape_"):
		_shape_id = int(hk.trim_prefix("shape_"))
		if _tool_id in ["carve", "bucket", "pick"]:
			_tool_id = "add"
		_rebuild_ghost_meshes(true)
		ValleyPocketUiTheme.play_sfx("tab", self)
		return

	if hk.begins_with("sym_"):
		var max_sym := 1 if _mount_mode == "wall" else 2
		if hk == "sym_cycle":
			_sym_mode = (_sym_mode + 1) % (max_sym + 1)
		else:
			var target_sym := int(hk.trim_prefix("sym_"))
			if target_sym > max_sym:
				return
			_sym_mode = target_sym
		if not _sym_btn_rects.is_empty():
			_sym_btn_rects[0]["id"] = _sym_mode
		_last_board_sig = ""
		_rebuild_grid_board_if_needed()
		_rebuild_ghost_meshes(true)
		_request_vp_render()
		ValleyPocketUiTheme.play_sfx("tab", self)
		return

	if hk.begins_with("nudge_"):
		var nid := hk.trim_prefix("nudge_")
		for ns in NUDGE_SPECS:
			if String(ns["id"]) == nid:
				var delta_v: Vector3i = ns["delta"] as Vector3i
				var nres := IsleCustomWoodcraftScript.nudge_grid_lossless(_grid, _dim, _mount_mode, delta_v)
				if bool(nres.get("ok", false)):
					_push_undo()
					_grid = nres["grid"] as PackedInt32Array
					_refresh_stage_and_payload(true)
					ValleyPocketUiTheme.play_sfx("cursor", self)
				else:
					_flash_status("已贴近格盘边缘")
					ValleyPocketUiTheme.play_sfx("deny", self)
				break
		return

	if hk.begins_with("cam_"):
		var cid := hk.trim_prefix("cam_")
		if cid == "rot_l":
			_cam_preset = "free"
			_cam_yaw_deg = fposmod(_cam_yaw_deg - 45.0 + 180.0, 360.0) - 180.0
		elif cid == "rot_r":
			_cam_preset = "free"
			_cam_yaw_deg = fposmod(_cam_yaw_deg + 45.0 + 180.0, 360.0) - 180.0
		elif cid == "view_cycle":
			var cur_vi := CAM_VIEW_ORDER.find(_cam_preset)
			var next_vid := String(CAM_VIEW_ORDER[(cur_vi + 1) % CAM_VIEW_ORDER.size()])
			_cam_preset = next_vid
			var vspec: Dictionary = CAM_VIEW_SPECS[next_vid] as Dictionary
			if next_vid == "free" and _mount_mode == "wall":
				_cam_yaw_deg = -16.0
				_cam_pitch_deg = 16.0
			else:
				_cam_yaw_deg = float(vspec["yaw"])
				_cam_pitch_deg = float(vspec["pitch"])
		elif cid == "zoom_toggle":
			_cam_zoom_mul = 1.0 if _cam_zoom_mul > 1.05 else 1.32
		elif cid == "zoom_in":
			_cam_zoom_mul = clampf(_cam_zoom_mul * 1.15, 0.65, 1.75)
		elif cid == "zoom_out":
			_cam_zoom_mul = clampf(_cam_zoom_mul / 1.15, 0.65, 1.75)
		elif CAM_VIEW_SPECS.has(cid):
			var cspec_d: Dictionary = CAM_VIEW_SPECS[cid] as Dictionary
			_cam_preset = cid
			_cam_yaw_deg = float(cspec_d["yaw"])
			_cam_pitch_deg = float(cspec_d["pitch"])
		_update_camera_transform()
		_request_vp_render()
		ValleyPocketUiTheme.play_sfx("cursor", self)
		return

	if hk.begins_with("mat_"):
		_mat_id = int(hk.trim_prefix("mat_"))
		if _tool_id == "carve":
			_tool_id = "add"
		ValleyPocketUiTheme.play_sfx("cursor", self)
		return


# ==============================================================================
# 6. Cozy Millennium Hardware Studio Rendering
# ==============================================================================
func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	_sync_name_edit_rect()
	var f := M.get_body_font()
	if f == null:
		return

	var is_tiny := (_tier == M.TIER_TINY)
	var pad := 8.0 if is_tiny else (10.0 if _is_compact else 14.0)
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	# Header
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - 14.0) * 0.5)), 10.0)
	var hdr_title := "木雕坊" if is_tiny else "立体木雕画室"
	M.draw_text(self, f, Vector2(px + pad + 22.0, M.text_baseline_y(py + pad, _close_rect.size.y, 12)), hdr_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	M.draw_icon_keycap(self, _back_recipes_rect, "diy_card", "配方" if is_tiny else "看配方", "normal", _kstate.is_pressed("back_recipes"), _kstate.is_hovered("back_recipes"))
	M.draw_icon_keycap(self, _sketch_btn_rect, "book", "图纸" if is_tiny else "图纸册", "mint" if _sketchbook_open else "gold", _kstate.is_pressed("sketchbook"), _kstate.is_hovered("sketchbook"))
	M.draw_icon_keycap(self, _dim_btn_rect, "", "%d格" % _dim, "mint" if _dim == 12 else "normal", _kstate.is_pressed("dim"), _kstate.is_hovered("dim"))
	M.draw_icon_keycap(self, _mount_btn_rect, "", "壁挂" if _mount_mode == "wall" else "地面", "mint" if _mount_mode == "wall" else "normal", _kstate.is_pressed("mount"), _kstate.is_hovered("mount"))
	M.draw_icon_keycap(self, _undo_btn_rect, "undo", "", "locked" if _undo_stack.is_empty() else "normal", _kstate.is_pressed("undo"), _kstate.is_hovered("undo"))
	M.draw_icon_keycap(self, _redo_btn_rect, "redo", "", "locked" if _redo_stack.is_empty() else "normal", _kstate.is_pressed("redo"), _kstate.is_hovered("redo"))
	M.draw_icon_keycap(self, _clear_btn_rect, "trash", "", "normal", _kstate.is_pressed("clear"), _kstate.is_hovered("clear"))
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# 3 Recessed LCD Panes
	M.draw_lcd_screen(self, _left_pane_rect, false, true)
	M.draw_lcd_screen(self, _stage_pane_rect, false, true)
	M.draw_lcd_screen(self, _right_pane_rect, false, true)

	_draw_left_sculpt_deck(f, is_tiny)
	_draw_center_3d_stage(f, is_tiny)
	_draw_right_material_and_craft_deck(f, is_tiny)

	if _sketchbook_open:
		_draw_sketchbook_drawer(f, is_tiny)


func _draw_left_sculpt_deck(f: Font, is_tiny: bool) -> void:
	var lpad := 5.0 if is_tiny else (6.0 if _is_compact else 8.0)
	var lx := _left_pane_rect.position.x + lpad

	for td in _tool_btn_rects:
		var tid := String(td["id"])
		var tr: Rect2 = td["rect"] as Rect2
		var spec: Dictionary = td["spec"] as Dictionary
		var tk := "tool_" + tid
		var ic := String(spec["icon"]) if tr.size.x >= 42.0 else ""
		M.draw_icon_keycap(self, tr, ic, String(spec["label"]), "mint" if _tool_id == tid else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	if _tool_btn_rects.size() >= 5 and not _shape_btn_rects.is_empty():
		var t_bot := (_tool_btn_rects[4]["rect"] as Rect2).end.y
		var s_top := (_shape_btn_rects[0]["rect"] as Rect2).position.y
		if s_top - t_bot >= 6.0:
			var div_y := roundf((t_bot + s_top) * 0.5)
			M.draw_hairline(self, lx + 2.0, div_y, _left_pane_rect.size.x - lpad * 2.0 - 4.0)

	for sd in _shape_btn_rects:
		var sid := int(sd["id"])
		var sr: Rect2 = sd["rect"] as Rect2
		var sspec: Dictionary = sd["spec"] as Dictionary
		var sk := "shape_%d" % sid
		var raw_sic := String(SHAPE_ICON_OVERRIDES.get(sid, String(sspec["icon"])))
		var sic := raw_sic if sr.size.x >= 42.0 else ""
		M.draw_icon_keycap(self, sr, sic, String(sspec["label"]), "mint" if _shape_id == sid else "normal", _kstate.is_pressed(sk), _kstate.is_hovered(sk))

	var rotatable_sh := bool(IsleCustomWoodcraftScript.get_shape_def(_shape_id).get("rotatable", false))
	var r_lbl := IsleCustomWoodcraftScript.rot_label_zh(_shape_id, _rot_q) if rotatable_sh else "转向"
	M.draw_icon_keycap(self, _rot_shape_rect, "rotate_90" if _rot_shape_rect.size.x >= 42.0 else "", r_lbl, "gold" if rotatable_sh else "locked", _kstate.is_pressed("rot_shape"), _kstate.is_hovered("rot_shape"))

	var sym_names: Array[String] = ["关", "左右", "四角"]
	var sym_txt_val := sym_names[clampi(_sym_mode, 0, 2)]
	for smd in _sym_btn_rects:
		var sm_r: Rect2 = smd["rect"] as Rect2
		var sym_ic := "paint_mirror" if sm_r.size.x >= 84.0 else ""
		var sym_lbl := ("对称：" + sym_txt_val) if sm_r.size.x >= 72.0 else ("对称·" + sym_txt_val)
		var tone_s := "mint" if _sym_mode > 0 else "normal"
		M.draw_icon_keycap(self, sm_r, sym_ic, sym_lbl, tone_s, _kstate.is_pressed("sym_cycle"), _kstate.is_hovered("sym_cycle"))

	for nd in _nudge_btn_rects:
		var nid := String(nd["id"])
		var nr: Rect2 = nd["rect"] as Rect2
		var nspec: Dictionary = nd["spec"] as Dictionary
		var nk := "nudge_" + nid
		var nlbl := String(nspec["short"]) if (_is_compact or nr.size.x < 46.0) else String(nspec["label"])
		M.draw_icon_keycap(self, nr, "", nlbl, "normal", _kstate.is_pressed(nk), _kstate.is_hovered(nk))


func _draw_center_3d_stage(f: Font, _is_tiny: bool) -> void:
	var preset_info: Dictionary = CAM_VIEW_SPECS.get(_cam_preset, CAM_VIEW_SPECS["free"]) as Dictionary
	var preset_zh := String(preset_info.get("label", "自由"))
	var is_zoomed := (_cam_zoom_mul > 1.05)
	for cd in _cam_btn_rects:
		var cid := String(cd["id"])
		var cr: Rect2 = cd["rect"] as Rect2
		var ck := "cam_" + cid
		if cid == "rot_l":
			M.draw_icon_keycap(self, cr, "chevron_left", "", "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		elif cid == "rot_r":
			M.draw_icon_keycap(self, cr, "chevron_right", "", "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		elif cid == "view_cycle":
			var v_lbl := ("视角·" + preset_zh) if cr.size.x >= 68.0 else preset_zh
			M.draw_icon_keycap(self, cr, "", v_lbl, "mint" if _cam_preset != "free" else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		elif cid == "zoom_toggle":
			M.draw_icon_keycap(self, cr, "", "远景" if is_zoomed else "近景", "mint" if is_zoomed else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))

	# Stage Viewport Frame
	draw_rect(_stage_rect.grow(1.0), M.COL_RULE, true)
	draw_rect(_stage_rect, Color("#E5EEF2"), true)
	var vp_tex: Texture2D = _studio_vp.get_texture() if (_studio_vp != null and DisplayServer.get_name() != "headless") else _cpu_preview_tex
	if vp_tex != null:
		if DisplayServer.get_name() == "headless":
			var side := minf(_stage_rect.size.x, _stage_rect.size.y) * 0.86
			var dst := Rect2(_stage_rect.get_center() - Vector2(side, side) * 0.5, Vector2(side, side))
			draw_texture_rect(vp_tex, dst, false)
		else:
			draw_texture_rect(vp_tex, _stage_rect, false)

	# Projected 2D Front Compass Pill ("正面") anchored cleanly outside the +Z turntable edge
	if not _sketchbook_open:
		var cm := IsleCustomWoodcraftScript.studio_cell_m(_dim)
		var org := IsleCustomWoodcraftScript.studio_grid_origin(_dim, cm)
		var z_lim := IsleCustomWoodcraftScript.active_z_limit(_dim, _mount_mode)
		var front_pt := project_world_to_stage(Vector3(0.0, 0.0, org.z + float(z_lim) * cm + 0.16))
		if _stage_rect.grow(-4.0).has_point(front_pt):
			var fp_x := clampf(roundf(front_pt.x - 18.0), _stage_rect.position.x + 4.0, _stage_rect.end.x - 40.0)
			var fp_y := clampf(roundf(front_pt.y + 4.0), _stage_rect.position.y + 4.0, _stage_rect.end.y - 20.0)
			var fp_r := Rect2(fp_x, fp_y, 36.0, 16.0)
			draw_rect(fp_r, Color(0.95, 0.53, 0.35, 0.90), true)
			M.draw_text(self, f, Vector2(fp_r.position.x, M.text_baseline_y(fp_r.position.y, fp_r.size.y, 12)), "正面", HORIZONTAL_ALIGNMENT_CENTER, fp_r.size.x, 12, Color("#FFFDF6"))

	# Top-left floating toast banner inside stage when status flashes
	if not _status_banner.is_empty():
		var bw := clampf(M.measure_text_px(_status_banner, 12) + 24.0, 96.0, _stage_rect.size.x - 12.0)
		var br := Rect2(_stage_rect.position.x + 6.0, _stage_rect.position.y + 6.0, bw, 20.0)
		draw_rect(br, Color(0.24, 0.22, 0.19, 0.86), true)
		M.draw_text(self, f, Vector2(br.position.x + 6.0, M.text_baseline_y(br.position.y, br.size.y, 12)), M.fit_text_px(_status_banner, bw - 12.0, 12), HORIZONTAL_ALIGNMENT_CENTER, bw - 12.0, 12, Color("#FAF6EB"))

	# Bottom Functional Capability & Coordinate Readout Bar
	var bar_y := _stage_rect.end.y + 3.0
	var bar_h := _stage_pane_rect.end.y - 4.0 - bar_y
	var bx := _stage_rect.position.x
	var bw_tot := _stage_rect.size.x

	var tags_a: Array = _stage_preview.get("tags", []) as Array if _stage_preview.has("tags") else []
	var seats_a: Array = _stage_preview.get("sockets", []) as Array if _stage_preview.has("sockets") else []
	var surfs_a: Array = _stage_preview.get("surface_planes", []) as Array if _stage_preview.has("surface_planes") else []
	var filled_c := _draft_filled
	var fp_arr: Array[int] = _draft_fp if _draft_fp.size() >= 2 else [2, 2]

	var badges: Array[String] = []
	if tags_a.has("seat"):
		badges.append("可坐×%d" % maxi(1, seats_a.size()))
	if tags_a.has("table"):
		badges.append("台面×%d" % maxi(1, surfs_a.size()))
	if tags_a.has("light"):
		badges.append("夜灯")
	if tags_a.has("plant"):
		badges.append("花叶")
	if badges.is_empty():
		badges.append(IsleCustomWoodcraftScript.place_label_zh(_draft_place))

	var left_summary := "%s · %d格 · 占%d×%d" % [" ".join(badges), filled_c, int(fp_arr[0]), int(fp_arr[1])]
	M.draw_text(self, f, Vector2(bx + 2.0, M.text_baseline_y(bar_y, bar_h, 12)), M.fit_text_px(left_summary, bw_tot - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if not tags_a.is_empty() else M.COL_INK_DEEP)


func _draw_right_material_and_craft_deck(f: Font, is_tiny: bool) -> void:
	var rpad := 5.0 if is_tiny else (6.0 if _is_compact else 8.0)
	var rx := _right_pane_rect.position.x + rpad
	var rw := _right_pane_rect.size.x - rpad * 2.0

	# 5 Functional Soul Voxels (highlighted badges!)
	var hovered_func_rect := Rect2()
	var hovered_func_hint := ""
	for fmd in _func_mat_rects:
		var mid := int(fmd["id"])
		var fr: Rect2 = fmd["rect"] as Rect2
		var fspec: Dictionary = fmd["spec"] as Dictionary
		var fk := "mat_%d" % mid
		var is_sel := (_mat_id == mid)
		var is_hov_f := _kstate.is_hovered(fk)
		var face := M.draw_keycap(self, fr, "mint" if is_sel else "gold", _kstate.is_pressed(fk), is_hov_f)
		var tight_chip := face.size.x < 48.0
		var sw_s := minf(8.0 if tight_chip else 12.0, face.size.y - 4.0)
		var sw_pad := 2.0 if tight_chip else 3.0
		var base_lbl := String(fspec["label"])
		var badge_lbl := String(fspec["badge"])
		var full_flbl := "%s·%s" % [base_lbl, badge_lbl]
		var tx_x := face.position.x + sw_pad + sw_s + (2.0 if tight_chip else 3.0)
		var tx_w := face.end.x - tx_x - (1.0 if tight_chip else 4.0)
		if tx_w < 25.0:
			var c_sw_r := Rect2(roundf(face.position.x + (face.size.x - sw_s) * 0.5), roundf(face.position.y + (face.size.y - sw_s) * 0.5), sw_s, sw_s)
			draw_rect(c_sw_r.grow(1.0), M.COL_LINE, true)
			draw_rect(c_sw_r, Color.html(String(fspec["hex"])), true)
			if is_hov_f:
				hovered_func_rect = fr
				hovered_func_hint = "%s · %s" % [base_lbl, badge_lbl]
		else:
			var sw_r := Rect2(face.position.x + sw_pad, roundf(face.position.y + (face.size.y - sw_s) * 0.5), sw_s, sw_s)
			draw_rect(sw_r.grow(1.0), M.COL_LINE, true)
			draw_rect(sw_r, Color.html(String(fspec["hex"])), true)
			var flbl := base_lbl
			if not is_tiny and M.measure_text_px(full_flbl, 12) <= tx_w:
				flbl = full_flbl
			elif flbl == "画板面" and M.measure_text_px(flbl, 12) > tx_w:
				flbl = "画板"
			M.draw_text(self, f, Vector2(tx_x, M.text_baseline_y(face.position.y, face.size.y, 12)), M.fit_text_px(flbl, tx_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
			if flbl != full_flbl and is_hov_f:
				hovered_func_rect = fr
				hovered_func_hint = "%s · %s" % [base_lbl, badge_lbl]

	# 10 Structural Materials (color chip + 2-char Chinese name!)
	for smd in _struct_mat_rects:
		var smid := int(smd["id"])
		var sr: Rect2 = smd["rect"] as Rect2
		var sspec: Dictionary = smd["spec"] as Dictionary
		var sk := "mat_%d" % smid
		var is_sel2 := (_mat_id == smid)
		var sface := M.draw_keycap(self, sr, "mint" if is_sel2 else "normal", _kstate.is_pressed(sk), _kstate.is_hovered(sk))
		var chip_s := minf(11.0, sface.size.y - 4.0)
		var chip_r := Rect2(sface.position.x + 3.0, roundf(sface.position.y + (sface.size.y - chip_s) * 0.5), chip_s, chip_s)
		draw_rect(chip_r.grow(1.0), M.COL_LINE, true)
		draw_rect(chip_r, Color.html(String(sspec["hex"])), true)
		M.draw_text(self, f, Vector2(chip_r.end.x + 3.0, M.text_baseline_y(sface.position.y, sface.size.y, 12)), String(sspec["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel2 else M.COL_INK_DEEP)

	# Pocket Flower Tint Selector Pill
	var flw_name := "翠叶"
	if not _flower_id.is_empty() and db != null:
		flw_name = db.get_item_name(_flower_id)
	var flw_lbl := ("" if _flower_btn_rect.size.x < 40.0 else flw_name) if _flower_inline else ("花色：" + flw_name)
	M.draw_icon_keycap(self, _flower_btn_rect, "sakura", M.fit_text_px(flw_lbl, _flower_btn_rect.size.x - 26.0, 12), "mint" if not _flower_id.is_empty() else "normal", _kstate.is_pressed("flower"), _kstate.is_hovered("flower"))

	var eff_helper_wc := _effective_helper_pockets()
	var eff_homes_wc := _effective_shared_homes()
	# Material Cost Grid (between _name_rect and _craft_btn_rect; laid out as _cost_rect)
	var cost_top := _cost_rect.position.y
	var cost_h := _cost_rect.size.y
	if cost_h >= 12.0 and _draft_ok and db != null and pockets != null:
		var cost_d: Dictionary = _draft_cost
		var ckeys := cost_d.keys()
		var n_show := mini(4, ckeys.size())
		# Short windows may only fit one pill row: spread up to 3 pills across it instead of dropping them.
		var c_rows_fit := clampi(int(floor((cost_h + 2.0) / 16.0)), 1, 2)
		var c_max_cols := 3 if floorf((rw - 8.0) / 3.0) >= 44.0 else 2
		var c_cols := 1 if n_show < 2 else clampi(int(ceil(float(n_show) / float(c_rows_fit))), 2, c_max_cols)
		if c_rows_fit * c_cols < ckeys.size():
			# Not every pill fits: show the materials the player is shortest on first.
			ckeys.sort_custom(func(a, b) -> bool:
				return int(cost_d[a]) - IsleCustomWoodcraftScript.count_custom_material(String(a), pockets, db, eff_helper_wc, eff_homes_wc) > int(cost_d[b]) - IsleCustomWoodcraftScript.count_custom_material(String(b), pockets, db, eff_helper_wc, eff_homes_wc)
			)
		n_show = mini(n_show, c_rows_fit * c_cols)
		var c_rows := maxi(1, int(ceil(float(n_show) / float(c_cols))))
		var c_gap := 4.0 if rw >= 120.0 else 2.0
		var c_cw := floorf((rw - c_gap * float(c_cols - 1)) / float(c_cols))
		var c_tx := 3.0 if c_gap > 2.0 else 2.0
		var c_rh := minf(18.0, floorf((cost_h - float(c_rows - 1) * 2.0) / float(c_rows)))
		for row_i in range(c_rows):
			var i0 := row_i * c_cols
			var i1 := mini(n_show, i0 + c_cols)
			var r_txt: Array[String] = []
			var r_tight: Array[String] = []
			var r_ok: Array[bool] = []
			for ci in range(i0, i1):
				var mk := String(ckeys[ci])
				var need := int(cost_d[mk])
				var have := IsleCustomWoodcraftScript.count_custom_material(mk, pockets, db, eff_helper_wc, eff_homes_wc)
				var m_short := db.get_item_name(mk).replace("木材", "木").substr(0, 2)
				r_ok.append(have >= need)
				r_txt.append("%s %d / %d" % [m_short, have, need])
				r_tight.append("%s %d/%d" % [m_short, have, need] if c_cw >= 52.0 else ("%s%d/%d" % [m_short, have, need]))
			# Equal-width pills by default; narrow panes size pills to their text so "硬木0/2" stays whole.
			var r_w: Array[float] = []
			for k in range(i1 - i0):
				r_w.append(c_cw)
			if c_gap <= 2.0:
				for use_tight in [false, true]:
					var nat: Array[float] = []
					var nat_sum := c_gap * float(i1 - i0 - 1)
					for k in range(i1 - i0):
						var t_k: String = r_tight[k] if use_tight else r_txt[k]
						nat.append(M.measure_text_px(t_k, 12) + c_tx + 2.0)
						nat_sum += nat[k]
					if nat_sum <= rw:
						var extra := floorf((rw - nat_sum) / float(i1 - i0))
						for k in range(i1 - i0):
							r_w[k] = nat[k] + extra
						if use_tight:
							r_txt = r_tight
						break
			var cc_x := rx
			var cc_y := cost_top + float(row_i) * (c_rh + 2.0)
			for k in range(i1 - i0):
				var last_col := (i0 + k) % c_cols == c_cols - 1 or (c_gap <= 2.0 and k == i1 - i0 - 1)
				var pill_r := Rect2(cc_x, cc_y, (rx + rw - cc_x) if last_col else r_w[k], c_rh)
				M._draw_round_box(self, pill_r, M.STATUS_OK_BG if r_ok[k] else M.STATUS_DANGER_BG, M.STATUS_OK_BORDER if r_ok[k] else M.STATUS_DANGER_BORDER, 1, 3)
				var txt_m := r_txt[k]
				if M.measure_text_px(txt_m, 12) > pill_r.size.x - c_tx - 2.0:
					txt_m = r_tight[k]
				M.draw_text(self, f, Vector2(pill_r.position.x + c_tx, M.text_baseline_y(pill_r.position.y, pill_r.size.y, 12)), M.fit_text_px(txt_m, pill_r.size.x - c_tx - 2.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.STATUS_OK_FG if r_ok[k] else M.STATUS_DANGER_FG)
				cc_x += pill_r.size.x + c_gap
	if not hovered_func_hint.is_empty() and hovered_func_rect.has_area():
		M.draw_key_hint(self, hovered_func_rect, hovered_func_hint)

	# Primary Craft CTA Button
	if _craft_anim_t >= 0.0:
		var frac := clampf(_craft_anim_t / 0.50, 0.0, 1.0)
		M.draw_segmented_meter(self, _craft_btn_rect, frac, 10)
	else:
		var draft_pl := {
			"ok": _draft_ok,
			"reason": String(_stage_preview.get("reason", "voxel_empty")),
			"cost": _draft_cost,
			"item_id": "",
		}
		var chk := IsleCustomWoodcraftScript.can_craft_custom(draft_pl, pockets, ugc_registry_ref, at_workbench, station_mode, eff_helper_wc, db, eff_homes_wc)
		var can_mk := bool(chk.get("ok", false))
		var cta_avail := maxf(40.0, _craft_btn_rect.size.x - 30.0)
		var full_cta := "打造 · %s造" % _resolve_author_name()
		var cta_lbl := "打造家具" if (is_tiny or M.measure_text_px(full_cta, 12) > cta_avail) else M.fit_text_px(full_cta, cta_avail, 12)
		if not can_mk:
			var rsn := String(chk.get("reason", ""))
			if rsn == "voxel_empty":
				cta_lbl = "请先摆积木"
			elif rsn == "wrong_station":
				cta_lbl = "需在工作台"
			elif rsn == "pocket_full":
				cta_lbl = "口袋已满"
			elif rsn == "island_ugc_cap_reached":
				cta_lbl = "款式已满"
			elif rsn == "materials_locked":
				cta_lbl = "锁定/装备中"
			else:
				cta_lbl = "材料不足"
		M.draw_icon_keycap(self, _craft_btn_rect, "hammer", cta_lbl, "coral" if can_mk else "locked", can_mk and _kstate.is_pressed("craft_cta"), can_mk and _kstate.is_hovered("craft_cta"))


func _draw_sketchbook_drawer(f: Font, _is_tiny: bool) -> void:
	draw_rect(_stage_pane_rect, Color(0.20, 0.18, 0.15, 0.42), true)
	M.draw_chassis(self, _drawer_rect, true, M.COL_PANEL)

	for dt in _drawer_tab_rects:
		var tid := String(dt["id"])
		var tk := "drw_tab_" + tid
		M.draw_icon_keycap(self, dt["rect"] as Rect2, "", String(dt["label"]), "mint" if _sketch_tab == tid else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))
	M.draw_icon_keycap(self, _drawer_close_rect, "close", "", "normal", _kstate.is_pressed("drw_close"), _kstate.is_hovered("drw_close"))

	if _sketch_tab == "saved":
		M.draw_icon_keycap(self, _drawer_save_new_rect, "save_card", "存为新图纸", "gold", _kstate.is_pressed("drw_save_new"), _kstate.is_hovered("drw_save_new"))
		var can_ov := not _selected_saved_sketch_id.is_empty()
		M.draw_icon_keycap(self, _drawer_overwrite_rect, "copy", "覆盖选中图纸", "normal" if can_ov else "locked", can_ov and _kstate.is_pressed("drw_overwrite"), can_ov and _kstate.is_hovered("drw_overwrite"))

	if _drawer_item_rects.is_empty() and _sketch_tab == "saved":
		var empty_r := Rect2(_drawer_rect.position.x + 12.0, _drawer_save_new_rect.end.y + 12.0, _drawer_rect.size.x - 24.0, _drawer_rect.end.y - _drawer_save_new_rect.end.y - 44.0)
		M.draw_empty_state(self, empty_r, "book", "尚无自存图纸", "")
	else:
		for idx_i in range(_drawer_item_rects.size()):
			var item_d := _drawer_item_rects[idx_i]
			var ir: Rect2 = item_d["rect"] as Rect2
			var ik := "drw_item_%d" % idx_i
			var spec: Dictionary = item_d["spec"] as Dictionary
			var is_sel_sk := (String(item_d["kind"]) == "saved" and String(item_d["id"]) == _selected_saved_sketch_id)
			var cf := M.draw_keycap(self, ir, "mint" if is_sel_sk else "normal", _kstate.is_pressed(ik), _kstate.is_hovered(ik))
			var nm := String(spec.get("name", "图纸"))
			var dim_v := int(spec.get("dim", 8))
			var m_zh := "壁挂" if String(spec.get("mount_mode", "ground")) == "wall" else "地面"
			if String(item_d["kind"]) == "starter" and cf.size.y >= 30.0:
				var title_s := "%s · %d格" % [nm, dim_v]
				var max_tw := cf.size.x - 12.0
				var sum_s := String(spec.get("summary", m_zh))
				if M.measure_text_px(sum_s, 12) > max_tw:
					sum_s = sum_s.replace(" · ", "·")
				var t_y := cf.position.y + (15.0 if cf.size.y >= 40.0 else 13.0)
				var s_y := cf.position.y + (31.0 if cf.size.y >= 40.0 else 27.0)
				M.draw_text(self, f, Vector2(cf.position.x + 6.0, t_y), M.fit_text_px(title_s, max_tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
				M.draw_text(self, f, Vector2(cf.position.x + 6.0, s_y), M.fit_text_px(sum_s, max_tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			else:
				var line_s := "%s · %d格%s" % [nm, dim_v, m_zh]
				M.draw_text(self, f, Vector2(cf.position.x + 6.0, M.text_baseline_y(cf.position.y, cf.size.y, 12)), M.fit_text_px(line_s, cf.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel_sk else M.COL_INK_DEEP)

			if item_d.has("del_rect"):
				var dr: Rect2 = item_d["del_rect"] as Rect2
				var dk := "drw_del_%d" % idx_i
				M.draw_icon_keycap(self, dr, "trash", "", "normal", _kstate.is_pressed(dk), _kstate.is_hovered(dk))

	if _sketch_tab == "saved":
		var saved_cnt := _get_saved_sketches().size()
		var tot_p := maxi(1, int(ceil(float(saved_cnt) / 4.0)))
		M.draw_icon_keycap(self, _drawer_prev_rect, "chevron_left", "", "locked" if _sketch_page <= 0 else "normal", _kstate.is_pressed("drw_prev"), _kstate.is_hovered("drw_prev"))
		M.draw_icon_keycap(self, _drawer_next_rect, "chevron_right", "", "locked" if _sketch_page >= tot_p - 1 else "normal", _kstate.is_pressed("drw_next"), _kstate.is_hovered("drw_next"))
		var pg_s := "%d/%d · 已存 %d/24" % [_sketch_page + 1, tot_p, saved_cnt]
		var mid_x := _drawer_prev_rect.end.x + 4.0
		var mid_w := _drawer_next_rect.position.x - 4.0 - mid_x
		M.draw_text(self, f, Vector2(mid_x, M.text_baseline_y(_drawer_prev_rect.position.y, _drawer_prev_rect.size.y, 12)), pg_s, HORIZONTAL_ALIGNMENT_CENTER, mid_w, 12, M.COL_SCREEN_DIM)
