extends RefCounted
class_name IsleCritterBug3D
## MaiValley 3D Procedural Bug & Ambient Songbird Model Forge.
## Builds genuine sculpted low-poly 3D ArrayMeshes (zero BoxMesh, zero pure black) using
## IsleCritter3DSculpt + UgcProceduralAssetBuilder.BuildCtx + ValleyCatalog 39x5 palette ramps
## with articulated LeftWingPivot / RightWingPivot / HeadPivot for smooth live 3D motion!
## All models face +Z (head at +Z, tail at -Z, up +Y, grounded at y=0 for terrestrial species).

const S = preload("res://scripts/isle/world/isle_critter_3d_sculpt.gd")

static var _rig_cache: Dictionary = {} # cache_key -> Dictionary of ArrayMeshes & pivot offsets
const MAX_RIG_CACHE: int = 128


static func clear_cache() -> void:
	_rig_cache.clear()


static func _world_scale_for(species_id: String) -> float:
	match species_id:
		"bug_atlas_moth", "bug_queen_alexandra":
			return 0.64
		"bug_banded_dragonfly":
			return 0.60
		"bug_golden_stag", "bug_rainbow_stag", "bug_horned_dynastid", "bug_tarantula":
			return 0.52
		"bug_darner_dragonfly", "bug_red_dragonfly", "bug_tiger_butterfly", "bug_peacock_butterfly", "bug_emperor_butterfly", "bug_monarch_butterfly", "bug_paper_kite", "bug_mantis", "bug_orchid_mantis", "bug_citrus_longhorned":
			return 0.44
		"bug_sea_breeze_swallowtail":
			return 0.48
		"bug_reed_katydid", "bug_palm_weevil":
			return 0.42
		"bug_coral_tiger_beetle", "bug_dune_cicada":
			return 0.40
		"bug_common_butterfly", "bug_yellow_butterfly", "bug_brown_cicada", "bug_evening_cicada", "bug_jewel_beetle", "bug_cricket", "bug_bell_cricket", "bug_lake_damselfly":
			return 0.38
		"bug_lotus_skipper":
			return 0.36
		"bug_mist_firefly":
			return 0.34
		"bug_honeybee", "bug_wasp", "bug_ladybug", "bug_firefly", "bug_snail", "bug_pill_bug":
			return 0.32
		"ambient_songbird_robin", "ambient_songbird_bluebird", "ambient_songbird_sparrow", "ambient_songbird_owl":
			return 0.40
		_:
			if species_id.begins_with("bug_ambient_butterfly"):
				return 0.36
			if species_id.begins_with("bug_ambient_skimmer"):
				return 0.42
			return 0.40


static func _mirror_poly_x(poly: Array) -> Array:
	var out: Array = []
	for pv in poly:
		var v := pv as Vector2
		out.append(Vector2(-v.x, v.y))
	return out


static func _build_butterfly_or_moth_spec(bug_id: String, cat: ValleyCatalog) -> Dictionary:
	var is_moth := (bug_id == "bug_atlas_moth")
	var is_birdwing := (bug_id == "bug_queen_alexandra")
	var is_sea_swallow := (bug_id == "bug_sea_breeze_swallowtail")
	var is_swallow := (bug_id in ["bug_tiger_butterfly", "bug_peacock_butterfly", "bug_sea_breeze_swallowtail"])
	var is_skipper := (bug_id == "bug_lotus_skipper")
	var is_emperor := (bug_id == "bug_emperor_butterfly")
	var is_monarch := (bug_id == "bug_monarch_butterfly")
	var is_paper := (bug_id == "bug_paper_kite")
	var is_common := (bug_id == "bug_common_butterfly")
	var is_yellow := (bug_id == "bug_yellow_butterfly")
	# Monarch wings need a stable raster footprint at the native 16 px/m view.
	# Their previous 0.026/0.024 m plates collapsed to subpixel edge strips
	# after the species scale and the outline post pass were applied.
	var fore_wing_thickness := 0.046 if is_monarch else 0.026
	var hind_wing_thickness := 0.040 if is_monarch else 0.024

	var wing_r := "fabric_cream"
	var mark_r := "outline"
	var accent_r := "fabric_ochre"
	var body_r := "wood_dark" if is_moth else ("wood_oak" if is_skipper else ("fabric_navy" if is_sea_swallow else "outline"))
	if is_common:
		wing_r = "fabric_cream"; mark_r = "iron_dark"; accent_r = "iron_dark"
	elif is_yellow:
		wing_r = "wall_butter"; mark_r = "wood_oak"; accent_r = "fabric_ochre"
	elif bug_id == "bug_tiger_butterfly":
		wing_r = "fabric_ochre"; mark_r = "outline"; accent_r = "sky_water"
	elif bug_id == "bug_peacock_butterfly":
		wing_r = "foliage_pine"; mark_r = "fabric_teal"; accent_r = "wall_blush"
	elif is_sea_swallow:
		wing_r = "sky_water"; mark_r = "fabric_navy"; accent_r = "fabric_teal"
	elif is_skipper:
		wing_r = "wall_blush"; mark_r = "wood_cedar"; accent_r = "fabric_ochre"
	elif is_emperor:
		wing_r = "fabric_navy"; mark_r = "sky_water"; accent_r = "outline"
	elif is_monarch:
		wing_r = "fabric_coral"; mark_r = "outline"; accent_r = "fabric_cream"
	elif is_paper:
		wing_r = "wall_cream"; mark_r = "iron_dark"; accent_r = "iron_dark"
	elif is_birdwing:
		wing_r = "fabric_teal"; mark_r = "brass_gold"; accent_r = "outline"
	elif is_moth:
		wing_r = "terracotta_pot"; mark_r = "fabric_cream"; accent_r = "roof_berry_red"
	elif bug_id == "bug_ambient_butterfly_0":
		wing_r = "fabric_ochre"; mark_r = "fabric_cream"; accent_r = "wood_cedar"
	elif bug_id == "bug_ambient_butterfly_1":
		wing_r = "wall_blush"; mark_r = "fabric_coral"; accent_r = "fabric_cream"
	elif bug_id == "bug_ambient_butterfly_2":
		wing_r = "sky_water"; mark_r = "fabric_teal"; accent_r = "fabric_cream"

	# 1. Sculpted 3D Body (slender thorax/abdomen + head + eyes + gracefully curved antennae!)
	var bctx := S.SculptCtx.new(cat)
	var br := 0.105 if is_moth else (0.088 if is_skipper else 0.068)
	S.add_tube_path(bctx, [
		Vector3(0.0, 0.24, -0.34),
		Vector3(0.0, 0.26, -0.14),
		Vector3(0.0, 0.28, 0.08),
		Vector3(0.0, 0.29, 0.24),
	], [br * 0.45, br * 0.85, br * 1.15, br * 0.85], body_r, 8, 2)
	if is_moth:
		# Plush cream furry moth collar
		S.add_ellipsoid(bctx, Vector3(0.0, 0.30, 0.14), Vector3(0.11, 0.09, 0.09), "fabric_cream", Vector3.ZERO, 6, 10)
	elif is_skipper:
		# Fuzzy golden-blush lotus skipper thorax tuft
		S.add_ellipsoid(bctx, Vector3(0.0, 0.30, 0.12), Vector3(0.10, 0.085, 0.095), "fabric_ochre", Vector3.ZERO, 6, 10)
	var eye_x := 0.072 if is_skipper else 0.055
	S.add_eye(bctx, Vector3(eye_x, 0.31, 0.27), 0.034 if is_skipper else 0.032, Vector3(0.5, 0.2, 0.8), "fabric_cream", "outline", false)
	S.add_eye(bctx, Vector3(-eye_x, 0.31, 0.27), 0.034 if is_skipper else 0.032, Vector3(-0.5, 0.2, 0.8), "fabric_cream", "outline", false)
	# Sweeping curved antennae (feathered golden antennae on Atlas Moth, hooked tips on Lotus Skipper!)
	for side in [-1.0, 1.0]:
		var ar0 := 0.030 if is_moth else 0.014
		var ar1 := 0.018 if is_moth else (0.015 if is_skipper else 0.010)
		S.add_tube_path(bctx, [
			Vector3(side * 0.035, 0.31, 0.26),
			Vector3(side * 0.12, 0.40, 0.38),
			Vector3(side * (0.24 if is_skipper else 0.20), 0.44, 0.46 if is_skipper else 0.48),
		], [ar0, ar0 * 0.85, ar1], "fabric_ochre" if (is_moth or is_skipper) else body_r, 5, 2)

	# 2. Sculpted Left & Right Wing Meshes (in local space with hinge at x=0!)
	var fw_l: Array = []
	var hw_l: Array = []
	if is_moth:
		# Iconic hooked snake-head Atlas Moth forewing + lush rounded hindwing!
		fw_l = [
			Vector2(0.02, 0.16), Vector2(0.32, 0.42), Vector2(0.76, 0.48),
			Vector2(0.88, 0.34), Vector2(0.72, 0.18), Vector2(0.60, -0.02), Vector2(0.02, -0.06),
		]
		hw_l = [
			Vector2(0.02, -0.02), Vector2(0.54, -0.04), Vector2(0.56, -0.34),
			Vector2(0.32, -0.48), Vector2(0.08, -0.36), Vector2(0.02, -0.18),
		]
	elif is_birdwing:
		# Dramatic long swept pointed Queen Alexandra's Birdwing forewing!
		fw_l = [
			Vector2(0.02, 0.14), Vector2(0.42, 0.42), Vector2(0.88, 0.40),
			Vector2(0.70, 0.06), Vector2(0.02, -0.04),
		]
		hw_l = [
			Vector2(0.02, -0.02), Vector2(0.50, -0.04), Vector2(0.46, -0.34),
			Vector2(0.18, -0.42), Vector2(0.02, -0.18),
		]
	elif is_skipper:
		# Compact dart-shaped triangular skipper forewing + snug rounded lotus-petal hindwing!
		fw_l = [
			Vector2(0.02, 0.14), Vector2(0.28, 0.38), Vector2(0.60, 0.34),
			Vector2(0.48, 0.04), Vector2(0.02, -0.02),
		]
		hw_l = [
			Vector2(0.02, -0.02), Vector2(0.42, -0.06), Vector2(0.38, -0.28),
			Vector2(0.16, -0.36), Vector2(0.02, -0.18),
		]
	elif is_swallow:
		# Authentic Swallowtail with graceful hindwing tail streamer!
		fw_l = [
			Vector2(0.02, 0.14), Vector2(0.34, 0.44), Vector2(0.70, 0.36),
			Vector2(0.60, 0.02), Vector2(0.02, -0.04),
		]
		hw_l = [
			Vector2(0.02, -0.02), Vector2(0.52, -0.04), Vector2(0.46, -0.30),
			Vector2(0.34, -0.56), Vector2(0.24, -0.54), Vector2(0.26, -0.36),
			Vector2(0.08, -0.34), Vector2(0.02, -0.16),
		]
	else:
		# Classic scalloped garden butterfly forewing & hindwing
		fw_l = [
			Vector2(0.02, 0.14), Vector2(0.32, 0.42), Vector2(0.68, 0.34),
			Vector2(0.60, 0.02), Vector2(0.02, -0.04),
		]
		hw_l = [
			Vector2(0.02, -0.02), Vector2(0.50, -0.04), Vector2(0.46, -0.34),
			Vector2(0.20, -0.42), Vector2(0.02, -0.20),
		]

	var build_wing := func(sign_x: float) -> ArrayMesh:
		var wctx := S.SculptCtx.new(cat)
		var fw := fw_l if sign_x > 0.0 else _mirror_poly_x(fw_l)
		var hw := hw_l if sign_x > 0.0 else _mirror_poly_x(hw_l)
		var xf_f := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.010, 0.0))
		var xf_h := Transform3D(Basis.IDENTITY, Vector3(0.0, -0.010, 0.0))
		var hw_smooth: int = 0 if is_swallow else 1
		S.add_wing_plate(wctx, hw, hind_wing_thickness, wing_r, xf_h, 0.014, "palette", hw_smooth)
		S.add_wing_plate(wctx, fw, fore_wing_thickness, wing_r, xf_f, 0.020, "palette", 1)

		var mk := func(pts_l: Array, ramp_m: String, on_fore: bool = true, slot_m: String = "palette") -> void:
			var pts := pts_l if sign_x > 0.0 else _mirror_poly_x(pts_l)
			if on_fore:
				S.add_wing_mark(wctx, pts, fore_wing_thickness, ramp_m, xf_f, slot_m, fw, fore_wing_thickness, 0.020, 1)
			else:
				S.add_wing_mark(wctx, pts, hind_wing_thickness, ramp_m, xf_h, slot_m, hw, hind_wing_thickness, 0.014, hw_smooth)

		if is_common:
			mk.call([Vector2(0.48, 0.36), Vector2(0.68, 0.34), Vector2(0.64, 0.18), Vector2(0.50, 0.24)], mark_r, true)
			mk.call([Vector2(0.30, 0.16), Vector2(0.40, 0.16), Vector2(0.40, 0.08), Vector2(0.30, 0.08)], mark_r, true)
		elif is_yellow:
			mk.call([Vector2(0.50, 0.34), Vector2(0.68, 0.32), Vector2(0.62, 0.08), Vector2(0.52, 0.12)], mark_r, true)
			mk.call([Vector2(0.20, -0.16), Vector2(0.34, -0.16), Vector2(0.34, -0.28), Vector2(0.20, -0.28)], accent_r, false)
		elif bug_id == "bug_tiger_butterfly":
			mk.call([Vector2(0.18, 0.28), Vector2(0.26, 0.34), Vector2(0.24, 0.04), Vector2(0.16, 0.04)], mark_r, true)
			mk.call([Vector2(0.38, 0.38), Vector2(0.46, 0.38), Vector2(0.42, 0.06), Vector2(0.34, 0.06)], mark_r, true)
			mk.call([Vector2(0.56, 0.36), Vector2(0.68, 0.34), Vector2(0.60, 0.04), Vector2(0.52, 0.06)], mark_r, true)
			mk.call([Vector2(0.24, -0.22), Vector2(0.38, -0.22), Vector2(0.36, -0.34), Vector2(0.22, -0.32)], accent_r, false)
		elif bug_id == "bug_peacock_butterfly":
			mk.call([Vector2(0.16, 0.26), Vector2(0.54, 0.30), Vector2(0.48, 0.08), Vector2(0.16, 0.04)], mark_r, true)
			mk.call([Vector2(0.14, -0.12), Vector2(0.40, -0.12), Vector2(0.34, -0.30), Vector2(0.14, -0.26)], mark_r, false)
			mk.call([Vector2(0.26, -0.24), Vector2(0.36, -0.24), Vector2(0.34, -0.34), Vector2(0.24, -0.32)], accent_r, false)
		elif is_sea_swallow:
			# Sea Breeze Swallowtail: coastal navy border + sea-teal shimmer sash + warm coral-gold tail ocellus!
			mk.call([Vector2(0.50, 0.38), Vector2(0.68, 0.34), Vector2(0.58, 0.04), Vector2(0.46, 0.08)], mark_r, true)
			mk.call([Vector2(0.14, 0.24), Vector2(0.44, 0.30), Vector2(0.40, 0.12), Vector2(0.14, 0.08)], accent_r, true)
			mk.call([Vector2(0.12, -0.08), Vector2(0.42, -0.10), Vector2(0.36, -0.28), Vector2(0.12, -0.24)], accent_r, false)
			mk.call([Vector2(0.24, -0.24), Vector2(0.36, -0.24), Vector2(0.34, -0.34), Vector2(0.22, -0.32)], "fabric_coral", false)
			mk.call([Vector2(0.54, 0.28), Vector2(0.62, 0.26), Vector2(0.60, 0.18), Vector2(0.52, 0.20)], "wall_butter", true)
		elif is_skipper:
			# Lotus Skipper: rich cedar outer rim + honey-ochre chevron + crisp lotus-cream pearl spots!
			mk.call([Vector2(0.38, 0.34), Vector2(0.58, 0.32), Vector2(0.46, 0.06), Vector2(0.34, 0.10)], mark_r, true)
			mk.call([Vector2(0.14, 0.22), Vector2(0.34, 0.26), Vector2(0.30, 0.10), Vector2(0.14, 0.08)], accent_r, true)
			mk.call([Vector2(0.28, 0.24), Vector2(0.38, 0.24), Vector2(0.36, 0.16), Vector2(0.26, 0.16)], "fabric_cream", true)
			mk.call([Vector2(0.12, -0.10), Vector2(0.36, -0.12), Vector2(0.30, -0.28), Vector2(0.12, -0.26)], accent_r, false)
			mk.call([Vector2(0.20, -0.18), Vector2(0.30, -0.18), Vector2(0.28, -0.26), Vector2(0.18, -0.24)], "fabric_cream", false)
		elif is_emperor:
			mk.call([Vector2(0.10, 0.24), Vector2(0.46, 0.32), Vector2(0.44, 0.06), Vector2(0.10, 0.02)], mark_r, true)
			mk.call([Vector2(0.52, 0.36), Vector2(0.68, 0.34), Vector2(0.60, 0.02), Vector2(0.48, 0.04)], accent_r, true)
			mk.call([Vector2(0.10, -0.06), Vector2(0.38, -0.08), Vector2(0.34, -0.30), Vector2(0.10, -0.24)], mark_r, false)
		elif is_monarch:
			mk.call([Vector2(0.52, 0.36), Vector2(0.68, 0.34), Vector2(0.60, 0.02), Vector2(0.48, 0.04)], mark_r, true)
			mk.call([Vector2(0.08, 0.16), Vector2(0.54, 0.26), Vector2(0.52, 0.20), Vector2(0.08, 0.10)], mark_r, true)
			mk.call([Vector2(0.56, 0.28), Vector2(0.63, 0.27), Vector2(0.62, 0.21), Vector2(0.55, 0.22)], accent_r, true)
			mk.call([Vector2(0.12, -0.30), Vector2(0.44, -0.30), Vector2(0.38, -0.40), Vector2(0.16, -0.38)], mark_r, false)
		elif is_paper:
			mk.call([Vector2(0.24, 0.26), Vector2(0.36, 0.28), Vector2(0.34, 0.18), Vector2(0.24, 0.18)], mark_r, true)
			mk.call([Vector2(0.48, 0.32), Vector2(0.64, 0.32), Vector2(0.60, 0.18), Vector2(0.48, 0.20)], mark_r, true)
			mk.call([Vector2(0.22, -0.18), Vector2(0.36, -0.18), Vector2(0.34, -0.30), Vector2(0.22, -0.28)], mark_r, false)
		elif is_birdwing:
			mk.call([Vector2(0.08, 0.20), Vector2(0.76, 0.36), Vector2(0.72, 0.26), Vector2(0.08, 0.12)], accent_r, true)
			mk.call([Vector2(0.12, -0.08), Vector2(0.42, -0.10), Vector2(0.38, -0.32), Vector2(0.14, -0.30)], mark_r, false)
		elif is_moth:
			mk.call([Vector2(0.16, 0.28), Vector2(0.58, 0.16), Vector2(0.54, 0.08), Vector2(0.14, 0.18)], mark_r, true)
			mk.call([Vector2(0.34, 0.30), Vector2(0.48, 0.32), Vector2(0.44, 0.20)], "window_day", true, "glass")
			mk.call([Vector2(0.68, 0.42), Vector2(0.84, 0.38), Vector2(0.78, 0.28), Vector2(0.66, 0.32)], accent_r, true)
			mk.call([Vector2(0.22, -0.14), Vector2(0.36, -0.16), Vector2(0.30, -0.28)], "window_day", false, "glass")
		else:
			mk.call([Vector2(0.26, 0.28), Vector2(0.48, 0.26), Vector2(0.44, 0.10), Vector2(0.24, 0.12)], mark_r, true)
			mk.call([Vector2(0.18, -0.14), Vector2(0.38, -0.16), Vector2(0.34, -0.30), Vector2(0.18, -0.26)], accent_r, false)
		return wctx.commit_mesh()

	return {
		"body": bctx.commit_mesh(),
		"wing_l": build_wing.call(1.0),
		"wing_r": build_wing.call(-1.0),
		"wing_l_pos": Vector3(0.04, 0.29, 0.06),
		"wing_r_pos": Vector3(-0.04, 0.29, 0.06),
		"default_wing_deg": 48.0 if is_skipper else 40.0,
		"default_pitch_deg": -16.0,
		"kind": "butterfly",
		"scale": _world_scale_for(bug_id),
	}


static func _build_dragonfly_spec(bug_id: String, cat: ValleyCatalog) -> Dictionary:
	var is_damselfly := (bug_id == "bug_lake_damselfly")
	var is_banded := (bug_id == "bug_banded_dragonfly")
	var is_red := (bug_id == "bug_red_dragonfly")
	var is_darner := (bug_id == "bug_darner_dragonfly")
	# Banded Dragonfly wings otherwise project below one native pixel in
	# profile and become isolated outline dots. Keep the other dragonflies'
	# silhouettes unchanged.
	var dragonfly_wing_thickness := 0.050 if is_banded else (0.018 if is_damselfly else 0.020)

	var thor_r := "fabric_teal" if is_damselfly else ("outline" if is_banded else ("roof_berry_red" if is_red else ("roof_moss_green" if is_darner else "fabric_teal")))
	var tail_r := "sky_water" if is_damselfly else ("outline" if is_banded else ("roof_berry_red" if is_red else "sky_water"))
	var stripe_r := "fabric_navy" if is_damselfly else ("fabric_ochre" if is_banded else ("fabric_coral" if is_red else "fabric_navy"))
	var eye_r := "sky_water" if is_damselfly else ("foliage_meadow" if is_banded else ("fabric_coral" if is_red else "fabric_teal"))

	var bctx := S.SculptCtx.new(cat)
	# Long sleek tapered segmented abdomen stretching cleanly along -Z (extra needle-thin on Lake Damselfly)!
	var tail_rads: Array = [0.028, 0.034, 0.040, 0.052] if is_damselfly else [0.048, 0.060, 0.068, 0.080]
	S.add_tube_path(bctx, [
		Vector3(0.0, 0.27, -0.82 if is_damselfly else -0.78),
		Vector3(0.0, 0.28, -0.48 if is_damselfly else -0.46),
		Vector3(0.0, 0.29, -0.16),
		Vector3(0.0, 0.30, 0.06),
	], tail_rads, tail_r, 8, 3, true, true, Vector2.ONE, "palette", stripe_r, 1)
	# Compact muscular thorax + tiny tucked legs
	var thor_sz := Vector3(0.082, 0.086, 0.115) if is_damselfly else Vector3(0.11, 0.11, 0.14)
	S.add_ellipsoid(bctx, Vector3(0.0, 0.31, 0.16), thor_sz, thor_r, Vector3.ZERO, 7, 10)
	if is_banded:
		S.add_spot_dome(bctx, Vector3(0.0, 0.41, 0.16), Vector3.UP, 0.065, 0.025, "fabric_ochre")
	elif is_damselfly:
		S.add_spot_dome(bctx, Vector3(0.0, 0.39, 0.16), Vector3.UP, 0.048, 0.020, "wall_sky")
	for side in [-1.0, 1.0]:
		for lz in [0.10, 0.18, 0.24]:
			S.add_tube_path(bctx, [
				Vector3(side * (0.045 if is_damselfly else 0.06), 0.23, lz),
				Vector3(side * 0.10, 0.14, lz + 0.05),
				Vector3(side * 0.075, 0.10, lz + 0.12),
			], [0.012 if is_damselfly else 0.015, 0.010 if is_damselfly else 0.012, 0.007 if is_damselfly else 0.008], "fabric_navy" if is_damselfly else "outline", 5)
	# Iconic giant twin compound eyes (widely spaced hammer-head eyes on Lake Damselfly!)
	if is_damselfly:
		S.add_ellipsoid(bctx, Vector3(0.0, 0.32, 0.30), Vector3(0.085, 0.048, 0.048), "fabric_teal", Vector3.ZERO, 6, 8)
		S.add_ellipsoid(bctx, Vector3(0.090, 0.33, 0.31), Vector3(0.055, 0.060, 0.056), eye_r, Vector3.ZERO, 7, 10)
		S.add_ellipsoid(bctx, Vector3(-0.090, 0.33, 0.31), Vector3(0.055, 0.060, 0.056), eye_r, Vector3.ZERO, 7, 10)
		S.add_spot_dome(bctx, Vector3(0.112, 0.36, 0.34), Vector3(0.4, 0.5, 0.7), 0.020, 0.010, "fabric_cream")
		S.add_spot_dome(bctx, Vector3(-0.112, 0.36, 0.34), Vector3(-0.4, 0.5, 0.7), 0.020, 0.010, "fabric_cream")
	else:
		S.add_ellipsoid(bctx, Vector3(0.065, 0.33, 0.33), Vector3(0.078, 0.086, 0.082), eye_r, Vector3.ZERO, 7, 10)
		S.add_ellipsoid(bctx, Vector3(-0.065, 0.33, 0.33), Vector3(0.078, 0.086, 0.082), eye_r, Vector3.ZERO, 7, 10)
		S.add_spot_dome(bctx, Vector3(0.095, 0.37, 0.37), Vector3(0.4, 0.5, 0.7), 0.024, 0.012, "fabric_cream")
		S.add_spot_dome(bctx, Vector3(-0.095, 0.37, 0.37), Vector3(-0.4, 0.5, 0.7), 0.024, 0.012, "fabric_cream")

	# Sculpted translucent twin wings (graceful narrow paddle wings on Lake Damselfly!)
	var build_df_wing := func(sign_x: float) -> ArrayMesh:
		var wctx := S.SculptCtx.new(cat)
		var fw: Array = [Vector2(0.02, 0.06), Vector2(0.34, 0.12), Vector2(0.72, 0.09), Vector2(0.68, 0.00), Vector2(0.02, 0.01)] if is_damselfly else [Vector2(0.02, 0.08), Vector2(0.44, 0.16), Vector2(0.84, 0.12), Vector2(0.76, 0.01), Vector2(0.02, 0.00)]
		var hw: Array = [Vector2(0.02, -0.02), Vector2(0.32, -0.04), Vector2(0.64, -0.10), Vector2(0.56, -0.17), Vector2(0.02, -0.06)] if is_damselfly else [Vector2(0.02, -0.02), Vector2(0.40, -0.04), Vector2(0.72, -0.14), Vector2(0.56, -0.22), Vector2(0.02, -0.10)]
		if sign_x < 0.0:
			fw = _mirror_poly_x(fw)
			hw = _mirror_poly_x(hw)
		var wing_ramp := "wall_sky" if is_damselfly else "sky_water"
		S.add_wing_plate(wctx, fw, dragonfly_wing_thickness, wing_ramp, Transform3D(Basis.IDENTITY, Vector3(0, 0.014, 0.04)), 0.008, "palette", 1)
		S.add_wing_plate(wctx, hw, dragonfly_wing_thickness, wing_ramp, Transform3D(Basis.IDENTITY, Vector3(0, -0.006, -0.04)), 0.008, "palette", 1)
		# Crisp leading-edge vein rib
		S.add_tube_path(wctx, [Vector3(sign_x * 0.02, 0.018, 0.08 if is_damselfly else 0.10), Vector3(sign_x * (0.68 if is_damselfly else 0.76), 0.018, 0.11 if is_damselfly else 0.15)], [0.009, 0.006], "fabric_teal" if is_damselfly else "roof_slate_blue", 4)
		return wctx.commit_mesh()

	return {
		"body": bctx.commit_mesh(),
		"wing_l": build_df_wing.call(1.0),
		"wing_r": build_df_wing.call(-1.0),
		"wing_l_pos": Vector3(0.055 if is_damselfly else 0.07, 0.37 if is_damselfly else 0.38, 0.16),
		"wing_r_pos": Vector3(-0.055 if is_damselfly else -0.07, 0.37 if is_damselfly else 0.38, 0.16),
		"default_wing_deg": 28.0 if is_damselfly else 10.0,
		"default_wing_yaw_deg": -14.0 if is_damselfly else 0.0,
		"kind": "dragonfly",
		"scale": _world_scale_for(bug_id),
	}


static func _build_bee_or_wasp_spec(bug_id: String, cat: ValleyCatalog) -> Dictionary:
	var is_wasp := (bug_id == "bug_wasp")
	var bctx := S.SculptCtx.new(cat)

	if is_wasp:
		# Sharp predatory wasp silhouette: tapered curved striped abdomen + pinched waist + dangling yellow hind legs!
		S.add_tube_path(bctx, [
			Vector3(0.0, 0.16, -0.52),
			Vector3(0.0, 0.24, -0.34),
			Vector3(0.0, 0.31, -0.16),
			Vector3(0.0, 0.31, -0.02),
		], [0.014, 0.105, 0.125, 0.042], "fabric_ochre", 8, 2, true, true, Vector2.ONE, "palette", "outline", 1)
		S.add_ellipsoid(bctx, Vector3(0.0, 0.32, 0.12), Vector3(0.115, 0.115, 0.14), "outline", Vector3.ZERO, 7, 10)
		S.add_spot_dome(bctx, Vector3(0.0, 0.42, 0.13), Vector3.UP, 0.075, 0.03, "fabric_ochre")
		S.add_ellipsoid(bctx, Vector3(0.0, 0.31, 0.30), Vector3(0.095, 0.105, 0.088), "fabric_ochre", Vector3(12.0, 0.0, 0.0), 6, 10)
		for side in [-1.0, 1.0]:
			S.add_tube_path(bctx, [Vector3(side * 0.08, 0.23, 0.08), Vector3(side * 0.14, 0.08, -0.08), Vector3(side * 0.16, 0.02, -0.26)], [0.020, 0.015, 0.010], "fabric_ochre", 5)
			S.add_tube_path(bctx, [Vector3(side * 0.08, 0.23, 0.16), Vector3(side * 0.12, 0.10, 0.18)], [0.018, 0.010], "outline", 5)
	else:
		# Adorable plump fuzzy striped Honeybee!
		S.add_tube_path(bctx, [
			Vector3(0.0, 0.24, -0.44),
			Vector3(0.0, 0.27, -0.28),
			Vector3(0.0, 0.29, -0.10),
			Vector3(0.0, 0.30, 0.04),
		], [0.022, 0.145, 0.165, 0.125], "fabric_ochre", 10, 2, true, true, Vector2.ONE, "palette", "outline", 1)
		S.add_ellipsoid(bctx, Vector3(0.0, 0.31, 0.14), Vector3(0.145, 0.145, 0.145), "wood_cedar", Vector3.ZERO, 7, 10)
		S.add_ellipsoid(bctx, Vector3(0.0, 0.30, 0.30), Vector3(0.115, 0.112, 0.105), "outline", Vector3.ZERO, 6, 10)
		for side in [-1.0, 1.0]:
			for lz in [0.06, 0.15, 0.22]:
				S.add_tube_path(bctx, [Vector3(side * 0.09, 0.20, lz), Vector3(side * 0.13, 0.10, lz + 0.03)], [0.020, 0.012], "outline", 5)

	S.add_eye(bctx, Vector3(0.072, 0.32, 0.36), 0.038, Vector3(0.4, 0.15, 0.9), "fabric_cream", "outline", false)
	S.add_eye(bctx, Vector3(-0.072, 0.32, 0.36), 0.038, Vector3(-0.4, 0.15, 0.9), "fabric_cream", "outline", false)
	for side in [-1.0, 1.0]:
		S.add_tube_path(bctx, [Vector3(side * 0.04, 0.36, 0.37), Vector3(side * 0.10, 0.44, 0.46), Vector3(side * 0.14, 0.42, 0.54)], [0.015, 0.012, 0.009], "outline", 5)

	var build_bw := func(sign_x: float) -> ArrayMesh:
		var wctx := S.SculptCtx.new(cat)
		var wp := [Vector2(0.02, 0.08), Vector2(0.32, 0.16), Vector2(0.56 if is_wasp else 0.46, 0.04), Vector2(0.40, -0.14), Vector2(0.02, -0.06)]
		if sign_x < 0.0:
			wp = _mirror_poly_x(wp)
		S.add_wing_plate(wctx, wp, 0.018, "wall_sky", Transform3D.IDENTITY, 0.008)
		return wctx.commit_mesh()

	return {
		"body": bctx.commit_mesh(),
		"wing_l": build_bw.call(1.0),
		"wing_r": build_bw.call(-1.0),
		"wing_l_pos": Vector3(0.08, 0.42, 0.14),
		"wing_r_pos": Vector3(-0.08, 0.42, 0.14),
		"default_wing_deg": 24.0,
		"kind": "bee",
		"scale": _world_scale_for(bug_id),
	}


static func _build_firefly_spec(bug_id: String, cat: ValleyCatalog) -> Dictionary:
	var is_mist := (bug_id == "bug_mist_firefly")
	var bctx := S.SculptCtx.new(cat)
	# Luminous glowing lantern abdomen (-Z) in emissive glass slot (warm soft lantern tip on Mist Firefly, zero pure black)!
	var lantern_sz := Vector3(0.125, 0.105, 0.175) if is_mist else Vector3(0.115, 0.095, 0.165)
	S.add_ellipsoid(bctx, Vector3(0.0, 0.25, -0.25 if is_mist else -0.24), lantern_sz, "window_night", Vector3.ZERO, 7, 10, 1.0, "glass")
	if is_mist:
		# Warm golden lantern collar band separating misty lake thorax & glowing lantern tip
		S.add_ellipsoid(bctx, Vector3(0.0, 0.26, -0.10), Vector3(0.108, 0.092, 0.055), "fabric_ochre", Vector3.ZERO, 6, 10)
	# Mid-body + pronotum collar + cute head & antennae
	var mid_r := "stone_slate" if is_mist else "iron_dark"
	var collar_r := "fabric_teal" if is_mist else "fabric_coral"
	var head_r := "stone_slate" if is_mist else "outline"
	S.add_ellipsoid(bctx, Vector3(0.0, 0.27, 0.03 if is_mist else 0.02), Vector3(0.11, 0.09, 0.15 if is_mist else 0.16), mid_r, Vector3.ZERO, 6, 10)
	S.add_dome(bctx, Vector3(0.0, 0.26, 0.19), Vector3(0.118 if is_mist else 0.115, 0.098 if is_mist else 0.095, 0.108 if is_mist else 0.105), collar_r, Vector3(8.0, 0.0, 0.0), 5, 10)
	if is_mist:
		S.add_spot_dome(bctx, Vector3(0.0, 0.35, 0.20), Vector3.UP, 0.052, 0.018, "wall_sky")
	S.add_ellipsoid(bctx, Vector3(0.0, 0.27, 0.30), Vector3(0.075, 0.072, 0.072), head_r, Vector3.ZERO, 5, 8)
	S.add_eye(bctx, Vector3(0.055, 0.29, 0.34), 0.028, Vector3(0.4, 0.2, 0.8), "fabric_cream", "outline", false)
	S.add_eye(bctx, Vector3(-0.055, 0.29, 0.34), 0.028, Vector3(-0.4, 0.2, 0.8), "fabric_cream", "outline", false)
	for side in [-1.0, 1.0]:
		S.add_tube_path(bctx, [Vector3(side * 0.03, 0.30, 0.34), Vector3(side * 0.11, 0.38, 0.46)], [0.014, 0.008], "fabric_ochre" if is_mist else "outline", 5)

	var build_fw := func(sign_x: float) -> ArrayMesh:
		var wctx := S.SculptCtx.new(cat)
		var ely: Array = [Vector2(0.02, 0.06), Vector2(0.40 if is_mist else 0.36, -0.02), Vector2(0.44 if is_mist else 0.42, -0.28 if is_mist else -0.26), Vector2(0.16, -0.32), Vector2(0.02, -0.10)]
		var und: Array = [Vector2(0.02, 0.02), Vector2(0.52 if is_mist else 0.48, 0.12 if is_mist else 0.10), Vector2(0.46 if is_mist else 0.42, -0.14), Vector2(0.02, -0.08)]
		if sign_x < 0.0:
			ely = _mirror_poly_x(ely)
			und = _mirror_poly_x(und)
		S.add_wing_plate(wctx, ely, 0.018, "stone_slate" if is_mist else "iron_dark", Transform3D(Basis.IDENTITY, Vector3(0, 0.02, 0)), 0.01)
		S.add_wing_plate(wctx, und, 0.012, "wall_sky", Transform3D(Basis.IDENTITY, Vector3(0, -0.01, 0)), 0.005)
		return wctx.commit_mesh()

	return {
		"body": bctx.commit_mesh(),
		"wing_l": build_fw.call(1.0),
		"wing_r": build_fw.call(-1.0),
		"wing_l_pos": Vector3(0.07, 0.34, 0.10),
		"wing_r_pos": Vector3(-0.07, 0.34, 0.10),
		"default_wing_deg": 24.0 if is_mist else 22.0,
		"kind": "firefly",
		"glow_color": Color("#FFD884") if is_mist else Color("#E8FF7A"),
		"glow_pos": Vector3(0.0, 0.25, -0.27 if is_mist else -0.26),
		"scale": _world_scale_for(bug_id),
	}


static func _build_cicada_spec(bug_id: String, cat: ValleyCatalog) -> Dictionary:
	var is_evening := (bug_id == "bug_evening_cicada")
	var is_dune := (bug_id == "bug_dune_cicada")
	var thor_r := "stone_warm" if is_dune else ("foliage_pine" if is_evening else "wood_oak")
	var body_r := "wood_drift" if is_dune else ("wood_cedar" if is_evening else "wood_dark")
	var wing_r := "wall_cream" if is_dune else ("wall_sky" if is_evening else "stone_warm")
	var eye_r := "brass_gold" if is_dune else ("fabric_ochre" if is_evening else "roof_berry_red")
	var leg_r := "wood_oak" if is_dune else "wood_dark"

	var bctx := S.SculptCtx.new(cat)
	# Stout tapered body + broad hunched thorax + wide blunt head with bulging eyes!
	S.add_ellipsoid(bctx, Vector3(0.0, 0.20, -0.14), Vector3(0.14, 0.12, 0.26), "terracotta_pot" if is_dune else body_r, Vector3(-6.0, 0.0, 0.0), 7, 10, 0.78)
	S.add_ellipsoid(bctx, Vector3(0.0, 0.24, 0.14), Vector3(0.18, 0.14, 0.18), thor_r, Vector3.ZERO, 7, 10, 0.80)
	if is_dune:
		S.add_spot_dome(bctx, Vector3(0.0, 0.36, 0.14), Vector3.UP, 0.075, 0.022, "wall_butter")
	S.add_ellipsoid(bctx, Vector3(0.0, 0.23, 0.30), Vector3(0.17, 0.11, 0.095), body_r, Vector3.ZERO, 6, 10)
	S.add_ellipsoid(bctx, Vector3(0.155, 0.25, 0.32), Vector3(0.055, 0.058, 0.058), eye_r, Vector3.ZERO, 6, 8)
	S.add_ellipsoid(bctx, Vector3(-0.155, 0.25, 0.32), Vector3(0.055, 0.058, 0.058), eye_r, Vector3.ZERO, 6, 8)
	# 6 gripping grounded tree legs
	for side in [-1.0, 1.0]:
		for lz in [-0.04, 0.12, 0.24]:
			S.add_tube_path(bctx, [
				Vector3(side * 0.12, 0.14, lz),
				Vector3(side * 0.24, 0.10, lz + 0.04),
				Vector3(side * 0.28, 0.01, lz + 0.06),
			], [0.024, 0.018, 0.012], leg_r, 5)

	# Roof-folded translucent veined cicada wings hugging snugly backward over flanks!
	var build_cw := func(sign_x: float) -> ArrayMesh:
		var wctx := S.SculptCtx.new(cat)
		var wp := [Vector2(0.01, 0.08), Vector2(0.18, 0.00), Vector2(0.22, -0.34), Vector2(0.10, -0.58), Vector2(0.01, -0.46), Vector2(0.01, -0.08)]
		if sign_x < 0.0:
			wp = _mirror_poly_x(wp)
		S.add_wing_plate(wctx, wp, 0.022, wing_r, Transform3D.IDENTITY, 0.014, "palette", 1)
		var vein_r := "fabric_ochre" if is_dune else ("fabric_teal" if is_evening else "wood_dark")
		S.add_tube_path(wctx, [Vector3(sign_x * 0.03, 0.018, 0.04), Vector3(sign_x * 0.14, 0.018, -0.44)], [0.012, 0.008], vein_r, 4)
		if is_dune:
			S.add_wing_mark(wctx, [Vector2(sign_x * 0.05, -0.14), Vector2(sign_x * 0.16, -0.16), Vector2(sign_x * 0.14, -0.32), Vector2(sign_x * 0.05, -0.28)], 0.024, "wood_drift", Transform3D.IDENTITY, "palette", wp, 0.022, 0.014, 1)
		elif not is_evening:
			S.add_wing_mark(wctx, [Vector2(sign_x * 0.05, -0.14), Vector2(sign_x * 0.17, -0.16), Vector2(sign_x * 0.15, -0.34), Vector2(sign_x * 0.05, -0.30)], 0.024, "wood_oak", Transform3D.IDENTITY, "palette", wp, 0.022, 0.014, 1)
		return wctx.commit_mesh()

	return {
		"body": bctx.commit_mesh(),
		"wing_l": build_cw.call(1.0),
		"wing_r": build_cw.call(-1.0),
		"wing_l_pos": Vector3(0.07, 0.34, 0.12),
		"wing_r_pos": Vector3(-0.07, 0.34, 0.12),
		"default_wing_deg": -28.0,
		"default_wing_yaw_deg": -10.0,
		"kind": "cicada",
		"scale": _world_scale_for(bug_id),
	}


static func _shift_pts(pts: Array, off: Vector3) -> Array:
	var out: Array = []
	for p in pts:
		out.append((p as Vector3) - off)
	return out


static func _build_mantis_spec(is_orchid: bool, cat: ValleyCatalog) -> Dictionary:
	var main_r := "wall_blush" if is_orchid else "foliage_meadow"
	var acc_r := "fabric_coral" if is_orchid else "roof_moss_green"
	var bctx := S.SculptCtx.new(cat)
	var leg_mid_r := 0.030 if is_orchid else 0.020
	var leg_tip_r := 0.018 if is_orchid else 0.012

	# 4 slender splayed walking legs split into alternating LegsAPivot & LegsBPivot (with wide petal lobes on Orchid Mantis!)
	var lpiv := Vector3(0.0, 0.24, 0.0)
	var la_ctx := S.SculptCtx.new(cat)
	var lb_ctx := S.SculptCtx.new(cat)
	for side in [-1.0, 1.0]:
		var rear_ctx := la_ctx if side > 0.0 else lb_ctx
		var mid_ctx := lb_ctx if side > 0.0 else la_ctx
		S.add_tube_path(rear_ctx, _shift_pts([Vector3(side * 0.06, 0.24, -0.06), Vector3(side * 0.28, 0.22, -0.22), Vector3(side * 0.36, 0.01, -0.34)], lpiv), [0.034 if is_orchid else 0.026, leg_mid_r, leg_tip_r], acc_r, 6)
		S.add_tube_path(mid_ctx, _shift_pts([Vector3(side * 0.06, 0.25, 0.06), Vector3(side * 0.26, 0.20, 0.14), Vector3(side * 0.34, 0.01, 0.22)], lpiv), [0.032 if is_orchid else 0.024, leg_mid_r, leg_tip_r], acc_r, 6)
		if is_orchid:
			S.add_ellipsoid(rear_ctx, Vector3(side * 0.26, 0.16, -0.18) - lpiv, Vector3(0.085, 0.055, 0.095), "wall_blush", Vector3(0, side * 24.0, side * -18.0), 5, 8)
			S.add_ellipsoid(mid_ctx, Vector3(side * 0.24, 0.14, 0.13) - lpiv, Vector3(0.075, 0.050, 0.085), "wall_blush", Vector3(0, -side * 18.0, side * -15.0), 5, 8)

	# Sweeping leafy abdomen (upturned coral-blush petal on Orchid Mantis!)
	if is_orchid:
		S.add_tube_path(bctx, [
			Vector3(0.0, 0.24, 0.02),
			Vector3(0.0, 0.28, -0.22),
			Vector3(0.0, 0.42, -0.44),
			Vector3(0.0, 0.56, -0.40),
		], [0.086, 0.160, 0.150, 0.052], main_r, 8, 2, true, true, Vector2(1.25, 0.65))
		S.add_spot_dome(bctx, Vector3(0.0, 0.39, -0.34), Vector3(0, 0.6, 0.8), 0.095, 0.035, acc_r)
	else:
		S.add_tube_path(bctx, [
			Vector3(0.0, 0.24, 0.02),
			Vector3(0.0, 0.25, -0.22),
			Vector3(0.0, 0.28, -0.48),
		], [0.068, 0.125, 0.032], main_r, 8, 2, true, true, Vector2(1.15, 0.72))

	# Tall upright slender prothorax leaning gracefully forward!
	S.add_tube_path(bctx, [
		Vector3(0.0, 0.24, 0.04),
		Vector3(0.0, 0.46, 0.16),
		Vector3(0.0, 0.66, 0.26),
	], [0.052, 0.048, 0.042], main_r, 8, 2)

	# Articulated Head + Praying Raptorial Scythes on HeadPivot!
	var hctx := S.SculptCtx.new(cat)
	S.add_ellipsoid(hctx, Vector3(0.0, 0.04, 0.05), Vector3(0.11, 0.085, 0.072), main_r, Vector3(20.0, 0.0, 0.0), 6, 10)
	S.add_eye(hctx, Vector3(0.095, 0.075, 0.08), 0.046, Vector3(0.4, 0.2, 0.9), "fabric_cream", "outline", true)
	S.add_eye(hctx, Vector3(-0.095, 0.075, 0.08), 0.046, Vector3(-0.4, 0.2, 0.9), "fabric_cream", "outline", true)
	for side in [-1.0, 1.0]:
		S.add_tube_path(hctx, [Vector3(side * 0.03, 0.10, 0.08), Vector3(side * 0.15, 0.24, 0.18)], [0.012, 0.007], acc_r, 4)
		S.add_tube_path(hctx, [
			Vector3(side * 0.05, -0.08, 0.02),
			Vector3(side * 0.12, -0.22, 0.18),
			Vector3(side * 0.11, -0.08, 0.30),
			Vector3(side * 0.09, -0.24, 0.36),
		], [0.034, 0.038, 0.028, 0.012], main_r, 6)

	return {
		"body": bctx.commit_mesh(),
		"head": hctx.commit_mesh(),
		"head_pos": Vector3(0.0, 0.66, 0.26),
		"legs_a": la_ctx.commit_mesh(),
		"legs_b": lb_ctx.commit_mesh(),
		"legs_pos": lpiv,
		"kind": "mantis",
		"scale": _world_scale_for("bug_orchid_mantis" if is_orchid else "bug_mantis"),
	}


static func _build_ladybug_spec(cat: ValleyCatalog) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	# 6 dainty grounded legs split into alternating tripod gait LegsAPivot & LegsBPivot!
	var lpiv := Vector3(0.0, 0.10, 0.0)
	var la_ctx := S.SculptCtx.new(cat)
	var lb_ctx := S.SculptCtx.new(cat)
	var lzs := [-0.14, 0.02, 0.16]
	for side in [-1.0, 1.0]:
		for li in range(3):
			var lz: float = float(lzs[li])
			var use_a: bool = ((li % 2 == 0) == (float(side) > 0.0))
			var lctx := la_ctx if use_a else lb_ctx
			S.add_tube_path(lctx, _shift_pts([
				Vector3(side * 0.14, 0.10, lz),
				Vector3(side * 0.26, 0.08, lz + 0.04),
				Vector3(side * 0.29, 0.01, lz + 0.05),
			], lpiv), [0.024, 0.018, 0.012], "outline", 5)
	# Dark belly + glossy hemispherical crimson elytra dome!
	S.add_ellipsoid(bctx, Vector3(0.0, 0.12, -0.02), Vector3(0.24, 0.08, 0.28), "outline", Vector3.ZERO, 5, 10)
	S.add_dome(bctx, Vector3(0.0, 0.12, -0.04), Vector3(0.28, 0.24, 0.32), "roof_berry_red", Vector3.ZERO, 8, 14)
	S.add_tube_path(bctx, [Vector3(0.0, 0.355, 0.14), Vector3(0.0, 0.36, -0.06), Vector3(0.0, 0.24, -0.34)], [0.015, 0.015, 0.012], "outline", 5)
	var spots := [
		[Vector3(0.0, 0.34, 0.06), Vector3(0, 1, 0.2)],
		[Vector3(0.14, 0.31, 0.06), Vector3(0.5, 0.85, 0.2)],
		[Vector3(-0.14, 0.31, 0.06), Vector3(-0.5, 0.85, 0.2)],
		[Vector3(0.18, 0.26, -0.12), Vector3(0.7, 0.65, -0.3)],
		[Vector3(-0.18, 0.26, -0.12), Vector3(-0.7, 0.65, -0.3)],
		[Vector3(0.10, 0.25, -0.26), Vector3(0.4, 0.55, -0.7)],
		[Vector3(-0.10, 0.25, -0.26), Vector3(-0.4, 0.55, -0.7)],
	]
	for sp_v in spots:
		S.add_spot_dome(bctx, sp_v[0] as Vector3, sp_v[1] as Vector3, 0.056, 0.024, "outline")
	S.add_dome(bctx, Vector3(0.0, 0.11, 0.22), Vector3(0.20, 0.16, 0.14), "outline", Vector3(12.0, 0.0, 0.0), 6, 10)
	S.add_spot_dome(bctx, Vector3(0.13, 0.21, 0.26), Vector3(0.6, 0.5, 0.6), 0.050, 0.020, "fabric_cream")
	S.add_spot_dome(bctx, Vector3(-0.13, 0.21, 0.26), Vector3(-0.6, 0.5, 0.6), 0.050, 0.020, "fabric_cream")
	# Articulated cute head + antennae on HeadPivot!
	var hpiv := Vector3(0.0, 0.14, 0.31)
	var hctx := S.SculptCtx.new(cat)
	S.add_ellipsoid(hctx, Vector3(0.0, 0.14, 0.35) - hpiv, Vector3(0.11, 0.095, 0.09), "outline", Vector3.ZERO, 6, 8)
	S.add_eye(hctx, Vector3(0.075, 0.17, 0.41) - hpiv, 0.026, Vector3(0.4, 0.2, 0.9), "fabric_cream", "outline", false)
	S.add_eye(hctx, Vector3(-0.075, 0.17, 0.41) - hpiv, 0.026, Vector3(-0.4, 0.2, 0.9), "fabric_cream", "outline", false)
	for side in [-1.0, 1.0]:
		S.add_tube_path(hctx, _shift_pts([Vector3(side * 0.05, 0.18, 0.42), Vector3(side * 0.11, 0.23, 0.50)], hpiv), [0.016, 0.010], "outline", 5)

	return {
		"body": bctx.commit_mesh(),
		"head": hctx.commit_mesh(),
		"head_pos": hpiv,
		"legs_a": la_ctx.commit_mesh(),
		"legs_b": lb_ctx.commit_mesh(),
		"legs_pos": lpiv,
		"kind": "ladybug",
		"scale": _world_scale_for("bug_ladybug"),
	}


static func _build_cricket_spec(is_bell: bool, cat: ValleyCatalog) -> Dictionary:
	var body_r := "iron_dark" if is_bell else "wood_dark"
	var wing_r := "wall_butter" if is_bell else "wood_oak"
	var leg_r := "outline" if is_bell else "wood_cedar"

	var bctx := S.SculptCtx.new(cat)
	S.add_tube_path(bctx, [
		Vector3(0.0, 0.16, -0.36),
		Vector3(0.0, 0.18, -0.10),
		Vector3(0.0, 0.20, 0.16),
		Vector3(0.0, 0.21, 0.34),
	], [0.068, 0.125, 0.120, 0.105], body_r, 8, 2)
	S.add_eye(bctx, Vector3(0.075, 0.24, 0.39), 0.032, Vector3(0.4, 0.2, 0.9), "fabric_cream", "outline", false)
	S.add_eye(bctx, Vector3(-0.075, 0.24, 0.39), 0.032, Vector3(-0.4, 0.2, 0.9), "fabric_cream", "outline", false)

	var lpiv := Vector3(0.0, 0.16, 0.04)
	var la_ctx := S.SculptCtx.new(cat)
	var lb_ctx := S.SculptCtx.new(cat)
	for side in [-1.0, 1.0]:
		S.add_tube_path(bctx, [
			Vector3(side * 0.04, 0.26, 0.40),
			Vector3(side * 0.14, 0.42, 0.52),
			Vector3(side * 0.24, 0.46, 0.28),
		], [0.014, 0.010, 0.007], "wood_oak", 5, 2)
		S.add_tube_path(bctx, [Vector3(side * 0.04, 0.16, -0.38), Vector3(side * 0.12, 0.20, -0.56)], [0.016, 0.008], leg_r, 4)
		var f_ctx := la_ctx if side > 0.0 else lb_ctx
		var m_ctx := lb_ctx if side > 0.0 else la_ctx
		S.add_tube_path(f_ctx, _shift_pts([Vector3(side * 0.08, 0.15, 0.22), Vector3(side * 0.18, 0.10, 0.30), Vector3(side * 0.22, 0.01, 0.36)], lpiv), [0.022, 0.016, 0.010], leg_r, 5)
		S.add_tube_path(m_ctx, _shift_pts([Vector3(side * 0.09, 0.15, 0.04), Vector3(side * 0.20, 0.11, 0.04), Vector3(side * 0.24, 0.01, 0.02)], lpiv), [0.022, 0.016, 0.010], leg_r, 5)
		# Iconic powerful Z-bent jumping hind legs!
		S.add_tube_path(bctx, [Vector3(side * 0.10, 0.17, -0.06), Vector3(side * 0.19, 0.44, -0.28)], [0.056, 0.032], body_r, 6)
		S.add_tube_path(bctx, [Vector3(side * 0.19, 0.44, -0.28), Vector3(side * 0.24, 0.01, -0.44), Vector3(side * 0.26, 0.01, -0.34)], [0.028, 0.016, 0.012], leg_r, 5)

	var build_cw := func(sign_x: float) -> ArrayMesh:
		var wctx := S.SculptCtx.new(cat)
		var w_w := 0.20 if is_bell else 0.13
		var wp := [Vector2(0.01, 0.04), Vector2(w_w, -0.06), Vector2(w_w * 0.9, -0.38), Vector2(0.04, -0.44), Vector2(0.01, -0.10)]
		if sign_x < 0.0:
			wp = _mirror_poly_x(wp)
		S.add_wing_plate(wctx, wp, 0.020, wing_r, Transform3D.IDENTITY, 0.010)
		return wctx.commit_mesh()

	return {
		"body": bctx.commit_mesh(),
		"wing_l": build_cw.call(1.0),
		"wing_r": build_cw.call(-1.0),
		"wing_l_pos": Vector3(0.02, 0.28, 0.12),
		"wing_r_pos": Vector3(-0.02, 0.28, 0.12),
		"legs_a": la_ctx.commit_mesh(),
		"legs_b": lb_ctx.commit_mesh(),
		"legs_pos": lpiv,
		"default_wing_deg": 8.0 if is_bell else 2.0,
		"kind": "cricket",
		"scale": _world_scale_for("bug_bell_cricket" if is_bell else "bug_cricket"),
	}


static func _build_katydid_spec(cat: ValleyCatalog) -> Dictionary:
	## Sculpted Lake Reed Katydid: lush leaf-mimic emerald arch, long sweeping antennae & high jumping legs!
	var bctx := S.SculptCtx.new(cat)
	S.add_tube_path(bctx, [
		Vector3(0.0, 0.20, -0.40),
		Vector3(0.0, 0.24, -0.10),
		Vector3(0.0, 0.26, 0.18),
		Vector3(0.0, 0.27, 0.36),
	], [0.058, 0.115, 0.108, 0.095], "foliage_meadow", 8, 2)
	S.add_spot_dome(bctx, Vector3(0.0, 0.35, 0.14), Vector3.UP, 0.082, 0.026, "wall_sage")
	S.add_eye(bctx, Vector3(0.072, 0.30, 0.40), 0.032, Vector3(0.4, 0.2, 0.9), "fabric_cream", "outline", false)
	S.add_eye(bctx, Vector3(-0.072, 0.30, 0.40), 0.032, Vector3(-0.4, 0.2, 0.9), "fabric_cream", "outline", false)

	var lpiv := Vector3(0.0, 0.20, 0.04)
	var la_ctx := S.SculptCtx.new(cat)
	var lb_ctx := S.SculptCtx.new(cat)
	for side in [-1.0, 1.0]:
		# Extra-long graceful thread-like katydid antennae sweeping far past the tail
		S.add_tube_path(bctx, [
			Vector3(side * 0.035, 0.32, 0.42),
			Vector3(side * 0.16, 0.50, 0.50),
			Vector3(side * 0.26, 0.54, 0.12),
			Vector3(side * 0.22, 0.44, -0.44),
		], [0.012, 0.009, 0.007, 0.005], "wall_butter", 5, 2)
		var f_ctx := la_ctx if side > 0.0 else lb_ctx
		var m_ctx := lb_ctx if side > 0.0 else la_ctx
		S.add_tube_path(f_ctx, _shift_pts([Vector3(side * 0.075, 0.19, 0.24), Vector3(side * 0.18, 0.14, 0.32), Vector3(side * 0.23, 0.01, 0.38)], lpiv), [0.020, 0.014, 0.009], "foliage_pine", 5)
		S.add_tube_path(m_ctx, _shift_pts([Vector3(side * 0.085, 0.19, 0.06), Vector3(side * 0.20, 0.14, 0.05), Vector3(side * 0.25, 0.01, 0.02)], lpiv), [0.020, 0.014, 0.009], "foliage_pine", 5)
		# Tall slender emerald reed-jumping hind legs!
		S.add_tube_path(bctx, [Vector3(side * 0.09, 0.22, -0.06), Vector3(side * 0.19, 0.54, -0.32)], [0.046, 0.026], "foliage_meadow", 6)
		S.add_tube_path(bctx, [Vector3(side * 0.19, 0.54, -0.32), Vector3(side * 0.24, 0.01, -0.52), Vector3(side * 0.26, 0.01, -0.40)], [0.024, 0.014, 0.010], "foliage_pine", 5)

	# Broad leaf-like reed katydid forewings with pale central leaf vein!
	var build_kw := func(sign_x: float) -> ArrayMesh:
		var wctx := S.SculptCtx.new(cat)
		var wp := [Vector2(0.01, 0.08), Vector2(0.18, 0.00), Vector2(0.24, -0.24), Vector2(0.14, -0.52), Vector2(0.02, -0.46), Vector2(0.01, -0.08)]
		if sign_x < 0.0:
			wp = _mirror_poly_x(wp)
		S.add_wing_plate(wctx, wp, 0.022, "foliage_meadow", Transform3D.IDENTITY, 0.014, "palette", 1)
		S.add_tube_path(wctx, [Vector3(sign_x * 0.03, 0.018, 0.02), Vector3(sign_x * 0.14, 0.018, -0.42)], [0.011, 0.007], "wall_sage", 4)
		return wctx.commit_mesh()

	return {
		"body": bctx.commit_mesh(),
		"wing_l": build_kw.call(1.0),
		"wing_r": build_kw.call(-1.0),
		"wing_l_pos": Vector3(0.04, 0.34, 0.14),
		"wing_r_pos": Vector3(-0.04, 0.34, 0.14),
		"legs_a": la_ctx.commit_mesh(),
		"legs_b": lb_ctx.commit_mesh(),
		"legs_pos": lpiv,
		"default_wing_deg": -26.0,
		"kind": "cricket",
		"scale": _world_scale_for("bug_reed_katydid"),
	}


static func _build_beetle_spec(bug_id: String, cat: ValleyCatalog) -> Dictionary:
	var is_dynastid := (bug_id == "bug_horned_dynastid")
	var is_rainbow := (bug_id == "bug_rainbow_stag")
	var is_golden := (bug_id == "bug_golden_stag")
	var is_stag := (is_rainbow or is_golden)
	var is_longhorn := (bug_id == "bug_citrus_longhorned")
	var is_jewel := (bug_id == "bug_jewel_beetle")
	var is_tiger := (bug_id == "bug_coral_tiger_beetle")
	var is_weevil := (bug_id == "bug_palm_weevil")

	var ely_r := "wood_cedar"
	var pron_r := "wood_dark"
	var horn_r := "wood_dark"
	var leg_r := "wood_dark"
	if is_rainbow:
		ely_r = "fabric_teal"; pron_r = "fabric_coral"; horn_r = "brass_gold"; leg_r = "foliage_pine"
	elif is_golden:
		ely_r = "brass_gold"; pron_r = "fabric_ochre"; horn_r = "brass_gold"; leg_r = "wood_oak"
	elif is_longhorn:
		ely_r = "fabric_navy"; pron_r = "iron_dark"; horn_r = "iron_dark"; leg_r = "iron_dark"
	elif is_jewel:
		ely_r = "foliage_pine"; pron_r = "fabric_teal"; horn_r = "brass_gold"; leg_r = "foliage_pine"
	elif is_tiger:
		ely_r = "fabric_coral"; pron_r = "fabric_teal"; horn_r = "fabric_cream"; leg_r = "wood_cedar"
	elif is_weevil:
		ely_r = "terracotta_pot"; pron_r = "wood_cedar"; horn_r = "wood_dark"; leg_r = "wood_dark"

	var bctx := S.SculptCtx.new(cat)

	# 6 sturdy jointed beetle legs split into alternating tripod gait LegsAPivot & LegsBPivot!
	var lpiv := Vector3(0.0, 0.20 if is_tiger else 0.16, 0.0)
	var la_ctx := S.SculptCtx.new(cat)
	var lb_ctx := S.SculptCtx.new(cat)
	for side in [-1.0, 1.0]:
		var leg_zs: Array = [-0.24, -0.02, 0.18] if is_tiger else [-0.22, -0.02, 0.18]
		var leg_outs: Array = [0.46, 0.48, 0.42] if is_tiger else [0.36, 0.40, 0.34]
		var leg_z_tips: Array = [-0.42, -0.04, 0.36] if is_tiger else [-0.36, -0.04, 0.30]
		var leg_rad0 := 0.024 if is_tiger else 0.036
		var leg_rad1 := 0.018 if is_tiger else 0.028
		var leg_rad2 := 0.011 if is_tiger else 0.016
		for li in range(3):
			var lz: float = float(leg_zs[li])
			var lo: float = float(leg_outs[li])
			var lzt: float = float(leg_z_tips[li])
			var use_a: bool = ((li % 2 == 0) == (float(side) > 0.0))
			var lctx := la_ctx if use_a else lb_ctx
			S.add_tube_path(lctx, _shift_pts([
				Vector3(side * (0.12 if is_tiger else 0.14), 0.20 if is_tiger else 0.16, lz),
				Vector3(side * (lo * 0.78), 0.26 if is_tiger else 0.19, lerpf(lz, lzt, 0.45)),
				Vector3(side * lo, 0.015, lzt),
			], lpiv), [leg_rad0, leg_rad1, leg_rad2], leg_r, 6)

	var hctx := S.SculptCtx.new(cat)
	var hpiv := Vector3(0.0, 0.18, 0.34)
	if is_tiger:
		# Sleek agile beach Coral Tiger Beetle: coral elytra + cream spots + turquoise pronotum + big eyes & ivory mandibles!
		S.add_ellipsoid(bctx, Vector3(0.0, 0.22, -0.08), Vector3(0.18, 0.12, 0.34), ely_r, Vector3.ZERO, 8, 12, 0.78)
		S.add_tube_path(bctx, [Vector3(0.0, 0.33, 0.12), Vector3(0.0, 0.34, -0.08), Vector3(0.0, 0.26, -0.38)], [0.014, 0.014, 0.011], "roof_berry_red", 5)
		for sp_t in [
			[Vector3(0.09, 0.32, 0.06), Vector3(0.4, 0.9, 0.1)],
			[Vector3(-0.09, 0.32, 0.06), Vector3(-0.4, 0.9, 0.1)],
			[Vector3(0.12, 0.30, -0.10), Vector3(0.6, 0.8, -0.1)],
			[Vector3(-0.12, 0.30, -0.10), Vector3(-0.6, 0.8, -0.1)],
			[Vector3(0.08, 0.28, -0.26), Vector3(0.4, 0.7, -0.5)],
			[Vector3(-0.08, 0.28, -0.26), Vector3(-0.4, 0.7, -0.5)],
		]:
			S.add_spot_dome(bctx, sp_t[0] as Vector3, sp_t[1] as Vector3, 0.042, 0.016, "fabric_cream")
		S.add_ellipsoid(bctx, Vector3(0.0, 0.23, 0.24), Vector3(0.125, 0.105, 0.12), pron_r, Vector3.ZERO, 7, 10)
		hpiv = Vector3(0.0, 0.23, 0.34)
		S.add_ellipsoid(hctx, Vector3(0.0, 0.0, 0.04), Vector3(0.145, 0.105, 0.10), pron_r, Vector3.ZERO, 6, 10)
		S.add_eye(hctx, Vector3(0.115, 0.04, 0.07), 0.044, Vector3(0.6, 0.25, 0.8), "fabric_ochre", "outline", false)
		S.add_eye(hctx, Vector3(-0.115, 0.04, 0.07), 0.044, Vector3(-0.6, 0.25, 0.8), "fabric_ochre", "outline", false)
		for side in [-1.0, 1.0]:
			# Sharp curved ivory predator mandibles + fine antennae
			S.add_tube_path(hctx, [Vector3(side * 0.055, -0.02, 0.11), Vector3(side * 0.095, -0.02, 0.20), Vector3(side * 0.02, -0.01, 0.25)], [0.024, 0.018, 0.008], horn_r, 5)
			S.add_tube_path(hctx, [Vector3(side * 0.06, 0.05, 0.10), Vector3(side * 0.22, 0.14, 0.24), Vector3(side * 0.30, 0.12, 0.36)], [0.012, 0.009, 0.006], "wood_cedar", 4)
	elif is_weevil:
		# Tropical Palm Weevil: terracotta-mahogany ribbed dome + golden ochre chevrons + long downward-curved rostrum snout!
		S.add_dome(bctx, Vector3(0.0, 0.14, -0.10), Vector3(0.24, 0.20, 0.34), ely_r, Vector3.ZERO, 8, 14)
		S.add_tube_path(bctx, [Vector3(0.0, 0.33, 0.10), Vector3(0.0, 0.34, -0.10), Vector3(0.0, 0.24, -0.40)], [0.014, 0.014, 0.011], "wood_dark", 5)
		for side in [-1.0, 1.0]:
			S.add_tube_path(bctx, [Vector3(side * 0.09, 0.30, 0.06), Vector3(side * 0.14, 0.28, -0.12), Vector3(side * 0.09, 0.25, -0.30)], [0.020, 0.024, 0.016], "fabric_ochre", 5)
		S.add_dome(bctx, Vector3(0.0, 0.14, 0.22), Vector3(0.19, 0.17, 0.16), pron_r, Vector3(10.0, 0.0, 0.0), 7, 12)
		S.add_spot_dome(bctx, Vector3(0.0, 0.30, 0.22), Vector3.UP, 0.068, 0.020, "fabric_ochre")
		hpiv = Vector3(0.0, 0.20, 0.34)
		S.add_ellipsoid(hctx, Vector3(0.0, 0.0, 0.03), Vector3(0.11, 0.095, 0.095), horn_r, Vector3.ZERO, 6, 10)
		S.add_eye(hctx, Vector3(0.082, 0.025, 0.065), 0.028, Vector3(0.5, 0.2, 0.8), "fabric_cream", "outline", false)
		S.add_eye(hctx, Vector3(-0.082, 0.025, 0.065), 0.028, Vector3(-0.5, 0.2, 0.8), "fabric_cream", "outline", false)
		# Iconic slender curved weevil rostrum (snout) + elbowed clubbed antennae midway down snout!
		S.add_tube_path(hctx, [
			Vector3(0.0, -0.01, 0.08),
			Vector3(0.0, -0.04, 0.24),
			Vector3(0.0, -0.11, 0.38),
			Vector3(0.0, -0.16, 0.44),
		], [0.042, 0.030, 0.022, 0.016], horn_r, 6, 2)
		for side in [-1.0, 1.0]:
			S.add_tube_path(hctx, [
				Vector3(side * 0.02, -0.04, 0.24),
				Vector3(side * 0.14, -0.01, 0.28),
				Vector3(side * 0.18, 0.02, 0.36),
			], [0.012, 0.011, 0.020], "fabric_ochre", 5)
	elif is_jewel:
		S.add_ellipsoid(bctx, Vector3(0.0, 0.20, -0.04), Vector3(0.18, 0.13, 0.44), ely_r, Vector3.ZERO, 8, 12, 0.72)
		for side in [-1.0, 1.0]:
			S.add_tube_path(bctx, [
				Vector3(side * 0.07, 0.28, -0.36),
				Vector3(side * 0.09, 0.32, -0.04),
				Vector3(side * 0.07, 0.29, 0.26),
			], [0.018, 0.026, 0.018], "roof_berry_red", 5)
		S.add_tube_path(bctx, [Vector3(0.0, 0.30, -0.38), Vector3(0.0, 0.335, -0.04), Vector3(0.0, 0.305, 0.28)], [0.016, 0.024, 0.016], "brass_gold", 5)
		hpiv = Vector3(0.0, 0.22, 0.36)
		S.add_eye(hctx, Vector3(0.085, 0.22, 0.36) - hpiv, 0.030, Vector3(0.5, 0.2, 0.8), "fabric_cream", "outline", false)
		S.add_eye(hctx, Vector3(-0.085, 0.22, 0.36) - hpiv, 0.030, Vector3(-0.5, 0.2, 0.8), "fabric_cream", "outline", false)
		for side in [-1.0, 1.0]:
			S.add_tube_path(hctx, _shift_pts([Vector3(side * 0.05, 0.22, 0.39), Vector3(side * 0.16, 0.26, 0.48)], hpiv), [0.015, 0.009], "brass_gold", 4)
	elif is_longhorn:
		S.add_ellipsoid(bctx, Vector3(0.0, 0.21, -0.10), Vector3(0.20, 0.15, 0.34), ely_r, Vector3.ZERO, 8, 12, 0.76)
		S.add_ellipsoid(bctx, Vector3(0.0, 0.22, 0.24), Vector3(0.16, 0.14, 0.12), pron_r, Vector3.ZERO, 6, 10)
		for sp_p in [
			[Vector3(0.08, 0.34, 0.04), Vector3(0.3, 0.9, 0.2)],
			[Vector3(-0.08, 0.34, 0.04), Vector3(-0.3, 0.9, 0.2)],
			[Vector3(0.13, 0.31, -0.14), Vector3(0.6, 0.8, -0.1)],
			[Vector3(-0.13, 0.31, -0.14), Vector3(-0.6, 0.8, -0.1)],
			[Vector3(0.08, 0.29, -0.30), Vector3(0.3, 0.7, -0.6)],
			[Vector3(-0.08, 0.29, -0.30), Vector3(-0.3, 0.7, -0.6)],
		]:
			S.add_spot_dome(bctx, sp_p[0] as Vector3, sp_p[1] as Vector3, 0.036, 0.016, "fabric_cream")
		# Articulated head + huge sweeping banded antennae on HeadPivot!
		hpiv = Vector3(0.0, 0.21, 0.33)
		S.add_ellipsoid(hctx, Vector3(0.0, 0.20, 0.36) - hpiv, Vector3(0.11, 0.11, 0.09), pron_r, Vector3.ZERO, 6, 8)
		for side in [-1.0, 1.0]:
			S.add_tube_path(hctx, _shift_pts([
				Vector3(side * 0.06, 0.26, 0.39),
				Vector3(side * 0.28, 0.44, 0.42),
				Vector3(side * 0.44, 0.48, 0.06),
				Vector3(side * 0.46, 0.38, -0.44),
			], hpiv), [0.024, 0.020, 0.016, 0.011], "iron_dark", 6, 3, true, true, Vector2.ONE, "palette", "fabric_cream", 1)
		S.add_eye(hctx, Vector3(0.08, 0.22, 0.42) - hpiv, 0.028, Vector3(0.5, 0.2, 0.8), "fabric_cream", "outline", false)
		S.add_eye(hctx, Vector3(-0.08, 0.22, 0.42) - hpiv, 0.028, Vector3(-0.5, 0.2, 0.8), "fabric_cream", "outline", false)
	else:
		S.add_dome(bctx, Vector3(0.0, 0.14, -0.12), Vector3(0.26, 0.22 if is_dynastid else 0.18, 0.34), ely_r, Vector3.ZERO, 8, 14)
		var seam_h := 0.352 if is_dynastid else 0.312
		S.add_tube_path(bctx, [Vector3(0.0, seam_h - 0.012, 0.08), Vector3(0.0, seam_h, -0.12), Vector3(0.0, 0.25, -0.40)], [0.012, 0.012, 0.010], "outline", 5)
		S.add_dome(bctx, Vector3(0.0, 0.14, 0.22), Vector3(0.24, 0.21 if is_dynastid else 0.16, 0.17), pron_r, Vector3(8.0, 0.0, 0.0), 7, 12)
		if is_rainbow:
			S.add_spot_dome(bctx, Vector3(0.11, 0.30, -0.12), Vector3(0.4, 0.9, 0.0), 0.10, 0.022, "fabric_ochre")
			S.add_spot_dome(bctx, Vector3(-0.11, 0.30, -0.12), Vector3(-0.4, 0.9, 0.0), 0.10, 0.022, "roof_lavender")
		if is_dynastid:
			S.add_tube_path(bctx, [Vector3(0.0, 0.32, 0.24), Vector3(0.0, 0.38, 0.36), Vector3(0.0, 0.37, 0.44)], [0.044, 0.026, 0.014], horn_r, 6)
		S.add_ellipsoid(hctx, Vector3(0.0, 0.0, 0.04), Vector3(0.15, 0.10, 0.11), pron_r, Vector3.ZERO, 6, 10)
		S.add_eye(hctx, Vector3(0.11, 0.02, 0.09), 0.032, Vector3(0.5, 0.2, 0.8), "fabric_cream", "outline", false)
		S.add_eye(hctx, Vector3(-0.11, 0.02, 0.09), 0.032, Vector3(-0.5, 0.2, 0.8), "fabric_cream", "outline", false)
		if is_dynastid:
			S.add_tube_path(hctx, [
				Vector3(0.0, 0.01, 0.09),
				Vector3(0.0, 0.09, 0.30),
				Vector3(0.0, 0.28, 0.44),
				Vector3(0.0, 0.49, 0.42),
			], [0.064, 0.052, 0.042, 0.032], horn_r, 7, 2)
			S.add_tube_path(hctx, [Vector3(0.0, 0.46, 0.42), Vector3(0.12, 0.58, 0.46)], [0.030, 0.014], horn_r, 5)
			S.add_tube_path(hctx, [Vector3(0.0, 0.46, 0.42), Vector3(-0.12, 0.58, 0.46)], [0.030, 0.014], horn_r, 5)
		elif is_stag:
			var reach := 0.54 if is_golden else 0.44
			for side in [-1.0, 1.0]:
				S.add_tube_path(hctx, [
					Vector3(side * 0.09, 0.01, 0.10),
					Vector3(side * 0.20, 0.06, 0.28),
					Vector3(side * 0.18, 0.12, reach * 0.86),
					Vector3(side * 0.05, 0.14, reach),
				], [0.046, 0.038, 0.028, 0.014], horn_r, 6, 2)
				S.add_tube_path(hctx, [
					Vector3(side * 0.18, 0.08, 0.30),
					Vector3(side * 0.10, 0.09, 0.34),
				], [0.022, 0.009], horn_r, 4)

	return {
		"body": bctx.commit_mesh(),
		"head": hctx.commit_mesh(),
		"head_pos": hpiv,
		"legs_a": la_ctx.commit_mesh(),
		"legs_b": lb_ctx.commit_mesh(),
		"legs_pos": lpiv,
		"kind": "beetle",
		"scale": _world_scale_for(bug_id),
	}


static func _build_snail_spec(cat: ValleyCatalog) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	# Soft gliding muscular cream-butter foot grounded cleanly on y=0!
	S.add_tube_path(bctx, [
		Vector3(0.0, 0.055, -0.42),
		Vector3(0.0, 0.075, -0.14),
		Vector3(0.0, 0.095, 0.18),
		Vector3(0.0, 0.14, 0.38),
	], [0.052, 0.115, 0.115, 0.095], "wall_butter", 8, 2, true, true, Vector2(1.15, 0.72))

	# Articulated HeadPivot: twin tall upturned eye stalks + lower sensory feelers!
	var hpiv := Vector3(0.0, 0.14, 0.37)
	var hctx := S.SculptCtx.new(cat)
	for side in [-1.0, 1.0]:
		S.add_tube_path(hctx, _shift_pts([Vector3(side * 0.045, 0.18, 0.39), Vector3(side * 0.095, 0.36, 0.48)], hpiv), [0.022, 0.016], "wall_butter", 6)
		S.add_eye(hctx, Vector3(side * 0.098, 0.37, 0.49) - hpiv, 0.032, Vector3(side * 0.2, 0.2, 0.9), "fabric_cream", "outline", false)
		S.add_tube_path(hctx, _shift_pts([Vector3(side * 0.05, 0.10, 0.42), Vector3(side * 0.09, 0.07, 0.50)], hpiv), [0.016, 0.010], "wall_butter", 4)

	# Articulated ShellPivot: coiled golden-oak spiral shell rocking smoothly as it glides!
	var spiv := Vector3(0.0, 0.14, -0.06)
	var sctx := S.SculptCtx.new(cat)
	S.add_spiral_shell(sctx, Vector3(0.0, 0.28, -0.06) - spiv, 2.15, 0.03, 0.22, 0.025, 0.135, 0.07, "wood_oak", "wood_dark", Vector3(0.0, 0.0, 82.0), 28, 8)
	return {
		"body": bctx.commit_mesh(),
		"head": hctx.commit_mesh(),
		"head_pos": hpiv,
		"shell": sctx.commit_mesh(),
		"shell_pos": spiv,
		"kind": "snail",
		"scale": _world_scale_for("bug_snail"),
	}


static func _build_pill_bug_spec(cat: ValleyCatalog) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	var lpiv := Vector3(0.0, 0.06, 0.0)
	var la_ctx := S.SculptCtx.new(cat)
	var lb_ctx := S.SculptCtx.new(cat)
	for pi in range(7):
		var u := float(pi) / 6.0
		var pz := lerpf(-0.34, 0.30, u)
		var width := sin(lerpf(0.28, PI - 0.28, u)) * 0.24
		var height := sin(lerpf(0.28, PI - 0.28, u)) * 0.22
		S.add_dome(bctx, Vector3(0.0, 0.05, pz), Vector3(width, height, 0.078), "stone_slate" if pi % 2 == 0 else "roof_slate_blue", Vector3(0, 0, 0), 5, 10)
		for side in [-1.0, 1.0]:
			var use_a: bool = ((pi % 2 == 0) == (float(side) > 0.0))
			var lctx := la_ctx if use_a else lb_ctx
			S.add_tube_path(lctx, _shift_pts([Vector3(side * (width * 0.85), 0.06, pz), Vector3(side * (width * 0.96), 0.01, pz)], lpiv), [0.016, 0.010], "wall_cream", 4)
	S.add_eye(bctx, Vector3(0.07, 0.11, 0.34), 0.022, Vector3(0.3, 0.1, 0.9), "fabric_cream", "outline", false)
	S.add_eye(bctx, Vector3(-0.07, 0.11, 0.34), 0.022, Vector3(-0.3, 0.1, 0.9), "fabric_cream", "outline", false)
	var hpiv := Vector3(0.0, 0.09, 0.34)
	var hctx := S.SculptCtx.new(cat)
	for side in [-1.0, 1.0]:
		S.add_tube_path(hctx, _shift_pts([Vector3(side * 0.05, 0.09, 0.35), Vector3(side * 0.12, 0.11, 0.45)], hpiv), [0.014, 0.008], "wall_cream", 4)
	return {
		"body": bctx.commit_mesh(),
		"head": hctx.commit_mesh(),
		"head_pos": hpiv,
		"legs_a": la_ctx.commit_mesh(),
		"legs_b": lb_ctx.commit_mesh(),
		"legs_pos": lpiv,
		"kind": "isopod",
		"scale": _world_scale_for("bug_pill_bug"),
	}


static func _build_tarantula_spec(cat: ValleyCatalog) -> Dictionary:
	var bctx := S.SculptCtx.new(cat)
	S.add_ellipsoid(bctx, Vector3(0.0, 0.24, -0.22), Vector3(0.20, 0.17, 0.23), "wood_dark", Vector3(-10.0, 0.0, 0.0), 8, 12)
	S.add_spot_dome(bctx, Vector3(0.0, 0.39, -0.20), Vector3.UP, 0.11, 0.032, "terracotta_pot")
	S.add_ellipsoid(bctx, Vector3(0.0, 0.21, 0.10), Vector3(0.16, 0.13, 0.16), "outline", Vector3.ZERO, 7, 10)
	S.add_eye(bctx, Vector3(0.055, 0.25, 0.24), 0.028, Vector3(0.3, 0.2, 0.9), "fabric_coral", "outline", false)
	S.add_eye(bctx, Vector3(-0.055, 0.25, 0.24), 0.028, Vector3(-0.3, 0.2, 0.9), "fabric_coral", "outline", false)

	# Articulated FrontLegsPivot (pedipalps + front-most menacing legs — rear high up in ACNH threat stance!)
	var fpiv := Vector3(0.0, 0.20, 0.15)
	var fctx := S.SculptCtx.new(cat)
	for side in [-1.0, 1.0]:
		S.add_tube_path(fctx, _shift_pts([Vector3(side * 0.08, 0.18, 0.22), Vector3(side * 0.14, 0.20, 0.36), Vector3(side * 0.12, 0.08, 0.42)], fpiv), [0.034, 0.028, 0.020], "wood_dark", 6)
		S.add_tube_path(fctx, _shift_pts([
			Vector3(side * 0.12, 0.20, 0.14),
			Vector3(side * 0.38, 0.38, lerpf(0.14, 0.42, 0.55)),
			Vector3(side * 0.56, 0.015, 0.42),
		], fpiv), [0.038, 0.032, 0.018], "wood_dark", 6)
		S.add_ellipsoid(fctx, Vector3(side * 0.38, 0.38, lerpf(0.14, 0.42, 0.55)) - fpiv, Vector3.ONE * 0.040, "terracotta_pot", Vector3.ZERO, 5, 6)

	# Remaining 6 fuzzy spider walking legs split into alternating LegsAPivot & LegsBPivot!
	var lpiv := Vector3(0.0, 0.20, -0.04)
	var la_ctx := S.SculptCtx.new(cat)
	var lb_ctx := S.SculptCtx.new(cat)
	var leg_defs := [
		[0.06, 0.46, 0.62, 0.16],   # mid-front
		[-0.04, 0.46, 0.60, -0.18], # mid-back
		[-0.14, 0.36, 0.52, -0.46], # rear-most
	]
	for side in [-1.0, 1.0]:
		for li in range(leg_defs.size()):
			var ld := leg_defs[li] as Array
			var z0: float = float(ld[0])
			var x_k: float = float(ld[1])
			var x_f: float = float(ld[2])
			var z_f: float = float(ld[3])
			var use_a: bool = ((li % 2 == 0) == (float(side) > 0.0))
			var lctx := la_ctx if use_a else lb_ctx
			S.add_tube_path(lctx, _shift_pts([
				Vector3(side * 0.12, 0.20, z0),
				Vector3(side * x_k, 0.38, lerpf(z0, z_f, 0.55)),
				Vector3(side * x_f, 0.015, z_f),
			], lpiv), [0.038, 0.032, 0.018], "wood_dark", 6)
			S.add_ellipsoid(lctx, Vector3(side * x_k, 0.38, lerpf(z0, z_f, 0.55)) - lpiv, Vector3.ONE * 0.040, "terracotta_pot", Vector3.ZERO, 5, 6)

	return {
		"body": bctx.commit_mesh(),
		"front_legs": fctx.commit_mesh(),
		"front_legs_pos": fpiv,
		"legs_a": la_ctx.commit_mesh(),
		"legs_b": lb_ctx.commit_mesh(),
		"legs_pos": lpiv,
		"kind": "spider",
		"scale": _world_scale_for("bug_tarantula"),
	}


static func _normalize_songbird_id(raw_id: String) -> String:
	var bid := raw_id.strip_edges().to_lower()
	if bid in ["ambient_songbird_robin", "ambient_songbird_bluebird", "ambient_songbird_sparrow", "ambient_songbird_owl"]:
		return bid
	if "robin" in bid:
		return "ambient_songbird_robin"
	if "blue" in bid:
		return "ambient_songbird_bluebird"
	if "owl" in bid:
		return "ambient_songbird_owl"
	return "ambient_songbird_sparrow"


static func _build_songbird_spec(bird_id: String, cat: ValleyCatalog, force_standalone: bool = false) -> Dictionary:
	## Plump charming 3D Ghibli-cozy Songbird (Robin / Bluebird / Sparrow / Owl) with articulated HeadPivot & 3D wings!
	var norm_id := _normalize_songbird_id(bird_id)
	var back_r := "wood_cedar"
	var wing_r := "wood_dark"
	var breast_r := "fabric_coral"
	var belly_r := "wall_cream"
	var head_r := "wood_cedar"
	if norm_id == "ambient_songbird_bluebird":
		back_r = "sky_water"; wing_r = "fabric_navy"; breast_r = "fabric_coral"; belly_r = "wall_cream"; head_r = "sky_water"
	elif norm_id == "ambient_songbird_sparrow":
		back_r = "wood_oak"; wing_r = "wood_dark"; breast_r = "wall_cream"; belly_r = "wall_cream"; head_r = "wood_oak"
	elif norm_id == "ambient_songbird_owl":
		back_r = "wood_drift"; wing_r = "wood_dark"; breast_r = "wall_cream"; belly_r = "stone_warm"; head_r = "wood_drift"

	var bctx := S.SculptCtx.new(cat, force_standalone)
	# Dainty perched legs grounded at y=0
	for side in [-1.0, 1.0]:
		S.add_tube_path(bctx, [Vector3(side * 0.075, 0.16, 0.0), Vector3(side * 0.075, 0.015, 0.02)], [0.020, 0.015], "fabric_ochre", 5)
		S.add_tube_path(bctx, [Vector3(side * 0.075, 0.015, -0.04), Vector3(side * 0.075, 0.015, 0.11)], [0.014, 0.012], "fabric_ochre", 4)
	# Plump egg-shaped songbird body & warm breast!
	S.add_ellipsoid(bctx, Vector3(0.0, 0.28, -0.02), Vector3(0.18, 0.17, 0.24), back_r, Vector3(-16.0, 0.0, 0.0), 8, 12)
	S.add_ellipsoid(bctx, Vector3(0.0, 0.24, 0.09), Vector3(0.155, 0.145, 0.16), breast_r, Vector3.ZERO, 7, 10)
	S.add_ellipsoid(bctx, Vector3(0.0, 0.16, -0.02), Vector3(0.13, 0.09, 0.15), belly_r, Vector3.ZERO, 6, 8)
	# Sculpted fanned tail feathers sweeping back-down!
	S.add_wing_plate(bctx, [
		Vector2(-0.06, 0.0), Vector2(0.06, 0.0), Vector2(0.13, -0.30), Vector2(0.0, -0.34), Vector2(-0.13, -0.30)
	], 0.026, wing_r, Transform3D(Basis.from_euler(Vector3(deg_to_rad(18.0), 0.0, 0.0)), Vector3(0.0, 0.25, -0.22)), 0.01)

	# Articulated HeadPivot at neck base: round head + robin coral cheek mask + golden conical beak + twin expressive eyes!
	var hpiv := Vector3(0.0, 0.38, 0.12)
	var hctx := S.SculptCtx.new(cat, force_standalone)
	S.add_ellipsoid(hctx, Vector3(0.0, 0.45, 0.16) - hpiv, Vector3(0.145, 0.14, 0.145), head_r, Vector3.ZERO, 8, 12)
	if norm_id == "ambient_songbird_robin":
		S.add_ellipsoid(hctx, Vector3(0.0, 0.425, 0.21) - hpiv, Vector3(0.118, 0.092, 0.112), breast_r, Vector3.ZERO, 6, 10)
	S.add_tube_path(hctx, _shift_pts([Vector3(0.0, 0.44, 0.28), Vector3(0.0, 0.42, 0.39)], hpiv), [0.045, 0.008], "fabric_ochre", 6)
	if norm_id in ["ambient_songbird_sparrow", "ambient_songbird_owl"]:
		S.add_spot_dome(hctx, Vector3(0.115, 0.41, 0.20) - hpiv, Vector3(0.8, 0.0, 0.5), 0.044, 0.016, "wall_cream")
		S.add_spot_dome(hctx, Vector3(-0.115, 0.41, 0.20) - hpiv, Vector3(-0.8, 0.0, 0.5), 0.044, 0.016, "wall_cream")
	S.add_eye(hctx, Vector3(0.105, 0.48, 0.24) - hpiv, 0.036, Vector3(0.6, 0.2, 0.8), "fabric_cream", "outline", false)
	S.add_eye(hctx, Vector3(-0.105, 0.48, 0.24) - hpiv, 0.036, Vector3(-0.6, 0.2, 0.8), "fabric_cream", "outline", false)

	# Smooth sculpted 3D songbird wings (plump teardrop feathers — hug snugly along flanks when perched,
	# and sweep smoothly outward along ±X to flap in mid-air flight!)
	var build_bw := func(sign_x: float) -> ArrayMesh:
		var wctx := S.SculptCtx.new(cat, force_standalone)
		S.add_ellipsoid(wctx, Vector3(sign_x * 0.18, 0.0, -0.02), Vector3(0.20, 0.036, 0.115), wing_r, Vector3(0.0, sign_x * -14.0, 0.0), 6, 10)
		S.add_ellipsoid(wctx, Vector3(sign_x * 0.15, 0.022, 0.01), Vector3(0.12, 0.022, 0.042), belly_r, Vector3(0.0, sign_x * -14.0, 0.0), 4, 8)
		return wctx.commit_mesh()

	return {
		"body": bctx.commit_mesh(),
		"head": hctx.commit_mesh(),
		"head_pos": hpiv,
		"wing_l": build_bw.call(1.0),
		"wing_r": build_bw.call(-1.0),
		"wing_l_pos": Vector3(0.13, 0.30, 0.04),
		"wing_r_pos": Vector3(-0.13, 0.30, 0.04),
		"default_wing_deg": -10.0,
		"default_wing_yaw_deg": 82.0, # hugs smoothly backward along flanks when perched!
		"kind": "songbird",
		"scale": _world_scale_for(norm_id),
	}


static func _get_or_build_spec(species_id: String, bdef: Dictionary, catalog: ValleyCatalog) -> Dictionary:
	var cat := S.resolve_catalog(catalog)
	var sid := species_id.strip_edges().to_lower()
	var is_bird := sid.begins_with("ambient_songbird") or sid.begins_with("bird_") or sid.begins_with("songbird")
	var norm_sid := _normalize_songbird_id(sid) if is_bird else sid
	var ckey := "%s|%d" % [norm_sid, 1 if cat != null else 0]
	if _rig_cache.has(ckey):
		return _rig_cache[ckey] as Dictionary

	var spec: Dictionary
	if is_bird:
		spec = _build_songbird_spec(norm_sid, cat)
	else:
		var kind := String(bdef.get("mesh_kind", ""))
		if kind.is_empty():
			if "butterfly" in sid or "moth" in sid or "alexandra" in sid or "kite" in sid:
				kind = "butterfly"
			elif "dragonfly" in sid or "skimmer" in sid:
				kind = "dragonfly"
			elif sid in ["bug_honeybee", "bug_wasp"] or "wasp" in sid or "honeybee" in sid:
				kind = "bee"
			elif "firefly" in sid:
				kind = "firefly"
			elif "cicada" in sid:
				kind = "cicada"
			elif "mantis" in sid:
				kind = "mantis"
			elif "tarantula" in sid or "spider" in sid:
				kind = "spider"
			else:
				kind = "beetle"

		if sid == "bug_lake_damselfly":
			spec = _build_dragonfly_spec(sid, cat)
		elif sid in ["bug_lotus_skipper", "bug_sea_breeze_swallowtail"]:
			spec = _build_butterfly_or_moth_spec(sid, cat)
		elif sid == "bug_reed_katydid":
			spec = _build_katydid_spec(cat)
		elif sid == "bug_mist_firefly":
			spec = _build_firefly_spec(sid, cat)
		elif sid == "bug_dune_cicada":
			spec = _build_cicada_spec(sid, cat)
		elif sid in ["bug_coral_tiger_beetle", "bug_palm_weevil"]:
			spec = _build_beetle_spec(sid, cat)
		elif kind == "butterfly":
			spec = _build_butterfly_or_moth_spec(sid, cat)
		elif kind == "dragonfly":
			spec = _build_dragonfly_spec(sid, cat)
		elif kind == "bee":
			spec = _build_bee_or_wasp_spec(sid, cat)
		elif kind == "firefly":
			spec = _build_firefly_spec(sid, cat)
		elif kind == "cicada":
			spec = _build_cicada_spec(sid, cat)
		elif kind == "mantis":
			spec = _build_mantis_spec(sid == "bug_orchid_mantis", cat)
		elif kind == "spider":
			spec = _build_tarantula_spec(cat)
		elif sid == "bug_ladybug":
			spec = _build_ladybug_spec(cat)
		elif sid in ["bug_cricket", "bug_bell_cricket"]:
			spec = _build_cricket_spec(sid == "bug_bell_cricket", cat)
		elif sid == "bug_snail":
			spec = _build_snail_spec(cat)
		elif sid == "bug_pill_bug":
			spec = _build_pill_bug_spec(cat)
		else:
			spec = _build_beetle_spec(sid, cat)

	if _rig_cache.size() >= MAX_RIG_CACHE:
		_rig_cache.erase(_rig_cache.keys()[0])
	_rig_cache[ckey] = spec
	return spec


static func build_bug_node(species_id: String, bdef: Dictionary = {}, catalog: ValleyCatalog = null, cast_shadow: bool = true, include_light: bool = true) -> Node3D:
	## Instantiates a sculpted 3D procedural bug or songbird rig bound to ValleyCatalog toon_palette.gdshader!
	var cat := S.resolve_catalog(catalog)
	var spec := _get_or_build_spec(species_id, bdef, cat)
	var root := Node3D.new()
	root.name = "Critter3D_%s" % species_id
	var rig := Node3D.new()
	rig.name = "RigScale"
	var sc := float(spec.get("scale", 0.42))
	rig.scale = Vector3.ONE * sc
	root.add_child(rig)

	var body_mesh := spec.get("body", null) as ArrayMesh
	if body_mesh != null:
		rig.add_child(S.bind_mesh_instance(body_mesh, cat, "BodyMesh", "warm", cast_shadow))

	var def_w := deg_to_rad(float(spec.get("default_wing_deg", 18.0)))
	var def_wy := deg_to_rad(float(spec.get("default_wing_yaw_deg", 0.0)))
	var def_pitch := deg_to_rad(float(spec.get("default_pitch_deg", 0.0)))
	if absf(def_pitch) > 0.001:
		rig.rotation.x = def_pitch
	if spec.has("wing_l"):
		var wl_piv := Node3D.new()
		wl_piv.name = "LeftWingPivot"
		wl_piv.position = spec["wing_l_pos"] as Vector3
		wl_piv.rotation = Vector3(0.0, def_wy, def_w)
		wl_piv.add_child(S.bind_mesh_instance(spec["wing_l"] as ArrayMesh, cat, "LeftWingMesh", "warm", cast_shadow))
		rig.add_child(wl_piv)
		root.set_meta("wing_l_piv", wl_piv)
	if spec.has("wing_r"):
		var wr_piv := Node3D.new()
		wr_piv.name = "RightWingPivot"
		wr_piv.position = spec["wing_r_pos"] as Vector3
		wr_piv.rotation = Vector3(0.0, -def_wy, -def_w)
		wr_piv.add_child(S.bind_mesh_instance(spec["wing_r"] as ArrayMesh, cat, "RightWingMesh", "warm", cast_shadow))
		rig.add_child(wr_piv)
		root.set_meta("wing_r_piv", wr_piv)
	if spec.has("head"):
		var h_piv := Node3D.new()
		h_piv.name = "HeadPivot"
		h_piv.position = spec["head_pos"] as Vector3
		h_piv.set_meta("base_pos", h_piv.position)
		h_piv.add_child(S.bind_mesh_instance(spec["head"] as ArrayMesh, cat, "HeadMesh", "warm", cast_shadow))
		rig.add_child(h_piv)
		root.set_meta("head_piv", h_piv)
	if spec.has("legs_a"):
		var la_piv := Node3D.new()
		la_piv.name = "LegsAPivot"
		la_piv.position = spec["legs_pos"] as Vector3
		la_piv.set_meta("base_pos", la_piv.position)
		la_piv.add_child(S.bind_mesh_instance(spec["legs_a"] as ArrayMesh, cat, "LegsAMesh", "warm", cast_shadow))
		rig.add_child(la_piv)
		root.set_meta("legs_a_piv", la_piv)
	if spec.has("legs_b"):
		var lb_piv := Node3D.new()
		lb_piv.name = "LegsBPivot"
		lb_piv.position = spec["legs_pos"] as Vector3
		lb_piv.set_meta("base_pos", lb_piv.position)
		lb_piv.add_child(S.bind_mesh_instance(spec["legs_b"] as ArrayMesh, cat, "LegsBMesh", "warm", cast_shadow))
		rig.add_child(lb_piv)
		root.set_meta("legs_b_piv", lb_piv)
	if spec.has("front_legs"):
		var fl_piv := Node3D.new()
		fl_piv.name = "FrontLegsPivot"
		fl_piv.position = spec["front_legs_pos"] as Vector3
		fl_piv.set_meta("base_pos", fl_piv.position)
		fl_piv.add_child(S.bind_mesh_instance(spec["front_legs"] as ArrayMesh, cat, "FrontLegsMesh", "warm", cast_shadow))
		rig.add_child(fl_piv)
		root.set_meta("front_legs_piv", fl_piv)
	if spec.has("shell"):
		var sh_piv := Node3D.new()
		sh_piv.name = "ShellPivot"
		sh_piv.position = spec["shell_pos"] as Vector3
		sh_piv.set_meta("base_pos", sh_piv.position)
		sh_piv.add_child(S.bind_mesh_instance(spec["shell"] as ArrayMesh, cat, "ShellMesh", "warm", cast_shadow))
		rig.add_child(sh_piv)
		root.set_meta("shell_piv", sh_piv)
	if spec.has("glow_color") and include_light and RenderingServer.get_current_rendering_method() != "gl_compatibility":
		var ol := OmniLight3D.new()
		ol.name = "FireflyGlowLight"
		ol.light_color = spec["glow_color"] as Color
		ol.light_energy = 0.58
		ol.omni_range = 2.6
		ol.omni_attenuation = 1.6
		ol.position = (spec["glow_pos"] as Vector3) * sc
		root.add_child(ol)
		root.set_meta("glow_light", ol)

	root.set_meta("critter_3d", true)
	root.set_meta("bug_3d", true)
	root.set_meta("critter_id", species_id)
	root.set_meta("critter_kind", String(spec.get("kind", "beetle")))
	root.set_meta("rig_scale", rig)
	root.set_meta("base_scale", sc)
	root.set_meta("base_pitch_rad", def_pitch)
	S.enable_pixel_clean_rendering(root)
	return root


static func build_songbird_node(bird_id: String, catalog: ValleyCatalog = null, cast_shadow: bool = false) -> Node3D:
	return build_bug_node(_normalize_songbird_id(bird_id), {}, catalog, cast_shadow)


static func _make_standalone_outline_mat() -> StandardMaterial3D:
	var om := StandardMaterial3D.new()
	om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	om.cull_mode = BaseMaterial3D.CULL_FRONT
	om.albedo_color = Color("#2D251E")
	om.grow = true
	om.grow_amount = 0.024
	return om


static func _attach_standalone_part(parent: Node3D, mesh: ArrayMesh, part_name: String, outline_mat: StandardMaterial3D) -> void:
	if mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	if outline_mat != null:
		var om := MeshInstance3D.new()
		om.name = part_name + "Outline"
		om.mesh = mesh
		om.material_override = outline_mat
		om.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(om)


static func build_standalone_songbird_node(bird_id: String = "ambient_songbird_robin", include_outline: bool = true) -> Node3D:
	## Builds a self-contained articulated 3D songbird rig for transparent UI SubViewports
	## (zero dependency on ValleyCatalog/time-of-day shaders, with crisp #2D251E inverted-hull pixel outline).
	var norm_id := _normalize_songbird_id(bird_id)
	var ckey := "%s|standalone" % norm_id
	var spec: Dictionary
	if _rig_cache.has(ckey):
		spec = _rig_cache[ckey] as Dictionary
	else:
		spec = _build_songbird_spec(norm_id, null, true)
		if _rig_cache.size() >= MAX_RIG_CACHE:
			_rig_cache.erase(_rig_cache.keys()[0])
		_rig_cache[ckey] = spec

	var root := Node3D.new()
	root.name = "StandaloneSongbird_%s" % norm_id
	var rig := Node3D.new()
	rig.name = "RigScale"
	var sc := float(spec.get("scale", 0.40))
	rig.scale = Vector3.ONE * sc
	root.add_child(rig)

	var omat := _make_standalone_outline_mat() if include_outline else null
	_attach_standalone_part(rig, spec.get("body", null) as ArrayMesh, "BodyMesh", omat)

	var def_w := deg_to_rad(float(spec.get("default_wing_deg", -10.0)))
	var def_wy := deg_to_rad(float(spec.get("default_wing_yaw_deg", 82.0)))
	if spec.has("wing_l"):
		var wl_piv := Node3D.new()
		wl_piv.name = "LeftWingPivot"
		wl_piv.position = spec["wing_l_pos"] as Vector3
		wl_piv.rotation = Vector3(0.0, def_wy, def_w)
		_attach_standalone_part(wl_piv, spec["wing_l"] as ArrayMesh, "LeftWingMesh", omat)
		rig.add_child(wl_piv)
		root.set_meta("wing_l_piv", wl_piv)
	if spec.has("wing_r"):
		var wr_piv := Node3D.new()
		wr_piv.name = "RightWingPivot"
		wr_piv.position = spec["wing_r_pos"] as Vector3
		wr_piv.rotation = Vector3(0.0, -def_wy, -def_w)
		_attach_standalone_part(wr_piv, spec["wing_r"] as ArrayMesh, "RightWingMesh", omat)
		rig.add_child(wr_piv)
		root.set_meta("wing_r_piv", wr_piv)
	if spec.has("head"):
		var h_piv := Node3D.new()
		h_piv.name = "HeadPivot"
		h_piv.position = spec["head_pos"] as Vector3
		h_piv.set_meta("base_pos", h_piv.position)
		_attach_standalone_part(h_piv, spec["head"] as ArrayMesh, "HeadMesh", omat)
		rig.add_child(h_piv)
		root.set_meta("head_piv", h_piv)

	root.set_meta("critter_3d", true)
	root.set_meta("critter_id", norm_id)
	root.set_meta("critter_kind", "songbird")
	root.set_meta("rig_scale", rig)
	root.set_meta("base_scale", sc)
	return root


static func _drive_tripod_legs(la: Node3D, lb: Node3D, u: float, freq: float, amp_x: float, lift_y: float, roll_z: float = 0.04) -> void:
	var s := sin(u * freq)
	if la != null:
		var bp_a := la.get_meta("base_pos", Vector3.ZERO) as Vector3
		la.rotation = Vector3(s * amp_x, 0.0, s * roll_z)
		la.position.y = bp_a.y + maxf(0.0, s) * lift_y
	if lb != null:
		var bp_b := lb.get_meta("base_pos", Vector3.ZERO) as Vector3
		lb.rotation = Vector3(-s * amp_x, 0.0, -s * roll_z)
		lb.position.y = bp_b.y + maxf(0.0, -s) * lift_y


static func animate_bug_3d(node: Node3D, t: float, phase: float, heading_yaw: float = NAN, is_flying: bool = true, is_moving: bool = false, ai_state: String = "idle") -> void:
	## Smooth real-time 3D procedural animation for ALL 30 bugs & 3 songbirds:
	## wing flapping, tripod/spider alternating leg gaits, tarantula threat rearing & chase scurry,
	## snail eyestalk stretch/retract & shell rock, pill bug shuffle/curl, ladybug waddle,
	## mantis radar scan, beetle horn/antennae motion, cicada buzz & cricket chirp!
	if node == null or not is_instance_valid(node):
		return
	S.sync_pixel_clean_rendering(node)
	var kind := String(node.get_meta("critter_kind", "beetle"))
	var wl := node.get_meta("wing_l_piv", null) as Node3D if node.has_meta("wing_l_piv") else null
	if wl != null and not is_instance_valid(wl): wl = null
	var wr := node.get_meta("wing_r_piv", null) as Node3D if node.has_meta("wing_r_piv") else null
	if wr != null and not is_instance_valid(wr): wr = null
	var hp := node.get_meta("head_piv", null) as Node3D if node.has_meta("head_piv") else null
	if hp != null and not is_instance_valid(hp): hp = null
	var la := node.get_meta("legs_a_piv", null) as Node3D if node.has_meta("legs_a_piv") else null
	if la != null and not is_instance_valid(la): la = null
	var lb := node.get_meta("legs_b_piv", null) as Node3D if node.has_meta("legs_b_piv") else null
	if lb != null and not is_instance_valid(lb): lb = null
	var flp := node.get_meta("front_legs_piv", null) as Node3D if node.has_meta("front_legs_piv") else null
	if flp != null and not is_instance_valid(flp): flp = null
	var shp := node.get_meta("shell_piv", null) as Node3D if node.has_meta("shell_piv") else null
	if shp != null and not is_instance_valid(shp): shp = null
	var rig := node.get_meta("rig_scale", null) as Node3D if node.has_meta("rig_scale") else null
	if rig != null and not is_instance_valid(rig): rig = null
	var base_sc := float(node.get_meta("base_scale", 0.42))
	var base_pitch := float(node.get_meta("base_pitch_rad", 0.0))

	if not is_nan(heading_yaw):
		node.rotation.y = heading_yaw

	var u := t + phase
	var is_flee := (ai_state == "fleeing")
	var is_alert := (ai_state == "alert")
	if kind == "butterfly":
		var fl := (sin(u * (22.0 if is_flee else 13.5)) * 0.96 + 0.18) if (is_flying or is_flee) else (0.72 + sin(u * 2.6) * 0.36)
		if wl != null: wl.rotation.z = fl
		if wr != null: wr.rotation.z = -fl
		if rig != null:
			rig.rotation.x = base_pitch + ((sin(u * 13.5 - 0.6) * 0.14 - (0.28 if is_flee else 0.0)) if (is_flying or is_flee) else sin(u * 2.6) * 0.05)
			rig.position.y = 0.0 if (is_flying or is_flee) else absf(sin(u * 2.6)) * 0.015 * base_sc
	elif kind == "dragonfly":
		var fl := sin(u * (44.0 if is_flee else (34.0 if is_flying else 10.0))) * (0.48 if (is_flying or is_flee) else 0.12) + 0.10
		if wl != null: wl.rotation.z = fl
		if wr != null: wr.rotation.z = -fl
		if rig != null:
			rig.rotation.x = -0.22 if is_flee else (0.08 if is_moving else 0.0)
			rig.position.y = (0.04 + sin(u * 4.5) * 0.025) * base_sc if is_flying else 0.0
	elif kind == "bee":
		var fl := sin(u * (46.0 if is_flee else (38.0 if is_flying else 18.0))) * (0.64 if (is_flying or is_flee) else 0.24) + 0.25
		if wl != null: wl.rotation.z = fl
		if wr != null: wr.rotation.z = -fl
		if rig != null:
			rig.rotation.x = sin(u * 6.0) * 0.10 - (0.24 if is_flee else 0.0)
			rig.position.y = (0.04 + sin(u * 8.0) * 0.02) * base_sc if is_flying else 0.0
	elif kind == "firefly":
		var fl := sin(u * (34.0 if is_flee else (26.0 if is_flying else 12.0))) * (0.54 if (is_flying or is_flee) else 0.20) + 0.28
		if wl != null: wl.rotation.z = fl
		if wr != null: wr.rotation.z = -fl
		var gl := node.get_meta("glow_light", null) as OmniLight3D if node.has_meta("glow_light") else null
		if gl != null and is_instance_valid(gl) and gl.visible:
			gl.light_energy = 0.65 + 0.75 * (0.5 + 0.5 * sin(u * 3.8))
	elif kind == "songbird":
		if is_flying:
			var fl := sin(u * 19.0) * 0.72 + 0.14
			if wl != null: wl.rotation = Vector3(0.0, 0.0, fl)
			if wr != null: wr.rotation = Vector3(0.0, 0.0, -fl)
			if hp != null: hp.rotation = Vector3(-0.08, 0.0, 0.0)
			if rig != null: rig.rotation = Vector3(0.12, 0.0, 0.0)
		else:
			if wl != null: wl.rotation = Vector3(0.0, 1.42, -0.18)
			if wr != null: wr.rotation = Vector3(0.0, -1.42, 0.18)
			if hp != null:
				hp.rotation = Vector3(sin(u * 2.1) * 0.10, sin(u * 1.4) * 0.24, sin(u * 0.9) * 0.08)
			if rig != null:
				rig.rotation = Vector3(maxf(0.0, sin(u * 2.8) - 0.55) * 0.36, sin(u * 1.4) * 0.16, 0.0)
	elif kind == "cicada":
		var buzz := sin(u * (36.0 if is_flee else 26.0)) * (0.45 if is_flee else (0.02 if is_alert else 0.075))
		if wl != null: wl.rotation = Vector3(0.0, -0.18, (-0.12 if is_flee else -0.48) + buzz)
		if wr != null: wr.rotation = Vector3(0.0, 0.18, (0.12 if is_flee else 0.48) - buzz)
		if rig != null:
			rig.rotation.x = -0.25 if is_flee else (0.0 if is_alert else sin(u * 13.0) * 0.03)
	elif kind == "cricket":
		var chirp := 0.0 if is_flee else (maxf(0.0, sin(u * 6.5)) * 0.30)
		if wl != null: wl.rotation.z = 0.10 + chirp
		if wr != null: wr.rotation.z = -0.10 - chirp
		_drive_tripod_legs(la, lb, u, 16.0 if (is_moving or is_flee) else 4.2, 0.28 if (is_moving or is_flee) else 0.08, 0.042 if (is_moving or is_flee) else 0.012)
		if rig != null:
			rig.rotation.x = -0.22 if is_flee else 0.0
			rig.position.y = absf(sin(u * 6.5)) * 0.016 * base_sc
	elif kind == "mantis":
		if hp != null:
			hp.rotation.y = sin(u * 1.9) * 0.28
			hp.rotation.x = (-0.28 if is_flee else sin(u * 2.7) * 0.14)
		_drive_tripod_legs(la, lb, u, 12.0 if (is_moving or is_flee) else 2.8, 0.24 if (is_moving or is_flee) else 0.06, 0.034 if (is_moving or is_flee) else 0.008)
		if rig != null:
			rig.rotation.z = sin(u * 2.4) * 0.10
	elif kind == "ladybug":
		_drive_tripod_legs(la, lb, u, 16.0 if (is_moving or is_flee) else 6.0, 0.28 if (is_moving or is_flee) else 0.10, 0.036 if (is_moving or is_flee) else 0.014)
		if hp != null:
			hp.rotation = Vector3(sin(u * 3.4) * 0.16, sin(u * 2.1) * 0.22, 0.0)
		if rig != null:
			rig.rotation = Vector3(-0.22 if is_flee else 0.0, 0.0, sin(u * (8.0 if (is_moving or is_flee) else 3.0)) * (0.10 if (is_moving or is_flee) else 0.04))
			rig.position.y = absf(sin(u * (7.0 if is_moving else 3.0))) * 0.014 * base_sc
	elif kind == "snail":
		# Curious stretching & shy dipping eyestalks (rapidly retracts into shell when spooked!) + rocking spiral shell!
		var stretch := -0.95 if is_flee else sin(u * (2.4 if is_moving else 1.55))
		if hp != null:
			var bp_h := hp.get_meta("base_pos", Vector3(0.0, 0.14, 0.37)) as Vector3
			hp.position.z = bp_h.z + stretch * 0.055
			hp.rotation = Vector3(0.32 if is_flee else (-0.08 + sin(u * 2.1) * 0.18), 0.0 if is_flee else sin(u * 1.25) * 0.24, 0.0)
			hp.scale = Vector3(0.65, 0.32, 0.55) if is_flee else Vector3(1.0, 0.90 + 0.14 * (0.5 + 0.5 * stretch), 1.0)
		if shp != null:
			shp.rotation = Vector3(sin(u * 1.55 - 0.7) * 0.08, 0.0, cos(u * 1.55) * 0.09)
		if rig != null:
			rig.scale = Vector3(base_sc * (1.0 - stretch * 0.03), base_sc, base_sc * (1.0 + stretch * 0.045))
	elif kind == "isopod":
		# Rapid cute shuffling underside legs + periodic defensive curl-rock (curls tight when fleeing!)
		_drive_tripod_legs(la, lb, u, 22.0 if (is_moving or is_flee) else 8.5, 0.32 if (is_moving or is_flee) else 0.14, 0.028 if (is_moving or is_flee) else 0.010)
		if hp != null:
			hp.rotation.y = sin(u * 4.6) * 0.24
		if rig != null:
			var curl := 0.85 if is_flee else pow(maxf(0.0, sin(u * 1.2)), 4.0)
			rig.rotation = Vector3(curl * 0.22, 0.0, sin(u * (12.0 if is_flee else 5.2)) * 0.08)
			rig.scale = Vector3(base_sc, base_sc * (1.0 + curl * 0.10), base_sc * (1.0 - curl * 0.12))
	elif kind == "beetle":
		if is_alert:
			# 2-stage ACNH stealth cue: rare tree beetle settles legs cleanly & tenses/shivers horn warning the player!
			if la != null:
				la.rotation = Vector3.ZERO
				la.position.y = (la.get_meta("base_pos", Vector3.ZERO) as Vector3).y
			if lb != null:
				lb.rotation = Vector3.ZERO
				lb.position.y = (lb.get_meta("base_pos", Vector3.ZERO) as Vector3).y
			if hp != null:
				hp.rotation = Vector3(-0.28 + sin(u * 18.0) * 0.06, sin(u * 14.0) * 0.05, 0.0)
			if rig != null:
				rig.rotation = Vector3(0.0, 0.0, sin(u * 22.0) * 0.035)
		else:
			_drive_tripod_legs(la, lb, u, 16.0 if (is_moving or is_flee) else 4.0, 0.28 if (is_moving or is_flee) else 0.08, 0.040 if (is_moving or is_flee) else 0.012)
			if hp != null:
				hp.rotation = Vector3(-0.08 + sin(u * 2.6) * 0.18, sin(u * 1.5) * 0.10, 0.0)
			if rig != null:
				rig.rotation = Vector3(-0.24 if is_flee else 0.0, 0.0, sin(u * (6.0 if (is_moving or is_flee) else 2.2)) * (0.08 if (is_moving or is_flee) else 0.03))
	elif kind == "spider":
		if ai_state == "threat":
			# Iconic ACNH Tarantula threat stance: rears torso back & raises front legs high menacingly!
			if rig != null:
				rig.rotation = Vector3(-0.34 + sin(u * 14.0) * 0.06, 0.0, sin(u * 18.0) * 0.06)
				rig.position.y = 0.04 * base_sc
			if flp != null:
				flp.rotation = Vector3(-0.72 + sin(u * 16.0) * 0.14, 0.0, 0.0)
			_drive_tripod_legs(la, lb, u, 12.0, 0.12, 0.020)
		elif is_moving or ai_state in ["chase", "chasing"]:
			# Rapid 8-leg alternating spider scurry!
			var sp_f := 22.0 if ai_state in ["chase", "chasing"] else 14.0
			_drive_tripod_legs(la, lb, u, sp_f, 0.30, 0.052, 0.09)
			if flp != null:
				flp.rotation = Vector3(sin(u * sp_f + 1.2) * 0.26 - 0.12, 0.0, sin(u * sp_f) * 0.08)
			if rig != null:
				rig.rotation = Vector3(-0.08 + sin(u * sp_f * 0.5) * 0.06, 0.0, sin(u * sp_f * 0.5) * 0.08)
				rig.position.y = absf(sin(u * sp_f * 0.5)) * 0.028 * base_sc
		else:
			# Eerie idle crouch breathing & twitching front pedipalps!
			_drive_tripod_legs(la, lb, u, 4.2, 0.07, 0.012, 0.03)
			if flp != null:
				flp.rotation = Vector3(-0.10 + sin(u * 4.8) * 0.12, 0.0, 0.0)
			if rig != null:
				rig.rotation = Vector3(-0.05 + sin(u * 3.2) * 0.06, 0.0, 0.0)
				rig.position.y = 0.0
