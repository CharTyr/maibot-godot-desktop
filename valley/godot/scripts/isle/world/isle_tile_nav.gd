extends RefCounted
class_name IsleTileNav
## Fast analytical 2.5D tile A* navigation for the 112x96 ACNH island.
## Zero physics raycast baking; supports incremental patch_acre(), ramp/bridge traversal,
## tool-gated edges (vaulting pole across 1-tile river, ladder across +/-1 cliff tier),
## and strict exact-cell reachability checks (never auto-snaps blocked doorways!).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

const DIRS_4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const DIRS_DIAG := [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

var tile_map: IsleTileMapScript
var _walkable_bits: PackedByteArray = PackedByteArray()
var last_patch_ms: float = 0.0
var built_revision: int = -1
var _built_nav_revision: int = -1
var _synced_acre_revs: PackedInt32Array = PackedInt32Array()
var _dirty_acres: Dictionary = {} # Vector2i -> true


func setup(p_tile_map: IsleTileMapScript) -> void:
	tile_map = p_tile_map
	rebuild_all()


func mark_acres_dirty(acres: Array) -> void:
	for a in acres:
		if a is Vector2i:
			_dirty_acres[a as Vector2i] = true


func rebuild_all() -> float:
	var t0 := Time.get_ticks_usec()
	_walkable_bits.resize(IsleTileMapScript.CELL_COUNT)
	if tile_map == null:
		_walkable_bits.fill(0)
		return 0.0
	for cz in range(IsleTileMapScript.HEIGHT):
		for cx in range(IsleTileMapScript.WIDTH):
			_walkable_bits[IsleTileMapScript.idx(cx, cz)] = 1 if tile_map.get_walkable_land(cx, cz) else 0
	_dirty_acres.clear()
	built_revision = tile_map.terrain_revision
	_built_nav_revision = tile_map.nav_revision
	_synced_acre_revs = tile_map._acre_nav_revs.duplicate()
	last_patch_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	return last_patch_ms


func _ensure_synced() -> void:
	## Auto-syncs dirty acres whenever blocking placements or terrain mutated on tile_map.
	## Guarantees A* pathfinding NEVER routes through newly placed houses, tents, or furniture!
	if tile_map == null:
		return
	if _walkable_bits.size() != IsleTileMapScript.CELL_COUNT:
		rebuild_all()
		return
	if _built_nav_revision == tile_map.nav_revision and built_revision == tile_map.terrain_revision:
		return
	var map_revs := tile_map._acre_nav_revs
	var total_acres := IsleTileMapScript.ACRES_X * IsleTileMapScript.ACRES_Z
	if map_revs.size() != total_acres or _synced_acre_revs.size() != total_acres:
		rebuild_all()
		return
	var dirty_count := 0
	for i in range(total_acres):
		if map_revs[i] > _synced_acre_revs[i]:
			dirty_count += 1
	if dirty_count == 0:
		# Full revision jump (e.g. direct terrain_revision += 1 in island gen) -> full rebuild
		if built_revision != tile_map.terrain_revision:
			rebuild_all()
			return
		_built_nav_revision = tile_map.nav_revision
		return
	if dirty_count > 10:
		rebuild_all()
		return
	for az in range(IsleTileMapScript.ACRES_Z):
		for ax in range(IsleTileMapScript.ACRES_X):
			var idx_a := az * IsleTileMapScript.ACRES_X + ax
			if map_revs[idx_a] > _synced_acre_revs[idx_a]:
				patch_acre(ax, az, false)
				_synced_acre_revs[idx_a] = map_revs[idx_a]
	built_revision = tile_map.terrain_revision
	_built_nav_revision = tile_map.nav_revision


func patch_acre(ax: int, az: int, advance_revision: bool = true) -> float:
	if tile_map == null:
		return 0.0
	var t0 := Time.get_ticks_usec()
	var x0 := maxi(0, ax * IsleTileMapScript.ACRE_SIZE - 1)
	var z0 := maxi(0, az * IsleTileMapScript.ACRE_SIZE - 1)
	var x1 := mini(IsleTileMapScript.WIDTH, (ax + 1) * IsleTileMapScript.ACRE_SIZE + 1)
	var z1 := mini(IsleTileMapScript.HEIGHT, (az + 1) * IsleTileMapScript.ACRE_SIZE + 1)
	for cz in range(z0, z1):
		for cx in range(x0, x1):
			_walkable_bits[IsleTileMapScript.idx(cx, cz)] = 1 if tile_map.get_walkable_land(cx, cz) else 0
	_dirty_acres.erase(Vector2i(ax, az))
	if advance_revision and _dirty_acres.is_empty():
		built_revision = tile_map.terrain_revision
		_built_nav_revision = tile_map.nav_revision
		if tile_map._acre_nav_revs.size() == IsleTileMapScript.ACRES_X * IsleTileMapScript.ACRES_Z:
			if _synced_acre_revs.size() != tile_map._acre_nav_revs.size():
				_synced_acre_revs = tile_map._acre_nav_revs.duplicate()
			else:
				var idx_a := az * IsleTileMapScript.ACRES_X + ax
				if idx_a >= 0 and idx_a < _synced_acre_revs.size():
					_synced_acre_revs[idx_a] = tile_map._acre_nav_revs[idx_a]
	last_patch_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	return last_patch_ms


func patch_acres(acres: Array) -> float:
	var total_ms := 0.0
	mark_acres_dirty(acres)
	for a in acres:
		if a is Vector2i:
			var av := a as Vector2i
			total_ms += patch_acre(av.x, av.y, false)
	if tile_map != null and _dirty_acres.is_empty():
		built_revision = tile_map.terrain_revision
		_built_nav_revision = tile_map.nav_revision
		_synced_acre_revs = tile_map._acre_nav_revs.duplicate()
	last_patch_ms = total_ms
	return total_ms


func is_walkable(cx: int, cz: int) -> bool:
	if not IsleTileMapScript.in_bounds(cx, cz):
		return false
	_ensure_synced()
	return _walkable_bits[IsleTileMapScript.idx(cx, cz)] == 1


static func _step_matches_ramp_axis(step: Vector2i, ramp_dir: String) -> bool:
	## Opus G3/#3: Ramps may ONLY be climbed/descended along their declared axis (zero side-climbing!).
	if ramp_dir == "north" or ramp_dir == "south":
		return step.x == 0 and absi(step.y) == 1
	if ramp_dir == "east" or ramp_dir == "west":
		return step.y == 0 and absi(step.x) == 1
	return false


static func can_step_between_cells(tm: IsleTileMapScript, from_c: Vector2i, to_c: Vector2i, allow_ladder: bool = false) -> String:
	## Single authoritative transition rule shared by BOTH A* (IsleTileNav) AND direct movement (IsleMotor)!
	## Enforces ramp cheek walls at ALL heights (blocks side-entry & side-exit, while permitting lateral steps
	## between two side-by-side tiles of the SAME 2-wide staircase!).
	if tm == null:
		return ""
	if from_c == to_c:
		return "walk"
	var step := to_c - from_c
	var r0 := tm.get_ramp_at(from_c.x, from_c.y)
	var r1 := tm.get_ramp_at(to_c.x, to_c.y)
	var h0 := tm.get_height(from_c.x, from_c.y)
	var h1 := tm.get_height(to_c.x, to_c.y)
	var dh := absi(h1 - h0)
	if not r0.is_empty() and r1.is_empty():
		if not _step_matches_ramp_axis(step, String(r0.get("dir", ""))):
			return ""
	elif not r1.is_empty() and r0.is_empty():
		if not _step_matches_ramp_axis(step, String(r1.get("dir", ""))):
			return ""
	elif not r0.is_empty() and not r1.is_empty():
		# Two adjacent ramp cells: allow lateral crossing only if SAME direction & height (2-wide staircase!)
		if String(r0.get("dir", "")) != String(r1.get("dir", "")) or dh != 0:
			return ""
	if dh == 0:
		return "walk"
	if (h0 == 0 and h1 == 1) or (h0 == 1 and h1 == 0):
		return "walk"
	if dh == 1:
		if not r0.is_empty() and _step_matches_ramp_axis(step, String(r0.get("dir", ""))):
			return "walk"
		if not r1.is_empty() and _step_matches_ramp_axis(step, String(r1.get("dir", ""))):
			return "walk"
		if allow_ladder:
			return "ladder"
	return ""


func _can_step_elevation(from_c: Vector2i, to_c: Vector2i, allow_ladder: bool) -> String:
	return can_step_between_cells(tile_map, from_c, to_c, allow_ladder)


func find_path_cells(start_c: Vector2i, goal_c: Vector2i, allow_vault: bool = false, allow_ladder: bool = false, max_expansions: int = 4096) -> Dictionary:
	## Strict A*: NEVER auto-snaps goal_c to another cell. Returns {ok, cells, edges}.
	_ensure_synced()
	if tile_map == null or not is_walkable(start_c.x, start_c.y) or not is_walkable(goal_c.x, goal_c.y):
		return {"ok": false, "cells": [], "edges": []}
	if start_c == goal_c:
		return {"ok": true, "cells": [start_c], "edges": []}

	var open_heap: Array = [[0.0, IsleTileMapScript.idx(start_c.x, start_c.y)]]
	var g_score: Dictionary = {IsleTileMapScript.idx(start_c.x, start_c.y): 0.0}
	var came_from: Dictionary = {}
	var edge_kind: Dictionary = {}
	var closed: Dictionary = {}
	var expansions := 0

	while not open_heap.is_empty() and expansions < max_expansions:
		# Pop lowest f-score item
		var best_i := 0
		var best_f: float = float((open_heap[0] as Array)[0])
		for i in range(1, open_heap.size()):
			var fi: float = float((open_heap[i] as Array)[0])
			if fi < best_f:
				best_f = fi
				best_i = i
		var cur_pair: Array = open_heap[best_i] as Array
		open_heap.remove_at(best_i)
		var cur_idx: int = int(cur_pair[1])
		if closed.has(cur_idx):
			continue
		closed[cur_idx] = true
		expansions += 1

		var cx := cur_idx % IsleTileMapScript.WIDTH
		var cz := cur_idx / IsleTileMapScript.WIDTH
		var cur_c := Vector2i(cx, cz)
		if cur_c == goal_c:
			var cells_out: Array[Vector2i] = []
			var edges_out: Array[String] = []
			var walk_idx := cur_idx
			while true:
				cells_out.append(Vector2i(walk_idx % IsleTileMapScript.WIDTH, walk_idx / IsleTileMapScript.WIDTH))
				if not came_from.has(walk_idx):
					break
				edges_out.append(String(edge_kind.get(walk_idx, "walk")))
				walk_idx = int(came_from[walk_idx])
			cells_out.reverse()
			edges_out.reverse()
			return {"ok": true, "cells": cells_out, "edges": edges_out}

		var cur_g: float = float(g_score[cur_idx])

		# 4 cardinal neighbors + optional vault jumps across 1-2 river tiles
		for d in DIRS_4:
			var nc: Vector2i = cur_c + d
			if is_walkable(nc.x, nc.y):
				var ek := _can_step_elevation(cur_c, nc, allow_ladder)
				if not ek.is_empty():
					var n_idx := IsleTileMapScript.idx(nc.x, nc.y)
					if not closed.has(n_idx):
						var step_cost := 1.0 if ek == "walk" else 2.6
						var cand_g := cur_g + step_cost
						if not g_score.has(n_idx) or cand_g < float(g_score[n_idx]):
							g_score[n_idx] = cand_g
							came_from[n_idx] = cur_idx
							edge_kind[n_idx] = ek
							var h_est := float(absi(goal_c.x - nc.x) + absi(goal_c.y - nc.y))
							open_heap.append([cand_g + h_est, n_idx])
			elif allow_vault and tile_map.is_freshwater_cell(nc.x, nc.y):
				# Vaulting pole jumps across 1 or 2 freshwater tiles onto same-height dry land
				for span in [2, 3]:
					var land_c: Vector2i = cur_c + d * span
					if not is_walkable(land_c.x, land_c.y):
						continue
					if tile_map.get_height(land_c.x, land_c.y) != tile_map.get_height(cur_c.x, cur_c.y):
						continue
					var all_water := true
					for k in range(1, span):
						var mid_c: Vector2i = cur_c + d * k
						if not tile_map.is_freshwater_cell(mid_c.x, mid_c.y):
							all_water = false
							break
					if not all_water:
						continue
					var l_idx := IsleTileMapScript.idx(land_c.x, land_c.y)
					if not closed.has(l_idx):
						var cand_g := cur_g + float(span) + 1.8
						if not g_score.has(l_idx) or cand_g < float(g_score[l_idx]):
							g_score[l_idx] = cand_g
							came_from[l_idx] = cur_idx
							edge_kind[l_idx] = "vault"
							var h_est := float(absi(goal_c.x - land_c.x) + absi(goal_c.y - land_c.y))
							open_heap.append([cand_g + h_est, l_idx])
					break

		# Safe diagonal steps (only when both orthogonal flanking cells are walkable & same height)
		for dd in DIRS_DIAG:
			var nc: Vector2i = cur_c + dd
			if not is_walkable(nc.x, nc.y):
				continue
			var fl_a := Vector2i(cur_c.x + dd.x, cur_c.y)
			var fl_b := Vector2i(cur_c.x, cur_c.y + dd.y)
			if not is_walkable(fl_a.x, fl_a.y) or not is_walkable(fl_b.x, fl_b.y):
				continue
			if _can_step_elevation(cur_c, nc, false) != "walk":
				continue
			if _can_step_elevation(cur_c, fl_a, false) != "walk" or _can_step_elevation(cur_c, fl_b, false) != "walk":
				continue
			var n_idx := IsleTileMapScript.idx(nc.x, nc.y)
			if closed.has(n_idx):
				continue
			var cand_g := cur_g + 1.414
			if not g_score.has(n_idx) or cand_g < float(g_score[n_idx]):
				g_score[n_idx] = cand_g
				came_from[n_idx] = cur_idx
				edge_kind[n_idx] = "walk"
				var h_est := float(absi(goal_c.x - nc.x) + absi(goal_c.y - nc.y))
				open_heap.append([cand_g + h_est, n_idx])

	return {"ok": false, "cells": [], "edges": []}


func find_path_world(from_world: Vector3, to_world: Vector3, allow_vault: bool = false, allow_ladder: bool = false) -> Dictionary:
	var c0 := IsleTileMapScript.world_to_cell(from_world.x, from_world.z)
	var c1 := IsleTileMapScript.world_to_cell(to_world.x, to_world.z)
	var res := find_path_cells(c0, c1, allow_vault, allow_ladder)
	if not bool(res.get("ok", false)):
		return {"ok": false, "waypoints": [], "edges": []}
	var wps: Array[Vector3] = []
	var cells: Array = res["cells"] as Array
	for i in range(cells.size()):
		var c: Vector2i = cells[i] as Vector2i
		if i == cells.size() - 1:
			var ty := tile_map.world_surface_y(to_world.x, to_world.z)
			wps.append(Vector3(to_world.x, ty, to_world.z))
		else:
			wps.append(tile_map.cell_center_world(c.x, c.y))
	return {"ok": true, "waypoints": wps, "cells": cells, "edges": res["edges"]}
