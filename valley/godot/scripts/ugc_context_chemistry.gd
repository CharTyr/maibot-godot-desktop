extends Node3D
class_name UgcContextChemistry
## Mai Valley v3 (r20) · SUMMERHOUSE 灵魂「语境化学涌现与微生态彩蛋引擎」 (静态 ArrayMesh 零重绘缓存池 · 100% 玩法解耦)
## 核心机制:
##   当玩家将特定积木按生活逻辑摆放在一起时，自动在邻接缝隙与台面上非破坏性地涌现充满生命力的 3D 像素微生态彩蛋:
##     1. 飘窗/花箱阳台/许愿井檐头 —— 自动飞来驻足轻啄微动的 3D 像素青羽小山雀 (Perched Songbird)
##     2. 遮阳门廊/窗边美人榻/壁炉暖毯 —— 自动蜷卧呼吸起伏的 3D 像素三花睡猫 (Sleeping Calico Cat)
##     3. 路灯或报时钟塔与花园长椅相邻 (< 3.65m) —— 长椅侧畔青苔扁石上自动涌现遗落的摊开书册与热茶杯
##     4. 室外正门前存在草坪空隙 —— 自动生长错落青苔迎宾汀步石与墙根细碎野花簇

var enabled: bool = true
var active_summary: String = "0处"
var active_count: int = 0

var _anim_birds: Array[Node3D] = []
var _anim_cats: Array[Node3D] = []
var _time: float = 0.0

static var _chem_mesh_cache: Dictionary = {}


func _process(delta: float) -> void:
	if not enabled or (_anim_birds.is_empty() and _anim_cats.is_empty()):
		return
	_time += delta
	for i in range(_anim_birds.size()):
		var bn: Node3D = _anim_birds[i]
		if is_instance_valid(bn):
			var ph: float = _time * 3.4 + float(i) * 1.9
			var hop: float = maxf(0.0, sin(ph * 0.85) - 0.72) * 0.16
			bn.position.y = float(bn.get_meta("base_y", bn.position.y)) + hop
			bn.rotation_degrees.z = sin(ph * 1.3) * 5.5
			bn.rotation_degrees.y = float(bn.get_meta("base_yaw", 0.0)) + sin(ph * 0.6) * 14.0

	for j in range(_anim_cats.size()):
		var cn: Node3D = _anim_cats[j]
		if is_instance_valid(cn):
			var breath: float = 1.0 + 0.055 * sin(_time * 1.85 + float(j) * 1.3)
			cn.scale = Vector3(1.0 + (1.0 - breath) * 0.4, breath, 1.0 + (1.0 - breath) * 0.4)


func _snap_to_ground(scene_loader: ValleySceneLoader, p: Vector3) -> Vector3:
	if scene_loader.get_world_3d() == null:
		return Vector3(p.x, maxf(0.0, p.y), p.z)
	var space: PhysicsDirectSpaceState3D = scene_loader.get_world_3d().direct_space_state
	var from_p: Vector3 = Vector3(p.x, p.y + 3.5, p.z)
	var to_p: Vector3 = Vector3(p.x, -2.0, p.z)
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from_p,
		to_p,
		64 | 4
	)
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		return Vector3(p.x, hp.y, p.z)
	return Vector3(p.x, 0.0 if scene_loader.is_indoor_scene else maxf(0.0, p.y), p.z)


func clear_all() -> void:
	_anim_birds.clear()
	_anim_cats.clear()
	active_count = 0
	active_summary = "已关闭" if not enabled else "0处"
	for c in get_children():
		c.queue_free()


func rebuild_for_scene(scene_loader: ValleySceneLoader, catalog: ValleyCatalog, play_pop: bool = false) -> void:
	clear_all()
	if not enabled or scene_loader == null or catalog == null:
		return

	var n_birds: int = 0
	var n_cats: int = 0
	var n_books: int = 0
	var n_steps: int = 0

	var lantern_positions: Array[Vector3] = []
	var bench_records: Array[Dictionary] = []
	var perch_spots: Array[Dictionary] = []
	var cat_spots: Array[Dictionary] = []
	var door_spots: Array[Dictionary] = []

	for rec in scene_loader.spawned_records:
		var inst: Node3D = rec["node"]
		if not is_instance_valid(inst):
			continue
		var d: Dictionary = rec["data"]
		var bid: String = String(d.get("id", ""))
		var lxf: Transform3D = ValleySceneLoader.logical_transform(rec)
		var l_yaw: float = float(d.get("rot_y", 0.0))

		if bid in ["lantern_pole_wood", "ugc_clock_kiosk_pillar"]:
			if lantern_positions.size() < 48:
				lantern_positions.append(lxf.origin)
		elif bid in ["prop_garden_bench", "ugc_cushioned_bench"]:
			if bench_records.size() < 24:
				bench_records.append({"xf": lxf, "yaw": l_yaw, "id": bid})

		if not scene_loader.is_indoor_scene:
			if perch_spots.size() < 4:
				if bid == "window_bay_oriel":
					perch_spots.append({"pos": lxf * Vector3(0.58, 1.26, 0.34), "yaw": l_yaw - 24.0})
				elif bid in ["wall_balcony_wood_2m", "ugc_balcony_railing"]:
					perch_spots.append({"pos": lxf * Vector3(-0.72, 0.98, 0.86), "yaw": l_yaw + 18.0})
				elif bid == "bldg_stone_well_canopy":
					perch_spots.append({"pos": lxf * Vector3(0.32, 3.24, 0.42), "yaw": l_yaw + 22.0})
				elif bid == "ugc_market_stall":
					perch_spots.append({"pos": lxf * Vector3(-0.78, 2.74, 0.38), "yaw": l_yaw + 16.0})

			if cat_spots.size() < 3 and bid in ["awning_striped_cafe_3m", "porch_awning_2m"]:
				var cy: float = -3.02 if bid == "awning_striped_cafe_3m" else 0.04
				cat_spots.append({"pos": lxf * Vector3(1.18, cy, 0.66), "yaw": l_yaw - 28.0})
			if door_spots.size() < 3 and bid in ["door_oak_entry", "door_double_glass_french"]:
				door_spots.append({"pos": lxf * Vector3(0.0, -0.46, 1.55), "yaw": l_yaw})
		else:
			if cat_spots.size() < 3:
				if bid in ["in_rug_parlor_large", "in_rug_sage_large"]:
					cat_spots.append({"pos": lxf * Vector3(1.15, 0.03, 0.72), "yaw": 26.0})
				elif bid == "in_window_daybed_bench":
					cat_spots.append({"pos": lxf * Vector3(1.02, 0.72, 0.08), "yaw": -20.0})

	for pi in range(mini(perch_spots.size(), 3)):
		var ps: Dictionary = perch_spots[pi]
		var b_node: Node3D = _spawn_pixel_songbird(catalog, ps["pos"], float(ps["yaw"]), pi % 2 == 1, play_pop)
		_anim_birds.append(b_node)
		n_birds += 1

	for ci in range(mini(cat_spots.size(), 2)):
		var cs: Dictionary = cat_spots[ci]
		var cp: Vector3 = cs["pos"]
		if not scene_loader.is_indoor_scene:
			cp = _snap_to_ground(scene_loader, cp)
		var c_node: Node3D = _spawn_sleeping_calico_cat(catalog, cp, float(cs["yaw"]), play_pop)
		_anim_cats.append(c_node)
		n_cats += 1

	for br in bench_records:
		if n_books >= 2:
			break
		var b_xf: Transform3D = br["xf"]
		var b_yaw: float = float(br["yaw"])
		for lp in lantern_positions:
			if b_xf.origin.distance_squared_to(lp) <= 13.3225:
				var side_p: Vector3 = _snap_to_ground(scene_loader, b_xf * Vector3(-2.12, 0.0, 0.22))
				_spawn_bench_book_tea_nook(catalog, side_p, b_yaw, play_pop)
				n_books += 1
				break

	if not scene_loader.is_indoor_scene:
		for di in range(mini(door_spots.size(), 2)):
			var ds: Dictionary = door_spots[di]
			var dp: Vector3 = _snap_to_ground(scene_loader, ds["pos"])
			_spawn_welcome_moss_stones(catalog, dp, float(ds["yaw"]), play_pop)
			n_steps += 1

	active_count = n_birds + n_cats + n_books + n_steps
	var parts: Array[String] = []
	if n_birds > 0:
		parts.append("青鸟×%d" % n_birds)
	if n_cats > 0:
		parts.append("睡猫×%d" % n_cats)
	if n_books > 0:
		parts.append("灯下书茶×%d" % n_books)
	if n_steps > 0:
		parts.append("迎宾苔石×%d" % n_steps)
	active_summary = ("%d处 (%s)" % [active_count, "·".join(parts)]) if active_count > 0 else "0处 (尝试把长椅放路灯旁或装飘窗花箱!)"


func rebuild_for_isle_outdoor(tile_map: Variant, building_footprints: Array[Vector4], catalog: ValleyCatalog, db: Variant, center_acre: Vector2i, radius: int = 1, is_rain: bool = false) -> void:
	## Isle ACNH native micro-ecology: book & tea beside bench+lamp pairs, welcome moss stones at doorways,
	## perched hopping songbirds near porches/wells, and a napping calico cat on dry sunny/dusk porches.
	clear_all()
	if not enabled or tile_map == null or catalog == null:
		return

	var n_birds: int = 0
	var n_cats: int = 0
	var n_books: int = 0
	var n_steps: int = 0

	var acre_sz := 16
	var min_x := maxi(0, (center_acre.x - radius) * acre_sz)
	var max_x := mini(95, (center_acre.x + radius + 1) * acre_sz - 1)
	var min_z := maxi(0, (center_acre.y - radius) * acre_sz)
	var max_z := mini(79, (center_acre.y + radius + 1) * acre_sz - 1)

	var lantern_positions: Array[Vector3] = []
	var bench_spots: Array[Dictionary] = []
	var door_spots: Array[Dictionary] = []
	var perch_spots: Array[Dictionary] = []
	var cat_spots: Array[Dictionary] = []

	var placements: Dictionary = tile_map.get("placements") as Dictionary
	if placements != null:
		for pv in placements.values():
			if not (pv is Dictionary):
				continue
			var p := pv as Dictionary
			var cx := int(p.get("cx", -1))
			var cz := int(p.get("cz", -1))
			if cx < min_x or cx > max_x or cz < min_z or cz > max_z:
				continue
			var pk := String(p.get("kind", ""))
			var iid := String(p.get("item_id", ""))
			var rot_deg := float(int(p.get("rot", 0)))
			var wp: Vector3 = tile_map.call("cell_center_world", cx, cz) as Vector3

			if pk in ["player_house", "villager_house", "shop", "tailor", "cafe", "museum"]:
				var fw := int(p.get("w", 3))
				var fd := int(p.get("d", 3))
				var front_cx := cx + fw / 2
				var front_cz := cz + fd
				var door_w: Vector3 = tile_map.call("cell_center_world", front_cx, front_cz) as Vector3
				if door_spots.size() < 4:
					var g_front := int(tile_map.call("get_ground", front_cx, front_cz))
					var p_front := int(tile_map.call("get_path", front_cx, front_cz))
					if g_front == 1 and p_front == 0: # Ground.GRASS & PathKind.NONE
						door_spots.append({"pos": door_w + Vector3(0.55, 0.0, 0.15), "yaw": 0.0})
				if perch_spots.size() < 3:
					var side_p: Vector3 = tile_map.call("cell_center_world", cx, cz + maxi(0, fd - 1)) as Vector3
					perch_spots.append({"pos": side_p + Vector3(-0.62, 2.35, 0.35), "yaw": 22.0})
				if not is_rain and cat_spots.size() < 2 and pk in ["player_house", "cafe", "villager_house"]:
					var cat_cx := cx + fw
					var cat_cz := cz + maxi(0, fd - 1)
					if bool(tile_map.call("in_bounds", cat_cx, cat_cz)) and int(tile_map.call("get_ground", cat_cx, cat_cz)) in [1, 2]:
						var cp: Vector3 = tile_map.call("cell_center_world", cat_cx, cat_cz) as Vector3
						cat_spots.append({"pos": cp + Vector3(-0.35, 0.0, 0.25), "yaw": -24.0})
			elif pk == "outdoor_item" or pk == "furniture":
				var is_light := (iid.find("lamp") >= 0 or iid.find("lantern") >= 0 or iid.find("light") >= 0)
				var is_seat := (iid.find("bench") >= 0 or iid.find("chair") >= 0 or iid.find("sofa") >= 0)
				var is_well_or_arch := (iid.find("well") >= 0 or iid.find("arch") >= 0 or iid.find("fountain") >= 0 or iid.find("gazebo") >= 0)
				if db != null:
					if db.call("item_has_tag", iid, "light"):
						is_light = true
					if db.call("item_has_tag", iid, "seat"):
						is_seat = true
				if is_light and lantern_positions.size() < 48:
					lantern_positions.append(wp)
				if is_seat and bench_spots.size() < 20:
					bench_spots.append({"pos": wp, "yaw": rot_deg})
				if is_well_or_arch and perch_spots.size() < 4:
					perch_spots.append({"pos": wp + Vector3(0.32, 2.15, 0.28), "yaw": rot_deg + 18.0})

	# Include plaza lantern neighborhood so benches near Plaza lamps also trigger the book & tea nook!
	if tile_map.has_method("get_plaza_origin"):
		var po: Vector2i = tile_map.call("get_plaza_origin") as Vector2i
		if po.x >= min_x - 4 and po.x <= max_x + 4 and po.y >= min_z - 4 and po.y <= max_z + 4:
			var pw: Vector3 = tile_map.call("cell_center_world", po.x + 2, po.y + 2) as Vector3
			lantern_positions.append(pw + Vector3(-3.8, 0.0, 2.8))
			lantern_positions.append(pw + Vector3(3.8, 0.0, 2.8))

	for pi in range(mini(perch_spots.size(), 2)):
		var ps := perch_spots[pi]
		var bn := _spawn_pixel_songbird(catalog, ps["pos"] as Vector3, float(ps["yaw"]), pi % 2 == 1, false)
		_anim_birds.append(bn)
		n_birds += 1

	for ci in range(mini(cat_spots.size(), 1)):
		var cs := cat_spots[ci]
		var cp := cs["pos"] as Vector3
		var blocked := false
		for fp in building_footprints:
			if absf(cp.x - fp.x) < fp.z and absf(cp.z - fp.y) < fp.w:
				blocked = true
				break
		if not blocked:
			var cn := _spawn_sleeping_calico_cat(catalog, cp, float(cs["yaw"]), false)
			_anim_cats.append(cn)
			n_cats += 1

	for br in bench_spots:
		if n_books >= 2:
			break
		var bp := br["pos"] as Vector3
		var byaw := float(br["yaw"])
		for lp in lantern_positions:
			if bp.distance_squared_to(lp) <= 17.64: # <= 4.2m
				var rad := deg_to_rad(byaw)
				var side_off := Vector3(-cos(rad) * 1.15, 0.0, sin(rad) * 1.15)
				var sp := Vector3(bp.x + side_off.x, float(tile_map.call("world_surface_y", bp.x + side_off.x, bp.z + side_off.z)), bp.z + side_off.z)
				_spawn_bench_book_tea_nook(catalog, sp, byaw, false)
				n_books += 1
				break

	for di in range(mini(door_spots.size(), 3)):
		var ds := door_spots[di]
		_spawn_welcome_moss_stones(catalog, ds["pos"] as Vector3, float(ds["yaw"]), false)
		n_steps += 1

	active_count = n_birds + n_cats + n_books + n_steps
	var parts: Array[String] = []
	if n_birds > 0: parts.append("青鸟×%d" % n_birds)
	if n_cats > 0: parts.append("睡猫×%d" % n_cats)
	if n_books > 0: parts.append("灯下书茶×%d" % n_books)
	if n_steps > 0: parts.append("迎宾苔石×%d" % n_steps)
	active_summary = ("%d处 (%s)" % [active_count, "·".join(parts)]) if active_count > 0 else "0处"


func rebuild_for_isle_indoor(room_items: Array, catalog: ValleyCatalog, db: Variant, current_spec: Dictionary) -> void:
	## Indoor Isle micro-ecology: a cozy breathing calico cat curled on a rug/hearthside
	## and a miniature book & tea nook beside an indoor reading chair + lamp.
	clear_all()
	if not enabled or catalog == null or room_items.is_empty():
		return
	var style_s := String(current_spec.get("style", ""))
	if style_s == "camp_tent":
		return
	var half_x := float(current_spec.get("width_m", 9.6)) * 0.5 - 0.85
	var half_z := float(current_spec.get("depth_m", 7.2)) * 0.5 - 0.85
	var n_cats := 0
	var n_books := 0
	var cat_pos := Vector3.ZERO
	var has_cat_spot := false
	var cat_yaw := 24.0
	var lamp_pts: Array[Vector3] = []
	var seat_pts: Array[Dictionary] = []

	for it_v in room_items:
		if not (it_v is Dictionary):
			continue
		var it := it_v as Dictionary
		var iid := String(it.get("id", ""))
		var x2 := int(it.get("x2", 0))
		var z2 := int(it.get("z2", 0))
		var rot := int(it.get("rot", 0))
		var wp := Vector3(float(x2) * 0.5 + 0.5, 0.0, float(z2) * 0.5 + 0.5)
		var is_rug := iid.begins_with("rug_") or iid.find("rug") >= 0
		var is_hearth := iid.find("hearth") >= 0 or iid.find("fireplace") >= 0
		var is_light := iid.find("lamp") >= 0 or iid.find("lantern") >= 0 or (db != null and bool(db.call("item_has_tag", iid, "light")))
		var is_seat := iid.find("sofa") >= 0 or iid.find("chair") >= 0 or iid.find("bench") >= 0 or (db != null and bool(db.call("item_has_tag", iid, "seat")))
		if not has_cat_spot and is_rug:
			cat_pos = Vector3(clampf(wp.x + 0.65, -half_x, half_x), 0.025, clampf(wp.z + 0.45, -half_z, half_z))
			cat_yaw = 26.0
			has_cat_spot = true
		elif not has_cat_spot and is_hearth:
			cat_pos = Vector3(clampf(wp.x + 0.55, -half_x, half_x), 0.01, clampf(wp.z + 0.95, -half_z, half_z))
			cat_yaw = -18.0
			has_cat_spot = true
		if is_light:
			lamp_pts.append(wp)
		if is_seat:
			seat_pts.append({"pos": wp, "yaw": float(rot)})

	if has_cat_spot:
		var cn := _spawn_sleeping_calico_cat(catalog, cat_pos, cat_yaw, false)
		_anim_cats.append(cn)
		n_cats += 1

	for srec in seat_pts:
		if n_books >= 1:
			break
		var sp := srec["pos"] as Vector3
		for lp in lamp_pts:
			if sp.distance_squared_to(lp) <= 10.24: # <= 3.2m
				var nook_p := Vector3(clampf(sp.x - 0.82, -half_x, half_x), 0.0, clampf(sp.z + 0.32, -half_z, half_z))
				if not has_cat_spot or nook_p.distance_to(cat_pos) > 0.85:
					_spawn_bench_book_tea_nook(catalog, nook_p, float(srec["yaw"]), false)
					n_books += 1
					break

	active_count = n_cats + n_books
	var parts: Array[String] = []
	if n_cats > 0: parts.append("睡猫×%d" % n_cats)
	if n_books > 0: parts.append("灯下书茶×%d" % n_books)
	active_summary = ("%d处 (%s)" % [active_count, "·".join(parts)]) if active_count > 0 else "0处"


static func _commit_ctx_to_mesh(ctx: UgcProceduralAssetBuilder.BuildCtx) -> ArrayMesh:
	var mesh: ArrayMesh = ArrayMesh.new()
	var names: Dictionary = {"palette": "mat_palette", "glass": "mat_glass_emissive", "foliage": "mat_foliage_wind"}
	for sk in ["palette", "glass", "foliage"]:
		if int(ctx.counts[sk]) > 0:
			var st: SurfaceTool = ctx.sts[sk]
			var s_idx: int = mesh.get_surface_count()
			st.commit(mesh)
			var tm: StandardMaterial3D = StandardMaterial3D.new()
			tm.resource_name = String(names[sk])
			mesh.surface_set_material(s_idx, tm)
	return mesh


func _instantiate_cached_chem_node(catalog: ValleyCatalog, mesh: ArrayMesh, pos: Vector3, yaw_deg: float, play_pop: bool) -> Node3D:
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	root.add_child(mi)
	ValleySceneLoader.bind_block_materials_with_catalog(catalog, root, "warm", {}, false)
	root.position = pos
	root.rotation_degrees.y = yaw_deg
	root.set_meta("base_y", pos.y)
	root.set_meta("base_yaw", yaw_deg)
	add_child(root)
	if play_pop:
		root.scale = Vector3.ONE * 0.05
		var tw: Tween = create_tween()
		tw.tween_property(root, "scale", Vector3.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return root


func _spawn_pixel_songbird(catalog: ValleyCatalog, pos: Vector3, yaw_deg: float, robin_variant: bool, play_pop: bool) -> Node3D:
	var key: String = "bird_robin" if robin_variant else "bird_teal"
	var mesh: ArrayMesh = _chem_mesh_cache.get(key, null)
	if mesh == null:
		var ctx: UgcProceduralAssetBuilder.BuildCtx = UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		var wing_r: String = "fabric_teal" if not robin_variant else "wood_cedar"
		var breast_r: String = "fabric_cream" if not robin_variant else "fabric_coral"
		UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.14, 0.12, 0.17), Vector3(0.0, 0.14, 0.0), wing_r, "palette", 1, 0.3)
		UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.11, 0.09, 0.12), Vector3(0.0, 0.11, 0.05), breast_r, "palette", 0, 0.7)
		UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.10, 0.10, 0.10), Vector3(0.0, 0.24, 0.10), wing_r, "palette", 1, 1.1)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.035, 0.008, Vector3(0.0, 0.23, 0.18), Vector3(0.0, 0.22, 0.28), "fabric_ochre", 5)
		UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.08, 0.04, 0.18), Vector3(0.0, 0.18, -0.18), wing_r, 0.01, Vector3(22.0, 0.0, 0.0))
		mesh = _commit_ctx_to_mesh(ctx)
		_chem_mesh_cache[key] = mesh
	return _instantiate_cached_chem_node(catalog, mesh, pos, yaw_deg, play_pop)


func _spawn_sleeping_calico_cat(catalog: ValleyCatalog, pos: Vector3, yaw_deg: float, play_pop: bool) -> Node3D:
	var key: String = "sleeping_calico_cat"
	var mesh: ArrayMesh = _chem_mesh_cache.get(key, null)
	if mesh == null:
		var ctx: UgcProceduralAssetBuilder.BuildCtx = UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.28, 0.16, 0.24), Vector3(0.0, 0.13, 0.0), "fabric_cream", "palette", 1, 0.5)
		UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.15, 0.10, 0.14), Vector3(-0.09, 0.19, -0.04), "fabric_ochre", "palette", 1, 1.4)
		UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.12, 0.09, 0.11), Vector3(0.10, 0.18, -0.06), "wood_dark", "palette", 2, 2.1)
		UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.15, 0.13, 0.14), Vector3(0.14, 0.16, 0.12), "fabric_cream", "palette", 0, 0.2)
		for ex in [0.07, 0.21]:
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.048, 0.008, Vector3(ex, 0.24, 0.13), Vector3(ex + (0.02 if ex > 0.14 else -0.02), 0.34, 0.14), "fabric_ochre" if ex > 0.14 else "wood_dark", 4)
		UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.26, 0.07, 0.09), Vector3(-0.08, 0.07, 0.21), "fabric_ochre", 0.02, Vector3(0.0, -18.0, 0.0))
		mesh = _commit_ctx_to_mesh(ctx)
		_chem_mesh_cache[key] = mesh
	return _instantiate_cached_chem_node(catalog, mesh, pos, yaw_deg, play_pop)


func _spawn_bench_book_tea_nook(catalog: ValleyCatalog, pos: Vector3, yaw_deg: float, play_pop: bool) -> Node3D:
	var key: String = "bench_book_tea"
	var mesh: ArrayMesh = _chem_mesh_cache.get(key, null)
	if mesh == null:
		var ctx: UgcProceduralAssetBuilder.BuildCtx = UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.32, 0.28, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.11, 0.0), "stone_warm", 8)
		UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.28, 0.045, 0.20), Vector3(-0.05, 0.135, 0.02), "fabric_coral", 0.01, Vector3(0.0, 14.0, 0.0))
		UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.24, 0.035, 0.17), Vector3(-0.05, 0.165, 0.02), "fabric_cream", 0.008, Vector3(0.0, 14.0, 0.0))
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.055, 0.065, Vector3(0.15, 0.11, -0.04), Vector3(0.15, 0.21, -0.04), "wall_sky", 8)
		mesh = _commit_ctx_to_mesh(ctx)
		_chem_mesh_cache[key] = mesh
	return _instantiate_cached_chem_node(catalog, mesh, pos, yaw_deg, play_pop)


func _spawn_welcome_moss_stones(catalog: ValleyCatalog, pos: Vector3, yaw_deg: float, play_pop: bool) -> Node3D:
	var key: String = "welcome_moss_stones"
	var mesh: ArrayMesh = _chem_mesh_cache.get(key, null)
	if mesh == null:
		var ctx: UgcProceduralAssetBuilder.BuildCtx = UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.36, 0.33, Vector3(-0.18, 0.0, 0.0), Vector3(-0.18, 0.055, 0.0), "stone_warm", 7)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.26, 0.24, Vector3(0.24, 0.0, 0.28), Vector3(0.24, 0.045, 0.28), "wall_cream", 7)
		UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.16, 0.10, 0.14), Vector3(-0.48, 0.07, -0.08), "foliage_meadow", "foliage", 2, 0.9)
		UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.08, 0.07, 0.08), Vector3(-0.46, 0.14, -0.04), "foliage_flower", "foliage", 1, 2.2)
		mesh = _commit_ctx_to_mesh(ctx)
		_chem_mesh_cache[key] = mesh
	return _instantiate_cached_chem_node(catalog, mesh, pos, yaw_deg, play_pop)
