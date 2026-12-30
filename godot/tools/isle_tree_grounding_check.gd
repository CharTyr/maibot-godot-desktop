extends SceneTree
## Headless verification for Tree-to-Tile Grounding & Biome-Distinct Tree Silhouettes (Lake District vs Ocean Island).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTree3D = preload("res://scripts/isle/world/isle_tree_3d.gd")
const IslePlant3D = preload("res://scripts/isle/world/isle_plant_3d.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

var _pass: int = 0
var _fail: int = 0


func _check(ok: bool, label: String, detail: Variant = "") -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
		push_error("[FAIL] %s %s" % [label, str(detail)])


func _check_tree_blocks() -> void:
	# 地块 (1,1) 的 3.2 米邻域内有 64 棵树，覆盖原本会被截断的稠密林地。
	var map := IsleTileMapScript.new()
	var spots: Array[Vector4] = []
	for z in range(2, 10):
		for x in range(2, 10):
			var pos := map.cell_center_world(x, z)
			spots.append(Vector4(pos.x, pos.z, 1.32, 3.75))
	var image := IsleWorldPropsScript._tree_base_image(spots)
	var row := IsleWorldPropsScript.TREE_BLOCK_COLS + 1
	_check(int(image.get_pixel(0, row).r) == 64, "dense_block_preserves_all_64_tree_bases")
	_check(int(image.get_pixel(0, 0).r) == 16, "neighbor_block_includes_crossing_root_shade")
	_check(int(image.get_pixel(0, row * 3).r) == 0, "distant_block_skips_unrelated_trees")
	var exact := true
	for i in spots.size():
		var s := spots[i]
		exact = exact and image.get_pixel(i + 1, row).is_equal_approx(Color(s.x, s.y, s.z, s.w))
	_check(exact, "root_coordinates_height_style_and_scale_retained")


func _init() -> void:
	print("=== MaiValley Tree Grounding & Biome Silhouette Verification ===")
	var cat := ValleyCatalog.new()
	cat.load_all()

	# 1. Verify all 14 biome archetypes build valid meshes with roots penetrating cleanly below y=0
	var all_arches: Array[String] = [
		"lake_spruce", "lake_scots_pine", "lake_fir", "lake_birch", "lake_maple", "lake_willow", "lake_orchard",
		"island_oak", "island_banyan", "island_linden", "island_black_pine", "island_cedar", "island_orchard", "island_palm",
	]
	for arch in all_arches:
		for season_id in ["summer", "autumn", "winter"]:
			var holder := Node3D.new()
			var mi := IsleTree3D.build_tree(holder, arch, season_id, season_id == "summer", 0, cat, true)
			_check(mi != null and mi.mesh != null and mi.mesh.get_surface_count() >= 2, "tree_mesh_built_%s_%s" % [arch, season_id])
			if mi != null and mi.mesh != null:
				var aabb := mi.mesh.get_aabb()
				_check(aabb.position.y <= -0.04, "roots_penetrate_below_ground_%s_%s" % [arch, season_id], aabb.position.y)
				_check(aabb.end.y >= 4.2, "sheltering_crown_height_%s_%s" % [arch, season_id], aabb.end.y)
			holder.free()

	# 2. Verify biome separation: Lake District vs Ocean Island
	var lake_set: Dictionary = {}
	var island_set: Dictionary = {}
	for i in range(120):
		var h: int = absi(i * 73856093 ^ (i * 13 + 7) * 19349663)
		for kind in ["hardwood_tree", "cedar_tree", "fruit_tree"]:
			var la := IsleTree3D.resolve_archetype(kind, "", true, (i % 4 == 0), h)
			var ia := IsleTree3D.resolve_archetype(kind, "", false, false, h)
			_check(la.begins_with("lake_"), "lake_archetype_prefix", la)
			_check(ia.begins_with("island_"), "island_archetype_prefix", ia)
			lake_set[la] = true
			island_set[ia] = true
	_check(lake_set.size() == 7, "lake_district_all_7_silhouettes_reachable", lake_set.keys())
	_check(island_set.size() == 6, "ocean_island_all_6_land_silhouettes_reachable", island_set.keys())
	_check(IsleTree3D.resolve_archetype("palm_tree", "", false, false, 42) == "island_palm", "palm_tree_resolves_island_palm")

	# 3. Evergreen conifers & tropical palms stay evergreen in Autumn (never foliage_meadow remap yellow!)
	for ev_arch in ["lake_spruce", "lake_scots_pine", "lake_fir", "island_black_pine", "island_cedar", "island_palm"]:
		var pal: Dictionary = IsleTree3D._resolve_foliage_ramps(ev_arch, "autumn", false)
		_check(String(pal["top"]) != "foliage_meadow" and String(pal["mid"]) != "foliage_meadow", "evergreen_autumn_immunity_" + ev_arch, pal)

	# 4. Asymmetric palm fruit offsets mirror cleanly between variant 0 and variant 1
	var p0: Array[Vector3] = IsleTree3D.get_fruit_offsets("island_palm", 0)
	var p1: Array[Vector3] = IsleTree3D.get_fruit_offsets("island_palm", 1)
	_check(p0.size() == 3 and p1.size() == 3, "palm_has_3_coconut_sockets")
	_check(is_equal_approx(p0[0].x, -p1[0].x) and absf(p0[0].x) > 0.2, "palm_coconuts_mirror_cleanly", [p0[0], p1[0]])

	# 5. Foreground grass/moss/snow embrace builds cleanly for every species & season
	for sp in ["oak", "pine", "birch", "apple", "stump", "palm"]:
		for seas in ["spring", "summer", "autumn", "winter"]:
			var h_em := Node3D.new()
			IslePlant3D.build_tree_grounding_embrace(h_em, sp, seas, true, 0, cat, false)
			_check(h_em.get_child_count() == 1, "embrace_built_%s_%s" % [sp, seas])
			h_em.free()

	# 6. Ocean Island beach palms vs Lake District zero palms + ground shader upload parity
	var tm_island := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm_island, 202608, 0, "north", "微风岛", false)
	var island_palms: int = 0
	var bad_palm_ground: int = 0
	for pv in tm_island.placements.values():
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) == "palm_tree":
			island_palms += 1
			var pd := pv as Dictionary
			if tm_island.get_ground(int(pd.get("cx", 0)), int(pd.get("cz", 0))) != IsleTileMapScript.Ground.BEACH:
				bad_palm_ground += 1
	_check(island_palms >= 6, "ocean_island_spawns_beach_palms", island_palms)
	_check(bad_palm_ground == 0, "all_ocean_island_palms_on_beach_sand", bad_palm_ground)
	_check(IsleTreesScript.is_tree_kind("palm_tree") and IsleTreesScript.is_fruit_tree({"kind": "palm_tree"}), "palm_tree_supported_by_isle_trees")

	var tm_lake := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm_lake, 202607, 0, "north", "松岚湖", true)
	var lake_palms: int = 0
	for pv in tm_lake.placements.values():
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) == "palm_tree":
			lake_palms += 1
	_check(lake_palms == 0, "lake_district_has_zero_tropical_palms", lake_palms)

	# 7. Ground shader tree_bases sync & inner boundary tree shadows
	var db := IsleContentDBScript.new()
	db.load_all()
	var onb := IsleOnboardingScript.new()
	var wp := IsleWorldPropsScript.new()
	wp.setup(tm_lake, cat, db)
	wp.set_season_id("winter")
	wp.rebuild_landmarks(onb, null, null, false)
	var mat_g := ShaderMaterial.new()
	mat_g.shader = load("res://shaders/meadow_grass.gdshader")
	var has_tree_sampler := false
	for shader_param in mat_g.shader.get_shader_uniform_list():
		if shader_param.name == "tree_bases" and shader_param.type == TYPE_OBJECT:
			has_tree_sampler = true
	_check(has_tree_sampler, "meadow_shader_compiles_with_tree_sampler")
	var north_w := tm_lake.cell_center_world(55, 5)
	wp.sync_ground_building_rects(mat_g, north_w)
	var tb_cnt: int = int(mat_g.get_shader_parameter("tree_base_count"))
	_check(tb_cnt >= 16, "boundary_ridge_trees_uploaded_to_ground_shader", tb_cnt)
	_check_tree_blocks()
	var tree_tex := mat_g.get_shader_parameter("tree_bases") as ImageTexture
	_check(tree_tex != null and tb_cnt >= wp._boundary_tree_spots.size(), "all_ridge_zones_share_one_tree_texture")
	wp.sync_ground_building_rects(mat_g, tm_lake.cell_center_world(105, 65))
	_check(mat_g.get_shader_parameter("tree_bases") == tree_tex and mat_g.get_shader_parameter("tree_base_count") == tb_cnt,
		"camera_pan_keeps_tree_grounding_data")
	var removed := false
	for pid in tm_lake.placements:
		if IsleTreesScript.is_tree_kind(tm_lake.placements[pid].kind):
			tm_lake.remove_placement(pid)
			removed = true
			break
	wp.sync_ground_building_rects(mat_g, north_w)
	_check(removed and mat_g.get_shader_parameter("tree_base_count") == tb_cnt - 1, "tree_removal_updates_grounding")
	var bh := wp._landmarks_root.get_node_or_null("BoundaryHorizonFraming")
	var shadow_on_cnt: int = 0
	if bh != null:
		for ch in bh.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			if mi != null and mi.name == "TreeSculptMesh" and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
				shadow_on_cnt += 1
		for ch_mm in bh.find_children("*", "MultiMeshInstance3D", true, false):
			var mmi := ch_mm as MultiMeshInstance3D
			if mmi != null and mmi.multimesh != null and mmi.name.begins_with("HorizonTrees_") and mmi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
				shadow_on_cnt += mmi.multimesh.instance_count
	_check(shadow_on_cnt >= 40, "inner_boundary_ridge_trees_cast_shadows", shadow_on_cnt)
	wp.free()

	print("ISLE_TREE_GROUNDING_CHECK pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
