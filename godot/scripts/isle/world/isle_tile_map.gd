extends RefCounted
class_name IsleTileMap
## 112x96 ACNH island logical tile map (7x6 = 42 acres, 16x16 tiles per acre, 2.0m per tile).
## Single authoritative source of truth for ground type, cliff elevation, paths, chamfers,
## ramps, bridges, and sparse multi-tile object/building placements.

const WIDTH: int = 112
const HEIGHT: int = 96
const INNER_CELLS := Rect2i(6, 6, WIDTH - 12, HEIGHT - 12)
const ACRE_SIZE: int = 16
const ACRES_X: int = 7
const ACRES_Z: int = 6
const TILE_SIZE_M: float = 2.0
const LAYER_HEIGHT_M: float = 1.32
const WATER_SURFACE_Y: float = -0.22
const ORIGIN_X: float = -112.0
const ORIGIN_Z: float = -96.0
const CELL_COUNT: int = WIDTH * HEIGHT
const AIRPORT_PLANK_SIZE := Vector3(4.24, 0.08, 0.46)
const AIRPORT_PLANK_START_Z := -0.78
const AIRPORT_PLANK_SPACING := 0.54

enum Ground {
	SEA = 0,
	BEACH = 1,
	ROCK_SHORE = 2,
	GRASS = 3,
	RIVER = 4,
	POND = 5,
	WATERFALL = 6,
	PLAZA = 7,
	AIRPORT_DOCK = 8,
}

enum PathKind {
	NONE = 0,
	DIRT = 1,
	DARK_DIRT = 2,
	SAND = 3,
	STONE = 4,
	BRICK = 5,
	WOOD = 6,
	TERRACOTTA = 7,
	CUSTOM = 8,
}

var layout_id: int = 0
var island_name: String = "MaiValley"
var hemisphere: String = "north" # "north" | "south"
var native_fruit: String = "apple" # apple | orange | peach | pear | cherry
var native_flower: String = "cosmos"

var ground_arr: PackedByteArray = PackedByteArray()
var height_arr: PackedByteArray = PackedByteArray() # 0=sea/beach, 1=L1 grass, 2=L2 cliff, 3=L3 cliff
var path_arr: PackedByteArray = PackedByteArray()
var chamfer_arr: PackedByteArray = PackedByteArray() # 255=auto, 0=square, 1..15=bitmask

var ramps: Dictionary = {} # "cx,cz" -> {cx, cz, dir, style}
var bridges: Dictionary = {} # bridge_id -> {id, cx, cz, dir, span, style}
var placements: Dictionary = {} # placement_id -> {id, def_id, kind, cx, cz, w, h, rot, variant, meta}
var landmarks: Dictionary = {} # plaza_origin, airport_tile, pier_tile, secret_beach_tile, river_mouths, spawn_tile

var _placement_ids_by_acre: Dictionary = {} # Anchor acre, including tabletop children.
var _placement_order: Dictionary = {}
var placement_revision: int = 0
var placement_index_epoch: int = 0
var _occ_by_cell: Dictionary = {} # cell_idx -> blocking placement_id
var surface_children := {} # host pid -> child IDs, rebuilt on load
var _ground_by_cell: Dictionary = {} # cell_idx -> non-blocking placement_id (ground item / weed / flower)
var _bridge_cells: Dictionary = {} # cell_idx -> bridge_id
var _bridge_abutment_cells: Dictionary = {} # cell_idx -> bridge_id (bridge deck + 1-tile bank abutments)
var _ramp_by_idx: Dictionary = {} # cell_idx -> ramp Dictionary (O(1) lookup, zero String allocs)
var _ramp_approach_cells: Dictionary = {} # cell_idx -> ramp_key (ramp + top/bottom approach cells)
var _building_footprint_cells: Dictionary = {} # cell_idx -> Array[String] of building pids
var _building_porch2_cells: Dictionary = {} # cell_idx -> Array[String] of building pids (footprint + 2-tile south porch)
var _runtime_blocked_cells: Dictionary = {} # key (String) -> Vector2i; pure runtime obstacle cells (never serialized)
var _runtime_blocked_by_idx: Dictionary = {} # cell_idx (int) -> true; O(1) lookup for get_walkable_land & IsleTileNav
var _voxel_surface_by_idx: Dictionary = {} # cell_idx -> {kind:"deck"|"stair", top_vy, top_y, low_y, high_y, dir, is_cliff_stair, is_water}
var _voxel_bridge_cells: Dictionary = {} # cell_idx -> true (walkable voxel deck over water)
var _rooftop_surface_by_idx: Dictionary = {} # cell_idx -> {pid, top_y, floors, hatch, bx, bz, bw, bh, merge_l, merge_r}
var _rooftop_occ_by_cell: Dictionary = {} # cell_idx -> blocking rooftop placement pid (never overwrites house _occ_by_cell!)
var _rooftop_ground_by_cell: Dictionary = {} # cell_idx -> non-blocking rooftop rug/decor pid
var _rooftop_homes_ref: Variant = null
var tour_uses_ferry: bool = false # Transport on a tour follows the home island, independent of the destination biome.
var _dock_obstacle_boxes_cache: Array[Dictionary] = []
var _dock_cache_valid: bool = false
var _dock_cache_rev: int = -1
var _dock_cache_ferry: bool = false
var _dock_cache_lm_size: int = -1
var _dock_cache_region: String = ""
var _dock_cache_pier_side: String = ""
var _voxel_obs_by_cell: Dictionary = {} # cell_idx -> Array[Dictionary] of precomputed 1m voxel OBBs
var terrain_revision: int = 0
var nav_revision: int = 0 # Monotonic across clear(); bumped on terrain/blocking placement/ramp/bridge edits
var semantic_revision: int = 0 # Monotonic across clear(); bumped on path_arr & non-blocking flora edits
var ramp_revision: int = 0 # Monotonic across clear(); bumped ONLY on set_ramp/erase_ramp/clear/import_state
var reset_epoch: int = 0 # Monotonic across clear()/import_state(); NEVER reset!
var _ground_rev: int = 0
var _height_rev: int = 0
var _path_rev: int = 0
var _chamfer_rev: int = 0
var _ground_b64_cache: String = ""
var _ground_b64_rev: int = -1
var _height_b64_cache: String = ""
var _height_b64_rev: int = -1
var _path_b64_cache: String = ""
var _path_b64_rev: int = -1
var _chamfer_b64_cache: String = ""
var _chamfer_b64_rev: int = -1
var _bulk_edit_depth: int = 0
var _bulk_nav_dirty: bool = false
var _bulk_sem_dirty: bool = false
var _bulk_ramp_dirty: bool = false
var _acre_nav_revs: PackedInt32Array = PackedInt32Array()
var _acre_sem_revs: PackedInt32Array = PackedInt32Array()
var write_fence: bool = false # Opus Invariant #1: blocks ALL mutations to main island during Mystery Tours!

const BUILDING_PLACEMENT_KINDS: Array[String] = [
	"player_tent",
	"player_house",
	"villager_tent",
	"villager_house",
	"villager_plot",
	"housing_plot",
	"shop_t1",
	"shop_t2",
	"tailor_site",
	"tailor_shop",
	"campsite",
	"cafe_cabin",
]


func _init() -> void:
	clear()


func clear() -> void:
	ground_arr.resize(CELL_COUNT)
	height_arr.resize(CELL_COUNT)
	path_arr.resize(CELL_COUNT)
	chamfer_arr.resize(CELL_COUNT)
	ground_arr.fill(Ground.SEA)
	height_arr.fill(0)
	path_arr.fill(PathKind.NONE)
	chamfer_arr.fill(255)
	ramps.clear()
	bridges.clear()
	placements.clear()
	_clear_placement_buckets()
	landmarks.clear()
	tour_uses_ferry = false
	_dock_obstacle_boxes_cache.clear()
	_dock_cache_valid = false
	_dock_cache_rev = -1
	_dock_cache_lm_size = -1
	_voxel_obs_by_cell.clear()
	_occ_by_cell.clear()
	_ground_by_cell.clear()
	surface_children.clear()
	_bridge_cells.clear()
	_bridge_abutment_cells.clear()
	_ramp_by_idx.clear()
	_ramp_approach_cells.clear()
	_building_apron_cells.clear()
	_building_footprint_cells.clear()
	_building_porch2_cells.clear()
	_runtime_blocked_cells.clear()
	_runtime_blocked_by_idx.clear()
	_voxel_surface_by_idx.clear()
	_voxel_bridge_cells.clear()
	_voxel_obs_by_cell.clear()
	_rooftop_surface_by_idx.clear()
	_rooftop_occ_by_cell.clear()
	_rooftop_ground_by_cell.clear()
	reset_epoch += 1
	terrain_revision = 0
	nav_revision += 1
	semantic_revision += 1
	ramp_revision += 1
	_ground_rev += 1
	_height_rev += 1
	_path_rev += 1
	_chamfer_rev += 1
	_ground_b64_rev = -1
	_height_b64_rev = -1
	_path_b64_rev = -1
	_chamfer_b64_rev = -1
	_bulk_edit_depth = 0
	_bulk_nav_dirty = false
	_bulk_sem_dirty = false
	_bulk_ramp_dirty = false
	_acre_nav_revs.resize(ACRES_X * ACRES_Z)
	_acre_nav_revs.fill(nav_revision)
	_acre_sem_revs.resize(ACRES_X * ACRES_Z)
	_acre_sem_revs.fill(semantic_revision)


func begin_bulk_edit() -> void:
	_bulk_edit_depth += 1


func end_bulk_edit() -> void:
	if _bulk_edit_depth <= 0:
		return
	_bulk_edit_depth -= 1
	if _bulk_edit_depth > 0:
		return
	if _bulk_ramp_dirty:
		ramp_revision += 1
		_bulk_ramp_dirty = false
	if _bulk_nav_dirty or _bulk_sem_dirty:
		terrain_revision += 1
		if _bulk_nav_dirty:
			if landmarks.has("voxel_blocks_v1"):
				sync_voxel_runtime_blocks_from_landmarks()
			else:
				_mark_all_nav_dirty()
		elif _bulk_sem_dirty:
			semantic_revision += 1
			if _acre_sem_revs.size() != ACRES_X * ACRES_Z:
				_acre_sem_revs.resize(ACRES_X * ACRES_Z)
			_acre_sem_revs.fill(semantic_revision)
		_bulk_nav_dirty = false
		_bulk_sem_dirty = false


func _mark_sem_dirty_rect(cx0: int, cz0: int, cx1: int, cz1: int) -> void:
	semantic_revision += 1
	if _acre_sem_revs.size() != ACRES_X * ACRES_Z:
		_acre_sem_revs.resize(ACRES_X * ACRES_Z)
		_acre_sem_revs.fill(semantic_revision)
		return
	var ax0 := clampi((cx0 - 1) / ACRE_SIZE, 0, ACRES_X - 1)
	var az0 := clampi((cz0 - 1) / ACRE_SIZE, 0, ACRES_Z - 1)
	var ax1 := clampi((cx1 + 1) / ACRE_SIZE, 0, ACRES_X - 1)
	var az1 := clampi((cz1 + 1) / ACRE_SIZE, 0, ACRES_Z - 1)
	for az in range(az0, az1 + 1):
		for ax in range(ax0, ax1 + 1):
			_acre_sem_revs[az * ACRES_X + ax] = semantic_revision


func _mark_nav_dirty_rect(cx0: int, cz0: int, cx1: int, cz1: int) -> void:
	nav_revision += 1
	if _acre_nav_revs.size() != ACRES_X * ACRES_Z:
		_acre_nav_revs.resize(ACRES_X * ACRES_Z)
		_acre_nav_revs.fill(nav_revision)
		return
	var ax0 := clampi((cx0 - 1) / ACRE_SIZE, 0, ACRES_X - 1)
	var az0 := clampi((cz0 - 1) / ACRE_SIZE, 0, ACRES_Z - 1)
	var ax1 := clampi((cx1 + 1) / ACRE_SIZE, 0, ACRES_X - 1)
	var az1 := clampi((cz1 + 1) / ACRE_SIZE, 0, ACRES_Z - 1)
	for az in range(az0, az1 + 1):
		for ax in range(ax0, ax1 + 1):
			_acre_nav_revs[az * ACRES_X + ax] = nav_revision


func _mark_all_nav_dirty() -> void:
	nav_revision += 1
	semantic_revision += 1
	if _acre_nav_revs.size() != ACRES_X * ACRES_Z:
		_acre_nav_revs.resize(ACRES_X * ACRES_Z)
	_acre_nav_revs.fill(nav_revision)
	if _acre_sem_revs.size() != ACRES_X * ACRES_Z:
		_acre_sem_revs.resize(ACRES_X * ACRES_Z)
	_acre_sem_revs.fill(semantic_revision)


static func in_bounds(cx: int, cz: int) -> bool:
	return cx >= 0 and cx < WIDTH and cz >= 0 and cz < HEIGHT


static func idx(cx: int, cz: int) -> int:
	return cz * WIDTH + cx


static func cell_to_acre(cx: int, cz: int) -> Vector2i:
	return Vector2i(clampi(cx / ACRE_SIZE, 0, ACRES_X - 1), clampi(cz / ACRE_SIZE, 0, ACRES_Z - 1))


static func world_to_cell(wx: float, wz: float) -> Vector2i:
	var cx := int(floor((wx - ORIGIN_X) / TILE_SIZE_M))
	var cz := int(floor((wz - ORIGIN_Z) / TILE_SIZE_M))
	return Vector2i(clampi(cx, 0, WIDTH - 1), clampi(cz, 0, HEIGHT - 1))


static func cell_center_xz(cx: int, cz: int) -> Vector2:
	return Vector2(
		ORIGIN_X + (float(cx) + 0.5) * TILE_SIZE_M,
		ORIGIN_Z + (float(cz) + 0.5) * TILE_SIZE_M
	)


static func tier_y(lv: int) -> float:
	if lv <= 0:
		return -0.18 # Beach / coastal apron slightly below L1 grass
	return float(lv - 1) * LAYER_HEIGHT_M


func get_ground(cx: int, cz: int) -> int:
	if not in_bounds(cx, cz):
		return Ground.SEA
	return ground_arr[idx(cx, cz)]


func set_ground(cx: int, cz: int, g: int) -> void:
	if write_fence or not in_bounds(cx, cz):
		return
	var i := idx(cx, cz)
	var v := clampi(g, 0, 8)
	if ground_arr[i] != v:
		ground_arr[i] = v
		_ground_rev += 1
		if _bulk_edit_depth > 0:
			_bulk_nav_dirty = true
			return
		terrain_revision += 1
		_mark_nav_dirty_rect(cx, cz, cx, cz)
		if landmarks.has("voxel_blocks_v1"):
			_resync_voxel_cell_and_neighbors(cx, cz)


func get_height(cx: int, cz: int) -> int:
	if not in_bounds(cx, cz):
		return 0
	return height_arr[idx(cx, cz)]


func set_height(cx: int, cz: int, h: int) -> void:
	if write_fence or not in_bounds(cx, cz):
		return
	var i := idx(cx, cz)
	var v := clampi(h, 0, 3)
	if height_arr[i] != v:
		height_arr[i] = v
		_height_rev += 1
		if _bulk_edit_depth > 0:
			_bulk_nav_dirty = true
			return
		terrain_revision += 1
		_mark_nav_dirty_rect(cx, cz, cx, cz)
		if landmarks.has("voxel_blocks_v1"):
			_resync_voxel_cell_and_neighbors(cx, cz)


func get_path(cx: int, cz: int) -> int:
	if not in_bounds(cx, cz):
		return PathKind.NONE
	return path_arr[idx(cx, cz)]


func set_path(cx: int, cz: int, p: int) -> void:
	if write_fence or not in_bounds(cx, cz):
		return
	var i := idx(cx, cz)
	var v := clampi(p, 0, 8)
	if path_arr[i] != v:
		path_arr[i] = v
		_path_rev += 1
		if _bulk_edit_depth > 0:
			_bulk_sem_dirty = true
			return
		terrain_revision += 1
		_mark_sem_dirty_rect(cx, cz, cx, cz)


func get_terrain_revisions() -> Vector3i:
	return Vector3i(terrain_revision, nav_revision, semantic_revision)


func get_chamfer(cx: int, cz: int) -> int:
	if not in_bounds(cx, cz):
		return 0
	return chamfer_arr[idx(cx, cz)]


func set_chamfer(cx: int, cz: int, mask_val: int) -> void:
	if write_fence or not in_bounds(cx, cz):
		return
	var i := idx(cx, cz)
	var v := clampi(mask_val, 0, 255)
	if chamfer_arr[i] != v:
		chamfer_arr[i] = v
		_chamfer_rev += 1
		if _bulk_edit_depth > 0:
			return
		terrain_revision += 1


func is_water_cell(cx: int, cz: int) -> bool:
	return _is_water_ground(get_ground(cx, cz))


static func _is_water_ground(g: int) -> bool:
	return g == Ground.SEA or g == Ground.RIVER or g == Ground.POND or g == Ground.WATERFALL


func is_freshwater_cell(cx: int, cz: int) -> bool:
	var g := get_ground(cx, cz)
	return g == Ground.RIVER or g == Ground.POND or g == Ground.WATERFALL


func is_low_shore(cx: int, cz: int) -> bool:
	if cx < 1 or cz < 1 or cx >= WIDTH - 1 or cz >= HEIGHT - 1:
		return false
	var i := idx(cx, cz)
	if height_arr[i] > 1 or (ground_arr[i] != Ground.GRASS and ground_arr[i] != Ground.ROCK_SHORE):
		return false
	return ground_arr[i - 1] == Ground.SEA or ground_arr[i + 1] == Ground.SEA or ground_arr[i - WIDTH] == Ground.SEA or ground_arr[i + WIDTH] == Ground.SEA


func is_bridge_cell(cx: int, cz: int) -> bool:
	if _bridge_cells.is_empty():
		return false
	return in_bounds(cx, cz) and _bridge_cells.has(idx(cx, cz))


func get_ramp_at(cx: int, cz: int) -> Dictionary:
	if ramps.is_empty() or not in_bounds(cx, cz):
		return {}
	if _ramp_by_idx.size() != ramps.size():
		_rebuild_ramp_index()
	return _ramp_by_idx.get(idx(cx, cz), {}) as Dictionary


func _rebuild_ramp_index() -> void:
	_ramp_by_idx.clear()
	_ramp_approach_cells.clear()
	for rk in ramps.keys():
		var rv: Variant = ramps[rk]
		if not (rv is Dictionary):
			continue
		var rd := rv as Dictionary
		var rx := int(rd.get("cx", -1))
		var rz := int(rd.get("cz", -1))
		if not in_bounds(rx, rz):
			continue
		var rci := idx(rx, rz)
		_ramp_by_idx[rci] = rd
		_ramp_approach_cells[rci] = String(rk)
		var dv := Vector2i(0, -1)
		match String(rd.get("dir", "north")):
			"south": dv = Vector2i(0, 1)
			"east": dv = Vector2i(1, 0)
			"west": dv = Vector2i(-1, 0)
			_: dv = Vector2i(0, -1)
		if in_bounds(rx + dv.x, rz + dv.y):
			_ramp_approach_cells[idx(rx + dv.x, rz + dv.y)] = String(rk)
		if in_bounds(rx - dv.x, rz - dv.y):
			_ramp_approach_cells[idx(rx - dv.x, rz - dv.y)] = String(rk)


func set_ramp(cx: int, cz: int, dir: String, style: String = "stone") -> void:
	if write_fence or not in_bounds(cx, cz):
		return
	var key := "%d,%d" % [cx, cz]
	ramps[key] = {"cx": cx, "cz": cz, "dir": dir, "style": style}
	_rebuild_ramp_index()
	if _bulk_edit_depth > 0:
		_bulk_ramp_dirty = true
		_bulk_nav_dirty = true
		return
	ramp_revision += 1
	terrain_revision += 1
	_mark_nav_dirty_rect(cx, cz, cx, cz)


func erase_ramp(cx: int, cz: int) -> void:
	if write_fence:
		return
	var key := "%d,%d" % [cx, cz]
	if ramps.erase(key):
		_rebuild_ramp_index()
		if _bulk_edit_depth > 0:
			_bulk_ramp_dirty = true
			_bulk_nav_dirty = true
			return
		ramp_revision += 1
		terrain_revision += 1
		_mark_nav_dirty_rect(cx, cz, cx, cz)


func add_bridge(bridge_id: String, cx: int, cz: int, dir: String, span: int = 3, style: String = "log_bridge") -> bool:
	if write_fence or bridge_id.is_empty():
		return false
	var has_old := bridges.has(bridge_id)
	var old_cx := 0
	var old_cz := 0
	var old_span := 3
	if has_old and bridges[bridge_id] is Dictionary:
		var ob: Dictionary = bridges[bridge_id] as Dictionary
		old_cx = int(ob.get("cx", 0))
		old_cz = int(ob.get("cz", 0))
		old_span = clampi(int(ob.get("span", 3)), 2, 5)
	# Opus G2: canonicalize direction ("east" or "south") & store clamped span 2..5 so visuals & nav match!
	var c_dir := "east" if (dir == "east" or dir == "west") else "south"
	var c_span := clampi(span, 2, 5)
	bridges[bridge_id] = {"id": bridge_id, "cx": cx, "cz": cz, "dir": c_dir, "span": c_span, "style": style}
	_rebuild_bridge_index()
	if _bulk_edit_depth > 0:
		_bulk_nav_dirty = true
		return true
	terrain_revision += 1
	if has_old:
		_mark_nav_dirty_rect(old_cx, old_cz, old_cx + old_span, old_cz + old_span)
		_mark_sem_dirty_rect(old_cx, old_cz, old_cx + old_span, old_cz + old_span)
	_mark_nav_dirty_rect(cx, cz, cx + c_span, cz + c_span)
	_mark_sem_dirty_rect(cx, cz, cx + c_span, cz + c_span)
	return true


func remove_bridge(bridge_id: String) -> void:
	if write_fence:
		return
	if bridges.erase(bridge_id):
		_rebuild_bridge_index()
		terrain_revision += 1
		_mark_all_nav_dirty()


func _rebuild_bridge_index() -> void:
	_bridge_cells.clear()
	_bridge_abutment_cells.clear()
	for bid_k in bridges.keys():
		var bd: Dictionary = bridges[bid_k] as Dictionary
		var cx: int = int(bd.get("cx", 0))
		var cz: int = int(bd.get("cz", 0))
		var dir: String = String(bd.get("dir", "east"))
		var span: int = clampi(int(bd.get("span", 3)), 2, 5)
		var bid_s := String(bid_k)
		var is_horiz := (dir == "east" or dir == "west")
		var dx := 1 if is_horiz else 0
		var dz := 0 if is_horiz else 1
		for i in range(span):
			for side in range(2): # 2 tiles wide (4m) ACNH bridge
				var tx := cx + dx * i + (0 if is_horiz else side)
				var tz := cz + dz * i + (side if is_horiz else 0)
				if in_bounds(tx, tz):
					var ci := idx(tx, tz)
					_bridge_cells[ci] = bid_s
					_bridge_abutment_cells[ci] = bid_s
		for side in range(2):
			if is_horiz:
				if in_bounds(cx - 1, cz + side):
					_bridge_abutment_cells[idx(cx - 1, cz + side)] = bid_s
				if in_bounds(cx + span, cz + side):
					_bridge_abutment_cells[idx(cx + span, cz + side)] = bid_s
			else:
				if in_bounds(cx + side, cz - 1):
					_bridge_abutment_cells[idx(cx + side, cz - 1)] = bid_s
				if in_bounds(cx + side, cz + span):
					_bridge_abutment_cells[idx(cx + side, cz + span)] = bid_s


func walk_height(cx: int, cz: int) -> int:
	if not is_bridge_cell(cx, cz):
		return get_height(cx, cz)
	var b: Dictionary = bridges.get(_bridge_cells[idx(cx, cz)], {})
	if b.is_empty():
		# A navigation-only crossing has no bank record; use its authored deck level.
		return get_height(cx, cz)
	var step := Vector2i.RIGHT if b.dir == "east" else Vector2i.DOWN
	return get_height(int(b.cx) - step.x, int(b.cz) - step.y)


func airport_base_world() -> Vector3:
	var cell := get_airport_tile()
	var xz := cell_center_xz(cell.x, cell.y)
	return Vector3(xz.x, tier_y(get_height(cell.x, cell.y)), xz.y)


func airport_pier_end_z() -> float:
	var ferry := tour_uses_ferry if landmarks.has("tour_archetype") else is_lake()
	return 6.65 if ferry else 6.85


func airport_plank_count() -> int:
	return floori((airport_pier_end_z() - AIRPORT_PLANK_START_Z) / AIRPORT_PLANK_SPACING) + 1


func airport_deck_bounds() -> AABB:
	# Follow the first and last board edges, bridging the narrow gaps between boards.
	var size := AIRPORT_PLANK_SIZE
	var start := Vector3(-size.x * 0.5, 0.0, AIRPORT_PLANK_START_Z - size.z * 0.5)
	size.z += (airport_plank_count() - 1) * AIRPORT_PLANK_SPACING
	return AABB(start, size)


func cell_surface_y(cx: int, cz: int, xz: Vector2 = Vector2.INF) -> float:
	if in_bounds(cx, cz):
		var ci_s := idx(cx, cz)
		if not _voxel_surface_by_idx.is_empty():
			var vs_v: Variant = _voxel_surface_by_idx.get(ci_s, null)
			if vs_v is Dictionary:
				var vs := vs_v as Dictionary
				if String(vs.get("kind", "")) == "deck":
					return float(vs.get("top_y", tier_y(get_height(cx, cz))))
				var p_xz := cell_center_xz(cx, cz) if xz == Vector2.INF else xz
				var x0 := ORIGIN_X + float(cx) * TILE_SIZE_M
				var z0 := ORIGIN_Z + float(cz) * TILE_SIZE_M
				var u := clampf((p_xz.x - x0) / TILE_SIZE_M, 0.0, 1.0)
				var v := clampf((p_xz.y - z0) / TILE_SIZE_M, 0.0, 1.0)
				var t := 0.5
				match String(vs.get("dir", "north")):
					"north": t = 1.0 - v
					"south": t = v
					"east": t = u
					"west": t = 1.0 - u
				return lerpf(float(vs.get("low_y", 0.0)), float(vs.get("high_y", 1.0)), t)
		if not _rooftop_surface_by_idx.is_empty():
			var rs_v: Variant = _rooftop_surface_by_idx.get(ci_s, null)
			if rs_v is Dictionary:
				return float((rs_v as Dictionary).get("top_y", tier_y(get_height(cx, cz)) + 4.88))
	if is_bridge_cell(cx, cz):
		return tier_y(walk_height(cx, cz)) + 0.14
	var lv := get_height(cx, cz)
	var g := get_ground(cx, cz)
	if _is_water_ground(g):
		return tier_y(lv) - 0.20
	if g == Ground.AIRPORT_DOCK and landmarks.has("airport_tile") and not is_harbor_bay():
		var p := cell_center_xz(cx, cz) if xz == Vector2.INF else xz
		var base := airport_base_world()
		var deck := airport_deck_bounds()
		if deck.has_point(Vector3(p.x - base.x, 0.0, p.y - base.z)):
			return base.y + deck.end.y
	return tier_y(lv)


func world_surface_y(wx: float, wz: float) -> float:
	var c := world_to_cell(wx, wz)
	var ramp := get_ramp_at(c.x, c.y)
	if not ramp.is_empty():
		var lv := get_height(c.x, c.y)
		var base_y := tier_y(lv)
		var x0 := ORIGIN_X + float(c.x) * TILE_SIZE_M
		var z0 := ORIGIN_Z + float(c.y) * TILE_SIZE_M
		var u := clampf((wx - x0) / TILE_SIZE_M, 0.0, 1.0)
		var v := clampf((wz - z0) / TILE_SIZE_M, 0.0, 1.0)
		var t := 0.0
		match String(ramp.get("dir", "north")):
			"north": t = 1.0 - v
			"south": t = v
			"east": t = u
			"west": t = 1.0 - u
		return base_y + t * LAYER_HEIGHT_M
	return cell_surface_y(c.x, c.y, Vector2(wx, wz))


func cell_center_world(cx: int, cz: int) -> Vector3:
	var xz := cell_center_xz(cx, cz)
	return Vector3(xz.x, world_surface_y(xz.x, xz.y), xz.y)


func get_effective_chamfer_mask(cx: int, cz: int) -> int:
	var raw := get_chamfer(cx, cz)
	if raw != 255:
		return raw & 15
	if is_water_cell(cx, cz):
		return 0
	var lv := get_height(cx, cz)
	if lv <= 1:
		return 0
	var n_low := get_height(cx, cz - 1) < lv
	var s_low := get_height(cx, cz + 1) < lv
	var w_low := get_height(cx - 1, cz) < lv
	var e_low := get_height(cx + 1, cz) < lv
	var mask := 0
	if n_low and w_low: mask |= 1
	if n_low and e_low: mask |= 2
	if s_low and e_low: mask |= 4
	if s_low and w_low: mask |= 8
	return mask


var _building_apron_cells: Dictionary = {} # cell_idx -> Array[String] of building pids


static func is_building_placement_kind(kind: String) -> bool:
	return BUILDING_PLACEMENT_KINDS.has(kind)


func _update_cell_pid_map(map_ref: Dictionary, ci: int, pid: String, is_add: bool) -> void:
	if is_add:
		var arr: Array = map_ref.get(ci, []) as Array
		if not arr.has(pid):
			arr.append(pid)
			map_ref[ci] = arr
	elif map_ref.has(ci):
		var arr2: Array = map_ref[ci] as Array
		arr2.erase(pid)
		if arr2.is_empty():
			map_ref.erase(ci)
		else:
			map_ref[ci] = arr2


func _update_building_apron_index(pid: String, p: Dictionary, is_add: bool) -> void:
	if pid.is_empty() or not is_building_placement_kind(String(p.get("kind", ""))):
		return
	var bx := int(p.get("cx", 0))
	var bz := int(p.get("cz", 0))
	var bw := clampi(int(p.get("w", 1)), 1, 16)
	var bh := clampi(int(p.get("h", 1)), 1, 16)
	# Maintain O(1) footprint + 2-tile south porch locked-cell index alongside 1-tile south doorway apron.
	for dz in range(bh + 2):
		var tz := bz + dz
		if tz < 0 or tz >= HEIGHT:
			continue
		var in_fp := dz < bh
		var is_apron := dz == bh
		for dx in range(bw):
			var tx := bx + dx
			if tx < 0 or tx >= WIDTH:
				continue
			var ci := idx(tx, tz)
			_update_cell_pid_map(_building_porch2_cells, ci, pid, is_add)
			if in_fp:
				_update_cell_pid_map(_building_footprint_cells, ci, pid, is_add)
			elif is_apron:
				_update_cell_pid_map(_building_apron_cells, ci, pid, is_add)


func is_bridge_or_abutment_cell(cx: int, cz: int) -> bool:
	if _bridge_abutment_cells.is_empty() or not in_bounds(cx, cz):
		return false
	return _bridge_abutment_cells.has(idx(cx, cz))


func is_ramp_or_approach_cell(cx: int, cz: int) -> bool:
	if ramps.is_empty() or not in_bounds(cx, cz):
		return false
	if _ramp_by_idx.size() != ramps.size():
		_rebuild_ramp_index()
	return _ramp_approach_cells.has(idx(cx, cz))


func is_building_terraform_locked_cell(cx: int, cz: int, include_porch: bool = true, ignore_pid: String = "") -> bool:
	## O(1) incremental locked-cell lookup for building footprints (and optional 2-tile south porch apron).
	if not in_bounds(cx, cz):
		return false
	var ci := idx(cx, cz)
	var tbl := _building_porch2_cells if include_porch else _building_footprint_cells
	if not tbl.has(ci):
		return false
	if ignore_pid.is_empty():
		return true
	for bpid in (tbl[ci] as Array):
		if String(bpid) != ignore_pid:
			return true
	return false


func is_terraform_locked_cell(cx: int, cz: int, op: String = "cliff_up") -> bool:
	## O(1) incremental locked-cell index check covering bridges/abutments, ramps/approaches, buildings+porches, and placements.
	if not in_bounds(cx, cz):
		return true
	var is_path := (op == "path")
	if is_bridge_cell(cx, cz) or (not is_path and is_bridge_or_abutment_cell(cx, cz)):
		return true
	if not get_ramp_at(cx, cz).is_empty() or (not is_path and is_ramp_or_approach_cell(cx, cz)):
		return true
	if is_building_terraform_locked_cell(cx, cz, not is_path):
		return true
	var ci := idx(cx, cz)
	return _occ_by_cell.has(ci) or _ground_by_cell.has(ci)


func is_plaza_landmark_cell(cx: int, cz: int) -> bool:
	## Resident Services Pavilion / Town Hall + flanking ATM & DIY bench occupy the north 4x2 core of the 6x5 Plaza.
	## When landmarks["open_plaza_center"] is enabled (partner mode), only the flanking terminal (po.x+1)
	## and workbench (po.x+4) columns are blocked, leaving the center 2x2 (po.x+2..3, po.y..po.y+1) open
	## so the player can either place Partner's Cabin right on the plaza center or keep it an open square!
	if get_ground(cx, cz) != Ground.PLAZA or is_harbor_bay():
		return false
	if not landmarks.has("layout_name") or not landmarks.has("plaza_origin"):
		return false
	if bool(landmarks.get("plaza_props_movable", false)):
		return false
	var po := get_plaza_origin()
	if bool(landmarks.get("open_plaza_center", false)):
		return (cx == po.x + 1 or cx == po.x + 4) and cz >= po.y and cz <= po.y + 1
	return cx >= po.x + 1 and cx <= po.x + 4 and cz >= po.y and cz <= po.y + 1


func get_plaza_cabin_cell() -> Vector2i:
	var po := get_plaza_origin()
	return Vector2i(po.x + 2, po.y)


func is_plaza_curb_clearance_cell(cx: int, cz: int) -> bool:
	## Keeps outdoor furniture/trees off the 1-tile north stone curb & eave strip directly behind Resident Services!
	if is_harbor_bay():
		return false
	if not landmarks.has("layout_name") or not landmarks.has("plaza_origin"):
		return false
	if bool(landmarks.get("plaza_props_movable", false)):
		return false
	var po := get_plaza_origin()
	return cx >= po.x and cx <= po.x + 5 and cz == po.y - 1


func is_building_doorway_or_apron_cell(cx: int, cz: int, ignore_pid: String = "") -> bool:
	## O(1) lookup: returns true when (cx, cz) lies on the immediate south doorway / front steps / mailbox row
	## of any building placement so outdoor furniture, fences & trees NEVER block doors or clip into front steps!
	if not in_bounds(cx, cz):
		return false
	var ci := idx(cx, cz)
	if not _building_apron_cells.has(ci):
		return false
	if ignore_pid.is_empty():
		return true
	for bpid in (_building_apron_cells[ci] as Array):
		if String(bpid) != ignore_pid:
			return true
	return false


func can_place_footprint(cx: int, cz: int, w: int, h: int, allow_beach: bool = false, allow_non_blocking: bool = false, ignore_pid: String = "", allow_plaza: bool = false) -> bool:
	var base_lv := get_height(cx, cz)
	var base_sy := cell_surface_y(cx, cz) if in_bounds(cx, cz) else 0.0
	for dz in range(h):
		for dx in range(w):
			var tx := cx + dx
			var tz := cz + dz
			if not in_bounds(tx, tz) or is_boundary_ridge(tx, tz) or is_gatehouse_cell(tx, tz) or is_plaza_landmark_cell(tx, tz) or is_plaza_curb_clearance_cell(tx, tz):
				return false
			var is_vox_deck := allow_beach and has_voxel_deck(tx, tz)
			var is_rooftop := allow_beach and has_rooftop_surface(tx, tz)
			var g := get_ground(tx, tz)
			if g == Ground.WATERFALL or g == Ground.AIRPORT_DOCK:
				return false
			if not is_vox_deck and not is_rooftop and (g == Ground.SEA or g == Ground.RIVER or g == Ground.POND):
				return false
			if not allow_plaza and g == Ground.PLAZA:
				return false
			if not is_vox_deck and not is_rooftop and not allow_beach and (g == Ground.BEACH or g == Ground.ROCK_SHORE):
				return false
			if not is_vox_deck and not is_rooftop and get_height(tx, tz) != base_lv:
				return false
			if absf(cell_surface_y(tx, tz) - base_sy) > 0.04:
				return false
			if not get_ramp_at(tx, tz).is_empty() or is_bridge_cell(tx, tz) or is_voxel_stair(tx, tz):
				return false
			if not allow_non_blocking:
				var ci := idx(tx, tz)
				if is_rooftop:
					if is_rooftop_hatch_cell(tx, tz):
						return false
					if _rooftop_occ_by_cell.has(ci) and (ignore_pid.is_empty() or String(_rooftop_occ_by_cell[ci]) != ignore_pid):
						return false
					if _rooftop_ground_by_cell.has(ci) and (ignore_pid.is_empty() or String(_rooftop_ground_by_cell[ci]) != ignore_pid):
						return false
					if is_runtime_blocked_cell(tx, tz):
						return false
				else:
					if _occ_by_cell.has(ci) and (ignore_pid.is_empty() or String(_occ_by_cell[ci]) != ignore_pid):
						return false
					if _ground_by_cell.has(ci) and (ignore_pid.is_empty() or String(_ground_by_cell[ci]) != ignore_pid):
						return false
					if is_runtime_blocked_cell(tx, tz) or (not is_vox_deck and has_low_voxel_block_in_cell(tx, tz)):
						return false
					if is_building_doorway_or_apron_cell(tx, tz, ignore_pid):
						return false
	return true


func _clear_placement_buckets() -> void:
	_placement_ids_by_acre.clear()
	_placement_order.clear()
	placement_revision += 1
	placement_index_epoch += 1


func _index_placement_anchor(pid: String, cx: int, cz: int) -> void:
	var acre := cell_to_acre(cx, cz)
	if not _placement_ids_by_acre.has(acre):
		_placement_ids_by_acre[acre] = {}
	_placement_ids_by_acre[acre][pid] = true
	placement_revision += 1
	_placement_order[pid] = placement_revision


func placement_ids_in_acre(acre: Vector2i) -> Array:
	return _placement_ids_by_acre.get(acre, {}).keys()


func placement_ids_in_window(center: Vector2i, radius: int) -> Array:
	# Preserve placement order for deterministic perches, decorations and other capped selections.
	var ids := []
	for az in range(maxi(0, center.y - radius), mini(ACRES_Z, center.y + radius + 1)):
		for ax in range(maxi(0, center.x - radius), mini(ACRES_X, center.x + radius + 1)):
			ids.append_array(placement_ids_in_acre(Vector2i(ax, az)))
	ids.sort_custom(func(a: String, b: String) -> bool: return _placement_order[a] < _placement_order[b])
	return ids


func add_placement(entry: Dictionary) -> bool:
	if write_fence:
		return false
	var pid := String(entry.get("id", ""))
	if pid.is_empty() or placements.has(pid):
		return false
	var cx := int(entry.get("cx", 0))
	var cz := int(entry.get("cz", 0))
	var w := clampi(int(entry.get("w", 1)), 1, 16)
	var h := clampi(int(entry.get("h", 1)), 1, 16)
	var blocking: bool = bool(entry.get("blocking", true))
	var host_id := String(entry.get("meta", {}).get("host_pid", ""))
	if not host_id.is_empty():
		if is_voxel_surface_host(host_id):
			var vc := parse_voxel_surface_host(host_id)
			if blocking or vc.x < 0 or vc != Vector2i(cx, cz) or String(entry.get("kind", "")) != "furniture":
				return false
			var vslot := int(entry.get("meta", {}).get("surface_slot", -1))
			if vslot < 0 or vslot > 3:
				return false
			var slot_ok := false
			for sl in get_voxel_surface_slots(vc.x, vc.y):
				if int(sl.get("slot", -1)) == vslot:
					slot_ok = true
					break
			if not slot_ok:
				return false
			if not surface_children.has(host_id):
				surface_children[host_id] = []
			for sibling in surface_children[host_id]:
				if int(placements[sibling].meta.surface_slot) == vslot:
					return false
			surface_children[host_id].append(pid)
			placements[pid] = entry.duplicate(true)
			_index_placement_anchor(pid, cx, cz)
			return true
		var host: Dictionary = placements.get(host_id, {})
		if blocking or host.get("meta", {}).has("host_pid") or host.get("kind") != "furniture" or entry.get("kind") != "furniture" or not Rect2i(host.cx, host.cz, host.w, host.h).has_point(Vector2i(cx, cz)):
			return false
		if not surface_children.has(host_id):
			surface_children[host_id] = []
		for sibling in surface_children[host_id]:
			if placements[sibling].meta.surface_slot == entry.meta.surface_slot:
				return false
		surface_children[host_id].append(pid)
		placements[pid] = entry.duplicate(true)
		_index_placement_anchor(pid, cx, cz)
		return true
	var pk_add := String(entry.get("kind", ""))
	var is_rooftop_item := false
	var rooftop_host_pid := ""
	if pk_add in ["furniture", "fence"] and has_rooftop_surface(cx, cz):
		var rt_all := true
		var rt_y0 := float(get_rooftop_surface(cx, cz).get("top_y", -99.0))
		rooftop_host_pid = String(get_rooftop_surface(cx, cz).get("pid", ""))
		for dz_r in range(h):
			for dx_r in range(w):
				var tx_r := cx + dx_r
				var tz_r := cz + dz_r
				if not has_rooftop_surface(tx_r, tz_r):
					rt_all = false
					break
				var rsd := get_rooftop_surface(tx_r, tz_r)
				if absf(float(rsd.get("top_y", -99.0)) - rt_y0) > 0.04:
					rt_all = false
					break
				if blocking and is_rooftop_hatch_cell(tx_r, tz_r):
					rt_all = false
					break
				var ci_r := idx(tx_r, tz_r)
				if _rooftop_occ_by_cell.has(ci_r) and String(_rooftop_occ_by_cell[ci_r]) != pid:
					rt_all = false
					break
				if _rooftop_ground_by_cell.has(ci_r) and String(_rooftop_ground_by_cell[ci_r]) != pid:
					rt_all = false
					break
			if not rt_all:
				break
		if rt_all:
			is_rooftop_item = true

	var allow_infra := pk_add in ["construction_site", "bridge_furniture", "incline_furniture"]
	if not is_rooftop_item:
		for dz in range(h):
			for dx in range(w):
				if not in_bounds(cx + dx, cz + dz):
					return false
				if blocking and not allow_infra and (is_bridge_or_abutment_cell(cx + dx, cz + dz) or is_ramp_or_approach_cell(cx + dx, cz + dz)):
					return false
				# Opus G3: refuse placing regular items/buildings onto bridge or ramp cells!
				if not allow_infra and (is_bridge_cell(cx + dx, cz + dz) or not get_ramp_at(cx + dx, cz + dz).is_empty()):
					return false
				var ci := idx(cx + dx, cz + dz)
				if _occ_by_cell.has(ci) and String(_occ_by_cell[ci]) != pid:
					return false
				if _ground_by_cell.has(ci) and String(_ground_by_cell[ci]) != pid:
					return false
	var stored := entry.duplicate(true)
	stored["w"] = w
	stored["h"] = h
	if is_rooftop_item:
		var smeta: Dictionary = (stored.get("meta", {}) as Dictionary).duplicate(true) if (stored.get("meta") is Dictionary) else {}
		smeta["on_rooftop_pid"] = rooftop_host_pid
		stored["meta"] = smeta
	placements[pid] = stored
	_index_placement_anchor(pid, cx, cz)
	if is_rooftop_item:
		for dz in range(h):
			for dx in range(w):
				if blocking:
					_rooftop_occ_by_cell[idx(cx + dx, cz + dz)] = pid
				else:
					_rooftop_ground_by_cell[idx(cx + dx, cz + dz)] = pid
		if _bulk_edit_depth > 0:
			_bulk_nav_dirty = true
		else:
			_mark_nav_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
		return true
	_update_building_apron_index(pid, stored, true)
	if blocking:
		for dz in range(h):
			for dx in range(w):
				_occ_by_cell[idx(cx + dx, cz + dz)] = pid
		if _bulk_edit_depth > 0:
			_bulk_nav_dirty = true
		else:
			_mark_nav_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
	else:
		for dz in range(h):
			for dx in range(w):
				if stored.get("item_id") == "furn_south_wood_gazebo" and dz == 0:
					_occ_by_cell[idx(cx + dx, cz + dz)] = pid
				elif stored.get("item_id") != "furn_wisteria_pergola" or dx == 0:
					_ground_by_cell[idx(cx + dx, cz + dz)] = pid
		if stored.get("item_id") == "furn_south_wood_gazebo":
			_mark_nav_dirty_rect(cx, cz, cx + w - 1, cz)
		if _bulk_edit_depth > 0:
			_bulk_sem_dirty = true
		else:
			_mark_sem_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
	if pk_add == "player_house":
		rebuild_rooftop_surfaces(_rooftop_homes_ref)
		_resync_voxel_around_rect(cx, cz, w, h)
	return true


func update_placement(pid: String, updated: Dictionary) -> bool:
	## Strict write_fence-guarded in-place update for existing placements (NEVER bypass placements[] directly!).
	if write_fence or pid.is_empty() or not placements.has(pid):
		return false
	var old := placements[pid] as Dictionary
	var copy := updated.duplicate(true)
	copy["id"] = pid
	var cx := int(copy.get("cx", 0))
	var cz := int(copy.get("cz", 0))
	var w := clampi(int(copy.get("w", 1)), 1, 16)
	var h := clampi(int(copy.get("h", 1)), 1, 16)
	copy["w"] = w
	copy["h"] = h
	var geometry_changed := (
		String(old.get("kind", "")) != String(copy.get("kind", ""))
		or bool(old.get("blocking", true)) != bool(copy.get("blocking", true))
		or int(old.get("cx", 0)) != cx
		or int(old.get("cz", 0)) != cz
		or int(old.get("w", 1)) != w
		or int(old.get("h", 1)) != h
	)
	if geometry_changed:
		# Validate copy footprint BEFORE mutating indices so failed updates can never delete `old`!
		var allow_infra := String(copy.get("kind", "")) in ["construction_site", "bridge_furniture", "incline_furniture"]
		for dz in range(h):
			for dx in range(w):
				if not in_bounds(cx + dx, cz + dz):
					return false
				if not allow_infra and (is_bridge_cell(cx + dx, cz + dz) or not get_ramp_at(cx + dx, cz + dz).is_empty()):
					return false
				var ci := idx(cx + dx, cz + dz)
				if _occ_by_cell.has(ci) and String(_occ_by_cell[ci]) != pid:
					return false
				if _ground_by_cell.has(ci) and String(_ground_by_cell[ci]) != pid:
					return false
		remove_placement(pid)
		if not add_placement(copy):
			add_placement(old)
			return false
		return true
	var old_def := String(old.get("def_id", ""))
	var old_item := String(old.get("item_id", ""))
	placements[pid] = copy
	placement_revision += 1
	if not bool(copy.get("blocking", true)) and (old_def != String(copy.get("def_id", "")) or old_item != String(copy.get("item_id", ""))):
		_mark_sem_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
	if String(copy.get("kind", "")) == "player_house" or String(old.get("kind", "")) == "player_house":
		rebuild_rooftop_surfaces(_rooftop_homes_ref)
		_resync_voxel_around_rect(cx, cz, w, h)
	return true


func remove_placement(pid: String) -> Dictionary:
	if write_fence:
		return {}
	if not placements.has(pid):
		return {}
	var old: Dictionary = placements[pid] as Dictionary
	placements.erase(pid)
	_placement_ids_by_acre[cell_to_acre(int(old.get("cx", 0)), int(old.get("cz", 0)))].erase(pid)
	_placement_order.erase(pid)
	placement_revision += 1
	var host_id := String(old.get("meta", {}).get("host_pid", ""))
	if surface_children.has(host_id):
		surface_children[host_id].erase(pid)
		if surface_children[host_id].is_empty():
			surface_children.erase(host_id)
	_update_building_apron_index(pid, old, false)
	var cx := int(old.get("cx", 0))
	var cz := int(old.get("cz", 0))
	var w := clampi(int(old.get("w", 1)), 1, 16)
	var h := clampi(int(old.get("h", 1)), 1, 16)
	for dz in range(h):
		for dx in range(w):
			if in_bounds(cx + dx, cz + dz):
				var ci := idx(cx + dx, cz + dz)
				if String(_occ_by_cell.get(ci, "")) == pid:
					_occ_by_cell.erase(ci)
				if String(_ground_by_cell.get(ci, "")) == pid:
					_ground_by_cell.erase(ci)
				if String(_rooftop_occ_by_cell.get(ci, "")) == pid:
					_rooftop_occ_by_cell.erase(ci)
				if String(_rooftop_ground_by_cell.get(ci, "")) == pid:
					_rooftop_ground_by_cell.erase(ci)
	if bool(old.get("blocking", true)) or old.get("item_id") == "furn_south_wood_gazebo":
		_mark_nav_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
	else:
		_mark_sem_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
	if String(old.get("kind", "")) == "player_house":
		rebuild_rooftop_surfaces(_rooftop_homes_ref)
		_resync_voxel_around_rect(cx, cz, w, h)
	if landmarks.has("street_facades_v1"):
		var sf_v: Variant = landmarks.get("street_facades_v1", null)
		if sf_v is Dictionary and (sf_v as Dictionary).has(pid):
			(sf_v as Dictionary).erase(pid)
			if (sf_v as Dictionary).is_empty():
				landmarks.erase("street_facades_v1")
	return old


func get_placement_at(cx: int, cz: int) -> Dictionary:
	if not in_bounds(cx, cz):
		return {}
	var pid := String(_occ_by_cell.get(idx(cx, cz), ""))
	if pid.is_empty():
		return {}
	return placements.get(pid, {}) as Dictionary


func get_ground_placement_at(cx: int, cz: int) -> Dictionary:
	if not in_bounds(cx, cz):
		return {}
	var pid := String(_ground_by_cell.get(idx(cx, cz), ""))
	if pid.is_empty():
		return {}
	return placements.get(pid, {}) as Dictionary


func get_any_placement_at(cx: int, cz: int) -> Dictionary:
	var b := get_placement_at(cx, cz)
	if not b.is_empty():
		return b
	return get_ground_placement_at(cx, cz)


static func placed_by_of(entry: Dictionary) -> String:
	## Provenance of a placement: WHO put it there. Positive marker first, legacy inference second.
	## Only "player" may ever be credited to the player, so world/gen/preset furniture, partner-placed
	## yard items and guest-placed items can never be mis-remembered as the player's own.
	var md_v: Variant = entry.get("meta", {})
	var md: Dictionary = md_v as Dictionary if (md_v is Dictionary) else {}
	var raw := String(md.get("placed_by", "")).strip_edges().to_lower()
	if raw in ["player", "partner", "guest", "world"]:
		return raw
	if raw.begins_with("resident:") and raw.length() > 9:
		return raw
	var owner := String(md.get("yard_owner", "")).strip_edges().to_lower()
	if owner == "clover":
		return "player"
	if owner == "starter_uchi":
		return "partner"
	if not owner.is_empty():
		return "resident:" + owner
	# Pre-marker saves: pf_/yard_ ids only ever came from the player/guest placement paths.
	# Guest placements are indistinguishable from player ones there, so keep the old attribution.
	var pid := String(entry.get("id", ""))
	if pid.begins_with("pf_") or pid.begins_with("yard_"):
		return "player"
	return "unknown"


func rebuild_placement_indices() -> void:
	_clear_placement_buckets()
	_occ_by_cell.clear()
	_ground_by_cell.clear()
	_rooftop_occ_by_cell.clear()
	_rooftop_ground_by_cell.clear()
	surface_children.clear()
	_building_apron_cells.clear()
	_building_footprint_cells.clear()
	_building_porch2_cells.clear()
	var deferred_rooftop: Array[String] = []
	for pid_k in placements.keys():
		var p: Dictionary = placements[pid_k] as Dictionary
		var cx := int(p.get("cx", 0))
		var cz := int(p.get("cz", 0))
		var w := clampi(int(p.get("w", 1)), 1, 16)
		var h := clampi(int(p.get("h", 1)), 1, 16)
		p["w"] = w
		p["h"] = h
		placements[pid_k] = p
		_index_placement_anchor(String(pid_k), cx, cz)
		var pmeta: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
		if pmeta.has("host_pid"):
			var host_id := String(pmeta["host_pid"])
			if not surface_children.has(host_id):
				surface_children[host_id] = []
			surface_children[host_id].append(pid_k)
			continue
		if not String(pmeta.get("on_rooftop_pid", "")).is_empty():
			deferred_rooftop.append(String(pid_k))
			continue
		_update_building_apron_index(String(pid_k), p, true)
		if bool(p.get("blocking", true)):
			for dz in range(h):
				for dx in range(w):
					if in_bounds(cx + dx, cz + dz):
						_occ_by_cell[idx(cx + dx, cz + dz)] = String(pid_k)
		else:
			for dz in range(h):
				for dx in range(w):
					if in_bounds(cx + dx, cz + dz):
						if p.get("item_id") == "furn_south_wood_gazebo" and dz == 0:
							_occ_by_cell[idx(cx + dx, cz + dz)] = String(pid_k)
						elif p.get("item_id") != "furn_wisteria_pergola" or dx == 0:
							_ground_by_cell[idx(cx + dx, cz + dz)] = String(pid_k)
	for rpid in deferred_rooftop:
		var rp: Dictionary = placements.get(rpid, {}) as Dictionary
		if rp.is_empty():
			continue
		var rcx := int(rp.get("cx", 0))
		var rcz := int(rp.get("cz", 0))
		var rw := clampi(int(rp.get("w", 1)), 1, 16)
		var rh := clampi(int(rp.get("h", 1)), 1, 16)
		var rblk := bool(rp.get("blocking", true))
		for dz in range(rh):
			for dx in range(rw):
				if in_bounds(rcx + dx, rcz + dz):
					if rblk:
						_rooftop_occ_by_cell[idx(rcx + dx, rcz + dz)] = rpid
					else:
						_rooftop_ground_by_cell[idx(rcx + dx, rcz + dz)] = rpid
	rebuild_rooftop_surfaces(_rooftop_homes_ref)


func is_cell_blocked_by_placement(cx: int, cz: int) -> bool:
	var p := get_placement_at(cx, cz)
	if p.is_empty():
		return false
	return bool(p.get("blocking", true)) or p.get("item_id") == "furn_south_wood_gazebo"


func is_lake() -> bool:
	return landmarks.get("region", "") == "lake"


func is_harbor_bay() -> bool:
	return String(landmarks.get("region", "")) == "harbor_bay" or String(landmarks.get("archetype", "")) == "harbor_bay"


func is_boundary_ridge(cx: int, cz: int) -> bool:
	if cz >= 6 and cx >= 6 and cx < WIDTH - 6:
		return false
	if is_lake():
		return mini(cz, mini(cx, WIDTH - 1 - cx)) < 6 and not is_water_cell(cx, cz)
	if is_harbor_bay():
		var wz_lim := int(landmarks.get("bay_west_shore_z", HEIGHT - 18))
		var nx_lim := int(landmarks.get("bay_north_shore_x", WIDTH - 18))
		if cz < 6 and cx < nx_lim and not is_water_cell(cx, cz):
			return true
		if cx < 6 and cz < wz_lim and not is_water_cell(cx, cz):
			return true
	return false


func in_airport_channel(cx: int, cz: int) -> bool:
	if not landmarks.has("airport_tile"):
		return false
	var dock := get_airport_tile()
	return absi(cx - dock.x) <= 3 and cz >= dock.y - 1


func is_vault_water(cx: int, cz: int) -> bool:
	return in_bounds(cx, cz) and get_ground(cx, cz) in [Ground.RIVER, Ground.POND, Ground.SEA] \
		and not is_bridge_cell(cx, cz) and not is_voxel_bridge_cell(cx, cz) and not in_airport_channel(cx, cz)


func is_gatehouse_cell(cx: int, cz: int) -> bool:
	if not landmarks.has("layout_name"):
		return false
	# Keep the open 3x3 pier approach apron free of trees, rocks, weeds, and placed buildings.
	var dock := get_airport_tile()
	return absi(cx - dock.x) <= 1 and cz >= dock.y - 3 and cz < dock.y


func _rebuild_runtime_blocked_index() -> void:
	_runtime_blocked_by_idx.clear()
	for cv in _runtime_blocked_cells.values():
		if cv is Vector2i:
			var c := cv as Vector2i
			if in_bounds(c.x, c.y):
				_runtime_blocked_by_idx[idx(c.x, c.y)] = true


func set_runtime_blocked_cell(key: String, cell: Vector2i) -> void:
	## Registers or moves a pure-runtime solid obstacle cell (e.g. G10 PlazaCommunityEasel) so
	## IsleTileNav & get_walkable_land stay 100% consistent with 3D StaticBody3D colliders without affecting save v8.
	if key.is_empty():
		return
	var had_prev := _runtime_blocked_cells.has(key)
	var prev_c: Vector2i = (_runtime_blocked_cells[key] as Vector2i) if had_prev else Vector2i(-1, -1)
	var valid_next := in_bounds(cell.x, cell.y)
	if had_prev and valid_next and prev_c == cell:
		return
	if not had_prev and not valid_next:
		return
	if valid_next:
		_runtime_blocked_cells[key] = cell
	else:
		_runtime_blocked_cells.erase(key)
	_rebuild_runtime_blocked_index()
	if had_prev and in_bounds(prev_c.x, prev_c.y):
		_mark_nav_dirty_rect(prev_c.x, prev_c.y, prev_c.x, prev_c.y)
	if valid_next:
		_mark_nav_dirty_rect(cell.x, cell.y, cell.x, cell.y)


func clear_runtime_blocked_cell(key: String) -> void:
	set_runtime_blocked_cell(key, Vector2i(-1, -1))


func is_runtime_blocked_cell(cx: int, cz: int) -> bool:
	if _runtime_blocked_by_idx.is_empty() or not in_bounds(cx, cz):
		return false
	return _runtime_blocked_by_idx.has(idx(cx, cz))


static func _make_obstacle_obb(center_xz: Vector2, rot_y: float, hw: float, hd: float, min_y: float, top_y: float, kind: String) -> Dictionary:
	var axis := Vector2(cos(rot_y), -sin(rot_y))
	return {
		"center": center_xz,
		"axis": axis,
		"hw": hw,
		"hd": hd,
		"min_y": min_y,
		"top_y": top_y,
		"kind": kind,
	}


static func obb_contains_xz(bx: Dictionary, wx: float, wz: float, pad_m: float = 0.0) -> bool:
	var ctr: Vector2 = bx["center"] as Vector2
	var axis: Vector2 = bx["axis"] as Vector2
	var z_axis := Vector2(-axis.y, axis.x)
	var hw := float(bx["hw"]) + pad_m
	var hd := float(bx["hd"]) + pad_m
	var rel := Vector2(wx, wz) - ctr
	return absf(axis.dot(rel)) < hw and absf(z_axis.dot(rel)) < hd


static func obb_push_out_xz(bx: Dictionary, wx: float, wz: float, pad_m: float = 0.0) -> Vector2:
	var ctr: Vector2 = bx["center"] as Vector2
	var axis: Vector2 = bx["axis"] as Vector2
	var z_axis := Vector2(-axis.y, axis.x)
	var hw := float(bx["hw"]) + pad_m
	var hd := float(bx["hd"]) + pad_m
	var rel := Vector2(wx, wz) - ctr
	var lx := axis.dot(rel)
	var lz := z_axis.dot(rel)
	if absf(lx) >= hw or absf(lz) >= hd:
		return Vector2(wx, wz)
	var pen_x := hw - absf(lx)
	var pen_z := hd - absf(lz)
	if pen_x <= pen_z:
		lx = hw if lx >= 0.0 else -hw
	else:
		lz = hd if lz >= 0.0 else -hd
	return ctr + axis * lx + z_axis * lz


func get_dock_craft_obstacle_boxes() -> Array[Dictionary]:
	## Single source of truth for moored dock craft (Lake Ferry Boat, Seaplane, Harbor Twin Berths),
	## gangplanks, piers, jetties, channel buoys, and offshore dock boulders so ALL creatures
	## (fish, diving sea creatures, bugs, wild birds, livestock, ambient fauna) avoid clipping them.
	var cur_region: String = String(landmarks.get("region", ""))
	var cur_pier_side: String = String(landmarks.get("pier_side", "east"))
	var cur_lm_size: int = landmarks.size()
	if _dock_cache_valid \
		and _dock_cache_rev == terrain_revision \
		and _dock_cache_ferry == tour_uses_ferry \
		and _dock_cache_lm_size == cur_lm_size \
		and _dock_cache_region == cur_region \
		and _dock_cache_pier_side == cur_pier_side:
		return _dock_obstacle_boxes_cache
	_dock_cache_valid = true
	_dock_cache_rev = terrain_revision
	_dock_cache_ferry = tour_uses_ferry
	_dock_cache_lm_size = cur_lm_size
	_dock_cache_region = cur_region
	_dock_cache_pier_side = cur_pier_side
	_dock_obstacle_boxes_cache.clear()

	var is_tour := landmarks.has("tour_archetype")
	if landmarks.has("airport_tile"):
		var wp := airport_base_world()
		var wp_xz := Vector2(wp.x, wp.z)
		var by := wp.y
		if is_harbor_bay():
			# HarborTwinBerthPier: central promenade (z=-1.25..7.45) + twin berth side fingers (x=±9.65, z=2.75..6.35) + windsock + West Seaplane + East Ferry + Buoy
			_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(0.0, 3.10), 0.0, 4.42, 4.35, by - 0.60, by + 2.80, "dock_pier"))
			_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(-4.15, 0.45), 0.0, 0.40, 0.40, by - 0.10, by + 3.65, "dock_pier"))
			_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(0.0, 4.55), 0.0, 9.65, 1.85, by - 0.60, by + 1.40, "dock_pier"))
			_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(-7.45, 9.15), 0.36, 2.85, 2.45, by - 0.60, by + 2.25, "dock_craft"))
			var f_axis_h := Vector2(cos(-0.22), -sin(-0.22))
			var f_z_h := Vector2(-f_axis_h.y, f_axis_h.x)
			var f_ctr_h := wp_xz + Vector2(7.65, 8.95) + f_axis_h * (-0.05) + f_z_h * 0.72
			_dock_obstacle_boxes_cache.append(_make_obstacle_obb(f_ctr_h, -0.22, 1.40, 3.25, by - 0.60, by + 3.55, "dock_craft"))
			var buoy_c := world_to_cell(wp.x + 17.2, wp.z + 9.20)
			if in_bounds(buoy_c.x, buoy_c.y) and get_ground(buoy_c.x, buoy_c.y) == Ground.SEA:
				_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(17.2, 9.20), 0.0, 0.65, 0.65, by - 0.60, by + 1.60, "dock_buoy"))
		else:
			var uses_ferry := tour_uses_ferry if is_tour else is_lake()
			if uses_ferry:
				# LakesideFerryDock / TourLakesideDock: cedar pier (z=-1.05..7.50) + gangplank + LakeFerryBoat (+ home offshore rocks)
				_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(-0.05, 3.22), 0.0, 2.45, 4.28, by - 0.60, by + 2.60, "dock_pier"))
				_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(2.94, 4.55), 0.0, 0.95, 0.72, by - 0.60, by + 0.95, "dock_craft"))
				var f_axis := Vector2(cos(0.08), -sin(0.08))
				var f_z := Vector2(-f_axis.y, f_axis.x)
				var f_ctr := wp_xz + Vector2(4.95, 4.65) + f_axis * (-0.05) + f_z * 0.72
				_dock_obstacle_boxes_cache.append(_make_obstacle_obb(f_ctr, 0.08, 1.40, 3.25, by - 0.60, by + 3.55, "dock_craft"))
				if not is_tour:
					for rk_v in [Vector2(16.8, 7.6), Vector2(19.4, 6.4)]:
						var rkp := rk_v as Vector2
						var rc := world_to_cell(wp.x + rkp.x, wp.z + rkp.y)
						if in_bounds(rc.x, rc.y) and get_ground(rc.x, rc.y) == Ground.SEA:
							_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + rkp, 0.0, 1.05, 1.05, by - 0.60, by + 1.25, "dock_rock"))
			else:
				# AirportSeaplaneDock / TourSeaplaneDock: timber pier + windsock mast + step-dock + MaiSeaplane (+ home buoy & reef rocks)
				_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(0.0, 3.35), 0.0, 2.45, 4.50, by - 0.60, by + 2.60, "dock_pier"))
				if not is_tour:
					_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(-2.12, 0.85), 0.0, 0.38, 0.38, by - 0.10, by + 3.55, "dock_pier"))
				_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(-0.85, 8.95), 0.44, 2.85, 2.45, by - 0.60, by + 2.25, "dock_craft"))
				if not is_tour:
					var bc := world_to_cell(wp.x + 16.6, wp.z + 8.85)
					if in_bounds(bc.x, bc.y) and get_ground(bc.x, bc.y) == Ground.SEA:
						_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + Vector2(16.6, 8.85), 0.0, 0.65, 0.65, by - 0.60, by + 1.60, "dock_buoy"))
					for rf_v in [Vector2(19.2, 9.2), Vector2(21.4, 8.0)]:
						var rfp := rf_v as Vector2
						var rfc := world_to_cell(wp.x + rfp.x, wp.z + rfp.y)
						if in_bounds(rfc.x, rfc.y) and get_ground(rfc.x, rfc.y) == Ground.SEA:
							_dock_obstacle_boxes_cache.append(_make_obstacle_obb(wp_xz + rfp, 0.0, 1.05, 1.05, by - 0.60, by + 1.25, "dock_rock"))

	# Lakeside Fishing Jetty (half-width 1.15m keeps adjacent 2m water cells fishable while blocking clipping!)
	var lj_v: Variant = landmarks.get("lake_jetty_tile", null)
	if lj_v is Array and (lj_v as Array).size() >= 2:
		var jx := int((lj_v as Array)[0])
		var jz := int((lj_v as Array)[1])
		if in_bounds(jx, jz):
			var jwp := cell_center_world(jx, jz)
			_dock_obstacle_boxes_cache.append(_make_obstacle_obb(Vector2(jwp.x, jwp.z + 2.25), 0.0, 1.15, 2.95, jwp.y - 0.60, jwp.y + 1.55, "dock_pier"))

	# Ocean Fishing Pier (Island maps ONLY — Harbor uses pier_tile as a south-end fishing tag on HarborTwinBerthPier!)
	if not is_harbor_bay():
		var pt_v: Variant = landmarks.get("pier_tile", null)
		if pt_v is Array and (pt_v as Array).size() >= 2:
			var px := int((pt_v as Array)[0])
			var pz := int((pt_v as Array)[1])
			if in_bounds(px, pz):
				var pier_west := cur_pier_side == "west"
				var x0 := (px - 4) if pier_west else px
				var x1 := px if pier_west else (px + 4)
				if in_bounds(x0, pz) and in_bounds(x1, pz) and (get_ground(x0, pz) == Ground.AIRPORT_DOCK or get_ground(x1, pz) == Ground.AIRPORT_DOCK):
					var mid_x := ORIGIN_X + (float(x0 + x1) * 0.5 + 0.5) * TILE_SIZE_M
					var mid_z := ORIGIN_Z + (float(pz) + 0.5) * TILE_SIZE_M
					var py := tier_y(get_height(px, pz))
					_dock_obstacle_boxes_cache.append(_make_obstacle_obb(Vector2(mid_x, mid_z), 0.0, 5.20, 1.10, py - 0.60, py + 1.60, "dock_pier"))

	return _dock_obstacle_boxes_cache


func is_water_obstacle_world(wx: float, wz: float, pad_m: float = 0.25) -> bool:
	var c := world_to_cell(wx, wz)
	if not in_bounds(c.x, c.y):
		return true
	var ci := idx(c.x, c.y)
	if _bridge_cells.has(ci) or _voxel_bridge_cells.has(ci) or _voxel_surface_by_idx.has(ci):
		return true
	if _runtime_blocked_by_idx.has(ci) or is_cell_blocked_by_placement(c.x, c.y):
		return true
	for bx in get_dock_craft_obstacle_boxes():
		if obb_contains_xz(bx, wx, wz, pad_m):
			return true
	return false


func is_water_obstacle_cell(cx: int, cz: int, pad_m: float = 0.45) -> bool:
	if not in_bounds(cx, cz):
		return true
	var ci := idx(cx, cz)
	if _bridge_cells.has(ci) or _voxel_bridge_cells.has(ci) or _voxel_surface_by_idx.has(ci):
		return true
	if _runtime_blocked_by_idx.has(ci) or is_cell_blocked_by_placement(cx, cz):
		return true
	var xz := cell_center_xz(cx, cz)
	for bx in get_dock_craft_obstacle_boxes():
		if obb_contains_xz(bx, xz.x, xz.y, pad_m):
			return true
	return false


func _append_placement_obstacle_boxes(p: Dictionary, out: Array[Dictionary], base_y_override: float = INF) -> void:
	var cx := int(p.get("cx", 0))
	var cz := int(p.get("cz", 0))
	var w := maxi(1, int(p.get("w", 1)))
	var h := maxi(1, int(p.get("h", 1)))
	var kind := String(p.get("kind", ""))
	var iid := String(p.get("item_id", ""))
	var by := base_y_override if is_finite(base_y_override) else tier_y(get_height(clampi(cx, 0, WIDTH - 1), clampi(cz, 0, HEIGHT - 1)))
	var ctr := Vector2(
		ORIGIN_X + (float(cx) + float(w) * 0.5) * TILE_SIZE_M,
		ORIGIN_Z + (float(cz) + float(h) * 0.5) * TILE_SIZE_M
	)
	var rot_deg := int(p.get("rot", 0))
	if kind == "harbor_port_arch":
		# Walk-under harbor port arch: overhead beam/roof + twin flanking piers
		out.append(_make_obstacle_obb(ctr, 0.0, float(w) * 0.96, float(h) * 0.92, by + 3.15, by + 5.55, "placement"))
		var px_off := maxf(0.45, float(w) * 0.92 - 0.45)
		out.append(_make_obstacle_obb(ctr + Vector2(-px_off, 0.0), 0.0, 0.48, float(h) * 0.85, by - 0.30, by + 3.30, "placement"))
		out.append(_make_obstacle_obb(ctr + Vector2(px_off, 0.0), 0.0, 0.48, float(h) * 0.85, by - 0.30, by + 3.30, "placement"))
		return
	if iid == "furn_south_wood_gazebo":
		# North back row (dz==0) is solid back wall; south apron (dz>0) is walkable under overhead roof canopy!
		var back_ctr := Vector2(ctr.x, ORIGIN_Z + (float(cz) + 0.5) * TILE_SIZE_M)
		out.append(_make_obstacle_obb(back_ctr, 0.0, float(w) * 0.92, 0.92, by - 0.30, by + 3.55, "placement"))
		if h > 1:
			var porch_ctr := Vector2(ctr.x, ORIGIN_Z + (float(cz) + 1.0 + float(h - 1) * 0.5) * TILE_SIZE_M)
			out.append(_make_obstacle_obb(porch_ctr, 0.0, float(w) * 0.92, float(h - 1) * 0.92, by + 2.15, by + 3.55, "placement"))
		return
	if iid in ["furn_wisteria_pergola", "furn_arcade_breezeway"] or iid.ends_with("_arch"):
		# Walk-under canopy/ridge (up to 4.45m) + flanking support pillars on left/right edges!
		var roof_top := by + 4.45
		out.append(_make_obstacle_obb(ctr, 0.0, float(w) * 0.92, float(h) * 0.90, by + 2.10, roof_top, "placement"))
		var post_x := maxf(0.45, float(w) * 0.88 - 0.32)
		if iid == "furn_wisteria_pergola":
			var post_z := maxf(0.35, float(h) * 0.85 - 0.30)
			for sx_p in [-1.0, 1.0]:
				for sz_p in [-1.0, 1.0]:
					out.append(_make_obstacle_obb(ctr + Vector2(sx_p * post_x, sz_p * post_z), 0.0, 0.32, 0.32, by - 0.30, by + 2.45, "placement"))
		else:
			out.append(_make_obstacle_obb(ctr + Vector2(-post_x, 0.0), 0.0, 0.36, float(h) * 0.80, by - 0.30, by + 2.45, "placement"))
			out.append(_make_obstacle_obb(ctr + Vector2(post_x, 0.0), 0.0, 0.36, float(h) * 0.80, by - 0.30, by + 2.45, "placement"))
		return

	var hw := float(w) * 0.88
	var hd := float(h) * 0.88
	var rot_rad := 0.0
	var min_y := by - 0.30
	var top_y := by + 2.20
	if kind in BUILDING_PLACEMENT_KINDS or kind in ["harbor_grand_lighthouse", "harbor_clock_tower", "harbor_arch_wing", "harbor_pavilion_backdrop"]:
		hw = float(w) * 0.98
		hd = float(h) * 0.95
		if kind in ["player_tent", "villager_tent", "campsite"]:
			top_y = by + 3.40
		elif kind in ["harbor_grand_lighthouse", "harbor_clock_tower"]:
			top_y = by + 11.50
		elif kind in ["harbor_arch_wing", "harbor_pavilion_backdrop"]:
			top_y = by + 5.60
		else:
			var rs_b := get_rooftop_surface(cx, cz)
			if not rs_b.is_empty():
				top_y = float(rs_b.get("top_y", by + 4.88))
			else:
				var md_v: Variant = p.get("meta", {})
				var md_b: Dictionary = (md_v as Dictionary) if (md_v is Dictionary) else {}
				var fl_b := int(md_b.get("floors", 1))
				var st_b := int(md_b.get("stage", int(p.get("stage", 1))))
				top_y = by + (9.40 if (fl_b >= 2 or st_b >= 4) else 6.40)
	elif kind in ["tree", "fruit_tree", "hardwood_tree", "cedar_tree", "money_tree", "palm_tree"]:
		hw = 0.65
		hd = 0.65
		top_y = by + 4.40
	elif kind == "fence":
		hw = 0.88
		hd = 0.88
		top_y = by + 1.25
	elif kind == "rock":
		hw = 0.72
		hd = 0.72
		top_y = by + 1.15
	elif kind == "stump":
		hw = 0.58
		hd = 0.58
		top_y = by + 0.65
	elif iid in ["farm_coop", "farm_barn", "furn_open_market_stall"]:
		top_y = by + 3.45
	elif iid == "farm_feeder":
		top_y = by + 1.50
	elif iid == "farm_bath":
		top_y = by + 1.15
	elif iid == "farm_box":
		top_y = by + 2.45
	elif kind == "furniture" and (rot_deg % 90 != 0) and (w > 1 or h > 1):
		# 45-degree diagonal outdoor furniture: use rotated tight OBB instead of oversized diag AABB
		rot_rad = deg_to_rad(float(rot_deg))
		hw = maxf(0.55, float(mini(w, h)) * 0.68)
		hd = maxf(0.55, float(maxi(w, h)) * 0.74)
	out.append(_make_obstacle_obb(ctr, rot_rad, hw, hd, min_y, top_y, "placement"))


func _rebuild_voxel_obs_for_cell(cx: int, cz: int) -> void:
	## Precomputes exact 1m vertical-run OBBs for cell (cx, cz) so per-frame creature queries are O(1) with zero string allocs!
	if not in_bounds(cx, cz):
		return
	var ci := idx(cx, cz)
	var store_v: Variant = landmarks.get("voxel_blocks_v1", null)
	if not (store_v is Dictionary) or (store_v as Dictionary).is_empty():
		_voxel_obs_by_cell.erase(ci)
		return
	var store := store_v as Dictionary
	var ac := cell_to_acre(cx, cz)
	var ch_v: Variant = store.get("%d,%d" % [ac.x, ac.y], null)
	if not (ch_v is Dictionary) or (ch_v as Dictionary).is_empty():
		_voxel_obs_by_cell.erase(ci)
		return
	var ch := ch_v as Dictionary
	var base_lvx := (cx % ACRE_SIZE) * 2
	var base_lvz := (cz % ACRE_SIZE) * 2
	var datum_y := tier_y(get_height(cx, cz))
	var has_rt := _rooftop_surface_by_idx.has(ci)
	var rt_vy := 99
	var rt_top_y := datum_y
	if has_rt:
		var rs_d: Dictionary = _rooftop_surface_by_idx[ci] as Dictionary
		rt_vy = 5 if int(rs_d.get("floors", 1)) == 1 else 9
		rt_top_y = float(rs_d.get("top_y", datum_y + 4.88))
	var walk_surf: Dictionary = _voxel_surface_by_idx.get(ci, {}) as Dictionary
	var walk_top_vy := int(walk_surf.get("top_vy", -1)) if not walk_surf.is_empty() else -1
	var meta_v: Variant = store.get("_meta", null)
	var meta_d: Dictionary = (meta_v as Dictionary) if (meta_v is Dictionary) else {}
	var cell_boxes: Array[Dictionary] = []
	for sz in range(2):
		for sx in range(2):
			var solid_vys: PackedByteArray = PackedByteArray()
			solid_vys.resize(13)
			solid_vys.fill(0)
			for vy in range(12):
				var pk := int(ch.get("%d,%d,%d" % [base_lvx + sx, vy, base_lvz + sz], 0))
				if pk <= 0:
					continue
				# Skip walkable deck/stair floor layers themselves so ground creatures standing ON a voxel bridge/deck aren't pushed off!
				if walk_top_vy >= 0 and vy <= walk_top_vy:
					continue
				var sh := (pk >> 5) & 0x0F
				if sh == 6:
					var mrec: Variant = meta_d.get("%d,%d,%d" % [cx * 2 + sx, vy, cz * 2 + sz], null)
					if mrec is Dictionary and bool((mrec as Dictionary).get("bolted", false)):
						solid_vys[vy] = 1
						if vy + 1 < 12:
							solid_vys[vy + 1] = 1 # Bolted 2m door blocks both lower & upper 1m layers!
					continue
				solid_vys[vy] = 1
			var v_ctr := Vector2(
				ORIGIN_X + float(cx * 2 + sx) + 0.5,
				ORIGIN_Z + float(cz * 2 + sz) + 0.5
			)
			# Emit separate boxes per contiguous vertical run so air gaps under canopies/arches remain open!
			var vy_i := 0
			while vy_i < 12:
				if solid_vys[vy_i] == 0:
					vy_i += 1
					continue
				var run_start := vy_i
				var is_rt_run := has_rt and run_start >= rt_vy
				while vy_i < 12 and solid_vys[vy_i] == 1 and (has_rt and vy_i >= rt_vy) == is_rt_run:
					vy_i += 1
				var run_end := vy_i - 1
				var min_y_v := (rt_top_y + float(run_start - rt_vy)) if is_rt_run else (datum_y + float(run_start))
				var top_y_v := (rt_top_y + float(run_end - rt_vy + 1)) if is_rt_run else (datum_y + float(run_end + 1))
				cell_boxes.append(_make_obstacle_obb(v_ctr, 0.0, 0.52, 0.52, min_y_v - 0.08, top_y_v, "voxel"))
	if cell_boxes.is_empty():
		_voxel_obs_by_cell.erase(ci)
	else:
		_voxel_obs_by_cell[ci] = cell_boxes


func get_local_creature_obstacle_boxes(wx: float, wz: float, radius_cells: int = 2, ignore_pid: String = "") -> Array[Dictionary]:
	## Fast O(1)-cached local obstacle OBB set around (wx, wz): nearby dock craft/piers + blocking placements/furniture/buildings/trees + rooftop furniture + plaza landmarks + precomputed 1m voxels.
	var out: Array[Dictionary] = []
	var max_dock_dist := float(maxi(1, radius_cells)) * TILE_SIZE_M + 12.0
	for dbx in get_dock_craft_obstacle_boxes():
		var dctr: Vector2 = dbx["center"] as Vector2
		if absf(wx - dctr.x) <= max_dock_dist and absf(wz - dctr.y) <= max_dock_dist:
			out.append(dbx)
	var cc := world_to_cell(wx, wz)
	var r := maxi(1, radius_cells)
	var seen_pids: Dictionary = {}
	var x0 := maxi(0, cc.x - r)
	var x1 := mini(WIDTH - 1, cc.x + r)
	var z0 := maxi(0, cc.y - r)
	var z1 := mini(HEIGHT - 1, cc.y + r)
	var has_rt_occ := not _rooftop_occ_by_cell.is_empty()
	var has_vox_obs := not _voxel_obs_by_cell.is_empty()
	var has_rt_blk := not _runtime_blocked_by_idx.is_empty()
	var check_plaza := false
	if not is_harbor_bay() and landmarks.has("plaza_origin"):
		var po := get_plaza_origin()
		check_plaza = absi(cc.x - (po.x + 3)) <= r + 5 and absi(cc.y - (po.y + 2)) <= r + 4
	# Extra -X margin (+2 cells) solely for wide furn_wisteria_pergola (indexed on dx==0 in _ground_by_cell)
	var gx0 := maxi(0, x0 - 2)
	for tz in range(z0, z1 + 1):
		var row_off := tz * WIDTH
		for tx in range(gx0, x1 + 1):
			var ci := row_off + tx
			if _ground_by_cell.has(ci):
				var pid_g := String(_ground_by_cell[ci])
				if pid_g != ignore_pid and not seen_pids.has(pid_g) and placements.has(pid_g):
					var p_g: Dictionary = placements[pid_g] as Dictionary
					var iid_g := String(p_g.get("item_id", ""))
					var k_g := String(p_g.get("kind", ""))
					if tx >= x0 or iid_g == "furn_wisteria_pergola":
						if k_g == "harbor_port_arch" or iid_g in ["furn_south_wood_gazebo", "furn_wisteria_pergola", "furn_arcade_breezeway"] or iid_g.ends_with("_arch"):
							seen_pids[pid_g] = true
							_append_placement_obstacle_boxes(p_g, out)
			if tx < x0:
				continue
			if check_plaza and is_plaza_landmark_cell(tx, tz):
				var p_xz := cell_center_xz(tx, tz)
				var p_by := tier_y(height_arr[ci])
				out.append(_make_obstacle_obb(p_xz, 0.0, 1.00, 1.00, p_by - 0.30, p_by + 5.80, "plaza"))
			if _occ_by_cell.has(ci):
				var pid_o := String(_occ_by_cell[ci])
				if pid_o != ignore_pid and not seen_pids.has(pid_o) and placements.has(pid_o):
					seen_pids[pid_o] = true
					var p_o: Dictionary = placements[pid_o] as Dictionary
					if bool(p_o.get("blocking", true)) or String(p_o.get("item_id", "")) == "furn_south_wood_gazebo":
						_append_placement_obstacle_boxes(p_o, out)
			if has_rt_occ and _rooftop_occ_by_cell.has(ci):
				var pid_r := String(_rooftop_occ_by_cell[ci])
				if pid_r != ignore_pid and not seen_pids.has(pid_r) and placements.has(pid_r):
					seen_pids[pid_r] = true
					var p_r: Dictionary = placements[pid_r] as Dictionary
					var rs_r: Dictionary = _rooftop_surface_by_idx.get(ci, {}) as Dictionary
					var rt_by := float(rs_r.get("top_y", tier_y(height_arr[ci]) + 4.88))
					_append_placement_obstacle_boxes(p_r, out, rt_by)
			var had_vox_in_cell := false
			if has_vox_obs and _voxel_obs_by_cell.has(ci):
				had_vox_in_cell = true
				for vbx in (_voxel_obs_by_cell[ci] as Array):
					out.append(vbx as Dictionary)
			if not had_vox_in_cell and has_rt_blk and _runtime_blocked_by_idx.has(ci) and not _voxel_surface_by_idx.has(ci):
				var rb_xz := cell_center_xz(tx, tz)
				var rb_by := tier_y(height_arr[ci])
				out.append(_make_obstacle_obb(rb_xz, 0.0, 0.82, 0.82, rb_by - 0.30, rb_by + 2.10, "runtime_blocked"))
	return out


func is_creature_obstacle_world(pos: Vector3, pad_m: float = 0.28, ignore_pid: String = "") -> bool:
	var c := world_to_cell(pos.x, pos.z)
	if not in_bounds(c.x, c.y):
		return true
	var boxes := get_local_creature_obstacle_boxes(pos.x, pos.z, 1, ignore_pid)
	for bx in boxes:
		var min_y := float(bx["min_y"])
		var top_y := float(bx["top_y"])
		if pos.y < min_y - 0.15 or pos.y > top_y + 0.22:
			continue
		if obb_contains_xz(bx, pos.x, pos.z, pad_m):
			return true
	return false


func resolve_creature_world_pos(pos: Vector3, pad_m: float = 0.32, can_fly_over: bool = false, water_only: bool = false, ignore_pid: String = "") -> Vector3:
	## Smoothly steers a creature position clear of dock craft, furniture, buildings, trees, and 1m voxel walls.
	## Airborne creatures (`can_fly_over = true`) lift smoothly over obstacles they are already near/above
	## and steer horizontally around taller structures without sudden vertical pops.
	var out := pos
	var boxes := get_local_creature_obstacle_boxes(out.x, out.z, 1, ignore_pid)
	if boxes.is_empty():
		return out
	for _pass in range(2):
		var moved := false
		for bx in boxes:
			var min_y := float(bx["min_y"])
			var top_y := float(bx["top_y"])
			if out.y < min_y - 0.15 or out.y > top_y + 0.25:
				continue
			if not obb_contains_xz(bx, out.x, out.z, pad_m):
				continue
			var pushed := obb_push_out_xz(bx, out.x, out.z, pad_m)
			var xz_shift := Vector2(out.x, out.z).distance_to(pushed)
			if can_fly_over:
				var lift_need := (top_y + 0.30) - out.y
				if lift_need <= 0.95 or (lift_need <= 1.55 and lift_need <= xz_shift):
					out.y = maxf(out.y, top_y + 0.30)
				else:
					out.x = pushed.x
					out.z = pushed.y
				moved = true
			else:
				if water_only:
					var pc := world_to_cell(pushed.x, pushed.y)
					if in_bounds(pc.x, pc.y) and is_water_cell(pc.x, pc.y) and not is_water_obstacle_world(pushed.x, pushed.y, pad_m * 0.6):
						out.x = pushed.x
						out.z = pushed.y
						moved = true
				else:
					out.x = pushed.x
					out.z = pushed.y
					moved = true
		if not moved:
			break
	return out


func get_walkable_land(cx: int, cz: int) -> bool:
	if not in_bounds(cx, cz) or is_boundary_ridge(cx, cz) or is_plaza_landmark_cell(cx, cz):
		return false
	# Reuse one index across the occupancy layers. Bridges override ground blockers,
	# rooftop furniture has its own layer, and a voxel deck may cover water.
	var i := idx(cx, cz)
	if _bridge_cells.has(i):
		return true
	if _runtime_blocked_by_idx.has(i):
		return false
	if _rooftop_surface_by_idx.has(i):
		return not _rooftop_occ_by_cell.has(i)
	if _is_water_ground(ground_arr[i]) and not _voxel_surface_by_idx.has(i):
		return false
	return not _occ_by_cell.has(i) or not is_cell_blocked_by_placement(cx, cz)


func has_rooftop_surface(cx: int, cz: int) -> bool:
	if _rooftop_surface_by_idx.is_empty() or not in_bounds(cx, cz):
		return false
	return _rooftop_surface_by_idx.has(idx(cx, cz))


func get_rooftop_surface(cx: int, cz: int) -> Dictionary:
	if _rooftop_surface_by_idx.is_empty() or not in_bounds(cx, cz):
		return {}
	return _rooftop_surface_by_idx.get(idx(cx, cz), {}) as Dictionary


func is_rooftop_hatch_cell(cx: int, cz: int) -> bool:
	if _rooftop_surface_by_idx.is_empty() or not in_bounds(cx, cz):
		return false
	var rs_v: Variant = _rooftop_surface_by_idx.get(idx(cx, cz), null)
	return rs_v is Dictionary and bool((rs_v as Dictionary).get("hatch", false))


func get_rooftop_hatch_cell(house_pid: String) -> Vector2i:
	if house_pid.is_empty() or not placements.has(house_pid):
		return Vector2i(-1, -1)
	var pd: Dictionary = placements[house_pid] as Dictionary
	var bx := int(pd.get("cx", -1))
	var bz := int(pd.get("cz", -1))
	var bw := maxi(1, int(pd.get("w", 1)))
	if bx < 0 or bz < 0:
		return Vector2i(-1, -1)
	var hc := Vector2i(bx + bw / 2, bz)
	return hc if has_rooftop_surface(hc.x, hc.y) else Vector2i(-1, -1)


func get_rooftop_placement_at(cx: int, cz: int) -> Dictionary:
	if not in_bounds(cx, cz):
		return {}
	var ci := idx(cx, cz)
	var pid := String(_rooftop_occ_by_cell.get(ci, ""))
	if pid.is_empty():
		pid = String(_rooftop_ground_by_cell.get(ci, ""))
	if pid.is_empty():
		return {}
	return placements.get(pid, {}) as Dictionary


func has_rooftop_occupants(house_pid: String, origin: Vector2i, w: int, h: int) -> bool:
	## Anti-floating guard: returns true if ANY rooftop furniture/fence or vy>=5 rooftop voxel sits on this house.
	if origin.x < 0 or w <= 0 or h <= 0:
		return false
	for dz in range(h):
		for dx in range(w):
			var tx := origin.x + dx
			var tz := origin.y + dz
			if not in_bounds(tx, tz):
				continue
			var ci := idx(tx, tz)
			if _rooftop_occ_by_cell.has(ci) or _rooftop_ground_by_cell.has(ci):
				return true
			if _has_voxel_in_vy_range(tx, tz, 5, 11):
				return true
	if not house_pid.is_empty():
		for pv in placements.values():
			if not (pv is Dictionary):
				continue
			var pd := pv as Dictionary
			var md: Dictionary = pd.get("meta", {}) as Dictionary if (pd.get("meta") is Dictionary) else {}
			if String(md.get("on_rooftop_pid", "")) == house_pid:
				return true
	return false


func _has_voxel_in_vy_range(cx: int, cz: int, vy_min: int, vy_max: int) -> bool:
	var store_v: Variant = landmarks.get("voxel_blocks_v1", null)
	if not (store_v is Dictionary):
		return false
	var store := store_v as Dictionary
	var ac := cell_to_acre(cx, cz)
	var ch_v: Variant = store.get("%d,%d" % [ac.x, ac.y], null)
	if not (ch_v is Dictionary):
		return false
	var ch := ch_v as Dictionary
	var base_lvx := (cx % ACRE_SIZE) * 2
	var base_lvz := (cz % ACRE_SIZE) * 2
	for vy in range(maxi(0, vy_min), mini(12, vy_max + 1)):
		for sz in range(2):
			for sx in range(2):
				if int(ch.get("%d,%d,%d" % [base_lvx + sx, vy, base_lvz + sz], 0)) > 0:
					return true
	return false


func _resolve_house_blueprint_light(pd: Dictionary, homes_store: Variant) -> Dictionary:
	if homes_store != null and homes_store.has_method("get_home"):
		var hid := String(pd.get("home_id", ""))
		if hid.is_empty() and homes_store.has_method("find_home_id_by_placement"):
			hid = String(homes_store.call("find_home_id_by_placement", String(pd.get("id", ""))))
		if not hid.is_empty():
			var h_obj: Variant = homes_store.call("get_home", hid)
			if h_obj != null:
				if h_obj.has_method("get_effective_blueprint_readonly"):
					return h_obj.call("get_effective_blueprint_readonly") as Dictionary
				if h_obj.has_method("get_effective_blueprint"):
					return h_obj.call("get_effective_blueprint") as Dictionary
	var bp_v: Variant = pd.get("blueprint", null)
	return bp_v as Dictionary if (bp_v is Dictionary) else {}


func rebuild_rooftop_surfaces(homes_store: Variant = null) -> void:
	## Indexes walkable `flat_parapet` player-house rooftop surfaces & merged rowhouse terrace edges.
	if homes_store != null:
		_rooftop_homes_ref = homes_store
	var hs: Variant = homes_store if homes_store != null else _rooftop_homes_ref
	var prev_count := _rooftop_surface_by_idx.size()
	var prev_keys := _rooftop_surface_by_idx.keys()
	_rooftop_surface_by_idx.clear()
	var flat_houses: Array[Dictionary] = []
	for pid_k in placements.keys():
		var pd_v: Variant = placements[pid_k]
		if not (pd_v is Dictionary):
			continue
		var pd := pd_v as Dictionary
		if String(pd.get("kind", "")) != "player_house":
			continue
		var bp := _resolve_house_blueprint_light(pd, hs)
		var ext: Dictionary = bp.get("exterior", {}) as Dictionary if (bp.get("exterior") is Dictionary) else {}
		if String(ext.get("roof_type", "gable")) != "flat_parapet":
			continue
		var bx := int(pd.get("cx", -1))
		var bz := int(pd.get("cz", -1))
		var bw := maxi(1, int(pd.get("w", 1)))
		var bh := maxi(1, int(pd.get("h", 1)))
		if bx < 0 or bz < 0:
			continue
		var floors := maxi(1, int(bp.get("floors", 1)))
		var lv := get_height(bx, bz)
		var top_y := tier_y(lv) + (4.88 if floors == 1 else 8.16)
		flat_houses.append({
			"pid": String(pid_k),
			"bx": bx,
			"bz": bz,
			"bw": bw,
			"bh": bh,
			"lv": lv,
			"floors": floors,
			"top_y": top_y,
			"rowhouse": bool(ext.get("rowhouse_join", false)),
		})
	for fh_d in flat_houses:
		var bx := int(fh_d["bx"])
		var bz := int(fh_d["bz"])
		var bw := int(fh_d["bw"])
		var bh := int(fh_d["bh"])
		var lv := int(fh_d["lv"])
		var fl := int(fh_d["floors"])
		var top_y := float(fh_d["top_y"])
		var pid := String(fh_d["pid"])
		var rj := bool(fh_d["rowhouse"])
		var merge_l := false
		var merge_r := false
		if rj:
			for nb_d in flat_houses:
				if String(nb_d["pid"]) == pid or not bool(nb_d["rowhouse"]):
					continue
				if int(nb_d["lv"]) != lv or int(nb_d["floors"]) != fl:
					continue
				var nbx := int(nb_d["bx"])
				var nbz := int(nb_d["bz"])
				var nbw := int(nb_d["bw"])
				var nbh := int(nb_d["bh"])
				var ov_z := mini(bz + bh, nbz + nbh) - maxi(bz, nbz)
				if ov_z < 2:
					continue
				if nbx + nbw == bx:
					merge_l = true
				elif bx + bw == nbx:
					merge_r = true
		var roof_h_cells := maxi(1, bh - 1) if bh >= 3 else bh
		var hatch_x := bx + bw / 2
		var hatch_z := bz
		for dz in range(roof_h_cells):
			for dx in range(bw):
				var tx := bx + dx
				var tz := bz + dz
				if in_bounds(tx, tz):
					_rooftop_surface_by_idx[idx(tx, tz)] = {
						"pid": pid,
						"top_y": top_y,
						"floors": fl,
						"hatch": (tx == hatch_x and tz == hatch_z),
						"bx": bx,
						"bz": bz,
						"bw": bw,
						"bh": roof_h_cells,
						"merge_l": merge_l,
						"merge_r": merge_r,
					}
	if prev_count != _rooftop_surface_by_idx.size() or prev_keys != _rooftop_surface_by_idx.keys():
		_mark_all_nav_dirty()


func _resync_voxel_around_rect(bx: int, bz: int, bw: int, bh: int) -> void:
	if not landmarks.has("voxel_blocks_v1"):
		return
	for tz in range(bz - 1, bz + bh + 1):
		for tx in range(bx - 1, bx + bw + 1):
			if in_bounds(tx, tz) and (_voxel_surface_by_idx.has(idx(tx, tz)) or has_any_voxel_block_in_cell(tx, tz)):
				sync_voxel_cell(tx, tz)


func get_plaza_origin() -> Vector2i:
	var p: Variant = landmarks.get("plaza_origin", [53, 52])
	if p is Array and (p as Array).size() >= 2:
		return Vector2i(int((p as Array)[0]), int((p as Array)[1]))
	if p is Vector2i:
		return p as Vector2i
	return Vector2i(53, 52)


func get_airport_tile() -> Vector2i:
	var p: Variant = landmarks.get("airport_tile")
	if p is Array and (p as Array).size() >= 2:
		return Vector2i(int((p as Array)[0]), int((p as Array)[1]))
	if p is Vector2i:
		return p as Vector2i
	return Vector2i(56, 86)


func has_any_voxel_block_in_cell(cx: int, cz: int) -> bool:
	## Returns true if big cell (cx, cz) contains ANY 1m voxel block across vy ∈ 0..11.
	## Used to prevent tall buildings, bridges, inclines & trees from clipping through voxel structures!
	if not in_bounds(cx, cz):
		return false
	var store_v: Variant = landmarks.get("voxel_blocks_v1", null)
	if not (store_v is Dictionary):
		return false
	var store := store_v as Dictionary
	if store.is_empty():
		return false
	var ac := cell_to_acre(cx, cz)
	var ch_v: Variant = store.get("%d,%d" % [ac.x, ac.y], null)
	if not (ch_v is Dictionary):
		return false
	var ch := ch_v as Dictionary
	if ch.is_empty():
		return false
	var base_lvx := (cx % ACRE_SIZE) * 2
	var base_lvz := (cz % ACRE_SIZE) * 2
	for vy in range(12):
		for sz in range(2):
			for sx in range(2):
				if int(ch.get("%d,%d,%d" % [base_lvx + sx, vy, base_lvz + sz], 0)) > 0:
					return true
	return false


func has_low_voxel_block_in_cell(cx: int, cz: int) -> bool:
	## Returns true if big cell (cx, cz) contains a low 1m voxel block in vy ∈ {0, 1, 2} (0..3m).
	## Overhead roofs/beams strictly at vy >= 3 return false so furniture, rugs & walking pass underneath!
	if not in_bounds(cx, cz):
		return false
	var store_v: Variant = landmarks.get("voxel_blocks_v1", null)
	if not (store_v is Dictionary):
		return false
	var store := store_v as Dictionary
	if store.is_empty():
		return false
	var ac := cell_to_acre(cx, cz)
	var ch_v: Variant = store.get("%d,%d" % [ac.x, ac.y], null)
	if not (ch_v is Dictionary):
		return false
	var ch := ch_v as Dictionary
	if ch.is_empty():
		return false
	var base_lvx := (cx % ACRE_SIZE) * 2
	var base_lvz := (cz % ACRE_SIZE) * 2
	for vy in range(3):
		for sz in range(2):
			for sx in range(2):
				if int(ch.get("%d,%d,%d" % [base_lvx + sx, vy, base_lvz + sz], 0)) > 0:
					return true
	return false


static func voxel_surface_host_id(cx: int, cz: int) -> String:
	return "vox_surf_%d_%d" % [cx, cz]


static func is_voxel_surface_host(host_id: String) -> bool:
	return host_id.begins_with("vox_surf_")


static func parse_voxel_surface_host(host_id: String) -> Vector2i:
	if not host_id.begins_with("vox_surf_"):
		return Vector2i(-1, -1)
	var parts := host_id.trim_prefix("vox_surf_").split("_")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i(-1, -1)
	var cx := int(parts[0])
	var cz := int(parts[1])
	return Vector2i(cx, cz) if in_bounds(cx, cz) else Vector2i(-1, -1)


func has_voxel_surface(cx: int, cz: int) -> bool:
	if _voxel_surface_by_idx.is_empty() or not in_bounds(cx, cz):
		return false
	return _voxel_surface_by_idx.has(idx(cx, cz))


func get_voxel_surface(cx: int, cz: int) -> Dictionary:
	if _voxel_surface_by_idx.is_empty() or not in_bounds(cx, cz):
		return {}
	return _voxel_surface_by_idx.get(idx(cx, cz), {}) as Dictionary


func has_voxel_deck(cx: int, cz: int) -> bool:
	if _voxel_surface_by_idx.is_empty() or not in_bounds(cx, cz):
		return false
	var vs_v: Variant = _voxel_surface_by_idx.get(idx(cx, cz), null)
	return vs_v is Dictionary and String((vs_v as Dictionary).get("kind", "")) == "deck"


func is_voxel_stair(cx: int, cz: int) -> bool:
	if _voxel_surface_by_idx.is_empty() or not in_bounds(cx, cz):
		return false
	var vs_v: Variant = _voxel_surface_by_idx.get(idx(cx, cz), null)
	return vs_v is Dictionary and String((vs_v as Dictionary).get("kind", "")) == "stair"


func is_voxel_bridge_cell(cx: int, cz: int) -> bool:
	if _voxel_bridge_cells.is_empty() or not in_bounds(cx, cz):
		return false
	return _voxel_bridge_cells.has(idx(cx, cz))


func get_voxel_surface_slots(cx: int, cz: int) -> Array[Dictionary]:
	## Exposes up to 4 subcell tabletop slots (slot = sz * 2 + sx) on flat-topped 1m voxel blocks/pillars in vy ∈ {0, 1}.
	var out: Array[Dictionary] = []
	if not in_bounds(cx, cz):
		return out
	var store_v: Variant = landmarks.get("voxel_blocks_v1", null)
	if not (store_v is Dictionary):
		return out
	var store := store_v as Dictionary
	if store.is_empty():
		return out
	var ac := cell_to_acre(cx, cz)
	var ch_v: Variant = store.get("%d,%d" % [ac.x, ac.y], null)
	if not (ch_v is Dictionary):
		return out
	var ch := ch_v as Dictionary
	if ch.is_empty():
		return out
	var base_lvx := (cx % ACRE_SIZE) * 2
	var base_lvz := (cz % ACRE_SIZE) * 2
	var xz := cell_center_xz(cx, cz)
	var base_y := tier_y(get_height(cx, cz))
	for sz in range(2):
		for sx in range(2):
			var slot_i := sz * 2 + sx
			for vy in [1, 0]:
				var pk := int(ch.get("%d,%d,%d" % [base_lvx + sx, vy, base_lvz + sz], 0))
				if pk <= 0:
					continue
				if int(ch.get("%d,%d,%d" % [base_lvx + sx, vy + 1, base_lvz + sz], 0)) > 0:
					break
				var shape := (pk >> 5) & 0x0F
				var rot := (pk >> 9) & 0x03
				var local_top_h := -1.0
				if shape == 0 or shape == 5: # FULL or ARCH lintel
					local_top_h = 1.0
				elif shape == 1: # SLAB
					local_top_h = 0.5 if (rot & 1) == 0 else 1.0
				elif shape == 3 and rot == 0: # Vertical BEAM pillar
					local_top_h = 1.0
				if local_top_h > 0.0:
					var lx := (float(sx) - 0.5) * 1.0
					var ly := float(vy) + local_top_h
					var lz := (float(sz) - 0.5) * 1.0
					out.append({
						"slot": slot_i,
						"sx": sx,
						"sz": sz,
						"vy": vy,
						"local_offset": [lx, ly, lz],
						"world_pos": Vector3(xz.x + lx, base_y + ly, xz.y + lz),
					})
				break
	return out


func _derive_voxel_surface_for_cell(cx: int, cz: int) -> Dictionary:
	## Derives walkable 3D voxel deck/bridge or multi-layer staircase surface (vy ∈ 0..5) for big cell (cx, cz).
	if not in_bounds(cx, cz) or is_boundary_ridge(cx, cz) or is_plaza_landmark_cell(cx, cz):
		return {}
	# Do not convert ground setback blocks inside a building footprint into a separate walkable surface!
	var ci_self := idx(cx, cz)
	if _building_footprint_cells.has(ci_self) or _rooftop_surface_by_idx.has(ci_self):
		return {}
	var g := get_ground(cx, cz)
	if g == Ground.WATERFALL or g == Ground.AIRPORT_DOCK:
		return {}
	var store_v: Variant = landmarks.get("voxel_blocks_v1", null)
	if not (store_v is Dictionary):
		return {}
	var store := store_v as Dictionary
	if store.is_empty():
		return {}
	var ac := cell_to_acre(cx, cz)
	var ch_v: Variant = store.get("%d,%d" % [ac.x, ac.y], null)
	if not (ch_v is Dictionary):
		return {}
	var ch := ch_v as Dictionary
	if ch.is_empty():
		return {}
	var base_lvx := (cx % ACRE_SIZE) * 2
	var base_lvz := (cz % ACRE_SIZE) * 2
	var grid: Array[PackedInt32Array] = []
	var has_any_surf_cand := false
	for si in range(4):
		var sx := si & 1
		var sz := si >> 1
		var col := PackedInt32Array()
		col.resize(8)
		for vy in range(8):
			var pk := int(ch.get("%d,%d,%d" % [base_lvx + sx, vy, base_lvz + sz], 0))
			col[vy] = pk
			if pk > 0 and vy <= 5:
				has_any_surf_cand = true
		grid.append(col)
	if not has_any_surf_cand:
		return {}

	if has_rooftop_surface(cx, cz):
		return {}
	var lv := get_height(cx, cz)
	var base_y := tier_y(lv)
	var is_water := _is_water_ground(g)
	var ground_headroom_empty := not is_water
	if ground_headroom_empty:
		for si_h in range(4):
			if grid[si_h][0] > 0 or grid[si_h][1] > 0 or grid[si_h][2] > 0:
				ground_headroom_empty = false
				break

	# Type A: Flat walkable deck / self-built bridge / elevated skywalk (top_vy ∈ 5..0, all 4 subcells uniform flat top, 2 clear headroom layers)
	for top_vy in [5, 4, 3, 2, 1, 0]:
		var head_ok := true
		for si in range(4):
			if grid[si][top_vy + 1] > 0 or grid[si][top_vy + 2] > 0:
				head_ok = false
				break
		if not head_ok:
			continue
		var all_flat := true
		var has_roof_tile := false
		var ref_h := -1.0
		for si in range(4):
			var pk := grid[si][top_vy]
			if pk <= 0:
				all_flat = false
				break
			var mat := pk & 0x1F
			if mat == 5 or mat == 6:
				has_roof_tile = true
			var sh := (pk >> 5) & 0x0F
			var rq := (pk >> 9) & 0x03
			var lh := -1.0
			if sh == 0 or sh == 5: # FULL or ARCH
				lh = 1.0
			elif sh == 1: # SLAB
				lh = 0.5 if (rq & 1) == 0 else 1.0
			if lh < 0.0:
				all_flat = false
				break
			if ref_h < 0.0:
				ref_h = lh
			elif absf(lh - ref_h) > 0.03:
				all_flat = false
				break
		if all_flat and ref_h > 0.0:
			if top_vy >= 2 and has_roof_tile:
				continue
			var top_y := base_y + float(top_vy) + ref_h
			if top_vy >= 3 and ground_headroom_empty:
				# Preserve 3m walk-under headroom for teahouses/pavilions/canopies unless directly bridging a flat_parapet rooftop!
				var touches_rooftop := false
				for nb_o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if has_rooftop_surface(cx + nb_o.x, cz + nb_o.y):
						var rty_nb := float(get_rooftop_surface(cx + nb_o.x, cz + nb_o.y).get("top_y", -99.0))
						if absf(top_y - rty_nb) <= 0.58:
							touches_rooftop = true
							break
				if not touches_rooftop:
					continue
			return {
				"kind": "deck",
				"top_vy": top_vy,
				"top_y": top_y,
				"low_y": top_y,
				"high_y": top_y,
				"dir": "",
				"is_cliff_stair": false,
				"is_water": is_water,
			}

	# Type B: Walkable voxel staircase / multi-story rooftop stair / cliff stair (land only, non-roof materials)
	if is_water:
		return {}
	const DIRS_S: Array[String] = ["north", "east", "south", "west"]
	const DIR_VECS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	const FRONT_PAIRS: Array = [[2, 3], [0, 2], [0, 1], [1, 3]]
	const BACK_PAIRS: Array = [[0, 1], [1, 3], [2, 3], [0, 2]]

	# B1: Two-layer cliff stair (lv -> lv + 1): front vy=0 lower-slab/stair, back vy=0 support + vy=1 lower-slab/stair
	for di in range(4):
		var dv: Vector2i = DIR_VECS[di]
		var nx := cx + dv.x
		var nz := cz + dv.y
		if not in_bounds(nx, nz) or _is_water_ground(get_ground(nx, nz)) or get_height(nx, nz) != lv + 1:
			continue
		var fp: Array = FRONT_PAIRS[di] as Array
		var bp: Array = BACK_PAIRS[di] as Array
		var b1_ok := true
		for fsi_v in fp:
			var fsi := int(fsi_v)
			if grid[fsi][1] > 0 or grid[fsi][2] > 0:
				b1_ok = false
				break
			var fpk := grid[fsi][0]
			var fmat := fpk & 0x1F
			var fsh := (fpk >> 5) & 0x0F
			var frq := (fpk >> 9) & 0x03
			var is_step_f := (fsh == 1 and (frq & 1) == 0) or (fsh == 2 and frq == di and fmat != 5 and fmat != 6 and fmat != 9)
			if fpk <= 0 or not is_step_f:
				b1_ok = false
				break
		if not b1_ok:
			continue
		for bsi_v in bp:
			var bsi := int(bsi_v)
			if grid[bsi][2] > 0 or grid[bsi][3] > 0:
				b1_ok = false
				break
			var bpk0 := grid[bsi][0]
			var bpk1 := grid[bsi][1]
			if bpk0 <= 0 or bpk1 <= 0:
				b1_ok = false
				break
			var bmat1 := bpk1 & 0x1F
			var bsh1 := (bpk1 >> 5) & 0x0F
			var brq1 := (bpk1 >> 9) & 0x03
			var is_step_b := (bsh1 == 1 and (brq1 & 1) == 0) or (bsh1 == 2 and brq1 == di and bmat1 != 5 and bmat1 != 6 and bmat1 != 9)
			if not is_step_b:
				b1_ok = false
				break
		if b1_ok:
			var hi_y := tier_y(lv + 1)
			return {
				"kind": "stair",
				"top_vy": 1,
				"top_y": 0.5 * (base_y + hi_y),
				"low_y": base_y,
				"high_y": hi_y,
				"dir": DIRS_S[di],
				"is_cliff_stair": true,
				"is_water": false,
			}

	# B2: Multi-layer 1m stair (base_vy ∈ 5..0, base_vy+1..base_vy+2 clear across all 4 subcells!)
	for base_vy in [5, 4, 3, 2, 1, 0]:
		var head_k_ok := true
		for si in range(4):
			if grid[si][base_vy + 1] > 0 or grid[si][base_vy + 2] > 0:
				head_k_ok = false
				break
		if not head_k_ok:
			continue
		for di in range(4):
			var all_stairs := true
			for si in range(4):
				var pk := grid[si][base_vy]
				var mat := pk & 0x1F
				var sh := (pk >> 5) & 0x0F
				var rq := (pk >> 9) & 0x03
				if pk <= 0 or sh != 2 or rq != di or mat == 5 or mat == 6 or mat == 9:
					all_stairs = false
					break
			var stepped_ok := false
			if not all_stairs:
				var fp2: Array = FRONT_PAIRS[di] as Array
				var bp2: Array = BACK_PAIRS[di] as Array
				stepped_ok = true
				for fsi_v in fp2:
					var fpk := grid[int(fsi_v)][base_vy]
					var fsh := (fpk >> 5) & 0x0F
					var frq := (fpk >> 9) & 0x03
					if fpk <= 0 or fsh != 1 or (frq & 1) != 0:
						stepped_ok = false
						break
				if stepped_ok:
					for bsi_v in bp2:
						var bpk := grid[int(bsi_v)][base_vy]
						var bmat := bpk & 0x1F
						var bsh := (bpk >> 5) & 0x0F
						var brq := (bpk >> 9) & 0x03
						var back_valid := (bsh == 0) or (bsh == 1 and (brq & 1) == 1) or (bsh == 2 and brq == di and bmat != 5 and bmat != 6 and bmat != 9)
						if bpk <= 0 or not back_valid:
							stepped_ok = false
							break
			if all_stairs or stepped_ok:
				var dv2: Vector2i = DIR_VECS[di]
				var nx2 := cx + dv2.x
				var nz2 := cz + dv2.y
				var lo_y2 := base_y + float(base_vy)
				var is_cliff: bool = (base_vy == 0) and in_bounds(nx2, nz2) and not _is_water_ground(get_ground(nx2, nz2)) and get_height(nx2, nz2) == lv + 1
				var hi_y2 := tier_y(lv + 1) if is_cliff else (lo_y2 + 1.0)
				if not is_cliff and has_rooftop_surface(nx2, nz2):
					var rt_y := float(get_rooftop_surface(nx2, nz2).get("top_y", -99.0))
					if rt_y >= lo_y2 + 0.45 and rt_y <= lo_y2 + 1.45:
						hi_y2 = rt_y
				return {
					"kind": "stair",
					"top_vy": base_vy,
					"top_y": 0.5 * (lo_y2 + hi_y2),
					"low_y": lo_y2,
					"high_y": hi_y2,
					"dir": DIRS_S[di],
					"is_cliff_stair": is_cliff,
					"is_water": false,
				}
	return {}


func is_voxel_low_nav_blocker_at(cx: int, cz: int) -> bool:
	## Nav walkability blocker check:
	## - On normal ground: vy ∈ {0, 1, 2} (unbolted SHAPE_DOOR & vy==2 lintel above it pass through).
	## - On walkable `flat_parapet` rooftop: vy ∈ {rooftop_vy .. rooftop_vy+2} (ground setback blocks NEVER block rooftop!).
	if not in_bounds(cx, cz):
		return false
	var ci_b := idx(cx, cz)
	if _building_footprint_cells.has(ci_b) and not _rooftop_surface_by_idx.has(ci_b):
		return false
	var store_v: Variant = landmarks.get("voxel_blocks_v1", null)
	if not (store_v is Dictionary):
		return false
	var store := store_v as Dictionary
	if store.is_empty():
		return false
	var ac := cell_to_acre(cx, cz)
	var ch_v: Variant = store.get("%d,%d" % [ac.x, ac.y], null)
	if not (ch_v is Dictionary):
		return false
	var ch := ch_v as Dictionary
	if ch.is_empty():
		return false
	var meta_v: Variant = store.get("_meta", null)
	var meta_d: Dictionary = meta_v as Dictionary if (meta_v is Dictionary) else {}
	var base_lvx := (cx % ACRE_SIZE) * 2
	var base_lvz := (cz % ACRE_SIZE) * 2
	var vy_base := 0
	if _rooftop_surface_by_idx.has(ci_b):
		var fl_r := int((_rooftop_surface_by_idx[ci_b] as Dictionary).get("floors", 1))
		vy_base = 5 if fl_r == 1 else 9
	var has_open_door_in_cell := false
	for sz in range(2):
		for sx in range(2):
			var pk0 := int(ch.get("%d,%d,%d" % [base_lvx + sx, vy_base, base_lvz + sz], 0))
			if pk0 > 0 and ((pk0 >> 5) & 0x0F) == 6:
				var mrec0: Variant = meta_d.get("%d,%d,%d" % [cx * 2 + sx, vy_base, cz * 2 + sz], null)
				if not (mrec0 is Dictionary and bool((mrec0 as Dictionary).get("bolted", false))):
					has_open_door_in_cell = true
	for dv in range(3):
		var vy := vy_base + dv
		if vy >= 12:
			break
		for sz in range(2):
			for sx in range(2):
				var pk := int(ch.get("%d,%d,%d" % [base_lvx + sx, vy, base_lvz + sz], 0))
				if pk <= 0:
					continue
				var sh := (pk >> 5) & 0x0F
				if sh == 6:
					var mrec: Variant = meta_d.get("%d,%d,%d" % [cx * 2 + sx, vy, cz * 2 + sz], null)
					if mrec is Dictionary and bool((mrec as Dictionary).get("bolted", false)):
						return true
					continue
				if dv == 2 and has_open_door_in_cell:
					continue
				return true
	return false


func sync_voxel_cell(cx: int, cz: int) -> Dictionary:
	## Incrementally updates walkable voxel surface, bridge flag & nav blocker for big cell (cx, cz).
	if not in_bounds(cx, cz):
		return {"surface_changed": false, "bridge_changed": false}
	var ci := idx(cx, cz)
	var old_surf: Dictionary = _voxel_surface_by_idx.get(ci, {}) as Dictionary
	var had_bridge := _voxel_bridge_cells.has(ci)
	var new_surf := _derive_voxel_surface_for_cell(cx, cz)
	var vkey := "vox_%d_%d" % [cx, cz]
	var had_rt := _runtime_blocked_cells.has(vkey)
	var next_rt := false
	if not new_surf.is_empty():
		_voxel_surface_by_idx[ci] = new_surf
		if bool(new_surf.get("is_water", false)) and String(new_surf.get("kind", "")) == "deck":
			_voxel_bridge_cells[ci] = true
		else:
			_voxel_bridge_cells.erase(ci)
		_runtime_blocked_cells.erase(vkey)
	else:
		_voxel_surface_by_idx.erase(ci)
		_voxel_bridge_cells.erase(ci)
		if is_voxel_low_nav_blocker_at(cx, cz):
			_runtime_blocked_cells[vkey] = Vector2i(cx, cz)
			next_rt = true
		else:
			_runtime_blocked_cells.erase(vkey)
	var surface_changed := old_surf != new_surf
	var bridge_changed := had_bridge != _voxel_bridge_cells.has(ci)
	var rt_changed := had_rt != next_rt
	if rt_changed:
		_rebuild_runtime_blocked_index()
	if surface_changed or bridge_changed or rt_changed:
		if surface_changed or bridge_changed:
			terrain_revision += 1
		_mark_nav_dirty_rect(cx, cz, cx, cz)
	_rebuild_voxel_obs_for_cell(cx, cz)
	return {"surface_changed": surface_changed, "bridge_changed": bridge_changed}


func _resync_voxel_cell_and_neighbors(cx: int, cz: int) -> void:
	for d in [Vector2i.ZERO, Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var nx := cx + (d as Vector2i).x
		var nz := cz + (d as Vector2i).y
		if in_bounds(nx, nz) and (_voxel_surface_by_idx.has(idx(nx, nz)) or has_any_voxel_block_in_cell(nx, nz)):
			sync_voxel_cell(nx, nz)


func sync_voxel_runtime_blocks_from_landmarks() -> void:
	## Synchronizes walkable voxel surfaces (bridges/decks/stairs) and pure-runtime nav blockers for vy ∈ {0, 1, 2}.
	## Walkable voxel decks/stairs do NOT register as nav blockers; overhead blocks at vy >= 3 leave cells walkable!
	var stale_keys: Array[String] = []
	for k in _runtime_blocked_cells.keys():
		if String(k).begins_with("vox_"):
			stale_keys.append(String(k))
	for sk in stale_keys:
		_runtime_blocked_cells.erase(sk)
	_voxel_surface_by_idx.clear()
	_voxel_bridge_cells.clear()
	_voxel_obs_by_cell.clear()
	_rooftop_surface_by_idx.clear()
	_rooftop_occ_by_cell.clear()
	_rooftop_ground_by_cell.clear()
	var touched_cells: Dictionary = {}
	var store_v: Variant = landmarks.get("voxel_blocks_v1", null)
	if store_v is Dictionary:
		var store := store_v as Dictionary
		for ck_v in store.keys():
			if String(ck_v) == "_meta":
				continue
			var parts := String(ck_v).split(",")
			if parts.size() != 2:
				continue
			var ax := int(parts[0])
			var az := int(parts[1])
			var ch_v: Variant = store[ck_v]
			if not (ch_v is Dictionary):
				continue
			var ch := ch_v as Dictionary
			for lk_v in ch.keys():
				if int(ch[lk_v]) <= 0:
					continue
				var lp := String(lk_v).split(",")
				if lp.size() != 3:
					continue
				var vy := int(lp[1])
				if vy < 0 or vy > 11:
					continue
				var cx := ax * ACRE_SIZE + (int(lp[0]) >> 1)
				var cz := az * ACRE_SIZE + (int(lp[2]) >> 1)
				if in_bounds(cx, cz):
					touched_cells[Vector2i(cx, cz)] = true
	for cv in touched_cells.keys():
		var c := cv as Vector2i
		var surf := _derive_voxel_surface_for_cell(c.x, c.y)
		if not surf.is_empty():
			var ci := idx(c.x, c.y)
			_voxel_surface_by_idx[ci] = surf
			if bool(surf.get("is_water", false)) and String(surf.get("kind", "")) == "deck":
				_voxel_bridge_cells[ci] = true
		elif is_voxel_low_nav_blocker_at(c.x, c.y):
			_runtime_blocked_cells["vox_%d_%d" % [c.x, c.y]] = c
		_rebuild_voxel_obs_for_cell(c.x, c.y)
	_rebuild_runtime_blocked_index()
	_mark_all_nav_dirty()


func _rebuild_occupancy_index() -> void:
	rebuild_placement_indices()


func _get_ground_b64() -> String:
	if _ground_b64_rev != _ground_rev:
		_ground_b64_cache = Marshalls.raw_to_base64(ground_arr)
		_ground_b64_rev = _ground_rev
	return _ground_b64_cache


func _get_height_b64() -> String:
	if _height_b64_rev != _height_rev:
		_height_b64_cache = Marshalls.raw_to_base64(height_arr)
		_height_b64_rev = _height_rev
	return _height_b64_cache


func _get_path_b64() -> String:
	if _path_b64_rev != _path_rev:
		_path_b64_cache = Marshalls.raw_to_base64(path_arr)
		_path_b64_rev = _path_rev
	return _path_b64_cache


func _get_chamfer_b64() -> String:
	if _chamfer_b64_rev != _chamfer_rev:
		_chamfer_b64_cache = Marshalls.raw_to_base64(chamfer_arr)
		_chamfer_b64_rev = _chamfer_rev
	return _chamfer_b64_cache


func export_state() -> Dictionary:
	return {
		"_v": 1,
		"layout_id": layout_id,
		"island_name": island_name,
		"hemisphere": hemisphere,
		"native_fruit": native_fruit,
		"native_flower": native_flower,
		"terrain_revision": terrain_revision,
		"ground_b64": _get_ground_b64(),
		"height_b64": _get_height_b64(),
		"path_b64": _get_path_b64(),
		"chamfer_b64": _get_chamfer_b64(),
		"ramps": ramps.duplicate(true),
		"bridges": bridges.duplicate(true),
		"placements": placements.duplicate(true),
		"landmarks": landmarks.duplicate(true),
	}


var _import_errors: Array[String] = []


func import_state(d: Dictionary) -> void:
	clear()
	_import_errors.clear()
	if d.is_empty():
		_import_errors.append("empty_tile_map_state")
		return
	layout_id = int(d.get("layout_id", 0))
	island_name = String(d.get("island_name", "MaiValley"))
	hemisphere = String(d.get("hemisphere", "north"))
	native_fruit = String(d.get("native_fruit", "apple"))
	native_flower = String(d.get("native_flower", "cosmos"))
	terrain_revision = int(d.get("terrain_revision", 0))
	var g_raw := Marshalls.base64_to_raw(String(d.get("ground_b64", "")))
	if g_raw.size() == CELL_COUNT:
		ground_arr = g_raw
	else:
		_import_errors.append("corrupt_ground_array_size")
	var h_raw := Marshalls.base64_to_raw(String(d.get("height_b64", "")))
	if h_raw.size() == CELL_COUNT:
		height_arr = h_raw
	else:
		_import_errors.append("corrupt_height_array_size")
	var p_raw := Marshalls.base64_to_raw(String(d.get("path_b64", "")))
	if p_raw.size() == CELL_COUNT:
		path_arr = p_raw
	else:
		_import_errors.append("corrupt_path_array_size")
	var c_raw := Marshalls.base64_to_raw(String(d.get("chamfer_b64", "")))
	if c_raw.size() == CELL_COUNT:
		chamfer_arr = c_raw
	else:
		_import_errors.append("corrupt_chamfer_array_size")
	ramps = (d.get("ramps", {}) as Dictionary).duplicate(true) if (d.get("ramps") is Dictionary) else {}
	bridges = (d.get("bridges", {}) as Dictionary).duplicate(true) if (d.get("bridges") is Dictionary) else {}
	placements = (d.get("placements", {}) as Dictionary).duplicate(true) if (d.get("placements") is Dictionary) else {}
	for retired_pk in placements.keys():
		var rp_v: Variant = placements[retired_pk]
		if rp_v is Dictionary and String((rp_v as Dictionary).get("item_id", "")) in ["tool_slingshot", "tool_golden_slingshot", "tool_ladder"]:
			placements.erase(retired_pk)
	landmarks = (d.get("landmarks", {}) as Dictionary).duplicate(true) if (d.get("landmarks") is Dictionary) else {}
	_ground_rev += 1
	_height_rev += 1
	_path_rev += 1
	_chamfer_rev += 1
	_ground_b64_rev = -1
	_height_b64_rev = -1
	_path_b64_rev = -1
	_chamfer_b64_rev = -1
	_rebuild_ramp_index()
	_rebuild_bridge_index()
	_rebuild_occupancy_index()
	sync_voxel_runtime_blocks_from_landmarks()
	ramp_revision += 1
	_mark_all_nav_dirty()


static func _commerce_is_strict_int(raw: Variant) -> bool:
	var t := typeof(raw)
	if t == TYPE_INT:
		return true
	if t == TYPE_FLOAT:
		var fv := float(raw)
		return not is_nan(fv) and is_finite(fv) and fv == floor(fv) and absf(fv) <= 9007199254740991.0
	return false


static func _commerce_has_control_chars(s: String) -> bool:
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		if cp < 0x20 or cp == 0x7F:
			return true
		if (cp >= 0x202A and cp <= 0x202E) or (cp >= 0x2066 and cp <= 0x2069):
			return true
	return false


static func _commerce_is_valid_lower_id(raw: Variant, max_len: int, allow_empty: bool = false) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if s.is_empty():
		return allow_empty
	if s.length() > max_len:
		return false
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		var ok := (cp >= 0x61 and cp <= 0x7A) or (cp >= 0x30 and cp <= 0x39) or cp == 0x5F or cp == 0x2D
		if not ok:
			return false
	return true


static func _validate_placement_sale_meta(raw: Variant, errs: Array[String]) -> void:
	if not (raw is Dictionary):
		errs.append("invalid_placement_sale_type")
		return
	var sd := raw as Dictionary
	for k in sd.keys():
		if not (k is String) or not (String(k) in ["price", "seller_cid", "pinned", "mode"]):
			errs.append("unknown_placement_sale_key")
			return
	if not sd.has("price") or not _commerce_is_strict_int(sd["price"]):
		errs.append("invalid_placement_sale_price")
		return
	var pr := int(sd["price"])
	if pr < 1 or pr > 99999:
		errs.append("invalid_placement_sale_price_range")
		return
	if not sd.has("pinned") or typeof(sd["pinned"]) != TYPE_BOOL:
		errs.append("invalid_placement_sale_pinned")
		return
	if not sd.has("mode") or not (sd["mode"] is String) or not (String(sd["mode"]) in ["consumable", "sample", "replica"]):
		errs.append("invalid_placement_sale_mode")
		return
	if not sd.has("seller_cid") or not _commerce_is_valid_lower_id(sd["seller_cid"], 32, false):
		errs.append("invalid_placement_sale_seller_cid")
		return


func _validate_surface_child_host(pd: Dictionary, pmeta: Dictionary, errs: Array[String]) -> void:
	## Tabletop children must reference a live (or voxel-surface) host and sit inside the map / host rect.
	if not (pmeta["host_pid"] is String):
		errs.append("invalid_surface_child_host_pid")
		return
	var hpid := String(pmeta["host_pid"])
	var ccx := int(pd.get("cx", -1))
	var ccz := int(pd.get("cz", -1))
	if not in_bounds(ccx, ccz):
		errs.append("surface_child_out_of_bounds")
		return
	if is_voxel_surface_host(hpid):
		if parse_voxel_surface_host(hpid) != Vector2i(ccx, ccz):
			errs.append("surface_child_voxel_host_mismatch")
		return
	var host_v: Variant = placements.get(hpid, null)
	if hpid.is_empty() or not (host_v is Dictionary):
		errs.append("surface_child_missing_host")
		return
	var host := host_v as Dictionary
	var hmeta_v: Variant = host.get("meta", null)
	if hmeta_v is Dictionary and (hmeta_v as Dictionary).has("host_pid"):
		errs.append("surface_child_nested_host")
		return
	var hr := Rect2i(int(host.get("cx", 0)), int(host.get("cz", 0)), maxi(1, int(host.get("w", 1))), maxi(1, int(host.get("h", 1))))
	if not hr.has_point(Vector2i(ccx, ccz)):
		errs.append("surface_child_outside_host")


static func _validate_placement_stall_meta(raw: Variant, errs: Array[String]) -> void:
	if not (raw is Dictionary):
		errs.append("invalid_placement_stall_type")
		return
	var st := raw as Dictionary
	for k in st.keys():
		if not (k is String) or not (String(k) in ["name", "manager_cid", "sign_design_id"]):
			errs.append("unknown_placement_stall_key")
			return
	if st.has("name"):
		if not (st["name"] is String):
			errs.append("invalid_placement_stall_name")
			return
		var nm := String(st["name"])
		if nm.length() > 16 or _commerce_has_control_chars(nm):
			errs.append("invalid_placement_stall_name")
			return
	if st.has("manager_cid"):
		if not _commerce_is_valid_lower_id(st["manager_cid"], 32, true):
			errs.append("invalid_placement_stall_manager_cid")
			return
	if st.has("sign_design_id"):
		if not _commerce_is_valid_lower_id(st["sign_design_id"], 64, true):
			errs.append("invalid_placement_stall_sign_design_id")
			return


static func _validate_commerce_v1_landmark(raw: Variant, errs: Array[String]) -> void:
	if not (raw is Dictionary):
		errs.append("invalid_commerce_v1_type")
		return
	var cd := raw as Dictionary
	for ck in cd.keys():
		if not (ck is String) or not (String(ck) in ["last_prices", "sold_out_pins"]):
			errs.append("unknown_commerce_v1_key")
			return
	if cd.has("last_prices"):
		var lp_v: Variant = cd["last_prices"]
		if not (lp_v is Dictionary):
			errs.append("invalid_commerce_last_prices_type")
			return
		var lp := lp_v as Dictionary
		if lp.size() > 256:
			errs.append("commerce_last_prices_over_limit")
			return
		for lpk in lp.keys():
			if not (lpk is String):
				errs.append("invalid_commerce_last_price_key")
				return
			var lpks := String(lpk)
			if lpks.is_empty() or lpks.length() > 192 or _commerce_has_control_chars(lpks):
				errs.append("invalid_commerce_last_price_key")
				return
			if not _commerce_is_strict_int(lp[lpk]):
				errs.append("invalid_commerce_last_price_value")
				return
			var lpv := int(lp[lpk])
			if lpv < 1 or lpv > 99999:
				errs.append("invalid_commerce_last_price_range")
				return
	if cd.has("sold_out_pins"):
		var pins_v: Variant = cd["sold_out_pins"]
		if not (pins_v is Array):
			errs.append("invalid_commerce_sold_out_pins_type")
			return
		var pins := pins_v as Array
		if pins.size() > 128:
			errs.append("commerce_sold_out_pins_over_limit")
			return
		var allowed_pin_keys := [
			"pin_id", "scope", "home_id", "room_id", "x2", "z2",
			"cx", "cz", "rot", "host_uid", "host_pid", "surface_slot",
			"local_offset", "item_id", "variant", "dish_dna", "price", "seller_cid",
		]
		for pv in pins:
			if not (pv is Dictionary):
				errs.append("invalid_commerce_pin_entry")
				return
			var pin := pv as Dictionary
			for pk in pin.keys():
				if not (pk is String) or not (String(pk) in allowed_pin_keys):
					errs.append("unknown_commerce_pin_key")
					return
			var sc_v: Variant = pin.get("scope", null)
			if not (sc_v is String) or not (String(sc_v) in ["indoor", "outdoor"]):
				errs.append("invalid_commerce_pin_scope")
				return
			if not _commerce_is_valid_lower_id(pin.get("item_id", null), 96, false):
				errs.append("invalid_commerce_pin_item_id")
				return
			if not pin.has("price") or not _commerce_is_strict_int(pin["price"]):
				errs.append("invalid_commerce_pin_price")
				return
			var pp := int(pin["price"])
			if pp < 1 or pp > 99999:
				errs.append("invalid_commerce_pin_price_range")
				return
			if pin.has("pin_id") and not _commerce_is_valid_lower_id(pin["pin_id"], 64, true):
				errs.append("invalid_commerce_pin_id")
				return
			if pin.has("seller_cid") and not _commerce_is_valid_lower_id(pin["seller_cid"], 32, true):
				errs.append("invalid_commerce_pin_seller_cid")
				return
			if pin.has("variant"):
				if not (pin["variant"] is String) or String(pin["variant"]).length() > 160 or _commerce_has_control_chars(String(pin["variant"])):
					errs.append("invalid_commerce_pin_variant")
					return
			if pin.has("dish_dna"):
				if not (pin["dish_dna"] is String) or String(pin["dish_dna"]).length() > 160 or _commerce_has_control_chars(String(pin["dish_dna"])):
					errs.append("invalid_commerce_pin_dish_dna")
					return
			if pin.has("rot"):
				if not _commerce_is_strict_int(pin["rot"]) or int(pin["rot"]) < 0 or int(pin["rot"]) >= 360:
					errs.append("invalid_commerce_pin_rot")
					return
			if String(sc_v) == "indoor":
				if not _commerce_is_valid_lower_id(pin.get("home_id", null), 64, false):
					errs.append("invalid_commerce_pin_home_id")
					return
				if not _commerce_is_valid_lower_id(pin.get("room_id", null), 32, false):
					errs.append("invalid_commerce_pin_room_id")
					return
				if not pin.has("x2") or not pin.has("z2") or not _commerce_is_strict_int(pin["x2"]) or not _commerce_is_strict_int(pin["z2"]):
					errs.append("invalid_commerce_pin_indoor_coord")
					return
				var ix2 := int(pin["x2"])
				var iz2 := int(pin["z2"])
				if ix2 < -64 or ix2 > 64 or iz2 < -64 or iz2 > 64:
					errs.append("invalid_commerce_pin_indoor_coord_range")
					return
				if pin.has("host_uid"):
					if not (pin["host_uid"] is String) or String(pin["host_uid"]).length() > 64 or _commerce_has_control_chars(String(pin["host_uid"])):
						errs.append("invalid_commerce_pin_host_uid")
						return
			else:
				if not pin.has("cx") or not pin.has("cz") or not _commerce_is_strict_int(pin["cx"]) or not _commerce_is_strict_int(pin["cz"]):
					errs.append("invalid_commerce_pin_outdoor_coord")
					return
				if not in_bounds(int(pin["cx"]), int(pin["cz"])):
					errs.append("invalid_commerce_pin_outdoor_coord_range")
					return
				if pin.has("host_pid"):
					if not (pin["host_pid"] is String) or String(pin["host_pid"]).length() > 64 or _commerce_has_control_chars(String(pin["host_pid"])):
						errs.append("invalid_commerce_pin_host_pid")
						return
				if pin.has("surface_slot"):
					if not _commerce_is_strict_int(pin["surface_slot"]) or int(pin["surface_slot"]) < -1 or int(pin["surface_slot"]) > 15:
						errs.append("invalid_commerce_pin_surface_slot")
						return
				if pin.has("local_offset"):
					var lo_v: Variant = pin["local_offset"]
					if not (lo_v is Array) or (lo_v as Array).size() != 3:
						errs.append("invalid_commerce_pin_local_offset")
						return
					for lov in (lo_v as Array):
						var lt := typeof(lov)
						if lt != TYPE_INT and (lt != TYPE_FLOAT or is_nan(float(lov)) or not is_finite(float(lov))):
							errs.append("invalid_commerce_pin_local_offset")
							return


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if ground_arr.size() != CELL_COUNT or height_arr.size() != CELL_COUNT:
		errs.append("invalid_array_size")
	if not (hemisphere in ["north", "south"]):
		errs.append("invalid_hemisphere")
	if landmarks.is_empty() or not landmarks.has("plaza_origin") or not landmarks.has("airport_tile"):
		errs.append("missing_required_landmarks")
	else:
		for lkey in ["plaza_origin", "airport_tile"]:
			var lv: Variant = landmarks.get(lkey, null)
			var ok_coord := false
			if lv is Array and (lv as Array).size() >= 2:
				ok_coord = in_bounds(int((lv as Array)[0]), int((lv as Array)[1]))
			elif lv is Vector2i:
				ok_coord = in_bounds((lv as Vector2i).x, (lv as Vector2i).y)
			if not ok_coord:
				errs.append("invalid_landmark_coord_%s" % lkey)
	for pid_k in placements.keys():
		var p: Variant = placements[pid_k]
		if not (p is Dictionary):
			errs.append("invalid_placement_type")
			break
		var pd := p as Dictionary
		var pw := int(pd.get("w", 1))
		var ph := int(pd.get("h", 1))
		if pw < 1 or pw > 16 or ph < 1 or ph > 16:
			errs.append("invalid_placement_footprint")
			break
		var pmeta_v: Variant = pd.get("meta", null)
		if pmeta_v is Dictionary:
			var pmeta := pmeta_v as Dictionary
			if pmeta.has("sale"):
				_validate_placement_sale_meta(pmeta["sale"], errs)
			if pmeta.has("stall"):
				_validate_placement_stall_meta(pmeta["stall"], errs)
			if pmeta.has("host_pid"):
				_validate_surface_child_host(pd, pmeta, errs)
	if landmarks.has("commerce_v1"):
		_validate_commerce_v1_landmark(landmarks["commerce_v1"], errs)
	if landmarks.has("voxel_blocks_v1"):
		var vb_v: Variant = landmarks.get("voxel_blocks_v1", null)
		if not (vb_v is Dictionary):
			errs.append("invalid_voxel_blocks_type")
		else:
			var vb_total := 0
			for ck_v in (vb_v as Dictionary).keys():
				var ch_v: Variant = (vb_v as Dictionary)[ck_v]
				if String(ck_v) == "_meta":
					if not (ch_v is Dictionary):
						errs.append("invalid_voxel_meta_type")
						break
					continue
				if not (ch_v is Dictionary):
					errs.append("invalid_voxel_chunk_type")
					break
				vb_total += (ch_v as Dictionary).size()
			if vb_total > 24576:
				errs.append("voxel_blocks_over_limit")
	if landmarks.has("voxel_stamps_v1"):
		var vs_v: Variant = landmarks.get("voxel_stamps_v1", null)
		if not (vs_v is Dictionary):
			errs.append("invalid_voxel_stamps_type")
		else:
			var vs_d := vs_v as Dictionary
			if vs_d.size() > 3:
				errs.append("voxel_stamps_over_limit")
			for sk_v in vs_d.keys():
				var sv: Variant = vs_d[sk_v]
				if not (sv is Dictionary):
					errs.append("invalid_voxel_stamp_entry")
					break
				var sd := sv as Dictionary
				var sz_v: Variant = sd.get("size", null)
				var bl_v: Variant = sd.get("blocks", null)
				if not (sz_v is Array) or (sz_v as Array).size() != 3 or not (bl_v is Array):
					errs.append("invalid_voxel_stamp_schema")
					break
				var sza := sz_v as Array
				if int(sza[0]) < 1 or int(sza[0]) > 6 or int(sza[1]) < 1 or int(sza[1]) > 6 or int(sza[2]) < 1 or int(sza[2]) > 6 or (bl_v as Array).size() > 216:
					errs.append("voxel_stamp_bounds_invalid")
					break
	if landmarks.has("street_facades_v1"):
		var sf_val: Variant = landmarks.get("street_facades_v1", null)
		if not (sf_val is Dictionary):
			errs.append("invalid_street_facades_type")
		else:
			var sf_dict := sf_val as Dictionary
			if sf_dict.size() > 64:
				errs.append("street_facades_over_limit")
			for sf_k in sf_dict.keys():
				var sf_ent: Variant = sf_dict[sf_k]
				if not (sf_ent is Dictionary):
					errs.append("invalid_street_facade_entry")
					break
				var sf_ed := sf_ent as Dictionary
				for fkey in sf_ed.keys():
					if not (String(fkey) in ["rowhouse_join", "theme", "roof_type", "roof_color", "crown_style", "awning_style"]):
						errs.append("invalid_street_facade_field")
						break
					var fval: Variant = sf_ed[fkey]
					if String(fkey) == "rowhouse_join":
						if not (fval is bool):
							errs.append("invalid_street_facade_bool")
							break
					elif not (fval is String) or String(fval).length() > 48:
						errs.append("invalid_street_facade_str")
						break
	return errs
