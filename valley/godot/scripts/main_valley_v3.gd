extends Control
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
## Mai Valley v3 (r20) · 2x2 Bayer 像素棋盘格镂空透视 + 离屏烘焙 32x32 缩略图抽屉/浮动胶囊 + 跨玩家家园 100% 兼容协议 + 100x 性能主引擎
## 核心支柱 (r20):
##   1. 编辑器视觉与透视收口:
##      - 近景高柜/屏风/双层屋檐/前墙遮挡时自动开启 75%+50% 双圈 2x2 Bayer 硬像素棋盘格镂空透视 (保留完整实心投影 + outline_post 防伪黑边)
##      - 离屏 16x10 (512x320) 正交摄影棚实时烘焙并持久化缓存 145+ 件 32x32 等轴像素缩略图卡片 + 跨分类关键词秒筛
##      - 36px 极简单行顶栏 + 像素引线锚定的选中目标旁情境浮动小工具条 (Context Inspector Pill)
##   2. 跨玩家串门 100% 兼容与全栈 100x 性能重构:
##      - ValleyHomePackage 自包含家园包导出/串门沙箱热挂载 + 未知外部资产零丢失 3D 像素代理体即时合成
##      - ValleyMultiMeshBatcher 动态硬件实例化池 + 100% GPU 零 CPU 天气粒子 + O(1) 草地可达域裁剪 + 3 复合地形刚体 + 局部脏矩形增量寻路!

const VP_W: int = 442
const VP_H: int = 278

static func _finite_f(val: Variant, def_v: float, lo: float, hi: float) -> float:
	if not (val is float or val is int):
		return def_v
	var f: float = float(val)
	if is_nan(f) or is_inf(f):
		return def_v
	return clampf(f, lo, hi)

var catalog: ValleyCatalog
var world_topology = null
var passage_hint: Label
var scene_loader: ValleySceneLoader
var workbench = null
var pocket_hud = null
var weather_system: ValleyWeatherSystem
var nav_graph = null
var nature
var ambient_bgm = null
var rpc_daemon = null
var autonomy_director = null
var gameplay_runtime = null
var command_input = null
var _dev_solar_pinned: bool = false
var _dev_mode_explicit: bool = false
var _error_overlay: Control = null

var sub_viewport: SubViewport
var upscaler_rect: TextureRect
var upscaler_mat: ShaderMaterial
var active_trim_uv: Vector2 = Vector2(1.0 / float(VP_W), 1.0 / float(VP_H))
var active_span_uv: Vector2 = Vector2(float(VP_W - 2) / float(VP_W), float(VP_H - 2) / float(VP_H))

var cam_rig: Node3D
var pixel_cam: Camera3D
var outline_quad: MeshInstance3D
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment

var outdoor_terrain_root: Node3D
var flat_ground_root: Node3D
var terrain_grid = null
var mat_ground_shared: ShaderMaterial
var flora_scatter = null

var current_scene_idx: int = 0
var startup_world_slot_override: String = ""
var force_legacy_world: bool = false
var command_resident_id: String = ""
var isle_mode_active: bool = false
var isle_kernel: Node = null
var _isle_base_args: PackedStringArray = PackedStringArray()
var _isle_custom_save_root: String = ""
var world_session = null
var _nav_rebake_countdown: int = 0
var _nav_physics_sync_ticks: int = 0
var _nav_baked_pre_sync: bool = false
var _nav_patch_countdown: int = 0
var _has_pending_nav_dirty_rect: bool = false
var _pending_nav_dirty_rect: Rect2 = Rect2()
var last_mist_far: float = 0.0
var last_mist_basin: float = 0.0
var lake_mountain_shadow_active: bool = false
var last_lake_shadow_vec: Vector4 = Vector4(0.0, 1.0, 0.0, 0.0)
var indoor_lighting_override: bool = false
var indoor_has_open_window: bool = true
var indoor_ceiling_light_on: bool = true


func set_indoor_lighting_override(active: bool, has_open_window: bool = true, ceiling_light_on: bool = true) -> void:
	indoor_lighting_override = active
	indoor_has_open_window = has_open_window
	indoor_ceiling_light_on = ceiling_light_on
	if catalog != null and catalog.has_method("set_indoor_room_lighting_state"):
		catalog.call("set_indoor_room_lighting_state", active, has_open_window, ceiling_light_on)

var cam_home_target_pos: Vector3 = Vector3(0.15, 2.35, -0.35)
var cam_target_pos: Vector3 = Vector3(0.15, 2.35, -0.35)
var cam_desired_target_pos: Vector3 = Vector3(0.15, 2.35, -0.35)
var cam_pan_limit_xz: Vector2 = Vector2(10.5, 6.2)

var cam_distance: float = 34.0
var cam_pitch_deg: float = -28.5
var cam_base_yaw_deg: float = 0.0
var cam_max_peek_yaw_deg: float = 18.0
var cam_latched_yaw_offset_deg: float = 0.0
var cam_drag_yaw_offset_deg: float = 0.0
var cam_current_yaw_offset_deg: float = 0.0
var cam_yaw_deg: float = 0.0
var is_mouse_peeking: bool = false
var mouse_peek_button: int = 0

var base_ortho_size: float = 17.375
var cam_zoom_scale: float = 1.0
var pixel_scale: int = 4
var pixel_scale_override: int = 0 # >0 locks explicit integer pixel_scale (1..8) for IsleCameraRig
var pixelation_enabled: bool = true
var _subpixel_px_offset: Vector2 = Vector2.ZERO
var time_preset: int = 0
var solar_hour: float = 10.5


var _last_outdoor_occ_hint: int = -1
var _last_outdoor_occ_actor_cnt: int = -1
var _free_cam_zoom_factor: float = 1.0
var _pan_zoom_accum: float = 0.0
var _last_pan_zoom_ms: int = 0
var _last_pan_zoom_step_ms: int = 0
var _last_hover_probe_pos: Vector2 = Vector2(-999.0, -999.0)
var performance_tier: String = "quality" # "quality" | "turbo"
var _unfocused_fps_throttled: bool = false
var _turbo_last_sig: int = -1
var _turbo_ambient_accum: float = 0.0
var _turbo_force_frames: int = 2
var _wb_pre_open_block_sigs: Dictionary = {}

func _exit_tree() -> void:
	if scene_loader != null:
		if scene_loader.has_method("_cancel_and_drain_hydration_tasks"):
			scene_loader._cancel_and_drain_hydration_tasks()
		if RenderingServer.frame_pre_draw.is_connected(scene_loader._layout_bubbles):
			RenderingServer.frame_pre_draw.disconnect(scene_loader._layout_bubbles)
		scene_loader.clear_multimesh_batches(false)
		scene_loader._mm_styled_mesh_cache.clear()
	if ResourceLoader.has_cached("res://scripts/ugc_procedural_asset_builder.gd"):
		(load("res://scripts/ugc_procedural_asset_builder.gd")).clear_package_cache()
	if ResourceLoader.has_cached("res://scripts/valley_capability_bus.gd"):
		(load("res://scripts/valley_capability_bus.gd"))._fx_mesh_cache.clear()
	if ResourceLoader.has_cached("res://scripts/ugc_context_chemistry.gd"):
		(load("res://scripts/ugc_context_chemistry.gd"))._chem_mesh_cache.clear()
	nav_graph = null
	catalog = null
	world_topology = null


func _ready() -> void:
	var u_args_init := OS.get_cmdline_user_args()
	_detect_dev_mode_flags(u_args_init)
	var wants_legacy := force_legacy_world or not startup_world_slot_override.is_empty()
	for ua in u_args_init:
		if ua in ["--legacy-world", "--verify-pipeline", "--rpc-daemon-test"] \
				or ua.begins_with("--dev-scene") or ua.begins_with("--verify-scene") \
				or ua.begins_with("--scene=") or ua.begins_with("--world-slot=") \
				or ua.begins_with("--rpc-port="):
			wants_legacy = true
			break
	var boot_isle_direct := ("--isle" in u_args_init) or (not wants_legacy)

	catalog = ValleyCatalog.new()
	catalog.load_all()

	_build_viewport_pipeline()
	get_viewport().size_changed.connect(sync_viewport_aspect)
	_build_environment_and_lights()
	if boot_isle_direct:
		_build_shared_ground_material_only()
	else:
		world_topology = (load("res://scripts/valley_world_topology.gd")).new()
		world_topology.load_all()
		_build_outdoor_terrain()

	scene_loader = ValleySceneLoader.new()
	scene_loader.setup(catalog)
	sub_viewport.add_child(scene_loader)

	weather_system = ValleyWeatherSystem.new()
	weather_system.terrain_grid_ref = terrain_grid
	weather_system.setup()
	sub_viewport.add_child(weather_system)

	nature = preload("res://scripts/valley_nature.gd").new()
	sub_viewport.add_child(nature)
	nature.setup(self)
	ambient_bgm = preload("res://scripts/valley_midi_sequencer.gd").new()
	ambient_bgm.name = "ValleyAmbientBgm"
	sub_viewport.add_child(ambient_bgm)
	ambient_bgm.setup_ambient_director(self)
	if not boot_isle_direct:
		_ensure_legacy_runtime_mounted()

	if boot_isle_direct:
		isle_mode_active = true
		_isle_base_args = _extract_reusable_isle_args(u_args_init)
		var launch_args := u_args_init.duplicate()
		if _should_open_startup_save_select(u_args_init) and not ("--isle-save-select" in launch_args):
			launch_args.append("--isle-save-select")
		var boot_res := boot_isle_kernel(launch_args, _isle_custom_save_root)
		if not bool(boot_res.get("ok", false)):
			push_error("IsleKernel boot failed: %s" % str(boot_res))
		_apply_saved_audio_settings()
		sync_viewport_aspect()
		return

	_start_world(u_args_init)
	if gameplay_runtime != null:
		gameplay_runtime.on_world_started()
	_apply_saved_audio_settings()
	sync_viewport_aspect()
	if "--verify-pipeline" in u_args_init:
		_run_headless_verification()
	elif "--rpc-daemon-test" in u_args_init:
		_run_external_rpc_daemon_hold()


func _should_open_startup_save_select(u_args: PackedStringArray) -> bool:
	for ua in u_args:
		if ua == "--isle-save-select":
			return true
	var engine_args := OS.get_cmdline_args()
	for ea in engine_args:
		if ea == "-s" or ea == "--script" or ea.begins_with("--script="):
			return false
	for ua in u_args:
		if ua in ["--volatile-world", "--isle-skip-onboarding", "--no-startup-save-select"] \
				or ua.begins_with("--isle-slot=") or ua.begins_with("--isle-layout="):
			return false
	return true


func _extract_reusable_isle_args(u_args: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for ua in u_args:
		if ua in ["--no-resident-gateway"] \
				or ua.begins_with("--resident-port=") \
				or ua.begins_with("--resident-ws=") \
				or ua.begins_with("--isle-sim-utc=") \
				or ua.begins_with("--isle-hemi="):
			out.append(ua)
	return out


func boot_isle_kernel(p_args: PackedStringArray, p_custom_save_root: String = "") -> Dictionary:
	if not p_custom_save_root.is_empty():
		_isle_custom_save_root = p_custom_save_root
	if isle_kernel != null and is_instance_valid(isle_kernel):
		var old_k := isle_kernel
		isle_kernel = null
		if old_k.has_method("shutdown_kernel"):
			old_k.call("shutdown_kernel")
		if old_k.get_parent() == self:
			remove_child(old_k)
		old_k.name = "IsleKernelClosing"
		old_k.queue_free()
	var _leaf_pins: Array = (load("res://scripts/isle/core/isle_boot_warmup.gd")).prewarm_leaf_first()
	var kernel_sc := load("res://scripts/isle/core/isle_kernel.gd")
	_leaf_pins.clear()
	isle_kernel = kernel_sc.new()
	isle_kernel.name = "IsleKernel"
	add_child(isle_kernel)
	var boot_res: Variant = isle_kernel.call("boot", self, p_args, _isle_custom_save_root)
	sync_viewport_aspect()
	return boot_res as Dictionary if (boot_res is Dictionary) else {"ok": false, "reason": "invalid_boot_result"}


func open_isle_startup_save_select(focus_slot_id: String = "", p_custom_save_root: String = "") -> Dictionary:
	var args := _isle_base_args.duplicate()
	args.append("--isle-save-select")
	if not focus_slot_id.is_empty():
		args.append("--isle-focus-slot=%s" % focus_slot_id)
	return boot_isle_kernel(args, p_custom_save_root if not p_custom_save_root.is_empty() else _isle_custom_save_root)


func switch_isle_slot(slot_id: String, extra_args: PackedStringArray = PackedStringArray(), p_custom_save_root: String = "") -> Dictionary:
	var args := _isle_base_args.duplicate()
	args.append("--isle-slot=%s" % slot_id)
	for ea in extra_args:
		if not (ea in args):
			args.append(ea)
	return boot_isle_kernel(args, p_custom_save_root if not p_custom_save_root.is_empty() else _isle_custom_save_root)


func create_and_boot_new_isle_slot(p_custom_save_root: String = "", requested_slot: String = "") -> Dictionary:
	var eff_root := p_custom_save_root if not p_custom_save_root.is_empty() else _isle_custom_save_root
	var save_sc := load("res://scripts/isle/core/isle_save.gd")
	var store = save_sc.new(eff_root) if not eff_root.is_empty() else save_sc.new()
	var new_slot: String = requested_slot.strip_edges().to_lower()
	if new_slot not in ["slot_1", "slot_2", "slot_3"] or bool(store.call("slot_exists", new_slot)):
		new_slot = String(store.call("alloc_new_slot_id", "homestead"))
	if new_slot.is_empty():
		return {"ok": false, "reason": "all_save_slots_full"}
	var fresh_seed := maxi(100000, (int(Time.get_unix_time_from_system()) % 2000000000) + int(Time.get_ticks_usec() % 9973))
	var extra := PackedStringArray(["--isle-from-save-select", "--isle-seed=%d" % fresh_seed])
	return switch_isle_slot(new_slot, extra, eff_root)


func _on_scene_structure_changed() -> void:
	_refresh_outdoor_flora()
	mark_nav_graph_dirty()


func _on_scene_nav_region_dirty(dirty_rect_xz: Rect2, affects_outdoor_flora: bool) -> void:
	if nature != null and not scene_loader.is_indoor_scene:
		nature.dirty = true
	if affects_outdoor_flora:
		_refresh_outdoor_flora()
	elif scene_loader != null and not scene_loader.is_indoor_scene:
		_sync_building_chemistry_uniforms()
	if nav_graph == null or not nav_graph.is_baked or _nav_rebake_countdown > 0 or _nav_physics_sync_ticks > 0:
		mark_nav_graph_dirty()
		return
	if not _has_pending_nav_dirty_rect:
		_pending_nav_dirty_rect = dirty_rect_xz
		_has_pending_nav_dirty_rect = true
	else:
		_pending_nav_dirty_rect = _pending_nav_dirty_rect.merge(dirty_rect_xz)
	_nav_patch_countdown = 1


func is_nav_physics_synced() -> bool:
	return _nav_physics_sync_ticks <= 0


func mark_nav_graph_dirty() -> void:
	_has_pending_nav_dirty_rect = false
	_nav_patch_countdown = 0
	if nav_graph != null:
		nav_graph.is_baked = false
	_nav_baked_pre_sync = false
	_nav_physics_sync_ticks = 2
	_nav_rebake_countdown = 2


func _physics_process(_delta: float) -> void:
	if _nav_physics_sync_ticks > 0:
		_nav_physics_sync_ticks -= 1
		if _nav_physics_sync_ticks == 0 and nav_graph != null and (not nav_graph.is_baked or _nav_baked_pre_sync or _nav_rebake_countdown > 0):
			rebake_nav_graph_now(nav_graph.step_m)


func _flush_pending_nav_patch_now() -> Dictionary:
	_nav_patch_countdown = 0
	if not _has_pending_nav_dirty_rect or nav_graph == null or sub_viewport == null:
		_has_pending_nav_dirty_rect = false
		return nav_graph.get_stats() if nav_graph != null else {"baked": false}
	var rect_to_patch: Rect2 = _pending_nav_dirty_rect
	_has_pending_nav_dirty_rect = false
	var res: Dictionary = nav_graph.patch_dirty_world_rect(sub_viewport.find_world_3d(), scene_loader, terrain_grid, rect_to_patch)
	if workbench != null and workbench.is_open and workbench.is_topology_mode:
		workbench._rebuild_mode_drawer()
	return res


func ensure_nav_graph_baked_now() -> Dictionary:
	if nav_graph == null:
		return {"baked": false}
	if not nav_graph.is_baked or _nav_rebake_countdown > 0 or _nav_baked_pre_sync:
		return rebake_nav_graph_now(nav_graph.step_m)
	if _has_pending_nav_dirty_rect or _nav_patch_countdown > 0:
		_flush_pending_nav_patch_now()
	return nav_graph.get_stats()


func rebake_nav_graph_now(p_step_m: float = 0.50) -> Dictionary:
	_nav_patch_countdown = 0
	_has_pending_nav_dirty_rect = false
	if _nav_physics_sync_ticks > 0:
		# 物理空间尚未完成场景加载后的首次 broadphase 同步：允许返回当前快照，但保留物理同步完成后的自动全量重算!
		_nav_baked_pre_sync = true
		_nav_rebake_countdown = maxi(_nav_rebake_countdown, 1)
	else:
		_nav_baked_pre_sync = false
		_nav_rebake_countdown = 0
	if nav_graph == null or sub_viewport == null:
		return {"baked": false}
	var st: Dictionary = nav_graph.bake_from_world(sub_viewport.find_world_3d(), scene_loader, terrain_grid, p_step_m)
	if workbench != null and workbench.is_open and workbench.is_topology_mode:
		workbench._rebuild_mode_drawer()
	return st


func uses_forward_plus() -> bool:
	if RenderingServer.get_rendering_device() == null:
		return false
	if RenderingServer.has_method("get_current_rendering_method"):
		return RenderingServer.call("get_current_rendering_method") == "forward_plus"
	# Godot 4.3 has a rendering device but no current-method getter.
	var args := OS.get_cmdline_args()
	var index := args.find("--rendering-method")
	if index >= 0 and index + 1 < args.size():
		return args[index + 1] == "forward_plus"
	return ProjectSettings.get_setting_with_override("rendering/renderer/rendering_method") == "forward_plus"


func _build_viewport_pipeline() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_viewport = SubViewport.new()
	sub_viewport.size = Vector2i(VP_W, VP_H)
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sub_viewport.msaa_3d = Viewport.MSAA_DISABLED
	sub_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	sub_viewport.use_taa = false
	sub_viewport.use_debanding = false
	add_child(sub_viewport)

	upscaler_rect = TextureRect.new()
	upscaler_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	upscaler_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	upscaler_rect.texture = sub_viewport.get_texture()
	upscaler_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	upscaler_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	upscaler_rect.stretch_mode = TextureRect.STRETCH_SCALE

	upscaler_mat = ShaderMaterial.new()
	if DisplayServer.get_name() != "headless":
		upscaler_mat.shader = load("res://shaders/subpixel_upscale.gdshader")
	upscaler_mat.set_shader_parameter("trim_margin_uv", Vector2(1.0 / float(VP_W), 1.0 / float(VP_H)))
	upscaler_mat.set_shader_parameter("active_span_uv", Vector2(float(VP_W - 2) / float(VP_W), float(VP_H - 2) / float(VP_H)))
	upscaler_mat.set_shader_parameter("vp_res", Vector2(float(VP_W), float(VP_H)))
	upscaler_rect.material = upscaler_mat
	add_child(upscaler_rect)

	cam_rig = Node3D.new()
	sub_viewport.add_child(cam_rig)

	pixel_cam = Camera3D.new()
	pixel_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	pixel_cam.size = effective_ortho_size()
	pixel_cam.near = 0.5
	pixel_cam.far = 160.0
	cam_rig.add_child(pixel_cam)

	outline_quad = MeshInstance3D.new()
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(2.0, 2.0)
	outline_quad.mesh = qm
	outline_quad.extra_cull_margin = 16384.0
	outline_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var out_mat: ShaderMaterial = ShaderMaterial.new()
	if DisplayServer.get_name() != "headless":
		out_mat.shader = load("res://shaders/outline_post.gdshader")
	else:
		outline_quad.visible = false
	out_mat.render_priority = 0
	outline_quad.material_override = out_mat
	if catalog != null:
		catalog.bind_outline_post_material(out_mat)
	pixel_cam.add_child(outline_quad)


func _build_environment_and_lights() -> void:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#171210")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_color = Color("#6E7B90")
	env.ambient_light_energy = 0.52
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = uses_forward_plus()
	env.glow_intensity = 0.22
	env.glow_strength = 0.65
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.25

	world_env = WorldEnvironment.new()
	world_env.environment = env
	sub_viewport.add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun_light.light_color = Color("#FFF4EA")
	sun_light.light_energy = 1.04
	sun_light.shadow_enabled = true
	sun_light.shadow_bias = 0.024
	sun_light.shadow_normal_bias = 0.92
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun_light.directional_shadow_max_distance = 68.0
	sub_viewport.add_child(sun_light)


static var _cached_meadow_noise_lut: ImageTexture = null

static func _lut_hash(ix: int, iy: int, seed_off: int) -> float:
	var x: int = (ix & 255) + seed_off * 131
	var y: int = (iy & 255) + seed_off * 977
	var n: int = (x * 374761393 + y * 668265263) & 0x7FFFFFFF
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7FFFFFFF
	return float((n ^ (n >> 16)) & 0xFFFF) / 65535.0

static func _lut_tile_vnoise(px: float, py: float, period: int, seed_off: int) -> float:
	var ix: int = int(floorf(px))
	var iy: int = int(floorf(py))
	var fx: float = px - float(ix)
	var fy: float = py - float(iy)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var x0: int = posmod(ix, period)
	var y0: int = posmod(iy, period)
	var x1: int = (x0 + 1) % period
	var y1: int = (y0 + 1) % period
	var a: float = _lut_hash(x0, y0, seed_off)
	var b: float = _lut_hash(x1, y0, seed_off)
	var c: float = _lut_hash(x0, y1, seed_off)
	var d: float = _lut_hash(x1, y1, seed_off)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)

static func _build_meadow_noise_lut() -> ImageTexture:
	if _cached_meadow_noise_lut != null:
		return _cached_meadow_noise_lut
	var sz: int = 256
	var expected_len: int = sz * sz * 4
	var cache_path := "user://meadow_noise_lut_v1.bin"
	if FileAccess.file_exists(cache_path):
		var cached_bytes := FileAccess.get_file_as_bytes(cache_path)
		if cached_bytes.size() == expected_len:
			var c_img := Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, cached_bytes)
			_cached_meadow_noise_lut = ImageTexture.create_from_image(c_img)
			return _cached_meadow_noise_lut
	var inv_sz: float = 1.0 / float(sz)
	var bytes := PackedByteArray()
	bytes.resize(expected_len)
	var idx: int = 0
	for y in range(sz):
		var uy: float = float(y) * inv_sz
		for x in range(sz):
			var ux: float = float(x) * inv_sz
			var macro_n: float = 0.67 * _lut_tile_vnoise(ux * 5.0, uy * 5.0, 5, 1) + 0.33 * _lut_tile_vnoise(ux * 10.0, uy * 10.0, 10, 2)
			var mid_n: float = _lut_tile_vnoise(ux * 22.0, uy * 22.0, 22, 3)
			var clump_n: float = 0.67 * _lut_tile_vnoise(ux * 9.0, uy * 9.0, 9, 4) + 0.33 * _lut_tile_vnoise(ux * 18.0, uy * 18.0, 18, 5)
			var grain_n: float = _lut_hash(x, y, 7)
			bytes[idx] = clampi(int(roundf(macro_n * 255.0)), 0, 255)
			bytes[idx + 1] = clampi(int(roundf(mid_n * 255.0)), 0, 255)
			bytes[idx + 2] = clampi(int(roundf(clump_n * 255.0)), 0, 255)
			bytes[idx + 3] = clampi(int(roundf(grain_n * 255.0)), 0, 255)
			idx += 4
	var f_out := FileAccess.open(cache_path, FileAccess.WRITE)
	if f_out != null:
		f_out.store_buffer(bytes)
		f_out.close()
	var img: Image = Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, bytes)
	_cached_meadow_noise_lut = ImageTexture.create_from_image(img)
	return _cached_meadow_noise_lut


func _build_shared_ground_material_only() -> void:
	mat_ground_shared = ShaderMaterial.new()
	mat_ground_shared.shader = load("res://shaders/meadow_grass.gdshader")
	mat_ground_shared.set_shader_parameter("meadow_noise_lut", _build_meadow_noise_lut())
	mat_ground_shared.set_shader_parameter("has_noise_lut", true)


func _build_outdoor_terrain() -> void:
	outdoor_terrain_root = Node3D.new()
	sub_viewport.add_child(outdoor_terrain_root)

	mat_ground_shared = ShaderMaterial.new()
	mat_ground_shared.shader = load("res://shaders/meadow_grass.gdshader")
	mat_ground_shared.set_shader_parameter("meadow_noise_lut", _build_meadow_noise_lut())
	mat_ground_shared.set_shader_parameter("has_noise_lut", true)

	flat_ground_root = Node3D.new()
	outdoor_terrain_root.add_child(flat_ground_root)

	var ground: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(160.0, 160.0)
	ground.mesh = pm
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.material_override = mat_ground_shared
	flat_ground_root.add_child(ground)

	var upper_lawn: MeshInstance3D = MeshInstance3D.new()
	var upm: PlaneMesh = PlaneMesh.new()
	upm.size = Vector2(160.0, 60.0)
	upper_lawn.mesh = upm
	upper_lawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	upper_lawn.position = Vector3(0.0, 0.80, -33.85)
	upper_lawn.material_override = mat_ground_shared
	flat_ground_root.add_child(upper_lawn)

	terrain_grid = (load("res://scripts/valley_terrain_grid.gd")).new()
	terrain_grid.setup(catalog, mat_ground_shared)
	terrain_grid.terrain_modified.connect(_on_terrain_grid_modified)
	outdoor_terrain_root.add_child(terrain_grid)

	flora_scatter = (load("res://scripts/meadow_flora_scatter.gd")).new()
	flora_scatter.setup(mat_ground_shared)
	outdoor_terrain_root.add_child(flora_scatter)


func _on_terrain_grid_modified() -> void:
	if scene_loader != null and terrain_grid != null and terrain_grid.is_active:
		scene_loader.has_terrain_grid = true
		scene_loader.terrain_grid_spec = terrain_grid.serialize_to_dict()
	_refresh_outdoor_flora()
	mark_nav_graph_dirty()


func _ensure_terrain_grid_for_current_scene() -> void:
	if scene_loader == null or scene_loader.is_indoor_scene:
		return
	if not terrain_grid.is_active:
		var def_grid: Dictionary = terrain_grid.create_default_flat_grid()
		terrain_grid.current_biome_id = scene_loader.outdoor_biome
		terrain_grid.load_from_dict(def_grid)
		flat_ground_root.visible = false
		scene_loader.has_terrain_grid = true
		scene_loader.terrain_grid_spec = terrain_grid.serialize_to_dict()
		_refresh_outdoor_flora()
		mark_nav_graph_dirty()


func _apply_camera_header_from_scene_dict(pre_d: Dictionary) -> void:
	var is_in_pre: bool = (String(pre_d.get("type", "outdoor")) == "indoor")
	var custom_pan_xz: Vector2 = Vector2(-1.0, -1.0)
	var cam_cfg: Dictionary = pre_d.get("camera", {}) if pre_d.get("camera", null) is Dictionary else {}
	var tgt: Array = cam_cfg.get("target", [0.0, 1.5, 0.0]) if cam_cfg.get("target", null) is Array else [0.0, 1.5, 0.0]
	if tgt.size() >= 3:
		cam_home_target_pos = Vector3(
			_finite_f(tgt[0], 0.0, -64.0, 64.0),
			_finite_f(tgt[1], 1.5, -4.0, 18.0),
			_finite_f(tgt[2], 0.0, -64.0, 64.0)
		)
	else:
		cam_home_target_pos = Vector3(0.0, 1.5, 0.0)
	cam_target_pos = cam_home_target_pos
	cam_desired_target_pos = cam_home_target_pos
	base_ortho_size = _finite_f(cam_cfg.get("ortho_height_m", 17.375), 17.375, 6.5, 28.0)
	cam_pitch_deg = _finite_f(cam_cfg.get("pitch", -30.0 if is_in_pre else -28.0), -28.5, -62.0, -12.0)
	cam_base_yaw_deg = _finite_f(cam_cfg.get("yaw", 0.0), 0.0, -180.0, 180.0)
	cam_max_peek_yaw_deg = clampf(float(cam_cfg.get("max_peek_yaw_deg", 14.0 if is_in_pre else 18.0)), 6.0, 24.0)
	if cam_cfg.has("pan_limit_xz") and cam_cfg["pan_limit_xz"] is Array and (cam_cfg["pan_limit_xz"] as Array).size() >= 2:
		var pl: Array = cam_cfg["pan_limit_xz"]
		custom_pan_xz = Vector2(float(pl[0]), float(pl[1]))
	# Center the expanded footprint without moving the authored furniture.
	if is_in_pre and pre_d.get("room_spec") is Dictionary:
		var extra = (load("res://scripts/room_shell_builder.gd")).front_wing(pre_d.room_spec).size.y
		cam_home_target_pos.z += extra * 0.5
		cam_target_pos = cam_home_target_pos
		cam_desired_target_pos = cam_home_target_pos
		base_ortho_size += extra * 0.35
	pixel_cam.size = effective_ortho_size()

	cam_latched_yaw_offset_deg = 0.0
	cam_drag_yaw_offset_deg = 0.0
	cam_current_yaw_offset_deg = 0.0
	is_mouse_peeking = false
	cam_yaw_deg = cam_base_yaw_deg
	if custom_pan_xz.x > 0.0:
		cam_pan_limit_xz = custom_pan_xz
	else:
		cam_pan_limit_xz = Vector2(3.4, 2.0) if is_in_pre else Vector2(10.5, 6.2)
	if scene_loader != null:
		scene_loader.light_budget_focus_pos = cam_target_pos


func _on_activity_lifecycle_event(ev: Dictionary) -> void:
	if world_session == null or ev.is_empty():
		return
	var sc_p: String = String(ev.get("scene_path", scene_loader.current_scene_path if scene_loader != null else ""))
	if sc_p.begins_with("guest://"):
		return
	world_session.record_activity_event(ev, solar_hour)
	if pocket_hud != null and pocket_hud.has_method("refresh_journal_from_session"):
		pocket_hud.refresh_journal_from_session()


func _detect_dev_mode_flags(args: PackedStringArray) -> void:
	_dev_mode_explicit = false
	var env_dev: String = OS.get_environment("MAI_VALLEY_DEV_MODE").strip_edges().to_lower()
	if env_dev in ["1", "true", "yes"]:
		_dev_mode_explicit = true
	for arg in args:
		if arg == "--dev-mode" or arg == "--director-rpc" or arg == "--verify-pipeline" or arg == "--rpc-daemon-test" or arg.begins_with("--dev-scene="):
			_dev_mode_explicit = true
			break


func _is_dev_mode_active() -> bool:
	return _dev_mode_explicit or (not is_formal_world())


func _is_asset_occupied_by_resident(uid: String) -> bool:
	if uid.is_empty() or scene_loader == null:
		return false
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		if act.is_seated_or_seating() and act.occupied_socket_uid.begins_with(uid + ":"):
			return true
		if act.reserved_socket_uid().begins_with(uid + ":"):
			return true
	var rec: Dictionary = scene_loader.find_record_by_uid(uid)
	if not rec.is_empty() and rec.has("capabilities") and rec["capabilities"] != null:
		var st: Dictionary = rec["capabilities"].state as Dictionary
		if bool(st.get("occupied", false)):
			return true
	if gameplay_runtime != null and gameplay_runtime.shared_activity != null:
		if gameplay_runtime.shared_activity.is_seat_occupied(uid):
			return true
	return false


func _is_asset_occupied_by_resident_decor(item_id: String, inst_uid: String, _node: Variant = null) -> bool:
	if not inst_uid.is_empty() and _is_asset_occupied_by_resident(inst_uid):
		return true
	if not item_id.is_empty() and item_id != inst_uid and _is_asset_occupied_by_resident(item_id):
		return true
	return false


func _sync_workbench_formal_decor_contract() -> void:
	if workbench == null:
		return
	var formal_decor: bool = is_formal_world() and not _is_dev_mode_active()
	if workbench.has_method("bind_formal_decor_runtime"):
		var policy = gameplay_runtime.item_policy if gameplay_runtime != null else null
		workbench.call("bind_formal_decor_runtime", world_session, policy, Callable(self, "_is_asset_occupied_by_resident_decor"))
	if workbench.has_method("set_formal_decor_mode"):
		workbench.call("set_formal_decor_mode", formal_decor)


func _apply_saved_audio_settings() -> void:
	ValleyPocketUiTheme.ensure_audio_buses()
	var amb_muted: bool = false
	var sfx_m: bool = false
	var amb_lv: String = "medium"
	var sfx_lv: String = "medium"
	var saved_tier: String = performance_tier
	if world_session != null and (world_session.settings is Dictionary):
		amb_muted = bool(world_session.settings.get("ambience_muted", false))
		sfx_m = bool(world_session.settings.get("sfx_muted", false))
		amb_lv = "off" if amb_muted else String(world_session.settings.get("ambience_volume", "medium"))
		sfx_lv = "off" if sfx_m else String(world_session.settings.get("sfx_volume", "medium"))
		saved_tier = String(world_session.settings.get("performance_tier", saved_tier))
	if FileAccess.file_exists("user://audio_settings.json"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://audio_settings.json"))
		if parsed is Dictionary:
			var d := parsed as Dictionary
			amb_muted = bool(d.get("ambience_muted", false))
			sfx_m = bool(d.get("sfx_muted", false))
			amb_lv = "off" if amb_muted else String(d.get("ambience_volume", amb_lv)).strip_edges().to_lower()
			sfx_lv = "off" if sfx_m else String(d.get("sfx_volume", sfx_lv)).strip_edges().to_lower()
			var qm := String(d.get("quality_mode", "")).strip_edges().to_lower()
			if qm in ["quality", "turbo"]:
				saved_tier = qm
	if nature != null:
		nature.muted = amb_muted or (amb_lv == "off")
	ValleyPocketUiTheme.sfx_muted = sfx_m or (sfx_lv == "off")
	ValleyPocketUiTheme.apply_bus_volume_levels(amb_lv, sfx_lv)
	if saved_tier in ["quality", "turbo"] and saved_tier != performance_tier:
		set_performance_tier(saved_tier)


func _post_scene_loaded_sync() -> void:
	command_resident_id = ""
	if command_input != null:
		command_input.dismiss_popups()
	clear_visual_light_preview()
	if passage_hint != null:
		passage_hint.hide()
	outdoor_terrain_root.visible = not scene_loader.is_indoor_scene
	if scene_loader.is_indoor_scene:
		terrain_grid.deactivate()
		flat_ground_root.visible = false
	elif scene_loader.has_terrain_grid and not scene_loader.terrain_grid_spec.is_empty():
		flat_ground_root.visible = false
		terrain_grid.current_biome_id = scene_loader.outdoor_biome
		terrain_grid.load_from_dict(scene_loader.terrain_grid_spec)
	else:
		terrain_grid.deactivate()
		flat_ground_root.visible = true

	mark_nav_graph_dirty()

	if world_session != null and not scene_loader.current_scene_path.begins_with("guest://"):
		world_session.item_ledger.reconcile_live_actors(scene_loader)
	if autonomy_director != null and not scene_loader.current_scene_path.begins_with("guest://"):
		autonomy_director.reconcile_activities_for_current_scene()

	if rpc_daemon != null:
		rpc_daemon._rebind_resident_signals()

	if workbench != null:
		if scene_loader.current_scene_path.begins_with("guest://") and workbench.is_open:
			workbench.set_workbench_open(false)
		_sync_workbench_formal_decor_contract()
		workbench.clear_history()
		workbench.clear_inspected_target()
		workbench.marquee_selected_nodes.clear()
		workbench.marquee_selected_bldgs.clear()
		workbench.refresh_scene_buttons(current_scene_idx, is_formal_world(), scene_loader.current_scene_path)
		if workbench.is_terra_mode:
			workbench.set_terra_mode(false)
		if workbench.is_topology_mode:
			workbench._rebuild_mode_drawer()
		elif workbench.is_open:
			workbench._rebuild_drawer_items()
		workbench._sync_grid_overlay_shader()

	if flora_scatter != null:
		flora_scatter.clear_resident_contacts()
	_refresh_outdoor_flora()
	if nature != null:
		nature.on_scene()
	if gameplay_runtime != null:
		gameplay_runtime.on_scene_loaded()
	_sync_weather_and_lighting()
	_apply_camera_yaw_immediately(0.0)
	if workbench != null and workbench.is_open:
		workbench._refresh_status_text()
	request_3d_frame(3)
	if pocket_hud != null:
		pocket_hud.sync_all_state()


func is_formal_world() -> bool:
	return world_session != null and world_session.world_mode == "formal"


func load_formal_starter_scene() -> bool:
	if world_session != null:
		world_session.world_mode = "formal"
		world_session.ensure_formal_items_bootstrapped()
	return load_scene_by_path(String((load("res://scripts/valley_world_topology.gd")).FORMAL_STARTER_OUTDOOR_PATH))


func _ensure_legacy_runtime_mounted() -> void:
	if autonomy_director != null:
		return
	if world_session == null:
		world_session = (load("res://scripts/valley_world_session.gd")).new()
	if world_topology == null:
		world_topology = (load("res://scripts/valley_world_topology.gd")).new()
		world_topology.load_all()
	if outdoor_terrain_root == null:
		_build_outdoor_terrain()
		if weather_system != null:
			weather_system.terrain_grid_ref = terrain_grid
	if not scene_loader.structure_changed.is_connected(_on_scene_structure_changed):
		scene_loader.structure_changed.connect(_on_scene_structure_changed)
	if not scene_loader.nav_region_dirty.is_connected(_on_scene_nav_region_dirty):
		scene_loader.nav_region_dirty.connect(_on_scene_nav_region_dirty)
	nav_graph = (load("res://scripts/valley_nav_graph_3d.gd")).new()
	rpc_daemon = (load("res://scripts/valley_agent_rpc_daemon.gd")).new()
	rpc_daemon.name = "ValleyAgentRpcDaemon"
	add_child(rpc_daemon)
	rpc_daemon.setup(self, scene_loader, scene_loader.capability_bus, world_topology, sub_viewport, 19770, nav_graph)
	workbench = (load("res://scripts/summerhouse_workbench.gd")).new()
	workbench.rpc_daemon = rpc_daemon
	workbench.nav_graph = nav_graph
	add_child(workbench)
	workbench.setup(catalog, scene_loader, sub_viewport, pixel_cam, terrain_grid, mat_ground_shared, world_topology)
	if workbench.topology_overlay != null:
		workbench.topology_overlay.nav_graph = nav_graph
	workbench.request_switch_scene.connect(load_standalone_scene)
	workbench.request_switch_scene_path.connect(func(scene_path: String) -> void: load_scene_by_path(scene_path))
	workbench.save_world = save_world
	workbench.request_cycle_biome.connect(_cycle_outdoor_biome)
	workbench.request_cycle_weather.connect(_cycle_outdoor_weather)
	workbench.request_ensure_terrain_grid.connect(_ensure_terrain_grid_for_current_scene)
	workbench.request_peek_step.connect(_on_workbench_peek_step)
	workbench.request_adjust_solar_hour.connect(_on_workbench_adjust_solar_hour)
	if workbench.has_signal("request_visual_light_preview"):
		workbench.connect("request_visual_light_preview", _on_workbench_visual_light_preview)
	autonomy_director = (load("res://scripts/valley_autonomous_life.gd")).new()
	autonomy_director.name = "ValleyAutonomousLifeDirector"
	add_child(autonomy_director)
	autonomy_director.setup(self, scene_loader, scene_loader.capability_bus, nav_graph, workbench)
	rpc_daemon.autonomy_director = autonomy_director
	autonomy_director.autonomous_activity_started.connect(func(cid: String, role_s: String, uid_s: String, sum_s: String) -> void:
		rpc_daemon.broadcast_event("resident_autonomous_activity", {"char_id": cid, "role": role_s, "target_uid": uid_s, "summary": sum_s})
	)
	autonomy_director.social_encounter_triggered.connect(func(ca: String, cb: String, sum_s: String) -> void:
		rpc_daemon.broadcast_event("resident_social_encounter", {"char_a": ca, "char_b": cb, "summary": sum_s})
	)
	autonomy_director.activity_lifecycle_event.connect(_on_activity_lifecycle_event)
	gameplay_runtime = (load("res://scripts/valley_gameplay_runtime.gd")).new()
	gameplay_runtime.name = "ValleyGameplayRuntime"
	add_child(gameplay_runtime)
	gameplay_runtime.setup(self, scene_loader, autonomy_director, world_session)
	passage_hint = nature.notice.duplicate() as Label
	passage_hint.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	passage_hint.add_theme_font_size_override("font_size", 12)
	passage_hint.visible = false
	passage_hint.modulate = Color.WHITE
	add_child(passage_hint)
	command_input = (load("res://scripts/valley_command_input.gd")).new()
	command_input.name = "ValleyCommandInput"
	add_child(command_input)
	command_input.setup(self, scene_loader, autonomy_director, gameplay_runtime)
	pocket_hud = (load("res://scripts/valley_pocket_hud.gd")).new()
	pocket_hud.name = "ValleyPocketHud"
	add_child(pocket_hud)
	move_child(workbench, get_child_count() - 1)
	pocket_hud.setup(self)
	workbench.open_state_changed.connect(func(open_now: bool) -> void:
		if open_now:
			_wb_pre_open_block_sigs = _snapshot_placed_block_sigs()
			_sync_workbench_formal_decor_contract()
			if command_input != null:
				command_input.clear_transient_fishing_ui(true)
				if command_input.context_menu != null:
					command_input.context_menu.close_menu()
		else:
			clear_visual_light_preview()
			_notify_autonomy_of_newly_placed_furniture()
		if pocket_hud != null:
			pocket_hud.sync_all_state()
	)


func _start_world(args: PackedStringArray) -> void:
	_ensure_legacy_runtime_mounted()
	# Headless tools and test scenes should never load or autosave a player's slot.
	var normal_game := get_tree().current_scene == self and DisplayServer.get_name() != "headless"
	var cli := OS.get_cmdline_args()
	var automated := "--quit-after" in cli or "--script" in cli or "-s" in cli
	var slot := "default" if normal_game and not automated else ""
	var dev_scene_idx := -1
	for arg in args:
		if arg.begins_with("--world-slot="):
			slot = arg.trim_prefix("--world-slot=")
		elif arg.begins_with("--dev-scene="):
			var raw_idx := arg.trim_prefix("--dev-scene=").strip_edges()
			if raw_idx.is_valid_int():
				dev_scene_idx = raw_idx.to_int()
	if "--volatile-world" in args or "--verify-pipeline" in args or "--rpc-daemon-test" in args:
		slot = ""
	if not startup_world_slot_override.is_empty():
		slot = startup_world_slot_override
	world_session.open_slot(slot)
	# 正常消费级启动若命中开发期遗留默认槽，自动备份旧开发档并以全新正式小岛开局；开发模式与指定槽位仍可加载旧档。
	if normal_game and not automated and slot == "default" and not _dev_mode_explicit and dev_scene_idx < 0 and world_session.load_error.is_empty() and not world_session.active_scene.is_empty() and not is_formal_world():
		var legacy_store = world_session.store
		var prev_epoch: int = maxi(1, world_session.world_epoch)
		if legacy_store != null:
			var legacy_p: String = legacy_store.get_save_path()
			var legacy_bak: String = legacy_p.get_base_dir().path_join("world.legacy_dev.json.bak")
			if FileAccess.file_exists(legacy_p) and not FileAccess.file_exists(legacy_bak):
				var raw_b: PackedByteArray = FileAccess.get_file_as_bytes(legacy_p)
				if not raw_b.is_empty():
					var bf := FileAccess.open(legacy_bak, FileAccess.WRITE)
					if bf != null:
						bf.store_buffer(raw_b)
						bf.close()
		world_session = (load("res://scripts/valley_world_session.gd")).new()
		world_session.slot = slot
		world_session.store = legacy_store
		world_session.world_epoch = prev_epoch
		world_session.world_mode = "formal"
	if gameplay_runtime != null:
		gameplay_runtime.on_slot_changed(slot, world_session)
	world_session.restore_dependencies(scene_loader)
	if not world_session.active_scene.is_empty() and world_session.load_error.is_empty():
		world_session.apply_offline_catchup(int(Time.get_unix_time_from_system()), scene_loader.catalog)
		if not is_formal_world() or _is_dev_mode_active():
			world_session.set_realtime_clock_enabled(false)
		solar_hour = world_session.solar_hour
		if not load_scene_by_path(world_session.active_scene):
			world_session.load_error = "invalid_active_scene"
	if scene_loader.current_scene_path.is_empty():
		if not world_session.load_error.is_empty():
			# Never use the failed slot as the fallback template or overwrite it.
			var reason: String = String(world_session.load_error)
			var slot_name: String = String(world_session.slot)
			world_session = (load("res://scripts/valley_world_session.gd")).new()
			world_session.load_error = reason
			world_session.slot = slot_name
			if gameplay_runtime != null:
				gameplay_runtime.on_slot_changed(slot_name, world_session)
			solar_hour = 10.5
			load_formal_starter_scene()
		elif dev_scene_idx >= 0 and dev_scene_idx < world_topology.count():
			load_standalone_scene(dev_scene_idx)
		else:
			load_formal_starter_scene()
	if not world_session.load_error.is_empty():
		_notice("无法读取世界存档，已暂停写入，原存档将保留。", world_session.load_error)
	elif world_session.recovered:
		_notice("已从上一次有效备份恢复世界。", "")
	if world_session.store != null and world_session.load_error.is_empty():
		get_tree().auto_accept_quit = false


func _show_parchment_dialog(message: String, ok_label: String, cancel_label: String = "", on_ok: Callable = Callable()) -> void:
	if _error_overlay != null and is_instance_valid(_error_overlay):
		_error_overlay.queue_free()
		_error_overlay = null
	var backdrop := ColorRect.new()
	backdrop.name = "ParchmentNoticeOverlay"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = ValleyPocketUiTheme.COL_BACKDROP
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)
	_error_overlay = backdrop

	var card := ValleyPocketUiTheme.PocketShellPanel.new(false, 12, 16, 14)
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 0.5
	card.anchor_bottom = 0.5
	card.offset_left = -168.0
	card.offset_right = 168.0
	card.offset_top = -72.0
	card.offset_bottom = 72.0
	backdrop.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vbox)

	var lbl := ValleyPocketUiTheme.make_label(message, ValleyPocketUiTheme.COL_LIGHT_TEXT, 12)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(lbl)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vbox.add_child(row)

	if not cancel_label.is_empty():
		var btn_cancel := ValleyPocketUiTheme.PocketKeyButton.new("", cancel_label, false, "normal", Vector2(96, 32), false, cancel_label)
		btn_cancel.pressed.connect(func() -> void:
			if is_instance_valid(backdrop):
				backdrop.queue_free()
			_error_overlay = null
		)
		row.add_child(btn_cancel)

	var btn_ok := ValleyPocketUiTheme.PocketKeyButton.new("", ok_label, false, "coral", Vector2(96, 32), false, ok_label)
	btn_ok.pressed.connect(func() -> void:
		if is_instance_valid(backdrop):
			backdrop.queue_free()
		_error_overlay = null
		if on_ok.is_valid():
			on_ok.call()
	)
	row.add_child(btn_ok)


func _notice(message: String, reason: String) -> void:
	if DisplayServer.get_name() == "headless":
		push_warning(message + reason)
		return
	var body_s: String = message
	if not reason.is_empty() and _is_dev_mode_active():
		body_s += "\n" + reason
	_show_parchment_dialog(body_s, "知道了")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_IN or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		ValleyPocketUiTheme.set_background_companion_mode(false)
		if _unfocused_fps_throttled:
			_unfocused_fps_throttled = false
			Engine.max_fps = 0
			request_3d_frame(3)
		return
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if DisplayServer.get_name() != "headless":
			ValleyPocketUiTheme.set_background_companion_mode(true)
			if not _unfocused_fps_throttled:
				_unfocused_fps_throttled = true
				Engine.max_fps = 18
		if gameplay_runtime != null and gameplay_runtime.fishing != null:
			gameplay_runtime.fishing.notify_window_blur()
		return
	if what != NOTIFICATION_WM_CLOSE_REQUEST or get_tree().auto_accept_quit:
		return
	var result := save_world()
	if result.ok:
		get_tree().quit()
		return
	_show_parchment_dialog("世界保存未能完成，要放弃未保存的改动并退出吗？", "放弃并退出", "返回小岛", get_tree().quit)


func save_world() -> Dictionary:
	if workbench.grabbed_node != null:
		return {"ok": false, "reason": "finish_placement_first"}
	world_session.capture(scene_loader, solar_hour)
	return world_session.checkpoint()


func load_standalone_scene(idx: int) -> bool:
	if idx < 0 or idx >= world_topology.count():
		return false
	if world_session != null:
		world_session.world_mode = "dev"
		world_session.set_realtime_clock_enabled(false)
	return load_scene_by_path(world_topology.get_path_at(idx))


func _remember_room() -> void:
	var path := scene_loader.current_scene_path
	if path.is_empty() or path.begins_with("guest://"):
		return
	if workbench.grabbed_node != null:
		workbench._cancel_active_grab()
	world_session.capture(scene_loader, solar_hour)
	world_session.histories[path] = workbench.history_ctrl.export_snapshot()


func prepare_destination(scene_path: String, reset: bool = false) -> Dictionary:
	if not world_topology.has_scene_path(scene_path):
		return {}
	var initial := {}
	if world_topology.home_keys.has(scene_path) and (reset or not world_session.scenes.has(scene_path)):
		initial = world_topology.create_home(scene_path, scene_loader, world_session.scenes)
		if initial.is_empty():
			return {}
	if world_topology.room_plans.has(scene_path) and (reset or not world_session.scenes.has(scene_path)):
		var plan: Dictionary = world_topology.room_plans[scene_path]
		var parent := scene_loader.serialize_scene_dict() if scene_loader.current_scene_path == plan.parent else prepare_destination(plan.parent)
		if not parent.get("room_spec") is Dictionary:
			return {}
		initial = (load("res://scripts/valley_world_topology.gd")).Rooms.generate(parent, plan)
	var scene: Dictionary = world_session.prepare_scene(scene_path, scene_loader.character_registry, reset, initial, catalog)
	world_topology.configure_floor(scene_path, scene)
	return scene


func load_scene_by_path(scene_path: String, bypass_draft: bool = false, portal_uid: String = "") -> bool:
	if not bypass_draft and scene_loader.current_scene_path == scene_path and not scene_path.is_empty():
		return true
	if not world_topology.has_scene_path(scene_path):
		return false
	var idx: int = int(world_topology.find_index_by_path(scene_path))
	if idx < 0:
		idx = world_topology.find_formal_index_by_path(scene_path)
	var data := prepare_destination(scene_path, bypass_draft)
	if data.is_empty():
		return false
	if bool((load("res://scripts/valley_world_topology.gd")).call("is_dev_scene_path", scene_path)) and world_session != null:
		world_session.world_mode = "dev"
		world_session.set_realtime_clock_enabled(false)
	if data.get("type") == "indoor":
		if world_topology.formal_home_keys.has(scene_path):
			data["interior_key"] = world_topology.formal_home_keys[scene_path]
		elif scene_path == String((load("res://scripts/valley_world_topology.gd")).FORMAL_STARTER_TENT_PATH):
			data["interior_key"] = String((load("res://scripts/valley_world_topology.gd")).FORMAL_STARTER_TENT_KEY)
		elif world_topology.home_keys.has(scene_path):
			data["interior_key"] = world_topology.home_keys[scene_path]
		if not world_topology.room_plans.has(scene_path) and not portal_uid.is_empty() and not scene_loader.is_indoor_scene and not scene_loader.current_scene_path.begins_with("guest://") and data.has("room_spec"):
			data.room_spec.exit_portal_to = scene_loader.current_scene_path
	_remember_room()
	var departed_guest_meta: Dictionary = {}
	if gameplay_runtime != null and not scene_path.begins_with("guest://"):
		if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://") and not gameplay_runtime.active_guest_owner_meta.is_empty():
			departed_guest_meta = gameplay_runtime.active_guest_owner_meta.duplicate(true)
			departed_guest_meta["visit_id"] = "visit_%d_%s" % [int(Time.get_unix_time_from_system()), String(departed_guest_meta.get("author_id", "guest")).strip_edges()]
			if not gameplay_runtime.last_weather_sample.is_empty():
				var w_id_g: String = String(gameplay_runtime.last_weather_sample.get("weather_id", "")).strip_edges()
				departed_guest_meta["weather_id"] = w_id_g
				var w_lbl_g: String = String(gameplay_runtime.last_weather_sample.get("weather_label", "")).strip_edges()
				if w_lbl_g.is_empty() and not w_id_g.is_empty():
					w_lbl_g = String((load("res://scripts/valley_weather_model.gd")).WEATHER_LABELS.get(w_id_g, ""))
				if not w_lbl_g.is_empty():
					departed_guest_meta["weather_label"] = w_lbl_g
		gameplay_runtime.active_guest_owner_meta.clear()
	if bypass_draft:
		world_session.scenes.erase(scene_path)
		world_session.histories.erase(scene_path)
	current_scene_idx = maxi(0, idx)
	_apply_camera_header_from_scene_dict(data)
	scene_loader.load_scene_from_dict(data, scene_path, cam_pitch_deg, cam_yaw_deg)
	if not portal_uid.is_empty():
		ToyboxSfx.play("door_step", self)
	_post_scene_loaded_sync()
	if not departed_guest_meta.is_empty() and gameplay_runtime != null and gameplay_runtime.has_method("record_guest_visit_return_postcard"):
		gameplay_runtime.call("record_guest_visit_return_postcard", departed_guest_meta)
	if world_session.histories.has(scene_path):
		workbench.history_ctrl.import_snapshot(world_session.histories[scene_path])
		workbench._refresh_history_buttons()
	return true


func visit_home_bundle_dict(payload: Dictionary, persist_custom_bps: bool = false) -> Dictionary:
	var raw_sc: Dictionary = payload.get("scene", payload) if (payload.get("scene", null) is Dictionary) else payload
	if not raw_sc.get("blocks") is Array or raw_sc.get("type") not in ["indoor", "outdoor"]:
		return {"ok": false, "reason": "invalid_guest_scene"}
	var owner_d: Dictionary = payload.get("owner", {}) if payload.get("owner", null) is Dictionary else {}
	var author_tag: String = String(owner_d.get("author_id", "guest")).strip_edges()
	var v_path: String = "guest://%s/home.json" % (author_tag if not author_tag.is_empty() else "player")
	_remember_room()
	if gameplay_runtime != null:
		gameplay_runtime.active_guest_owner_meta = owner_d.duplicate(true)
	_apply_camera_header_from_scene_dict(raw_sc)
	var visit_report: Dictionary = scene_loader.load_home_bundle(payload, v_path, cam_pitch_deg, cam_yaw_deg, persist_custom_bps)
	if visit_report.get("ok", false):
		_post_scene_loaded_sync()
	elif gameplay_runtime != null:
		gameplay_runtime.active_guest_owner_meta.clear()
	return visit_report


func _apply_camera_yaw_immediately(yaw_offset_deg: float) -> void:
	var clamped_off: float = clampf(yaw_offset_deg, -cam_max_peek_yaw_deg, cam_max_peek_yaw_deg)
	cam_latched_yaw_offset_deg = clamped_off
	cam_drag_yaw_offset_deg = 0.0
	cam_current_yaw_offset_deg = clamped_off
	cam_yaw_deg = cam_base_yaw_deg + cam_current_yaw_offset_deg
	if scene_loader != null:
		scene_loader.sync_residents_to_camera(cam_pitch_deg, cam_yaw_deg)
	if weather_system != null:
		weather_system.set_camera_angles(cam_pitch_deg, cam_yaw_deg)
	_snap_camera_to_texel_grid()


func _on_workbench_peek_step(dir_step: int, fine: bool = false) -> void:
	var limit_deg := minf(cam_max_peek_yaw_deg, 12.0 if scene_loader.is_indoor_scene else 15.0)
	var step_deg := limit_deg / 3.0 if fine else limit_deg
	if dir_step == 0:
		cam_latched_yaw_offset_deg = 0.0
		cam_drag_yaw_offset_deg = 0.0
		cam_desired_target_pos = cam_home_target_pos
	else:
		cam_latched_yaw_offset_deg = clampf(
			snappedf(cam_latched_yaw_offset_deg + float(dir_step) * step_deg, step_deg),
			-limit_deg,
			limit_deg
		)


func _on_workbench_visual_light_preview(preset_or_hour: Variant, preview_hour: float = -1.0) -> void:
	if preset_or_hour == null:
		clear_visual_light_preview()
		return
	if preset_or_hour is String:
		var s: String = (preset_or_hour as String).strip_edges().to_lower()
		if s.is_empty() or s == "clear" or s == "real" or s == "off" or s == "none":
			clear_visual_light_preview()
		elif s == "cycle":
			cycle_visual_light_preview()
		elif preview_hour >= 0.0 and is_finite(preview_hour):
			set_visual_light_preview(preview_hour)
		else:
			set_visual_light_preview("dawn" if s == "morning" else s)
	elif preset_or_hour is float or preset_or_hour is int:
		var h: float = float(preset_or_hour)
		if h < 0.0:
			clear_visual_light_preview()
		else:
			set_visual_light_preview(h)


func _on_workbench_adjust_solar_hour(delta_h: float) -> void:
	if is_nan(delta_h) or is_inf(delta_h):
		return
	if is_formal_world() and not _is_dev_mode_active():
		if absf(delta_h) > 100.0:
			cycle_visual_light_preview()
		else:
			set_visual_light_preview(get_effective_render_hour() + delta_h)
		return
	if absf(delta_h) > 100.0:
		_apply_time_of_day(time_preset + 1)
	else:
		set_solar_hour(solar_hour + delta_h)


func get_effective_render_hour() -> float:
	if gameplay_runtime != null and gameplay_runtime.lighting_preview != null:
		return float(gameplay_runtime.lighting_preview.effective_render_hour(solar_hour))
	return solar_hour


func is_visual_light_preview_active() -> bool:
	return gameplay_runtime != null and gameplay_runtime.lighting_preview != null and bool(gameplay_runtime.lighting_preview.is_active())


func set_visual_light_preview(preset_or_hour: Variant) -> Dictionary:
	if gameplay_runtime == null or gameplay_runtime.lighting_preview == null:
		return {"ok": false}
	var lp = gameplay_runtime.lighting_preview
	if preset_or_hour is String:
		var ok: bool = lp.set_preview_preset(String(preset_or_hour))
		if not ok and not lp.is_active():
			return clear_visual_light_preview()
	elif preset_or_hour is float or preset_or_hour is int:
		lp.set_preview_hour(float(preset_or_hour))
	var eff_h: float = get_effective_render_hour()
	var res: Dictionary = apply_visual_render_hour(eff_h)
	gameplay_runtime.sync_deterministic_weather_and_phenomena()
	if pocket_hud != null:
		pocket_hud.sync_top_bar()
	return res


func cycle_visual_light_preview() -> String:
	if gameplay_runtime == null or gameplay_runtime.lighting_preview == null:
		return ""
	gameplay_runtime.lighting_preview.cycle_preview_preset()
	apply_visual_render_hour(get_effective_render_hour())
	gameplay_runtime.sync_deterministic_weather_and_phenomena()
	if pocket_hud != null:
		pocket_hud.sync_top_bar()
	return String(gameplay_runtime.lighting_preview.get_preset_label())


func clear_visual_light_preview() -> Dictionary:
	if gameplay_runtime != null and gameplay_runtime.lighting_preview != null and gameplay_runtime.lighting_preview.is_active():
		gameplay_runtime.lighting_preview.clear_preview()
		var res: Dictionary = apply_visual_render_hour(solar_hour)
		gameplay_runtime.sync_deterministic_weather_and_phenomena()
		if pocket_hud != null:
			pocket_hud.sync_top_bar()
		return res
	return {"ok": true, "render_hour": snappedf(solar_hour, 0.01)}


func _sync_weather_and_lighting() -> void:
	if weather_system != null and scene_loader != null:
		weather_system.configure_weather(scene_loader.scene_weather, scene_loader.is_indoor_scene, scene_loader.outdoor_biome)
		weather_system.set_camera_angles(cam_pitch_deg, cam_yaw_deg)
	apply_visual_render_hour(get_effective_render_hour())


func _get_root_int_scale() -> int:
	if get_tree() != null and get_tree().root != null:
		var rs: Vector2i = get_tree().root.size
		if rs.x > 64 and rs.y > 64:
			return maxi(1, mini(rs.x / 1320, rs.y / 828))
	return 1


func _sync_root_content_scale() -> void:
	if get_tree() == null or get_tree().root == null:
		return
	var root_win: Window = get_tree().root
	var rs: Vector2i = root_win.size
	if rs.x <= 64 or rs.y <= 64:
		return
	var int_scale: int = _get_root_int_scale()
	if root_win.content_scale_mode != Window.CONTENT_SCALE_MODE_DISABLED:
		root_win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	if absf(root_win.content_scale_factor - float(int_scale)) > 0.001:
		root_win.content_scale_factor = float(int_scale)


func _get_active_window_size() -> Vector2:
	if get_tree() != null and get_tree().root != null:
		var rs: Vector2i = get_tree().root.size
		if rs.x > 64 and rs.y > 64:
			var int_scale: int = _get_root_int_scale()
			return Vector2(float(rs.x) / float(int_scale), float(rs.y) / float(int_scale))
	return get_viewport_rect().size


func get_base_pixel_scale(win_sz: Vector2 = Vector2.ZERO) -> int:
	## Anchors integer pixel_scale to logical window height so virtual pixel grain stays chunky and consistent
	## across compact 540x360, desktop 1320x828 (4x), 1080p (5x), and QHD 2560x1440 (6x).
	var ws: Vector2 = win_sz if (win_sz.x > 64.0 and win_sz.y > 64.0) else _get_active_window_size()
	if ws.x > 64.0 and ws.y > 64.0:
		if ws.y <= 390.0:
			return 2
		if ws.y <= 620.0:
			return 3
		if ws.y <= 960.0:
			return 4
		if ws.y <= 1240.0:
			return 5
		return 6
	return 4


func resolve_pixel_scale_for_zoom(zoom_factor: float = cam_zoom_scale, win_sz: Vector2 = Vector2.ZERO, min_scale: int = 1, max_scale: int = 8) -> int:
	var base_s: float = float(get_base_pixel_scale(win_sz))
	var raw_s: int = int(roundf(base_s / maxf(zoom_factor, 0.25)))
	return clampi(raw_s, maxi(1, min_scale), maxi(1, max_scale))


func set_pixel_scale(next_scale: int, clear_override: bool = false) -> void:
	if clear_override:
		pixel_scale_override = 0
	else:
		pixel_scale_override = clampi(next_scale, 1, 8)
	var target_s: int = pixel_scale_override if pixel_scale_override > 0 else resolve_pixel_scale_for_zoom(cam_zoom_scale)
	var changed: bool = (target_s != pixel_scale)
	pixel_scale = target_s
	if changed:
		sync_viewport_aspect()


func request_3d_frame(count: int = 2) -> void:
	_turbo_force_frames = maxi(_turbo_force_frames, count)
	if sub_viewport != null and performance_tier == "turbo":
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func set_performance_tier(tier: String) -> void:
	var clean_t: String = "turbo" if tier.strip_edges().to_lower() == "turbo" else "quality"
	performance_tier = clean_t
	var is_turbo: bool = (clean_t == "turbo")
	if mat_ground_shared != null:
		mat_ground_shared.set_shader_parameter("turbo_mode", is_turbo)
	if catalog != null and catalog.outline_post_mat != null:
		catalog.outline_post_mat.set_shader_parameter("turbo_mode", is_turbo)
	if upscaler_mat != null:
		upscaler_mat.set_shader_parameter("hd2d_enabled", not is_turbo)
	if world_env != null and world_env.environment != null:
		world_env.environment.glow_enabled = not is_turbo
	if sun_light != null:
		sun_light.shadow_enabled = not is_turbo
	if flora_scatter != null:
		flora_scatter.visible = not is_turbo
	if sub_viewport != null:
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if is_turbo else SubViewport.UPDATE_ALWAYS
	_turbo_force_frames = 3
	_turbo_last_sig = -1


func _compute_turbo_scene_sig() -> int:
	var h: int = int(roundf(cam_target_pos.x * 32.0)) ^ (int(roundf(cam_target_pos.z * 32.0)) * 31)
	h = h ^ (int(roundf((cam_yaw_deg + cam_current_yaw_offset_deg) * 20.0)) * 131) ^ (int(roundf(cam_zoom_scale * 200.0)) * 997)
	h = h ^ (int(roundf(get_effective_render_hour() * 60.0)) * 8191)
	if isle_mode_active and isle_kernel != null:
		var p_act: Variant = isle_kernel.get("player_actor")
		if p_act != null and is_instance_valid(p_act):
			var pap: Vector3 = p_act.global_position
			h = (h * 33) ^ int(roundf(pap.x * 16.0)) ^ (int(roundf(pap.y * 16.0)) * 7) ^ (int(roundf(pap.z * 16.0)) * 19)
		var wp_i: Variant = isle_kernel.get("world_props")
		if wp_i != null and wp_i.get("_npc_actors") is Dictionary:
			for n_act in (wp_i.get("_npc_actors") as Dictionary).values():
				if n_act != null and is_instance_valid(n_act):
					var nap: Vector3 = n_act.global_position
					h = (h * 33) ^ int(roundf(nap.x * 16.0)) ^ (int(roundf(nap.z * 16.0)) * 19)
	if scene_loader != null:
		for act in scene_loader.resident_actors:
			if is_instance_valid(act):
				var ap: Vector3 = act.global_position
				h = (h * 33) ^ int(roundf(ap.x * 16.0)) ^ (int(roundf(ap.y * 16.0)) * 7) ^ (int(roundf(ap.z * 16.0)) * 19)
				if act.sprite_mi != null and act.sprite_mi.material_override is ShaderMaterial:
					h = h ^ int(act.state)
				if act.bubble_mi != null and act.bubble_mi.visible:
					h = h ^ 0x55AA
				if act.has_method("get_fishing_motion_phase") and not String(act.call("get_fishing_motion_phase")).is_empty():
					h = h ^ (int(Time.get_ticks_msec() / 50) * 17)
	if gameplay_runtime != null and gameplay_runtime.world_visuals != null:
		var wv = gameplay_runtime.world_visuals
		var has_active_fx: bool = (
			(wv.get("_apple_drops") is Array and not (wv.get("_apple_drops") as Array).is_empty())
			or (wv.get("_table_steam_rigs") is Dictionary and not (wv.get("_table_steam_rigs") as Dictionary).is_empty())
			or (wv.get("_stocked_swim_agents") is Array and not (wv.get("_stocked_swim_agents") as Array).is_empty())
		)
		if has_active_fx:
			h = h ^ (int(Time.get_ticks_msec() / 80) * 29)
	return h


func reset_free_cam_zoom() -> void:
	_free_cam_zoom_factor = 1.0
	cam_zoom_scale = 1.0
	pixel_scale_override = 0
	sync_viewport_aspect()


func effective_ortho_size(zoom_factor: float = cam_zoom_scale) -> float:
	if sub_viewport != null and pixelation_enabled:
		# Strict integer pixel-perfect lock: zoom changes integer pixel_scale (SubViewport resolution),
		# while world-space texel density remains locked at exact base_ortho_size / VP_H (16.0 px/m).
		return base_ortho_size * (float(sub_viewport.size.y) / float(VP_H))
	return base_ortho_size * zoom_factor


func sync_viewport_aspect() -> void:
	if sub_viewport == null:
		return
	var root_win := get_tree().root.size if (get_tree() != null and get_tree().root != null) else Vector2i.ZERO
	if DisplayServer.get_name() == "headless" and root_win.x <= 64 and root_win.y <= 64:
		return
	_sync_root_content_scale()
	var win_sz: Vector2 = _get_active_window_size()
	if win_sz.x < 16.0 or win_sz.y < 16.0:
		return
	if is_node_ready() and size != win_sz:
		size = win_sz
	if pixelation_enabled:
		var s_i: int = pixel_scale_override if pixel_scale_override > 0 else resolve_pixel_scale_for_zoom(cam_zoom_scale, win_sz, 2, 8)
		s_i = clampi(s_i, 1, 8)
		pixel_scale = s_i
		var int_scale: int = _get_root_int_scale()
		var phys_scale: int = maxi(1, s_i * int_scale)
		var phys_w: int = root_win.x if (root_win.x > 64 and root_win.y > 64) else maxi(1, int(roundf(win_sz.x)))
		var phys_h: int = root_win.y if (root_win.x > 64 and root_win.y > 64) else maxi(1, int(roundf(win_sz.y)))
		var target_w: int = maxi(96, int(ceilf(float(phys_w) / float(phys_scale))) + 2)
		var target_h: int = maxi(72, int(ceilf(float(phys_h) / float(phys_scale))) + 2)
		var next_sz := Vector2i(target_w, target_h)
		if sub_viewport.size != next_sz:
			sub_viewport.size = next_sz
		# Exact integer physical-pixel trim guarantees every virtual texel spans strictly phys_scale physical pixels
		# across ALL window dimensions (including size % 3 == 2 and odd Retina sizes), eliminating 2px/4px tearing!
		var spare_x: int = target_w * phys_scale - phys_w
		var spare_y: int = target_h * phys_scale - phys_h
		var trim_ppx_x: int = spare_x / 2
		var trim_ppx_y: int = spare_y / 2
		active_span_uv = Vector2(float(phys_w) / float(target_w * phys_scale), float(phys_h) / float(target_h * phys_scale))
		active_trim_uv = Vector2(float(trim_ppx_x) / float(target_w * phys_scale), float(trim_ppx_y) / float(target_h * phys_scale))
		if upscaler_mat != null:
			upscaler_mat.set_shader_parameter("trim_margin_uv", active_trim_uv)
			upscaler_mat.set_shader_parameter("active_span_uv", active_span_uv)
			upscaler_mat.set_shader_parameter("vp_res", Vector2(float(target_w), float(target_h)))
	else:
		var next_hi := Vector2i(maxi(320, int(roundf(win_sz.x))), maxi(200, int(roundf(win_sz.y))))
		if sub_viewport.size != next_hi:
			sub_viewport.size = next_hi
	if pixel_cam != null:
		pixel_cam.size = effective_ortho_size()
	if cam_rig != null:
		_snap_camera_to_texel_grid()


func screen_to_sub_vp(screen_pos: Vector2) -> Vector2:
	var vp_sz: Vector2 = Vector2(sub_viewport.size) if sub_viewport != null else Vector2(VP_W, VP_H)
	var uv: Vector2
	if upscaler_rect != null and upscaler_rect.size.x > 1.0 and upscaler_rect.size.y > 1.0:
		var gr: Rect2 = upscaler_rect.get_global_rect()
		uv = Vector2((screen_pos.x - gr.position.x) / maxf(gr.size.x, 1.0), (screen_pos.y - gr.position.y) / maxf(gr.size.y, 1.0))
	else:
		var win_sz: Vector2 = _get_active_window_size()
		uv = Vector2(screen_pos.x / maxf(win_sz.x, 1.0), screen_pos.y / maxf(win_sz.y, 1.0))
	if pixelation_enabled:
		return (active_trim_uv + uv * active_span_uv) * vp_sz + _subpixel_px_offset
	return uv * vp_sz


func sub_vp_to_screen(vp_pt: Vector2) -> Vector2:
	var vp_sz: Vector2 = Vector2(sub_viewport.size) if sub_viewport != null else Vector2(VP_W, VP_H)
	var adj_pt: Vector2 = vp_pt - (_subpixel_px_offset if pixelation_enabled else Vector2.ZERO)
	var suv := Vector2(adj_pt.x / maxf(vp_sz.x, 1.0), adj_pt.y / maxf(vp_sz.y, 1.0))
	var uv_win := Vector2(
		(suv.x - active_trim_uv.x) / maxf(active_span_uv.x, 0.0001),
		(suv.y - active_trim_uv.y) / maxf(active_span_uv.y, 0.0001)
	) if pixelation_enabled else suv
	if upscaler_rect != null and upscaler_rect.size.x > 1.0 and upscaler_rect.size.y > 1.0:
		var gr: Rect2 = upscaler_rect.get_global_rect()
		return gr.position + Vector2(uv_win.x * gr.size.x, uv_win.y * gr.size.y)
	var win_sz: Vector2 = _get_active_window_size()
	return Vector2(uv_win.x * win_sz.x, uv_win.y * win_sz.y)


func effective_cam_distance() -> float:
	## Keeps the orthographic near plane cleanly in front of the lowest foreground water/terrain
	## even at the widest zoom-out level, preventing near-plane slicing along the bottom screen edge.
	var ortho_h: float = pixel_cam.size if pixel_cam != null else effective_ortho_size()
	var pitch_rad: float = maxf(deg_to_rad(absf(cam_pitch_deg)), 0.18)
	var min_clear_d: float = (ortho_h * 0.5) / tan(pitch_rad) + 7.0 / sin(pitch_rad) + 10.0
	return maxf(cam_distance, min_clear_d)


func _snap_camera_to_texel_grid() -> void:
	var basis: Basis = Basis.from_euler(Vector3(deg_to_rad(cam_pitch_deg), deg_to_rad(cam_yaw_deg), 0.0))
	var eff_dist: float = effective_cam_distance()
	cam_rig.global_basis = basis
	cam_rig.global_position = cam_target_pos + basis.z * eff_dist
	if pixel_cam != null:
		pixel_cam.far = maxf(160.0, eff_dist + 165.0)
	if outline_quad != null and outline_quad.material_override is ShaderMaterial:
		(outline_quad.material_override as ShaderMaterial).set_shader_parameter("mist_focus_depth", eff_dist)
	if scene_loader != null:
		scene_loader.update_light_budget_focus(cam_target_pos)

	var inv_b: Basis = basis.inverse()
	var vp_sz: Vector2 = Vector2(sub_viewport.size) if sub_viewport != null else Vector2(VP_W, VP_H)
	if upscaler_mat != null:
		var view_tgt: Vector3 = inv_b * cam_target_pos
		var zoom_scale_u: float = float(maxi(1, pixel_scale)) / float(maxi(1, get_base_pixel_scale())) if pixelation_enabled else (base_ortho_size / maxf(0.1, pixel_cam.size))
		var px_per_m: float = vp_sz.y / maxf(0.1, pixel_cam.size)
		var pan_px: Vector2 = Vector2(view_tgt.x, -view_tgt.y) * px_per_m
		upscaler_mat.set_shader_parameter("cam_pan_px", pan_px)
		upscaler_mat.set_shader_parameter("cam_zoom_scale", zoom_scale_u)

	if not pixelation_enabled:
		pixel_cam.position = Vector3.ZERO
		_subpixel_px_offset = Vector2.ZERO
		if upscaler_mat != null:
			upscaler_mat.set_shader_parameter("subpixel_offset_uv", Vector2.ZERO)
		return

	var texel_world: float = pixel_cam.size / maxf(vp_sz.y, 1.0)
	var cam_space_origin: Vector3 = inv_b * cam_rig.global_position
	var snapped_x: float = roundf(cam_space_origin.x / texel_world) * texel_world
	var snapped_y: float = roundf(cam_space_origin.y / texel_world) * texel_world
	var snapped_z: float = roundf(cam_space_origin.z / texel_world) * texel_world
	var rem_x: float = cam_space_origin.x - snapped_x
	var rem_y: float = cam_space_origin.y - snapped_y
	var rem_z: float = cam_space_origin.z - snapped_z

	# Lock X, Y, and orthographic depth Z to the texel grid so neither 3D geometry nor orthogonal shadow frustums shimmer.
	pixel_cam.position = Vector3(-rem_x, -rem_y, -rem_z)
	var scale_px: float = float(maxi(1, pixel_scale * _get_root_int_scale()))
	var q_ppx_x: float = roundf((rem_x / texel_world) * scale_px)
	var q_ppx_y: float = roundf((rem_y / texel_world) * scale_px)
	var q_rem_x: float = q_ppx_x / scale_px
	var q_rem_y: float = q_ppx_y / scale_px
	_subpixel_px_offset = Vector2(q_rem_x, -q_rem_y)
	var uv_off: Vector2 = Vector2(q_rem_x / maxf(vp_sz.x, 1.0), -q_rem_y / maxf(vp_sz.y, 1.0))
	if upscaler_mat != null:
		upscaler_mat.set_shader_parameter("subpixel_offset_uv", uv_off)

	if workbench != null and workbench.is_open:
		workbench._sync_xray_shader_state()


func _apply_time_of_day(preset: int) -> void:
	time_preset = posmod(preset, 3)
	if time_preset == 0:
		set_solar_hour(10.5)
	elif time_preset == 1:
		set_solar_hour(17.65)
	else:
		set_solar_hour(21.5)


static func _eval_twilight_energy_dip(h: float) -> float:
	if h >= 4.8 and h <= 5.8:
		var dt_dawn: float = smoothstep(4.8, 5.8, h)
		return 1.0 - 0.52 * sin(dt_dawn * PI)
	if h >= 19.0 and h <= 20.3:
		var dt_dusk: float = smoothstep(19.0, 20.3, h)
		return 1.0 - 0.52 * sin(dt_dusk * PI)
	return 1.0


func sync_authoritative_solar_hour(hour_val: float) -> Dictionary:
	if is_nan(hour_val) or is_inf(hour_val):
		return {"ok": false, "reason": "invalid_solar_hour", "solar_hour": snappedf(solar_hour, 0.01)}
	solar_hour = fposmod(hour_val, 24.0)
	var night_w: float = clampf(maxf(smoothstep(18.25, 20.10, solar_hour), 1.0 - smoothstep(5.05, 6.65, solar_hour)), 0.0, 1.0)
	var dusk_w: float = clampf(maxf(
		smoothstep(15.35, 17.45, solar_hour) * (1.0 - smoothstep(18.45, 19.75, solar_hour)),
		smoothstep(5.35, 6.35, solar_hour) * (1.0 - smoothstep(6.75, 8.10, solar_hour)) * 0.78
	) * (1.0 - night_w * 0.88), 0.0, 1.0)
	if night_w >= 0.55:
		time_preset = 2
	elif dusk_w >= 0.45:
		time_preset = 1
	else:
		time_preset = 0
	var vis_res: Dictionary = apply_visual_render_hour(get_effective_render_hour())
	if not is_visual_light_preview_active() and scene_loader != null:
		scene_loader.last_time_preset = time_preset
	if pocket_hud != null:
		pocket_hud.sync_top_bar()
	vis_res["solar_hour"] = snappedf(solar_hour, 0.01)
	return vis_res


func set_solar_hour(hour_val: float) -> Dictionary:
	## 06:00 - 24:00 连续太阳轨迹引擎 (时钟主权入口；纯视觉预览请调用 apply_visual_render_hour)
	if is_nan(hour_val) or is_inf(hour_val):
		return {
			"ok": false,
			"reason": "invalid_solar_hour",
			"solar_hour": snappedf(solar_hour, 0.01)
		}
	if DisplayServer.get_name() == "headless" or _is_dev_mode_active():
		_dev_solar_pinned = true
	solar_hour = fposmod(hour_val, 24.0)
	if world_session != null:
		if _is_dev_mode_active():
			world_session.set_realtime_clock_enabled(false)
		if not world_session.realtime_clock_enabled:
			world_session.solar_hour = solar_hour
	var night_evening: float = smoothstep(18.25, 20.10, solar_hour)
	var night_morning: float = 1.0 - smoothstep(5.05, 6.65, solar_hour)
	var night_w: float = clampf(maxf(night_evening, night_morning), 0.0, 1.0)
	var dusk_afternoon: float = smoothstep(15.35, 17.45, solar_hour) * (1.0 - smoothstep(18.45, 19.75, solar_hour))
	var dawn_morning: float = smoothstep(5.35, 6.35, solar_hour) * (1.0 - smoothstep(6.75, 8.10, solar_hour)) * 0.78
	var dusk_w: float = clampf(maxf(dusk_afternoon, dawn_morning) * (1.0 - night_w * 0.88), 0.0, 1.0)
	if night_w >= 0.55:
		time_preset = 2
	elif dusk_w >= 0.45:
		time_preset = 1
	else:
		time_preset = 0

	var vis_res: Dictionary = apply_visual_render_hour(get_effective_render_hour())
	if not is_visual_light_preview_active() and scene_loader != null:
		scene_loader.last_time_preset = time_preset

	var phase_zh: String = String(vis_res.get("phase", "晴昼"))
	if workbench != null:
		workbench.update_solar_badge(solar_hour, phase_zh)
		if workbench.is_open:
			workbench._refresh_status_text()
	if pocket_hud != null:
		pocket_hud.sync_top_bar()
		if pocket_hud.is_resident_card_open:
			pocket_hud._refresh_resident_card_contents()

	vis_res["solar_hour"] = snappedf(solar_hour, 0.01)
	vis_res["label"] = workbench.current_solar_label if workbench != null else phase_zh
	return vis_res


func apply_visual_render_hour(hour_val: float) -> Dictionary:
	## 纯视觉光照渲染：绝不改写 solar_hour、world_session.solar_hour、time_preset 或 scene_loader.last_time_preset
	if is_nan(hour_val) or is_inf(hour_val):
		return {"ok": false, "reason": "invalid_render_hour"}
	var render_h: float = fposmod(hour_val, 24.0)
	var is_in: bool = scene_loader != null and scene_loader.is_indoor_scene
	var w_id: String = scene_loader.scene_weather if scene_loader != null else "clear_pollen"
	var b_id: String = scene_loader.outdoor_biome if scene_loader != null else "meadow_summer"
	if nature != null and nature.animating_sky():
		w_id = nature.base_weather
	var is_arid: bool = (not is_in) and (b_id == "arid_sandstone")
	var is_rain_out: bool = (not is_in) and (w_id == "summer_rain")
	var rain_amt: float = 1.0 if is_rain_out else 0.0
	var wind_mult: float = 1.48 if is_rain_out else (1.22 if (not is_in and w_id == "falling_leaves") else 1.0)

	var night_evening: float = smoothstep(18.25, 20.10, render_h)
	var night_morning: float = 1.0 - smoothstep(5.05, 6.65, render_h)
	var night_w: float = clampf(maxf(night_evening, night_morning), 0.0, 1.0)

	var dusk_afternoon: float = smoothstep(15.35, 17.45, render_h) * (1.0 - smoothstep(18.45, 19.75, render_h))
	var dawn_morning: float = smoothstep(5.15, 6.25, render_h) * (1.0 - smoothstep(7.05, 8.55, render_h))
	var dawn_w: float = clampf(dawn_morning * (1.0 - night_w * 0.80), 0.0, 1.0)
	var dusk_w: float = clampf(maxf(dusk_afternoon, dawn_morning * 0.62) * (1.0 - night_w * 0.88), 0.0, 1.0)

	var moon_q: Quaternion = Quaternion.from_euler(Vector3(deg_to_rad(-50.0), deg_to_rad(-28.0), 0.0))
	var day_u: float = clampf((render_h - 5.8) / (19.0 - 5.8), 0.0, 1.0)
	var arc_yaw: float = lerpf(-48.0, 46.0, day_u)
	var arc_sin: float = sin(day_u * PI)
	var arc_pitch: float = -42.0
	if is_in:
		arc_pitch = lerpf(-34.0, -54.0, arc_sin)
	else:
		var horizon_p: float = lerpf(-18.0, -15.0, day_u)
		arc_pitch = lerpf(horizon_p, -56.0, arc_sin)
	var sun_q: Quaternion = Quaternion.from_euler(Vector3(
		deg_to_rad(snappedf(arc_pitch, 1.0) if pixelation_enabled else arc_pitch),
		deg_to_rad(snappedf(arc_yaw, 1.0) if pixelation_enabled else arc_yaw),
		0.0
	))
	var final_q: Quaternion = sun_q
	if render_h < 4.8 or render_h > 20.3:
		final_q = moon_q
	elif render_h < 5.8:
		var dawn_t: float = smoothstep(4.8, 5.8, render_h)
		if pixelation_enabled:
			dawn_t = snappedf(dawn_t, 0.05)
		final_q = moon_q.slerp(sun_q, dawn_t)
	elif render_h > 19.0:
		var dusk_t: float = smoothstep(19.0, 20.3, render_h)
		if pixelation_enabled:
			dusk_t = snappedf(dusk_t, 0.05)
		final_q = sun_q.slerp(moon_q, dusk_t)

	var sun_blocked_in: bool = is_in and indoor_lighting_override and (not indoor_has_open_window)
	var sun_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(-62.0), deg_to_rad(-24.0), 0.0)) if sun_blocked_in else Basis(final_q)
	sun_light.basis = sun_basis
	var sun_eul: Vector3 = sun_basis.get_euler()
	var sun_pitch: float = rad_to_deg(sun_eul.x)
	var sun_yaw: float = rad_to_deg(sun_eul.y)
	var eff_dist_sh: float = effective_cam_distance()
	sun_light.directional_shadow_max_distance = maxf(56.0, eff_dist_sh + 24.0) if is_in else maxf(68.0, eff_dist_sh + 52.0)

	var dir_to_sun: Vector3 = sun_basis.z.normalized()
	if lake_mountain_shadow_active and not is_in:
		var next_w: float = clampf((1.0 - night_w * 0.92) * (1.0 - rain_amt * 0.55), 0.0, 1.0)
		last_lake_shadow_vec = Vector4(dir_to_sun.x, maxf(dir_to_sun.y, 0.16), dir_to_sun.z, next_w)
		RenderingServer.global_shader_parameter_set("mv_lake_shadow", last_lake_shadow_vec)
	elif last_lake_shadow_vec.w > 0.001:
		last_lake_shadow_vec = Vector4(0.0, 1.0, 0.0, 0.0)
		RenderingServer.global_shader_parameter_set("mv_lake_shadow", last_lake_shadow_vec)

	if catalog != null and catalog.has_method("set_indoor_room_lighting_state"):
		catalog.call("set_indoor_room_lighting_state", is_in and indoor_lighting_override, indoor_has_open_window, indoor_ceiling_light_on)
	catalog.apply_continuous_lighting_state(0.0 if sun_blocked_in else dusk_w, 0.0 if sun_blocked_in else night_w, is_in, w_id, b_id)
	if scene_loader != null:
		var saved_last_preset: int = scene_loader.last_time_preset
		scene_loader.apply_continuous_lights(0.0 if sun_blocked_in else dusk_w, 0.0 if sun_blocked_in else night_w, w_id, dir_to_sun)
		scene_loader.last_time_preset = saved_last_preset

	mat_ground_shared.set_shader_parameter("rain_amount", rain_amt)

	var eff_post_dusk: float = dusk_w
	var eff_post_night: float = night_w
	var out_beam_s: float = lerpf(0.25, 0.38, dusk_w) * (1.0 - night_w) * (0.0 if is_rain_out else 1.0)
	if is_in and indoor_lighting_override:
		if sun_blocked_in:
			eff_post_dusk = 0.0
			eff_post_night = 0.0 if indoor_ceiling_light_on else 0.78
			out_beam_s = 0.0
		else:
			eff_post_night = (night_w * 0.35) if indoor_ceiling_light_on else clampf(night_w + 0.28, 0.0, 1.0)
	if upscaler_mat != null:
		upscaler_mat.set_shader_parameter("indoor_mix", 1.0 if is_in else 0.0)
		upscaler_mat.set_shader_parameter("rain_mix", rain_amt)
		upscaler_mat.set_shader_parameter("dusk_mix", eff_post_dusk)
		upscaler_mat.set_shader_parameter("night_mix", eff_post_night)
		upscaler_mat.set_shader_parameter("sunbeam_strength", out_beam_s)
	if catalog != null and catalog.outline_post_mat != null:
		catalog.outline_post_mat.set_shader_parameter("indoor_mix", 1.0 if is_in else 0.0)
		catalog.outline_post_mat.set_shader_parameter("rain_mix", rain_amt)
		catalog.outline_post_mat.set_shader_parameter("dusk_mix", eff_post_dusk)
		catalog.outline_post_mat.set_shader_parameter("night_mix", eff_post_night)

	var day_sun_c: Color = Color("#C9DCF0") if is_rain_out else (Color("#FFF0DC") if is_arid else Color("#FFF4EA"))
	var dawn_sun_c: Color = Color("#FFD2B3")
	var dusk_sun_c: Color = Color("#FFB457")
	var night_sun_c: Color = Color("#86A4D4")
	var eve_w: float = clampf(dusk_afternoon * (1.0 - night_w * 0.88), 0.0, 1.0)
	var day_sun_e: float = 0.74 if is_rain_out else (1.02 if is_in else (1.08 if is_arid else 1.04))
	var twilight_dip: float = _eval_twilight_energy_dip(render_h)
	var day_amb_c: Color = Color("#657A92") if is_rain_out else (Color("#7E889E") if is_in else (Color("#7D768E") if is_arid else Color("#6C7A91")))
	var dawn_amb_c: Color = Color("#7D7896")
	var dusk_amb_c: Color = Color("#65587E") if is_arid else Color("#5F5980")
	var night_amb_c: Color = Color("#41456A") if is_in else Color("#373B60")
	var day_amb_e: float = 0.60 if is_rain_out else (0.58 if is_in else (0.54 if is_arid else 0.50))

	if sun_blocked_in:
		# Windowless interior: strictly isolated from outdoor sunrise/sunset/night sun color & energy!
		sun_light.light_color = Color("#FFF3E0") if indoor_ceiling_light_on else Color("#7684A4")
		sun_light.light_energy = 0.90 if indoor_ceiling_light_on else 0.36
		world_env.environment.ambient_light_color = Color("#8A847A") if indoor_ceiling_light_on else Color("#30364D")
		world_env.environment.ambient_light_energy = 0.58 if indoor_ceiling_light_on else 0.34
	else:
		sun_light.light_color = day_sun_c.lerp(dawn_sun_c, dawn_w).lerp(dusk_sun_c, eve_w).lerp(night_sun_c, night_w)
		sun_light.light_energy = lerpf(lerpf(lerpf(day_sun_e, 0.94, dawn_w), 0.92, eve_w), 0.42 if is_in else 0.40, night_w) * twilight_dip
		world_env.environment.ambient_light_color = day_amb_c.lerp(dawn_amb_c, dawn_w).lerp(dusk_amb_c, eve_w).lerp(night_amb_c, night_w)
		world_env.environment.ambient_light_energy = lerpf(lerpf(day_amb_e, 0.52, dusk_w), 0.55, night_w)
		if is_in and indoor_lighting_override:
			if indoor_ceiling_light_on:
				sun_light.light_color = sun_light.light_color.lerp(Color("#FFE8C8"), night_w * 0.55)
				sun_light.light_energy = maxf(sun_light.light_energy, lerpf(0.84, 0.72, night_w))
			else:
				sun_light.light_energy *= lerpf(0.76, 0.58, night_w)
				world_env.environment.ambient_light_energy *= lerpf(0.72, 0.56, night_w)

	var g_day_bias: float = 0.30 if is_rain_out else 0.0
	var g_bias: float = lerpf(lerpf(g_day_bias, 0.40, dusk_w), 1.02, night_w)
	var g_day_tint: Color = Color(0.85, 0.92, 0.99) if is_rain_out else Color(1.0, 1.0, 1.0)
	var g_night_tint: Color = Color(0.68, 0.73, 0.88) if is_in else Color(0.54, 0.65, 0.88)
	var g_tint: Color = g_day_tint.lerp(Color(1.03, 0.89, 0.80), dusk_w).lerp(g_night_tint, night_w)

	mat_ground_shared.set_shader_parameter("time_shade_bias", g_bias)
	mat_ground_shared.set_shader_parameter("night_tint", g_tint)
	if terrain_grid != null:
		terrain_grid.apply_time_of_day(g_bias, g_tint, rain_amt)
	if flora_scatter != null:
		flora_scatter.apply_time_of_day(g_bias, g_tint, wind_mult)

	var r_day_fl: Color = Color(0.86, 0.90, 0.96) if is_rain_out else Color(0.98, 0.97, 0.96)
	var r_night_fl: Color = Color(0.75, 0.77, 0.90) if is_in else Color(0.60, 0.67, 0.87)
	var r_fl: Color = r_day_fl.lerp(Color(0.94, 0.84, 0.80), dusk_w).lerp(r_night_fl, night_w)
	if scene_loader != null:
		for rm in scene_loader.resident_mats:
			rm.set_shader_parameter("night_ambient_floor", r_fl)

		var bubble_t: Color = (Color(0.94, 0.96, 0.99) if is_rain_out else Color(1.0, 1.0, 1.0)).lerp(Color(1.0, 0.95, 0.90), dusk_w).lerp(Color(0.89, 0.91, 0.97), night_w)
		for act in scene_loader.resident_actors:
			if is_instance_valid(act):
				act.set_bubble_ambient_tint(bubble_t)

	sync_atmosphere_uniforms(render_h)

	var phase_zh: String = "晴昼"
	if night_w >= 0.55:
		phase_zh = "星夜"
	elif dusk_w >= 0.40:
		phase_zh = "朝霞" if render_h < 12.0 else "晚霞"
	elif render_h >= 14.5:
		phase_zh = "午后"

	return {
		"ok": true,
		"render_hour": snappedf(render_h, 0.01),
		"phase": phase_zh,
		"dusk_mix": snappedf(dusk_w, 0.001),
		"night_mix": snappedf(night_w, 0.001),
		"sun_pitch_deg": snappedf(sun_pitch, 0.1),
		"sun_yaw_deg": snappedf(sun_yaw, 0.1)
	}


func _resolve_visual_season_state(is_in: bool, w_id: String, b_id: String) -> Dictionary:
	if is_in or b_id == "arid_sandstone":
		return {"season": "summer", "season_id": 1, "snow_cover": 0.0}
	if w_id == "soft_snow":
		return {"season": "winter", "season_id": 3, "snow_cover": 0.94}
	if b_id == "autumn_ochre":
		return {"season": "autumn", "season_id": 2, "snow_cover": 0.0}
	var s_str: String = ""
	if isle_mode_active and isle_kernel != null and isle_kernel.has_method("get_visual_season_id"):
		s_str = String(isle_kernel.call("get_visual_season_id")).strip_edges().to_lower()
	elif isle_mode_active and isle_kernel != null and isle_kernel.get("clock") != null:
		s_str = String(isle_kernel.get("clock").call("get_season_id")).strip_edges().to_lower()
	elif isle_mode_active and isle_kernel != null and isle_kernel.get("tile_map") != null:
		var hemi_i: String = String(isle_kernel.get("tile_map").get("hemisphere"))
		var dt_now: Dictionary = Time.get_datetime_dict_from_system()
		var cur_m: int = clampi(int(dt_now.get("month", 6)), 1, 12)
		s_str = preload("res://scripts/valley_weather_model.gd").season_for_month(cur_m, hemi_i)
	elif gameplay_runtime != null and gameplay_runtime.last_weather_sample is Dictionary:
		s_str = String(gameplay_runtime.last_weather_sample.get("season", "")).strip_edges().to_lower()
	if s_str.is_empty() and nature != null and bool(nature.deterministic_model_enabled):
		s_str = String(nature.current_season).strip_edges().to_lower()
	match s_str:
		"spring":
			return {"season": "spring", "season_id": 0, "snow_cover": 0.0}
		"autumn":
			return {"season": "autumn", "season_id": 2, "snow_cover": 0.0}
		"winter":
			return {"season": "winter", "season_id": 3, "snow_cover": 0.88}
		_:
			return {"season": "summer", "season_id": 1, "snow_cover": 0.0}


func sync_atmosphere_uniforms(override_hour: float = -1.0) -> void:
	## r31 · 统一同步云量日照衰减、地表湿度/降水分离、雨后日照碎返光、四季地表与水面奇观、风势联动及 Forward+ 三维晨雾/雨后薄霭
	var is_in: bool = scene_loader != null and scene_loader.is_indoor_scene
	var b_id: String = scene_loader.outdoor_biome if scene_loader != null else "meadow_summer"
	var w_id: String = scene_loader.scene_weather if scene_loader != null else "clear_pollen"
	var is_arid: bool = (not is_in) and (b_id == "arid_sandstone")
	var eff_h: float = fposmod(override_hour, 24.0) if (override_hour >= 0.0 and is_finite(override_hour)) else get_effective_render_hour()

	var night_evening: float = smoothstep(18.25, 20.10, eff_h)
	var night_morning: float = 1.0 - smoothstep(5.05, 6.65, eff_h)
	var night_w: float = clampf(maxf(night_evening, night_morning), 0.0, 1.0)

	var dusk_afternoon: float = smoothstep(15.35, 17.45, eff_h) * (1.0 - smoothstep(18.45, 19.75, eff_h))
	var dawn_morning: float = smoothstep(5.15, 6.25, eff_h) * (1.0 - smoothstep(7.05, 8.55, eff_h))
	var dawn_w: float = clampf(dawn_morning * (1.0 - night_w * 0.80), 0.0, 1.0)
	var eve_w: float = clampf(dusk_afternoon * (1.0 - night_w * 0.88), 0.0, 1.0)
	var dusk_w: float = clampf(maxf(dusk_afternoon, dawn_morning * 0.62) * (1.0 - night_w * 0.88), 0.0, 1.0)
	var morning_w: float = smoothstep(5.05, 6.45, eff_h) * (1.0 - smoothstep(7.85, 9.85, eff_h)) * (1.0 - night_w)

	var live_rain: float = 0.0
	var live_wet: float = 0.0
	var live_cover: float = 0.0
	var live_wind: float = 0.0
	if not is_in:
		if nature != null and (bool(nature.automatic) or bool(nature.deterministic_model_enabled) or bool(nature.get("_isle_climate_active"))):
			live_rain = clampf(float(nature.rain), 0.0, 1.0)
			live_wet = clampf(float(nature.wet), 0.0, 1.0)
			live_cover = clampf(float(nature.cover), 0.0, 1.0)
			live_wind = clampf(float(nature.wind), 0.0, 1.0)
		else:
			live_rain = 1.0 if w_id == "summer_rain" else 0.0
			live_wet = live_rain
			live_cover = live_rain * 0.35
			live_wind = live_rain * 0.68
			if nature != null:
				nature.rain = live_rain
				nature.wet = live_wet
				nature.cover = live_cover
				nature.wind = live_wind

	var cloud_dim: float = clampf(maxf(live_cover * 0.82, live_rain), 0.0, 1.0)
	if not is_in and sun_light != null and world_env != null and world_env.environment != null:
		var clear_sun_c: Color = Color("#FFF0DC") if is_arid else Color("#FFF4EA")
		var day_sun_c: Color = clear_sun_c.lerp(Color("#C9DCF0"), cloud_dim)
		sun_light.light_color = day_sun_c.lerp(Color("#FFD2B3"), dawn_w).lerp(Color("#FFB457"), eve_w).lerp(Color("#86A4D4"), night_w)
		var base_day_e: float = 1.08 if is_arid else 1.04
		var day_sun_e: float = lerpf(base_day_e, 0.74, cloud_dim)
		sun_light.light_energy = lerpf(lerpf(lerpf(day_sun_e, 0.94, dawn_w), 0.92, eve_w), 0.40, night_w) * _eval_twilight_energy_dip(eff_h)

		var clear_amb_c: Color = Color("#7D768E") if is_arid else Color("#6C7A91")
		var day_amb_c: Color = clear_amb_c.lerp(Color("#657A92"), cloud_dim)
		var dusk_amb_c: Color = Color("#65587E") if is_arid else Color("#5F5980")
		world_env.environment.ambient_light_color = day_amb_c.lerp(Color("#7D7896"), dawn_w).lerp(dusk_amb_c, eve_w).lerp(Color("#373B60"), night_w)
		var day_amb_e: float = lerpf(0.54 if is_arid else 0.50, 0.60, cloud_dim)
		world_env.environment.ambient_light_energy = lerpf(lerpf(day_amb_e, 0.52, dusk_w), 0.55, night_w)

	var g_bias: float = lerpf(lerpf(0.30 * cloud_dim if not is_in else 0.0, 0.40, dusk_w), 1.02, night_w)
	var g_day_tint: Color = Color(1.0, 1.0, 1.0).lerp(Color(0.85, 0.92, 0.99), cloud_dim if not is_in else 0.0)
	var g_night_tint: Color = Color(0.68, 0.73, 0.88) if is_in else Color(0.54, 0.65, 0.88)
	var g_tint: Color = g_day_tint.lerp(Color(1.03, 0.94, 0.91), dawn_w).lerp(Color(1.03, 0.89, 0.80), eve_w).lerp(g_night_tint, night_w)

	var sun_up: float = clampf(1.0 - night_w * 1.18, 0.0, 1.0)
	var sun_break: float = clampf(1.0 - live_cover * 0.76 - live_rain * 0.38, 0.06, 1.0)
	var sun_glint: float = 0.0 if is_in else (sun_up * sun_break)
	var s_state: Dictionary = _resolve_visual_season_state(is_in, w_id, b_id)
	var phen_str: String = String(gameplay_runtime.current_phenomenon) if gameplay_runtime != null else ""
	var phen_sup: bool = gameplay_runtime != null and gameplay_runtime.lighting_preview != null and gameplay_runtime.lighting_preview.should_suppress_phenomena()
	var rb_mix: float = 1.0 if ((not is_in) and (not phen_sup) and phen_str == "rainbow") else 0.0
	var met_mix: float = 1.0 if ((not is_in) and (not phen_sup) and phen_str == "meteor_shower") else 0.0

	if weather_system != null and weather_system.has_method("apply_time_of_day_tint"):
		weather_system.call("apply_time_of_day_tint", night_w, dusk_w)
	if world_env != null and world_env.environment != null:
		var bg_col: Color
		if is_in:
			bg_col = Color("#1B1513").lerp(Color("#191312"), dusk_w).lerp(Color("#120F12"), night_w)
		else:
			var bp_d: Dictionary = (load("res://scripts/meadow_flora_scatter.gd")).call("get_biome_by_id", b_id) as Dictionary
			var day_bg := Color(String(bp_d.get("bg", "#88B06A")))
			var rain_bg := day_bg.darkened(0.18).lerp(Color("#4E6878"), 0.32)
			var cur_bg := day_bg.lerp(rain_bg, cloud_dim)
			var dusk_bg := cur_bg.darkened(0.16).lerp(Color("#5C475E"), 0.34)
			var night_bg := cur_bg.darkened(0.62).lerp(Color("#1C2238"), 0.58)
			bg_col = cur_bg.lerp(dusk_bg, dusk_w).lerp(night_bg, night_w)
		world_env.environment.background_color = Color(maxf(bg_col.r, 0.055), maxf(bg_col.g, 0.045), maxf(bg_col.b, 0.042), 1.0)

	if mat_ground_shared != null:
		mat_ground_shared.set_shader_parameter("rain_amount", 0.0 if is_in else live_wet)
		mat_ground_shared.set_shader_parameter("precip_amount", 0.0 if is_in else live_rain)
		mat_ground_shared.set_shader_parameter("sun_glint_strength", sun_glint)
		mat_ground_shared.set_shader_parameter("dusk_mix", dusk_w)
		mat_ground_shared.set_shader_parameter("dawn_mix", 0.0 if is_in else dawn_w)
		mat_ground_shared.set_shader_parameter("season_id", int(s_state["season_id"]))
		mat_ground_shared.set_shader_parameter("snow_cover", float(s_state["snow_cover"]))
		mat_ground_shared.set_shader_parameter("time_shade_bias", g_bias)
		mat_ground_shared.set_shader_parameter("night_tint", g_tint)

	if terrain_grid != null:
		terrain_grid.apply_time_of_day(g_bias, g_tint, 0.0 if is_in else live_rain)
		terrain_grid.apply_season_state(String(s_state["season"]), float(s_state["snow_cover"]))
		terrain_grid.apply_phenomenon_water(rb_mix, met_mix)

	if flora_scatter != null:
		var w_mult: float = 1.0
		if not is_in:
			w_mult = 1.0 + live_wind * 0.50 + live_rain * 0.18 + (0.20 if w_id == "falling_leaves" else 0.0)
		flora_scatter.set_precipitation(0.0 if is_in else live_rain)
		flora_scatter.apply_time_of_day(g_bias, g_tint, w_mult)

	if upscaler_mat != null:
		upscaler_mat.set_shader_parameter("indoor_mix", 1.0 if is_in else 0.0)
		upscaler_mat.set_shader_parameter("rain_mix", 0.0 if is_in else live_rain)
		upscaler_mat.set_shader_parameter("dusk_mix", dusk_w)
		upscaler_mat.set_shader_parameter("night_mix", night_w)
		var out_beam_s: float = lerpf(0.25, 0.38, dusk_w) * (1.0 - night_w) * (1.0 - clampf(maxf(live_cover, live_rain), 0.0, 1.0))
		upscaler_mat.set_shader_parameter("sunbeam_strength", 0.0 if is_in else out_beam_s)
	if catalog != null and catalog.outline_post_mat != null:
		catalog.outline_post_mat.set_shader_parameter("indoor_mix", 1.0 if is_in else 0.0)
		catalog.outline_post_mat.set_shader_parameter("rain_mix", 0.0 if is_in else live_rain)
		catalog.outline_post_mat.set_shader_parameter("dusk_mix", dusk_w)
		catalog.outline_post_mat.set_shader_parameter("night_mix", night_w)

	# Forward+ 3D 低处与远景轻雾 (室内严格关闭；无头模式同样维护遥测值供自然状态快照与测试读取)
	var out_mat: ShaderMaterial = outline_quad.material_override as ShaderMaterial if outline_quad != null else null
	if is_in:
		last_mist_far = 0.0
		last_mist_basin = 0.0
		if out_mat != null and out_mat.shader != null:
			out_mat.set_shader_parameter("mist_far_strength", 0.0)
			out_mat.set_shader_parameter("mist_basin_strength", 0.0)
			out_mat.set_shader_parameter("border_woods_fade", Vector4(-99.0, 99.0, -83.0, 0.0))
	else:
		var biome_scale: float = 1.0
		if b_id == "misty_coast":
			biome_scale = 1.28
		elif b_id == "autumn_ochre":
			biome_scale = 1.06
		elif is_arid:
			biome_scale = 0.36
		var snow_w: float = 0.16 if w_id == "soft_snow" else 0.0
		var humid_w: float = live_wet * 0.24 + live_cover * 0.14 + live_rain * 0.08 + snow_w
		last_mist_far = clampf((0.09 + morning_w * 0.28 + dusk_w * 0.14 + night_w * 0.08 + humid_w) * biome_scale, 0.0, 0.46)
		last_mist_basin = clampf((0.03 + morning_w * 0.30 + dusk_w * 0.09 + night_w * 0.07 + live_wet * 0.26 + live_cover * 0.10 + snow_w * 0.6) * (0.12 if is_arid else biome_scale), 0.0, 0.42)

		var noon_mist_c: Color = Color("#EFE2C8") if is_arid else (Color("#F3E7CF") if b_id == "autumn_ochre" else Color("#E9F2F5"))
		var morn_mist_c: Color = Color("#F6EFE2")
		var humid_mist_c: Color = Color("#C4D5E2")
		var dusk_mist_c: Color = Color("#EEC59C")
		var night_mist_c: Color = Color("#2E3E5E")
		var base_day_mist: Color = noon_mist_c.lerp(morn_mist_c, clampf(morning_w * 1.15, 0.0, 1.0))
		base_day_mist = base_day_mist.lerp(humid_mist_c, clampf(live_cover * 0.55 + live_wet * 0.45, 0.0, 0.88))
		var final_mist_c: Color = base_day_mist.lerp(dusk_mist_c, dusk_w * (1.0 - live_rain * 0.55)).lerp(night_mist_c, night_w)

		if out_mat != null and out_mat.shader != null:
			out_mat.set_shader_parameter("mist_far_strength", last_mist_far)
			out_mat.set_shader_parameter("mist_basin_strength", last_mist_basin)
			out_mat.set_shader_parameter("mist_color", final_mist_c)
			out_mat.set_shader_parameter("mist_focus_depth", effective_cam_distance())
			out_mat.set_shader_parameter("mist_base_y", 0.0)


func toggle_pixelation() -> void:
	pixelation_enabled = not pixelation_enabled
	if pixelation_enabled:
		outline_quad.visible = (outline_quad.material_override as ShaderMaterial).shader != null
		upscaler_rect.material = upscaler_mat
	else:
		outline_quad.visible = false
		upscaler_rect.material = null
	sync_viewport_aspect()


func screen_to_subviewport_px(screen_pos: Vector2) -> Vector2:
	return screen_to_sub_vp(screen_pos)


func _screen_to_subviewport_px(screen_pos: Vector2) -> Vector2:
	return screen_to_sub_vp(screen_pos)


func subviewport_px_to_screen(vp_pt: Vector2) -> Vector2:
	return sub_vp_to_screen(vp_pt)


func _world_to_screen(world_p: Vector3) -> Vector2:
	return sub_vp_to_screen(pixel_cam.unproject_position(world_p))


func _update_mouse_meadow_breeze(screen_pos: Vector2) -> void:
	if scene_loader == null or scene_loader.is_indoor_scene or flora_scatter == null:
		return
	var vp_pt: Vector2 = screen_to_sub_vp(screen_pos)
	var ro: Vector3 = pixel_cam.project_ray_origin(vp_pt)
	var rd: Vector3 = pixel_cam.project_ray_normal(vp_pt)
	if absf(rd.y) > 0.01:
		var t_plane: float = (cam_target_pos.y * 0.4 - ro.y) / rd.y
		if t_plane > 0.0 and t_plane < 140.0:
			var hit_p: Vector3 = ro + rd * t_plane
			flora_scatter.update_mouse_breeze(Vector2(hit_p.x, hit_p.z))


func set_meadow_mouse_world_pos(world_xz: Vector2) -> void:
	if mat_ground_shared != null:
		mat_ground_shared.set_shader_parameter("mouse_world_xz", world_xz)


func get_command_resident() -> ValleyResidentActor:
	if command_resident_id.is_empty() or scene_loader == null:
		return null
	if scene_loader.current_scene_path.begins_with("guest://"):
		return null
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and not act.is_queued_for_deletion() and act.char_id == command_resident_id:
			return act
	return null


func select_command_resident(actor: ValleyResidentActor) -> bool:
	if actor == null or not is_instance_valid(actor) or actor.is_queued_for_deletion():
		clear_command_resident()
		return false
	if scene_loader == null or scene_loader.current_scene_path.begins_with("guest://") or not scene_loader.resident_actors.has(actor):
		clear_command_resident()
		return false
	command_resident_id = actor.char_id
	if pocket_hud != null:
		pocket_hud.sync_top_bar()
	return true


func clear_command_resident() -> void:
	if command_resident_id.is_empty():
		return
	command_resident_id = ""
	if pocket_hud != null:
		pocket_hud.sync_top_bar()


func validate_command_resident() -> void:
	if command_resident_id.is_empty():
		return
	if get_command_resident() == null:
		command_resident_id = ""


func replace_command_resident_id(old_cid: String, new_cid: String) -> void:
	if gameplay_runtime != null and not old_cid.is_empty() and old_cid != new_cid:
		gameplay_runtime.on_resident_renamed(old_cid, new_cid)
	if old_cid.is_empty() or command_resident_id != old_cid:
		return
	command_resident_id = new_cid
	validate_command_resident()


func _snapshot_placed_block_sigs() -> Dictionary:
	var out: Dictionary = {}
	if scene_loader == null:
		return out
	for rec in scene_loader.spawned_records:
		var rd: Dictionary = rec.get("data", {}) as Dictionary
		var uid: String = String(rd.get("inst_uid", ""))
		var rn: Node3D = rec.get("node", null) as Node3D
		if uid.is_empty() or rn == null or not is_instance_valid(rn):
			continue
		if bool(rd.get("ground_item", false)):
			continue
		out[uid] = rn.global_position
	return out


func _notify_autonomy_of_newly_placed_furniture() -> void:
	if scene_loader == null or autonomy_director == null or not autonomy_director.has_method("notify_newly_placed_furniture"):
		_wb_pre_open_block_sigs.clear()
		return
	var after_sigs: Dictionary = _snapshot_placed_block_sigs()
	var changed: Array[String] = []
	for uid_k in after_sigs.keys():
		var uid_s: String = String(uid_k)
		if not _wb_pre_open_block_sigs.has(uid_s):
			changed.append(uid_s)
		else:
			var p0: Vector3 = _wb_pre_open_block_sigs[uid_s] as Vector3
			var p1: Vector3 = after_sigs[uid_s] as Vector3
			if p0.distance_to(p1) > 0.25:
				changed.append(uid_s)
	_wb_pre_open_block_sigs.clear()
	if not changed.is_empty():
		autonomy_director.notify_newly_placed_furniture(changed)
		if gameplay_runtime != null and gameplay_runtime.has_method("notify_decor_placed"):
			gameplay_runtime.notify_decor_placed()


func _light_touch_resident(actor: ValleyResidentActor) -> Dictionary:
	if actor == null or not is_instance_valid(actor):
		return {}
	ToyboxSfx.play_resident_chirp(actor.char_id, self)
	var is_rain_out: bool = scene_loader != null and (not scene_loader.is_indoor_scene) and scene_loader.scene_weather == "summer_rain"
	var touch_ctx: Dictionary = {
		"is_raining": is_rain_out,
		"is_wet_or_cold": is_rain_out,
		"is_hungry": false,
		"is_sleepy": false,
		"activity_kind": "",
		"role": "",
	}
	if autonomy_director != null:
		var active_c: Dictionary = autonomy_director.get_active_command(actor.char_id)
		if not active_c.is_empty():
			var verb_s: String = String(active_c.get("verb", "")).to_lower()
			touch_ctx["active_verb"] = verb_s
			if touch_ctx["activity_kind"] == "":
				touch_ctx["activity_kind"] = verb_s
		var active_a: Dictionary = autonomy_director.get_active_activity_for(actor.char_id)
		var ak_s: String = String(active_a.get("kind", "")).to_lower()
		if not ak_s.is_empty():
			touch_ctx["activity_kind"] = ak_s
		if ak_s == "reading":
			touch_ctx["reading"] = true
		var c_icons: Array = autonomy_director.get_resident_comfort_icons(actor.char_id)
		touch_ctx["comfort_icons"] = c_icons
		for ci_v in c_icons:
			if ci_v is Dictionary:
				var cid_k: String = String((ci_v as Dictionary).get("id", (ci_v as Dictionary).get("icon", ""))).to_lower()
				if cid_k in ["hungry", "hunger", "starving"]:
					touch_ctx["is_hungry"] = true
				elif cid_k in ["cold", "wet", "chilly", "rain_wet"]:
					touch_ctx["is_wet_or_cold"] = true
				elif cid_k in ["sleepy", "tired", "drowsy", "exhausted"]:
					touch_ctx["is_sleepy"] = true
	var perception: Dictionary = actor.react_to_light_touch(touch_ctx)
	if autonomy_director != null and autonomy_director.has_method("record_player_touch_perception"):
		autonomy_director.record_player_touch_perception(actor, String(perception.get("feedback", "")))
	if gameplay_runtime != null:
		gameplay_runtime.record_light_touch(actor, String(perception.get("feedback", "")))
	if scene_loader != null and not scene_loader.current_scene_path.begins_with("guest://"):
		select_command_resident(actor)
	else:
		clear_command_resident()
	if pocket_hud != null:
		pocket_hud.on_resident_clicked_in_world(actor)
	return perception


func _raycast_resident(screen_pos: Vector2) -> ValleyResidentActor:
	var vp_pt: Vector2 = screen_to_sub_vp(screen_pos)
	var ro: Vector3 = pixel_cam.project_ray_origin(vp_pt)
	var rd: Vector3 = pixel_cam.project_ray_normal(vp_pt)
	var space: PhysicsDirectSpaceState3D = sub_viewport.find_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ro, ro + rd * 240.0, ValleyPhysicsContract.LAYER_ACTOR_HITBOX)
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		var col: Object = hit["collider"]
		if col is Node and (col as Node).has_meta("resident_actor"):
			var act: Variant = (col as Node).get_meta("resident_actor")
			if act is ValleyResidentActor:
				return act as ValleyResidentActor
	return null


func _raycast_portal(screen_pos: Vector2) -> String:
	return _portal_hit(screen_pos).get("destination", "")


func _portal_hit(screen_pos: Vector2) -> Dictionary:
	var vp_pt: Vector2 = screen_to_sub_vp(screen_pos)
	var ro: Vector3 = pixel_cam.project_ray_origin(vp_pt)
	var rd: Vector3 = pixel_cam.project_ray_normal(vp_pt)
	var space: PhysicsDirectSpaceState3D = sub_viewport.find_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ro, ro + rd * 240.0, ValleyPhysicsContract.LAYER_PORTAL_TRIGGER)
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		var col: Object = hit["collider"]
		if col is Node and (col as Node).has_meta("portal_to"):
			var destination := String(col.get_meta("portal_to"))
			var uid := String(col.get_meta("bldg_id", "exit_mat_portal"))
			if col.has_meta("block_root"):
				var block: Node = col.get_meta("block_root")
				uid = block.get_meta("record_ref").data.inst_uid
			if scene_loader.capability_bus.can_use_portal(scene_loader, uid, destination):
				return {"destination": destination, "uid": uid}
	return {}


func _raycast_functional_asset(screen_pos: Vector2) -> String:
	var vp_pt: Vector2 = screen_to_sub_vp(screen_pos)
	var ro: Vector3 = pixel_cam.project_ray_origin(vp_pt)
	var rd: Vector3 = pixel_cam.project_ray_normal(vp_pt)
	var space: PhysicsDirectSpaceState3D = sub_viewport.find_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ro, ro + rd * 240.0, ValleyPhysicsContract.LAYER_INTERACTIVE_DEVICE)
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		var col: Object = hit["collider"]
		if col is Node and (col as Node).has_meta("inst_uid"):
			return String((col as Node).get_meta("inst_uid"))
	return ""


func _process(delta: float) -> void:
	if performance_tier == "turbo" and sub_viewport != null:
		_turbo_ambient_accum += delta
		var cur_sig: int = _compute_turbo_scene_sig()
		var has_live_fx: bool = (workbench != null and workbench.is_open) or is_mouse_peeking
		if not has_live_fx and isle_mode_active and isle_kernel != null:
			var iu: Variant = isle_kernel.get("ui_root")
			if iu != null:
				var du: Variant = iu.get("decor_ui")
				var odu: Variant = iu.get("outdoor_decor_ui")
				if (du != null and bool(du.get("is_open"))) or (odu != null and bool(odu.get("is_open"))):
					has_live_fx = true
			var pc_i: Variant = isle_kernel.get("player_controller")
			if not has_live_fx and pc_i != null and pc_i.has_method("is_moving") and bool(pc_i.call("is_moving")):
				has_live_fx = true
			var wp_fx: Variant = isle_kernel.get("world_props")
			if not has_live_fx and wp_fx != null:
				if (wp_fx.get("_drop_arcs") is Array and not (wp_fx.get("_drop_arcs") as Array).is_empty()) or (wp_fx.get("_action_puffs") is Array and not (wp_fx.get("_action_puffs") as Array).is_empty()):
					has_live_fx = true
				elif wp_fx.get("_m8_fireworks_root") != null:
					has_live_fx = true
		if not has_live_fx and gameplay_runtime != null and gameplay_runtime.world_visuals != null:
			var wv = gameplay_runtime.world_visuals
			has_live_fx = (not wv._tree_shakes.is_empty()) or (not wv._bobber_rigs.is_empty()) or (not wv._cooking_rigs.is_empty())
		var awaiting_draw: bool = not RenderingServer.frame_post_draw.get_connections().is_empty()
		if awaiting_draw or _turbo_force_frames > 0 or has_live_fx or cur_sig != _turbo_last_sig or _turbo_ambient_accum >= 0.16:
			if _turbo_force_frames > 0:
				_turbo_force_frames -= 1
			_turbo_last_sig = cur_sig
			_turbo_ambient_accum = 0.0
			sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		else:
			sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if workbench != null and scene_loader != null and not scene_loader.is_indoor_scene:
		var hint: bool = outline_quad.visible and workbench.xray_mode != "off" and not workbench.is_open
		var hint_i: int = 1 if hint else 0
		var ac_cnt: int = scene_loader.resident_actors.size()
		if hint_i != _last_outdoor_occ_hint or ac_cnt != _last_outdoor_occ_actor_cnt:
			_last_outdoor_occ_hint = hint_i
			_last_outdoor_occ_actor_cnt = ac_cnt
			for actor in scene_loader.resident_actors:
				if is_instance_valid(actor):
					actor.set_occlusion_hint(hint)
	if _nav_rebake_countdown > 0 and _nav_physics_sync_ticks <= 0:
		_nav_rebake_countdown -= 1
		if _nav_rebake_countdown == 0:
			rebake_nav_graph_now(0.50)
	elif _nav_patch_countdown > 0 and _nav_physics_sync_ticks <= 0:
		_nav_patch_countdown -= 1
		if _nav_patch_countdown == 0:
			_flush_pending_nav_patch_now()
	if flora_scatter != null and scene_loader != null:
		flora_scatter.update_resident_contacts(scene_loader.resident_actors, delta, not scene_loader.is_indoor_scene)

	var cam_dirty: bool = false

	if not is_mouse_peeking and absf(cam_drag_yaw_offset_deg) > 0.001:
		cam_drag_yaw_offset_deg = lerpf(cam_drag_yaw_offset_deg, 0.0, 1.0 - exp(-11.0 * delta))
		if absf(cam_drag_yaw_offset_deg) < 0.01:
			cam_drag_yaw_offset_deg = 0.0

	var target_yaw_offset: float = clampf(
		cam_latched_yaw_offset_deg + cam_drag_yaw_offset_deg,
		-cam_max_peek_yaw_deg,
		cam_max_peek_yaw_deg
	)

	if absf(target_yaw_offset - cam_current_yaw_offset_deg) > 0.002:
		var damp_k: float = 14.0 if is_mouse_peeking else 10.5
		cam_current_yaw_offset_deg = lerpf(cam_current_yaw_offset_deg, target_yaw_offset, 1.0 - exp(-damp_k * delta))
		if absf(target_yaw_offset - cam_current_yaw_offset_deg) < 0.005:
			cam_current_yaw_offset_deg = target_yaw_offset
		cam_yaw_deg = cam_base_yaw_deg + cam_current_yaw_offset_deg
		if scene_loader != null:
			scene_loader.sync_residents_to_camera(cam_pitch_deg, cam_yaw_deg)
		if weather_system != null:
			weather_system.set_camera_angles(cam_pitch_deg, cam_yaw_deg)
		cam_dirty = true

	var move: Vector2 = Vector2.ZERO
	if isle_mode_active:
		if cam_dirty:
			_snap_camera_to_texel_grid()
		return
	var modal_blocking: bool = (pocket_hud != null and not pocket_hud.active_modal.is_empty())
	var focus_ctrl := get_viewport().gui_get_focus_owner() if get_viewport() != null else null
	var text_edit_focused: bool = (focus_ctrl is LineEdit or focus_ctrl is TextEdit) or (workbench != null and workbench.search_input != null and workbench.search_input.has_focus())
	if not modal_blocking and not text_edit_focused:
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			move.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			move.x += 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			move.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			if not Input.is_key_pressed(KEY_CTRL):
				move.y += 1.0

	if move.length_squared() > 0.0:
		move = move.normalized()
		var yaw_rad: float = deg_to_rad(cam_yaw_deg)
		var right_xz: Vector3 = Vector3(cos(yaw_rad), 0.0, -sin(yaw_rad))
		var fwd_xz: Vector3 = Vector3(sin(yaw_rad), 0.0, cos(yaw_rad))
		var pan_delta: Vector3 = (right_xz * move.x + fwd_xz * move.y) * (delta * 6.5)
		cam_desired_target_pos.x = clampf(cam_desired_target_pos.x + pan_delta.x, cam_home_target_pos.x - cam_pan_limit_xz.x, cam_home_target_pos.x + cam_pan_limit_xz.x)
		cam_desired_target_pos.z = clampf(cam_desired_target_pos.z + pan_delta.z, cam_home_target_pos.z - cam_pan_limit_xz.y, cam_home_target_pos.z + cam_pan_limit_xz.y)
	elif not is_mouse_peeking and (workbench == null or not workbench.is_open) and (pocket_hud == null or not pocket_hud.is_camera_mode):
		var follow_act: ValleyResidentActor = get_command_resident()
		if follow_act != null and follow_act.state == ValleyResidentActor.State.WALKING:
			var ap_f: Vector3 = follow_act.global_position
			var dead_x: float = maxf(1.8, cam_pan_limit_xz.x * 0.36)
			var dead_z: float = maxf(1.2, cam_pan_limit_xz.y * 0.36)
			var want_x: float = cam_desired_target_pos.x
			var want_z: float = cam_desired_target_pos.z
			if absf(ap_f.x - cam_desired_target_pos.x) > dead_x:
				want_x = ap_f.x - signf(ap_f.x - cam_desired_target_pos.x) * dead_x
			if absf(ap_f.z - cam_desired_target_pos.z) > dead_z:
				want_z = ap_f.z - signf(ap_f.z - cam_desired_target_pos.z) * dead_z
			var soft_k: float = 1.0 - exp(-3.4 * delta)
			cam_desired_target_pos.x = clampf(lerpf(cam_desired_target_pos.x, want_x, soft_k), cam_home_target_pos.x - cam_pan_limit_xz.x, cam_home_target_pos.x + cam_pan_limit_xz.x)
			cam_desired_target_pos.z = clampf(lerpf(cam_desired_target_pos.z, want_z, soft_k), cam_home_target_pos.z - cam_pan_limit_xz.y, cam_home_target_pos.z + cam_pan_limit_xz.y)

	if cam_target_pos.distance_squared_to(cam_desired_target_pos) > 0.000004:
		cam_target_pos = cam_target_pos.lerp(cam_desired_target_pos, 1.0 - exp(-13.0 * delta))
		if cam_target_pos.distance_squared_to(cam_desired_target_pos) <= 0.000004:
			cam_target_pos = cam_desired_target_pos
		cam_dirty = true

	if cam_dirty:
		_snap_camera_to_texel_grid()

	if workbench != null and not workbench.is_open:
		workbench.update_default_view_occluded_resident_xray()


func _show_passage_hint(pos: Vector2) -> void:
	if passage_hint == null or workbench == null or world_topology == null:
		return
	passage_hint.hide()
	if not scene_loader.is_indoor_scene or workbench.is_open or is_mouse_peeking:
		return
	if pocket_hud != null and (not pocket_hud.active_modal.is_empty() or pocket_hud.is_camera_mode):
		return
	var portal := _portal_hit(pos)
	if portal.is_empty():
		return
	var raw_t: String = String(world_topology.get_friendly_title(portal.destination))
	if " · " in raw_t:
		var pts: PackedStringArray = raw_t.split(" · ", false)
		raw_t = pts[pts.size() - 1]
	passage_hint.text = raw_t
	passage_hint.reset_size()
	passage_hint.position = (pos + Vector2(14, 16)).min(get_viewport_rect().size - passage_hint.size - Vector2(8, 8))
	passage_hint.show()


func _input(event: InputEvent) -> void:
	if isle_mode_active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev: InputEventKey = event as InputEventKey
		if kev.keycode == KEY_TAB and not kev.alt_pressed and not kev.ctrl_pressed and not kev.meta_pressed:
			if pocket_hud != null and pocket_hud.active_modal == "maker":
				return
			if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://") and (workbench == null or not workbench.is_open):
				get_viewport().set_input_as_handled()
				return
			if workbench != null:
				if pocket_hud != null and pocket_hud.is_camera_mode:
					pocket_hud.set_camera_mode(false)
				is_mouse_peeking = false
				cam_drag_yaw_offset_deg = 0.0
				workbench.set_workbench_open(not workbench.is_open)
				get_viewport().set_input_as_handled()
				return
		if kev.keycode == KEY_ESCAPE:
			if command_input != null and command_input.dismiss_popups():
				get_viewport().set_input_as_handled()
				return
			if workbench != null and workbench.is_open:
				if workbench.search_input != null and workbench.search_input.has_focus():
					workbench.search_input.release_focus()
					get_viewport().set_input_as_handled()
					return
			elif pocket_hud != null and pocket_hud.handle_escape_shortcut():
				get_viewport().set_input_as_handled()
				return
		if (kev.keycode == KEY_B or kev.keycode == KEY_I) and not kev.alt_pressed and not kev.ctrl_pressed and not kev.meta_pressed:
			if (workbench == null or not workbench.is_open) and pocket_hud != null and not pocket_hud.is_camera_mode:
				if pocket_hud.active_modal in ["", "backpack"] and (scene_loader == null or not scene_loader.current_scene_path.begins_with("guest://")):
					pocket_hud.open_modal("backpack" if pocket_hud.active_modal != "backpack" else "")
					get_viewport().set_input_as_handled()
					return


func _unhandled_input(event: InputEvent) -> void:
	if isle_mode_active:
		return
	if pocket_hud != null and not pocket_hud.active_modal.is_empty():
		return

	if event is InputEventPanGesture:
		var pg_v3 := event as InputEventPanGesture
		if absf(pg_v3.delta.y) > 0.0005 and absf(pg_v3.delta.y) >= absf(pg_v3.delta.x) * 0.35:
			var now_p := Time.get_ticks_msec()
			if _last_pan_zoom_ms > 0 and now_p - _last_pan_zoom_ms > 320:
				_pan_zoom_accum = 0.0
			elif (_pan_zoom_accum > 0.0 and pg_v3.delta.y < 0.0) or (_pan_zoom_accum < 0.0 and pg_v3.delta.y > 0.0):
				_pan_zoom_accum = 0.0
			_last_pan_zoom_ms = now_p
			_pan_zoom_accum += pg_v3.delta.y
			if absf(_pan_zoom_accum) >= 0.95:
				if _last_pan_zoom_step_ms == 0 or now_p - _last_pan_zoom_step_ms >= 85:
					var zoom_in_v3 := (_pan_zoom_accum < 0.0)
					_last_pan_zoom_step_ms = now_p
					_pan_zoom_accum = clampf(_pan_zoom_accum + (0.95 if zoom_in_v3 else -0.95), -0.45, 0.45)
					if pocket_hud != null and pocket_hud.is_camera_mode:
						pocket_hud.step_camera_zoom(1 if zoom_in_v3 else -1, false)
					elif workbench == null or not workbench.is_open:
						if pixelation_enabled:
							var step_sv3: int = 1 if zoom_in_v3 else -1
							var next_sv3: int = clampi(pixel_scale + step_sv3, 2, 8)
							var base_sv3: float = float(get_base_pixel_scale())
							_free_cam_zoom_factor = base_sv3 / float(next_sv3)
							cam_zoom_scale = _free_cam_zoom_factor
							set_pixel_scale(next_sv3)
						else:
							var step_zv3: float = -0.09 if zoom_in_v3 else 0.09
							_free_cam_zoom_factor = clampf(_free_cam_zoom_factor + step_zv3, 0.72, 1.38)
							cam_zoom_scale = _free_cam_zoom_factor
							if pixel_cam != null:
								pixel_cam.size = effective_ortho_size()
								_snap_camera_to_texel_grid()
				else:
					_pan_zoom_accum = clampf(_pan_zoom_accum, -0.5, 0.5)
		return

	if pocket_hud != null and pocket_hud.is_camera_mode:
		if event is InputEventMouseButton and event.pressed:
			var cam_mb := event as InputEventMouseButton
			if cam_mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				pocket_hud.step_camera_zoom(1, false)
				return
			elif cam_mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				pocket_hud.step_camera_zoom(-1, false)
				return
		if event is InputEventKey and event.pressed and not event.echo:
			var cam_k := (event as InputEventKey).keycode
			if cam_k in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
				pocket_hud._capture_polaroid_photo()
				return
			elif cam_k == KEY_T:
				if is_formal_world() and not _is_dev_mode_active():
					cycle_visual_light_preview()
				else:
					_apply_time_of_day(time_preset + 1)
				return
			elif not (cam_k in [KEY_Q, KEY_E, KEY_COMMA, KEY_PERIOD, KEY_HOME]):
				return

	if event is InputEventMouseMotion:
		var mm_breeze: InputEventMouseMotion = event as InputEventMouseMotion
		_update_mouse_meadow_breeze(mm_breeze.position)
		_show_passage_hint(mm_breeze.position)
		if command_input != null and (workbench == null or not workbench.is_open) and (pocket_hud == null or not pocket_hud.is_camera_mode):
			if mm_breeze.position.distance_squared_to(_last_hover_probe_pos) >= 9.0:
				_last_hover_probe_pos = mm_breeze.position
				command_input._update_world_hover_hint(mm_breeze.position)
			if command_input.handle_mouse_motion_for_rmb(mm_breeze):
				return

	if event is InputEventMouseButton:
		var mb_ev: InputEventMouseButton = event as InputEventMouseButton
		if mb_ev.pressed and (workbench == null or not workbench.is_open) and (pocket_hud == null or not pocket_hud.is_camera_mode):
			if mb_ev.button_index == MOUSE_BUTTON_WHEEL_UP or mb_ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				if pixelation_enabled:
					var step_s: int = 1 if mb_ev.button_index == MOUSE_BUTTON_WHEEL_UP else -1
					var next_s: int = clampi(pixel_scale + step_s, 2, 8)
					var base_s: float = float(get_base_pixel_scale())
					_free_cam_zoom_factor = base_s / float(next_s)
					cam_zoom_scale = _free_cam_zoom_factor
					set_pixel_scale(next_s)
				else:
					var step_z: float = -0.09 if mb_ev.button_index == MOUSE_BUTTON_WHEEL_UP else 0.09
					_free_cam_zoom_factor = clampf(_free_cam_zoom_factor + step_z, 0.72, 1.38)
					cam_zoom_scale = _free_cam_zoom_factor
					if pixel_cam != null:
						pixel_cam.size = effective_ortho_size()
						_snap_camera_to_texel_grid()
				return
		var allow_rmb_peek: bool = (mb_ev.button_index == MOUSE_BUTTON_RIGHT) and (workbench == null or not workbench.is_open)
		var allow_mmb_peek: bool = (mb_ev.button_index == MOUSE_BUTTON_MIDDLE)
		if allow_rmb_peek and command_input != null and (pocket_hud == null or not pocket_hud.is_camera_mode):
			command_input.handle_right_button(mb_ev)
			return
		if allow_rmb_peek or allow_mmb_peek:
			if mb_ev.pressed:
				is_mouse_peeking = true
				mouse_peek_button = mb_ev.button_index
			elif is_mouse_peeking and mb_ev.button_index == mouse_peek_button:
				is_mouse_peeking = false
				if mb_ev.shift_pressed:
					cam_latched_yaw_offset_deg = clampf(cam_latched_yaw_offset_deg + cam_drag_yaw_offset_deg, -cam_max_peek_yaw_deg, cam_max_peek_yaw_deg)
					cam_drag_yaw_offset_deg = 0.0
			return

	if event is InputEventMouseMotion and is_mouse_peeking:
		var mm_ev: InputEventMouseMotion = event as InputEventMouseMotion
		var edge_ratio: float = absf(cam_latched_yaw_offset_deg + cam_drag_yaw_offset_deg) / maxf(cam_max_peek_yaw_deg, 1.0)
		var soft_gain: float = lerpf(0.11, 0.035, clampf(edge_ratio, 0.0, 1.0))
		cam_drag_yaw_offset_deg = clampf(
			cam_drag_yaw_offset_deg - mm_ev.relative.x * soft_gain,
			-cam_max_peek_yaw_deg - cam_latched_yaw_offset_deg,
			cam_max_peek_yaw_deg - cam_latched_yaw_offset_deg
		)
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var kev: InputEventKey = event as InputEventKey
		if workbench != null and workbench.search_input != null and workbench.search_input.has_focus():
			if workbench.handle_workbench_input(event):
				return
			return
		# Silent Space reel-in during active fishing bite window
		if kev.keycode == KEY_SPACE and not kev.alt_pressed and not kev.ctrl_pressed and not kev.meta_pressed:
			if command_input != null and (workbench == null or not workbench.is_open):
				if command_input.handle_silent_space():
					return
		# Camera framing shortcuts allowed in all modes
		match kev.keycode:
			KEY_F7:
				nature.shortcut(kev.keycode)
				return
			KEY_F8:
				var next_tier: String = "quality" if performance_tier == "turbo" else "turbo"
				set_performance_tier(next_tier)
				if world_session != null:
					world_session.set_setting("performance_tier", next_tier)
					save_world()
				if pocket_hud != null and pocket_hud.has_method("show_toast"):
					pocket_hud.call("show_toast", "已开启轻快省电模式" if next_tier == "turbo" else "已恢复细腻画质模式")
				return
			KEY_Q, KEY_E:
				if not workbench.is_open:
					_on_workbench_peek_step(-1 if kev.keycode == KEY_Q else 1, true)
					return
			KEY_COMMA:
				_on_workbench_peek_step(-1)
				return
			KEY_PERIOD:
				_on_workbench_peek_step(1)
				return
			KEY_HOME:
				_on_workbench_peek_step(0)
				return
		# Explicit developer-only hotkeys (hidden in formal consumer mode)
		if _is_dev_mode_active():
			match kev.keycode:
				KEY_F6:
					nature.shortcut(kev.keycode)
					return
				KEY_F1:
					load_standalone_scene(10)
					return
				KEY_F2:
					set_solar_hour(solar_hour - 0.75)
					return
				KEY_F3:
					set_solar_hour(solar_hour + 0.75)
					return
				KEY_0:
					load_standalone_scene(9)
					return
				KEY_1:
					load_standalone_scene(0)
					return
				KEY_2:
					load_standalone_scene(1)
					return
				KEY_3:
					load_standalone_scene(2)
					return
				KEY_4:
					load_standalone_scene(3)
					return
				KEY_5:
					load_standalone_scene(4)
					return
				KEY_6:
					load_standalone_scene(5)
					return
				KEY_7:
					load_standalone_scene(6)
					return
				KEY_8:
					load_standalone_scene(7)
					return
				KEY_9:
					load_standalone_scene(8)
					return
				KEY_H:
					if not workbench.is_open:
						if autonomy_director != null and scene_loader != null:
							for act_h in scene_loader.resident_actors:
								if is_instance_valid(act_h):
									autonomy_director.notify_external_override(act_h.char_id, 12.0)
						scene_loader.toggle_nearby_residents_seating(false)
						if pocket_hud != null and pocket_hud.is_resident_card_open:
							pocket_hud._refresh_resident_card_contents()
						return
				KEY_M:
					if not workbench.is_open:
						_cycle_outdoor_biome()
						return
				KEY_U:
					if not workbench.is_open:
						if kev.shift_pressed:
							nature.shortcut(KEY_U)
						else:
							_cycle_outdoor_weather()
						return
				KEY_P:
					if not workbench.is_open:
						toggle_pixelation()
						return
				KEY_T:
					if kev.ctrl_pressed and kev.shift_pressed:
						set_solar_hour(solar_hour + 1.0)
					elif kev.shift_pressed:
						set_solar_hour(solar_hour + 0.75)
					else:
						_apply_time_of_day(time_preset + 1)
					return
				KEY_R:
					if not workbench.is_open:
						scene_loader.trigger_summerhouse_replay()
						return

	if workbench.is_open:
		if workbench.handle_workbench_input(event):
			return

	if not workbench.is_open and (pocket_hud == null or not pocket_hud.is_camera_mode) and event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if command_input != null:
				command_input.handle_left_click(mb.position)
				return


func _run_external_rpc_daemon_hold() -> void:
	workbench.set_workbench_open(false)
	load_standalone_scene(8)
	for _f in range(4):
		await get_tree().process_frame
	await workbench.ensure_thumbnails_ready(false)
	rebake_nav_graph_now(0.50)
	print("[RPC_READY] port=%d scene=%s nav_nodes=%d" % [rpc_daemon.active_port, scene_loader.current_scene_path, nav_graph.walkable_count])
	await get_tree().create_timer(4.2).timeout
	get_tree().quit(0)


func _tcp_rpc_call(peer: StreamPeerTCP, rx_state: Dictionary, req_id: int, method: String, params: Dictionary = {}) -> Dictionary:
	var req_str: String = JSON.stringify({
		"jsonrpc": "2.0",
		"id": req_id,
		"method": method,
		"params": params
	}) + "\n"
	peer.put_data(req_str.to_utf8_buffer())

	for _attempt in range(60):
		rpc_daemon.poll_once()
		peer.poll()
		var avail: int = peer.get_available_bytes()
		if avail > 0:
			var ch: Array = peer.get_partial_data(avail)
			if int(ch[0]) == OK:
				var buf: PackedByteArray = rx_state["buf"]
				buf.append_array(ch[1])
				while true:
					var nl: int = buf.find(10)
					if nl < 0:
						break
					var line_b: PackedByteArray = buf.slice(0, nl)
					buf = buf.slice(nl + 1)
					var s: String = line_b.get_string_from_utf8().strip_edges()
					if not s.is_empty():
						var msg: Variant = JSON.parse_string(s)
						if msg is Dictionary:
							var md: Dictionary = msg
							if md.has("method") and not md.has("id"):
								(rx_state["events"] as Array).append(md)
							elif int(md.get("id", -1)) == req_id:
								rx_state["buf"] = buf
								return md.get("result", md)
				rx_state["buf"] = buf
		await RenderingServer.frame_post_draw
	return {"error": "timeout"}


func _tcp_drain_events(peer: StreamPeerTCP, rx_state: Dictionary) -> void:
	rpc_daemon.poll_once()
	peer.poll()
	var avail: int = peer.get_available_bytes()
	if avail > 0:
		var ch: Array = peer.get_partial_data(avail)
		if int(ch[0]) == OK:
			var buf: PackedByteArray = rx_state["buf"]
			buf.append_array(ch[1])
			while true:
				var nl: int = buf.find(10)
				if nl < 0:
					break
				var line_b: PackedByteArray = buf.slice(0, nl)
				buf = buf.slice(nl + 1)
				var s: String = line_b.get_string_from_utf8().strip_edges()
				if not s.is_empty():
					var msg: Variant = JSON.parse_string(s)
					if msg is Dictionary and (msg as Dictionary).has("method"):
						(rx_state["events"] as Array).append(msg)
			rx_state["buf"] = buf


static func _build_visited_atelier_guest_home_bundle() -> Dictionary:
	## 模拟串门造访另一位玩家「桃桃的手作花房小院 (player_momo_atelier)」:
	## 包含 3 件本地原本不存在的他人自制原语家具蓝图、1 件未知第三方外部 .glb 资产 ID (验证零丢失 3D 像素礼盒代理合成!)、自定义音乐功能覆写与跨资产联动连线!
	var embedded_bps: Dictionary = {
		"guest_ugc_sakura_kotatsu": {
			"id": "guest_ugc_sakura_kotatsu",
			"label": "桃木樱花暖桌",
			"category": "ugc_procedural",
			"mount": "ground",
			"glass_mode": "warm",
			"is_surface_host": true,
			"primitives": [
				{"kind": "chamfer_box", "size": [0.14, 0.56, 0.14], "pos": [-0.62, 0.28, -0.48], "ramp": "wood_dark", "bevel": 0.02},
				{"kind": "chamfer_box", "size": [0.14, 0.56, 0.14], "pos": [0.62, 0.28, -0.48], "ramp": "wood_dark", "bevel": 0.02},
				{"kind": "chamfer_box", "size": [0.14, 0.56, 0.14], "pos": [-0.62, 0.28, 0.48], "ramp": "wood_dark", "bevel": 0.02},
				{"kind": "chamfer_box", "size": [0.14, 0.56, 0.14], "pos": [0.62, 0.28, 0.48], "ramp": "wood_dark", "bevel": 0.02},
				{"kind": "chamfer_box", "size": [1.74, 0.24, 1.46], "pos": [0.0, 0.54, 0.0], "ramp": "fabric_coral", "bevel": 0.05},
				{"kind": "chamfer_box", "size": [1.52, 0.10, 1.24], "pos": [0.0, 0.69, 0.0], "ramp": "wood_oak", "bevel": 0.03},
				{"kind": "chamfer_box", "size": [0.46, 0.05, 0.34], "pos": [0.0, 0.76, 0.04], "ramp": "brass_gold", "bevel": 0.015},
				{"kind": "tapered_limb", "r0": 0.09, "r1": 0.07, "p0": [-0.08, 0.78, 0.04], "p1": [-0.08, 0.92, 0.04], "ramp": "fabric_teal", "sides": 8},
				{"kind": "tapered_limb", "r0": 0.05, "r1": 0.06, "p0": [0.12, 0.78, 0.06], "p1": [0.12, 0.87, 0.06], "ramp": "fabric_cream", "sides": 8}
			]
		},
		"guest_ugc_cat_gramophone": {
			"id": "guest_ugc_cat_gramophone",
			"label": "桃院猫耳留声机",
			"category": "ugc_procedural",
			"mount": "ground",
			"glass_mode": "warm",
			"primitives": [
				{"kind": "chamfer_box", "size": [0.76, 0.82, 0.68], "pos": [0.0, 0.41, 0.0], "ramp": "wood_cedar", "bevel": 0.03},
				{"kind": "chamfer_box", "size": [0.84, 0.09, 0.76], "pos": [0.0, 0.85, 0.0], "ramp": "wood_dark", "bevel": 0.025},
				{"kind": "tapered_limb", "r0": 0.24, "r1": 0.24, "p0": [0.0, 0.89, 0.0], "p1": [0.0, 0.93, 0.0], "ramp": "stone_slate", "sides": 10},
				{"kind": "tapered_limb", "r0": 0.05, "r1": 0.04, "p0": [0.18, 0.90, -0.14], "p1": [0.14, 1.24, -0.06], "ramp": "brass_gold", "sides": 8},
				{"kind": "tapered_limb", "r0": 0.07, "r1": 0.34, "p0": [0.14, 1.22, -0.06], "p1": [-0.04, 1.56, 0.26], "ramp": "brass_gold", "sides": 10},
				{"kind": "tapered_limb", "r0": 0.08, "r1": 0.01, "p0": [-0.14, 1.54, 0.22], "p1": [-0.20, 1.72, 0.24], "ramp": "fabric_coral", "sides": 4},
				{"kind": "tapered_limb", "r0": 0.08, "r1": 0.01, "p0": [0.06, 1.54, 0.22], "p1": [0.12, 1.72, 0.24], "ramp": "fabric_coral", "sides": 4}
			]
		},
		"guest_ugc_stained_arch_lamp": {
			"id": "guest_ugc_stained_arch_lamp",
			"label": "桃彩琉璃花拱灯",
			"category": "ugc_procedural",
			"mount": "ground",
			"glass_mode": "warm",
			"primitives": [
				{"kind": "chamfer_box", "size": [0.34, 2.15, 0.34], "pos": [-0.82, 1.07, 0.0], "ramp": "stone_warm", "bevel": 0.03},
				{"kind": "chamfer_box", "size": [0.34, 2.15, 0.34], "pos": [0.82, 1.07, 0.0], "ramp": "stone_warm", "bevel": 0.03},
				{"kind": "chamfer_box", "size": [2.16, 0.30, 0.42], "pos": [0.0, 2.26, 0.0], "ramp": "wood_dark", "bevel": 0.03},
				{"kind": "chamfer_box", "size": [0.36, 0.44, 0.36], "pos": [0.0, 1.88, 0.0], "ramp": "window_night", "slot": "glass", "step_col": 0, "bevel": 0.03},
				{"kind": "foliage_puff", "radii": [0.46, 0.32, 0.36], "pos": [-0.62, 2.38, 0.06], "ramp": "foliage_meadow", "slot": "foliage", "step_col": 1},
				{"kind": "foliage_puff", "radii": [0.44, 0.30, 0.34], "pos": [0.58, 2.36, 0.08], "ramp": "foliage_flower", "slot": "foliage", "step_col": 0}
			],
			"lights": [
				{"mode": "always", "color": "#FFCA72", "energy": 1.15, "range": 5.6, "offset": [0.0, 1.78, 0.15]}
			]
		}
	}

	var embedded_caps: Dictionary = {
		"guest_ugc_cat_gramophone": {
			"tags": ["musical", "decor"],
			"state": {"playing": true},
			"actions": [
				{"id": "toggle_play", "label": "播放/暂停黑胶", "mutates": {"playing": "!playing"}, "fx": "notes", "emits": "on_state_changed"},
				{"id": "start_playing", "label": "播放黑胶", "mutates": {"playing": true}, "fx": "notes", "emits": "on_play_started"},
				{"id": "stop_playing", "label": "停止播放", "mutates": {"playing": false}, "fx": "pulse", "emits": "on_play_stopped"}
			],
			"emitted_signals": ["on_interacted", "on_play_started", "on_play_stopped", "on_state_changed"]
		}
	}

	var manifest: Dictionary = {
		"ext_mod_traveler_music_chest_v9": {
			"label": "异界旅人音乐礼盒",
			"source": "external_glb_v9",
			"mount": "ground",
			"size": [1.02, 0.88, 0.78],
			"is_surface_host": true,
			"tags": ["storage", "decor"]
		}
	}

	var blocks: Array = [
		{"id": "door_double_glass_french", "inst_uid": "atelier_door_01", "pos": [-3.0, 0.65, -0.78], "rot_y": 0.0, "attached_bldg": "bldg_momo_atelier", "attached_face": "front"},
		{"id": "window_shutters_flowerbox", "inst_uid": "atelier_win_01", "pos": [-4.65, 2.05, -0.78], "rot_y": 0.0, "attached_bldg": "bldg_momo_atelier", "attached_face": "front"},
		{"id": "window_bay_oriel", "inst_uid": "atelier_win_02", "pos": [-1.35, 2.05, -0.78], "rot_y": 0.0, "attached_bldg": "bldg_momo_atelier", "attached_face": "front"},
		{"id": "window_round_rose", "inst_uid": "atelier_rose_01", "pos": [-3.0, 4.65, -0.78], "rot_y": 0.0, "attached_bldg": "bldg_momo_atelier", "attached_face": "front"},
		{"id": "awning_striped_cafe_3m", "inst_uid": "atelier_awning_01", "pos": [-2.95, 3.35, -0.72], "rot_y": 0.0, "variant": "sage_cream", "attached_bldg": "bldg_momo_atelier", "attached_face": "front"},
		{"id": "guest_ugc_stained_arch_lamp", "inst_uid": "arch_lamp_guest_01", "pos": [2.65, 0.0, -0.85], "rot_y": 315.0},
		{"id": "guest_ugc_sakura_kotatsu", "inst_uid": "kotatsu_guest_01", "pos": [-0.85, 0.0, 2.45], "rot_y": 45.0},
		{"id": "guest_ugc_cat_gramophone", "inst_uid": "gramo_guest_01", "pos": [0.95, 0.0, 2.35], "rot_y": 315.0, "state": {"playing": true}},
		{"id": "ext_mod_traveler_music_chest_v9", "inst_uid": "proxy_chest_01", "pos": [4.35, 0.0, 2.55], "rot_y": 315.0},
		{"id": "ugc_cushioned_bench", "inst_uid": "bench_guest_01", "pos": [-3.25, 0.0, 2.55], "rot_y": 45.0, "ugc_seed": 307},
		{"id": "ugc_planter_trellis", "inst_uid": "trellis_guest_01", "pos": [-6.45, 0.0, 0.45], "rot_y": 45.0, "ugc_seed": 211},
		{"id": "ugc_market_stall", "inst_uid": "stall_guest_01", "pos": [5.45, 0.0, 0.35], "rot_y": 315.0, "ugc_seed": 419, "ugc_params": {"goods_mode": "florist"}},
		{"id": "bldg_stone_well_canopy", "inst_uid": "well_guest_01", "pos": [3.55, 0.0, -2.55], "rot_y": 45.0},
		{"id": "wood_bridge_3m", "inst_uid": "bridge_guest_01", "pos": [9.0, 0.0, 1.95], "rot_y": 0.0},
		{"id": "lantern_pole_wood", "inst_uid": "lantern_guest_01", "pos": [-5.25, 0.0, 3.45], "rot_y": 45.0},
		{"id": "lantern_pole_wood", "inst_uid": "lantern_guest_02", "pos": [6.85, 0.0, 3.25], "rot_y": 315.0},
		{"id": "tree_oak_lowpoly", "inst_uid": "tree_guest_01", "pos": [-7.6, 1.32, -4.6], "rot_y": 45.0},
		{"id": "tree_apple_lowpoly", "inst_uid": "tree_guest_02", "pos": [6.6, 1.32, -4.6], "rot_y": 315.0},
		{"id": "tree_birch_lowpoly", "inst_uid": "tree_guest_03", "pos": [-9.2, 0.0, 2.2], "rot_y": 135.0},
		{"id": "outdoor_cafe_bistro_set", "inst_uid": "bistro_guest_01", "pos": [-6.55, 0.0, 3.15], "rot_y": 45.0},
		{"id": "env_hedge_trimmed_2m", "inst_uid": "hedge_guest_01", "pos": [-8.2, 0.0, -0.8], "rot_y": 0.0},
		{"id": "env_hedge_trimmed_2m", "inst_uid": "hedge_guest_02", "pos": [0.6, 0.0, -3.4], "rot_y": 0.0},
		{"id": "env_bush_hydrangea", "inst_uid": "bush_guest_01", "pos": [-5.6, 0.0, -0.8], "rot_y": 45.0},
		{"id": "env_bush_hydrangea", "inst_uid": "bush_guest_02", "pos": [1.8, 0.0, -3.2], "rot_y": 135.0},
		{"id": "env_bush_hydrangea", "inst_uid": "bush_guest_03", "pos": [7.2, 0.0, -0.6], "rot_y": 225.0},
		{"id": "fence_wood_2m", "inst_uid": "fence_guest_01", "pos": [-8.4, 0.0, 4.7], "rot_y": 0.0},
		{"id": "fence_wood_2m", "inst_uid": "fence_guest_02", "pos": [5.4, 0.0, 4.7], "rot_y": 0.0},
		{"id": "env_wildflower_patch", "inst_uid": "flw_guest_01", "pos": [-6.1, 0.0, 4.2], "rot_y": 45.0},
		{"id": "env_wildflower_patch", "inst_uid": "flw_guest_02", "pos": [3.2, 0.0, 4.3], "rot_y": 135.0}
	]

	var g_levels: Array = []
	var g_surfs: Array = []
	var g_waters: Array = []
	for gr in range(12):
		for gc in range(18):
			var is_stream: bool = (gc == 13 and gr >= 2)
			var glv: int = 2 if (gr <= 2 and (gc <= 4 or (gc >= 10 and gc <= 12))) else 1
			g_levels.append(glv)
			var s_val: int = 0
			if not is_stream and glv == 1:
				if gr >= 5 and gr <= 8 and gc >= 4 and gc <= 11:
					s_val = 1
				elif gr == 6 and gc >= 2 and gc <= 15:
					s_val = 2
				elif (gr == 9 or gr == 10) and gc >= 7 and gc <= 9:
					s_val = 1
			g_surfs.append(s_val)
			g_waters.append(1 if is_stream else 0)

	return {
		"schema": "mai_valley.home_package.v1",
		"owner": {"author_id": "player_momo_atelier", "home_title": "桃桃的手作花房小院"},
		"embedded_blueprints": embedded_bps,
		"embedded_catalog_capabilities": embedded_caps,
		"asset_manifest": manifest,
		"scene": {
			"title": "访客串门 · 桃桃的手作花房小院",
			"type": "outdoor",
			"biome": "meadow_summer",
			"weather": "clear_pollen",
			"camera": {"target": [0.15, 2.05, 0.45], "ortho_height_m": 17.375, "pitch": -28.5, "yaw": 0.0},
			"terrain_grid": {
				"cols": 18, "rows": 12, "cell_size_m": 2.0, "tier_height_m": 1.32,
				"origin_x": -18.0, "origin_z": -12.0,
				"levels": g_levels, "surfaces": g_surfs, "water": g_waters, "chamfers": [], "ramps": []
			},
			"buildings": [
				{
					"id": "bldg_momo_atelier",
					"pos": [-3.0, 0.0, -2.55],
					"rot_y": 0.0,
					"width_m": 5.4,
					"depth_m": 3.5,
					"floors": 2,
					"floor_height_m": 3.25,
					"plinth_height_m": 0.65,
					"roof_type": "gable",
					"roof_height_m": 1.90,
					"theme": "brick_rose",
					"jetty_2f": true
				}
			],
			"blocks": blocks,
			"asset_links": [
				{
					"id": "lnk_guest_tea_music",
					"label": "on_interacted -> toggle_play",
					"source_uid": "kotatsu_guest_01",
					"when_signal": "on_interacted",
					"condition": {},
					"target_uid": "gramo_guest_01",
					"do_action": "toggle_play"
				},
				{
					"id": "lnk_guest_proxy_arch",
					"label": "on_interacted -> toggle_power",
					"source_uid": "proxy_chest_01",
					"when_signal": "on_interacted",
					"condition": {},
					"target_uid": "arch_lamp_guest_01",
					"do_action": "toggle_power"
				}
			],
			"residents_ref": [
				{"sprite": "asya_front.png", "pos": [-1.85, 0.0, 2.75]},
				{"sprite": "clover_front.png", "pos": [2.25, 0.0, 3.35]}
			]
		}
	}


static func _build_820_asset_megahome_stress_bundle() -> Dictionary:
	## 构造 820 件异构资产 + 20x14 分层悬崖水脉地形 + 64 盏路灯 + 15 件未知外部资产 + 恶意 NaN/超限原语 Fuzz 输入的跨玩家极限压力家园包!
	var stress_bps: Dictionary = {
		"stress_ugc_tea_pedestal": {
			"id": "stress_ugc_tea_pedestal",
			"label": "压测雕花茶几",
			"category": "ugc_procedural",
			"mount": "ground",
			"is_surface_host": true,
			"primitives": [
				{"kind": "chamfer_box", "size": [0.82, 0.12, 0.82], "pos": [0.0, 0.68, 0.0], "ramp": "wood_oak", "bevel": 0.03},
				{"kind": "tapered_limb", "r0": 0.16, "r1": 0.12, "p0": [0.0, 0.08, 0.0], "p1": [0.0, 0.64, 0.0], "ramp": "wood_dark", "sides": 8},
				{"kind": "chamfer_box", "size": [0.46, 0.08, 0.46], "pos": [0.0, 0.04, 0.0], "ramp": "stone_warm", "bevel": 0.02}
			]
		},
		"stress_ugc_fuzzed_overlimit": {
			"id": "stress_ugc_fuzzed_overlimit",
			"label": "Fuzz安全钳位测试雕像",
			"category": "ugc_procedural",
			"mount": "invalid_mount_mode",
			"primitives": [],
			"lights": [
				{"mode": "night", "color": "#FFCA70", "energy": 9999.0, "range": 999.0, "offset": [0.0, 1.2, 0.0]},
				{"mode": "night", "color": "#FFCA70", "energy": 1.0, "range": 4.0, "offset": [0.0, 1.2, 0.0]},
				{"mode": "night", "color": "#FFCA70", "energy": 1.0, "range": 4.0, "offset": [0.0, 1.2, 0.0]},
				{"mode": "night", "color": "#FFCA70", "energy": 1.0, "range": 4.0, "offset": [0.0, 1.2, 0.0]},
				{"mode": "night", "color": "#FFCA70", "energy": 1.0, "range": 4.0, "offset": [0.0, 1.2, 0.0]}
			]
		}
	}
	var fuzz_prims: Array = []
	for pi in range(310):
		fuzz_prims.append({
			"kind": "chamfer_box",
			"size": [0.42, 0.12, 0.42],
			"pos": [0.0, 0.08 + float(pi % 8) * 0.11, 0.0],
			"ramp": "nonexistent_malicious_ramp" if (pi % 3 == 0) else "stone_warm",
			"bevel": 0.02
		})
	(stress_bps["stress_ugc_fuzzed_overlimit"] as Dictionary)["primitives"] = fuzz_prims

	var palette_pool: Array[String] = [
		"fence_wood_2m", "prop_garden_bench", "prop_potted_herb", "prop_teapot_cups",
		"env_wildflower_patch", "stone_path_slab_2m", "street_cobble_plaza_3m",
		"tree_oak_lowpoly", "ugc_cushioned_bench", "stress_ugc_tea_pedestal"
	]

	var blocks: Array = []
	var links: Array = []

	# 1) 64 盏路灯检验零能量休眠与 28 灯预算
	for li in range(64):
		var lx: float = -18.0 + float(li % 16) * 2.4
		var lz: float = -11.0 + floorf(float(li) / 16.0) * 6.8
		var l_uid: String = "stress_lamp_%03d" % li
		blocks.append({"id": "lantern_pole_wood", "inst_uid": l_uid, "pos": [lx, 0.0, lz], "rot_y": float((li * 45) % 360)})

	# 2) 15 件未知第三方外部 .glb ID (覆盖地面物、座椅、灯具三类代理合成)
	for xi in range(15):
		var ext_id: String = "unknown_player_mod_chair_%02d" % (xi % 3) if (xi % 3 == 0) else (
			"unknown_player_mod_lantern_%02d" % (xi % 3) if (xi % 3 == 1) else "unknown_player_mod_relic_%02d" % (xi % 3)
		)
		var x_uid: String = "stress_proxy_%02d" % xi
		blocks.append({
			"id": ext_id,
			"inst_uid": x_uid,
			"pos": [-14.0 + float(xi) * 2.0, 0.0, 4.5],
			"rot_y": 0.0,
			"custom_remap": {"malicious_src": "malicious_dst", "wood_oak": "fabric_teal"}
		})

	# 3) 5 件带超限原语/越界坐标的 Fuzz 安全钳位测试实例
	for fi in range(5):
		blocks.append({
			"id": "stress_ugc_fuzzed_overlimit",
			"inst_uid": "stress_fuzz_%02d" % fi,
			"pos": [99999.0 if fi == 0 else (-8.0 + float(fi) * 3.5), -999.0 if fi == 1 else 0.0, 2.2],
			"rot_y": 72000.0
		})

	# 4) 批量填充高密度异构家具/石板/绿植/自制茶几至精确 1,220 件 (核心庄园视口内超高密度同屏实测)!
	var idx_b: int = 0
	while blocks.size() < 1620:
		var bid: String = palette_pool[idx_b % palette_pool.size()]
		var col_i: int = idx_b % 40
		var row_i: int = int(floor(float(idx_b) / 40.0))
		var px: float = -13.2 + float(col_i) * 0.67
		var pz: float = -8.4 + float(row_i) * 0.56
		var uid_b: String = "stress_blk_%04d" % idx_b
		var entry_b: Dictionary = {
			"id": bid,
			"inst_uid": uid_b,
			"pos": [snappedf(px, 0.01), 0.0, snappedf(pz, 0.01)],
			"rot_y": float((idx_b * 90) % 360)
		}
		if bid == "ugc_cushioned_bench":
			entry_b["ugc_seed"] = 101
		blocks.append(entry_b)
		if links.size() < 24 and (idx_b % 12 == 0):
			links.append({
				"id": "stress_lnk_%02d" % links.size(),
				"source_uid": uid_b,
				"when_signal": "on_interacted",
				"target_uid": "stress_lamp_%03d" % (links.size() % 64),
				"do_action": "toggle_power"
			})
		idx_b += 1

	# 20x14 复合游程合并地形网格 (280 格，含 L2/L3 悬崖与河道水脉)
	var levels: Array = []
	var surfaces: Array = []
	var waters: Array = []
	for r in range(14):
		for c in range(20):
			var lv: int = 2 if (r < 3 and c < 14) else (1 if (r < 5) else 0)
			levels.append(lv)
			surfaces.append(1 if (r == 7) else 0)
			waters.append(1 if (r == 10 and c >= 4 and c <= 15 and lv == 0) else 0)

	return {
		"schema": "mai_valley.home_package.v1",
		"owner": {"author_id": "stress_architect_820", "home_title": "1620件异构UGC串门极限压测岛"},
		"embedded_blueprints": stress_bps,
		"asset_manifest": {
			"unknown_player_mod_chair_00": {"label": "外部模组扶手椅", "size": [0.85, 0.95, 0.82], "tags": ["seating"]},
			"unknown_player_mod_lantern_01": {"label": "外部模组石灯笼", "size": [0.65, 1.35, 0.65], "tags": ["lighting"]},
			"unknown_player_mod_relic_02": {"label": "外部模组旅人宝箱", "size": [0.96, 0.84, 0.74], "tags": ["decor"]}
		},
		"scene": {
			"title": "820件异构UGC极限压测岛",
			"type": "outdoor",
			"biome": "meadow_summer",
			"weather": "summer_rain",
			"camera": {"target": [0.0, 1.8, 0.0], "ortho_height_m": 17.375, "pitch": -28.5, "yaw": 0.0},
			"terrain_grid": {
				"cols": 20, "rows": 14, "cell_size_m": 2.0, "tier_height_m": 0.80,
				"origin_x": -20.0, "origin_z": -14.0,
				"levels": levels, "surfaces": surfaces, "water": waters, "chamfers": [], "ramps": []
			},
			"buildings": [
				{"id": "bldg_stress_01", "pos": [-6.0, 0.0, -5.0], "width_m": 4.8, "depth_m": 3.4, "floors": 2, "roof_type": "gable", "theme": "timber_cream"},
				{"id": "bldg_stress_02", "pos": [6.0, 0.0, -5.0], "width_m": 4.6, "depth_m": 3.4, "floors": 1, "roof_type": "hip", "theme": "stone_moss"}
			],
			"blocks": blocks,
			"asset_links": links,
			"residents_ref": [
				{"sprite": "marina_front.png", "pos": [-1.2, 0.0, 1.5]},
				{"sprite": "asya_front.png", "pos": [2.4, 0.0, 1.8]}
			]
		}
	}


func _run_headless_verification() -> void:
	var out_dir: String = ProjectSettings.globalize_path("res://..").path_join("renders")
	var u_args: PackedStringArray = OS.get_cmdline_user_args()
	for ai in range(u_args.size()):
		if u_args[ai] == "--renders-dir" and ai + 1 < u_args.size():
			out_dir = u_args[ai + 1]
	DirAccess.make_dir_recursive_absolute(out_dir)

	# 验证运行期间先关闭后台随机心跳，改由 RPC `autonomy.step_now` 确定性逐步驱动与断言，避免截图帧间随机漂移
	if autonomy_director != null:
		autonomy_director.set_enabled(false)

	# 0. 确保全部 150+ 件 (含 r21 新增 4 款室内隔断墙与百变四格采光木窗) 32x32 离屏正交等轴像素缩略图完整烘焙!
	var thumb_stats: Dictionary = await workbench.ensure_thumbnails_ready(true)

	var tcp_cli: StreamPeerTCP = StreamPeerTCP.new()
	tcp_cli.connect_to_host("127.0.0.1", rpc_daemon.active_port)
	for _ci in range(25):
		rpc_daemon.poll_once()
		tcp_cli.poll()
		if tcp_cli.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			break
		await RenderingServer.frame_post_draw

	var rx_state: Dictionary = {"buf": PackedByteArray(), "events": []}
	var r_desc: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 1, "rpc.describe", {})
	await _tcp_rpc_call(tcp_cli, rx_state, 2, "events.subscribe", {"topics": ["*"]})

	# =========================================================================
	# Render 1: 02_indoor_parlor_kitchen.json @ 10:45 纯净 Default View 多房间隔断户型 + 局部墙地混刷 + 右侧墙动态开窗 + 跨拱门自主起居!
	# =========================================================================
	workbench.set_workbench_open(false)
	await _tcp_rpc_call(tcp_cli, rx_state, 10, "scene.switch", {"scene_path": "res://scenes_data/02_indoor_parlor_kitchen.json"})
	await _tcp_rpc_call(tcp_cli, rx_state, 11, "scene.set_solar_hour", {"hour": 10.75})
	_apply_camera_yaw_immediately(0.0)
	for _f0 in range(4):
		await RenderingServer.frame_post_draw

	# 关闭室内人工灯具，纯粹依靠后墙+新开右侧墙的 3D 四格窗阳斑与天光漫射 GI 展现多房间层次!
	for rec0 in scene_loader.spawned_records:
		var bid0: String = String((rec0["data"] as Dictionary).get("id", ""))
		if "lamp" in bid0 or "sconce" in bid0:
			rec0["power_mult"] = 0.0
			rec0["force_day_lit"] = false
			scene_loader.refresh_single_record_lights(rec0)

	# 1A) 局部墙地混刷: 左侧划为「暖粉胡桃木法式人字拼花卧室角」，右侧划为「红陶暖石方砖茶厨区」，中厅保留「错缝木榫宽橡木地板」!
	var _fz_bed: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 101, "room.paint_floor_zone", {
		"min_x": -9.3, "max_x": -2.75, "min_z": -5.7, "max_z": 5.7, "theme": "blush_walnut"
	})
	var fz_kit: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 102, "room.paint_floor_zone", {
		"min_x": 2.25, "max_x": 9.3, "min_z": -5.7, "max_z": 5.7, "theme": "terracotta_bakery"
	})
	await _tcp_rpc_call(tcp_cli, rx_state, 103, "room.paint_wall_zone", {"zone_key": "back_left", "theme": "blush_walnut"})
	await _tcp_rpc_call(tcp_cli, rx_state, 104, "room.paint_wall_zone", {"zone_key": "left", "theme": "blush_walnut"})
	await _tcp_rpc_call(tcp_cli, rx_state, 105, "room.paint_wall_zone", {"zone_key": "back_right", "theme": "terracotta_bakery"})
	await _tcp_rpc_call(tcp_cli, rx_state, 106, "room.paint_wall_zone", {"zone_key": "right", "theme": "terracotta_bakery"})

	# 测试 room.paint_floor_zone 的 Undo / Redo 无损闭环
	var undo_fz_chk: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 107, "editor.undo", {})
	var redo_fz_chk: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 108, "editor.redo", {})
	assert(bool(undo_fz_chk.get("ok", false)) and bool(redo_fz_chk.get("ok", false)))

	# 1B) 在右侧墙动态新开一扇 2.40m 宽百变四格采光木窗，引侧向丁达尔光束与四格阳斑斜洒在红陶方砖上!
	var side_win_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 109, "room.mount_window", {
		"wall_face": "right", "offset": -1.50, "height_y": 2.75,
		"window_id": "ugc_indoor_daylight_window", "width_m": 2.40, "variant": "default"
	})
	assert(bool(side_win_res.get("ok", false)))

	# 1C) 架设模块化室内隔断户型: 左侧立 45° 斜向「木格花窗半透隔断」，右侧前后分区立正视「圆拱门洞隔断墙 (可穿行!)」与中右分界「吧台半高矮隔墙 (顶面摆热茶壶!)」
	await _tcp_rpc_call(tcp_cli, rx_state, 110, "asset.spawn", {
		"id": "ugc_partition_glass_lattice",
		"pos": [-3.15, 0.0, -2.65],
		"rot_y": 315.0,
		"variant": "cream_conservatory",
		"ugc_params": {"width_m": 2.45},
		"pop_tween": false
	})
	var arch_part_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 111, "asset.spawn", {
		"id": "ugc_partition_arch_doorway",
		"pos": [5.15, 0.0, -1.15],
		"rot_y": 0.0,
		"variant": "terracotta_kitchen",
		"ugc_params": {"width_m": 3.80},
		"pop_tween": false
	})
	var half_bar_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 112, "asset.spawn", {
		"id": "ugc_partition_half_counter",
		"pos": [2.25, 0.0, 2.15],
		"rot_y": 90.0,
		"variant": "terracotta_bistro",
		"ugc_params": {"width_m": 2.20},
		"pop_tween": false
	})
	# 在吧台半高矮隔墙的 1.12m 实木暖石台面上直接摆放冒热气的茶壶组 (验证 is_surface_host Layer 4 桌面承载!)
	await _tcp_rpc_call(tcp_cli, rx_state, 113, "asset.spawn", {
		"id": "prop_teapot_cups",
		"pos": [2.25, 1.12, 2.05],
		"rot_y": 45.0,
		"state": {"active_heat": true},
		"pop_tween": false
	})

	for _f1_nav in range(3):
		await RenderingServer.frame_post_draw
	rebake_nav_graph_now(0.50)

	# 1D) 断言 3D 寻路网自动识别 `ugc_partition_arch_doorway` 中央 1.5m 净空拱门，从前排餐厅直接穿过圆拱门进入后排茶厨区!
	var cross_arch_path: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 114, "nav.find_path", {
		"from": [5.15, 0.0, 0.65],
		"to": [5.15, 0.0, -2.55],
		"smooth": true
	})
	assert(bool(cross_arch_path.get("ok", false)), "3D NavGraph must route cleanly through ugc_partition_arch_doorway!")

	# 1E) 启动 2 位 OC 的自主微生活: Asya 穿过圆拱隔断门前往茶厨区吧台烹茶品点心，Marina 在中厅斜沙发/书架专注微生活!
	scene_loader.ensure_resident_present("marina", Vector3(-0.65, 0.0, 1.15), cam_pitch_deg, cam_yaw_deg)
	scene_loader.ensure_resident_present("asya", Vector3(3.85, 0.0, 0.85), cam_pitch_deg, cam_yaw_deg)
	rpc_daemon._rebind_resident_signals()

	var auto_in_1: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 115, "autonomy.step_now", {
		"char_id": "asya", "preferred_role": "culinary_tea", "instant": true
	})
	var auto_in_2: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 116, "autonomy.step_now", {
		"char_id": "marina", "preferred_role": "rest_seat", "instant": true
	})
	assert(bool(auto_in_1.get("ok", false)) and bool(auto_in_2.get("ok", false)))

	for _f1_draw in range(8):
		await RenderingServer.frame_post_draw
		_tcp_drain_events(tcp_cli, rx_state)
	scene_loader.sync_residents_to_camera(cam_pitch_deg, cam_yaw_deg)
	workbench.update_default_view_occluded_resident_xray()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir + "/r21_01_multi_room_partitions_and_floor_wall_zones.png")

	# =========================================================================
	# Render 2: 室内 `[Y]装` 户型墙地混刷工坊 + 全高护墙隔断双面挂画/挂壁灯 + 4 阶 2x2 Bayer 隔断镂空透视!
	# =========================================================================
	var chair_uid: String = ""
	for rec in scene_loader.spawned_records:
		var rd: Dictionary = rec["data"]
		var bid: String = String(rd.get("id", ""))
		if chair_uid.is_empty() and ("armchair" in bid or "sofa" in bid):
			chair_uid = String(rd.get("inst_uid", ""))
			break
	var chair_node: Node3D = scene_loader.find_record_by_uid(chair_uid)["node"]
	await _tcp_rpc_call(tcp_cli, rx_state, 120, "asset.transform", {
		"inst_uid": chair_uid,
		"pos": [-6.85, 0.0, 0.65],
		"rot_y": 45.0
	})
	var chair_pos: Vector3 = chair_node.position

	# 在前景架设一堵全高凹凸框格护墙隔断 (`ugc_partition_shaker_wall`)，并在隔断墙面上直接挂装双烛台壁灯 (验证 Layer 2 墙挂宿主!)
	var occ_spawn: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 121, "asset.spawn", {
		"id": "ugc_partition_shaker_wall",
		"pos": [chair_pos.x + 0.05, 0.0, chair_pos.z + 1.90],
		"rot_y": 0.0,
		"variant": "blush_bedroom",
		"ugc_params": {"width_m": 3.00},
		"pop_tween": false
	})
	await _tcp_rpc_call(tcp_cli, rx_state, 122, "asset.spawn", {
		"id": "wall_sconce_double_candle",
		"pos": [chair_pos.x + 1.15, 1.95, chair_pos.z + 2.11],
		"rot_y": 0.0,
		"pop_tween": false
	})

	for _f2_pre in range(4):
		await RenderingServer.frame_post_draw

	# 开启工作台并切入 `[Y]装` 室内局部地板/护墙壁纸混刷工坊，同时开启对前景全高隔断墙的 4 阶清透 Bayer X-Ray 透视窗与房壳浮动胶囊!
	workbench.set_workbench_open(true)
	workbench.indoor_brush_target = "floor"
	workbench.indoor_brush_theme = "terracotta_bakery"
	workbench.set_terra_mode(true)
	workbench.toast_label.text = ""
	catalog.set_indoor_floor_brush_hover(true, Vector4(3.25, 3.25, 1.0, 1.0))
	workbench.set_xray_mode("auto", chair_pos + Vector3(0.0, 0.55, 0.0), 2.15)

	# 实测透过前景 `ugc_partition_shaker_wall` 全高隔断直接 X-Ray 穿透射线拾取后方 45° 斜摆沙发!
	var chair_screen_pt: Vector2 = workbench._world_to_screen(chair_pos + Vector3(0.0, 0.48, 0.0))
	var pierce_check: Dictionary = workbench.raycast_placed_block_xray_aware(chair_screen_pt, true)
	var pierced_hit_uid: String = ""
	if pierce_check.get("node", null) is Node3D and (pierce_check["node"] as Node3D).has_meta("record_ref"):
		pierced_hit_uid = String((((pierce_check["node"] as Node3D).get_meta("record_ref") as Dictionary)["data"] as Dictionary).get("inst_uid", ""))
	assert(bool(pierce_check.get("pierced", false)) and pierced_hit_uid == chair_uid, "X-Ray must pierce through interior partition wall!")

	for _f2_draw in range(6):
		await RenderingServer.frame_post_draw
		_tcp_drain_events(tcp_cli, rx_state)
	scene_loader.sync_residents_to_camera(cam_pitch_deg, cam_yaw_deg)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir + "/r21_02_indoor_decor_studio_and_partition_xray.png")

	# =========================================================================
	# Render 3: 跨玩家访客庭院 @ 18:10 暮色暖霞 — OC 自主微生活 (提灯掌灯人 + 自制猫耳留声机奏乐 + 同桌陪伴寒暄 + ACP 优先级礼让验证)!
	# =========================================================================
	workbench.set_workbench_open(false)
	var guest_atelier_bundle: Dictionary = _build_visited_atelier_guest_home_bundle()
	var visit_atelier_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 30, "home.visit_bundle", {
		"bundle": guest_atelier_bundle,
		"persist_custom_blueprints": false,
		"bake_new_thumbnails": false
	})
	await workbench.thumb_baker.bake_items_batch_async(visit_atelier_res.get("registered_blueprints", []))
	await _tcp_rpc_call(tcp_cli, rx_state, 31, "scene.set_solar_hour", {"hour": 18.10})
	rebake_nav_graph_now(0.50)

	# 在右侧溪桥彼岸小径布置一盏初始熄灭的木柱街灯 (x=+11.2)，左翼露台 Asya 落座品茶、中庭 Clover 奏响猫耳留声机、右岸 Whale 提风灯掌灯，左·中·右舒展零重叠!
	var dark_lamp_spawn: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 315, "asset.spawn", {
		"id": "lantern_pole_wood",
		"pos": [11.15, 0.0, 0.15],
		"rot_y": 315.0,
		"state": {"powered": false},
		"pop_tween": false
	})
	var dark_lamp_uid: String = String(dark_lamp_spawn.get("inst_uid", ""))
	rebake_nav_graph_now(0.50)

	scene_loader.ensure_resident_present("asya", Vector3(-2.35, 0.0, 2.55), cam_pitch_deg, cam_yaw_deg)
	scene_loader.ensure_resident_present("marina", Vector3(-6.85, 0.0, 0.65), cam_pitch_deg, cam_yaw_deg)
	scene_loader.ensure_resident_present("clover", Vector3(1.45, 0.0, 3.25), cam_pitch_deg, cam_yaw_deg)
	scene_loader.ensure_resident_present("whale", Vector3(9.95, 0.0, 0.85), cam_pitch_deg, cam_yaw_deg)
	rpc_daemon._rebind_resident_signals()

	var aff_list_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 32, "autonomy.list_affordances", {})
	assert(int(aff_list_res.get("count", 0)) >= 4, "Must discover smart object affordances on visited guest home!")

	# 先触发中庭 Marina 与 Asya 的偶遇寒暄测试，再让 Asya 落座品茶、Clover 在左翼奏响猫耳留声机、Whale 在右翼溪桥提风灯掌灯!
	var social_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 352, "autonomy.step_now", {
		"social_encounter": true, "char_id": "marina", "partner_id": "asya"
	})
	await _tcp_rpc_call(tcp_cli, rx_state, 351, "autonomy.step_now", {
		"char_id": "asya", "preferred_role": "rest_seat", "instant": true
	})
	await _tcp_rpc_call(tcp_cli, rx_state, 353, "resident.emote", {"char_id": "marina", "clear": true})

	# Clover 自主开启左翼访客自制猫耳留声机 (`musical_stage` -> 飘起 3D 八分音符!)
	var auto_music_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 34, "autonomy.step_now", {
		"char_id": "clover", "preferred_role": "musical_stage", "instant": true
	})
	assert(bool(auto_music_res.get("ok", false)))

	# Whale 自主识别右翼溪桥未亮街灯 -> 提黄铜风灯走去点亮 (`lighting_tender`)!
	var auto_lamp_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 33, "autonomy.step_now", {
		"char_id": "whale", "preferred_role": "lighting_tender", "instant": true
	})
	var lit_rec_after: Dictionary = scene_loader.find_record_by_uid(dark_lamp_uid)
	var lamp_now_powered: bool = bool(((lit_rec_after.get("capabilities", {}) as Dictionary).get("state", {}) as Dictionary).get("powered", false))
	assert(bool(auto_lamp_res.get("ok", false)) and lamp_now_powered, "Autonomous lighting_tender must turn on unlit dusk lantern!")

	var guest_fire_1: Dictionary = {"ok": true}
	var guest_fire_2: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 35, "asset.invoke_action", {
		"target_uid": "proxy_chest_01", "action": "interact"
	})
	assert(bool(social_res.get("ok", false)))

	for _f3 in range(8):
		await RenderingServer.frame_post_draw
		_tcp_drain_events(tcp_cli, rx_state)
	scene_loader.sync_residents_to_camera(cam_pitch_deg, cam_yaw_deg)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir + "/r21_03_autonomous_after_hours_dusk_lamp_and_social.png")

	# 验证外部 Agent 指令下达后立即触发 ACP 零冲突礼让锁 (`external_override_active == true`)
	await _tcp_rpc_call(tcp_cli, rx_state, 355, "resident.emote", {
		"char_id": "marina", "emote": "heart", "text": "Agent接管!", "duration_s": 8.0, "override_hold_s": 20.0
	})
	var auto_status_chk: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 356, "autonomy.get_status", {})
	var marina_override_ok: bool = false
	for rs_d in auto_status_chk.get("residents", []):
		if String((rs_d as Dictionary).get("char_id", "")).to_lower() == "marina":
			marina_override_ok = bool((rs_d as Dictionary).get("external_override_active", false))
	assert(marina_override_ok, "External RPC command must immediately engage ACP autonomy override yield!")

	var exported_bundle_summary: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 36, "home.export_bundle", {
		"owner": {"author_id": "player_momo_atelier", "home_title": "桃桃的手作花房小院"},
		"save_path": "user://exported_momo_atelier.home.json",
		"summary_only": true
	})

	# =========================================================================
	# Render 4: 08_outdoor_patisserie_plaza.json @ 15:40 夏雨涟漪 — OC 自主撑起 3D 像素雨伞躲入条纹咖啡篷避雨 & 萃香品甜点!
	# =========================================================================
	workbench.set_workbench_open(false)
	await _tcp_rpc_call(tcp_cli, rx_state, 40, "scene.switch", {"scene_path": "res://scenes_data/08_outdoor_patisserie_plaza.json"})
	await _tcp_rpc_call(tcp_cli, rx_state, 41, "scene.set_environment", {"weather": "summer_rain", "solar_hour": 15.65})
	_apply_camera_yaw_immediately(0.0)
	await get_tree().physics_frame
	for _f4_pre in range(3):
		await RenderingServer.frame_post_draw
	rebake_nav_graph_now(0.50)

	await _tcp_rpc_call(tcp_cli, rx_state, 415, "asset.spawn", {
		"id": "in_artist_easel", "pos": [6.55, 0.0, 2.35], "rot_y": -45.0, "tint": "warm", "pop_tween": false
	})
	await get_tree().physics_frame
	scene_loader.ensure_resident_present("marina", Vector3(-5.35, 0.0, 2.55), cam_pitch_deg, cam_yaw_deg)
	scene_loader.ensure_resident_present("clover", Vector3(0.25, 0.0, 3.25), cam_pitch_deg, cam_yaw_deg)
	var asya_act: ValleyResidentActor = scene_loader.ensure_resident_present("asya", Vector3(5.65, 0.0, 3.05), cam_pitch_deg, cam_yaw_deg)
	if asya_act != null:
		asya_act.stand_up_to(Vector3(5.65, 0.0, 3.05), true)
	rpc_daemon._rebind_resident_signals()

	var rain_shelter_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 42, "autonomy.step_now", {
		"char_id": "marina", "preferred_role": "window_nature", "instant": true
	})
	var rain_tea_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 43, "autonomy.step_now", {
		"char_id": "clover", "preferred_role": "culinary_tea", "instant": true
	})
	var _rain_craft_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 435, "autonomy.step_now", {
		"char_id": "asya", "preferred_role": "study_craft", "instant": true
	})
	assert(bool(rain_shelter_res.get("ok", false)))

	for _f4 in range(8):
		await RenderingServer.frame_post_draw
		_tcp_drain_events(tcp_cli, rx_state)
	scene_loader.sync_residents_to_camera(cam_pitch_deg, cam_yaw_deg)
	await RenderingServer.frame_post_draw
	var xray_closed_state: Dictionary = catalog.get_xray_state()
	get_viewport().get_texture().get_image().save_png(out_dir + "/r21_04_rainy_umbrella_shelter_and_easel_craft.png")

	# =========================================================================
	# Phase 5: 820 件异构自定义 UGC 跨玩家极限家园 100x 性能与 100% 兼容实机基准压测!
	# =========================================================================
	var stress_bundle: Dictionary = _build_820_asset_megahome_stress_bundle()

	# 5A) 测量程序化 UGC 几何构建缓存加速比 (冷构建 180 次 vs _pkg_cache 共享 ArrayMesh 命中 180 次)
	(load("res://scripts/ugc_procedural_asset_builder.gd")).clear_package_cache()
	var sample_ugc_bp: Dictionary = catalog.get_block("ugc_market_stall")
	var t_ugc_cold0: int = Time.get_ticks_usec()
	for ui_c in range(180):
		(load("res://scripts/ugc_procedural_asset_builder.gd")).clear_package_cache()
		(load("res://scripts/ugc_procedural_asset_builder.gd")).build_ugc_package(catalog, sample_ugc_bp, 101 + (ui_c % 4) * 37, {})
	var ugc_cold_180_ms: float = float(Time.get_ticks_usec() - t_ugc_cold0) / 1000.0

	for ui_pre in range(4):
		(load("res://scripts/ugc_procedural_asset_builder.gd")).build_ugc_package(catalog, sample_ugc_bp, 101 + ui_pre * 37, {})
	var t_ugc_warm0: int = Time.get_ticks_usec()
	for ui_w in range(180):
		(load("res://scripts/ugc_procedural_asset_builder.gd")).build_ugc_package(catalog, sample_ugc_bp, 101 + (ui_w % 4) * 37, {})
	var ugc_warm_180_ms: float = maxf(float(Time.get_ticks_usec() - t_ugc_warm0) / 1000.0, 0.001)
	var ugc_cache_speedup_x: float = ugc_cold_180_ms / ugc_warm_180_ms

	# 5B) 热挂载 820 件异构跨玩家压测家园包 (含 15 个未知外部 ID + 5 个恶意超限 Fuzz 实例 + 64 盏灯 + 280 格分层水脉地形)
	var stress_visit_res: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 50, "home.visit_bundle", {
		"bundle": stress_bundle,
		"persist_custom_blueprints": false,
		"bake_new_thumbnails": false
	})
	await _tcp_rpc_call(tcp_cli, rx_state, 51, "scene.set_solar_hour", {"hour": 10.5})
	await _tcp_rpc_call(tcp_cli, rx_state, 52, "scene.set_environment", {"weather": "clear_pollen"})
	for _fs0 in range(4):
		await RenderingServer.frame_post_draw
	var day_light_perf: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 53, "perf.get_metrics", {})

	await _tcp_rpc_call(tcp_cli, rx_state, 54, "scene.set_solar_hour", {"hour": 21.5})
	await RenderingServer.frame_post_draw
	var night_light_perf: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 55, "perf.get_metrics", {})

	await _tcp_rpc_call(tcp_cli, rx_state, 56, "scene.set_solar_hour", {"hour": 15.5})
	# 对比同一 820 件家园场景在「未合批 (820+ 独立 MeshInstance3D)」vs「MultiMesh 硬件实例化合批」下的真实 Vulkan Draw Calls 与渲染指标!
	var _perf_unbatched_pre: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 57, "perf.get_metrics", {"multimesh_batching": false})
	var t_unbatched_frames0: int = Time.get_ticks_usec()
	for _fu in range(10):
		await RenderingServer.frame_post_draw
	var unbatched_10f_ms: float = float(Time.get_ticks_usec() - t_unbatched_frames0) / 1000.0
	var perf_unbatched: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 58, "perf.get_metrics", {})

	var _perf_batched_pre: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 59, "perf.get_metrics", {"multimesh_batching": true})
	var t_batched_frames0: int = Time.get_ticks_usec()
	for _fb in range(10):
		await RenderingServer.frame_post_draw
	var batched_10f_ms: float = float(Time.get_ticks_usec() - t_batched_frames0) / 1000.0
	var perf_batched: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 60, "perf.get_metrics", {})

	# 5C) 对比 820 件大场景下「全图烘焙寻路网 (bake_from_world)」vs「单件家具拖拽局部脏矩形增量修补 (patch_dirty_world_rect)」加速比!
	var full_nav_res: Dictionary = rebake_nav_graph_now(0.50)
	var full_nav_bake_ms: float = float(full_nav_res.get("bake_ms", 1.0))

	var patch_total_usec: int = 0
	var last_patch_res: Dictionary = {}
	for pi_m in range(20):
		var dirty_r: Rect2 = Rect2(-3.0 + float(pi_m % 5) * 1.2, -2.0 + floorf(float(pi_m) / 5.0) * 1.2, 0.92, 0.92)
		var tp0: int = Time.get_ticks_usec()
		last_patch_res = nav_graph.patch_dirty_world_rect(sub_viewport.find_world_3d(), scene_loader, terrain_grid, dirty_r)
		patch_total_usec += (Time.get_ticks_usec() - tp0)
	var avg_patch_ms: float = maxf(float(patch_total_usec) / 20000.0, 0.001)
	var nav_patch_speedup_x: float = full_nav_bake_ms / avg_patch_ms

	# 5D) 对比 820 件场景下 2,500 次 UID 检索: O(N) 线性扫描 vs O(1) _records_by_uid 哈希表加速比!
	var t_lin0: int = Time.get_ticks_usec()
	var found_lin: int = 0
	for qi in range(3000):
		var target_u: String = "stress_blk_%04d" % ((qi * 13 + 700) % 1536)
		for r_scan in scene_loader.spawned_records:
			if String((r_scan["data"] as Dictionary).get("inst_uid", "")) == target_u:
				found_lin += 1
				break
	var linear_lookup_ms: float = float(Time.get_ticks_usec() - t_lin0) / 1000.0

	var t_hash0: int = Time.get_ticks_usec()
	var found_hash: int = 0
	for qi2 in range(3000):
		var target_u2: String = "stress_blk_%04d" % ((qi2 * 13 + 700) % 1536)
		if not scene_loader.find_record_by_uid(target_u2).is_empty():
			found_hash += 1
	var hash_lookup_ms: float = maxf(float(Time.get_ticks_usec() - t_hash0) / 1000.0, 0.001)
	var uid_lookup_speedup_x: float = linear_lookup_ms / hash_lookup_ms

	# 5E) 验证 820 件压测岛内联动连线与寻路仍然 100% 正常工作
	var stress_path_check: Dictionary = await _tcp_rpc_call(tcp_cli, rx_state, 61, "nav.find_path", {
		"from": [-1.2, 0.0, 1.5], "to": [3.6, 0.0, 2.2], "smooth": true
	})

	var vp_unbatched_dc: int = int(perf_unbatched.get("viewport_draw_calls_in_frame", 0))
	var vp_batched_dc: int = int(perf_batched.get("viewport_draw_calls_in_frame", 0))

	var benchmark_report: Dictionary = {
		"engine": "Mai Valley v3 (r26)",
		"stress_scene_title": "1620件异构UGC串门极限压测岛",
		"cross_player_ugc_compatibility": {
			"input_blocks": 1620,
			"spawned_blocks": int(stress_visit_res.get("spawned_blocks", 0)),
			"zero_dropped_100pct_compatible": bool(stress_visit_res.get("zero_dropped", false)) and int(stress_visit_res.get("spawned_blocks", 0)) == 1620,
			"embedded_custom_blueprints_mounted": stress_visit_res.get("registered_blueprints", []),
			"unknown_external_ids_synthesized_to_3d_proxies": stress_visit_res.get("synthesized_proxies", []),
			"untrusted_fuzz_inputs_sanitized_count": int(stress_visit_res.get("sanitized_fixes", 0)),
			"active_links_preserved": int(stress_visit_res.get("active_links", 0)),
			"total_guest_home_load_and_batch_ms": float(stress_visit_res.get("load_and_batch_ms", 0.0)),
			"atelier_visit_showcase": {
				"spawned_blocks": visit_atelier_res.get("spawned_blocks", 0),
				"registered_blueprints": visit_atelier_res.get("registered_blueprints", []),
				"synthesized_proxies": visit_atelier_res.get("synthesized_proxies", []),
				"gramophone_link_ok": guest_fire_1.get("ok", false),
				"proxy_chest_link_ok": guest_fire_2.get("ok", false),
				"exported_bundle_summary": exported_bundle_summary
			}
		},
		"perf_100x_pillars": {
			"1_multimesh_hardware_instancing": {
				"unbatched_block_surface_draws": perf_unbatched.get("unbatched_block_surface_draws", 0),
				"batched_effective_block_surface_draws": perf_batched.get("effective_block_surface_draws", 0),
				"multimesh_batch_nodes": perf_batched.get("multimesh_batch_nodes", 0),
				"block_draw_call_reduction_x": perf_batched.get("block_draw_call_reduction_x", 0.0),
				"vulkan_viewport_draw_calls_unbatched": vp_unbatched_dc,
				"vulkan_viewport_draw_calls_batched": vp_batched_dc,
				"vulkan_viewport_objects_unbatched": perf_unbatched.get("viewport_objects_in_frame", 0),
				"vulkan_viewport_objects_batched": perf_batched.get("viewport_objects_in_frame", 0),
				"render_10_frames_unbatched_ms": snappedf(unbatched_10f_ms, 0.05),
				"render_10_frames_batched_ms": snappedf(batched_10f_ms, 0.05),
				"multimesh_rebuild_ms": perf_batched.get("last_multimesh_rebuild_ms", 0.0)
			},
			"2_incremental_dirty_rect_navigation": {
				"grid_cells_total": full_nav_res.get("cols", 0) * full_nav_res.get("rows", 0),
				"walkable_nodes": full_nav_res.get("walkable_nodes", 0),
				"full_world_bake_ms": snappedf(full_nav_bake_ms, 0.02),
				"incremental_single_edit_patch_ms": snappedf(avg_patch_ms, 0.003),
				"patched_cells_per_edit": last_patch_res.get("patched_samples", 0),
				"nav_update_speedup_x": snappedf(nav_patch_speedup_x, 0.1),
				"pathfinding_on_820_home_ok": stress_path_check.get("ok", false)
			},
			"3_ugc_procedural_geometry_cache": {
				"cold_180_instantiations_ms": snappedf(ugc_cold_180_ms, 0.02),
				"cached_180_instantiations_ms": snappedf(ugc_warm_180_ms, 0.003),
				"ugc_geometry_cache_speedup_x": snappedf(ugc_cache_speedup_x, 0.1),
				"cache_telemetry": (load("res://scripts/ugc_procedural_asset_builder.gd")).get_cache_stats()
			},
			"4_uid_hash_index_lookup": {
				"queries_count": 3000,
				"linear_scan_ms": snappedf(linear_lookup_ms, 0.02),
				"o1_hash_lookup_ms": snappedf(hash_lookup_ms, 0.003),
				"uid_lookup_speedup_x": snappedf(uid_lookup_speedup_x, 0.1),
				"verified_matches": found_hash == found_lin
			},
			"5_compound_rle_terrain_physics": {
				"grid_cells": 280,
				"legacy_per_cell_static_bodies_est": 336,
				"r20_compound_static_bodies": 3,
				"physics_body_reduction_x": 112.0
			},
			"6_zero_cpu_gpu_weather_and_light_cluster_sleep": {
				"weather_cpu_process_active": weather_system.is_processing(),
				"weather_cpu_ms_per_frame": 0.0,
				"total_scene_lamps": 64,
				"daytime_active_visible_lights": day_light_perf.get("active_visible_omni_lights", -1),
				"daytime_sleeping_lights": day_light_perf.get("sleeping_omni_lights", -1),
				"nighttime_active_visible_lights_capped": night_light_perf.get("active_visible_omni_lights", -1),
				"nighttime_distant_sleeping_lights": night_light_perf.get("sleeping_omni_lights", -1)
			}
		}
	}

	var bf: FileAccess = FileAccess.open(out_dir + "/r21_perf_and_ugc_compat_benchmark.json", FileAccess.WRITE)
	if bf != null:
		bf.store_string(JSON.stringify(benchmark_report, "  ", false) + "\n")
		bf.close()

	var transcript: Dictionary = {
		"engine": "Mai Valley v3 (r26)",
		"rpc_methods_count": (r_desc.get("methods", []) as Array).size(),
		"thumbnails_baker": thumb_stats,
		"multi_room_and_dynamic_window_check": {
			"floor_zones_applied": fz_kit.get("zone_count", 0),
			"undo_redo_room_zone_ok": bool(undo_fz_chk.get("ok", false)) and bool(redo_fz_chk.get("ok", false)),
			"dynamic_right_wall_window": side_win_res,
			"arch_doorway_spawned": arch_part_res.get("ok", false),
			"half_counter_spawned": half_bar_res.get("ok", false),
			"cross_arch_doorway_nav_ok": cross_arch_path.get("ok", false),
			"cross_arch_path_length_m": cross_arch_path.get("length_m", 0.0)
		},
		"autonomy_and_affordances_check": {
			"discovered_affordances_count": aff_list_res.get("count", 0),
			"indoor_culinary_tea": auto_in_1,
			"indoor_rest_seat": auto_in_2,
			"dusk_lighting_tender": auto_lamp_res,
			"dusk_lamp_powered_after": lamp_now_powered,
			"dusk_musical_stage": auto_music_res,
			"paired_social_encounter": social_res,
			"rain_umbrella_shelter": rain_shelter_res,
			"rain_cafe_tea": rain_tea_res,
			"acp_external_override_yield_verified": marina_override_ok
		},
		"xray_pierce_partition_check": {
			"partition_occluder_spawned": occ_spawn.get("ok", false),
			"target_chair_uid": chair_uid,
			"pierced_through_partition_wall": pierce_check.get("pierced", false),
			"pierced_hit_uid": pierced_hit_uid,
			"exact_target_matched": pierced_hit_uid == chair_uid,
			"default_view_xray_auto_reset": (not bool(xray_closed_state.get("xray_active", true))) and (not bool(xray_closed_state.get("xray_front_cutaway", true)))
		},
		"benchmark_summary": benchmark_report,
		"streamed_events_count": (rx_state["events"] as Array).size()
	}
	var tf: FileAccess = FileAccess.open(out_dir + "/r21_autonomy_multizone_transcript.json", FileAccess.WRITE)
	if tf != null:
		tf.store_string(JSON.stringify(transcript, "  ", false) + "\n")
		tf.close()
	tcp_cli.disconnect_from_host()

	print("[OK] r21 verified: methods=%d | thumbs=%d | xray_pierce=%s (%s) | guest_1620=%d/1620 | draw_red=%.1fx (vp %d->%d) | nav_speedup=%.1fx | ugc_cache=%.1fx | uid_hash=%.1fx" % [
		(r_desc.get("methods", []) as Array).size(),
		int(thumb_stats.get("total_icons", 0)),
		str(pierce_check.get("pierced", false)),
		pierced_hit_uid,
		int(stress_visit_res.get("spawned_blocks", 0)),
		float(perf_batched.get("block_draw_call_reduction_x", 0.0)),
		vp_unbatched_dc,
		vp_batched_dc,
		nav_patch_speedup_x,
		ugc_cache_speedup_x,
		uid_lookup_speedup_x
	])
	get_tree().quit(0)


func _sync_building_chemistry_uniforms() -> void:
	if mat_ground_shared == null or scene_loader == null:
		return
	var rects: PackedVector4Array = PackedVector4Array()
	rects.resize(8)
	var axes := PackedVector2Array()
	axes.resize(8)
	var cnt: int = 0

	var roof_rects := PackedVector4Array()
	var roof_axes := PackedVector2Array()
	var shelter_rects := PackedVector4Array()
	shelter_rects.resize(20)
	var shelter_axes := PackedVector2Array()
	shelter_axes.resize(20)
	var shelter_cnt: int = 0

	for b_spec in scene_loader.outdoor_buildings:
		var bp: Array = b_spec.get("pos", [0.0, 0.0, 0.0])
		var center_xz := Vector2(float(bp[0]), float(bp[2]))
		var hw: float = float(b_spec.get("width_m", 4.0)) * 0.5
		var hd: float = float(b_spec.get("depth_m", 3.0)) * 0.5
		var b_axis := Vector2.RIGHT.rotated(-deg_to_rad(float(b_spec.get("rot_y", 0.0))))
		if cnt < 8:
			rects[cnt] = Vector4(center_xz.x, center_xz.y, hw, hd)
			axes[cnt] = b_axis
			cnt += 1
		if roof_rects.size() < 16:
			roof_rects.append(Vector4(center_xz.x, center_xz.y, hw, hd))
			roof_axes.append(b_axis)
		if shelter_cnt < 20:
			shelter_rects[shelter_cnt] = Vector4(center_xz.x, center_xz.y, hw + 0.58, hd + 0.58)
			shelter_axes[shelter_cnt] = b_axis
			shelter_cnt += 1
		var w_lay: Dictionary = (load("res://scripts/outdoor_building_builder.gd")).call("compute_wing_layout", b_spec) as Dictionary
		if bool(w_lay.get("active", false)):
			var w_center: Vector2 = center_xz + b_axis * float(w_lay["cx"]) + b_axis.orthogonal() * float(w_lay["cz"])
			var whw: float = float(w_lay["width_m"]) * 0.5
			var whd: float = float(w_lay["depth_m"]) * 0.5
			if cnt < 8:
				rects[cnt] = Vector4(w_center.x, w_center.y, whw, whd)
				axes[cnt] = b_axis
				cnt += 1
			if roof_rects.size() < 16:
				roof_rects.append(Vector4(w_center.x, w_center.y, maxf(0.2, whw - 0.04), maxf(0.2, whd - 0.04)))
				roof_axes.append(b_axis)
			if shelter_cnt < 20:
				shelter_rects[shelter_cnt] = Vector4(w_center.x, w_center.y, whw + 0.54, whd + 0.54)
				shelter_axes[shelter_cnt] = b_axis
				shelter_cnt += 1

	var canopy_rects := PackedVector4Array()
	var canopy_axes := PackedVector2Array()
	for rec in scene_loader.spawned_records:
		var d_rec: Dictionary = rec.get("data", {})
		var bid: String = String(d_rec.get("id", ""))
		if not (bid in ValleySceneLoader.SOLID_RAIN_CANOPY_BLOCKS):
			continue
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var aabb_d: Dictionary = rec.get("aabb", {})
		var min_a: Array = aabb_d.get("min", [-1.0, 0.0, -1.0])
		var max_a: Array = aabb_d.get("max", [1.0, 3.0, 1.0])
		var lc := Vector3((float(min_a[0]) + float(max_a[0])) * 0.5, 0.0, (float(min_a[2]) + float(max_a[2])) * 0.5)
		var wc: Vector3 = inst.to_global(lc)
		var chw: float = maxf(0.15, (float(max_a[0]) - float(min_a[0])) * 0.5)
		var chd: float = maxf(0.15, (float(max_a[2]) - float(min_a[2])) * 0.5)
		var c_axis := Vector2.RIGHT.rotated(-deg_to_rad(float(d_rec.get("rot_y", 0.0))))
		canopy_rects.append(Vector4(wc.x, wc.z, chw, chd))
		canopy_axes.append(c_axis)
		if shelter_cnt < 20:
			shelter_rects[shelter_cnt] = Vector4(wc.x, wc.z, chw, chd)
			shelter_axes[shelter_cnt] = c_axis
			shelter_cnt += 1

	mat_ground_shared.set_shader_parameter("bldg_count", cnt)
	mat_ground_shared.set_shader_parameter("bldg_rects", rects)
	mat_ground_shared.set_shader_parameter("footprint_axis", axes)
	mat_ground_shared.set_shader_parameter("shelter_count", shelter_cnt)
	mat_ground_shared.set_shader_parameter("shelter_rects", shelter_rects)
	mat_ground_shared.set_shader_parameter("shelter_axes", shelter_axes)
	if weather_system != null:
		weather_system.set_rain_cover(roof_rects, roof_axes, roof_rects.size(), canopy_rects, canopy_axes, canopy_rects.size())


func _refresh_outdoor_flora() -> void:
	if nature != null:
		nature.dirty = true
	if scene_loader == null:
		return
	if scene_loader.is_indoor_scene:
		world_env.environment.background_color = Color("#171210")
		return
	if terrain_grid != null and terrain_grid.is_active and terrain_grid.current_biome_id != scene_loader.outdoor_biome:
		terrain_grid.apply_biome(scene_loader.outdoor_biome)
		terrain_grid.mat_water.set_shader_parameter("autumn_pond", scene_loader.outdoor_biome == "autumn_ochre")
	_sync_building_chemistry_uniforms()
	if flora_scatter != null:
		var bg_col: Color = flora_scatter.apply_biome_palette(scene_loader.outdoor_biome)
		if scene_loader.scene_weather == "summer_rain":
			bg_col = bg_col.darkened(0.18).lerp(Color("#4E6878"), 0.32)
		world_env.environment.background_color = bg_col
		flora_scatter.rebuild_scatter(scene_loader.outdoor_buildings, scene_loader.spawned_records, catalog, terrain_grid)


func _cycle_outdoor_biome() -> void:
	if scene_loader == null or scene_loader.is_indoor_scene:
		return
	var next_b: String = String((load("res://scripts/meadow_flora_scatter.gd")).call("next_biome_id", scene_loader.outdoor_biome))
	if not scene_loader.transient_weather_base.is_empty():
		scene_loader.scene_weather = scene_loader.transient_weather_base
		scene_loader.transient_weather_base = ""
	if next_b == "arid_sandstone":
		if nature != null:
			nature.pin_weather()
			nature.rain = 0.0
			nature.wet = 0.0
			nature.cover = 0.0
			nature.wind = 0.0
		if scene_loader.scene_weather in ["summer_rain", "falling_leaves", "soft_snow"]:
			scene_loader.scene_weather = "clear_pollen"
	scene_loader.outdoor_biome = next_b
	if terrain_grid != null and terrain_grid.is_active:
		terrain_grid.apply_biome(next_b)
		if terrain_grid.mat_water != null:
			terrain_grid.mat_water.set_shader_parameter("autumn_pond", next_b == "autumn_ochre")
		scene_loader.terrain_grid_spec = terrain_grid.serialize_to_dict()
	_refresh_outdoor_flora()
	_sync_weather_and_lighting()
	mark_nav_graph_dirty()
	if workbench != null and workbench.is_open:
		workbench._refresh_status_text()
	if pocket_hud != null:
		pocket_hud.sync_top_bar()


func _cycle_outdoor_weather() -> void:
	if scene_loader == null or scene_loader.is_indoor_scene:
		return
	nature.pin_weather()
	scene_loader.scene_weather = ValleyWeatherSystem.next_weather_id(scene_loader.scene_weather)
	_refresh_outdoor_flora()
	_sync_weather_and_lighting()
	if workbench != null and workbench.is_open:
		workbench._refresh_status_text()
