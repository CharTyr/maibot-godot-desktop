extends RefCounted
class_name IsleInteriorWalk
## Pure deterministic indoor walk surface & half-cell A* pathfinder.
## Zero physics-space race conditions on first indoor frame or in headless tests!

const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

var mask_info: Dictionary = {}
var _grid: PackedByteArray = PackedByteArray()
var _w: int = 0
var _h: int = 0
var _ox: int = 0
var _oz: int = 0


func rebuild(p_mask_info: Dictionary, room_items: Array, db: IsleContentDBScript) -> void:
	mask_info = p_mask_info
	_w = int(mask_info.get("w", 0))
	_h = int(mask_info.get("h", 0))
	_ox = int(mask_info.get("ox", 0))
	_oz = int(mask_info.get("oz", 0))
	var base: PackedByteArray = mask_info.get("walkable_mask", PackedByteArray()) as PackedByteArray
	_grid = base.duplicate()
	if _w <= 0 or _h <= 0 or _grid.size() != _w * _h:
		return
	for it_v in room_items:
		var it := it_v as Dictionary
		var iid := String(it.get("id", ""))
		if IsleRoomLayoutScript.get_item_place_layer(iid, db) != "floor":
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


func bounds_rect() -> Rect2:
	return mask_info.get("bounds_rect", Rect2(-4.0, -3.0, 8.0, 6.0)) as Rect2


func _is_cell_walkable(x2: int, z2: int) -> bool:
	var ix := x2 - _ox
	var iz := z2 - _oz
	if ix < 0 or iz < 0 or ix >= _w or iz >= _h:
		return false
	return _grid[iz * _w + ix] == 1


func is_point_walkable(wx: float, wz: float, radius_m: float = 0.24) -> bool:
	if _w <= 0 or _h <= 0:
		return false
	for off in [Vector2.ZERO, Vector2(radius_m, 0.0), Vector2(-radius_m, 0.0), Vector2(0.0, radius_m), Vector2(0.0, -radius_m)]:
		var c := IsleRoomLayoutScript.world_to_cell2(wx + off.x, wz + off.y)
		if not _is_cell_walkable(c.x, c.y):
			return false
	return true


func clamp_to_nearest_walkable(pos: Vector3) -> Vector3:
	if is_point_walkable(pos.x, pos.z):
		return Vector3(pos.x, 0.0, pos.z)
	var c0 := IsleRoomLayoutScript.world_to_cell2(pos.x, pos.z)
	for r in range(1, 16):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dz) != r:
					continue
				if _is_cell_walkable(c0.x + dx, c0.y + dz):
					return Vector3((float(c0.x + dx) + 0.5) * IsleRoomLayoutScript.CELL_M, 0.0, (float(c0.y + dz) + 0.5) * IsleRoomLayoutScript.CELL_M)
	return mask_info.get("spawn_front", Vector3.ZERO) as Vector3


func find_path_world(start_pos: Vector3, goal_pos: Vector3) -> Dictionary:
	var s := IsleRoomLayoutScript.world_to_cell2(start_pos.x, start_pos.z)
	var g := IsleRoomLayoutScript.world_to_cell2(goal_pos.x, goal_pos.z)
	if not _is_cell_walkable(g.x, g.y):
		var cl := clamp_to_nearest_walkable(goal_pos)
		g = IsleRoomLayoutScript.world_to_cell2(cl.x, cl.z)
	if not _is_cell_walkable(s.x, s.y):
		var cls := clamp_to_nearest_walkable(start_pos)
		s = IsleRoomLayoutScript.world_to_cell2(cls.x, cls.z)
	if s == g:
		return {"ok": true, "waypoints": [Vector3(goal_pos.x, 0.0, goal_pos.z)]}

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
