extends SceneTree
## Mai Valley v3 (r28) · Vulkan Forward+ 实机审片截图生成器 (P3 自动复合碰撞穿拱/多层搁板叠放 + P4 市集4异构剪影与L型副翼/外挂楼梯/凹门廊建筑)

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
	var out_dir: String = ProjectSettings.globalize_path("res://").path_join("../renders_r28").simplify_path()
	DirAccess.make_dir_recursive_absolute(out_dir)

	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _wait_frames(8)
	game.autonomy_director.set_enabled(false)

	# 1. Scene 10 创作市集 (Default View): 展示异构剪影三摊位 (花艺阶梯藤棚吊篮 / 红砖烤炉高烟囱烘焙 / 博古高塔斜帆彩陶) + 北台 L型副翼+外挂楼梯+凹门廊商会楼
	game.load_standalone_scene(9)
	game.set_solar_hour(10.45)
	await _wait_frames(12)
	await _capture(out_dir + "/r28_01_creator_fair_silhouettes_and_l_wing_guildhall.png")

	# 2. Scene 10 工作台锚定检视 L 型商会楼: 展示浮动胶囊新增的 [翼:左L▸] [外梯:开] [凹廊:开] 拓扑控件
	await game.workbench.thumb_baker.ensure_all_baked_async(false)
	game.rpc_daemon._execute_method({}, "editor.inspect_target", {"kind": "building", "target_id": "bldg_harbor_guildhall", "open_workbench": true})
	await _wait_frames(10)
	await _capture(out_dir + "/r28_02_building_inspector_wing_stair_porch_pill.png")
	game.workbench.set_workbench_open(false)
	await _wait_frames(4)

	# 3. P3 室内实证陈列室 (Default View): 无手写碰撞盒石拱门真穿行 + 4层博古壁龛双高度分层摆茶席 + 木板拼缝 L 型转角书桌内弯落座
	var p3_room: Dictionary = {
		"title": "03 P3复合碰撞与多层叠放工坊",
		"type": "indoor",
		"camera": {"target": [0.0, 1.55, -0.55], "ortho_height_m": 10.6, "pitch": -30.0, "yaw": 0.0},
		"room_spec": {
			"width_m": 13.4,
			"depth_m": 9.2,
			"wall_height_m": 4.5,
			"theme": "oak_warm",
			"door_x": 0.0,
			"floor_zones": [
				{"min_x": -6.0, "max_x": 6.0, "min_z": -4.0, "max_z": 3.4, "theme": "blush_walnut"}
			]
		},
		"blocks": [
			{"id": "ugc_indoor_daylight_window", "pos": [-3.3, 2.55, -4.58], "rot_y": 0.0, "ugc_params": {"width_m": 2.4}},
			{"id": "ugc_indoor_daylight_window", "pos": [ 3.3, 2.55, -4.58], "rot_y": 0.0, "ugc_params": {"width_m": 2.4}},
			{"id": "ugc_arched_curio_alcove", "inst_uid": "alcove_p3", "pos": [-3.45, 0.0, -3.55], "rot_y": 0.0, "ugc_seed": 719, "ugc_params": {"width_m": 2.35, "tiers": 4, "has_keystone": true}},
			{"id": "ugc_bentwood_bistro_settee", "inst_uid": "settee_p3", "pos": [2.95, 0.0, 0.85], "rot_y": -25.0, "ugc_seed": 733, "ugc_params": {"width_m": 1.65, "has_cushion": true}}
		],
		"residents_ref": [
			{"sprite": "asya_front.png", "pos": [0.0, 0.0, 0.35]}
		]
	}
	game.scene_loader.load_scene_from_dict(p3_room, "user://r28_p3_room.json", -30.0, 0.0)
	game._post_scene_loaded_sync()
	game.set_solar_hour(10.6)

	var arch_gate_bp: Dictionary = {
		"id": "agent_auto_arch_gate_r28",
		"label": "Agent·无手写碰撞石拱门",
		"category": "ugc_procedural",
		"archetype": "ugc_primitive_assembly",
		"mount": "ground",
		"pixel_guard": true,
		"params": {"span_m": 2.35},
		"primitives": [
			{"kind": "chamfer_box", "size": [0.38, 1.96, 0.44], "pos": ["-$span_m * 0.5 + 0.19", 0.98, 0.0], "ramp": "stone_warm"},
			{"kind": "chamfer_box", "size": [0.38, 1.96, 0.44], "pos": [" $span_m * 0.5 - 0.19", 0.98, 0.0], "ramp": "stone_warm"},
			{"kind": "arch", "span": "$span_m", "rise": 0.72, "depth": 0.46, "radial_t": 0.20, "pos": [0.0, 1.94, 0.0], "keystone": true, "keystone_ramp": "brass_gold", "ramp": "stone_warm"}
		]
	}
	var l_desk_bp: Dictionary = {
		"id": "agent_l_desk_grooved_r28",
		"label": "Agent·木纹拼缝L型书桌",
		"category": "kitchen_study",
		"archetype": "ugc_primitive_assembly",
		"mount": "ground",
		"is_surface_host": true,
		"pixel_guard": true,
		"primitives": [
			{"kind": "chamfer_box", "size": [1.95, 0.76, 0.62], "pos": [0.0, 0.38, -0.58], "ramp": "wood_oak", "plank_grooves": {"count": 5, "face": "+y", "axis": "x", "ramp": "wood_dark"}},
			{"kind": "chamfer_box", "size": [0.62, 0.76, 1.18], "pos": [0.66, 0.38, 0.32], "ramp": "wood_oak", "plank_grooves": {"count": 4, "face": "+y", "axis": "z", "ramp": "wood_dark"}}
		]
	}
	game.rpc_daemon._execute_method({}, "blueprint.register", {"blueprint": arch_gate_bp, "persist": false})
	game.rpc_daemon._execute_method({}, "blueprint.register", {"blueprint": l_desk_bp, "persist": false})
	game.rpc_daemon._execute_method({}, "asset.spawn", {"id": "agent_auto_arch_gate_r28", "inst_uid": "arch_p3", "pos": [0.0, 0.0, 0.35], "rot_y": 0.0})
	game.rpc_daemon._execute_method({}, "asset.spawn", {"id": "agent_l_desk_grooved_r28", "inst_uid": "ldesk_p3", "pos": [3.25, 0.0, -2.55], "rot_y": 0.0})

	# 利用 asset.place_on_surface 分别在 #alcove_p3 的底层 (plane_index=0) 与上层 (plane_index=2) 及 L 桌顶面分层放置茶席!
	game.rpc_daemon._execute_method({}, "asset.place_on_surface", {"host_uid": "alcove_p3", "block_id": "ugc_ceramic_tea_service", "plane_index": 0, "local_x": -0.35, "local_z": 0.08})
	game.rpc_daemon._execute_method({}, "asset.place_on_surface", {"host_uid": "alcove_p3", "block_id": "ugc_ceramic_tea_service", "plane_index": 2, "local_x": 0.35, "local_z": 0.08, "ugc_params": {"tea_style": "terracotta"}})
	game.rpc_daemon._execute_method({}, "asset.place_on_surface", {"host_uid": "ldesk_p3", "block_id": "ugc_ceramic_tea_service", "plane_index": 0, "local_x": -0.25, "local_z": -0.55, "ugc_params": {"tea_style": "porcelain"}})

	var asya = game.rpc_daemon._find_resident("asya")
	if asya != null:
		asya._enter_standing_immediate(Vector3(0.0, 0.0, 0.42))
		asya.show_pixel_bubble("sparkle", "自制石拱门直接穿过啦", 12.0)
	var clover = game.scene_loader.ensure_resident_present("clover", Vector3(2.85, 0.0, -2.05), game.cam_pitch_deg, game.cam_yaw_deg)
	if clover != null:
		clover.show_pixel_bubble("happy", "转角桌内弯不卡空气墙", 12.0)
	game.scene_loader.sync_residents_to_camera(game.cam_pitch_deg, game.cam_yaw_deg)

	await _wait_frames(12)
	await _capture(out_dir + "/r28_03_auto_arch_walkthrough_and_multitier_stacking.png")

	game.queue_free()
	await process_frame
	quit(0)
