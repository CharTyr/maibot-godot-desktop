extends RefCounted
class_name IsleCustomWoodcraft
## DIY Workbench Custom 3D Woodcraft Studio Authority (Plan A).
## Curates 22 cozy lifestyle & architectural parametric 3D blueprints (strictly filtering out
## tactical/CS/desert test props), drives lossless SUMMERHOUSE dimension subdivision, primary/accent
## palette swapping, clutter seed reshuffling, custom naming + creator attribution, dynamic material
## cost calculation, and content-addressed IsleUgcRegistry payload assembly.

const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const UgcBuilder = preload("res://scripts/ugc_procedural_asset_builder.gd")

const EXCLUDED_TEMPLATE_IDS: Array[String] = [
	"ugc_tactical_crate_stack",
	"ugc_bombsite_pad_marker",
	"ugc_sandbag_barricade",
	"ugc_smoke_canister",
	"ugc_tactical_beacon",
	"ugc_shipping_container",
	"ugc_compound_wall_segment",
	"ugc_desert_palm_tree",
	"ugc_desert_barrel_cluster",
	"ugc_diy_workbench",
]

const PRIMARY_SWATCHES: Array[Dictionary] = [
	{"ramp": "wood_oak", "label": "橡木", "hex": "#C8965E", "mat": "wood_normal"},
	{"ramp": "wood_dark", "label": "胡桃", "hex": "#6C4633", "mat": "wood_hard"},
	{"ramp": "wood_cedar", "label": "雪松", "hex": "#A96844", "mat": "wood_soft"},
	{"ramp": "wood_drift", "label": "浮木", "hex": "#A89D8E", "mat": "wood_soft"},
	{"ramp": "wall_cream", "label": "奶白", "hex": "#EFE7D6", "mat": "clay"},
	{"ramp": "stone_warm", "label": "暖石", "hex": "#C7B69C", "mat": "stone"},
	{"ramp": "terracotta_pot", "label": "赤陶", "hex": "#C66C49", "mat": "clay"},
	{"ramp": "iron_dark", "label": "铸铁", "hex": "#464D58", "mat": "iron_nugget"},
]

const ACCENT_SWATCHES: Array[Dictionary] = [
	{"ramp": "fabric_teal", "label": "青瓷", "hex": "#4D9A8E"},
	{"ramp": "fabric_coral", "label": "珊瑚", "hex": "#DE6C5A"},
	{"ramp": "fabric_cream", "label": "亚麻", "hex": "#ECE3CE"},
	{"ramp": "fabric_ochre", "label": "赭黄", "hex": "#D89C4A"},
	{"ramp": "fabric_navy", "label": "藏青", "hex": "#3C5378"},
	{"ramp": "roof_lavender", "label": "薰衣", "hex": "#9E86BC"},
	{"ramp": "wall_sage", "label": "鼠尾草", "hex": "#9DB69B"},
	{"ramp": "roof_berry_red", "label": "莓红", "hex": "#B84D4E"},
]

# Ordered 22 cozy lifestyle & interior/garden architectural templates.
const CURATED_SPECS: Array[Dictionary] = [
	{
		"id": "ugc_cushioned_bench",
		"name": "软垫美人榻",
		"icon": "sofa",
		"primary_default": "wood_oak",
		"accent_default": "fabric_teal",
		"primary_param_keys": ["wood_ramp"],
		"accent_param_keys": ["cushion_ramp"],
		"primary_src_ramps": ["wood_oak", "wood_dark"],
		"accent_src_ramps": ["fabric_teal"],
		"base_mat": "wood_normal",
		"aux_mat": "weed_clump",
		"table_host": false,
		"extra_tags": ["seat"],
	},
	{
		"id": "ugc_bentwood_bistro_settee",
		"name": "弯木藤编椅",
		"icon": "chair",
		"primary_default": "wood_dark",
		"accent_default": "fabric_coral",
		"primary_param_keys": [],
		"accent_param_keys": [],
		"primary_src_ramps": ["wood_dark", "wood_oak"],
		"accent_src_ramps": ["wood_cedar", "fabric_coral"],
		"base_mat": "wood_soft",
		"aux_mat": "wood_normal",
		"table_host": false,
		"extra_tags": ["seat"],
	},
	{
		"id": "ugc_long_feast_table",
		"name": "桌旗长餐桌",
		"icon": "cup",
		"primary_default": "wood_oak",
		"accent_default": "fabric_cream",
		"primary_param_keys": ["wood_ramp"],
		"accent_param_keys": ["cloth_ramp"],
		"primary_src_ramps": ["wood_oak", "wood_dark"],
		"accent_src_ramps": ["fabric_cream", "fabric_coral"],
		"base_mat": "wood_normal",
		"aux_mat": "wood_hard",
		"table_host": true,
		"extra_tags": ["table"],
	},
	{
		"id": "ugc_tea_low_chabudai",
		"name": "和风圆茶席",
		"icon": "tea",
		"primary_default": "wood_dark",
		"accent_default": "wall_sage",
		"primary_param_keys": [],
		"accent_param_keys": [],
		"primary_src_ramps": ["wood_dark"],
		"accent_src_ramps": ["roof_moss_green", "roof_honey_thatch"],
		"base_mat": "wood_hard",
		"aux_mat": "weed_clump",
		"table_host": true,
		"extra_tags": ["table", "seat"],
	},
	{
		"id": "ugc_bookshelf_curio",
		"name": "藏书博古架",
		"icon": "book",
		"primary_default": "wood_dark",
		"accent_default": "wood_cedar",
		"primary_param_keys": ["wood_ramp"],
		"accent_param_keys": ["back_ramp"],
		"primary_src_ramps": ["wood_dark"],
		"accent_src_ramps": ["wood_cedar"],
		"base_mat": "wood_hard",
		"aux_mat": "wood_normal",
		"table_host": false,
		"extra_tags": ["storage_decor"],
	},
	{
		"id": "ugc_arched_curio_alcove",
		"name": "圆拱壁龛柜",
		"icon": "book",
		"primary_default": "wood_dark",
		"accent_default": "fabric_teal",
		"primary_param_keys": [],
		"accent_param_keys": [],
		"primary_src_ramps": ["wood_dark", "wood_oak"],
		"accent_src_ramps": ["wood_cedar", "wall_sage"],
		"base_mat": "wood_hard",
		"aux_mat": "clay",
		"table_host": false,
		"extra_tags": ["storage_decor"],
	},
	{
		"id": "ugc_apothecary_gable_hutch",
		"name": "斜檐草药柜",
		"icon": "leaf",
		"primary_default": "wood_cedar",
		"accent_default": "wall_sage",
		"primary_param_keys": [],
		"accent_param_keys": [],
		"primary_src_ramps": ["wood_cedar", "wood_dark"],
		"accent_src_ramps": ["roof_moss_green", "wood_oak"],
		"base_mat": "wood_normal",
		"aux_mat": "iron_nugget",
		"table_host": false,
		"extra_tags": ["storage_decor"],
	},
	{
		"id": "ugc_vinyl_record_stand",
		"name": "黑胶收藏架",
		"icon": "music",
		"primary_default": "wood_oak",
		"accent_default": "fabric_coral",
		"primary_param_keys": [],
		"accent_param_keys": [],
		"primary_src_ramps": ["wood_oak", "wood_dark"],
		"accent_src_ramps": ["wood_cedar", "iron_dark"],
		"base_mat": "wood_normal",
		"aux_mat": "iron_nugget",
		"table_host": false,
		"extra_tags": ["storage_decor"],
	},
	{
		"id": "ugc_ceramic_tea_service",
		"name": "青瓷茶席盘",
		"icon": "tea",
		"primary_default": "wood_dark",
		"accent_default": "wall_sage",
		"primary_param_keys": [],
		"accent_param_keys": [],
		"primary_src_ramps": ["wood_dark", "wood_oak"],
		"accent_src_ramps": ["wall_sage", "terracotta_pot", "wall_cream"],
		"base_mat": "clay",
		"aux_mat": "wood_soft",
		"table_host": false,
		"extra_tags": [],
	},
	{
		"id": "ugc_market_stall",
		"name": "条纹市集摊",
		"icon": "shop",
		"primary_default": "wood_oak",
		"accent_default": "fabric_coral",
		"primary_param_keys": ["wood_ramp"],
		"accent_param_keys": ["stripe_a"],
		"primary_src_ramps": ["wood_oak", "wood_dark"],
		"accent_src_ramps": ["fabric_coral"],
		"base_mat": "wood_normal",
		"aux_mat": "wood_soft",
		"table_host": true,
		"extra_tags": ["table"],
	},
	{
		"id": "ugc_planter_trellis",
		"name": "花境攀藤架",
		"icon": "flower",
		"primary_default": "terracotta_pot",
		"accent_default": "fabric_coral",
		"primary_param_keys": ["pot_ramp"],
		"accent_param_keys": ["flower_ramp"],
		"primary_src_ramps": ["terracotta_pot", "wood_dark"],
		"accent_src_ramps": ["foliage_flower"],
		"base_mat": "wood_soft",
		"aux_mat": "clay",
		"table_host": false,
		"extra_tags": ["plant"],
	},
	{
		"id": "ugc_pergola_walk",
		"name": "紫藤木花廊",
		"icon": "flower",
		"primary_default": "wood_oak",
		"accent_default": "roof_lavender",
		"primary_param_keys": [],
		"accent_param_keys": ["flower_ramp"],
		"primary_src_ramps": ["wood_oak", "wood_dark"],
		"accent_src_ramps": ["roof_lavender"],
		"base_mat": "wood_hard",
		"aux_mat": "weed_clump",
		"table_host": false,
		"extra_tags": ["plant"],
	},
	{
		"id": "ugc_garden_birdbath",
		"name": "飞鸟石水钵",
		"icon": "water",
		"primary_default": "stone_warm",
		"accent_default": "wall_sage",
		"primary_param_keys": [],
		"accent_param_keys": [],
		"primary_src_ramps": ["stone_warm", "stone_field"],
		"accent_src_ramps": ["foliage_meadow", "wall_sky"],
		"base_mat": "stone",
		"aux_mat": "clay",
		"table_host": false,
		"extra_tags": ["plant"],
	},
	{
		"id": "ugc_clock_kiosk_pillar",
		"name": "街头四面钟",
		"icon": "clock",
		"primary_default": "iron_dark",
		"accent_default": "fabric_teal",
		"primary_param_keys": [],
		"accent_param_keys": [],
		"primary_src_ramps": ["iron_dark", "stone_warm"],
		"accent_src_ramps": ["fabric_teal"],
		"base_mat": "iron_nugget",
		"aux_mat": "stone",
		"table_host": false,
		"extra_tags": ["light"],
	},
	{
		"id": "ugc_arch_double_doors",
		"name": "砂岩拱木门",
		"icon": "bridge",
		"primary_default": "stone_warm",
		"accent_default": "fabric_ochre",
		"primary_param_keys": ["stone_ramp"],
		"accent_param_keys": ["wood_ramp", "wall_ramp"],
		"primary_src_ramps": ["stone_warm"],
		"accent_src_ramps": ["wood_cedar", "wall_butter"],
		"base_mat": "stone",
		"aux_mat": "wood_hard",
		"table_host": false,
		"extra_tags": [],
	},
	{
		"id": "ugc_partition_shaker_wall",
		"name": "护墙高隔断",
		"icon": "hardhat",
		"primary_default": "wood_oak",
		"accent_default": "fabric_cream",
		"primary_param_keys": ["dado_ramp", "trim_ramp"],
		"accent_param_keys": ["wall_ramp"],
		"primary_src_ramps": ["wood_oak", "wood_dark"],
		"accent_src_ramps": ["wall_cream"],
		"base_mat": "wood_normal",
		"aux_mat": "clay",
		"table_host": false,
		"extra_tags": [],
		"hide_params": ["partition_mode", "depth_m"],
	},
	{
		"id": "ugc_partition_arch_doorway",
		"name": "圆拱门隔断",
		"icon": "hardhat",
		"primary_default": "wood_oak",
		"accent_default": "fabric_cream",
		"primary_param_keys": ["dado_ramp", "trim_ramp"],
		"accent_param_keys": ["wall_ramp"],
		"primary_src_ramps": ["wood_oak", "wood_dark"],
		"accent_src_ramps": ["wall_cream"],
		"base_mat": "wood_normal",
		"aux_mat": "clay",
		"table_host": false,
		"extra_tags": [],
		"hide_params": ["partition_mode", "depth_m"],
	},
	{
		"id": "ugc_partition_glass_lattice",
		"name": "花窗格隔断",
		"icon": "hardhat",
		"primary_default": "wood_dark",
		"accent_default": "wall_sage",
		"primary_param_keys": ["trim_ramp"],
		"accent_param_keys": ["dado_ramp"],
		"primary_src_ramps": ["wood_dark"],
		"accent_src_ramps": ["wood_oak"],
		"base_mat": "wood_hard",
		"aux_mat": "wood_soft",
		"table_host": false,
		"extra_tags": [],
		"hide_params": ["partition_mode", "depth_m"],
	},
	{
		"id": "ugc_partition_half_counter",
		"name": "吧台矮隔墙",
		"icon": "coffee_cup",
		"primary_default": "wood_oak",
		"accent_default": "fabric_cream",
		"primary_param_keys": ["dado_ramp", "trim_ramp"],
		"accent_param_keys": ["counter_ramp"],
		"primary_src_ramps": ["wood_oak", "wood_dark"],
		"accent_src_ramps": ["stone_warm"],
		"base_mat": "wood_normal",
		"aux_mat": "stone",
		"table_host": true,
		"extra_tags": ["table"],
		"hide_params": ["partition_mode"],
	},
	{
		"id": "ugc_indoor_daylight_window",
		"name": "四格采光窗",
		"icon": "sun",
		"primary_default": "wood_dark",
		"accent_default": "fabric_cream",
		"primary_param_keys": ["frame_ramp", "sill_ramp"],
		"accent_param_keys": ["curtain_ramp"],
		"primary_src_ramps": ["wood_dark", "wood_oak"],
		"accent_src_ramps": ["fabric_cream"],
		"base_mat": "wood_soft",
		"aux_mat": "wood_normal",
		"table_host": false,
		"extra_tags": [],
	},
	{
		"id": "ugc_shopfront_bay",
		"name": "分格花橱窗",
		"icon": "shop",
		"primary_default": "wood_dark",
		"accent_default": "fabric_teal",
		"primary_param_keys": ["frame_ramp"],
		"accent_param_keys": ["awning_ramp"],
		"primary_src_ramps": ["wood_dark"],
		"accent_src_ramps": ["fabric_teal"],
		"base_mat": "wood_hard",
		"aux_mat": "clay",
		"table_host": false,
		"extra_tags": ["light"],
	},
	{
		"id": "ugc_balcony_railing",
		"name": "花箱木阳台",
		"icon": "fence_yard",
		"primary_default": "wood_oak",
		"accent_default": "roof_lavender",
		"primary_param_keys": ["wood_ramp", "post_ramp"],
		"accent_param_keys": [],
		"primary_src_ramps": ["wood_oak", "wood_dark"],
		"accent_src_ramps": ["roof_lavender", "foliage_flower"],
		"base_mat": "wood_normal",
		"aux_mat": "weed_clump",
		"table_host": false,
		"extra_tags": ["plant"],
	},
]

static var _builtin_bp_cache: Dictionary = {}


static func _home_pkg():
	return load("res://scripts/valley_home_package.gd")


static func _ensure_builtin_cache() -> void:
	if not _builtin_bp_cache.is_empty():
		return
	var path := "res://assets/ugc_blueprints/builtin_ugc_blueprints.json"
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return
	var arr: Variant = (parsed as Dictionary).get("blueprints", [])
	if arr is Array:
		for v in (arr as Array):
			if v is Dictionary:
				var d := v as Dictionary
				var bid := String(d.get("id", ""))
				if not bid.is_empty():
					_builtin_bp_cache[bid] = d.duplicate(true)


static func get_curated_templates() -> Array[Dictionary]:
	_ensure_builtin_cache()
	var out: Array[Dictionary] = []
	for spec in CURATED_SPECS:
		var tid := String(spec.get("id", ""))
		if tid in EXCLUDED_TEMPLATE_IDS:
			continue
		var bp := get_base_template_blueprint(tid)
		if bp.is_empty():
			continue
		var item := spec.duplicate(true)
		item["mount"] = String(bp.get("mount", "ground"))
		item["place"] = place_for_mount(String(item["mount"]))
		item["default_seed"] = int(bp.get("default_seed", 101))
		out.append(item)
	return out


static func get_template_spec(template_id: String) -> Dictionary:
	for spec in CURATED_SPECS:
		if String(spec.get("id", "")) == template_id:
			return spec.duplicate(true)
	return {}


static func place_for_mount(mount_mode: String) -> String:
	match mount_mode.strip_edges().to_lower():
		"wall": return "wall"
		"surface": return "surface"
		_: return "floor"


static func place_label_zh(place_mode: String) -> String:
	match place_mode.strip_edges().to_lower():
		"wall": return "壁挂"
		"surface": return "桌面"
		_: return "地面"


static func get_primary_swatch_label(ramp_id: String) -> String:
	for sw in PRIMARY_SWATCHES:
		if String(sw["ramp"]) == ramp_id:
			return String(sw["label"])
	return "原木"


static func get_accent_swatch_label(ramp_id: String) -> String:
	for sw in ACCENT_SWATCHES:
		if String(sw["ramp"]) == ramp_id:
			return String(sw["label"])
	return "暖色"


static func sanitize_custom_name(raw_name: String, fallback_name: String) -> String:
	var s := raw_name.strip_edges()
	var out := ""
	for i in range(s.length()):
		var ch := s.substr(i, 1)
		var code := s.unicode_at(i)
		if code < 32 or ch in ["\n", "\r", "\t"]:
			continue
		out += ch
		if out.length() >= 16:
			break
	out = out.strip_edges()
	return out if not out.is_empty() else fallback_name.substr(0, 16)


static func get_base_template_blueprint(template_id: String) -> Dictionary:
	_ensure_builtin_cache()
	# Upgrade the 4 fixed-primitive lifestyle gems with declarative v2 lossless subdivision & seed_pick!
	var upgraded := _upgraded_parametric_blueprint(template_id)
	if not upgraded.is_empty():
		return upgraded
	if _builtin_bp_cache.has(template_id):
		var bp := (_builtin_bp_cache[template_id] as Dictionary).duplicate(true)
		var spec := get_template_spec(template_id)
		var clean_nm := String(spec.get("name", String(bp.get("label", template_id)).replace("UGC蓝图·", "").replace("UGC·", "")))
		bp["label"] = clean_nm
		bp["name"] = clean_nm
		return bp
	return {}


static func _upgraded_parametric_blueprint(template_id: String) -> Dictionary:
	match template_id:
		"ugc_tea_low_chabudai":
			return {
				"id": "ugc_tea_low_chabudai",
				"label": "和风圆茶席",
				"name": "和风圆茶席",
				"category": "ugc_procedural",
				"archetype": "ugc_primitive_assembly",
				"mount": "ground",
				"is_surface_host": true,
				"default_seed": 103,
				"params": {"width_m": 2.4, "has_teapot": true},
				"param_schema": {
					"width_m": {"type": "float", "label": "宽", "default": 2.4, "min": 1.6, "max": 3.2, "step": 0.4},
					"has_teapot": {"type": "bool", "label": "茶具", "default": true},
				},
				"primitives": [
					{"kind": "chamfer_box", "size": ["$width_m", 0.05, 1.84], "pos": [0.0, 0.025, 0.0], "ramp": "roof_honey_thatch", "bevel": 0.015},
					{"kind": "chamfer_box", "size": ["$width_m + 0.04", 0.045, 0.10], "pos": [0.0, 0.025, 0.90], "ramp": "roof_moss_green", "bevel": 0.01},
					{"kind": "chamfer_box", "size": ["$width_m + 0.04", 0.045, 0.10], "pos": [0.0, 0.025, -0.90], "ramp": "roof_moss_green", "bevel": 0.01},
					{"kind": "limb", "r_bot": 0.56, "r_top": 0.58, "p0": [0.0, 0.46, 0.0], "p1": [0.0, 0.54, 0.0], "ramp": "wood_dark", "sides": 12},
					{"kind": "limb", "r_bot": 0.055, "r_top": 0.065, "p0": [-0.36, 0.04, -0.34], "p1": [-0.33, 0.47, -0.31], "ramp": "wood_dark", "sides": 6},
					{"kind": "limb", "r_bot": 0.055, "r_top": 0.065, "p0": [0.36, 0.04, -0.34], "p1": [0.33, 0.47, -0.31], "ramp": "wood_dark", "sides": 6},
					{"kind": "limb", "r_bot": 0.055, "r_top": 0.065, "p0": [-0.36, 0.04, 0.34], "p1": [-0.33, 0.47, 0.31], "ramp": "wood_dark", "sides": 6},
					{"kind": "limb", "r_bot": 0.055, "r_top": 0.065, "p0": [0.36, 0.04, 0.34], "p1": [0.33, 0.47, 0.31], "ramp": "wood_dark", "sides": 6},
					{
						"kind": "repeat_linear",
						"count": "max(2, round($width_m / 0.85))",
						"span": "$width_m - 0.86",
						"axis": "x",
						"translate_items": true,
						"items": [
							{
								"kind": "chamfer_box",
								"size": [0.46, 0.08, 0.46],
								"pos": [0.0, 0.09, 0.60],
								"bevel": 0.025,
								"ramp": {"seed_pick": ["fabric_coral", "fabric_teal", "fabric_ochre", "roof_lavender"]},
							},
						],
					},
					{"kind": "lathe", "when": "$has_teapot", "pos": [-0.10, 0.54, -0.04], "sides": 8, "profile": [[0.06, 0.0], [0.11, 0.08], [0.07, 0.16], [0.03, 0.19]], "ramp": "iron_dark"},
					{"kind": "lathe", "when": "$has_teapot", "pos": [0.15, 0.54, 0.10], "sides": 8, "profile": [[0.04, 0.0], [0.055, 0.08]], "wall_t": 0.015, "ramp": {"seed_pick": ["wall_sage", "wall_cream", "fabric_coral"]}},
					{"kind": "lathe", "when": "$has_teapot", "pos": [-0.16, 0.54, 0.14], "sides": 8, "profile": [[0.04, 0.0], [0.055, 0.08]], "wall_t": 0.015, "ramp": {"seed_pick": ["wall_cream", "wall_sage", "fabric_ochre"]}},
				],
				"surface_planes": [
					{"id": "tabletop", "y": 0.54, "min_x": -0.45, "max_x": 0.45, "min_z": -0.45, "max_z": 0.45},
				],
				"sockets": [
					{
						"type": "seat",
						"repeat_linear": {"count": "max(2, round($width_m / 0.85))", "span": "$width_m - 0.86", "as": "sx"},
						"offset": ["$sx", 0.14, 0.60],
						"facing_deg": 180.0,
					},
				],
			}
		"ugc_vinyl_record_stand":
			return {
				"id": "ugc_vinyl_record_stand",
				"label": "黑胶收藏架",
				"name": "黑胶收藏架",
				"category": "ugc_procedural",
				"archetype": "ugc_primitive_assembly",
				"mount": "ground",
				"is_surface_host": false,
				"default_seed": 104,
				"params": {"width_m": 1.4, "has_turntable": true},
				"param_schema": {
					"width_m": {"type": "float", "label": "宽", "default": 1.4, "min": 1.0, "max": 2.6, "step": 0.4},
					"has_turntable": {"type": "bool", "label": "唱盘", "default": true},
				},
				"primitives": [
					{"kind": "chamfer_box", "size": ["$width_m", 0.10, 0.56], "pos": [0.0, 0.16, 0.0], "ramp": "wood_dark"},
					{"kind": "chamfer_box", "size": ["$width_m", 0.08, 0.56], "pos": [0.0, 0.58, 0.0], "ramp": "wood_oak"},
					{"kind": "chamfer_box", "size": ["$width_m + 0.06", 0.09, 0.60], "pos": [0.0, 0.98, 0.0], "ramp": "wood_oak"},
					{"kind": "chamfer_box", "size": [0.08, 0.86, 0.54], "pos": ["-$width_m * 0.5 + 0.04", 0.56, 0.0], "ramp": "wood_dark"},
					{"kind": "chamfer_box", "size": [0.08, 0.86, 0.54], "pos": ["$width_m * 0.5 - 0.04", 0.56, 0.0], "ramp": "wood_dark"},
					{"kind": "limb", "r_bot": 0.035, "r_top": 0.045, "p0": ["-$width_m * 0.44", 0.0, 0.20], "p1": ["-$width_m * 0.42", 0.14, 0.20], "ramp": "iron_dark", "sides": 6},
					{"kind": "limb", "r_bot": 0.035, "r_top": 0.045, "p0": ["$width_m * 0.44", 0.0, 0.20], "p1": ["$width_m * 0.42", 0.14, 0.20], "ramp": "iron_dark", "sides": 6},
					{"kind": "limb", "r_bot": 0.035, "r_top": 0.045, "p0": ["-$width_m * 0.44", 0.0, -0.20], "p1": ["-$width_m * 0.42", 0.14, -0.20], "ramp": "iron_dark", "sides": 6},
					{"kind": "limb", "r_bot": 0.035, "r_top": 0.045, "p0": ["$width_m * 0.44", 0.0, -0.20], "p1": ["$width_m * 0.42", 0.14, -0.20], "ramp": "iron_dark", "sides": 6},
					{
						"kind": "repeat_linear",
						"count": "max(4, round($width_m / 0.22))",
						"span": "$width_m - 0.32",
						"axis": "x",
						"translate_items": true,
						"items": [
							{
								"kind": "chamfer_box",
								"size": [0.065, 0.32, 0.36],
								"pos": [0.0, 0.37, 0.02],
								"bevel": 0.008,
								"ramp": {"seed_pick": ["fabric_coral", "fabric_teal", "fabric_ochre", "roof_lavender", "fabric_navy", "fabric_cream"]},
							},
							{
								"kind": "chamfer_box",
								"size": [0.065, 0.30, 0.36],
								"pos": [0.0, 0.77, 0.02],
								"bevel": 0.008,
								"ramp": {"seed_pick": ["fabric_teal", "roof_berry_red", "wall_butter", "fabric_navy", "roof_lavender"]},
							},
						],
					},
					{"kind": "chamfer_box", "when": "$has_turntable", "size": [0.46, 0.08, 0.38], "pos": [-0.14, 1.06, 0.02], "ramp": "wood_cedar"},
					{"kind": "limb", "when": "$has_turntable", "r_bot": 0.15, "r_top": 0.15, "p0": [-0.16, 1.10, 0.02], "p1": [-0.16, 1.13, 0.02], "ramp": "iron_dark", "sides": 12},
					{"kind": "limb", "when": "$has_turntable", "r_bot": 0.045, "r_top": 0.045, "p0": [-0.16, 1.13, 0.02], "p1": [-0.16, 1.145, 0.02], "ramp": "brass_gold", "sides": 8},
				],
			}
		"ugc_garden_birdbath":
			return {
				"id": "ugc_garden_birdbath",
				"label": "飞鸟石水钵",
				"name": "飞鸟石水钵",
				"category": "ugc_procedural",
				"archetype": "ugc_primitive_assembly",
				"mount": "ground",
				"default_seed": 102,
				"params": {"height_m": 1.35, "has_bird": true},
				"param_schema": {
					"height_m": {"type": "float", "label": "高", "default": 1.35, "min": 1.05, "max": 1.85, "step": 0.2},
					"has_bird": {"type": "bool", "label": "飞鸟", "default": true},
				},
				"primitives": [
					{"kind": "limb", "r_bot": 0.52, "r_top": 0.42, "p0": [0.0, 0.0, 0.0], "p1": [0.0, 0.20, 0.0], "ramp": "stone_field", "sides": 10},
					{"kind": "limb", "r_bot": 0.20, "r_top": 0.15, "p0": [0.0, 0.18, 0.0], "p1": [0.0, "$height_m - 0.24", 0.0], "ramp": "stone_warm", "sides": 8},
					{"kind": "limb", "r_bot": 0.24, "r_top": 0.68, "p0": [0.0, "$height_m - 0.28", 0.0], "p1": [0.0, "$height_m - 0.04", 0.0], "ramp": "stone_warm", "sides": 12},
					{"kind": "limb", "r_bot": 0.70, "r_top": 0.70, "p0": [0.0, "$height_m - 0.08", 0.0], "p1": [0.0, "$height_m + 0.02", 0.0], "ramp": "stone_field", "sides": 12},
					{"kind": "limb", "r_bot": 0.56, "r_top": 0.56, "p0": [0.0, "$height_m - 0.04", 0.0], "p1": [0.0, "$height_m + 0.01", 0.0], "ramp": "sky_water", "slot": "glass", "step_col": 1, "sides": 12},
					{"kind": "puff", "when": "$has_bird", "radii": [0.13, 0.10, 0.09], "pos": [-0.48, "$height_m + 0.09", 0.20], "slot": "palette", "ramp": {"seed_pick": ["wall_sky", "fabric_ochre", "fabric_coral"]}},
					{"kind": "puff", "radii": [0.22, 0.16, 0.20], "pos": [0.38, 0.16, 0.26], "slot": "foliage", "ramp": {"seed_pick": ["foliage_meadow", "foliage_flower", "roof_lavender"]}},
				],
			}
		"ugc_clock_kiosk_pillar":
			return {
				"id": "ugc_clock_kiosk_pillar",
				"label": "街头四面钟",
				"name": "街头四面钟",
				"category": "ugc_procedural",
				"archetype": "ugc_primitive_assembly",
				"mount": "ground",
				"default_seed": 101,
				"params": {"height_m": 3.4, "has_lantern": true},
				"param_schema": {
					"height_m": {"type": "float", "label": "高", "default": 3.4, "min": 2.6, "max": 4.2, "step": 0.4},
					"has_lantern": {"type": "bool", "label": "夜灯", "default": true},
				},
				"primitives": [
					{"kind": "chamfer_box", "size": [0.88, 0.36, 0.88], "pos": [0.0, 0.18, 0.0], "ramp": "stone_warm", "bevel": 0.035},
					{"kind": "chamfer_box", "size": [0.64, 0.56, 0.64], "pos": [0.0, 0.62, 0.0], "ramp": "iron_dark", "bevel": 0.03},
					{"kind": "limb", "r_bot": 0.15, "r_top": 0.12, "p0": [0.0, 0.88, 0.0], "p1": [0.0, "$height_m - 0.96", 0.0], "ramp": "iron_dark", "sides": 8},
					{"kind": "limb", "r_bot": 0.19, "r_top": 0.19, "p0": [0.0, "$height_m - 1.50", 0.0], "p1": [0.0, "$height_m - 1.40", 0.0], "ramp": "brass_gold", "sides": 8},
					{"kind": "chamfer_box", "size": [0.78, 0.78, 0.78], "pos": [0.0, "$height_m - 0.58", 0.0], "ramp": "iron_dark", "bevel": 0.03},
					{"kind": "chamfer_box", "size": [0.58, 0.58, 0.82], "pos": [0.0, "$height_m - 0.58", 0.0], "ramp": "window_night", "slot": "glass", "step_col": 0},
					{"kind": "chamfer_box", "size": [0.82, 0.58, 0.58], "pos": [0.0, "$height_m - 0.58", 0.0], "ramp": "window_night", "slot": "glass", "step_col": 0},
					{"kind": "chamfer_box", "size": [0.18, 0.06, 0.86], "pos": [0.08, "$height_m - 0.58", 0.0], "ramp": "brass_gold"},
					{"kind": "limb", "r_bot": 0.60, "r_top": 0.10, "p0": [0.0, "$height_m - 0.19", 0.0], "p1": [0.0, "$height_m + 0.24", 0.0], "ramp": "fabric_teal", "sides": 8},
					{"kind": "limb", "r_bot": 0.065, "r_top": 0.02, "p0": [0.0, "$height_m + 0.22", 0.0], "p1": [0.0, "$height_m + 0.52", 0.0], "ramp": "brass_gold", "sides": 6},
					{"kind": "puff", "radii": [0.20, 0.14, 0.18], "pos": [0.34, 0.40, 0.34], "slot": "foliage", "ramp": {"seed_pick": ["foliage_flower", "roof_lavender", "foliage_meadow"]}},
				],
				"lights": [
					{"when": "$has_lantern", "mode": "night", "color": "#FFD59A", "energy": 1.1, "range": 5.0, "offset": [0.0, "$height_m - 0.58", 0.35]},
				],
			}
	return {}


static func extract_studio_param_specs(template_id: String) -> Array[Dictionary]:
	var bp := get_base_template_blueprint(template_id)
	if bp.is_empty():
		return []
	var spec_meta := get_template_spec(template_id)
	var hide_arr: Array = spec_meta.get("hide_params", []) as Array
	var raw_specs: Array[Dictionary] = UgcBuilder.extract_editable_param_specs(bp)
	var out: Array[Dictionary] = []
	for sp in raw_specs:
		var pname := String(sp.get("name", ""))
		if hide_arr.has(pname):
			continue
		var sd := sp.duplicate(true)
		if pname == "has_turntable":
			sd["label"] = "唱盘"
		elif pname == "has_bird":
			sd["label"] = "飞鸟"
		elif pname == "has_flowerbox":
			sd["label"] = "花箱"
		out.append(sd)
		if out.size() >= 4:
			break
	return out


static func format_studio_param_text(spec: Dictionary, val: Variant) -> String:
	var lbl := String(spec.get("label", "参数"))
	var ptype := String(spec.get("type", "float"))
	if ptype == "bool":
		var b := bool(val) if (val is bool) else (str(val).to_lower() == "true" or str(val) == "1")
		return "%s·%s" % [lbl, "有" if b else "无"]
	if ptype == "enum":
		var zh_map := {
			"florist": "花艺", "bakery": "烘焙", "pottery": "陶艺", "mixed": "杂货",
			"celadon": "青瓷", "terracotta": "红陶", "porcelain": "白瓷",
			"herbs": "草药", "potions": "药瓶", "scrolls": "卷轴",
			"classic": "古典", "modern": "现代", "rustic": "田园",
		}
		var sv := str(val)
		return "%s·%s" % [lbl, String(zh_map.get(sv, sv))]
	if ptype == "int":
		return "%s %d" % [lbl, int(round(float(val)))]
	var fv := float(val) if (val is float or val is int) else float(spec.get("default", 1.0))
	if String(spec.get("name", "")) == "door_angle_deg":
		return "%s %d" % [lbl, int(round(fv))]
	return "%s %sm" % [lbl, String.num(fv, 2).trim_suffix("0").trim_suffix(".")]


static func build_configured_blueprint(
	template_id: String,
	param_overrides: Dictionary,
	primary_ramp: String,
	accent_ramp: String,
	ugc_seed: int
) -> Dictionary:
	## Returns {"bp": Dictionary, "remap": Dictionary} ready for live 3D preview OR permanent crafting!
	var bp := get_base_template_blueprint(template_id)
	if bp.is_empty():
		return {"bp": {}, "remap": {}}
	var spec := get_template_spec(template_id)
	var p_clean := primary_ramp if IsleUgcValidatorScript.UGC_RAMP_WHITELIST.has(primary_ramp) else String(spec.get("primary_default", "wood_oak"))
	var a_clean := accent_ramp if IsleUgcValidatorScript.UGC_RAMP_WHITELIST.has(accent_ramp) else String(spec.get("accent_default", "fabric_teal"))

	var merged_params: Dictionary = (bp.get("params", {}) as Dictionary).duplicate(true) if (bp.get("params") is Dictionary) else {}
	for k in param_overrides.keys():
		merged_params[String(k)] = param_overrides[k]
	for pk in (spec.get("primary_param_keys", []) as Array):
		merged_params[String(pk)] = p_clean
	for ak in (spec.get("accent_param_keys", []) as Array):
		merged_params[String(ak)] = a_clean
	bp["params"] = merged_params
	bp["default_seed"] = clampi(ugc_seed, 1, 999999)

	var remap: Dictionary = {}
	for ps in (spec.get("primary_src_ramps", []) as Array):
		var src_s := String(ps)
		if src_s != p_clean and remap.size() < 4:
			remap[src_s] = p_clean
	for ac_s in (spec.get("accent_src_ramps", []) as Array):
		var src_a := String(ac_s)
		if src_a != a_clean and not remap.has(src_a) and remap.size() < 4:
			remap[src_a] = a_clean
	bp["variants"] = {"default": remap.duplicate(true)}
	return {"bp": bp, "remap": remap}


static func compute_material_cost(
	template_id: String,
	param_overrides: Dictionary,
	primary_ramp: String,
	catalog: ValleyCatalog = null
) -> Dictionary:
	var spec := get_template_spec(template_id)
	if spec.is_empty():
		return {"wood_normal": 4}
	var cfg := build_configured_blueprint(template_id, param_overrides, primary_ramp, String(spec.get("accent_default", "fabric_teal")), 101)
	var bp: Dictionary = cfg["bp"] as Dictionary
	var vol_units := 2
	if catalog != null and not bp.is_empty():
		var pkg: Dictionary = UgcBuilder.build_ugc_package(catalog, bp, int(bp.get("default_seed", 101)), {})
		var sz_a: Array = (pkg.get("aabb", {}) as Dictionary).get("size", [1.5, 1.2, 0.8]) as Array
		var sx := float(sz_a[0]) if sz_a.size() >= 1 else 1.5
		var sy := float(sz_a[1]) if sz_a.size() >= 2 else 1.2
		var sz := float(sz_a[2]) if sz_a.size() >= 3 else 0.8
		vol_units = clampi(int(round((sx + sy * 0.55 + sz * 0.75) * 1.15)), 2, 8)
	else:
		var p_d: Dictionary = bp.get("params", {}) as Dictionary
		var wm := float(p_d.get("width_m", 1.8))
		vol_units = clampi(int(round(wm * 1.8)), 2, 8)

	var primary_mat := String(spec.get("base_mat", "wood_normal"))
	for sw in PRIMARY_SWATCHES:
		if String(sw["ramp"]) == primary_ramp:
			primary_mat = String(sw.get("mat", primary_mat))
			break
	var aux_mat := String(spec.get("aux_mat", "wood_soft"))
	if aux_mat == primary_mat:
		aux_mat = "clay" if primary_mat != "clay" else "wood_normal"

	var cost: Dictionary = {}
	cost[primary_mat] = clampi(vol_units, 2, 8)
	cost[aux_mat] = clampi(int(ceil(float(vol_units) * 0.45)), 1, 4)
	var p_eff: Dictionary = bp.get("params", {}) as Dictionary
	if bool(p_eff.get("has_lantern", false)) or template_id in ["ugc_clock_kiosk_pillar", "ugc_market_stall", "ugc_shopfront_bay"]:
		cost["iron_nugget"] = int(cost.get("iron_nugget", 0)) + 1
	return cost


static func compute_half_cell_footprint(aabb_dict: Dictionary, place: String) -> Array[int]:
	var sz_a: Array = aabb_dict.get("size", [1.0, 1.0, 1.0]) as Array
	var sx := float(sz_a[0]) if sz_a.size() >= 1 else 1.0
	var sz := float(sz_a[2]) if sz_a.size() >= 3 else 1.0
	var w2 := clampi(int(ceil(maxf(sx - 0.14, 0.45) / 0.5)), 1, 10)
	var d2 := clampi(int(ceil(maxf(sz - 0.14, 0.45) / 0.5)), 1, 10)
	if place == "wall":
		d2 = clampi(d2, 1, 2)
	elif place == "surface":
		w2 = clampi(w2, 1, 4)
		d2 = clampi(d2, 1, 4)
	return [w2, d2]


static func build_crafted_ugc_payload(
	catalog: ValleyCatalog,
	template_id: String,
	param_overrides: Dictionary,
	primary_ramp: String,
	accent_ramp: String,
	ugc_seed: int,
	raw_custom_name: String,
	raw_author_name: String
) -> Dictionary:
	if catalog == null:
		return {"ok": false, "reason": "catalog_missing"}
	var spec := get_template_spec(template_id)
	if spec.is_empty() or template_id in EXCLUDED_TEMPLATE_IDS:
		return {"ok": false, "reason": "invalid_template"}
	var cfg := build_configured_blueprint(template_id, param_overrides, primary_ramp, accent_ramp, ugc_seed)
	var bp: Dictionary = (cfg["bp"] as Dictionary).duplicate(true)
	if bp.is_empty():
		return {"ok": false, "reason": "blueprint_empty"}

	var fallback_nm := String(spec.get("name", "手作家具"))
	var disp_name := sanitize_custom_name(raw_custom_name, fallback_nm)
	var author_name := sanitize_custom_name(raw_author_name, "麦麦")
	var mount_mode := String(bp.get("mount", "ground"))
	var place := place_for_mount(mount_mode)

	# Build runtime mesh package once (< 1.5 ms) to measure exact AABB, seat sockets, surface planes & lights!
	bp.erase("_bp_rev")
	var pkg: Dictionary = UgcBuilder.build_ugc_package(catalog, bp, int(bp["default_seed"]), {})
	var aabb_d: Dictionary = pkg.get("aabb", {}) as Dictionary
	var fp_arr := compute_half_cell_footprint(aabb_d, place)

	var tags_out: Array[String] = []
	for et in (spec.get("extra_tags", []) as Array):
		var ts := String(et)
		if IsleUgcValidatorScript.VALID_TAGS.has(ts) and not tags_out.has(ts):
			tags_out.append(ts)
	var socks: Array = pkg.get("sockets", []) as Array
	for sv in socks:
		if sv is Dictionary and String((sv as Dictionary).get("type", "")) == "seat":
			if not tags_out.has("seat"):
				tags_out.append("seat")
			break
	var is_tbl := bool(spec.get("table_host", false))
	if is_tbl and not tags_out.has("table"):
		tags_out.append("table")
	var built_lights: Array = pkg.get("lights", []) as Array
	if not built_lights.is_empty() and not tags_out.has("light"):
		tags_out.append("light")

	var surface_y := 0.0
	if is_tbl:
		var planes: Array = pkg.get("surface_planes", []) as Array
		for pv in planes:
			if pv is Dictionary:
				var py := float((pv as Dictionary).get("y", (pv as Dictionary).get("top_y", 0.0)))
				if py > surface_y:
					surface_y = py
		if surface_y <= 0.15:
			var sz_y: Array = aabb_d.get("size", [1.0, 0.86, 1.0]) as Array
			surface_y = clampf(float(sz_y[1]) if sz_y.size() >= 2 else 0.86, 0.35, 1.45)

	bp["name"] = disp_name
	bp["label"] = disp_name
	bp["category"] = "ugc_procedural"
	bp["source"] = "ugc_procedural"
	bp["mount"] = mount_mode
	bp["rotatable"] = (place != "wall")
	bp["is_surface_host"] = is_tbl
	bp["place"] = place
	bp["fp"] = fp_arr.duplicate()
	bp["tags"] = tags_out.duplicate()
	bp["author_name"] = author_name
	bp["origin_template"] = template_id

	var hash_input := {
		"template": template_id,
		"name": disp_name,
		"author": author_name,
		"seed": int(bp["default_seed"]),
		"params": bp.get("params", {}),
		"variants": bp.get("variants", {}),
		"place": place,
		"fp": fp_arr,
		"tags": tags_out,
	}
	var id_hash := IsleSaveScript.canonical_checksum(hash_input)
	var slug := IsleUgcValidatorScript.slugify_name(template_id.trim_prefix("ugc_"))
	var item_id := "ugc_%s_%s" % [slug, id_hash.substr(0, 10)]
	bp["id"] = item_id
	var clean_bp: Dictionary = _home_pkg()._sanitize_blueprint_dict(bp, catalog)
	clean_bp["id"] = item_id
	clean_bp["name"] = disp_name
	clean_bp["label"] = disp_name
	clean_bp["place"] = place
	clean_bp["fp"] = fp_arr.duplicate()
	clean_bp["tags"] = tags_out.duplicate()
	clean_bp["is_surface_host"] = is_tbl
	clean_bp["lights"] = built_lights.duplicate(true)
	clean_bp["declarative_lights"] = built_lights.duplicate(true)
	clean_bp["sockets"] = socks.duplicate(true)
	clean_bp["surface_planes"] = (pkg.get("surface_planes", []) as Array).duplicate(true)
	clean_bp["author_name"] = author_name
	clean_bp["origin_template"] = template_id
	if surface_y > 0.15:
		clean_bp["surface_y"] = snappedf(surface_y, 0.01)
	var bp_hash := IsleSaveScript.canonical_checksum(clean_bp)

	var dom_hex := "#C8965E"
	for sw in PRIMARY_SWATCHES:
		if String(sw["ramp"]) == primary_ramp:
			dom_hex = String(sw["hex"])
			break

	var cost := compute_material_cost(template_id, param_overrides, primary_ramp, catalog)
	return {
		"ok": true,
		"item_id": item_id,
		"bp_hash": bp_hash,
		"name": disp_name,
		"author_name": author_name,
		"place": place,
		"fp": fp_arr,
		"tags": tags_out,
		"surface_y": surface_y,
		"color": dom_hex,
		"bp": clean_bp,
		"aabb": aabb_d,
		"cost": cost,
	}


static func can_craft_custom(
	payload: Dictionary,
	pockets: IslePocketsScript,
	ugc_registry: Variant,
	at_workbench: bool,
	station_mode: String
) -> Dictionary:
	if not bool(payload.get("ok", false)):
		return {"ok": false, "reason": "invalid_payload"}
	if not at_workbench or station_mode == "stove":
		return {"ok": false, "reason": "wrong_station"}
	if pockets == null:
		return {"ok": false, "reason": "missing_pockets"}
	var cost: Dictionary = payload.get("cost", {}) as Dictionary
	for mat_id in cost.keys():
		if pockets.count_item(String(mat_id)) < int(cost[mat_id]):
			return {"ok": false, "reason": "missing_materials"}
	if ugc_registry != null:
		var defs_d: Dictionary = ugc_registry.get("defs") as Dictionary
		var iid := String(payload.get("item_id", ""))
		if not defs_d.has(iid) and defs_d.size() >= 256:
			return {"ok": false, "reason": "island_ugc_cap_reached"}
	if not pockets.can_replace_items(cost, [{"id": "furn_wooden_chair", "qty": 1}]):
		return {"ok": false, "reason": "pocket_full"}
	return {"ok": true}
