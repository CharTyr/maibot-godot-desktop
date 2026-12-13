extends SceneTree
## Headless checks for the six outdoor scenes edited in r24.
var failed := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(passed: bool, label: String) -> void:
	checks += 1
	if not passed:
		failed += 1
	print("PASS " if passed else "FAIL ", label)

func _connected(game, origin: Vector3, dest: Vector3, tolerance: float) -> bool:
	var route: Dictionary = game.nav_graph.find_path_world(game.sub_viewport.find_world_3d(), origin, dest, false)
	if not route.get("ok", false) or route.get("partial", true) or route.waypoints.is_empty():
		return false
	var end: Vector3 = route.waypoints.back()
	return end.distance_to(dest) <= tolerance

func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	for i in [0, 4, 5, 6, 7, 9]:
		game.load_standalone_scene(i)
		for tick in range(6):
			await physics_frame
			await process_frame
		var label := "%02d " % (i + 1)
		var sc = game.scene_loader
		var grid = game.terrain_grid
		var data: Dictionary = sc.serialize_scene_dict()
		_check(grid.is_active and data.has("terrain_grid"), label + "editable terrain")
		var spec: Dictionary = data.terrain_grid
		var valid := true
		var restored: Dictionary = grid.serialize_to_dict()
		for k in ["heights", "waters", "surfaces", "chamfers"]:
			# JSON numbers arrive as floats while the runtime grid stores integers.
			valid = valid and spec[k].size() == grid.cols * grid.rows and spec[k].size() == restored[k].size()
			if valid:
				for j in range(spec[k].size()):
					valid = valid and float(spec[k][j]) == float(restored[k][j])
		_check(valid, label + "grid layers round trip")
		game.ensure_nav_graph_baked_now()
		var origin: Vector3 = sc.resident_actors[0].current_anchor_pos
		for actor in sc.resident_actors:
			_check(_connected(game, origin, actor.current_anchor_pos, 2.1), label + "path to " + actor.char_id)
		for entry in data.blocks:
			if not String(entry.get("portal_to", "")).is_empty():
				var target := Vector3(entry.pos[0], maxf(0.0, entry.pos[1] - 0.6), entry.pos[2] + 1.3)
				_check(_connected(game, origin, target, 1.6), label + "approach " + entry.inst_uid)
		var weather = game.weather_system
		var original: String = sc.scene_weather
		for mode in ["summer_rain", "clear_pollen", "summer_rain", original]:
			game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather":mode})
			var wet: bool = mode == "summer_rain"
			var mm: MultiMesh = weather.ripple_mm_inst.multimesh
			var state_ok: bool = weather.ripple_mm_inst.visible == wet
			state_ok = state_ok and is_equal_approx(float(game.mat_ground_shared.get_shader_parameter("rain_amount")), float(wet))
			if wet:
				state_ok = state_ok and mm.visible_instance_count > 0 and mm.visible_instance_count <= 96
				state_ok = state_ok and mm.visible_instance_count == weather.ripple_positions.size()
				for j in range(weather.ripple_positions.size()):
					var pos: Vector3 = weather.ripple_positions[j]
					if game.uses_forward_plus():
						state_ok = state_ok and pos.is_equal_approx(mm.get_instance_transform(j).origin)
					state_ok = state_ok and not weather._under_eaves(Vector2(pos.x, pos.z))
					state_ok = state_ok and absf(pos.y - grid.get_surface_height_at(pos.x, pos.z) - 0.05) < 0.002
			_check(state_ok, label + "weather and runoff " + mode)
	game.load_standalone_scene(1)
	_check(not game.weather_system.ripple_mm_inst.visible and not game.terrain_grid.is_active, "indoor reset")
	print("LANDSCAPE ", checks, " checks, ", failed, " failures")
	game.queue_free()
	await process_frame
	quit(1 if failed else 0)
