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
const ACTOR_RADIUS_M: float = 0.28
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
	for cand_v in [step_xz, Vector2(step_xz.x, 0.0), Vector2(0.0, step_xz.y)]:
		var cand: Vector2 = cand_v as Vector2
		if cand.length_squared() < 0.0000001:
			continue
		var tx := cur_pos.x + cand.x
		var tz := cur_pos.z + cand.y
		if bool(interior_walk.call("is_point_walkable", tx, tz, 0.24)):
			next_pos = Vector3(tx, 0.0, tz)
			break
	var moved_m := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z).length()
	var run_ratio := clampf(current_velocity_xz.length() / maxf(WALK_SPEED_MPS * 0.85, 0.1), 0.0, 1.0)
	actor.apply_driven_motion(next_pos, facing_xz, moved_m, run_ratio)
	return {"moved_m": moved_m, "pos": next_pos, "facing": facing_xz}


func _resolve_tile_safe_move(actor: ValleyResidentActor, tile_map: IsleTileMapScript, cur_pos: Vector3, step_xz: Vector2) -> Vector3:
	# Try full move, then slide along X, then slide along Z so shore/cliff/tree contact feels buttery smooth
	var cur_cell := IsleTileMapScript.world_to_cell(cur_pos.x, cur_pos.z)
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
		# Also honor live 3D static solid colliders when inside the tree
		var w3d := actor.get_world_3d() if actor.is_inside_tree() else null
		if w3d != null:
			var sw: Dictionary = ValleyPhysicsContract.sweep_actor_step_move(
				w3d, cur_pos, cand_xz,
				ACTOR_RADIUS_M, ACTOR_HEIGHT_M,
				ValleyNavGraph3D.MAX_STEP_CLIMB_M, ValleyNavGraph3D.MAX_STEP_DROP_M, target_y
			)
			var sw_p: Vector3 = sw.get("pos", out_p) as Vector3
			if _is_point_walkable_from(tile_map, cur_cell, sw_p.x, sw_p.z):
				sw_p.y = tile_map.world_surface_y(sw_p.x, sw_p.z)
				return sw_p
		return out_p
	return cur_pos


func _is_point_walkable_from(tile_map: IsleTileMapScript, from_cell: Vector2i, wx: float, wz: float) -> bool:
	var min_x := IsleTileMapScript.ORIGIN_X + 0.4
	var max_x := IsleTileMapScript.ORIGIN_X + float(IsleTileMapScript.WIDTH) * IsleTileMapScript.TILE_SIZE_M - 0.4
	var min_z := IsleTileMapScript.ORIGIN_Z + 0.4
	var max_z := IsleTileMapScript.ORIGIN_Z + float(IsleTileMapScript.HEIGHT) * IsleTileMapScript.TILE_SIZE_M - 0.4
	if wx < min_x or wx > max_x or wz < min_z or wz > max_z:
		return false
	# Check center + actor radius margin against non-walkable tiles and cliff drops
	for off in [Vector2.ZERO, Vector2(ACTOR_RADIUS_M, 0), Vector2(-ACTOR_RADIUS_M, 0), Vector2(0, ACTOR_RADIUS_M), Vector2(0, -ACTOR_RADIUS_M)]:
		var c := IsleTileMapScript.world_to_cell(wx + off.x, wz + off.y)
		if not tile_map.get_walkable_land(c.x, c.y):
			return false
		var h0 := tile_map.get_height(from_cell.x, from_cell.y)
		var h1 := tile_map.get_height(c.x, c.y)
		var dh := absi(h1 - h0)
		if dh > 1:
			return false
		if dh == 1 and not ((h0 == 0 and h1 == 1) or (h0 == 1 and h1 == 0)):
			if tile_map.get_ramp_at(from_cell.x, from_cell.y).is_empty() and tile_map.get_ramp_at(c.x, c.y).is_empty():
				return false
	return true
