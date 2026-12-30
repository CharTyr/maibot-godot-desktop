extends RefCounted
class_name IsleSwimMotor
## Surface & underwater swimming locomotion kinematics (Opus M5 §2 & Carbon §2.2).
## Strictly queries ONLY `IsleSeaField.is_swimmable_world()` — NEVER calls `get_walkable_land`!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleSeaFieldScript = preload("res://scripts/isle/world/isle_sea_field.gd")
const IsleSwimStateScript = preload("res://scripts/isle/player/isle_swim_state.gd")

const SLOW_SWIM_SPEED: float = 1.65
const FAST_SWIM_SPEED: float = 2.95
const DIVE_SWIM_SPEED: float = 2.15
const SWIM_RADIUS_M: float = 0.34
const ACCEL_RATE: float = 10.5
const DECEL_RATE: float = 8.0
const MAX_STEP_DELTA_S: float = 0.05
const MAX_SWIM_SUBSTEP_M: float = 0.35
const SWIM_PROBE_OFFSETS: Array[Vector2] = [
	Vector2(SWIM_RADIUS_M, 0.0),
	Vector2(-SWIM_RADIUS_M, 0.0),
	Vector2(0.0, SWIM_RADIUS_M),
	Vector2(0.0, -SWIM_RADIUS_M),
]

var vel_xz: Vector2 = Vector2.ZERO
var facing_xz: Vector2 = Vector2(0.0, 1.0)
var bob_phase: float = 0.0
var is_fast_stroke: bool = false
var stroke_pulse: float = 0.0


func reset(initial_facing: Vector2 = Vector2(0.0, 1.0)) -> void:
	vel_xz = Vector2.ZERO
	var fl_sq := initial_facing.length_squared() if initial_facing.is_finite() else 0.0
	facing_xz = (initial_facing / sqrt(fl_sq)) if (fl_sq > 0.001 and is_finite(fl_sq)) else Vector2(0.0, 1.0)
	bob_phase = 0.0
	is_fast_stroke = false
	stroke_pulse = 0.0


func trigger_stroke_pulse() -> void:
	stroke_pulse = 0.42


func step_swim(actor: ValleyResidentActor, sea_field: IsleSeaFieldScript, swim_state: IsleSwimStateScript, move_dir_xz: Vector2, fast: bool, delta: float) -> void:
	if actor == null or sea_field == null or swim_state == null or not is_instance_valid(actor) or not is_finite(delta) or delta <= 0.0:
		return
	delta = minf(delta, MAX_STEP_DELTA_S)
	if not (is_finite(vel_xz.x) and is_finite(vel_xz.y)):
		vel_xz = Vector2.ZERO
	if not (is_finite(facing_xz.x) and is_finite(facing_xz.y)) or facing_xz.length_squared() < 0.0001:
		facing_xz = Vector2(0.0, 1.0)
	if not actor.current_anchor_pos.is_finite():
		return
	var safe_dir := move_dir_xz if (is_finite(move_dir_xz.x) and is_finite(move_dir_xz.y)) else Vector2.ZERO
	var safe_len_sq := safe_dir.length_squared()
	if not is_finite(safe_len_sq):
		safe_dir = Vector2(clampf(safe_dir.x, -1.0, 1.0), clampf(safe_dir.y, -1.0, 1.0))
		safe_len_sq = safe_dir.length_squared()
	bob_phase += delta * 2.2
	stroke_pulse = maxf(0.0, stroke_pulse - delta)
	is_fast_stroke = fast and safe_len_sq > 0.01 and not swim_state.is_diving()

	var spd_max := DIVE_SWIM_SPEED if swim_state.is_diving() else (FAST_SWIM_SPEED if fast else SLOW_SWIM_SPEED)
	if stroke_pulse > 0.0 and not swim_state.is_diving():
		spd_max *= 1.12
	var want_dir := Vector2.ZERO if swim_state.is_input_locked() else safe_dir
	var want_len_sq := want_dir.length_squared()
	if want_len_sq > 0.001 and is_finite(want_len_sq):
		var nd := want_dir / sqrt(want_len_sq)
		facing_xz = nd
		vel_xz = vel_xz.move_toward(nd * spd_max, ACCEL_RATE * delta)
	else:
		vel_xz = vel_xz.move_toward(Vector2.ZERO, DECEL_RATE * delta)

	var prev_pos := actor.current_anchor_pos
	var pos := prev_pos
	var step_xz := vel_xz * delta
	var step_len := step_xz.length()
	var n_sub := maxi(1, int(ceilf(step_len / MAX_SWIM_SUBSTEP_M)))
	var sub_dt := delta / float(n_sub)
	for _si in range(n_sub):
		var nx := pos.x + vel_xz.x * sub_dt
		var nz := pos.z + vel_xz.y * sub_dt
		var moved_sub := false
		if _can_occupy_sea(sea_field, nx, pos.z):
			pos.x = nx
			moved_sub = true
		else:
			vel_xz.x = 0.0
		if _can_occupy_sea(sea_field, pos.x, nz):
			pos.z = nz
			moved_sub = true
		else:
			vel_xz.y = 0.0
		if not moved_sub:
			break

	# Anchor Y stays strictly fixed at WATER_SURFACE_Y so camera stays completely stable during dive!
	# Only visual sprite Y offset dips gently underwater (Opus §2 invariant).
	pos.y = IsleTileMapScript.WATER_SURFACE_Y
	var speed := vel_xz.length()
	var moved_xz := Vector2(pos.x - prev_pos.x, pos.z - prev_pos.z).length()
	actor.apply_driven_motion(pos, facing_xz, moved_xz, clampf(speed / maxf(spd_max, 0.01), 0.0, 1.0))
	var visual_dip := lerpf(-0.58 + sin(bob_phase) * 0.045, -1.08, swim_state.submerge_blend)
	actor.position = Vector3(pos.x, pos.y + visual_dip, pos.z)


static func _can_occupy_sea(sea_field: IsleSeaFieldScript, wx: float, wz: float) -> bool:
	if not sea_field.is_swimmable_world(wx, wz):
		return false
	for off: Vector2 in SWIM_PROBE_OFFSETS:
		if not sea_field.is_swimmable_world(wx + off.x, wz + off.y):
			return false
	return true
