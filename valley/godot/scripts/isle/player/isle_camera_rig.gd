extends Node
class_name IsleCameraRig
## Native MaiValley RimWorld-Style Free-Roaming HD-2D Camera Rig (process_priority = +10).
## - Free camera by default (NOT glued to the player avatar!):
##     * WASD / Arrow keys / Middle-Mouse drag pan smoothly across the island (or room indoors)
##     * Q / E / , / . / Right-Mouse drag (>6px) preserve MaiValley's iconic ±18° horizontal oblique peek
##     * Mouse wheel zooms smoothly (0.54..1.38 outdoors, 0.36..1.18 indoors)
##     * Home / HUD recenter smoothly flies back to the player avatar (optional follow toggle; any manual pan detaches!)
## - Emits camera_moved_acre(acre) so 3x3 chunk streaming follows wherever you freely explore!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

signal camera_moved_acre(acre: Vector2i)

const TEXEL_STEP_M: float = 1.0 / 16.0
const BASE_PITCH_DEG: float = -28.5
const MAX_PEEK_YAW_DEG: float = 18.0
const PAN_SPEED_MPS: float = 15.5
const PAN_FAST_MPS: float = 26.0

var game: Node = null
var target_actor: ValleyResidentActor = null
var world_props: Node = null
var follow_offset: Vector3 = Vector3(0.0, 1.15, 0.25)

# Free-camera state (RimWorld style: free roaming by default, optional recenter/follow)
var follow_actor: bool = false
var desired_target_pos: Vector3 = Vector3.ZERO
var locked_target_pos: Vector3 = Vector3.ZERO
var current_cam_acre: Vector2i = Vector2i(-1, -1)

# Middle-mouse drag pan state
var is_mouse_panning: bool = false

# Native MaiValley left/right oblique yaw peek state (±18°)
var base_yaw_deg: float = 0.0
var latched_yaw_offset_deg: float = 0.0
var drag_yaw_offset_deg: float = 0.0
var current_yaw_offset_deg: float = 0.0
var is_mouse_peeking: bool = false
var mouse_peek_button: int = 0
var max_peek_limit_deg: float = MAX_PEEK_YAW_DEG
var follow_bounds_rect: Rect2 = Rect2()
var pitch_override_deg: float = BASE_PITCH_DEG
var indoor_mode: bool = false
var indoor_target_y: float = 1.25

# Smooth ortho zoom
var zoom_scale: float = 1.0
var target_zoom_scale: float = 1.0

var last_screen_drift_px: float = 0.0
var _last_synced_yaw_deg: float = -999.0


func _ready() -> void:
	process_priority = 10


func setup(p_game: Node, p_actor: ValleyResidentActor, p_world_props: Node = null) -> void:
	game = p_game
	target_actor = p_actor
	world_props = p_world_props
	follow_actor = false
	base_yaw_deg = 0.0
	latched_yaw_offset_deg = 0.0
	drag_yaw_offset_deg = 0.0
	current_yaw_offset_deg = 0.0
	zoom_scale = 1.0
	target_zoom_scale = 1.0
	if target_actor != null:
		snap_immediate(target_actor.current_anchor_pos)


func set_move_direction_xz(_dir_xz: Vector2) -> void:
	# Free camera does NOT shift when the avatar walks!
	pass


func set_follow_actor(enabled: bool) -> void:
	follow_actor = enabled
	if enabled and target_actor != null:
		desired_target_pos = _target_for_actor()


func recenter_on_player(toggle_follow: bool = false) -> void:
	if target_actor == null:
		return
	if toggle_follow:
		follow_actor = not follow_actor
	desired_target_pos = _target_for_actor()


func pan_by_input(dir_xz: Vector2, fast: bool, delta: float) -> void:
	if dir_xz.length_squared() < 0.0001 or delta <= 0.0:
		return
	follow_actor = false
	var yaw_rad := deg_to_rad(base_yaw_deg + current_yaw_offset_deg)
	var right_v := Vector2(cos(yaw_rad), -sin(yaw_rad))
	var fwd_v := Vector2(sin(yaw_rad), cos(yaw_rad))
	var n := dir_xz.normalized()
	var world_d := (right_v * n.x + fwd_v * n.y).normalized()
	var spd := (PAN_FAST_MPS if fast else PAN_SPEED_MPS) * clampf(zoom_scale, 0.55, 1.35)
	if indoor_mode:
		spd *= 0.55
	desired_target_pos.x += world_d.x * spd * delta
	desired_target_pos.z += world_d.y * spd * delta
	desired_target_pos = _clamp_camera_target(desired_target_pos)


func begin_mouse_pan() -> void:
	is_mouse_panning = true
	follow_actor = false


func update_mouse_pan(rel_px: Vector2) -> void:
	if not is_mouse_panning:
		return
	var yaw_rad := deg_to_rad(base_yaw_deg + current_yaw_offset_deg)
	var right_v := Vector2(cos(yaw_rad), -sin(yaw_rad))
	var fwd_v := Vector2(sin(yaw_rad), cos(yaw_rad))
	var scale_m := 0.024 * clampf(zoom_scale, 0.45, 1.38)
	if indoor_mode:
		scale_m *= 0.72
	var delta_xz := right_v * (-rel_px.x * scale_m) + fwd_v * (-rel_px.y * scale_m * 1.45)
	desired_target_pos.x += delta_xz.x
	desired_target_pos.z += delta_xz.y
	desired_target_pos = _clamp_camera_target(desired_target_pos)


func end_mouse_pan() -> void:
	is_mouse_panning = false


func set_indoor_constraints(bounds_rect: Rect2, peek_limit: float = 14.0, zoom_target: float = 0.72, pitch_deg: float = BASE_PITCH_DEG, target_y: float = 1.25) -> void:
	indoor_mode = true
	follow_actor = false
	follow_bounds_rect = bounds_rect
	max_peek_limit_deg = clampf(peek_limit, 6.0, MAX_PEEK_YAW_DEG)
	pitch_override_deg = pitch_deg
	indoor_target_y = target_y
	latched_yaw_offset_deg = clampf(latched_yaw_offset_deg, -max_peek_limit_deg, max_peek_limit_deg)
	drag_yaw_offset_deg = 0.0
	target_zoom_scale = clampf(zoom_target, 0.36, 1.38)
	zoom_scale = target_zoom_scale


func clear_indoor_constraints(restore_zoom: float = 1.0, restore_peek: float = 0.0) -> void:
	indoor_mode = false
	follow_actor = false
	follow_bounds_rect = Rect2()
	max_peek_limit_deg = MAX_PEEK_YAW_DEG
	pitch_override_deg = BASE_PITCH_DEG
	latched_yaw_offset_deg = clampf(restore_peek, -MAX_PEEK_YAW_DEG, MAX_PEEK_YAW_DEG)
	drag_yaw_offset_deg = 0.0
	target_zoom_scale = clampf(restore_zoom, 0.54, 1.38)
	zoom_scale = target_zoom_scale


func step_peek_yaw(dir_step: int, fine: bool = true) -> void:
	## Step MaiValley left/right oblique peek angle: -1 (left), +1 (right), 0 (re-center).
	var limit_deg := minf(15.0 if fine else MAX_PEEK_YAW_DEG, max_peek_limit_deg)
	var step_deg := 5.0 if fine else minf(15.0, max_peek_limit_deg)
	if dir_step == 0:
		latched_yaw_offset_deg = 0.0
		drag_yaw_offset_deg = 0.0
	else:
		latched_yaw_offset_deg = clampf(
			snappedf(latched_yaw_offset_deg + float(dir_step) * step_deg, step_deg),
			-limit_deg,
			limit_deg
		)


func set_peek_yaw_immediate(offset_deg: float) -> void:
	var c := clampf(offset_deg, -max_peek_limit_deg, max_peek_limit_deg)
	latched_yaw_offset_deg = c
	drag_yaw_offset_deg = 0.0
	current_yaw_offset_deg = c
	_push_to_game(true, 0.016)


func begin_mouse_peek(btn: int) -> void:
	is_mouse_peeking = true
	mouse_peek_button = btn


func update_mouse_peek_dx(rel_x: float) -> void:
	if not is_mouse_peeking:
		return
	var edge_ratio := absf(latched_yaw_offset_deg + drag_yaw_offset_deg) / maxf(max_peek_limit_deg, 1.0)
	var soft_gain := lerpf(0.11, 0.035, clampf(edge_ratio, 0.0, 1.0))
	drag_yaw_offset_deg = clampf(
		drag_yaw_offset_deg - rel_x * soft_gain,
		-max_peek_limit_deg - latched_yaw_offset_deg,
		max_peek_limit_deg - latched_yaw_offset_deg
	)


func end_mouse_peek(latch_shift: bool = false) -> void:
	if not is_mouse_peeking:
		return
	is_mouse_peeking = false
	mouse_peek_button = 0
	if latch_shift:
		latched_yaw_offset_deg = clampf(latched_yaw_offset_deg + drag_yaw_offset_deg, -max_peek_limit_deg, max_peek_limit_deg)
		drag_yaw_offset_deg = 0.0


func step_zoom(dir_step: int) -> void:
	var min_z := 0.36 if indoor_mode else 0.56
	target_zoom_scale = clampf(target_zoom_scale + float(dir_step) * 0.09, min_z, 1.38)


func set_zoom_target(z: float, immediate: bool = false) -> void:
	var min_z := 0.36 if indoor_mode else 0.54
	target_zoom_scale = clampf(z, min_z, 1.38)
	if immediate:
		zoom_scale = target_zoom_scale
		_push_to_game(true, 0.016)


func get_current_yaw_deg() -> float:
	return base_yaw_deg + current_yaw_offset_deg


func snap_immediate(anchor_pos: Vector3) -> void:
	if indoor_mode:
		desired_target_pos = _clamp_camera_target(Vector3(anchor_pos.x, indoor_target_y, anchor_pos.z + 0.15))
	else:
		desired_target_pos = _clamp_camera_target(anchor_pos + follow_offset)
	locked_target_pos = desired_target_pos
	_push_to_game(true, 0.016)
	_check_camera_acre_change()


func _target_for_actor() -> Vector3:
	if target_actor == null:
		return desired_target_pos
	if indoor_mode:
		return _clamp_camera_target(Vector3(target_actor.current_anchor_pos.x, indoor_target_y, target_actor.current_anchor_pos.z + 0.15))
	return _clamp_camera_target(target_actor.current_anchor_pos + follow_offset)


func _clamp_camera_target(p: Vector3) -> Vector3:
	var out := p
	if indoor_mode and follow_bounds_rect.has_area():
		var margin_x := minf(follow_bounds_rect.size.x * 0.18, 1.8)
		var margin_z := minf(follow_bounds_rect.size.y * 0.18, 1.4)
		out.x = clampf(out.x, follow_bounds_rect.position.x + margin_x, follow_bounds_rect.end.x - margin_x)
		out.z = clampf(out.z, follow_bounds_rect.position.y + margin_z, follow_bounds_rect.end.y - margin_z)
		out.y = indoor_target_y
	else:
		var min_x := IsleTileMapScript.ORIGIN_X + 6.0
		var max_x := IsleTileMapScript.ORIGIN_X + float(IsleTileMapScript.WIDTH) * IsleTileMapScript.TILE_SIZE_M - 6.0
		var min_z := IsleTileMapScript.ORIGIN_Z + 6.0
		var max_z := IsleTileMapScript.ORIGIN_Z + float(IsleTileMapScript.HEIGHT) * IsleTileMapScript.TILE_SIZE_M - 6.0
		out.x = clampf(out.x, min_x, max_x)
		out.z = clampf(out.z, min_z, max_z)
		out.y = follow_offset.y
	return out


func _process(delta: float) -> void:
	if game == null:
		return
	if not is_mouse_peeking and absf(drag_yaw_offset_deg) > 0.005:
		drag_yaw_offset_deg = lerpf(drag_yaw_offset_deg, 0.0, 1.0 - exp(-10.0 * delta))
		if absf(drag_yaw_offset_deg) <= 0.02:
			drag_yaw_offset_deg = 0.0
	var want_yaw_off := clampf(latched_yaw_offset_deg + drag_yaw_offset_deg, -max_peek_limit_deg, max_peek_limit_deg)
	current_yaw_offset_deg = lerpf(current_yaw_offset_deg, want_yaw_off, 1.0 - exp(-12.0 * delta))
	zoom_scale = lerpf(zoom_scale, target_zoom_scale, 1.0 - exp(-12.0 * delta))

	if follow_actor and target_actor != null and is_instance_valid(target_actor):
		desired_target_pos = _target_for_actor()
	desired_target_pos = _clamp_camera_target(desired_target_pos)

	var k := 1.0 - exp(-12.0 * delta)
	# Smooth continuous float so main_valley_v3._snap_camera_to_texel_grid() performs
	# exact camera-space texel locking + 3x subpixel compensation with ZERO shimmer/blur!
	locked_target_pos = locked_target_pos.lerp(desired_target_pos, k)
	_push_to_game(false, delta)
	_check_camera_acre_change()


func _check_camera_acre_change() -> void:
	if indoor_mode:
		return
	var c := IsleTileMapScript.world_to_cell(locked_target_pos.x, locked_target_pos.z)
	var a := IsleTileMapScript.cell_to_acre(c.x, c.y)
	if a != current_cam_acre:
		current_cam_acre = a
		camera_moved_acre.emit(a)


func _push_to_game(_immediate: bool, _delta: float = 0.016) -> void:
	if game == null:
		return
	var eff_yaw := base_yaw_deg + current_yaw_offset_deg
	var eff_pitch := pitch_override_deg if indoor_mode else BASE_PITCH_DEG
	game.set("cam_pitch_deg", eff_pitch)
	game.set("cam_base_yaw_deg", base_yaw_deg)
	game.set("cam_latched_yaw_offset_deg", latched_yaw_offset_deg)
	game.set("cam_drag_yaw_offset_deg", drag_yaw_offset_deg)
	game.set("cam_current_yaw_offset_deg", current_yaw_offset_deg)
	game.set("cam_yaw_deg", eff_yaw)
	game.set("cam_zoom_scale", zoom_scale)
	game.set("cam_target_pos", locked_target_pos)
	game.set("cam_desired_target_pos", locked_target_pos)

	var pcam: Camera3D = game.get("pixel_cam") as Camera3D
	if pcam != null:
		var eff_s: float = float(game.call("effective_ortho_size", zoom_scale)) if game.has_method("effective_ortho_size") else (17.375 * zoom_scale)
		if absf(pcam.size - eff_s) > 0.002:
			pcam.size = eff_s

	if absf(eff_yaw - _last_synced_yaw_deg) > 0.01 or _immediate:
		_last_synced_yaw_deg = eff_yaw
		if target_actor != null and is_instance_valid(target_actor):
			target_actor.sync_to_camera(eff_pitch, eff_yaw)
		if world_props != null and world_props.has_method("sync_npcs_to_camera"):
			world_props.call("sync_npcs_to_camera", eff_pitch, eff_yaw)
		var ws: Variant = game.get("weather_system")
		if ws != null and ws.has_method("set_camera_angles"):
			ws.call("set_camera_angles", eff_pitch, eff_yaw)

	if game.has_method("_snap_camera_to_texel_grid"):
		game.call("_snap_camera_to_texel_grid")
	if target_actor != null and game.has_method("_world_to_screen"):
		var sp: Vector2 = game.call("_world_to_screen", target_actor.current_anchor_pos)
		last_screen_drift_px = absf(sp.x - roundf(sp.x)) + absf(sp.y - roundf(sp.y))
