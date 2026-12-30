extends RefCounted
class_name UgcProceduralAssetBuilder
## Mai Valley v3 (r14) · SUMMERHOUSE 式零 Blender 运行时程序化 3D 像素资产合成引擎
## 核心定位:
##   1. 彻底解除 UGC 新资产对 Blender / 外部 DCC 的依赖：直接以纯 JSON 蓝图 (archetype 参数或 primitives 几何原语)
##      在 Godot 4.3 运行时 < 1.5ms 动态合成 39×5 单点色板 UV 锁定的 3D 像素网格、精确 AABB、语义碰撞盒、灯光与二头身交互锚点!
##   2. SUMMERHOUSE 式无损细分拉伸与种子重混:
##      - 按 [X] 切换 ugc_seed：实时重洗书架藏书/博古瓷瓶、市集摊车鲜花欧包陶罐、橱窗陈列、花廊紫藤垂串与靠垫组合；
##      - 按 [; / '] 伸缩 width_m：按物理步长动态增减窗格列数、遮阳篷条纹肋数、阳台栏杆柱、花廊椽木以及长椅二头身 seat 坐席锚点数量 (绝不拉扁像素木柱比例!)。


static func _decl_v2(): return load("res://scripts/ugc_declarative_v2.gd")
const MAX_PRIMITIVES_PER_BLUEPRINT: int = 384
const MAX_PACKAGE_CACHE_ENTRIES: int = 512

const BUILTIN_ARCHETYPES: PackedStringArray = [
	"ugc_bookshelf",
	"ugc_market_stall",
	"ugc_shopfront_bay",
	"ugc_balcony_railing",
	"ugc_cushioned_bench",
	"ugc_planter_trellis",
	"ugc_pergola_walk",
	"ugc_long_table",
	"ugc_arch_double_doors",
	"ugc_tactical_crate_stack",
	"ugc_bombsite_pad_marker",
	"ugc_sandbag_barricade",
	"ugc_shipping_container",
	"ugc_compound_wall_segment",
	"ugc_desert_palm_tree",
	"ugc_desert_barrel_cluster",
	"ugc_interior_partition",
	"ugc_indoor_daylight_window",
	"ugc_diy_workbench",
]

static var _pkg_cache: Dictionary = {}
static var _pkg_cache_order: Array[String] = []
static var cache_hits: int = 0
static var cache_misses: int = 0


static func clear_package_cache() -> void:
	_pkg_cache.clear()
	_pkg_cache_order.clear()
	cache_hits = 0
	cache_misses = 0


static func evict_block(bid: String) -> void:
	if bid.is_empty() or _pkg_cache.is_empty():
		return
	var prefix := bid + "|"
	var to_del: Array[String] = []
	for k in _pkg_cache.keys():
		if String(k).begins_with(prefix):
			to_del.append(String(k))
	for dk in to_del:
		_pkg_cache.erase(dk)
		_pkg_cache_order.erase(dk)


static func _clone_pkg_wrapper(pkg: Dictionary) -> Dictionary:
	return {
		"mesh": pkg.get("mesh", null),
		"aabb": (pkg.get("aabb", {}) as Dictionary).duplicate(true),
		"sockets": (pkg.get("sockets", []) as Array).duplicate(true),
		"lights": (pkg.get("lights", []) as Array).duplicate(true),
		"used_ramps": (pkg.get("used_ramps", []) as Array).duplicate(true),
		"collider_boxes": (pkg.get("collider_boxes", []) as Array).duplicate(true),
		"surface_planes": (pkg.get("surface_planes", []) as Array).duplicate(true),
		"effective_params": (pkg.get("effective_params", {}) as Dictionary).duplicate(true),
	}


static func _compute_bp_content_hash(b_meta: Dictionary) -> String:
	var explicit_h := String(b_meta.get("bp_hash", "")).strip_edges()
	if not explicit_h.is_empty():
		return explicit_h.substr(0, 16)
	var fp_payload := [
		String(b_meta.get("archetype", "ugc_primitive_assembly")),
		String(b_meta.get("mount", "ground")),
		String(b_meta.get("glass_mode", "warm")),
		bool(b_meta.get("is_surface_host", false)),
		bool(b_meta.get("pixel_guard", true)),
		b_meta.get("params", {}),
		b_meta.get("primitives", []),
		b_meta.get("declarative_sockets", b_meta.get("sockets", [])),
		b_meta.get("declarative_lights", b_meta.get("lights", [])),
		b_meta.get("declarative_surface_planes", b_meta.get("surface_planes", [])),
		b_meta.get("collider_boxes", []),
	]
	return JSON.stringify(fp_payload, "", true, true).sha256_text().substr(0, 16)


static func get_cache_stats() -> Dictionary:
	return {
		"cached_packages": _pkg_cache.size(),
		"cache_hits": cache_hits,
		"cache_misses": cache_misses
	}


static func _safe_float(v: Variant, def_v: float, min_v: float = -24.0, max_v: float = 24.0) -> float:
	if not (v is float or v is int):
		return def_v
	var fv: float = float(v)
	if is_nan(fv) or is_inf(fv):
		return def_v
	return clampf(fv, min_v, max_v)


static func _safe_vec3(arr_v: Variant, def_v: Vector3, min_c: float = -24.0, max_c: float = 24.0) -> Vector3:
	if arr_v is Array and (arr_v as Array).size() >= 3:
		var a: Array = arr_v
		return Vector3(
			_safe_float(a[0], def_v.x, min_c, max_c),
			_safe_float(a[1], def_v.y, min_c, max_c),
			_safe_float(a[2], def_v.z, min_c, max_c)
		)
	return def_v


class BuildCtx extends RefCounted:
	var catalog: ValleyCatalog
	var sts: Dictionary = {}
	var counts: Dictionary = {"palette": 0, "glass": 0, "foliage": 0}
	var min_v: Vector3 = Vector3(9999.0, 9999.0, 9999.0)
	var max_v: Vector3 = Vector3(-9999.0, -9999.0, -9999.0)
	var used_ramps: Array[String] = []
	var collider_boxes: Array[Dictionary] = []
	var surface_planes: Array = []

	func add_collider_box(sz: Vector3, ctr: Vector3, rot_d: Vector3 = Vector3.ZERO, layers: int = 1) -> void:
		collider_boxes.append({"size": sz, "center": ctr, "rot_deg": rot_d, "layers": layers})

	func add_surface_plane(plane_id: String, y_val: float, min_x: float, max_x: float, min_z: float, max_z: float) -> void:
		surface_planes.append({"id": plane_id, "y": snappedf(y_val, 0.001), "min_x": snappedf(min_x, 0.005), "max_x": snappedf(max_x, 0.005), "min_z": snappedf(min_z, 0.005), "max_z": snappedf(max_z, 0.005)})

	func _init(p_cat: ValleyCatalog) -> void:
		catalog = p_cat
		for slot_k in ["palette", "glass", "foliage"]:
			var st: SurfaceTool = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			sts[slot_k] = st

	func uv_for(ramp_name: String, step_col: int = 2) -> Vector2:
		var safe_r: String = ramp_name if (catalog != null and catalog.ramp_rows.has(ramp_name)) else "wood_oak"
		if not used_ramps.has(safe_r):
			used_ramps.append(safe_r)
		return catalog.get_ramp_uv(safe_r, clampi(step_col, 0, 4))

	func track_pt(p: Vector3) -> void:
		min_v.x = minf(min_v.x, p.x)
		min_v.y = minf(min_v.y, p.y)
		min_v.z = minf(min_v.z, p.z)
		max_v.x = maxf(max_v.x, p.x)
		max_v.y = maxf(max_v.y, p.y)
		max_v.z = maxf(max_v.z, p.z)

	func emit_tri(slot_k: String, v0: Vector3, v1: Vector3, v2: Vector3, n: Vector3, uv: Vector2) -> void:
		var st: SurfaceTool = sts[slot_k]
		counts[slot_k] = int(counts[slot_k]) + 3
		track_pt(v0)
		track_pt(v1)
		track_pt(v2)
		st.set_normal(n)
		st.set_uv(uv)
		st.add_vertex(v0)
		st.set_normal(n)
		st.set_uv(uv)
		st.add_vertex(v1)
		st.set_normal(n)
		st.set_uv(uv)
		st.add_vertex(v2)

	func emit_tri_smooth(slot_k: String, v0: Vector3, v1: Vector3, v2: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, uv: Vector2) -> void:
		var st: SurfaceTool = sts[slot_k]
		counts[slot_k] = int(counts[slot_k]) + 3
		track_pt(v0)
		track_pt(v1)
		track_pt(v2)
		st.set_normal(n0)
		st.set_uv(uv)
		st.add_vertex(v0)
		st.set_normal(n1)
		st.set_uv(uv)
		st.add_vertex(v1)
		st.set_normal(n2)
		st.set_uv(uv)
		st.add_vertex(v2)

	func emit_quad(slot_k: String, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, n: Vector3, uv: Vector2) -> void:
		emit_tri(slot_k, v0, v1, v2, n, uv)
		emit_tri(slot_k, v0, v2, v3, n, uv)

	func add_box(sz: Vector3, ctr: Vector3, rmp: String, bev: float = 0.025, rot_d: Vector3 = Vector3.ZERO, slot_k: String = "palette", step_c: int = 2) -> void:
		UgcProceduralAssetBuilder.add_chamfer_box(self, sz, ctr, rmp, bev, rot_d, slot_k, step_c)

	func add_limb(rb: float, rt: float, p0: Vector3, p1: Vector3, rmp: String, sides: int = 8, slot_k: String = "palette", step_c: int = 2) -> void:
		UgcProceduralAssetBuilder.add_tapered_limb(self, rb, rt, p0, p1, rmp, sides, slot_k, step_c)

	func add_puff(rad: Vector3, ctr: Vector3, rmp: String, slot_k: String = "foliage", step_c: int = 2, ph: float = 0.0) -> void:
		UgcProceduralAssetBuilder.add_foliage_puff(self, rad, ctr, rmp, slot_k, step_c, ph)

	func add_cloud(rad: Vector3, ctr: Vector3, rmp: String, slot_k: String = "palette", step_c: int = 1, ph: float = 0.0) -> void:
		UgcProceduralAssetBuilder.add_soft_cloud_puff(self, rad, ctr, rmp, slot_k, step_c, ph)

	func add_prism_xy(pts_2d: Array, z_back: float, z_front: float, rmp: String, slot_k: String = "palette", step_c: int = 2) -> void:
		UgcProceduralAssetBuilder.add_prism_xy(self, pts_2d, z_back, z_front, rmp, slot_k, step_c)


static func create_build_ctx(catalog: ValleyCatalog) -> BuildCtx:
	return BuildCtx.new(catalog)


static func extract_editable_param_specs(bp: Dictionary) -> Array[Dictionary]:
	return _decl_v2().extract_editable_param_specs(bp)


static func cycle_param_value(spec: Dictionary, cur_val: Variant, dir_sign: int = 1) -> Variant:
	return _decl_v2().cycle_param_value(spec, cur_val, dir_sign)


static func format_param_badge(spec: Dictionary, val: Variant) -> String:
	return _decl_v2().format_param_badge(spec, val)


static func lint_blueprint(catalog: ValleyCatalog, bp: Dictionary, ugc_seed: int = -1, override_params: Dictionary = {}) -> Dictionary:
	return _decl_v2().lint_blueprint(UgcProceduralAssetBuilder, catalog, bp, ugc_seed, override_params)


static func rasterize_32x32_preview(catalog: ValleyCatalog, b_meta: Dictionary, ugc_seed: int = -1, override_params: Dictionary = {}, remap_dict: Dictionary = {}, yaw_deg: float = 0.0) -> Dictionary:
	return _decl_v2().rasterize_32x32_preview(UgcProceduralAssetBuilder, catalog, b_meta, ugc_seed, override_params, remap_dict, yaw_deg)


static func add_chamfer_box(
	ctx: BuildCtx,
	size: Vector3,
	center: Vector3,
	ramp_name: String,
	bevel: float = 0.025,
	rot_deg: Vector3 = Vector3.ZERO,
	slot_k: String = "palette",
	step_col: int = 2
) -> void:
	var uv: Vector2 = ctx.uv_for(ramp_name, step_col)
	var b_rot: Basis = Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	var hx: float = maxf(size.x * 0.5, 0.015)
	var hy: float = maxf(size.y * 0.5, 0.015)
	var hz: float = maxf(size.z * 0.5, 0.015)
	var bw: float = clampf(bevel, 0.0, minf(minf(hx, hy), hz) * 0.45)

	if bw <= 0.004:
		_add_plain_box_xf(ctx, hx, hy, hz, center, b_rot, uv, slot_k)
		return

	# 顶部 45° 冠部倒角棱台 + 主体柱身：既轻量又能在 outline_post 1px 浮雕下呈现细腻木作/石材高光边!
	var ix: float = hx - bw
	var iy: float = hy - bw
	var iz: float = hz - bw

	var b0: Vector3 = center + b_rot * Vector3(-hx, -hy,  hz)
	var b1: Vector3 = center + b_rot * Vector3( hx, -hy,  hz)
	var b2: Vector3 = center + b_rot * Vector3( hx, -hy, -hz)
	var b3: Vector3 = center + b_rot * Vector3(-hx, -hy, -hz)

	var m0: Vector3 = center + b_rot * Vector3(-hx,  iy,  hz)
	var m1: Vector3 = center + b_rot * Vector3( hx,  iy,  hz)
	var m2: Vector3 = center + b_rot * Vector3( hx,  iy, -hz)
	var m3: Vector3 = center + b_rot * Vector3(-hx,  iy, -hz)

	var t0: Vector3 = center + b_rot * Vector3(-ix,  hy,  iz)
	var t1: Vector3 = center + b_rot * Vector3( ix,  hy,  iz)
	var t2: Vector3 = center + b_rot * Vector3( ix,  hy, -iz)
	var t3: Vector3 = center + b_rot * Vector3(-ix,  hy, -iz)

	var nf: Vector3 = (b_rot * Vector3(0, 0, 1)).normalized()
	var nb: Vector3 = (b_rot * Vector3(0, 0, -1)).normalized()
	var nr: Vector3 = (b_rot * Vector3(1, 0, 0)).normalized()
	var nl: Vector3 = (b_rot * Vector3(-1, 0, 0)).normalized()
	var nu: Vector3 = (b_rot * Vector3(0, 1, 0)).normalized()
	var nd: Vector3 = (b_rot * Vector3(0, -1, 0)).normalized()

	# 四周立面 + 底面 + 顶冠中心面
	ctx.emit_quad(slot_k, b0, m0, m1, b1, nf, uv)
	ctx.emit_quad(slot_k, b2, m2, m3, b3, nb, uv)
	ctx.emit_quad(slot_k, b1, m1, m2, b2, nr, uv)
	ctx.emit_quad(slot_k, b3, m3, m0, b0, nl, uv)
	ctx.emit_quad(slot_k, b3, b0, b1, b2, nd, uv)
	ctx.emit_quad(slot_k, t3, t2, t1, t0, nu, uv)

	# 四道 45° 顶部斜切高光棱边
	ctx.emit_quad(slot_k, m0, t0, t1, m1, (nf + nu).normalized(), uv)
	ctx.emit_quad(slot_k, m2, t2, t3, m3, (nb + nu).normalized(), uv)
	ctx.emit_quad(slot_k, m1, t1, t2, m2, (nr + nu).normalized(), uv)
	ctx.emit_quad(slot_k, m3, t3, t0, m0, (nl + nu).normalized(), uv)


static func _add_plain_box_xf(ctx: BuildCtx, hx: float, hy: float, hz: float, c: Vector3, b_rot: Basis, uv: Vector2, slot_k: String) -> void:
	var p000: Vector3 = c + b_rot * Vector3(-hx, -hy, -hz)
	var p100: Vector3 = c + b_rot * Vector3( hx, -hy, -hz)
	var p110: Vector3 = c + b_rot * Vector3( hx,  hy, -hz)
	var p010: Vector3 = c + b_rot * Vector3(-hx,  hy, -hz)
	var p001: Vector3 = c + b_rot * Vector3(-hx, -hy,  hz)
	var p101: Vector3 = c + b_rot * Vector3( hx, -hy,  hz)
	var p111: Vector3 = c + b_rot * Vector3( hx,  hy,  hz)
	var p011: Vector3 = c + b_rot * Vector3(-hx,  hy,  hz)

	ctx.emit_quad(slot_k, p001, p011, p111, p101, (b_rot * Vector3(0, 0, 1)).normalized(), uv)
	ctx.emit_quad(slot_k, p100, p110, p010, p000, (b_rot * Vector3(0, 0, -1)).normalized(), uv)
	ctx.emit_quad(slot_k, p101, p111, p110, p100, (b_rot * Vector3(1, 0, 0)).normalized(), uv)
	ctx.emit_quad(slot_k, p000, p010, p011, p001, (b_rot * Vector3(-1, 0, 0)).normalized(), uv)
	ctx.emit_quad(slot_k, p010, p110, p111, p011, (b_rot * Vector3(0, 1, 0)).normalized(), uv)
	ctx.emit_quad(slot_k, p000, p001, p101, p100, (b_rot * Vector3(0, -1, 0)).normalized(), uv)


static func add_prism_xy(
	ctx: BuildCtx,
	pts_raw: Array,
	z_back: float,
	z_front: float,
	ramp_name: String,
	slot_k: String = "palette",
	step_col: int = 2
) -> void:
	## Extrudes a convex 2D XY polygon cleanly along Z from z_back to z_front with exact outward normals.
	var pts: Array[Vector2] = []
	for pv in pts_raw:
		if pv is Vector2:
			pts.append(pv as Vector2)
		elif pv is Array and (pv as Array).size() >= 2:
			var pa := pv as Array
			pts.append(Vector2(clampf(float(pa[0]), -20.0, 20.0), clampf(float(pa[1]), -20.0, 20.0)))
	var n_pts: int = pts.size()
	if n_pts < 3:
		return
	var z0: float = minf(z_back, z_front)
	var z1: float = maxf(z_back, z_front)
	if z1 - z0 < 0.005:
		return
	# Normalize to strictly CCW in XY so front (+Z), back (-Z) & side normals always face outward
	var area2: float = 0.0
	for i in range(n_pts):
		var a := pts[i]
		var b := pts[(i + 1) % n_pts]
		area2 += a.x * b.y - b.x * a.y
	if absf(area2) < 0.0001:
		return
	if area2 < 0.0:
		pts.reverse()

	var uv: Vector2 = ctx.uv_for(ramp_name, step_col)
	var nf := Vector3(0.0, 0.0, 1.0)
	var nb := Vector3(0.0, 0.0, -1.0)
	var f0 := Vector3(pts[0].x, pts[0].y, z1)
	var b0 := Vector3(pts[0].x, pts[0].y, z0)
	for i in range(1, n_pts - 1):
		var fi := Vector3(pts[i].x, pts[i].y, z1)
		var fj := Vector3(pts[i + 1].x, pts[i + 1].y, z1)
		var bi := Vector3(pts[i].x, pts[i].y, z0)
		var bj := Vector3(pts[i + 1].x, pts[i + 1].y, z0)
		ctx.emit_tri(slot_k, f0, fj, fi, nf, uv)
		ctx.emit_tri(slot_k, b0, bi, bj, nb, uv)
	for i in range(n_pts):
		var a := pts[i]
		var b := pts[(i + 1) % n_pts]
		var edge := b - a
		if edge.length_squared() < 1e-8:
			continue
		var n_side := Vector3(edge.y, -edge.x, 0.0).normalized()
		var p0 := Vector3(a.x, a.y, z0)
		var p1 := Vector3(a.x, a.y, z1)
		var p2 := Vector3(b.x, b.y, z1)
		var p3 := Vector3(b.x, b.y, z0)
		ctx.emit_quad(slot_k, p0, p1, p2, p3, n_side, uv)


static func add_tapered_limb(
	ctx: BuildCtx,
	r_bot: float,
	r_top: float,
	p0: Vector3,
	p1: Vector3,
	ramp_name: String,
	sides: int = 8,
	slot_k: String = "palette",
	step_col: int = 2
) -> void:
	var uv: Vector2 = ctx.uv_for(ramp_name, step_col)
	var axis: Vector3 = p1 - p0
	var len_a: float = axis.length()
	if len_a < 0.005:
		return
	var up_dir: Vector3 = axis / len_a
	var ref_v: Vector3 = Vector3(0, 0, 1) if absf(up_dir.dot(Vector3(0, 0, 1))) < 0.92 else Vector3(1, 0, 0)
	var right_dir: Vector3 = up_dir.cross(ref_v).normalized()
	var fwd_dir: Vector3 = right_dir.cross(up_dir).normalized()
	var segs: int = maxi(sides, 4)

	var bot_ring: Array[Vector3] = []
	var top_ring: Array[Vector3] = []
	for i in range(segs):
		var ang: float = float(i) * TAU / float(segs)
		var radial: Vector3 = right_dir * cos(ang) + fwd_dir * sin(ang)
		bot_ring.append(p0 + radial * r_bot)
		top_ring.append(p1 + radial * r_top)

	for i in range(segs):
		var ni: int = (i + 1) % segs
		var b_a: Vector3 = bot_ring[i]
		var b_b: Vector3 = bot_ring[ni]
		var t_b: Vector3 = top_ring[ni]
		var t_a: Vector3 = top_ring[i]
		var fn: Vector3 = (t_a - b_a).cross(b_b - b_a).normalized()
		if fn.length_squared() < 0.01:
			fn = ((b_a - p0) + (b_b - p0)).normalized()
		ctx.emit_quad(slot_k, b_b, t_b, t_a, b_a, fn, uv)

	if r_top > 0.005:
		for i in range(1, segs - 1):
			ctx.emit_tri(slot_k, top_ring[0], top_ring[i], top_ring[i + 1], up_dir, uv)
	if r_bot > 0.005:
		for i in range(1, segs - 1):
			ctx.emit_tri(slot_k, bot_ring[0], bot_ring[i + 1], bot_ring[i], -up_dir, uv)


static func add_foliage_puff(
	ctx: BuildCtx,
	radii: Vector3,
	center: Vector3,
	ramp_name: String,
	slot_k: String = "foliage",
	step_col: int = 2,
	seed_phase: float = 0.0
) -> void:
	# 球面法线传递有机团簇 (平滑球面径向法线 -> 仅外轮廓 1px 描边，内部柔和五阶光影过渡!)
	var uv: Vector2 = ctx.uv_for(ramp_name, step_col)
	var rings: int = 6
	var sectors: int = 10
	var grid_pts: Array = []
	var grid_nrms: Array = []

	for ri in range(rings + 1):
		var phi: float = PI * float(ri) / float(rings)
		var sin_p: float = sin(phi)
		var cos_p: float = cos(phi)
		var row_pts: Array[Vector3] = []
		var row_nrms: Array[Vector3] = []
		for si in range(sectors):
			var theta: float = TAU * float(si) / float(sectors)
			var unit_p: Vector3 = Vector3(sin_p * cos(theta), cos_p, sin_p * sin(theta))
			var wob: float = 1.0 + 0.085 * sin(unit_p.x * 3.7 + seed_phase) * cos(unit_p.z * 3.1 - seed_phase)
			var y_sq: float = 0.84 if unit_p.y < 0.0 else 1.04
			var local_p: Vector3 = Vector3(unit_p.x * radii.x * wob, unit_p.y * radii.y * wob * y_sq, unit_p.z * radii.z * wob)
			row_pts.append(center + local_p)
			row_nrms.append(unit_p.normalized())
		grid_pts.append(row_pts)
		grid_nrms.append(row_nrms)

	for ri in range(rings):
		var r0_p: Array = grid_pts[ri]
		var r1_p: Array = grid_pts[ri + 1]
		var r0_n: Array = grid_nrms[ri]
		var r1_n: Array = grid_nrms[ri + 1]
		for si in range(sectors):
			var nsi: int = (si + 1) % sectors
			if ri > 0:
				ctx.emit_tri_smooth(slot_k, r0_p[si], r1_p[nsi], r0_p[nsi], r0_n[si], r1_n[nsi], r0_n[nsi], uv)
			if ri < rings - 1:
				ctx.emit_tri_smooth(slot_k, r0_p[si], r1_p[si], r1_p[nsi], r0_n[si], r1_n[si], r1_n[nsi], uv)


static func add_soft_cloud_puff(
	ctx: BuildCtx,
	radii: Vector3,
	center: Vector3,
	ramp_name: String,
	slot_k: String = "palette",
	step_col: int = 1,
	seed_phase: float = 0.0
) -> void:
	## 天顶偏置柔光云团法线：专为 3D 像素战术烟雾云团与蒸汽设计，彻底消除球体下半部暗灰阶色环与相交内折线!
	var uv: Vector2 = ctx.uv_for(ramp_name, step_col)
	var rings: int = 6
	var sectors: int = 10
	var grid_pts: Array = []
	var grid_nrms: Array = []
	var sky_bias: Vector3 = Vector3(-0.20, 0.94, 0.34).normalized()

	for ri in range(rings + 1):
		var phi: float = PI * float(ri) / float(rings)
		var sin_p: float = sin(phi)
		var cos_p: float = cos(phi)
		var row_pts: Array[Vector3] = []
		var row_nrms: Array[Vector3] = []
		for si in range(sectors):
			var theta: float = TAU * float(si) / float(sectors)
			var unit_p: Vector3 = Vector3(sin_p * cos(theta), cos_p, sin_p * sin(theta))
			var wob: float = 1.0 + 0.09 * sin(unit_p.x * 3.3 + seed_phase) * cos(unit_p.z * 2.9 - seed_phase)
			var y_sq: float = 0.72 if unit_p.y < 0.0 else 1.02
			var local_p: Vector3 = Vector3(unit_p.x * radii.x * wob, unit_p.y * radii.y * wob * y_sq, unit_p.z * radii.z * wob)
			row_pts.append(center + local_p)
			row_nrms.append((unit_p * 0.24 + sky_bias * 0.86).normalized())
		grid_pts.append(row_pts)
		grid_nrms.append(row_nrms)

	for ri in range(rings):
		var r0_p: Array = grid_pts[ri]
		var r1_p: Array = grid_pts[ri + 1]
		var r0_n: Array = grid_nrms[ri]
		var r1_n: Array = grid_nrms[ri + 1]
		for si in range(sectors):
			var nsi: int = (si + 1) % sectors
			if ri > 0:
				ctx.emit_tri_smooth(slot_k, r0_p[si], r1_p[nsi], r0_p[nsi], r0_n[si], r1_n[nsi], r0_n[nsi], uv)
			if ri < rings - 1:
				ctx.emit_tri_smooth(slot_k, r0_p[si], r1_p[si], r1_p[nsi], r0_n[si], r1_n[si], r1_n[nsi], uv)


# ==============================================================================
# 核心入口：根据蓝图元数据 + (ugc_seed, ugc_params) 动态构建完整资产包
# ==============================================================================
static func build_ugc_package(
	catalog: ValleyCatalog,
	b_meta: Dictionary,
	ugc_seed: int,
	override_params: Dictionary = {}
) -> Dictionary:
	var bid_key: String = String(b_meta.get("id", ""))
	var rev_tag: int = int(b_meta.get("_bp_rev", 0))
	var can_cache: bool = not bid_key.is_empty() and (rev_tag > 0 or not String(b_meta.get("bp_hash", "")).is_empty())
	var cache_key: String = ""
	if can_cache:
		var bp_fp: String = _compute_bp_content_hash(b_meta)
		var ov_json: String = ""
		if not override_params.is_empty():
			var ov_keys: Array = override_params.keys()
			ov_keys.sort()
			var ov_pairs: Array = []
			for ok in ov_keys:
				ov_pairs.append([String(ok), override_params[ok]])
			ov_json = JSON.stringify(ov_pairs, "", true, true)
		cache_key = "%s|%d|%s|%d|%s" % [bid_key, rev_tag, bp_fp, ugc_seed, ov_json]
		if _pkg_cache.has(cache_key):
			cache_hits += 1
			return _clone_pkg_wrapper(_pkg_cache[cache_key] as Dictionary)

	var p: Dictionary = _decl_v2().resolve_effective_params(b_meta, override_params)
	cache_misses += 1
	var ctx: BuildCtx = BuildCtx.new(catalog)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(ugc_seed) * 7919 + 104729

	var archetype: String = String(b_meta.get("archetype", "ugc_primitive_assembly"))
	var dyn_sockets: Array = (b_meta.get("sockets", []) as Array).duplicate(true)
	var base_lights_arr: Array = []
	if b_meta.has("declarative_lights") and b_meta["declarative_lights"] is Array:
		base_lights_arr = b_meta["declarative_lights"] as Array
	elif not (archetype in ["ugc_market_stall", "ugc_shopfront_bay"]) and b_meta.get("lights", null) is Array:
		base_lights_arr = b_meta["lights"] as Array
	var dyn_lights: Array = base_lights_arr.duplicate(true)

	match archetype:
		"ugc_bookshelf":
			_gen_bookshelf(ctx, p, rng)
		"ugc_market_stall":
			_gen_market_stall(ctx, p, rng, dyn_lights)
		"ugc_shopfront_bay":
			_gen_shopfront_bay(ctx, p, rng, dyn_lights)
		"ugc_balcony_railing":
			_gen_balcony_railing(ctx, p, rng)
		"ugc_cushioned_bench":
			dyn_sockets = _gen_cushioned_bench(ctx, p, rng)
		"ugc_planter_trellis":
			_gen_planter_trellis(ctx, p, rng)
		"ugc_pergola_walk":
			_gen_pergola_walk(ctx, p, rng)
		"ugc_long_table":
			_gen_long_table(ctx, p, rng)
		"ugc_arch_double_doors":
			_gen_arch_double_doors(ctx, p)
		"ugc_tactical_crate_stack":
			_gen_tactical_crate_stack(ctx, p)
		"ugc_bombsite_pad_marker":
			_gen_bombsite_pad_marker(ctx, p)
		"ugc_sandbag_barricade":
			_gen_sandbag_barricade(ctx, p)
		"ugc_shipping_container":
			_gen_shipping_container(ctx, p)
		"ugc_compound_wall_segment":
			_gen_compound_wall_segment(ctx, p)
		"ugc_desert_palm_tree":
			_gen_desert_palm_tree(ctx, p, rng)
		"ugc_desert_barrel_cluster":
			_gen_desert_barrel_cluster(ctx, p)
		"ugc_interior_partition":
			_gen_interior_partition(ctx, p, rng)
		"ugc_indoor_daylight_window":
			_gen_indoor_daylight_window(ctx, p, rng)
		"ugc_diy_workbench":
			_gen_diy_workbench(ctx, p, rng)
		_:
			var decl_out: Dictionary = _decl_v2().build_declarative_assembly(ctx, b_meta, p, ugc_seed)
			dyn_sockets = decl_out["sockets"]
			dyn_lights = decl_out["lights"]
			ctx.surface_planes = decl_out["surface_planes"]

	if ctx.min_v.x > ctx.max_v.x:
		add_chamfer_box(ctx, Vector3(0.8, 0.8, 0.8), Vector3(0.0, 0.4, 0.0), "wood_oak")

	var mesh: ArrayMesh = ArrayMesh.new()
	var slot_mat_names: Dictionary = {
		"palette": "mat_palette",
		"glass": "mat_glass_emissive",
		"foliage": "mat_foliage_wind"
	}
	for slot_k in ["palette", "glass", "foliage"]:
		if int(ctx.counts[slot_k]) > 0:
			var st: SurfaceTool = ctx.sts[slot_k]
			st.index()
			var surf_idx: int = mesh.get_surface_count()
			st.commit(mesh)
			var tag_mat: StandardMaterial3D = StandardMaterial3D.new()
			tag_mat.resource_name = String(slot_mat_names[slot_k])
			mesh.surface_set_material(surf_idx, tag_mat)

	var sz: Vector3 = ctx.max_v - ctx.min_v
	var aabb_dict: Dictionary = {
		"min": [snappedf(ctx.min_v.x, 0.001), snappedf(ctx.min_v.y, 0.001), snappedf(ctx.min_v.z, 0.001)],
		"max": [snappedf(ctx.max_v.x, 0.001), snappedf(ctx.max_v.y, 0.001), snappedf(ctx.max_v.z, 0.001)],
		"size": [snappedf(sz.x, 0.001), snappedf(sz.y, 0.001), snappedf(sz.z, 0.001)],
		"top_y": snappedf(ctx.max_v.y, 0.001)
	}
	var built_pkg: Dictionary = {
		"mesh": mesh,
		"aabb": aabb_dict,
		"sockets": dyn_sockets,
		"lights": dyn_lights,
		"used_ramps": ctx.used_ramps,
		"collider_boxes": ctx.collider_boxes,
		"surface_planes": ctx.surface_planes,
		"effective_params": p
	}
	if can_cache:
		if _pkg_cache.size() >= MAX_PACKAGE_CACHE_ENTRIES:
			var evict_n: int = maxi(1, MAX_PACKAGE_CACHE_ENTRIES / 4)
			while evict_n > 0 and not _pkg_cache_order.is_empty():
				var old_k: String = _pkg_cache_order.pop_front()
				_pkg_cache.erase(old_k)
				evict_n -= 1
			if _pkg_cache.size() >= MAX_PACKAGE_CACHE_ENTRIES:
				_pkg_cache.clear()
				_pkg_cache_order.clear()
		_pkg_cache[cache_key] = built_pkg
		_pkg_cache_order.append(cache_key)
		return _clone_pkg_wrapper(built_pkg)
	return built_pkg


static func instantiate_ugc_node(
	catalog: ValleyCatalog,
	b_meta: Dictionary,
	ugc_seed: int,
	override_params: Dictionary,
	remap_dict: Dictionary,
	is_ghost: bool
) -> Dictionary:
	var pkg: Dictionary = build_ugc_package(catalog, b_meta, ugc_seed, override_params)
	var root: Node3D = Node3D.new()
	root.name = String(b_meta.get("id", "UgcProceduralBlock"))
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "ProceduralMesh"
	mi.mesh = pkg["mesh"]
	root.add_child(mi)

	var glass_mode: String = String(b_meta.get("glass_mode", "warm"))
	(load("res://scripts/valley_scene_loader.gd")).call("bind_block_materials_with_catalog", catalog, root, glass_mode, remap_dict, is_ghost)
	return {
		"node": root,
		"mesh": pkg["mesh"],
		"aabb": pkg["aabb"],
		"sockets": pkg["sockets"],
		"lights": pkg["lights"],
		"used_ramps": pkg["used_ramps"],
		"collider_boxes": pkg["collider_boxes"],
		"surface_planes": pkg.get("surface_planes", []),
		"effective_params": pkg["effective_params"]
	}


# ==============================================================================
# 8 大 SUMMERHOUSE 参数化细分原型实现
# ==============================================================================

# 1. 程序化百变藏书博古架 (随 width_m 自动分列，随 seed 随机排布竖书群、斜倚书、横叠书册与彩瓷花瓶!)
static func _gen_bookshelf(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = clampf(float(p.get("width_m", 2.30)), 1.20, 4.80)
	var h: float = clampf(float(p.get("height_m", 3.85)), 1.80, 4.60)
	var d: float = clampf(float(p.get("depth_m", 0.72)), 0.50, 1.05)
	var tiers: int = clampi(int(p.get("tiers", 4)), 2, 5)
	var wood_r: String = String(p.get("wood_ramp", "wood_dark"))
	var back_r: String = String(p.get("back_ramp", "wood_cedar"))

	var cols: int = maxi(1, int(round(w / 1.12)))
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	add_chamfer_box(ctx, Vector3(w + 0.08, 0.16, d + 0.06), Vector3(0.0, 0.08, 0.0), wood_r, 0.025)
	add_chamfer_box(ctx, Vector3(w - 0.08, h - 0.24, 0.10), Vector3(0.0, h * 0.5, -hd + 0.06), back_r, 0.015)
	add_chamfer_box(ctx, Vector3(w + 0.16, 0.20, d + 0.14), Vector3(0.0, h - 0.10, 0.02), wood_r, 0.03)

	for ci in range(cols + 1):
		var px: float = -hw + 0.07 + float(ci) * ((w - 0.14) / float(cols))
		add_chamfer_box(ctx, Vector3(0.12, h - 0.20, d), Vector3(px, h * 0.5, 0.0), wood_r, 0.02)

	var book_ramps: Array[String] = ["fabric_coral", "fabric_teal", "fabric_navy", "fabric_ochre", "roof_lavender", "roof_moss_green", "roof_berry_red", "fabric_cream"]
	var usable_h: float = h - 0.42
	var tier_h: float = usable_h / float(tiers)

	for ti in range(tiers):
		var shelf_y: float = 0.16 + float(ti) * tier_h
		if ti > 0:
			add_chamfer_box(ctx, Vector3(w - 0.06, 0.09, d - 0.04), Vector3(0.0, shelf_y, 0.02), wood_r, 0.018)
		ctx.add_surface_plane("tier_%d" % ti, shelf_y + (0.045 if ti > 0 else 0.01), -hw + 0.10, hw - 0.10, -hd + 0.12, hd - 0.04)
		var base_y: float = shelf_y + (0.045 if ti > 0 else 0.01)
		var col_span: float = (w - 0.14) / float(cols)

		for ci in range(cols):
			var x_left: float = -hw + 0.14 + float(ci) * col_span
			var inner_w: float = col_span - 0.14
			var mode_roll: int = rng.randi_range(0, 3)

			if mode_roll <= 1:
				# 紧凑竖排错落精装书群 + 可选末端微斜倚书
				var cur_x: float = x_left + 0.05
				var limit_x: float = x_left + inner_w - 0.14
				while cur_x < limit_x:
					var bw: float = rng.randf_range(0.085, 0.135)
					if cur_x + bw > limit_x:
						break
					var bh: float = tier_h * rng.randf_range(0.54, 0.80)
					var bd: float = (d - 0.22) * rng.randf_range(0.78, 0.98)
					var b_rmp: String = book_ramps[rng.randi_range(0, book_ramps.size() - 1)]
					add_chamfer_box(ctx, Vector3(bw * 0.92, bh, bd), Vector3(cur_x + bw * 0.5, base_y + bh * 0.5, 0.06), b_rmp, 0.012)
					cur_x += bw + 0.008
				if limit_x - cur_x > 0.16:
					var lean_h: float = tier_h * 0.66
					var l_rmp: String = book_ramps[rng.randi_range(0, book_ramps.size() - 1)]
					add_chamfer_box(ctx, Vector3(0.10, lean_h, d * 0.66), Vector3(cur_x + 0.12, base_y + lean_h * 0.48, 0.06), l_rmp, 0.012, Vector3(0.0, 0.0, 14.0))
			elif mode_roll == 2:
				# 左半竖书 + 右半彩釉博古陶瓶或黄铜地球仪摆件
				var cur_x2: float = x_left + 0.05
				var mid_x: float = x_left + inner_w * 0.48
				while cur_x2 < mid_x:
					var bw2: float = rng.randf_range(0.09, 0.13)
					var bh2: float = tier_h * rng.randf_range(0.56, 0.78)
					var rmp2: String = book_ramps[rng.randi_range(0, book_ramps.size() - 1)]
					add_chamfer_box(ctx, Vector3(bw2 * 0.92, bh2, d * 0.70), Vector3(cur_x2 + bw2 * 0.5, base_y + bh2 * 0.5, 0.06), rmp2, 0.012)
					cur_x2 += bw2 + 0.01
				var vx: float = x_left + inner_w * 0.74
				var vr_rmp: String = "fabric_teal" if rng.randf() < 0.5 else "terracotta_pot"
				add_tapered_limb(ctx, 0.12, 0.16, Vector3(vx, base_y, 0.06), Vector3(vx, base_y + tier_h * 0.42, 0.06), vr_rmp, 8)
				add_tapered_limb(ctx, 0.15, 0.08, Vector3(vx, base_y + tier_h * 0.40, 0.06), Vector3(vx, base_y + tier_h * 0.64, 0.06), vr_rmp, 8)
				if rng.randf() < 0.55:
					add_foliage_puff(ctx, Vector3(0.15, 0.13, 0.15), Vector3(vx, base_y + tier_h * 0.74, 0.06), "foliage_meadow", "foliage", 2, vx * 3.1)
			else:
				# 横叠大开本画册 + 顶部小香草盆或黄铜球饰
				var sx: float = x_left + inner_w * 0.34
				for si in range(3):
					var sb_rmp: String = book_ramps[rng.randi_range(0, book_ramps.size() - 1)]
					var sb_w: float = minf(inner_w * 0.54, 0.46) - float(si) * 0.04
					add_chamfer_box(ctx, Vector3(sb_w, 0.085, d * 0.66), Vector3(sx, base_y + 0.045 + float(si) * 0.088, 0.06), sb_rmp, 0.012, Vector3(0.0, rng.randf_range(-8.0, 8.0), 0.0))
				var gx: float = x_left + inner_w * 0.76
				add_chamfer_box(ctx, Vector3(0.16, 0.06, 0.16), Vector3(gx, base_y + 0.03, 0.06), "brass_gold", 0.01)
				add_foliage_puff(ctx, Vector3(0.13, 0.13, 0.13), Vector3(gx, base_y + 0.20, 0.06), "wall_sky" if rng.randf() < 0.5 else "brass_gold", "palette", 1, gx)


# 2. 程序化异构剪影市集摊坊 (r28 P4: 按 goods_mode 生成 4 套跨轮廓级建筑剪影，彻底消除远景同质化!)
static func _gen_market_stall(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator, out_lights: Array) -> void:
	var w: float = clampf(float(p.get("width_m", 2.75)), 1.80, 4.80)
	var d: float = clampf(float(p.get("depth_m", 1.42)), 1.10, 2.00)
	var wood_r: String = String(p.get("wood_ramp", "wood_oak"))
	var str_a: String = String(p.get("stripe_a", "fabric_coral"))
	var str_b: String = String(p.get("stripe_b", "fabric_cream"))
	var gm: String = String(p.get("goods_mode", "mixed"))
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var flw_ramps: Array[String] = ["fabric_coral", "roof_lavender", "foliage_flower", "fabric_ochre", "wall_sky"]

	if gm == "florist":
		# 【剪影 A · 花艺阶梯藤棚花坊】: 三阶开放式 A 字花架 + 镂空紫藤花廊木椽 + 左侧挑铁艺垂吊花篮
		for sx in [-hw + 0.16, hw - 0.16]:
			add_chamfer_box(ctx, Vector3(0.13, 2.48, 0.13), Vector3(sx, 1.24, -hd + 0.16), "wood_dark", 0.02)
			add_chamfer_box(ctx, Vector3(0.12, 2.26, 0.12), Vector3(sx, 1.13,  hd - 0.18), "wood_dark", 0.02)
		add_chamfer_box(ctx, Vector3(w + 0.18, 0.11, 0.14), Vector3(0.0, 2.46, -hd + 0.16), "wood_dark", 0.02)
		add_chamfer_box(ctx, Vector3(w + 0.18, 0.11, 0.14), Vector3(0.0, 2.24,  hd - 0.18), "wood_dark", 0.02)

		# 镂空倾斜花架椽条 + 攀援绿叶与垂串紫藤花序
		var n_raf: int = maxi(5, int(round(w / 0.38)))
		for ri in range(n_raf):
			var rx: float = -hw - 0.06 + (float(ri) + 0.5) * ((w + 0.12) / float(n_raf))
			add_chamfer_box(ctx, Vector3(0.09, 0.08, d + 0.42), Vector3(rx, 2.38, 0.02), wood_r, 0.015, Vector3(8.0, 0.0, 0.0))
			if ri % 2 == 0:
				add_foliage_puff(ctx, Vector3(0.24, 0.14, 0.28), Vector3(rx, 2.48, -0.05), "foliage_meadow", "foliage", 2, rx * 2.1)
				var vine_r: String = "roof_lavender" if (ri % 4 == 0) else str_a
				add_foliage_puff(ctx, Vector3(0.11, 0.22, 0.11), Vector3(rx, 2.14, hd + 0.04), vine_r, "foliage", 1, rx * 3.7)

		# 左侧外挑弯铁挂臂 + 悬空繁花吊篮 (一眼可辨的非对称侧剪影!)
		_decl_v2().add_curved_tube(
			ctx,
			Vector3(-hw + 0.12, 1.92, hd - 0.18),
			Vector3(-hw - 0.26, 2.26, hd + 0.04),
			Vector3(-hw - 0.34, 2.02, hd + 0.08),
			0.04, 0.032, "iron_dark", 6, 7, true, "palette", 2
		)
		_decl_v2().add_lathe(
			ctx, [Vector2(0.05, 0.0), Vector2(0.18, 0.12), Vector2(0.20, 0.20)],
			Vector3(-hw - 0.34, 1.70, hd + 0.08), Vector3.ZERO, "terracotta_pot", 8, 0.065, true, false, "wood_dark"
		)
		add_foliage_puff(ctx, Vector3(0.23, 0.18, 0.23), Vector3(-hw - 0.34, 1.94, hd + 0.08), "foliage_flower", "foliage", 1, 1.7)

		# 三阶高低退台植物陈列阶梯 (y = 0.44, 0.86, 1.28)
		var step_ys: Array[float] = [0.44, 0.86, 1.28]
		var step_zs: Array[float] = [hd - 0.24, 0.02, -hd + 0.30]
		for ti in range(3):
			var sy: float = step_ys[ti]
			var sz_p: float = step_zs[ti]
			add_chamfer_box(ctx, Vector3(w - 0.26, 0.09, 0.38), Vector3(0.0, sy, sz_p), wood_r, 0.02)
			add_chamfer_box(ctx, Vector3(0.10, sy, 0.32), Vector3(-hw + 0.24, sy * 0.5, sz_p), "wood_cedar", 0.015)
			add_chamfer_box(ctx, Vector3(0.10, sy, 0.32), Vector3( hw - 0.24, sy * 0.5, sz_p), "wood_cedar", 0.015)
			ctx.add_surface_plane("tier_%d" % ti, sy + 0.045, -hw + 0.20, hw - 0.20, sz_p - 0.16, sz_p + 0.16)
			var n_pots: int = maxi(3, int(round((w - 0.45) / 0.52)))
			for pi in range(n_pots):
				var px: float = -hw + 0.34 + (float(pi) + 0.5) * ((w - 0.68) / float(n_pots))
				var pot_r: String = "terracotta_pot" if ((pi + ti) % 2 == 0) else "wall_cream"
				_decl_v2().add_lathe(
					ctx, [Vector2(0.08, 0.0), Vector2(0.13, 0.15), Vector2(0.145, 0.20)],
					Vector3(px, sy + 0.04, sz_p), Vector3.ZERO, pot_r, 8, 0.05, true, false, "wood_dark"
				)
				var fl_r: String = flw_ramps[(pi * 3 + ti + rng.randi_range(0, 4)) % flw_ramps.size()]
				add_foliage_puff(ctx, Vector3(0.18, 0.16, 0.17), Vector3(px, sy + 0.29, sz_p), "foliage_meadow", "foliage", 2, px * 2.9)
				add_foliage_puff(ctx, Vector3(0.15, 0.15, 0.15), Vector3(px + 0.03, sy + 0.39, sz_p + 0.03), fl_r, "foliage", 1, px * 4.3)

		add_tapered_limb(ctx, 0.11, 0.14, Vector3(hw - 0.24, 1.98, hd - 0.04), Vector3(hw - 0.24, 2.20, hd - 0.04), "window_night", 6, "glass", 0)
		out_lights.append({"mode": "night", "color": "#FFD27D", "energy": 1.12, "range": 5.0, "offset": [hw - 0.24, 2.02, hd + 0.14]})
		return

	elif gm == "bakery":
		# 【剪影 B · 砖炉烟囱暖棚面包坊】: 右侧拱顶柴火红砖烤炉 + 3.22m 高耸铜帽烟囱 + 左侧玻璃斜柜与欧包架
		var oven_w: float = clampf(w * 0.36, 0.86, 1.18)
		var counter_w: float = maxf(w - oven_w - 0.08, 0.95)
		var oven_cx: float = hw - oven_w * 0.5
		var cnt_cx: float = -hw + counter_w * 0.5

		# 右侧红砖烤炉基座 + 圆拱炉膛火光 + 高烟囱 + 蒸汽团
		add_chamfer_box(ctx, Vector3(oven_w, 1.24, d - 0.10), Vector3(oven_cx, 0.62, -0.02), "stone_warm", 0.03)
		add_chamfer_box(ctx, Vector3(oven_w - 0.06, 0.64, d - 0.18), Vector3(oven_cx, 1.54, -0.04), "terracotta_pot", 0.03)
		_decl_v2().add_arch(
			ctx, oven_w - 0.12, 0.44, d - 0.16, 0.15,
			Vector3(oven_cx, 1.84, -0.04), Vector3.ZERO, "terracotta_pot", 10, 0.0, 180.0, true, "stone_warm"
		)
		# 炉口暖橙烘焙余烬内芯
		add_chamfer_box(ctx, Vector3(oven_w * 0.46, 0.34, 0.14), Vector3(oven_cx, 1.48, hd - 0.14), "fabric_coral", 0.02, Vector3.ZERO, "glass", 0)
		# 高挑砖砌烟囱与黄铜风帽 (直冲 y = 3.22m，形成极强纵向地标轮廓!)
		add_chamfer_box(ctx, Vector3(0.34, 1.22, 0.34), Vector3(oven_cx + 0.10, 2.62, -hd + 0.32), "terracotta_pot", 0.02)
		_decl_v2().add_lathe(
			ctx, [Vector2(0.24, 0.0), Vector2(0.06, 0.16), Vector2(0.0, 0.20)],
			Vector3(oven_cx + 0.10, 3.24, -hd + 0.32), Vector3.ZERO, "brass_gold", 8
		)
		add_foliage_puff(ctx, Vector3(0.18, 0.15, 0.18), Vector3(oven_cx + 0.14, 3.52, -hd + 0.30), "wall_cream", "palette", 0, 1.3)

		# 左侧奶油木护板柜台 + 斜劈玻璃甜点橱窗 + 巨型可辨法棍/圆欧包
		add_chamfer_box(ctx, Vector3(counter_w, 0.96, d - 0.14), Vector3(cnt_cx, 0.48, 0.02), wood_r, 0.03)
		add_chamfer_box(ctx, Vector3(counter_w + 0.10, 0.10, d + 0.04), Vector3(cnt_cx, 1.00, 0.03), "wood_dark", 0.02)
		ctx.add_surface_plane("counter_0", 1.05, cnt_cx - counter_w * 0.46, cnt_cx + counter_w * 0.46, -hd + 0.16, hd - 0.12)
		_decl_v2().add_wedge_or_gable(
			ctx, Vector3(counter_w * 0.56, 0.36, 0.54),
			Vector3(cnt_cx - counter_w * 0.18, 1.23, 0.08), Vector3.ZERO,
			"window_day", false, "+z", 0.32, "x", "glass", 1
		)
		# 饱满大尺寸金黄圆欧包与斜插法棍篮 (>= 5px 清晰可读!)
		add_foliage_puff(ctx, Vector3(0.20, 0.14, 0.18), Vector3(cnt_cx - counter_w * 0.22, 1.16, 0.08), "roof_honey_thatch", "palette", 1, 0.5)
		add_foliage_puff(ctx, Vector3(0.18, 0.13, 0.16), Vector3(cnt_cx + counter_w * 0.18, 1.16, 0.14), "fabric_ochre", "palette", 1, 2.1)
		_decl_v2().add_hollow_box(
			ctx, Vector3(0.42, 0.32, 0.34), Vector3(cnt_cx + counter_w * 0.24, 1.21, -0.18),
			Vector3.ZERO, "wood_cedar", 0.065, 0.065, "+y"
		)
		for bi in range(3):
			add_tapered_limb(
				ctx, 0.065, 0.055,
				Vector3(cnt_cx + counter_w * 0.16 + float(bi) * 0.09, 1.18, -0.18),
				Vector3(cnt_cx + counter_w * 0.20 + float(bi) * 0.09, 1.66, -0.06),
				"roof_honey_thatch", 8
			)

		# 左半跨度遮阳短雨篷 + 前挑黄铜牛角包招牌杆
		for lx_b in [-hw + 0.14, cnt_cx + counter_w * 0.44]:
			add_chamfer_box(ctx, Vector3(0.11, 2.42, 0.11), Vector3(lx_b, 1.21, -hd + 0.16), "wood_dark", 0.02)
			add_chamfer_box(ctx, Vector3(0.11, 2.18, 0.11), Vector3(lx_b, 1.09,  hd - 0.16), "wood_dark", 0.02)
		var n_st_b: int = maxi(4, int(round((counter_w + 0.24) / 0.34)))
		var sw_b: float = (counter_w + 0.24) / float(n_st_b)
		for si in range(n_st_b):
			var sx_b: float = cnt_cx - (counter_w + 0.24) * 0.5 + (float(si) + 0.5) * sw_b
			var r_b: String = str_a if (si % 2 == 0) else str_b
			add_chamfer_box(ctx, Vector3(sw_b, 0.09, d + 0.46), Vector3(sx_b, 2.42, 0.06), r_b, 0.018, Vector3(13.0, 0.0, 0.0))
			add_chamfer_box(ctx, Vector3(sw_b * 0.90, 0.20, 0.08), Vector3(sx_b, 2.18, hd + 0.26), r_b, 0.018)

		add_chamfer_box(ctx, Vector3(0.08, 0.08, 0.48), Vector3(-hw + 0.14, 2.02, hd + 0.08), "iron_dark", 0.01)
		_decl_v2().add_arch(
			ctx, 0.34, 0.20, 0.09, 0.09,
			Vector3(-hw + 0.14, 1.76, hd + 0.24), Vector3(0.0, 90.0, 0.0), "brass_gold", 8, 0.0, 180.0, false
		)
		out_lights.append({"mode": "night", "color": "#FFA84C", "energy": 1.25, "range": 5.2, "offset": [oven_cx, 1.56, hd + 0.24]})
		return

	elif gm == "pottery":
		# 【剪影 C · 高挑博古窑架与拉坯彩陶坊】: 左侧 2.42m 多格博古高塔 + 大体量车削双耳陶瓮/青瓷瓶 + 右侧低矮拉坯转盘桌 + 斜向遮阳布帆
		var tower_w: float = clampf(w * 0.54, 1.05, 1.85)
		var wheel_w: float = maxf(w - tower_w - 0.10, 0.72)
		var tw_cx: float = -hw + tower_w * 0.5
		var wh_cx: float = hw - wheel_w * 0.5

		# 左侧三层敞口博古窑木高架 (hollow_box + 分层隔板 + 大尺寸 lathe 陶罐群)
		_decl_v2().add_hollow_box(
			ctx, Vector3(tower_w, 2.18, d - 0.28), Vector3(tw_cx, 1.14, -0.08),
			Vector3.ZERO, "wood_dark", 0.10, 0.12, "+z", 0.02, "wood_cedar"
		)
		var jar_ramps: Array[String] = ["terracotta_pot", "wall_sage", "fabric_teal", "wall_cream", "fabric_ochre"]
		var shelf_ys: Array[float] = [0.20, 0.88, 1.54]
		for ti in range(3):
			var sy_p: float = shelf_ys[ti]
			if ti > 0:
				add_chamfer_box(ctx, Vector3(tower_w - 0.18, 0.08, d - 0.38), Vector3(tw_cx, sy_p, -0.06), wood_r, 0.015)
			ctx.add_surface_plane("kiln_tier_%d" % ti, sy_p + 0.04, tw_cx - tower_w * 0.42, tw_cx + tower_w * 0.42, -hd + 0.20, hd - 0.22)
			var n_jars: int = maxi(2, int(round((tower_w - 0.24) / 0.48)))
			for ji in range(n_jars):
				var jx: float = tw_cx - (tower_w - 0.34) * 0.5 + (float(ji) + 0.5) * ((tower_w - 0.34) / float(n_jars))
				var jr: String = jar_ramps[(ji * 2 + ti + rng.randi_range(0, 4)) % jar_ramps.size()]
				if (ji + ti) % 2 == 0:
					# 高挑细颈彩陶瓶 (0.48m = 7.7px 高!)
					_decl_v2().add_lathe(
						ctx, [Vector2(0.09, 0.0), Vector2(0.17, 0.18), Vector2(0.075, 0.36), Vector2(0.11, 0.46)],
						Vector3(jx, sy_p + 0.04, -0.04), Vector3.ZERO, jr, 10, 0.063, true
					)
				else:
					# 宽腹大陶瓮 (0.38m = 6.1px 宽!)
					_decl_v2().add_lathe(
						ctx, [Vector2(0.12, 0.0), Vector2(0.20, 0.16), Vector2(0.15, 0.32)],
						Vector3(jx, sy_p + 0.04, -0.04), Vector3.ZERO, jr, 10, 0.065, true
					)

		# 右侧低矮拉坯矮桌 + 转盘与正在塑形的湿陶胚瓮
		add_chamfer_box(ctx, Vector3(wheel_w, 0.72, d - 0.20), Vector3(wh_cx, 0.36, 0.06), wood_r, 0.025)
		ctx.add_surface_plane("wheel_table", 0.72, wh_cx - wheel_w * 0.45, wh_cx + wheel_w * 0.45, -hd + 0.18, hd - 0.12)
		add_tapered_limb(ctx, 0.24, 0.24, Vector3(wh_cx, 0.72, 0.08), Vector3(wh_cx, 0.79, 0.08), "stone_slate", 12)
		_decl_v2().add_lathe(
			ctx, [Vector2(0.11, 0.0), Vector2(0.19, 0.16), Vector2(0.13, 0.30), Vector2(0.16, 0.38)],
			Vector3(wh_cx, 0.79, 0.08), Vector3.ZERO, "terracotta_pot", 10, 0.063, true
		)

		# 非对称斜拉亚麻遮阳风帆 (左高 y=2.84m -> 右低 y=2.18m，一眼区别于水平对称摊篷!)
		add_tapered_limb(ctx, 0.065, 0.055, Vector3(hw - 0.14, 0.0, -hd + 0.18), Vector3(hw - 0.14, 2.22, -hd + 0.18), "wood_dark", 8)
		add_tapered_limb(ctx, 0.065, 0.055, Vector3(hw - 0.14, 0.0,  hd - 0.14), Vector3(hw - 0.14, 2.06,  hd - 0.14), "wood_dark", 8)
		add_tapered_limb(ctx, 0.065, 0.055, Vector3(-hw + 0.14, 2.20, 0.0), Vector3(-hw + 0.14, 2.86, 0.0), "wood_dark", 8)
		add_chamfer_box(
			ctx, Vector3(w + 0.34, 0.08, d + 0.42),
			Vector3(0.04, 2.52, 0.04), str_b, 0.02, Vector3(8.0, 0.0, -14.0)
		)
		add_chamfer_box(
			ctx, Vector3(w * 0.48, 0.07, d + 0.36),
			Vector3(-hw * 0.38, 2.66, 0.04), str_a, 0.018, Vector3(8.0, 0.0, -14.0)
		)
		_decl_v2().add_lathe(
			ctx, [Vector2(0.04, 0.0), Vector2(0.12, 0.10), Vector2(0.08, 0.22), Vector2(0.0, 0.25)],
			Vector3(wh_cx + 0.18, 1.76, hd + 0.04), Vector3.ZERO, "window_night", 8, 0.0, false, false, "", "glass", 0
		)
		out_lights.append({"mode": "night", "color": "#FFCA70", "energy": 1.10, "range": 4.8, "offset": [wh_cx + 0.18, 1.84, hd + 0.18]})
		return

	# 【剪影 D · 经典木轮条纹蓬车与旗杆杂货摊 (mixed)】
	add_chamfer_box(ctx, Vector3(w, 0.86, d - 0.16), Vector3(0.0, 0.64, 0.0), wood_r, 0.03)
	add_chamfer_box(ctx, Vector3(w + 0.14, 0.11, d + 0.08), Vector3(0.0, 1.11, 0.02), "wood_dark", 0.025)
	ctx.add_surface_plane("cart_counter", 1.165, -hw + 0.12, hw - 0.12, -hd + 0.16, hd - 0.10)
	for lx in [-hw + 0.16, hw - 0.16]:
		for lz in [-hd + 0.16, hd - 0.16]:
			add_chamfer_box(ctx, Vector3(0.13, 2.56, 0.13), Vector3(lx, 1.30, lz), "wood_dark", 0.02)
	add_tapered_limb(ctx, 0.36, 0.36, Vector3(-hw + 0.38, 0.36, hd - 0.04), Vector3(-hw + 0.38, 0.36, hd + 0.08), "wood_dark", 12)
	add_tapered_limb(ctx, 0.12, 0.12, Vector3(-hw + 0.38, 0.36, hd + 0.05), Vector3(-hw + 0.38, 0.36, hd + 0.12), "brass_gold", 8)

	# 右前高挑商会燕尾三角旗桅杆 (y = 3.06m)
	add_tapered_limb(ctx, 0.055, 0.045, Vector3(hw - 0.16, 2.48, hd - 0.16), Vector3(hw - 0.16, 3.08, hd - 0.16), "wood_dark", 6)
	_decl_v2().add_wedge_or_gable(
		ctx, Vector3(0.46, 0.24, 0.07), Vector3(hw + 0.08, 2.92, hd - 0.16),
		Vector3(0.0, 0.0, -90.0), str_a, false, "+z", 0.0
	)

	var n_stripes: int = maxi(5, int(round(w / 0.34)))
	var sw: float = (w + 0.32) / float(n_stripes)
	for si in range(n_stripes):
		var sx: float = -(w + 0.32) * 0.5 + (float(si) + 0.5) * sw
		var rmp: String = str_a if (si % 2 == 0) else str_b
		add_chamfer_box(ctx, Vector3(sw, 0.09, d + 0.54), Vector3(sx, 2.66, 0.08), rmp, 0.018, Vector3(14.0, 0.0, 0.0))
		add_chamfer_box(ctx, Vector3(sw * 0.92, 0.22, 0.08), Vector3(sx, 2.42, hd + 0.30), rmp, 0.02)

	add_tapered_limb(ctx, 0.12, 0.15, Vector3(hw - 0.28, 2.12, hd + 0.12), Vector3(hw - 0.28, 2.34, hd + 0.12), "window_night", 6, "glass", 0)
	out_lights.append({"mode": "night", "color": "#FFBE55", "energy": 1.15, "range": 5.0, "offset": [hw - 0.28, 2.15, hd + 0.22]})

	var n_crates: int = maxi(2, int(round(w / 0.82)))
	var crate_span: float = (w - 0.24) / float(n_crates)
	for ci in range(n_crates):
		var cx: float = -hw + 0.12 + (float(ci) + 0.5) * crate_span
		var cw: float = crate_span * 0.84
		_decl_v2().add_hollow_box(ctx, Vector3(cw, 0.22, 0.62), Vector3(cx, 1.26, 0.06), Vector3(8.0, rng.randf_range(-4.0, 4.0), 0.0), "wood_cedar", 0.065, 0.065, "+y")
		var g_roll: int = rng.randi_range(0, 2)
		if g_roll == 0:
			add_foliage_puff(ctx, Vector3(cw * 0.42, 0.18, 0.24), Vector3(cx, 1.42, 0.06), "foliage_meadow", "foliage", 2, cx * 2.3)
		elif g_roll == 1:
			add_foliage_puff(ctx, Vector3(0.18, 0.14, 0.16), Vector3(cx - 0.08, 1.40, 0.04), "roof_honey_thatch", "palette", 1, cx)
		else:
			_decl_v2().add_lathe(ctx, [Vector2(0.09, 0.0), Vector2(0.15, 0.15), Vector2(0.11, 0.28)], Vector3(cx, 1.32, 0.06), Vector3.ZERO, "fabric_teal", 8, 0.063, true)


# 3. 程序化自适应分格店铺凸窗 (mount: wall — 随 width_m 自动从 2 格窗平滑增殖至 3/4/5/6 格橱窗 + 条纹雨篷 + 花箱!)
static func _gen_shopfront_bay(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator, out_lights: Array) -> void:
	var w: float = clampf(float(p.get("width_m", 2.40)), 1.40, 4.80)
	var h: float = clampf(float(p.get("height_m", 1.86)), 1.35, 2.50)
	var frame_r: String = String(p.get("frame_ramp", "wood_dark"))
	var trim_r: String = String(p.get("trim_ramp", "wall_cream"))
	var awn_r: String = String(p.get("awning_ramp", "fabric_teal"))
	var hw: float = w * 0.5
	var hh: float = h * 0.5
	var cols: int = clampi(int(round(w / 0.72)), 2, 6)

	add_chamfer_box(ctx, Vector3(w, h, 0.26), Vector3(0.0, 0.0, 0.12), trim_r, 0.025)
	add_chamfer_box(ctx, Vector3(w + 0.18, 0.16, 0.42), Vector3(0.0, -hh - 0.06, 0.20), "stone_warm", 0.03)
	add_chamfer_box(ctx, Vector3(w - 0.20, h - 0.24, 0.08), Vector3(0.0, 0.0, 0.24), "window_night", 0.01, Vector3.ZERO, "glass", 1)

	var pane_w: float = (w - 0.16) / float(cols)
	for ci in range(cols + 1):
		var mx: float = -hw + 0.08 + float(ci) * pane_w
		add_chamfer_box(ctx, Vector3(0.08, h - 0.10, 0.12), Vector3(mx, 0.0, 0.26), frame_r, 0.015)
	add_chamfer_box(ctx, Vector3(w - 0.10, 0.08, 0.12), Vector3(0.0, 0.12, 0.26), frame_r, 0.015)

	if bool(p.get("has_awning", true)):
		var n_str: int = maxi(5, int(round(w / 0.34)))
		var sw: float = (w + 0.16) / float(n_str)
		for si in range(n_str):
			var sx: float = -(w + 0.16) * 0.5 + (float(si) + 0.5) * sw
			var rmp: String = awn_r if (si % 2 == 0) else "fabric_cream"
			add_chamfer_box(ctx, Vector3(sw, 0.08, 0.68), Vector3(sx, hh + 0.10, 0.34), rmp, 0.015, Vector3(22.0, 0.0, 0.0))
			add_chamfer_box(ctx, Vector3(sw * 0.92, 0.16, 0.06), Vector3(sx, hh - 0.08, 0.64), rmp, 0.015)

	if bool(p.get("has_flowerbox", true)):
		add_chamfer_box(ctx, Vector3(w - 0.24, 0.24, 0.28), Vector3(0.0, -hh - 0.18, 0.34), "terracotta_pot", 0.025)
		var flw_choices: Array[String] = ["fabric_coral", "roof_lavender", "foliage_flower", "fabric_ochre"]
		for ci in range(cols):
			var fx: float = -hw + 0.08 + (float(ci) + 0.5) * pane_w
			add_foliage_puff(ctx, Vector3(pane_w * 0.38, 0.15, 0.15), Vector3(fx, -hh - 0.02, 0.36), "foliage_meadow", "foliage", 2, fx * 2.7)
			var fc_r: String = flw_choices[rng.randi_range(0, flw_choices.size() - 1)]
			add_foliage_puff(ctx, Vector3(0.11, 0.10, 0.10), Vector3(fx, -hh + 0.06, 0.42), fc_r, "foliage", 1, fx * 5.1)

	out_lights.append({"mode": "night", "color": "#FFBE55", "energy": 0.95, "range": 5.0, "offset": [0.0, 0.10, 0.72]})


# 4. 程序化伸缩花箱阳台 (mount: wall — 随 width_m 自动排布雕花托架、车削栏杆立柱与错落外挂花箱!)
static func _gen_balcony_railing(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = clampf(float(p.get("width_m", 2.40)), 1.40, 4.80)
	var d: float = clampf(float(p.get("depth_m", 0.92)), 0.70, 1.35)
	var wood_r: String = String(p.get("wood_ramp", "wood_oak"))
	var post_r: String = String(p.get("post_ramp", "wood_dark"))
	var hw: float = w * 0.5

	add_chamfer_box(ctx, Vector3(w, 0.16, d), Vector3(0.0, 0.0, d * 0.5), wood_r, 0.025)
	var n_corbels: int = maxi(2, int(round(w / 0.95)) + 1)
	for ci in range(n_corbels):
		var cx: float = -hw + 0.14 + float(ci) * ((w - 0.28) / float(maxi(n_corbels - 1, 1)))
		add_chamfer_box(ctx, Vector3(0.14, 0.22, d * 0.80), Vector3(cx, -0.16, d * 0.42), post_r, 0.02, Vector3(-18.0, 0.0, 0.0))

	var n_posts: int = maxi(4, int(round(w / 0.36)) + 1)
	for pi in range(n_posts):
		var px: float = -hw + 0.08 + float(pi) * ((w - 0.16) / float(n_posts - 1))
		add_chamfer_box(ctx, Vector3(0.09, 0.86, 0.09), Vector3(px, 0.48, d - 0.08), post_r, 0.015)
	for side_s in [-1.0, 1.0]:
		var sx: float = side_s * (hw - 0.08)
		add_chamfer_box(ctx, Vector3(0.11, 0.88, 0.11), Vector3(sx, 0.48, 0.10), post_r, 0.018)
		add_chamfer_box(ctx, Vector3(0.12, 0.12, d - 0.06), Vector3(sx, 0.90, d * 0.5), wood_r, 0.02)
	add_chamfer_box(ctx, Vector3(w, 0.12, 0.14), Vector3(0.0, 0.90, d - 0.08), wood_r, 0.02)

	var n_boxes: int = maxi(1, int(round(w / 1.15)))
	var b_span: float = (w - 0.24) / float(n_boxes)
	var flw_ramps: Array[String] = ["fabric_coral", "roof_lavender", "foliage_flower", "wall_sky"]
	for bi in range(n_boxes):
		var bx: float = -hw + 0.12 + (float(bi) + 0.5) * b_span
		var bw: float = b_span * 0.78
		add_chamfer_box(ctx, Vector3(bw, 0.24, 0.26), Vector3(bx, 0.76, d + 0.06), "terracotta_pot", 0.025)
		add_foliage_puff(ctx, Vector3(bw * 0.44, 0.16, 0.15), Vector3(bx, 0.94, d + 0.08), "foliage_meadow", "foliage", 2, bx * 2.1)
		var fr: String = flw_ramps[rng.randi_range(0, flw_ramps.size() - 1)]
		add_foliage_puff(ctx, Vector3(0.14, 0.12, 0.12), Vector3(bx, 1.04, d + 0.12), fr, "foliage", 1, bx * 3.9)


# 5. 程序化多座软垫长椅 (随 width_m 自动从 1 座增殖到 2 座 / 3 座二头身零穿模 seat 锚点!)
static func _gen_cushioned_bench(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator) -> Array:
	var w: float = clampf(float(p.get("width_m", 2.50)), 1.25, 4.40)
	var d: float = clampf(float(p.get("depth_m", 1.04)), 0.84, 1.32)
	var wood_r: String = String(p.get("wood_ramp", "wood_oak"))
	var cush_r: String = String(p.get("cushion_ramp", "fabric_teal"))
	var hw: float = w * 0.5
	var hd: float = d * 0.5

	var leg_xs: Array[float] = [-hw + 0.14, hw - 0.14]
	if w >= 3.10:
		leg_xs.append(0.0)
	for lx in leg_xs:
		for lz in [-hd + 0.14, hd - 0.14]:
			add_tapered_limb(ctx, 0.055, 0.075, Vector3(lx, 0.0, lz), Vector3(lx, 0.54, lz), "wood_dark", 8)
	add_chamfer_box(ctx, Vector3(w, 0.14, d), Vector3(0.0, 0.56, 0.0), wood_r, 0.025)
	add_chamfer_box(ctx, Vector3(w - 0.08, 0.16, d - 0.08), Vector3(0.0, 0.68, 0.02), cush_r, 0.04)

	var n_seats: int = clampi(int(round(w / 1.28)), 1, 3)
	var seat_span: float = (w - 0.36) / float(n_seats)

	if bool(p.get("has_backrest", true)):
		add_chamfer_box(ctx, Vector3(w, 0.12, 0.12), Vector3(0.0, 1.38, -hd + 0.08), wood_r, 0.02)
		var n_slats: int = maxi(4, int(round(w / 0.34)))
		for si in range(n_slats):
			var sx: float = -hw + 0.12 + float(si) * ((w - 0.24) / float(maxi(n_slats - 1, 1)))
			add_chamfer_box(ctx, Vector3(0.09, 0.72, 0.07), Vector3(sx, 1.00, -hd + 0.08), wood_r, 0.015)
		var pillow_ramps: Array[String] = ["fabric_cream", "fabric_coral", "fabric_ochre", "wall_lavender"]
		for pi in range(n_seats):
			var px: float = -hw + 0.18 + (float(pi) + 0.5) * seat_span
			var pr: String = pillow_ramps[rng.randi_range(0, pillow_ramps.size() - 1)]
			add_chamfer_box(ctx, Vector3(minf(seat_span * 0.58, 0.62), 0.42, 0.18), Vector3(px, 0.96, -hd + 0.24), pr, 0.035, Vector3(12.0, 0.0, rng.randf_range(-6.0, 6.0)))

	var out_sockets: Array = []
	for si in range(n_seats):
		var sx: float = 0.0 if n_seats == 1 else (-hw + 0.18 + (float(si) + 0.5) * seat_span)
		out_sockets.append({"type": "seat", "offset": [snappedf(sx, 0.01), 0.73, 0.08], "facing_deg": 0.0})
	return out_sockets


# 6. 程序化花境木箱与攀藤架
static func _gen_planter_trellis(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = clampf(float(p.get("width_m", 2.10)), 1.00, 4.20)
	var d: float = clampf(float(p.get("depth_m", 0.76)), 0.56, 1.20)
	var h: float = clampf(float(p.get("height_m", 2.25)), 1.40, 3.00)
	var pot_r: String = String(p.get("pot_ramp", "terracotta_pot"))
	var flw_r: String = String(p.get("flower_ramp", "foliage_flower"))
	var hw: float = w * 0.5
	var hd: float = d * 0.5

	add_chamfer_box(ctx, Vector3(w, 0.54, d), Vector3(0.0, 0.27, 0.0), pot_r, 0.035)
	add_chamfer_box(ctx, Vector3(w + 0.10, 0.10, d + 0.10), Vector3(0.0, 0.54, 0.0), pot_r, 0.025)
	add_chamfer_box(ctx, Vector3(w - 0.16, 0.08, d - 0.16), Vector3(0.0, 0.56, 0.0), "wood_dark", 0.015)

	var n_tufts: int = maxi(2, int(round(w / 0.58)))
	var span: float = (w - 0.20) / float(n_tufts)
	for ti in range(n_tufts):
		var tx: float = -hw + 0.10 + (float(ti) + 0.5) * span
		add_foliage_puff(ctx, Vector3(span * 0.48, 0.26, d * 0.38), Vector3(tx, 0.76, 0.04), "foliage_meadow", "foliage", 2, tx * 2.5)
		add_foliage_puff(ctx, Vector3(0.14, 0.13, 0.13), Vector3(tx + rng.randf_range(-0.10, 0.10), 0.94, 0.14), flw_r, "foliage", 1, tx * 4.3)

	if bool(p.get("has_trellis", true)):
		for sx in [-hw + 0.10, hw - 0.10]:
			add_chamfer_box(ctx, Vector3(0.10, h - 0.45, 0.10), Vector3(sx, 0.45 + (h - 0.45) * 0.5, -hd + 0.10), "wood_dark", 0.018)
		add_chamfer_box(ctx, Vector3(w + 0.08, 0.11, 0.12), Vector3(0.0, h, -hd + 0.10), "wood_oak", 0.02)
		var n_lat: int = maxi(2, int(round(w / 0.52)))
		for li in range(n_lat):
			var lx: float = -hw + 0.22 + float(li) * ((w - 0.44) / float(maxi(n_lat - 1, 1)))
			add_chamfer_box(ctx, Vector3(0.06, h - 0.65, 0.05), Vector3(lx, 0.55 + (h - 0.65) * 0.5, -hd + 0.10), "wood_cedar", 0.01, Vector3(0.0, 0.0, 18.0))
			add_chamfer_box(ctx, Vector3(0.06, h - 0.65, 0.05), Vector3(lx, 0.55 + (h - 0.65) * 0.5, -hd + 0.10), "wood_cedar", 0.01, Vector3(0.0, 0.0, -18.0))
			if rng.randf() < 0.80:
				var vy: float = rng.randf_range(1.15, h - 0.28)
				add_foliage_puff(ctx, Vector3(0.24, 0.22, 0.14), Vector3(lx, vy, -hd + 0.15), "foliage_meadow", "foliage", 2, vy * 3.1)
				add_foliage_puff(ctx, Vector3(0.12, 0.12, 0.11), Vector3(lx, vy + 0.06, -hd + 0.24), flw_r, "foliage", 1, vy * 5.7)


# 7. 程序化伸缩紫藤木构花廊
static func _gen_pergola_walk(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = clampf(float(p.get("width_m", 3.20)), 2.20, 5.40)
	var d: float = clampf(float(p.get("depth_m", 1.65)), 1.20, 3.60)
	var h: float = clampf(float(p.get("height_m", 3.28)), 3.05, 3.80)
	var flw_r: String = String(p.get("flower_ramp", "roof_lavender"))
	var hw: float = w * 0.5 - 0.22
	var hd: float = d * 0.5 - 0.18

	for sx in [-hw, hw]:
		for sz in [-hd, hd]:
			add_chamfer_box(ctx, Vector3(0.36, 0.32, 0.36), Vector3(sx, 0.16, sz), "stone_warm", 0.035)
			add_chamfer_box(ctx, Vector3(0.20, h - 0.30, 0.20), Vector3(sx, 0.30 + (h - 0.30) * 0.5, sz), "wood_dark", 0.025)
	for sx_c in [-w * 0.5 + 0.18, w * 0.5 - 0.18]:
		for sz_c in [-hd, hd]:
			ctx.add_collider_box(Vector3(0.34, h, 0.34), Vector3(sx_c, h * 0.5, sz_c), Vector3.ZERO, 1)
	ctx.add_collider_box(Vector3(w + 0.24, 0.36, d + 0.36), Vector3(0.0, h + 0.14, 0.0), Vector3.ZERO, 1)
	for sz in [-hd, hd]:
		add_chamfer_box(ctx, Vector3(w + 0.24, 0.20, 0.18), Vector3(0.0, h, sz), "wood_oak", 0.025)

	var n_raf: int = maxi(5, int(round(w / 0.48)) + 1)
	for ri in range(n_raf):
		var rx: float = -w * 0.5 + float(ri) * (w / float(n_raf - 1))
		add_chamfer_box(ctx, Vector3(0.12, 0.14, d + 0.36), Vector3(rx, h + 0.16, 0.0), "wood_cedar", 0.02)
		if ri % 2 == 0 or rng.randf() < 0.55:
			add_foliage_puff(ctx, Vector3(0.42, 0.22, d * 0.38), Vector3(rx, h + 0.34, rng.randf_range(-0.18, 0.18)), "foliage_meadow", "foliage", 2, rx * 1.9)
			var drop_l: float = rng.randf_range(0.28, 0.46)
			add_foliage_puff(ctx, Vector3(0.16, drop_l, 0.16), Vector3(rx, h - drop_l * 0.45, hd + 0.06), flw_r, "foliage", 1, rx * 3.7)


# 8. 程序化伸缩桌旗盛宴长桌 (is_surface_host: true)
static func _gen_long_table(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = clampf(float(p.get("width_m", 2.60)), 1.50, 4.80)
	var d: float = clampf(float(p.get("depth_m", 1.28)), 0.95, 1.75)
	var h: float = clampf(float(p.get("height_m", 1.18)), 0.85, 1.38)
	var wood_r: String = String(p.get("wood_ramp", "wood_oak"))
	var cloth_r: String = String(p.get("cloth_ramp", "fabric_cream"))
	var hw: float = w * 0.5
	var hd: float = d * 0.5

	var leg_xs: Array[float] = [-hw + 0.18, hw - 0.18]
	if w >= 3.30:
		leg_xs.append(0.0)
	for lx in leg_xs:
		for lz in [-hd + 0.18, hd - 0.18]:
			add_tapered_limb(ctx, 0.06, 0.085, Vector3(lx, 0.0, lz), Vector3(lx, h - 0.10, lz), "wood_dark", 8)
	add_chamfer_box(ctx, Vector3(w, 0.12, d), Vector3(0.0, h - 0.06, 0.0), wood_r, 0.025)
	add_chamfer_box(ctx, Vector3(w * 0.82, 0.04, d + 0.08), Vector3(0.0, h - 0.01, 0.0), cloth_r, 0.015)
	ctx.add_surface_plane("tier_0", h + 0.01, -hw * 0.92, hw * 0.92, -(hd + 0.04) * 0.92, (hd + 0.04) * 0.92)

	if bool(p.get("auto_tableware", true)):
		var n_sets: int = maxi(2, int(round(w / 0.95)))
		var span: float = (w - 0.36) / float(n_sets)
		for si in range(n_sets):
			var sx: float = -hw + 0.18 + (float(si) + 0.5) * span
			add_tapered_limb(ctx, 0.18, 0.19, Vector3(sx, h + 0.01, 0.24), Vector3(sx, h + 0.05, 0.24), "fabric_cream", 10)
			if si % 2 == 0:
				var pr: String = "fabric_coral" if rng.randf() < 0.5 else "roof_honey_thatch"
				add_foliage_puff(ctx, Vector3(0.09, 0.06, 0.09), Vector3(sx, h + 0.09, 0.24), pr, "palette", 1, sx)
		add_tapered_limb(ctx, 0.07, 0.05, Vector3(0.0, h + 0.01, -0.08), Vector3(0.0, h + 0.26, -0.08), "brass_gold", 8)
		add_foliage_puff(ctx, Vector3(0.045, 0.07, 0.045), Vector3(0.0, h + 0.32, -0.08), "window_night", "glass", 0, 1.0)


# 9. 开放式 JSON 几何原语拼装器 (供玩家与 BYO Coding Agent 零代码拼装任意全新 3D 像素资产!)
static func _gen_primitive_assembly(ctx: BuildCtx, prims: Array) -> void:
	var count_emitted: int = 0
	for pv in prims:
		if count_emitted >= MAX_PRIMITIVES_PER_BLUEPRINT:
			break
		if not (pv is Dictionary):
			continue
		var pd: Dictionary = pv
		var kind: String = String(pd.get("kind", pd.get("type", "chamfer_box")))
		var rmp: String = String(pd.get("ramp", "wood_oak"))
		var raw_slot: String = String(pd.get("slot", "palette"))
		var slot_k: String = raw_slot if raw_slot in ["palette", "glass", "foliage"] else "palette"
		var step_c: int = clampi(int(pd.get("step_col", 2)), 0, 4)

		if kind == "chamfer_box" or kind == "box":
			var sz_v: Vector3 = _safe_vec3(pd.get("size", [0.5, 0.5, 0.5]), Vector3(0.5, 0.5, 0.5), 0.035, 16.0)
			var pos_v: Vector3 = _safe_vec3(pd.get("pos", [0.0, 0.25, 0.0]), Vector3(0.0, 0.25, 0.0), -20.0, 20.0)
			var rot_v: Vector3 = _safe_vec3(pd.get("rot_deg", [0.0, 0.0, 0.0]), Vector3.ZERO, -360.0, 360.0)
			var bev: float = 0.0 if kind == "box" else _safe_float(pd.get("bevel", 0.025), 0.025, 0.0, 0.35)
			add_chamfer_box(ctx, sz_v, pos_v, rmp, bev, rot_v, slot_k, step_c)
			count_emitted += 1
		elif kind in ["limb", "tapered_limb", "cylinder"]:
			var p0_v: Vector3 = _safe_vec3(pd.get("p0", pd.get("from", [0.0, 0.0, 0.0])), Vector3.ZERO, -20.0, 20.0)
			var p1_v: Vector3 = _safe_vec3(pd.get("p1", pd.get("to", [0.0, 1.0, 0.0])), Vector3(0.0, 1.0, 0.0), -20.0, 20.0)
			if p0_v.distance_to(p1_v) >= 0.02:
				var def_r: Variant = pd.get("radius", 0.15)
				var rb_v: float = _safe_float(pd.get("r_bot", pd.get("r0", pd.get("r_bottom", def_r))), 0.15, 0.012, 8.0)
				var rt_v: float = _safe_float(pd.get("r_top", pd.get("r1", def_r)), 0.15, 0.008, 8.0)
				add_tapered_limb(
					ctx,
					rb_v,
					rt_v,
					p0_v,
					p1_v,
					rmp,
					clampi(int(pd.get("sides", 8)), 4, 14),
					slot_k,
					step_c
				)
				count_emitted += 1
		elif kind in ["puff", "foliage", "foliage_puff"]:
			var rad_v: Vector3 = _safe_vec3(pd.get("radii", pd.get("size", [0.3, 0.25, 0.3])), Vector3(0.3, 0.25, 0.3), 0.04, 8.0)
			var c_v: Vector3 = _safe_vec3(pd.get("pos", [0.0, 0.5, 0.0]), Vector3(0.0, 0.5, 0.0), -20.0, 20.0)
			add_foliage_puff(ctx, rad_v, c_v, rmp, slot_k, step_c, _safe_float(pd.get("phase", c_v.x * 2.3), 0.0, -100.0, 100.0))
			count_emitted += 1
		elif kind in ["soft_cloud_puff", "cloud"]:
			var rad_c: Vector3 = _safe_vec3(pd.get("radii", pd.get("size", [0.35, 0.28, 0.35])), Vector3(0.35, 0.28, 0.35), 0.04, 8.0)
			var c_c: Vector3 = _safe_vec3(pd.get("pos", [0.0, 0.5, 0.0]), Vector3(0.0, 0.5, 0.0), -20.0, 20.0)
			add_soft_cloud_puff(ctx, rad_c, c_c, rmp, slot_k, step_c, _safe_float(pd.get("phase", c_c.x * 2.1), 0.0, -100.0, 100.0))
			count_emitted += 1
		elif kind == "prism_xy":
			var pts_v: Variant = pd.get("pts", [])
			if pts_v is Array and (pts_v as Array).size() >= 3:
				var zb_v: float = _safe_float(pd.get("z0", -0.5), -0.5, -20.0, 20.0)
				var zf_v: float = _safe_float(pd.get("z1", 0.5), 0.5, -20.0, 20.0)
				add_prism_xy(ctx, pts_v as Array, zb_v, zf_v, rmp, slot_k, step_c)
				count_emitted += 1


# 10. 砂岩拱门与微开双扇厚木门 (真复合碰撞盒: 左右石柱+斜向半开门扇均属 Layer 1 实体阻挡，正中留出真实物理门缝供角色穿行与狙击 LOS 视线穿过!)
static func _gen_arch_double_doors(ctx: BuildCtx, p: Dictionary) -> void:
	var w: float = clampf(float(p.get("width_m", 3.60)), 2.60, 5.40)
	var h: float = clampf(float(p.get("height_m", 3.45)), 2.80, 4.40)
	var d: float = clampf(float(p.get("depth_m", 0.64)), 0.42, 1.10)
	var open_angle: float = clampf(float(p.get("door_angle_deg", 58.0)), 0.0, 82.0)
	var stone_r: String = String(p.get("stone_ramp", "stone_warm"))
	var wall_r: String = String(p.get("wall_ramp", "wall_butter"))
	var wood_r: String = String(p.get("wood_ramp", "wood_cedar"))
	var iron_r: String = String(p.get("iron_ramp", "iron_dark"))

	var pillar_w: float = 0.48
	var clear_w: float = maxf(w - pillar_w * 2.0, 1.64)
	var door_h: float = h - 0.82
	var lintel_h: float = h - door_h

	# 左右砂岩门墩柱与隅石
	for side_s in [-1.0, 1.0]:
		var px: float = side_s * (clear_w * 0.5 + pillar_w * 0.5)
		add_chamfer_box(ctx, Vector3(pillar_w, h, d), Vector3(px, h * 0.5, 0.0), wall_r, 0.03)
		add_chamfer_box(ctx, Vector3(pillar_w + 0.10, 0.34, d + 0.10), Vector3(px, 0.17, 0.0), stone_r, 0.025)
		add_chamfer_box(ctx, Vector3(pillar_w + 0.08, 0.22, d + 0.08), Vector3(px, door_h, 0.0), stone_r, 0.02)
		ctx.add_collider_box(Vector3(pillar_w, h, d), Vector3(px, h * 0.5, 0.0), Vector3.ZERO, 1)

	# 顶部过梁拱楣与红陶压顶 (Layer 1 仅在 y >= door_h 处阻挡，下方通行无碍!)
	add_chamfer_box(ctx, Vector3(w + 0.16, lintel_h, d + 0.06), Vector3(0.0, door_h + lintel_h * 0.5, 0.0), wall_r, 0.03)
	add_chamfer_box(ctx, Vector3(w + 0.28, 0.18, d + 0.18), Vector3(0.0, h + 0.06, 0.0), "terracotta_pot", 0.025)
	add_chamfer_box(ctx, Vector3(0.46, 0.38, d + 0.14), Vector3(0.0, door_h + 0.14, 0.0), stone_r, 0.025)
	ctx.add_collider_box(Vector3(clear_w, lintel_h + 0.16, d), Vector3(0.0, door_h + (lintel_h + 0.16) * 0.5, 0.0), Vector3.ZERO, 1)

	# 左右两扇包铁钉厚木门 (敞开态保证两扇门碰撞体之间通行净空 >= 0.64m，支持导航胶囊顺畅穿门!)
	var is_open_door: bool = open_angle > 8.0
	var eff_open_deg: float = maxf(open_angle, 56.0) if is_open_door else open_angle
	var leaf_w: float = (clear_w * 0.40) if is_open_door else (clear_w * 0.49)
	var leaf_t: float = 0.11
	var rad: float = deg_to_rad(eff_open_deg)
	for side_i in [-1, 1]:
		var s: float = float(side_i)
		var hinge_x: float = s * (clear_w * 0.5 - 0.02)
		var yaw_deg: float = -s * eff_open_deg
		var cx: float = hinge_x - s * cos(rad) * (leaf_w * 0.5)
		var cz: float = sin(rad) * (leaf_w * 0.5)
		add_chamfer_box(ctx, Vector3(leaf_w, door_h - 0.06, leaf_t), Vector3(cx, (door_h - 0.06) * 0.5, cz), wood_r, 0.02, Vector3(0.0, yaw_deg, 0.0))
		add_chamfer_box(ctx, Vector3(leaf_w * 0.92, 0.14, leaf_t + 0.03), Vector3(cx, door_h * 0.28, cz), iron_r, 0.012, Vector3(0.0, yaw_deg, 0.0))
		add_chamfer_box(ctx, Vector3(leaf_w * 0.92, 0.14, leaf_t + 0.03), Vector3(cx, door_h * 0.74, cz), iron_r, 0.012, Vector3(0.0, yaw_deg, 0.0))
		ctx.add_collider_box(Vector3(leaf_w, door_h, leaf_t), Vector3(cx, door_h * 0.5, cz), Vector3(0.0, yaw_deg, 0.0), 1)


# 11. 阶梯可攀爬战术/集市木箱组 (每个子木箱同时具备 Layer 1 侧向掩体阻挡 + Layer 4 顶面可行走攀爬碰撞体，如 Dust2 Xbox 垫箱与 A/B 包点箱群!)
static func _gen_tactical_crate_stack(ctx: BuildCtx, p: Dictionary) -> void:
	var mode: String = String(p.get("stack_mode", "triple_stack"))
	var wood_a: String = String(p.get("wood_ramp", "wood_oak"))
	var wood_b: String = String(p.get("trim_ramp", "wood_dark"))
	var band_r: String = String(p.get("band_ramp", "roof_moss_green"))

	var boxes: Array[Dictionary] = []
	if mode == "xbox_boost":
		boxes = [
			{"sz": Vector3(1.36, 1.24, 1.36), "c": Vector3(-0.22, 0.62, 0.0), "r": wood_a},
			{"sz": Vector3(0.92, 0.64, 1.16), "c": Vector3(0.88, 0.32, 0.06), "r": "fabric_ochre"}
		]
	elif mode == "twin_cover":
		boxes = [
			{"sz": Vector3(1.28, 1.18, 1.24), "c": Vector3(-0.66, 0.59, 0.0), "r": wood_a},
			{"sz": Vector3(1.18, 0.96, 1.18), "c": Vector3(0.62, 0.48, 0.12), "r": "wood_cedar"}
		]
	else:
		boxes = [
			{"sz": Vector3(1.34, 1.22, 1.32), "c": Vector3(-0.68, 0.61, -0.10), "r": wood_a},
			{"sz": Vector3(1.28, 1.22, 1.28), "c": Vector3(0.66, 0.61, 0.06), "r": "wood_cedar"},
			{"sz": Vector3(1.18, 1.08, 1.16), "c": Vector3(-0.08, 1.22 + 0.54, -0.04), "r": wood_a},
			{"sz": Vector3(0.96, 0.62, 0.98), "c": Vector3(0.18, 0.31, 0.96), "r": "fabric_ochre"}
		]

	for bd in boxes:
		var sz: Vector3 = bd["sz"]
		var ctr: Vector3 = bd["c"]
		var rmp: String = String(bd["r"])
		add_chamfer_box(ctx, sz, ctr, rmp, 0.03)
		# 木箱十字加强边框与军需色带条
		add_chamfer_box(ctx, Vector3(sz.x + 0.04, 0.11, sz.z + 0.04), Vector3(ctr.x, ctr.y + sz.y * 0.5 - 0.07, ctr.z), wood_b, 0.015)
		add_chamfer_box(ctx, Vector3(sz.x + 0.04, 0.11, sz.z + 0.04), Vector3(ctr.x, ctr.y - sz.y * 0.5 + 0.07, ctr.z), wood_b, 0.015)
		add_chamfer_box(ctx, Vector3(sz.x + 0.05, 0.14, sz.z * 0.42), Vector3(ctr.x, ctr.y + 0.08, ctr.z), band_r, 0.012)
		ctx.add_collider_box(sz, ctr, Vector3.ZERO, 1 | 4)
	if mode == "triple_stack":
		var tarp_r: String = String(p.get("tarp_ramp", "terracotta_pot"))
		add_chamfer_box(ctx, Vector3(1.26, 0.12, 1.24), Vector3(-0.08, 2.34, -0.04), tarp_r, 0.03)
		add_chamfer_box(ctx, Vector3(1.28, 0.34, 0.10), Vector3(-0.08, 2.16, 0.56), tarp_r, 0.02)
		add_chamfer_box(ctx, Vector3(0.10, 0.34, 1.26), Vector3(-0.69, 2.16, -0.04), tarp_r, 0.02)


# 12. 地面喷漆战术包点/区域标线 (Layer 8 可穿过扁平地表标线，绘出醒目的 3D 像素红陶框圈与立体像素字母 A / B!)
static func _gen_bombsite_pad_marker(ctx: BuildCtx, p: Dictionary) -> void:
	var w: float = clampf(float(p.get("width_m", 3.40)), 2.0, 5.2)
	var d: float = clampf(float(p.get("depth_m", 3.40)), 2.0, 5.2)
	var letter: String = String(p.get("site_letter", "A")).to_upper()
	var paint_r: String = String(p.get("paint_ramp", "roof_berry_red"))
	var base_r: String = String(p.get("base_ramp", "stone_warm"))

	var hw: float = w * 0.5
	var hd: float = d * 0.5
	add_chamfer_box(ctx, Vector3(w - 0.02, 0.04, d - 0.02), Vector3(0.0, 0.02, 0.0), base_r, 0.01)
	var bt: float = 0.18
	add_chamfer_box(ctx, Vector3(w, 0.055, bt), Vector3(0.0, 0.03, -hd + bt * 0.5), paint_r, 0.008)
	add_chamfer_box(ctx, Vector3(w, 0.055, bt), Vector3(0.0, 0.03, hd - bt * 0.5), paint_r, 0.008)
	add_chamfer_box(ctx, Vector3(bt, 0.055, d), Vector3(-hw + bt * 0.5, 0.03, 0.0), paint_r, 0.008)
	add_chamfer_box(ctx, Vector3(bt, 0.055, d), Vector3(hw - bt * 0.5, 0.03, 0.0), paint_r, 0.008)

	if letter == "B":
		add_chamfer_box(ctx, Vector3(0.24, 0.065, 1.56), Vector3(-0.46, 0.038, 0.0), paint_r, 0.008)
		add_chamfer_box(ctx, Vector3(0.86, 0.065, 0.22), Vector3(-0.08, 0.038, -0.67), paint_r, 0.008)
		add_chamfer_box(ctx, Vector3(0.82, 0.065, 0.22), Vector3(-0.10, 0.038, 0.0), paint_r, 0.008)
		add_chamfer_box(ctx, Vector3(0.86, 0.065, 0.22), Vector3(-0.08, 0.038, 0.67), paint_r, 0.008)
		add_chamfer_box(ctx, Vector3(0.24, 0.065, 0.56), Vector3(0.36, 0.038, -0.34), paint_r, 0.008)
		add_chamfer_box(ctx, Vector3(0.24, 0.065, 0.56), Vector3(0.36, 0.038, 0.34), paint_r, 0.008)
	else:
		add_chamfer_box(ctx, Vector3(0.25, 0.065, 1.64), Vector3(-0.34, 0.038, 0.02), paint_r, 0.008, Vector3(0.0, -16.0, 0.0))
		add_chamfer_box(ctx, Vector3(0.25, 0.065, 1.64), Vector3(0.34, 0.038, 0.02), paint_r, 0.008, Vector3(0.0, 16.0, 0.0))
		add_chamfer_box(ctx, Vector3(0.78, 0.065, 0.22), Vector3(0.0, 0.038, 0.22), paint_r, 0.008)

	ctx.add_collider_box(Vector3(w, 0.08, d), Vector3(0.0, 0.04, 0.0), Vector3.ZERO, 8)


# 13. 弧形叠筑沙袋矮掩体 (Layer 1 半身掩体高 1.02m：阻挡地面移动与低姿弹道，同时允许站姿视线越过观察!)
static func _gen_sandbag_barricade(ctx: BuildCtx, p: Dictionary) -> void:
	var w: float = clampf(float(p.get("width_m", 2.50)), 1.4, 4.2)
	var bag_r: String = String(p.get("bag_ramp", "fabric_ochre"))
	var alt_r: String = String(p.get("alt_ramp", "wall_butter"))
	var rows: int = 3
	var cols: int = maxi(3, int(round(w / 0.68)))
	var bag_w: float = w / float(cols)
	for ri in range(rows):
		var by: float = 0.17 + float(ri) * 0.31
		var stagger: float = (bag_w * 0.28) if (ri % 2 == 1) else 0.0
		for ci in range(cols):
			var bx: float = -w * 0.5 + (float(ci) + 0.5) * bag_w + stagger * (0.5 if ci < cols - 1 else -0.5)
			var bz: float = -absf(bx / maxf(w * 0.5, 0.5)) * 0.18
			var rmp: String = bag_r if ((ri + ci) % 2 == 0) else alt_r
			add_foliage_puff(ctx, Vector3(bag_w * 0.56, 0.18, 0.28), Vector3(bx, by, bz), rmp, "palette", 2, float(ri * 5 + ci))
	ctx.add_collider_box(Vector3(w, 1.02, 0.62), Vector3(0.0, 0.51, -0.06), Vector3.ZERO, 1)


# 14. 棱纹钢制货运集装箱 (Dust2 A大道经典斜放蓝色集装箱 / 港口工业通用，Layer 1 | 4 实体掩体+箱顶可行走)
static func _gen_shipping_container(ctx: BuildCtx, p: Dictionary) -> void:
	var w: float = clampf(float(p.get("width_m", 4.50)), 3.0, 6.8)
	var d: float = clampf(float(p.get("depth_m", 2.28)), 1.8, 3.0)
	var h: float = clampf(float(p.get("height_m", 2.42)), 2.0, 3.0)
	var body_r: String = String(p.get("body_ramp", "wall_sky"))
	var frame_r: String = String(p.get("frame_ramp", "fabric_navy"))
	var bar_r: String = String(p.get("bar_ramp", "iron_dark"))

	# 箱盖独占高度 h 的顶面，箱身收进箱盖内部，保持可行走高度与碰撞盒一致。
	var rail_h := 0.16
	var body_h := h - rail_h * 0.5
	add_chamfer_box(ctx, Vector3(w, body_h, d), Vector3(0.0, body_h * 0.5, 0.0), body_r, 0.03)
	# 四角重型钢梁框与顶底边梁
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			add_chamfer_box(ctx, Vector3(0.18, h + 0.04, 0.18), Vector3(sx * (hw - 0.06), h * 0.5, sz * (hd - 0.06)), frame_r, 0.02)
	for sy_y in [0.10, h - rail_h * 0.5]:
		add_chamfer_box(ctx, Vector3(w + 0.04, rail_h, d + 0.04), Vector3(0.0, sy_y, 0.0), frame_r, 0.02)
	# 两侧竖向波纹钢板肋条
	var n_ribs: int = maxi(6, int(round(w / 0.42)))
	var rib_span: float = (w - 0.52) / float(n_ribs)
	for ri in range(n_ribs):
		var rx: float = -hw + 0.26 + (float(ri) + 0.5) * rib_span
		for sz_r in [-1.0, 1.0]:
			add_chamfer_box(ctx, Vector3(rib_span * 0.46, h - 0.36, 0.08), Vector3(rx, h * 0.5, sz_r * (hd + 0.02)), frame_r, 0.012)
	# 两端集装箱双开门竖向锁杆与警示铭牌
	for ex_s in [-1.0, 1.0]:
		for bz in [-0.36, -0.14, 0.14, 0.36]:
			add_chamfer_box(ctx, Vector3(0.07, h - 0.28, 0.07), Vector3(ex_s * (hw + 0.03), h * 0.5, bz), bar_r, 0.01)
		add_chamfer_box(ctx, Vector3(0.08, 0.26, 0.42), Vector3(ex_s * (hw + 0.025), h * 0.68, -0.64), "wall_butter", 0.01)

	ctx.add_collider_box(Vector3(w, h, d), Vector3(0.0, h * 0.5, 0.0), Vector3.ZERO, 1 | 4)


# 15. 摩洛哥砂岩街巷围墙与破窗墙 (支持 solid 实体街墙 / b_window_breach B包点狗洞破窗复合碰撞体 / arcade_arch 穿行拱墙)
static func _gen_compound_wall_segment(ctx: BuildCtx, p: Dictionary) -> void:
	var w: float = clampf(float(p.get("width_m", 3.60)), 1.4, 12.0)
	var h: float = clampf(float(p.get("height_m", 3.25)), 1.8, 4.6)
	var d: float = clampf(float(p.get("depth_m", 0.58)), 0.36, 1.1)
	var mode: String = String(p.get("wall_mode", "solid"))
	var wall_r: String = String(p.get("wall_ramp", "wall_cream"))
	var stone_r: String = String(p.get("stone_ramp", "fabric_ochre"))
	var cap_r: String = String(p.get("cap_ramp", "terracotta_pot"))
	var hw: float = w * 0.5

	if mode == "b_window_breach":
		var open_w: float = clampf(w * 0.40, 1.25, 1.75)
		var pier_w: float = maxf((w - open_w) * 0.5, 0.45)
		var sill_h: float = 0.96
		var open_top: float = minf(h - 0.62, 2.52)
		var lintel_h: float = maxf(h - open_top, 0.48)
		var pier_cx: float = open_w * 0.5 + pier_w * 0.5
		for s_p in [-1.0, 1.0]:
			add_chamfer_box(ctx, Vector3(pier_w, h, d), Vector3(s_p * pier_cx, h * 0.5, 0.0), wall_r, 0.025)
			add_chamfer_box(ctx, Vector3(pier_w + 0.06, 0.42, d + 0.06), Vector3(s_p * pier_cx, 0.21, 0.0), stone_r, 0.02)
			ctx.add_collider_box(Vector3(pier_w, h, d), Vector3(s_p * pier_cx, h * 0.5, 0.0), Vector3.ZERO, 1)
		# 狗洞窗台矮墙 (Layer 1 | 4，高 0.96m：既阻挡平走又允许站姿 LOS 对枪视线穿过!)
		add_chamfer_box(ctx, Vector3(open_w + 0.04, sill_h, d), Vector3(0.0, sill_h * 0.5, 0.0), wall_r, 0.02)
		add_chamfer_box(ctx, Vector3(open_w + 0.16, 0.14, d + 0.12), Vector3(0.0, sill_h - 0.04, 0.0), stone_r, 0.02)
		ctx.add_collider_box(Vector3(open_w, sill_h, d), Vector3(0.0, sill_h * 0.5, 0.0), Vector3.ZERO, 1 | 4)
		# 顶部拱梁与红陶压顶
		add_chamfer_box(ctx, Vector3(open_w + 0.08, lintel_h, d), Vector3(0.0, open_top + lintel_h * 0.5, 0.0), wall_r, 0.02)
		add_chamfer_box(ctx, Vector3(w + 0.14, 0.16, d + 0.12), Vector3(0.0, h + 0.05, 0.0), cap_r, 0.02)
		ctx.add_collider_box(Vector3(open_w, lintel_h + 0.16, d), Vector3(0.0, open_top + (lintel_h + 0.16) * 0.5, 0.0), Vector3.ZERO, 1)
		return

	if mode == "arcade_arch":
		var arch_w: float = clampf(w * 0.52, 1.45, w - 0.95)
		var col_w: float = maxf((w - arch_w) * 0.5, 0.45)
		var arch_h: float = minf(h - 0.68, 2.48)
		var top_h: float = maxf(h - arch_h, 0.52)
		var col_cx: float = arch_w * 0.5 + col_w * 0.5
		for s_c in [-1.0, 1.0]:
			add_chamfer_box(ctx, Vector3(col_w, h, d), Vector3(s_c * col_cx, h * 0.5, 0.0), wall_r, 0.025)
			add_chamfer_box(ctx, Vector3(col_w + 0.08, 0.36, d + 0.08), Vector3(s_c * col_cx, 0.18, 0.0), stone_r, 0.02)
			ctx.add_collider_box(Vector3(col_w, h, d), Vector3(s_c * col_cx, h * 0.5, 0.0), Vector3.ZERO, 1)
		add_chamfer_box(ctx, Vector3(arch_w + 0.08, top_h, d), Vector3(0.0, arch_h + top_h * 0.5, 0.0), wall_r, 0.02)
		add_chamfer_box(ctx, Vector3(w + 0.14, 0.16, d + 0.12), Vector3(0.0, h + 0.05, 0.0), cap_r, 0.02)
		ctx.add_collider_box(Vector3(arch_w, top_h + 0.16, d), Vector3(0.0, arch_h + (top_h + 0.16) * 0.5, 0.0), Vector3.ZERO, 1)
		return

	# 默认连续砂岩街垣实体墙
	add_chamfer_box(ctx, Vector3(w, h, d), Vector3(0.0, h * 0.5, 0.0), wall_r, 0.025)
	add_chamfer_box(ctx, Vector3(w + 0.06, 0.44, d + 0.06), Vector3(0.0, 0.22, 0.0), stone_r, 0.02)
	add_chamfer_box(ctx, Vector3(w + 0.14, 0.16, d + 0.12), Vector3(0.0, h + 0.05, 0.0), cap_r, 0.02)
	var n_pil: int = maxi(2, int(round(w / 2.6)) + 1)
	for pi in range(n_pil):
		var px: float = -hw + 0.20 + float(pi) * ((w - 0.40) / float(maxi(n_pil - 1, 1)))
		add_chamfer_box(ctx, Vector3(0.28, h + 0.02, d + 0.10), Vector3(px, h * 0.5, 0.0), stone_r, 0.02)
	# 剥落灰泥露出的古砂砖肌理块
	if w >= 2.4:
		add_chamfer_box(ctx, Vector3(0.56, 0.22, d + 0.05), Vector3(-w * 0.18, h * 0.46, 0.0), stone_r, 0.015)
		add_chamfer_box(ctx, Vector3(0.42, 0.18, d + 0.05), Vector3(w * 0.22, h * 0.64, 0.0), stone_r, 0.015)
	ctx.add_collider_box(Vector3(w, h, d), Vector3(0.0, h * 0.5, 0.0), Vector3.ZERO, 1)


# 16. 大漠海枣椰子树 (弯曲环纹树干 + 7 羽垂弧棕榈叶冠 + 金黄椰枣串，Dust2 天际线灵魂标志!)
static func _gen_desert_palm_tree(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var h: float = clampf(float(p.get("height_m", 4.65)), 3.2, 6.4)
	var lean_x: float = float(p.get("lean_x", 0.52))
	var frond_r: String = String(p.get("frond_ramp", "foliage_meadow"))
	var trunk_a: String = "wood_cedar"
	var trunk_b: String = "fabric_ochre"

	var segs: int = 6
	var prev_pt: Vector3 = Vector3.ZERO
	var top_pt: Vector3 = Vector3(lean_x, h, 0.08)
	for si in range(1, segs + 1):
		var t: float = float(si) / float(segs)
		var cur_pt: Vector3 = Vector3(lean_x * t * t, h * t, 0.12 * sin(t * PI * 0.8))
		var rb: float = lerpf(0.26, 0.14, float(si - 1) / float(segs))
		var rt: float = lerpf(0.26, 0.13, t)
		var tr_rmp: String = trunk_a if (si % 2 == 0) else trunk_b
		add_tapered_limb(ctx, rb, rt, prev_pt, cur_pt, tr_rmp, 7)
		prev_pt = cur_pt
		top_pt = cur_pt

	# 树冠基座与金黄海枣果串
	add_foliage_puff(ctx, Vector3(0.32, 0.24, 0.32), top_pt + Vector3(0.0, 0.06, 0.0), "wood_dark", "palette", 2, 1.1)
	for di in range(3):
		var da: float = TAU * float(di) / 3.0 + 0.4
		add_foliage_puff(ctx, Vector3(0.14, 0.18, 0.14), top_pt + Vector3(cos(da) * 0.26, -0.12, sin(da) * 0.26), "roof_honey_thatch", "palette", 1, float(di))

	# 7 支放射垂弧羽状棕榈大叶
	var n_fronds: int = 7
	for fi in range(n_fronds):
		var ang: float = TAU * float(fi) / float(n_fronds) + rng.randf_range(-0.14, 0.14)
		var dir_xz: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
		var f_len: float = rng.randf_range(1.42, 1.78)
		for step_i in range(4):
			var sf: float = float(step_i + 1) / 4.0
			var arch_y: float = sin(sf * PI * 0.76) * 0.38 - sf * sf * 0.52
			var fp: Vector3 = top_pt + dir_xz * (f_len * sf * 0.82) + Vector3(0.0, 0.16 + arch_y, 0.0)
			var rad_w: float = lerpf(0.56, 0.32, sf)
			var rmp_f: String = frond_r if (step_i < 3) else "roof_moss_green"
			add_foliage_puff(ctx, Vector3(rad_w, 0.22, rad_w * 0.92), fp, rmp_f, "foliage", 2, float(fi * 4 + step_i))

	ctx.add_collider_box(Vector3(0.56, h * 0.78, 0.56), Vector3(lean_x * 0.35, h * 0.39, 0.0), Vector3.ZERO, 1)


# 17. 战术铁皮油桶组 (Dust2 A大道 / 鹅位 / B门经典蓝锈双色棱圈铁油桶掩体)
static func _gen_desert_barrel_cluster(ctx: BuildCtx, p: Dictionary) -> void:
	var b1_r: String = String(p.get("barrel_a_ramp", "fabric_navy"))
	var b2_r: String = String(p.get("barrel_b_ramp", "terracotta_pot"))
	var specs: Array[Dictionary] = [
		{"p": Vector3(-0.34, 0.0, 0.04), "h": 1.04, "rad": 0.33, "rmp": b1_r},
		{"p": Vector3(0.36, 0.0, -0.14), "h": 1.02, "rad": 0.32, "rmp": b2_r}
	]
	for sd in specs:
		var bp: Vector3 = sd["p"]
		var bh: float = float(sd["h"])
		var br: float = float(sd["rad"])
		var rmp: String = String(sd["rmp"])
		add_tapered_limb(ctx, br, br, bp, bp + Vector3(0.0, bh, 0.0), rmp, 10)
		for ry in [0.06, bh * 0.36, bh * 0.68, bh - 0.05]:
			add_tapered_limb(ctx, br + 0.025, br + 0.025, bp + Vector3(0.0, ry - 0.03, 0.0), bp + Vector3(0.0, ry + 0.03, 0.0), "iron_dark", 10)
	add_chamfer_box(ctx, Vector3(0.56, 0.48, 0.52), Vector3(0.10, 0.24, 0.38), "wood_oak", 0.02)
	ctx.add_collider_box(Vector3(1.42, 1.06, 1.12), Vector3(0.0, 0.53, 0.08), Vector3.ZERO, 1)


# 18. r21 · 模块化室内隔断墙族 (支持 solid 全高护墙隔断 / arch_doorway 可穿行圆拱门洞隔断 / glass_lattice 木格花窗半透隔断 / half_counter 吧台矮隔墙)
static func _gen_interior_partition(ctx: BuildCtx, p: Dictionary, _rng: RandomNumberGenerator) -> void:
	var mode: String = String(p.get("partition_mode", "solid"))
	var w: float = clampf(float(p.get("width_m", 2.60)), 1.20, 6.40)
	var h: float = clampf(float(p.get("height_m", 3.05)), 0.95, 4.40)
	var d: float = clampf(float(p.get("depth_m", 0.28)), 0.20, 0.68)
	var wall_r: String = String(p.get("wall_ramp", "wall_cream"))
	var dado_r: String = String(p.get("dado_ramp", "wood_oak"))
	var trim_r: String = String(p.get("trim_ramp", "wood_dark"))
	var top_r: String = String(p.get("counter_ramp", "stone_warm"))
	var hw: float = w * 0.5

	if mode == "half_counter":
		var ch: float = clampf(h, 1.02, 1.28)
		var base_d: float = clampf(d * 0.64, 0.24, 0.36)
		var top_d: float = maxf(d, 0.46)
		# 实木踢脚线 + 双面凹凸框格护墙柜身 + 悬挑实木/暖石吧台台面
		add_chamfer_box(ctx, Vector3(w + 0.04, 0.16, base_d + 0.06), Vector3(0.0, 0.08, 0.0), trim_r, 0.018)
		add_chamfer_box(ctx, Vector3(w, ch - 0.24, base_d), Vector3(0.0, 0.16 + (ch - 0.24) * 0.5, 0.0), dado_r, 0.02)
		var n_pan: int = maxi(2, int(round(w / 0.85)))
		var pan_step: float = (w - 0.16) / float(n_pan)
		for pi in range(n_pan + 1):
			var px: float = -hw + 0.08 + float(pi) * pan_step
			add_chamfer_box(ctx, Vector3(0.11, ch - 0.26, base_d + 0.05), Vector3(px, 0.16 + (ch - 0.26) * 0.5, 0.0), dado_r, 0.015)
			if pi == 0 or pi == n_pan:
				add_chamfer_box(ctx, Vector3(0.15, ch - 0.08, base_d + 0.07), Vector3(px, (ch - 0.08) * 0.5, 0.0), trim_r, 0.018)
		# 台面下方木牛腿托架 + 顶部宽吧台面 (Layer 1 | 4: 阻挡步行穿过，同时允许在台面磁吸摆放茶具/台灯/花瓶!)
		for bi in range(n_pan + 1):
			var bx: float = -hw + 0.12 + float(bi) * ((w - 0.24) / float(maxi(n_pan, 1)))
			add_chamfer_box(ctx, Vector3(0.10, 0.18, top_d - 0.06), Vector3(bx, ch - 0.17, 0.0), trim_r, 0.015)
		add_chamfer_box(ctx, Vector3(w + 0.12, 0.10, top_d), Vector3(0.0, ch - 0.05, 0.0), top_r, 0.022)
		add_chamfer_box(ctx, Vector3(w + 0.14, 0.04, top_d + 0.02), Vector3(0.0, ch - 0.10, 0.0), trim_r, 0.01)
		ctx.add_collider_box(Vector3(w + 0.08, ch, top_d), Vector3(0.0, ch * 0.5, 0.0), Vector3.ZERO, 1 | 4)
		return

	var dado_h: float = clampf(h * 0.38, 1.08, 1.48)

	if mode == "arch_doorway":
		var door_w: float = clampf(w * 0.44, 1.34, minf(1.76, w - 0.92))
		var wing_w: float = maxf((w - door_w) * 0.5, 0.44)
		var door_h: float = clampf(h - 0.82, 2.18, 2.48)
		var lintel_h: float = maxf(h - door_h, 0.46)
		var wing_cx: float = door_w * 0.5 + wing_w * 0.5

		# 左右双翼护墙隔断柱体 (Layer 1 | 2: 实体阻挡 + 双面支持挂壁灯/挂画!)
		for side_s in [-1.0, 1.0]:
			var cx_w: float = side_s * wing_cx
			add_chamfer_box(ctx, Vector3(wing_w + 0.04, 0.18, d + 0.06), Vector3(cx_w, 0.09, 0.0), trim_r, 0.018)
			add_chamfer_box(ctx, Vector3(wing_w, dado_h - 0.18, d), Vector3(cx_w, 0.18 + (dado_h - 0.18) * 0.5, 0.0), dado_r, 0.02)
			add_chamfer_box(ctx, Vector3(wing_w + 0.06, 0.12, d + 0.08), Vector3(cx_w, dado_h, 0.0), trim_r, 0.016)
			add_chamfer_box(ctx, Vector3(wing_w, h - dado_h, d), Vector3(cx_w, dado_h + (h - dado_h) * 0.5, 0.0), wall_r, 0.02)
			# 外端收口木立柱 + 门框立梃
			var outer_x: float = side_s * (hw - 0.07)
			var jamb_x: float = side_s * (door_w * 0.5 + 0.06)
			add_chamfer_box(ctx, Vector3(0.15, h + 0.04, d + 0.08), Vector3(outer_x, h * 0.5, 0.0), trim_r, 0.018)
			add_chamfer_box(ctx, Vector3(0.13, door_h + 0.08, d + 0.08), Vector3(jamb_x, (door_h + 0.08) * 0.5, 0.0), trim_r, 0.018)
			# 拱角弧形斜撑木托肩 (Spandrel Arch Corbels, 高于 1.88m 不影响角色 1.32m 寻路净空!)
			add_chamfer_box(ctx, Vector3(0.28, 0.22, d + 0.06), Vector3(side_s * (door_w * 0.5 - 0.10), door_h - 0.10, 0.0), trim_r, 0.02, Vector3(0.0, 0.0, side_s * 32.0))
			ctx.add_collider_box(Vector3(wing_w, h, d + 0.04), Vector3(cx_w, h * 0.5, 0.0), Vector3.ZERO, 1 | 2)

		# 门洞上方过梁墙体与贯通顶檐线 (底部留出 door_w × door_h 纯净可穿行通道!)
		add_chamfer_box(ctx, Vector3(door_w + 0.06, lintel_h, d), Vector3(0.0, door_h + lintel_h * 0.5, 0.0), wall_r, 0.02)
		add_chamfer_box(ctx, Vector3(door_w + 0.16, 0.14, d + 0.08), Vector3(0.0, door_h + 0.04, 0.0), trim_r, 0.018)
		add_chamfer_box(ctx, Vector3(w + 0.12, 0.18, d + 0.10), Vector3(0.0, h + 0.05, 0.0), trim_r, 0.02)
		ctx.add_collider_box(Vector3(door_w, lintel_h + 0.14, d + 0.04), Vector3(0.0, door_h + (lintel_h + 0.14) * 0.5, 0.0), Vector3.ZERO, 1)
		return

	if mode == "glass_lattice":
		var sill_y: float = clampf(dado_h, 1.06, 1.32)
		var top_beam_h: float = 0.22
		var glass_h: float = maxf(h - sill_y - top_beam_h, 0.95)
		var glass_cy: float = sill_y + glass_h * 0.5

		# 下半实木护墙底座
		add_chamfer_box(ctx, Vector3(w + 0.04, 0.18, d + 0.06), Vector3(0.0, 0.09, 0.0), trim_r, 0.018)
		add_chamfer_box(ctx, Vector3(w, sill_y - 0.18, d), Vector3(0.0, 0.18 + (sill_y - 0.18) * 0.5, 0.0), dado_r, 0.02)
		add_chamfer_box(ctx, Vector3(w + 0.08, 0.13, d + 0.08), Vector3(0.0, sill_y, 0.0), trim_r, 0.018)

		# 上半暖光毛玻璃芯板 + 精细木格花窗棂条
		add_chamfer_box(ctx, Vector3(w - 0.22, glass_h - 0.08, 0.07), Vector3(0.0, glass_cy, 0.0), "window_day", 0.01, Vector3.ZERO, "glass", 1)
		var n_cols: int = clampi(int(round(w / 0.58)), 3, 9)
		var col_step: float = (w - 0.16) / float(n_cols)
		for ci in range(n_cols + 1):
			var mx: float = -hw + 0.08 + float(ci) * col_step
			var bar_w: float = 0.14 if (ci == 0 or ci == n_cols) else 0.075
			var bar_d: float = (d + 0.06) if (ci == 0 or ci == n_cols) else 0.12
			add_chamfer_box(ctx, Vector3(bar_w, glass_h + 0.04, bar_d), Vector3(mx, glass_cy, 0.0), trim_r, 0.015)
		for ri_y in [sill_y + glass_h * 0.34, sill_y + glass_h * 0.68]:
			add_chamfer_box(ctx, Vector3(w - 0.16, 0.07, 0.12), Vector3(0.0, ri_y, 0.0), trim_r, 0.014)

		add_chamfer_box(ctx, Vector3(w + 0.10, top_beam_h, d + 0.08), Vector3(0.0, h - top_beam_h * 0.5 + 0.04, 0.0), trim_r, 0.02)
		ctx.add_collider_box(Vector3(w, h, d + 0.04), Vector3(0.0, h * 0.5, 0.0), Vector3.ZERO, 1)
		return

	# 默认 solid: 全高双面凹凸框格护墙隔断墙 (Layer 1 | 2: 双面均可直接磁吸挂画/挂壁灯/挂书架!)
	add_chamfer_box(ctx, Vector3(w + 0.04, 0.18, d + 0.06), Vector3(0.0, 0.09, 0.0), trim_r, 0.018)
	add_chamfer_box(ctx, Vector3(w - 0.04, dado_h - 0.18, d), Vector3(0.0, 0.18 + (dado_h - 0.18) * 0.5, 0.0), dado_r, 0.02)
	add_chamfer_box(ctx, Vector3(w + 0.06, 0.13, d + 0.08), Vector3(0.0, dado_h, 0.0), trim_r, 0.018)
	add_chamfer_box(ctx, Vector3(w - 0.04, h - dado_h, d), Vector3(0.0, dado_h + (h - dado_h) * 0.5, 0.0), wall_r, 0.02)
	add_chamfer_box(ctx, Vector3(w + 0.04, 0.08, d + 0.05), Vector3(0.0, dado_h + (h - dado_h) * 0.74, 0.0), trim_r, 0.014)
	add_chamfer_box(ctx, Vector3(w + 0.12, 0.18, d + 0.10), Vector3(0.0, h + 0.05, 0.0), trim_r, 0.02)

	var n_st: int = maxi(2, int(round(w / 0.92)))
	var st_step: float = (w - 0.16) / float(n_st)
	for si in range(n_st + 1):
		var sx: float = -hw + 0.08 + float(si) * st_step
		add_chamfer_box(ctx, Vector3(0.12, dado_h - 0.22, d + 0.05), Vector3(sx, 0.18 + (dado_h - 0.22) * 0.5, 0.0), dado_r, 0.015)
		if si == 0 or si == n_st:
			add_chamfer_box(ctx, Vector3(0.16, h + 0.04, d + 0.08), Vector3(sx, h * 0.5, 0.0), trim_r, 0.018)

	ctx.add_collider_box(Vector3(w, h, d + 0.04), Vector3(0.0, h * 0.5, 0.0), Vector3.ZERO, 1 | 2)


# 19. r21 · 程序化百变四格室内采光木窗 (mount: wall — 支持任意墙面动态开窗与伸缩开孔，实时驱动三维丁达尔光束与四格阳斑!)
static func _gen_indoor_daylight_window(ctx: BuildCtx, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = clampf(float(p.get("width_m", 2.20)), 1.25, 4.20)
	var h: float = clampf(float(p.get("height_m", 1.92)), 1.30, 2.60)
	var frame_r: String = String(p.get("frame_ramp", "wood_dark"))
	var sill_r: String = String(p.get("sill_ramp", "wood_oak"))
	var curtain_r: String = String(p.get("curtain_ramp", "fabric_cream"))
	var hw: float = w * 0.5
	var hh: float = h * 0.5

	# 外框护套、厚实窗台挑板与窗楣顶帽
	add_chamfer_box(ctx, Vector3(w + 0.14, h + 0.12, 0.14), Vector3(0.0, 0.0, 0.07), frame_r, 0.02)
	add_chamfer_box(ctx, Vector3(w + 0.30, 0.14, 0.31), Vector3(0.0, -hh - 0.05, 0.165), sill_r, 0.022)
	add_chamfer_box(ctx, Vector3(w + 0.26, 0.14, 0.24), Vector3(0.0, hh + 0.06, 0.12), frame_r, 0.02)

	# 通透晴空发光玻璃面 (glass 槽位 sky 模式，在暗墙上亦能呈现明亮通透的天光窗景)
	add_chamfer_box(ctx, Vector3(w - 0.16, h - 0.16, 0.08), Vector3(0.0, 0.0, 0.12), "window_day", 0.01, Vector3.ZERO, "glass", 0)

	# 自适应分列十字木窗棂
	var cols: int = clampi(int(round(w / 0.88)), 2, 5)
	var pane_w: float = (w - 0.16) / float(cols)
	for ci in range(cols + 1):
		var mx: float = -hw + 0.08 + float(ci) * pane_w
		add_chamfer_box(ctx, Vector3(0.085, h - 0.06, 0.12), Vector3(mx, 0.0, 0.15), frame_r, 0.015)
	add_chamfer_box(ctx, Vector3(w - 0.10, 0.085, 0.12), Vector3(0.0, 0.08, 0.15), frame_r, 0.015)

	# 双侧柔和束腰布艺窗帘与挂杆
	if bool(p.get("has_curtains", true)):
		add_tapered_limb(ctx, 0.04, 0.04, Vector3(-hw - 0.22, hh + 0.18, 0.24), Vector3(hw + 0.22, hh + 0.18, 0.24), frame_r, 8)
		var cw: float = clampf(w * 0.18, 0.26, 0.48)
		for cs in [-1.0, 1.0]:
			var cx_c: float = cs * (hw - cw * 0.30 + 0.06)
			add_chamfer_box(ctx, Vector3(cw, h * 0.56, 0.14), Vector3(cx_c, hh * 0.44, 0.24), curtain_r, 0.025, Vector3(0.0, 0.0, -cs * 4.0))
			add_chamfer_box(ctx, Vector3(cw * 0.82, 0.10, 0.14), Vector3(cs * (hw - cw * 0.22 + 0.06), -0.08, 0.26), "fabric_ochre", 0.018)
			add_chamfer_box(ctx, Vector3(cw * 0.94, h * 0.48, 0.13), Vector3(cs * (hw - cw * 0.24 + 0.06), -hh * 0.54, 0.23), curtain_r, 0.025, Vector3(0.0, 0.0, cs * 5.0))

	# 窗台小陶盆香草花球 (Z 深度收进 0.155±0.06m < 0.232m，闭合室内窗帘时绝不穿模外露!)
	if bool(p.get("has_sill_pot", true)):
		var pot_x: float = rng.randf_range(-hw * 0.35, hw * 0.35)
		add_tapered_limb(ctx, 0.048, 0.062, Vector3(pot_x, -hh + 0.02, 0.152), Vector3(pot_x, -hh + 0.19, 0.152), "terracotta_pot", 8)
		add_foliage_puff(ctx, Vector3(0.13, 0.12, 0.058), Vector3(pot_x, -hh + 0.27, 0.152), "foliage_meadow", "foliage", 2, pot_x * 3.1)
		var flw_r: String = "fabric_coral" if rng.randf() < 0.5 else "roof_lavender"
		add_foliage_puff(ctx, Vector3(0.075, 0.075, 0.045), Vector3(pot_x + 0.035, -hh + 0.35, 0.158), flw_r, "foliage", 1, pot_x * 5.7)


# 20. r33 · 匠心木工手作工作台 (厚拼橡木屠夫台面 + 铸铁双导杆木工台虎钳 + 洞洞板挂锯/羊角锤/扳手/扁凿 + 摊开工程蓝图 + 木槌角尺 + 底层原木与红铁皮工具箱)
static func _gen_diy_workbench(ctx: BuildCtx, p: Dictionary, _rng: RandomNumberGenerator) -> void:
	var top_r: String = String(p.get("top_ramp", "wood_oak"))
	var frame_r: String = String(p.get("frame_ramp", "wood_dark"))
	var accent_r: String = String(p.get("accent_wood_ramp", "wood_cedar"))
	var box_r: String = String(p.get("toolbox_ramp", "roof_berry_red"))

	# 1. 四角包铁垫脚 (minY == 0.000) + 粗壮胡桃木榫卯立柱 (y: 0.06..0.92m)
	for sx in [-0.78, 0.78]:
		for sz in [-0.31, 0.31]:
			add_chamfer_box(ctx, Vector3(0.16, 0.06, 0.16), Vector3(sx, 0.03, sz), "iron_dark", 0.010, Vector3.ZERO, "palette", 2)
			add_chamfer_box(ctx, Vector3(0.136, 0.86, 0.136), Vector3(sx, 0.49, sz), frame_r, 0.016, Vector3.ZERO, "palette", 1)
		# 前立面外露橡木双榫销
		for ty in [0.805, 0.865]:
			add_chamfer_box(ctx, Vector3(0.036, 0.036, 0.032), Vector3(sx, ty, 0.390), top_r, 0.006, Vector3.ZERO, "palette", 0)

	# 上层围裙横枨与下层承重横枨 (严格收于立柱内侧 [-0.712..0.712] / [-0.242..0.242]，零共面重叠)
	for sz in [-0.31, 0.31]:
		add_chamfer_box(ctx, Vector3(1.424, 0.13, 0.084), Vector3(0.0, 0.835, sz), accent_r, 0.014, Vector3.ZERO, "palette", 2)
		add_chamfer_box(ctx, Vector3(1.424, 0.076, 0.072), Vector3(0.0, 0.228, sz), accent_r, 0.012, Vector3.ZERO, "palette", 2)
	for sx in [-0.78, 0.78]:
		add_chamfer_box(ctx, Vector3(0.084, 0.13, 0.484), Vector3(sx, 0.835, 0.0), accent_r, 0.014, Vector3.ZERO, "palette", 2)
		add_chamfer_box(ctx, Vector3(0.084, 0.076, 0.484), Vector3(sx, 0.228, 0.0), accent_r, 0.012, Vector3.ZERO, "palette", 2)

	# 底层格栅储木隔板 (6 根前后通长格栅木条，y: 0.266..0.306m)
	for si in range(6):
		var slat_x: float = -0.575 + float(si) * 0.23
		add_chamfer_box(ctx, Vector3(0.185, 0.040, 0.66), Vector3(slat_x, 0.286, 0.0), top_r, 0.010, Vector3.ZERO, "palette", 2)

	# 2. 底层收纳叙事：左侧备料木板与切面原木 + 右侧经典红铁皮折顶工具箱
	add_chamfer_box(ctx, Vector3(0.58, 0.050, 0.20), Vector3(-0.36, 0.331, 0.10), accent_r, 0.010, Vector3(0.0, 3.0, 0.0), "palette", 1)
	add_chamfer_box(ctx, Vector3(0.54, 0.046, 0.18), Vector3(-0.35, 0.382, 0.09), top_r, 0.010, Vector3(0.0, -5.0, 0.0), "palette", 0)
	for lz in [-0.09, -0.22]:
		add_tapered_limb(ctx, 0.060, 0.058, Vector3(-0.63, 0.366, lz), Vector3(-0.09, 0.366, lz), frame_r, 8, "palette", 2)
		add_tapered_limb(ctx, 0.042, 0.042, Vector3(-0.638, 0.366, lz), Vector3(-0.620, 0.366, lz), "wall_butter", 8, "palette", 0)
		add_tapered_limb(ctx, 0.041, 0.041, Vector3(-0.100, 0.366, lz), Vector3(-0.082, 0.366, lz), "wall_butter", 8, "palette", 0)
	add_tapered_limb(ctx, 0.054, 0.052, Vector3(-0.60, 0.458, -0.155), Vector3(-0.12, 0.458, -0.155), accent_r, 8, "palette", 2)
	add_tapered_limb(ctx, 0.037, 0.037, Vector3(-0.608, 0.458, -0.155), Vector3(-0.590, 0.458, -0.155), "wall_cream", 8, "palette", 0)
	add_tapered_limb(ctx, 0.036, 0.036, Vector3(-0.130, 0.458, -0.155), Vector3(-0.112, 0.458, -0.155), "wall_cream", 8, "palette", 0)

	# 右侧红铁皮折顶木工工具箱 (rot_y = -8 deg)
	var tb_rot := Vector3(0.0, -8.0, 0.0)
	var tb_basis := Basis.from_euler(Vector3(0.0, deg_to_rad(-8.0), 0.0))
	var tb_ctr := Vector3(0.39, 0.394, 0.03)
	add_chamfer_box(ctx, Vector3(0.48, 0.175, 0.25), tb_ctr, box_r, 0.016, tb_rot, "palette", 1)
	add_chamfer_box(ctx, Vector3(0.504, 0.076, 0.272), tb_ctr + Vector3(0.0, 0.124, 0.0), "fabric_coral", 0.026, tb_rot, "palette", 1)
	for hx_tb in [-0.11, 0.11]:
		add_chamfer_box(ctx, Vector3(0.034, 0.044, 0.036), tb_ctr + tb_basis * Vector3(hx_tb, 0.174, 0.0), "iron_dark", 0.006, tb_rot, "palette", 2)
	add_chamfer_box(ctx, Vector3(0.26, 0.034, 0.040), tb_ctr + Vector3(0.0, 0.204, 0.0), "iron_dark", 0.008, tb_rot, "palette", 1)
	add_chamfer_box(ctx, Vector3(0.068, 0.074, 0.032), tb_ctr + tb_basis * Vector3(0.0, 0.076, 0.132), "brass_gold", 0.006, tb_rot, "palette", 0)

	# 3. 厚拼橡木屠夫工作台面 (y: 0.920..1.040m) + 后侧下沉工具槽 + 两端胡桃木防翘封边 + 包角铁件
	add_chamfer_box(ctx, Vector3(1.64, 0.120, 0.274), Vector3(0.0, 0.980, 0.275), top_r, 0.015, Vector3.ZERO, "palette", 1)
	add_chamfer_box(ctx, Vector3(1.64, 0.120, 0.274), Vector3(0.0, 0.980, 0.000), top_r, 0.015, Vector3.ZERO, "palette", 0)
	add_chamfer_box(ctx, Vector3(1.64, 0.092, 0.236), Vector3(0.0, 0.966, -0.256), accent_r, 0.010, Vector3.ZERO, "palette", 2)
	add_chamfer_box(ctx, Vector3(1.64, 0.126, 0.056), Vector3(0.0, 0.983, -0.403), top_r, 0.012, Vector3.ZERO, "palette", 1)
	for side_x in [-1.0, 1.0]:
		var ex: float = side_x * 0.875
		add_chamfer_box(ctx, Vector3(0.110, 0.128, 0.872), Vector3(ex, 0.982, -0.005), frame_r, 0.018, Vector3.ZERO, "palette", 1)
		add_chamfer_box(ctx, Vector3(0.124, 0.102, 0.032), Vector3(ex, 0.982, 0.436), "iron_dark", 0.006, Vector3.ZERO, "palette", 2)
		add_chamfer_box(ctx, Vector3(0.034, 0.034, 0.022), Vector3(ex, 0.982, 0.454), "brass_gold", 0.004, Vector3.ZERO, "palette", 0)
	# 台面前排木工方榫孔 (Bench Dog Holes)
	for dog_x in [-0.62, -0.24, 0.06]:
		add_chamfer_box(ctx, Vector3(0.046, 0.024, 0.046), Vector3(dog_x, 1.036, 0.315), frame_r, 0.004, Vector3.ZERO, "palette", 4)
	# 后侧凹槽内的木工铅笔与圆木榫条
	add_tapered_limb(ctx, 0.015, 0.015, Vector3(-0.34, 1.028, -0.26), Vector3(-0.08, 1.028, -0.25), "fabric_ochre", 6, "palette", 0)
	add_tapered_limb(ctx, 0.018, 0.018, Vector3(0.05, 1.030, -0.27), Vector3(0.32, 1.030, -0.25), top_r, 6, "palette", 0)

	# 4. 前缘左侧铸铁双导杆木工台虎钳 (Front Carpenter's Bench Vise — 工作台第一视觉锚点!)
	var vx: float = -0.52
	add_chamfer_box(ctx, Vector3(0.34, 0.114, 0.042), Vector3(vx, 0.955, 0.428), "iron_dark", 0.008, Vector3.ZERO, "palette", 2)
	for gx in [vx - 0.11, vx + 0.11]:
		add_tapered_limb(ctx, 0.019, 0.019, Vector3(gx, 0.955, 0.436), Vector3(gx, 0.955, 0.560), "stone_slate", 8, "palette", 0)
	add_tapered_limb(ctx, 0.028, 0.028, Vector3(vx, 0.955, 0.436), Vector3(vx, 0.955, 0.574), "stone_slate", 8, "palette", 1)
	add_chamfer_box(ctx, Vector3(0.35, 0.124, 0.034), Vector3(vx, 0.962, 0.506), accent_r, 0.008, Vector3.ZERO, "palette", 1)
	add_chamfer_box(ctx, Vector3(0.38, 0.136, 0.046), Vector3(vx, 0.962, 0.548), "iron_dark", 0.014, Vector3.ZERO, "palette", 1)
	add_tapered_limb(ctx, 0.044, 0.040, Vector3(vx, 0.955, 0.566), Vector3(vx, 0.955, 0.614), "brass_gold", 8, "palette", 0)
	var h_dir := Vector3(cos(0.49), sin(0.49), 0.0)
	var h_c := Vector3(vx, 0.955, 0.594)
	var hp0 := h_c - h_dir * 0.14
	var hp1 := h_c + h_dir * 0.14
	add_tapered_limb(ctx, 0.019, 0.019, hp0, hp1, top_r, 8, "palette", 0)
	add_tapered_limb(ctx, 0.027, 0.025, hp0 - h_dir * 0.028, hp0 + h_dir * 0.006, frame_r, 8, "palette", 1)
	add_tapered_limb(ctx, 0.025, 0.027, hp1 - h_dir * 0.006, hp1 + h_dir * 0.028, frame_r, 8, "palette", 1)

	# 5. 实木框洞洞板工具背架 (y: 1.04..1.86m, z ≈ -0.39m) + 悬挂立体手锯、羊角锤、开口扳手与扁凿
	for sx in [-0.855, 0.855]:
		add_chamfer_box(ctx, Vector3(0.106, 0.78, 0.096), Vector3(sx, 1.430, -0.392), frame_r, 0.014, Vector3.ZERO, "palette", 1)
	add_chamfer_box(ctx, Vector3(1.604, 0.068, 0.082), Vector3(0.0, 1.115, -0.392), top_r, 0.010, Vector3.ZERO, "palette", 1)
	add_chamfer_box(ctx, Vector3(1.604, 0.072, 0.082), Vector3(0.0, 1.774, -0.392), top_r, 0.010, Vector3.ZERO, "palette", 1)
	add_chamfer_box(ctx, Vector3(1.88, 0.052, 0.168), Vector3(0.0, 1.838, -0.365), accent_r, 0.012, Vector3.ZERO, "palette", 1)
	add_chamfer_box(ctx, Vector3(1.604, 0.586, 0.044), Vector3(0.0, 1.444, -0.400), "wood_drift", 0.006, Vector3.ZERO, "palette", 0)
	# 洞洞板阵列暗色圆孔栓点
	for py_hole in [1.28, 1.44, 1.60]:
		for hi in range(9):
			var hx_hole: float = -0.68 + float(hi) * 0.17
			add_chamfer_box(ctx, Vector3(0.026, 0.026, 0.022), Vector3(hx_hole, py_hole, -0.373), frame_r, 0.003, Vector3.ZERO, "palette", 4)

	# 5a. 左侧悬挂：木工手锯 (D 型木握柄 + 亮钢锥形锯身 + 立体锯齿)
	add_tapered_limb(ctx, 0.017, 0.015, Vector3(-0.55, 1.67, -0.382), Vector3(-0.55, 1.67, -0.300), "brass_gold", 6, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.15, 0.040, 0.042), Vector3(-0.54, 1.685, -0.332), accent_r, 0.008, Vector3(0.0, 0.0, -8.0), "palette", 1)
	add_chamfer_box(ctx, Vector3(0.15, 0.038, 0.042), Vector3(-0.55, 1.565, -0.332), accent_r, 0.008, Vector3(0.0, 0.0, -8.0), "palette", 1)
	add_chamfer_box(ctx, Vector3(0.042, 0.125, 0.046), Vector3(-0.605, 1.625, -0.332), accent_r, 0.008, Vector3(0.0, 0.0, -8.0), "palette", 2)
	add_chamfer_box(ctx, Vector3(0.036, 0.125, 0.038), Vector3(-0.485, 1.622, -0.332), accent_r, 0.006, Vector3(0.0, 0.0, -8.0), "palette", 1)
	add_prism_xy(ctx, [
		Vector2(-0.595, 1.555),
		Vector2(-0.470, 1.572),
		Vector2(-0.425, 1.195),
		Vector2(-0.510, 1.185),
	], -0.344, -0.320, "stone_slate", "palette", 0)
	for ti in range(4):
		var ty0: float = 1.52 - float(ti) * 0.082
		var tx0: float = -0.468 + float(ti) * 0.011
		add_prism_xy(ctx, [
			Vector2(tx0 - 0.012, ty0),
			Vector2(tx0 + 0.034, ty0 - 0.034),
			Vector2(tx0 - 0.006, ty0 - 0.068),
		], -0.339, -0.325, "iron_dark", "palette", 1)

	# 5b. 中央悬挂：木柄羊角锤 (白蜡木锤柄 + 锻铁锤身 + 亮钢锤面 + 弧形起钉羊角)
	for hpx in [-0.06, 0.03]:
		add_tapered_limb(ctx, 0.016, 0.014, Vector3(hpx, 1.565, -0.382), Vector3(hpx, 1.565, -0.302), "brass_gold", 6, "palette", 0)
	add_tapered_limb(ctx, 0.028, 0.021, Vector3(-0.015, 1.215, -0.332), Vector3(-0.015, 1.655, -0.332), top_r, 8, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.15, 0.072, 0.064), Vector3(-0.01, 1.612, -0.332), "iron_dark", 0.012, Vector3.ZERO, "palette", 1)
	add_tapered_limb(ctx, 0.033, 0.038, Vector3(0.055, 1.612, -0.332), Vector3(0.130, 1.612, -0.332), "stone_slate", 8, "palette", 0)
	add_prism_xy(ctx, [
		Vector2(-0.080, 1.644),
		Vector2(-0.080, 1.580),
		Vector2(-0.175, 1.534),
		Vector2(-0.198, 1.576),
	], -0.356, -0.308, "iron_dark", "palette", 2)

	# 5c. 右侧悬挂：双头开口钢扳手 + 朱红木柄扁凿
	add_tapered_limb(ctx, 0.016, 0.014, Vector3(0.35, 1.61, -0.382), Vector3(0.35, 1.61, -0.302), "brass_gold", 6, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.050, 0.30, 0.032), Vector3(0.35, 1.46, -0.332), "stone_slate", 0.006, Vector3.ZERO, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.120, 0.046, 0.036), Vector3(0.35, 1.615, -0.332), "stone_slate", 0.006, Vector3.ZERO, "palette", 0)
	for wjx in [0.307, 0.393]:
		add_chamfer_box(ctx, Vector3(0.034, 0.064, 0.038), Vector3(wjx, 1.658, -0.332), "stone_slate", 0.005, Vector3.ZERO, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.112, 0.042, 0.036), Vector3(0.35, 1.305, -0.332), "stone_slate", 0.006, Vector3.ZERO, "palette", 0)
	for wjx2 in [0.311, 0.389]:
		add_chamfer_box(ctx, Vector3(0.034, 0.056, 0.038), Vector3(wjx2, 1.266, -0.332), "stone_slate", 0.005, Vector3.ZERO, "palette", 0)

	add_tapered_limb(ctx, 0.016, 0.014, Vector3(0.60, 1.50, -0.382), Vector3(0.60, 1.50, -0.302), "brass_gold", 6, "palette", 0)
	add_tapered_limb(ctx, 0.027, 0.032, Vector3(0.60, 1.50, -0.332), Vector3(0.60, 1.675, -0.332), "fabric_coral", 8, "palette", 1)
	add_tapered_limb(ctx, 0.023, 0.025, Vector3(0.60, 1.462, -0.332), Vector3(0.60, 1.50, -0.332), "brass_gold", 8, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.048, 0.165, 0.032), Vector3(0.60, 1.380, -0.332), "stone_slate", 0.005, Vector3.ZERO, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.052, 0.038, 0.040), Vector3(0.60, 1.278, -0.332), "iron_dark", 0.004, Vector3.ZERO, "palette", 1)

	# 顶檐窄架木蜡油罐、青绿木漆罐与麻绳卷 (y >= 1.864m)
	add_tapered_limb(ctx, 0.068, 0.068, Vector3(-0.63, 1.864, -0.362), Vector3(-0.63, 2.012, -0.362), "fabric_teal", 10, "palette", 1)
	add_tapered_limb(ctx, 0.073, 0.073, Vector3(-0.63, 2.012, -0.362), Vector3(-0.63, 2.036, -0.362), "stone_slate", 10, "palette", 0)
	add_tapered_limb(ctx, 0.048, 0.048, Vector3(-0.44, 1.864, -0.362), Vector3(-0.44, 1.962, -0.362), "wall_butter", 8, "palette", 0)
	add_tapered_limb(ctx, 0.055, 0.055, Vector3(-0.44, 1.962, -0.362), Vector3(-0.44, 1.980, -0.362), frame_r, 8, "palette", 1)
	add_tapered_limb(ctx, 0.058, 0.054, Vector3(0.49, 1.864, -0.362), Vector3(0.49, 1.988, -0.362), "fabric_ochre", 10, "palette", 0)
	add_tapered_limb(ctx, 0.036, 0.040, Vector3(0.49, 1.988, -0.362), Vector3(0.49, 2.022, -0.362), frame_r, 8, "palette", 1)
	add_chamfer_box(ctx, Vector3(0.16, 0.105, 0.115), Vector3(0.69, 1.916, -0.362), top_r, 0.010, Vector3.ZERO, "palette", 2)
	add_chamfer_box(ctx, Vector3(0.08, 0.044, 0.022), Vector3(0.69, 1.918, -0.298), "brass_gold", 0.004, Vector3.ZERO, "palette", 0)

	# 6. 台面在制手作叙事：右侧摊开卷边工程蓝图 + 左侧黄铜直角尺、试作木块与方头木槌
	var bp_rot := Vector3(0.0, -7.0, 0.0)
	var bp_basis := Basis.from_euler(Vector3(0.0, deg_to_rad(-7.0), 0.0))
	var bp_ctr := Vector3(0.40, 1.055, 0.06)
	add_chamfer_box(ctx, Vector3(0.58, 0.030, 0.42), bp_ctr, "fabric_navy", 0.004, bp_rot, "palette", 0)
	# 右侧卷起蓝图图纸筒边
	var roll_p0 := bp_ctr + bp_basis * Vector3(0.285, 0.019, -0.215)
	var roll_p1 := bp_ctr + bp_basis * Vector3(0.285, 0.019, 0.215)
	add_tapered_limb(ctx, 0.028, 0.028, roll_p0, roll_p1, "wall_sky", 8, "palette", 0)
	# 蓝图白色工程制图框线与家具三视图示意线 (统一 fabric_cream step 0，高于底纸 1.1cm，零共面冲突)
	add_chamfer_box(ctx, Vector3(0.44, 0.014, 0.022), bp_ctr + bp_basis * Vector3(-0.03, 0.012, -0.15), "fabric_cream", 0.002, bp_rot, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.44, 0.014, 0.022), bp_ctr + bp_basis * Vector3(-0.03, 0.012, 0.15), "fabric_cream", 0.002, bp_rot, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.022, 0.014, 0.30), bp_ctr + bp_basis * Vector3(-0.24, 0.012, 0.0), "fabric_cream", 0.002, bp_rot, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.022, 0.014, 0.30), bp_ctr + bp_basis * Vector3(0.18, 0.012, 0.0), "fabric_cream", 0.002, bp_rot, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.22, 0.014, 0.024), bp_ctr + bp_basis * Vector3(-0.03, 0.012, -0.02), "fabric_cream", 0.002, bp_rot, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.024, 0.014, 0.14), bp_ctr + bp_basis * Vector3(-0.12, 0.012, 0.04), "fabric_cream", 0.002, bp_rot, "palette", 0)
	add_chamfer_box(ctx, Vector3(0.024, 0.014, 0.14), bp_ctr + bp_basis * Vector3(0.06, 0.012, 0.04), "fabric_cream", 0.002, bp_rot, "palette", 0)
	# 压图黄铜镇纸圆钮
	var pw_pos := bp_ctr + bp_basis * Vector3(-0.19, 0.0, -0.11)
	add_tapered_limb(ctx, 0.036, 0.032, Vector3(pw_pos.x, 1.058, pw_pos.z), Vector3(pw_pos.x, 1.094, pw_pos.z), "brass_gold", 8, "palette", 0)

	# 左侧木工黄铜直角尺 (Try-Square)
	var sq_rot := Vector3(0.0, 8.0, 0.0)
	var sq_basis := Basis.from_euler(Vector3(0.0, deg_to_rad(8.0), 0.0))
	var sq_ctr := Vector3(-0.72, 1.055, 0.16)
	add_chamfer_box(ctx, Vector3(0.054, 0.030, 0.22), sq_ctr, frame_r, 0.005, sq_rot, "palette", 1)
	add_chamfer_box(ctx, Vector3(0.18, 0.020, 0.042), sq_ctr + sq_basis * Vector3(0.105, -0.004, -0.085), "brass_gold", 0.003, sq_rot, "palette", 0)

	# 半成型燕尾榫试作木块 + 刨花木屑 + 方头木工槌
	add_chamfer_box(ctx, Vector3(0.165, 0.088, 0.125), Vector3(-0.39, 1.084, -0.07), "wall_butter", 0.014, Vector3(0.0, -14.0, 0.0), "palette", 0)
	add_chamfer_box(ctx, Vector3(0.046, 0.020, 0.030), Vector3(-0.31, 1.050, -0.09), top_r, 0.004, Vector3(0.0, 24.0, 0.0), "palette", 0)
	var mal_rot := Vector3(0.0, 32.0, 0.0)
	var mal_basis := Basis.from_euler(Vector3(0.0, deg_to_rad(32.0), 0.0))
	var mal_ctr := Vector3(-0.22, 1.089, 0.13)
	add_chamfer_box(ctx, Vector3(0.176, 0.098, 0.102), mal_ctr, accent_r, 0.018, mal_rot, "palette", 1)
	add_tapered_limb(
		ctx,
		0.021,
		0.025,
		mal_ctr + mal_basis * Vector3(0.0, 0.0, -0.068),
		mal_ctr + mal_basis * Vector3(0.0, -0.016, 0.255),
		top_r,
		8,
		"palette",
		0
	)

	ctx.add_surface_plane("worktop", 1.04, -0.90, 0.90, -0.26, 0.41)
	ctx.add_collider_box(Vector3(1.92, 1.86, 0.94), Vector3(0.0, 0.93, 0.0), Vector3.ZERO, 1 | 4)
