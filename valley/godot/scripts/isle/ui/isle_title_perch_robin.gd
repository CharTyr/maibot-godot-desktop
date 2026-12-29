extends Control
class_name IsleTitlePerchRobin
## Live 3D Articulated Spring Robin Perched on the Dotless `i` of MaiValley's Title Wordmark.
## - Uses an isolated transparent pixel-clean SubViewport (`own_world_3d = true`, nearest filter,
##   zero AA, zero #000000 pure-black pixels, `#2D251E` inverted-hull 1px outline) compatible with
##   both Forward+ and Web gl_compatibility.
## - Smoothly tracks cursor position (body turn ±26° + HeadPivot yaw/pitch + playful ±14° head-cock),
##   switches to autonomous songbird curiosity saccades & wing-fluffs after 1.6s of cursor idle,
##   and performs a cheerful hop + wing flutter on click.
## - Updates SubViewport strictly on-demand (`UPDATE_ONCE` when pose delta > 0.002 rad) and calls
##   `set_process(false)` whenever headless, reduced_motion, covered, or non-settled!

const IsleCritterBug3DScript = preload("res://scripts/isle/world/isle_critter_bug_3d.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

const ORTHO_CAM_SIZE: float = 0.42
const CAM_TARGET_Y: float = 0.145
const BASE_BODY_YAW_RAD: float = 0.42
const IDLE_AFTER_S: float = 1.60
const POSE_EPS_RAD: float = 0.002

const IDLE_PRESETS: Array[Dictionary] = [
	{"by": -0.34, "hy": -0.58, "hp": 0.24, "hr": -0.18, "flutter": false, "hop": false}, # glance down-left at dock residents
	{"by": 0.36, "hy": 0.50, "hp": -0.12, "hr": 0.16, "flutter": false, "hop": false},   # look across right tree canopy
	{"by": 0.04, "hy": 0.04, "hp": 0.06, "hr": -0.24, "flutter": false, "hop": false},   # cock head straight at player
	{"by": -0.18, "hy": -0.30, "hp": -0.22, "hr": 0.14, "flutter": true, "hop": false},  # look skyward + wing fluff
	{"by": 0.22, "hy": 0.24, "hp": 0.38, "hr": 0.20, "flutter": false, "hop": true},     # peek down at Coral CTA + tiny hop
]

var _view: SubViewport = null
var _cam: Camera3D = null
var _display: TextureRect = null
var _robin_root: Node3D = null
var _rig_scale: Node3D = null
var _head_piv: Node3D = null
var _wing_l_piv: Node3D = null
var _wing_r_piv: Node3D = null

var _is_headless: bool = false
var _allow_headless_scene_for_test: bool = false
var _allow_process_in_headless_for_test: bool = false
var _reduced_motion: bool = false
var _tracking_active: bool = false
var _perch_parent_px: Vector2 = Vector2.ZERO

# Articulated pose state (radians / normalized timers)
var _body_yaw: float = BASE_BODY_YAW_RAD
var _head_yaw: float = 0.22
var _head_pitch: float = 0.06
var _head_roll: float = 0.08
var _target_body_yaw: float = BASE_BODY_YAW_RAD
var _target_head_yaw: float = 0.22
var _target_head_pitch: float = 0.06
var _target_head_roll: float = 0.08
var _hop_t: float = 0.0
var _flutter_t: float = 0.0

var _clock_s: float = 0.0
var _last_pointer_s: float = -10.0
var _next_saccade_s: float = 1.45
var _saccade_cursor: int = 0
var _last_rendered_pose: Array[float] = []
var _render_count: int = 0
var _force_render_once: bool = true


func _ready() -> void:
	_is_headless = (DisplayServer.get_name() == "headless")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = false
	set_process(false)
	resized.connect(_on_resized)


func _exit_tree() -> void:
	teardown_scene()


func has_live_scene() -> bool:
	return _view != null and is_instance_valid(_view) and _robin_root != null and is_instance_valid(_robin_root)


func teardown_scene() -> void:
	set_process(false)
	_tracking_active = false
	if _display != null and is_instance_valid(_display):
		_display.texture = null
		_display.queue_free()
	_display = null
	if _view != null and is_instance_valid(_view):
		_view.queue_free()
	_view = null
	_cam = null
	_robin_root = null
	_rig_scale = null
	_head_piv = null
	_wing_l_piv = null
	_wing_r_piv = null
	_last_rendered_pose.clear()
	_force_render_once = true


func ensure_scene() -> void:
	_ensure_scene()
	_apply_pose_to_rig(true)


func _ensure_scene() -> void:
	if _is_headless and not _allow_headless_scene_for_test:
		return
	if _view != null and is_instance_valid(_view):
		return
	_view = SubViewport.new()
	_view.name = "PerchRobinViewport"
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_DISABLED
	_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_view.use_taa = false
	_view.use_debanding = false
	_view.positional_shadow_atlas_size = 0
	_view.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.size = Vector2i(maxi(32, int(roundf(size.x))), maxi(32, int(roundf(size.y))))
	add_child(_view)

	_cam = Camera3D.new()
	_cam.name = "PerchRobinCam"
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_cam.size = ORTHO_CAM_SIZE
	_cam.near = 0.1
	_cam.far = 20.0
	_cam.position = Vector3(0.0, CAM_TARGET_Y, 2.4)
	_cam.look_at_from_position(_cam.position, Vector3(0.0, CAM_TARGET_Y, 0.0), Vector3.UP)
	_view.add_child(_cam)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_color = Color("#FFF4E4")
	env.ambient_light_energy = 0.60
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = false
	_cam.environment = env

	var key_sun := DirectionalLight3D.new()
	key_sun.rotation_degrees = Vector3(-38.0, -34.0, 0.0)
	key_sun.light_color = Color("#FFF7EA")
	key_sun.light_energy = 1.95
	key_sun.shadow_enabled = false
	_view.add_child(key_sun)

	var rim_sky := DirectionalLight3D.new()
	rim_sky.rotation_degrees = Vector3(-18.0, 148.0, 0.0)
	rim_sky.light_color = Color("#CFE8F8")
	rim_sky.light_energy = 0.42
	rim_sky.shadow_enabled = false
	_view.add_child(rim_sky)

	_robin_root = IsleCritterBug3DScript.build_standalone_songbird_node("ambient_songbird_robin", true)
	_robin_root.name = "PerchRobinRig"
	_view.add_child(_robin_root)
	_rig_scale = _robin_root.get_meta("rig_scale", null) as Node3D if _robin_root.has_meta("rig_scale") else null
	_head_piv = _robin_root.get_meta("head_piv", null) as Node3D if _robin_root.has_meta("head_piv") else null
	_wing_l_piv = _robin_root.get_meta("wing_l_piv", null) as Node3D if _robin_root.has_meta("wing_l_piv") else null
	_wing_r_piv = _robin_root.get_meta("wing_r_piv", null) as Node3D if _robin_root.has_meta("wing_r_piv") else null

	_display = TextureRect.new()
	_display.name = "PerchRobinDisplay"
	_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_display.stretch_mode = TextureRect.STRETCH_SCALE
	_display.set_anchors_preset(Control.PRESET_FULL_RECT)
	_display.texture = _view.get_texture()
	add_child(_display)
	_force_render_once = true


func _on_resized() -> void:
	if _view != null and is_instance_valid(_view):
		var target_sz := Vector2i(maxi(32, int(roundf(size.x))), maxi(32, int(roundf(size.y))))
		if _view.size != target_sz:
			_view.size = target_sz
			_force_render_once = true
			_apply_pose_to_rig(true)


func get_foot_anchor_local() -> Vector2:
	## Exact local pixel position where the Robin's 3D feet (`y = 0.0`) project inside this Control.
	var foot_v := 0.5 + (CAM_TARGET_Y / ORTHO_CAM_SIZE)
	return Vector2(roundf(size.x * 0.5), roundf(size.y * foot_v))


func set_perch_anchor_in_parent(perch_px: Vector2, box_size: Vector2 = Vector2(64.0, 64.0)) -> void:
	_perch_parent_px = perch_px
	if size != box_size:
		size = box_size
	var foot_off := get_foot_anchor_local()
	position = Vector2(roundf(perch_px.x - foot_off.x), roundf(perch_px.y - foot_off.y))
	if _view != null and is_instance_valid(_view):
		var target_sz := Vector2i(maxi(32, int(roundf(box_size.x))), maxi(32, int(roundf(box_size.y))))
		if _view.size != target_sz:
			_view.size = target_sz
			_force_render_once = true
			_apply_pose_to_rig(true)


func _is_reduced_motion_active() -> bool:
	return _reduced_motion or IsleMotionScript.is_reduced_motion() or IsleMotionScript.detect_system_reduced_motion()


func _can_run_process() -> bool:
	return (not _is_headless) or _allow_process_in_headless_for_test


func set_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled
	var should_tick := _tracking_active and _can_run_process() and not _is_reduced_motion_active()
	set_process(should_tick)


func set_tracking_active(active: bool) -> void:
	_tracking_active = active
	if active:
		_ensure_scene()
	var should_tick := active and _can_run_process() and not _is_reduced_motion_active()
	set_process(should_tick)
	if active:
		_force_render_once = true
		_apply_pose_to_rig(true)


func set_pointer_screen_pos(pointer_px: Vector2) -> void:
	var head_px := _perch_parent_px + Vector2(0.0, -18.0)
	var dx := pointer_px.x - head_px.x
	var dy := pointer_px.y - head_px.y
	var nx := clampf(dx / 155.0, -1.0, 1.0)
	var ny := clampf(dy / 165.0, -0.75, 1.0)
	_target_body_yaw = clampf(nx * deg_to_rad(26.0), -deg_to_rad(26.0), deg_to_rad(26.0))
	_target_head_yaw = clampf(nx * deg_to_rad(46.0), -deg_to_rad(46.0), deg_to_rad(46.0))
	_target_head_pitch = clampf(ny * deg_to_rad(28.0), -deg_to_rad(22.0), deg_to_rad(28.0))
	var tilt_sign := 1.0 if dy >= 0.0 else -1.0
	_target_head_roll = clampf(nx * tilt_sign * deg_to_rad(14.0), -deg_to_rad(14.0), deg_to_rad(14.0))
	_last_pointer_s = _clock_s
	_next_saccade_s = _clock_s + IDLE_AFTER_S + 0.55


func trigger_click_hop() -> void:
	_hop_t = 1.0
	_flutter_t = 1.0
	_target_head_pitch = -deg_to_rad(14.0)
	_target_head_roll = deg_to_rad(14.0) if (_saccade_cursor % 2 == 0) else -deg_to_rad(14.0)
	_saccade_cursor += 1
	_last_pointer_s = _clock_s
	_next_saccade_s = _clock_s + IDLE_AFTER_S + 0.8
	_force_render_once = true
	_apply_pose_to_rig(true)


func step_motion(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.06)
	_clock_s += dt
	if (_clock_s - _last_pointer_s) >= IDLE_AFTER_S and _clock_s >= _next_saccade_s:
		var preset: Dictionary = IDLE_PRESETS[_saccade_cursor % IDLE_PRESETS.size()]
		_saccade_cursor += 1
		_target_body_yaw = float(preset["by"])
		_target_head_yaw = float(preset["hy"])
		_target_head_pitch = float(preset["hp"])
		_target_head_roll = float(preset["hr"])
		if bool(preset["flutter"]):
			_flutter_t = 0.85
		if bool(preset["hop"]):
			_hop_t = 0.72
		var period_off := 1.35 + fposmod(float(_saccade_cursor * 37), 12.0) * 0.10
		_next_saccade_s = _clock_s + period_off

	var k_snappy := 1.0 - exp(-dt * 12.5)
	var k_body := 1.0 - exp(-dt * 8.5)
	_body_yaw = lerpf(_body_yaw, _target_body_yaw, k_body)
	_head_yaw = lerpf(_head_yaw, _target_head_yaw, k_snappy)
	_head_pitch = lerpf(_head_pitch, _target_head_pitch, k_snappy)
	_head_roll = lerpf(_head_roll, _target_head_roll, k_snappy)
	if _hop_t > 0.0:
		_hop_t = maxf(0.0, _hop_t - dt * 2.8)
	if _flutter_t > 0.0:
		_flutter_t = maxf(0.0, _flutter_t - dt * 2.4)
	_apply_pose_to_rig(false)


func _process(delta: float) -> void:
	if not _tracking_active or not visible or not _can_run_process() or _is_reduced_motion_active():
		set_process(false)
		return
	step_motion(delta)


func _apply_pose_to_rig(force_draw: bool) -> void:
	var hop_y := sin(_hop_t * PI) * 0.056 if _hop_t > 0.001 else 0.0
	var flap := sin(_flutter_t * PI * 4.0) * 0.42 if _flutter_t > 0.001 else 0.0
	var cur_pose: Array[float] = [_body_yaw, _head_yaw, _head_pitch, _head_roll, hop_y, flap]
	var changed := force_draw or _force_render_once or _last_rendered_pose.size() != cur_pose.size()
	if not changed:
		for i in range(cur_pose.size()):
			if absf(cur_pose[i] - _last_rendered_pose[i]) > POSE_EPS_RAD:
				changed = true
				break
	if not changed:
		return
	_last_rendered_pose = cur_pose
	_force_render_once = false

	if _robin_root != null and is_instance_valid(_robin_root):
		_robin_root.rotation = Vector3(0.0, _body_yaw, 0.0)
		_robin_root.position = Vector3(0.0, hop_y, 0.0)
	if _head_piv != null and is_instance_valid(_head_piv):
		_head_piv.rotation = Vector3(_head_pitch, _head_yaw, _head_roll)
	if _wing_l_piv != null and is_instance_valid(_wing_l_piv):
		var wy_l := 1.42 - absf(flap) * 0.95
		_wing_l_piv.rotation = Vector3(0.0, wy_l, -0.18 + flap)
	if _wing_r_piv != null and is_instance_valid(_wing_r_piv):
		var wy_r := -1.42 + absf(flap) * 0.95
		_wing_r_piv.rotation = Vector3(0.0, wy_r, 0.18 - flap)

	if _view != null and is_instance_valid(_view):
		_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_render_count += 1


func get_pose_state() -> Dictionary:
	return {
		"body_yaw": _body_yaw,
		"head_yaw": _head_yaw,
		"head_pitch": _head_pitch,
		"head_roll": _head_roll,
		"hop_t": _hop_t,
		"flutter_t": _flutter_t,
		"is_processing": is_processing(),
		"tracking_active": _tracking_active,
		"reduced_motion": _is_reduced_motion_active(),
		"has_live_scene": has_live_scene(),
		"render_count": _render_count,
		"foot_anchor_local": get_foot_anchor_local(),
		"has_head_pivot": _head_piv != null and is_instance_valid(_head_piv),
	}
