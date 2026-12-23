extends Control
class_name IsleVoxelFittingStage
## Shared Embedded 3D Voxel Rotating Fitting Turntable for Wardrobe, Boutique Fitting Room & Pattern Studio.
## - Direct 1:1 logical pixel SubViewport sizing inside IsleUiRoot's ui_sub_viewport (immune to Retina/HiDPI window crop!).
## - Full-body orthographic mirror framing (pedestal at y=-0.07m through tall wizard hats at y=2.55m clearly visible).
## - Smooth 360-degree LMB drag-to-spin, 8-angle step buttons, wheel / double-click / button close-up zoom,
##   automatic rear turn on back accessories, and Nintendo-style slot micro-reactions.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Book = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Actor = preload("res://scripts/voxel_character/voxel_actor_rig.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const StageCtrl = preload("res://scripts/voxel_character/voxel_studio_stage.gd")

signal yaw_changed(new_yaw_deg: float)
signal zoom_changed(is_zoomed: bool)

const MIRROR_PITCH_DEG: float = -16.5
const FULL_BODY_CENTER_Y: float = 1.14
const FULL_BODY_MIN_HEIGHT_M: float = 3.04
const FULL_BODY_MIN_WIDTH_M: float = 2.08
const ZOOM_MIN_HEIGHT_M: float = 1.66
const ZOOM_MIN_WIDTH_M: float = 1.32

const YAW_STEPS: Array[float] = [0.0, 36.0, 68.0, 134.0, 180.0, -134.0, -68.0, -36.0]
const HEADINGS: Array[String] = ["正面", "右前", "右侧", "右后", "背面", "左后", "左侧", "左前"]

var view: SubViewport = SubViewport.new()
var cam: Camera3D = Camera3D.new()
var display: TextureRect = TextureRect.new()
var stage_ctrl: StageCtrl = StageCtrl.new()
var book: Book = Book.new()
var actor: Actor = Actor.new()
var pedestal: Node3D = null

var yaw_deg: float = 0.0
var zoom_in: bool = false
var focus_slot: String = "outfit"
var bg_color: Color = Color("#EDE5D5")

var _focus_y: float = 1.18
var _target_focus_y: float = 1.18
var _target_yaw_deg: float = 0.0
var _yaw_animating: bool = false
var _dragging: bool = false
var _drag_start_x: float = 0.0
var _drag_start_yaw: float = 0.0
var _drag_moved: bool = false
var _is_headless: bool = false
var _bezel_radius: int = 8
var _last_cam_size_m: float = FULL_BODY_MIN_HEIGHT_M
var _last_center_y_m: float = FULL_BODY_CENTER_Y


func _init(p_bg_color: Color = Color("#EDE5D5")) -> void:
	bg_color = p_bg_color
	_is_headless = (DisplayServer.get_name() == "headless")
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = true


func _ready() -> void:
	view.own_world_3d = true
	view.positional_shadow_atlas_size = 0
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	view.add_child(cam)
	_build_wooden_pedestal()
	view.add_child(actor)
	actor.setup(book)
	actor.set_expression(2)
	actor.mode = 0

	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_SCALE
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _is_headless:
		display.texture = view.get_texture()
	add_child(display)

	stage_ctrl.prepare(view, cam, display)
	# CRITICAL: Modals live inside IsleUiRoot's 660x414 ui_sub_viewport (already integer-upscaled to window).
	# Never attach subpixel_upscale.gdshader or get_window().size native_step cropping here!
	display.material = null
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_apply_stage_theme()
	resized.connect(_on_resized)
	visibility_changed.connect(_sync_viewport_update_mode)
	_sync_viewport_update_mode()
	_update_camera()


func _build_wooden_pedestal() -> void:
	pedestal = Node3D.new()
	pedestal.name = "FittingPedestal"
	view.add_child(pedestal)
	if _is_headless:
		return
	var top_mi := MeshInstance3D.new()
	var top_cyl := CylinderMesh.new()
	top_cyl.top_radius = 0.54
	top_cyl.bottom_radius = 0.56
	top_cyl.height = 0.05
	top_cyl.radial_segments = 24
	var top_mat := StandardMaterial3D.new()
	top_mat.albedo_color = Color("#DFCAAE")
	top_mat.roughness = 0.88
	top_cyl.material = top_mat
	top_mi.mesh = top_cyl
	top_mi.position = Vector3(0.0, -0.026, 0.0)
	top_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pedestal.add_child(top_mi)

	var rim_mi := MeshInstance3D.new()
	var rim_cyl := CylinderMesh.new()
	rim_cyl.top_radius = 0.58
	rim_cyl.bottom_radius = 0.59
	rim_cyl.height = 0.038
	rim_cyl.radial_segments = 24
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color("#B5936F")
	rim_mat.roughness = 0.85
	rim_cyl.material = rim_mat
	rim_mi.mesh = rim_cyl
	rim_mi.position = Vector3(0.0, -0.048, 0.0)
	rim_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pedestal.add_child(rim_mi)


func _apply_stage_theme() -> void:
	if _is_headless:
		return
	if stage_ctrl.ground != null:
		stage_ctrl.ground.visible = false
	if cam != null and cam.environment != null:
		cam.environment.background_color = bg_color
		cam.environment.ambient_light_color = Color("#8C8690")
		cam.environment.ambient_light_energy = 0.64


func set_bg_color(c: Color) -> void:
	bg_color = c
	_apply_stage_theme()
	queue_redraw()


func _sync_viewport_update_mode() -> void:
	if not is_visible_in_tree():
		_dragging = false
		_drag_moved = false
		_yaw_animating = false
	if _is_headless or view == null:
		return
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if is_visible_in_tree() else SubViewport.UPDATE_DISABLED


func _on_resized() -> void:
	if display != null:
		display.position = Vector2(2.0, 2.0)
		display.size = Vector2(maxf(24.0, size.x - 4.0), maxf(24.0, size.y - 4.0))
	_update_camera()
	queue_redraw()


func apply_preview_recipe(composed_recipe: Dictionary, reaction_kind: String = "") -> void:
	book = Bridge.book_from_recipe(composed_recipe, "clover")
	if actor != null:
		actor.apply_book(book)
		if not reaction_kind.is_empty():
			actor.trigger_fitting_reaction(reaction_kind)
			if _is_headless:
				actor.pose(0.08)
	_update_camera()
	queue_redraw()


func trigger_reaction(reaction_kind: String) -> void:
	if actor != null and not reaction_kind.is_empty():
		actor.trigger_fitting_reaction(reaction_kind)
		if _is_headless:
			actor.pose(0.08)


func set_focus_slot(slot: String, auto_turn: bool = true) -> void:
	var clean := slot.strip_edges()
	if clean in ["wetsuit", "all"]:
		clean = "outfit"
	focus_slot = clean
	match clean:
		"hat", "glasses", "clip":
			_target_focus_y = 1.58
			if auto_turn and absf(yaw_deg) > 95.0:
				_animate_yaw_to(-18.0 if clean == "clip" else 18.0)
		"bottom":
			_target_focus_y = 0.78
			if auto_turn and absf(yaw_deg) > 95.0:
				_animate_yaw_to(-14.0)
		"shoes":
			_target_focus_y = 0.38
			if auto_turn and absf(yaw_deg) > 95.0:
				_animate_yaw_to(22.0)
		"back":
			_target_focus_y = 1.16
			if auto_turn and absf(yaw_deg) < 95.0:
				_animate_yaw_to(148.0)
		_:
			_target_focus_y = 1.18
			if auto_turn and absf(yaw_deg) > 95.0:
				_animate_yaw_to(14.0)
	if _is_headless:
		_focus_y = _target_focus_y
		if _yaw_animating:
			yaw_deg = _target_yaw_deg
			_yaw_animating = false
			_sync_actor_yaw()
	_update_camera()


func _animate_yaw_to(target_deg: float) -> void:
	_target_yaw_deg = wrapf(target_deg, -180.0, 180.0)
	if _is_headless:
		yaw_deg = _target_yaw_deg
		_yaw_animating = false
		_sync_actor_yaw()
		yaw_changed.emit(yaw_deg)
	else:
		_yaw_animating = true


func set_yaw_immediate(deg: float) -> void:
	yaw_deg = wrapf(deg, -180.0, 180.0)
	_target_yaw_deg = yaw_deg
	_yaw_animating = false
	_sync_actor_yaw()
	_update_camera()
	yaw_changed.emit(yaw_deg)


func step_yaw(step_dir: int) -> void:
	var cur_i := get_nearest_heading_index()
	var next_i := posmod(cur_i + step_dir, YAW_STEPS.size())
	_animate_yaw_to(YAW_STEPS[next_i])


func reset_front() -> void:
	_animate_yaw_to(0.0)


func toggle_zoom() -> void:
	zoom_in = not zoom_in
	_update_camera()
	zoom_changed.emit(zoom_in)
	queue_redraw()


func get_nearest_heading_index() -> int:
	var best_i := 0
	var best_d := 999.0
	for i in range(YAW_STEPS.size()):
		var d := absf(rad_to_deg(angle_difference(deg_to_rad(yaw_deg), deg_to_rad(YAW_STEPS[i]))))
		if d < best_d:
			best_d = d
			best_i = i
	return best_i


func get_heading_label() -> String:
	return HEADINGS[get_nearest_heading_index()]


func get_framing_metrics() -> Dictionary:
	var disp_w := maxf(24.0, size.x - 4.0)
	var disp_h := maxf(24.0, size.y - 4.0)
	var aspect := disp_w / maxf(1.0, disp_h)
	var vis_h := _last_cam_size_m
	var vis_w := vis_h * aspect
	var cos_p := cos(deg_to_rad(absf(MIRROR_PITCH_DEG)))
	var world_half_y := (vis_h * 0.5) / maxf(0.2, cos_p)
	return {
		"viewport_px": Vector2i(int(roundf(disp_w)), int(roundf(disp_h))),
		"cam_size_m": vis_h,
		"visible_width_m": vis_w,
		"center_y_m": _last_center_y_m,
		"visible_min_y_m": _last_center_y_m - world_half_y,
		"visible_max_y_m": _last_center_y_m + world_half_y,
		"has_upscale_crop_shader": display != null and display.material != null,
	}


func _sync_actor_yaw() -> void:
	if actor != null:
		actor.rotation_degrees.y = yaw_deg
	if pedestal != null:
		pedestal.rotation_degrees.y = yaw_deg


func _update_camera() -> void:
	_sync_actor_yaw()
	if display != null:
		display.position = Vector2(2.0, 2.0)
		display.size = Vector2(maxf(24.0, size.x - 4.0), maxf(24.0, size.y - 4.0))
		display.material = null
	var vp_w := maxi(24, int(roundf(display.size.x if display != null else maxf(24.0, size.x - 4.0))))
	var vp_h := maxi(24, int(roundf(display.size.y if display != null else maxf(24.0, size.y - 4.0))))
	var aspect := float(vp_w) / float(maxi(1, vp_h))

	var head_top := actor.get_head_top_m() if (actor != null and actor.has_method("get_head_top_m")) else 2.06
	var dyn_full_h := maxf(FULL_BODY_MIN_HEIGHT_M, head_top + 0.88)
	var center_y := _focus_y if zoom_in else FULL_BODY_CENTER_Y
	var ortho_h := maxf(ZOOM_MIN_HEIGHT_M, ZOOM_MIN_WIDTH_M / maxf(0.25, aspect)) if zoom_in else maxf(dyn_full_h, FULL_BODY_MIN_WIDTH_M / maxf(0.25, aspect))
	_last_cam_size_m = ortho_h
	_last_center_y_m = center_y

	if _is_headless:
		return
	if view.size != Vector2i(vp_w, vp_h):
		view.size = Vector2i(vp_w, vp_h)
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = ortho_h
	cam.rotation_degrees = Vector3(MIRROR_PITCH_DEG, 0.0, 0.0)
	var center := Vector3(0.0, center_y, 0.0)
	var ppm := float(vp_h) / maxf(0.1, ortho_h)
	var anchor := cam.basis.inverse() * center + Vector3(0.0, 0.0, 24.0)
	anchor.x = roundf(anchor.x * ppm) / ppm
	anchor.y = roundf(anchor.y * ppm) / ppm
	cam.position = cam.basis * anchor
	if stage_ctrl.ground != null:
		stage_ctrl.ground.visible = false


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var cam_dirty := false
	if _yaw_animating and not _dragging:
		var diff := rad_to_deg(angle_difference(deg_to_rad(yaw_deg), deg_to_rad(_target_yaw_deg)))
		if absf(diff) <= 0.6:
			yaw_deg = _target_yaw_deg
			_yaw_animating = false
		else:
			yaw_deg = wrapf(yaw_deg + diff * clampf(delta * 12.0, 0.0, 1.0), -180.0, 180.0)
		_sync_actor_yaw()
		yaw_changed.emit(yaw_deg)
		cam_dirty = true
	if absf(_focus_y - _target_focus_y) > 0.004:
		_focus_y = lerpf(_focus_y, _target_focus_y, clampf(delta * 12.0, 0.0, 1.0))
		cam_dirty = true
	if actor != null:
		actor.pose(delta)
	if cam_dirty:
		_update_camera()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				if not zoom_in:
					ValleyPocketUiTheme.play_sfx("tab", self)
					toggle_zoom()
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				if zoom_in:
					ValleyPocketUiTheme.play_sfx("tab", self)
					toggle_zoom()
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.double_click:
					_dragging = false
					ValleyPocketUiTheme.play_sfx("tab", self)
					toggle_zoom()
					accept_event()
					return
				_dragging = true
				_yaw_animating = false
				_drag_start_x = mb.position.x
				_drag_start_yaw = yaw_deg
				_drag_moved = false
				accept_event()
				return
		else:
			if mb.button_index == MOUSE_BUTTON_LEFT and _dragging:
				_dragging = false
				_drag_moved = false
				accept_event()
				return
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var dx := mm.position.x - _drag_start_x
		if absf(dx) > 2.0:
			_drag_moved = true
		yaw_deg = wrapf(_drag_start_yaw + dx * 0.92, -180.0, 180.0)
		_target_yaw_deg = yaw_deg
		_sync_actor_yaw()
		_update_camera()
		yaw_changed.emit(yaw_deg)
		accept_event()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	M._draw_round_box(self, r, bg_color, M.COL_RULE, 1, _bezel_radius)
