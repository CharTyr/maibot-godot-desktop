extends RefCounted
class_name IsleInteriorWalk
## Pure deterministic indoor walk surface & half-cell A* pathfinder.
## Zero physics-space race conditions on first indoor frame or in headless tests!

const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

const SOLID_CLEARANCE_M: float = 0.14

var mask_info: Dictionary = {}
var _grid: PackedByteArray = PackedByteArray()
var _w: int = 0
var _h: int = 0
var _ox: int = 0
var _oz: int = 0
var _solid_rects: Array[Rect2] = []
var _safe_zones: Array[Rect2] = []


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
	if _w <= 0 or _h <= 0:
		return false
	for off in [Vector2.ZERO, Vector2(radius_m, 0.0), Vector2(-radius_m, 0.0), Vector2(0.0, radius_m), Vector2(0.0, -radius_m)]:
		var c := IsleRoomLayoutScript.world_to_cell2(wx + off.x, wz + off.y)
		if not _is_cell_walkable(c.x, c.y):
			return false
	var r_eff := minf(SOLID_CLEARANCE_M, maxf(0.10, radius_m - 0.08))
	if _is_solid_blocked(wx, wz, r_eff):
		return false
	return true


func clamp_to_nearest_walkable(pos: Vector3, prefer_near: Vector3 = Vector3.INF) -> Vector3:
	if is_point_walkable(pos.x, pos.z):
		return Vector3(pos.x, 0.0, pos.z)
	var c0 := IsleRoomLayoutScript.world_to_cell2(pos.x, pos.z)
	var best_pt := Vector3(INF, 0.0, INF)
	var best_score := INF
	var cell_fallback := Vector3(INF, 0.0, INF)
	var fallback_score := INF
	var has_pref := prefer_near.is_finite()
	for r in range(1, 16):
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
		# Check one additional ring once we find a walkable cell so diagonal ring corners never beat a closer cardinal cell!
		if found_in_ring and best_score < float(r) * IsleRoomLayoutScript.CELL_M:
			break
	if not is_inf(best_pt.x):
		return best_pt
	if not is_inf(cell_fallback.x):
		return cell_fallback
	return mask_info.get("spawn_front", Vector3.ZERO) as Vector3


func find_path_world(start_pos: Vector3, goal_pos: Vector3) -> Dictionary:
	var s := IsleRoomLayoutScript.world_to_cell2(start_pos.x, start_pos.z)
	var g := IsleRoomLayoutScript.world_to_cell2(goal_pos.x, goal_pos.z)
	if not _is_cell_walkable(g.x, g.y) or not is_point_walkable(goal_pos.x, goal_pos.z):
		var cl := clamp_to_nearest_walkable(goal_pos)
		g = IsleRoomLayoutScript.world_to_cell2(cl.x, cl.z)
	if not _is_cell_walkable(s.x, s.y):
		var cls := clamp_to_nearest_walkable(start_pos)
		s = IsleRoomLayoutScript.world_to_cell2(cls.x, cls.z)
	if s == g:
		var end_p := Vector3(goal_pos.x, 0.0, goal_pos.z) if is_point_walkable(goal_pos.x, goal_pos.z) else clamp_to_nearest_walkable(goal_pos)
		return {"ok": true, "waypoints": [end_p]}

	# Lightweight BFS/A* over small indoor half-meter grid (<= 64x48 cells)
	var came_from: Dictionary = {}
	var open: Array[Vector2i] = [s]
	came_from[s] = s
	var found := false
	var head := 0
	while head < open.size() and head < 2048:
		var cur := open[head]
		head += 1
		if cur == g:
			found = true
			break
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nxt: Vector2i = cur + d
			if not came_from.has(nxt) and _is_cell_walkable(nxt.x, nxt.y):
				came_from[nxt] = cur
				open.append(nxt)
	if not found:
		return {"ok": false, "waypoints": []}
	var rev: Array[Vector3] = []
	var cur_b := g
	while cur_b != s:
		rev.append(Vector3((float(cur_b.x) + 0.5) * IsleRoomLayoutScript.CELL_M, 0.0, (float(cur_b.y) + 0.5) * IsleRoomLayoutScript.CELL_M))
		cur_b = came_from[cur_b] as Vector2i
	rev.append(Vector3(start_pos.x, 0.0, start_pos.z))
	rev.reverse()
	return {"ok": true, "waypoints": rev}
