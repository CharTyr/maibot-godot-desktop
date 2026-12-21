extends Control
class_name IsleVoxelFittingStage
## Shared Embedded 3D Voxel Rotating Fitting Turntable for Wardrobe, Boutique Fitting Room & Pattern Studio.
## - Pixel-locked 16.0 px/m orthographic framing via VoxelStudioStage (1:1 parity with world & character studio).
## - Smooth 360-degree LMB drag-to-spin, 8-angle step buttons, wheel / double-click slot close-up zoom,
##   automatic rear turn on back accessories, and Nintendo-style slot micro-reactions.
## - Zero-GPU headless fallback so automated SceneTree checks run instantaneously with zero black-pixel errors.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Book = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Actor = preload("res://scripts/voxel_character/voxel_actor_rig.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const StageCtrl = preload("res://scripts/voxel_character/voxel_studio_stage.gd")

signal yaw_changed(new_yaw_deg: float)
signal zoom_changed(is_zoomed: bool)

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
	top_cyl.top_radius = 0.56
	top_cyl.bottom_radius = 0.58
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
	rim_cyl.top_radius = 0.60
	rim_cyl.bottom_radius = 0.61
	rim_cyl.height = 0.036
	rim_cyl.radial_segments = 24
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color("#B5936F")
	rim_mat.roughness = 0.85
	rim_cyl.material = rim_mat
	rim_mi.mesh = rim_cyl
	rim_mi.position = Vector3(0.0, -0.046, 0.0)
	rim_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pedestal.add_child(rim_mi)


func _apply_stage_theme() -> void:
	if _is_headless:
		return
	if stage_ctrl.ground != null:
		stage_ctrl.ground.visible = false
	if cam != null and cam.environment != null:
		cam.environment.background_color = bg_color
		cam.environment.ambient_light_color = Color("#87828C")
		cam.environment.ambient_light_energy = 0.62


func set_bg_color(c: Color) -> void:
	bg_color = c
	_apply_stage_theme()
	queue_redraw()


func _sync_viewport_update_mode() -> void:
	if _is_headless or view == null:
		return
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if is_visible_in_tree() else SubViewport.UPDATE_DISABLED


func _on_resized() -> void:
	if display != null:
		display.position = Vector2(2.0, 2.0)
		display.size = Vector2(maxf(16.0, size.x - 4.0), maxf(16.0, size.y - 4.0))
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
	if clean == "wetsuit":
		clean = "outfit"
	focus_slot = clean
	match clean:
		"hat", "glasses", "clip":
			_target_focus_y = 1.54
			if auto_turn and absf(yaw_deg) > 95.0:
				_animate_yaw_to(-18.0 if clean == "clip" else 18.0)
		"bottom":
			_target_focus_y = 0.88
			if auto_turn and absf(yaw_deg) > 95.0:
				_animate_yaw_to(-14.0)
		"shoes":
			_target_focus_y = 0.56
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


func _sync_actor_yaw() -> void:
	if actor != null:
		actor.rotation_degrees.y = yaw_deg
	if pedestal != null:
		pedestal.rotation_degrees.y = yaw_deg


func _update_camera() -> void:
	_sync_actor_yaw()
	if _is_headless:
		return
	if display != null and (display.size.x < 8.0 or display.size.y < 8.0):
		display.position = Vector2(2.0, 2.0)
		display.size = Vector2(maxf(16.0, size.x - 4.0), maxf(16.0, size.y - 4.0))
	var center_y := _focus_y if zoom_in else 1.16
	stage_ctrl.detail = false
	stage_ctrl.frame(StageCtrl.PITCH, zoom_in, Vector3(0.0, center_y, 0.0), 2.2)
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
