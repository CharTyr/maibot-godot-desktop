extends RefCounted
class_name IsleCritterSea3D
## MaiValley 3D Procedural Sea Creature Model Forge (all 32 Isle diving species).
## Every species has its own biologically distinct sculpted 3D ArrayMesh built via
## IsleCritter3DSculpt + UgcProceduralAssetBuilder.BuildCtx + ValleyCatalog 39x5 palette ramps
## (zero BoxMesh, zero pure black, native toon_palette.gdshader & 1px pixel outline!)
## AND articulated pivots driven in real time by animate_sea_3d(...)!

const S = preload("res://scripts/isle/world/isle_critter_3d_sculpt.gd")

static var _mesh_cache: Dictionary = {}
const MAX_MESH_CACHE: int = 128 # cache_key -> Dictionary {body, parts, anim_kind, scale, glow_color, glow_pos}


static func clear_cache() -> void:
	_mesh_cache.clear()


static func _world_scale_for(sea_id: String) -> float:
	match sea_id:
		"sea_spider_crab":
			return 0.78
		"sea_red_king_crab", "sea_gigantic_clam":
			return 0.72
		"sea_snow_crab", "sea_spiny_lobster", "sea_giant_isopod", "sea_horseshoe_crab", "sea_octopus", "sea_wakame_kelp":
			return 0.62
		"sea_vampire_squid", "sea_anemone", "sea_dungeness_crab", "sea_gazami_crab", "sea_moon_jellyfish", "sea_chambered_nautilus", "sea_spotted_garden_eel":
			return 0.54
		_:
			return 0.46


static func _shift_pts(pts: Array, off: Vector3) -> Array:
	var out: Array = []
	for p in pts:
		out.append((p as Vector3) - off)
	return out


static func _add_part(parts: Array, part_name: String, mesh: ArrayMesh, pivot_pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> void:
	if mesh == null or mesh.get_surface_count() == 0:
		return
	parts.append({
		"name": part_name,
		"mesh": mesh,
		"pos": pivot_pos,
		"rot_deg": rot_deg,
	})


static func _build_wakame_kelp(cat: ValleyCatalog) -> Dictionary:
	# Holdfast root on Body; 3 ruffled emerald kelp fronds on FrondPivot for gentle ocean-current sway!
	var bctx := S.SculptCtx.new(cat)
	S.add_dome(bctx, Vector3(0.0, 0.0, 0.0), Vector3(0.14, 0.08, 0.14), "wood_dark", Vector3.ZERO, 4, 8)

	var piv := Vector3(0.0, 0.04, 0.0)
	var fctx := S.SculptCtx.new(cat)
	var fronds := [
		[Vector3(-0.04, 0.04, -0.02), Vector3(-12.0, -28.0, 18.0), 0.92, "foliage_pine"],
		[Vector3(0.02, 0.04, 0.03), Vector3(10.0, 12.0, -10.0), 1.04, "foliage_meadow"],
		[Vector3(0.05, 0.04, -0.04), Vector3(-8.0, 56.0, -22.0), 0.84, "roof_moss_green"],
	]
	for fr in fronds:
		var pos: Vector3 = (fr[0] as Vector3) - piv
		var rot_d: Vector3 = fr[1] as Vector3
		var h: float = float(fr[2])
		var rmp: String = String(fr[3])
		var b := Basis.from_euler(Vector3(deg_to_rad(rot_d.x), deg_to_rad(rot_d.y), deg_to_rad(rot_d.z)))
		var blade_xf := Transform3D(b * Basis.from_euler(Vector3(deg_to_rad(-90.0), 0.0, 0.0)), pos)
		var poly := [
			Vector2(0.0, 0.0), Vector2(0.11, 0.14 * h), Vector2(0.19, 0.28 * h), Vector2(0.13, 0.42 * h),
			Vector2(0.21, 0.58 * h), Vector2(0.14, 0.76 * h), Vector2(0.0, 0.92 * h),
			Vector2(-0.14, 0.76 * h), Vector2(-0.21, 0.58 * h), Vector2(-0.13, 0.42 * h),
			Vector2(-0.19, 0.28 * h), Vector2(-0.11, 0.14 * h),
		]
		S.add_wing_plate(fctx, poly, 0.028, rmp, blade_xf, 0.024, "foliage")
		S.add_tube_path(fctx, [pos, pos + b * Vector3(0.0, 0.84 * h, 0.0)], [0.024, 0.010], "foliage_pine", 5, 1, true, true, Vector2.ONE, "foliage")

	var parts: Array = []
	_add_part(parts, "FrondPivot", fctx.commit_mesh(), piv)
	return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "kelp"}


static func _build_sea_grapes(cat: ValleyCatalog) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	S.add_dome(bctx, Vector3(0.0, 0.0, 0.0), Vector3(0.14, 0.06, 0.14), "roof_moss_green", Vector3.ZERO, 4, 8)

	var piv := Vector3(0.0, 0.04, 0.0)
	var fctx := S.SculptCtx.new(cat)
	var stalks := [
		[Vector3(0.0, 0.04, 0.0), Vector3(-0.16, 0.36, 0.08), Vector3(-0.22, 0.68, 0.12), 5],
		[Vector3(0.0, 0.04, 0.0), Vector3(0.02, 0.44, -0.02), Vector3(0.04, 0.80, -0.04), 6],
		[Vector3(0.0, 0.04, 0.0), Vector3(0.18, 0.34, -0.08), Vector3(0.24, 0.64, -0.10), 5],
	]
	for st in stalks:
		var p0: Vector3 = (st[0] as Vector3) - piv
		var p1: Vector3 = (st[1] as Vector3) - piv
		var p2: Vector3 = (st[2] as Vector3) - piv
		var cnt: int = int(st[3])
		S.add_tube_path(fctx, [p0, p1, p2], [0.026, 0.020, 0.014], "foliage_pine", 5, 2)
		for bi in range(cnt):
			var u := lerpf(0.22, 1.0, float(bi) / float(cnt - 1))
			var ctr := p0.lerp(p1, minf(u * 2.0, 1.0)).lerp(p2, maxf(0.0, u * 2.0 - 1.0))
			for ring_i in range(3):
				var ang := float(bi) * 1.45 + float(ring_i) * TAU / 3.0
				var off := Vector3(cos(ang) * 0.068, 0.0, sin(ang) * 0.068)
				S.add_ellipsoid(fctx, ctr + off, Vector3.ONE * 0.058, "foliage_meadow" if (bi + ring_i) % 2 == 0 else "roof_moss_green", Vector3.ZERO, 4, 6)
		S.add_ellipsoid(fctx, p2 + Vector3(0, 0.04, 0), Vector3.ONE * 0.060, "foliage_meadow", Vector3.ZERO, 4, 6)

	var parts: Array = []
	_add_part(parts, "FrondPivot", fctx.commit_mesh(), piv)
	return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "kelp"}


static func _build_sea_anemone(cat: ValleyCatalog) -> Dictionary:
	# Plump coral-rose column on Body; waving double blooming tentacle crown split onto Outer/Inner pivots!
	var bctx := S.SculptCtx.new(cat)
	S.add_tube_path(bctx, [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.14, 0.0),
		Vector3(0.0, 0.30, 0.0),
		Vector3(0.0, 0.38, 0.0),
	], [0.24, 0.21, 0.26, 0.23], "roof_berry_red", 12, 1, true, true)
	S.add_ellipsoid(bctx, Vector3(0.0, 0.38, 0.0), Vector3(0.22, 0.06, 0.22), "fabric_coral", Vector3.ZERO, 5, 10)

	var piv := Vector3(0.0, 0.37, 0.0)
	var octx := S.SculptCtx.new(cat)
	for ti in range(10):
		var a := float(ti) * TAU / 10.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		var p0 := Vector3(0.0, 0.36, 0.0) + dir * 0.18 - piv
		var p1 := Vector3(0.0, 0.56, 0.0) + dir * 0.34 - piv
		var p2 := Vector3(0.0, 0.62 + sin(float(ti) * 1.7) * 0.06, 0.0) + dir * 0.44 - piv
		S.add_tube_path(octx, [p0, p1, p2], [0.044, 0.036, 0.026], "fabric_coral", 6, 2)
		S.add_ellipsoid(octx, p2, Vector3.ONE * 0.038, "wall_blush", Vector3.ZERO, 4, 6)

	var ictx := S.SculptCtx.new(cat)
	for ti in range(6):
		var a := float(ti) * TAU / 6.0 + 0.3
		var dir := Vector3(cos(a), 0.0, sin(a))
		var p0 := Vector3(0.0, 0.39, 0.0) + dir * 0.09 - piv
		var p1 := Vector3(0.0, 0.64, 0.0) + dir * 0.16 - piv
		var p2 := Vector3(0.0, 0.78, 0.0) + dir * 0.22 - piv
		S.add_tube_path(ictx, [p0, p1, p2], [0.040, 0.032, 0.024], "fabric_coral", 6, 2)
		S.add_ellipsoid(ictx, p2, Vector3.ONE * 0.036, "fabric_cream", Vector3.ZERO, 4, 6)

	var parts: Array = []
	_add_part(parts, "OuterCrownPivot", octx.commit_mesh(), piv)
	_add_part(parts, "InnerCrownPivot", ictx.commit_mesh(), piv)
	return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "anemone"}


static func _build_starfish(cat: ValleyCatalog) -> Dictionary:
	var ctx := S.SculptCtx.new(cat)
	S.add_dome(ctx, Vector3(0.0, 0.02, 0.0), Vector3(0.18, 0.14, 0.18), "fabric_coral", Vector3.ZERO, 6, 10)
	S.add_spot_dome(ctx, Vector3(0.0, 0.155, 0.0), Vector3.UP, 0.055, 0.025, "wall_cream")
	for arm in range(5):
		var a := float(arm) * TAU / 5.0 - PI * 0.5
		var dir := Vector3(cos(a), 0.0, sin(a))
		S.add_tube_path(ctx, [
			dir * 0.06 + Vector3(0.0, 0.08, 0.0),
			dir * 0.26 + Vector3(0.0, 0.065, 0.0),
			dir * 0.46 + Vector3(0.0, 0.04, 0.0),
		], [0.115, 0.075, 0.024], "fabric_coral", 8, 2, true, true, Vector2(1.15, 0.75))
		for step_v in [0.18, 0.29, 0.39]:
			var sv: float = float(step_v)
			S.add_spot_dome(ctx, dir * sv + Vector3(0.0, 0.12 - sv * 0.12, 0.0), Vector3.UP, 0.028, 0.018, "wall_cream")
	return {"body": ctx.commit_mesh(), "parts": [], "anim_kind": "benthic"}


static func _build_urchin(cat: ValleyCatalog, is_pencil: bool) -> Dictionary:
	var core_r := "terracotta_pot" if is_pencil else "roof_lavender"
	var spine_r := "roof_berry_red" if is_pencil else "outline"
	var bctx := S.SculptCtx.new(cat)
	S.add_ellipsoid(bctx, Vector3(0.0, 0.195, 0.0), Vector3(0.22, 0.19, 0.22), core_r, Vector3.ZERO, 8, 12)

	var piv := Vector3(0.0, 0.195, 0.0)
	var sa_ctx := S.SculptCtx.new(cat)
	var sb_ctx := S.SculptCtx.new(cat)
	var lat_rings := [
		[0.25, 4 if is_pencil else 6],
		[0.62, 6 if is_pencil else 10],
		[0.98, 6 if is_pencil else 10],
	]
	for lr in lat_rings:
		var phi := float(lr[0]) * PI * 0.5
		var cnt := int(lr[1])
		for i in range(cnt):
			var th := float(i) * TAU / float(cnt) + phi * 1.3
			var d := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th)).normalized()
			var p0 := d * 0.16
			var p1 := d * (0.48 if is_pencil else 0.46)
			var target_ctx := sa_ctx if (i % 2 == 0) else sb_ctx
			if is_pencil:
				var pm := p0.lerp(p1, 0.62)
				S.add_tube_path(target_ctx, [p0, pm], [0.044, 0.038], spine_r, 6)
				S.add_tube_path(target_ctx, [pm, p1], [0.038, 0.030], "fabric_cream", 6)
			else:
				S.add_tube_path(target_ctx, [p0, p1], [0.026, 0.006], spine_r, 5)
	if not is_pencil:
		S.add_tube_path(sa_ctx, [Vector3(0, 0.16, 0), Vector3(0, 0.40, 0)], [0.026, 0.006], spine_r, 5)

	var parts: Array = []
	_add_part(parts, "SpinesAPivot", sa_ctx.commit_mesh(), piv)
	_add_part(parts, "SpinesBPivot", sb_ctx.commit_mesh(), piv)
	return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "urchin"}


static func _build_sand_dollar(cat: ValleyCatalog) -> Dictionary:
	var ctx := S.SculptCtx.new(cat)
	S.add_dome(ctx, Vector3(0.0, 0.02, 0.0), Vector3(0.42, 0.095, 0.42), "stone_warm", Vector3.ZERO, 6, 16)
	S.add_spot_dome(ctx, Vector3(0.0, 0.11, 0.0), Vector3.UP, 0.055, 0.018, "wood_dark")
	for arm in range(5):
		var a := float(arm) * TAU / 5.0 - PI * 0.5
		var p := Vector3(cos(a) * 0.18, 0.105, sin(a) * 0.18)
		S.add_ellipsoid(ctx, p, Vector3(0.115, 0.022, 0.052), "fabric_cream", Vector3(0.0, -rad_to_deg(a), 0.0), 4, 8)
	return {"body": ctx.commit_mesh(), "parts": [], "anim_kind": "benthic"}


static func _build_bivalve(cat: ValleyCatalog, sea_id: String) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	var vctx := S.SculptCtx.new(cat)
	var parts: Array = []
	match sea_id:
		"sea_mussel":
			var piv := Vector3(0.0, 0.12, -0.22)
			S.add_ellipsoid(bctx, Vector3(-0.08, 0.14, -0.04), Vector3(0.16, 0.09, 0.36), "fabric_navy", Vector3(8.0, -24.0, 10.0), 8, 12)
			S.add_ellipsoid(vctx, Vector3(0.09, 0.16, 0.04) - piv, Vector3(0.17, 0.10, 0.38), "iron_dark", Vector3(4.0, 18.0, -8.0), 8, 12)
			S.add_spot_dome(vctx, Vector3(0.11, 0.25, 0.06) - piv, Vector3.UP, 0.09, 0.02, "roof_slate_blue")
			_add_part(parts, "TopValvePivot", vctx.commit_mesh(), piv)
		"sea_pearl_oyster":
			var piv := Vector3(0.0, 0.16, -0.26)
			S.add_fluted_shell(bctx, Vector3(0.0, 0.10, 0.0), 0.38, 0.09, 5, 0.018, PI * 1.15, "wood_drift", Vector3(180.0, 0.0, 0.0))
			S.add_ellipsoid(bctx, Vector3(0.0, 0.12, 0.04), Vector3(0.28, 0.04, 0.24), "wall_blush", Vector3.ZERO, 5, 10)
			S.add_ellipsoid(bctx, Vector3(0.0, 0.21, 0.06), Vector3.ONE * 0.125, "fabric_cream", Vector3.ZERO, 8, 12, 1.0, "glass")
			# Upper lid hinged at rear umbo!
			S.add_fluted_shell(vctx, Vector3(0.0, 0.24, -0.18) - piv, 0.36, 0.09, 5, 0.018, PI * 1.15, "wood_drift", Vector3(-56.0, 0.0, 0.0))
			S.add_ellipsoid(vctx, Vector3(0.0, 0.27, -0.12) - piv, Vector3(0.24, 0.04, 0.20), "wall_lavender", Vector3(-56.0, 0.0, 0.0), 5, 10)
			_add_part(parts, "TopValvePivot", vctx.commit_mesh(), piv)
		"sea_scallop":
			var piv := Vector3(0.0, 0.06, -0.24)
			S.add_wing_plate(bctx, [
				Vector2(-0.18, -0.30), Vector2(0.18, -0.30), Vector2(0.14, -0.18), Vector2(-0.14, -0.18)
			], 0.07, "fabric_cream", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.06, 0.0)))
			S.add_dome(bctx, Vector3(0.0, 0.04, 0.04), Vector3(0.36, 0.06, 0.32), "wall_blush", Vector3.ZERO, 5, 12)
			S.add_fluted_shell(vctx, Vector3(0.0, 0.08, 0.06) - piv, 0.44, 0.14, 7, 0.026, PI * 1.18, "fabric_coral", Vector3(8.0, 0.0, 0.0), "palette", "wall_blush")
			_add_part(parts, "TopValvePivot", vctx.commit_mesh(), piv)
		"sea_venus_clam":
			var piv := Vector3(0.0, 0.14, -0.24)
			S.add_dome(bctx, Vector3(0.0, 0.14, 0.0), Vector3(0.36, 0.13, 0.30), "stone_warm", Vector3(180.0, 0.0, 0.0), 6, 16)
			S.add_dome(vctx, Vector3(0.0, 0.14, 0.0) - piv, Vector3(0.36, 0.18, 0.30), "wall_cream", Vector3.ZERO, 8, 16)
			S.add_ellipsoid(vctx, Vector3(0.0, 0.24, -0.14) - piv, Vector3(0.16, 0.10, 0.13), "roof_honey_thatch", Vector3.ZERO, 6, 10)
			S.add_ellipsoid(vctx, Vector3(0.0, 0.22, 0.04) - piv, Vector3(0.28, 0.11, 0.18), "roof_honey_thatch", Vector3(10.0, 0.0, 0.0), 6, 12)
			S.add_ellipsoid(vctx, Vector3(0.0, 0.24, -0.02) - piv, Vector3(0.22, 0.10, 0.13), "wall_cream", Vector3(6.0, 0.0, 0.0), 6, 10)
			_add_part(parts, "TopValvePivot", vctx.commit_mesh(), piv)
		_:
			# sea_gigantic_clam: Grounded (minY == 0.0) solid fluted lower shell + pearlescent cavity + plush turquoise mantle + hinged upper valve!
			var piv := Vector3(0.0, 0.21, -0.24)
			S.add_dome(bctx, Vector3(0.0, 0.0, -0.02), Vector3(0.34, 0.14, 0.26), "stone_warm", Vector3.ZERO, 5, 12)
			S.add_fluted_shell(bctx, Vector3(0.0, 0.20, 0.04), 0.48, 0.14, 5, 0.042, PI * 1.04, "stone_warm", Vector3(168.0, 0.0, 0.0), "palette", "wall_cream")
			# Solid inner pearlescent bowl & plump sapphire-teal mantle cushion so shell interior never looks hollow!
			S.add_ellipsoid(bctx, Vector3(0.0, 0.18, 0.03), Vector3(0.38, 0.065, 0.28), "wall_cream", Vector3.ZERO, 6, 12)
			S.add_ellipsoid(bctx, Vector3(0.0, 0.22, 0.07), Vector3(0.35, 0.085, 0.24), "sky_water", Vector3.ZERO, 6, 12)
			var m_pts: Array = []
			var m_rads: Array = []
			for mi in range(11):
				var u := float(mi) / 10.0
				var x := lerpf(-0.38, 0.38, u)
				var z := 0.20 + sin(u * PI) * 0.14 + sin(u * TAU * 2.5) * 0.035
				var y := 0.25 + sin(u * TAU * 2.5) * 0.028
				m_pts.append(Vector3(x, y, z))
				m_rads.append(0.066 + sin(u * PI) * 0.026)
			S.add_tube_path(bctx, m_pts, m_rads, "fabric_teal", 8, 1, true, true, Vector2.ONE, "palette", "sky_water", 2)
			S.add_fluted_shell(vctx, Vector3(0.0, 0.31, -0.08) - piv, 0.48, 0.16, 5, 0.044, PI * 1.04, "stone_warm", Vector3(-32.0, 0.0, 0.0), "palette", "wall_cream")
			S.add_ellipsoid(vctx, Vector3(0.0, 0.32, 0.02) - piv, Vector3(0.35, 0.045, 0.24), "wall_cream", Vector3(-32.0, 0.0, 0.0), 5, 10)
			_add_part(parts, "TopValvePivot", vctx.commit_mesh(), piv)
	return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "bivalve"}


static func _build_spiral(cat: ValleyCatalog, sea_id: String) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	var parts: Array = []
	match sea_id:
		"sea_whelk":
			S.add_spiral_shell(bctx, Vector3(0.0, 0.175, 0.0), 3.3, 0.015, 0.22, 0.018, 0.145, 0.56, "roof_honey_thatch", "wood_cedar", Vector3(6.0, 18.0, 0.0), 36, 8)
			S.add_ellipsoid(bctx, Vector3(0.14, 0.225, 0.14), Vector3(0.085, 0.115, 0.055), "wood_dark", Vector3(0, 42.0, 0), 5, 8)
			return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "benthic"}
		"sea_abalone":
			var ay := 0.055
			S.add_dome(bctx, Vector3(0.0, 0.14 + ay, 0.0), Vector3(0.38, 0.14, 0.28), "foliage_pine", Vector3(198.0, 0.0, 14.0), 7, 14)
			S.add_ellipsoid(bctx, Vector3(0.0, 0.17 + ay, 0.01), Vector3(0.32, 0.055, 0.23), "fabric_teal", Vector3(18.0, 0.0, -14.0), 6, 14)
			S.add_ellipsoid(bctx, Vector3(-0.04, 0.205 + ay, 0.02), Vector3(0.20, 0.036, 0.14), "sky_water", Vector3(18.0, 0.0, -14.0), 5, 12)
			S.add_ellipsoid(bctx, Vector3(-0.08, 0.225 + ay, 0.03), Vector3(0.10, 0.025, 0.075), "wall_lavender", Vector3(18.0, 0.0, -14.0), 4, 8)
			for pi in range(5):
				var a := lerpf(-0.65, 1.25, float(pi) / 4.0)
				S.add_spot_dome(bctx, Vector3(cos(a) * 0.30, 0.20 + ay + sin(a) * 0.045, sin(a) * 0.21), Vector3.UP, 0.028, 0.018, "outline")
			return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "benthic"}
		_:
			# sea_chambered_nautilus: Coiled shell + eyes on Body (grounded minY == 0.0); waving coral tentacles on TentaclesPivot!
			var ny := 0.068
			S.add_spiral_shell(bctx, Vector3(0.0, 0.34 + ny, -0.02), 2.55, 0.015, 0.24, 0.024, 0.165, 0.0, "wall_cream", "terracotta_pot", Vector3(0.0, -52.0, 90.0), 34, 10)
			S.add_ellipsoid(bctx, Vector3(0.06, 0.23 + ny, 0.22), Vector3(0.12, 0.11, 0.11), "wall_blush", Vector3.ZERO, 6, 8)
			S.add_eye(bctx, Vector3(0.16, 0.25 + ny, 0.24), 0.040, Vector3(0.7, 0.1, 0.7), "wall_cream", "outline", true)
			S.add_eye(bctx, Vector3(-0.04, 0.25 + ny, 0.27), 0.040, Vector3(-0.3, 0.1, 0.9), "wall_cream", "outline", true)
			var tpiv := Vector3(0.02, 0.18 + ny, 0.30)
			var tctx := S.SculptCtx.new(cat)
			for ti in range(5):
				var tx := lerpf(-0.08, 0.12, float(ti) / 4.0)
				S.add_tube_path(tctx, _shift_pts([Vector3(tx, 0.18 + ny, 0.30), Vector3(tx * 1.3, 0.14 + ny, 0.42), Vector3(tx * 1.5, 0.17 + ny, 0.49)], tpiv), [0.024, 0.016, 0.010], "fabric_coral", 5, 2)
			_add_part(parts, "TentaclesPivot", tctx.commit_mesh(), tpiv)
			return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "nautilus"}


static func _build_cephalopod(cat: ValleyCatalog, sea_id: String) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	var parts: Array = []
	match sea_id:
		"sea_umbrella_octopus":
			S.add_dome(bctx, Vector3(0.0, 0.14, 0.0), Vector3(0.28, 0.30, 0.28), "fabric_coral", Vector3.ZERO, 8, 14)
			S.add_eye(bctx, Vector3(0.11, 0.27, 0.25), 0.046, Vector3(0.3, 0.1, 0.9), "fabric_cream", "outline", false)
			S.add_eye(bctx, Vector3(-0.11, 0.27, 0.25), 0.046, Vector3(-0.3, 0.1, 0.9), "fabric_cream", "outline", false)
			# Articulated twin cute dumbo ear-fins!
			for side in [-1.0, 1.0]:
				var fpiv := Vector3(side * 0.20, 0.35, -0.02)
				var fctx := S.SculptCtx.new(cat)
				S.add_ellipsoid(fctx, Vector3(side * 0.26, 0.36, -0.02) - fpiv, Vector3(0.13, 0.075, 0.085), "wall_blush", Vector3(0.0, 0.0, side * 24.0), 6, 8)
				_add_part(parts, "LeftFinPivot" if side > 0.0 else "RightFinPivot", fctx.commit_mesh(), fpiv)
			# Articulated scalloped skirt!
			var spiv := Vector3(0.0, 0.15, 0.0)
			var sctx := S.SculptCtx.new(cat)
			for ti in range(8):
				var a := float(ti) * TAU / 8.0
				var dir := Vector3(cos(a), 0.0, sin(a))
				S.add_tube_path(sctx, _shift_pts([dir * 0.16 + Vector3(0, 0.16, 0), dir * 0.36 + Vector3(0, 0.06, 0), dir * 0.42 + Vector3(0, 0.09, 0)], spiv), [0.095, 0.065, 0.032], "fabric_coral", 6)
			_add_part(parts, "SkirtPivot", sctx.commit_mesh(), spiv)
			return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "dumbo"}
		"sea_firefly_squid":
			S.add_tube_path(bctx, [
				Vector3(0.0, 0.66, -0.10),
				Vector3(0.0, 0.46, -0.04),
				Vector3(0.0, 0.28, 0.02),
			], [0.025, 0.145, 0.125], "fabric_navy", 10, 2)
			S.add_eye(bctx, Vector3(0.09, 0.28, 0.11), 0.046, Vector3(0.5, 0.0, 0.8), "sky_water", "outline", true)
			S.add_eye(bctx, Vector3(-0.09, 0.28, 0.11), 0.046, Vector3(-0.5, 0.0, 0.8), "sky_water", "outline", true)
			var fpiv := Vector3(0.0, 0.56, -0.08)
			var fctx := S.SculptCtx.new(cat)
			S.add_wing_plate(fctx, [
				Vector2(0.0, 0.18), Vector2(0.24, -0.02), Vector2(0.0, -0.16), Vector2(-0.24, -0.02)
			], 0.026, "sky_water", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-82.0), 0.0, 0.0)), Vector3.ZERO), 0.01)
			_add_part(parts, "FinPivot", fctx.commit_mesh(), fpiv)
			var tpiv := Vector3(0.0, 0.24, 0.02)
			var tctx := S.SculptCtx.new(cat)
			for ti in range(6):
				var a := float(ti) * TAU / 6.0
				var dir := Vector3(cos(a), 0.0, sin(a))
				var tip := dir * 0.20 + Vector3(0.0, 0.04, 0.04)
				S.add_tube_path(tctx, _shift_pts([dir * 0.07 + Vector3(0, 0.24, 0.02), dir * 0.14 + Vector3(0, 0.12, 0.04), tip], tpiv), [0.030, 0.020, 0.012], "fabric_navy", 5, 2)
				S.add_ellipsoid(tctx, tip - tpiv, Vector3.ONE * 0.032, "window_day", Vector3.ZERO, 4, 6, 1.0, "glass")
			_add_part(parts, "TentaclesPivot", tctx.commit_mesh(), tpiv)
			return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "firefly_squid"}
		"sea_vampire_squid":
			S.add_dome(bctx, Vector3(0.0, 0.28, 0.0), Vector3(0.24, 0.34, 0.24), "roof_berry_red", Vector3.ZERO, 8, 12)
			S.add_eye(bctx, Vector3(0.11, 0.36, 0.21), 0.052, Vector3(0.4, 0.1, 0.9), "sky_water", "outline", true)
			S.add_eye(bctx, Vector3(-0.11, 0.36, 0.21), 0.052, Vector3(-0.4, 0.1, 0.9), "sky_water", "outline", true)
			for side in [-1.0, 1.0]:
				var fpiv := Vector3(side * 0.18, 0.47, -0.02)
				var fctx := S.SculptCtx.new(cat)
				S.add_ellipsoid(fctx, Vector3(side * 0.24, 0.48, -0.02) - fpiv, Vector3(0.13, 0.065, 0.085), "roof_berry_red", Vector3(0.0, 0.0, side * 18.0), 5, 8)
				_add_part(parts, "LeftFinPivot" if side > 0.0 else "RightFinPivot", fctx.commit_mesh(), fpiv)
			var spiv := Vector3(0.0, 0.28, 0.0)
			var sctx := S.SculptCtx.new(cat)
			for ti in range(8):
				var a := float(ti) * TAU / 8.0
				var dir := Vector3(cos(a), 0.0, sin(a))
				S.add_tube_path(sctx, _shift_pts([
					dir * 0.16 + Vector3(0, 0.30, 0),
					dir * 0.34 + Vector3(0, 0.16, 0),
					dir * 0.44 + Vector3(0, 0.02, 0),
				], spiv), [0.085, 0.060, 0.026], "roof_berry_red" if ti % 2 == 0 else "outline", 6)
			_add_part(parts, "SkirtPivot", sctx.commit_mesh(), spiv)
			return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "dumbo"}
		_:
			# sea_octopus: Plump bulbous mantle head on HeadPivot + 8 radial tentacles split onto TentaclesA/B!
			var hpiv := Vector3(0.0, 0.22, 0.0)
			var hctx := S.SculptCtx.new(cat)
			S.add_ellipsoid(hctx, Vector3(0.0, 0.42, -0.04) - hpiv, Vector3(0.24, 0.28, 0.25), "roof_berry_red", Vector3(-12.0, 0.0, 0.0), 9, 14)
			S.add_eye(hctx, Vector3(0.11, 0.30, 0.19) - hpiv, 0.056, Vector3(0.4, 0.1, 0.9), "fabric_cream", "outline", true)
			S.add_eye(hctx, Vector3(-0.11, 0.30, 0.19) - hpiv, 0.056, Vector3(-0.4, 0.1, 0.9), "fabric_cream", "outline", true)
			_add_part(parts, "HeadPivot", hctx.commit_mesh(), hpiv)

			var tpiv := Vector3(0.0, 0.14, 0.0)
			var ta_ctx := S.SculptCtx.new(cat)
			var tb_ctx := S.SculptCtx.new(cat)
			for ti in range(8):
				var a := float(ti) * TAU / 8.0 + 0.2
				var dir := Vector3(cos(a), 0.0, sin(a))
				var perp := Vector3(-sin(a), 0.0, cos(a))
				var curl_sign := 1.0 if ti % 2 == 0 else -1.0
				var p0 := dir * 0.12 + Vector3(0.0, 0.22, 0.0)
				var p1 := dir * 0.28 + perp * (0.04 * curl_sign) + Vector3(0.0, 0.08, 0.0)
				var p2 := dir * 0.44 + perp * (0.10 * curl_sign) + Vector3(0.0, 0.04, 0.0)
				var p3 := dir * 0.48 + perp * (0.16 * curl_sign) + Vector3(0.0, 0.11, 0.0)
				var tctx := ta_ctx if (ti % 2 == 0) else tb_ctx
				S.add_tube_path(tctx, _shift_pts([p0, p1, p2, p3], tpiv), [0.068, 0.052, 0.036, 0.016], "roof_berry_red", 6, 2)
				S.add_spot_dome(tctx, p1 + Vector3(0, -0.02, 0) - tpiv, dir, 0.024, 0.014, "wall_blush")
				S.add_spot_dome(tctx, p2 + Vector3(0, 0.02, 0) - tpiv, Vector3.UP, 0.020, 0.012, "wall_blush")
			_add_part(parts, "TentaclesAPivot", ta_ctx.commit_mesh(), tpiv)
			_add_part(parts, "TentaclesBPivot", tb_ctx.commit_mesh(), tpiv)
			return {"body": null, "parts": parts, "anim_kind": "octopus"}


static func _build_crab_or_horseshoe(cat: ValleyCatalog, sea_id: String) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	var parts: Array = []
	if sea_id == "sea_horseshoe_crab":
		S.add_dome(bctx, Vector3(0.0, 0.02, 0.12), Vector3(0.42, 0.21, 0.38), "wood_dark", Vector3.ZERO, 8, 16)
		S.add_dome(bctx, Vector3(0.0, 0.02, -0.24), Vector3(0.28, 0.15, 0.24), "wood_cedar", Vector3.ZERO, 6, 12)
		S.add_tube_path(bctx, [Vector3(0.0, 0.22, 0.34), Vector3(0.0, 0.23, -0.06), Vector3(0.0, 0.16, -0.38)], [0.026, 0.032, 0.022], "wood_oak", 5)
		S.add_spot_dome(bctx, Vector3(0.20, 0.19, 0.18), Vector3(0.4, 0.8, 0.4), 0.034, 0.016, "fabric_cream")
		S.add_spot_dome(bctx, Vector3(-0.20, 0.19, 0.18), Vector3(-0.4, 0.8, 0.4), 0.034, 0.016, "fabric_cream")
		for side in [-1.0, 1.0]:
			for sz in [-0.14, -0.24, -0.34]:
				S.add_tube_path(bctx, [Vector3(side * 0.22, 0.06, sz), Vector3(side * 0.32, 0.04, sz - 0.05)], [0.018, 0.006], "wood_oak", 4)
		var tpiv := Vector3(0.0, 0.09, -0.40)
		var tctx := S.SculptCtx.new(cat)
		S.add_tube_path(tctx, _shift_pts([Vector3(0.0, 0.09, -0.40), Vector3(0.0, 0.06, -0.88)], tpiv), [0.046, 0.008], "wood_dark", 6)
		_add_part(parts, "TailPivot", tctx.commit_mesh(), tpiv)
		return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "horseshoe"}

	var is_spider := (sea_id == "sea_spider_crab")
	var is_king := (sea_id == "sea_red_king_crab")
	var is_snow := (sea_id == "sea_snow_crab")
	var is_gazami := (sea_id == "sea_gazami_crab")

	var body_r := "terracotta_pot"
	var acc_r := "wall_cream"
	if is_spider:
		body_r = "fabric_coral"; acc_r = "fabric_cream"
	elif is_king:
		body_r = "roof_berry_red"; acc_r = "fabric_coral"
	elif is_snow:
		body_r = "fabric_coral"; acc_r = "wall_blush"
	elif is_gazami:
		body_r = "roof_moss_green"; acc_r = "wall_sage"

	# Authentic LOW, WIDE, CHUNKY CRAB proportions (flat-domed heavy shell + tucked curved front claws + low sideways crab legs!)
	var body_y := 0.22 if is_spider else (0.14 if is_king else (0.13 if is_snow else 0.11))
	var bw := 0.28 if is_spider else (0.46 if is_gazami else (0.38 if is_king else (0.34 if is_snow else 0.44)))
	var bd := 0.30 if is_spider else (0.25 if is_gazami else (0.34 if is_king else (0.30 if is_snow else 0.30)))
	var bh := 0.16 if is_spider else (0.17 if is_king else (0.14 if is_snow else 0.14))

	S.add_dome(bctx, Vector3(0.0, body_y, 0.0), Vector3(bw, bh, bd), body_r, Vector3.ZERO, 8, 16)
	S.add_dome(bctx, Vector3(0.0, body_y, 0.0), Vector3(bw * 0.94, bh * 0.42, bd * 0.94), acc_r, Vector3(180.0, 0.0, 0.0), 4, 14)

	if is_gazami:
		for side in [-1.0, 1.0]:
			S.add_tube_path(bctx, [Vector3(side * 0.38, body_y + 0.04, 0.02), Vector3(side * 0.58, body_y + 0.05, 0.04)], [0.072, 0.012], body_r, 6)
		for sp_g in [Vector3(0.16, body_y + bh * 0.85, -0.04), Vector3(-0.16, body_y + bh * 0.85, -0.04), Vector3(0.0, body_y + bh * 0.95, 0.05)]:
			S.add_spot_dome(bctx, sp_g, Vector3.UP, 0.065, 0.018, acc_r)
	elif is_king:
		for sp_p in [
			Vector3(0.0, body_y + bh, 0.02), Vector3(0.16, body_y + bh * 0.82, 0.08), Vector3(-0.16, body_y + bh * 0.82, 0.08),
			Vector3(0.15, body_y + bh * 0.78, -0.11), Vector3(-0.15, body_y + bh * 0.78, -0.11), Vector3(0.0, body_y + bh * 0.82, -0.18),
		]:
			S.add_spot_dome(bctx, sp_p, Vector3.UP, 0.046, 0.040, acc_r)
	elif not is_spider and not is_snow:
		for di in range(5):
			var da := lerpf(-0.9, 0.9, float(di) / 4.0)
			S.add_spot_dome(bctx, Vector3(sin(da) * bw * 0.88, body_y + 0.05, cos(da) * bd * 0.88), Vector3(sin(da), 0.3, cos(da)), 0.036, 0.022, acc_r)

	for side in [-1.0, 1.0]:
		S.add_tube_path(bctx, [Vector3(side * 0.10, body_y + 0.08, bd * 0.86), Vector3(side * 0.11, body_y + 0.15, bd * 0.98)], [0.024, 0.020], body_r, 5)
		S.add_eye(bctx, Vector3(side * 0.11, body_y + 0.16, bd * 1.00), 0.036, Vector3(side * 0.15, 0.1, 0.95), "fabric_cream", "outline", false)

	# ARTICULATED BIG CHUNKY CURVED CRAB CLAWS on LeftClawPivot & RightClawPivot!
	for side in [-1.0, 1.0]:
		var cl_sc := 1.22 if (is_king and side > 0.0) else (1.05 if (is_king or not is_spider) else 0.88)
		var p_sh := Vector3(side * bw * 0.78, body_y + 0.02, bd * 0.52)
		var p_el := Vector3(side * (bw + 0.12), body_y + 0.04, bd + 0.10)
		var p_palm := Vector3(side * (bw * 0.56), body_y + 0.07, bd + 0.24)
		var cctx := S.SculptCtx.new(cat)
		S.add_tube_path(cctx, _shift_pts([p_sh, p_el, p_palm], p_sh), [0.056 * cl_sc, 0.058 * cl_sc, 0.072 * cl_sc], body_r, 7)
		S.add_ellipsoid(cctx, p_palm - p_sh, Vector3(0.092 * cl_sc, 0.068 * cl_sc, 0.080 * cl_sc), body_r, Vector3(0.0, side * -32.0, 0.0), 6, 10)
		S.add_tube_path(cctx, _shift_pts([p_palm + Vector3(-side * 0.04, 0.025, 0.04), p_palm + Vector3(-side * 0.16 * cl_sc, 0.035, 0.08 * cl_sc)], p_sh), [0.046 * cl_sc, 0.016], acc_r, 6)
		S.add_tube_path(cctx, _shift_pts([p_palm + Vector3(-side * 0.04, -0.025, 0.04), p_palm + Vector3(-side * 0.15 * cl_sc, -0.020, 0.07 * cl_sc)], p_sh), [0.038 * cl_sc, 0.014], acc_r, 6)
		_add_part(parts, "LeftClawPivot" if side > 0.0 else "RightClawPivot", cctx.commit_mesh(), p_sh)

	# ARTICULATED ALTERNATING LOW CRAB WALKING LEGS on LegsAPivot & LegsBPivot!
	var leg_cnt := 3 if is_king else 4
	var span_x := 0.74 if is_spider else (0.62 if is_snow else (0.58 if is_king else (0.60 if is_gazami else 0.58)))
	var knee_y := (body_y + 0.05) if is_spider else (body_y + 0.03 if (is_king or is_snow) else body_y + 0.01)
	var leg_r0 := 0.056 if is_king else (0.030 if is_spider else (0.036 if is_snow else 0.044))
	var lpiv := Vector3(0.0, body_y, 0.0)
	var la_ctx := S.SculptCtx.new(cat)
	var lb_ctx := S.SculptCtx.new(cat)
	for side in [-1.0, 1.0]:
		for li in range(leg_cnt):
			var u := float(li) / float(maxi(1, leg_cnt - 1))
			var z0 := lerpf(bd * 0.30, -bd * 0.62, u)
			var z_tip := lerpf(bd * 0.38, -bd * 0.88, u)
			var k_x := bw + (span_x - bw) * 0.58
			var p0 := Vector3(side * bw * 0.84, body_y - 0.01, z0)
			var p1 := Vector3(side * k_x, knee_y, lerpf(z0, z_tip, 0.52))
			var p2 := Vector3(side * span_x, 0.015, z_tip)
			var use_a: bool = ((li % 2 == 0) == (float(side) > 0.0))
			var lctx := la_ctx if use_a else lb_ctx
			if is_gazami and li == leg_cnt - 1:
				S.add_tube_path(lctx, _shift_pts([p0, p1], lpiv), [0.040, 0.034], body_r, 6)
				S.add_ellipsoid(lctx, p1.lerp(p2, 0.68) + Vector3(0, 0.02, 0) - lpiv, Vector3(0.14, 0.024, 0.080), acc_r, Vector3(0, side * -32.0, side * -8.0), 5, 10)
			elif is_spider:
				S.add_tube_path(lctx, _shift_pts([p0, p1, p2], lpiv), [leg_r0, leg_r0 * 0.88, 0.016], body_r, 6, 2, true, true, Vector2.ONE, "palette", acc_r, 1)
			else:
				S.add_tube_path(lctx, _shift_pts([p0, p1, p2], lpiv), [leg_r0, leg_r0 * 0.86, 0.018], body_r, 6, 2)
	_add_part(parts, "LegsAPivot", la_ctx.commit_mesh(), lpiv)
	_add_part(parts, "LegsBPivot", lb_ctx.commit_mesh(), lpiv)
	return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "crab"}


static func _build_shrimp_or_isopod(cat: ValleyCatalog, sea_id: String) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	var parts: Array = []
	if sea_id == "sea_giant_isopod":
		var iso_lpiv := Vector3(0.0, 0.08, 0.0)
		var iso_la := S.SculptCtx.new(cat)
		var iso_lb := S.SculptCtx.new(cat)
		for pi in range(7):
			var u := float(pi) / 6.0
			var pz := lerpf(-0.42, 0.36, u)
			var width := sin(lerpf(0.32, PI - 0.25, u)) * 0.30
			var height := sin(lerpf(0.32, PI - 0.25, u)) * 0.24
			S.add_dome(bctx, Vector3(0.0, 0.06, pz), Vector3(width, height, 0.092), "wall_lavender" if pi % 2 == 0 else "stone_warm", Vector3.ZERO, 6, 12)
			for side in [-1.0, 1.0]:
				var use_a: bool = ((pi % 2 == 0) == (float(side) > 0.0))
				var lctx := iso_la if use_a else iso_lb
				S.add_tube_path(lctx, _shift_pts([Vector3(side * width * 0.86, 0.08, pz), Vector3(side * width * 0.98, 0.01, pz + 0.02)], iso_lpiv), [0.022, 0.012], "wood_drift", 4)
		S.add_dome(bctx, Vector3(0.0, 0.05, -0.48), Vector3(0.24, 0.10, 0.14), "stone_warm", Vector3.ZERO, 5, 10)
		S.add_ellipsoid(bctx, Vector3(0.11, 0.15, 0.39), Vector3(0.058, 0.042, 0.048), "outline", Vector3(0, 22.0, 0), 5, 8)
		S.add_ellipsoid(bctx, Vector3(-0.11, 0.15, 0.39), Vector3(0.058, 0.042, 0.048), "outline", Vector3(0, -22.0, 0), 5, 8)
		for side in [-1.0, 1.0]:
			var apiv := Vector3(side * 0.09, 0.11, 0.42)
			var actx := S.SculptCtx.new(cat)
			S.add_tube_path(actx, _shift_pts([Vector3(side * 0.09, 0.11, 0.42), Vector3(side * 0.24, 0.12, 0.56), Vector3(side * 0.34, 0.08, 0.42)], apiv), [0.020, 0.014, 0.008], "wood_drift", 5, 2)
			_add_part(parts, "LeftAntPivot" if side > 0.0 else "RightAntPivot", actx.commit_mesh(), apiv)
		_add_part(parts, "LegsAPivot", iso_la.commit_mesh(), iso_lpiv)
		_add_part(parts, "LegsBPivot", iso_lb.commit_mesh(), iso_lpiv)
		return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "isopod"}

	var is_lobster := (sea_id == "sea_spiny_lobster")
	var is_mantis := (sea_id == "sea_mantis_shrimp")
	var is_tiger := (sea_id == "sea_tiger_prawn")

	var main_r := "fabric_coral"
	var band_r := "wall_blush"
	var whip_r := "fabric_cream"
	if is_lobster:
		main_r = "roof_berry_red"; band_r = "brass_gold"; whip_r = "brass_gold"
	elif is_mantis:
		main_r = "fabric_teal"; band_r = "fabric_coral"; whip_r = "fabric_coral"
	elif is_tiger:
		main_r = "terracotta_pot"; band_r = "outline"; whip_r = "wood_oak"

	S.add_tube_path(bctx, [
		Vector3(0.0, 0.12, -0.44),
		Vector3(0.0, 0.22, -0.22),
		Vector3(0.0, 0.26, 0.04),
		Vector3(0.0, 0.24, 0.28),
		Vector3(0.0, 0.23, 0.44),
	], [0.068, 0.125, 0.145 if is_lobster else 0.130, 0.135 if is_lobster else 0.115, 0.045], main_r, 10, 2, true, true, Vector2(1.08, 0.92), "palette", band_r, 1)
	S.add_eye(bctx, Vector3(0.085, 0.29, 0.39), 0.036, Vector3(0.4, 0.2, 0.9), "fabric_cream", "outline", false)
	S.add_eye(bctx, Vector3(-0.085, 0.29, 0.39), 0.036, Vector3(-0.4, 0.2, 0.9), "fabric_cream", "outline", false)

	# Articulated fanned tail flukes!
	var tpiv := Vector3(0.0, 0.11, -0.44)
	var tctx := S.SculptCtx.new(cat)
	S.add_wing_plate(tctx, [
		Vector2(-0.06, 0.0), Vector2(0.06, 0.0), Vector2(0.24, -0.18), Vector2(0.0, -0.24), Vector2(-0.24, -0.18)
	], 0.026, band_r if is_mantis or is_lobster else main_r, Transform3D(Basis.from_euler(Vector3(deg_to_rad(18.0), 0.0, 0.0)), Vector3.ZERO), 0.01)
	_add_part(parts, "TailPivot", tctx.commit_mesh(), tpiv)

	# Articulated alternating walking legs / swimmerets!
	var lpiv := Vector3(0.0, 0.16, 0.06)
	var la_ctx := S.SculptCtx.new(cat)
	var lb_ctx := S.SculptCtx.new(cat)
	for side in [-1.0, 1.0]:
		for li in range(4):
			var lz := lerpf(-0.10, 0.24, float(li) / 3.0)
			var use_a: bool = ((li % 2 == 0) == (float(side) > 0.0))
			var lctx := la_ctx if use_a else lb_ctx
			S.add_tube_path(lctx, _shift_pts([
				Vector3(side * 0.09, 0.18, lz),
				Vector3(side * (0.24 if is_lobster else 0.18), 0.14, lz + 0.04),
				Vector3(side * (0.30 if is_lobster else 0.20), 0.015, lz + 0.06),
			], lpiv), [0.026 if is_lobster else 0.018, 0.020 if is_lobster else 0.014, 0.012], main_r, 5)
	_add_part(parts, "LegsAPivot", la_ctx.commit_mesh(), lpiv)
	_add_part(parts, "LegsBPivot", lb_ctx.commit_mesh(), lpiv)

	# Articulated species headgear: Lobster whips / Mantis smasher clubs / Shrimp whiskers!
	for side in [-1.0, 1.0]:
		var actx := S.SculptCtx.new(cat)
		var apiv: Vector3
		if is_lobster:
			apiv = Vector3(side * 0.06, 0.29, 0.38)
			S.add_tube_path(actx, _shift_pts([
				Vector3(side * 0.06, 0.29, 0.38),
				Vector3(side * 0.24, 0.48, 0.48),
				Vector3(side * 0.42, 0.54, 0.08),
				Vector3(side * 0.44, 0.42, -0.44),
			], apiv), [0.032, 0.024, 0.018, 0.010], whip_r, 6, 3)
		elif is_mantis:
			apiv = Vector3(side * 0.08, 0.18, 0.30)
			S.add_tube_path(actx, _shift_pts([
				Vector3(side * 0.08, 0.18, 0.30),
				Vector3(side * 0.14, 0.10, 0.46),
				Vector3(side * 0.10, 0.20, 0.52),
			], apiv), [0.038, 0.044, 0.032], "fabric_coral", 6)
			S.add_tube_path(bctx, [Vector3(side * 0.05, 0.28, 0.40), Vector3(side * 0.16, 0.34, 0.54)], [0.016, 0.008], "fabric_ochre", 4)
		else:
			apiv = Vector3(side * 0.04, 0.25, 0.42)
			S.add_tube_path(actx, _shift_pts([
				Vector3(side * 0.04, 0.25, 0.42),
				Vector3(side * 0.18, 0.36, 0.58),
				Vector3(side * 0.30, 0.32, 0.30),
			], apiv), [0.015, 0.010, 0.006], whip_r, 5, 2)
		_add_part(parts, "LeftAntPivot" if side > 0.0 else "RightAntPivot", actx.commit_mesh(), apiv)

	return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "mantis_shrimp" if is_mantis else "shrimp"}


static func _build_jellyfish_or_eel(cat: ValleyCatalog, sea_id: String) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	var parts: Array = []
	if sea_id == "sea_spotted_garden_eel":
		# Anchored golden sandy burrow mound on Body; slender S-curved eel emerging on NeckPivot!
		S.add_dome(bctx, Vector3(0.0, 0.0, 0.0), Vector3(0.28, 0.10, 0.28), "roof_honey_thatch", Vector3.ZERO, 6, 12)
		var npiv := Vector3(0.0, 0.06, 0.0)
		var nctx := S.SculptCtx.new(cat)
		S.add_tube_path(nctx, _shift_pts([
			Vector3(0.0, 0.06, 0.0),
			Vector3(0.0, 0.26, -0.02),
			Vector3(0.0, 0.48, 0.02),
			Vector3(0.0, 0.64, 0.12),
			Vector3(0.0, 0.62, 0.24),
		], npiv), [0.072, 0.068, 0.064, 0.066, 0.050], "fabric_cream", 10, 3)
		for dp in [
			Vector3(0.062, 0.18, 0.02), Vector3(-0.058, 0.28, 0.02), Vector3(0.058, 0.38, 0.04),
			Vector3(-0.055, 0.48, 0.05), Vector3(0.054, 0.56, 0.09), Vector3(0.0, 0.42, -0.06),
		]:
			var dv: Vector3 = dp as Vector3
			S.add_spot_dome(nctx, dv - npiv, Vector3(dv.x, 0.0, dv.z).normalized(), 0.026, 0.014, "outline")
		S.add_eye(nctx, Vector3(0.050, 0.65, 0.22) - npiv, 0.032, Vector3(0.5, 0.1, 0.8), "fabric_cream", "outline", true)
		S.add_eye(nctx, Vector3(-0.050, 0.65, 0.22) - npiv, 0.032, Vector3(-0.5, 0.1, 0.8), "fabric_cream", "outline", true)
		_add_part(parts, "NeckPivot", nctx.commit_mesh(), npiv)
		return {"body": bctx.commit_mesh(), "parts": parts, "anim_kind": "garden_eel"}

	# sea_moon_jellyfish: Luminous pulsing saucer BellPivot + trailing TentaclesPivot!
	var bpiv := Vector3(0.0, 0.42, 0.0)
	var bell_ctx := S.SculptCtx.new(cat)
	S.add_dome(bell_ctx, Vector3.ZERO, Vector3(0.38, 0.24, 0.38), "sky_water", Vector3.ZERO, 8, 16)
	# The translucent rim and its trails must each retain at least one stable
	# native pixel after the 0.54 species scale is applied.
	S.add_dome(bell_ctx, Vector3(0.0, 0.02, 0.0), Vector3(0.39, 0.075, 0.39), "window_day", Vector3.ZERO, 3, 14, false, "glass")
	for ci in range(4):
		var a := float(ci) * TAU / 4.0 + PI * 0.25
		S.add_spot_dome(bell_ctx, Vector3(cos(a) * 0.14, 0.222, sin(a) * 0.14), Vector3(cos(a) * 0.35, 1.0, sin(a) * 0.35), 0.084, 0.036, "fabric_coral")
	_add_part(parts, "BellPivot", bell_ctx.commit_mesh(), bpiv)

	var tpiv := Vector3(0.0, 0.40, 0.0)
	var tctx := S.SculptCtx.new(cat)
	for ti in range(4):
		var a := float(ti) * TAU / 4.0 + 0.35
		var dir := Vector3(cos(a), 0.0, sin(a))
		S.add_tube_path(tctx, _shift_pts([
			dir * 0.09 + Vector3(0, 0.42, 0),
			dir * 0.14 + Vector3(0, 0.26, 0),
			dir * 0.07 + Vector3(0, 0.12, 0),
			dir * 0.12 + Vector3(0, 0.02, 0),
		], tpiv), [0.050, 0.040, 0.030, 0.018], "wall_lavender", 6, 2)
	for fi in range(8):
		var a := float(fi) * TAU / 8.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		S.add_tube_path(tctx, _shift_pts([dir * 0.32 + Vector3(0, 0.42, 0), dir * 0.34 + Vector3(0, 0.18, 0)], tpiv), [0.018, 0.010], "wall_sky", 4)
	_add_part(parts, "TentaclesPivot", tctx.commit_mesh(), tpiv)
	return {"body": null, "parts": parts, "anim_kind": "jellyfish"}


static func _get_or_build_spec(sea_id: String, sdef: Dictionary, catalog: ValleyCatalog) -> Dictionary:
	var cat := S.resolve_catalog(catalog)
	var sid := sea_id.strip_edges().to_lower()
	var ckey := "%s|%d" % [sid, 1 if cat != null else 0]
	if _mesh_cache.has(ckey):
		return _mesh_cache[ckey] as Dictionary

	var kind := String(sdef.get("mesh_kind", ""))
	var built: Dictionary

	if sid == "sea_wakame_kelp":
		built = _build_wakame_kelp(cat)
	elif sid == "sea_grapes":
		built = _build_sea_grapes(cat)
	elif sid == "sea_anemone":
		built = _build_sea_anemone(cat)
	elif sid == "sea_starfish":
		built = _build_starfish(cat)
	elif sid == "sea_sea_urchin":
		built = _build_urchin(cat, false)
	elif sid == "sea_slate_pencil_urchin":
		built = _build_urchin(cat, true)
	elif sid == "sea_sand_dollar_live":
		built = _build_sand_dollar(cat)
	elif sid in ["sea_mussel", "sea_pearl_oyster", "sea_scallop", "sea_venus_clam", "sea_gigantic_clam"] or kind == "bivalve_fan":
		built = _build_bivalve(cat, sid)
	elif sid in ["sea_whelk", "sea_abalone", "sea_chambered_nautilus"] or kind == "nautilus_spiral":
		built = _build_spiral(cat, sid)
	elif sid in ["sea_octopus", "sea_umbrella_octopus", "sea_firefly_squid", "sea_vampire_squid"] or kind == "cephalopod":
		built = _build_cephalopod(cat, sid)
	elif sid in ["sea_gazami_crab", "sea_dungeness_crab", "sea_snow_crab", "sea_red_king_crab", "sea_spider_crab", "sea_horseshoe_crab"] or kind == "crustacean_crab":
		built = _build_crab_or_horseshoe(cat, sid)
	elif sid in ["sea_sweet_shrimp", "sea_tiger_prawn", "sea_spiny_lobster", "sea_mantis_shrimp", "sea_giant_isopod"] or kind == "shrimp_isopod":
		built = _build_shrimp_or_isopod(cat, sid)
	else:
		built = _build_jellyfish_or_eel(cat, sid)

	built["scale"] = _world_scale_for(sid)
	if sid == "sea_firefly_squid":
		built["glow_color"] = Color("#7EE8F8")
		built["glow_pos"] = Vector3(0.0, 0.14, 0.04)
	if _mesh_cache.size() >= MAX_MESH_CACHE:
		_mesh_cache.erase(_mesh_cache.keys()[0])
	_mesh_cache[ckey] = built
	return built


static func build_sea_node(sea_id: String, sdef: Dictionary = {}, catalog: ValleyCatalog = null, cast_shadow: bool = true, include_light: bool = true) -> Node3D:
	## Instantiates a sculpted articulated 3D procedural sea creature bound to ValleyCatalog toon_palette.gdshader!
	var cat := S.resolve_catalog(catalog)
	var spec := _get_or_build_spec(sea_id, sdef, cat)
	var root := Node3D.new()
	root.name = "SeaCritter3D_%s" % sea_id
	var rig := Node3D.new()
	rig.name = "RigScale"
	var sc := float(spec.get("scale", 0.52))
	rig.scale = Vector3.ONE * sc
	root.add_child(rig)

	var body_mesh := spec.get("body", null) as ArrayMesh
	if body_mesh != null and body_mesh.get_surface_count() > 0:
		rig.add_child(S.bind_mesh_instance(body_mesh, cat, "SeaBodyMesh", "warm", cast_shadow))

	var pivots_map: Dictionary = {}
	for p_v in (spec.get("parts", []) as Array):
		var pd := p_v as Dictionary
		var pname := String(pd.get("name", "PartPivot"))
		var piv := Node3D.new()
		piv.name = pname
		var base_pos := pd.get("pos", Vector3.ZERO) as Vector3
		var base_rot_d := pd.get("rot_deg", Vector3.ZERO) as Vector3
		piv.position = base_pos
		piv.rotation_degrees = base_rot_d
		piv.set_meta("base_pos", base_pos)
		piv.add_child(S.bind_mesh_instance(pd["mesh"] as ArrayMesh, cat, pname + "_Mesh", "warm", cast_shadow))
		rig.add_child(piv)
		pivots_map[pname] = piv

	if spec.has("glow_color") and include_light and RenderingServer.get_current_rendering_method() != "gl_compatibility":
		var ol := OmniLight3D.new()
		ol.name = "BioGlowLight"
		ol.light_color = spec["glow_color"] as Color
		ol.light_energy = 0.52
		ol.omni_range = 2.0
		ol.position = (spec["glow_pos"] as Vector3) * sc
		root.add_child(ol)
		root.set_meta("glow_light", ol)

	root.set_meta("critter_3d", true)
	root.set_meta("sea_3d", true)
	root.set_meta("critter_id", sea_id)
	root.set_meta("sea_anim_kind", String(spec.get("anim_kind", "benthic")))
	root.set_meta("rig_scale", rig)
	root.set_meta("base_scale", sc)
	root.set_meta("sea_pivots", pivots_map)
	S.enable_pixel_clean_rendering(root)
	return root


static func _piv(pivs: Dictionary, key: String) -> Node3D:
	var n := pivs.get(key, null) as Node3D
	return n if (n != null and is_instance_valid(n)) else null


static func animate_sea_3d(node: Node3D, t: float, phase: float = 0.0) -> void:
	## Real-time 3D procedural animation for all 32 sea creatures:
	## crab claw waving & scuttling, bivalve breathing open/close, jellyfish bell pulsing,
	## octopus/dumbo/squid swimming & ear-flapping, shrimp antennae/tail, garden eel swaying,
	## anemone bloom, kelp current, urchin spine quiver, and benthic tide breathing!
	if node == null or not is_instance_valid(node):
		return
	S.sync_pixel_clean_rendering(node)
	var rig := node.get_meta("rig_scale", null) as Node3D if node.has_meta("rig_scale") else null
	if rig == null or not is_instance_valid(rig):
		return
	var kind := String(node.get_meta("sea_anim_kind", "benthic"))
	var pivs := node.get_meta("sea_pivots", {}) as Dictionary if node.has_meta("sea_pivots") else {}
	var base_sc := float(node.get_meta("base_scale", 0.52))
	var u := t + phase

	match kind:
		"crab":
			# Playful alternating crab claw waving + cozy sideways scuttle leg shift!
			var cl_l := _piv(pivs, "LeftClawPivot")
			var cl_r := _piv(pivs, "RightClawPivot")
			var la := _piv(pivs, "LegsAPivot")
			var lb := _piv(pivs, "LegsBPivot")
			var w_l := sin(u * 3.6)
			var w_r := sin(u * 3.6 + 1.4)
			if cl_l != null:
				cl_l.rotation = Vector3(-0.16 - maxf(0.0, w_l) * 0.34, -0.06 + sin(u * 7.2) * 0.14, maxf(0.0, w_l) * 0.16)
			if cl_r != null:
				cl_r.rotation = Vector3(-0.16 - maxf(0.0, w_r) * 0.34, 0.06 - sin(u * 7.2 + 1.2) * 0.14, -maxf(0.0, w_r) * 0.16)
			var step_s := sin(u * 6.4)
			if la != null:
				var bp_a := la.get_meta("base_pos", Vector3.ZERO) as Vector3
				la.rotation = Vector3(step_s * 0.08, 0.0, step_s * 0.07)
				la.position.y = bp_a.y + maxf(0.0, step_s) * 0.025
			if lb != null:
				var bp_b := lb.get_meta("base_pos", Vector3.ZERO) as Vector3
				lb.rotation = Vector3(-step_s * 0.08, 0.0, -step_s * 0.07)
				lb.position.y = bp_b.y + maxf(0.0, -step_s) * 0.025
			rig.rotation.z = sin(u * 3.2) * 0.045
			rig.position.y = absf(sin(u * 3.2)) * 0.015 * base_sc

		"bivalve":
			# Rhythmic shell valve breathing (opens gracefully to reveal pearl / turquoise mantle, then gently closes!)
			var tv := _piv(pivs, "TopValvePivot")
			var breath := 0.5 + 0.5 * sin(u * 1.9)
			var cid := String(node.get_meta("critter_id", ""))
			if tv != null:
				if cid == "sea_scallop":
					# Playful periodic scallop clap!
					var clap := pow(maxf(0.0, sin(u * 2.6)), 3.0)
					tv.rotation.x = -0.10 - clap * 0.42
					rig.position.y = clap * 0.04 * base_sc
				elif cid in ["sea_pearl_oyster", "sea_gigantic_clam"]:
					# Already open at rest -> breathes smoothly wider & narrower!
					tv.rotation.x = lerpf(0.24, -0.16, breath)
				else:
					# Venus clam / mussel gently cracks open & shuts!
					tv.rotation.x = -breath * 0.24
			rig.rotation.z = sin(u * 1.3) * 0.025

		"jellyfish":
			# Volume-preserving translucent saucer bell pulsation + buoyant float + trailing oral arms!
			var bell := _piv(pivs, "BellPivot")
			var tent := _piv(pivs, "TentaclesPivot")
			var pulse := sin(u * 2.6)
			var float_y := (0.04 + sin(u * 2.6 - 0.85) * 0.065) * base_sc
			rig.position.y = float_y
			rig.rotation.z = sin(u * 1.1) * 0.07
			if bell != null:
				var rad_s := 1.0 + pulse * 0.13
				var h_s := 1.0 - pulse * 0.12
				bell.scale = Vector3(rad_s, h_s, rad_s)
			if tent != null:
				tent.rotation = Vector3(sin(u * 2.6 - 1.0) * 0.14, sin(u * 1.3) * 0.18, cos(u * 2.1) * 0.12)
				tent.scale = Vector3(1.0 - pulse * 0.06, 1.0 + pulse * 0.09, 1.0 - pulse * 0.06)

		"octopus":
			# Expressive breathing mantle head + counter-undulating curled tentacles!
			var hp := _piv(pivs, "HeadPivot")
			var ta := _piv(pivs, "TentaclesAPivot")
			var tb := _piv(pivs, "TentaclesBPivot")
			var br := sin(u * 2.8)
			if hp != null:
				hp.scale = Vector3(1.0 + br * 0.06, 1.0 - br * 0.05, 1.0 + br * 0.06)
				hp.rotation = Vector3(sin(u * 1.7) * 0.10, sin(u * 1.1) * 0.18, cos(u * 1.5) * 0.08)
			if ta != null:
				ta.rotation = Vector3(sin(u * 3.4) * 0.08, sin(u * 2.2) * 0.12, cos(u * 3.4) * 0.07)
			if tb != null:
				tb.rotation = Vector3(-sin(u * 3.4) * 0.08, -sin(u * 2.2) * 0.12, -cos(u * 3.4) * 0.07)

		"dumbo":
			# Adorable flapping dumbo/vampire ear-fins + billowing cloak skirt + gentle hover!
			var fl := _piv(pivs, "LeftFinPivot")
			var fr := _piv(pivs, "RightFinPivot")
			var sk := _piv(pivs, "SkirtPivot")
			var flap := sin(u * 5.2) * 0.44
			if fl != null: fl.rotation.z = flap
			if fr != null: fr.rotation.z = -flap
			if sk != null:
				var sb := sin(u * 2.6 - 0.6)
				sk.scale = Vector3(1.0 + sb * 0.08, 1.0 - sb * 0.05, 1.0 + sb * 0.08)
				sk.rotation.y = sin(u * 1.4) * 0.10
			rig.position.y = (0.03 + sin(u * 2.6 - 0.8) * 0.035) * base_sc
			rig.rotation.x = sin(u * 2.6) * 0.07

		"firefly_squid":
			# Hovering bioluminescent squid with fluttering diamond fins, trailing tentacles & pulsing glow!
			var fp := _piv(pivs, "FinPivot")
			var tp := _piv(pivs, "TentaclesPivot")
			rig.position.y = (0.04 + sin(u * 3.0) * 0.045) * base_sc
			rig.rotation = Vector3(sin(u * 2.2) * 0.10, sin(u * 1.1) * 0.14, cos(u * 2.0) * 0.06)
			if fp != null:
				fp.rotation.x = sin(u * 7.5) * 0.22
			if tp != null:
				tp.rotation = Vector3(sin(u * 3.0 - 1.1) * 0.16, 0.0, cos(u * 3.0 - 0.8) * 0.14)
			var gl := node.get_meta("glow_light", null) as OmniLight3D if node.has_meta("glow_light") else null
			if gl != null and is_instance_valid(gl) and gl.visible:
				gl.light_energy = 0.55 + 0.75 * (0.5 + 0.5 * sin(u * 3.4))

		"nautilus":
			# Buoyant bobbing planispiral shell + probing coral tentacles!
			var tp := _piv(pivs, "TentaclesPivot")
			rig.position.y = (0.02 + sin(u * 2.0) * 0.028) * base_sc
			rig.rotation.x = sin(u * 2.0 - 0.6) * 0.10
			if tp != null:
				tp.rotation = Vector3(sin(u * 4.2) * 0.18, sin(u * 3.1) * 0.16, 0.0)

		"shrimp", "mantis_shrimp":
			# Sweeping golden/translucent whiskers (or snappy mantis clubs!), fanning tail & fluttering swimmerets!
			var tail := _piv(pivs, "TailPivot")
			var al := _piv(pivs, "LeftAntPivot")
			var ar := _piv(pivs, "RightAntPivot")
			var la := _piv(pivs, "LegsAPivot")
			var lb := _piv(pivs, "LegsBPivot")
			if tail != null:
				tail.rotation.x = sin(u * 4.4) * 0.22
			if kind == "mantis_shrimp":
				# Periodic snappy mantis-shrimp punch twitch!
				var snap := pow(maxf(0.0, sin(u * 3.1)), 5.0)
				if al != null: al.rotation.x = -snap * 0.55 + sin(u * 6.0) * 0.06
				if ar != null: ar.rotation.x = -snap * 0.55 - sin(u * 6.0) * 0.06
			else:
				if al != null: al.rotation = Vector3(sin(u * 3.2) * 0.18, sin(u * 2.4) * 0.16, sin(u * 2.8) * 0.10)
				if ar != null: ar.rotation = Vector3(sin(u * 3.2 + 0.9) * 0.18, -sin(u * 2.4 + 0.7) * 0.16, -sin(u * 2.8) * 0.10)
			var sw := sin(u * 10.5)
			if la != null: la.rotation.x = sw * 0.16
			if lb != null: lb.rotation.x = -sw * 0.16
			rig.position.y = (0.01 + absf(sin(u * 2.2)) * 0.015) * base_sc

		"isopod":
			var la := _piv(pivs, "LegsAPivot")
			var lb := _piv(pivs, "LegsBPivot")
			var al := _piv(pivs, "LeftAntPivot")
			var ar := _piv(pivs, "RightAntPivot")
			var shuf := sin(u * 6.8)
			if la != null: la.rotation.x = shuf * 0.18
			if lb != null: lb.rotation.x = -shuf * 0.18
			if al != null: al.rotation.y = sin(u * 3.0) * 0.24
			if ar != null: ar.rotation.y = -sin(u * 3.0 + 0.8) * 0.24
			rig.rotation.z = sin(u * 3.4) * 0.05

		"horseshoe":
			var tail := _piv(pivs, "TailPivot")
			if tail != null:
				tail.rotation = Vector3(sin(u * 2.2) * 0.10, sin(u * 2.8) * 0.20, 0.0)
			rig.rotation.z = sin(u * 2.0) * 0.045

		"garden_eel":
			# Iconic graceful swaying spotted garden eel + periodic shy peek-a-boo dip into sand!
			var np := _piv(pivs, "NeckPivot")
			if np != null:
				var bp := np.get_meta("base_pos", Vector3(0.0, 0.06, 0.0)) as Vector3
				np.rotation = Vector3(sin(u * 1.9) * 0.14, sin(u * 1.15) * 0.34, cos(u * 1.6) * 0.16)
				# Periodic shy dip into burrow then curious pop back up!
				var dip := pow(maxf(0.0, sin(u * 0.75 - 1.2)), 6.0)
				np.position.y = bp.y - dip * 0.22

		"anemone":
			var oc := _piv(pivs, "OuterCrownPivot")
			var ic := _piv(pivs, "InnerCrownPivot")
			var br := sin(u * 2.2)
			if oc != null:
				oc.rotation = Vector3(sin(u * 1.8) * 0.10, sin(u * 0.9) * 0.12, cos(u * 1.6) * 0.10)
				oc.scale = Vector3(1.0 + br * 0.08, 1.0 - br * 0.05, 1.0 + br * 0.08)
			if ic != null:
				ic.rotation = Vector3(sin(u * 2.3 + 0.8) * 0.14, -sin(u * 1.1) * 0.14, cos(u * 2.1 + 0.6) * 0.14)
				ic.scale = Vector3(1.0 - br * 0.05, 1.0 + br * 0.09, 1.0 - br * 0.05)

		"kelp":
			var fp := _piv(pivs, "FrondPivot")
			if fp != null:
				fp.rotation = Vector3(sin(u * 1.7) * 0.14, sin(u * 0.8) * 0.12, cos(u * 1.45) * 0.18)

		"urchin":
			var sa := _piv(pivs, "SpinesAPivot")
			var sb := _piv(pivs, "SpinesBPivot")
			if sa != null: sa.rotation = Vector3(sin(u * 2.4) * 0.06, sin(u * 1.2) * 0.08, cos(u * 2.1) * 0.06)
			if sb != null: sb.rotation = Vector3(-sin(u * 2.4 + 0.6) * 0.06, -sin(u * 1.2) * 0.08, -cos(u * 2.1 + 0.6) * 0.06)
			rig.scale = Vector3.ONE * base_sc * (1.0 + sin(u * 2.2) * 0.03)

		_:
			# benthic (starfish, sand dollar, whelk, abalone): gentle cozy tide breathe & micro-rock!
			var br := sin(u * 1.8)
			rig.scale = Vector3(base_sc * (1.0 + br * 0.035), base_sc * (1.0 - br * 0.025), base_sc * (1.0 + br * 0.035))
			rig.rotation.z = sin(u * 1.2) * 0.04
