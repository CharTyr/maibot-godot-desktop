extends RefCounted
## Short range steering only. No physics pushes or permanent edits to the walk grid.
const GAP := 0.74
const LEVEL := 0.83
const PASS := 1.86
const CROSS := 1.62
const REST := 1.48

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


# The preferred side may lead off a bridge or into a wall. Test the space
# alongside the encounter before picking a side, then stick to that choice.
static func _fits(a: ValleyResidentActor, offset: Vector2) -> bool:
	var p := a.current_anchor_pos + Vector3(offset.x, 0, offset.y)
	var w := a.get_world_3d()
	var h := ValleyPhysicsContract.query_walkable_height(w, p.x, p.z, p.y, 0.65, 0.65, false)
	if not h.valid:
		return false
	p.y = h.y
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


# Probe at the encounter point. On narrow ground reduce clearance before
# trying the other side, so a walker already in a free lane stays there.
static func _lane(a: ValleyResidentActor, rel: Vector2, normal: Vector2, width: float, moving: bool) -> float:
	var share := 0.5 if moving else 1.0
	var tight := minf(width, 1.38 if moving else 0.82)
	for sign_side in [1.0, -1.0]:
		for gap in [width, tight]:
			var offset: Vector2 = rel * share + normal * sign_side * (gap * share + 0.14)
			if _fits(a, offset):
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
		_nearby.append(q)
		var ahead := direction.dot(rel)
		if ahead <= 0.001 or dist < 0.01:
			continue
		var lateral := direction.cross(rel)
		var id := other.get_instance_id()
		var moving := other.state == ValleyResidentActor.State.WALKING
		var other_leg := _xz(other._walk_target - q)
		var other_dir := other_leg.normalized() if moving else Vector2.ZERO
		var alignment := direction.dot(other_dir)
		var target_gap := _xz(a._walk_target - q).length()
		if not moving and last and target_gap < GAP:
			pace = minf(pace, smoothstep(GAP + 0.08, 1.8, dist))
			if dist < GAP + 0.30:
				pace = 0.0
			continue

		# Intersecting routes: the resident already entering goes first.
		# At a tie both actors use the same stable identifier to choose.
		if moving and absf(alignment) < 0.74 and other_dir != Vector2.ZERO:
			var denom := direction.cross(other_dir)
			var mine := rel.cross(other_dir) / denom
			var theirs := rel.cross(direction) / denom
			if mine > 0.0 and mine < remaining + 0.15 and theirs > -0.95 and theirs < other_leg.length() + 0.15:
				var eta := mine / a._walk_speed
				var other_eta := theirs / other._walk_speed
				var later := eta - other_eta
				var tie := a.char_id > other.char_id or (a.char_id == other.char_id and a.get_instance_id() > id)
				if _yield_to == id or (later > -0.10 and (later > 0.10 or tie) and later < CROSS / other._walk_speed + 0.12):
					yielding = id
					var space := maxf(0.0, mine - CROSS)
					var needed := maxf(0.06, (theirs + 0.8) / other._walk_speed)
					pace = minf(pace, clampf(space / (a._walk_speed * needed), 0.0, 1.0))
					if space < 0.14:
						pace = 0.0
			continue
		if moving and alignment >= 0.74:
			if absf(lateral) < 0.86:
				var lead := other._travel_speed * other._passing.speed_scale / a._walk_speed
				pace = minf(pace, clampf(lead + (ahead - 1.40) / 1.25, 0.0, 1.0))
			continue

		var width := PASS if moving else minf(REST, maxf(GAP, target_gap - 0.04))
		if absf(lateral) >= width or dist >= nearest:
			continue
		var look := clampf((a._walk_speed + other._walk_speed) * 1.05, 3.5, 6.8) if moving else 3.4
		if dist > look or (not moving and ahead > remaining):
			continue
		var side := _side if _side_peer == id else (1.0 if absf(lateral) < 0.12 else -signf(lateral))
		if _side_peer == id:
			width = minf(width, _width)
		else:
			var lane := _lane(a, rel, Vector2(-direction.y, direction.x) * side, width, moving)
			if lane == 0.0:
				if dist < 1.1 and absf(lateral) < GAP:
					pace = 0.0
				continue
			side *= signf(lane)
			width = absf(lane)
		# Steer along the tangent of the passing circle, then ease back.
		var turn := direction.angle_to(rel) + side * asin(minf(width / dist, 1.0))
		if turn * side <= 0.0:
			continue
		bend = clampf(turn, -1.38, 1.38)
		nearest = dist
		_side = side
		_width = width
		passing = id
	_yield_to = yielding
	_side_peer = passing
	_bend = move_toward(_bend, bend, delta * 4.7)
	speed_scale = move_toward(speed_scale, pace, delta * (4.0 if pace > speed_scale else 6.0))
	return direction.rotated(_bend)


# Recheck the actual physics result, including slides along furniture.
func blocks_step(start: Vector3, end: Vector3) -> bool:
	var step := _xz(end - start)
	if step.is_zero_approx():
		return false
	for q in _nearby:
		var r := _xz(q - start)
		var t := clampf(r.dot(step) / step.length_squared(), 0.0, 1.0)
		if t > 0.0 and (r - step * t).length_squared() < GAP * GAP:
			return true
	return false
