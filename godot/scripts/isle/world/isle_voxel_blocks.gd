extends Node3D
class_name IsleVoxelBlocks
## Minecraft-style 1-meter fine-grid freehand voxel masonry engine for MaiValley.
## Subdivides the 112x96 (2.0m) island grid into 224x192x12 (1.0m) voxels stored sparsely per
## 16x16 big-cell Acre inside `tile_map.landmarks["voxel_blocks_v1"]` (zero new IsleSave modules!).
## Supports 8 palette-ramped base materials (direct base-material cost + 100% refund), 6 architectural
## 1m shapes with 4-way rotation, coplanar face culling, wall-to-building flush snap, 3m headroom A*
## pass-through, clustered warm lantern lighting, and live 3D translucent placement/removal preview.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const ValleyPhysicsContractScript = preload("res://scripts/valley_physics_contract.gd")

const GRID_W: int = IsleTileMapScript.WIDTH * 2   # 224
const GRID_H: int = IsleTileMapScript.HEIGHT * 2  # 192
const MAX_VY: int = 12                            # 0..11 (12.0m tall)
const CHUNK_VOXELS: int = IsleTileMapScript.ACRE_SIZE * 2 # 32x32x12 per Acre
const VOXEL_SIZE_M: float = 1.0
const MAX_ISLAND_VOXEL_BLOCKS: int = 24576
const LANDMARK_KEY: String = "voxel_blocks_v1"
const META_KEY: String = "_meta"
const STAMPS_LANDMARK_KEY: String = "voxel_stamps_v1"
const MAX_STAMP_SLOTS: int = 3
const MAX_STAMP_DIM: int = 6
const MAX_STAMP_BLOCKS: int = 216
const BORDER_MARGIN_CELLS: int = 4

const SHAPE_FULL: int = 0
const SHAPE_SLAB: int = 1
const SHAPE_STAIR: int = 2
const SHAPE_BEAM: int = 3
const SHAPE_LATTICE: int = 4
const SHAPE_ARCH: int = 5
const SHAPE_DOOR: int = 6
const SHAPE_BENCH: int = 7
const SHAPE_SPOUT: int = 8
const SHAPE_PLAQUE: int = 9
const SHAPE_COUNT: int = 10

const MAT_BLUESTONE: int = 1
const MAT_WARMSTONE: int = 2
const MAT_PLASTER: int = 3
const MAT_BRICK: int = 4
const MAT_RED_TILE: int = 5
const MAT_SLATE_TILE: int = 6
const MAT_OAK: int = 7
const MAT_LAMP: int = 8
const MAT_GLASS: int = 9
const MAT_COUNT: int = 9

## 9 base materials mapped strictly to existing ValleyCatalog toon_palette.gdshader ramps (zero #000000!).
const MATERIALS: Array[Dictionary] = [
	{"id": 1, "name": "青石", "short": "青石", "ramp": "stone_field", "trim": "stone_slate", "item_id": "stone", "qty": 1, "c1": "#8E9398", "c2": "#6F7880", "roof_tile": false, "plinth": false, "emissive": false, "glass": false},
	{"id": 2, "name": "暖石", "short": "暖石", "ramp": "stone_warm", "trim": "stone_field", "item_id": "stone", "qty": 1, "c1": "#CBBCA4", "c2": "#A89880", "roof_tile": false, "plinth": false, "emissive": false, "glass": false},
	{"id": 3, "name": "白灰墙", "short": "白墙", "ramp": "wall_cream", "trim": "stone_field", "item_id": "clay", "qty": 1, "c1": "#EFE4CE", "c2": "#D8C9AF", "roof_tile": false, "plinth": true, "emissive": false, "glass": false},
	{"id": 4, "name": "红窑砖", "short": "红砖", "ramp": "terracotta_pot", "trim": "stone_warm", "item_id": "clay", "qty": 1, "c1": "#B8644C", "c2": "#984E3A", "roof_tile": false, "plinth": false, "emissive": false, "glass": false},
	{"id": 5, "name": "红陶瓦", "short": "红瓦", "ramp": "roof_terracotta", "trim": "wood_dark", "item_id": "clay", "qty": 1, "c1": "#C66444", "c2": "#9F4C32", "roof_tile": true, "plinth": false, "emissive": false, "glass": false},
	{"id": 6, "name": "青石瓦", "short": "青瓦", "ramp": "roof_slate_blue", "trim": "stone_slate", "item_id": "stone", "qty": 1, "c1": "#586E82", "c2": "#425568", "roof_tile": true, "plinth": false, "emissive": false, "glass": false},
	{"id": 7, "name": "暖橡木", "short": "橡木", "ramp": "wood_oak", "trim": "wood_dark", "item_id": "wood_normal", "qty": 1, "c1": "#BA8852", "c2": "#8E6236", "roof_tile": false, "plinth": false, "emissive": false, "glass": false},
	{"id": 8, "name": "暖光灯", "short": "暖灯", "ramp": "window_night", "trim": "wood_dark", "item_id": "iron_nugget", "qty": 1, "c1": "#FFCF72", "c2": "#6A4B34", "roof_tile": false, "plinth": false, "emissive": true, "glass": false},
	{"id": 9, "name": "清透玻璃", "short": "玻璃", "ramp": "stone_slate", "trim": "wood_dark", "item_id": "stone", "qty": 1, "c1": "#B8E4EA", "c2": "#6EAEC0", "roof_tile": false, "plinth": false, "emissive": false, "glass": true},
]

const SHAPES: Array[Dictionary] = [
	{"id": 0, "short": "整块", "name": "实心整块", "group": "basic"},
	{"id": 1, "short": "半砖", "name": "半砖压顶", "group": "basic"},
	{"id": 2, "short": "坡檐", "name": "阶梯坡檐", "group": "basic"},
	{"id": 3, "short": "梁柱", "name": "立柱横梁", "group": "basic"},
	{"id": 4, "short": "漏窗", "name": "花格漏窗", "group": "basic"},
	{"id": 5, "short": "拱角", "name": "半圆拱角", "group": "basic"},
	{"id": 6, "short": "门扉", "name": "院门门扉", "group": "func"},
	{"id": 7, "short": "石凳", "name": "坐槛石凳", "group": "func"},
	{"id": 8, "short": "水口", "name": "涌泉水口", "group": "func"},
	{"id": 9, "short": "匾额", "name": "像素匾额", "group": "func"},
]

const CARDINAL_DIRS: Array[Vector2i] = [
	Vector2i(0, -1), # 0: North (-Z)
	Vector2i(1, 0),  # 1: East  (+X)
	Vector2i(0, 1),  # 2: South (+Z)
	Vector2i(-1, 0), # 3: West  (-X)
]

const NON_SOLID_SNAP_KINDS: Dictionary = {
	"player_tent": true,
	"villager_tent": true,
	"villager_plot": true,
	"housing_plot": true,
	"construction_site": true,
	"campsite": true,
}

var _tile_map: IsleTileMapScript = null
var _catalog: ValleyCatalog = null
var _homes_ref: Variant = null
var _designs_ref: Variant = null
var _mat_palette: ShaderMaterial = null
var _mat_emissive: ShaderMaterial = null
var _mat_fallback_solid: StandardMaterial3D = null
var _mat_fallback_emissive: StandardMaterial3D = null
var _mat_glass: StandardMaterial3D = null
var _mat_water: StandardMaterial3D = null
var _chunks_root: Node3D = null
var _chunks: Dictionary = {} # "ax,az" -> Node3D
var _chunk_sigs: Dictionary = {} # "ax,az" -> String
var _chunk_upper_groups: Dictionary = {} # "ax,az" -> Node3D (VoxelUpperRoofGroup for O(1) cutaway)
var _chunk_cutaway_state: Dictionary = {} # "ax,az" -> int (bit0=hidden, bit1=ray_passthrough)
var manual_roof_cutaway: bool = false
var _auto_cutaway_chunks: Dictionary = {} # "ax,az" -> true
var _voxel_building_active: bool = false
var _door_entries: Dictionary = {} # "ax,az" -> Array[Dictionary] {node, vpos, world_pos, base_yaw, cur_angle, bolted, rot_q}
var _spout_meshes: Dictionary = {} # "ax,az" -> MeshInstance3D
var _plaque_tex_cache: Dictionary = {} # "did|rev" -> ImageTexture
var _water_time: float = 0.0
var _tracked_hero: Variant = null
var _tracked_npcs_ref: Dictionary = {}
var _door_pts_buf: Array[Vector3] = []
var _last_door_actor_sig: Vector3 = Vector3(INF, INF, INF)
var _last_door_actor_cnt: int = -1
var _doors_animating: bool = false
var _bound_map_id: int = 0
var _bound_reset_epoch: int = -1
var _ghost_node: Node3D = null
var _ghost_sig: String = ""
var _ghost_mat_ok: StandardMaterial3D = null
var _ghost_mat_bad: StandardMaterial3D = null
var _ghost_mat_del: StandardMaterial3D = null
var _night_light_scale: float = 1.0


static func in_bounds(vx: int, vy: int, vz: int) -> bool:
	return vx >= 0 and vx < GRID_W and vz >= 0 and vz < GRID_H and vy >= 0 and vy < MAX_VY


static func in_bounds_v(vpos: Vector3i) -> bool:
	return in_bounds(vpos.x, vpos.y, vpos.z)


static func voxel_to_big_cell(vx: int, vz: int) -> Vector2i:
	return Vector2i(vx >> 1, vz >> 1)


static func voxel_to_acre(vx: int, vz: int) -> Vector2i:
	return Vector2i(
		clampi((vx >> 1) / IsleTileMapScript.ACRE_SIZE, 0, IsleTileMapScript.ACRES_X - 1),
		clampi((vz >> 1) / IsleTileMapScript.ACRE_SIZE, 0, IsleTileMapScript.ACRES_Z - 1)
	)


static func world_to_voxel_xz(wx: float, wz: float) -> Vector2i:
	var vx := int(floor((wx - IsleTileMapScript.ORIGIN_X) / VOXEL_SIZE_M))
	var vz := int(floor((wz - IsleTileMapScript.ORIGIN_Z) / VOXEL_SIZE_M))
	return Vector2i(clampi(vx, 0, GRID_W - 1), clampi(vz, 0, GRID_H - 1))


static func voxel_terrain_datum_y(tile_map: IsleTileMapScript, cx: int, cz: int) -> float:
	## Pure terrain tier datum (NEVER calls world_surface_y!) so Phase 2 walkable voxel decks/bridges
	## can override world_surface_y with zero recursion or double-offset!
	if tile_map == null:
		return 0.0
	var ccx := clampi(cx, 0, IsleTileMapScript.WIDTH - 1)
	var ccz := clampi(cz, 0, IsleTileMapScript.HEIGHT - 1)
	return IsleTileMapScript.tier_y(tile_map.get_height(ccx, ccz))


static func voxel_base_y(tile_map: IsleTileMapScript, vx: int, vz: int) -> float:
	if tile_map == null:
		return 0.0
	return voxel_terrain_datum_y(tile_map, vx >> 1, vz >> 1)


static func voxel_world_center(tile_map: IsleTileMapScript, vx: int, vy: int, vz: int) -> Vector3:
	var wx := IsleTileMapScript.ORIGIN_X + (float(vx) + 0.5) * VOXEL_SIZE_M
	var wz := IsleTileMapScript.ORIGIN_Z + (float(vz) + 0.5) * VOXEL_SIZE_M
	if tile_map != null:
		var bc := voxel_to_big_cell(vx, vz)
		if tile_map.has_rooftop_surface(bc.x, bc.y):
			var rs := tile_map.get_rooftop_surface(bc.x, bc.y)
			var rt_vy := 5 if int(rs.get("floors", 1)) == 1 else 9
			if vy >= rt_vy:
				return Vector3(wx, float(rs.get("top_y", 4.88)) + float(vy - rt_vy) + 0.5, wz)
	var wy := voxel_base_y(tile_map, vx, vz) + float(vy) + 0.5
	return Vector3(wx, wy, wz)


static func _is_open_below_voxel(tile_map: IsleTileMapScript, vx: int, vy: int, vz: int) -> bool:
	if not in_bounds(vx, vy, vz):
		return false
	var p := get_block(tile_map, vx, vy, vz)
	if p <= 0:
		return true
	var sh := (p >> 5) & 0x0F
	return sh == SHAPE_DOOR or sh == SHAPE_BENCH


static func _is_roof_or_ceiling_core(tile_map: IsleTileMapScript, vpos: Vector3i, base_vy: int) -> bool:
	if not in_bounds_v(vpos) or vpos.y < base_vy + 2:
		return false
	var bc := voxel_to_big_cell(vpos.x, vpos.z)
	if tile_map.has_voxel_surface(bc.x, bc.y):
		var vs := tile_map.get_voxel_surface(bc.x, bc.y)
		if vpos.y <= int(vs.get("top_vy", -1)):
			return false
	var packed := get_block(tile_map, vpos.x, vpos.y, vpos.z)
	if packed <= 0:
		return false
	var mat_id := packed & 0x1F
	var shape_id := (packed >> 5) & 0x0F
	# Roof-tile materials (red ceramic & slate tile) at vy >= base_vy + 2 always lift with roof cutaway.
	if mat_id == MAT_RED_TILE or mat_id == MAT_SLATE_TILE:
		return true
	var open_below := false
	var max_dy := mini(3, vpos.y - base_vy)
	for dy in range(1, max_dy + 1):
		if _is_open_below_voxel(tile_map, vpos.x, vpos.y - dy, vpos.z):
			open_below = true
			break
	if not open_below:
		return false
	if vpos.y >= base_vy + 3:
		return true
	# At vy == base_vy + 2: slabs, beams, arches & conservatory glass spanning air are pavilion/archway roofs.
	if shape_id in [SHAPE_SLAB, SHAPE_BEAM, SHAPE_ARCH] or mat_id == MAT_GLASS:
		return true
	if shape_id == SHAPE_FULL:
		var above_p := get_block(tile_map, vpos.x, vpos.y + 1, vpos.z) if vpos.y + 1 < MAX_VY else 0
		var above_non_roof_wall := above_p > 0 and ((above_p >> 5) & 0x0F) == SHAPE_FULL and not ((above_p & 0x1F) in [MAT_RED_TILE, MAT_SLATE_TILE])
		if above_non_roof_wall:
			return false
		for dir_v in CARDINAL_DIRS:
			var nx := vpos.x + dir_v.x
			var nz := vpos.z + dir_v.y
			if in_bounds(nx, vpos.y, nz) and get_block(tile_map, nx, vpos.y, nz) > 0 and _is_open_below_voxel(tile_map, nx, vpos.y - 1, nz):
				return true
	return false


static func is_upper_cutaway_voxel(tile_map: IsleTileMapScript, vpos: Vector3i) -> bool:
	## Identifies ceiling/roof voxel blocks eligible for O(1) Roof Cutaway (never cuts away walkable stairs/decks,
	## isolated uncovered pillars, or garden walls; lifts vy>=2 roof tiles & spanning pavilion/archway roofs).
	if tile_map == null or not in_bounds_v(vpos):
		return false
	var bc := voxel_to_big_cell(vpos.x, vpos.z)
	var base_vy := 0
	if tile_map.has_rooftop_surface(bc.x, bc.y):
		var rs := tile_map.get_rooftop_surface(bc.x, bc.y)
		base_vy = 5 if int(rs.get("floors", 1)) == 1 else 9
	if vpos.y < base_vy + 2:
		return false
	if tile_map.has_voxel_surface(bc.x, bc.y):
		var vs := tile_map.get_voxel_surface(bc.x, bc.y)
		if vpos.y <= int(vs.get("top_vy", -1)):
			return false
	if get_block(tile_map, vpos.x, vpos.y, vpos.z) <= 0:
		return false
	if _is_roof_or_ceiling_core(tile_map, vpos, base_vy):
		return true
	# Roof/ceiling perimeter blocks resting atop walls or corner posts join cutaway ONLY when horizontally
	# adjacent to a roof/ceiling core at the same vy (radius 1 at vy==base_vy+2, radius 2 at vy>=base_vy+3).
	var rad := 1 if vpos.y == base_vy + 2 else 2
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			if dx == 0 and dz == 0:
				continue
			if absi(dx) + absi(dz) > rad + 1:
				continue
			if _is_roof_or_ceiling_core(tile_map, Vector3i(vpos.x + dx, vpos.y, vpos.z + dz), base_vy):
				return true
	return false


static func pack_block(mat_id: int, shape_id: int, rot_q: int) -> int:
	var m := clampi(mat_id, 1, MAT_COUNT)
	var s := clampi(shape_id, 0, SHAPE_COUNT - 1)
	var r := rot_q & 3
	return (m & 0x1F) | ((s & 0x0F) << 5) | ((r & 0x03) << 9)


static func unpack_block(packed: int) -> Dictionary:
	if packed <= 0:
		return {"mat_id": 0, "shape_id": 0, "rot_q": 0}
	return {
		"mat_id": packed & 0x1F,
		"shape_id": (packed >> 5) & 0x0F,
		"rot_q": (packed >> 9) & 0x03,
	}


static func get_material_info(mat_id: int) -> Dictionary:
	var idx := clampi(mat_id, 1, MAT_COUNT) - 1
	return MATERIALS[idx]


static func get_shape_info(shape_id: int) -> Dictionary:
	var idx := clampi(shape_id, 0, SHAPE_COUNT - 1)
	return SHAPES[idx]


static func material_cost(mat_id: int) -> Dictionary:
	var info := get_material_info(mat_id)
	var item_id := String(info.get("item_id", "stone"))
	var qty := maxi(1, int(info.get("qty", 1)))
	return {item_id: qty}


static func _chunk_key(ax: int, az: int) -> String:
	return "%d,%d" % [ax, az]


static func _local_key(vx: int, vy: int, vz: int) -> String:
	return "%d,%d,%d" % [vx % CHUNK_VOXELS, vy, vz % CHUNK_VOXELS]


static func _get_store_readonly(tile_map: IsleTileMapScript) -> Dictionary:
	if tile_map == null:
		return {}
	var raw: Variant = tile_map.landmarks.get(LANDMARK_KEY, null)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


static func _ensure_store(tile_map: IsleTileMapScript) -> Dictionary:
	var raw: Variant = tile_map.landmarks.get(LANDMARK_KEY, null)
	if raw is Dictionary:
		return raw as Dictionary
	var d: Dictionary = {}
	tile_map.landmarks[LANDMARK_KEY] = d
	return d


static func get_block(tile_map: IsleTileMapScript, vx: int, vy: int, vz: int) -> int:
	if tile_map == null or not in_bounds(vx, vy, vz):
		return 0
	var store := _get_store_readonly(tile_map)
	if store.is_empty():
		return 0
	var ac := voxel_to_acre(vx, vz)
	var ck := _chunk_key(ac.x, ac.y)
	var ch_v: Variant = store.get(ck, null)
	if not (ch_v is Dictionary):
		return 0
	return int((ch_v as Dictionary).get(_local_key(vx, vy, vz), 0))


static func get_block_v(tile_map: IsleTileMapScript, vpos: Vector3i) -> int:
	return get_block(tile_map, vpos.x, vpos.y, vpos.z)


static func count_blocks(tile_map: IsleTileMapScript) -> int:
	var store := _get_store_readonly(tile_map)
	var total := 0
	for ck_v in store.keys():
		if String(ck_v) == META_KEY:
			continue
		var ch_v: Variant = store[ck_v]
		if ch_v is Dictionary:
			total += (ch_v as Dictionary).size()
	return total


static func _meta_key(vpos: Vector3i) -> String:
	return "%d,%d,%d" % [vpos.x, vpos.y, vpos.z]


static func get_block_meta(tile_map: IsleTileMapScript, vpos: Vector3i) -> Dictionary:
	if tile_map == null or not in_bounds_v(vpos):
		return {}
	var store := _get_store_readonly(tile_map)
	var mv: Variant = store.get(META_KEY, null)
	if not (mv is Dictionary):
		return {}
	var rec: Variant = (mv as Dictionary).get(_meta_key(vpos), null)
	return (rec as Dictionary).duplicate(true) if (rec is Dictionary) else {}


static func set_block_meta(tile_map: IsleTileMapScript, vpos: Vector3i, meta_d: Dictionary) -> Dictionary:
	if tile_map == null or not in_bounds_v(vpos):
		return {"ok": false, "reason": "out_of_bounds"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "write_fenced"}
	if get_block_v(tile_map, vpos) <= 0:
		return {"ok": false, "reason": "empty_voxel"}
	var clean: Dictionary = {}
	if meta_d.has("bolted"):
		clean["bolted"] = bool(meta_d["bolted"])
	if meta_d.has("design_id"):
		var did := String(meta_d["design_id"]).strip_edges()
		if not did.is_empty() and did.length() <= 64:
			clean["design_id"] = did
	var mk := _meta_key(vpos)
	var store := _ensure_store(tile_map)
	if clean.is_empty():
		if store.has(META_KEY) and store[META_KEY] is Dictionary:
			(store[META_KEY] as Dictionary).erase(mk)
			if (store[META_KEY] as Dictionary).is_empty():
				store.erase(META_KEY)
	else:
		if not store.has(META_KEY) or not (store[META_KEY] is Dictionary):
			store[META_KEY] = {}
		(store[META_KEY] as Dictionary)[mk] = clean
	var bc := voxel_to_big_cell(vpos.x, vpos.z)
	sync_nav_block_for_big_cell(tile_map, bc.x, bc.y)
	return {"ok": true, "meta": clean, "dirty_acres": dirty_acres_for_voxel(vpos.x, vpos.z)}


static func is_door_bolted(tile_map: IsleTileMapScript, vpos: Vector3i) -> bool:
	return bool(get_block_meta(tile_map, vpos).get("bolted", false))


static func toggle_door_bolt(tile_map: IsleTileMapScript, vpos: Vector3i) -> Dictionary:
	var pk := get_block_v(tile_map, vpos)
	if pk <= 0 or ((pk >> 5) & 0x0F) != SHAPE_DOOR:
		return {"ok": false, "reason": "not_door"}
	var next_b := not is_door_bolted(tile_map, vpos)
	var md := get_block_meta(tile_map, vpos)
	if next_b:
		md["bolted"] = true
	else:
		md.erase("bolted")
	var res := set_block_meta(tile_map, vpos, md)
	res["bolted"] = next_b
	return res


static func get_plaque_design_id(tile_map: IsleTileMapScript, vpos: Vector3i) -> String:
	var did := String(get_block_meta(tile_map, vpos).get("design_id", "")).strip_edges()
	return did if not did.is_empty() else "des_preset_0"


static func set_plaque_design_id(tile_map: IsleTileMapScript, vpos: Vector3i, design_id: String) -> Dictionary:
	var pk := get_block_v(tile_map, vpos)
	if pk <= 0 or ((pk >> 5) & 0x0F) != SHAPE_PLAQUE:
		return {"ok": false, "reason": "not_plaque"}
	var did := design_id.strip_edges()
	if did.is_empty():
		did = "des_preset_0"
	var md := get_block_meta(tile_map, vpos)
	md["design_id"] = did
	var res := set_block_meta(tile_map, vpos, md)
	res["design_id"] = did
	return res


static func on_design_deleted(tile_map: IsleTileMapScript, design_id: String) -> Array[Vector2i]:
	var dirty: Array[Vector2i] = []
	if tile_map == null or design_id.is_empty():
		return dirty
	var store := _get_store_readonly(tile_map)
	var mv: Variant = store.get(META_KEY, null)
	if not (mv is Dictionary):
		return dirty
	var mdict := mv as Dictionary
	var seen: Dictionary = {}
	for mk_v in mdict.keys():
		var rec_v: Variant = mdict[mk_v]
		if not (rec_v is Dictionary):
			continue
		var rec := rec_v as Dictionary
		if String(rec.get("design_id", "")) == design_id:
			rec["design_id"] = "des_preset_0"
			var pp := String(mk_v).split(",")
			if pp.size() == 3:
				var ac := voxel_to_acre(int(pp[0]), int(pp[2]))
				if not seen.has(ac):
					seen[ac] = true
					dirty.append(ac)
	return dirty


static func find_chunks_for_design(tile_map: IsleTileMapScript, design_id: String) -> Array[Vector2i]:
	var dirty: Array[Vector2i] = []
	if tile_map == null or design_id.is_empty():
		return dirty
	var store := _get_store_readonly(tile_map)
	var mv: Variant = store.get(META_KEY, null)
	if not (mv is Dictionary):
		return dirty
	var mdict := mv as Dictionary
	var seen: Dictionary = {}
	for mk_v in mdict.keys():
		var rec_v: Variant = mdict[mk_v]
		if not (rec_v is Dictionary):
			continue
		if String((rec_v as Dictionary).get("design_id", "")) == design_id:
			var pp := String(mk_v).split(",")
			if pp.size() == 3:
				var ac := voxel_to_acre(int(pp[0]), int(pp[2]))
				if not seen.has(ac):
					seen[ac] = true
					dirty.append(ac)
	return dirty


static func resolve_voxel_seat_at(tile_map: IsleTileMapScript, vpos: Vector3i) -> Dictionary:
	## Resolves an IsleSeating-compatible seat anchor for a `SHAPE_BENCH` 1m block.
	if tile_map == null or not in_bounds_v(vpos):
		return {}
	var pk := get_block_v(tile_map, vpos)
	if pk <= 0 or ((pk >> 5) & 0x0F) != SHAPE_BENCH:
		return {}
	# Require 2m vertical seated headroom above bench
	if vpos.y + 1 < MAX_VY and get_block(tile_map, vpos.x, vpos.y + 1, vpos.z) > 0:
		return {}
	if vpos.y + 2 < MAX_VY and get_block(tile_map, vpos.x, vpos.y + 2, vpos.z) > 0:
		return {}
	var rq := (pk >> 9) & 0x03
	var f_vec := _rot_xz(Vector3(0.0, 0.0, 1.0), rq)
	var facing_deg := 0.0
	match rq:
		1: facing_deg = 270.0
		2: facing_deg = 180.0
		3: facing_deg = 90.0
		_: facing_deg = 0.0
	var wc := voxel_world_center(tile_map, vpos.x, vpos.y, vpos.z)
	var base_y := wc.y - 0.5
	var origin := Vector3(wc.x, base_y, wc.z)
	var anchor := Vector3(wc.x + f_vec.x * 0.06, base_y + 0.50, wc.z + f_vec.z * 0.06)
	var stand_xz := Vector2(wc.x + f_vec.x * 0.88, wc.z + f_vec.z * 0.88)
	var stand_y := tile_map.world_surface_y(stand_xz.x, stand_xz.y)
	return {
		"slot": 0,
		"vpos": vpos,
		"anchor_pos": anchor,
		"socket_uid": "vox_seat_%d_%d_%d" % [vpos.x, vpos.y, vpos.z],
		"facing_deg": facing_deg,
		"origin": origin,
		"front_reach": 0.96,
		"stand_front_pos": Vector3(stand_xz.x, stand_y, stand_xz.y),
		"torso_z_bias": 0.14,
		"leg_z_advance": 0.52,
	}


# ==============================================================================
# Phase 3B: <= 6x6x6m Structural Blueprint Stamps (`tile_map.landmarks["voxel_stamps_v1"]`)
# ==============================================================================

static func rotate_packed_cw(packed: int, steps: int = 1) -> int:
	## Exact 90-degree clockwise horizontal rotation matching `(dx, dz) -> (sz - 1 - dz, dx)`!
	## Preserves SLAB upper/lower bit; maps SHAPE_ARCH via verified CW bijection 0->3->1->2->0!
	if packed <= 0:
		return 0
	var s := posmod(steps, 4)
	if s == 0:
		return packed
	var mat_id := packed & 0x1F
	var shape_id := (packed >> 5) & 0x0F
	var rq := (packed >> 9) & 0x03
	for _i in range(s):
		match shape_id:
			SHAPE_FULL, SHAPE_SLAB:
				pass
			SHAPE_LATTICE:
				rq = (rq ^ 1) & 1
			SHAPE_BEAM:
				if rq == 1:
					rq = 2
				elif rq == 2:
					rq = 1
			SHAPE_ARCH:
				const ARCH_CW: Array[int] = [3, 2, 0, 1]
				rq = ARCH_CW[rq & 3]
			_:
				rq = (rq + 1) & 3
	return pack_block(mat_id, shape_id, rq)


static func rotate_stamp(stamp: Dictionary, steps: int) -> Dictionary:
	if stamp.is_empty():
		return {}
	var sz_a: Array = stamp.get("size", [1, 1, 1]) as Array
	var sx := clampi(int(sz_a[0]) if sz_a.size() >= 1 else 1, 1, MAX_STAMP_DIM)
	var sy := clampi(int(sz_a[1]) if sz_a.size() >= 2 else 1, 1, MAX_STAMP_DIM)
	var sz := clampi(int(sz_a[2]) if sz_a.size() >= 3 else 1, 1, MAX_STAMP_DIM)
	var cur_blocks: Array = []
	for bv in (stamp.get("blocks", []) as Array):
		if bv is Array and (bv as Array).size() >= 4:
			var ba := bv as Array
			cur_blocks.append([int(ba[0]), int(ba[1]), int(ba[2]), int(ba[3])])
	var n_steps := posmod(steps, 4)
	for _r in range(n_steps):
		var next_blocks: Array = []
		for b in cur_blocks:
			var dx := int(b[0])
			var dy := int(b[1])
			var dz := int(b[2])
			var pk := int(b[3])
			next_blocks.append([sz - 1 - dz, dy, dx, rotate_packed_cw(pk, 1)])
		var tmp := sx
		sx = sz
		sz = tmp
		cur_blocks = next_blocks
	return {
		"name": String(stamp.get("name", "结构印章")),
		"size": [sx, sy, sz],
		"blocks": cur_blocks,
	}


static func get_stamp(tile_map: IsleTileMapScript, slot_idx: int) -> Dictionary:
	if tile_map == null or slot_idx < 0 or slot_idx >= MAX_STAMP_SLOTS:
		return {}
	var raw: Variant = tile_map.landmarks.get(STAMPS_LANDMARK_KEY, null)
	if not (raw is Dictionary):
		return {}
	var rec: Variant = (raw as Dictionary).get(str(slot_idx), null)
	return (rec as Dictionary).duplicate(true) if (rec is Dictionary) else {}


static func save_stamp(tile_map: IsleTileMapScript, slot_idx: int, stamp: Dictionary) -> Dictionary:
	if tile_map == null or slot_idx < 0 or slot_idx >= MAX_STAMP_SLOTS:
		return {"ok": false, "reason": "invalid_stamp_slot"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "write_fenced"}
	var sz_a: Array = stamp.get("size", [0, 0, 0]) as Array
	if sz_a.size() != 3:
		return {"ok": false, "reason": "invalid_stamp_size"}
	var sx := int(sz_a[0])
	var sy := int(sz_a[1])
	var sz := int(sz_a[2])
	if sx < 1 or sx > MAX_STAMP_DIM or sy < 1 or sy > MAX_STAMP_DIM or sz < 1 or sz > MAX_STAMP_DIM:
		return {"ok": false, "reason": "stamp_over_size"}
	var raw_blocks: Array = stamp.get("blocks", []) as Array
	if raw_blocks.is_empty() or raw_blocks.size() > MAX_STAMP_BLOCKS:
		return {"ok": false, "reason": "invalid_stamp_blocks"}
	var clean_blocks: Array = []
	for bv in raw_blocks:
		if not (bv is Array) or (bv as Array).size() < 4:
			continue
		var ba := bv as Array
		var dx := int(ba[0])
		var dy := int(ba[1])
		var dz := int(ba[2])
		var pk := int(ba[3])
		if dx < 0 or dx >= sx or dy < 0 or dy >= sy or dz < 0 or dz >= sz or pk <= 0:
			continue
		clean_blocks.append([dx, dy, dz, pk])
	if clean_blocks.is_empty():
		return {"ok": false, "reason": "empty_stamp"}
	var st_name := String(stamp.get("name", "印章%d" % (slot_idx + 1))).strip_edges()
	if st_name.is_empty():
		st_name = "印章%d" % (slot_idx + 1)
	if not tile_map.landmarks.has(STAMPS_LANDMARK_KEY) or not (tile_map.landmarks[STAMPS_LANDMARK_KEY] is Dictionary):
		tile_map.landmarks[STAMPS_LANDMARK_KEY] = {}
	var stored := {"name": st_name.left(24), "size": [sx, sy, sz], "blocks": clean_blocks}
	(tile_map.landmarks[STAMPS_LANDMARK_KEY] as Dictionary)[str(slot_idx)] = stored
	return {"ok": true, "slot": slot_idx, "count": clean_blocks.size(), "stamp": stored}


static func clear_stamp(tile_map: IsleTileMapScript, slot_idx: int) -> bool:
	if tile_map == null or tile_map.write_fence or slot_idx < 0 or slot_idx >= MAX_STAMP_SLOTS:
		return false
	var raw: Variant = tile_map.landmarks.get(STAMPS_LANDMARK_KEY, null)
	if not (raw is Dictionary):
		return false
	var d := raw as Dictionary
	var erased := d.erase(str(slot_idx))
	if d.is_empty():
		tile_map.landmarks.erase(STAMPS_LANDMARK_KEY)
	return erased


static func sample_stamp_from_region(tile_map: IsleTileMapScript, v_a: Vector3i, v_b: Vector3i, stamp_name: String = "") -> Dictionary:
	## Captures all non-empty 1m voxels inside the clamped <= 6x6x6m box spanned from anchor `v_a` toward `v_b`.
	if tile_map == null or not in_bounds_v(v_a) or not in_bounds_v(v_b):
		return {"ok": false, "reason": "out_of_bounds"}
	var x_hi := clampi(v_b.x, v_a.x - (MAX_STAMP_DIM - 1), v_a.x + (MAX_STAMP_DIM - 1))
	var z_hi := clampi(v_b.z, v_a.z - (MAX_STAMP_DIM - 1), v_a.z + (MAX_STAMP_DIM - 1))
	var min_x := mini(v_a.x, x_hi)
	var max_x := maxi(v_a.x, x_hi)
	var min_z := mini(v_a.z, z_hi)
	var max_z := maxi(v_a.z, z_hi)
	var min_y := mini(v_a.y, v_b.y)
	var scan_max_y := mini(MAX_VY - 1, min_y + MAX_STAMP_DIM - 1)
	var raw_pts: Array = []
	var actual_min_x := max_x
	var actual_max_x := min_x
	var actual_min_y := scan_max_y
	var actual_max_y := min_y
	var actual_min_z := max_z
	var actual_max_z := min_z
	for vy in range(min_y, scan_max_y + 1):
		for vz in range(min_z, max_z + 1):
			for vx in range(min_x, max_x + 1):
				var pk := get_block(tile_map, vx, vy, vz)
				if pk <= 0:
					continue
				raw_pts.append([vx, vy, vz, pk])
				actual_min_x = mini(actual_min_x, vx)
				actual_max_x = maxi(actual_max_x, vx)
				actual_min_y = mini(actual_min_y, vy)
				actual_max_y = maxi(actual_max_y, vy)
				actual_min_z = mini(actual_min_z, vz)
				actual_max_z = maxi(actual_max_z, vz)
	if raw_pts.is_empty():
		return {"ok": false, "reason": "empty_region"}
	var sx := actual_max_x - actual_min_x + 1
	var sy := actual_max_y - actual_min_y + 1
	var sz := actual_max_z - actual_min_z + 1
	var blocks: Array = []
	for pt in raw_pts:
		blocks.append([int(pt[0]) - actual_min_x, int(pt[1]) - actual_min_y, int(pt[2]) - actual_min_z, int(pt[3])])
	return {
		"ok": true,
		"count": blocks.size(),
		"stamp": {
			"name": stamp_name if not stamp_name.is_empty() else "结构印章",
			"size": [sx, sy, sz],
			"blocks": blocks,
		},
	}


static func plan_stamp_placement(
	tile_map: IsleTileMapScript,
	stamp: Dictionary,
	origin_vpos: Vector3i,
	rot_steps: int,
	actor_cells: Array[Vector2i] = [],
	homes_store: Variant = null
) -> Dictionary:
	## Computes rotated targets, skips already-identical blocks, checks placement guards & tallies total base materials.
	if tile_map == null or stamp.is_empty():
		return {"ok": false, "reason": "empty_stamp", "blocks_to_place": [], "cost": {}, "valid_count": 0, "blocked_count": 0}
	var r_stamp := rotate_stamp(stamp, rot_steps)
	var to_place: Array[Dictionary] = []
	var total_cost: Dictionary = {}
	var blocked_count := 0
	var first_block_reason := ""
	var door_heads_in_stamp: Dictionary = {}
	var occupied_in_stamp: Dictionary = {}
	for bv in (r_stamp.get("blocks", []) as Array):
		var ba := bv as Array
		var tv := origin_vpos + Vector3i(int(ba[0]), int(ba[1]), int(ba[2]))
		var pk := int(ba[3])
		occupied_in_stamp[tv] = pk
		if ((pk >> 5) & 0x0F) == SHAPE_DOOR:
			door_heads_in_stamp[tv + Vector3i(0, 1, 0)] = true
	for bv in (r_stamp.get("blocks", []) as Array):
		var ba := bv as Array
		var tv := origin_vpos + Vector3i(int(ba[0]), int(ba[1]), int(ba[2]))
		var pk := int(ba[3])
		var existing := get_block_v(tile_map, tv)
		if existing == pk:
			continue
		var info := unpack_block(pk)
		var sh := int(info["shape_id"])
		var mid := int(info["mat_id"])
		var rq := int(info["rot_q"])
		var chk := can_place_block(tile_map, tv, actor_cells, homes_store, sh)
		if bool(chk.get("ok", false)) and door_heads_in_stamp.has(tv):
			chk = {"ok": false, "reason": "blocks_door_head"}
		if bool(chk.get("ok", false)) and sh == SHAPE_DOOR and occupied_in_stamp.has(tv + Vector3i(0, 1, 0)):
			chk = {"ok": false, "reason": "door_headroom_blocked"}
		if not bool(chk.get("ok", false)):
			blocked_count += 1
			if first_block_reason.is_empty():
				first_block_reason = String(chk.get("reason", "blocked"))
			continue
		to_place.append({"vpos": tv, "packed": pk, "mat_id": mid, "shape_id": sh, "rot_q": rq})
		var mc := material_cost(mid)
		for iid in mc.keys():
			total_cost[iid] = int(total_cost.get(iid, 0)) + int(mc[iid])
	var ok_all := not to_place.is_empty() and blocked_count == 0
	var reason := ""
	if to_place.is_empty():
		reason = first_block_reason if not first_block_reason.is_empty() else "unchanged"
	elif blocked_count > 0:
		reason = first_block_reason
	return {
		"ok": ok_all,
		"can_partial": not to_place.is_empty(),
		"reason": reason,
		"valid_count": to_place.size(),
		"blocked_count": blocked_count,
		"blocks_to_place": to_place,
		"cost": total_cost,
		"rotated_stamp": r_stamp,
	}


static func has_any_in_big_cell(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if tile_map == null or not IsleTileMapScript.in_bounds(cx, cz):
		return false
	var store := _get_store_readonly(tile_map)
	if store.is_empty():
		return false
	var ac := IsleTileMapScript.cell_to_acre(cx, cz)
	var ch_v: Variant = store.get(_chunk_key(ac.x, ac.y), null)
	if not (ch_v is Dictionary):
		return false
	var ch := ch_v as Dictionary
	if ch.is_empty():
		return false
	var base_lvx := (cx % IsleTileMapScript.ACRE_SIZE) * 2
	var base_lvz := (cz % IsleTileMapScript.ACRE_SIZE) * 2
	for vy in range(MAX_VY):
		for sz in range(2):
			for sx in range(2):
				if int(ch.get("%d,%d,%d" % [base_lvx + sx, vy, base_lvz + sz], 0)) > 0:
					return true
	return false


static func big_cell_has_low_blocker(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	## 3m headroom nav pass-through rule: ONLY blocks in vy ∈ {0, 1, 2} (0..3m) block A* traversal!
	## Overhead arches, beams & eaves at vy >= 3 keep the 2m cell 100% walkable!
	if tile_map == null or not IsleTileMapScript.in_bounds(cx, cz):
		return false
	var store := _get_store_readonly(tile_map)
	if store.is_empty():
		return false
	var ac := IsleTileMapScript.cell_to_acre(cx, cz)
	var ch_v: Variant = store.get(_chunk_key(ac.x, ac.y), null)
	if not (ch_v is Dictionary):
		return false
	var ch := ch_v as Dictionary
	if ch.is_empty():
		return false
	var base_lvx := (cx % IsleTileMapScript.ACRE_SIZE) * 2
	var base_lvz := (cz % IsleTileMapScript.ACRE_SIZE) * 2
	for vy in range(3):
		for sz in range(2):
			for sx in range(2):
				if int(ch.get("%d,%d,%d" % [base_lvx + sx, vy, base_lvz + sz], 0)) > 0:
					return true
	return false


static func sync_nav_block_for_big_cell(tile_map: IsleTileMapScript, cx: int, cz: int) -> Dictionary:
	if tile_map == null or not IsleTileMapScript.in_bounds(cx, cz):
		return {"surface_changed": false, "bridge_changed": false}
	return tile_map.sync_voxel_cell(cx, cz)


static func sync_all_nav_blocks(tile_map: IsleTileMapScript) -> void:
	if tile_map == null:
		return
	if tile_map.has_method("sync_voxel_runtime_blocks_from_landmarks"):
		tile_map.call("sync_voxel_runtime_blocks_from_landmarks")


static func dirty_acres_for_voxel(vx: int, vz: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen: Dictionary = {}
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var nx := clampi(vx + dx, 0, GRID_W - 1)
			var nz := clampi(vz + dz, 0, GRID_H - 1)
			var ac := voxel_to_acre(nx, nz)
			if not seen.has(ac):
				seen[ac] = true
				out.append(ac)
	return out


static func set_block(tile_map: IsleTileMapScript, vx: int, vy: int, vz: int, packed: int) -> Dictionary:
	## Low-level atomic write into `tile_map.landmarks["voxel_blocks_v1"]` + nav blocker sync.
	if tile_map == null or not in_bounds(vx, vy, vz):
		return {"ok": false, "reason": "out_of_bounds"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "write_fenced"}
	var prev := get_block(tile_map, vx, vy, vz)
	if prev == packed:
		return {"ok": false, "reason": "unchanged", "prev": prev}
	var ac := voxel_to_acre(vx, vz)
	var ck := _chunk_key(ac.x, ac.y)
	var lk := _local_key(vx, vy, vz)
	if packed > 0:
		var store := _ensure_store(tile_map)
		var ch: Dictionary
		if store.has(ck) and store[ck] is Dictionary:
			ch = store[ck] as Dictionary
		else:
			ch = {}
			store[ck] = ch
		ch[lk] = packed
	else:
		var store := _get_store_readonly(tile_map)
		if store.has(ck) and store[ck] is Dictionary:
			var ch := store[ck] as Dictionary
			ch.erase(lk)
			if ch.is_empty():
				store.erase(ck)
		if store.has(META_KEY) and store[META_KEY] is Dictionary:
			var md_s := store[META_KEY] as Dictionary
			md_s.erase(_meta_key(Vector3i(vx, vy, vz)))
			if md_s.is_empty():
				store.erase(META_KEY)
		if store.is_empty():
			tile_map.landmarks.erase(LANDMARK_KEY)
	var bc := voxel_to_big_cell(vx, vz)
	var sync_res := sync_nav_block_for_big_cell(tile_map, bc.x, bc.y)
	return {
		"ok": true,
		"vpos": Vector3i(vx, vy, vz),
		"prev": prev,
		"packed": packed,
		"cell": bc,
		"dirty_acres": dirty_acres_for_voxel(vx, vz),
		"surface_changed": bool(sync_res.get("surface_changed", false)),
		"bridge_changed": bool(sync_res.get("bridge_changed", false)),
	}


static func _building_door_columns(bx: int, bw: int) -> Array[int]:
	if bw <= 1:
		return [bx]
	if bw == 2:
		return [bx, bx + 1]
	if (bw & 1) == 1:
		return [bx + bw / 2]
	return [bx + bw / 2 - 1, bx + bw / 2]


static func _is_landmark_protected_cell(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	var g := tile_map.get_ground(cx, cz)
	if g == IsleTileMapScript.Ground.AIRPORT_DOCK or tile_map.is_gatehouse_cell(cx, cz) or tile_map.in_airport_channel(cx, cz):
		return true
	var po := tile_map.get_plaza_origin()
	if g == IsleTileMapScript.Ground.PLAZA or Rect2i(po, Vector2i(6, 5)).has_point(Vector2i(cx, cz)):
		return true
	for key in ["pier_tile", "lake_jetty_tile", "secret_beach_tile"]:
		var val: Variant = tile_map.landmarks.get(key, null)
		if val == null or not (val is Array) or (val as Array).size() < 2:
			continue
		var root_c := Vector2i(int((val as Array)[0]), int((val as Array)[1]))
		if key == "secret_beach_tile":
			if cz <= root_c.y + 1 and cx >= root_c.x - 1 and cx <= root_c.x + 1:
				return true
			continue
		var is_lake: bool = (key == "lake_jetty_tile")
		var dir := Vector2i.DOWN if is_lake else (Vector2i.LEFT if String(tile_map.landmarks.get("pier_side", "east")) == "west" else Vector2i.RIGHT)
		var bank := root_c - dir
		if cx == bank.x and cz == bank.y:
			return true
		for i in range(3 if is_lake else 5):
			var pc := root_c + dir * i
			if absi(cx - pc.x) <= 1 and absi(cz - pc.y) <= 1 and tile_map.is_water_cell(cx, cz):
				return true
	return false


static func can_place_block(
	tile_map: IsleTileMapScript,
	vpos: Vector3i,
	actor_cells: Array[Vector2i] = [],
	homes_store: Variant = null,
	shape_id: int = -1
) -> Dictionary:
	if tile_map == null:
		return {"ok": false, "reason": "missing_map"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "write_fenced"}
	if not in_bounds_v(vpos):
		return {"ok": false, "reason": "out_of_bounds"}
	if get_block_v(tile_map, vpos) > 0:
		return {"ok": false, "reason": "voxel_occupied"}
	if shape_id == SHAPE_DOOR:
		if vpos.y + 1 >= MAX_VY or get_block(tile_map, vpos.x, vpos.y + 1, vpos.z) > 0:
			return {"ok": false, "reason": "door_headroom_blocked"}
	if vpos.y > 0:
		var below_pk := get_block(tile_map, vpos.x, vpos.y - 1, vpos.z)
		if below_pk > 0 and ((below_pk >> 5) & 0x0F) == SHAPE_DOOR:
			return {"ok": false, "reason": "blocks_door_head"}
	if count_blocks(tile_map) >= MAX_ISLAND_VOXEL_BLOCKS:
		return {"ok": false, "reason": "voxel_limit_reached"}

	var bc := voxel_to_big_cell(vpos.x, vpos.z)
	var cx := bc.x
	var cz := bc.y
	if tile_map.is_boundary_ridge(cx, cz) or cx < BORDER_MARGIN_CELLS or cx >= IsleTileMapScript.WIDTH - BORDER_MARGIN_CELLS or cz < BORDER_MARGIN_CELLS or cz >= IsleTileMapScript.HEIGHT - BORDER_MARGIN_CELLS:
		return {"ok": false, "reason": "map_border_locked"}
	var g := tile_map.get_ground(cx, cz)
	if g == IsleTileMapScript.Ground.WATERFALL:
		return {"ok": false, "reason": "water_forbidden"}
	if _is_landmark_protected_cell(tile_map, cx, cz):
		return {"ok": false, "reason": "landmark_protected"}
	if tile_map.is_bridge_cell(cx, cz):
		return {"ok": false, "reason": "bridge_abutment_locked"}
	if not tile_map.get_ramp_at(cx, cz).is_empty():
		return {"ok": false, "reason": "incline_access_locked"}

	# Anti-floating / surface-item protection: forbid stacking a block right on top of a vox_surf item!
	var sx_s := vpos.x & 1
	var sz_s := vpos.z & 1
	var slot_i := sz_s * 2 + sx_s
	var vhost_id := "vox_surf_%d_%d" % [cx, cz]
	if vpos.y >= 1 and tile_map.surface_children.has(vhost_id):
		for child_pid in (tile_map.surface_children[vhost_id] as Array):
			var c_p: Dictionary = tile_map.placements.get(child_pid, {}) as Dictionary
			if int((c_p.get("meta", {}) as Dictionary).get("surface_slot", -1)) == slot_i:
				return {"ok": false, "reason": "occupied_by_surface_item"}
	# Protect floor furniture resting on an elevated voxel deck (allow overhead roofs at vy >= deck_top_vy + 3!)
	if tile_map.has_voxel_deck(cx, cz) and not tile_map.get_any_placement_at(cx, cz).is_empty():
		var deck_top_vy := int(tile_map.get_voxel_surface(cx, cz).get("top_vy", 0))
		if vpos.y >= deck_top_vy + 1 and vpos.y <= deck_top_vy + 2:
			return {"ok": false, "reason": "occupied_by_placement"}

	# Building footprints, 1m sub-cell setback micro-extensions, rooftop stacking & doorway exit guards!
	var v_wx := IsleTileMapScript.ORIGIN_X + (float(vpos.x) + 0.5) * VOXEL_SIZE_M
	var v_wz := IsleTileMapScript.ORIGIN_Z + (float(vpos.z) + 0.5) * VOXEL_SIZE_M
	var v_rect := Rect2(v_wx - 0.46, v_wz - 0.46, 0.92, 0.92)
	var in_setback_or_rooftop := false
	var bldg_at_cell_pid := ""
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var pk := String(pd.get("kind", ""))
		var is_bldg := IsleTileMapScript.is_building_placement_kind(pk) or pk == "construction_site" or IsleBuildingSitesScript.BUILDING_KIND_SET.has(pk)
		if not is_bldg:
			continue
		var bx := int(pd.get("cx", 0))
		var bz := int(pd.get("cz", 0))
		var bw := maxi(1, int(pd.get("w", 1)))
		var bh := maxi(1, int(pd.get("h", 1)))
		var in_fp := (cx >= bx and cx < bx + bw and cz >= bz and cz < bz + bh)
		var is_solid_bldg := IsleBuildingSitesScript.BUILDING_KIND_SET.has(pk) and not NON_SOLID_SNAP_KINDS.has(pk) and not bool(pd.get("on_plaza", false))
		if in_fp:
			if not is_solid_bldg:
				return {"ok": false, "reason": "building_footprint_locked"}
			var winfo := _building_solid_wall_rects_world(tile_map, pd, homes_store)
			# Case A: Rooftop voxel construction above a walkable flat_parapet house (vy >= 5 for 1F, vy >= 9 for 2F)
			if pk == "player_house" and bool(winfo.get("is_flat", false)):
				var rt_vy := 5 if int(winfo.get("floors", 1)) == 1 else 9
				if vpos.y >= rt_vy:
					if vpos.y <= rt_vy + 2 and tile_map.is_rooftop_hatch_cell(cx, cz):
						return {"ok": false, "reason": "blocks_rooftop_hatch"}
					if vpos.y <= rt_vy + 2 and not tile_map.get_rooftop_placement_at(cx, cz).is_empty():
						return {"ok": false, "reason": "occupied_by_placement"}
					in_setback_or_rooftop = true
					bldg_at_cell_pid = String(pd.get("id", ""))
					continue
			# Case B: Exact 1m sub-cell check against real 3D solid wall AABBs (with 5cm inward tolerance!)
			var hit_wall := false
			for wr_v in (winfo.get("rects", []) as Array):
				var wr := (wr_v as Rect2).grow(-0.05)
				if wr.has_area() and v_rect.intersects(wr):
					hit_wall = true
					break
			if hit_wall:
				return {"ok": false, "reason": "building_footprint_locked"}
			# Case C: Clear setback sub-cell outside actual 3D walls! Guard front doorway & open garden_door ONLY at vy <= 2
			var main_r: Rect2 = winfo.get("main_rect", Rect2()) as Rect2
			var door_wx := float(winfo.get("door_wx", main_r.get_center().x))
			if vpos.y <= 2 and absf(v_wx - door_wx) < 1.05 and v_wz >= main_r.end.y - 0.10:
				return {"ok": false, "reason": "blocks_building_door"}
			if vpos.y <= 2 and pk == "player_house":
				var bp_s := IsleHouseBlueprintScript._get_placement_blueprint(pd, homes_store)
				var rooms_s: Dictionary = bp_s.get("rooms", {}) as Dictionary
				var mid_zs := bz + bh / 2
				if cz == mid_zs:
					if v_wx <= main_r.position.x + 0.05 and bool((rooms_s.get("left", {}) as Dictionary).get("garden_door", false)):
						return {"ok": false, "reason": "blocks_building_door"}
					if v_wx >= main_r.end.x - 0.05 and bool((rooms_s.get("right", {}) as Dictionary).get("garden_door", false)):
						return {"ok": false, "reason": "blocks_building_door"}
			in_setback_or_rooftop = true
			bldg_at_cell_pid = String(pd.get("id", ""))
			continue
		if vpos.y <= 2 and cz == bz + bh and _building_door_columns(bx, bw).has(cx):
			return {"ok": false, "reason": "blocks_building_door"}
		# Guard open garden_door side exit cells on player_house
		if vpos.y <= 2 and pk == "player_house":
			var bp := IsleHouseBlueprintScript._get_placement_blueprint(pd, homes_store)
			var rooms: Dictionary = bp.get("rooms", {}) as Dictionary
			var mid_z := bz + bh / 2
			if cz == mid_z:
				if cx == bx - 1 and bool((rooms.get("left", {}) as Dictionary).get("garden_door", false)):
					return {"ok": false, "reason": "blocks_building_door"}
				if cx == bx + bw and bool((rooms.get("right", {}) as Dictionary).get("garden_door", false)):
					return {"ok": false, "reason": "blocks_building_door"}

	if vpos.y <= 2 and tile_map.is_cell_blocked_by_placement(cx, cz):
		var occ_p := tile_map.get_placement_at(cx, cz)
		var is_own_bldg := in_setback_or_rooftop and not bldg_at_cell_pid.is_empty() and String(occ_p.get("id", "")) == bldg_at_cell_pid
		if not is_own_bldg and not (tile_map.has_voxel_deck(cx, cz) and vpos.y > int(tile_map.get_voxel_surface(cx, cz).get("top_vy", 0)) + 2):
			return {"ok": false, "reason": "occupied_by_placement"}
	if vpos.y <= 2 and actor_cells.has(bc):
		return {"ok": false, "reason": "actor_standing_on_cell"}
	return {"ok": true}


static func can_remove_block(tile_map: IsleTileMapScript, vpos: Vector3i) -> Dictionary:
	if tile_map == null:
		return {"ok": false, "reason": "missing_map"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "write_fenced"}
	if not in_bounds_v(vpos):
		return {"ok": false, "reason": "out_of_bounds"}
	var cur := get_block_v(tile_map, vpos)
	if cur <= 0:
		return {"ok": false, "reason": "empty_voxel"}
	# Anti-floating guard 1: block supporting a `vox_surf_cx_cz` surface item on this 1m subcell
	var bc := voxel_to_big_cell(vpos.x, vpos.z)
	var sx := vpos.x & 1
	var sz := vpos.z & 1
	var slot_i := sz * 2 + sx
	var vhost_id := "vox_surf_%d_%d" % [bc.x, bc.y]
	if vpos.y <= 1 and tile_map.surface_children.has(vhost_id):
		for child_pid in (tile_map.surface_children[vhost_id] as Array):
			var c_p: Dictionary = tile_map.placements.get(child_pid, {}) as Dictionary
			if int((c_p.get("meta", {}) as Dictionary).get("surface_slot", -1)) == slot_i:
				if get_block(tile_map, vpos.x, vpos.y + 1, vpos.z) <= 0:
					return {"ok": false, "reason": "supporting_placement"}
	# Anti-floating guard 2: block supporting a floor/rug placement resting on a walkable voxel deck
	if tile_map.has_voxel_deck(bc.x, bc.y) and not tile_map.get_any_placement_at(bc.x, bc.y).is_empty():
		var deck_top_vy := int(tile_map.get_voxel_surface(bc.x, bc.y).get("top_vy", 0))
		if vpos.y <= deck_top_vy:
			return {"ok": false, "reason": "supporting_placement"}
	return {"ok": true, "packed": cur}


static func compute_face_target(tile_map: IsleTileMapScript, hit: Dictionary, removing: bool = false) -> Dictionary:
	## Pure Minecraft face-normal targeting: hitting a voxel StaticBody3D snaps placement to
	## `hit_voxel + cardinal(hit_normal)`, or targets `hit_voxel` directly when removing.
	## Ground hits fall back to `(vx, 0, vz)` (or highest occupied voxel in column when removing).
	if tile_map == null or not bool(hit.get("ok", false)) or bool(hit.get("indoor", false)):
		return {"ok": false}
	var col: Variant = hit.get("collider", null)
	if col != null and is_instance_valid(col) and col.has_meta("voxel_coord"):
		var hit_v := col.get_meta("voxel_coord") as Vector3i
		var raw_n: Vector3 = hit.get("normal", Vector3.UP) as Vector3
		var step := _dominant_cardinal_normal(raw_n)
		if removing:
			return {"ok": in_bounds_v(hit_v), "vpos": hit_v, "hit_voxel": hit_v, "normal": step, "on_voxel": true}
		var tgt_v := hit_v + step
		return {"ok": in_bounds_v(tgt_v), "vpos": tgt_v, "hit_voxel": hit_v, "normal": step, "on_voxel": true}
	var hp: Vector3 = hit.get("pos", Vector3.ZERO) as Vector3
	var vxz := world_to_voxel_xz(hp.x, hp.z)
	if removing:
		for vy in range(MAX_VY - 1, -1, -1):
			if get_block(tile_map, vxz.x, vy, vxz.y) > 0:
				return {"ok": true, "vpos": Vector3i(vxz.x, vy, vxz.y), "hit_voxel": Vector3i(vxz.x, vy, vxz.y), "normal": Vector3i(0, 1, 0), "on_voxel": false}
		return {"ok": false, "vpos": Vector3i(vxz.x, 0, vxz.y), "hit_voxel": Vector3i(-1, -1, -1), "normal": Vector3i(0, 1, 0), "on_voxel": false}
	# Snap directly onto flat_parapet rooftop surface (vy=5 for 1F, vy=9 for 2F) when clicking RoofSurface!
	var bc_hit := voxel_to_big_cell(vxz.x, vxz.y)
	if tile_map.has_rooftop_surface(bc_hit.x, bc_hit.y):
		var rs_h := tile_map.get_rooftop_surface(bc_hit.x, bc_hit.y)
		var is_roof_col: bool = col != null and is_instance_valid(col) and col.has_meta("bldg_face") and String(col.get_meta("bldg_face")) == "roof"
		if is_roof_col or hp.y >= float(rs_h.get("top_y", 4.88)) - 0.35:
			var rt_vy := 5 if int(rs_h.get("floors", 1)) == 1 else 9
			return {"ok": true, "vpos": Vector3i(vxz.x, rt_vy, vxz.y), "hit_voxel": Vector3i(-1, -1, -1), "normal": Vector3i(0, 1, 0), "on_voxel": false}
	return {"ok": true, "vpos": Vector3i(vxz.x, 0, vxz.y), "hit_voxel": Vector3i(-1, -1, -1), "normal": Vector3i(0, 1, 0), "on_voxel": false}


static func _dominant_cardinal_normal(n: Vector3) -> Vector3i:
	var ax := absf(n.x)
	var ay := absf(n.y)
	var az := absf(n.z)
	if ay >= ax and ay >= az:
		return Vector3i(0, 1 if n.y >= 0.0 else -1, 0)
	if ax >= az:
		return Vector3i(1 if n.x >= 0.0 else -1, 0, 0)
	return Vector3i(0, 0, 1 if n.z >= 0.0 else -1)


static func bresenham_voxel_xz(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var pts: Array[Vector2i] = []
	var x0 := a.x
	var z0 := a.y
	var x1 := b.x
	var z1 := b.y
	var dx := absi(x1 - x0)
	var dz := -absi(z1 - z0)
	var sx := 1 if x0 < x1 else -1
	var sz := 1 if z0 < z1 else -1
	var err := dx + dz
	while true:
		pts.append(Vector2i(x0, z0))
		if x0 == x1 and z0 == z1:
			break
		var e2 := 2 * err
		if e2 >= dz:
			err += dz
			x0 += sx
		if e2 <= dx:
			err += dx
			z0 += sz
	return pts


static func _building_wall_insets(tile_map: IsleTileMapScript, pd: Dictionary, homes_store: Variant) -> Dictionary:
	## Exact 3D exterior wall inset (distance from footprint boundary inward to building wall face)
	## per cardinal side: {"n": float, "e": float, "s": float, "w": float}.
	var pk := String(pd.get("kind", ""))
	var bx := int(pd.get("cx", 0))
	var bz := int(pd.get("cz", 0))
	var bw := maxi(1, int(pd.get("w", 1)))
	var bh := maxi(1, int(pd.get("h", 1)))
	var fp_hx := float(bw) * 1.0
	var fp_hz := float(bh) * 1.0
	var b_w := float(bw) * 2.0 - 0.96
	var b_d := float(bh) * 2.0 - 0.96
	var off_x := 0.0
	var off_z := 0.0
	if pk == "player_house":
		var pid := String(pd.get("id", ""))
		var bp := IsleHouseBlueprintScript._get_placement_blueprint(pd, homes_store)
		if bp.is_empty():
			bp = IsleHouseBlueprintScript.default_blueprint_for_stage(clampi(int(pd.get("house_stage", 1)), 1, 7), String(pd.get("roof_color", "terracotta")))
		var adj := IsleHouseBlueprintScript.compute_building_adjacency(tile_map, pid, bx, bz, bw, bh, bp, homes_store)
		var plan := IsleHouseBlueprintScript.build_outdoor_render_plan(bp, adj)
		var b_spec: Dictionary = plan.get("b_spec", {}) as Dictionary
		var goff: Vector3 = plan.get("group_offset", Vector3.ZERO) as Vector3
		b_w = float(b_spec.get("width_m", b_w))
		b_d = float(b_spec.get("depth_m", b_d))
		off_x = goff.x
		off_z = goff.z
	elif IsleHouseBlueprintScript.STREET_FACADE_KINDS.has(pk) and not bool(pd.get("on_plaza", false)):
		var base_w := 5.24
		if pk == "villager_house":
			base_w = 5.24; b_d = 3.80; off_z = -0.48
		elif pk == "shop_t1":
			base_w = 6.60; b_d = 4.10; off_z = -0.58
		elif pk == "shop_t2":
			base_w = 6.85; b_d = 4.20; off_z = -0.58
		elif pk == "tailor_shop":
			base_w = 6.50; b_d = 4.00; off_z = -0.42
		elif pk == "cafe_cabin":
			base_w = 6.60; b_d = 3.90; off_z = -0.66
		var pid_s := String(pd.get("id", ""))
		var adj_s := IsleHouseBlueprintScript.compute_building_adjacency(tile_map, pid_s, bx, bz, bw, bh, {}, homes_store)
		var span_s := IsleHouseBlueprintScript.resolve_street_building_span(base_w, float(bw) * 2.0, bool(adj_s["connect_left"]), bool(adj_s["connect_right"]))
		b_w = float(span_s["width_m"])
		off_x = float(span_s["offset_x"])
	else:
		return {"n": 0.48, "e": 0.48, "s": 0.48, "w": 0.48}
	return {
		"w": clampf(fp_hx + (off_x - b_w * 0.5), 0.0, 1.40),
		"e": clampf(fp_hx - (off_x + b_w * 0.5), 0.0, 1.40),
		"n": clampf(fp_hz + (off_z - b_d * 0.5), 0.0, 1.40),
		"s": clampf(fp_hz - (off_z + b_d * 0.5), 0.0, 1.40),
	}


static func _building_solid_wall_rects_world(tile_map: IsleTileMapScript, pd: Dictionary, homes_store: Variant) -> Dictionary:
	## Computes exact world-space XZ wall rectangles (main body + optional L/rear wing) for a solid building.
	var pk := String(pd.get("kind", ""))
	var bx := int(pd.get("cx", 0))
	var bz := int(pd.get("cz", 0))
	var bw := maxi(1, int(pd.get("w", 1)))
	var bh := maxi(1, int(pd.get("h", 1)))
	var plot_x0 := IsleTileMapScript.ORIGIN_X + float(bx) * IsleTileMapScript.TILE_SIZE_M
	var plot_z0 := IsleTileMapScript.ORIGIN_Z + float(bz) * IsleTileMapScript.TILE_SIZE_M
	var plot_w := float(bw) * IsleTileMapScript.TILE_SIZE_M
	var plot_d := float(bh) * IsleTileMapScript.TILE_SIZE_M
	var plot_cx := plot_x0 + plot_w * 0.5
	var plot_cz := plot_z0 + plot_d * 0.5
	var b_w := plot_w - 0.96
	var b_d := plot_d - 0.96
	var off_x := 0.0
	var off_z := 0.0
	var floors := 1
	var is_flat := false
	var rects: Array[Rect2] = []
	if pk == "player_house":
		var pid := String(pd.get("id", ""))
		var bp := IsleHouseBlueprintScript._get_placement_blueprint(pd, homes_store)
		if bp.is_empty():
			bp = IsleHouseBlueprintScript.default_blueprint_for_stage(clampi(int(pd.get("house_stage", 1)), 1, 7), String(pd.get("roof_color", "terracotta")))
		var adj := IsleHouseBlueprintScript.compute_building_adjacency(tile_map, pid, bx, bz, bw, bh, bp, homes_store)
		var plan := IsleHouseBlueprintScript.build_outdoor_render_plan(bp, adj)
		var b_spec: Dictionary = plan.get("b_spec", {}) as Dictionary
		var goff: Vector3 = plan.get("group_offset", Vector3.ZERO) as Vector3
		b_w = float(b_spec.get("width_m", b_w))
		b_d = float(b_spec.get("depth_m", b_d))
		off_x = goff.x
		off_z = goff.z
		floors = maxi(1, int(b_spec.get("floors", 1)))
		is_flat = String(b_spec.get("roof_type", "gable")) == "flat_parapet"
		var w_info := OutdoorBuildingBuilder.compute_wing_layout(b_spec)
		if bool(w_info.get("active", false)):
			var w_w := float(w_info["width_m"])
			var w_d := float(w_info["depth_m"])
			var w_cx := plot_cx + off_x + float(w_info["cx"])
			var w_cz := plot_cz + off_z + float(w_info["cz"])
			rects.append(Rect2(w_cx - w_w * 0.5, w_cz - w_d * 0.5, w_w, w_d))
	elif IsleHouseBlueprintScript.STREET_FACADE_KINDS.has(pk) and not bool(pd.get("on_plaza", false)):
		var base_w := 5.24
		if pk == "villager_house":
			base_w = 5.24; b_d = 3.80; off_z = -0.48
		elif pk == "shop_t1":
			base_w = 6.60; b_d = 4.10; off_z = -0.58
		elif pk == "shop_t2":
			base_w = 6.85; b_d = 4.20; off_z = -0.58; floors = 2
		elif pk == "tailor_shop":
			base_w = 6.50; b_d = 4.00; off_z = -0.42
		elif pk == "cafe_cabin":
			base_w = 6.60; b_d = 3.90; off_z = -0.66
		var pid_s := String(pd.get("id", ""))
		var adj_s := IsleHouseBlueprintScript.compute_building_adjacency(tile_map, pid_s, bx, bz, bw, bh, {}, homes_store)
		var span_s := IsleHouseBlueprintScript.resolve_street_building_span(base_w, float(bw) * 2.0, bool(adj_s["connect_left"]), bool(adj_s["connect_right"]))
		b_w = float(span_s["width_m"])
		off_x = float(span_s["offset_x"])
	var main_rect := Rect2(plot_cx + off_x - b_w * 0.5, plot_cz + off_z - b_d * 0.5, b_w, b_d)
	rects.insert(0, main_rect)
	return {
		"rects": rects,
		"main_rect": main_rect,
		"plot_rect": Rect2(plot_x0, plot_z0, plot_w, plot_d),
		"door_wx": plot_cx + off_x,
		"goff_x": off_x,
		"goff_z": off_z,
		"floors": floors,
		"is_flat": is_flat,
	}


static func compute_wall_snap_reaches(
	tile_map: IsleTileMapScript,
	vpos: Vector3i,
	shape_id: int,
	homes_store: Variant = null
) -> Dictionary:
	## Wall-to-Building Flush Snap (supports BOTH adjacent big cells AND 1m sub-cell setback micro-extensions!):
	## For vy <= 3 and shapes {FULL, SLAB, LATTICE}, measures exact world distance from each voxel face to any
	## nearby same-elevation solid building wall face (<= 1.40m) and extends flush into the exterior wall (+5cm),
	## while strictly skipping front doorway axis and open garden_door exits at vy <= 2!
	var out: Dictionary = {}
	if tile_map == null or vpos.y > 3:
		return out
	if shape_id != SHAPE_FULL and shape_id != SHAPE_SLAB and shape_id != SHAPE_LATTICE:
		return out
	var bc := voxel_to_big_cell(vpos.x, vpos.z)
	var my_lv := tile_map.get_height(bc.x, bc.y)
	var v_wx := IsleTileMapScript.ORIGIN_X + (float(vpos.x) + 0.5) * VOXEL_SIZE_M
	var v_wz := IsleTileMapScript.ORIGIN_Z + (float(vpos.z) + 0.5) * VOXEL_SIZE_M
	var vx0 := v_wx - 0.5
	var vx1 := v_wx + 0.5
	var vz0 := v_wz - 0.5
	var vz1 := v_wz + 0.5

	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var pk := String(pd.get("kind", ""))
		if not IsleBuildingSitesScript.BUILDING_KIND_SET.has(pk):
			continue
		if NON_SOLID_SNAP_KINDS.has(pk) or bool(pd.get("on_plaza", false)):
			continue
		var bx := int(pd.get("cx", 0))
		var bz := int(pd.get("cz", 0))
		var bw := maxi(1, int(pd.get("w", 1)))
		var bh := maxi(1, int(pd.get("h", 1)))
		if bc.x < bx - 1 or bc.x > bx + bw or bc.y < bz - 1 or bc.y > bz + bh:
			continue
		if tile_map.get_height(bx, bz) != my_lv:
			continue
		var winfo := _building_solid_wall_rects_world(tile_map, pd, homes_store)
		var main_r: Rect2 = winfo["main_rect"] as Rect2
		var door_wx := float(winfo["door_wx"])
		var has_gdoor_l := false
		var has_gdoor_r := false
		var mid_z := bz + bh / 2
		if pk == "player_house":
			var bp := IsleHouseBlueprintScript._get_placement_blueprint(pd, homes_store)
			var rooms: Dictionary = bp.get("rooms", {}) as Dictionary
			has_gdoor_l = bool((rooms.get("left", {}) as Dictionary).get("garden_door", false))
			has_gdoor_r = bool((rooms.get("right", {}) as Dictionary).get("garden_door", false))

		for wr_v in (winfo["rects"] as Array):
			var wr := wr_v as Rect2
			var ov_x := minf(vx1, wr.end.x) - maxf(vx0, wr.position.x)
			var ov_z := minf(vz1, wr.end.y) - maxf(vz0, wr.position.y)
			# 0: North (-Z) reaching into building's south face (wr.end.y)
			if ov_x >= 0.22:
				var dn := vz0 - wr.end.y
				if dn >= -0.04 and dn <= 1.40:
					var skip_n := (vpos.y <= 2 and ((bc.y == bz + bh and _building_door_columns(bx, bw).has(bc.x)) or absf(v_wx - door_wx) < 1.05))
					if not skip_n:
						var ext_n := clampf(maxf(0.0, dn) + 0.05, 0.05, 1.45)
						if not out.has(0) or ext_n < float(out[0]):
							out[0] = ext_n
				# 2: South (+Z) reaching into building's north face (wr.position.y)
				var ds := wr.position.y - vz1
				if ds >= -0.04 and ds <= 1.40:
					var ext_s := clampf(maxf(0.0, ds) + 0.05, 0.05, 1.45)
					if not out.has(2) or ext_s < float(out[2]):
						out[2] = ext_s
			# 1: East (+X) reaching into building's west face (wr.position.x)
			if ov_z >= 0.22:
				var de := wr.position.x - vx1
				if de >= -0.04 and de <= 1.40:
					var skip_e := (vpos.y <= 2 and has_gdoor_l and bc.y == mid_z)
					if not skip_e:
						var ext_e := clampf(maxf(0.0, de) + 0.05, 0.05, 1.45)
						if not out.has(1) or ext_e < float(out[1]):
							out[1] = ext_e
				# 3: West (-X) reaching into building's east face (wr.end.x)
				var dw := vx0 - wr.end.x
				if dw >= -0.04 and dw <= 1.40:
					var skip_w := (vpos.y <= 2 and has_gdoor_r and bc.y == mid_z)
					if not skip_w:
						var ext_w := clampf(maxf(0.0, dw) + 0.05, 0.05, 1.45)
						if not out.has(3) or ext_w < float(out[3]):
							out[3] = ext_w
	return out


static func _find_solid_building_at(tile_map: IsleTileMapScript, cx: int, cz: int) -> Dictionary:
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var pk := String(pd.get("kind", ""))
		if not IsleBuildingSitesScript.BUILDING_KIND_SET.has(pk):
			continue
		if NON_SOLID_SNAP_KINDS.has(pk) or bool(pd.get("on_plaza", false)):
			continue
		var bx := int(pd.get("cx", 0))
		var bz := int(pd.get("cz", 0))
		var bw := maxi(1, int(pd.get("w", 1)))
		var bh := maxi(1, int(pd.get("h", 1)))
		if cx >= bx and cx < bx + bw and cz >= bz and cz < bz + bh:
			return pd
	return {}


# ==============================================================================
# Instance Chunk Renderer, Colliders, Clustered Lamp Lights & 3D Preview Ghost
# ==============================================================================

func setup(p_tile_map: IsleTileMapScript, p_catalog: ValleyCatalog, p_homes_ref: Variant = null) -> void:
	_tile_map = p_tile_map
	_catalog = p_catalog
	_homes_ref = p_homes_ref
	if _chunks_root == null or not is_instance_valid(_chunks_root):
		_chunks_root = Node3D.new()
		_chunks_root.name = "VoxelChunks"
		add_child(_chunks_root)
	_refresh_materials()


func set_homes_ref(p_homes_ref: Variant) -> void:
	_homes_ref = p_homes_ref


func set_designs_ref(p_designs_ref: Variant) -> void:
	_designs_ref = p_designs_ref


func set_tracked_actors(p_hero: Variant, p_npcs: Dictionary) -> void:
	_tracked_hero = p_hero
	_tracked_npcs_ref = p_npcs


func _refresh_materials() -> void:
	if _catalog != null:
		_mat_palette = _catalog.get_surface_material("palette", "warm", {}, false)
		_mat_emissive = _catalog.get_surface_material("glass", "warm", {}, false)
	if _mat_fallback_solid == null:
		_mat_fallback_solid = StandardMaterial3D.new()
		_mat_fallback_solid.vertex_color_use_as_albedo = true
		_mat_fallback_solid.roughness = 0.90
	if _mat_fallback_emissive == null:
		_mat_fallback_emissive = StandardMaterial3D.new()
		_mat_fallback_emissive.albedo_color = Color("#FFDC8A")
		_mat_fallback_emissive.emission_enabled = true
		_mat_fallback_emissive.emission = Color("#FFBE5E")
		_mat_fallback_emissive.emission_energy_multiplier = 1.45
	if _mat_glass == null:
		_mat_glass = StandardMaterial3D.new()
		_mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_glass.albedo_color = Color("#A8E6F2", 0.50)
		_mat_glass.emission_enabled = true
		_mat_glass.emission = Color("#9ADBE8")
		_mat_glass.emission_energy_multiplier = 0.16
		_mat_glass.roughness = 0.10
		_mat_glass.metallic = 0.06
		_mat_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat_glass.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	if _mat_water == null:
		_mat_water = StandardMaterial3D.new()
		_mat_water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_water.albedo_color = Color("#74D2E4", 0.74)
		_mat_water.roughness = 0.16
		_mat_water.cull_mode = BaseMaterial3D.CULL_DISABLED


func _process(delta: float) -> void:
	if _door_entries.is_empty() and _spout_meshes.is_empty():
		return
	var dt := minf(maxf(0.0, delta), 0.1)
	if not _spout_meshes.is_empty():
		_water_time += dt
		if _mat_water != null:
			_mat_water.uv1_offset.y = fmod(_water_time * 0.95, 1.0)
			var pulse := 0.70 + sin(_water_time * 4.2) * 0.08
			_mat_water.albedo_color = Color("#74D2E4", pulse)
	if not _door_entries.is_empty():
		_door_pts_buf.clear()
		var pos_sum := Vector3.ZERO
		if _tracked_hero != null and is_instance_valid(_tracked_hero):
			var hp: Vector3 = _tracked_hero.get("current_anchor_pos") as Vector3
			_door_pts_buf.append(hp)
			pos_sum += hp
		for nv in _tracked_npcs_ref.values():
			if nv != null and is_instance_valid(nv) and bool(nv.get("visible")):
				var np: Vector3 = nv.get("current_anchor_pos") as Vector3
				_door_pts_buf.append(np)
				pos_sum += np
		var cnt := _door_pts_buf.size()
		if _doors_animating or cnt != _last_door_actor_cnt or pos_sum.distance_squared_to(_last_door_actor_sig) > 0.0001:
			_last_door_actor_cnt = cnt
			_last_door_actor_sig = pos_sum
			tick_doors_for_actors(_door_pts_buf, dt)


func tick_doors_for_actors(actor_positions: Array[Vector3], delta: float) -> void:
	## Smoothly swings unbolted `SHAPE_DOOR` leaves open to 82 deg when any actor approaches <= 1.55m!
	var k := 1.0 - exp(-10.5 * maxf(0.001, delta))
	var any_moving := false
	for ck_k in _door_entries.keys():
		var arr: Array = _door_entries[ck_k] as Array
		for rec_v in arr:
			var rec := rec_v as Dictionary
			var leaf_n: Node3D = rec.get("node", null) as Node3D
			if leaf_n == null or not is_instance_valid(leaf_n):
				continue
			var wp := rec["world_pos"] as Vector3
			var bolted := bool(rec.get("bolted", false))
			var target_a := 0.0
			if not bolted:
				for ap in actor_positions:
					var dx := ap.x - wp.x
					var dz := ap.z - wp.z
					if (dx * dx + dz * dz) <= 2.4025 and absf(ap.y - (wp.y - 0.5)) <= 1.65:
						target_a = deg_to_rad(82.0)
						break
			var cur_a := float(rec.get("cur_angle", 0.0))
			if absf(cur_a - target_a) > 0.002:
				cur_a = lerpf(cur_a, target_a, k)
				if absf(cur_a - target_a) <= 0.004:
					cur_a = target_a
				else:
					any_moving = true
				rec["cur_angle"] = cur_a
				leaf_n.rotation.y = float(rec["base_yaw"]) + cur_a
	_doors_animating = any_moving


func get_door_swing_deg(vpos: Vector3i) -> float:
	for arr_v in _door_entries.values():
		for rec_v in (arr_v as Array):
			var rec := rec_v as Dictionary
			if (rec.get("vpos", Vector3i(-1, -1, -1)) as Vector3i) == vpos:
				return rad_to_deg(float(rec.get("cur_angle", 0.0)))
	return 0.0


func clear_all_chunks() -> void:
	for cn_v in _chunks.values():
		var cn := cn_v as Node3D
		if cn != null and is_instance_valid(cn):
			cn.queue_free()
	_chunks.clear()
	_chunk_sigs.clear()
	_chunk_upper_groups.clear()
	_chunk_cutaway_state.clear()
	_auto_cutaway_chunks.clear()
	_door_entries.clear()
	_spout_meshes.clear()
	_bound_map_id = 0
	_bound_reset_epoch = -1
	hide_ghost()


func set_manual_roof_cutaway(enabled: bool) -> void:
	if manual_roof_cutaway == enabled:
		return
	manual_roof_cutaway = enabled
	_apply_all_chunk_cutaway()


func is_manual_roof_cutaway() -> bool:
	return manual_roof_cutaway


func is_auto_cutaway_active() -> bool:
	return not _auto_cutaway_chunks.is_empty()


func is_chunk_cutaway(ax: int, az: int) -> bool:
	var ck := _chunk_key(ax, az)
	return (int(_chunk_cutaway_state.get(ck, 0)) & 1) != 0


func update_roof_cutaway(focus_world_pos: Vector3, is_voxel_building: bool = false) -> bool:
	## O(1) per-frame Roof Cutaway check: hides upper ceiling/roof groups (`VoxelUpperRoofGroup`) when the
	## focused actor walks beneath a self-built voxel roof OR when manual cutaway is toggled ON, and removes
	## LAYER_WALKABLE_SURFACE from hidden roof colliders so mouse clicks pass cleanly to interior furniture!
	_voxel_building_active = is_voxel_building
	var next_auto: Dictionary = {}
	if _tile_map != null and not _chunk_upper_groups.is_empty() and focus_world_pos.is_finite():
		var vxz := world_to_voxel_xz(focus_world_pos.x, focus_world_pos.z)
		var base_y := voxel_base_y(_tile_map, vxz.x, vxz.y)
		var actor_vy := int(floorf(maxf(0.0, focus_world_pos.y - base_y)))
		var min_roof_vy := maxi(2, actor_vy + 2)
		var found_overhead := false
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var nx := vxz.x + dx
				var nz := vxz.y + dz
				if nx < 0 or nx >= GRID_W or nz < 0 or nz >= GRID_H:
					continue
				for vy in range(min_roof_vy, MAX_VY):
					if get_block(_tile_map, nx, vy, nz) > 0 and is_upper_cutaway_voxel(_tile_map, Vector3i(nx, vy, nz)):
						found_overhead = true
						var ac := voxel_to_acre(nx, nz)
						next_auto[_chunk_key(ac.x, ac.y)] = true
						break
		if found_overhead:
			# Also include immediate neighboring chunks if the same self-built roof spans an acre boundary!
			for dcz in range(-2, 3):
				for dcx in range(-2, 3):
					var rx := clampi(vxz.x + dcx * 2, 0, GRID_W - 1)
					var rz := clampi(vxz.y + dcz * 2, 0, GRID_H - 1)
					var rac := voxel_to_acre(rx, rz)
					var rck := _chunk_key(rac.x, rac.y)
					if _chunk_upper_groups.has(rck):
						next_auto[rck] = true
	_auto_cutaway_chunks = next_auto
	_apply_all_chunk_cutaway()
	return manual_roof_cutaway or not _auto_cutaway_chunks.is_empty()


func _apply_all_chunk_cutaway() -> void:
	for ck_k in _chunk_upper_groups.keys():
		_apply_chunk_cutaway(String(ck_k))


func _apply_chunk_cutaway(ck: String) -> void:
	var grp_v: Variant = _chunk_upper_groups.get(ck, null)
	if not (grp_v is Node3D) or not is_instance_valid(grp_v):
		return
	var grp := grp_v as Node3D
	var hide_roof := manual_roof_cutaway or _auto_cutaway_chunks.has(ck)
	var ray_pass := hide_roof and (manual_roof_cutaway or not _voxel_building_active)
	var state_bits := (1 if hide_roof else 0) | (2 if ray_pass else 0)
	if int(_chunk_cutaway_state.get(ck, -1)) == state_bits:
		return
	_chunk_cutaway_state[ck] = state_bits
	grp.visible = not hide_roof
	for ch in grp.get_children():
		if ch is StaticBody3D and ch.has_meta("is_upper_cutaway"):
			var sb := ch as StaticBody3D
			var base_bits := int(sb.get_meta("base_collision_layer", sb.collision_layer))
			if ray_pass:
				sb.collision_layer = base_bits & (~ValleyPhysicsContractScript.LAYER_WALKABLE_SURFACE)
			else:
				sb.collision_layer = base_bits


func sync_all_chunks(p_tile_map: IsleTileMapScript = null, p_catalog: ValleyCatalog = null, p_homes_ref: Variant = null, force: bool = false) -> void:
	if p_tile_map != null:
		_tile_map = p_tile_map
	if p_catalog != null and p_catalog != _catalog:
		_catalog = p_catalog
		_refresh_materials()
	if p_homes_ref != null:
		_homes_ref = p_homes_ref
	if _tile_map == null:
		clear_all_chunks()
		return
	if _chunks_root == null or not is_instance_valid(_chunks_root):
		_chunks_root = Node3D.new()
		_chunks_root.name = "VoxelChunks"
		add_child(_chunks_root)
	var cur_mid := _tile_map.get_instance_id()
	var cur_ep := _tile_map.reset_epoch
	if force or cur_mid != _bound_map_id or cur_ep != _bound_reset_epoch:
		clear_all_chunks()
		_bound_map_id = cur_mid
		_bound_reset_epoch = cur_ep
	var store := _get_store_readonly(_tile_map)
	# Remove obsolete chunks
	var to_drop: Array[String] = []
	for ck_k in _chunks.keys():
		var ck := String(ck_k)
		if not store.has(ck) or not (store[ck] is Dictionary) or (store[ck] as Dictionary).is_empty():
			to_drop.append(ck)
	for dk in to_drop:
		var old_n := _chunks[dk] as Node3D
		if old_n != null and is_instance_valid(old_n):
			old_n.queue_free()
		_chunks.erase(dk)
		_chunk_sigs.erase(dk)
	# Rebuild any missing or dirty chunks
	for ck_k in store.keys():
		var ck := String(ck_k)
		if ck == META_KEY:
			continue
		var parts := ck.split(",")
		if parts.size() != 2:
			continue
		var ax := int(parts[0])
		var az := int(parts[1])
		if force or not _chunks.has(ck) or not is_instance_valid(_chunks[ck]):
			rebuild_chunk(ax, az)


func rebuild_dirty_chunks(acres: Array[Vector2i], p_homes_ref: Variant = null) -> int:
	if p_homes_ref != null:
		_homes_ref = p_homes_ref
	if _tile_map == null:
		return 0
	var count := 0
	var seen: Dictionary = {}
	for ac in acres:
		var clamped := Vector2i(
			clampi(ac.x, 0, IsleTileMapScript.ACRES_X - 1),
			clampi(ac.y, 0, IsleTileMapScript.ACRES_Z - 1)
		)
		if seen.has(clamped):
			continue
		seen[clamped] = true
		rebuild_chunk(clamped.x, clamped.y)
		count += 1
	return count


func rebuild_chunks_for_big_rect(rect: Rect2i, p_homes_ref: Variant = null) -> int:
	if _tile_map == null or not rect.has_area():
		return 0
	var expanded := rect.grow(2)
	var acres: Array[Vector2i] = []
	var seen: Dictionary = {}
	var ax0 := clampi(expanded.position.x / IsleTileMapScript.ACRE_SIZE, 0, IsleTileMapScript.ACRES_X - 1)
	var az0 := clampi(expanded.position.y / IsleTileMapScript.ACRE_SIZE, 0, IsleTileMapScript.ACRES_Z - 1)
	var ax1 := clampi((expanded.end.x) / IsleTileMapScript.ACRE_SIZE, 0, IsleTileMapScript.ACRES_X - 1)
	var az1 := clampi((expanded.end.y) / IsleTileMapScript.ACRE_SIZE, 0, IsleTileMapScript.ACRES_Z - 1)
	var store := _get_store_readonly(_tile_map)
	for az in range(az0, az1 + 1):
		for ax in range(ax0, ax1 + 1):
			var ck := _chunk_key(ax, az)
			if store.has(ck) or _chunks.has(ck):
				var v := Vector2i(ax, az)
				if not seen.has(v):
					seen[v] = true
					acres.append(v)
	if acres.is_empty():
		return 0
	return rebuild_dirty_chunks(acres, p_homes_ref)


func get_chunk_node(ax: int, az: int) -> Node3D:
	return _chunks.get(_chunk_key(ax, az), null) as Node3D


func get_active_chunk_count() -> int:
	return _chunks.size()


func update_lamp_light_energy(night_factor: float) -> void:
	_night_light_scale = clampf(night_factor, 0.35, 1.35)
	for cn_v in _chunks.values():
		var cn := cn_v as Node3D
		if cn == null or not is_instance_valid(cn):
			continue
		for ch in cn.get_children():
			if ch is OmniLight3D:
				(ch as OmniLight3D).light_energy = 0.72 * _night_light_scale


func rebuild_chunk(ax: int, az: int) -> void:
	if _tile_map == null:
		return
	if _chunks_root == null or not is_instance_valid(_chunks_root):
		_chunks_root = Node3D.new()
		_chunks_root.name = "VoxelChunks"
		add_child(_chunks_root)
	var ck := _chunk_key(ax, az)
	if _chunks.has(ck):
		var prev_n := _chunks[ck] as Node3D
		if prev_n != null and is_instance_valid(prev_n):
			if prev_n.get_parent() != null:
				prev_n.get_parent().remove_child(prev_n)
			prev_n.queue_free()
		_chunks.erase(ck)
		_chunk_sigs.erase(ck)
	_chunk_upper_groups.erase(ck)
	_chunk_cutaway_state.erase(ck)
	_door_entries.erase(ck)
	_spout_meshes.erase(ck)

	var store := _get_store_readonly(_tile_map)
	if not store.has(ck) or not (store[ck] is Dictionary):
		return
	var ch_dict := store[ck] as Dictionary
	if ch_dict.is_empty():
		return

	var chunk_node := Node3D.new()
	chunk_node.name = "VoxelChunk_%d_%d" % [ax, az]
	var upper_group := Node3D.new()
	upper_group.name = "VoxelUpperRoofGroup"
	var st_solid := SurfaceTool.new()
	st_solid.begin(Mesh.PRIMITIVE_TRIANGLES)
	var solid_verts := 0
	var st_emit := SurfaceTool.new()
	st_emit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var emit_verts := 0
	var st_glass := SurfaceTool.new()
	st_glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glass_verts := 0
	var st_water := SurfaceTool.new()
	st_water.begin(Mesh.PRIMITIVE_TRIANGLES)
	var water_verts := 0
	var st_u_solid := SurfaceTool.new()
	st_u_solid.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u_solid_verts := 0
	var st_u_emit := SurfaceTool.new()
	st_u_emit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u_emit_verts := 0
	var st_u_glass := SurfaceTool.new()
	st_u_glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u_glass_verts := 0
	var st_u_water := SurfaceTool.new()
	st_u_water.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u_water_verts := 0
	var has_upper_any := false
	var lamp_positions: Array[Vector3] = []
	var door_list: Array[Dictionary] = []
	var base_vx := ax * CHUNK_VOXELS
	var base_vz := az * CHUNK_VOXELS

	for lk_k in ch_dict.keys():
		var packed := int(ch_dict[lk_k])
		if packed <= 0:
			continue
		var parts := String(lk_k).split(",")
		if parts.size() != 3:
			continue
		var vx := base_vx + int(parts[0])
		var vy := int(parts[1])
		var vz := base_vz + int(parts[2])
		if not in_bounds(vx, vy, vz):
			continue
		var info := unpack_block(packed)
		var mat_id := int(info["mat_id"])
		var shape_id := int(info["shape_id"])
		var rot_q := int(info["rot_q"])
		var vpos := Vector3i(vx, vy, vz)
		var w_center := voxel_world_center(_tile_map, vx, vy, vz)
		var origin := Vector3(w_center.x, w_center.y - 0.5, w_center.z) # Bottom-center of 1m voxel
		var snaps := compute_wall_snap_reaches(_tile_map, vpos, shape_id, _homes_ref)
		var is_upper := is_upper_cutaway_voxel(_tile_map, vpos)
		if is_upper:
			has_upper_any = true
			var res_uv := _emit_voxel_geometry(st_u_solid, st_u_emit, _tile_map, vpos, origin, mat_id, shape_id, rot_q, snaps, true, st_u_glass, st_u_water, true)
			u_solid_verts += int(res_uv.x)
			u_emit_verts += int(res_uv.y)
			u_glass_verts += int(res_uv.z)
			u_water_verts += int(res_uv.w)
		else:
			var res_v := _emit_voxel_geometry(st_solid, st_emit, _tile_map, vpos, origin, mat_id, shape_id, rot_q, snaps, true, st_glass, st_water, false)
			solid_verts += int(res_v.x)
			emit_verts += int(res_v.y)
			glass_verts += int(res_v.z)
			water_verts += int(res_v.w)
		if mat_id == MAT_LAMP:
			lamp_positions.append(w_center)
		var node_parent: Node3D = upper_group if is_upper else chunk_node
		if shape_id == SHAPE_DOOR:
			var drec := _build_door_leaf_node(node_parent, vpos, origin, mat_id, rot_q)
			if not drec.is_empty():
				door_list.append(drec)
		elif shape_id == SHAPE_PLAQUE:
			_build_plaque_canvas_node(node_parent, vpos, origin, rot_q)
		_add_voxel_collider(node_parent, vpos, origin, shape_id, rot_q, snaps, is_upper)

	if solid_verts > 0:
		st_solid.index()
		var mi_s := MeshInstance3D.new()
		mi_s.name = "VoxelSolidMesh"
		mi_s.mesh = st_solid.commit()
		mi_s.material_override = _mat_palette if _mat_palette != null else _mat_fallback_solid
		mi_s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		chunk_node.add_child(mi_s)
	if emit_verts > 0:
		st_emit.index()
		var mi_e := MeshInstance3D.new()
		mi_e.name = "VoxelLampMesh"
		mi_e.mesh = st_emit.commit()
		mi_e.material_override = _mat_fallback_emissive
		mi_e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk_node.add_child(mi_e)
	if glass_verts > 0:
		st_glass.index()
		var mi_g := MeshInstance3D.new()
		mi_g.name = "VoxelGlassMesh"
		mi_g.mesh = st_glass.commit()
		mi_g.material_override = _mat_glass
		mi_g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk_node.add_child(mi_g)
	if water_verts > 0:
		st_water.index()
		var mi_w := MeshInstance3D.new()
		mi_w.name = "VoxelWaterMesh"
		mi_w.mesh = st_water.commit()
		mi_w.material_override = _mat_water
		mi_w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk_node.add_child(mi_w)
		_spout_meshes[ck] = mi_w
	if has_upper_any:
		if u_solid_verts > 0:
			st_u_solid.index()
			var mi_us := MeshInstance3D.new()
			mi_us.name = "VoxelUpperSolidMesh"
			mi_us.mesh = st_u_solid.commit()
			mi_us.material_override = _mat_palette if _mat_palette != null else _mat_fallback_solid
			mi_us.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			upper_group.add_child(mi_us)
		if u_emit_verts > 0:
			st_u_emit.index()
			var mi_ue := MeshInstance3D.new()
			mi_ue.name = "VoxelUpperLampMesh"
			mi_ue.mesh = st_u_emit.commit()
			mi_ue.material_override = _mat_fallback_emissive
			mi_ue.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			upper_group.add_child(mi_ue)
		if u_glass_verts > 0:
			st_u_glass.index()
			var mi_ug := MeshInstance3D.new()
			mi_ug.name = "VoxelUpperGlassMesh"
			mi_ug.mesh = st_u_glass.commit()
			mi_ug.material_override = _mat_glass
			mi_ug.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			upper_group.add_child(mi_ug)
		if u_water_verts > 0:
			st_u_water.index()
			var mi_uw := MeshInstance3D.new()
			mi_uw.name = "VoxelUpperWaterMesh"
			mi_uw.mesh = st_u_water.commit()
			mi_uw.material_override = _mat_water
			mi_uw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			upper_group.add_child(mi_uw)
		chunk_node.add_child(upper_group)
		_chunk_upper_groups[ck] = upper_group
	else:
		upper_group.free()
	if not door_list.is_empty():
		_door_entries[ck] = door_list

	# Cluster warm lantern OmniLight3D nodes (at most 4 per chunk so forward+ light count stays lean!)
	if not lamp_positions.is_empty():
		var clusters: Array[Vector3] = []
		for lp in lamp_positions:
			var merged := false
			for ci in range(clusters.size()):
				if clusters[ci].distance_squared_to(lp) <= 16.0: # Within 4m
					clusters[ci] = clusters[ci].lerp(lp, 0.35)
					merged = true
					break
			if not merged and clusters.size() < 4:
				clusters.append(lp)
		for ci in range(clusters.size()):
			var lt := OmniLight3D.new()
			lt.name = "VoxelLampLight_%d" % ci
			lt.position = clusters[ci] + Vector3(0.0, 0.15, 0.0)
			lt.light_color = Color("#FFBF72")
			lt.light_energy = 0.72 * _night_light_scale
			lt.omni_range = 4.8
			lt.omni_attenuation = 1.65
			lt.shadow_enabled = false
			chunk_node.add_child(lt)

	_chunks_root.add_child(chunk_node)
	_chunks[ck] = chunk_node
	_chunk_sigs[ck] = "%d" % ch_dict.size()
	if _chunk_upper_groups.has(ck):
		_apply_chunk_cutaway(ck)


func _add_voxel_collider(parent: Node3D, vpos: Vector3i, origin: Vector3, shape_id: int, rot_q: int, snaps: Dictionary, is_upper_cut: bool = false) -> void:
	var sb := StaticBody3D.new()
	sb.name = "VoxCol_%d_%d_%d" % [vpos.x, vpos.y, vpos.z]
	# Physics Capsule Guard: supporting blocks inside a walkable voxel "deck" or "stair" drop LAYER_WORLD_SOLID
	# so IsleMotor's 0.40m capsule glides smoothly onto bridges, terraces & cliff stairs while keeping 100% raycast picking!
	var bc := voxel_to_big_cell(vpos.x, vpos.z)
	var is_walk_support := false
	if _tile_map != null and _tile_map.has_voxel_surface(bc.x, bc.y):
		var vs := _tile_map.get_voxel_surface(bc.x, bc.y)
		if vpos.y <= int(vs.get("top_vy", -1)):
			is_walk_support = true
	var is_open_door := (shape_id == SHAPE_DOOR and _tile_map != null and not is_door_bolted(_tile_map, vpos))
	if is_walk_support or is_open_door:
		sb.collision_layer = ValleyPhysicsContractScript.LAYER_WALKABLE_SURFACE
	else:
		sb.collision_layer = ValleyPhysicsContractScript.LAYER_WORLD_SOLID | ValleyPhysicsContractScript.LAYER_WALKABLE_SURFACE
	sb.collision_mask = 0
	sb.set_meta("voxel_coord", vpos)
	sb.set_meta("voxel_shape", shape_id)
	sb.set_meta("base_collision_layer", sb.collision_layer)
	if is_upper_cut:
		sb.set_meta("is_upper_cutaway", true)
	sb.position = origin

	var ext_n := float(snaps.get(0, 0.0))
	var ext_e := float(snaps.get(1, 0.0))
	var ext_s := float(snaps.get(2, 0.0))
	var ext_w := float(snaps.get(3, 0.0))

	if shape_id == SHAPE_SLAB:
		var is_upper := (rot_q & 1) == 1
		var sx := 1.0 + ext_w + ext_e
		var sz := 1.0 + ext_n + ext_s
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(sx, 0.50, sz)
		cs.shape = bs
		cs.position = Vector3((ext_e - ext_w) * 0.5, 0.75 if is_upper else 0.25, (ext_s - ext_n) * 0.5)
		sb.add_child(cs)
	elif shape_id == SHAPE_STAIR:
		# Two-riser walkable stair collider
		var c1 := CollisionShape3D.new()
		var b1 := BoxShape3D.new()
		b1.size = Vector3(1.0, 0.50, 1.0)
		c1.shape = b1
		c1.position = Vector3(0.0, 0.25, 0.0)
		sb.add_child(c1)
		var c2 := CollisionShape3D.new()
		var b2 := BoxShape3D.new()
		var off2 := _rot_xz(Vector3(0.0, 0.75, -0.25), rot_q)
		b2.size = Vector3(1.0, 0.50, 0.50) if (rot_q & 1) == 0 else Vector3(0.50, 0.50, 1.0)
		c2.shape = b2
		c2.position = off2
		sb.add_child(c2)
	elif shape_id == SHAPE_BEAM:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		match rot_q & 3:
			0:
				bs.size = Vector3(0.46, 1.0, 0.46)
				cs.position = Vector3(0.0, 0.50, 0.0)
			1:
				bs.size = Vector3(1.0, 0.38, 0.38)
				cs.position = Vector3(0.0, 0.78, 0.0)
			2:
				bs.size = Vector3(0.38, 0.38, 1.0)
				cs.position = Vector3(0.0, 0.78, 0.0)
			_:
				bs.size = Vector3(1.0, 0.38, 1.0)
				cs.position = Vector3(0.0, 0.78, 0.0)
		cs.shape = bs
		sb.add_child(cs)
	elif shape_id == SHAPE_ARCH:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.96, 0.96, 0.96)
		cs.shape = bs
		cs.position = Vector3(0.0, 0.50, 0.0)
		sb.add_child(cs)
	elif shape_id == SHAPE_DOOR:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.96, 1.98, 0.34) if (rot_q & 1) == 0 else Vector3(0.34, 1.98, 0.96)
		cs.shape = bs
		cs.position = Vector3(0.0, 0.99, 0.0)
		sb.add_child(cs)
	elif shape_id == SHAPE_BENCH:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.86, 0.72, 0.86)
		cs.shape = bs
		cs.position = Vector3(0.0, 0.36, 0.0)
		sb.add_child(cs)
	elif shape_id == SHAPE_SPOUT:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.82, 0.86, 0.82)
		cs.shape = bs
		cs.position = Vector3(0.0, 0.43, 0.0)
		sb.add_child(cs)
	elif shape_id == SHAPE_PLAQUE:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.92, 0.96, 0.34) if (rot_q & 1) == 0 else Vector3(0.34, 0.96, 0.92)
		cs.shape = bs
		cs.position = Vector3(0.0, 0.48, 0.0)
		sb.add_child(cs)
	else:
		# SHAPE_FULL or SHAPE_LATTICE
		var sx := 1.0 + ext_w + ext_e
		var sz := 1.0 + ext_n + ext_s
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(sx, 1.0, sz)
		cs.shape = bs
		cs.position = Vector3((ext_e - ext_w) * 0.5, 0.50, (ext_s - ext_n) * 0.5)
		sb.add_child(cs)
	parent.add_child(sb)


# ==============================================================================
# Live 3D Translucent 1m Preview Ghost
# ==============================================================================

func hide_ghost() -> void:
	if _ghost_node != null and is_instance_valid(_ghost_node):
		_ghost_node.visible = false


func update_ghost(
	vis: bool,
	vpos: Vector3i,
	mat_id: int,
	shape_id: int,
	rot_q: int,
	valid: bool,
	removing: bool = false,
	p_homes_ref: Variant = null
) -> void:
	if p_homes_ref != null:
		_homes_ref = p_homes_ref
	if not vis or _tile_map == null or not in_bounds_v(vpos):
		hide_ghost()
		return
	if _ghost_mat_ok == null:
		_ghost_mat_ok = StandardMaterial3D.new()
		_ghost_mat_ok.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat_ok.albedo_color = Color("#7BE0A0", 0.52)
		_ghost_mat_ok.roughness = 0.85
		_ghost_mat_ok.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ghost_mat_bad = StandardMaterial3D.new()
		_ghost_mat_bad.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat_bad.albedo_color = Color("#E06454", 0.56)
		_ghost_mat_bad.roughness = 0.85
		_ghost_mat_bad.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ghost_mat_del = StandardMaterial3D.new()
		_ghost_mat_del.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat_del.albedo_color = Color("#F59B56", 0.48)
		_ghost_mat_del.roughness = 0.85
		_ghost_mat_del.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var w_center := voxel_world_center(_tile_map, vpos.x, vpos.y, vpos.z)
	var snaps := compute_wall_snap_reaches(_tile_map, vpos, shape_id, _homes_ref) if not removing else {}
	var snap_sig := "%d,%d,%d,%d" % [
		int(roundf(float(snaps.get(0, 0.0)) * 100.0)),
		int(roundf(float(snaps.get(1, 0.0)) * 100.0)),
		int(roundf(float(snaps.get(2, 0.0)) * 100.0)),
		int(roundf(float(snaps.get(3, 0.0)) * 100.0)),
	]
	var sig := "%d|%d|%d|%d|%s|%s" % [mat_id, shape_id, rot_q, 1 if removing else 0, "ok" if valid else "bad", snap_sig]
	if _ghost_node == null or not is_instance_valid(_ghost_node) or sig != _ghost_sig:
		if _ghost_node != null and is_instance_valid(_ghost_node):
			_ghost_node.queue_free()
		_ghost_node = Node3D.new()
		_ghost_node.name = "VoxelPreviewGhost"
		var st_s := SurfaceTool.new()
		st_s.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_e := SurfaceTool.new()
		st_e.begin(Mesh.PRIMITIVE_TRIANGLES)
		if removing:
			_emit_box_raw(st_s, Vector3(-0.52, -0.02, -0.52), Vector3(0.52, 1.02, 0.52), Vector2.ZERO, Color.WHITE, 63)
		else:
			var st_g := SurfaceTool.new()
			st_g.begin(Mesh.PRIMITIVE_TRIANGLES)
			var st_w := SurfaceTool.new()
			st_w.begin(Mesh.PRIMITIVE_TRIANGLES)
			_emit_voxel_geometry(st_s, st_e, _tile_map, vpos, Vector3.ZERO, mat_id, shape_id, rot_q, snaps, false, st_g, st_w)
			if shape_id == SHAPE_DOOR:
				_emit_rot_box(st_s, Vector3.ZERO, rot_q, Vector3(-0.42, 0.08, -0.06), Vector3(0.42, 1.88, 0.06), Vector2.ZERO, Color.WHITE)
		st_s.index()
		var mi := MeshInstance3D.new()
		mi.mesh = st_s.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if removing:
			mi.material_override = _ghost_mat_del if valid else _ghost_mat_bad
		else:
			mi.material_override = _ghost_mat_ok if valid else _ghost_mat_bad
		_ghost_node.add_child(mi)
		add_child(_ghost_node)
		_ghost_sig = sig
	_ghost_node.position = Vector3(w_center.x, w_center.y - 0.5, w_center.z)
	_ghost_node.visible = true


func update_stamp_ghost(
	vis: bool,
	origin_vpos: Vector3i,
	rotated_stamp: Dictionary,
	valid: bool,
	p_homes_ref: Variant = null
) -> void:
	if p_homes_ref != null:
		_homes_ref = p_homes_ref
	if not vis or _tile_map == null or not in_bounds_v(origin_vpos) or rotated_stamp.is_empty():
		hide_ghost()
		return
	if _ghost_mat_ok == null:
		_ghost_mat_ok = StandardMaterial3D.new()
		_ghost_mat_ok.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat_ok.albedo_color = Color("#7BE0A0", 0.52)
		_ghost_mat_ok.roughness = 0.85
		_ghost_mat_ok.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ghost_mat_bad = StandardMaterial3D.new()
		_ghost_mat_bad.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat_bad.albedo_color = Color("#E06454", 0.56)
		_ghost_mat_bad.roughness = 0.85
		_ghost_mat_bad.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ghost_mat_del = StandardMaterial3D.new()
		_ghost_mat_del.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat_del.albedo_color = Color("#F59B56", 0.48)
		_ghost_mat_del.roughness = 0.85
		_ghost_mat_del.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var blocks: Array = rotated_stamp.get("blocks", []) as Array
	if blocks.is_empty():
		hide_ghost()
		return
	var sig := "stamp|%d|%s|%s" % [blocks.size(), str(rotated_stamp.get("size", [])), "ok" if valid else "bad"]
	sig += "|%d" % (JSON.stringify(blocks).hash())
	if _ghost_node == null or not is_instance_valid(_ghost_node) or sig != _ghost_sig:
		if _ghost_node != null and is_instance_valid(_ghost_node):
			_ghost_node.queue_free()
		_ghost_node = Node3D.new()
		_ghost_node.name = "VoxelStampGhost"
		var st_s := SurfaceTool.new()
		st_s.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_e := SurfaceTool.new()
		st_e.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_g := SurfaceTool.new()
		st_g.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_w := SurfaceTool.new()
		st_w.begin(Mesh.PRIMITIVE_TRIANGLES)
		for bv in blocks:
			var ba := bv as Array
			var off := Vector3(float(int(ba[0])), float(int(ba[1])), float(int(ba[2])))
			var info := unpack_block(int(ba[3]))
			var sh := int(info["shape_id"])
			var rq := int(info["rot_q"])
			_emit_voxel_geometry(st_s, st_e, _tile_map, origin_vpos + Vector3i(int(ba[0]), int(ba[1]), int(ba[2])), off, int(info["mat_id"]), sh, rq, {}, false, st_g, st_w)
			if sh == SHAPE_DOOR:
				_emit_rot_box(st_s, off, rq, Vector3(-0.42, 0.08, -0.06), Vector3(0.42, 1.88, 0.06), Vector2.ZERO, Color.WHITE)
		st_s.index()
		var mi := MeshInstance3D.new()
		mi.mesh = st_s.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.material_override = _ghost_mat_ok if valid else _ghost_mat_bad
		_ghost_node.add_child(mi)
		add_child(_ghost_node)
		_ghost_sig = sig
	var wc := voxel_world_center(_tile_map, origin_vpos.x, origin_vpos.y, origin_vpos.z)
	_ghost_node.position = Vector3(wc.x, wc.y - 0.5, wc.z)
	_ghost_node.visible = true


# ==============================================================================
# Procedural Architectural Geometry Builders (6 Shapes x 8 Materials)
# ==============================================================================

func _uv_and_col(ramp_name: String, step_col: int = 2) -> Dictionary:
	var uv := Vector2(0.5, 0.5)
	if _catalog != null and _catalog.ramp_rows.has(ramp_name):
		uv = _catalog.get_ramp_uv(ramp_name, clampi(step_col, 0, 4))
	var col := Color.WHITE
	if _catalog == null:
		col = Color("#CBBCA4")
		for m in MATERIALS:
			if String(m["ramp"]) == ramp_name:
				col = Color(String(m["c1"]))
				break
	return {"uv": uv, "col": col}


static func _rot_xz(p: Vector3, rot_q: int) -> Vector3:
	match rot_q & 3:
		1: return Vector3(-p.z, p.y, p.x)
		2: return Vector3(-p.x, p.y, -p.z)
		3: return Vector3(p.z, p.y, -p.x)
		_: return p


static func _same_elev_full_neighbor(tile_map: IsleTileMapScript, vpos: Vector3i, dx: int, dy: int, dz: int, self_is_glass: bool = false, self_is_upper: bool = false) -> bool:
	var nx := vpos.x + dx
	var ny := vpos.y + dy
	var nz := vpos.z + dz
	if not in_bounds(nx, ny, nz):
		return false
	var nb_p := get_block(tile_map, nx, ny, nz)
	if nb_p <= 0:
		return false
	var nb_shape := (nb_p >> 5) & 0x0F
	if nb_shape != SHAPE_FULL:
		return false
	var nb_glass := ((nb_p & 0x1F) == MAT_GLASS)
	if nb_glass != self_is_glass:
		return false
	if absf(voxel_base_y(tile_map, vpos.x, vpos.z) - voxel_base_y(tile_map, nx, nz)) > 0.02:
		return false
	# Never cull a lower wall/pillar face (+Y cap or seam) against an upper cutaway roof block,
	# so cut 1m walls remain solid capped tops instead of hollow open tubes!
	if not self_is_upper and is_upper_cutaway_voxel(tile_map, Vector3i(nx, ny, nz)):
		return false
	return true


static func _same_elev_slab_neighbor(tile_map: IsleTileMapScript, vpos: Vector3i, dx: int, dz: int, is_upper: bool, self_is_upper_cutaway: bool = false) -> bool:
	var nx := vpos.x + dx
	var nz := vpos.z + dz
	if not in_bounds(nx, vpos.y, nz):
		return false
	var nb_p := get_block(tile_map, nx, vpos.y, nz)
	if nb_p <= 0:
		return false
	if absf(voxel_base_y(tile_map, vpos.x, vpos.z) - voxel_base_y(tile_map, nx, nz)) > 0.02:
		return false
	if not self_is_upper_cutaway and is_upper_cutaway_voxel(tile_map, Vector3i(nx, vpos.y, nz)):
		return false
	var nb_shape := (nb_p >> 5) & 0x0F
	if nb_shape == SHAPE_FULL:
		return true
	if nb_shape == SHAPE_SLAB:
		var nb_upper := (((nb_p >> 9) & 3) & 1) == 1
		return nb_upper == is_upper
	return false


func _build_door_leaf_node(parent: Node3D, vpos: Vector3i, origin: Vector3, mat_id: int, rot_q: int) -> Dictionary:
	## Builds a hinged 1m x 2m courtyard door leaf (wood timber or wrought-iron gate) pivoted at its left jamb.
	var bolted := is_door_bolted(_tile_map, vpos)
	var is_iron := mat_id in [MAT_BLUESTONE, MAT_BRICK, MAT_RED_TILE, MAT_SLATE_TILE, MAT_LAMP, MAT_GLASS]
	var hinge_local := _rot_xz(Vector3(-0.42, 0.0, 0.0), rot_q)
	var pivot := Node3D.new()
	pivot.name = "VoxDoorLeaf_%d_%d_%d" % [vpos.x, vpos.y, vpos.z]
	pivot.position = origin + hinge_local
	var base_yaw := -float(rot_q & 3) * (PI * 0.5)
	pivot.rotation.y = base_yaw
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mi := get_material_info(mat_id)
	var mc := _uv_and_col(String(mi["ramp"]), 2)
	var dark_c := _uv_and_col("wood_dark", 2)
	var oak_c := _uv_and_col("wood_oak", 2)
	var brass_c := _uv_and_col("roof_terracotta", 4)
	var slate_c := _uv_and_col("stone_slate", 1)
	if is_iron:
		# Ornamental wrought-iron courtyard gate leaf (open pickets + top/mid/bottom rails + brass latch)
		_emit_box_raw(st, Vector3(0.0, 0.14, -0.04), Vector3(0.84, 0.24, 0.04), slate_c["uv"], slate_c["col"], 63)
		_emit_box_raw(st, Vector3(0.0, 0.92, -0.04), Vector3(0.84, 1.00, 0.04), slate_c["uv"], slate_c["col"], 63)
		_emit_box_raw(st, Vector3(0.0, 1.72, -0.04), Vector3(0.84, 1.82, 0.04), slate_c["uv"], slate_c["col"], 63)
		for pi in range(5):
			var px := 0.06 + float(pi) * 0.18
			_emit_box_raw(st, Vector3(px - 0.025, 0.14, -0.03), Vector3(px + 0.025, 1.82, 0.03), slate_c["uv"], slate_c["col"], 63)
		# Brass ring handle
		_emit_box_raw(st, Vector3(0.68, 0.88, -0.075), Vector3(0.78, 1.04, 0.075), brass_c["uv"], Color("#E8BC58"), 63)
	else:
		# Warm vertical-plank timber courtyard door with bevel rails & brass ring knocker
		var body_c := oak_c if mat_id == MAT_PLASTER else mc
		_emit_box_raw(st, Vector3(0.0, 0.08, -0.055), Vector3(0.84, 1.84, 0.055), body_c["uv"], body_c["col"], 63)
		# Top, middle & bottom horizontal timber battens
		for by_r in [0.18, 0.94, 1.64]:
			_emit_box_raw(st, Vector3(0.02, float(by_r), -0.078), Vector3(0.82, float(by_r) + 0.11, 0.078), dark_c["uv"], dark_c["col"], 63)
		# Brass ring handle + latch plate (turns red-coral indicator when bolted!)
		var latch_col := Color("#E06454") if bolted else Color("#E8BC58")
		_emit_box_raw(st, Vector3(0.64, 0.86, -0.10), Vector3(0.76, 1.02, 0.10), brass_c["uv"], latch_col, 63)
	st.index()
	var leaf_mi := MeshInstance3D.new()
	leaf_mi.mesh = st.commit()
	leaf_mi.material_override = _mat_palette if _mat_palette != null else _mat_fallback_solid
	leaf_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	pivot.add_child(leaf_mi)
	parent.add_child(pivot)
	return {
		"node": pivot,
		"vpos": vpos,
		"world_pos": origin + Vector3(0.0, 0.5, 0.0),
		"base_yaw": base_yaw,
		"cur_angle": 0.0,
		"bolted": bolted,
		"rot_q": rot_q,
	}


func build_plaque_texture(design_id: String) -> ImageTexture:
	var did := design_id if not design_id.is_empty() else "des_preset_0"
	var sd: Dictionary = {}
	if _designs_ref != null and _designs_ref.has_method("get_slot_by_id"):
		sd = _designs_ref.call("get_slot_by_id", did) as Dictionary
		if sd.is_empty():
			sd = _designs_ref.call("get_slot_by_id", "des_preset_0") as Dictionary
	var rev := int(sd.get("rev", 0))
	var ck := "%s|%d" % [String(sd.get("id", did)), rev]
	if _plaque_tex_cache.has(ck):
		return _plaque_tex_cache[ck] as ImageTexture
	var kind_s := String(sd.get("kind", "s16"))
	var dim := 32 if kind_s == "p32" else 16
	var px_hex := String(sd.get("px", ""))
	var img := Image.create_empty(dim, dim, false, Image.FORMAT_RGBA8)
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	if not px_hex.is_empty():
		var px_arr := IsleDesignsScript.hex_to_px_arr(px_hex, dim)
		for y in range(dim):
			for x in range(dim):
				var ci := clampi(int(px_arr[y * dim + x]) if (y * dim + x) < px_arr.size() else 0, 0, 15)
				img.set_pixel(x, y, Color(pal[ci]))
	else:
		# Warm golden wheat crest fallback (zero pure black!)
		img.fill(Color("#EFE4CE"))
		for y in range(2, dim - 2):
			for x in range(2, dim - 2):
				if x == 2 or x == dim - 3 or y == 2 or y == dim - 3:
					img.set_pixel(x, y, Color("#8E6236"))
				elif absi(x - dim / 2) <= 2 and y >= 4 and y <= dim - 5:
					img.set_pixel(x, y, Color("#E6B84C"))
	var tex := ImageTexture.create_from_image(img)
	if _plaque_tex_cache.size() >= 64:
		_plaque_tex_cache.clear()
	_plaque_tex_cache[ck] = tex
	return tex


func _build_plaque_canvas_node(parent: Node3D, vpos: Vector3i, origin: Vector3, rot_q: int) -> void:
	var did := get_plaque_design_id(_tile_map, vpos)
	var tex := build_plaque_texture(did)
	var back_v := _rot_xz(Vector3(0.0, 0.0, -1.0), rot_q)
	var has_back := get_block(_tile_map, vpos.x + int(roundf(back_v.x)), vpos.y, vpos.z + int(roundf(back_v.z))) > 0
	var is_stand := (vpos.y == 0 and not has_back)
	var is_gate_lintel := (vpos.y >= 1 and not has_back)
	var y_center := 0.66 if is_stand else (0.50 if is_gate_lintel else 0.52)
	var z_face := 0.10 if is_stand else (0.31 if is_gate_lintel else -0.34)
	var qm := QuadMesh.new()
	qm.size = Vector2(0.72, 0.46)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.roughness = 0.82
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	var mi := MeshInstance3D.new()
	mi.name = "VoxPlaqueCanvas_%d_%d_%d" % [vpos.x, vpos.y, vpos.z]
	mi.mesh = qm
	mi.material_override = mat
	mi.position = origin + _rot_xz(Vector3(0.0, y_center, z_face), rot_q)
	mi.rotation.y = -float(rot_q & 3) * (PI * 0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _emit_voxel_geometry(
	st_s: SurfaceTool,
	st_e: SurfaceTool,
	tile_map: IsleTileMapScript,
	vpos: Vector3i,
	origin: Vector3,
	mat_id: int,
	shape_id: int,
	rot_q: int,
	snaps: Dictionary,
	do_cull: bool,
	st_g: SurfaceTool = null,
	st_w: SurfaceTool = null,
	self_is_upper_cutaway: bool = false
) -> Vector4i:
	var mi := get_material_info(mat_id)
	var main_ramp := String(mi["ramp"])
	var trim_ramp := String(mi["trim"])
	var is_plinth := bool(mi.get("plinth", false))
	var is_roof := bool(mi.get("roof_tile", false))
	var is_lamp := bool(mi.get("emissive", false))
	var is_glass := bool(mi.get("glass", false))
	var mc := _uv_and_col(main_ramp, 2)
	var tc := _uv_and_col(trim_ramp, 2)
	var dark_c := _uv_and_col("wood_dark", 2)
	var oak_c := _uv_and_col("wood_oak", 2)
	var stone_c := _uv_and_col("stone_field", 2)
	var warm_c := _uv_and_col("stone_warm", 2)

	var ext_n := float(snaps.get(0, 0.0))
	var ext_e := float(snaps.get(1, 0.0))
	var ext_s := float(snaps.get(2, 0.0))
	var ext_w := float(snaps.get(3, 0.0))
	var x0 := -0.5 - ext_w
	var x1 := 0.5 + ext_e
	var z0 := -0.5 - ext_n
	var z1 := 0.5 + ext_s

	var sv := 0
	var ev := 0
	var gv := 0
	var wv := 0
	var in_water_base := (vpos.y == 0 and tile_map != null and tile_map.is_water_cell(vpos.x >> 1, vpos.z >> 1))
	var pier_c := dark_c if mat_id == MAT_OAK else stone_c

	if shape_id == SHAPE_FULL:
		if in_water_base:
			# Submerged bridge pier footing reaching down to riverbed/seabed (-0.48m) so piers never float!
			sv += _emit_box_raw(st_s, origin + Vector3(x0, -0.48, z0), origin + Vector3(x1, 0.0, z1), pier_c["uv"], pier_c["col"], 62)
		if is_glass:
			var gmask := 63
			if do_cull and tile_map != null:
				if _same_elev_full_neighbor(tile_map, vpos, 0, 1, 0, true, self_is_upper_cutaway): gmask &= ~1
				if _same_elev_full_neighbor(tile_map, vpos, 0, -1, 0, true, self_is_upper_cutaway): gmask &= ~2
				if ext_s <= 0.001 and _same_elev_full_neighbor(tile_map, vpos, 0, 0, 1, true, self_is_upper_cutaway): gmask &= ~4
				if ext_n <= 0.001 and _same_elev_full_neighbor(tile_map, vpos, 0, 0, -1, true, self_is_upper_cutaway): gmask &= ~8
				if ext_e <= 0.001 and _same_elev_full_neighbor(tile_map, vpos, 1, 0, 0, true, self_is_upper_cutaway): gmask &= ~16
				if ext_w <= 0.001 and _same_elev_full_neighbor(tile_map, vpos, -1, 0, 0, true, self_is_upper_cutaway): gmask &= ~32
			# Crisp 0.045m dark timber/iron conservatory frame mullions on outer corners & sills!
			var fr := 0.045
			for fx in [x0, x1 - fr]:
				for fz in [z0, z1 - fr]:
					sv += _emit_box_raw(st_s, origin + Vector3(fx, 0.0, fz), origin + Vector3(fx + fr, 1.0, fz + fr), tc["uv"], tc["col"], 63)
			if (gmask & 1) != 0:
				sv += _emit_box_raw(st_s, origin + Vector3(x0, 1.0 - fr, z0), origin + Vector3(x1, 1.0, z0 + fr), tc["uv"], tc["col"], 63)
				sv += _emit_box_raw(st_s, origin + Vector3(x0, 1.0 - fr, z1 - fr), origin + Vector3(x1, 1.0, z1), tc["uv"], tc["col"], 63)
				sv += _emit_box_raw(st_s, origin + Vector3(x0, 1.0 - fr, z0), origin + Vector3(x0 + fr, 1.0, z1), tc["uv"], tc["col"], 63)
				sv += _emit_box_raw(st_s, origin + Vector3(x1 - fr, 1.0 - fr, z0), origin + Vector3(x1, 1.0, z1), tc["uv"], tc["col"], 63)
			if (gmask & 2) != 0:
				sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.0, z0), origin + Vector3(x1, fr, z0 + fr), tc["uv"], tc["col"], 63)
				sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.0, z1 - fr), origin + Vector3(x1, fr, z1), tc["uv"], tc["col"], 63)
				sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.0, z0), origin + Vector3(x0 + fr, fr, z1), tc["uv"], tc["col"], 63)
				sv += _emit_box_raw(st_s, origin + Vector3(x1 - fr, 0.0, z0), origin + Vector3(x1, fr, z1), tc["uv"], tc["col"], 63)
			var g_target := st_g if st_g != null else st_s
			var g_added := _emit_box_raw(g_target, origin + Vector3(x0 + 0.02, 0.02, z0 + 0.02), origin + Vector3(x1 - 0.02, 0.98, z1 - 0.02), Vector2(0.5, 0.5), Color("#B8E4EA"), gmask)
			if st_g != null:
				gv += g_added
			else:
				sv += g_added
			return Vector4i(sv, ev, gv, wv)
		if is_lamp:
			# Lantern block: warm dark timber/iron architectural frame + rich glowing amber glass core!
			var warm_core := _uv_and_col("window_night", 4)
			sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.0, z0), origin + Vector3(x1, 0.14, z1), tc["uv"], tc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.86, z0), origin + Vector3(x1, 1.0, z1), tc["uv"], tc["col"], 63)
			for sx_p in [-0.42, 0.42]:
				for sz_p in [-0.42, 0.42]:
					sv += _emit_box_raw(st_s, origin + Vector3(sx_p - 0.08, 0.14, sz_p - 0.08), origin + Vector3(sx_p + 0.08, 0.86, sz_p + 0.08), tc["uv"], tc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(-0.46, 0.47, -0.46), origin + Vector3(0.46, 0.53, 0.46), tc["uv"], tc["col"], 63)
			ev += _emit_box_raw(st_e, origin + Vector3(-0.37, 0.14, -0.37), origin + Vector3(0.37, 0.86, 0.37), warm_core["uv"], Color("#FFD274"), 63)
			return Vector4i(sv, ev, gv, wv)

		# Coplanar internal face culling mask: bit0=+Y, bit1=-Y, bit2=+Z, bit3=-Z, bit4=+X, bit5=-X
		var fmask := 63
		if do_cull and tile_map != null:
			if _same_elev_full_neighbor(tile_map, vpos, 0, 1, 0, false, self_is_upper_cutaway): fmask &= ~1
			if _same_elev_full_neighbor(tile_map, vpos, 0, -1, 0, false, self_is_upper_cutaway): fmask &= ~2
			if ext_s <= 0.001 and _same_elev_full_neighbor(tile_map, vpos, 0, 0, 1, false, self_is_upper_cutaway): fmask &= ~4
			if ext_n <= 0.001 and _same_elev_full_neighbor(tile_map, vpos, 0, 0, -1, false, self_is_upper_cutaway): fmask &= ~8
			if ext_e <= 0.001 and _same_elev_full_neighbor(tile_map, vpos, 1, 0, 0, false, self_is_upper_cutaway): fmask &= ~16
			if ext_w <= 0.001 and _same_elev_full_neighbor(tile_map, vpos, -1, 0, 0, false, self_is_upper_cutaway): fmask &= ~32
		if is_plinth and vpos.y == 0:
			# Ground-level cream plaster wall automatically gets a crisp 0.18m bluestone plinth skirt!
			var pmask := fmask & (~1)
			sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.0, z0), origin + Vector3(x1, 0.18, z1), stone_c["uv"], stone_c["col"], pmask)
			# Subtle 0.018m proud plinth stone molding lip on exposed faces
			var lip_x0 := x0 - (0.018 if (fmask & 32) != 0 else 0.0)
			var lip_x1 := x1 + (0.018 if (fmask & 16) != 0 else 0.0)
			var lip_z0 := z0 - (0.018 if (fmask & 8) != 0 else 0.0)
			var lip_z1 := z1 + (0.018 if (fmask & 4) != 0 else 0.0)
			if (fmask & (4 | 8 | 16 | 32)) != 0:
				sv += _emit_box_raw(st_s, origin + Vector3(lip_x0, 0.14, lip_z0), origin + Vector3(lip_x1, 0.20, lip_z1), stone_c["uv"], stone_c["col"], fmask | 1)
			var umask := fmask & (~2)
			sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.18, z0), origin + Vector3(x1, 1.0, z1), mc["uv"], mc["col"], umask)
		elif mat_id == MAT_BRICK and vpos.y == 0:
			# Ground-level red kiln brick gets a warm stone base course (0.14m)
			sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.0, z0), origin + Vector3(x1, 0.14, z1), tc["uv"], tc["col"], fmask & (~1))
			sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.14, z0), origin + Vector3(x1, 1.0, z1), mc["uv"], mc["col"], fmask & (~2))
		else:
			sv += _emit_box_raw(st_s, origin + Vector3(x0, 0.0, z0), origin + Vector3(x1, 1.0, z1), mc["uv"], mc["col"], fmask)
		return Vector4i(sv, ev, gv, wv)

	if shape_id == SHAPE_SLAB:
		var is_upper := (rot_q & 1) == 1
		if in_water_base and not is_upper:
			sv += _emit_box_raw(st_s, origin + Vector3(x0 + 0.04, -0.48, z0 + 0.04), origin + Vector3(x1 - 0.04, 0.0, z1 - 0.04), pier_c["uv"], pier_c["col"], 62)
		var y0 := 0.50 if is_upper else 0.0
		var y1 := 1.00 if is_upper else 0.50
		var fmask := 63
		if do_cull and tile_map != null:
			if ext_s <= 0.001 and _same_elev_slab_neighbor(tile_map, vpos, 0, 1, is_upper, self_is_upper_cutaway): fmask &= ~4
			if ext_n <= 0.001 and _same_elev_slab_neighbor(tile_map, vpos, 0, -1, is_upper, self_is_upper_cutaway): fmask &= ~8
			if ext_e <= 0.001 and _same_elev_slab_neighbor(tile_map, vpos, 1, 0, is_upper, self_is_upper_cutaway): fmask &= ~16
			if ext_w <= 0.001 and _same_elev_slab_neighbor(tile_map, vpos, -1, 0, is_upper, self_is_upper_cutaway): fmask &= ~32
		if is_glass:
			# Crystal-clear glass skylight / waterfront parapet with hollow slim 4-sided perimeter glazing frame!
			var fr_w := 0.045
			var fr_h := 0.07
			var fr_y0 := y1 - fr_h if is_upper else y0
			var fr_y1 := y1 if is_upper else y0 + fr_h
			sv += _emit_box_raw(st_s, origin + Vector3(x0, fr_y0, z0), origin + Vector3(x1, fr_y1, z0 + fr_w), tc["uv"], tc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(x0, fr_y0, z1 - fr_w), origin + Vector3(x1, fr_y1, z1), tc["uv"], tc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(x0, fr_y0, z0 + fr_w), origin + Vector3(x0 + fr_w, fr_y1, z1 - fr_w), tc["uv"], tc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(x1 - fr_w, fr_y0, z0 + fr_w), origin + Vector3(x1, fr_y1, z1 - fr_w), tc["uv"], tc["col"], 63)
			var g_target := st_g if st_g != null else st_s
			var pane_y := (fr_y0 + fr_y1) * 0.5
			var ga := _emit_box_raw(g_target, origin + Vector3(x0 + fr_w, pane_y - 0.02, z0 + fr_w), origin + Vector3(x1 - fr_w, pane_y + 0.02, z1 - fr_w), Vector2(0.5, 0.5), Color("#C4EEF4"), 63)
			if st_g != null:
				gv += ga
			else:
				sv += ga
		elif is_lamp:
			sv += _emit_box_raw(st_s, origin + Vector3(x0, y0, z0), origin + Vector3(x1, y0 + 0.10, z1), tc["uv"], tc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(x0, y1 - 0.10, z0), origin + Vector3(x1, y1, z1), tc["uv"], tc["col"], 63)
			ev += _emit_box_raw(st_e, origin + Vector3(-0.38, y0 + 0.10, -0.38), origin + Vector3(0.38, y1 - 0.10, 0.38), mc["uv"], Color("#FFE096"), 63)
		else:
			# Main body + crisp 0.09m wide coping trim cap on top so courtyard coping slabs look crafted!
			sv += _emit_box_raw(st_s, origin + Vector3(x0, y0, z0), origin + Vector3(x1, y1 - 0.09, z1), mc["uv"], mc["col"], fmask & (~1))
			var cap_ov := 0.025
			var cx0 := x0 - (cap_ov if (fmask & 32) != 0 else 0.0)
			var cx1 := x1 + (cap_ov if (fmask & 16) != 0 else 0.0)
			var cz0 := z0 - (cap_ov if (fmask & 8) != 0 else 0.0)
			var cz1 := z1 + (cap_ov if (fmask & 4) != 0 else 0.0)
			var cap_c := tc if (mat_id in [MAT_PLASTER, MAT_BRICK, MAT_BLUESTONE]) else mc
			sv += _emit_box_raw(st_s, origin + Vector3(cx0, y1 - 0.09, cz0), origin + Vector3(cx1, y1, cz1), cap_c["uv"], cap_c["col"], fmask | 1)
		return Vector4i(sv, ev, gv, wv)

	if shape_id == SHAPE_STAIR:
		if is_glass:
			# Sunlit pitched conservatory glass skylight roof: two slim edge glazing mullions + crisp sloped glass pane!
			for rx_g in [-0.475, 0.475]:
				var r_lo := origin + _rot_xz(Vector3(float(rx_g), 0.14, 0.48), rot_q)
				var r_hi := origin + _rot_xz(Vector3(float(rx_g), 0.96, -0.48), rot_q)
				var r_n := _rot_xz(Vector3(0.0, 0.707, 0.707), rot_q)
				var r_r := _rot_xz(Vector3(0.024, 0.0, 0.0), rot_q)
				sv += _emit_quad_oriented(st_s, r_hi - r_r, r_hi + r_r, r_lo + r_r, r_lo - r_r, r_n, tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 0.93, -0.50), Vector3(0.50, 0.99, -0.45), tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 0.12, 0.45), Vector3(0.50, 0.18, 0.50), tc["uv"], tc["col"])
			var g_target := st_g if st_g != null else st_s
			var t00 := origin + _rot_xz(Vector3(-0.46, 0.95, -0.46), rot_q)
			var t10 := origin + _rot_xz(Vector3(0.46, 0.95, -0.46), rot_q)
			var p01 := origin + _rot_xz(Vector3(-0.46, 0.15, 0.46), rot_q)
			var p11 := origin + _rot_xz(Vector3(0.46, 0.15, 0.46), rot_q)
			var ga := _emit_quad_oriented(g_target, t00, t10, p11, p01, _rot_xz(Vector3(0.0, 0.707, 0.707), rot_q), Vector2(0.5, 0.5), Color("#C4EEF4"))
			if st_g != null:
				gv += ga
			else:
				sv += ga
			return Vector4i(sv, ev, gv, wv)
		if is_roof:
			# Pitched Chinese/Mediterranean tile roof eave with dark timber backing, 4 stepped tile courses
			# and 0.08m drip eave overhang along the low side!
			# Local orientation (rot_q = 0): high at -Z (back), slopes down to +Z (front/camera).
			sv += _emit_rot_wedge(st_s, origin, rot_q, Vector3(-0.50, 0.0, -0.50), Vector3(0.50, 0.78, 0.50), dark_c["uv"], dark_c["col"])
			# 4 layered roof tile courses stepping up from front eave (+Z + 0.08m drip overhang) to back ridge (-Z)
			var courses := 4
			for ci in range(courses):
				var f0 := float(ci) / float(courses)
				var f1 := float(ci + 1) / float(courses)
				var z_hi := lerpf(-0.50, 0.56, f0)
				var z_lo := lerpf(-0.50, 0.58, f1)
				var y_top := lerpf(0.98, 0.24, (f0 + f1) * 0.5)
				sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.505, y_top - 0.14, z_hi), Vector3(0.505, y_top, z_lo), mc["uv"], mc["col"])
				# Raised barrel tile ribs (3 ribs per 1m width)
				for rx_i in range(3):
					var rx := -0.33 + float(rx_i) * 0.33
					sv += _emit_rot_box(st_s, origin, rot_q, Vector3(rx - 0.055, y_top - 0.02, z_hi + 0.01), Vector3(rx + 0.055, y_top + 0.045, z_lo + 0.01), mc["uv"], mc["col"])
			# Subtle top ridge trim roll
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.505, 0.94, -0.51), Vector3(0.505, 1.03, -0.35), tc["uv"], tc["col"])
			return Vector4i(sv, ev, gv, wv)
		# Architectural walkable stone/brick/oak stairs with subtle tread nosings.
		# When 4 subcells form a 1-layer 2m staircase (`top_vy == 0`), seamlessly merge into
		# 4 continuous ascending treads (0 -> 0.25 -> 0.50 -> 0.75 -> 1.00m, or 0 -> 1.32m at a cliff)!
		var merged_stair := false
		if tile_map != null and vpos.y == 0:
			var s_bc := voxel_to_big_cell(vpos.x, vpos.z)
			var s_vs := tile_map.get_voxel_surface(s_bc.x, s_bc.y)
			if String(s_vs.get("kind", "")) == "stair" and int(s_vs.get("top_vy", 0)) == 0:
				var is_cliff_s := bool(s_vs.get("is_cliff_stair", false))
				var h_span := IsleTileMapScript.LAYER_HEIGHT_M if is_cliff_s else 1.00
				var step_h := h_span * 0.25
				var is_back_sub := false
				match rot_q & 3:
					0: is_back_sub = ((vpos.z & 1) == 0)
					1: is_back_sub = ((vpos.x & 1) == 1)
					2: is_back_sub = ((vpos.z & 1) == 1)
					3: is_back_sub = ((vpos.x & 1) == 0)
				var h_lo := step_h * (3.0 if is_back_sub else 1.0)
				var h_hi := step_h * (4.0 if is_back_sub else 2.0)
				sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 0.0, -0.50), Vector3(0.50, h_lo - 0.055, 0.50), mc["uv"], mc["col"])
				sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, h_lo - 0.055, -0.50), Vector3(0.50, h_lo, 0.52), tc["uv"], tc["col"])
				sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, h_lo, -0.50), Vector3(0.50, h_hi - 0.055, 0.0), mc["uv"], mc["col"])
				sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, h_hi - 0.055, -0.50), Vector3(0.50, h_hi, 0.02), tc["uv"], tc["col"])
				merged_stair = true
		if not merged_stair:
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 0.0, -0.50), Vector3(0.50, 0.44, 0.50), mc["uv"], mc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 0.44, -0.50), Vector3(0.50, 0.50, 0.52), tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 0.50, -0.50), Vector3(0.50, 0.94, 0.0), mc["uv"], mc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 0.94, -0.50), Vector3(0.50, 1.00, 0.02), tc["uv"], tc["col"])
		return Vector4i(sv, ev, gv, wv)

	if shape_id == SHAPE_BEAM:
		var mode := rot_q & 3
		if mode == 0:
			if in_water_base:
				sv += _emit_box_raw(st_s, origin + Vector3(-0.26, -0.48, -0.26), origin + Vector3(0.26, 0.0, 0.26), pier_c["uv"], pier_c["col"], 62)
			# Vertical pillar (0.38x1.0x0.38m) with automatic stone plinth base & decorative capital!
			var has_below := do_cull and tile_map != null and vpos.y > 0 and get_block(tile_map, vpos.x, vpos.y - 1, vpos.z) > 0
			var above_is_cutaway := do_cull and tile_map != null and (not self_is_upper_cutaway) and vpos.y + 1 < MAX_VY and is_upper_cutaway_voxel(tile_map, Vector3i(vpos.x, vpos.y + 1, vpos.z))
			var has_above := do_cull and tile_map != null and (not above_is_cutaway) and vpos.y + 1 < MAX_VY and get_block(tile_map, vpos.x, vpos.y + 1, vpos.z) > 0
			sv += _emit_box_raw(st_s, origin + Vector3(-0.19, 0.0, -0.19), origin + Vector3(0.19, 1.0, 0.19), mc["uv"], mc["col"], 63)
			if not has_below:
				sv += _emit_box_raw(st_s, origin + Vector3(-0.27, 0.0, -0.27), origin + Vector3(0.27, 0.16, 0.27), stone_c["uv"], stone_c["col"], 63)
				sv += _emit_box_raw(st_s, origin + Vector3(-0.23, 0.16, -0.23), origin + Vector3(0.23, 0.23, 0.23), tc["uv"], tc["col"], 63)
			if not has_above:
				sv += _emit_box_raw(st_s, origin + Vector3(-0.26, 0.86, -0.26), origin + Vector3(0.26, 1.0, 0.26), tc["uv"], tc["col"], 63)
			if is_lamp:
				ev += _emit_box_raw(st_e, origin + Vector3(-0.22, 0.34, -0.22), origin + Vector3(0.22, 0.72, 0.22), mc["uv"], Color("#FFE096"), 63)
		elif mode == 1:
			# East-West horizontal beam (1.0 x 0.34 x 0.34m at y=0.61..0.95) + top cap lip
			sv += _emit_box_raw(st_s, origin + Vector3(-0.50, 0.62, -0.17), origin + Vector3(0.50, 0.96, 0.17), mc["uv"], mc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(-0.50, 0.94, -0.21), origin + Vector3(0.50, 1.00, 0.21), tc["uv"], tc["col"], 63)
		elif mode == 2:
			# North-South horizontal beam (0.34 x 0.34 x 1.0m at y=0.62..0.96) + top cap lip
			sv += _emit_box_raw(st_s, origin + Vector3(-0.17, 0.62, -0.50), origin + Vector3(0.17, 0.96, 0.50), mc["uv"], mc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(-0.21, 0.94, -0.50), origin + Vector3(0.21, 1.00, 0.50), tc["uv"], tc["col"], 63)
		else:
			# Cross-tie pergola corner beam (both E-W & N-S)
			sv += _emit_box_raw(st_s, origin + Vector3(-0.50, 0.62, -0.17), origin + Vector3(0.50, 0.96, 0.17), mc["uv"], mc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(-0.17, 0.62, -0.50), origin + Vector3(0.17, 0.96, 0.50), mc["uv"], mc["col"], 63)
			sv += _emit_box_raw(st_s, origin + Vector3(-0.22, 0.56, -0.22), origin + Vector3(0.22, 1.00, 0.22), tc["uv"], tc["col"], 63)
		return Vector4i(sv, ev, gv, wv)

	if shape_id == SHAPE_LATTICE:
		# True 3D pierced begonia-cross garden lattice window!
		# Tuned specifically for -28.5 deg俯视 camera: crisp 0.56m architectural wall surround
		# with generous 0.78m x 0.74m open window aperture & front-set warm oak begonia lattice
		# so sunlight and courtyard flowers shine unmistakably straight through the openings!
		var ns_wall := (rot_q & 1) == 1
		var rq := 1 if ns_wall else 0
		var x_lo := -0.50 - (ext_w if not ns_wall else 0.0)
		var x_hi := 0.50 + (ext_e if not ns_wall else 0.0)
		if ns_wall:
			x_lo = -0.50 - ext_s
			x_hi = 0.50 + ext_n
		var wd := 0.30 # Half-depth (0.60m wall surround) — avoids -28.5 deg tunnel overhang!
		# Outer masonry piers, sill & lintel
		sv += _emit_rot_box(st_s, origin, rq, Vector3(x_lo, 0.0, -wd), Vector3(-0.39, 1.0, wd), mc["uv"], mc["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(0.39, 0.0, -wd), Vector3(x_hi, 1.0, wd), mc["uv"], mc["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.39, 0.0, -wd), Vector3(0.39, 0.13, wd), mc["uv"], mc["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.39, 0.87, -wd), Vector3(0.39, 1.0, wd), mc["uv"], mc["col"])
		# Subtle dark-timber window frame lining the open aperture (0.78m x 0.74m!)
		var fd := 0.24
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.39, 0.13, -fd), Vector3(-0.33, 0.87, fd), dark_c["uv"], dark_c["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(0.33, 0.13, -fd), Vector3(0.39, 0.87, fd), dark_c["uv"], dark_c["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.33, 0.13, -fd), Vector3(0.33, 0.19, fd), dark_c["uv"], dark_c["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.33, 0.81, -fd), Vector3(0.33, 0.87, fd), dark_c["uv"], dark_c["col"])
		# Crisp pierced cross mullions + central hollow begonia square lattice set cleanly forward (+0.04m)
		var gz0 := -0.04
		var gz1 := 0.14
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.028, 0.19, gz0), Vector3(0.028, 0.81, gz1), oak_c["uv"], oak_c["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.33, 0.472, gz0), Vector3(0.33, 0.528, gz1), oak_c["uv"], oak_c["col"])
		# Inner begonia hollow square ring (y=0.32..0.68, x=-0.19..0.19) leaving 4 bright open corner panes + center pane!
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.19, 0.32, gz0), Vector3(0.19, 0.365, gz1), dark_c["uv"], dark_c["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.19, 0.635, gz0), Vector3(0.19, 0.68, gz1), dark_c["uv"], dark_c["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(-0.19, 0.365, gz0), Vector3(-0.145, 0.635, gz1), dark_c["uv"], dark_c["col"])
		sv += _emit_rot_box(st_s, origin, rq, Vector3(0.145, 0.365, gz0), Vector3(0.19, 0.635, gz1), dark_c["uv"], dark_c["col"])
		return Vector4i(sv, ev, gv, wv)

	if shape_id == SHAPE_ARCH:
		var arch_rq := 0
		var flip_x := false
		match rot_q & 3:
			0: arch_rq = 0; flip_x = false
			1: arch_rq = 0; flip_x = true
			2: arch_rq = 3; flip_x = false
			_: arch_rq = 3; flip_x = true
		sv += _emit_quarter_arch(st_s, origin, arch_rq, flip_x, mc["uv"], mc["col"], tc["uv"], tc["col"], in_water_base, pier_c["uv"], pier_c["col"])
		return Vector4i(sv, ev, gv, wv)

	if shape_id == SHAPE_DOOR:
		# Static 2m door frame: stone threshold sill + left/right timber/stone jambs + lintel header
		sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 0.0, -0.14), Vector3(0.50, 0.08, 0.14), stone_c["uv"], stone_c["col"])
		sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 0.08, -0.11), Vector3(-0.42, 1.90, 0.11), tc["uv"], tc["col"])
		sv += _emit_rot_box(st_s, origin, rot_q, Vector3(0.42, 0.08, -0.11), Vector3(0.50, 1.90, 0.11), tc["uv"], tc["col"])
		sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.50, 1.88, -0.14), Vector3(0.50, 2.00, 0.14), tc["uv"], tc["col"])
		return Vector4i(sv, ev, gv, wv)

	if shape_id == SHAPE_BENCH:
		# Sittable stone drum stool OR Jiangnan Meirenkao wooden gallery bench with backrest!
		var is_wood_bench := mat_id in [MAT_OAK, MAT_PLASTER, MAT_BRICK]
		if is_wood_bench:
			# Stone/timber legs + seat plank (y=0.38..0.48) + graceful angled backrest balustrade on -Z
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.42, 0.0, -0.34), Vector3(-0.28, 0.40, 0.34), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(0.28, 0.0, -0.34), Vector3(0.42, 0.40, 0.34), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.48, 0.38, -0.38), Vector3(0.48, 0.49, 0.38), oak_c["uv"], oak_c["col"])
			# Meirenkao back uprights + sloped top armrest rail + vertical balusters
			for bx_p in [-0.44, -0.16, 0.16, 0.44]:
				sv += _emit_rot_box(st_s, origin, rot_q, Vector3(float(bx_p) - 0.04, 0.49, -0.40), Vector3(float(bx_p) + 0.04, 0.94, -0.31), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.48, 0.90, -0.44), Vector3(0.48, 1.02, -0.26), mc["uv"], mc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.46, 0.66, -0.39), Vector3(0.46, 0.73, -0.32), oak_c["uv"], oak_c["col"])
		else:
			# Carved garden stone drum stool with plinth foot, waist groove & beveled top cushion
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.34, 0.0, -0.34), Vector3(0.34, 0.12, 0.34), tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.28, 0.12, -0.28), Vector3(0.28, 0.38, 0.28), mc["uv"], mc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.40, 0.38, -0.40), Vector3(0.40, 0.50, 0.40), warm_c["uv"], warm_c["col"])
		return Vector4i(sv, ev, gv, wv)

	if shape_id == SHAPE_SPOUT:
		# Spring bamboo / carved stone-beast wall spout + catch basin + animated flowing water arc!
		var is_bamboo := (mat_id == MAT_OAK)
		var over_water := false
		if tile_map != null:
			var f_dir := _rot_xz(Vector3(0.0, 0.0, 1.0), rot_q)
			var front_vx := vpos.x + int(roundf(f_dir.x))
			var front_vz := vpos.z + int(roundf(f_dir.z))
			over_water = tile_map.is_water_cell(vpos.x >> 1, vpos.z >> 1) or (in_bounds(front_vx, 0, front_vz) and tile_map.is_water_cell(front_vx >> 1, front_vz >> 1))
		if is_bamboo:
			# Timber cross-brace + bamboo spring chute sloping forward toward +Z
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.30, 0.0, -0.36), Vector3(-0.18, 0.78, -0.22), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(0.18, 0.0, -0.36), Vector3(0.30, 0.78, -0.22), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.34, 0.60, -0.34), Vector3(0.34, 0.70, -0.24), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.09, 0.66, -0.46), Vector3(0.09, 0.82, 0.06), oak_c["uv"], oak_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.08, 0.58, 0.02), Vector3(0.08, 0.73, 0.36), oak_c["uv"], oak_c["col"])
		else:
			# Carved bluestone/warmstone wall backing medallion + beast-head spout projecting to +Z
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.38, 0.36, -0.50), Vector3(0.38, 0.94, -0.24), mc["uv"], mc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.22, 0.52, -0.26), Vector3(0.22, 0.84, 0.08), tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.12, 0.56, 0.04), Vector3(0.12, 0.72, 0.30), stone_c["uv"], stone_c["col"])
		var basin_y := 0.22
		if not over_water:
			# Carved semicircular stone catch basin at y = 0.0..0.32m
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.42, 0.0, -0.22), Vector3(0.42, 0.14, 0.44), stone_c["uv"], stone_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.42, 0.14, -0.22), Vector3(-0.32, 0.32, 0.44), tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(0.32, 0.14, -0.22), Vector3(0.42, 0.32, 0.44), tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.32, 0.14, 0.34), Vector3(0.32, 0.32, 0.44), tc["uv"], tc["col"])
		else:
			basin_y = -0.22
		# Sparkling flowing water arc + basin pool surface!
		var w_target := st_w if st_w != null else st_s
		var wa := 0
		wa += _emit_rot_box(w_target, origin, rot_q, Vector3(-0.055, basin_y, 0.24), Vector3(0.055, 0.62, 0.36), Vector2(0.5, 0.5), Color("#74D2E4"))
		wa += _emit_rot_box(w_target, origin, rot_q, Vector3(-0.06, 0.54, 0.16), Vector3(0.06, 0.64, 0.32), Vector2(0.5, 0.5), Color("#9CE4F0"))
		if not over_water:
			wa += _emit_rot_box(w_target, origin, rot_q, Vector3(-0.32, 0.20, -0.16), Vector3(0.32, 0.27, 0.34), Vector2(0.5, 0.5), Color("#74D2E4"))
		if st_w != null:
			wv += wa
		else:
			sv += wa
		return Vector4i(sv, ev, gv, wv)

	if shape_id == SHAPE_PLAQUE:
		# Framed pixel-art signboard: freestanding timber/stone stand at vy=0 without backing wall,
		# or crisp hanging courtyard gate plaque when mounted on a wall or vy >= 1!
		var back_v := _rot_xz(Vector3(0.0, 0.0, -1.0), rot_q)
		var has_back := tile_map != null and get_block(tile_map, vpos.x + int(roundf(back_v.x)), vpos.y, vpos.z + int(roundf(back_v.z))) > 0
		var is_stand := (vpos.y == 0 and not has_back)
		if is_stand:
			# Dual stone feet + upright timber posts + framed board (y=0.38..0.94, z=-0.06..0.08)
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.40, 0.0, -0.14), Vector3(-0.24, 0.14, 0.14), stone_c["uv"], stone_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(0.24, 0.0, -0.14), Vector3(0.40, 0.14, 0.14), stone_c["uv"], stone_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.36, 0.14, -0.05), Vector3(-0.28, 0.94, 0.05), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(0.28, 0.14, -0.05), Vector3(0.36, 0.94, 0.05), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.44, 0.38, -0.06), Vector3(0.44, 0.94, 0.08), tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.48, 0.92, -0.12), Vector3(0.48, 1.00, 0.14), mc["uv"], mc["col"])
		elif vpos.y >= 1 and not has_back:
			# Hanging courtyard gate lintel signboard mounted proudly at front (+Z) with twin suspension chains
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.30, 0.80, 0.18), Vector3(-0.24, 1.00, 0.24), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(0.24, 0.80, 0.18), Vector3(0.30, 1.00, 0.24), dark_c["uv"], dark_c["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.44, 0.20, 0.15), Vector3(0.44, 0.80, 0.29), tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.48, 0.76, 0.13), Vector3(0.48, 0.84, 0.32), mc["uv"], mc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.48, 0.16, 0.13), Vector3(0.48, 0.24, 0.32), mc["uv"], mc["col"])
		else:
			# Wall-mounted courtyard plaque frame flush against -Z face
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.44, 0.22, -0.49), Vector3(0.44, 0.82, -0.36), tc["uv"], tc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.48, 0.78, -0.50), Vector3(0.48, 0.86, -0.32), mc["uv"], mc["col"])
			sv += _emit_rot_box(st_s, origin, rot_q, Vector3(-0.48, 0.18, -0.50), Vector3(0.48, 0.26, -0.32), mc["uv"], mc["col"])
		return Vector4i(sv, ev, gv, wv)

	return Vector4i(sv, ev, gv, wv)


func _emit_quarter_arch(
	st: SurfaceTool,
	origin: Vector3,
	rot_q: int,
	flip_x: bool,
	main_uv: Vector2,
	main_col: Color,
	trim_uv: Vector2,
	trim_col: Color,
	in_water_base: bool = false,
	pier_uv: Vector2 = Vector2.ZERO,
	pier_col: Color = Color.WHITE
) -> int:
	# Quarter-circle centered at (cx_a = +0.50, cy_a = 0.0) with radius r = 0.84 -> solid spandrel sits in
	# upper-left corner (-0.50, 1.0), leaving a graceful circular arch cutout toward (+0.50, 0.0)!
	var segs := 6
	var r := 0.84
	var hz := 0.48
	var verts := 0
	var sgn := -1.0 if flip_x else 1.0

	# Top horizontal lintel cap (y=0.84..1.0) so arch seamlessly meets overhead walls/eaves
	verts += _emit_rot_box(st, origin, rot_q, Vector3(-0.50, 0.84, -hz), Vector3(0.50, 1.0, hz), main_uv, main_col)
	# Vertical pier abutment strip on solid side (0.16m wide) + submerged water pier footing ONLY on solid abutment side!
	var px0 := 0.34 if flip_x else -0.50
	var px1 := 0.50 if flip_x else -0.34
	verts += _emit_rot_box(st, origin, rot_q, Vector3(px0, 0.0, -hz), Vector3(px1, 0.84, hz), main_uv, main_col)
	if in_water_base:
		verts += _emit_rot_box(st, origin, rot_q, Vector3(px0, -0.48, -hz), Vector3(px1, 0.0, hz), pier_uv, pier_col)

	# 6 stepped/smooth circular spandrel wedges filling the curve from (x=-0.34, y=0) up to (x=+0.50, y=0.84)
	for i in range(segs):
		var a0 := float(i) / float(segs) * (PI * 0.5)
		var a1 := float(i + 1) / float(segs) * (PI * 0.5)
		var lx0 := sgn * (0.50 - cos(a0) * r)
		var ly0 := sin(a0) * r
		var lx1 := sgn * (0.50 - cos(a1) * r)
		var ly1 := sin(a1) * r
		var corner_x := 0.50 if flip_x else -0.50
		var p_c := Vector3(corner_x, 0.84, 0.0)
		var p_a := Vector3(lx0, ly0, 0.0)
		var p_b := Vector3(lx1, ly1, 0.0)
		verts += _emit_extruded_tri_prism(st, origin, rot_q, p_c, p_a, p_b, -hz, hz, main_uv, main_col)
		# Subtle archivolt stone rib along the inner curve (+0.025m proud on front/back faces)
		var mx := (lx0 + lx1) * 0.5
		var my := (ly0 + ly1) * 0.5
		var bx := minf(lx0, lx1)
		var ex := maxf(lx0, lx1)
		var by := minf(ly0, ly1)
		var ey := maxf(ly0, ly1)
		verts += _emit_rot_box(st, origin, rot_q,
			Vector3(mx - maxf(0.05, (ex - bx) * 0.55), my - maxf(0.05, (ey - by) * 0.55), -hz - 0.02),
			Vector3(mx + maxf(0.05, (ex - bx) * 0.55), my + maxf(0.05, (ey - by) * 0.55), hz + 0.02),
			trim_uv, trim_col)
	return verts


func _emit_extruded_tri_prism(
	st: SurfaceTool,
	origin: Vector3,
	rot_q: int,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	z0: float,
	z1: float,
	uv: Vector2,
	col: Color
) -> int:
	var af := origin + _rot_xz(Vector3(a.x, a.y, z1), rot_q)
	var bf := origin + _rot_xz(Vector3(b.x, b.y, z1), rot_q)
	var cf := origin + _rot_xz(Vector3(c.x, c.y, z1), rot_q)
	var ab := origin + _rot_xz(Vector3(a.x, a.y, z0), rot_q)
	var bb := origin + _rot_xz(Vector3(b.x, b.y, z0), rot_q)
	var cb := origin + _rot_xz(Vector3(c.x, c.y, z0), rot_q)
	var v := 0
	v += _emit_tri_oriented(st, af, bf, cf, _rot_xz(Vector3(0, 0, 1), rot_q), uv, col)
	v += _emit_tri_oriented(st, ab, cb, bb, _rot_xz(Vector3(0, 0, -1), rot_q), uv, col)
	# Inner curved soffit face (b -> c)
	var mid_bc := (bf + cf) * 0.5
	var out_n := (mid_bc - af).normalized()
	if out_n.length_squared() < 1e-6:
		out_n = Vector3.DOWN
	v += _emit_quad_oriented(st, bf, bb, cb, cf, out_n, uv, col)
	return v


func _emit_rot_box(st: SurfaceTool, origin: Vector3, rot_q: int, lo: Vector3, hi: Vector3, uv: Vector2, col: Color) -> int:
	var a := _rot_xz(lo, rot_q)
	var b := _rot_xz(hi, rot_q)
	var mn := Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z))
	var mx := Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z))
	return _emit_box_raw(st, origin + mn, origin + mx, uv, col, 63)


func _emit_rot_wedge(st: SurfaceTool, origin: Vector3, rot_q: int, lo: Vector3, hi: Vector3, uv: Vector2, col: Color) -> int:
	# Right-triangular wedge high at z=lo.z (y=lo.y..hi.y) and low at z=hi.z (y=lo.y)
	var p00 := origin + _rot_xz(Vector3(lo.x, lo.y, lo.z), rot_q)
	var p10 := origin + _rot_xz(Vector3(hi.x, lo.y, lo.z), rot_q)
	var p01 := origin + _rot_xz(Vector3(lo.x, lo.y, hi.z), rot_q)
	var p11 := origin + _rot_xz(Vector3(hi.x, lo.y, hi.z), rot_q)
	var t00 := origin + _rot_xz(Vector3(lo.x, hi.y, lo.z), rot_q)
	var t10 := origin + _rot_xz(Vector3(hi.x, hi.y, lo.z), rot_q)
	var v := 0
	# Bottom
	v += _emit_quad_oriented(st, p01, p11, p10, p00, Vector3.DOWN, uv, col)
	# Back vertical (-Z in local)
	v += _emit_quad_oriented(st, t10, t00, p00, p10, _rot_xz(Vector3(0, 0, -1), rot_q), uv, col)
	# Sloped top face
	v += _emit_quad_oriented(st, t00, t10, p11, p01, _rot_xz(Vector3(0, 0.707, 0.707), rot_q), uv, col)
	# Left & Right triangle gables
	v += _emit_tri_oriented(st, t00, p01, p00, _rot_xz(Vector3(-1, 0, 0), rot_q), uv, col)
	v += _emit_tri_oriented(st, t10, p10, p11, _rot_xz(Vector3(1, 0, 0), rot_q), uv, col)
	return v


static func _emit_tri_oriented(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, want_n: Vector3, uv: Vector2, col: Color) -> int:
	var geo_n := (v2 - v0).cross(v1 - v0)
	if geo_n.length_squared() < 1e-10:
		return 0
	var a1 := v1
	var a2 := v2
	if geo_n.dot(want_n) < 0.0:
		a1 = v2
		a2 = v1
	var nn := want_n.normalized()
	st.set_color(col); st.set_normal(nn); st.set_uv(uv); st.add_vertex(v0)
	st.set_color(col); st.set_normal(nn); st.set_uv(uv); st.add_vertex(a1)
	st.set_color(col); st.set_normal(nn); st.set_uv(uv); st.add_vertex(a2)
	return 3


static func _emit_quad_oriented(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, want_n: Vector3, uv: Vector2, col: Color) -> int:
	return _emit_tri_oriented(st, v0, v1, v2, want_n, uv, col) + _emit_tri_oriented(st, v0, v2, v3, want_n, uv, col)


static func _emit_box_raw(st: SurfaceTool, mn: Vector3, mx: Vector3, uv: Vector2, col: Color, face_mask: int) -> int:
	var v000 := Vector3(mn.x, mn.y, mn.z)
	var v100 := Vector3(mx.x, mn.y, mn.z)
	var v110 := Vector3(mx.x, mx.y, mn.z)
	var v010 := Vector3(mn.x, mx.y, mn.z)
	var v001 := Vector3(mn.x, mn.y, mx.z)
	var v101 := Vector3(mx.x, mn.y, mx.z)
	var v111 := Vector3(mx.x, mx.y, mx.z)
	var v011 := Vector3(mn.x, mx.y, mx.z)
	var verts := 0
	if (face_mask & 1) != 0: # +Y
		verts += _emit_quad_fast(st, v010, v110, v111, v011, Vector3.UP, uv, col)
	if (face_mask & 2) != 0: # -Y
		verts += _emit_quad_fast(st, v001, v101, v100, v000, Vector3.DOWN, uv, col)
	if (face_mask & 4) != 0: # +Z
		verts += _emit_quad_fast(st, v011, v111, v101, v001, Vector3(0, 0, 1), uv, col)
	if (face_mask & 8) != 0: # -Z
		verts += _emit_quad_fast(st, v110, v010, v000, v100, Vector3(0, 0, -1), uv, col)
	if (face_mask & 16) != 0: # +X
		verts += _emit_quad_fast(st, v111, v110, v100, v101, Vector3(1, 0, 0), uv, col)
	if (face_mask & 32) != 0: # -X
		verts += _emit_quad_fast(st, v010, v011, v001, v000, Vector3(-1, 0, 0), uv, col)
	return verts


static func _emit_quad_fast(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, uv: Vector2, col: Color) -> int:
	st.set_color(col); st.set_normal(n); st.set_uv(uv)
	st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
	st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)
	return 6
