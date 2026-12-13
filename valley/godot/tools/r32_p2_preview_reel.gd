extends SceneTree
## Mai Valley v3 · r32-p2 Forward+ 1:1 完美像素实机预览录制脚本 (严格锁定 17.375m = 278/16px 原生正交网格)

var _frame_idx: int = 0
var _out_dir: String = ""

func _initialize() -> void:
	call_deferred("_run")

func _parse_out_dir() -> String:
	var u_args := OS.get_cmdline_user_args()
	for i in range(u_args.size()):
		if u_args[i] == "--out-dir" and i + 1 < u_args.size():
			return u_args[i + 1]
	return OS.get_user_data_dir() + "/r32_p2_preview"

func _capture_frames(n: int) -> void:
	for _i in range(n):
		await physics_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var img: Image = root.get_texture().get_image()
		img.save_png("%s/frame_%04d.png" % [_out_dir, _frame_idx])
		_frame_idx += 1

func _find_res(game, cid: String) -> ValleyResidentActor:
	for act in game.scene_loader.resident_actors:
		if is_instance_valid(act) and act.char_id.to_lower() == cid:
			return act
	return null

func _set_pixel_locked_cam(game, target: Vector3) -> void:
	# 严格锁死 278 / 16.0 = 17.375m 原生 1:1 像素正交高度，确保场景、1px 描边、46px 角色与 12px 气泡字体共享同一套纹素栅格
	game.pixel_cam.size = 17.375
	game.cam_target_pos = target
	game.cam_desired_target_pos = target
	game._snap_camera_to_texel_grid()

func _run() -> void:
	_out_dir = _parse_out_dir()
	DirAccess.make_dir_recursive_absolute(_out_dir)

	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.workbench.set_workbench_open(false)
	if game.nature != null and game.nature.notice != null:
		game.nature.notice.visible = false

	# Scene 07 (07_outdoor_acnh_waterfall_valley.json, index 6)
	game.load_standalone_scene(6)
	for _w in range(8):
		await physics_frame
		await process_frame
	game.set_solar_hour(15.5)
	if game.nature != null:
		game.nature.automatic = true
		game.nature.phase = 0.22
		game.nature.advance(0.0)
	game.ensure_nav_graph_baked_now()

	var clover := _find_res(game, "clover")
	var whale  := _find_res(game, "whale")
	var asya   := _find_res(game, "asya")
	var marina := _find_res(game, "marina")

	# =========================================================================
	# 幕 1 (84 frames = 3.50s @ 24fps): 木桥东西对走错身 (90° 纯正侧 + 竖直 3D 深度 + 6x 整数像素放大特写)
	# =========================================================================
	asya._enter_standing_immediate(Vector3(14.5, 0.01, 10.5))
	marina._enter_standing_immediate(Vector3(15.5, 0.01, 10.5))
	var bridge_l := Vector3(-6.85, 0.4, 3.0)
	var bridge_r := Vector3(-3.15, 0.4, 3.0)
	clover.stand_up_to(bridge_l, true)
	whale.stand_up_to(bridge_r, true)
	_set_pixel_locked_cam(game, Vector3(-5.0, 0.95, 3.05))
	await _capture_frames(8)

	clover.walk_to_world_pos(bridge_r, 1.55)
	whale.walk_to_world_pos(bridge_l, 1.55)
	await _capture_frames(76)

	# =========================================================================
	# 幕 2 (88 frames = 3.67s @ 24fps): 草地 45° 斜走 -> 90° 正横转弯过渡 (原生 3x 整数像素实机视野)
	# =========================================================================
	clover.cancel_navigation()
	whale.cancel_navigation()
	clover.stand_up_to(Vector3(-12.5, 0.01, 6.5), true)
	whale.stand_up_to(Vector3(-11.5, 0.01, 6.5), true)

	asya.stand_up_to(Vector3(6.4, 0.01, 5.05), true)
	marina.stand_up_to(Vector3(12.9, 0.01, 4.95), true)
	_set_pixel_locked_cam(game, Vector3(9.65, 0.85, 6.45))
	await _capture_frames(6)

	asya.follow_nav_waypoints([Vector3(8.55, 0.01, 7.55), Vector3(12.15, 0.01, 7.55)], 2.25)
	marina.follow_nav_waypoints([Vector3(10.75, 0.01, 7.35), Vector3(7.15, 0.01, 6.25)], 2.25)
	await _capture_frames(82)

	# =========================================================================
	# 幕 3 (88 frames = 3.67s @ 24fps): 停步面对面打招呼同屏对照 (原生 3x 整数像素实机视野 + 12px 点阵气泡)
	# =========================================================================
	asya.cancel_navigation()
	marina.cancel_navigation()
	asya.stand_up_to(Vector3(5.85, 0.01, 7.95), true)
	marina.stand_up_to(Vector3(7.95, 0.01, 6.90), true)
	clover.stand_up_to(Vector3(10.35, 0.01, 7.55), true)
	whale.stand_up_to(Vector3(12.45, 0.01, 7.55), true)
	_set_pixel_locked_cam(game, Vector3(9.15, 1.45, 6.85))
	await _capture_frames(10)

	game.autonomy_director.trigger_social_encounter_now("asya", "marina")
	await _capture_frames(10)
	clover.face_towards_world_pos(whale.current_anchor_pos, 6.0)
	whale.face_towards_world_pos(clover.current_anchor_pos, 6.0)
	clover.trigger_greet_hop()
	whale.trigger_greet_hop()
	clover.show_pixel_bubble("happy", "木桥风景真好", 4.5)
	whale.show_pixel_bubble("heart", "一起去散步吧", 4.5)
	await _capture_frames(68)

	print("PREVIEW_REEL_DONE frames=", _frame_idx)
	game.queue_free()
	await process_frame
	quit(0)
