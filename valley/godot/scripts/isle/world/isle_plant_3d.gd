extends RefCounted
class_name IslePlant3D
## MaiValley Unified 3D Procedural Organic Botanical Sculptor.
## Built on IsleCritter3DSculpt.SculptCtx + ValleyCatalog 39x5 palette ramps & toon_palette.gdshader
## (zero BoxMesh, zero pure black, smooth spherical-normal cloud puffs, curved leaf/petal blades,
## rotational lathe fruits/pots/mushrooms/stumps, wind_sway foliage slot & automatic 1px #422A2D ink outline!).

const Sculpt = preload("res://scripts/isle/world/isle_critter_3d_sculpt.gd")

static var _mesh_cache: Dictionary = {}


static func clear_cache() -> void:
	_mesh_cache.clear()


static func _get_or_build(
	cache_key: String,
	catalog: ValleyCatalog,
	build_fn: Callable,
	node_name: String = "PlantMesh",
	glass_mode: String = "warm",
	cast_shadow: bool = true
) -> MeshInstance3D:
	var cat := Sculpt.resolve_catalog(catalog)
	var full_key := "%s|%s" % [cache_key, "cat" if cat != null else "fb"]
	var mesh: ArrayMesh
	if _mesh_cache.has(full_key):
		mesh = _mesh_cache[full_key] as ArrayMesh
	else:
		var sctx := Sculpt.SculptCtx.new(cat)
		build_fn.call(sctx)
		mesh = sctx.commit_mesh()
		_mesh_cache[full_key] = mesh
	return Sculpt.bind_mesh_instance(mesh, cat, node_name, glass_mode, cast_shadow)


# ==============================================================================
# 1. Core Organic Botanical Primitives (Zero BoxMesh, Analytical Smooth Normals)
# ==============================================================================

static func add_foliage_puff(
	sctx: Sculpt.SculptCtx,
	center: Vector3,
	radii: Vector3,
	ramp: String,
	rot_deg: Vector3 = Vector3.ZERO,
	rings: int = 7,
	segs: int = 11,
	wobble: float = 0.10,
	wobble_phase: float = 0.0,
	squash_bot: float = 0.82,
	slot: String = "foliage"
) -> void:
	## SUMMERHOUSE / Ghibli spherical-normal cloud puff:
	## organic surface wobble + flattened underside + radial smooth normals so outline_post
	## draws 1px #422A2D ONLY around the outer silhouette (zero harsh internal lines!).
	var b := Sculpt._basis_from_deg(rot_deg)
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
		var y_sc := squash_bot if cp < 0.0 else 1.04
		for si in range(s_cnt):
			var th := TAU * float(si) / float(s_cnt)
			var u := Vector3(sp * cos(th), cp, sp * sin(th))
			var n_val := sin(u.x * 3.7 + center.x * 2.1 + wobble_phase) * cos(u.z * 3.1 + center.z * 1.9 - wobble_phase) \
				+ 0.48 * sin(u.y * 4.3 + wobble_phase * 1.3)
			var w_sc := 1.0 + wobble * n_val
			var lp := Vector3(u.x * radii.x * w_sc, u.y * radii.y * w_sc * y_sc, u.z * radii.z * w_sc)
			# Spherical radial normal keeps lighting velvety across the entire cloud tuft!
			var ln := Vector3(u.x * inv_r.x, u.y * inv_r.y / maxf(y_sc, 0.35), u.z * inv_r.z).normalized()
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


static func add_lathe(
	sctx: Sculpt.SculptCtx,
	origin: Vector3,
	profile_ry: Array,
	ramp: String,
	segs: int = 12,
	rot_deg: Vector3 = Vector3.ZERO,
	rib_count: int = 0,
	rib_amp: float = 0.0,
	slot: String = "palette",
	cap_bottom: bool = true,
	cap_top: bool = true,
	alt_ramp: String = "",
	alt_from_ring: int = 999
) -> void:
	## Smooth rotational 3D vessel / fruit / mushroom / stump / ribbed pumpkin / bell bloom lathe.
	## profile_ry: Array of Vector2(radius, y) ordered bottom -> top.
	var n_rings := profile_ry.size()
	if n_rings < 2:
		return
	var b := Sculpt._basis_from_deg(rot_deg)
	var s_cnt := maxi(segs, 6)
	var grid_p: Array = []
	var grid_n: Array = []

	for ri in range(n_rings):
		var cur := profile_ry[ri] as Vector2
		var prev := profile_ry[maxi(0, ri - 1)] as Vector2
		var nxt := profile_ry[mini(n_rings - 1, ri + 1)] as Vector2
		var dr := nxt.x - prev.x
		var dy := nxt.y - prev.y
		var tang_len := sqrt(dr * dr + dy * dy)
		var nr_base := dy / maxf(tang_len, 0.0001)
		var ny_base := -dr / maxf(tang_len, 0.0001)

		var row_p: Array[Vector3] = []
		var row_n: Array[Vector3] = []
		for si in range(s_cnt):
			var th := TAU * float(si) / float(s_cnt)
			var c_th := cos(th)
			var s_th := sin(th)
			var r_val := cur.x
			var rib_slope := 0.0
			if rib_count > 0 and rib_amp > 0.0001 and cur.x > 0.004:
				var rib_w := cos(th * float(rib_count))
				r_val *= (1.0 + rib_amp * rib_w)
				rib_slope = -rib_amp * float(rib_count) * sin(th * float(rib_count)) * 0.22
			var lp := Vector3(c_th * r_val, cur.y, s_th * r_val)
			var rad_dir := Vector3(c_th, 0.0, s_th)
			var tang_dir := Vector3(-s_th, 0.0, c_th)
			var ln := (rad_dir * nr_base + Vector3.UP * ny_base + tang_dir * rib_slope).normalized()
			if ln.length_squared() < 0.01:
				ln = Vector3.UP
			row_p.append(origin + b * lp)
			row_n.append((b * ln).normalized())
		grid_p.append(row_p)
		grid_n.append(row_n)

	for ri in range(n_rings - 1):
		var use_r := alt_ramp if (not alt_ramp.is_empty() and ri >= alt_from_ring) else ramp
		var r0 := (profile_ry[ri] as Vector2).x
		var r1 := (profile_ry[ri + 1] as Vector2).x
		var rp0: Array = grid_p[ri]
		var rp1: Array = grid_p[ri + 1]
		var rn0: Array = grid_n[ri]
		var rn1: Array = grid_n[ri + 1]
		for si in range(s_cnt):
			var nsi := (si + 1) % s_cnt
			if r0 <= 0.002 and r1 > 0.002:
				sctx.emit_tri(slot, rp0[si] as Vector3, rp1[si] as Vector3, rp1[nsi] as Vector3, rn0[si] as Vector3, rn1[si] as Vector3, rn1[nsi] as Vector3, use_r)
			elif r1 <= 0.002 and r0 > 0.002:
				sctx.emit_tri(slot, rp0[si] as Vector3, rp1[si] as Vector3, rp0[nsi] as Vector3, rn0[si] as Vector3, rn1[si] as Vector3, rn0[nsi] as Vector3, use_r)
			elif r0 > 0.002 or r1 > 0.002:
				sctx.emit_quad(slot, rp0[si] as Vector3, rp1[si] as Vector3, rp1[nsi] as Vector3, rp0[nsi] as Vector3, rn0[si] as Vector3, rn1[si] as Vector3, rn1[nsi] as Vector3, rn0[nsi] as Vector3, use_r)

	if cap_bottom and (profile_ry[0] as Vector2).x > 0.004:
		var bot_y := (profile_ry[0] as Vector2).y
		var ctr_b := origin + b * Vector3(0.0, bot_y, 0.0)
		var bn := (b * Vector3.DOWN).normalized()
		var br: Array = grid_p[0]
		for si in range(s_cnt):
			var nsi := (si + 1) % s_cnt
			sctx.emit_tri(slot, ctr_b, br[si] as Vector3, br[nsi] as Vector3, bn, bn, bn, ramp)

	if cap_top and (profile_ry[n_rings - 1] as Vector2).x > 0.004:
		var top_y := (profile_ry[n_rings - 1] as Vector2).y
		var ctr_t := origin + b * Vector3(0.0, top_y, 0.0)
		var tn := (b * Vector3.UP).normalized()
		var tr: Array = grid_p[n_rings - 1]
		var top_r := alt_ramp if (not alt_ramp.is_empty() and (n_rings - 1) >= alt_from_ring) else ramp
		for si in range(s_cnt):
			var nsi := (si + 1) % s_cnt
			sctx.emit_tri(slot, ctr_t, tr[nsi] as Vector3, tr[si] as Vector3, tn, tn, tn, top_r)


static func add_curved_leaf(
	sctx: Sculpt.SculptCtx,
	origin: Vector3,
	length: float,
	width: float,
	arch_h: float,
	droop_y: float,
	rot_deg: Vector3,
	ramp: String,
	slot: String = "foliage",
	segs_l: int = 5,
	thickness: float = 0.012,
	v_fold: float = 0.14
) -> void:
	## Solid 3D double-sided curved botanical leaf extending along local +Z from origin!
	## Gracefully swells across its width, arches upward then droops at the tip, with midrib V-fold.
	var b := Sculpt._basis_from_deg(rot_deg)
	var sl := maxi(segs_l, 3)
	var ht := maxf(thickness * 0.5, 0.004)
	var top_l: Array[Vector3] = []
	var top_c: Array[Vector3] = []
	var top_r: Array[Vector3] = []
	var bot_l: Array[Vector3] = []
	var bot_c: Array[Vector3] = []
	var bot_r: Array[Vector3] = []
	var norm_u: Array[Vector3] = []

	for i in range(sl + 1):
		var u := float(i) / float(sl)
		var z := u * length
		var y := sin(u * PI) * arch_h + u * u * droop_y
		var hw := width * 0.5 * pow(maxf(0.0, sin(u * PI)), 0.72)
		if i == 0:
			hw = width * 0.08
		elif i == sl:
			hw = 0.002
		var fold_y := hw * v_fold
		var dy_du := cos(u * PI) * PI * arch_h + 2.0 * u * droop_y
		var tang := Vector3(0.0, dy_du, maxf(length, 0.01)).normalized()
		var n_up := Vector3(0.0, tang.z, -tang.y).normalized()
		var n_w := (b * n_up).normalized()
		norm_u.append(n_w)

		var pc := Vector3(0.0, y, z)
		var pl := Vector3(-hw, y + fold_y, z)
		var pr := Vector3(hw, y + fold_y, z)
		top_c.append(origin + b * (pc + n_up * ht))
		top_l.append(origin + b * (pl + n_up * (ht * 0.65)))
		top_r.append(origin + b * (pr + n_up * (ht * 0.65)))
		bot_c.append(origin + b * (pc - n_up * ht))
		bot_l.append(origin + b * (pl - n_up * (ht * 0.65)))
		bot_r.append(origin + b * (pr - n_up * (ht * 0.65)))

	for i in range(sl):
		var n0 := norm_u[i]
		var n1 := norm_u[i + 1]
		var nl0 := (n0 + (b * Vector3(-0.28, 0.15, 0.0))).normalized()
		var nl1 := (n1 + (b * Vector3(-0.28, 0.15, 0.0))).normalized()
		var nr0 := (n0 + (b * Vector3(0.28, 0.15, 0.0))).normalized()
		var nr1 := (n1 + (b * Vector3(0.28, 0.15, 0.0))).normalized()
		# Upper left & right facets
		sctx.emit_quad(slot, top_c[i], top_c[i + 1], top_l[i + 1], top_l[i], n0, n1, nl1, nl0, ramp)
		sctx.emit_quad(slot, top_c[i], top_r[i], top_r[i + 1], top_c[i + 1], n0, nr0, nr1, n1, ramp)
		# Lower left & right facets
		sctx.emit_quad(slot, bot_c[i], bot_l[i], bot_l[i + 1], bot_c[i + 1], -n0, -nl0, -nl1, -n1, ramp)
		sctx.emit_quad(slot, bot_c[i], bot_c[i + 1], bot_r[i + 1], bot_r[i], -n0, -n1, -nr1, -nr0, ramp)
		# Solid rim edges
		var el := (b * Vector3.LEFT).normalized()
		var er := (b * Vector3.RIGHT).normalized()
		sctx.emit_quad(slot, top_l[i], bot_l[i], bot_l[i + 1], top_l[i + 1], el, el, el, el, ramp)
		sctx.emit_quad(slot, top_r[i], top_r[i + 1], bot_r[i + 1], bot_r[i], er, er, er, er, ramp)


static func add_cupped_petal(
	sctx: Sculpt.SculptCtx,
	origin: Vector3,
	length: float,
	width: float,
	cup_depth: float,
	tip_curl: float,
	rot_deg: Vector3,
	ramp: String,
	slot: String = "foliage",
	pointed: bool = false,
	thickness: float = 0.011
) -> void:
	## Sculpted 3D cupped flower petal extending along local +Z from origin with smooth normals!
	var b := Sculpt._basis_from_deg(rot_deg)
	var sl := 4
	var ht := maxf(thickness * 0.5, 0.0035)
	var top_l: Array[Vector3] = []
	var top_c: Array[Vector3] = []
	var top_r: Array[Vector3] = []
	var bot_l: Array[Vector3] = []
	var bot_c: Array[Vector3] = []
	var bot_r: Array[Vector3] = []
	var norm_u: Array[Vector3] = []

	for i in range(sl + 1):
		var u := float(i) / float(sl)
		var z := u * length
		var y := sin(u * PI) * cup_depth - pow(u, 2.2) * tip_curl
		# Broad obovate rounded petal vs sleek pointed lily petal
		var w_prof := pow(sin(u * PI), 0.72) if pointed else (sin(pow(u, 0.72) * PI) * (0.65 + 0.35 * sin(u * PI)))
		var hw := width * 0.5 * clampf(w_prof, 0.0, 1.05)
		if i == 0:
			hw = width * 0.14
		elif i == sl:
			hw = 0.002 if pointed else width * 0.10
		var edge_lift := hw * (0.26 if not pointed else 0.18) * sin(u * PI)
		var dy_du := cos(u * PI) * PI * cup_depth - 2.2 * pow(maxf(u, 0.001), 1.2) * tip_curl
		var tang := Vector3(0.0, dy_du, maxf(length, 0.01)).normalized()
		var n_up := Vector3(0.0, tang.z, -tang.y).normalized()
		norm_u.append((b * n_up).normalized())

		var pc := Vector3(0.0, y, z)
		var pl := Vector3(-hw, y + edge_lift, z)
		var pr := Vector3(hw, y + edge_lift, z)
		top_c.append(origin + b * (pc + n_up * ht))
		top_l.append(origin + b * (pl + n_up * (ht * 0.65)))
		top_r.append(origin + b * (pr + n_up * (ht * 0.65)))
		bot_c.append(origin + b * (pc - n_up * ht))
		bot_l.append(origin + b * (pl - n_up * (ht * 0.65)))
		bot_r.append(origin + b * (pr - n_up * (ht * 0.65)))

	for i in range(sl):
		var n0 := norm_u[i]
		var n1 := norm_u[i + 1]
		sctx.emit_quad(slot, top_c[i], top_c[i + 1], top_l[i + 1], top_l[i], n0, n1, n1, n0, ramp)
		sctx.emit_quad(slot, top_c[i], top_r[i], top_r[i + 1], top_c[i + 1], n0, n0, n1, n1, ramp)
		sctx.emit_quad(slot, bot_c[i], bot_l[i], bot_l[i + 1], bot_c[i + 1], -n0, -n0, -n1, -n1, ramp)
		sctx.emit_quad(slot, bot_c[i], bot_c[i + 1], bot_r[i + 1], bot_r[i], -n0, -n1, -n1, -n0, ramp)
		var el := (b * Vector3.LEFT).normalized()
		var er := (b * Vector3.RIGHT).normalized()
		sctx.emit_quad(slot, top_l[i], bot_l[i], bot_l[i + 1], top_l[i + 1], el, el, el, el, ramp)
		sctx.emit_quad(slot, top_r[i], top_r[i + 1], bot_r[i + 1], bot_r[i], er, er, er, er, ramp)


static func _add_terracotta_pot(sctx: Sculpt.SculptCtx, scale_m: float = 1.0, pot_ramp: String = "terracotta_pot", soil_ramp: String = "wood_dark") -> float:
	## Sculpted rolled-rim terracotta pot with subtle saucer base and rich soil bed; returns soil top Y.
	var prof: Array = [
		Vector2(0.118 * scale_m, 0.0),
		Vector2(0.132 * scale_m, 0.018 * scale_m),
		Vector2(0.168 * scale_m, 0.135 * scale_m),
		Vector2(0.194 * scale_m, 0.145 * scale_m),
		Vector2(0.196 * scale_m, 0.180 * scale_m),
		Vector2(0.172 * scale_m, 0.184 * scale_m),
	]
	add_lathe(sctx, Vector3.ZERO, prof, pot_ramp, 12, Vector3.ZERO, 0, 0.0, "palette", true, false)
	var soil_prof: Array = [
		Vector2(0.168 * scale_m, 0.155 * scale_m),
		Vector2(0.166 * scale_m, 0.172 * scale_m),
		Vector2(0.080 * scale_m, 0.182 * scale_m),
		Vector2(0.001, 0.185 * scale_m),
	]
	add_lathe(sctx, Vector3.ZERO, soil_prof, soil_ramp, 10, Vector3.ZERO, 0, 0.0, "palette", false, true)
	return 0.172 * scale_m


# ==============================================================================
# 2. Mendelian Flowers (8 Species x 10 Colors x 4 Stages x Wilted/Lush/Potted)
# ==============================================================================

static func _flower_ramps(color_key: String, is_wilted: bool) -> Dictionary:
	## Maps all 10 Mendelian flower colors to authentic ValleyCatalog 5-step ramps (ZERO pure black!).
	var main_r := "roof_berry_red"
	var hi_r := "fabric_coral"
	var sh_r := "roof_berry_red"
	var ctr_r := "fabric_ochre"
	match color_key:
		"red":
			main_r = "roof_berry_red"; hi_r = "fabric_coral"; sh_r = "roof_berry_red"; ctr_r = "fabric_ochre"
		"yellow":
			main_r = "fabric_ochre"; hi_r = "wall_butter"; sh_r = "roof_honey_thatch"; ctr_r = "wood_cedar"
		"white":
			main_r = "fabric_cream"; hi_r = "wall_cream"; sh_r = "wall_butter"; ctr_r = "fabric_ochre"
		"orange":
			main_r = "roof_terracotta"; hi_r = "window_night"; sh_r = "roof_terracotta"; ctr_r = "wood_dark"
		"pink":
			main_r = "wall_blush"; hi_r = "fabric_coral"; sh_r = "wall_blush"; ctr_r = "fabric_ochre"
		"purple":
			main_r = "roof_lavender"; hi_r = "wall_lavender"; sh_r = "roof_lavender"; ctr_r = "fabric_ochre"
		"blue":
			main_r = "fabric_navy"; hi_r = "sky_water"; sh_r = "roof_slate_blue"; ctr_r = "wall_butter"
		"black":
			main_r = "outline"; hi_r = "wood_dark"; sh_r = "outline"; ctr_r = "roof_terracotta"
		"green":
			main_r = "foliage_meadow"; hi_r = "wall_sage"; sh_r = "roof_moss_green"; ctr_r = "wall_butter"
		"gold":
			main_r = "brass_gold"; hi_r = "window_night"; sh_r = "fabric_ochre"; ctr_r = "window_night"
	if is_wilted and color_key != "gold":
		hi_r = "wood_drift" if color_key in ["white", "blue", "purple"] else "roof_honey_thatch"
		if color_key in ["yellow", "green"]:
			main_r = "roof_honey_thatch"
	return {"main": main_r, "hi": hi_r, "sh": sh_r, "ctr": ctr_r}


static func build_mendelian_flower(
	root: Node3D,
	item_id: String,
	item_meta: Dictionary = {},
	is_planted_outdoor: bool = false,
	catalog: ValleyCatalog = null
) -> void:
	var sp := String(item_meta.get("species", "")).strip_edges().to_lower()
	var col_k := String(item_meta.get("color", "")).strip_edges().to_lower()
	if sp.is_empty():
		for cand in ["windflower", "hyacinth", "cosmos", "tulip", "pansy", "lily", "rose", "mum"]:
			if cand in item_id:
				sp = cand
				break
	if sp.is_empty():
		sp = "rose"
	if col_k.is_empty():
		for ck in ["gold", "blue", "purple", "black", "orange", "pink", "white", "yellow", "green", "red"]:
			if item_id.ends_with("_" + ck):
				col_k = ck
				break
	if col_k.is_empty():
		col_k = "red"

	var stage := clampi(int(item_meta.get("stage", 3)), 0, 3)
	var is_wilted := bool(item_meta.get("wilted", false))
	var is_lush := bool(item_meta.get("lush", false)) and (not is_wilted)
	var base_y := 0.0

	if not is_planted_outdoor:
		var pot_mi := _get_or_build("plant_pot_std", catalog, func(sctx: Sculpt.SculptCtx) -> void:
			_add_terracotta_pot(sctx, 1.0, "terracotta_pot", "wood_dark")
		, "FlowerPotMesh", "warm", true)
		root.add_child(pot_mi)
		base_y = 0.172

	var piv := Node3D.new()
	piv.name = "StemPivot"
	piv.position = Vector3(0.0, base_y, 0.0)
	if is_wilted:
		piv.rotation_degrees.x = 18.0
		piv.scale = Vector3(0.96, 0.88, 0.96)
	elif is_lush:
		piv.scale = Vector3(1.08, 1.09, 1.08)
	root.add_child(piv)

	var slot := "foliage" if is_planted_outdoor else "palette"
	var key := "fl|%s|%s|%d|%d|%d|%s" % [sp, col_k, stage, 1 if is_wilted else 0, 1 if is_lush else 0, slot]
	var flower_mi := _get_or_build(key, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		_sculpt_mendelian_flower(sctx, sp, col_k, stage, is_wilted, is_lush, slot)
	, "FlowerMesh", "warm", true)
	piv.add_child(flower_mi)


static func _sculpt_mendelian_flower(
	sctx: Sculpt.SculptCtx,
	sp: String,
	col_k: String,
	stage: int,
	is_wilted: bool,
	is_lush: bool,
	slot: String
) -> void:
	var is_gold := (sp == "rose" and col_k == "gold")
	var is_blue_rose := (sp == "rose" and col_k == "blue")
	var ramps := _flower_ramps(col_k, is_wilted)
	var r_main := String(ramps["main"])
	var r_hi := String(ramps["hi"])
	var r_sh := String(ramps["sh"])
	var r_ctr := String(ramps["ctr"])

	var stem_r := "brass_gold" if is_gold else ("roof_honey_thatch" if is_wilted else "foliage_pine")
	var leaf_r := "brass_gold" if is_gold else ("roof_honey_thatch" if is_wilted else "foliage_meadow")
	var leaf_alt := "fabric_ochre" if is_gold else ("wood_drift" if is_wilted else "foliage_pine")

	if stage <= 0:
		# Tender baby twin-cotyledon sprout
		Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.0, 0.0), Vector3(0.008, 0.06, 0.0), Vector3(0.0, 0.125, 0.0)], [0.022, 0.018, 0.014], stem_r, 6, 1, true, true, Vector2.ONE, slot)
		add_curved_leaf(sctx, Vector3(0.0, 0.115, 0.0), 0.115, 0.068, 0.028, -0.015, Vector3(-16.0, -90.0, 0.0), leaf_r, slot, 3)
		add_curved_leaf(sctx, Vector3(0.0, 0.115, 0.0), 0.115, 0.068, 0.028, -0.015, Vector3(-16.0, 90.0, 0.0), leaf_r, slot, 3)
		return

	if stage == 1:
		# Vigorous leafy young plant
		Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.0, 0.0), Vector3(-0.012, 0.13, 0.008), Vector3(0.008, 0.27, 0.0)], [0.026, 0.022, 0.016], stem_r, 6, 2, true, true, Vector2.ONE, slot)
		add_curved_leaf(sctx, Vector3(0.0, 0.12, 0.0), 0.19, 0.105, 0.055, -0.030, Vector3(-22.0, -82.0, 0.0), leaf_r, slot, 4)
		add_curved_leaf(sctx, Vector3(0.0, 0.18, 0.0), 0.18, 0.095, 0.052, -0.026, Vector3(-26.0, 96.0, 0.0), leaf_alt, slot, 4)
		add_curved_leaf(sctx, Vector3(0.0, 0.23, 0.0), 0.13, 0.075, 0.042, -0.014, Vector3(-34.0, 12.0, 0.0), leaf_r, slot, 3)
		return

	if stage == 2:
		# Graceful budding stem with sculpted teardrop bud & calyx sepals
		Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.0, 0.0), Vector3(-0.016, 0.17, 0.012), Vector3(0.010, 0.36, 0.0)], [0.027, 0.023, 0.017], stem_r, 7, 2, true, true, Vector2.ONE, slot)
		add_curved_leaf(sctx, Vector3(0.0, 0.13, 0.0), 0.21, 0.11, 0.06, -0.032, Vector3(-24.0, -76.0, 0.0), leaf_r, slot, 4)
		add_curved_leaf(sctx, Vector3(0.0, 0.21, 0.0), 0.19, 0.10, 0.055, -0.028, Vector3(-28.0, 102.0, 0.0), leaf_alt, slot, 4)
		var bud_prof: Array = [
			Vector2(0.016, 0.0), Vector2(0.068, 0.035), Vector2(0.078, 0.078), Vector2(0.048, 0.132), Vector2(0.002, 0.162)
		]
		add_lathe(sctx, Vector3(0.010, 0.35, 0.0), bud_prof, r_main, 10, Vector3.ZERO, 5, 0.06, slot, true, true)
		for si in range(3):
			var sa := float(si) * 120.0 + 20.0
			add_curved_leaf(sctx, Vector3(0.010, 0.355, 0.0), 0.09, 0.042, 0.028, 0.012, Vector3(-62.0, sa, 0.0), stem_r, slot, 3)
		return

	# Stage 3 Full Bloom: organic curved stem + species-tailored foliage + sculptural bloom head!
	var stem_h := 0.39
	if sp == "pansy":
		stem_h = 0.29
	elif sp == "lily" or sp == "cosmos":
		stem_h = 0.43
	elif sp == "hyacinth":
		stem_h = 0.33

	var top_p := Vector3(0.014, stem_h, 0.008)
	Sculpt.add_tube_path(sctx, [
		Vector3(0.0, 0.0, 0.0),
		Vector3(-0.018, stem_h * 0.48, 0.014),
		top_p,
	], [0.028, 0.023, 0.018], stem_r, 7, 2, true, true, Vector2.ONE, slot)

	# Species-authentic foliage!
	if sp == "tulip" or sp == "hyacinth":
		# Tall upright clasping strap leaves
		var n_lv := 4 if is_lush else 3
		for li in range(n_lv):
			var la := float(li) * (360.0 / float(n_lv)) + 25.0
			add_curved_leaf(sctx, Vector3(0.0, 0.02, 0.0), 0.32 if sp == "tulip" else 0.27, 0.11, 0.04, 0.02, Vector3(-66.0, la, 0.0), leaf_r if li % 2 == 0 else leaf_alt, slot, 4)
	else:
		add_curved_leaf(sctx, Vector3(-0.008, stem_h * 0.34, 0.008), 0.22, 0.115, 0.062, -0.036, Vector3(-24.0, -78.0, 0.0), leaf_r, slot, 4)
		add_curved_leaf(sctx, Vector3(0.004, stem_h * 0.50, -0.006), 0.20, 0.105, 0.058, -0.032, Vector3(-28.0, 102.0, 0.0), leaf_alt, slot, 4)
		if is_lush:
			add_curved_leaf(sctx, Vector3(0.0, stem_h * 0.24, 0.0), 0.18, 0.095, 0.052, -0.028, Vector3(-18.0, 18.0, 0.0), leaf_r, slot, 4)

	# Calyx base under bloom
	Sculpt.add_ellipsoid(sctx, top_p + Vector3(0.0, -0.005, 0.0), Vector3(0.044, 0.028, 0.044), stem_r, Vector3.ZERO, 4, 8, 0.9, slot)

	var h_pos := top_p + Vector3(0.0, 0.012, 0.0)
	match sp:
		"rose":
			# Lush multi-tiered cupped rosette: plump inner swirl + 5 steep cupped inner petals + 6 rounded full outer petals!
			var core_slot := "glass" if (is_gold or is_blue_rose) else slot
			var core_r := "window_night" if is_gold else ("sky_water" if is_blue_rose else r_hi)
			add_lathe(sctx, h_pos + Vector3(0.0, 0.015, 0.0), [
				Vector2(0.032, 0.0), Vector2(0.072, 0.045), Vector2(0.068, 0.098), Vector2(0.034, 0.132), Vector2(0.002, 0.142)
			], core_r, 10, Vector3.ZERO, 5, 0.11, core_slot)
			for i in range(5):
				var a_deg := float(i) * 72.0 + 14.0
				var ar := deg_to_rad(a_deg)
				add_cupped_petal(sctx, h_pos + Vector3(sin(ar) * 0.042, 0.014, cos(ar) * 0.042), 0.155, 0.142, 0.052, -0.010, Vector3(-68.0, a_deg, 0.0), r_main, slot, false)
			for j in range(6):
				var a2_deg := float(j) * 60.0 + 44.0
				var ar2 := deg_to_rad(a2_deg)
				add_cupped_petal(sctx, h_pos + Vector3(sin(ar2) * 0.062, 0.008, cos(ar2) * 0.062), 0.172, 0.156, 0.048, 0.014, Vector3(-44.0, a2_deg, 0.0), r_hi if j % 2 == 0 else r_sh, slot, false)

		"tulip":
			# Plump sculpted cozy tulip chalice goblet: 3 inner + 3 staggered fuller cupped ovoid petals!
			for i in range(6):
				var a_deg := float(i) * 60.0
				var ar := deg_to_rad(a_deg)
				var is_out := (i % 2 == 1)
				var off_r := 0.056 if is_out else 0.040
				var pitch := -58.0 if is_out else -66.0
				add_cupped_petal(sctx, h_pos + Vector3(sin(ar) * off_r, 0.006, cos(ar) * off_r), 0.225, 0.168, 0.064, -0.022, Vector3(pitch, a_deg, 0.0), r_hi if is_out else r_main, slot, false)
			Sculpt.add_ellipsoid(sctx, h_pos + Vector3(0.0, 0.088, 0.0), Vector3(0.036, 0.052, 0.036), r_ctr, Vector3.ZERO, 4, 6, 1.0, slot)

		"hyacinth":
			# Dense tapered grape-cluster spike of spherical-normal star florets!
			Sculpt.add_tube_path(sctx, [h_pos, h_pos + Vector3(0.0, 0.26, 0.0)], [0.024, 0.012], stem_r, 6, 1, false, true, Vector2.ONE, slot)
			var tiers := [[7, 0.02, 0.072, 0.048], [6, 0.085, 0.064, 0.045], [5, 0.148, 0.052, 0.042], [4, 0.205, 0.038, 0.036]]
			for td_v in tiers:
				var td := td_v as Array
				var cnt := int(td[0]); var ty := float(td[1]); var tr := float(td[2]); var fr := float(td[3])
				for i in range(cnt):
					var a := float(i) * TAU / float(cnt) + ty * 14.0
					var fp := h_pos + Vector3(cos(a) * tr, ty, sin(a) * tr)
					add_foliage_puff(sctx, fp, Vector3(fr, fr * 0.92, fr), r_main if i % 2 == 0 else r_hi, Vector3.ZERO, 5, 8, 0.12, float(i) * 1.1 + ty * 7.0, 0.92, slot)
			add_foliage_puff(sctx, h_pos + Vector3(0.0, 0.258, 0.0), Vector3(0.044, 0.050, 0.044), r_hi, Vector3.ZERO, 5, 8, 0.08, 2.4, 0.9, slot)

		"cosmos":
			# Golden domed disc + 8 broad gently cupped radial ray petals!
			Sculpt.add_dome(sctx, h_pos + Vector3(0.0, 0.018, 0.0), Vector3(0.068, 0.046, 0.068), "fabric_ochre", Vector3(12.0, 0.0, 0.0), 5, 10, true, slot)
			for i in range(8):
				var a_deg := float(i) * 45.0
				var ar := deg_to_rad(a_deg)
				add_cupped_petal(sctx, h_pos + Vector3(sin(ar) * 0.042, 0.026, cos(ar) * 0.042), 0.185, 0.098, 0.024, 0.020, Vector3(-6.0 + float(i % 2) * 5.0, a_deg, 0.0), r_main if i % 2 == 0 else r_hi, slot, false)

		"lily":
			# Tilted graceful trumpet cup + 6 pointed recurved tepals + 3 arched terracotta anthers!
			var l_rot := Vector3(24.0, 0.0, 0.0)
			add_lathe(sctx, h_pos, [
				Vector2(0.022, 0.0), Vector2(0.048, 0.055), Vector2(0.088, 0.120), Vector2(0.105, 0.155)
			], r_sh, 10, l_rot, 6, 0.08, slot, true, false)
			var lb := Sculpt._basis_from_deg(l_rot)
			var rim_c := h_pos + lb * Vector3(0.0, 0.082, 0.0)
			for i in range(6):
				var a_deg := float(i) * 60.0
				var ar := deg_to_rad(a_deg)
				var base_off := lb * Vector3(sin(ar) * 0.048, 0.0, cos(ar) * 0.048)
				add_cupped_petal(sctx, rim_c + base_off, 0.19, 0.086, 0.032, 0.048, Vector3(-24.0 + 18.0 * cos(ar), a_deg, 0.0), r_main if i % 2 == 0 else r_hi, slot, true)
			for si in range(3):
				var sa := float(si) * TAU / 3.0 + 0.4
				var sp0 := h_pos + lb * Vector3(0.0, 0.04, 0.0)
				var sp1 := h_pos + lb * Vector3(cos(sa) * 0.042, 0.185, sin(sa) * 0.042)
				Sculpt.add_tube_path(sctx, [sp0, sp0.lerp(sp1, 0.55) + Vector3(0, 0.015, 0), sp1], [0.008, 0.007, 0.006], "wall_cream", 5, 1, false, true, Vector2.ONE, slot)
				Sculpt.add_ellipsoid(sctx, sp1, Vector3(0.018, 0.012, 0.024), "roof_terracotta", Vector3.ZERO, 4, 6, 1.0, slot)

		"windflower":
			# 5 broad velvety overlapping saucer petals + dark plum ring + lime-green eye!
			Sculpt.add_dome(sctx, h_pos + Vector3(0.0, 0.022, 0.0), Vector3(0.064, 0.034, 0.064), "outline", Vector3.ZERO, 4, 10, true, slot)
			Sculpt.add_dome(sctx, h_pos + Vector3(0.0, 0.044, 0.0), Vector3(0.038, 0.028, 0.038), "foliage_meadow", Vector3.ZERO, 4, 8, true, slot)
			for i in range(5):
				var a_deg := float(i) * 72.0 + 18.0
				var ar := deg_to_rad(a_deg)
				add_cupped_petal(sctx, h_pos + Vector3(sin(ar) * 0.028, 0.020, cos(ar) * 0.028), 0.185, 0.182, 0.034, 0.008, Vector3(-18.0, a_deg, 0.0), r_main if i % 2 == 0 else r_hi, slot, false)

		"pansy":
			# Full wide butterfly-face 5 overlapping rounded petals with dark velvet center & sunny eye!
			var p_ctr := h_pos + Vector3(0.0, 0.065, 0.012)
			var pansy_specs := [
				[Vector3(-0.048, 0.044, -0.024), 0.158, 0.152, Vector3(-66.0, -32.0, 0.0), r_main],
				[Vector3( 0.048, 0.044, -0.024), 0.158, 0.152, Vector3(-66.0,  32.0, 0.0), r_main],
				[Vector3(-0.060, 0.004,  0.006), 0.154, 0.148, Vector3(-32.0, -78.0, 0.0), r_main],
				[Vector3( 0.060, 0.004,  0.006), 0.154, 0.148, Vector3(-32.0,  78.0, 0.0), r_main],
				[Vector3( 0.000, -0.020, 0.018), 0.168, 0.172, Vector3( -6.0,   0.0, 0.0), r_hi],
			]
			for ps_v in pansy_specs:
				var ps := ps_v as Array
				add_cupped_petal(sctx, p_ctr + (ps[0] as Vector3) * 0.36, float(ps[1]), float(ps[2]), 0.028, 0.010, ps[3] as Vector3, String(ps[4]), slot, false)
			Sculpt.add_ellipsoid(sctx, p_ctr + Vector3(0.0, 0.008, 0.036), Vector3(0.042, 0.034, 0.020), "outline" if col_k != "black" else "wall_butter", Vector3.ZERO, 4, 8, 1.0, slot)
			Sculpt.add_ellipsoid(sctx, p_ctr + Vector3(0.0, 0.008, 0.048), Vector3(0.022, 0.020, 0.015), "fabric_ochre", Vector3.ZERO, 4, 6, 1.0, slot)

		"mum":
			# Pom-pom spherical core ringed by 3 lush tiers of slender curved chrysanthemum quill petals!
			add_foliage_puff(sctx, h_pos + Vector3(0.0, 0.068, 0.0), Vector3(0.095, 0.082, 0.095), r_sh, Vector3.ZERO, 5, 9, 0.08, 0.5, 0.92, slot)
			var m_rings := [[9, 0.025, 0.062, -16.0, 0.125], [8, 0.072, 0.056, -42.0, 0.115], [6, 0.115, 0.036, -68.0, 0.092]]
			for mr_v in m_rings:
				var mr := mr_v as Array
				var cnt := int(mr[0]); var ry := float(mr[1]); var rr := float(mr[2]); var pitch := float(mr[3]); var plen := float(mr[4])
				for i in range(cnt):
					var a_deg := float(i) * (360.0 / float(cnt)) + ry * 210.0
					var ar := deg_to_rad(a_deg)
					add_cupped_petal(sctx, h_pos + Vector3(sin(ar) * rr, ry, cos(ar) * rr), plen, 0.058, 0.022, -0.012, Vector3(pitch, a_deg, 0.0), r_main if i % 2 == 0 else r_hi, slot, true)


# ==============================================================================
# 3. Five-Star Cliff-Edge Lily of the Valley (Zero BoxMesh!)
# ==============================================================================

static func build_lily_of_valley(root: Node3D, is_planted_outdoor: bool = false, catalog: ValleyCatalog = null) -> void:
	var base_y := 0.0
	var slot := "foliage" if is_planted_outdoor else "palette"
	if not is_planted_outdoor:
		var pot_mi := _get_or_build("plant_pot_moss", catalog, func(sctx: Sculpt.SculptCtx) -> void:
			_add_terracotta_pot(sctx, 1.05, "terracotta_pot", "roof_moss_green")
		, "LilyPotMesh", "warm", true)
		root.add_child(pot_mi)
		base_y = 0.180

	# Twin arching broad emerald clasping leaves
	var leaves_mi := _get_or_build("lily_leaves|" + slot, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		add_curved_leaf(sctx, Vector3(-0.04, 0.0, 0.02), 0.44, 0.185, 0.08, -0.04, Vector3(-62.0, -52.0, 0.0), "foliage_pine", slot, 5, 0.015, 0.22)
		add_curved_leaf(sctx, Vector3(0.03, 0.0, -0.02), 0.40, 0.170, 0.075, -0.035, Vector3(-66.0, 128.0, 0.0), "foliage_meadow", slot, 5, 0.015, 0.22)
	, "LilyLeavesMesh", "warm", true)
	leaves_mi.position = Vector3(0.0, base_y, 0.0)
	root.add_child(leaves_mi)

	# Animated graceful arched stem pivot (kept as StemArchPivot for isle_world_props!)
	var piv := Node3D.new()
	piv.name = "StemArchPivot"
	piv.position = Vector3(0.0, base_y, 0.0)
	root.add_child(piv)

	var arch_mi := _get_or_build("lily_arch|" + slot, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		var stem_pts := [
			Vector3(-0.02, 0.0, 0.0),
			Vector3(-0.01, 0.24, 0.0),
			Vector3(0.09, 0.45, 0.0),
			Vector3(0.25, 0.56, 0.0),
			Vector3(0.41, 0.51, 0.0),
		]
		Sculpt.add_tube_path(sctx, stem_pts, [0.024, 0.020, 0.017, 0.014, 0.010], "foliage_meadow", 7, 3, true, true, Vector2.ONE, slot)
		var bell_offs := [
			Vector3(0.06, 0.37, 0.02),
			Vector3(0.15, 0.46, -0.02),
			Vector3(0.24, 0.52, 0.02),
			Vector3(0.33, 0.53, -0.01),
			Vector3(0.41, 0.48, 0.01),
		]
		var bell_sc := [1.06, 1.00, 0.94, 0.88, 0.80]
		for bi in range(bell_offs.size()):
			var bo := bell_offs[bi] as Vector3
			var s := float(bell_sc[bi])
			Sculpt.add_tube_path(sctx, [bo + Vector3(0.0, 0.065 * s, 0.0), bo + Vector3(0.0, 0.015 * s, 0.0)], [0.008 * s, 0.007 * s], "foliage_meadow", 5, 1, false, true, Vector2.ONE, slot)
			var bell_prof: Array = [
				Vector2(0.068 * s, -0.068 * s),
				Vector2(0.056 * s, -0.044 * s),
				Vector2(0.052 * s, -0.008 * s),
				Vector2(0.036 * s,  0.022 * s),
				Vector2(0.004 * s,  0.032 * s),
			]
			add_lathe(sctx, bo, bell_prof, "fabric_cream", 10, Vector3.ZERO, 6, 0.14, slot, false, true)
			Sculpt.add_ellipsoid(sctx, bo + Vector3(0.0, -0.052 * s, 0.0), Vector3.ONE * (0.022 * s), "fabric_ochre", Vector3.ZERO, 4, 6, 1.0, slot)
	, "LilyStemBellsMesh", "warm", true)
	piv.add_child(arch_mi)


# ==============================================================================
# 4. Planted Crops (6 Species x 4 Stages x 1..3 Yields x Watered/Wilted/Lush)
# ==============================================================================

static func build_planted_crop(
	crop_type: String,
	stage: int,
	yield_count: int,
	is_watered: bool,
	produce_id: String = "",
	is_wilted: bool = false,
	is_lush: bool = false,
	catalog: ValleyCatalog = null
) -> Node3D:
	var root := Node3D.new()
	root.name = "PlantedCrop_%s" % crop_type
	var stg := clampi(stage, 0, 3)
	var yld := clampi(yield_count, 1, 3)
	var pk_col := "orange"
	if produce_id == "crop_pumpkin_yellow": pk_col = "yellow"
	elif produce_id == "crop_pumpkin_white": pk_col = "white"
	elif produce_id == "crop_pumpkin_green": pk_col = "green"

	# 1. Sculpted rounded tilled soil bed (palette slot, never sways!)
	var soil_key := "soil|%d|%d|%d" % [1 if is_watered else 0, 1 if is_wilted else 0, 1 if is_lush else 0]
	var soil_mi := _get_or_build(soil_key, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		var soil_r := "wood_dark" if (is_watered or is_lush) else ("wood_drift" if is_wilted else "wood_cedar")
		var top_r := "wood_dark" if is_watered else ("wood_oak" if is_wilted else "wood_dark")
		add_lathe(sctx, Vector3.ZERO, [
			Vector2(0.45, 0.0), Vector2(0.42, 0.055), Vector2(0.32, 0.095), Vector2(0.14, 0.108), Vector2(0.002, 0.112)
		], soil_r, 12, Vector3.ZERO, 6, 0.04, "palette", true, true)
		add_lathe(sctx, Vector3(0.0, 0.02, 0.0), [
			Vector2(0.30, 0.068), Vector2(0.24, 0.092), Vector2(0.002, 0.098)
		], top_r, 10, Vector3.ZERO, 0, 0.0, "palette", false, true)
	, "SoilBedMesh", "warm", false)
	root.add_child(soil_mi)

	# 2. Living wind-swaying foliage + stage/yield produce!
	var holder := Node3D.new()
	holder.name = "CropFoliage"
	if is_wilted:
		holder.scale = Vector3(0.94, 0.84, 0.94)
		holder.rotation_degrees.x = 11.0
	elif is_lush:
		holder.scale = Vector3(1.08, 1.10, 1.08)
	root.add_child(holder)

	var c_key := "crop|%s|%d|%d|%d|%s|%d|%d" % [crop_type, stg, yld, 1 if is_watered else 0, pk_col, 1 if is_wilted else 0, 1 if is_lush else 0]
	var crop_mi := _get_or_build(c_key, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		_sculpt_planted_crop(sctx, crop_type, stg, yld, is_watered, pk_col, is_wilted)
	, "CropMesh", "warm", true)
	holder.add_child(crop_mi)
	return root


static func _sculpt_planted_crop(
	sctx: Sculpt.SculptCtx,
	crop_type: String,
	stg: int,
	yld: int,
	is_watered: bool,
	pk_col: String,
	is_wilted: bool
) -> void:
	var leaf_r := "roof_honey_thatch" if is_wilted else "foliage_meadow"
	var leaf_dk := "wood_drift" if is_wilted else "foliage_pine"
	var leaf_h := 0.24 if stg == 0 else (0.50 if stg == 1 else (0.68 if stg == 2 else 0.82))

	if stg == 0:
		Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.09, 0.0), Vector3(0.0, 0.17, 0.0)], [0.022, 0.016], leaf_dk, 6, 1, false, true, Vector2.ONE, "foliage")
		add_curved_leaf(sctx, Vector3(0.0, 0.16, 0.0), 0.16, 0.09, 0.042, -0.02, Vector3(-18.0, -85.0, 0.0), leaf_r, "foliage", 4)
		add_curved_leaf(sctx, Vector3(0.0, 0.16, 0.0), 0.16, 0.09, 0.042, -0.02, Vector3(-18.0, 95.0, 0.0), leaf_r, "foliage", 4)
	else:
		match crop_type:
			"wheat":
				var cnt := 4 if stg == 1 else (6 if stg == 2 else (4 if yld == 1 else (6 if yld == 2 else 9)))
				var stalk_r := leaf_r if stg == 1 else ("roof_honey_thatch" if stg == 2 else "fabric_ochre")
				var ear_r := "foliage_meadow" if stg == 2 else "brass_gold"
				# Lush arched basal wheat blades anchoring the stalks into the soil bed!
				for bi in range(6):
					var ba := float(bi) * 60.0 + 18.0
					add_curved_leaf(sctx, Vector3(0.0, 0.10, 0.0), 0.34, 0.072, 0.11, -0.06, Vector3(-42.0, ba, 0.0), leaf_r if stg <= 1 else "roof_honey_thatch", "foliage", 4)
				for i in range(cnt):
					var ang := float(i) * TAU / float(cnt) + 0.3
					var rad := 0.04 if (i == 0 and cnt <= 4) else (0.13 + float(i % 2) * 0.07)
					var px := cos(ang) * rad
					var pz := sin(ang) * rad
					var h_w := (0.42 if stg == 1 else (0.56 if stg == 2 else 0.66)) + float(i % 3) * 0.04
					var lean := 0.12 if stg >= 3 else 0.05
					var tip := Vector3(px + cos(ang) * lean, 0.09 + h_w, pz + sin(ang) * lean)
					Sculpt.add_tube_path(sctx, [
						Vector3(px, 0.09, pz),
						Vector3(px + cos(ang) * (lean * 0.35), 0.09 + h_w * 0.55, pz + sin(ang) * (lean * 0.35)),
						tip,
					], [0.022, 0.018, 0.013], stalk_r, 5, 2, false, true, Vector2.ONE, "foliage")
					if stg >= 2:
						# Full multi-bead nodding golden wheat ear
						add_lathe(sctx, tip, [
							Vector2(0.014, -0.02), Vector2(0.052, 0.03), Vector2(0.044, 0.075), Vector2(0.056, 0.115), Vector2(0.040, 0.165), Vector2(0.024, 0.21), Vector2(0.002, 0.245)
						], ear_r, 8, Vector3(26.0 * sin(ang), -rad_to_deg(ang), -26.0 * cos(ang)), 4, 0.14, "foliage")

			"tomato":
				# Tapered cedar A-frame stakes + cloud-puff leafy vine + blossoms or 1..3 sculpted red tomatoes!
				Sculpt.add_tube_path(sctx, [Vector3(-0.22, 0.08, -0.08), Vector3(-0.04, 0.92, -0.04)], [0.028, 0.020], "wood_cedar", 6, 1, false, true, Vector2.ONE, "palette")
				Sculpt.add_tube_path(sctx, [Vector3( 0.22, 0.08, -0.08), Vector3( 0.04, 0.92, -0.04)], [0.028, 0.020], "wood_cedar", 6, 1, false, true, Vector2.ONE, "palette")
				Sculpt.add_tube_path(sctx, [Vector3(-0.17, 0.44, -0.06), Vector3(0.17, 0.44, -0.06)], [0.018, 0.018], "wood_dark", 5, 1, true, true, Vector2.ONE, "palette")
				var bh := 0.36 if stg == 1 else (0.52 if stg == 2 else 0.58)
				add_foliage_puff(sctx, Vector3(0.0, bh * 0.78, 0.0), Vector3(0.24, bh * 0.56, 0.20), leaf_dk, Vector3.ZERO, 6, 10, 0.12, 0.4, 0.85, "foliage")
				add_foliage_puff(sctx, Vector3(-0.10, bh * 0.96, 0.04), Vector3(0.18, 0.18, 0.16), leaf_r, Vector3.ZERO, 5, 9, 0.11, 1.7, 0.85, "foliage")
				add_foliage_puff(sctx, Vector3(0.11, bh * 1.04, -0.02), Vector3(0.17, 0.17, 0.15), leaf_r, Vector3.ZERO, 5, 9, 0.11, 3.1, 0.85, "foliage")
				if stg == 2:
					for fp_v in [Vector3(-0.14, 0.46, 0.17), Vector3(0.14, 0.58, 0.15), Vector3(0.0, 0.68, 0.13)]:
						Sculpt.add_ellipsoid(sctx, fp_v as Vector3, Vector3(0.046, 0.042, 0.046), "fabric_ochre", Vector3.ZERO, 4, 8, 1.0, "foliage")
				elif stg == 3:
					var t_pts := [Vector3(0.02, 0.46, 0.19), Vector3(-0.16, 0.40, 0.17), Vector3(0.16, 0.58, 0.16)]
					for ti in range(yld):
						var tp := t_pts[ti] as Vector3
						add_lathe(sctx, tp + Vector3(0.0, -0.09, 0.0), [
							Vector2(0.002, 0.0), Vector2(0.078, 0.025), Vector2(0.105, 0.085), Vector2(0.088, 0.148), Vector2(0.022, 0.172)
						], "roof_berry_red", 10, Vector3.ZERO, 5, 0.05, "foliage")
						for ci in range(4):
							add_curved_leaf(sctx, tp + Vector3(0.0, 0.082, 0.0), 0.065, 0.032, 0.012, -0.015, Vector3(8.0, float(ci) * 90.0 + 25.0, 0.0), leaf_dk, "foliage", 3)

			"potato":
				# Layered arched potato foliage mound + blossoms (stage 2) or 1..3 sculpted golden tubers (stage 3)
				add_foliage_puff(sctx, Vector3(0.0, 0.28, 0.0), Vector3(0.28, 0.20, 0.25), leaf_dk, Vector3.ZERO, 6, 10, 0.12, 0.9, 0.78, "foliage")
				for li in range(5):
					var la := float(li) * 72.0 + 18.0
					add_curved_leaf(sctx, Vector3(0.0, 0.24, 0.0), 0.28, 0.145, 0.08, -0.06, Vector3(-16.0, la, 0.0), leaf_r if li % 2 == 0 else leaf_dk, "foliage", 4)
				if stg == 2:
					Sculpt.add_ellipsoid(sctx, Vector3(-0.08, 0.48, 0.06), Vector3(0.052, 0.036, 0.052), "wall_lavender", Vector3.ZERO, 4, 8, 1.0, "foliage")
					Sculpt.add_ellipsoid(sctx, Vector3(0.10, 0.46, -0.04), Vector3(0.052, 0.036, 0.052), "fabric_cream", Vector3.ZERO, 4, 8, 1.0, "foliage")
				elif stg == 3:
					var p_pts := [Vector3(0.0, 0.13, 0.24), Vector3(-0.21, 0.13, 0.15), Vector3(0.21, 0.13, 0.12)]
					for pi in range(yld):
						add_foliage_puff(sctx, p_pts[pi] as Vector3, Vector3(0.135, 0.088, 0.102), "wood_oak", Vector3(0.0, float(pi) * 42.0, 8.0), 5, 9, 0.09, float(pi) * 2.1, 0.85, "palette")

			"carrot":
				var c_pts := [Vector3(0.0, 0.10, 0.04), Vector3(-0.17, 0.10, 0.09), Vector3(0.17, 0.10, -0.06)]
				var cnt_c := 1 if stg < 3 else yld
				for ci in range(cnt_c):
					var cp := c_pts[ci] as Vector3
					var fh := 0.22 if stg == 1 else (0.30 if stg == 2 else 0.34)
					for fi in range(5):
						var fa := float(fi) * 72.0 + float(ci) * 25.0
						add_curved_leaf(sctx, cp + Vector3(0.0, 0.06, 0.0), fh, 0.082, 0.07, -0.05, Vector3(-52.0, fa, 0.0), leaf_r if fi % 2 == 0 else leaf_dk, "foliage", 4)
					if stg == 3:
						add_lathe(sctx, cp + Vector3(0.0, -0.02, 0.0), [
							Vector2(0.044, 0.0), Vector2(0.078, 0.085), Vector2(0.070, 0.122), Vector2(0.022, 0.138), Vector2(0.002, 0.142)
						], "roof_terracotta", 10, Vector3.ZERO, 0, 0.0, "palette")

			"sugarcane":
				var s_pts := [Vector3(0.0, 0.09, 0.0), Vector3(-0.17, 0.09, 0.09), Vector3(0.17, 0.09, -0.06)]
				var cnt_s := 1 if stg < 3 else yld
				var cane_h := 0.56 if stg == 1 else (0.80 if stg == 2 else 1.02)
				for si in range(cnt_s):
					var sp_p := s_pts[si] as Vector3
					var ch := cane_h - float(si) * 0.09
					var lean_x := 0.025 * float(si - 1)
					Sculpt.add_tube_path(sctx, [
						sp_p,
						sp_p + Vector3(lean_x * 0.5, ch * 0.5, 0.01),
						sp_p + Vector3(lean_x, ch, 0.0),
					], [0.048, 0.044, 0.038], leaf_r, 8, 2, false, true, Vector2.ONE, "foliage")
					# Crisp narrow cream bamboo-joint node collars!
					for nj in range(3):
						var u_n := 0.24 + float(nj) * 0.25
						add_lathe(sctx, sp_p + Vector3(lean_x * u_n, ch * u_n, 0.005), [
							Vector2(0.046, 0.0), Vector2(0.053, 0.012), Vector2(0.046, 0.024)
						], "fabric_cream", 8, Vector3.ZERO, 0, 0.0, "foliage", false, false)
					for li in range(3):
						var la := float(li) * 120.0 + float(si) * 40.0
						add_curved_leaf(sctx, sp_p + Vector3(lean_x * 0.85, ch * (0.68 + float(li) * 0.12), 0.0), 0.36, 0.080, 0.09, -0.08, Vector3(-24.0, la, 0.0), leaf_dk if li % 2 == 1 else leaf_r, "foliage", 4)

			"pumpkin":
				# Sprawling scalloped vine leaves + golden squash blooms (stage 2) or 1..3 genuinely 8-ribbed pumpkins!
				for li in range(6):
					var la := float(li) * 60.0 + 12.0
					add_curved_leaf(sctx, Vector3(0.0, 0.12, 0.0), 0.36, 0.22, 0.07, -0.06, Vector3(-12.0, la, 0.0), leaf_dk if li % 2 == 0 else leaf_r, "foliage", 4)
				if stg == 2:
					Sculpt.add_dome(sctx, Vector3(-0.14, 0.22, 0.13), Vector3(0.075, 0.058, 0.075), "fabric_ochre", Vector3(14.0, 0.0, 0.0), 5, 8, true, "foliage")
					Sculpt.add_dome(sctx, Vector3( 0.14, 0.22, -0.08), Vector3(0.075, 0.058, 0.075), "fabric_ochre", Vector3(-10.0, 0.0, 0.0), 5, 8, true, "foliage")
				elif stg == 3:
					var pk_r := "roof_terracotta"
					if pk_col == "yellow": pk_r = "fabric_ochre"
					elif pk_col == "white": pk_r = "fabric_cream"
					elif pk_col == "green": pk_r = "foliage_pine"
					var pk_pts := [[Vector3(0.0, 0.09, 0.04), 0.21], [Vector3(-0.21, 0.09, 0.15), 0.155], [Vector3(0.21, 0.09, -0.09), 0.145]]
					for pki in range(yld):
						var pp := pk_pts[pki][0] as Vector3
						var pr := float(pk_pts[pki][1])
						_add_ribbed_pumpkin_sculpt(sctx, pp, pr, pk_r, "palette")

	if is_watered:
		# 3 glistening sky-water dewdrops resting directly on the foliage height of THIS crop species!
		var dew_y := 0.24 if stg == 0 else (0.28 if crop_type in ["carrot", "pumpkin", "potato"] else leaf_h * 0.54)
		var drops := [Vector3(-0.14, dew_y, 0.14), Vector3(0.15, dew_y + 0.05, -0.06), Vector3(0.02, dew_y - 0.02, 0.18)]
		for dp_v in drops:
			Sculpt.add_ellipsoid(sctx, dp_v as Vector3, Vector3(0.028, 0.034, 0.028), "sky_water", Vector3.ZERO, 4, 6, 1.0, "glass")


static func _add_ribbed_pumpkin_sculpt(sctx: Sculpt.SculptCtx, base_pos: Vector3, rad: float, ramp: String, slot: String = "palette") -> void:
	var prof: Array = [
		Vector2(0.002, 0.01 * rad),
		Vector2(0.72 * rad, 0.06 * rad),
		Vector2(1.04 * rad, 0.45 * rad),
		Vector2(0.98 * rad, 0.92 * rad),
		Vector2(0.62 * rad, 1.24 * rad),
		Vector2(0.18 * rad, 1.16 * rad),
		Vector2(0.002, 1.08 * rad),
	]
	add_lathe(sctx, base_pos, prof, ramp, 16, Vector3.ZERO, 8, 0.11, slot, true, true)
	# Curled woody pumpkin stem
	Sculpt.add_tube_path(sctx, [
		base_pos + Vector3(0.0, 1.10 * rad, 0.0),
		base_pos + Vector3(0.05 * rad, 1.42 * rad, 0.02 * rad),
		base_pos + Vector3(0.18 * rad, 1.56 * rad, 0.06 * rad),
	], [0.18 * rad, 0.12 * rad, 0.07 * rad], "wood_dark", 6, 2, false, true, Vector2.ONE, slot)


# ==============================================================================
# 5. Harvested Crops & Turnips (Pocket Thumbnails & Ground Drops)
# ==============================================================================

static func build_harvested_crop(root: Node3D, item_id: String, catalog: ValleyCatalog = null) -> void:
	var mi := _get_or_build("hcrop|" + item_id, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		match item_id:
			"crop_wheat":
				for i in range(5):
					var ox := (float(i) - 2.0) * 0.062
					var oz := (0.04 if i % 2 == 0 else -0.04)
					Sculpt.add_tube_path(sctx, [Vector3(ox * 0.55, 0.02, oz * 0.5), Vector3(ox * 0.8, 0.25, oz), Vector3(ox * 1.35, 0.48, oz * 1.1)], [0.024, 0.020, 0.014], "roof_honey_thatch", 6, 2, true, true)
					add_lathe(sctx, Vector3(ox * 1.35, 0.46, oz * 1.1), [
						Vector2(0.012, 0.0), Vector2(0.048, 0.04), Vector2(0.052, 0.095), Vector2(0.002, 0.16)
					], "brass_gold", 8, Vector3(0.0, 0.0, -ox * 90.0), 4, 0.12)
				add_lathe(sctx, Vector3(0.0, 0.19, 0.0), [
					Vector2(0.138, 0.0), Vector2(0.145, 0.032), Vector2(0.138, 0.064)
				], "terracotta_pot", 12)
			"crop_tomato":
				for tp_v in [[Vector3(-0.12, 0.02, 0.0), 0.175], [Vector3(0.13, 0.02, 0.06), 0.155]]:
					var tp := tp_v[0] as Vector3; var r := float(tp_v[1])
					add_lathe(sctx, tp, [
						Vector2(0.002, 0.0), Vector2(0.75 * r, 0.22 * r), Vector2(1.04 * r, 0.85 * r), Vector2(0.86 * r, 1.48 * r), Vector2(0.24 * r, 1.72 * r), Vector2(0.002, 1.62 * r)
					], "roof_berry_red", 12, Vector3.ZERO, 5, 0.05)
					for ci in range(5):
						add_curved_leaf(sctx, tp + Vector3(0.0, 1.66 * r, 0.0), 0.10, 0.042, 0.015, -0.02, Vector3(6.0, float(ci) * 72.0, 0.0), "foliage_pine", "palette", 3)
			"crop_potato":
				add_foliage_puff(sctx, Vector3(-0.10, 0.15, 0.0), Vector3(0.19, 0.125, 0.14), "wood_oak", Vector3(0.0, 18.0, 6.0), 6, 10, 0.09, 0.5, 0.88, "palette")
				add_foliage_puff(sctx, Vector3( 0.14, 0.13, 0.08), Vector3(0.16, 0.112, 0.125), "wood_cedar", Vector3(0.0, -32.0, -5.0), 6, 10, 0.09, 2.2, 0.88, "palette")
			"crop_carrot":
				for ci in range(2):
					var ox := -0.10 if ci == 0 else 0.10
					var rz := -14.0 if ci == 0 else 14.0
					add_lathe(sctx, Vector3(ox, 0.04, 0.0), [
						Vector2(0.016, 0.0), Vector2(0.045, 0.14), Vector2(0.084, 0.30), Vector2(0.092, 0.36), Vector2(0.032, 0.385), Vector2(0.002, 0.39)
					], "roof_terracotta", 10, Vector3(0.0, 0.0, rz))
					for fi in range(4):
						add_curved_leaf(sctx, Vector3(ox - sin(deg_to_rad(rz)) * 0.36, 0.39, 0.0), 0.22, 0.072, 0.05, -0.03, Vector3(-48.0, float(fi) * 90.0 + 25.0, 0.0), "foliage_meadow", "palette", 3)
			"crop_sugarcane":
				for si in range(3):
					var ox := (float(si) - 1.0) * 0.105
					Sculpt.add_tube_path(sctx, [Vector3(ox, 0.02, 0.0), Vector3(ox, 0.54, 0.0)], [0.050, 0.046], "foliage_meadow", 8, 2, true, true, Vector2.ONE, "palette", "fabric_cream", 2)
				add_lathe(sctx, Vector3(0.0, 0.24, 0.0), [
					Vector2(0.16, 0.0), Vector2(0.168, 0.035), Vector2(0.16, 0.07)
				], "wood_cedar", 12)
			_:
				var pk_r := "roof_terracotta"
				if item_id == "crop_pumpkin_yellow": pk_r = "fabric_ochre"
				elif item_id == "crop_pumpkin_white": pk_r = "fabric_cream"
				elif item_id == "crop_pumpkin_green": pk_r = "foliage_pine"
				_add_ribbed_pumpkin_sculpt(sctx, Vector3(0.0, 0.02, 0.0), 0.26, pk_r, "palette")
	, "HarvestedCropMesh", "warm", true)
	root.add_child(mi)


static func build_turnip(root: Node3D, spoiled: bool, catalog: ValleyCatalog = null) -> void:
	var mi := _get_or_build("turnip|%d" % (1 if spoiled else 0), catalog, func(sctx: Sculpt.SculptCtx) -> void:
		var body_r := "wood_drift" if spoiled else "fabric_cream"
		var top_r := "wood_dark" if spoiled else "wall_lavender"
		var leaf_r := "wood_dark" if spoiled else "foliage_meadow"
		add_lathe(sctx, Vector3(0.0, 0.02, 0.0), [
			Vector2(0.015, 0.0), Vector2(0.095, 0.055), Vector2(0.24, 0.17), Vector2(0.26, 0.28), Vector2(0.19, 0.38), Vector2(0.05, 0.43), Vector2(0.002, 0.44)
		], body_r, 12, Vector3.ZERO, 0, 0.0, "palette", true, true, top_r, 3)
		for li in range(4):
			add_curved_leaf(sctx, Vector3(0.0, 0.42, 0.0), 0.28, 0.13, 0.07, -0.05, Vector3(-48.0, float(li) * 90.0 + 20.0, 0.0), leaf_r, "palette", 4)
	, "TurnipMesh", "warm", true)
	root.add_child(mi)


# ==============================================================================
# 6. All 6 Fruits (Shared by Pocket/Ground Items & Hanging Tree Fruits!)
# ==============================================================================

static func build_fruit(root: Node3D, item_id: String, catalog: ValleyCatalog = null, wind_hanging: bool = false) -> void:
	var slot := "foliage" if wind_hanging else "palette"
	var mi := _get_or_build("fruit|%s|%s" % [item_id, slot], catalog, func(sctx: Sculpt.SculptCtx) -> void:
		match item_id:
			"fruit_apple":
				add_lathe(sctx, Vector3(0.0, 0.02, 0.0), [
					Vector2(0.002, 0.04), Vector2(0.16, 0.02), Vector2(0.255, 0.17), Vector2(0.265, 0.32), Vector2(0.20, 0.45), Vector2(0.06, 0.46), Vector2(0.002, 0.41)
				], "roof_berry_red", 12, Vector3.ZERO, 5, 0.04, slot)
				Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.42, 0.0), Vector3(0.02, 0.54, 0.01), Vector3(0.05, 0.60, 0.02)], [0.024, 0.020, 0.018], "wood_dark", 6, 1, false, true, Vector2.ONE, slot)
				add_curved_leaf(sctx, Vector3(0.02, 0.51, 0.01), 0.22, 0.115, 0.045, -0.02, Vector3(-16.0, 78.0, 0.0), "foliage_meadow", slot, 4)
			"fruit_pear":
				add_lathe(sctx, Vector3(0.0, 0.02, 0.0), [
					Vector2(0.002, 0.02), Vector2(0.16, 0.03), Vector2(0.245, 0.16), Vector2(0.215, 0.29), Vector2(0.145, 0.40), Vector2(0.11, 0.50), Vector2(0.035, 0.56), Vector2(0.002, 0.565)
				], "foliage_meadow", 12, Vector3.ZERO, 0, 0.0, slot)
				Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.55, 0.0), Vector3(0.03, 0.66, 0.0)], [0.022, 0.016], "wood_dark", 6, 1, false, true, Vector2.ONE, slot)
				add_curved_leaf(sctx, Vector3(0.01, 0.59, 0.0), 0.20, 0.105, 0.042, -0.02, Vector3(-12.0, 88.0, 0.0), "foliage_pine", slot, 4)
			"fruit_peach":
				Sculpt.add_ellipsoid(sctx, Vector3(-0.07, 0.25, 0.0), Vector3(0.20, 0.23, 0.21), "fabric_coral", Vector3(0.0, 0.0, -8.0), 7, 10, 0.92, slot)
				Sculpt.add_ellipsoid(sctx, Vector3( 0.07, 0.25, 0.0), Vector3(0.20, 0.23, 0.21), "fabric_coral", Vector3(0.0, 0.0, 8.0), 7, 10, 0.92, slot)
				Sculpt.add_ellipsoid(sctx, Vector3(0.0, 0.41, 0.02), Vector3(0.13, 0.12, 0.12), "wall_blush", Vector3.ZERO, 5, 8, 1.0, slot)
				add_curved_leaf(sctx, Vector3(0.0, 0.46, 0.0), 0.24, 0.11, 0.048, -0.02, Vector3(-14.0, 68.0, 0.0), "foliage_meadow", slot, 4)
				add_curved_leaf(sctx, Vector3(0.0, 0.46, 0.0), 0.18, 0.09, 0.038, -0.02, Vector3(-18.0, -112.0, 0.0), "foliage_pine", slot, 3)
			"fruit_cherry":
				Sculpt.add_ellipsoid(sctx, Vector3(-0.15, 0.17, 0.04), Vector3(0.155, 0.145, 0.155), "roof_berry_red", Vector3.ZERO, 6, 10, 0.95, slot)
				Sculpt.add_ellipsoid(sctx, Vector3( 0.15, 0.15, -0.04), Vector3(0.155, 0.145, 0.155), "fabric_coral", Vector3.ZERO, 6, 10, 0.95, slot)
				Sculpt.add_tube_path(sctx, [Vector3(-0.14, 0.28, 0.04), Vector3(-0.08, 0.44, 0.02), Vector3(0.0, 0.56, 0.0)], [0.018, 0.015, 0.016], "foliage_pine", 6, 2, false, true, Vector2.ONE, slot)
				Sculpt.add_tube_path(sctx, [Vector3( 0.14, 0.26, -0.04), Vector3( 0.08, 0.43, -0.02), Vector3(0.0, 0.56, 0.0)], [0.018, 0.015, 0.016], "foliage_pine", 6, 2, false, true, Vector2.ONE, slot)
				add_curved_leaf(sctx, Vector3(0.0, 0.54, 0.0), 0.22, 0.105, 0.042, -0.02, Vector3(-12.0, 82.0, 0.0), "foliage_meadow", slot, 4)
			"fruit_orange":
				add_lathe(sctx, Vector3(0.0, 0.02, 0.0), [
					Vector2(0.002, 0.02), Vector2(0.17, 0.05), Vector2(0.26, 0.22), Vector2(0.24, 0.39), Vector2(0.14, 0.47), Vector2(0.002, 0.49)
				], "roof_terracotta", 12, Vector3.ZERO, 0, 0.0, slot)
				Sculpt.add_dome(sctx, Vector3(0.0, 0.49, 0.0), Vector3(0.068, 0.026, 0.068), "foliage_pine", Vector3.ZERO, 4, 8, true, slot)
				add_curved_leaf(sctx, Vector3(0.0, 0.50, 0.0), 0.23, 0.11, 0.044, -0.02, Vector3(-16.0, 72.0, 0.0), "foliage_meadow", slot, 4)
			_: # fruit_coconut
				add_lathe(sctx, Vector3(0.0, 0.02, 0.0), [
					Vector2(0.002, 0.01), Vector2(0.18, 0.06), Vector2(0.27, 0.25), Vector2(0.24, 0.44), Vector2(0.12, 0.54), Vector2(0.002, 0.57)
				], "wood_dark", 12, Vector3.ZERO, 3, 0.05, slot)
				for ep_v in [Vector3(0.075, 0.36, 0.22), Vector3(-0.075, 0.36, 0.22), Vector3(0.0, 0.25, 0.245)]:
					Sculpt.add_ellipsoid(sctx, ep_v as Vector3, Vector3(0.044, 0.044, 0.028), "outline", Vector3.ZERO, 4, 6, 1.0, slot)
	, "FruitMesh", "warm", not wind_hanging)
	root.add_child(mi)


# ==============================================================================
# 7. World Stumps, Money Trees, Saplings, Weeds, Branches & Seed Packets
# ==============================================================================

static func build_tree_stump(root: Node3D, mossy: bool, catalog: ValleyCatalog = null) -> void:
	## Flared-root lathe tree stump with warm oak heartwood & organic moss puffs (ZERO BoxMesh!).
	var mi := _get_or_build("stump|%d" % (1 if mossy else 0), catalog, func(sctx: Sculpt.SculptCtx) -> void:
		add_lathe(sctx, Vector3.ZERO, [
			Vector2(0.68, 0.0), Vector2(0.56, 0.16), Vector2(0.49, 0.36), Vector2(0.51, 0.54), Vector2(0.47, 0.57)
		], "wood_cedar", 14, Vector3.ZERO, 6, 0.09, "palette", true, false)
		add_lathe(sctx, Vector3.ZERO, [
			Vector2(0.46, 0.555), Vector2(0.45, 0.578), Vector2(0.22, 0.585), Vector2(0.002, 0.588)
		], "wood_oak", 12, Vector3.ZERO, 0, 0.0, "palette", false, true)
		if mossy:
			add_foliage_puff(sctx, Vector3(-0.34, 0.44, 0.34), Vector3(0.24, 0.11, 0.20), "roof_moss_green", Vector3(0.0, 22.0, 0.0), 5, 9, 0.12, 0.6, 0.72, "palette")
			add_foliage_puff(sctx, Vector3( 0.36, 0.20, 0.38), Vector3(0.22, 0.10, 0.18), "foliage_meadow", Vector3(0.0, -18.0, 0.0), 5, 9, 0.12, 2.1, 0.72, "palette")
			add_foliage_puff(sctx, Vector3(-0.26, 0.16, -0.40), Vector3(0.20, 0.09, 0.17), "roof_moss_green", Vector3.ZERO, 5, 8, 0.10, 3.4, 0.72, "palette")
	, "StumpMesh", "warm", true)
	root.add_child(mi)


static func build_money_tree_sapling(root: Node3D, catalog: ValleyCatalog = null) -> void:
	## Organic tapered sapling with spherical-normal lush leaf crown puffs (wind-swaying!).
	var mi := _get_or_build("money_tree_sapling", catalog, func(sctx: Sculpt.SculptCtx) -> void:
		add_lathe(sctx, Vector3.ZERO, [
			Vector2(0.32, 0.0), Vector2(0.24, 0.07), Vector2(0.002, 0.09)
		], "wood_dark", 10, Vector3.ZERO, 0, 0.0, "palette")
		Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.04, 0.0), Vector3(-0.02, 0.46, 0.02), Vector3(0.01, 0.94, 0.0)], [0.13, 0.10, 0.075], "wood_cedar", 8, 2, false, true, Vector2.ONE, "palette")
		add_foliage_puff(sctx, Vector3( 0.00, 1.12,  0.00), Vector3(0.46, 0.36, 0.44), "foliage_meadow", Vector3.ZERO, 7, 11, 0.11, 0.3, 0.80, "foliage")
		add_foliage_puff(sctx, Vector3(-0.24, 1.00,  0.14), Vector3(0.30, 0.26, 0.28), "foliage_pine",   Vector3.ZERO, 6, 9,  0.10, 1.7, 0.82, "foliage")
		add_foliage_puff(sctx, Vector3( 0.24, 1.04, -0.10), Vector3(0.28, 0.24, 0.28), "foliage_meadow", Vector3.ZERO, 6, 9,  0.10, 3.2, 0.82, "foliage")
	, "MoneySaplingMesh", "warm", true)
	root.add_child(mi)


static func build_money_bag(root: Node3D, catalog: ValleyCatalog = null) -> void:
	## Sculpted cinched cloth G-coin pouch hanging on money trees (replaces yellow BoxMesh!).
	var mi := _get_or_build("money_bag_hang", catalog, func(sctx: Sculpt.SculptCtx) -> void:
		add_lathe(sctx, Vector3(0.0, -0.22, 0.0), [
			Vector2(0.002, 0.0), Vector2(0.17, 0.03), Vector2(0.23, 0.14), Vector2(0.21, 0.26), Vector2(0.095, 0.34), Vector2(0.15, 0.43), Vector2(0.11, 0.45)
		], "fabric_ochre", 12, Vector3.ZERO, 5, 0.06, "foliage")
		add_lathe(sctx, Vector3(0.0, 0.10, 0.0), [
			Vector2(0.108, 0.0), Vector2(0.116, 0.025), Vector2(0.108, 0.05)
		], "roof_berry_red", 10, Vector3.ZERO, 0, 0.0, "foliage")
	, "MoneyBagMesh", "warm", false)
	root.add_child(mi)


static func build_sapling_or_seed(root: Node3D, item_id: String, item_meta: Dictionary = {}, idef: Dictionary = {}, catalog: ValleyCatalog = null) -> void:
	var tk := String(item_meta.get("tree_kind", ""))
	if item_id == "sapling_cedar" or (item_id == "potted_tree" and tk == "cedar_tree"):
		var sc := 1.18 if item_id == "potted_tree" else 1.0
		var mi_cedar := _get_or_build("sapling_cedar|%.2f" % sc, catalog, func(sctx: Sculpt.SculptCtx) -> void:
			add_lathe(sctx, Vector3.ZERO, [
				Vector2(0.002, 0.0), Vector2(0.16 * sc, 0.03 * sc), Vector2(0.20 * sc, 0.13 * sc), Vector2(0.14 * sc, 0.22 * sc), Vector2(0.08 * sc, 0.24 * sc)
			], "wood_oak", 10, Vector3.ZERO, 4, 0.05, "palette")
			add_lathe(sctx, Vector3(0.0, 0.21 * sc, 0.0), [Vector2(0.085 * sc, 0.0), Vector2(0.092 * sc, 0.025 * sc), Vector2(0.085 * sc, 0.05 * sc)], "wood_dark", 10)
			Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.20 * sc, 0.0), Vector3(0.0, 0.72 * sc, 0.0)], [0.052 * sc, 0.020 * sc], "wood_dark", 7, 1, false, true)
			for ti in range(3):
				var ty := (0.34 + float(ti) * 0.16) * sc
				var rb := (0.27 - float(ti) * 0.06) * sc
				add_lathe(sctx, Vector3(0.0, ty, 0.0), [
					Vector2(0.02, 0.0), Vector2(rb, 0.02 * sc), Vector2(rb * 0.42, 0.16 * sc), Vector2(0.01, 0.22 * sc)
				], "foliage_pine" if ti < 2 else "foliage_meadow", 10, Vector3.ZERO, 6, 0.12, "palette")
		, "CedarSaplingMesh", "warm", true)
		root.add_child(mi_cedar)
		return

	if item_id.begins_with("sapling_") or item_id == "potted_tree":
		var sc := 1.18 if item_id == "potted_tree" else 1.0
		var has_fr := (item_id == "potted_tree" and tk == "fruit_tree")
		var mi_broad := _get_or_build("sapling_broad|%.2f|%d" % [sc, 1 if has_fr else 0], catalog, func(sctx: Sculpt.SculptCtx) -> void:
			add_lathe(sctx, Vector3.ZERO, [
				Vector2(0.002, 0.0), Vector2(0.16 * sc, 0.03 * sc), Vector2(0.20 * sc, 0.13 * sc), Vector2(0.14 * sc, 0.22 * sc), Vector2(0.08 * sc, 0.24 * sc)
			], "wood_oak", 10, Vector3.ZERO, 4, 0.05, "palette")
			Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.20 * sc, 0.0), Vector3(0.0, 0.48 * sc, 0.0)], [0.055 * sc, 0.036 * sc], "wood_cedar", 7, 1, false, true)
			add_foliage_puff(sctx, Vector3( 0.00, 0.56 * sc, 0.00), Vector3(0.27 * sc, 0.23 * sc, 0.26 * sc), "foliage_meadow", Vector3.ZERO, 6, 10, 0.11, 0.5, 0.84, "palette")
			add_foliage_puff(sctx, Vector3(-0.13 * sc, 0.52 * sc, 0.08 * sc), Vector3(0.17 * sc, 0.15 * sc, 0.16 * sc), "foliage_pine", Vector3.ZERO, 5, 8, 0.10, 1.8, 0.84, "palette")
			add_foliage_puff(sctx, Vector3( 0.14 * sc, 0.62 * sc, -0.05 * sc), Vector3(0.16 * sc, 0.15 * sc, 0.15 * sc), "foliage_meadow", Vector3.ZERO, 5, 8, 0.10, 2.9, 0.84, "palette")
			if has_fr:
				Sculpt.add_ellipsoid(sctx, Vector3(-0.15 * sc, 0.55 * sc, 0.18 * sc), Vector3.ONE * (0.068 * sc), "roof_berry_red", Vector3.ZERO, 5, 8, 1.0, "palette")
				Sculpt.add_ellipsoid(sctx, Vector3( 0.14 * sc, 0.52 * sc, 0.17 * sc), Vector3.ONE * (0.068 * sc), "roof_berry_red", Vector3.ZERO, 5, 8, 1.0, "palette")
		, "BroadSaplingMesh", "warm", true)
		root.add_child(mi_broad)
		return

	if item_id.begins_with("start_"):
		var badge_r := "roof_berry_red"
		if "wheat" in item_id: badge_r = "fabric_ochre"
		elif "carrot" in item_id or "pumpkin" in item_id: badge_r = "roof_terracotta"
		elif "potato" in item_id: badge_r = "wood_oak"
		elif "sugarcane" in item_id: badge_r = "foliage_meadow"
		var mi_start := _get_or_build("start|" + badge_r, catalog, func(sctx: Sculpt.SculptCtx) -> void:
			var sy := _add_terracotta_pot(sctx, 0.96, "wood_cedar", "wood_dark")
			Sculpt.add_tube_path(sctx, [Vector3(0.0, sy, 0.0), Vector3(0.0, sy + 0.18, 0.0)], [0.024, 0.018], "foliage_pine", 6, 1, false, true)
			add_curved_leaf(sctx, Vector3(0.0, sy + 0.14, 0.0), 0.19, 0.10, 0.05, -0.02, Vector3(-22.0, -85.0, 0.0), "foliage_meadow", "palette", 4)
			add_curved_leaf(sctx, Vector3(0.0, sy + 0.14, 0.0), 0.19, 0.10, 0.05, -0.02, Vector3(-22.0, 95.0, 0.0), "foliage_meadow", "palette", 4)
			Sculpt.add_ellipsoid(sctx, Vector3(0.0, sy + 0.25, 0.0), Vector3(0.072, 0.068, 0.072), badge_r, Vector3.ZERO, 5, 8, 1.0, "palette")
		, "CropStartMesh", "warm", true)
		root.add_child(mi_start)
		return

	# Sculpted pillowy kraft seed packet with raised flower rosette emblem!
	var col_s := String(idef.get("flower_color", ""))
	if col_s.is_empty():
		for ck in ["red", "yellow", "white", "orange", "pink", "purple", "blue", "black", "green", "gold"]:
			if ck in item_id:
				col_s = ck; break
	if col_s.is_empty():
		col_s = "red"
	var fr := _flower_ramps(col_s, false)
	var fl_r := String(fr["main"])
	var mi := _get_or_build("seed_pkt|" + fl_r, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		Sculpt.add_ellipsoid(sctx, Vector3(0.0, 0.24, 0.0), Vector3(0.20, 0.24, 0.068), "wall_cream", Vector3.ZERO, 6, 10, 0.92, "palette")
		Sculpt.add_ellipsoid(sctx, Vector3(0.0, 0.44, 0.0), Vector3(0.205, 0.042, 0.052), fl_r, Vector3.ZERO, 5, 10, 1.0, "palette")
		for pi in range(5):
			var pa := float(pi) * TAU / 5.0
			Sculpt.add_ellipsoid(sctx, Vector3(cos(pa) * 0.052, 0.24 + sin(pa) * 0.052, 0.068), Vector3(0.036, 0.036, 0.020), fl_r, Vector3.ZERO, 4, 6, 1.0, "palette")
		Sculpt.add_ellipsoid(sctx, Vector3(0.0, 0.24, 0.078), Vector3(0.030, 0.030, 0.022), "fabric_ochre", Vector3.ZERO, 4, 6, 1.0, "palette")
	, "SeedPacketMesh", "warm", true)
	root.add_child(mi)


static func build_weed(root: Node3D, catalog: ValleyCatalog = null) -> void:
	## Sculpted multi-blade arched weed & clover tuft (replaces BoxMesh!).
	var mi := _get_or_build("weed_item", catalog, func(sctx: Sculpt.SculptCtx) -> void:
		add_foliage_puff(sctx, Vector3(0.0, 0.06, 0.0), Vector3(0.18, 0.07, 0.16), "foliage_pine", Vector3.ZERO, 4, 8, 0.10, 0.4, 0.72, "palette")
		for i in range(6):
			var a := float(i) * 60.0 + 15.0
			add_curved_leaf(sctx, Vector3(0.0, 0.05, 0.0), 0.38 + float(i % 2) * 0.10, 0.115, 0.11, -0.06, Vector3(-56.0, a, 0.0), "foliage_meadow" if i % 2 == 0 else "foliage_pine", "palette", 4)
	, "WeedMesh", "warm", true)
	root.add_child(mi)


static func build_branch(root: Node3D, catalog: ValleyCatalog = null) -> void:
	## Sculpted forked wooden tree branch with organic curved twig & tiny leaf bud!
	var mi := _get_or_build("branch_item", catalog, func(sctx: Sculpt.SculptCtx) -> void:
		Sculpt.add_tube_path(sctx, [
			Vector3(-0.38, 0.09, -0.08),
			Vector3(-0.08, 0.15, 0.02),
			Vector3(0.22, 0.18, 0.06),
			Vector3(0.42, 0.24, 0.12),
		], [0.055, 0.048, 0.038, 0.022], "wood_cedar", 7, 2, true, true)
		Sculpt.add_tube_path(sctx, [
			Vector3(0.02, 0.16, 0.03),
			Vector3(0.16, 0.25, -0.14),
			Vector3(0.28, 0.31, -0.22),
		], [0.036, 0.026, 0.015], "wood_dark", 6, 2, false, true)
		add_curved_leaf(sctx, Vector3(0.26, 0.29, -0.20), 0.15, 0.075, 0.035, -0.015, Vector3(-16.0, 28.0, 0.0), "foliage_meadow", "palette", 3)
	, "BranchMesh", "warm", true)
	root.add_child(mi)


# ==============================================================================
# 8. All 8 Lake District Botanical Forageables (Zero BoxMesh!)
# ==============================================================================

static func build_lake_forage(root: Node3D, item_id: String, catalog: ValleyCatalog = null) -> void:
	var mi := _get_or_build("lforage|" + item_id, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		match item_id:
			"forage_pine_mushroom":
				# Plump lathe cream stalk + domed chestnut cap + adorable side button mushroom!
				add_lathe(sctx, Vector3.ZERO, [
					Vector2(0.002, 0.0), Vector2(0.145, 0.04), Vector2(0.125, 0.22), Vector2(0.105, 0.42)
				], "wall_cream", 12)
				add_lathe(sctx, Vector3(0.0, 0.36, 0.0), [
					Vector2(0.10, 0.0), Vector2(0.285, 0.035), Vector2(0.275, 0.13), Vector2(0.185, 0.24), Vector2(0.002, 0.29)
				], "wood_cedar", 14, Vector3.ZERO, 0, 0.0, "palette", true, true, "wood_dark", 1)
				add_lathe(sctx, Vector3(0.25, 0.0, 0.12), [
					Vector2(0.002, 0.0), Vector2(0.078, 0.03), Vector2(0.064, 0.22)
				], "wall_cream", 10, Vector3(0.0, 0.0, -14.0))
				add_lathe(sctx, Vector3(0.28, 0.19, 0.12), [
					Vector2(0.055, 0.0), Vector2(0.145, 0.025), Vector2(0.12, 0.10), Vector2(0.002, 0.145)
				], "wood_cedar", 10, Vector3(0.0, 0.0, -14.0))
			"forage_chanterelle":
				# Cluster of 3 golden-amber fluted funnel chanterelles!
				var specs := [
					[Vector3(0.0, 0.0, 0.0), 1.0, Vector3(4.0, 0.0, 0.0)],
					[Vector3(-0.21, 0.0, 0.11), 0.78, Vector3(8.0, 0.0, 14.0)],
					[Vector3( 0.21, 0.0, -0.09), 0.72, Vector3(-6.0, 0.0, -14.0)],
				]
				for sp_v in specs:
					var sp := sp_v as Array
					var p := sp[0] as Vector3; var sc := float(sp[1]); var rot := sp[2] as Vector3
					add_lathe(sctx, p, [
						Vector2(0.002, 0.0), Vector2(0.065 * sc, 0.04 * sc), Vector2(0.078 * sc, 0.24 * sc),
						Vector2(0.195 * sc, 0.36 * sc), Vector2(0.215 * sc, 0.42 * sc), Vector2(0.115 * sc, 0.39 * sc), Vector2(0.002, 0.35 * sc)
					], "fabric_ochre", 14, rot, 7, 0.14, "palette", true, true, "brass_gold", 3)
			"forage_moss_cap":
				# Velvety moss pad + twin terracotta spotted parasol woodland mushrooms!
				add_foliage_puff(sctx, Vector3(0.0, 0.05, 0.0), Vector3(0.32, 0.08, 0.28), "roof_moss_green", Vector3.ZERO, 5, 10, 0.10, 0.8, 0.65, "palette")
				for mp_v in [[Vector3(-0.10, 0.06, 0.0), 1.0], [Vector3(0.19, 0.05, 0.10), 0.68]]:
					var mp := mp_v[0] as Vector3; var sc := float(mp_v[1])
					add_lathe(sctx, mp, [Vector2(0.055 * sc, 0.0), Vector2(0.062 * sc, 0.16 * sc), Vector2(0.048 * sc, 0.32 * sc)], "fabric_cream", 10)
					add_lathe(sctx, mp + Vector3(0.0, 0.27 * sc, 0.0), [
						Vector2(0.045 * sc, 0.0), Vector2(0.22 * sc, 0.02 * sc), Vector2(0.19 * sc, 0.11 * sc), Vector2(0.002, 0.18 * sc)
					], "roof_terracotta", 12)
					for si in range(4):
						var sa := float(si) * TAU / 4.0 + 0.5
						Sculpt.add_spot_dome(sctx, mp + Vector3(cos(sa) * 0.12 * sc, (0.37 + float(si % 2) * 0.03) * sc, sin(sa) * 0.12 * sc), Vector3(cos(sa) * 0.6, 0.8, sin(sa) * 0.6), 0.032 * sc, 0.016 * sc, "fabric_cream")
			"forage_pinecone":
				# Layered scaly cedar pinecone + curved pine needle sprig!
				var p_tiers := [[0.10, 0.20, 0.12, 8], [0.22, 0.19, 0.12, 8], [0.34, 0.15, 0.11, 7], [0.45, 0.10, 0.09, 6]]
				for pt_v in p_tiers:
					var pt := pt_v as Array
					add_lathe(sctx, Vector3(0.0, float(pt[0]), 0.0), [
						Vector2(float(pt[1]) * 0.55, 0.0), Vector2(float(pt[1]), float(pt[2]) * 0.45), Vector2(float(pt[1]) * 0.72, float(pt[2]))
					], "wood_cedar" if float(pt[0]) > 0.20 else "wood_dark", 12, Vector3(0.0, float(pt[0]) * 85.0, 0.0), int(pt[3]), 0.14)
				Sculpt.add_ellipsoid(sctx, Vector3(0.0, 0.55, 0.0), Vector3(0.068, 0.062, 0.068), "wood_dark", Vector3.ZERO, 4, 8, 1.0, "palette")
				for ni in range(3):
					add_curved_leaf(sctx, Vector3(-0.14, 0.12, 0.10), 0.28, 0.042, 0.05, -0.02, Vector3(-24.0, -52.0 + float(ni) * 26.0, 0.0), "foliage_pine", "palette", 3)
			"forage_acorn":
				# Smooth glossy nut + textured dark capule + curved twig + oak leaf!
				add_lathe(sctx, Vector3(0.0, 0.02, 0.0), [
					Vector2(0.002, 0.0), Vector2(0.09, 0.05), Vector2(0.21, 0.19), Vector2(0.22, 0.34), Vector2(0.18, 0.39)
				], "wood_cedar", 12)
				add_lathe(sctx, Vector3(0.0, 0.33, 0.0), [
					Vector2(0.18, 0.0), Vector2(0.245, 0.04), Vector2(0.22, 0.13), Vector2(0.11, 0.19), Vector2(0.002, 0.205)
				], "wood_dark", 12, Vector3.ZERO, 10, 0.06)
				Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.51, 0.0), Vector3(0.04, 0.62, 0.0)], [0.032, 0.024], "wood_dark", 6, 1, false, true)
				add_curved_leaf(sctx, Vector3(0.04, 0.04, 0.04), 0.28, 0.15, 0.05, -0.02, Vector3(-6.0, 56.0, 0.0), "foliage_meadow", "palette", 4)
			"forage_river_pebble":
				# Trio of smooth water-worn stacked jade & slate lakeside pebbles!
				add_foliage_puff(sctx, Vector3(-0.04, 0.10, 0.0), Vector3(0.32, 0.10, 0.25), "fabric_teal", Vector3(0.0, 16.0, 0.0), 6, 12, 0.05, 0.3, 0.68, "palette")
				add_foliage_puff(sctx, Vector3( 0.04, 0.22, -0.02), Vector3(0.23, 0.08, 0.19), "wall_sage", Vector3(0.0, -24.0, 0.0), 5, 10, 0.05, 1.4, 0.72, "palette")
				add_foliage_puff(sctx, Vector3( 0.02, 0.32, 0.02), Vector3(0.14, 0.06, 0.12), "stone_warm", Vector3(0.0, 12.0, 0.0), 5, 10, 0.04, 2.7, 0.75, "palette")
			"forage_driftwood":
				# Weathered forked curved lakeside driftwood limb + velvety moss puff!
				Sculpt.add_tube_path(sctx, [
					Vector3(-0.42, 0.10, -0.10), Vector3(-0.10, 0.14, 0.02), Vector3(0.18, 0.15, 0.08), Vector3(0.42, 0.13, 0.18)
				], [0.095, 0.088, 0.072, 0.048], "wood_drift", 8, 2, true, true)
				Sculpt.add_tube_path(sctx, [
					Vector3(0.04, 0.14, 0.04), Vector3(0.20, 0.20, -0.12), Vector3(0.32, 0.24, -0.22)
				], [0.064, 0.048, 0.032], "wood_drift", 7, 2, false, true)
				add_foliage_puff(sctx, Vector3(-0.16, 0.22, -0.02), Vector3(0.14, 0.075, 0.11), "roof_moss_green", Vector3.ZERO, 5, 9, 0.12, 1.1, 0.72, "palette")
			_: # forage_wild_berry
				for li in range(4):
					add_curved_leaf(sctx, Vector3(0.0, 0.05, 0.0), 0.34, 0.18, 0.05, -0.03, Vector3(-10.0, float(li) * 90.0 + 24.0, 0.0), "foliage_pine" if li % 2 == 0 else "foliage_meadow", "palette", 4)
				var b_pts := [Vector3(-0.12, 0.18, 0.06), Vector3(0.12, 0.18, 0.08), Vector3(0.0, 0.21, -0.10), Vector3(-0.07, 0.27, 0.12), Vector3(0.04, 0.30, 0.0)]
				for bi in range(b_pts.size()):
					Sculpt.add_ellipsoid(sctx, b_pts[bi] as Vector3, Vector3.ONE * (0.115 if bi < 3 else 0.102), "roof_berry_red" if bi % 2 == 0 else "roof_lavender", Vector3.ZERO, 6, 10, 0.95, "palette")
	, "LakeForageMesh", "warm", true)
	root.add_child(mi)


# ==============================================================================
# 9. Botanical Furniture, Bonsai, Planters & Mushroom Lamps (Zero BoxMesh!)
# ==============================================================================

static func build_botanical_furniture(root: Node3D, item_id: String, catalog: ValleyCatalog = null) -> bool:
	match item_id:
		"furn_potted_plant":
			var mi := _get_or_build("furn_potted_plant", catalog, func(sctx: Sculpt.SculptCtx) -> void:
				var sy := _add_terracotta_pot(sctx, 1.28, "terracotta_pot", "wood_dark")
				Sculpt.add_tube_path(sctx, [Vector3(0.0, sy, 0.0), Vector3(0.0, sy + 0.24, 0.0)], [0.045, 0.032], "wood_cedar", 7, 1, false, true)
				add_foliage_puff(sctx, Vector3( 0.00, sy + 0.30,  0.00), Vector3(0.28, 0.24, 0.26), "foliage_meadow", Vector3.ZERO, 6, 10, 0.11, 0.4, 0.82, "palette")
				add_foliage_puff(sctx, Vector3( 0.14, sy + 0.38,  0.08), Vector3(0.18, 0.16, 0.18), "foliage_pine",   Vector3.ZERO, 5, 9,  0.10, 1.9, 0.84, "palette")
				add_foliage_puff(sctx, Vector3(-0.14, sy + 0.34, -0.06), Vector3(0.17, 0.15, 0.16), "foliage_meadow", Vector3.ZERO, 5, 9,  0.10, 3.1, 0.84, "palette")
			, "PottedPlantMesh", "warm", true)
			root.add_child(mi)
			return true

		"furn_coffee_plant":
			var mi := _get_or_build("furn_coffee_plant", catalog, func(sctx: Sculpt.SculptCtx) -> void:
				var sy := _add_terracotta_pot(sctx, 1.38, "terracotta_pot", "wood_dark")
				Sculpt.add_tube_path(sctx, [Vector3(0.0, sy, 0.0), Vector3(-0.02, sy + 0.26, 0.01), Vector3(0.01, sy + 0.54, 0.0)], [0.052, 0.042, 0.030], "wood_dark", 7, 2, false, true)
				add_foliage_puff(sctx, Vector3( 0.00, sy + 0.56,  0.00), Vector3(0.32, 0.28, 0.30), "foliage_pine",   Vector3.ZERO, 7, 11, 0.11, 0.5, 0.82, "palette")
				add_foliage_puff(sctx, Vector3(-0.18, sy + 0.48,  0.10), Vector3(0.20, 0.18, 0.18), "foliage_meadow", Vector3.ZERO, 5, 9,  0.10, 1.6, 0.84, "palette")
				add_foliage_puff(sctx, Vector3( 0.18, sy + 0.52, -0.08), Vector3(0.20, 0.18, 0.18), "foliage_pine",   Vector3.ZERO, 5, 9,  0.10, 2.8, 0.84, "palette")
				for bi in range(6):
					var ba := float(bi) * TAU / 6.0 + 0.25
					Sculpt.add_ellipsoid(sctx, Vector3(cos(ba) * 0.24, sy + 0.52 + float(bi % 2) * 0.08, sin(ba) * 0.24), Vector3.ONE * 0.046, "roof_berry_red", Vector3.ZERO, 4, 8, 1.0, "palette")
			, "CoffeePlantMesh", "warm", true)
			root.add_child(mi)
			return true

		"furn_cherry_blossom_bonsai", "furn_cherry_blossom_branches", "furn_cherry_blossom_pond_stone":
			var mi := _get_or_build("sakura_furn|" + item_id, catalog, func(sctx: Sculpt.SculptCtx) -> void:
				if item_id == "furn_cherry_blossom_branches":
					# Tall celadon porcelain vase + arched gnarled sakura branches + pink blossom puffs!
					add_lathe(sctx, Vector3.ZERO, [
						Vector2(0.002, 0.0), Vector2(0.14, 0.02), Vector2(0.21, 0.18), Vector2(0.16, 0.34), Vector2(0.11, 0.42), Vector2(0.135, 0.46)
					], "fabric_teal", 14)
					Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.36, 0.0), Vector3(-0.10, 0.62, 0.04), Vector3(-0.22, 0.82, 0.08)], [0.036, 0.026, 0.014], "wood_dark", 6, 2, false, true)
					Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.38, 0.0), Vector3( 0.12, 0.58, -0.04), Vector3( 0.24, 0.74, -0.06)], [0.032, 0.022, 0.012], "wood_dark", 6, 2, false, true)
					add_foliage_puff(sctx, Vector3(-0.20, 0.80,  0.07), Vector3(0.22, 0.16, 0.20), "wall_blush", Vector3.ZERO, 6, 10, 0.11, 0.5, 0.85, "palette")
					add_foliage_puff(sctx, Vector3( 0.21, 0.72, -0.05), Vector3(0.20, 0.15, 0.18), "fabric_coral", Vector3.ZERO, 6, 10, 0.11, 1.9, 0.85, "palette")
					add_foliage_puff(sctx, Vector3( 0.00, 0.86,  0.00), Vector3(0.18, 0.14, 0.16), "wall_blush", Vector3.ZERO, 5, 9, 0.10, 3.2, 0.85, "palette")
				elif item_id == "furn_cherry_blossom_pond_stone":
					# Carved stone water basin + shimmering sky-water surface + floating sakura petals & moss!
					add_lathe(sctx, Vector3.ZERO, [
						Vector2(0.002, 0.0), Vector2(0.36, 0.04), Vector2(0.42, 0.20), Vector2(0.38, 0.26), Vector2(0.28, 0.25)
					], "stone_field", 12, Vector3.ZERO, 6, 0.08, "palette", true, false)
					add_lathe(sctx, Vector3(0.0, 0.21, 0.0), [Vector2(0.31, 0.0), Vector2(0.002, 0.01)], "sky_water", 12, Vector3.ZERO, 0, 0.0, "palette", false, true)
					add_foliage_puff(sctx, Vector3(-0.24, 0.24, 0.18), Vector3(0.14, 0.07, 0.12), "roof_moss_green", Vector3.ZERO, 5, 8, 0.10, 0.6, 0.72, "palette")
					for sp_p in [Vector3(-0.08, 0.23, 0.04), Vector3(0.10, 0.23, -0.05), Vector3(0.02, 0.23, 0.12)]:
						Sculpt.add_ellipsoid(sctx, sp_p as Vector3, Vector3(0.048, 0.014, 0.036), "wall_blush", Vector3(0.0, 28.0, 0.0), 4, 6, 1.0, "palette")
				else:
					# Classic sculpted ceramic bonsai tray + moss bed + gnarled S-curve trunk + layered sakura clouds!
					add_lathe(sctx, Vector3.ZERO, [
						Vector2(0.002, 0.0), Vector2(0.26, 0.02), Vector2(0.31, 0.14), Vector2(0.33, 0.17), Vector2(0.27, 0.175)
					], "stone_slate", 14, Vector3.ZERO, 4, 0.06, "palette", true, false)
					add_foliage_puff(sctx, Vector3(0.0, 0.17, 0.0), Vector3(0.26, 0.06, 0.24), "roof_moss_green", Vector3.ZERO, 5, 10, 0.08, 0.4, 0.70, "palette")
					Sculpt.add_tube_path(sctx, [
						Vector3(-0.04, 0.16, 0.0), Vector3(-0.12, 0.34, 0.02), Vector3(0.06, 0.50, -0.02), Vector3(-0.04, 0.66, 0.0)
					], [0.085, 0.062, 0.046, 0.028], "wood_dark", 8, 2, false, true)
					Sculpt.add_tube_path(sctx, [Vector3(0.02, 0.46, -0.01), Vector3(0.22, 0.54, 0.04)], [0.036, 0.018], "wood_dark", 6, 1, false, true)
					add_foliage_puff(sctx, Vector3(-0.06, 0.72,  0.00), Vector3(0.28, 0.18, 0.24), "wall_blush", Vector3.ZERO, 6, 10, 0.12, 0.7, 0.78, "palette")
					add_foliage_puff(sctx, Vector3( 0.22, 0.58,  0.04), Vector3(0.20, 0.14, 0.18), "fabric_coral", Vector3.ZERO, 6, 10, 0.12, 2.1, 0.78, "palette")
					add_foliage_puff(sctx, Vector3(-0.22, 0.62, -0.06), Vector3(0.18, 0.13, 0.16), "wall_blush", Vector3.ZERO, 5, 9, 0.10, 3.5, 0.78, "palette")
			, "SakuraBotanicalMesh", "warm", true)
			root.add_child(mi)
			return true

		"furn_harvest_wheat_decor":
			var mi := _get_or_build("furn_harvest_wheat_decor", catalog, func(sctx: Sculpt.SculptCtx) -> void:
				# Lush circular Golden Autumn Wheat Wreath ("金秋麦穗花环") mounted upright on a compact cedar floor stand!
				# Compact dark-cedar display easel touching y=0
				Sculpt.add_tube_path(sctx, [Vector3(-0.16, 0.0, 0.03), Vector3(0.0, 0.46, -0.05)], [0.028, 0.024], "wood_cedar", 6, 2, true, true)
				Sculpt.add_tube_path(sctx, [Vector3( 0.16, 0.0, 0.03), Vector3(0.0, 0.46, -0.05)], [0.028, 0.024], "wood_cedar", 6, 2, true, true)
				Sculpt.add_tube_path(sctx, [Vector3(0.0, 0.0, -0.22), Vector3(0.0, 0.46, -0.05)], [0.026, 0.022], "wood_dark", 6, 2, true, true)
				# Circular open-center braided golden wheat ring (16 overlapping golden wheat heads around a crisp hole!)
				var cy := 0.46
				var ring_r := 0.255
				for wi in range(16):
					var a := float(wi) * TAU / 16.0
					var px := cos(a) * ring_r
					var py := cy + sin(a) * ring_r
					var tang_deg := rad_to_deg(a)
					var w_ramp := "brass_gold" if (wi % 2 == 0) else "fabric_ochre"
					Sculpt.add_ellipsoid(sctx, Vector3(px, py, 0.02), Vector3(0.088, 0.115, 0.072), w_ramp, Vector3(0.0, 0.0, tang_deg + 14.0), 5, 8, 1.0, "palette")
					# Protruding outer golden wheat spike radiating gently along the wreath
					var spx := cos(a + 0.18) * (ring_r + 0.085)
					var spy := cy + sin(a + 0.18) * (ring_r + 0.085)
					Sculpt.add_ellipsoid(sctx, Vector3(spx, spy, 0.03), Vector3(0.036, 0.085, 0.032), "roof_honey_thatch", Vector3(0.0, 0.0, tang_deg + 32.0), 4, 7, 1.0, "palette")
				# Autumn crimson berries & russet leaf accents dotted around the wreath
				for bi in range(6):
					var ba := float(bi) * TAU / 6.0 + 0.35
					var bpx := cos(ba) * (ring_r + 0.01)
					var bpy := cy + sin(ba) * (ring_r + 0.01)
					Sculpt.add_ellipsoid(sctx, Vector3(bpx, bpy, 0.095), Vector3(0.038, 0.038, 0.038), "roof_berry_red", Vector3.ZERO, 4, 7, 1.0, "palette")
				# Vivid crimson autumn ribbon bow & fluttering tails at the bottom of the wreath
				Sculpt.add_ellipsoid(sctx, Vector3(-0.075, cy - ring_r + 0.01, 0.095), Vector3(0.085, 0.056, 0.042), "roof_berry_red", Vector3(0.0, 0.0, 20.0), 5, 8, 1.0, "palette")
				Sculpt.add_ellipsoid(sctx, Vector3( 0.075, cy - ring_r + 0.01, 0.095), Vector3(0.085, 0.056, 0.042), "roof_berry_red", Vector3(0.0, 0.0, -20.0), 5, 8, 1.0, "palette")
				Sculpt.add_ellipsoid(sctx, Vector3(0.0, cy - ring_r + 0.01, 0.11), Vector3(0.045, 0.045, 0.042), "fabric_coral", Vector3.ZERO, 4, 7, 1.0, "palette")
				Sculpt.add_ellipsoid(sctx, Vector3(-0.055, cy - ring_r - 0.10, 0.09), Vector3(0.038, 0.092, 0.025), "roof_berry_red", Vector3(0.0, 0.0, -16.0), 4, 7, 1.0, "palette")
				Sculpt.add_ellipsoid(sctx, Vector3( 0.055, cy - ring_r - 0.10, 0.09), Vector3(0.038, 0.092, 0.025), "roof_berry_red", Vector3(0.0, 0.0, 16.0), 4, 7, 1.0, "palette")
			, "WheatWreathMesh", "warm", true)
			root.add_child(mi)
			return true

		"furn_mushroom_lamp":
			var mi := _get_or_build("furn_mushroom_lamp", catalog, func(sctx: Sculpt.SculptCtx) -> void:
				add_foliage_puff(sctx, Vector3(0.0, 0.05, 0.0), Vector3(0.26, 0.07, 0.24), "roof_moss_green", Vector3.ZERO, 5, 10, 0.10, 0.5, 0.65, "palette")
				# Main mushroom lamp: warm amber palette dome + glowing glass-slot lantern gills underneath!
				add_lathe(sctx, Vector3(-0.04, 0.05, 0.0), [
					Vector2(0.088, 0.0), Vector2(0.078, 0.18), Vector2(0.068, 0.34)
				], "wall_cream", 10)
				add_lathe(sctx, Vector3(-0.04, 0.32, 0.0), [
					Vector2(0.26, 0.01), Vector2(0.24, 0.12), Vector2(0.14, 0.22), Vector2(0.002, 0.26)
				], "fabric_ochre", 14, Vector3.ZERO, 8, 0.06, "palette", false, true)
				add_lathe(sctx, Vector3(-0.04, 0.28, 0.0), [
					Vector2(0.065, 0.0), Vector2(0.245, 0.042), Vector2(0.255, 0.055)
				], "window_night", 14, Vector3.ZERO, 8, 0.05, "glass", true, false)
				# Twin companion glowing mushroom
				add_lathe(sctx, Vector3(0.14, 0.04, 0.08), [
					Vector2(0.056, 0.0), Vector2(0.048, 0.18)
				], "wall_cream", 9, Vector3(0.0, 0.0, -10.0))
				add_lathe(sctx, Vector3(0.16, 0.21, 0.08), [
					Vector2(0.155, 0.01), Vector2(0.13, 0.085), Vector2(0.002, 0.145)
				], "roof_terracotta", 12, Vector3(0.0, 0.0, -10.0), 7, 0.05, "palette", false, true)
				add_lathe(sctx, Vector3(0.155, 0.185, 0.08), [
					Vector2(0.045, 0.0), Vector2(0.148, 0.028), Vector2(0.152, 0.038)
				], "window_night", 12, Vector3(0.0, 0.0, -10.0), 7, 0.04, "glass", true, false)
			, "MushroomLampMesh", "warm", true)
			root.add_child(mi)
			root.set_meta("emissive_glow", true)
			return true

		"furn_moss_stepping_stones":
			var mi := _get_or_build("furn_moss_stepping_stones", catalog, func(sctx: Sculpt.SculptCtx) -> void:
				add_foliage_puff(sctx, Vector3(-0.22, 0.05,  0.14), Vector3(0.25, 0.065, 0.21), "stone_field", Vector3(0.0, 14.0, 0.0), 5, 10, 0.07, 0.4, 0.55, "palette")
				add_foliage_puff(sctx, Vector3( 0.22, 0.045, -0.10), Vector3(0.22, 0.060, 0.18), "stone_warm",  Vector3(0.0, -20.0, 0.0), 5, 10, 0.07, 1.8, 0.55, "palette")
				add_foliage_puff(sctx, Vector3(-0.02, 0.045, -0.28), Vector3(0.17, 0.055, 0.15), "stone_slate", Vector3(0.0, 8.0, 0.0), 5, 9, 0.06, 3.1, 0.55, "palette")
				add_foliage_puff(sctx, Vector3(-0.18, 0.10,  0.18), Vector3(0.11, 0.036, 0.09), "roof_moss_green", Vector3.ZERO, 4, 8, 0.10, 0.9, 0.65, "palette")
				add_foliage_puff(sctx, Vector3( 0.25, 0.095, -0.13), Vector3(0.10, 0.034, 0.08), "foliage_meadow",  Vector3.ZERO, 4, 8, 0.10, 2.4, 0.65, "palette")
			, "MossSteppingStonesMesh", "warm", false)
			root.add_child(mi)
			return true

		"furn_terracotta_flowerpot":
			# Exact soil_y = 0.41 preserved for planter_plant_op living flowers!
			var mi := _get_or_build("furn_terracotta_flowerpot", catalog, func(sctx: Sculpt.SculptCtx) -> void:
				add_lathe(sctx, Vector3.ZERO, [
					Vector2(0.002, 0.0), Vector2(0.32, 0.02), Vector2(0.31, 0.075), Vector2(0.22, 0.082),
					Vector2(0.32, 0.34), Vector2(0.365, 0.355), Vector2(0.365, 0.415), Vector2(0.295, 0.422)
				], "terracotta_pot", 16, Vector3.ZERO, 0, 0.0, "palette", true, false)
				add_lathe(sctx, Vector3(0.0, 0.37, 0.0), [
					Vector2(0.295, 0.0), Vector2(0.29, 0.038), Vector2(0.12, 0.048), Vector2(0.002, 0.052)
				], "wood_dark", 12, Vector3.ZERO, 0, 0.0, "palette", false, true)
			, "TerracottaPlanterMesh", "warm", true)
			root.add_child(mi)
			return true

		"furn_garden_planter_box":
			# Exact soil_y = 0.44 preserved for planter_plant_op living flowers; built via chamfered cedar + organic soil bed!
			var mi := _get_or_build("furn_garden_planter_box", catalog, func(sctx: Sculpt.SculptCtx) -> void:
				if sctx.ugc_ctx != null:
					Sculpt.UgcBuilder.add_chamfer_box(sctx.ugc_ctx, Vector3(1.14, 0.08, 0.72), Vector3(0.0, 0.04, 0.0), "wood_dark", 0.015)
					Sculpt.UgcBuilder.add_chamfer_box(sctx.ugc_ctx, Vector3(1.10, 0.32, 0.68), Vector3(0.0, 0.22, 0.0), "wood_cedar", 0.018)
					Sculpt.UgcBuilder.add_chamfer_box(sctx.ugc_ctx, Vector3(1.18, 0.075, 0.76), Vector3(0.0, 0.395, 0.0), "wood_oak", 0.016)
					for cx_p: float in [-0.54, 0.54]:
						for cz_p: float in [-0.33, 0.33]:
							Sculpt.UgcBuilder.add_chamfer_box(sctx.ugc_ctx, Vector3(0.115, 0.41, 0.115), Vector3(cx_p, 0.215, cz_p), "wood_dark", 0.015)
				else:
					add_foliage_puff(sctx, Vector3(0.0, 0.22, 0.0), Vector3(0.58, 0.22, 0.36), "wood_cedar", Vector3.ZERO, 4, 8, 0.0, 0.0, 1.0, "palette")
				add_foliage_puff(sctx, Vector3(0.0, 0.41, 0.0), Vector3(0.49, 0.042, 0.28), "wood_dark", Vector3.ZERO, 5, 12, 0.04, 0.3, 0.6, "palette")
			, "CedarPlanterBoxMesh", "warm", true)
			root.add_child(mi)
			return true

	return false


# ==============================================================================
# 9. Tree-to-Tile Grounding System (Flared Root Buttresses + Seasonal Collar + Foreground Grass Embrace)
# ==============================================================================

static func build_tree_root_buttresses(
	trunk_host: Node3D,
	species: String,
	variant_idx: int = 0,
	catalog: ValleyCatalog = null
) -> void:
	## Attaches cached sculpted bark root buttresses directly to the tree GLB host (in unscaled
	## tree-local coordinates) so blunt cylinder trunks (pine, apple, twin-trunk birch) grip organically
	## below y=0 into the ground tile! (oak GLB already has native flared roots.)
	if trunk_host == null or species == "oak":
		return
	var v_i: int = absi(variant_idx) % 3
	var cache_k := "tree_roots|%s|%d" % [species, v_i]
	var mi := _get_or_build(cache_k, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		var yaw_off: float = float(v_i) * 0.85
		if species == "pine":
			# Subtle tapered ribbed conifer collar flaring into ground (tree_pine_lowpoly base r=0.36)
			add_lathe(sctx, Vector3.ZERO, [
				Vector2(0.455, -0.06), Vector2(0.425, 0.02), Vector2(0.375, 0.13), Vector2(0.345, 0.25)
			], "wood_dark", 10, Vector3(0.0, rad_to_deg(yaw_off), 0.0), 5, 0.09, "palette", false, false)
			var angles_p: Array[float] = [0.35 + yaw_off, 2.38 + yaw_off, 4.42 + yaw_off]
			for ri in range(angles_p.size()):
				var ang: float = angles_p[ri]
				var ca: float = cos(ang)
				var sa: float = sin(ang)
				var r_out: float = 0.56 + (0.04 if ri == 0 else 0.0)
				var pts: Array[Vector3] = [
					Vector3(ca * 0.22, 0.21, sa * 0.22),
					Vector3(ca * 0.43, 0.065, sa * 0.43),
					Vector3(ca * r_out, -0.065, sa * r_out),
				]
				var rads: Array[float] = [0.125, 0.095, 0.048]
				Sculpt.add_tube_path(sctx, pts, rads, "wood_dark", 6, 2, false, false, Vector2(1.0, 0.84), "palette")
		elif species == "apple":
			# Warm cedar orchard root flare (tree_apple_lowpoly base r=0.38)
			add_lathe(sctx, Vector3.ZERO, [
				Vector2(0.470, -0.06), Vector2(0.438, 0.02), Vector2(0.390, 0.12), Vector2(0.362, 0.22)
			], "wood_cedar", 10, Vector3(0.0, rad_to_deg(yaw_off), 0.0), 5, 0.08, "palette", false, false)
			var angles_a: Array[float] = [0.55 + yaw_off, 2.65 + yaw_off, 4.75 + yaw_off]
			for ri in range(angles_a.size()):
				var ang: float = angles_a[ri]
				var ca: float = cos(ang)
				var sa: float = sin(ang)
				var pts_a: Array[Vector3] = [
					Vector3(ca * 0.24, 0.19, sa * 0.24),
					Vector3(ca * 0.44, 0.06, sa * 0.44),
					Vector3(ca * 0.57, -0.06, sa * 0.57),
				]
				var rads_a: Array[float] = [0.12, 0.09, 0.046]
				Sculpt.add_tube_path(sctx, pts_a, rads_a, "wood_cedar", 6, 2, false, false, Vector2(1.0, 0.85), "palette")
		elif species == "birch":
			# Twin-trunk silver birch dark fissured/mossy basal bark collars (x in [-0.34, 0.32], z in [-0.23, 0.21])
			# Transitions bright white paper-birch trunks naturally into dark soil-gripping roots!
			add_lathe(sctx, Vector3(-0.17, 0.0, -0.01), [
				Vector2(0.245, -0.06), Vector2(0.218, 0.02), Vector2(0.186, 0.12), Vector2(0.168, 0.23)
			], "wood_drift", 9, Vector3.ZERO, 4, 0.07, "palette", false, false, "wood_dark", 0)
			add_lathe(sctx, Vector3(0.16, 0.0, 0.01), [
				Vector2(0.225, -0.06), Vector2(0.198, 0.02), Vector2(0.168, 0.11), Vector2(0.150, 0.20)
			], "wood_drift", 9, Vector3.ZERO, 4, 0.07, "palette", false, false, "wood_dark", 0)
			var birch_spurs: Array[Array] = [
				[Vector3(-0.19, 0.14, 0.05), Vector3(-0.34, 0.045, 0.18), Vector3(-0.46, -0.055, 0.28)],
				[Vector3( 0.17, 0.13, 0.06), Vector3( 0.32, 0.045, 0.17), Vector3( 0.44, -0.055, 0.26)],
				[Vector3(-0.04, 0.12, -0.08), Vector3(-0.08, 0.04, -0.24), Vector3(-0.12, -0.055, -0.36)],
			]
			for sp_arr in birch_spurs:
				var pts_b: Array[Vector3] = [sp_arr[0] as Vector3, sp_arr[1] as Vector3, sp_arr[2] as Vector3]
				Sculpt.add_tube_path(sctx, pts_b, [0.082, 0.062, 0.032], "wood_dark", 6, 2, false, false, Vector2(1.0, 0.82), "palette")
		elif species == "palm":
			add_lathe(sctx, Vector3.ZERO, [
				Vector2(0.42, -0.05), Vector2(0.36, 0.03), Vector2(0.27, 0.14), Vector2(0.22, 0.22)
			], "wood_oak", 9, Vector3.ZERO, 4, 0.07, "palette", false, false)
	, "TreeRootButtress", "warm", false)
	trunk_host.add_child(mi)


static func build_tree_grounding_embrace(
	root: Node3D,
	species: String,
	season_id: String = "summer",
	is_lake: bool = false,
	variant_idx: int = 0,
	catalog: ValleyCatalog = null,
	compact: bool = false
) -> void:
	## Attaches cached world-scale (16 px/m calibrated) organic moss/fallen-leaf/snow cushions +
	## camera-facing (+Z) wind-swaying 3D grass/fern blades directly onto the unrotated prop root so
	## foreground grass physically overlaps the lower trunk seam and eliminates the "pasted sticker" look!
	if root == null:
		return
	var s_clean: String = season_id.strip_edges().to_lower()
	if s_clean.is_empty():
		s_clean = "summer"
	var v_i: int = absi(variant_idx) % 3
	var cache_k := "tree_embrace|%s|%s|%d|%d|%d" % [species, s_clean, 1 if is_lake else 0, v_i, 1 if compact else 0]
	var mi := _get_or_build(cache_k, catalog, func(sctx: Sculpt.SculptCtx) -> void:
		var r_base: float = 0.56
		if species == "pine":
			r_base = 0.52
		elif species == "apple":
			r_base = 0.53
		elif species == "birch":
			r_base = 0.44
		elif species == "stump":
			r_base = 0.56
		elif species == "palm":
			r_base = 0.48
		var is_winter: bool = (s_clean == "winter")
		var is_autumn: bool = (s_clean == "autumn")
		var is_spring: bool = (s_clean == "spring")

		# Palette ramp choices matching season + biome + tree species (ZERO pure black!)
		var moss_a: String = "foliage_pine" if (is_lake or species == "pine") else "roof_moss_green"
		var moss_b: String = "roof_moss_green" if (is_lake or species == "pine") else "foliage_meadow"
		var blade_a: String = "foliage_meadow"
		var blade_b: String = "foliage_pine" if (is_lake or species == "pine") else "roof_moss_green"
		if species == "palm":
			moss_a = "stone_warm"
			moss_b = "wall_butter"
			blade_a = "roof_moss_green"
			blade_b = "foliage_pine"
		elif is_autumn:
			if species == "pine":
				moss_a = "roof_moss_green"
				moss_b = "wood_oak"
				blade_a = "roof_moss_green"
				blade_b = "roof_honey_thatch"
			else:
				moss_a = "fabric_ochre"
				moss_b = "roof_terracotta"
				blade_a = "roof_honey_thatch"
				blade_b = "roof_moss_green"
		elif is_winter:
			moss_a = "wall_cream"
			moss_b = "wall_sky"
			blade_a = "wall_sage"
			blade_b = "foliage_pine"

		var flip: float = -1.0 if (v_i == 1) else 1.0

		# 1. Organic low moss / fallen-leaf / snow-drift cushions hugging the trunk root crevices
		var puff_ry: float = 0.115 if is_winter else 0.088
		var p_fl := Vector3(-r_base * 0.74 * flip, puff_ry * 0.26, r_base * 0.56)
		var p_fr := Vector3( r_base * 0.72 * flip, puff_ry * 0.22, r_base * 0.52)
		var p_fc := Vector3( 0.04 * flip, puff_ry * 0.20, r_base * 0.74)
		var p_side := Vector3(-r_base * 0.94 * flip, puff_ry * 0.18, -r_base * 0.10)
		add_foliage_puff(sctx, p_fl, Vector3(0.32, puff_ry, 0.25), moss_a, Vector3(0.0, 18.0 * flip, 0.0), 5, 8, 0.10, 0.6 + float(v_i), 0.52, "palette")
		add_foliage_puff(sctx, p_fr, Vector3(0.30, puff_ry * 0.92, 0.24), moss_b if (is_autumn or not is_winter) else moss_a, Vector3(0.0, -24.0 * flip, 0.0), 5, 8, 0.10, 2.1 + float(v_i), 0.52, "palette")
		add_foliage_puff(sctx, p_fc, Vector3(0.24, puff_ry * 0.78, 0.19), moss_b if (species == "palm" or not is_winter) else moss_a, Vector3(0.0, 6.0 * flip, 0.0), 4, 8, 0.09, 1.3 + float(v_i), 0.50, "palette")
		if not compact:
			add_foliage_puff(sctx, p_side, Vector3(0.22, puff_ry * 0.85, 0.18), moss_b, Vector3(0.0, 12.0, 0.0), 4, 8, 0.09, 3.7 + float(v_i), 0.52, "palette")
			if is_winter:
				# Soft snow drift shoulder along the sheltered rear-right side of roots
				var p_bk := Vector3(r_base * 0.76 * flip, puff_ry * 0.24, -r_base * 0.42)
				add_foliage_puff(sctx, p_bk, Vector3(0.27, puff_ry * 1.05, 0.21), moss_b, Vector3(0.0, -14.0, 0.0), 5, 8, 0.08, 4.9, 0.52, "palette")
				if species == "pine":
					# Tiny frosted moss peek in conifer winter tree-well
					add_foliage_puff(sctx, Vector3(0.06 * flip, 0.025, r_base * 0.78), Vector3(0.16, 0.048, 0.13), "foliage_pine", Vector3.ZERO, 4, 7, 0.10, 1.2, 0.55, "palette")
			elif v_i != 2 and species != "palm":
				# Small nestled mossy woodland pebble tucked between root forks
				var st_pos := Vector3(r_base * 0.88 * flip, 0.032, -r_base * 0.06)
				add_foliage_puff(sctx, st_pos, Vector3(0.15, 0.068, 0.13), "stone_field" if is_lake else "stone_warm", Vector3(0.0, 28.0 * flip, 0.0), 4, 8, 0.07, 1.5, 0.55, "palette")
				if is_spring and species in ["apple", "oak", "birch"] and v_i == 0:
					# Subtle fallen spring blossom petal cluster near root foot
					add_foliage_puff(sctx, Vector3(0.14 * flip, 0.024, r_base * 0.84), Vector3(0.11, 0.030, 0.09), "wall_blush", Vector3.ZERO, 4, 7, 0.08, 2.8, 0.55, "palette")
			elif is_lake and not is_autumn and not is_winter and species in ["pine", "oak", "stump"] and v_i == 2:
				# Tiny nestled woodland mushroom cap tucked right beside a Lake District pine/oak root
				var mp := Vector3(r_base * 0.86 * flip, -0.01, r_base * 0.22)
				add_lathe(sctx, mp, [Vector2(0.038, 0.0), Vector2(0.030, 0.095)], "wall_cream", 7, Vector3.ZERO, 0, 0.0, "palette", false, false)
				add_lathe(sctx, mp + Vector3(0.0, 0.085, 0.0), [Vector2(0.095, 0.0), Vector2(0.102, 0.032), Vector2(0.055, 0.068), Vector2(0.002, 0.078)], "roof_terracotta", 8, Vector3(0.0, 0.0, 8.0 * flip), 0, 0.0, "palette", true, true)

		# 2. Camera-facing (+Z) foreground embracing 3D grass/fern blades (wind-swaying "foliage" slot!)
		# These physically overlap the bottom 3-6px of the trunk in 3/4 view, breaking the horizontal outline cut!
		var blade_specs: Array[Array] = []
		if is_winter:
			# Sparse frosted grass/pine-reed tufts poking gently through the winter snow pillows
			blade_specs = [
				[-0.50 * flip, 0.92, 0.28, 0.095, 0.10, -0.03, -24.0 * flip, blade_a],
				[ 0.18 * flip, 0.98, 0.26, 0.090, 0.09, -0.02,  14.0 * flip, blade_b],
				[ 0.62 * flip, 0.80, 0.29, 0.095, 0.10, -0.03,  38.0 * flip, blade_a],
			]
		elif compact:
			blade_specs = [
				[-0.66 * flip, 0.84, 0.34, 0.105, 0.14, -0.04, -34.0 * flip, blade_a],
				[-0.14 * flip, 0.98, 0.32, 0.102, 0.13, -0.03,  -8.0 * flip, blade_b],
				[ 0.34 * flip, 0.94, 0.35, 0.105, 0.14, -0.04,  20.0 * flip, blade_a],
				[ 0.78 * flip, 0.64, 0.31, 0.100, 0.12, -0.03,  54.0 * flip, blade_b],
			]
		else:
			blade_specs = [
				[-0.86 * flip, 0.46, 0.36, 0.108, 0.15, -0.04, -62.0 * flip, blade_b],
				[-0.58 * flip, 0.86, 0.42, 0.116, 0.18, -0.05, -30.0 * flip, blade_a],
				[-0.24 * flip, 1.00, 0.35, 0.108, 0.15, -0.04, -12.0 * flip, blade_b],
				[ 0.06 * flip, 1.02, 0.40, 0.114, 0.17, -0.04,   6.0 * flip, blade_a],
				[ 0.38 * flip, 0.92, 0.37, 0.110, 0.16, -0.04,  24.0 * flip, blade_b],
				[ 0.72 * flip, 0.72, 0.40, 0.114, 0.17, -0.05,  46.0 * flip, blade_a],
				[ 0.94 * flip, 0.30, 0.34, 0.104, 0.14, -0.03,  74.0 * flip, blade_b],
			]
		for bi in range(blade_specs.size()):
			var sp: Array = blade_specs[bi]
			var bx: float = float(sp[0]) * r_base
			var bz: float = float(sp[1]) * r_base
			var blen: float = float(sp[2]) * (0.94 + float((v_i + bi) % 3) * 0.08)
			var bwid: float = float(sp[3])
			var arch: float = float(sp[4])
			var droop: float = float(sp[5])
			var yaw_d: float = float(sp[6])
			var b_ramp: String = String(sp[7])
			# Pitch slightly upward (-32 deg around local X tilts +Z blade upward cleanly toward camera & sky!)
			var pitch_d: float = -34.0 - float((bi + v_i) % 3) * 6.0
			add_curved_leaf(sctx, Vector3(bx, -0.015, bz), blen, bwid, arch, droop, Vector3(pitch_d, yaw_d, 0.0), b_ramp, "foliage", 4, 0.014, 0.16)
	, "TreeGroundEmbrace", "warm", false)
	root.add_child(mi)

