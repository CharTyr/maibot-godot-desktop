extends Node3D
## A small pool of procedural 3D sculpted ambient fauna (butterflies, skimmers, songbirds — ZERO BoxMesh)
## plus night fireflies. Their positions never enter navigation or saves.
const Bug3D = preload("res://scripts/isle/world/isle_critter_bug_3d.gd")

var butterflies := []
var skimmers := []
var birds := []
var sparks := []
var petals := PackedVector3Array()
var crowns := PackedVector3Array()
var pools := PackedVector3Array()
var lights := PackedVector3Array()
var glow := QuadMesh.new()
var terrain_grid: Variant = null
var building_boxes: Array[Dictionary] = []
var catalog: ValleyCatalog = null
@export var cam_pitch_deg: float = -28.5
@export var cam_yaw_deg: float = 0.0

const MIN_BIRD_ROOF_CLEAR_M := 0.92
const MIN_PATROL_GROUND_CLEAR_M := 0.26
const MIN_PATROL_BLDG_CLEAR_M := 0.36
const SONGBIRD_IDS: PackedStringArray = [
	"ambient_songbird_robin",
	"ambient_songbird_bluebird",
	"ambient_songbird_sparrow",
]


func _ready() -> void:
	glow.size = Vector2.ONE
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://shaders/firefly.gdshader")
	shader.render_priority = 6 # after the screen-reading ink pass, still depth tested
	glow.material = shader


func set_catalog(p_cat: ValleyCatalog) -> void:
	catalog = p_cat


func set_camera_angles(pitch_deg: float, yaw_deg: float) -> void:
	cam_pitch_deg = pitch_deg
	cam_yaw_deg = yaw_deg


func _resolve_camera_angles() -> Vector2:
	if is_inside_tree() and get_viewport() != null:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var rot := cam.global_rotation_degrees
			return Vector2(rot.x, rot.y)
	return Vector2(cam_pitch_deg, cam_yaw_deg)


func set_environment_obstacles(p_grid: Variant, p_bldg_boxes: Array[Dictionary]) -> void:
	terrain_grid = p_grid
	building_boxes = p_bldg_boxes


func has_perch_clearance(pt: Vector3, min_clear_m: float = 0.90) -> bool:
	for bx in building_boxes:
		var top_y: float = float(bx.get("top_y", 0.0))
		var min_y: float = float(bx.get("min_y", 0.0))
		if top_y >= pt.y - 0.25 and pt.y >= min_y - 0.40:
			var ctr: Vector2 = bx["center"]
			var axis: Vector2 = bx["axis"]
			var ortho: Vector2 = axis.orthogonal()
			var hw: float = float(bx["hw"])
			var hd: float = float(bx["hd"])
			var rel: Vector2 = Vector2(pt.x, pt.z) - ctr
			var dx: float = maxf(absf(axis.dot(rel)) - hw, 0.0)
			var dz: float = maxf(absf(ortho.dot(rel)) - hd, 0.0)
			if Vector2(dx, dz).length() < min_clear_m:
				return false
	return true


func _push_clear_of_buildings(p: Vector3, margin_m: float, taller_only: bool = false) -> Vector3:
	var out := p
	for bx in building_boxes:
		var top_y: float = float(bx.get("top_y", 0.0))
		var min_y: float = float(bx.get("min_y", 0.0))
		if taller_only:
			if top_y < out.y - 0.25 or out.y < min_y - 0.40:
				continue
		else:
			if out.y > top_y + 0.30 or out.y < min_y - 0.25:
				continue
		var ctr: Vector2 = bx["center"]
		var axis: Vector2 = bx["axis"]
		var ortho: Vector2 = axis.orthogonal()
		var hw: float = float(bx["hw"]) + margin_m
		var hd: float = float(bx["hd"]) + margin_m
		var rel: Vector2 = Vector2(out.x, out.z) - ctr
		var lx: float = axis.dot(rel)
		var lz: float = ortho.dot(rel)
		if absf(lx) < hw and absf(lz) < hd:
			var pen_x: float = hw - absf(lx)
			var pen_z: float = hd - absf(lz)
			if pen_x <= pen_z:
				lx = hw if lx >= 0.0 else -hw
			else:
				lz = hd if lz >= 0.0 else -hd
			var pushed_xz: Vector2 = ctr + axis * lx + ortho * lz
			out.x = pushed_xz.x
			out.z = pushed_xz.y
	return out


func _sample_ground_y(wx: float, wz: float, fallback_y: float) -> float:
	if terrain_grid != null:
		if terrain_grid.has_method("get_surface_height_at") and bool(terrain_grid.get("is_active")):
			return float(terrain_grid.call("get_surface_height_at", wx, wz))
		if terrain_grid.has_method("world_surface_y"):
			return float(terrain_grid.call("world_surface_y", wx, wz))
	return fallback_y


func _keep_patrol_waypoint_clear(anchor: Vector3, offset: Vector3) -> Vector3:
	var p := anchor + offset
	if terrain_grid != null:
		var has_h: bool = (terrain_grid.has_method("get_surface_height_at") and bool(terrain_grid.get("is_active"))) or terrain_grid.has_method("world_surface_y")
		if has_h:
			var anchor_gy := _sample_ground_y(anchor.x, anchor.z, anchor.y)
			var gy := _sample_ground_y(p.x, p.z, anchor.y)
			if gy > anchor_gy + 0.30 and p.y < gy + MIN_PATROL_GROUND_CLEAR_M:
				var mirrored := anchor + Vector3(-offset.x, offset.y, -offset.z)
				var m_gy := _sample_ground_y(mirrored.x, mirrored.z, anchor.y)
				if m_gy <= anchor_gy + 0.30 or mirrored.y >= m_gy + MIN_PATROL_GROUND_CLEAR_M:
					p = mirrored
				else:
					p = anchor + Vector3(offset.x * 0.20, offset.y, offset.z * 0.20)
	p = _push_clear_of_buildings(p, MIN_PATROL_BLDG_CLEAR_M, false)
	var final_gy := _sample_ground_y(p.x, p.z, anchor.y)
	if p.y < final_gy + MIN_PATROL_GROUND_CLEAR_M:
		p.y = final_gy + MIN_PATROL_GROUND_CLEAR_M
	return p


func _animal(type: String, i: int) -> Array:
	var root := Node3D.new()
	root.name = type + str(i)
	add_child(root)
	var item_id := "bug_ambient_butterfly_%d" % (i % 3)
	if type == "Bird":
		item_id = SONGBIRD_IDS[i % SONGBIRD_IDS.size()]
	elif type == "Skimmer":
		item_id = "bug_ambient_skimmer_%d" % (i % 2)
	var m3d := Bug3D.build_songbird_node(item_id, catalog, false) if type == "Bird" else Bug3D.build_bug_node(item_id, {}, catalog, false)
	for ch in m3d.find_children("*", "MeshInstance3D", true, false):
		(ch as MeshInstance3D).visibility_range_end = 44.0
	root.add_child(m3d)
	return [root, m3d]


func _pool(group: Array, count: int, type: String) -> void:
	while group.size() < count:
		group.append(_animal(type, group.size()))
	for parts in group:
		parts[0].visible = false


func populate(flowers: PackedVector3Array, trees: PackedVector3Array, reeds: PackedVector3Array, river: PackedVector3Array) -> void:
	petals = flowers
	var safe_crowns := PackedVector3Array()
	for pt in trees:
		if has_perch_clearance(pt, 0.90):
			safe_crowns.append(pt)
	crowns = safe_crowns
	pools = river
	lights = reeds.duplicate()
	lights.append_array(flowers)
	# Restrained ACNH-style decorative ambient wildlife caps
	_pool(butterflies, mini(2, petals.size()), "Butterfly")
	_pool(skimmers, mini(1, pools.size()), "Skimmer")
	_pool(birds, mini(2, crowns.size()), "Bird")
	while sparks.size() < mini(18, lights.size() * 2):
		var point := MeshInstance3D.new()
		point.mesh = glow
		point.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(point)
		sparks.append(point)
	for point in sparks:
		point.visible = false


func animate(t: float, night: float, rain: float, wind: float, hide_insects: bool = false) -> void:
	var day := night < 0.47 and rain < 0.14 and wind < 0.85
	var insect_day := day and (not hide_insects)
	var cam_ang := _resolve_camera_angles()
	var c_pitch := cam_ang.x
	var c_yaw := cam_ang.y
	for i in butterflies.size():
		var parts: Array = butterflies[i]
		if not insect_day or i >= petals.size():
			parts[0].visible = false
			continue
		var a := t * (0.86 + 0.083 * i) + i * 4.21
		var bloom := petals[int(float(i) * petals.size() / mini(petals.size(), 3))]
		var float_up := smoothstep(-0.78, 0.66, sin(a * 0.64))
		var r := 0.10 + float_up * 0.76
		var off_b := Vector3(r * sin(a), 0.14 + float_up * (0.69 + 0.23 * sin(a * 3.45)), r * cos(a) * 0.65)
		var p := _keep_patrol_waypoint_clear(bloom, off_b)
		var prev_p: Vector3 = parts[0].position
		parts[0].visible = true
		parts[0].position = p
		var mv := Vector2(p.x - prev_p.x, p.z - prev_p.z)
		var h_yaw := atan2(mv.x, mv.y) if mv.length_squared() > 0.00001 else a
		Bug3D.animate_bug_3d(parts[1] as Node3D, t, float(i) * 1.37, h_yaw, true)
	for i in skimmers.size():
		var parts: Array = skimmers[i]
		if not insect_day or i >= pools.size():
			parts[0].visible = false
			continue
		var a := t * (1.37 + i * 0.34) + i * 2.3
		var glide := a + 0.79 * sin(a)
		var pool_anchor := pools[int(pools.size() * (0.36 + 0.44 * i))]
		var off_sk := Vector3(0.86 * sin(glide), 0.56 + 0.21 * sin(2.8 * a), 0.75 * cos(glide))
		var p := _keep_patrol_waypoint_clear(pool_anchor, off_sk)
		var prev_p: Vector3 = parts[0].position
		parts[0].visible = true
		parts[0].position = p
		var mv := Vector2(p.x - prev_p.x, p.z - prev_p.z)
		var h_yaw := atan2(mv.x, mv.y) if mv.length_squared() > 0.00001 else glide
		Bug3D.animate_bug_3d(parts[1] as Node3D, t, float(i) * 2.13, h_yaw, true)
	for i in birds.size():
		var parts: Array = birds[i]
		if not day or i >= crowns.size():
			parts[0].visible = false
			continue
		var a := fposmod(t * 0.073 + 0.29 * i, 1.0)
		var perch_p := crowns[mini(crowns.size() - 1, int(crowns.size() * (0.28 + 0.31 * i)))]
		var p := perch_p
		var u := clampf((a - 0.46) / 0.54, 0.0, 1.0)
		parts[0].visible = true
		if u > 0.0:
			var turn := u * TAU
			p += Vector3(sin(turn) * 2.18, sin(PI * u) * 1.15, 1.87 * (1.0 - cos(turn)))
			p = _push_clear_of_buildings(p, MIN_BIRD_ROOF_CLEAR_M, true)
			var gy_b := _sample_ground_y(p.x, p.z, perch_p.y)
			if p.y < gy_b + 0.35:
				p.y = gy_b + 0.35
			var prev_p: Vector3 = parts[0].position
			parts[0].position = p
			var mv := Vector2(p.x - prev_p.x, p.z - prev_p.z)
			var h_yaw := atan2(mv.x, mv.y) if mv.length_squared() > 0.00001 else turn
			Bug3D.animate_bug_3d(parts[1] as Node3D, t, float(i) * 0.71, h_yaw, true)
		else:
			p = _push_clear_of_buildings(p, MIN_BIRD_ROOF_CLEAR_M, true)
			var hop := 0.17 * maxf(0.0, sin(t * 9.0)) * smoothstep(0.63, 0.95, sin(t * 2.4))
			p.y += hop
			parts[0].position = p
			Bug3D.animate_bug_3d(parts[1] as Node3D, t, float(i) * 0.71, 0.35 + sin(t * 1.1 + float(i)) * 0.45, false)
	for i in sparks.size():
		var point: MeshInstance3D = sparks[i]
		if hide_insects or night < 0.10 or rain > 0.24 or i >= lights.size() * 2:
			point.visible = false
			continue
		var a := t * (0.64 + 0.06 * (i % 6)) + 2.4 * i
		var blink := smoothstep(-0.81, 0.60, sin(a * 2.3)) * night
		point.visible = blink > 0.12
		var spark_anchor := lights[i % lights.size()]
		var off_sp := Vector3(1.12 * sin(a), 0.79 + 0.42 * cos(a * 1.38), 0.87 * cos(a * 0.73))
		point.position = _keep_patrol_waypoint_clear(spark_anchor, off_sp)
		point.scale = Vector3.ONE * (0.18 + 0.74 * blink)
		point.rotation_degrees = Vector3(c_pitch, c_yaw, 0.0)
