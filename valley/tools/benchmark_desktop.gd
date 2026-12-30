extends SceneTree
## Run from a graphical Godot process with --path valley/godot --script /abs/benchmark_desktop.gd
## -- --isle-slot=slot_1 --isle-seed=20261223 --isle-sim-utc=1798257600 --no-resident-gateway.
## Use an isolated HOME. Measures CPU-side frame_post_draw events, before presentation.

const Main = preload("res://scripts/main_valley_v3.gd")
const ROUTE := [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
var game: Control
var kernel
var stamps: Array[int] = []
var recording := false
var focused := true
var valid := true


func _initialize() -> void:
	call_deferred("_run")


func _drawn() -> void:
	if recording:
		stamps.append(Time.get_ticks_usec())
		if not DisplayServer.window_is_focused():
			focused = false


func _trace(stage: String, seconds: float) -> void:
	var cam = kernel.camera_rig
	var origin: Vector3 = cam.locked_target_pos
	var distance := 0.0
	var scale_before: float = cam.zoom_scale
	var zooms := 0
	var start := Time.get_ticks_usec()
	var previous := 0.0
	stamps.clear()
	focused = DisplayServer.window_is_focused()
	recording = true
	while previous < seconds:
		await process_frame
		if not focused or not DisplayServer.window_is_focused():
			recording = false
			valid = false
			push_error("Window lost focus during " + stage)
			return
		var elapsed := (Time.get_ticks_usec() - start) * 0.000001
		if stage in ["pan", "replay", "sustained"]:
			cam.pan_by_input(ROUTE[int(elapsed / 1.8) % 4], false, elapsed - previous)
			distance = maxf(distance, origin.distance_to(cam.locked_target_pos))
		elif stage == "zoom" and zooms < 4 and elapsed >= 0.3 + zooms * 0.2:
			var old_scale: float = cam.zoom_scale
			cam.step_zoom(-1 if zooms < 2 else 1)
			if old_scale == cam.zoom_scale:
				valid = false
			zooms += 1
		previous = elapsed
	recording = false
	if stamps.size() < 2:
		push_error("No frame_post_draw samples for " + stage)
		valid = false
		return
	var gaps: Array[int] = []
	var over25 := 0
	var over50 := 0
	for i in range(1, stamps.size()):
		var dt := stamps[i] - stamps[i - 1]
		gaps.append(dt)
		over25 += int(dt > 25000)
		over50 += int(dt > 50000)
	gaps.sort()
	var n := gaps.size()
	var ms: float = (stamps.back() - stamps.front()) * 0.001
	if ms < seconds * 1000.0 - 200.0 or (stage in ["pan", "replay", "sustained"] and distance < 1.0):
		push_error("Incomplete %s sample, duration_ms=%.2f distance=%.2f" % [stage, ms, distance])
		valid = false
		return
	print("DRAW ", JSON.stringify({
		"tier":game.performance_tier, "stage":stage, "focused":focused, "cap":Engine.max_fps,
		"distance":distance, "zoom_before":scale_before, "zoom_after":cam.zoom_scale,
		"intervals":n, "duration_ms":ms, "fps":1000.0 * n / ms,
		"p50_ms":gaps[ceili(n * 0.50) - 1] * 0.001, "p95_ms":gaps[ceili(n * 0.95) - 1] * 0.001,
		"p99_ms":gaps[ceili(n * 0.99) - 1] * 0.001, "max_ms":gaps[-1] * 0.001,
		"over_25ms":over25, "over_50ms":over50,
	}))


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or not "--isle-slot=slot_1" in args:
		push_error("Use a graphical process and explicit --isle-slot=slot_1")
		quit(2)
		return
	game = Main.new()
	game._isle_custom_save_root = OS.get_user_data_dir().path_join("benchmark-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	RenderingServer.frame_post_draw.connect(_drawn)
	var start := Time.get_ticks_usec()
	root.add_child(game)
	kernel = game.isle_kernel
	if kernel == null or kernel.onboarding.phase != "checkin":
		push_error("Expected fresh check-in")
		quit(2)
		return
	print("BOOT ", JSON.stringify({"add_child_ms":(Time.get_ticks_usec()-start) * 0.001,
		"seed":kernel.session.world_seed, "adapter":RenderingServer.get_video_adapter_name(),
		"renderer":RenderingServer.get_current_rendering_method(), "viewport":str(root.size),
		"subviewport":str(game.sub_viewport.size), "hz":DisplayServer.screen_get_refresh_rate(),
		"vsync":DisplayServer.window_get_vsync_mode()}))
	await RenderingServer.frame_post_draw
	kernel._on_checkin_completed("麦麦", "clover", "north", 0)
	kernel.ui_root.dialogue.close_dialogue()
	if "--bench-turbo" in args:
		game.set_performance_tier("turbo")
	for i in 30:
		await process_frame
	DisplayServer.window_move_to_foreground()
	for i in 60:
		await process_frame
	var stages := {"idle": 3.0, "pan": 7.2, "replay": 7.2, "zoom": 2.3}
	if "--bench-minute" in args:
		stages["sustained"] = 60.0
	for stage in stages:
		await _trace(stage, stages[stage])
		if not valid:
			break
	RenderingServer.frame_post_draw.disconnect(_drawn)
	game.free()
	if not valid:
		push_error("Invalid sample. Check focus, camera motion and zoom.")
	quit(0 if valid else 1)
