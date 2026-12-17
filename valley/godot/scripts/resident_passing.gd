extends RefCounted
## Short range steering only. No physics pushes or permanent edits to the walk grid.
const GAP := 0.74
const LEVEL := 0.83
const PASS := 1.86
const CROSS := 1.62
const REST := 1.48
const MIN_LATERAL_CLEAR_M := 0.22

var speed_scale := 1.0
var waiting := 0.0
var _bend := 0.0
var _yield_to := 0
var _side_peer := 0
var _side := 0.0
var _width := 0.0
var _nearby: Array[Vector3] = []


func reset() -> void:
	speed_scale = 1.0
	waiting = 0.0
	_bend = 0.0
	_yield_to = 0
	_side_peer = 0
	_nearby.clear()


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


static func _foot(other: ValleyResidentActor) -> Vector3:
	var p := other.position
	if other.is_seated_or_seating() and is_instance_valid(other.occupied_seat_node):
		p.y = other.occupied_seat_node.global_position.y
	return p


static func _has_higher_priority(a: ValleyResidentActor, other: ValleyResidentActor) -> bool:
	return a.char_id < other.char_id or (a.char_id == other.char_id and a.get_instance_id() < other.get_instance_id())


static func _collect_collision_rids(n: Node, out_rids: Array[RID]) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n is CollisionObject3D:
		out_rids.append((n as CollisionObject3D).get_rid())
	for ch in n.get_children():
		_collect_collision_rids(ch, out_rids)


static func _raycast_lateral_wall_dist(w: World3D, origin_torso: Vector3, lat_dir: Vector2, max_dist: float, exclude_rids: Array[RID] = []) -> float:
	if w == null or max_dist <= 0.001 or lat_dir.length_squared() < 0.0001:
		return max_dist
	var dn := lat_dir.normalized()
	var to_p := origin_torso + Vector3(dn.x, 0.0, dn.y) * max_dist
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin_torso,
		to_p,
		ValleyPhysicsContract.LAYER_WORLD_SOLID
	)
	q.hit_from_inside = false
	if not exclude_rids.is_empty():
		q.exclude = exclude_rids
	var hit: Dictionary = w.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return max_dist
	var hp: Vector3 = hit.get("position", to_p)
	return Vector2(hp.x - origin_torso.x, hp.z - origin_torso.z).length()


# Test ground support, capsule clearance, and LAYER_WORLD_SOLID lateral LOS from the encounter axis.
static func _fits_from_axis(a: ValleyResidentActor, enc_base: Vector3, lat_vec: Vector2, exclude_rids: Array[RID] = []) -> bool:
	var p := Vector3(enc_base.x + lat_vec.x, enc_base.y, enc_base.z + lat_vec.y)
	var w := a.get_world_3d()
	if w == null:
		return false
	var h := ValleyPhysicsContract.query_walkable_height(w, p.x, p.z, enc_base.y, 0.65, 0.65, false)
	if not h.valid:
		return false
	p.y = h.y
	var torso_y: float = maxf(enc_base.y, p.y) + 0.5
	var lat_len: float = lat_vec.length()
	if lat_len > 0.01:
		var clear_d: float = _raycast_lateral_wall_dist(w, Vector3(enc_base.x, torso_y, enc_base.z), lat_vec, lat_len + 0.24, exclude_rids)
		if clear_d < lat_len + 0.22:
			return false
	return ValleyPhysicsContract._is_capsule_free_at(w.direct_space_state, p, 0.25, 1.76)


static func _fits_step_back(a: ValleyResidentActor, back_vec: Vector2) -> bool:
	var base := a.current_anchor_pos
	var p := base + Vector3(back_vec.x, 0.0, back_vec.y)
	var w := a.get_world_3d()
	if w == null:
		return false
	var h := ValleyPhysicsContract.query_walkable_height(w, p.x, p.z, base.y, 0.45, 0.45, false)
	if not h.valid:
		return false
	p.y = h.y
	var torso_y: float = maxf(base.y, p.y) + 0.5
	var len_b: float = back_vec.length()
	if _raycast_lateral_wall_dist(w, Vector3(base.x, torso_y, base.z), back_vec, len_b + 0.25) < len_b + 0.22:
		return false
	return ValleyPhysicsContract._is_capsule_free_at(w.direct_space_state, p, 0.25, 1.76)


# Only relax an intermediate corner on the same floor. Keep the actual
# destination and the normal collision sweep on the next segment.
static func crowded_corner(a: ValleyResidentActor) -> bool:
	for node in a.get_parent().get_children():
		if node == a or not node is ValleyResidentActor or node.is_queued_for_deletion():
			continue
		var offset := _foot(node) - a._walk_target
		if absf(offset.y) <= LEVEL and _xz(offset).length() < GAP:
			return true
	return false


# Probe at the encounter point, clamping lateral offset before any wall or archway pier.
# Returns 0.0 when lateral clearance is < 0.22m on both sides (narrow bridge / choke).
static func _lane(a: ValleyResidentActor, other: ValleyResidentActor, other_y: float, rel: Vector2, normal: Vector2, width: float, moving: bool) -> float:
	var share := 0.5 if moving else 1.0
	var tight := minf(width, 1.38 if moving else 0.82)
	var base := a.current_anchor_pos
	var enc_base := Vector3(base.x + rel.x * share, lerpf(base.y, other_y, share), base.z + rel.y * share)
	var w := a.get_world_3d()
	var excl: Array[RID] = []
	if other != null and other.is_seated_or_seating() and is_instance_valid(other.occupied_seat_node):
		_collect_collision_rids(other.occupied_seat_node, excl)
	for sign_side in [1.0, -1.0]:
		var lat_dir: Vector2 = (normal * sign_side).normalized()
		var max_want: float = width * share + 0.14
		var wall_d: float = _raycast_lateral_wall_dist(w, enc_base + Vector3.UP * 0.5, lat_dir, max_want + 0.26, excl)
		var max_safe_lat: float = clampf(wall_d - 0.26, 0.0, max_want)
		if max_safe_lat < MIN_LATERAL_CLEAR_M:
			continue
		var candidates: Array[float] = [width, tight]
		var clamped_gap: float = (max_safe_lat - 0.14) / maxf(share, 0.5)
		if clamped_gap >= 0.36 and clamped_gap < tight:
			candidates.append(clamped_gap)
		for gap in candidates:
			var lat_mag: float = gap * share + 0.14
			if lat_mag > max_safe_lat + 0.01 or lat_mag < MIN_LATERAL_CLEAR_M:
				continue
			if _fits_from_axis(a, enc_base, lat_dir * lat_mag, excl):
				return gap * sign_side
	return 0.0


func guide(a: ValleyResidentActor, direction: Vector2, remaining: float, last: bool, delta: float) -> Vector2:
	_nearby.clear()
	var p := a.current_anchor_pos
	var pace := 1.0
	var bend := 0.0
	var nearest := INF
	var yielding := 0
	var passing := 0
	var step_back_active := false
	for node in a.get_parent().get_children():
		if node == a or not node is ValleyResidentActor or node.is_queued_for_deletion():
			continue
		var other := node as ValleyResidentActor
		var q := _foot(other)
		if absf(q.y - p.y) > LEVEL:
			continue
		var rel := _xz(q - p)
		var dist := rel.length()
		if dist > 7.0:
			continue
		var id := other.get_instance_id()
		var a_prio: bool = _has_higher_priority(a, other)
		var other_yielding_to_me: bool = (other._passing._yield_to == a.get_instance_id())
		var keep_in_nearby := true

		var ahead := direction.dot(rel)
		if ahead <= 0.001 or dist < 0.01:
			_nearby.append(q)
			continue
		var lateral := direction.cross(rel)
		var moving := other.state == ValleyResidentActor.State.WALKING
		var other_leg := _xz(other._walk_target - q)
		var other_dir := other_leg.normalized() if (moving and other_leg.length_squared() > 0.0001) else Vector2.ZERO
		var alignment := direction.dot(other_dir)
		var target_gap := _xz(a._walk_target - q).length()
		if not moving and last and target_gap < GAP and not other_yielding_to_me:
			_nearby.append(q)
			pace = minf(pace, smoothstep(GAP + 0.08, 1.8, dist))
			if dist < GAP + 0.30:
				pace = 0.0
			continue

		# Intersecting routes: the resident already entering goes first.
		# At a tie both actors use the same stable identifier to choose.
		if moving and absf(alignment) < 0.74 and other_dir != Vector2.ZERO:
			_nearby.append(q)
			var denom := direction.cross(other_dir)
			if absf(denom) > 0.001:
				var mine := rel.cross(other_dir) / denom
				var theirs := rel.cross(direction) / denom
				if mine > 0.0 and mine < remaining + 0.15 and theirs > -0.95 and theirs < other_leg.length() + 0.15:
					var eta := mine / a._walk_speed
					var other_eta := theirs / other._walk_speed
					var later := eta - other_eta
					var tie := not a_prio
					if _yield_to == id or (later > -0.10 and (later > 0.10 or tie) and later < CROSS / other._walk_speed + 0.12):
						yielding = id
						var space := maxf(0.0, mine - CROSS)
						var needed := maxf(0.06, (theirs + 0.8) / other._walk_speed)
						pace = minf(pace, clampf(space / (a._walk_speed * needed), 0.0, 1.0))
						if space < 0.14:
							pace = 0.0
			continue
		if moving and alignment >= 0.74:
			_nearby.append(q)
			if absf(lateral) < 0.86:
				var lead := other._travel_speed * other._passing.speed_scale / a._walk_speed
				pace = minf(pace, clampf(lead + (ahead - 1.40) / 1.25, 0.0, 1.0))
			continue

		var width := PASS if moving else minf(REST, maxf(GAP, target_gap - 0.04))
		if absf(lateral) >= width or dist >= nearest:
			_nearby.append(q)
			continue
		var look := clampf((a._walk_speed + other._walk_speed) * 1.05, 3.5, 6.8) if moving else 3.4
		if dist > look or (not moving and ahead > remaining and not other_yielding_to_me):
			_nearby.append(q)
			continue

		var ego_n := Vector2(-direction.y, direction.x)
		var side: float = _side
		if _side_peer != id:
			if moving and alignment <= -0.20 and absf(lateral) < 0.42:
				# Canonical world XZ normal ensures head-on walkers always pick opposite world sides.
				var canon_seg: Vector2 = rel if a_prio else -rel
				var canon_world_n: Vector2 = Vector2(-canon_seg.y, canon_seg.x).normalized()
				var my_world_side: Vector2 = canon_world_n if a_prio else -canon_world_n
				side = 1.0 if ego_n.dot(my_world_side) >= 0.0 else -1.0
			else:
				side = 1.0 if absf(lateral) < 0.12 else -signf(lateral)

		if _side_peer == id:
			width = minf(width, _width)
		else:
			var lane := _lane(a, other, q.y, rel, ego_n * side, width, moving)
			if lane == 0.0:
				# Narrow bridge / corridor (< 0.22m lateral clearance on both sides):
				# Higher-priority resident passes straight through while lower-priority resident yields/steps back.
				if (moving and alignment <= -0.15) or other_yielding_to_me or _yield_to == id:
					if a_prio:
						keep_in_nearby = false
						pace = minf(pace, 0.94)
					else:
						yielding = id
						if dist < 2.25 and absf(lateral) < GAP + 0.20:
							if dist < 0.80 and _fits_step_back(a, -direction * 0.36):
								step_back_active = true
								pace = minf(pace, 0.45)
							else:
								pace = 0.0
				elif dist < 1.1 and absf(lateral) < GAP:
					pace = 0.0
				if keep_in_nearby:
					_nearby.append(q)
				continue
			side *= signf(lane)
			width = absf(lane)

		if keep_in_nearby:
			_nearby.append(q)
		# Steer along the tangent of the passing circle, then ease back.
		var turn := direction.angle_to(rel) + side * asin(minf(width / dist, 1.0))
		if turn * side <= 0.0:
			continue
		bend = clampf(turn, -1.38, 1.38)
		nearest = dist
		_side = side
		_width = width
		passing = id

	# Clamp immediate lateral sidestep bend before any adjacent wall or archway pier at actor's torso height (pos + UP * 0.5).
	if absf(bend) > 0.02:
		var ego_lat := Vector2(-direction.y, direction.x) * signf(bend)
		var wall_clear: float = _raycast_lateral_wall_dist(a.get_world_3d(), p + Vector3.UP * 0.5, ego_lat, 0.85)
		var usable_now: float = maxf(0.0, wall_clear - 0.26)
		if usable_now < 0.55:
			var max_ang: float = asin(clampf(usable_now / 0.55, 0.0, 1.0)) * 1.15
			bend = clampf(bend, -max_ang, max_ang)

	_yield_to = yielding
	_side_peer = passing
	if step_back_active:
		_bend = 0.0
		speed_scale = move_toward(speed_scale, pace, delta * 6.0)
		return -direction

	_bend = move_toward(_bend, bend, delta * 4.7)
	speed_scale = move_toward(speed_scale, pace, delta * (4.0 if pace > speed_scale else 6.0))
	return direction.rotated(_bend)


# Recheck the actual physics result, including slides along furniture.
func blocks_step(start: Vector3, end: Vector3) -> bool:
	var step := _xz(end - start)
	if step.is_zero_approx():
		return false
	var eff_gap: float = minf(GAP, maxf(0.36, _width - 0.04)) if _side_peer != 0 else GAP
	var eff_g2: float = eff_gap * eff_gap
	for q in _nearby:
		var r := _xz(q - start)
		var t := clampf(r.dot(step) / step.length_squared(), 0.0, 1.0)
		if t > 0.0 and (r - step * t).length_squared() < eff_g2:
			return true
	return false
