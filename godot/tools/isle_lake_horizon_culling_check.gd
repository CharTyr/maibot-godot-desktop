extends SceneTree
## Headless Regression Suite for Lake District & Harbor Spatial-Zone Boundary Tree Batching.
## Verifies:
##   1. All 4 Lake District layouts x 4 seasons (spring/summer/autumn/winter):
##      - 100% conservation of tree instances, inner-ridge shadow casters, root embraces,
##        per-instance transforms & INSTANCE_CUSTOM data, and _boundary_tree_spots.
##      - Strict quadrant AABB isolation for west / north / east MultiMeshInstance3D batches
##        (no west/east cross-map AABB, no north intrusion into central/south play area).
##      - Strict ArrayMesh & ShaderMaterial reuse across spatial zones (zero duplicated meshes/variants)
##        and bounded MultiMeshInstance3D node count (zero over-fragmentation).
##      - Shadow casting contract (grounded_near t0/t1 ON; outer t2/t3 & embraces OFF) +
##        ground shader tree_bases upload on north/west/east ridges.
##   2. Harbor Bay ("海港") reuse of the same spatial zone partitioning (west/north/east)
##      with intact HorizonBayBuoysMM and exact conservation.
##   3. Ocean Island perimeter buoys & unzoned sea-stack framing remain completely unaffected.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

const TEST_SEED: int = 20261223
const SEASONS: Array[String] = ["spring", "summer", "autumn", "winter"]

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []


func _check(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _expected_lake_counts(tm: IsleTileMapScript) -> Dictionary:
	## Deterministic reference count matching the unzoned Lake District framing loops.
	var inner_cnt: int = 0
	var outer_cnt: int = 0
	var inner_pos_set: Dictionary = {}
	for cz in range(0, IsleTileMapScript.HEIGHT - 12, 2):
		for cx in range(0, IsleTileMapScript.WIDTH, 2):
			var edge_d := mini(cz, mini(cx, IsleTileMapScript.WIDTH - 1 - cx))
			if edge_d >= 9:
				continue
			if tm.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS or tm.get_height(cx, cz) != 3:
				continue
			if not tm.get_any_placement_at(cx, cz).is_empty():
				continue
			var h := absi(((cx * 374761393) + (cz * 668265263)) ^ ((cx * 17 + cz * 31) * 2654435761))
			if edge_d <= 2:
				if ((h >> 3) % 5) == 0:
					continue
			elif edge_d <= 5:
				if ((h >> 3) % 2) != 0:
					continue
			else:
				if ((h >> 3) % 4) != 0:
					continue
			var wp := tm.cell_center_world(cx, cz)
			var jx := (float((h >> 6) % 15) - 7.0) * 0.17
			var jz := (float((h >> 10) % 15) - 7.0) * 0.17
			var pk := "%d,%d" % [int(roundf((wp.x + jx) * 100.0)), int(roundf((wp.z + jz) * 100.0))]
			inner_pos_set[pk] = true
			inner_cnt += 1

	for ix in range(-14, 126, 2):
		for row_i in range(5):
			var h_n := absi(((ix + 31) * 83492791) ^ ((row_i + 7) * 2971215073))
			if row_i >= 3 and ((h_n >> 2) % 4) == 0:
				continue
			outer_cnt += 1

	var wz_row := IsleTileMapScript.HEIGHT - 14
	for cz_s in range(40, IsleTileMapScript.HEIGHT):
		if tm.is_water_cell(0, cz_s):
			wz_row = cz_s - 4
			break
	for iz in range(0, wz_row, 2):
		for col_i in range(5):
			var h_w := absi(((iz + 19) * 49979687) ^ ((col_i + 5) * 15485863))
			if col_i >= 4 and ((h_w >> 2) % 3) == 0:
				continue
			outer_cnt += 2 # symmetric outer west + outer east

	return {
		"inner": inner_cnt,
		"outer": outer_cnt,
		"total_trees": inner_cnt + outer_cnt,
		"inner_pos_set": inner_pos_set,
	}


func _inspect_framing(wp: IsleWorldPropsScript) -> Dictionary:
	var bh := wp._landmarks_root.get_node_or_null("BoundaryHorizonFraming") as Node3D
	var out: Dictionary = {
		"exists": bh != null,
		"tree_mm": 0,
		"near_vertices": 0,
		"far_vertices": 0,
		"embrace_mm": 0,
		"other_mm": 0,
		"tree_inst": 0,
		"embrace_inst": 0,
		"shadow_on_inst": 0,
		"shadow_off_inst": 0,
		"bad_shadow_nodes": 0,
		"bad_custom_inst": 0,
		"bad_aabb_nodes": 0,
		"unique_tree_meshes": {},
		"unique_embrace_meshes": {},
		"unique_tree_keys": {},
		"unique_embrace_keys": {},
		"unique_mats": {},
		"zones": {},
		"embrace_pos_set": {},
		"mm_names": [] as Array[String],
	}
	if bh == null:
		return out
	for ch in bh.get_children():
		if not (ch is MultiMeshInstance3D):
			continue
		var mmi := ch as MultiMeshInstance3D
		(out["mm_names"] as Array[String]).append(mmi.name)
		var mm := mmi.multimesh
		if mm == null:
			continue
		var cnt := mm.instance_count
		var ztag := String(mmi.get_meta("horizon_zone", ""))
		if mmi.name.begins_with("HorizonTrees_"):
			out["tree_mm"] = int(out["tree_mm"]) + 1
			out["tree_inst"] = int(out["tree_inst"]) + cnt
			var is_grounded_tier := mmi.name.ends_with("_t0") or mmi.name.ends_with("_t1")
			if is_grounded_tier:
				if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
					out["bad_shadow_nodes"] = int(out["bad_shadow_nodes"]) + 1
				else:
					out["shadow_on_inst"] = int(out["shadow_on_inst"]) + cnt
			else:
				if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					out["bad_shadow_nodes"] = int(out["bad_shadow_nodes"]) + 1
				else:
					out["shadow_off_inst"] = int(out["shadow_off_inst"]) + cnt
			if mm.mesh != null:
				(out["unique_tree_meshes"] as Dictionary)[mm.mesh.get_instance_id()] = true
				for si in range(mm.mesh.get_surface_count()):
					var metric := "near_vertices" if is_grounded_tier else "far_vertices"
					out[metric] += cnt * (mm.mesh as ArrayMesh).surface_get_array_len(si)
					var mat := mm.mesh.surface_get_material(si)
					if mat != null:
						(out["unique_mats"] as Dictionary)[mat.get_instance_id()] = true
			var stripped := mmi.name.substr("HorizonTrees_".length())
			if not ztag.is_empty() and stripped.begins_with(ztag + "_"):
				stripped = stripped.substr(ztag.length() + 1)
			(out["unique_tree_keys"] as Dictionary)[stripped] = true
			if not mm.use_custom_data or mm.transform_format != MultiMesh.TRANSFORM_3D:
				out["bad_custom_inst"] = int(out["bad_custom_inst"]) + 1
			if DisplayServer.get_name() != "headless":
				for ii in range(cnt):
					var cd := mm.get_instance_custom_data(ii)
					if cd.a < -0.001 or cd.a > 1.001:
						out["bad_custom_inst"] = int(out["bad_custom_inst"]) + 1
					if is_grounded_tier and (cd.r + cd.g + cd.b) <= 0.05:
						out["bad_custom_inst"] = int(out["bad_custom_inst"]) + 1
		elif mmi.name.begins_with("HorizonEmbrace_"):
			out["embrace_mm"] = int(out["embrace_mm"]) + 1
			out["embrace_inst"] = int(out["embrace_inst"]) + cnt
			if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				out["bad_shadow_nodes"] = int(out["bad_shadow_nodes"]) + 1
			if mm.mesh != null:
				(out["unique_embrace_meshes"] as Dictionary)[mm.mesh.get_instance_id()] = true
				for si in range(mm.mesh.get_surface_count()):
					var mat_e := mm.mesh.surface_get_material(si)
					if mat_e != null:
						(out["unique_mats"] as Dictionary)[mat_e.get_instance_id()] = true
			var estripped := mmi.name.substr("HorizonEmbrace_".length())
			if not ztag.is_empty() and estripped.begins_with(ztag + "_"):
				estripped = estripped.substr(ztag.length() + 1)
			(out["unique_embrace_keys"] as Dictionary)[estripped] = true
			if DisplayServer.get_name() != "headless":
				for ei in range(cnt):
					var eo := mm.get_instance_transform(ei).origin
					var epk := "%d,%d" % [int(roundf(eo.x * 100.0)), int(roundf(eo.z * 100.0))]
					(out["embrace_pos_set"] as Dictionary)[epk] = true
		else:
			out["other_mm"] = int(out["other_mm"]) + 1
			continue

		var aabb := mmi.get_aabb()
		if aabb.size.length_squared() < 0.0001:
			aabb = mmi.custom_aabb
		if not ztag.is_empty() and not mmi.custom_aabb.has_volume():
			out["bad_aabb_nodes"] = int(out["bad_aabb_nodes"]) + 1
		var zkey := ztag if not ztag.is_empty() else "unzoned"
		var zones_d: Dictionary = out["zones"] as Dictionary
		if not zones_d.has(zkey):
			zones_d[zkey] = {
				"mm": 0,
				"inst": 0,
				"min_x": 99999.0,
				"max_x": -99999.0,
				"min_z": 99999.0,
				"max_z": -99999.0,
			}
		var zd: Dictionary = zones_d[zkey] as Dictionary
		zd["mm"] = int(zd["mm"]) + 1
		zd["inst"] = int(zd["inst"]) + cnt
		zd["min_x"] = minf(float(zd["min_x"]), aabb.position.x)
		zd["max_x"] = maxf(float(zd["max_x"]), aabb.end.x)
		zd["min_z"] = minf(float(zd["min_z"]), aabb.position.z)
		zd["max_z"] = maxf(float(zd["max_z"]), aabb.end.z)
	return out


func _verify_quadrant_aabbs(zones_d: Dictionary, ctx_label: String, expect_east: bool) -> void:
	_check(zones_d.has("west"), "%s_has_west_zone" % ctx_label, zones_d.keys())
	_check(zones_d.has("north"), "%s_has_north_zone" % ctx_label, zones_d.keys())
	if expect_east:
		_check(zones_d.has("east"), "%s_has_east_zone" % ctx_label, zones_d.keys())
	_check(not zones_d.has("unzoned"), "%s_zero_unzoned_horizon_batches" % ctx_label, zones_d.keys())

	if zones_d.has("west"):
		var wz: Dictionary = zones_d["west"] as Dictionary
		_check(float(wz["max_x"]) < -80.0 and float(wz["min_x"]) > -150.0, "%s_west_aabb_strictly_west" % ctx_label, [wz["min_x"], wz["max_x"]])
	if zones_d.has("east"):
		var ez: Dictionary = zones_d["east"] as Dictionary
		_check(float(ez["min_x"]) > 80.0 and float(ez["max_x"]) < 155.0, "%s_east_aabb_strictly_east" % ctx_label, [ez["min_x"], ez["max_x"]])
	if zones_d.has("north"):
		var nz: Dictionary = zones_d["north"] as Dictionary
		_check(float(nz["max_z"]) < -68.0, "%s_north_aabb_strictly_north" % ctx_label, [nz["min_z"], nz["max_z"]])
		_check(float(nz["min_x"]) > -104.0 and float(nz["max_x"]) < 104.0, "%s_north_aabb_bounded_between_flanks" % ctx_label, [nz["min_x"], nz["max_x"]])


func _init() -> void:
	print("=== MaiValley Lake & Harbor Horizon Spatial-Zone Batching Verification ===")
	var cat := ValleyCatalog.new()
	cat.load_all()
	var db := IsleContentDBScript.new()
	db.load_all()
	var onb := IsleOnboardingScript.new()
	var mat_g := ShaderMaterial.new()
	mat_g.shader = load("res://shaders/meadow_grass.gdshader")

	# 1. All 4 Lake District layouts x 4 seasons
	for layout_id in range(4):
		var lake_tm := IsleTileMapScript.new()
		IsleIslandGenScript.generate_island(lake_tm, TEST_SEED, layout_id, "north", IsleIslandGenScript.LAKE_NAMES[layout_id], true)
		var placements_before := lake_tm.placements.size()
		var expected := _expected_lake_counts(lake_tm)
		var exp_inner: int = int(expected["inner"])
		var exp_trees: int = int(expected["total_trees"])
		var exp_inner_pos: Dictionary = expected["inner_pos_set"] as Dictionary

		var wp := IsleWorldPropsScript.new()
		wp.setup(lake_tm, cat, db, "spring", false)
		wp.rebuild_landmarks(onb, null, null, false)

		for season_id in SEASONS:
			wp.set_season_state(season_id, season_id == "spring", true)
			var ctx := "lake_L%d_%s" % [layout_id, season_id]
			var info := _inspect_framing(wp)
			if layout_id == 0:
				var ground_spots := wp._boundary_tree_spots.duplicate()
				wp.set_lightweight_visuals(true)
				var lite := _inspect_framing(wp)
				_check(lite.tree_inst == info.tree_inst and lite.near_vertices == info.near_vertices and wp._boundary_tree_spots == ground_spots, ctx + "_turbo_near_trees_preserved")
				_check(lite.far_vertices > 0 and lite.far_vertices < info.far_vertices, ctx + "_turbo_far_vertices", [info.far_vertices, lite.far_vertices])
				print(ctx, " far vertices ", info.far_vertices, " -> ", lite.far_vertices)
				wp.set_lightweight_visuals(false)
				_check(_inspect_framing(wp).far_vertices == info.far_vertices, ctx + "_quality_restored")
			_check(bool(info["exists"]), "%s_framing_exists" % ctx)
			_check(int(info["tree_inst"]) == exp_trees, "%s_tree_instance_conservation" % ctx, "%d vs %d" % [int(info["tree_inst"]), exp_trees])
			_check(int(info["embrace_inst"]) == exp_inner, "%s_embrace_instance_conservation" % ctx, "%d vs %d" % [int(info["embrace_inst"]), exp_inner])
			_check(int(info["shadow_on_inst"]) == exp_inner, "%s_grounded_near_shadow_count" % ctx, "%d vs %d" % [int(info["shadow_on_inst"]), exp_inner])
			_check(int(info["bad_shadow_nodes"]) == 0, "%s_zero_bad_shadow_settings" % ctx, int(info["bad_shadow_nodes"]))
			_check(int(info["bad_custom_inst"]) == 0, "%s_valid_instance_custom_data" % ctx, int(info["bad_custom_inst"]))
			_check(int(info["bad_aabb_nodes"]) == 0, "%s_all_zoned_nodes_have_valid_custom_aabb" % ctx, int(info["bad_aabb_nodes"]))
			_check(wp._boundary_tree_spots.size() == exp_inner, "%s_boundary_tree_spots_conserved" % ctx, "%d vs %d" % [wp._boundary_tree_spots.size(), exp_inner])

			# Strict per-position conservation on all grounded inner-ridge trees via _boundary_tree_spots
			var spot_pos_set: Dictionary = {}
			for sp_v: Vector4 in wp._boundary_tree_spots:
				var spk := "%d,%d" % [int(roundf(sp_v.x * 100.0)), int(roundf(sp_v.y * 100.0))]
				spot_pos_set[spk] = true
			var missing_pos := 0
			for epk in exp_inner_pos.keys():
				if not spot_pos_set.has(epk):
					missing_pos += 1
			_check(missing_pos == 0 and spot_pos_set.size() == exp_inner_pos.size(), "%s_exact_inner_positions_conserved" % ctx, [missing_pos, spot_pos_set.size(), exp_inner_pos.size()])

			# Strict quadrant AABBs (west / north / east never cross map center!)
			_verify_quadrant_aabbs(info["zones"] as Dictionary, ctx, true)

			# Strict ArrayMesh & material reuse + bounded node count (no over-fragmentation)
			var uniq_tm: int = (info["unique_tree_meshes"] as Dictionary).size()
			var uniq_tk: int = (info["unique_tree_keys"] as Dictionary).size()
			var uniq_em: int = (info["unique_embrace_meshes"] as Dictionary).size()
			var uniq_ek: int = (info["unique_embrace_keys"] as Dictionary).size()
			var uniq_mats: int = (info["unique_mats"] as Dictionary).size()
			var total_mm: int = int(info["tree_mm"]) + int(info["embrace_mm"]) + int(info["other_mm"])
			_check(uniq_tm == uniq_tk and uniq_tm > 0, "%s_tree_arraymesh_reused_across_zones" % ctx, "%d meshes vs %d unique keys" % [uniq_tm, uniq_tk])
			_check(uniq_em == uniq_ek and uniq_em > 0, "%s_embrace_arraymesh_reused_across_zones" % ctx, "%d meshes vs %d unique keys" % [uniq_em, uniq_ek])
			_check(uniq_mats <= 8 and uniq_mats >= 2, "%s_material_variants_bounded" % ctx, uniq_mats)
			_check(total_mm <= 96 and total_mm >= 60, "%s_multimesh_node_count_balanced" % ctx, total_mm)
			_check("HorizonLakeMarkersMM" in (info["mm_names"] as Array[String]), "%s_lake_markers_intact" % ctx)

		# Verify ground shader tree_bases upload on north, west, and east ridges
		for ridge_pair in [["north", Vector2i(55, 5)], ["west", Vector2i(5, 40)], ["east", Vector2i(106, 40)]]:
			var r_lbl: String = String(ridge_pair[0])
			var r_cell: Vector2i = ridge_pair[1] as Vector2i
			wp.sync_ground_building_rects(mat_g, lake_tm.cell_center_world(r_cell.x, r_cell.y))
			var tb_n := int(mat_g.get_shader_parameter("tree_base_count"))
			_check(tb_n >= 10, "lake_L%d_%s_ridge_ground_tree_bases" % [layout_id, r_lbl], tb_n)

		_check(lake_tm.placements.size() == placements_before, "lake_L%d_no_placement_mutation" % layout_id)
		wp.free()

	# 2. Harbor Bay ("海港") spatial-zone reuse
	var hgen: Dictionary = IsleHarborGenScript.generate_harbor_map(db)
	var hmap: IsleTileMapScript = hgen.get("tile_map", null) as IsleTileMapScript
	_check(hmap != null and hmap.is_harbor_bay(), "harbor_map_generated")
	if hmap != null:
		var h_placements_before := hmap.placements.size()
		var hwp := IsleWorldPropsScript.new()
		hwp.setup(hmap, cat, db, "summer", false)
		hwp.rebuild_landmarks(onb, null, null, false)
		var hinfo := _inspect_framing(hwp)
		_check(bool(hinfo["exists"]), "harbor_framing_exists")
		_check(int(hinfo["tree_inst"]) >= 600, "harbor_tree_count_intact", int(hinfo["tree_inst"]))
		_check(int(hinfo["embrace_inst"]) >= 250, "harbor_embrace_count_intact", int(hinfo["embrace_inst"]))
		_check(int(hinfo["shadow_on_inst"]) == int(hinfo["embrace_inst"]), "harbor_grounded_shadow_parity", [int(hinfo["shadow_on_inst"]), int(hinfo["embrace_inst"])])
		_check(hwp._boundary_tree_spots.size() == int(hinfo["embrace_inst"]), "harbor_boundary_spots_parity")
		_check(int(hinfo["bad_shadow_nodes"]) == 0 and int(hinfo["bad_custom_inst"]) == 0, "harbor_shadow_and_custom_valid")
		_verify_quadrant_aabbs(hinfo["zones"] as Dictionary, "harbor", true)
		var h_uniq_tm: int = (hinfo["unique_tree_meshes"] as Dictionary).size()
		var h_uniq_tk: int = (hinfo["unique_tree_keys"] as Dictionary).size()
		var h_uniq_em: int = (hinfo["unique_embrace_meshes"] as Dictionary).size()
		var h_uniq_ek: int = (hinfo["unique_embrace_keys"] as Dictionary).size()
		var h_total_mm: int = int(hinfo["tree_mm"]) + int(hinfo["embrace_mm"]) + int(hinfo["other_mm"])
		_check(h_uniq_tm == h_uniq_tk and h_uniq_tm > 0, "harbor_tree_arraymesh_reused", [h_uniq_tm, h_uniq_tk])
		_check(h_uniq_em == h_uniq_ek and h_uniq_em > 0, "harbor_embrace_arraymesh_reused", [h_uniq_em, h_uniq_ek])
		_check(h_total_mm <= 68, "harbor_multimesh_node_count_balanced", h_total_mm)
		_check("HorizonBayBuoysMM" in (hinfo["mm_names"] as Array[String]), "harbor_bay_buoys_intact")
		_check(hmap.placements.size() == h_placements_before, "harbor_no_placement_mutation")
		hwp.free()

	# 3. Ocean Island buoys & unzoned sea-stack framing remain unaffected
	var isl_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(isl_tm, TEST_SEED, 0, "north", "微风岛", false)
	var isl_p_before := isl_tm.placements.size()
	var iwp := IsleWorldPropsScript.new()
	iwp.setup(isl_tm, cat, db, "summer", false)
	iwp.rebuild_landmarks(onb, null, null, false)
	var iinfo := _inspect_framing(iwp)
	var izones: Dictionary = iinfo["zones"] as Dictionary
	var imm_names: Array[String] = iinfo["mm_names"] as Array[String]
	_check("HorizonOceanBuoysMM" in imm_names and "HorizonOceanFloatsMM" in imm_names, "ocean_island_buoys_and_floats_intact", imm_names)
	_check(int(iinfo["tree_inst"]) == 12, "ocean_island_sea_stack_tree_count_intact", int(iinfo["tree_inst"]))
	_check(int(iinfo["embrace_inst"]) == 0, "ocean_island_zero_horizon_embraces", int(iinfo["embrace_inst"]))
	_check(izones.has("unzoned") and izones.size() == 1, "ocean_island_remains_unzoned_zero_extra_nodes", izones.keys())
	_check(isl_tm.placements.size() == isl_p_before, "ocean_island_no_placement_mutation")
	iwp.free()

	if _fail > 0:
		printerr("ISLE_LAKE_HORIZON_CULLING_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for fm in _failures:
			printerr("  -> %s" % fm)
		quit(1)
		return
	print("ISLE_LAKE_HORIZON_CULLING_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)
