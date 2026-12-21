extends RefCounted
class_name IsleMotor
## Direct kinematic player avatar motor for MaiValley ACNH baseline.
## Moves at smooth walk (3.2 m/s) / sprint (5.4 m/s) speeds with organic angular turn smoothing,
## arrival deceleration scaling, tangential 3D overhang sliding, solid character separation,
## and strict cliff/water/ramp-cheek-wall invariants shared with IsleTileNav.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

const WALK_SPEED_MPS: float = 3.2
const RUN_SPEED_MPS: float = 5.4
const ACCEL_RATE: float = 28.0
const DECEL_RATE: float = 34.0
const TURN_RATE_RAD_S: float = 15.5
const TURN_SNAP_PIVOT_RAD_S: float = 26.5
const ACTOR_RADIUS_M: float = 0.40
const INDOOR_ACTOR_RADIUS_M: float = 0.24
const ACTOR_HEIGHT_M: float = 1.76
const ACTOR_SEP_OUTDOOR_M: float = 0.72
const ACTOR_SEP_OUTDOOR_SEATED_M: float = 0.54
const ACTOR_SEP_INDOOR_M: float = 0.56
const ACTOR_SEP_INDOOR_SEATED_M: float = 0.44
const ACTOR_SEP_MAX_DY_M: float = 0.85

var current_velocity_xz: Vector2 = Vector2.ZERO
var facing_xz: Vector2 = Vector2(0.0, 1.0)


func reset() -> void:
	current_velocity_xz = Vector2.ZERO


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
	var nearest_d := INF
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
		var next_d := Vector2(next_pos.x - op.x, next_pos.z - op.z).length()
		if next_d >= req_d:
			continue
		var cur_d := Vector2(cur_pos.x - op.x, cur_pos.z - op.z).length()
		if cur_d < req_d and next_d > cur_d + 0.002:
			continue
		if next_d < nearest_d:
			nearest_d = next_d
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
		var diff := Vector2(cur_pos.x - op.x, cur_pos.z - op.z)
		var d := diff.length()
		var pen := req_d - d
		if pen > 0.02 and pen > best_pen:
			best_pen = pen
			var away := (diff / d) if d > 0.005 else Vector2(1.0, 0.0)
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

	var eff_scale := clampf(speed_scale, 0.0, 1.25)
	var max_spd := (RUN_SPEED_MPS if is_running else WALK_SPEED_MPS) * eff_scale
	var has_input := input_xz.length_squared() > 0.001 and eff_scale > 0.005
	var want_dir := input_xz.normalized() if input_xz.length_squared() > 0.001 else Vector2.ZERO
	if want_dir.length_squared() > 0.001:
		facing_xz = rotate_dir_smooth(facing_xz, want_dir, delta)
	var target_vel := want_dir * max_spd if has_input else Vector2.ZERO
	if has_input:
		current_velocity_xz = current_velocity_xz.move_toward(target_vel, ACCEL_RATE * delta)
	else:
		current_velocity_xz = current_velocity_xz.move_toward(Vector2.ZERO, DECEL_RATE * delta)

	var step_xz := current_velocity_xz * delta
	if step_xz.length_squared() < 0.00000025:
		actor.apply_driven_motion(actor.current_anchor_pos, facing_xz, 0.0, 0.0)
		return {"moved_m": 0.0, "pos": actor.current_anchor_pos, "facing": facing_xz}

	var cur_pos := actor.current_anchor_pos
	var next_pos := _resolve_tile_safe_move(actor, tile_map, cur_pos, step_xz, other_actors)
	var moved_m := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z).length()
	var spd_now := current_velocity_xz.length()
	var run_ratio := (
		clampf(spd_now / maxf(WALK_SPEED_MPS, 0.1), 0.0, 1.0) * 0.48
		if spd_now <= WALK_SPEED_MPS + 0.05
		else lerpf(0.48, 1.0, clampf((spd_now - WALK_SPEED_MPS) / maxf(RUN_SPEED_MPS - WALK_SPEED_MPS, 0.1), 0.0, 1.0))
	)
	var visual_facing := facing_xz
	if moved_m > 0.002:
		var actual_dir := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z) / moved_m
		visual_facing = rotate_dir_smooth(facing_xz, actual_dir, delta * 0.65)
	actor.apply_driven_motion(next_pos, visual_facing, moved_m, run_ratio)
	return {"moved_m": moved_m, "pos": next_pos, "facing": facing_xz}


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
	var eff_scale := clampf(speed_scale, 0.0, 1.25)
	var max_spd := ((RUN_SPEED_MPS * 0.78) if is_running else (WALK_SPEED_MPS * 0.85)) * eff_scale
	var has_input := input_xz.length_squared() > 0.001 and eff_scale > 0.005
	var want_dir := input_xz.normalized() if input_xz.length_squared() > 0.001 else Vector2.ZERO
	if want_dir.length_squared() > 0.001:
		facing_xz = rotate_dir_smooth(facing_xz, want_dir, delta)
	var target_vel := want_dir * max_spd if has_input else Vector2.ZERO
	if has_input:
		current_velocity_xz = current_velocity_xz.move_toward(target_vel, ACCEL_RATE * delta)
	else:
		current_velocity_xz = current_velocity_xz.move_toward(Vector2.ZERO, DECEL_RATE * delta)
	var step_xz := current_velocity_xz * delta
	if step_xz.length_squared() < 0.00000025:
		actor.apply_driven_motion(actor.current_anchor_pos, facing_xz, 0.0, 0.0)
		return {"moved_m": 0.0, "pos": actor.current_anchor_pos, "facing": facing_xz}
	var cur_pos := actor.current_anchor_pos
	var next_pos := cur_pos
	var cur_ok := bool(interior_walk.call("is_point_walkable", cur_pos.x, cur_pos.z, INDOOR_ACTOR_RADIUS_M))
	var cands: Array[Vector2] = [step_xz]
	var full_p := Vector3(cur_pos.x + step_xz.x, 0.0, cur_pos.z + step_xz.y)
	var blk := find_blocking_actor(actor, cur_pos, full_p, other_actors, ACTOR_SEP_INDOOR_M, ACTOR_SEP_INDOOR_SEATED_M)
	if blk != null:
		for sc in build_actor_slide_candidates(step_xz, cur_pos, blk.current_anchor_pos, 1.0):
			cands.append(sc)
	cands.append(Vector2(step_xz.x, 0.0))
	cands.append(Vector2(0.0, step_xz.y))
	cands.append(step_xz.rotated(0.56) * 0.88)
	cands.append(step_xz.rotated(-0.56) * 0.88)
	for cand: Vector2 in cands:
		if cand.length_squared() < 0.0000001:
			continue
		var tx := cur_pos.x + cand.x
		var tz := cur_pos.z + cand.y
		var cand_p := Vector3(tx, 0.0, tz)
		if find_blocking_actor(actor, cur_pos, cand_p, other_actors, ACTOR_SEP_INDOOR_M, ACTOR_SEP_INDOOR_SEATED_M) != null:
			continue
		if bool(interior_walk.call("is_point_walkable", tx, tz, INDOOR_ACTOR_RADIUS_M)):
			next_pos = cand_p
			break
		if not cur_ok and bool(interior_walk.call("is_point_walkable", tx, tz, 0.12)):
			next_pos = cand_p
			break
	var moved_m := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z).length()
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
	var w3d := actor.get_world_3d() if actor.is_inside_tree() else null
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


func _resolve_tile_safe_move(actor: ValleyResidentActor, tile_map: IsleTileMapScript, cur_pos: Vector3, step_xz: Vector2, other_actors: Array = []) -> Vector3:
	# Try full move, then smooth tangential actor-slide, then axis slides, then tangential 3D-overhang fan slides!
	var cur_cell := IsleTileMapScript.world_to_cell(cur_pos.x, cur_pos.z)
	var w3d := actor.get_world_3d() if actor.is_inside_tree() else null
	var cur_solid_ok := _is_solid_clear_at(w3d, cur_pos, maxf(0.20, ACTOR_RADIUS_M - 0.04))
	var cands: Array[Vector2] = [step_xz]
	if not other_actors.is_empty():
		var full_y := tile_map.world_surface_y(cur_pos.x + step_xz.x, cur_pos.z + step_xz.y)
		var blk := find_blocking_actor(actor, cur_pos, Vector3(cur_pos.x + step_xz.x, full_y, cur_pos.z + step_xz.y), other_actors, ACTOR_SEP_OUTDOOR_M, ACTOR_SEP_OUTDOOR_SEATED_M)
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
	for cand_xz: Vector2 in cands:
		if cand_xz.length_squared() < 0.0000001:
			continue
		var test_x: float = cur_pos.x + cand_xz.x
		var test_z: float = cur_pos.z + cand_xz.y
		if not _is_point_walkable_from(tile_map, cur_cell, test_x, test_z):
			continue
		var target_y: float = tile_map.world_surface_y(test_x, test_z)
		var out_p := Vector3(test_x, target_y, test_z)
		if not other_actors.is_empty() and find_blocking_actor(actor, cur_pos, out_p, other_actors, ACTOR_SEP_OUTDOOR_M, ACTOR_SEP_OUTDOOR_SEATED_M) != null:
			continue
		# Strictly honor live 3D static solid colliders (buildings, tents, plaza props, outdoor furniture)
		# without conflating unbaked terrain chunks as obstacles; allow unstuck exit if spawned overlapping!
		if w3d != null:
			var next_solid_ok := _is_solid_clear_at(w3d, out_p, ACTOR_RADIUS_M)
			if not next_solid_ok:
				if cur_solid_ok:
					continue
				if not _is_solid_clear_at(w3d, out_p, ACTOR_RADIUS_M * 0.55):
					pass
		return out_p
	return cur_pos


func _is_point_walkable_from(tile_map: IsleTileMapScript, from_cell: Vector2i, wx: float, wz: float) -> bool:
	var min_x := IsleTileMapScript.ORIGIN_X + 0.4
	var max_x := IsleTileMapScript.ORIGIN_X + float(IsleTileMapScript.WIDTH) * IsleTileMapScript.TILE_SIZE_M - 0.4
	var min_z := IsleTileMapScript.ORIGIN_Z + 0.4
	var max_z := IsleTileMapScript.ORIGIN_Z + float(IsleTileMapScript.HEIGHT) * IsleTileMapScript.TILE_SIZE_M - 0.4
	if wx < min_x or wx > max_x or wz < min_z or wz > max_z:
		return false
	# Check center + actor radius margin against non-walkable tiles, cliffs, AND ramp cheek walls (shared w/ IsleTileNav!)
	var nav_cls = preload("res://scripts/isle/world/isle_tile_nav.gd")
	for off in [Vector2.ZERO, Vector2(ACTOR_RADIUS_M, 0), Vector2(-ACTOR_RADIUS_M, 0), Vector2(0, ACTOR_RADIUS_M), Vector2(0, -ACTOR_RADIUS_M)]:
		var c := IsleTileMapScript.world_to_cell(wx + off.x, wz + off.y)
		if not tile_map.get_walkable_land(c.x, c.y):
			return false
		if c != from_cell:
			var step_v := c - from_cell
			if absi(step_v.x) <= 1 and absi(step_v.y) <= 1 and (step_v.x == 0 or step_v.y == 0):
				if String(nav_cls.can_step_between_cells(tile_map, from_cell, c, false)).is_empty():
					return false
			else:
				# Diagonal corner: both orthogonal intermediate steps must respect cheek walls & cliff steps
				var mid_x := Vector2i(c.x, from_cell.y)
				var mid_z := Vector2i(from_cell.x, c.y)
				var ok_a := tile_map.get_walkable_land(mid_x.x, mid_x.y) and not String(nav_cls.can_step_between_cells(tile_map, from_cell, mid_x, false)).is_empty() and not String(nav_cls.can_step_between_cells(tile_map, mid_x, c, false)).is_empty()
				var ok_b := tile_map.get_walkable_land(mid_z.x, mid_z.y) and not String(nav_cls.can_step_between_cells(tile_map, from_cell, mid_z, false)).is_empty() and not String(nav_cls.can_step_between_cells(tile_map, mid_z, c, false)).is_empty()
				if not ok_a and not ok_b:
					return false
	return true
