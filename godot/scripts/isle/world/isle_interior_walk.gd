extends RefCounted
class_name IsleInteriorWalk
## Pure deterministic indoor walk surface, 8-directional Octile A*, & capsule-swept Any-Angle String-Puller.
## Zero physics-space race conditions on first indoor frame or in headless tests!
## Eliminates 4-dir Manhattan zig-zag staircases across spacious 16x11.6m rooms while strictly guarding furniture corners.

const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

const SOLID_CLEARANCE_M: float = 0.14
const STRING_PULL_RADIUS_M: float = 0.36
const WALL_COMFORT_BIAS: float = 0.06
const INV_CELL_M: float = 1.0 / IsleRoomLayoutScript.CELL_M

var mask_info: Dictionary = {}
var _grid: PackedByteArray = PackedByteArray()
var _step_cost: PackedFloat32Array = PackedFloat32Array()
var _w: int = 0
var _h: int = 0
var _ox: int = 0
var _oz: int = 0
var _solid_rects: Array[Rect2] = []
var _safe_zones: Array[Rect2] = []

# Zero-allocation flat A* buffers for indoor rooms (up to 64x48 = 3,072 cells)
var _search_id: int = 0
var _seen_stamp: PackedInt32Array = PackedInt32Array()
var _closed_stamp: PackedInt32Array = PackedInt32Array()
var _g_buf: PackedFloat32Array = PackedFloat32Array()
var _parent_buf: PackedInt32Array = PackedInt32Array()
var _heap_f: PackedFloat32Array = PackedFloat32Array()
var _heap_cell: PackedInt32Array = PackedInt32Array()
var _heap_size: int = 0


func _ensure_buffers(n: int) -> void:
	if _seen_stamp.size() < n:
		_seen_stamp.resize(n)
		_seen_stamp.fill(0)
		_closed_stamp.resize(n)
		_closed_stamp.fill(0)
		_g_buf.resize(n)
		_parent_buf.resize(n)
		_search_id = 0
	if _heap_f.size() < maxi(512, n * 2):
		var cap := maxi(512, n * 2)
		_heap_f.resize(cap)
		_heap_cell.resize(cap)


func rebuild(p_mask_info: Dictionary, room_items: Array, db: IsleContentDBScript, solid_rects: Array[Rect2] = []) -> void:
	mask_info = p_mask_info
	_w = int(mask_info.get("w", 0))
	_h = int(mask_info.get("h", 0))
	_ox = int(mask_info.get("ox", 0))
	_oz = int(mask_info.get("oz", 0))
	var base: PackedByteArray = mask_info.get("walkable_mask", PackedByteArray()) as PackedByteArray
	_grid = base.duplicate()
	_solid_rects.clear()
	_safe_zones.clear()
	var exit_r: Rect2 = mask_info.get("exit_rect", Rect2()) as Rect2
	if exit_r.has_area():
		_safe_zones.append(exit_r.grow(0.22))
	var links_arr: Array = mask_info.get("links", []) as Array
	for lk_v in links_arr:
		if lk_v is Dictionary:
			var lr: Rect2 = (lk_v as Dictionary).get("rect", Rect2()) as Rect2
			if lr.has_area():
				_safe_zones.append(lr.grow(0.42))
	if _w <= 0 or _h <= 0 or _grid.size() != _w * _h:
		return
	for it_v in room_items:
		var it := it_v as Dictionary
		var iid := String(it.get("id", ""))
		var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
		if layer != "floor" and layer != "surface":
			continue
		var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, int(it.get("rot", 0)))
		var x2 := int(it.get("x2", 0))
		var z2 := int(it.get("z2", 0))
		for dz in range(fp.y):
			for dx in range(fp.x):
				var ix := x2 + dx - _ox
				var iz := z2 + dz - _oz
				if ix >= 0 and iz >= 0 and ix < _w and iz < _h:
					_grid[iz * _w + ix] = 0
	for sr: Rect2 in solid_rects:
		if sr.has_area():
			_solid_rects.append(sr)
	# Stamp _grid using the EXACT SAME clearance as is_point_walkable so find_path_world and step_interior NEVER disagree!
	for sr: Rect2 in _solid_rects:
		var exp_sr := sr.grow(SOLID_CLEARANCE_M)
		var c0 := IsleRoomLayoutScript.world_to_cell2(exp_sr.position.x, exp_sr.position.y)
		var c1 := IsleRoomLayoutScript.world_to_cell2(exp_sr.end.x, exp_sr.end.y)
		for cz2 in range(c0.y - 1, c1.y + 2):
			for cx2 in range(c0.x - 1, c1.x + 2):
				var ix := cx2 - _ox
				var iz := cz2 - _oz
				if ix < 0 or iz < 0 or ix >= _w or iz >= _h or _grid[iz * _w + ix] == 0:
					continue
				var wx := (float(cx2) + 0.5) * IsleRoomLayoutScript.CELL_M
				var wz := (float(cz2) + 0.5) * IsleRoomLayoutScript.CELL_M
				if _is_solid_blocked(wx, wz, SOLID_CLEARANCE_M):
					_grid[iz * _w + ix] = 0

	# Precompute subtle hallway/furniture comfort bias (+0.06 near walls/furniture so paths center naturally!)
	var n := _w * _h
	_ensure_buffers(n)
	_step_cost.resize(n)
	for iz_c in range(_h):
		var ro := iz_c * _w
		for ix_c in range(_w):
			var ci := ro + ix_c
			if _grid[ci] == 0:
				_step_cost[ci] = 99.0
				continue
			var near_wall := (
				ix_c == 0 or ix_c + 1 == _w or iz_c == 0 or iz_c + 1 == _h
				or _grid[ci - 1] == 0 or _grid[ci + 1] == 0
				or _grid[ci - _w] == 0 or _grid[ci + _w] == 0
			)
			_step_cost[ci] = (1.0 + WALL_COMFORT_BIAS) if near_wall else 1.0


func bounds_rect() -> Rect2:
	return mask_info.get("bounds_rect", Rect2(-4.0, -3.0, 8.0, 6.0)) as Rect2


func _is_cell_walkable(x2: int, z2: int) -> bool:
	var ix := x2 - _ox
	var iz := z2 - _oz
	if ix < 0 or iz < 0 or ix >= _w or iz >= _h:
		return false
	return _grid[iz * _w + ix] == 1


func _is_in_safe_zone(wx: float, wz: float) -> bool:
	var pt := Vector2(wx, wz)
	for sz_r: Rect2 in _safe_zones:
		if sz_r.has_point(pt):
			return true
	return false


func _is_solid_blocked(wx: float, wz: float, r_eff: float) -> bool:
	if _solid_rects.is_empty() or _is_in_safe_zone(wx, wz):
		return false
	var pr := Rect2(wx - r_eff, wz - r_eff, r_eff * 2.0, r_eff * 2.0)
	for sr: Rect2 in _solid_rects:
		if sr.intersects(pr):
			return true
	return false


func is_point_walkable(wx: float, wz: float, radius_m: float = 0.24) -> bool:
	if _w <= 0 or _h <= 0 or not (is_finite(wx) and is_finite(wz) and is_finite(radius_m)):
		return false
	radius_m = maxf(0.0, radius_m)
	var cix := int(floor(wx * INV_CELL_M)) - _ox
	var ciz := int(floor(wz * INV_CELL_M)) - _oz
	if cix < 0 or ciz < 0 or cix >= _w or ciz >= _h or _grid[ciz * _w + cix] == 0:
		return false
	var rxp := int(floor((wx + radius_m) * INV_CELL_M)) - _ox
	if rxp < 0 or rxp >= _w or _grid[ciz * _w + rxp] == 0:
		return false
	var rxn := int(floor((wx - radius_m) * INV_CELL_M)) - _ox
	if rxn < 0 or rxn >= _w or _grid[ciz * _w + rxn] == 0:
		return false
	var rzp := int(floor((wz + radius_m) * INV_CELL_M)) - _oz
	if rzp < 0 or rzp >= _h or _grid[rzp * _w + cix] == 0:
		return false
	var rzn := int(floor((wz - radius_m) * INV_CELL_M)) - _oz
	if rzn < 0 or rzn >= _h or _grid[rzn * _w + cix] == 0:
		return false
	var r_eff := minf(SOLID_CLEARANCE_M, maxf(0.10, radius_m - 0.08))
	if _is_solid_blocked(wx, wz, r_eff):
		return false
	return true


func clamp_to_nearest_walkable(pos: Vector3, prefer_near: Vector3 = Vector3.INF) -> Vector3:
	if not (is_finite(pos.x) and is_finite(pos.z)):
		var sf := mask_info.get("spawn_front", Vector3.ZERO) as Vector3
		return sf if sf.is_finite() else Vector3.ZERO
	if is_point_walkable(pos.x, pos.z):
		return Vector3(pos.x, 0.0, pos.z)
	var c0 := IsleRoomLayoutScript.world_to_cell2(pos.x, pos.z)
	if _w > 0 and _h > 0:
		c0.x = clampi(c0.x, _ox, _ox + _w - 1)
		c0.y = clampi(c0.y, _oz, _oz + _h - 1)
	var best_pt := Vector3(INF, 0.0, INF)
	var best_score := INF
	var cell_fallback := Vector3(INF, 0.0, INF)
	var fallback_score := INF
	var has_pref := prefer_near.is_finite()
	for r in range(0, 16):
		var found_in_ring := false
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dz) != r:
					continue
				if not _is_cell_walkable(c0.x + dx, c0.y + dz):
					continue
				var wx := (float(c0.x + dx) + 0.5) * IsleRoomLayoutScript.CELL_M
				var wz := (float(c0.y + dz) + 0.5) * IsleRoomLayoutScript.CELL_M
				var d_pos := Vector2(wx - pos.x, wz - pos.z).length()
				var d_pref := Vector2(wx - prefer_near.x, wz - prefer_near.z).length() * 0.22 if has_pref else 0.0
				var sc := d_pos + d_pref
				if is_point_walkable(wx, wz, 0.24):
					found_in_ring = true
					if sc < best_score:
						best_score = sc
						best_pt = Vector3(wx, 0.0, wz)
				elif sc < fallback_score:
					fallback_score = sc
					cell_fallback = Vector3(wx, 0.0, wz)
		if found_in_ring and best_score < float(r) * IsleRoomLayoutScript.CELL_M:
			break
	if not is_inf(best_pt.x):
		return best_pt
	if not is_inf(cell_fallback.x):
		return cell_fallback
	return mask_info.get("spawn_front", Vector3.ZERO) as Vector3


func _heap_push(f_val: float, cell_idx: int) -> void:
	var i := _heap_size
	if i >= _heap_f.size():
		var nc := _heap_f.size() * 2
		_heap_f.resize(nc)
		_heap_cell.resize(nc)
	_heap_size = i + 1
	while i > 0:
		var p := (i - 1) >> 1
		if f_val < _heap_f[p]:
			_heap_f[i] = _heap_f[p]
			_heap_cell[i] = _heap_cell[p]
			i = p
		else:
			break
	_heap_f[i] = f_val
	_heap_cell[i] = cell_idx


func _heap_pop() -> int:
	var top := _heap_cell[0]
	_heap_size -= 1
	var n := _heap_size
	if n <= 0:
		return top
	var lf := _heap_f[n]
	var lc := _heap_cell[n]
	var i := 0
	var half := n >> 1
	while i < half:
		var l := (i << 1) + 1
		var r := l + 1
		var best := l
		var bf := _heap_f[l]
		if r < n and _heap_f[r] < bf:
			best = r
			bf = _heap_f[r]
		if bf < lf:
			_heap_f[i] = bf
			_heap_cell[i] = _heap_cell[best]
			i = best
		else:
			break
	_heap_f[i] = lf
	_heap_cell[i] = lc
	return top


func _can_shortcut_indoor(p_a: Vector3, p_b: Vector3) -> bool:
	var dx := p_b.x - p_a.x
	var dz := p_b.z - p_a.z
	var d := sqrt(dx * dx + dz * dz)
	if d <= 0.04:
		return true
	var steps := maxi(2, int(ceilf(d / 0.12)))
	# Early-reject midpoint & quarter-points before full linear sweep
	if steps >= 3:
		if not is_point_walkable(p_a.x + dx * 0.5, p_a.z + dz * 0.5, STRING_PULL_RADIUS_M):
			return false
		if steps >= 5:
			if not is_point_walkable(p_a.x + dx * 0.25, p_a.z + dz * 0.25, STRING_PULL_RADIUS_M):
				return false
			if not is_point_walkable(p_a.x + dx * 0.75, p_a.z + dz * 0.75, STRING_PULL_RADIUS_M):
				return false
	var inv_steps := 1.0 / float(steps)
	for s_i in range(1, steps):
		var t := float(s_i) * inv_steps
		if not is_point_walkable(p_a.x + dx * t, p_a.z + dz * t, STRING_PULL_RADIUS_M):
			return false
	return true


func _smooth_indoor_waypoints(raw: Array[Vector3]) -> Array[Vector3]:
	## O(k log n) greedy forward string-puller (exponential gallop + binary search) instead of O(n^2) reverse scan.
	var n := raw.size()
	if n <= 2:
		return raw
	var out: Array[Vector3] = [raw[0]]
	var cur := 0
	var last := n - 1
	while cur < last:
		# Fast path: single check straight to goal collapses open rooms in O(1)
		if cur + 1 < last and _can_shortcut_indoor(raw[cur], raw[last]):
			out.append(raw[last])
			break
		# Exponential gallop forward from cur + 1 to bound farthest visible waypoint
		var lo := cur + 1
		var step := 1
		var hi := mini(last, lo + step)
		while lo < last and hi <= last and _can_shortcut_indoor(raw[cur], raw[hi]):
			lo = hi
			if lo >= last:
				break
			step <<= 1
			hi = mini(last, cur + 1 + step)
		# Binary search [lo, hi) for exact farthest reachable index
		if lo < hi and hi <= last:
			var r := hi - 1
			while lo < r:
				var mid := (lo + r + 1) >> 1
				if _can_shortcut_indoor(raw[cur], raw[mid]):
					lo = mid
				else:
					r = mid - 1
		out.append(raw[lo])
		cur = lo
	return out


func find_path_world(start_pos: Vector3, goal_pos: Vector3, smooth_path: bool = true) -> Dictionary:
	if _w <= 0 or _h <= 0 or _grid.size() != _w * _h:
		return {"ok": false, "waypoints": []}
	if not (is_finite(start_pos.x) and is_finite(start_pos.z) and is_finite(goal_pos.x) and is_finite(goal_pos.z)):
		return {"ok": false, "waypoints": []}
	var safe_start := Vector3(start_pos.x, 0.0, start_pos.z) if is_point_walkable(start_pos.x, start_pos.z) else clamp_to_nearest_walkable(start_pos)
	var safe_goal := Vector3(goal_pos.x, 0.0, goal_pos.z) if is_point_walkable(goal_pos.x, goal_pos.z) else clamp_to_nearest_walkable(goal_pos)
	var s := IsleRoomLayoutScript.world_to_cell2(safe_start.x, safe_start.z)
	var g := IsleRoomLayoutScript.world_to_cell2(safe_goal.x, safe_goal.z)
	if not _is_cell_walkable(s.x, s.y) or not _is_cell_walkable(g.x, g.y):
		return {"ok": false, "waypoints": []}
	if s == g:
		return {"ok": true, "waypoints": [safe_goal]}
	if smooth_path and _can_shortcut_indoor(safe_start, safe_goal):
		return {"ok": true, "waypoints": [safe_start, safe_goal]}

	var n := _w * _h
	_ensure_buffers(n)
	if _step_cost.size() != n:
		_step_cost.resize(n)
		_step_cost.fill(1.0)
	_search_id += 1
	if _search_id >= 2000000000:
		_seen_stamp.fill(0)
		_closed_stamp.fill(0)
		_search_id = 1
	var sid := _search_id

	var s_ix := s.x - _ox
	var s_iz := s.y - _oz
	var g_ix := g.x - _ox
	var g_iz := g.y - _oz
	var s_idx := s_iz * _w + s_ix
	var g_idx := g_iz * _w + g_ix

	_heap_size = 0
	_seen_stamp[s_idx] = sid
	_g_buf[s_idx] = 0.0
	_parent_buf[s_idx] = -1
	_heap_push(0.0, s_idx)

	var found := false
	var expansions := 0
	while _heap_size > 0 and expansions < 3072:
		var cur_idx := _heap_pop()
		if _closed_stamp[cur_idx] == sid:
			continue
		_closed_stamp[cur_idx] = sid
		expansions += 1
		if cur_idx == g_idx:
			found = true
			break
		var cz := cur_idx / _w
		var cx := cur_idx - cz * _w
		var cur_g := _g_buf[cur_idx]
		var cw := _step_cost[cur_idx]

		# 4 cardinal steps
		for dir_i in 4:
			var dx := 1 if dir_i == 0 else (-1 if dir_i == 1 else 0)
			var dz := 1 if dir_i == 2 else (-1 if dir_i == 3 else 0)
			var nx := cx + dx
			var nz := cz + dz
			if nx < 0 or nx >= _w or nz < 0 or nz >= _h:
				continue
			var ni := nz * _w + nx
			if _grid[ni] == 0 or _closed_stamp[ni] == sid:
				continue
			var cand_g := cur_g + 0.5 * (cw + _step_cost[ni])
			if _seen_stamp[ni] != sid or cand_g < _g_buf[ni]:
				_seen_stamp[ni] = sid
				_g_buf[ni] = cand_g
				_parent_buf[ni] = cur_idx
				var adx := absi(g_ix - nx)
				var adz := absi(g_iz - nz)
				var h_est := (float(adx if adx >= adz else adz) + 0.4142 * float(adz if adx >= adz else adx)) * 1.0004
				_heap_push(cand_g + h_est, ni)

		# 4 diagonal steps (both orthogonal flanks MUST be walkable so furniture corners are never clipped!)
		for diag_i in 4:
			var ddx := 1 if (diag_i == 0 or diag_i == 2) else -1
			var ddz := 1 if (diag_i == 0 or diag_i == 1) else -1
			var nx := cx + ddx
			var nz := cz + ddz
			if nx < 0 or nx >= _w or nz < 0 or nz >= _h:
				continue
			var ni := nz * _w + nx
			if _grid[ni] == 0 or _closed_stamp[ni] == sid:
				continue
			if _grid[cz * _w + nx] == 0 or _grid[nz * _w + cx] == 0:
				continue
			var cand_g := cur_g + 1.4142135 * 0.5 * (cw + _step_cost[ni])
			if _seen_stamp[ni] != sid or cand_g < _g_buf[ni]:
				_seen_stamp[ni] = sid
				_g_buf[ni] = cand_g
				_parent_buf[ni] = cur_idx
				var adx := absi(g_ix - nx)
				var adz := absi(g_iz - nz)
				var h_est := (float(adx if adx >= adz else adz) + 0.4142 * float(adz if adx >= adz else adx)) * 1.0004
				_heap_push(cand_g + h_est, ni)

	if not found:
		return {"ok": false, "waypoints": []}

	var rev: Array[Vector3] = [safe_goal]
	var walk_idx := _parent_buf[g_idx]
	while walk_idx >= 0 and walk_idx != s_idx:
		var wz_i := walk_idx / _w
		var wx_i := walk_idx - wz_i * _w
		rev.append(Vector3((float(wx_i + _ox) + 0.5) * IsleRoomLayoutScript.CELL_M, 0.0, (float(wz_i + _oz) + 0.5) * IsleRoomLayoutScript.CELL_M))
		walk_idx = _parent_buf[walk_idx]
	rev.append(safe_start)
	rev.reverse()
	var wps := _smooth_indoor_waypoints(rev) if smooth_path else rev
	return {"ok": true, "waypoints": wps}
