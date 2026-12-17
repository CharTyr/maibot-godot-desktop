extends Node
class_name IsleCameraRig
## Pixel-locked ACNH follow camera rig running after player motion (process_priority = +10).
## Quantizes follow target to 1/16 m texel grid to eliminate +/-1 px player jitter while
## smooth-scrolling the HD-2D world via main_valley_v3's subpixel upscaler.

const TEXEL_STEP_M: float = 1.0 / 16.0
const LOOK_AHEAD_MAX_M: float = 0.85
const BASE_PITCH_DEG: float = -31.0
const SKY_PEEK_PITCH_DEG: float = -18.0

var game: Node = null
var target_actor: ValleyResidentActor = null
var follow_offset: Vector3 = Vector3(0.0, 1.15, 0.25)
var look_ahead_xz: Vector2 = Vector2.ZERO
var sky_peek: bool = false
var locked_target_pos: Vector3 = Vector3.ZERO
var last_screen_drift_px: float = 0.0


func _ready() -> void:
	process_priority = 10


func setup(p_game: Node, p_actor: ValleyResidentActor) -> void:
	game = p_game
	target_actor = p_actor
	if target_actor != null:
		snap_immediate(target_actor.current_anchor_pos)


func set_move_direction_xz(dir_xz: Vector2) -> void:
	look_ahead_xz = dir_xz.normalized() * LOOK_AHEAD_MAX_M if dir_xz.length_squared() > 0.01 else Vector2.ZERO


func toggle_sky_peek() -> void:
	sky_peek = not sky_peek


func snap_immediate(anchor_pos: Vector3) -> void:
	locked_target_pos = _quantize_world(anchor_pos + follow_offset)
	_push_to_game(true)


func _process(delta: float) -> void:
	if game == null or target_actor == null or not is_instance_valid(target_actor):
		return
	var desired := target_actor.current_anchor_pos + follow_offset + Vector3(look_ahead_xz.x, 0.0, look_ahead_xz.y)
	var k := 1.0 - exp(-11.0 * delta)
	var blended := locked_target_pos.lerp(desired, k)
	# Keep Y tightly coupled on ramps/cliffs and quantize to exact 1/16m world texel grid
	locked_target_pos = _quantize_world(blended)
	_push_to_game(false, delta)


func _quantize_world(p: Vector3) -> Vector3:
	return Vector3(
		roundf(p.x / TEXEL_STEP_M) * TEXEL_STEP_M,
		roundf(p.y / TEXEL_STEP_M) * TEXEL_STEP_M,
		roundf(p.z / TEXEL_STEP_M) * TEXEL_STEP_M
	)


func _push_to_game(immediate: bool, delta: float = 0.016) -> void:
	if game == null:
		return
	var want_pitch := SKY_PEEK_PITCH_DEG if sky_peek else BASE_PITCH_DEG
	var cur_pitch := float(game.get("cam_pitch_deg"))
	var next_pitch := want_pitch if immediate else lerpf(cur_pitch, want_pitch, 1.0 - exp(-10.0 * delta))
	game.set("cam_pitch_deg", next_pitch)
	game.set("cam_target_pos", locked_target_pos)
	game.set("cam_desired_target_pos", locked_target_pos)
	if game.has_method("_snap_camera_to_texel_grid"):
		game.call("_snap_camera_to_texel_grid")
	if target_actor != null and game.has_method("project_world_to_screen"):
		var sp: Vector2 = game.call("project_world_to_screen", target_actor.current_anchor_pos)
		last_screen_drift_px = absf(sp.x - roundf(sp.x)) + absf(sp.y - roundf(sp.y))
