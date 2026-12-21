extends RefCounted
class_name IsleTileMap
## 112x96 ACNH island logical tile map (7x6 = 42 acres, 16x16 tiles per acre, 2.0m per tile).
## Single authoritative source of truth for ground type, cliff elevation, paths, chamfers,
## ramps, bridges, and sparse multi-tile object/building placements.

const WIDTH: int = 112
const HEIGHT: int = 96
const ACRE_SIZE: int = 16
const ACRES_X: int = 7
const ACRES_Z: int = 6
const TILE_SIZE_M: float = 2.0
const LAYER_HEIGHT_M: float = 1.32
const WATER_SURFACE_Y: float = -0.22
const ORIGIN_X: float = -112.0
const ORIGIN_Z: float = -96.0
const CELL_COUNT: int = WIDTH * HEIGHT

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

var _occ_by_cell: Dictionary = {} # cell_idx -> blocking placement_id
var _ground_by_cell: Dictionary = {} # cell_idx -> non-blocking placement_id (ground item / weed / flower)
var _bridge_cells: Dictionary = {} # cell_idx -> bridge_id
var terrain_revision: int = 0
var nav_revision: int = 0 # Bumped on BOTH terrain edits and blocking placement edits so IsleTileNav NEVER goes stale!
var semantic_revision: int = 0 # Bumped on path_arr & non-blocking flora edits so IsleTileNav._cost_buf updates incrementally!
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
	"museum_tent",
	"museum_building",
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
	landmarks.clear()
	_occ_by_cell.clear()
	_ground_by_cell.clear()
	_bridge_cells.clear()
	_building_apron_cells.clear()
	terrain_revision = 0
	nav_revision = 0
	semantic_revision = 0
	_acre_nav_revs.resize(ACRES_X * ACRES_Z)
	_acre_nav_revs.fill(0)
	_acre_sem_revs.resize(ACRES_X * ACRES_Z)
	_acre_sem_revs.fill(0)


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
		terrain_revision += 1
		_mark_nav_dirty_rect(cx, cz, cx, cz)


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
		terrain_revision += 1
		_mark_nav_dirty_rect(cx, cz, cx, cz)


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
		terrain_revision += 1
		_mark_sem_dirty_rect(cx, cz, cx, cz)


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
		terrain_revision += 1


func is_water_cell(cx: int, cz: int) -> bool:
	var g := get_ground(cx, cz)
	return g == Ground.SEA or g == Ground.RIVER or g == Ground.POND or g == Ground.WATERFALL


func is_freshwater_cell(cx: int, cz: int) -> bool:
	var g := get_ground(cx, cz)
	return g == Ground.RIVER or g == Ground.POND or g == Ground.WATERFALL


func is_bridge_cell(cx: int, cz: int) -> bool:
	if _bridge_cells.is_empty():
		return false
	return in_bounds(cx, cz) and _bridge_cells.has(idx(cx, cz))


func get_ramp_at(cx: int, cz: int) -> Dictionary:
	if ramps.is_empty():
		return {}
	var key := "%d,%d" % [cx, cz]
	return ramps.get(key, {}) as Dictionary


func set_ramp(cx: int, cz: int, dir: String, style: String = "stone") -> void:
	if write_fence or not in_bounds(cx, cz):
		return
	var key := "%d,%d" % [cx, cz]
	ramps[key] = {"cx": cx, "cz": cz, "dir": dir, "style": style}
	terrain_revision += 1
	_mark_nav_dirty_rect(cx, cz, cx, cz)


func erase_ramp(cx: int, cz: int) -> void:
	if write_fence:
		return
	var key := "%d,%d" % [cx, cz]
	if ramps.erase(key):
		terrain_revision += 1
		_mark_all_nav_dirty()


func add_bridge(bridge_id: String, cx: int, cz: int, dir: String, span: int = 3, style: String = "log_bridge") -> bool:
	if write_fence or bridge_id.is_empty():
		return false
	# Opus G2: canonicalize direction ("east" or "south") & store clamped span 2..5 so visuals & nav match!
	var c_dir := "east" if (dir == "east" or dir == "west") else "south"
	var c_span := clampi(span, 2, 5)
	bridges[bridge_id] = {"id": bridge_id, "cx": cx, "cz": cz, "dir": c_dir, "span": c_span, "style": style}
	_rebuild_bridge_index()
	terrain_revision += 1
	_mark_nav_dirty_rect(cx, cz, cx + c_span, cz + c_span)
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
	for bid_k in bridges.keys():
		var bd: Dictionary = bridges[bid_k] as Dictionary
		var cx: int = int(bd.get("cx", 0))
		var cz: int = int(bd.get("cz", 0))
		var dir: String = String(bd.get("dir", "east"))
		var span: int = clampi(int(bd.get("span", 3)), 2, 5)
		var dx := 1 if (dir == "east" or dir == "west") else 0
		var dz := 1 if (dir == "north" or dir == "south") else 0
		for i in range(span):
			for side in range(2): # 2 tiles wide (4m) ACNH bridge
				var tx := cx + dx * i + (0 if dx != 0 else side)
				var tz := cz + dz * i + (side if dx != 0 else 0)
				if in_bounds(tx, tz):
					_bridge_cells[idx(tx, tz)] = String(bid_k)


func cell_surface_y(cx: int, cz: int) -> float:
	if is_bridge_cell(cx, cz):
		return tier_y(maxi(1, get_height(cx, cz))) + 0.14
	var lv := get_height(cx, cz)
	if is_water_cell(cx, cz):
		return tier_y(lv) - 0.20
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
	return cell_surface_y(c.x, c.y)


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


func _update_building_apron_index(pid: String, p: Dictionary, is_add: bool) -> void:
	if pid.is_empty() or not is_building_placement_kind(String(p.get("kind", ""))):
		return
	var bx := int(p.get("cx", 0))
	var bz := int(p.get("cz", 0))
	var bw := clampi(int(p.get("w", 1)), 1, 16)
	var bh := clampi(int(p.get("h", 1)), 1, 16)
	var az := bz + bh
	if az < 0 or az >= HEIGHT:
		return
	for dx in range(bw):
		var ax := bx + dx
		if ax < 0 or ax >= WIDTH:
			continue
		var ci := idx(ax, az)
		if is_add:
			var arr: Array = _building_apron_cells.get(ci, []) as Array
			if not arr.has(pid):
				arr.append(pid)
				_building_apron_cells[ci] = arr
		else:
			if _building_apron_cells.has(ci):
				var arr2: Array = _building_apron_cells[ci] as Array
				arr2.erase(pid)
				if arr2.is_empty():
					_building_apron_cells.erase(ci)
				else:
					_building_apron_cells[ci] = arr2


func is_plaza_landmark_cell(cx: int, cz: int) -> bool:
	## Resident Services Pavilion / Town Hall + flanking ATM & DIY bench occupy the north 4x2 core of the 6x5 Plaza.
	## When landmarks["open_plaza_center"] is enabled (partner mode), only the flanking terminal (po.x+1)
	## and workbench (po.x+4) columns are blocked, leaving the center 2x2 (po.x+2..3, po.y..po.y+1) open
	## so the player can either place Partner's Cabin right on the plaza center or keep it an open square!
	if not landmarks.has("layout_name") or not landmarks.has("plaza_origin"):
		return false
	if get_ground(cx, cz) != Ground.PLAZA:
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
	for dz in range(h):
		for dx in range(w):
			var tx := cx + dx
			var tz := cz + dz
			if not in_bounds(tx, tz) or is_boundary_ridge(tx, tz) or is_gatehouse_cell(tx, tz) or is_plaza_landmark_cell(tx, tz) or is_plaza_curb_clearance_cell(tx, tz):
				return false
			var g := get_ground(tx, tz)
			if g == Ground.SEA or g == Ground.RIVER or g == Ground.POND or g == Ground.WATERFALL or g == Ground.AIRPORT_DOCK:
				return false
			if not allow_plaza and g == Ground.PLAZA:
				return false
			if not allow_beach and (g == Ground.BEACH or g == Ground.ROCK_SHORE):
				return false
			if get_height(tx, tz) != base_lv:
				return false
			if not get_ramp_at(tx, tz).is_empty() or is_bridge_cell(tx, tz):
				return false
			if not allow_non_blocking:
				var ci := idx(tx, tz)
				if _occ_by_cell.has(ci) and (ignore_pid.is_empty() or String(_occ_by_cell[ci]) != ignore_pid):
					return false
				if _ground_by_cell.has(ci) and (ignore_pid.is_empty() or String(_ground_by_cell[ci]) != ignore_pid):
					return false
				if is_building_doorway_or_apron_cell(tx, tz, ignore_pid):
					return false
	return true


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
	var allow_infra := String(entry.get("kind", "")) == "construction_site"
	for dz in range(h):
		for dx in range(w):
			if not in_bounds(cx + dx, cz + dz):
				return false
			# Opus G3: refuse placing regular items/buildings onto bridge or ramp cells!
			if not allow_infra and (is_bridge_cell(cx + dx, cz + dz) or not get_ramp_at(cx + dx, cz + dz).is_empty()):
				return false
			var ci := idx(cx + dx, cz + dz)
			if _occ_by_cell.has(ci) and String(_occ_by_cell[ci]) != pid:
				return false
			if _ground_by_cell.has(ci) and String(_ground_by_cell[ci]) != pid:
				return false
	placements[pid] = entry.duplicate(true)
	_update_building_apron_index(pid, placements[pid] as Dictionary, true)
	if blocking:
		for dz in range(h):
			for dx in range(w):
				_occ_by_cell[idx(cx + dx, cz + dz)] = pid
		_mark_nav_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
	else:
		for dz in range(h):
			for dx in range(w):
				_ground_by_cell[idx(cx + dx, cz + dz)] = pid
		_mark_sem_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
	return true


func update_placement(pid: String, updated: Dictionary) -> bool:
	## Strict write_fence-guarded in-place update for existing placements (NEVER bypass placements[] directly!).
	if write_fence or pid.is_empty() or not placements.has(pid):
		return false
	var old := placements[pid] as Dictionary
	var copy := updated.duplicate(true)
	copy["id"] = pid
	if String(old.get("kind", "")) != String(copy.get("kind", "")) or bool(old.get("blocking", true)) != bool(copy.get("blocking", true)) or int(old.get("cx", 0)) != int(copy.get("cx", 0)) or int(old.get("cz", 0)) != int(copy.get("cz", 0)) or int(old.get("w", 1)) != int(copy.get("w", 1)) or int(old.get("h", 1)) != int(copy.get("h", 1)):
		remove_placement(pid)
		if not add_placement(copy):
			add_placement(old)
			return false
		return true
	placements[pid] = copy
	return true


func remove_placement(pid: String) -> Dictionary:
	if write_fence:
		return {}
	if not placements.has(pid):
		return {}
	var old: Dictionary = placements[pid] as Dictionary
	placements.erase(pid)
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
	if bool(old.get("blocking", true)):
		_mark_nav_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
	else:
		_mark_sem_dirty_rect(cx, cz, cx + w - 1, cz + h - 1)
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


func rebuild_placement_indices() -> void:
	_occ_by_cell.clear()
	_ground_by_cell.clear()
	_building_apron_cells.clear()
	for pid_k in placements.keys():
		var p: Dictionary = placements[pid_k] as Dictionary
		var cx := int(p.get("cx", 0))
		var cz := int(p.get("cz", 0))
		var w := clampi(int(p.get("w", 1)), 1, 16)
		var h := clampi(int(p.get("h", 1)), 1, 16)
		p["w"] = w
		p["h"] = h
		placements[pid_k] = p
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
						_ground_by_cell[idx(cx + dx, cz + dz)] = String(pid_k)


func is_cell_blocked_by_placement(cx: int, cz: int) -> bool:
	var p := get_placement_at(cx, cz)
	if p.is_empty():
		return false
	return bool(p.get("blocking", true))


func is_lake() -> bool:
	return landmarks.get("region", "") == "lake"


func is_boundary_ridge(cx: int, cz: int) -> bool:
	return is_lake() and mini(cz, mini(cx, WIDTH - 1 - cx)) < 6


func is_gatehouse_cell(cx: int, cz: int) -> bool:
	if cz < HEIGHT - 13 or not landmarks.has("layout_name"):
		return false
	# Keep the open 3x3 pier approach apron free of trees, rocks, weeds, and placed buildings.
	var dock := get_airport_tile()
	return absi(cx - dock.x) <= 1 and cz >= dock.y - 3 and cz < dock.y


func get_walkable_land(cx: int, cz: int) -> bool:
	if not in_bounds(cx, cz) or is_boundary_ridge(cx, cz) or is_plaza_landmark_cell(cx, cz):
		return false
	if is_bridge_cell(cx, cz):
		return true
	if is_water_cell(cx, cz):
		return false
	if is_cell_blocked_by_placement(cx, cz):
		return false
	return true


func get_plaza_origin() -> Vector2i:
	var p: Variant = landmarks.get("plaza_origin", [53, 52])
	if p is Array and (p as Array).size() >= 2:
		return Vector2i(int((p as Array)[0]), int((p as Array)[1]))
	if p is Vector2i:
		return p as Vector2i
	return Vector2i(53, 52)


func get_airport_tile() -> Vector2i:
	var p: Variant = landmarks.get("airport_tile", [56, 86])
	if p is Array and (p as Array).size() >= 2:
		return Vector2i(int((p as Array)[0]), int((p as Array)[1]))
	if p is Vector2i:
		return p as Vector2i
	return Vector2i(56, 86)


func _rebuild_occupancy_index() -> void:
	rebuild_placement_indices()


func export_state() -> Dictionary:
	return {
		"_v": 1,
		"layout_id": layout_id,
		"island_name": island_name,
		"hemisphere": hemisphere,
		"native_fruit": native_fruit,
		"native_flower": native_flower,
		"terrain_revision": terrain_revision,
		"ground_b64": Marshalls.raw_to_base64(ground_arr),
		"height_b64": Marshalls.raw_to_base64(height_arr),
		"path_b64": Marshalls.raw_to_base64(path_arr),
		"chamfer_b64": Marshalls.raw_to_base64(chamfer_arr),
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
		if rp_v is Dictionary and String((rp_v as Dictionary).get("item_id", "")) in ["tool_slingshot", "tool_golden_slingshot"]:
			placements.erase(retired_pk)
	landmarks = (d.get("landmarks", {}) as Dictionary).duplicate(true) if (d.get("landmarks") is Dictionary) else {}
	_rebuild_bridge_index()
	_rebuild_occupancy_index()
	_mark_all_nav_dirty()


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
	return errs
