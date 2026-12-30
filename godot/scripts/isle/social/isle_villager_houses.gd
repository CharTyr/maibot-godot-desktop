extends RefCounted
class_name IsleVillagerHouses
## Static 10-Theme Differentiated Villager House Specs (Carbon's 10-slot OutdoorBuildingBuilder matrix)
## + Enterable 3D Interior Room Layouts reusing IsleInteriorSpecs & RoomShellBuilder!

const HOUSE_EXTERIOR_MATRIX: Array[Dictionary] = [
	# 01 朝霞 (大姐姐 · 音乐)
	{"theme": "blush_townhouse", "roof_type": "gable", "roof_ramp": "roof_berry_red", "door": "door_oak_entry", "door_var": "berry_door", "awning": "porch_awning_2m", "awning_var": "default", "window": "window_shutters_flowerbox", "window_var": "coral_shutter", "crown": "chimney_stone", "crown_var": "warm_brick", "yard_prop": "prop_flowerpots"},
	# 02 阿奔 (运动 · 健身)
	{"theme": "harbor_navy_inn", "roof_type": "shed", "roof_ramp": "roof_slate_blue", "door": "door_oak_entry", "door_var": "teal_door", "awning": "", "awning_var": "", "window": "window_round_rose", "window_var": "slate_ring", "crown": "roof_weathervane_spire", "crown_var": "default", "yard_prop": "prop_campfire_warm"},
	# 03 麦穗 (普通 · 阅读)
	{"theme": "timber_cream", "roof_type": "gable", "roof_ramp": "roof_terracotta", "door": "door_oak_entry", "door_var": "default", "awning": "porch_awning_2m", "awning_var": "default", "window": "window_shutters_flowerbox", "window_var": "default", "crown": "chimney_stone", "crown_var": "default", "yard_prop": "prop_tea_table"},
	# 04 蜜柑 (元气 · 时尚)
	{"theme": "butter_bakery", "roof_type": "gambrel", "roof_ramp": "roof_honey_thatch", "door": "door_double_glass_french", "door_var": "default", "awning": "awning_striped_cafe_3m", "awning_var": "default", "window": "window_bay_oriel", "window_var": "terracotta_roof", "crown": "roof_dormer_gable", "crown_var": "default", "yard_prop": "outdoor_cafe_bistro_set"},
	# 05 苔丸 (悠闲 · 自然)
	{"theme": "sage_clapboard", "roof_type": "hip_pavilion", "roof_ramp": "roof_moss_green", "door": "door_oak_entry", "door_var": "default", "awning": "porch_awning_2m", "awning_var": "moss_green", "window": "window_shutters_flowerbox", "window_var": "blue_shutter", "crown": "chimney_stone", "crown_var": "default", "yard_prop": "prop_bread_basket"},
	# 06 紫苏 (成熟 · 品茶)
	{"theme": "lavender_patisserie", "roof_type": "mansard", "roof_ramp": "roof_lavender", "door": "door_double_glass_french", "door_var": "default", "awning": "awning_striped_cafe_3m", "awning_var": "lavender_stripe", "window": "window_bay_oriel", "window_var": "lavender_roof", "crown": "roof_dormer_gable", "crown_var": "lavender", "yard_prop": "env_bush_hydrangea"},
	# 07 岩松 (暴躁 · 垂钓)
	{"theme": "stone_cottage", "roof_type": "gable_wide", "roof_ramp": "stone_slate", "door": "door_oak_entry", "door_var": "default", "awning": "porch_awning_2m", "awning_var": "slate_blue", "window": "window_arched_2f", "window_var": "default", "crown": "chimney_stone", "crown_var": "default", "yard_prop": "prop_fish_creel"},
	# 08 琥珀 (自恋 · 音乐艺术)
	{"theme": "red_brick_guild", "roof_type": "mansard", "roof_ramp": "roof_slate_blue", "door": "door_double_glass_french", "door_var": "navy_guild", "awning": "awning_striped_cafe_3m", "awning_var": "navy_stripe", "window": "window_round_rose", "window_var": "terracotta_ring", "crown": "roof_weathervane_spire", "crown_var": "verdigris_teal", "yard_prop": "lantern_pole_wood"},
	# 09 白桦 (普通 · 园艺)
	{"theme": "slate_wing", "roof_type": "gambrel", "roof_ramp": "roof_moss_green", "door": "door_double_glass_french", "door_var": "sage_conservatory", "awning": "porch_awning_2m", "awning_var": "slate_blue", "window": "window_bay_oriel", "window_var": "moss_roof", "crown": "roof_dormer_gable", "crown_var": "slate_blue", "yard_prop": "prop_garden_bed"},
	# 10 砂羽 (大姐姐 · 远行工作台)
	{"theme": "sandstone_kasbah", "roof_type": "flat_parapet", "roof_ramp": "stone_warm", "door": "door_oak_entry", "door_var": "berry_door", "awning": "awning_striped_cafe_3m", "awning_var": "ochre_stripe", "window": "window_arched_2f", "window_var": "oak_light", "crown": "roof_weathervane_spire", "crown_var": "terracotta_cupola", "yard_prop": "prop_flowerpots"},
]


static func get_exterior_style(style_idx: int) -> Dictionary:
	return (HOUSE_EXTERIOR_MATRIX[posmod(style_idx, HOUSE_EXTERIOR_MATRIX.size())] as Dictionary).duplicate(true)


static func build_villager_interior_room_dict(villager_def: Dictionary, ugc_ids: Array = []) -> Dictionary:
	## Produces a cozy 6x6m interior room dictionary compatible with IsleInteriorStage & IsleHome!
	var theme := String(villager_def.get("house_theme", "oak_warm"))
	var base_items: Array = villager_def.get("house_items", ["furn_wooden_table", "furn_wooden_chair", "furn_desk_lamp"]) as Array
	var spots := [Vector2i(-7, -5), Vector2i(3, -5), Vector2i(-7, 2), Vector2i(3, 2), Vector2i(0, -5)]
	var items_out: Array = []
	for i in range(mini(base_items.size(), spots.size())):
		items_out.append({
			"uid": "vf_%d" % i,
			"id": String(base_items[i]),
			"x2": spots[i].x,
			"z2": spots[i].y,
			"rot": 0,
			"variant": "",
			"meta": {},
		})
	# Showcase up to 1 AI-crafted UGC piece right in the villager's cozy home!
	if not ugc_ids.is_empty():
		items_out.append({
			"uid": "vf_ugc_0",
			"id": String(ugc_ids[0]),
			"x2": 0,
			"z2": -2,
			"rot": 0,
			"variant": "",
			"meta": {},
		})
	return {
		"theme": theme,
		"floor_pattern": 0,
		"wallpaper": "warm_plaster",
		"flooring": "oak_plank",
		"items": items_out,
	}
