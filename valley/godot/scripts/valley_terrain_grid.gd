extends Node3D
class_name ValleyTerrainGrid
## Mai Valley v3 (r12) · 《动物森友会》× SUMMERHOUSE 分层网格高差地形、45° 削角悬挑草檐、下沉河道、多级像素瀑布与无接缝地平线延展引擎
## 网格契约:
##   - 默认 18 列 × 12 行，每格 2.0m × 2.0m (32×32 px)，每层高差 1.32m (~21 px)
##   - L1 = 0.00m (主草甸层), L2 = +1.32m (二层崖台), L3 = +2.64m (三层观景高崖)
##   - 任意层级格子均可设为 water = 1 (自动下沉 0.20m 水面与 0.52m 鹅卵石河床；若紧邻更低层级，自动生成 3D 像素跌水瀑布与瀑底白沫池!)
##   - 外围远景草坡按边界格高度自然向外延展并闭合侧向崖裙，彻底消除北侧与东西两侧树后 1px 人工矩形断层框线!

signal terrain_modified

var is_active: bool = false
var cols: int = 18
var rows: int = 12
var cell_size_m: float = 2.0
var layer_height_m: float = 1.32
var origin_x: float = -18.0
var origin_z: float = -14.0
var current_biome_id: String = "meadow_summer"
var current_season_id: String = "summer"
var current_snow_cover: float = 0.0

var heights: Array[int] = []
var waters: Array[int] = []
var surfaces: Array[int] = [] # 0: grass, 1: cobble_stone, 2: dirt_path, 3: terracotta_brick
var chamfers: Array[int] = [] # -1: auto 45° outer corners, 0: square 90°, >0: manual bitmask (1=NW,2=NE,4=SE,8=SW)
var ramps: Array[Dictionary] = [] # [{"cx": int, "cz": int, "dir": "north"|"south"|"east"|"west", "style": "stone"}]

var catalog: ValleyCatalog
var mat_ground: ShaderMaterial
var mat_cliff: ShaderMaterial
var mat_water: ShaderMaterial
var grid_data_tex: ImageTexture

var grass_mesh_inst: MeshInstance3D
var cliff_mesh_inst: MeshInstance3D
var water_mesh_inst: MeshInstance3D
var colliders_root: Node3D
var _land_body: StaticBody3D = null
var _water_body: StaticBody3D = null
var _cliff_body: StaticBody3D = null
var active_collider_body_count: int = 0
var active_collider_shape_count: int = 0

const CHAMFER_CUT: float = 0.68
const WATER_CORNER_CUT: float = 0.62
const LIP_OVERHANG: float = 0.11
const LIP_THICK: float = 0.20
const WATER_DROP: float = 0.20
const RIVERBED_DROP: float = 0.52


func setup(p_catalog: ValleyCatalog, p_mat_ground: ShaderMaterial) -> void:
	catalog = p_catalog
	mat_ground = p_mat_ground
	mat_cliff = catalog.get_surface_material("palette", "warm", {}, false)

	mat_water = ShaderMaterial.new()
	mat_water.shader = load("res://shaders/acnh_water.gdshader")

	grass_mesh_inst = MeshInstance3D.new()
	grass_mesh_inst.name = "GridGrassCaps"
	grass_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	grass_mesh_inst.material_override = mat_ground
	add_child(grass_mesh_inst)

	cliff_mesh_inst = MeshInstance3D.new()
	cliff_mesh_inst.name = "GridCliffsAndRamps"
	cliff_mesh_inst.material_override = mat_cliff
	add_child(cliff_mesh_inst)

	water_mesh_inst = MeshInstance3D.new()
	water_mesh_inst.name = "GridWaterAndWaterfalls"
	water_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water_mesh_inst.material_override = mat_water
	add_child(water_mesh_inst)

	colliders_root = Node3D.new()
	colliders_root.name = "GridColliders"
	add_child(colliders_root)


func deactivate() -> void:
	is_active = false
	visible = false
	grass_mesh_inst.mesh = null
	cliff_mesh_inst.mesh = null
	water_mesh_inst.mesh = null
	for c in colliders_root.get_children():
		c.queue_free()
	if mat_ground != null:
		mat_ground.set_shader_parameter("grid_mode", false)
		mat_ground.set_shader_parameter("show_build_grid", false)


func apply_time_of_day(time_shade_bias: float, night_tint: Color, rain_amt: float = 0.0) -> void:
	if mat_water != null:
		mat_water.set_shader_parameter("time_shade_bias", time_shade_bias)
		mat_water.set_shader_parameter("night_tint", night_tint)
		mat_water.set_shader_parameter("rain_amount", rain_amt)
		mat_water.set_shader_parameter("autumn_pond", current_biome_id == "autumn_ochre" or current_season_id == "autumn")


func apply_season_state(season_id: String, snow_cover: float) -> void:
	var clean_s: String = season_id.strip_edges().to_lower()
	if clean_s.is_empty():
		clean_s = "summer"
	var clamped_snow: float = clampf(snow_cover, 0.0, 1.0)
	var changed_lip: bool = (clean_s != current_season_id) or (absf(clamped_snow - current_snow_cover) >= 0.35)
	current_season_id = clean_s
	current_snow_cover = clamped_snow
	if mat_water != null:
		mat_water.set_shader_parameter("autumn_pond", current_biome_id == "autumn_ochre" or current_season_id == "autumn")
	if is_active and changed_lip:
		rebuild_meshes()


func apply_phenomenon_water(rainbow_mix: float, meteor_mix: float) -> void:
	if mat_water != null:
		mat_water.set_shader_parameter("rainbow_mix", clampf(rainbow_mix, 0.0, 1.0))
		mat_water.set_shader_parameter("meteor_mix", clampf(meteor_mix, 0.0, 1.0))


func apply_biome(biome_id: String) -> void:
	current_biome_id = biome_id
	if is_active:
		rebuild_meshes()


func create_default_flat_grid() -> Dictionary:
	var c_cnt: int = 18
	var r_cnt: int = 12
	var h_arr: Array = []
	var w_arr: Array = []
	var s_arr: Array = []
	var ch_arr: Array = []
	for rz in range(r_cnt):
		for cx in range(c_cnt):
			var lv: int = 2 if rz < 5 else 1
			var wt: int = 1 if (rz >= 5 and cx == 13) else 0
			h_arr.append(lv)
			w_arr.append(wt)
			s_arr.append(0)
			ch_arr.append(-1)
	return {
		"cols": c_cnt,
		"rows": r_cnt,
		"cell_size_m": 2.0,
		"layer_height_m": 1.32,
		"origin": [-18.0, -14.0],
		"heights": h_arr,
		"waters": w_arr,
		"surfaces": s_arr,
		"chamfers": ch_arr,
		"ramps": [{"cx": 11, "cz": 5, "dir": "north", "style": "stone"}]
	}


func load_from_dict(spec: Dictionary) -> void:
	cols = maxi(4, int(spec.get("cols", 18)))
	rows = maxi(4, int(spec.get("rows", 12)))
	cell_size_m = maxf(1.0, float(spec.get("cell_size_m", 2.0)))
	layer_height_m = maxf(0.5, float(spec.get("layer_height_m", 1.32)))
	var orig: Array = spec.get("origin", [
		float(spec.get("origin_x", -float(cols) * cell_size_m * 0.5)),
		float(spec.get("origin_z", -14.0))
	])
	origin_x = float(orig[0])
	origin_z = float(orig[1])

	var total: int = cols * rows
	heights.resize(total)
	waters.resize(total)
	surfaces.resize(total)
	chamfers.resize(total)

	var in_h: Array = spec.get("heights", spec.get("levels", []))
	var in_w: Array = spec.get("waters", spec.get("water", []))
	var in_s: Array = spec.get("surfaces", [])
	var in_ch: Array = spec.get("chamfers", [])

	for i in range(total):
		heights[i] = clampi(int(in_h[i]) if i < in_h.size() else 1, 1, 4)
		waters[i] = 1 if (i < in_w.size() and int(in_w[i]) > 0) else 0
		surfaces[i] = clampi(int(in_s[i]) if i < in_s.size() else 0, 0, 3)
		chamfers[i] = int(in_ch[i]) if i < in_ch.size() else -1

	ramps.clear()
	var in_ramps: Array = spec.get("ramps", [])
	for rv in in_ramps:
		if rv is Dictionary:
			var rd: Dictionary = rv
			ramps.append({
				"cx": int(rd.get("cx", 0)),
				"cz": int(rd.get("cz", 0)),
				"dir": String(rd.get("dir", "north")),
				"style": String(rd.get("style", "stone"))
			})

	is_active = true
	visible = true
	if mat_ground != null:
		mat_ground.set_shader_parameter("grid_mode", true)
		mat_ground.set_shader_parameter("grid_cell_size", cell_size_m)
	rebuild_meshes()


func serialize_to_dict() -> Dictionary:
	return {
		"cols": cols,
		"rows": rows,
		"cell_size_m": cell_size_m,
		"layer_height_m": layer_height_m,
		"origin": [origin_x, origin_z],
		"heights": heights.duplicate(),
		"waters": waters.duplicate(),
		"surfaces": surfaces.duplicate(),
		"chamfers": chamfers.duplicate(),
		"ramps": ramps.duplicate(true)
	}


func is_in_bounds(cx: int, cz: int) -> bool:
	return cx >= 0 and cx < cols and cz >= 0 and cz < rows


func _idx(cx: int, cz: int) -> int:
	return cz * cols + cx


func get_level(cx: int, cz: int) -> int:
	if heights.is_empty():
		return 1
	if is_in_bounds(cx, cz):
		return heights[_idx(cx, cz)]
	# 边界外自动延续最近边缘格的高台层级，配合 _build_outer_horizon_apron 无缝延伸至天际，彻底消除树后 1px 人工矩形断层描边!
	var cl_x: int = clampi(cx, 0, cols - 1)
	var cl_z: int = clampi(cz, 0, rows - 1)
	return heights[_idx(cl_x, cl_z)]


func is_water(cx: int, cz: int) -> bool:
	if is_in_bounds(cx, cz):
		return waters[_idx(cx, cz)] > 0
	return false


func get_surface(cx: int, cz: int) -> int:
	if is_in_bounds(cx, cz):
		return surfaces[_idx(cx, cz)]
	return 0


func tier_y(lv: int) -> float:
	return float(lv - 1) * layer_height_m


func cell_center_world(cx: int, cz: int) -> Vector3:
	var wx: float = origin_x + (float(cx) + 0.5) * cell_size_m
	var wz: float = origin_z + (float(cz) + 0.5) * cell_size_m
	var wy: float = tier_y(get_level(cx, cz))
	if is_water(cx, cz):
		wy -= WATER_DROP
	return Vector3(wx, wy, wz)


func world_to_cell(wx: float, wz: float) -> Vector2i:
	var cx: int = int(floorf((wx - origin_x) / cell_size_m))
	var cz: int = int(floorf((wz - origin_z) / cell_size_m))
	return Vector2i(cx, cz)


func get_ramp_at(cx: int, cz: int) -> Dictionary:
	for r in ramps:
		if int(r["cx"]) == cx and int(r["cz"]) == cz:
			return r
	return {}


func _get_ramp_target_cell(cx: int, cz: int, rdir: String) -> Vector2i:
	if rdir == "north":
		return Vector2i(cx, cz - 1)
	elif rdir == "south":
		return Vector2i(cx, cz + 1)
	elif rdir == "east":
		return Vector2i(cx + 1, cz)
	elif rdir == "west":
		return Vector2i(cx - 1, cz)
	return Vector2i(cx, cz - 1)


func _get_ramp_rise_m(cx: int, cz: int, rdir: String) -> float:
	var lo_lv: int = get_level(cx, cz)
	var tc: Vector2i = _get_ramp_target_cell(cx, cz, rdir)
	var hi_lv: int = get_level(tc.x, tc.y)
	var diff_lv: int = maxi(1, hi_lv - lo_lv)
	return float(diff_lv) * layer_height_m


func _has_ramp_connecting(cx_high: int, cz_high: int, dir_from_high: String) -> bool:
	var nx: int = cx_high
	var nz: int = cz_high
	var needed_ramp_dir: String = ""
	if dir_from_high == "S":
		nz += 1; needed_ramp_dir = "north"
	elif dir_from_high == "N":
		nz -= 1; needed_ramp_dir = "south"
	elif dir_from_high == "E":
		nx += 1; needed_ramp_dir = "west"
	elif dir_from_high == "W":
		nx -= 1; needed_ramp_dir = "east"
	var r: Dictionary = get_ramp_at(nx, nz)
	if r.is_empty():
		return false
	return String(r.get("dir", "")) == needed_ramp_dir and (get_level(nx, nz) < get_level(cx_high, cz_high))


func get_effective_chamfer_mask(cx: int, cz: int) -> int:
	if not is_in_bounds(cx, cz):
		return 0
	var lv: int = get_level(cx, cz)
	if lv <= 1 or is_water(cx, cz) or not get_ramp_at(cx, cz).is_empty():
		return 0
	var raw_m: int = chamfers[_idx(cx, cz)]
	if raw_m == 0:
		return 0

	var h_n: int = get_level(cx, cz - 1)
	var h_s: int = get_level(cx, cz + 1)
	var h_w: int = get_level(cx - 1, cz)
	var h_e: int = get_level(cx + 1, cz)
	var no_ramp_n: bool = get_ramp_at(cx, cz - 1).is_empty()
	var no_ramp_s: bool = get_ramp_at(cx, cz + 1).is_empty()
	var no_ramp_w: bool = get_ramp_at(cx - 1, cz).is_empty()
	var no_ramp_e: bool = get_ramp_at(cx + 1, cz).is_empty()

	var mask: int = 0
	if h_n < lv and h_w < lv and h_n == h_w and get_level(cx - 1, cz - 1) <= h_n:
		if no_ramp_n and no_ramp_w and not _has_ramp_connecting(cx, cz, "N") and not _has_ramp_connecting(cx, cz, "W"):
			if raw_m < 0 or (raw_m & 1) != 0:
				mask |= 1
	if h_n < lv and h_e < lv and h_n == h_e and get_level(cx + 1, cz - 1) <= h_n:
		if no_ramp_n and no_ramp_e and not _has_ramp_connecting(cx, cz, "N") and not _has_ramp_connecting(cx, cz, "E"):
			if raw_m < 0 or (raw_m & 2) != 0:
				mask |= 2
	if h_s < lv and h_e < lv and h_s == h_e and get_level(cx + 1, cz + 1) <= h_s:
		if no_ramp_s and no_ramp_e and not _has_ramp_connecting(cx, cz, "S") and not _has_ramp_connecting(cx, cz, "E"):
			if raw_m < 0 or (raw_m & 4) != 0:
				mask |= 4
	if h_s < lv and h_w < lv and h_s == h_w and get_level(cx - 1, cz + 1) <= h_s:
		if no_ramp_s and no_ramp_w and not _has_ramp_connecting(cx, cz, "S") and not _has_ramp_connecting(cx, cz, "W"):
			if raw_m < 0 or (raw_m & 8) != 0:
				mask |= 8
	return mask


func get_surface_height_at(wx: float, wz: float) -> float:
	if not is_active:
		return 1.32 if wz < -4.05 else 0.0
	var c: Vector2i = world_to_cell(wx, wz)
	var cx: int = c.x
	var cz: int = c.y
	var lv: int = get_level(cx, cz)
	var base_y: float = tier_y(lv)
	if not is_in_bounds(cx, cz):
		return base_y
	if is_water(cx, cz):
		return base_y - WATER_DROP
	var r: Dictionary = get_ramp_at(cx, cz)
	if not r.is_empty():
		var x0: float = origin_x + float(cx) * cell_size_m
		var z0: float = origin_z + float(cz) * cell_size_m
		var fx: float = clampf((wx - x0) / cell_size_m, 0.0, 1.0)
		var fz: float = clampf((wz - z0) / cell_size_m, 0.0, 1.0)
		var rdir: String = String(r.get("dir", "north"))
		var t_ramp: float = 0.0
		if rdir == "north":
			t_ramp = 1.0 - fz
		elif rdir == "south":
			t_ramp = fz
		elif rdir == "west":
			t_ramp = 1.0 - fx
		elif rdir == "east":
			t_ramp = fx
		return base_y + t_ramp * _get_ramp_rise_m(cx, cz, rdir)
	var cmask: int = get_effective_chamfer_mask(cx, cz)
	if cmask != 0:
		var lx: float = wx - (origin_x + float(cx) * cell_size_m)
		var lz: float = wz - (origin_z + float(cz) * cell_size_m)
		if (cmask & 1) != 0 and (lx + lz < CHAMFER_CUT):
			return tier_y(get_level(cx, cz - 1))
		if (cmask & 2) != 0 and ((cell_size_m - lx) + lz < CHAMFER_CUT):
			return tier_y(get_level(cx, cz - 1))
		if (cmask & 4) != 0 and ((cell_size_m - lx) + (cell_size_m - lz) < CHAMFER_CUT):
			return tier_y(get_level(cx, cz + 1))
		if (cmask & 8) != 0 and (lx + (cell_size_m - lz) < CHAMFER_CUT):
			return tier_y(get_level(cx, cz + 1))
	return base_y


func sample_grass_placement(wx: float, wz: float) -> Dictionary:
	var c: Vector2i = world_to_cell(wx, wz)
	var cx: int = c.x
	var cz: int = c.y
	if not is_in_bounds(cx, cz):
		return {"valid": true, "y": tier_y(get_level(cx, cz)), "near_edge": false}
	if is_water(cx, cz) or get_surface(cx, cz) != 0 or not get_ramp_at(cx, cz).is_empty():
		return {"valid": false, "y": 0.0, "near_edge": false}

	var lv: int = get_level(cx, cz)
	var x0: float = origin_x + float(cx) * cell_size_m
	var z0: float = origin_z + float(cz) * cell_size_m
	var lx: float = wx - x0
	var lz: float = wz - z0

	var margin: float = 0.24
	if get_level(cx, cz - 1) < lv and lz < margin:
		return {"valid": false, "y": 0.0, "near_edge": false}
	if get_level(cx, cz + 1) < lv and lz > cell_size_m - margin:
		return {"valid": false, "y": 0.0, "near_edge": false}
	if get_level(cx - 1, cz) < lv and lx < margin:
		return {"valid": false, "y": 0.0, "near_edge": false}
	if get_level(cx + 1, cz) < lv and lx > cell_size_m - margin:
		return {"valid": false, "y": 0.0, "near_edge": false}

	var cmask: int = get_effective_chamfer_mask(cx, cz)
	if cmask != 0:
		var cm_pad: float = CHAMFER_CUT + 0.22
		if (cmask & 1) != 0 and (lx + lz < cm_pad):
			return {"valid": false, "y": 0.0, "near_edge": false}
		if (cmask & 2) != 0 and ((cell_size_m - lx) + lz < cm_pad):
			return {"valid": false, "y": 0.0, "near_edge": false}
		if (cmask & 4) != 0 and ((cell_size_m - lx) + (cell_size_m - lz) < cm_pad):
			return {"valid": false, "y": 0.0, "near_edge": false}
		if (cmask & 8) != 0 and (lx + (cell_size_m - lz) < cm_pad):
			return {"valid": false, "y": 0.0, "near_edge": false}

	var near_edge: bool = false
	for off in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var nx: int = cx + off.x
		var nz: int = cz + off.y
		if get_level(nx, nz) > lv or is_water(nx, nz) or get_surface(nx, nz) != 0:
			near_edge = true
			break

	return {"valid": true, "y": tier_y(lv), "near_edge": near_edge}


# ==============================================================================
# 动森「岛屿创作家」5 大实时地形编辑指令
# ==============================================================================

func edit_cliff_delta(cx: int, cz: int, delta: int) -> bool:
	if not is_in_bounds(cx, cz):
		return false
	var idx: int = _idx(cx, cz)
	var old_lv: int = heights[idx]
	var new_lv: int = clampi(old_lv + delta, 1, 3)
	if new_lv == old_lv and waters[idx] == 0 and get_ramp_at(cx, cz).is_empty():
		return false
	heights[idx] = new_lv
	waters[idx] = 0
	chamfers[idx] = -1
	_remove_ramps_touching(cx, cz)
	rebuild_meshes()
	emit_signal("terrain_modified")
	return true


func edit_toggle_chamfer(cx: int, cz: int) -> bool:
	if not is_in_bounds(cx, cz):
		return false
	var idx: int = _idx(cx, cz)
	if heights[idx] <= 1:
		return false
	chamfers[idx] = 0 if chamfers[idx] != 0 else -1
	rebuild_meshes()
	emit_signal("terrain_modified")
	return true


func edit_set_water(cx: int, cz: int, enable_water: bool) -> bool:
	if not is_in_bounds(cx, cz):
		return false
	var idx: int = _idx(cx, cz)
	var target_w: int = 1 if enable_water else 0
	if waters[idx] == target_w:
		return false
	waters[idx] = target_w
	if enable_water:
		surfaces[idx] = 0
		_remove_ramps_touching(cx, cz)
	rebuild_meshes()
	emit_signal("terrain_modified")
	return true


func edit_paint_surface(cx: int, cz: int, surf_id: int) -> bool:
	if not is_in_bounds(cx, cz):
		return false
	var idx: int = _idx(cx, cz)
	if waters[idx] > 0 or not get_ramp_at(cx, cz).is_empty():
		return false
	if surfaces[idx] == surf_id:
		return false
	surfaces[idx] = clampi(surf_id, 0, 3)
	rebuild_meshes()
	emit_signal("terrain_modified")
	return true


func edit_toggle_ramp(cx: int, cz: int) -> String:
	if not is_in_bounds(cx, cz):
		return ""
	var existing: Dictionary = get_ramp_at(cx, cz)
	if not existing.is_empty():
		_remove_ramps_at(cx, cz)
		rebuild_meshes()
		emit_signal("terrain_modified")
		return "已拆除斜坡阶梯"

	var lv: int = get_level(cx, cz)
	var candidates: Array = [
		["north", cx, cz - 1],
		["west",  cx - 1, cz],
		["east",  cx + 1, cz],
		["south", cx, cz + 1]
	]
	for exact_one in [true, false]:
		for cand in candidates:
			var rdir: String = String(cand[0])
			var nx: int = int(cand[1])
			var nz: int = int(cand[2])
			if not is_in_bounds(nx, nz) or is_water(nx, nz):
				continue
			var n_lv: int = get_level(nx, nz)
			var matches: bool = (n_lv == lv + 1) if exact_one else (n_lv > lv)
			if matches:
				waters[_idx(cx, cz)] = 0
				ramps.append({"cx": cx, "cz": cz, "dir": rdir, "style": "stone"})
				rebuild_meshes()
				emit_signal("terrain_modified")
				return "已架设跨层青石阶梯 (%s -> L%d)" % [rdir, n_lv]
	return "请点击紧邻高一层悬崖脚下的格子架设斜坡"


func _remove_ramps_at(cx: int, cz: int) -> void:
	for i in range(ramps.size() - 1, -1, -1):
		if int(ramps[i]["cx"]) == cx and int(ramps[i]["cz"]) == cz:
			ramps.remove_at(i)


func _remove_ramps_touching(cx: int, cz: int) -> void:
	for i in range(ramps.size() - 1, -1, -1):
		var rx: int = int(ramps[i]["cx"])
		var rz: int = int(ramps[i]["cz"])
		if abs(rx - cx) + abs(rz - cz) <= 1:
			ramps.remove_at(i)


# ==============================================================================
# 3D 网格构建核心
# ==============================================================================

func _sync_grid_data_texture() -> void:
	if cols <= 0 or rows <= 0:
		return
	var img: Image = Image.create(cols, rows, false, Image.FORMAT_RGBA8)
	for cz in range(rows):
		for cx in range(cols):
			var lv: int = clampi(get_level(cx, cz), 1, 4)
			var surf: int = clampi(get_surface(cx, cz), 0, 3)
			var wat: int = 1 if is_water(cx, cz) else 0
			var has_ramp: bool = not get_ramp_at(cx, cz).is_empty()
			var has_higher_nb: bool = (get_level(cx, cz - 1) > lv or get_level(cx, cz + 1) > lv or get_level(cx - 1, cz) > lv or get_level(cx + 1, cz) > lv)
			var flag_f: float = 1.0 if has_ramp else (0.5 if has_higher_nb else 0.0)
			img.set_pixel(cx, cz, Color(float(surf * 64) / 255.0, float(wat), float(lv * 50) / 255.0, flag_f))
	if grid_data_tex == null or grid_data_tex.get_width() != cols or grid_data_tex.get_height() != rows:
		grid_data_tex = ImageTexture.create_from_image(img)
	else:
		grid_data_tex.update(img)
	if mat_water != null:
		mat_water.set_shader_parameter("land_cells", grid_data_tex)
		mat_water.set_shader_parameter("land_origin", Vector2(origin_x, origin_z))
		mat_water.set_shader_parameter("land_step", cell_size_m)
	if mat_ground != null:
		mat_ground.set_shader_parameter("grid_data_tex", grid_data_tex)
		mat_ground.set_shader_parameter("grid_origin", Vector2(origin_x, origin_z))
		mat_ground.set_shader_parameter("grid_dims", Vector2(float(cols), float(rows)))
		mat_ground.set_shader_parameter("grid_cell_size", cell_size_m)


func rebuild_meshes() -> void:
	_sync_grid_data_texture()
	var st_grass: SurfaceTool = SurfaceTool.new()
	st_grass.begin(Mesh.PRIMITIVE_TRIANGLES)

	var st_cliff: SurfaceTool = SurfaceTool.new()
	st_cliff.begin(Mesh.PRIMITIVE_TRIANGLES)

	var st_water: SurfaceTool = SurfaceTool.new()
	st_water.begin(Mesh.PRIMITIVE_TRIANGLES)

	for c in colliders_root.get_children():
		c.free()
	_land_body = StaticBody3D.new()
	_land_body.name = "CompoundLandBody"
	_land_body.collision_layer = 4 | 64
	_land_body.collision_mask = 0
	_land_body.set_meta("is_terrain_grid", true)
	_land_body.set_meta("is_water_cell", false)
	colliders_root.add_child(_land_body)

	_water_body = StaticBody3D.new()
	_water_body.name = "CompoundWaterBody"
	_water_body.collision_layer = 1 | 64
	_water_body.collision_mask = 0
	_water_body.set_meta("is_terrain_grid", true)
	_water_body.set_meta("is_water_cell", true)
	colliders_root.add_child(_water_body)

	_cliff_body = StaticBody3D.new()
	_cliff_body.name = "CompoundCliffWallsBody"
	_cliff_body.collision_layer = 1
	_cliff_body.collision_mask = 0
	_cliff_body.set_meta("is_cliff_wall", true)
	colliders_root.add_child(_cliff_body)

	active_collider_body_count = 3
	active_collider_shape_count = 0
	_build_merged_row_run_colliders()

	var is_arid: bool = (current_biome_id == "arid_sandstone")
	var is_winter_snow: bool = (not is_arid) and (current_snow_cover >= 0.45 or current_season_id == "winter")
	var lip_ramp_name: String = "foliage_meadow"
	if is_winter_snow:
		lip_ramp_name = "wall_cream"
	elif current_biome_id == "autumn_ochre" or (not is_arid and current_season_id == "autumn"):
		lip_ramp_name = "fabric_ochre"
	elif current_biome_id == "misty_coast":
		lip_ramp_name = "fabric_teal"
	elif is_arid:
		lip_ramp_name = "wall_butter"
	var uv_lip: Vector2 = catalog.get_ramp_uv(lip_ramp_name)
	var uv_earth: Vector2 = catalog.get_ramp_uv("stone_warm" if is_arid else ("stone_slate" if is_winter_snow else "wood_cedar"))
	var uv_earth_deep: Vector2 = catalog.get_ramp_uv("wood_cedar" if is_arid else ("iron_dark" if is_winter_snow else "wood_dark"))
	var uv_stone_a: Vector2 = catalog.get_ramp_uv("wall_butter" if is_arid else "stone_field")
	var uv_stone_b: Vector2 = catalog.get_ramp_uv("stone_warm")
	var uv_stone_slate: Vector2 = catalog.get_ramp_uv("terracotta_pot" if is_arid else "stone_slate")
	var uv_moss: Vector2 = catalog.get_ramp_uv("fabric_ochre" if is_arid else "roof_moss_green")

	for cz in range(rows):
		for cx in range(cols):
			var lv: int = get_level(cx, cz)
			var y_top: float = tier_y(lv)
			var x0: float = origin_x + float(cx) * cell_size_m
			var x1: float = x0 + cell_size_m
			var z0: float = origin_z + float(cz) * cell_size_m
			var z1: float = z0 + cell_size_m
			var ramp_d: Dictionary = get_ramp_at(cx, cz)

			# 碰撞体已由 _build_merged_row_run_colliders 按行同高游程合并至 3 个复合 StaticBody3D!

			if not ramp_d.is_empty():
				var rdir: String = String(ramp_d.get("dir", "north"))
				var ramp_rise: float = _get_ramp_rise_m(cx, cz, rdir)
				_build_stone_incline_ramp(st_cliff, st_grass, x0, x1, z0, z1, y_top, ramp_rise, rdir, uv_stone_a, uv_stone_b, uv_stone_slate)
				continue

			if is_water(cx, cz):
				_build_water_cell_and_waterfalls(st_grass, st_cliff, st_water, cx, cz, lv, x0, x1, z0, z1, y_top, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_stone_slate, uv_moss)
				continue

			var cmask: int = get_effective_chamfer_mask(cx, cz)
			var c_nw: float = CHAMFER_CUT if (cmask & 1) != 0 else 0.0
			var c_ne: float = CHAMFER_CUT if (cmask & 2) != 0 else 0.0
			var c_se: float = CHAMFER_CUT if (cmask & 4) != 0 else 0.0
			var c_sw: float = CHAMFER_CUT if (cmask & 8) != 0 else 0.0

			var drop_n: bool = (get_level(cx, cz - 1) < lv) and not _has_ramp_connecting(cx, cz, "N")
			var drop_e: bool = (get_level(cx + 1, cz) < lv) and not _has_ramp_connecting(cx, cz, "E")
			var drop_s: bool = (get_level(cx, cz + 1) < lv) and not _has_ramp_connecting(cx, cz, "S")
			var drop_w: bool = (get_level(cx - 1, cz) < lv) and not _has_ramp_connecting(cx, cz, "W")

			var oh_n: float = LIP_OVERHANG if (drop_n and get_ramp_at(cx, cz - 1).is_empty()) else 0.0
			var oh_e: float = LIP_OVERHANG if (drop_e and get_ramp_at(cx + 1, cz).is_empty()) else 0.0
			var oh_s: float = LIP_OVERHANG if (drop_s and get_ramp_at(cx, cz + 1).is_empty()) else 0.0
			var oh_w: float = LIP_OVERHANG if (drop_w and get_ramp_at(cx - 1, cz).is_empty()) else 0.0

			var has_higher_nb: bool = (get_level(cx, cz - 1) > lv or get_level(cx, cz + 1) > lv or get_level(cx - 1, cz) > lv or get_level(cx + 1, cz) > lv)
			var surf_col: Color = _surface_vertex_color(get_surface(cx, cz), 0.72 if has_higher_nb else 1.0)

			var top_pts: Array[Vector3] = [
				Vector3(x0 - oh_w + c_nw, y_top, z0 - oh_n),
				Vector3(x1 + oh_e - c_ne, y_top, z0 - oh_n),
				Vector3(x1 + oh_e,        y_top, z0 - oh_n + c_ne),
				Vector3(x1 + oh_e,        y_top, z1 + oh_s - c_se),
				Vector3(x1 + oh_e - c_se, y_top, z1 + oh_s),
				Vector3(x0 - oh_w + c_sw, y_top, z1 + oh_s),
				Vector3(x0 - oh_w,        y_top, z1 + oh_s - c_sw),
				Vector3(x0 - oh_w,        y_top, z0 - oh_n + c_nw)
			]
			if cmask == 0:
				var q0 := Vector3(x0 - oh_w, y_top, z0 - oh_n)
				var q1 := Vector3(x1 + oh_e, y_top, z0 - oh_n)
				var q2 := Vector3(x1 + oh_e, y_top, z1 + oh_s)
				var q3 := Vector3(x0 - oh_w, y_top, z1 + oh_s)
				_emit_tri(st_grass, q0, q1, q2, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, surf_col, surf_col, surf_col)
				_emit_tri(st_grass, q0, q2, q3, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, surf_col, surf_col, surf_col)
			else:
				var center_top: Vector3 = Vector3((x0 + x1) * 0.5, y_top, (z0 + z1) * 0.5)
				for pi in range(top_pts.size()):
					var p_cur: Vector3 = top_pts[pi]
					var p_nxt: Vector3 = top_pts[(pi + 1) % top_pts.size()]
					if p_cur.distance_squared_to(p_nxt) > 0.0001:
						_emit_tri(st_grass, center_top, p_cur, p_nxt, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, surf_col, surf_col, surf_col)

			if c_nw > 0.0:
				_fill_chamfer_floor_patch(st_grass, st_water, st_cliff, uv_stone_b, cx, cz - 1, cx - 1, cz, Vector3(x0, 0, z0), Vector3(x0 + c_nw, 0, z0), Vector3(x0, 0, z0 + c_nw))
			if c_ne > 0.0:
				_fill_chamfer_floor_patch(st_grass, st_water, st_cliff, uv_stone_b, cx, cz - 1, cx + 1, cz, Vector3(x1, 0, z0), Vector3(x1, 0, z0 + c_ne), Vector3(x1 - c_ne, 0, z0))
			if c_se > 0.0:
				_fill_chamfer_floor_patch(st_grass, st_water, st_cliff, uv_stone_b, cx, cz + 1, cx + 1, cz, Vector3(x1, 0, z1), Vector3(x1 - c_se, 0, z1), Vector3(x1, 0, z1 - c_se))
			if c_sw > 0.0:
				_fill_chamfer_floor_patch(st_grass, st_water, st_cliff, uv_stone_b, cx, cz + 1, cx - 1, cz, Vector3(x0, 0, z1), Vector3(x0, 0, z1 - c_sw), Vector3(x0 + c_sw, 0, z1))

			var wall_pts: Array[Vector3] = [
				Vector3(x0 + c_nw, y_top, z0),
				Vector3(x1 - c_ne, y_top, z0),
				Vector3(x1,        y_top, z0 + c_ne),
				Vector3(x1,        y_top, z1 - c_se),
				Vector3(x1 - c_se, y_top, z1),
				Vector3(x0 + c_sw, y_top, z1),
				Vector3(x0,        y_top, z1 - c_sw),
				Vector3(x0,        y_top, z0 + c_nw)
			]

			if drop_n:
				_add_cliff_wall_collider(Vector3((x0 + x1) * 0.5, (y_top + _neighbor_floor_y(cx, cz - 1)) * 0.5, z0 + 0.08), Vector3(cell_size_m * 0.92, maxf(y_top - _neighbor_floor_y(cx, cz - 1), 0.4), 0.18))
				_build_cliff_segment(st_cliff, top_pts[0], top_pts[1], wall_pts[0], wall_pts[1], y_top, _neighbor_floor_y(cx, cz - 1), Vector3(0, 0, -1), uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, cx * 7 + cz * 13)
			if c_ne > 0.0:
				_build_cliff_segment(st_cliff, top_pts[1], top_pts[2], wall_pts[1], wall_pts[2], y_top, _neighbor_floor_y(cx, cz - 1), Vector3(0.7071, 0, -0.7071), uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, cx * 11 + cz * 17 + 1)
			if drop_e:
				_add_cliff_wall_collider(Vector3(x1 - 0.08, (y_top + _neighbor_floor_y(cx + 1, cz)) * 0.5, (z0 + z1) * 0.5), Vector3(0.18, maxf(y_top - _neighbor_floor_y(cx + 1, cz), 0.4), cell_size_m * 0.92))
				_build_cliff_segment(st_cliff, top_pts[2], top_pts[3], wall_pts[2], wall_pts[3], y_top, _neighbor_floor_y(cx + 1, cz), Vector3(1, 0, 0), uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, cx * 19 + cz * 5 + 2)
			if c_se > 0.0:
				_build_cliff_segment(st_cliff, top_pts[3], top_pts[4], wall_pts[3], wall_pts[4], y_top, _neighbor_floor_y(cx, cz + 1), Vector3(0.7071, 0, 0.7071), uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, cx * 23 + cz * 7 + 3)
			if drop_s:
				_add_cliff_wall_collider(Vector3((x0 + x1) * 0.5, (y_top + _neighbor_floor_y(cx, cz + 1)) * 0.5, z1 - 0.08), Vector3(cell_size_m * 0.92, maxf(y_top - _neighbor_floor_y(cx, cz + 1), 0.4), 0.18))
				_build_cliff_segment(st_cliff, top_pts[4], top_pts[5], wall_pts[4], wall_pts[5], y_top, _neighbor_floor_y(cx, cz + 1), Vector3(0, 0, 1), uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, cx * 29 + cz * 11 + 4)
			if c_sw > 0.0:
				_build_cliff_segment(st_cliff, top_pts[5], top_pts[6], wall_pts[5], wall_pts[6], y_top, _neighbor_floor_y(cx, cz + 1), Vector3(-0.7071, 0, 0.7071), uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, cx * 31 + cz * 3 + 5)
			if drop_w:
				_add_cliff_wall_collider(Vector3(x0 + 0.08, (y_top + _neighbor_floor_y(cx - 1, cz)) * 0.5, (z0 + z1) * 0.5), Vector3(0.18, maxf(y_top - _neighbor_floor_y(cx - 1, cz), 0.4), cell_size_m * 0.92))
				_build_cliff_segment(st_cliff, top_pts[6], top_pts[7], wall_pts[6], wall_pts[7], y_top, _neighbor_floor_y(cx - 1, cz), Vector3(-1, 0, 0), uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, cx * 37 + cz * 19 + 6)
			if c_nw > 0.0:
				_build_cliff_segment(st_cliff, top_pts[7], top_pts[0], wall_pts[7], wall_pts[0], y_top, _neighbor_floor_y(cx, cz - 1), Vector3(-0.7071, 0, -0.7071), uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, cx * 41 + cz * 23 + 7)

	# 外围远景按边界高差自然无缝延展 (消除北侧/南侧/东西两侧人工断层框线与旋转视角裂缝)
	_build_outer_horizon_apron(st_grass, st_cliff, uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss)

	st_grass.index()
	st_cliff.index()
	st_water.index()
	grass_mesh_inst.mesh = st_grass.commit()
	cliff_mesh_inst.mesh = st_cliff.commit()
	water_mesh_inst.mesh = st_water.commit()


func _neighbor_floor_y(nx: int, nz: int) -> float:
	var nlv: int = get_level(nx, nz)
	var ny: float = tier_y(nlv)
	if is_water(nx, nz):
		ny -= RIVERBED_DROP
	return ny


func _surface_vertex_color(surf_id: int, ao: float = 1.0) -> Color:
	if surf_id == 1:
		return Color(1.0, 0.0, 0.0, ao)
	elif surf_id == 2:
		return Color(0.0, 1.0, 0.0, ao)
	elif surf_id == 3:
		return Color(0.0, 0.0, 1.0, ao)
	return Color(0.0, 0.0, 0.0, ao)


func _fill_chamfer_floor_patch(
	st_grass: SurfaceTool,
	st_water: SurfaceTool,
	st_cliff: SurfaceTool,
	uv_bed: Vector2,
	nx1: int,
	nz1: int,
	nx2: int,
	nz2: int,
	p_corner: Vector3,
	p_a: Vector3,
	p_b: Vector3
) -> void:
	var nlv: int = get_level(nx1, nz1)
	var both_water: bool = is_water(nx1, nz1) and is_water(nx2, nz2)
	if both_water:
		var wy: float = tier_y(nlv) - WATER_DROP
		var by: float = tier_y(nlv) - RIVERBED_DROP
		var wc: Color = Color(0.0, 0.92, 0.0, 1.0)
		var bc: Color = Color.WHITE
		_emit_tri(st_water, Vector3(p_corner.x, wy, p_corner.z), Vector3(p_a.x, wy, p_a.z), Vector3(p_b.x, wy, p_b.z), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, wc, wc, wc)
		_emit_tri(st_cliff, Vector3(p_corner.x, by, p_corner.z), Vector3(p_a.x, by, p_a.z), Vector3(p_b.x, by, p_b.z), Vector3.UP, uv_bed, uv_bed, uv_bed, bc, bc, bc)
	else:
		var gy: float = tier_y(nlv)
		var sc: Color = _surface_vertex_color(get_surface(nx1, nz1), 0.70)
		_emit_tri(st_grass, Vector3(p_corner.x, gy, p_corner.z), Vector3(p_a.x, gy, p_a.z), Vector3(p_b.x, gy, p_b.z), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, sc, sc, sc)


func _build_cliff_segment(
	st: SurfaceTool,
	lip_a: Vector3, lip_b: Vector3,
	wall_a: Vector3, wall_b: Vector3,
	y_top: float, y_bot: float,
	out_n: Vector3,
	uv_lip: Vector2, uv_earth: Vector2, uv_earth_deep: Vector2,
	uv_stone_a: Vector2, uv_stone_b: Vector2, uv_moss: Vector2,
	seed_i: int
) -> void:
	if lip_a.distance_squared_to(lip_b) < 0.0002:
		return
	var has_overhang: bool = (
		Vector2(lip_a.x, lip_a.z).distance_squared_to(Vector2(wall_a.x, wall_a.z)) > 0.0001
		or Vector2(lip_b.x, lip_b.z).distance_squared_to(Vector2(wall_b.x, wall_b.z)) > 0.0001
	)
	var y_lip_bot: float = y_top - LIP_THICK
	var la_top: Vector3 = Vector3(lip_a.x, y_top, lip_a.z)
	var lb_top: Vector3 = Vector3(lip_b.x, y_top, lip_b.z)
	var la_bot: Vector3 = Vector3(lip_a.x, y_lip_bot, lip_a.z)
	var lb_bot: Vector3 = Vector3(lip_b.x, y_lip_bot, lip_b.z)

	_emit_quad(st, la_bot, la_top, lb_top, lb_bot, out_n, uv_lip)
	if has_overhang:
		var wa_soffit: Vector3 = Vector3(wall_a.x, y_lip_bot - 0.05, wall_a.z)
		var wb_soffit: Vector3 = Vector3(wall_b.x, y_lip_bot - 0.05, wall_b.z)
		var soffit_n: Vector3 = (out_n + Vector3.DOWN * 1.35).normalized()
		_emit_quad(st, wa_soffit, la_bot, lb_bot, wb_soffit, soffit_n, uv_lip)

	var y_earth_top: float = (y_lip_bot - 0.03) if has_overhang else y_lip_bot
	var y_earth_bot: float = y_bot - 0.08
	if y_earth_top <= y_earth_bot + 0.02:
		return
	var y_mid: float = lerpf(y_earth_bot, y_earth_top, 0.34)

	var wa_t: Vector3 = Vector3(wall_a.x, y_earth_top, wall_a.z)
	var wb_t: Vector3 = Vector3(wall_b.x, y_earth_top, wall_b.z)
	var wa_m: Vector3 = Vector3(wall_a.x, y_mid, wall_a.z)
	var wb_m: Vector3 = Vector3(wall_b.x, y_mid, wall_b.z)
	var wa_b: Vector3 = Vector3(wall_a.x, y_earth_bot, wall_a.z)
	var wb_b: Vector3 = Vector3(wall_b.x, y_earth_bot, wall_b.z)

	_emit_quad(st, wa_m, wa_t, wb_t, wb_m, out_n, uv_earth)
	_emit_quad(st, wa_b, wa_m, wb_m, wb_b, out_n, uv_earth_deep)

	var seg_len: float = wall_a.distance_to(wall_b)
	var cliff_h: float = y_earth_top - y_bot
	if has_overhang and seg_len >= 0.75 and cliff_h >= 0.55 and seg_len <= 4.5:
		var tangent: Vector3 = (wall_b - wall_a).normalized()
		var n_stones: int = 2 if seg_len > 1.35 else 1
		for si in range(n_stones):
			var h1: float = _hash_i(seed_i * 17 + si * 31)
			var h2: float = _hash_i(seed_i * 29 + si * 43 + 7)
			var along_t: float = (0.28 + float(si) * 0.44) + (h1 - 0.5) * 0.14
			var sy: float = y_bot + 0.24 + h2 * maxf(0.18, cliff_h - 0.52)
			var st_w: float = 0.36 + h1 * 0.20
			var st_h: float = 0.24 + h2 * 0.16
			var base_p: Vector3 = wall_a.lerp(wall_b, clampf(along_t, 0.20, 0.80))
			var stone_c: Vector3 = Vector3(base_p.x, sy, base_p.z) + out_n * 0.045
			var suv: Vector2 = uv_moss if ((seed_i + si) % 5 == 0) else (uv_stone_a if ((seed_i + si) % 2 == 0) else uv_stone_b)
			_add_oriented_box(st, stone_c, tangent, out_n, Vector3(st_w, st_h, 0.14), suv)


func _emit_water_bank_span(
	st_cliff: SurfaceTool,
	pa: Vector3,
	pb: Vector3,
	y_top: float,
	y_bed: float,
	in_dir: Vector3,
	uv_earth_deep: Vector2,
	uv_stone_a: Vector2,
	uv_moss: Vector2,
	bank_seed: float,
	add_stone: bool
) -> void:
	if pa.distance_squared_to(pb) < 0.0004:
		return
	var ka_t: Vector3 = Vector3(pa.x, y_top, pa.z)
	var kb_t: Vector3 = Vector3(pb.x, y_top, pb.z)
	var ka_b: Vector3 = Vector3(pa.x, y_bed, pa.z)
	var kb_b: Vector3 = Vector3(pb.x, y_bed, pb.z)
	_emit_quad(st_cliff, ka_b, ka_t, kb_t, kb_b, in_dir, uv_earth_deep)
	if add_stone:
		var mid_bank: Vector3 = ka_t.lerp(kb_t, 0.25 + 0.50 * bank_seed) + in_dir * 0.08 + Vector3(0.0, -0.16, 0.0)
		var tang_b: Vector3 = (kb_t - ka_t).normalized()
		_add_oriented_box(
			st_cliff,
			mid_bank,
			tang_b,
			in_dir,
			Vector3(0.16 + 0.51 * bank_seed, 0.14 + 0.08 * bank_seed, 0.12 + 0.23 * bank_seed),
			uv_stone_a if bank_seed > 0.6 else uv_moss
		)


func _build_water_cell_and_waterfalls(
	st_grass: SurfaceTool, st_cliff: SurfaceTool, st_water: SurfaceTool,
	cx: int, cz: int, lv: int,
	x0: float, x1: float, z0: float, z1: float, y_top: float,
	_uv_earth: Vector2, uv_earth_deep: Vector2,
	uv_stone_a: Vector2, uv_stone_b: Vector2, uv_stone_slate: Vector2, uv_moss: Vector2
) -> void:
	var y_water: float = y_top - WATER_DROP
	var y_bed: float = y_top - RIVERBED_DROP

	var b0: Vector3 = Vector3(x0, y_bed, z0)
	var b1: Vector3 = Vector3(x1, y_bed, z0)
	var b2: Vector3 = Vector3(x1, y_bed, z1)
	var b3: Vector3 = Vector3(x0, y_bed, z1)
	_emit_quad(st_cliff, b3, b0, b1, b2, Vector3.UP, uv_stone_b)

	# Soft 45-degree grassy corner fillets where two orthogonal sides meet same-level dry land
	var dry_n: bool = (get_level(cx, cz - 1) == lv and not is_water(cx, cz - 1) and get_ramp_at(cx, cz - 1).is_empty())
	var dry_e: bool = (get_level(cx + 1, cz) == lv and not is_water(cx + 1, cz) and get_ramp_at(cx + 1, cz).is_empty())
	var dry_s: bool = (get_level(cx, cz + 1) == lv and not is_water(cx, cz + 1) and get_ramp_at(cx, cz + 1).is_empty())
	var dry_w: bool = (get_level(cx - 1, cz) == lv and not is_water(cx - 1, cz) and get_ramp_at(cx - 1, cz).is_empty())
	var cut_nw: float = WATER_CORNER_CUT if (dry_n and dry_w) else 0.0
	var cut_ne: float = WATER_CORNER_CUT if (dry_n and dry_e) else 0.0
	var cut_se: float = WATER_CORNER_CUT if (dry_s and dry_e) else 0.0
	var cut_sw: float = WATER_CORNER_CUT if (dry_s and dry_w) else 0.0

	if cut_nw > 0.0:
		var c_nw: Color = _surface_vertex_color(get_surface(cx, cz - 1), 0.92)
		_emit_tri(st_grass, Vector3(x0, y_top, z0), Vector3(x0 + cut_nw, y_top, z0), Vector3(x0, y_top, z0 + cut_nw), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_nw, c_nw, c_nw)
		_emit_water_bank_span(st_cliff, Vector3(x0, 0.0, z0 + cut_nw), Vector3(x0 + cut_nw, 0.0, z0), y_top, y_bed, Vector3(0.7071, 0.0, 0.7071), uv_earth_deep, uv_stone_a, uv_moss, _hash_i(cx * 31 + cz * 17 + 1), true)
	if cut_ne > 0.0:
		var c_ne: Color = _surface_vertex_color(get_surface(cx, cz - 1), 0.92)
		_emit_tri(st_grass, Vector3(x1, y_top, z0), Vector3(x1, y_top, z0 + cut_ne), Vector3(x1 - cut_ne, y_top, z0), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_ne, c_ne, c_ne)
		_emit_water_bank_span(st_cliff, Vector3(x1 - cut_ne, 0.0, z0), Vector3(x1, 0.0, z0 + cut_ne), y_top, y_bed, Vector3(-0.7071, 0.0, 0.7071), uv_earth_deep, uv_stone_a, uv_moss, _hash_i(cx * 37 + cz * 23 + 2), true)
	if cut_se > 0.0:
		var c_se: Color = _surface_vertex_color(get_surface(cx, cz + 1), 0.92)
		_emit_tri(st_grass, Vector3(x1, y_top, z1), Vector3(x1 - cut_se, y_top, z1), Vector3(x1, y_top, z1 - cut_se), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_se, c_se, c_se)
		_emit_water_bank_span(st_cliff, Vector3(x1, 0.0, z1 - cut_se), Vector3(x1 - cut_se, 0.0, z1), y_top, y_bed, Vector3(-0.7071, 0.0, -0.7071), uv_earth_deep, uv_stone_a, uv_moss, _hash_i(cx * 41 + cz * 29 + 3), true)
	if cut_sw > 0.0:
		var c_sw: Color = _surface_vertex_color(get_surface(cx, cz + 1), 0.92)
		_emit_tri(st_grass, Vector3(x0, y_top, z1), Vector3(x0, y_top, z1 - cut_sw), Vector3(x0 + cut_sw, y_top, z1), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_sw, c_sw, c_sw)
		_emit_water_bank_span(st_cliff, Vector3(x0 + cut_sw, 0.0, z1), Vector3(x0, 0.0, z1 - cut_sw), y_top, y_bed, Vector3(0.7071, 0.0, -0.7071), uv_earth_deep, uv_stone_a, uv_moss, _hash_i(cx * 43 + cz * 31 + 4), true)

	var dirs: Array = [
		["N", cx, cz - 1, Vector3(x0 + cut_nw, 0, z0), Vector3(x1 - cut_ne, 0, z0), Vector3(0, 0, -1), Vector3(0, 0, 1),  8, Vector2i(cx - 1, cz - 1), 4, Vector2i(cx + 1, cz - 1)],
		["E", cx + 1, cz, Vector3(x1, 0, z0 + cut_ne), Vector3(x1, 0, z1 - cut_se), Vector3(1, 0, 0),  Vector3(-1, 0, 0), 1, Vector2i(cx + 1, cz - 1), 8, Vector2i(cx + 1, cz + 1)],
		["S", cx, cz + 1, Vector3(x1 - cut_se, 0, z1), Vector3(x0 + cut_sw, 0, z1), Vector3(0, 0, 1),  Vector3(0, 0, -1), 2, Vector2i(cx + 1, cz + 1), 1, Vector2i(cx - 1, cz + 1)],
		["W", cx - 1, cz, Vector3(x0, 0, z1 - cut_sw), Vector3(x0, 0, z0 + cut_nw), Vector3(-1, 0, 0), Vector3(1, 0, 0),  4, Vector2i(cx - 1, cz + 1), 2, Vector2i(cx - 1, cz - 1)]
	]

	var shore_n: float = 0.0
	var shore_e: float = 0.0
	var shore_s: float = 0.0
	var shore_w: float = 0.0

	for d in dirs:
		var dname: String = String(d[0])
		var nx: int = int(d[1])
		var nz: int = int(d[2])
		var pa: Vector3 = d[3]
		var pb: Vector3 = d[4]
		var out_dir: Vector3 = d[5]
		var in_dir: Vector3 = d[6]
		var bit_a: int = int(d[7])
		var adj_a: Vector2i = d[8]
		var bit_b: int = int(d[9])
		var adj_b: Vector2i = d[10]

		var n_lv: int = get_level(nx, nz)
		var n_water: bool = is_water(nx, nz)
		var bank_seed: float = _hash_i(cx * 133 + cz * 71 + nx * 23 + nz * 11)

		if n_lv == lv and not n_water:
			_emit_water_bank_span(st_cliff, pa, pb, y_top, y_bed, in_dir, uv_earth_deep, uv_stone_a, uv_moss, bank_seed, true)
			if dname == "N": shore_n = 1.0
			elif dname == "E": shore_e = 1.0
			elif dname == "S": shore_s = 1.0
			elif dname == "W": shore_w = 1.0
		elif n_lv > lv:
			if n_water:
				if dname == "N": shore_n = 0.85
				elif dname == "E": shore_e = 0.85
				elif dname == "S": shore_s = 0.85
				elif dname == "W": shore_w = 0.85
			else:
				if dname == "N": shore_n = 1.0
				elif dname == "E": shore_e = 1.0
				elif dname == "S": shore_s = 1.0
				elif dname == "W": shore_w = 1.0
				# 高层邻格已由 _build_cliff_segment 垂直或 45° 削角向下闭合至河床 y_bed - 0.08；
				# 仅在邻格为斜坡，或邻格 45° 削角角点铺设了干草小三角 (另一侧非水格) 时，在 y_top 以下精确封口河岸，绝不越过 y_top 形成泥坝!
				if not get_ramp_at(nx, nz).is_empty():
					_emit_water_bank_span(st_cliff, pa, pb, y_top, y_bed, in_dir, uv_earth_deep, uv_stone_a, uv_moss, bank_seed, false)
				else:
					var n_cmask: int = get_effective_chamfer_mask(nx, nz)
					var cut_t: float = clampf(CHAMFER_CUT / maxf(cell_size_m, 0.01), 0.0, 0.49)
					if (n_cmask & bit_a) != 0 and not is_water(adj_a.x, adj_a.y):
						_emit_water_bank_span(st_cliff, pa, pa.lerp(pb, cut_t), y_top, y_bed, in_dir, uv_earth_deep, uv_stone_a, uv_moss, bank_seed, false)
					if (n_cmask & bit_b) != 0 and not is_water(adj_b.x, adj_b.y):
						_emit_water_bank_span(st_cliff, pa.lerp(pb, 1.0 - cut_t), pb, y_top, y_bed, in_dir, uv_earth_deep, uv_stone_a, uv_moss, bank_seed, false)
		elif n_lv < lv:
			if dname == "N": shore_n = 0.85
			elif dname == "E": shore_e = 0.85
			elif dname == "S": shore_s = 0.85
			elif dname == "W": shore_w = 0.85

			var y_lower_floor: float = _neighbor_floor_y(nx, nz)
			var wf_top_col: float = y_top + 0.55
			var wf_col_h: float = maxf(wf_top_col - y_lower_floor, 0.6)
			var wf_mid: Vector3 = pa.lerp(pb, 0.5) - out_dir * 0.09
			var wf_col_sz: Vector3 = (
				Vector3(cell_size_m * 0.92, wf_col_h, 0.18)
				if absf(out_dir.z) > 0.5
				else Vector3(0.18, wf_col_h, cell_size_m * 0.92)
			)
			_add_cliff_wall_collider(Vector3(wf_mid.x, (y_lower_floor + wf_top_col) * 0.5, wf_mid.z), wf_col_sz)

			var y_lower_surf: float = tier_y(n_lv) - (WATER_DROP if n_water else 0.0)
			var y_lower_bed: float = y_lower_floor - 0.08
			var wa_t: Vector3 = Vector3(pa.x, y_water - 0.02, pa.z)
			var wb_t: Vector3 = Vector3(pb.x, y_water - 0.02, pb.z)
			var wa_b: Vector3 = Vector3(pa.x, y_lower_bed, pa.z)
			var wb_b: Vector3 = Vector3(pb.x, y_lower_bed, pb.z)
			_emit_quad(st_cliff, wa_b, wa_t, wb_t, wb_b, out_dir, uv_stone_slate)

			var tang_w: Vector3 = (pb - pa).normalized()
			for side_t in [0.09, 0.91]:
				var rp: Vector3 = pa.lerp(pb, side_t)
				_add_oriented_box(st_cliff, Vector3(rp.x, y_water - 0.04, rp.z) + out_dir * 0.10, tang_w, out_dir, Vector3(0.38, 0.36, 0.30), uv_moss if side_t < 0.5 else uv_stone_slate)
				_add_oriented_box(st_cliff, Vector3(rp.x, y_lower_surf + 0.16, rp.z) + out_dir * 0.24, tang_w, out_dir, Vector3(0.42, 0.34, 0.34), uv_stone_a if side_t < 0.5 else uv_moss)

			var wf_a: Vector3 = pa.lerp(pb, 0.13)
			var wf_b: Vector3 = pa.lerp(pb, 0.87)
			var crest_in_a: Vector3 = Vector3(wf_a.x, y_water, wf_a.z) - out_dir * 0.06
			var crest_in_b: Vector3 = Vector3(wf_b.x, y_water, wf_b.z) - out_dir * 0.06
			var crest_out_a: Vector3 = Vector3(wf_a.x, y_water - 0.10, wf_a.z) + out_dir * 0.18
			var crest_out_b: Vector3 = Vector3(wf_b.x, y_water - 0.10, wf_b.z) + out_dir * 0.18
			var foot_a: Vector3 = Vector3(wf_a.x, y_lower_surf + 0.02, wf_a.z) + out_dir * 0.24
			var foot_b: Vector3 = Vector3(wf_b.x, y_lower_surf + 0.02, wf_b.z) + out_dir * 0.24
			var foam_far_a: Vector3 = Vector3(wf_a.x, y_lower_surf + 0.03, wf_a.z) + out_dir * 0.78
			var foam_far_b: Vector3 = Vector3(wf_b.x, y_lower_surf + 0.03, wf_b.z) + out_dir * 0.78

			var wf_col: Color = Color(1.0, 1.0, 0.0, 1.0)
			_emit_quad_uv_col(st_water, crest_out_a, crest_in_a, crest_in_b, crest_out_b, (Vector3.UP + out_dir).normalized(), Vector2(0, 0.16), Vector2(0, 0.0), Vector2(1, 0.0), Vector2(1, 0.16), wf_col)
			_emit_quad_uv_col(st_water, foot_a, crest_out_a, crest_out_b, foot_b, out_dir, Vector2(0, 0.86), Vector2(0, 0.16), Vector2(1, 0.16), Vector2(1, 0.86), wf_col)
			_emit_quad_uv_col(st_water, foam_far_a, foot_a, foot_b, foam_far_b, Vector3.UP, Vector2(0, 1.0), Vector2(0, 0.84), Vector2(1, 0.84), Vector2(1, 1.0), wf_col)

	var xm: float = (x0 + x1) * 0.5
	var zm: float = (z0 + z1) * 0.5
	var c_nw_w: Color = Color(0.0, maxf(shore_n, shore_w), 0.0, 1.0)
	var c_n_w:  Color = Color(0.0, shore_n, 0.0, 1.0)
	var c_ne_w: Color = Color(0.0, maxf(shore_n, shore_e), 0.0, 1.0)
	var c_e_w:  Color = Color(0.0, shore_e, 0.0, 1.0)
	var c_se_w: Color = Color(0.0, maxf(shore_s, shore_e), 0.0, 1.0)
	var c_s_w:  Color = Color(0.0, shore_s, 0.0, 1.0)
	var c_sw_w: Color = Color(0.0, maxf(shore_s, shore_w), 0.0, 1.0)
	var c_w_w:  Color = Color(0.0, shore_w, 0.0, 1.0)
	var c_mid:  Color = Color(0.0, clampf((shore_n + shore_e + shore_s + shore_w) * 0.18, 0.0, 0.65), 0.0, 1.0)

	var p_nw: Vector3 = Vector3(x0, y_water, z0)
	var p_n:  Vector3 = Vector3(xm, y_water, z0)
	var p_ne: Vector3 = Vector3(x1, y_water, z0)
	var p_e:  Vector3 = Vector3(x1, y_water, zm)
	var p_se: Vector3 = Vector3(x1, y_water, z1)
	var p_s:  Vector3 = Vector3(xm, y_water, z1)
	var p_sw: Vector3 = Vector3(x0, y_water, z1)
	var p_w:  Vector3 = Vector3(x0, y_water, zm)
	var p_m:  Vector3 = Vector3(xm, y_water, zm)

	_emit_water_subquad(st_water, p_nw, p_n, p_m, p_w, c_nw_w, c_n_w, c_mid, c_w_w)
	_emit_water_subquad(st_water, p_n, p_ne, p_e, p_m, c_n_w, c_ne_w, c_e_w, c_mid)
	_emit_water_subquad(st_water, p_m, p_e, p_se, p_s, c_mid, c_e_w, c_se_w, c_s_w)
	_emit_water_subquad(st_water, p_w, p_m, p_s, p_sw, c_w_w, c_mid, c_s_w, c_sw_w)


func _build_stone_incline_ramp(
	st_cliff: SurfaceTool, st_grass: SurfaceTool,
	x0: float, x1: float, z0: float, z1: float, y_low: float,
	ramp_rise: float,
	rdir: String,
	uv_stone_a: Vector2, uv_stone_b: Vector2, uv_stone_slate: Vector2
) -> void:
	_emit_grass_rect(st_grass, x0, x1, z0, z1, y_low, Color(0, 0, 0, 0.72))

	var cx_w: float = (x0 + x1) * 0.5
	var cz_w: float = (z0 + z1) * 0.5
	var fwd: Vector3 = Vector3(0, 0, -1)
	var right: Vector3 = Vector3(1, 0, 0)
	if rdir == "south":
		fwd = Vector3(0, 0, 1); right = Vector3(-1, 0, 0)
	elif rdir == "east":
		fwd = Vector3(1, 0, 0); right = Vector3(0, 0, 1)
	elif rdir == "west":
		fwd = Vector3(-1, 0, 0); right = Vector3(0, 0, -1)

	var eff_rise: float = maxf(ramp_rise, layer_height_m)
	var n_steps: int = maxi(6, int(round(eff_rise / maxf(layer_height_m, 0.5))) * 6)
	var step_run: float = cell_size_m / float(n_steps)
	var step_rise: float = eff_rise / float(n_steps)

	for si in range(n_steps):
		var h_top: float = y_low + float(si + 1) * step_rise
		var dist_offset: float = (-0.5 * cell_size_m) + (float(si) + 0.5) * step_run
		var tread_c: Vector3 = Vector3(cx_w, (y_low - 0.12 + h_top) * 0.5, cz_w) + fwd * dist_offset
		var tread_sz: Vector3 = Vector3(cell_size_m - 0.30, (h_top - (y_low - 0.12)), step_run + 0.04)
		_add_oriented_box(st_cliff, tread_c, right, fwd, tread_sz, uv_stone_b if (si % 2 == 0) else uv_stone_a)

	for side_s in [-1.0, 1.0]:
		for ki in range(3):
			var kt: float = (float(ki) + 0.5) / 3.0
			var kh: float = y_low + kt * eff_rise + 0.22
			var kd: float = (-0.5 + kt) * cell_size_m
			var kp: Vector3 = Vector3(cx_w, (y_low - 0.12 + kh) * 0.5, cz_w) + right * (side_s * (cell_size_m * 0.5 - 0.11)) + fwd * kd
			_add_oriented_box(st_cliff, kp, right, fwd, Vector3(0.22, kh - (y_low - 0.12), cell_size_m / 3.0 + 0.04), uv_stone_slate)


func _build_outer_horizon_apron(
	st_grass: SurfaceTool,
	st_cliff: SurfaceTool,
	uv_lip: Vector2, uv_earth: Vector2, uv_earth_deep: Vector2,
	uv_stone_a: Vector2, uv_stone_b: Vector2, uv_moss: Vector2
) -> void:
	var gx0: float = origin_x
	var gx1: float = origin_x + float(cols) * cell_size_m
	var gz0: float = origin_z
	var gz1: float = origin_z + float(rows) * cell_size_m
	var far: float = 85.0
	var c_grass: Color = Color(0, 0, 0, 1)

	# 构建连续共享顶点的柔坡地平线裙边: 在南北网格边界处 100% 精确贴合每格高度零裂缝，向外 1.8m 平滑过渡并闭合侧向过渡三角面!
	var n_knots_y: Array[float] = []
	var s_knots_y: Array[float] = []
	n_knots_y.resize(cols + 1)
	s_knots_y.resize(cols + 1)
	for i in range(cols + 1):
		var lv_nl: int = get_level(maxi(i - 1, 0), 0)
		var lv_nr: int = get_level(mini(i, cols - 1), 0)
		n_knots_y[i] = (tier_y(lv_nl) + tier_y(lv_nr)) * 0.5
		var lv_sl: int = get_level(maxi(i - 1, 0), rows - 1)
		var lv_sr: int = get_level(mini(i, cols - 1), rows - 1)
		s_knots_y[i] = (tier_y(lv_sl) + tier_y(lv_sr)) * 0.5

	var blend_d: float = 1.8
	for cx in range(cols):
		var x0: float = origin_x + float(cx) * cell_size_m
		var x1: float = x0 + cell_size_m
		var xm: float = (x0 + x1) * 0.5

		# 北侧近端精确贴合带 (gz0 - blend_d .. gz0) + 远端连续草坡 (-far .. gz0 - blend_d)
		var yn_c: float = tier_y(get_level(cx, 0))
		var yn_l: float = n_knots_y[cx]
		var yn_r: float = n_knots_y[cx + 1]
		var p_n_sw: Vector3 = Vector3(x0, yn_c, gz0)
		var p_n_sm: Vector3 = Vector3(xm, yn_c, gz0)
		var p_n_se: Vector3 = Vector3(x1, yn_c, gz0)
		var p_n_nw: Vector3 = Vector3(x0, yn_l, gz0 - blend_d)
		var p_n_nm: Vector3 = Vector3(xm, yn_c, gz0 - blend_d)
		var p_n_ne: Vector3 = Vector3(x1, yn_r, gz0 - blend_d)
		_emit_tri(st_grass, p_n_sw, p_n_nw, p_n_nm, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_n_sw, p_n_nm, p_n_sm, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_n_sm, p_n_nm, p_n_ne, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_n_sm, p_n_ne, p_n_se, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		if absf(yn_c - yn_l) > 0.01:
			var n_side_l: Vector3 = Vector3(-1.0 if yn_c > yn_l else 1.0, 0.35, 0.0).normalized()
			_emit_tri(st_grass, Vector3(x0, yn_l, gz0), p_n_nw, p_n_sw, n_side_l, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		if absf(yn_c - yn_r) > 0.01:
			var n_side_r: Vector3 = Vector3(1.0 if yn_c > yn_r else -1.0, 0.35, 0.0).normalized()
			_emit_tri(st_grass, p_n_se, p_n_ne, Vector3(x1, yn_r, gz0), n_side_r, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)

		var p_n_fw: Vector3 = Vector3(x0, yn_l, -far)
		var p_n_fm: Vector3 = Vector3(xm, yn_c, -far)
		var p_n_fe: Vector3 = Vector3(x1, yn_r, -far)
		_emit_tri(st_grass, p_n_nw, p_n_fw, p_n_fm, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_n_nw, p_n_fm, p_n_nm, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_n_nm, p_n_fm, p_n_fe, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_n_nm, p_n_fe, p_n_ne, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)

		# 南侧近端精确贴合带 (gz1 .. gz1 + blend_d) + 闭合相邻边缘格高差侧向三角面 + 远端连续草坡 (gz1 + blend_d .. far)
		var ys_c: float = tier_y(get_level(cx, rows - 1))
		var ys_l: float = s_knots_y[cx]
		var ys_r: float = s_knots_y[cx + 1]
		var p_s_nw: Vector3 = Vector3(x0, ys_c, gz1)
		var p_s_nm: Vector3 = Vector3(xm, ys_c, gz1)
		var p_s_ne: Vector3 = Vector3(x1, ys_c, gz1)
		var p_s_mw: Vector3 = Vector3(x0, ys_l, gz1 + blend_d)
		var p_s_mm: Vector3 = Vector3(xm, ys_c, gz1 + blend_d)
		var p_s_me: Vector3 = Vector3(x1, ys_r, gz1 + blend_d)
		_emit_tri(st_grass, p_s_nw, p_s_nm, p_s_mm, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_s_nw, p_s_mm, p_s_mw, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_s_nm, p_s_ne, p_s_me, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_s_nm, p_s_me, p_s_mm, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		if absf(ys_c - ys_l) > 0.01:
			var s_side_l: Vector3 = Vector3(-1.0 if ys_c > ys_l else 1.0, 0.35, 0.0).normalized()
			_emit_tri(st_grass, Vector3(x0, ys_l, gz1), p_s_nw, p_s_mw, s_side_l, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		if absf(ys_c - ys_r) > 0.01:
			var s_side_r: Vector3 = Vector3(1.0 if ys_c > ys_r else -1.0, 0.35, 0.0).normalized()
			_emit_tri(st_grass, p_s_ne, Vector3(x1, ys_r, gz1), p_s_me, s_side_r, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)

		var p_s_fw: Vector3 = Vector3(x0, ys_l, far)
		var p_s_fm: Vector3 = Vector3(xm, ys_c, far)
		var p_s_fe: Vector3 = Vector3(x1, ys_r, far)
		_emit_tri(st_grass, p_s_mw, p_s_mm, p_s_fm, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_s_mw, p_s_fm, p_s_fw, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_s_mm, p_s_me, p_s_fe, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)
		_emit_tri(st_grass, p_s_mm, p_s_fe, p_s_fm, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_grass, c_grass, c_grass)

	# 西侧与东侧延伸 (双向闭合朝南与朝北的横向断层泥崖，彻底消除旋转相机时的 85m 天际裂缝!)
	for cz in range(rows):
		var z0: float = origin_z + float(cz) * cell_size_m
		var z1: float = z0 + cell_size_m
		var yw_c: float = tier_y(get_level(0, cz))
		var ye_c: float = tier_y(get_level(cols - 1, cz))
		var w_drop_n: bool = (cz > 0) and (get_level(0, cz - 1) < get_level(0, cz))
		var e_drop_n: bool = (cz > 0) and (get_level(cols - 1, cz - 1) < get_level(cols - 1, cz))
		var w_drop_s: bool = (cz < rows - 1) and (get_level(0, cz + 1) < get_level(0, cz))
		var e_drop_s: bool = (cz < rows - 1) and (get_level(cols - 1, cz + 1) < get_level(cols - 1, cz))
		var woh_n: float = LIP_OVERHANG if w_drop_n else 0.0
		var eoh_n: float = LIP_OVERHANG if e_drop_n else 0.0
		var woh_s: float = LIP_OVERHANG if w_drop_s else 0.0
		var eoh_s: float = LIP_OVERHANG if e_drop_s else 0.0
		_emit_grass_rect(st_grass, -far, gx0, z0 - woh_n, z1 + woh_s, yw_c, c_grass)
		_emit_grass_rect(st_grass, gx1, far, z0 - eoh_n, z1 + eoh_s, ye_c, c_grass)
		if w_drop_n:
			var yw_nbot: float = tier_y(get_level(0, cz - 1))
			_emit_apron_cliff_run_x(st_cliff, -far, gx0, z0, yw_c, yw_nbot, -1.0, uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, 1600 + cz * 19)
		if e_drop_n:
			var ye_nbot: float = tier_y(get_level(cols - 1, cz - 1))
			_emit_apron_cliff_run_x(st_cliff, gx1, far, z0, ye_c, ye_nbot, -1.0, uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, 1800 + cz * 29)
		if w_drop_s:
			var yw_bot: float = tier_y(get_level(0, cz + 1))
			_emit_apron_cliff_run_x(st_cliff, -far, gx0, z1, yw_c, yw_bot, 1.0, uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, 1200 + cz * 17)
		if e_drop_s:
			var ye_bot: float = tier_y(get_level(cols - 1, cz + 1))
			_emit_apron_cliff_run_x(st_cliff, gx1, far, z1, ye_c, ye_bot, 1.0, uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss, 1400 + cz * 23)

	_emit_grass_rect(st_grass, -far, gx0, -far, gz0, tier_y(get_level(0, 0)), c_grass)
	_emit_grass_rect(st_grass, gx1, far, -far, gz0, tier_y(get_level(cols - 1, 0)), c_grass)
	_emit_grass_rect(st_grass, -far, gx0, gz1, far, tier_y(get_level(0, rows - 1)), c_grass)
	_emit_grass_rect(st_grass, gx1, far, gz1, far, tier_y(get_level(cols - 1, rows - 1)), c_grass)


func _emit_apron_cliff_run_x(
	st_cliff: SurfaceTool,
	x_min: float, x_max: float, z_wall: float,
	y_top: float, y_bot: float,
	dir_z: float,
	uv_lip: Vector2, uv_earth: Vector2, uv_earth_deep: Vector2,
	uv_stone_a: Vector2, uv_stone_b: Vector2, uv_moss: Vector2,
	seed_base: int
) -> void:
	var z_lip: float = z_wall + dir_z * LIP_OVERHANG
	var out_n: Vector3 = Vector3(0.0, 0.0, dir_z)
	var step: float = 2.0
	var x_cur: float = x_min
	var idx: int = 0
	while x_cur < x_max - 0.01:
		var x_nxt: float = minf(x_cur + (step if (x_cur > -30.0 and x_cur < 30.0) else 32.0), x_max)
		_build_cliff_segment(
			st_cliff,
			Vector3(x_cur, y_top, z_lip), Vector3(x_nxt, y_top, z_lip),
			Vector3(x_cur, y_top, z_wall), Vector3(x_nxt, y_top, z_wall),
			y_top, y_bot, out_n,
			uv_lip, uv_earth, uv_earth_deep, uv_stone_a, uv_stone_b, uv_moss,
			seed_base + idx * 7
		)
		x_cur = x_nxt
		idx += 1


func _emit_grass_rect(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, y: float, col: Color) -> void:
	var p0: Vector3 = Vector3(x0, y, z0)
	var p1: Vector3 = Vector3(x1, y, z0)
	var p2: Vector3 = Vector3(x1, y, z1)
	var p3: Vector3 = Vector3(x0, y, z1)
	_emit_tri(st, p0, p1, p2, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, col, col, col)
	_emit_tri(st, p0, p2, p3, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, col, col, col)


func _emit_water_subquad(st: SurfaceTool, p_nw: Vector3, p_ne: Vector3, p_se: Vector3, p_sw: Vector3, c_nw: Color, c_ne: Color, c_se: Color, c_sw: Color) -> void:
	_emit_tri(st, p_nw, p_ne, p_se, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_nw, c_ne, c_se)
	_emit_tri(st, p_nw, p_se, p_sw, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, c_nw, c_se, c_sw)


func _add_oriented_box(st: SurfaceTool, center: Vector3, right_axis: Vector3, fwd_axis: Vector3, size: Vector3, uv: Vector2) -> void:
	var rx: Vector3 = right_axis.normalized() * (size.x * 0.5)
	var ry_v: Vector3 = Vector3.UP * (size.y * 0.5)
	var rz: Vector3 = fwd_axis.normalized() * (size.z * 0.5)
	var n_r: Vector3 = right_axis.normalized()
	var n_f: Vector3 = fwd_axis.normalized()

	_emit_quad(st, center - rx + ry_v - rz, center + rx + ry_v - rz, center + rx + ry_v + rz, center - rx + ry_v + rz, Vector3.UP, uv)
	_emit_quad(st, center - rx - ry_v + rz, center - rx + ry_v + rz, center + rx + ry_v + rz, center + rx - ry_v + rz, n_f, uv)
	_emit_quad(st, center + rx - ry_v - rz, center + rx + ry_v - rz, center - rx + ry_v - rz, center - rx - ry_v - rz, -n_f, uv)
	_emit_quad(st, center + rx - ry_v + rz, center + rx + ry_v + rz, center + rx + ry_v - rz, center + rx - ry_v - rz, n_r, uv)
	_emit_quad(st, center - rx - ry_v - rz, center - rx + ry_v - rz, center - rx + ry_v + rz, center - rx - ry_v + rz, -n_r, uv)


func _emit_quad(st: SurfaceTool, p_bl: Vector3, p_tl: Vector3, p_tr: Vector3, p_br: Vector3, n: Vector3, uv: Vector2) -> void:
	var c: Color = Color.WHITE
	_emit_tri(st, p_bl, p_tl, p_tr, n, uv, uv, uv, c, c, c)
	_emit_tri(st, p_bl, p_tr, p_br, n, uv, uv, uv, c, c, c)


func _emit_quad_uv_col(st: SurfaceTool, p_bl: Vector3, p_tl: Vector3, p_tr: Vector3, p_br: Vector3, n: Vector3, uv_bl: Vector2, uv_tl: Vector2, uv_tr: Vector2, uv_br: Vector2, col: Color) -> void:
	_emit_tri(st, p_bl, p_tl, p_tr, n, uv_bl, uv_tl, uv_tr, col, col, col)
	_emit_tri(st, p_bl, p_tr, p_br, n, uv_bl, uv_tr, uv_br, col, col, col)


func _emit_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, col_a: Color, col_b: Color, col_c: Color) -> void:
	var pa: Vector3 = a
	var pb: Vector3 = b
	var pc: Vector3 = c
	var ua: Vector2 = uv_a
	var ub: Vector2 = uv_b
	var uc: Vector2 = uv_c
	var ca: Color = col_a
	var cb: Color = col_b
	var cc: Color = col_c
	if (pb - pa).cross(pc - pa).dot(n) > 0.0:
		pb = c; pc = b
		ub = uv_c; uc = uv_b
		cb = col_c; cc = col_b
	st.set_normal(n); st.set_uv(ua); st.set_color(ca); st.add_vertex(pa)
	st.set_normal(n); st.set_uv(ub); st.set_color(cb); st.add_vertex(pb)
	st.set_normal(n); st.set_uv(uc); st.set_color(cc); st.add_vertex(pc)


func _build_merged_row_run_colliders() -> void:
	for cz in range(rows):
		var z_mid: float = origin_z + (float(cz) + 0.5) * cell_size_m
		var cx: int = 0
		while cx < cols:
			var ramp_d: Dictionary = get_ramp_at(cx, cz)
			var lv: int = get_level(cx, cz)
			var y_top: float = tier_y(lv)
			if not ramp_d.is_empty():
				var x_mid: float = origin_x + (float(cx) + 0.5) * cell_size_m
				var rdir: String = String(ramp_d.get("dir", "north"))
				var ramp_rise: float = _get_ramp_rise_m(cx, cz, rdir)
				_add_ramp_shape_to_land(x_mid, y_top, z_mid, rdir, ramp_rise)
				cx += 1
				continue
			var wat: bool = is_water(cx, cz)
			var run_end: int = cx + 1
			while run_end < cols:
				if not get_ramp_at(run_end, cz).is_empty():
					break
				if get_level(run_end, cz) != lv or is_water(run_end, cz) != wat:
					break
				run_end += 1
			var run_len: int = run_end - cx
			var x0: float = origin_x + float(cx) * cell_size_m
			var x1: float = origin_x + float(run_end) * cell_size_m
			var col_y: float = (y_top - WATER_DROP if wat else y_top) - 0.10
			var cs: CollisionShape3D = CollisionShape3D.new()
			var box: BoxShape3D = BoxShape3D.new()
			box.size = Vector3(float(run_len) * cell_size_m, 0.22, cell_size_m)
			cs.shape = box
			cs.position = Vector3((x0 + x1) * 0.5, col_y, z_mid)
			if wat:
				_water_body.add_child(cs)
			else:
				_land_body.add_child(cs)
			active_collider_shape_count += 1
			cx = run_end


func _add_ramp_shape_to_land(x_mid: float, y_low: float, z_mid: float, ramp_dir: String, ramp_rise: float) -> void:
	if _land_body == null:
		return
	var eff_rise: float = maxf(ramp_rise, layer_height_m)
	var fwd: Vector3 = Vector3(0.0, 0.0, -1.0)
	var right: Vector3 = Vector3(1.0, 0.0, 0.0)
	if ramp_dir == "south":
		fwd = Vector3(0.0, 0.0, 1.0)
		right = Vector3(-1.0, 0.0, 0.0)
	elif ramp_dir == "east":
		fwd = Vector3(1.0, 0.0, 0.0)
		right = Vector3(0.0, 0.0, 1.0)
	elif ramp_dir == "west":
		fwd = Vector3(-1.0, 0.0, 0.0)
		right = Vector3(0.0, 0.0, -1.0)

	var hyp: float = sqrt(cell_size_m * cell_size_m + eff_rise * eff_rise)
	var box_thick: float = 0.22
	var slope_along: Vector3 = (fwd * cell_size_m + Vector3.UP * eff_rise).normalized()
	var slope_normal: Vector3 = right.cross(slope_along).normalized()
	var slope_basis: Basis = Basis(right, slope_normal, -slope_along)
	var midpoint: Vector3 = Vector3(x_mid, y_low + eff_rise * 0.5, z_mid)

	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(cell_size_m, box_thick, hyp)
	cs.shape = box
	cs.transform = Transform3D(slope_basis, midpoint - slope_normal * (box_thick * 0.5))
	_land_body.add_child(cs)
	active_collider_shape_count += 1


func _add_cliff_wall_collider(center: Vector3, size: Vector3) -> void:
	if _cliff_body == null:
		return
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = center
	_cliff_body.add_child(cs)
	active_collider_shape_count += 1


static func _hash_i(n: int) -> float:
	var s: float = sin(float(n) * 12.9898 + 78.233) * 43758.5453
	return s - floorf(s)
