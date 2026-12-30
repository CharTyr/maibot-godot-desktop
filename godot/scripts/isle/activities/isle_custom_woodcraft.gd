extends RefCounted
class_name IsleCustomWoodcraft
## Full-Screen 3D Voxel Woodcraft Studio Engine & Functional Furniture Compiler:
##   - Packed 3D voxel cell format: (mat_id & 0x3F) | ((shape_id & 0x07) << 6) | ((rot_q & 0x03) << 9)
##   - Dual grid scales: 8x8x8 (小物/单椅格盘) & 12x12x12 (大型双人家具/拱架格盘) + 地面 / 壁挂双模式
##   - 5 Carpenter Shapes eliminating boxy "Minecraft" artifacts:
##       0: 方木 (3D X-Z-Y greedy-merged chamfer_box planks/beams with zero inner seams)
##       1: 圆木 (1D Y-column merged turned timber columns / round discs)
##       2: 斜楔 (1D horizontal ridge merged 45-degree wedges across 4 orientations)
##       3: 圆拱 (1D depth merged quarter-arch brackets; left+right pairs form seamless 180-deg arches)
##       4: 抽屉 (2D face merged hollow_box recessed cubbies / drawer cavities across 4 orientations)
##   - 10 Structural Materials + 4 Functional "Soul Voxels":
##       11: 坐垫 -> auto-detects headroom (>=3 empty cells) & backrest facing, generating 1..3 real seat sockets
##       12: 台面 -> registers multi-tier horizontal surface_planes + surface_y + "table" tag
##       13: 暖灯 -> emissive glass core + 1..2 clustered warm night OmniLight3D defs + "light" tag
##       14: 花簇 -> wind-swaying foliage puffs + pocket hybrid flower tinting + "plant" tag
##   - Pure-math 3D Amanatides & Woo DDA raycaster (<0.02 ms), coplanar-extrude silhouette extruder,
##     6-connected 3D flood-fill paint bucket, smart X/XZ symmetry with directional shape mirroring,
##     lossless 6-way whole-model 1-cell nudge, compact RLE codec, and 6 cozy-craft starter blueprints.

const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")

const DIM_SMALL: int = 8
const DIM_LARGE: int = 12
const WALL_MAX_Z_CELLS: int = 6
const MAX_WOODCRAFT_PRIMS: int = 72
const MAX_WOODCRAFT_TRIANGLES: int = 1500

const SHAPE_BOX: int = 0
const SHAPE_CYL: int = 1
const SHAPE_WEDGE: int = 2
const SHAPE_ARCH: int = 3
const SHAPE_NICHE: int = 4

const MAT_OAK: int = 1
const MAT_WALNUT: int = 2
const MAT_CEDAR: int = 3
const MAT_CREAM: int = 4
const MAT_SAGE: int = 5
const MAT_NAVY: int = 6
const MAT_STONE: int = 7
const MAT_TERRACOTTA: int = 8
const MAT_IRON: int = 9
const MAT_BRASS: int = 10
const MAT_FUNC_SEAT: int = 11
const MAT_FUNC_TABLE: int = 12
const MAT_FUNC_LIGHT: int = 13
const MAT_FUNC_PLANT: int = 14
const MAT_GLAZE_DRIFT: int = 15
const MAT_GLAZE_BLUSH: int = 16
const MAT_GLAZE_LAVENDER: int = 17
const MAT_GLAZE_TEAL: int = 18
const MAT_FUNC_SIGN := 19
const MAX_VOXEL_MAT_ID: int = 19

const GLAZE_PACK_RAMPS: PackedStringArray = [
	"wood_drift",
	"wall_blush",
	"wall_lavender",
	"fabric_teal",
]

const GLAZE_PACK_MATERIALS: Array[Dictionary] = [
	{"id": MAT_GLAZE_DRIFT, "label": "浮木", "ramp": "wood_drift", "hex": "#B8A894", "slot": "palette", "mat": "wood_soft", "role": "struct", "badge": "木釉", "glaze_pack": true},
	{"id": MAT_GLAZE_BLUSH, "label": "粉陶", "ramp": "wall_blush", "hex": "#EED1C6", "slot": "palette", "mat": "clay", "role": "struct", "badge": "木釉", "glaze_pack": true},
	{"id": MAT_GLAZE_LAVENDER, "label": "紫藤", "ramp": "wall_lavender", "hex": "#DCD3EA", "slot": "palette", "mat": "clay", "role": "struct", "badge": "木釉", "glaze_pack": true},
	{"id": MAT_GLAZE_TEAL, "label": "青瓷布", "ramp": "fabric_teal", "hex": "#68AEA8", "slot": "palette", "mat": "wood_soft", "role": "struct", "badge": "木釉", "glaze_pack": true},
]

const VOXEL_SHAPES: Array[Dictionary] = [
	{"id": SHAPE_BOX, "key": "box", "label": "方木", "icon": "cube_plus", "rotatable": false},
	{"id": SHAPE_CYL, "key": "cyl", "label": "圆木", "icon": "roller", "rotatable": false},
	{"id": SHAPE_WEDGE, "key": "wedge", "label": "斜楔", "icon": "roof", "rotatable": true},
	{"id": SHAPE_ARCH, "key": "arch", "label": "圆拱", "icon": "arch", "rotatable": true},
	{"id": SHAPE_NICHE, "key": "niche", "label": "抽屉", "icon": "package", "rotatable": true},
]

const VOXEL_MATERIALS: Array[Dictionary] = [
	{"id": MAT_OAK, "label": "橡木", "ramp": "wood_oak", "hex": "#C8965E", "slot": "palette", "mat": "wood_normal", "role": "struct", "badge": ""},
	{"id": MAT_WALNUT, "label": "胡桃", "ramp": "wood_dark", "hex": "#6C4633", "slot": "palette", "mat": "wood_hard", "role": "struct", "badge": ""},
	{"id": MAT_CEDAR, "label": "雪松", "ramp": "wood_cedar", "hex": "#8E6750", "slot": "palette", "mat": "wood_soft", "role": "struct", "badge": ""},
	{"id": MAT_CREAM, "label": "奶白", "ramp": "wall_cream", "hex": "#EFE7D6", "slot": "palette", "mat": "clay", "role": "struct", "badge": ""},
	{"id": MAT_SAGE, "label": "青瓷", "ramp": "wall_sage", "hex": "#9DB69B", "slot": "palette", "mat": "clay", "role": "struct", "badge": ""},
	{"id": MAT_NAVY, "label": "藏青", "ramp": "fabric_navy", "hex": "#3C5378", "slot": "palette", "mat": "wood_soft", "role": "struct", "badge": ""},
	{"id": MAT_STONE, "label": "暖石", "ramp": "stone_warm", "hex": "#BEB09A", "slot": "palette", "mat": "stone", "role": "struct", "badge": ""},
	{"id": MAT_TERRACOTTA, "label": "赤陶", "ramp": "terracotta_pot", "hex": "#C66C49", "slot": "palette", "mat": "clay", "role": "struct", "badge": ""},
	{"id": MAT_IRON, "label": "铸铁", "ramp": "iron_dark", "hex": "#464D58", "slot": "palette", "mat": "iron_nugget", "role": "struct", "badge": ""},
	{"id": MAT_BRASS, "label": "黄铜", "ramp": "brass_gold", "hex": "#DFB553", "slot": "palette", "mat": "iron_nugget", "role": "struct", "badge": ""},
	{"id": MAT_FUNC_SEAT, "label": "坐垫", "ramp": "fabric_coral", "hex": "#DE6C5A", "slot": "palette", "mat": "wood_soft", "role": "func", "func_kind": "seat", "badge": "可坐"},
	{"id": MAT_FUNC_TABLE, "label": "台面", "ramp": "wall_butter", "hex": "#E6CA8A", "slot": "palette", "mat": "wood_hard", "role": "func", "func_kind": "table", "badge": "承物"},
	{"id": MAT_FUNC_LIGHT, "label": "暖灯", "ramp": "window_night", "hex": "#FFD47E", "slot": "glass", "mat": "iron_nugget", "role": "func", "func_kind": "light", "badge": "夜光"},
	{"id": MAT_FUNC_SIGN, "label": "画板面", "ramp": "wall_cream", "hex": "#F5E6C9", "slot": "palette", "mat": "wood_soft", "role": "func", "func_kind": "sign_canvas", "badge": "贴牌"},
	{"id": MAT_FUNC_PLANT, "label": "花簇", "ramp": "foliage_meadow", "hex": "#75A958", "slot": "foliage", "mat": "weed_clump", "role": "func", "func_kind": "plant", "badge": "花叶"},
]

const STARTER_BLUEPRINTS: Array[Dictionary] = [
	{"id": "chair_ergo", "name": "斜背软垫木椅", "dim": 8, "mount_mode": "ground", "summary": "车削圆腿 · 斜楔靠背 · 可坐软垫"},
	{"id": "shelf_arch", "name": "圆拱双层博古架", "dim": 12, "mount_mode": "ground", "summary": "双层承物台面 · 抽屉暗格 · 圆拱顶"},
	{"id": "bench_pergola", "name": "花廊双人庭院椅", "dim": 12, "mount_mode": "ground", "summary": "双人并排落座 · 悬灯 · 摇曳花廊"},
	{"id": "desk_lamp", "name": "抽屉书桌台灯台", "dim": 12, "mount_mode": "ground", "summary": "宽幅承物书桌 · 侧抽屉 · 黄铜暖灯"},
	{"id": "lantern_zen", "name": "和风庭院石灯笼", "dim": 8, "mount_mode": "ground", "summary": "四坡斜楔石檐 · 夜间柔光灯芯"},
	{"id": "wall_curio", "name": "壁挂花影置物架", "dim": 8, "mount_mode": "wall", "summary": "室内壁挂 · 圆拱托架 · 壁灯垂花"},
]


static func place_label_zh(place_mode: String) -> String:
	match place_mode.strip_edges().to_lower():
		"wall": return "壁挂"
		"surface": return "桌面小物"
		_: return "地面家具"


static func rot_label_zh(shape_id: int, rot_q: int) -> String:
	var rq := posmod(rot_q, 4)
	if shape_id == SHAPE_ARCH:
		match rq:
			0: return "左拱"
			1: return "右拱"
			2: return "前拱"
			_: return "后拱"
	elif shape_id == SHAPE_WEDGE:
		match rq:
			0: return "前坡"
			1: return "右坡"
			2: return "后坡"
			_: return "左坡"
	elif shape_id == SHAPE_NICHE:
		match rq:
			0: return "前开"
			1: return "右开"
			2: return "后开"
			_: return "左开"
	return "标准"


static func sanitize_custom_name(raw_name: String, fallback_name: String) -> String:
	var s := raw_name.strip_edges()
	var out := ""
	for i in range(s.length()):
		var ch := s.substr(i, 1)
		var code := s.unicode_at(i)
		if code < 32 or ch in ["\n", "\r", "\t"]:
			continue
		out += ch
		if out.length() >= 16:
			break
	out = out.strip_edges()
	return out if not out.is_empty() else fallback_name.substr(0, 16)


# ==============================================================================
# 1. Packed Voxel Encoding, Grid Sizing, RLE Codec & Symmetry Math
# ==============================================================================
static func pack_voxel(mat_id: int, shape_id: int = 0, rot_q: int = 0) -> int:
	if mat_id <= 0:
		return 0
	var m := clampi(mat_id, 1, MAX_VOXEL_MAT_ID)
	var sh := clampi(shape_id, 0, 4)
	var rq := posmod(rot_q, 4)
	if sh in [SHAPE_BOX, SHAPE_CYL]:
		rq = 0
	return (m & 0x3F) | ((sh & 0x07) << 6) | ((rq & 0x03) << 9)


static func unpack_mat(cell: int) -> int:
	return cell & 0x3F


static func unpack_shape(cell: int) -> int:
	return (cell >> 6) & 0x07


static func unpack_rot(cell: int) -> int:
	return (cell >> 9) & 0x03


static func is_glaze_pack_material(mat_id: int) -> bool:
	return mat_id >= MAT_GLAZE_DRIFT and mat_id <= MAT_GLAZE_TEAL


static func grid_uses_glaze_pack(grid: PackedInt32Array) -> bool:
	for i in range(grid.size()):
		var v := int(grid[i])
		if v > 0 and is_glaze_pack_material(unpack_mat(v)):
			return true
	return false


static func get_available_materials(glaze_unlocked: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for md in VOXEL_MATERIALS:
		out.append(md)
	if glaze_unlocked:
		for gmd in GLAZE_PACK_MATERIALS:
			out.append(gmd)
	return out


static func get_material_def(mat_id: int) -> Dictionary:
	if mat_id in [MAT_FUNC_SIGN, MAT_FUNC_PLANT]:
		return VOXEL_MATERIALS[13 if mat_id == MAT_FUNC_SIGN else 14]
	if mat_id >= 1 and mat_id <= MAT_FUNC_LIGHT:
		return VOXEL_MATERIALS[mat_id - 1]
	if is_glaze_pack_material(mat_id):
		return GLAZE_PACK_MATERIALS[mat_id - MAT_GLAZE_DRIFT]
	return VOXEL_MATERIALS[0]


static func get_shape_def(shape_id: int) -> Dictionary:
	if shape_id >= 0 and shape_id < VOXEL_SHAPES.size():
		return VOXEL_SHAPES[shape_id]
	return VOXEL_SHAPES[0]


static func canvas_dim(dim: int) -> int:
	return 16 if dim == 16 else (DIM_LARGE if dim == 12 else DIM_SMALL)


static func studio_cell_m(dim: int) -> float:
	return 0.16 if dim == 16 else (0.15 if dim == 12 else 0.14)


static func active_z_limit(dim: int, mount_mode: String) -> int:
	if mount_mode == "wall":
		return mini(dim, WALL_MAX_Z_CELLS)
	return 8 if dim == 16 else dim


static func vox_idx_dim(x: int, y: int, z: int, dim: int) -> int:
	return y * dim * dim + z * dim + x


static func in_studio_bounds(c: Vector3i, dim: int, mount_mode: String = "ground") -> bool:
	var z_lim := active_z_limit(dim, mount_mode)
	return c.x >= 0 and c.x < dim and c.y >= 0 and c.y < dim and c.z >= 0 and c.z < z_lim


static func make_empty_grid(dim: int = DIM_SMALL) -> PackedInt32Array:
	var d := canvas_dim(dim)
	var g := PackedInt32Array()
	g.resize(d * d * d)
	g.fill(0)
	return g


static func count_filled_cells(grid: PackedInt32Array) -> int:
	var n := 0
	for i in range(grid.size()):
		if grid[i] > 0:
			n += 1
	return n


static func resize_grid_preserving_center(src: PackedInt32Array, src_dim: int, dst_dim: int, mount_mode: String = "ground") -> PackedInt32Array:
	if src_dim == dst_dim and src.size() == dst_dim * dst_dim * dst_dim:
		return src.duplicate()
	var dst := make_empty_grid(dst_dim)
	if src.size() != src_dim * src_dim * src_dim:
		return dst
	var off_xz := int(floor(float(dst_dim - src_dim) * 0.5))
	var z_lim := active_z_limit(dst_dim, mount_mode)
	for y in range(src_dim):
		if y >= dst_dim:
			continue
		for z in range(src_dim):
			var dz := z if mount_mode == "wall" else (z + floori((z_lim - active_z_limit(src_dim, mount_mode)) * 0.5))
			if dz < 0 or dz >= z_lim:
				continue
			for x in range(src_dim):
				var v := src[vox_idx_dim(x, y, z, src_dim)]
				if v <= 0:
					continue
				var dx := x + off_xz
				if dx >= 0 and dx < dst_dim:
					dst[vox_idx_dim(dx, y, dz, dst_dim)] = v
	return dst


static func clamp_grid_to_mount(src: PackedInt32Array, dim: int, mount_mode: String) -> PackedInt32Array:
	if src.size() != dim * dim * dim:
		return make_empty_grid(dim)
	var out := src.duplicate()
	if mount_mode != "wall":
		return out
	# Shift occupied voxels back toward iz=0 wall plane before clamping to WALL_MAX_Z_CELLS so nothing vanishes unexpectedly!
	var min_z := dim
	for y in range(dim):
		for z in range(dim):
			for x in range(dim):
				if out[vox_idx_dim(x, y, z, dim)] > 0:
					min_z = mini(min_z, z)
	if min_z > 0 and min_z < dim:
		var shifted := make_empty_grid(dim)
		for y in range(dim):
			for z in range(min_z, dim):
				var nz := z - min_z
				if nz >= WALL_MAX_Z_CELLS:
					continue
				for x in range(dim):
					shifted[vox_idx_dim(x, y, nz, dim)] = out[vox_idx_dim(x, y, z, dim)]
		return shifted
	for y in range(dim):
		for z in range(WALL_MAX_Z_CELLS, dim):
			for x in range(dim):
				out[vox_idx_dim(x, y, z, dim)] = 0
	return out


static func encode_grid_rle(grid: PackedInt32Array) -> String:
	if grid.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	var cur_v := int(grid[0])
	var run := 1
	for i in range(1, grid.size()):
		var v := int(grid[i])
		if v == cur_v:
			run += 1
		else:
			parts.append("%d:%x" % [run, cur_v])
			cur_v = v
			run = 1
	parts.append("%d:%x" % [run, cur_v])
	return ",".join(parts)


static func decode_grid_rle(rle: String, dim: int) -> PackedInt32Array:
	var d := canvas_dim(dim)
	var total := d * d * d
	var out := make_empty_grid(d)
	var clean := rle.strip_edges()
	if clean.is_empty():
		return out
	var cursor := 0
	for seg in clean.split(",", false):
		if cursor >= total:
			break
		var kv := seg.split(":", false)
		if kv.size() != 2:
			continue
		var cnt := maxi(0, int(kv[0]))
		var hex_s := String(kv[1]).strip_edges()
		var raw_val := hex_s.hex_to_int() if hex_s.is_valid_hex_number(false) else 0
		var safe_val := 0
		if raw_val > 0:
			safe_val = pack_voxel(unpack_mat(raw_val), unpack_shape(raw_val), unpack_rot(raw_val))
		var end_i := mini(total, cursor + cnt)
		for idx in range(cursor, end_i):
			out[idx] = safe_val
		cursor = end_i
	return out


static func mirror_rot_x(shape_id: int, rot_q: int) -> int:
	var rq := posmod(rot_q, 4)
	if shape_id == SHAPE_ARCH:
		if rq == 0: return 1
		if rq == 1: return 0
	elif shape_id in [SHAPE_WEDGE, SHAPE_NICHE]:
		if rq == 1: return 3
		if rq == 3: return 1
	return rq


static func mirror_rot_z(shape_id: int, rot_q: int) -> int:
	var rq := posmod(rot_q, 4)
	if shape_id == SHAPE_ARCH:
		if rq == 2: return 3
		if rq == 3: return 2
	elif shape_id in [SHAPE_WEDGE, SHAPE_NICHE]:
		if rq == 0: return 2
		if rq == 2: return 0
	return rq


static func resolve_symmetry_Placements(cell: Vector3i, mat_id: int, shape_id: int, rot_q: int, dim: int, sym_mode: int, mount_mode: String = "ground") -> Array[Dictionary]:
	## sym_mode: 0 = 单点, 1 = 左右镜像 (X), 2 = 四角对称 (XZ; in wall mode degrades cleanly to X)
	var out: Array[Dictionary] = []
	if not in_studio_bounds(cell, dim, mount_mode):
		return out
	var z_lim := active_z_limit(dim, mount_mode)
	var eff_sym := 1 if (sym_mode == 2 and mount_mode == "wall") else sym_mode
	var seen: Dictionary = {}
	var candidates: Array[Dictionary] = [
		{"cell": cell, "rot": posmod(rot_q, 4)},
	]
	if eff_sym >= 1:
		var mx := dim - 1 - cell.x
		candidates.append({"cell": Vector3i(mx, cell.y, cell.z), "rot": mirror_rot_x(shape_id, rot_q)})
	if eff_sym >= 2:
		var mz := z_lim - 1 - cell.z
		var mx2 := dim - 1 - cell.x
		candidates.append({"cell": Vector3i(cell.x, cell.y, mz), "rot": mirror_rot_z(shape_id, rot_q)})
		candidates.append({"cell": Vector3i(mx2, cell.y, mz), "rot": mirror_rot_z(shape_id, mirror_rot_x(shape_id, rot_q))})
	for cand in candidates:
		var cc: Vector3i = cand["cell"] as Vector3i
		if not in_studio_bounds(cc, dim, mount_mode):
			continue
		var k := "%d,%d,%d" % [cc.x, cc.y, cc.z]
		if seen.has(k):
			continue
		seen[k] = true
		var cr := int(cand["rot"])
		out.append({
			"cell": cc,
			"rot_q": cr,
			"packed": 0 if mat_id <= 0 else pack_voxel(mat_id, shape_id, cr),
		})
	return out


# ==============================================================================
# 2. Pure-Math 3D Amanatides & Woo Voxel DDA Raycaster & Tactile Studio Tools
# ==============================================================================
static func studio_grid_origin(dim: int, cell_m: float) -> Vector3:
	return Vector3(-float(dim) * 0.5 * cell_m, 0.0, -float(dim) * 0.5 * cell_m)


static func studio_cell_center(cell: Vector3i, dim: int) -> Vector3:
	var cm := studio_cell_m(dim)
	var org := studio_grid_origin(dim, cm)
	return org + Vector3((float(cell.x) + 0.5) * cm, (float(cell.y) + 0.5) * cm, (float(cell.z) + 0.5) * cm)


static func raycast_voxel_grid(
	grid: PackedInt32Array,
	dim: int,
	mount_mode: String,
	ray_origin: Vector3,
	ray_dir: Vector3
) -> Dictionary:
	## Pure-math 3D Amanatides & Woo DDA raycast against occupied voxels + reference floor/backplane.
	if ray_dir.length_squared() < 1e-9 or grid.size() != dim * dim * dim:
		return {"hit": false}
	var rd := ray_dir.normalized()
	var cm := studio_cell_m(dim)
	var org := studio_grid_origin(dim, cm)
	var z_lim := active_z_limit(dim, mount_mode)
	var ro_g := (ray_origin - org) / cm
	var box_max := Vector3(float(dim), float(dim), float(z_lim))

	# Slab intersection against [0, dim] x [0, dim] x [0, z_lim]
	var t_min := -1e9
	var t_max := 1e9
	var enter_axis := -1
	for ax in range(3):
		var o_a := ro_g[ax]
		var d_a := rd[ax]
		var b_hi := box_max[ax]
		if absf(d_a) < 1e-7:
			if o_a < 0.0 or o_a > b_hi:
				t_min = 1e9
				t_max = -1e9
				break
		else:
			var inv_d := 1.0 / d_a
			var t1 := (0.0 - o_a) * inv_d
			var t2 := (b_hi - o_a) * inv_d
			var t_near := minf(t1, t2)
			var t_far := maxf(t1, t2)
			if t_near > t_min:
				t_min = t_near
				enter_axis = ax
			if t_far < t_max:
				t_max = t_far

	if t_min <= t_max and t_max > 0.0:
		var t_start := maxf(0.0, t_min + 1e-4)
		var p_start := ro_g + rd * t_start
		var ix := clampi(int(floor(p_start.x)), 0, dim - 1)
		var iy := clampi(int(floor(p_start.y)), 0, dim - 1)
		var iz := clampi(int(floor(p_start.z)), 0, z_lim - 1)

		var step_x := 1 if rd.x >= 0.0 else -1
		var step_y := 1 if rd.y >= 0.0 else -1
		var step_z := 1 if rd.z >= 0.0 else -1

		var t_delta_x := (1.0 / absf(rd.x)) if absf(rd.x) > 1e-7 else 1e9
		var t_delta_y := (1.0 / absf(rd.y)) if absf(rd.y) > 1e-7 else 1e9
		var t_delta_z := (1.0 / absf(rd.z)) if absf(rd.z) > 1e-7 else 1e9

		var next_bx := float(ix + 1) if step_x > 0 else float(ix)
		var next_by := float(iy + 1) if step_y > 0 else float(iy)
		var next_bz := float(iz + 1) if step_z > 0 else float(iz)

		var t_max_x := t_start + ((next_bx - p_start.x) / rd.x) if absf(rd.x) > 1e-7 else 1e9
		var t_max_y := t_start + ((next_by - p_start.y) / rd.y) if absf(rd.y) > 1e-7 else 1e9
		var t_max_z := t_start + ((next_bz - p_start.z) / rd.z) if absf(rd.z) > 1e-7 else 1e9

		var normal := Vector3i.ZERO
		if enter_axis == 0:
			normal = Vector3i(-step_x, 0, 0)
		elif enter_axis == 1:
			normal = Vector3i(0, -step_y, 0)
		elif enter_axis == 2:
			normal = Vector3i(0, 0, -step_z)
		else:
			normal = Vector3i(0, 1, 0)

		var max_steps := dim * 4
		for _st in range(max_steps):
			if ix < 0 or ix >= dim or iy < 0 or iy >= dim or iz < 0 or iz >= z_lim:
				break
			var val := grid[vox_idx_dim(ix, iy, iz, dim)]
			if val > 0:
				var hit_vox := Vector3i(ix, iy, iz)
				var place_c := hit_vox + normal
				return {
					"hit": true,
					"kind": "voxel",
					"voxel": hit_vox,
					"normal": normal,
					"place_cell": place_c,
					"place_valid": in_studio_bounds(place_c, dim, mount_mode) and grid[vox_idx_dim(place_c.x, place_c.y, place_c.z, dim)] == 0,
					"packed": val,
				}
			if t_max_x < t_max_y and t_max_x < t_max_z:
				ix += step_x
				t_max_x += t_delta_x
				normal = Vector3i(-step_x, 0, 0)
			elif t_max_y < t_max_z:
				iy += step_y
				t_max_y += t_delta_y
				normal = Vector3i(0, -step_y, 0)
			else:
				iz += step_z
				t_max_z += t_delta_z
				normal = Vector3i(0, 0, -step_z)

	# Fallback reference planes: in wall mode intersect z=0 back wall first; otherwise intersect y=0 workbench floor!
	if mount_mode == "wall" and absf(rd.z) > 1e-6:
		var tw := (0.0 - ro_g.z) / rd.z
		if tw > 0.0:
			var pw := ro_g + rd * tw
			var wx := int(floor(pw.x))
			var wy := int(floor(pw.y))
			if wx >= 0 and wx < dim and wy >= 0 and wy < dim:
				var wc := Vector3i(wx, wy, 0)
				return {
					"hit": true,
					"kind": "wall",
					"voxel": Vector3i(-1, -1, -1),
					"normal": Vector3i(0, 0, 1),
					"place_cell": wc,
					"place_valid": grid[vox_idx_dim(wc.x, wc.y, wc.z, dim)] == 0,
					"packed": 0,
				}

	if absf(rd.y) > 1e-6:
		var tf := (0.0 - ro_g.y) / rd.y
		if tf > 0.0:
			var pf := ro_g + rd * tf
			var fx := int(floor(pf.x))
			var fz := int(floor(pf.z))
			if fx >= 0 and fx < dim and fz >= 0 and fz < z_lim:
				var fc := Vector3i(fx, 0, fz)
				return {
					"hit": true,
					"kind": "floor",
					"voxel": Vector3i(-1, -1, -1),
					"normal": Vector3i(0, 1, 0),
					"place_cell": fc,
					"place_valid": grid[vox_idx_dim(fc.x, fc.y, fc.z, dim)] == 0,
					"packed": 0,
				}
	return {"hit": false}


static func compute_3d_line_cells(c0: Vector3i, c1: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var dx := absi(c1.x - c0.x)
	var dy := absi(c1.y - c0.y)
	var dz := absi(c1.z - c0.z)
	var steps := maxi(dx, maxi(dy, dz))
	if steps <= 0:
		out.append(c0)
		return out
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var pt := Vector3i(
			int(round(lerpf(float(c0.x), float(c1.x), t))),
			int(round(lerpf(float(c0.y), float(c1.y), t))),
			int(round(lerpf(float(c0.z), float(c1.z), t)))
		)
		if out.is_empty() or out[out.size() - 1] != pt:
			out.append(pt)
	return out


static func apply_line_stroke(
	grid: PackedInt32Array,
	dim: int,
	mount_mode: String,
	c0: Vector3i,
	c1: Vector3i,
	mat_id: int,
	shape_id: int,
	rot_q: int,
	sym_mode: int
) -> int:
	var changed := 0
	var pts := compute_3d_line_cells(c0, c1)
	for pt in pts:
		var placements := resolve_symmetry_Placements(pt, mat_id, shape_id, rot_q, dim, sym_mode, mount_mode)
		for pl in placements:
			var cc: Vector3i = pl["cell"] as Vector3i
			var idx := vox_idx_dim(cc.x, cc.y, cc.z, dim)
			var nv := int(pl["packed"])
			if grid[idx] != nv:
				grid[idx] = nv
				changed += 1
	return changed


static func apply_pullblox_extrude(
	grid: PackedInt32Array,
	dim: int,
	mount_mode: String,
	seed_cell: Vector3i,
	face_normal: Vector3i,
	carve_inward: bool,
	sym_mode: int
) -> int:
	## coplanar-extrude (推拉方块) Coplanar 2D Silhouette Extruder / Chisel:
	## Finds connected coplanar cells sharing material with `seed_cell` on the plane perpendicular to `face_normal`
	## that are exposed on `face_normal`, and extrudes them +1 cell outward (or carves 1 layer inward).
	if not in_studio_bounds(seed_cell, dim, mount_mode) or face_normal == Vector3i.ZERO:
		return 0
	var seed_val := grid[vox_idx_dim(seed_cell.x, seed_cell.y, seed_cell.z, dim)]
	if seed_val <= 0:
		return 0
	var seed_mat := unpack_mat(seed_val)

	# Build 2 orthogonal tangent axes in the plane perpendicular to face_normal
	var tangents: Array[Vector3i] = []
	if face_normal.x == 0:
		tangents.append(Vector3i(1, 0, 0))
		tangents.append(Vector3i(-1, 0, 0))
	if face_normal.y == 0:
		tangents.append(Vector3i(0, 1, 0))
		tangents.append(Vector3i(0, -1, 0))
	if face_normal.z == 0:
		tangents.append(Vector3i(0, 0, 1))
		tangents.append(Vector3i(0, 0, -1))

	var visited: Dictionary = {}
	var queue: Array[Vector3i] = [seed_cell]
	var q_head := 0
	var region: Array[Vector3i] = []
	visited[seed_cell] = true
	while q_head < queue.size() and region.size() < 256:
		var cur: Vector3i = queue[q_head]
		q_head += 1
		region.append(cur)
		for tg in tangents:
			var nb := cur + tg
			if visited.has(nb) or not in_studio_bounds(nb, dim, mount_mode):
				continue
			var nb_v := grid[vox_idx_dim(nb.x, nb.y, nb.z, dim)]
			if nb_v <= 0 or unpack_mat(nb_v) != seed_mat:
				continue
			var front_nb := nb + face_normal
			var is_exposed := (not in_studio_bounds(front_nb, dim, mount_mode)) or grid[vox_idx_dim(front_nb.x, front_nb.y, front_nb.z, dim)] == 0
			if not is_exposed:
				continue
			visited[nb] = true
			queue.append(nb)

	var changed := 0
	for rc in region:
		var src_v := grid[vox_idx_dim(rc.x, rc.y, rc.z, dim)]
		var sm := unpack_mat(src_v)
		var sh := unpack_shape(src_v)
		var sr := unpack_rot(src_v)
		if carve_inward:
			var dels := resolve_symmetry_Placements(rc, 0, sh, sr, dim, sym_mode, mount_mode)
			for dl in dels:
				var dc: Vector3i = dl["cell"] as Vector3i
				var didx := vox_idx_dim(dc.x, dc.y, dc.z, dim)
				if grid[didx] != 0:
					grid[didx] = 0
					changed += 1
		else:
			var dst_c := rc + face_normal
			if not in_studio_bounds(dst_c, dim, mount_mode):
				continue
			var adds := resolve_symmetry_Placements(dst_c, sm, sh, sr, dim, sym_mode, mount_mode)
			for ad in adds:
				var ac: Vector3i = ad["cell"] as Vector3i
				var aidx := vox_idx_dim(ac.x, ac.y, ac.z, dim)
				if grid[aidx] == 0:
					grid[aidx] = int(ad["packed"])
					changed += 1
	return changed


static func apply_flood_paint(
	grid: PackedInt32Array,
	dim: int,
	mount_mode: String,
	seed_cell: Vector3i,
	new_mat_id: int
) -> int:
	## 6-connected 3D flood-fill paint bucket: recolors an entire connected component while preserving shapes & rotations!
	if new_mat_id <= 0 or not in_studio_bounds(seed_cell, dim, mount_mode):
		return 0
	var sidx := vox_idx_dim(seed_cell.x, seed_cell.y, seed_cell.z, dim)
	var old_val := grid[sidx]
	if old_val <= 0:
		return 0
	var target_mat := unpack_mat(old_val)
	if target_mat == new_mat_id:
		return 0
	var dirs: Array[Vector3i] = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	var visited: Dictionary = {seed_cell: true}
	var queue: Array[Vector3i] = [seed_cell]
	var q_head := 0
	var changed := 0
	while q_head < queue.size():
		var cur: Vector3i = queue[q_head]
		q_head += 1
		var cidx := vox_idx_dim(cur.x, cur.y, cur.z, dim)
		var cv := grid[cidx]
		grid[cidx] = pack_voxel(new_mat_id, unpack_shape(cv), unpack_rot(cv))
		changed += 1
		for dv in dirs:
			var nb := cur + dv
			if visited.has(nb) or not in_studio_bounds(nb, dim, mount_mode):
				continue
			var nv := grid[vox_idx_dim(nb.x, nb.y, nb.z, dim)]
			if nv > 0 and unpack_mat(nv) == target_mat:
				visited[nb] = true
				queue.append(nb)
	return changed


static func nudge_grid_lossless(grid: PackedInt32Array, dim: int, mount_mode: String, delta: Vector3i) -> Dictionary:
	if delta == Vector3i.ZERO or grid.size() != dim * dim * dim:
		return {"ok": false, "reason": "zero_delta", "grid": grid}
	var z_lim := active_z_limit(dim, mount_mode)
	for y in range(dim):
		for z in range(z_lim):
			for x in range(dim):
				if grid[vox_idx_dim(x, y, z, dim)] > 0:
					var nx := x + delta.x
					var ny := y + delta.y
					var nz := z + delta.z
					if nx < 0 or nx >= dim or ny < 0 or ny >= dim or nz < 0 or nz >= z_lim:
						return {"ok": false, "reason": "edge_blocked", "grid": grid}
	var dst := make_empty_grid(dim)
	for y in range(dim):
		for z in range(z_lim):
			for x in range(dim):
				var v := grid[vox_idx_dim(x, y, z, dim)]
				if v > 0:
					dst[vox_idx_dim(x + delta.x, y + delta.y, z + delta.z, dim)] = v
	return {"ok": true, "grid": dst}


# ==============================================================================
# 3. Pocket Flower Scanner (for Functional 花簇格 Blossom Color Pairing)
# ==============================================================================
static func scan_pocket_flowers(pockets: IslePocketsScript, db: IsleContentDBScript, helper_pockets: IslePocketsScript = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"id": "", "name": "翠叶原色", "ramp": "foliage_meadow", "hex": "#75A958"}]
	if pockets == null or db == null:
		return out
	var seen: Dictionary = {}
	for si in range(pockets.slots.size()):
		if pockets.is_slot_protected(si, true):
			continue
		var sd := pockets.get_slot(si)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if seen.has(iid):
			continue
		var idef := db.get_item(iid)
		var tags_a: Array = idef.get("tags", []) as Array
		if String(idef.get("category", "")) == "flower" or tags_a.has("flower") or iid == "flower_lily_of_valley":
			seen[iid] = true
			var fcol := String(idef.get("flower_color", ""))
			var hex_s := String(idef.get("color", "#DE6C5A"))
			out.append({
				"id": iid,
				"name": db.get_item_name(iid),
				"ramp": _flower_color_to_ramp(fcol, hex_s),
				"hex": hex_s,
			})
	var eff_helper: IslePocketsScript = helper_pockets if (helper_pockets != null and helper_pockets != pockets) else null
	if eff_helper != null:
		for hi in range(eff_helper.slots.size()):
			var hsd := eff_helper.peek_slot(hi)
			if not IsleDiyScript.is_helper_slot_usable(hsd, db, hi == eff_helper.equipped_slot):
				continue
			var hiid := String(hsd.get("id", ""))
			if seen.has(hiid):
				continue
			var hidef := db.get_item(hiid)
			var htags: Array = hidef.get("tags", []) as Array
			if String(hidef.get("category", "")) == "flower" or htags.has("flower"):
				seen[hiid] = true
				var hfcol := String(hidef.get("flower_color", ""))
				var hhex := String(hidef.get("color", "#DE6C5A"))
				out.append({
					"id": hiid,
					"name": db.get_item_name(hiid),
					"ramp": _flower_color_to_ramp(hfcol, hhex),
					"hex": hhex,
				})
	return out


static func _flower_color_to_ramp(flower_color: String, hex_fallback: String) -> String:
	match flower_color.strip_edges().to_lower():
		"red", "pink": return "fabric_coral"
		"yellow", "gold", "orange": return "fabric_ochre"
		"white", "cream": return "wall_cream"
		"purple": return "roof_lavender"
		"blue": return "wall_sky"
		"black": return "roof_berry_red"
		"green": return "foliage_meadow"
	if "D8" in hex_fallback or "E5" in hex_fallback:
		return "fabric_coral"
	return "foliage_flower"


static func _resolve_flora_ramp(flower_id: String, db: IsleContentDBScript) -> String:
	if flower_id.is_empty() or db == null:
		return "foliage_meadow"
	var idef := db.get_item(flower_id)
	if idef.is_empty():
		return "foliage_flower"
	return _flower_color_to_ramp(String(idef.get("flower_color", "")), String(idef.get("color", "#DE6C5A")))


# ==============================================================================
# 4. 5-Shape Greedy Mesh Compiler + Functional Soul-Voxel Physics Analyzer
# ==============================================================================
static func _compile_voxel_assembly_internal(
	grid: PackedInt32Array,
	dim: int,
	mount_mode: String,
	flower_id: String,
	db: IsleContentDBScript,
	auto_center: bool,
	enforce_prim_cap: bool = true
) -> Dictionary:
	var z_lim := active_z_limit(dim, mount_mode)
	var min_ix := dim; var max_ix := -1
	var min_iy := dim; var max_iy := -1
	var min_iz := z_lim; var max_iz := -1
	var filled_n := 0
	var mat_counts: Dictionary = {}
	var mat_hist: Dictionary = {}
	var dominant_hex := "#C8965E"
	var best_mat_cnt := -1

	for y in range(dim):
		for z in range(z_lim):
			for x in range(dim):
				var v := grid[vox_idx_dim(x, y, z, dim)]
				if v <= 0:
					continue
				filled_n += 1
				min_ix = mini(min_ix, x); max_ix = maxi(max_ix, x)
				min_iy = mini(min_iy, y); max_iy = maxi(max_iy, y)
				min_iz = mini(min_iz, z); max_iz = maxi(max_iz, z)
				var mid := unpack_mat(v)
				var mdef := get_material_def(mid)
				var mk := String(mdef.get("mat", "wood_normal"))
				mat_counts[mk] = int(mat_counts.get(mk, 0)) + 1
				mat_hist[mid] = int(mat_hist.get(mid, 0)) + 1
				if int(mat_hist[mid]) > best_mat_cnt:
					best_mat_cnt = int(mat_hist[mid])
					dominant_hex = String(mdef.get("hex", "#C8965E"))

	if filled_n <= 0:
		return {"ok": false, "reason": "voxel_empty", "filled_count": 0}

	var is_wall := (mount_mode == "wall")
	var cm := studio_cell_m(dim)
	var cell_x := cm
	var cell_y := cm
	var cell_z := cm
	var span_z_cells := max_iz - min_iz + 1
	if is_wall and auto_center and float(span_z_cells) * cell_z > 0.48:
		cell_z = maxf(0.075, 0.48 / float(maxi(1, span_z_cells)))

	var mid_x := float(min_ix + max_ix + 1) * 0.5 if auto_center else float(dim) * 0.5
	var base_y := float(min_iy) if auto_center else 0.0
	var mid_z := float(min_iz + max_iz + 1) * 0.5 if auto_center else float(dim) * 0.5

	var flora_ramp := _resolve_flora_ramp(flower_id, db)
	var visited := PackedByteArray()
	visited.resize(dim * dim * dim)
	visited.fill(0)

	var prims: Array[Dictionary] = []
	var has_plant_vox := false
	var lamp_clusters: Array[Vector3] = []
	var lamp_weights: Array[float] = []

	for y0 in range(min_iy, max_iy + 1):
		for z0 in range(min_iz, max_iz + 1):
			for x0 in range(min_ix, max_ix + 1):
				var idx0 := vox_idx_dim(x0, y0, z0, dim)
				if int(visited[idx0]) != 0:
					continue
				var v0 := grid[idx0]
				if v0 <= 0:
					continue
				var mat_id := unpack_mat(v0)
				var shape_id := unpack_shape(v0)
				var rot_q := unpack_rot(v0)
				var mdef := get_material_def(mat_id)
				var rmp := flora_ramp if mat_id == MAT_FUNC_PLANT else String(mdef["ramp"])
				var slot_s := String(mdef["slot"])

				var x1 := x0
				var y1 := y0
				var z1 := z0

				if mat_id == MAT_FUNC_PLANT:
					# Foliage merges in 3D clusters into lush wind-swaying organic puffs
					while x1 + 1 <= max_ix and int(visited[vox_idx_dim(x1 + 1, y0, z0, dim)]) == 0 and unpack_mat(grid[vox_idx_dim(x1 + 1, y0, z0, dim)]) == MAT_FUNC_PLANT:
						x1 += 1
					var can_fz := true
					while can_fz and z1 + 1 <= max_iz:
						for tx in range(x0, x1 + 1):
							var ti := vox_idx_dim(tx, y0, z1 + 1, dim)
							if int(visited[ti]) != 0 or unpack_mat(grid[ti]) != MAT_FUNC_PLANT:
								can_fz = false; break
						if can_fz:
							z1 += 1
					var can_fy := true
					while can_fy and y1 + 1 <= max_iy:
						for tz in range(z0, z1 + 1):
							for tx in range(x0, x1 + 1):
								var ti2 := vox_idx_dim(tx, y1 + 1, tz, dim)
								if int(visited[ti2]) != 0 or unpack_mat(grid[ti2]) != MAT_FUNC_PLANT:
									can_fy = false; break
							if not can_fy:
								break
						if can_fy:
							y1 += 1
				elif shape_id == SHAPE_BOX or mat_id == MAT_FUNC_LIGHT:
					# 3D X-Z-Y greedy box merge -> seamless chamfered carpenter planks & beams
					while x1 + 1 <= max_ix and int(visited[vox_idx_dim(x1 + 1, y0, z0, dim)]) == 0 and grid[vox_idx_dim(x1 + 1, y0, z0, dim)] == v0:
						x1 += 1
					var can_z := true
					while can_z and z1 + 1 <= max_iz:
						for tx in range(x0, x1 + 1):
							var ti := vox_idx_dim(tx, y0, z1 + 1, dim)
							if int(visited[ti]) != 0 or grid[ti] != v0:
								can_z = false; break
						if can_z:
							z1 += 1
					var can_y := true
					while can_y and y1 + 1 <= max_iy:
						for tz in range(z0, z1 + 1):
							for tx in range(x0, x1 + 1):
								var ti2 := vox_idx_dim(tx, y1 + 1, tz, dim)
								if int(visited[ti2]) != 0 or grid[ti2] != v0:
									can_y = false; break
							if not can_y:
								break
						if can_y:
							y1 += 1
				elif shape_id == SHAPE_CYL:
					# 1D vertical Y-column merge -> turned wooden legs, spindles & pillars
					while y1 + 1 <= max_iy and int(visited[vox_idx_dim(x0, y1 + 1, z0, dim)]) == 0 and grid[vox_idx_dim(x0, y1 + 1, z0, dim)] == v0:
						y1 += 1
				elif shape_id == SHAPE_WEDGE:
					# 1D ridge merge perpendicular to slope direction -> continuous pitched roofs & slanted backrests
					if rot_q in [0, 2]:
						while x1 + 1 <= max_ix and int(visited[vox_idx_dim(x1 + 1, y0, z0, dim)]) == 0 and grid[vox_idx_dim(x1 + 1, y0, z0, dim)] == v0:
							x1 += 1
					else:
						while z1 + 1 <= max_iz and int(visited[vox_idx_dim(x0, y0, z1 + 1, dim)]) == 0 and grid[vox_idx_dim(x0, y0, z1 + 1, dim)] == v0:
							z1 += 1
				elif shape_id == SHAPE_ARCH:
					# 1D barrel-vault depth merge perpendicular to arch curve plane
					if rot_q in [0, 1]:
						while z1 + 1 <= max_iz and int(visited[vox_idx_dim(x0, y0, z1 + 1, dim)]) == 0 and grid[vox_idx_dim(x0, y0, z1 + 1, dim)] == v0:
							z1 += 1
					else:
						while x1 + 1 <= max_ix and int(visited[vox_idx_dim(x1 + 1, y0, z0, dim)]) == 0 and grid[vox_idx_dim(x1 + 1, y0, z0, dim)] == v0:
							x1 += 1
				elif shape_id == SHAPE_NICHE:
					# Merge horizontally along open-face width & depth -> wide open shelf cubbies or deep drawer boxes
					if rot_q in [0, 2]:
						while x1 + 1 <= max_ix and int(visited[vox_idx_dim(x1 + 1, y0, z0, dim)]) == 0 and grid[vox_idx_dim(x1 + 1, y0, z0, dim)] == v0:
							x1 += 1
					else:
						while z1 + 1 <= max_iz and int(visited[vox_idx_dim(x0, y0, z1 + 1, dim)]) == 0 and grid[vox_idx_dim(x0, y0, z1 + 1, dim)] == v0:
							z1 += 1

				for ty in range(y0, y1 + 1):
					for tz in range(z0, z1 + 1):
						for tx in range(x0, x1 + 1):
							visited[vox_idx_dim(tx, ty, tz, dim)] = 1

				var sx := float(x1 - x0 + 1) * cell_x
				var sy := float(y1 - y0 + 1) * cell_y
				var sz := float(z1 - z0 + 1) * cell_z
				var cx := (float(x0 + x1 + 1) * 0.5 - mid_x) * cell_x
				var cy := (float(y0 + y1 + 1) * 0.5 - base_y) * cell_y
				var cz := (float(z0 + z1 + 1) * 0.5 - mid_z) * cell_z

				if mat_id == MAT_FUNC_PLANT:
					has_plant_vox = true
					prims.append({
						"kind": "foliage_puff",
						"radii": [snappedf(maxf(0.068, sx * 0.55), 0.005), snappedf(maxf(0.068, sy * 0.54), 0.005), snappedf(maxf(0.068, sz * 0.55), 0.005)],
						"pos": [snappedf(cx, 0.005), snappedf(cy, 0.005), snappedf(cz, 0.005)],
						"ramp": rmp,
						"slot": "foliage",
					})
				elif mat_id == MAT_FUNC_LIGHT:
					prims.append({
						"kind": "chamfer_box",
						"size": [snappedf(sx, 0.005), snappedf(sy, 0.005), snappedf(sz, 0.005)],
						"pos": [snappedf(cx, 0.005), snappedf(cy, 0.005), snappedf(cz, 0.005)],
						"ramp": rmp,
						"slot": "glass",
						"step_col": 0,
						"bevel": 0.016,
					})
					var vol_l := float((x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1))
					lamp_clusters.append(Vector3(cx, cy, cz))
					lamp_weights.append(vol_l)
				elif shape_id == SHAPE_CYL:
					var rad := snappedf(maxf(0.036, minf(cell_x, cell_z) * 0.45), 0.004)
					var y_bot := (float(y0) - base_y) * cell_y
					var y_top := (float(y1 + 1) - base_y) * cell_y
					prims.append({
						"kind": "limb",
						"r_bot": rad,
						"r_top": rad,
						"p0": [snappedf(cx, 0.005), snappedf(y_bot, 0.005), snappedf(cz, 0.005)],
						"p1": [snappedf(cx, 0.005), snappedf(y_top, 0.005), snappedf(cz, 0.005)],
						"ramp": rmp,
						"sides": 10,
					})
				elif shape_id == SHAPE_WEDGE:
					var s_dir := "+z"
					match rot_q:
						1: s_dir = "+x"
						2: s_dir = "-z"
						3: s_dir = "-x"
					prims.append({
						"kind": "wedge",
						"size": [snappedf(sx, 0.005), snappedf(sy, 0.005), snappedf(sz, 0.005)],
						"pos": [snappedf(cx, 0.005), snappedf(cy, 0.005), snappedf(cz, 0.005)],
						"slope_dir": s_dir,
						"top_ratio": 0.14,
						"ramp": rmp,
					})
				elif shape_id == SHAPE_ARCH:
					var x_min_m := (float(x0) - mid_x) * cell_x
					var x_max_m := (float(x1 + 1) - mid_x) * cell_x
					var y_min_m := (float(y0) - base_y) * cell_y
					var z_min_m := (float(z0) - mid_z) * cell_z
					var z_max_m := (float(z1 + 1) - mid_z) * cell_z
					var rt_a := snappedf(maxf(0.065, minf(cell_x, cell_y) * 0.58), 0.004)
					if rot_q == 0:
						prims.append({
							"kind": "arch",
							"span": snappedf(sx * 2.0, 0.005),
							"rise": snappedf(sy, 0.005),
							"depth": snappedf(maxf(0.065, sz), 0.005),
							"radial_t": rt_a,
							"pos": [snappedf(x_max_m, 0.005), snappedf(y_min_m, 0.005), snappedf(cz, 0.005)],
							"start_deg": 90.0,
							"end_deg": 180.0,
							"segments": 7,
							"no_collider": true,
							"ramp": rmp,
						})
					elif rot_q == 1:
						prims.append({
							"kind": "arch",
							"span": snappedf(sx * 2.0, 0.005),
							"rise": snappedf(sy, 0.005),
							"depth": snappedf(maxf(0.065, sz), 0.005),
							"radial_t": rt_a,
							"pos": [snappedf(x_min_m, 0.005), snappedf(y_min_m, 0.005), snappedf(cz, 0.005)],
							"start_deg": 0.0,
							"end_deg": 90.0,
							"segments": 7,
							"no_collider": true,
							"ramp": rmp,
						})
					elif rot_q == 2:
						prims.append({
							"kind": "arch",
							"span": snappedf(maxf(0.20, sz * 2.0), 0.005),
							"rise": snappedf(sy, 0.005),
							"depth": snappedf(maxf(0.065, sx), 0.005),
							"radial_t": rt_a,
							"pos": [snappedf(cx, 0.005), snappedf(y_min_m, 0.005), snappedf(z_max_m, 0.005)],
							"rot_deg": [0.0, 90.0, 0.0],
							"start_deg": 0.0,
							"end_deg": 90.0,
							"segments": 7,
							"no_collider": true,
							"ramp": rmp,
						})
					else:
						prims.append({
							"kind": "arch",
							"span": snappedf(maxf(0.20, sz * 2.0), 0.005),
							"rise": snappedf(sy, 0.005),
							"depth": snappedf(maxf(0.065, sx), 0.005),
							"radial_t": rt_a,
							"pos": [snappedf(cx, 0.005), snappedf(y_min_m, 0.005), snappedf(z_min_m, 0.005)],
							"rot_deg": [0.0, 90.0, 0.0],
							"start_deg": 90.0,
							"end_deg": 180.0,
							"segments": 7,
							"no_collider": true,
							"ramp": rmp,
						})
				elif shape_id == SHAPE_NICHE:
					var oface := "+z"
					match rot_q:
						1: oface = "+x"
						2: oface = "-z"
						3: oface = "-x"
					prims.append({
						"kind": "hollow_box",
						"size": [snappedf(maxf(0.14, sx), 0.005), snappedf(maxf(0.14, sy), 0.005), snappedf(maxf(0.14, sz), 0.005)],
						"pos": [snappedf(cx, 0.005), snappedf(cy, 0.005), snappedf(cz, 0.005)],
						"wall_t": 0.064,
						"floor_t": 0.064,
						"open_face": oface,
						"bevel": 0.014,
						"ramp": rmp,
					})
				else:
					var p_box := {
						"kind": "chamfer_box",
						"size": [snappedf(sx, 0.005), snappedf(sy, 0.005), snappedf(sz, 0.005)],
						"pos": [snappedf(cx, 0.005), snappedf(cy, 0.005), snappedf(cz, 0.005)],
						"ramp": rmp,
						"bevel": 0.020,
					}
					if slot_s != "palette":
						p_box["slot"] = slot_s
					prims.append(p_box)

	# Hard primitive budget cap: reject > 72 prims explicitly instead of silently truncating while charging full cost!
	var raw_prim_count := prims.size()
	var over_prim_budget := raw_prim_count > MAX_WOODCRAFT_PRIMS
	if over_prim_budget and enforce_prim_cap:
		return {
			"ok": false,
			"reason": "voxel_budget_exceeded",
			"filled_count": filled_n,
			"prim_count": raw_prim_count,
			"max_prims": MAX_WOODCRAFT_PRIMS,
		}

	# === Functional Soul-Voxel World Physics Extraction ===
	var sockets: Array[Dictionary] = []
	var surface_planes: Array[Dictionary] = []
	var lights: Array[Dictionary] = []
	var tags_out: Array[String] = []
	var surface_y := 0.0

	# 1. 暖灯格 -> 1 or 2 clustered night OmniLight3D defs + "light" tag
	if not lamp_clusters.is_empty():
		if lamp_clusters.size() == 1:
			var lp0 := lamp_clusters[0]
			lights.append({
				"mode": "night",
				"color": "#FFD59A",
				"energy": 1.0,
				"range": 4.4,
				"offset": [snappedf(lp0.x, 0.01), snappedf(maxf(0.18, lp0.y), 0.01), snappedf(lp0.z, 0.01)],
			})
		else:
			# Split into left/right (or low/high) pair if far apart, otherwise weighted centroid
			var w_tot := 0.0
			var c_all := Vector3.ZERO
			for li in range(lamp_clusters.size()):
				w_tot += lamp_weights[li]
				c_all += lamp_clusters[li] * lamp_weights[li]
			c_all /= maxf(1.0, w_tot)
			var max_d := 0.0
			var far_a := lamp_clusters[0]
			for lp in lamp_clusters:
				var d := lp.distance_to(c_all)
				if d > max_d:
					max_d = d
					far_a = lp
			if max_d >= 0.34:
				var sum_a := Vector3.ZERO; var wa := 0.0
				var sum_b := Vector3.ZERO; var wb := 0.0
				for li2 in range(lamp_clusters.size()):
					var p2 := lamp_clusters[li2]
					var w2_l := lamp_weights[li2]
					if (p2 - c_all).dot(far_a - c_all) >= 0.0:
						sum_a += p2 * w2_l; wa += w2_l
					else:
						sum_b += p2 * w2_l; wb += w2_l
				if wa > 0.0:
					var la := sum_a / wa
					lights.append({"mode": "night", "color": "#FFD59A", "energy": 0.92, "range": 4.2, "offset": [snappedf(la.x, 0.01), snappedf(maxf(0.18, la.y), 0.01), snappedf(la.z, 0.01)]})
				if wb > 0.0:
					var lb := sum_b / wb
					lights.append({"mode": "night", "color": "#FFD59A", "energy": 0.92, "range": 4.2, "offset": [snappedf(lb.x, 0.01), snappedf(maxf(0.18, lb.y), 0.01), snappedf(lb.z, 0.01)]})
			else:
				lights.append({
					"mode": "night",
					"color": "#FFD59A",
					"energy": 1.02,
					"range": 4.5,
					"offset": [snappedf(c_all.x, 0.01), snappedf(maxf(0.18, c_all.y), 0.01), snappedf(c_all.z, 0.01)],
				})
		tags_out.append("light")

	# 2. 坐垫格 -> Connected horizontal cushion pads with >=3 empty headroom cells -> 1..3 real seat sockets!
	if not is_wall:
		var seat_vis: Dictionary = {}
		for y in range(min_iy, max_iy + 1):
			var seat_top_m := float(y + 1 - int(base_y)) * cell_y
			if seat_top_m < 0.22 or seat_top_m > 1.16:
				continue
			for z in range(min_iz, max_iz + 1):
				for x in range(min_ix, max_ix + 1):
					var k0 := Vector3i(x, y, z)
					if seat_vis.has(k0) or unpack_mat(grid[vox_idx_dim(x, y, z, dim)]) != MAT_FUNC_SEAT:
						continue
					if not _has_vertical_headroom(grid, dim, x, y, z, 3):
						continue
					# Flood-fill connected cushion pad on layer y
					var comp: Array[Vector3i] = []
					var comp_set: Dictionary = {}
					var q: Array[Vector3i] = [k0]
					var q_head := 0
					seat_vis[k0] = true
					var c_min_x := x; var c_max_x := x
					var c_min_z := z; var c_max_z := z
					while q_head < q.size():
						var cur_s: Vector3i = q[q_head]
						q_head += 1
						comp.append(cur_s)
						comp_set[Vector2i(cur_s.x, cur_s.z)] = true
						c_min_x = mini(c_min_x, cur_s.x); c_max_x = maxi(c_max_x, cur_s.x)
						c_min_z = mini(c_min_z, cur_s.z); c_max_z = maxi(c_max_z, cur_s.z)
						for d2v: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
							var nb: Vector3i = cur_s + d2v
							if seat_vis.has(nb) or nb.x < min_ix or nb.x > max_ix or nb.z < min_iz or nb.z > max_iz:
								continue
							if unpack_mat(grid[vox_idx_dim(nb.x, y, nb.z, dim)]) == MAT_FUNC_SEAT and _has_vertical_headroom(grid, dim, nb.x, y, nb.z, 3):
								seat_vis[nb] = true
								q.append(nb)
					if comp.size() < 2 or sockets.size() >= 4:
						continue
					var facing_d := _infer_cushion_facing_deg(grid, dim, comp, y)
					var span_xm := float(c_max_x - c_min_x + 1) * cell_x
					var span_zm := float(c_max_z - c_min_z + 1) * cell_z
					var mid_cx := (float(c_min_x + c_max_x + 1) * 0.5 - mid_x) * cell_x
					var mid_cz := (float(c_min_z + c_max_z + 1) * 0.5 - mid_z) * cell_z
					var along_x := (absf(facing_d) < 45.0 or absf(facing_d) > 135.0)
					var bench_span := span_xm if along_x else span_zm
					var n_seats := 2 if bench_span >= 0.84 else 1
					if bench_span >= 1.42:
						n_seats = 3
					for si in range(n_seats):
						if sockets.size() >= 4:
							break
						var t_s := 0.0 if n_seats == 1 else lerpf(-bench_span * 0.28, bench_span * 0.28, float(si) / float(n_seats - 1))
						var sx_off := mid_cx + (t_s if along_x else 0.0)
						var sz_off := mid_cz + (0.0 if along_x else t_s)
						# Snap L-shaped/cutout cushion seats strictly onto an occupied member cell so seats never float in air!
						var gx_s := int(floor(sx_off / cell_x + mid_x))
						var gz_s := int(floor(sz_off / cell_z + mid_z))
						if not comp_set.has(Vector2i(gx_s, gz_s)):
							var best_d2 := 1e12
							var best_sx := sx_off
							var best_sz := sz_off
							for mc in comp:
								var mcx := (float(mc.x) + 0.5 - mid_x) * cell_x
								var mcz := (float(mc.z) + 0.5 - mid_z) * cell_z
								var dd := (mcx - sx_off) * (mcx - sx_off) + (mcz - sz_off) * (mcz - sz_off)
								if dd < best_d2:
									best_d2 = dd
									best_sx = mcx
									best_sz = mcz
							sx_off = best_sx
							sz_off = best_sz
						sockets.append({
							"type": "seat",
							"offset": [snappedf(sx_off, 0.01), snappedf(seat_top_m, 0.01), snappedf(sz_off, 0.01)],
							"facing_deg": facing_d,
						})
		if not sockets.is_empty():
			tags_out.append("seat")

	# 3. 台面格 -> Largest-inscribed-rectangle decomposition per layer so obstacles (desk_lamp) & L-shape cutouts are NEVER bridged!
	if not is_wall:
		var bw_t := max_ix - min_ix + 1
		var bh_t := max_iz - min_iz + 1
		var avail_t := PackedByteArray()
		avail_t.resize(bw_t * bh_t)
		for y in range(min_iy, max_iy + 1):
			if surface_planes.size() >= 5:
				break
			var plane_y := float(y + 1 - int(base_y)) * cell_y
			if plane_y < 0.26 or plane_y > 1.65:
				continue
			avail_t.fill(0)
			var clear_cnt := 0
			for z in range(min_iz, max_iz + 1):
				var row_off := (z - min_iz) * bw_t
				for x in range(min_ix, max_ix + 1):
					if unpack_mat(grid[vox_idx_dim(x, y, z, dim)]) == MAT_FUNC_TABLE and _has_vertical_headroom(grid, dim, x, y, z, 2):
						avail_t[row_off + (x - min_ix)] = 1
						clear_cnt += 1
			if clear_cnt < 4:
				continue
			var rects := _extract_inscribed_surface_rects(avail_t, bw_t, bh_t, min_ix, min_iz, 5 - surface_planes.size())
			for r_cell in rects:
				if surface_planes.size() >= 5:
					break
				var p_min_x := (float(r_cell.position.x) - mid_x) * cell_x + 0.015
				var p_max_x := (float(r_cell.end.x) - mid_x) * cell_x - 0.015
				var p_min_z := (float(r_cell.position.y) - mid_z) * cell_z + 0.015
				var p_max_z := (float(r_cell.end.y) - mid_z) * cell_z - 0.015
				if p_max_x - p_min_x >= 0.22 and p_max_z - p_min_z >= 0.22:
					surface_planes.append({
						"id": "top" if surface_planes.is_empty() else ("tier_%d" % surface_planes.size()),
						"y": snappedf(plane_y, 0.005),
						"min_x": snappedf(p_min_x, 0.005),
						"max_x": snappedf(p_max_x, 0.005),
						"min_z": snappedf(p_min_z, 0.005),
						"max_z": snappedf(p_max_z, 0.005),
					})
					surface_y = maxf(surface_y, clampf(plane_y, 0.35, 1.65))
		if not surface_planes.is_empty():
			tags_out.append("table")

	# 4. 花簇格 -> "plant" tag (+ optional pocket flower material cost)
	if has_plant_vox:
		tags_out.append("plant")

	var ext_x := float(max_ix - min_ix + 1) * cell_x
	var ext_y := float(max_iy - min_iy + 1) * cell_y
	var ext_z := float(max_iz - min_iz + 1) * cell_z
	if mat_hist.has(MAT_FUNC_SIGN):
		tags_out.append("sign")
	if dim == 16 and not is_wall and ext_y >= 2.3 and ext_x >= 1.75:
		var clear := true
		var supports := 0
		for y in range(min_iy, max_iy + 1):
			for z in range(min_iz, max_iz + 1):
				for x in range(min_ix, max_ix + 1):
					if not grid[vox_idx_dim(x, y, z, dim)]:
						continue
					var dx := (x + 0.5 - mid_x) * cm
					if absf(dx) < 0.55 + cm / 2 and (y - min_iy) * cm < 2.15:
						clear = false
					if y == min_iy:
						supports |= 1 if dx < 0 else 2
		if clear and supports == 3:
			tags_out.append("arch")
	var is_tbl := tags_out.has("table")
	var has_seat := tags_out.has("seat")
	var place := "wall" if is_wall else ("surface" if (not is_tbl and not has_seat and maxf(ext_x, ext_z) <= 0.72 and ext_y <= 0.85) else "floor")
	var eff_mount := "wall" if place == "wall" else ("surface" if place == "surface" else "ground")

	var cost: Dictionary = {}
	for mk_k in mat_counts.keys():
		var vcnt := int(mat_counts[mk_k])
		cost[String(mk_k)] = clampi(int(ceil(float(vcnt) / 14.0)), 1, 10)
	if has_plant_vox and not flower_id.is_empty():
		cost[flower_id] = int(cost.get(flower_id, 0)) + 1
	if cost.is_empty():
		cost["wood_normal"] = 2

	return {
		"ok": true,
		"prims": prims,
		"sockets": sockets,
		"surface_planes": surface_planes,
		"surface_y": surface_y,
		"lights": lights,
		"tags": tags_out,
		"place": place,
		"mount": eff_mount,
		"is_surface_host": is_tbl,
		"dominant_hex": dominant_hex,
		"cost": cost,
		"filled_count": filled_n,
		"prim_count": raw_prim_count,
		"max_prims": MAX_WOODCRAFT_PRIMS,
		"over_budget": over_prim_budget,
		"extents": Vector3(ext_x, ext_y, ext_z),
	}


static func _extract_inscribed_surface_rects(avail: PackedByteArray, w: int, h: int, x_off: int, z_off: int, max_rects: int) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	if w < 2 or h < 2 or max_rects <= 0:
		return out
	var work := avail.duplicate()
	var hist := PackedInt32Array()
	hist.resize(w)
	while out.size() < max_rects:
		hist.fill(0)
		var best_area := 0
		var best_rect := Rect2i()
		for rz in range(h):
			var row_base := rz * w
			for rx in range(w):
				if int(work[row_base + rx]) != 0:
					hist[rx] += 1
				else:
					hist[rx] = 0
			for x0 in range(w):
				var min_h := hist[x0]
				if min_h < 2:
					continue
				for x1 in range(x0 + 1, w):
					if hist[x1] < min_h:
						min_h = hist[x1]
					if min_h < 2:
						break
					var rw := x1 - x0 + 1
					var area := rw * min_h
					if area > best_area:
						best_area = area
						best_rect = Rect2i(x0, rz - min_h + 1, rw, min_h)
		if best_area <= 0:
			break
		for cz_r in range(best_rect.position.y, best_rect.end.y):
			var rb := cz_r * w
			for cx_r in range(best_rect.position.x, best_rect.end.x):
				work[rb + cx_r] = 0
		out.append(Rect2i(x_off + best_rect.position.x, z_off + best_rect.position.y, best_rect.size.x, best_rect.size.y))
	return out


static func _has_vertical_headroom(grid: PackedInt32Array, dim: int, x: int, y: int, z: int, cells_needed: int) -> bool:
	for dy in range(1, cells_needed + 1):
		var ty := y + dy
		if ty < dim and grid[vox_idx_dim(x, ty, z, dim)] > 0:
			return false
	return true


static func _infer_cushion_facing_deg(grid: PackedInt32Array, dim: int, comp: Array[Vector3i], y: int) -> float:
	if y + 1 >= dim:
		return 0.0
	var back_nz := 0
	var back_pz := 0
	var back_nx := 0
	var back_px := 0
	for c in comp:
		if c.z - 1 >= 0 and grid[vox_idx_dim(c.x, y + 1, c.z - 1, dim)] > 0:
			back_nz += 1
		if c.z + 1 < dim and grid[vox_idx_dim(c.x, y + 1, c.z + 1, dim)] > 0:
			back_pz += 1
		if c.x - 1 >= 0 and grid[vox_idx_dim(c.x - 1, y + 1, c.z, dim)] > 0:
			back_nx += 1
		if c.x + 1 < dim and grid[vox_idx_dim(c.x + 1, y + 1, c.z, dim)] > 0:
			back_px += 1
	var best := maxi(maxi(back_nz, back_pz), maxi(back_nx, back_px))
	if best <= 0 or best == back_nz:
		return 0.0
	if best == back_pz:
		return 180.0
	if best == back_nx:
		return 90.0
	return -90.0


static func build_studio_stage_preview(
	grid: PackedInt32Array,
	dim: int,
	mount_mode: String,
	flower_id: String = "",
	db: IsleContentDBScript = null
) -> Dictionary:
	## Fast (<0.4 ms) live 3D editor preview in fixed studio grid coordinates so existing blocks NEVER jump while sculpting!
	var res := _compile_voxel_assembly_internal(grid, dim, mount_mode, flower_id, db, false, false)
	if not bool(res.get("ok", false)):
		return res
	var bp := {
		"id": "studio_live_preview",
		"name": "预览",
		"label": "预览",
		"category": "ugc_procedural",
		"archetype": "ugc_primitive_assembly",
		"source": "ugc_procedural",
		"mount": String(res["mount"]),
		"rotatable": String(res["place"]) != "wall",
		"glass_mode": "warm",
		"pixel_guard": true,
		"default_seed": 101,
		"primitives": res["prims"],
		"sockets": res["sockets"],
		"declarative_sockets": res["sockets"],
		"surface_planes": res["surface_planes"],
		"lights": res["lights"],
		"declarative_lights": res["lights"],
		"is_surface_host": bool(res["is_surface_host"]),
		"variants": {"default": {}},
	}
	res["bp"] = bp
	return res


static func compile_voxel_studio(
	catalog: ValleyCatalog,
	grid: PackedInt32Array,
	dim: int,
	mount_mode: String,
	raw_name: String,
	raw_author: String,
	flower_id: String = "",
	db: IsleContentDBScript = null
) -> Dictionary:
	## Full world-ready furniture compiler: auto-centers AABB on tile origin, grounds at Y=0, validates S0-S7 contracts.
	if catalog == null:
		return {"ok": false, "reason": "catalog_missing"}
	var expected := dim * dim * dim
	if dim not in [DIM_SMALL, DIM_LARGE, 16] or grid.size() != expected:
		return {"ok": false, "reason": "bad_grid_dim"}
	var asm := _compile_voxel_assembly_internal(grid, dim, mount_mode, flower_id, db, true, true)
	if not bool(asm.get("ok", false)):
		return asm
	var disp_name := sanitize_custom_name(raw_name, "手作木雕家具")
	var author_name := sanitize_custom_name(raw_author, "麦麦")
	var place := String(asm["place"])
	var eff_mount := String(asm["mount"])
	var is_tbl := bool(asm["is_surface_host"])
	var surface_y := float(asm["surface_y"])
	var prims: Array = asm["prims"] as Array
	var sockets: Array = asm["sockets"] as Array
	var surface_planes: Array = asm["surface_planes"] as Array
	var lights: Array = asm["lights"] as Array
	var tags_out: Array[String] = []
	for tv in (asm["tags"] as Array):
		tags_out.append(String(tv))

	var out := _finalize_ugc_payload(
		catalog,
		"vox",
		disp_name,
		author_name,
		eff_mount,
		place,
		is_tbl,
		surface_y,
		prims,
		sockets,
		surface_planes,
		lights,
		tags_out,
		String(asm["dominant_hex"]),
		asm["cost"] as Dictionary,
		asm.get("extents", Vector3.ONE) as Vector3
	)
	out["filled_count"] = int(asm["filled_count"])
	out["prim_count"] = int(asm["prim_count"])
	return out


static func _estimate_prims_aabb(prims: Array, fallback_extents: Vector3) -> Dictionary:
	var min_x := 1e9; var max_x := -1e9
	var min_y := 1e9; var max_y := -1e9
	var min_z := 1e9; var max_z := -1e9
	for pv in prims:
		if not (pv is Dictionary):
			continue
		var p := pv as Dictionary
		var kind := String(p.get("kind", ""))
		if kind == "limb":
			var p0: Array = p.get("p0", [0.0, 0.0, 0.0]) as Array
			var p1: Array = p.get("p1", [0.0, 0.0, 0.0]) as Array
			var r := maxf(float(p.get("r_bot", 0.04)), float(p.get("r_top", 0.04)))
			if p0.size() >= 3 and p1.size() >= 3:
				min_x = minf(min_x, minf(float(p0[0]), float(p1[0])) - r)
				max_x = maxf(max_x, maxf(float(p0[0]), float(p1[0])) + r)
				min_y = minf(min_y, minf(float(p0[1]), float(p1[1])))
				max_y = maxf(max_y, maxf(float(p0[1]), float(p1[1])))
				min_z = minf(min_z, minf(float(p0[2]), float(p1[2])) - r)
				max_z = maxf(max_z, maxf(float(p0[2]), float(p1[2])) + r)
		elif kind == "foliage_puff":
			var pos_f: Array = p.get("pos", [0.0, 0.0, 0.0]) as Array
			var rad_f: Array = p.get("radii", [0.08, 0.08, 0.08]) as Array
			if pos_f.size() >= 3 and rad_f.size() >= 3:
				min_x = minf(min_x, float(pos_f[0]) - float(rad_f[0]))
				max_x = maxf(max_x, float(pos_f[0]) + float(rad_f[0]))
				min_y = minf(min_y, float(pos_f[1]) - float(rad_f[1]))
				max_y = maxf(max_y, float(pos_f[1]) + float(rad_f[1]))
				min_z = minf(min_z, float(pos_f[2]) - float(rad_f[2]))
				max_z = maxf(max_z, float(pos_f[2]) + float(rad_f[2]))
		elif kind == "arch":
			var pos_a: Array = p.get("pos", [0.0, 0.0, 0.0]) as Array
			var span_a := float(p.get("span", 0.3)) * 0.5
			var rise_a := float(p.get("rise", 0.15))
			var dep_a := float(p.get("depth", 0.15)) * 0.5
			var rot_a: Array = p.get("rot_deg", [0.0, 0.0, 0.0]) as Array
			var rot_y := float(rot_a[1]) if rot_a.size() >= 2 else 0.0
			var hx_a := dep_a if absf(rot_y) > 45.0 else span_a
			var hz_a := span_a if absf(rot_y) > 45.0 else dep_a
			if pos_a.size() >= 3:
				min_x = minf(min_x, float(pos_a[0]) - hx_a)
				max_x = maxf(max_x, float(pos_a[0]) + hx_a)
				min_y = minf(min_y, float(pos_a[1]))
				max_y = maxf(max_y, float(pos_a[1]) + rise_a)
				min_z = minf(min_z, float(pos_a[2]) - hz_a)
				max_z = maxf(max_z, float(pos_a[2]) + hz_a)
		else:
			var pos_b: Array = p.get("pos", [0.0, 0.0, 0.0]) as Array
			var sz_b: Array = p.get("size", [0.14, 0.14, 0.14]) as Array
			if pos_b.size() >= 3 and sz_b.size() >= 3:
				min_x = minf(min_x, float(pos_b[0]) - float(sz_b[0]) * 0.5)
				max_x = maxf(max_x, float(pos_b[0]) + float(sz_b[0]) * 0.5)
				min_y = minf(min_y, float(pos_b[1]) - float(sz_b[1]) * 0.5)
				max_y = maxf(max_y, float(pos_b[1]) + float(sz_b[1]) * 0.5)
				min_z = minf(min_z, float(pos_b[2]) - float(sz_b[2]) * 0.5)
				max_z = maxf(max_z, float(pos_b[2]) + float(sz_b[2]) * 0.5)
	if min_x > max_x:
		var hx := fallback_extents.x * 0.5
		var hz := fallback_extents.z * 0.5
		return {"min": [-hx, 0.0, -hz], "max": [hx, fallback_extents.y, hz], "size": [fallback_extents.x, fallback_extents.y, fallback_extents.z]}
	var sx := maxf(fallback_extents.x, maxf(max_x - min_x, maxf(absf(min_x), absf(max_x)) * 2.0))
	var sy := maxf(fallback_extents.y, max_y - min_y)
	var sz := maxf(fallback_extents.z, maxf(max_z - min_z, maxf(absf(min_z), absf(max_z)) * 2.0))
	return {"min": [min_x, min_y, min_z], "max": [max_x, max_y, max_z], "size": [sx, sy, sz]}


static func compute_half_cell_footprint(aabb_dict: Dictionary, place: String) -> Array[int]:
	var sz_a: Array = aabb_dict.get("size", [1.0, 1.0, 1.0]) as Array
	var sx := float(sz_a[0]) if sz_a.size() >= 1 else 1.0
	var sz := float(sz_a[2]) if sz_a.size() >= 3 else 1.0
	var w2 := clampi(int(ceil(maxf(sx - 0.06, 0.45) / 0.5)), 1, 6)
	var d2 := clampi(int(ceil(maxf(sz - 0.06, 0.45) / 0.5)), 1, 6)
	if place == "wall":
		d2 = 1
	elif place == "surface":
		w2 = clampi(w2, 1, 3)
		d2 = clampi(d2, 1, 3)
	return [w2, d2]


static func _finalize_ugc_payload(
	catalog: ValleyCatalog,
	_kind_prefix: String,
	disp_name: String,
	author_name: String,
	mount_mode: String,
	place: String,
	is_tbl: bool,
	surface_y: float,
	prims: Array,
	sockets: Array,
	surface_planes: Array,
	lights: Array,
	tags_out: Array[String],
	dom_hex: String,
	cost: Dictionary,
	extents: Vector3 = Vector3.ONE
) -> Dictionary:
	var bp_probe := {
		"name": disp_name,
		"label": disp_name,
		"category": "ugc_procedural",
		"archetype": "ugc_primitive_assembly",
		"source": "ugc_procedural",
		"mount": mount_mode,
		"rotatable": (place != "wall"),
		"glass_mode": "warm",
		"pixel_guard": true,
		"default_seed": 101,
		"primitives": prims.duplicate(true),
		"sockets": sockets.duplicate(true),
		"declarative_sockets": sockets.duplicate(true),
		"surface_planes": surface_planes.duplicate(true),
		"lights": lights.duplicate(true),
		"declarative_lights": [],
		"is_surface_host": is_tbl,
		"variants": {"default": {}},
	}

	var aabb_d := _estimate_prims_aabb(prims, extents)
	var fp_arr := compute_half_cell_footprint(aabb_d, place)
	if tags_out.has("arch"):
		fp_arr.assign([4, 2])

	# Validate strictly through IsleUgcValidator S0-S7 (fail-closed: ZERO fallback bypass!).
	var val_args := {
		"name": disp_name,
		"place": place,
		"fp": fp_arr,
		"tags": tags_out,
		"blueprint": bp_probe,
	}
	var val_res := IsleUgcValidatorScript.validate(catalog, val_args)
	if not bool(val_res.get("ok", false)):
		return {
			"ok": false,
			"reason": String(val_res.get("reason", "ugc_validation_failed")),
			"detail": val_res,
			"cost": cost,
		}

	var tri_cnt := int(val_res.get("triangle_count", 0))
	if tri_cnt > MAX_WOODCRAFT_TRIANGLES:
		return {
			"ok": false,
			"reason": "ugc_triangle_budget_exceeded",
			"triangle_count": tri_cnt,
			"max_triangles": MAX_WOODCRAFT_TRIANGLES,
			"cost": cost,
		}

	# Keep clean_bp & bp_hash strictly immutable after validation so item_id <-> bp_hash NEVER diverges!
	var clean_bp := (val_res["bp"] as Dictionary).duplicate(true)
	var bp_hash := String(val_res["bp_hash"])
	return {
		"ok": true,
		"item_id": String(val_res["item_id"]),
		"bp_hash": bp_hash,
		"name": disp_name,
		"author_name": author_name,
		"place": place,
		"fp": fp_arr,
		"tags": tags_out,
		"surface_y": surface_y,
		"color": String(val_res.get("color", dom_hex)),
		"bp": clean_bp,
		"aabb": val_res.get("aabb", aabb_d),
		"triangle_count": tri_cnt,
		"max_triangles": MAX_WOODCRAFT_TRIANGLES,
		"cost": cost,
	}


static func count_custom_material(item_id: String, pockets: IslePocketsScript, p_db: IsleContentDBScript = null, helper_pockets: IslePocketsScript = null, home_or_homes: Variant = null) -> int:
	if pockets == null or item_id.is_empty():
		return 0
	var total := pockets.count_unlocked_item(item_id, true)
	var eff_helper: IslePocketsScript = helper_pockets if (helper_pockets != null and helper_pockets != pockets) else null
	if eff_helper != null:
		var use_db: IsleContentDBScript = p_db if p_db != null else (pockets.db if pockets.db != null else eff_helper.db)
		for hi in range(eff_helper.slots.size()):
			var sd := eff_helper.peek_slot(hi)
			if String(sd.get("id", "")) != item_id:
				continue
			if IsleDiyScript.is_helper_slot_usable(sd, use_db, hi == eff_helper.equipped_slot):
				total += int(sd.get("qty", 0))
	if home_or_homes != null:
		var h_counts: Dictionary = {}
		var h_totals: Dictionary = {}
		IsleDiyScript.add_storage_counts(home_or_homes, h_counts, h_totals)
		total += int(h_counts.get(item_id, 0))
	return total


static func _custom_pocket_only_cost(cost: Dictionary, pockets: IslePocketsScript, prot_excl: Dictionary) -> Dictionary:
	var pk_req: Dictionary = {}
	for k in cost.keys():
		var item_id := String(k)
		var need := int(cost[k])
		if need <= 0:
			continue
		var from_pk := mini(need, pockets.count_item(item_id, prot_excl))
		if from_pk > 0:
			pk_req[item_id] = from_pk
	return pk_req


static func can_craft_custom(
	payload: Dictionary,
	pockets: IslePocketsScript,
	ugc_registry: Variant,
	at_workbench: bool,
	station_mode: String,
	helper_pockets: IslePocketsScript = null,
	p_db: IsleContentDBScript = null,
	home_or_homes: Variant = null
) -> Dictionary:
	if not bool(payload.get("ok", false)):
		return {"ok": false, "reason": String(payload.get("reason", "invalid_payload"))}
	if not at_workbench or station_mode == "stove":
		return {"ok": false, "reason": "wrong_station"}
	if pockets == null:
		return {"ok": false, "reason": "missing_pockets"}
	var eff_helper: IslePocketsScript = helper_pockets if (helper_pockets != null and helper_pockets != pockets) else null
	var use_db: IsleContentDBScript = p_db if p_db != null else pockets.db
	var cost: Dictionary = payload.get("cost", {}) as Dictionary
	var prot_excl: Dictionary = pockets.get_protected_slot_set(true)
	var counts: Dictionary = {}
	var all_counts: Dictionary = {}
	for i in range(pockets.slots.size()):
		var sd := pockets.peek_slot(i)
		if sd.is_empty():
			continue
		var sid := String(sd.get("id", ""))
		if cost.has(sid):
			var q := int(sd.get("qty", 0))
			all_counts[sid] = int(all_counts.get(sid, 0)) + q
			if not prot_excl.has(i):
				counts[sid] = int(counts.get(sid, 0)) + q
	if eff_helper != null:
		IsleDiyScript.add_helper_pocket_counts(eff_helper, counts, all_counts, use_db, pockets)
	var homes_list := IsleDiyScript._normalize_homes(home_or_homes)
	if not homes_list.is_empty():
		IsleDiyScript.add_storage_counts(homes_list, counts, all_counts)
	var locked_short := false
	for mat_id in cost.keys():
		var ms := String(mat_id)
		var need := int(cost[mat_id])
		if int(counts.get(ms, 0)) < need:
			if int(all_counts.get(ms, 0)) >= need:
				locked_short = true
			else:
				return {"ok": false, "reason": "missing_materials"}
	if locked_short:
		return {"ok": false, "reason": "materials_locked"}
	if ugc_registry != null:
		var defs_d: Dictionary = ugc_registry.get("defs") as Dictionary
		var iid := String(payload.get("item_id", ""))
		if defs_d.has(iid):
			var ex_meta := defs_d[iid] as Dictionary
			var pay_hash := String(payload.get("bp_hash", ""))
			if not pay_hash.is_empty() and String(ex_meta.get("bp_hash", "")) != pay_hash:
				return {"ok": false, "reason": "ugc_id_collision"}
		elif defs_d.size() >= 256:
			return {"ok": false, "reason": "island_ugc_cap_reached"}
	var pk_req := _custom_pocket_only_cost(cost, pockets, prot_excl) if (eff_helper != null or not homes_list.is_empty()) else cost
	if not pockets.can_replace_items(pk_req, [{"id": "furn_wooden_chair", "qty": 1}], prot_excl, true):
		return {"ok": false, "reason": "pocket_full"}
	return {"ok": true}


static func consume_custom_materials(
	cost: Dictionary,
	pockets: IslePocketsScript,
	helper_pockets: IslePocketsScript = null,
	p_db: IsleContentDBScript = null,
	home_or_homes: Variant = null
) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "missing_pockets"}
	var prot_excl: Dictionary = pockets.get_protected_slot_set(true)
	var eff_helper: IslePocketsScript = helper_pockets if (helper_pockets != null and helper_pockets != pockets) else null
	var homes_list := IsleDiyScript._normalize_homes(home_or_homes)
	if eff_helper == null and homes_list.is_empty():
		return pockets.consume_items(cost, prot_excl, true)
	var use_db: IsleContentDBScript = p_db if p_db != null else pockets.db
	var view := IslePocketsScript.new()
	view.db = use_db
	var st_spans: Array[Dictionary] = []
	view.slots = []
	for hi in range(homes_list.size() - 1, -1, -1):
		var h_obj: Variant = homes_list[hi]
		var st_arr: Array = h_obj.storage_items if (h_obj != null and h_obj.get("storage_items") is Array) else []
		var start_s := view.slots.size()
		var cnt_s := st_arr.size()
		for i in range(cnt_s):
			var st_d: Variant = st_arr[i]
			if st_d is Dictionary and cost.has(String((st_d as Dictionary).get("id", ""))):
				view.slots.append((st_d as Dictionary).duplicate(true))
			else:
				view.slots.append(st_d)
		st_spans.append({"home": h_obj, "start": start_s, "count": cnt_s})
	var ns := view.slots.size()
	var nh := eff_helper.slots.size() if eff_helper != null else 0
	if eff_helper != null:
		view.slots.append_array(eff_helper.slots.duplicate(true))
	view.slots.append_array(pockets.slots.duplicate(true))
	view.capacity = view.slots.size()
	var skip: Dictionary = {}
	for i in range(ns):
		var sd_i: Variant = view.slots[i]
		if not (sd_i is Dictionary) or (sd_i as Dictionary).is_empty() or IslePocketsScript.is_slot_dict_locked(sd_i as Dictionary) or bool((sd_i as Dictionary).get("locked", false)):
			skip[i] = true
	if eff_helper != null:
		for j in range(nh):
			var hsd := view.slots[ns + j] as Dictionary
			if not IsleDiyScript.is_helper_slot_usable(hsd, use_db, j == eff_helper.equipped_slot):
				skip[ns + j] = true
	for k_ex in prot_excl.keys():
		skip[ns + nh + int(k_ex)] = true
	var before_qtys := IsleDiyScript._capture_slot_qtys(view.slots)
	var res := view.consume_items(cost, skip, true)
	if bool(res.get("ok", false)):
		for sp_s_v in st_spans:
			var sp_s := sp_s_v as Dictionary
			var h_s: Variant = sp_s["home"]
			var s_st := int(sp_s["start"])
			var s_cnt := int(sp_s["count"])
			if h_s != null and s_cnt > 0 and IsleDiyScript._slice_qty_changed(before_qtys, view.slots, s_st, s_cnt):
				h_s.edit_storage().assign(view.slots.slice(s_st, s_st + s_cnt).filter(func(st): return st is Dictionary and not (st as Dictionary).is_empty()))
		if eff_helper != null and nh > 0 and IsleDiyScript._slice_qty_changed(before_qtys, view.slots, ns, nh):
			eff_helper.edit_slots().assign(view.slots.slice(ns, ns + nh))
		if IsleDiyScript._slice_qty_changed(before_qtys, view.slots, ns + nh, pockets.slots.size()):
			pockets.edit_slots().assign(view.slots.slice(ns + nh))
	return res


# ==============================================================================
# 4B. G11 Objective Physical Telemetry, Non-Destructive Revisions & Workbench Crafting
# ==============================================================================
static func analyze_sketch_telemetry(sketch: Dictionary, db: IsleContentDBScript = null) -> Dictionary:
	## Purely objective physical telemetry for woodcraft sketches (seat/table clearance, bounding extents,
	## voxel/primitive budgets, and real material costs — STRICTLY ZERO numeric aesthetic/beauty scores!).
	var dim_v := canvas_dim(int(sketch.get("dim", DIM_SMALL)))
	var mount_s := "wall" if String(sketch.get("mount_mode", "ground")) == "wall" else "ground"
	var flower_id := String(sketch.get("flower_id", "")).strip_edges()
	var grid: PackedInt32Array
	if sketch.get("grid") is PackedInt32Array:
		grid = (sketch["grid"] as PackedInt32Array).duplicate()
	else:
		grid = decode_grid_rle(String(sketch.get("rle", "")), dim_v)
	if grid.size() != dim_v * dim_v * dim_v:
		return {"ok": false, "reason": "bad_grid_dim"}

	var asm := _compile_voxel_assembly_internal(grid, dim_v, mount_s, flower_id, db, true, false)
	if not bool(asm.get("ok", false)):
		return {
			"ok": false,
			"reason": String(asm.get("reason", "voxel_empty")),
			"filled_count": int(asm.get("filled_count", 0)),
		}

	var z_lim := active_z_limit(dim_v, mount_s)
	var cm := studio_cell_m(dim_v)
	var min_iy := dim_v
	var ramp_counts: Dictionary = {}
	var seat_cells := 0
	var blocked_seat_cells := 0
	var table_cells := 0
	var blocked_table_cells := 0
	var uses_glaze := false

	for y in range(dim_v):
		for z in range(z_lim):
			for x in range(dim_v):
				var v := int(grid[vox_idx_dim(x, y, z, dim_v)])
				if v > 0:
					min_iy = mini(min_iy, y)

	var is_wall := (mount_s == "wall")
	for y in range(dim_v):
		var top_m := float(y + 1 - min_iy) * cm
		for z in range(z_lim):
			for x in range(dim_v):
				var v := int(grid[vox_idx_dim(x, y, z, dim_v)])
				if v <= 0:
					continue
				var mid := unpack_mat(v)
				if is_glaze_pack_material(mid):
					uses_glaze = true
				var mdef := get_material_def(mid)
				var rmp := String(mdef.get("ramp", "wood_oak"))
				ramp_counts[rmp] = int(ramp_counts.get(rmp, 0)) + 1
				if mid == MAT_FUNC_SEAT:
					seat_cells += 1
					if is_wall or top_m < 0.22 or top_m > 1.16 or not _has_vertical_headroom(grid, dim_v, x, y, z, 3):
						blocked_seat_cells += 1
				elif mid == MAT_FUNC_TABLE:
					table_cells += 1
					if is_wall or top_m < 0.26 or top_m > 1.65 or not _has_vertical_headroom(grid, dim_v, x, y, z, 2):
						blocked_table_cells += 1

	var rmp_keys := ramp_counts.keys()
	rmp_keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		var ca := int(ramp_counts[a])
		var cb := int(ramp_counts[b])
		if ca != cb:
			return ca > cb
		return String(a) < String(b)
	)
	var dom_mats: Array[String] = []
	for rk in rmp_keys:
		dom_mats.append(String(rk))
		if dom_mats.size() >= 3:
			break

	var ext: Vector3 = asm.get("extents", Vector3.ZERO) as Vector3
	var place := String(asm.get("place", "floor"))
	var aabb_d := _estimate_prims_aabb(asm.get("prims", []) as Array, ext)
	var fp_arr := compute_half_cell_footprint(aabb_d, place)
	var sockets_a: Array = asm.get("sockets", []) as Array
	var planes_a: Array = asm.get("surface_planes", []) as Array
	var lights_a: Array = asm.get("lights", []) as Array
	var tags_a: Array[String] = []
	for tv in (asm.get("tags", []) as Array):
		tags_a.append(String(tv))

	return {
		"ok": true,
		"dim": dim_v,
		"mount_mode": mount_s,
		"filled_count": int(asm.get("filled_count", 0)),
		"prim_count": int(asm.get("prim_count", 0)),
		"prim_cap": MAX_WOODCRAFT_PRIMS,
		"over_budget": bool(asm.get("over_budget", false)),
		"extents_m": [snappedf(ext.x, 0.01), snappedf(ext.y, 0.01), snappedf(ext.z, 0.01)],
		"place": place,
		"fp": fp_arr,
		"tags": tags_a,
		"seat_sockets": sockets_a.size(),
		"seat_cells": seat_cells,
		"blocked_seat_cells": blocked_seat_cells,
		"seat_clearance_ok": seat_cells == 0 or (blocked_seat_cells == 0 and sockets_a.size() > 0),
		"surface_planes": planes_a.size(),
		"table_cells": table_cells,
		"blocked_table_cells": blocked_table_cells,
		"table_clearance_ok": table_cells == 0 or (blocked_table_cells == 0 and planes_a.size() > 0),
		"light_clusters": lights_a.size(),
		"has_plant": tags_a.has("plant"),
		"dominant_materials": dom_mats,
		"uses_glaze_pack": uses_glaze,
		"material_cost": (asm.get("cost", {}) as Dictionary).duplicate(true),
	}


static func revise_sketch(
	parent_id: String,
	delta: Dictionary,
	author: String,
	ugc_registry: Variant,
	catalog: ValleyCatalog,
	day_key: int = 0,
	db: IsleContentDBScript = null,
	author_display_name: String = "",
	glaze_unlocked: bool = false
) -> Dictionary:
	## Creates a non-destructive child revision of `parent_id` (S0-S7 gated, max 2 children/parent,
	## NEVER mutates parent sketch and NEVER auto-crafts or consumes materials/daily UGC quota!).
	if ugc_registry == null or catalog == null:
		return {"ok": false, "reason": "missing_dep"}
	if bool(ugc_registry.get("_read_only_guard")):
		return {"ok": false, "reason": "read_only_session"}
	if not (author in ["player", "clover", "starter_uchi"]):
		return {"ok": false, "reason": "unauthorized_author"}
	var pid := parent_id.strip_edges()
	var parent: Dictionary = ugc_registry.call("get_woodcraft_sketch", pid) as Dictionary
	if parent.is_empty():
		return {"ok": false, "reason": "parent_sketch_not_found"}
	if delta.has("expected_rev"):
		var cur_rev := maxi(1, int(parent.get("rev", 1)))
		if int(delta.get("expected_rev", -1)) != cur_rev:
			return {"ok": false, "reason": "sketch_changed", "current_rev": cur_rev}
	var max_children := int(ugc_registry.get("MAX_CHILD_REVISIONS_PER_PARENT")) if ugc_registry.get("MAX_CHILD_REVISIONS_PER_PARENT") != null else 2
	if int(ugc_registry.call("count_child_revisions", pid, false)) >= max_children:
		return {"ok": false, "reason": "parent_revision_limit_reached"}

	var parent_dim := canvas_dim(int(parent.get("dim", DIM_SMALL)))
	var parent_mount := "wall" if String(parent.get("mount_mode", "ground")) == "wall" else "ground"
	var new_dim := canvas_dim(int(delta.get("dim", parent_dim)))
	var new_mount := "wall" if String(delta.get("mount_mode", parent_mount)) == "wall" else "ground"
	var new_flower := String(delta.get("flower_id", parent.get("flower_id", ""))).strip_edges().substr(0, 40)
	var new_name := sanitize_custom_name(String(delta.get("name", parent.get("name", "木工图纸"))), String(parent.get("name", "木工图纸")))

	var grid: PackedInt32Array
	var raw_rle := String(delta.get("rle", "")).strip_edges()
	if not raw_rle.is_empty():
		if raw_rle.length() > 3600:
			return {"ok": false, "reason": "invalid_sketch_rle"}
		grid = decode_grid_rle(raw_rle, new_dim)
	else:
		grid = decode_grid_rle(String(parent.get("rle", "")), parent_dim)
		if new_dim != parent_dim:
			grid = resize_grid_preserving_center(grid, parent_dim, new_dim, new_mount)
		if new_mount != parent_mount:
			grid = clamp_grid_to_mount(grid, new_dim, new_mount)

	if delta.get("erase_voxels") is Array:
		for ev in (delta["erase_voxels"] as Array):
			var ec := _parse_delta_cell(ev)
			if in_studio_bounds(ec, new_dim, new_mount):
				grid[vox_idx_dim(ec.x, ec.y, ec.z, new_dim)] = 0

	if delta.get("set_voxels") is Array:
		for sv in (delta["set_voxels"] as Array):
			if not (sv is Dictionary):
				continue
			var sd := sv as Dictionary
			var sc := Vector3i(int(sd.get("x", -1)), int(sd.get("y", -1)), int(sd.get("z", -1)))
			if not in_studio_bounds(sc, new_dim, new_mount):
				continue
			var mid := int(sd.get("mat_id", 0))
			if mid <= 0:
				grid[vox_idx_dim(sc.x, sc.y, sc.z, new_dim)] = 0
			else:
				if is_glaze_pack_material(mid) and not glaze_unlocked:
					return {"ok": false, "reason": "glaze_pack_locked"}
				grid[vox_idx_dim(sc.x, sc.y, sc.z, new_dim)] = pack_voxel(mid, int(sd.get("shape_id", SHAPE_BOX)), int(sd.get("rot_q", 0)))

	if delta.has("nudge") and delta["nudge"] != null:
		var nv := _parse_delta_cell(delta["nudge"])
		if nv != Vector3i.ZERO:
			var nres := nudge_grid_lossless(grid, new_dim, new_mount, nv)
			if not bool(nres.get("ok", false)):
				return {"ok": false, "reason": String(nres.get("reason", "edge_blocked"))}
			grid = nres["grid"] as PackedInt32Array

	if not glaze_unlocked and grid_uses_glaze_pack(grid):
		return {"ok": false, "reason": "glaze_pack_locked"}

	var disp_author := sanitize_custom_name(author_display_name, author)
	# Strictly S0-S7 gated via compile_voxel_studio -> _finalize_ugc_payload (fail-closed!)
	var compiled := compile_voxel_studio(catalog, grid, new_dim, new_mount, new_name, disp_author, new_flower, db)
	if not bool(compiled.get("ok", false)):
		return {
			"ok": false,
			"reason": String(compiled.get("reason", "ugc_validation_failed")),
			"detail": compiled,
		}

	var encoded_rle := encode_grid_rle(grid)
	if encoded_rle.is_empty() or encoded_rle.length() > 3600:
		return {"ok": false, "reason": "invalid_sketch_rle"}

	var co_authors: Array[String] = []
	if parent.get("co_authors") is Array:
		for ca in (parent["co_authors"] as Array):
			var cs := sanitize_custom_name(String(ca), "")
			if not cs.is_empty() and not co_authors.has(cs):
				co_authors.append(cs)
	if not disp_author.is_empty() and not co_authors.has(disp_author) and co_authors.size() < 3:
		co_authors.append(disp_author)

	var note_list: Array[Dictionary] = []
	var rev_note := String(delta.get("note", "")).strip_edges().replace("\n", " ").replace("\r", " ").substr(0, 120)
	if not rev_note.is_empty():
		note_list.append({
			"id": "cn_rev_1",
			"author": author,
			"day": maxi(0, day_key),
			"pin_kind": "general",
			"pin_ref": "",
			"text": rev_note,
		})

	var child_entry := {
		"name": new_name,
		"dim": new_dim,
		"mount_mode": new_mount,
		"rle": encoded_rle,
		"flower_id": new_flower,
		"updated_day": maxi(0, day_key),
		"author": author,
		"co_authors": co_authors,
		"parent_sketch_id": pid,
		"status": "proposed_revision",
		"critique_notes": note_list,
	}
	var saved: Dictionary = ugc_registry.call("save_woodcraft_sketch", child_entry) as Dictionary
	if not bool(saved.get("ok", false)):
		return saved

	var telemetry := analyze_sketch_telemetry({"dim": new_dim, "mount_mode": new_mount, "grid": grid, "flower_id": new_flower}, db)
	return {
		"ok": true,
		"sketch_id": String(saved.get("id", "")),
		"parent_sketch_id": pid,
		"rev": int(saved.get("rev", 1)),
		"status": "proposed_revision",
		"co_authors": co_authors,
		"telemetry": telemetry,
		"validated_item_id": String(compiled.get("item_id", "")),
	}


static func _parse_delta_cell(raw: Variant) -> Vector3i:
	if raw is Vector3i:
		return raw as Vector3i
	if raw is Array:
		var a := raw as Array
		if a.size() >= 3:
			return Vector3i(int(a[0]), int(a[1]), int(a[2]))
	if raw is Dictionary:
		var d := raw as Dictionary
		return Vector3i(int(d.get("x", -1)), int(d.get("y", -1)), int(d.get("z", -1)))
	return Vector3i(-1, -1, -1)


static func craft_sketch_item(
	sketch_id: String,
	ugc_registry: Variant,
	catalog: ValleyCatalog,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	at_workbench: bool,
	station_mode: String = "workbench",
	creator_id: String = "clover",
	author_name: String = "麦麦",
	day_key: int = 0,
	override_name: String = "",
	bypass_daily_quota: bool = false,
	glaze_unlocked: bool = false,
	nook_miles: Variant = null
) -> Dictionary:
	## Hero workbench crafting of a saved woodcraft sketch: strictly verifies workbench proximity,
	## S0-S7 validation, glaze pack unlock, and consumes real materials from pockets!
	if not at_workbench or station_mode == "stove":
		return {"ok": false, "reason": "wrong_station"}
	if ugc_registry == null or catalog == null or pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	if bool(ugc_registry.get("_read_only_guard")):
		return {"ok": false, "reason": "read_only_session"}
	var sid := sketch_id.strip_edges()
	var sk: Dictionary = ugc_registry.call("get_woodcraft_sketch", sid) as Dictionary
	if sk.is_empty():
		return {"ok": false, "reason": "sketch_not_found"}

	var dim_v := canvas_dim(int(sk.get("dim", DIM_SMALL)))
	var mount_s := "wall" if String(sk.get("mount_mode", "ground")) == "wall" else "ground"
	var flw_s := String(sk.get("flower_id", "")).strip_edges()
	var grid := decode_grid_rle(String(sk.get("rle", "")), dim_v)
	if not glaze_unlocked and grid_uses_glaze_pack(grid):
		return {"ok": false, "reason": "glaze_pack_locked"}

	var target_name := override_name.strip_edges()
	if target_name.is_empty():
		target_name = String(sk.get("name", "手作木雕家具"))
	var payload := compile_voxel_studio(catalog, grid, dim_v, mount_s, target_name, author_name, flw_s, db)
	if not bool(payload.get("ok", false)):
		return payload

	var co_authors: Array = (sk.get("co_authors", []) as Array).duplicate(true) if sk.get("co_authors") is Array else []
	payload["co_authors"] = co_authors
	var chk := can_craft_custom(payload, pockets, ugc_registry, at_workbench, station_mode)
	if not bool(chk.get("ok", false)):
		return chk

	var iid := String(payload.get("item_id", ""))
	var bp_hash := String(payload.get("bp_hash", ""))
	var bp_dict: Dictionary = payload.get("bp", {}) as Dictionary
	var cost: Dictionary = payload.get("cost", {}) as Dictionary
	var defs_d: Dictionary = ugc_registry.get("defs") as Dictionary
	if not defs_d.has(iid):
		var sf_r: Dictionary = ugc_registry.call("write_blueprint_side_file", bp_hash, bp_dict) as Dictionary
		if not bool(sf_r.get("ok", false)):
			return sf_r

	var reg_r: Dictionary = ugc_registry.call("register_validated_creation", payload, creator_id, day_key, bypass_daily_quota) as Dictionary
	if not bool(reg_r.get("ok", false)):
		return reg_r

	var c_r := pockets.consume_items(cost)
	if not bool(c_r.get("ok", false)):
		return c_r

	ugc_registry.call("publish_runtime_item", iid)
	var item_meta := {
		"author_name": String(payload.get("author_name", author_name)),
		"co_authors": co_authors,
		"sketch_id": sid,
	}
	var add_r := pockets.add_item(iid, 1, -1, "", item_meta)
	if not bool(add_r.get("ok", false)):
		return add_r

	if nook_miles != null and nook_miles.has_method("record_stat"):
		nook_miles.call("record_stat", "diy_crafted", 1)
		nook_miles.call("record_stat", "ugc_crafted", 1)

	return {
		"ok": true,
		"item_id": iid,
		"bp_hash": bp_hash,
		"name": String(payload.get("name", target_name)),
		"cost": cost.duplicate(true),
		"sketch_id": sid,
		"co_authors": co_authors,
	}


# ==============================================================================
# 5. 6 Hand-Crafted Starter Blueprints Showcasing All 5 Shapes & 4 Soul Voxels
# ==============================================================================
static func make_starter_blueprint(preset_id: String) -> Dictionary:
	match preset_id:
		"shelf_arch":
			var d := DIM_LARGE
			var g := make_empty_grid(d)
			# Cedar pillars at x=2, x=9, z=4..7
			for y in range(0, 9):
				for x in [2, 9]:
					for z in range(4, 8):
						g[vox_idx_dim(x, y, z, d)] = pack_voxel(MAT_CEDAR, SHAPE_BOX)
			# Bottom oak plinth + two front drawer cubbies at y=1
			for x in range(2, 10):
				for z in range(4, 8):
					g[vox_idx_dim(x, 0, z, d)] = pack_voxel(MAT_WALNUT, SHAPE_BOX)
			for x in [3, 4]:
				for z in [5, 6]:
					g[vox_idx_dim(x, 1, z, d)] = pack_voxel(MAT_OAK, SHAPE_NICHE, 0)
			for x in [7, 8]:
				for z in [5, 6]:
					g[vox_idx_dim(x, 1, z, d)] = pack_voxel(MAT_OAK, SHAPE_NICHE, 0)
			for x in [5, 6]:
				for z in range(4, 8):
					g[vox_idx_dim(x, 1, z, d)] = pack_voxel(MAT_CEDAR, SHAPE_BOX)
			# Two functional承物台面 tiers at y=2 and y=6 (with full headroom!)
			for sy in [2, 6]:
				for x in range(3, 9):
					for z in range(4, 8):
						g[vox_idx_dim(x, sy, z, d)] = pack_voxel(MAT_FUNC_TABLE, SHAPE_BOX)
			# Cream slatted back panel behind shelves (z=4)
			for y in [3, 4, 5, 7, 8]:
				for x in range(3, 9):
					g[vox_idx_dim(x, y, 4, d)] = pack_voxel(MAT_CREAM, SHAPE_BOX)
			# Arched crown at y=9..10: outer shoulders + symmetric inner arch pair!
			for x in [2, 3]:
				for z in range(4, 8):
					g[vox_idx_dim(x, 9, z, d)] = pack_voxel(MAT_CEDAR, SHAPE_ARCH, 0)
			for x in [8, 9]:
				for z in range(4, 8):
					g[vox_idx_dim(x, 9, z, d)] = pack_voxel(MAT_CEDAR, SHAPE_ARCH, 1)
			for x in range(4, 8):
				for z in range(4, 8):
					g[vox_idx_dim(x, 9, z, d)] = pack_voxel(MAT_CEDAR, SHAPE_BOX)
			g[vox_idx_dim(4, 8, 7, d)] = pack_voxel(MAT_CEDAR, SHAPE_ARCH, 0)
			g[vox_idx_dim(7, 8, 7, d)] = pack_voxel(MAT_CEDAR, SHAPE_ARCH, 1)
			return {"id": "shelf_arch", "name": "圆拱双层博古架", "dim": d, "mount_mode": "ground", "grid": g}

		"bench_pergola":
			var d := DIM_LARGE
			var g := make_empty_grid(d)
			# 4 tall turned cedar corner pergola posts (y=0..9)
			for y in range(0, 10):
				for lx in [1, 10]:
					for lz in [3, 8]:
						g[vox_idx_dim(lx, y, lz, d)] = pack_voxel(MAT_WALNUT, SHAPE_CYL)
			# Wide 2-seater bench frame at y=2 + coral functional 坐垫格 at y=3 (span=8 cells -> 2 real seats!)
			for x in range(1, 11):
				for z in range(4, 8):
					g[vox_idx_dim(x, 2, z, d)] = pack_voxel(MAT_OAK, SHAPE_BOX)
			for x in range(2, 10):
				for z in range(5, 8):
					g[vox_idx_dim(x, 3, z, d)] = pack_voxel(MAT_FUNC_SEAT, SHAPE_BOX)
			# Slanted ergonomic oak backrest at z=4, y=4..5 + curved armrests at x=1,10
			for x in range(2, 10):
				g[vox_idx_dim(x, 4, 4, d)] = pack_voxel(MAT_OAK, SHAPE_BOX)
				g[vox_idx_dim(x, 5, 4, d)] = pack_voxel(MAT_OAK, SHAPE_WEDGE, 0)
			for lx in [1, 10]:
				g[vox_idx_dim(lx, 4, 5, d)] = pack_voxel(MAT_OAK, SHAPE_BOX)
				g[vox_idx_dim(lx, 4, 6, d)] = pack_voxel(MAT_OAK, SHAPE_BOX)
				g[vox_idx_dim(lx, 4, 7, d)] = pack_voxel(MAT_OAK, SHAPE_ARCH, 3)
			# Overhead pergola beams (y=10) + twin hanging warm lanterns (y=8) + living flora canopy (y=11)
			for x in range(1, 11):
				for lz in [3, 8]:
					g[vox_idx_dim(x, 10, lz, d)] = pack_voxel(MAT_OAK, SHAPE_BOX)
			for x in [2, 4, 7, 9]:
				for z in range(4, 8):
					g[vox_idx_dim(x, 10, z, d)] = pack_voxel(MAT_CEDAR, SHAPE_BOX)
			g[vox_idx_dim(2, 9, 8, d)] = pack_voxel(MAT_BRASS, SHAPE_CYL)
			g[vox_idx_dim(9, 9, 8, d)] = pack_voxel(MAT_BRASS, SHAPE_CYL)
			g[vox_idx_dim(2, 8, 8, d)] = pack_voxel(MAT_FUNC_LIGHT, SHAPE_BOX)
			g[vox_idx_dim(9, 8, 8, d)] = pack_voxel(MAT_FUNC_LIGHT, SHAPE_BOX)
			for x in [2, 3, 4]:
				for z in [4, 5]:
					g[vox_idx_dim(x, 11, z, d)] = pack_voxel(MAT_FUNC_PLANT, SHAPE_BOX)
			for x in [7, 8, 9]:
				for z in [4, 5]:
					g[vox_idx_dim(x, 11, z, d)] = pack_voxel(MAT_FUNC_PLANT, SHAPE_BOX)
			for x in [4, 5, 6, 7]:
				g[vox_idx_dim(x, 11, 7, d)] = pack_voxel(MAT_FUNC_PLANT, SHAPE_BOX)
			return {"id": "bench_pergola", "name": "花廊双人庭院椅", "dim": d, "mount_mode": "ground", "grid": g}

		"desk_lamp":
			var d := DIM_LARGE
			var g := make_empty_grid(d)
			# Left turned walnut legs (x=1, z=3,8, y=0..4) + right drawer pedestal (x=7..10, z=3..8, y=0..4)
			for y in range(0, 5):
				g[vox_idx_dim(1, y, 3, d)] = pack_voxel(MAT_WALNUT, SHAPE_CYL)
				g[vox_idx_dim(1, y, 8, d)] = pack_voxel(MAT_WALNUT, SHAPE_CYL)
			for x in range(7, 11):
				for z in range(3, 9):
					g[vox_idx_dim(x, 0, z, d)] = pack_voxel(MAT_WALNUT, SHAPE_BOX)
					for y in [1, 2, 3, 4]:
						if z == 8 and x in [8, 9] and y in [2, 4]:
							g[vox_idx_dim(x, y, z, d)] = pack_voxel(MAT_OAK, SHAPE_NICHE, 0)
						else:
							g[vox_idx_dim(x, y, z, d)] = pack_voxel(MAT_CEDAR, SHAPE_BOX)
			# Broad functional 承物台面 desktop at y=5
			for x in range(1, 11):
				for z in range(3, 9):
					g[vox_idx_dim(x, 5, z, d)] = pack_voxel(MAT_FUNC_TABLE, SHAPE_BOX)
			# Built-in corner brass banker's lamp at back-right (x=9, z=4) leaving vast tabletop headroom clear!
			g[vox_idx_dim(9, 6, 4, d)] = pack_voxel(MAT_BRASS, SHAPE_CYL)
			g[vox_idx_dim(9, 7, 4, d)] = pack_voxel(MAT_BRASS, SHAPE_CYL)
			g[vox_idx_dim(8, 8, 4, d)] = pack_voxel(MAT_FUNC_LIGHT, SHAPE_BOX)
			g[vox_idx_dim(9, 8, 4, d)] = pack_voxel(MAT_FUNC_LIGHT, SHAPE_BOX)
			g[vox_idx_dim(8, 9, 4, d)] = pack_voxel(MAT_SAGE, SHAPE_WEDGE, 0)
			g[vox_idx_dim(9, 9, 4, d)] = pack_voxel(MAT_SAGE, SHAPE_WEDGE, 0)
			return {"id": "desk_lamp", "name": "抽屉书桌台灯台", "dim": d, "mount_mode": "ground", "grid": g}

		"lantern_zen":
			var d := DIM_SMALL
			var g := make_empty_grid(d)
			# Warm stone plinth (y=0) + turned stone shaft (y=1..2) + platform (y=3)
			for x in range(2, 6):
				for z in range(2, 6):
					g[vox_idx_dim(x, 0, z, d)] = pack_voxel(MAT_STONE, SHAPE_BOX)
					g[vox_idx_dim(x, 3, z, d)] = pack_voxel(MAT_STONE, SHAPE_BOX)
			for y in [1, 2]:
				for x in [3, 4]:
					for z in [3, 4]:
						g[vox_idx_dim(x, y, z, d)] = pack_voxel(MAT_STONE, SHAPE_CYL)
			# Lantern chamber (y=4..5): stone corner posts + warm glowing core
			for y in [4, 5]:
				for x in range(2, 6):
					for z in range(2, 6):
						var is_corner := (x in [2, 5]) and (z in [2, 5])
						g[vox_idx_dim(x, y, z, d)] = pack_voxel(MAT_IRON if is_corner else MAT_FUNC_LIGHT, SHAPE_BOX)
			# 4-way pitched stone roof eaves at y=6 + finial at y=7
			for x in range(2, 6):
				g[vox_idx_dim(x, 6, 6, d)] = pack_voxel(MAT_STONE, SHAPE_WEDGE, 0)
				g[vox_idx_dim(x, 6, 1, d)] = pack_voxel(MAT_STONE, SHAPE_WEDGE, 2)
			for z in range(2, 6):
				g[vox_idx_dim(6, 6, z, d)] = pack_voxel(MAT_STONE, SHAPE_WEDGE, 1)
				g[vox_idx_dim(1, 6, z, d)] = pack_voxel(MAT_STONE, SHAPE_WEDGE, 3)
			for x in range(2, 6):
				for z in range(2, 6):
					g[vox_idx_dim(x, 6, z, d)] = pack_voxel(MAT_STONE, SHAPE_BOX)
			for x in [3, 4]:
				for z in [3, 4]:
					g[vox_idx_dim(x, 7, z, d)] = pack_voxel(MAT_STONE, SHAPE_CYL)
			return {"id": "lantern_zen", "name": "和风庭院石灯笼", "dim": d, "mount_mode": "ground", "grid": g}

		"wall_curio":
			var d := DIM_SMALL
			var g := make_empty_grid(d)
			# Wall backing plate at z=0 (x=1..6, y=2..6)
			for y in range(2, 7):
				for x in range(1, 7):
					g[vox_idx_dim(x, y, 0, d)] = pack_voxel(MAT_OAK if (y in [2, 6] or x in [1, 6]) else MAT_CREAM, SHAPE_BOX)
			# Protruding shelf ledge at y=3, z=1..2 supported by twin arch corbels at y=2, z=1
			for x in range(1, 7):
				for z in [1, 2]:
					g[vox_idx_dim(x, 3, z, d)] = pack_voxel(MAT_WALNUT, SHAPE_BOX)
			g[vox_idx_dim(2, 2, 1, d)] = pack_voxel(MAT_WALNUT, SHAPE_ARCH, 2)
			g[vox_idx_dim(5, 2, 1, d)] = pack_voxel(MAT_WALNUT, SHAPE_ARCH, 2)
			# Display cubby + warm wall sconce + trailing flora on shelf (y=4..5, z=1)
			g[vox_idx_dim(2, 4, 1, d)] = pack_voxel(MAT_OAK, SHAPE_NICHE, 0)
			g[vox_idx_dim(3, 4, 1, d)] = pack_voxel(MAT_OAK, SHAPE_NICHE, 0)
			g[vox_idx_dim(5, 4, 1, d)] = pack_voxel(MAT_BRASS, SHAPE_CYL)
			g[vox_idx_dim(5, 5, 1, d)] = pack_voxel(MAT_FUNC_LIGHT, SHAPE_BOX)
			g[vox_idx_dim(1, 4, 2, d)] = pack_voxel(MAT_FUNC_PLANT, SHAPE_BOX)
			g[vox_idx_dim(2, 5, 1, d)] = pack_voxel(MAT_FUNC_PLANT, SHAPE_BOX)
			return {"id": "wall_curio", "name": "壁挂花影置物架", "dim": d, "mount_mode": "wall", "grid": g}

		_:
			# Default "chair_ergo": 斜背软垫木椅 (8x8x8)
			var d := DIM_SMALL
			var g := make_empty_grid(d)
			# 4 turned walnut圆木 legs (y=0..2)
			for y in range(3):
				for lx in [1, 6]:
					for lz in [1, 6]:
						g[vox_idx_dim(lx, y, lz, d)] = pack_voxel(MAT_WALNUT, SHAPE_CYL)
			# Oak seat apron frame (y=3) + coral functional 坐垫格 pad (x=2..5, z=2..6)
			for x in range(1, 7):
				for z in range(1, 7):
					var is_pad := (x >= 2 and x <= 5 and z >= 2 and z <= 6)
					g[vox_idx_dim(x, 3, z, d)] = pack_voxel(MAT_FUNC_SEAT if is_pad else MAT_OAK, SHAPE_BOX)
			# Side backrest stiles (x=1,6, z=1, y=4..6) + ergonomic slanted 斜楔 backrest slats + 圆拱 crest!
			for y in [4, 5]:
				g[vox_idx_dim(1, y, 1, d)] = pack_voxel(MAT_WALNUT, SHAPE_CYL)
				g[vox_idx_dim(6, y, 1, d)] = pack_voxel(MAT_WALNUT, SHAPE_CYL)
			for x in range(2, 6):
				g[vox_idx_dim(x, 4, 1, d)] = pack_voxel(MAT_OAK, SHAPE_BOX)
				g[vox_idx_dim(x, 5, 1, d)] = pack_voxel(MAT_OAK, SHAPE_WEDGE, 0)
			g[vox_idx_dim(1, 6, 1, d)] = pack_voxel(MAT_OAK, SHAPE_ARCH, 0)
			g[vox_idx_dim(6, 6, 1, d)] = pack_voxel(MAT_OAK, SHAPE_ARCH, 1)
			for x in range(2, 6):
				g[vox_idx_dim(x, 6, 1, d)] = pack_voxel(MAT_OAK, SHAPE_BOX)
			return {"id": "chair_ergo", "name": "斜背软垫木椅", "dim": d, "mount_mode": "ground", "grid": g}
