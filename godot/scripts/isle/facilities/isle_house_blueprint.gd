extends RefCounted
class_name IsleHouseBlueprint
## Authoritative House Renovation Blueprint, Indoor-Outdoor Area Rules, Procedural Exterior
## Customizer & Harmonious Layout Solver, Site/Furniture Conflict Validator, and Quoting Engine.
##
## Shared identically by:
##   - Player Renovation UI (preview == built == reloaded)
##   - Live 3D World Renderer (IsleWorldProps & IsleInteriorSpecs / IsleInteriorStage)
##   - External AI Agent Gateway (propose_renovation / preview_renovation)
##
## All playtest pricing, duration, material, and indoor-outdoor area parameters live in the
## top-level constants below so they can be tuned from one place without logic rewrites.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const ValleyRoomFinishesScript = preload("res://scripts/valley_room_finishes.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleVillagerHousesScript = preload("res://scripts/isle/social/isle_villager_houses.gd")
static func _rsb() -> Script: return load("res://scripts/room_shell_builder.gd") as Script

# =============================================================================
# 1. Tunable Playtest Rules: Outdoor Footprint <-> Indoor Area & Structural Caps
# =============================================================================
const BLUEPRINT_VERSION: int = 2
const TENT_WIDTH_M: float = 10.4
const TENT_DEPTH_M: float = 8.0

const FOOTPRINT_TIERS: Array[Dictionary] = [
	{
		"id": "fp_3x3",
		"label": "小型 3×3",
		"w": 3,
		"h": 3,
		"ext_w_m": 5.15,
		"ext_d_m": 4.0,
		"max_floors": 2,
		"allow_basement": true,
		"max_ground_annexes": 1,
		"max_2f_annexes": 0,
		"allow_wings": ["none"],
		"allow_porch": false,
		"std_main_w": 13.2,
		"std_main_d": 9.8,
		"std_annex_w": 11.4,
		"std_annex_d": 8.8,
		"std_upper_w": 14.0,
		"std_upper_d": 10.0,
		"std_2f_annex_w": 11.0,
		"std_2f_annex_d": 8.6,
		"max_main_w": 15.2,
		"max_main_d": 11.2,
		"max_annex_w": 13.0,
		"max_annex_d": 9.8,
		"max_upper_w": 15.2,
		"max_upper_d": 11.0,
		"ground_area_cap_m2": 420.0,
	},
	{
		"id": "fp_4x3",
		"label": "标准 4×3",
		"w": 4,
		"h": 3,
		"ext_w_m": 6.8,
		"ext_d_m": 4.2,
		"max_floors": 2,
		"allow_basement": true,
		"max_ground_annexes": 3,
		"max_2f_annexes": 1,
		"allow_wings": ["none", "left_l", "right_l"],
		"allow_porch": false,
		"std_main_w": 16.0,
		"std_main_d": 11.6,
		"std_annex_w": 12.8,
		"std_annex_d": 9.6,
		"std_upper_w": 16.0,
		"std_upper_d": 11.0,
		"std_2f_annex_w": 11.8,
		"std_2f_annex_d": 9.0,
		"max_main_w": 17.6,
		"max_main_d": 12.6,
		"max_annex_w": 14.4,
		"max_annex_d": 10.8,
		"max_upper_w": 17.6,
		"max_upper_d": 12.0,
		"ground_area_cap_m2": 640.0,
	},
	{
		"id": "fp_4x4",
		"label": "宽庭 4×4",
		"w": 4,
		"h": 4,
		"ext_w_m": 7.4,
		"ext_d_m": 5.2,
		"max_floors": 2,
		"allow_basement": true,
		"max_ground_annexes": 3,
		"max_2f_annexes": 2,
		"allow_wings": ["none", "left_l", "right_l", "rear_t"],
		"allow_porch": true,
		"std_main_w": 18.4,
		"std_main_d": 13.0,
		"std_annex_w": 14.2,
		"std_annex_d": 10.6,
		"std_upper_w": 18.0,
		"std_upper_d": 12.2,
		"std_2f_annex_w": 12.8,
		"std_2f_annex_d": 9.8,
		"max_main_w": 19.8,
		"max_main_d": 14.0,
		"max_annex_w": 15.8,
		"max_annex_d": 11.8,
		"max_upper_w": 19.4,
		"max_upper_d": 13.2,
		"ground_area_cap_m2": 820.0,
	},
	{
		"id": "fp_5x4",
		"label": "庄园 5×4",
		"w": 5,
		"h": 4,
		"ext_w_m": 8.8,
		"ext_d_m": 5.4,
		"max_floors": 2,
		"allow_basement": true,
		"max_ground_annexes": 3,
		"max_2f_annexes": 2,
		"allow_wings": ["none", "left_l", "right_l", "rear_t"],
		"allow_porch": true,
		"std_main_w": 21.0,
		"std_main_d": 14.6,
		"std_annex_w": 15.6,
		"std_annex_d": 11.6,
		"std_upper_w": 20.0,
		"std_upper_d": 13.4,
		"std_2f_annex_w": 13.8,
		"std_2f_annex_d": 10.4,
		"max_main_w": 22.0,
		"max_main_d": 15.6,
		"max_annex_w": 17.2,
		"max_annex_d": 12.6,
		"max_upper_w": 21.6,
		"max_upper_d": 14.4,
		"ground_area_cap_m2": 1040.0,
	},
]

const ROOM_SLOTS: Array[String] = [
	"main", "back", "left", "right",
	"upstairs", "upstairs_left", "upstairs_right",
	"basement",
]

const ROOM_META := {
	"main": {"label": "主厅", "floor": 1, "min_w": 10.0, "min_d": 8.0, "def_w": 13.0, "def_d": 9.6, "def_theme": "oak_warm"},
	"back": {"label": "后室", "floor": 1, "min_w": 9.0, "min_d": 7.5, "def_w": 12.5, "def_d": 9.5, "def_theme": "butter_moss"},
	"left": {"label": "左室", "floor": 1, "min_w": 9.0, "min_d": 7.5, "def_w": 12.5, "def_d": 9.5, "def_theme": "blush_walnut"},
	"right": {"label": "右室", "floor": 1, "min_w": 9.0, "min_d": 7.5, "def_w": 12.5, "def_d": 9.5, "def_theme": "sage_teal"},
	"upstairs": {"label": "二楼厅", "floor": 2, "min_w": 10.0, "min_d": 8.0, "def_w": 15.5, "def_d": 10.5, "def_theme": "lavender_conservatory"},
	"upstairs_left": {"label": "二楼左室", "floor": 2, "min_w": 9.0, "min_d": 7.5, "def_w": 11.5, "def_d": 9.0, "def_theme": "blush_walnut"},
	"upstairs_right": {"label": "二楼右室", "floor": 2, "min_w": 9.0, "min_d": 7.5, "def_w": 11.5, "def_d": 9.0, "def_theme": "sage_teal"},
	"basement": {"label": "地下室", "floor": -1, "min_w": 10.0, "min_d": 8.0, "def_w": 15.5, "def_d": 10.5, "def_theme": "navy_library"},
}

# =============================================================================
# 2. Tunable Playtest Economics: Quotes, Bulk Procurement, Duration & Storage
# =============================================================================
const COST_TENT_TO_HOUSE_G: int = 12000
const COST_PER_FOOTPRINT_TILE_G: int = 4500
const COST_ADD_FLOOR_G: int = 18000
const COST_ADD_ROOM_G: int = 8000
const COST_PER_5M2_AREA_G: int = 1200
const COST_STRUCTURAL_FEATURE_G: int = 2500
const COST_COSMETIC_BASE_G: int = 1200
const COST_COSMETIC_PER_SLOT_G: int = 400
const COST_COSMETIC_MAX_G: int = 4000
const COST_MIN_STRUCTURAL_G: int = 2000

const DUR_TENT_TO_HOUSE_SEC: int = 1800
const DUR_PER_FOOTPRINT_TILE_SEC: int = 600
const DUR_ADD_FLOOR_SEC: int = 1800
const DUR_ADD_ROOM_SEC: int = 900
const DUR_PER_5M2_AREA_SEC: int = 180
const DUR_STRUCTURAL_FEATURE_SEC: int = 300
const DUR_MIN_STRUCTURAL_SEC: int = 600
const DUR_MAX_STRUCTURAL_SEC: int = 14400

const MATERIAL_PROCUREMENT_PRICES := {
	"wood_soft": 150,
	"wood_normal": 160,
	"wood_hard": 180,
	"stone": 200,
	"clay": 240,
	"iron_nugget": 650,
}
const MATERIAL_UNIT_PRICE_G := MATERIAL_PROCUREMENT_PRICES
const PROCUREMENT_BOAT_MAX_PER_DAY: int = 8

const MATERIAL_ORDER: Array[String] = [
	"wood_normal", "wood_soft", "wood_hard", "stone", "clay", "iron_nugget",
]

const INDEPENDENT_STORAGE_TIERS: Array[Dictionary] = [
	{"tier": 0, "capacity": 80, "cost": 0},
	{"tier": 1, "capacity": 160, "cost": 6000},
	{"tier": 2, "capacity": 240, "cost": 12000},
	{"tier": 3, "capacity": 400, "cost": 22000},
	{"tier": 4, "capacity": 640, "cost": 36000},
	{"tier": 5, "capacity": 1000, "cost": 60000},
	{"tier": 6, "capacity": 1600, "cost": 100000},
	{"tier": 7, "capacity": 2400, "cost": 160000},
	{"tier": 8, "capacity": 3200, "cost": 240000},
	{"tier": 9, "capacity": 4000, "cost": 360000},
	{"tier": 10, "capacity": 5000, "cost": 500000},
]

# =============================================================================
# 3. Exterior Catalog Options & Harmonious Style Families
# =============================================================================
const ROOF_COLOR_TO_RAMP := {
	"terracotta": "roof_terracotta",
	"moss_green": "roof_moss_green",
	"slate_blue": "roof_slate_blue",
	"berry_red": "roof_berry_red",
	"honey_ochre": "roof_honey_thatch",
	"lavender": "roof_lavender",
}

const ROOF_COLOR_LABELS := {
	"terracotta": "红陶",
	"moss_green": "苔绿",
	"slate_blue": "石青",
	"berry_red": "浆红",
	"honey_ochre": "蜜黄",
	"lavender": "梅紫",
}

const ROOF_TYPE_OPTIONS: Array[String] = [
	"gable", "gable_wide", "gambrel", "mansard", "hip_pavilion", "shed", "flat_parapet",
]

const EXTERIOR_THEME_OPTIONS: Array[String] = [
	"timber_cream", "butter_bakery", "sage_clapboard", "blush_townhouse",
	"harbor_navy_inn", "lavender_patisserie", "stone_cottage", "red_brick_guild",
	"slate_wing", "sandstone_kasbah",
]

const DOOR_OPTIONS: Array[Dictionary] = [
	{"id": "oak_classic", "block": "door_oak_entry", "var": "default", "label": "原木门"},
	{"id": "oak_teal", "block": "door_oak_entry", "var": "teal_door", "label": "青绿木门"},
	{"id": "oak_berry", "block": "door_oak_entry", "var": "berry_door", "label": "浆红木门"},
	{"id": "french_oak", "block": "door_double_glass_french", "var": "oak_classic", "label": "法式玻璃门"},
	{"id": "french_sage", "block": "door_double_glass_french", "var": "sage_conservatory", "label": "花房玻璃门"},
	{"id": "french_navy", "block": "door_double_glass_french", "var": "navy_guild", "label": "海蓝玻璃门"},
]

const WINDOW_OPTIONS: Array[Dictionary] = [
	{"id": "shutter_blue", "block": "window_shutters_flowerbox", "var": "blue_shutter", "label": "晴蓝百叶花窗"},
	{"id": "shutter_coral", "block": "window_shutters_flowerbox", "var": "coral_shutter", "label": "暖珊百叶花窗"},
	{"id": "shutter_oak", "block": "window_shutters_flowerbox", "var": "default", "label": "原木百叶花窗"},
	{"id": "bay_terra", "block": "window_bay_oriel", "var": "terracotta_roof", "label": "红陶飘窗"},
	{"id": "bay_moss", "block": "window_bay_oriel", "var": "moss_roof", "label": "苔绿飘窗"},
	{"id": "bay_lav", "block": "window_bay_oriel", "var": "lavender_roof", "label": "紫藤飘窗"},
	{"id": "arched_oak", "block": "window_arched_2f", "var": "oak_light", "label": "浅木拱窗"},
	{"id": "round_slate", "block": "window_round_rose", "var": "slate_ring", "label": "青石圆窗"},
]

const AWNING_OPTIONS: Array[Dictionary] = [
	{"id": "none", "block": "", "var": "", "label": "无雨棚"},
	{"id": "porch_default", "block": "porch_awning_2m", "var": "default", "label": "暖陶门廊棚"},
	{"id": "porch_moss", "block": "porch_awning_2m", "var": "moss_green", "label": "苔绿门廊棚"},
	{"id": "porch_slate", "block": "porch_awning_2m", "var": "slate_blue", "label": "石青门廊棚"},
	{"id": "cafe_default", "block": "awning_striped_cafe_3m", "var": "default", "label": "珊瑚条纹棚"},
	{"id": "cafe_teal", "block": "awning_striped_cafe_3m", "var": "teal_stripe", "label": "青白条纹棚"},
	{"id": "cafe_ochre", "block": "awning_striped_cafe_3m", "var": "ochre_stripe", "label": "蜜黄条纹棚"},
	{"id": "cafe_lav", "block": "awning_striped_cafe_3m", "var": "lavender_stripe", "label": "紫藤条纹棚"},
]

const CROWN_OPTIONS: Array[Dictionary] = [
	{"id": "none", "block": "", "var": "", "label": "无屋顶饰"},
	{"id": "chimney_brick", "block": "chimney_stone", "var": "warm_brick", "label": "暖砖烟囱"},
	{"id": "chimney_stone", "block": "chimney_stone", "var": "default", "label": "青石烟囱"},
	{"id": "dormer_default", "block": "roof_dormer_gable", "var": "default", "label": "暖木老虎窗"},
	{"id": "dormer_slate", "block": "roof_dormer_gable", "var": "slate_blue", "label": "石青老虎窗"},
	{"id": "dormer_lav", "block": "roof_dormer_gable", "var": "lavender", "label": "紫藤老虎窗"},
	{"id": "spire_teal", "block": "roof_weathervane_spire", "var": "verdigris_teal", "label": "铜绿风向标"},
	{"id": "spire_terra", "block": "roof_weathervane_spire", "var": "terracotta_cupola", "label": "红陶风向标"},
	{"id": "skylight_glass", "block": "roof_skylight_glass", "var": "default", "label": "阳光天窗"},
]

const LANTERN_OPTIONS: Array[Dictionary] = [
	{"id": "wall_iron", "block": "lantern_wall_iron", "var": "default", "label": "铁艺壁灯"},
	{"id": "pole_wood", "block": "lantern_pole_wood", "var": "default", "label": "木柱庭院灯"},
	{"id": "none", "block": "", "var": "", "label": "无门灯"},
]

const YARD_DECOR_OPTIONS: Array[Dictionary] = [
	{"id": "flowerpots", "block": "prop_flowerpots", "var": "default", "label": "陶土花盆"},
	{"id": "hydrangea_pink", "block": "env_bush_hydrangea", "var": "pink_hydrangea", "label": "粉绣球丛"},
	{"id": "hydrangea_lav", "block": "env_bush_hydrangea", "var": "lavender_hydrangea", "label": "紫绣球丛"},
	{"id": "bench_sage", "block": "prop_garden_bench", "var": "sage_bench", "label": "庭院木长椅"},
	{"id": "bistro_teal", "block": "outdoor_cafe_bistro_set", "var": "teal_parasol", "label": "露天茶座"},
	{"id": "none", "block": "", "var": "", "label": "留白庭院"},
]

const STYLE_FAMILIES: Array[Dictionary] = [
	{
		"id": "cottage",
		"label": "山谷田园",
		"themes": ["timber_cream", "butter_bakery", "sage_clapboard"],
		"roof_types": ["gable", "gable_wide", "hip_pavilion"],
		"roof_colors": ["terracotta", "moss_green", "honey_ochre"],
		"doors": ["oak_classic", "oak_teal", "french_oak"],
		"windows": ["shutter_blue", "shutter_oak", "bay_terra"],
		"awnings": ["porch_default", "porch_moss", "none"],
		"crowns": ["chimney_brick", "chimney_stone", "dormer_default"],
		"lanterns": ["wall_iron", "pole_wood"],
		"yards": ["flowerpots", "hydrangea_pink", "bench_sage"],
	},
	{
		"id": "bakery",
		"label": "暖黄烘焙",
		"themes": ["butter_bakery", "timber_cream", "sandstone_kasbah"],
		"roof_types": ["gambrel", "gable_wide", "mansard"],
		"roof_colors": ["honey_ochre", "terracotta", "berry_red"],
		"doors": ["french_oak", "oak_berry", "oak_classic"],
		"windows": ["bay_terra", "shutter_coral", "arched_oak"],
		"awnings": ["cafe_ochre", "cafe_default", "porch_default"],
		"crowns": ["dormer_default", "chimney_brick", "spire_terra"],
		"lanterns": ["wall_iron", "pole_wood"],
		"yards": ["bistro_teal", "flowerpots", "bench_sage"],
	},
	{
		"id": "harbor",
		"label": "海港木舍",
		"themes": ["harbor_navy_inn", "slate_wing", "stone_cottage"],
		"roof_types": ["shed", "gable", "mansard"],
		"roof_colors": ["slate_blue", "honey_ochre", "moss_green"],
		"doors": ["french_navy", "oak_teal", "oak_classic"],
		"windows": ["round_slate", "shutter_blue", "arched_oak"],
		"awnings": ["porch_slate", "cafe_teal", "none"],
		"crowns": ["spire_teal", "dormer_slate", "chimney_stone"],
		"lanterns": ["pole_wood", "wall_iron"],
		"yards": ["bench_sage", "flowerpots", "none"],
	},
	{
		"id": "botanical",
		"label": "森绿花房",
		"themes": ["sage_clapboard", "timber_cream", "slate_wing"],
		"roof_types": ["hip_pavilion", "gambrel", "gable_wide"],
		"roof_colors": ["moss_green", "slate_blue", "terracotta"],
		"doors": ["french_sage", "oak_teal", "french_oak"],
		"windows": ["bay_moss", "shutter_oak", "shutter_blue"],
		"awnings": ["porch_moss", "cafe_teal", "none"],
		"crowns": ["chimney_stone", "dormer_slate", "spire_teal"],
		"lanterns": ["wall_iron", "pole_wood"],
		"yards": ["hydrangea_pink", "hydrangea_lav", "flowerpots"],
	},
	{
		"id": "townhouse",
		"label": "紫藤洋馆",
		"themes": ["lavender_patisserie", "blush_townhouse", "timber_cream"],
		"roof_types": ["mansard", "gambrel", "gable"],
		"roof_colors": ["lavender", "berry_red", "slate_blue"],
		"doors": ["french_oak", "oak_berry", "french_sage"],
		"windows": ["bay_lav", "shutter_coral", "arched_oak"],
		"awnings": ["cafe_lav", "cafe_default", "porch_default"],
		"crowns": ["dormer_lav", "chimney_brick", "spire_teal"],
		"lanterns": ["wall_iron", "pole_wood"],
		"yards": ["hydrangea_lav", "bistro_teal", "flowerpots"],
	},
	{
		"id": "guild",
		"label": "红砖石坊",
		"themes": ["red_brick_guild", "stone_cottage", "sandstone_kasbah"],
		"roof_types": ["mansard", "gable_wide", "flat_parapet"],
		"roof_colors": ["slate_blue", "terracotta", "moss_green"],
		"doors": ["french_navy", "oak_classic", "oak_berry"],
		"windows": ["arched_oak", "round_slate", "shutter_oak"],
		"awnings": ["porch_slate", "cafe_ochre", "none"],
		"crowns": ["chimney_brick", "spire_teal", "dormer_slate"],
		"lanterns": ["wall_iron", "pole_wood"],
		"yards": ["bench_sage", "flowerpots", "none"],
	},
]

const VALID_EXTERIOR_RAMPS := {
	"wall_cream": true, "wall_butter": true, "wall_sage": true, "wall_blush": true,
	"wall_lavender": true, "wall_sky": true,
	"stone_warm": true, "stone_field": true, "stone_slate": true,
	"terracotta_pot": true,
	"wood_oak": true, "wood_cedar": true, "wood_dark": true, "wood_drift": true,
	"fabric_navy": true, "fabric_cream": true, "fabric_teal": true, "fabric_ochre": true,
	"roof_terracotta": true, "roof_moss_green": true, "roof_slate_blue": true,
	"roof_berry_red": true, "roof_honey_thatch": true, "roof_lavender": true,
}

const VALID_STYLE_FAMILY_IDS := {
	"cottage": true, "bakery": true, "harbor": true,
	"botanical": true, "townhouse": true, "guild": true,
}

const COSMETIC_EXTERIOR_KEYS: Array[String] = [
	"theme", "wall_ramp", "trim_ramp", "roof_type", "roof_color", "roof_alt_color",
	"door_style", "window_style", "awning_style", "crown_style",
	"lantern_style", "yard_decor", "flowerboxes", "rowhouse_join",
]

const STRUCTURAL_EXTERIOR_KEYS: Array[String] = [
	"wing_mode", "recessed_porch", "jetty_2f",
]

const CRAFTED_STREET_PATHS: Array[int] = [
	IsleTileMapScript.PathKind.STONE,
	IsleTileMapScript.PathKind.BRICK,
	IsleTileMapScript.PathKind.TERRACOTTA,
	IsleTileMapScript.PathKind.WOOD,
]

const NON_SOLID_TENT_KINDS: Array[String] = [
	"player_tent", "villager_tent", "campsite", "housing_plot", "villager_plot",
]


static func get_footprint_tier(fw: int, fh: int) -> Dictionary:
	for t in FOOTPRINT_TIERS:
		if int(t["w"]) == fw and int(t["h"]) == fh:
			return t
	return FOOTPRINT_TIERS[0]


static func get_footprint_tier_by_id(tid: String) -> Dictionary:
	for t in FOOTPRINT_TIERS:
		if String(t["id"]) == tid:
			return t
	return FOOTPRINT_TIERS[0]


static func _find_opt(list: Array[Dictionary], opt_id: String) -> Dictionary:
	for d in list:
		if String(d["id"]) == opt_id:
			return d
	return list[0]


const STREET_FACADE_LANDMARK_KEY: String = "street_facades_v1"
const STREET_FACADE_KINDS := {
	"villager_house": true,
	"shop_t1": true,
	"shop_t2": true,
	"tailor_shop": true,
	"cafe_cabin": true,
}
const RAMP_TO_ROOF_COLOR := {
	"roof_terracotta": "terracotta",
	"roof_moss_green": "moss_green",
	"roof_slate_blue": "slate_blue",
	"roof_berry_red": "berry_red",
	"roof_honey_ochre": "honey_ochre",
	"roof_honey_thatch": "honey_ochre",
	"roof_lavender": "lavender",
}


static func get_crown_option(crown_id: String) -> Dictionary:
	return _find_opt(CROWN_OPTIONS, crown_id)


static func get_awning_option(awning_id: String) -> Dictionary:
	return _find_opt(AWNING_OPTIONS, awning_id)


static func _match_opt_id(list: Array[Dictionary], block_id: String, var_s: String, fallback_id: String) -> String:
	if block_id.is_empty():
		return "none"
	for d in list:
		if String(d["block"]) == block_id and String(d["var"]) == var_s:
			return String(d["id"])
	for d in list:
		if String(d["block"]) == block_id:
			return String(d["id"])
	return fallback_id


static func default_street_facade_config(pd: Dictionary) -> Dictionary:
	## Authoritative default exterior facade config for non-player street buildings
	## (`villager_house`, `shop_t1`, `shop_t2`, `tailor_shop`, `cafe_cabin`).
	var kind := String(pd.get("kind", ""))
	if kind == "villager_house":
		var sidx := int(pd.get("house_style_idx", pd.get("style_idx", 0)))
		var st := IsleVillagerHousesScript.get_exterior_style(sidx)
		var r_col := String(RAMP_TO_ROOF_COLOR.get(String(st.get("roof_ramp", "roof_terracotta")), "terracotta"))
		var crn_id := _match_opt_id(CROWN_OPTIONS, String(st.get("crown", "chimney_stone")), String(st.get("crown_var", "default")), "chimney_stone")
		var awn_id := _match_opt_id(AWNING_OPTIONS, String(st.get("awning", "")), String(st.get("awning_var", "default")), "none")
		var th_s := String(st.get("theme", "timber_cream"))
		if not EXTERIOR_THEME_OPTIONS.has(th_s):
			th_s = "timber_cream"
		var rt_s := String(st.get("roof_type", "gable"))
		if not ROOF_TYPE_OPTIONS.has(rt_s):
			rt_s = "gable"
		return {
			"rowhouse_join": false,
			"theme": th_s,
			"roof_type": rt_s,
			"roof_color": r_col,
			"crown_style": crn_id,
			"awning_style": awn_id,
		}
	if kind == "shop_t1":
		return {
			"rowhouse_join": false,
			"theme": "butter_bakery",
			"roof_type": "gable_wide",
			"roof_color": "moss_green",
			"crown_style": "spire_teal",
			"awning_style": "cafe_teal",
		}
	if kind == "shop_t2":
		return {
			"rowhouse_join": false,
			"theme": "butter_bakery",
			"roof_type": "mansard",
			"roof_color": "slate_blue",
			"crown_style": "spire_teal",
			"awning_style": "cafe_ochre",
		}
	if kind == "tailor_shop":
		return {
			"rowhouse_join": false,
			"theme": "blush_townhouse",
			"roof_type": "gambrel",
			"roof_color": "berry_red",
			"crown_style": "none",
			"awning_style": "cafe_default",
		}
	if kind == "cafe_cabin":
		return {
			"rowhouse_join": false,
			"theme": "butter_bakery",
			"roof_type": "gable_wide",
			"roof_color": "moss_green",
			"crown_style": "chimney_brick",
			"awning_style": "cafe_teal",
		}
	return {
		"rowhouse_join": false,
		"theme": "timber_cream",
		"roof_type": "gable",
		"roof_color": "terracotta",
		"crown_style": "none",
		"awning_style": "none",
	}


static func normalize_street_facade_config(raw: Variant, base_cfg: Dictionary) -> Dictionary:
	var out := {
		"rowhouse_join": bool(base_cfg.get("rowhouse_join", false)),
		"theme": String(base_cfg.get("theme", "timber_cream")),
		"roof_type": String(base_cfg.get("roof_type", "gable")),
		"roof_color": String(base_cfg.get("roof_color", "terracotta")),
		"crown_style": String(base_cfg.get("crown_style", "none")),
		"awning_style": String(base_cfg.get("awning_style", "none")),
	}
	if not (raw is Dictionary):
		return out
	var d := raw as Dictionary
	if d.has("rowhouse_join"):
		out["rowhouse_join"] = bool(d["rowhouse_join"])
	var th := String(d.get("theme", "")).strip_edges()
	if not th.is_empty() and EXTERIOR_THEME_OPTIONS.has(th):
		out["theme"] = th
	var rt := String(d.get("roof_type", "")).strip_edges()
	if not rt.is_empty() and ROOF_TYPE_OPTIONS.has(rt):
		out["roof_type"] = rt
	var rc := String(d.get("roof_color", "")).strip_edges()
	if not rc.is_empty() and ROOF_COLOR_TO_RAMP.has(rc):
		out["roof_color"] = rc
	var crn := String(d.get("crown_style", "")).strip_edges()
	if not crn.is_empty() and _has_opt(CROWN_OPTIONS, crn):
		out["crown_style"] = crn
	var awn := String(d.get("awning_style", "")).strip_edges()
	if not awn.is_empty() and _has_opt(AWNING_OPTIONS, awn):
		out["awning_style"] = awn
	# Dormers cannot mount on shed / flat_parapet / hip_pavilion roofs
	if String(out["roof_type"]) in ["shed", "flat_parapet", "hip_pavilion"] and String(out["crown_style"]).begins_with("dormer_"):
		out["crown_style"] = "spire_teal"
	return out


static func _has_opt(list: Array[Dictionary], opt_id: String) -> bool:
	for d in list:
		if String(d["id"]) == opt_id:
			return true
	return false


static func get_street_facade_config(tile_map: IsleTileMapScript, pd: Dictionary) -> Dictionary:
	var base_cfg := default_street_facade_config(pd)
	if tile_map == null or pd.is_empty():
		return base_cfg
	var pid := String(pd.get("id", ""))
	if pid.is_empty():
		return base_cfg
	var store_v: Variant = tile_map.landmarks.get(STREET_FACADE_LANDMARK_KEY, null)
	if not (store_v is Dictionary):
		return base_cfg
	var raw_ov: Variant = (store_v as Dictionary).get(pid, null)
	if not (raw_ov is Dictionary):
		return base_cfg
	return normalize_street_facade_config(raw_ov, base_cfg)


static func set_street_facade_override(tile_map: IsleTileMapScript, pid: String, cfg: Dictionary) -> Dictionary:
	if tile_map == null or pid.is_empty() or not tile_map.placements.has(pid):
		return {"ok": false, "reason": "building_not_found"}
	var pd := tile_map.placements[pid] as Dictionary
	if not STREET_FACADE_KINDS.has(String(pd.get("kind", ""))):
		return {"ok": false, "reason": "not_street_building"}
	var base_cfg := default_street_facade_config(pd)
	var clean := normalize_street_facade_config(cfg, base_cfg)
	var is_default := (
		bool(clean["rowhouse_join"]) == bool(base_cfg["rowhouse_join"])
		and String(clean["theme"]) == String(base_cfg["theme"])
		and String(clean["roof_type"]) == String(base_cfg["roof_type"])
		and String(clean["roof_color"]) == String(base_cfg["roof_color"])
		and String(clean["crown_style"]) == String(base_cfg["crown_style"])
		and String(clean["awning_style"]) == String(base_cfg["awning_style"])
	)
	var store_v: Variant = tile_map.landmarks.get(STREET_FACADE_LANDMARK_KEY, null)
	var store: Dictionary = (store_v as Dictionary) if (store_v is Dictionary) else {}
	if is_default:
		store.erase(pid)
		if store.is_empty():
			tile_map.landmarks.erase(STREET_FACADE_LANDMARK_KEY)
		else:
			tile_map.landmarks[STREET_FACADE_LANDMARK_KEY] = store
	else:
		store[pid] = clean
		tile_map.landmarks[STREET_FACADE_LANDMARK_KEY] = store
	tile_map.placement_revision += 1
	return {"ok": true, "pid": pid, "config": clean, "is_default": is_default}


static func clear_street_facade_override(tile_map: IsleTileMapScript, pid: String) -> Dictionary:
	if tile_map == null or pid.is_empty():
		return {"ok": false, "reason": "building_not_found"}
	var store_v: Variant = tile_map.landmarks.get(STREET_FACADE_LANDMARK_KEY, null)
	if store_v is Dictionary:
		var store := store_v as Dictionary
		store.erase(pid)
		if store.is_empty():
			tile_map.landmarks.erase(STREET_FACADE_LANDMARK_KEY)
	tile_map.placement_revision += 1
	var pd: Dictionary = tile_map.placements.get(pid, {}) as Dictionary
	return {"ok": true, "pid": pid, "config": default_street_facade_config(pd), "is_default": true}


static func resolve_street_building_span(base_w: float, plot_w: float, connect_left: bool, connect_right: bool) -> Dictionary:
	## Single source of truth for rowhouse lateral expansion on villager houses & commercial shops
	## (shared by IsleWorldProps, IsleVoxelBlocks & IsleHouseRenovationModal!).
	var x_min := -base_w * 0.5
	var x_max := base_w * 0.5
	if connect_left:
		x_min = -plot_w * 0.5
	if connect_right:
		x_max = plot_w * 0.5
	return {
		"width_m": x_max - x_min,
		"offset_x": (x_min + x_max) * 0.5,
	}


static func roof_color_to_ramp(rc: String) -> String:
	var k := rc.strip_edges().to_lower()
	match k:
		"moss": k = "moss_green"
		"slate": k = "slate_blue"
		"berry": k = "berry_red"
		"honey", "ochre": k = "honey_ochre"
	return String(ROOF_COLOR_TO_RAMP.get(k, "roof_terracotta"))


static func default_blueprint_for_stage(stage: int, roof_color: String = "terracotta", existing_rooms: Dictionary = {}) -> Dictionary:
	## Deterministic lossless converter from legacy stage 0..7 into a full IsleHouseBlueprint!
	var st := clampi(stage, 0, 7)
	var is_tent := (st <= 0)
	var fw := 3 if st <= 2 else (4 if st <= 5 else 4)
	var fh := 3 if st <= 5 else 4
	if st == 0:
		fw = 3; fh = 3
	elif st == 1 or st == 2:
		fw = 3; fh = 3
	elif st >= 3 and st <= 5:
		fw = 4; fh = 3
	else:
		fw = 4; fh = 4
	var floors := 2 if st >= 6 else 1
	var wing := "none" if st <= 2 else ("left_l" if st <= 4 else "right_l")
	var b_theme := "timber_cream" if st <= 2 else ("butter_bakery" if st <= 4 else ("sage_clapboard" if st == 5 else "blush_townhouse"))
	var b_roof := "mansard" if st >= 6 else "gable"
	var door_s := "oak_teal" if st >= 4 else "oak_classic"
	var awn_s := "porch_moss" if st >= 3 else "porch_default"

	var room_ids: Array[String] = ["main"]
	if st >= 3: room_ids.append("back")
	if st >= 4: room_ids.append("left")
	if st >= 5: room_ids.append("right")
	if st >= 6: room_ids.append("upstairs")
	if st >= 7: room_ids.append("basement")

	var tier_st := get_footprint_tier(fw, fh)
	var rooms_bp: Dictionary = {}
	for rid in room_ids:
		var rm := ROOM_META[rid] as Dictionary
		var std_sz := get_tier_default_room_size(tier_st, rid, is_tent)
		var w_m := std_sz.x
		var d_m := std_sz.y
		if rid == "main" and not is_tent and st == 2:
			# Stage 2 legacy expansion on 3x3 plot scales main hall above starter 3x3
			w_m = 15.2; d_m = 11.0
		var prev_r: Dictionary = existing_rooms.get(rid, {}) as Dictionary if existing_rooms.get(rid) is Dictionary else {}
		var def_th := String(rm["def_theme"])
		var th_id := String(prev_r.get("theme", def_th))
		if th_id != def_th and not _rsb().has_theme_id(th_id):
			th_id = def_th
		var fp_i := int(prev_r.get("floor_pattern", -1))
		var wins := default_windows_for_room(rid, w_m, is_tent)
		rooms_bp[rid] = {
			"id": rid,
			"floor": int(rm["floor"]),
			"width_m": w_m,
			"depth_m": d_m,
			"wall_height_m": default_wall_height_for_width(w_m, is_tent),
			"theme": th_id,
			"floor_pattern": fp_i,
			"finishes": {},
			"windows": wins,
			"partition": {},
			"garden_door": false,
		}

	var conns := build_default_connections(room_ids)
	return {
		"version": BLUEPRINT_VERSION,
		"is_tent": is_tent,
		"footprint_w": fw,
		"footprint_h": fh,
		"floors": floors,
		"stair_side": "right",
		"rooms": rooms_bp,
		"connections": conns,
		"exterior": {
			"style_family": "cottage",
			"theme": b_theme,
			"wall_ramp": "",
			"trim_ramp": "",
			"roof_type": b_roof,
			"roof_color": roof_color if ROOF_COLOR_TO_RAMP.has(roof_color) else "terracotta",
			"roof_alt_color": "",
			"wing_mode": wing,
			"recessed_porch": false,
			"jetty_2f": floors >= 2,
			"door_style": door_s,
			"window_style": "shutter_blue",
			"awning_style": awn_s,
			"crown_style": "chimney_brick",
			"lantern_style": "wall_iron",
			"yard_decor": "flowerpots",
			"flowerboxes": true,
			"rowhouse_join": false,
			"seed": 101,
		},
	}


static func get_tier_default_room_size(tier: Dictionary, rid: String, is_tent: bool = false) -> Vector2:
	if is_tent:
		return Vector2(TENT_WIDTH_M, TENT_DEPTH_M)
	if rid == "main":
		return Vector2(float(tier.get("std_main_w", 13.2)), float(tier.get("std_main_d", 9.8)))
	if rid in ["upstairs_left", "upstairs_right"]:
		return Vector2(float(tier.get("std_2f_annex_w", 11.4)), float(tier.get("std_2f_annex_d", 8.8)))
	if rid in ["upstairs", "basement"]:
		return Vector2(float(tier.get("std_upper_w", 14.0)), float(tier.get("std_upper_d", 10.0)))
	return Vector2(float(tier.get("std_annex_w", 11.4)), float(tier.get("std_annex_d", 8.8)))


static func default_wall_height_for_width(width_m: float, is_tent: bool = false) -> float:
	if is_tent:
		return 5.0
	if width_m >= 20.0:
		return 6.3
	if width_m >= 18.0:
		return 6.1
	if width_m >= 15.0:
		return 5.9
	return 5.6


static func compute_total_indoor_area_m2(bp: Dictionary) -> float:
	if bool(bp.get("is_tent", false)):
		return TENT_WIDTH_M * TENT_DEPTH_M
	var rms: Dictionary = bp.get("rooms", {}) as Dictionary if bp.get("rooms") is Dictionary else {}
	var tot := 0.0
	for rk in rms.keys():
		if rms[rk] is Dictionary:
			var rd := rms[rk] as Dictionary
			tot += float(rd.get("width_m", 13.2)) * float(rd.get("depth_m", 9.8))
	return tot if tot > 1.0 else (13.2 * 9.8)


static func default_windows_for_room(rid: String, width_m: float, is_tent: bool = false) -> Array[Dictionary]:
	if is_tent or rid == "basement":
		return []
	var wy := 2.95 if width_m >= 18.0 else 2.82
	if rid == "back":
		if width_m >= 14.0:
			var boff := snappedf(clampf(width_m * 0.26, 3.0, 4.4), 0.25)
			return [{"wall": "back", "offset": -boff, "y": wy}, {"wall": "back", "offset": boff, "y": wy}]
		return [{"wall": "back", "offset": 0.0, "y": wy}]
	# Grand 4x4 & 5x4 halls (>= 18.0m) get 4 symmetric sunlit bays clear of center arch door & corner stairs!
	if rid in ["main", "upstairs"] and width_m >= 18.0:
		var inner_off := snappedf(clampf(width_m * 0.155, 2.75, 3.35), 0.25)
		var outer_off := snappedf(clampf(width_m * 0.305, 5.4, 6.5), 0.25)
		return [
			{"wall": "back", "offset": -outer_off, "y": wy},
			{"wall": "back", "offset": -inner_off, "y": wy},
			{"wall": "back", "offset": inner_off, "y": wy},
			{"wall": "back", "offset": outer_off, "y": wy},
		]
	var off := snappedf(clampf(width_m * 0.25, 2.2, 4.5), 0.25)
	return [
		{"wall": "back", "offset": -off, "y": wy},
		{"wall": "back", "offset": off, "y": wy},
	]


static func apply_interactive_footprint_selection(working_bp: Dictionary, new_fw: int, new_fh: int) -> Dictionary:
	## Nintendo-style interactive footprint selector for Renovation Studio:
	## Upgrading Tent -> 3x3 -> 4x3 -> 4x4 -> 5x4 (or previewing back down before committing)
	## automatically scales non-custom rooms to the selected footprint tier's spacious standard size!
	var out := working_bp.duplicate(true)
	var was_tent := bool(out.get("is_tent", false))
	var prev_fw := clampi(int(out.get("footprint_w", 3)), 3, 5)
	var prev_fh := clampi(int(out.get("footprint_h", 3)), 3, 4)
	var prev_tier := get_footprint_tier(prev_fw, prev_fh)
	var next_tier := get_footprint_tier(new_fw, new_fh)
	var next_fw := int(next_tier["w"])
	var next_fh := int(next_tier["h"])
	var growing := was_tent or (next_fw * next_fh >= prev_fw * prev_fh)

	out["is_tent"] = false
	out["footprint_w"] = next_fw
	out["footprint_h"] = next_fh
	var rms: Dictionary = (out.get("rooms", {}) as Dictionary).duplicate(true) if out.get("rooms") is Dictionary else {"main": {}}
	if not rms.has("main"):
		rms["main"] = {}

	for rk in rms.keys():
		var rid := String(rk)
		if not ROOM_META.has(rid):
			continue
		var rd: Dictionary = (rms[rk] as Dictionary).duplicate(true) if rms[rk] is Dictionary else {}
		var is_custom := bool(rd.get("custom_size", false))
		var prev_std := get_tier_default_room_size(prev_tier, rid, was_tent)
		var next_std := get_tier_default_room_size(next_tier, rid, false)
		var cur_w := float(rd.get("width_m", prev_std.x))
		var cur_d := float(rd.get("depth_m", prev_std.y))
		var new_w := cur_w
		var new_d := cur_d
		if not is_custom:
			if growing:
				new_w = maxf(cur_w, next_std.x)
				new_d = maxf(cur_d, next_std.y)
			elif is_equal_approx(cur_w, prev_std.x) and is_equal_approx(cur_d, prev_std.y):
				new_w = next_std.x
				new_d = next_std.y
		rd["width_m"] = new_w
		rd["depth_m"] = new_d
		rd["wall_height_m"] = default_wall_height_for_width(new_w, false)
		if not bool(rd.get("windows_customized", false)):
			rd["windows"] = default_windows_for_room(rid, new_w, false)
		rms[rid] = rd

	out["rooms"] = rms
	return normalize_blueprint(out)


static func apply_footprint_room_growth(cur_bp: Dictionary, target_raw: Dictionary) -> Dictionary:
	## Ensures any blueprint (UI, AI Agent `propose_renovation`, or script) that upgrades Tent -> House
	## or expands outdoor footprint tiles automatically expands untouched indoor rooms to match!
	var cur := normalize_blueprint(cur_bp)
	if bool(target_raw.get("is_tent", false)):
		return normalize_blueprint(target_raw)
	var was_tent := bool(cur.get("is_tent", false))
	var cur_fw := int(cur["footprint_w"]); var cur_fh := int(cur["footprint_h"])
	var tgt_tier := get_footprint_tier(clampi(int(target_raw.get("footprint_w", cur_fw)), 3, 5), clampi(int(target_raw.get("footprint_h", cur_fh)), 3, 4))
	var tgt_fw := int(tgt_tier["w"]); var tgt_fh := int(tgt_tier["h"])
	if not was_tent and (tgt_fw * tgt_fh) <= (cur_fw * cur_fh):
		return normalize_blueprint(target_raw)

	var patched := target_raw.duplicate(true)
	var cur_rooms: Dictionary = cur.get("rooms", {}) as Dictionary
	var raw_rooms: Dictionary = (patched.get("rooms", {}) as Dictionary).duplicate(true) if patched.get("rooms") is Dictionary else {}
	if not raw_rooms.has("main"):
		raw_rooms["main"] = {}

	for rk in raw_rooms.keys():
		var rid := String(rk)
		if not ROOM_META.has(rid):
			continue
		var r_in: Dictionary = (raw_rooms[rk] as Dictionary).duplicate(true) if raw_rooms[rk] is Dictionary else {}
		if bool(r_in.get("custom_size", false)):
			continue
		var std_sz := get_tier_default_room_size(tgt_tier, rid, false)
		var cr: Dictionary = cur_rooms.get(rid, {}) as Dictionary if cur_rooms.get(rid) is Dictionary else {}
		var cw := float(cr.get("width_m", TENT_WIDTH_M if was_tent else std_sz.x))
		var cd := float(cr.get("depth_m", TENT_DEPTH_M if was_tent else std_sz.y))
		var tw := float(r_in.get("width_m", std_sz.x))
		var td := float(r_in.get("depth_m", std_sz.y))
		var grew := false
		if not r_in.has("width_m") or is_equal_approx(tw, cw) or (was_tent and tw <= TENT_WIDTH_M + 0.05):
			if std_sz.x > tw + 0.05:
				r_in["width_m"] = std_sz.x
				grew = true
		if not r_in.has("depth_m") or is_equal_approx(td, cd) or (was_tent and td <= TENT_DEPTH_M + 0.05):
			if std_sz.y > td + 0.05:
				r_in["depth_m"] = std_sz.y
				grew = true
		if grew or was_tent:
			var final_w := float(r_in.get("width_m", std_sz.x))
			r_in["wall_height_m"] = default_wall_height_for_width(final_w, false)
			if not bool(r_in.get("windows_customized", false)):
				r_in["windows"] = default_windows_for_room(rid, final_w, false)
		raw_rooms[rid] = r_in

	patched["rooms"] = raw_rooms
	return normalize_blueprint(patched)


static func build_default_connections(room_ids: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if room_ids.has("main") and room_ids.has("back"):
		out.append({"a": "main", "b": "back", "kind": "door", "side_a": "back", "side_b": "front"})
	if room_ids.has("main") and room_ids.has("left"):
		out.append({"a": "main", "b": "left", "kind": "door", "side_a": "left", "side_b": "right"})
	if room_ids.has("main") and room_ids.has("right"):
		out.append({"a": "main", "b": "right", "kind": "door", "side_a": "right", "side_b": "left"})
	if room_ids.has("main") and room_ids.has("upstairs"):
		out.append({"a": "main", "b": "upstairs", "kind": "stairs", "side_a": "upstairs", "side_b": "stairs"})
	if room_ids.has("main") and room_ids.has("basement"):
		out.append({"a": "main", "b": "basement", "kind": "stairs", "side_a": "basement", "side_b": "stairs"})
	if room_ids.has("upstairs") and room_ids.has("upstairs_left"):
		out.append({"a": "upstairs", "b": "upstairs_left", "kind": "door", "side_a": "left", "side_b": "right"})
	if room_ids.has("upstairs") and room_ids.has("upstairs_right"):
		out.append({"a": "upstairs", "b": "upstairs_right", "kind": "door", "side_a": "right", "side_b": "left"})
	return out


static func normalize_blueprint(raw: Dictionary) -> Dictionary:
	## Sanitizes and normalizes any user/agent/saved blueprint into a canonical, self-consistent dict.
	if raw.is_empty():
		return default_blueprint_for_stage(1)
	var is_tent := bool(raw.get("is_tent", false))
	var fw := clampi(int(raw.get("footprint_w", 3)), 3, 5)
	var fh := clampi(int(raw.get("footprint_h", 3)), 3, 4)
	# Snap to supported tier pair
	var tier := get_footprint_tier(fw, fh)
	fw = int(tier["w"])
	fh = int(tier["h"])
	if is_tent:
		fw = 3; fh = 3
		tier = FOOTPRINT_TIERS[0]

	var is_legacy_v1_save := (not is_tent) and raw.has("version") and int(raw.get("version", BLUEPRINT_VERSION)) < BLUEPRINT_VERSION
	var raw_rooms: Dictionary = raw.get("rooms", {}) as Dictionary if raw.get("rooms") is Dictionary else {}
	var rooms_out: Dictionary = {}
	var has_2f_room := false
	for rid in ROOM_SLOTS:
		if rid != "main" and not raw_rooms.has(rid):
			continue
		if is_tent and rid != "main":
			continue
		var r_in: Dictionary = raw_rooms.get(rid, {}) as Dictionary if raw_rooms.get(rid) is Dictionary else {}
		var meta := ROOM_META[rid] as Dictionary
		var fl := int(meta["floor"])
		if fl == 2:
			has_2f_room = true
		var tier_std := get_tier_default_room_size(tier, rid, is_tent)
		var max_w := float(tier["max_main_w"]) if rid == "main" else (float(tier["max_upper_w"]) if fl != 1 else float(tier["max_annex_w"]))
		var max_d := float(tier["max_main_d"]) if rid == "main" else (float(tier["max_upper_d"]) if fl != 1 else float(tier["max_annex_d"]))
		var in_w := float(r_in.get("width_m", tier_std.x))
		var in_d := float(r_in.get("depth_m", tier_std.y))
		var legacy_grew_w := false
		if is_legacy_v1_save and not bool(r_in.get("custom_size", false)):
			if tier_std.x > in_w + 0.05:
				in_w = tier_std.x
				legacy_grew_w = true
			if tier_std.y > in_d + 0.05:
				in_d = tier_std.y
		var w_m := TENT_WIDTH_M if is_tent else clampf(snappedf(in_w, 0.2), float(meta["min_w"]), max_w)
		var d_m := TENT_DEPTH_M if is_tent else clampf(snappedf(in_d, 0.2), float(meta["min_d"]), max_d)
		var def_wh := default_wall_height_for_width(w_m, is_tent)
		var raw_wh := def_wh if legacy_grew_w else float(r_in.get("wall_height_m", def_wh))
		var wh_m := 5.0 if is_tent else clampf(maxf(raw_wh, def_wh) if is_legacy_v1_save else raw_wh, 5.0, 6.6)
		var def_th := String(meta["def_theme"])
		var th_id := String(r_in.get("theme", def_th))
		if th_id != def_th and not _rsb().has_theme_id(th_id):
			th_id = def_th
		var fp_i := clampi(int(r_in.get("floor_pattern", -1)), -1, 5)
		var fin_in: Dictionary = r_in.get("finishes", {}) as Dictionary if r_in.get("finishes") is Dictionary else {}
		var fin_clean: Dictionary = {}
		for fk in ValleyRoomFinishesScript.LABELS.keys():
			if fin_in.get(fk) is String and ValleyRoomFinishesScript.choices(fk).has(String(fin_in[fk])):
				fin_clean[fk] = String(fin_in[fk])
		var wins_out: Array[Dictionary] = []
		var raw_wins: Variant = r_in.get("windows", null)
		var win_custom := bool(r_in.get("windows_customized", false))
		var has_nonempty_wins := (raw_wins is Array) and not (raw_wins as Array).is_empty()
		if not is_tent and rid != "basement":
			if legacy_grew_w and not win_custom:
				wins_out = default_windows_for_room(rid, w_m, false)
			elif has_nonempty_wins or (raw_wins is Array and win_custom):
				for wv in (raw_wins as Array):
					if wv is Dictionary and wins_out.size() < 4:
						var wd := wv as Dictionary
						var wall_s := String(wd.get("wall", "back")).strip_edges().to_lower()
						if wall_s in ["back", "left", "right"]:
							var max_off := (w_m * 0.5 - 1.5) if wall_s == "back" else (d_m * 0.5 - 1.5)
							wins_out.append({
								"wall": wall_s,
								"offset": snappedf(clampf(float(wd.get("offset", 0.0)), -max_off, max_off), 0.25),
								"y": clampf(float(wd.get("y", 2.82)), 2.2, 3.2),
							})
			else:
				wins_out = default_windows_for_room(rid, w_m, false)
		var part_out: Dictionary = {}
		var p_in: Variant = r_in.get("partition", null)
		if p_in is Dictionary and bool((p_in as Dictionary).get("enabled", false)) and not is_tent:
			var pd := p_in as Dictionary
			part_out = {
				"enabled": true,
				"x": snappedf(clampf(float(pd.get("x", 0.0)), -w_m * 0.5 + 2.0, w_m * 0.5 - 2.0), 0.5),
				"end_z": snappedf(clampf(float(pd.get("end_z", -1.0)), -d_m * 0.5 + 1.5, d_m * 0.5 - 2.5), 0.5),
				"return_m": snappedf(clampf(float(pd.get("return_m", 0.0)), -3.0, 3.0), 0.5),
			}
		var gdoor := (not is_tent) and (rid in ["left", "right"]) and bool(r_in.get("garden_door", false))
		var room_dict := {
			"id": rid,
			"floor": fl,
			"width_m": w_m,
			"depth_m": d_m,
			"wall_height_m": wh_m,
			"theme": th_id,
			"floor_pattern": fp_i,
			"finishes": fin_clean,
			"windows": wins_out,
			"partition": part_out,
			"garden_door": gdoor,
		}
		if bool(r_in.get("custom_size", false)):
			room_dict["custom_size"] = true
		if win_custom:
			room_dict["windows_customized"] = true
		rooms_out[rid] = room_dict

	var floors := clampi(int(raw.get("floors", 2 if has_2f_room else 1)), 1, int(tier["max_floors"]))
	if is_tent:
		floors = 1
	if has_2f_room and not is_tent:
		floors = maxi(floors, 2)
	if floors >= 2 and not is_tent and not rooms_out.has("upstairs"):
		var um := ROOM_META["upstairs"] as Dictionary
		var up_std := get_tier_default_room_size(tier, "upstairs", false)
		rooms_out["upstairs"] = {
			"id": "upstairs", "floor": 2,
			"width_m": minf(up_std.x, float(tier["max_upper_w"])),
			"depth_m": minf(up_std.y, float(tier["max_upper_d"])),
			"wall_height_m": default_wall_height_for_width(up_std.x, false), "theme": String(um["def_theme"]),
			"floor_pattern": -1, "finishes": {},
			"windows": default_windows_for_room("upstairs", up_std.x, false),
			"partition": {}, "garden_door": false,
		}

	var r_keys := rooms_out.keys()
	var conns_out: Array[Dictionary] = []
	var raw_conns: Variant = raw.get("connections", null)
	var has_explicit_conns := (raw_conns is Array) and not (raw_conns as Array).is_empty()
	if has_explicit_conns:
		var seen_edges := {}
		var used_wall_sides := {} # "room_id:side" -> true (prevents colliding portals on the same wall)
		for cv in (raw_conns as Array):
			if not (cv is Dictionary):
				continue
			var cd := cv as Dictionary
			var a := String(cd.get("a", ""))
			var b := String(cd.get("b", ""))
			if a.is_empty() or b.is_empty() or a == b or not rooms_out.has(a) or not rooms_out.has(b):
				continue
			var ek := "%s|%s" % [a, b] if a < b else "%s|%s" % [b, a]
			if seen_edges.has(ek):
				continue
			var fl_a := int((rooms_out[a] as Dictionary).get("floor", 1))
			var fl_b := int((rooms_out[b] as Dictionary).get("floor", 1))
			var c_kind := String(cd.get("kind", "door")).strip_edges().to_lower()
			var sa := String(cd.get("side_a", "")).strip_edges().to_lower()
			var sb := String(cd.get("side_b", "")).strip_edges().to_lower()
			if fl_a != fl_b:
				# Cross-floor connections MUST be stairs between main and upstairs/basement.
				if c_kind != "stairs":
					continue
				var valid_pair := (a == "main" and (b == "upstairs" or b == "basement")) or (b == "main" and (a == "upstairs" or a == "basement"))
				if not valid_pair:
					continue
				if a == "main":
					sa = b
					sb = "stairs"
				else:
					sa = "stairs"
					sb = a
			else:
				if c_kind != "door":
					continue
				if not (sa in ["front", "back", "left", "right"]) or not (sb in ["front", "back", "left", "right"]):
					continue
				var ka := "%s:%s" % [a, sa]
				var kb := "%s:%s" % [b, sb]
				if used_wall_sides.has(ka) or used_wall_sides.has(kb):
					continue
				used_wall_sides[ka] = true
				used_wall_sides[kb] = true
			seen_edges[ek] = true
			conns_out.append({
				"a": a, "b": b,
				"kind": c_kind,
				"side_a": sa,
				"side_b": sb,
			})
	if not has_explicit_conns and r_keys.size() > 1:
		conns_out = build_default_connections(r_keys)

	var ext_in: Dictionary = raw.get("exterior", {}) as Dictionary if raw.get("exterior") is Dictionary else {}
	var ext_theme := String(ext_in.get("theme", "timber_cream"))
	if not EXTERIOR_THEME_OPTIONS.has(ext_theme):
		ext_theme = "timber_cream"
	var roof_t := String(ext_in.get("roof_type", "mansard" if floors >= 2 else "gable"))
	if not ROOF_TYPE_OPTIONS.has(roof_t):
		roof_t = "gable"
	var roof_c := String(ext_in.get("roof_color", "terracotta")).strip_edges().to_lower()
	if not ROOF_COLOR_TO_RAMP.has(roof_c):
		roof_c = "terracotta"
	# Roof edge accent (最外檐边 + 屋脊盖): "" = 主题自带镶边色; otherwise an independent roof color id.
	var roof_alt_c := String(ext_in.get("roof_alt_color", "")).strip_edges().to_lower()
	if not ROOF_COLOR_TO_RAMP.has(roof_alt_c):
		roof_alt_c = ""
	var allow_wings: Array = tier["allow_wings"] as Array
	var wing_m := String(ext_in.get("wing_mode", "none"))
	if not allow_wings.has(wing_m):
		wing_m = "none"
	var porch_b := bool(ext_in.get("recessed_porch", false)) and bool(tier["allow_porch"])
	var jetty_b := bool(ext_in.get("jetty_2f", floors >= 2)) and (floors >= 2)
	var sf := String(ext_in.get("style_family", "cottage")).strip_edges().to_lower()
	if sf == "coastal":
		sf = "harbor"
	elif sf == "forest":
		sf = "botanical"
	if not VALID_STYLE_FAMILY_IDS.has(sf):
		sf = "cottage"
	var w_ramp := String(ext_in.get("wall_ramp", "")).strip_edges()
	if not w_ramp.is_empty() and not VALID_EXTERIOR_RAMPS.has(w_ramp):
		w_ramp = ""
	var t_ramp := String(ext_in.get("trim_ramp", "")).strip_edges()
	if not t_ramp.is_empty() and not VALID_EXTERIOR_RAMPS.has(t_ramp):
		t_ramp = ""
	var door_s := String(_find_opt(DOOR_OPTIONS, String(ext_in.get("door_style", "oak_classic")))["id"])
	var win_s := String(_find_opt(WINDOW_OPTIONS, String(ext_in.get("window_style", "shutter_blue")))["id"])
	var awn_s := String(_find_opt(AWNING_OPTIONS, String(ext_in.get("awning_style", "porch_default")))["id"])
	var crn_s := String(_find_opt(CROWN_OPTIONS, String(ext_in.get("crown_style", "chimney_brick")))["id"])
	var lan_s := String(_find_opt(LANTERN_OPTIONS, String(ext_in.get("lantern_style", "wall_iron")))["id"])
	var yrd_s := String(_find_opt(YARD_DECOR_OPTIONS, String(ext_in.get("yard_decor", "flowerpots")))["id"])

	var stair_side := String(raw.get("stair_side", "right"))
	if stair_side not in ["left", "right"]:
		stair_side = "right"

	return {
		"version": BLUEPRINT_VERSION,
		"is_tent": is_tent,
		"footprint_w": fw,
		"footprint_h": fh,
		"floors": floors,
		"stair_side": stair_side,
		"rooms": rooms_out,
		"connections": conns_out,
		"exterior": {
			"style_family": sf,
			"theme": ext_theme,
			"wall_ramp": w_ramp,
			"trim_ramp": t_ramp,
			"roof_type": roof_t,
			"roof_color": roof_c,
			"roof_alt_color": roof_alt_c,
			"wing_mode": wing_m,
			"recessed_porch": porch_b,
			"jetty_2f": jetty_b,
			"door_style": door_s,
			"window_style": win_s,
			"awning_style": awn_s,
			"crown_style": crn_s,
			"lantern_style": lan_s,
			"yard_decor": yrd_s,
			"flowerboxes": bool(ext_in.get("flowerboxes", true)),
			"rowhouse_join": (not is_tent) and bool(ext_in.get("rowhouse_join", false)),
			"seed": int(ext_in.get("seed", 101)),
		},
	}


# =============================================================================
# 4. Procedural Style Generator (Full Proposals + Partial Lock Regeneration!)
# =============================================================================
static func generate_style_proposal(
	base_bp: Dictionary,
	style_family_id: String,
	seed_val: int,
	locks: Dictionary = {}
) -> Dictionary:
	## Generates a harmonious, non-clipping complete exterior configuration while strictly
	## keeping any locked fields from `base_bp.exterior` untouched!
	var bp := normalize_blueprint(base_bp)
	bp["is_tent"] = false
	var ext := (bp["exterior"] as Dictionary).duplicate(true)
	var fam := STYLE_FAMILIES[0]
	var sf_lookup := style_family_id.strip_edges().to_lower()
	if sf_lookup == "coastal":
		sf_lookup = "harbor"
	elif sf_lookup == "forest":
		sf_lookup = "botanical"
	for f in STYLE_FAMILIES:
		if String(f["id"]) == sf_lookup:
			fam = f
			break
	var rng := IsleRngScript.for_stream(seed_val, "house_ext_" + String(fam["id"]), int(bp["footprint_w"]) * 10 + int(bp["floors"]))

	var pick_from := func(arr: Array) -> String:
		if arr.is_empty():
			return ""
		return String(arr[rng.randi_range(0, arr.size() - 1)])

	ext["style_family"] = String(fam["id"])
	ext["seed"] = seed_val
	if not bool(locks.get("theme", false)):
		ext["theme"] = pick_from.call(fam["themes"] as Array)
		ext["wall_ramp"] = ""
		ext["trim_ramp"] = ""
	if not bool(locks.get("roof_type", false)):
		var r_cand: Array = (fam["roof_types"] as Array).duplicate()
		if int(bp["floors"]) >= 2 and r_cand.has("shed"):
			r_cand.erase("shed")
		ext["roof_type"] = pick_from.call(r_cand if not r_cand.is_empty() else ["gable", "mansard"])
	if not bool(locks.get("roof_color", false)):
		ext["roof_color"] = pick_from.call(fam["roof_colors"] as Array)
	if not bool(locks.get("door_style", false)):
		ext["door_style"] = pick_from.call(fam["doors"] as Array)
	if not bool(locks.get("window_style", false)):
		ext["window_style"] = pick_from.call(fam["windows"] as Array)
	if not bool(locks.get("awning_style", false)):
		if bool(ext.get("recessed_porch", false)):
			ext["awning_style"] = "none"
		else:
			ext["awning_style"] = pick_from.call(fam["awnings"] as Array)
	if not bool(locks.get("crown_style", false)):
		var crn_cands: Array = (fam["crowns"] as Array).duplicate()
		if String(ext["roof_type"]) in ["shed", "flat_parapet", "hip_pavilion", "dome_kasbah"]:
			crn_cands = crn_cands.filter(func(c: Variant) -> bool: return not String(c).begins_with("dormer_"))
		ext["crown_style"] = pick_from.call(crn_cands if not crn_cands.is_empty() else ["chimney_brick", "spire_teal"])
	if not bool(locks.get("lantern_style", false)):
		ext["lantern_style"] = pick_from.call(fam["lanterns"] as Array)
	if not bool(locks.get("yard_decor", false)):
		ext["yard_decor"] = pick_from.call(fam["yards"] as Array)
	if not bool(locks.get("flowerboxes", false)):
		ext["flowerboxes"] = (rng.randi_range(0, 3) != 0)

	bp["exterior"] = ext
	return normalize_blueprint(bp)


static func generate_style_proposals(
	base_bp: Dictionary,
	style_family_id: String,
	base_seed: int,
	locks: Dictionary = {},
	count: int = 4
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	for i in range(maxi(1, count) * 4):
		if out.size() >= count:
			break
		var cand := generate_style_proposal(base_bp, style_family_id, base_seed + i * 97 + 13, locks)
		var ext_sig := (cand["exterior"] as Dictionary).duplicate()
		ext_sig.erase("seed")
		var sig := JSON.stringify(ext_sig, "", true)
		if not seen.has(sig):
			seen[sig] = true
			out.append(cand)
	return out


static func compute_exterior_height_m(bp_raw: Dictionary) -> float:
	## O(1) arithmetic equivalent of build_outdoor_render_plan(bp_raw)["height_m"] without allocating 3D pieces.
	var bp := bp_raw
	if bp.is_empty() or not bp.has("footprint_w") or not (bp.get("exterior") is Dictionary):
		bp = normalize_blueprint(bp_raw)
	if bool(bp.get("is_tent", false)):
		return 3.9
	var fw := clampi(int(bp.get("footprint_w", 3)), 3, 5)
	var fh := clampi(int(bp.get("footprint_h", 3)), 3, 4)
	var tier := get_footprint_tier(fw, fh)
	var floors := clampi(int(bp.get("floors", 1)), 1, int(tier["max_floors"]))
	var ext := bp["exterior"] as Dictionary
	var b_w := float(tier["ext_w_m"])
	var wing_m := String(ext.get("wing_mode", "none"))
	var max_plot_w := float(fw) * 2.0
	if wing_m in ["left_l", "right_l"]:
		var avail_total := max_plot_w - 0.64
		b_w = clampf(b_w - 0.70, 4.6, avail_total - 1.95)
	else:
		b_w = minf(b_w, max_plot_w - 0.56)
	var floor_h := 4.08 if floors == 1 else 3.68
	var plinth_h := 0.72
	var roof_t := String(ext.get("roof_type", "gable"))
	var roof_h := 2.35 if b_w < 7.2 else 2.55
	var eff_roof_h := _effective_roof_height(roof_t, roof_h)
	var crn_opt := _find_opt(CROWN_OPTIONS, String(ext.get("crown_style", "chimney_brick")))
	var crn_blk := String(crn_opt["block"])
	if crn_blk == "roof_dormer_gable" and roof_t in ["shed", "flat_parapet", "hip_pavilion", "dome_kasbah"]:
		crn_blk = "roof_weathervane_spire"
	var has_chimney := (crn_blk == "chimney_stone")
	var eave_y := plinth_h + float(floors) * floor_h
	return eave_y + eff_roof_h + (1.4 if has_chimney else 0.4)


# =============================================================================
# 5. Cohesive 3D Exterior Render Plan (Preview == Built == Reloaded!)
# =============================================================================
static func _effective_roof_height(roof_type: String, roof_h: float) -> float:
	match roof_type:
		"shed": return roof_h * 0.72
		"mansard": return roof_h * 0.86
		"gambrel": return roof_h * 1.06
		"hip_pavilion": return roof_h * 0.96
		"flat_parapet": return clampf(roof_h * 0.42, 0.52, 0.95)
		"dome_kasbah": return roof_h * 1.12
		_: return roof_h


static func _get_placement_blueprint(pd: Dictionary, homes_store: Variant = null) -> Dictionary:
	if pd.is_empty():
		return {}
	var pk := String(pd.get("kind", ""))
	if pk == "player_house" and homes_store != null:
		var hid := String(pd.get("home_id", "")).strip_edges()
		if hid.is_empty() and homes_store.has_method("find_home_id_by_placement"):
			hid = String(homes_store.call("find_home_id_by_placement", String(pd.get("id", "")))).strip_edges()
		if not hid.is_empty() and homes_store.has_method("get_home"):
			var h_obj: Variant = homes_store.call("get_home", hid)
			if h_obj != null:
				if h_obj.has_method("get_effective_blueprint_readonly"):
					return normalize_blueprint(h_obj.call("get_effective_blueprint_readonly") as Dictionary)
				if h_obj.has_method("get_effective_blueprint"):
					return normalize_blueprint(h_obj.call("get_effective_blueprint") as Dictionary)
	var bp_raw: Variant = pd.get("blueprint", null)
	if bp_raw is Dictionary and not (bp_raw as Dictionary).is_empty():
		return normalize_blueprint(bp_raw as Dictionary)
	if pk == "player_house":
		return default_blueprint_for_stage(clampi(int(pd.get("house_stage", 1)), 1, 7), String(pd.get("roof_color", "terracotta")))
	return {}


static func _compute_rear_wing_margin(tgt_w: int, tgt_h: int, blueprint: Dictionary) -> Dictionary:
	if blueprint.is_empty() or bool(blueprint.get("is_tent", false)):
		return {"depth": 0, "left": 0}
	var ext_v: Variant = blueprint.get("exterior", {})
	if not (ext_v is Dictionary) or String((ext_v as Dictionary).get("wing_mode", "none")) != "rear_t":
		return {"depth": 0, "left": 0}
	var plan := build_outdoor_render_plan(blueprint)
	if bool(plan.get("is_tent", false)):
		return {"depth": 0, "left": 0}
	var wing := OutdoorBuildingBuilder.compute_wing_layout(plan["b_spec"] as Dictionary)
	var north := float((plan["group_offset"] as Vector3).z) + float(wing["cz"]) - float(wing["depth_m"]) * 0.5
	var rear_depth := maxi(0, ceili((-north - float(tgt_h)) / 2.0))
	var rear_left := maxi(0, floori((float(tgt_w) - float(wing["width_m"]) * 0.5) * 0.5))
	return {"depth": rear_depth, "left": rear_left}


static func _rect_with_rear_wing(base_rect: Rect2i, blueprint: Dictionary) -> Rect2i:
	var rm := _compute_rear_wing_margin(base_rect.size.x, base_rect.size.y, blueprint)
	var rdepth := int(rm["depth"])
	if rdepth <= 0:
		return base_rect
	return Rect2i(base_rect.position.x, base_rect.position.y - rdepth, base_rect.size.x, base_rect.size.y + rdepth)


static func _has_side_garden_door(bp: Dictionary, side: String) -> bool:
	if bp.is_empty() or bool(bp.get("is_tent", false)):
		return false
	var rms: Variant = bp.get("rooms", {})
	if not (rms is Dictionary):
		return false
	var rd: Variant = (rms as Dictionary).get(side, {})
	return (rd is Dictionary) and bool((rd as Dictionary).get("garden_door", false))


static func _has_side_exterior_stair(bp: Dictionary, side: String) -> bool:
	if bp.is_empty() or bool(bp.get("is_tent", false)):
		return false
	var ext: Variant = bp.get("exterior", {})
	if not (ext is Dictionary) or not bool((ext as Dictionary).get("has_exterior_stair", false)):
		return false
	var wm := String((ext as Dictionary).get("wing_mode", "none"))
	var on_left := false
	if wm == "right_l":
		on_left = true
	elif wm == "left_l":
		on_left = false
	else:
		on_left = (String(bp.get("stair_side", "right")) == "left")
	return (side == "left" and on_left) or (side == "right" and not on_left)


static func compute_building_adjacency(
	tile_map: IsleTileMapScript,
	placement_id: String,
	cx: int,
	cz: int,
	fw: int,
	fh: int,
	bp: Dictionary = {},
	homes_store: Variant = null
) -> Dictionary:
	## Scans same-elevation neighboring buildings (excluding on_plaza cabins & construction sites)
	## to solve party-wall rowhouse connections, shared street plinths, eave-seam shrubs, and
	## front-apron prop micro-insets.
	var out := {
		"connect_left": false,
		"connect_right": false,
		"touch_left": false,
		"touch_right": false,
		"close_left": false,
		"close_right": false,
		"gap_left": -1,
		"gap_right": -1,
		"left_nb_id": "",
		"right_nb_id": "",
		"left_nb_kind": "",
		"right_nb_kind": "",
		"left_nb_is_tent": false,
		"right_nb_is_tent": false,
		"left_nb_rowhouse": false,
		"right_nb_rowhouse": false,
		"left_ov_z": [],
		"right_ov_z": [],
		"has_crafted_street": false,
		"has_shared_plinth": false,
		"seam_shrub_right": false,
		"self_pid": placement_id,
		"merge_roof_left": false,
		"merge_roof_right": false,
		"rooftop_openings": {"left": [], "right": [], "back": []},
		"sig": "",
	}
	if tile_map == null or cx < 0 or cz < 0:
		return out
	var lv := tile_map.get_height(cx, cz)
	var self_pd: Dictionary = tile_map.placements.get(placement_id, {}) as Dictionary if (not placement_id.is_empty() and tile_map.placements.has(placement_id)) else {}
	var self_kind := String(self_pd.get("kind", "player_house"))
	var self_is_street := STREET_FACADE_KINDS.has(self_kind)
	var self_is_player_house := (not self_is_street) and (self_kind == "player_house" or self_kind.is_empty())
	var self_is_tent := bool(bp.get("is_tent", false)) or NON_SOLID_TENT_KINDS.has(self_kind)
	var ext_self: Dictionary = bp.get("exterior", {}) as Dictionary if bp.get("exterior") is Dictionary else {}
	var want_join := false
	var self_is_flat := false
	var self_floors := maxi(1, int(bp.get("floors", 1)))
	if not self_is_tent:
		if ext_self.has("rowhouse_join"):
			want_join = bool(ext_self.get("rowhouse_join", false))
			self_is_flat = self_is_player_house and String(ext_self.get("roof_type", "gable")) == "flat_parapet"
		elif self_is_street:
			var sf_self := get_street_facade_config(tile_map, self_pd)
			want_join = bool(sf_self.get("rowhouse_join", false))
			self_is_flat = false
			self_floors = 2 if self_kind == "shop_t2" else 1
		else:
			want_join = bool(ext_self.get("rowhouse_join", false))
			self_is_flat = self_is_player_house and String(ext_self.get("roof_type", "gable")) == "flat_parapet"
	var self_roof_y := IsleTileMapScript.tier_y(lv) + (4.88 if self_floors == 1 else 8.16)

	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var nb_id := String(pd.get("id", ""))
		if not placement_id.is_empty() and nb_id == placement_id:
			continue
		var nb_kind := String(pd.get("kind", ""))
		if not IsleBuildingSitesScript.BUILDING_KIND_SET.has(nb_kind):
			continue
		if nb_kind == "construction_site" or bool(pd.get("on_plaza", false)):
			continue
		var nb_cx := int(pd.get("cx", 0))
		var nb_cz := int(pd.get("cz", 0))
		var nb_w := maxi(1, int(pd.get("w", 1)))
		var nb_h := maxi(1, int(pd.get("h", 1)))
		if placement_id.is_empty() and nb_cx == cx and nb_cz == cz and nb_w == fw and nb_h == fh:
			continue
		if tile_map.get_height(nb_cx, nb_cz) != lv:
			continue
		var ov_z0 := maxi(cz, nb_cz)
		var ov_z1 := mini(cz + fh, nb_cz + nb_h)
		if (ov_z1 - ov_z0) < 2:
			continue
		var nb_is_tent := NON_SOLID_TENT_KINDS.has(nb_kind)
		var nb_rowhouse := false
		var nb_is_flat := false
		var nb_floors := 1
		if not nb_is_tent:
			if STREET_FACADE_KINDS.has(nb_kind):
				var nb_sf := get_street_facade_config(tile_map, pd)
				nb_rowhouse = bool(nb_sf.get("rowhouse_join", false))
				nb_is_flat = false
				nb_floors = 2 if nb_kind == "shop_t2" else 1
			else:
				var nb_bp := _get_placement_blueprint(pd, homes_store)
				var nb_ext: Dictionary = nb_bp.get("exterior", {}) as Dictionary if nb_bp.get("exterior") is Dictionary else {}
				nb_rowhouse = bool(nb_ext.get("rowhouse_join", false))
				nb_is_flat = (nb_kind == "player_house") and String(nb_ext.get("roof_type", "gable")) == "flat_parapet"
				nb_floors = maxi(1, int(nb_bp.get("floors", 1)))
		var nb_roof_y := IsleTileMapScript.tier_y(lv) + (4.88 if nb_floors == 1 else 8.16)
		var can_merge_roof := self_is_player_house and self_is_flat and nb_is_flat and nb_rowhouse and absf(self_roof_y - nb_roof_y) <= 0.25

		var gap_l := cx - (nb_cx + nb_w)
		if gap_l == 0 or (gap_l == 1 and not bool(out["touch_left"])):
			out["close_left"] = true
			out["gap_left"] = gap_l
			out["left_nb_id"] = nb_id
			out["left_nb_kind"] = nb_kind
			out["left_nb_is_tent"] = nb_is_tent
			out["left_nb_rowhouse"] = nb_rowhouse
			out["left_ov_z"] = [ov_z0, ov_z1]
			if gap_l == 0:
				out["touch_left"] = true
				if want_join and not nb_is_tent:
					out["connect_left"] = true
					if can_merge_roof:
						out["merge_roof_left"] = true

		var gap_r := nb_cx - (cx + fw)
		if gap_r == 0 or (gap_r == 1 and not bool(out["touch_right"])):
			out["close_right"] = true
			out["gap_right"] = gap_r
			out["right_nb_id"] = nb_id
			out["right_nb_kind"] = nb_kind
			out["right_nb_is_tent"] = nb_is_tent
			out["right_nb_rowhouse"] = nb_rowhouse
			out["right_ov_z"] = [ov_z0, ov_z1]
			if gap_r == 0:
				out["touch_right"] = true
				if want_join and not nb_is_tent:
					out["connect_right"] = true
					if can_merge_roof:
						out["merge_roof_right"] = true

	if self_is_flat:
		var roof_y := IsleTileMapScript.tier_y(lv) + (4.88 if self_floors == 1 else 8.16)
		var plot_cx_w := IsleTileMapScript.ORIGIN_X + (float(cx) + float(fw) * 0.5) * IsleTileMapScript.TILE_SIZE_M
		var plot_cz_w := IsleTileMapScript.ORIGIN_Z + (float(cz) + float(fh) * 0.5) * IsleTileMapScript.TILE_SIZE_M
		var goff_z := -0.52 if fh <= 3 else -0.36
		var op_l: Array[float] = []
		var op_r: Array[float] = []
		var op_b: Array[float] = []
		for dz_o in range(fh):
			var c_l := Vector2i(cx - 1, cz + dz_o)
			if not bool(out["merge_roof_left"]) and _voxel_edge_matches_rooftop(tile_map, c_l, "east", roof_y):
				op_l.append(IsleTileMapScript.cell_center_xz(c_l.x, c_l.y).y - (plot_cz_w + goff_z))
			var c_r := Vector2i(cx + fw, cz + dz_o)
			if not bool(out["merge_roof_right"]) and _voxel_edge_matches_rooftop(tile_map, c_r, "west", roof_y):
				op_r.append(IsleTileMapScript.cell_center_xz(c_r.x, c_r.y).y - (plot_cz_w + goff_z))
		for dx_o in range(fw):
			var c_b := Vector2i(cx + dx_o, cz - 1)
			if _voxel_edge_matches_rooftop(tile_map, c_b, "south", roof_y):
				op_b.append(IsleTileMapScript.cell_center_xz(c_b.x, c_b.y).x - plot_cx_w)
		out["rooftop_openings"] = {"left": op_l, "right": op_r, "back": op_b}

	for sx in range(cx, cx + fw):
		if tile_map.get_path(sx, cz + fh) in CRAFTED_STREET_PATHS:
			out["has_crafted_street"] = true
			break
	out["has_shared_plinth"] = bool(out["close_left"]) or bool(out["close_right"]) or bool(out["has_crafted_street"])
	out["seam_shrub_right"] = (
		bool(out["touch_right"])
		and not self_is_tent
		and not bool(out["right_nb_is_tent"])
		and not (bool(out["connect_right"]) and bool(out["right_nb_rowhouse"]))
	)
	out["sig"] = "%d%d|%d%d|%d%d|%d%d|%d%d|%d%d|%s|%s|%s" % [
		1 if bool(out["connect_left"]) else 0,
		1 if bool(out["connect_right"]) else 0,
		1 if bool(out["touch_left"]) else 0,
		1 if bool(out["touch_right"]) else 0,
		1 if bool(out["close_left"]) else 0,
		1 if bool(out["close_right"]) else 0,
		1 if bool(out["has_shared_plinth"]) else 0,
		1 if bool(out["seam_shrub_right"]) else 0,
		1 if bool(out["left_nb_rowhouse"]) else 0,
		1 if bool(out["right_nb_rowhouse"]) else 0,
		1 if bool(out["merge_roof_left"]) else 0,
		1 if bool(out["merge_roof_right"]) else 0,
		str(out["left_ov_z"]),
		str(out["right_ov_z"]),
		str(out["rooftop_openings"]),
	]
	return out


static func _voxel_edge_matches_rooftop(tile_map: IsleTileMapScript, cell: Vector2i, toward_house_dir: String, rooftop_y: float) -> bool:
	if tile_map == null or not IsleTileMapScript.in_bounds(cell.x, cell.y):
		return false
	if not tile_map.has_voxel_surface(cell.x, cell.y):
		return false
	var vs := tile_map.get_voxel_surface(cell.x, cell.y)
	var k := String(vs.get("kind", ""))
	if k == "deck":
		return absf(float(vs.get("top_y", -99.0)) - rooftop_y) <= 0.58
	if k == "stair":
		var sd := String(vs.get("dir", ""))
		if sd == toward_house_dir:
			return absf(float(vs.get("high_y", -99.0)) - rooftop_y) <= 0.58
		var opp := "west" if toward_house_dir == "east" else ("east" if toward_house_dir == "west" else ("north" if toward_house_dir == "south" else "south"))
		if sd == opp:
			return absf(float(vs.get("low_y", -99.0)) - rooftop_y) <= 0.58
	return false


static func check_building_adjacency_rules(
	tile_map: IsleTileMapScript,
	tgt_rect: Rect2i,
	base_el: int,
	tgt_bp: Dictionary = {},
	exclude_placement_id: String = "",
	exclude_player_home: bool = false,
	homes_store: Variant = null
) -> Array[Dictionary]:
	## Direction-sensitive neighborhood site validation shared by player houses, tents, and grass partner cabins:
	##   - No footprint overlap (including rear_t north envelope)
	##   - Bidirectional 1-tile south doorway porch protection
	##   - East-West: 0-tile flush allowed when same elevation (if Z overlaps) and no touching side garden_door/stair
	##   - North-South (-28.5° anti-occlusion, front-floors & elevation tier aware):
	##       dlv <= 0: 3 tiles (1F front) / 4 tiles (2F front)
	##       dlv == 1 (+1.32m): 2 tiles (1F front) / 3 tiles (2F front)
	##       dlv >= 2 (+2.64m+): 1 tile (1F front) / 2 tiles (2F front)
	var conflicts: Array[Dictionary] = []
	if tile_map == null:
		return conflicts
	var tgt_env := _rect_with_rear_wing(tgt_rect, tgt_bp)
	var tgt_porch := Rect2i(tgt_rect.position.x, tgt_rect.end.y, tgt_rect.size.x, 1)
	var entries := IsleBuildingSitesScript.extract_building_entries(tile_map, exclude_player_home, exclude_placement_id)

	for nb in entries:
		var nb_rect: Rect2i = nb["rect"] as Rect2i
		var nb_pd: Dictionary = nb["placement"] as Dictionary
		var nb_bp := _get_placement_blueprint(nb_pd, homes_store)
		var nb_env := _rect_with_rear_wing(nb_rect, nb_bp)
		var nb_porch := Rect2i(nb_rect.position.x, nb_rect.end.y, nb_rect.size.x, 1)
		var nb_cx := int(nb["cx"])
		var nb_cz := int(nb["cz"])
		var el_nb := tile_map.get_height(nb_cx, nb_cz)

		if tgt_env.intersects(nb_env):
			conflicts.append({"kind": "building", "code": "building_overlap", "cell": [nb_cx, nb_cz], "label": "与邻近建筑占地重叠"})
			continue

		if tgt_env.intersects(nb_porch) or nb_env.intersects(tgt_porch):
			conflicts.append({"kind": "building_porch", "code": "building_porch", "cell": [nb_cx, nb_cz], "label": "不可阻挡邻屋或自身门前通道"})
			continue

		var x_overlap := maxi(tgt_env.position.x, nb_env.position.x) < mini(tgt_env.end.x, nb_env.end.x)
		var z_overlap := maxi(tgt_env.position.y, nb_env.position.y) < mini(tgt_env.end.y, nb_env.end.y)

		if not x_overlap:
			var nb_on_east := tgt_env.end.x <= nb_env.position.x
			var gap_x := (nb_env.position.x - tgt_env.end.x) if nb_on_east else (tgt_env.position.x - nb_env.end.x)
			if gap_x == 0 and z_overlap:
				if base_el != el_nb:
					conflicts.append({"kind": "building_elevation", "code": "building_elevation", "cell": [nb_cx, nb_cz], "label": "紧邻建筑地势高低不一，需留 1 格退距"})
					continue
				if nb_on_east:
					if _has_side_garden_door(tgt_bp, "right") or _has_side_exterior_stair(tgt_bp, "right"):
						conflicts.append({"kind": "building_side_door", "code": "side_door_blocked", "cell": [nb_cx, nb_cz], "label": "侧院门需预留至少 1 格巷道"})
						continue
					if _has_side_garden_door(nb_bp, "left") or _has_side_exterior_stair(nb_bp, "left"):
						conflicts.append({"kind": "building_side_door", "code": "neighbor_side_door_blocked", "cell": [nb_cx, nb_cz], "label": "不可封挡邻屋侧院门"})
						continue
				else:
					if _has_side_garden_door(tgt_bp, "left") or _has_side_exterior_stair(tgt_bp, "left"):
						conflicts.append({"kind": "building_side_door", "code": "side_door_blocked", "cell": [nb_cx, nb_cz], "label": "侧院门需预留至少 1 格巷道"})
						continue
					if _has_side_garden_door(nb_bp, "right") or _has_side_exterior_stair(nb_bp, "right"):
						conflicts.append({"kind": "building_side_door", "code": "neighbor_side_door_blocked", "cell": [nb_cx, nb_cz], "label": "不可封挡邻屋侧院门"})
						continue
		else:
			var tgt_is_front := tgt_env.position.y >= nb_env.end.y
			var el_front := base_el if tgt_is_front else el_nb
			var el_back := el_nb if tgt_is_front else base_el
			var front_bp: Dictionary = tgt_bp if tgt_is_front else nb_bp
			var front_floors := maxi(1, int(front_bp.get("floors", 1)))
			var dlv := el_back - el_front
			var gap_z := (tgt_env.position.y - nb_env.end.y) if tgt_is_front else (nb_env.position.y - tgt_env.end.y)
			var min_gap_z: int
			if dlv <= 0:
				min_gap_z = 3 if front_floors <= 1 else 4
			elif dlv == 1:
				min_gap_z = 2 if front_floors <= 1 else 3
			else:
				min_gap_z = 1 if front_floors <= 1 else 2
			if gap_z < min_gap_z:
				conflicts.append({
					"kind": "building_sightline",
					"code": "building_sightline",
					"cell": [nb_cx, nb_cz],
					"label": "前后排视线需留 %d 格街巷（或抬高后排台地）" % min_gap_z,
				})

	return conflicts


static func build_outdoor_render_plan(bp_raw: Dictionary, adj_ctx: Dictionary = {}, venue_ctx: Dictionary = {}) -> Dictionary:
	## Computes exact, non-overlapping 3D geometry & attachment coordinates for OutdoorBuildingBuilder
	## + .glb facade attachments so characters, windows, doors, awnings, chimneys & wings harmonize cleanly!
	var bp := normalize_blueprint(bp_raw)
	if bool(bp.get("is_tent", false)):
		return {"is_tent": true, "footprint_w": 3, "footprint_h": 3, "height_m": 3.9}

	var fw := int(bp["footprint_w"])
	var fh := int(bp["footprint_h"])
	var tier := get_footprint_tier(fw, fh)
	var floors := int(bp["floors"])
	var ext := bp["exterior"] as Dictionary

	var b_w := float(tier["ext_w_m"])
	var b_d := float(tier["ext_d_m"])
	# Keep main body + optional L-wing symmetrically centered INSIDE the fw*2m x fh*2m tile footprint!
	var wing_m := String(ext["wing_mode"])
	var max_plot_w := float(fw) * 2.0
	var max_plot_d := float(fh) * 2.0
	var wing_w := clampf(b_w * 0.36, 2.0, 3.1)
	var group_offset_x := 0.0
	if wing_m in ["left_l", "right_l"]:
		var avail_total := max_plot_w - 0.64 # leave eave clearance on both flanks!
		b_w = clampf(b_w - 0.70, 4.6, avail_total - 1.95)
		wing_w = clampf(minf(b_w * 0.36, avail_total - b_w), 1.85, 2.65)
		group_offset_x = (wing_w * 0.48) if wing_m == "left_l" else (-wing_w * 0.48)
	else:
		b_w = minf(b_w, max_plot_w - 0.56)

	var connect_left := bool(adj_ctx.get("connect_left", false)) and wing_m != "left_l"
	var connect_right := bool(adj_ctx.get("connect_right", false)) and wing_m != "right_l"
	var touch_left := bool(adj_ctx.get("touch_left", false)) or connect_left
	var touch_right := bool(adj_ctx.get("touch_right", false)) or connect_right
	if connect_left or connect_right:
		var x_min := group_offset_x - b_w * 0.5
		var x_max := group_offset_x + b_w * 0.5
		if connect_left:
			x_min = -max_plot_w * 0.5
		if connect_right:
			x_max = max_plot_w * 0.5
		b_w = x_max - x_min
		group_offset_x = (x_min + x_max) * 0.5

	var group_offset_z := -0.52 if fh <= 3 else -0.36
	var floor_h := 4.08 if floors == 1 else 3.68
	var plinth_h := 0.72
	var roof_t := String(ext["roof_type"])
	var roof_h := 2.35 if b_w < 7.2 else 2.55
	var eff_roof_h := _effective_roof_height(roof_t, roof_h)
	var jetty_2f := bool(ext["jetty_2f"]) and floors >= 2
	var porch := bool(ext["recessed_porch"]) and bool(tier["allow_porch"])
	var porch_w := clampf(b_w * 0.38, 2.2, 3.0) if porch else 0.0
	var porch_d := clampf(b_d * 0.28, 0.95, 1.32) if porch else 0.0

	var b_spec := {
		"id": "player_house_custom",
		"pos": [0.0, 0.0, 0.0],
		"width_m": b_w,
		"depth_m": b_d,
		"floors": floors,
		"floor_height_m": floor_h,
		"plinth_height_m": plinth_h,
		"roof_type": roof_t,
		"roof_height_m": roof_h,
		"wing_mode": wing_m,
		"wing_width_m": wing_w,
		"wing_depth_m": clampf(b_d * 0.70, 2.2, 3.4),
		"wing_floors": 1,
		"recessed_porch": porch,
		"porch_width_m": porch_w,
		"porch_depth_m": porch_d,
		"jetty_2f": jetty_2f,
		"connect_left": connect_left,
		"connect_right": connect_right,
		"merge_roof_left": bool(adj_ctx.get("merge_roof_left", false)) and connect_left,
		"merge_roof_right": bool(adj_ctx.get("merge_roof_right", false)) and connect_right,
		"rooftop_openings": adj_ctx.get("rooftop_openings", {}) as Dictionary if (adj_ctx.get("rooftop_openings") is Dictionary) else {},
		"show_rooftop_hatch": (roof_t == "flat_parapet"),
		"rooftop_hatch_pid": String(adj_ctx.get("self_pid", "")),
		"theme": String(ext["theme"]),
		"roof_ramp": roof_color_to_ramp(String(ext["roof_color"])),
		"skip_facade_windows": true,
	}
	if not String(ext.get("wall_ramp", "")).is_empty():
		b_spec["wall_ramp"] = String(ext["wall_ramp"])
	if not String(ext.get("trim_ramp", "")).is_empty():
		b_spec["trim_ramp"] = String(ext["trim_ramp"])
	# Optional roof edge accent override: omitted => builder keeps the theme's built-in roof_alt.
	if not String(ext.get("roof_alt_color", "")).is_empty():
		b_spec["roof_alt_ramp"] = roof_color_to_ramp(String(ext["roof_alt_color"]))
	if not venue_ctx.is_empty():
		b_spec["venue_sign_mount"] = String(venue_ctx.get("sign_mount", "none")).strip_edges()
		b_spec["venue_sign_tex"] = venue_ctx.get("sign_tex", null)
		b_spec["venue_lamp_lit"] = bool(venue_ctx.get("lamp_lit", false))

	var fz0 := OutdoorBuildingBuilder.compute_front_wall_local_z(b_spec, 0)
	var fz1 := OutdoorBuildingBuilder.compute_front_wall_local_z(b_spec, 1)
	var pieces: Array[Dictionary] = []

	var lan_opt := _find_opt(LANTERN_OPTIONS, String(ext["lantern_style"]))
	var lan_blk := String(lan_opt["block"])
	var has_wall_lantern := (lan_blk == "lantern_wall_iron")

	# 1. Door + Steps + Awning (recessed_porch already has recessed built-in door & steps!)
	var door_opt := _find_opt(DOOR_OPTIONS, String(ext["door_style"]))
	var is_french := String(door_opt["block"]) == "door_double_glass_french"
	var door_sc := 0.96 if is_french else 1.04
	var door_half_w := (porch_w * 0.5 + 0.06) if porch else (1.29 if is_french else 1.03)
	var awn_opt := _find_opt(AWNING_OPTIONS, String(ext["awning_style"]))
	var awn_blk := String(awn_opt["block"])
	if not porch:
		pieces.append({
			"role": "door",
			"block": String(door_opt["block"]),
			"var": String(door_opt["var"]),
			"pos": Vector3(0.0, plinth_h, fz0),
			"rot_y": 0.0,
			"scale": Vector3.ONE * door_sc,
		})
		pieces.append({
			"role": "steps",
			"block": "stone_steps_2m",
			"var": "default",
			"pos": Vector3(0.0, 0.0, fz0 + 0.62),
			"rot_y": 0.0,
			"scale": Vector3(1.00 if is_french else 0.92, 0.72, 0.62),
		})
		if not awn_blk.is_empty():
			if awn_blk == "porch_awning_2m":
				var p_sx := 1.04 if is_french else 0.98
				door_half_w = maxf(door_half_w, 1.334 * p_sx + 0.04)
				pieces.append({
					"role": "awning",
					"block": awn_blk,
					"var": String(awn_opt["var"]),
					"pos": Vector3(0.0, plinth_h, fz0 + 0.02),
					"rot_y": 0.0,
					"scale": Vector3(p_sx, 1.02, 1.04),
				})
			else:
				# Striped awning strictly bounded over doorway so it never clips flanking bay/shutter windows
				var awn_sx := clampf((door_half_w * 2.04) / 3.24, 0.70, 0.98)
				pieces.append({
					"role": "awning",
					"block": awn_blk,
					"var": String(awn_opt["var"]),
					"pos": Vector3(0.0, plinth_h + 2.98, fz0 + 0.05),
					"rot_y": 0.0,
					"scale": Vector3(awn_sx, 1.00, 1.02),
				})

	# 2. Dynamically spaced 1F & 2F Windows (mathematically guaranteed clear of door, wall lantern, corners & porch!)
	var win_opt := _find_opt(WINDOW_OPTIONS, String(ext["window_style"]))
	var win_blk := String(win_opt["block"])
	var win_var := String(win_opt["var"])
	var win_sc := 0.84 if win_blk == "window_round_rose" else (0.94 if win_blk == "window_bay_oriel" else 1.00)
	var raw_win_half_w := 1.157 if win_blk == "window_bay_oriel" else (0.92 if win_blk == "window_shutters_flowerbox" else (0.815 if win_blk == "window_round_rose" else 0.60))
	var win_y0 := plinth_h + (1.68 if win_blk == "window_bay_oriel" else 1.92)
	var half_door_clear := door_half_w + (0.28 if (has_wall_lantern and awn_blk != "porch_awning_2m") else 0.08)
	var corner_margin := 0.64
	var side_span := (b_w * 0.5 - corner_margin) - half_door_clear
	var win_xs_1f: Array[float] = []
	if side_span >= 2.25:
		# Wide facade (e.g. 5x4): 2 evenly-spaced windows on each flank (4 total!)
		var x_in := half_door_clear + side_span * 0.28
		var x_out := half_door_clear + side_span * 0.78
		win_xs_1f = [-x_out, -x_in, x_in, x_out]
	elif side_span >= 0.45:
		var x_mid := half_door_clear + side_span * 0.52
		win_xs_1f = [-x_mid, x_mid]
	for w_i in range(win_xs_1f.size()):
		var wx: float = win_xs_1f[w_i]
		var avail_in: float = absf(wx) - half_door_clear
		var side_conn := (wx < 0.0 and connect_left) or (wx > 0.0 and connect_right)
		var avail_out: float = (b_w * 0.5 - (0.34 if side_conn else 0.16)) - absf(wx)
		var max_hw: float = minf(avail_in, avail_out)
		if win_xs_1f.size() >= 4:
			var pair_gap: float = absf(win_xs_1f[1] - win_xs_1f[0]) * 0.46
			if w_i == 0 or w_i == 3:
				max_hw = minf(avail_out, pair_gap)
			else:
				max_hw = minf(avail_in, pair_gap)
		var sc_x: float = clampf(max_hw / maxf(raw_win_half_w, 0.35), 0.52, win_sc)
		pieces.append({
			"role": "window_1f",
			"block": win_blk,
			"var": win_var,
			"pos": Vector3(wx, win_y0, fz0),
			"rot_y": 0.0,
			"scale": Vector3(sc_x, win_sc, win_sc),
			"add_flowerbox": bool(ext.get("flowerboxes", true)) and (win_blk != "window_shutters_flowerbox"),
		})

	if floors >= 2:
		var win_y1 := plinth_h + floor_h + 1.84
		var f2_blk := win_blk if win_blk != "window_bay_oriel" else "window_arched_2f"
		var f2_var := win_var if f2_blk == win_blk else "oak_light"
		var f2_sc := 0.84 if f2_blk == "window_round_rose" else 0.96
		var f2_xs: Array[float] = []
		if win_xs_1f.size() >= 4:
			f2_xs = [win_xs_1f[0], 0.0, win_xs_1f[3]]
		elif win_xs_1f.size() >= 2:
			f2_xs = [win_xs_1f[0], win_xs_1f[1]]
			if b_w >= 6.8:
				f2_xs.insert(1, 0.0)
		else:
			f2_xs = [-b_w * 0.28, b_w * 0.28]
		for wx2 in f2_xs:
			pieces.append({
				"role": "window_2f",
				"block": f2_blk,
				"var": f2_var,
				"pos": Vector3(wx2, win_y1, fz1),
				"rot_y": 0.0,
				"scale": Vector3.ONE * f2_sc,
				"add_flowerbox": false,
			})

	# Rear cottage windows so rear (-Z) elevation is rich & cohesive instead of a blank box
	if wing_m != "rear_t":
		var rear_blk := "window_shutters_flowerbox" if win_blk == "window_bay_oriel" else win_blk
		var rear_var := "blue_shutter" if win_blk == "window_bay_oriel" else win_var
		var rear_xs: Array[float] = []
		if b_w >= 6.2:
			rear_xs = [-b_w * 0.24, b_w * 0.24]
		else:
			rear_xs = [0.0]
		for rx_w in rear_xs:
			pieces.append({
				"role": "window_rear",
				"block": rear_blk,
				"var": rear_var,
				"pos": Vector3(rx_w, win_y0, -b_d * 0.5),
				"rot_y": 180.0,
				"scale": Vector3.ONE * minf(win_sc, 0.88),
				"add_flowerbox": false,
			})
		if floors >= 2:
			var rear2_z := -(b_d + (0.28 if jetty_2f else 0.0)) * 0.5
			pieces.append({
				"role": "window_rear_2f",
				"block": rear_blk if rear_blk != "window_shutters_flowerbox" else "window_arched_2f",
				"var": rear_var if rear_blk != "window_shutters_flowerbox" else "oak_light",
				"pos": Vector3(0.0, plinth_h + floor_h + 1.84, rear2_z),
				"rot_y": 180.0,
				"scale": Vector3.ONE * 0.88,
				"add_flowerbox": false,
			})

	var wing_info := OutdoorBuildingBuilder.compute_wing_layout(b_spec)
	for rid in ["left", "right"]:
		if not bp.rooms.get(rid, {}).get("garden_door", false):
			continue
		var sign_x := -1.0 if rid == "left" else 1.0
		var x := sign_x * b_w * 0.5
		var z := 0.0
		if wing_m == rid + "_l":
			x = float(wing_info.cx) + sign_x * float(wing_info.width_m) * 0.5
			z = float(wing_info.cz)
		pieces.append({"role": "garden_door", "block": "door_oak_entry", "var": "default",
			"pos": Vector3(x, plinth_h, z), "rot_y": sign_x * 90.0, "scale": Vector3.ONE * 0.82})
		pieces.append({"role": "garden_steps", "block": "stone_steps_2m", "var": "default",
			"pos": Vector3(x + sign_x * 0.48, 0.0, z), "rot_y": sign_x * 90.0, "scale": Vector3(0.8, 0.72, 0.46)})

	# Wing front window when L-wing exists
	if bool(wing_info.get("active", false)) and String(wing_info.get("mode", "")) in ["left_l", "right_l"]:
		var w_cx := float(wing_info["cx"])
		var w_cz := float(wing_info["cz"])
		var w_d := float(wing_info["depth_m"])
		pieces.append({
			"role": "window_wing",
			"block": "window_shutters_flowerbox" if win_blk == "window_bay_oriel" else win_blk,
			"var": "blue_shutter" if win_blk == "window_bay_oriel" else win_var,
			"pos": Vector3(w_cx, plinth_h + 1.72, w_cz + w_d * 0.5),
			"rot_y": 0.0,
			"scale": Vector3.ONE * 0.86,
			"add_flowerbox": false,
		})

	# 3. Roof-aware Crown (chimney / dormer / spire strictly seated on actual roof plane across all 8 roof types!)
	var crn_opt := _find_opt(CROWN_OPTIONS, String(ext["crown_style"]))
	var crn_blk := String(crn_opt["block"])
	var crn_var := String(crn_opt["var"])
	var eave_y := plinth_h + float(floors) * floor_h
	if crn_blk == "roof_dormer_gable" and roof_t in ["shed", "flat_parapet", "hip_pavilion", "dome_kasbah"]:
		crn_blk = "roof_weathervane_spire"
		crn_var = "verdigris_teal"
	var chimney_pos := Vector3.ZERO
	var has_chimney := false
	if not crn_blk.is_empty():
		var crn_sc := 1.08 if crn_blk == "chimney_stone" else (0.96 if crn_blk == "roof_dormer_gable" else (1.0 if crn_blk == "roof_skylight_glass" else 1.10))
		var crn_place := OutdoorBuildingBuilder.compute_crown_placement(b_spec, crn_blk, crn_sc)
		var crn_pos: Vector3 = crn_place["pos"] as Vector3
		var crn_rot_y: float = float(crn_place["rot_y"])
		var crn_pitch_x: float = float(crn_place.get("pitch_x_deg", 0.0))
		var crn_rot_z: float = float(crn_place.get("rot_z_deg", 0.0))
		if crn_blk == "chimney_stone":
			chimney_pos = crn_pos
			has_chimney = true
		pieces.append({
			"role": "crown",
			"block": crn_blk,
			"var": crn_var,
			"pos": crn_pos,
			"rot_y": crn_rot_y,
			"pitch_x_deg": crn_pitch_x,
			"rot_z_deg": crn_rot_z,
			"scale": Vector3.ONE * crn_sc,
		})

	# 4. Lantern (seated cleanly on porch column or reserved door-jamb pier — zero shutter overlap!)
	var light_pos := Vector3(0.0, plinth_h + 2.20, fz0 + 0.55)
	if lan_blk == "lantern_wall_iron":
		var lx := (porch_w * 0.5 - 0.11) if porch else (door_half_w + 0.14)
		var lz := (fz0 - 0.06) if porch else (fz0 + 0.05)
		if not porch and awn_blk == "porch_awning_2m":
			var p_sx_l := 1.04 if is_french else 0.98
			lx = 1.094 * p_sx_l
			lz = fz0 + 1.02
		pieces.append({
			"role": "lantern",
			"block": lan_blk,
			"var": "default",
			"pos": Vector3(lx, plinth_h + 2.08, lz),
			"rot_y": 0.0,
			"scale": Vector3.ONE * 0.98,
		})
		light_pos = Vector3(lx, plinth_h + 2.04, lz + 0.44)
	elif lan_blk == "lantern_pole_wood":
		var plx := minf(b_w * 0.5 + 0.32, (max_plot_w * 0.5 - 0.38) - group_offset_x)
		if touch_right:
			plx = maxf(door_half_w + 0.42, plx - 0.24)
		var plz := minf(fz0 + 0.68, (max_plot_d * 0.5 - 0.34) - group_offset_z)
		pieces.append({
			"role": "lantern",
			"block": lan_blk,
			"var": "default",
			"pos": Vector3(plx, 0.0, plz),
			"rot_y": -145.0,
			"scale": Vector3.ONE * 1.10,
		})
		light_pos = Vector3(plx - 0.2, 2.35, plz + 0.04)

	# 5. Yard Decor (grounded cleanly inside front-right apron without overhanging into neighbor tiles!)
	var yrd_opt := _find_opt(YARD_DECOR_OPTIONS, String(ext["yard_decor"]))
	var yrd_blk := String(yrd_opt["block"])
	if not yrd_blk.is_empty():
		var yx := b_w * 0.5 - 0.42
		if wing_m == "right_l":
			yx = -b_w * 0.5 + 0.42
		yx = clampf(yx, -(max_plot_w * 0.5 - 0.52) - group_offset_x, (max_plot_w * 0.5 - 0.52) - group_offset_x)
		if touch_right and yx > 0.0:
			yx = maxf(door_half_w + 0.42, yx - 0.24)
		var yz := minf(fz0 + (0.76 if yrd_blk in ["prop_garden_bench", "outdoor_cafe_bistro_set"] else 0.58), (max_plot_d * 0.5 - 0.45) - group_offset_z)
		var ysc := 0.78 if yrd_blk == "outdoor_cafe_bistro_set" else (0.90 if yrd_blk == "prop_garden_bench" else 1.04)
		pieces.append({
			"role": "yard",
			"block": yrd_blk,
			"var": String(yrd_opt["var"]),
			"pos": Vector3(yx, 0.0, yz),
			"rot_y": -16.0 if yx >= 0.0 else 16.0,
			"scale": Vector3.ONE * ysc,
		})

	var mb_x := -b_w * 0.5 - 0.14
	if wing_m == "left_l":
		mb_x = float(wing_info["cx"]) - float(wing_info["width_m"]) * 0.5 + 0.10
	mb_x = clampf(mb_x, -(max_plot_w * 0.5 - 0.36) - group_offset_x, (max_plot_w * 0.5 - 0.36) - group_offset_x)
	if touch_left:
		mb_x = minf(-(door_half_w + 0.36), mb_x + 0.24)
	var mb_z := minf(fz0 + 0.66, (max_plot_d * 0.5 - 0.36) - group_offset_z)
	var mailbox_pos := Vector3(mb_x, 0.0, mb_z)

	return {
		"is_tent": false,
		"footprint_w": fw,
		"footprint_h": fh,
		"b_spec": b_spec,
		"group_offset": Vector3(group_offset_x, 0.0, group_offset_z),
		"front_z": fz0,
		"height_m": eave_y + eff_roof_h + (1.4 if has_chimney else 0.4),
		"pieces": pieces,
		"has_chimney": has_chimney,
		"chimney_pos": chimney_pos,
		"mailbox_pos": mailbox_pos,
		"light_pos": light_pos,
	}


static func build_exterior_preview_node(bp_raw: Dictionary, catalog: ValleyCatalog, adj_ctx: Dictionary = {}, venue_ctx: Dictionary = {}) -> Node3D:
	## Builds a standalone live 3D house preview node using the EXACT same OutdoorBuildingBuilder +
	## catalog piece layout as IsleWorldProps (guarantees Preview == Built == Reloaded!).
	var root := Node3D.new()
	root.name = "HouseExteriorPreview"
	var plan := build_outdoor_render_plan(bp_raw, adj_ctx, venue_ctx)
	if catalog == null:
		return root
	if bool(plan.get("is_tent", false)):
		var tent_inst := _instantiate_preview_piece(catalog, "prop_camp_tent", "default")
		if tent_inst != null:
			tent_inst.scale = Vector3.ONE * 1.24
			root.add_child(tent_inst)
			return root
		var ctx_t := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		ctx_t.add_box(Vector3(3.4, 0.16, 3.0), Vector3(0.0, 0.08, 0.0), "wood_oak")
		ctx_t.add_box(Vector3(3.1, 1.05, 2.7), Vector3(0.0, 0.68, 0.0), "wall_cream")
		ctx_t.add_box(Vector3(2.4, 0.72, 2.72), Vector3(0.0, 1.54, 0.0), "wall_cream")
		ctx_t.add_box(Vector3(1.5, 0.56, 2.74), Vector3(0.0, 2.16, 0.0), "roof_honey_thatch")
		ctx_t.add_box(Vector3(0.65, 0.34, 2.86), Vector3(0.0, 2.58, 0.0), "roof_terracotta")
		ctx_t.add_box(Vector3(0.95, 1.28, 0.12), Vector3(0.0, 0.76, 1.38), "wood_cedar")
		var mi_t := MeshInstance3D.new()
		mi_t.mesh = ctx_t.sts.palette.commit()
		mi_t.material_override = catalog.get_surface_material("palette", "warm", {}, false)
		root.add_child(mi_t)
		return root

	var b_spec := plan["b_spec"] as Dictionary
	var grp := Node3D.new()
	grp.name = "HousePlotPivot"
	grp.position = plan.get("group_offset", Vector3.ZERO) as Vector3
	root.add_child(grp)
	var b_node := OutdoorBuildingBuilder.build_building_node(b_spec, catalog)
	grp.add_child(b_node)
	if String(venue_ctx.get("sign_mount", "none")).strip_edges() != "none":
		OutdoorBuildingBuilder.set_venue_lamp_lit(b_node, bool(venue_ctx.get("lamp_lit", false)), 1.0)
	for pc_v in (plan["pieces"] as Array):
		var pc := pc_v as Dictionary
		var bid := String(pc["block"])
		var var_s := String(pc["var"])
		var inst: Node3D = build_skylight_glass_node(catalog, false) if bid == "roof_skylight_glass" else _instantiate_preview_piece(catalog, bid, var_s)
		if inst != null:
			inst.position = pc["pos"] as Vector3
			inst.rotation_degrees = Vector3(float(pc.get("pitch_x_deg", 0.0)), float(pc["rot_y"]), float(pc.get("rot_z_deg", 0.0)))
			inst.scale = pc["scale"] as Vector3
			grp.add_child(inst)
			if bool(pc.get("add_flowerbox", false)):
				var fb := _build_sill_flowerbox(catalog)
				fb.position = (pc["pos"] as Vector3) + Vector3(0.0, -0.78, 0.14)
				grp.add_child(fb)
	return root


static func build_skylight_glass_node(catalog: ValleyCatalog, is_ghost: bool = false) -> Node3D:
	## Procedural sunlit architectural roof skylight with dark timber/iron curb, cross mullions,
	## translucent cyan skylight glass & subtle warm amber interior glow (zero #000000!).
	var holder := Node3D.new()
	holder.name = "RoofSkylightGlass"
	if catalog == null:
		return holder
	var sw := 1.62
	var sd := 1.14
	var cur_h := 0.14
	var ctx := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
	# Outer curb flashing & frame rails (hollow interior!)
	ctx.add_box(Vector3(sw, cur_h, 0.12), Vector3(0.0, cur_h * 0.5, -sd * 0.5 + 0.06), "wood_dark")
	ctx.add_box(Vector3(sw, cur_h, 0.12), Vector3(0.0, cur_h * 0.5, sd * 0.5 - 0.06), "wood_dark")
	ctx.add_box(Vector3(0.12, cur_h, sd - 0.24), Vector3(-sw * 0.5 + 0.06, cur_h * 0.5, 0.0), "wood_dark")
	ctx.add_box(Vector3(0.12, cur_h, sd - 0.24), Vector3(sw * 0.5 - 0.06, cur_h * 0.5, 0.0), "wood_dark")
	# Slim cross mullions dividing into 6 sunlit panes
	ctx.add_box(Vector3(0.06, cur_h * 0.85, sd - 0.20), Vector3(-sw * 0.16, cur_h * 0.52, 0.0), "wood_dark")
	ctx.add_box(Vector3(0.06, cur_h * 0.85, sd - 0.20), Vector3(sw * 0.16, cur_h * 0.52, 0.0), "wood_dark")
	ctx.add_box(Vector3(sw - 0.20, cur_h * 0.85, 0.06), Vector3(0.0, cur_h * 0.52, 0.0), "wood_dark")
	var mi_f := MeshInstance3D.new()
	mi_f.name = "SkylightFrame"
	mi_f.mesh = ctx.sts.palette.commit()
	mi_f.material_override = catalog.get_surface_material("palette", "warm", {}, is_ghost)
	if is_ghost:
		mi_f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi_f)

	# Warm amber attic glow backing plate (soft evening interior radiance)
	var warm_m := MeshInstance3D.new()
	warm_m.name = "SkylightWarmBacking"
	var wbox := BoxMesh.new()
	wbox.size = Vector3(sw - 0.22, 0.03, sd - 0.22)
	warm_m.mesh = wbox
	warm_m.position = Vector3(0.0, 0.035, 0.0)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color("#FFE2A4")
	wm.emission_enabled = true
	wm.emission = Color("#FFCA72")
	wm.emission_energy_multiplier = 0.34
	wm.roughness = 0.65
	warm_m.material_override = wm
	warm_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(warm_m)

	# Sparkling translucent sunlit glass pane
	var glass_m := MeshInstance3D.new()
	glass_m.name = "SkylightGlassPane"
	var gbox := BoxMesh.new()
	gbox.size = Vector3(sw - 0.18, 0.03, sd - 0.18)
	glass_m.mesh = gbox
	glass_m.position = Vector3(0.0, cur_h - 0.03, 0.0)
	var gm := StandardMaterial3D.new()
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color("#C4EEF4", 0.48)
	gm.emission_enabled = true
	gm.emission = Color("#A8DCE6")
	gm.emission_energy_multiplier = 0.18
	gm.roughness = 0.08
	gm.metallic = 0.06
	glass_m.material_override = gm
	glass_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(glass_m)
	return holder


static func _instantiate_preview_piece(catalog: ValleyCatalog, bid: String, variant: String) -> Node3D:
	if catalog == null or bid.is_empty() or not catalog.has_block(bid):
		return null
	var blk := catalog.get_block(bid)
	var remap: Dictionary = catalog.resolve_variant_remap(bid, variant) if catalog.has_method("resolve_variant_remap") else {}
	var gmode := String(blk.get("glass_mode", "warm"))
	var inst: Node3D = null
	if catalog.is_ugc_procedural(bid):
		var pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, blk, int(blk.get("default_seed", 101)), {}, remap, false)
		inst = pkg.get("node", null) as Node3D
	else:
		var packed := catalog.get_cached_glb_scene(bid)
		if packed != null:
			inst = packed.instantiate() as Node3D
			if inst != null:
				ValleySceneLoader.bind_block_materials_with_catalog(catalog, inst, gmode, remap, false, false)
	return inst


static func _build_sill_flowerbox(catalog: ValleyCatalog) -> Node3D:
	var ctx := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
	ctx.add_box(Vector3(1.06, 0.22, 0.26), Vector3(0.0, 0.0, 0.0), "wood_cedar")
	ctx.add_box(Vector3(0.96, 0.14, 0.20), Vector3(0.0, 0.12, 0.0), "roof_moss_green")
	for fx in [-0.30, 0.0, 0.30]:
		ctx.add_box(Vector3(0.14, 0.12, 0.14), Vector3(fx, 0.20, 0.0), "fabric_coral" if fx != 0.0 else "fabric_ochre")
	var mi := MeshInstance3D.new()
	mi.mesh = ctx.sts.palette.commit()
	mi.material_override = catalog.get_surface_material("palette", "warm", {}, false)
	var holder := Node3D.new()
	holder.add_child(mi)
	return holder


# =============================================================================
# 6. Structural vs Cosmetic Classification, Validation, Conflicts & Quoting
# =============================================================================
static func classify_changes(cur_raw: Dictionary, tgt_raw: Dictionary) -> Dictionary:
	return _classify_changes_normalized(normalize_blueprint(cur_raw), normalize_blueprint(tgt_raw))


static func _classify_changes_normalized(cur: Dictionary, tgt: Dictionary) -> Dictionary:
	var structural_diffs: Array[String] = []
	var cosmetic_diffs: Array[String] = []

	if bool(cur["is_tent"]) != bool(tgt["is_tent"]):
		structural_diffs.append("帐篷建房")
	var cur_fw := int(cur["footprint_w"]); var cur_fh := int(cur["footprint_h"])
	var tgt_fw := int(tgt["footprint_w"]); var tgt_fh := int(tgt["footprint_h"])
	if cur_fw != tgt_fw or cur_fh != tgt_fh:
		structural_diffs.append("占地 %d×%d → %d×%d" % [cur_fw, cur_fh, tgt_fw, tgt_fh])
	if int(cur["floors"]) != int(tgt["floors"]):
		structural_diffs.append("楼层 %d → %d 层" % [int(cur["floors"]), int(tgt["floors"])])
	var tgt_rooms := tgt["rooms"] as Dictionary
	var stair_moved := String(cur["stair_side"]) != String(tgt["stair_side"]) and (tgt_rooms.has("upstairs") or tgt_rooms.has("basement"))
	if stair_moved:
		structural_diffs.append("楼梯位置调整")

	var cur_rooms := cur["rooms"] as Dictionary
	var added_rooms: Array[String] = []
	var removed_rooms: Array[String] = []
	var resized_rooms: Array[String] = []
	var structurally_changed_rooms: Dictionary = {}
	if bool(cur["is_tent"]) != bool(tgt["is_tent"]):
		structurally_changed_rooms["main"] = true
	if stair_moved:
		structurally_changed_rooms["main"] = true
		if tgt_rooms.has("upstairs"):
			structurally_changed_rooms["upstairs"] = true
		if tgt_rooms.has("basement"):
			structurally_changed_rooms["basement"] = true
	var area_delta_m2 := 0.0
	var room_struct_count := 0
	for rid in ROOM_SLOTS:
		var in_c := cur_rooms.has(rid)
		var in_t := tgt_rooms.has(rid)
		var rlbl := String((ROOM_META[rid] as Dictionary)["label"])
		if not in_c and in_t:
			added_rooms.append(rid)
			structurally_changed_rooms[rid] = true
			structural_diffs.append("新增%s" % rlbl)
		elif in_c and not in_t:
			removed_rooms.append(rid)
			structurally_changed_rooms[rid] = true
			structural_diffs.append("拆除%s" % rlbl)
		elif in_c and in_t:
			var cr := cur_rooms[rid] as Dictionary
			var tr := tgt_rooms[rid] as Dictionary
			var cw := float(cr["width_m"]); var cd := float(cr["depth_m"])
			var tw := float(tr["width_m"]); var td := float(tr["depth_m"])
			if not is_equal_approx(cw, tw) or not is_equal_approx(cd, td):
				resized_rooms.append(rid)
				structurally_changed_rooms[rid] = true
				area_delta_m2 += maxf(0.0, (tw * td) - (cw * cd))
				structural_diffs.append("%s %.1f×%.1f → %.1f×%.1fm" % [rlbl, cw, cd, tw, td])
			if cr.get("partition", {}) != tr.get("partition", {}):
				room_struct_count += 1
				structurally_changed_rooms[rid] = true
				structural_diffs.append("%s隔断调整" % rlbl)
			if bool(cr.get("garden_door", false)) != bool(tr.get("garden_door", false)):
				room_struct_count += 1
				structurally_changed_rooms[rid] = true
				structural_diffs.append("%s庭院门调整" % rlbl)
			if cr.get("windows", []) != tr.get("windows", []):
				cosmetic_diffs.append("%s窗户布局" % rlbl)
			if String(cr.get("theme", "")) != String(tr.get("theme", "")) or int(cr.get("floor_pattern", -1)) != int(tr.get("floor_pattern", -1)) or cr.get("finishes", {}) != tr.get("finishes", {}):
				cosmetic_diffs.append("%s室内涂装" % rlbl)

	var conns_changed: bool = (cur.get("connections", []) != tgt.get("connections", []))
	if conns_changed:
		for rid_k in tgt_rooms.keys():
			structurally_changed_rooms[String(rid_k)] = true
		if added_rooms.is_empty() and removed_rooms.is_empty():
			room_struct_count += 1
			structural_diffs.append("房间通路调整")

	var ce := cur["exterior"] as Dictionary
	var te := tgt["exterior"] as Dictionary
	for sk in STRUCTURAL_EXTERIOR_KEYS:
		if ce.get(sk) != te.get(sk):
			room_struct_count += 1
			structural_diffs.append("建筑结构(%s)" % sk)
	for ck in COSMETIC_EXTERIOR_KEYS:
		if ce.get(ck) != te.get(ck):
			cosmetic_diffs.append(ck)

	var kind := "none"
	if not structural_diffs.is_empty():
		kind = "structural"
	elif not cosmetic_diffs.is_empty():
		kind = "cosmetic"

	return {
		"kind": kind,
		"structural_diffs": structural_diffs,
		"cosmetic_diffs": cosmetic_diffs,
		"added_rooms": added_rooms,
		"removed_rooms": removed_rooms,
		"resized_rooms": resized_rooms,
		"structurally_changed_rooms": structurally_changed_rooms,
		"area_delta_m2": area_delta_m2,
		"struct_feature_count": room_struct_count,
		"footprint_tile_delta": maxi(0, (tgt_fw * tgt_fh) - (cur_fw * cur_fh)),
		"floor_delta": maxi(0, int(tgt["floors"]) - int(cur["floors"])),
		"tent_to_house": bool(cur["is_tent"]) and not bool(tgt["is_tent"]),
	}


static func _check_room_graph_connected(bp: Dictionary) -> bool:
	var rooms_d := bp["rooms"] as Dictionary
	if not rooms_d.has("main"):
		return false
	var adj: Dictionary = {}
	for rid in rooms_d.keys():
		adj[rid] = []
	for cv in (bp["connections"] as Array):
		var c := cv as Dictionary
		var a := String(c.get("a", ""))
		var b := String(c.get("b", ""))
		if adj.has(a) and adj.has(b):
			(adj[a] as Array).append(b)
			(adj[b] as Array).append(a)
	var visited := {"main": true}
	var q: Array[String] = ["main"]
	var head := 0
	while head < q.size():
		var u := q[head]
		head += 1
		for v_s in (adj[u] as Array):
			var v := String(v_s)
			if not visited.has(v):
				visited[v] = true
				q.append(v)
	return visited.size() == rooms_d.size()


static func check_outdoor_footprint_site(
	tile_map: IsleTileMapScript,
	origin_cx: int,
	origin_cz: int,
	cur_cx: int,
	cur_cz: int,
	cur_w: int,
	cur_h: int,
	tgt_w: int,
	tgt_h: int,
	allow_clear_wild: bool = true,
	blueprint := {},
	exclude_placement_id: String = "",
	homes_store: Variant = null
) -> Dictionary:
	## Validates whether a `tgt_w x tgt_h` house at `(origin_cx, origin_cz)` fits cleanly on tile_map,
	## allowing overlap with the existing player home footprint `(cur_cx, cur_cz, cur_w, cur_h)` and
	## verified wild clearable foliage ONLY — strictly protecting player-planted flora, crops,
	## water, cliffs, bridges, ramps, plaza, and direction-sensitive neighbor building rules!
	var conflicts: Array[Dictionary] = []
	if tile_map == null:
		return {"ok": true, "origin": [origin_cx, origin_cz], "conflicts": [], "wild_clear_cells": []}
	if origin_cx < 8 or origin_cz < 8 or origin_cx + tgt_w >= IsleTileMapScript.WIDTH - 8 or origin_cz + tgt_h + 2 >= IsleTileMapScript.HEIGHT - 8:
		conflicts.append({"kind": "bounds", "cell": [origin_cx, origin_cz], "label": "超出可建区域边界"})
		return {"ok": false, "origin": [origin_cx, origin_cz], "conflicts": conflicts, "wild_clear_cells": []}

	var cur_rect := Rect2i(cur_cx, cur_cz, cur_w, cur_h)
	var tgt_rect := Rect2i(origin_cx, origin_cz, tgt_w, tgt_h)
	var po := tile_map.get_plaza_origin()
	var plaza_apron := Rect2i(po.x - 1, po.y - 1, 10, 8)
	var site_with_porch := Rect2i(origin_cx, origin_cz, tgt_w, tgt_h + 2)
	if plaza_apron.intersects(site_with_porch):
		conflicts.append({"kind": "plaza", "cell": [po.x, po.y], "label": "与广场前庭重叠"})

	var base_el := tile_map.get_height(origin_cx, origin_cz)

	# P1-1 exact self-exclusion guard: only treat cur_rect as self when cur_cx >= 0 && cur_w/h > 0,
	# and narrow legacy exclusion to the specific placement inside cur_rect so other player houses are NEVER ignored!
	var legacy_ex_player := exclude_placement_id.is_empty() and cur_cx >= 0 and cur_w > 0 and cur_h > 0
	var eff_exclude_pid := exclude_placement_id
	if legacy_ex_player:
		for pk_v in tile_map.placements.keys():
			var pd_v: Variant = tile_map.placements[pk_v]
			if not (pd_v is Dictionary):
				continue
			var pd_d := pd_v as Dictionary
			var pdk := String(pd_d.get("kind", ""))
			if pdk in ["player_tent", "player_house"]:
				var pdr := Rect2i(int(pd_d.get("cx", 0)), int(pd_d.get("cz", 0)), maxi(1, int(pd_d.get("w", 1))), maxi(1, int(pd_d.get("h", 1))))
				if cur_rect.intersects(pdr):
					eff_exclude_pid = String(pd_d.get("id", pk_v))
					break

	# Direction-sensitive neighborhood adjacency, side-door mutual exclusion & -28.5° N/S terrace clearance
	var adj_confs := check_building_adjacency_rules(
		tile_map, tgt_rect, base_el, blueprint, eff_exclude_pid, false, homes_store
	)
	for ac in adj_confs:
		conflicts.append(ac)

	# Rooftop anti-floating guard on relocation / footprint / roof-type / floor change of an existing flat_parapet house
	if cur_cx >= 0 and cur_w > 0 and cur_h > 0:
		var was_flat_rt := tile_map.has_rooftop_surface(cur_cx, cur_cz)
		var cur_rs_rt := tile_map.get_rooftop_surface(cur_cx, cur_cz) if was_flat_rt else {}
		var tgt_ext_chk := blueprint.get("exterior", {}) as Dictionary if (blueprint.get("exterior") is Dictionary) else {}
		var roof_chg_rt := (
			origin_cx != cur_cx
			or origin_cz != cur_cz
			or tgt_w != cur_w
			or tgt_h != cur_h
			or (was_flat_rt and not tgt_ext_chk.is_empty() and String(tgt_ext_chk.get("roof_type", "flat_parapet")) != "flat_parapet")
			or (was_flat_rt and int(blueprint.get("floors", int(cur_rs_rt.get("floors", 1)))) != int(cur_rs_rt.get("floors", 1)))
		)
		if roof_chg_rt and tile_map.has_rooftop_occupants(eff_exclude_pid, Vector2i(cur_cx, cur_cz), cur_w, cur_h):
			conflicts.append({"kind": "rooftop_occupied", "code": "rooftop_has_occupants", "cell": [cur_cx, cur_cz], "label": "请先收起天台上的家具与砌块"})

	var wild_cells: Array[Vector2i] = []

	var rm := _compute_rear_wing_margin(tgt_w, tgt_h, blueprint)
	var rear_depth := int(rm["depth"])
	var rear_left := int(rm["left"])
	for dz in range(-rear_depth, tgt_h):
		var inset := rear_left if dz < 0 else 0
		for dx in range(inset, tgt_w - inset):
			var tx := origin_cx + dx
			var tz := origin_cz + dz
			var in_cur := cur_rect.has_point(Vector2i(tx, tz))
			if tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS:
				conflicts.append({"kind": "terrain", "cell": [tx, tz], "label": "非草地无法扩建"})
				continue
			if tile_map.get_height(tx, tz) != base_el:
				conflicts.append({"kind": "elevation", "cell": [tx, tz], "label": "地势高低不一"})
				continue
			if tile_map.is_bridge_or_abutment_cell(tx, tz) or tile_map.is_ramp_or_approach_cell(tx, tz):
				conflicts.append({"kind": "infra", "cell": [tx, tz], "label": "与桥梁或坡道冲突"})
				continue
			if tile_map.has_any_voxel_block_in_cell(tx, tz):
				conflicts.append({"kind": "voxel", "cell": [tx, tz], "label": "此处已有砌筑方块，请先拆除"})
				continue
			if in_cur:
				continue
			if tile_map.is_gatehouse_cell(tx, tz) or tile_map.is_plaza_curb_clearance_cell(tx, tz):
				conflicts.append({"kind": "plaza", "cell": [tx, tz], "label": "与渡口通道或广场路缘冲突"})
				continue
			var ex := tile_map.get_any_placement_at(tx, tz)
			if not ex.is_empty():
				var ek := String(ex.get("kind", ""))
				var is_self := (not eff_exclude_pid.is_empty() and String(ex.get("id", "")).strip_edges() == eff_exclude_pid.strip_edges()) \
					or (legacy_ex_player and cur_rect.has_point(Vector2i(tx, tz)) and (ek in ["player_tent", "player_house"]))
				if is_self:
					continue
				if dz >= 0 and allow_clear_wild and IsleBuildingSitesScript.is_clearable_wild(ex) and not ex.get("meta", {}).get("locked", false) and not ex.get("meta", {}).get("player_planted", false):
					wild_cells.append(Vector2i(tx, tz))
				else:
					conflicts.append({"kind": "obstacle", "cell": [tx, tz], "item_kind": ek, "label": "新占地有受保护物件/植物"})

	# Only the foundation needs level grass. Navigation allows a tier-one doorstep onto sand.
	# Require the center doorway step itself to be clear/walkable, and keep blocking furniture/fences off the front row.
	var mid_x := origin_cx + int(tgt_w / 2)
	var center_door_ok := false
	for dx_d in range(tgt_w):
		var dtx := origin_cx + dx_d
		var dtz := origin_cz + tgt_h
		if tile_map.is_gatehouse_cell(dtx, dtz):
			conflicts.append({"kind": "plaza", "cell": [dtx, dtz], "label": "门前与渡口通道冲突"})
			continue
		var dex := tile_map.get_any_placement_at(dtx, dtz)
		if not dex.is_empty() and bool(dex.get("blocking", true)):
			var dek := String(dex.get("kind", ""))
			if dek in ["furniture", "fence"]:
				conflicts.append({"kind": "doorway_furniture", "cell": [dtx, dtz], "label": "门前庭院有家具或围栏，请先移开"})
		if dtx != mid_x:
			continue
		if tile_map.has_low_voxel_block_in_cell(dtx, dtz):
			conflicts.append({"kind": "voxel", "cell": [dtx, dtz], "label": "此处已有砌筑方块，请先拆除"})
			continue
		if tile_map.is_bridge_cell(dtx, dtz) or not tile_map.get_ramp_at(dtx, dtz).is_empty():
			continue
		var ground := tile_map.get_ground(dtx, dtz)
		var height := tile_map.get_height(dtx, dtz)
		var level_grass := ground == IsleTileMapScript.Ground.GRASS and height == base_el
		var beach := ground == IsleTileMapScript.Ground.BEACH and base_el == 1 and height == 0
		if not level_grass and not beach:
			continue
		var dex_is_self := (not eff_exclude_pid.is_empty() and String(dex.get("id", "")).strip_edges() == eff_exclude_pid.strip_edges()) \
			or (legacy_ex_player and cur_rect.has_point(Vector2i(dtx, dtz)) and String(dex.get("kind", "")) in ["player_tent", "player_house"])
		if tile_map.get_walkable_land(dtx, dtz) or dex_is_self:
			center_door_ok = true
	if not center_door_ok:
		conflicts.append({"kind": "doorway_blocked", "cell": [mid_x, origin_cz + tgt_h], "label": "正门出口无法通行"})

	return {
		"ok": conflicts.is_empty(),
		"origin": [origin_cx, origin_cz],
		"conflicts": conflicts,
		"wild_clear_cells": wild_cells,
		"rect": [tgt_rect.position.x, tgt_rect.position.y, tgt_rect.size.x, tgt_rect.size.y],
	}


static func validate_and_quote(
	current_bp_raw: Dictionary,
	target_bp_raw: Dictionary,
	base_revision: int,
	current_rooms_items: Dictionary,
	tile_map: IsleTileMapScript,
	cur_origin: Vector2i,
	cur_w: int,
	cur_h: int,
	db: IsleContentDBScript,
	preferred_origin: Vector2i = Vector2i(-999, -999),
	exclude_placement_id: String = "",
	homes_store: Variant = null
) -> Dictionary:
	## Complete validation + conflict analysis + suggested site adjustment + deterministic quote!
	var cur := normalize_blueprint(current_bp_raw)
	var tgt := apply_footprint_room_growth(cur, target_bp_raw)
	var errs: Array[String] = []
	var suggestions: Array[Dictionary] = []

	if bool(tgt["is_tent"]) and not bool(cur["is_tent"]):
		errs.append("cannot_downgrade_house_to_tent")

	# 1. Room-count & area caps vs outdoor footprint tier
	var fw := int(tgt["footprint_w"])
	var fh := int(tgt["footprint_h"])
	var tier := get_footprint_tier(fw, fh)
	var tgt_rooms := tgt["rooms"] as Dictionary
	var g_annex := 0
	var f2_annex := 0
	var g_area := 0.0
	for rid in tgt_rooms.keys():
		var rd := tgt_rooms[rid] as Dictionary
		var fl := int(rd["floor"])
		if fl == 1:
			g_area += float(rd["width_m"]) * float(rd["depth_m"])
			if rid != "main":
				g_annex += 1
		elif fl == 2 and rid != "upstairs":
			f2_annex += 1
	if g_annex > int(tier["max_ground_annexes"]):
		errs.append("exceeds_ground_room_cap")
		suggestions.append({"kind": "upgrade_footprint", "label": "扩大室外占地以容纳更多一楼房间"})
	if f2_annex > int(tier["max_2f_annexes"]):
		errs.append("exceeds_2f_room_cap")
		suggestions.append({"kind": "upgrade_footprint", "label": "扩大室外占地至 4×3 以上以增设二楼侧室"})
	if g_area > float(tier["ground_area_cap_m2"]) + 0.01:
		errs.append("exceeds_ground_area_cap")
		suggestions.append({"kind": "upgrade_footprint", "label": "总面积超出当前占地承载，可扩大室外占地或收窄单间"})
	if not _check_room_graph_connected(tgt):
		errs.append("disconnected_room_graph")

	# 0. Classify changes FIRST on already-normalized blueprints so pure cosmetic quotes stay O(1)!
	var diff := _classify_changes_normalized(cur, tgt)
	var change_kind := String(diff["kind"])
	var changed_rooms: Dictionary = diff.get("structurally_changed_rooms", {}) as Dictionary

	# 2. Outdoor site validation + automatic micro-shift suggestion when anchored origin conflicts
	var use_origin := preferred_origin if preferred_origin.x >= 0 else cur_origin
	var site_chk := {"ok": true, "origin": [use_origin.x, use_origin.y], "conflicts": [], "wild_clear_cells": []}
	var suggested_origin: Array = []
	var needs_site_check: bool = cur_origin.x >= 0 and not bool(tgt["is_tent"]) and (
		tgt.exterior.wing_mode == "rear_t" or change_kind == "structural" or fw != cur_w or fh != cur_h or use_origin != cur_origin
	)
	if needs_site_check:
		site_chk = check_outdoor_footprint_site(tile_map, use_origin.x, use_origin.y, cur_origin.x, cur_origin.y, cur_w, cur_h, fw, fh, true, tgt, exclude_placement_id, homes_store)
		if not bool(site_chk["ok"]):
			# Search nearby 1..3-tile shifts (preserving legacy priority order first) to offer an actionable alternative
			var shift_cands: Array[Vector2i] = [
				Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1),
				Vector2i(1, 0), Vector2i(0, 1), Vector2i(-2, 0), Vector2i(0, -2),
			]
			for radius in range(2, 5):
				for sdz in range(-radius, radius + 1):
					for sdx in range(-radius, radius + 1):
						if maxi( absi(sdx), absi(sdz) ) > 3 or absi(sdx) + absi(sdz) != radius:
							continue
						var cand_v := Vector2i(sdx, sdz)
						if not shift_cands.has(cand_v):
							shift_cands.append(cand_v)
			for sdz2 in range(-3, 4):
				for sdx2 in range(-3, 4):
					if sdx2 == 0 and sdz2 == 0:
						continue
					var cand_v2 := Vector2i(sdx2, sdz2)
					if not shift_cands.has(cand_v2):
						shift_cands.append(cand_v2)
			for sh in shift_cands:
				var sc := cur_origin + sh
				var alt := check_outdoor_footprint_site(tile_map, sc.x, sc.y, cur_origin.x, cur_origin.y, cur_w, cur_h, fw, fh, true, tgt, exclude_placement_id, homes_store)
				if bool(alt["ok"]):
					suggested_origin = [sc.x, sc.y]
					suggestions.append({"kind": "shift_origin", "origin": suggested_origin, "label": "可将宅基微调至 (%d, %d) 避开障碍" % [sc.x, sc.y]})
					break
			errs.append("outdoor_site_conflict")

	# 2b. Party-wall rowhouse mutual exclusion: connected side cannot host garden_door or matching L-wing!
	if tile_map != null and use_origin.x >= 0 and not bool(tgt["is_tent"]):
		var adj_q := compute_building_adjacency(tile_map, exclude_placement_id, use_origin.x, use_origin.y, fw, fh, tgt, homes_store)
		var tgt_ext := tgt["exterior"] as Dictionary
		var wing_q := String(tgt_ext.get("wing_mode", "none"))
		var pw_confs: Array[Dictionary] = []
		if bool(adj_q.get("connect_left", false)):
			if _has_side_garden_door(tgt, "left"):
				pw_confs.append({"kind": "rowhouse_conflict", "cell": [use_origin.x, use_origin.y], "label": "左侧共墙不可开启左室侧院门"})
				suggestions.append({"kind": "disable_garden_door", "room": "left", "label": "关闭左室侧院门或切换为独立挑檐"})
			if wing_q == "left_l":
				pw_confs.append({"kind": "rowhouse_conflict", "cell": [use_origin.x, use_origin.y], "label": "左侧共墙不可伸出左L副翼"})
				suggestions.append({"kind": "clear_wing_mode", "label": "收起左L副翼或切换为独立挑檐"})
		if bool(adj_q.get("connect_right", false)):
			if _has_side_garden_door(tgt, "right"):
				pw_confs.append({"kind": "rowhouse_conflict", "cell": [use_origin.x + fw - 1, use_origin.y], "label": "右侧共墙不可开启右室侧院门"})
				suggestions.append({"kind": "disable_garden_door", "room": "right", "label": "关闭右室侧院门或切换为独立挑檐"})
			if wing_q == "right_l":
				pw_confs.append({"kind": "rowhouse_conflict", "cell": [use_origin.x + fw - 1, use_origin.y], "label": "右侧共墙不可伸出右L副翼"})
				suggestions.append({"kind": "clear_wing_mode", "label": "收起右L副翼或切换为独立挑檐"})
		if not pw_confs.is_empty():
			var sc_arr: Array = (site_chk["conflicts"] as Array).duplicate(true)
			for pwc in pw_confs:
				sc_arr.append(pwc)
			site_chk["conflicts"] = sc_arr
			site_chk["ok"] = false
			if not errs.has("rowhouse_party_wall_conflict"):
				errs.append("rowhouse_party_wall_conflict")

	# 2c. Rooftop anti-floating guard: changing roof away from flat_parapet, changing floors, or resizing/moving
	#     a flat_parapet house while rooftop furniture or vy>=5 rooftop voxel blocks exist is cleanly blocked!
	if tile_map != null and cur_origin.x >= 0 and not bool(cur["is_tent"]):
		var cur_ext_rt := cur["exterior"] as Dictionary
		var tgt_ext_rt := tgt["exterior"] as Dictionary
		var was_flat := String(cur_ext_rt.get("roof_type", "gable")) == "flat_parapet"
		var roof_altered := (
			String(tgt_ext_rt.get("roof_type", "gable")) != "flat_parapet"
			or int(tgt["floors"]) != int(cur["floors"])
			or fw != cur_w
			or fh != cur_h
			or use_origin != cur_origin
		)
		if was_flat and roof_altered and tile_map.has_rooftop_occupants(exclude_placement_id, cur_origin, cur_w, cur_h):
			var sc_rt: Array = (site_chk["conflicts"] as Array).duplicate(true)
			sc_rt.append({"kind": "rooftop_occupied", "code": "rooftop_has_occupants", "cell": [cur_origin.x, cur_origin.y], "label": "请先收起天台上的家具与砌块"})
			site_chk["conflicts"] = sc_rt
			site_chk["ok"] = false
			if not errs.has("rooftop_has_occupants"):
				errs.append("rooftop_has_occupants")

	# 3. Indoor furniture conflict preview (skip O(M^2) mask simulation on structurally unchanged rooms!)
	var displaced_items: Array[Dictionary] = []
	var reanchored_items: Array[Dictionary] = []
	var preserved_count := 0
	for rid_k in current_rooms_items.keys():
		var rid := String(rid_k)
		var items_arr: Array = current_rooms_items[rid_k] as Array if current_rooms_items[rid_k] is Array else []
		if items_arr.is_empty():
			continue
		if not tgt_rooms.has(rid):
			for it_v in items_arr:
				if it_v is Dictionary:
					var itd := it_v as Dictionary
					displaced_items.append({
						"room_id": rid, "uid": String(itd.get("uid", "")), "id": String(itd.get("id", "")),
						"reason": "room_removed", "label": "拆除房间，转入免费临时收纳",
					})
			continue
		if not changed_rooms.has(rid):
			preserved_count += items_arr.size()
			continue
		var t_spec: Dictionary = IsleInteriorSpecsScript.room_spec_from_blueprint(tgt, rid)
		var t_mask: Dictionary = IsleInteriorSpecsScript.build_mask_info(t_spec)
		var sim_placed: Array = []
		var ordered_items: Array = []
		for layer_pass in ["rug", "floor", "wall", "surface"]:
			for it_v in items_arr:
				if not (it_v is Dictionary):
					continue
				var lid := String((it_v as Dictionary).get("id", ""))
				if IsleRoomLayoutScript.get_item_place_layer(lid, db) == layer_pass:
					ordered_items.append(it_v)
		for it_v in ordered_items:
			var it := (it_v as Dictionary).duplicate(true)
			var iid := String(it.get("id", ""))
			var uid := String(it.get("uid", ""))
			var x2 := int(it.get("x2", 0))
			var z2 := int(it.get("z2", 0))
			var rot := posmod(int(it.get("rot", 0)), 360)
			if IsleRoomLayoutScript.get_item_place_layer(iid, db) == "wall":
				var re := IsleRoomLayoutScript.reanchor_detached_wall_item(it, sim_placed, t_mask, t_spec, db)
				if bool(re.get("ok", false)):
					if bool(re.get("changed", false)):
						it["x2"] = int(re["x2"]); it["z2"] = int(re["z2"])
						reanchored_items.append({"room_id": rid, "uid": uid, "id": iid, "x2": int(re["x2"]), "z2": int(re["z2"])})
					sim_placed.append(it)
					preserved_count += 1
				else:
					displaced_items.append({"room_id": rid, "uid": uid, "id": iid, "reason": "wall_conflict", "label": "墙饰冲突，转入免费临时收纳"})
			else:
				var chk := IsleRoomLayoutScript.can_place(sim_placed, t_mask, iid, x2, z2, rot, db, uid)
				if bool(chk.get("ok", false)):
					sim_placed.append(it)
					preserved_count += 1
				else:
					displaced_items.append({
						"room_id": rid, "uid": uid, "id": iid,
						"reason": String(chk.get("reason", "conflict")),
						"label": String(chk.get("label", "位置冲突")) + "，转入免费临时收纳",
					})

	# 4. Quote calculation (G, materials, duration)
	var fee_g := 0
	var mats: Dictionary = {}
	var dur_s := 0

	var add_mat := func(mid: String, q: int) -> void:
		if q > 0:
			mats[mid] = int(mats.get(mid, 0)) + q

	if change_kind == "cosmetic":
		fee_g = mini(COST_COSMETIC_MAX_G, COST_COSMETIC_BASE_G + (diff["cosmetic_diffs"] as Array).size() * COST_COSMETIC_PER_SLOT_G)
		dur_s = 0
	elif change_kind == "structural":
		if bool(diff["tent_to_house"]):
			fee_g += COST_TENT_TO_HOUSE_G
			dur_s += DUR_TENT_TO_HOUSE_SEC
			add_mat.call("wood_normal", 12)
			add_mat.call("wood_soft", 8)
			add_mat.call("stone", 6)
		var fp_d := int(diff["footprint_tile_delta"])
		if fp_d > 0:
			fee_g += fp_d * COST_PER_FOOTPRINT_TILE_G
			dur_s += fp_d * DUR_PER_FOOTPRINT_TILE_SEC
			add_mat.call("wood_hard", fp_d * 4)
			add_mat.call("stone", fp_d * 4)
			add_mat.call("clay", fp_d * 2)
		var fl_d := int(diff["floor_delta"])
		if fl_d > 0:
			fee_g += fl_d * COST_ADD_FLOOR_G
			dur_s += fl_d * DUR_ADD_FLOOR_SEC
			add_mat.call("wood_hard", fl_d * 10)
			add_mat.call("wood_normal", fl_d * 10)
			add_mat.call("stone", fl_d * 8)
			add_mat.call("iron_nugget", fl_d * 4)
		var add_r := (diff["added_rooms"] as Array).size()
		# Do not double-charge upstairs room when already paying floor delta for 2F
		var charged_rooms := add_r - (1 if (fl_d > 0 and (diff["added_rooms"] as Array).has("upstairs")) else 0)
		if charged_rooms > 0:
			fee_g += charged_rooms * COST_ADD_ROOM_G
			dur_s += charged_rooms * DUR_ADD_ROOM_SEC
			add_mat.call("wood_normal", charged_rooms * 8)
			add_mat.call("wood_soft", charged_rooms * 6)
			add_mat.call("clay", charged_rooms * 4)
		# Include baseline tier room growth already paid for by tent_to_house / footprint_tile_delta!
		var included_fp_area := 0.0
		if bool(diff["tent_to_house"]) or fp_d > 0:
			var cur_tier_q := get_footprint_tier(int(cur["footprint_w"]), int(cur["footprint_h"]))
			for r_inc_k in (cur["rooms"] as Dictionary).keys():
				var rid_inc := String(r_inc_k)
				if tgt_rooms.has(rid_inc):
					var c_std := get_tier_default_room_size(cur_tier_q, rid_inc, bool(cur["is_tent"]))
					var t_std := get_tier_default_room_size(tier, rid_inc, false)
					included_fp_area += maxf(0.0, (t_std.x * t_std.y) - (c_std.x * c_std.y))
		var billable_area_m2 := maxf(0.0, float(diff["area_delta_m2"]) - included_fp_area)
		var area_steps := int(ceil(billable_area_m2 / 5.0))
		if area_steps > 0:
			fee_g += area_steps * COST_PER_5M2_AREA_G
			dur_s += area_steps * DUR_PER_5M2_AREA_SEC
			add_mat.call("wood_normal", area_steps * 2)
			add_mat.call("wood_soft", area_steps)
		var sf_cnt := int(diff["struct_feature_count"])
		if sf_cnt > 0:
			fee_g += sf_cnt * COST_STRUCTURAL_FEATURE_G
			dur_s += sf_cnt * DUR_STRUCTURAL_FEATURE_SEC
			add_mat.call("wood_hard", sf_cnt * 3)
			add_mat.call("stone", sf_cnt * 2)
		if not (diff["cosmetic_diffs"] as Array).is_empty():
			fee_g += mini(2000, (diff["cosmetic_diffs"] as Array).size() * 250)
		fee_g = maxi(fee_g, COST_MIN_STRUCTURAL_G)
		dur_s = clampi(maxi(dur_s, DUR_MIN_STRUCTURAL_SEC), DUR_MIN_STRUCTURAL_SEC, DUR_MAX_STRUCTURAL_SEC)

	var disp_uids: Array[String] = []
	for di in displaced_items:
		disp_uids.append("%s:%s" % [String(di["room_id"]), String(di["uid"])])
	disp_uids.sort()

	var quote_payload := {
		"base_rev": base_revision,
		"origin": site_chk["origin"],
		"bp": tgt,
		"fee_bells": fee_g,
		"materials": mats,
		"duration_sec": dur_s,
		"displaced": disp_uids,
	}
	var quote_hash := JSON.stringify(quote_payload, "", true).sha256_text().left(24)

	return {
		"ok": errs.is_empty(),
		"errors": errs,
		"change_kind": change_kind,
		"diff": diff,
		"target_origin": site_chk["origin"],
		"suggested_origin": suggested_origin,
		"site_conflicts": site_chk["conflicts"],
		"wild_clear_count": (site_chk["wild_clear_cells"] as Array).size(),
		"preserved_furniture_count": preserved_count,
		"reanchored_wall_items": reanchored_items,
		"displaced_furniture": displaced_items,
		"suggestions": suggestions,
		"fee_bells": fee_g,
		"min_loan_down_payment": int(ceil(float(fee_g) * 0.30)) if change_kind == "structural" else fee_g,
		"materials": mats,
		"duration_sec": dur_s,
		"quote_hash": quote_hash,
		"normalized_blueprint": tgt,
	}


static func get_storage_tier_for_capacity(cap: int) -> int:
	var best := 0
	for i in range(INDEPENDENT_STORAGE_TIERS.size()):
		if int(INDEPENDENT_STORAGE_TIERS[i]["capacity"]) <= cap:
			best = i
	return best


static func get_next_storage_tier(current_cap: int) -> Dictionary:
	for td in INDEPENDENT_STORAGE_TIERS:
		if int(td["capacity"]) > current_cap:
			return td
	return {}
