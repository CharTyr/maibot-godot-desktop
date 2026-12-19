extends RefCounted
class_name IsleMotor
## Direct kinematic player avatar motor for MaiValley ACNH baseline.
## Moves at ACNH walk (4.4 m/s) / sprint (7.4 m/s) speeds, respects cliff drops,
## river/sea edges, bridges, ramps, blocking placements, and ValleyPhysicsContract wall slide.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

const WALK_SPEED_MPS: float = 3.2
const RUN_SPEED_MPS: float = 5.4
const ACCEL_RATE: float = 28.0
const DECEL_RATE: float = 34.0
const ACTOR_RADIUS_M: float = 0.40
const INDOOR_ACTOR_RADIUS_M: float = 0.24
const ACTOR_HEIGHT_M: float = 1.76

var current_velocity_xz: Vector2 = Vector2.ZERO
var facing_xz: Vector2 = Vector2(0.0, 1.0)


func reset() -> void:
	current_velocity_xz = Vector2.ZERO


func step(actor: ValleyResidentActor, tile_map: IsleTileMapScript, input_xz: Vector2, is_running: bool, delta: float) -> Dictionary:
	if actor == null or tile_map == null or delta <= 0.0:
		return {"moved_m": 0.0, "pos": Vector3.ZERO, "facing": facing_xz}

	var max_spd := RUN_SPEED_MPS if is_running else WALK_SPEED_MPS
	var target_vel := input_xz.normalized() * max_spd if input_xz.length_squared() > 0.001 else Vector2.ZERO
	if target_vel.length_squared() > 0.001:
		facing_xz = input_xz.normalized()
		current_velocity_xz = current_velocity_xz.move_toward(target_vel, ACCEL_RATE * delta)
	else:
		current_velocity_xz = current_velocity_xz.move_toward(Vector2.ZERO, DECEL_RATE * delta)

	var step_xz := current_velocity_xz * delta
	if step_xz.length_squared() < 0.00000025:
		actor.apply_driven_motion(actor.current_anchor_pos, facing_xz, 0.0, 0.0)
		return {"moved_m": 0.0, "pos": actor.current_anchor_pos, "facing": facing_xz}

	var cur_pos := actor.current_anchor_pos
	var next_pos := _resolve_tile_safe_move(actor, tile_map, cur_pos, step_xz)
	var moved_m := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z).length()
	var run_ratio := clampf(current_velocity_xz.length() / WALK_SPEED_MPS, 0.0, 1.0)
	actor.apply_driven_motion(next_pos, facing_xz, moved_m, run_ratio)
	return {"moved_m": moved_m, "pos": next_pos, "facing": facing_xz}


func step_interior(actor: ValleyResidentActor, interior_walk: Variant, input_xz: Vector2, is_running: bool, delta: float) -> Dictionary:
	## Deterministic indoor kinematic movement along IsleInteriorWalk (0.5m cell grid, smooth wall slide).
	if actor == null or interior_walk == null or delta <= 0.0:
		return {"moved_m": 0.0, "pos": Vector3.ZERO, "facing": facing_xz}
	var max_spd := (RUN_SPEED_MPS * 0.78) if is_running else (WALK_SPEED_MPS * 0.85)
	var target_vel := input_xz.normalized() * max_spd if input_xz.length_squared() > 0.001 else Vector2.ZERO
	if target_vel.length_squared() > 0.001:
		facing_xz = input_xz.normalized()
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
	for cand_v in [step_xz, Vector2(step_xz.x, 0.0), Vector2(0.0, step_xz.y)]:
		var cand: Vector2 = cand_v as Vector2
		if cand.length_squared() < 0.0000001:
			continue
		var tx := cur_pos.x + cand.x
		var tz := cur_pos.z + cand.y
		if bool(interior_walk.call("is_point_walkable", tx, tz, INDOOR_ACTOR_RADIUS_M)):
			next_pos = Vector3(tx, 0.0, tz)
			break
		if not cur_ok and bool(interior_walk.call("is_point_walkable", tx, tz, 0.12)):
			next_pos = Vector3(tx, 0.0, tz)
			break
	var moved_m := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z).length()
	var run_ratio := clampf(current_velocity_xz.length() / maxf(WALK_SPEED_MPS * 0.85, 0.1), 0.0, 1.0)
	actor.apply_driven_motion(next_pos, facing_xz, moved_m, run_ratio)
	return {"moved_m": moved_m, "pos": next_pos, "facing": facing_xz}


func _is_solid_clear_at(w3d: World3D, foot_pos: Vector3, radius_m: float) -> bool:
	if w3d == null or w3d.direct_space_state == null:
		return true
	return ValleyPhysicsContract._is_capsule_free_at(w3d.direct_space_state, foot_pos, radius_m, ACTOR_HEIGHT_M)


func _resolve_tile_safe_move(actor: ValleyResidentActor, tile_map: IsleTileMapScript, cur_pos: Vector3, step_xz: Vector2) -> Vector3:
	# Try full move, then slide along X, then slide along Z so building/furniture/shore/cliff contact feels buttery smooth
	var cur_cell := IsleTileMapScript.world_to_cell(cur_pos.x, cur_pos.z)
	var w3d := actor.get_world_3d() if actor.is_inside_tree() else null
	var cur_solid_ok := _is_solid_clear_at(w3d, cur_pos, maxf(0.20, ACTOR_RADIUS_M - 0.04))
	for cand_v in [step_xz, Vector2(step_xz.x, 0.0), Vector2(0.0, step_xz.y)]:
		var cand_xz: Vector2 = cand_v as Vector2
		if cand_xz.length_squared() < 0.0000001:
			continue
		var test_x: float = cur_pos.x + cand_xz.x
		var test_z: float = cur_pos.z + cand_xz.y
		if not _is_point_walkable_from(tile_map, cur_cell, test_x, test_z):
			continue
		var target_y: float = tile_map.world_surface_y(test_x, test_z)
		var out_p := Vector3(test_x, target_y, test_z)
		# Strictly honor live 3D static solid colliders (buildings, tents, plaza props, outdoor furniture)
		# without conflating unbaked terrain chunks as obstacles; allow unstuck exit if spawned overlapping!
		if w3d != null:
			var next_solid_ok := _is_solid_clear_at(w3d, out_p, ACTOR_RADIUS_M)
			if not next_solid_ok:
				if cur_solid_ok:
					continue
				if not _is_solid_clear_at(w3d, out_p, ACTOR_RADIUS_M * 0.55):
					# If still deep inside solid from legacy save, allow stepping away onto walkable tile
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
