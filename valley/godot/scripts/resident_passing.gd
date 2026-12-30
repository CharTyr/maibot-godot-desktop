extends RefCounted
## Short range steering & Nintendo-style reciprocal passing etiquette.
## Preserves 100% of State.WALKING `guide()` / `blocks_step()` AND provides `guide_isle_driven()`
## for State.DRIVEN actors in Mai Valley Isle (canonical right-hand passing + narrow bridge step-aside & gaze!).
const GAP := 0.74
const LEVEL := 0.83
const PASS := 1.86
const CROSS := 1.62
const REST := 1.48
const MIN_LATERAL_CLEAR_M := 0.22

var speed_scale: float = 1.0
var waiting: float = 0.0
var _bend: float = 0.0
var _yield_to: int = 0
var _side_peer: int = 0
var _side: float = 0.0
var _width: float = 0.0
var _nearby: Array[Vector3] = []
var _lane_fail_until_ms: Dictionary = {}
var _isle_choke_wait_s: float = 0.0
var _isle_choke_bypass_s: float = 0.0
var _isle_bend: float = 0.0


func reset() -> void:
	speed_scale = 1.0
	waiting = 0.0
	_bend = 0.0
	_yield_to = 0
	_side_peer = 0
	_nearby.clear()
	_lane_fail_until_ms.clear()
	_isle_choke_wait_s = 0.0
	_isle_choke_bypass_s = 0.0
	_isle_bend = 0.0


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


static func _foot(other) -> Vector3:
	var p = other.position
	if other.is_seated_or_seating() and is_instance_valid(other.occupied_seat_node):
		p.y = other.occupied_seat_node.global_position.y
	return p


static func _has_higher_priority(a, other) -> bool:
	var uid_a := String(a.get_meta("actor_uid", ""))
	var uid_b := String(other.get_meta("actor_uid", ""))
	if not uid_a.is_empty() and not uid_b.is_empty() and uid_a != uid_b:
		return uid_a < uid_b
	if a.char_id != other.char_id:
		return a.char_id < other.char_id
	return a.get_instance_id() < other.get_instance_id()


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
	var dn = lat_dir.normalized()
	var to_p = origin_torso + Vector3(dn.x, 0.0, dn.y) * max_dist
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
static func _fits_from_axis(a, enc_base: Vector3, lat_vec: Vector2, exclude_rids: Array[RID] = []) -> bool:
	var p = Vector3(enc_base.x + lat_vec.x, enc_base.y, enc_base.z + lat_vec.y)
	var w = a.get_world_3d()
	if w == null:
		return false
	var h = ValleyPhysicsContract.query_walkable_height(w, p.x, p.z, enc_base.y, 0.65, 0.65, false)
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


static func _fits_step_back(a, back_vec: Vector2) -> bool:
	var base = a.current_anchor_pos
	var p = base + Vector3(back_vec.x, 0.0, back_vec.y)
	var w = a.get_world_3d()
	if w == null:
		return false
	var h = ValleyPhysicsContract.query_walkable_height(w, p.x, p.z, base.y, 0.45, 0.45, false)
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
static func crowded_corner(a) -> bool:
	if a == null or not is_instance_valid(a):
		return false
	var par: Node = a.get_parent()
	if par == null:
		return false
	for node in par.get_children():
		if node == a or not node.has_method("is_seated_or_seating") or node.is_queued_for_deletion():
			continue
		var offset = _foot(node) - a._walk_target
		if absf(offset.y) <= LEVEL and _xz(offset).length() < GAP:
			return true
	return false


# Probe at the encounter point, clamping lateral offset before any wall or archway pier.
# Returns 0.0 when lateral clearance is < 0.22m on both sides (narrow bridge / choke).
static func _lane(a, other, other_y: float, rel: Vector2, normal: Vector2, width: float, moving: bool) -> float:
	var share = 0.5 if moving else 1.0
	var tight = minf(width, 1.38 if moving else 0.82)
	var base = a.current_anchor_pos
	var enc_base = Vector3(base.x + rel.x * share, lerpf(base.y, other_y, share), base.z + rel.y * share)
	var w = a.get_world_3d()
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


func guide(a, direction: Vector2, remaining: float, last: bool, delta: float) -> Vector2:
	_nearby.clear()
	var par: Node = a.get_parent() if (a != null and is_instance_valid(a)) else null
	if par == null:
		speed_scale = move_toward(speed_scale, 1.0, delta * 4.0)
		_bend = move_toward(_bend, 0.0, delta * 4.7)
		return direction.rotated(_bend)
	var p = a.current_anchor_pos
	var pace = 1.0
	var bend = 0.0
	var nearest = INF
	var yielding = 0
	var passing = 0
	var step_back_active = false
	var now_ms: int = Time.get_ticks_msec()
	for node in par.get_children():
		if node == a or not node.has_method("is_seated_or_seating") or node.is_queued_for_deletion():
			continue
		var other = node
		var q = _foot(other)
		if absf(q.y - p.y) > LEVEL:
			continue
		var rel = _xz(q - p)
		var dist = rel.length()
		if dist > 7.0:
			continue
		var id = other.get_instance_id()
		var a_prio: bool = _has_higher_priority(a, other)
		var other_yielding_to_me: bool = (other._passing._yield_to == a.get_instance_id())
		var keep_in_nearby = true

		var ahead = direction.dot(rel)
		if ahead <= 0.001 or dist < 0.01:
			_nearby.append(q)
			continue
		var lateral = direction.cross(rel)
		var other_state := int(other.state)
		var moving := (other_state == 4) or (other_state == 5 and bool(other.get("_driven_moving")))
		var other_leg := Vector2.ZERO
		var other_dir := Vector2.ZERO
		if other_state == 4:
			other_leg = _xz(other._walk_target - q)
			if other_leg.length_squared() > 0.0001:
				other_dir = other_leg.normalized()
		elif moving:
			var wf: Vector2 = other.get("_world_facing_xz") as Vector2
			if wf.length_squared() > 0.0001:
				other_dir = wf.normalized()
				other_leg = other_dir * 2.0
		var alignment = direction.dot(other_dir)
		var target_gap = _xz(a._walk_target - q).length()
		if not moving and last and target_gap < GAP and not other_yielding_to_me:
			_nearby.append(q)
			pace = minf(pace, smoothstep(GAP + 0.08, 1.8, dist))
			if dist < GAP + 0.30:
				pace = 0.0
			continue

		if moving and absf(alignment) < 0.74 and other_dir != Vector2.ZERO:
			_nearby.append(q)
			var denom = direction.cross(other_dir)
			if absf(denom) > 0.001:
				var mine = rel.cross(other_dir) / denom
				var theirs = rel.cross(direction) / denom
				if mine > 0.0 and mine < remaining + 0.15 and theirs > -0.95 and theirs < other_leg.length() + 0.15:
					var eta = mine / a._walk_speed
					var other_eta = theirs / other._walk_speed
					var later = eta - other_eta
					var tie = not a_prio
					if _yield_to == id or (later > -0.10 and (later > 0.10 or tie) and later < CROSS / other._walk_speed + 0.12):
						yielding = id
						var space = maxf(0.0, mine - CROSS)
						var needed = maxf(0.06, (theirs + 0.8) / other._walk_speed)
						pace = minf(pace, clampf(space / (a._walk_speed * needed), 0.0, 1.0))
						if space < 0.14:
							pace = 0.0
			continue
		if moving and alignment >= 0.74:
			_nearby.append(q)
			if absf(lateral) < 0.86:
				var lead = other._travel_speed * other._passing.speed_scale / a._walk_speed
				pace = minf(pace, clampf(lead + (ahead - 1.40) / 1.25, 0.0, 1.0))
			continue

		var width = PASS if moving else minf(REST, maxf(GAP, target_gap - 0.04))
		if absf(lateral) >= width or dist >= nearest:
			_nearby.append(q)
			continue
		var look = clampf((a._walk_speed + other._walk_speed) * 1.05, 3.5, 6.8) if moving else 3.4
		if dist > look or (not moving and ahead > remaining and not other_yielding_to_me):
			_nearby.append(q)
			continue

		var ego_n = Vector2(-direction.y, direction.x)
		var side: float = _side
		if _side_peer != id:
			if moving and alignment <= -0.20 and absf(lateral) < 0.42:
				var canon_seg: Vector2 = rel if a_prio else -rel
				var canon_world_n: Vector2 = Vector2(-canon_seg.y, canon_seg.x).normalized()
				var my_world_side: Vector2 = canon_world_n if a_prio else -canon_world_n
				side = 1.0 if ego_n.dot(my_world_side) >= 0.0 else -1.0
			else:
				side = 1.0 if absf(lateral) < 0.12 else -signf(lateral)

		if _side_peer == id:
			width = minf(width, _width)
		else:
			var lane: float = 0.0
			if int(_lane_fail_until_ms.get(id, 0)) > now_ms:
				lane = 0.0
			else:
				lane = _lane(a, other, q.y, rel, ego_n * side, width, moving)
				if lane == 0.0:
					_lane_fail_until_ms[id] = now_ms + 150
				else:
					_lane_fail_until_ms.erase(id)
			if lane == 0.0:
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
		var turn = direction.angle_to(rel) + side * asin(minf(width / dist, 1.0))
		if turn * side <= 0.0:
			continue
		bend = clampf(turn, -1.38, 1.38)
		nearest = dist
		_side = side
		_width = width
		passing = id

	if absf(bend) > 0.02:
		var ego_lat = Vector2(-direction.y, direction.x) * signf(bend)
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


func blocks_step(start: Vector3, end: Vector3) -> bool:
	var step = _xz(end - start)
	if step.is_zero_approx():
		return false
	var eff_gap: float = minf(GAP, maxf(0.36, _width - 0.04)) if _side_peer != 0 else GAP
	var eff_g2: float = eff_gap * eff_gap
	for q in _nearby:
		var r = _xz(q - start)
		var t = clampf(r.dot(step) / step.length_squared(), 0.0, 1.0)
		if t > 0.0 and (r - step * t).length_squared() < eff_g2:
			return true
	return false


# === Nintendo Isle State.DRIVEN Reciprocal Passing & Narrow-Bridge Etiquette ===

static func _isle_world_to_cell(tile_map: Variant, wx: float, wz: float) -> Vector2i:
	if tile_map != null and tile_map.has_method("world_to_cell"):
		return tile_map.call("world_to_cell", wx, wz)
	var cx := clampi(int(floorf((wx + 112.0) * 0.5)), 0, 111)
	var cz := clampi(int(floorf((wz + 96.0) * 0.5)), 0, 95)
	return Vector2i(cx, cz)


static func _is_isle_point_walkable(tile_map: Variant, interior_walk: Variant, ref_y: float, wx: float, wz: float) -> bool:
	if interior_walk != null:
		return bool(interior_walk.call("is_point_walkable", wx, wz, 0.24))
	if tile_map == null:
		return true
	for off in [Vector2.ZERO, Vector2(0.38, 0.0), Vector2(-0.38, 0.0), Vector2(0.0, 0.38), Vector2(0.0, -0.38)]:
		var c := _isle_world_to_cell(tile_map, wx + off.x, wz + off.y)
		if not bool(tile_map.call("get_walkable_land", c.x, c.y)):
			return false
		var sy := float(tile_map.call("world_surface_y", wx + off.x, wz + off.y))
		if absf(sy - ref_y) > 0.65:
			return false
	return true


static func _is_isle_choke_cell(tile_map: Variant, wx: float, wz: float) -> bool:
	if tile_map == null:
		return false
	var c := _isle_world_to_cell(tile_map, wx, wz)
	if bool(tile_map.call("is_bridge_cell", c.x, c.y)):
		return true
	var r: Dictionary = tile_map.call("get_ramp_at", c.x, c.y) as Dictionary
	return not r.is_empty()


func guide_isle_driven(
	actor: Variant,
	other_actors: Array,
	tile_map: Variant,
	interior_walk: Variant,
	desired_dir: Vector2,
	remaining_m: float,
	my_prio_rank: int,
	delta: float
) -> Dictionary:
	## Reciprocal right-hand passing & Nintendo narrow-bridge step-aside + curiosity gaze for State.DRIVEN actors!
	## Priority ranks: 30 = Player command, 25 = Agent command, 20 = Partner cabin duty, 10 = Autonomous stroll.
	if _isle_choke_bypass_s > 0.0:
		_isle_choke_bypass_s = maxf(0.0, _isle_choke_bypass_s - delta)
	if actor == null or desired_dir.length_squared() < 0.0001 or other_actors.is_empty():
		_isle_bend = move_toward(_isle_bend, 0.0, delta * 5.5)
		_isle_choke_wait_s = 0.0
		return {"dir": desired_dir.rotated(_isle_bend), "speed_scale": 1.0, "yielding": false, "planted": false, "gaze_actor": null, "choke_timed_out": false}

	var dir_n := desired_dir.normalized()
	var p: Vector3 = actor.current_anchor_pos
	var ego_right := Vector2(-dir_n.y, dir_n.x)
	var target_bend := 0.0
	var pace := 1.0
	var yielding := false
	var choke_timed_out := false
	var retreat_dir := Vector2.ZERO
	var gaze_actor: Variant = null
	var best_dist := 7.8
	var self_on_choke := _is_isle_choke_cell(tile_map, p.x, p.z)
	var ahead_on_choke := _is_isle_choke_cell(tile_map, p.x + dir_n.x * 1.6, p.z + dir_n.y * 1.6)

	for o_v in other_actors:
		if o_v == null or o_v == actor or not is_instance_valid(o_v) or not o_v.visible:
			continue
		if o_v.is_seated_or_seating() or o_v.is_getting_up():
			continue
		var q: Vector3 = o_v.current_anchor_pos
		if absf(q.y - p.y) > LEVEL:
			continue
		var rel := Vector2(q.x - p.x, q.z - p.z)
		var dist := rel.length()
		if dist < 0.01 or dist > best_dist:
			continue
		var ahead := dir_n.dot(rel)
		if ahead < -0.20:
			continue
		var lateral := ego_right.dot(rel)
		if absf(lateral) > 1.65:
			continue

		var other_moving := bool(o_v.get("_driven_moving")) or int(o_v.state) == 4
		var other_facing: Vector2 = o_v.get("_world_facing_xz") as Vector2
		var head_on := other_moving and other_facing.length_squared() > 0.01 and dir_n.dot(other_facing.normalized()) < -0.25
		var other_prio: int = int(o_v.get_meta("isle_nav_prio", -1))
		if other_prio < 0:
			var other_is_player: bool = (o_v is Node and (o_v as Node).is_in_group("player")) or bool(o_v.get_meta("is_player", false)) or String(o_v.char_id) == "clover"
			other_prio = 30 if other_is_player else 10
		var i_have_prio: bool = (my_prio_rank > other_prio) or (my_prio_rank == other_prio and _has_higher_priority(actor, o_v))

		var other_on_choke := _is_isle_choke_cell(tile_map, q.x, q.z)
		var mid := Vector3((p.x + q.x) * 0.5, (p.y + q.y) * 0.5, (p.z + q.z) * 0.5)
		var span_has_choke := self_on_choke or ahead_on_choke or other_on_choke
		if not span_has_choke:
			span_has_choke = _is_isle_choke_cell(tile_map, mid.x, mid.z)
		if not span_has_choke:
			span_has_choke = _is_isle_choke_cell(tile_map, lerpf(p.x, q.x, 0.25), lerpf(p.z, q.z, 0.25))
		if not span_has_choke:
			span_has_choke = _is_isle_choke_cell(tile_map, lerpf(p.x, q.x, 0.75), lerpf(p.z, q.z, 0.75))
		var in_narrow_choke := span_has_choke
		if not in_narrow_choke and dist <= 3.6:
			var right_ok := _is_isle_point_walkable(tile_map, interior_walk, mid.y, mid.x + ego_right.x * 0.56, mid.z + ego_right.y * 0.56)
			if not right_ok:
				var left_ok := _is_isle_point_walkable(tile_map, interior_walk, mid.y, mid.x - ego_right.x * 0.56, mid.z - ego_right.y * 0.56)
				in_narrow_choke = not left_ok

		if in_narrow_choke and (head_on or other_on_choke or self_on_choke):
			if i_have_prio or _isle_choke_bypass_s > 0.0:
				target_bend = 0.0
				pace = minf(pace, 0.96)
				yielding = false
				retreat_dir = Vector2.ZERO
				gaze_actor = null
				best_dist = dist
			elif _isle_choke_wait_s >= 4.5:
				_isle_choke_bypass_s = 2.5
				_isle_choke_wait_s = 0.0
				choke_timed_out = true
				yielding = false
				retreat_dir = Vector2.ZERO
				gaze_actor = null
				target_bend = 0.0
				pace = minf(pace, 0.96)
				best_dist = dist
			else:
				best_dist = dist
				gaze_actor = o_v
				retreat_dir = Vector2.ZERO
				pace = 1.0
				yielding = false
				if self_on_choke:
					var back_d := -dir_n
					if _is_isle_point_walkable(tile_map, interior_walk, p.y, p.x + back_d.x * 0.45, p.z + back_d.y * 0.45):
						retreat_dir = back_d
						pace = 1.12
						yielding = true
						continue
				# Step 0.94m clear of the oncoming walker's line at the bridgehead apron (> 0.72m solid radius), then plant feet & watch!
				if absf(lateral) < 0.94:
					var pref_sgn := -signf(lateral) if absf(lateral) > 0.05 else 1.0
					for sgn: float in [pref_sgn, -pref_sgn]:
						var side_v := ego_right * sgn
						if _is_isle_point_walkable(tile_map, interior_walk, p.y, p.x + side_v.x * 0.52, p.z + side_v.y * 0.52):
							retreat_dir = (side_v * 0.92 - dir_n * 0.25).normalized()
							pace = 0.95
							yielding = true
							break
				if retreat_dir == Vector2.ZERO:
					pace = 0.0
					yielding = true
			continue
		if dist > 3.6:
			continue

		# Open ground / paved road / spacious room: canonical right-hand arc passing!
		if ahead > 0.05 and (dist < 2.8 or head_on) and remaining_m > 0.45:
			var canon_seg := rel if i_have_prio else -rel
			var canon_n := Vector2(-canon_seg.y, canon_seg.x).normalized()
			var my_world_side := canon_n if i_have_prio else -canon_n
			var pref_sign := 1.0 if ego_right.dot(my_world_side) >= 0.0 else -1.0
			var chosen_sign := 0.0
			for try_s: float in [pref_sign, -pref_sign]:
				var probe := ego_right * (try_s * 0.52) + dir_n * 0.35
				if _is_isle_point_walkable(tile_map, interior_walk, p.y, p.x + probe.x, p.z + probe.y):
					chosen_sign = try_s
					break
			if chosen_sign != 0.0:
				var urgency := clampf((3.0 - dist) / 2.1, 0.15, 1.0)
				target_bend = clampf(chosen_sign * 0.62 * urgency, -0.78, 0.78)
				best_dist = dist

	if yielding:
		_isle_choke_wait_s += delta
		if _isle_choke_wait_s >= 4.5:
			_isle_choke_bypass_s = 2.5
			_isle_choke_wait_s = 0.0
			_isle_bend = 0.0
			return {"dir": dir_n, "speed_scale": 0.96, "yielding": false, "planted": false, "gaze_actor": null, "choke_timed_out": true}
		_isle_bend = 0.0
		var out_d := retreat_dir if retreat_dir.length_squared() > 0.01 else dir_n
		return {"dir": out_d, "speed_scale": pace, "yielding": true, "planted": pace <= 0.01, "gaze_actor": gaze_actor, "choke_timed_out": false}

	if not choke_timed_out and _isle_choke_bypass_s <= 0.0:
		_isle_choke_wait_s = maxf(0.0, _isle_choke_wait_s - delta * 1.5)
	_isle_bend = move_toward(_isle_bend, target_bend, delta * 5.2)
	return {"dir": dir_n.rotated(_isle_bend), "speed_scale": pace, "yielding": false, "planted": false, "gaze_actor": null, "choke_timed_out": choke_timed_out}
