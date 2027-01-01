extends SceneTree
## MaiValley Dual-Renderer Visual QA Probe (Tier-2 Empirical Capture).
##
## Must run in a graphical window (NEVER --headless, which yields blank textures):
##   godot --rendering-method forward_plus --audio-driver Dummy --windowed --resolution 1320x828 \
##     --path godot -s tools/isle_qa_visual_probe.gd -- \
##     --volatile-world --isle-skip-onboarding --no-resident-gateway --harbor-offline \
##     --isle-seed=20261223 --isle-sim-utc=1798257600 --qa-scene=noon --out-dir=/tmp/qa/forward_plus
##
## Waits for scene settle + RenderingServer.frame_post_draw before saving each PNG.
## Exits non-zero on headless mode, non-volatile mode, boot failure, or save failure.

const SCENE_UTC_BY_NAME: Dictionary = {
	"noon": 1798257600, # 2026-12-26 12:00:00 UTC+8
	"night": 1798290000, # 2026-12-26 21:00:00 UTC+8
}

var _out_dir: String = ""
var _scenes: PackedStringArray = PackedStringArray()
var _use_boot_utc: bool = true
var _res: Vector2i = Vector2i(1320, 828)
var _settle_frames: int = 24
var _scene_switch_frames: int = 12
var _boot_sim_utc: int = -1


func _initialize() -> void:
	var single_scene: String = ""
	var csv_scenes: String = ""
	for a in OS.get_cmdline_user_args():
		var arg := String(a)
		if arg.begins_with("--out-dir="):
			_out_dir = arg.substr("--out-dir=".length())
		elif arg.begins_with("--qa-out-dir="):
			_out_dir = arg.substr("--qa-out-dir=".length())
		elif arg.begins_with("--qa-scene="):
			single_scene = arg.substr("--qa-scene=".length()).strip_edges()
		elif arg.begins_with("--qa-scenes="):
			csv_scenes = arg.substr("--qa-scenes=".length()).strip_edges()
		elif arg.begins_with("--qa-resolution="):
			var raw_res := arg.substr("--qa-resolution=".length()).strip_edges()
			_res = _parse_resolution(raw_res)
		elif arg.begins_with("--qa-settle-frames="):
			_settle_frames = maxi(4, int(arg.substr("--qa-settle-frames=".length())))
		elif arg.begins_with("--qa-switch-frames="):
			_scene_switch_frames = maxi(4, int(arg.substr("--qa-switch-frames=".length())))
		elif arg.begins_with("--isle-sim-utc="):
			_boot_sim_utc = int(arg.substr("--isle-sim-utc=".length()))

	if not csv_scenes.is_empty():
		_use_boot_utc = false
		for part in csv_scenes.split(",", false):
			var nm := part.strip_edges()
			if not nm.is_empty():
				_scenes.append(nm)
	elif not single_scene.is_empty():
		_scenes.append(single_scene)
		_use_boot_utc = true
	else:
		_scenes.append("noon")
		_use_boot_utc = true

	if _out_dir.is_empty():
		_out_dir = "/tmp/mv_qa_visual_probe"

	call_deferred("_run")


func _parse_resolution(raw_res: String) -> Vector2i:
	var parts := raw_res.to_lower().split("x", false)
	if parts.size() == 2:
		var w := int(parts[0])
		var h := int(parts[1])
		if w >= 320 and h >= 200:
			return Vector2i(w, h)
	return Vector2i(1320, 828)


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _apply_scene_utc(game: Node, k: Node, utc_sec: int) -> void:
	var clk: Variant = k.get("clock")
	if clk == null:
		return
	var tz_o: int = int(clk.get("timezone_offset_sec"))
	clk.call("initialize_fresh", "north", utc_sec)
	clk.set("high_water_day_key", clk.call("get_current_day_key"))
	clk.set("high_water_utc_sec", clk.get("sim_now_utc_override"))
	clk.set("clock_rollback_event_id", 0)
	var local_sec: int = utc_sec + tz_o
	var sec_in_day: int = posmod(local_sec, 86400)
	var solar_h: float = float(sec_in_day) / 3600.0
	if game.has_method("set_solar_hour"):
		game.call("set_solar_hour", solar_h)
	if k.has_method("_apply_season_visuals"):
		k.call("_apply_season_visuals")
	if k.has_method("_sync_isle_atmosphere"):
		k.call("_sync_isle_atmosphere", true)
	if k.has_method("_sync_almanac_context"):
		k.call("_sync_almanac_context")
	var ui_root: Variant = k.get("ui_root")
	if ui_root != null:
		var hud: Variant = ui_root.get("hud")
		if hud != null and hud.has_method("queue_redraw"):
			hud.call("queue_redraw")


func _shutdown_game(game: Node, k: Node) -> void:
	if k != null and is_instance_valid(k) and k.has_method("shutdown_kernel"):
		k.call("shutdown_kernel")
	if game != null and is_instance_valid(game):
		game.queue_free()
	await _wait_frames(2)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("QA_PROBE_ABORT: Dual-renderer visual QA requires a graphical window (cannot run --headless).")
		quit(2)
		return

	var mk_err := DirAccess.make_dir_recursive_absolute(_out_dir)
	if mk_err != OK:
		push_error("QA_PROBE_ABORT: Failed to create out_dir=%s err=%d" % [_out_dir, mk_err])
		quit(2)
		return

	var rm := RenderingServer.get_current_rendering_method()
	print("QA_RENDERER:%s" % rm)
	print("QA_TARGET_RES:%dx%d" % [_res.x, _res.y])

	var main_scn := load("res://scenes/main.tscn") as PackedScene
	if main_scn == null:
		push_error("QA_PROBE_ABORT: Could not load res://scenes/main.tscn")
		quit(2)
		return

	var game: Node = main_scn.instantiate()
	root.add_child(game)
	await _wait_frames(_settle_frames)

	var k: Node = game.get("isle_kernel") as Node
	if k == null:
		push_error("QA_PROBE_ABORT: isle_kernel missing after boot.")
		await _shutdown_game(game, null)
		quit(2)
		return

	var sess: Variant = k.get("session")
	if sess == null or not bool(sess.get("volatile_mode")):
		push_error("QA_PROBE_ABORT: Must run with --volatile-world.")
		await _shutdown_game(game, k)
		quit(2)
		return

	# Isolate automated capture from stray OS input events.
	root.gui_disable_input = true
	k.set_process_input(false)
	k.set_process_unhandled_input(false)

	# Enforce deterministic target viewport size.
	root.content_scale_size = _res
	root.size = _res
	if game.has_method("sync_viewport_aspect"):
		game.call("sync_viewport_aspect")
	await _wait_frames(6)

	var shots_saved: int = 0
	var failed: bool = false

	for idx in range(_scenes.size()):
		var scene_name := String(_scenes[idx])
		var scene_utc: int = _boot_sim_utc
		if not _use_boot_utc or scene_utc < 0:
			if SCENE_UTC_BY_NAME.has(scene_name):
				scene_utc = int(SCENE_UTC_BY_NAME[scene_name])
			else:
				push_error("QA_PROBE_ABORT: Unknown scene preset '%s' and no --isle-sim-utc provided." % scene_name)
				failed = true
				break
			_apply_scene_utc(game, k, scene_utc)
			await _wait_frames(_scene_switch_frames)
		elif idx > 0 and SCENE_UTC_BY_NAME.has(scene_name):
			scene_utc = int(SCENE_UTC_BY_NAME[scene_name])
			_apply_scene_utc(game, k, scene_utc)
			await _wait_frames(_scene_switch_frames)

		# Always wait for a completed GPU draw before reading the viewport texture.
		await RenderingServer.frame_post_draw
		var img: Image = root.get_texture().get_image()
		if img == null or img.is_empty():
			push_error("QA_PROBE_FAIL: Empty viewport image for scene=%s renderer=%s" % [scene_name, rm])
			failed = true
			break

		var out_path := _out_dir.path_join("%s.png" % scene_name)
		var save_err := img.save_png(out_path)
		if save_err != OK:
			push_error("QA_PROBE_FAIL: save_png failed path=%s err=%d" % [out_path, save_err])
			failed = true
			break

		shots_saved += 1
		print("QA_SHOT:%s path=%s size=%dx%d renderer=%s utc=%d" % [
			scene_name, out_path, img.get_width(), img.get_height(), rm, scene_utc
		])

	await _shutdown_game(game, k)
	if failed or shots_saved <= 0:
		push_error("QA_DONE:fail shots=%d renderer=%s" % [shots_saved, rm])
		quit(1)
		return

	print("QA_DONE:ok shots=%d renderer=%s" % [shots_saved, rm])
	quit(0)
