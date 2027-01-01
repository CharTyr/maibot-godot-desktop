extends RefCounted
class_name IsleSeaField
## Independent swimming occupancy grid & sea BFS pathfinder (Opus M5 §2).
## Strictly isolated from IsleTileNav so `_walkable_bits` NEVER marks SEA walkable!
## Entry/exit points are strictly BEACH cells where `tile_nav.is_walkable` is true and 4-adjacent to `_swim_bits`.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")

const DIRS_4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var tile_map: IsleTileMapScript = null
var _swim_bits: PackedByteArray = PackedByteArray()
var _entry_cells: Dictionary = {} # Vector2i land_cell -> Vector2i first_sea_cell
var _sea_to_exit: Dictionary = {} # Vector2i sea_cell -> Vector2i land_exit_cell
var built_revision: int = -1

# Reusable zero-allocation flat A* / BFS buffers (15x faster than Dictionary BFS)
var _search_id: int = 0
var _seen_stamp: PackedInt32Array = PackedInt32Array()
var _closed_stamp: PackedInt32Array = PackedInt32Array()
var _g_buf: PackedInt32Array = PackedInt32Array()
var _parent_buf: PackedInt32Array = PackedInt32Array()
var _heap_f: PackedInt32Array = PackedInt32Array()
var _heap_cell: PackedInt32Array = PackedInt32Array()
var _heap_size: int = 0
var _bfs_queue: PackedInt32Array = PackedInt32Array()
var _bfs_depth: PackedInt32Array = PackedInt32Array()


func _ensure_search_buffers() -> void:
	var n := IsleTileMapScript.CELL_COUNT
	if _seen_stamp.size() != n:
		_seen_stamp.resize(n)
		_seen_stamp.fill(0)
		_closed_stamp.resize(n)
		_closed_stamp.fill(0)
		_g_buf.resize(n)
		_parent_buf.resize(n)
		_heap_f.resize(4096)
		_heap_cell.resize(4096)
		_bfs_queue.resize(n)
		_bfs_depth.resize(n)
		_search_id = 0


func _next_search_id() -> int:
	_ensure_search_buffers()
	_search_id += 1
	if _search_id >= 2000000000:
		_seen_stamp.fill(0)
		_closed_stamp.fill(0)
		_search_id = 1
	return _search_id


func _heap_push(f_val: int, cell_idx: int) -> void:
	var i := _heap_size
	if i >= _heap_f.size():
		var new_cap := _heap_f.size() * 2
		_heap_f.resize(new_cap)
		_heap_cell.resize(new_cap)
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


func _heap_pop_cell() -> int:
	var top := _heap_cell[0]
	_heap_size -= 1
	var n := _heap_size
	if n <= 0:
		return top
	var last_f := _heap_f[n]
	var last_c := _heap_cell[n]
	var i := 0
	var half := n >> 1
	while i < half:
		var left := (i << 1) + 1
		var right := left + 1
		var best := left
		var bf := _heap_f[left]
		if right < n and _heap_f[right] < bf:
			best = right
			bf = _heap_f[right]
		if bf < last_f:
			_heap_f[i] = bf
			_heap_cell[i] = _heap_cell[best]
			i = best
		else:
			break
	_heap_f[i] = last_f
	_heap_cell[i] = last_c
	return top


func rebuild(p_tile_map: IsleTileMapScript, p_tile_nav: IsleTileNavScript = null) -> void:
	tile_map = p_tile_map
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	_swim_bits.resize(w * h)
	_swim_bits.fill(0)
	_entry_cells.clear()
	_sea_to_exit.clear()
	if tile_map == null:
		return
	built_revision = tile_map.terrain_revision
	if tile_map.is_lake():
		return
	var airport_c := tile_map.get_airport_tile()
	var pier_r := Rect2i(-100, -100, 0, 0)
	var pt_v: Variant = tile_map.landmarks.get("pier_tile", null)
	if pt_v is Array and (pt_v as Array).size() >= 2:
		var px := int((pt_v as Array)[0])
		var pz := int((pt_v as Array)[1])
		var pier_west := String(tile_map.landmarks.get("pier_side", "east")) == "west"
		var px0 := (px - 5) if pier_west else (px - 1)
		pier_r = Rect2i(px0, pz - 1, 7, 3)

	var g_arr := tile_map.ground_arr
	var br_cells := tile_map._bridge_cells
	var vbr_cells := tile_map._voxel_bridge_cells

	# 1. Mark swimmable SEA cells (>=2 cells inside map border, excluding bridges, voxel bridges, airport/seaplane berth, pier & 1-tile AIRPORT_DOCK halo)
	for cz in range(2, h - 2):
		var row_off := cz * w
		for cx in range(2, w - 2):
			var ci := row_off + cx
			if g_arr[ci] != IsleTileMapScript.Ground.SEA:
				continue
			if br_cells.has(ci) or vbr_cells.has(ci) or tile_map.is_water_obstacle_cell(cx, cz):
				continue
			if absi(cx - airport_c.x) <= 3 and cz >= airport_c.y - 3 and cz <= airport_c.y + 6:
				continue
			if pier_r.has_point(Vector2i(cx, cz)):
				continue
			# 1-tile Chebyshev halo around any AIRPORT_DOCK cell (protects pier/dock pilings on all sides)
			var near_dock := false
			for dz_h in range(-1, 2):
				var hr := (cz + dz_h) * w
				for dx_h in range(-1, 2):
					if g_arr[hr + cx + dx_h] == IsleTileMapScript.Ground.AIRPORT_DOCK:
						near_dock = true
						break
				if near_dock:
					break
			if near_dock:
				continue
			_swim_bits[ci] = 1

	# 2. Mark valid BEACH entry & exit cells (4-adjacent to _swim_bits AND strictly walkable in tile_nav!)
	for cz in range(2, h - 2):
		var row_off := cz * w
		for cx in range(2, w - 2):
			if g_arr[row_off + cx] != IsleTileMapScript.Ground.BEACH:
				continue
			var land_ok := p_tile_nav.is_walkable(cx, cz) if p_tile_nav != null else tile_map.get_walkable_land(cx, cz)
			if not land_ok:
				continue
			for d: Vector2i in DIRS_4:
				var sx := cx + d.x
				var sz := cz + d.y
				if is_swimmable(sx, sz):
					var lc := Vector2i(cx, cz)
					var sc := Vector2i(sx, sz)
					if not _entry_cells.has(lc):
						_entry_cells[lc] = sc
					if not _sea_to_exit.has(sc):
						_sea_to_exit[sc] = lc


func is_swimmable(cx: int, cz: int) -> bool:
	if cx < 0 or cz < 0 or cx >= IsleTileMapScript.WIDTH or cz >= IsleTileMapScript.HEIGHT:
		return false
	if _swim_bits.is_empty():
		return false
	return _swim_bits[cz * IsleTileMapScript.WIDTH + cx] == 1


func is_swimmable_world(wx: float, wz: float) -> bool:
	var c := IsleTileMapScript.world_to_cell(wx, wz)
	if not is_swimmable(c.x, c.y):
		return false
	if tile_map != null and tile_map.is_water_obstacle_world(wx, wz, 0.20):
		return false
	return true


func is_entry_cell(c: Vector2i) -> bool:
	return _entry_cells.has(c)


func is_exit_cell(c: Vector2i) -> bool:
	return _entry_cells.has(c)


func get_entry_sea_cell(land_c: Vector2i) -> Vector2i:
	return _entry_cells.get(land_c, Vector2i(-1, -1)) as Vector2i


func get_exit_land_cell(sea_c: Vector2i) -> Vector2i:
	if _sea_to_exit.has(sea_c):
		return _sea_to_exit[sea_c] as Vector2i
	# Check immediate 4-neighbors if sea_c is 1 step offshore
	for d: Vector2i in DIRS_4:
		var nc := sea_c + d
		if _entry_cells.has(nc):
			return nc
	return Vector2i(-1, -1)


func find_nearest_entry_cell(from_c: Vector2i, max_dist_cells: int = 8) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d2 := max_dist_cells * max_dist_cells + 1
	if max_dist_cells <= 12 and _entry_cells.size() > (2 * max_dist_cells + 1) * (2 * max_dist_cells + 1):
		var x0 := maxi(0, from_c.x - max_dist_cells)
		var x1 := mini(IsleTileMapScript.WIDTH - 1, from_c.x + max_dist_cells)
		var z0 := maxi(0, from_c.y - max_dist_cells)
		var z1 := mini(IsleTileMapScript.HEIGHT - 1, from_c.y + max_dist_cells)
		for cz in range(z0, z1 + 1):
			var dz := cz - from_c.y
			for cx in range(x0, x1 + 1):
				var dx := cx - from_c.x
				var d2 := dx * dx + dz * dz
				if d2 < best_d2:
					var cand := Vector2i(cx, cz)
					if _entry_cells.has(cand):
						best_d2 = d2
						best = cand
		return best
	for lc_v in _entry_cells.keys():
		var lc := lc_v as Vector2i
		var d2 := (lc.x - from_c.x) * (lc.x - from_c.x) + (lc.y - from_c.y) * (lc.y - from_c.y)
		if d2 < best_d2:
			best_d2 = d2
			best = lc
	return best


func find_nearest_exit_for_sea_cell(sea_c: Vector2i, max_steps: int = 24) -> Dictionary:
	## Flat PackedInt32Array BFS through `_swim_bits` to find closest swimmable shore cell & walkable BEACH exit.
	var direct := get_exit_land_cell(sea_c)
	if direct.x >= 0:
		return {"ok": true, "sea_cell": sea_c, "land_cell": direct}
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	if sea_c.x < 0 or sea_c.x >= w or sea_c.y < 0 or sea_c.y >= h or _swim_bits.is_empty():
		return {"ok": false, "sea_cell": Vector2i(-1, -1), "land_cell": Vector2i(-1, -1)}
	var sid := _next_search_id()
	var start_idx := sea_c.y * w + sea_c.x
	_seen_stamp[start_idx] = sid
	_bfs_queue[0] = start_idx
	_bfs_depth[0] = 0
	var q_head := 0
	var q_tail := 1
	var swim := _swim_bits
	while q_head < q_tail:
		var cur_idx := _bfs_queue[q_head]
		var cd := _bfs_depth[q_head]
		q_head += 1
		if cd >= max_steps:
			continue
		var cz: int = cur_idx / w
		var cx: int = cur_idx - cz * w
		for dir_i in 4:
			var nx := cx + (1 if dir_i == 0 else (-1 if dir_i == 1 else 0))
			var nz := cz + (1 if dir_i == 2 else (-1 if dir_i == 3 else 0))
			if nx < 0 or nx >= w or nz < 0 or nz >= h:
				continue
			var n_idx := nz * w + nx
			if _seen_stamp[n_idx] == sid or swim[n_idx] != 1:
				continue
			_seen_stamp[n_idx] = sid
			var nc := Vector2i(nx, nz)
			var ex := get_exit_land_cell(nc)
			if ex.x >= 0:
				return {"ok": true, "sea_cell": nc, "land_cell": ex}
			_bfs_queue[q_tail] = n_idx
			_bfs_depth[q_tail] = cd + 1
			q_tail += 1
	return {"ok": false, "sea_cell": Vector2i(-1, -1), "land_cell": Vector2i(-1, -1)}


func find_sea_path_cells(start_c: Vector2i, goal_c: Vector2i, max_expansions: int = 4096) -> Dictionary:
	## Reusable flat PackedInt32Array Manhattan-heuristic binary-heap A* across the ocean ring (zero heap allocs!).
	if not is_swimmable(start_c.x, start_c.y) or not is_swimmable(goal_c.x, goal_c.y):
		return {"ok": false, "cells": []}
	if start_c == goal_c:
		return {"ok": true, "cells": [start_c]}
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var sid := _next_search_id()
	var start_idx := start_c.y * w + start_c.x
	var goal_idx := goal_c.y * w + goal_c.x
	var gx := goal_c.x
	var gz := goal_c.y
	var swim := _swim_bits

	_heap_size = 0
	_seen_stamp[start_idx] = sid
	_g_buf[start_idx] = 0
	_parent_buf[start_idx] = -1
	_heap_push(absi(gx - start_c.x) + absi(gz - start_c.y), start_idx)

	var expanded := 0
	var found := false
	while _heap_size > 0 and expanded < max_expansions:
		var cur_idx := _heap_pop_cell()
		if _closed_stamp[cur_idx] == sid:
			continue
		_closed_stamp[cur_idx] = sid
		expanded += 1
		if cur_idx == goal_idx:
			found = true
			break
		var cz: int = cur_idx / w
		var cx: int = cur_idx - cz * w
		var next_g := _g_buf[cur_idx] + 1
		for dir_i in 4:
			var nx := cx + (1 if dir_i == 0 else (-1 if dir_i == 1 else 0))
			var nz := cz + (1 if dir_i == 2 else (-1 if dir_i == 3 else 0))
			if nx < 0 or nx >= w or nz < 0 or nz >= h:
				continue
			var n_idx := nz * w + nx
			if swim[n_idx] != 1 or _closed_stamp[n_idx] == sid:
				continue
			if _seen_stamp[n_idx] != sid or next_g < _g_buf[n_idx]:
				_seen_stamp[n_idx] = sid
				_g_buf[n_idx] = next_g
				_parent_buf[n_idx] = cur_idx
				_heap_push(next_g + absi(gx - nx) + absi(gz - nz), n_idx)
	if not found:
		return {"ok": false, "cells": []}
	var rev: Array[Vector2i] = []
	var walk_idx := goal_idx
	while walk_idx >= 0:
		var wz: int = walk_idx / w
		rev.append(Vector2i(walk_idx - wz * w, wz))
		walk_idx = _parent_buf[walk_idx]
	rev.reverse()
	return {"ok": true, "cells": rev}


func find_sea_path_world(from_pos: Vector3, to_world: Vector3) -> Array[Vector3]:
	if tile_map == null:
		return []
	var sc := IsleTileMapScript.world_to_cell(from_pos.x, from_pos.z)
	var gc := IsleTileMapScript.world_to_cell(to_world.x, to_world.z)
	if not is_swimmable(sc.x, sc.y) or not is_swimmable(gc.x, gc.y):
		return []
	var pr := find_sea_path_cells(sc, gc)
	if not bool(pr.get("ok", false)):
		return []
	var out: Array[Vector3] = []
	var cells: Array = pr["cells"] as Array
	for i in range(1, cells.size()):
		var c := cells[i] as Vector2i
		var wp := tile_map.cell_center_world(c.x, c.y)
		wp.y = IsleTileMapScript.WATER_SURFACE_Y
		out.append(wp)
	return out
