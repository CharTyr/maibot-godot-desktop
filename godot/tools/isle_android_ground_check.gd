extends SceneTree
## Run with --rendering-method mobile --script res://tools/isle_android_ground_check.gd
## Isolate the ground from weather particles, post-processing and moving actors.
const Game = preload("res://scripts/main_valley_v3.gd")
const HEIGHT := 246
const STEPS := 12

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Ground stability requires a graphical renderer")
		quit(1)
		return
	var vp := SubViewport.new()
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	root.add_child(vp)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 220.0
	camera.rotation_degrees.x = -28.5
	camera.size = HEIGHT / 16.0
	vp.add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	vp.add_child(sun)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(112, 112)
	plane.subdivide_depth = 55
	plane.subdivide_width = 55
	mesh.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/meadow_grass.gdshader")
	mat.set_shader_parameter("meadow_noise_lut", Game._build_meadow_noise_lut())
	mat.set_shader_parameter("has_noise_lut", true)
	var grid := Image.create(112, 96, false, Image.FORMAT_RGBA8)
	grid.fill(Color(0, 0, 0.2, 0))
	mat.set_shader_parameter("grid_data_tex", ImageTexture.create_from_image(grid))
	mat.set_shader_parameter("grid_dims", Vector2(112, 96))
	mat.set_shader_parameter("grid_origin", Vector2(-112, -96))
	mat.set_shader_parameter("grid_mode", true)
	mat.set_shader_parameter("stable_ground", true)
	mat.set_shader_parameter("tree_base_count", 1)
	var trees := Image.create(33, 28 * 24, false, Image.FORMAT_RGBAF)
	for row in trees.get_height():
		trees.set_pixel(0, row, Color(1, 0, 0, 0))
		trees.set_pixel(1, row, Color(0, 0, 0, 0.7))
	mat.set_shader_parameter("tree_bases", ImageTexture.create_from_image(trees))
	mat.set_shader_parameter("bldg_count", 1)
	mat.set_shader_parameter("bldg_rects", PackedVector4Array([Vector4(6, 1, 2, 1.5)]))
	mat.set_shader_parameter("footprint_axis", PackedVector2Array([Vector2(0.8, 0.6)]))
	mesh.material_override = mat
	vp.add_child(mesh)
	var failures := 0
	for snow in [false, true]:
		mat.set_shader_parameter("snow_cover", 0.85 if snow else 0.0)
		mat.set_shader_parameter("season_id", 3 if snow else 1)
		for width in [539, 540]:
			vp.size = Vector2i(width, HEIGHT)
			for pan in [false, true]:
				var peak := await _sample(vp, camera, mat, pan)
				print("snow=%s width=%s pan=%s max RGB change=%d" % [snow, width, pan, peak])
				if peak >= 8:
					failures += 1
	# Sloped sand is a separate shader path from the ocean surface.
	mat.set_shader_parameter("tree_base_count", 0)
	mat.set_shader_parameter("bldg_count", 0)
	mat.set_shader_parameter("snow_cover", 0.0)
	mat.set_shader_parameter("grid_surf_step", 28.0)
	grid.fill(Color8(140, 0, 50, 0))
	mat.set_shader_parameter("grid_data_tex", ImageTexture.create_from_image(grid))
	mesh.rotation_degrees.x = 0.6
	mesh.position.y = -0.3
	var sand_peak := await _sample(vp, camera, mat, false)
	print("Sloped beach max RGB change=%d" % sand_peak)
	if sand_peak >= 8:
		failures += 1
	mesh.transform = Transform3D.IDENTITY
	grid.fill(Color(0, 0, 0.2, 0))
	# Inland water uses vertex green for river and grid green for wet cells.
	var river := SurfaceTool.new()
	river.begin(Mesh.PRIMITIVE_TRIANGLES)
	river.set_color(Color.GREEN)
	river.set_normal(Vector3.UP)
	for v in [Vector3(-30,0,-30), Vector3(30,0,-30), Vector3(30,0,30),
			Vector3(-30,0,-30), Vector3(30,0,30), Vector3(-30,0,30)]:
		river.add_vertex(v)
	mesh.mesh = river.commit()
	grid.fill_rect(Rect2i(0, 46, 112, 4), Color.GREEN)
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/acnh_water.gdshader")
	mat.set_shader_parameter("land_cells", ImageTexture.create_from_image(grid))
	mat.set_shader_parameter("land_origin", Vector2(-112, -96))
	var depth := Image.create(112, 96, false, Image.FORMAT_R8)
	depth.fill(Color.BLACK)
	depth.fill_rect(Rect2i(0, 46, 112, 4), Color(0.1, 0, 0))
	depth.fill_rect(Rect2i(0, 47, 112, 2), Color(0.2, 0, 0))
	mat.set_shader_parameter("water_depth_tex", ImageTexture.create_from_image(depth))
	mat.set_shader_parameter("has_water_depth_tex", true)
	mat.set_shader_parameter("crowns", PackedVector4Array([Vector4(0, -4, 2, 1.5)]))
	mat.set_shader_parameter("crown_count", 1)
	mat.set_shader_parameter("stable_water", true)
	mesh.material_override = mat
	var river_peak := await _sample(vp, camera, mat, false)
	print("River max RGB change=%d" % river_peak)
	if river_peak >= 12:
		failures += 1
	# Include a beach cell under the edge of the ocean mesh. Sweep the tide
	# through its range so a moving clip edge cannot pass by chance.
	var ocean := SurfaceTool.new()
	ocean.begin(Mesh.PRIMITIVE_TRIANGLES)
	ocean.set_color(Color.BLACK)
	ocean.set_normal(Vector3.UP)
	for v in [Vector3(-30,0,-2), Vector3(30,0,-2), Vector3(30,0,30),
			Vector3(-30,0,-2), Vector3(30,0,30), Vector3(-30,0,30)]:
		ocean.add_vertex(v)
	mesh.mesh = ocean.commit()
	grid.fill(Color.BLACK)
	grid.fill_rect(Rect2i(0, 47, 112, 1), Color8(140, 0, 0))
	grid.fill_rect(Rect2i(0, 48, 112, 48), Color.GREEN)
	depth.fill(Color.BLACK)
	for row in range(48, 96):
		depth.fill_rect(Rect2i(0, row, 112, 1), Color(minf((row - 47) * 0.1, 1.0), 0, 0))
	mat.set_shader_parameter("land_cells", ImageTexture.create_from_image(grid))
	mat.set_shader_parameter("water_depth_tex", ImageTexture.create_from_image(depth))
	var sea_peak := await _sample(vp, camera, mat, false, true)
	print("Ocean including surf max RGB change=%d" % sea_peak)
	if sea_peak >= 12:
		failures += 1
	quit(1 if failures else 0)


func _sample(vp: SubViewport, camera: Camera3D, mat: ShaderMaterial, pan: bool, tide := false) -> int:
	# Hold weather constant while moving one source pixel, or advance cloud time
	# while stationary. Allow small continuous changes, reject palette jumps.
	if mat.shader.resource_path.ends_with("meadow_grass.gdshader"):
		mat.set_shader_parameter("wind_strength", 0.0 if pan else 0.58)
	# Do not compare shader compilation fallback frames to the finished pipeline.
	camera.position = camera.basis * Vector3(0, 0, 50)
	for warmup in range(6):
		await RenderingServer.frame_post_draw
	var previous: Image = null
	var peak := 0
	var region := Rect2i(0, 0, vp.size.x - 1, HEIGHT)
	for i in range(STEPS + 1):
		if tide:
			mat.set_shader_parameter("tide_level", 2.0 * i / STEPS - 1.0)
		RenderingServer.global_shader_parameter_set("mv_climate", Vector4(0.22, 0, 1, 0 if pan else i * 0.15))
		camera.position = camera.basis * Vector3((i if pan else 0) / 16.0, 0, 50)
		await RenderingServer.frame_post_draw
		var current := vp.get_texture().get_image()
		current.convert(Image.FORMAT_RGB8)
		if previous != null:
			var a := previous.get_region(Rect2i(int(pan), 0, region.size.x, HEIGHT)).get_data()
			var b := current.get_region(region).get_data()
			if i == 1 and b.count(b[0]) == b.size():
				push_error("Empty ground capture")
				return 255
			for k in range(a.size()):
				peak = maxi(peak, absi(a[k] - b[k]))
		previous = current
	return peak
