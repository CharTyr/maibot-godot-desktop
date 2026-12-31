extends RefCounted
class_name IsleMotor
## Direct kinematic player avatar motor for MaiValley ACNH baseline.
## Moves at smooth walk (3.2 m/s) / sprint (5.4 m/s) speeds with organic angular turn smoothing,
## arrival deceleration scaling, tangential 3D overhang sliding, solid character separation,
## and strict cliff/water/ramp-cheek-wall invariants shared with IsleTileNav.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")

const WALK_SPEED_MPS: float = 3.2
const RUN_SPEED_MPS: float = 5.4
const ACCEL_RATE: float = 28.0
const DECEL_RATE: float = 34.0
const TURN_RATE_RAD_S: float = 15.5
const TURN_SNAP_PIVOT_RAD_S: float = 26.5
const ACTOR_RADIUS_M: float = 0.40
const INDOOR_ACTOR_RADIUS_M: float = 0.24
const ACTOR_HEIGHT_M: float = 1.76
const MAX_STEP_DELTA_S: float = 0.05
const MAX_OUTDOOR_SUBSTEP_M: float = 0.35
const MAX_INDOOR_SUBSTEP_M: float = 0.20
const PROBE_OFFSETS: Array[Vector2] = [
	Vector2.ZERO,
	Vector2(ACTOR_RADIUS_M, 0.0),
	Vector2(-ACTOR_RADIUS_M, 0.0),
	Vector2(0.0, ACTOR_RADIUS_M),
	Vector2(0.0, -ACTOR_RADIUS_M),
]
const SOLID_CLEAR_PROBES: Array[float] = [0.36, 0.30, 0.24, 0.18, 0.12, 0.06]
const ACTOR_SEP_OUTDOOR_M: float = 0.72
const ACTOR_SEP_OUTDOOR_SEATED_M: float = 0.54
const ACTOR_SEP_INDOOR_M: float = 0.56
const ACTOR_SEP_INDOOR_SEATED_M: float = 0.44
const ACTOR_SEP_MAX_DY_M: float = 0.85

# Tactile 3C: corner correction / doorway funnel / Coyote fluidity / 140ms move-intent buffer
const CORNER_NUDGE_MAX_M: float = 0.36
const CORNER_NUDGE_PROBES_M: Array[float] = [0.12, 0.24, 0.36]
const COYOTE_LEDGE_SEC: float = 0.120
const COYOTE_DOOR_SEC: float = 0.150
const MOVE_INTENT_BUFFER_SEC: float = 0.140
const PIVOT_BOOST_DURATION_SEC: float = 0.085
const PIVOT_BOOST_ACCEL_MULT: float = 1.45

var current_velocity_xz: Vector2 = Vector2.ZERO
var facing_xz: Vector2 = Vector2(0.0, 1.0)
var food_ecology: Variant = null # Runtime-only binding for G6 gentle food move-speed buff (1.04-1.08)

var coyote_ledge_sec: float = 0.0
var coyote_door_sec: float = 0.0
var last_valid_ground_pos: Vector3 = Vector3.ZERO
var last_door_cell: Vector2i = Vector2i(-1, -1)
var _pivot_boost_sec: float = 0.0
var _buffered_move_xz: Vector2 = Vector2.ZERO
var _buffered_move_run: bool = false
var _buffered_move_rem_sec: float = 0.0
var _stat_corner_nudges: int = 0
var _stat_pivot_snaps: int = 0
var _stat_coyote_saves: int = 0
var _stat_move_intents_buffered: int = 0
var _stat_move_intents_consumed: int = 0


func bind_food_ecology(p_food_ecology: Variant) -> void:
	food_ecology = p_food_ecology


func get_food_speed_multiplier() -> float:
	if food_ecology != null and food_ecology.has_method("get_move_speed_multiplier"):
		return clampf(float(food_ecology.call("get_move_speed_multiplier")), 1.0, 1.08)
	return 1.0


func reset() -> void:
	current_velocity_xz = Vector2.ZERO
	coyote_ledge_sec = 0.0
	coyote_door_sec = 0.0
	last_door_cell = Vector2i(-1, -1)
	_pivot_boost_sec = 0.0
	_buffered_move_xz = Vector2.ZERO
	_buffered_move_run = false
	_buffered_move_rem_sec = 0.0


func reset_tactile_telemetry() -> void:
	_stat_corner_nudges = 0
	_stat_pivot_snaps = 0
	_stat_coyote_saves = 0
	_stat_move_intents_buffered = 0
	_stat_move_intents_consumed = 0


func queue_move_intent(dir_xz: Vector2, is_running: bool = false) -> void:
	## Buffers directional intent inside the 140ms window so recovery exits immediately into responsive movement.
	_buffered_move_xz = dir_xz.normalized() if dir_xz.length_squared() > 0.001 else Vector2.ZERO
	_buffered_move_run = is_running
	_buffered_move_rem_sec = MOVE_INTENT_BUFFER_SEC if _buffered_move_xz.length_squared() > 0.001 else 0.0
	if _buffered_move_rem_sec > 0.0:
		_stat_move_intents_buffered += 1


func consume_move_intent() -> Dictionary:
	if _buffered_move_rem_sec <= 0.0 or _buffered_move_xz.length_squared() <= 0.001:
		return {"valid": false, "dir_xz": Vector2.ZERO, "running": false}
	var out := {
		"valid": true,
		"dir_xz": _buffered_move_xz,
		"running": _buffered_move_run,
		"remaining_sec": _buffered_move_rem_sec,
	}
	_buffered_move_xz = Vector2.ZERO
	_buffered_move_rem_sec = 0.0
	_stat_move_intents_consumed += 1
	return out


func update_coyote_timers(delta: float, near_ledge: bool = false, near_door: bool = false, door_cell: Vector2i = Vector2i(-1, -1)) -> void:
	var dt := maxf(0.0, delta)
	if near_ledge:
		coyote_ledge_sec = COYOTE_LEDGE_SEC
	else:
		coyote_ledge_sec = maxf(0.0, coyote_ledge_sec - dt)
	if near_door:
		coyote_door_sec = COYOTE_DOOR_SEC
		if door_cell.x >= 0:
			last_door_cell = door_cell
	else:
		coyote_door_sec = maxf(0.0, coyote_door_sec - dt)
		if coyote_door_sec <= 0.0:
			last_door_cell = Vector2i(-1, -1)
	if _buffered_move_rem_sec > 0.0:
		_buffered_move_rem_sec = maxf(0.0, _buffered_move_rem_sec - dt)
		if _buffered_move_rem_sec <= 0.0:
			_buffered_move_xz = Vector2.ZERO
	if _pivot_boost_sec > 0.0:
		_pivot_boost_sec = maxf(0.0, _pivot_boost_sec - dt)


func consume_ledge_coyote() -> bool:
	if coyote_ledge_sec <= 0.0:
		return false
	coyote_ledge_sec = 0.0
	_stat_coyote_saves += 1
	return true


func consume_door_coyote() -> Vector2i:
	if coyote_door_sec <= 0.0 or last_door_cell.x < 0:
		return Vector2i(-1, -1)
	var out := last_door_cell
	coyote_door_sec = 0.0
	last_door_cell = Vector2i(-1, -1)
	_stat_coyote_saves += 1
	return out


func get_tactile_telemetry() -> Dictionary:
	return {
		"corner_nudges": _stat_corner_nudges,
		"pivot_snaps": _stat_pivot_snaps,
		"coyote_saves": _stat_coyote_saves,
		"coyote_ledge_active": coyote_ledge_sec > 0.0,
		"coyote_door_active": coyote_door_sec > 0.0,
		"move_intents_buffered": _stat_move_intents_buffered,
		"move_intents_consumed": _stat_move_intents_consumed,
		"pivot_boost_active": _pivot_boost_sec > 0.0,
	}


static func rotate_dir_smooth(cur_dir: Vector2, want_dir: Vector2, delta: float, base_rate: float = TURN_RATE_RAD_S) -> Vector2:
	if want_dir.length_squared() < 0.0001:
		return cur_dir
	var wn := want_dir.normalized()
	if cur_dir.length_squared() < 0.0001:
		return wn
	var cn := cur_dir.normalized()
	var ang := cn.angle_to(wn)
	var abs_a := absf(ang)
	if abs_a <= 0.001:
		return wn
	var rate := TURN_SNAP_PIVOT_RAD_S if abs_a > 2.05 else base_rate
	var max_step := rate * delta
	if abs_a <= max_step:
		return wn
	return cn.rotated(signf(ang) * max_step).normalized()


static func find_blocking_actor(
	self_actor: ValleyResidentActor,
	cur_pos: Vector3,
	next_pos: Vector3,
	other_actors: Array,
	min_dist: float = ACTOR_SEP_OUTDOOR_M,
	seated_min_dist: float = ACTOR_SEP_OUTDOOR_SEATED_M
) -> ValleyResidentActor:
	## Solid circular actor-vs-actor collision with depenetration safety:
	## Blocks entering another visible same-tier actor's body, while ALWAYS allowing steps that strictly move OUT of an existing overlap!
	if other_actors.is_empty():
		return null
	var nearest: ValleyResidentActor = null
	var nearest_d_sq := INF
	for o_v in other_actors:
		if not (o_v is ValleyResidentActor):
			continue
		var other := o_v as ValleyResidentActor
		if other == self_actor or not is_instance_valid(other) or not other.visible:
			continue
		var op := other.current_anchor_pos
		if absf(op.y - next_pos.y) > ACTOR_SEP_MAX_DY_M:
			continue
		var req_d := seated_min_dist if (other.is_seated_or_seating() or other.is_getting_up()) else min_dist
		var req_sq := req_d * req_d
		var ndx := next_pos.x - op.x
		var ndz := next_pos.z - op.z
		var next_d_sq := ndx * ndx + ndz * ndz
		if next_d_sq >= req_sq:
			continue
		var cdx := cur_pos.x - op.x
		var cdz := cur_pos.z - op.z
		var cur_d_sq := cdx * cdx + cdz * cdz
		if cur_d_sq < req_sq and sqrt(next_d_sq) > sqrt(cur_d_sq) + 0.002:
			continue
		if next_d_sq < nearest_d_sq:
			nearest_d_sq = next_d_sq
			nearest = other
	return nearest


static func find_overlapping_actor(
	self_actor: ValleyResidentActor,
	cur_pos: Vector3,
	other_actors: Array,
	min_dist: float = ACTOR_SEP_OUTDOOR_M,
	seated_min_dist: float = ACTOR_SEP_OUTDOOR_SEATED_M
) -> Dictionary:
	## Returns the deepest currently overlapping visible same-tier actor, with a guaranteed unit-length escape vector away_xz.
	var best: Dictionary = {}
	var best_pen := 0.0
	for o_v in other_actors:
		if not (o_v is ValleyResidentActor):
			continue
		var other := o_v as ValleyResidentActor
		if other == self_actor or not is_instance_valid(other) or not other.visible:
			continue
		var op := other.current_anchor_pos
		if absf(op.y - cur_pos.y) > ACTOR_SEP_MAX_DY_M:
			continue
		var req_d := seated_min_dist if (other.is_seated_or_seating() or other.is_getting_up()) else min_dist
		var dx := cur_pos.x - op.x
		var dz := cur_pos.z - op.z
		var d_sq := dx * dx + dz * dz
		var thresh := req_d - 0.02
		if d_sq >= thresh * thresh:
			continue
		var d := sqrt(d_sq)
		var pen := req_d - d
		if pen > 0.02 and pen > best_pen:
			best_pen = pen
			var away := Vector2(dx / d, dz / d) if d > 0.005 else Vector2(1.0, 0.0)
			best = {"actor": other, "dist": d, "req_d": req_d, "pen": pen, "away_xz": away}
	return best


static func build_actor_slide_candidates(step_xz: Vector2, cur_pos: Vector3, blocker_pos: Vector3, hand_sign: float = 1.0) -> Array[Vector2]:
	## Generates smooth non-zero tangential & outward slide vectors around a blocking character (zero head-on cancellation!).
	var out: Array[Vector2] = []
	var step_len := step_xz.length()
	if step_len < 0.0001:
		return out
	var dir := step_xz / step_len
	var diff := Vector2(cur_pos.x - blocker_pos.x, cur_pos.z - blocker_pos.z)
	var d := diff.length()
	var away := (diff / d) if d > 0.005 else Vector2(-dir.y * hand_sign, dir.x * hand_sign)
	var tang_l := Vector2(-away.y, away.x)
	var tang_r := Vector2(away.y, -away.x)
	var dot_l := tang_l.dot(dir)
	var dot_r := tang_r.dot(dir)
	var tang_pref := tang_r if (dot_r > dot_l + 0.04 or (absf(dot_r - dot_l) <= 0.04 and hand_sign >= 0.0)) else tang_l
	var tang_alt := tang_l if tang_pref == tang_r else tang_r
	for v in [
		(tang_pref * 0.88 + away * 0.32).normalized(),
		tang_pref,
		(tang_pref * 0.60 + away * 0.80).normalized(),
		(tang_alt * 0.88 + away * 0.32).normalized(),
		tang_alt,
		away,
	]:
		if v.length_squared() > 0.01:
			out.append(v * step_len)
	return out


func step(
	actor: ValleyResidentActor,
	tile_map: IsleTileMapScript,
	input_xz: Vector2,
	is_running: bool,
	delta: float,
	other_actors: Array = [],
	speed_scale: float = 1.0
) -> Dictionary:
	if actor == null or tile_map == null or delta <= 0.0:
		return {"moved_m": 0.0, "pos": Vector3.ZERO, "facing": facing_xz}
	delta = minf(delta, MAX_STEP_DELTA_S)

	var food_mult := get_food_speed_multiplier()
	var eff_scale := clampf(speed_scale, 0.0, 1.25) * food_mult
	var max_spd := (RUN_SPEED_MPS if is_running else WALK_SPEED_MPS) * eff_scale
	var has_input := input_xz.length_squared() > 0.001 and speed_scale > 0.005
	var want_dir := input_xz.normalized() if input_xz.length_squared() > 0.001 else Vector2.ZERO
	if want_dir.length_squared() > 0.001:
		if current_velocity_xz.length_squared() > 0.25 and current_velocity_xz.normalized().dot(want_dir) < -0.34:
			_pivot_boost_sec = PIVOT_BOOST_DURATION_SEC
			_stat_pivot_snaps += 1
		facing_xz = rotate_dir_smooth(facing_xz, want_dir, delta)
	var target_vel := want_dir * max_spd if has_input else Vector2.ZERO
	var eff_accel := ACCEL_RATE * (PIVOT_BOOST_ACCEL_MULT if _pivot_boost_sec > 0.0 else 1.0)
	if has_input:
		current_velocity_xz = current_velocity_xz.move_toward(target_vel, eff_accel * delta)
	else:
		current_velocity_xz = current_velocity_xz.move_toward(Vector2.ZERO, DECEL_RATE * delta)
	if _pivot_boost_sec > 0.0:
		_pivot_boost_sec = maxf(0.0, _pivot_boost_sec - delta)
	if _buffered_move_rem_sec > 0.0:
		_buffered_move_rem_sec = maxf(0.0, _buffered_move_rem_sec - delta)
		if _buffered_move_rem_sec <= 0.0:
			_buffered_move_xz = Vector2.ZERO

	var step_xz := current_velocity_xz * delta
	var step_len_sq := step_xz.length_squared()
	if step_len_sq < 0.00000025:
		actor.apply_driven_motion(actor.current_anchor_pos, facing_xz, 0.0, 0.0)
		return {"moved_m": 0.0, "pos": actor.current_anchor_pos, "facing": facing_xz}

	var cur_pos := actor.current_anchor_pos
	var next_pos := cur_pos
	var step_len := sqrt(step_len_sq)
	var n_sub := maxi(1, int(ceilf(step_len / MAX_OUTDOOR_SUBSTEP_M)))
	var sub_step := step_xz / float(n_sub)
	for _si in range(n_sub):
		var sub_next := _resolve_tile_safe_move(actor, tile_map, next_pos, sub_step, other_actors)
		var sub_dx := sub_next.x - next_pos.x
		var sub_dz := sub_next.z - next_pos.z
		next_pos = sub_next
		if sub_dx * sub_dx + sub_dz * sub_dz < 0.00000001:
			break
	var disp_xz := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z)
	var moved_m := disp_xz.length()
	if moved_m < 0.0005:
		current_velocity_xz = Vector2.ZERO
	elif moved_m < step_len * 0.85:
		current_velocity_xz = (disp_xz / moved_m) * (moved_m / maxf(delta, 0.001))
	var spd_now := current_velocity_xz.length()
	var run_ratio := (
		clampf(spd_now / maxf(WALK_SPEED_MPS, 0.1), 0.0, 1.0) * 0.48
		if spd_now <= WALK_SPEED_MPS + 0.05
		else lerpf(0.48, 1.0, clampf((spd_now - WALK_SPEED_MPS) / maxf(RUN_SPEED_MPS - WALK_SPEED_MPS, 0.1), 0.0, 1.0))
	)
	var visual_facing := facing_xz
	if moved_m > 0.002:
		var actual_dir := disp_xz / moved_m
		visual_facing = rotate_dir_smooth(facing_xz, actual_dir, delta * 0.65)
	actor.apply_driven_motion(next_pos, visual_facing, moved_m, run_ratio)
	return {"moved_m": moved_m, "pos": next_pos, "facing": facing_xz}


func _resolve_interior_substep(actor: ValleyResidentActor, interior_walk: Variant, cur_pos: Vector3, step_xz: Vector2, other_actors: Array) -> Vector3:
	var cur_ok := bool(interior_walk.call("is_point_walkable", cur_pos.x, cur_pos.z, INDOOR_ACTOR_RADIUS_M))
	var full_p := Vector3(cur_pos.x + step_xz.x, 0.0, cur_pos.z + step_xz.y)
	var blk := find_blocking_actor(actor, cur_pos, full_p, other_actors, ACTOR_SEP_INDOOR_M, ACTOR_SEP_INDOOR_SEATED_M) if not other_actors.is_empty() else null
	if blk == null:
		if bool(interior_walk.call("is_point_walkable", full_p.x, full_p.z, INDOOR_ACTOR_RADIUS_M)):
			return full_p
		if not cur_ok and bool(interior_walk.call("is_point_walkable", full_p.x, full_p.z, 0.12)):
			return full_p
	var cands: Array[Vector2] = []
	if blk != null:
		for sc in build_actor_slide_candidates(step_xz, cur_pos, blk.current_anchor_pos, 1.0):
			cands.append(sc)
	cands.append(Vector2(step_xz.x, 0.0))
	cands.append(Vector2(0.0, step_xz.y))
	cands.append(step_xz.rotated(0.56) * 0.88)
	cands.append(step_xz.rotated(-0.56) * 0.88)
	var in_nudge := compute_interior_corner_nudge_xz(interior_walk, cur_pos, step_xz)
	if in_nudge.length_squared() > 0.000001:
		cands.push_front(in_nudge)
	for cand: Vector2 in cands:
		if cand.length_squared() < 0.0000001:
			continue
		var tx := cur_pos.x + cand.x
		var tz := cur_pos.z + cand.y
		var cand_p := Vector3(tx, 0.0, tz)
		if not other_actors.is_empty() and find_blocking_actor(actor, cur_pos, cand_p, other_actors, ACTOR_SEP_INDOOR_M, ACTOR_SEP_INDOOR_SEATED_M) != null:
			continue
		if bool(interior_walk.call("is_point_walkable", tx, tz, INDOOR_ACTOR_RADIUS_M)):
			if in_nudge.length_squared() > 0.000001 and cand == in_nudge:
				_stat_corner_nudges += 1
			return cand_p
		if not cur_ok and bool(interior_walk.call("is_point_walkable", tx, tz, 0.12)):
			return cand_p
	return cur_pos


func compute_interior_corner_nudge_xz(interior_walk: Variant, cur_pos: Vector3, step_xz: Vector2) -> Vector2:
	## Indoor doorway & furniture corner funnel: smoothly nudges past jambs without relaxing solid radius.
	var slen := step_xz.length()
	if interior_walk == null or slen < 0.002:
		return Vector2.ZERO
	var fwd := step_xz / slen
	var perp := Vector2(-fwd.y, fwd.x)
	for off_m: float in [0.10, 0.20, 0.30]:
		for sgn: float in [1.0, -1.0]:
			var px := cur_pos.x + step_xz.x + perp.x * off_m * sgn
			var pz := cur_pos.z + step_xz.y + perp.y * off_m * sgn
			if bool(interior_walk.call("is_point_walkable", px, pz, INDOOR_ACTOR_RADIUS_M)):
				var lat_s := perp * sgn * minf(off_m, slen * 0.92)
				if bool(interior_walk.call("is_point_walkable", cur_pos.x + lat_s.x, cur_pos.z + lat_s.y, INDOOR_ACTOR_RADIUS_M)):
					return lat_s
	return Vector2.ZERO


func step_interior(
	actor: ValleyResidentActor,
	interior_walk: Variant,
	input_xz: Vector2,
	is_running: bool,
	delta: float,
	other_actors: Array = [],
	speed_scale: float = 1.0
) -> Dictionary:
	## Deterministic indoor kinematic movement along IsleInteriorWalk (0.5m cell grid, smooth wall & actor slide).
	if actor == null or interior_walk == null or delta <= 0.0:
		return {"moved_m": 0.0, "pos": Vector3.ZERO, "facing": facing_xz}
	delta = minf(delta, MAX_STEP_DELTA_S)
	var food_mult := get_food_speed_multiplier()
	var eff_scale := clampf(speed_scale, 0.0, 1.25) * food_mult
	var max_spd := ((RUN_SPEED_MPS * 0.78) if is_running else (WALK_SPEED_MPS * 0.85)) * eff_scale
	var has_input := input_xz.length_squared() > 0.001 and speed_scale > 0.005
	var want_dir := input_xz.normalized() if input_xz.length_squared() > 0.001 else Vector2.ZERO
	if want_dir.length_squared() > 0.001:
		facing_xz = rotate_dir_smooth(facing_xz, want_dir, delta)
	var target_vel := want_dir * max_spd if has_input else Vector2.ZERO
	if has_input:
		current_velocity_xz = current_velocity_xz.move_toward(target_vel, ACCEL_RATE * delta)
	else:
		current_velocity_xz = current_velocity_xz.move_toward(Vector2.ZERO, DECEL_RATE * delta)
	var step_xz := current_velocity_xz * delta
	var step_len_sq := step_xz.length_squared()
	if step_len_sq < 0.00000025:
		actor.apply_driven_motion(actor.current_anchor_pos, facing_xz, 0.0, 0.0)
		return {"moved_m": 0.0, "pos": actor.current_anchor_pos, "facing": facing_xz}
	var cur_pos := actor.current_anchor_pos
	var next_pos := cur_pos
	var step_len := sqrt(step_len_sq)
	var n_sub := maxi(1, int(ceilf(step_len / MAX_INDOOR_SUBSTEP_M)))
	var sub_step := step_xz / float(n_sub)
	for _si in range(n_sub):
		var sub_next := _resolve_interior_substep(actor, interior_walk, next_pos, sub_step, other_actors)
		var sub_dx := sub_next.x - next_pos.x
		var sub_dz := sub_next.z - next_pos.z
		next_pos = sub_next
		if sub_dx * sub_dx + sub_dz * sub_dz < 0.00000001:
			break
	var disp_xz := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z)
	var moved_m := disp_xz.length()
	if moved_m < 0.0005:
		current_velocity_xz = Vector2.ZERO
	elif moved_m < step_len * 0.85:
		current_velocity_xz = (disp_xz / moved_m) * (moved_m / maxf(delta, 0.001))
	var in_walk_spd := maxf(WALK_SPEED_MPS * 0.85, 0.1)
	var in_run_spd := maxf(RUN_SPEED_MPS * 0.78, in_walk_spd + 0.1)
	var spd_in := current_velocity_xz.length()
	var run_ratio := (
		clampf(spd_in / in_walk_spd, 0.0, 1.0) * 0.48
		if spd_in <= in_walk_spd + 0.05
		else lerpf(0.48, 1.0, clampf((spd_in - in_walk_spd) / (in_run_spd - in_walk_spd), 0.0, 1.0))
	)
	actor.apply_driven_motion(next_pos, facing_xz, moved_m, run_ratio)
	return {"moved_m": moved_m, "pos": next_pos, "facing": facing_xz}


func resolve_overlap_indoors(actor: ValleyResidentActor, interior_walk: Variant, other_actors: Array, delta: float) -> bool:
	if actor == null or interior_walk == null or other_actors.is_empty() or delta <= 0.0:
		return false
	var ov := find_overlapping_actor(actor, actor.current_anchor_pos, other_actors, ACTOR_SEP_INDOOR_M, ACTOR_SEP_INDOOR_SEATED_M)
	if ov.is_empty():
		return false
	var step_len := minf(float(ov["pen"]) + 0.03, 2.2 * delta)
	var away: Vector2 = ov["away_xz"] as Vector2
	var cur_pos := actor.current_anchor_pos
	for ang_deg in [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0]:
		var d := away.rotated(deg_to_rad(ang_deg))
		var cand_p := Vector3(cur_pos.x + d.x * step_len, 0.0, cur_pos.z + d.y * step_len)
		if not bool(interior_walk.call("is_point_walkable", cand_p.x, cand_p.z, INDOOR_ACTOR_RADIUS_M)):
			continue
		if find_blocking_actor(actor, cur_pos, cand_p, other_actors, ACTOR_SEP_INDOOR_M, ACTOR_SEP_INDOOR_SEATED_M) != null:
			continue
		actor.apply_driven_motion(cand_p, facing_xz, step_len, 0.0)
		return true
	return false


func resolve_overlap_outdoors(actor: ValleyResidentActor, tile_map: IsleTileMapScript, other_actors: Array, delta: float) -> bool:
	if actor == null or tile_map == null or other_actors.is_empty() or delta <= 0.0:
		return false
	var ov := find_overlapping_actor(actor, actor.current_anchor_pos, other_actors, ACTOR_SEP_OUTDOOR_M, ACTOR_SEP_OUTDOOR_SEATED_M)
	if ov.is_empty():
		return false
	var step_len := minf(float(ov["pen"]) * 0.55 + 0.02, 2.0 * delta)
	var away: Vector2 = ov["away_xz"] as Vector2
	var cur_pos := actor.current_anchor_pos
	var cur_cell := IsleTileMapScript.world_to_cell(cur_pos.x, cur_pos.z)
	var w3d: World3D = null if bool(actor.get_meta("stay_behind_main_island", false)) else (actor.get_world_3d() if actor.is_inside_tree() else null)
	for ang_deg in [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0]:
		var d := away.rotated(deg_to_rad(ang_deg))
		var tx := cur_pos.x + d.x * step_len
		var tz := cur_pos.z + d.y * step_len
		if not _is_point_walkable_from(tile_map, cur_cell, tx, tz):
			continue
		var cand_p := Vector3(tx, tile_map.world_surface_y(tx, tz), tz)
		if find_blocking_actor(actor, cur_pos, cand_p, other_actors, ACTOR_SEP_OUTDOOR_M, ACTOR_SEP_OUTDOOR_SEATED_M) != null:
			continue
		if w3d != null and not _is_solid_clear_at(w3d, cand_p, ACTOR_RADIUS_M):
			continue
		actor.apply_driven_motion(cand_p, facing_xz, step_len, 0.0)
		return true
	return false


func _is_solid_clear_at(w3d: World3D, foot_pos: Vector3, radius_m: float) -> bool:
	if w3d == null or w3d.direct_space_state == null:
		return true
	return ValleyPhysicsContract._is_capsule_free_at(w3d.direct_space_state, foot_pos, radius_m, ACTOR_HEIGHT_M)


func _solid_rest_info(w3d: World3D, foot_pos: Vector3, radius_m: float) -> Dictionary:
	if w3d == null or w3d.direct_space_state == null:
		return {}
	var body_h := maxf(ACTOR_HEIGHT_M - 0.44, 0.65)
	var cap: CylinderShape3D = ValleyPhysicsContract._get_pooled_capsule(radius_m, body_h)
	var qp := PhysicsShapeQueryParameters3D.new()
	qp.shape = cap
	qp.transform = Transform3D(Basis.IDENTITY, foot_pos + Vector3(0.0, 0.38 + body_h * 0.5, 0.0))
	qp.collision_mask = ValleyPhysicsContract.MASK_MOVEMENT_OBSTACLES
	return w3d.direct_space_state.get_rest_info(qp)


func _clear_solid_radius(w3d: World3D, foot_pos: Vector3) -> float:
	if w3d == null or w3d.direct_space_state == null:
		return ACTOR_RADIUS_M
	for r_probe: float in SOLID_CLEAR_PROBES:
		if _is_solid_clear_at(w3d, foot_pos, r_probe):
			return r_probe
	return 0.0


func _accept_solid_move(w3d: World3D, cur_solid_ok: bool, cur_clear_r: float, out_normal_xz: Vector2, cand_xz: Vector2, out_p: Vector3) -> bool:
	if w3d == null:
		return true
	if _is_solid_clear_at(w3d, out_p, ACTOR_RADIUS_M):
		return true
	if cur_solid_ok:
		return false
	# Embedded recovery: ONLY allow moving strictly outward from the solid collider (NEVER deeper inside!).
	if out_normal_xz.length_squared() > 0.0001 and cand_xz.dot(out_normal_xz) > 0.001:
		return true
	return _clear_solid_radius(w3d, out_p) > cur_clear_r + 0.01


func _is_center_walkable_from(tile_map: IsleTileMapScript, from_cell: Vector2i, wx: float, wz: float) -> bool:
	var min_x := IsleTileMapScript.ORIGIN_X + 0.4
	var max_x := IsleTileMapScript.ORIGIN_X + float(IsleTileMapScript.WIDTH) * IsleTileMapScript.TILE_SIZE_M - 0.4
	var min_z := IsleTileMapScript.ORIGIN_Z + 0.4
	var max_z := IsleTileMapScript.ORIGIN_Z + float(IsleTileMapScript.HEIGHT) * IsleTileMapScript.TILE_SIZE_M - 0.4
	if wx < min_x or wx > max_x or wz < min_z or wz > max_z:
		return false
	var c := IsleTileMapScript.world_to_cell(wx, wz)
	if not tile_map.get_walkable_land(c.x, c.y):
		return false
	if c == from_cell:
		return true
	var step_v := c - from_cell
	if absi(step_v.x) > 1 or absi(step_v.y) > 1:
		return false
	if step_v.x == 0 or step_v.y == 0:
		return not String(IsleTileNavScript.can_step_between_cells(tile_map, from_cell, c, false)).is_empty()
	var mid_x := Vector2i(c.x, from_cell.y)
	var mid_z := Vector2i(from_cell.x, c.y)
	var ok_a := tile_map.get_walkable_land(mid_x.x, mid_x.y) and not String(IsleTileNavScript.can_step_between_cells(tile_map, from_cell, mid_x, false)).is_empty() and not String(IsleTileNavScript.can_step_between_cells(tile_map, mid_x, c, false)).is_empty()
	var ok_b := tile_map.get_walkable_land(mid_z.x, mid_z.y) and not String(IsleTileNavScript.can_step_between_cells(tile_map, from_cell, mid_z, false)).is_empty() and not String(IsleTileNavScript.can_step_between_cells(tile_map, mid_z, c, false)).is_empty()
	## R5-03: diagonal margin-recovery must NEVER cut across ANY blocked orthogonal corner (river,
	## 2-tier cliff, ramp cheek wall, or runtime unwalkable cell): require BOTH intermediates valid!
	return ok_a and ok_b


func _outdoor_tile_margin_escape(tile_map: IsleTileMapScript, cell: Vector2i, wx: float, wz: float) -> Dictionary:
	## Continuous distance from `(wx, wz)` to the nearest non-step-walkable cardinal neighbor
	## boundary of `cell`, plus the unit outward escape vector away from any breached `ACTOR_RADIUS_M` margin.
	var x0 := IsleTileMapScript.ORIGIN_X + float(cell.x) * IsleTileMapScript.TILE_SIZE_M
	var x1 := x0 + IsleTileMapScript.TILE_SIZE_M
	var z0 := IsleTileMapScript.ORIGIN_Z + float(cell.y) * IsleTileMapScript.TILE_SIZE_M
	var z1 := z0 + IsleTileMapScript.TILE_SIZE_M
	var min_clear := ACTOR_RADIUS_M + 1.0
	var esc := Vector2.ZERO
	var dirs: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
	for d in dirs:
		var nb := cell + d
		var nb_ok := tile_map.in_bounds(nb.x, nb.y) and tile_map.get_walkable_land(nb.x, nb.y) and not String(IsleTileNavScript.can_step_between_cells(tile_map, cell, nb, false)).is_empty()
		if nb_ok:
			continue
		var dist_e := ACTOR_RADIUS_M + 1.0
		if d.x == -1:
			dist_e = wx - x0
		elif d.x == 1:
			dist_e = x1 - wx
		elif d.y == -1:
			dist_e = wz - z0
		else:
			dist_e = z1 - wz
		min_clear = minf(min_clear, dist_e)
		if dist_e < ACTOR_RADIUS_M:
			esc -= Vector2(float(d.x), float(d.y)) * (ACTOR_RADIUS_M - dist_e)
	var esc_dir := esc.normalized() if esc.length_squared() > 0.00001 else Vector2.ZERO
	return {"min_clear": min_clear, "escape_dir": esc_dir}


func _accept_tile_move(
	tile_map: IsleTileMapScript,
	from_cell: Vector2i,
	cur_tile_ok: bool,
	cur_min_clear: float,
	cur_escape_dir: Vector2,
	cand_xz: Vector2,
	tx: float,
	tz: float
) -> bool:
	if _is_point_walkable_from(tile_map, from_cell, tx, tz):
		return true
	if cur_tile_ok:
		return false
	# Margin recovery (e.g., dismounting an outdoor bench whose stand_front_pos sits < ACTOR_RADIUS_M
	# from the bench cell): keep the center strictly on walkable land and ONLY allow steps that
	# move strictly out of the breached margin (never deeper toward the blocked tile!).
	if not _is_center_walkable_from(tile_map, from_cell, tx, tz):
		return false
	var cand_cell := IsleTileMapScript.world_to_cell(tx, tz)
	var ci := _outdoor_tile_margin_escape(tile_map, cand_cell, tx, tz)
	var cand_clear := float(ci["min_clear"])
	if cand_clear > cur_min_clear + 0.0005:
		return true
	if cur_escape_dir.length_squared() > 0.0001 and cand_xz.dot(cur_escape_dir) > 0.0005 and cand_clear >= cur_min_clear - 0.0005:
		return true
	return false


func _resolve_tile_safe_move(actor: ValleyResidentActor, tile_map: IsleTileMapScript, cur_pos: Vector3, step_xz: Vector2, other_actors: Array = []) -> Vector3:
	var cur_cell := IsleTileMapScript.world_to_cell(cur_pos.x, cur_pos.z)
	var w3d: World3D = null if bool(actor.get_meta("stay_behind_main_island", false)) else (actor.get_world_3d() if actor.is_inside_tree() else null)
	var full_x := cur_pos.x + step_xz.x
	var full_z := cur_pos.z + step_xz.y
	var full_p := Vector3(full_x, tile_map.world_surface_y(full_x, full_z), full_z)
	var blk: ValleyResidentActor = null
	if not other_actors.is_empty():
		blk = find_blocking_actor(actor, cur_pos, full_p, other_actors, ACTOR_SEP_OUTDOOR_M, ACTOR_SEP_OUTDOOR_SEATED_M)
	# A clear destination never needs the departure point's embedded-recovery probes.
	if blk == null and _is_point_walkable_from(tile_map, cur_cell, full_x, full_z) and _is_solid_clear_at(w3d, full_p, ACTOR_RADIUS_M):
		return full_p

	var cur_tile_ok := _is_point_walkable_from(tile_map, cur_cell, cur_pos.x, cur_pos.z)
	var cur_min_clear := ACTOR_RADIUS_M
	var cur_escape_dir := Vector2.ZERO
	if not cur_tile_ok:
		var tinfo := _outdoor_tile_margin_escape(tile_map, cur_cell, cur_pos.x, cur_pos.z)
		cur_min_clear = float(tinfo["min_clear"])
		cur_escape_dir = tinfo["escape_dir"] as Vector2
	var cur_solid_ok := _is_solid_clear_at(w3d, cur_pos, ACTOR_RADIUS_M)
	var cur_clear_r := ACTOR_RADIUS_M if cur_solid_ok else _clear_solid_radius(w3d, cur_pos)
	var out_normal_xz := Vector2.ZERO
	if not cur_solid_ok and w3d != null:
		var ri := _solid_rest_info(w3d, cur_pos, ACTOR_RADIUS_M)
		if not ri.is_empty():
			var n3: Vector3 = ri.get("normal", Vector3.ZERO) as Vector3
			out_normal_xz = Vector2(n3.x, n3.z)
			if out_normal_xz.length_squared() > 0.0001:
				out_normal_xz = out_normal_xz.normalized()

	if blk == null and (not cur_tile_ok or not cur_solid_ok) and _accept_tile_move(tile_map, cur_cell, cur_tile_ok, cur_min_clear, cur_escape_dir, step_xz, full_x, full_z):
		if _accept_solid_move(w3d, cur_solid_ok, cur_clear_r, out_normal_xz, step_xz, full_p):
			return full_p

	var cands: Array[Vector2] = []
	if blk != null:
		for sc in build_actor_slide_candidates(step_xz, cur_pos, blk.current_anchor_pos, 1.0):
			cands.append(sc)
	cands.append(Vector2(step_xz.x, 0.0))
	cands.append(Vector2(0.0, step_xz.y))
	# Tangential fan probes glide cleanly around diagonal/round 3D furniture overhangs inside walkable tiles!
	cands.append(step_xz.rotated(0.58) * 0.90)
	cands.append(step_xz.rotated(-0.58) * 0.90)
	cands.append(step_xz.rotated(1.08) * 0.78)
	cands.append(step_xz.rotated(-1.08) * 0.78)
	# Tactile 3C: lateral corner-correction / doorway funnel assist when brushing tile corners head-on.
	var nudge_xz := compute_corner_nudge_xz(tile_map, cur_pos, step_xz, cur_cell)
	if nudge_xz.length_squared() > 0.000001:
		cands.push_front(nudge_xz)
	if not cur_tile_ok and cur_escape_dir.length_squared() > 0.0001:
		var slen := maxf(step_xz.length(), 0.08)
		var glide := (step_xz.normalized() * 0.55 + cur_escape_dir * 0.85)
		if glide.length_squared() > 0.001:
			cands.append(glide.normalized() * slen)
		cands.append(cur_escape_dir * minf(slen, 0.24))
	if not cur_solid_ok and out_normal_xz.length_squared() > 0.0001:
		cands.append(out_normal_xz * minf(maxf(step_xz.length(), 0.08), 0.24))
	for cand_xz: Vector2 in cands:
		if cand_xz.length_squared() < 0.0000001:
			continue
		var test_x: float = cur_pos.x + cand_xz.x
		var test_z: float = cur_pos.z + cand_xz.y
		if not _accept_tile_move(tile_map, cur_cell, cur_tile_ok, cur_min_clear, cur_escape_dir, cand_xz, test_x, test_z):
			continue
		var target_y: float = tile_map.world_surface_y(test_x, test_z)
		var out_p := Vector3(test_x, target_y, test_z)
		if not other_actors.is_empty() and find_blocking_actor(actor, cur_pos, out_p, other_actors, ACTOR_SEP_OUTDOOR_M, ACTOR_SEP_OUTDOOR_SEATED_M) != null:
			continue
		if not _accept_solid_move(w3d, cur_solid_ok, cur_clear_r, out_normal_xz, cand_xz, out_p):
			continue
		if nudge_xz.length_squared() > 0.000001 and cand_xz == nudge_xz:
			_stat_corner_nudges += 1
		last_valid_ground_pos = out_p
		return out_p
	return cur_pos


func compute_corner_nudge_xz(tile_map: IsleTileMapScript, cur_pos: Vector3, step_xz: Vector2, from_cell: Vector2i) -> Vector2:
	## Probes perpendicular offsets up to CORNER_NUDGE_MAX_M so players brushing a cliff/corner/door jamb
	## smoothly slide past instead of halting dead. Strictly preserves tile walkability invariants.
	var slen := step_xz.length()
	if tile_map == null or slen < 0.002:
		return Vector2.ZERO
	var fwd := step_xz / slen
	var perp := Vector2(-fwd.y, fwd.x)
	for off_m: float in CORNER_NUDGE_PROBES_M:
		for sgn: float in [1.0, -1.0]:
			var probe_x := cur_pos.x + step_xz.x + perp.x * off_m * sgn
			var probe_z := cur_pos.z + step_xz.y + perp.y * off_m * sgn
			if _is_point_walkable_from(tile_map, from_cell, probe_x, probe_z):
				# Step laterally toward the clear opening while preserving forward feel.
				var lat_step := perp * sgn * minf(off_m, slen * 0.92)
				if _is_point_walkable_from(tile_map, from_cell, cur_pos.x + lat_step.x, cur_pos.z + lat_step.y):
					return lat_step
				var diag_step := (fwd * 0.35 + perp * sgn * 0.93).normalized() * slen
				if _is_point_walkable_from(tile_map, from_cell, cur_pos.x + diag_step.x, cur_pos.z + diag_step.y):
					return diag_step
	return Vector2.ZERO


func _is_point_walkable_from(tile_map: IsleTileMapScript, from_cell: Vector2i, wx: float, wz: float) -> bool:
	var min_x := IsleTileMapScript.ORIGIN_X + 0.4
	var max_x := IsleTileMapScript.ORIGIN_X + float(IsleTileMapScript.WIDTH) * IsleTileMapScript.TILE_SIZE_M - 0.4
	var min_z := IsleTileMapScript.ORIGIN_Z + 0.4
	var max_z := IsleTileMapScript.ORIGIN_Z + float(IsleTileMapScript.HEIGHT) * IsleTileMapScript.TILE_SIZE_M - 0.4
	if wx < min_x or wx > max_x or wz < min_z or wz > max_z:
		return false
	# Check center + actor radius margin against non-walkable tiles, cliffs, AND ramp cheek walls (shared w/ IsleTileNav!)
	# Center comes first. Any radius probe in that same cell has identical terrain and edge rules.
	var center := Vector2i(-1, -1)
	for off: Vector2 in PROBE_OFFSETS:
		var c := IsleTileMapScript.world_to_cell(wx + off.x, wz + off.y)
		if c == center:
			continue
		if off == Vector2.ZERO:
			center = c
		if not tile_map.get_walkable_land(c.x, c.y):
			return false
		if c != from_cell:
			var step_v := c - from_cell
			if absi(step_v.x) > 1 or absi(step_v.y) > 1:
				return false
			if step_v.x == 0 or step_v.y == 0:
				if String(IsleTileNavScript.can_step_between_cells(tile_map, from_cell, c, false)).is_empty():
					return false
			else:
				# Diagonal corner: both orthogonal intermediate steps must respect cheek walls & cliff steps
				var mid_x := Vector2i(c.x, from_cell.y)
				var mid_z := Vector2i(from_cell.x, c.y)
				var ok_a := tile_map.get_walkable_land(mid_x.x, mid_x.y) and not String(IsleTileNavScript.can_step_between_cells(tile_map, from_cell, mid_x, false)).is_empty() and not String(IsleTileNavScript.can_step_between_cells(tile_map, mid_x, c, false)).is_empty()
				var ok_b := tile_map.get_walkable_land(mid_z.x, mid_z.y) and not String(IsleTileNavScript.can_step_between_cells(tile_map, from_cell, mid_z, false)).is_empty() and not String(IsleTileNavScript.can_step_between_cells(tile_map, mid_z, c, false)).is_empty()
				if not ok_a and not ok_b:
					return false
	return true
