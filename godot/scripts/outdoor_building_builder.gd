extends RefCounted
class_name OutdoorBuildingBuilder
## Mai Valley v3 (r17) · 零 Blender 参数化室外建筑外壳与真 3D 复合碰撞体生成器
## r17 拓展升级:
##   1. 补齐 Layer 1 (WORLD_SOLID) 真实物理阻挡体积，并支持 `pass_through_arch: true` (自动雕刻拱门门廊通道并拆分为左右双翼+上拱顶 3 件套复合碰撞盒，角色与视线射线可直接穿洞通行，如 CS Dust2 B 洞/城门楼!)
##   2. 新增第 10 套外立面主题 `sandstone_kasbah` (摩洛哥烈阳砂岩堡垒：暖砂灰泥、红陶檐带、盲拱壁龛)
##   3. 新增第 7、8 种雕塑级屋顶：`flat_parapet` (可登顶行走 Layer 4 的女墙雉堞平顶露台) 与 `dome_kasbah` (八角砂岩阶梯穹顶 + 黄铜新月尖顶，完美契合 Dust2 A 区地标与异域古城!)

const OUTDOOR_THEMES: Array[Dictionary] = [
	{
		"id": "timber_cream",
		"label": "奶油半木筋红陶屋",
		"style": "timber",
		"wall": "wall_cream",
		"trim": "wood_dark",
		"accent": "wood_oak",
		"roof": "roof_terracotta",
		"roof_alt": "roof_berry_red",
		"plinth_a": "stone_field",
		"plinth_b": "stone_warm"
	},
	{
		"id": "slate_wing",
		"label": "半木筋青石板屋",
		"style": "timber",
		"wall": "wall_cream",
		"trim": "wood_dark",
		"accent": "wood_oak",
		"roof": "roof_slate_blue",
		"roof_alt": "roof_moss_green",
		"plinth_a": "stone_field",
		"plinth_b": "stone_slate"
	},
	{
		"id": "butter_bakery",
		"label": "暖黄挑檐面包坊",
		"style": "timber",
		"wall": "wall_butter",
		"trim": "wood_dark",
		"accent": "wood_cedar",
		"roof": "roof_terracotta",
		"roof_alt": "roof_honey_thatch",
		"plinth_a": "stone_warm",
		"plinth_b": "stone_field"
	},
	{
		"id": "sage_clapboard",
		"label": "鼠尾草木挂板铺",
		"style": "clapboard",
		"wall": "wall_sage",
		"trim": "wood_oak",
		"accent": "roof_moss_green",
		"roof": "roof_moss_green",
		"roof_alt": "roof_slate_blue",
		"plinth_a": "stone_field",
		"plinth_b": "stone_warm"
	},
	{
		"id": "stone_cottage",
		"label": "粗石砌角山村坊",
		"style": "stone",
		"wall": "stone_warm",
		"trim": "stone_slate",
		"accent": "wood_dark",
		"roof": "roof_slate_blue",
		"roof_alt": "stone_slate",
		"plinth_a": "stone_slate",
		"plinth_b": "stone_field"
	},
	{
		"id": "blush_townhouse",
		"label": "暖粉双层阁楼屋",
		"style": "timber",
		"wall": "wall_blush",
		"trim": "wood_dark",
		"accent": "wood_cedar",
		"roof": "roof_lavender",
		"roof_alt": "roof_slate_blue",
		"plinth_a": "stone_warm",
		"plinth_b": "stone_field"
	},
	{
		"id": "red_brick_guild",
		"label": "红砖隅石商会楼",
		"style": "stone",
		"wall": "terracotta_pot",
		"trim": "stone_warm",
		"accent": "wood_dark",
		"roof": "roof_slate_blue",
		"roof_alt": "stone_slate",
		"plinth_a": "stone_slate",
		"plinth_b": "stone_warm"
	},
	{
		"id": "lavender_patisserie",
		"label": "薰衣草甜品洋馆",
		"style": "timber",
		"wall": "wall_lavender",
		"trim": "wood_cedar",
		"accent": "fabric_cream",
		"roof": "roof_berry_red",
		"roof_alt": "roof_lavender",
		"plinth_a": "stone_warm",
		"plinth_b": "stone_field"
	},
	{
		"id": "harbor_navy_inn",
		"label": "海港晴蓝木板旅舍",
		"style": "clapboard",
		"wall": "wall_sky",
		"trim": "fabric_navy",
		"accent": "fabric_cream",
		"roof": "roof_honey_thatch",
		"roof_alt": "roof_slate_blue",
		"plinth_a": "stone_field",
		"plinth_b": "stone_slate"
	},
	{
		"id": "sandstone_kasbah",
		"label": "烈阳砂岩拱廊堡",
		"style": "kasbah",
		"wall": "wall_cream",
		"trim": "fabric_ochre",
		"accent": "terracotta_pot",
		"roof": "stone_warm",
		"roof_alt": "terracotta_pot",
		"plinth_a": "fabric_ochre",
		"plinth_b": "stone_warm"
	}
]

const ROOF_TYPES: Array[String] = [
	"gable",
	"gable_wide",
	"shed",
	"mansard",
	"gambrel",
	"hip_pavilion",
	"flat_parapet",
	"dome_kasbah"
]

const WING_MODES: Array[String] = [
	"none",
	"left_l",
	"right_l",
	"rear_t"
]

const ROOF_GROUP_NAME: String = "BuildingRoofGroup"
const VENUE_SIGN_GROUP_NAME: String = "VenueSignGroup"
const VENUE_LAMP_NODE_NAME: String = "VenueManagerLamp"
const VALID_VENUE_SIGN_MOUNTS: Array[String] = ["none", "wall", "side", "stand"]
const DOLLHOUSE_COLLAR_H: float = 0.14
const DOLLHOUSE_COLLAR_W: float = 0.18


static func is_cutaway_roof_type(roof_type: String) -> bool:
	## Walkable `flat_parapet` rooftop terrace slabs & parapets stay in the base mesh so rooftop
	## furniture & residents never float; all 7 pitched/domed roof types lift into `BuildingRoofGroup`.
	return roof_type != "flat_parapet"


static func get_roof_group(bldg_node: Node3D) -> Node3D:
	if bldg_node == null:
		return null
	return bldg_node.get_node_or_null(ROOF_GROUP_NAME) as Node3D


static func _resolve_depth_z(spec: Dictionary) -> float:
	var min_d: float = 1.15 if bool(spec.get("pass_through_arch", false)) else 2.0
	return clampf(float(spec.get("depth_m", 3.0)), min_d, 16.0)


static func compute_wing_world_xz(origin_xz: Vector2, rot_y_rad: float, local_offset: Vector2) -> Vector2:
	var axis: Vector2 = Vector2.RIGHT.rotated(-rot_y_rad)
	var z_axis: Vector2 = Vector2(-axis.y, axis.x)
	return origin_xz + axis * local_offset.x + z_axis * local_offset.y


static func compute_wing_layout(spec: Dictionary) -> Dictionary:
	var w_mode: String = String(spec.get("wing_mode", "none"))
	if w_mode != "left_l" and w_mode != "right_l" and w_mode != "rear_t":
		return {"active": false, "mode": "none"}
	var width_x: float = clampf(float(spec.get("width_m", 4.0)), 2.0, 18.0)
	var depth_z: float = _resolve_depth_z(spec)
	var floors: int = clampi(int(spec.get("floors", 1)), 1, 2)
	var wing_w: float = clampf(float(spec.get("wing_width_m", width_x * 0.46)), 2.0, 6.2)
	var wing_d: float = clampf(float(spec.get("wing_depth_m", depth_z * 0.78)), 2.0, 5.8)
	var wing_floors: int = clampi(int(spec.get("wing_floors", 1)), 1, floors)
	var w_cx: float = 0.0
	var w_cz: float = 0.0
	var jut_z: float = minf(0.76, depth_z * 0.24)
	if w_mode == "left_l":
		w_cx = -width_x * 0.5 - wing_w * 0.5 + 0.14
		w_cz = depth_z * 0.5 - wing_d * 0.5 + jut_z
	elif w_mode == "right_l":
		w_cx = width_x * 0.5 + wing_w * 0.5 - 0.14
		w_cz = depth_z * 0.5 - wing_d * 0.5 + jut_z
	else:
		w_cx = 0.0
		w_cz = -depth_z * 0.5 - wing_d * 0.5 + 0.14
	return {
		"active": true,
		"mode": w_mode,
		"cx": w_cx,
		"cz": w_cz,
		"width_m": wing_w,
		"depth_m": wing_d,
		"floors": wing_floors
	}


static func get_theme_by_id(theme_id: String) -> Dictionary:
	for th in OUTDOOR_THEMES:
		if String(th["id"]) == theme_id:
			return th
	return OUTDOOR_THEMES[0]


static func next_theme_id(cur_id: String) -> String:
	for i in range(OUTDOOR_THEMES.size()):
		if String(OUTDOOR_THEMES[i]["id"]) == cur_id:
			return String(OUTDOOR_THEMES[(i + 1) % OUTDOOR_THEMES.size()]["id"])
	return String(OUTDOOR_THEMES[0]["id"])


static func compute_front_wall_local_z(spec: Dictionary, floor_idx: int = 0) -> float:
	var depth_z: float = _resolve_depth_z(spec)
	var jetty: float = 0.28 if (floor_idx > 0 and bool(spec.get("jetty_2f", true))) else 0.0
	return (depth_z + jetty) * 0.5


static func _clamp_x_span(x0: float, x1: float, min_x: float, max_x: float, clamp_l: bool, clamp_r: bool) -> Vector2:
	var a: float = maxf(x0, min_x) if clamp_l else x0
	var b: float = minf(x1, max_x) if clamp_r else x1
	return Vector2((a + b) * 0.5, maxf(0.04, b - a))


static func _compute_top_x_bounds(spec: Dictionary) -> Vector3:
	## Returns Vector3(top_x0, top_x1, top_cx) accounting for 2F jetty suppressed on connected party-wall sides.
	var width_x: float = clampf(float(spec.get("width_m", 4.0)), 2.0, 18.0)
	var floors: int = clampi(int(spec.get("floors", 1)), 1, 2)
	var jetty_2f: bool = bool(spec.get("jetty_2f", true))
	var conn_l: bool = bool(spec.get("connect_left", false))
	var conn_r: bool = bool(spec.get("connect_right", false))
	var j_l: float = 0.14 if (floors > 1 and jetty_2f and not conn_l) else 0.0
	var j_r: float = 0.14 if (floors > 1 and jetty_2f and not conn_r) else 0.0
	var x0: float = -width_x * 0.5 - j_l
	var x1: float = width_x * 0.5 + j_r
	return Vector3(x0, x1, (x0 + x1) * 0.5)


static func compute_roof_surface_y(spec: Dictionary, local_x: float, local_z: float) -> float:
	var depth_z: float = _resolve_depth_z(spec)
	var floors: int = clampi(int(spec.get("floors", 1)), 1, 2)
	var floor_h: float = clampf(float(spec.get("floor_height_m", 3.35)), 2.4, 4.8)
	var plinth_h: float = clampf(float(spec.get("plinth_height_m", 0.68)), 0.16, 1.4)
	var roof_type: String = String(spec.get("roof_type", "gable"))
	var roof_h: float = clampf(float(spec.get("roof_height_m", 1.88)), 0.45, 3.4)
	var jetty_2f: bool = bool(spec.get("jetty_2f", true))
	var j_ext: float = 0.28 if (floors > 1 and jetty_2f) else 0.0
	var tb: Vector3 = _compute_top_x_bounds(spec)
	var top_w: float = tb.y - tb.x
	var lx: float = local_x - tb.z
	var top_d: float = depth_z + j_ext
	var eave_y: float = plinth_h + float(floors) * floor_h

	match roof_type:
		"gable":
			var span_half: float = top_w * 0.5 + 0.34
			var frac: float = clampf(1.0 - absf(lx) / maxf(span_half, 0.1), 0.0, 1.0)
			return eave_y + roof_h * frac + 0.08
		"gable_wide":
			var span_half_z: float = top_d * 0.5 + 0.34
			var frac_z: float = clampf(1.0 - absf(local_z) / maxf(span_half_z, 0.1), 0.0, 1.0)
			return eave_y + roof_h * frac_z + 0.08
		"shed":
			var shed_h: float = roof_h * 0.72
			var roof_d: float = top_d + 0.62
			var fm: float = clampf((roof_d * 0.5 - local_z) / maxf(roof_d, 0.1), 0.0, 1.0)
			return eave_y + fm * shed_h + 0.10
		"mansard":
			var man_h: float = roof_h * 0.86
			var conn_l: bool = bool(spec.get("connect_left", false))
			var conn_r: bool = bool(spec.get("connect_right", false))
			var hx0: float = (top_w + 0.44) * 0.5
			var hz0: float = (top_d + 0.44) * 0.5
			var hx1: float = maxf(1.25, top_w - 1.36) * 0.5
			var hz1: float = maxf(1.05, top_d - 1.36) * 0.5
			var tx: float = 0.0
			if not ((lx < 0.0 and conn_l) or (lx > 0.0 and conn_r)):
				tx = 0.0 if absf(lx) <= hx1 else clampf((absf(lx) - hx1) / maxf(hx0 - hx1, 0.08), 0.0, 1.0)
			var tz: float = 0.0 if absf(local_z) <= hz1 else clampf((absf(local_z) - hz1) / maxf(hz0 - hz1, 0.08), 0.0, 1.0)
			var t_out: float = maxf(tx, tz)
			return eave_y + lerpf(man_h + 0.12, 0.08, t_out)
		"gambrel":
			var gam_h: float = roof_h * 1.06
			var hx_base: float = top_w * 0.5 + 0.28
			var hx_knee: float = top_w * 0.33
			var y_knee: float = eave_y + gam_h * 0.60
			var y_peak: float = eave_y + gam_h
			var ax: float = absf(lx)
			if ax <= hx_knee:
				return lerpf(y_peak, y_knee, ax / maxf(hx_knee, 0.1)) + 0.08
			return lerpf(y_knee, eave_y, clampf((ax - hx_knee) / maxf(hx_base - hx_knee, 0.1), 0.0, 1.0)) + 0.07
		"hip_pavilion":
			var hip_h: float = roof_h * 0.96
			var hx_p: float = (top_w + 0.72) * 0.5
			var hz_p: float = (top_d + 0.72) * 0.5
			var dn: float = clampf(maxf(absf(lx) / maxf(hx_p, 0.1), absf(local_z) / maxf(hz_p, 0.1)), 0.0, 1.0)
			return eave_y + hip_h * (1.0 - dn) + 0.06
		"flat_parapet":
			return eave_y + 0.12
		"dome_kasbah":
			var dom_h: float = roof_h * 1.12
			var base_r: float = minf(top_w, top_d) * 0.36
			var r_xy: float = sqrt(lx * lx + local_z * local_z)
			if r_xy <= base_r:
				return eave_y + 0.12 + dom_h * cos(clampf(r_xy / maxf(base_r, 0.1), 0.0, 1.0) * PI * 0.46)
			return eave_y + 0.12
	return eave_y + roof_h


static func compute_crown_placement(spec: Dictionary, crown_block: String, scale_f: float = 1.10) -> Dictionary:
	var depth_z: float = _resolve_depth_z(spec)
	var floors: int = clampi(int(spec.get("floors", 1)), 1, 2)
	var floor_h: float = clampf(float(spec.get("floor_height_m", 3.35)), 2.4, 4.8)
	var plinth_h: float = clampf(float(spec.get("plinth_height_m", 0.68)), 0.16, 1.4)
	var roof_type: String = String(spec.get("roof_type", "gable"))
	var jetty_2f: bool = bool(spec.get("jetty_2f", true))
	var j_ext: float = 0.28 if (floors > 1 and jetty_2f) else 0.0
	var tb: Vector3 = _compute_top_x_bounds(spec)
	var top_w: float = tb.y - tb.x
	var top_cx: float = tb.z
	var top_d: float = depth_z + j_ext
	var eave_y: float = plinth_h + float(floors) * floor_h
	var conn_l: bool = bool(spec.get("connect_left", false))
	var conn_r: bool = bool(spec.get("connect_right", false))

	if crown_block == "chimney_stone":
		var cx: float = top_cx - top_w * 0.24
		var cz: float = -top_d * 0.16
		if roof_type == "hip_pavilion":
			cx = top_cx - top_w * 0.18
			cz = -top_d * 0.12
		elif roof_type == "flat_parapet" or roof_type == "dome_kasbah":
			cx = top_cx - top_w * 0.30
			cz = -top_d * 0.24
		var half_fp: float = 0.52 * scale_f
		if conn_l:
			cx = maxf(cx, tb.x + 0.26 + half_fp)
		if conn_r:
			cx = minf(cx, tb.y - 0.26 - half_fp)
		var min_corner_y: float = INF
		for ox in [-half_fp, half_fp]:
			for oz in [-half_fp, half_fp]:
				min_corner_y = minf(min_corner_y, compute_roof_surface_y(spec, cx + ox, cz + oz))
		var cy: float = maxf(eave_y - 0.18, min_corner_y - 0.06)
		return {"pos": Vector3(cx, cy, cz), "rot_y": 0.0, "pitch_x_deg": 0.0, "rot_z_deg": 0.0}

	if crown_block == "roof_skylight_glass":
		var roof_h_s: float = clampf(float(spec.get("roof_height_m", 1.88)), 0.45, 3.4)
		if roof_type == "flat_parapet" or roof_type == "dome_kasbah":
			return {"pos": Vector3(top_cx, eave_y + 0.11, top_d * 0.14), "rot_y": 0.0, "pitch_x_deg": 0.0, "rot_z_deg": 0.0}
		if roof_type == "mansard":
			return {"pos": Vector3(top_cx, eave_y + roof_h_s * 0.86 + 0.15, 0.0), "rot_y": 0.0, "pitch_x_deg": 0.0, "rot_z_deg": 0.0}
		if roof_type == "shed":
			var sh_h: float = roof_h_s * 0.72
			var sz_sh: float = top_d * 0.06
			var sy_sh: float = compute_roof_surface_y(spec, top_cx, sz_sh) + 0.08
			var ang_sh: float = rad_to_deg(atan2(sh_h, top_d + 0.62))
			return {"pos": Vector3(top_cx, sy_sh, sz_sh), "rot_y": 0.0, "pitch_x_deg": ang_sh, "rot_z_deg": 0.0}
		if roof_type == "gable" or roof_type == "gambrel":
			var on_west: bool = conn_r and not conn_l
			var s_sign: float = -1.0 if on_west else 1.0
			var sx_g: float = top_cx + s_sign * minf(top_w * 0.24, maxf(0.55, top_w * 0.5 - 0.88))
			if conn_l:
				sx_g = maxf(sx_g, tb.x + 0.82)
			if conn_r:
				sx_g = minf(sx_g, tb.y - 0.82)
			var sy_g: float = compute_roof_surface_y(spec, sx_g, 0.10) + 0.08
			var ang_g: float = rad_to_deg(atan2(roof_h_s, top_w * 0.5 + 0.34))
			if roof_type == "gambrel":
				ang_g = rad_to_deg(atan2(roof_h_s * 1.06 * 0.40, top_w * 0.33))
			return {"pos": Vector3(sx_g, sy_g, 0.10), "rot_y": -90.0 if on_west else 90.0, "pitch_x_deg": ang_g, "rot_z_deg": 0.0}
		# gable_wide or hip_pavilion: mount cleanly onto the front (+Z) roof slope!
		var sz_f: float = top_d * 0.23
		var sy_f: float = compute_roof_surface_y(spec, top_cx, sz_f) + 0.08
		var eff_rh_f: float = roof_h_s * (0.96 if roof_type == "hip_pavilion" else 1.0)
		var ang_f: float = rad_to_deg(atan2(eff_rh_f, top_d * 0.5 + 0.34))
		return {"pos": Vector3(top_cx, sy_f, sz_f), "rot_y": 0.0, "pitch_x_deg": ang_f, "rot_z_deg": 0.0}

	if crown_block == "roof_dormer_gable":
		var roof_h_c: float = clampf(float(spec.get("roof_height_m", 1.88)), 0.45, 3.4)
		if roof_type in ["gable", "gambrel"]:
			var dz_s: float = 0.18
			var max_dy_s: float = eave_y + roof_h_c - 1.66 * scale_f
			var dy_s: float = clampf(minf(eave_y + 0.08, max_dy_s), eave_y - 0.24, eave_y + 0.12)
			if conn_l and not conn_r:
				var dx_r: float = tb.y - 0.80 * scale_f
				return {"pos": Vector3(dx_r, dy_s, dz_s), "rot_y": 90.0, "pitch_x_deg": 0.0, "rot_z_deg": 0.0}
			var dx_s: float = tb.x + (0.98 if conn_l else 0.80) * scale_f
			return {"pos": Vector3(dx_s, dy_s, dz_s), "rot_y": -90.0, "pitch_x_deg": 0.0, "rot_z_deg": 0.0}
		# Ridge runs along X or 4-sided mansard -> mount dormer protruding cleanly out of front (+Z) slope!
		var dz_f: float = top_d * 0.5 - 0.62 * scale_f
		var dy_f: float = eave_y + 0.10
		return {"pos": Vector3(top_cx, dy_f, dz_f), "rot_y": 0.0, "pitch_x_deg": 0.0, "rot_z_deg": 0.0}

	# Default: roof_weathervane_spire
	var sz_sp: float = 0.0
	if roof_type == "shed":
		sz_sp = -top_d * 0.30
	var sy_sp: float = compute_roof_surface_y(spec, top_cx, sz_sp) - 0.02
	return {"pos": Vector3(top_cx, sy_sp, sz_sp), "rot_y": 0.0, "pitch_x_deg": 0.0, "rot_z_deg": 0.0}


static func build_building_node(spec: Dictionary, catalog: ValleyCatalog, is_selected: bool = false, is_ghost: bool = false) -> Node3D:
	var ghost_mode: bool = is_ghost or bool(spec.get("_is_ghost", false))
	var root: Node3D = Node3D.new()
	var bldg_id: String = String(spec.get("id", "bldg_0"))
	root.name = "ParametricBldg_" + bldg_id

	var p_arr: Array = spec.get("pos", [0.0, 0.0, 0.0])
	root.position = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
	root.rotation_degrees.y = float(spec.get("rot_y", 0.0))

	var width_x: float = clampf(float(spec.get("width_m", 4.0)), 2.0, 18.0)
	var depth_z: float = _resolve_depth_z(spec)
	var floors: int = clampi(int(spec.get("floors", 1)), 1, 2)
	var floor_h: float = clampf(float(spec.get("floor_height_m", 3.35)), 2.4, 4.8)
	var plinth_h: float = clampf(float(spec.get("plinth_height_m", 0.68)), 0.16, 1.4)
	var roof_type: String = String(spec.get("roof_type", "gable"))
	var roof_h: float = clampf(float(spec.get("roof_height_m", 1.88)), 0.45, 3.4)
	var jetty_2f: bool = bool(spec.get("jetty_2f", true))
	var portal_to: String = String(spec.get("portal_to", ""))
	var open_pavilion: bool = bool(spec.get("open_pavilion", false))
	var connect_left: bool = (not open_pavilion) and bool(spec.get("connect_left", false))
	var connect_right: bool = (not open_pavilion) and bool(spec.get("connect_right", false))
	var pass_through_arch: bool = (not open_pavilion) and bool(spec.get("pass_through_arch", false)) and width_x >= 3.4
	var arch_w: float = clampf(float(spec.get("arch_width_m", 2.15)), 1.45, width_x - 1.35) if pass_through_arch else 0.0
	var arch_h: float = clampf(float(spec.get("arch_height_m", 2.65)), 2.15, plinth_h + floor_h - 0.35) if pass_through_arch else 0.0
	var recessed_porch: bool = (not open_pavilion) and bool(spec.get("recessed_porch", false)) and (not pass_through_arch) and width_x >= 3.2 and depth_z >= 2.6
	var porch_w: float = clampf(float(spec.get("porch_width_m", width_x * 0.42)), 1.45, width_x - 1.25) if recessed_porch else 0.0
	var porch_d: float = clampf(float(spec.get("porch_depth_m", depth_z * 0.30)), 0.80, minf(1.35, depth_z * 0.46)) if recessed_porch else 0.0
	var wing_info: Dictionary = compute_wing_layout(spec)
	var has_ext_stair: bool = bool(spec.get("has_exterior_stair", false))

	var th: Dictionary = get_theme_by_id(String(spec.get("theme", "timber_cream")))
	var style: String = String(th["style"])
	var uv_wall: Vector2 = catalog.get_ramp_uv(String(spec.get("wall_ramp", th["wall"])))
	var uv_trim: Vector2 = catalog.get_ramp_uv(String(spec.get("trim_ramp", th["trim"])))
	var uv_accent: Vector2 = catalog.get_ramp_uv(String(th["accent"]))
	var uv_roof: Vector2 = catalog.get_ramp_uv(String(spec.get("roof_ramp", th["roof"])))
	# 屋檐镶边 (最外一条檐边 + 屋脊盖): 可由 spec.roof_alt_ramp 单独指定；缺省时沿用主题自带 roof_alt。
	var roof_alt_ramp := String(spec.get("roof_alt_ramp", ""))
	if roof_alt_ramp.is_empty():
		roof_alt_ramp = String(th["roof_alt"])
	var uv_roof_alt: Vector2 = catalog.get_ramp_uv(roof_alt_ramp)
	var uv_plinth_a: Vector2 = catalog.get_ramp_uv(String(th["plinth_a"]))
	var uv_plinth_b: Vector2 = catalog.get_ramp_uv(String(th["plinth_b"]))
	var uv_brass: Vector2 = catalog.get_ramp_uv("brass_gold")
	var uv_void: Vector2 = catalog.get_ramp_uv("wood_dark", 4)
	var uv_cap_collar: Vector2 = catalog.get_ramp_uv("wood_dark", 2)
	var uv_cap_deck: Vector2 = catalog.get_ramp_uv("wood_oak", 2)
	var uv_cap_joist: Vector2 = catalog.get_ramp_uv("wood_cedar", 2)
	var is_main_cutaway_roof: bool = is_cutaway_roof_type(roof_type)
	var wing_active: bool = bool(wing_info.get("active", false))
	var has_cutaway_roof_group: bool = is_main_cutaway_roof or wing_active

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_roof: SurfaceTool = null
	if has_cutaway_roof_group:
		st_roof = SurfaceTool.new()
		st_roof.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 1. 石砌勒脚地基 (open_pavilion 仅立四角石柱础保持地面全开放; pass_through_arch 中央地面打通不垫高勒脚!)
	var sink: float = 0.24
	var pw: float = width_x + 0.22
	var pd: float = depth_z + 0.22
	var hx_base: float = width_x * 0.5
	if open_pavilion:
		var post_hx: float = width_x * 0.5 - 0.24
		var post_hz: float = depth_z * 0.5 - 0.24
		var base_h: float = maxf(plinth_h, 0.24)
		for sx_p in [-1.0, 1.0]:
			for sz_p in [-1.0, 1.0]:
				var px_c: float = sx_p * post_hx
				var pz_c: float = sz_p * post_hz
				_add_box(st, Vector3(0.62, base_h + sink, 0.62), Vector3(px_c, (base_h - sink) * 0.5, pz_c), uv_plinth_a)
				_add_box(st, Vector3(0.70, 0.10, 0.70), Vector3(px_c, base_h - 0.03, pz_c), uv_plinth_b)
	elif pass_through_arch:
		var wing_pw: float = (pw - arch_w) * 0.5
		var wing_cx: float = arch_w * 0.5 + wing_pw * 0.5
		for side_s in [-1.0, 1.0]:
			var sp_a: Vector2 = _clamp_x_span(side_s * wing_cx - wing_pw * 0.5, side_s * wing_cx + wing_pw * 0.5, -hx_base, hx_base, connect_left, connect_right)
			var sp_b: Vector2 = _clamp_x_span(side_s * wing_cx - (wing_pw + 0.05) * 0.5, side_s * wing_cx + (wing_pw + 0.05) * 0.5, -hx_base, hx_base, connect_left, connect_right)
			_add_box(st, Vector3(sp_a.y, plinth_h + sink, pd), Vector3(sp_a.x, (plinth_h - sink) * 0.5, 0.0), uv_plinth_a)
			_add_box(st, Vector3(sp_b.y, 0.09, pd + 0.11), Vector3(sp_b.x, plinth_h - 0.03, 0.0), uv_plinth_b)
	else:
		var pl_span: Vector2 = _clamp_x_span(-pw * 0.5, pw * 0.5, -hx_base, hx_base, connect_left, connect_right)
		var cap_span: Vector2 = _clamp_x_span(-(pw + 0.14) * 0.5, (pw + 0.14) * 0.5, -hx_base, hx_base, connect_left, connect_right)
		_add_box(st, Vector3(pl_span.y, plinth_h + sink, pd), Vector3(pl_span.x, (plinth_h - sink) * 0.5, 0.0), uv_plinth_a)
		_add_box(st, Vector3(cap_span.y, 0.09, pd + 0.14), Vector3(cap_span.x, plinth_h - 0.03, 0.0), uv_plinth_b)

		var n_stones_x: int = maxi(3, int(round(width_x / 0.80)))
		var step_sx: float = width_x / float(n_stones_x)
		for i in range(n_stones_x):
			var sx: float = -width_x * 0.5 + (float(i) + 0.5) * step_sx
			var sh: float = plinth_h * (0.76 if (i % 2 == 0) else 0.66)
			var uv_s: Vector2 = uv_plinth_a if (i % 2 == 0) else uv_plinth_b
			_add_box(st, Vector3(step_sx * 0.86, sh, 0.14), Vector3(sx, sh * 0.5, pd * 0.5 + 0.03), uv_s)
			_add_box(st, Vector3(step_sx * 0.86, sh, 0.14), Vector3(sx, sh * 0.5, -pd * 0.5 - 0.03), uv_s)

	if not open_pavilion and (not connect_left or not connect_right):
		var n_stones_z: int = maxi(2, int(round(depth_z / 0.85)))
		var step_sz: float = depth_z / float(n_stones_z)
		for j in range(n_stones_z):
			var sz: float = -depth_z * 0.5 + (float(j) + 0.5) * step_sz
			var sh2: float = plinth_h * (0.72 if (j % 2 == 0) else 0.64)
			var uv_s2: Vector2 = uv_plinth_b if (j % 2 == 0) else uv_plinth_a
			if not connect_left:
				_add_box(st, Vector3(0.14, sh2, step_sz * 0.84), Vector3(-pw * 0.5 - 0.03, sh2 * 0.5, sz), uv_s2)
			if not connect_right:
				_add_box(st, Vector3(0.14, sh2, step_sz * 0.84), Vector3(pw * 0.5 + 0.03, sh2 * 0.5, sz), uv_s2)

	# 2. 逐层外墙体块与立面肌理 (open_pavilion 跳过实体围墙，仅立四角木柱、斜撑雀替、檐下横梁与转角矮木栏!)
	var cur_y: float = plinth_h
	var top_w: float = width_x
	var top_d: float = depth_z
	var top_x0: float = -width_x * 0.5
	var top_x1: float = width_x * 0.5
	var top_cx: float = 0.0

	if open_pavilion:
		var post_hx: float = width_x * 0.5 - 0.24
		var post_hz: float = depth_z * 0.5 - 0.24
		var p_cy: float = cur_y + floor_h * 0.5
		var eave_beam_y: float = cur_y + floor_h - 0.16
		var wing_rail_x: float = minf(1.45, width_x * 0.17)
		var wing_rail_z: float = minf(1.30, depth_z * 0.17)
		for sx_p in [-1.0, 1.0]:
			for sz_p in [-1.0, 1.0]:
				var px_c: float = sx_p * post_hx
				var pz_c: float = sz_p * post_hz
				# Sturdy corner timber pillar + brass collar + upper knee braces
				_add_box(st, Vector3(0.28, floor_h + 0.06, 0.28), Vector3(px_c, p_cy, pz_c), uv_trim)
				_add_box(st, Vector3(0.36, 0.14, 0.36), Vector3(px_c, cur_y + 0.08, pz_c), uv_accent)
				_add_box(st, Vector3(0.38, 0.18, 0.38), Vector3(px_c, eave_beam_y - 0.02, pz_c), uv_accent)
				_add_tilted_box(st, Vector3(0.14, 0.86, 0.14), Vector3(px_c - sx_p * 0.36, eave_beam_y - 0.38, pz_c), Vector3(0.0, 0.0, sx_p * 0.72), uv_accent)
				_add_tilted_box(st, Vector3(0.14, 0.86, 0.14), Vector3(px_c, eave_beam_y - 0.38, pz_c - sz_p * 0.36), Vector3(-sz_p * 0.72, 0.0, 0.0), uv_accent)
				# Low corner-only timber railings (leaving >62% wide walk-in openings on all 4 sides!)
				var rx_mid: float = px_c - sx_p * (wing_rail_x * 0.5 + 0.10)
				_add_box(st, Vector3(wing_rail_x, 0.11, 0.12), Vector3(rx_mid, cur_y + 0.76, pz_c), uv_accent)
				_add_box(st, Vector3(wing_rail_x, 0.08, 0.10), Vector3(rx_mid, cur_y + 0.24, pz_c), uv_trim)
				_add_box(st, Vector3(0.12, 0.64, 0.12), Vector3(px_c - sx_p * (wing_rail_x + 0.06), cur_y + 0.44, pz_c), uv_trim)
				var rz_mid: float = pz_c - sz_p * (wing_rail_z * 0.5 + 0.10)
				_add_box(st, Vector3(0.12, 0.11, wing_rail_z), Vector3(px_c, cur_y + 0.76, rz_mid), uv_accent)
				_add_box(st, Vector3(0.10, 0.08, wing_rail_z), Vector3(px_c, cur_y + 0.24, rz_mid), uv_trim)
				_add_box(st, Vector3(0.12, 0.64, 0.12), Vector3(px_c, cur_y + 0.44, pz_c - sz_p * (wing_rail_z + 0.06)), uv_trim)
		# Overhead perimeter timber tie-beams & interior cross tie-beams supporting hip roof
		for sz_b in [-1.0, 1.0]:
			_add_box(st, Vector3(width_x + 0.18, 0.24, 0.24), Vector3(0.0, eave_beam_y, sz_b * post_hz), uv_trim)
			_add_box(st, Vector3(width_x + 0.26, 0.12, 0.14), Vector3(0.0, eave_beam_y + 0.16, sz_b * (post_hz + 0.06)), uv_accent)
		for sx_b in [-1.0, 1.0]:
			_add_box(st, Vector3(0.24, 0.24, depth_z + 0.18), Vector3(sx_b * post_hx, eave_beam_y, 0.0), uv_trim)
			_add_box(st, Vector3(0.14, 0.12, depth_z + 0.26), Vector3(sx_b * (post_hx + 0.06), eave_beam_y + 0.16, 0.0), uv_accent)
		_add_box(st, Vector3(width_x - 0.56, 0.18, 0.20), Vector3(0.0, eave_beam_y + 0.04, 0.0), uv_trim)
		_add_box(st, Vector3(0.20, 0.18, depth_z - 0.56), Vector3(0.0, eave_beam_y + 0.04, 0.0), uv_trim)
		# Suspended brass & paper lantern under center cross-beam
		var lant_y: float = eave_beam_y - 0.52
		_add_box(st, Vector3(0.06, 0.42, 0.06), Vector3(0.0, eave_beam_y - 0.22, 0.0), uv_brass)
		_add_box(st, Vector3(0.36, 0.08, 0.36), Vector3(0.0, lant_y + 0.20, 0.0), uv_trim)
		_add_box(st, Vector3(0.28, 0.34, 0.28), Vector3(0.0, lant_y, 0.0), catalog.get_ramp_uv("window_night", 0))
		_add_box(st, Vector3(0.34, 0.08, 0.34), Vector3(0.0, lant_y - 0.20, 0.0), uv_trim)
		if not ghost_mode:
			var pav_lt: OmniLight3D = OmniLight3D.new()
			pav_lt.name = "PavilionLanternLight"
			pav_lt.position = Vector3(0.0, lant_y - 0.16, 0.0)
			pav_lt.light_color = Color("#FFBF68")
			pav_lt.light_energy = 0.64
			pav_lt.omni_range = 6.8
			pav_lt.omni_attenuation = 1.55
			pav_lt.shadow_enabled = false
			root.add_child(pav_lt)
		cur_y += floor_h
	else:
		for f_idx in range(floors):
			var j_z: float = 0.28 if (f_idx > 0 and jetty_2f) else 0.0
			var j_l: float = 0.14 if (f_idx > 0 and jetty_2f and not connect_left) else 0.0
			var j_r: float = 0.14 if (f_idx > 0 and jetty_2f and not connect_right) else 0.0
			var fx0: float = -width_x * 0.5 - j_l
			var fx1: float = width_x * 0.5 + j_r
			var fw: float = fx1 - fx0
			var f_cx: float = (fx0 + fx1) * 0.5
			var fd: float = depth_z + j_z
			top_x0 = fx0
			top_x1 = fx1
			top_cx = f_cx
			top_w = fw
			top_d = fd

			if f_idx > 0 and jetty_2f:
				var jb_span: Vector2 = _clamp_x_span(fx0 - 0.07, fx1 + 0.07, fx0, fx1, connect_left, connect_right)
				_add_box(st, Vector3(jb_span.y, 0.20, fd + 0.14), Vector3(jb_span.x, cur_y + 0.06, 0.0), uv_trim)
				var n_corb: int = maxi(3, int(round(width_x / 1.35)) + 1)
				for ci in range(n_corb):
					var cx: float = -width_x * 0.46 + float(ci) * (width_x * 0.92 / float(maxi(1, n_corb - 1)))
					if (connect_left and cx < fx0 + 0.26) or (connect_right and cx > fx1 - 0.26):
						continue
					_add_box(st, Vector3(0.16, 0.34, 0.28), Vector3(cx, cur_y - 0.14, depth_z * 0.5 + 0.08), uv_trim)

			var f_cy: float = cur_y + floor_h * 0.5
			var is_top_cutaway_floor: bool = (f_idx == floors - 1) and is_main_cutaway_roof
			var wall_body_h: float = maxf(floor_h - DOLLHOUSE_COLLAR_H, 0.40) if is_top_cutaway_floor else floor_h
			var wall_body_cy: float = cur_y + wall_body_h * 0.5
			if f_idx == 0 and pass_through_arch:
				var wing_w: float = (fw - arch_w) * 0.5
				var wing_x: float = arch_w * 0.5 + wing_w * 0.5
				var lintel_bot: float = arch_h
				var lintel_h: float = maxf((cur_y + wall_body_h) - lintel_bot, 0.28)
				for side_w in [-1.0, 1.0]:
					_add_box(st, Vector3(wing_w, wall_body_h, fd), Vector3(side_w * wing_x, wall_body_cy, 0.0), uv_wall)
				_add_box(st, Vector3(arch_w + 0.12, lintel_h, fd), Vector3(0.0, lintel_bot + lintel_h * 0.5, 0.0), uv_wall)
				# 拱洞门框石套与阶梯拱肩装饰 (前后双向贯穿通道!)
				for fz_s in [-1.0, 1.0]:
					var az: float = fz_s * (fd * 0.5 + 0.05)
					for sx_p in [-1.0, 1.0]:
						_add_box(st, Vector3(0.24, arch_h, 0.18), Vector3(sx_p * (arch_w * 0.5 + 0.08), arch_h * 0.5, az), uv_trim)
						_add_box(st, Vector3(0.38, 0.36, 0.16), Vector3(sx_p * (arch_w * 0.5 - 0.16), arch_h - 0.16, az), uv_trim)
					_add_box(st, Vector3(arch_w + 0.44, 0.26, 0.20), Vector3(0.0, arch_h + 0.12, az), uv_accent)
			elif f_idx == 0 and recessed_porch:
				# 嵌入式凹门廊: 后部主核 + 左右双前翼 + 廊下木柱、压檐梁、内退暖木门扉与青石踏阶
				var rear_d: float = maxf(fd - porch_d, 1.2)
				var rear_cz: float = -fd * 0.5 + rear_d * 0.5
				var side_bw: float = (fw - porch_w) * 0.5
				var side_bx: float = porch_w * 0.5 + side_bw * 0.5
				var front_cz: float = fd * 0.5 - porch_d * 0.5
				var lintel_ph: float = 0.48
				var open_ph: float = maxf(floor_h - lintel_ph, 1.75)
				var lintel_eff_h: float = maxf((cur_y + wall_body_h) - (cur_y + open_ph), 0.22)
				_add_box(st, Vector3(fw, wall_body_h, rear_d), Vector3(0.0, wall_body_cy, rear_cz), uv_wall)
				for s_p in [-1.0, 1.0]:
					_add_box(st, Vector3(side_bw, wall_body_h, porch_d), Vector3(s_p * side_bx, wall_body_cy, front_cz), uv_wall)
					_add_box(st, Vector3(0.22, open_ph, 0.22), Vector3(s_p * (porch_w * 0.5 - 0.11), cur_y + open_ph * 0.5, fd * 0.5 - 0.12), uv_trim)
				_add_box(st, Vector3(porch_w + 0.16, lintel_eff_h, porch_d + 0.06), Vector3(0.0, cur_y + open_ph + lintel_eff_h * 0.5, front_cz), uv_wall)
				_add_box(st, Vector3(porch_w + 0.22, 0.18, 0.24), Vector3(0.0, cur_y + open_ph + 0.06, fd * 0.5 - 0.10), uv_trim)
				# 凹门廊内壁深色木门与迎宾石阶
				var door_z_in: float = fd * 0.5 - porch_d + 0.06
				_add_box(st, Vector3(minf(porch_w * 0.54, 1.12), minf(open_ph * 0.84, 2.08), 0.12), Vector3(0.0, cur_y + minf(open_ph * 0.84, 2.08) * 0.5, door_z_in), uv_accent)
				_add_box(st, Vector3(porch_w * 0.82, 0.18, 0.42), Vector3(0.0, plinth_h * 0.5, fd * 0.5 + 0.24), uv_plinth_b)
			else:
				_add_box(st, Vector3(fw, wall_body_h, fd), Vector3(f_cx, wall_body_cy, 0.0), uv_wall)

			var skip_arch_now: bool = (f_idx == 0 and pass_through_arch)
			if style == "timber":
				_build_timber_frame_relief(st, fw, fd, cur_y, floor_h, uv_trim, uv_accent, skip_arch_now, arch_w, f_cx, connect_left, connect_right, is_top_cutaway_floor)
			elif style == "clapboard":
				_build_clapboard_relief(st, fw, fd, cur_y, floor_h, uv_trim, uv_accent, skip_arch_now, arch_w, f_cx, connect_left, connect_right, is_top_cutaway_floor)
			elif style == "kasbah":
				_build_kasbah_relief(st, fw, fd, cur_y, floor_h, uv_trim, uv_accent, uv_void, skip_arch_now, arch_w, bool(spec.get("skip_facade_windows", false)), f_cx, connect_left, connect_right, is_top_cutaway_floor)
			else:
				_build_stone_quoins_relief(st, fw, fd, cur_y, floor_h, uv_trim, f_cx, connect_left, connect_right)

			if not ghost_mode:
				var wall_thick: float = 0.16
				if f_idx == 0 and recessed_porch:
					var sbw_c: float = (fw - porch_w) * 0.5
					var sbx_c: float = porch_w * 0.5 + sbw_c * 0.5
					_add_bldg_collider(root, "WallFL_0", Vector3(sbw_c, floor_h, wall_thick), Vector3(-sbx_c, f_cy, fd * 0.5 - wall_thick * 0.5 + 0.03), 2, bldg_id, "front", portal_to)
					_add_bldg_collider(root, "WallFR_0", Vector3(sbw_c, floor_h, wall_thick), Vector3( sbx_c, f_cy, fd * 0.5 - wall_thick * 0.5 + 0.03), 2, bldg_id, "front", portal_to)
					_add_bldg_collider(root, "WallB_0", Vector3(fw, floor_h, wall_thick), Vector3(f_cx, f_cy, -fd * 0.5 + wall_thick * 0.5 - 0.03), 2, bldg_id, "back", "")
				elif not (f_idx == 0 and pass_through_arch):
					_add_bldg_collider(root, "WallF_%d" % f_idx, Vector3(fw, floor_h, wall_thick), Vector3(f_cx, f_cy, fd * 0.5 - wall_thick * 0.5 + 0.03), 2, bldg_id, "front", portal_to)
					_add_bldg_collider(root, "WallB_%d" % f_idx, Vector3(fw, floor_h, wall_thick), Vector3(f_cx, f_cy, -fd * 0.5 + wall_thick * 0.5 - 0.03), 2, bldg_id, "back", "")
				_add_bldg_collider(root, "WallL_%d" % f_idx, Vector3(wall_thick, floor_h, fd), Vector3(fx0 + wall_thick * 0.5 - (0.0 if connect_left else 0.03), f_cy, 0.0), 2, bldg_id, "left", "")
				_add_bldg_collider(root, "WallR_%d" % f_idx, Vector3(wall_thick, floor_h, fd), Vector3(fx1 - wall_thick * 0.5 + (0.0 if connect_right else 0.03), f_cy, 0.0), 2, bldg_id, "right", "")

			cur_y += floor_h

	# 2b. Architectural Dollhouse Section Cap at eave `cur_y` (dark-timber 0.18m collar + recessed warm loft wood deck;
	# skipped on walkable `flat_parapet` terraces and open-air pavilions!).
	if is_main_cutaway_roof and not open_pavilion:
		_build_dollhouse_section_cap(
			st, top_w, top_d, cur_y, DOLLHOUSE_COLLAR_H, DOLLHOUSE_COLLAR_W,
			uv_cap_collar, uv_cap_deck, uv_cap_joist, top_cx, 0.0
		)

	# 3. 雕塑级立体屋顶 (8 种风格; 非平顶屋顶全部输出至 BuildingRoofGroup 支持「透视屋顶」; 共墙侧挑檐精准内收截断!)
	var merge_roof_left: bool = (roof_type == "flat_parapet") and connect_left and bool(spec.get("merge_roof_left", false))
	var merge_roof_right: bool = (roof_type == "flat_parapet") and connect_right and bool(spec.get("merge_roof_right", false))
	var rooftop_openings: Dictionary = spec.get("rooftop_openings", {}) as Dictionary if (spec.get("rooftop_openings") is Dictionary) else {}
	var rooftop_hatch_pid: String = String(spec.get("rooftop_hatch_pid", ""))
	var roof_top_y: float = cur_y + roof_h
	var roof_walk_y: float = cur_y + (roof_top_y - cur_y) * 0.55
	var roof_st: SurfaceTool = st_roof if (is_main_cutaway_roof and st_roof != null) else st
	match roof_type:
		"gable":
			_build_gable_roof_z(roof_st, top_w, top_d, cur_y, roof_h, uv_wall, uv_trim, uv_roof, uv_roof_alt, top_cx, connect_left, connect_right)
		"gable_wide":
			_build_gable_roof_x(roof_st, top_w, top_d, cur_y, roof_h, uv_wall, uv_trim, uv_roof, uv_roof_alt, top_cx, connect_left, connect_right)
		"shed":
			var shed_h: float = roof_h * 0.72
			roof_top_y = cur_y + shed_h
			roof_walk_y = cur_y + shed_h * 0.55
			_build_shed_roof(roof_st, top_w, top_d, cur_y, shed_h, uv_wall, uv_trim, uv_roof, uv_roof_alt, top_cx, connect_left, connect_right)
		"mansard":
			var man_h: float = roof_h * 0.86
			roof_top_y = cur_y + man_h
			roof_walk_y = cur_y + man_h * 0.82
			_build_mansard_roof(roof_st, top_w, top_d, cur_y, man_h, uv_trim, uv_accent, uv_roof, uv_roof_alt, top_cx, connect_left, connect_right)
		"gambrel":
			var gam_h: float = roof_h * 1.06
			roof_top_y = cur_y + gam_h
			roof_walk_y = cur_y + gam_h * 0.55
			_build_gambrel_roof_z(roof_st, top_w, top_d, cur_y, gam_h, uv_wall, uv_trim, uv_roof, uv_roof_alt, top_cx, connect_left, connect_right)
		"hip_pavilion":
			var hip_h: float = roof_h * 0.96
			roof_top_y = cur_y + hip_h
			roof_walk_y = cur_y + hip_h * 0.55
			_build_hip_pavilion_roof(roof_st, top_w, top_d, cur_y, hip_h, uv_trim, uv_brass, uv_roof, uv_roof_alt, top_cx, connect_left, connect_right)
		"flat_parapet":
			var par_h: float = clampf(roof_h * 0.42, 0.52, 0.95)
			roof_top_y = cur_y + par_h
			roof_walk_y = cur_y + 0.08
			_build_flat_parapet_roof(st, top_w, top_d, cur_y, par_h, uv_wall, uv_trim, uv_roof, uv_roof_alt, top_cx, connect_left, connect_right, merge_roof_left, merge_roof_right, rooftop_openings, not rooftop_hatch_pid.is_empty() or bool(spec.get("show_rooftop_hatch", false)))
		"dome_kasbah":
			var dom_h: float = roof_h * 1.12
			roof_top_y = cur_y + dom_h
			roof_walk_y = cur_y + 0.10
			_build_dome_kasbah_roof(roof_st, top_w, top_d, cur_y, dom_h, uv_wall, uv_trim, uv_brass, uv_roof, uv_roof_alt, top_cx, connect_left, connect_right)

	if not open_pavilion and (connect_left or connect_right):
		_build_party_wall_parapet(
			st, spec, top_x0, top_x1, top_d, plinth_h, floor_h, floors, cur_y, roof_type, roof_h,
			connect_left, connect_right, uv_plinth_a, uv_plinth_b, merge_roof_left, merge_roof_right, roof_st
		)

	if is_selected and not ghost_mode:
		var sel_uv: Vector2 = catalog.get_ramp_uv("window_night", 0)
		_add_box(st, Vector3(pw + 0.36, 0.08, 0.10), Vector3(0.0, 0.05, pd * 0.5 + 0.18), sel_uv)
		_add_box(st, Vector3(pw + 0.36, 0.08, 0.10), Vector3(0.0, 0.05, -pd * 0.5 - 0.18), sel_uv)
		_add_box(st, Vector3(0.10, 0.08, pd + 0.36), Vector3(-pw * 0.5 - 0.18, 0.05, 0.0), sel_uv)
		_add_box(st, Vector3(0.10, 0.08, pd + 0.36), Vector3(pw * 0.5 + 0.18, 0.05, 0.0), sel_uv)

	if wing_active:
		_build_wing_attachment_mesh(
			st, wing_info, plinth_h, floor_h, roof_h * 0.74, style,
			uv_wall, uv_trim, uv_accent, uv_roof, uv_roof_alt, uv_plinth_a, uv_plinth_b, uv_void,
			bool(spec.get("skip_facade_windows", false)),
			st_roof, uv_cap_collar, uv_cap_deck, uv_cap_joist
		)
	var stair_on_left: bool = false
	if has_ext_stair:
		var w_mode_st: String = String(wing_info.get("mode", "none"))
		if w_mode_st == "right_l":
			stair_on_left = true
		elif w_mode_st == "left_l":
			stair_on_left = false
		else:
			stair_on_left = (String(spec.get("stair_side", "")) == "left")
		var stair_target_y: float = (cur_y + 0.06) if (roof_type == "flat_parapet" and floors == 1) else (plinth_h + floor_h * 0.88)
		_build_exterior_stair_mesh(
			st, null if ghost_mode else root, bldg_id, top_w, depth_z, stair_on_left, stair_target_y,
			uv_trim, uv_accent, uv_plinth_a, uv_plinth_b, clampf(float(spec.get("stair_width_m", 0.94)), 0.94, 2.60)
		)

	var pal_mat: Material = catalog.get_surface_material("palette", "warm", {}, ghost_mode)
	st.index()
	var mesh: ArrayMesh = st.commit()
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "BuildingBaseMesh"
	mi.mesh = mesh
	mi.material_override = pal_mat
	if ghost_mode:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)

	var roof_group: Node3D = null
	if has_cutaway_roof_group and st_roof != null:
		roof_group = Node3D.new()
		roof_group.name = ROOF_GROUP_NAME
		roof_group.set_meta("is_building_roof_group", true)
		roof_group.set_meta("roof_base_y", 0.0)
		roof_group.set_meta("roof_type", roof_type)
		roof_group.set_meta("main_roof_cutaway", is_main_cutaway_roof)
		roof_group.set_meta("roof_eave_y", cur_y)
		roof_group.set_meta("roof_top_y", roof_top_y)
		roof_group.set_meta("open_pavilion", open_pavilion)
		st_roof.index()
		var roof_mesh: ArrayMesh = st_roof.commit()
		var roof_mi: MeshInstance3D = MeshInstance3D.new()
		roof_mi.name = "BuildingRoofMesh"
		roof_mi.mesh = roof_mesh
		roof_mi.material_override = pal_mat
		if ghost_mode:
			roof_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		roof_group.add_child(roof_mi)
		roof_group.set_meta("roof_local_aabb", roof_mesh.get_aabb())
		root.add_child(roof_group)

	# 3b. Optional 1F south-facade venue signboard & manager presence lamp (strictly outside BuildingRoofGroup!)
	var venue_mount: String = String(spec.get("venue_sign_mount", "none")).strip_edges()
	if venue_mount in ["wall", "side", "stand"] and not open_pavilion:
		var venue_tex_v: Variant = spec.get("venue_sign_tex", null)
		var venue_tex: Texture2D = venue_tex_v as Texture2D if (venue_tex_v is Texture2D) else null
		var sign_grp: Node3D = _build_venue_sign_group(
			venue_mount, width_x, depth_z, plinth_h, floor_h, connect_right,
			catalog, pal_mat, uv_trim, uv_accent, uv_brass, venue_tex, ghost_mode
		)
		root.add_child(sign_grp)
		var init_lit: bool = bool(spec.get("venue_lamp_lit", false)) and not ghost_mode
		var init_damp: float = float(spec.get("venue_lamp_day_damp", 1.0))
		set_venue_lamp_lit(root, init_lit, init_damp)

	# 4. 真实 3D 物理碰撞体积挂载 (幽灵预览态跳过全部 StaticBody3D 碰撞体，防止放置射线自遮挡!)
	if not ghost_mode:
		var solid_mask: int = 1 | 32
		# 仅平顶露台与穹顶露台挂 Layer 4 可行走屋面；斜坡屋顶改挂 Layer 1 | 32 防止悬空可行走面!
		var is_walkable_roof: bool = roof_type in ["flat_parapet", "dome_kasbah"]
		var roof_layer_bits: int = 4 if is_walkable_roof else solid_mask
		var roof_col_w: float = top_w if roof_type == "flat_parapet" else (top_w * 0.90)
		var roof_col_d: float = top_d if roof_type == "flat_parapet" else (top_d * 0.90)
		var roof_col_parent: Node3D = roof_group if (is_main_cutaway_roof and roof_group != null) else root
		var roof_surf_sb: StaticBody3D = _add_bldg_collider(roof_col_parent, "RoofSurface", Vector3(roof_col_w, 0.24, roof_col_d), Vector3(top_cx, roof_walk_y - 0.10, 0.0), roof_layer_bits, bldg_id, "roof", "")
		if roof_col_parent == roof_group:
			roof_surf_sb.set_meta("is_roof_cutaway_col", true)
			roof_surf_sb.set_meta("base_collision_layer", roof_surf_sb.collision_layer)
		if is_walkable_roof:
			var par_col_h: float = 0.58 if roof_type == "dome_kasbah" else clampf(roof_h * 0.42, 0.52, 0.95)
			var par_x0: float = top_x0 if connect_left else (top_x0 - 0.08)
			var par_x1: float = top_x1 if connect_right else (top_x1 + 0.08)
			var par_w: float = par_x1 - par_x0
			var par_cx: float = (par_x0 + par_x1) * 0.5
			var par_hz: float = top_d * 0.5 + 0.08
			var par_t: float = 0.22
			var par_cy: float = cur_y + par_col_h * 0.5
			var pf_sb: StaticBody3D = _add_bldg_collider(roof_col_parent, "ParapetFront", Vector3(par_w, par_col_h, par_t), Vector3(par_cx, par_cy, par_hz - par_t * 0.5), solid_mask, bldg_id, "parapet", "")
			if roof_col_parent == roof_group:
				pf_sb.set_meta("is_roof_cutaway_col", true)
				pf_sb.set_meta("base_collision_layer", pf_sb.collision_layer)
			var back_ops: Array = rooftop_openings.get("back", []) as Array if roof_type == "flat_parapet" else []
			var back_segs: Array[Vector2] = _split_span_by_openings(par_x0, par_x1, back_ops, 0.92)
			for bsi in range(back_segs.size()):
				var bs_v: Vector2 = back_segs[bsi]
				var pb_sb: StaticBody3D = _add_bldg_collider(roof_col_parent, "ParapetBack_%d" % bsi if back_segs.size() > 1 else "ParapetBack", Vector3(bs_v.y - bs_v.x, par_col_h, par_t), Vector3((bs_v.x + bs_v.y) * 0.5, par_cy, -par_hz + par_t * 0.5), solid_mask, bldg_id, "parapet", "")
				if roof_col_parent == roof_group:
					pb_sb.set_meta("is_roof_cutaway_col", true)
					pb_sb.set_meta("base_collision_layer", pb_sb.collision_layer)
			if not merge_roof_left and not (has_ext_stair and stair_on_left and roof_type == "flat_parapet" and floors == 1):
				var left_ops: Array = rooftop_openings.get("left", []) as Array if roof_type == "flat_parapet" else []
				var left_segs: Array[Vector2] = _split_span_by_openings(-par_hz, par_hz, left_ops, 0.92)
				for lsi in range(left_segs.size()):
					var ls_v: Vector2 = left_segs[lsi]
					var pl_sb: StaticBody3D = _add_bldg_collider(roof_col_parent, "ParapetLeft_%d" % lsi if left_segs.size() > 1 else "ParapetLeft", Vector3(par_t, par_col_h, ls_v.y - ls_v.x), Vector3(par_x0 + par_t * 0.5, par_cy, (ls_v.x + ls_v.y) * 0.5), solid_mask, bldg_id, "parapet", "")
					if roof_col_parent == roof_group:
						pl_sb.set_meta("is_roof_cutaway_col", true)
						pl_sb.set_meta("base_collision_layer", pl_sb.collision_layer)
			if not merge_roof_right and not (has_ext_stair and (not stair_on_left) and roof_type == "flat_parapet" and floors == 1):
				var right_ops: Array = rooftop_openings.get("right", []) as Array if roof_type == "flat_parapet" else []
				var right_segs: Array[Vector2] = _split_span_by_openings(-par_hz, par_hz, right_ops, 0.92)
				for rsi in range(right_segs.size()):
					var rs_v: Vector2 = right_segs[rsi]
					var pr_sb: StaticBody3D = _add_bldg_collider(roof_col_parent, "ParapetRight_%d" % rsi if right_segs.size() > 1 else "ParapetRight", Vector3(par_t, par_col_h, rs_v.y - rs_v.x), Vector3(par_x1 - par_t * 0.5, par_cy, (rs_v.x + rs_v.y) * 0.5), solid_mask, bldg_id, "parapet", "")
					if roof_col_parent == roof_group:
						pr_sb.set_meta("is_roof_cutaway_col", true)
						pr_sb.set_meta("base_collision_layer", pr_sb.collision_layer)
			if roof_type == "flat_parapet" and (not rooftop_hatch_pid.is_empty() or bool(spec.get("show_rooftop_hatch", false))):
				var hatch_col := _add_bldg_collider(root, "RooftopHatchPick", Vector3(1.18, 0.34, 1.18), Vector3(top_cx, cur_y + 0.26, -top_d * 0.5 + 0.72), 4 | 32, bldg_id, "rooftop_hatch", "")
				hatch_col.set_meta("is_rooftop_hatch", true)
				hatch_col.set_meta("rooftop_hatch_pid", rooftop_hatch_pid if not rooftop_hatch_pid.is_empty() else bldg_id)
			if roof_type == "dome_kasbah":
				var dom_h_c: float = roof_h * 1.12
				var dom_w_c: float = minf(top_w, top_d) * 0.72
				var dom_sb: StaticBody3D = _add_bldg_collider(roof_col_parent, "DomeDrumSolid", Vector3(dom_w_c, dom_h_c, dom_w_c), Vector3(top_cx, cur_y + dom_h_c * 0.5 + 0.08, 0.0), solid_mask, bldg_id, "roof", "")
				if roof_col_parent == roof_group:
					dom_sb.set_meta("is_roof_cutaway_col", true)
					dom_sb.set_meta("base_collision_layer", dom_sb.collision_layer)
		if not portal_to.is_empty():
			var door_w: float = clampf(width_x * 0.42, 1.75, 2.45)
			var door_h: float = minf(floor_h * 0.82, 2.65)
			_add_bldg_collider(root, "DoorPortalTrigger", Vector3(door_w, door_h, 0.86), Vector3(0.0, plinth_h + door_h * 0.5, depth_z * 0.5 + 0.12), 16, bldg_id, "doorway", portal_to)
		if open_pavilion:
			var post_hx_c: float = width_x * 0.5 - 0.24
			var post_hz_c: float = depth_z * 0.5 - 0.24
			var post_idx: int = 0
			for sx_c in [-1.0, 1.0]:
				for sz_c in [-1.0, 1.0]:
					_add_bldg_collider(root, "PavilionPost_%d" % post_idx, Vector3(0.38, cur_y, 0.38), Vector3(sx_c * post_hx_c, cur_y * 0.5, sz_c * post_hz_c), solid_mask, bldg_id, "post", "")
					post_idx += 1
		elif pass_through_arch:
			var wing_cw: float = (top_w - arch_w) * 0.5
			var wing_cx2: float = arch_w * 0.5 + wing_cw * 0.5
			var over_h: float = maxf(cur_y - arch_h, 0.5)
			_add_bldg_collider(root, "BuildingWingL", Vector3(wing_cw, cur_y, top_d), Vector3(-wing_cx2, cur_y * 0.5, 0.0), solid_mask, bldg_id, "body", "")
			_add_bldg_collider(root, "BuildingWingR", Vector3(wing_cw, cur_y, top_d), Vector3(wing_cx2, cur_y * 0.5, 0.0), solid_mask, bldg_id, "body", "")
			_add_bldg_collider(root, "BuildingArchTop", Vector3(arch_w, over_h, top_d), Vector3(0.0, arch_h + over_h * 0.5, 0.0), solid_mask, bldg_id, "body", "")
		elif recessed_porch:
			var f1_top: float = plinth_h + floor_h
			var rear_dc: float = maxf(depth_z - porch_d, 1.2)
			var sb_wc: float = (width_x - porch_w) * 0.5
			var sb_xc: float = porch_w * 0.5 + sb_wc * 0.5
			_add_bldg_collider(root, "BuildingRearCore", Vector3(width_x, f1_top, rear_dc), Vector3(0.0, f1_top * 0.5, -depth_z * 0.5 + rear_dc * 0.5), solid_mask, bldg_id, "body", "")
			_add_bldg_collider(root, "BuildingPorchBayL", Vector3(sb_wc, f1_top, porch_d), Vector3(-sb_xc, f1_top * 0.5, depth_z * 0.5 - porch_d * 0.5), solid_mask, bldg_id, "body", "")
			_add_bldg_collider(root, "BuildingPorchBayR", Vector3(sb_wc, f1_top, porch_d), Vector3( sb_xc, f1_top * 0.5, depth_z * 0.5 - porch_d * 0.5), solid_mask, bldg_id, "body", "")
			_add_bldg_collider(root, "PorchWalkFloor", Vector3(porch_w, plinth_h, porch_d + 0.36), Vector3(0.0, plinth_h * 0.5, depth_z * 0.5 - porch_d * 0.5 + 0.16), 4 | (16 if not portal_to.is_empty() else 0), bldg_id, "porch", portal_to)
			if cur_y > f1_top + 0.2:
				_add_bldg_collider(root, "BuildingUpperBody", Vector3(top_w, cur_y - f1_top, top_d), Vector3(top_cx, f1_top + (cur_y - f1_top) * 0.5, 0.0), solid_mask, bldg_id, "body", "")
		else:
			_add_bldg_collider(root, "BuildingSolidBody", Vector3(top_w, cur_y, top_d), Vector3(top_cx, cur_y * 0.5, 0.0), solid_mask, bldg_id, "body", "")

		if bool(wing_info.get("active", false)):
			var w_mode_c: String = String(wing_info.get("mode", "none"))
			var w_w: float = float(wing_info["width_m"])
			var w_d: float = float(wing_info["depth_m"])
			var w_cx: float = float(wing_info["cx"])
			var w_cz: float = float(wing_info["cz"])
			var w_h: float = plinth_h + float(int(wing_info["floors"])) * floor_h
			_add_bldg_collider(root, "WingSolidBody", Vector3(w_w, w_h, w_d), Vector3(w_cx, w_h * 0.5, w_cz), solid_mask, bldg_id, "body", "")
			# 副翼双坡屋顶为装饰性坡顶 (非可行走露台)，归入 BuildingRoofGroup，透视屋顶开启时随屋顶隐去碰撞!
			var wing_roof_parent: Node3D = roof_group if roof_group != null else root
			var wr_sb: StaticBody3D = _add_bldg_collider(wing_roof_parent, "WingRoofSurface", Vector3(w_w * 0.88, 0.22, w_d * 0.88), Vector3(w_cx, w_h + roof_h * 0.38, w_cz), 1 | 32, bldg_id, "roof", "")
			if wing_roof_parent == roof_group:
				wr_sb.set_meta("is_roof_cutaway_col", true)
				wr_sb.set_meta("base_collision_layer", wr_sb.collision_layer)
			if w_mode_c == "rear_t":
				_add_bldg_collider(root, "WingWallB", Vector3(w_w, w_h - plinth_h, 0.16), Vector3(w_cx, plinth_h + (w_h - plinth_h) * 0.5, w_cz - w_d * 0.5 + 0.05), 2, bldg_id, "back", "")
			else:
				_add_bldg_collider(root, "WingWallF", Vector3(w_w, w_h - plinth_h, 0.16), Vector3(w_cx, plinth_h + (w_h - plinth_h) * 0.5, w_cz + w_d * 0.5 - 0.05), 2, bldg_id, "front", "")
			_add_bldg_collider(root, "WingWallL", Vector3(0.16, w_h - plinth_h, w_d), Vector3(w_cx - w_w * 0.5 + 0.05, plinth_h + (w_h - plinth_h) * 0.5, w_cz), 2, bldg_id, "left", "")
			_add_bldg_collider(root, "WingWallR", Vector3(0.16, w_h - plinth_h, w_d), Vector3(w_cx + w_w * 0.5 - 0.05, plinth_h + (w_h - plinth_h) * 0.5, w_cz), 2, bldg_id, "right", "")

	return root


static func _add_hollow_band_frame(
	st: SurfaceTool,
	x0: float,
	x1: float,
	fd: float,
	cy: float,
	band_h: float,
	band_t: float,
	uv: Vector2,
	connect_left: bool = false,
	connect_right: bool = false,
	cz_off: float = 0.0
) -> void:
	## Emits a 4-sided perimeter frieze frame matching a solid band on all outer faces while keeping the
	## interior ceiling cavity open so the Architectural Dollhouse Section Cap reads with real depth!
	var fw: float = maxf(x1 - x0, 0.10)
	var cx: float = (x0 + x1) * 0.5
	var hz: float = fd * 0.5
	var bt: float = minf(band_t, minf(fw, fd) * 0.45)
	_add_box(st, Vector3(fw, band_h, bt), Vector3(cx, cy, cz_off + hz - bt * 0.5), uv)
	_add_box(st, Vector3(fw, band_h, bt), Vector3(cx, cy, cz_off - hz + bt * 0.5), uv)
	var side_d: float = maxf(fd - bt * 2.0, 0.08)
	if not connect_left:
		_add_box(st, Vector3(bt, band_h, side_d), Vector3(x0 + bt * 0.5, cy, cz_off), uv)
	if not connect_right:
		_add_box(st, Vector3(bt, band_h, side_d), Vector3(x1 - bt * 0.5, cy, cz_off), uv)


static func _build_dollhouse_section_cap(
	st: SurfaceTool,
	fw: float,
	fd: float,
	top_y: float,
	collar_h: float,
	collar_w: float,
	uv_collar: Vector2,
	uv_deck: Vector2,
	uv_joist: Vector2,
	cx_off: float = 0.0,
	cz_off: float = 0.0
) -> void:
	## Architectural Dollhouse Section Cap at eave `top_y`:
	## 0.18m dark-timber (`wood_dark`) top wall-plate collar rim + recessed warm oak plank loft deck
	## & cedar ceiling joists so open-roof buildings have physical wall thickness (zero empty grass pit!).
	var tx0: float = cx_off - fw * 0.5
	var tx1: float = cx_off + fw * 0.5
	var hz: float = fd * 0.5
	var cw: float = minf(collar_w, minf(fw, fd) * 0.25)
	var y_bot: float = top_y - collar_h
	var y_mid: float = top_y - collar_h * 0.5

	# 1. Dark-timber perimeter top wall-plate collar rim (strictly flush within [tx0..tx1] x [-hz..+hz])
	_add_box(st, Vector3(fw, collar_h, cw), Vector3(cx_off, y_mid, cz_off + hz - cw * 0.5), uv_collar)
	_add_box(st, Vector3(fw, collar_h, cw), Vector3(cx_off, y_mid, cz_off - hz + cw * 0.5), uv_collar)
	var inner_d: float = maxf(fd - cw * 2.0, 0.12)
	_add_box(st, Vector3(cw, collar_h, inner_d), Vector3(tx0 + cw * 0.5, y_mid, cz_off), uv_collar)
	_add_box(st, Vector3(cw, collar_h, inner_d), Vector3(tx1 - cw * 0.5, y_mid, cz_off), uv_collar)

	# 2. Recessed warm miniature oak wood-plank ceiling/loft deck + timber ceiling joists
	var in_w: float = maxf(fw - cw * 2.0 + 0.02, 0.16)
	var in_d: float = maxf(fd - cw * 2.0 + 0.02, 0.16)
	_add_box(st, Vector3(in_w, 0.06, in_d), Vector3(cx_off, y_bot - 0.01, cz_off), uv_deck)
	if in_w >= 0.70 and in_d >= 0.60:
		_add_box(st, Vector3(in_w - 0.04, 0.032, minf(0.11, in_d * 0.16)), Vector3(cx_off, y_bot + 0.032, cz_off), uv_joist)
		var n_joists: int = clampi(int(round(in_w / 0.92)), 2, 10)
		for ji in range(1, n_joists):
			var jx: float = (cx_off - in_w * 0.5) + float(ji) * (in_w / float(n_joists))
			_add_box(st, Vector3(0.065, 0.024, in_d - 0.04), Vector3(jx, y_bot + 0.028, cz_off), uv_joist)
	if in_w >= 2.20 and in_d >= 1.80:
		var hx_h: float = cx_off - in_w * 0.24
		var hz_h: float = cz_off - in_d * 0.20
		_add_box(st, Vector3(0.76, 0.028, 0.58), Vector3(hx_h, y_bot + 0.034, hz_h), uv_collar)
		_add_box(st, Vector3(0.62, 0.032, 0.44), Vector3(hx_h, y_bot + 0.036, hz_h), uv_joist)


static func _build_kasbah_relief(
	st: SurfaceTool,
	fw: float,
	fd: float,
	y0: float,
	fh: float,
	uv_trim: Vector2,
	uv_accent: Vector2,
	uv_void: Vector2,
	skip_center_arch: bool,
	arch_w: float,
	skip_facade_windows: bool = false,
	cx_off: float = 0.0,
	connect_left: bool = false,
	connect_right: bool = false,
	hollow_top_trim: bool = false
) -> void:
	var hx: float = fw * 0.5
	var fx0: float = cx_off - hx
	var fx1: float = cx_off + hx
	var hz: float = fd * 0.5
	var cy: float = y0 + fh * 0.5
	for sx in [-1.0, 1.0]:
		if (sx < 0.0 and connect_left) or (sx > 0.0 and connect_right):
			continue
		for sz in [-1.0, 1.0]:
			_add_box(st, Vector3(0.28, fh + 0.04, 0.28), Vector3(cx_off + sx * (hx - 0.06), cy, sz * (hz - 0.06)), uv_trim)
	# 红陶摩洛哥几何檐口腰线 + 前后双面外露木椽头 + 底部风化砂岩护墙裙
	var sp18: Vector2 = _clamp_x_span(fx0 - 0.09, fx1 + 0.09, fx0, fx1, connect_left, connect_right)
	var sp12: Vector2 = _clamp_x_span(fx0 - 0.06, fx1 + 0.06, fx0, fx1, connect_left, connect_right)
	var sp06: Vector2 = _clamp_x_span(fx0 - 0.03, fx1 + 0.03, fx0, fx1, connect_left, connect_right)
	if hollow_top_trim:
		_add_hollow_band_frame(st, sp18.x - sp18.y * 0.5, sp18.x + sp18.y * 0.5, fd + 0.18, y0 + fh - 0.10, 0.18, 0.20, uv_trim, connect_left, connect_right)
	else:
		_add_box(st, Vector3(sp18.y, 0.18, fd + 0.18), Vector3(sp18.x, y0 + fh - 0.10, 0.0), uv_trim)
	_add_box(st, Vector3(sp12.y, 0.10, fd + 0.12), Vector3(sp12.x, y0 + fh - 0.25, 0.0), uv_accent)
	if not skip_center_arch:
		_add_box(st, Vector3(sp06.y, 0.24, fd + 0.06), Vector3(sp06.x, y0 + 0.12, 0.0), uv_trim)
	var n_rafters: int = maxi(3, int(round(fw / 1.15)))
	for rfi in range(n_rafters):
		var rfx: float = fx0 + 0.42 + float(rfi) * ((fw - 0.84) / float(maxi(n_rafters - 1, 1)))
		for fz_s in [-1.0, 1.0]:
			_add_box(st, Vector3(0.14, 0.12, 0.22), Vector3(rfx, y0 + fh - 0.36, fz_s * (hz + 0.08)), uv_void)

	if skip_facade_windows:
		return

	# 正立面非重叠 3D 摩洛哥砂岩拱窗套与木格栅百叶 (零共面重叠，清晰呈现中东古城立面进深!)
	var n_bays: int = maxi(2, int(round(fw / 2.2)))
	var bay_w: float = fw / float(n_bays)
	for bi in range(n_bays):
		var bx: float = fx0 + (float(bi) + 0.5) * bay_w
		if skip_center_arch and absf(bx) < arch_w * 0.65:
			continue
		var nw: float = minf(bay_w * 0.48, 0.88)
		var nh: float = minf(fh * 0.48, 1.52)
		var ny: float = y0 + fh * 0.50
		var jw: float = 0.12
		# 深色木百叶窗芯 (独立凸出墙面 5.5cm，背后无任何次级装饰盒重叠)
		_add_box(st, Vector3(nw, nh, 0.07), Vector3(bx, ny, hz + 0.035), uv_void)
		# 左右砂岩窗套立柱 + 顶部阶梯拱楣 + 底部红陶窗台 + 木格栅横档
		for side_j in [-1.0, 1.0]:
			_add_box(st, Vector3(jw, nh + 0.16, 0.13), Vector3(bx + side_j * (nw * 0.5 + jw * 0.5), ny, hz + 0.065), uv_trim)
		_add_box(st, Vector3(nw + jw * 2.0 + 0.08, 0.16, 0.15), Vector3(bx, ny + nh * 0.5 + 0.08, hz + 0.075), uv_trim)
		_add_box(st, Vector3((nw + jw * 2.0) * 0.62, 0.12, 0.17), Vector3(bx, ny + nh * 0.5 + 0.20, hz + 0.085), uv_accent)
		_add_box(st, Vector3(nw + jw * 2.0 + 0.12, 0.13, 0.18), Vector3(bx, ny - nh * 0.5 - 0.065, hz + 0.09), uv_accent)
		_add_box(st, Vector3(nw - 0.02, 0.09, 0.11), Vector3(bx, ny + 0.06, hz + 0.065), uv_trim)


static func _split_span_by_openings(span_a: float, span_b: float, openings: Array, half_w: float = 0.90) -> Array[Vector2]:
	var segs: Array[Vector2] = [Vector2(span_a, span_b)]
	if openings.is_empty() or span_b <= span_a + 0.05:
		return segs
	var sorted_ops: Array[float] = []
	for ov in openings:
		sorted_ops.append(float(ov))
	sorted_ops.sort()
	for o_pos in sorted_ops:
		var cut_a: float = o_pos - half_w
		var cut_b: float = o_pos + half_w
		var next_segs: Array[Vector2] = []
		for sg in segs:
			if cut_b <= sg.x + 0.04 or cut_a >= sg.y - 0.04:
				next_segs.append(sg)
			else:
				if cut_a > sg.x + 0.12:
					next_segs.append(Vector2(sg.x, cut_a))
				if cut_b < sg.y - 0.12:
					next_segs.append(Vector2(cut_b, sg.y))
		segs = next_segs
	return segs


static func _build_flat_parapet_roof(
	st: SurfaceTool,
	fw: float,
	fd: float,
	y0: float,
	ph: float,
	uv_wall: Vector2,
	uv_trim: Vector2,
	uv_roof: Vector2,
	uv_roof_alt: Vector2,
	cx_off: float = 0.0,
	connect_left: bool = false,
	connect_right: bool = false,
	merge_roof_left: bool = false,
	merge_roof_right: bool = false,
	rooftop_openings: Dictionary = {},
	show_hatch: bool = false
) -> void:
	var tx0: float = cx_off - fw * 0.5
	var tx1: float = cx_off + fw * 0.5
	var hx0: float = (tx0 + 0.01) if connect_left else (tx0 - 0.08)
	var hx1: float = (tx1 - 0.01) if connect_right else (tx1 + 0.08)
	var outer_w: float = hx1 - hx0
	var outer_cx: float = (hx0 + hx1) * 0.5
	var hz: float = fd * 0.5 + 0.08
	var wall_t: float = 0.22
	var outer_d: float = fd + 0.16
	# 屋面铺砖层：联排平顶贯通侧无缝延展至地块分界线 (y_top = y0 + 0.12m)
	var deck_x0: float = tx0 if merge_roof_left else (hx0 + wall_t - 0.01)
	var deck_x1: float = tx1 if merge_roof_right else (hx1 - wall_t + 0.01)
	_add_box(st, Vector3(maxf(0.4, deck_x1 - deck_x0), 0.14, maxf(0.4, outer_d - wall_t * 2.0 + 0.02)), Vector3((deck_x0 + deck_x1) * 0.5, y0 + 0.05, 0.0), uv_roof)
	# Subtle stone deck joint grid for crisp 5th-facade detail from -75 deg overhead!
	var n_dx: int = maxi(2, int(round((deck_x1 - deck_x0) / 1.8)))
	for di in range(1, n_dx):
		var dx_p: float = lerpf(deck_x0, deck_x1, float(di) / float(n_dx))
		_add_box(st, Vector3(0.06, 0.02, maxf(0.4, outer_d - wall_t * 2.0 - 0.12)), Vector3(dx_p, y0 + 0.125, 0.0), uv_roof_alt)
	if merge_roof_left:
		_add_box(st, Vector3(0.18, 0.025, maxf(0.4, outer_d - wall_t * 2.0)), Vector3(tx0 + 0.09, y0 + 0.128, 0.0), uv_trim)
	if merge_roof_right:
		_add_box(st, Vector3(0.18, 0.025, maxf(0.4, outer_d - wall_t * 2.0)), Vector3(tx1 - 0.09, y0 + 0.128, 0.0), uv_trim)

	# 南侧正立面女墙 + 压顶条（始终连续，防前坠）
	var cop_sp: Vector2 = _clamp_x_span(tx0 - 0.11, tx1 + 0.11, tx0 + 0.01, tx1 - 0.01, connect_left, connect_right)
	_add_box(st, Vector3(outer_w, ph, wall_t), Vector3(outer_cx, y0 + ph * 0.5, hz - wall_t * 0.5), uv_wall)
	_add_box(st, Vector3(cop_sp.y, 0.09, wall_t + 0.06), Vector3(cop_sp.x, y0 + ph + 0.04, hz - wall_t * 0.5), uv_roof_alt)

	# 北侧女墙（支持自动开 1.8m 石框天台入口！）
	var back_ops: Array = rooftop_openings.get("back", []) as Array
	var back_segs: Array[Vector2] = _split_span_by_openings(hx0, hx1, back_ops, 0.90)
	for bs in back_segs:
		var bw_s: float = bs.y - bs.x
		var bcx_s: float = (bs.x + bs.y) * 0.5
		_add_box(st, Vector3(bw_s, ph, wall_t), Vector3(bcx_s, y0 + ph * 0.5, -hz + wall_t * 0.5), uv_wall)
		_add_box(st, Vector3(bw_s + 0.04, 0.09, wall_t + 0.06), Vector3(bcx_s, y0 + ph + 0.04, -hz + wall_t * 0.5), uv_roof_alt)
	for bop in back_ops:
		var bx_o: float = float(bop)
		for side_p in [-1.0, 1.0]:
			var px_p: float = clampf(bx_o + side_p * 0.96, hx0 + 0.14, hx1 - 0.14)
			_add_box(st, Vector3(0.28, ph + 0.22, 0.30), Vector3(px_p, y0 + (ph + 0.22) * 0.5, -hz + wall_t * 0.5), uv_trim)

	# 西侧女墙（非共墙且非天台贯通时，支持自动开 1.8m 阶梯门洞）
	if not connect_left:
		var left_ops: Array = rooftop_openings.get("left", []) as Array
		var left_segs: Array[Vector2] = _split_span_by_openings(-hz, hz, left_ops, 0.90)
		for ls in left_segs:
			var ld_s: float = ls.y - ls.x
			var lcz_s: float = (ls.x + ls.y) * 0.5
			_add_box(st, Vector3(wall_t, ph, ld_s), Vector3(hx0 + wall_t * 0.5, y0 + ph * 0.5, lcz_s), uv_wall)
			_add_box(st, Vector3(wall_t + 0.06, 0.09, ld_s + 0.04), Vector3(hx0 + wall_t * 0.5, y0 + ph + 0.04, lcz_s), uv_roof_alt)
		for lop in left_ops:
			var lz_o: float = float(lop)
			for side_p in [-1.0, 1.0]:
				var pz_p: float = clampf(lz_o + side_p * 0.96, -hz + 0.14, hz - 0.14)
				_add_box(st, Vector3(0.30, ph + 0.22, 0.28), Vector3(hx0 + wall_t * 0.5, y0 + (ph + 0.22) * 0.5, pz_p), uv_trim)

	# 东侧女墙（非共墙且非天台贯通时，支持自动开 1.8m 阶梯门洞）
	if not connect_right:
		var right_ops: Array = rooftop_openings.get("right", []) as Array
		var right_segs: Array[Vector2] = _split_span_by_openings(-hz, hz, right_ops, 0.90)
		for rs in right_segs:
			var rd_s: float = rs.y - rs.x
			var rcz_s: float = (rs.x + rs.y) * 0.5
			_add_box(st, Vector3(wall_t, ph, rd_s), Vector3(hx1 - wall_t * 0.5, y0 + ph * 0.5, rcz_s), uv_wall)
			_add_box(st, Vector3(wall_t + 0.06, 0.09, rd_s + 0.04), Vector3(hx1 - wall_t * 0.5, y0 + ph + 0.04, rcz_s), uv_roof_alt)
		for rop in right_ops:
			var rz_o: float = float(rop)
			for side_p in [-1.0, 1.0]:
				var pz_p: float = clampf(rz_o + side_p * 0.96, -hz + 0.14, hz - 0.14)
				_add_box(st, Vector3(0.30, ph + 0.22, 0.28), Vector3(hx1 - wall_t * 0.5, y0 + (ph + 0.22) * 0.5, pz_p), uv_trim)

	# 四角立柱垛口（非共墙角）
	for sx in [-1.0, 1.0]:
		if (sx < 0.0 and connect_left) or (sx > 0.0 and connect_right):
			continue
		var px_c: float = (hx0 + 0.12) if sx < 0.0 else (hx1 - 0.12)
		for sz in [-1.0, 1.0]:
			_add_box(st, Vector3(0.36, ph + 0.28, 0.36), Vector3(px_c, y0 + (ph + 0.28) * 0.5, sz * (hz - 0.12)), uv_trim)

	# 精致石木天台出入舱口 (Rooftop Access Hatch, 位于北侧中段，低矮不遮挡视线且支持直接点击上下楼!)
	if show_hatch:
		var h_cz: float = -fd * 0.5 + 0.72
		_add_box(st, Vector3(1.12, 0.18, 1.12), Vector3(cx_off, y0 + 0.20, h_cz), uv_wall)
		_add_box(st, Vector3(1.18, 0.07, 1.18), Vector3(cx_off, y0 + 0.30, h_cz), uv_trim)
		_add_tilted_box(st, Vector3(0.96, 0.07, 0.96), Vector3(cx_off, y0 + 0.35, h_cz), Vector3(0.10, 0.0, 0.0), uv_roof_alt)
		_add_box(st, Vector3(0.24, 0.05, 0.07), Vector3(cx_off, y0 + 0.37, h_cz + 0.36), uv_trim)


static func _build_dome_kasbah_roof(
	st: SurfaceTool,
	fw: float,
	fd: float,
	y0: float,
	dh: float,
	uv_wall: Vector2,
	uv_trim: Vector2,
	uv_brass: Vector2,
	uv_roof: Vector2,
	uv_roof_alt: Vector2,
	cx_off: float = 0.0,
	connect_left: bool = false,
	connect_right: bool = false
) -> void:
	var par_h: float = 0.58
	_build_flat_parapet_roof(st, fw, fd, y0, par_h, uv_wall, uv_trim, uv_roof, uv_roof_alt, cx_off, connect_left, connect_right)
	var base_r: float = minf(fw, fd) * 0.36
	var drum_h: float = dh * 0.30
	_add_box(st, Vector3(base_r * 2.05, drum_h, base_r * 2.05), Vector3(cx_off, y0 + drum_h * 0.5 + 0.08, 0.0), uv_trim)
	_add_box(st, Vector3(base_r * 1.92, drum_h, base_r * 1.92), Vector3(cx_off, y0 + drum_h * 0.5 + 0.10, 0.0), uv_wall)
	var tiers: int = 5
	var rem_h: float = maxf(dh - drum_h, 0.85)
	for ti in range(tiers):
		var f0: float = float(ti) / float(tiers)
		var cos_f: float = cos(f0 * PI * 0.46)
		var tw: float = base_r * 1.95 * cos_f
		var th_seg: float = (rem_h / float(tiers)) * 1.08
		var ty: float = y0 + drum_h + 0.08 + f0 * rem_h + th_seg * 0.4
		var r_uv: Vector2 = uv_roof_alt if (ti == 0) else uv_roof
		_add_box(st, Vector3(tw, th_seg, tw), Vector3(cx_off, ty, 0.0), r_uv)
		_add_tilted_box(st, Vector3(tw * 0.96, th_seg * 0.96, tw * 0.96), Vector3(cx_off, ty, 0.0), Vector3(0.0, PI * 0.25, 0.0), r_uv)
	_add_box(st, Vector3(0.22, 0.26, 0.22), Vector3(cx_off, y0 + dh + 0.12, 0.0), uv_brass)
	_add_box(st, Vector3(0.09, 0.42, 0.09), Vector3(cx_off, y0 + dh + 0.42, 0.0), uv_brass)


static func _build_timber_frame_relief(st: SurfaceTool, fw: float, fd: float, y0: float, fh: float, uv_trim: Vector2, uv_accent: Vector2, skip_center_arch: bool = false, arch_w: float = 0.0, cx_off: float = 0.0, connect_left: bool = false, connect_right: bool = false, hollow_top_trim: bool = false) -> void:
	var hx: float = fw * 0.5
	var fx0: float = cx_off - hx
	var fx1: float = cx_off + hx
	var hz: float = fd * 0.5
	var cy: float = y0 + fh * 0.5
	for sx in [-1.0, 1.0]:
		if (sx < 0.0 and connect_left) or (sx > 0.0 and connect_right):
			continue
		for sz in [-1.0, 1.0]:
			_add_box(st, Vector3(0.20, fh + 0.04, 0.20), Vector3(cx_off + sx * (hx - 0.03), cy, sz * (hz - 0.03)), uv_trim)
	var top_sp: Vector2 = _clamp_x_span(fx0 - 0.06, fx1 + 0.06, fx0, fx1, connect_left, connect_right)
	if hollow_top_trim:
		_add_hollow_band_frame(st, top_sp.x - top_sp.y * 0.5, top_sp.x + top_sp.y * 0.5, fd + 0.12, y0 + fh - 0.06, 0.18, 0.20, uv_trim, connect_left, connect_right)
	else:
		_add_box(st, Vector3(top_sp.y, 0.18, fd + 0.12), Vector3(top_sp.x, y0 + fh - 0.06, 0.0), uv_trim)
	if skip_center_arch:
		var wing_w: float = maxf(0.24, (fw - arch_w) * 0.5)
		var wing_cx: float = arch_w * 0.5 + wing_w * 0.5
		for side_s in [-1.0, 1.0]:
			var wsp: Vector2 = _clamp_x_span(cx_off + side_s * wing_cx - (wing_w + 0.04) * 0.5, cx_off + side_s * wing_cx + (wing_w + 0.04) * 0.5, fx0, fx1, connect_left, connect_right)
			_add_box(st, Vector3(wsp.y, 0.14, fd + 0.08), Vector3(wsp.x, y0 + 0.08, 0.0), uv_trim)
	else:
		var bot_sp: Vector2 = _clamp_x_span(fx0 - 0.04, fx1 + 0.04, fx0, fx1, connect_left, connect_right)
		_add_box(st, Vector3(bot_sp.y, 0.14, fd + 0.08), Vector3(bot_sp.x, y0 + 0.08, 0.0), uv_trim)

	var n_bays: int = maxi(2, int(round(fw / 2.0)))
	var bay_w: float = fw / float(n_bays)
	for bi in range(1, n_bays):
		var bx: float = fx0 + float(bi) * bay_w
		if skip_center_arch and absf(bx) < arch_w * 0.5 + 0.24:
			continue
		_add_box(st, Vector3(0.15, fh, 0.10), Vector3(bx, cy, hz + 0.02), uv_trim)
		_add_box(st, Vector3(0.15, fh, 0.10), Vector3(bx, cy, -hz - 0.02), uv_trim)

	if fd >= 3.0:
		if not connect_right:
			_add_box(st, Vector3(0.10, fh, 0.15), Vector3(fx1 + 0.02, cy, 0.0), uv_trim)
		if not connect_left:
			_add_box(st, Vector3(0.10, fh, 0.15), Vector3(fx0 - 0.02, cy, 0.0), uv_trim)
		if skip_center_arch:
			var wing_w2: float = maxf(0.24, (fw - arch_w) * 0.5)
			var wing_cx2: float = arch_w * 0.5 + wing_w2 * 0.5
			for side_s2 in [-1.0, 1.0]:
				var wsp2: Vector2 = _clamp_x_span(cx_off + side_s2 * wing_cx2 - (wing_w2 + 0.04) * 0.5, cx_off + side_s2 * wing_cx2 + (wing_w2 + 0.04) * 0.5, fx0, fx1, connect_left, connect_right)
				_add_box(st, Vector3(wsp2.y, 0.12, fd + 0.09), Vector3(wsp2.x, y0 + fh * 0.44, 0.0), uv_trim)
		else:
			var mid_sp: Vector2 = _clamp_x_span(fx0 - 0.045, fx1 + 0.045, fx0, fx1, connect_left, connect_right)
			_add_box(st, Vector3(mid_sp.y, 0.12, fd + 0.09), Vector3(mid_sp.x, y0 + fh * 0.44, 0.0), uv_trim)

	var brace_len: float = minf(bay_w * 0.72, fh * 0.42)
	for side_s in [-1.0, 1.0]:
		var b_cx: float = cx_off + side_s * (hx - bay_w * 0.46)
		if skip_center_arch and absf(b_cx) < arch_w * 0.5 + 0.36:
			continue
		var b_cy: float = y0 + fh * 0.34
		for fz_b in [-1.0, 1.0]:
			_add_tilted_box(st, Vector3(0.12, brace_len, 0.08), Vector3(b_cx, b_cy, fz_b * (hz + 0.025)), Vector3(0.0, 0.0, side_s * 0.62), uv_accent)


static func _build_clapboard_relief(st: SurfaceTool, fw: float, fd: float, y0: float, fh: float, uv_trim: Vector2, uv_accent: Vector2, skip_center_arch: bool = false, arch_w: float = 0.0, cx_off: float = 0.0, connect_left: bool = false, connect_right: bool = false, hollow_top_trim: bool = false) -> void:
	var hx: float = fw * 0.5
	var fx0: float = cx_off - hx
	var fx1: float = cx_off + hx
	var hz: float = fd * 0.5
	var cy: float = y0 + fh * 0.5
	for sx in [-1.0, 1.0]:
		if (sx < 0.0 and connect_left) or (sx > 0.0 and connect_right):
			continue
		for sz in [-1.0, 1.0]:
			_add_box(st, Vector3(0.18, fh, 0.18), Vector3(cx_off + sx * (hx - 0.02), cy, sz * (hz - 0.02)), uv_trim)
	var n_ribs: int = maxi(4, int(round(fh / 0.52)))
	var wing_w: float = maxf(0.24, (fw - arch_w) * 0.5)
	var wing_cx: float = arch_w * 0.5 + wing_w * 0.5
	var rib_sp: Vector2 = _clamp_x_span(fx0 - 0.03, fx1 + 0.03, fx0, fx1, connect_left, connect_right)
	for ri in range(1, n_ribs):
		var ry: float = y0 + float(ri) * (fh / float(n_ribs))
		if skip_center_arch:
			for side_s in [-1.0, 1.0]:
				var wsp: Vector2 = _clamp_x_span(cx_off + side_s * wing_cx - (wing_w + 0.04) * 0.5, cx_off + side_s * wing_cx + (wing_w + 0.04) * 0.5, fx0, fx1, connect_left, connect_right)
				_add_box(st, Vector3(wsp.y, 0.07, fd + 0.06), Vector3(wsp.x, ry, 0.0), uv_accent)
		else:
			_add_box(st, Vector3(rib_sp.y, 0.07, fd + 0.06), Vector3(rib_sp.x, ry, 0.0), uv_accent)
	var top_sp: Vector2 = _clamp_x_span(fx0 - 0.06, fx1 + 0.06, fx0, fx1, connect_left, connect_right)
	if hollow_top_trim:
		_add_hollow_band_frame(st, top_sp.x - top_sp.y * 0.5, top_sp.x + top_sp.y * 0.5, fd + 0.12, y0 + fh - 0.06, 0.16, 0.20, uv_trim, connect_left, connect_right)
	else:
		_add_box(st, Vector3(top_sp.y, 0.16, fd + 0.12), Vector3(top_sp.x, y0 + fh - 0.06, 0.0), uv_trim)


static func _build_stone_quoins_relief(st: SurfaceTool, fw: float, fd: float, y0: float, fh: float, uv_trim: Vector2, cx_off: float = 0.0, connect_left: bool = false, connect_right: bool = false) -> void:
	var hx: float = fw * 0.5
	var hz: float = fd * 0.5
	var n_q: int = maxi(4, int(round(fh / 0.56)))
	var qh: float = fh / float(n_q)
	for qi in range(n_q):
		var qy: float = y0 + (float(qi) + 0.5) * qh
		var qw: float = 0.42 if (qi % 2 == 0) else 0.26
		var qd: float = 0.26 if (qi % 2 == 0) else 0.42
		for sx in [-1.0, 1.0]:
			if (sx < 0.0 and connect_left) or (sx > 0.0 and connect_right):
				continue
			for sz in [-1.0, 1.0]:
				_add_box(st, Vector3(qw, qh * 0.84, qd), Vector3(cx_off + sx * (hx - qw * 0.5 + 0.06), qy, sz * (hz - qd * 0.5 + 0.06)), uv_trim)


static func _build_gable_roof_z(st: SurfaceTool, fw: float, fd: float, y0: float, rh: float, uv_wall: Vector2, uv_trim: Vector2, uv_roof: Vector2, uv_roof_alt: Vector2, cx_off: float = 0.0, connect_left: bool = false, connect_right: bool = false) -> void:
	_add_gable_prism_z(st, fw, fd + 0.08, y0, maxf(rh - 0.03, 0.25), uv_wall, cx_off)
	var span_half: float = fw * 0.5 + 0.34
	var slope_len: float = sqrt(span_half * span_half + rh * rh) + 0.14
	var ang: float = atan2(rh, span_half)
	var roof_d: float = fd + 0.64

	var n_tiers: int = 5
	for side_i in [-1, 1]:
		var s: float = float(side_i)
		var side_conn: bool = (side_i == -1 and connect_left) or (side_i == 1 and connect_right)
		var n_sl: Vector3 = Vector3(s * sin(ang), cos(ang), 0.0)
		var outer_span: float = (fw * 0.5 - 0.10) if side_conn else span_half
		var frac_min: float = clampf(1.0 - outer_span / maxf(span_half, 0.1), 0.0, 0.85) if side_conn else 0.0
		var eff_slope_len: float = (sqrt(outer_span * outer_span + (rh * (1.0 - frac_min)) * (rh * (1.0 - frac_min)))) if side_conn else slope_len
		for ti in range(n_tiers):
			var frac0: float = lerpf(frac_min, 1.0, float(ti) / float(n_tiers))
			var frac1: float = lerpf(frac_min, 1.0, float(ti + 1) / float(n_tiers))
			var fm: float = (frac0 + frac1) * 0.5
			var seg_len: float = (eff_slope_len / float(n_tiers)) * (1.04 if side_conn else 1.12)
			var cx: float = cx_off + s * span_half * (1.0 - fm)
			var cy: float = y0 + rh * fm + 0.08
			var tier_d: float = roof_d - float(ti) * 0.010
			var r_uv: Vector2 = uv_roof_alt if (ti == 0) else uv_roof
			_add_tilted_box(st, Vector3(seg_len, 0.14, tier_d), Vector3(cx, cy, 0.0) + n_sl * (float(ti) * 0.014), Vector3(0.0, 0.0, -s * ang), r_uv)
		var fasc_mid_f: float = (frac_min + 1.0) * 0.5
		for fz_s in [-1.0, 1.0]:
			_add_tilted_box(st, Vector3(eff_slope_len + (0.0 if side_conn else 0.06), 0.18, 0.14), Vector3(cx_off + s * span_half * (1.0 - fasc_mid_f), y0 + rh * fasc_mid_f + 0.08, fz_s * (roof_d * 0.5 - 0.04)), Vector3(0.0, 0.0, -s * ang), uv_trim)
		# 5th-facade standing-seam tile batten ribs + stepped course shadow bands (strictly inside side_conn!)
		var n_ribs_z: int = maxi(4, int(round(roof_d / 1.05)))
		for rbi in range(n_ribs_z):
			var rbz: float = -roof_d * 0.43 + float(rbi) * (roof_d * 0.86 / float(maxi(1, n_ribs_z - 1)))
			_add_tilted_box(st, Vector3(eff_slope_len * 0.94, 0.055, 0.09), Vector3(cx_off + s * span_half * (1.0 - fasc_mid_f), y0 + rh * fasc_mid_f + 0.155, rbz) + n_sl * 0.06, Vector3(0.0, 0.0, -s * ang), uv_roof_alt)
		for cbi in [1, 2, 3]:
			var cbf: float = lerpf(frac_min, 1.0, float(cbi) / 4.2)
			_add_tilted_box(st, Vector3(0.11, 0.045, roof_d - 0.10), Vector3(cx_off + s * span_half * (1.0 - cbf), y0 + rh * cbf + 0.145, 0.0) + n_sl * 0.055, Vector3(0.0, 0.0, -s * ang), uv_roof_alt)

	for gz_s in [-1.0, 1.0]:
		var gz: float = gz_s * (fd * 0.5 + 0.05)
		_add_box(st, Vector3(fw * 0.56, 0.13, 0.09), Vector3(cx_off, y0 + rh * 0.42, gz), uv_trim)
		_add_box(st, Vector3(0.14, rh * 0.86, 0.09), Vector3(cx_off, y0 + rh * 0.46, gz), uv_trim)
		for side_tr in [-1.0, 1.0]:
			_add_tilted_box(st, Vector3(0.10, rh * 0.44, 0.08), Vector3(cx_off + side_tr * fw * 0.14, y0 + rh * 0.62, gz), Vector3(0.0, 0.0, -side_tr * 0.62), uv_trim)
	var n_raf: int = maxi(4, int(round(roof_d / 0.68)))
	for ri in range(n_raf):
		var rz: float = -roof_d * 0.44 + float(ri) * (roof_d * 0.88 / float(maxi(1, n_raf - 1)))
		for side_r in [-1.0, 1.0]:
			if (side_r < 0.0 and connect_left) or (side_r > 0.0 and connect_right):
				continue
			_add_box(st, Vector3(0.24, 0.10, 0.10), Vector3(cx_off + side_r * (span_half - 0.04), y0 - 0.02, rz), uv_trim)
	_add_box(st, Vector3(0.26, 0.22, roof_d + 0.08), Vector3(cx_off, y0 + rh + 0.15, 0.0), uv_roof_alt)
	for rti in range(n_raf):
		var rtz: float = -roof_d * 0.44 + float(rti) * (roof_d * 0.88 / float(maxi(1, n_raf - 1)))
		_add_box(st, Vector3(0.34, 0.11, 0.24), Vector3(cx_off, y0 + rh + 0.28, rtz), uv_roof)
	for fin_z in [-1.0, 1.0]:
		_add_box(st, Vector3(0.32, 0.18, 0.24), Vector3(cx_off, y0 + rh + 0.30, fin_z * (roof_d * 0.5 - 0.06)), uv_trim)


static func _build_gable_roof_x(st: SurfaceTool, fw: float, fd: float, y0: float, rh: float, uv_wall: Vector2, uv_trim: Vector2, uv_roof: Vector2, uv_roof_alt: Vector2, cx_off: float = 0.0, connect_left: bool = false, connect_right: bool = false) -> void:
	var tx0: float = cx_off - fw * 0.5
	var tx1: float = cx_off + fw * 0.5
	var pr_sp: Vector2 = _clamp_x_span(tx0 - 0.04, tx1 + 0.04, tx0 + 0.02, tx1 - 0.02, connect_left, connect_right)
	_add_gable_prism_x(st, pr_sp.y, fd, y0, maxf(rh - 0.03, 0.25), uv_wall, pr_sp.x)
	var span_half: float = fd * 0.5 + 0.34
	var slope_len: float = sqrt(span_half * span_half + rh * rh) + 0.14
	var ang: float = atan2(rh, span_half)
	var rx0: float = (tx0 + 0.06) if connect_left else (tx0 - 0.32)
	var rx1: float = (tx1 - 0.06) if connect_right else (tx1 + 0.32)
	var roof_w: float = rx1 - rx0
	var roof_cx: float = (rx0 + rx1) * 0.5

	var n_tiers: int = 5
	for side_i in [-1, 1]:
		var s: float = float(side_i)
		var n_sl: Vector3 = Vector3(0.0, cos(ang), s * sin(ang))
		for ti in range(n_tiers):
			var fm: float = (float(ti) + 0.5) / float(n_tiers)
			var seg_len: float = (slope_len / float(n_tiers)) * 1.14
			var cz: float = s * span_half * (1.0 - fm)
			var cy: float = y0 + rh * fm + 0.08
			var tier_w: float = roof_w - float(ti) * 0.012
			var r_uv: Vector2 = uv_roof_alt if (ti == 0 or ti == 3) else uv_roof
			_add_tilted_box(st, Vector3(tier_w, 0.14, seg_len), Vector3(roof_cx, cy, cz) + n_sl * (float(ti) * 0.015), Vector3(s * ang, 0.0, 0.0), r_uv)
		for fx_s in [-1.0, 1.0]:
			if (fx_s < 0.0 and connect_left) or (fx_s > 0.0 and connect_right):
				continue
			_add_tilted_box(st, Vector3(0.14, 0.18, slope_len + 0.06), Vector3(roof_cx + fx_s * (roof_w * 0.5 + 0.02), y0 + rh * 0.5 + 0.10, s * span_half * 0.5), Vector3(s * ang, 0.0, 0.0), uv_trim)

	var n_raf_x: int = maxi(5, int(round(roof_w / 0.68)))
	var raf_x0: float = (rx0 + 0.24) if connect_left else (roof_cx - roof_w * 0.45)
	var raf_x1: float = (rx1 - 0.24) if connect_right else (roof_cx + roof_w * 0.45)
	for rxi in range(n_raf_x):
		var rx_p: float = lerpf(raf_x0, raf_x1, float(rxi) / float(maxi(1, n_raf_x - 1)))
		for rz_s in [-1.0, 1.0]:
			_add_box(st, Vector3(0.10, 0.10, 0.26), Vector3(rx_p, y0 - 0.02, rz_s * (span_half - 0.04)), uv_trim)
		_add_box(st, Vector3(0.24, 0.11, 0.34), Vector3(rx_p, y0 + rh + 0.28, 0.0), uv_roof)
	# 5th-facade standing-seam barrel tile ribs + horizontal stepped tile courses (strictly inside party walls!)
	var n_ribs_x: int = maxi(4, int(round((raf_x1 - raf_x0) / 1.05)))
	for side_i2 in [-1, 1]:
		var s2: float = float(side_i2)
		var n_sl2: Vector3 = Vector3(0.0, cos(ang), s2 * sin(ang))
		for rbi2 in range(n_ribs_x):
			var rbx: float = lerpf(raf_x0, raf_x1, float(rbi2) / float(maxi(1, n_ribs_x - 1)))
			_add_tilted_box(st, Vector3(0.09, 0.055, slope_len * 0.94), Vector3(rbx, y0 + rh * 0.5 + 0.145, s2 * span_half * 0.5) + n_sl2 * 0.06, Vector3(s2 * ang, 0.0, 0.0), uv_roof_alt)
		for cbi2 in [1, 2, 3]:
			var fm_c: float = float(cbi2) / 4.2
			var c_sp: Vector2 = _clamp_x_span(rx0 + 0.06, rx1 - 0.06, tx0 + 0.08, tx1 - 0.08, connect_left, connect_right)
			_add_tilted_box(st, Vector3(c_sp.y, 0.045, 0.11), Vector3(c_sp.x, y0 + rh * fm_c + 0.145, s2 * span_half * (1.0 - fm_c)) + n_sl2 * 0.055, Vector3(s2 * ang, 0.0, 0.0), uv_roof_alt)
	var ridge_sp: Vector2 = _clamp_x_span(rx0 - 0.06, rx1 + 0.06, tx0 + 0.06, tx1 - 0.06, connect_left, connect_right)
	_add_box(st, Vector3(ridge_sp.y, 0.22, 0.26), Vector3(ridge_sp.x, y0 + rh + 0.16, 0.0), uv_roof_alt)
	for fin_x in [-1.0, 1.0]:
		if (fin_x < 0.0 and connect_left) or (fin_x > 0.0 and connect_right):
			continue
		var fx_fin: float = (rx0 + 0.06) if fin_x < 0.0 else (rx1 - 0.06)
		_add_box(st, Vector3(0.24, 0.18, 0.34), Vector3(fx_fin, y0 + rh + 0.30, 0.0), uv_trim)


static func _build_shed_roof(st: SurfaceTool, fw: float, fd: float, y0: float, rh: float, uv_wall: Vector2, uv_trim: Vector2, uv_roof: Vector2, uv_roof_alt: Vector2, cx_off: float = 0.0, connect_left: bool = false, connect_right: bool = false) -> void:
	var tx0: float = cx_off - fw * 0.5
	var tx1: float = cx_off + fw * 0.5
	_add_shed_wedge_z(st, fw, fd, y0, maxf(rh - 0.04, 0.22), uv_wall, cx_off)
	var rx0: float = (tx0 + 0.06) if connect_left else (tx0 - 0.27)
	var rx1: float = (tx1 - 0.06) if connect_right else (tx1 + 0.27)
	var roof_w: float = rx1 - rx0
	var roof_cx: float = (rx0 + rx1) * 0.5
	var roof_d: float = fd + 0.62
	var slope_len: float = sqrt(roof_d * roof_d + rh * rh)
	var ang: float = atan2(rh, roof_d)
	var n_sl: Vector3 = Vector3(0.0, cos(ang), sin(ang))
	var n_tiers: int = 6
	for ti in range(n_tiers):
		var fm: float = (float(ti) + 0.5) / float(n_tiers)
		var seg_len: float = (slope_len / float(n_tiers)) * 1.14
		var cz: float = (roof_d * 0.5) - fm * roof_d
		var cy: float = y0 + fm * rh + 0.10
		var tier_w: float = roof_w - float(ti) * 0.012
		var r_uv: Vector2 = uv_roof_alt if (ti == 0 or ti == n_tiers - 1) else uv_roof
		_add_tilted_box(st, Vector3(tier_w, 0.14, seg_len), Vector3(roof_cx, cy, cz) + n_sl * (float(ti) * 0.014), Vector3(ang, 0.0, 0.0), r_uv)
	for sx in [-1.0, 1.0]:
		if (sx < 0.0 and connect_left) or (sx > 0.0 and connect_right):
			continue
		_add_tilted_box(st, Vector3(0.14, 0.18, slope_len + 0.06), Vector3(roof_cx + sx * (roof_w * 0.5 + 0.02), y0 + rh * 0.5 + 0.12, 0.0), Vector3(ang, 0.0, 0.0), uv_trim)
	var eave_sp: Vector2 = _clamp_x_span(rx0 - 0.07, rx1 + 0.07, tx0 + 0.05, tx1 - 0.05, connect_left, connect_right)
	# 5th-facade standing-seam ribs along shed slope
	var sh_x0: float = (rx0 + 0.24) if connect_left else (roof_cx - roof_w * 0.44)
	var sh_x1: float = (rx1 - 0.24) if connect_right else (roof_cx + roof_w * 0.44)
	var n_sh_ribs: int = maxi(4, int(round((sh_x1 - sh_x0) / 1.05)))
	for sri in range(n_sh_ribs):
		var srx: float = lerpf(sh_x0, sh_x1, float(sri) / float(maxi(1, n_sh_ribs - 1)))
		_add_tilted_box(st, Vector3(0.09, 0.055, slope_len * 0.94), Vector3(srx, y0 + rh * 0.5 + 0.16, 0.0) + n_sl * 0.06, Vector3(ang, 0.0, 0.0), uv_roof_alt)
	_add_box(st, Vector3(eave_sp.y, 0.12, 0.12), Vector3(eave_sp.x, y0 + 0.04, roof_d * 0.5 + 0.02), uv_trim)
	_add_box(st, Vector3(eave_sp.y, 0.18, 0.22), Vector3(eave_sp.x, y0 + rh + 0.18, -roof_d * 0.5 - 0.02), uv_roof_alt)


static func _build_mansard_roof(st: SurfaceTool, fw: float, fd: float, y0: float, rh: float, uv_trim: Vector2, uv_accent: Vector2, uv_roof: Vector2, uv_roof_alt: Vector2, cx_off: float = 0.0, connect_left: bool = false, connect_right: bool = false) -> void:
	var tx0: float = cx_off - fw * 0.5
	var tx1: float = cx_off + fw * 0.5
	var base_d: float = fd + 0.44
	var cap_d: float = maxf(1.05, fd - 1.36)
	var bx0: float = (tx0 + 0.05) if connect_left else (tx0 - 0.22)
	var bx1: float = (tx1 - 0.05) if connect_right else (tx1 + 0.22)
	var cap_inset: float = maxf(0.20, (fw - maxf(1.25, fw - 1.36)) * 0.5)
	var cx0: float = (tx0 + 0.07) if connect_left else (tx0 + cap_inset)
	var cx1: float = (tx1 - 0.07) if connect_right else (tx1 - cap_inset)
	if cx1 - cx0 < 0.80:
		var mid_c: float = (cx0 + cx1) * 0.5
		cx0 = mid_c - 0.40
		cx1 = mid_c + 0.40
	var cap_w: float = cx1 - cx0
	var cap_cx: float = (cx0 + cx1) * 0.5

	# Eave cornice & 2-band smooth sloped mansard frustum (eliminates blocky staircase silhouette)
	var corn_sp: Vector2 = _clamp_x_span(bx0 - 0.05, bx1 + 0.05, tx0 + 0.04, tx1 - 0.04, connect_left, connect_right)
	_add_box(st, Vector3(corn_sp.y, 0.10, base_d + 0.10), Vector3(corn_sp.x, y0 + 0.04, 0.0), uv_trim)
	var split_t: float = 0.34
	var mx0: float = lerpf(bx0, cx0, split_t)
	var mx1: float = lerpf(bx1, cx1, split_t)
	var mid_d: float = lerpf(base_d, cap_d, split_t)
	var y_bot: float = y0 + 0.08
	var y_mid: float = lerpf(y_bot, y0 + rh, split_t)
	var pad_l: float = 0.0 if connect_left else 0.015
	var pad_r: float = 0.0 if connect_right else 0.015
	_add_asym_frustum_box(st, bx0 - pad_l, bx1 + pad_r, base_d + 0.03, mx0 - pad_l, mx1 + pad_r, mid_d + 0.03, y_bot, y_mid, uv_roof_alt, uv_roof_alt)
	_add_asym_frustum_box(st, mx0, mx1, mid_d, cx0, cx1, cap_d, y_mid - 0.015, y0 + rh, uv_roof, uv_roof)
	# 5th-facade mansard stepped slate course bands (clamped strictly inside party walls!)
	for mb_t in [0.56, 0.78]:
		var mb_x0: float = lerpf(bx0, cx0, float(mb_t))
		var mb_x1: float = lerpf(bx1, cx1, float(mb_t))
		var mb_d: float = lerpf(base_d, cap_d, float(mb_t)) + 0.06
		var mb_sp: Vector2 = _clamp_x_span(mb_x0 - 0.03, mb_x1 + 0.03, tx0 + 0.05, tx1 - 0.05, connect_left, connect_right)
		_add_box(st, Vector3(mb_sp.y, 0.06, mb_d), Vector3(mb_sp.x, lerpf(y_bot, y0 + rh, float(mb_t)), 0.0), uv_roof_alt)
	# Upper mansard deck cornice, slate flat deck, and cresting rail (suppressed on party-wall edges)
	var ucorn_sp: Vector2 = _clamp_x_span(cx0 - 0.11, cx1 + 0.11, tx0 + 0.06, tx1 - 0.06, connect_left, connect_right)
	var udeck_sp: Vector2 = _clamp_x_span(cx0 - 0.03, cx1 + 0.03, tx0 + 0.06, tx1 - 0.06, connect_left, connect_right)
	_add_box(st, Vector3(ucorn_sp.y, 0.11, cap_d + 0.22), Vector3(ucorn_sp.x, y0 + rh + 0.045, 0.0), uv_trim)
	_add_box(st, Vector3(udeck_sp.y, 0.07, cap_d + 0.06), Vector3(udeck_sp.x, y0 + rh + 0.115, 0.0), uv_roof_alt)
	for fz_s in [-1.0, 1.0]:
		_add_box(st, Vector3(cap_w, 0.16, 0.09), Vector3(cap_cx, y0 + rh + 0.18, fz_s * (cap_d * 0.5 - 0.02)), uv_accent)
	for fx_s in [-1.0, 1.0]:
		if (fx_s < 0.0 and connect_left) or (fx_s > 0.0 and connect_right):
			continue
		var rail_x: float = (cx0 + 0.02) if fx_s < 0.0 else (cx1 - 0.02)
		_add_box(st, Vector3(0.09, 0.16, maxf(0.4, cap_d - 0.22)), Vector3(rail_x, y0 + rh + 0.18, 0.0), uv_accent)


static func _add_asym_frustum_box(st: SurfaceTool, x0_bot: float, x1_bot: float, d0: float, x0_top: float, x1_top: float, d1: float, y0: float, y1: float, uv_side: Vector2, uv_cap: Vector2) -> void:
	var hz0: float = d0 * 0.5
	var hz1: float = d1 * 0.5
	var dy: float = maxf(y1 - y0, 0.04)
	var nz_sl: Vector3 = Vector3(0.0, hz0 - hz1, dy).normalized()
	var nx_r: Vector3 = Vector3(dy, x1_bot - x1_top, 0.0).normalized()
	var nx_l: Vector3 = Vector3(-dy, x0_top - x0_bot, 0.0).normalized()
	_emit_quad(st, Vector3(x0_bot, y0, hz0), Vector3(x0_top, y1, hz1), Vector3(x1_top, y1, hz1), Vector3(x1_bot, y0, hz0), nz_sl, uv_side)
	_emit_quad(st, Vector3(x1_bot, y0, -hz0), Vector3(x1_top, y1, -hz1), Vector3(x0_top, y1, -hz1), Vector3(x0_bot, y0, -hz0), Vector3(0.0, nz_sl.y, -nz_sl.z), uv_side)
	_emit_quad(st, Vector3(x1_bot, y0, hz0), Vector3(x1_top, y1, hz1), Vector3(x1_top, y1, -hz1), Vector3(x1_bot, y0, -hz0), nx_r, uv_side)
	_emit_quad(st, Vector3(x0_bot, y0, -hz0), Vector3(x0_top, y1, -hz1), Vector3(x0_top, y1, hz1), Vector3(x0_bot, y0, hz0), nx_l, uv_side)
	_emit_quad(st, Vector3(x0_top, y1, -hz1), Vector3(x1_top, y1, -hz1), Vector3(x1_top, y1, hz1), Vector3(x0_top, y1, hz1), Vector3(0, 1, 0), uv_cap)
	_emit_quad(st, Vector3(x0_bot, y0, hz0), Vector3(x1_bot, y0, hz0), Vector3(x1_bot, y0, -hz0), Vector3(x0_bot, y0, -hz0), Vector3(0, -1, 0), uv_cap)


static func _build_gambrel_roof_z(st: SurfaceTool, fw: float, fd: float, y0: float, rh: float, uv_wall: Vector2, uv_trim: Vector2, uv_roof: Vector2, uv_roof_alt: Vector2, cx_off: float = 0.0, connect_left: bool = false, connect_right: bool = false) -> void:
	var hx_base: float = fw * 0.5 + 0.28
	var hx_knee: float = fw * 0.33
	var y_knee: float = y0 + rh * 0.60
	var y_peak: float = y0 + rh
	_add_gambrel_prism_z(st, fw * 0.5, hx_knee - 0.05, fd + 0.06, y0, y_knee - 0.04, y_peak - 0.04, uv_wall, cx_off)

	var roof_d: float = fd + 0.62
	var len_low: float = sqrt((hx_base - hx_knee) * (hx_base - hx_knee) + (y_knee - y0) * (y_knee - y0)) + 0.14
	var ang_low: float = atan2(y_knee - y0, hx_base - hx_knee)
	var len_up: float = sqrt(hx_knee * hx_knee + (y_peak - y_knee) * (y_peak - y_knee)) + 0.16
	var ang_up: float = atan2(y_peak - y_knee, hx_knee)

	for side_i in [-1, 1]:
		var s: float = float(side_i)
		var side_conn: bool = (side_i == -1 and connect_left) or (side_i == 1 and connect_right)
		var n_low: Vector3 = Vector3(s * sin(ang_low), cos(ang_low), 0.0)
		var n_up: Vector3 = Vector3(s * sin(ang_up), cos(ang_up), 0.0)
		var eff_hx_base: float = (fw * 0.5 - 0.10) if side_conn else hx_base
		var low_t0: float = clampf((hx_base - eff_hx_base) / maxf(hx_base - hx_knee, 0.1), 0.0, 0.85) if side_conn else 0.0
		var eff_len_low: float = (sqrt((eff_hx_base - hx_knee) * (eff_hx_base - hx_knee) + ((y_knee - y0) * (1.0 - low_t0)) * ((y_knee - y0) * (1.0 - low_t0)))) if side_conn else len_low
		for ti in range(3):
			var fm: float = lerpf(low_t0, 1.0, (float(ti) + 0.5) / 3.0)
			var cx: float = cx_off + s * lerpf(hx_base, hx_knee, fm)
			var cy: float = lerpf(y0, y_knee, fm) + 0.07
			var tier_d: float = roof_d - float(ti) * 0.012
			var r_uv: Vector2 = uv_roof_alt if ti == 0 else uv_roof
			_add_tilted_box(st, Vector3((eff_len_low / 3.0) * (1.04 if side_conn else 1.15), 0.14, tier_d), Vector3(cx, cy, 0.0) + n_low * (float(ti) * 0.015), Vector3(0.0, 0.0, -s * ang_low), r_uv)
		for ui in range(3):
			var fm2: float = (float(ui) + 0.5) / 3.0
			var cx2: float = cx_off + s * lerpf(hx_knee, 0.0, fm2)
			var cy2: float = lerpf(y_knee, y_peak, fm2) + 0.08
			var up_tier_d: float = roof_d - 0.018 - float(ui) * 0.012
			_add_tilted_box(st, Vector3((len_up / 3.0) * 1.15, 0.14, up_tier_d), Vector3(cx2, cy2, 0.0) + n_up * (float(ui) * 0.015), Vector3(0.0, 0.0, -s * ang_up), uv_roof)
		var low_mid_t: float = (low_t0 + 1.0) * 0.5
		for fz_s in [-1.0, 1.0]:
			var fz_low: float = fz_s * (roof_d * 0.5 + 0.035)
			var fz_up: float = fz_s * (roof_d * 0.5 + 0.025)
			_add_tilted_box(st, Vector3(eff_len_low + (0.0 if side_conn else 0.04), 0.21, 0.16), Vector3(cx_off + s * lerpf(hx_base, hx_knee, low_mid_t), lerpf(y0, y_knee, low_mid_t) + 0.08, fz_low), Vector3(0.0, 0.0, -s * ang_low), uv_trim)
			_add_tilted_box(st, Vector3(len_up + 0.04, 0.21, 0.16), Vector3(cx_off + s * hx_knee * 0.5, (y_knee + y_peak) * 0.5 + 0.09, fz_up), Vector3(0.0, 0.0, -s * ang_up), uv_trim)

	_add_box(st, Vector3(0.28, 0.22, roof_d + 0.10), Vector3(cx_off, y_peak + 0.15, 0.0), uv_roof_alt)
	var n_grib: int = maxi(4, int(round(roof_d / 1.05)))
	for gri in range(n_grib):
		var grz: float = -roof_d * 0.43 + float(gri) * (roof_d * 0.86 / float(maxi(1, n_grib - 1)))
		_add_box(st, Vector3(0.34, 0.10, 0.22), Vector3(cx_off, y_peak + 0.27, grz), uv_roof)
		for side_g in [-1.0, 1.0]:
			var n_ug: Vector3 = Vector3(side_g * sin(ang_up), cos(ang_up), 0.0)
			_add_tilted_box(st, Vector3(len_up * 0.92, 0.05, 0.09), Vector3(cx_off + side_g * hx_knee * 0.5, (y_knee + y_peak) * 0.5 + 0.14, grz) + n_ug * 0.05, Vector3(0.0, 0.0, -side_g * ang_up), uv_roof_alt)
	for gfin in [-1.0, 1.0]:
		_add_box(st, Vector3(0.32, 0.18, 0.24), Vector3(cx_off, y_peak + 0.29, gfin * (roof_d * 0.5 - 0.04)), uv_trim)


static func _build_hip_pavilion_roof(st: SurfaceTool, fw: float, fd: float, y0: float, rh: float, uv_trim: Vector2, uv_brass: Vector2, uv_roof: Vector2, uv_roof_alt: Vector2, cx_off: float = 0.0, connect_left: bool = false, connect_right: bool = false) -> void:
	var tx0: float = cx_off - fw * 0.5
	var tx1: float = cx_off + fw * 0.5
	var n_tiers: int = 6
	var step_h: float = rh / float(n_tiers)
	for ti in range(n_tiers):
		var frac: float = float(ti) / float(n_tiers)
		var flare: float = (1.0 - frac) * (1.0 - frac * 0.15)
		var tw: float = maxf(0.55, (fw + 0.72) * flare)
		var td: float = maxf(0.55, (fd + 0.72) * flare)
		var sp_t: Vector2 = _clamp_x_span(cx_off - tw * 0.5, cx_off + tw * 0.5, tx0 + 0.06, tx1 - 0.06, connect_left, connect_right)
		var r_uv: Vector2 = uv_roof_alt if (ti == 0 or ti == 2 or ti == 4) else uv_roof
		_add_box(st, Vector3(sp_t.y, step_h * 1.15, td), Vector3(sp_t.x, y0 + (float(ti) + 0.45) * step_h, 0.0), r_uv)
		if ti == 0:
			var sp_tr: Vector2 = _clamp_x_span(cx_off - (tw + 0.12) * 0.5, cx_off + (tw + 0.12) * 0.5, tx0 + 0.05, tx1 - 0.05, connect_left, connect_right)
			_add_box(st, Vector3(sp_tr.y, 0.10, td + 0.12), Vector3(sp_tr.x, y0 + 0.04, 0.0), uv_trim)
	_add_box(st, Vector3(0.42, 0.18, 0.42), Vector3(cx_off, y0 + rh + 0.06, 0.0), uv_trim)
	_add_box(st, Vector3(0.24, 0.30, 0.24), Vector3(cx_off, y0 + rh + 0.28, 0.0), uv_brass)
	_add_box(st, Vector3(0.10, 0.34, 0.10), Vector3(cx_off, y0 + rh + 0.54, 0.0), uv_brass)


static func _build_party_wall_parapet(
	st: SurfaceTool,
	spec: Dictionary,
	top_x0: float,
	top_x1: float,
	top_d: float,
	plinth_h: float,
	floor_h: float,
	floors: int,
	eave_y: float,
	roof_type: String,
	roof_h: float,
	connect_left: bool,
	connect_right: bool,
	uv_stone_a: Vector2,
	uv_stone_b: Vector2,
	merge_roof_left: bool = false,
	merge_roof_right: bool = false,
	st_roof_target: SurfaceTool = null
) -> void:
	## Builds a half-width (0.214m) masonry party-wall pilaster & profile-matched roof firewall coping
	## strictly inside each connected boundary (x = edge_x - sign_x * 0.11). Two joined townhouses combine
	## into a sturdy 0.44m shared firewall with ZERO coplanar faces and ZERO Z-fighting!
	var fw_st: SurfaceTool = st_roof_target if st_roof_target != null else st
	var split_roof: bool = (fw_st != st)
	var wall_t: float = 0.214
	var par_d: float = top_d + 0.22
	var par_hz: float = par_d * 0.5
	var sides: Array[float] = []
	if connect_left:
		sides.append(-1.0)
	if connect_right:
		sides.append(1.0)

	for side_s in sides:
		var edge_x: float = top_x0 if side_s < 0.0 else top_x1
		var px: float = edge_x - side_s * 0.11

		# 1. Street-facing & rear masonry pilasters + plinth cap + 2F belt + eave kneeler corbels
		for fz_s in [-1.0, 1.0]:
			var pz: float = fz_s * (top_d * 0.5 + 0.03)
			if split_roof:
				_add_box(st, Vector3(wall_t, eave_y + 0.20, 0.16), Vector3(px, eave_y * 0.5 - 0.10, pz), uv_stone_a)
				_add_box(st, Vector3(wall_t, 0.14, 0.22), Vector3(px, plinth_h - 0.02, pz), uv_stone_b)
				if floors >= 2:
					_add_box(st, Vector3(wall_t, 0.20, 0.22), Vector3(px, plinth_h + floor_h + 0.06, pz), uv_stone_b)
				_add_box(st, Vector3(wall_t, 0.20, 0.24), Vector3(px, eave_y - 0.10, pz), uv_stone_b)
				_add_box(fw_st, Vector3(wall_t, 0.16, 0.26), Vector3(px, eave_y + 0.08, pz), uv_stone_b)
			else:
				_add_box(st, Vector3(wall_t, eave_y + 0.34, 0.16), Vector3(px, (eave_y + 0.14) * 0.5 - 0.10, pz), uv_stone_a)
				_add_box(st, Vector3(wall_t, 0.14, 0.22), Vector3(px, plinth_h - 0.02, pz), uv_stone_b)
				if floors >= 2:
					_add_box(st, Vector3(wall_t, 0.20, 0.22), Vector3(px, plinth_h + floor_h + 0.06, pz), uv_stone_b)
				_add_box(st, Vector3(wall_t, 0.24, 0.26), Vector3(px, eave_y + 0.08, pz), uv_stone_b)

		# 2. Roof-profile-matched firewall & stone coping rising 0.16~0.20m above tiles (lifts with roof when split!)
		match roof_type:
			"gable_wide":
				var rise: float = roof_h + 0.20
				_add_gable_prism_x(fw_st, wall_t, par_d, eave_y - 0.04, rise, uv_stone_a, px)
				var sl_len: float = sqrt(par_hz * par_hz + rise * rise) + 0.08
				var sl_ang: float = atan2(rise, par_hz)
				for zs in [-1.0, 1.0]:
					_add_tilted_box(fw_st, Vector3(wall_t, 0.11, sl_len), Vector3(px, eave_y + rise * 0.5 + 0.02, zs * par_hz * 0.5), Vector3(zs * sl_ang, 0.0, 0.0), uv_stone_b)
				_add_box(fw_st, Vector3(wall_t, 0.15, 0.34), Vector3(px, eave_y + rise + 0.06, 0.0), uv_stone_b)
			"shed":
				var sh_h: float = roof_h * 0.72
				_add_box(fw_st, Vector3(wall_t, 0.26, par_d), Vector3(px, eave_y + 0.09, 0.0), uv_stone_a)
				_add_shed_wedge_z(fw_st, wall_t, par_d, eave_y + 0.18, sh_h + 0.04, uv_stone_a, px)
				var sl_len_s: float = sqrt(par_d * par_d + (sh_h + 0.04) * (sh_h + 0.04)) + 0.06
				var sl_ang_s: float = atan2(sh_h + 0.04, par_d)
				_add_tilted_box(fw_st, Vector3(wall_t, 0.11, sl_len_s), Vector3(px, eave_y + 0.22 + (sh_h + 0.04) * 0.5, 0.0), Vector3(sl_ang_s, 0.0, 0.0), uv_stone_b)
			"mansard":
				var man_h: float = roof_h * 0.86
				var cap_d: float = maxf(1.05, top_d - 1.36)
				var top_y_m: float = eave_y + man_h + 0.18
				_add_asym_frustum_box(fw_st, px - wall_t * 0.5, px + wall_t * 0.5, par_d, px - wall_t * 0.5, px + wall_t * 0.5, cap_d + 0.18, eave_y - 0.04, top_y_m, uv_stone_a, uv_stone_b)
				_add_box(fw_st, Vector3(wall_t, 0.10, cap_d + 0.28), Vector3(px, top_y_m + 0.05, 0.0), uv_stone_b)
				var slope_dz: float = maxf(0.18, (par_d - (cap_d + 0.18)) * 0.5)
				var slope_dy: float = maxf(0.20, top_y_m - (eave_y + 0.06))
				var ms_len: float = sqrt(slope_dz * slope_dz + slope_dy * slope_dy) + 0.06
				var ms_ang: float = atan2(slope_dy, slope_dz)
				for zs_m in [-1.0, 1.0]:
					var zm_c: float = zs_m * (cap_d * 0.5 + 0.09 + slope_dz * 0.5)
					_add_tilted_box(fw_st, Vector3(wall_t, 0.10, ms_len), Vector3(px, eave_y + 0.06 + slope_dy * 0.5, zm_c), Vector3(zs_m * ms_ang, 0.0, 0.0), uv_stone_b)
			"flat_parapet", "dome_kasbah":
				if roof_type == "flat_parapet" and ((side_s < 0.0 and merge_roof_left) or (side_s > 0.0 and merge_roof_right)):
					# Merged contiguous flat-parapet rooftops drop the dividing firewall above eave_y!
					continue
				var fp_h: float = (0.58 if roof_type == "dome_kasbah" else clampf(roof_h * 0.42, 0.52, 0.95)) + 0.18
				_add_box(fw_st, Vector3(wall_t, fp_h + 0.08, top_d + 0.16), Vector3(px, eave_y + fp_h * 0.5 - 0.04, 0.0), uv_stone_a)
				_add_box(fw_st, Vector3(wall_t, 0.10, top_d + 0.22), Vector3(px, eave_y + fp_h + 0.05, 0.0), uv_stone_b)
			"hip_pavilion":
				var n_segs: int = 5
				var seg_d: float = par_d / float(n_segs)
				for si in range(n_segs):
					var zm: float = -par_hz + (float(si) + 0.5) * seg_d
					var surf_y: float = compute_roof_surface_y(spec, px, zm)
					var seg_top: float = maxf(eave_y + 0.28, surf_y + 0.18)
					var seg_h: float = seg_top - (eave_y - 0.04)
					_add_box(fw_st, Vector3(wall_t, seg_h, seg_d + 0.02), Vector3(px, (eave_y - 0.04) + seg_h * 0.5, zm), uv_stone_a)
					_add_box(fw_st, Vector3(wall_t, 0.09, seg_d + 0.04), Vector3(px, seg_top + 0.045, zm), uv_stone_b)
			_:
				# gable / gambrel (ridge along Z): crisp valley parapet wall + raised stone kneelers + coping bar
				var surf_e: float = compute_roof_surface_y(spec, px, 0.0)
				var top_g: float = maxf(eave_y + 0.34, surf_e + 0.18)
				var h_g: float = top_g - (eave_y - 0.04)
				_add_box(fw_st, Vector3(wall_t, h_g, par_d), Vector3(px, (eave_y - 0.04) + h_g * 0.5, 0.0), uv_stone_a)
				_add_box(fw_st, Vector3(wall_t, 0.10, par_d + 0.08), Vector3(px, top_g + 0.05, 0.0), uv_stone_b)
				for kz in [-1.0, 1.0]:
					_add_box(fw_st, Vector3(wall_t, 0.14, 0.26), Vector3(px, top_g + 0.14, kz * (par_hz - 0.08)), uv_stone_b)


static func _add_bldg_collider(parent: Node3D, cname: String, size: Vector3, center: Vector3, layer_bits: int, bldg_id: String, face_tag: String, portal_to: String) -> StaticBody3D:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = cname
	sb.collision_layer = layer_bits
	sb.collision_mask = 0
	sb.position = center
	sb.set_meta("is_parametric_bldg", true)
	sb.set_meta("bldg_id", bldg_id)
	sb.set_meta("bldg_face", face_tag)
	var surf_k: String = "wall" if (layer_bits & 2) != 0 else (face_tag if not face_tag.is_empty() else "roof")
	sb.set_meta("surface_kind", surf_k)
	if not portal_to.is_empty():
		sb.set_meta("portal_to", portal_to)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(maxf(size.x, 0.08), maxf(size.y, 0.08), maxf(size.z, 0.08))
	cs.shape = box
	sb.add_child(cs)
	parent.add_child(sb)
	return sb


static func _add_box(st: SurfaceTool, size: Vector3, center: Vector3, uv: Vector2) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var x0: float = center.x - hx
	var x1: float = center.x + hx
	var y0: float = center.y - hy
	var y1: float = center.y + hy
	var z0: float = center.z - hz
	var z1: float = center.z + hz
	_emit_quad(st, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.UP, uv)
	_emit_quad(st, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3.DOWN, uv)
	_emit_quad(st, Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y0, z1), Vector3.BACK, uv)
	_emit_quad(st, Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3.FORWARD, uv)
	_emit_quad(st, Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3.RIGHT, uv)
	_emit_quad(st, Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x0, y0, z1), Vector3.LEFT, uv)


static func _add_tilted_box(st: SurfaceTool, size: Vector3, center: Vector3, rot_rad: Vector3, uv: Vector2) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var b: Basis = Basis.from_euler(rot_rad)

	var faces: Array = [
		[Vector3(0, 1, 0), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0, -1, 0), Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz)],
		[Vector3(0, 0, 1), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, -hy, hz)],
		[Vector3(0, 0, -1), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz), Vector3(-hx, -hy, -hz)],
		[Vector3(1, 0, 0), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(hx, -hy, -hz)],
		[Vector3(-1, 0, 0), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(-hx, hy, hz), Vector3(-hx, -hy, hz)]
	]

	for f in faces:
		var n: Vector3 = (b * (f[0] as Vector3)).normalized()
		var v0: Vector3 = center + b * (f[1] as Vector3)
		var v1: Vector3 = center + b * (f[2] as Vector3)
		var v2: Vector3 = center + b * (f[3] as Vector3)
		var v3: Vector3 = center + b * (f[4] as Vector3)
		_emit_quad(st, v0, v1, v2, v3, n, uv)


static func _add_gambrel_prism_z(st: SurfaceTool, hx_base: float, hx_knee: float, fd: float, y0: float, y_knee: float, y_peak: float, uv: Vector2, cx_off: float = 0.0) -> void:
	var hz: float = fd * 0.5
	var f0: Vector3 = Vector3(cx_off - hx_base, y0, hz)
	var f1: Vector3 = Vector3(cx_off - hx_knee, y_knee, hz)
	var f2: Vector3 = Vector3(cx_off, y_peak, hz)
	var f3: Vector3 = Vector3(cx_off + hx_knee, y_knee, hz)
	var f4: Vector3 = Vector3(cx_off + hx_base, y0, hz)

	var b0: Vector3 = Vector3(cx_off - hx_base, y0, -hz)
	var b1: Vector3 = Vector3(cx_off - hx_knee, y_knee, -hz)
	var b2: Vector3 = Vector3(cx_off, y_peak, -hz)
	var b3: Vector3 = Vector3(cx_off + hx_knee, y_knee, -hz)
	var b4: Vector3 = Vector3(cx_off + hx_base, y0, -hz)

	_emit_tri(st, f0, f1, f4, Vector3(0, 0, 1), uv)
	_emit_tri(st, f1, f3, f4, Vector3(0, 0, 1), uv)
	_emit_tri(st, f1, f2, f3, Vector3(0, 0, 1), uv)
	_emit_tri(st, b4, b1, b0, Vector3(0, 0, -1), uv)
	_emit_tri(st, b4, b3, b1, Vector3(0, 0, -1), uv)
	_emit_tri(st, b3, b2, b1, Vector3(0, 0, -1), uv)
	_emit_quad(st, b0, b1, f1, f0, Vector3(-(y_knee - y0), hx_base - hx_knee, 0).normalized(), uv)
	_emit_quad(st, b1, b2, f2, f1, Vector3(-(y_peak - y_knee), hx_knee, 0).normalized(), uv)
	_emit_quad(st, f3, f2, b2, b3, Vector3(y_peak - y_knee, hx_knee, 0).normalized(), uv)
	_emit_quad(st, f4, f3, b3, b4, Vector3(y_knee - y0, hx_base - hx_knee, 0).normalized(), uv)


static func _add_gable_prism_z(st: SurfaceTool, fw: float, fd: float, y0: float, rh: float, uv: Vector2, cx_off: float = 0.0) -> void:
	var hx: float = fw * 0.5
	var hz: float = fd * 0.5
	var f_bl: Vector3 = Vector3(cx_off - hx, y0, hz)
	var f_br: Vector3 = Vector3(cx_off + hx, y0, hz)
	var f_tp: Vector3 = Vector3(cx_off, y0 + rh, hz)
	var b_bl: Vector3 = Vector3(cx_off - hx, y0, -hz)
	var b_br: Vector3 = Vector3(cx_off + hx, y0, -hz)
	var b_tp: Vector3 = Vector3(cx_off, y0 + rh, -hz)
	_emit_tri(st, f_bl, f_tp, f_br, Vector3(0, 0, 1), uv)
	_emit_tri(st, b_br, b_tp, b_bl, Vector3(0, 0, -1), uv)
	_emit_quad(st, b_bl, b_tp, f_tp, f_bl, Vector3(-rh, hx, 0).normalized(), uv)
	_emit_quad(st, f_br, f_tp, b_tp, b_br, Vector3(rh, hx, 0).normalized(), uv)


static func _add_gable_prism_x(st: SurfaceTool, fw: float, fd: float, y0: float, rh: float, uv: Vector2, cx_off: float = 0.0) -> void:
	var hx: float = fw * 0.5
	var hz: float = fd * 0.5
	var r_bf: Vector3 = Vector3(cx_off + hx, y0, hz)
	var r_bb: Vector3 = Vector3(cx_off + hx, y0, -hz)
	var r_tp: Vector3 = Vector3(cx_off + hx, y0 + rh, 0.0)
	var l_bf: Vector3 = Vector3(cx_off - hx, y0, hz)
	var l_bb: Vector3 = Vector3(cx_off - hx, y0, -hz)
	var l_tp: Vector3 = Vector3(cx_off - hx, y0 + rh, 0.0)
	_emit_tri(st, r_bf, r_tp, r_bb, Vector3(1, 0, 0), uv)
	_emit_tri(st, l_bb, l_tp, l_bf, Vector3(-1, 0, 0), uv)
	_emit_quad(st, l_bf, l_tp, r_tp, r_bf, Vector3(0, hz, rh).normalized(), uv)
	_emit_quad(st, r_bb, r_tp, l_tp, l_bb, Vector3(0, hz, -rh).normalized(), uv)


static func _add_shed_wedge_z(st: SurfaceTool, fw: float, fd: float, y0: float, rh: float, uv: Vector2, cx_off: float = 0.0) -> void:
	var hx: float = fw * 0.5
	var hz: float = fd * 0.5
	var l_f: Vector3 = Vector3(cx_off - hx, y0, hz)
	var l_b: Vector3 = Vector3(cx_off - hx, y0, -hz)
	var l_bt: Vector3 = Vector3(cx_off - hx, y0 + rh, -hz)
	var r_f: Vector3 = Vector3(cx_off + hx, y0, hz)
	var r_b: Vector3 = Vector3(cx_off + hx, y0, -hz)
	var r_bt: Vector3 = Vector3(cx_off + hx, y0 + rh, -hz)
	_emit_tri(st, l_b, l_bt, l_f, Vector3(-1, 0, 0), uv)
	_emit_tri(st, r_f, r_bt, r_b, Vector3(1, 0, 0), uv)
	_emit_quad(st, r_b, r_bt, l_bt, l_b, Vector3(0, 0, -1), uv)
	_emit_quad(st, l_f, l_bt, r_bt, r_f, Vector3(0.0, fd, rh).normalized(), uv)


static func _emit_tri(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, n: Vector3, uv: Vector2) -> void:
	st.set_normal(n)
	st.set_uv(uv)
	st.add_vertex(v0)
	st.set_normal(n)
	st.set_uv(uv)
	st.add_vertex(v1)
	st.set_normal(n)
	st.set_uv(uv)
	st.add_vertex(v2)


static func _emit_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, n: Vector3, uv: Vector2) -> void:
	_emit_tri(st, v0, v1, v2, n, uv)
	_emit_tri(st, v0, v2, v3, n, uv)


static func _build_wing_attachment_mesh(
	st: SurfaceTool,
	wing_info: Dictionary,
	plinth_h: float,
	floor_h: float,
	wing_roof_h: float,
	style: String,
	uv_wall: Vector2,
	uv_trim: Vector2,
	uv_accent: Vector2,
	uv_roof: Vector2,
	uv_roof_alt: Vector2,
	uv_plinth_a: Vector2,
	uv_plinth_b: Vector2,
	uv_void: Vector2,
	skip_facade_windows: bool = false,
	st_roof_wing: SurfaceTool = null,
	uv_cap_collar: Vector2 = Vector2.ZERO,
	uv_cap_deck: Vector2 = Vector2.ZERO,
	uv_cap_joist: Vector2 = Vector2.ZERO
) -> void:
	var w_mode: String = String(wing_info.get("mode", "none"))
	var w_cx: float = float(wing_info["cx"])
	var w_cz: float = float(wing_info["cz"])
	var w_w: float = float(wing_info["width_m"])
	var w_d: float = float(wing_info["depth_m"])
	var w_fl: int = int(wing_info["floors"])
	var sink: float = 0.24
	var wr_st: SurfaceTool = st_roof_wing if st_roof_wing != null else st
	var split_wing_roof: bool = (wr_st != st)
	# Subordinate side L-wings step their roof eave 0.34m below the main block eave so the main roof overhang never collides head-on with the wing gable!
	var eff_fl_h: float = floor_h - (0.34 / float(maxi(1, w_fl))) if w_mode in ["left_l", "right_l"] else floor_h

	# 副翼石砌勒脚
	_add_box(st, Vector3(w_w + 0.18, plinth_h + sink, w_d + 0.18), Vector3(w_cx, (plinth_h - sink) * 0.5, w_cz), uv_plinth_a)
	_add_box(st, Vector3(w_w + 0.26, 0.08, w_d + 0.26), Vector3(w_cx, plinth_h - 0.03, w_cz), uv_plinth_b)

	var wy: float = plinth_h
	for _fi in range(w_fl):
		var cy: float = wy + eff_fl_h * 0.5
		var is_top_wf: bool = (_fi == w_fl - 1) and split_wing_roof
		var wf_body_h: float = maxf(eff_fl_h - DOLLHOUSE_COLLAR_H, 0.40) if is_top_wf else eff_fl_h
		_add_box(st, Vector3(w_w, wf_body_h, w_d), Vector3(w_cx, wy + wf_body_h * 0.5, w_cz), uv_wall)
		for sx in [-1.0, 1.0]:
			if (w_mode == "left_l" and sx > 0.0) or (w_mode == "right_l" and sx < 0.0):
				continue
			for sz in [-1.0, 1.0]:
				if w_mode == "rear_t" and sz > 0.0:
					continue
				_add_box(st, Vector3(0.20, eff_fl_h, 0.20), Vector3(w_cx + sx * (w_w * 0.5 - 0.025), cy, w_cz + sz * (w_d * 0.5 - 0.025)), uv_trim)
		if is_top_wf:
			_add_hollow_band_frame(st, w_cx - (w_w + 0.14) * 0.5, w_cx + (w_w + 0.14) * 0.5, w_d + 0.14, wy + eff_fl_h - 0.08, 0.16, 0.18, uv_trim, false, false, w_cz)
		else:
			_add_box(st, Vector3(w_w + 0.14, 0.16, w_d + 0.14), Vector3(w_cx, wy + eff_fl_h - 0.08, w_cz), uv_trim)
		if style == "timber":
			_add_box(st, Vector3(w_w + 0.08, 0.12, w_d + 0.08), Vector3(w_cx, wy + eff_fl_h * 0.42, w_cz), uv_trim)
		if not skip_facade_windows or w_mode == "rear_t":
			# 副翼外露立面格窗与花台 (rear_t 置于外露 -Z 后立面，避免埋入主楼背墙!)
			var win_dir_z: float = -1.0 if w_mode == "rear_t" else 1.0
			var face_z_w: float = w_cz + win_dir_z * (w_d * 0.5 + 0.04)
			var win_w: float = clampf(w_w * 0.44, 0.78, 1.32)
			var win_h: float = clampf(eff_fl_h * 0.42, 0.96, 1.38)
			_add_box(st, Vector3(win_w + 0.18, win_h + 0.16, 0.10), Vector3(w_cx, cy + 0.10, face_z_w), uv_trim)
			_add_box(st, Vector3(win_w, win_h, 0.12), Vector3(w_cx, cy + 0.10, face_z_w + win_dir_z * 0.01), uv_void)
			_add_box(st, Vector3(win_w + 0.24, 0.12, 0.22), Vector3(w_cx, cy + 0.10 - win_h * 0.5 - 0.06, face_z_w + win_dir_z * 0.06), uv_accent)
		wy += eff_fl_h

	if split_wing_roof:
		_build_dollhouse_section_cap(
			st, w_w, w_d, wy, DOLLHOUSE_COLLAR_H, DOLLHOUSE_COLLAR_W,
			uv_cap_collar if uv_cap_collar != Vector2.ZERO else uv_trim,
			uv_cap_deck if uv_cap_deck != Vector2.ZERO else uv_accent,
			uv_cap_joist if uv_cap_joist != Vector2.ZERO else uv_trim,
			w_cx, w_cz
		)

	# 副翼实体厚度双坡交汇山墙屋顶 (告别 0 厚度纸片顶，闭合实体山墙芯 + 倾斜厚石板坡面 + 外露封檐条)
	var rh: float = clampf(wing_roof_h, 0.85, 2.2)
	var prism_h: float = maxf(rh - 0.04, 0.40)
	var phx: float = w_w * 0.5
	var phz: float = (w_d + 0.06) * 0.5
	var off: Vector3 = Vector3(w_cx, 0.0, w_cz)
	var f_bl: Vector3 = off + Vector3(-phx, wy, phz)
	var f_br: Vector3 = off + Vector3(phx, wy, phz)
	var f_tp: Vector3 = off + Vector3(0.0, wy + prism_h, phz)
	var b_bl: Vector3 = off + Vector3(-phx, wy, -phz)
	var b_br: Vector3 = off + Vector3(phx, wy, -phz)
	var b_tp: Vector3 = off + Vector3(0.0, wy + prism_h, -phz)
	_emit_tri(wr_st, f_bl, f_tp, f_br, Vector3(0, 0, 1), uv_wall)
	_emit_tri(wr_st, b_br, b_tp, b_bl, Vector3(0, 0, -1), uv_wall)
	_emit_quad(wr_st, b_bl, b_tp, f_tp, f_bl, Vector3(-prism_h, phx, 0).normalized(), uv_wall)
	_emit_quad(wr_st, f_br, f_tp, b_tp, b_br, Vector3(prism_h, phx, 0).normalized(), uv_wall)

	var span_half: float = w_w * 0.5 + 0.24
	var slope_len: float = sqrt(span_half * span_half + rh * rh) + 0.10
	var ang: float = atan2(rh, span_half)
	var rd: float = w_d + 0.48
	var hz: float = rd * 0.5
	for side_i in [-1, 1]:
		var s: float = float(side_i)
		var is_inner_x: bool = (w_mode == "left_l" and side_i == 1) or (w_mode == "right_l" and side_i == -1)
		var trim_in: float = 0.44 if is_inner_x else 0.0
		var eff_len: float = maxf(0.45, slope_len - trim_in)
		var shift_along: float = trim_in * 0.5
		var slab_cx: float = w_cx + s * (span_half * 0.5 - cos(ang) * shift_along)
		var slab_cy: float = wy + rh * 0.5 + 0.07 + sin(ang) * shift_along
		_add_tilted_box(
			wr_st,
			Vector3(eff_len, 0.14, rd),
			Vector3(slab_cx, slab_cy, w_cz),
			Vector3(0.0, 0.0, -s * ang),
			uv_roof
		)
		var gable_signs: Array = [-1.0] if w_mode == "rear_t" else ([1.0] if is_inner_x else [-1.0, 1.0])
		for fz_v in gable_signs:
			var fz_s: float = float(fz_v)
			_add_tilted_box(
				wr_st,
				Vector3(eff_len + 0.04, 0.17, 0.12),
				Vector3(slab_cx, slab_cy, w_cz + fz_s * (hz + 0.02)),
				Vector3(0.0, 0.0, -s * ang),
				uv_trim
			)
	_add_box(wr_st, Vector3(0.24, 0.20, rd + 0.10), Vector3(w_cx, wy + rh + 0.11, w_cz), uv_roof_alt)
	var fascia_z: float = (w_cz - hz - 0.01) if w_mode == "rear_t" else (w_cz + hz + 0.01)
	var f_trim_l: float = 0.38 if w_mode == "right_l" else 0.0
	var f_trim_r: float = 0.38 if w_mode == "left_l" else 0.0
	var f_w: float = span_half * 2.0 + 0.06 - f_trim_l - f_trim_r
	var f_cx: float = w_cx + (f_trim_l - f_trim_r) * 0.5
	_add_box(wr_st, Vector3(f_w, 0.11, 0.12), Vector3(f_cx, wy + 0.03, fascia_z), uv_trim)


static func _build_exterior_stair_mesh(
	st: SurfaceTool,
	root: Node3D,
	bldg_id: String,
	width_x: float,
	depth_z: float,
	on_left: bool,
	target_y: float,
	uv_trim: Vector2,
	uv_accent: Vector2,
	uv_plinth_a: Vector2,
	uv_plinth_b: Vector2,
	stair_w: float
) -> void:
	var side_s: float = -1.0 if on_left else 1.0
	var st_cx: float = side_s * (width_x * 0.5 + stair_w * 0.5 + 0.04)
	var land_d: float = 1.24
	var land_cz: float = -depth_z * 0.5 + land_d * 0.5 + 0.18
	# Keep adjacent 0.5 m navigation samples below the standard 0.72 m climb.
	var run_z_start: float = land_cz + land_d * 0.5 + maxf(2.35, target_y / 1.22)
	var run_z_end: float = land_cz + land_d * 0.5
	var total_run: float = maxf(run_z_start - run_z_end, 1.35)
	var n_steps: int = clampi(int(ceilf(target_y / 0.28)), 6, 24)
	var step_rise: float = target_y / float(n_steps)
	var tread_d: float = total_run / float(n_steps)

	# 二层/露台木挑台与立柱护栏 + 可行走 Layer 4 平台碰撞盒
	_add_box(st, Vector3(stair_w + 0.10, 0.16, land_d), Vector3(st_cx, target_y - 0.08, land_cz), uv_accent)
	var post_h: float = maxf(target_y - 0.14, 0.20)
	_add_box(st, Vector3(0.14, post_h, 0.14), Vector3(st_cx + side_s * (stair_w * 0.5 - 0.08), post_h * 0.5, land_cz - land_d * 0.5 + 0.10), uv_trim)
	_add_box(st, Vector3(0.14, post_h, 0.14), Vector3(st_cx + side_s * (stair_w * 0.5 - 0.08), post_h * 0.5, land_cz + land_d * 0.5 - 0.10), uv_trim)
	_add_box(st, Vector3(0.10, 0.82, 0.10), Vector3(st_cx + side_s * (stair_w * 0.5 - 0.08), target_y + 0.41, land_cz - land_d * 0.5 + 0.10), uv_trim)
	_add_box(st, Vector3(stair_w, 0.10, 0.10), Vector3(st_cx, target_y + 0.78, land_cz - land_d * 0.5 + 0.10), uv_trim)
	_add_box(st, Vector3(0.10, 0.10, land_d), Vector3(st_cx + side_s * (stair_w * 0.5 - 0.08), target_y + 0.78, land_cz), uv_trim)
	if root != null:
		_add_bldg_collider(root, "ExtStairLanding", Vector3(stair_w, 0.24, land_d), Vector3(st_cx, target_y - 0.12, land_cz), 4, bldg_id, "roof", "")

	# 踏面中点对齐行走斜面，减少脚底穿入台阶的深度。
	for si in range(n_steps):
		var sy_top: float = (float(si) + 0.5) * step_rise
		var sz_c: float = run_z_start - (float(si) + 0.5) * tread_d
		if si < 2:
			var step_w: float = (stair_w + 0.016) if si == 0 else stair_w
			_add_box(st, Vector3(step_w, sy_top, tread_d + 0.04), Vector3(st_cx, sy_top * 0.5, sz_c), uv_plinth_a if si == 0 else uv_plinth_b)
		else:
			_add_box(st, Vector3(stair_w, 0.12, tread_d + 0.05), Vector3(st_cx, sy_top - 0.06, sz_c), uv_accent)
			_add_box(st, Vector3(0.14, sy_top - 0.10, 0.16), Vector3(st_cx + side_s * (stair_w * 0.5 - 0.10), (sy_top - 0.10) * 0.5, sz_c), uv_trim)

	# One walkable sloped top matches both the nav probe and live physics.
	# Place the top face, not the box centre, at the tread envelope.
	var rail_len: float = sqrt(total_run * total_run + target_y * target_y)
	var rail_pitch: float = atan2(target_y, total_run)
	if root != null:
		var slope: Basis = Basis(Vector3.RIGHT, rail_pitch)
		var midpoint: Vector3 = Vector3(st_cx, target_y * 0.5, (run_z_start + run_z_end) * 0.5)
		var ramp: StaticBody3D = _add_bldg_collider(root, "ExtStairRamp", Vector3(stair_w, 0.12, rail_len + 0.012),
				midpoint - slope.y * 0.06, 4, bldg_id, "stair", "")
		ramp.basis = slope
	var rail_rx: float = st_cx + side_s * (stair_w * 0.5 - 0.08)
	_add_box(st, Vector3(0.12, 0.86, 0.12), Vector3(rail_rx, step_rise + 0.43, run_z_start - tread_d * 0.35), uv_trim)
	_add_tilted_box(
		st,
		Vector3(0.09, 0.10, rail_len),
		Vector3(rail_rx, target_y * 0.5 + 0.76, (run_z_start + run_z_end) * 0.5),
		Vector3(rail_pitch, 0.0, 0.0),
		uv_trim
	)


static func _fit_sign_art_size(tex: Texture2D, max_w: float, max_h: float) -> Vector2:
	if tex == null:
		return Vector2(minf(max_w, max_h), minf(max_w, max_h))
	var ts: Vector2 = tex.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return Vector2(minf(max_w, max_h), minf(max_w, max_h))
	var aspect: float = ts.x / ts.y
	var w: float = max_w
	var h: float = w / aspect
	if h > max_h:
		h = max_h
		w = h * aspect
	return Vector2(maxf(0.12, w), maxf(0.12, h))


static func _make_venue_sign_art_quad(
	node_name: String,
	tex: Texture2D,
	max_w: float,
	max_h: float,
	pos: Vector3,
	rot_deg: Vector3
) -> MeshInstance3D:
	var quad := MeshInstance3D.new()
	quad.name = node_name
	var qm := QuadMesh.new()
	qm.size = _fit_sign_art_size(tex, max_w, max_h)
	quad.mesh = qm
	quad.position = pos
	quad.rotation_degrees = rot_deg
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = Color("#FAF6EC")
	mat.roughness = 0.88
	mat.metallic = 0.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	quad.material_override = mat
	return quad


static func _build_venue_manager_lamp(
	lamp_pos: Vector3,
	pal_mat: Material,
	uv_iron: Vector2,
	uv_brass: Vector2,
	ghost_mode: bool
) -> Node3D:
	var lamp := Node3D.new()
	lamp.name = VENUE_LAMP_NODE_NAME
	lamp.position = lamp_pos
	lamp.set_meta("venue_lamp_lit", false)

	# Hollow-rimmed wrought-iron / dark-wood wall lantern hood + brass cap & mounting arm
	var st_l := SurfaceTool.new()
	st_l.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Wall/bracket backplate & short curved neck
	_add_box(st_l, Vector3(0.12, 0.14, 0.05), Vector3(0.0, 0.12, -0.16), uv_iron)
	_add_box(st_l, Vector3(0.05, 0.05, 0.20), Vector3(0.0, 0.14, -0.07), uv_iron)
	# Top finial & stepped flared hood with bottom hollow rim around the glass bulb
	_add_box(st_l, Vector3(0.06, 0.07, 0.06), Vector3(0.0, 0.17, 0.0), uv_brass)
	_add_box(st_l, Vector3(0.18, 0.05, 0.18), Vector3(0.0, 0.12, 0.0), uv_iron)
	_add_box(st_l, Vector3(0.26, 0.05, 0.26), Vector3(0.0, 0.08, 0.0), uv_iron)
	# 4 corner cage ribs cradling the amber glass bulb
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(st_l, Vector3(0.025, 0.16, 0.025), Vector3(sx * 0.085, -0.02, sz * 0.085), uv_iron)
	# Bottom brass base ring
	_add_box(st_l, Vector3(0.17, 0.035, 0.17), Vector3(0.0, -0.11, 0.0), uv_brass)
	st_l.index()
	var housing := MeshInstance3D.new()
	housing.name = "LampHousing"
	housing.mesh = st_l.commit()
	housing.material_override = pal_mat
	if ghost_mode:
		housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp.add_child(housing)

	# Warm amber glass bulb mesh with dedicated StandardMaterial3D (zero pure black!)
	var bulb := MeshInstance3D.new()
	bulb.name = "LampBulb"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.13, 0.15, 0.13)
	bulb.mesh = bm
	bulb.position = Vector3(0.0, -0.02, 0.0)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color("#D6CBB8")
	bmat.roughness = 0.72
	bmat.metallic = 0.0
	bmat.emission_enabled = false
	bmat.emission = Color("#FFB85C")
	bmat.emission_energy_multiplier = 0.0
	bulb.material_override = bmat
	lamp.add_child(bulb)

	# Soft warm point light (shadow_enabled = false; starts completely off until set_venue_lamp_lit(true))
	var omni := OmniLight3D.new()
	omni.name = "LampOmni"
	omni.position = Vector3(0.0, -0.05, 0.06)
	omni.light_color = Color("#FFB85C")
	omni.light_energy = 0.0
	omni.omni_range = 2.6
	omni.omni_attenuation = 1.6
	omni.shadow_enabled = false
	omni.visible = false
	lamp.add_child(omni)

	return lamp


static func _build_venue_sign_group(
	mount: String,
	width_x: float,
	depth_z: float,
	plinth_h: float,
	floor_h: float,
	connect_right: bool,
	catalog: ValleyCatalog,
	pal_mat: Material,
	uv_trim: Vector2,
	uv_accent: Vector2,
	uv_brass: Vector2,
	venue_tex: Texture2D,
	ghost_mode: bool
) -> Node3D:
	var grp := Node3D.new()
	grp.name = VENUE_SIGN_GROUP_NAME
	grp.set_meta("venue_sign_mount", mount)

	var uv_cream: Vector2 = catalog.get_ramp_uv("wall_cream")
	var uv_iron: Vector2 = catalog.get_ramp_uv("stone_slate", 4)
	var st_s := SurfaceTool.new()
	st_s.begin(Mesh.PRIMITIVE_TRIANGLES)

	var fz: float = depth_z * 0.5
	var lamp_pos := Vector3.ZERO

	if mount == "wall":
		# Centered lintel signboard directly above the south front door (clear of doorway & 2F jetty)
		var y_c: float = clampf(plinth_h + floor_h - 0.48, plinth_h + 2.28, plinth_h + 3.22)
		var z_c: float = fz + 0.14
		var bw: float = clampf(width_x * 0.28, 1.12, 1.46)
		var bh: float = 0.58
		# Twin mounting standoffs into facade wall
		for sx in [-1.0, 1.0]:
			_add_box(st_s, Vector3(0.08, 0.10, 0.16), Vector3(sx * (bw * 0.36), y_c, z_c - 0.08), uv_iron)
		# Dark-wood recessed frame (4 perimeter rails + top/bottom cornice moulding + brass rivets)
		_add_box(st_s, Vector3(bw + 0.10, 0.08, 0.12), Vector3(0.0, y_c + bh * 0.5 + 0.02, z_c), uv_trim)
		_add_box(st_s, Vector3(bw + 0.10, 0.08, 0.12), Vector3(0.0, y_c - bh * 0.5 - 0.02, z_c), uv_trim)
		for sx2 in [-1.0, 1.0]:
			_add_box(st_s, Vector3(0.08, bh, 0.10), Vector3(sx2 * (bw * 0.5 + 0.01), y_c, z_c), uv_trim)
			_add_box(st_s, Vector3(0.05, 0.05, 0.13), Vector3(sx2 * (bw * 0.5 - 0.02), y_c + bh * 0.5 + 0.02, z_c + 0.01), uv_brass)
			_add_box(st_s, Vector3(0.05, 0.05, 0.13), Vector3(sx2 * (bw * 0.5 - 0.02), y_c - bh * 0.5 - 0.02, z_c + 0.01), uv_brass)
		# Warm cream recessed signboard panel
		_add_box(st_s, Vector3(bw - 0.06, bh - 0.06, 0.05), Vector3(0.0, y_c, z_c - 0.01), uv_cream)
		if venue_tex != null:
			grp.add_child(_make_venue_sign_art_quad(
				"VenueSignArtFront",
				venue_tex,
				bw - 0.16,
				bh - 0.10,
				Vector3(0.0, y_c, z_c + 0.024),
				Vector3.ZERO
			))
		lamp_pos = Vector3(0.0, y_c + bh * 0.5 + 0.24, z_c + 0.18)

	elif mount == "side":
		# Front-right eave-column cantilevered iron bracket + hanging double-sided square signboard
		var y_arm: float = clampf(plinth_h + floor_h - 0.62, plinth_h + 2.25, plinth_h + 3.06)
		var board_s: float = 0.62
		var y_board: float = y_arm - 0.14 - board_s * 0.5
		if not connect_right:
			var x_wall: float = width_x * 0.5
			var z_arm: float = fz + 0.06
			var arm_len: float = 0.84
			var x_board: float = x_wall + 0.44
			# Wall mounting plate + cantilever bar + diagonal scroll brace + finial tip
			_add_box(st_s, Vector3(0.08, 0.58, 0.14), Vector3(x_wall + 0.02, y_arm - 0.14, z_arm), uv_iron)
			_add_box(st_s, Vector3(arm_len, 0.07, 0.07), Vector3(x_wall + arm_len * 0.5, y_arm, z_arm), uv_iron)
			_add_tilted_box(st_s, Vector3(0.46, 0.05, 0.05), Vector3(x_wall + 0.20, y_arm - 0.16, z_arm), Vector3(0.0, 0.0, 0.72), uv_iron)
			_add_box(st_s, Vector3(0.09, 0.09, 0.09), Vector3(x_wall + arm_len + 0.02, y_arm, z_arm), uv_brass)
			# Twin hanging loops
			for ox in [-0.20, 0.20]:
				_add_box(st_s, Vector3(0.04, 0.14, 0.04), Vector3(x_board + ox, y_arm - 0.07, z_arm), uv_iron)
			# Framed double-sided square board (facing +Z and -Z)
			_add_box(st_s, Vector3(board_s + 0.08, 0.07, 0.10), Vector3(x_board, y_board + board_s * 0.5, z_arm), uv_trim)
			_add_box(st_s, Vector3(board_s + 0.08, 0.07, 0.10), Vector3(x_board, y_board - board_s * 0.5, z_arm), uv_trim)
			for sx_b in [-1.0, 1.0]:
				_add_box(st_s, Vector3(0.07, board_s, 0.10), Vector3(x_board + sx_b * (board_s * 0.5), y_board, z_arm), uv_trim)
			_add_box(st_s, Vector3(board_s - 0.06, board_s - 0.06, 0.05), Vector3(x_board, y_board, z_arm), uv_cream)
			if venue_tex != null:
				grp.add_child(_make_venue_sign_art_quad(
					"VenueSignArtFront",
					venue_tex,
					board_s - 0.10,
					board_s - 0.10,
					Vector3(x_board, y_board, z_arm + 0.032),
					Vector3.ZERO
				))
				grp.add_child(_make_venue_sign_art_quad(
					"VenueSignArtBack",
					venue_tex,
					board_s - 0.10,
					board_s - 0.10,
					Vector3(x_board, y_board, z_arm - 0.032),
					Vector3(0.0, 180.0, 0.0)
				))
			lamp_pos = Vector3(x_board, y_arm + 0.10, z_arm + 0.16)
		else:
			# Rowhouse-safe forward (+Z) cantilevered bracket strictly within +/- width_x * 0.5!
			var x_pier: float = clampf(width_x * 0.5 - 0.44, 1.24, maxf(1.24, width_x * 0.5 - 0.40))
			var arm_len_z: float = 0.80
			var z_board: float = fz + 0.44
			_add_box(st_s, Vector3(0.14, 0.58, 0.08), Vector3(x_pier, y_arm - 0.14, fz + 0.02), uv_iron)
			_add_box(st_s, Vector3(0.07, 0.07, arm_len_z), Vector3(x_pier, y_arm, fz + arm_len_z * 0.5), uv_iron)
			_add_tilted_box(st_s, Vector3(0.05, 0.05, 0.46), Vector3(x_pier, y_arm - 0.16, fz + 0.20), Vector3(-0.72, 0.0, 0.0), uv_iron)
			_add_box(st_s, Vector3(0.09, 0.09, 0.09), Vector3(x_pier, y_arm, fz + arm_len_z + 0.02), uv_brass)
			for oz in [-0.20, 0.20]:
				_add_box(st_s, Vector3(0.04, 0.14, 0.04), Vector3(x_pier, y_arm - 0.07, z_board + oz), uv_iron)
			_add_box(st_s, Vector3(0.10, 0.07, board_s + 0.08), Vector3(x_pier, y_board + board_s * 0.5, z_board), uv_trim)
			_add_box(st_s, Vector3(0.10, 0.07, board_s + 0.08), Vector3(x_pier, y_board - board_s * 0.5, z_board), uv_trim)
			for sz_b in [-1.0, 1.0]:
				_add_box(st_s, Vector3(0.10, board_s, 0.07), Vector3(x_pier, y_board, z_board + sz_b * (board_s * 0.5)), uv_trim)
			_add_box(st_s, Vector3(0.05, board_s - 0.06, board_s - 0.06), Vector3(x_pier, y_board, z_board), uv_cream)
			if venue_tex != null:
				grp.add_child(_make_venue_sign_art_quad(
					"VenueSignArtFront",
					venue_tex,
					board_s - 0.10,
					board_s - 0.10,
					Vector3(x_pier + 0.032, y_board, z_board),
					Vector3(0.0, 90.0, 0.0)
				))
				grp.add_child(_make_venue_sign_art_quad(
					"VenueSignArtBack",
					venue_tex,
					board_s - 0.10,
					board_s - 0.10,
					Vector3(x_pier - 0.032, y_board, z_board),
					Vector3(0.0, -90.0, 0.0)
				))
			lamp_pos = Vector3(x_pier, y_arm + 0.10, fz + arm_len_z + 0.10)

	else:
		# "stand": Grounded wooden A-frame sidewalk signboard clear of the central doorway steps (min_y >= 0.0)
		var stand_x: float = clampf(maxf(1.48, width_x * 0.35), 1.38, maxf(1.38, width_x * 0.5 - 0.24))
		var stand_z: float = fz + 0.88
		var stand_pivot := Node3D.new()
		stand_pivot.name = "VenueStandPivot"
		stand_pivot.position = Vector3(stand_x, 0.0, stand_z)
		stand_pivot.rotation_degrees.y = -12.0
		grp.add_child(stand_pivot)

		var st_a := SurfaceTool.new()
		st_a.begin(Mesh.PRIMITIVE_TRIANGLES)
		# Grounded flat timber foot pads (min_y == 0.0 strictly!)
		for sx_f in [-0.30, 0.30]:
			_add_box(st_a, Vector3(0.11, 0.06, 0.14), Vector3(sx_f, 0.03, 0.22), uv_trim)
			_add_box(st_a, Vector3(0.11, 0.06, 0.14), Vector3(sx_f, 0.03, -0.22), uv_trim)
			# Splayed A-frame front & rear timber legs meeting at top apex (y = 1.16)
			_add_tilted_box(st_a, Vector3(0.075, 1.12, 0.075), Vector3(sx_f, 0.60, 0.11), Vector3(-0.19, 0.0, 0.0), uv_trim)
			_add_tilted_box(st_a, Vector3(0.075, 1.12, 0.075), Vector3(sx_f, 0.60, -0.11), Vector3(0.19, 0.0, 0.0), uv_accent)
		# Top ridge bar + brass hinge caps + lower spreader brace
		_add_box(st_a, Vector3(0.74, 0.08, 0.10), Vector3(0.0, 1.14, 0.0), uv_trim)
		_add_box(st_a, Vector3(0.64, 0.05, 0.06), Vector3(0.0, 0.26, 0.0), uv_accent)
		# Slanted front wooden chalkboard/art board + cream inner face
		var board_tilt_rad := -0.19
		var board_c := Vector3(0.0, 0.68, 0.11)
		_add_tilted_box(st_a, Vector3(0.64, 0.64, 0.055), board_c, Vector3(board_tilt_rad, 0.0, 0.0), uv_accent)
		_add_tilted_box(st_a, Vector3(0.56, 0.56, 0.03), board_c + Vector3(0.0, 0.005, 0.022), Vector3(board_tilt_rad, 0.0, 0.0), uv_cream)
		# Slender top brass-tipped post supporting the warm manager presence lamp
		_add_box(st_a, Vector3(0.06, 0.28, 0.06), Vector3(0.0, 1.28, -0.02), uv_iron)
		_add_box(st_a, Vector3(0.08, 0.06, 0.08), Vector3(0.0, 1.42, -0.02), uv_brass)
		st_a.index()
		var stand_mi := MeshInstance3D.new()
		stand_mi.name = "VenueSignFrame"
		stand_mi.mesh = st_a.commit()
		stand_mi.material_override = pal_mat
		if ghost_mode:
			stand_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stand_pivot.add_child(stand_mi)
		if venue_tex != null:
			var tilt_b := Basis.from_euler(Vector3(board_tilt_rad, 0.0, 0.0))
			stand_pivot.add_child(_make_venue_sign_art_quad(
				"VenueSignArtFront",
				venue_tex,
				0.50,
				0.50,
				board_c + tilt_b * Vector3(0.0, 0.0, 0.044),
				Vector3(rad_to_deg(board_tilt_rad), 0.0, 0.0)
			))
		var stand_lamp := _build_venue_manager_lamp(Vector3(0.0, 1.28, 0.14), pal_mat, uv_iron, uv_brass, ghost_mode)
		stand_pivot.add_child(stand_lamp)
		return grp

	st_s.index()
	var frame_mi := MeshInstance3D.new()
	frame_mi.name = "VenueSignFrame"
	frame_mi.mesh = st_s.commit()
	frame_mi.material_override = pal_mat
	if ghost_mode:
		frame_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grp.add_child(frame_mi)
	grp.add_child(_build_venue_manager_lamp(lamp_pos, pal_mat, uv_iron, uv_brass, ghost_mode))
	return grp


static func set_venue_lamp_lit(building_root: Node3D, lit: bool, day_damp: float = 1.0) -> void:
	if building_root == null:
		return
	var lamp: Node3D = building_root.get_node_or_null(VENUE_SIGN_GROUP_NAME + "/" + VENUE_LAMP_NODE_NAME) as Node3D
	if lamp == null:
		lamp = building_root.find_child(VENUE_LAMP_NODE_NAME, true, false) as Node3D
	if lamp == null:
		return
	lamp.set_meta("venue_lamp_lit", lit)
	var omni: OmniLight3D = lamp.get_node_or_null("LampOmni") as OmniLight3D
	if omni != null:
		omni.shadow_enabled = false
		if lit:
			omni.light_color = Color("#FFB85C")
			omni.omni_range = 2.6
			omni.light_energy = 0.75 * clampf(day_damp, 0.25, 1.0)
			omni.visible = true
		else:
			omni.light_energy = 0.0
			omni.visible = false
	var bulb: MeshInstance3D = lamp.get_node_or_null("LampBulb") as MeshInstance3D
	if bulb != null:
		var mat: StandardMaterial3D = bulb.material_override as StandardMaterial3D
		if mat == null:
			mat = StandardMaterial3D.new()
			bulb.material_override = mat
		if lit:
			mat.albedo_color = Color("#FFE3A3")
			mat.roughness = 0.45
			mat.emission_enabled = true
			mat.emission = Color("#FFB85C")
			mat.emission_energy_multiplier = 1.65 * clampf(day_damp, 0.35, 1.0)
		else:
			mat.albedo_color = Color("#D6CBB8")
			mat.roughness = 0.72
			mat.emission_enabled = false
			mat.emission_energy_multiplier = 0.0
