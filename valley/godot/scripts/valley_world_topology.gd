extends RefCounted
class_name ValleyWorldTopology
## Scene registry, facade fitting and procedural interiors.
const BUILTIN_SCENES: Array[Dictionary] = [
	{"path": "res://scenes_data/01_outdoor_village.json",             "short": "[1]村",     "title": "MaiValley 聚落"},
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
var formal_scenes: Array[Dictionary] = []
var home_keys: Dictionary = {}
var formal_home_keys: Dictionary = {}
const Rooms = preload("res://scripts/valley_room_generator.gd")
var room_plans: Dictionary = {}
var room_doors: Dictionary = {}
var upper_floors: Dictionary = {} # upper path -> lower path
var stair_targets: Dictionary = {} # both directions

const FORMAL_STARTER_OUTDOOR_PATH: String = "res://starter_world/01_starter_island.json"
const FORMAL_STARTER_COTTAGE_KEY: String = "bldg_starter_cottage"
const FORMAL_STARTER_COTTAGE_PATH: String = "res://starter_world/02_starter_cottage.json"
const FORMAL_STARTER_TENT_KEY: String = "starter_camp_tent_01"
const FORMAL_STARTER_TENT_PATH: String = "res://starter_world/03_starter_tent.json"
const FORMAL_SCENES: Array[Dictionary] = [
	{
		"path": FORMAL_STARTER_OUTDOOR_PATH,
		"short": "主岛",
		"title": "MaiValley",
		"outdoor": true,
	},
	{
		"path": FORMAL_STARTER_COTTAGE_PATH,
		"short": "小屋",
		"title": "晴窗小屋",
		"home_key": FORMAL_STARTER_COTTAGE_KEY,
		"outside_path": FORMAL_STARTER_OUTDOOR_PATH,
	},
]
const FORMAL_HOMES: Dictionary = {
	"bldg_starter_cottage": {
		"outside_path": FORMAL_STARTER_OUTDOOR_PATH,
		"path": FORMAL_STARTER_COTTAGE_PATH,
		"title": "晴窗小屋",
	},
}
const FORMAL_HOME_ORDER: Array[String] = ["bldg_starter_cottage"]


# Four original homes retain their public paths and keyboard slots. Other
# buildings share their source plans, never their live scene or undo stacks.
const Generator = preload("res://scripts/valley_interior_generator.gd")
const HOMES := {
	"bldg_east_wing": {"outside": 0, "plan": 1, "title": "村庄东翼厨房", "original": true},
	"bldg_main_gable": {"outside": 0, "plan": 2, "title": "村庄主屋", "original": true},
	"greenhouse_base_3m": {"outside": 0, "plan": 3, "title": "育苗温室", "original": true},
	"bldg_lavender_patisserie": {"outside": 7, "plan": 8, "title": "薰衣草甜品店", "original": true},
	"bldg_bakery_2f": {"outside": 4, "plan": 1, "title": "小镇面包店"},
	"bldg_herbalist_mansard": {"outside": 4, "plan": 3, "title": "药草铺"},
	"bldg_stone_annex": {"outside": 4, "plan": 2, "title": "石屋书房"},
	"bldg_hillside_teahouse": {"outside": 5, "plan": 3, "title": "山坡茶屋"},
	"bldg_cliff_cottage": {"outside": 6, "plan": 1, "title": "瀑布谷小屋"},
	"bldg_harbor_guildhall": {"outside": 9, "plan": 8, "title": "海港商会"},
}


static func home_path(key: String) -> String:
	if FORMAL_HOMES.has(key):
		return String(FORMAL_HOMES[key]["path"])
	var info: Dictionary = HOMES[key]
	return BUILTIN_SCENES[info.plan].path if info.get("original", false) else "interior://" + key


static func is_formal_scene_path(path: String) -> bool:
	return (
		path.begins_with("res://starter_world/")
		or path.begins_with("interior://starter_")
		or path.begins_with("interior://bldg_starter_cottage")
	)


static func is_dev_scene_path(path: String) -> bool:
	if path.begins_with("res://scenes_data/"):
		return true
	return path.begins_with("interior://") and not is_formal_scene_path(path)


static func get_home_info(key: String) -> Dictionary:
	if FORMAL_HOMES.has(key):
		return FORMAL_HOMES[key]
	if HOMES.has(key):
		return HOMES[key]
	return {}


static func has_home_key(key: String) -> bool:
	return FORMAL_HOMES.has(key) or HOMES.has(key)


static func _read_scene(path: String) -> Dictionary:
	var parser := JSON.new()
	if FileAccess.file_exists(path) and parser.parse(FileAccess.get_file_as_string(path)) == OK and parser.data is Dictionary:
		return parser.data
	return {}


static func _furnish(template: Dictionary, building: Dictionary, door: Dictionary, key: String) -> Dictionary:
	fit_entrance(template.room_spec, building, door)
	var identity := key
	if key.begins_with("ugc_room_"):
		identity = "%s/%s" % [template.room_spec.exit_portal_to, building.get("id", door.get("inst_uid", key))]
	var seed_value := ("mai-valley/interior/v1/" + identity).sha256_text().left(8).hex_to_int()
	var sides: Array = ROOM_LAYOUTS[key].keys() if ROOM_LAYOUTS.has(key) else ["right"]
	var result: Dictionary = Generator.generate(template, building, key, seed_value, sides)
	if result.is_empty():
		return {}
	result["interior_key"] = key
	result["interior_seed"] = seed_value
	result["layout_version"] = 1
	return result


func create_home(path: String, loader: ValleySceneLoader, drafts: Dictionary) -> Dictionary:
	var key: String = home_keys.get(path, "")
	if key.is_empty():
		return {}
	var info: Dictionary = HOMES[key]
	var outside: String = BUILTIN_SCENES[info.outside].path
	var template := _read_scene(BUILTIN_SCENES[info.plan].path)
	if not template.get("room_spec") is Dictionary:
		return {}
	# A direct scene switch and the door/proxy must resolve the same facade.
	var exterior: Dictionary
	if loader.current_scene_path == outside:
		exterior = {"buildings": loader.outdoor_buildings, "blocks": []}
		for rec in loader.spawned_records:
			if rec.data.get("attached_bldg") == key:
				exterior.blocks.append(rec.data)
	elif drafts.has(outside):
		exterior = drafts[outside]
	else:
		exterior = _read_scene(outside)
	var building := {}
	var door := {}
	if not exterior.get("buildings", []) is Array or not exterior.get("blocks", []) is Array:
		return {}
	for item in exterior.get("buildings", []):
		if item is Dictionary and item.get("id") == key:
			building = item
			break
	for item in exterior.get("blocks", []):
		if item is Dictionary and item.get("attached_bldg") == key and item.get("portal_to") == path:
			door = item
			break
	if key == "greenhouse_base_3m":
		building = {"roof_type": "greenhouse", "width_m": 3.0, "depth_m": 3.0}
	template.room_spec.exit_portal_to = outside
	return _furnish(template, building, door, key)


# Each doorway has one child space. Its front mat always returns to the parent.
const ROOM_LAYOUTS := {
	"bldg_east_wing": {"right": "garden"},
	"bldg_main_gable": {"left": "atelier", "back": "music", "right": "tea_study"},
	"greenhouse_base_3m": {"right": "garden"},
	"bldg_bakery_2f": {"left": "tea"},
	"bldg_herbalist_mansard": {"left": "archives"},
	"bldg_stone_annex": {"right": "music"},
	"bldg_hillside_teahouse": {"left": "tea_study"},
	"bldg_cliff_cottage": {"right": "bedroom", "left": "atelier"},
	"bldg_lavender_patisserie": {"right": "atelier"},
	"bldg_harbor_guildhall": {"left": "tea_study"},
}


func _register_rooms(parent: String, key: String, title: String, floor_number: int, layout: Dictionary) -> void:
	var doors := []
	for side in layout:
		var kind: String = layout[side]
		var target := "interior://%s/%d/%s" % [key, floor_number, kind]
		var label: String = Rooms.STYLES[kind][0]
		doors.append({"side": side, "target": target, "name": label})
		var return_side: String = {"left": "right", "right": "left", "back": "front"}[side]
		room_plans[target] = {"key": key, "floor_number": floor_number, "kind": kind, "parent": parent, "return_side": return_side}
		scenes.append({"path": target, "short": label, "title": title + " · " + label, "floor_number": floor_number, "parent": parent})
	room_doors[parent] = doors


func _register_upper(lower: String, key: String, title: String) -> void:
	var upper := "interior://" + key + "/2"
	var kind := "parlor"
	var layout := {"left": "bedroom"}
	match key:
		"bldg_bakery_2f":
			layout["right"] = "dressing"
		"bldg_lavender_patisserie":
			kind = "salon"
			layout = {"left": "tea", "right": "garden"}
		"bldg_harbor_guildhall":
			kind = "office"
			layout = {"right": "archives"}
	var label := title + " · 二楼"
	upper_floors[upper] = lower
	stair_targets[lower] = upper
	stair_targets[upper] = lower
	room_plans[upper] = {"key": key, "floor_number": 2, "kind": kind, "parent": lower, "landing": true}
	scenes.append({"path": upper, "short": Rooms.STYLES[kind][0], "title": label + " · " + Rooms.STYLES[kind][0], "floor_number": 2, "parent": lower})
	_register_rooms(upper, key, label, 2, layout)


func unlock_starter_cottage_2f() -> String:
	## Stage 8 Pillar 3: Dynamically unlocks `interior://bldg_starter_cottage/2` (2F partner loft)
	## when `cottage_2f_loft` project completes, connecting stairs cleanly to 02_starter_cottage.json.
	var lower: String = FORMAL_STARTER_COTTAGE_PATH
	var key: String = FORMAL_STARTER_COTTAGE_KEY
	var upper: String = "interior://" + key + "/2"
	if upper_floors.has(upper):
		return upper
	var label: String = "晴窗小屋 · 二楼阁楼"
	upper_floors[upper] = lower
	stair_targets[lower] = upper
	stair_targets[upper] = lower
	room_plans[upper] = {"key": key, "floor_number": 2, "kind": "bedroom", "parent": lower, "landing": true, "return_side": "front"}
	formal_home_keys[upper] = key
	var exists_fs: bool = false
	for fs in formal_scenes:
		if String(fs.get("path", "")) == upper:
			exists_fs = true
			break
	if not exists_fs:
		formal_scenes.append({
			"path": upper,
			"short": "阁楼",
			"title": label,
			"home_key": key,
			"floor_number": 2,
			"parent": lower,
		})
	var exists_s: bool = false
	for s in scenes:
		if String(s.get("path", "")) == upper:
			exists_s = true
			break
	if not exists_s:
		scenes.append({
			"path": upper,
			"short": "阁楼",
			"title": label,
			"floor_number": 2,
			"parent": lower,
		})
	return upper


func configure_floor(path: String, scene: Dictionary) -> void:
	if not scene.has("room_spec"):
		return
	var room: Dictionary = scene.room_spec
	if room_doors.has(path):
		room["room_doors"] = room_doors[path].duplicate(true)
	elif room_plans.has(path):
		# Rebuild the return route for old saves and direct room selections too.
		var plan: Dictionary = room_plans[path]
		var ret_side: String = String(plan.get("return_side", "front"))
		room["exit_portal_to"] = plan.parent
		room["exit_side"] = ret_side
		if ret_side != "front":
			room["room_doors"] = [{"side": ret_side, "target": plan.parent, "name": get_friendly_title(plan.parent)}]
		else:
			room.erase("room_doors")
	if not stair_targets.has(path):
		return
	var up := upper_floors.has(path)
	scene["floor_number"] = 2 if up else 1
	if not RoomShellBuilder.front_wing(room).has_area():
		var hx := float(room.get("width_m", 16.0)) / 2.0
		room["front_wing"] = {"min_x": -hx, "max_x": hx, "depth_m": 2.6}
	room["stairs"] = {"target": stair_targets[path], "down": up}
	if up:
		room["exit_portal_to"] = stair_targets[path]


func load_all() -> void:
	scenes.clear()
	formal_scenes.clear()
	for bs in BUILTIN_SCENES:
		scenes.append(bs.duplicate(true))
	for fs in FORMAL_SCENES:
		formal_scenes.append(fs.duplicate(true))

	room_plans.clear()
	room_doors.clear()
	upper_floors.clear()
	stair_targets.clear()
	home_keys.clear()
	formal_home_keys.clear()
	for fkey in FORMAL_HOMES:
		formal_home_keys[String(FORMAL_HOMES[fkey]["path"])] = fkey
	for key in HOMES:
		var path := home_path(key)
		home_keys[path] = key
		var info: Dictionary = HOMES[key]
		if info.get("original", false):
			scenes[info.plan]["title"] = info.title
			scenes[info.plan]["interior_key"] = key
		else:
			scenes.append({"path": path, "short": info.title, "title": info.title, "interior_key": key})

	var exteriors := {}
	for key in HOMES:
		var info: Dictionary = HOMES[key]
		_register_rooms(home_path(key), key, info.title, 1, ROOM_LAYOUTS[key])
		if not exteriors.has(info.outside):
			exteriors[info.outside] = _read_scene(BUILTIN_SCENES[info.outside].path)
		for b in exteriors[info.outside].get("buildings", []):
			if b.get("id") == key and int(b.get("floors", 1)) >= 2:
				_register_upper(home_path(key), key, info.title)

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
			var data := _read_scene(full_p)
			var rs_v: Variant = data.get("room_spec", {})
			var exit_to: String = String((rs_v as Dictionary).get("exit_portal_to", "")) if rs_v is Dictionary else ""
			var entry_d := {"path": full_p, "short": label_s, "title": "自建室内#" + num_s}
			if is_formal_scene_path(exit_to):
				formal_scenes.append(entry_d)
			else:
				scenes.append(entry_d)
				if f_item.begins_with("ugc_room_") and data.has("floor_count"):
					_register_ugc_rooms(full_p, f_item.get_basename(), "自建室内#" + num_s, data)


func _register_ugc_rooms(path: String, key: String, title: String, data: Dictionary) -> void:
	var theme: String = data.room_spec.get("theme", "oak_warm")
	var kind := "garden" if theme in ["sage_teal", "butter_moss"] else "atelier"
	_register_rooms(path, key, title, 1, {"right": kind})
	if data.floor_count == 2:
		_register_upper(path, key, title)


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


func find_formal_index_by_path(path: String) -> int:
	for i in range(formal_scenes.size()):
		if String(formal_scenes[i]["path"]) == path:
			return i
	return -1


func is_formal_path(path: String) -> bool:
	return is_formal_scene_path(path) or find_formal_index_by_path(path) >= 0 or path == FORMAL_STARTER_TENT_PATH


func has_scene_path(path: String) -> bool:
	return find_index_by_path(path) >= 0 or find_formal_index_by_path(path) >= 0 or path == FORMAL_STARTER_TENT_PATH


func get_friendly_title(path: String) -> String:
	if path.is_empty():
		return "未绑定"
	if path == FORMAL_STARTER_TENT_PATH:
		return "露营帐篷"
	for fsd in formal_scenes:
		if String(fsd["path"]) == path:
			return String(fsd.get("title", fsd.get("short", path.get_file())))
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


# A template keeps its furnished main rectangle. Fit the entrance in the
# building's local coordinates so rotating the whole facade preserves the plan.
static func fit_entrance(room: Dictionary, building: Dictionary, door: Dictionary) -> void:
	var width := float(room.width_m)
	var hx := width * 0.5
	var bw := maxf(2.0, float(building.get("width_m", 4.0)))
	var bd := maxf(2.0, float(building.get("depth_m", 3.0)))
	var center := 0.0
	if building.get("pos") is Array and building.pos.size() == 3 and door.get("pos") is Array and door.pos.size() == 3:
		var a: Array = building.pos
		var b: Array = door.pos
		var offset := Vector3(float(b[0]) - float(a[0]), 0, float(b[2]) - float(a[2]))
		var local := offset.rotated(Vector3.UP, -deg_to_rad(float(building.get("rot_y", 0.0))))
		center = clampf(local.x / bw, -0.35, 0.35) * width
	center = snappedf(center, 0.05)
	var depth := snappedf(clampf(bd * 0.8, 1.6, 3.5), 0.1)
	var span := clampf(width * 0.46 * bd / bw, 5.0, width)
	var left := center - span * 0.5
	match String(building.get("roof_type", "gable")):
		"shed", "greenhouse":
			# Lean-to wings follow the door side; a greenhouse opens on its sunny side.
			span = width * 0.64
			left = -hx if center < 0.0 else hx - span
		"gambrel", "gable_wide":
			# Wide shopfronts have room for a sales gallery next to the threshold.
			span = width * (0.74 if int(building.get("floors", 1)) >= 2 else 0.62)
			left = center - span * 0.5
			depth = minf(3.5, depth + 0.25)
		"mansard", "hip_pavilion":
			span = width * 0.58
			left = center - span * 0.65
	# An explicit building wing takes precedence over a roof-based estimate.
	var wing := OutdoorBuildingBuilder.compute_wing_layout(building)
	if wing.active:
		span = clampf(width * float(wing.width_m) / bw, 4.2, width * 0.78)
		depth = snappedf(clampf(float(wing.depth_m), 1.6, 3.5), 0.1)
		match wing.mode:
			"left_l":
				span = maxf(span, hx + center + 1.65)
				left = -hx
			"right_l":
				span = maxf(span, hx - center + 1.65)
				left = hx - span
			"rear_t":
				left = -span * 0.5
	if building.get("recessed_porch", false):
		depth = maxf(1.6, depth - float(building.get("porch_depth_m", bd * 0.30)))
	if int(building.get("floors", 1)) >= 2 and span < 7.5:
		span = minf(width, 7.5)
		left = center - span * 0.5
	span = minf(width, span)
	left = clampf(left, -hx, hx - span)
	var right := left + span
	if left + hx < 0.65:
		left = -hx
	if hx - right < 0.65:
		right = hx
	room["door_x"] = clampf(center, left + 1.65, right - 1.65)
	room["front_wing"] = {"min_x": snappedf(left, 0.05), "max_x": snappedf(right, 0.05), "depth_m": depth}


func spawn_linked_interior_for_door(scene_loader: ValleySceneLoader, door_node: Node3D) -> Dictionary:
	if scene_loader.is_indoor_scene or not is_instance_valid(door_node) or not door_node.has_meta("record_ref"):
		return {"ok": false, "msg": "请在室外场景瞄准一扇门扉再派生专属室内房间"}

	var rec: Dictionary = door_node.get_meta("record_ref")
	var d: Dictionary = rec["data"]

	var attached_bldg_id: String = String(d.get("attached_bldg", ""))
	var host: Dictionary = {}
	var ext_theme: String = "timber_cream"
	var ext_w: float = 6.4
	var ext_d: float = 4.2
	for b_spec in scene_loader.outdoor_buildings:
		if String(b_spec.get("id", "")) == attached_bldg_id:
			host = b_spec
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
		"residents_ref": [], "asset_links": [], "blocks": []
	}

	var key := "ugc_room_%02d" % room_num
	new_room_payload = _furnish(new_room_payload, host, d, key)
	if new_room_payload.is_empty():
		return {"ok": false, "msg": "无法生成室内布局"}
	new_room_payload["floor_count"] = clampi(int(host.get("floors", 1)), 1, 2)
	var f: FileAccess = FileAccess.open(new_scene_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "msg": "无法写入新室内场景文件: " + new_scene_path}
	var written := f.store_string(JSON.stringify(new_room_payload, "  ", false) + "\n")
	f.close()
	if not written:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(new_scene_path))
		return {"ok": false, "msg": "写入室内布局失败"}

	# Keep the facade trigger and its attached door in sync. A different
	# destination on a second door remains a separate link.
	if not host.is_empty() and host.get("portal_to", "") == d.get("portal_to", ""):
		var changed := host.duplicate(true)
		changed.portal_to = new_scene_path
		scene_loader.update_selected_outdoor_building(changed)
	scene_loader.bind_portal_target_on_node(door_node, new_scene_path)
	var short_lbl: String = "[新室#%d]" % room_num
	var spawned_entry := {"path": new_scene_path, "short": short_lbl, "title": "自建室内#%d(%s)" % [room_num, in_theme]}
	if is_formal_path(scene_loader.current_scene_path):
		formal_scenes.append(spawned_entry)
	else:
		scenes.append(spawned_entry)
		_register_ugc_rooms(new_scene_path, key, "自建室内#" + str(room_num), new_room_payload)

	return {
		"ok": true,
		"scene_path": new_scene_path,
		"short": short_lbl,
		"msg": "已按建筑主题 [%s] 自动派生专属新房间 %s (%.1f×%.1fm) 并双向绑定大门!" % [in_theme, short_lbl, room_w, room_d]
	}
