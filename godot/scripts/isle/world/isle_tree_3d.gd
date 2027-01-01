extends RefCounted
class_name IsleTree3D
## MaiValley Unified 3D Procedural Organic Tree Sculptor (Biome-Distinct Silhouettes + Integrated Root Buttresses).
## Built on IsleCritter3DSculpt.SculptCtx + IslePlant3D botanical primitives & ValleyCatalog 39x5 palette ramps
## (zero BoxMesh, zero pure black, smooth spherical-normal layered cloud crowns, gracefully curved trunks &
## buttress root flares sinking cleanly below y=0, snow-crowned winter boughs, autumn crimson maples & gold
## birches, and distinct Lake District alpine-woodland vs Ocean Island sun-swept coastal silhouettes!).

const Sculpt = preload("res://scripts/isle/world/isle_critter_3d_sculpt.gd")
const Plant3D = preload("res://scripts/isle/world/isle_plant_3d.gd")

static var _mesh_cache: Dictionary = {}
const MAX_MESH_CACHE: int = 256


static func clear_cache() -> void:
	_mesh_cache.clear()


static func resolve_archetype(
	kind: String,
	subtype: String,
	is_lake: bool,
	near_water: bool,
	seed_h: int
) -> String:
	## Deterministically selects an authentic biome-specific tree silhouette from placement kind & context.
	if kind == "palm_tree":
		return "island_palm"
	if kind == "money_tree":
		return "lake_maple" if is_lake else "island_oak"
	var is_f: bool = (kind == "fruit_tree") or (subtype == "fruit")
	var is_c: bool = (kind == "cedar_tree") or (subtype == "cedar")
	if is_f:
		return "lake_orchard" if is_lake else "island_orchard"
	var h: int = absi(seed_h)
	var pick: int = (h >> 3) % 12
	if is_c:
		if is_lake:
			# Lake District conifers: 50% Alpine Tiered Spruce, 25% Tall Lakeside Scots Pine, 25% Mountain Spire Fir
			if pick < 6:
				return "lake_spruce"
			elif pick < 9:
				return "lake_scots_pine"
			return "lake_fir"
		else:
			# Ocean Island conifers: 58% Coastal Crooked Black Pine (Kuro-matsu), 42% Warm Broad Island Cedar
			return "island_black_pine" if pick < 7 else "island_cedar"
	else:
		if is_lake:
			# Lake District hardwoods: waterside hardwoods strongly favor Weeping Willow!
			if near_water and (pick % 3 != 0):
				return "lake_willow"
			if pick < 4:
				return "lake_birch"
			elif pick < 9:
				return "lake_maple"
			return "lake_willow"
		else:
			# Ocean Island hardwoods: Broad Umbrella Oak, Wind-Swept Coastal Banyan, Sunny Double-Tier Linden
			if pick < 5:
				return "island_oak"
			elif pick < 9:
				return "island_banyan"
			return "island_linden"


static func get_ground_shader_style(archetype: String) -> int:
	## Maps archetype to meadow_grass.gdshader tree_bases style code:
	## 0=oak/maple/broadleaf, 1=pine/spruce/fir/cedar, 2=birch, 3=orchard fruit, 4=stump, 5=palm
	match archetype:
		"lake_spruce", "lake_scots_pine", "lake_fir", "island_black_pine", "island_cedar":
			return 1
		"lake_birch":
			return 2
		"lake_orchard", "island_orchard":
			return 3
		"island_palm":
			return 5
		_:
			return 0


static func get_embrace_species(archetype: String) -> String:
	match archetype:
		"lake_spruce", "lake_scots_pine", "lake_fir", "island_black_pine", "island_cedar":
			return "pine"
		"lake_birch":
			return "birch"
		"lake_orchard", "island_orchard":
			return "apple"
		"island_palm":
			return "palm"
		_:
			return "oak"


static func get_fruit_offsets(archetype: String, variant_idx: int = 0) -> Array[Vector3]:
	## Calibrated 3D fruit / coconut / money-bag hang sockets in tree-local world meters (scale=1.0).
	var flip: float = -1.0 if ((absi(variant_idx) % 2) == 1) else 1.0
	match archetype:
		"island_palm":
			return [
				Vector3(0.48 * flip, 4.90, 0.34),
				Vector3(0.84 * flip, 4.86, 0.28),
				Vector3(0.64 * flip, 4.78, -0.14),
			]
		"lake_orchard":
			return [
				Vector3(-0.78 * flip, 3.44, 1.02),
				Vector3( 0.76 * flip, 3.60, 0.98),
				Vector3( 0.04 * flip, 4.24, 0.86),
			]
		"island_orchard":
			return [
				Vector3(-0.86 * flip, 3.38, 1.08),
				Vector3( 0.82 * flip, 3.54, 1.02),
				Vector3(-0.04 * flip, 4.18, 1.04),
			]
		"lake_maple":
			return [
				Vector3(-0.92 * flip, 3.74, 1.04),
				Vector3( 0.90 * flip, 3.90, 0.98),
				Vector3( 0.02 * flip, 4.52, 1.06),
			]
		_:
			return [
				Vector3(-0.88 * flip, 3.68, 1.06),
				Vector3( 0.90 * flip, 3.84, 1.00),
				Vector3( 0.00, 4.46, 1.08),
			]


static func get_tree_mesh(
	archetype: String,
	season_id: String = "summer",
	sakura_tinted: bool = false,
	variant_idx: int = 0,
	catalog: ValleyCatalog = null,
	distant: bool = false
) -> ArrayMesh:
	var s_clean: String = season_id.strip_edges().to_lower()
	if s_clean.is_empty():
		s_clean = "summer"
	var v_i: int = absi(variant_idx) % 2
	var allow_sak: bool = (s_clean != "autumn" and s_clean != "winter")
	var sak_flag: bool = allow_sak and sakura_tinted and (archetype in ["lake_birch", "lake_maple", "lake_willow", "island_oak", "island_banyan", "island_linden"])
	var pal: Dictionary = _resolve_foliage_ramps(archetype, s_clean, sak_flag)
	var cat := Sculpt.resolve_catalog(catalog)
	var full_key := "tree3d|%s|%s|%s|%s|%d|%d|%s" % [
		archetype,
		String(pal["top"]),
		String(pal["mid"]),
		String(pal["deep"]),
		1 if bool(pal["snow"]) else 0,
		v_i,
		"cat" if cat != null else "fb",
	]
	# Horizon batches own the simplified meshes. Never retain them in the near-tree cache.
	if distant:
		var far_ctx := Sculpt.SculptCtx.new(cat)
		far_ctx.distant = true
		_sculpt_archetype(far_ctx, archetype, s_clean, sak_flag, v_i)
		return far_ctx.commit_mesh()
	if _mesh_cache.has(full_key):
		return _mesh_cache[full_key] as ArrayMesh
	var sctx := Sculpt.SculptCtx.new(cat)
	_sculpt_archetype(sctx, archetype, s_clean, sak_flag, v_i)
	return _commit_tree(full_key, sctx)


static func _commit_tree(full_key: String, sctx: Sculpt.SculptCtx) -> ArrayMesh:
	var mesh: ArrayMesh = sctx.commit_mesh()
	if _mesh_cache.size() >= MAX_MESH_CACHE:
		_mesh_cache.erase(_mesh_cache.keys()[0])
	_mesh_cache[full_key] = mesh
	return mesh


static func build_tree(
	root: Node3D,
	archetype: String,
	season_id: String = "summer",
	sakura_tinted: bool = false,
	variant_idx: int = 0,
	catalog: ValleyCatalog = null,
	cast_shadow: bool = true
) -> MeshInstance3D:
	## Builds (or retrieves from cache) a complete sculpted organic 3D tree MeshInstance3D with
	## integrated flared root buttresses, sinuous branched trunk, layered spherical-normal foliage,
	## and season-native palettes (spring blossoms, autumn crimson/gold, winter snow-crowned boughs!).
	var cat := Sculpt.resolve_catalog(catalog)
	var mesh: ArrayMesh = get_tree_mesh(archetype, season_id, sakura_tinted, variant_idx, cat)
	var mi := Sculpt.bind_mesh_instance(mesh, cat, "TreeSculptMesh", "warm", cast_shadow)
	if root != null:
		root.add_child(mi)
	return mi


# ==============================================================================
# Palette Resolution (Strictly ValleyCatalog 39x5 Ramps — ZERO pure black!)
# ==============================================================================

static func _resolve_foliage_ramps(archetype: String, season_id: String, sakura: bool) -> Dictionary:
	var is_win: bool = (season_id == "winter")
	var is_aut: bool = (season_id == "autumn")
	var is_spr: bool = (season_id == "spring")

	# Default lush summer palettes
	var top_r: String = "foliage_meadow"
	var mid_r: String = "roof_moss_green"
	var deep_r: String = "foliage_pine"
	var snow_caps: bool = false

	match archetype:
		"lake_spruce", "lake_fir":
			top_r = "roof_moss_green"
			mid_r = "foliage_pine"
			deep_r = "foliage_pine"
			if is_win:
				top_r = "foliage_pine"
				mid_r = "foliage_pine"
				deep_r = "foliage_pine"
				snow_caps = true
		"lake_scots_pine":
			# Always uses evergreen roof_moss_green/foliage_pine so autumn biome remap never yellows pines!
			top_r = "roof_moss_green"
			mid_r = "foliage_pine"
			deep_r = "foliage_pine"
			if is_win:
				top_r = "roof_moss_green"
				mid_r = "foliage_pine"
				snow_caps = true
		"lake_birch":
			top_r = "foliage_meadow"
			mid_r = "foliage_meadow"
			deep_r = "roof_moss_green"
			if sakura:
				top_r = "fabric_coral"
				mid_r = "wall_blush"
				deep_r = "roof_berry_red"
			elif is_aut:
				top_r = "fabric_ochre"
				mid_r = "roof_honey_thatch"
				deep_r = "wood_oak"
			elif is_win:
				top_r = "wall_sage"
				mid_r = "wall_sky"
				deep_r = "foliage_pine"
				snow_caps = true
		"lake_maple":
			top_r = "foliage_meadow"
			mid_r = "roof_moss_green"
			deep_r = "foliage_pine"
			if sakura:
				top_r = "fabric_coral"
				mid_r = "wall_blush"
				deep_r = "roof_berry_red"
			elif is_aut:
				# Iconic Lake District highland crimson & burnt-terracotta maple!
				top_r = "roof_terracotta"
				mid_r = "roof_berry_red"
				deep_r = "terracotta_pot"
			elif is_win:
				top_r = "wall_sage"
				mid_r = "roof_moss_green"
				deep_r = "foliage_pine"
				snow_caps = true
		"lake_willow":
			top_r = "foliage_meadow"
			mid_r = "roof_moss_green"
			deep_r = "foliage_pine"
			if sakura:
				top_r = "wall_blush"
				mid_r = "foliage_meadow"
				deep_r = "roof_moss_green"
			elif is_aut:
				top_r = "roof_honey_thatch"
				mid_r = "fabric_ochre"
				deep_r = "roof_moss_green"
			elif is_win:
				top_r = "wall_sage"
				mid_r = "wall_sky"
				deep_r = "foliage_pine"
				snow_caps = true
		"lake_orchard", "island_orchard":
			top_r = "foliage_meadow"
			mid_r = "roof_moss_green"
			deep_r = "foliage_pine"
			if is_spr:
				top_r = "foliage_meadow"
				mid_r = "foliage_meadow"
				deep_r = "roof_moss_green"
			elif is_aut:
				top_r = "roof_honey_thatch"
				mid_r = "roof_moss_green"
				deep_r = "foliage_pine"
			elif is_win:
				top_r = "roof_moss_green"
				mid_r = "wall_sage"
				deep_r = "foliage_pine"
				snow_caps = true
		"island_black_pine", "island_cedar":
			# Strictly evergreen ramps (roof_moss_green + foliage_pine) so autumn biome remap never turns coastal evergreens yellow!
			top_r = "roof_moss_green"
			mid_r = "roof_moss_green" if archetype == "island_cedar" else "foliage_pine"
			deep_r = "foliage_pine"
			if is_win:
				top_r = "roof_moss_green"
				mid_r = "foliage_pine"
				snow_caps = true
		"island_palm":
			# Tropical coastal coconut palms stay lush emerald year-round!
			top_r = "roof_moss_green"
			mid_r = "roof_moss_green"
			deep_r = "foliage_pine"
		_:
			# island_oak / island_banyan / island_linden
			top_r = "foliage_meadow"
			mid_r = "roof_moss_green"
			deep_r = "foliage_pine"
			if sakura:
				top_r = "fabric_coral"
				mid_r = "wall_blush"
				deep_r = "roof_berry_red"
			elif is_aut:
				top_r = "fabric_ochre"
				mid_r = "roof_terracotta"
				deep_r = "wood_cedar"
			elif is_win:
				top_r = "wall_sage"
				mid_r = "roof_moss_green"
				deep_r = "foliage_pine"
				snow_caps = true

	return {"top": top_r, "mid": mid_r, "deep": deep_r, "snow": snow_caps}


# ==============================================================================
# Shared Organic Root & Trunk Primitives
# ==============================================================================

static func _add_rooted_trunk_base(
	sctx: Sculpt.SculptCtx,
	base_r: float,
	bark_ramp: String,
	spur_count: int,
	yaw_off: float,
	root_reach: float,
	origin_xz: Vector2 = Vector2.ZERO
) -> void:
	## Smooth, sturdy, organic earth-hugging root flare sinking cleanly below y=0 (y=-0.10m).
	## Uses broad gentle buttress shoulders rather than thin spiky talons so bark melts naturally into moss & turf!
	var orig := Vector3(origin_xz.x, 0.0, origin_xz.y)
	var ribs: int = clampi(spur_count, 3, 5)
	Plant3D.add_lathe(sctx, orig, [
		Vector2(base_r * 1.48, -0.10),
		Vector2(base_r * 1.32,  0.02),
		Vector2(base_r * 1.12,  0.16),
		Vector2(base_r * 0.96,  0.38),
	], bark_ramp, 8, Vector3(0.0, rad_to_deg(yaw_off), 0.0), ribs, 0.11, "palette", false, false)

	if sctx.distant:
		return
	var n_shoulders: int = mini(3, maxi(2, spur_count - 1))
	for i in range(n_shoulders):
		var ang: float = yaw_off + TAU * float(i) / float(n_shoulders) + (0.22 if (i == 1) else -0.10)
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		var reach: float = root_reach * 0.84 * (1.05 if (i == 0) else 0.96)
		var pts: Array[Vector3] = [
			orig + Vector3(ca * base_r * 0.56, 0.28, sa * base_r * 0.56),
			orig + Vector3(ca * (base_r * 0.98 + reach * 0.22), 0.08, sa * (base_r * 0.98 + reach * 0.22)),
			orig + Vector3(ca * reach, -0.09, sa * reach),
		]
		var rads: Array[float] = [base_r * 0.44, base_r * 0.34, base_r * 0.19]
		Sculpt.add_tube_path(sctx, pts, rads, bark_ramp, 5, 2, false, false, Vector2(1.0, 0.72), "palette")


static func _add_snow_cap(sctx: Sculpt.SculptCtx, center: Vector3, radii: Vector3, phase: float) -> void:
	## Soft sculpted winter snow mantle resting organically on top of a canopy puff or conifer bough!
	## Uses wall_sky cool alpine snow ramp so direct sun preserves crisp 3-band cel shading without flat white blowout!
	Plant3D.add_foliage_puff(
		sctx,
		center + Vector3(0.0, radii.y * 0.62, 0.02),
		Vector3(radii.x * 0.78, maxf(radii.y * 0.42, 0.16), radii.z * 0.78),
		"wall_sky",
		Vector3.ZERO,
		4,
		6,
		0.08,
		phase,
		0.55,
		"foliage"
	)


static func _sculpt_archetype(sctx: Sculpt.SculptCtx, archetype: String, season_id: String, sakura: bool, v_i: int) -> void:
	var flip: float = -1.0 if (v_i == 1) else 1.0
	var pal: Dictionary = _resolve_foliage_ramps(archetype, season_id, sakura)
	var r_top: String = String(pal["top"])
	var r_mid: String = String(pal["mid"])
	var r_deep: String = String(pal["deep"])
	var has_snow: bool = bool(pal["snow"])

	match archetype:
		"lake_spruce":
			_build_lake_spruce(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"lake_scots_pine":
			_build_lake_scots_pine(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"lake_fir":
			_build_lake_fir(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"lake_birch":
			_build_lake_birch(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"lake_maple":
			_build_lake_maple(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"lake_willow":
			_build_lake_willow(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"lake_orchard":
			_build_orchard_tree(sctx, r_top, r_mid, r_deep, has_snow, flip, true)
		"island_oak":
			_build_island_oak(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"island_banyan":
			_build_island_banyan(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"island_linden":
			_build_island_linden(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"island_black_pine":
			_build_island_black_pine(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"island_cedar":
			_build_island_cedar(sctx, r_top, r_mid, r_deep, has_snow, flip)
		"island_orchard":
			_build_orchard_tree(sctx, r_top, r_mid, r_deep, has_snow, flip, false)
		"island_palm":
			_build_island_palm(sctx, r_top, r_mid, r_deep, flip)
		_:
			_build_island_oak(sctx, r_top, r_mid, r_deep, has_snow, flip)


# ==============================================================================
# A. LAKE DISTRICT (湖区 · 高山林湖生态树型)
# ==============================================================================

static func _build_lake_spruce(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Alpine Tiered Spruce: sweeping asymmetric drooping conifer bough whorls tapering to a graceful spire!
	_add_rooted_trunk_base(sctx, 0.42, "wood_dark", 4, 0.35 * flip, 0.78)
	var trunk_pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.05 * flip, 1.55, -0.04),
		Vector3(-0.04 * flip, 3.65, 0.03),
		Vector3(0.02 * flip, 5.55, 0.0),
	]
	Sculpt.add_tube_path(sctx, trunk_pts, [0.40, 0.31, 0.19, 0.07], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")

	# 4 lush sweeping bough tiers (5 broad overlapping angled wing-puffs per whorl — zero rigid cone!)
	var tier_specs: Array[Array] = [
		[1.92, 1.38, 0.72, 0.56, 5, 0.15, r_deep, r_mid],
		[3.12, 1.12, 0.64, 0.52, 5, 0.78, r_mid,  r_top],
		[4.28, 0.82, 0.54, 0.46, 4, 0.40, r_mid,  r_top],
		[5.32, 0.52, 0.44, 0.38, 4, 1.05, r_top,  r_top],
	]
	for ti in range(tier_specs.size()):
		var ts: Array = tier_specs[ti]
		var ty: float = float(ts[0])
		var ring_r: float = float(ts[1])
		var rx: float = float(ts[2])
		var ry: float = float(ts[3])
		var cnt: int = int(ts[4])
		var a0: float = float(ts[5]) * flip
		var ramp_lo: String = String(ts[6])
		var ramp_hi: String = String(ts[7])
		# Core heart puff inside the whorl prevents hollow gaps between drooping boughs
		Plant3D.add_foliage_puff(sctx, Vector3(0.0, ty + 0.12, 0.0), Vector3(ring_r * 0.72, ry * 0.92, ring_r * 0.70), ramp_lo, Vector3.ZERO, 4, 6, 0.08, float(ti) * 1.4, 0.78, "foliage")
		for bi in range(cnt):
			var ang: float = a0 + TAU * float(bi) / float(cnt) + sin(float(ti * 3 + bi)) * 0.12
			var ca: float = cos(ang)
			var sa: float = sin(ang)
			var reach: float = ring_r * (1.06 if (bi % 2 == 0) else 0.94)
			var bpos := Vector3(ca * reach * 0.74, ty - 0.10 + (0.08 if bi % 2 == 0 else -0.05), sa * reach * 0.74)
			var use_r: String = ramp_hi if (bi % 2 == 0 or sa < 0.0) else ramp_lo
			var yaw_d: float = rad_to_deg(-ang)
			Plant3D.add_foliage_puff(sctx, bpos, Vector3(rx * 1.08, ry, rx * 0.88), use_r, Vector3(0.0, yaw_d, -14.0), 4, 6, 0.10, float(ti * 5 + bi), 0.74, "foliage")
		# Broad velvety winter snow shelf crowning each spruce tier smoothly (zero polka-dot speckles!)
		if snow:
			_add_snow_cap(sctx, Vector3(0.0, ty + 0.10, 0.02), Vector3(ring_r * 1.08, ry * 0.82, ring_r * 1.02), float(ti) * 2.7)

	# Graceful asymmetric spire leader tip
	var tip_c := Vector3(0.04 * flip, 6.26, 0.0)
	Plant3D.add_foliage_puff(sctx, tip_c, Vector3(0.46, 0.84, 0.44), r_top, Vector3(0.0, 0.0, -4.0 * flip), 4, 6, 0.09, 9.2, 0.76, "foliage")
	if snow:
		_add_snow_cap(sctx, tip_c + Vector3(0.0, 0.16, 0.0), Vector3(0.42, 0.48, 0.40), 11.4)


static func _build_lake_scots_pine(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Tall Lakeside Scots Pine: tall sculptural leaning warm-cedar/dark trunk with open upper forks & flat pine pads!
	_add_rooted_trunk_base(sctx, 0.40, "wood_dark", 4, 0.55 * flip, 0.78)
	# Lower dark bark trunk rising smoothly into warmer upper Scots-pine cedar bark
	var lo_pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(-0.10 * flip, 1.35, 0.04),
		Vector3( 0.08 * flip, 2.75, -0.04),
	]
	Sculpt.add_tube_path(sctx, lo_pts, [0.39, 0.30, 0.25], "wood_dark", 8, 3, false, false, Vector2.ONE, "palette")
	var hi_pts: Array[Vector3] = [
		Vector3( 0.08 * flip, 2.60, -0.04),
		Vector3( 0.28 * flip, 3.85, 0.02),
		Vector3( 0.12 * flip, 5.10, -0.06),
	]
	Sculpt.add_tube_path(sctx, hi_pts, [0.25, 0.20, 0.13], "wood_cedar", 8, 3, false, true, Vector2.ONE, "palette")
	# Picturesque reaching side boughs supporting layered flat pine clouds
	var br_l: Array[Vector3] = [Vector3(0.18 * flip, 3.35, 0.0), Vector3(-0.68 * flip, 3.72, 0.24), Vector3(-1.18 * flip, 3.92, 0.26)]
	Sculpt.add_tube_path(sctx, br_l, [0.16, 0.11, 0.07], "wood_cedar", 6, 2, false, true, Vector2.ONE, "palette")
	var br_r: Array[Vector3] = [Vector3(0.24 * flip, 4.10, -0.02), Vector3(0.92 * flip, 4.46, 0.18), Vector3(1.36 * flip, 4.58, 0.14)]
	Sculpt.add_tube_path(sctx, br_r, [0.14, 0.10, 0.06], "wood_cedar", 6, 2, false, true, Vector2.ONE, "palette")

	# Sculptural flat-bottomed layered pine cloud pads
	var pads: Array[Array] = [
		[Vector3(-1.16 * flip, 4.18,  0.22), Vector3(1.14, 0.56, 0.94), r_deep, 1.1],
		[Vector3(-0.78 * flip, 4.42,  0.14), Vector3(0.86, 0.48, 0.78), r_top,  2.4],
		[Vector3( 1.24 * flip, 4.82,  0.10), Vector3(1.08, 0.54, 0.88), r_mid,  3.7],
		[Vector3( 0.98 * flip, 5.04,  0.04), Vector3(0.80, 0.44, 0.72), r_top,  5.0],
		[Vector3( 0.06 * flip, 5.48, -0.10), Vector3(1.36, 0.66, 1.12), r_mid,  6.3],
		[Vector3(-0.18 * flip, 5.76,  0.12), Vector3(1.04, 0.56, 0.90), r_top,  7.6],
		[Vector3( 0.42 * flip, 5.72, -0.24), Vector3(0.88, 0.50, 0.82), r_top,  8.9],
	]
	for p_sp in pads:
		var pc: Vector3 = p_sp[0] as Vector3
		var pr: Vector3 = p_sp[1] as Vector3
		var pramp: String = String(p_sp[2])
		var pph: float = float(p_sp[3])
		Plant3D.add_foliage_puff(sctx, pc, pr, pramp, Vector3.ZERO, 4, 7, 0.09, pph, 0.66, "foliage")
		if snow and pramp == r_top:
			_add_snow_cap(sctx, pc, pr, pph + 1.0)


static func _build_lake_fir(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Slender Mountain Fir / Alpine Cypress: tall narrow 5-tier evergreen silhouette for ridges & rocky shores!
	_add_rooted_trunk_base(sctx, 0.36, "wood_dark", 3, 0.25 * flip, 0.68)
	var tr: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(-0.04 * flip, 2.20, 0.02),
		Vector3( 0.03 * flip, 4.70, -0.02),
		Vector3( 0.0, 6.45, 0.0),
	]
	Sculpt.add_tube_path(sctx, tr, [0.35, 0.24, 0.14, 0.05], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")

	var whorls: Array[Array] = [
		[1.76, 1.24, 0.78, r_deep],
		[2.72, 1.06, 0.74, r_mid],
		[3.68, 0.88, 0.70, r_mid],
		[4.62, 0.70, 0.64, r_top],
		[5.52, 0.52, 0.60, r_top],
	]
	for wi in range(whorls.size()):
		var w: Array = whorls[wi]
		var wy: float = float(w[0])
		var wr: float = float(w[1])
		var wh: float = float(w[2])
		var w_r: String = String(w[3])
		Plant3D.add_foliage_puff(sctx, Vector3(0.0, wy, 0.0), Vector3(wr, wh, wr * 0.94), w_r, Vector3(0.0, float(wi) * 32.0 * flip, 0.0), 4, 6, 0.10, float(wi) * 2.1, 0.74, "foliage")
		for k in range(4):
			var ang: float = float(wi) * 0.95 + TAU * float(k) / 4.0
			var lp := Vector3(cos(ang) * wr * 0.54, wy - 0.12, sin(ang) * wr * 0.54)
			Plant3D.add_foliage_puff(sctx, lp, Vector3(wr * 0.58, wh * 0.72, wr * 0.54), r_top if (k % 2 == 0) else w_r, Vector3.ZERO, 3, 5, 0.09, float(wi * 4 + k), 0.76, "foliage")
		if snow and wi >= 1:
			_add_snow_cap(sctx, Vector3(0.0, wy + 0.12, 0.02), Vector3(wr * 0.96, wh * 0.68, wr * 0.92), float(wi) * 3.0)
	Plant3D.add_foliage_puff(sctx, Vector3(0.0, 6.38, 0.0), Vector3(0.38, 0.82, 0.36), r_top, Vector3.ZERO, 4, 6, 0.08, 12.0, 0.80, "foliage")
	if snow:
		_add_snow_cap(sctx, Vector3(0.0, 6.46, 0.0), Vector3(0.34, 0.44, 0.32), 14.0)


static func _build_lake_birch(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Graceful Twin-Stem Silver Birch: dark mossy basal root collar -> slender curving white trunks with
	## crisp dark bark bands -> airy feathery cascading foliage clouds!
	_add_rooted_trunk_base(sctx, 0.25, "wood_dark", 3, 0.4 * flip, 0.58, Vector2(-0.18 * flip, 0.0))
	_add_rooted_trunk_base(sctx, 0.21, "wood_drift", 2, 2.2 * flip, 0.52, Vector2(0.18 * flip, 0.04))

	# Primary tall curving white stem
	var p1: Array[Vector3] = [
		Vector3(-0.18 * flip, 0.28, 0.0),
		Vector3(-0.34 * flip, 1.65, 0.06),
		Vector3(-0.24 * flip, 3.10, -0.05),
		Vector3(-0.46 * flip, 4.45, 0.04),
	]
	Sculpt.add_tube_path(sctx, p1, [0.22, 0.17, 0.13, 0.08], "wall_cream", 8, 3, false, true, Vector2.ONE, "palette")
	# Secondary graceful diverging stem
	var p2: Array[Vector3] = [
		Vector3(0.18 * flip, 0.24, 0.04),
		Vector3(0.38 * flip, 1.50, -0.02),
		Vector3(0.54 * flip, 2.85, 0.06),
		Vector3(0.76 * flip, 3.95, 0.02),
	]
	Sculpt.add_tube_path(sctx, p2, [0.18, 0.14, 0.11, 0.07], "wall_cream", 7, 3, false, true, Vector2.ONE, "palette")
	# Crisp horizontal dark silver-birch bark lenticel bands interpolated directly onto curved p1/p2 stems!
	var p1_bands: Array[Array] = [
		[p1[0].lerp(p1[1], 0.48), 0.196, 6.0],
		[p1[1].lerp(p1[2], 0.12), 0.168, -4.0],
		[p1[1].lerp(p1[2], 0.72), 0.144, -4.0],
	]
	for b1 in p1_bands:
		var bp1: Vector3 = b1[0] as Vector3
		var br1: float = float(b1[1])
		var rz1: float = float(b1[2]) * flip
		Plant3D.add_lathe(sctx, bp1, [
			Vector2(br1 * 0.98, 0.0), Vector2(br1 * 1.04, 0.052), Vector2(br1 * 0.96, 0.105)
		], "wood_dark", 8, Vector3(0.0, 0.0, rz1), 0, 0.0, "palette", false, false)
	var p2_bands: Array[Array] = [
		[p2[0].lerp(p2[1], 0.74), 0.152, -8.0],
		[p2[1].lerp(p2[2], 0.56), 0.126, -7.0],
	]
	for b2 in p2_bands:
		var bp2: Vector3 = b2[0] as Vector3
		var br2: float = float(b2[1])
		var rz2: float = float(b2[2]) * flip
		Plant3D.add_lathe(sctx, bp2, [
			Vector2(br2 * 0.98, 0.0), Vector2(br2 * 1.04, 0.048), Vector2(br2 * 0.96, 0.095)
		], "wood_dark", 8, Vector3(0.0, 0.0, rz2), 0, 0.0, "palette", false, false)

	# Airy feathery multi-cluster birch canopy (elevated high so the lovely white twin trunks shine!)
	var clouds: Array[Array] = [
		[Vector3(-0.62 * flip, 4.22,  0.20), Vector3(1.12, 0.78, 0.96), r_mid,  0.5],
		[Vector3(-0.26 * flip, 4.88, -0.14), Vector3(1.24, 0.86, 1.04), r_top,  1.8],
		[Vector3(-0.98 * flip, 4.66, -0.08), Vector3(0.86, 0.68, 0.82), r_top,  3.1],
		[Vector3( 0.74 * flip, 3.96,  0.22), Vector3(0.98, 0.72, 0.88), r_deep, 4.4],
		[Vector3( 0.96 * flip, 4.38, -0.06), Vector3(0.92, 0.68, 0.84), r_top,  5.7],
		[Vector3( 0.16 * flip, 5.42,  0.04), Vector3(1.06, 0.74, 0.92), r_top,  7.0],
		[Vector3(-0.48 * flip, 5.56,  0.08), Vector3(0.84, 0.64, 0.78), r_top,  8.3],
	]
	for cl in clouds:
		var cc: Vector3 = cl[0] as Vector3
		var cr: Vector3 = cl[1] as Vector3
		var cram: String = String(cl[2])
		var cph: float = float(cl[3])
		Plant3D.add_foliage_puff(sctx, cc, cr, cram, Vector3.ZERO, 4, 7, 0.11, cph, 0.82, "foliage")
		if snow and cc.y >= 4.4:
			_add_snow_cap(sctx, cc, cr, cph + 0.7)


static func _build_lake_maple(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Highland Layered Maple: sculptural multi-forked dark trunk supporting stepped horizontal fan-tiers!
	_add_rooted_trunk_base(sctx, 0.44, "wood_dark", 4, 0.42 * flip, 0.82)
	var main_t: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(-0.08 * flip, 1.30, 0.04),
		Vector3( 0.06 * flip, 2.55, -0.02),
		Vector3( 0.02 * flip, 3.65, 0.0),
	]
	Sculpt.add_tube_path(sctx, main_t, [0.43, 0.34, 0.26, 0.16], "wood_dark", 8, 3, false, true, Vector2.ONE, "palette")
	# Visible picturesque horizontal-spreading maple limbs
	Sculpt.add_tube_path(sctx, [Vector3(0.0, 2.25, 0.0), Vector3(-0.78 * flip, 2.75, 0.24), Vector3(-1.26 * flip, 2.98, 0.28)], [0.20, 0.14, 0.08], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.04 * flip, 2.58, -0.02), Vector3(0.86 * flip, 3.12, 0.16), Vector3(1.36 * flip, 3.34, 0.12)], [0.19, 0.13, 0.08], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.02 * flip, 2.85, -0.04), Vector3(-0.18 * flip, 3.62, -0.58)], [0.16, 0.09], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")

	# 3 stepped fan-like horizontal maple cloud tiers (dramatically distinct from round oaks!)
	var tiers: Array[Array] = [
		# Lower wide sweeping tier
		[Vector3(-1.32 * flip, 3.32,  0.34), Vector3(1.24, 0.64, 1.02), r_deep, 0.8],
		[Vector3( 1.28 * flip, 3.66,  0.22), Vector3(1.22, 0.62, 0.98), r_mid,  2.1],
		[Vector3(-0.12 * flip, 3.56, -0.58), Vector3(1.36, 0.68, 1.08), r_deep, 3.4],
		# Middle radiant tier
		[Vector3(-0.78 * flip, 4.18,  0.24), Vector3(1.28, 0.68, 1.06), r_mid,  4.7],
		[Vector3( 0.74 * flip, 4.38,  0.08), Vector3(1.20, 0.66, 1.00), r_top,  6.0],
		# Sun-catching crown cap tier
		[Vector3(-0.08 * flip, 4.98,  0.04), Vector3(1.42, 0.74, 1.14), r_top,  7.3],
		[Vector3( 0.36 * flip, 5.26, -0.14), Vector3(0.96, 0.58, 0.86), r_top,  8.6],
	]
	for t_sp in tiers:
		var tc: Vector3 = t_sp[0] as Vector3
		var tr: Vector3 = t_sp[1] as Vector3
		var tramp: String = String(t_sp[2])
		var tph: float = float(t_sp[3])
		Plant3D.add_foliage_puff(sctx, tc, tr, tramp, Vector3.ZERO, 4, 7, 0.10, tph, 0.68, "foliage")
		if snow and tc.y >= 4.1:
			_add_snow_cap(sctx, tc, tr, tph + 0.5)


static func _build_lake_willow(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Lakeside Weeping Willow: gnarled leaning trunk + serene domed canopy + cascading wind-swaying frond curtains!
	_add_rooted_trunk_base(sctx, 0.45, "wood_dark", 4, 0.6 * flip, 0.84)
	var tr_w: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.18 * flip, 1.35, 0.08),
		Vector3(0.32 * flip, 2.75, 0.04),
		Vector3(0.16 * flip, 3.85, -0.02),
	]
	Sculpt.add_tube_path(sctx, tr_w, [0.44, 0.35, 0.27, 0.17], "wood_dark", 8, 3, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.24 * flip, 2.65, 0.04), Vector3(-0.72 * flip, 3.45, 0.18)], [0.20, 0.11], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.26 * flip, 2.85, 0.02), Vector3(1.06 * flip, 3.55, 0.14)], [0.19, 0.10], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")

	# Graceful domed weeping crown puffs + soft cascading side-drape lobes
	var dome: Array[Array] = [
		[Vector3( 0.18 * flip, 4.55,  0.02), Vector3(1.62, 0.98, 1.42), r_top,  0.4],
		[Vector3(-0.98 * flip, 3.84,  0.22), Vector3(1.04, 1.06, 0.96), r_mid,  1.9],
		[Vector3( 1.22 * flip, 3.92,  0.16), Vector3(1.02, 1.04, 0.94), r_top,  3.2],
		[Vector3(-1.26 * flip, 3.06,  0.18), Vector3(0.68, 0.96, 0.64), r_mid,  4.1],
		[Vector3( 1.42 * flip, 3.12,  0.12), Vector3(0.66, 0.92, 0.62), r_top,  4.9],
		[Vector3( 0.08 * flip, 4.08, -0.66), Vector3(1.28, 0.90, 1.04), r_deep, 5.5],
		[Vector3( 0.14 * flip, 5.20, -0.04), Vector3(1.12, 0.70, 0.98), r_top,  6.8],
	]
	for d_sp in dome:
		var dc: Vector3 = d_sp[0] as Vector3
		var dr: Vector3 = d_sp[1] as Vector3
		var dram: String = String(d_sp[2])
		var dph: float = float(d_sp[3])
		Plant3D.add_foliage_puff(sctx, dc, dr, dram, Vector3.ZERO, 4, 7, 0.09, dph, 0.88, "foliage")
		if snow and dc.y >= 4.4:
			_add_snow_cap(sctx, dc, dr, dph + 0.6)

	# 12 fuller graceful cascading weeping willow leaf curtains draping softly around the rim!
	var curtain_cnt: int = 12
	for ci in range(curtain_cnt):
		var ang: float = TAU * float(ci) / float(curtain_cnt) + 0.14 * flip
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		var orig_c := Vector3(0.18 * flip + ca * 1.44, 3.58 + (0.20 if ci % 2 == 0 else -0.10), 0.04 + sa * 1.20)
		var len_c: float = 1.66 + (0.36 if (ci % 3 == 0) else 0.0)
		var yaw_c: float = rad_to_deg(atan2(ca, sa))
		var use_r: String = r_top if (ci % 2 == 0) else r_mid
		Plant3D.add_curved_leaf(sctx, orig_c, len_c, 0.46, 0.24, -0.10, Vector3(74.0, yaw_c, 0.0), use_r, "foliage", 3, 0.048, 0.16)


# ==============================================================================
# B. OCEAN ISLAND (海岛 · 温润海风群岛生态树型)
# ==============================================================================

static func _build_island_oak(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Sun-Drenched Broad-Umbrella Coastal Oak: sturdy curved trunk with proud Y-boughs & lush storybook cloud canopy!
	_add_rooted_trunk_base(sctx, 0.46, "wood_dark", 4, 0.30 * flip, 0.84)
	var tr: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.06 * flip, 1.25, 0.04),
		Vector3(-0.04 * flip, 2.45, -0.02),
		Vector3(0.0, 3.35, 0.0),
	]
	Sculpt.add_tube_path(sctx, tr, [0.45, 0.36, 0.28, 0.19], "wood_dark", 8, 3, false, true, Vector2.ONE, "palette")
	# Proud spreading storybook Y-boughs clearly visible beneath the cloud skirt
	Sculpt.add_tube_path(sctx, [Vector3(0.0, 2.25, 0.0), Vector3(-0.76 * flip, 2.95, 0.20), Vector3(-1.24 * flip, 3.35, 0.24)], [0.22, 0.15, 0.09], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.0, 2.38, -0.02), Vector3(0.84 * flip, 3.06, 0.16), Vector3(1.28 * flip, 3.44, 0.12)], [0.21, 0.14, 0.09], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")

	# Broad multi-lobed Ghibli cloud umbrella (rich 2-tone volumetric depth!)
	var puffs: Array[Array] = [
		[Vector3(-1.26 * flip, 3.68,  0.28), Vector3(1.18, 0.88, 1.06), r_deep, 0.6],
		[Vector3( 1.26 * flip, 3.82,  0.20), Vector3(1.16, 0.86, 1.04), r_mid,  1.9],
		[Vector3( 0.04 * flip, 3.86, -0.68), Vector3(1.38, 0.92, 1.10), r_deep, 3.2],
		[Vector3(-0.74 * flip, 4.46,  0.32), Vector3(1.26, 0.94, 1.12), r_mid,  4.5],
		[Vector3( 0.78 * flip, 4.56,  0.18), Vector3(1.22, 0.92, 1.08), r_top,  5.8],
		[Vector3(-0.04 * flip, 5.12,  0.04), Vector3(1.48, 1.02, 1.26), r_top,  7.1],
		[Vector3( 0.44 * flip, 5.42, -0.18), Vector3(1.04, 0.78, 0.94), r_top,  8.4],
	]
	for pf in puffs:
		var pc: Vector3 = pf[0] as Vector3
		var pr: Vector3 = pf[1] as Vector3
		var pramp: String = String(pf[2])
		var pph: float = float(pf[3])
		Plant3D.add_foliage_puff(sctx, pc, pr, pramp, Vector3.ZERO, 5, 8, 0.10, pph, 0.78, "foliage")
		if snow and pc.y >= 4.4:
			_add_snow_cap(sctx, pc, pr, pph + 0.6)


static func _build_island_banyan(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Wind-Swept Coastal Lantern-Crown Tree (Camphor/Banyan): leaning gracefully inland with twin sweeping cloud crowns!
	_add_rooted_trunk_base(sctx, 0.44, "wood_oak", 4, 0.45 * flip, 0.84)
	var tr: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.24 * flip, 1.28, 0.06),
		Vector3(0.56 * flip, 2.52, -0.02),
		Vector3(0.84 * flip, 3.55, 0.04),
	]
	Sculpt.add_tube_path(sctx, tr, [0.44, 0.34, 0.25, 0.15], "wood_oak", 8, 3, false, true, Vector2.ONE, "palette")
	# Counter-balancing low leeward bough creating an iconic asymmetrical seaside silhouette!
	var br_low: Array[Vector3] = [
		Vector3(0.32 * flip, 1.88, 0.04),
		Vector3(-0.48 * flip, 2.55, 0.22),
		Vector3(-1.04 * flip, 2.95, 0.20),
	]
	Sculpt.add_tube_path(sctx, br_low, [0.22, 0.15, 0.09], "wood_oak", 7, 2, false, true, Vector2.ONE, "palette")

	var puffs: Array[Array] = [
		# Lower leeward cloud cluster
		[Vector3(-1.06 * flip, 3.36,  0.22), Vector3(1.14, 0.72, 0.98), r_deep, 0.9],
		[Vector3(-0.84 * flip, 3.74,  0.14), Vector3(0.96, 0.66, 0.86), r_top,  2.2],
		# Main wind-swept upper lantern canopy
		[Vector3( 0.86 * flip, 3.98,  0.22), Vector3(1.34, 0.84, 1.12), r_mid,  3.5],
		[Vector3( 0.22 * flip, 4.24, -0.32), Vector3(1.26, 0.82, 1.06), r_deep, 4.8],
		[Vector3( 1.24 * flip, 4.52, -0.04), Vector3(1.16, 0.78, 1.00), r_top,  6.1],
		[Vector3( 0.56 * flip, 4.92,  0.08), Vector3(1.32, 0.82, 1.10), r_top,  7.4],
	]
	for pf in puffs:
		var pc: Vector3 = pf[0] as Vector3
		var pr: Vector3 = pf[1] as Vector3
		var pramp: String = String(pf[2])
		var pph: float = float(pf[3])
		Plant3D.add_foliage_puff(sctx, pc, pr, pramp, Vector3.ZERO, 4, 7, 0.10, pph, 0.74, "foliage")
		if snow and pc.y >= 3.7:
			_add_snow_cap(sctx, pc, pr, pph + 0.5)


static func _build_island_linden(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Sunny Double-Tier Coastal Linden: graceful tall storybook heart-crown silhouette (glows in Spring Sakura!).
	_add_rooted_trunk_base(sctx, 0.40, "wood_cedar", 4, 0.22 * flip, 0.76)
	var tr: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(-0.06 * flip, 1.35, 0.02),
		Vector3( 0.04 * flip, 2.75, -0.02),
		Vector3( 0.0, 3.80, 0.0),
	]
	Sculpt.add_tube_path(sctx, tr, [0.39, 0.30, 0.23, 0.14], "wood_cedar", 8, 3, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.0, 2.40, 0.0), Vector3(-0.62 * flip, 3.05, 0.16)], [0.16, 0.09], "wood_cedar", 6, 2, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.02 * flip, 2.52, 0.0), Vector3(0.64 * flip, 3.16, 0.12)], [0.16, 0.09], "wood_cedar", 6, 2, false, true, Vector2.ONE, "palette")

	var puffs: Array[Array] = [
		[Vector3(-0.88 * flip, 3.68,  0.24), Vector3(1.06, 0.84, 0.98), r_deep, 1.0],
		[Vector3( 0.90 * flip, 3.78,  0.18), Vector3(1.06, 0.84, 0.98), r_mid,  2.3],
		[Vector3( 0.00,        3.82, -0.58), Vector3(1.18, 0.86, 0.98), r_deep, 3.6],
		[Vector3(-0.46 * flip, 4.54,  0.24), Vector3(1.14, 0.88, 1.02), r_top,  4.9],
		[Vector3( 0.50 * flip, 4.62,  0.12), Vector3(1.10, 0.86, 0.98), r_top,  6.2],
		[Vector3( 0.02 * flip, 5.38,  0.00), Vector3(1.14, 0.94, 1.04), r_top,  7.5],
	]
	for pf in puffs:
		var pc: Vector3 = pf[0] as Vector3
		var pr: Vector3 = pf[1] as Vector3
		var pramp: String = String(pf[2])
		var pph: float = float(pf[3])
		Plant3D.add_foliage_puff(sctx, pc, pr, pramp, Vector3.ZERO, 4, 7, 0.09, pph, 0.82, "foliage")
		if snow and pc.y >= 4.5:
			_add_snow_cap(sctx, pc, pr, pph + 0.5)


static func _build_island_black_pine(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Japanese Coastal Black Pine (Kuro-matsu): dramatic crooked wind-sculpted trunk + bonsai-like horizontal cloud pads!
	_add_rooted_trunk_base(sctx, 0.42, "wood_dark", 4, 0.50 * flip, 0.80)
	var tr: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(-0.34 * flip, 1.25, 0.06),
		Vector3( 0.24 * flip, 2.55, -0.04),
		Vector3( 0.56 * flip, 3.85, 0.06),
		Vector3( 0.14 * flip, 4.95, -0.04),
	]
	Sculpt.add_tube_path(sctx, tr, [0.41, 0.32, 0.26, 0.20, 0.12], "wood_dark", 8, 3, false, true, Vector2.ONE, "palette")
	# Dramatic sweeping horizontal coastal boughs
	Sculpt.add_tube_path(sctx, [Vector3(-0.14 * flip, 1.95, 0.04), Vector3(-1.05 * flip, 2.38, 0.28), Vector3(-1.58 * flip, 2.52, 0.24)], [0.19, 0.13, 0.07], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.46 * flip, 3.35, 0.02), Vector3(1.24 * flip, 3.72, 0.18), Vector3(1.66 * flip, 3.84, 0.12)], [0.16, 0.11, 0.06], "wood_dark", 6, 2, false, true, Vector2.ONE, "palette")

	var pads: Array[Array] = [
		# Iconic low sweeping bonsai pad
		[Vector3(-1.42 * flip, 2.80,  0.24), Vector3(1.24, 0.52, 0.96), r_deep, 0.7],
		[Vector3(-1.12 * flip, 3.04,  0.18), Vector3(0.92, 0.44, 0.78), r_top,  1.9],
		# Mid-right sweeping pad
		[Vector3( 1.42 * flip, 4.08,  0.14), Vector3(1.20, 0.52, 0.94), r_mid,  3.1],
		[Vector3( 1.18 * flip, 4.30,  0.08), Vector3(0.88, 0.44, 0.76), r_top,  4.3],
		# Upper asymmetrical pine crown pads
		[Vector3(-0.28 * flip, 4.66, -0.22), Vector3(1.22, 0.58, 1.00), r_deep, 5.5],
		[Vector3( 0.22 * flip, 5.24,  0.06), Vector3(1.38, 0.64, 1.08), r_top,  6.7],
		[Vector3(-0.24 * flip, 5.44,  0.16), Vector3(0.96, 0.50, 0.84), r_top,  7.9],
	]
	for p_sp in pads:
		var pc: Vector3 = p_sp[0] as Vector3
		var pr: Vector3 = p_sp[1] as Vector3
		var pramp: String = String(p_sp[2])
		var pph: float = float(p_sp[3])
		Plant3D.add_foliage_puff(sctx, pc, pr, pramp, Vector3.ZERO, 4, 7, 0.09, pph, 0.62, "foliage")
		if snow and pramp == r_top:
			_add_snow_cap(sctx, pc, pr, pph + 0.5)


static func _build_island_cedar(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float) -> void:
	## Warm Coastal Soft Cedar: broader, rounder, sun-warmed evergreen tiers contrasting sharply with sharp Lake spruces!
	_add_rooted_trunk_base(sctx, 0.40, "wood_cedar", 4, 0.40 * flip, 0.78)
	var tr: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.06 * flip, 1.80, 0.02),
		Vector3(-0.04 * flip, 3.85, -0.02),
		Vector3(0.0, 5.25, 0.0),
	]
	Sculpt.add_tube_path(sctx, tr, [0.39, 0.29, 0.18, 0.08], "wood_cedar", 8, 3, false, true, Vector2.ONE, "palette")

	var tiers: Array[Array] = [
		[2.10, 1.54, 0.78, r_deep, r_mid],
		[3.38, 1.24, 0.72, r_mid,  r_top],
		[4.56, 0.90, 0.64, r_top,  r_top],
	]
	for ti in range(tiers.size()):
		var t: Array = tiers[ti]
		var ty: float = float(t[0])
		var tr_w: float = float(t[1])
		var th: float = float(t[2])
		var r_lo: String = String(t[3])
		var r_hi: String = String(t[4])
		Plant3D.add_foliage_puff(sctx, Vector3(0.0, ty + 0.10, 0.0), Vector3(tr_w * 0.88, th * 0.96, tr_w * 0.84), r_lo, Vector3.ZERO, 4, 7, 0.09, float(ti) * 1.7, 0.76, "foliage")
		for k in range(4):
			var ang: float = 0.45 * flip + float(ti) * 0.8 + TAU * float(k) / 4.0
			var lp := Vector3(cos(ang) * tr_w * 0.56, ty - 0.04, sin(ang) * tr_w * 0.54)
			Plant3D.add_foliage_puff(sctx, lp, Vector3(tr_w * 0.54, th * 0.78, tr_w * 0.50), r_hi if (k % 2 == 0) else r_lo, Vector3.ZERO, 4, 6, 0.09, float(ti * 5 + k), 0.76, "foliage")
		if snow:
			_add_snow_cap(sctx, Vector3(0.0, ty + 0.16, 0.0), Vector3(tr_w * 0.78, th * 0.62, tr_w * 0.74), float(ti) * 2.5)
	Plant3D.add_foliage_puff(sctx, Vector3(0.0, 5.56, 0.0), Vector3(0.62, 0.68, 0.58), r_top, Vector3.ZERO, 4, 6, 0.08, 9.5, 0.82, "foliage")
	if snow:
		_add_snow_cap(sctx, Vector3(0.0, 5.66, 0.0), Vector3(0.50, 0.40, 0.48), 11.2)


static func _build_orchard_tree(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, snow: bool, flip: float, is_lake: bool) -> void:
	## Pruned Open-Goblet Orchard Fruit Tree: lower 3-forked cedar scaffold boughs & 3 distinct rounded fruiting lobes!
	_add_rooted_trunk_base(sctx, 0.38, "wood_cedar", 4, 0.36 * flip, 0.72)
	var tr: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(-0.06 * flip, 0.96, 0.04),
		Vector3( 0.04 * flip, 1.88, -0.02),
	]
	Sculpt.add_tube_path(sctx, tr, [0.37, 0.30, 0.23], "wood_cedar", 8, 2, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.02 * flip, 1.72, 0.0), Vector3(-0.92 * flip, 2.58, 0.24)], [0.18, 0.095], "wood_cedar", 6, 2, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.04 * flip, 1.76, 0.0), Vector3( 0.94 * flip, 2.64, 0.20)], [0.18, 0.095], "wood_cedar", 6, 2, false, true, Vector2.ONE, "palette")
	Sculpt.add_tube_path(sctx, [Vector3(0.02 * flip, 1.78, -0.02), Vector3(0.04 * flip, 2.74, -0.78)], [0.17, 0.095], "wood_cedar", 6, 2, false, true, Vector2.ONE, "palette")

	var w_sc: float = 0.94 if is_lake else 1.06
	var h_off: float = 0.14 if is_lake else 0.0
	var puffs: Array[Array] = [
		[Vector3(-1.18 * flip * w_sc, 3.12 + h_off,  0.28), Vector3(0.96 * w_sc, 0.78, 0.90), r_mid,  0.7],
		[Vector3( 1.18 * flip * w_sc, 3.18 + h_off,  0.22), Vector3(0.96 * w_sc, 0.78, 0.90), r_top,  2.0],
		[Vector3( 0.04 * flip,        3.24 + h_off, -0.84), Vector3(1.02 * w_sc, 0.80, 0.92), r_deep, 3.3],
		[Vector3(-0.66 * flip * w_sc, 3.86 + h_off,  0.18), Vector3(0.92 * w_sc, 0.74, 0.86), r_top,  4.6],
		[Vector3( 0.68 * flip * w_sc, 3.92 + h_off,  0.12), Vector3(0.90 * w_sc, 0.74, 0.84), r_top,  5.9],
		[Vector3( 0.00,               4.34 + h_off, -0.08), Vector3(1.04 * w_sc, 0.72, 0.94), r_top,  7.2],
	]
	for pf in puffs:
		var pc: Vector3 = pf[0] as Vector3
		var pr: Vector3 = pf[1] as Vector3
		var pramp: String = String(pf[2])
		var pph: float = float(pf[3])
		Plant3D.add_foliage_puff(sctx, pc, pr, pramp, Vector3.ZERO, 4, 7, 0.09, pph, 0.80, "foliage")
		if snow and pc.y >= 4.1:
			_add_snow_cap(sctx, pc, pr, pph + 0.4)


static func _build_island_palm(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, flip: float) -> void:
	## Arching Beach Coconut Palm: gracefully curved ribbed sandy-tan trunk + 10 lush sweeping evergreen fronds!
	for part in PALM_PARTS:
		sculpt_palm_part(sctx, r_top, r_mid, r_deep, flip, part)


const PALM_PARTS := 11 # Trunk and rosette, six lower fronds, four upper fronds.


static func _add_palm_trunk(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, flip: float) -> void:
	_add_rooted_trunk_base(sctx, 0.35, "wood_oak", 3, 0.3 * flip, 0.56)
	var tr_pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.24 * flip, 1.38, 0.08),
		Vector3(0.56 * flip, 2.86, 0.16),
		Vector3(0.76 * flip, 4.26, 0.18),
		Vector3(0.64 * flip, 5.26, 0.14),
	]
	Sculpt.add_tube_path(sctx, tr_pts, [0.35, 0.28, 0.24, 0.20, 0.17], "wood_oak", 6, 3, false, true, Vector2.ONE, "palette")
	# Exact trunk-centered palm bark ring bands (interpolated right along tr_pts — zero detached nubs!)
	var ring_segs: Array[Array] = [
		[tr_pts[0].lerp(tr_pts[1], 0.55), 0.315, -9.0],
		[tr_pts[1].lerp(tr_pts[2], 0.35), 0.268, -11.0],
		[tr_pts[1].lerp(tr_pts[2], 0.85), 0.246, -10.0],
		[tr_pts[2].lerp(tr_pts[3], 0.48), 0.220, -6.0],
		[tr_pts[3].lerp(tr_pts[4], 0.38), 0.188,  6.0],
	]
	for rs in ring_segs:
		var rp: Vector3 = rs[0] as Vector3
		var rr: float = float(rs[1])
		var rz: float = float(rs[2]) * flip
		Plant3D.add_lathe(sctx, rp, [
			Vector2(rr * 0.96, 0.0), Vector2(rr * 1.10, 0.055), Vector2(rr * 0.96, 0.11)
		], "wood_cedar", 6, Vector3(0.0, 0.0, rz), 0, 0.0, "palette", false, false)

	var crown := Vector3(0.64 * flip, 5.20, 0.14)
	# Cozy rounded central crown rosette (uses resolved evergreen ramps so autumn never yellows palms!)
	Plant3D.add_foliage_puff(sctx, crown + Vector3(0.0, 0.16, 0.0), Vector3(0.72, 0.38, 0.70), r_top, Vector3.ZERO, 4, 6, 0.07, 0.5, 0.76, "foliage")
	Plant3D.add_foliage_puff(sctx, crown + Vector3(0.0, -0.04, 0.0), Vector3(0.60, 0.30, 0.60), r_mid, Vector3.ZERO, 4, 6, 0.06, 1.8, 0.74, "foliage")


static func sculpt_palm_part(sctx: Sculpt.SculptCtx, r_top: String, r_mid: String, r_deep: String, flip: float, part: int) -> void:
	if part == 0:
		_add_palm_trunk(sctx, r_top, r_mid, flip)
		return
	var crown := Vector3(0.64 * flip, 5.20, 0.14)
	# Lower sweeping ring of 6 graceful arching palm fronds
	if part <= 6:
		var fi := part - 1
		var ang: float = 0.24 * flip + TAU * float(fi) / 6.0
		var dir_xz := Vector3(cos(ang), 0.0, sin(ang))
		var yaw_d: float = rad_to_deg(-ang)
		var ramp_mid: String = r_mid if (fi % 2 == 0) else r_deep
		var ramp_hi: String = r_top if (fi % 2 == 0) else r_mid
		var frond_len: float = 2.28 if (fi % 2 == 0) else 2.08
		var lobe_specs: Array[Array] = [
			[0.18,  0.22, 0.74, 0.21, 0.44,  18.0, ramp_hi],
			[0.44,  0.22, 0.80, 0.22, 0.46,  -2.0, ramp_hi],
			[0.68,  0.00, 0.74, 0.20, 0.40, -24.0, ramp_mid],
			[0.88, -0.34, 0.56, 0.19, 0.30, -40.0, r_deep],
		]
		for li in range(lobe_specs.size()):
			var ls: Array = lobe_specs[li]
			var frac: float = float(ls[0])
			var dy: float = float(ls[1])
			var lp := crown + dir_xz * (frond_len * frac) + Vector3(0.0, dy, 0.0)
			var lrad := Vector3(float(ls[2]), float(ls[3]), float(ls[4]))
			var pitch_z: float = float(ls[5])
			Plant3D.add_foliage_puff(sctx, lp, lrad, String(ls[6]), Vector3(0.0, yaw_d, pitch_z), 3, 5, 0.05, float(fi * 7 + li) * 1.3, 0.78, "foliage")

	# Upper sunlit crown ring of 4 graceful rounded arching fronds
	else:
		var ui := part - 7
		var ang_u: float = 0.68 * flip + TAU * float(ui) / 4.0
		var dir_u := Vector3(cos(ang_u), 0.0, sin(ang_u))
		var yaw_u: float = rad_to_deg(-ang_u)
		var u_len: float = 1.62 if (ui % 2 == 0) else 1.46
		var u_lobes: Array[Array] = [
			[0.22, 0.40, 0.66, 0.21, 0.42,  22.0, r_top],
			[0.54, 0.48, 0.68, 0.20, 0.42,  -2.0, r_top],
			[0.84, 0.28, 0.52, 0.18, 0.30, -24.0, r_mid],
		]
		for uli in range(u_lobes.size()):
			var uls: Array = u_lobes[uli]
			var up := crown + dir_u * (u_len * float(uls[0])) + Vector3(0.0, float(uls[1]), 0.0)
			var urad := Vector3(float(uls[2]), float(uls[3]), float(uls[4]))
			Plant3D.add_foliage_puff(sctx, up, urad, String(uls[6]), Vector3(0.0, yaw_u, float(uls[5])), 3, 5, 0.05, float(ui * 5 + uli) * 1.7 + 12.0, 0.78, "foliage")
