extends RefCounted
class_name IsleTileNav
## Fast analytical 2.5D tile A* navigation for the 112x96 ACNH island.
## Zero physics raycast baking; supports incremental patch_acre(), ramp/bridge traversal,
## tool-gated edges (vaulting pole across 1-4 water tiles, ladder across +/-1 cliff tier),
## Nintendo semantic terrain costs (paved-road affinity, flowerbed etiquette, cliff/wall clearance bias),
## single-pass multi-target A*, same-component smart shoreline/edge projection,
## and elevation-/road-/action-preserving any-angle string-pulling!
## Strict exact-cell reachability in find_path_cells() is 100% preserved (never auto-snaps blocked doorways).

const Budget = preload("res://scripts/isle/world/isle_generation_budget.gd")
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

# Nintendo semantic terrain weights (isolated in _cost_buf; NEVER mutates _walkable_bits!)
const COST_DEFAULT_LAND: float = 1.20
const COST_PAVED_ROAD: float = 1.00
const COST_FLOWER_BED: float = 2.95
const COST_EDGE_CLEARANCE_BIAS: float = 0.08
const HEURISTIC_MIN_STEP: float = 1.0005
const SUBTILE_SAFE_MARGIN_M: float = 0.43

var tile_map: IsleTileMapScript
var _walkable_bits: PackedByteArray = PackedByteArray()
var _bridge_bits: PackedByteArray = PackedByteArray()
var _ramp_bits: PackedByteArray = PackedByteArray()
var _cost_buf: PackedFloat32Array = PackedFloat32Array()
var _road_bits: PackedByteArray = PackedByteArray()
var _flower_bits: PackedByteArray = PackedByteArray()
var _has_any_ramps: bool = false
var last_patch_ms: float = 0.0
var built_revision: int = -1
var _built_nav_revision: int = -1
var _built_sem_revision: int = -1
var _built_ramp_revision: int = -1
var _built_reset_epoch: int = -1
var _synced_acre_revs: PackedInt32Array = PackedInt32Array()
var _synced_acre_sem_revs: PackedInt32Array = PackedInt32Array()
var _dirty_acres: Dictionary = {} # Vector2i -> true
var _goal_xs_buf: PackedInt32Array = PackedInt32Array()
var _goal_zs_buf: PackedInt32Array = PackedInt32Array()
var _goal_biases_buf: PackedFloat32Array = PackedFloat32Array()
var _goal_idx_buf: PackedInt32Array = PackedInt32Array()

# Ephemeral 3D collider overhang penalty overlay (cell_idx -> {extra: float, expire_ms: int})
var _temp_cell_penalties: Dictionary = {}

# Preallocated zero-allocation A* buffers (sized to CELL_COUNT = 10,752)
var _search_id: int = 0
var _seen_stamp: PackedInt32Array = PackedInt32Array()
var _closed_stamp: PackedInt32Array = PackedInt32Array()
var _goal_stamp: PackedInt32Array = PackedInt32Array()
var _goal_bias_buf: PackedFloat32Array = PackedFloat32Array()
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
		_goal_stamp.resize(n)
		_goal_stamp.fill(0)
		_goal_bias_buf.resize(n)
		_goal_bias_buf.fill(0.0)
		_g_buf.resize(n)
		_parent_buf.resize(n)
		_edge_buf.resize(n)
		_heap_f.resize(16384)
		_heap_seq.resize(16384)
		_heap_cell.resize(16384)
		_search_id = 0
	if _bridge_bits.size() != n:
		_bridge_bits.resize(n)
		_bridge_bits.fill(0)
	if _cost_buf.size() != n:
		_cost_buf.resize(n)
		_cost_buf.fill(COST_DEFAULT_LAND)
	if _road_bits.size() != n:
		_road_bits.resize(n)
		_road_bits.fill(0)
	if _flower_bits.size() != n:
		_flower_bits.resize(n)
		_flower_bits.fill(0)


static func _encode_ramp_dir(d: String) -> int:
	match d:
		"north": return RAMP_NORTH
		"south": return RAMP_SOUTH
		"east": return RAMP_EAST
		"west": return RAMP_WEST
	return RAMP_NONE


static func _ramp_ascent_dx(rcode: int) -> int:
	if rcode == RAMP_EAST:
		return 1
	if rcode == RAMP_WEST:
		return -1
	return 0


static func _ramp_ascent_dz(rcode: int) -> int:
	if rcode == RAMP_NORTH:
		return -1
	if rcode == RAMP_SOUTH:
		return 1
	return 0


static func _code_matches_ramp_axis(dx: int, dz: int, rcode: int) -> bool:
	if rcode == RAMP_NORTH or rcode == RAMP_SOUTH:
		return dx == 0 and (dz == 1 or dz == -1)
	if rcode == RAMP_EAST or rcode == RAMP_WEST:
		return dz == 0 and (dx == 1 or dx == -1)
	return false


static func _is_delicate_flora_entry(entry: Dictionary) -> bool:
	if entry.is_empty():
		return false
	var k := String(entry.get("kind", "")).to_lower()
	if k in ["flower", "plant", "crop", "flora"]:
		return true
	var did := String(entry.get("def_id", entry.get("item_id", ""))).to_lower()
	if did.begins_with("flower_") or did.begins_with("crop_") or did.begins_with("plant_"):
		return true
	for fl in ["cosmos", "rose", "tulip", "pansy", "hyacinth", "lily", "mum", "windflower", "tomato", "wheat", "pumpkin", "carrot", "potato", "sugarcane"]:
		if did.find(fl) >= 0:
			return true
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


func mark_temp_cell_penalty(cx: int, cz: int, extra_cost: float = 2.6, ttl_ms: int = 5500) -> void:
	if cx < 0 or cx >= IsleTileMapScript.WIDTH or cz < 0 or cz >= IsleTileMapScript.HEIGHT:
		return
	var ci := cz * IsleTileMapScript.WIDTH + cx
	_temp_cell_penalties[ci] = {
		"extra": maxf(0.1, extra_cost),
		"expire_ms": Time.get_ticks_msec() + maxi(250, ttl_ms),
	}


func clear_temp_penalties() -> void:
	_temp_cell_penalties.clear()


func _prune_expired_temp_penalties(now_ms: int) -> bool:
	if _temp_cell_penalties.is_empty():
		return false
	var expired: Array = []
	for ci_k in _temp_cell_penalties.keys():
		var rec: Dictionary = _temp_cell_penalties[ci_k] as Dictionary
		if now_ms >= int(rec.get("expire_ms", 0)):
			expired.append(ci_k)
	for ek in expired:
		_temp_cell_penalties.erase(ek)
	return not _temp_cell_penalties.is_empty()


func _active_temp_penalty(cell_idx: int, now_ms: int) -> float:
	if _temp_cell_penalties.is_empty() or not _temp_cell_penalties.has(cell_idx):
		return 0.0
	var rec: Dictionary = _temp_cell_penalties[cell_idx] as Dictionary
	if now_ms >= int(rec.get("expire_ms", 0)):
		_temp_cell_penalties.erase(cell_idx)
		return 0.0
	return float(rec.get("extra", 0.0))


var _height_snap: PackedByteArray = PackedByteArray()
var _special_surf_bits: PackedByteArray = PackedByteArray()
var _rect_prev_w: PackedByteArray = PackedByteArray()
var _rect_prev_br: PackedByteArray = PackedByteArray()
var _rect_prev_spec: PackedByteArray = PackedByteArray()
var _last_patch_topo_changed: bool = true


func _fill_walkable_rect(x0: int, z0: int, x1: int, z1: int, track_diff: bool = false) -> bool:
	var w: int = 112
	var rect_w: int = x1 - x0
	var rect_h: int = z1 - z0
	var rect_area: int = rect_w * rect_h
	var is_lk := tile_map.is_lake()
	var has_ln := tile_map.landmarks.has("layout_name")
	var has_po := has_ln and tile_map.landmarks.has("plaza_origin")
	var g_arr := tile_map.ground_arr
	var h_arr := tile_map.height_arr
	var w_bits := _walkable_bits
	var br_bits := _bridge_bits
	if _special_surf_bits.size() != IsleTileMapScript.CELL_COUNT:
		_special_surf_bits.resize(IsleTileMapScript.CELL_COUNT)
		_special_surf_bits.fill(0)
	var sp_bits := _special_surf_bits
	var topo_changed: bool = not track_diff
	if track_diff:
		if _height_snap.size() != IsleTileMapScript.CELL_COUNT:
			topo_changed = true
		else:
			if _rect_prev_w.size() < rect_area:
				_rect_prev_w.resize(rect_area)
				_rect_prev_br.resize(rect_area)
				_rect_prev_spec.resize(rect_area)
			var si := 0
			for cz in range(z0, z1):
				var ci: int = cz * w + x0
				var ci_end: int = cz * w + x1
				while ci < ci_end:
					_rect_prev_w[si] = w_bits[ci]
					_rect_prev_br[si] = br_bits[ci]
					_rect_prev_spec[si] = sp_bits[ci]
					si += 1
					ci += 1

	# 1. Tight array-only ground pass (SEA=0, RIVER=4, POND=5, WATERFALL=6 -> 0; land -> 1)
	for cz in range(z0, z1):
		var ci: int = cz * w + x0
		var ci_end: int = cz * w + x1
		while ci < ci_end:
			var g: int = g_arr[ci]
			w_bits[ci] = 1 if ((g >= 1 and g <= 3) or g >= 7) else 0
			br_bits[ci] = 0
			sp_bits[ci] = 0
			ci += 1

	# 2. Sparse occupied cells stamp (direct rect scan for local patches, dict scan for full map!)
	var occ_cells := tile_map._occ_by_cell
	if not occ_cells.is_empty():
		if rect_area < occ_cells.size():
			for cz in range(z0, z1):
				var row_off: int = cz * w
				for cx in range(x0, x1):
					var oci: int = row_off + cx
					if occ_cells.has(oci):
						w_bits[oci] = 0
		else:
			for ci_v in occ_cells:
				var oci: int = int(ci_v)
				var ocz: int = oci / w
				var ocx: int = oci - ocz * w
				if ocx >= x0 and ocx < x1 and ocz >= z0 and ocz < z1:
					w_bits[oci] = 0

	# 2b. Pure-runtime solid obstacle cells (e.g. G10 PlazaCommunityEasel; exact parity with get_walkable_land)
	var rt_blocked := tile_map._runtime_blocked_by_idx
	if not rt_blocked.is_empty():
		for ci_v in rt_blocked:
			var rci: int = int(ci_v)
			var rcz: int = rci / w
			var rcx: int = rci - rcz * w
			if rcx >= x0 and rcx < x1 and rcz >= z0 and rcz < z1:
				w_bits[rci] = 0

	# 3. Sparse bridge deck overrides (also syncs _bridge_bits for symmetric vault & string-pull rail checks!)
	var br_cells := tile_map._bridge_cells
	if not br_cells.is_empty():
		if rect_area < br_cells.size():
			for cz in range(z0, z1):
				var row_off: int = cz * w
				for cx in range(x0, x1):
					var bci: int = row_off + cx
					if br_cells.has(bci):
						w_bits[bci] = 1
						br_bits[bci] = 1
		else:
			for ci_v in br_cells:
				var bci: int = int(ci_v)
				var bcz: int = bci / w
				var bcx: int = bci - bcz * w
				if bcx >= x0 and bcx < x1 and bcz >= z0 and bcz < z1:
					w_bits[bci] = 1
					br_bits[bci] = 1

	# 3b. Walkable 3D voxel decks/bridges/stairs (walkable unless blocked by furniture on the deck!)
	var vox_surfs := tile_map._voxel_surface_by_idx
	if not vox_surfs.is_empty():
		var vox_br := tile_map._voxel_bridge_cells
		for ci_v in vox_surfs:
			var vci: int = int(ci_v)
			var vcz: int = vci / w
			var vcx: int = vci - vcz * w
			if vcx >= x0 and vcx < x1 and vcz >= z0 and vcz < z1:
				if not occ_cells.has(vci) and not rt_blocked.has(vci):
					w_bits[vci] = 1
				if vox_br.has(vci):
					br_bits[vci] = 1
				sp_bits[vci] |= 1
				topo_changed = true

	# 3c. Walkable flat_parapet house rooftop terraces (walkable unless blocked by rooftop furniture or rooftop voxels!)
	var rt_surfs := tile_map._rooftop_surface_by_idx
	if not rt_surfs.is_empty():
		var rt_occ := tile_map._rooftop_occ_by_cell
		for ci_v in rt_surfs:
			var rci: int = int(ci_v)
			var rcz: int = rci / w
			var rcx: int = rci - rcz * w
			if rcx >= x0 and rcx < x1 and rcz >= z0 and rcz < z1:
				w_bits[rci] = 0 if (rt_occ.has(rci) or rt_blocked.has(rci)) else 1
				sp_bits[rci] |= 2
				topo_changed = true

	# 4. Landmark & lake-ridge border exclusions (exact precedence match)
	if has_po and not bool(tile_map.landmarks.get("plaza_props_movable", false)):
		var po := tile_map.get_plaza_origin()
		var open_plaza := bool(tile_map.landmarks.get("open_plaza_center", false))
		for pcz in range(maxi(z0, po.y), mini(z1, po.y + 2)):
			for pcx in range(maxi(x0, po.x + 1), mini(x1, po.x + 5)):
				if open_plaza and pcx != po.x + 1 and pcx != po.x + 4:
					continue
				var pci: int = pcz * w + pcx
				if g_arr[pci] == 7:
					w_bits[pci] = 0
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
	_bridge_bits = br_bits
	_special_surf_bits = sp_bits
	if track_diff and _height_snap.size() == IsleTileMapScript.CELL_COUNT:
		var h_sn := _height_snap
		var si2 := 0
		for cz in range(z0, z1):
			var ci: int = cz * w + x0
			var ci_end: int = cz * w + x1
			while ci < ci_end:
				if not topo_changed:
					if w_bits[ci] != _rect_prev_w[si2] or br_bits[ci] != _rect_prev_br[si2] or sp_bits[ci] != _rect_prev_spec[si2] or h_sn[ci] != h_arr[ci]:
						topo_changed = true
				h_sn[ci] = h_arr[ci]
				si2 += 1
				ci += 1
		_height_snap = h_sn
	return topo_changed


func _fill_cost_rect(x0: int, z0: int, x1: int, z1: int) -> void:
	## Populates Nintendo semantic step weights in [x0..x1, z0..z1] without touching _walkable_bits!
	if tile_map == null:
		return
	var w: int = IsleTileMapScript.WIDTH
	var h: int = IsleTileMapScript.HEIGHT
	var rect_area: int = (x1 - x0) * (z1 - z0)
	_ensure_astar_buffers()
	var g_arr := tile_map.ground_arr
	var h_arr := tile_map.height_arr
	var p_arr := tile_map.path_arr
	var w_bits := _walkable_bits
	var r_bits := _ramp_bits
	var c_buf := _cost_buf
	var rd_bits := _road_bits
	var fl_bits := _flower_bits

	for cz in range(z0, z1):
		var row_off: int = cz * w
		for cx in range(x0, x1):
			var ci: int = row_off + cx
			fl_bits[ci] = 0
			var is_road: bool = (p_arr[ci] != IsleTileMapScript.PathKind.NONE or g_arr[ci] == IsleTileMapScript.Ground.PLAZA or g_arr[ci] == IsleTileMapScript.Ground.AIRPORT_DOCK or _bridge_bits[ci] == 1)
			rd_bits[ci] = 1 if is_road else 0
			c_buf[ci] = COST_PAVED_ROAD if is_road else COST_DEFAULT_LAND

	var gnd_cells := tile_map._ground_by_cell
	if not gnd_cells.is_empty():
		var pl_dict := tile_map.placements
		if rect_area < gnd_cells.size():
			for cz in range(z0, z1):
				var row_off: int = cz * w
				for cx in range(x0, x1):
					var gci: int = row_off + cx
					if gnd_cells.has(gci):
						var pid := String(gnd_cells[gci])
						if String(pl_dict.get(pid, {}).get("item_id", "")).begins_with("fence_gate_"):
							c_buf[gci] += 0.12
						elif pl_dict.has(pid) and _is_delicate_flora_entry(pl_dict[pid] as Dictionary):
							fl_bits[gci] = 1
							c_buf[gci] = COST_FLOWER_BED
		else:
			for ci_v in gnd_cells.keys():
				var gci: int = int(ci_v)
				var gcz: int = gci / w
				var gcx: int = gci - gcz * w
				if gcx >= x0 and gcx < x1 and gcz >= z0 and gcz < z1:
					var pid := String(gnd_cells[ci_v])
					if String(pl_dict.get(pid, {}).get("item_id", "")).begins_with("fence_gate_"):
						c_buf[gci] += 0.12
					elif pl_dict.has(pid) and _is_delicate_flora_entry(pl_dict[pid] as Dictionary):
						fl_bits[gci] = 1
						c_buf[gci] = COST_FLOWER_BED

	# Subtle wall / cliff / shoreline clearance bias on raw grass/sand so residents don't scrape cliff walls
	for cz in range(z0, z1):
		var row_off: int = cz * w
		for cx in range(x0, x1):
			var ci: int = row_off + cx
			if w_bits[ci] != 1 or rd_bits[ci] == 1 or fl_bits[ci] == 1 or r_bits[ci] != RAMP_NONE:
				continue
			var ch: int = h_arr[ci]
			var hugs_edge := false
			if cx > 0:
				var li := ci - 1
				if w_bits[li] != 1 or absi(h_arr[li] - ch) >= 1:
					hugs_edge = true
			if not hugs_edge and cx + 1 < w:
				var ri := ci + 1
				if w_bits[ri] != 1 or absi(h_arr[ri] - ch) >= 1:
					hugs_edge = true
			if not hugs_edge and cz > 0:
				var ui := ci - w
				if w_bits[ui] != 1 or absi(h_arr[ui] - ch) >= 1:
					hugs_edge = true
			if not hugs_edge and cz + 1 < h:
				var di := ci + w
				if w_bits[di] != 1 or absi(h_arr[di] - ch) >= 1:
					hugs_edge = true
			if hugs_edge:
				c_buf[ci] = COST_DEFAULT_LAND + COST_EDGE_CLEARANCE_BIAS

	_cost_buf = c_buf
	_road_bits = rd_bits
	_flower_bits = fl_bits


func rebuild_all() -> float:
	var t0 := Time.get_ticks_usec()
	_ensure_astar_buffers()
	_walkable_bits.resize(IsleTileMapScript.CELL_COUNT)
	if tile_map == null or tile_map.ground_arr.size() != IsleTileMapScript.CELL_COUNT:
		_walkable_bits.fill(0)
		_bridge_bits.fill(0)
		_special_surf_bits.resize(IsleTileMapScript.CELL_COUNT)
		_special_surf_bits.fill(0)
		_cost_buf.fill(COST_DEFAULT_LAND)
		_road_bits.fill(0)
		_flower_bits.fill(0)
		_rebuild_ramp_bits()
		return 0.0
	_fill_walkable_rect(0, 0, IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT, false)
	_height_snap = tile_map.height_arr.duplicate()
	_rebuild_ramp_bits()
	_fill_cost_rect(0, 0, IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT)
	_comp_valid = [false, false, false, false]
	_last_patch_topo_changed = true
	_dirty_acres.clear()
	_built_reset_epoch = tile_map.reset_epoch
	_built_ramp_revision = tile_map.ramp_revision
	built_revision = tile_map.terrain_revision
	_built_nav_revision = tile_map.nav_revision
	_built_sem_revision = tile_map.semantic_revision
	_synced_acre_revs = tile_map._acre_nav_revs.duplicate()
	_synced_acre_sem_revs = tile_map._acre_sem_revs.duplicate()
	last_patch_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	return last_patch_ms


static func _all_acres_synced(synced: PackedInt32Array, target: PackedInt32Array) -> bool:
	var n := target.size()
	if synced.size() != n:
		return false
	for i in range(n):
		if synced[i] != target[i]:
			return false
	return true


func _try_advance_global_revisions() -> void:
	if tile_map == null:
		return
	var nav_all_ok := (_built_ramp_revision == tile_map.ramp_revision and _all_acres_synced(_synced_acre_revs, tile_map._acre_nav_revs))
	var sem_all_ok := _all_acres_synced(_synced_acre_sem_revs, tile_map._acre_sem_revs)
	if nav_all_ok:
		_built_nav_revision = tile_map.nav_revision
	if sem_all_ok:
		_built_sem_revision = tile_map.semantic_revision
	if nav_all_ok and sem_all_ok:
		built_revision = tile_map.terrain_revision


func _ensure_synced() -> void:
	## Auto-syncs dirty acres whenever blocking placements, terrain, paths, ramps, or flowerbeds mutated on tile_map.
	if tile_map == null:
		return
	if _walkable_bits.size() != IsleTileMapScript.CELL_COUNT or _cost_buf.size() != IsleTileMapScript.CELL_COUNT or _bridge_bits.size() != IsleTileMapScript.CELL_COUNT:
		rebuild_all()
		return
	if _built_reset_epoch != tile_map.reset_epoch:
		rebuild_all()
		return
	var nav_clean := (_built_nav_revision == tile_map.nav_revision and _built_ramp_revision == tile_map.ramp_revision)
	var sem_clean := (_built_sem_revision == tile_map.semantic_revision)
	if nav_clean and sem_clean:
		built_revision = tile_map.terrain_revision
		return

	var total_acres := IsleTileMapScript.ACRES_X * IsleTileMapScript.ACRES_Z
	if not nav_clean:
		var map_revs := tile_map._acre_nav_revs
		if map_revs.size() != total_acres or _synced_acre_revs.size() != total_acres:
			rebuild_all()
			return
		var dirty_count := 0
		for i in range(total_acres):
			if map_revs[i] != _synced_acre_revs[i]:
				dirty_count += 1
		if dirty_count > 10:
			rebuild_all()
			return
		if _built_ramp_revision != tile_map.ramp_revision:
			_rebuild_ramp_bits()
			_built_ramp_revision = tile_map.ramp_revision
			_comp_valid = [false, false, false, false]
		if dirty_count > 0:
			var any_topo := false
			for az in range(IsleTileMapScript.ACRES_Z):
				for ax in range(IsleTileMapScript.ACRES_X):
					var idx_a := az * IsleTileMapScript.ACRES_X + ax
					if map_revs[idx_a] != _synced_acre_revs[idx_a]:
						patch_acre(ax, az, false)
						if _last_patch_topo_changed:
							any_topo = true
			if any_topo:
				_comp_valid = [false, false, false, false]
		_built_nav_revision = tile_map.nav_revision

	if _built_sem_revision != tile_map.semantic_revision:
		var sem_revs := tile_map._acre_sem_revs
		if sem_revs.size() != total_acres or _synced_acre_sem_revs.size() != total_acres:
			_fill_cost_rect(0, 0, IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT)
			_synced_acre_sem_revs = sem_revs.duplicate()
		else:
			for az_s in range(IsleTileMapScript.ACRES_Z):
				for ax_s in range(IsleTileMapScript.ACRES_X):
					var idx_s := az_s * IsleTileMapScript.ACRES_X + ax_s
					if sem_revs[idx_s] != _synced_acre_sem_revs[idx_s]:
						var sx0 := maxi(0, ax_s * IsleTileMapScript.ACRE_SIZE - 1)
						var sz0 := maxi(0, az_s * IsleTileMapScript.ACRE_SIZE - 1)
						var sx1 := mini(IsleTileMapScript.WIDTH, (ax_s + 1) * IsleTileMapScript.ACRE_SIZE + 1)
						var sz1 := mini(IsleTileMapScript.HEIGHT, (az_s + 1) * IsleTileMapScript.ACRE_SIZE + 1)
						_fill_cost_rect(sx0, sz0, sx1, sz1)
						_synced_acre_sem_revs[idx_s] = sem_revs[idx_s]
		_built_sem_revision = tile_map.semantic_revision
	built_revision = tile_map.terrain_revision


func patch_acre(ax: int, az: int, advance_revision: bool = true) -> float:
	if tile_map == null:
		return 0.0
	var total_acres := IsleTileMapScript.ACRES_X * IsleTileMapScript.ACRES_Z
	if _built_reset_epoch != tile_map.reset_epoch or _walkable_bits.size() != IsleTileMapScript.CELL_COUNT or _bridge_bits.size() != IsleTileMapScript.CELL_COUNT or _synced_acre_revs.size() != total_acres or _synced_acre_sem_revs.size() != total_acres:
		return rebuild_all()
	if ax < 0 or ax >= IsleTileMapScript.ACRES_X or az < 0 or az >= IsleTileMapScript.ACRES_Z:
		return 0.0
	var t0 := Time.get_ticks_usec()
	var x0 := maxi(0, ax * IsleTileMapScript.ACRE_SIZE - 1)
	var z0 := maxi(0, az * IsleTileMapScript.ACRE_SIZE - 1)
	var x1 := mini(IsleTileMapScript.WIDTH, (ax + 1) * IsleTileMapScript.ACRE_SIZE + 1)
	var z1 := mini(IsleTileMapScript.HEIGHT, (az + 1) * IsleTileMapScript.ACRE_SIZE + 1)
	var topo_changed := _fill_walkable_rect(x0, z0, x1, z1, true)
	var ramp_changed := false
	if advance_revision and _built_ramp_revision != tile_map.ramp_revision:
		_rebuild_ramp_bits()
		_built_ramp_revision = tile_map.ramp_revision
		ramp_changed = true
	_fill_cost_rect(x0, z0, x1, z1)
	_last_patch_topo_changed = topo_changed or ramp_changed
	if _last_patch_topo_changed:
		_comp_valid = [false, false, false, false]
	_dirty_acres.erase(Vector2i(ax, az))
	var idx_a := az * IsleTileMapScript.ACRES_X + ax
	if tile_map._acre_nav_revs.size() == total_acres:
		_synced_acre_revs[idx_a] = tile_map._acre_nav_revs[idx_a]
	if tile_map._acre_sem_revs.size() == total_acres:
		_synced_acre_sem_revs[idx_a] = tile_map._acre_sem_revs[idx_a]
	if advance_revision and _dirty_acres.is_empty():
		_try_advance_global_revisions()
	last_patch_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	return last_patch_ms


func patch_acres(acres: Array) -> float:
	if tile_map == null:
		return 0.0
	var total_acres := IsleTileMapScript.ACRES_X * IsleTileMapScript.ACRES_Z
	if _built_reset_epoch != tile_map.reset_epoch or _walkable_bits.size() != IsleTileMapScript.CELL_COUNT or _bridge_bits.size() != IsleTileMapScript.CELL_COUNT or _synced_acre_revs.size() != total_acres or _synced_acre_sem_revs.size() != total_acres:
		return rebuild_all()
	var total_ms := 0.0
	var ramp_changed := false
	if _built_ramp_revision != tile_map.ramp_revision:
		_rebuild_ramp_bits()
		_built_ramp_revision = tile_map.ramp_revision
		_comp_valid = [false, false, false, false]
		ramp_changed = true
	var seen_ac: Dictionary = {}
	for a in acres:
		if a is Vector2i:
			var av := a as Vector2i
			if seen_ac.has(av):
				continue
			seen_ac[av] = true
			total_ms += patch_acre(av.x, av.y, false)
	if ramp_changed:
		_last_patch_topo_changed = true
		_comp_valid = [false, false, false, false]
	if _dirty_acres.is_empty():
		_try_advance_global_revisions()
	last_patch_ms = total_ms
	return total_ms


func is_walkable(cx: int, cz: int) -> bool:
	if cx < 0 or cx >= IsleTileMapScript.WIDTH or cz < 0 or cz >= IsleTileMapScript.HEIGHT:
		return false
	_ensure_synced()
	return _walkable_bits[cz * IsleTileMapScript.WIDTH + cx] == 1


func get_cell_semantic_cost(cx: int, cz: int) -> float:
	if cx < 0 or cx >= IsleTileMapScript.WIDTH or cz < 0 or cz >= IsleTileMapScript.HEIGHT:
		return INF
	_ensure_synced()
	return _cost_buf[cz * IsleTileMapScript.WIDTH + cx]


static func _step_matches_ramp_axis(step: Vector2i, ramp_dir: String) -> bool:
	## Opus G3/#3: Ramps may ONLY be climbed/descended along their declared axis (zero side-climbing!).
	if ramp_dir == "north" or ramp_dir == "south":
		return step.x == 0 and absi(step.y) == 1
	if ramp_dir == "east" or ramp_dir == "west":
		return step.y == 0 and absi(step.x) == 1
	return false


static func _can_step_ramp_codes(dx: int, dz: int, h0: int, h1: int, r0: int, r1: int) -> int:
	## Signed ramp-climb & cheek-wall rule: strictly symmetric, prevents vertical cliff teleports off ramp bases!
	if r0 != RAMP_NONE and r1 == RAMP_NONE:
		var ax0 := _ramp_ascent_dx(r0)
		var az0 := _ramp_ascent_dz(r0)
		if dx == ax0 and dz == az0:
			return EDGE_WALK if h1 == h0 + 1 else -1
		if dx == -ax0 and dz == -az0:
			return EDGE_WALK if (h1 == h0 or (h0 == 1 and h1 == 0) or (h0 == 0 and h1 == 1)) else -1
		return -1
	if r0 == RAMP_NONE and r1 != RAMP_NONE:
		var ax1 := _ramp_ascent_dx(r1)
		var az1 := _ramp_ascent_dz(r1)
		if dx == ax1 and dz == az1:
			return EDGE_WALK if (h0 == h1 or (h0 == 0 and h1 == 1) or (h0 == 1 and h1 == 0)) else -1
		if dx == -ax1 and dz == -az1:
			return EDGE_WALK if h0 == h1 + 1 else -1
		return -1
	# Both cells are ramps: allow lateral step along same staircase at same tier, or axial stacked climb/descent
	if r0 != r1:
		return -1
	var ax2 := _ramp_ascent_dx(r0)
	var az2 := _ramp_ascent_dz(r0)
	if dx * ax2 + dz * az2 == 0:
		return EDGE_WALK if h0 == h1 else -1
	if dx == ax2 and dz == az2:
		return EDGE_WALK if h1 == h0 + 1 else -1
	if dx == -ax2 and dz == -az2:
		return EDGE_WALK if h0 == h1 + 1 else -1
	return -1


static func _voxel_edge_info(tm: IsleTileMapScript, cx: int, cz: int, dx: int, dz: int) -> Dictionary:
	## Returns shared-edge contact height and cheek-wall status when exiting cell (cx, cz) in direction (dx, dz).
	var ci := cz * IsleTileMapScript.WIDTH + cx
	if tm._rooftop_surface_by_idx.has(ci):
		var rs: Dictionary = tm._rooftop_surface_by_idx[ci] as Dictionary
		return {"ok": true, "side": false, "y": float(rs.get("top_y", 4.88)), "is_deck": true, "is_stair": false, "is_rooftop": true, "surf": rs}
	if tm._voxel_surface_by_idx.has(ci):
		var vs: Dictionary = tm._voxel_surface_by_idx[ci] as Dictionary
		if String(vs.get("kind", "")) == "deck":
			return {"ok": true, "side": false, "y": float(vs.get("top_y", 0.0)), "is_deck": true, "is_stair": false, "is_rooftop": false, "surf": vs}
		var dir_s := String(vs.get("dir", "north"))
		var ax := 1 if dir_s == "east" else (-1 if dir_s == "west" else 0)
		var az := -1 if dir_s == "north" else (1 if dir_s == "south" else 0)
		var lo_y := float(vs.get("low_y", 0.0))
		var hi_y := float(vs.get("high_y", 1.0))
		if dx == ax and dz == az:
			return {"ok": true, "side": false, "y": hi_y, "is_deck": false, "is_stair": true, "is_rooftop": false, "surf": vs}
		if dx == -ax and dz == -az:
			return {"ok": true, "side": false, "y": lo_y, "is_deck": false, "is_stair": true, "is_rooftop": false, "surf": vs}
		return {"ok": false, "side": true, "y": 0.5 * (lo_y + hi_y), "is_deck": false, "is_stair": true, "is_rooftop": false, "surf": vs}
	var rd := tm.get_ramp_at(cx, cz)
	if not rd.is_empty():
		var rc := _encode_ramp_dir(String(rd.get("dir", "")))
		var rax := _ramp_ascent_dx(rc)
		var raz := _ramp_ascent_dz(rc)
		var rlv := tm.get_height(cx, cz)
		var rlo := IsleTileMapScript.tier_y(rlv)
		var rhi := IsleTileMapScript.tier_y(rlv + 1)
		if dx == rax and dz == raz:
			return {"ok": true, "side": false, "y": rhi, "is_deck": false, "is_stair": false, "is_rooftop": false, "surf": {}}
		if dx == -rax and dz == -raz:
			return {"ok": true, "side": false, "y": rlo, "is_deck": false, "is_stair": false, "is_rooftop": false, "surf": {}}
		return {"ok": false, "side": true, "y": 0.5 * (rlo + rhi), "is_deck": false, "is_stair": false, "is_rooftop": false, "surf": {}}
	return {"ok": true, "side": false, "y": tm.cell_surface_y(cx, cz), "is_deck": false, "is_stair": false, "is_rooftop": false, "surf": {}}


static func _can_step_voxel_cells(tm: IsleTileMapScript, from_c: Vector2i, to_c: Vector2i, dx: int, dz: int) -> int:
	## Symmetric edge-contact height step rule (<= 0.58m) + strict cheek-wall & rooftop parapet guard.
	var ef := _voxel_edge_info(tm, from_c.x, from_c.y, dx, dz)
	var et := _voxel_edge_info(tm, to_c.x, to_c.y, -dx, -dz)
	var rt_f := bool(ef.get("is_rooftop", false))
	var rt_t := bool(et.get("is_rooftop", false))
	if rt_f and rt_t:
		var sf_r: Dictionary = ef["surf"] as Dictionary
		var st_r: Dictionary = et["surf"] as Dictionary
		if String(sf_r.get("pid", "")) == String(st_r.get("pid", "")):
			return EDGE_WALK
		# Different flat_parapet houses: walkable across shared boundary ONLY when merged rowhouse rooftops!
		if absf(float(ef["y"]) - float(et["y"])) > 0.58:
			return -1
		if dx == 1 and bool(sf_r.get("merge_r", false)) and bool(st_r.get("merge_l", false)):
			return EDGE_WALK
		if dx == -1 and bool(sf_r.get("merge_l", false)) and bool(st_r.get("merge_r", false)):
			return EDGE_WALK
		return -1
	if rt_f and not rt_t:
		# Never walk off the south front parapet edge of a rooftop!
		if dz == 1:
			return -1
	if rt_t and not rt_f:
		# Never walk onto a rooftop over its south front parapet edge!
		if dz == -1:
			return -1
	var f_side := bool(ef["side"])
	var t_side := bool(et["side"])
	if f_side and t_side:
		if bool(ef["is_stair"]) and bool(et["is_stair"]):
			var sf: Dictionary = ef["surf"] as Dictionary
			var st: Dictionary = et["surf"] as Dictionary
			if String(sf.get("dir", "")) == String(st.get("dir", "")) \
				and absf(float(sf.get("low_y", 0.0)) - float(st.get("low_y", 0.0))) <= 0.15 \
				and absf(float(sf.get("high_y", 0.0)) - float(st.get("high_y", 0.0))) <= 0.15:
				return EDGE_WALK
		return -1
	if f_side:
		if bool(ef["is_stair"]) and bool(et["is_deck"]) and absf(float(et["y"]) - float(ef["y"])) <= 0.35:
			return EDGE_WALK
		return -1
	if t_side:
		if bool(et["is_stair"]) and bool(ef["is_deck"]) and absf(float(ef["y"]) - float(et["y"])) <= 0.35:
			return EDGE_WALK
		return -1
	if not bool(ef["ok"]) or not bool(et["ok"]):
		return -1
	return EDGE_WALK if absf(float(et["y"]) - float(ef["y"])) <= 0.58 else -1


static func can_step_between_cells(tm: IsleTileMapScript, from_c: Vector2i, to_c: Vector2i, allow_ladder: bool = false) -> String:
	## Single authoritative transition rule shared by BOTH A* (IsleTileNav) AND direct movement (IsleMotor)!
	## Requires cardinal adjacency (abs(dx) + abs(dz) == 1) and enforces signed ramp climb vectors & cheek walls.
	if tm == null:
		return ""
	if from_c == to_c:
		return "walk"
	var step := to_c - from_c
	if absi(step.x) + absi(step.y) != 1:
		return ""
	if not tm._voxel_surface_by_idx.is_empty() or not tm._rooftop_surface_by_idx.is_empty():
		var fi := from_c.y * IsleTileMapScript.WIDTH + from_c.x
		var ti := to_c.y * IsleTileMapScript.WIDTH + to_c.x
		if tm._voxel_surface_by_idx.has(fi) or tm._voxel_surface_by_idx.has(ti) or tm._rooftop_surface_by_idx.has(fi) or tm._rooftop_surface_by_idx.has(ti):
			return "walk" if _can_step_voxel_cells(tm, from_c, to_c, step.x, step.y) == EDGE_WALK else ""
	var h0 := tm.walk_height(from_c.x, from_c.y)
	var h1 := tm.walk_height(to_c.x, to_c.y)
	if not tm.ramps.is_empty():
		var r0_d := tm.get_ramp_at(from_c.x, from_c.y)
		var r1_d := tm.get_ramp_at(to_c.x, to_c.y)
		var r0 := _encode_ramp_dir(String(r0_d.get("dir", ""))) if not r0_d.is_empty() else RAMP_NONE
		var r1 := _encode_ramp_dir(String(r1_d.get("dir", ""))) if not r1_d.is_empty() else RAMP_NONE
		if r0 != RAMP_NONE or r1 != RAMP_NONE:
			return "walk" if _can_step_ramp_codes(step.x, step.y, h0, h1, r0, r1) == EDGE_WALK else ""
	var dh := absi(h1 - h0)
	if dh == 0 or (h0 == 0 and h1 == 1) or (h0 == 1 and h1 == 0):
		return "walk"
	if dh == 1 and allow_ladder:
		return "ladder"
	return ""


func _can_step_fast_idx(from_idx: int, to_idx: int, dx: int, dz: int, h_arr: PackedByteArray, allow_ladder: bool) -> int:
	## Returns -1 (blocked), EDGE_WALK (0), or EDGE_LADDER (1). Exact integer mirror of can_step_between_cells.
	if not tile_map._voxel_surface_by_idx.is_empty() or not tile_map._rooftop_surface_by_idx.is_empty():
		if tile_map._voxel_surface_by_idx.has(from_idx) or tile_map._voxel_surface_by_idx.has(to_idx) or tile_map._rooftop_surface_by_idx.has(from_idx) or tile_map._rooftop_surface_by_idx.has(to_idx):
			var w_v := IsleTileMapScript.WIDTH
			return _can_step_voxel_cells(tile_map, Vector2i(from_idx % w_v, from_idx / w_v), Vector2i(to_idx % w_v, to_idx / w_v), dx, dz)
	var h0 := h_arr[from_idx]
	var h1 := h_arr[to_idx]
	if _bridge_bits[from_idx]:
		h0 = tile_map.walk_height(from_idx % IsleTileMapScript.WIDTH, from_idx / IsleTileMapScript.WIDTH)
	if _bridge_bits[to_idx]:
		h1 = tile_map.walk_height(to_idx % IsleTileMapScript.WIDTH, to_idx / IsleTileMapScript.WIDTH)
	if _has_any_ramps:
		var r0 := _ramp_bits[from_idx]
		var r1 := _ramp_bits[to_idx]
		if r0 != RAMP_NONE or r1 != RAMP_NONE:
			return _can_step_ramp_codes(dx, dz, h0, h1, r0, r1)
	var dh := absi(h1 - h0)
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
	return (float(hi) + 0.414 * float(lo)) * HEURISTIC_MIN_STEP


static func walking_components(tm: IsleTileMapScript, budget: Budget) -> PackedInt32Array:
	# Generation needs connectivity only. Skip path costs, heap and A* search buffers.
	var nav := IsleTileNav.new()
	nav.tile_map = tm
	nav._walkable_bits.resize(IsleTileMapScript.CELL_COUNT)
	nav._bridge_bits.resize(IsleTileMapScript.CELL_COUNT)
	nav._fill_walkable_rect(0, 0, IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT)
	nav._rebuild_ramp_bits()
	await nav._build_comp_table(false, false, 0, budget)
	return nav._comp_tables[0]


func _ensure_comp_table(allow_vault: bool, allow_ladder: bool) -> PackedInt32Array:
	var mode_idx: int = (1 if allow_vault else 0) | (2 if allow_ladder else 0)
	if not _comp_valid[mode_idx]:
		_build_comp_table(allow_vault, allow_ladder, mode_idx, null)
	return _comp_tables[mode_idx] as PackedInt32Array


func _build_comp_table(allow_vault: bool, allow_ladder: bool, mode_idx: int, budget: Budget) -> void:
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
	var br_bits := _bridge_bits
	var r_bits := _ramp_bits
	var has_ramps := _has_any_ramps
	var vox_surfs := tile_map._voxel_surface_by_idx
	var rt_surfs := tile_map._rooftop_surface_by_idx
	var has_vox := not vox_surfs.is_empty()
	var has_rt := not rt_surfs.is_empty()
	var has_br := not tile_map._bridge_cells.is_empty()
	var no_special := (not has_ramps) and (not has_vox) and (not has_rt) and (not has_br)
	var q_buf := _bfs_queue
	var cid: int = 0
	for s_idx in n:
		if w_bits[s_idx] != 1 or comp[s_idx] != 0:
			continue
		cid += 1
		comp[s_idx] = cid
		var q_head: int = 0
		var q_tail: int = 1
		q_buf[0] = s_idx
		while q_head < q_tail:
			if budget != null and (q_head & 127) == 0 and not await budget.checkpoint():
				return
			var cur_idx: int = q_buf[q_head]
			q_head += 1
			var cz: int = cur_idx / w
			var cx: int = cur_idx - cz * w
			var cur_h: int = h_arr[cur_idx]
			var cur_plain: bool = no_special or (
				br_bits[cur_idx] == 0
				and (not has_ramps or r_bits[cur_idx] == RAMP_NONE)
				and (not has_vox or not vox_surfs.has(cur_idx))
				and (not has_rt or not rt_surfs.has(cur_idx))
			)
			for dir_i in 4:
				var dx: int = 1 if dir_i == 0 else (-1 if dir_i == 1 else 0)
				var dz: int = 1 if dir_i == 2 else (-1 if dir_i == 3 else 0)
				var nx: int = cx + dx
				var nz: int = cz + dz
				if nx < 0 or nx >= w or nz < 0 or nz >= h:
					continue
				var n_idx: int = nz * w + nx
				if w_bits[n_idx] == 1:
					if comp[n_idx] == 0:
						var can_step := false
						if cur_plain and (no_special or (
							br_bits[n_idx] == 0
							and (not has_ramps or r_bits[n_idx] == RAMP_NONE)
							and (not has_vox or not vox_surfs.has(n_idx))
							and (not has_rt or not rt_surfs.has(n_idx))
						)):
							var nh: int = h_arr[n_idx]
							can_step = (cur_h == nh) or (cur_h <= 1 and nh <= 1) or (allow_ladder and absi(nh - cur_h) == 1)
						else:
							can_step = _can_step_fast_idx(cur_idx, n_idx, dx, dz, h_arr, allow_ladder) >= 0
						if can_step:
							comp[n_idx] = cid
							q_buf[q_tail] = n_idx
							q_tail += 1
				elif allow_vault and cur_plain and cur_h <= 1:
					var g_v: int = g_arr[n_idx]
					if (g_v == 4 or g_v == 5 or g_v == 0) and br_bits[n_idx] == 0 and not tile_map.in_airport_channel(nx, nz):
						for span: int in [2, 3, 4, 5]:
							var lx: int = cx + dx * span
							var lz: int = cz + dz * span
							if lx < 0 or lx >= w or lz < 0 or lz >= h:
								break
							var l_idx: int = lz * w + lx
							if w_bits[l_idx] == 0:
								var g_l: int = g_arr[l_idx]
								if (g_l == 4 or g_l == 5 or g_l == 0) and br_bits[l_idx] == 0 and not tile_map.in_airport_channel(lx, lz):
									continue
								break
							var lh: int = h_arr[l_idx]
							if lh <= 1 and br_bits[l_idx] == 0 and (not has_ramps or r_bits[l_idx] == RAMP_NONE) and (not has_vox or not vox_surfs.has(l_idx)) and (not has_rt or not rt_surfs.has(l_idx)):
								if comp[l_idx] == 0:
									comp[l_idx] = cid
									q_buf[q_tail] = l_idx
									q_tail += 1
							break
	_comp_tables[mode_idx] = comp
	_comp_valid[mode_idx] = true


func are_cells_connected(a: Vector2i, b: Vector2i, allow_vault: bool = false, allow_ladder: bool = false) -> bool:
	_ensure_synced()
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	if tile_map == null or a.x < 0 or a.x >= w or a.y < 0 or a.y >= h or b.x < 0 or b.x >= w or b.y < 0 or b.y >= h:
		return false
	var ai := a.y * w + a.x
	var bi := b.y * w + b.x
	if _walkable_bits[ai] != 1 or _walkable_bits[bi] != 1:
		return false
	var comp := _ensure_comp_table(allow_vault, allow_ladder)
	return comp[ai] != 0 and comp[ai] == comp[bi]


func _reconstruct_cell_path(goal_idx: int, w: int) -> Dictionary:
	var cells_out: Array[Vector2i] = []
	var edges_out: Array[String] = []
	var walk_idx := goal_idx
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
	return {"ok": true, "cells": cells_out, "edges": edges_out, "cost": _g_buf[goal_idx]}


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
		return {"ok": true, "cells": [start_c], "edges": [], "cost": 0.0}
	var comp_tbl := _ensure_comp_table(allow_vault, allow_ladder)
	if comp_tbl[start_idx] != comp_tbl[goal_idx]:
		return {"ok": false, "cells": [], "edges": []}

	_ensure_astar_buffers()
	_search_id += 1
	if _search_id >= 2000000000:
		_seen_stamp.fill(0)
		_closed_stamp.fill(0)
		_goal_stamp.fill(0)
		_search_id = 1
	var sid := _search_id
	var h_arr := tile_map.height_arr
	var c_buf := _cost_buf
	var now_ms := Time.get_ticks_msec() if not _temp_cell_penalties.is_empty() else 0
	var has_temp := _prune_expired_temp_penalties(now_ms)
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

	var no_ramps: bool = not _has_any_ramps
	var has_vox_surf: bool = not tile_map._voxel_surface_by_idx.is_empty()
	var has_rooftop: bool = not tile_map._rooftop_surface_by_idx.is_empty()
	var has_bridges: bool = not tile_map._bridge_cells.is_empty()
	var no_special: bool = no_ramps and not has_vox_surf and not has_rooftop and not has_bridges

	var expansions := 0
	while _heap_size > 0 and expansions < max_expansions:
		var cur_idx := _heap_pop_cell()
		if _closed_stamp[cur_idx] == sid:
			continue
		_closed_stamp[cur_idx] = sid
		expansions += 1

		if cur_idx == goal_idx:
			return _reconstruct_cell_path(cur_idx, w)

		var cz: int = cur_idx / w
		var cx: int = cur_idx - cz * w
		var cur_g: float = _g_buf[cur_idx]
		var cur_w_cost: float = c_buf[cur_idx]
		var cur_h_c: int = h_arr[cur_idx]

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
				var ek_code: int = EDGE_WALK if (no_special and cur_h_c == h_arr[n_idx]) else _can_step_fast_idx(cur_idx, n_idx, dx, dz, h_arr, allow_ladder)
				if ek_code >= 0:
					var step_cost: float = (0.5 * (cur_w_cost + c_buf[n_idx])) if ek_code == EDGE_WALK else 2.6
					if has_temp:
						step_cost += _active_temp_penalty(n_idx, now_ms)
					var cand_g := cur_g + step_cost
					if _seen_stamp[n_idx] != sid or cand_g < _g_buf[n_idx]:
						_seen_stamp[n_idx] = sid
						_g_buf[n_idx] = cand_g
						_parent_buf[n_idx] = cur_idx
						_edge_buf[n_idx] = ek_code
						var adx: int = absi(gx - nx)
						var adz: int = absi(gz - nz)
						var h_est: float = (float(adx if adx >= adz else adz) + 0.414 * float(adz if adx >= adz else adx)) * HEURISTIC_MIN_STEP
						_heap_push(cand_g + h_est, push_seq, n_idx)
						push_seq += 1
			elif allow_vault:
				if _bridge_bits[cur_idx] == 0 and _ramp_bits[cur_idx] == RAMP_NONE and (not has_vox_surf or not tile_map._voxel_surface_by_idx.has(cur_idx)) and (not has_rooftop or not tile_map._rooftop_surface_by_idx.has(cur_idx)):
					if tile_map.is_vault_water(cx + dx, cz + dz):
						var cur_h := h_arr[cur_idx]
						for span: int in [2, 3, 4, 5]:
							var lx: int = cx + dx * span
							var lz: int = cz + dz * span
							if lx < 0 or lx >= w or lz < 0 or lz >= h:
								break
							var l_idx: int = lz * w + lx
							if _walkable_bits[l_idx] == 0:
								if tile_map.is_vault_water(lx, lz):
									continue
								break
							var lh := h_arr[l_idx]
							if _bridge_bits[l_idx] == 0 and _ramp_bits[l_idx] == RAMP_NONE and (not has_vox_surf or not tile_map._voxel_surface_by_idx.has(l_idx)) and (not has_rooftop or not tile_map._rooftop_surface_by_idx.has(l_idx)) and cur_h <= 1 and lh <= 1:
								if _closed_stamp[l_idx] != sid:
									var cand_g := cur_g + float(span) + 1.8
									if _seen_stamp[l_idx] != sid or cand_g < _g_buf[l_idx]:
										_seen_stamp[l_idx] = sid
										_g_buf[l_idx] = cand_g
										_parent_buf[l_idx] = cur_idx
										_edge_buf[l_idx] = EDGE_VAULT
										var adx: int = absi(gx - lx)
										var adz: int = absi(gz - lz)
										var h_est: float = (float(adx if adx >= adz else adz) + 0.414 * float(adz if adx >= adz else adx)) * HEURISTIC_MIN_STEP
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
			if not (no_special and cur_h_c == h_arr[n_idx] and cur_h_c == h_arr[fla_idx] and cur_h_c == h_arr[flb_idx]):
				if not no_ramps and (_ramp_bits[cur_idx] != RAMP_NONE or _ramp_bits[n_idx] != RAMP_NONE or _ramp_bits[fla_idx] != RAMP_NONE or _ramp_bits[flb_idx] != RAMP_NONE):
					continue
				if has_vox_surf and (tile_map.is_voxel_stair(cx, cz) or tile_map.is_voxel_stair(nx, nz) or tile_map.is_voxel_stair(nx, cz) or tile_map.is_voxel_stair(cx, nz)):
					continue
				if _can_step_fast_idx(cur_idx, fla_idx, ddx, 0, h_arr, false) != EDGE_WALK or _can_step_fast_idx(cur_idx, flb_idx, 0, ddz, h_arr, false) != EDGE_WALK:
					continue
				if _can_step_fast_idx(fla_idx, n_idx, 0, ddz, h_arr, false) != EDGE_WALK or _can_step_fast_idx(flb_idx, n_idx, ddx, 0, h_arr, false) != EDGE_WALK:
					continue
			var diag_step: float = 1.4142135 * 0.5 * (cur_w_cost + c_buf[n_idx])
			if has_temp:
				diag_step += _active_temp_penalty(n_idx, now_ms)
			var cand_g := cur_g + diag_step
			if _seen_stamp[n_idx] != sid or cand_g < _g_buf[n_idx]:
				_seen_stamp[n_idx] = sid
				_g_buf[n_idx] = cand_g
				_parent_buf[n_idx] = cur_idx
				_edge_buf[n_idx] = EDGE_WALK
				var adx: int = absi(gx - nx)
				var adz: int = absi(gz - nz)
				var h_est: float = (float(adx if adx >= adz else adz) + 0.414 * float(adz if adx >= adz else adx)) * HEURISTIC_MIN_STEP
				_heap_push(cand_g + h_est, push_seq, n_idx)
				push_seq += 1

	return {"ok": false, "cells": [], "edges": []}


func find_path_to_any_cell(start_c: Vector2i, candidates: Array, allow_vault: bool = false, allow_ladder: bool = false, max_expansions: int = 4096) -> Dictionary:
	## Single-pass multi-goal A* with per-candidate bias! Replaces 16-24x loop A* calls around NPCs, seats, and shores.
	## Each item in `candidates` may be a Vector2i OR a Dictionary `{"cell": Vector2i, "bias": float}`.
	_ensure_synced()
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	if tile_map == null or start_c.x < 0 or start_c.x >= w or start_c.y < 0 or start_c.y >= h or candidates.is_empty():
		return {"ok": false, "cells": [], "edges": []}
	var start_idx := start_c.y * w + start_c.x
	if _walkable_bits[start_idx] != 1:
		return {"ok": false, "cells": [], "edges": []}
	var comp_tbl := _ensure_comp_table(allow_vault, allow_ladder)
	var start_comp := comp_tbl[start_idx]
	if start_comp == 0:
		return {"ok": false, "cells": [], "edges": []}

	_ensure_astar_buffers()
	_search_id += 1
	if _search_id >= 2000000000:
		_seen_stamp.fill(0)
		_closed_stamp.fill(0)
		_goal_stamp.fill(0)
		_search_id = 1
	var sid := _search_id

	_goal_idx_buf.clear()
	for item in candidates:
		var gc := Vector2i(-1, -1)
		var bias := 0.0
		if item is Vector2i:
			gc = item as Vector2i
		elif item is Dictionary:
			var d := item as Dictionary
			if d.get("cell") is Vector2i:
				gc = d["cell"] as Vector2i
				bias = maxf(0.0, float(d.get("bias", 0.0)))
		if gc.x < 0 or gc.x >= w or gc.y < 0 or gc.y >= h:
			continue
		var gi := gc.y * w + gc.x
		if _walkable_bits[gi] != 1 or comp_tbl[gi] != start_comp:
			continue
		if _goal_stamp[gi] == sid:
			if bias < _goal_bias_buf[gi]:
				_goal_bias_buf[gi] = bias
			continue
		_goal_stamp[gi] = sid
		_goal_bias_buf[gi] = bias
		_goal_idx_buf.append(gi)

	var goal_n := _goal_idx_buf.size()
	if goal_n == 0:
		return {"ok": false, "cells": [], "edges": []}
	if _goal_stamp[start_idx] == sid and _goal_bias_buf[start_idx] <= 0.001:
		return {"ok": true, "goal_cell": start_c, "cells": [start_c], "edges": [], "cost": 0.0}

	_goal_xs_buf.resize(goal_n)
	_goal_zs_buf.resize(goal_n)
	_goal_biases_buf.resize(goal_n)
	for gk in goal_n:
		var g_idx_k := _goal_idx_buf[gk]
		var gz_k: int = g_idx_k / w
		_goal_xs_buf[gk] = g_idx_k - gz_k * w
		_goal_zs_buf[gk] = gz_k
		_goal_biases_buf[gk] = _goal_bias_buf[g_idx_k]
	var goal_xs := _goal_xs_buf
	var goal_zs := _goal_zs_buf
	var goal_biases := _goal_biases_buf

	var h_arr := tile_map.height_arr
	var c_buf := _cost_buf
	var now_ms := Time.get_ticks_msec() if not _temp_cell_penalties.is_empty() else 0
	var has_temp := _prune_expired_temp_penalties(now_ms)

	_heap_size = 0
	var push_seq := 0
	_seen_stamp[start_idx] = sid
	_g_buf[start_idx] = 0.0
	_parent_buf[start_idx] = -1
	_edge_buf[start_idx] = EDGE_WALK
	_heap_push(0.0, push_seq, start_idx)
	push_seq += 1

	var no_ramps: bool = not _has_any_ramps
	var has_vox_surf: bool = not tile_map._voxel_surface_by_idx.is_empty()
	var has_rooftop: bool = not tile_map._rooftop_surface_by_idx.is_empty()
	var has_bridges: bool = not tile_map._bridge_cells.is_empty()
	var no_special: bool = no_ramps and not has_vox_surf and not has_rooftop and not has_bridges

	var best_goal_idx: int = -1
	var best_total_score: float = INF
	var expansions := 0

	while _heap_size > 0 and expansions < max_expansions:
		var top_f := _heap_f[0]
		if best_goal_idx >= 0 and top_f >= best_total_score:
			break
		var cur_idx := _heap_pop_cell()
		if _closed_stamp[cur_idx] == sid:
			continue
		_closed_stamp[cur_idx] = sid
		expansions += 1

		var cur_g: float = _g_buf[cur_idx]
		if _goal_stamp[cur_idx] == sid:
			var tot_sc := cur_g + _goal_bias_buf[cur_idx]
			if tot_sc < best_total_score:
				best_total_score = tot_sc
				best_goal_idx = cur_idx
				if _goal_bias_buf[cur_idx] <= 0.001:
					break

		var cz: int = cur_idx / w
		var cx: int = cur_idx - cz * w
		var cur_w_cost: float = c_buf[cur_idx]
		var cur_h_c: int = h_arr[cur_idx]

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
				var ek_code: int = EDGE_WALK if (no_special and cur_h_c == h_arr[n_idx]) else _can_step_fast_idx(cur_idx, n_idx, dx, dz, h_arr, allow_ladder)
				if ek_code >= 0:
					var step_cost: float = (0.5 * (cur_w_cost + c_buf[n_idx])) if ek_code == EDGE_WALK else 2.6
					if has_temp:
						step_cost += _active_temp_penalty(n_idx, now_ms)
					var cand_g := cur_g + step_cost
					if _seen_stamp[n_idx] != sid or cand_g < _g_buf[n_idx]:
						_seen_stamp[n_idx] = sid
						_g_buf[n_idx] = cand_g
						_parent_buf[n_idx] = cur_idx
						_edge_buf[n_idx] = ek_code
						var min_h := INF
						for gi_k in goal_n:
							var adx_k: int = absi(goal_xs[gi_k] - nx)
							var adz_k: int = absi(goal_zs[gi_k] - nz)
							var h_k: float = (float(adx_k if adx_k >= adz_k else adz_k) + 0.414 * float(adz_k if adx_k >= adz_k else adx_k)) * HEURISTIC_MIN_STEP + goal_biases[gi_k]
							if h_k < min_h:
								min_h = h_k
						_heap_push(cand_g + min_h, push_seq, n_idx)
						push_seq += 1
			elif allow_vault:
				if _bridge_bits[cur_idx] == 0 and _ramp_bits[cur_idx] == RAMP_NONE and (not has_vox_surf or not tile_map._voxel_surface_by_idx.has(cur_idx)) and (not has_rooftop or not tile_map._rooftop_surface_by_idx.has(cur_idx)):
					if tile_map.is_vault_water(cx + dx, cz + dz):
						var cur_h := h_arr[cur_idx]
						for span: int in [2, 3, 4, 5]:
							var lx: int = cx + dx * span
							var lz: int = cz + dz * span
							if lx < 0 or lx >= w or lz < 0 or lz >= h:
								break
							var l_idx: int = lz * w + lx
							if _walkable_bits[l_idx] == 0:
								if tile_map.is_vault_water(lx, lz):
									continue
								break
							var lh := h_arr[l_idx]
							if _bridge_bits[l_idx] == 0 and _ramp_bits[l_idx] == RAMP_NONE and (not has_vox_surf or not tile_map._voxel_surface_by_idx.has(l_idx)) and (not has_rooftop or not tile_map._rooftop_surface_by_idx.has(l_idx)) and cur_h <= 1 and lh <= 1:
								if _closed_stamp[l_idx] != sid:
									var cand_g := cur_g + float(span) + 1.8
									if _seen_stamp[l_idx] != sid or cand_g < _g_buf[l_idx]:
										_seen_stamp[l_idx] = sid
										_g_buf[l_idx] = cand_g
										_parent_buf[l_idx] = cur_idx
										_edge_buf[l_idx] = EDGE_VAULT
										var min_hv := INF
										for gi_v in goal_n:
											var adx_v: int = absi(goal_xs[gi_v] - lx)
											var adz_v: int = absi(goal_zs[gi_v] - lz)
											var h_v: float = (float(adx_v if adx_v >= adz_v else adz_v) + 0.414 * float(adz_v if adx_v >= adz_v else adx_v)) * HEURISTIC_MIN_STEP + goal_biases[gi_v]
											if h_v < min_hv:
												min_hv = h_v
										_heap_push(cand_g + min_hv, push_seq, l_idx)
										push_seq += 1
							break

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
			if not (no_special and cur_h_c == h_arr[n_idx] and cur_h_c == h_arr[fla_idx] and cur_h_c == h_arr[flb_idx]):
				if not no_ramps and (_ramp_bits[cur_idx] != RAMP_NONE or _ramp_bits[n_idx] != RAMP_NONE or _ramp_bits[fla_idx] != RAMP_NONE or _ramp_bits[flb_idx] != RAMP_NONE):
					continue
				if has_vox_surf and (tile_map.is_voxel_stair(cx, cz) or tile_map.is_voxel_stair(nx, nz) or tile_map.is_voxel_stair(nx, cz) or tile_map.is_voxel_stair(cx, nz)):
					continue
				if _can_step_fast_idx(cur_idx, fla_idx, ddx, 0, h_arr, false) != EDGE_WALK or _can_step_fast_idx(cur_idx, flb_idx, 0, ddz, h_arr, false) != EDGE_WALK:
					continue
				if _can_step_fast_idx(fla_idx, n_idx, 0, ddz, h_arr, false) != EDGE_WALK or _can_step_fast_idx(flb_idx, n_idx, ddx, 0, h_arr, false) != EDGE_WALK:
					continue
			var diag_step: float = 1.4142135 * 0.5 * (cur_w_cost + c_buf[n_idx])
			if has_temp:
				diag_step += _active_temp_penalty(n_idx, now_ms)
			var cand_g := cur_g + diag_step
			if _seen_stamp[n_idx] != sid or cand_g < _g_buf[n_idx]:
				_seen_stamp[n_idx] = sid
				_g_buf[n_idx] = cand_g
				_parent_buf[n_idx] = cur_idx
				_edge_buf[n_idx] = EDGE_WALK
				var min_hd := INF
				for gi_d in goal_n:
					var adx_d: int = absi(goal_xs[gi_d] - nx)
					var adz_d: int = absi(goal_zs[gi_d] - nz)
					var h_d: float = (float(adx_d if adx_d >= adz_d else adz_d) + 0.414 * float(adz_d if adx_d >= adz_d else adx_d)) * HEURISTIC_MIN_STEP + goal_biases[gi_d]
					if h_d < min_hd:
						min_hd = h_d
				_heap_push(cand_g + min_hd, push_seq, n_idx)
				push_seq += 1

	if best_goal_idx >= 0:
		var rec := _reconstruct_cell_path(best_goal_idx, w)
		rec["goal_cell"] = Vector2i(best_goal_idx % w, best_goal_idx / w)
		rec["score"] = best_total_score
		return rec
	return {"ok": false, "cells": [], "edges": []}


func clamp_subtile_safe(world_pt: Vector3, cell: Vector2i, margin_m: float = SUBTILE_SAFE_MARGIN_M) -> Vector3:
	## Clamps a world XZ target inside walkable `cell` away from any non-walkable, cliff-drop, or ramp-cheek neighbor
	## so the 0.40m actor capsule never stalls against a water/cliff border on the final approach!
	if tile_map == null:
		return world_pt
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	if cell.x < 0 or cell.x >= w or cell.y < 0 or cell.y >= h:
		return world_pt
	_ensure_synced()
	var ts := IsleTileMapScript.TILE_SIZE_M
	var x_min := IsleTileMapScript.ORIGIN_X + float(cell.x) * ts + 0.04
	var x_max := IsleTileMapScript.ORIGIN_X + float(cell.x + 1) * ts - 0.04
	var z_min := IsleTileMapScript.ORIGIN_Z + float(cell.y) * ts + 0.04
	var z_max := IsleTileMapScript.ORIGIN_Z + float(cell.y + 1) * ts - 0.04
	var ci := cell.y * w + cell.x
	var h_arr := tile_map.height_arr

	if cell.x == 0 or _walkable_bits[ci - 1] != 1 or _can_step_fast_idx(ci, ci - 1, -1, 0, h_arr, false) != EDGE_WALK:
		x_min = IsleTileMapScript.ORIGIN_X + float(cell.x) * ts + margin_m
	if cell.x + 1 >= w or _walkable_bits[ci + 1] != 1 or _can_step_fast_idx(ci, ci + 1, 1, 0, h_arr, false) != EDGE_WALK:
		x_max = IsleTileMapScript.ORIGIN_X + float(cell.x + 1) * ts - margin_m
	if cell.y == 0 or _walkable_bits[ci - w] != 1 or _can_step_fast_idx(ci, ci - w, 0, -1, h_arr, false) != EDGE_WALK:
		z_min = IsleTileMapScript.ORIGIN_Z + float(cell.y) * ts + margin_m
	if cell.y + 1 >= h or _walkable_bits[ci + w] != 1 or _can_step_fast_idx(ci, ci + w, 0, 1, h_arr, false) != EDGE_WALK:
		z_max = IsleTileMapScript.ORIGIN_Z + float(cell.y + 1) * ts - margin_m

	var cx_w: float
	var cz_w: float
	if not (is_finite(world_pt.x) and is_finite(world_pt.z)):
		cx_w = IsleTileMapScript.ORIGIN_X + (float(cell.x) + 0.5) * ts
		cz_w = IsleTileMapScript.ORIGIN_Z + (float(cell.y) + 0.5) * ts
	else:
		cx_w = (IsleTileMapScript.ORIGIN_X + (float(cell.x) + 0.5) * ts) if x_min > x_max else clampf(world_pt.x, x_min, x_max)
		cz_w = (IsleTileMapScript.ORIGIN_Z + (float(cell.y) + 0.5) * ts) if z_min > z_max else clampf(world_pt.z, z_min, z_max)

	# Also protect convex inner corners where two orthogonal neighbors are walkable, yet the diagonal corner is water/blocked/cliff/ramp!
	var ch_here := h_arr[ci]
	var cur_is_ramp := _has_any_ramps and _ramp_bits[ci] != RAMP_NONE
	var cur_is_rt := tile_map._rooftop_surface_by_idx.has(ci)
	var cur_is_vox := tile_map._voxel_surface_by_idx.has(ci)
	var cur_is_br := _bridge_bits[ci] != 0
	for diag_v in DIRS_DIAG:
		var dv: Vector2i = diag_v as Vector2i
		var dx_c := cell.x + dv.x
		var dz_c := cell.y + dv.y
		var diag_blocked := (dx_c < 0 or dx_c >= w or dz_c < 0 or dz_c >= h)
		if not diag_blocked:
			var di := dz_c * w + dx_c
			if _walkable_bits[di] != 1 or cur_is_ramp or (_has_any_ramps and _ramp_bits[di] != RAMP_NONE):
				diag_blocked = true
			elif cur_is_rt != tile_map._rooftop_surface_by_idx.has(di) or cur_is_vox != tile_map._voxel_surface_by_idx.has(di) or cur_is_br != (_bridge_bits[di] != 0):
				diag_blocked = true
			else:
				var dh_d := absi(h_arr[di] - ch_here)
				if dh_d >= 2 or (dh_d == 1 and not ((ch_here == 0 and h_arr[di] == 1) or (ch_here == 1 and h_arr[di] == 0))):
					diag_blocked = true
		if diag_blocked:
			var corner_x := IsleTileMapScript.ORIGIN_X + float(cell.x + (1 if dv.x > 0 else 0)) * ts
			var corner_z := IsleTileMapScript.ORIGIN_Z + float(cell.y + (1 if dv.y > 0 else 0)) * ts
			var away := Vector2(cx_w - corner_x, cz_w - corner_z)
			var d_len := away.length()
			if d_len < margin_m:
				var away_dir := (away / d_len) if d_len > 0.0001 else Vector2(-float(dv.x), -float(dv.y)).normalized()
				var pushed := Vector2(corner_x, corner_z) + away_dir * margin_m
				cx_w = clampf(pushed.x, minf(x_min, x_max), maxf(x_min, x_max))
				cz_w = clampf(pushed.y, minf(z_min, z_max), maxf(z_min, z_max))

	return Vector3(cx_w, tile_map.world_surface_y(cx_w, cz_w), cz_w)


func resolve_reachable_world_goal(
	from_world: Vector3,
	desired_world: Vector3,
	allow_vault: bool = false,
	allow_ladder: bool = false,
	max_radius_m: float = 3.4
) -> Dictionary:
	## Projects an off-edge click (pond bank, river shore, cliff lip, furniture skirt) onto the closest
	## reachable safe sub-tile point on the SAME connected component in O(1) per ring cell!
	_ensure_synced()
	if tile_map == null or not (is_finite(from_world.x) and is_finite(from_world.z) and is_finite(desired_world.x) and is_finite(desired_world.z)):
		return {"ok": false}
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var c0 := IsleTileMapScript.world_to_cell(from_world.x, from_world.z)
	if c0.x < 0 or c0.x >= w or c0.y < 0 or c0.y >= h:
		return {"ok": false}
	var start_idx := c0.y * w + c0.x
	if _walkable_bits[start_idx] != 1:
		return {"ok": false}
	var comp_tbl := _ensure_comp_table(allow_vault, allow_ladder)
	var want_comp := comp_tbl[start_idx]
	if want_comp == 0:
		return {"ok": false}

	var cg := IsleTileMapScript.world_to_cell(desired_world.x, desired_world.z)
	if cg.x >= 0 and cg.x < w and cg.y >= 0 and cg.y < h:
		var gi := cg.y * w + cg.x
		if _walkable_bits[gi] == 1 and comp_tbl[gi] == want_comp:
			var direct_pt := clamp_subtile_safe(desired_world, cg)
			return {"ok": true, "pos": direct_pt, "cell": cg, "snapped": false}

	var max_r_cells := clampi(int(ceilf(max_radius_m / IsleTileMapScript.TILE_SIZE_M)) + 1, 1, 5)
	var center_cx := clampi(cg.x, 0, w - 1)
	var center_cz := clampi(cg.y, 0, h - 1)
	var best_pt := Vector3.ZERO
	var best_cell := Vector2i(-1, -1)
	var best_score := INF

	for dz in range(-max_r_cells, max_r_cells + 1):
		var nz := center_cz + dz
		if nz < 0 or nz >= h:
			continue
		for dx in range(-max_r_cells, max_r_cells + 1):
			var nx := center_cx + dx
			if nx < 0 or nx >= w:
				continue
			var ni := nz * w + nx
			if _walkable_bits[ni] != 1 or comp_tbl[ni] != want_comp:
				continue
			var cand_c := Vector2i(nx, nz)
			var cand_pt := clamp_subtile_safe(desired_world, cand_c)
			var d_click := Vector2(cand_pt.x - desired_world.x, cand_pt.z - desired_world.z).length()
			if d_click > max_radius_m:
				continue
			var d_start := Vector2(cand_pt.x - from_world.x, cand_pt.z - from_world.z).length()
			var sc := d_click + d_start * 0.045
			if sc < best_score:
				best_score = sc
				best_pt = cand_pt
				best_cell = cand_c

	if best_cell.x >= 0:
		return {"ok": true, "pos": best_pt, "cell": best_cell, "snapped": true}
	return {"ok": false}


func _probe_outdoor_corridor_pt(
	sx: float,
	sz: float,
	perp_x: float,
	perp_z: float,
	w: int,
	h: int,
	base_height: int,
	must_stay_on_road: bool,
	forbid_flowers: bool,
	h_arr: PackedByteArray,
	has_temp: bool,
	now_ms: int
) -> bool:
	var cx := int(floorf((sx - IsleTileMapScript.ORIGIN_X) / IsleTileMapScript.TILE_SIZE_M))
	var cz := int(floorf((sz - IsleTileMapScript.ORIGIN_Z) / IsleTileMapScript.TILE_SIZE_M))
	if cx < 0 or cx >= w or cz < 0 or cz >= h:
		return false
	var c_idx := cz * w + cx
	var vox_surfs := tile_map._voxel_surface_by_idx
	var rt_surfs := tile_map._rooftop_surface_by_idx
	if _walkable_bits[c_idx] != 1 or h_arr[c_idx] != base_height or _ramp_bits[c_idx] != RAMP_NONE or _bridge_bits[c_idx] != 0 or vox_surfs.has(c_idx) or rt_surfs.has(c_idx):
		return false
	if has_temp and _active_temp_penalty(c_idx, now_ms) > 0.0:
		return false
	if forbid_flowers and _flower_bits[c_idx] == 1:
		return false
	if must_stay_on_road and _road_bits[c_idx] == 0:
		return false
	var lx := int(floorf((sx + perp_x - IsleTileMapScript.ORIGIN_X) / IsleTileMapScript.TILE_SIZE_M))
	var lz := int(floorf((sz + perp_z - IsleTileMapScript.ORIGIN_Z) / IsleTileMapScript.TILE_SIZE_M))
	if lx < 0 or lx >= w or lz < 0 or lz >= h:
		return false
	var l_idx := lz * w + lx
	if _walkable_bits[l_idx] != 1 or h_arr[l_idx] != base_height or _ramp_bits[l_idx] != RAMP_NONE or _bridge_bits[l_idx] != 0 or vox_surfs.has(l_idx) or rt_surfs.has(l_idx):
		return false
	if has_temp and _active_temp_penalty(l_idx, now_ms) > 0.0:
		return false
	var rx := int(floorf((sx - perp_x - IsleTileMapScript.ORIGIN_X) / IsleTileMapScript.TILE_SIZE_M))
	var rz := int(floorf((sz - perp_z - IsleTileMapScript.ORIGIN_Z) / IsleTileMapScript.TILE_SIZE_M))
	if rx < 0 or rx >= w or rz < 0 or rz >= h:
		return false
	var r_idx := rz * w + rx
	if _walkable_bits[r_idx] != 1 or h_arr[r_idx] != base_height or _ramp_bits[r_idx] != RAMP_NONE or _bridge_bits[r_idx] != 0 or vox_surfs.has(r_idx) or rt_surfs.has(r_idx):
		return false
	if has_temp and _active_temp_penalty(r_idx, now_ms) > 0.0:
		return false
	return true


func _can_shortcut_outdoor_segment(
	p_a: Vector3,
	p_b: Vector3,
	base_height: int,
	must_stay_on_road: bool,
	forbid_flowers: bool,
	has_temp: bool,
	now_ms: int
) -> bool:
	var dx := p_b.x - p_a.x
	var dz := p_b.z - p_a.z
	var seg_len := sqrt(dx * dx + dz * dz)
	if seg_len <= 0.05:
		return true
	var inv_l := 1.0 / seg_len
	var perp_x := (-dz * inv_l) * 0.44
	var perp_z := (dx * inv_l) * 0.44
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var h_arr := tile_map.height_arr
	# Midpoint & quarter-point fast reject eliminates 95% of blocked chords in 1-3 array reads!
	if not _probe_outdoor_corridor_pt(p_a.x + dx * 0.5, p_a.z + dz * 0.5, perp_x, perp_z, w, h, base_height, must_stay_on_road, forbid_flowers, h_arr, has_temp, now_ms):
		return false
	if seg_len > 3.2:
		if not _probe_outdoor_corridor_pt(p_a.x + dx * 0.25, p_a.z + dz * 0.25, perp_x, perp_z, w, h, base_height, must_stay_on_road, forbid_flowers, h_arr, has_temp, now_ms):
			return false
		if not _probe_outdoor_corridor_pt(p_a.x + dx * 0.75, p_a.z + dz * 0.75, perp_x, perp_z, w, h, base_height, must_stay_on_road, forbid_flowers, h_arr, has_temp, now_ms):
			return false
	var steps := maxi(2, int(ceilf(seg_len / 0.56)))
	for s_i in range(1, steps):
		var t := float(s_i) / float(steps)
		if not _probe_outdoor_corridor_pt(p_a.x + dx * t, p_a.z + dz * t, perp_x, perp_z, w, h, base_height, must_stay_on_road, forbid_flowers, h_arr, has_temp, now_ms):
			return false
	return true


func _smooth_outdoor_subchain(raw_pts: Array[Vector3], raw_cells: Array[Vector2i], start_i: int, end_i: int) -> Array[Vector3]:
	## O(N) prefix-sum + bounded-horizon elevation- & road-preserving string-puller (~0.03 ms on full island!).
	if end_i <= start_i + 1:
		var pair: Array[Vector3] = [raw_pts[start_i]]
		if end_i > start_i:
			pair.append(raw_pts[end_i])
		return pair
	var w := IsleTileMapScript.WIDTH
	var now_ms := Time.get_ticks_msec() if not _temp_cell_penalties.is_empty() else 0
	var has_temp := _prune_expired_temp_penalties(now_ms)
	var sub_len := end_i - start_i + 1
	var pref_road := PackedInt32Array()
	var pref_flower := PackedInt32Array()
	pref_road.resize(sub_len + 1)
	pref_flower.resize(sub_len + 1)
	pref_road[0] = 0
	pref_flower[0] = 0
	for k in range(sub_len):
		var c_k := raw_cells[start_i + k]
		var ki := c_k.y * w + c_k.x
		pref_road[k + 1] = pref_road[k] + int(_road_bits[ki])
		pref_flower[k + 1] = pref_flower[k] + int(_flower_bits[ki])

	var base_h: int = tile_map.height_arr[raw_cells[start_i].y * w + raw_cells[start_i].x]
	var out: Array[Vector3] = [raw_pts[start_i]]
	var cur := start_i
	while cur < end_i:
		var best_next := cur + 1
		var try_j := mini(end_i, cur + 18)
		while try_j > cur + 1:
			var span_n := try_j - cur + 1
			var road_cnt := pref_road[try_j - start_i + 1] - pref_road[cur - start_i]
			var fl_cnt := pref_flower[try_j - start_i + 1] - pref_flower[cur - start_i]
			# If >= 45% of this A* sub-span intentionally walked along a paved road (>= 3 road tiles), keep road contour!
			var keep_road := (road_cnt >= 3 and road_cnt * 20 >= span_n * 9)
			if _can_shortcut_outdoor_segment(raw_pts[cur], raw_pts[try_j], base_h, keep_road, fl_cnt == 0, has_temp, now_ms):
				best_next = try_j
				break
			try_j -= 1
		out.append(raw_pts[best_next])
		cur = best_next
	return out


func find_path_world(from_world: Vector3, to_world: Vector3, allow_vault: bool = false, allow_ladder: bool = false, smooth_path: bool = true) -> Dictionary:
	if not (is_finite(from_world.x) and is_finite(from_world.z) and is_finite(to_world.x) and is_finite(to_world.z)):
		return {"ok": false, "waypoints": [], "edges": []}
	var c0 := IsleTileMapScript.world_to_cell(from_world.x, from_world.z)
	var c1 := IsleTileMapScript.world_to_cell(to_world.x, to_world.z)
	var res := find_path_cells(c0, c1, allow_vault, allow_ladder)
	if not bool(res.get("ok", false)):
		return {"ok": false, "waypoints": [], "edges": []}
	var cells: Array = res["cells"] as Array
	var raw_edges: Array = res["edges"] as Array
	var n_cells := cells.size()
	if n_cells == 0:
		return {"ok": false, "waypoints": [], "edges": []}

	var safe_goal := clamp_subtile_safe(to_world, c1)
	if n_cells == 1:
		return {"ok": true, "waypoints": [safe_goal], "cells": cells, "edges": []}

	if not smooth_path or n_cells <= 2:
		var leg_wps: Array[Vector3] = []
		var last_is_jump := (n_cells >= 2 and raw_edges.size() >= n_cells - 1 and String(raw_edges[n_cells - 2]) != "walk")
		for i_l in range(n_cells):
			var cl: Vector2i = cells[i_l] as Vector2i
			if i_l == n_cells - 1 and not last_is_jump:
				leg_wps.append(safe_goal)
			else:
				leg_wps.append(tile_map.cell_center_world(cl.x, cl.y))
		return {"ok": true, "waypoints": leg_wps, "cells": cells, "edges": raw_edges}

	var raw_wps: Array[Vector3] = []
	for i in range(n_cells):
		var c: Vector2i = cells[i] as Vector2i
		if i == 0:
			raw_wps.append(Vector3(from_world.x, tile_map.world_surface_y(from_world.x, from_world.z), from_world.z))
		elif i == n_cells - 1:
			raw_wps.append(safe_goal)
		else:
			raw_wps.append(tile_map.cell_center_world(c.x, c.y))

	# Mark hard anchors that string-pulling MUST preserve verbatim:
	# vault/ladder endpoints, ramp cells, bridge transitions, and any height transition (beach<->L1, cliffs).
	var w := IsleTileMapScript.WIDTH
	var h_arr := tile_map.height_arr
	var hard_anchor: Array[bool] = []
	hard_anchor.resize(n_cells)
	hard_anchor[0] = true
	hard_anchor[n_cells - 1] = true
	for i in range(n_cells):
		var ci_v: Vector2i = cells[i] as Vector2i
		var c_idx := ci_v.y * w + ci_v.x
		if _ramp_bits[c_idx] != RAMP_NONE or tile_map.is_bridge_cell(ci_v.x, ci_v.y) or tile_map.has_voxel_surface(ci_v.x, ci_v.y) or tile_map.has_rooftop_surface(ci_v.x, ci_v.y):
			hard_anchor[i] = true
			if i > 0:
				hard_anchor[i - 1] = true
			if i + 1 < n_cells:
				hard_anchor[i + 1] = true
		if i < raw_edges.size():
			var et := String(raw_edges[i])
			var nxt_v: Vector2i = cells[i + 1] as Vector2i
			var n_idx := nxt_v.y * w + nxt_v.x
			if et != "walk" or h_arr[c_idx] != h_arr[n_idx]:
				hard_anchor[i] = true
				hard_anchor[i + 1] = true

	var typed_cells: Array[Vector2i] = []
	for cv in cells:
		typed_cells.append(cv as Vector2i)

	var out_wps: Array[Vector3] = [raw_wps[0]]
	var out_edges: Array[String] = []
	var seg_start := 0
	while seg_start < n_cells - 1:
		if hard_anchor[seg_start] and hard_anchor[seg_start + 1]:
			var ed_tag := String(raw_edges[seg_start])
			var next_wp := raw_wps[seg_start + 1]
			# For jump/ramp anchors, keep exact cell-center launch/landing except final goal on flat walk
			if ed_tag != "walk" and seg_start + 1 == n_cells - 1:
				var gc_jump: Vector2i = typed_cells[seg_start + 1]
				next_wp = tile_map.cell_center_world(gc_jump.x, gc_jump.y)
			out_wps.append(next_wp)
			out_edges.append(ed_tag)
			seg_start += 1
			continue
		var seg_end := seg_start + 1
		while seg_end < n_cells - 1 and not hard_anchor[seg_end]:
			seg_end += 1
		var sub := _smooth_outdoor_subchain(raw_wps, typed_cells, seg_start, seg_end)
		for k_s in range(1, sub.size()):
			out_wps.append(sub[k_s])
			out_edges.append("walk")
		seg_start = seg_end

	if n_cells >= 2 and out_wps.size() >= 2:
		var c_first: Vector2i = typed_cells[0]
		var c_second: Vector2i = typed_cells[1]
		var second_idx := c_second.y * w + c_second.x
		if tile_map.is_bridge_cell(c_second.x, c_second.y) or _ramp_bits[second_idx] != RAMP_NONE or tile_map.has_voxel_surface(c_second.x, c_second.y) or tile_map.has_rooftop_surface(c_second.x, c_second.y):
			var c0_center := tile_map.cell_center_world(c_first.x, c_first.y)
			var c1_center := tile_map.cell_center_world(c_second.x, c_second.y)
			var bridge_axis := Vector2(c1_center.x - c0_center.x, c1_center.z - c0_center.z).normalized()
			var bridge_perp := Vector2(-bridge_axis.y, bridge_axis.x)
			var perp_off := absf(bridge_perp.dot(Vector2(from_world.x - c0_center.x, from_world.z - c0_center.z)))
			if perp_off > 0.30:
				out_wps.insert(1, c0_center)
				out_edges.insert(0, "walk")
	return {"ok": true, "waypoints": out_wps, "cells": cells, "edges": out_edges}
