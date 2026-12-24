extends SceneTree
## Mai Valley v3 (r21) · 全引擎几何网格 + 程序化隔断墙/可变采光窗 + 多房间分段护墙壳体 + 11款手持3D像素道具 + 复合地形 + 合成代理体 零缺陷审计器

const CoplanarFaces = preload("res://tools/coplanar_faces.gd")
var checked_assets := 0
var conflicts: Array[String] = []
var total_meshes: int = 0
var total_surfaces: int = 0
var total_triangles: int = 0
var degenerate_triangles: int = 0
var inverted_normals: int = 0
var failed_items: Array[String] = []


func _init() -> void:
	call_deferred("_run_audit")


func _audit_mesh(mesh: Mesh, tag: String, faces: CoplanarFaces = null, xf: Transform3D = Transform3D.IDENTITY) -> void:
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

		var uv: Variant = arr[Mesh.ARRAY_TEX_UV]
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

			var face_cross: Vector3 = (v2 - v0).cross(v1 - v0)
			var area2: float = face_cross.length()
			total_triangles += 1
			if area2 <= 1e-7 or is_nan(area2) or is_inf(area2):
				degenerate_triangles += 1
				if failed_items.size() < 20:
					failed_items.append("DEGENERATE:%s:s%d:t%d" % [tag, s_idx, ti])
				continue
			if faces != null:
				# 色板网格的每个三角形使用同一 UV 色点。
				faces.add_triangle(xf * v0, xf * v1, xf * v2, total_surfaces, uv[i0] if uv != null else Vector2.ZERO)
			if has_norms:
				var avg_n: Vector3 = (norms[i0] + norms[i1] + norms[i2])
				if avg_n.length_squared() > 1e-6:
					if face_cross.normalized().dot(avg_n.normalized()) < -0.15:
						inverted_normals += 1
						if failed_items.size() < 20:
							failed_items.append("INVERTED:%s:s%d:t%d" % [tag, s_idx, ti])


func _audit_node_tree(node: Node, tag: String, faces: CoplanarFaces = null, xf: Transform3D = Transform3D.IDENTITY) -> void:
	if node == null:
		return
	if node is Node3D:
		xf = xf * node.transform
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			_audit_mesh(mi.mesh, "%s/%s" % [tag, mi.name], faces, xf)
	for c in node.get_children():
		_audit_node_tree(c, tag, faces, xf)


func _check_faces(faces: CoplanarFaces, tag: String) -> void:
	checked_assets += 1
	var hit := faces.find_conflict()
	if not hit.is_empty():
		conflicts.append(tag)
		print("COPLANAR ", tag, " ", hit)


func _check_detector() -> void:
	# 同一斜面上的异色覆盖必须报错。共边、同色、分层和内部接缝应放行。
	var a := Vector3.ZERO
	var b := Vector3.RIGHT
	var c := Vector3(0, 0.25, 1)
	var faces := CoplanarFaces.new()
	faces.add_triangle(a, b, c, 0, Vector2.ZERO)
	faces.add_triangle(b + c, c, b, 0, Vector2.ONE)
	faces.add_triangle(a, b, c, 0, Vector2.ZERO)
	faces.add_triangle(a + Vector3.UP, b + Vector3.UP, c + Vector3.UP, 1, Vector2.ONE)
	if not faces.find_conflict().is_empty():
		failed_items.append("DETECTOR:separate_faces")
	faces.add_triangle(a, b * 0.5, c * 0.5, 0, Vector2.ONE)
	if not faces.find_conflict().has("point"):
		failed_items.append("DETECTOR:visible_overlap")
	faces.add_triangle(Vector3(-5, 0.5, -5), Vector3(10, 0.5, -5), Vector3(-5, 0.5, 10), 1, Vector2.ZERO)
	if not faces.find_conflict().is_empty():
		failed_items.append("DETECTOR:hidden_overlap")


func _audit_package(pkg: Dictionary, tag: String) -> void:
	var faces := CoplanarFaces.new()
	_audit_mesh(pkg.get("mesh"), tag, faces)
	_check_faces(faces, tag)


func _run_audit() -> void:
	_check_detector()
	var catalog: ValleyCatalog = ValleyCatalog.new()
	catalog.load_all()

	# 1. 全部 Catalog 积木 (.glb + ugc_procedural 含 r21 室内隔断墙与百变四格采光木窗)
	var ids: Array = catalog.blocks.keys()
	ids.sort()
	for bid_v in ids:
		var bid: String = String(bid_v)
		var b_meta: Dictionary = catalog.get_block(bid)
		if catalog.is_ugc_procedural(bid):
			var pkg: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(catalog, b_meta, int(b_meta.get("default_seed", 101)), {})
			_audit_package(pkg, "ugc:" + bid)
			continue
		var faces := CoplanarFaces.new()
		if catalog.is_palette_mesh(bid):
			_audit_mesh(catalog.get_palette_array_mesh(bid), "palette:" + bid, faces)
		else:
			var ps: PackedScene = catalog.get_cached_glb_scene(bid)
			if ps != null:
				var inst: Node = ps.instantiate()
				_audit_node_tree(inst, "glb:" + bid, faces)
				inst.free()
		_check_faces(faces, bid)

	# 同一蓝图在场景中可能使用不同尺寸或种子。
	var seen := {}
	for file in DirAccess.get_files_at("res://scenes_data"):
		if not file.ends_with(".json"):
			continue
		var scene: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://scenes_data/" + file))
		if not scene is Dictionary:
			failed_items.append("INVALID_SCENE:" + file)
			continue
		for entry in scene.get("blocks", []):
			var bid := String(entry.get("id", ""))
			if not catalog.is_ugc_procedural(bid):
				continue
			var meta := catalog.get_block(bid)
			var seed_value := int(entry.get("ugc_seed", meta.get("default_seed", 101)))
			var params: Dictionary = entry.get("ugc_params", {})
			var key := JSON.stringify([bid, seed_value, params])
			if seen.has(key) or (params.is_empty() and seed_value == int(meta.get("default_seed", 101))):
				continue
			seen[key] = true
			var pkg := UgcProceduralAssetBuilder.build_ugc_package(catalog, meta, seed_value, params)
			_audit_package(pkg, "%s/%s" % [file, entry.get("inst_uid", bid)])

	# 2. r21 室内多房间分区护墙/地板壳体 + 后墙/左墙/右墙多方位三维采光束
	var rs_spec: Dictionary = {
		"width_m": 16.0,
		"depth_m": 10.5,
		"wall_height_m": 4.6,
		"theme": "oak_warm",
		"door_x": 0.0,
		"floor_zones": [
			{"min_x": 1.5, "max_x": 8.0, "min_z": -5.25, "max_z": 1.0, "theme": "terracotta_bakery"},
			{"min_x": -8.0, "max_x": -2.5, "min_z": -5.25, "max_z": 0.5, "theme": "blush_walnut"}
		],
		"wall_zones": {
			"back_left": "blush_walnut",
			"back_right": "terracotta_bakery",
			"right": "terracotta_bakery"
		}
	}
	var room_n: Node3D = RoomShellBuilder.build_room_node(rs_spec, catalog)
	_audit_node_tree(room_n, "room_shell_r21_multizone")
	var shaft_mat: ShaderMaterial = ShaderMaterial.new()
	shaft_mat.shader = load("res://shaders/window_light_shaft.gdshader")
	var win_rig: Node3D = RoomShellBuilder.build_indoor_window_lighting_rig(
		rs_spec,
		[
			{"id": "in_window_curtains_large", "pos": Vector3(-3.5, 2.4, -5.2), "rot_y": 0.0, "aperture_w": 2.4},
			{"id": "ugc_indoor_daylight_window", "pos": Vector3(7.98, 2.5, -1.8), "rot_y": -90.0, "aperture_w": 2.6}
		],
		Vector3(0.3, 0.78, 0.52).normalized(),
		catalog,
		shaft_mat
	)
	_audit_node_tree(win_rig, "window_shadow_rig_r21")
	win_rig.free()
	room_n.free()

	# 3. 全部 11 款手持 3D 像素微缩道具 (含 r21 新增雨伞、洒水壶、画笔调色盘)
	for pid in ValleyPropForge.list_supported_props():
		var p_node: Node3D = ValleyPropForge.build_handheld_prop_node(catalog, pid)
		if p_node != null:
			_audit_node_tree(p_node, "handheld_prop:" + pid)
			p_node.free()

	# 4. 室外参数化建筑 (三种屋顶全覆盖)
	for rt in ["gable", "hip", "mansard"]:
		var b_n: Node3D = OutdoorBuildingBuilder.build_building_node({
			"id": "audit_" + rt, "pos": [0, 0, 0], "width_m": 5.2, "depth_m": 3.6,
			"floors": 2, "roof_type": rt, "theme": "timber_cream", "jetty_2f": true
		}, catalog, true)
		_audit_node_tree(b_n, "outdoor_bldg_" + rt)
		b_n.free()
	for wm in ["left_l", "right_l", "rear_t"]:
		var bw_n: Node3D = OutdoorBuildingBuilder.build_building_node({
			"id": "audit_wing_" + wm, "pos": [0, 0, 0], "width_m": 5.6, "depth_m": 4.0,
			"floors": 2, "roof_type": "gambrel", "theme": "harbor_navy_inn",
			"wing_mode": wm, "has_exterior_stair": true, "recessed_porch": true
		}, catalog, false)
		_audit_node_tree(bw_n, "outdoor_bldg_wing_" + wm)
		bw_n.free()
	var stall_bp: Dictionary = catalog.get_block("ugc_market_stall")
	for gm_s in ["florist", "bakery", "pottery", "mixed"]:
		var pkg_st: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(catalog, stall_bp, 307, {"goods_mode": gm_s, "width_m": 2.6})
		_audit_package(pkg_st, "market_stall:" + gm_s)

	# 5. ValleyHomePackage 跨玩家未知外部资产代理体 + 自制原语家具蓝图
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

	var guest_bundle: Dictionary = {
		"schema": "mai_valley_home_bundle_v1",
		"owner": {"author_id": "audit_guest"},
		"scene": {"type": "indoor", "blocks": [{"id": "ugc_audit_table", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0}]},
		"embedded_blueprints": {
			"ugc_audit_table": {
				"id": "ugc_audit_table",
				"label": "审计方桌",
				"category": "indoor_furniture",
				"primitives": [
					{"shape": "box", "pos": [0.0, 0.72, 0.0], "size": [1.1, 0.08, 0.72], "ramp": "wood_oak"},
					{"shape": "box", "pos": [-0.44, 0.34, -0.26], "size": [0.08, 0.68, 0.08], "ramp": "wood_dark"},
					{"shape": "box", "pos": [0.44, 0.34, -0.26], "size": [0.08, 0.68, 0.08], "ramp": "wood_dark"},
					{"shape": "box", "pos": [-0.44, 0.34, 0.26], "size": [0.08, 0.68, 0.08], "ramp": "wood_dark"},
					{"shape": "box", "pos": [0.44, 0.34, 0.26], "size": [0.08, 0.68, 0.08], "ramp": "wood_dark"},
				]
			}
		}
	}
	var prep_g: Dictionary = ValleyHomePackage.prepare_and_sanitize_guest_bundle(guest_bundle, catalog, null, false)
	for g_bid in prep_g.get("registered_blueprints", []):
		var pkg_g: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(catalog, catalog.get_block(String(g_bid)), 101, {})
		_audit_mesh(pkg_g.get("mesh", null), "guest_custom_ugc:" + String(g_bid))

	UgcProceduralAssetBuilder.clear_package_cache()

	var passed := failed_items.is_empty() and conflicts.is_empty()
	var report: Dictionary = {
		"assets_checked": checked_assets,
		"coplanar_assets": conflicts,
		"engine": "Mai Valley v3 (r28)",
		"total_meshes": total_meshes,
		"total_surfaces": total_surfaces,
		"total_triangles": total_triangles,
		"degenerate_triangles": degenerate_triangles,
		"inverted_normals": inverted_normals,
		"failed_items": failed_items,
		"zero_defects": passed
	}
	print("[R21_MESH_AUDIT] " + JSON.stringify(report))
	quit(0 if passed else 1)
