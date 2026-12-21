extends SceneTree
## Run with --volatile-world. Deliver keys through the viewport, including OS repeats.

var game
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", label, " yaw=", game.cam_yaw_deg, " target=", game.cam_latched_yaw_offset_deg)


func tap(code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	root.push_input(key)
	key.echo = true
	root.push_input(key)
	key.echo = false
	key.pressed = false
	root.push_input(key)


func _run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	game.force_legacy_world = true
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	for idx in range(11):
		game.load_standalone_scene(idx)
		check(game.current_scene_idx == idx and is_zero_approx(game.cam_yaw_deg), "default scene %d" % (idx + 1))
		if idx in [4, 5]:
			var path: String = game.scene_loader.current_scene_path
			var saved: Dictionary = game.scene_loader.serialize_scene_dict()
			game.world_session.scenes[path] = saved
			saved.camera.yaw = -9.0 if idx == 4 else 6.0
			check(game.prepare_destination(path).camera.yaw == 0.0, "legacy camera")
			saved.camera.yaw = 7.5
			check(game.prepare_destination(path).camera.yaw == 7.5, "custom camera")
	for idx in [4, 1]:
		game.load_standalone_scene(idx)
		var step := 5.0 if idx == 4 else 4.0
		check(is_zero_approx(game.cam_yaw_deg), "switch clears previous offset")
		tap(KEY_Q)
		check(game.cam_latched_yaw_offset_deg == -step, "one step per press")
		# Advance smoothing independently of the monitor refresh rate.
		for frame in range(45):
			game._process(1.0 / 30.0)
		check(is_equal_approx(game.pixel_cam.global_rotation_degrees.y, -step), "released angle persists")
		tap(KEY_E)
		check(is_zero_approx(game.cam_latched_yaw_offset_deg), "opposite step")
		for i in range(4):
			tap(KEY_E)
			check(game.cam_latched_yaw_offset_deg == min(i + 1, 3) * step, "right limit")
		tap(KEY_HOME)
		check(is_zero_approx(game.cam_latched_yaw_offset_deg), "Home")
		for i in range(4):
			tap(KEY_Q)
		check(game.cam_latched_yaw_offset_deg == -3 * step, "left limit")
	var wb: SummerhouseWorkbench = game.workbench
	wb.set_workbench_open(true)
	var height := wb.active_y_nudge
	var yaw: float = game.cam_latched_yaw_offset_deg
	tap(KEY_E)
	check(wb.active_y_nudge == height + 0.125 and game.cam_latched_yaw_offset_deg == yaw, "workbench E")
	tap(KEY_Q)
	check(wb.active_y_nudge == height and game.cam_latched_yaw_offset_deg == yaw, "workbench Q")
	print("CAMERA_CHECK failures=", failures)
	quit(1 if failures else 0)
