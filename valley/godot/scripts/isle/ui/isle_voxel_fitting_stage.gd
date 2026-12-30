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
const OutlinePostShader = preload("res://shaders/outline_post.gdshader")

signal yaw_changed(new_yaw_deg: float)
signal zoom_changed(is_zoomed: bool)

const MIRROR_PITCH_DEG: float = -16.5
const FULL_BODY_CENTER_Y: float = 1.14
const FULL_BODY_MIN_HEIGHT_M: float = 3.04
const FULL_BODY_MIN_WIDTH_M: float = 2.08
const DUO_FULL_BODY_MIN_WIDTH_M: float = 3.48
const DUO_HALF_SEP_M: float = 0.72
const ZOOM_MIN_HEIGHT_M: float = 1.66
const ZOOM_MIN_WIDTH_M: float = 1.32
const DUO_ZOOM_MIN_WIDTH_M: float = 2.52

const YAW_STEPS: Array[float] = [0.0, 36.0, 68.0, 134.0, 180.0, -134.0, -68.0, -36.0]
const HEADINGS: Array[String] = ["正面", "右前", "右侧", "右后", "背面", "左后", "左侧", "左前"]
const SLOT_TO_BOOK_LAYER: Dictionary = {
	"outfit": "top",
	"bottom": "bottom",
	"hat": "hat",
	"shoes": "shoes",
	"back": "back",
}

var view: SubViewport = null
var cam: Camera3D = null
var display: TextureRect = null
var book: Book = null
var book_secondary: Book = null
var actor: Actor = null
var actor_secondary: Actor = null
var pedestal: Node3D = null
var _turntable: Node3D = null

var yaw_deg: float = 0.0
var zoom_in: bool = false
var focus_slot: String = "outfit"
var bg_color: Color = Color("#EDE5D5")
var show_bezel: bool = true

var _focus_y: float = 1.18
var _target_focus_y: float = 1.18
var _target_yaw_deg: float = 0.0
var _yaw_animating: bool = false
var _dragging: bool = false
var _drag_start_x: float = 0.0
var _drag_start_yaw: float = 0.0
var _drag_moved: bool = false
var _is_headless: bool = false
var _duo_mode: bool = false
var _bezel_radius: int = 8
var _last_cam_size_m: float = FULL_BODY_MIN_HEIGHT_M
var _last_center_y_m: float = FULL_BODY_CENTER_Y
var _last_recipe: Dictionary = {}
var _last_secondary_recipe: Dictionary = {}
var _reaction_timer: float = 0.0
var _idle_render_acc: float = 0.0
var _needs_render: bool = false


func _init(p_bg_color: Color = Color("#EDE5D5")) -> void:
	bg_color = p_bg_color
	_is_headless = (DisplayServer.get_name() == "headless")
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = true


func _ready() -> void:
	set_process(false)
	resized.connect(_on_resized)
	visibility_changed.connect(_on_visibility_changed)
	if is_visible_in_tree():
		_ensure_scene()
		_update_camera()
		_request_render()
		set_process(true)


func _exit_tree() -> void:
	_teardown_scene()


func _ensure_scene() -> void:
	if view != null and is_instance_valid(view):
		return
	if book == null:
		book = Book.new()
	view = SubViewport.new()
	view.name = "FittingViewport"
	view.own_world_3d = true
	view.transparent_bg = false
	view.msaa_3d = Viewport.MSAA_DISABLED
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	view.use_taa = false
	view.use_debanding = false
	view.positional_shadow_atlas_size = 0
	view.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)

	cam = Camera3D.new()
	cam.near = 0.5
	cam.far = 120.0
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	view.add_child(cam)

	if not _is_headless:
		var rm := RenderingServer.get_current_rendering_method()
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = bg_color
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_sky_contribution = 0.0
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.ambient_light_color = Color("#8C8690")
		env.ambient_light_energy = 0.64 * (0.05 if rm == "gl_compatibility" else 1.0)
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.glow_enabled = false
		cam.environment = env

		# Lightweight unshadowed directional key light (zero shadow atlas overhead in fitting turntable!)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
		sun.light_color = Color("#FFF4EA")
		sun.light_energy = 1.04
		sun.shadow_enabled = false
		view.add_child(sun)

		if rm in ["forward_plus", "gl_compatibility", "mobile"]:
			var post := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(2.0, 2.0)
			post.mesh = quad
			post.extra_cull_margin = 16384.0
			post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var ink := ShaderMaterial.new()
			ink.shader = OutlinePostShader
			ink.set_shader_parameter("xray_active", false)
			ink.set_shader_parameter("xray_front_cutaway", false)
			ink.set_shader_parameter("indoor_mix", 0.0)
			ink.set_shader_parameter("rain_mix", 0.0)
			ink.set_shader_parameter("mist_far_strength", 0.0)
			ink.set_shader_parameter("mist_basin_strength", 0.0)
			ink.set_shader_parameter("dusk_mix", 0.0)
			ink.set_shader_parameter("night_mix", 0.0)
			# Crisp swatch-accurate outline without 13-tap HD2D bloom/fog distortion; UPDATE_ONCE has zero idle GPU cost.
			ink.set_shader_parameter("hd2d_enabled", false)
			ink.set_shader_parameter("turbo_mode", false)
			post.material_override = ink
			cam.add_child(post)

	_turntable = Node3D.new()
	_turntable.name = "FittingTurntable"
	view.add_child(_turntable)

	_build_wooden_pedestal()
	actor = Actor.new()
	_turntable.add_child(actor)
	actor.setup(book)
	actor.set_expression(2)
	actor.mode = 0
	if _duo_mode:
		_ensure_secondary_actor()

	if display == null or not is_instance_valid(display):
		display = TextureRect.new()
		display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		display.stretch_mode = TextureRect.STRETCH_SCALE
		display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		display.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(display)
	display.material = null
	if not _is_headless:
		display.texture = view.get_texture()


func _ensure_secondary_actor() -> void:
	if _turntable == null or not is_instance_valid(_turntable):
		return
	if book_secondary == null:
		book_secondary = Book.new()
	if actor_secondary == null or not is_instance_valid(actor_secondary):
		actor_secondary = Actor.new()
		actor_secondary.name = "FittingActorSecondary"
		_turntable.add_child(actor_secondary)
		actor_secondary.setup(book_secondary)
		actor_secondary.set_expression(2)
		actor_secondary.mode = 0


func _clear_secondary_actor() -> void:
	if actor_secondary != null and is_instance_valid(actor_secondary):
		if actor_secondary.get_parent() != null:
			actor_secondary.get_parent().remove_child(actor_secondary)
		actor_secondary.queue_free()
	actor_secondary = null
	book_secondary = null


func _teardown_scene() -> void:
	set_process(false)
	_dragging = false
	_yaw_animating = false
	_reaction_timer = 0.0
	_needs_render = false
	if display != null and is_instance_valid(display):
		display.texture = null
	if view != null and is_instance_valid(view):
		if view.get_parent() == self:
			remove_child(view)
		view.queue_free()
	view = null
	cam = null
	_turntable = null
	actor = null
	actor_secondary = null
	pedestal = null


func _request_render() -> void:
	if _is_headless or view == null or not is_instance_valid(view) or not is_visible_in_tree():
		return
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_needs_render = false


func _build_wooden_pedestal() -> void:
	pedestal = Node3D.new()
	pedestal.name = "FittingPedestal"
	if _turntable != null and is_instance_valid(_turntable):
		_turntable.add_child(pedestal)
	else:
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
	if cam != null and cam.environment != null:
		var rm := RenderingServer.get_current_rendering_method()
		cam.environment.background_color = bg_color
		cam.environment.ambient_light_color = Color("#8C8690")
		cam.environment.ambient_light_energy = 0.64 * (0.05 if rm == "gl_compatibility" else 1.0)


func set_bg_color(c: Color) -> void:
	bg_color = c
	_apply_stage_theme()
	_request_render()
	queue_redraw()


func _on_visibility_changed() -> void:
	var vis := is_visible_in_tree()
	if not vis:
		_teardown_scene()
		return
	var had_view := (view != null and is_instance_valid(view))
	if not had_view:
		if _duo_mode and not _last_recipe.is_empty() and not _last_secondary_recipe.is_empty():
			if book == null:
				book = Bridge.book_from_recipe(_last_recipe, "clover")
			if book_secondary == null:
				book_secondary = Bridge.book_from_recipe(_last_secondary_recipe, "clover")
		elif not _last_recipe.is_empty() and book == null:
			book = Bridge.book_from_recipe(_last_recipe, "clover")
	_ensure_scene()
	if had_view:
		if _duo_mode and not _last_recipe.is_empty() and not _last_secondary_recipe.is_empty():
			book = Bridge.book_from_recipe(_last_recipe, "clover")
			book_secondary = Bridge.book_from_recipe(_last_secondary_recipe, "clover")
			if actor != null:
				actor.apply_book(book)
			_ensure_secondary_actor()
			if actor_secondary != null:
				actor_secondary.apply_book(book_secondary)
		elif not _last_recipe.is_empty():
			_clear_secondary_actor()
			book = Bridge.book_from_recipe(_last_recipe, "clover")
			if actor != null:
				actor.apply_book(book)
	_apply_stage_theme()
	_update_camera()
	_request_render()
	set_process(not _is_headless)


func _on_resized() -> void:
	var inset := 2.0 if show_bezel else 1.0
	if display != null and is_instance_valid(display):
		display.position = Vector2(inset, inset)
		display.size = Vector2(maxf(24.0, size.x - inset * 2.0), maxf(24.0, size.y - inset * 2.0))
	_update_camera()
	_request_render()
	queue_redraw()


func is_duo_mode() -> bool:
	return _duo_mode


func apply_preview_recipe(composed_recipe: Dictionary, reaction_kind: String = "") -> void:
	_duo_mode = false
	_last_secondary_recipe = {}
	_clear_secondary_actor()
	_last_recipe = composed_recipe.duplicate(true)
	book = Bridge.book_from_recipe(composed_recipe, "clover")
	if is_visible_in_tree():
		_ensure_scene()
	if actor != null and is_instance_valid(actor):
		actor.apply_book(book)
		if not reaction_kind.is_empty():
			actor.trigger_fitting_reaction(reaction_kind)
			_reaction_timer = 0.95
			if _is_headless:
				actor.pose(0.08)
	_update_camera()
	_request_render()
	queue_redraw()


func apply_duo_recipes(left_recipe: Dictionary, right_recipe: Dictionary, reaction_kind: String = "") -> void:
	_duo_mode = true
	_last_recipe = left_recipe.duplicate(true)
	_last_secondary_recipe = right_recipe.duplicate(true)
	book = Bridge.book_from_recipe(left_recipe, "clover")
	book_secondary = Bridge.book_from_recipe(right_recipe, "clover")
	if is_visible_in_tree():
		_ensure_scene()
	if actor != null and is_instance_valid(actor):
		actor.apply_book(book)
		_ensure_secondary_actor()
		if actor_secondary != null and is_instance_valid(actor_secondary):
			actor_secondary.apply_book(book_secondary)
		if not reaction_kind.is_empty():
			actor.trigger_fitting_reaction(reaction_kind)
			if actor_secondary != null and is_instance_valid(actor_secondary):
				actor_secondary.trigger_fitting_reaction(reaction_kind)
			_reaction_timer = 0.95
			if _is_headless:
				actor.pose(0.08)
				if actor_secondary != null and is_instance_valid(actor_secondary):
					actor_secondary.pose(0.08)
	_update_camera()
	_request_render()
	queue_redraw()


func update_live_ugc_layer(slot_k: String, ugc_d: Dictionary, palette_hex: Array, split_full_dress: bool = false) -> bool:
	## 60x fast-path for Pattern Studio painting: mutates ONLY the painted layer texture in-place
	## with 0 PaintBook allocations and 0 VoxelActorRig mesh rebuilds!
	if _is_headless or not is_visible_in_tree() or book == null or actor == null or not is_instance_valid(actor):
		return false
	var layer_k := String(SLOT_TO_BOOK_LAYER.get(slot_k, ""))
	if layer_k.is_empty() or not actor.maps.has(layer_k):
		return false
	book.rebuild(layer_k)
	if slot_k == "outfit" and split_full_dress:
		book.apply_ugc_design(layer_k, ugc_d, palette_hex, 0.0, 0.56)
	else:
		book.apply_ugc_design(layer_k, ugc_d, palette_hex)
	(actor.maps[layer_k] as ImageTexture).update(book.images[layer_k])
	if slot_k == "outfit" and split_full_dress and actor.maps.has("bottom"):
		book.rebuild("bottom")
		book.apply_ugc_design("bottom", ugc_d, palette_hex, 0.50, 1.0)
		(actor.maps["bottom"] as ImageTexture).update(book.images["bottom"])
	_request_render()
	return true


func trigger_reaction(reaction_kind: String) -> void:
	if actor != null and is_instance_valid(actor) and not reaction_kind.is_empty():
		actor.trigger_fitting_reaction(reaction_kind)
		if _duo_mode and actor_secondary != null and is_instance_valid(actor_secondary):
			actor_secondary.trigger_fitting_reaction(reaction_kind)
		_reaction_timer = 0.95
		if _is_headless:
			actor.pose(0.08)
			if _duo_mode and actor_secondary != null and is_instance_valid(actor_secondary):
				actor_secondary.pose(0.08)
		else:
			_request_render()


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
	_request_render()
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
	_request_render()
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
	var inset := 2.0 if show_bezel else 1.0
	var disp_w := maxf(24.0, size.x - inset * 2.0)
	var disp_h := maxf(24.0, size.y - inset * 2.0)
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
		"duo_mode": _duo_mode,
	}


func _sync_actor_yaw() -> void:
	if _duo_mode:
		if _turntable != null:
			_turntable.rotation_degrees.y = yaw_deg
		if pedestal != null:
			pedestal.rotation_degrees.y = 0.0
			pedestal.scale = Vector3(2.34, 1.0, 1.28)
		if actor != null:
			actor.position = Vector3(-DUO_HALF_SEP_M, 0.0, 0.0)
			actor.rotation_degrees.y = 8.0
		if actor_secondary != null and is_instance_valid(actor_secondary):
			actor_secondary.position = Vector3(DUO_HALF_SEP_M, 0.0, 0.0)
			actor_secondary.rotation_degrees.y = -8.0
	else:
		if _turntable != null:
			_turntable.rotation_degrees.y = 0.0
		if actor != null:
			actor.position = Vector3.ZERO
			actor.rotation_degrees.y = yaw_deg
		if pedestal != null:
			pedestal.scale = Vector3.ONE
			pedestal.rotation_degrees.y = yaw_deg


func _update_camera() -> void:
	_sync_actor_yaw()
	var inset := 2.0 if show_bezel else 1.0
	if display != null:
		display.position = Vector2(inset, inset)
		display.size = Vector2(maxf(24.0, size.x - inset * 2.0), maxf(24.0, size.y - inset * 2.0))
		display.material = null
	var vp_w := maxi(24, int(roundf(display.size.x if display != null else maxf(24.0, size.x - inset * 2.0))))
	var vp_h := maxi(24, int(roundf(display.size.y if display != null else maxf(24.0, size.y - inset * 2.0))))
	var aspect := float(vp_w) / float(maxi(1, vp_h))

	var head_top := actor.get_head_top_m() if (actor != null and actor.has_method("get_head_top_m")) else 2.06
	if _duo_mode and actor_secondary != null and is_instance_valid(actor_secondary) and actor_secondary.has_method("get_head_top_m"):
		head_top = maxf(head_top, actor_secondary.get_head_top_m())
	var dyn_full_h := maxf(FULL_BODY_MIN_HEIGHT_M, head_top + 0.88)
	var center_y := _focus_y if zoom_in else FULL_BODY_CENTER_Y
	var min_w := (DUO_ZOOM_MIN_WIDTH_M if _duo_mode else ZOOM_MIN_WIDTH_M) if zoom_in else (DUO_FULL_BODY_MIN_WIDTH_M if _duo_mode else FULL_BODY_MIN_WIDTH_M)
	var ortho_h := maxf(ZOOM_MIN_HEIGHT_M, min_w / maxf(0.25, aspect)) if zoom_in else maxf(dyn_full_h, min_w / maxf(0.25, aspect))
	_last_cam_size_m = ortho_h
	_last_center_y_m = center_y

	if _is_headless or view == null or cam == null:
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


func _process(delta: float) -> void:
	if not is_visible_in_tree() or _is_headless:
		set_process(false)
		return
	var cam_dirty := false
	var damp_k := 1.0 - exp(-12.0 * clampf(delta, 0.0, 0.1))
	if _yaw_animating and not _dragging:
		var diff := rad_to_deg(angle_difference(deg_to_rad(yaw_deg), deg_to_rad(_target_yaw_deg)))
		if absf(diff) <= 0.6:
			yaw_deg = _target_yaw_deg
			_yaw_animating = false
		else:
			yaw_deg = wrapf(yaw_deg + diff * damp_k, -180.0, 180.0)
		_sync_actor_yaw()
		yaw_changed.emit(yaw_deg)
		cam_dirty = true
	if absf(_focus_y - _target_focus_y) > 0.004:
		_focus_y = lerpf(_focus_y, _target_focus_y, damp_k)
		cam_dirty = true
	elif _focus_y != _target_focus_y:
		_focus_y = _target_focus_y
		cam_dirty = true
	var need_render := cam_dirty or _needs_render
	if _reaction_timer > 0.0:
		_reaction_timer = maxf(0.0, _reaction_timer - delta)
		if actor != null and is_instance_valid(actor):
			actor.pose(delta)
		if _duo_mode and actor_secondary != null and is_instance_valid(actor_secondary):
			actor_secondary.pose(delta)
		need_render = true
	else:
		# Throttled ~8 Hz gentle idle breathing/blink instead of 60 Hz continuous GPU passes!
		_idle_render_acc += delta
		if _idle_render_acc >= 0.125:
			if actor != null and is_instance_valid(actor):
				actor.pose(_idle_render_acc)
			if _duo_mode and actor_secondary != null and is_instance_valid(actor_secondary):
				actor_secondary.pose(_idle_render_acc)
			_idle_render_acc = 0.0
			need_render = true
	if cam_dirty:
		_update_camera()
	if need_render:
		_request_render()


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
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_dragging = false
			_drag_moved = false
			return
		var dx := mm.position.x - _drag_start_x
		if absf(dx) > 2.0:
			_drag_moved = true
		yaw_deg = wrapf(_drag_start_yaw + dx * 0.92, -180.0, 180.0)
		_target_yaw_deg = yaw_deg
		_sync_actor_yaw()
		_update_camera()
		_request_render()
		yaw_changed.emit(yaw_deg)
		accept_event()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if show_bezel:
		M._draw_round_box(self, r, bg_color, M.COL_RULE, 1, _bezel_radius)
	else:
		M._draw_round_box(self, r, bg_color, bg_color, 0, maxi(0, _bezel_radius - 2))
