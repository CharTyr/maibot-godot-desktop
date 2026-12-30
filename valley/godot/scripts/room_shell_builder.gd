extends RefCounted
class_name RoomShellBuilder
## Mai Valley v3 (r21) · 多房间分区护墙板/壁纸混刷 + 1:1 像素多分区木地板/方砖混刷 + 全墙位可变开孔动态开窗 3D 采光构建器
## 核心升级 (r21):
##   1. 多功能区地板材质局部混刷 (`spec["floor_zones"]`):
##      支持在同一室内空间内自由划定多达 6 块独立地板工艺分区 (如玄关/开放厨房铺倒角红陶暖石方砖、卧室铺粉胡桃法式人字拼花、主厅铺错缝橡木板)，
##      分区交界处由 `indoor_floor.gdshader` 零额外 Draw Call 自动织入 1:1 像素对齐的胡桃木+黄铜门槛压边条。
##   2. 分段护墙板与壁纸混刷 (`spec["wall_zones"]`):
##      后墙三开间 (`back_left` / `back_center` / `back_right`) 与左右剖切侧墙 (`left` / `right`) 均可独立指定 8 大主题的凹凸框格护墙板与上部壁纸色带，
##      异色墙段交界处自动立起通高实木分界壁柱与梁托牛腿。
##   3. 全墙位 (后墙/左墙/右墙/斜隔断) 动态开窗与程序化可变窗宽实时采光 (`ugc_indoor_daylight_window`):
##      三维丁达尔体积光束与四格十字窗棂阳斑、半球天光漫射 GI 100% 向量化对齐，随窗户增删、移位、伸缩与太阳时刻实时联动!

const Finishes = preload("res://scripts/valley_room_finishes.gd")
const ROOM_THEMES: Array[Dictionary] = [
	{
		"id": "oak_warm",
		"label": "暖橡木客厅",
		"upper_wall": "wall_cream",
		"dado": "wood_oak",
		"floor_a": "wood_oak",
		"floor_b": "wood_cedar",
		"trim": "wood_dark",
		"mat_a": "fabric_ochre",
		"mat_b": "fabric_coral",
		"floor_pattern": 0,
		"wood_primary": "#C99862",
		"wood_secondary": "#B98653",
		"wood_border": "#694C42",
		"wood_inlay": "#E6C490",
		"wood_groove": "#7D513B"
	},
	{
		"id": "sage_teal",
		"label": "鼠尾草青绿书房",
		"upper_wall": "wall_cream",
		"dado": "fabric_teal",
		"floor_a": "wood_drift",
		"floor_b": "wood_oak",
		"trim": "wood_dark",
		"mat_a": "wall_sage",
		"mat_b": "fabric_teal",
		"floor_pattern": 2,
		"wood_primary": "#BDA88E",
		"wood_secondary": "#AE977D",
		"wood_border": "#634B43",
		"wood_inlay": "#E2D1B8",
		"wood_groove": "#6E5B53"
	},
	{
		"id": "butter_moss",
		"label": "奶油苔绿手作坊",
		"upper_wall": "wall_butter",
		"dado": "roof_moss_green",
		"floor_a": "wood_oak",
		"floor_b": "wood_drift",
		"trim": "wood_dark",
		"mat_a": "fabric_cream",
		"mat_b": "fabric_ochre",
		"floor_pattern": 0,
		"wood_primary": "#CFA875",
		"wood_secondary": "#C09764",
		"wood_border": "#6B4E42",
		"wood_inlay": "#EFE0B8",
		"wood_groove": "#7D5640"
	},
	{
		"id": "blush_walnut",
		"label": "暖粉胡桃木卧室",
		"upper_wall": "wall_blush",
		"dado": "wood_cedar",
		"floor_a": "wood_cedar",
		"floor_b": "wood_oak",
		"trim": "wood_dark",
		"mat_a": "fabric_cream",
		"mat_b": "fabric_coral",
		"floor_pattern": 1,
		"wood_primary": "#C28963",
		"wood_secondary": "#B37A55",
		"wood_border": "#5D3E38",
		"wood_inlay": "#E6C09B",
		"wood_groove": "#73473C"
	},
	{
		"id": "slate_studio",
		"label": "灰蓝石板画室",
		"upper_wall": "wall_sky",
		"dado": "stone_slate",
		"floor_a": "wood_drift",
		"floor_b": "stone_warm",
		"trim": "wood_dark",
		"mat_a": "fabric_cream",
		"mat_b": "fabric_navy",
		"floor_pattern": 3,
		"wood_primary": "#BEB9AE",
		"wood_secondary": "#ACA79E",
		"wood_border": "#565B6E",
		"wood_inlay": "#EAE0CB",
		"wood_groove": "#6B6B74"
	},
	{
		"id": "terracotta_bakery",
		"label": "红陶暖砖烘焙茶室",
		"upper_wall": "wall_butter",
		"dado": "terracotta_pot",
		"floor_a": "stone_warm",
		"floor_b": "wood_oak",
		"trim": "wood_dark",
		"mat_a": "fabric_cream",
		"mat_b": "roof_berry_red",
		"floor_pattern": 3,
		"wood_primary": "#CEA180",
		"wood_secondary": "#BF8E6D",
		"wood_border": "#694C42",
		"wood_inlay": "#EAE0CB",
		"wood_groove": "#7E5649"
	},
	{
		"id": "lavender_conservatory",
		"label": "紫藤琴房花厅",
		"upper_wall": "wall_lavender",
		"dado": "wall_sage",
		"floor_a": "wood_drift",
		"floor_b": "wood_oak",
		"trim": "wood_cedar",
		"mat_a": "wall_lavender",
		"mat_b": "roof_lavender",
		"floor_pattern": 1,
		"wood_primary": "#CEB497",
		"wood_secondary": "#BFA385",
		"wood_border": "#735045",
		"wood_inlay": "#ECE0C8",
		"wood_groove": "#7D645A"
	},
	{
		"id": "navy_library",
		"label": "深海胡桃木藏书阁",
		"upper_wall": "wall_cream",
		"dado": "fabric_navy",
		"floor_a": "wood_cedar",
		"floor_b": "wood_dark",
		"trim": "wood_dark",
		"mat_a": "fabric_ochre",
		"mat_b": "fabric_navy",
		"floor_pattern": 2,
		"wood_primary": "#A67656",
		"wood_secondary": "#966749",
		"wood_border": "#4F3839",
		"wood_inlay": "#DFB883",
		"wood_groove": "#583733"
	}
]

const WALL_ZONE_KEYS: Array[String] = ["back_left", "back_center", "back_right", "left", "right"]
const SIDE_DOOR_OPEN_Z0_OFF: float = 0.29
const SIDE_DOOR_OPEN_Z1_OFF: float = 1.74
const SIDE_DOOR_OPEN_Y1: float = 2.24
const MAX_WEB_SHELL_OMNI_LIGHTS: int = 7


static func is_web_or_compat_renderer() -> bool:
	if OS.has_feature("web"):
		return true
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


static func max_shell_omni_lights() -> int:
	return MAX_WEB_SHELL_OMNI_LIGHTS if is_web_or_compat_renderer() else 28


static func enforce_shell_omni_light_budget(shell_root: Node, max_lights: int = -1) -> int:
	if shell_root == null:
		return 0
	var limit: int = max_lights if max_lights >= 0 else max_shell_omni_lights()
	var lights: Array[OmniLight3D] = []
	for lv in shell_root.find_children("*", "OmniLight3D", true, false):
		if lv is OmniLight3D:
			var ol: OmniLight3D = lv as OmniLight3D
			if ol.visible and ol.light_energy > 0.001:
				lights.append(ol)
	if lights.size() <= limit:
		return lights.size()
	lights.sort_custom(func(a: OmniLight3D, b: OmniLight3D) -> bool:
		return (a.light_energy * maxf(a.omni_range, 1.0)) > (b.light_energy * maxf(b.omni_range, 1.0))
	)
	for i in range(limit, lights.size()):
		lights[i].visible = false
	return limit


static func _finite_f(val: Variant, def_v: float, lo: float, hi: float) -> float:
	if val is int or val is float:
		var fv: float = float(val)
		if is_finite(fv):
			return clampf(fv, lo, hi)
	return clampf(def_v, lo, hi)


static func get_theme_by_id(theme_id: String) -> Dictionary:
	for th in ROOM_THEMES:
		if String(th["id"]) == theme_id:
			return th
	return ROOM_THEMES[0]


static func has_theme_id(theme_id: String) -> bool:
	for th in ROOM_THEMES:
		if String(th["id"]) == theme_id:
			return true
	return false


static func get_theme_index_1based(theme_id: String) -> int:
	for i in range(ROOM_THEMES.size()):
		if String(ROOM_THEMES[i]["id"]) == theme_id:
			return i + 1
	return 1


static func floor_pattern_label_zh(pat: int) -> String:
	match pat:
		1:
			return "法式人字拼花"
		2:
			return "书斋席纹拼花"
		3:
			return "倒角暖石方砖"
		4:
			return "双色棋盘"
		5:
			return "菱形嵌花"
		_:
			return "错缝木榫橡木"


static func next_theme_id(cur_id: String) -> String:
	for i in range(ROOM_THEMES.size()):
		if String(ROOM_THEMES[i]["id"]) == cur_id:
			return String(ROOM_THEMES[(i + 1) % ROOM_THEMES.size()]["id"])
	return String(ROOM_THEMES[0]["id"])


static func is_indoor_window_block(block_id: String) -> bool:
	if "daybed" in block_id or "bench" in block_id:
		return false
	return (
		block_id.begins_with("window_")
		or block_id.begins_with("in_window_")
		or block_id.begins_with("ugc_window_")
		or block_id == "ugc_indoor_daylight_window"
		or block_id.begins_with("greenhouse_roof")
		or block_id == "door_double_glass_french"
	)


static func front_wing(spec: Dictionary) -> Rect2:
	if spec.is_empty():
		return Rect2()
	var fw_v: Variant = spec.get("front_wing", null)
	if not (fw_v is Dictionary):
		return Rect2()
	var fw: Dictionary = fw_v
	if fw.is_empty() or not fw.has("min_x") or not fw.has("max_x") or not fw.has("depth_m"):
		return Rect2()
	var min_v: Variant = fw["min_x"]
	var max_v: Variant = fw["max_x"]
	var dep_v: Variant = fw["depth_m"]
	if not ((min_v is int or min_v is float) and (max_v is int or max_v is float) and (dep_v is int or dep_v is float)):
		return Rect2()
	var width_x: float = clampf(float(spec.get("width_m", 16.0)), 6.0, 32.0)
	var depth_z: float = clampf(float(spec.get("depth_m", 10.5)), 5.0, 24.0)
	var hx: float = width_x * 0.5
	var hz: float = depth_z * 0.5
	var raw_min_x: float = float(min_v)
	var raw_max_x: float = float(max_v)
	var raw_depth: float = float(dep_v)
	if is_nan(raw_min_x) or is_inf(raw_min_x) or is_nan(raw_max_x) or is_inf(raw_max_x) or is_nan(raw_depth) or is_inf(raw_depth):
		return Rect2()
	if raw_depth < 0.5:
		return Rect2()
	var min_x: float = clampf(raw_min_x, -hx, hx)
	var max_x: float = clampf(raw_max_x, -hx, hx)
	if absf(min_x - (-hx)) < 0.02:
		min_x = -hx
	if absf(max_x - hx) < 0.02:
		max_x = hx
	var wing_w: float = max_x - min_x
	if wing_w < 3.2 - 0.001:
		return Rect2()
	var wing_d: float = clampf(raw_depth, 0.5, 6.0)
	return Rect2(Vector2(min_x, hz), Vector2(wing_w, wing_d))


static func front_z(spec: Dictionary) -> float:
	var depth_z: float = clampf(float(spec.get("depth_m", 10.5)), 5.0, 24.0)
	var hz: float = depth_z * 0.5
	var fw: Rect2 = front_wing(spec)
	if fw.has_area():
		return hz + fw.size.y
	return hz


static func entrance_x(spec: Dictionary) -> float:
	var fw: Rect2 = front_wing(spec)
	var width_x: float = clampf(float(spec.get("width_m", 16.0)), 6.0, 32.0)
	if fw.has_area():
		var d_min: float = fw.position.x + 1.6
		var d_max: float = fw.end.x - 1.6
		var fallback_cx: float = (fw.position.x + fw.end.x) * 0.5
		var raw_dx: float = float(spec.get("door_x", fallback_cx))
		if d_min <= d_max:
			return clampf(raw_dx, d_min, d_max)
		return fallback_cx
	return clampf(float(spec.get("door_x", 0.0)), -width_x * 0.35, width_x * 0.35)


static func doors(spec: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if spec.get("room_doors") is Array:
		var arr: Array = spec["room_doors"]
		for d in arr:
			if d is Dictionary and (d as Dictionary).get("side") in ["left", "right", "back"] and (d as Dictionary).get("target") is String:
				result.append(d as Dictionary)
	return result


static func has_front_exit(spec: Dictionary) -> bool:
	var stairs_v: Variant = spec.get("stairs")
	var wants_front: bool = bool(spec.get("front_exit", String(spec.get("exit_side", "front")) == "front"))
	return wants_front and not (stairs_v is Dictionary and bool((stairs_v as Dictionary).get("down", false)))


static func room_door_center_for(spec: Dictionary, door: Dictionary) -> Vector3:
	var side: String = String(door.get("side", "left"))
	var width_x: float = clampf(float(spec.get("width_m", 16.0)), 6.0, 32.0)
	var depth_z: float = clampf(float(spec.get("depth_m", 10.5)), 5.0, 24.0)
	if side == "back":
		return Vector3(float(door.get("x", 0.0)), 0.0, -depth_z * 0.5 + 0.24)
	var x: float = (width_x * 0.5 + 1.14) * (-1.0 if side == "left" else 1.0)
	return Vector3(x, 0.0, float(door.get("z", 0.35)))


static func room_door_foot_for(spec: Dictionary, door: Dictionary) -> Vector3:
	var side: String = String(door.get("side", "left"))
	var p: Vector3 = room_door_center_for(spec, door)
	if side == "back":
		return p + Vector3.BACK * 1.02
	return Vector3(p.x - signf(p.x) * 2.16, 0.0, p.z + 0.76)


static func room_door_center(spec: Dictionary, side: String) -> Vector3:
	for door in doors(spec):
		if String(door.get("side", "")) == side:
			return room_door_center_for(spec, door)
	return room_door_center_for(spec, {"side": side, "z": 0.35})


static func room_door_foot(spec: Dictionary, side: String) -> Vector3:
	for door in doors(spec):
		if String(door.get("side", "")) == side:
			return room_door_foot_for(spec, door)
	return room_door_foot_for(spec, {"side": side, "z": 0.35})


static func side_door_openings_z(spec: Dictionary, side: String) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for door in doors(spec):
		if String(door.get("side", "")) == side:
			var p: Vector3 = room_door_center_for(spec, door)
			out.append(Vector2(p.z + SIDE_DOOR_OPEN_Z0_OFF, p.z + SIDE_DOOR_OPEN_Z1_OFF))
	out.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	return out


static func side_door_opening_z(spec: Dictionary, side: String) -> Vector2:
	var openings: Array[Vector2] = side_door_openings_z(spec, side)
	if not openings.is_empty():
		return openings[0]
	var p: Vector3 = room_door_center(spec, side)
	return Vector2(p.z + SIDE_DOOR_OPEN_Z0_OFF, p.z + SIDE_DOOR_OPEN_Z1_OFF)


static func _add_room_doors(st: SurfaceTool, root: Node3D, spec: Dictionary, catalog: ValleyCatalog, th: Dictionary) -> void:
	var trim: Vector2 = catalog.get_ramp_uv(String(th["trim"]))
	var wood: Vector2 = catalog.get_ramp_uv(String(th["floor_a"]))
	var lining: Vector2 = catalog.get_ramp_uv("wood_dark")
	var carpet: Vector2 = catalog.get_ramp_uv("fabric_teal")
	var gold: Vector2 = catalog.get_ramp_uv("fabric_ochre")
	var light: Vector2 = catalog.get_ramp_uv("wall_butter")
	var all_doors: Array[Dictionary] = doors(spec)
	var side_counts: Dictionary = {}
	for d_cnt in all_doors:
		var sk_cnt: String = String(d_cnt["side"])
		side_counts[sk_cnt] = int(side_counts.get(sk_cnt, 0)) + 1
	for door in all_doors:
		var d_side: String = String(door["side"])
		var d_target: String = String(door["target"])
		var p: Vector3 = room_door_center_for(spec, door)
		var back: bool = (d_side == "back")
		var side: float = signf(p.x)
		# A short side passage projects beyond the cutaway. Its trigger is outside
		# the furnishing footprint so the player can always click through.
		if not back:
			_st_add_box(st, Vector3(2.64, 0.38, 2.36), p + Vector3(0.0, -0.21, 0.74), trim)
			_st_add_box(st, Vector3(1.20, 0.075, 1.36), p + Vector3(-side * 1.46, 0.062, 0.99), carpet)
			_st_add_box(st, Vector3(2.52, 0.12, 2.05), p + Vector3(0.0, -0.03, 0.78), wood)
			_st_add_box(st, Vector3(0.25, 0.56, 2.06), p + Vector3(side * 1.17, 0.28, 0.82), trim)
			_st_add_box(st, Vector3(0.30, 0.09, 2.08), p + Vector3(side * 1.17, 0.59, 0.82), wood)
		_st_add_box(st, Vector3(2.30, 3.55, 0.34), p + Vector3(0.0, 1.775, 0.04), trim)
		_st_add_box(st, Vector3(1.86, 2.94, 0.10), p + Vector3(0.0, 1.47, 0.24), lining)
		for s in [-1.0, 1.0]:
			_st_add_box(st, Vector3(0.23, 3.12, 0.27), p + Vector3(s * 1.00, 1.56, 0.31), wood)
			_st_add_box(st, Vector3(0.34, 0.35, 0.32), p + Vector3(s * 1.00, 0.175, 0.32), trim)
			_st_add_box(st, Vector3(0.38, 0.16, 0.35), p + Vector3(s * 0.97, 2.66, 0.31), gold)
			_st_add_box(st, Vector3(0.42, 0.15, 0.20), p + Vector3(s * 0.80, 2.84, 0.30), wood, -s * 0.67)
		_st_add_box(st, Vector3(2.56, 0.22, 0.62), p + Vector3(0.0, 3.51, 0.14), trim)
		_st_add_box(st, Vector3(2.25, 0.15, 0.29), p + Vector3(0.0, 3.05, 0.345), wood)
		_st_add_box(st, Vector3(1.70, 0.24, 0.15), p + Vector3(0.0, 3.26, 0.24), light)
		for x in [-0.53, 0.0, 0.53]:
			_st_add_box(st, Vector3(0.09, 0.26, 0.18), p + Vector3(x, 3.26, 0.28), trim)
		_st_add_box(st, Vector3(1.70, 0.075, 1.42), p + Vector3(0.0, 0.065, 0.99), carpet)
		_st_add_box(st, Vector3(1.70, 0.035, 0.12), p + Vector3(0.0, 0.12, 1.58), gold)
		for i in range(3):
			_st_add_box(st, Vector3(1.62, 0.08, 0.12), p + Vector3(0.0, 0.24 + float(i) * 0.14, 0.62 - float(i) * 0.12), wood)
		var uid: String = ("room_door_%s_%s" % [d_side, d_target]) if int(side_counts.get(d_side, 1)) > 1 else ("room_door_" + d_side)
		_add_collider(root, uid, Vector3(2.34, 3.65, 1.85), p + Vector3(0.0, 1.8, 0.81),
			ValleyPhysicsContract.LAYER_PORTAL_TRIGGER, {"portal_to": d_target, "bldg_id": uid})


# The same landing drives the treads, physics, placement and resident routing.
static func stair_rect(spec: Dictionary) -> Rect2:
	if not (spec.get("stairs") is Dictionary):
		return Rect2()
	var stairs_d: Dictionary = spec["stairs"]
	if stairs_d.get("rect") is Rect2 and (stairs_d["rect"] as Rect2).has_area():
		return stairs_d["rect"] as Rect2
	var wing: Rect2 = front_wing(spec)
	var door: float = entrance_x(spec)
	var left: float = snappedf(door - wing.position.x, 0.001)
	var right: float = snappedf(wing.end.x - door, 0.001)
	var span: float = minf(4.05, maxf(left, right) - 1.78)
	if not wing.has_area() or span <= 0.0:
		return Rect2()
	var depth: float = minf(1.65, wing.size.y * 0.85)
	return Rect2(door + (1.55 if right >= left else -1.55 - span), wing.get_center().y - depth / 2.0, span, depth)


static func stair_foot(spec: Dictionary) -> Vector3:
	var rect: Rect2 = stair_rect(spec)
	var mid: Vector2 = rect.get_center()
	var stairs_d: Dictionary = spec.get("stairs", {}) as Dictionary
	if stairs_d.get("rect") is Rect2:
		var dir_v: float = float(stairs_d.get("dir", 1.0))
		if absf(dir_v) < 0.1:
			dir_v = 1.0
		return Vector3(mid.x - dir_v * (rect.size.x * 0.5 + 0.55), 0.0, rect.end.y + 0.35)
	var door: float = entrance_x(spec)
	return Vector3(door + signf(mid.x - door) * 0.82, 0.0, mid.y)


static func _add_stairs(st: SurfaceTool, root: Node3D, spec: Dictionary, catalog: ValleyCatalog, th: Dictionary) -> void:
	var rect: Rect2 = stair_rect(spec)
	if not rect.has_area():
		return
	var stairs_d: Dictionary = spec["stairs"]
	var custom_rect: bool = stairs_d.get("rect") is Rect2
	var down: bool = bool(stairs_d.get("down", false))
	var trim: Vector2 = catalog.get_ramp_uv(String(th["trim"]))
	var wood: Vector2 = catalog.get_ramp_uv(String(th["floor_a"]))
	var light: Vector2 = catalog.get_ramp_uv(String(th["upper_wall"]))
	var runner: Vector2 = catalog.get_ramp_uv(String(th["mat_a"]))
	var mid: Vector3 = Vector3(rect.get_center().x, 0.0, rect.get_center().y)
	var dir: float = float(stairs_d.get("dir", signf(mid.x - entrance_x(spec))))
	if absf(dir) < 0.1:
		dir = 1.0
	var count: int = clampi(roundi(rect.size.x / 0.425), 4, 10)
	var run: float = rect.size.x / float(count)
	var rise: float = 0.23 if not down else -0.045
	var width: float = rect.size.y
	var h: float = 0.24 + absf(rise) * float(count)
	var start: float = mid.x - dir * rect.size.x * 0.5
	var tread_h: float = 0.042 if down else 0.09
	var tread_run: float = run if down else (run + 0.04)
	for i in count:
		var x: float = start + dir * (float(i) + 0.5) * run
		var y: float = (h + rise * float(i) if down else rise * float(i + 1))
		var top: Vector3 = Vector3(x, y, mid.z)
		var tread_bot: float = y - tread_h * 0.5
		if tread_bot > 0.01:
			_st_add_box(st, Vector3(run - 0.004, tread_bot, width), Vector3(x, tread_bot * 0.5, mid.z), trim)
		_st_add_box(st, Vector3(tread_run, tread_h, width + 0.07), top, wood)
		var tread_top: float = y + tread_h * 0.5
		_st_add_box(st, Vector3(run - 0.06, 0.032, width * 0.58), Vector3(x + dir * 0.025, tread_top + 0.016, mid.z), runner if not down else trim)
		_st_add_box(st, Vector3(0.052, 0.032, width), Vector3(x - dir * run * 0.43, tread_top + 0.016, mid.z), light)
		var post: Vector3 = top - Vector3.BACK * width * 0.47
		var post_y0: float = tread_top + 0.002
		var post_h_eff: float = maxf(0.10, (y + 0.88) - post_y0)
		_st_add_box(st, Vector3(0.10, post_h_eff, 0.10), Vector3(post.x, post_y0 + post_h_eff * 0.5, post.z), trim)
		_st_add_box(st, Vector3(Vector2(run, rise).length() + 0.02, 0.12, 0.14), Vector3(post.x, y + 0.88, post.z + (0.004 if (i % 2 == 1) else 0.0)), wood, atan2(dir * rise, run))
		if i == 0 or i == count - 1:
			_st_add_box(st, Vector3(0.23, 1.04, 0.23), Vector3(post.x, y + 0.52, post.z), trim)
			_st_add_box(st, Vector3(0.29, 0.17, 0.29), Vector3(post.x, y + 1.05, post.z), light)
	# Direction plaque on the near stringer, legible at native pixel scale.
	var sign_pos: Vector3 = Vector3(mid.x + dir * rect.size.x * (0.0 if down else 0.23), 0.80, mid.z + width * 0.5 + 0.085)
	_st_add_box(st, Vector3(0.18, 0.7, 0.12), Vector3(sign_pos.x, 0.35, sign_pos.z), trim)
	_st_add_box(st, Vector3(1.00, 1.05, 0.13), sign_pos, trim)
	_st_add_box(st, Vector3(0.85, 0.90, 0.06), sign_pos + Vector3.BACK * 0.09, catalog.get_ramp_uv("fabric_teal"))
	var arrow_dir: float = -1.0 if down else 1.0
	var ivory: Vector2 = catalog.get_ramp_uv("wall_cream")
	_st_add_box(st, Vector3(0.14, 0.67, 0.036), sign_pos + Vector3.BACK * 0.138, ivory)
	for i in range(1, 3):
		for side in [-1.0, 1.0]:
			var offset: Vector3 = Vector3(side * float(i) * 0.12, arrow_dir * (0.28 - float(i) * 0.12), 0.162)
			_st_add_box(st, Vector3(0.12, 0.14, 0.032), sign_pos + offset, ivory)
	# In cutaway view the second floor has a balustrade instead of an exterior exit (when stairs are in the front wing).
	if down and not custom_rect:
		_st_add_box(st, Vector3(2.55, 0.6, 0.27), Vector3(entrance_x(spec), 0.3, front_z(spec) + 0.16), trim)
		_add_collider(root, "LandingRail", Vector3(2.6, 1.5, 0.27), Vector3(entrance_x(spec), 0.75, front_z(spec) + 0.16), 1, {})
	_add_collider(root, "StairBody", Vector3(rect.size.x, h, width), mid + Vector3.UP * h * 0.5, 1, {"surface_kind": "stairs"})
	_add_collider(root, "FloorStairs", Vector3(rect.size.x, h + 0.80, width + 0.30), mid + Vector3.UP * (h + 0.80) * 0.5 + Vector3.BACK * 0.15,
		ValleyPhysicsContract.LAYER_PORTAL_TRIGGER, {"portal_to": String(stairs_d.get("target", "")), "bldg_id": "floor_stairs"})


static func _clamp_floor_zone_rect(
	raw_x0: float,
	raw_x1: float,
	raw_z0: float,
	raw_z1: float,
	hx: float,
	hz: float,
	fw: Rect2
) -> Array[float]:
	var x0: float = minf(raw_x0, raw_x1)
	var x1: float = maxf(raw_x0, raw_x1)
	var z0: float = minf(raw_z0, raw_z1)
	var z1: float = maxf(raw_z0, raw_z1)
	var has_wing: bool = fw.has_area()
	var max_z_bound: float = (hz + fw.size.y) if has_wing else hz
	x0 = clampf(snappedf(x0, 0.25), -hx, hx)
	x1 = clampf(snappedf(x1, 0.25), -hx, hx)
	z0 = clampf(snappedf(z0, 0.25), -hz, max_z_bound)
	z1 = clampf(snappedf(z1, 0.25), -hz, max_z_bound)
	if has_wing and z1 > hz + 0.01:
		if z0 >= hz - 0.01:
			x0 = clampf(x0, fw.position.x, fw.end.x)
			x1 = clampf(x1, fw.position.x, fw.end.x)
		elif x1 <= fw.position.x + 0.01 or x0 >= fw.end.x - 0.01:
			z1 = minf(z1, hz)
	return [x0, x1, z0, z1]


static func normalize_floor_zones(spec: Dictionary) -> Array[Dictionary]:
	var width_x: float = clampf(float(spec.get("width_m", 16.0)), 6.0, 32.0)
	var depth_z: float = clampf(float(spec.get("depth_m", 10.5)), 5.0, 24.0)
	var hx: float = width_x * 0.5
	var hz: float = depth_z * 0.5
	var fw: Rect2 = front_wing(spec)
	var raw_arr: Variant = spec.get("floor_zones", [])
	var out: Array[Dictionary] = []
	if not (raw_arr is Array):
		return out
	for zv in raw_arr:
		if not (zv is Dictionary):
			continue
		var zd: Dictionary = zv
		var th_id: String = String(zd.get("theme", "terracotta_bakery"))
		if not has_theme_id(th_id):
			th_id = "terracotta_bakery"
		var min_x: float = 0.0
		var max_x: float = 0.0
		var min_z: float = 0.0
		var max_z: float = 0.0
		if zd.has("rect") and zd["rect"] is Array and (zd["rect"] as Array).size() >= 4:
			var ra: Array = zd["rect"]
			var rx: float = float(ra[0])
			var rz: float = float(ra[1])
			var rw: float = maxf(float(ra[2]), 0.5)
			var rd: float = maxf(float(ra[3]), 0.5)
			min_x = rx
			max_x = rx + rw
			min_z = rz
			max_z = rz + rd
		else:
			min_x = float(zd.get("min_x", -2.0))
			max_x = float(zd.get("max_x", 2.0))
			min_z = float(zd.get("min_z", -2.0))
			max_z = float(zd.get("max_z", 2.0))
		var clamped: Array[float] = _clamp_floor_zone_rect(min_x, max_x, min_z, max_z, hx, hz, fw)
		min_x = clamped[0]
		max_x = clamped[1]
		min_z = clamped[2]
		max_z = clamped[3]
		if (max_x - min_x) >= 0.24 and (max_z - min_z) >= 0.24:
			out.append({
				"min_x": min_x,
				"max_x": max_x,
				"min_z": min_z,
				"max_z": max_z,
				"theme": th_id
			})
	return out


static func _subtract_rect_from_zone(z: Dictionary, ex0: float, ex1: float, ez0: float, ez1: float) -> Array[Dictionary]:
	var zx0: float = float(z["min_x"])
	var zx1: float = float(z["max_x"])
	var zz0: float = float(z["min_z"])
	var zz1: float = float(z["max_z"])
	var th_id: String = String(z["theme"])
	if zx1 <= ex0 + 0.01 or zx0 >= ex1 - 0.01 or zz1 <= ez0 + 0.01 or zz0 >= ez1 - 0.01:
		return [z]
	var ix0: float = maxf(zx0, ex0)
	var ix1: float = minf(zx1, ex1)
	var iz0: float = maxf(zz0, ez0)
	var iz1: float = minf(zz1, ez1)
	var pieces: Array[Dictionary] = []
	if (ix0 - zx0) >= 0.24:
		pieces.append({"min_x": zx0, "max_x": ix0, "min_z": zz0, "max_z": zz1, "theme": th_id})
	if (zx1 - ix1) >= 0.24:
		pieces.append({"min_x": ix1, "max_x": zx1, "min_z": zz0, "max_z": zz1, "theme": th_id})
	if (iz0 - zz0) >= 0.24 and (ix1 - ix0) >= 0.24:
		pieces.append({"min_x": ix0, "max_x": ix1, "min_z": zz0, "max_z": iz0, "theme": th_id})
	if (zz1 - iz1) >= 0.24 and (ix1 - ix0) >= 0.24:
		pieces.append({"min_x": ix0, "max_x": ix1, "min_z": iz1, "max_z": zz1, "theme": th_id})
	return pieces


static func coalesce_and_apply_floor_zone(
	spec: Dictionary,
	min_x: float,
	max_x: float,
	min_z: float,
	max_z: float,
	theme_id: String
) -> Dictionary:
	## B1: 严格二维矩形差集擦除 + 无上限多分区合并 (仅当并集严格为矩形时合并，彻底消除误删与 6 槽淘汰!)
	var updated: Dictionary = spec.duplicate(true)
	var width_x: float = clampf(float(updated.get("width_m", 16.0)), 6.0, 32.0)
	var depth_z: float = clampf(float(updated.get("depth_m", 10.5)), 5.0, 24.0)
	var hx: float = width_x * 0.5
	var hz: float = depth_z * 0.5
	var fw: Rect2 = front_wing(updated)
	var finish: Dictionary = Finishes.read(updated)
	var base_theme: String = String(finish.get("floor", updated.get("theme", "oak_warm")))
	var zones: Array[Dictionary] = normalize_floor_zones(updated)
	var clamped: Array[float] = _clamp_floor_zone_rect(min_x, max_x, min_z, max_z, hx, hz, fw)
	var x0: float = clamped[0]
	var x1: float = clamped[1]
	var z0: float = clamped[2]
	var z1: float = clamped[3]
	if (x1 - x0) < 0.24 or (z1 - z0) < 0.24:
		return updated

	# 先对所有既有分区执行精确矩形差集，剔除与本次笔刷重叠的区域
	var subtracted: Array[Dictionary] = []
	for z in zones:
		for piece in _subtract_rect_from_zone(z, x0, x1, z0, z1):
			subtracted.append(piece)

	# 若刷的是房间底板同款主题 (或空)，即为局部精确擦除，保留其余未重叠子矩形!
	if theme_id.is_empty() or (theme_id == base_theme and not finish.has("laying")):
		if subtracted.is_empty():
			updated.erase("floor_zones")
		else:
			updated["floor_zones"] = subtracted
		return updated

	var new_z: Dictionary = {
		"min_x": x0,
		"max_x": x1,
		"min_z": z0,
		"max_z": z1,
		"theme": theme_id
	}

	# 仅当与同主题邻居精确共边 (并集严格为矩形) 时无缝合并，迭代至不动点
	var merged_any: bool = true
	while merged_any:
		merged_any = false
		for i in range(subtracted.size() - 1, -1, -1):
			var z: Dictionary = subtracted[i]
			if String(z["theme"]) != theme_id:
				continue
			var z_min_x: float = float(z["min_x"])
			var z_max_x: float = float(z["max_x"])
			var z_min_z: float = float(z["min_z"])
			var z_max_z: float = float(z["max_z"])
			var same_x_span: bool = absf(z_min_x - float(new_z["min_x"])) < 0.02 and absf(z_max_x - float(new_z["max_x"])) < 0.02
			var touch_z: bool = absf(z_max_z - float(new_z["min_z"])) < 0.02 or absf(z_min_z - float(new_z["max_z"])) < 0.02
			var same_z_span: bool = absf(z_min_z - float(new_z["min_z"])) < 0.02 and absf(z_max_z - float(new_z["max_z"])) < 0.02
			var touch_x: bool = absf(z_max_x - float(new_z["min_x"])) < 0.02 or absf(z_min_x - float(new_z["max_x"])) < 0.02
			if (same_x_span and touch_z) or (same_z_span and touch_x):
				new_z["min_x"] = minf(z_min_x, float(new_z["min_x"]))
				new_z["max_x"] = maxf(z_max_x, float(new_z["max_x"]))
				new_z["min_z"] = minf(z_min_z, float(new_z["min_z"]))
				new_z["max_z"] = maxf(z_max_z, float(new_z["max_z"]))
				subtracted.remove_at(i)
				merged_any = true
				break

	subtracted.append(new_z)
	updated["floor_zones"] = subtracted
	return updated


static func resolve_wall_zone_key_at_world(spec: Dictionary, world_p: Vector3) -> String:
	var width_x: float = clampf(float(spec.get("width_m", 16.0)), 6.0, 32.0)
	var depth_z: float = clampf(float(spec.get("depth_m", 10.5)), 5.0, 24.0)
	var hx: float = width_x * 0.5
	var hz: float = depth_z * 0.5
	var d_back: float = absf(world_p.z - (-hz))
	var d_left: float = absf(world_p.x - (-hx))
	var d_right: float = absf(world_p.x - hx)
	if d_left <= d_back and d_left <= d_right and d_left < 2.4:
		return "left"
	if d_right <= d_back and d_right <= d_left and d_right < 2.4:
		return "right"
	var third_w: float = width_x / 3.0
	if world_p.x < -hx + third_w:
		return "back_left"
	elif world_p.x > hx - third_w:
		return "back_right"
	return "back_center"


static func apply_wall_zone_theme(spec: Dictionary, zone_key: String, theme_id: String) -> Dictionary:
	var updated: Dictionary = spec.duplicate(true)
	if not (zone_key in WALL_ZONE_KEYS):
		return updated
	var base_theme: String = String(updated.get("theme", "oak_warm"))
	var wz: Dictionary = (updated.get("wall_zones", {}) as Dictionary).duplicate(true) if updated.get("wall_zones", null) is Dictionary else {}
	var finish: Dictionary = Finishes.read(updated)
	var custom_wall: bool = finish.has("paper") or finish.has("dado") or finish.has("motif")
	if theme_id.is_empty() or (theme_id == base_theme and not custom_wall) or not has_theme_id(theme_id):
		wz.erase(zone_key)
	else:
		wz[zone_key] = theme_id
	if wz.is_empty():
		updated.erase("wall_zones")
	else:
		updated["wall_zones"] = wz
	return updated


static func _emit_side_wall_solid_span(
	st: SurfaceTool,
	wx: float,
	inward_x: float,
	z_a: float,
	z_b: float,
	pad_a: float,
	pad_b: float,
	sh: float,
	dado_h: float,
	uv_dado: Vector2,
	uv_upper: Vector2,
	uv_trim: Vector2,
	motif: int,
	use_motif: bool
) -> void:
	var span: float = z_b - z_a
	if span <= 0.03:
		return
	var d_part: float = minf(sh, dado_h)
	_st_add_box_bounds(st, wx - 0.17, wx + 0.17, 0.0, d_part, z_a - pad_a, z_b + pad_b, uv_dado)
	if sh >= dado_h - 0.05 and span > 0.12:
		var rail_margin: float = minf(0.04, span * 0.08)
		_st_add_box_bounds(
			st,
			wx + inward_x - 0.05,
			wx + inward_x + 0.05,
			dado_h - 0.07,
			dado_h + 0.07,
			z_a + rail_margin,
			z_b - rail_margin,
			uv_trim
		)
	if sh > dado_h + 0.05:
		if use_motif and motif > 0:
			st.set_uv2(Vector2(float(motif), 9.0))
		_st_add_box_bounds(
			st,
			wx - 0.16,
			wx + 0.16,
			dado_h,
			sh,
			z_a - pad_a * 0.5,
			z_b + pad_b * 0.5,
			uv_upper
		)
		st.set_uv2(Vector2.ZERO)
	_st_add_box_bounds(
		st,
		wx - 0.21,
		wx + 0.21,
		sh,
		sh + 0.12,
		z_a - pad_a,
		z_b + pad_b,
		uv_trim
	)


static func build_room_node(spec: Dictionary, catalog: ValleyCatalog) -> Node3D:
	if String(spec.get("style", "")).strip_edges().to_lower() == "camp_tent":
		return build_camp_tent_node(spec, catalog)
	var root: Node3D = Node3D.new()
	root.name = "ParametricRoomShell"

	var width_x: float = clampf(float(spec.get("width_m", 16.0)), 6.0, 32.0)
	var depth_z: float = clampf(float(spec.get("depth_m", 10.5)), 5.0, 24.0)
	var wall_h: float = clampf(float(spec.get("wall_height_m", 5.8)), 3.8, 7.8)
	var fw: Rect2 = front_wing(spec)
	var has_wing: bool = fw.has_area()
	var front_exit: bool = has_front_exit(spec)
	var stairs_v: Variant = spec.get("stairs", null)
	var stairs_down: bool = (stairs_v is Dictionary) and bool((stairs_v as Dictionary).get("down", false))
	var eff_front_z: float = front_z(spec)
	var door_x: float = entrance_x(spec)
	var dado_h: float = clampf(wall_h * 0.34, 1.58, 2.18)

	var base_theme_id: String = String(spec.get("theme", "oak_warm"))
	var th: Dictionary = get_theme_by_id(base_theme_id)
	var finish: Dictionary = Finishes.read(spec)
	var floor_style: Dictionary = get_theme_by_id(String(finish.get("floor", base_theme_id))).duplicate()
	floor_style["floor_pattern"] = Finishes.LAYING.keys().find(finish["laying"]) if finish.has("laying") else int(th["floor_pattern"])
	var motif: int = Finishes.MOTIFS.keys().find(String(finish.get("motif", "plain")))
	var upper_ramp: String = String(finish.get("paper", spec.get("upper_wall_ramp", th["upper_wall"])))
	var dado_ramp: String = String(finish.get("dado", spec.get("dado_ramp", th["dado"])))
	var floor_a: String = String(floor_style["floor_a"]) if finish.has("floor") else String(spec.get("floor_ramp_a", th["floor_a"]))
	var floor_b: String = String(floor_style["floor_b"]) if finish.has("floor") else String(th["floor_b"])
	var trim_ramp: String = String(finish.get("trim", spec.get("trim_ramp", th["trim"])))
	var mat_a: String = String(floor_style["mat_a"]) if finish.has("floor") else String(th["mat_a"])
	var mat_b: String = String(floor_style["mat_b"]) if finish.has("floor") else String(th["mat_b"])

	var eff_th: Dictionary = th.duplicate()
	eff_th["upper_wall"] = upper_ramp
	eff_th["dado"] = dado_ramp
	eff_th["floor_a"] = floor_a
	eff_th["floor_b"] = floor_b
	eff_th["trim"] = trim_ramp
	eff_th["mat_a"] = mat_a
	eff_th["mat_b"] = mat_b

	var wall_zones: Dictionary = spec.get("wall_zones", {}) if spec.get("wall_zones", null) is Dictionary else {}
	var floor_zones: Array[Dictionary] = normalize_floor_zones(spec)
	var room_doors: Array[Dictionary] = doors(spec)
	var has_left_door: bool = false
	var has_right_door: bool = false
	for rd_item in room_doors:
		var s_val: String = String(rd_item.get("side", ""))
		if s_val == "left":
			has_left_door = true
		elif s_val == "right":
			has_right_door = true

	var hx: float = width_x * 0.5
	var hz: float = depth_z * 0.5
	var w_x0: float = fw.position.x if has_wing else -hx
	var w_x1: float = fw.end.x if has_wing else hx
	var w_w: float = fw.size.x if has_wing else width_x
	var w_d: float = fw.size.y if has_wing else 0.0
	var w_cx: float = (w_x0 + w_x1) * 0.5
	var left_setback: float = (w_x0 - (-hx)) if has_wing else 0.0
	var right_setback: float = (hx - w_x1) if has_wing else 0.0
	var left_aligned: bool = left_setback <= 0.04
	var right_aligned: bool = right_setback <= 0.04

	# 1. 独立 1:1 像素对齐精雕拼花/错缝木地板层 + 多房间局部地板分区混刷 (支持前伸翼房无接缝延展)
	var floor_st: SurfaceTool = SurfaceTool.new()
	floor_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_add_box(floor_st, Vector3(width_x + 0.08, 0.08, depth_z + 0.08), Vector3(0.0, -0.04, 0.0), Vector2(0.5, 0.5))
	if has_wing:
		_st_add_box_bounds(floor_st, w_x0 - 0.04, w_x1 + 0.04, -0.08, 0.0, hz + 0.04, eff_front_z + 0.04, Vector2(0.5, 0.5))
		if front_exit:
			_st_add_box_bounds(floor_st, door_x - 1.27, door_x + 1.27, -0.08, 0.0, eff_front_z + 0.04, eff_front_z + 0.92, Vector2(0.5, 0.5))
	elif front_exit:
		_st_add_box_bounds(floor_st, door_x - 1.27, door_x + 1.27, -0.08, 0.0, hz + 0.04, hz + 0.92, Vector2(0.5, 0.5))
	var floor_mi: MeshInstance3D = MeshInstance3D.new()
	floor_mi.name = "IndoorArtisanFloor"
	floor_st.index()
	floor_mi.mesh = floor_st.commit()
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var floor_mat: ShaderMaterial = catalog.get_indoor_floor_material(floor_style, hx, hz, door_x, floor_zones, fw)
	floor_mat.set_shader_parameter("has_front_exit", front_exit)
	floor_mi.material_override = floor_mat
	root.add_child(floor_mi)

	# 2. 建筑壳体、深胡桃木底座、分段凹凸框格护墙板 (Shaker Wainscoting)、实木踢脚线、挂镜线与顶角梁
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# UV2 encodes the wallpaper motif and projection axis on upper wall faces only.
	st.set_uv2(Vector2.ZERO)

	_st_add_box(st, Vector3(width_x + 0.76, 0.34, depth_z + 0.76), Vector3(0.0, -0.25, 0.0), catalog.get_ramp_uv(trim_ramp))
	if has_wing:
		_st_add_box_bounds(st, w_x0 - 0.38, w_x1 + 0.38, -0.42, -0.08, hz + 0.38, eff_front_z + 0.38, catalog.get_ramp_uv(trim_ramp))

	var bz: float = -hz - 0.18
	var bay_keys: Array[String] = ["back_left", "back_center", "back_right"]
	var bay_x_edges: Array[float] = [-hx - 0.36, -width_x / 6.0, width_x / 6.0, hx + 0.36]
	var bay_themes: Array[String] = []
	for bk in bay_keys:
		var b_tid: String = String(wall_zones.get(bk, ""))
		bay_themes.append(b_tid if has_theme_id(b_tid) else "")

	# 后墙三开间分段护墙板芯板 + 上部粉刷灰泥/壁纸墙面 + 上下护墙横档
	for bi in range(3):
		var bx0: float = bay_x_edges[bi]
		var bx1: float = bay_x_edges[bi + 1]
		var b_span: float = bx1 - bx0
		var b_cx: float = (bx0 + bx1) * 0.5
		var b_th: Dictionary = get_theme_by_id(bay_themes[bi])
		var b_dado: String = dado_ramp if (bay_themes[bi].is_empty()) else String(b_th["dado"])
		var b_upper: String = upper_ramp if (bay_themes[bi].is_empty()) else String(b_th["upper_wall"])
		_st_add_box(st, Vector3(b_span, dado_h, 0.30), Vector3(b_cx, dado_h * 0.5, bz - 0.03), catalog.get_ramp_uv(b_dado))
		if motif > 0 and bay_themes[bi].is_empty():
			st.set_uv2(Vector2(float(motif), 8.0))
		_st_add_box(st, Vector3(b_span, wall_h - dado_h, 0.32), Vector3(b_cx, dado_h + (wall_h - dado_h) * 0.5, bz - 0.01), catalog.get_ramp_uv(b_upper))
		st.set_uv2(Vector2.ZERO)
		var rail_x0: float = bx0 + (0.06 if bi == 0 else 0.01)
		var rail_x1: float = bx1 - (0.06 if bi == 2 else 0.01)
		_st_add_box_bounds(st, rail_x0, rail_x1, 0.20, 0.34, bz + 0.10, bz + 0.20, catalog.get_ramp_uv(b_dado))
		_st_add_box_bounds(st, rail_x0, rail_x1, dado_h - 0.20, dado_h - 0.06, bz + 0.10, bz + 0.20, catalog.get_ramp_uv(b_dado))

	# 异色墙段交界处自动立起通高实木分界壁柱 (Pilaster Divider) + 梁托牛腿
	for split_i in [1, 2]:
		if bay_themes[split_i] != bay_themes[split_i - 1]:
			var sp_x: float = bay_x_edges[split_i]
			_st_add_box(st, Vector3(0.24, wall_h, 0.18), Vector3(sp_x, wall_h * 0.5, bz + 0.19), catalog.get_ramp_uv(trim_ramp))
			_st_add_box(st, Vector3(0.20, 0.42, 0.36), Vector3(sp_x, wall_h - 0.22, bz + 0.30), catalog.get_ramp_uv(trim_ramp))

	# 贯通全屋的实木踢脚线、立体腰线、上部挂镜线与顶角檐梁
	_st_add_box(st, Vector3(width_x + 0.64, 0.194, 0.36), Vector3(0.0, 0.103, bz + 0.04), catalog.get_ramp_uv(trim_ramp))
	_st_add_box(st, Vector3(width_x + 0.80, 0.15, 0.40), Vector3(0.0, dado_h, bz + 0.05), catalog.get_ramp_uv(trim_ramp))
	var pic_rail_y: float = dado_h + (wall_h - dado_h) * 0.74
	_st_add_box(st, Vector3(width_x + 0.74, 0.09, 0.37), Vector3(0.0, pic_rail_y, bz + 0.02), catalog.get_ramp_uv(trim_ramp))
	_st_add_box(st, Vector3(width_x + 0.88, 0.24, 0.48), Vector3(0.0, wall_h + 0.08, bz + 0.05), catalog.get_ramp_uv(trim_ramp))

	# 后墙凹凸护墙板立梃 (按所在开间自适应匹配护墙色带，严格嵌于上下横档之间避免共面闪烁) 与木构主柱牛腿
	var n_stiles: int = maxi(6, int(round(width_x / 1.85)) + 1)
	var stile_y0: float = 0.34
	var stile_y1: float = maxf(stile_y0 + 0.10, dado_h - 0.20)
	var pilaster_h: float = maxf(1.0, wall_h - 0.045)
	for si in range(n_stiles):
		var sx_p: float = -hx + float(si) * (width_x / float(n_stiles - 1))
		var bay_idx: int = 0 if sx_p < bay_x_edges[1] else (2 if sx_p > bay_x_edges[2] else 1)
		var st_th: Dictionary = get_theme_by_id(bay_themes[bay_idx])
		var st_dado: String = dado_ramp if (bay_themes[bay_idx].is_empty()) else String(st_th["dado"])
		if si == 0 or si == n_stiles - 1 or (si % 2 == 0):
			_st_add_box(st, Vector3(0.24, pilaster_h, 0.15), Vector3(sx_p, 0.005 + pilaster_h * 0.5, bz + 0.18), catalog.get_ramp_uv(trim_ramp))
			_st_add_box(st, Vector3(0.20, 0.42, 0.36), Vector3(sx_p, wall_h - 0.25, bz + 0.30), catalog.get_ramp_uv(trim_ramp))
		else:
			_st_add_box(st, Vector3(0.18, stile_y1 - stile_y0, 0.10), Vector3(sx_p, (stile_y0 + stile_y1) * 0.5, bz + 0.15), catalog.get_ramp_uv(st_dado))

	# 左右阶梯斜切剖面侧墙 (支持 `left` / `right` 独立主题涂刷，并按侧门 [door_z0, door_z1] 精确开孔 + 门楣过梁收口!)
	var segs: int = 4
	var seg_d: float = depth_z / float(segs)
	var seg_hs: Array[float] = [wall_h, wall_h * 0.74, wall_h * 0.44, 0.48]
	var left_side_dado: String = dado_ramp
	var right_side_dado: String = dado_ramp
	var trim_uv_main: Vector2 = catalog.get_ramp_uv(trim_ramp)
	for side_s in [-1.0, 1.0]:
		var side_key: String = "left" if side_s < 0.0 else "right"
		var side_tid: String = String(wall_zones.get(side_key, ""))
		if not has_theme_id(side_tid):
			side_tid = ""
		var side_th: Dictionary = get_theme_by_id(side_tid)
		var s_dado: String = dado_ramp if (side_tid.is_empty()) else String(side_th["dado"])
		var s_upper: String = upper_ramp if (side_tid.is_empty()) else String(side_th["upper_wall"])
		if side_s < 0.0:
			left_side_dado = s_dado
		else:
			right_side_dado = s_dado

		var uv_s_dado: Vector2 = catalog.get_ramp_uv(s_dado)
		var uv_s_upper: Vector2 = catalog.get_ramp_uv(s_upper)
		var wx: float = side_s * (hx + 0.18)
		var inward_x: float = -side_s * 0.14
		var has_passage: bool = has_left_door if side_s < 0.0 else has_right_door
		var openings: Array[Vector2] = []
		if has_passage:
			openings = side_door_openings_z(spec, side_key)

		if openings.is_empty():
			_st_add_box_bounds(st, wx + inward_x - 0.06, wx + inward_x + 0.06, 0.004, 0.194, -hz + 0.06, hz - 0.02, trim_uv_main)
		else:
			var bb_cur: float = -hz + 0.06
			for op_z: Vector2 in openings:
				var oz0: float = clampf(op_z.x - 0.07, -hz + 0.06, hz - 0.02)
				var oz1: float = clampf(op_z.y + 0.07, oz0, hz - 0.02)
				if oz0 - bb_cur > 0.03:
					_st_add_box_bounds(st, wx + inward_x - 0.06, wx + inward_x + 0.06, 0.004, 0.194, bb_cur, oz0, trim_uv_main)
				bb_cur = maxf(bb_cur, oz1)
			if (hz - 0.02) - bb_cur > 0.03:
				_st_add_box_bounds(st, wx + inward_x - 0.06, wx + inward_x + 0.06, 0.004, 0.194, bb_cur, hz - 0.02, trim_uv_main)

		var seg_edges: Array[float] = [-hz, -hz + seg_d, -hz + 2.0 * seg_d, -hz + 3.0 * seg_d, hz]
		for op_z: Vector2 in openings:
			for bi in range(1, segs):
				if seg_hs[bi] <= SIDE_DOOR_OPEN_Y1 + 0.08 and seg_hs[bi - 1] > SIDE_DOOR_OPEN_Y1 + 0.08:
					if seg_edges[bi] > op_z.x - 0.07 and seg_edges[bi] < op_z.y + 0.14:
						seg_edges[bi] = minf(seg_edges[bi + 1] - 0.18, op_z.y + 0.14)

		for gi in range(segs):
			var sh: float = seg_hs[gi]
			var seg_z0: float = seg_edges[gi]
			var seg_z1: float = seg_edges[gi + 1]
			var use_side_motif: bool = side_tid.is_empty()
			var seg_pad_a: float = 0.02 if gi == 0 else 0.0
			var seg_pad_b: float = 0.02 if gi == segs - 1 else 0.0

			var seg_ops: Array[Vector2] = []
			for op_z: Vector2 in openings:
				if seg_z1 > op_z.x + 0.01 and seg_z0 < op_z.y - 0.01:
					seg_ops.append(op_z)
			if seg_ops.is_empty():
				_emit_side_wall_solid_span(st, wx, inward_x, seg_z0, seg_z1, seg_pad_a, seg_pad_b, sh, dado_h, uv_s_dado, uv_s_upper, trim_uv_main, motif, use_side_motif)
				continue

			# 精确裁切本段内所有侧门洞口 [door_z0, door_z1]，保留各门洞两侧实体侧墙与上方过梁（零共面重叠）
			var cur_z: float = seg_z0
			for oi in range(seg_ops.size()):
				var op_z: Vector2 = seg_ops[oi]
				var door_z0: float = op_z.x
				var door_z1: float = op_z.y
				if door_z0 - 0.07 > cur_z + 0.03:
					var pad_s: float = seg_pad_a if cur_z <= seg_z0 + 0.001 else 0.0
					_emit_side_wall_solid_span(st, wx, inward_x, cur_z, door_z0 - 0.07, pad_s, 0.0, sh, dado_h, uv_s_dado, uv_s_upper, trim_uv_main, motif, use_side_motif)
				cur_z = maxf(cur_z, door_z1 + 0.07)
			if seg_z1 > cur_z + 0.03:
				_emit_side_wall_solid_span(st, wx, inward_x, cur_z, seg_z1, 0.0, seg_pad_b, sh, dado_h, uv_s_dado, uv_s_upper, trim_uv_main, motif, use_side_motif)

			for op_z: Vector2 in seg_ops:
				var door_z0: float = op_z.x
				var door_z1: float = op_z.y
				var jamb_h: float = minf(sh, SIDE_DOOR_OPEN_Y1)
				if door_z0 >= seg_z0 - 0.001 and door_z0 <= seg_z1 + 0.001:
					_st_add_box_bounds(st, wx - 0.18, wx + 0.18, 0.0, jamb_h, door_z0 - 0.07, door_z0, trim_uv_main)
				if door_z1 >= seg_z0 - 0.001 and door_z1 <= seg_z1 + 0.001:
					_st_add_box_bounds(st, wx - 0.18, wx + 0.18, 0.0, jamb_h, door_z1, door_z1 + 0.07, trim_uv_main)

				var iz0: float = maxf(seg_z0, door_z0 - 0.07)
				var iz1: float = minf(seg_z1, door_z1 + 0.07)
				if (iz1 - iz0) > 0.03 and sh > SIDE_DOOR_OPEN_Y1 + 0.08:
					var lintel_trim_top: float = minf(sh, SIDE_DOOR_OPEN_Y1 + 0.10)
					_st_add_box_bounds(st, wx - 0.18, wx + 0.18, SIDE_DOOR_OPEN_Y1, lintel_trim_top, iz0, iz1, trim_uv_main)
					if sh > lintel_trim_top + 0.03:
						if use_side_motif and motif > 0:
							st.set_uv2(Vector2(float(motif), 9.0))
						_st_add_box_bounds(st, wx - 0.16, wx + 0.16, lintel_trim_top, sh, iz0, iz1, uv_s_upper)
						st.set_uv2(Vector2.ZERO)
					_st_add_box_bounds(st, wx - 0.21, wx + 0.21, sh, sh + 0.12, iz0, iz1, trim_uv_main)

	# 前景低矮剖切压唇、可选前伸翼房外轮廓与玄关踏步迎宾垫
	var gap_half: float = 1.48
	var fz: float = hz + 0.18
	var wfz: float = eff_front_z + 0.18
	var left_span: float = (door_x - gap_half) - (-hx)
	var right_span: float = hx - (door_x + gap_half)
	var left_cx: float = -hx + left_span * 0.5
	var right_cx: float = (door_x + gap_half) + right_span * 0.5

	if not has_wing and not front_exit:
		_st_add_box(st, Vector3(width_x + 0.76, 0.42, 0.36), Vector3(0.0, 0.21, fz), catalog.get_ramp_uv(dado_ramp))
		_st_add_box(st, Vector3(width_x + 0.88, 0.12, 0.44), Vector3(0.0, 0.44, fz), catalog.get_ramp_uv(trim_ramp))
	elif not has_wing:
		_st_add_box(st, Vector3(left_span + 0.38, 0.42, 0.36), Vector3(left_cx, 0.21, fz), catalog.get_ramp_uv(dado_ramp))
		_st_add_box(st, Vector3(left_span + 0.44, 0.12, 0.44), Vector3(left_cx, 0.44, fz), catalog.get_ramp_uv(trim_ramp))
		_st_add_box(st, Vector3(right_span + 0.38, 0.42, 0.36), Vector3(right_cx, 0.21, fz), catalog.get_ramp_uv(dado_ramp))
		_st_add_box(st, Vector3(right_span + 0.44, 0.12, 0.44), Vector3(right_cx, 0.44, fz), catalog.get_ramp_uv(trim_ramp))

		_st_add_box(st, Vector3(2.96, 0.40, 1.15), Vector3(door_x, -0.26, fz + 0.38), catalog.get_ramp_uv(trim_ramp))
		_st_add_box(st, Vector3(2.46, 0.04, 0.14), Vector3(door_x, 0.024, hz + 0.02), catalog.get_ramp_uv(floor_a))
		_st_add_box(st, Vector3(1.85, 0.036, 0.92), Vector3(door_x, 0.024, hz - 0.62), catalog.get_ramp_uv(mat_a))
		_st_add_box(st, Vector3(1.58, 0.022, 0.68), Vector3(door_x, 0.053, hz - 0.62), catalog.get_ramp_uv(mat_b))
	else:
		var dado_uv: Vector2 = catalog.get_ramp_uv(dado_ramp)
		var trim_uv: Vector2 = catalog.get_ramp_uv(trim_ramp)
		var left_wing_dado_uv: Vector2 = catalog.get_ramp_uv(left_side_dado if left_aligned else dado_ramp)
		var right_wing_dado_uv: Vector2 = catalog.get_ramp_uv(right_side_dado if right_aligned else dado_ramp)

		# 2a. 主房前缘左右退进低墙 + 压唇 + 内侧踢脚收口 (翼房开口 [w_x0, w_x1] 完全贯通不遮挡)
		if not left_aligned:
			_st_add_box_bounds(st, -hx - 0.36, w_x0, 0.0, 0.42, hz, hz + 0.36, dado_uv)
			_st_add_box_bounds(st, -hx - 0.40, w_x0 + 0.04, 0.38, 0.50, hz - 0.04, hz + 0.40, trim_uv)
			_st_add_box_bounds(st, -hx + 0.02, w_x0 + 0.02, 0.0, 0.20, hz - 0.02, hz + 0.04, trim_uv)
		if not right_aligned:
			_st_add_box_bounds(st, w_x1, hx + 0.36, 0.0, 0.42, hz, hz + 0.36, dado_uv)
			_st_add_box_bounds(st, w_x1 - 0.04, hx + 0.40, 0.38, 0.50, hz - 0.04, hz + 0.40, trim_uv)
			_st_add_box_bounds(st, w_x1 - 0.02, hx - 0.02, 0.0, 0.20, hz - 0.02, hz + 0.04, trim_uv)

		# 2b. 翼房左右低矮剖切侧墙 + 压唇 + 内侧踢脚收口
		if left_aligned:
			_st_add_box_bounds(st, -hx - 0.35, -hx - 0.01, 0.0, 0.42, hz + 0.02, eff_front_z + 0.36, left_wing_dado_uv)
			_st_add_box_bounds(st, -hx - 0.39, -hx + 0.03, 0.38, 0.50, hz + 0.05, eff_front_z + 0.40, trim_uv)
			_st_add_box_bounds(st, -hx - 0.10, -hx + 0.02, 0.0, 0.20, hz, eff_front_z + 0.02, trim_uv)
		else:
			_st_add_box_bounds(st, w_x0 - 0.36, w_x0, 0.0, 0.42, hz + 0.36, eff_front_z + 0.36, left_wing_dado_uv)
			_st_add_box_bounds(st, w_x0 - 0.40, w_x0 + 0.04, 0.38, 0.50, hz + 0.40, eff_front_z + 0.40, trim_uv)
			_st_add_box_bounds(st, w_x0 - 0.04, w_x0 + 0.02, 0.0, 0.20, hz + 0.04, eff_front_z + 0.02, trim_uv)

		if right_aligned:
			_st_add_box_bounds(st, hx + 0.01, hx + 0.35, 0.0, 0.42, hz + 0.02, eff_front_z + 0.36, right_wing_dado_uv)
			_st_add_box_bounds(st, hx - 0.03, hx + 0.39, 0.38, 0.50, hz + 0.05, eff_front_z + 0.40, trim_uv)
			_st_add_box_bounds(st, hx - 0.02, hx + 0.10, 0.0, 0.20, hz, eff_front_z + 0.02, trim_uv)
		else:
			_st_add_box_bounds(st, w_x1, w_x1 + 0.36, 0.0, 0.42, hz + 0.36, eff_front_z + 0.36, right_wing_dado_uv)
			_st_add_box_bounds(st, w_x1 - 0.04, w_x1 + 0.40, 0.38, 0.50, hz + 0.40, eff_front_z + 0.40, trim_uv)
			_st_add_box_bounds(st, w_x1 - 0.02, w_x1 + 0.04, 0.0, 0.20, hz + 0.04, eff_front_z + 0.02, trim_uv)

		# 2c. 翼房正面低墙: 若无前侧出口且无下楼阶梯护栏，完整闭合翼房前缘剖切矮墙，绝不留空洞!
		var wf_l_wall_x0: float = (-hx - 0.01) if left_aligned else w_x0
		var wf_r_wall_x1: float = (hx + 0.01) if right_aligned else w_x1
		var wf_l_cap_x0: float = (-hx + 0.03) if left_aligned else (w_x0 + 0.04)
		var wf_r_cap_x1: float = (hx - 0.03) if right_aligned else (w_x1 - 0.04)
		var wf_l_base_x0: float = (-hx + 0.02) if left_aligned else (w_x0 + 0.02)
		var wf_r_base_x1: float = (hx - 0.02) if right_aligned else (w_x1 - 0.02)

		if not front_exit and not stairs_down:
			_st_add_box_bounds(st, wf_l_wall_x0, wf_r_wall_x1, 0.0, 0.42, eff_front_z, eff_front_z + 0.36, dado_uv)
			_st_add_box_bounds(st, wf_l_cap_x0, wf_r_cap_x1, 0.38, 0.50, eff_front_z - 0.04, eff_front_z + 0.40, trim_uv)
			_st_add_box_bounds(st, wf_l_base_x0, wf_r_base_x1, 0.0, 0.20, eff_front_z - 0.02, eff_front_z + 0.04, trim_uv)
		else:
			_st_add_box_bounds(st, wf_l_wall_x0, door_x - 1.44, 0.0, 0.42, eff_front_z, eff_front_z + 0.36, dado_uv)
			_st_add_box_bounds(st, wf_l_cap_x0, door_x - 1.44, 0.42, 0.52, eff_front_z - 0.04, eff_front_z + 0.40, trim_uv)
			_st_add_box_bounds(st, wf_l_base_x0, door_x - 1.44, 0.004, 0.194, eff_front_z - 0.02, eff_front_z + 0.04, trim_uv)

			_st_add_box_bounds(st, door_x + 1.44, wf_r_wall_x1, 0.0, 0.42, eff_front_z, eff_front_z + 0.36, dado_uv)
			_st_add_box_bounds(st, door_x + 1.44, wf_r_cap_x1, 0.42, 0.52, eff_front_z - 0.04, eff_front_z + 0.40, trim_uv)
			_st_add_box_bounds(st, door_x + 1.44, wf_r_base_x1, 0.004, 0.194, eff_front_z - 0.02, eff_front_z + 0.04, trim_uv)

		# 2d. 低矮实木转角方柱与门垛收头 (清晰标识主房/翼房交界与门洞，避免高层遮挡室内视线)
		if left_aligned:
			_st_add_box_bounds(st, -hx - 0.41, -hx + 0.05, 0.0, 0.70, hz - 0.16, hz + 0.18, trim_uv)
			_st_add_box_bounds(st, -hx - 0.45, -hx + 0.09, 0.70, 0.77, hz - 0.20, hz + 0.22, trim_uv)
		else:
			_st_add_box_bounds(st, w_x0 - 0.42, w_x0 + 0.06, 0.0, 0.66, hz - 0.06, hz + 0.42, trim_uv)
			_st_add_box_bounds(st, w_x0 - 0.46, w_x0 + 0.10, 0.66, 0.73, hz - 0.10, hz + 0.46, trim_uv)

		if right_aligned:
			_st_add_box_bounds(st, hx - 0.05, hx + 0.41, 0.0, 0.70, hz - 0.16, hz + 0.18, trim_uv)
			_st_add_box_bounds(st, hx - 0.09, hx + 0.45, 0.70, 0.77, hz - 0.20, hz + 0.22, trim_uv)
		else:
			_st_add_box_bounds(st, w_x1 - 0.06, w_x1 + 0.42, 0.0, 0.66, hz - 0.06, hz + 0.42, trim_uv)
			_st_add_box_bounds(st, w_x1 - 0.10, w_x1 + 0.46, 0.66, 0.73, hz - 0.10, hz + 0.46, trim_uv)

		# 翼房前左右外角柱
		var fl_post_x0: float = (-hx - 0.41) if left_aligned else (w_x0 - 0.42)
		var fl_post_x1: float = (-hx + 0.05) if left_aligned else (w_x0 + 0.06)
		_st_add_box_bounds(st, fl_post_x0, fl_post_x1, 0.0, 0.56, eff_front_z - 0.06, eff_front_z + 0.42, trim_uv)
		_st_add_box_bounds(st, fl_post_x0 - 0.03, fl_post_x1 + 0.03, 0.56, 0.62, eff_front_z - 0.09, eff_front_z + 0.45, trim_uv)

		var fr_post_x0: float = (hx - 0.05) if right_aligned else (w_x1 - 0.06)
		var fr_post_x1: float = (hx + 0.41) if right_aligned else (w_x1 + 0.42)
		_st_add_box_bounds(st, fr_post_x0, fr_post_x1, 0.0, 0.56, eff_front_z - 0.06, eff_front_z + 0.42, trim_uv)
		_st_add_box_bounds(st, fr_post_x0 - 0.03, fr_post_x1 + 0.03, 0.56, 0.62, eff_front_z - 0.09, eff_front_z + 0.45, trim_uv)

		if front_exit or stairs_down:
			# 出口门洞两侧实木矮门垛
			_st_add_box_bounds(st, door_x - 1.44, door_x - 1.24, 0.0, 0.56, eff_front_z - 0.05, eff_front_z + 0.41, trim_uv)
			_st_add_box_bounds(st, door_x - 1.47, door_x - 1.21, 0.56, 0.62, eff_front_z - 0.08, eff_front_z + 0.44, trim_uv)
			_st_add_box_bounds(st, door_x + 1.24, door_x + 1.44, 0.0, 0.56, eff_front_z - 0.05, eff_front_z + 0.41, trim_uv)
			_st_add_box_bounds(st, door_x + 1.21, door_x + 1.47, 0.56, 0.62, eff_front_z - 0.08, eff_front_z + 0.44, trim_uv)

		if front_exit:
			# 2e. 出口底座、门槛条与迎宾垫随翼房外移至 eff_front_z（严格分离 y 层级，零共面 Z-fighting）
			_st_add_box(st, Vector3(2.96, 0.40, 1.15), Vector3(door_x, -0.26, wfz + 0.38), trim_uv)
			_st_add_box(st, Vector3(2.44, 0.04, 0.14), Vector3(door_x, 0.024, eff_front_z + 0.02), catalog.get_ramp_uv(floor_a))
			_st_add_box(st, Vector3(1.85, 0.036, 0.92), Vector3(door_x, 0.024, eff_front_z - 0.62), catalog.get_ramp_uv(mat_a))
			_st_add_box(st, Vector3(1.58, 0.022, 0.68), Vector3(door_x, 0.053, eff_front_z - 0.62), catalog.get_ramp_uv(mat_b))

	_add_room_doors(st, root, spec, catalog, eff_th)
	_add_stairs(st, root, spec, catalog, eff_th)
	_add_partition(st, root, spec, catalog, eff_th, hx, hz)
	st.index()
	var arr_mesh: ArrayMesh = st.commit()
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "ParametricWallsAndTrim"
	mi.mesh = arr_mesh
	mi.material_override = catalog.get_surface_material("palette", "warm", {}, false)
	root.add_child(mi)

	# 物理碰撞闭环: 地板挂载 Layer 4 (可行走地面)，四周墙体同时挂载 Layer 1 (实体阻挡) 与 Layer 2 (墙挂吸附)
	_add_collider(root, "FloorCollider", Vector3(width_x, 0.24, depth_z), Vector3(0.0, -0.12, 0.0), 4, {"surface_kind": "floor"})
	if has_wing:
		_add_collider(root, "WingFloorCollider", Vector3(w_w, 0.24, w_d + 0.04), Vector3(w_cx, -0.12, hz + w_d * 0.5 - 0.02), 4, {"surface_kind": "floor"})
	_add_collider(root, "BackWallCollider", Vector3(width_x + 0.6, wall_h, 0.38), Vector3(0.0, wall_h * 0.5, -hz - 0.18), 1 | 2, {"surface_kind": "wall", "wall_face": "back"})

	_add_side_wall_colliders(root, spec, "left", "LeftWallCollider", -hx - 0.18, hz, wall_h, has_left_door)
	_add_side_wall_colliders(root, spec, "right", "RightWallCollider", hx + 0.18, hz, wall_h, has_right_door)

	if not has_wing and not front_exit:
		_add_collider(root, "FrontWall", Vector3(width_x, 1.8, 0.36), Vector3(0.0, 0.9, fz), 1, {"surface_kind": "wall", "wall_face": "front"})
	elif not has_wing:
		if left_span > 0.35:
			_add_collider(root, "FrontLeftWall", Vector3(left_span, 1.8, 0.36), Vector3(left_cx, 0.9, fz), 1, {"surface_kind": "wall", "wall_face": "front"})
		if right_span > 0.35:
			_add_collider(root, "FrontRightWall", Vector3(right_span, 1.8, 0.36), Vector3(right_cx, 0.9, fz), 1, {"surface_kind": "wall", "wall_face": "front"})
	else:
		if not left_aligned:
			var ml_w: float = left_setback + 0.18
			_add_collider(root, "MainFrontLeftWall", Vector3(ml_w, 1.8, 0.36), Vector3((-hx - 0.18 + w_x0) * 0.5, 0.9, fz), 1, {"surface_kind": "wall", "wall_face": "front"})
		if not right_aligned:
			var mr_w: float = right_setback + 0.18
			_add_collider(root, "MainFrontRightWall", Vector3(mr_w, 1.8, 0.36), Vector3((w_x1 + hx + 0.18) * 0.5, 0.9, fz), 1, {"surface_kind": "wall", "wall_face": "front"})
		_add_collider(root, "WingLeftWallCollider", Vector3(0.36, 1.8, w_d + 0.36), Vector3(w_x0 - 0.18, 0.9, hz + (w_d + 0.36) * 0.5), 1, {"surface_kind": "wall", "wall_face": "left"})
		_add_collider(root, "WingRightWallCollider", Vector3(0.36, 1.8, w_d + 0.36), Vector3(w_x1 + 0.18, 0.9, hz + (w_d + 0.36) * 0.5), 1, {"surface_kind": "wall", "wall_face": "right"})
		if not front_exit and not stairs_down:
			var wf_full_x0: float = w_x0 - 0.36
			var wf_full_x1: float = w_x1 + 0.36
			_add_collider(root, "FrontWall", Vector3(wf_full_x1 - wf_full_x0, 1.8, 0.36), Vector3((wf_full_x0 + wf_full_x1) * 0.5, 0.9, wfz), 1, {"surface_kind": "wall", "wall_face": "front"})
		else:
			var wf_l_x0: float = w_x0 - 0.36
			var wf_l_x1: float = door_x - gap_half
			if (wf_l_x1 - wf_l_x0) > 0.10:
				_add_collider(root, "FrontLeftWall", Vector3(wf_l_x1 - wf_l_x0, 1.8, 0.36), Vector3((wf_l_x0 + wf_l_x1) * 0.5, 0.9, wfz), 1, {"surface_kind": "wall", "wall_face": "front"})
			var wf_r_x0: float = door_x + gap_half
			var wf_r_x1: float = w_x1 + 0.36
			if (wf_r_x1 - wf_r_x0) > 0.10:
				_add_collider(root, "FrontRightWall", Vector3(wf_r_x1 - wf_r_x0, 1.8, 0.36), Vector3((wf_r_x0 + wf_r_x1) * 0.5, 0.9, wfz), 1, {"surface_kind": "wall", "wall_face": "front"})

	var exit_target: String = String(spec.get("exit_portal_to", ""))
	if front_exit:
		_add_collider(root, "ExitMatPortal", Vector3(2.85, 0.42, 1.85), Vector3(door_x, 0.16, eff_front_z - 0.15), 16, {"portal_to": exit_target})

	enforce_shell_omni_light_budget(root)
	return root


static func _add_side_wall_colliders(
	root: Node3D,
	spec: Dictionary,
	side_key: String,
	base_name: String,
	wall_x: float,
	hz: float,
	wall_h: float,
	has_door: bool
) -> void:
	var meta: Dictionary = {"surface_kind": "wall", "wall_face": side_key}
	var z_min: float = -hz - 0.20
	var z_max: float = hz + 0.20
	var openings: Array[Vector2] = []
	if has_door:
		openings = side_door_openings_z(spec, side_key)
	if openings.is_empty():
		_add_collider(root, base_name, Vector3(0.38, wall_h, z_max - z_min), Vector3(wall_x, wall_h * 0.5, 0.0), 1 | 2, meta)
		return

	var cur_z: float = z_min
	var seg_idx: int = 0
	for oi in range(openings.size()):
		var dz: Vector2 = openings[oi]
		var door_z0: float = clampf(dz.x, z_min, z_max)
		var door_z1: float = clampf(dz.y, door_z0, z_max)
		var span_len: float = door_z0 - cur_z
		if span_len > 0.08:
			var cname: String = base_name if seg_idx == 0 else ("%sSeg%d" % [base_name, seg_idx])
			_add_collider(root, cname, Vector3(0.38, wall_h, span_len), Vector3(wall_x, wall_h * 0.5, (cur_z + door_z0) * 0.5), 1 | 2, meta)
			seg_idx += 1
		if (door_z1 - door_z0) > 0.08 and wall_h > SIDE_DOOR_OPEN_Y1 + 0.16:
			var lintel_h: float = wall_h - SIDE_DOOR_OPEN_Y1
			var lname: String = (base_name + "Lintel") if openings.size() == 1 else ("%sLintel%d" % [base_name, oi])
			_add_collider(
				root,
				lname,
				Vector3(0.38, lintel_h, door_z1 - door_z0),
				Vector3(wall_x, SIDE_DOOR_OPEN_Y1 + lintel_h * 0.5, (door_z0 + door_z1) * 0.5),
				1 | 2,
				meta
			)
		cur_z = maxf(cur_z, door_z1)
	var tail_len: float = z_max - cur_z
	if tail_len > 0.08:
		var tname: String = base_name if seg_idx == 0 else (base_name + "Front")
		_add_collider(root, tname, Vector3(0.38, wall_h, tail_len), Vector3(wall_x, wall_h * 0.5, (cur_z + z_max) * 0.5), 1 | 2, meta)

	var side_doors_list: Array[Dictionary] = []
	for d_item in doors(spec):
		if String(d_item.get("side", "")) == side_key:
			side_doors_list.append(d_item)
	for di in range(side_doors_list.size()):
		var p_door: Vector3 = room_door_center_for(spec, side_doors_list[di])
		var dz0: float = p_door.z + SIDE_DOOR_OPEN_Z0_OFF
		var dz1: float = p_door.z + SIDE_DOOR_OPEN_Z1_OFF
		var base_fl_name: String = "LeftDoorFloorCollider" if side_key == "left" else "RightDoorFloorCollider"
		var fl_name: String = base_fl_name if side_doors_list.size() == 1 else ("%s%d" % [base_fl_name, di])
		_add_collider(
			root,
			fl_name,
			Vector3(2.52, 0.24, maxf(dz1 - dz0 + 0.12, 1.45)),
			Vector3(p_door.x, -0.12, (dz0 + dz1) * 0.5),
			4,
			{"surface_kind": "floor"}
		)


static func build_indoor_window_lighting_rig(
	spec: Dictionary,
	window_records: Array,
	dir_to_sun: Vector3,
	catalog: ValleyCatalog,
	shaft_mat: ShaderMaterial
) -> Node3D:
	## 同步全屋任意墙位 (后墙/左墙/右墙/斜隔断) 3D 窗户四格阳斑、体积丁达尔光束与半球天光漫射 GI 场
	var rig: Node3D = Node3D.new()
	rig.name = "IndoorWindowLightingRig"

	var width_x: float = clampf(float(spec.get("width_m", 16.0)), 6.0, 32.0)
	var depth_z: float = clampf(float(spec.get("depth_m", 10.5)), 5.0, 24.0)
	var wall_h: float = clampf(float(spec.get("wall_height_m", 5.8)), 3.8, 7.8)
	var door_x: float = entrance_x(spec)
	var hx: float = width_x * 0.5
	var hz: float = depth_z * 0.5

	var raw_sun: Vector3 = dir_to_sun.normalized() if dir_to_sun.length_squared() > 0.0001 else Vector3(0.34, 0.79, 0.51).normalized()
	var real_sun_elev: float = raw_sun.y
	if raw_sun.y < 0.24:
		raw_sun = Vector3(raw_sun.x, 0.28, raw_sun.z).normalized()
	# 室内剖切空间外天穹位于后立面 (-Z) 半球，太阳方位角随 raw_sun.x 自东向西连续横扫；
	# 统一转换至室内天穹向量，确保同一时刻背阳墙面仅接收柔和天光漫反射而绝不投射对冲体积光束!
	var indoor_sun_up: Vector3 = Vector3(raw_sun.x, raw_sun.y, -absf(raw_sun.z)).normalized()
	var sun_to_sky_xz: Vector2 = Vector2(indoor_sun_up.x, indoor_sun_up.z)
	if sun_to_sky_xz.length_squared() > 0.0001:
		sun_to_sky_xz = sun_to_sky_xz.normalized()
	else:
		sun_to_sky_xz = Vector2(0.0, -1.0)

	var shaft_st: SurfaceTool = SurfaceTool.new()
	shaft_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_shafts: bool = false

	var throw_depth_scale: float = clampf(1.08 / maxf(indoor_sun_up.y, 0.34), 0.88, 1.95)

	var packed_win_pos_rot: Array[Vector4] = []
	var packed_win_size: Array[Vector4] = []
	var open_win_count: int = 0

	for w_rec_v in window_records:
		if not (w_rec_v is Dictionary):
			continue
		var w_rec: Dictionary = w_rec_v
		if bool(w_rec.get("closed", false)):
			continue
		open_win_count += 1
		var bid: String = String(w_rec.get("id", ""))
		var wp: Vector3 = w_rec.get("pos", Vector3.ZERO)
		var rot_y_deg: float = float(w_rec.get("rot_y", 0.0))
		var rot_rad: float = deg_to_rad(rot_y_deg)
		var wn: Vector3 = Vector3(sin(rot_rad), 0.0, cos(rot_rad)).normalized()
		if wn.length_squared() < 0.1:
			wn = Vector3(0.0, 0.0, 1.0)
			rot_rad = 0.0
		var win_tangent: Vector3 = Vector3(wn.z, 0.0, -wn.x).normalized()
		var outward_wall_normal_xz: Vector2 = Vector2(-wn.x, -wn.z).normalized()
		var sun_facing: float = sun_to_sky_xz.dot(outward_wall_normal_xz)
		var receives_direct_sun: bool = (sun_facing > 0.02)

		var default_aw: float = 2.42 if ("curtains" in bid or "bay" in bid) else 2.02
		var aperture_w: float = clampf(float(w_rec.get("aperture_w", default_aw)), 1.05, 4.40)
		var aperture_h: float = clampf(float(w_rec.get("aperture_h", 2.08)), 1.05, 3.20)
		var has_muntin: float = 0.0 if ("rose" in bid) else 1.0

		if packed_win_pos_rot.size() < 16:
			packed_win_pos_rot.append(Vector4(wp.x, maxf(wp.y, 1.65), wp.z, rot_rad))
			if receives_direct_sun:
				packed_win_size.append(Vector4(aperture_w * 0.5, aperture_h * 0.5, has_muntin, 1.0))
			else:
				# 背阳窗位保留柔和天光半球漫反射 (wsz.w = 0.68)，关闭直射四格阳斑 (wsz.y = 0.0)
				packed_win_size.append(Vector4(aperture_w * 0.5, 0.0, 0.0, 0.68))

		if not receives_direct_sun:
			continue

		var sun_lat: float = -(indoor_sun_up.x * win_tangent.x + indoor_sun_up.z * win_tangent.z)
		var lat_throw: float = sun_lat * 2.15
		var raw_fx: float = wp.x + wn.x * (1.92 * throw_depth_scale) + win_tangent.x * lat_throw
		var raw_fz: float = wp.z + wn.z * (1.92 * throw_depth_scale) + win_tangent.z * lat_throw
		var target_floor: Vector3 = Vector3(
			clampf(raw_fx, -hx + 0.95, hx - 0.95),
			0.04,
			clampf(raw_fz, -hz + 0.78, hz - 0.68)
		)
		var win_span_half: float = aperture_w * 0.44
		var win_h_half: float = aperture_h * 0.38
		var top_center: Vector3 = wp + wn * 0.18 + Vector3(0.0, 0.15, 0.0)
		_add_volumetric_window_beam(shaft_st, top_center, target_floor, win_tangent, wn, win_span_half, win_h_half)
		has_shafts = true

	# Keep the ambient fallback for rooms built without windows, never for drawn curtains.
	if window_records.is_empty():
		packed_win_pos_rot.append(Vector4(0.0, wall_h * 0.72, -hz + 0.5, 0.0))
		packed_win_size.append(Vector4(2.2, 0.0, 0.0, 0.78))

	if catalog != null:
		catalog.update_indoor_daylight_field(
			true,
			Vector3(hx, wall_h, hz),
			door_x,
			indoor_sun_up,
			packed_win_pos_rot,
			packed_win_size,
			real_sun_elev,
			open_win_count > 0,
			has_front_exit(spec)
		)

	if has_shafts and shaft_mat != null:
		var shaft_mi: MeshInstance3D = MeshInstance3D.new()
		shaft_mi.name = "VolumetricWindowLightShafts"
		shaft_st.index()
		shaft_mi.mesh = shaft_st.commit()
		shaft_mi.material_override = shaft_mat
		shaft_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rig.add_child(shaft_mi)

	return rig


static func _add_volumetric_window_beam(
	st: SurfaceTool,
	top_c: Vector3,
	bot_c: Vector3,
	tangent: Vector3,
	inward_n: Vector3,
	half_w: float,
	half_h: float
) -> void:
	var t_l: Vector3 = top_c - tangent * half_w + Vector3(0.0, half_h * 0.45, 0.0)
	var t_r: Vector3 = top_c + tangent * half_w + Vector3(0.0, half_h * 0.45, 0.0)
	var b_l: Vector3 = bot_c - tangent * (half_w * 1.24) + inward_n * 0.32
	var b_r: Vector3 = bot_c + tangent * (half_w * 1.24) + inward_n * 0.32
	_st_add_beam_quad(st, t_l, t_r, b_r, b_l)

	var t_u: Vector3 = top_c + Vector3(0.0, half_h * 0.82, 0.0)
	var t_d: Vector3 = top_c - Vector3(0.0, half_h * 0.72, 0.0)
	var b_f: Vector3 = bot_c + inward_n * 0.86
	var b_n: Vector3 = bot_c - inward_n * 0.68
	_st_add_beam_quad(st, t_u, t_d, b_n, b_f)


static func _st_add_beam_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3) -> void:
	var n: Vector3 = (v2 - v0).cross(v1 - v0).normalized()
	if n.length_squared() < 0.01:
		return
	st.set_normal(n); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(v0)
	st.set_normal(n); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(v1)
	st.set_normal(n); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(v2)
	st.set_normal(n); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(v0)
	st.set_normal(n); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(v2)
	st.set_normal(n); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(v3)


static func _add_collider(parent: Node3D, cname: String, size: Vector3, center: Vector3, layer_mask: int, meta_dict: Dictionary) -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = cname
	sb.collision_layer = layer_mask
	sb.collision_mask = 0
	sb.position = center
	for k in meta_dict.keys():
		sb.set_meta(String(k), meta_dict[k])
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	cs.shape = box
	sb.add_child(cs)
	parent.add_child(sb)


static func _st_add_box_bounds(st: SurfaceTool, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, uv: Vector2) -> void:
	if (x1 - x0) <= 0.002 or (y1 - y0) <= 0.002 or (z1 - z0) <= 0.002:
		return
	_st_add_box(
		st,
		Vector3(x1 - x0, y1 - y0, z1 - z0),
		Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5),
		uv
	)


static func _st_add_box(st: SurfaceTool, size: Vector3, center: Vector3, uv: Vector2, roll: float = 0.0) -> void:
	var basis: Basis = Basis(Vector3.BACK, roll)
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5

	var faces: Array = [
		[Vector3(0, 1, 0), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0, -1, 0), Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz)],
		[Vector3(0, 0, 1), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, -hy, hz)],
		[Vector3(0, 0, -1), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz), Vector3(-hx, -hy, -hz)],
		[Vector3(1, 0, 0), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(hx, -hy, -hz)],
		[Vector3(-1, 0, 0), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(-hx, hy, hz), Vector3(-hx, -hy, hz)]
	]

	for f in faces:
		var n: Vector3 = basis * (f[0] as Vector3)
		var v0: Vector3 = center + basis * (f[1] as Vector3)
		var v1: Vector3 = center + basis * (f[2] as Vector3)
		var v2: Vector3 = center + basis * (f[3] as Vector3)
		var v3: Vector3 = center + basis * (f[4] as Vector3)
		st.set_normal(n); st.set_uv(uv); st.add_vertex(v0)
		st.set_normal(n); st.set_uv(uv); st.add_vertex(v1)
		st.set_normal(n); st.set_uv(uv); st.add_vertex(v2)
		st.set_normal(n); st.set_uv(uv); st.add_vertex(v0)
		st.set_normal(n); st.set_uv(uv); st.add_vertex(v2)
		st.set_normal(n); st.set_uv(uv); st.add_vertex(v3)


# Low wainscoting with an open rail keeps the adjoining room in sight.
# The return projects along X to frame a walk-through opening beside the nook.
static func _add_partition(st: SurfaceTool, root: Node3D, spec: Dictionary, catalog: ValleyCatalog, th: Dictionary, hx: float, hz: float) -> void:
	if not (spec.get("partition") is Dictionary):
		return
	var wall: Dictionary = spec["partition"]
	var x: float = _finite_f(wall.get("x"), 0.0, -hx + 1.0, hx - 1.0)
	var end_z: float = _finite_f(wall.get("end_z"), -1.5, -hz + 0.8, hz - 1.5)
	var turn: float = _finite_f(wall.get("return_m"), 0.0, -hx - x, hx - x)
	var trim: Vector2 = catalog.get_ramp_uv(String(th["trim"]))
	var panel: Vector2 = catalog.get_ramp_uv(String(th["dado"]))
	var inset: Vector2 = catalog.get_ramp_uv(String(th["upper_wall"]))
	var corner: Vector3 = Vector3(x, 0.0, end_z)
	var segments: Array = [[Vector3(x, 0.0, -hz), corner], [corner, corner + Vector3.RIGHT * turn]]
	for i in range(segments.size()):
		var start: Vector3 = segments[i][0]
		var finish_p: Vector3 = segments[i][1]
		var span: float = start.distance_to(finish_p)
		if span < 0.25:
			continue
		var mid: Vector3 = (start + finish_p) * 0.5
		var along: Vector3 = start.direction_to(finish_p)
		var across: Vector3 = Vector3(along.z, 0.0, along.x).abs()
		var length: Vector3 = along.abs() * span
		_st_add_box(st, length + across * 0.20 + Vector3.UP * 0.96, mid + Vector3.UP * 0.48, panel)
		for y in [0.09, 0.96, 1.54]:
			_st_add_box(st, length + across * 0.26 + Vector3.UP * 0.12, mid + Vector3.UP * float(y), trim)
		var bays: int = maxi(1, roundi(span / 0.85))
		for b in range(bays):
			var post: Vector3 = start + along * (span * float(b) / float(bays))
			_st_add_box(st, Vector3(0.11, 1.55, 0.11), post + Vector3.UP * 0.775, trim)
			var center: Vector3 = post + along * (span * 0.5 / float(bays))
			_st_add_box(st, along.abs() * (span / float(bays) * 0.77) + across * 0.21 + Vector3.UP * 0.49, center + Vector3.UP * 0.53, inset)
		_st_add_box(st, Vector3(0.29, 1.72, 0.29), finish_p + Vector3.UP * 0.86, trim)
		_st_add_box(st, Vector3(0.36, 0.10, 0.36), finish_p + Vector3.UP * 1.74, panel)
		_add_collider(root, "Partition%d" % i, length + across * 0.28 + Vector3.UP * 1.6, mid + Vector3.UP * 0.8, 1, {"surface_kind": "partition"})


static func build_camp_tent_node(spec: Dictionary, catalog: ValleyCatalog) -> Node3D:
	## True A-frame warm canvas camping tent interior shell (cutaway slopes, pine rafters,
	## woven rush mat floor, rolled mesh back vent, overhead ridge lantern, tied-back entry flaps).
	var root: Node3D = Node3D.new()
	root.name = "ParametricRoomShell"

	var width_x: float = clampf(float(spec.get("width_m", 9.6)), 4.2, 12.0)
	var depth_z: float = clampf(float(spec.get("depth_m", 7.4)), 3.6, 10.0)
	var wall_h: float = clampf(float(spec.get("wall_height_m", 4.4)), 2.5, 5.4)
	var door_x: float = entrance_x(spec)
	var hx: float = width_x * 0.5
	var hz: float = depth_z * 0.5

	# 1. Woven rush mat floor using indoor_floor shader (palette: warm straw & sage weave)
	var floor_st: SurfaceTool = SurfaceTool.new()
	floor_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_add_box(floor_st, Vector3(width_x + 0.08, 0.08, depth_z + 0.08), Vector3(0.0, -0.04, 0.0), Vector2(0.5, 0.5))
	_st_add_box_bounds(floor_st, door_x - 1.10, door_x + 1.10, -0.08, 0.0, hz + 0.04, hz + 0.81, Vector2(0.5, 0.5))
	var floor_mi: MeshInstance3D = MeshInstance3D.new()
	floor_mi.name = "IndoorArtisanFloor"
	floor_st.index()
	floor_mi.mesh = floor_st.commit()
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat_style: Dictionary = {
		"floor_pattern": 2,
		"wood_primary": "#CBB98A",
		"wood_secondary": "#B5AE7E",
		"wood_border": "#7D5B42",
		"wood_inlay": "#E6D8B4",
		"wood_groove": "#8C7853",
	}
	var floor_mat: ShaderMaterial = catalog.get_indoor_floor_material(mat_style, hx, hz, door_x, [], Rect2())
	floor_mat.set_shader_parameter("has_front_exit", true)
	floor_mi.material_override = floor_mat
	root.add_child(floor_mi)

	# 2. Canvas tent shell, pine rafters, rolled vent, doorway flaps & coir exit mat
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv2(Vector2.ZERO)

	var uv_canvas: Vector2 = catalog.get_ramp_uv("wall_cream")
	var uv_canvas_warm: Vector2 = catalog.get_ramp_uv("wall_butter")
	var uv_sage: Vector2 = catalog.get_ramp_uv("wall_sage")
	var uv_pine: Vector2 = catalog.get_ramp_uv("wood_oak")
	var uv_pole: Vector2 = catalog.get_ramp_uv("wood_cedar")
	var uv_rope: Vector2 = catalog.get_ramp_uv("wood_dark")
	var uv_coral: Vector2 = catalog.get_ramp_uv("fabric_coral")
	var uv_vent_sky: Vector2 = catalog.get_ramp_uv("wall_sky")
	var uv_brass: Vector2 = catalog.get_ramp_uv("brass_gold")
	var uv_iron: Vector2 = catalog.get_ramp_uv("iron_dark")

	# Timber groundsheet plinth base rim (strictly recessed below y = -0.02 so ZERO Z-fighting with IndoorArtisanFloor at y = 0.00!)
	_st_add_box(st, Vector3(width_x + 0.52, 0.24, depth_z + 0.52), Vector3(0.0, -0.24, 0.0), uv_rope)
	_st_add_box(st, Vector3(width_x + 0.34, 0.10, depth_z + 0.34), Vector3(0.0, -0.07, 0.0), uv_pole)

	var skirt_h: float = 1.22
	var ridge_y: float = wall_h
	var dx_slope: float = hx + 0.08
	var dy_slope: float = ridge_y - skirt_h
	var slope_len: float = sqrt(dx_slope * dx_slope + dy_slope * dy_slope)
	var slope_ang: float = atan2(dy_slope, dx_slope) # radians from horizontal

	# Back gable triangular canvas wall (lower sage band + warm oat canvas + stepped gable peak, zero band overlap)
	var bz: float = -hz - 0.10
	_st_add_box(st, Vector3(width_x + 0.24, 0.56, 0.20), Vector3(0.0, 0.28, bz), uv_sage)
	_st_add_box(st, Vector3(width_x + 0.24, skirt_h - 0.56, 0.20), Vector3(0.0, 0.56 + (skirt_h - 0.56) * 0.5, bz), uv_canvas)
	var gable_bands: int = 10
	var band_h: float = (ridge_y - skirt_h) / float(gable_bands)
	for gi in range(gable_bands):
		var y0: float = skirt_h + float(gi) * band_h
		var frac: float = (float(gi) + 0.5) / float(gable_bands)
		var bw: float = maxf(0.28, (width_x + 0.24) * (1.0 - frac))
		var band_uv: Vector2 = uv_canvas if (gi % 2 == 0) else uv_canvas_warm
		_st_add_box(st, Vector3(bw, band_h, 0.18), Vector3(0.0, y0 + band_h * 0.5, bz), band_uv)

	# Rolled-up mesh camping vent window centered on back gable (soft sky mesh, no house muntins)
	var vent_y: float = 1.32
	var vent_w: float = 0.96
	var vent_h: float = 0.62
	var vent_bot: float = vent_y - vent_h * 0.5 - 0.05
	var vent_top: float = vent_y + vent_h * 0.5 + 0.19
	# Center back ridge pine mast (split cleanly below & above vent assembly) + horizontal seam trim
	if vent_bot > 0.04:
		_st_add_box_bounds(st, -0.07, 0.07, 0.005, vent_bot, bz + 0.105, bz + 0.245, uv_pole)
	if ridge_y > vent_top + 0.04:
		_st_add_box_bounds(st, -0.07, 0.07, vent_top, ridge_y, bz + 0.105, bz + 0.245, uv_pole)
	var seam_half_gap: float = vent_w * 0.5 + 0.08
	var back_half_w: float = (width_x + 0.26) * 0.5
	_st_add_box_bounds(st, -back_half_w, -seam_half_gap, skirt_h - 0.045, skirt_h + 0.045, bz - 0.115, bz + 0.135, uv_pine)
	_st_add_box_bounds(st, seam_half_gap, back_half_w, skirt_h - 0.045, skirt_h + 0.045, bz - 0.115, bz + 0.135, uv_pine)

	_st_add_box(st, Vector3(vent_w + 0.12, vent_h + 0.10, 0.07), Vector3(0.0, vent_y, bz + 0.14), uv_rope)
	_st_add_box(st, Vector3(vent_w, vent_h, 0.05), Vector3(0.0, vent_y, bz + 0.16), uv_vent_sky)
	# Rolled canvas bundle above vent + two dark leather straps
	_st_add_box(st, Vector3(vent_w + 0.16, 0.16, 0.16), Vector3(0.0, vent_y + vent_h * 0.5 + 0.11, bz + 0.18), uv_canvas_warm)
	for sx_strap in [-0.28, 0.28]:
		_st_add_box(st, Vector3(0.07, 0.20, 0.19), Vector3(sx_strap, vent_y + vent_h * 0.5 + 0.11, bz + 0.18), uv_rope)

	# Sloped A-frame left & right canvas walls:
	# Short rear gable canopy hood (z = -hz .. -hz + 0.56) + cleanly stepped low cutaway side walls
	# so -30 deg camera sees 100% of bed, crate table, lamp, book & trunk unobstructed.
	var hood_z0: float = -hz + 0.01
	var hood_z1: float = -hz + 0.56
	var hood_d: float = hood_z1 - hood_z0
	var hood_zc: float = (hood_z0 + hood_z1) * 0.5

	var mid_z0: float = hood_z1 + 0.005
	var mid_z1: float = 0.25
	var mid_d: float = mid_z1 - mid_z0
	var mid_zc: float = (mid_z0 + mid_z1) * 0.5

	var front_z0: float = mid_z1 + 0.07

	for side_s in [-1.0, 1.0]:
		var wx_edge: float = side_s * (hx + 0.08)
		var roll_a: float = -side_s * slope_ang
		# Rear vertical sidewall (starts cleanly in front of back wall z = -hz + 0.005 to avoid corner Z-fighting!)
		var side_z0: float = -hz + 0.005
		var side_z1: float = hz - 0.005
		_st_add_box_bounds(st, wx_edge - 0.07, wx_edge + 0.07, 0.005, 0.56, side_z0, side_z1, uv_sage)
		_st_add_box_bounds(st, wx_edge - 0.07, wx_edge + 0.07, 0.56, skirt_h, side_z0, mid_z1 - 0.07, uv_canvas)
		_st_add_box_bounds(st, wx_edge - 0.09, wx_edge + 0.09, skirt_h, skirt_h + 0.08, side_z0 + 0.04, mid_z1 - 0.075, uv_pine)
		_st_add_box_bounds(st, wx_edge - 0.09, wx_edge + 0.09, 0.56, 0.64, front_z0, side_z1, uv_pine)

		# Rear gable A-frame canvas hood rising smoothly to ridge (frames back gable + vent without blocking furniture)
		var mid_x_back: float = side_s * (hx + 0.08) * 0.5
		var mid_y_back: float = (skirt_h + ridge_y) * 0.5
		_st_add_box(st, Vector3(slope_len, 0.14, hood_d), Vector3(mid_x_back, mid_y_back, hood_zc), uv_canvas, roll_a)
		_st_add_box(st, Vector3(slope_len, 0.11, 0.11), Vector3(mid_x_back, mid_y_back - 0.07, hood_z1 - 0.04), uv_pole, roll_a)
		_st_add_box(st, Vector3(slope_len, 0.10, 0.10), Vector3(mid_x_back, mid_y_back - 0.07, -hz + 0.10), uv_pole, roll_a)

		# Mid cutaway wing (short 22% eave lip hinting the tent slope while leaving table/bed 100% open)
		var cut_frac: float = 0.22
		var cut_len: float = slope_len * cut_frac
		var mid_x_cut: float = side_s * ((hx + 0.08) * (1.0 - cut_frac * 0.5))
		var mid_y_cut: float = skirt_h + (ridge_y - skirt_h) * (cut_frac * 0.5)
		_st_add_box(st, Vector3(cut_len, 0.12, mid_d), Vector3(mid_x_cut, mid_y_cut, mid_zc), uv_canvas_warm, roll_a)
		var edge_x: float = side_s * ((hx + 0.08) * (1.0 - cut_frac))
		var edge_y: float = skirt_h + (ridge_y - skirt_h) * cut_frac
		_st_add_box(st, Vector3(0.10, 0.10, mid_d + 0.04), Vector3(edge_x, edge_y, mid_zc), uv_pine)

		# Pine corner posts at front & middle canvas joints
		_st_add_box(st, Vector3(0.13, skirt_h + 0.08, 0.13), Vector3(wx_edge, (skirt_h + 0.08) * 0.5, mid_z1), uv_pole)
		_st_add_box(st, Vector3(0.13, 0.68, 0.13), Vector3(wx_edge, 0.34, hz + 0.04), uv_pole)

	# Main overhead pine ridge beam spanning back gable canopy
	_st_add_box(st, Vector3(0.16, 0.16, hood_d + 0.22), Vector3(0.0, ridge_y - 0.04, hood_zc + 0.05), uv_pole)

	# Hanging enamel camp lantern suspended from rear ridge overhang (overhead, clear of vent & bed)
	var lant_z: float = hood_z1 - 0.12
	_st_add_box(st, Vector3(0.04, 0.36, 0.04), Vector3(0.0, ridge_y - 0.24, lant_z), uv_iron)
	_st_add_box(st, Vector3(0.28, 0.06, 0.28), Vector3(0.0, ridge_y - 0.42, lant_z), uv_coral)
	_st_add_box(st, Vector3(0.18, 0.20, 0.18), Vector3(0.0, ridge_y - 0.54, lant_z), uv_canvas_warm)
	_st_add_box(st, Vector3(0.22, 0.05, 0.22), Vector3(0.0, ridge_y - 0.65, lant_z), uv_brass)

	# Warm overhead lantern point light (gentle amber glow inside canvas tent)
	var camp_light := OmniLight3D.new()
	camp_light.name = "CampTentLanternLight"
	camp_light.position = Vector3(0.0, ridge_y - 0.60, lant_z + 0.55)
	camp_light.light_color = Color("#FFC67C")
	camp_light.light_energy = 1.15
	camp_light.omni_range = maxf(6.8, width_x * 0.96)
	camp_light.omni_attenuation = 1.20
	camp_light.shadow_enabled = false
	root.add_child(camp_light)

	# Clean low canvas threshold + grounded pine doorway posts (zero protruding mid-air flap strips!)
	var fz: float = hz + 0.08
	var gap_half: float = 1.08
	var left_w: float = maxf(0.2, (door_x - gap_half) - (-hx - 0.10))
	var right_w: float = maxf(0.2, (hx + 0.10) - (door_x + gap_half))
	_st_add_box(st, Vector3(left_w, 0.235, 0.16), Vector3(-hx - 0.10 + left_w * 0.5, 0.1225, fz), uv_sage)
	_st_add_box(st, Vector3(right_w, 0.235, 0.16), Vector3(door_x + gap_half + right_w * 0.5, 0.1225, fz), uv_sage)
	_st_add_box(st, Vector3(0.14, 0.30, 0.18), Vector3(door_x - gap_half - 0.06, 0.15, fz), uv_pole)
	_st_add_box(st, Vector3(0.14, 0.30, 0.18), Vector3(door_x + gap_half + 0.06, 0.15, fz), uv_pole)

	# Entrance step base & warm coir exit mat (strictly non-overlapping layers!)
	_st_add_box_bounds(st, door_x - 1.20, door_x + 1.20, -0.36, -0.08, hz + 0.26, hz + 0.84, uv_rope)
	_st_add_box(st, Vector3(1.66, 0.036, 0.76), Vector3(door_x, 0.024, hz - 0.42), uv_pine)
	_st_add_box(st, Vector3(1.38, 0.022, 0.56), Vector3(door_x, 0.053, hz - 0.42), uv_coral)

	st.index()
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "ParametricWallsAndTrim"
	mi.mesh = st.commit()
	mi.material_override = catalog.get_surface_material("palette", "warm", {}, false)
	root.add_child(mi)

	# Physics colliders matching indoor room contract
	_add_collider(root, "FloorCollider", Vector3(width_x, 0.24, depth_z), Vector3(0.0, -0.12, 0.0), 4, {"surface_kind": "floor"})
	_add_collider(root, "BackWallCollider", Vector3(width_x + 0.4, wall_h, 0.32), Vector3(0.0, wall_h * 0.5, -hz - 0.14), 1 | 2, {"surface_kind": "wall", "wall_face": "back"})
	_add_collider(root, "LeftWallCollider", Vector3(0.32, wall_h, depth_z + 0.4), Vector3(-hx - 0.14, wall_h * 0.5, 0.0), 1 | 2, {"surface_kind": "wall", "wall_face": "left"})
	_add_collider(root, "RightWallCollider", Vector3(0.32, wall_h, depth_z + 0.4), Vector3(hx + 0.14, wall_h * 0.5, 0.0), 1 | 2, {"surface_kind": "wall", "wall_face": "right"})
	_add_collider(root, "FrontLeftWall", Vector3(left_w, 1.4, 0.28), Vector3(-hx - 0.10 + left_w * 0.5, 0.7, fz), 1, {"surface_kind": "wall", "wall_face": "front"})
	_add_collider(root, "FrontRightWall", Vector3(right_w, 1.4, 0.28), Vector3(door_x + gap_half + right_w * 0.5, 0.7, fz), 1, {"surface_kind": "wall", "wall_face": "front"})

	var exit_target: String = String(spec.get("exit_portal_to", ""))
	_add_collider(root, "ExitMatPortal", Vector3(2.45, 0.42, 1.55), Vector3(door_x, 0.16, hz - 0.10), 16, {"portal_to": exit_target})
	enforce_shell_omni_light_budget(root)
	return root
