extends Node3D
class_name ValleyWeatherSystem
## Mai Valley v3 (r31) · 100% GPU 顶点着色器驱动零 CPU 开销四态像素天气与地面雨圈系统
## r31 升级:
##   - 地面雨滴涟漪 (GroundRainRipples) 自动避开水格 (交由 acnh_water.gdshader 原生同心水纹承载，彻底消除水陆双层雨圈叠影)
##   - 同时避开建筑主挑檐、L/T 侧翼挑檐及法式店篷/市集摊棚/遮阳伞/古井木顶遮蔽区

const WEATHER_PRESETS: Array[Dictionary] = [
	{"id": "clear_pollen",   "label": "晴午微尘"},
	{"id": "falling_leaves", "label": "微风落叶"},
	{"id": "summer_rain",    "label": "夏雨涟漪"},
	{"id": "soft_snow",      "label": "静谧初雪"}
]

var current_weather_id: String = "clear_pollen"
var is_indoor: bool = false
var current_biome_id: String = "meadow_summer"
var terrain_grid_ref = null
var isle_tile_map_ref: Variant = null
var _last_isle_ripple_origin: Vector3 = Vector3(99999.0, 0.0, 99999.0)
var cam_pitch_rad: float = -0.49
var cam_yaw_rad: float = 0.0
var focus_origin: Vector3 = Vector3.ZERO
var last_night_w: float = 0.0
var last_dusk_w: float = 0.0

var air_mm_inst: MultiMeshInstance3D
var ripple_mm_inst: MultiMeshInstance3D
var air_mat: ShaderMaterial
var ripple_mat: ShaderMaterial
var _quad_mesh: QuadMesh
var _leaf_mesh: ArrayMesh
var _roof_rects := PackedVector4Array()
var _roof_axes := PackedVector2Array()
var _roof_count := 0
var _canopy_rects := PackedVector4Array()
var _canopy_axes := PackedVector2Array()
var _canopy_count := 0
var ripple_positions := PackedVector3Array()


static func next_weather_id(cur_id: String) -> String:
	for i in range(WEATHER_PRESETS.size()):
		if String(WEATHER_PRESETS[i]["id"]) == cur_id:
			return String(WEATHER_PRESETS[(i + 1) % WEATHER_PRESETS.size()]["id"])
	return String(WEATHER_PRESETS[0]["id"])


static func get_weather_label(w_id: String) -> String:
	for w in WEATHER_PRESETS:
		if String(w["id"]) == w_id:
			return String(w["label"])
	return "晴午微尘"


var _last_cam_angles := Vector2(NAN, NAN)
var _last_tint_night: float = -1.0
var _last_tint_dusk: float = -1.0
var _last_tint_mode: String = ""

func set_camera_angles(pitch_deg: float, yaw_deg: float) -> void:
	var new_p := deg_to_rad(pitch_deg)
	var new_y := deg_to_rad(yaw_deg)
	if is_equal_approx(_last_cam_angles.x, new_p) and is_equal_approx(_last_cam_angles.y, new_y):
		return
	cam_pitch_rad = new_p
	cam_yaw_rad = new_y
	_last_cam_angles = Vector2(cam_pitch_rad, cam_yaw_rad)
	if air_mat != null:
		air_mat.set_shader_parameter("cam_angles", _last_cam_angles)


func set_focus_origin(pos: Vector3) -> void:
	if focus_origin.distance_squared_to(pos) < 1e-6 and _last_isle_ripple_origin.x < 90000.0:
		return
	focus_origin = pos
	if air_mat != null:
		air_mat.set_shader_parameter("focus_origin", focus_origin)
	if ripple_mat != null:
		ripple_mat.set_shader_parameter("focus_origin", focus_origin)
	var air_box := AABB(focus_origin + Vector3(-34.0, -6.0, -24.0), Vector3(68.0, 28.0, 48.0))
	var rip_box := AABB(focus_origin + Vector3(-34.0, -6.0, -24.0), Vector3(68.0, 20.0, 48.0))
	if air_mm_inst != null:
		air_mm_inst.custom_aabb = air_box
		if air_mm_inst.multimesh != null:
			air_mm_inst.multimesh.custom_aabb = air_box
	if ripple_mm_inst != null:
		ripple_mm_inst.custom_aabb = rip_box
		if ripple_mm_inst.multimesh != null:
			ripple_mm_inst.multimesh.custom_aabb = rip_box
	if isle_tile_map_ref != null and not is_indoor and current_weather_id == "summer_rain":
		if focus_origin.distance_squared_to(_last_isle_ripple_origin) >= 36.0:
			_rebuild_ripples()


func setup() -> void:
	set_process(false)
	var sh: Shader = load("res://shaders/weather_particle.gdshader")
	air_mat = ShaderMaterial.new()
	air_mat.shader = sh
	air_mat.render_priority = 5

	ripple_mat = ShaderMaterial.new()
	ripple_mat.shader = sh
	ripple_mat.render_priority = 5
	ripple_mat.set_shader_parameter("weather_mode", 5)

	_quad_mesh = QuadMesh.new()
	_quad_mesh.size = Vector2(1.0, 1.0)
	_leaf_mesh = _build_diamond_leaf_mesh()

	air_mm_inst = MultiMeshInstance3D.new()
	air_mm_inst.name = "AirWeatherParticles"
	air_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	air_mm_inst.material_override = air_mat
	air_mm_inst.custom_aabb = AABB(Vector3(-34.0, -4.0, -24.0), Vector3(68.0, 26.0, 48.0))
	var mm_air: MultiMesh = MultiMesh.new()
	mm_air.transform_format = MultiMesh.TRANSFORM_3D
	mm_air.use_custom_data = true
	mm_air.mesh = _quad_mesh
	air_mm_inst.multimesh = mm_air
	add_child(air_mm_inst)

	ripple_mm_inst = MultiMeshInstance3D.new()
	ripple_mm_inst.name = "GroundRainRipples"
	ripple_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ripple_mm_inst.material_override = ripple_mat
	ripple_mm_inst.custom_aabb = AABB(Vector3(-34.0, -4.0, -24.0), Vector3(68.0, 18.0, 48.0))
	var mm_rip: MultiMesh = MultiMesh.new()
	mm_rip.transform_format = MultiMesh.TRANSFORM_3D
	mm_rip.use_custom_data = true
	var pm_rip: PlaneMesh = PlaneMesh.new()
	pm_rip.size = Vector2(1.0, 1.0)
	mm_rip.mesh = pm_rip
	ripple_mm_inst.multimesh = mm_rip
	add_child(ripple_mm_inst)

	configure_weather("clear_pollen", false, "meadow_summer")


static func _build_diamond_leaf_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p_tip_l: Vector3 = Vector3(-0.52, 0.0, 0.0)
	var p_tip_r: Vector3 = Vector3(0.52, 0.0, 0.0)
	var p_top: Vector3 = Vector3(-0.04, 0.28, 0.05)
	var p_bot: Vector3 = Vector3(0.04, -0.28, -0.05)

	st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(p_tip_l)
	st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(p_top)
	st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(p_tip_r)

	st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(p_tip_l)
	st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(p_tip_r)
	st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(p_bot)
	return st.commit()


func set_rain_cover(
	rects: PackedVector4Array,
	axes: PackedVector2Array,
	count: int,
	canopy_rects: PackedVector4Array = PackedVector4Array(),
	canopy_axes: PackedVector2Array = PackedVector2Array(),
	canopy_count: int = 0
) -> void:
	_roof_rects = rects
	_roof_axes = axes
	_roof_count = count
	_canopy_rects = canopy_rects
	_canopy_axes = canopy_axes
	_canopy_count = canopy_count
	if not is_indoor and current_weather_id == "summer_rain":
		_rebuild_ripples()


func _under_eaves(point: Vector2) -> bool:
	for i in range(_roof_count):
		var rect := _roof_rects[i]
		var axis := _roof_axes[i]
		var z_axis := Vector2(-axis.y, axis.x)
		var d := point - Vector2(rect.x, rect.y)
		if absf(axis.dot(d)) < rect.z + 0.58 and absf(z_axis.dot(d)) < rect.w + 0.58:
			return true
	for ci in range(_canopy_count):
		var crect := _canopy_rects[ci]
		var caxis := _canopy_axes[ci]
		var cz_axis := Vector2(-caxis.y, caxis.x)
		var cd := point - Vector2(crect.x, crect.y)
		if absf(caxis.dot(cd)) < crect.z and absf(cz_axis.dot(cd)) < crect.w:
			return true
	return false


func _on_water(point: Vector2) -> bool:
	if isle_tile_map_ref != null:
		var ic: Vector2i = isle_tile_map_ref.world_to_cell(point.x, point.y)
		if not bool(isle_tile_map_ref.in_bounds(ic.x, ic.y)):
			return true
		return bool(isle_tile_map_ref.is_water_cell(ic.x, ic.y))
	if terrain_grid_ref != null and terrain_grid_ref.is_active:
		var cell: Vector2i = terrain_grid_ref.world_to_cell(point.x, point.y)
		return terrain_grid_ref.is_water(cell.x, cell.y)
	if point.y >= -4.05:
		var stream_x: float = 8.25 + sin(point.y * 0.34 - 0.7) * 0.95
		if absf(point.x - stream_x) < 1.22:
			return true
	return false


func _rebuild_ripples() -> void:
	var mm := ripple_mm_inst.multimesh
	# Keep the instance budget fixed. Reserve two impact points per nearby facade.
	const BUDGET := 96
	if mm.instance_count != BUDGET:
		mm.instance_count = BUDGET
	ripple_positions.resize(BUDGET)
	var use_isle := (isle_tile_map_ref != null)
	if use_isle:
		_last_isle_ripple_origin = focus_origin
	var nearby_roofs: PackedInt32Array = PackedInt32Array()
	for i_r in range(_roof_count):
		if nearby_roofs.size() >= 16:
			break
		if use_isle:
			var rr := _roof_rects[i_r]
			if absf(rr.x - focus_origin.x) > 18.0 + rr.z or absf(rr.y - focus_origin.z) > 14.0 + rr.w:
				continue
		nearby_roofs.append(i_r)
	var runoff_slots := nearby_roofs.size() * 2
	var used := 0
	for ri in range(BUDGET):
		var fr := float(ri)
		var point: Vector2
		if use_isle:
			point = Vector2(focus_origin.x - 16.0 + _hash(fr * 3.17 + 1.2) * 32.0, focus_origin.z - 12.0 + _hash(fr * 5.41 + 6.8) * 24.0)
		else:
			point = Vector2(-13.2 + _hash(fr * 3.17 + 1.2) * 26.4, -6.2 + _hash(fr * 5.41 + 6.8) * 16.8)
		var runoff := ri < runoff_slots
		if runoff:
			var i := nearby_roofs[ri >> 1]
			var rect := _roof_rects[i]
			var axis := _roof_axes[i]
			var z_axis := Vector2(-axis.y, axis.x)
			point = Vector2(rect.x, rect.y) + axis * (rect.z * (0.86 if ri % 2 else -0.86)) + z_axis * (rect.w + 0.72)
		if _under_eaves(point) or _on_water(point):
			continue
		var y := 1.32 if point.y < -4.05 else 0.0
		if use_isle:
			var ic: Vector2i = isle_tile_map_ref.world_to_cell(point.x, point.y)
			y = float(isle_tile_map_ref.cell_surface_y(ic.x, ic.y))
		elif terrain_grid_ref != null and terrain_grid_ref.is_active:
			y = terrain_grid_ref.get_surface_height_at(point.x, point.y)
		var phase := _hash(fr * 7.13 + 2.4)
		var speed := 1.15 + _hash(fr * 2.07) * 0.65
		ripple_positions[used] = Vector3(point.x, y + 0.05, point.y)
		mm.set_instance_transform(used, Transform3D(Basis.IDENTITY, ripple_positions[used]))
		mm.set_instance_custom_data(used, Color(phase, speed, 1.0 if runoff else 0.0, 0.0))
		used += 1
	ripple_positions.resize(used)
	mm.visible_instance_count = used
	ripple_mm_inst.visible = used > 0


func configure_weather(weather_id: String, indoor_flag: bool, biome_id: String) -> void:
	current_weather_id = weather_id
	is_indoor = indoor_flag
	current_biome_id = biome_id
	_last_tint_mode = ""
	_rebuild_particle_pools()


func apply_time_of_day_tint(night_w: float, dusk_w: float = 0.0) -> void:
	last_night_w = clampf(night_w, 0.0, 1.0)
	last_dusk_w = clampf(dusk_w, 0.0, 1.0)
	if air_mat == null or is_indoor:
		return
	if current_weather_id != "falling_leaves":
		return
	if _last_tint_mode == current_weather_id and absf(_last_tint_night - last_night_w) <= 0.002 and absf(_last_tint_dusk - last_dusk_w) <= 0.002:
		return
	_last_tint_mode = current_weather_id
	_last_tint_night = last_night_w
	_last_tint_dusk = last_dusk_w
	var palette_cols: Array[Color] = _get_tinted_mode_colors(current_weather_id, last_night_w, last_dusk_w)
	air_mat.set_shader_parameter("pal_count", palette_cols.size())
	for pi in range(5):
		var c: Color = palette_cols[pi % palette_cols.size()]
		air_mat.set_shader_parameter("pal_col_%d" % pi, c)


func _rebuild_particle_pools() -> void:
	air_mm_inst.visible = not is_indoor
	if is_indoor:
		air_mm_inst.multimesh.instance_count = 0
		ripple_mm_inst.multimesh.instance_count = 0
		ripple_mm_inst.visible = false
		ripple_positions.clear()
		return
	var effective_mode: String = current_weather_id
	var mode_idx: int = 1
	var count: int = 72

	if effective_mode == "clear_pollen":
		mode_idx = 1; count = 96
	elif effective_mode == "clear_winter":
		mode_idx = 1; count = 48
	elif effective_mode == "falling_leaves":
		mode_idx = 2; count = 128
	elif effective_mode == "summer_rain":
		mode_idx = 3; count = 260
	elif effective_mode == "soft_snow":
		mode_idx = 4; count = 80 if OS.has_feature("android") else 196

	var palette_cols: Array[Color] = _get_tinted_mode_colors(effective_mode, last_night_w, last_dusk_w)
	_last_tint_mode = effective_mode
	_last_tint_night = last_night_w
	_last_tint_dusk = last_dusk_w
	air_mat.set_shader_parameter("weather_mode", mode_idx)
	air_mat.set_shader_parameter("cam_angles", Vector2(cam_pitch_rad, cam_yaw_rad))
	air_mat.set_shader_parameter("focus_origin", focus_origin)
	if ripple_mat != null:
		ripple_mat.set_shader_parameter("focus_origin", focus_origin)
	air_mat.set_shader_parameter("pal_count", palette_cols.size())
	for pi in range(5):
		var c: Color = palette_cols[pi % palette_cols.size()]
		air_mat.set_shader_parameter("pal_col_%d" % pi, c)

	var mm_air: MultiMesh = air_mm_inst.multimesh
	var want_mesh: Mesh = _leaf_mesh if effective_mode == "falling_leaves" else _quad_mesh
	if mm_air.mesh != want_mesh:
		mm_air.instance_count = 0
		mm_air.mesh = want_mesh
	if mm_air.instance_count != count:
		mm_air.instance_count = count

	for i in range(count):
		var fi: float = float(i)
		var h1: float = _hash(fi * 1.37 + 0.1)
		var h2: float = _hash(fi * 2.93 + 3.7)
		var h3: float = _hash(fi * 4.19 + 9.2)
		mm_air.set_instance_transform(i, Transform3D.IDENTITY)
		mm_air.set_instance_custom_data(i, Color(h1, h2, h3, float(i % palette_cols.size())))

	var mm_rip: MultiMesh = ripple_mm_inst.multimesh
	if effective_mode == "summer_rain":
		_rebuild_ripples()
	else:
		ripple_positions.clear()
		mm_rip.visible_instance_count = -1
		mm_rip.instance_count = 0
		ripple_mm_inst.visible = false


func _get_tinted_mode_colors(mode: String, night_w: float, dusk_w: float) -> Array[Color]:
	var base_cols: Array[Color] = _get_mode_colors(mode)
	if mode != "falling_leaves" or (night_w <= 0.001 and dusk_w <= 0.001):
		return base_cols
	var out: Array[Color] = []
	for dc in base_cols:
		var dusk_leaf: Color = dc.lerp(Color("#C97452"), 0.24 * dusk_w)
		var night_moon_leaf: Color = Color(
			clampf(dc.r * 0.34 + 0.09, 0.12, 0.52),
			clampf(dc.g * 0.35 + 0.11, 0.13, 0.54),
			clampf(dc.b * 0.40 + 0.22, 0.18, 0.62),
			1.0
		)
		out.append(dusk_leaf.lerp(night_moon_leaf, night_w))
	return out


func _get_mode_colors(mode: String) -> Array[Color]:
	if mode == "clear_pollen":
		return [Color("#FFF9D6"), Color("#FAF4E6"), Color("#F6DC8C")]
	elif mode == "clear_winter":
		return [Color("#FDFBF4"), Color("#EAF3F8"), Color("#CFE1EE")]
	elif mode == "falling_leaves":
		if current_biome_id == "autumn_ochre":
			return [Color("#DC5B46"), Color("#EE8658"), Color("#B9483B"), Color("#FFF0A6"), Color("#D97A3E")]
		elif current_biome_id == "misty_coast":
			return [Color("#D4E0C8"), Color("#98CFC8"), Color("#FAF4E6"), Color("#DCD3EA")]
		else:
			return [Color("#C6CC62"), Color("#F292AF"), Color("#FFE082"), Color("#89A846")]
	elif mode == "summer_rain":
		return [Color("#D8EEFA"), Color("#B0CDE2"), Color("#EAF5FC")]
	else:
		return [Color("#FDFBF4"), Color("#EAF3F8"), Color("#CFE1EE")]


static func _hash(x: float) -> float:
	var s: float = sin(x * 12.9898 + 78.233) * 43758.5453
	return s - floorf(s)
