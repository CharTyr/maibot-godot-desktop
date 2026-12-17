extends Node3D
## A small pool of articulated animals. Their positions never enter navigation or saves.
var butterflies := []
var skimmers := []
var birds := []
var sparks := []
var petals := PackedVector3Array()
var crowns := PackedVector3Array()
var pools := PackedVector3Array()
var lights := PackedVector3Array()
var meshes := {}
var glow := QuadMesh.new()
var terrain_grid: ValleyTerrainGrid = null
var building_boxes: Array[Dictionary] = []

const MIN_BIRD_ROOF_CLEAR_M := 0.92
const MIN_PATROL_GROUND_CLEAR_M := 0.26
const MIN_PATROL_BLDG_CLEAR_M := 0.36


func _ready() -> void:
	glow.size = Vector2.ONE
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://shaders/firefly.gdshader")
	shader.render_priority = 6 # after the screen-reading ink pass, still depth tested
	glow.material = shader


func set_environment_obstacles(p_grid: ValleyTerrainGrid, p_bldg_boxes: Array[Dictionary]) -> void:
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
	if terrain_grid != null and terrain_grid.is_active:
		return terrain_grid.get_surface_height_at(wx, wz)
	return fallback_y


func _keep_patrol_waypoint_clear(anchor: Vector3, offset: Vector3) -> Vector3:
	var p := anchor + offset
	if terrain_grid != null and terrain_grid.is_active:
		var anchor_gy := terrain_grid.get_surface_height_at(anchor.x, anchor.z)
		var gy := terrain_grid.get_surface_height_at(p.x, p.z)
		# If horizontal patrol swings into an adjacent elevated cliff wall, reflect/shrink away from the cliff face first
		if gy > anchor_gy + 0.30 and p.y < gy + MIN_PATROL_GROUND_CLEAR_M:
			var mirrored := anchor + Vector3(-offset.x, offset.y, -offset.z)
			var m_gy := terrain_grid.get_surface_height_at(mirrored.x, mirrored.z)
			if m_gy <= anchor_gy + 0.30 or mirrored.y >= m_gy + MIN_PATROL_GROUND_CLEAR_M:
				p = mirrored
			else:
				p = anchor + Vector3(offset.x * 0.20, offset.y, offset.z * 0.20)
	p = _push_clear_of_buildings(p, MIN_PATROL_BLDG_CLEAR_M, false)
	var final_gy := _sample_ground_y(p.x, p.z, anchor.y)
	if p.y < final_gy + MIN_PATROL_GROUND_CLEAR_M:
		p.y = final_gy + MIN_PATROL_GROUND_CLEAR_M
	return p


func _shape(parent: Node3D, pos: Vector3, size: Vector3, tint: String) -> MeshInstance3D:
	if not meshes.has(tint):
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE * 0.88
		var mat := StandardMaterial3D.new()
		var raw_c := Color(tint)
		mat.albedo_color = Color(maxf(raw_c.r, 0.06), maxf(raw_c.g, 0.05), maxf(raw_c.b, 0.05), 1.0)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.material = mat
		meshes[tint] = mesh
	var part := MeshInstance3D.new()
	part.mesh = meshes[tint]
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.visibility_range_end = 44.0
	parent.add_child(part)
	part.position = pos
	part.scale = size
	return part


func _animal(type: String, i: int) -> Array:
	var root := Node3D.new()
	root.name = type + str(i)
	add_child(root)
	var pivots := [root]
	if type == "Bird":
		_shape(root, Vector3(0, 0.18, 0), Vector3(0.45, 0.43, 0.61), "b86c39")
		_shape(root, Vector3(0, 0.15, 0.14), Vector3(0.41, 0.37, 0.49), "ffe9b9")
		_shape(root, Vector3(0, 0.38, 0.21), Vector3(0.41, 0.39, 0.42), "784b32")
		_shape(root, Vector3(0, 0.34, 0.44), Vector3(0.14, 0.10, 0.23), "f6ad43")
		_shape(root, Vector3(0, 0.19, -0.37), Vector3(0.24, 0.10, 0.50), "503e36").rotation.x = 0.39
	else:
		_shape(root, Vector3.ZERO, Vector3(0.09, 0.105, 0.76 if type == "Skimmer" else 0.39), "226779" if type == "Skimmer" else "573645")
	for s in [-1, 1]:
		var joint := Node3D.new()
		root.add_child(joint)
		pivots.append(joint)
		match type:
			"Bird":
				_shape(root, Vector3(0.14 * s, 0.42, 0.346), Vector3.ONE * 0.092, "241e26")
				joint.position = Vector3(0.155 * s, 0.26, 0.0)
				_shape(joint, Vector3(0.23 * s, 0, -0.11), Vector3(0.60, 0.126, 0.35), "604538")
			"Skimmer":
				for h in [-1, 1]:
					_shape(joint, Vector3(0.25 * s, 0, h * 0.093 + 0.085), Vector3(0.49, 0.054, 0.13), "b4fafa").rotation.y = -0.24 * s * h
			_:
				_shape(joint, Vector3(0.21 * s, 0, 0.08), Vector3(0.42, 0.067, 0.34), ["ffbc35", "ffefb2", "ffa581"][i]).rotation.y = -s * 0.51
				_shape(joint, Vector3(0.16 * s, 0, -0.092), Vector3(0.29, 0.07, 0.25), ["ef692c", "ffb05a", "ed5973"][i])
	return pivots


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
	_pool(butterflies, mini(3, petals.size()), "Butterfly")
	_pool(skimmers, mini(2, pools.size()), "Skimmer")
	_pool(birds, mini(2, crowns.size()), "Bird")
	while sparks.size() < mini(18, lights.size() * 2):
		var point := MeshInstance3D.new()
		point.mesh = glow
		point.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(point)
		sparks.append(point)
	for point in sparks:
		point.visible = false


func _pose(parts: Array, p: Vector3, yaw: float, flap: float) -> void:
	parts[0].visible = true
	parts[0].position = p
	parts[0].rotation.y = yaw
	parts[1].rotation.z = -flap
	parts[2].rotation.z = flap


func animate(t: float, night: float, rain: float, wind: float, hide_insects: bool = false) -> void:
	var day := night < 0.47 and rain < 0.14 and wind < 0.85
	var insect_day := day and (not hide_insects)
	for i in butterflies.size():
		var wings: Array = butterflies[i]
		if not insect_day or i >= petals.size():
			wings[0].visible = false
			continue
		var a := t * (0.86 + 0.083 * i) + i * 4.21
		var bloom := petals[int(float(i) * petals.size() / mini(petals.size(), 3))]
		var float_up := smoothstep(-0.78, 0.66, sin(a * 0.64))
		var r := 0.10 + float_up * 0.76
		var off_b := Vector3(r * sin(a), 0.14 + float_up * (0.69 + 0.23 * sin(a * 3.45)), r * cos(a) * 0.65)
		var p := _keep_patrol_waypoint_clear(bloom, off_b)
		_pose(wings, p, a + PI * 0.5, 0.58 + 0.68 * sin(a * 24.0))
	for i in skimmers.size():
		var wings: Array = skimmers[i]
		if not insect_day or i >= pools.size():
			wings[0].visible = false
			continue
		var a := t * (1.37 + i * 0.34) + i * 2.3
		var glide := a + 0.79 * sin(a)
		var pool_anchor := pools[int(pools.size() * (0.36 + 0.44 * i))]
		var off_sk := Vector3(0.86 * sin(glide), 0.56 + 0.21 * sin(2.8 * a), 0.75 * cos(glide))
		var p := _keep_patrol_waypoint_clear(pool_anchor, off_sk)
		_pose(wings, p, glide + PI * 0.5, 0.19 + 0.35 * sin(t * 32.0))
	for i in birds.size():
		var wings: Array = birds[i]
		if not day or i >= crowns.size():
			wings[0].visible = false
			continue
		var a := fposmod(t * 0.073 + 0.29 * i, 1.0)
		var perch_p := crowns[mini(crowns.size() - 1, int(crowns.size() * (0.44 + 0.39 * i)))]
		var p := perch_p
		var u := clampf((a - 0.46) / 0.54, 0.0, 1.0)
		var yaw := sin(t * 1.4 + i) * 0.70
		var flap := -1.40
		if u > 0.0:
			var turn := u * TAU
			p += Vector3(sin(turn) * 2.18, sin(PI * u) * 1.15, 1.87 * (1.0 - cos(turn)))
			p = _push_clear_of_buildings(p, MIN_BIRD_ROOF_CLEAR_M, true)
			var gy_b := _sample_ground_y(p.x, p.z, perch_p.y)
			if p.y < gy_b + 0.35:
				p.y = gy_b + 0.35
			yaw = PI * 0.5 - turn
			flap = 0.88 * sin(t * 30.0)
		else:
			p = _push_clear_of_buildings(p, MIN_BIRD_ROOF_CLEAR_M, true)
			p.y += 0.17 * maxf(0.0, sin(t * 9.0)) * smoothstep(0.63, 0.95, sin(t * 2.4))
		_pose(wings, p, yaw, flap)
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
		point.rotation.x = -0.48
