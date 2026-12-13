extends RefCounted
## Mai Valley · 参数化室内空间与功能群组生成器 (无 class_name，由调用方 preload)
## 公共入口:
##   static func generate(template: Dictionary, building: Dictionary, key: String, seed_value: int) -> Dictionary
## 核心保证:
##   1. 纯 JSON 兼容深复制输出，可直接由 ValleySceneLoader.load_scene_from_dict / serialize_scene_dict 加载保存。
##   2. 严格确定性 (本地 RandomNumberGenerator)，零全局随机副作用，不修改入参 template/building。
##   3. 保留 template.room_spec 的 front_wing / door_x / exit_portal_to 与厅房外框尺寸。
##   4. 4 栋精修地标 (bldg_east_wing / bldg_main_gable / greenhouse_base_3m / bldg_lavender_patisserie)
##      保留原 scene_id、家具数量、所有 inst_uid/交互/角色/坐姿/关键位置，并执行参数化安全点缀与表面绑定补齐。
##   5. 6 栋原生特色室内 (bldg_bakery_2f / bldg_herbalist_mansard / bldg_stone_annex /
##      bldg_hillside_teahouse / bldg_cliff_cottage / bldg_harbor_guildhall) 按房型尺寸驱动相对分区、
##      隔断、家具功能群组、surface_binding 与有效 asset_links，residents_ref 置空，均含 floor_lamp_01。
##   6. 任意其他 key 视为 UGC 新建筑，按 building 外立面主题/尺寸/屋顶自适应生成对应风格与功能的室内。

const SHOWCASE_KEYS: Array[String] = [
	"bldg_east_wing",
	"bldg_main_gable",
	"greenhouse_base_3m",
	"bldg_lavender_patisserie"
]

const VALID_THEMES: Array[String] = [
	"oak_warm",
	"sage_teal",
	"butter_moss",
	"blush_walnut",
	"slate_studio",
	"terracotta_bakery",
	"lavender_conservatory",
	"navy_library"
]

# 内置资产精确 XZ 占用尺寸 [width_x, depth_z] (取自 block_catalog.json)
const CATALOG_FOOTPRINTS: Dictionary = {
	"in_hearth_grand": [3.56, 1.58],
	"in_stove_castiron": [2.01, 1.47],
	"in_kitchen_counter": [4.32, 1.48],
	"in_kitchen_island_bar": [3.36, 1.48],
	"in_bakery_display_case": [3.18, 1.28],
	"in_dining_table_round": [2.73, 2.07],
	"in_coffee_table_set": [2.43, 1.38],
	"in_sofa_plush": [3.97, 1.54],
	"in_armchair_coral": [2.13, 1.56],
	"in_chair_wood": [1.22, 1.09],
	"in_barstool_high": [0.88, 0.88],
	"in_floor_lamp": [0.91, 0.95],
	"in_gramophone": [0.98, 1.02],
	"in_planter_tall": [1.74, 1.36],
	"in_bookcase_double": [3.67, 0.95],
	"in_hutch_china_cabinet": [2.58, 1.08],
	"in_wardrobe_armoire": [2.62, 1.19],
	"in_writing_desk": [2.91, 1.43],
	"in_vanity_mirror_desk": [2.16, 1.00],
	"in_nightstand_wood": [1.19, 1.08],
	"in_wooden_trunk": [2.07, 1.11],
	"in_bed_wide": [3.60, 3.88],
	"in_piano_upright": [2.56, 1.14],
	"in_piano_bench_velvet": [1.68, 0.86],
	"in_window_daybed_bench": [3.24, 1.32],
	"in_potting_bench": [2.33, 0.90],
	"in_artist_easel_canvas": [1.38, 1.26],
	"in_folding_screen_3panel": [2.69, 0.45],
	"in_clawfoot_bathtub": [2.68, 1.38],
	"ext_apothecary_cabinet": [2.67, 1.11],
	"prop_flowerpots": [1.30, 1.01],
	"prop_tea_table": [1.93, 1.42],
	"prop_garden_bench": [2.78, 1.02],
	"in_rug_parlor_large": [6.40, 4.26],
	"in_rug_sage_large": [5.49, 3.64]
}

# 墙挂资产默认宽度、贴墙内缩量与标准挂高
const WALL_ASSET_SPECS: Dictionary = {
	"in_window_curtains_large": {"w": 3.52, "inset": 0.20, "y": 3.28},
	"ugc_indoor_daylight_window": {"w": 2.64, "inset": 0.02, "y": 3.22},
	"window_bay_oriel": {"w": 2.31, "inset": 0.24, "y": 3.36},
	"window_round_rose": {"w": 1.63, "inset": 0.18, "y": 3.74},
	"window_arched_2f": {"w": 1.20, "inset": 0.18, "y": 3.42},
	"in_wall_shelf_dishes": {"w": 3.33, "inset": 0.24, "y": 2.95},
	"wall_painting_landscape": {"w": 1.58, "inset": 0.14, "y": 3.45},
	"wall_banner_tapestry": {"w": 1.29, "inset": 0.14, "y": 3.12},
	"wall_clock_pendulum": {"w": 0.72, "inset": 0.16, "y": 3.46},
	"wall_coat_rack": {"w": 1.82, "inset": 0.20, "y": 3.00},
	"wall_sconce_double_candle": {"w": 0.72, "inset": 0.16, "y": 3.62},
	"wall_wisteria_vine": {"w": 1.77, "inset": 0.16, "y": 3.92}
}

# 高度 >= 2.5m、靠墙摆放时会遮挡同段墙挂件的家具 ID
const TALL_WALL_BLOCKERS: Array[String] = [
	"in_hearth_grand",
	"in_stove_castiron",
	"in_bookcase_double",
	"in_hutch_china_cabinet",
	"in_wardrobe_armoire",
	"ugc_bookshelf_curio",
	"ugc_arched_curio_alcove"
]

# 平顶内置资产的精确 tier_0 表面平面 (与 ValleySceneLoader.get_record_local_surface_planes 严格对齐)
const CATALOG_SURFACE_HOSTS: Dictionary = {
	"in_kitchen_island_bar": {"id": "tier_0", "y": 1.33, "min_x": -1.54, "max_x": 1.54, "min_z": -0.68, "max_z": 0.68},
	"in_bakery_display_case": {"id": "tier_0", "y": 1.88, "min_x": -1.46, "max_x": 1.46, "min_z": -0.58, "max_z": 0.58},
	"ext_apothecary_cabinet": {"id": "tier_0", "y": 1.97, "min_x": -1.22, "max_x": 1.22, "min_z": -0.51, "max_z": 0.51},
	"in_nightstand_wood": {"id": "tier_0", "y": 1.02, "min_x": -0.54, "max_x": 0.54, "min_z": -0.49, "max_z": 0.49},
	"in_wooden_trunk": {"id": "tier_0", "y": 1.01, "min_x": -0.95, "max_x": 0.95, "min_z": -0.51, "max_z": 0.51},
	"in_piano_upright": {"id": "tier_0", "y": 2.28, "min_x": -1.17, "max_x": 1.17, "min_z": -0.52, "max_z": 0.52}
}

const FLAT_FLOOR_IDS: Array[String] = [
	"in_rug_parlor_large",
	"in_rug_sage_large"
]

const SEAT_BLOCK_IDS: Array[String] = [
	"in_armchair_coral",
	"in_sofa_plush",
	"in_chair_wood",
	"in_barstool_high",
	"in_piano_bench_velvet",
	"in_window_daybed_bench",
	"prop_garden_bench",
	"ugc_cushioned_bench",
	"ugc_bentwood_bistro_settee",
	"ugc_tea_low_chabudai"
]

const SHOWCASE_DECOR_VARIANTS: Dictionary = {
	"in_planter_tall": ["default", "cream_pot", "teal_pot"],
	"prop_potted_herb": ["default", "cream_pot", "teal_pot"],
	"wall_painting_landscape": ["default", "sunset", "lavender_hills"],
	"wall_banner_tapestry": ["default", "coral_gold", "lavender"],
	"wall_wisteria_vine": ["default", "climbing_rose", "white_jasmine"]
}


# ==============================================================================
# 内部布局规划与约束求解上下文
# ==============================================================================
class PlanCtx extends RefCounted:
	var key: String
	var seed_base: int
	var rng: RandomNumberGenerator
	var width_m: float
	var depth_m: float
	var wall_h: float
	var hx: float
	var hz: float
	var door_x: float
	var has_front_wing: bool = false
	var wing_min_x: float = 0.0
	var wing_max_x: float = 0.0
	var wing_depth: float = 0.0

	var blocks: Array = []
	var links: Array = []
	var used_uids: Dictionary = {}
	var footprints: Array = []       # Array of {rect: Rect2, tag: String}
	var reservations: Array = []     # Array of {rect: Rect2, tag: String}
	var wall_spans: Dictionary = {"back": [], "left": [], "right": []}
	var host_registry: Dictionary = {}
	var surface_slots: Dictionary = {}
	var uid_seq: Dictionary = {}

	func _init(p_key: String, p_seed: int, room_spec: Dictionary) -> void:
		key = p_key
		seed_base = p_seed
		rng = RandomNumberGenerator.new()
		rng.seed = p_seed
		width_m = clampf(float(room_spec.get("width_m", 16.4)), 10.0, 26.0)
		depth_m = clampf(float(room_spec.get("depth_m", 10.8)), 8.0, 18.0)
		wall_h = clampf(float(room_spec.get("wall_height_m", 5.75)), 4.2, 7.2)
		hx = width_m * 0.5
		hz = depth_m * 0.5
		var fw_v: Variant = room_spec.get("front_wing", null)
		if fw_v is Dictionary and not (fw_v as Dictionary).is_empty():
			var fw: Dictionary = fw_v
			if fw.has("min_x") and fw.has("max_x") and fw.has("depth_m"):
				wing_min_x = float(fw["min_x"])
				wing_max_x = float(fw["max_x"])
				wing_depth = float(fw["depth_m"])
				has_front_wing = (wing_max_x - wing_min_x) >= 3.19 and wing_depth >= 0.5
		door_x = float(room_spec.get("door_x", 0.0))
		if has_front_wing:
			door_x = clampf(door_x, wing_min_x + 1.5, wing_max_x - 1.5)
		else:
			door_x = clampf(door_x, -hx + 1.8, hx - 1.8)
		_reserve_core_circulation(room_spec.get("exit_side", "front"))

	func _reserve_core_circulation(exit_side: String) -> void:
		# 中心通达枢纽 (0, 0) 始终畅通，供导航寻路与进门分流
		reserve_rect(Rect2(Vector2(-1.25, -1.15), Vector2(2.50, 2.30)), "center_hub")
		if exit_side in ["left", "right"]:
			# The passage runs from the side threshold into the central clear area.
			reserve_rect(Rect2(-hx if exit_side == "left" else 0.0, 0.12, hx, 1.98), "door_to_center")
			return
		# 门口向主厅纵深走廊 (覆盖 door_x 入口及主厅汇合段)
		var entry_x0: float = clampf(door_x - 1.45, -hx + 0.1, hx - 0.1)
		var entry_x1: float = clampf(door_x + 1.45, -hx + 0.1, hx - 0.1)
		var entry_z0: float = maxf(0.15, hz - 2.65)
		reserve_rect(Rect2(Vector2(entry_x0, entry_z0), Vector2(maxf(0.5, entry_x1 - entry_x0), hz - entry_z0 + 0.25)), "door_entry")
		# 从 door_x 汇流到房间中心的横向连接通道
		var link_x0: float = minf(door_x, 0.0) - 0.95
		var link_x1: float = maxf(door_x, 0.0) + 0.95
		var link_z: float = minf(hz - 1.45, maxf(1.35, hz * 0.44))
		reserve_rect(Rect2(Vector2(link_x0, link_z - 0.95), Vector2(link_x1 - link_x0, 1.90)), "door_to_center")

	func reserve_rect(r: Rect2, tag: String = "reserved") -> void:
		if r.size.x > 0.01 and r.size.y > 0.01:
			reservations.append({"rect": r, "tag": tag})

	func reserve_circle(cx: float, cz: float, radius: float, tag: String = "reserved_pt") -> void:
		reserve_rect(Rect2(Vector2(cx - radius, cz - radius), Vector2(radius * 2.0, radius * 2.0)), tag)

	func register_partition(part: Dictionary) -> void:
		if part.is_empty():
			return
		var px: float = float(part.get("x", 0.0))
		var end_z: float = float(part.get("end_z", -1.5))
		var ret_m: float = float(part.get("return_m", 0.0))
		var pad: float = 0.42
		# 竖向矮墙 (x, -hz) -> (x, end_z)
		var stem_len: float = maxf(0.25, end_z - (-hz))
		reserve_rect(Rect2(Vector2(px - pad, -hz), Vector2(pad * 2.0, stem_len + pad)), "partition_stem")
		# 横向折返段 (x, end_z) -> (x + ret_m, end_z)
		if absf(ret_m) >= 0.25:
			var rx0: float = minf(px, px + ret_m) - pad
			var rx1: float = maxf(px, px + ret_m) + pad
			reserve_rect(Rect2(Vector2(rx0, end_z - pad), Vector2(rx1 - rx0, pad * 2.0)), "partition_return")
		# 在折返口前方预留 1.5m 宽的通行口，防止家具把隔断后的内角彻底堵死
		var tip_x: float = px + ret_m
		var open_dir: float = 1.0 if ret_m >= 0.0 else -1.0
		if absf(ret_m) < 0.25:
			open_dir = 1.0 if px < 0.0 else -1.0
		var pass_x0: float = minf(tip_x + open_dir * 0.2, tip_x + open_dir * 1.95)
		var pass_x1: float = maxf(tip_x + open_dir * 0.2, tip_x + open_dir * 1.95)
		pass_x0 = clampf(pass_x0, -hx + 0.35, hx - 0.35)
		pass_x1 = clampf(pass_x1, -hx + 0.35, hx - 0.35)
		if pass_x1 - pass_x0 > 0.45:
			reserve_rect(Rect2(Vector2(pass_x0, end_z - 0.95), Vector2(pass_x1 - pass_x0, 2.05)), "partition_passage")

	func pick(arr: Array, fallback: Variant = "") -> Variant:
		if arr.is_empty():
			return fallback
		return arr[rng.randi_range(0, arr.size() - 1)]

	func jitter(max_abs: float) -> float:
		if max_abs <= 0.0001:
			return 0.0
		return rng.randf_range(-max_abs, max_abs)

	func next_ugc_seed() -> int:
		return 100 + int(rng.randi() % 8900)

	func alloc_uid(requested: String, prefix: String) -> String:
		var clean: String = requested.strip_edges()
		if not clean.is_empty() and not used_uids.has(clean):
			used_uids[clean] = true
			return clean
		var base: String = clean if not clean.is_empty() else prefix
		var n: int = int(uid_seq.get(base, 1))
		while true:
			var cand: String = "%s_%02d" % [base, n]
			n += 1
			if not used_uids.has(cand):
				uid_seq[base] = n
				used_uids[cand] = true
				return cand
		return base + "_99"

	func compute_footprint_size(block_id: String, ugc_params: Dictionary) -> Vector2:
		if CATALOG_FOOTPRINTS.has(block_id):
			var arr: Array = CATALOG_FOOTPRINTS[block_id]
			return Vector2(float(arr[0]), float(arr[1]))
		match block_id:
			"ugc_bookshelf_curio":
				return Vector2(float(ugc_params.get("width_m", 2.3)) + 0.16, float(ugc_params.get("depth_m", 0.72)) + 0.14)
			"ugc_cushioned_bench":
				return Vector2(float(ugc_params.get("width_m", 2.5)), float(ugc_params.get("depth_m", 1.04)))
			"ugc_planter_trellis":
				return Vector2(float(ugc_params.get("width_m", 2.1)) + 0.12, 0.86)
			"ugc_long_feast_table":
				return Vector2(float(ugc_params.get("width_m", 2.6)), float(ugc_params.get("depth_m", 1.28)) + 0.08)
			"ugc_tea_low_chabudai":
				return Vector2(2.82, 1.94)
			"ugc_vinyl_record_stand":
				return Vector2(1.52, 0.74)
			"ugc_partition_half_counter":
				return Vector2(float(ugc_params.get("width_m", 2.4)) + 0.14, 0.50)
			"ugc_partition_glass_lattice":
				return Vector2(float(ugc_params.get("width_m", 2.6)) + 0.10, 0.34)
			"ugc_partition_shaker_wall":
				return Vector2(float(ugc_params.get("width_m", 2.6)) + 0.12, 0.38)
			"ugc_arched_curio_alcove":
				return Vector2(float(ugc_params.get("width_m", 1.8)), 0.65)
			"ugc_bentwood_bistro_settee":
				return Vector2(float(ugc_params.get("width_m", 1.5)) + 0.06, 0.61)
			"ugc_apothecary_gable_hutch":
				return Vector2(float(ugc_params.get("width_m", 1.65)) + 0.24, 0.79)
			"ugc_market_stall":
				return Vector2(float(ugc_params.get("width_m", 2.75)) + 0.67, 1.91)
			_:
				return Vector2(1.40, 1.10)

	static func rotated_half_extents(sz: Vector2, rot_y_deg: float) -> Vector2:
		var rad: float = deg_to_rad(rot_y_deg)
		var ca: float = absf(cos(rad))
		var sa: float = absf(sin(rad))
		return Vector2(sz.x * 0.5 * ca + sz.y * 0.5 * sa, sz.x * 0.5 * sa + sz.y * 0.5 * ca)

	func _is_rect_clear(r: Rect2, allow_reservations: bool) -> bool:
		for fp_v in footprints:
			var fp: Dictionary = fp_v
			if (fp["rect"] as Rect2).intersects(r, false):
				return false
		if not allow_reservations:
			for rv_v in reservations:
				var rv: Dictionary = rv_v
				if (rv["rect"] as Rect2).intersects(r, false):
					return false
		return true

	func _reserve_wall_for_tall_block(block_id: String, cx: float, cz: float, he: Vector2) -> void:
		if not (block_id in TALL_WALL_BLOCKERS):
			return
		var pad: float = 0.28
		if cz - he.y <= -hz + 1.05:
			(wall_spans["back"] as Array).append(Vector2(cx - he.x - pad, cx + he.x + pad))
		if cx - he.x <= -hx + 1.05:
			(wall_spans["left"] as Array).append(Vector2(cz - he.y - pad, cz + he.y + pad))
		if cx + he.x >= hx - 1.05:
			(wall_spans["right"] as Array).append(Vector2(cz - he.y - pad, cz + he.y + pad))

	func _resolve_surface_planes_for(block_id: String, ugc_params: Dictionary) -> Array:
		if CATALOG_SURFACE_HOSTS.has(block_id):
			return [(CATALOG_SURFACE_HOSTS[block_id] as Dictionary).duplicate(true)]
		match block_id:
			"ugc_long_feast_table":
				var w: float = float(ugc_params.get("width_m", 2.6))
				var d: float = float(ugc_params.get("depth_m", 1.28))
				var h: float = float(ugc_params.get("height_m", 1.18))
				var top_y: float = (h + 0.01) if not bool(ugc_params.get("auto_tableware", true)) else (h + 0.396)
				return [{
					"id": "tier_0",
					"y": snappedf(top_y, 0.001),
					"min_x": snappedf(-w * 0.46, 0.005),
					"max_x": snappedf(w * 0.46, 0.005),
					"min_z": snappedf(-(d * 0.5 + 0.04) * 0.92, 0.005),
					"max_z": snappedf((d * 0.5 + 0.04) * 0.92, 0.005)
				}]
			"ugc_partition_half_counter":
				var w2: float = float(ugc_params.get("width_m", 2.4))
				var h2: float = float(ugc_params.get("height_m", 1.12))
				return [{
					"id": "tier_0",
					"y": snappedf(h2, 0.001),
					"min_x": snappedf(-(w2 * 0.5 + 0.07) * 0.92, 0.005),
					"max_x": snappedf((w2 * 0.5 + 0.07) * 0.92, 0.005),
					"min_z": -0.22,
					"max_z": 0.22
				}]
			"ugc_arched_curio_alcove":
				return [
					{"id": "tier_0", "y": 0.128, "min_x": -0.76, "max_x": 0.76, "min_z": -0.20, "max_z": 0.22},
					{"id": "tier_1", "y": 0.658, "min_x": -0.74, "max_x": 0.74, "min_z": -0.19, "max_z": 0.22},
					{"id": "tier_2", "y": 1.467, "min_x": -0.74, "max_x": 0.74, "min_z": -0.19, "max_z": 0.22},
					{"id": "tier_3", "y": 1.900, "min_x": -0.82, "max_x": 0.82, "min_z": -0.24, "max_z": 0.24}
				]
			"ugc_apothecary_gable_hutch":
				return [
					{"id": "tier_0", "y": 0.880, "min_x": -0.76, "max_x": 0.76, "min_z": -0.30, "max_z": 0.30},
					{"id": "tier_1", "y": 1.008, "min_x": -0.68, "max_x": 0.68, "min_z": -0.26, "max_z": -0.02},
					{"id": "tier_2", "y": 1.730, "min_x": -0.72, "max_x": 0.72, "min_z": -0.28, "max_z": 0.02}
				]
			"ugc_bookshelf_curio":
				var hw: float = float(ugc_params.get("width_m", 2.3)) * 0.5 - 0.12
				return [
					{"id": "tier_0", "y": 0.170, "min_x": -hw, "max_x": hw, "min_z": -0.22, "max_z": 0.28},
					{"id": "tier_1", "y": 1.063, "min_x": -hw, "max_x": hw, "min_z": -0.22, "max_z": 0.28},
					{"id": "tier_2", "y": 1.920, "min_x": -hw, "max_x": hw, "min_z": -0.22, "max_z": 0.28},
					{"id": "tier_3", "y": 2.778, "min_x": -hw, "max_x": hw, "min_z": -0.22, "max_z": 0.28}
				]
			"ugc_vinyl_record_stand":
				return [
					{"id": "tier_0", "y": 0.265, "min_x": -0.68, "max_x": 0.68, "min_z": -0.30, "max_z": 0.30},
					{"id": "tier_1", "y": 1.110, "min_x": -0.70, "max_x": 0.70, "min_z": -0.32, "max_z": 0.32}
				]
			_:
				return []

	func place_floor(
		block_id: String,
		req_uid: String,
		target_x: float,
		target_z: float,
		rot_y: float = 0.0,
		opts: Dictionary = {}
	) -> String:
		var ugc_params: Dictionary = (opts.get("ugc_params", {}) as Dictionary).duplicate(true) if opts.get("ugc_params", null) is Dictionary else {}
		var is_flat: bool = block_id in FLAT_FLOOR_IDS
		var sz: Vector2 = compute_footprint_size(block_id, ugc_params)
		var he: Vector2 = rotated_half_extents(sz, rot_y)
		var wall_pad: float = float(opts.get("wall_pad", 0.18 if not is_flat else 0.25))
		var front_pad: float = float(opts.get("front_pad", 0.55 if not is_flat else 0.35))
		var min_x: float = -hx + wall_pad + he.x
		var max_x: float = hx - wall_pad - he.x
		var min_z: float = -hz + wall_pad + he.y
		var max_z: float = hz - front_pad - he.y
		if min_x > max_x:
			min_x = 0.0
			max_x = 0.0
		if min_z > max_z:
			min_z = 0.0
			max_z = 0.0

		var base_x: float = clampf(target_x, min_x, max_x)
		var base_z: float = clampf(target_z, min_z, max_z)
		var final_x: float = base_x
		var final_z: float = base_z

		if not is_flat:
			var clear_m: float = float(opts.get("clearance", 0.18))
			var allow_res: bool = bool(opts.get("allow_reserved", false))
			var found: bool = false
			var search_dirs: Array = [
				Vector2(0.0, 0.0),
				Vector2(1.0, 0.0), Vector2(-1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.0, -1.0),
				Vector2(1.0, 1.0), Vector2(-1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, -1.0)
			]
			var max_steps: int = int(opts.get("search_steps", 8))
			var step_m: float = float(opts.get("search_step", 0.35))
			for ring in range(0, max_steps + 1):
				var dist: float = float(ring) * step_m
				var dir_limit: int = 1 if ring == 0 else search_dirs.size()
				for di in range(dir_limit):
					var dv: Vector2 = search_dirs[di]
					var cx: float = clampf(base_x + dv.x * dist, min_x, max_x)
					var cz: float = clampf(base_z + dv.y * dist, min_z, max_z)
					var cand_rect: Rect2 = Rect2(
						Vector2(cx - he.x - clear_m, cz - he.y - clear_m),
						Vector2((he.x + clear_m) * 2.0, (he.y + clear_m) * 2.0)
					)
					if _is_rect_clear(cand_rect, allow_res):
						final_x = cx
						final_z = cz
						found = true
						break
				if found:
					break
			if not found and not bool(opts.get("required", false)):
				return ""
			if not found:
				# 必需项 (如 floor_lamp_01 或主座椅) 放宽净距重新求解
				for ring2 in range(0, 14):
					var dist2: float = float(ring2) * 0.42
					for dv2 in search_dirs:
						var cx2: float = clampf(base_x + (dv2 as Vector2).x * dist2, min_x, max_x)
						var cz2: float = clampf(base_z + (dv2 as Vector2).y * dist2, min_z, max_z)
						var tight_rect: Rect2 = Rect2(
							Vector2(cx2 - he.x - 0.04, cz2 - he.y - 0.04),
							Vector2((he.x + 0.04) * 2.0, (he.y + 0.04) * 2.0)
						)
						if _is_rect_clear(tight_rect, false):
							final_x = cx2
							final_z = cz2
							found = true
							break
					if found:
						break
			var reg_pad: float = float(opts.get("footprint_pad", 0.06))
			footprints.append({
				"rect": Rect2(
					Vector2(final_x - he.x - reg_pad, final_z - he.y - reg_pad),
					Vector2((he.x + reg_pad) * 2.0, (he.y + reg_pad) * 2.0)
				),
				"tag": req_uid
			})
			_reserve_wall_for_tall_block(block_id, final_x, final_z, he)
			if block_id in SEAT_BLOCK_IDS and bool(opts.get("reserve_approach", true)):
				var rad_s: float = deg_to_rad(rot_y)
				var fwd_s: Vector2 = Vector2(sin(rad_s), cos(rad_s))
				var reach: float = sz.y * 0.5 + 0.68
				var ap_c: Vector2 = Vector2(final_x, final_z) + fwd_s * reach
				reserve_circle(ap_c.x, ap_c.y, 0.58, "seat_approach_" + req_uid)

		var uid: String = alloc_uid(req_uid, block_id.replace("in_", "").replace("ugc_", "").replace("prop_", ""))
		var y_val: float = 0.01 if is_flat else float(opts.get("y", 0.0))
		var entry: Dictionary = {
			"id": block_id,
			"inst_uid": uid,
			"pos": [snappedf(final_x, 0.01), snappedf(y_val, 0.001), snappedf(final_z, 0.01)],
			"rot_y": snappedf(rot_y, 0.1)
		}
		var variant_s: String = String(opts.get("variant", "default"))
		if not variant_s.is_empty() and variant_s != "default":
			entry["variant"] = variant_s
		if bool(opts.get("mirror_x", false)):
			entry["mirror_x"] = true
		if opts.get("state", null) is Dictionary and not (opts["state"] as Dictionary).is_empty():
			entry["state"] = (opts["state"] as Dictionary).duplicate(true)
		if block_id.begins_with("ugc_"):
			entry["ugc_seed"] = int(opts.get("ugc_seed", next_ugc_seed()))
			if not ugc_params.is_empty():
				entry["ugc_params"] = ugc_params
		blocks.append(entry)

		var planes: Array = _resolve_surface_planes_for(block_id, ugc_params)
		if not planes.is_empty():
			host_registry[uid] = {
				"id": block_id,
				"pos": Vector3(float(entry["pos"][0]), float(entry["pos"][1]), float(entry["pos"][2])),
				"rot_y": float(entry["rot_y"]),
				"mirror_x": bool(entry.get("mirror_x", false)),
				"planes": planes
			}
		return uid

	func place_wall(
		wall_side: String,
		along_coord: float,
		block_id: String,
		req_uid: String,
		opts: Dictionary = {}
	) -> String:
		var spec: Dictionary = WALL_ASSET_SPECS.get(block_id, {"w": 1.4, "inset": 0.16, "y": 3.3})
		var ugc_params: Dictionary = (opts.get("ugc_params", {}) as Dictionary).duplicate(true) if opts.get("ugc_params", null) is Dictionary else {}
		var item_w: float = float(spec["w"])
		if block_id == "ugc_indoor_daylight_window" and ugc_params.has("width_m"):
			item_w = float(ugc_params["width_m"]) + 0.44
		var inset: float = float(opts.get("inset", float(spec["inset"])))
		var y_val: float = float(opts.get("y", float(spec["y"])))
		var min_a: float = 0.0
		var max_a: float = 0.0
		if wall_side == "back":
			min_a = -hx + item_w * 0.5 + 0.45
			max_a = hx - item_w * 0.5 - 0.45
		else:
			# 左右侧墙呈 4 段阶梯剖切下降，仅在后半全高/高段挂窗画，避免悬空穿出低矮前段
			min_a = -hz + item_w * 0.5 + 0.55
			max_a = -0.10 * hz - item_w * 0.5
			if max_a < min_a:
				return ""

		var span_list: Array = wall_spans.get(wall_side, [])
		var pad: float = float(opts.get("pad", 0.22))
		var base_a: float = clampf(along_coord, min_a, max_a)
		var chosen_a: float = base_a
		var placed_ok: bool = false
		for step_i in range(0, 7):
			var offsets: Array = [0.0] if step_i == 0 else [float(step_i) * 0.45, -float(step_i) * 0.45]
			for off_v in offsets:
				var off: float = float(off_v)
				var ca: float = clampf(base_a + off, min_a, max_a)
				var a0: float = ca - item_w * 0.5 - pad
				var a1: float = ca + item_w * 0.5 + pad
				var overlap: bool = false
				for sp_v in span_list:
					var sp: Vector2 = sp_v
					if a0 < sp.y and a1 > sp.x:
						overlap = true
						break
				if not overlap:
					chosen_a = ca
					placed_ok = true
					break
			if placed_ok:
				break
		if not placed_ok:
			return ""

		span_list.append(Vector2(chosen_a - item_w * 0.5, chosen_a + item_w * 0.5))
		var pos_arr: Array = []
		var rot_y: float = 0.0
		if wall_side == "back":
			pos_arr = [snappedf(chosen_a, 0.01), snappedf(y_val, 0.01), snappedf(-hz + inset, 0.01)]
			rot_y = 0.0
		elif wall_side == "left":
			pos_arr = [snappedf(-hx + inset, 0.01), snappedf(y_val, 0.01), snappedf(chosen_a, 0.01)]
			rot_y = 90.0
		else:
			pos_arr = [snappedf(hx - inset, 0.01), snappedf(y_val, 0.01), snappedf(chosen_a, 0.01)]
			rot_y = -90.0

		var uid: String = alloc_uid(req_uid, block_id.replace("in_", "").replace("wall_", "").replace("ugc_", ""))
		var entry: Dictionary = {
			"id": block_id,
			"inst_uid": uid,
			"pos": pos_arr,
			"rot_y": rot_y
		}
		var variant_s: String = String(opts.get("variant", "default"))
		if not variant_s.is_empty() and variant_s != "default":
			entry["variant"] = variant_s
		if opts.get("state", null) is Dictionary and not (opts["state"] as Dictionary).is_empty():
			entry["state"] = (opts["state"] as Dictionary).duplicate(true)
		if block_id.begins_with("ugc_"):
			entry["ugc_seed"] = int(opts.get("ugc_seed", next_ugc_seed()))
			if not ugc_params.is_empty():
				entry["ugc_params"] = ugc_params
		blocks.append(entry)
		return uid

	func place_on_host(
		host_uid: String,
		plane_id: String,
		local_x: float,
		local_z: float,
		block_id: String,
		req_uid: String,
		opts: Dictionary = {}
	) -> String:
		if host_uid.is_empty() or not host_registry.has(host_uid):
			return ""
		var host: Dictionary = host_registry[host_uid]
		var chosen_plane: Dictionary = {}
		for pv in host["planes"]:
			var pd: Dictionary = pv
			if String(pd["id"]) == plane_id:
				chosen_plane = pd
				break
		if chosen_plane.is_empty():
			return ""

		var mx0: float = float(chosen_plane["min_x"]) + 0.06
		var mx1: float = float(chosen_plane["max_x"]) - 0.06
		var mz0: float = float(chosen_plane["min_z"]) + 0.04
		var mz1: float = float(chosen_plane["max_z"]) - 0.04
		if mx0 > mx1:
			mx0 = (float(chosen_plane["min_x"]) + float(chosen_plane["max_x"])) * 0.5
			mx1 = mx0
		if mz0 > mz1:
			mz0 = (float(chosen_plane["min_z"]) + float(chosen_plane["max_z"])) * 0.5
			mz1 = mz0

		var lx: float = snappedf(clampf(local_x, mx0, mx1), 0.005)
		var lz: float = snappedf(clampf(local_z, mz0, mz1), 0.005)
		var slot_key: String = host_uid + ":" + plane_id
		if not surface_slots.has(slot_key):
			surface_slots[slot_key] = []
		var taken: Array = surface_slots[slot_key]
		for existing_v in taken:
			var ep: Vector2 = existing_v
			if ep.distance_to(Vector2(lx, lz)) < 0.34:
				# 沿 X 轴尝试错位避让
				var shifted: bool = false
				for dx in [0.42, -0.42, 0.72, -0.72]:
					var cand_x: float = snappedf(clampf(lx + dx, mx0, mx1), 0.005)
					var ok_slot: bool = true
					for ex2_v in taken:
						if (ex2_v as Vector2).distance_to(Vector2(cand_x, lz)) < 0.34:
							ok_slot = false
							break
					if ok_slot:
						lx = cand_x
						shifted = true
						break
				if not shifted:
					return ""
				break
		taken.append(Vector2(lx, lz))

		var host_pos: Vector3 = host["pos"]
		var host_rot: float = float(host["rot_y"])
		var host_mir: bool = bool(host["mirror_x"])
		var sx: float = -1.0 if host_mir else 1.0
		var rot_y_rel: float = snappedf(float(opts.get("rot_y_rel", 0.0)), 0.1)
		var mirror_rel: bool = bool(opts.get("mirror_rel", false))
		var world_p: Vector3 = host_pos + Vector3(lx * sx, float(chosen_plane["y"]), lz).rotated(Vector3.UP, deg_to_rad(host_rot))
		var world_rot: float = fposmod(host_rot + sx * rot_y_rel, 360.0)
		if world_rot > 180.0:
			world_rot -= 360.0

		var uid: String = alloc_uid(req_uid, block_id.replace("prop_", "").replace("ugc_", "").replace("ext_", ""))
		var entry: Dictionary = {
			"id": block_id,
			"inst_uid": uid,
			"pos": [snappedf(world_p.x, 0.001), snappedf(world_p.y, 0.001), snappedf(world_p.z, 0.001)],
			"rot_y": snappedf(world_rot, 0.1),
			"surface_binding": {
				"host_uid": host_uid,
				"plane_id": plane_id,
				"local_x": lx,
				"local_z": lz,
				"rot_y_rel": rot_y_rel,
				"mirror_rel": mirror_rel
			}
		}
		if host_mir != mirror_rel:
			entry["mirror_x"] = true
		var variant_s: String = String(opts.get("variant", "default"))
		if not variant_s.is_empty() and variant_s != "default":
			entry["variant"] = variant_s
		if opts.get("state", null) is Dictionary and not (opts["state"] as Dictionary).is_empty():
			entry["state"] = (opts["state"] as Dictionary).duplicate(true)
		if block_id.begins_with("ugc_"):
			entry["ugc_seed"] = int(opts.get("ugc_seed", next_ugc_seed()))
			if opts.get("ugc_params", null) is Dictionary and not (opts["ugc_params"] as Dictionary).is_empty():
				entry["ugc_params"] = (opts["ugc_params"] as Dictionary).duplicate(true)
		blocks.append(entry)
		return uid

	func add_link(
		link_id: String,
		source_uid: String,
		when_signal: String,
		target_uid: String,
		do_action: String
	) -> void:
		if source_uid.is_empty() or target_uid.is_empty() or source_uid == target_uid:
			return
		if not used_uids.has(source_uid) or not used_uids.has(target_uid):
			return
		links.append({
			"id": link_id,
			"label": "%s -> %s" % [when_signal, do_action],
			"source_uid": source_uid,
			"when_signal": when_signal,
			"condition": {},
			"target_uid": target_uid,
			"do_action": do_action
		})

	func add_seat_link_pair(
		prefix: String,
		seat_uid: String,
		target_uid: String,
		on_action: String,
		off_action: String
	) -> void:
		add_link(prefix, seat_uid, "on_occupied", target_uid, on_action)
		if not off_action.is_empty():
			add_link(prefix + "_off", seat_uid, "on_vacated", target_uid, off_action)


# ==============================================================================
# 公共主入口
# ==============================================================================
static func generate(template: Dictionary, building: Dictionary, key: String, seed_value: int, door_sides: Array = []) -> Dictionary:
	var clean_key: String = key.strip_edges()
	var tpl_copy: Dictionary = template.duplicate(true)
	var bldg_copy: Dictionary = building.duplicate(true)
	var eff_seed: int = _derive_seed(clean_key, seed_value, bldg_copy)

	# 1. 四栋精修旗舰室内：保留原场景 ID、家具数量、所有 UID/交互/角色/坐姿/关键位置，做参数化安全点缀
	if clean_key in SHOWCASE_KEYS:
		return _adapt_showcase_template(tpl_copy, bldg_copy, clean_key, seed_value, eff_seed)

	# 2. 六栋原生特色室内 + 任意 UGC 新建筑：全新按尺寸与建筑外立面参数化构建
	var room_spec: Dictionary = _prepare_base_room_spec(tpl_copy, bldg_copy)
	var ctx: PlanCtx = PlanCtx.new(clean_key, eff_seed, room_spec)
	for side in door_sides:
		if side in ["left", "right"]:
			var x := -ctx.hx if side == "left" else ctx.hx - 2.35
			ctx.reserve_rect(Rect2(x, 0.10, 2.35, 2.15), "door_" + side)

	var scene_id: String = ""
	var is_builtin_six: bool = true
	match clean_key:
		"bldg_bakery_2f":
			scene_id = "indoor_bakery_2f"
			_build_bakery_shop(ctx, room_spec, bldg_copy)
		"bldg_herbalist_mansard":
			scene_id = "indoor_herbalist_mansard"
			_build_herbalist_shop(ctx, room_spec, bldg_copy)
		"bldg_stone_annex":
			scene_id = "indoor_stone_annex"
			_build_stone_annex_study(ctx, room_spec, bldg_copy)
		"bldg_hillside_teahouse":
			scene_id = "indoor_hillside_teahouse"
			_build_hillside_teahouse(ctx, room_spec, bldg_copy)
		"bldg_cliff_cottage":
			scene_id = "indoor_cliff_cottage"
			_build_cliff_cottage(ctx, room_spec, bldg_copy)
		"bldg_harbor_guildhall":
			scene_id = "indoor_harbor_guildhall"
			_build_harbor_guildhall(ctx, room_spec, bldg_copy)
		_:
			is_builtin_six = false
			scene_id = _resolve_ugc_scene_id(tpl_copy, clean_key)
			_build_ugc_building_interior(ctx, room_spec, bldg_copy)

	# 确保三项按外立面拟合的门廊字段与主厅尺寸未被破坏
	_restore_entrance_fit(room_spec, tpl_copy.get("room_spec", {}))

	var out_camera: Dictionary = _build_camera(tpl_copy, room_spec)
	var out_residents: Array = []
	if not is_builtin_six:
		var raw_res: Variant = tpl_copy.get("residents_ref", [])
		if raw_res is Array:
			out_residents = (raw_res as Array).duplicate(true)

	var out_scene: Dictionary = {
		"scene_id": scene_id,
		"type": "indoor",
		"room_spec": room_spec,
		"camera": out_camera,
		"residents_ref": out_residents,
		"blocks": ctx.blocks,
		"asset_links": ctx.links
	}
	return out_scene.duplicate(true)


# ==============================================================================
# 确定性种子派生 (FNV-1a 32-bit, 无全局随机副作用)
# ==============================================================================
static func _derive_seed(key: String, seed_value: int, building: Dictionary) -> int:
	var tag: String = "%s|%s|%s|%d" % [
		key,
		String(building.get("theme", "")),
		String(building.get("roof_type", "")),
		seed_value
	]
	var h: int = 2166136261
	var bytes: PackedByteArray = tag.to_utf8_buffer()
	for i in range(bytes.size()):
		h = int((h ^ int(bytes[i])) * 16777619) & 0x7FFFFFFF
	var combined: int = (h ^ ((seed_value * 2654435761) & 0x7FFFFFFF)) & 0x7FFFFFFF
	return combined if combined != 0 else 1337


# ==============================================================================
# 四栋精修地标：零回归保留 + 参数化表面绑定与装饰点缀适配
# ==============================================================================
static func _adapt_showcase_template(
	tpl: Dictionary,
	_building: Dictionary,
	_key: String,
	seed_value: int,
	eff_seed: int
) -> Dictionary:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = eff_seed

	var out: Dictionary = tpl.duplicate(true)
	out["type"] = "indoor"
	if not out.has("room_spec") or not (out["room_spec"] is Dictionary):
		out["room_spec"] = {"width_m": 16.4, "depth_m": 10.8, "wall_height_m": 5.75, "theme": "oak_warm", "door_x": 0.0}
	if not out.has("residents_ref") or not (out["residents_ref"] is Array):
		out["residents_ref"] = []
	if not out.has("blocks") or not (out["blocks"] is Array):
		out["blocks"] = []

	var blocks: Array = out["blocks"]
	# 1. 对齐平顶家具上的桌面摆件，在不产生任何坐标漂移的前提下补齐真实 surface_binding
	_attach_exact_surface_bindings(blocks)

	# 2. 在严格保持数量、UID、ID、位置、朝向、交互状态与角色坐姿完全不变的前提下，
	#    对已有 UGC 植物槽的 ugc_seed 和纯装饰件色板做确定性轻量点缀适配
	if seed_value != 0:
		for bv in blocks:
			if not (bv is Dictionary):
				continue
			var b: Dictionary = bv
			var bid: String = String(b.get("id", ""))
			if bid.begins_with("ugc_") and b.has("ugc_seed"):
				var base_s: int = int(b["ugc_seed"])
				b["ugc_seed"] = base_s + (absi(seed_value) % 97) * 7
			elif SHOWCASE_DECOR_VARIANTS.has(bid) and not b.has("state") and not b.has("surface_binding"):
				var opts: Array = SHOWCASE_DECOR_VARIANTS[bid]
				var cur_v: String = String(b.get("variant", "default"))
				if (rng.randi() % 3) == 0 and opts.size() > 1:
					var picked: String = String(opts[rng.randi() % opts.size()])
					if picked != cur_v:
						if picked == "default":
							b.erase("variant")
						else:
							b["variant"] = picked

	# 3. 保持 room_spec 中已有 front_wing / door_x / exit_portal_to 不变
	_restore_entrance_fit(out["room_spec"], tpl.get("room_spec", {}))
	return out


static func _attach_exact_surface_bindings(blocks: Array) -> void:
	var hosts: Array = []
	for bv in blocks:
		if not (bv is Dictionary):
			continue
		var b: Dictionary = bv
		var bid: String = String(b.get("id", ""))
		if CATALOG_SURFACE_HOSTS.has(bid) and b.has("inst_uid") and b.has("pos"):
			hosts.append(b)

	var used_slots: Dictionary = {}
	for bv2 in blocks:
		if not (bv2 is Dictionary):
			continue
		var child: Dictionary = bv2
		if child.has("surface_binding") or not child.has("pos"):
			continue
		var cid: String = String(child.get("id", ""))
		if not (cid.begins_with("prop_") or cid == "ext_vintage_radio" or cid == "ugc_ceramic_tea_service"):
			continue
		if cid in ["prop_flowerpots", "prop_garden_bench", "prop_tea_table", "prop_mailbox", "prop_clothesline"]:
			continue
		var cp_arr: Array = child["pos"]
		if cp_arr.size() < 3:
			continue
		var cp: Vector3 = Vector3(float(cp_arr[0]), float(cp_arr[1]), float(cp_arr[2]))
		if cp.y < 0.45:
			continue

		for hv in hosts:
			var host: Dictionary = hv
			var huid: String = String(host["inst_uid"])
			if huid == String(child.get("inst_uid", "")):
				continue
			var hp_arr: Array = host["pos"]
			var hp: Vector3 = Vector3(float(hp_arr[0]), float(hp_arr[1]), float(hp_arr[2]))
			var hrot: float = float(host.get("rot_y", 0.0))
			var hmir: bool = bool(host.get("mirror_x", false))
			var plane: Dictionary = CATALOG_SURFACE_HOSTS[String(host["id"])]
			if absf((hp.y + float(plane["y"])) - cp.y) > 0.005:
				continue
			var rel: Vector3 = (cp - hp).rotated(Vector3.UP, -deg_to_rad(hrot))
			var sx: float = -1.0 if hmir else 1.0
			var lx: float = snappedf(rel.x * sx, 0.005)
			var lz: float = snappedf(rel.z, 0.005)
			if lx < float(plane["min_x"]) + 0.01 or lx > float(plane["max_x"]) - 0.01:
				continue
			if lz < float(plane["min_z"]) + 0.01 or lz > float(plane["max_z"]) - 0.01:
				continue
			var slot_k: String = "%s:%s:%.3f:%.3f" % [huid, String(plane["id"]), lx, lz]
			if used_slots.has(slot_k):
				continue
			used_slots[slot_k] = true
			var croy: float = float(child.get("rot_y", 0.0))
			var cmir: bool = bool(child.get("mirror_x", false))
			child["surface_binding"] = {
				"host_uid": huid,
				"plane_id": String(plane["id"]),
				"local_x": lx,
				"local_z": lz,
				"rot_y_rel": snappedf((croy - hrot) * sx, 0.1),
				"mirror_rel": cmir != hmir
			}
			break


# ==============================================================================
# 基础 room_spec / 镜头准备与入口拟合保护
# ==============================================================================
static func _prepare_base_room_spec(tpl: Dictionary, building: Dictionary) -> Dictionary:
	var raw_rs: Dictionary = (tpl.get("room_spec", {}) as Dictionary).duplicate(true) if tpl.get("room_spec", null) is Dictionary else {}
	var w: float = float(raw_rs.get("width_m", snappedf(clampf(float(building.get("width_m", 5.2)) * 2.75, 14.4, 20.4), 0.2)))
	var d: float = float(raw_rs.get("depth_m", snappedf(clampf(float(building.get("depth_m", 3.8)) * 2.55, 10.2, 12.6), 0.2)))
	var h: float = float(raw_rs.get("wall_height_m", 5.8))
	var out: Dictionary = {
		"width_m": snappedf(clampf(w, 10.0, 26.0), 0.1),
		"depth_m": snappedf(clampf(d, 8.0, 18.0), 0.1),
		"wall_height_m": snappedf(clampf(h, 4.4, 7.0), 0.05),
		"theme": String(raw_rs.get("theme", "oak_warm"))
	}
	if not (String(out["theme"]) in VALID_THEMES):
		out["theme"] = "oak_warm"
	if raw_rs.get("finishes") is Dictionary:
		out["finishes"] = raw_rs.finishes.duplicate(true)
	_restore_entrance_fit(out, raw_rs)
	return out


static func _restore_entrance_fit(room_spec: Dictionary, source_rs: Variant) -> void:
	if not (source_rs is Dictionary):
		return
	var src: Dictionary = source_rs
	if src.has("front_wing") and src["front_wing"] is Dictionary:
		room_spec["front_wing"] = (src["front_wing"] as Dictionary).duplicate(true)
	if src.has("door_x"):
		room_spec["door_x"] = float(src["door_x"])
	if src.has("exit_portal_to"):
		room_spec["exit_portal_to"] = String(src["exit_portal_to"])


static func _build_camera(tpl: Dictionary, room_spec: Dictionary) -> Dictionary:
	if tpl.get("camera", null) is Dictionary and not (tpl["camera"] as Dictionary).is_empty():
		var cam: Dictionary = (tpl["camera"] as Dictionary).duplicate(true)
		return cam
	var w: float = float(room_spec.get("width_m", 16.4))
	return {
		"target": [0.0, 1.84, 0.20],
		"ortho_height_m": snappedf(clampf(w * 0.94, 15.2, 17.6), 0.05),
		"pitch": -30.0,
		"yaw": 0.0,
		"max_peek_yaw_deg": 14.0
	}


static func _resolve_ugc_scene_id(tpl: Dictionary, key: String) -> String:
	var existing: String = String(tpl.get("scene_id", "")).strip_edges()
	if not existing.is_empty():
		return existing
	var safe: String = ""
	for i in range(key.length()):
		var ch: String = key.substr(i, 1).to_lower()
		var code: int = ch.unicode_at(0)
		var is_ok: bool = (code >= 97 and code <= 122) or (code >= 48 and code <= 57) or ch == "_"
		safe += ch if is_ok else "_"
	safe = safe.strip_edges()
	if safe.is_empty():
		safe = "room"
	return "ugc_interior_" + safe


static func _set_safe_partition(ctx: PlanCtx, room_spec: Dictionary, x_ratio: float, end_z_ratio: float, return_ratio: float) -> void:
	var px: float = snappedf(clampf(x_ratio * ctx.hx, -ctx.hx + 2.6, ctx.hx - 2.6), 0.05)
	var ez: float = snappedf(clampf(end_z_ratio * ctx.hz, -ctx.hz + 1.8, -0.75), 0.05)
	var ret_m: float = snappedf(return_ratio * ctx.hx, 0.05)
	# 确保折返后与侧墙保持 >= 2.2m 通行宽度，不封死内角
	if ret_m > 0.0:
		ret_m = minf(ret_m, maxf(0.0, (ctx.hx - 2.35) - px))
	elif ret_m < 0.0:
		ret_m = maxf(ret_m, minf(0.0, (-ctx.hx + 2.35) - px))
	var part: Dictionary = {"x": px, "end_z": ez, "return_m": snappedf(ret_m, 0.05)}
	room_spec["partition"] = part
	ctx.register_partition(part)


static func _make_floor_zone(ctx: PlanCtx, rx0: float, rx1: float, rz0: float, rz1: float, theme_id: String) -> Dictionary:
	return {
		"min_x": snappedf(clampf(rx0 * ctx.hx, -ctx.hx, ctx.hx), 0.25),
		"max_x": snappedf(clampf(rx1 * ctx.hx, -ctx.hx, ctx.hx), 0.25),
		"min_z": snappedf(clampf(rz0 * ctx.hz, -ctx.hz, ctx.hz), 0.25),
		"max_z": snappedf(clampf(rz1 * ctx.hz, -ctx.hz, ctx.hz), 0.25),
		"theme": theme_id
	}


static func _snap_step(val: float, lo: float, hi: float, step: float) -> float:
	var clamped: float = clampf(val, lo, hi)
	var steps: int = roundi((clamped - lo) / step)
	return snappedf(clampf(lo + float(steps) * step, lo, hi), 0.01)


# ==============================================================================
# 通用功能群组组件 (按房间比例组合，避免整场景硬编码坐标表)
# ==============================================================================
static func _place_back_windows(
	ctx: PlanCtx,
	ratios: Array,
	block_id: String,
	variant: String,
	win_w: float = 2.2,
	uid_prefix: String = "win_back"
) -> Array[String]:
	var placed: Array[String] = []
	for i in range(ratios.size()):
		var rx: float = float(ratios[i])
		var opts: Dictionary = {"variant": variant}
		if block_id == "ugc_indoor_daylight_window":
			opts["ugc_params"] = {
				"width_m": _snap_step(win_w, 1.3, 3.5, 0.4),
				"height_m": 1.92,
				"has_curtains": true,
				"has_sill_pot": true
			}
		var uid: String = ctx.place_wall("back", rx * ctx.hx, block_id, "%s_%02d" % [uid_prefix, i + 1], opts)
		if not uid.is_empty():
			placed.append(uid)
	return placed


static func _place_dining_group(
	ctx: PlanCtx,
	cx: float,
	cz: float,
	table_w: float,
	table_var: String,
	chair_var: String,
	uid_tag: String,
	bench_on_front: bool = false,
	bench_var: String = "ochre_linen",
	side_seats_only: bool = false
) -> Dictionary:
	var tw: float = _snap_step(table_w, 1.7, 4.4, 0.45)
	var tbl_uid: String = ctx.place_floor(
		"ugc_long_feast_table",
		"table_" + uid_tag,
		cx,
		cz,
		0.0,
		{
			"variant": table_var,
			"ugc_params": {"width_m": tw, "depth_m": 1.28, "height_m": 1.18, "auto_tableware": false},
			"clearance": 0.22
		}
	)
	var seats: Array[String] = []
	if tbl_uid.is_empty():
		return {"table": "", "seats": seats}

	var t_pos: Vector3 = ctx.host_registry[tbl_uid]["pos"]
	var north_count: int = 2 if tw >= 2.6 else 1
	var x_offs: Array = [-tw * 0.27, tw * 0.27] if north_count == 2 else [0.0]
	for i in range(0 if side_seats_only else x_offs.size()):
		var c_uid: String = ctx.place_floor(
			"in_chair_wood",
			"chair_%s_n%02d" % [uid_tag, i + 1],
			t_pos.x + float(x_offs[i]),
			t_pos.z - 1.38,
			ctx.jitter(7.0),
			{"variant": chair_var, "clearance": 0.14}
		)
		if not c_uid.is_empty():
			seats.append(c_uid)

	if bench_on_front:
		var bw: float = _snap_step(tw * 0.68, 1.35, 2.70, 0.45)
		var b_uid: String = ctx.place_floor(
			"ugc_cushioned_bench",
			"bench_" + uid_tag,
			t_pos.x,
			t_pos.z + 1.56,
			0.0,
			{
				"variant": bench_var,
				"ugc_params": {"width_m": bw, "has_backrest": true},
				"clearance": 0.16
			}
		)
		if not b_uid.is_empty():
			seats.append(b_uid)
	else:
		var left_c: String = ctx.place_floor(
			"in_chair_wood",
			"chair_%s_w01" % uid_tag,
			t_pos.x - (tw * 0.5 + (1.40 if side_seats_only else 0.92)),
			t_pos.z + 0.05,
			86.0 + ctx.jitter(6.0),
			{"variant": chair_var, "clearance": 0.14}
		)
		if not left_c.is_empty():
			seats.append(left_c)
		var right_c: String = ctx.place_floor(
			"in_chair_wood",
			"chair_%s_e01" % uid_tag,
			t_pos.x + (tw * 0.5 + (1.40 if side_seats_only else 0.92)),
			t_pos.z + 0.05,
			-86.0 + ctx.jitter(6.0),
			{"variant": chair_var, "clearance": 0.14}
		)
		if not right_c.is_empty():
			seats.append(right_c)

	return {"table": tbl_uid, "seats": seats}


# ==============================================================================
# 1/6: bldg_bakery_2f · 02 烘焙铺 (暖砖烘焙炉 + 陈列甜点柜 + 半高收银台 + 试吃沙龙)
# ==============================================================================
static func _build_bakery_shop(ctx: PlanCtx, room_spec: Dictionary, _building: Dictionary) -> void:
	room_spec["theme"] = "terracotta_bakery"
	room_spec["wall_zones"] = {
		"back_left": "oak_warm",
		"left": "oak_warm",
		"back_right": "butter_moss"
	}
	room_spec["floor_zones"] = [
		_make_floor_zone(ctx, 0.18, 1.0, -0.35, 1.0, "oak_warm")
	]
	_set_safe_partition(ctx, room_spec, -0.14, -0.32, -0.22)

	# A. 后左烘培作坊区 (铸铁烤炉 + 揉面长台 + 挂墙餐盘架)
	ctx.place_floor("in_stove_castiron", "bakery_oven_01", -ctx.hx * 0.80, -ctx.hz + 0.96, 0.0, {
		"state": {"active_heat": true, "aroma_level": 1.0},
		"clearance": 0.14
	})
	var prep_var: String = String(ctx.pick(["cream_oak", "default"], "cream_oak"))
	ctx.place_floor("in_kitchen_counter", "bakery_prep_counter_01", -ctx.hx * 0.44, -ctx.hz + 0.96, 0.0, {
		"variant": prep_var,
		"clearance": 0.16
	})
	ctx.place_wall("back", -ctx.hx * 0.44, "in_wall_shelf_dishes", "bakery_dish_shelf_01", {"variant": "white_shelf", "y": 3.05})

	# B. 中左前台售卖陈列线 (玻璃烘焙柜 + 参数化半高吧台 + 吧凳 + 桌面面包/茶具表面绑定)
	var disp_uid: String = ctx.place_floor("in_bakery_display_case", "bakery_display_01", -ctx.hx * 0.62, -ctx.hz * 0.04, 0.0, {
		"variant": "terracotta_bakery",
		"state": {"active_heat": true, "aroma_level": 1.0},
		"clearance": 0.22
	})
	ctx.place_on_host(disp_uid, "tier_0", -0.68, 0.0, "prop_bread_basket", "bread_display_01", {"variant": "blueberry", "rot_y_rel": -8.0})
	ctx.place_on_host(disp_uid, "tier_0", 0.66, 0.02, "prop_espresso_cake_stand", "cake_display_01", {"variant": "default", "rot_y_rel": 10.0})

	var cnt_w: float = _snap_step(ctx.width_m * 0.155, 1.9, 3.4, 0.5)
	var cnt_uid: String = ctx.place_floor("ugc_partition_half_counter", "bakery_checkout_01", -ctx.hx * 0.56, ctx.hz * 0.42, 0.0, {
		"variant": "terracotta_bistro",
		"ugc_params": {"width_m": cnt_w, "height_m": 1.12, "depth_m": 0.48},
		"clearance": 0.24
	})
	var teapot_uid: String = ctx.place_on_host(cnt_uid, "tier_0", -0.45, 0.0, "prop_teapot_cups", "teapot_bakery_01", {
		"variant": String(ctx.pick(["coral_pot", "ochre_pot"], "coral_pot")),
		"state": {"active_heat": false},
		"rot_y_rel": 12.0
	})
	ctx.place_on_host(cnt_uid, "tier_0", 0.55, 0.0, "prop_table_lamp", "counter_lamp_01", {
		"variant": "coral_lamp",
		"state": {"powered": true, "dim_level": 1.05}
	})

	var stool_var: String = String(ctx.pick(["cream", "teal"], "cream"))
	var stool1_uid: String = ctx.place_floor("in_barstool_high", "stool_bakery_01", -ctx.hx * 0.65, ctx.hz * 0.68, 0.0, {"variant": stool_var, "clearance": 0.18, "required": true})
	ctx.place_floor("in_barstool_high", "stool_bakery_02", -ctx.hx * 0.45, ctx.hz * 0.68, 0.0, {"variant": stool_var, "clearance": 0.18})

	# C. 右侧顾客烘焙品尝沙龙 (地毯 + 长桌 + 弯木双人座/木椅 + 落地灯 + 复古瓷柜 + 收音机边柜)
	ctx.place_floor("in_rug_sage_large", "rug_bakery_01", ctx.hx * 0.55, ctx.hz * 0.22, 0.0, {"variant": "coral_warm"})
	ctx.place_floor("in_hutch_china_cabinet", "bakery_hutch_01", ctx.hx * 0.72, -ctx.hz + 0.76, 0.0, {"variant": "walnut_classic", "clearance": 0.16})
	var side_uid: String = ctx.place_floor("in_nightstand_wood", "bakery_radio_stand_01", ctx.hx * 0.34, -ctx.hz + 0.78, 0.0, {"variant": "cream", "clearance": 0.16})
	var radio_uid: String = ctx.place_on_host(side_uid, "tier_0", 0.0, 0.0, "ext_vintage_radio", "radio_bakery_01", {
		"variant": "alt_2_fabric_ochre",
		"state": {"playing": false},
		"rot_y_rel": -10.0
	})

	var tasting: Dictionary = _place_dining_group(ctx, ctx.hx * 0.56, ctx.hz * 0.22, ctx.width_m * 0.145, "default", "walnut", "tasting", false)
	var tbl_uid: String = String(tasting["table"])
	ctx.place_on_host(tbl_uid, "tier_0", -0.56, 0.0, "prop_bread_basket", "bread_tasting_01", {"variant": "default", "rot_y_rel": 16.0})
	ctx.place_on_host(tbl_uid, "tier_0", 0.54, 0.04, "prop_espresso_cake_stand", "cake_tasting_01", {"variant": "matcha_tea", "rot_y_rel": -14.0})

	var lamp_uid: String = ctx.place_floor("in_floor_lamp", "floor_lamp_01", ctx.hx * 0.22, -ctx.hz * 0.36, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.28,
		"required": true
	})
	ctx.place_floor("in_planter_tall", "planter_bakery_01", ctx.hx * 0.86, ctx.hz * 0.68, -18.0 + ctx.jitter(8.0), {"variant": "cream_pot"})
	ctx.place_floor("in_planter_tall", "planter_bakery_02", -ctx.hx * 0.86, ctx.hz * 0.64, 18.0 + ctx.jitter(8.0), {"variant": "default"})

	# D. 墙面采光与店铺挂饰
	_place_back_windows(ctx, [0.06, 0.48], "ugc_indoor_daylight_window", "blush_curtain", 2.2, "win_bakery")
	ctx.place_wall("left", -ctx.hz * 0.34, "wall_coat_rack", "coat_rack_bakery_01", {"variant": "ochre_scarf"})
	ctx.place_wall("right", -ctx.hz * 0.32, "wall_painting_landscape", "painting_bakery_01", {"variant": "sunset"})
	var sconce_uid: String = ctx.place_wall("back", -ctx.hx * 0.08, "wall_sconce_double_candle", "sconce_bakery_01", {
		"variant": "rose_copper",
		"state": {"powered": false, "dim_level": 1.15}
	})
	ctx.place_wall("back", ctx.hx * 0.22, "wall_clock_pendulum", "clock_bakery_01", {"variant": "oak_light"})

	# E. 跨资产功能联动
	var seat_arr: Array = tasting["seats"]
	var primary_seat: String = String(seat_arr[0]) if not seat_arr.is_empty() else stool1_uid
	ctx.add_seat_link_pair("lnk_bakery_lamp", primary_seat, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_bakery_radio", primary_seat, radio_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_bakery_sconce", primary_seat, sconce_uid, "turn_on", "turn_off")
	if not stool1_uid.is_empty():
		ctx.add_seat_link_pair("lnk_bakery_stool_tea", stool1_uid, teapot_uid, "activate_heat", "deactivate_heat")
		ctx.add_seat_link_pair("lnk_bakery_stool_lamp", stool1_uid, lamp_uid, "turn_on", "turn_off")


# ==============================================================================
# 2/6: bldg_herbalist_mansard · 04 药草铺 (悬山百草药柜 + 移栽配药台 + 问诊品茶角)
# ==============================================================================
static func _build_herbalist_shop(ctx: PlanCtx, room_spec: Dictionary, _building: Dictionary) -> void:
	room_spec["theme"] = "sage_teal"
	room_spec["wall_zones"] = {
		"back_left": "butter_moss",
		"left": "butter_moss",
		"back_right": "oak_warm"
	}
	room_spec["floor_zones"] = [
		_make_floor_zone(ctx, -1.0, 0.12, -1.0, -0.05, "terracotta_bakery")
	]
	_set_safe_partition(ctx, room_spec, 0.24, -0.26, 0.22)

	# A. 后左百草配药主柜群 (声明式悬山药草柜 + 百草实木柜 + 表面绑定草药盆/药典/灯)
	var hutch_w: float = _snap_step(ctx.width_m * 0.14, 1.65, 2.65, 0.5)
	var herb_mode: String = String(ctx.pick(["herbs", "potions"], "herbs"))
	var hutch_uid: String = ctx.place_floor("ugc_apothecary_gable_hutch", "apothecary_hutch_01", -ctx.hx * 0.68, -ctx.hz + 0.65, 0.0, {
		"variant": String(ctx.pick(["terracotta_apothecary", "default"], "terracotta_apothecary")),
		"ugc_params": {"width_m": hutch_w, "herb_mode": herb_mode, "has_lantern": true},
		"state": {"powered": false, "dim_level": 1.15},
		"clearance": 0.18
	})
	ctx.place_on_host(hutch_uid, "tier_0", -0.34, 0.06, "prop_potted_herb", "herb_hutch_01", {"variant": "cream_pot"})
	ctx.place_on_host(hutch_uid, "tier_0", 0.36, 0.06, "prop_book_stack", "herb_codex_01", {"variant": "pastel", "rot_y_rel": -10.0})

	var cab_uid: String = ctx.place_floor("ext_apothecary_cabinet", "apothecary_cabinet_01", -ctx.hx * 0.22, -ctx.hz + 0.78, 0.0, {
		"variant": "alt_1_wood_oak",
		"clearance": 0.18
	})
	ctx.place_on_host(cab_uid, "tier_0", -0.78, 0.0, "prop_table_lamp", "herb_desk_lamp_01", {
		"variant": "iron_lamp",
		"state": {"powered": true, "dim_level": 1.05}
	})
	ctx.place_on_host(cab_uid, "tier_0", 0.0, 0.02, "prop_potted_herb", "herb_pot_02", {"variant": "teal_pot", "rot_y_rel": 18.0})
	ctx.place_on_host(cab_uid, "tier_0", 0.76, -0.02, "prop_book_stack", "herb_codex_02", {"variant": "default", "rot_y_rel": -14.0})

	# B. 左侧育苗晒药与花架区
	ctx.place_floor("in_potting_bench", "herb_potting_01", -ctx.hx + 0.74, -ctx.hz * 0.06, 90.0, {"clearance": 0.20})
	ctx.place_floor("prop_flowerpots", "herb_pots_cluster_01", -ctx.hx + 1.05, ctx.hz * 0.42, 22.0 + ctx.jitter(10.0), {"clearance": 0.16})
	ctx.place_floor("ugc_planter_trellis", "herb_trellis_01", -ctx.hx * 0.56, ctx.hz * 0.62, 0.0, {
		"variant": "cream_rose",
		"ugc_params": {"width_m": 1.65, "has_trellis": true},
		"clearance": 0.20
	})

	# C. 右侧隔断后奇珍壁龛 + 问诊处方吧台与接待座椅
	var alcove_uid: String = ctx.place_floor("ugc_arched_curio_alcove", "herb_alcove_01", ctx.hx * 0.66, -ctx.hz + 0.58, 0.0, {
		"variant": "sage_museum",
		"ugc_params": {"width_m": 1.8, "height_m": 2.45, "tiers": 3, "has_keystone": true},
		"clearance": 0.16
	})
	ctx.place_on_host(alcove_uid, "tier_1", 0.0, 0.0, "prop_potted_herb", "alcove_herb_01", {"variant": "cream_pot"})
	ctx.place_on_host(alcove_uid, "tier_2", 0.0, 0.0, "ugc_ceramic_tea_service", "alcove_tea_01", {
		"variant": "jade_walnut",
		"ugc_params": {"width_m": 0.72, "tea_style": "celadon", "has_teapot": true}
	})

	var rx_cnt_uid: String = ctx.place_floor("ugc_partition_half_counter", "herb_consult_counter_01", ctx.hx * 0.52, ctx.hz * 0.04, 0.0, {
		"variant": "sage_pantry",
		"ugc_params": {"width_m": _snap_step(ctx.width_m * 0.13, 1.4, 2.4, 0.5), "height_m": 1.12, "depth_m": 0.48},
		"clearance": 0.22
	})
	var teapot_uid: String = ctx.place_on_host(rx_cnt_uid, "tier_0", -0.35, 0.0, "prop_teapot_cups", "teapot_herb_01", {
		"variant": "cream_pot",
		"state": {"active_heat": false}
	})
	ctx.place_on_host(rx_cnt_uid, "tier_0", 0.42, 0.0, "prop_book_stack", "rx_ledger_01", {"variant": "default", "rot_y_rel": 10.0})

	ctx.place_floor("in_rug_sage_large", "rug_herb_01", ctx.hx * 0.48, ctx.hz * 0.36, 0.0, {"variant": "default"})
	var arm_uid: String = ctx.place_floor("in_armchair_coral", "armchair_consult_01", ctx.hx * 0.58, ctx.hz * 0.56, -28.0 + ctx.jitter(8.0), {
		"variant": "sage",
		"clearance": 0.18,
		"required": true
	})
	ctx.place_floor("in_chair_wood", "chair_herb_01", -ctx.hx * 0.40, -ctx.hz * 0.14, 155.0 + ctx.jitter(10.0), {"variant": "sage", "clearance": 0.16})
	var lamp_uid: String = ctx.place_floor("in_floor_lamp", "floor_lamp_01", ctx.hx * 0.84, ctx.hz * 0.26, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.16,
		"required": true
	})
	var ns_uid: String = ctx.place_floor("in_nightstand_wood", "herb_radio_stand_01", ctx.hx * 0.82, -ctx.hz * 0.18, -90.0, {"variant": "sage", "clearance": 0.16})
	var radio_uid: String = ctx.place_on_host(ns_uid, "tier_0", 0.0, 0.0, "ext_vintage_radio", "radio_herb_01", {
		"variant": "default",
		"state": {"playing": false}
	})
	ctx.place_floor("in_planter_tall", "planter_herb_01", ctx.hx * 0.84, ctx.hz * 0.72, -20.0, {"variant": "teal_pot"})

	# D. 墙面窗户与植物挂饰
	_place_back_windows(ctx, [0.18, -0.44], "ugc_indoor_daylight_window", "teal_cottage", 1.7, "win_herb")
	ctx.place_wall("left", -ctx.hz * 0.48, "wall_banner_tapestry", "tapestry_herb_01", {"variant": "default"})
	ctx.place_wall("right", -ctx.hz * 0.42, "wall_painting_landscape", "painting_herb_01", {"variant": "lavender_hills"})
	ctx.place_wall("back", ctx.hx * 0.02, "wall_wisteria_vine", "vine_herb_01", {"variant": "white_jasmine"})
	ctx.place_wall("back", ctx.hx * 0.36, "wall_sconce_double_candle", "sconce_herb_01", {"variant": "wrought_iron"})

	# E. 跨资产功能联动
	ctx.add_seat_link_pair("lnk_herb_lamp", arm_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_herb_hutch", arm_uid, hutch_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_herb_teapot", arm_uid, teapot_uid, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_herb_radio", arm_uid, radio_uid, "start_playing", "stop_playing")


# ==============================================================================
# 3/6: bldg_stone_annex · 03 独居书房 (石砌书架墙 + 伏案写字台 + 黑胶阅读角 + 画架)
# ==============================================================================
static func _build_stone_annex_study(ctx: PlanCtx, room_spec: Dictionary, _building: Dictionary) -> void:
	room_spec["theme"] = "slate_studio"
	room_spec["wall_zones"] = {
		"back_left": "navy_library",
		"left": "navy_library",
		"back_right": "oak_warm"
	}
	room_spec["floor_zones"] = [
		_make_floor_zone(ctx, -1.0, -0.04, -1.0, 0.55, "navy_library")
	]
	_set_safe_partition(ctx, room_spec, -0.18, -0.24, -0.20)

	# A. 左侧深海胡桃木藏书与书桌区
	ctx.place_floor("in_bookcase_double", "study_bookcase_01", -ctx.hx * 0.72, -ctx.hz + 0.72, 0.0, {
		"variant": String(ctx.pick(["default", "light_oak"], "light_oak")),
		"clearance": 0.14
	})
	var shelf_w: float = _snap_step(ctx.width_m * 0.14, 1.85, 2.75, 0.45)
	var curio_shelf_uid: String = ctx.place_floor("ugc_bookshelf_curio", "study_curio_shelf_01", -ctx.hx + 0.68, -ctx.hz * 0.12, 90.0, {
		"variant": "sage_library",
		"ugc_params": {"width_m": shelf_w, "height_m": 3.85, "depth_m": 0.72, "tiers": 4},
		"clearance": 0.16
	})
	ctx.place_on_host(curio_shelf_uid, "tier_1", -0.35, 0.04, "prop_book_stack", "shelf_books_01", {"variant": "default"})
	ctx.place_on_host(curio_shelf_uid, "tier_2", 0.32, 0.04, "prop_potted_herb", "shelf_herb_01", {"variant": "teal_pot"})

	ctx.place_floor("in_writing_desk", "study_desk_01", -ctx.hx * 0.52, ctx.hz * 0.24, 180.0, {
		"variant": "walnut",
		"clearance": 0.22
	})
	var desk_chair_uid: String = ctx.place_floor("in_chair_wood", "chair_desk_01", -ctx.hx * 0.50, ctx.hz * 0.24 - 1.48, ctx.jitter(6.0), {
		"variant": "walnut",
		"clearance": 0.16,
		"required": true
	})

	var trunk_uid: String = ctx.place_floor("in_wooden_trunk", "study_trunk_01", -ctx.hx * 0.74, ctx.hz * 0.68, 12.0, {
		"variant": "navy_trunk",
		"clearance": 0.18
	})
	var desk_lamp_uid: String = ctx.place_on_host(trunk_uid, "tier_0", -0.42, 0.0, "prop_table_lamp", "study_lamp_02", {
		"variant": "iron_lamp",
		"state": {"powered": false, "dim_level": 1.1}
	})
	ctx.place_on_host(trunk_uid, "tier_0", 0.44, 0.02, "prop_book_stack", "trunk_books_01", {"variant": "pastel", "rot_y_rel": -14.0})

	# B. 右侧黑胶听音阅读与静物画架区
	ctx.place_floor("in_rug_sage_large", "rug_study_01", ctx.hx * 0.50, ctx.hz * 0.12, 0.0, {"variant": "default"})
	var alcove_uid: String = ctx.place_floor("ugc_arched_curio_alcove", "study_alcove_01", ctx.hx * 0.64, -ctx.hz + 0.58, 0.0, {
		"variant": "cream_library",
		"ugc_params": {"width_m": 1.8, "height_m": 2.45, "tiers": 3, "has_keystone": true},
		"clearance": 0.16
	})
	ctx.place_on_host(alcove_uid, "tier_1", 0.0, 0.0, "prop_book_stack", "alcove_books_01", {"variant": "default"})
	ctx.place_on_host(alcove_uid, "tier_2", 0.0, 0.0, "ugc_ceramic_tea_service", "alcove_tea_study_01", {
		"variant": "default",
		"ugc_params": {"width_m": 0.72, "tea_style": "porcelain", "has_teapot": true}
	})

	var vinyl_uid: String = ctx.place_floor("ugc_vinyl_record_stand", "vinyl_stand_01", ctx.hx * 0.24, -ctx.hz + 0.74, 0.0, {
		"variant": "walnut_retro",
		"state": {"playing": false},
		"clearance": 0.18
	})
	var teapot_uid: String = ctx.place_on_host(vinyl_uid, "tier_1", 0.36, 0.0, "prop_teapot_cups", "teapot_study_01", {
		"variant": "cream_pot",
		"state": {"active_heat": false}
	})

	var arm_uid: String = ctx.place_floor("in_armchair_coral", "armchair_reading_01", ctx.hx * 0.48, ctx.hz * 0.14, -22.0 + ctx.jitter(6.0), {
		"variant": String(ctx.pick(["teal", "ochre"], "teal")),
		"clearance": 0.22,
		"required": true
	})
	var lamp_uid: String = ctx.place_floor("in_floor_lamp", "floor_lamp_01", ctx.hx * 0.84, -ctx.hz * 0.14, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.16,
		"required": true
	})
	ctx.place_floor("in_artist_easel_canvas", "study_easel_01", ctx.hx * 0.80, ctx.hz * 0.54, -38.0 + ctx.jitter(8.0), {
		"variant": String(ctx.pick(["default", "sunset_canvas"], "default")),
		"clearance": 0.22
	})
	ctx.place_floor("in_planter_tall", "planter_study_01", ctx.hx * 0.86, -ctx.hz * 0.68, -16.0, {"variant": "teal_pot"})

	# C. 采光窗与挂画壁灯
	_place_back_windows(ctx, [-0.30, 0.36], "ugc_indoor_daylight_window", "teal_cottage", 1.7, "win_study")
	ctx.place_wall("back", 0.02, "window_arched_2f", "win_arch_study_01", {"variant": "sage_trim"})
	ctx.place_wall("left", -ctx.hz * 0.58, "wall_coat_rack", "coat_rack_study_01", {"variant": "teal_scarf"})
	ctx.place_wall("right", -ctx.hz * 0.42, "wall_painting_landscape", "painting_study_01", {"variant": "sunset"})
	var sconce_uid: String = ctx.place_wall("back", -ctx.hx * 0.08, "wall_sconce_double_candle", "sconce_study_01", {
		"variant": "wrought_iron",
		"state": {"powered": false, "dim_level": 1.15}
	})
	ctx.place_wall("back", ctx.hx * 0.12, "wall_clock_pendulum", "clock_study_01", {"variant": "sage_clock"})

	# D. 跨资产功能联动
	ctx.add_seat_link_pair("lnk_study_lamp", arm_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_study_vinyl", arm_uid, vinyl_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_study_teapot", arm_uid, teapot_uid, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_study_desk_lamp", desk_chair_uid, desk_lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_study_sconce", desk_chair_uid, sconce_uid, "turn_on", "turn_off")


# ==============================================================================
# 4/6: bldg_hillside_teahouse · 04 茶屋 (低案茶席 + 屏风床之间 + 冲泡茶吧 + 观景榻)
# ==============================================================================
static func _build_hillside_teahouse(ctx: PlanCtx, room_spec: Dictionary, _building: Dictionary) -> void:
	room_spec["theme"] = "oak_warm"
	room_spec["wall_zones"] = {
		"back_left": "butter_moss",
		"back_right": "sage_teal",
		"right": "sage_teal"
	}
	room_spec["floor_zones"] = [
		_make_floor_zone(ctx, -0.88, 0.08, -0.82, 0.48, "sage_teal")
	]
	_set_safe_partition(ctx, room_spec, 0.28, -0.24, 0.20)

	# A. 左侧主茶席与三折屏风床之间 (Chabudai 含双坐席 + 屏风 + 拱门茶器龛)
	ctx.place_floor("in_rug_sage_large", "rug_tea_01", -ctx.hx * 0.48, ctx.hz * 0.08, 0.0, {"variant": "default"})
	ctx.place_floor("in_folding_screen_3panel", "screen_tea_01", -ctx.hx * 0.54, -ctx.hz * 0.56, 8.0 + ctx.jitter(5.0), {
		"variant": String(ctx.pick(["teal_crane", "coral_blossom"], "teal_crane")),
		"clearance": 0.16
	})
	var chabudai_uid: String = ctx.place_floor("ugc_tea_low_chabudai", "chabudai_main_01", -ctx.hx * 0.48, ctx.hz * 0.06, 0.0, {
		"variant": String(ctx.pick(["default", "lavender_zabuton"], "default")),
		"clearance": 0.24,
		"required": true
	})

	var tokonoma_uid: String = ctx.place_floor("ugc_arched_curio_alcove", "tokonoma_alcove_01", -ctx.hx * 0.12, -ctx.hz + 0.58, 0.0, {
		"variant": "sage_museum",
		"ugc_params": {"width_m": 1.8, "height_m": 2.45, "tiers": 3, "has_keystone": true},
		"clearance": 0.16
	})
	ctx.place_on_host(tokonoma_uid, "tier_1", 0.0, 0.0, "ugc_ceramic_tea_service", "tokonoma_tea_01", {
		"variant": "jade_walnut",
		"ugc_params": {"width_m": 0.72, "tea_style": "celadon", "has_teapot": true}
	})
	ctx.place_on_host(tokonoma_uid, "tier_2", 0.0, 0.0, "prop_potted_herb", "tokonoma_herb_01", {"variant": "cream_pot"})

	# B. 后右冲泡茶吧区 (茶器立柜 + 半高茶台 + 吧凳 + 留声机)
	ctx.place_floor("in_hutch_china_cabinet", "tea_hutch_01", ctx.hx * 0.72, -ctx.hz + 0.78, 0.0, {
		"variant": String(ctx.pick(["walnut_classic", "teal_hutch"], "walnut_classic")),
		"clearance": 0.16
	})
	var bar_w: float = _snap_step(ctx.width_m * 0.15, 1.9, 2.9, 0.5)
	var tea_bar_uid: String = ctx.place_floor("ugc_partition_half_counter", "tea_prep_bar_01", ctx.hx * 0.56, -ctx.hz * 0.04, 0.0, {
		"variant": "walnut_bar",
		"ugc_params": {"width_m": bar_w, "height_m": 1.12, "depth_m": 0.48},
		"clearance": 0.22
	})
	var teapot_uid: String = ctx.place_on_host(tea_bar_uid, "tier_0", -0.52, 0.0, "prop_teapot_cups", "teapot_tea_01", {
		"variant": "ochre_pot",
		"state": {"active_heat": false}
	})
	ctx.place_on_host(tea_bar_uid, "tier_0", 0.12, 0.0, "ugc_ceramic_tea_service", "tea_service_bar_01", {
		"variant": "rose_kiln",
		"ugc_params": {"width_m": 0.72, "tea_style": "terracotta", "has_teapot": true}
	})
	ctx.place_on_host(tea_bar_uid, "tier_0", 0.72, 0.0, "prop_table_lamp", "tea_bar_lamp_01", {
		"variant": "default",
		"state": {"powered": true, "dim_level": 1.05}
	})
	var stool_uid: String = ctx.place_floor("in_barstool_high", "stool_tea_01", ctx.hx * 0.54, ctx.hz * 0.24, 0.0, {"variant": "cream", "clearance": 0.18})

	# C. 观景软榻、落地灯与留声机
	var bench_uid: String = ctx.place_floor("ugc_cushioned_bench", "bench_tea_view_01", ctx.hx * 0.58, ctx.hz * 0.66, -15.0 + ctx.jitter(6.0), {
		"variant": "ochre_linen",
		"ugc_params": {"width_m": 2.05, "has_backrest": true},
		"clearance": 0.18
	})
	var lamp_uid: String = ctx.place_floor("in_floor_lamp", "floor_lamp_01", -ctx.hx * 0.86, -ctx.hz * 0.24, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.16,
		"required": true
	})
	var gram_uid: String = ctx.place_floor("in_gramophone", "gramophone_tea_01", -ctx.hx * 0.84, ctx.hz * 0.56, 28.0, {
		"state": {"playing": false},
		"clearance": 0.18
	})
	ctx.place_floor("in_planter_tall", "planter_tea_01", ctx.hx * 0.85, ctx.hz * 0.42, -22.0, {"variant": "cream_pot"})
	ctx.place_floor("in_planter_tall", "planter_tea_02", -ctx.hx * 0.85, -ctx.hz * 0.72, 16.0, {"variant": "default"})

	# D. 墙面圆花窗、藤蔓与壁灯
	ctx.place_wall("back", -ctx.hx * 0.58, "window_round_rose", "win_rose_tea_01", {"variant": "terracotta_ring"})
	ctx.place_wall("back", ctx.hx * 0.26, "ugc_indoor_daylight_window", "win_tea_01", {
		"variant": "default",
		"ugc_params": {"width_m": 2.1, "height_m": 1.92, "has_curtains": true, "has_sill_pot": true}
	})
	ctx.place_wall("left", -ctx.hz * 0.42, "wall_banner_tapestry", "tapestry_tea_01", {"variant": "coral_gold"})
	ctx.place_wall("right", -ctx.hz * 0.36, "wall_wisteria_vine", "vine_tea_01", {"variant": "climbing_rose"})
	var sconce_uid: String = ctx.place_wall("back", -ctx.hx * 0.36, "wall_sconce_double_candle", "sconce_tea_01", {
		"variant": "rose_copper",
		"state": {"powered": false, "dim_level": 1.15}
	})

	# E. 跨资产功能联动
	ctx.add_seat_link_pair("lnk_tea_lamp", chabudai_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_tea_teapot", chabudai_uid, teapot_uid, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_tea_gramophone", chabudai_uid, gram_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_tea_sconce", chabudai_uid, sconce_uid, "turn_on", "turn_off")
	if not bench_uid.is_empty():
		ctx.add_seat_link_pair("lnk_tea_bench_lamp", bench_uid, lamp_uid, "turn_on", "turn_off")
	elif not stool_uid.is_empty():
		ctx.add_seat_link_pair("lnk_tea_stool_tea", stool_uid, teapot_uid, "activate_heat", "deactivate_heat")


# ==============================================================================
# 5/6: bldg_cliff_cottage · 02 山间壁炉小屋 (必须确保 (2.15, 0, -1.25) 畅通可达!)
# ==============================================================================
static func _build_cliff_cottage(ctx: PlanCtx, room_spec: Dictionary, _building: Dictionary) -> void:
	room_spec["theme"] = "blush_walnut"
	room_spec["wall_zones"] = {
		"back_left": "oak_warm",
		"left": "oak_warm",
		"back_right": "sage_teal",
		"right": "sage_teal"
	}
	room_spec["floor_zones"] = [
		_make_floor_zone(ctx, -1.0, -0.06, -1.0, 0.45, "oak_warm")
	]

	# 显式保留 Scene 07 关键回归锚点 (2.15, 0.0, -1.25) 及其往返中心 (0,0,0) 的宽阔通行廊道
	ctx.reserve_circle(2.15, -1.25, 1.05, "cliff_cottage_anchor")
	ctx.reserve_rect(Rect2(Vector2(-0.35, -1.95), Vector2(3.10, 2.35)), "cliff_cottage_lane")


	# A. 左侧山间壁炉起居群 (大壁炉 + 暖金地毯 + 靠墙沙发 + 茶几 + 围炉单椅 + 落地灯 + 留声机)
	var hearth_uid: String = ctx.place_floor("in_hearth_grand", "hearth_cottage_01", -ctx.hx * 0.46, -ctx.hz + 0.96, 0.0, {
		"variant": "warm_sandstone",
		"state": {"active_heat": false, "aroma_level": 1.0},
		"clearance": 0.18
	})
	ctx.place_floor("in_rug_parlor_large", "rug_cottage_01", -ctx.hx * 0.46, ctx.hz * 0.12, 0.0, {"variant": "ochre_gold"})
	ctx.place_floor("in_sofa_plush", "sofa_cottage_01", -ctx.hx + 1.08, ctx.hz * 0.16, 90.0, {
		"variant": String(ctx.pick(["ochre", "coral"], "ochre")),
		"clearance": 0.18
	})
	ctx.place_floor("in_coffee_table_set", "coffee_cottage_01", -ctx.hx * 0.48, ctx.hz * 0.16, 0.0, {
		"variant": "walnut",
		"clearance": 0.22
	})
	var arm_uid: String = ctx.place_floor("in_armchair_coral", "armchair_hearth_01", -ctx.hx * 0.18, -ctx.hz * 0.12, -26.0 + ctx.jitter(6.0), {
		"variant": "ochre",
		"clearance": 0.20,
		"required": true
	})
	var lamp_uid: String = ctx.place_floor("in_floor_lamp", "floor_lamp_01", -ctx.hx * 0.85, -ctx.hz * 0.64, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.16,
		"required": true
	})
	var gram_uid: String = ctx.place_floor("in_gramophone", "gramophone_cottage_01", -ctx.hx * 0.14, -ctx.hz + 0.82, -16.0, {
		"state": {"playing": false},
		"clearance": 0.18
	})

	# 山屋的卧室经右门进入，主厅后方留出采光阅读角。
	ctx.place_floor("in_window_daybed_bench", "daybed_cottage_01", ctx.hx * 0.61, -ctx.hz + 0.94, 0.0, {"variant": "sage_linen"})
	ctx.place_wall("back", ctx.hx * 0.61, "in_window_curtains_large", "win_cottage_reading", {"variant": "default"})
	ctx.place_floor("in_rug_sage_large", "reading_rug", ctx.hx * 0.61, -ctx.hz * 0.58, 0.0)
	# C. 前右山屋茶餐角 (落在 z > 1.2 远离 -1.25 锚点)
	var dining: Dictionary = _place_dining_group(ctx, ctx.hx * 0.54, ctx.hz * 0.52, 2.6, "walnut_coral", "walnut", "cabin", false, "ochre_linen", true)
	var tbl_uid: String = String(dining["table"])
	var teapot_uid: String = ctx.place_on_host(tbl_uid, "tier_0", -0.52, 0.0, "prop_teapot_cups", "teapot_cabin_01", {
		"variant": "coral_pot",
		"state": {"active_heat": false}
	})
	ctx.place_on_host(tbl_uid, "tier_0", 0.54, 0.02, "prop_bread_basket", "bread_cabin_01", {"variant": "default", "rot_y_rel": -12.0})

	ctx.place_floor("in_planter_tall", "planter_cottage_01", -ctx.hx * 0.86, ctx.hz * 0.68, 16.0, {"variant": "default"})
	ctx.place_floor("in_planter_tall", "planter_cottage_02", ctx.hx * 0.87, ctx.hz * 0.72, -18.0, {"variant": "cream_pot"})

	# D. 墙面飘窗、挂衣架、挂钟与壁灯
	ctx.place_wall("back", ctx.hx * 0.14, "window_bay_oriel", "win_bay_cottage_01", {"variant": "terracotta_roof"})
	ctx.place_wall("back", -ctx.hx * 0.78, "ugc_indoor_daylight_window", "win_cottage_01", {
		"variant": "teal_cottage",
		"ugc_params": {"width_m": 1.7, "height_m": 1.92, "has_curtains": true, "has_sill_pot": true}
	})
	ctx.place_wall("left", -ctx.hz * 0.42, "wall_coat_rack", "coat_rack_cottage_01", {"variant": "ochre_scarf"})
	ctx.place_wall("right", -ctx.hz * 0.44, "wall_painting_landscape", "painting_cottage_01", {"variant": "sunset"})
	ctx.place_wall("back", -ctx.hx * 0.14, "wall_clock_pendulum", "clock_cottage_01", {"variant": "default"})
	var sconce_uid: String = ctx.place_wall("back", ctx.hx * 0.36, "wall_sconce_double_candle", "sconce_cottage_01", {
		"variant": "wrought_iron",
		"state": {"powered": false, "dim_level": 1.15}
	})

	# E. 跨资产功能联动
	ctx.add_seat_link_pair("lnk_cottage_lamp", arm_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_cottage_hearth", arm_uid, hearth_uid, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_cottage_gram", arm_uid, gram_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_cottage_sconce", arm_uid, sconce_uid, "turn_on", "turn_off")
	var d_seats: Array = dining["seats"]
	if not d_seats.is_empty():
		ctx.add_seat_link_pair("lnk_cottage_tea", String(d_seats[0]), teapot_uid, "activate_heat", "deactivate_heat")


# ==============================================================================
# 6/6: bldg_harbor_guildhall · 09 商会接待会议厅 (深海藏书墙 + 接待柜台 + 议事长桌)
# ==============================================================================
static func _build_harbor_guildhall(ctx: PlanCtx, room_spec: Dictionary, _building: Dictionary) -> void:
	room_spec["theme"] = "navy_library"
	room_spec["wall_zones"] = {
		"back_left": "slate_studio",
		"left": "slate_studio",
		"back_center": "navy_library",
		"back_right": "oak_warm",
		"right": "oak_warm"
	}
	room_spec["floor_zones"] = [
		_make_floor_zone(ctx, -1.0, -0.20, -1.0, 0.50, "slate_studio")
	]
	_set_safe_partition(ctx, room_spec, -0.24, -0.28, -0.18)

	# A. 左侧商会接待台、档案书架与航海箱
	ctx.place_floor("in_bookcase_double", "guild_archive_01", -ctx.hx * 0.72, -ctx.hz + 0.72, 0.0, {
		"variant": "default",
		"clearance": 0.14
	})
	var rec_w: float = _snap_step(ctx.width_m * 0.145, 2.4, 3.4, 0.5)
	var desk_uid: String = ctx.place_floor("ugc_partition_half_counter", "guild_reception_desk_01", -ctx.hx * 0.62, -ctx.hz * 0.08, 0.0, {
		"variant": "walnut_bar",
		"ugc_params": {"width_m": rec_w, "height_m": 1.12, "depth_m": 0.48},
		"clearance": 0.24
	})
	ctx.place_on_host(desk_uid, "tier_0", -0.64, 0.0, "prop_table_lamp", "guild_desk_lamp_01", {
		"variant": "iron_lamp",
		"state": {"powered": true, "dim_level": 1.1}
	})
	ctx.place_on_host(desk_uid, "tier_0", 0.52, 0.0, "prop_book_stack", "guild_ledger_01", {"variant": "default", "rot_y_rel": -10.0})

	var trunk_uid: String = ctx.place_floor("in_wooden_trunk", "guild_chest_01", -ctx.hx + 1.05, ctx.hz * 0.36, 90.0, {
		"variant": "navy_trunk",
		"clearance": 0.18
	})
	ctx.place_on_host(trunk_uid, "tier_0", 0.0, 0.0, "prop_book_stack", "guild_charter_01", {"variant": "pastel"})

	var arm_uid: String = ctx.place_floor("in_armchair_coral", "armchair_guild_01", -ctx.hx * 0.18, ctx.hz * 0.42, 22.0 + ctx.jitter(6.0), {
		"variant": "ochre",
		"clearance": 0.20,
		"required": true
	})
	var lamp_uid: String = ctx.place_floor("in_floor_lamp", "floor_lamp_01", -ctx.hx * 0.34, -ctx.hz * 0.48, 0.0, {
		"state": {"powered": false, "dim_level": 1.2},
		"clearance": 0.16,
		"required": true
	})
	var gram_uid: String = ctx.place_floor("in_gramophone", "gramophone_guild_01", -ctx.hx * 0.42, -ctx.hz + 0.80, 14.0, {
		"state": {"playing": false},
		"clearance": 0.18
	})

	# B. 右侧大厅商会圆议长桌与贵宾席 (长桌 + 议事椅 + 迎宾软椅 + 茶点表面绑定)
	ctx.place_floor("in_rug_parlor_large", "rug_guild_01", ctx.hx * 0.44, ctx.hz * 0.12, 0.0, {"variant": "ocean_navy"})
	var council: Dictionary = _place_dining_group(ctx, ctx.hx * 0.44, ctx.hz * 0.10, ctx.width_m * 0.20, "walnut_coral", "walnut", "council", true, "ochre_linen")
	var council_tbl: String = String(council["table"])
	var teapot_uid: String = ctx.place_on_host(council_tbl, "tier_0", -0.95, 0.0, "prop_teapot_cups", "teapot_council_01", {
		"variant": "ochre_pot",
		"state": {"active_heat": false}
	})
	ctx.place_on_host(council_tbl, "tier_0", 0.05, 0.0, "prop_espresso_cake_stand", "refreshments_council_01", {
		"variant": "navy_gold",
		"rot_y_rel": 8.0
	})
	ctx.place_on_host(council_tbl, "tier_0", 1.02, 0.02, "prop_book_stack", "minutes_council_01", {
		"variant": "default",
		"rot_y_rel": -14.0
	})

	# C. 右后档案奇珍壁龛与陈列书架
	var alcove_uid: String = ctx.place_floor("ugc_arched_curio_alcove", "guild_alcove_01", ctx.hx * 0.18, -ctx.hz + 0.58, 0.0, {
		"variant": "cream_library",
		"ugc_params": {"width_m": 2.25, "height_m": 2.45, "tiers": 3, "has_keystone": true},
		"clearance": 0.16
	})
	ctx.place_on_host(alcove_uid, "tier_1", 0.0, 0.0, "ugc_ceramic_tea_service", "guild_trophy_tea_01", {
		"variant": "default",
		"ugc_params": {"width_m": 0.72, "tea_style": "porcelain", "has_teapot": true}
	})
	ctx.place_on_host(alcove_uid, "tier_2", 0.0, 0.0, "prop_book_stack", "guild_annals_01", {"variant": "default"})

	var curio_uid: String = ctx.place_floor("ugc_bookshelf_curio", "guild_bookshelf_01", ctx.hx * 0.72, -ctx.hz + 0.68, 0.0, {
		"variant": "oak_warm",
		"ugc_params": {"width_m": 2.75, "height_m": 3.85, "depth_m": 0.72, "tiers": 4},
		"clearance": 0.16
	})
	ctx.place_on_host(curio_uid, "tier_1", -0.52, 0.04, "prop_book_stack", "guild_shelf_books_01", {"variant": "default"})
	ctx.place_on_host(curio_uid, "tier_2", 0.48, 0.04, "prop_potted_herb", "guild_shelf_herb_01", {"variant": "teal_pot"})

	ctx.place_floor("in_planter_tall", "planter_guild_01", ctx.hx * 0.86, ctx.hz * 0.68, -18.0, {"variant": "teal_pot"})
	ctx.place_floor("in_planter_tall", "planter_guild_02", -ctx.hx * 0.86, ctx.hz * 0.68, 18.0, {"variant": "cream_pot"})

	# D. 商会花窗、旗帜、座钟与双壁灯
	ctx.place_wall("back", ctx.hx * 0.44, "window_round_rose", "win_rose_guild_01", {"variant": "slate_ring"})
	_place_back_windows(ctx, [-0.14, 0.84], "ugc_indoor_daylight_window", "teal_cottage", 2.1, "win_guild")
	var sconce_l: String = ctx.place_wall("back", ctx.hx * 0.30, "wall_sconce_double_candle", "sconce_guild_l", {
		"variant": "wrought_iron",
		"state": {"powered": false, "dim_level": 1.2}
	})
	var sconce_r: String = ctx.place_wall("back", ctx.hx * 0.56, "wall_sconce_double_candle", "sconce_guild_r", {
		"variant": "wrought_iron",
		"state": {"powered": false, "dim_level": 1.2}
	})
	ctx.place_wall("back", -ctx.hx * 0.38, "wall_clock_pendulum", "clock_guild_01", {"variant": "default"})
	ctx.place_wall("left", -ctx.hz * 0.42, "wall_coat_rack", "coat_rack_guild_01", {"variant": "teal_scarf"})
	ctx.place_wall("right", -ctx.hz * 0.38, "wall_banner_tapestry", "banner_guild_01", {"variant": "coral_gold"})

	# E. 跨资产功能联动
	ctx.add_seat_link_pair("lnk_guild_lamp", arm_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_guild_gram", arm_uid, gram_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_guild_sconce_l", arm_uid, sconce_l, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_guild_sconce_r", arm_uid, sconce_r, "turn_on", "turn_off")
	var c_seats: Array = council["seats"]
	if not c_seats.is_empty():
		var primary_council_seat: String = String(c_seats[c_seats.size() - 1])
		ctx.add_seat_link_pair("lnk_guild_council_tea", primary_council_seat, teapot_uid, "activate_heat", "deactivate_heat")
		ctx.add_seat_link_pair("lnk_guild_council_lamp", primary_council_seat, lamp_uid, "turn_on", "turn_off")


# ==============================================================================
# 任意 UGC 新建筑：根据外立面 theme / roof_type / floors 与实测尺寸自适应生成
# ==============================================================================
static func _build_ugc_building_interior(ctx: PlanCtx, room_spec: Dictionary, building: Dictionary) -> void:
	var ext_theme: String = String(building.get("theme", "")).strip_edges()
	var roof_type: String = String(building.get("roof_type", "gable")).strip_edges()
	var floors: int = int(building.get("floors", 1))
	var display_name: String = String(building.get("display_name", "")).to_lower()

	# 根据外立面主题与建筑形态映射功能原型
	var archetype: String = _pick_ugc_archetype(ext_theme, roof_type, floors, display_name, ctx)
	match archetype:
		"bakery_bistro":
			_build_bakery_shop(ctx, room_spec, building)
		"herbal_atelier":
			_build_herbalist_shop(ctx, room_spec, building)
		"stone_study":
			_build_stone_annex_study(ctx, room_spec, building)
		"teahouse_pavilion":
			_build_hillside_teahouse(ctx, room_spec, building)
		"guild_salon":
			_build_harbor_guildhall(ctx, room_spec, building)
		"conservatory_salon":
			_build_ugc_conservatory_salon(ctx, room_spec, building)
		"blush_residence":
			_build_ugc_blush_residence(ctx, room_spec, building)
		_:
			_build_ugc_warm_parlor(ctx, room_spec, building)


static func _pick_ugc_archetype(
	ext_theme: String,
	roof_type: String,
	floors: int,
	display_name: String,
	ctx: PlanCtx
) -> String:
	if "茶" in display_name or "tea" in display_name or "kiosk" in ctx.key:
		return "teahouse_pavilion"
	if "药" in display_name or "herb" in display_name or roof_type == "greenhouse":
		return "herbal_atelier"
	if "烘" in display_name or "面包" in display_name or "baker" in display_name:
		return "bakery_bistro"
	if "商" in display_name or "会" in display_name or "guild" in display_name:
		return "guild_salon"
	match ext_theme:
		"butter_bakery":
			return "bakery_bistro"
		"lavender_patisserie":
			return "conservatory_salon"
		"sage_clapboard":
			return "herbal_atelier"
		"harbor_navy_inn", "red_brick_guild":
			return "guild_salon" if (floors >= 2 or ctx.width_m >= 16.5) else "stone_study"
		"slate_wing":
			return "stone_study"
		"stone_cottage":
			return "teahouse_pavilion" if roof_type in ["hip_pavilion", "gable"] and (ctx.seed_base % 2 == 0) else "stone_study"
		"sandstone_kasbah":
			return "teahouse_pavilion"
		"blush_townhouse":
			return "blush_residence"
		"timber_cream":
			return "warm_parlor"
		_:
			return String(ctx.pick(["warm_parlor", "stone_study", "conservatory_salon", "teahouse_pavilion"], "warm_parlor"))


static func _build_ugc_conservatory_salon(ctx: PlanCtx, room_spec: Dictionary, _building: Dictionary) -> void:
	room_spec["theme"] = "lavender_conservatory"
	room_spec["wall_zones"] = {
		"back_left": "lavender_conservatory",
		"back_right": "blush_walnut",
		"right": "blush_walnut"
	}
	room_spec["floor_zones"] = [
		_make_floor_zone(ctx, 0.12, 0.96, -0.55, 0.55, "terracotta_bakery")
	]
	if ctx.width_m >= 15.6:
		_set_safe_partition(ctx, room_spec, -0.26, -0.26, -0.18)

	# 左侧琴艺沙龙
	var piano_uid: String = ctx.place_floor("in_piano_upright", "piano_ugc_01", -ctx.hx * 0.64, -ctx.hz + 0.80, 0.0, {
		"variant": String(ctx.pick(["cream_conservatory", "default"], "cream_conservatory")),
		"state": {"playing": false},
		"clearance": 0.16
	})
	ctx.place_on_host(piano_uid, "tier_0", -0.68, 0.0, "prop_table_lamp", "lamp_piano_ugc_01", {
		"variant": "default",
		"state": {"powered": false, "dim_level": 1.1}
	})
	ctx.place_on_host(piano_uid, "tier_0", 0.68, 0.0, "prop_potted_herb", "herb_piano_ugc_01", {"variant": "cream_pot"})
	var bench_uid: String = ctx.place_floor("in_piano_bench_velvet", "bench_piano_ugc_01", -ctx.hx * 0.64, -ctx.hz + 2.24, 0.0, {
		"variant": "lavender_velvet",
		"clearance": 0.16,
		"required": true
	})

	ctx.place_floor("in_rug_sage_large", "rug_salon_01", -ctx.hx * 0.44, ctx.hz * 0.34, 0.0, {"variant": "lavender"})
	var arm_uid: String = ctx.place_floor("in_armchair_coral", "armchair_salon_01", -ctx.hx * 0.48, ctx.hz * 0.36, 24.0, {
		"variant": "lavender",
		"clearance": 0.18,
		"required": true
	})
	var lamp_uid: String = ctx.place_floor("in_floor_lamp", "floor_lamp_01", -ctx.hx * 0.84, ctx.hz * 0.16, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.16,
		"required": true
	})

	# 右侧甜点吧台与花艺展示
	var bar_uid: String = ctx.place_floor("in_kitchen_island_bar", "island_salon_01", ctx.hx * 0.54, -ctx.hz * 0.06, 0.0, {
		"variant": "lavender_cream",
		"clearance": 0.22
	})
	ctx.place_on_host(bar_uid, "tier_0", -0.78, 0.0, "prop_espresso_cake_stand", "cake_salon_01", {"variant": "default"})
	var teapot_uid: String = ctx.place_on_host(bar_uid, "tier_0", 0.78, 0.0, "prop_teapot_cups", "teapot_salon_01", {
		"variant": "coral_pot",
		"state": {"active_heat": false}
	})
	var stool_uid: String = ctx.place_floor("in_barstool_high", "stool_salon_01", ctx.hx * 0.46, ctx.hz * 0.24, 0.0, {"variant": "lavender", "clearance": 0.16})
	ctx.place_floor("in_barstool_high", "stool_salon_02", ctx.hx * 0.64, ctx.hz * 0.24, 0.0, {"variant": "lavender", "clearance": 0.16})
	ctx.place_floor("in_hutch_china_cabinet", "hutch_salon_01", ctx.hx * 0.72, -ctx.hz + 0.78, 0.0, {"variant": "lavender_tea", "clearance": 0.16})
	ctx.place_floor("ugc_planter_trellis", "trellis_salon_01", ctx.hx * 0.14, -ctx.hz + 0.68, 0.0, {
		"variant": "stone_lavender",
		"ugc_params": {"width_m": 2.1, "has_trellis": false},
		"clearance": 0.16
	})
	ctx.place_floor("in_planter_tall", "planter_salon_01", ctx.hx * 0.85, ctx.hz * 0.66, -18.0, {"variant": "cream_pot"})

	ctx.place_wall("back", -ctx.hx * 0.64, "window_round_rose", "win_rose_salon_01", {"variant": "default"})
	_place_back_windows(ctx, [0.12, 0.44], "ugc_indoor_daylight_window", "lavender_curtain", 2.1, "win_salon")
	ctx.place_wall("back", -ctx.hx * 0.22, "wall_wisteria_vine", "vine_salon_01", {"variant": "default"})
	var sconce_uid: String = ctx.place_wall("back", -ctx.hx * 0.42, "wall_sconce_double_candle", "sconce_salon_01", {
		"variant": "rose_copper",
		"state": {"powered": false, "dim_level": 1.15}
	})

	ctx.add_seat_link_pair("lnk_salon_piano", bench_uid, piano_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_salon_sconce", bench_uid, sconce_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_salon_lamp", arm_uid, lamp_uid, "turn_on", "turn_off")
	if not stool_uid.is_empty():
		ctx.add_seat_link_pair("lnk_salon_tea", stool_uid, teapot_uid, "activate_heat", "deactivate_heat")
	else:
		ctx.add_seat_link_pair("lnk_salon_tea", arm_uid, teapot_uid, "activate_heat", "deactivate_heat")


static func _build_ugc_blush_residence(ctx: PlanCtx, room_spec: Dictionary, _building: Dictionary) -> void:
	room_spec["theme"] = "blush_walnut"
	room_spec["wall_zones"] = {
		"back_left": "oak_warm",
		"back_right": "lavender_conservatory",
		"right": "lavender_conservatory"
	}
	room_spec["floor_zones"] = []


	# 左侧温馨起居与梳妆区
	ctx.place_floor("in_rug_sage_large", "rug_res_01", -ctx.hx * 0.50, ctx.hz * 0.14, 0.0, {"variant": "coral_warm"})
	ctx.place_floor("in_vanity_mirror_desk", "vanity_res_01", -ctx.hx * 0.64, -ctx.hz + 0.72, 0.0, {
		"variant": "lavender_blush",
		"clearance": 0.16
	})
	ctx.place_floor("in_wardrobe_armoire", "wardrobe_res_01", -ctx.hx * 0.24, -ctx.hz + 0.80, 0.0, {
		"variant": "cream_french",
		"clearance": 0.16
	})
	var arm_uid: String = ctx.place_floor("in_armchair_coral", "armchair_res_01", -ctx.hx * 0.58, ctx.hz * 0.22, 24.0, {
		"variant": String(ctx.pick(["default", "lavender"], "default")),
		"clearance": 0.20,
		"required": true
	})
	var lamp_uid: String = ctx.place_floor("in_floor_lamp", "floor_lamp_01", -ctx.hx * 0.85, -ctx.hz * 0.16, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.16,
		"required": true
	})
	var gram_uid: String = ctx.place_floor("in_gramophone", "gramophone_res_01", -ctx.hx * 0.84, ctx.hz * 0.64, 24.0, {
		"state": {"playing": false},
		"clearance": 0.18
	})

	# 右侧卧榻与茶点床尾箱
	ctx.place_floor("in_bed_wide", "bed_res_01", ctx.hx - 2.0, -ctx.hz + 2.16, 0.0, {
		"variant": "lavender",
		"clearance": 0.18
	})
	var ns_uid: String = ctx.place_floor("in_nightstand_wood", "nightstand_res_01", ctx.hx * 0.34, -ctx.hz + 0.78, 0.0, {
		"variant": "cream",
		"clearance": 0.14
	})
	ctx.place_on_host(ns_uid, "tier_0", 0.0, 0.0, "prop_table_lamp", "bedside_lamp_res_01", {
		"variant": "coral_lamp",
		"state": {"powered": true, "dim_level": 1.0}
	})
	var trunk_uid: String = ctx.place_floor("in_wooden_trunk", "trunk_res_01", ctx.hx * 0.62, ctx.hz * 0.22, 0.0, {
		"variant": "default",
		"clearance": 0.18
	})
	var teapot_uid: String = ctx.place_on_host(trunk_uid, "tier_0", -0.40, 0.0, "prop_teapot_cups", "teapot_res_01", {
		"variant": "coral_pot",
		"state": {"active_heat": false}
	})
	ctx.place_on_host(trunk_uid, "tier_0", 0.42, 0.0, "prop_book_stack", "books_res_01", {"variant": "pastel"})
	ctx.place_floor("in_chair_wood", "chair_res_01", ctx.hx * 0.56, ctx.hz * 0.62, -26.0, {"variant": "cream", "clearance": 0.16})
	ctx.place_floor("in_planter_tall", "planter_res_01", ctx.hx * 0.86, ctx.hz * 0.66, -18.0, {"variant": "cream_pot"})

	_place_back_windows(ctx, [-0.46, 0.14], "ugc_indoor_daylight_window", "blush_curtain", 2.1, "win_res")
	ctx.place_wall("left", -ctx.hz * 0.42, "wall_painting_landscape", "painting_res_01", {"variant": "lavender_hills"})
	ctx.place_wall("right", -ctx.hz * 0.40, "wall_wisteria_vine", "vine_res_01", {"variant": "climbing_rose"})

	ctx.add_seat_link_pair("lnk_res_lamp", arm_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_res_gram", arm_uid, gram_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_res_tea", arm_uid, teapot_uid, "activate_heat", "deactivate_heat")


static func _build_ugc_warm_parlor(ctx: PlanCtx, room_spec: Dictionary, _building: Dictionary) -> void:
	room_spec["theme"] = "oak_warm"
	room_spec["wall_zones"] = {
		"back_right": "terracotta_bakery",
		"right": "terracotta_bakery"
	}
	room_spec["floor_zones"] = [
		_make_floor_zone(ctx, 0.18, 1.0, -1.0, -0.10, "terracotta_bakery")
	]
	if ctx.width_m >= 15.6:
		_set_safe_partition(ctx, room_spec, 0.18, -0.30, 0.20)

	# 左侧暖炉客厅区
	var hearth_uid: String = ctx.place_floor("in_hearth_grand", "hearth_parlor_01", -ctx.hx * 0.48, -ctx.hz + 0.96, 0.0, {
		"variant": "default",
		"state": {"active_heat": false, "aroma_level": 1.0},
		"clearance": 0.18
	})
	ctx.place_floor("in_rug_parlor_large", "rug_parlor_ugc_01", -ctx.hx * 0.48, ctx.hz * 0.14, 0.0, {"variant": "default"})
	ctx.place_floor("in_sofa_plush", "sofa_parlor_01", -ctx.hx + 1.06, ctx.hz * 0.16, 90.0, {
		"variant": String(ctx.pick(["coral", "cream", "ochre"], "coral")),
		"clearance": 0.18
	})
	ctx.place_floor("in_coffee_table_set", "coffee_parlor_01", -ctx.hx * 0.48, ctx.hz * 0.16, 0.0, {"clearance": 0.22})
	var arm_uid: String = ctx.place_floor("in_armchair_coral", "armchair_parlor_01", -ctx.hx * 0.18, -ctx.hz * 0.08, -22.0, {
		"variant": "default",
		"clearance": 0.20,
		"required": true
	})
	var lamp_uid: String = ctx.place_floor("in_floor_lamp", "floor_lamp_01", -ctx.hx * 0.84, -ctx.hz * 0.62, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.16,
		"required": true
	})
	var gram_uid: String = ctx.place_floor("in_gramophone", "gramophone_parlor_01", -ctx.hx * 0.12, -ctx.hz + 0.80, -14.0, {
		"state": {"playing": false},
		"clearance": 0.18
	})

	# 右侧餐茶备餐角
	ctx.place_floor("in_hutch_china_cabinet", "hutch_parlor_01", ctx.hx * 0.72, -ctx.hz + 0.78, 0.0, {"variant": "walnut_classic", "clearance": 0.16})
	var shelf_uid: String = ctx.place_floor("ugc_bookshelf_curio", "shelf_parlor_01", ctx.hx * 0.36, -ctx.hz + 0.68, 0.0, {
		"variant": "oak_warm",
		"ugc_params": {"width_m": 1.85, "height_m": 3.85, "depth_m": 0.72, "tiers": 4},
		"clearance": 0.16
	})
	ctx.place_on_host(shelf_uid, "tier_1", 0.0, 0.04, "prop_book_stack", "books_parlor_01", {"variant": "default"})
	ctx.place_on_host(shelf_uid, "tier_2", 0.0, 0.04, "prop_potted_herb", "herb_parlor_01", {"variant": "cream_pot"})

	var dining: Dictionary = _place_dining_group(ctx, ctx.hx * 0.54, ctx.hz * 0.36, minf(2.6, ctx.width_m * 0.15), "default", "walnut", "parlor", false)
	var tbl_uid: String = String(dining["table"])
	var teapot_uid: String = ctx.place_on_host(tbl_uid, "tier_0", -0.48, 0.0, "prop_teapot_cups", "teapot_parlor_01", {
		"variant": "coral_pot",
		"state": {"active_heat": false}
	})
	ctx.place_on_host(tbl_uid, "tier_0", 0.52, 0.02, "prop_bread_basket", "bread_parlor_01", {"variant": "default"})
	ctx.place_floor("in_planter_tall", "planter_parlor_01", ctx.hx * 0.85, ctx.hz * 0.68, -20.0, {"variant": "default"})

	_place_back_windows(ctx, [-0.78, 0.08], "ugc_indoor_daylight_window", "default", 2.1, "win_parlor")
	ctx.place_wall("left", -ctx.hz * 0.42, "wall_coat_rack", "coat_rack_parlor_01", {"variant": "default"})
	ctx.place_wall("right", -ctx.hz * 0.38, "wall_painting_landscape", "painting_parlor_01", {"variant": "sunset"})
	ctx.place_wall("back", -ctx.hx * 0.16, "wall_clock_pendulum", "clock_parlor_01", {"variant": "oak_light"})

	ctx.add_seat_link_pair("lnk_parlor_lamp", arm_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_parlor_hearth", arm_uid, hearth_uid, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_parlor_gram", arm_uid, gram_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_parlor_tea", arm_uid, teapot_uid, "activate_heat", "deactivate_heat")
