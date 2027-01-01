extends RefCounted
class_name IsleTerraforming
## MaiValley ACNH M7 3D Island Designer Terraforming Engine.
## All placement and actor checks run before terrain and inventory changes.
static func _island_gen_script() -> Script:
	return load("res://scripts/isle/world/isle_island_gen.gd") as Script
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleVoxelBlocksScript = preload("res://scripts/isle/world/isle_voxel_blocks.gd")

const G = IsleTileMapScript.Ground
const VALID_MODES: Array[String] = ["path", "water", "cliff", "chamfer", "voxel"]
const VALID_PERMIT_IDS: Array[String] = [
	"permit_path_dirt",
	"permit_path_dark_dirt",
	"permit_path_sand",
	"permit_path_arched_tile",
	"permit_path_brick",
	"permit_path_wood",
	"permit_path_terracotta",
	"permit_path_custom",
	"permit_waterscaping",
	"permit_cliff",
]
const PATH_KIND_TO_PERMIT: Dictionary = {
	1: "permit_path_dirt",
	2: "permit_path_dark_dirt",
	3: "permit_path_sand",
	4: "permit_path_arched_tile",
	5: "permit_path_brick",
	6: "permit_path_wood",
	7: "permit_path_terracotta",
	8: "permit_path_custom",
}

const MAX_CLIFF_TIER: int = 3
const BORDER_MARGIN: int = 6
const BFS_WATER_LIMIT: int = IsleTileMapScript.CELL_COUNT
const DIRS_4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

static var _lock_cache: Dictionary = {} # {map_id, nav_rev, terrain_rev, p_sz, b_sz, r_sz, b_foot, b_porch, bridge_abut, ramp_appr, landmark_lock, mouth_lock}

var water_op := "water"
var shore_kind := -1
var cliff_raise := true
var helmet_on: bool = false
var unlocked_permits: Array[String] = []
var active_mode: String = "path" # "path" | "water" | "cliff" | "chamfer" | "voxel"
var selected_path_kind: int = IsleTileMapScript.PathKind.STONE
var selected_design_slot: int = 0
var voxel_mat_id: int = IsleVoxelBlocksScript.MAT_BLUESTONE
var voxel_shape_id: int = IsleVoxelBlocksScript.SHAPE_FULL
var voxel_rot_q: int = 0
var voxel_remove_mode: bool = false
var voxel_subtab: String = "basic" # "basic" | "func" | "stamp"
var voxel_stamp_slot: int = 0 # 0..2
var voxel_stamp_sampling: bool = false
var voxel_stamp_anchor_a: Vector3i = Vector3i(-1, -1, -1)
var voxel_stamp_rot: int = 0 # 0..3
var designer_unlocked_cached: bool = true
var edits_count: int = 0
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	helmet_on = false
	unlocked_permits.clear()
	active_mode = "path"
	selected_path_kind = IsleTileMapScript.PathKind.STONE
	selected_design_slot = 0
	voxel_mat_id = IsleVoxelBlocksScript.MAT_BLUESTONE
	voxel_shape_id = IsleVoxelBlocksScript.SHAPE_FULL
	voxel_rot_q = 0
	voxel_remove_mode = false
	voxel_subtab = "basic"
	voxel_stamp_slot = 0
	voxel_stamp_sampling = false
	voxel_stamp_anchor_a = Vector3i(-1, -1, -1)
	voxel_stamp_rot = 0
	designer_unlocked_cached = true
	edits_count = 0
	_import_errors.clear()


func has_permit(permit_id: String) -> bool:
	return unlocked_permits.has(permit_id)


func unlock_permit(permit_id: String) -> Dictionary:
	if not VALID_PERMIT_IDS.has(permit_id):
		return {"ok": false, "reason": "unknown_permit"}
	if unlocked_permits.has(permit_id):
		return {"ok": true, "already_unlocked": true, "permit_id": permit_id}
	unlocked_permits.append(permit_id)
	return {"ok": true, "already_unlocked": false, "permit_id": permit_id}


func set_active_mode(mode: String) -> Dictionary:
	if not VALID_MODES.has(mode):
		return {"ok": false, "reason": "invalid_mode"}
	active_mode = mode
	return {"ok": true, "mode": active_mode}


func set_selected_path(path_kind: int, design_slot: int = -1) -> Dictionary:
	if path_kind < 0 or path_kind > 8:
		return {"ok": false, "reason": "invalid_path_kind"}
	selected_path_kind = path_kind
	if design_slot >= 0 and design_slot < 50:
		selected_design_slot = design_slot
	return {"ok": true, "path_kind": selected_path_kind, "design_slot": selected_design_slot}


func set_voxel_material(mat_id: int) -> Dictionary:
	voxel_mat_id = clampi(mat_id, 1, IsleVoxelBlocksScript.MAT_COUNT)
	return {"ok": true, "mat_id": voxel_mat_id}


func set_voxel_shape(shape_id: int) -> Dictionary:
	voxel_shape_id = clampi(shape_id, 0, IsleVoxelBlocksScript.SHAPE_COUNT - 1)
	if voxel_shape_id >= IsleVoxelBlocksScript.SHAPE_DOOR:
		voxel_subtab = "func"
	elif voxel_subtab == "stamp":
		voxel_subtab = "basic"
	return {"ok": true, "shape_id": voxel_shape_id}


func set_voxel_subtab(tab_id: String) -> Dictionary:
	if tab_id not in ["basic", "func", "stamp"]:
		return {"ok": false, "reason": "invalid_subtab"}
	voxel_subtab = tab_id
	if tab_id == "basic" and voxel_shape_id >= IsleVoxelBlocksScript.SHAPE_DOOR:
		voxel_shape_id = IsleVoxelBlocksScript.SHAPE_FULL
	elif tab_id == "func" and voxel_shape_id < IsleVoxelBlocksScript.SHAPE_DOOR:
		voxel_shape_id = IsleVoxelBlocksScript.SHAPE_DOOR
	if tab_id != "stamp":
		voxel_stamp_sampling = false
		voxel_stamp_anchor_a = Vector3i(-1, -1, -1)
	return {"ok": true, "subtab": voxel_subtab}


func set_voxel_stamp_slot(slot_idx: int) -> void:
	voxel_stamp_slot = clampi(slot_idx, 0, IsleVoxelBlocksScript.MAX_STAMP_SLOTS - 1)


func set_voxel_stamp_sampling(active: bool) -> void:
	voxel_stamp_sampling = active
	if not active:
		voxel_stamp_anchor_a = Vector3i(-1, -1, -1)


func rotate_voxel(delta: int = 1) -> int:
	if voxel_subtab == "stamp":
		voxel_stamp_rot = (voxel_stamp_rot + delta) & 3
		return voxel_stamp_rot
	voxel_rot_q = (voxel_rot_q + delta) & 3
	return voxel_rot_q


func set_voxel_remove_mode(rm: bool) -> void:
	voxel_remove_mode = rm


func toggle_helmet(
	island_eval: Variant,
	onboarding: Variant,
	on_tour: bool,
	is_indoor: bool,
	is_swimming: bool,
	force_state: int = -1, # -1 toggle, 0 off, 1 on
	allow_voxel_day1: bool = false
) -> Dictionary:
	var want_on := (not helmet_on) if force_state < 0 else (force_state > 0)
	if not want_on:
		helmet_on = false
		return {"ok": true, "helmet_on": false}
	if on_tour or is_indoor or is_swimming:
		return {"ok": false, "reason": "must_be_main_island_land"}
	var eval_ok: bool = island_eval != null and bool(island_eval.get("island_designer_unlocked"))
	var app_ok: bool = onboarding == null or not onboarding.has_method("is_app_unlocked") or bool(onboarding.call("is_app_unlocked", "designer"))
	designer_unlocked_cached = eval_ok and app_ok
	if not designer_unlocked_cached:
		if allow_voxel_day1 or active_mode == "voxel":
			active_mode = "voxel"
			helmet_on = true
			return {"ok": true, "helmet_on": true, "voxel_only": true}
		if not eval_ok:
			return {"ok": false, "reason": "designer_locked"}
		return {"ok": false, "reason": "designer_app_locked"}
	helmet_on = true
	return {"ok": true, "helmet_on": true}


func force_helmet_off() -> void:
	helmet_on = false


static func compute_dirty_acres_with_halo(cx: int, cz: int) -> Array[Vector2i]:
	var seen: Dictionary = {}
	var out: Array[Vector2i] = []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var nx := clampi(cx + dx, 0, IsleTileMapScript.WIDTH - 1)
			var nz := clampi(cz + dz, 0, IsleTileMapScript.HEIGHT - 1)
			var ac := IsleTileMapScript.cell_to_acre(nx, nz)
			if not seen.has(ac):
				seen[ac] = true
				out.append(ac)
	return out


static func _is_building_kind(pk: String) -> bool:
	return IsleTileMapScript.is_building_placement_kind(pk) or pk == "construction_site" or IsleBuildingSitesScript.BUILDING_KINDS.has(pk)


static func _get_lock_index(tile_map: IsleTileMapScript) -> Dictionary:
	var map_id := tile_map.get_instance_id()
	var nav_rev := tile_map.nav_revision
	var ter_rev := tile_map.terrain_revision
	var p_sz := tile_map.placements.size()
	var b_sz := tile_map.bridges.size()
	var r_sz := tile_map.ramps.size()
	if not _lock_cache.is_empty() \
		and int(_lock_cache.get("map_id", -1)) == map_id \
		and int(_lock_cache.get("nav_rev", -1)) == nav_rev \
		and int(_lock_cache.get("terrain_rev", -1)) == ter_rev \
		and int(_lock_cache.get("p_sz", -1)) == p_sz \
		and int(_lock_cache.get("b_sz", -1)) == b_sz \
		and int(_lock_cache.get("r_sz", -1)) == r_sz:
		return _lock_cache

	var b_foot: Dictionary = {}
	var b_porch: Dictionary = {}
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var p := pv as Dictionary
		if not _is_building_kind(String(p.get("kind", ""))):
			continue
		var bx := int(p.get("cx", 0))
		var bz := int(p.get("cz", 0))
		var bw := maxi(1, int(p.get("w", 1)))
		var bh := maxi(1, int(p.get("h", 1)))
		for dz in range(bh + 2):
			var tz := bz + dz
			if tz < 0 or tz >= IsleTileMapScript.HEIGHT:
				continue
			for dx in range(bw):
				var tx := bx + dx
				if tx < 0 or tx >= IsleTileMapScript.WIDTH:
					continue
				var ci := IsleTileMapScript.idx(tx, tz)
				b_porch[ci] = true
				if dz < bh:
					b_foot[ci] = true

	var bridge_abut: Dictionary = {}
	for b_v in tile_map.bridges.values():
		if not (b_v is Dictionary):
			continue
		var bd := b_v as Dictionary
		var bx := int(bd.get("cx", 0))
		var bz := int(bd.get("cz", 0))
		var span := clampi(int(bd.get("span", 3)), 2, 5)
		var dir := String(bd.get("dir", "east"))
		if dir == "east" or dir == "west":
			for tz in [bz, bz + 1]:
				for tx in [bx - 1, bx + span]:
					if tile_map.in_bounds(tx, tz):
						bridge_abut[IsleTileMapScript.idx(tx, tz)] = true
		else:
			for tx in [bx, bx + 1]:
				for tz in [bz - 1, bz + span]:
					if tile_map.in_bounds(tx, tz):
						bridge_abut[IsleTileMapScript.idx(tx, tz)] = true

	var ramp_appr: Dictionary = {}
	for rk in tile_map.ramps.keys():
		var parts := String(rk).split(",")
		if parts.size() != 2:
			continue
		var rx := int(parts[0])
		var rz := int(parts[1])
		var rd: Dictionary = tile_map.ramps[rk] as Dictionary
		var d := String(rd.get("dir", "north"))
		var dv := Vector2i(0, -1)
		match d:
			"south": dv = Vector2i(0, 1)
			"east": dv = Vector2i(1, 0)
			"west": dv = Vector2i(-1, 0)
			_: dv = Vector2i(0, -1)
		for ap_c in [Vector2i(rx + dv.x, rz + dv.y), Vector2i(rx - dv.x, rz - dv.y)]:
			if tile_map.in_bounds(ap_c.x, ap_c.y):
				ramp_appr[IsleTileMapScript.idx(ap_c.x, ap_c.y)] = true

	var landmark_lock: Dictionary = {}
	for key in ["pier_tile", "lake_jetty_tile", "secret_beach_tile"]:
		var value: Variant = tile_map.landmarks.get(key)
		if value == null:
			continue
		var root := Vector2i(value[0], value[1])
		if key == "secret_beach_tile":
			for z in range(root.y + 2):
				for x in range(root.x - 1, root.x + 2):
					landmark_lock[IsleTileMapScript.idx(x, z)] = true
			continue
		var lake: bool = key == "lake_jetty_tile"
		var dir := Vector2i.DOWN if lake else (Vector2i.LEFT if tile_map.landmarks.get("pier_side") == "west" else Vector2i.RIGHT)
		var bank := root - dir
		landmark_lock[IsleTileMapScript.idx(bank.x, bank.y)] = true
		for i in range(3 if lake else 5):
			var c := root + dir * i
			for z in range(c.y - 1, c.y + 2):
				for x in range(c.x - 1, c.x + 2):
					if tile_map.in_bounds(x, z) and tile_map.is_water_cell(x, z):
						landmark_lock[IsleTileMapScript.idx(x, z)] = true

	_lock_cache = {
		"map_id": map_id,
		"nav_rev": nav_rev,
		"terrain_rev": ter_rev,
		"p_sz": p_sz,
		"b_sz": b_sz,
		"r_sz": r_sz,
		"b_foot": b_foot,
		"b_porch": b_porch,
		"bridge_abut": bridge_abut,
		"ramp_appr": ramp_appr,
		"landmark_lock": landmark_lock,
	}
	return _lock_cache


static func _is_bridge_or_abutment(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if tile_map.is_bridge_cell(cx, cz):
		return true
	var idx_d := _get_lock_index(tile_map)
	return (idx_d["bridge_abut"] as Dictionary).has(IsleTileMapScript.idx(cx, cz))


static func _is_ramp_or_approach(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if not tile_map.get_ramp_at(cx, cz).is_empty():
		return true
	var idx_d := _get_lock_index(tile_map)
	return (idx_d["ramp_appr"] as Dictionary).has(IsleTileMapScript.idx(cx, cz))


static func can_terraform_cell(
	op: String, # "path" | "water" | "cliff_up" | "cliff_down" | "chamfer"
	cx: int,
	cz: int,
	tile_map: IsleTileMapScript,
	actor_cell: Vector2i = Vector2i(-999, -999),
	npc_cells: Array[Vector2i] = []
) -> Dictionary:
	## Pure, side-effect-free 10-category safety guard for ALL terraforming operations!
	if tile_map == null:
		return {"ok": false, "reason": "missing_map"}
	# Guard 1: Mystery Island write_fence & map border
	if tile_map.write_fence:
		return {"ok": false, "reason": "write_fenced"}
	if tile_map.is_boundary_ridge(cx, cz) or cx < BORDER_MARGIN or cx >= IsleTileMapScript.WIDTH - BORDER_MARGIN or cz < BORDER_MARGIN or cz >= IsleTileMapScript.HEIGHT - BORDER_MARGIN:
		return {"ok": false, "reason": "map_border_locked"}

	var g := tile_map.get_ground(cx, cz)
	if tile_map.in_airport_channel(cx, cz):
		return {"ok": false, "reason": "landmark_protected"}

	# Guard 3: Plaza & 1-tile apron (paths may be laid flush against the plaza border, never over plaza tiles)
	var po := tile_map.get_plaza_origin()
	var plaza_rect := Rect2i(po, Vector2i(6, 5)).grow(0 if op == "path" else 1)
	if g == IsleTileMapScript.Ground.PLAZA or plaza_rect.has_point(Vector2i(cx, cz)):
		return {"ok": false, "reason": "plaza_protected"}

	var ci := IsleTileMapScript.idx(cx, cz)
	var locks := _get_lock_index(tile_map)

	# Guard 4: Airport dock, gatehouse, pier & secret beach (paths may reach adjacent grass cells, never overwrite dock itself)
	if g == IsleTileMapScript.Ground.AIRPORT_DOCK or tile_map.is_gatehouse_cell(cx, cz):
		return {"ok": false, "reason": "landmark_protected"}
	if (locks["landmark_lock"] as Dictionary).has(ci):
		return {"ok": false, "reason": "landmark_protected"}

	# Guard 6: Bridges & 1-tile abutments (paths may connect onto grass abutments right up to the bridge deck)
	if tile_map.is_bridge_cell(cx, cz) or (op != "path" and (locks["bridge_abut"] as Dictionary).has(ci)):
		return {"ok": false, "reason": "bridge_abutment_locked"}

	# Guard 7: Ramps/inclines & top/bottom approach tiles (paths may connect onto grass approach tiles)
	if not tile_map.get_ramp_at(cx, cz).is_empty() or (op != "path" and (locks["ramp_appr"] as Dictionary).has(ci)):
		return {"ok": false, "reason": "incline_access_locked"}

	# Guard 8: All building footprints + 2-tile south porch aprons (O(1) cached lookup!)
	if op == "path":
		if (locks["b_foot"] as Dictionary).has(ci):
			return {"ok": false, "reason": "building_footprint_locked"}
	elif (locks["b_porch"] as Dictionary).has(ci):
		return {"ok": false, "reason": "building_footprint_locked"}

	# Guard 9: Non-empty placement or 1m voxel masonry blocks on cell
	var ex := tile_map.get_any_placement_at(cx, cz)
	if not ex.is_empty():
		return {"ok": false, "reason": "occupied_by_placement"}
	if op != "path" and IsleVoxelBlocksScript.has_any_in_big_cell(tile_map, cx, cz):
		return {"ok": false, "reason": "has_voxel_blocks"}

	var target_c := Vector2i(cx, cz)
	if target_c == actor_cell or npc_cells.has(target_c):
		return {"ok": false, "reason": "actor_standing_on_cell"}

	return {"ok": true}


func apply_path_at(
	cx: int,
	cz: int,
	path_kind: int,
	tile_map: IsleTileMapScript,
	actor_cell: Vector2i = Vector2i(-999, -999),
	npc_cells: Array[Vector2i] = [],
	designs: Variant = null,
	design_slot: int = 0
) -> Dictionary:
	if not helmet_on:
		return {"ok": false, "reason": "helmet_off"}
	if path_kind < 0 or path_kind > 8:
		return {"ok": false, "reason": "invalid_path_kind"}
	if path_kind > 0:
		var req_p := String(PATH_KIND_TO_PERMIT.get(path_kind, ""))
		if req_p.is_empty() or not has_permit(req_p):
			return {"ok": false, "reason": "permit_required", "permit_id": req_p}
	var gchk := can_terraform_cell("path", cx, cz, tile_map, actor_cell, npc_cells)
	if not bool(gchk.get("ok", false)):
		return gchk
	var beach := tile_map.get_ground(cx, cz) == G.BEACH
	if tile_map.get_ground(cx, cz) != G.GRASS and not (beach and path_kind in [0, 8]):
		return {"ok": false, "reason": "must_be_grass"}
	if path_kind == IsleTileMapScript.PathKind.CUSTOM:
		if designs == null or not designs.has_method("apply_to_ground"):
			return {"ok": false, "reason": "missing_designs"}
		var slots_arr: Array = designs.get("slots") as Array
		if design_slot < 0 or design_slot >= slots_arr.size():
			return {"ok": false, "reason": "invalid_design_slot"}
		var did := String((slots_arr[design_slot] as Dictionary).get("id", ""))
		var prev_pk := tile_map.get_path(cx, cz)
		tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.NONE)
		var pr: Dictionary = designs.call("apply_to_ground", tile_map, cx, cz, did) as Dictionary
		if not bool(pr.get("ok", false)):
			tile_map.set_path(cx, cz, prev_pk)
			return pr
	else:
		if designs != null and designs.has_method("erase_from_ground"):
			designs.call("erase_from_ground", cx, cz)
	tile_map.set_path(cx, cz, 0 if beach else path_kind)
	edits_count += 1
	return {"ok": true, "op": "path", "path_kind": path_kind, "cell": Vector2i(cx, cz), "dirty_acres": compute_dirty_acres_with_halo(cx, cz)}


func apply_water_at(cx: int, cz: int, tile_map: IsleTileMapScript, actor_cell := Vector2i(-999, -999),
		npc_cells: Array[Vector2i] = [], designs: Variant = null, op: String = "water", shore: int = -1) -> Dictionary:
	if not helmet_on:
		return {"ok": false, "reason": "helmet_off"}
	if not has_permit("permit_waterscaping"):
		return {"ok": false, "reason": "permit_required", "permit_id": "permit_waterscaping"}
	var guard := can_terraform_cell(op, cx, cz, tile_map, actor_cell, npc_cells)
	if not guard.ok:
		return guard
	var g := tile_map.get_ground(cx, cz)
	var lv := tile_map.get_height(cx, cz)
	if op == "water":
		op = "carve_freshwater" if g == G.GRASS else "reclaim_grass"
	var dest := G.GRASS
	match op:
		"carve_freshwater":
			if g != G.GRASS or lv not in [1, 2, 3]:
				return {"ok": false, "reason": "must_be_grass"}
			var carved := _carve_freshwater(cx, cz, tile_map, designs)
			if carved.ok:
				tile_map.landmarks.river_mouths = _island_gen_script()._detect_river_mouths(tile_map, [])
			return carved
		"reclaim_grass":
			if not ((g in [G.SEA, G.BEACH, G.ROCK_SHORE] and lv == 0) or (tile_map.is_freshwater_cell(cx, cz) and lv >= 1 and lv <= 3)):
				return {"ok": false, "reason": "cannot_reclaim"}
			lv = maxi(1, lv)
		"reclaim_shore", "carve_sea":
			var carve := op == "carve_sea"
			if not ((g == G.GRASS and lv == 1) or (lv == 0 and (g in [G.BEACH, G.ROCK_SHORE] if carve else g == G.SEA))):
				return {"ok": false, "reason": "invalid_shore"}
			var connected := not carve and g == G.SEA
			for d in DIRS_4:
				var x := cx + d.x
				var z := cz + d.y
				var ng := tile_map.get_ground(x, z)
				if tile_map.get_height(x, z) >= 2:
					return {"ok": false, "reason": "cliff_drop_too_steep"}
				if carve and tile_map.is_freshwater_cell(x, z) and tile_map.get_height(x, z) == lv:
					return {"ok": false, "reason": "water_retaining_wall"}
				if ng == G.SEA or (not carve and ng in [G.BEACH, G.ROCK_SHORE]):
					connected = true
			if not connected:
				return {"ok": false, "reason": "needs_coast"}
			dest = G.SEA if carve else (shore if shore in [G.BEACH, G.ROCK_SHORE] else (G.ROCK_SHORE if tile_map.is_lake() else G.BEACH))
			lv = 0
		_:
			return {"ok": false, "reason": "invalid_water_op"}
	if designs != null:
		designs.erase_from_ground(cx, cz)
	tile_map.set_ground(cx, cz, dest)
	tile_map.set_height(cx, cz, lv)
	tile_map.set_path(cx, cz, 0)
	tile_map.set_chamfer(cx, cz, 255)
	edits_count += 1
	var acres := compute_dirty_acres_with_halo(cx, cz)
	refresh_water(tile_map, [Vector2i(cx, cz)], acres)
	return {"ok": true, "op": op, "cell": Vector2i(cx, cz), "new_ground": dest, "dirty_acres": acres}


static func refresh_water(tm: IsleTileMapScript, cells: Array, acres: Array) -> void:
	var visited := {}
	for c: Vector2i in cells:
		for d: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			for ac in reclassify_freshwater_component(tm, c.x + d.x, c.y + d.y, visited):
				if not acres.has(ac):
					acres.append(ac)
	tm.landmarks.river_mouths = _island_gen_script()._detect_river_mouths(tm, [])


func _carve_freshwater(cx: int, cz: int, tile_map: IsleTileMapScript, designs: Variant) -> Dictionary:
	var lv := tile_map.get_height(cx, cz)
	var dirty_set := {}
	for ac in compute_dirty_acres_with_halo(cx, cz):
		dirty_set[ac] = true

	# Check whether carving on a cliff edge (lv >= 2) creates a cliff waterfall (strictly blocking lv - nh >= 2 sheer drops!)
	var is_wf_edge := false
	if lv >= 2:
		var eff_cm := tile_map.get_effective_chamfer_mask(cx, cz)
		var lower_drop_cnt := 0
		for d4 in DIRS_4:
			var nx := cx + d4.x
			var nz := cz + d4.y
			if tile_map.in_bounds(nx, nz):
				var nh := tile_map.get_height(nx, nz)
				if nh < lv:
					if lv - nh >= 2:
						return {"ok": false, "reason": "cliff_drop_too_steep"}
					var ng := tile_map.get_ground(nx, nz)
					if ng in [IsleTileMapScript.Ground.GRASS, IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.POND, IsleTileMapScript.Ground.WATERFALL]:
						lower_drop_cnt += 1
		if lower_drop_cnt >= 1:
			if eff_cm != 0:
				return {"ok": false, "reason": "chamfered_cliff_cannot_waterfall"}
			is_wf_edge = true

	if designs != null and designs.has_method("erase_from_ground"):
		designs.call("erase_from_ground", cx, cz)
	tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.NONE)
	tile_map.set_chamfer(cx, cz, 0 if is_wf_edge else 255)
	tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.WATERFALL if is_wf_edge else IsleTileMapScript.Ground.RIVER)
	# Always reclassify connected freshwater component (even when carving a waterfall -> upgrades adjacent ponds to RIVER!)
	var re_ac2 := reclassify_freshwater_component(tile_map, cx, cz)
	for rac2 in re_ac2:
		dirty_set[rac2] = true
	edits_count += 1
	var out_ac2: Array[Vector2i] = []
	for k2 in dirty_set.keys():
		out_ac2.append(k2 as Vector2i)
	return {"ok": true, "op": "carve_waterfall" if is_wf_edge else "carve_water", "cell": Vector2i(cx, cz), "new_ground": tile_map.get_ground(cx, cz), "dirty_acres": out_ac2}


static func reclassify_freshwater_component(tile_map: IsleTileMapScript, start_x: int, start_z: int, shared_visited: Variant = null) -> Array[Vector2i]:
	## Bounded BFS (map bounded) reclassifying connected freshwater tiles as RIVER vs POND (height-aware across waterfalls!).
	var dirty_acres: Dictionary = {}
	if not tile_map.is_freshwater_cell(start_x, start_z):
		return []
	var start_c := Vector2i(start_x, start_z)
	if shared_visited is Dictionary and (shared_visited as Dictionary).has(start_c):
		return []
	var queue: Array[Vector2i] = [start_c]
	var visited: Dictionary = {start_c: true}
	if shared_visited is Dictionary:
		(shared_visited as Dictionary)[start_c] = true
	var comp: Array[Vector2i] = []
	var has_wf := false
	var touches_mouth := false
	var min_x := start_x; var max_x := start_x
	var min_z := start_z; var max_z := start_z

	var head := 0
	while head < queue.size() and comp.size() < BFS_WATER_LIMIT:
		var cur := queue[head]
		head += 1
		comp.append(cur)
		min_x = mini(min_x, cur.x); max_x = maxi(max_x, cur.x)
		min_z = mini(min_z, cur.y); max_z = maxi(max_z, cur.y)
		var cur_g := tile_map.get_ground(cur.x, cur.y)
		var cur_h := tile_map.get_height(cur.x, cur.y)
		if cur_g == IsleTileMapScript.Ground.WATERFALL:
			has_wf = true
		for d4 in DIRS_4:
			var nxt := cur + d4
			if tile_map.in_bounds(nxt.x, nxt.y) and tile_map.get_ground(nxt.x, nxt.y) == G.SEA:
				touches_mouth = true
			if visited.has(nxt) or not tile_map.in_bounds(nxt.x, nxt.y) or not tile_map.is_freshwater_cell(nxt.x, nxt.y):
				continue
			var nxt_h := tile_map.get_height(nxt.x, nxt.y)
			var nxt_g := tile_map.get_ground(nxt.x, nxt.y)
			if nxt_h != cur_h:
				if absi(nxt_h - cur_h) != 1 or (cur_g != IsleTileMapScript.Ground.WATERFALL and nxt_g != IsleTileMapScript.Ground.WATERFALL):
					continue
			visited[nxt] = true
			if shared_visited is Dictionary:
				(shared_visited as Dictionary)[nxt] = true
			queue.append(nxt)

	var span := maxi(max_x - min_x + 1, max_z - min_z + 1)
	var target_g := IsleTileMapScript.Ground.RIVER if (touches_mouth or has_wf or (comp.size() >= 22 and span >= 7)) else IsleTileMapScript.Ground.POND
	for c in comp:
		if tile_map.get_ground(c.x, c.y) != IsleTileMapScript.Ground.WATERFALL and tile_map.get_ground(c.x, c.y) != target_g:
			tile_map.set_ground(c.x, c.y, target_g)
			dirty_acres[IsleTileMapScript.cell_to_acre(c.x, c.y)] = true
	var out: Array[Vector2i] = []
	for ak in dirty_acres.keys():
		out.append(ak as Vector2i)
	return out


func apply_cliff_at(
	cx: int,
	cz: int,
	raise_cliff: bool,
	tile_map: IsleTileMapScript,
	actor_cell: Vector2i = Vector2i(-999, -999),
	npc_cells: Array[Vector2i] = [],
	designs: Variant = null
) -> Dictionary:
	if not helmet_on:
		return {"ok": false, "reason": "helmet_off"}
	if not has_permit("permit_cliff"):
		return {"ok": false, "reason": "permit_required", "permit_id": "permit_cliff"}
	var op_name := "cliff_up" if raise_cliff else "cliff_down"
	var gchk := can_terraform_cell(op_name, cx, cz, tile_map, actor_cell, npc_cells)
	if not bool(gchk.get("ok", false)):
		return gchk

	var g := tile_map.get_ground(cx, cz)
	var lv := tile_map.get_height(cx, cz)

	if raise_cliff:
		if lv >= MAX_CLIFF_TIER:
			return {"ok": false, "reason": "max_cliff_tier_reached"}
		if g != IsleTileMapScript.Ground.GRASS or lv < 1:
			return {"ok": false, "reason": "must_be_inland_grass"}
		# Block raising adjacent to any cliff waterfall (prevents orphaned/sealed waterfalls!)
		for d4w in DIRS_4:
			var wx := cx + d4w.x
			var wz := cz + d4w.y
			if tile_map.get_height(wx, wz) == 0:
				return {"ok": false, "reason": "cliff_drop_too_steep"}
			if tile_map.in_bounds(wx, wz) and tile_map.get_ground(wx, wz) == IsleTileMapScript.Ground.WATERFALL:
				return {"ok": false, "reason": "adjacent_to_waterfall"}
		# For Tier 3 construction, require ALL 4 orthogonal neighbors height >= 2 (blocks floating 2x2 L3 spires!)
		if lv == 2:
			var sup_cnt := 0
			for d4 in DIRS_4:
				var nx := cx + d4.x
				var nz := cz + d4.y
				if tile_map.in_bounds(nx, nz) and tile_map.get_height(nx, nz) >= 2:
					sup_cnt += 1
			if sup_cnt < 4:
				return {"ok": false, "reason": "tier3_needs_plateau_support"}
		if designs != null and designs.has_method("erase_from_ground"):
			designs.call("erase_from_ground", cx, cz)
		tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.NONE)
		tile_map.set_chamfer(cx, cz, 255)
		tile_map.set_height(cx, cz, lv + 1)
		edits_count += 1
		return {"ok": true, "op": "cliff_up", "cell": Vector2i(cx, cz), "new_height": lv + 1, "dirty_acres": compute_dirty_acres_with_halo(cx, cz)}

	# Demolish cliff (lv -> lv - 1)
	if lv <= 1:
		return {"ok": false, "reason": "already_base_tier"}
	if g != G.GRASS:
		return {"ok": false, "reason": "water_retaining_wall"}
	for d4 in DIRS_4:
		var nx := cx + d4.x
		var nz := cz + d4.y
		if not tile_map.in_bounds(nx, nz):
			continue
		var nh := tile_map.get_height(nx, nz)
		if nh == lv and tile_map.is_water_cell(nx, nz):
			return {"ok": false, "reason": "water_retaining_wall"}
		if nh > lv:
			return {"ok": false, "reason": "upper_cliff_supported"}
	if designs != null and designs.has_method("erase_from_ground"):
		designs.call("erase_from_ground", cx, cz)
	tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.NONE)
	tile_map.set_chamfer(cx, cz, 255)
	tile_map.set_height(cx, cz, lv - 1)
	edits_count += 1
	return {"ok": true, "op": "cliff_down", "cell": Vector2i(cx, cz), "new_height": lv - 1, "dirty_acres": compute_dirty_acres_with_halo(cx, cz)}


func apply_chamfer_toggle_at(
	cx: int,
	cz: int,
	corner_bit: int, # 1=NW, 2=NE, 4=SE, 8=SW (or 0 to auto-pick first eligible convex corner!)
	tile_map: IsleTileMapScript,
	actor_cell: Vector2i = Vector2i(-999, -999),
	npc_cells: Array[Vector2i] = []
) -> Dictionary:
	if not helmet_on:
		return {"ok": false, "reason": "helmet_off"}
	if not (has_permit("permit_cliff") or has_permit("permit_waterscaping")):
		return {"ok": false, "reason": "permit_required", "permit_id": "permit_cliff"}
	var gchk := can_terraform_cell("chamfer", cx, cz, tile_map, actor_cell, npc_cells)
	if not bool(gchk.get("ok", false)):
		return gchk
	if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
		return {"ok": false, "reason": "must_be_grass"}

	var lv := tile_map.get_height(cx, cz)
	var drop_n := tile_map.get_height(cx, cz - 1) < lv or (tile_map.get_height(cx, cz - 1) == lv and tile_map.is_water_cell(cx, cz - 1))
	var drop_s := tile_map.get_height(cx, cz + 1) < lv or (tile_map.get_height(cx, cz + 1) == lv and tile_map.is_water_cell(cx, cz + 1))
	var drop_w := tile_map.get_height(cx - 1, cz) < lv or (tile_map.get_height(cx - 1, cz) == lv and tile_map.is_water_cell(cx - 1, cz))
	var drop_e := tile_map.get_height(cx + 1, cz) < lv or (tile_map.get_height(cx + 1, cz) == lv and tile_map.is_water_cell(cx + 1, cz))

	var eligible_mask := 0
	if drop_n and drop_w: eligible_mask |= 1
	if drop_n and drop_e: eligible_mask |= 2
	if drop_s and drop_e: eligible_mask |= 4
	if drop_s and drop_w: eligible_mask |= 8
	if eligible_mask == 0:
		return {"ok": false, "reason": "not_convex_corner"}

	var bit := corner_bit
	if not (bit in [1, 2, 4, 8]):
		for cb in [4, 8, 2, 1]:
			if (eligible_mask & cb) != 0:
				bit = cb
				break
	if (eligible_mask & bit) == 0:
		return {"ok": false, "reason": "corner_not_exposed"}

	# Materialize auto-chamfer (255) into explicit 0..15 bitmask, then flip the requested corner!
	var cur_raw := tile_map.get_chamfer(cx, cz)
	var cur_mask := (eligible_mask if cur_raw == 255 else (cur_raw & 15))
	var next_mask := (cur_mask ^ bit) & eligible_mask
	tile_map.set_chamfer(cx, cz, next_mask)
	edits_count += 1
	return {"ok": true, "op": "chamfer", "cell": Vector2i(cx, cz), "chamfer_mask": next_mask, "dirty_acres": compute_dirty_acres_with_halo(cx, cz)}


func _read_strict_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if not is_finite(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append("non_integer_%s" % key)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % key)
	return default_val


func validate_state(tile_map: IsleTileMapScript = null) -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if not VALID_MODES.has(active_mode):
		errs.append("invalid_active_mode_%s" % active_mode)
	if selected_path_kind < 0 or selected_path_kind > 8:
		errs.append("invalid_selected_path_kind_%d" % selected_path_kind)
	if selected_design_slot < 0 or selected_design_slot >= 50:
		errs.append("invalid_selected_design_slot_%d" % selected_design_slot)
	if edits_count < 0:
		errs.append("negative_edits_count")
	var seen_p: Dictionary = {}
	for pid in unlocked_permits:
		if not VALID_PERMIT_IDS.has(pid):
			errs.append("unknown_permit_%s" % pid)
		elif seen_p.has(pid):
			errs.append("duplicate_permit_%s" % pid)
		seen_p[pid] = true
	if tile_map != null:
		for i in range(tile_map.height_arr.size()):
			var h := int(tile_map.height_arr[i])
			if h > MAX_CLIFF_TIER:
				errs.append("illegal_tier4_cell_%d" % i)
				break
	return errs


func to_dict() -> Dictionary:
	return {
		"helmet_on": helmet_on,
		"unlocked_permits": unlocked_permits.duplicate(),
		"active_mode": active_mode,
		"selected_path_kind": selected_path_kind,
		"selected_design_slot": selected_design_slot,
		"edits_count": edits_count,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	helmet_on = bool(d.get("helmet_on", false))
	active_mode = String(d.get("active_mode", "path"))
	selected_path_kind = _read_strict_int(d, "selected_path_kind", IsleTileMapScript.PathKind.STONE)
	selected_design_slot = _read_strict_int(d, "selected_design_slot", 0)
	edits_count = _read_strict_int(d, "edits_count", 0)
	var up_v: Variant = d.get("unlocked_permits", [])
	if up_v is Array:
		for pv in (up_v as Array):
			unlocked_permits.append(String(pv))
	else:
		_import_errors.append("invalid_unlocked_permits_type")
