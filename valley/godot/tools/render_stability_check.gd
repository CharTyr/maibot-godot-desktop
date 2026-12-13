extends SceneTree
## Forward+ regression for grazing walls, panes and lamps. Run with --fixed-fps 30.

var game
var failures := 0
const CENTER := Vector3(0, 100, 0)


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", label)


func flat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	return mat


func _run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	if not game.uses_forward_plus() or not game.outline_quad.visible:
		push_error("Expected Forward+ with the outline enabled.")
		quit(2)
		return
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(1)
	# Place test geometry above the furnished room. Keep the actual camera and post pass.
	game.cam_desired_target_pos = CENTER
	game.cam_target_pos = CENTER
	var wall := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(4, 5, 10)
	wall.mesh = box
	wall.material_override = flat(Color.WHITE)
	game.sub_viewport.add_child(wall)
	wall.position = CENTER
	for side in [-1, 1]:
		for angle in range(2, 15):
			game._apply_camera_yaw_immediately(side * angle)
			await RenderingServer.frame_post_draw
			var img: Image = game.sub_viewport.get_texture().get_image()
			var pixel := Vector2i(game.pixel_cam.unproject_position(CENTER + Vector3(side * 2, 0, 0)))
			check(img.get_pixelv(pixel).r > 0.85, "wall interior at %d degrees" % (side * angle))
			# The outer silhouette must still have an ink pixel between white and backdrop.
			var edge := pixel
			while img.get_pixelv(edge).r > 0.85 and abs(edge.x - pixel.x) < 32:
				edge.x += side
			var ink := img.get_pixelv(edge).r
			var backdrop := img.get_pixelv(edge + Vector2i(side, 0)).r
			check(ink < 0.65 and ink > backdrop + 0.08, "wall outline at %d degrees" % (side * angle))
	wall.queue_free()
	game.outline_quad.visible = false
	game.pixel_cam.size = 4.0
	# Use contrasting materials to measure depth winners independently of sky and time of day.
	await check_window("window_shutters_flowerbox", [Vector3(0.24, 0.25, 0.18)])
	await check_window("window_bay_oriel", [Vector3(0.24, 0.25, 0.63), Vector3(0.80, 0.25, 0.39), Vector3(-0.80, 0.25, 0.39)])
	await check_window("door_oak_entry", [
		Vector3(-0.15, 2.25, 0.28), Vector3(0.15, 2.25, 0.28),
		Vector3(-0.15, 1.98, 0.28), Vector3(0.15, 1.98, 0.28),
	], 2.1)
	await check_window("door_double_glass_french", [
		Vector3(-0.60, 2.52, 0.25), Vector3(0.60, 2.52, 0.25),
		Vector3(-0.70, 1.80, 0.25), Vector3(0.70, 1.80, 0.25),
	], 2.1)
	await check_lamp()
	print("RENDER_STABILITY_CHECK failures=", failures)
	quit(1 if failures else 0)


func check_window(id: String, probes: Array, height: float = 0.0) -> void:
	var window = load("res://assets/blocks/%s.glb" % id).instantiate()
	game.sub_viewport.add_child(window)
	window.position = CENTER - Vector3.UP * height
	var glass := flat(Color.RED)
	var wood := flat(Color.BLUE)
	for node in window.find_children("*", "MeshInstance3D"):
		for i in node.mesh.get_surface_count():
			var is_glass: bool = node.mesh.surface_get_material(i).resource_name == "mat_glass_emissive"
			node.set_surface_override_material(i, glass if is_glass else wood)
	for angle in range(-14, 15):
		game._apply_camera_yaw_immediately(angle)
		await RenderingServer.frame_post_draw
		var img: Image = game.sub_viewport.get_texture().get_image()
		for probe in probes:
			var p := Vector2i(game.pixel_cam.unproject_position(window.to_global(probe)))
			var visible_pixels := 0
			for x in range(-3, 4):
				for y in range(-3, 4):
					var color := img.get_pixelv(p + Vector2i(x, y))
					if color.r > 0.85 and color.b < 0.15:
						visible_pixels += 1
			check(visible_pixels == 49, "%s %s at %d degrees: glass %d/49" % [id, probe, angle, visible_pixels])
	window.queue_free()


func check_lamp() -> void:
	var loader: ValleySceneLoader = game.scene_loader
	var lamp := loader.find_record_by_uid("floor_lamp_11")
	var shade: Vector3 = lamp.node.global_position + Vector3.UP * 2.85
	game.outline_quad.visible = true
	game.cam_target_pos = shade
	game.cam_desired_target_pos = shade
	game._apply_camera_yaw_immediately(0)
	game.set_solar_hour(22.0)
	var samples: Array[float] = []
	for action in ["turn_on", "turn_off", "turn_on"]:
		check(loader.capability_bus.invoke_asset_action(loader, lamp.data.inst_uid, action), action)
		for frame in range(12):
			await RenderingServer.frame_post_draw
		var img: Image = game.sub_viewport.get_texture().get_image()
		var p := Vector2i(game.pixel_cam.unproject_position(shade))
		samples.append(img.get_pixelv(p).get_luminance())
	print("Lamp shade luminance (on/off/on) ", samples)
	check(samples[1] + 0.15 < minf(samples[0], samples[2]), "shade darkens and relights")
