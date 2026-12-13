extends SceneTree
## Mai Valley v3 (r26) · Vulkan Forward+ 实机审片截图生成器 (02 夜景余烬 / 03 书房留白 / 04 窗下工作台 / 09 温室咖啡吧台 / 08 檐下自动收伞对照)

func _initialize() -> void:
	call_deferred("_run")

func _wait_frames(n: int = 8) -> void:
	for _i in range(n):
		await physics_frame
		await process_frame

func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)
	print("CAPTURED ", path)

func _run() -> void:
	var out_dir := ProjectSettings.globalize_path("res://").path_join("../renders_r26").simplify_path()
	DirAccess.make_dir_recursive_absolute(out_dir)

	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _wait_frames(8)
	game.autonomy_director.set_enabled(false)

	# 1. Scene 02 Parlor & Kitchen (Night 21:30 - left floor lamp + hearth ember glow + dining chair separation)
	game.load_standalone_scene(1)
	game.set_solar_hour(21.5)
	await _wait_frames(10)
	await _capture(out_dir + "/r26_01_parlor_night_hearth_ember_and_dining.png")

	# 2. Scene 03 Study & Bedroom (Day 10:30 - calm window-front space + tucked trunk + desk notes)
	game.load_standalone_scene(2)
	game.set_solar_hour(10.5)
	await _wait_frames(10)
	await _capture(out_dir + "/r26_02_study_day_window_space_and_notes.png")

	# 3. Scene 04 Atelier Workshop (Day 10:30 - sunlit potting workbench & apothecary cabinet focal point)
	game.load_standalone_scene(3)
	game.set_solar_hour(10.5)
	await _wait_frames(10)
	await _capture(out_dir + "/r26_03_workshop_sunlit_potting_bench_focus.png")

	# 4. Scene 09 Conservatory Cafe (Day 10:30 - connected pastry bar facing entrance + sunlit greenery troughs)
	game.load_standalone_scene(8)
	game.set_solar_hour(10.5)
	await _wait_frames(10)
	await _capture(out_dir + "/r26_04_conservatory_cafe_bar_and_greenery.png")

	# 5. Scene 08 Patisserie Plaza Summer Rain (15:40 - Asya open wide coral umbrella in plaza vs Clover auto-folded under stall canopy)
	game.load_standalone_scene(7)
	game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather": "summer_rain", "solar_hour": 15.65})
	await _wait_frames(6)
	var asya = game.rpc_daemon._find_resident("asya")
	asya._enter_standing_immediate(Vector3(-1.25, 0.0, 0.95))
	var clover = game.scene_loader.ensure_resident_present("clover", Vector3(-5.8, 1.32, -5.05), game.cam_pitch_deg, game.cam_yaw_deg)
	clover.equip_handheld_prop(game.catalog, "umbrella")
	clover.set_meta("auto_rain_umbrella", true)
	game.autonomy_director.sync_rain_umbrellas_now()
	asya.show_pixel_bubble("happy", "新雨伞真宽敞", 12.0)
	clover.show_pixel_bubble("coffee", "店檐下自动收伞咯", 12.0)
	game.scene_loader.sync_residents_to_camera(game.cam_pitch_deg, game.cam_yaw_deg)
	await _wait_frames(10)
	await _capture(out_dir + "/r26_05_rain_open_parasol_vs_canopy_autofold.png")

	game.queue_free()
	await process_frame
	quit(0)
