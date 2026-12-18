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


func rebuild(p_tile_map: IsleTileMapScript, p_tile_nav: IsleTileNavScript = null) -> void:
	tile_map = p_tile_map
	_swim_bits.resize(IsleTileMapScript.WIDTH * IsleTileMapScript.HEIGHT)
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
	if tile_map.landmarks.has("pier_cell"):
		var pa: Array = tile_map.landmarks["pier_cell"] as Array
		if pa.size() >= 2:
			pier_r = Rect2i(int(pa[0]) - 1, int(pa[1]) - 1, 5, 3)

	# 1. Mark swimmable SEA cells (strictly >=2 cells inside map border, excluding bridges/airport dock/pier)
	for cz in range(2, IsleTileMapScript.HEIGHT - 2):
		for cx in range(2, IsleTileMapScript.WIDTH - 2):
			if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.SEA:
				continue
			if tile_map.is_bridge_cell(cx, cz):
				continue
			if abs(cx - airport_c.x) <= 3 and abs(cz - airport_c.y) <= 3:
				continue
			if pier_r.has_point(Vector2i(cx, cz)):
				continue
			_swim_bits[cz * IsleTileMapScript.WIDTH + cx] = 1

	# 2. Mark valid BEACH entry & exit cells (4-adjacent to _swim_bits AND strictly walkable in tile_nav!)
	for cz in range(2, IsleTileMapScript.HEIGHT - 2):
		for cx in range(2, IsleTileMapScript.WIDTH - 2):
			if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.BEACH:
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
	return is_swimmable(c.x, c.y)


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
	for lc_v in _entry_cells.keys():
		var lc := lc_v as Vector2i
		var d2 := (lc.x - from_c.x) * (lc.x - from_c.x) + (lc.y - from_c.y) * (lc.y - from_c.y)
		if d2 < best_d2:
			best_d2 = d2
			best = lc
	return best


func find_nearest_exit_for_sea_cell(sea_c: Vector2i, max_steps: int = 24) -> Dictionary:
	## BFS through `_swim_bits` to find the closest swimmable shore cell & its walkable BEACH exit cell.
	var direct := get_exit_land_cell(sea_c)
	if direct.x >= 0:
		return {"ok": true, "sea_cell": sea_c, "land_cell": direct}
	var visited: Dictionary = {sea_c: true}
	var queue: Array[Vector2i] = [sea_c]
	var depth: Dictionary = {sea_c: 0}
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var cd := int(depth.get(cur, 0))
		if cd >= max_steps:
			continue
		for d: Vector2i in DIRS_4:
			var nxt := cur + d
			if visited.has(nxt) or not is_swimmable(nxt.x, nxt.y):
				continue
			visited[nxt] = true
			depth[nxt] = cd + 1
			var ex := get_exit_land_cell(nxt)
			if ex.x >= 0:
				return {"ok": true, "sea_cell": nxt, "land_cell": ex}
			queue.append(nxt)
	return {"ok": false, "sea_cell": Vector2i(-1, -1), "land_cell": Vector2i(-1, -1)}


func find_sea_path_cells(start_c: Vector2i, goal_c: Vector2i, max_expansions: int = 1024) -> Dictionary:
	if not is_swimmable(start_c.x, start_c.y) or not is_swimmable(goal_c.x, goal_c.y):
		return {"ok": false, "cells": []}
	if start_c == goal_c:
		return {"ok": true, "cells": [start_c]}
	var parent: Dictionary = {start_c: start_c}
	var queue: Array[Vector2i] = [start_c]
	var head := 0
	var expanded := 0
	var found := false
	while head < queue.size() and expanded < max_expansions:
		var cur := queue[head]
		head += 1
		expanded += 1
		if cur == goal_c:
			found = true
			break
		for d: Vector2i in DIRS_4:
			var nxt := cur + d
			if parent.has(nxt) or not is_swimmable(nxt.x, nxt.y):
				continue
			parent[nxt] = cur
			queue.append(nxt)
	if not found:
		return {"ok": false, "cells": []}
	var rev: Array[Vector2i] = []
	var walk := goal_c
	while walk != start_c:
		rev.append(walk)
		walk = parent[walk] as Vector2i
	rev.append(start_c)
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
