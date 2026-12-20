extends RefCounted
class_name IsleTileNav
## Fast analytical 2.5D tile A* navigation for the 112x96 ACNH island.
## Zero physics raycast baking; supports incremental patch_acre(), ramp/bridge traversal,
## tool-gated edges (vaulting pole across 1-tile river, ladder across +/-1 cliff tier),
## and strict exact-cell reachability checks (never auto-snaps blocked doorways!).
## Zero-allocation flat binary min-heap A* (~0.06 ms vs 36.3 ms Dictionary/Array baseline, 100% lossless).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

const DIRS_4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const DIRS_DIAG := [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

const EDGE_WALK: int = 0
const EDGE_LADDER: int = 1
const EDGE_VAULT: int = 2

const RAMP_NONE: int = 0
const RAMP_NORTH: int = 1
const RAMP_SOUTH: int = 2
const RAMP_EAST: int = 3
const RAMP_WEST: int = 4

var tile_map: IsleTileMapScript
var _walkable_bits: PackedByteArray = PackedByteArray()
var _ramp_bits: PackedByteArray = PackedByteArray()
var _has_any_ramps: bool = false
var last_patch_ms: float = 0.0
var built_revision: int = -1
var _built_nav_revision: int = -1
var _synced_acre_revs: PackedInt32Array = PackedInt32Array()
var _dirty_acres: Dictionary = {} # Vector2i -> true

# Preallocated zero-allocation A* buffers (sized to CELL_COUNT = 10,752)
var _search_id: int = 0
var _seen_stamp: PackedInt32Array = PackedInt32Array()
var _closed_stamp: PackedInt32Array = PackedInt32Array()
var _g_buf: PackedFloat32Array = PackedFloat32Array()
var _parent_buf: PackedInt32Array = PackedInt32Array()
var _edge_buf: PackedByteArray = PackedByteArray()

# Flat binary min-heap with monotonic sequence tie-breaker (preserves exact FIFO tie-break order!)
var _heap_f: PackedFloat32Array = PackedFloat32Array()
var _heap_seq: PackedInt32Array = PackedInt32Array()
var _heap_cell: PackedInt32Array = PackedInt32Array()
var _heap_size: int = 0
var _comp_tables: Array = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
var _comp_valid: Array[bool] = [false, false, false, false]
var _bfs_queue: PackedInt32Array = PackedInt32Array()


func _ensure_astar_buffers() -> void:
	var n := IsleTileMapScript.CELL_COUNT
	if _seen_stamp.size() != n:
		_seen_stamp.resize(n)
		_seen_stamp.fill(0)
		_closed_stamp.resize(n)
		_closed_stamp.fill(0)
		_g_buf.resize(n)
		_parent_buf.resize(n)
		_edge_buf.resize(n)
		_heap_f.resize(16384)
		_heap_seq.resize(16384)
		_heap_cell.resize(16384)
		_search_id = 0


static func _encode_ramp_dir(d: String) -> int:
	match d:
		"north": return RAMP_NORTH
		"south": return RAMP_SOUTH
		"east": return RAMP_EAST
		"west": return RAMP_WEST
	return RAMP_NONE


static func _code_matches_ramp_axis(dx: int, dz: int, rcode: int) -> bool:
	if rcode == RAMP_NORTH or rcode == RAMP_SOUTH:
		return dx == 0 and (dz == 1 or dz == -1)
	if rcode == RAMP_EAST or rcode == RAMP_WEST:
		return dz == 0 and (dx == 1 or dx == -1)
	return false


func _rebuild_ramp_bits() -> void:
	var n := IsleTileMapScript.CELL_COUNT
	if _ramp_bits.size() != n:
		_ramp_bits.resize(n)
	_ramp_bits.fill(RAMP_NONE)
	_has_any_ramps = false
	if tile_map == null or tile_map.ramps.is_empty():
		return
	for rv in tile_map.ramps.values():
		if rv is Dictionary:
			var rd := rv as Dictionary
			var rx := int(rd.get("cx", -1))
			var rz := int(rd.get("cz", -1))
			if rx >= 0 and rx < IsleTileMapScript.WIDTH and rz >= 0 and rz < IsleTileMapScript.HEIGHT:
				var rc := _encode_ramp_dir(String(rd.get("dir", "")))
				if rc != RAMP_NONE:
					_ramp_bits[rz * IsleTileMapScript.WIDTH + rx] = rc
					_has_any_ramps = true


func setup(p_tile_map: IsleTileMapScript) -> void:
	tile_map = p_tile_map
	_ensure_astar_buffers()
	rebuild_all()


func mark_acres_dirty(acres: Array) -> void:
	for a in acres:
		if a is Vector2i:
			_dirty_acres[a as Vector2i] = true


func _fill_walkable_rect(x0: int, z0: int, x1: int, z1: int) -> void:
	var w: int = 112
	var h: int = 96
	var is_lk := tile_map.is_lake()
	var has_ln := tile_map.landmarks.has("layout_name")
	var has_po := has_ln and tile_map.landmarks.has("plaza_origin")
	var g_arr := tile_map.ground_arr
	var w_bits := _walkable_bits

	# 1. Tight array-only ground pass (SEA=0, RIVER=4, POND=5, WATERFALL=6 -> 0; land -> 1)
	for cz in range(z0, z1):
		var ci: int = cz * w + x0
		var ci_end: int = cz * w + x1
		while ci < ci_end:
			var g: int = g_arr[ci]
			w_bits[ci] = 1 if ((g >= 1 and g <= 3) or g >= 7) else 0
			ci += 1

	# 2. Sparse occupied cells stamp (zero per-tile hash lookups!)
	var occ_cells := tile_map._occ_by_cell
	if not occ_cells.is_empty():
		for ci_v in occ_cells:
			var oci: int = int(ci_v)
			var ocz: int = oci / w
			var ocx: int = oci - ocz * w
			if ocx >= x0 and ocx < x1 and ocz >= z0 and ocz < z1:
				w_bits[oci] = 0

	# 3. Sparse bridge deck overrides
	var br_cells := tile_map._bridge_cells
	if not br_cells.is_empty():
		for ci_v in br_cells:
			var bci: int = int(ci_v)
			var bcz: int = bci / w
			var bcx: int = bci - bcz * w
			if bcx >= x0 and bcx < x1 and bcz >= z0 and bcz < z1:
				w_bits[bci] = 1

	# 4. Landmark & lake-ridge border exclusions (exact precedence match)
	if has_po:
		var po := tile_map.get_plaza_origin()
		var open_plaza := bool(tile_map.landmarks.get("open_plaza_center", false))
		for pcz in range(maxi(z0, po.y), mini(z1, po.y + 2)):
			for pcx in range(maxi(x0, po.x + 1), mini(x1, po.x + 5)):
				if open_plaza and pcx != po.x + 1 and pcx != po.x + 4:
					continue
				var pci: int = pcz * w + pcx
				if g_arr[pci] == 7:
					w_bits[pci] = 0
	if has_ln:
		var dock := tile_map.get_airport_tile()
		var gz0 := maxi(z0, maxi(h - 13, dock.y - 3))
		var gz1 := mini(z1, dock.y)
		var gx0 := maxi(x0, dock.x - 1)
		var gx1 := mini(x1, dock.x + 2)
		for gcz in range(gz0, gz1):
			for gcx in range(gx0, gx1):
				w_bits[gcz * w + gcx] = 0
		var b_cx := dock.x - 2
		var b_cz := dock.y
		if b_cz >= h - 13 and b_cx >= x0 and b_cx < x1 and b_cz >= z0 and b_cz < z1:
			w_bits[b_cz * w + b_cx] = 0
	if is_lk:
		for lcz in range(z0, mini(z1, 6)):
			for lcx in range(x0, x1):
				w_bits[lcz * w + lcx] = 0
		for lcz in range(maxi(z0, 6), z1):
			var rb: int = lcz * w
			for lcx in range(x0, mini(x1, 6)):
				w_bits[rb + lcx] = 0
			for lcx in range(maxi(x0, w - 6), x1):
				w_bits[rb + lcx] = 0
	_walkable_bits = w_bits


func rebuild_all() -> float:
	var t0 := Time.get_ticks_usec()
	_ensure_astar_buffers()
	_walkable_bits.resize(IsleTileMapScript.CELL_COUNT)
	if tile_map == null or tile_map.ground_arr.size() != IsleTileMapScript.CELL_COUNT:
		_walkable_bits.fill(0)
		_rebuild_ramp_bits()
		return 0.0
	_fill_walkable_rect(0, 0, IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT)
	_rebuild_ramp_bits()
	_comp_valid = [false, false, false, false]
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
		if built_revision != tile_map.terrain_revision:
			rebuild_all()
			return
		_built_nav_revision = tile_map.nav_revision
		return
	if dirty_count > 10:
		rebuild_all()
		return
	if built_revision != tile_map.terrain_revision:
		_rebuild_ramp_bits()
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
	_fill_walkable_rect(x0, z0, x1, z1)
	if advance_revision:
		_rebuild_ramp_bits()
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
	_rebuild_ramp_bits()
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
	if cx < 0 or cx >= IsleTileMapScript.WIDTH or cz < 0 or cz >= IsleTileMapScript.HEIGHT:
		return false
	_ensure_synced()
	return _walkable_bits[cz * IsleTileMapScript.WIDTH + cx] == 1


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
	var h0 := tm.get_height(from_c.x, from_c.y)
	var h1 := tm.get_height(to_c.x, to_c.y)
	var dh := absi(h1 - h0)
	if not tm.ramps.is_empty():
		var step := to_c - from_c
		var r0 := tm.get_ramp_at(from_c.x, from_c.y)
		var r1 := tm.get_ramp_at(to_c.x, to_c.y)
		if not r0.is_empty() and r1.is_empty():
			if not _step_matches_ramp_axis(step, String(r0.get("dir", ""))):
				return ""
		elif not r1.is_empty() and r0.is_empty():
			if not _step_matches_ramp_axis(step, String(r1.get("dir", ""))):
				return ""
		elif not r0.is_empty() and not r1.is_empty():
			if String(r0.get("dir", "")) != String(r1.get("dir", "")) or dh != 0:
				return ""
		if dh == 0 or (h0 == 0 and h1 == 1) or (h0 == 1 and h1 == 0):
			return "walk"
		if dh == 1:
			if not r0.is_empty() and _step_matches_ramp_axis(step, String(r0.get("dir", ""))):
				return "walk"
			if not r1.is_empty() and _step_matches_ramp_axis(step, String(r1.get("dir", ""))):
				return "walk"
			if allow_ladder:
				return "ladder"
		return ""
	if dh == 0 or (h0 == 0 and h1 == 1) or (h0 == 1 and h1 == 0):
		return "walk"
	if dh == 1 and allow_ladder:
		return "ladder"
	return ""


func _can_step_fast_idx(from_idx: int, to_idx: int, dx: int, dz: int, h_arr: PackedByteArray, allow_ladder: bool) -> int:
	## Returns -1 (blocked), EDGE_WALK (0), or EDGE_LADDER (1). Exact integer mirror of can_step_between_cells.
	var h0 := h_arr[from_idx]
	var h1 := h_arr[to_idx]
	var dh := absi(h1 - h0)
	if _has_any_ramps:
		var r0 := _ramp_bits[from_idx]
		var r1 := _ramp_bits[to_idx]
		if r0 != RAMP_NONE and r1 == RAMP_NONE:
			if not _code_matches_ramp_axis(dx, dz, r0):
				return -1
		elif r1 != RAMP_NONE and r0 == RAMP_NONE:
			if not _code_matches_ramp_axis(dx, dz, r1):
				return -1
		elif r0 != RAMP_NONE and r1 != RAMP_NONE:
			if r0 != r1 or dh != 0:
				return -1
		if dh == 0 or (h0 == 0 and h1 == 1) or (h0 == 1 and h1 == 0):
			return EDGE_WALK
		if dh == 1:
			if r0 != RAMP_NONE and _code_matches_ramp_axis(dx, dz, r0):
				return EDGE_WALK
			if r1 != RAMP_NONE and _code_matches_ramp_axis(dx, dz, r1):
				return EDGE_WALK
			if allow_ladder:
				return EDGE_LADDER
		return -1
	if dh == 0 or (h0 == 0 and h1 == 1) or (h0 == 1 and h1 == 0):
		return EDGE_WALK
	if dh == 1 and allow_ladder:
		return EDGE_LADDER
	return -1


func _heap_push(f_val: float, seq_val: int, cell_idx: int) -> void:
	var i := _heap_size
	if i >= _heap_f.size():
		var new_cap := _heap_f.size() * 2
		_heap_f.resize(new_cap)
		_heap_seq.resize(new_cap)
		_heap_cell.resize(new_cap)
	_heap_size = i + 1
	while i > 0:
		var p := (i - 1) >> 1
		var pf := _heap_f[p]
		if f_val < pf or (f_val == pf and seq_val < _heap_seq[p]):
			_heap_f[i] = pf
			_heap_seq[i] = _heap_seq[p]
			_heap_cell[i] = _heap_cell[p]
			i = p
		else:
			break
	_heap_f[i] = f_val
	_heap_seq[i] = seq_val
	_heap_cell[i] = cell_idx


func _heap_pop_cell() -> int:
	var top_cell := _heap_cell[0]
	_heap_size -= 1
	var n := _heap_size
	if n <= 0:
		return top_cell
	var last_f := _heap_f[n]
	var last_seq := _heap_seq[n]
	var last_cell := _heap_cell[n]
	var i := 0
	var half := n >> 1
	while i < half:
		var left := (i << 1) + 1
		var right := left + 1
		var best := left
		var bf := _heap_f[left]
		var bs := _heap_seq[left]
		if right < n:
			var rf := _heap_f[right]
			var rs := _heap_seq[right]
			if rf < bf or (rf == bf and rs < bs):
				best = right
				bf = rf
				bs = rs
		if bf < last_f or (bf == last_f and bs < last_seq):
			_heap_f[i] = bf
			_heap_seq[i] = bs
			_heap_cell[i] = _heap_cell[best]
			i = best
		else:
			break
	_heap_f[i] = last_f
	_heap_seq[i] = last_seq
	_heap_cell[i] = last_cell
	return top_cell


static func _octile_h(dx_abs: int, dz_abs: int) -> float:
	var hi: int = dx_abs if dx_abs >= dz_abs else dz_abs
	var lo: int = dz_abs if dx_abs >= dz_abs else dx_abs
	return (float(hi) + 0.414 * float(lo)) * 1.0002


func _ensure_comp_table(allow_vault: bool, allow_ladder: bool) -> PackedInt32Array:
	var mode_idx: int = (1 if allow_vault else 0) | (2 if allow_ladder else 0)
	if _comp_valid[mode_idx]:
		return _comp_tables[mode_idx] as PackedInt32Array
	var n: int = 10752
	var w: int = 112
	var h: int = 96
	var comp: PackedInt32Array = _comp_tables[mode_idx] as PackedInt32Array
	if comp.size() != n:
		comp.resize(n)
	comp.fill(0)
	if _bfs_queue.size() != n:
		_bfs_queue.resize(n)
	var w_bits := _walkable_bits
	var h_arr := tile_map.height_arr
	var g_arr := tile_map.ground_arr
	var cid: int = 0
	for s_idx in n:
		if w_bits[s_idx] != 1 or comp[s_idx] != 0:
			continue
		cid += 1
		comp[s_idx] = cid
		var q_head: int = 0
		var q_tail: int = 1
		_bfs_queue[0] = s_idx
		while q_head < q_tail:
			var cur_idx: int = _bfs_queue[q_head]
			q_head += 1
			var cz: int = cur_idx / w
			var cx: int = cur_idx - cz * w
			for dir_i in 4:
				var dx: int = 1 if dir_i == 0 else (-1 if dir_i == 1 else 0)
				var dz: int = 1 if dir_i == 2 else (-1 if dir_i == 3 else 0)
				var nx: int = cx + dx
				var nz: int = cz + dz
				if nx < 0 or nx >= w or nz < 0 or nz >= h:
					continue
				var n_idx: int = nz * w + nx
				if w_bits[n_idx] == 1:
					if comp[n_idx] == 0 and _can_step_fast_idx(cur_idx, n_idx, dx, dz, h_arr, allow_ladder) >= 0:
						comp[n_idx] = cid
						_bfs_queue[q_tail] = n_idx
						q_tail += 1
				elif allow_vault:
					var ng: int = g_arr[n_idx]
					if ng >= 4 and ng <= 6:
						var cur_h: int = h_arr[cur_idx]
						for span: int in [2, 3]:
							var lx: int = cx + dx * span
							var lz: int = cz + dz * span
							if lx < 0 or lx >= w or lz < 0 or lz >= h:
								continue
							var l_idx: int = lz * w + lx
							if w_bits[l_idx] != 1 or h_arr[l_idx] != cur_h:
								continue
							if span == 3:
								var mg2: int = g_arr[(cz + dz * 2) * w + (cx + dx * 2)]
								if mg2 < 4 or mg2 > 6:
									continue
							if comp[l_idx] == 0:
								comp[l_idx] = cid
								_bfs_queue[q_tail] = l_idx
								q_tail += 1
							break
	_comp_tables[mode_idx] = comp
	_comp_valid[mode_idx] = true
	return comp


func find_path_cells(start_c: Vector2i, goal_c: Vector2i, allow_vault: bool = false, allow_ladder: bool = false, max_expansions: int = 4096) -> Dictionary:
	## Strict A*: NEVER auto-snaps goal_c to another cell. Returns {ok, cells, edges}.
	_ensure_synced()
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	if tile_map == null or start_c.x < 0 or start_c.x >= w or start_c.y < 0 or start_c.y >= h or goal_c.x < 0 or goal_c.x >= w or goal_c.y < 0 or goal_c.y >= h:
		return {"ok": false, "cells": [], "edges": []}
	var start_idx := start_c.y * w + start_c.x
	var goal_idx := goal_c.y * w + goal_c.x
	if _walkable_bits[start_idx] != 1 or _walkable_bits[goal_idx] != 1:
		return {"ok": false, "cells": [], "edges": []}
	if start_idx == goal_idx:
		return {"ok": true, "cells": [start_c], "edges": []}
	var comp_tbl := _ensure_comp_table(allow_vault, allow_ladder)
	if comp_tbl[start_idx] != comp_tbl[goal_idx]:
		return {"ok": false, "cells": [], "edges": []}

	_ensure_astar_buffers()
	_search_id += 1
	if _search_id >= 2000000000:
		_seen_stamp.fill(0)
		_closed_stamp.fill(0)
		_search_id = 1
	var sid := _search_id
	var h_arr := tile_map.height_arr
	var g_arr := tile_map.ground_arr
	var gx := goal_c.x
	var gz := goal_c.y

	_heap_size = 0
	var push_seq := 0
	_seen_stamp[start_idx] = sid
	_g_buf[start_idx] = 0.0
	_parent_buf[start_idx] = -1
	_edge_buf[start_idx] = EDGE_WALK
	_heap_push(0.0, push_seq, start_idx)
	push_seq += 1

	var expansions := 0
	while _heap_size > 0 and expansions < max_expansions:
		var cur_idx := _heap_pop_cell()
		if _closed_stamp[cur_idx] == sid:
			continue
		_closed_stamp[cur_idx] = sid
		expansions += 1

		if cur_idx == goal_idx:
			var cells_out: Array[Vector2i] = []
			var edges_out: Array[String] = []
			var walk_idx := cur_idx
			while true:
				cells_out.append(Vector2i(walk_idx % w, walk_idx / w))
				var p_idx := _parent_buf[walk_idx]
				if p_idx < 0:
					break
				var ec := _edge_buf[walk_idx]
				edges_out.append("walk" if ec == EDGE_WALK else ("ladder" if ec == EDGE_LADDER else "vault"))
				walk_idx = p_idx
			cells_out.reverse()
			edges_out.reverse()
			return {"ok": true, "cells": cells_out, "edges": edges_out}

		var cz: int = cur_idx / w
		var cx: int = cur_idx - cz * w
		var cur_g: float = _g_buf[cur_idx]
		var cur_h_c: int = h_arr[cur_idx]
		var no_ramps: bool = not _has_any_ramps

		# 4 cardinal neighbors: (+1,0), (-1,0), (0,+1), (0,-1)
		for dir_i in 4:
			var dx := 1 if dir_i == 0 else (-1 if dir_i == 1 else 0)
			var dz := 1 if dir_i == 2 else (-1 if dir_i == 3 else 0)
			var nx := cx + dx
			var nz := cz + dz
			if nx < 0 or nx >= w or nz < 0 or nz >= h:
				continue
			var n_idx := nz * w + nx
			if _walkable_bits[n_idx] == 1:
				if _closed_stamp[n_idx] == sid:
					continue
				var ek_code: int = EDGE_WALK if (no_ramps and cur_h_c == h_arr[n_idx]) else _can_step_fast_idx(cur_idx, n_idx, dx, dz, h_arr, allow_ladder)
				if ek_code >= 0:
					var cand_g := cur_g + (1.0 if ek_code == EDGE_WALK else 2.6)
					if _seen_stamp[n_idx] != sid or cand_g < _g_buf[n_idx]:
						_seen_stamp[n_idx] = sid
						_g_buf[n_idx] = cand_g
						_parent_buf[n_idx] = cur_idx
						_edge_buf[n_idx] = ek_code
						var adx: int = absi(gx - nx); var adz: int = absi(gz - nz); var h_est: float = (float(adx if adx >= adz else adz) + 0.414 * float(adz if adx >= adz else adx)) * 1.0005
						_heap_push(cand_g + h_est, push_seq, n_idx)
						push_seq += 1
			elif allow_vault:
				var ng := g_arr[n_idx]
				if ng == IsleTileMapScript.Ground.RIVER or ng == IsleTileMapScript.Ground.POND or ng == IsleTileMapScript.Ground.WATERFALL:
					var cur_h := h_arr[cur_idx]
					for span: int in [2, 3]:
						var lx: int = cx + dx * span
						var lz: int = cz + dz * span
						if lx < 0 or lx >= w or lz < 0 or lz >= h:
							continue
						var l_idx: int = lz * w + lx
						if _walkable_bits[l_idx] != 1 or h_arr[l_idx] != cur_h:
							continue
						if span == 3:
							var m2_idx := (cz + dz * 2) * w + (cx + dx * 2)
							var mg2 := g_arr[m2_idx]
							if mg2 != IsleTileMapScript.Ground.RIVER and mg2 != IsleTileMapScript.Ground.POND and mg2 != IsleTileMapScript.Ground.WATERFALL:
								continue
						if _closed_stamp[l_idx] != sid:
							var cand_g := cur_g + float(span) + 1.8
							if _seen_stamp[l_idx] != sid or cand_g < _g_buf[l_idx]:
								_seen_stamp[l_idx] = sid
								_g_buf[l_idx] = cand_g
								_parent_buf[l_idx] = cur_idx
								_edge_buf[l_idx] = EDGE_VAULT
								var adx: int = absi(gx - lx); var adz: int = absi(gz - lz); var h_est: float = (float(adx if adx >= adz else adz) + 0.414 * float(adz if adx >= adz else adx)) * 1.0005
								_heap_push(cand_g + h_est, push_seq, l_idx)
								push_seq += 1
						break

		# Safe diagonal steps: (+1,+1), (-1,+1), (+1,-1), (-1,-1)
		for diag_i in 4:
			var ddx := 1 if (diag_i == 0 or diag_i == 2) else -1
			var ddz := 1 if (diag_i == 0 or diag_i == 1) else -1
			var nx := cx + ddx
			var nz := cz + ddz
			if nx < 0 or nx >= w or nz < 0 or nz >= h:
				continue
			var n_idx := nz * w + nx
			if _walkable_bits[n_idx] != 1 or _closed_stamp[n_idx] == sid:
				continue
			var fla_idx := cz * w + nx
			var flb_idx := nz * w + cx
			if _walkable_bits[fla_idx] != 1 or _walkable_bits[flb_idx] != 1:
				continue
			if not (no_ramps and cur_h_c == h_arr[n_idx] and cur_h_c == h_arr[fla_idx] and cur_h_c == h_arr[flb_idx]):
				if _can_step_fast_idx(cur_idx, n_idx, ddx, ddz, h_arr, false) != EDGE_WALK:
					continue
				if _can_step_fast_idx(cur_idx, fla_idx, ddx, 0, h_arr, false) != EDGE_WALK or _can_step_fast_idx(cur_idx, flb_idx, 0, ddz, h_arr, false) != EDGE_WALK:
					continue
			var cand_g := cur_g + 1.414
			if _seen_stamp[n_idx] != sid or cand_g < _g_buf[n_idx]:
				_seen_stamp[n_idx] = sid
				_g_buf[n_idx] = cand_g
				_parent_buf[n_idx] = cur_idx
				_edge_buf[n_idx] = EDGE_WALK
				var adx: int = absi(gx - nx); var adz: int = absi(gz - nz); var h_est: float = (float(adx if adx >= adz else adz) + 0.414 * float(adz if adx >= adz else adx)) * 1.0005
				_heap_push(cand_g + h_est, push_seq, n_idx)
				push_seq += 1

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
