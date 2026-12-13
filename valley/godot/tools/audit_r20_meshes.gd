extends SceneTree
## Mai Valley v3 (r20) · 全引擎几何网格 + 程序化 UGC + 复合游程地形 + 跨玩家合成代理体 三角面绕序与零退化审计器
## 审计覆盖:
##   1. 全部 .glb 静态积木网格
##   2. 全部内置 ugc_procedural 蓝图网格 (含不同参数与种子)
##   3. RoomShellBuilder 室内壳体 + 3D 开窗隐形遮阳罩 (WindowShadowRoofGobo)
##   4. OutdoorBuildingBuilder 参数化多层小屋 (gable / hip / mansard)
##   5. ValleyTerrainGrid 3 复合刚体游程地形网格 (高台悬崖、45°削角、水脉瀑布、6阶青石坡道)
##   6. ValleyHomePackage 跨玩家未知外部资产即时合成的 3 类 3D 像素代理体 (seat / lamp / keepsake chest) + 玩家自制原语蓝图

var total_meshes: int = 0
var total_surfaces: int = 0
var total_triangles: int = 0
var degenerate_triangles: int = 0
var inverted_normals: int = 0
var failed_items: Array[String] = []


func _init() -> void:
	call_deferred("_run_audit")


func _audit_mesh(mesh: Mesh, tag: String) -> void:
	if mesh == null:
		return
	total_meshes += 1
	for s_idx in range(mesh.get_surface_count()):
		if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(s_idx) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		total_surfaces += 1
		var arr: Array = mesh.surface_get_arrays(s_idx)
		if arr.is_empty():
			continue
		var verts_v: Variant = arr[Mesh.ARRAY_VERTEX]
		var norms_v: Variant = arr[Mesh.ARRAY_NORMAL]
		if not (verts_v is PackedVector3Array):
			continue
		var verts: PackedVector3Array = verts_v
		var has_norms: bool = (norms_v is PackedVector3Array) and ((norms_v as PackedVector3Array).size() == verts.size())
		var norms: PackedVector3Array = norms_v if has_norms else PackedVector3Array()

		var idx_v: Variant = arr[Mesh.ARRAY_INDEX]
		var has_idx: bool = (idx_v is PackedInt32Array) and not (idx_v as PackedInt32Array).is_empty()
		var indices: PackedInt32Array = idx_v if has_idx else PackedInt32Array()
		var tri_cnt: int = (indices.size() / 3) if has_idx else (verts.size() / 3)

		for ti in range(tri_cnt):
			var i0: int = indices[ti * 3] if has_idx else (ti * 3)
			var i1: int = indices[ti * 3 + 1] if has_idx else (ti * 3 + 1)
			var i2: int = indices[ti * 3 + 2] if has_idx else (ti * 3 + 2)
			var v0: Vector3 = verts[i0]
			var v1: Vector3 = verts[i1]
			var v2: Vector3 = verts[i2]

			# Godot 4 顺时针正面绕序: (v2 - v0).cross(v1 - v0) 指向外法线!
			var face_cross: Vector3 = (v2 - v0).cross(v1 - v0)
			var area2: float = face_cross.length()
			total_triangles += 1
			if area2 <= 1e-7 or is_nan(area2) or is_inf(area2):
				degenerate_triangles += 1
				if failed_items.size() < 20:
					failed_items.append("DEGENERATE:%s:s%d:t%d" % [tag, s_idx, ti])
				continue
			if has_norms:
				var avg_n: Vector3 = (norms[i0] + norms[i1] + norms[i2])
				if avg_n.length_squared() > 1e-6:
					if face_cross.normalized().dot(avg_n.normalized()) < -0.15:
						inverted_normals += 1
						if failed_items.size() < 20:
							failed_items.append("INVERTED:%s:s%d:t%d" % [tag, s_idx, ti])


func _audit_node_tree(node: Node, tag: String) -> void:
	if node == null:
		return
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			_audit_mesh(mi.mesh, "%s/%s" % [tag, mi.name])
	for c in node.get_children():
		_audit_node_tree(c, tag)


func _run_audit() -> void:
	var catalog: ValleyCatalog = ValleyCatalog.new()
	catalog.load_all()

	# 1. 全部 Catalog 积木 (.glb + ugc_procedural)
	var ids: Array = catalog.blocks.keys()
	ids.sort()
	for bid_v in ids:
		var bid: String = String(bid_v)
		var b_meta: Dictionary = catalog.get_block(bid)
		if catalog.is_ugc_procedural(bid):
			var pkg: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(catalog, b_meta, int(b_meta.get("default_seed", 101)), {})
			_audit_mesh(pkg.get("mesh", null), "ugc:" + bid)
		else:
			var ps: PackedScene = catalog.get_cached_glb_scene(bid)
			if ps != null:
				var inst: Node = ps.instantiate()
				_audit_node_tree(inst, "glb:" + bid)
				inst.free()

	# 2. 室内参数化壳体 + 3D 开窗隐形遮阳罩 (WindowShadowRoofGobo)
	var rs_spec: Dictionary = {"width_m": 16.0, "depth_m": 10.5, "wall_height_m": 4.4, "theme": "oak_warm", "door_x": 0.0}
	var room_n: Node3D = RoomShellBuilder.build_room_node(rs_spec, catalog)
	_audit_node_tree(room_n, "room_shell")
	var shaft_mat: ShaderMaterial = ShaderMaterial.new()
	shaft_mat.shader = load("res://shaders/window_light_shaft.gdshader")
	var win_rig: Node3D = RoomShellBuilder.build_indoor_window_lighting_rig(
		rs_spec,
		[{"id": "in_window_curtains_large", "pos": Vector3(-3.5, 2.2, -5.2), "rot_y": 0.0}],
		Vector3(0.3, 0.78, 0.52).normalized(),
		catalog,
		shaft_mat
	)
	_audit_node_tree(win_rig, "window_shadow_rig")
	win_rig.free()
	room_n.free()

	# 3. 室外参数化建筑 (三种屋顶全覆盖)
	for rt in ["gable", "hip", "mansard"]:
		var b_n: Node3D = OutdoorBuildingBuilder.build_building_node({
			"id": "audit_" + rt, "pos": [0, 0, 0], "width_m": 5.2, "depth_m": 3.6,
			"floors": 2, "roof_type": rt, "theme": "timber_cream", "jetty_2f": true
		}, catalog, true)
		_audit_node_tree(b_n, "outdoor_bldg_" + rt)
		b_n.free()

	# 4. 复合游程地形网格 (高台、45°削角、瀑布、坡道)
	var mat_g: ShaderMaterial = ShaderMaterial.new()
	mat_g.shader = load("res://shaders/meadow_grass.gdshader")
	var tg: ValleyTerrainGrid = ValleyTerrainGrid.new()
	tg.setup(catalog, mat_g)
	var g_dict: Dictionary = tg.create_default_flat_grid()
	tg.load_from_dict(g_dict)
	tg.edit_cliff_delta(4, 3, 1)
	tg.edit_cliff_delta(5, 3, 1)
	tg.edit_toggle_chamfer(4, 3)
	tg.edit_set_water(4, 4, true)
	tg.edit_toggle_ramp(5, 4)
	_audit_node_tree(tg, "terrain_grid_r20")
	tg.free()

	# 5. ValleyHomePackage 跨玩家未知外部资产代理体 (seat / lamp / chest) + 自制原语家具蓝图
	var proxy_cases: Array[Dictionary] = [
		{"id": "audit_proxy_seat", "hint": {"size": [0.88, 0.96, 0.84], "tags": ["seating"]}},
		{"id": "audit_proxy_lamp", "hint": {"size": [0.64, 1.38, 0.64], "tags": ["lighting"]}},
		{"id": "audit_proxy_chest", "hint": {"size": [1.02, 0.88, 0.78], "tags": ["decor"]}}
	]
	for pc in proxy_cases:
		var p_bp: Dictionary = ValleyHomePackage.synthesize_guest_proxy_blueprint(String(pc["id"]), pc["hint"], {}, catalog)
		var reg_p: String = catalog.register_ugc_blueprint(p_bp, false)
		var pkg_p: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(catalog, catalog.get_block(reg_p), 101, {})
		_audit_mesh(pkg_p.get("mesh", null), "guest_proxy:" + reg_p)

	var guest_bundle: Dictionary = load("res://scripts/main_valley_v3.gd")._build_visited_atelier_guest_home_bundle()
	var prep_g: Dictionary = ValleyHomePackage.prepare_and_sanitize_guest_bundle(guest_bundle, catalog, null, false)
	for g_bid in prep_g.get("registered_blueprints", []):
		var pkg_g: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(catalog, catalog.get_block(String(g_bid)), 101, {})
		_audit_mesh(pkg_g.get("mesh", null), "guest_custom_ugc:" + String(g_bid))

	UgcProceduralAssetBuilder.clear_package_cache()

	var report: Dictionary = {
		"engine": "Mai Valley v3 (r20)",
		"total_meshes": total_meshes,
		"total_surfaces": total_surfaces,
		"total_triangles": total_triangles,
		"degenerate_triangles": degenerate_triangles,
		"inverted_normals": inverted_normals,
		"failed_items": failed_items,
		"zero_defects": (degenerate_triangles == 0 and inverted_normals == 0)
	}
	print("[R20_MESH_AUDIT] " + JSON.stringify(report))
	quit(0 if (degenerate_triangles == 0 and inverted_normals == 0) else 1)
