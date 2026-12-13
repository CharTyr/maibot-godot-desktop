extends SceneTree
## Mai Valley v3 (r27) · Vulkan Forward+ 实机审片截图生成器 (P1 声明式原语 v2 四大新品类 + P2 浮动胶囊二级参数面板与实时造物预览)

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
	var out_dir: String = ProjectSettings.globalize_path("res://").path_join("../renders_r27").simplify_path()
	DirAccess.make_dir_recursive_absolute(out_dir)

	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _wait_frames(8)
	game.autonomy_director.set_enabled(false)

	# 构建干净宽敞的阳光造物陈列室，直观展示 lathe / arch / curved_tube / wedge / gable / hollow_box 与参数化细分
	var showcase_room: Dictionary = {
		"title": "04 声明式造物陈列坊",
		"type": "indoor",
		"room_spec": {
			"width_m": 13.6,
			"depth_m": 9.4,
			"wall_height_m": 4.5,
			"theme": "oak_warm",
			"door_x": 0.0,
			"floor_zones": [
				{"min_x": -6.2, "max_x": 6.2, "min_z": -4.2, "max_z": 3.4, "theme": "terracotta_bakery"}
			]
		},
		"blocks": [
			{"id": "ugc_indoor_daylight_window", "pos": [-3.4, 2.55, -4.68], "rot_y": 0.0, "ugc_params": {"width_m": 2.4}},
			{"id": "ugc_indoor_daylight_window", "pos": [ 3.4, 2.55, -4.68], "rot_y": 0.0, "ugc_params": {"width_m": 2.4}},
			{"id": "ugc_arched_curio_alcove", "inst_uid": "alcove_v2", "pos": [-3.35, 0.0, -3.75], "rot_y": 0.0, "ugc_seed": 719, "ugc_params": {"width_m": 2.25, "tiers": 3, "has_keystone": true}},
			{"id": "ugc_apothecary_gable_hutch", "inst_uid": "hutch_v2", "pos": [ 3.15, 0.0, -3.72], "rot_y": 0.0, "ugc_seed": 811, "ugc_params": {"width_m": 2.15, "herb_mode": "potions", "has_lantern": true}},
			{"id": "ugc_bentwood_bistro_settee", "inst_uid": "settee_v2", "pos": [-2.35, 0.0, 0.35], "rot_y": 20.0, "ugc_seed": 733, "ugc_params": {"width_m": 2.10, "has_cushion": true}},
			{"id": "ugc_tea_low_chabudai", "inst_uid": "tea_tbl", "pos": [0.15, 0.0, 0.95], "rot_y": 0.0},
			{"id": "ugc_ceramic_tea_service", "inst_uid": "tea_v2", "pos": [0.15, 0.44, 0.95], "rot_y": 12.0, "ugc_seed": 701, "ugc_params": {"width_m": 0.92, "tea_style": "celadon", "has_teapot": true}}
		],
		"residents_ref": [
			{"sprite": "asya_front.png", "pos": [-1.25, 0.0, 1.85]}
		]
	}

	game.scene_loader.load_scene_from_dict(showcase_room, "user://r27_showcase.json", -30.0, 0.0)
	game._post_scene_loaded_sync()
	game.set_solar_hour(10.5)
	await _wait_frames(8)

	# 通过 RPC 实时注册一件外部 Agent 现搓的莲瓣石雕喷泉并摆入房间右侧!
	var agent_fountain: Dictionary = {
		"id": "agent_lotus_fountain_v2",
		"label": "Agent·莲瓣石雕喷泉",
		"category": "ugc_procedural",
		"archetype": "ugc_primitive_assembly",
		"mount": "ground",
		"pixel_guard": true,
		"default_seed": 509,
		"params": {"basin_w": 1.50, "tiers": 2, "has_top_gem": true},
		"param_schema": {
			"basin_w": {"type": "float", "label": "池宽", "default": 1.50, "min": 0.90, "max": 2.10, "step": 0.30},
			"tiers": {"type": "int", "label": "层数", "default": 2, "min": 1, "max": 3, "step": 1},
			"has_top_gem": {"type": "bool", "label": "宝珠", "default": true}
		},
		"primitives": [
			{"kind": "hollow_box", "size": ["$basin_w", 0.34, "$basin_w"], "pos": [0.0, 0.17, 0.0], "wall_t": 0.11, "open_face": "+y", "ramp": "stone_warm", "inner_ramp": "sky_water"},
			{"kind": "repeat_radial", "count": 6, "radius": "$basin_w * 0.43", "center": [0.0, 0.35, 0.0], "items": [
				{"kind": "wedge", "size": [0.15, 0.11, 0.18], "pos": [0.0, 0.0, 0.0], "ramp": "stone_field"}
			]},
			{"kind": "repeat_linear", "count": "$tiers", "from": [0.0, 0.28, 0.0], "to": [0.0, "0.28 + ($tiers - 1) * 0.38", 0.0], "translate_items": true, "items": [
				{"kind": "lathe", "pos": [0.0, 0.0, 0.0], "sides": 10, "wall_t": 0.065, "open_top": true, "profile": [[0.11, 0.0], ["0.34 - $i * 0.08", 0.12], ["0.38 - $i * 0.08", 0.22]], "ramp": "wall_cream", "inner_ramp": "sky_water"}
			]},
			{"kind": "lathe", "when": "$has_top_gem", "pos": [0.0, "0.45 + $tiers * 0.36", 0.0], "sides": 8, "profile": [[0.0, 0.0], [0.11, 0.10], [0.0, 0.22]], "slot": "glass", "step_col": 0, "ramp": "sky_water"}
		]
	}
	game.rpc_daemon._execute_method({}, "blueprint.register", {"blueprint": agent_fountain, "persist": false, "enforce_pixel_guard": true})
	game.rpc_daemon._execute_method({}, "asset.spawn", {"id": "agent_lotus_fountain_v2", "inst_uid": "fountain_v2", "pos": [2.75, 0.0, 0.75], "rot_y": 15.0})
	await _wait_frames(12)

	# 1. Default View 纯净零 HUD 审片截图
	await _capture(out_dir + "/r27_01_declarative_v2_showcase_default.png")

	# 2. 开启工作台并锚定检视 #hutch_v2 (斜檐草药抽屉柜)，展示浮动胶囊新增的二级参数按钮与底部实时烘焙的 64x64 像素缩略图
	await game.workbench.thumb_baker.ensure_all_baked_async(false)
	await game.workbench.thumb_baker.bake_single_item_async("agent_lotus_fountain_v2")
	game.rpc_daemon._execute_method({}, "editor.inspect_target", {"kind": "asset", "target_id": "hutch_v2", "open_workbench": true})
	game.workbench._select_category(game.catalog.categories.size() - 2)
	await _wait_frames(10)
	await _capture(out_dir + "/r27_02_workbench_secondary_params_and_icons.png")

	game.queue_free()
	await process_frame
	quit(0)
