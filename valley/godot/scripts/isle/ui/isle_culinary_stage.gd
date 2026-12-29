extends Control
class_name IsleCulinaryStage
## Embedded 3D Orthographic Culinary Hearth & Dish Turntable for Freeform Cooking UI.
## - On-demand SubViewport rendering (UPDATE_DISABLED when settled -> zero idle GPU cost).
## - Empty pot state renders a charming 3D waiting vessel matching active method + ceramic glaze.
## - Active pot state renders the live procedural 3D dish from IsleItemModelForge with 360-deg spin,
##   damped spring squash-and-hop on ingredient toss, and warm burner sizzle during cooking.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const OutlinePostShader = preload("res://shaders/outline_post.gdshader")

const CAM_PITCH_DEG: float = -27.5
const DEFAULT_YAW_DEG: float = 24.0
const STAGE_BG_HEX: String = "#EAE1CF"

var db: IsleContentDBScript = null
var catalog: ValleyCatalog = null

var _view: SubViewport = null
var _cam: Camera3D = null
var _display: TextureRect = null
var _turntable: Node3D = null
var _pedestal_root: Node3D = null
var _dish_root: Node3D = null
var _ember_ring: MeshInstance3D = null
var _ember_mat: StandardMaterial3D = null

var _is_headless: bool = false
var _dna: String = ""
var _method: String = "stew"
var _glaze: String = "cream"
var _model_dirty: bool = true

var yaw_deg: float = DEFAULT_YAW_DEG
var _target_yaw_deg: float = DEFAULT_YAW_DEG
var _yaw_animating: bool = false
var _bounce_t: float = -1.0
var _sizzle_t: float = -1.0
var _live_steam_timer: float = 0.0
var _has_hot_dish: bool = false


func _init() -> void:
	_is_headless = (DisplayServer.get_name() == "headless")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = true


func _ready() -> void:
	set_process(false)
	resized.connect(_on_resized)
	visibility_changed.connect(_on_visibility_changed)
	if is_visible_in_tree():
		_ensure_scene()
		_rebuild_if_needed()
		_update_camera_and_pose()
		_request_render()


func _exit_tree() -> void:
	_teardown_scene()


func configure(p_db: IsleContentDBScript, p_catalog: ValleyCatalog = null) -> void:
	db = p_db
	catalog = p_catalog
	_model_dirty = true
	if is_visible_in_tree():
		_ensure_scene()
		_rebuild_if_needed()
		_request_render()


func set_culinary_state(dna_variant: String, method_id: String, glaze_id: String) -> void:
	var clean_m: String = method_id if not method_id.is_empty() else "stew"
	var clean_g: String = glaze_id if not glaze_id.is_empty() else "cream"
	if _dna == dna_variant and _method == clean_m and _glaze == clean_g and not _model_dirty:
		return
	_dna = dna_variant
	_method = clean_m
	_glaze = clean_g
	_model_dirty = true
	if is_visible_in_tree():
		_ensure_scene()
		_rebuild_if_needed()
		_update_camera_and_pose()
		_request_render()


func add_yaw(delta_deg: float) -> void:
	yaw_deg = wrapf(yaw_deg + delta_deg, -180.0, 180.0)
	_target_yaw_deg = yaw_deg
	_yaw_animating = false
	_update_camera_and_pose()
	_request_render()


func trigger_spin_step(step_deg: float = 90.0) -> void:
	_target_yaw_deg = yaw_deg + step_deg
	_yaw_animating = true
	if _bounce_t < 0.0:
		_bounce_t = 0.08
	_wake_motion()


func trigger_toss_bounce() -> void:
	_bounce_t = 0.0
	_target_yaw_deg = yaw_deg + 16.0
	_yaw_animating = true
	_wake_motion()


func set_sizzle_progress(progress_01: float) -> void:
	if progress_01 < 0.0:
		if _sizzle_t >= 0.0:
			_sizzle_t = -1.0
			_update_ember_glow(0.0)
			_update_camera_and_pose()
			_request_render()
		return
	_sizzle_t = clampf(progress_01, 0.0, 1.0)
	_update_ember_glow(_sizzle_t)
	_update_camera_and_pose()
	_request_render()


func _wake_motion() -> void:
	if _is_headless or not is_visible_in_tree():
		yaw_deg = wrapf(_target_yaw_deg, -180.0, 180.0)
		_target_yaw_deg = yaw_deg
		_yaw_animating = false
		_bounce_t = -1.0
		return
	set_process(true)
	_request_render()


func _process(delta: float) -> void:
	if _is_headless or not is_visible_in_tree():
		set_process(false)
		return
	var active: bool = false
	if _yaw_animating:
		var diff: float = _target_yaw_deg - yaw_deg
		if absf(diff) <= 0.45:
			yaw_deg = wrapf(_target_yaw_deg, -180.0, 180.0)
			_target_yaw_deg = yaw_deg
			_yaw_animating = false
		else:
			yaw_deg += diff * minf(1.0, delta * 14.0)
			active = true
	if _bounce_t >= 0.0:
		_bounce_t += delta
		if _bounce_t >= 0.28:
			_bounce_t = -1.0
		else:
			active = true
	if _sizzle_t >= 0.0:
		active = true
	_update_camera_and_pose()
	_request_render()
	if not active:
		set_process(false)


func _on_resized() -> void:
	if not is_visible_in_tree():
		return
	_ensure_scene()
	_sync_viewport_size()
	_update_camera_and_pose()
	_request_render()


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		_ensure_scene()
		_sync_viewport_size()
		_rebuild_if_needed()
		_update_camera_and_pose()
		_request_render()
	else:
		set_process(false)
		if _view != null and is_instance_valid(_view):
			_view.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _ensure_scene() -> void:
	if _view != null and is_instance_valid(_view):
		_sync_viewport_size()
		return
	_view = SubViewport.new()
	_view.name = "CulinaryStageViewport"
	_view.own_world_3d = true
	_view.transparent_bg = false
	_view.msaa_3d = Viewport.MSAA_DISABLED
	_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_view.use_taa = false
	_view.use_debanding = false
	_view.positional_shadow_atlas_size = 0
	_view.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)

	_cam = Camera3D.new()
	_cam.near = 0.2
	_cam.far = 32.0
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_view.add_child(_cam)

	if not _is_headless:
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(STAGE_BG_HEX)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_sky_contribution = 0.0
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.ambient_light_color = Color("#9A9296")
		env.ambient_light_energy = 0.70
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.glow_enabled = false
		_cam.environment = env

		var key_sun := DirectionalLight3D.new()
		key_sun.rotation_degrees = Vector3(-48.0, -34.0, 0.0)
		key_sun.light_color = Color("#FFF5E8")
		key_sun.light_energy = 1.06
		key_sun.shadow_enabled = false
		_view.add_child(key_sun)

		var fill_sun := DirectionalLight3D.new()
		fill_sun.rotation_degrees = Vector3(-20.0, 142.0, 0.0)
		fill_sun.light_color = Color("#F2DEC8")
		fill_sun.light_energy = 0.34
		fill_sun.shadow_enabled = false
		_view.add_child(fill_sun)

		var rm := RenderingServer.get_current_rendering_method()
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
			ink.set_shader_parameter("hd2d_enabled", false)
			ink.set_shader_parameter("turbo_mode", rm == "gl_compatibility")
			post.material_override = ink
			_cam.add_child(post)

	_turntable = Node3D.new()
	_turntable.name = "CulinaryTurntable"
	_view.add_child(_turntable)

	_pedestal_root = Node3D.new()
	_pedestal_root.name = "HearthPedestal"
	_turntable.add_child(_pedestal_root)

	_dish_root = Node3D.new()
	_dish_root.name = "DishHolder"
	_turntable.add_child(_dish_root)

	if _display == null or not is_instance_valid(_display):
		_display = TextureRect.new()
		_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_display.stretch_mode = TextureRect.STRETCH_SCALE
		_display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_display)
	if not _is_headless:
		_display.texture = _view.get_texture()
	_sync_viewport_size()


func _sync_viewport_size() -> void:
	var w: int = maxi(16, int(roundf(size.x)))
	var h: int = maxi(16, int(roundf(size.y)))
	if _view != null and is_instance_valid(_view):
		var target_sz := Vector2i(w, h)
		if _view.size != target_sz:
			_view.size = target_sz
	if _display != null and is_instance_valid(_display):
		_display.position = Vector2.ZERO
		_display.size = Vector2(float(w), float(h))


func _teardown_scene() -> void:
	set_process(false)
	if _display != null and is_instance_valid(_display):
		_display.texture = null
	if _view != null and is_instance_valid(_view):
		if _view.get_parent() == self:
			remove_child(_view)
		_view.queue_free()
	_view = null
	_cam = null
	_turntable = null
	_pedestal_root = null
	_dish_root = null
	_ember_ring = null
	_ember_mat = null


func _request_render() -> void:
	if _is_headless or _view == null or not is_instance_valid(_view) or not is_visible_in_tree():
		return
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE


func _update_camera_and_pose() -> void:
	if _cam == null or not is_instance_valid(_cam) or _turntable == null or not is_instance_valid(_turntable):
		return
	var aspect: float = maxf(0.5, maxf(16.0, size.x) / maxf(16.0, size.y))
	var min_h_m: float = 0.72
	var min_w_m: float = 0.86
	_cam.size = maxf(min_h_m, min_w_m / aspect)

	var pitch_rad: float = deg_to_rad(CAM_PITCH_DEG)
	var cam_basis := Basis.from_euler(Vector3(pitch_rad, 0.0, 0.0))
	var focus := Vector3(0.0, 0.165, 0.0)
	_cam.transform = Transform3D(cam_basis, focus + cam_basis.z * 4.5)

	var spin_add: float = 0.0
	var rock_z: float = 0.0
	var hop_y: float = 0.0
	var scl := Vector3.ONE

	if _bounce_t >= 0.0:
		var bt: float = clampf(_bounce_t / 0.28, 0.0, 1.0)
		var wave: float = sin(bt * PI * 2.2) * (1.0 - bt)
		scl = Vector3(1.0 - wave * 0.09, 1.0 + wave * 0.13, 1.0 - wave * 0.09)
		hop_y = maxf(0.0, sin(bt * PI) * 0.045 * (1.0 - bt * 0.4))

	if _sizzle_t >= 0.0:
		var st: float = _sizzle_t
		var ease_spin: float = 1.0 - pow(1.0 - st, 3.0)
		spin_add = ease_spin * 360.0
		rock_z = sin(st * TAU * 4.0) * (1.0 - st) * 5.5
		hop_y += absf(sin(st * TAU * 3.0)) * (1.0 - st) * 0.028

	_turntable.rotation_degrees = Vector3(0.0, yaw_deg + spin_add, 0.0)
	if _dish_root != null and is_instance_valid(_dish_root):
		_dish_root.position = Vector3(0.0, hop_y, 0.0)
		_dish_root.rotation_degrees = Vector3(0.0, 0.0, rock_z)
		_dish_root.scale = scl


func _update_ember_glow(sizzle_01: float) -> void:
	if _ember_mat == null:
		return
	var is_cold: bool = (_method == "chill")
	if is_cold:
		_ember_mat.albedo_color = Color("#88C8BE").lerp(Color("#BCECE4"), sizzle_01 * 0.65)
		_ember_mat.emission_enabled = sizzle_01 > 0.01
		_ember_mat.emission = Color("#9ADCD2")
		_ember_mat.emission_energy_multiplier = sizzle_01 * 0.45
	else:
		_ember_mat.albedo_color = Color("#EE9248").lerp(Color("#FFD26A"), sizzle_01 * 0.85)
		_ember_mat.emission_enabled = true
		_ember_mat.emission = Color("#F49B4E").lerp(Color("#FFCE64"), sizzle_01)
		_ember_mat.emission_energy_multiplier = 0.22 + sizzle_01 * 0.85


func _rebuild_if_needed() -> void:
	if not _model_dirty:
		return
	_model_dirty = false
	if _is_headless or _pedestal_root == null or _dish_root == null:
		return
	for ch in _pedestal_root.get_children():
		ch.free()
	for ch2 in _dish_root.get_children():
		ch2.free()

	_build_hearth_pedestal()
	if not _dna.is_empty() and db != null:
		var ev: Dictionary = IsleProceduralCookingScript.evaluate_dna(_dna, db)
		_has_hot_dish = bool(ev.get("is_hot", true))
		var dish_node: Node3D = IsleItemModelForgeScript.build_item_model(
			IsleProceduralCookingScript.CUSTOM_DISH_ITEM_ID,
			db,
			catalog,
			_dna,
			{},
			false
		)
		_dish_root.add_child(dish_node)
	else:
		_has_hot_dish = (_method != "chill")
		_build_waiting_vessel()


func _build_hearth_pedestal() -> void:
	# Cozy beechwood Lazy-Susan turntable + stove burner / chill trivet ring
	_add_cyl(_pedestal_root, Vector3(0.0, -0.026, 0.0), 0.355, 0.335, 0.028, Color("#A87948"), 20)
	_add_cyl(_pedestal_root, Vector3(0.0, -0.008, 0.0), 0.338, 0.348, 0.016, Color("#CCA06C"), 20)
	var grate_col: Color = Color("#587478") if _method == "chill" else Color("#4C4F58")
	_add_cyl(_pedestal_root, Vector3(0.0, 0.002, 0.0), 0.262, 0.268, 0.008, grate_col, 18)

	_ember_mat = StandardMaterial3D.new()
	_ember_mat.roughness = 0.55
	_update_ember_glow(maxf(0.0, _sizzle_t))
	var em_mesh := CylinderMesh.new()
	em_mesh.top_radius = 0.232
	em_mesh.bottom_radius = 0.236
	em_mesh.height = 0.009
	em_mesh.radial_segments = 18
	_ember_ring = MeshInstance3D.new()
	_ember_ring.mesh = em_mesh
	_ember_ring.material_override = _ember_mat
	_ember_ring.position = Vector3(0.0, 0.004, 0.0)
	_pedestal_root.add_child(_ember_ring)

	_add_cyl(_pedestal_root, Vector3(0.0, 0.006, 0.0), 0.198, 0.198, 0.008, grate_col.lightened(0.08), 16)
	for gi in range(4):
		var ang: float = float(gi) * PI * 0.5 + PI * 0.25
		_add_box(
			_pedestal_root,
			Vector3(cos(ang) * 0.225, 0.009, sin(ang) * 0.225),
			Vector3(0.026, 0.010, 0.086),
			grate_col,
			Vector3(0.0, rad_to_deg(-ang), 0.0)
		)


func _build_waiting_vessel() -> void:
	var gdef: Dictionary = IsleProceduralCookingScript.get_glaze_def(_glaze)
	var vessel_c := Color.html(String(gdef.get("vessel_hex", "#FAF6EE")))
	var rim_c := Color.html(String(gdef.get("rim_hex", "#E8C058")))
	var tray_c := Color.html(String(gdef.get("tray_hex", "#B88454")))

	match _method:
		"sear":
			# Sizzling skillet with enamel rim, wooden handle & melting golden butter pat
			_add_cyl(_dish_root, Vector3(0.0, 0.032, 0.0), 0.265, 0.225, 0.048, Color("#464A54"), 16)
			_add_cyl(_dish_root, Vector3(0.0, 0.056, 0.0), 0.270, 0.262, 0.012, vessel_c, 16)
			_add_cyl(_dish_root, Vector3(0.0, 0.046, 0.0), 0.225, 0.225, 0.014, Color("#585C68"), 14)
			_add_box(_dish_root, Vector3(0.32, 0.056, 0.0), Vector3(0.18, 0.028, 0.046), Color("#A67246"), Vector3(0.0, 0.0, 5.0))
			_add_cyl(_dish_root, Vector3(0.02, 0.054, 0.01), 0.095, 0.095, 0.008, Color("#F6DF88"), 12)
			_add_box(_dish_root, Vector3(0.0, 0.068, 0.0), Vector3(0.072, 0.030, 0.064), Color("#FCE478"), Vector3(0.0, 18.0, 0.0))
		"bake":
			# Fluted ceramic pie/tart dish with unbaked golden pastry shell waiting for fillings
			_add_cyl(_dish_root, Vector3(0.0, 0.062, 0.0), 0.265, 0.205, 0.105, vessel_c, 16)
			_add_cyl(_dish_root, Vector3(0.0, 0.114, 0.0), 0.275, 0.266, 0.020, rim_c, 16)
			_add_cyl(_dish_root, Vector3(0.0, 0.110, 0.0), 0.232, 0.220, 0.022, Color("#ECD096"), 14)
		"chill":
			# Wide glazed cold salad bowl with crisp dew-fresh greens
			_add_cyl(_dish_root, Vector3(0.0, 0.056, 0.0), 0.265, 0.185, 0.096, vessel_c, 16)
			_add_cyl(_dish_root, Vector3(0.0, 0.104, 0.0), 0.272, 0.265, 0.018, rim_c, 16)
			_add_cyl(_dish_root, Vector3(0.0, 0.094, 0.0), 0.215, 0.215, 0.018, Color("#92CE82"), 14)
		"brew":
			# Wooden tea tray with open ceramic kettle & waiting cup
			_add_box(_dish_root, Vector3(0.0, 0.024, 0.0), Vector3(0.52, 0.036, 0.36), tray_c)
			_add_cyl(_dish_root, Vector3(-0.09, 0.125, -0.01), 0.122, 0.105, 0.175, vessel_c, 14)
			_add_cyl(_dish_root, Vector3(-0.09, 0.216, -0.01), 0.096, 0.096, 0.016, rim_c, 12)
			_add_box(_dish_root, Vector3(-0.23, 0.135, -0.01), Vector3(0.064, 0.11, 0.028), rim_c)
			_add_cyl(_dish_root, Vector3(0.14, 0.088, 0.04), 0.074, 0.056, 0.092, vessel_c, 12)
			_add_cyl(_dish_root, Vector3(0.14, 0.132, 0.04), 0.068, 0.068, 0.012, Color("#F2DEC0"), 12)
		_:
			# Cozy two-ear simmering soup pot with clear warm broth waiting for ingredients
			_add_cyl(_dish_root, Vector3(0.0, 0.092, 0.0), 0.245, 0.205, 0.165, vessel_c, 16)
			_add_cyl(_dish_root, Vector3(0.0, 0.174, 0.0), 0.256, 0.248, 0.022, rim_c, 16)
			_add_cyl(_dish_root, Vector3(0.0, 0.166, 0.0), 0.218, 0.218, 0.018, Color("#F4E2B8"), 14)
			_add_box(_dish_root, Vector3(-0.268, 0.148, 0.0), Vector3(0.046, 0.026, 0.076), rim_c)
			_add_box(_dish_root, Vector3(0.268, 0.148, 0.0), Vector3(0.046, 0.026, 0.076), rim_c)


static func _make_mat(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.72
	return mat


static func _add_cyl(parent: Node3D, pos: Vector3, top_r: float, bot_r: float, h: float, col: Color, segs: int = 14) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = h
	cm.radial_segments = segs
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = _make_mat(col)
	mi.position = pos
	parent.add_child(mi)


static func _add_box(parent: Node3D, pos: Vector3, sz: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = _make_mat(col)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
