extends Control
class_name IsleCulinaryStage
## Embedded 3D Pixel-Cel Culinary Hearth & Dish Turntable for Freeform Cooking UI.
## - Integer 2x pixel-art SubViewport sampling + miniature-calibrated depth/normal ink outlines
##   so 3D cookware & dishes share the exact pixel grain of MaiValley's 32x32 icons & world.
## - Stepped cel-toon shading (DIFFUSE_TOON + SPECULAR_TOON) against a cozy dark hearth recess (#463E39)
##   with a sculpted tabletop cassette stove (hot methods) or walnut ice-stone platter (chill).
## - On-demand SubViewport rendering (UPDATE_DISABLED when settled -> zero idle GPU cost).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const OutlinePostShader = preload("res://shaders/outline_post.gdshader")

const CAM_PITCH_DEG: float = -27.5
const DEFAULT_YAW_DEG: float = 24.0
const STAGE_BG_HEX: String = "#F2ECE0"

var db: IsleContentDBScript = null
var catalog: ValleyCatalog = null

var _view: SubViewport = null
var _cam: Camera3D = null
var _display: TextureRect = null
var _turntable: Node3D = null
var _pedestal_root: Node3D = null
var _dish_root: Node3D = null
var _flame_nodes: Array[MeshInstance3D] = []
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
		var rm := RenderingServer.get_current_rendering_method()
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(STAGE_BG_HEX)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_sky_contribution = 0.0
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.ambient_light_color = Color("#96867E")
		env.ambient_light_energy = 0.46 * (0.08 if rm == "gl_compatibility" else 1.0)
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.glow_enabled = false
		_cam.environment = env

		# Calibrated 3-point cel food lighting: zero >1.0 top-surface blowout so broths, crusts & glazes stay rich & saturated!
		var key_sun := DirectionalLight3D.new()
		key_sun.rotation_degrees = Vector3(-40.0, -38.0, 0.0)
		key_sun.light_color = Color("#FFF4E4")
		key_sun.light_energy = 0.72
		key_sun.shadow_enabled = false
		_view.add_child(key_sun)

		var fill_sun := DirectionalLight3D.new()
		fill_sun.rotation_degrees = Vector3(-14.0, 138.0, 0.0)
		fill_sun.light_color = Color("#E8BFA0")
		fill_sun.light_energy = 0.24
		fill_sun.shadow_enabled = false
		_view.add_child(fill_sun)

		var rim_sun := DirectionalLight3D.new()
		rim_sun.rotation_degrees = Vector3(-24.0, 174.0, 0.0)
		rim_sun.light_color = Color("#FFE6CA")
		rim_sun.light_energy = 0.16
		rim_sun.shadow_enabled = false
		_view.add_child(rim_sun)

		if rm in ["forward_plus", "gl_compatibility", "mobile"]:
			var post := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(2.0, 2.0)
			post.mesh = quad
			post.extra_cull_margin = 16384.0
			post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var ink := ShaderMaterial.new()
			ink.shader = OutlinePostShader
			ink.set_shader_parameter("outline_color", Color("#382325"))
			ink.set_shader_parameter("depth_threshold", 0.058)
			ink.set_shader_parameter("normal_threshold", 0.70)
			ink.set_shader_parameter("relief_highlight", 0.052)
			ink.set_shader_parameter("cavity_ao_strength", 0.76)
			ink.set_shader_parameter("xray_active", false)
			ink.set_shader_parameter("xray_front_cutaway", false)
			ink.set_shader_parameter("indoor_mix", 0.0)
			ink.set_shader_parameter("rain_mix", 0.0)
			ink.set_shader_parameter("mist_far_strength", 0.0)
			ink.set_shader_parameter("mist_basin_strength", 0.0)
			ink.set_shader_parameter("dusk_mix", 0.0)
			ink.set_shader_parameter("night_mix", 0.0)
			ink.set_shader_parameter("hd2d_enabled", false)
			ink.set_shader_parameter("turbo_mode", false)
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
	var disp_w: int = maxi(16, int(roundf(size.x)))
	var disp_h: int = maxi(16, int(roundf(size.y)))
	# Exact integer 2x pixel-art grid when stage height >= 84px so 3D outlines match 32x32 pixel icons 1:1!
	var px_div: int = 2 if disp_h >= 84 else 1
	var vp_w: int = maxi(16, disp_w / px_div)
	var vp_h: int = maxi(16, disp_h / px_div)
	if _view != null and is_instance_valid(_view):
		var target_sz := Vector2i(vp_w, vp_h)
		if _view.size != target_sz:
			_view.size = target_sz
	if _display != null and is_instance_valid(_display):
		_display.position = Vector2.ZERO
		_display.size = Vector2(float(vp_w * px_div), float(vp_h * px_div))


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
	_flame_nodes.clear()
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
	var is_tall_dish: bool = (not _dna.is_empty()) and (_method in ["chill", "brew"])
	var min_h_m: float = 0.78 if is_tall_dish else 0.68
	var min_w_m: float = 0.88
	_cam.size = maxf(min_h_m, min_w_m / aspect)

	var pitch_rad: float = deg_to_rad(CAM_PITCH_DEG)
	var cam_basis := Basis.from_euler(Vector3(pitch_rad, 0.0, 0.0))
	var focus_y: float = 0.185 if is_tall_dish else 0.135
	var focus := Vector3(0.0, focus_y, 0.0)
	_cam.transform = Transform3D(cam_basis, focus + cam_basis.z * 4.5)

	var spin_add: float = 0.0
	var rock_z: float = 0.0
	var hop_y: float = 0.0
	var scl := Vector3.ONE

	if _bounce_t >= 0.0:
		var bt: float = clampf(_bounce_t / 0.28, 0.0, 1.0)
		var wave: float = sin(bt * PI * 2.2) * (1.0 - bt)
		scl = Vector3(1.0 - wave * 0.09, 1.0 + wave * 0.13, 1.0 - wave * 0.09)
		hop_y = maxf(0.0, sin(bt * PI) * 0.042 * (1.0 - bt * 0.4))

	if _sizzle_t >= 0.0:
		var st: float = _sizzle_t
		var ease_spin: float = 1.0 - pow(1.0 - st, 3.0)
		spin_add = ease_spin * 360.0
		rock_z = sin(st * TAU * 4.0) * (1.0 - st) * 5.2
		hop_y += absf(sin(st * TAU * 3.0)) * (1.0 - st) * 0.026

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
		_ember_mat.albedo_color = Color("#7EC4BC").lerp(Color("#B2EAE4"), sizzle_01 * 0.55)
		_ember_mat.emission_enabled = sizzle_01 > 0.02
		_ember_mat.emission = Color("#7CC4BC")
		_ember_mat.emission_energy_multiplier = sizzle_01 * 0.25
	else:
		_ember_mat.albedo_color = Color("#6CE0F4").lerp(Color("#FFD262"), 0.45 + sizzle_01 * 0.55)
		_ember_mat.emission_enabled = true
		_ember_mat.emission = Color("#F49E4C").lerp(Color("#FFDA6A"), sizzle_01)
		_ember_mat.emission_energy_multiplier = 0.45 + sizzle_01 * 0.95
		for fi in range(_flame_nodes.size()):
			var fn := _flame_nodes[fi]
			if fn != null and is_instance_valid(fn):
				var pulse: float = 1.0 + sizzle_01 * (0.45 + 0.20 * sin(sizzle_01 * TAU * 5.0 + float(fi)))
				fn.scale = Vector3(1.0, pulse, 1.0)


func _rebuild_if_needed() -> void:
	if not _model_dirty:
		return
	_model_dirty = false
	if _is_headless or _pedestal_root == null or _dish_root == null:
		return
	_flame_nodes.clear()
	for ch in _pedestal_root.get_children():
		ch.free()
	for ch2 in _dish_root.get_children():
		ch2.free()

	_build_hearth_pedestal()
	if not _dna.is_empty() and db != null:
		var dish_node: Node3D = IsleItemModelForgeScript.build_item_model(
			IsleProceduralCookingScript.CUSTOM_DISH_ITEM_ID,
			db,
			catalog,
			_dna,
			{},
			false
		)
		_upgrade_to_cel_toon(dish_node)
		_dish_root.add_child(dish_node)
	else:
		_build_waiting_vessel()
		_upgrade_to_cel_toon(_dish_root)
	_upgrade_to_cel_toon(_pedestal_root)


static func _upgrade_to_cel_toon(root_n: Node) -> void:
	## Upgrades StandardMaterial3D surfaces on the showcase stage to crisp stepped cel-toon diffuse
	## + glossy porcelain/broth toon specular highlights (leaves ShaderMaterials like steam untouched).
	var stack: Array[Node] = [root_n]
	var cloned: Dictionary = {}
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			var sm := mi.material_override as StandardMaterial3D
			if sm != null:
				var rid_k: int = sm.get_rid().get_id()
				if cloned.has(rid_k):
					mi.material_override = cloned[rid_k] as StandardMaterial3D
				else:
					var dup := sm.duplicate() as StandardMaterial3D
					dup.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
					dup.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
					dup.metallic = minf(dup.metallic, 0.25)
					if dup.emission_enabled:
						dup.emission_energy_multiplier = minf(dup.emission_energy_multiplier, 0.04)
					cloned[rid_k] = dup
					mi.material_override = dup
		for ch in cur.get_children():
			stack.append(ch)


func _build_hearth_pedestal() -> void:
	_ember_mat = StandardMaterial3D.new()
	_ember_mat.roughness = 0.24
	_ember_mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	_ember_mat.specular_mode = BaseMaterial3D.SPECULAR_TOON

	if _method == "chill":
		# Grounding countertop contact mat + dark-walnut platter inlaid with frosted celadon cooling stone & ice cubes!
		IsleItemModelForgeScript._add_culinary_cyl(_pedestal_root, Vector3(0.014, -0.039, 0.014), 0.346, 0.346, 0.004, Color("#D8CEBC"), Vector3.ZERO, 20, 0.85)
		IsleItemModelForgeScript._add_culinary_cyl(_pedestal_root, Vector3(0.0, -0.024, 0.0), 0.335, 0.320, 0.032, Color("#6E4830"), Vector3.ZERO, 20, 0.56)
		IsleItemModelForgeScript._add_hollow_ring(_pedestal_root, -0.010, 0.268, 0.340, 0.004, 0.272, 0.336, Color("#966644"), 20, 0.52)
		var ice_disc := IsleItemModelForgeScript._add_culinary_cyl(_pedestal_root, Vector3(0.0, -0.004, 0.0), 0.268, 0.268, 0.012, Color("#9AD8D0"), Vector3.ZERO, 18, 0.16)
		ice_disc.material_override = _ember_mat
		# Cute crystalline ice cubes resting on the front-right rim of the chiller board
		IsleItemModelForgeScript._add_culinary_box(_pedestal_root, Vector3(0.235, 0.018, 0.145), Vector3(0.040, 0.034, 0.040), Color("#DCF6FA"), Vector3(6.0, 22.0, -8.0), 0.12)
		IsleItemModelForgeScript._add_culinary_box(_pedestal_root, Vector3(0.272, 0.014, 0.112), Vector3(0.030, 0.026, 0.030), Color("#C6EEF6"), Vector3(-4.0, -18.0, 10.0), 0.12)
		_update_ember_glow(maxf(0.0, _sizzle_t))
		return

	# Charming Retro Almond-Cream Tabletop Cassette Gas Stove (`复古奶油卡式小炉灶`)!
	var body_c := Color("#DDD0B8")
	var skirt_c := Color("#B5A68E")
	var iron_c := Color("#3E424C")
	var brass_c := Color("#E4BC5A")
	# Subtle countertop grounding contact mat beneath the 4 rubber stove feet
	IsleItemModelForgeScript._add_culinary_box(_pedestal_root, Vector3(0.024, -0.064, 0.014), Vector3(0.55, 0.004, 0.44), Color("#D8CEBC"), Vector3.ZERO, 0.85)
	# 4 dark rubber corner feet
	for fx in [-0.215, 0.215]:
		for fz in [-0.175, 0.175]:
			IsleItemModelForgeScript._add_culinary_cyl(_pedestal_root, Vector3(fx, -0.056, fz), 0.032, 0.028, 0.018, Color("#34302E"), Vector3.ZERO, 10, 0.70)
	# Main enameled stove chassis + right-side fuel canister housing & front rotary ignition knob
	IsleItemModelForgeScript._add_culinary_box(_pedestal_root, Vector3(0.015, -0.038, 0.0), Vector3(0.53, 0.024, 0.42), skirt_c, Vector3.ZERO, 0.42)
	IsleItemModelForgeScript._add_culinary_box(_pedestal_root, Vector3(-0.02, -0.018, 0.0), Vector3(0.45, 0.022, 0.41), body_c, Vector3.ZERO, 0.30)
	# Raised rounded fuel canister cover on +X side + front rotary flame dial!
	IsleItemModelForgeScript._add_culinary_cyl(_pedestal_root, Vector3(0.215, -0.016, -0.01), 0.054, 0.054, 0.38, body_c.lightened(0.06), Vector3(90.0, 0.0, 0.0), 12, 0.28)
	IsleItemModelForgeScript._add_culinary_cyl(_pedestal_root, Vector3(0.215, -0.018, 0.212), 0.034, 0.038, 0.024, iron_c, Vector3(90.0, 0.0, 0.0), 12, 0.38)
	IsleItemModelForgeScript._add_culinary_box(_pedestal_root, Vector3(0.215, -0.010, 0.224), Vector3(0.012, 0.028, 0.014), brass_c, Vector3.ZERO, 0.26, 0.42)
	IsleItemModelForgeScript._add_culinary_box(_pedestal_root, Vector3(0.145, -0.016, 0.208), Vector3(0.036, 0.014, 0.010), Color("#E06246"), Vector3.ZERO, 0.34)

	# Dark enameled recessed drip pan + brass burner crown + 4 raised cast-iron pot support claws
	IsleItemModelForgeScript._add_culinary_cyl(_pedestal_root, Vector3(0.0, -0.005, 0.0), 0.205, 0.185, 0.010, iron_c, Vector3.ZERO, 16, 0.36)
	IsleItemModelForgeScript._add_hollow_ring(_pedestal_root, -0.004, 0.188, 0.222, 0.006, 0.194, 0.226, iron_c.lightened(0.08), 16, 0.36)
	IsleItemModelForgeScript._add_culinary_cyl(_pedestal_root, Vector3(0.0, -0.001, 0.0), 0.105, 0.112, 0.014, brass_c, Vector3.ZERO, 14, 0.28, 0.45)

	# 10 glowing flame pips around the brass burner head
	for fl_i in range(10):
		var fa: float = float(fl_i) * TAU / 10.0
		var fl_mi := IsleItemModelForgeScript._add_culinary_sphere(
			_pedestal_root,
			Vector3(cos(fa) * 0.116, 0.004, sin(fa) * 0.116),
			0.020,
			Vector3(0.85, 0.95, 0.85),
			Color("#7AE2F6"),
			Vector3.ZERO,
			0.18
		)
		fl_mi.material_override = _ember_mat
		_flame_nodes.append(fl_mi)

	# 4 raised cast-iron pot-support grate arms (`炉架四爪`)
	for gi in range(4):
		var ga: float = float(gi) * PI * 0.5 + PI * 0.25
		var dir_v := Vector3(cos(ga), 0.0, sin(ga))
		var yaw_g: float = rad_to_deg(-ga)
		IsleItemModelForgeScript._add_culinary_box(_pedestal_root, dir_v * 0.175 + Vector3(0.0, 0.008, 0.0), Vector3(0.115, 0.014, 0.020), iron_c.lightened(0.10), Vector3(0.0, yaw_g, 5.0), 0.36)
		IsleItemModelForgeScript._add_culinary_box(_pedestal_root, dir_v * 0.224 + Vector3(0.0, 0.012, 0.0), Vector3(0.020, 0.022, 0.022), iron_c, Vector3(0.0, yaw_g, 0.0), 0.36)

	_update_ember_glow(maxf(0.0, _sizzle_t))


func _build_waiting_vessel() -> void:
	var gdef: Dictionary = IsleProceduralCookingScript.get_glaze_def(_glaze)
	var glaze_id := String(gdef.get("id", "cream"))
	var vessel_c := Color.html(String(gdef.get("vessel_hex", "#FAF6EE")))
	var rim_c := Color.html(String(gdef.get("rim_hex", "#E8C058")))
	var tray_c := Color.html(String(gdef.get("tray_hex", "#B88454")))
	var inner_c := vessel_c.darkened(0.24) if glaze_id != "iron" else Color("#2F323C")
	var rim_metal: float = 0.35 if glaze_id in ["cream", "iron"] else 0.08

	match _method:
		"sear":
			# True hollow cast-iron skillet with enamel outer glaze, dark seasoned cooking well, wooden handle & melting butter!
			var pan_dark := Color("#3D414B")
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.0, 0.016, 0.0), 0.222, 0.208, 0.022, pan_dark, Vector3.ZERO, 18, 0.42, 0.25)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.022, 0.208, 0.224, 0.072, 0.242, 0.264, vessel_c if glaze_id != "cream" else Color("#464A56"), 18, 0.26, 0.20)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.024, 0.202, 0.210, 0.070, 0.236, 0.244, pan_dark, 18, 0.45, 0.25)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.068, 0.238, 0.268, 0.076, 0.240, 0.268, rim_c, 18, 0.24, rim_metal)
			# Turned walnut skillet handle + brass ferrule collar
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.278, 0.062, 0.0), 0.020, 0.022, 0.042, Color("#DFB858"), Vector3(0.0, 0.0, -82.0), 10, 0.28, 0.45)
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.365, 0.076, 0.0), 0.024, 0.019, 0.155, Color("#9C643A"), Vector3(0.0, 0.0, -82.0), 10, 0.50)
			# Glossy melted butter puddle + golden butter cube inside the recessed skillet floor
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.015, 0.029, 0.01), 0.105, 0.105, 0.007, Color("#E6B84C"), Vector3.ZERO, 14, 0.18)
			IsleItemModelForgeScript._add_culinary_box(_dish_root, Vector3(0.0, 0.044, 0.0), Vector3(0.074, 0.030, 0.068), Color("#F8DC68"), Vector3(0.0, 22.0, 0.0), 0.28)
		"bake":
			# True hollow ceramic pie dish lined with 14-flute scalloped raw pastry dough waiting for fillings!
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.0, 0.042, 0.0), 0.228, 0.192, 0.072, vessel_c, Vector3.ZERO, 18, 0.24)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.068, 0.208, 0.236, 0.118, 0.232, 0.264, vessel_c, 18, 0.22)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.114, 0.228, 0.268, 0.124, 0.230, 0.268, rim_c, 18, 0.24, rim_metal)
			var dough_c := Color("#F0D69E")
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.0, 0.080, 0.0), 0.208, 0.195, 0.014, dough_c.darkened(0.08), Vector3.ZERO, 16, 0.62)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.080, 0.196, 0.214, 0.122, 0.218, 0.238, dough_c, 16, 0.60)
			for fi_b in range(14):
				var fa_b: float = float(fi_b) * TAU / 14.0
				IsleItemModelForgeScript._add_culinary_sphere(_dish_root, Vector3(cos(fa_b) * 0.234, 0.124, sin(fa_b) * 0.234), 0.024, Vector3(1.1, 0.55, 0.9), dough_c.lightened(0.06), Vector3.ZERO, 0.58)
		"chill":
			# True hollow glazed salad bowl with tossed crisp lettuce leaves waiting inside!
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.0, 0.044, 0.0), 0.220, 0.140, 0.072, vessel_c, Vector3.ZERO, 18, 0.24)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.072, 0.204, 0.226, 0.132, 0.242, 0.268, vessel_c, 18, 0.22)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.074, 0.198, 0.206, 0.128, 0.234, 0.243, inner_c, 18, 0.28)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.129, 0.238, 0.272, 0.139, 0.240, 0.272, rim_c, 18, 0.24, rim_metal)
			for li_w in range(5):
				var la_w: float = float(li_w) * TAU / 5.0 + 0.3
				IsleItemModelForgeScript._add_culinary_sphere(_dish_root, Vector3(cos(la_w) * 0.115, 0.098, sin(la_w) * 0.115), 0.066, Vector3(1.25, 0.28, 0.85), Color("#88CE72") if li_w % 2 == 0 else Color("#5FA656"), Vector3(12.0, rad_to_deg(-la_w), -10.0), 0.46)
		"brew":
			# Molded wooden tea tray + plump curved-spout kettle + true hollow porcelain teacup!
			IsleItemModelForgeScript._add_culinary_box(_dish_root, Vector3(0.0, 0.016, 0.0), Vector3(0.50, 0.024, 0.35), tray_c.darkened(0.12), Vector3.ZERO, 0.56)
			IsleItemModelForgeScript._add_culinary_sphere(_dish_root, Vector3(-0.095, 0.138, -0.01), 0.128, Vector3(1.08, 0.86, 1.08), vessel_c, Vector3.ZERO, 0.22)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.214, 0.062, 0.088, 0.232, 0.066, 0.092, rim_c, 14, 0.24, rim_metal, Vector3(-0.095, 0.0, -0.01))
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.032, 0.145, -0.01), 0.022, 0.036, 0.092, vessel_c, Vector3(0.0, 0.0, -54.0), 10, 0.22)
			IsleItemModelForgeScript._add_culinary_box(_dish_root, Vector3(-0.232, 0.142, -0.01), Vector3(0.024, 0.098, 0.028), rim_c, Vector3.ZERO, 0.30, rim_metal)
			var cp_w := Vector3(0.14, 0.0, 0.035)
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, cp_w + Vector3(0.0, 0.068, 0.0), 0.068, 0.050, 0.072, vessel_c, Vector3.ZERO, 14, 0.22)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.100, 0.058, 0.072, 0.144, 0.068, 0.082, vessel_c, 14, 0.22, 0.0, cp_w)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.102, 0.054, 0.060, 0.140, 0.063, 0.069, inner_c, 14, 0.28, 0.0, cp_w)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.141, 0.066, 0.084, 0.149, 0.066, 0.084, rim_c, 14, 0.24, rim_metal, cp_w)
		_:
			# True hollow two-ear simmering soup pot with recessed clear golden dashi broth & floating scallion ring!
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.0, 0.076, 0.0), 0.238, 0.198, 0.128, vessel_c, Vector3.ZERO, 18, 0.24)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.132, 0.212, 0.242, 0.192, 0.220, 0.254, vessel_c, 18, 0.22)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.134, 0.205, 0.214, 0.188, 0.213, 0.221, inner_c, 18, 0.28)
			IsleItemModelForgeScript._add_hollow_ring(_dish_root, 0.188, 0.210, 0.264, 0.202, 0.214, 0.262, rim_c, 18, 0.22, rim_metal)
			for hs in [-1.0, 1.0]:
				IsleItemModelForgeScript._add_culinary_box(_dish_root, Vector3(hs * 0.268, 0.162, -0.036), Vector3(0.052, 0.022, 0.022), rim_c, Vector3.ZERO, 0.26, rim_metal)
				IsleItemModelForgeScript._add_culinary_box(_dish_root, Vector3(hs * 0.268, 0.162, 0.036), Vector3(0.052, 0.022, 0.022), rim_c, Vector3.ZERO, 0.26, rim_metal)
				IsleItemModelForgeScript._add_culinary_box(_dish_root, Vector3(hs * 0.286, 0.162, 0.0), Vector3(0.022, 0.026, 0.094), rim_c, Vector3.ZERO, 0.26, rim_metal)
			IsleItemModelForgeScript._add_culinary_cyl(_dish_root, Vector3(0.0, 0.148, 0.0), 0.208, 0.204, 0.014, Color("#ECA848"), Vector3.ZERO, 16, 0.14, 0.0, 0.06)
			IsleItemModelForgeScript._add_scallion_ring(_dish_root, Vector3(-0.055, 0.158, 0.045), 0.95)
