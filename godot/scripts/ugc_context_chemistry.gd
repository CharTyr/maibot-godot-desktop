extends Node3D
class_name UgcContextChemistry
## Mai Valley v3 (r20) · SUMMERHOUSE 灵魂「语境化学涌现与微生态彩蛋引擎」 (静态 ArrayMesh 零重绘缓存池 · 100% 玩法解耦)
## 核心机制:
##   当玩家将特定积木按生活逻辑摆放在一起时，自动在邻接缝隙与台面上非破坏性地涌现充满生命力的 3D 像素微生态彩蛋:
##     1. 飘窗/花箱阳台/许愿井檐头 —— 自动飞来驻足轻啄微动的 3D 像素青羽小山雀 (Perched Songbird)
##     2. 遮阳门廊/窗边美人榻/壁炉暖毯 —— 自动蜷卧呼吸起伏的 3D 像素三花睡猫 (Sleeping Calico Cat)
##     3. 路灯或报时钟塔与花园长椅相邻 (< 3.65m) —— 长椅侧畔青苔扁石上自动涌现遗落的摊开书册与热茶杯
##     4. 室外正门前存在草坪空隙 —— 自动生长错落青苔迎宾汀步石与墙根细碎野花簇

const Bug3D = preload("res://scripts/isle/world/isle_critter_bug_3d.gd")

const CURIOSITY_MIN_INTERVAL_SEC: float = 28.0
const CURIOSITY_MAX_INTERVAL_SEC: float = 40.0
const CURIOSITY_TARGET_CADENCE_SEC: float = 35.0

const RAINY_WEATHER_IDS := {
	"rain": true,
	"light_rain": true,
	"heavy_rain": true,
	"summer_rain": true,
	"shower": true,
	"drizzle": true,
	"storm": true,
}
const SNOWY_WEATHER_IDS := {
	"snow": true,
	"soft_snow": true,
	"blizzard": true,
}

const SHELTER_SOURCE_OPEN := "open_sky"
const SHELTER_SOURCE_TREE := "tree_canopy"
const SHELTER_SOURCE_CANOPY := "canopy_prop"
const SHELTER_SOURCE_EAVE := "building_eave"
const SHELTER_SOURCE_VOXEL := "voxel_roof"
const SHELTER_SOURCE_INDOOR := "indoor"

const ACRE_SIZE_CELLS: int = 16
const MAX_AROMA_SOURCES: int = 16
const MAX_CURIOSITY_HISTORY: int = 64

var enabled: bool = true
var active_summary: String = "0处"
var active_count: int = 0
var cam_pitch_deg: float = -28.5
var cam_yaw_deg: float = 0.0

# Pure-runtime Systemic World Chemistry state (0 persistent save fields)
var active_chemistry_tags: Array[String] = []
var active_aroma_sources: Dictionary = {} # source_id -> Dictionary
var wind_dir_xz: Vector2 = Vector2(0.85, 0.52).normalized()
var wind_strength: float = 0.25
var _chem_rng: RandomNumberGenerator = null
var _aroma_seq: int = 0

# 40-Second Curiosity Pacer (pure runtime, non-intrusive diegetic anchors)
var _curiosity_elapsed_sec: float = 0.0
var _curiosity_next_target_sec: float = CURIOSITY_TARGET_CADENCE_SEC
var _curiosity_event_count: int = 0
var _curiosity_intervals_sec: Array[float] = []
var _last_curiosity_anchor: Dictionary = {}
var _curiosity_rotation_idx: int = 0

# Invisible Tutorial diegetic mastery state (zero text popups)
var _mastered_affordances: Dictionary = {} # cue_id -> int count
var _affordance_thresholds: Dictionary = {
	"rain_shelter": 1,
	"hot_aroma_dish": 1,
	"sheltered_soil_water": 1,
	"bench_lamp_nook": 1,
	"weather_ecology_cue": 1,
}

var _anim_birds: Array[Node3D] = []
var _anim_cats: Array[Node3D] = []
var _time: float = 0.0

static var _chem_mesh_cache: Dictionary = {}


func sync_to_camera(pitch_deg: float, yaw_deg: float) -> void:
	cam_pitch_deg = pitch_deg
	cam_yaw_deg = yaw_deg


func _resolve_cam_angles() -> Vector2:
	if is_inside_tree() and get_viewport() != null:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var rot := cam.global_rotation_degrees
			return Vector2(rot.x, rot.y)
	return Vector2(cam_pitch_deg, cam_yaw_deg)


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
			var base_yaw_r := deg_to_rad(float(bn.get_meta("base_yaw", 0.0)))
			Bug3D.animate_bug_3d(bn, _time, float(i) * 1.9, base_yaw_r + sin(ph * 0.55) * 0.22, hop > 0.035)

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

	for pi in range(mini(perch_spots.size(), 1)):
		var ps: Dictionary = perch_spots[pi]
		var b_node: Node3D = _spawn_pixel_songbird(catalog, ps["pos"], float(ps["yaw"]), pi % 2 == 1, play_pop)
		_anim_birds.append(b_node)
		n_birds += 1

	# Sleeping calico cat spawning deferred from world scenes for now.
	var _unused_cat_spots := cat_spots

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
	var tm_w := int(tile_map.get("WIDTH")) if tile_map.get("WIDTH") != null else 112
	var tm_h := int(tile_map.get("HEIGHT")) if tile_map.get("HEIGHT") != null else 96
	var min_x := maxi(0, (center_acre.x - radius) * acre_sz)
	var max_x := mini(tm_w - 1, (center_acre.x + radius + 1) * acre_sz - 1)
	var min_z := maxi(0, (center_acre.y - radius) * acre_sz)
	var max_z := mini(tm_h - 1, (center_acre.y + radius + 1) * acre_sz - 1)

	var lantern_positions: Array[Vector3] = []
	var bench_spots: Array[Dictionary] = []
	var door_spots: Array[Dictionary] = []
	var perch_spots: Array[Dictionary] = []
	var cat_spots: Array[Dictionary] = []

	var placements: Dictionary = tile_map.get("placements") as Dictionary
	if placements != null:
		for pid in tile_map.placement_ids_in_window(center_acre, radius):
			var p := placements[pid] as Dictionary
			var cx := int(p.get("cx", -1))
			var cz := int(p.get("cz", -1))
			var pk := String(p.get("kind", ""))
			var iid := String(p.get("item_id", ""))
			var rot_deg := float(int(p.get("rot", 0)))
			var wp: Vector3 = tile_map.call("cell_center_world", cx, cz) as Vector3

			if pk in ["player_house", "villager_house", "shop", "tailor", "cafe"]:
				var fw := int(p.get("w", 3))
				var fd := int(p.get("d", 3))
				var front_cx := cx + fw / 2
				var front_cz := cz + fd
				var door_w: Vector3 = tile_map.call("cell_center_world", front_cx, front_cz) as Vector3
				if door_spots.size() < 4:
					var g_front := int(tile_map.call("get_ground", front_cx, front_cz))
					var p_front := int(tile_map.call("get_path", front_cx, front_cz))
					if g_front == 3 and p_front == 0: # IsleTileMap.Ground.GRASS (3) & PathKind.NONE (0)
						door_spots.append({"pos": door_w + Vector3(0.55, 0.0, 0.15), "yaw": 0.0})
				if perch_spots.size() < 3:
					var side_p: Vector3 = tile_map.call("cell_center_world", cx, cz + maxi(0, fd - 1)) as Vector3
					perch_spots.append({"pos": side_p + Vector3(-0.62, 2.35, 0.35), "yaw": 22.0})
				if not is_rain and cat_spots.size() < 2 and pk in ["player_house", "cafe", "villager_house"]:
					var cat_cx := cx + fw
					var cat_cz := cz + maxi(0, fd - 1)
					if bool(tile_map.call("in_bounds", cat_cx, cat_cz)) and int(tile_map.call("get_ground", cat_cx, cat_cz)) in [3, 7]:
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

	for pi in range(mini(perch_spots.size(), 1)):
		var ps := perch_spots[pi]
		var bn := _spawn_pixel_songbird(catalog, ps["pos"] as Vector3, float(ps["yaw"]), pi % 2 == 1, false)
		_anim_birds.append(bn)
		n_birds += 1

	# Sleeping calico cat spawning deferred from outdoor world scenes for now.
	var _unused_outdoor_cats := cat_spots
	var _unused_outdoor_fps := building_footprints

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

	# Sleeping calico cat spawning deferred from indoor scenes for now.
	has_cat_spot = false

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
			st.index()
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
		var tw: Tween = root.create_tween()
		tw.tween_property(root, "scale", Vector3.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return root


func _spawn_pixel_songbird(catalog: ValleyCatalog, pos: Vector3, yaw_deg: float, robin_variant: bool, play_pop: bool) -> Node3D:
	var aid: String = "ambient_songbird_robin" if robin_variant else "ambient_songbird_bluebird"
	var root := Bug3D.build_songbird_node(aid, catalog, false)
	root.position = pos
	root.rotation_degrees.y = yaw_deg
	root.set_meta("base_y", pos.y)
	root.set_meta("base_yaw", yaw_deg)
	add_child(root)
	if play_pop:
		root.scale = Vector3.ONE * 0.05
		var tw: Tween = root.create_tween()
		tw.tween_property(root, "scale", Vector3.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return root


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


# =============================================================================
# Variant 3 · Systemic World Chemistry (Weather × Shelter × Aroma × Ecology)
# =============================================================================

func reset_chemistry_runtime(seed_override: int = 20261230) -> void:
	active_chemistry_tags.clear()
	active_aroma_sources.clear()
	_aroma_seq = 0
	_curiosity_elapsed_sec = 0.0
	_curiosity_event_count = 0
	_curiosity_intervals_sec.clear()
	_last_curiosity_anchor.clear()
	_curiosity_rotation_idx = 0
	_mastered_affordances.clear()
	_chem_rng = RandomNumberGenerator.new()
	_chem_rng.seed = seed_override
	_curiosity_next_target_sec = _chem_rng.randf_range(31.0, 38.0)


func _ensure_chem_rng() -> RandomNumberGenerator:
	if _chem_rng == null:
		_chem_rng = RandomNumberGenerator.new()
		_chem_rng.seed = 20261230
	return _chem_rng


static func is_liquid_rain_weather(weather_id: String, is_raining: bool = false) -> bool:
	var wl := weather_id.strip_edges().to_lower()
	if SNOWY_WEATHER_IDS.has(wl):
		return false
	if is_raining:
		return true
	return RAINY_WEATHER_IDS.has(wl)


static func _get_voxel_store(tile_map: Variant) -> Dictionary:
	if tile_map == null:
		return {}
	var lm_v: Variant = tile_map.get("landmarks")
	if not (lm_v is Dictionary):
		return {}
	var st_v: Variant = (lm_v as Dictionary).get("voxel_blocks_v1", null)
	return (st_v as Dictionary) if (st_v is Dictionary) else {}


static func _has_voxel_at_lv(store: Dictionary, lvx: int, vy: int, lvz: int) -> bool:
	if store.is_empty() or lvx < 0 or lvz < 0 or vy < 0 or vy >= 12:
		return false
	var cx := lvx >> 1
	var cz := lvz >> 1
	var ac_x := int(cx / ACRE_SIZE_CELLS)
	var ac_z := int(cz / ACRE_SIZE_CELLS)
	var ch_v: Variant = store.get("%d,%d" % [ac_x, ac_z], null)
	if not (ch_v is Dictionary):
		return false
	var rel_x := lvx - ac_x * ACRE_SIZE_CELLS * 2
	var rel_z := lvz - ac_z * ACRE_SIZE_CELLS * 2
	return int((ch_v as Dictionary).get("%d,%d,%d" % [rel_x, vy, rel_z], 0)) > 0


static func compute_rain_shelter_at(tile_map: Variant, world_pos: Vector3, is_indoor: bool = false) -> Dictionary:
	## Evaluates exact overhead shelter factor [0..1] from indoor roof, 1m-voxel roof (vy >= 3),
	## building eaves, canopy props, and adjacent tree canopies.
	if is_indoor:
		return {
			"shelter_factor": 1.0,
			"source": SHELTER_SOURCE_INDOOR,
			"blocks_rain": true,
			"soil_rain_rate": 0.0,
			"evap_mult": 0.35,
			"roof_vy": -1,
			"overhead_voxels": 0,
		}
	if tile_map == null or not world_pos.is_finite():
		return {
			"shelter_factor": 0.0,
			"source": SHELTER_SOURCE_OPEN,
			"blocks_rain": false,
			"soil_rain_rate": 1.0,
			"evap_mult": 1.0,
			"roof_vy": -1,
			"overhead_voxels": 0,
		}

	var cell: Vector2i = Vector2i(int(floor(world_pos.x)), int(floor(world_pos.z)))
	if tile_map.has_method("world_to_cell"):
		cell = tile_map.call("world_to_cell", world_pos.x, world_pos.z) as Vector2i
	elif tile_map.has_method("cell_to_world"):
		cell = Vector2i(int(floor(world_pos.x * 0.5)), int(floor(world_pos.z * 0.5)))

	# 1. Exact 1m-voxel overhead roof check (vy >= 3 allows walking/furniture underneath)
	var v_store := _get_voxel_store(tile_map)
	if not v_store.is_empty():
		var base_lvx := cell.x * 2
		var base_lvz := cell.y * 2
		var covered_cols := 0
		var lowest_vy := 99
		for sz in range(2):
			for sx in range(2):
				for vy in range(3, 12):
					if _has_voxel_at_lv(v_store, base_lvx + sx, vy, base_lvz + sz):
						covered_cols += 1
						if vy < lowest_vy:
							lowest_vy = vy
						break
		if covered_cols > 0:
			var cov_ratio := float(covered_cols) / 4.0
			var s_factor := clampf(lerpf(0.72, 1.0, cov_ratio), 0.72, 1.0)
			return {
				"shelter_factor": s_factor,
				"source": SHELTER_SOURCE_VOXEL,
				"blocks_rain": true,
				"soil_rain_rate": maxf(0.0, 1.0 - s_factor),
				"evap_mult": 0.45,
				"roof_vy": lowest_vy,
				"overhead_voxels": covered_cols,
			}

	# 2. Building eaves (1-cell apron around buildings) & canopy props & tree canopy drip
	var pls_v: Variant = tile_map.get("placements")
	if pls_v is Dictionary:
		var pls := pls_v as Dictionary
		var best_source := SHELTER_SOURCE_OPEN
		var best_factor := 0.0
		for pv in pls.values():
			if not (pv is Dictionary):
				continue
			var pd := pv as Dictionary
			var pk := String(pd.get("kind", ""))
			var iid := String(pd.get("item_id", "")).to_lower()
			var cx := int(pd.get("cx", -999))
			var cz := int(pd.get("cz", -999))
			var pw := maxi(1, int(pd.get("w", 1)))
			var ph := maxi(1, int(pd.get("h", pd.get("d", 1))))
			if pk in ["player_house", "villager_house", "shop", "tailor", "cafe", "player_tent", "villager_tent"]:
				var inside_footprint := cell.x >= cx and cell.x < cx + pw and cell.y >= cz and cell.y < cz + ph
				var in_eave_apron := cell.x >= cx - 1 and cell.x <= cx + pw and cell.y >= cz - 1 and cell.y <= cz + ph
				if inside_footprint:
					return {
						"shelter_factor": 0.96,
						"source": SHELTER_SOURCE_EAVE,
						"blocks_rain": true,
						"soil_rain_rate": 0.0,
						"evap_mult": 0.42,
						"roof_vy": 4,
						"overhead_voxels": 0,
					}
				if in_eave_apron and best_factor < 0.80:
					best_factor = 0.80
					best_source = SHELTER_SOURCE_EAVE
			elif pk in ["outdoor_item", "furniture"]:
				var is_canopy := (
					iid.find("gazebo") >= 0
					or iid.find("awning") >= 0
					or iid.find("pergola") >= 0
					or iid.find("umbrella") >= 0
					or iid.find("parasol") >= 0
					or iid.find("canopy") >= 0
					or iid.find("stall") >= 0
					or iid.find("arch") >= 0
				)
				if is_canopy:
					var dx := absi(cell.x - cx)
					var dz := absi(cell.y - cz)
					if dx <= 1 and dz <= 1 and best_factor < 0.78:
						best_factor = 0.78
						best_source = SHELTER_SOURCE_CANOPY
			elif pk in ["tree", "fruit_tree", "cedar", "pine", "palm_tree"]:
				var tdx := absi(cell.x - cx)
				var tdz := absi(cell.y - cz)
				if tdx <= 1 and tdz <= 1 and best_factor < 0.38:
					best_factor = 0.38
					best_source = SHELTER_SOURCE_TREE
		if best_factor > 0.0:
			var blocks := best_factor >= 0.72
			return {
				"shelter_factor": best_factor,
				"source": best_source,
				"blocks_rain": blocks,
				"soil_rain_rate": 0.0 if blocks else clampf(1.0 - best_factor, 0.25, 1.0),
				"evap_mult": 0.48 if blocks else 0.76,
				"roof_vy": -1,
				"overhead_voxels": 0,
			}

	return {
		"shelter_factor": 0.0,
		"source": SHELTER_SOURCE_OPEN,
		"blocks_rain": false,
		"soil_rain_rate": 1.0,
		"evap_mult": 1.0,
		"roof_vy": -1,
		"overhead_voxels": 0,
	}


static func evaluate_soil_weather_interaction(
	tile_map: Variant,
	cx: int,
	cz: int,
	weather_id: String,
	is_raining: bool = false,
	dt_sec: float = 1.0
) -> Dictionary:
	## Overhead 1m-voxel/eave roofs keep soil dry (needs hand-watering!) while open-sky soil
	## absorbs natural rain moisture automatically. Tree canopy softens rain into light drip.
	var wp := Vector3(float(cx) * 2.0 + 1.0, 0.0, float(cz) * 2.0 + 1.0)
	if tile_map != null and tile_map.has_method("cell_center_world"):
		wp = tile_map.call("cell_center_world", cx, cz) as Vector3
	var shelter := compute_rain_shelter_at(tile_map, wp, false)
	var raining_liquid := is_liquid_rain_weather(weather_id, is_raining)
	var rain_rate := float(shelter["soil_rain_rate"])
	var should_water := raining_liquid and not bool(shelter["blocks_rain"]) and rain_rate >= 0.25
	var wetness_gain := clampf(rain_rate * maxf(0.0, dt_sec) * (1.35 if weather_id.find("heavy") >= 0 or weather_id.find("storm") >= 0 else 1.0), 0.0, 2.0) if should_water else 0.0
	var growth_mult := 1.0
	if should_water:
		growth_mult = 1.25 if rain_rate >= 0.9 else 1.12
	elif raining_liquid and bool(shelter["blocks_rain"]):
		growth_mult = 1.0
	return {
		"cell": Vector2i(cx, cz),
		"raining_liquid": raining_liquid,
		"shelter_factor": float(shelter["shelter_factor"]),
		"shelter_source": String(shelter["source"]),
		"blocks_rain": bool(shelter["blocks_rain"]),
		"should_water": should_water,
		"needs_manual_water": bool(shelter["blocks_rain"]) or not raining_liquid,
		"wetness_gain": wetness_gain,
		"evap_mult": float(shelter["evap_mult"]),
		"growth_mult": growth_mult,
	}


static func evaluate_farm_plot_shelter_batch(
	tile_map: Variant,
	cells: Array,
	weather_id: String,
	is_raining: bool = false
) -> Dictionary:
	var sheltered: Array[Vector2i] = []
	var open_wet: Array[Vector2i] = []
	var tree_drip: Array[Vector2i] = []
	for cv in cells:
		if not (cv is Vector2i):
			continue
		var c := cv as Vector2i
		var r := evaluate_soil_weather_interaction(tile_map, c.x, c.y, weather_id, is_raining, 1.0)
		var src := String(r["shelter_source"])
		if bool(r["blocks_rain"]):
			sheltered.append(c)
		elif src == SHELTER_SOURCE_TREE and bool(r["raining_liquid"]):
			tree_drip.append(c)
		elif bool(r["should_water"]):
			open_wet.append(c)
	return {
		"sheltered_cells": sheltered,
		"open_wet_cells": open_wet,
		"tree_drip_cells": tree_drip,
		"chemistry_summary": "shelter=%d wet=%d drip=%d" % [sheltered.size(), open_wet.size(), tree_drip.size()],
	}


static func compute_voxel_occlusion(
	tile_map: Variant,
	src_pos: Vector3,
	listener_pos: Vector3,
	is_indoor: bool = false,
	door_open_ratio: float = 0.0
) -> Dictionary:
	## Ray-marches between src_pos and listener_pos through 1m-voxel walls (vy in 1..3) and cliff steps.
	## Returns physically grounded LPF cutoff Hz & dB attenuation for ValleyToyboxSfx & ValleyNature.
	var v_store := _get_voxel_store(tile_map)
	var blocked_voxels := 0
	var cliff_steps := 0
	var prev_lv := Vector3i(-999, -999, -999)
	var prev_cell := Vector2i(-999, -999)
	var prev_h := -1

	if tile_map != null and src_pos.is_finite() and listener_pos.is_finite():
		var ox_v: Variant = tile_map.get("ORIGIN_X")
		var oz_v: Variant = tile_map.get("ORIGIN_Z")
		var ox := float(ox_v) if ox_v != null else -112.0
		var oz := float(oz_v) if oz_v != null else -96.0
		var dist := Vector2(src_pos.x - listener_pos.x, src_pos.z - listener_pos.z).length()
		var steps := clampi(int(ceilf(dist / 0.85)), 1, 28)
		for i in range(1, steps):
			var t := float(i) / float(steps)
			var p := src_pos.lerp(listener_pos, t)
			var lvx := int(floor(p.x - ox))
			var lvz := int(floor(p.z - oz))
			var lvy := clampi(int(floor(p.y)) + 1, 1, 3)
			var key_lv := Vector3i(lvx, lvy, lvz)
			if key_lv != prev_lv and not v_store.is_empty():
				prev_lv = key_lv
				if _has_voxel_at_lv(v_store, lvx, 1, lvz) or _has_voxel_at_lv(v_store, lvx, 2, lvz):
					blocked_voxels += 1
			var cx := lvx >> 1
			var cz := lvz >> 1
			var c_now := Vector2i(cx, cz)
			if c_now != prev_cell and tile_map.has_method("get_height") and tile_map.has_method("in_bounds") and bool(tile_map.call("in_bounds", cx, cz)):
				var h_now := int(tile_map.call("get_height", cx, cz))
				if prev_h >= 0 and absi(h_now - prev_h) >= 1:
					cliff_steps += absi(h_now - prev_h)
				prev_h = h_now
				prev_cell = c_now

	var listener_shelter := compute_rain_shelter_at(tile_map, listener_pos, is_indoor)
	var shelter_f := float(listener_shelter["shelter_factor"])
	var open_r := clampf(door_open_ratio, 0.0, 1.0)
	var base_cutoff := 18000.0
	var atten_db := 0.0
	if is_indoor:
		base_cutoff = lerpf(1150.0, 9500.0, open_r)
		atten_db = lerpf(-11.5, -2.0, open_r)
	elif shelter_f >= 0.72:
		base_cutoff = lerpf(18000.0, 3200.0, shelter_f)
		atten_db = lerpf(0.0, -4.2, shelter_f)
	if blocked_voxels > 0:
		base_cutoff *= pow(0.62, float(mini(blocked_voxels, 6)))
		atten_db -= 3.8 * float(mini(blocked_voxels, 5))
	if cliff_steps > 0:
		base_cutoff *= pow(0.76, float(mini(cliff_steps, 4)))
		atten_db -= 2.8 * float(mini(cliff_steps, 4))
	return {
		"blocked_voxels": blocked_voxels,
		"cliff_steps": cliff_steps,
		"shelter_factor": shelter_f,
		"shelter_source": String(listener_shelter["source"]),
		"cutoff_hz": clampf(base_cutoff, 650.0, 18000.0),
		"atten_db": clampf(atten_db, -24.0, 0.0),
	}


# --- Aroma Field Registry (Hot Custom-Dish Plumes x Shelter x Rain) ---

func register_aroma_source(profile: Dictionary) -> String:
	if profile.is_empty():
		return ""
	var sid := String(profile.get("source_id", ""))
	if sid.is_empty():
		_aroma_seq += 1
		sid = "aroma_%d" % _aroma_seq
	if active_aroma_sources.size() >= MAX_AROMA_SOURCES and not active_aroma_sources.has(sid):
		var weakest_k := ""
		var weakest_i := INF
		for k in active_aroma_sources.keys():
			var d := active_aroma_sources[k] as Dictionary
			var inten := float(d.get("intensity", 0.0))
			if inten < weakest_i:
				weakest_i = inten
				weakest_k = String(k)
		if not weakest_k.is_empty():
			active_aroma_sources.erase(weakest_k)
	var rec := profile.duplicate(true)
	rec["source_id"] = sid
	if not rec.has("remaining_sec"):
		rec["remaining_sec"] = float(rec.get("duration_sec", 120.0))
	active_aroma_sources[sid] = rec
	if not active_chemistry_tags.has("aroma_plume"):
		active_chemistry_tags.append("aroma_plume")
	return sid


func remove_aroma_source(source_id: String) -> void:
	active_aroma_sources.erase(source_id)


func get_active_aroma_sources() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for v in active_aroma_sources.values():
		if v is Dictionary:
			out.append((v as Dictionary).duplicate(true))
	return out


func sample_aroma_at(
	world_pos: Vector3,
	weather_id: String = "",
	is_raining: bool = false,
	shelter_factor: float = 0.0
) -> Dictionary:
	## Computes strongest aroma scent vector at world_pos including wind drift & shelter trapping!
	if active_aroma_sources.is_empty() or not world_pos.is_finite():
		return {"strength": 0.0, "source_id": "", "dish_id": "", "aroma_tag": "", "is_hot": false, "world_pos": Vector3.INF}
	var raining_liquid := is_liquid_rain_weather(weather_id, is_raining)
	var best_strength := 0.0
	var best_rec: Dictionary = {}
	for v in active_aroma_sources.values():
		if not (v is Dictionary):
			continue
		var d := v as Dictionary
		var spos: Vector3 = d.get("world_pos", Vector3.INF) as Vector3
		if not spos.is_finite():
			continue
		var src_shelter := clampf(maxf(float(d.get("shelter_factor", 0.0)), shelter_factor), 0.0, 1.0)
		var base_rad := maxf(1.0, float(d.get("radius_m", 6.5)))
		var eff_rad := base_rad
		var env_mult := 1.0
		if raining_liquid and src_shelter < 0.72:
			eff_rad *= 0.65
			env_mult *= 0.72
		elif src_shelter >= 0.72 and bool(d.get("is_hot", false)):
			eff_rad *= 1.15
			env_mult *= 1.25 if raining_liquid else 1.12
		var drift := wind_dir_xz * (wind_strength * (0.35 if src_shelter >= 0.72 else 1.2))
		var eff_origin := Vector2(spos.x + drift.x, spos.z + drift.y)
		var dist := Vector2(world_pos.x - eff_origin.x, world_pos.z - eff_origin.y).length()
		if dist >= eff_rad:
			continue
		var u := 1.0 - clampf(dist / eff_rad, 0.0, 1.0)
		var falloff := u * u * (3.0 - 2.0 * u)
		var strength := float(d.get("intensity", 0.8)) * falloff * env_mult
		if strength > best_strength:
			best_strength = strength
			best_rec = d
	if best_rec.is_empty():
		return {"strength": 0.0, "source_id": "", "dish_id": "", "aroma_tag": "", "is_hot": false, "world_pos": Vector3.INF}
	return {
		"strength": clampf(best_strength, 0.0, 1.8),
		"source_id": String(best_rec.get("source_id", "")),
		"dish_id": String(best_rec.get("dish_id", "")),
		"aroma_tag": String(best_rec.get("aroma_tag", "savory_broth")),
		"delight_emote": String(best_rec.get("delight_emote", "happy")),
		"is_hot": bool(best_rec.get("is_hot", false)),
		"is_custom": bool(best_rec.get("is_custom", false)),
		"world_pos": best_rec.get("world_pos", Vector3.INF),
	}


func evaluate_ecology_chemistry(
	tile_map: Variant,
	player_pos: Vector3,
	weather_id: String,
	is_raining: bool = false,
	hour: int = 12,
	season_id: String = "summer",
	is_indoor: bool = false
) -> Dictionary:
	## Derives emergent weather × shelter × time × ecology cues in O(1)/bounded scan.
	active_chemistry_tags.clear()
	var shelter := compute_rain_shelter_at(tile_map, player_pos, is_indoor)
	var raining_liquid := is_liquid_rain_weather(weather_id, is_raining)
	var snowy := SNOWY_WEATHER_IDS.has(weather_id.strip_edges().to_lower())
	var cues: Array[String] = []
	if raining_liquid:
		if bool(shelter["blocks_rain"]):
			cues.append("eave_drip_bead")
			cues.append("cozy_shelter_glow")
		else:
			cues.append("raindrop_ripple")
			cues.append("worm_surface")
			cues.append("snail_leaf")
			if season_id == "summer" or season_id == "spring":
				cues.append("frog_ripple")
	elif snowy:
		cues.append("snow_crystal_glint")
		if hour >= 17 or hour < 7:
			cues.append("frost_steam")
	else:
		if hour >= 6 and hour < 17:
			cues.append("pollinator_butterfly")
			if hour < 10:
				cues.append("dew_sparkle")
		elif hour >= 17 or hour < 6:
			cues.append("firefly_drift")
			cues.append("reading_tea_warmth")
	if not active_aroma_sources.is_empty():
		cues.append("aroma_plume")
	for c in cues:
		if not active_chemistry_tags.has(c):
			active_chemistry_tags.append(c)
	return {
		"shelter": shelter,
		"raining_liquid": raining_liquid,
		"snowy": snowy,
		"cues": cues,
		"aroma_count": active_aroma_sources.size(),
	}


func tick_aroma_and_chemistry(delta: float, weather_id: String = "", is_raining: bool = false) -> Dictionary:
	## Advances active hot-dish aroma decay & rain cooling with zero save writes.
	if is_nan(delta) or not is_finite(delta) or delta <= 0.0:
		return {"expired": 0, "active": active_aroma_sources.size()}
	var raining_liquid := is_liquid_rain_weather(weather_id, is_raining)
	var expired: Array[String] = []
	for k in active_aroma_sources.keys():
		var rec := active_aroma_sources[k] as Dictionary
		var s_f := float(rec.get("shelter_factor", 0.0))
		var is_hot := bool(rec.get("is_hot", false))
		var cool_mult := 1.0
		if is_hot and raining_liquid and s_f < 0.72:
			cool_mult = 1.45 # Open rain cools hot soup faster!
		elif is_hot and s_f >= 0.72:
			cool_mult = 0.80 # 1m-voxel roof/eave keeps warmth & aroma lingering!
		var rem := float(rec.get("remaining_sec", 0.0)) - delta * cool_mult
		if rem <= 0.0:
			expired.append(String(k))
		else:
			rec["remaining_sec"] = rem
			var dur := maxf(1.0, float(rec.get("duration_sec", 120.0)))
			rec["fade_ratio"] = clampf(rem / dur, 0.0, 1.0)
	for ek in expired:
		active_aroma_sources.erase(ek)
	return {"expired": expired.size(), "active": active_aroma_sources.size()}


# --- 40-Second Curiosity Pacer & Invisible Tutorial Hooks ---

func tick_curiosity_pacer(delta: float, player_pos: Vector3, env_ctx: Dictionary = {}) -> Dictionary:
	## Guarantees one subtle, non-intrusive diegetic curiosity anchor every [28s .. 40s].
	if is_nan(delta) or not is_finite(delta) or delta <= 0.0:
		return {}
	_curiosity_elapsed_sec += delta
	if _curiosity_elapsed_sec < _curiosity_next_target_sec:
		return {}
	var actual_gap := _curiosity_elapsed_sec
	_curiosity_elapsed_sec = 0.0
	var rng := _ensure_chem_rng()
	_curiosity_next_target_sec = clampf(rng.randf_range(31.0, 38.5), CURIOSITY_MIN_INTERVAL_SEC, CURIOSITY_MAX_INTERVAL_SEC)
	_curiosity_event_count += 1
	_curiosity_intervals_sec.append(actual_gap)
	if _curiosity_intervals_sec.size() > MAX_CURIOSITY_HISTORY:
		_curiosity_intervals_sec.remove_at(0)

	var kind := "songbird_hop"
	var aroma := sample_aroma_at(player_pos, String(env_ctx.get("weather_id", "")), bool(env_ctx.get("is_raining", false)))
	if float(aroma.get("strength", 0.0)) >= 0.25:
		kind = "aroma_waft"
	elif is_liquid_rain_weather(String(env_ctx.get("weather_id", "")), bool(env_ctx.get("is_raining", false))):
		kind = "eave_drip_bead" if bool(env_ctx.get("sheltered", false)) else "raindrop_ripple"
	else:
		var pool := ["songbird_hop", "butterfly_drift", "book_tea_glint", "wind_chime_breeze"]
		kind = pool[_curiosity_rotation_idx % pool.size()]
		_curiosity_rotation_idx += 1

	_last_curiosity_anchor = {
		"kind": kind,
		"interval_sec": actual_gap,
		"seq": _curiosity_event_count,
		"world_pos": player_pos + Vector3(2.4, 0.4, -1.6),
		"diegetic": true,
		"popup": false,
	}
	return _last_curiosity_anchor.duplicate(true)


func get_curiosity_pacer_stats() -> Dictionary:
	var max_gap := 0.0
	var min_gap := 999.0 if not _curiosity_intervals_sec.is_empty() else 0.0
	var sum_gap := 0.0
	for g in _curiosity_intervals_sec:
		if g > max_gap:
			max_gap = g
		if g < min_gap:
			min_gap = g
		sum_gap += g
	var avg_gap := (sum_gap / float(_curiosity_intervals_sec.size())) if not _curiosity_intervals_sec.is_empty() else 0.0
	return {
		"event_count": _curiosity_event_count,
		"min_interval_sec": min_gap,
		"max_interval_sec": max_gap,
		"avg_interval_sec": avg_gap,
		"next_target_sec": _curiosity_next_target_sec,
		"last_anchor": _last_curiosity_anchor.duplicate(true),
	}


func record_affordance_mastered(cue_id: String, amount: int = 1) -> bool:
	if cue_id.is_empty() or amount <= 0:
		return false
	var next_n := int(_mastered_affordances.get(cue_id, 0)) + amount
	_mastered_affordances[cue_id] = next_n
	var need := int(_affordance_thresholds.get(cue_id, 1))
	return next_n >= need


func is_affordance_mastered(cue_id: String) -> bool:
	var need := int(_affordance_thresholds.get(cue_id, 1))
	return int(_mastered_affordances.get(cue_id, 0)) >= need


func evaluate_diegetic_affordance(cue_id: String, context: Dictionary = {}) -> Dictionary:
	## Zero-popup contextual cue (gaze + pulse + spatial chime). Auto-retires on mastery.
	if is_affordance_mastered(cue_id):
		return {"cue_id": cue_id, "active": false, "mastered": true, "show_popup": false, "pulse_strength": 0.0, "sound_cue": ""}
	var sound_cue := "curiosity_ping"
	match cue_id:
		"rain_shelter":
			sound_cue = "eave_drip"
		"hot_aroma_dish":
			sound_cue = "aroma_chime"
		"sheltered_soil_water":
			sound_cue = "water_pour"
		"bench_lamp_nook":
			sound_cue = "book_rustle"
	return {
		"cue_id": cue_id,
		"active": true,
		"mastered": false,
		"show_popup": false,
		"gaze_target": context.get("target_pos", Vector3.INF),
		"pulse_strength": 0.42,
		"sound_cue": sound_cue,
	}

