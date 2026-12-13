extends RefCounted
class_name ValleyWorldTopology
## Mai Valley v3 (r17) · 室内外空间门洞拓扑图谱、多元玩法沙盒注册表与「一键由室外大门自动派生专属新独立室内房间」内核
## 核心职责:
##   1. 打破硬编码固定场景数组限制：统一管理 11 个内置旗舰场景 (含 CS `de_dust2` 3D 像素战术沙盒场景) + 玩家/Agent 动态派生的 user://ugc_scenes/*.json
##   2. 支持对任意室外大门 (door_oak_entry / door_double_glass_french) 一键根据其依附的室外建筑主题与开间尺寸，
##      自动生成匹配护墙板主题、双窗采光、留声机/落地灯/圆桌茶具迎宾联动链与回程出口传送门的全新独立室内房间 JSON，并双向写入 portal_to!

const BUILTIN_SCENES: Array[Dictionary] = [
	{"path": "res://scenes_data/01_outdoor_village.json",             "short": "[1]村",     "title": "晴风夏谷聚落"},
	{"path": "res://scenes_data/02_indoor_parlor_kitchen.json",       "short": "[2]厅",     "title": "暖橡木客厅餐厨"},
	{"path": "res://scenes_data/03_indoor_study_bedroom.json",        "short": "[3]书",     "title": "鼠尾草书房卧室"},
	{"path": "res://scenes_data/04_indoor_atelier_workshop.json",     "short": "[4]坊",     "title": "百草手作工坊"},
	{"path": "res://scenes_data/05_outdoor_town_street.json",         "short": "[5]街",     "title": "双层商业小街"},
	{"path": "res://scenes_data/06_outdoor_autumn_pond_garden.json",  "short": "[6]秋",     "title": "金秋睡莲花坡"},
	{"path": "res://scenes_data/07_outdoor_acnh_waterfall_valley.json","short": "[7]瀑",    "title": "动森双瀑布谷"},
	{"path": "res://scenes_data/08_outdoor_patisserie_plaza.json",    "short": "[8]甜",     "title": "薰衣草甜品街"},
	{"path": "res://scenes_data/09_indoor_conservatory_cafe.json",    "short": "[9]琴",     "title": "紫藤琴房茶室"},
	{"path": "res://scenes_data/10_outdoor_ugc_creator_fair.json",    "short": "[0]市集",   "title": "UGC花鸟市集"},
	{"path": "res://scenes_data/11_outdoor_cs_dust2_tactical.json",   "short": "[D2]沙城2", "title": "CS·炙热沙城2"}
]

var scenes: Array[Dictionary] = []


func load_all() -> void:
	scenes.clear()
	for bs in BUILTIN_SCENES:
		scenes.append(bs.duplicate(true))

	var u_dir: DirAccess = DirAccess.open("user://ugc_scenes")
	if u_dir != null:
		u_dir.list_dir_begin()
		var fn: String = u_dir.get_next()
		var files: Array[String] = []
		while not fn.is_empty():
			if not u_dir.current_is_dir() and fn.ends_with(".json"):
				files.append(fn)
			fn = u_dir.get_next()
		u_dir.list_dir_end()
		files.sort()
		for f_item in files:
			var full_p: String = "user://ugc_scenes/" + f_item
			var num_s: String = f_item.get_basename().replace("ugc_room_", "")
			var label_s: String = "[新室#%s]" % num_s
			scenes.append({"path": full_p, "short": label_s, "title": "自建室内#" + num_s})


func count() -> int:
	return scenes.size()


func get_path_at(idx: int) -> String:
	if scenes.is_empty():
		return BUILTIN_SCENES[0]["path"]
	return String(scenes[posmod(idx, scenes.size())]["path"])


func find_index_by_path(path: String) -> int:
	for i in range(scenes.size()):
		if String(scenes[i]["path"]) == path:
			return i
	return -1


func get_friendly_title(path: String) -> String:
	if path.is_empty():
		return "未绑定"
	for sd in scenes:
		if String(sd["path"]) == path:
			return String(sd.get("title", sd.get("short", path.get_file())))
	return path.get_file().get_basename()


static func _map_exterior_to_interior_theme(ext_theme: String) -> String:
	match ext_theme:
		"harbor_navy_inn":
			return "navy_library"
		"slate_wing", "stone_cottage":
			return "slate_studio"
		"red_brick_guild", "butter_bakery", "sandstone_kasbah":
			return "terracotta_bakery"
		"sage_clapboard":
			return "sage_teal"
		"blush_townhouse", "lavender_patisserie":
			return "blush_walnut"
		_:
			return "oak_warm"


func spawn_linked_interior_for_door(scene_loader: ValleySceneLoader, door_node: Node3D) -> Dictionary:
	if scene_loader.is_indoor_scene or not is_instance_valid(door_node) or not door_node.has_meta("record_ref"):
		return {"ok": false, "msg": "请在室外场景瞄准一扇门扉再派生专属室内房间"}

	var rec: Dictionary = door_node.get_meta("record_ref")
	var d: Dictionary = rec["data"]

	var attached_bldg_id: String = String(d.get("attached_bldg", ""))
	var ext_theme: String = "timber_cream"
	var ext_w: float = 6.4
	var ext_d: float = 4.2
	for b_spec in scene_loader.outdoor_buildings:
		if String(b_spec.get("id", "")) == attached_bldg_id:
			ext_theme = String(b_spec.get("theme", "timber_cream"))
			ext_w = float(b_spec.get("width_m", 6.4))
			ext_d = float(b_spec.get("depth_m", 4.2))
			break

	var room_w: float = snappedf(clampf(ext_w * 2.75, 14.4, 20.4), 0.2)
	var room_d: float = snappedf(clampf(ext_d * 2.55, 10.2, 12.6), 0.2)
	var in_theme: String = _map_exterior_to_interior_theme(ext_theme)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://ugc_scenes"))
	var room_num: int = 1
	while FileAccess.file_exists("user://ugc_scenes/ugc_room_%02d.json" % room_num):
		room_num += 1
	var new_scene_path: String = "user://ugc_scenes/ugc_room_%02d.json" % room_num
	var back_z: float = -room_d * 0.5 + 0.18

	var new_room_payload: Dictionary = {
		"scene_id": "ugc_room_%02d" % room_num,
		"type": "indoor",
		"room_spec": {
			"width_m": room_w,
			"depth_m": room_d,
			"wall_height_m": 5.85,
			"theme": in_theme,
			"door_x": 0.0,
			"exit_portal_to": scene_loader.current_scene_path
		},
		"camera": {
			"target": [0.0, 1.88, 0.20],
			"ortho_height_m": clampf(room_w * 1.02, 15.8, 17.6),
			"pitch": -30.0,
			"yaw": 0.0,
			"max_peek_yaw_deg": 14.0
		},
		"residents_ref": [
			{"sprite": "marina_front.png", "pos": [-1.85, 0.0, 0.85]},
			{"sprite": "clover_front.png", "pos": [2.75, 0.0, 1.45]}
		],
		"asset_links": [
			{
				"id": "lnk_welcome_chair_lamp",
				"label": "on_occupied -> turn_on",
				"source_uid": "armchair_welcome_01",
				"when_signal": "on_occupied",
				"condition": {},
				"target_uid": "floor_lamp_01",
				"do_action": "turn_on"
			},
			{
				"id": "lnk_welcome_chair_gramophone",
				"label": "on_occupied -> start_playing",
				"source_uid": "armchair_welcome_01",
				"when_signal": "on_occupied",
				"condition": {},
				"target_uid": "gramophone_01",
				"do_action": "start_playing"
			},
			{
				"id": "lnk_welcome_chair_teapot",
				"label": "on_occupied -> activate_heat",
				"source_uid": "armchair_welcome_01",
				"when_signal": "on_occupied",
				"condition": {},
				"target_uid": "teapot_welcome_01",
				"do_action": "activate_heat"
			}
		],
		"blocks": [
			{"id": "in_window_curtains_large", "inst_uid": "win_left_01", "pos": [-room_w * 0.27, 3.32, back_z], "rot_y": 0.0},
			{"id": "in_window_curtains_large", "inst_uid": "win_right_01", "pos": [room_w * 0.27, 3.32, back_z], "rot_y": 0.0},
			{"id": "wall_sconce_double_candle", "inst_uid": "sconce_01", "pos": [-1.45, 3.65, back_z], "rot_y": 0.0},
			{"id": "wall_sconce_double_candle", "inst_uid": "sconce_02", "pos": [1.45, 3.65, back_z], "rot_y": 0.0},
			{"id": "in_rug_sage_large", "inst_uid": "rug_01", "pos": [-0.35, 0.01, 0.35], "rot_y": 0.0},
			{"id": "in_armchair_coral", "inst_uid": "armchair_welcome_01", "pos": [-2.35, 0.0, -0.85], "rot_y": 18.0},
			{"id": "in_floor_lamp", "inst_uid": "floor_lamp_01", "pos": [-4.05, 0.0, -1.95], "rot_y": 0.0, "state": {"powered": false, "dim_level": 1.18}},
			{"id": "in_gramophone", "inst_uid": "gramophone_01", "pos": [-5.35, 0.0, back_z + 0.85], "rot_y": 16.0, "state": {"playing": false}},
			{"id": "in_dining_table_round", "inst_uid": "tea_table_01", "pos": [0.45, 0.0, 0.15], "rot_y": 0.0},
			{"id": "prop_teapot_cups", "inst_uid": "teapot_welcome_01", "pos": [0.45, 1.73, 0.15], "rot_y": -12.0, "variant": "coral_pot", "state": {"active_heat": false}},
			{"id": "ugc_bookshelf_curio", "inst_uid": "bookshelf_01", "pos": [3.65, 0.0, back_z + 0.58], "rot_y": 0.0, "ugc_seed": 200 + room_num * 37},
			{"id": "in_planter_tall", "inst_uid": "planter_01", "pos": [5.65, 0.0, back_z + 0.72], "rot_y": 0.0}
		]
	}

	var f: FileAccess = FileAccess.open(new_scene_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "msg": "无法写入新室内场景文件: " + new_scene_path}
	f.store_string(JSON.stringify(new_room_payload, "  ", false) + "\n")
	f.close()

	scene_loader.bind_portal_target_on_node(door_node, new_scene_path)
	var short_lbl: String = "[新室#%d]" % room_num
	scenes.append({"path": new_scene_path, "short": short_lbl, "title": "自建室内#%d(%s)" % [room_num, in_theme]})

	return {
		"ok": true,
		"scene_path": new_scene_path,
		"short": short_lbl,
		"msg": "已按建筑主题 [%s] 自动派生专属新房间 %s (%.1f×%.1fm) 并双向绑定大门!" % [in_theme, short_lbl, room_w, room_d]
	}
