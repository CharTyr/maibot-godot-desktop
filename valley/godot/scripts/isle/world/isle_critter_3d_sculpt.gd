extends RefCounted
class_name IsleCritter3DSculpt
## MaiValley 3D Procedural Organic Creature Sculpting Kernel.
## Built directly on top of UgcProceduralAssetBuilder.BuildCtx + ValleyCatalog 39x5 palette ramps
## and toon_palette.gdshader (zero BoxMesh, zero pure black, automatic outline_post 1px pixel ink,
## and full atmospheric daylight/dusk/night/indoor GI cohesion!).

const UgcBuilder = preload("res://scripts/ugc_procedural_asset_builder.gd")

static var _shared_catalog: ValleyCatalog = null
static var _fallback_ramp_colors: Dictionary = {}
static var _fallback_mat_palette: StandardMaterial3D = null
static var _fallback_mat_glass: StandardMaterial3D = null


static func register_catalog(cat: ValleyCatalog) -> void:
	if cat != null:
		_shared_catalog = cat


static func resolve_catalog(cat: ValleyCatalog = null) -> ValleyCatalog:
	if cat != null:
		_shared_catalog = cat
		return cat
	return _shared_catalog


static func _ensure_fallback_colors() -> void:
	if not _fallback_ramp_colors.is_empty():
		return
	var pal_txt := FileAccess.get_file_as_string("res://assets/palette/palette_lookup.json")
	var parsed: Variant = JSON.parse_string(pal_txt)
	if parsed is Dictionary:
		var r_dict: Dictionary = (parsed as Dictionary).get("ramps", {}) as Dictionary
		for rn_v in r_dict.keys():
			var rn := String(rn_v)
			var info := r_dict[rn_v] as Dictionary
			var cols: Array = info.get("colors", []) as Array
			if cols.size() >= 3:
				_fallback_ramp_colors[rn] = Color.html(String(cols[1]))


static func _fallback_color_for(ramp_name: String) -> Color:
	_ensure_fallback_colors()
	if _fallback_ramp_colors.has(ramp_name):
		return _fallback_ramp_colors[ramp_name] as Color
	return Color("#C99862")


class SculptCtx extends RefCounted:
	var catalog: ValleyCatalog = null
	var ugc_ctx: UgcBuilder.BuildCtx = null
	var fb_sts: Dictionary = {}
	var fb_counts: Dictionary = {"palette": 0, "glass": 0, "foliage": 0}

	func _init(p_cat: ValleyCatalog = null) -> void:
		catalog = IsleCritter3DSculpt.resolve_catalog(p_cat)
		if catalog != null:
			ugc_ctx = UgcBuilder.BuildCtx.new(catalog)
		else:
			for sk in ["palette", "glass", "foliage"]:
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				fb_sts[sk] = st

	func emit_tri(slot_k: String, v0: Vector3, v1: Vector3, v2: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, ramp_name: String, step_col: int = 2) -> void:
		# Auto-enforce Godot 4 clockwise front-face winding aligned with outward normal!
		var avg_n := n0 + n1 + n2
		var geo_n := (v2 - v0).cross(v1 - v0)
		if geo_n.length_squared() < 1e-10:
			return
		var a1 := v1
		var a2 := v2
		var na1 := n1
		var na2 := n2
		if geo_n.dot(avg_n) < 0.0:
			a1 = v2
			a2 = v1
			na1 = n2
			na2 = n1
		if ugc_ctx != null:
			var uv := ugc_ctx.uv_for(ramp_name, step_col)
			ugc_ctx.emit_tri_smooth(slot_k, v0, a1, a2, n0, na1, na2, uv)
		else:
			var st: SurfaceTool = fb_sts[slot_k] as SurfaceTool
			fb_counts[slot_k] = int(fb_counts[slot_k]) + 3
			var c := IsleCritter3DSculpt._fallback_color_for(ramp_name)
			st.set_color(c); st.set_normal(n0); st.add_vertex(v0)
			st.set_color(c); st.set_normal(na1); st.add_vertex(a1)
			st.set_color(c); st.set_normal(na2); st.add_vertex(a2)

	func emit_quad(slot_k: String, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, n3: Vector3, ramp_name: String, step_col: int = 2) -> void:
		emit_tri(slot_k, v0, v1, v2, n0, n1, n2, ramp_name, step_col)
		emit_tri(slot_k, v0, v2, v3, n0, n2, n3, ramp_name, step_col)

	func has_geometry() -> bool:
		if ugc_ctx != null:
			return int(ugc_ctx.counts["palette"]) + int(ugc_ctx.counts["glass"]) + int(ugc_ctx.counts["foliage"]) > 0
		return int(fb_counts["palette"]) + int(fb_counts["glass"]) + int(fb_counts["foliage"]) > 0

	func commit_mesh() -> ArrayMesh:
		var mesh := ArrayMesh.new()
		var slot_names := {"palette": "mat_palette", "glass": "mat_glass_emissive", "foliage": "mat_foliage_wind"}
		if ugc_ctx != null:
			for sk in ["palette", "glass", "foliage"]:
				if int(ugc_ctx.counts[sk]) > 0:
					var st: SurfaceTool = ugc_ctx.sts[sk] as SurfaceTool
					var s_idx := mesh.get_surface_count()
					st.commit(mesh)
					var tm := StandardMaterial3D.new()
					tm.resource_name = String(slot_names[sk])
					mesh.surface_set_material(s_idx, tm)
		else:
			if IsleCritter3DSculpt._fallback_mat_palette == null:
				var mp := StandardMaterial3D.new()
				mp.vertex_color_use_as_albedo = true
				mp.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
				mp.roughness = 0.88
				mp.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
				IsleCritter3DSculpt._fallback_mat_palette = mp
			if IsleCritter3DSculpt._fallback_mat_glass == null:
				var mg := StandardMaterial3D.new()
				mg.vertex_color_use_as_albedo = true
				mg.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
				mg.emission_enabled = true
				mg.emission = Color("#FFE69A")
				mg.emission_energy_multiplier = 0.55
				mg.roughness = 0.45
				IsleCritter3DSculpt._fallback_mat_glass = mg
			for sk in ["palette", "glass", "foliage"]:
				if int(fb_counts[sk]) > 0:
					var st: SurfaceTool = fb_sts[sk] as SurfaceTool
					var s_idx := mesh.get_surface_count()
					st.commit(mesh)
					mesh.surface_set_material(s_idx, IsleCritter3DSculpt._fallback_mat_glass if sk == "glass" else IsleCritter3DSculpt._fallback_mat_palette)
		return mesh


static func commit_mesh_instance(sctx: SculptCtx, node_name: String = "PartMesh", glass_mode: String = "warm", cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = sctx.commit_mesh()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if sctx.catalog != null:
		(load("res://scripts/valley_scene_loader.gd")).call("bind_block_materials_with_catalog", sctx.catalog, mi, glass_mode, {}, false, false)
	return mi


static func bind_mesh_instance(mesh: ArrayMesh, catalog: ValleyCatalog, node_name: String = "PartMesh", glass_mode: String = "warm", cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cat := resolve_catalog(catalog)
	if cat != null:
		(load("res://scripts/valley_scene_loader.gd")).call("bind_block_materials_with_catalog", cat, mi, glass_mode, {}, false, false)
	return mi


static func _basis_from_deg(rot_deg: Vector3) -> Basis:
	if rot_deg == Vector3.ZERO:
		return Basis.IDENTITY
	return Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))


static func add_ellipsoid(
	sctx: SculptCtx,
	center: Vector3,
	radii: Vector3,
	ramp: String,
	rot_deg: Vector3 = Vector3.ZERO,
	rings: int = 8,
	segs: int = 12,
	squash_bot: float = 1.0,
	slot: String = "palette"
) -> void:
	## Smooth organic 3D ellipsoid with optional flattened underside (squash_bot < 1.0).
	var b := _basis_from_deg(rot_deg)
	var r_cnt := maxi(rings, 4)
	var s_cnt := maxi(segs, 6)
	var inv_r := Vector3(1.0 / maxf(radii.x, 0.002), 1.0 / maxf(radii.y, 0.002), 1.0 / maxf(radii.z, 0.002))
	var grid_p: Array = []
	var grid_n: Array = []
	for ri in range(r_cnt + 1):
		var phi := PI * float(ri) / float(r_cnt)
		var sp := sin(phi)
		var cp := cos(phi)
		var row_p: Array[Vector3] = []
		var row_n: Array[Vector3] = []
		var y_sc := squash_bot if cp < 0.0 else 1.0
		for si in range(s_cnt):
			var th := TAU * float(si) / float(s_cnt)
			var u := Vector3(sp * cos(th), cp, sp * sin(th))
			var lp := Vector3(u.x * radii.x, u.y * radii.y * y_sc, u.z * radii.z)
			var ln := Vector3(u.x * inv_r.x, u.y * inv_r.y / maxf(y_sc, 0.25), u.z * inv_r.z).normalized()
			row_p.append(center + b * lp)
			row_n.append((b * ln).normalized())
		grid_p.append(row_p)
		grid_n.append(row_n)

	for ri in range(r_cnt):
		var rp0: Array = grid_p[ri]
		var rp1: Array = grid_p[ri + 1]
		var rn0: Array = grid_n[ri]
		var rn1: Array = grid_n[ri + 1]
		for si in range(s_cnt):
			var nsi := (si + 1) % s_cnt
			if ri > 0:
				sctx.emit_tri(slot, rp0[si] as Vector3, rp1[nsi] as Vector3, rp0[nsi] as Vector3, rn0[si] as Vector3, rn1[nsi] as Vector3, rn0[nsi] as Vector3, ramp)
			if ri < r_cnt - 1:
				sctx.emit_tri(slot, rp0[si] as Vector3, rp1[si] as Vector3, rp1[nsi] as Vector3, rn0[si] as Vector3, rn1[si] as Vector3, rn1[nsi] as Vector3, ramp)


static func add_dome(
	sctx: SculptCtx,
	center: Vector3,
	radii: Vector3,
	ramp: String,
	rot_deg: Vector3 = Vector3.ZERO,
	rings: int = 6,
	segs: int = 12,
	flat_base: bool = true,
	slot: String = "palette"
) -> void:
	## Smooth upper dome (+Y hemisphere) with optional closed flat bottom cap.
	var b := _basis_from_deg(rot_deg)
	var r_cnt := maxi(rings, 3)
	var s_cnt := maxi(segs, 6)
	var inv_r := Vector3(1.0 / maxf(radii.x, 0.002), 1.0 / maxf(radii.y, 0.002), 1.0 / maxf(radii.z, 0.002))
	var grid_p: Array = []
	var grid_n: Array = []
	for ri in range(r_cnt + 1):
		var phi := (PI * 0.5) * float(ri) / float(r_cnt)
		var sp := sin(phi)
		var cp := cos(phi)
		var row_p: Array[Vector3] = []
		var row_n: Array[Vector3] = []
		for si in range(s_cnt):
			var th := TAU * float(si) / float(s_cnt)
			var u := Vector3(sp * cos(th), cp, sp * sin(th))
			var lp := Vector3(u.x * radii.x, u.y * radii.y, u.z * radii.z)
			var ln := Vector3(u.x * inv_r.x, u.y * inv_r.y, u.z * inv_r.z).normalized()
			row_p.append(center + b * lp)
			row_n.append((b * ln).normalized())
		grid_p.append(row_p)
		grid_n.append(row_n)

	for ri in range(r_cnt):
		var rp0: Array = grid_p[ri]
		var rp1: Array = grid_p[ri + 1]
		var rn0: Array = grid_n[ri]
		var rn1: Array = grid_n[ri + 1]
		for si in range(s_cnt):
			var nsi := (si + 1) % s_cnt
			if ri > 0:
				sctx.emit_tri(slot, rp0[si] as Vector3, rp1[nsi] as Vector3, rp0[nsi] as Vector3, rn0[si] as Vector3, rn1[nsi] as Vector3, rn0[nsi] as Vector3, ramp)
			sctx.emit_tri(slot, rp0[si] as Vector3, rp1[si] as Vector3, rp1[nsi] as Vector3, rn0[si] as Vector3, rn1[si] as Vector3, rn1[nsi] as Vector3, ramp)

	if flat_base:
		var base_n := (b * Vector3(0.0, -1.0, 0.0)).normalized()
		var bot_row: Array = grid_p[r_cnt]
		for si in range(s_cnt):
			var nsi := (si + 1) % s_cnt
			sctx.emit_tri(slot, center, bot_row[si] as Vector3, bot_row[nsi] as Vector3, base_n, base_n, base_n, ramp)


static func _sample_catmull_rom(pts: Array, subdiv: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var n := pts.size()
	if n < 2 or subdiv <= 1:
		for pv in pts:
			out.append(pv as Vector3)
		return out
	for i in range(n - 1):
		var p0: Vector3 = pts[maxi(0, i - 1)] as Vector3
		var p1: Vector3 = pts[i] as Vector3
		var p2: Vector3 = pts[i + 1] as Vector3
		var p3: Vector3 = pts[mini(n - 1, i + 2)] as Vector3
		for s in range(subdiv):
			var t := float(s) / float(subdiv)
			var t2 := t * t
			var t3 := t2 * t
			var v := 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
			out.append(v)
	out.append(pts[n - 1] as Vector3)
	return out


static func _sample_radii(rads: Array, orig_n: int, subdiv: int) -> Array[float]:
	var out: Array[float] = []
	if orig_n < 2 or subdiv <= 1:
		for rv in rads:
			out.append(float(rv))
		return out
	for i in range(orig_n - 1):
		var r1 := float(rads[i])
		var r2 := float(rads[mini(i + 1, rads.size() - 1)])
		for s in range(subdiv):
			out.append(lerpf(r1, r2, float(s) / float(subdiv)))
	out.append(float(rads[mini(orig_n - 1, rads.size() - 1)]))
	return out


static func add_tube_path(
	sctx: SculptCtx,
	pts: Array,
	radii: Array,
	ramp: String,
	sides: int = 8,
	subdiv: int = 1,
	cap_start: bool = true,
	cap_end: bool = true,
	radial_aspect: Vector2 = Vector2.ONE,
	slot: String = "palette",
	stripe_ramp: String = "",
	stripe_stride: int = 0
) -> void:
	## Smooth parallel-transported curved 3D variable-radius organic tube / spine / horn / leg / tentacle!
	if pts.size() < 2:
		return
	var sp := _sample_catmull_rom(pts, subdiv)
	var sr := _sample_radii(radii, pts.size(), subdiv)
	var segs := maxi(sides, 4)
	var n := sp.size()

	var rings_p: Array = []
	var rings_n: Array = []
	var prev_t := (sp[1] - sp[0]).normalized()
	if prev_t.length_squared() < 1e-6:
		prev_t = Vector3.UP
	var ref_v := Vector3(0, 1, 0) if absf(prev_t.dot(Vector3(0, 1, 0))) < 0.90 else Vector3(1, 0, 0)
	var prev_u := prev_t.cross(ref_v).normalized()
	var prev_v := prev_t.cross(prev_u).normalized()

	for i in range(n):
		var cur_t: Vector3
		if i == 0:
			cur_t = (sp[1] - sp[0]).normalized()
		elif i == n - 1:
			cur_t = (sp[n - 1] - sp[n - 2]).normalized()
		else:
			cur_t = (sp[i + 1] - sp[i - 1]).normalized()
		if cur_t.length_squared() < 1e-6:
			cur_t = prev_t
		# Parallel-transport frame to prevent twisting along curved 3D paths!
		var rot_axis := prev_t.cross(cur_t)
		var sin_a := rot_axis.length()
		if sin_a > 1e-5:
			var cos_a := clampf(prev_t.dot(cur_t), -1.0, 1.0)
			var q := Quaternion(rot_axis / sin_a, atan2(sin_a, cos_a))
			prev_u = (q * prev_u).normalized()
			prev_v = cur_t.cross(prev_u).normalized()
		prev_t = cur_t

		var rad := maxf(sr[i], 0.003)
		var rp: Array[Vector3] = []
		var rn: Array[Vector3] = []
		for si in range(segs):
			var ang := float(si) * TAU / float(segs)
			var ca := cos(ang)
			var sa := sin(ang)
			var radial := prev_u * (ca * radial_aspect.x) + prev_v * (sa * radial_aspect.y)
			var rn_v := (prev_u * (ca / maxf(radial_aspect.x, 0.2)) + prev_v * (sa / maxf(radial_aspect.y, 0.2))).normalized()
			rp.append(sp[i] + radial * rad)
			rn.append(rn_v)
		rings_p.append(rp)
		rings_n.append(rn)

	for i in range(n - 1):
		var use_r := ramp
		if not stripe_ramp.is_empty() and stripe_stride > 0 and ((i / stripe_stride) % 2 == 1):
			use_r = stripe_ramp
		var p0: Array = rings_p[i]
		var p1: Array = rings_p[i + 1]
		var n0: Array = rings_n[i]
		var n1: Array = rings_n[i + 1]
		for si in range(segs):
			var nsi := (si + 1) % segs
			sctx.emit_quad(slot, p0[si] as Vector3, p1[si] as Vector3, p1[nsi] as Vector3, p0[nsi] as Vector3, n0[si] as Vector3, n1[si] as Vector3, n1[nsi] as Vector3, n0[nsi] as Vector3, use_r)

	if cap_start and sr[0] > 0.003:
		var t0 := (sp[0] - sp[1]).normalized()
		var tip0 := sp[0] + t0 * (sr[0] * 0.48)
		var r0: Array = rings_p[0]
		var rn0: Array = rings_n[0]
		for si in range(segs):
			var nsi := (si + 1) % segs
			sctx.emit_tri(slot, tip0, r0[nsi] as Vector3, r0[si] as Vector3, t0, rn0[nsi] as Vector3, rn0[si] as Vector3, ramp)

	if cap_end and sr[n - 1] > 0.003:
		var tn := (sp[n - 1] - sp[n - 2]).normalized()
		var tipn := sp[n - 1] + tn * (sr[n - 1] * 0.55)
		var rn_p: Array = rings_p[n - 1]
		var rn_n: Array = rings_n[n - 1]
		var end_r := stripe_ramp if (not stripe_ramp.is_empty() and stripe_stride > 0 and (((n - 1) / stripe_stride) % 2 == 1)) else ramp
		for si in range(segs):
			var nsi := (si + 1) % segs
			sctx.emit_tri(slot, tipn, rn_p[si] as Vector3, rn_p[nsi] as Vector3, tn, rn_n[si] as Vector3, rn_n[nsi] as Vector3, end_r)


static func _chaikin_closed(pts: Array, iters: int = 1) -> Array:
	var cur := pts
	for _it in range(iters):
		var nxt: Array = []
		var n := cur.size()
		for i in range(n):
			var a := cur[i] as Vector2
			var b := cur[(i + 1) % n] as Vector2
			nxt.append(a.lerp(b, 0.25))
			nxt.append(a.lerp(b, 0.75))
		cur = nxt
	return cur


static func add_wing_plate(
	sctx: SculptCtx,
	poly_xz: Array,
	thickness: float,
	ramp: String,
	xform: Transform3D = Transform3D.IDENTITY,
	camber: float = 0.0,
	slot: String = "palette",
	smooth_iters: int = 0
) -> void:
	## Extrudes ANY 2D organic silhouette (even concave swallowtail wings, moth wings, kelp blades, starfish!)
	## in the local XZ plane into a solid cambered 3D plate with smooth bevel edge & crisp normals!
	if poly_xz.size() < 3:
		return
	var src_pts := _chaikin_closed(poly_xz, smooth_iters) if smooth_iters > 0 else poly_xz
	var p2 := PackedVector2Array()
	var ctr := Vector2.ZERO
	for pv in src_pts:
		var v2 := pv as Vector2
		p2.append(v2)
		ctr += v2
	ctr /= float(p2.size())
	var max_d := 0.001
	for v2 in p2:
		max_d = maxf(max_d, v2.distance_to(ctr))
	var tris := Geometry2D.triangulate_polygon(p2)
	if tris.is_empty():
		return

	var ht := maxf(thickness * 0.5, 0.004)
	var n_pts := p2.size()
	var top_v: Array[Vector3] = []
	var bot_v: Array[Vector3] = []
	for i in range(n_pts):
		var v2 := p2[i]
		var d_norm := clampf(v2.distance_to(ctr) / max_d, 0.0, 1.0)
		var arch := camber * (1.0 - d_norm * d_norm)
		top_v.append(xform * Vector3(v2.x, ht + arch, v2.y))
		bot_v.append(xform * Vector3(v2.x, -ht + arch * 0.5, v2.y))

	var n_up := (xform.basis * Vector3.UP).normalized()
	var n_dn := -n_up
	for ti in range(0, tris.size(), 3):
		var i0 := tris[ti]
		var i1 := tris[ti + 1]
		var i2 := tris[ti + 2]
		sctx.emit_tri(slot, top_v[i0], top_v[i1], top_v[i2], n_up, n_up, n_up, ramp)
		sctx.emit_tri(slot, bot_v[i0], bot_v[i2], bot_v[i1], n_dn, n_dn, n_dn, ramp)

	# Perimeter side rim
	for i in range(n_pts):
		var ni := (i + 1) % n_pts
		var edge := top_v[ni] - top_v[i]
		var side_n := edge.cross(n_up).normalized()
		if side_n.length_squared() < 0.01:
			side_n = n_up
		# Ensure side_n points outward from centroid
		var mid := (top_v[i] + top_v[ni]) * 0.5
		var ctr_w := xform * Vector3(ctr.x, 0.0, ctr.y)
		if side_n.dot(mid - ctr_w) < 0.0:
			side_n = -side_n
		sctx.emit_quad(slot, top_v[i], bot_v[i], bot_v[ni], top_v[ni], side_n, side_n, side_n, side_n, ramp)


static func add_wing_mark(
	sctx: SculptCtx,
	poly_xz: Array,
	y_offset: float,
	ramp: String,
	xform: Transform3D = Transform3D.IDENTITY,
	slot: String = "palette"
) -> void:
	## Double-sided crisp 3D color pattern inlay mounted slightly proud of both top & bottom wing faces!
	if poly_xz.size() < 3:
		return
	var p2 := PackedVector2Array()
	for pv in poly_xz:
		p2.append(pv as Vector2)
	var tris := Geometry2D.triangulate_polygon(p2)
	if tris.is_empty():
		return
	var n_up := (xform.basis * Vector3.UP).normalized()
	var n_dn := -n_up
	for ti in range(0, tris.size(), 3):
		var v0 := p2[tris[ti]]
		var v1 := p2[tris[ti + 1]]
		var v2 := p2[tris[ti + 2]]
		sctx.emit_tri(slot, xform * Vector3(v0.x, y_offset, v0.y), xform * Vector3(v1.x, y_offset, v1.y), xform * Vector3(v2.x, y_offset, v2.y), n_up, n_up, n_up, ramp)
		sctx.emit_tri(slot, xform * Vector3(v0.x, -y_offset, v0.y), xform * Vector3(v2.x, -y_offset, v2.y), xform * Vector3(v1.x, -y_offset, v1.y), n_dn, n_dn, n_dn, ramp)


static func add_spot_dome(
	sctx: SculptCtx,
	pos: Vector3,
	normal_dir: Vector3,
	rad_xy: float,
	height: float,
	ramp: String,
	slot: String = "palette"
) -> void:
	## Proud rounded 3D marking button aligned to a surface normal (ladybug spots, star spots, beads!).
	var n := normal_dir.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP
	var ref_v := Vector3(1, 0, 0) if absf(n.dot(Vector3(1, 0, 0))) < 0.90 else Vector3(0, 0, 1)
	var u := n.cross(ref_v).normalized()
	var v := n.cross(u).normalized()
	var segs := 8
	var tip := pos + n * height
	var ring: Array[Vector3] = []
	for si in range(segs):
		var a := float(si) * TAU / float(segs)
		ring.append(pos + (u * cos(a) + v * sin(a)) * rad_xy)
	for si in range(segs):
		var nsi := (si + 1) % segs
		var rn0 := ((ring[si] - pos).normalized() * 0.4 + n * 0.8).normalized()
		var rn1 := ((ring[nsi] - pos).normalized() * 0.4 + n * 0.8).normalized()
		sctx.emit_tri(slot, tip, ring[si], ring[nsi], n, rn0, rn1, ramp)


static func add_fluted_shell(
	sctx: SculptCtx,
	center: Vector3,
	r_outer: float,
	dome_h: float,
	ribs: int,
	rib_amp: float,
	arc_rad: float,
	ramp: String,
	rot_deg: Vector3 = Vector3.ZERO,
	slot: String = "palette",
	alt_ramp: String = ""
) -> void:
	## Watertight 3D radially fluted shell valve (Scallop, Giant Clam half, Pearl Oyster) with solid rim & analytical normals!
	var b := _basis_from_deg(rot_deg)
	var a_steps := maxi(ribs * 4, 20)
	var r_steps := 6
	var thick := maxf(0.030, dome_h * 0.24)
	var top_p: Array = []
	var bot_p: Array = []
	for ri in range(r_steps + 1):
		var ur := float(ri) / float(r_steps)
		var r_top: Array[Vector3] = []
		var r_bot: Array[Vector3] = []
		for ai in range(a_steps + 1):
			var ua := float(ai) / float(a_steps)
			var ang := lerpf(-arc_rad * 0.5, arc_rad * 0.5, ua)
			var wave := sin(ua * float(ribs) * TAU)
			var flute := wave * rib_amp * pow(ur, 0.85)
			var rad := r_outer * ur * (1.0 + 0.055 * wave * ur)
			var y_top := sin(ur * PI) * dome_h + flute
			var lp_t := Vector3(sin(ang) * rad, y_top, cos(ang) * rad - r_outer * 0.44)
			var lp_b := Vector3(sin(ang) * rad, y_top - thick * (0.45 + 0.55 * sin(ur * PI * 0.85)), cos(ang) * rad - r_outer * 0.44)
			r_top.append(center + b * lp_t)
			r_bot.append(center + b * lp_b)
		top_p.append(r_top)
		bot_p.append(r_bot)

	var up_dir := (b * Vector3.UP).normalized()
	for ri in range(r_steps):
		var t0: Array = top_p[ri]
		var t1: Array = top_p[ri + 1]
		var b0: Array = bot_p[ri]
		var b1: Array = bot_p[ri + 1]
		for ai in range(a_steps):
			var use_r := alt_ramp if (not alt_ramp.is_empty() and ((ai / 2) % 2 == 1) and ri >= 1) else ramp
			var p00 := t0[ai] as Vector3; var p10 := t1[ai] as Vector3; var p11 := t1[ai + 1] as Vector3; var p01 := t0[ai + 1] as Vector3
			var fn := (p01 - p00).cross(p10 - p00)
			if fn.length_squared() < 1e-8:
				fn = up_dir
			else:
				fn = fn.normalized()
				if fn.dot(up_dir) < 0.0:
					fn = -fn
			sctx.emit_quad(slot, p00, p10, p11, p01, fn, fn, fn, fn, use_r)

			var q00 := b0[ai] as Vector3; var q10 := b1[ai] as Vector3; var q11 := b1[ai + 1] as Vector3; var q01 := b0[ai + 1] as Vector3
			sctx.emit_quad(slot, q00, q01, q11, q10, -fn, -fn, -fn, -fn, ramp)

	# Close outer scalloped rim wall so the shell is 100% solid & watertight!
	var rim_t: Array = top_p[r_steps]
	var rim_b: Array = bot_p[r_steps]
	for ai in range(a_steps):
		var rt0 := rim_t[ai] as Vector3; var rt1 := rim_t[ai + 1] as Vector3
		var rb0 := rim_b[ai] as Vector3; var rb1 := rim_b[ai + 1] as Vector3
		var out_n := ((rt0 + rt1) * 0.5 - center).normalized()
		sctx.emit_quad(slot, rt0, rb0, rb1, rt1, out_n, out_n, out_n, out_n, ramp)


static func add_spiral_shell(
	sctx: SculptCtx,
	center: Vector3,
	turns: float,
	r0: float,
	r1: float,
	tube0: float,
	tube1: float,
	rise: float,
	ramp: String,
	stripe_ramp: String = "",
	rot_deg: Vector3 = Vector3.ZERO,
	steps: int = 26,
	sides: int = 8,
	slot: String = "palette"
) -> void:
	## Genuine 3D logarithmic spiral seashell (Snail, Chambered Nautilus, Whelk)!
	var b := _basis_from_deg(rot_deg)
	var pts: Array = []
	var rads: Array = []
	for i in range(steps + 1):
		var u := float(i) / float(steps)
		var ang := u * turns * TAU
		var rad := lerpf(r0, r1, pow(u, 1.35))
		var tr := lerpf(tube0, tube1, pow(u, 1.25))
		var lp := Vector3(cos(ang) * rad, rise * (1.0 - u), sin(ang) * rad)
		pts.append(center + b * lp)
		rads.append(tr)
	add_tube_path(sctx, pts, rads, ramp, sides, 1, true, true, Vector2(1.0, 0.92), slot, stripe_ramp, 2 if not stripe_ramp.is_empty() else 0)


static func add_eye(
	sctx: SculptCtx,
	pos: Vector3,
	r_eye: float,
	look_dir: Vector3,
	sclera_ramp: String = "fabric_cream",
	pupil_ramp: String = "outline",
	with_sclera: bool = true
) -> void:
	var ld := look_dir.normalized()
	if ld.length_squared() < 0.01:
		ld = Vector3(0, 0, 1)
	if with_sclera:
		add_ellipsoid(sctx, pos, Vector3.ONE * r_eye, sclera_ramp, Vector3.ZERO, 5, 8)
		add_ellipsoid(sctx, pos + ld * (r_eye * 0.52), Vector3.ONE * (r_eye * 0.62), pupil_ramp, Vector3.ZERO, 4, 6)
		add_ellipsoid(sctx, pos + (ld + Vector3(-0.35, 0.45, 0.0)).normalized() * (r_eye * 0.85), Vector3.ONE * (r_eye * 0.24), "fabric_cream", Vector3.ZERO, 3, 5)
	else:
		add_ellipsoid(sctx, pos, Vector3.ONE * r_eye, pupil_ramp, Vector3.ZERO, 5, 8)
		add_ellipsoid(sctx, pos + (ld + Vector3(-0.32, 0.48, 0.0)).normalized() * (r_eye * 0.68), Vector3.ONE * (r_eye * 0.30), "fabric_cream", Vector3.ZERO, 3, 5)
