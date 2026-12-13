extends SceneTree
## Mai Valley v3 · r31 Forward+ 实机样片与连续帧演示录制脚本
## 用法:
##   xvfb-run -a godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 15 -s tools/r31_showcase_reel.gd -- --out-dir /path/to/out

func _initialize() -> void:
	call_deferred("_run")

func _step_render(n: int = 1) -> void:
	for _i in range(n):
		await physics_frame
		await process_frame
		await RenderingServer.frame_post_draw

func _parse_out_dir() -> String:
	var u_args := OS.get_cmdline_user_args()
	for i in range(u_args.size()):
		if u_args[i] == "--out-dir" and i + 1 < u_args.size():
			return u_args[i + 1]
	return OS.get_user_data_dir() + "/r31_reel"

func _run() -> void:
	var out_dir := _parse_out_dir()
	DirAccess.make_dir_recursive_absolute(out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir + "/frames")

	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	assert(game.uses_forward_plus() and game.outline_quad.visible, "r31_showcase_reel requires Forward+ with outline_post active")
	game.autonomy_director.set_enabled(false)
	game.workbench.set_workbench_open(false)
	game.nature.notice.visible = false

	var frame_idx := 0

	# =========================================================================
	# 1. 核心单帧高清验收图 (1280×800, 零 HUD)
	# =========================================================================
	# (A) 08 甜品广场固定时间 (14:00) 与固定机位四阶段对照: 晴 / 夏雨 / 雨停云开返光 / 干燥恢复
	game.load_standalone_scene(7) # 08 甜品广场
	await _step_render(4)
	game.set_solar_hour(14.0)
	var n = game.nature
	n.automatic = true

	# Stage 1: 晴 (phase = 0.22 -> cover=0, rain=0, wet=0)
	n.phase = 0.22
	n.advance(0.0)
	await _step_render(4)
	root.get_texture().get_image().save_png(out_dir + "/r31_08_stage1_clear.png")

	# Stage 2: 雨盛 (phase = 0.60 -> cover=1, rain=1, wet=1)
	# 同步触发雨天檐外撑伞 / 檐内收伞表现
	game.autonomy_director.sync_rain_umbrellas_now()
	n.phase = 0.60
	n.advance(0.0)
	game.autonomy_director.sync_rain_umbrellas_now()
	await _step_render(5)
	root.get_texture().get_image().save_png(out_dir + "/r31_08_stage2_rain.png")

	# Stage 3: 雨停云散 + 湿地碎阳返光 (phase = 0.81 -> rain=0, wet≈0.77, cover≈0.52)
	n.phase = 0.81
	n.advance(0.0)
	game.autonomy_director.sync_rain_umbrellas_now()
	await _step_render(4)
	root.get_texture().get_image().save_png(out_dir + "/r31_08_stage3_postrain_glint.png")

	# Stage 4: 干燥完成 (phase = 0.96 -> rain=0, wet=0, cover=0)
	n.phase = 0.96
	n.advance(0.0)
	await _step_render(4)
	root.get_texture().get_image().save_png(out_dir + "/r31_08_stage4_dried.png")

	# (B) 06 秋池雨滴扩散水纹与雨后薄雾
	game.load_standalone_scene(5) # 06 秋池
	await _step_render(4)
	game.set_solar_hour(15.65)
	n.automatic = true
	n.phase = 0.61
	n.advance(0.0)
	game.autonomy_director.sync_rain_umbrellas_now()
	await _step_render(6)
	root.get_texture().get_image().save_png(out_dir + "/r31_06_autumn_pond_rain_ripples.png")

	# (C) 07 瀑布山谷清晨晨雾 (06:45) vs 正午 (12:15) vs 夏雨溪潭水纹 (10:30)
	game.load_standalone_scene(6) # 07 瀑布山谷
	await _step_render(4)
	n.pin_weather()
	game.set_solar_hour(6.75)
	await _step_render(4)
	root.get_texture().get_image().save_png(out_dir + "/r31_07_morning_valley_mist.png")

	game.set_solar_hour(12.25)
	await _step_render(3)
	root.get_texture().get_image().save_png(out_dir + "/r31_07_midday_clear_valley.png")

	game.set_solar_hour(10.5)
	n.automatic = true
	n.phase = 0.60
	n.advance(0.0)
	game.autonomy_director.sync_rain_umbrellas_now()
	await _step_render(5)
	root.get_texture().get_image().save_png(out_dir + "/r31_07_waterfall_rain_ripples.png")

	# =========================================================================
	# 2. 连续实机演示短片录制 (15 FPS, 三幕共 200 帧 = 13.3 秒)
	#    Act 1 (75 frames / 5.0s): 08 甜品广场 14:00 固定机位阵雨全周期加速 (phase 0.36 -> 0.96, 约 43x 天气加速)
	#    Act 2 (50 frames / 3.3s): 06 秋池 15:65 阵雨池塘扩散涟漪至雨停渐静 (phase 0.52 -> 0.80, 约 30x 天气加速)
	#    Act 3 (75 frames / 5.0s): 07 瀑布山谷 07:10 晨光近景 (1x 实时步态速度)，居民穿过草丛拨开草叶并停步回弹
	# =========================================================================
	# Act 1: 08 甜品广场
	game.load_standalone_scene(7)
	await _step_render(3)
	game.set_solar_hour(14.0)
	n.automatic = true
	for f in range(75):
		var u := float(f) / 74.0
		n.phase = lerpf(0.36, 0.96, u)
		n.advance(0.0)
		game.autonomy_director.sync_rain_umbrellas_now()
		await _step_render(1)
		root.get_texture().get_image().save_png("%s/frames/f_%04d.png" % [out_dir, frame_idx])
		frame_idx += 1

	# Act 2: 06 秋池
	game.load_standalone_scene(5)
	await _step_render(3)
	game.set_solar_hour(15.65)
	n.automatic = true
	for f in range(50):
		var u := float(f) / 49.0
		n.phase = lerpf(0.51, 0.80, u)
		n.advance(0.0)
		game.autonomy_director.sync_rain_umbrellas_now()
		await _step_render(1)
		root.get_texture().get_image().save_png("%s/frames/f_%04d.png" % [out_dir, frame_idx])
		frame_idx += 1

	# Act 3: 07 瀑布山谷晨光近景踏草行走与停步回弹 (1x 真实角色行走与 1.48s 真实回弹时间，不加速)
	game.load_standalone_scene(6)
	await _step_render(4)
	n.pin_weather()
	game.set_solar_hour(7.10)
	game.ensure_nav_graph_baked_now()
	# 拉近正交镜头聚焦东南侧丰茂草甸与墙根 3D 草簇带，双居民保持约 2.35m 错位避免遮挡
	game.pixel_cam.size = 8.8
	game.cam_target_pos = Vector3(6.85, 0.55, 5.85)
	game.cam_desired_target_pos = game.cam_target_pos
	game._snap_camera_to_texel_grid()

	var walker: ValleyResidentActor = game.scene_loader.resident_actors[2]
	var buddy: ValleyResidentActor = game.scene_loader.resident_actors[1]
	walker.unequip_handheld_prop()
	buddy.unequip_handheld_prop()
	walker._enter_standing_immediate(Vector3(9.35, 0.0, 6.25))
	buddy._enter_standing_immediate(Vector3(4.05, 0.0, 5.55))
	game.flora_scatter.clear_resident_contacts()
	await _step_render(2)

	var grass_wps: Array[Vector3] = [
		Vector3(7.85, 0.0, 6.12),
		Vector3(6.35, 0.0, 6.05)
	]
	walker.follow_nav_waypoints(grass_wps, 1.55, false)
	for f in range(75):
		await _step_render(1)
		var img_f := root.get_texture().get_image()
		img_f.save_png("%s/frames/f_%04d.png" % [out_dir, frame_idx])
		if f == 18:
			img_f.save_png(out_dir + "/r31_07_closeup_grass_parting_walk.png")
		elif f == 72:
			img_f.save_png(out_dir + "/r31_07_closeup_grass_stopped_rebounded.png")
		frame_idx += 1

	print("R31_SHOWCASE_COMPLETE frames=", frame_idx, " out_dir=", out_dir)
	game.queue_free()
	await process_frame
	quit(0)
