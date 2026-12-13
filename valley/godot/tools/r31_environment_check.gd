extends SceneTree
## Mai Valley v3 · r31 环境光影、水面雨纹、双路径踏草回弹、Forward+ 三维晨雾与 07 场景首帧寻路全量自动化验收脚本

var checks := 0
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error("FAIL: " + label)
	print(("PASS " if ok else "FAIL ") + label)

func _hold_frames(n: int, need_render: bool = false) -> void:
	for _i in range(n):
		await physics_frame
		await process_frame
	if need_render and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw

func _mean_rect_luma(img: Image, x0: int, y0: int, x1: int, y1: int) -> float:
	var sum_l := 0.0
	var cnt := 0
	for y in range(maxi(0, y0), mini(img.get_height(), y1), 2):
		for x in range(maxi(0, x0), mini(img.get_width(), x1), 2):
			sum_l += img.get_pixel(x, y).get_luminance()
			cnt += 1
	return sum_l / float(maxi(cnt, 1))

func _count_pure_black(img: Image) -> int:
	var blk := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			var c := img.get_pixel(x, y)
			if c.r < 0.004 and c.g < 0.004 and c.b < 0.004:
				blk += 1
	return blk

func _rect_diff_count(a: Image, b: Image, cx: int, cy: int, rx: int, ry: int, thresh: float = 0.025) -> int:
	var diff := 0
	for y in range(maxi(0, cy - ry), mini(a.get_height(), cy + ry)):
		for x in range(maxi(0, cx - rx), mini(a.get_width(), cx + rx)):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > thresh:
				diff += 1
	return diff

func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	var fp: bool = game.uses_forward_plus() and DisplayServer.get_name() != "headless"

	# ------------------------------------------------------------------
	# 1. Clue #3: 默认加载 07 瀑布山谷后立即调用 autonomy_director.set_enabled(false)
	# ------------------------------------------------------------------
	var snap0: Dictionary = game.autonomy_director.set_enabled(false)
	_check(bool(snap0.get("ok", false)) and not game.nav_graph.is_baked, "07 default load: set_enabled(false) does not trigger premature unsynced nav bake")
	# 进一步模拟调用方在物理同步前强行请求 ensure_nav_graph_baked_now()，验证物理帧到达后仍自动重烘焙至完整 4166 格!
	game.ensure_nav_graph_baked_now()
	await _hold_frames(4, fp)
	_check(game.nav_graph.is_baked and game.nav_graph.walkable_count >= 4000, "07 post-physics sync auto-rebakes full nav graph (%d cells)" % game.nav_graph.walkable_count)
	var r07_route: Dictionary = game.nav_graph.find_path_world(
		game.sub_viewport.find_world_3d(),
		Vector3(6.5, 0.01, 4.75),
		Vector3(0.45, 0.01, 4.75),
		true
	)
	_check(bool(r07_route.get("ok", false)) and not bool(r07_route.get("partial", true)), "07 route (6.5,0.01,4.75)->(0.45,0.01,4.75) reachable without manual rebake")
	# 让实际角色沿该规划路线走完验证真实物理可达
	var act07: ValleyResidentActor = game.scene_loader.resident_actors[0]
	act07._enter_standing_immediate(Vector3(6.5, 0.0, 4.75))
	var wps07: Array[Vector3] = []
	for p in r07_route.get("waypoints", []):
		wps07.append(p)
	act07.follow_nav_waypoints(wps07, 9.2, false)
	for _step in range(38):
		await physics_frame
		await process_frame
		if act07.state == ValleyResidentActor.State.STANDING:
			break
	var dist_goal07: float = Vector2(act07.position.x - 0.45, act07.position.z - 4.75).length()
	_check(dist_goal07 <= 0.16, "07 actor physically walked route to goal (err=%.3fm)" % dist_goal07)

	# ------------------------------------------------------------------
	# 2. P0 水陆雨圈去重: 6 张温带户外地图地面雨圈 0 落入水格、0 落入屋檐/店篷
	# ------------------------------------------------------------------
	for idx in [0, 4, 5, 6, 7, 9]:
		game.load_standalone_scene(idx)
		game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather": "summer_rain"})
		var ws: ValleyWeatherSystem = game.weather_system
		var tg: ValleyTerrainGrid = game.terrain_grid
		var on_water_cnt := 0
		var under_eave_cnt := 0
		for rp in ws.ripple_positions:
			var pt2 := Vector2(rp.x, rp.z)
			if ws._on_water(pt2) or (tg.is_active and tg.is_water(tg.world_to_cell(rp.x, rp.z).x, tg.world_to_cell(rp.x, rp.z).y)):
				on_water_cnt += 1
			if ws._under_eaves(pt2):
				under_eave_cnt += 1
		_check(ws.ripple_positions.size() > 0 and on_water_cnt == 0 and under_eave_cnt == 0, "scene %02d ground rain rings exclude water & eaves (count=%d)" % [idx + 1, ws.ripple_positions.size()])

	# ------------------------------------------------------------------
	# 3. P0 湿地平滑过渡 (消除 0.02 硬跳变) + 屋檐干爽 + 夜间零日照返光 (08 甜品广场)
	# ------------------------------------------------------------------
	game.load_standalone_scene(7) # 08 甜品广场
	# 上一组雨圈测试已把广场和山谷的天气保存在各自的场景快照里。
	game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather": "clear_pollen"})
	await _hold_frames(4, fp)
	game.set_solar_hour(21.5)
	_check(is_zero_approx(float(game.mat_ground_shared.get_shader_parameter("sun_glint_strength"))), "night (21:30) sun_glint_strength is strictly 0.0")
	game.set_solar_hour(14.0)
	_check(float(game.mat_ground_shared.get_shader_parameter("sun_glint_strength")) > 0.75, "clear afternoon (14:00) sun_glint_strength active")
	_check(int(game.mat_ground_shared.get_shader_parameter("shelter_count")) >= 4, "08 plaza exports building eaves + striped awning + bistro umbrellas to shelter_rects")

	if fp:
		_check(game.outline_quad.visible, "Forward+ outline_quad active")
		# 检验 shadeV2TerracottaPlaza 在 wet 跨过 0.02 (0.025 -> 0.015 -> 0.000) 时无跳色!
		game.nature.automatic = true
		paused = true
		var lumas: Array[float] = []
		for w_test in [0.040, 0.025, 0.015, 0.000]:
			game.nature.rain = 0.0
			game.nature.cover = 0.0
			game.nature.wind = 0.0
			game.nature.wet = w_test
			game.sync_atmosphere_uniforms()
			for _f in range(2):
				await RenderingServer.frame_post_draw
			var img_w := root.get_texture().get_image()
			# 08 甜品广场前景红陶砖露天区屏幕像素窗口
			lumas.append(_mean_rect_luma(img_w, 420, 610, 560, 705))
		paused = false
		var jump_across_002: float = absf(lumas[1] - lumas[2])
		_check(jump_across_002 < 0.006, "08 terracotta drying across 0.02 threshold is smooth (delta_luma=%.5f)" % jump_across_002)

		# 检验 06 秋池水面在 rain=1.0 时存在动态扩散涟漪，且 rain=0.0 恢复平静
		game.load_standalone_scene(5) # 06 秋池
		game.set_solar_hour(14.5)
		game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather": "summer_rain"})
		await _hold_frames(3, fp)
		var pond_rain_a := root.get_texture().get_image()
		await _hold_frames(3, fp)
		var pond_rain_b := root.get_texture().get_image()
		var pond_px := Vector2i(470, 595) # 06 秋池中央开放水面
		var pond_rain_motion := _rect_diff_count(pond_rain_a, pond_rain_b, pond_px.x, pond_px.y, 75, 42, 0.03)
		_check(pond_rain_motion > 45, "06 autumn pond shows live expanding rain ripples (diff_px=%d)" % pond_rain_motion)
		_check(_count_pure_black(pond_rain_a) == 0, "06 autumn pond rain pure_black_px == 0")

	# ------------------------------------------------------------------
	# 4. P1 居民踏草拨开、离开回弹、多人同场、跨层隔离与瞬移防拖痕
	# ------------------------------------------------------------------
	game.load_standalone_scene(6) # 07 瀑布山谷东南开阔草甸 (无树冠树影干扰)
	game.nature.pin_weather()
	game.set_solar_hour(10.5)
	await _hold_frames(5, fp)
	var flora: MeadowFloraScatter = game.flora_scatter
	_check(flora.last_live_actor_count == game.scene_loader.resident_actors.size(), "multi-resident live grass contacts active (%d actors)" % flora.last_live_actor_count)

	var a0: ValleyResidentActor = game.scene_loader.resident_actors[0]
	# 瞬移测试: 单帧跨越 6m 绝不产生中间压草残迹节点
	flora.clear_resident_contacts()
	a0._enter_standing_immediate(Vector3(-5.0, 0.0, 4.5))
	flora.update_resident_contacts(game.scene_loader.resident_actors, 0.033, true)
	a0._enter_standing_immediate(Vector3(3.2, 0.0, 4.5))
	flora.update_resident_contacts(game.scene_loader.resident_actors, 0.033, true)
	_check(flora.last_wake_node_count == 0, "teleport across 8.2m produces 0 grass wake streak nodes")

	# 正常连续行走测试: 产生残迹节点，停步等待 1.6s 后全部弹性回弹归零
	for step_i in range(1, 10):
		a0._enter_standing_immediate(Vector3(3.2 - float(step_i) * 0.22, 0.0, 4.5))
		flora.update_resident_contacts(game.scene_loader.resident_actors, 0.05, true)
	var wakes_during_walk: int = flora.last_wake_node_count
	_check(wakes_during_walk >= 4, "continuous walking drops grass rebound wake nodes (count=%d)" % wakes_during_walk)

	if fp:
		# 使用同远处的静止对照草区扣除 GPU TIME 底毯微呼吸，精确测量「L2 高台隔层零干扰」「同层踏草拨开」与「离开回弹复位」
		var raw_ws = game.mat_ground_shared.get_shader_parameter("wind_strength"); var saved_wind_s: float = 0.58 if raw_ws == null else float(raw_ws)
		game.mat_ground_shared.set_shader_parameter("wind_strength", 0.0)
		game.upscaler_mat.set_shader_parameter("sunbeam_strength", 0.0)
		game.flora_scatter.tuft_mat.set_shader_parameter("wind_boost", 0.0)
		game.weather_system.visible = false
		var saved_fauna_vis: bool = game.nature.fauna.visible
		game.nature.fauna.visible = false
		var test_grass_pos := Vector3(5.2, 0.0, 5.5)
		var ctrl_grass_pos := Vector3(7.6, 0.0, 5.5)
		var sc_pt: Vector2 = game.workbench._world_to_screen(test_grass_pos)
		var ctrl_pt: Vector2 = game.workbench._world_to_screen(ctrl_grass_pos)
		for act_hide in game.scene_loader.resident_actors:
			act_hide._enter_standing_immediate(Vector3(-9.5, 0.0, 5.5))
		flora.clear_resident_contacts()
		flora.update_resident_contacts(game.scene_loader.resident_actors, 0.033, true)
		paused = true
		await RenderingServer.frame_post_draw

		# 1) 隔层测试: 相邻单帧对比「无人」与「同一 XZ 但 y=1.32m 高台」
		var base_for_upper := root.get_texture().get_image()
		a0._enter_standing_immediate(Vector3(test_grass_pos.x, 1.32, test_grass_pos.z))
		a0.sprite_mi.visible = false
		a0.shadow_mi.visible = false
		flora.clear_resident_contacts()
		flora.update_resident_contacts(game.scene_loader.resident_actors, 0.033, true)
		await RenderingServer.frame_post_draw
		var grass_upper_tier := root.get_texture().get_image()
		var upper_raw := _rect_diff_count(base_for_upper, grass_upper_tier, int(sc_pt.x), int(sc_pt.y), 52, 34, 0.14)
		var upper_ctrl := _rect_diff_count(base_for_upper, grass_upper_tier, int(ctrl_pt.x), int(ctrl_pt.y), 52, 34, 0.14)

		# 2) 同层测试: 相邻单帧对比「y=1.32m 无影响态」与「y=0.0m 脚踏草地压弯态」
		a0._enter_standing_immediate(test_grass_pos)
		a0.sprite_mi.visible = false
		a0.shadow_mi.visible = false
		flora.clear_resident_contacts()
		flora.update_resident_contacts(game.scene_loader.resident_actors, 0.033, true)
		await RenderingServer.frame_post_draw
		var grass_parted := root.get_texture().get_image()
		var same_raw := _rect_diff_count(grass_upper_tier, grass_parted, int(sc_pt.x), int(sc_pt.y), 52, 34, 0.14)
		var same_ctrl := _rect_diff_count(grass_upper_tier, grass_parted, int(ctrl_pt.x), int(ctrl_pt.y), 52, 34, 0.14)

		# 3) 离开并回弹 1.6s 后: 与当前时刻的「纯清空接触基准帧」相邻单帧对比，验证 100% 复位!
		a0._enter_standing_immediate(Vector3(-9.5, 0.0, 5.5))
		for _decay in range(20):
			flora.update_resident_contacts(game.scene_loader.resident_actors, 0.10, true)
		await RenderingServer.frame_post_draw
		var grass_rebounded := root.get_texture().get_image()
		flora.clear_resident_contacts()
		await RenderingServer.frame_post_draw
		var grass_clean_now := root.get_texture().get_image()
		var rebound_raw := _rect_diff_count(grass_rebounded, grass_clean_now, int(sc_pt.x), int(sc_pt.y), 52, 34, 0.14)
		var rebound_ctrl := _rect_diff_count(grass_rebounded, grass_clean_now, int(ctrl_pt.x), int(ctrl_pt.y), 52, 34, 0.14)

		a0.sprite_mi.visible = true
		a0.shadow_mi.visible = true
		game.mat_ground_shared.set_shader_parameter("wind_strength", saved_wind_s)
		game.sync_atmosphere_uniforms()
		game.flora_scatter.tuft_mat.set_shader_parameter("wind_boost", 1.0)
		game.weather_system.visible = true
		game.nature.fauna.visible = saved_fauna_vis
		paused = false
		var net_cross := maxi(0, upper_raw - upper_ctrl)
		var net_part := maxi(0, same_raw - same_ctrl)
		var net_rebound := maxi(0, rebound_raw - rebound_ctrl)
		_check(net_cross <= 4, "cross-tier elevation isolation (y=1.32m over y=0.0m net_diff=%d raw=%d ctrl=%d)" % [net_cross, upper_raw, upper_ctrl])
		_check(net_part >= 36, "same-tier grass visibly parts around resident feet (net_diff=%d raw=%d ctrl=%d)" % [net_part, same_raw, same_ctrl])
		_check(net_rebound <= 4, "parted grass fully rebounds to rest state after departure (net_diff=%d raw=%d ctrl=%d)" % [net_rebound, rebound_raw, rebound_ctrl])
	else:
		for _decay in range(20):
			flora.update_resident_contacts(game.scene_loader.resident_actors, 0.10, true)
		_check(flora.last_wake_node_count == 0, "wake nodes decay to 0 after rebound duration")

	# 切场清零测试
	game.load_standalone_scene(1) # 02 室内客厅
	await _hold_frames(2, fp)
	_check(flora.last_active_contact_count == 0 and flora.last_wake_node_count == 0, "switching to indoor scene clears all grass contacts & wakes")

	# ------------------------------------------------------------------
	# 5. P1 Forward+ 晨雾与室内/雪天/沙地/工作台全矩阵验证
	# ------------------------------------------------------------------
	_check(is_zero_approx(game.last_mist_far) and is_zero_approx(game.last_mist_basin), "indoor scene strictly disables Forward+ mist (0.0)")
	if fp:
		var img_in := root.get_texture().get_image()
		_check(_count_pure_black(img_in) == 0, "indoor parlor pure_black_px == 0")

	game.load_standalone_scene(6) # 07 瀑布山谷
	game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather": "clear_pollen"})
	game.set_solar_hour(6.85) # 清晨
	var mist_morn_far: float = game.last_mist_far
	var mist_morn_basin: float = game.last_mist_basin
	game.set_solar_hour(12.2) # 正午
	var mist_noon_far: float = game.last_mist_far
	var mist_noon_basin: float = game.last_mist_basin
	game.nature.automatic = true
	game.nature.rain = 0.0
	game.nature.wet = 0.88
	game.nature.cover = 0.35
	game.sync_atmosphere_uniforms()
	var mist_postrain_basin: float = game.last_mist_basin
	_check(mist_morn_far > mist_noon_far + 0.12 and mist_morn_basin > mist_noon_basin + 0.12, "early morning mist stronger than dry noon (morn=%.3f/%.3f vs noon=%.3f/%.3f)" % [mist_morn_far, mist_morn_basin, mist_noon_far, mist_noon_basin])
	_check(mist_postrain_basin > mist_noon_basin + 0.15, "post-rain valley humidity raises basin mist (postrain=%.3f vs dry_noon=%.3f)" % [mist_postrain_basin, mist_noon_basin])

	# 雪天、砂岩与工作台开合检查
	game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather": "soft_snow"})
	await _hold_frames(3, fp)
	if fp:
		_check(_count_pure_black(root.get_texture().get_image()) == 0, "soft_snow pure_black_px == 0")
	game.workbench.set_workbench_open(true)
	await _hold_frames(2, fp)
	if fp:
		_check(_count_pure_black(root.get_texture().get_image()) == 0, "workbench open pure_black_px == 0")
	game.workbench.set_workbench_open(false)
	game.load_standalone_scene(10) # 11 砂岩街区
	await _hold_frames(3, fp)
	_check(game.last_mist_basin < 0.08, "arid sandstone suppresses valley basin mist (%.3f)" % game.last_mist_basin)
	if fp:
		_check(_count_pure_black(root.get_texture().get_image()) == 0, "arid sandstone pure_black_px == 0")

	print("R31_ENVIRONMENT ", checks, " checks, ", failed, " failures")
	game.queue_free()
	await process_frame
	quit(1 if failed else 0)
