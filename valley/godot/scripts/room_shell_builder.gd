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
	var fw := front_wing(spec)
	var width_x := clampf(float(spec.get("width_m", 16.0)), 6.0, 32.0)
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
		for d in spec.room_doors:
			if d is Dictionary and d.get("side") in ["left", "right", "back"] and d.get("target") is String:
				result.append(d)
	return result


static func has_front_exit(spec: Dictionary) -> bool:
	var stairs = spec.get("stairs")
	return spec.get("exit_side", "front") == "front" and not (stairs is Dictionary and stairs.get("down", false))


static func room_door_center(spec: Dictionary, side: String) -> Vector3:
	if side == "back":
		return Vector3(0, 0, -float(spec.depth_m) * 0.5 + 0.24)
	var x := (float(spec.width_m) * 0.5 + 1.14) * (-1.0 if side == "left" else 1.0)
	return Vector3(x, 0.0, 0.35)


static func room_door_foot(spec: Dictionary, side: String) -> Vector3:
	var p := room_door_center(spec, side)
	if side == "back":
		return p + Vector3.BACK * 1.02
	return Vector3(p.x - signf(p.x) * 2.16, 0.0, p.z + 0.76)


static func _add_room_doors(st: SurfaceTool, root: Node3D, spec: Dictionary, catalog: ValleyCatalog, th: Dictionary) -> void:
	var trim := catalog.get_ramp_uv(th.trim)
	var wood := catalog.get_ramp_uv(th.floor_a)
	var lining := catalog.get_ramp_uv("wood_dark")
	var carpet := catalog.get_ramp_uv("fabric_teal")
	var gold := catalog.get_ramp_uv("fabric_ochre")
	var light := catalog.get_ramp_uv("wall_butter")
	for door in doors(spec):
		var p := room_door_center(spec, door.side)
		var back: bool = door.side == "back"
		var side := signf(p.x)
		# A short side passage projects beyond the cutaway. Its trigger is outside
		# the furnishing footprint so the player can always click through.
		if not back:
			_st_add_box(st, Vector3(2.64, 0.38, 2.36), p + Vector3(0, -0.21, 0.74), trim)
			_st_add_box(st, Vector3(1.70, 0.10, 1.36), p + Vector3(-side * 1.24, 0.043, 1.02), carpet)
			_st_add_box(st, Vector3(2.52, 0.12, 2.05), p + Vector3(0, -0.03, 0.78), wood)
			_st_add_box(st, Vector3(0.25, 0.56, 2.06), p + Vector3(side * 1.17, 0.28, 0.82), trim)
			_st_add_box(st, Vector3(0.30, 0.09, 2.08), p + Vector3(side * 1.17, 0.59, 0.82), wood)
		_st_add_box(st, Vector3(2.30, 3.55, 0.34), p + Vector3(0, 1.775, 0.04), trim)
		_st_add_box(st, Vector3(1.86, 2.94, 0.10), p + Vector3(0, 1.47, 0.24), lining)
		for s in [-1.0, 1.0]:
			_st_add_box(st, Vector3(0.23, 3.12, 0.27), p + Vector3(s * 1.00, 1.56, 0.31), wood)
			_st_add_box(st, Vector3(0.34, 0.35, 0.32), p + Vector3(s * 1.00, 0.175, 0.32), trim)
			_st_add_box(st, Vector3(0.38, 0.16, 0.35), p + Vector3(s * 0.97, 2.66, 0.31), gold)
			_st_add_box(st, Vector3(0.42, 0.15, 0.24), p + Vector3(s * 0.80, 2.84, 0.31), wood, -s * 0.67)
		_st_add_box(st, Vector3(2.56, 0.22, 0.62), p + Vector3(0, 3.51, 0.14), trim)
		_st_add_box(st, Vector3(2.30, 0.15, 0.50), p + Vector3(0, 3.05, 0.22), wood)
		_st_add_box(st, Vector3(1.70, 0.24, 0.15), p + Vector3(0, 3.26, 0.24), light)
		for x in [-0.53, 0.0, 0.53]:
			_st_add_box(st, Vector3(0.09, 0.26, 0.18), p + Vector3(x, 3.26, 0.28), trim)
		_st_add_box(st, Vector3(1.70, 0.075, 1.42), p + Vector3(0, 0.065, 0.99), carpet)
		_st_add_box(st, Vector3(1.70, 0.035, 0.12), p + Vector3(0, 0.12, 1.58), gold)
		for i in range(3):
			_st_add_box(st, Vector3(1.62, 0.08, 0.12), p + Vector3(0, 0.24 + i * 0.14, 0.62 - i * 0.12), wood)
		var uid: String = "room_door_" + door.side
		_add_collider(root, uid, Vector3(2.34, 3.65, 1.85), p + Vector3(0, 1.8, 0.81),
			ValleyPhysicsContract.LAYER_PORTAL_TRIGGER, {"portal_to": door.target, "bldg_id": uid})


# The same landing drives the treads, physics, placement and resident routing.
static func stair_rect(spec: Dictionary) -> Rect2:
	if not spec.get("stairs") is Dictionary:
		return Rect2()
	var wing := front_wing(spec)
	var door := entrance_x(spec)
	var left := snappedf(door - wing.position.x, 0.001)
	var right := snappedf(wing.end.x - door, 0.001)
	var span := minf(4.05, maxf(left, right) - 1.78)
	if not wing.has_area() or span <= 0.0:
		return Rect2()
	var depth := minf(1.65, wing.size.y * 0.85)
	return Rect2(door + (1.55 if right >= left else -1.55 - span), wing.get_center().y - depth / 2.0, span, depth)


static func stair_foot(spec: Dictionary) -> Vector3:
	var mid := stair_rect(spec).get_center()
	var door := entrance_x(spec)
	return Vector3(door + signf(mid.x - door) * 0.82, 0.0, mid.y)


static func _add_stairs(st: SurfaceTool, root: Node3D, spec: Dictionary, catalog: ValleyCatalog, th: Dictionary) -> void:
	var rect := stair_rect(spec)
	if not rect.has_area():
		return
	var down: bool = spec.stairs.get("down", false)
	var trim := catalog.get_ramp_uv(th.trim)
	var wood := catalog.get_ramp_uv(th.floor_a)
	var light := catalog.get_ramp_uv(th.upper_wall)
	var runner := catalog.get_ramp_uv(th.mat_a)
	var mid := Vector3(rect.get_center().x, 0.0, rect.get_center().y)
	var dir := signf(mid.x - entrance_x(spec))
	var count := clampi(roundi(rect.size.x / 0.425), 4, 10)
	var run := rect.size.x / count
	var rise := 0.23 if not down else -0.045
	var width := rect.size.y
	var h := 0.24 + absf(rise) * count
	var start := mid.x - dir * rect.size.x * 0.5
	for i in count:
		var x := start + dir * (i + 0.5) * run
		var y := (h + rise * i if down else rise * (i + 1))
		var top := Vector3(x, y, mid.z)
		_st_add_box(st, Vector3(run, y, width), top - Vector3.UP * y * 0.5, trim)
		_st_add_box(st, Vector3(run + 0.04, 0.09, width + 0.07), top, wood)
		_st_add_box(st, Vector3(run, 0.04, width * 0.58), top + Vector3.UP * 0.065, runner if not down else trim)
		_st_add_box(st, Vector3(0.055, 0.045, width), top + Vector3(-dir * run * 0.43, 0.06, 0), light)
		var post := top - Vector3.BACK * width * 0.47
		_st_add_box(st, Vector3(0.10, 0.88, 0.10), post + Vector3.UP * 0.44, trim)
		_st_add_box(st, Vector3(Vector2(run, rise).length() + 0.04, 0.12, 0.15), post + Vector3.UP * 0.88, wood, atan2(dir * rise, run))
		if i == 0 or i == count - 1:
			_st_add_box(st, Vector3(0.23, 1.04, 0.23), post + Vector3.UP * 0.52, trim)
			_st_add_box(st, Vector3(0.29, 0.17, 0.29), post + Vector3.UP * 1.05, light)
	# Direction plaque on the near stringer, legible at native pixel scale.
	var sign_pos := Vector3(mid.x + dir * rect.size.x * (0.0 if down else 0.23), 0.80, mid.z + width * 0.5 + 0.085)
	_st_add_box(st, Vector3(0.18, 0.7, 0.12), Vector3(sign_pos.x, 0.35, sign_pos.z), trim)
	_st_add_box(st, Vector3(1.00, 1.05, 0.13), sign_pos, trim)
	_st_add_box(st, Vector3(0.85, 0.90, 0.06), sign_pos + Vector3.BACK * 0.09, catalog.get_ramp_uv("fabric_teal"))
	var arrow_dir := -1.0 if down else 1.0
	var ivory := catalog.get_ramp_uv("wall_cream")
	_st_add_box(st, Vector3(0.14, 0.67, 0.04), sign_pos + Vector3.BACK * 0.14, ivory)
	for i in range(1, 3):
		for side in [-1.0, 1.0]:
			var offset := Vector3(side * i * 0.12, arrow_dir * (0.28 - i * 0.12), 0.14)
			_st_add_box(st, Vector3(0.14, 0.16, 0.04), sign_pos + offset, ivory)
	# In cutaway view the second floor has a balustrade instead of an exterior exit.
	if down:
		_st_add_box(st, Vector3(2.55, 0.6, 0.27), Vector3(entrance_x(spec), 0.3, front_z(spec) + 0.16), trim)
		_add_collider(root, "LandingRail", Vector3(2.6, 1.5, 0.27), Vector3(entrance_x(spec), 0.75, front_z(spec) + 0.16), 1, {})
	_add_collider(root, "StairBody", Vector3(rect.size.x, h, width), mid + Vector3.UP * h * 0.5, 1, {"surface_kind": "stairs"})
	_add_collider(root, "FloorStairs", Vector3(rect.size.x, h + 0.80, width + 0.30), mid + Vector3.UP * (h + 0.80) * 0.5 + Vector3.BACK * 0.15,
		ValleyPhysicsContract.LAYER_PORTAL_TRIGGER, {"portal_to": spec.stairs.target, "bldg_id": "floor_stairs"})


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
			var cx: float = float(ra[0])
			var cz: float = float(ra[1])
			var rw: float = maxf(float(ra[2]), 0.5)
			var rd: float = maxf(float(ra[3]), 0.5)
			min_x = cx - rw * 0.5
			max_x = cx + rw * 0.5
			min_z = cz - rd * 0.5
			max_z = cz + rd * 0.5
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
	var finish := Finishes.read(updated)
	var base_theme: String = finish.get("floor", updated.get("theme", "oak_warm"))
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
	var finish := Finishes.read(updated)
	var custom_wall := finish.has("paper") or finish.has("dado") or finish.has("motif")
	if theme_id.is_empty() or (theme_id == base_theme and not custom_wall) or not has_theme_id(theme_id):
		wz.erase(zone_key)
	else:
		wz[zone_key] = theme_id
	if wz.is_empty():
		updated.erase("wall_zones")
	else:
		updated["wall_zones"] = wz
	return updated


static func build_room_node(spec: Dictionary, catalog: ValleyCatalog) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "ParametricRoomShell"

	var width_x: float = clampf(float(spec.get("width_m", 16.0)), 6.0, 32.0)
	var depth_z: float = clampf(float(spec.get("depth_m", 10.5)), 5.0, 24.0)
	var wall_h: float = clampf(float(spec.get("wall_height_m", 5.8)), 3.8, 7.8)
	var fw: Rect2 = front_wing(spec)
	var has_wing: bool = fw.has_area()
	var front_exit := has_front_exit(spec)
	var eff_front_z: float = front_z(spec)
	var door_x: float = entrance_x(spec)
	var dado_h: float = clampf(wall_h * 0.34, 1.58, 2.18)

	var base_theme_id: String = String(spec.get("theme", "oak_warm"))
	var th: Dictionary = get_theme_by_id(base_theme_id)
	var finish := Finishes.read(spec)
	var floor_style := get_theme_by_id(finish.get("floor", base_theme_id)).duplicate()
	floor_style.floor_pattern = Finishes.LAYING.keys().find(finish.laying) if finish.has("laying") else th.floor_pattern
	var motif := Finishes.MOTIFS.keys().find(finish.get("motif", "plain"))
	var upper_ramp: String = String(finish.get("paper", spec.get("upper_wall_ramp", th["upper_wall"])))
	var dado_ramp: String = String(finish.get("dado", spec.get("dado_ramp", th["dado"])))
	var floor_a: String = floor_style.floor_a if finish.has("floor") else String(spec.get("floor_ramp_a", th["floor_a"]))
	var trim_ramp: String = String(finish.get("trim", spec.get("trim_ramp", th["trim"])))
	var mat_a: String = String(th["mat_a"])
	var mat_b: String = String(th["mat_b"])

	var wall_zones: Dictionary = spec.get("wall_zones", {}) if spec.get("wall_zones", null) is Dictionary else {}
	var floor_zones: Array[Dictionary] = normalize_floor_zones(spec)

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
		_st_add_box(floor_st, Vector3(2.54, 0.08, 0.96), Vector3(door_x, -0.04, hz + 0.44), Vector2(0.5, 0.5))
	var floor_mi: MeshInstance3D = MeshInstance3D.new()
	floor_mi.name = "IndoorArtisanFloor"
	floor_mi.mesh = floor_st.commit()
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var floor_mat := catalog.get_indoor_floor_material(floor_style, hx, hz, door_x, floor_zones, fw)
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
			st.set_uv2(Vector2(motif, 8))
		_st_add_box(st, Vector3(b_span, wall_h - dado_h, 0.32), Vector3(b_cx, dado_h + (wall_h - dado_h) * 0.5, bz - 0.01), catalog.get_ramp_uv(b_upper))
		st.set_uv2(Vector2.ZERO)
		_st_add_box(st, Vector3(b_span - 0.02, 0.14, 0.10), Vector3(b_cx, 0.27, bz + 0.15), catalog.get_ramp_uv(b_dado))
		_st_add_box(st, Vector3(b_span - 0.02, 0.14, 0.10), Vector3(b_cx, dado_h - 0.13, bz + 0.15), catalog.get_ramp_uv(b_dado))

	# 异色墙段交界处自动立起通高实木分界壁柱 (Pilaster Divider) + 梁托牛腿
	for split_i in [1, 2]:
		if bay_themes[split_i] != bay_themes[split_i - 1]:
			var sp_x: float = bay_x_edges[split_i]
			_st_add_box(st, Vector3(0.24, wall_h, 0.18), Vector3(sp_x, wall_h * 0.5, bz + 0.19), catalog.get_ramp_uv(trim_ramp))
			_st_add_box(st, Vector3(0.20, 0.42, 0.36), Vector3(sp_x, wall_h - 0.22, bz + 0.30), catalog.get_ramp_uv(trim_ramp))

	# 贯通全屋的实木踢脚线、立体腰线、上部挂镜线与顶角檐梁
	_st_add_box(st, Vector3(width_x + 0.74, 0.20, 0.38), Vector3(0.0, 0.10, bz + 0.03), catalog.get_ramp_uv(trim_ramp))
	_st_add_box(st, Vector3(width_x + 0.80, 0.15, 0.42), Vector3(0.0, dado_h, bz + 0.04), catalog.get_ramp_uv(trim_ramp))
	var pic_rail_y: float = dado_h + (wall_h - dado_h) * 0.74
	_st_add_box(st, Vector3(width_x + 0.74, 0.09, 0.37), Vector3(0.0, pic_rail_y, bz + 0.02), catalog.get_ramp_uv(trim_ramp))
	_st_add_box(st, Vector3(width_x + 0.88, 0.24, 0.48), Vector3(0.0, wall_h + 0.08, bz + 0.05), catalog.get_ramp_uv(trim_ramp))

	# 后墙凹凸护墙板立梃 (按所在开间自适应匹配护墙色带) 与木构主柱牛腿
	var n_stiles: int = maxi(6, int(round(width_x / 1.85)) + 1)
	for si in range(n_stiles):
		var sx_p: float = -hx + float(si) * (width_x / float(n_stiles - 1))
		var bay_idx: int = 0 if sx_p < bay_x_edges[1] else (2 if sx_p > bay_x_edges[2] else 1)
		var st_th: Dictionary = get_theme_by_id(bay_themes[bay_idx])
		var st_dado: String = dado_ramp if (bay_themes[bay_idx].is_empty()) else String(st_th["dado"])
		_st_add_box(st, Vector3(0.18, dado_h - 0.28, 0.10), Vector3(sx_p, 0.20 + (dado_h - 0.28) * 0.5, bz + 0.15), catalog.get_ramp_uv(st_dado))
		if si == 0 or si == n_stiles - 1 or (si % 2 == 0):
			_st_add_box(st, Vector3(0.24, wall_h, 0.15), Vector3(sx_p, wall_h * 0.5, bz + 0.18), catalog.get_ramp_uv(trim_ramp))
			_st_add_box(st, Vector3(0.20, 0.42, 0.36), Vector3(sx_p, wall_h - 0.22, bz + 0.30), catalog.get_ramp_uv(trim_ramp))

	# 左右阶梯斜切剖面侧墙 (支持 `left` 与 `right` 独立主题涂刷)
	var segs: int = 4
	var seg_d: float = depth_z / float(segs)
	var seg_hs: Array[float] = [wall_h, wall_h * 0.74, wall_h * 0.44, 0.48]
	var left_side_dado: String = dado_ramp
	var right_side_dado: String = dado_ramp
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

		var wx: float = side_s * (hx + 0.18)
		var inward_x: float = -side_s * 0.14
		_st_add_box(st, Vector3(0.12, 0.20, depth_z), Vector3(wx + inward_x, 0.10, 0.0), catalog.get_ramp_uv(trim_ramp))
		var has_passage := doors(spec).any(func(d): return d.side == side_key)
		for gi in range(segs):
			if has_passage and gi == 2:
				continue
			var sh: float = seg_hs[gi]
			var gz: float = -hz + (float(gi) + 0.5) * seg_d
			var d_part: float = minf(sh, dado_h)
			_st_add_box(st, Vector3(0.34, d_part, seg_d + 0.04), Vector3(wx, d_part * 0.5, gz), catalog.get_ramp_uv(s_dado))
			if sh >= dado_h - 0.05:
				_st_add_box(st, Vector3(0.10, 0.14, seg_d * 0.96), Vector3(wx + inward_x, dado_h, gz), catalog.get_ramp_uv(trim_ramp))
			if sh > dado_h + 0.05:
				var u_part: float = sh - dado_h
				if motif > 0 and side_tid.is_empty():
					st.set_uv2(Vector2(motif, 9))
				_st_add_box(st, Vector3(0.32, u_part, seg_d + 0.02), Vector3(wx, dado_h + u_part * 0.5, gz), catalog.get_ramp_uv(s_upper))
				st.set_uv2(Vector2.ZERO)
			_st_add_box(st, Vector3(0.42, 0.14, seg_d + 0.10), Vector3(wx, sh + 0.05, gz), catalog.get_ramp_uv(trim_ramp))

	# 前景低矮剖切压唇、可选前伸翼房外轮廓与玄关踏步迎宾垫
	var gap_half: float = 1.48
	var fz: float = hz + 0.18
	var wfz: float = eff_front_z + 0.18
	var left_span: float = (door_x - gap_half) - (-hx)
	var right_span: float = hx - (door_x + gap_half)
	var left_cx: float = -hx + left_span * 0.5
	var right_cx: float = (door_x + gap_half) + right_span * 0.5

	if not has_wing and not front_exit:
		_st_add_box(st, Vector3(width_x + 0.76, 0.42, 0.36), Vector3(0, 0.21, fz), catalog.get_ramp_uv(dado_ramp))
		_st_add_box(st, Vector3(width_x + 0.88, 0.12, 0.44), Vector3(0, 0.44, fz), catalog.get_ramp_uv(trim_ramp))
	elif not has_wing:
		_st_add_box(st, Vector3(left_span + 0.38, 0.42, 0.36), Vector3(left_cx, 0.21, fz), catalog.get_ramp_uv(dado_ramp))
		_st_add_box(st, Vector3(left_span + 0.44, 0.12, 0.44), Vector3(left_cx, 0.44, fz), catalog.get_ramp_uv(trim_ramp))
		_st_add_box(st, Vector3(right_span + 0.38, 0.42, 0.36), Vector3(right_cx, 0.21, fz), catalog.get_ramp_uv(dado_ramp))
		_st_add_box(st, Vector3(right_span + 0.44, 0.12, 0.44), Vector3(right_cx, 0.44, fz), catalog.get_ramp_uv(trim_ramp))

		_st_add_box(st, Vector3(2.96, 0.40, 1.15), Vector3(door_x, -0.26, fz + 0.38), catalog.get_ramp_uv(trim_ramp))
		_st_add_box(st, Vector3(2.58, 0.06, 0.14), Vector3(door_x, 0.01, hz + 0.02), catalog.get_ramp_uv(floor_a))
		_st_add_box(st, Vector3(1.85, 0.045, 0.92), Vector3(door_x, 0.022, hz - 0.62), catalog.get_ramp_uv(mat_a))
		_st_add_box(st, Vector3(1.58, 0.055, 0.68), Vector3(door_x, 0.028, hz - 0.62), catalog.get_ramp_uv(mat_b))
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

		# 2c. 翼房正面左右低墙 + 压唇 + 内侧踢脚收口 (为 door_x 保留 2.58m 门洞)
		var wf_l_wall_x0: float = (-hx - 0.01) if left_aligned else w_x0
		var wf_r_wall_x1: float = (hx + 0.01) if right_aligned else w_x1
		var wf_l_cap_x0: float = (-hx + 0.03) if left_aligned else (w_x0 + 0.04)
		var wf_r_cap_x1: float = (hx - 0.03) if right_aligned else (w_x1 - 0.04)
		var wf_l_base_x0: float = (-hx + 0.02) if left_aligned else (w_x0 + 0.02)
		var wf_r_base_x1: float = (hx - 0.02) if right_aligned else (w_x1 - 0.02)

		_st_add_box_bounds(st, wf_l_wall_x0, door_x - 1.29, 0.0, 0.42, eff_front_z, eff_front_z + 0.36, dado_uv)
		_st_add_box_bounds(st, wf_l_cap_x0, door_x - 1.26, 0.38, 0.50, eff_front_z - 0.04, eff_front_z + 0.40, trim_uv)
		_st_add_box_bounds(st, wf_l_base_x0, door_x - 1.29, 0.0, 0.20, eff_front_z - 0.02, eff_front_z + 0.04, trim_uv)

		_st_add_box_bounds(st, door_x + 1.29, wf_r_wall_x1, 0.0, 0.42, eff_front_z, eff_front_z + 0.36, dado_uv)
		_st_add_box_bounds(st, door_x + 1.26, wf_r_cap_x1, 0.38, 0.50, eff_front_z - 0.04, eff_front_z + 0.40, trim_uv)
		_st_add_box_bounds(st, door_x + 1.29, wf_r_base_x1, 0.0, 0.20, eff_front_z - 0.02, eff_front_z + 0.04, trim_uv)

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

		# 出口门洞两侧实木矮门垛
		_st_add_box_bounds(st, door_x - 1.44, door_x - 1.24, 0.0, 0.56, eff_front_z - 0.05, eff_front_z + 0.41, trim_uv)
		_st_add_box_bounds(st, door_x - 1.47, door_x - 1.21, 0.56, 0.62, eff_front_z - 0.08, eff_front_z + 0.44, trim_uv)
		_st_add_box_bounds(st, door_x + 1.24, door_x + 1.44, 0.0, 0.56, eff_front_z - 0.05, eff_front_z + 0.41, trim_uv)
		_st_add_box_bounds(st, door_x + 1.21, door_x + 1.47, 0.56, 0.62, eff_front_z - 0.08, eff_front_z + 0.44, trim_uv)

		if front_exit:
			# 2e. 出口底座、门槛条与迎宾垫随翼房外移至 eff_front_z
			_st_add_box(st, Vector3(2.96, 0.40, 1.15), Vector3(door_x, -0.26, wfz + 0.38), trim_uv)
			_st_add_box(st, Vector3(2.58, 0.06, 0.14), Vector3(door_x, 0.01, eff_front_z + 0.02), catalog.get_ramp_uv(floor_a))
			_st_add_box(st, Vector3(1.85, 0.045, 0.92), Vector3(door_x, 0.022, eff_front_z - 0.62), catalog.get_ramp_uv(mat_a))
			_st_add_box(st, Vector3(1.58, 0.055, 0.68), Vector3(door_x, 0.028, eff_front_z - 0.62), catalog.get_ramp_uv(mat_b))

	_add_room_doors(st, root, spec, catalog, th)
	_add_stairs(st, root, spec, catalog, th)
	_add_partition(st, root, spec, catalog, th, hx, hz)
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
	_add_collider(root, "LeftWallCollider", Vector3(0.38, wall_h, depth_z + 0.4), Vector3(-hx - 0.18, wall_h * 0.5, 0.0), 1 | 2, {"surface_kind": "wall", "wall_face": "left"})
	_add_collider(root, "RightWallCollider", Vector3(0.38, wall_h, depth_z + 0.4), Vector3(hx + 0.18, wall_h * 0.5, 0.0), 1 | 2, {"surface_kind": "wall", "wall_face": "right"})
	if not has_wing and not front_exit:
		_add_collider(root, "FrontWall", Vector3(width_x, 1.8, 0.36), Vector3(0, 0.9, fz), 1, {"surface_kind": "wall", "wall_face": "front"})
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
		var wf_l_x0: float = w_x0 - 0.36
		var wf_l_x1: float = door_x - gap_half
		if (wf_l_x1 - wf_l_x0) > 0.10:
			_add_collider(root, "FrontLeftWall", Vector3(wf_l_x1 - wf_l_x0, 1.8, 0.36), Vector3((wf_l_x0 + wf_l_x1) * 0.5, 0.9, wfz), 1, {"surface_kind": "wall", "wall_face": "front"})
		var wf_r_x0: float = door_x + gap_half
		var wf_r_x1: float = w_x1 + 0.36
		if (wf_r_x1 - wf_r_x0) > 0.10:
			_add_collider(root, "FrontRightWall", Vector3(wf_r_x1 - wf_r_x0, 1.8, 0.36), Vector3((wf_r_x0 + wf_r_x1) * 0.5, 0.9, wfz), 1, {"surface_kind": "wall", "wall_face": "front"})

	var exit_target: String = String(spec.get("exit_portal_to", "res://scenes_data/01_outdoor_village.json"))
	if front_exit:
		_add_collider(root, "ExitMatPortal", Vector3(2.85, 0.42, 1.85), Vector3(door_x, 0.16, eff_front_z - 0.15), 16, {"portal_to": exit_target})

	return root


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

	var sun_up: Vector3 = dir_to_sun.normalized()
	if sun_up.y < 0.24:
		sun_up = Vector3(sun_up.x, 0.28, sun_up.z).normalized()

	var shaft_st: SurfaceTool = SurfaceTool.new()
	shaft_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_shafts: bool = false

	var throw_depth_scale: float = clampf(1.08 / maxf(sun_up.y, 0.34), 0.88, 1.95)

	var packed_win_pos_rot: Array[Vector4] = []
	var packed_win_size: Array[Vector4] = []

	for w_rec_v in window_records:
		if not (w_rec_v is Dictionary):
			continue
		var w_rec: Dictionary = w_rec_v
		if w_rec.get("closed", false):
			continue
		var bid: String = String(w_rec.get("id", ""))
		var wp: Vector3 = w_rec.get("pos", Vector3.ZERO)
		var rot_y_deg: float = float(w_rec.get("rot_y", 0.0))
		var rot_rad: float = deg_to_rad(rot_y_deg)
		var wn: Vector3 = Vector3(sin(rot_rad), 0.0, cos(rot_rad)).normalized()
		if wn.length_squared() < 0.1:
			wn = Vector3(0.0, 0.0, 1.0)
			rot_rad = 0.0
		var win_tangent: Vector3 = Vector3(wn.z, 0.0, -wn.x).normalized()

		var default_aw: float = 2.42 if ("curtains" in bid or "bay" in bid) else 2.02
		var aperture_w: float = clampf(float(w_rec.get("aperture_w", default_aw)), 1.05, 4.40)
		var aperture_h: float = clampf(float(w_rec.get("aperture_h", 2.08)), 1.05, 3.20)
		var has_muntin: float = 0.0 if ("rose" in bid) else 1.0

		if packed_win_pos_rot.size() < 16:
			packed_win_pos_rot.append(Vector4(wp.x, maxf(wp.y, 1.65), wp.z, rot_rad))
			packed_win_size.append(Vector4(aperture_w * 0.5, aperture_h * 0.5, has_muntin, 1.0))

		var sun_lat: float = -(sun_up.x * win_tangent.x + sun_up.z * win_tangent.z)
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
			sun_up,
			packed_win_pos_rot,
			packed_win_size
		)

	if has_shafts and shaft_mat != null:
		var shaft_mi: MeshInstance3D = MeshInstance3D.new()
		shaft_mi.name = "VolumetricWindowLightShafts"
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
	var basis := Basis(Vector3.BACK, roll)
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
	if not spec.get("partition") is Dictionary:
		return
	var wall: Dictionary = spec.partition
	var x := ValleyHomePackage._finite_f(wall.get("x"), 0.0, -hx + 1.0, hx - 1.0)
	var end_z := ValleyHomePackage._finite_f(wall.get("end_z"), -1.5, -hz + 0.8, hz - 1.5)
	var turn := ValleyHomePackage._finite_f(wall.get("return_m"), 0.0, -hx - x, hx - x)
	var trim := catalog.get_ramp_uv(th.trim)
	var panel := catalog.get_ramp_uv(th.dado)
	var inset := catalog.get_ramp_uv(th.upper_wall)
	var corner := Vector3(x, 0.0, end_z)
	var segments := [[Vector3(x, 0.0, -hz), corner], [corner, corner + Vector3.RIGHT * turn]]
	for i in range(segments.size()):
		var start: Vector3 = segments[i][0]
		var finish: Vector3 = segments[i][1]
		var span := start.distance_to(finish)
		if span < 0.25:
			continue
		var mid := (start + finish) * 0.5
		var along := start.direction_to(finish)
		var across := Vector3(along.z, 0, along.x).abs()
		var length := along.abs() * span
		_st_add_box(st, length + across * 0.20 + Vector3.UP * 0.96, mid + Vector3.UP * 0.48, panel)
		for y in [0.09, 0.96, 1.54]:
			_st_add_box(st, length + across * 0.26 + Vector3.UP * 0.12, mid + Vector3.UP * y, trim)
		var bays := maxi(1, roundi(span / 0.85))
		for b in range(bays):
			var post := start + along * (span * b / bays)
			_st_add_box(st, Vector3(0.11, 1.55, 0.11), post + Vector3.UP * 0.775, trim)
			var center := post + along * (span * 0.5 / bays)
			_st_add_box(st, along.abs() * (span / bays * 0.77) + across * 0.21 + Vector3.UP * 0.49, center + Vector3.UP * 0.53, inset)
		_st_add_box(st, Vector3(0.29, 1.72, 0.29), finish + Vector3.UP * 0.86, trim)
		_st_add_box(st, Vector3(0.36, 0.10, 0.36), finish + Vector3.UP * 1.74, panel)
		_add_collider(root, "Partition%d" % i, length + across * 0.28 + Vector3.UP * 1.6, mid + Vector3.UP * 0.8, 1, {"surface_kind": "partition"})
