extends Control
## Mai Valley · Live Isle Pixel-Perfect Viewport, Atmosphere, Audio & Slot Host Shell
## (Detached from Legacy V2 engine, ValleyCapabilityBus, and inline headless test harness.)

const VP_W: int = 442
const VP_H: int = 278

const OutdoorBuildingBuilderScript = preload("res://scripts/outdoor_building_builder.gd")
const ValleyWeatherModelScript = preload("res://scripts/valley_weather_model.gd")
const IsleMillenniumThemeScript = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMillenniumButtonScript = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

static func _finite_f(val: Variant, def_v: float, lo: float, hi: float) -> float:
	if not (val is float or val is int):
		return def_v
	var f: float = float(val)
	if is_nan(f) or is_inf(f):
		return def_v
	return clampf(f, lo, hi)

var catalog: ValleyCatalog
var scene_loader: ValleySceneLoader
var weather_system: ValleyWeatherSystem
var nature
var ambient_bgm = null
var _ambient_bgm_delay_s: float = 45.0
var _ambient_bgm_mounted: bool = false
var _web_island_ready_notified: bool = false
var _web_island_ready_frames: int = 0

# Legacy V2 null-compat slots kept for shared ValleyNature/IsleKernel property probes.
var workbench = null
var rpc_daemon = null
var terrain_grid = null
var flora_scatter = null
var flat_ground_root: Node3D = null

var _dev_solar_pinned: bool = false
var _dev_mode_explicit: bool = false
var _error_overlay: Control = null
var _web_first_frame_ticks: int = 0
var _startup_ui: CanvasLayer
var _startup_choice: Callable
var _choice_needs_draw := false
var _kernel_script: Script

var sub_viewport: SubViewport
var upscaler_rect: TextureRect
var upscaler_mat: ShaderMaterial
var _upscaler_reveal_tw: Tween = null
const UPSCALER_REVEAL_DUR_S: float = 0.18
var active_trim_uv: Vector2 = Vector2(1.0 / float(VP_W), 1.0 / float(VP_H))
var active_span_uv: Vector2 = Vector2(float(VP_W - 2) / float(VP_W), float(VP_H - 2) / float(VP_H))

var cam_rig: Node3D
var pixel_cam: Camera3D
var outline_quad: MeshInstance3D
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment
var mat_ground_shared: ShaderMaterial

var isle_mode_active: bool = true
var isle_kernel: Node = null
var _isle_base_args: PackedStringArray = PackedStringArray()
var _isle_custom_save_root: String = ""
var _booted_with_title: bool = false

var last_mist_far: float = 0.0
var last_mist_basin: float = 0.0
var lake_mountain_shadow_active: bool = false
var last_lake_shadow_vec: Vector4 = Vector4(0.0, 1.0, 0.0, 0.0)
var indoor_lighting_override: bool = false
var indoor_has_open_window: bool = true
var indoor_ceiling_light_on: bool = true
var _last_indoor_sun_vis: float = -2.0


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
var _window_metrics_frame: int = -1
var _window_physical_size := Vector2i.ZERO
var _window_logical_size := Vector2.ZERO
var _window_int_scale: int = 1
var _window_sync_pending: bool = false
var time_preset: int = 0
var solar_hour: float = 10.5

var _free_cam_zoom_factor: float = 1.0
var performance_tier: String = "quality" # "quality" | "turbo"
var _ambient_energy: float = 0.52
const UNFOCUSED_BG_MAX_FPS: int = 30
var _unfocused_fps_throttled: bool = false
var desktop_pet_mode_active: bool = false
var _desktop_pet_saved_win_size: Vector2 = Vector2(1320.0, 828.0)
var _desktop_pet_saved_subvp_size: Vector2i = Vector2i(VP_W, VP_H)
var _modal_3d_paused: bool = false
var _startup_3d_paused: bool = false


func _exit_tree() -> void:
	_kill_upscaler_reveal_tween()
	if RenderingServer.frame_post_draw.is_connected(_on_web_boot_frame_post_draw):
		RenderingServer.frame_post_draw.disconnect(_on_web_boot_frame_post_draw)
	if ResourceLoader.has_cached("res://scripts/ugc_procedural_asset_builder.gd"):
		(load("res://scripts/ugc_procedural_asset_builder.gd")).clear_package_cache()
	if ResourceLoader.has_cached("res://scripts/ugc_context_chemistry.gd"):
		(load("res://scripts/ugc_context_chemistry.gd"))._chem_mesh_cache.clear()
	_cached_meadow_noise_lut = null
	catalog = null


func _ready() -> void:
	_mark_boot_stage("main_ready")
	if Engine.has_meta(&"mv_web_boot_pins"):
		Engine.remove_meta(&"mv_web_boot_pins")
	if OS.has_feature("android"):
		get_tree().quit_on_go_back = false
	var u_args_init := OS.get_cmdline_user_args()
	_detect_dev_mode_flags(u_args_init)

	isle_mode_active = true
	_isle_base_args = _extract_reusable_isle_args(u_args_init)
	var launch_args := u_args_init.duplicate()
	if _should_open_startup_save_select(u_args_init):
		_booted_with_title = false
		if not ("--isle-save-select" in launch_args):
			launch_args.append("--isle-save-select")
	elif ("--isle-title" in launch_args) or _should_open_startup_title(u_args_init):
		_booted_with_title = true
		if not ("--isle-title" in launch_args):
			launch_args.append("--isle-title")
	if _use_staged_selector(launch_args):
		_start_with_selector(launch_args)
		return
	_build_world_host()
	_apply_saved_audio_settings()
	var boot_res := boot_isle_kernel(launch_args, _isle_custom_save_root)
	if not bool(boot_res.get("ok", false)):
		_report_boot_failure(boot_res)
		return
	_apply_saved_audio_settings()
	sync_viewport_aspect()
	_schedule_web_first_frame_notify()


func _use_staged_selector(args: PackedStringArray) -> bool:
	if not (OS.has_feature("web") or OS.has_feature("android")) or (("--isle-save-select" not in args) and ("--isle-title" not in args)):
		return false
	for arg in args:
		if arg.begins_with("--isle-slot=") or arg in ["--no-startup-save-select", "--isle-from-save-select"]:
			return false
	return true


func _start_with_selector(args: PackedStringArray) -> void:
	# Mount the actual startup controls first. They keep their viewport, focus, import
	# callbacks and validated summaries while the island is assembled behind them.
	if OS.has_feature("android"):
		_refresh_window_metrics()
	_sync_root_content_scale()
	_apply_saved_audio_settings()
	_mark_boot_stage("selector_begin")
	var ui_sc := load("res://scripts/isle/ui/isle_ui_root.gd") as Script
	_mark_boot_stage("ui_root_compiled")
	if ui_sc == null or not ui_sc.can_instantiate():
		_report_boot_failure({"reason": "selector_load_failed"})
		return
	var save_sc := load("res://scripts/isle/core/isle_save.gd") as Script
	if save_sc == null or not save_sc.can_instantiate():
		_report_boot_failure({"reason": "save_store_load_failed"})
		return
	var store = save_sc.new(_isle_custom_save_root) if not _isle_custom_save_root.is_empty() else save_sc.new()
	var focus_slot := ""
	for arg in args:
		if arg.begins_with("--isle-focus-slot="):
			focus_slot = arg.trim_prefix("--isle-focus-slot=")
	var staged_title := "--isle-title" in args
	var skip_boot := "--isle-title-skip-boot" in args
	_mark_boot_stage("save_store_ready")
	_startup_ui = ui_sc.new()
	_startup_ui.name = "IsleUiRoot"
	add_child(_startup_ui)
	_mark_boot_stage("ui_root_added")
	_startup_ui.save_create_new_slot_requested.connect(_choose_new_slot)
	_startup_ui.save_enter_slot_requested.connect(_choose_existing_slot)
	_startup_ui.settings_quality_changed.connect(set_performance_tier)
	_startup_ui.settings_audio_changed.connect(apply_live_audio_levels)
	if staged_title:
		_booted_with_title = true
		_startup_ui.open_title_screen(store, focus_slot, skip_boot, [], false)
		_startup_ui.hud.hide()
		if not _startup_ui.is_title_screen_open() or not _startup_ui.is_processing_input():
			_report_boot_failure({"reason": "title_input_unavailable"})
			return
		if _startup_ui.title_screen.stage == _startup_ui.title_screen.STAGE_SETTLED:
			_mark_boot_stage("title_settled")
		else:
			_startup_ui.title_screen.boot_settled.connect(_mark_boot_stage.bind("title_settled"), CONNECT_ONE_SHOT)
	else:
		_startup_ui.open_save_manager_startup(store, focus_slot)
		_startup_ui.hud.hide()
		if not _startup_ui.is_modal_open("save_manager_modal") or not _startup_ui.is_processing_input():
			_report_boot_failure({"reason": "selector_input_unavailable"})
			return
	_mark_boot_stage("title_mounted")
	_schedule_web_first_frame_notify()
	# Finish the opening animation before the first synchronous script load.
	var tree := get_tree()
	await tree.process_frame
	while _startup_active() and (
		RenderingServer.frame_post_draw.is_connected(_on_web_boot_frame_post_draw)
		or ((not staged_title) and IsleMotionScript.is_opening(_startup_ui.save_manager_modal))
	):
		await tree.process_frame
	if not _startup_active():
		return
	var warmup := load("res://scripts/isle/core/isle_boot_warmup.gd") as Script
	if warmup == null or not warmup.can_instantiate():
		_report_boot_failure({"reason": "warmup_load_failed"})
		return
	var pins: Array[Script] = []
	var warm_order: Array = warmup.WEB_FRAME_ORDER
	var warm_total: int = maxi(1, warm_order.size())
	_report_staged_progress(0.06, "加载核心模块", 0)
	var slice_budget_us: int = 45000
	var slice_t0: int = Time.get_ticks_usec()
	for idx in range(warm_order.size()):
		if _commit_startup_choice():
			pins.clear()
			return
		var path: String = String(warm_order[idx])
		if ResourceLoader.has_cached(path):
			continue
		var leaf := load(path) as Script
		if leaf == null or not leaf.can_instantiate():
			_report_boot_failure({"reason": "warmup_failed %s" % path.get_file()})
			return
		pins.append(leaf)
		_mark_boot_stage("leaf_%s" % path.get_file().get_basename())
		if Time.get_ticks_usec() - slice_t0 >= slice_budget_us:
			_report_staged_progress(0.06 + 0.36 * float(idx + 1) / float(warm_total), "加载核心模块", 0)
			if not await _next_startup_turn(tree) or _commit_startup_choice():
				pins.clear()
				return
			slice_t0 = Time.get_ticks_usec()
	_report_staged_progress(0.45, "初始化家园核心", 1)
	if not await _next_startup_turn(tree) or _commit_startup_choice():
		pins.clear()
		return
	_mark_boot_stage("leaves_loaded")
	_kernel_script = load("res://scripts/isle/core/isle_kernel.gd") as Script
	pins.clear()
	if _kernel_script == null or not _kernel_script.can_instantiate():
		_report_boot_failure({"reason": "kernel_load_failed"})
		return
	_mark_boot_stage("kernel_loaded")
	_report_staged_progress(0.54, "创建场景视口", 1)
	if not await _next_startup_turn(tree) or _commit_startup_choice():
		return
	if sub_viewport == null:
		_build_world_host()
	_startup_3d_paused = true
	_sync_sub_viewport_update_mode()
	_kill_upscaler_reveal_tween()
	upscaler_rect.hide()
	_mark_boot_stage("world_host_ready")
	_apply_saved_audio_settings()
	sync_viewport_aspect()
	_report_staged_progress(0.60, "读取存档与世界", 2)
	if not await _next_startup_turn(tree) or _commit_startup_choice():
		return
	var result := boot_isle_kernel(args, _isle_custom_save_root, _startup_ui)
	if result.get("preview_pending", false):
		_mark_boot_stage("preview_data_ready")
		_report_staged_progress(0.66, "搭建海湾地标", 2)
		if not await _next_startup_turn(tree) or _commit_startup_choice():
			return
		var visuals: Dictionary = isle_kernel.mount_scene_landmarks()
		_mark_boot_stage("preview_landmarks_ready")
		_report_staged_progress(0.71, "生成海湾与岸线", 2)
		if not await _next_startup_turn(tree) or _commit_startup_choice():
			return
		isle_kernel.prepare_startup_preview_scene(visuals)
		_mark_boot_stage("preview_scene_prepared")
		var stream_step := 0
		while _startup_active() and isle_kernel != null and is_instance_valid(isle_kernel) and isle_kernel.step_startup_preview_stream(14000):
			stream_step += 1
			_report_staged_progress(minf(0.79, 0.72 + float(stream_step) * 0.014), "生成海湾与岸线", 2)
			if not await _next_startup_turn(tree) or _commit_startup_choice():
				return
		if not _startup_active() or isle_kernel == null or not is_instance_valid(isle_kernel):
			return
		_startup_ui.save_create_new_slot_requested.disconnect(_choose_new_slot)
		_startup_ui.save_enter_slot_requested.disconnect(_choose_existing_slot)
		if _startup_ui.settings_quality_changed.is_connected(set_performance_tier):
			_startup_ui.settings_quality_changed.disconnect(set_performance_tier)
		if _startup_ui.settings_audio_changed.is_connected(apply_live_audio_levels):
			_startup_ui.settings_audio_changed.disconnect(apply_live_audio_levels)
		var do_web_shader_warm := OS.has_feature("web") and DisplayServer.get_name() != "headless"
		_mark_boot_stage("preview_stream_done")
		result = isle_kernel.finish_startup_preview(_startup_ui, visuals, true, do_web_shader_warm)
		_mark_boot_stage("preview_finished")
		_apply_saved_audio_settings()
		sync_viewport_aspect()
		if result.get("ok", false) and do_web_shader_warm:
			if not await _warm_startup_shaders_staged(tree):
				return
			_mark_boot_stage("warmup_shaders_done")
	if not result.get("ok", false):
		_startup_3d_paused = false
		_sync_sub_viewport_update_mode()
		_set_web_busy_status(false)
		_report_boot_failure(result)
		return
	_report_staged_progress(0.97, "显影像素场景", 3)
	_startup_3d_paused = false
	_sync_sub_viewport_update_mode()
	if OS.has_feature("web") and DisplayServer.get_name() != "headless":
		# Let the real 442x278 SubViewport render one complete, shader-warmed dock frame before reveal.
		if not await _next_startup_turn(tree) or _commit_startup_choice():
			return
	_reveal_upscaler_rect(true)
	if staged_title and _startup_ui != null and _startup_ui.is_title_screen_open():
		_startup_ui.title_screen.mark_world_vista_ready()
	_set_web_busy_status(false)
	_mark_boot_stage("preview_ready")


func _set_web_busy_status(active: bool, label: String = "", pct: int = -1) -> void:
	if not OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	if not active:
		JavaScriptBridge.eval("typeof window._mvSetBusyStatus === 'function' && window._mvSetBusyStatus(false)", true)
		return
	JavaScriptBridge.eval(
		"typeof window._mvSetBusyStatus === 'function' && window._mvSetBusyStatus(true, %s, %d)" % [JSON.stringify(label), pct],
		true
	)


func _report_staged_progress(frac: float, label: String = "", stage_idx: int = -1) -> void:
	if _startup_ui != null and is_instance_valid(_startup_ui) and _startup_ui.is_title_screen_open():
		if _startup_ui.title_screen != null and _startup_ui.title_screen.has_method("set_staged_boot_progress"):
			_startup_ui.title_screen.call("set_staged_boot_progress", frac, label, stage_idx)
	var pct_i := clampi(int(roundf(clampf(frac, 0.04, 0.98) * 100.0)), 1, 99)
	_set_web_busy_status(true, label if not label.is_empty() else "正在准备海湾", pct_i)


static func _aabb_intersects_frustum(planes: Array[Plane], aabb: AABB) -> bool:
	for pl in planes:
		var n := pl.normal
		var px := aabb.position.x if n.x > 0.0 else aabb.end.x
		var py := aabb.position.y if n.y > 0.0 else aabb.end.y
		var pz := aabb.position.z if n.z > 0.0 else aabb.end.z
		if pl.distance_to(Vector3(px, py, pz)) > 0.0:
			return false
	return true


static func _warmup_material_key(mat: Material) -> String:
	if mat == null:
		return "default"
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		if sm.shader == null:
			return ""
		return "shader:%d" % sm.shader.get_instance_id()
	if mat is StandardMaterial3D:
		var st := mat as StandardMaterial3D
		return "std:%d:%d:%d:%d:%d:%d:%d:%d" % [
			st.shading_mode, st.cull_mode, int(st.vertex_color_use_as_albedo),
			st.transparency, int(st.emission_enabled), int(st.albedo_texture != null),
			int(st.disable_fog), st.texture_filter
		]
	return "mat:%s:%d" % [mat.get_class(), mat.get_instance_id()]


static func _warmup_slice_tag(sl: Dictionary) -> String:
	var mat: Material = sl.get("mat") as Material
	var tag := "std"
	if mat is ShaderMaterial and (mat as ShaderMaterial).shader != null:
		tag = (mat as ShaderMaterial).shader.resource_path.get_file().get_basename()
	if tag.is_empty():
		tag = "inline"
	if bool(sl.get("inst", false)):
		tag += "_mm"
	if bool(sl.get("shadow_only", false)):
		tag += "_shadow"
	if bool(sl.get("omni", false)):
		tag += "_omni"
	return tag.replace("'", "")


static func _warmup_slice_weight(mat: Material) -> int:
	# Order: tiny shadow-caster first (primes Godot's shared default shadow shader on a cheap frame),
	# then heaviest shaders (meadow_grass / acnh_water / toon_palette) so trailing lightweight slices
	# absorb async GPU-process compilation before the real 442x278 SubViewport unpauses.
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		var rp := sm.shader.resource_path if sm.shader != null else ""
		if rp.ends_with("meadow_grass.gdshader"):
			return 20
		if rp.ends_with("acnh_water.gdshader"):
			return 30
		if rp.ends_with("toon_palette_opaque.gdshader") or rp.ends_with("toon_palette.gdshader"):
			return 40
		if rp.ends_with("voxel_character.gdshader"):
			return 45
		if rp.ends_with("weather_particle.gdshader"):
			return 50
		if rp.ends_with("outline_post.gdshader"):
			return 60
		return 55
	return 10


func _collect_startup_shader_slices() -> Array[Dictionary]:
	## Dynamically discovers every unique WebGL2 shader/material + instancing + shadow + OmniLight3D
	## combination that will be drawn on the first real 442x278 SubViewport frame (camera frustum
	## plus directional SHADOW_ORTHOGONAL bounding sphere) so the real first frame compiles 0 shaders.
	if sub_viewport == null or pixel_cam == null:
		return []
	var planes: Array[Plane] = pixel_cam.get_frustum()
	var sun_shadows_on: bool = (sun_light != null and sun_light.is_visible_in_tree() and sun_light.shadow_enabled)
	var sun_inv := Transform3D.IDENTITY
	var sun_center_l := Vector3.ZERO
	var sun_radius: float = 0.0
	if sun_shadows_on:
		var far_d := minf(pixel_cam.far, maxf(1.0, sun_light.directional_shadow_max_distance))
		var half_h := pixel_cam.size * 0.5
		var vp_aspect := float(maxi(1, sub_viewport.size.x)) / float(maxi(1, sub_viewport.size.y))
		var half_w := half_h * vp_aspect
		var center_w := pixel_cam.global_transform * Vector3(0.0, 0.0, -(pixel_cam.near + far_d) * 0.5)
		sun_radius = center_w.distance_to(pixel_cam.global_transform * Vector3(half_w, half_h, -far_d)) + 2.5
		sun_inv = sun_light.global_transform.affine_inverse()
		sun_center_l = sun_inv * center_w

	var active_omnis: Array[Dictionary] = []
	var air_node: Node = weather_system.get("air_mm_inst") as Node if (weather_system != null) else null
	var stack: Array[Node] = [sub_viewport]
	var geom_nodes: Array[GeometryInstance3D] = []
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Node3D and not (n as Node3D).visible:
			continue
		for ch in n.get_children():
			stack.append(ch)
		if n is OmniLight3D:
			var ol := n as OmniLight3D
			if ol.light_energy > 0.005 and ol.omni_range > 0.05:
				var r := ol.omni_range
				var oaabb := AABB(ol.global_position - Vector3(r, r, r), Vector3(r * 2.0, r * 2.0, r * 2.0))
				if _aabb_intersects_frustum(planes, oaabb):
					active_omnis.append({"pos": ol.global_position, "range": r, "aabb": oaabb})
		elif n is GeometryInstance3D:
			geom_nodes.append(n as GeometryInstance3D)

	var buckets := {}
	for gi in geom_nodes:
		var local_aabb := gi.get_aabb()
		var has_aabb := local_aabb.size != Vector3.ZERO
		var world_aabb := gi.global_transform * local_aabb if has_aabb else AABB(gi.global_position, Vector3.ZERO)
		if gi.extra_cull_margin > 0.0:
			world_aabb = world_aabb.grow(gi.extra_cull_margin)
		var is_air := (air_node != null and gi == air_node)
		var in_cam := (gi.extra_cull_margin >= 100.0) or is_air or (has_aabb and _aabb_intersects_frustum(planes, world_aabb))
		var in_shadow := false
		if sun_shadows_on and gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			if in_cam:
				in_shadow = true
			elif has_aabb:
				var la: AABB = sun_inv * world_aabb
				if la.end.x >= sun_center_l.x - sun_radius and la.position.x <= sun_center_l.x + sun_radius \
						and la.end.y >= sun_center_l.y - sun_radius and la.position.y <= sun_center_l.y + sun_radius \
						and la.end.z >= sun_center_l.z - sun_radius:
					in_shadow = true
		if not in_cam and not in_shadow:
			continue

		var is_mm := gi is MultiMeshInstance3D
		var mm_custom := false
		var mm_colors := false
		var mats: Array[Material] = []
		if gi.material_override != null:
			mats.append(gi.material_override)
		elif gi is MeshInstance3D:
			var mi := gi as MeshInstance3D
			if mi.mesh != null:
				for si in range(mi.mesh.get_surface_count()):
					mats.append(mi.get_active_material(si))
		elif is_mm:
			var mmi := gi as MultiMeshInstance3D
			if mmi.multimesh != null:
				if mmi.multimesh.instance_count <= 0 and not is_air:
					continue
				mm_custom = mmi.multimesh.use_custom_data
				mm_colors = mmi.multimesh.use_colors
				if mmi.multimesh.mesh != null:
					for si in range(mmi.multimesh.mesh.get_surface_count()):
						mats.append(mmi.multimesh.mesh.surface_get_material(si))
		if is_mm and gi.material_override != null:
			var mmi_ov := gi as MultiMeshInstance3D
			if mmi_ov.multimesh != null:
				mm_custom = mmi_ov.multimesh.use_custom_data
				mm_colors = mmi_ov.multimesh.use_colors

		var hits_omni := false
		if in_cam and not active_omnis.is_empty():
			for od in active_omnis:
				if (od["aabb"] as AABB).intersects(world_aabb):
					hits_omni = true
					break

		for m in mats:
			if m == null:
				continue
			var key := _warmup_material_key(m)
			if key.is_empty():
				continue
			if not buckets.has(key):
				buckets[key] = {
					"mat": m,
					"weight": _warmup_slice_weight(m),
					"in_cam": false,
					"reg": false,
					"inst": false,
					"inst_custom": false,
					"inst_colors": false,
					"sh_reg": false,
					"sh_inst": false,
					"omni_reg": false,
					"unlit_reg": false,
					"omni_inst": false,
					"unlit_inst": false,
				}
			var b: Dictionary = buckets[key]
			if in_cam:
				b["in_cam"] = true
				if is_mm:
					b["inst"] = true
					b["inst_custom"] = bool(b["inst_custom"]) or mm_custom
					b["inst_colors"] = bool(b["inst_colors"]) or mm_colors
					if hits_omni:
						b["omni_inst"] = true
					else:
						b["unlit_inst"] = true
				else:
					b["reg"] = true
					if hits_omni:
						b["omni_reg"] = true
					else:
						b["unlit_reg"] = true
			if in_shadow:
				if is_mm:
					b["sh_inst"] = true
					b["inst_custom"] = bool(b["inst_custom"]) or mm_custom
					b["inst_colors"] = bool(b["inst_colors"]) or mm_colors
				else:
					b["sh_reg"] = true

	var bucket_list: Array[Dictionary] = []
	for bk in buckets.keys():
		bucket_list.append(buckets[bk] as Dictionary)
	bucket_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["weight"]) < int(b["weight"])
	)

	var slices: Array[Dictionary] = []
	for b in bucket_list:
		var mat: Material = b["mat"] as Material
		var has_reg: bool = bool(b["reg"]) or bool(b["sh_reg"])
		var has_inst: bool = bool(b["inst"]) or bool(b["sh_inst"])
		if has_reg:
			var reg_shadow_only: bool = (not bool(b["reg"])) and bool(b["sh_reg"])
			if reg_shadow_only:
				slices.append({
					"mat": mat, "inst": false, "shadow": true, "shadow_only": true,
					"omni": false, "custom": false, "colors": false,
				})
			else:
				if bool(b["unlit_reg"]) or not bool(b["omni_reg"]):
					slices.append({
						"mat": mat, "inst": false, "shadow": bool(b["sh_reg"]), "shadow_only": false,
						"omni": false, "custom": false, "colors": false,
					})
				if bool(b["omni_reg"]):
					slices.append({
						"mat": mat, "inst": false, "shadow": bool(b["sh_reg"]) and not bool(b["unlit_reg"]), "shadow_only": false,
						"omni": true, "custom": false, "colors": false,
					})
		if has_inst:
			var inst_shadow_only: bool = (not bool(b["inst"])) and bool(b["sh_inst"])
			if inst_shadow_only:
				slices.append({
					"mat": mat, "inst": true, "shadow": true, "shadow_only": true,
					"omni": false, "custom": bool(b["inst_custom"]), "colors": bool(b["inst_colors"]),
				})
			else:
				if bool(b["unlit_inst"]) or not bool(b["omni_inst"]):
					slices.append({
						"mat": mat, "inst": true, "shadow": bool(b["sh_inst"]), "shadow_only": false,
						"omni": false, "custom": bool(b["inst_custom"]), "colors": bool(b["inst_colors"]),
					})
				if bool(b["omni_inst"]):
					slices.append({
						"mat": mat, "inst": true, "shadow": bool(b["sh_inst"]) and not bool(b["unlit_inst"]), "shadow_only": false,
						"omni": true, "custom": bool(b["inst_custom"]), "colors": bool(b["inst_colors"]),
					})
	return slices


func _warm_startup_shaders_staged(tree: SceneTree) -> bool:
	## Compiles every dock-vista WebGL2 shader variant ONE slice per browser frame on a tiny 4x4
	## SubViewport matching the exact dock lighting/shadow/OmniLight3D pipeline so slow ANGLE
	## D3D11/FXC backends never freeze the browser tab on the first real 442x278 frame.
	if isle_kernel == null or not is_instance_valid(isle_kernel):
		return false
	var slices := _collect_startup_shader_slices()
	_mark_boot_stage("warm_slices_collected")
	if slices.is_empty():
		return true

	var warm_vp := SubViewport.new()
	warm_vp.name = "StagedShaderWarmup"
	warm_vp.size = Vector2i(4, 4)
	warm_vp.own_world_3d = true
	warm_vp.msaa_3d = sub_viewport.msaa_3d if sub_viewport != null else Viewport.MSAA_DISABLED
	warm_vp.screen_space_aa = sub_viewport.screen_space_aa if sub_viewport != null else Viewport.SCREEN_SPACE_AA_DISABLED
	warm_vp.use_taa = sub_viewport.use_taa if sub_viewport != null else false
	warm_vp.use_debanding = sub_viewport.use_debanding if sub_viewport != null else false
	warm_vp.positional_shadow_atlas_size = sub_viewport.positional_shadow_atlas_size if sub_viewport != null else 0
	warm_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(warm_vp)

	var warm_cam := Camera3D.new()
	warm_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	warm_cam.size = 2.0
	warm_cam.near = 0.1
	warm_cam.far = 10.0
	warm_cam.position = Vector3(0.0, 0.0, 2.0)
	warm_vp.add_child(warm_cam)

	if world_env != null and world_env.environment != null:
		var we := WorldEnvironment.new()
		we.environment = world_env.environment.duplicate(false)
		warm_vp.add_child(we)
	if sun_light != null and sun_light.is_visible_in_tree():
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = sun_light.rotation_degrees
		sun.light_color = sun_light.light_color
		sun.light_energy = sun_light.light_energy
		sun.shadow_enabled = sun_light.shadow_enabled
		sun.directional_shadow_mode = sun_light.directional_shadow_mode
		sun.directional_shadow_max_distance = 8.0
		warm_vp.add_child(sun)
	var warm_omni := OmniLight3D.new()
	warm_omni.position = Vector3(0.0, 0.0, 0.8)
	warm_omni.omni_range = 3.0
	warm_omni.light_energy = 1.0
	warm_omni.shadow_enabled = false
	warm_omni.visible = false
	warm_vp.add_child(warm_omni)

	var quad := QuadMesh.new()
	quad.size = Vector2(0.8, 0.8)
	var mm_cache := {}
	var active_node: Node = null
	var ok := true
	for i in range(slices.size()):
		if active_node != null and is_instance_valid(active_node):
			if active_node.get_parent() == warm_vp:
				warm_vp.remove_child(active_node)
			active_node.free()
			active_node = null
		var sl: Dictionary = slices[i]
		var mat: Material = sl["mat"] as Material
		var shadow_mode := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if bool(sl["shadow_only"]):
			shadow_mode = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		elif bool(sl["shadow"]):
			shadow_mode = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		warm_omni.visible = bool(sl["omni"])
		if bool(sl["inst"]):
			var mm_key := "%d:%d" % [int(bool(sl["custom"])), int(bool(sl["colors"]))]
			var batch: MultiMesh
			if mm_cache.has(mm_key):
				batch = mm_cache[mm_key] as MultiMesh
			else:
				batch = MultiMesh.new()
				batch.transform_format = MultiMesh.TRANSFORM_3D
				batch.use_custom_data = bool(sl["custom"])
				batch.use_colors = bool(sl["colors"])
				batch.mesh = quad
				batch.instance_count = 1
				batch.set_instance_transform(0, Transform3D.IDENTITY)
				if batch.use_custom_data:
					batch.set_instance_custom_data(0, Color(0.5, 0.5, 0.5, 1.0))
				if batch.use_colors:
					batch.set_instance_color(0, Color(1.0, 1.0, 1.0, 1.0))
				mm_cache[mm_key] = batch
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = batch
			mmi.material_override = mat
			mmi.cast_shadow = shadow_mode
			mmi.position = Vector3(0.0, 0.0, 0.1)
			warm_vp.add_child(mmi)
			active_node = mmi
		else:
			var mi := MeshInstance3D.new()
			mi.mesh = quad
			mi.material_override = mat
			mi.cast_shadow = shadow_mode
			mi.position = Vector3(0.0, 0.0, 0.2)
			warm_vp.add_child(mi)
			active_node = mi
		warm_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		_mark_boot_stage("warm_%02d_%s" % [i, _warmup_slice_tag(sl)])
		var sh_lbl := "编译光影 (%d/%d)" % [i + 1, slices.size()]
		_report_staged_progress(0.80 + 0.15 * float(i + 1) / float(slices.size()), sh_lbl, 3)
		if not await _next_startup_turn(tree) or _commit_startup_choice():
			ok = false
			break
		# Give Chrome's GPU process one pure-2D breather frame after the heaviest shaders so
		# main-thread terminal animation & skip input stay responsive without blocking GL syncs.
		var w := _warmup_slice_weight(mat)
		if w == 20 or w == 30:
			if not await _next_startup_turn(tree) or _commit_startup_choice():
				ok = false
				break
	if active_node != null and is_instance_valid(active_node):
		if active_node.get_parent() == warm_vp:
			warm_vp.remove_child(active_node)
		active_node.free()
	if is_instance_valid(warm_vp):
		warm_vp.queue_free()
	return ok


func _kill_upscaler_reveal_tween() -> void:
	if _upscaler_reveal_tw != null and is_instance_valid(_upscaler_reveal_tw):
		_upscaler_reveal_tw.kill()
	_upscaler_reveal_tw = null


func _reveal_upscaler_rect(animate: bool = true) -> void:
	if upscaler_rect == null:
		return
	_kill_upscaler_reveal_tween()
	var was_hidden := not upscaler_rect.visible
	upscaler_rect.show()
	if (
		not animate
		or not was_hidden
		or not is_inside_tree()
		or DisplayServer.get_name() == "headless"
		or IsleMotionScript.is_reduced_motion()
	):
		upscaler_rect.modulate.a = 1.0
		return
	upscaler_rect.modulate.a = 0.0
	_upscaler_reveal_tw = create_tween()
	_upscaler_reveal_tw.tween_property(upscaler_rect, "modulate:a", 1.0, UPSCALER_REVEAL_DUR_S).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_upscaler_reveal_tw.tween_callback(func() -> void:
		_upscaler_reveal_tw = null
		if upscaler_rect != null:
			upscaler_rect.modulate.a = 1.0
	)


func _mark_boot_stage(stage: String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("performance.mark('mv:%s')" % stage, true)


func _startup_active() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and _startup_ui != null


func _next_startup_turn(tree: SceneTree) -> bool:
	await tree.process_frame
	if _choice_needs_draw and _startup_active():
		# Input precedes process_frame. Present the feedback before the next heavy step.
		_choice_needs_draw = false
		await tree.process_frame
	return _startup_active()


func _choose_new_slot() -> void:
	var target := ""
	if _startup_ui.is_modal_open("save_manager_modal"):
		target = _startup_ui.save_manager_modal.creation_target()
	_queue_startup_choice(create_and_boot_new_isle_slot.bind(_isle_custom_save_root, target))


func _choose_existing_slot(slot_id: String) -> void:
	_queue_startup_choice(_open_existing_slot.bind(slot_id))


func _queue_startup_choice(choice: Callable) -> void:
	var began := false
	if _startup_ui.is_modal_open("save_manager_modal"):
		began = _startup_ui.save_manager_modal.begin_slot_transition("cart_insert_enter")
	elif _startup_ui.is_title_screen_open():
		began = _startup_ui.title_screen.begin_transition()
	if began:
		_mark_boot_stage("selector_choice")
		_set_web_busy_status(true, "正在进入家园", -1)
		_choice_needs_draw = true
		_startup_choice = choice


func _open_existing_slot(slot_id: String) -> Dictionary:
	var st_ref: Variant = _startup_ui.get_startup_save_store() if (_startup_ui != null and _startup_ui.has_method("get_startup_save_store")) else null
	if st_ref != null and st_ref.has_method("is_slot_web_unconfirmed") and bool(st_ref.call("is_slot_web_unconfirmed", slot_id)):
		return {"ok": false, "reason": "slot_persist_unconfirmed"}
	if st_ref != null and not bool(st_ref.call("slot_exists", slot_id)):
		return {"ok": false, "reason": "slot_no_longer_exists"}
	return switch_isle_slot(slot_id)


func _commit_startup_choice() -> bool:
	if not _startup_choice.is_valid():
		return false
	var was_save_modal: bool = (_startup_ui != null and bool(_startup_ui.is_modal_open("save_manager_modal")))
	var was_title_screen: bool = (_startup_ui != null and not was_save_modal and bool(_startup_ui.is_title_screen_open()))
	var result: Dictionary = _startup_choice.call()
	_startup_choice = Callable()
	var ok := bool(result.get("ok", false))
	if ok and not bool(result.get("noop", false)):
		var sfx_sc := load("res://scripts/isle/ui/isle_frontend_sfx.gd")
		if sfx_sc != null:
			if was_save_modal:
				sfx_sc.play_frontend_sfx("cart_insert_enter", self)
			elif was_title_screen:
				sfx_sc.play_frontend_sfx("title_depart", self)
	if _startup_ui == null:
		if not ok:
			_set_web_busy_status(false)
			ValleyPocketUiTheme.play_sfx("cancel", self)
		return true
	if not ok:
		_set_web_busy_status(false)
	if _startup_ui.is_modal_open("save_manager_modal"):
		_startup_ui.save_manager_modal.finish_slot_transition(result)
	elif _startup_ui.is_title_screen_open():
		_startup_ui.title_screen.finish_transition(result)
	elif not ok:
		ValleyPocketUiTheme.play_sfx("cancel", self)
	return false


func _build_world_host() -> void:
	catalog = ValleyCatalog.new()
	catalog.load_all()

	_build_viewport_pipeline()
	_build_environment_and_lights()
	_build_shared_ground_material_only()

	scene_loader = ValleySceneLoader.new()
	scene_loader.setup(catalog)
	sub_viewport.add_child(scene_loader)

	weather_system = ValleyWeatherSystem.new()
	weather_system.setup()
	sub_viewport.add_child(weather_system)

	nature = load("res://scripts/valley_nature.gd").new()
	sub_viewport.add_child(nature)
	nature.setup(self)
	_ambient_bgm_delay_s = 45.0
	_ambient_bgm_mounted = false


func _ensure_ambient_bgm_mounted() -> void:
	if _ambient_bgm_mounted or sub_viewport == null or not is_instance_valid(sub_viewport):
		return
	_ambient_bgm_mounted = true
	ambient_bgm = load("res://scripts/valley_midi_sequencer.gd").new()
	ambient_bgm.name = "ValleyAmbientBgm"
	sub_viewport.add_child(ambient_bgm)
	ambient_bgm.setup_ambient_director(self)
	# Preserve the exact 90-180s first-track silence budget after the 45s deferred mount.
	ambient_bgm.ambient_countdown_sec = maxf(45.0, float(ambient_bgm.ambient_countdown_sec) - 45.0)


func _report_boot_failure(result: Dictionary) -> void:
	if RenderingServer.frame_post_draw.is_connected(_on_web_boot_frame_post_draw):
		RenderingServer.frame_post_draw.disconnect(_on_web_boot_frame_post_draw)
	var reason := String(result.get("reason", "invalid_boot_result"))
	push_error("IsleKernel boot failed: %s" % reason)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window._mvBootFailed(%s)" % JSON.stringify(reason), true)
	elif DisplayServer.get_name() != "headless":
		_show_parchment_dialog("家园启动失败，%s" % reason, "重试", "", get_tree().reload_current_scene)


func _schedule_web_first_frame_notify() -> void:
	if not OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	_web_first_frame_ticks = 0
	if not RenderingServer.frame_post_draw.is_connected(_on_web_boot_frame_post_draw):
		RenderingServer.frame_post_draw.connect(_on_web_boot_frame_post_draw)


func _on_web_boot_frame_post_draw() -> void:
	_web_first_frame_ticks += 1
	if _web_first_frame_ticks < 2:
		return
	if RenderingServer.frame_post_draw.is_connected(_on_web_boot_frame_post_draw):
		RenderingServer.frame_post_draw.disconnect(_on_web_boot_frame_post_draw)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window._mvNotifyFirstFrame()", true)
		JavaScriptBridge.eval("window._mvNotifyInputReady()", true)


func _should_open_startup_save_select(u_args: PackedStringArray) -> bool:
	for ua in u_args:
		if ua == "--isle-save-select":
			return true
	return false


func _should_open_startup_title(u_args: PackedStringArray) -> bool:
	for ua in u_args:
		if ua == "--isle-save-select":
			return false
		if ua == "--isle-title":
			return true
	var engine_args := OS.get_cmdline_args()
	for ea in engine_args:
		if ea == "-s" or ea == "--script" or ea.begins_with("--script="):
			return false
	for ua in u_args:
		if ua in ["--volatile-world", "--isle-skip-onboarding", "--no-startup-save-select", "--isle-from-save-select"] \
				or ua.begins_with("--isle-slot=") or ua.begins_with("--isle-layout="):
			return false
	return true


func _extract_reusable_isle_args(u_args: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for ua in u_args:
		if ua in ["--no-resident-gateway", "--free-wardrobe", "--dev-mode", "--harbor-offline"] \
				or ua.begins_with("--resident-port=") \
				or ua.begins_with("--resident-ws=") \
				or ua.begins_with("--harbor-url=") \
				or ua.begins_with("--isle-sim-utc=") \
				or ua.begins_with("--isle-hemi="):
			out.append(ua)
	return out


func _reset_host_state_for_isle_boot() -> void:
	indoor_lighting_override = false
	indoor_has_open_window = true
	indoor_ceiling_light_on = true
	_last_indoor_sun_vis = -2.0
	lake_mountain_shadow_active = false
	last_lake_shadow_vec = Vector4(0.0, 1.0, 0.0, 0.0)
	RenderingServer.global_shader_parameter_set("mv_lake_shadow", last_lake_shadow_vec)
	pixel_scale_override = 0
	cam_zoom_scale = 1.0
	_free_cam_zoom_factor = 1.0
	is_mouse_peeking = false
	mouse_peek_button = 0
	cam_latched_yaw_offset_deg = 0.0
	cam_drag_yaw_offset_deg = 0.0
	cam_current_yaw_offset_deg = 0.0
	cam_yaw_deg = cam_base_yaw_deg
	if scene_loader != null:
		scene_loader.reset_mirror_state()
	if catalog != null:
		catalog.clear_indoor_daylight_field()
		if catalog.has_method("set_indoor_room_lighting_state"):
			catalog.call("set_indoor_room_lighting_state", false, true, true)
		if catalog.has_method("set_indoor_sun_vis"):
			catalog.call("set_indoor_sun_vis", -1.0)


func boot_isle_kernel(p_args: PackedStringArray, p_custom_save_root: String = "", startup_ui: CanvasLayer = null) -> Dictionary:
	if _startup_ui != null and startup_ui == null:
		remove_child(_startup_ui)
		_startup_ui.queue_free()
		_startup_ui = null
		_startup_3d_paused = false
		if sub_viewport != null:
			_sync_sub_viewport_update_mode()
			_reveal_upscaler_rect(false)
	if sub_viewport == null:
		_build_world_host()
		_apply_saved_audio_settings()
		sync_viewport_aspect()
	if not p_custom_save_root.is_empty():
		_isle_custom_save_root = p_custom_save_root
	if isle_kernel != null and is_instance_valid(isle_kernel):
		var old_k := isle_kernel
		isle_kernel = null
		if old_k.get_parent() == self:
			# Removing from tree triggers _exit_tree() -> idempotent shutdown_kernel() once.
			remove_child(old_k)
		elif old_k.has_method("shutdown_kernel"):
			old_k.call("shutdown_kernel")
		old_k.name = "IsleKernelClosing"
		old_k.queue_free()
	_reset_host_state_for_isle_boot()
	if _kernel_script == null:
		var warmup_sc = load("res://scripts/isle/core/isle_boot_warmup.gd")
		var pins: Array = warmup_sc.prewarm_web_order() if OS.has_feature("web") else warmup_sc.prewarm_leaf_first()
		_kernel_script = load("res://scripts/isle/core/isle_kernel.gd") as Script
		pins.clear()
	if _kernel_script == null or not _kernel_script.can_instantiate():
		return {"ok": false, "reason": "kernel_load_failed"}
	isle_kernel = _kernel_script.new()
	isle_kernel.name = "IsleKernel"
	add_child(isle_kernel)
	var boot_res: Variant = isle_kernel.call("boot", self, p_args, _isle_custom_save_root, startup_ui)
	sync_viewport_aspect()
	return boot_res as Dictionary if (boot_res is Dictionary) else {"ok": false, "reason": "invalid_boot_result"}


func open_isle_startup_save_select(focus_slot_id: String = "", p_custom_save_root: String = "") -> Dictionary:
	_booted_with_title = false
	var args := _isle_base_args.duplicate()
	args.append("--isle-save-select")
	if not focus_slot_id.is_empty():
		args.append("--isle-focus-slot=%s" % focus_slot_id)
	return boot_isle_kernel(args, p_custom_save_root if not p_custom_save_root.is_empty() else _isle_custom_save_root)


func open_isle_startup_title(focus_slot_id: String = "", p_custom_save_root: String = "", skip_boot: bool = false) -> Dictionary:
	_booted_with_title = true
	var args := _isle_base_args.duplicate()
	args.append("--isle-title")
	if skip_boot:
		args.append("--isle-title-skip-boot")
	if not focus_slot_id.is_empty():
		args.append("--isle-focus-slot=%s" % focus_slot_id)
	return boot_isle_kernel(args, p_custom_save_root if not p_custom_save_root.is_empty() else _isle_custom_save_root)


func switch_isle_slot(slot_id: String, extra_args: PackedStringArray = PackedStringArray(), p_custom_save_root: String = "") -> Dictionary:
	var args := _isle_base_args.duplicate()
	args.append("--isle-slot=%s" % slot_id)
	for ea in extra_args:
		if not (ea in args):
			args.append(ea)
	var result := boot_isle_kernel(args, p_custom_save_root if not p_custom_save_root.is_empty() else _isle_custom_save_root)
	if not result.get("ok", false):
		_set_web_busy_status(false)
		var reason := String(result.get("reason", "invalid_boot_result"))
		if result.has("module"):
			reason += " (%s)" % result.module
		push_warning("Slot boot failed slot=%s reason=%s" % [slot_id, reason])
		if _booted_with_title:
			var rec_t := open_isle_startup_title(slot_id, "", true)
			if rec_t.get("ok", false):
				var ts = isle_kernel.ui_root.title_screen
				var pre_slots: Array[Dictionary] = []
				if ts != null and ts.slots is Array:
					pre_slots = ts.slots
				isle_kernel.ui_root.open_save_manager_startup(isle_kernel.save_store, slot_id, pre_slots, true, "slots")
				isle_kernel.ui_root.save_manager_modal.set_feedback("打开家园失败，%s" % reason, true)
			else:
				_report_boot_failure(rec_t)
		else:
			var recovery := open_isle_startup_save_select(slot_id)
			if recovery.get("ok", false):
				isle_kernel.ui_root.save_manager_modal.set_feedback("打开家园失败，%s" % reason, true)
			else:
				_report_boot_failure(recovery)
	else:
		if OS.has_feature("web") and DisplayServer.get_name() != "headless":
			RenderingServer.frame_post_draw.connect(func() -> void:
				_set_web_busy_status(false)
				_mark_boot_stage("slot_frame_ready")
			, CONNECT_ONE_SHOT)
		else:
			_mark_boot_stage("slot_frame_ready")
		_mark_boot_stage("slot_ready")
	return result


func create_and_boot_new_isle_slot(p_custom_save_root: String = "", requested_slot: String = "") -> Dictionary:
	var eff_root := p_custom_save_root if not p_custom_save_root.is_empty() else _isle_custom_save_root
	var save_sc := load("res://scripts/isle/core/isle_save.gd")
	var store = save_sc.new(eff_root) if not eff_root.is_empty() else save_sc.new()
	var new_slot: String = requested_slot.strip_edges().to_lower()
	if new_slot.is_empty():
		new_slot = String(store.call("alloc_new_slot_id", "homestead"))
	elif new_slot not in save_sc.FIXED_SLOT_IDS or bool(store.call("slot_exists", new_slot)):
		return {"ok": false, "reason": "slot_unavailable"}
	if new_slot.is_empty():
		return {"ok": false, "reason": "all_save_slots_full"}
	var fresh_seed := maxi(100000, (int(Time.get_unix_time_from_system()) % 2000000000) + int(Time.get_ticks_usec() % 9973))
	var extra := PackedStringArray(["--isle-from-save-select", "--isle-seed=%d" % fresh_seed])
	return switch_isle_slot(new_slot, extra, eff_root)


func uses_forward_plus() -> bool:
	if RenderingServer.get_rendering_device() == null:
		return false
	if RenderingServer.has_method("get_current_rendering_method"):
		return RenderingServer.call("get_current_rendering_method") == "forward_plus"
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
	get_viewport().size_changed.connect(sync_viewport_aspect)
	get_tree().root.dpi_changed.connect(_on_window_dpi_changed)


func _build_environment_and_lights() -> void:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#221A17")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_color = Color("#6E7B90")
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = uses_forward_plus()
	env.glow_intensity = 0.22
	env.glow_strength = 0.65
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.25

	world_env = WorldEnvironment.new()
	world_env.environment = env
	set_world_ambient_energy(_ambient_energy)
	sub_viewport.add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun_light.light_color = Color("#FFF4EA")
	sun_light.light_energy = 1.04
	sun_light.shadow_enabled = _use_sun_shadows()
	sun_light.shadow_bias = 0.024
	sun_light.shadow_normal_bias = 0.92
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun_light.directional_shadow_max_distance = 68.0
	sub_viewport.add_child(sun_light)


static var _cached_meadow_noise_lut: ImageTexture = null

static func _lut_build_grid(period: int, seed_off: int) -> PackedFloat32Array:
	var grid := PackedFloat32Array()
	grid.resize(period * period)
	var idx: int = 0
	for iy in range(period):
		var y_base: int = ((iy & 255) + seed_off * 977) * 668265263
		for ix in range(period):
			var x_base: int = ((ix & 255) + seed_off * 131) * 374761393
			var n: int = (x_base + y_base) & 0x7FFFFFFF
			n = ((n ^ (n >> 13)) * 1274126177) & 0x7FFFFFFF
			grid[idx] = float((n ^ (n >> 16)) & 0xFFFF) / 65535.0
			idx += 1
	return grid


static func _build_meadow_noise_lut() -> ImageTexture:
	if _cached_meadow_noise_lut != null:
		return _cached_meadow_noise_lut
	# Fast periodic LUT (~2ms, zero disk I/O): evaluate all 5 periodic value-noise octaves
	# on a 66x66 wrapped grid (Nyquist 32 > max period 22) using precomputed flat hash tables,
	# then upscale 4x in C++ via cubic interpolation and crop the seamless 256x256 interior.
	var g5: PackedFloat32Array = _lut_build_grid(5, 1)
	var g10: PackedFloat32Array = _lut_build_grid(10, 2)
	var g22: PackedFloat32Array = _lut_build_grid(22, 3)
	var g9: PackedFloat32Array = _lut_build_grid(9, 4)
	var g18: PackedFloat32Array = _lut_build_grid(18, 5)

	const BASE_SZ: int = 64
	const PAD_SZ: int = 66
	var inv_base: float = 1.0 / float(BASE_SZ)
	var bytes := PackedByteArray()
	bytes.resize(PAD_SZ * PAD_SZ * 4)
	var idx: int = 0
	for py_i in range(-1, BASE_SZ + 1):
		var uy: float = fposmod(float(py_i) * inv_base, 1.0)
		var y5_f: float = uy * 5.0
		var y5_0: int = int(y5_f) % 5
		var y5_1: int = (y5_0 + 1) % 5
		var fy5: float = y5_f - floorf(y5_f)
		fy5 = fy5 * fy5 * (3.0 - 2.0 * fy5)
		var r5_0: int = y5_0 * 5
		var r5_1: int = y5_1 * 5

		var y10_f: float = uy * 10.0
		var y10_0: int = int(y10_f) % 10
		var y10_1: int = (y10_0 + 1) % 10
		var fy10: float = y10_f - floorf(y10_f)
		fy10 = fy10 * fy10 * (3.0 - 2.0 * fy10)
		var r10_0: int = y10_0 * 10
		var r10_1: int = y10_1 * 10

		var y22_f: float = uy * 22.0
		var y22_0: int = int(y22_f) % 22
		var y22_1: int = (y22_0 + 1) % 22
		var fy22: float = y22_f - floorf(y22_f)
		fy22 = fy22 * fy22 * (3.0 - 2.0 * fy22)
		var r22_0: int = y22_0 * 22
		var r22_1: int = y22_1 * 22

		var y9_f: float = uy * 9.0
		var y9_0: int = int(y9_f) % 9
		var y9_1: int = (y9_0 + 1) % 9
		var fy9: float = y9_f - floorf(y9_f)
		fy9 = fy9 * fy9 * (3.0 - 2.0 * fy9)
		var r9_0: int = y9_0 * 9
		var r9_1: int = y9_1 * 9

		var y18_f: float = uy * 18.0
		var y18_0: int = int(y18_f) % 18
		var y18_1: int = (y18_0 + 1) % 18
		var fy18: float = y18_f - floorf(y18_f)
		fy18 = fy18 * fy18 * (3.0 - 2.0 * fy18)
		var r18_0: int = y18_0 * 18
		var r18_1: int = y18_1 * 18

		for px_i in range(-1, BASE_SZ + 1):
			var ux: float = fposmod(float(px_i) * inv_base, 1.0)
			var x5_f: float = ux * 5.0
			var x5_0: int = int(x5_f) % 5
			var x5_1: int = (x5_0 + 1) % 5
			var fx5: float = x5_f - floorf(x5_f)
			fx5 = fx5 * fx5 * (3.0 - 2.0 * fx5)
			var v5: float = lerpf(lerpf(g5[r5_0 + x5_0], g5[r5_0 + x5_1], fx5), lerpf(g5[r5_1 + x5_0], g5[r5_1 + x5_1], fx5), fy5)

			var x10_f: float = ux * 10.0
			var x10_0: int = int(x10_f) % 10
			var x10_1: int = (x10_0 + 1) % 10
			var fx10: float = x10_f - floorf(x10_f)
			fx10 = fx10 * fx10 * (3.0 - 2.0 * fx10)
			var v10: float = lerpf(lerpf(g10[r10_0 + x10_0], g10[r10_0 + x10_1], fx10), lerpf(g10[r10_1 + x10_0], g10[r10_1 + x10_1], fx10), fy10)

			var x22_f: float = ux * 22.0
			var x22_0: int = int(x22_f) % 22
			var x22_1: int = (x22_0 + 1) % 22
			var fx22: float = x22_f - floorf(x22_f)
			fx22 = fx22 * fx22 * (3.0 - 2.0 * fx22)
			var v22: float = lerpf(lerpf(g22[r22_0 + x22_0], g22[r22_0 + x22_1], fx22), lerpf(g22[r22_1 + x22_0], g22[r22_1 + x22_1], fx22), fy22)

			var x9_f: float = ux * 9.0
			var x9_0: int = int(x9_f) % 9
			var x9_1: int = (x9_0 + 1) % 9
			var fx9: float = x9_f - floorf(x9_f)
			fx9 = fx9 * fx9 * (3.0 - 2.0 * fx9)
			var v9: float = lerpf(lerpf(g9[r9_0 + x9_0], g9[r9_0 + x9_1], fx9), lerpf(g9[r9_1 + x9_0], g9[r9_1 + x9_1], fx9), fy9)

			var x18_f: float = ux * 18.0
			var x18_0: int = int(x18_f) % 18
			var x18_1: int = (x18_0 + 1) % 18
			var fx18: float = x18_f - floorf(x18_f)
			fx18 = fx18 * fx18 * (3.0 - 2.0 * fx18)
			var v18: float = lerpf(lerpf(g18[r18_0 + x18_0], g18[r18_0 + x18_1], fx18), lerpf(g18[r18_1 + x18_0], g18[r18_1 + x18_1], fx18), fy18)

			bytes[idx] = clampi(int(roundf((0.67 * v5 + 0.33 * v10) * 255.0)), 0, 255)
			bytes[idx + 1] = clampi(int(roundf(v22 * 255.0)), 0, 255)
			bytes[idx + 2] = clampi(int(roundf((0.67 * v9 + 0.33 * v18) * 255.0)), 0, 255)
			bytes[idx + 3] = 255
			idx += 4

	var pad_img: Image = Image.create_from_data(PAD_SZ, PAD_SZ, false, Image.FORMAT_RGBA8, bytes)
	pad_img.resize(PAD_SZ * 4, PAD_SZ * 4, Image.INTERPOLATE_CUBIC)
	var img: Image = pad_img.get_region(Rect2i(4, 4, 256, 256))
	_cached_meadow_noise_lut = ImageTexture.create_from_image(img)
	return _cached_meadow_noise_lut


func _build_shared_ground_material_only() -> void:
	mat_ground_shared = ShaderMaterial.new()
	mat_ground_shared.shader = load("res://shaders/meadow_grass.gdshader")
	mat_ground_shared.set_shader_parameter("stable_ground", OS.has_feature("android"))
	mat_ground_shared.set_shader_parameter("meadow_noise_lut", _build_meadow_noise_lut())
	mat_ground_shared.set_shader_parameter("has_noise_lut", true)


func _detect_dev_mode_flags(args: PackedStringArray) -> void:
	_dev_mode_explicit = false
	var env_dev: String = OS.get_environment("MAI_VALLEY_DEV_MODE").strip_edges().to_lower()
	if env_dev in ["1", "true", "yes"]:
		_dev_mode_explicit = true
	for arg in args:
		if arg == "--dev-mode" or arg == "--director-rpc":
			_dev_mode_explicit = true
			break


func _is_dev_mode_active() -> bool:
	return _dev_mode_explicit


func _apply_saved_audio_settings() -> void:
	ValleyPocketUiTheme.ensure_audio_buses()
	var amb_muted: bool = false
	var sfx_m: bool = false
	var amb_lv: String = "medium"
	var sfx_lv: String = "medium"
	var saved_tier: String = performance_tier
	if FileAccess.file_exists("user://audio_settings.json"):
		var jp := JSON.new()
		if jp.parse(FileAccess.get_file_as_string("user://audio_settings.json")) == OK and jp.data is Dictionary:
			var d := jp.data as Dictionary
			amb_muted = bool(d.get("ambience_muted", false))
			sfx_m = bool(d.get("sfx_muted", false))
			amb_lv = "off" if amb_muted else String(d.get("ambience_volume", amb_lv)).strip_edges().to_lower()
			sfx_lv = "off" if sfx_m else String(d.get("sfx_volume", sfx_lv)).strip_edges().to_lower()
			var qm := String(d.get("quality_mode", "")).strip_edges().to_lower()
			if qm in ["quality", "turbo"]:
				saved_tier = qm
			if d.has("reduced_motion"):
				IsleMotionScript.reduced_motion = bool(d.get("reduced_motion", false))
	apply_live_audio_levels("off" if amb_muted else amb_lv, "off" if sfx_m else sfx_lv)
	if saved_tier in ["quality", "turbo"]:
		set_performance_tier(saved_tier)


func apply_live_audio_levels(amb_lv: String, sfx_lv: String) -> void:
	var clean_amb := amb_lv.strip_edges().to_lower()
	var clean_sfx := sfx_lv.strip_edges().to_lower()
	if nature != null:
		nature.muted = (clean_amb == "off")
	ValleyPocketUiTheme.sfx_muted = (clean_sfx == "off")
	ValleyPocketUiTheme.apply_bus_volume_levels(clean_amb, clean_sfx)


class _MillenniumNoticeOverlay extends Control:
	const M = IsleMillenniumThemeScript
	const Key = IsleMillenniumButtonScript
	const MORPH_DUR_S: float = 0.12

	var is_open: bool = true
	var _is_closing: bool = false
	var _message: String = ""
	var _ok_label: String = ""
	var _cancel_label: String = ""
	var _has_distinct_cancel: bool = false
	var _on_ok_cb: Callable = Callable()
	var _on_dismiss_cb: Callable = Callable()
	var _panel_r: Rect2 = Rect2()
	var _lcd_r: Rect2 = Rect2()
	var _is_compact: bool = false
	var _panel_h_draw: float = 0.0
	var _morph_from_h: float = 0.0
	var _morph_t: float = 1.0
	var _btn_cancel: Button = null
	var _btn_ok: Button = null
	var _close_btn: Button = null

	static func _normalize_cancel_label(raw_cancel: String) -> String:
		var clean := raw_cancel.strip_edges()
		if clean.is_empty() or clean == "取消":
			return ""
		return clean

	func setup_dialog(
		p_message: String,
		p_ok_label: String,
		p_cancel_label: String,
		p_on_ok: Callable,
		p_on_dismiss: Callable
	) -> void:
		if size.x < 32.0 or size.y < 32.0:
			set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		z_index = 95
		set_process(false)

		_close_btn = Key.new("close", "关闭", "normal", Vector2(26.0, 24.0), true)
		_close_btn.pressed.connect(func() -> void:
			request_dismiss(false, false)
		)
		add_child(_close_btn)

		_btn_cancel = Key.new("chevron_left", "", "normal", Vector2(104.0, 28.0), false, "")
		_btn_cancel.visible = false
		_btn_cancel.pressed.connect(func() -> void:
			request_dismiss(false, false)
		)
		add_child(_btn_cancel)

		_btn_ok = Key.new("check", p_ok_label, "coral", Vector2(108.0, 28.0), false, p_ok_label)
		_btn_ok.pressed.connect(func() -> void:
			request_dismiss(true, false)
		)
		add_child(_btn_ok)

		if not resized.is_connected(_layout):
			resized.connect(_layout)
		_apply_dialog_payload(p_message, p_ok_label, p_cancel_label, p_on_ok, p_on_dismiss, false)

	func update_dialog(
		p_message: String,
		p_ok_label: String,
		p_cancel_label: String,
		p_on_ok: Callable,
		p_on_dismiss: Callable
	) -> void:
		var was_visible_open := visible and not _is_closing and _panel_h_draw > 0.0
		if _is_closing:
			IsleMotionScript.cancel_motion(self, true, false)
			visible = true
			modulate.a = 1.0
			position.y = 0.0
		is_open = true
		_is_closing = false
		_apply_dialog_payload(p_message, p_ok_label, p_cancel_label, p_on_ok, p_on_dismiss, was_visible_open)

	func _apply_dialog_payload(
		p_message: String,
		p_ok_label: String,
		p_cancel_label: String,
		p_on_ok: Callable,
		p_on_dismiss: Callable,
		allow_height_morph: bool
	) -> void:
		var prev_h := _panel_h_draw
		_message = p_message
		_ok_label = p_ok_label if not p_ok_label.strip_edges().is_empty() else "知道了"
		_cancel_label = _normalize_cancel_label(p_cancel_label)
		_has_distinct_cancel = not _cancel_label.is_empty()
		_on_ok_cb = p_on_ok
		_on_dismiss_cb = p_on_dismiss
		if _btn_ok != null:
			_btn_ok.text = _ok_label
			_btn_ok.tooltip_text = ""
			_btn_ok.queue_redraw()
		if _btn_cancel != null:
			_btn_cancel.visible = _has_distinct_cancel
			_btn_cancel.text = _cancel_label
			_btn_cancel.tooltip_text = ""
			_btn_cancel.queue_redraw()
		if allow_height_morph and prev_h > 0.0 and DisplayServer.get_name() != "headless" and not IsleMotionScript.is_reduced_motion():
			_morph_from_h = prev_h
			_morph_t = 0.0
			set_process(true)
		else:
			_morph_t = 1.0
			set_process(false)
		_layout()
		if absf(_panel_r.size.y - prev_h) <= 1.0:
			_morph_t = 1.0
			set_process(false)

	func _process(delta: float) -> void:
		if not visible or _is_closing or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
			_morph_t = 1.0
			set_process(false)
			_layout()
			return
		_morph_t = minf(1.0, _morph_t + maxf(delta, 0.0) / MORPH_DUR_S)
		_layout()
		if _morph_t >= 1.0:
			set_process(false)

	func request_dismiss(run_ok: bool = false, via_keyboard: bool = false) -> void:
		if _is_closing:
			return
		_is_closing = true
		is_open = false
		set_process(false)
		var ok_cb := _on_ok_cb
		var dis_cb := _on_dismiss_cb
		ValleyPocketUiTheme.play_sfx("confirm" if run_ok else "close", self)
		var use_immediate := (
			run_ok
			or via_keyboard
			or DisplayServer.get_name() == "headless"
			or IsleMotionScript.is_reduced_motion()
			or IsleMotionScript.force_immediate_close
			or not is_inside_tree()
		)
		if use_immediate:
			IsleMotionScript.cancel_motion(self, true, false)
			visible = false
			modulate.a = 1.0
			if dis_cb.is_valid():
				dis_cb.call()
			if run_ok and ok_cb.is_valid():
				ok_cb.call()
			return
		IsleMotionScript.animate_modal_close(self, func() -> void:
			if not _is_closing:
				return
			if dis_cb.is_valid():
				dis_cb.call()
		)

	func _gui_input(event: InputEvent) -> void:
		if not visible or _is_closing:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and not mb.canceled:
				if mb.button_index == MOUSE_BUTTON_LEFT and not _panel_r.has_point(mb.position):
					if not _has_distinct_cancel:
						request_dismiss(false, false)
					accept_event()
				elif mb.button_index == MOUSE_BUTTON_RIGHT and not _has_distinct_cancel:
					request_dismiss(false, false)
					accept_event()

	func _input(event: InputEvent) -> void:
		if not visible or not is_open or _is_closing or not (event is InputEventKey):
			return
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		if ke.keycode == KEY_ESCAPE:
			request_dismiss(false, true)
			var vp_e := get_viewport()
			if vp_e != null:
				vp_e.set_input_as_handled()
		elif ke.keycode in [KEY_ENTER, KEY_KP_ENTER]:
			var cancel_focused := _has_distinct_cancel and _btn_cancel != null and _btn_cancel.visible and _btn_cancel.has_focus()
			request_dismiss(not cancel_focused, true)
			var vp_ok := get_viewport()
			if vp_ok != null:
				vp_ok.set_input_as_handled()

	func _layout() -> void:
		var vp := size
		if vp.x < 32.0 or vp.y < 32.0:
			if get_viewport() != null:
				vp = get_viewport_rect().size
		if vp.x < 32.0 or vp.y < 32.0:
			return
		_is_compact = M.is_short_ui(vp)
		var pad := M.SP_12 if _is_compact else M.SP_16
		var pw := minf(vp.x - 24.0, 356.0 if not _is_compact else 320.0)
		var top_pad := 8.0 if _is_compact else 10.0
		var csz := Vector2(26.0, 24.0)
		var btn_h := M.H_KEY_SM if _is_compact else M.H_KEY_MD
		var wrap_w := maxf(60.0, pw - pad * 2.0 - 24.0)
		var lines := M.wrap_text_px(_message, wrap_w, 12) if not _message.is_empty() else PackedStringArray([""])
		var needed_lcd_h := maxf(52.0 if _is_compact else 58.0, float(maxi(1, lines.size())) * 18.0 + 20.0)
		var target_ph := clampf(top_pad + csz.y + 6.0 + needed_lcd_h + M.SP_8 + btn_h + pad, 136.0 if _is_compact else 148.0, maxf(120.0, vp.y - 24.0))
		var ph := target_ph
		if _morph_t < 0.999 and _morph_from_h > 0.0 and not IsleMotionScript.is_reduced_motion():
			ph = roundf(lerpf(_morph_from_h, target_ph, IsleMotionScript.ease_out_ui(_morph_t)))
		_panel_h_draw = ph
		_panel_r = Rect2(((vp - Vector2(pw, ph)) * 0.5).round(), Vector2(roundf(pw), roundf(ph)))

		if _close_btn != null:
			_close_btn.set_key_size(csz)
			_close_btn.position = Vector2(roundf(_panel_r.end.x - pad - csz.x), roundf(_panel_r.position.y + top_pad))

		var foot_y := roundf(_panel_r.end.y - pad - btn_h)
		var lcd_y := roundf(_panel_r.position.y + top_pad + csz.y + 6.0)
		var lcd_h := maxf(40.0, foot_y - M.SP_8 - lcd_y)
		_lcd_r = Rect2(roundf(_panel_r.position.x + pad), lcd_y, roundf(_panel_r.size.x - pad * 2.0), lcd_h)

		if _has_distinct_cancel and _btn_cancel != null and _btn_ok != null:
			var bw := minf(112.0, floorf((_lcd_r.size.x - M.SP_8) * 0.5))
			_btn_cancel.set_key_size(Vector2(bw, btn_h))
			_btn_ok.set_key_size(Vector2(bw, btn_h))
			var total_bw := bw * 2.0 + M.SP_8
			var start_x := roundf(_panel_r.position.x + (_panel_r.size.x - total_bw) * 0.5)
			_btn_cancel.position = Vector2(start_x, foot_y)
			_btn_ok.position = Vector2(start_x + bw + M.SP_8, foot_y)
		elif _btn_ok != null:
			var ok_w := minf(116.0, _lcd_r.size.x)
			_btn_ok.set_key_size(Vector2(ok_w, btn_h))
			_btn_ok.position = Vector2(roundf(_panel_r.position.x + (_panel_r.size.x - ok_w) * 0.5), foot_y)
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size if size.x >= 32.0 else Vector2(660.0, 414.0)), M.COL_BACKDROP, true)
		M.draw_chassis(self, _panel_r, true, M.COL_PANEL)
		var pad := M.SP_12 if _is_compact else M.SP_16
		var eh := 10.0 if _is_compact else 12.0
		var top_pad := 8.0 if _is_compact else 10.0
		M.draw_rainbow_emblem(self, Vector2(roundf(_panel_r.position.x + pad), roundf(_panel_r.position.y + top_pad + (24.0 - (eh + 2.0)) * 0.5)), eh)
		var f := M.get_body_font()
		M.draw_lcd_screen(self, _lcd_r, false, true)
		if f != null and not _message.is_empty() and _lcd_r.has_area():
			var lines := M.wrap_text_px(_message, maxf(60.0, _lcd_r.size.x - 24.0), 12)
			var line_h := 18.0
			var max_lines := maxi(1, int(floorf((_lcd_r.size.y - 8.0) / line_h)))
			var shown_n := mini(lines.size(), max_lines)
			var block_h := float(shown_n) * line_h
			var start_y := roundf(_lcd_r.position.y + (_lcd_r.size.y - block_h) * 0.5)
			for i in range(shown_n):
				var ly := start_y + float(i) * line_h
				M.draw_text(self, f, Vector2(_lcd_r.position.x + 12.0, M.text_baseline_y(ly, line_h, 12)), lines[i], HORIZONTAL_ALIGNMENT_CENTER, _lcd_r.size.x - 24.0, 12, M.COL_SCREEN_INK)


func _show_parchment_dialog(message: String, ok_label: String, cancel_label: String = "", on_ok: Callable = Callable()) -> void:
	var host_parent: Node = self
	if isle_kernel != null and is_instance_valid(isle_kernel):
		var ui_r: Variant = isle_kernel.get("ui_root")
		if ui_r is Node and is_instance_valid(ui_r):
			var ui_vp: Variant = (ui_r as Node).get("ui_sub_viewport")
			if ui_vp is Viewport and is_instance_valid(ui_vp):
				host_parent = ui_vp as Node
	if _error_overlay != null and is_instance_valid(_error_overlay) and not _error_overlay.is_queued_for_deletion():
		var existing := _error_overlay as _MillenniumNoticeOverlay
		if existing != null:
			if existing.get_parent() != host_parent:
				if existing.get_parent() != null:
					existing.get_parent().remove_child(existing)
				host_parent.add_child(existing)
			existing.move_to_front()
			var existing_dismiss_cb := func() -> void:
				if is_instance_valid(existing) and existing._is_closing:
					existing.queue_free()
				if _error_overlay == existing:
					_error_overlay = null
			existing.update_dialog(message, ok_label, cancel_label, on_ok, existing_dismiss_cb)
			return
		_error_overlay.queue_free()
		_error_overlay = null
	var overlay := _MillenniumNoticeOverlay.new()
	overlay.name = "ParchmentNoticeOverlay"
	host_parent.add_child(overlay)
	_error_overlay = overlay
	var dismiss_cb := func() -> void:
		if is_instance_valid(overlay) and overlay._is_closing:
			overlay.queue_free()
		if _error_overlay == overlay:
			_error_overlay = null
	overlay.setup_dialog(message, ok_label, cancel_label, on_ok, dismiss_cb)
	IsleMotionScript.animate_modal_open(overlay, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)


func _notice(message: String, reason: String) -> void:
	if DisplayServer.get_name() == "headless":
		push_warning(message + reason)
		return
	var body_s: String = message
	if not reason.is_empty() and _is_dev_mode_active():
		body_s += "\n" + reason
	_show_parchment_dialog(body_s, "知道了")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and OS.has_feature("android"):
		# Reuse the active modal's cancel handler. Never quit or discard a save on a swipe.
		for down in [true, false]:
			var back := InputEventKey.new()
			back.keycode = KEY_ESCAPE
			back.pressed = down
			get_viewport().push_input(back)
		return
	if what == NOTIFICATION_WM_WINDOW_FOCUS_IN or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		ValleyPocketUiTheme.set_background_companion_mode(false)
		var was_throttled: bool = _unfocused_fps_throttled
		_unfocused_fps_throttled = false
		if desktop_pet_mode_active:
			return
		if was_throttled:
			Engine.max_fps = 0
		return
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if DisplayServer.get_name() != "headless":
			ValleyPocketUiTheme.set_background_companion_mode(true)
			if not desktop_pet_mode_active and not _unfocused_fps_throttled:
				_unfocused_fps_throttled = true
				Engine.max_fps = UNFOCUSED_BG_MAX_FPS
		return
	if what != NOTIFICATION_WM_CLOSE_REQUEST or get_tree().auto_accept_quit:
		return
	if isle_kernel != null and is_instance_valid(isle_kernel) and isle_kernel.has_method("flush_for_quit"):
		var q_res: Dictionary = isle_kernel.call("flush_for_quit") as Dictionary
		if bool(q_res.get("ok", false)):
			get_tree().quit()
			return
		_show_parchment_dialog("家园保存未能完成，要放弃未保存的改动并退出吗？", "放弃并退出", "返回家园", get_tree().quit)
		return
	get_tree().quit()


func get_effective_render_hour() -> float:
	if isle_kernel != null and is_instance_valid(isle_kernel) and isle_kernel.has_method("_get_effective_isle_render_hour"):
		return float(isle_kernel.call("_get_effective_isle_render_hour"))
	return solar_hour


func is_visual_light_preview_active() -> bool:
	if isle_kernel != null and is_instance_valid(isle_kernel):
		var lp: Variant = isle_kernel.get("lighting_preview")
		if lp != null and lp.has_method("is_active"):
			return bool(lp.call("is_active"))
	return false


func _sync_weather_and_lighting() -> void:
	if weather_system != null and scene_loader != null:
		weather_system.configure_weather(scene_loader.scene_weather, scene_loader.is_indoor_scene, scene_loader.outdoor_biome)
		weather_system.set_camera_angles(cam_pitch_deg, cam_yaw_deg)
	apply_visual_render_hour(get_effective_render_hour())


func _read_device_pixel_ratio() -> float:
	if OS.has_feature("web"):
		return float(JavaScriptBridge.eval("window.devicePixelRatio || 1", true))
	if DisplayServer.get_name() == "headless":
		return 1.0
	return DisplayServer.screen_get_scale(DisplayServer.window_get_current_screen())


func _on_window_dpi_changed() -> void:
	_window_metrics_frame = -1
	sync_viewport_aspect()


func _refresh_window_metrics() -> void:
	# A browser can change DPR without resizing the canvas or sending a DPI signal.
	var frame := Engine.get_process_frames()
	if _window_metrics_frame == frame:
		return
	_window_metrics_frame = frame
	var rs := get_tree().root.size
	var int_scale := 1
	var valid_size := rs.x > 64 and rs.y > 64
	if valid_size:
		var dpr := clampi(roundi(_read_device_pixel_ratio()), 1, 4)
		var max_fit := maxi(1, mini(rs.x / 540, rs.y / 360))
		int_scale = mini(dpr, max_fit)
	var logical := Vector2(rs) / float(int_scale) if valid_size else get_viewport_rect().size
	if rs != _window_physical_size or int_scale != _window_int_scale or logical != _window_logical_size:
		_window_physical_size = rs
		_window_int_scale = int_scale
		_window_logical_size = logical
		_window_sync_pending = true


func _get_root_int_scale() -> int:
	_refresh_window_metrics()
	return _window_int_scale


func _sync_root_content_scale() -> void:
	_refresh_window_metrics()
	if _window_physical_size.x <= 64 or _window_physical_size.y <= 64:
		return
	var root_win := get_tree().root
	if root_win.content_scale_mode != Window.CONTENT_SCALE_MODE_DISABLED:
		root_win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	if absf(root_win.content_scale_factor - float(_window_int_scale)) > 0.001:
		root_win.content_scale_factor = float(_window_int_scale)


func _get_active_window_size() -> Vector2:
	if desktop_pet_mode_active and _desktop_pet_saved_win_size.x > 64.0 and _desktop_pet_saved_win_size.y > 64.0:
		return _desktop_pet_saved_win_size
	_refresh_window_metrics()
	return _window_logical_size


func set_desktop_pet_mode(active: bool) -> void:
	if desktop_pet_mode_active == active:
		return
	if active:
		_desktop_pet_saved_win_size = _get_active_window_size()
		if sub_viewport != null:
			if sub_viewport.size.x >= 16 and sub_viewport.size.y >= 16:
				_desktop_pet_saved_subvp_size = sub_viewport.size
			sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			# Release main island HDR/depth/glow render target buffers while pet window owns display
			# (Agent `look` uses IsleAgentVision's own dedicated SubViewport, completely unaffected).
			sub_viewport.size = Vector2i(2, 2)
		if upscaler_rect != null:
			_kill_upscaler_reveal_tween()
			upscaler_rect.visible = false
		desktop_pet_mode_active = true
		set_process(false)
	else:
		desktop_pet_mode_active = false
		_window_metrics_frame = -1
		set_process(true)
		if upscaler_rect != null:
			_kill_upscaler_reveal_tween()
			upscaler_rect.modulate.a = 1.0
			upscaler_rect.visible = true
		if sub_viewport != null:
			if _desktop_pet_saved_subvp_size.x >= 16 and _desktop_pet_saved_subvp_size.y >= 16:
				sub_viewport.size = _desktop_pet_saved_subvp_size
			_sync_sub_viewport_update_mode()
		sync_viewport_aspect()


func _sync_sub_viewport_update_mode() -> void:
	if sub_viewport == null:
		return
	if desktop_pet_mode_active or _modal_3d_paused or _startup_3d_paused:
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	else:
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func set_modal_3d_paused(paused: bool) -> void:
	## Pauses unseen main-world 3D SubViewport rendering behind opaque/dimmed modals while preserving
	## sub_viewport.size so the last crisp 3D frame stays visible behind dimmed scrims (-98.5%..-99.7% tris).
	if _modal_3d_paused == paused:
		return
	_modal_3d_paused = paused
	if desktop_pet_mode_active or sub_viewport == null:
		return
	_sync_sub_viewport_update_mode()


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


func set_world_ambient_energy(energy: float) -> void:
	_ambient_energy = energy
	# gl_compatibility (both Desktop OpenGL3 fallback and WebGL2 across quality & turbo tiers) adds
	# shadowed sunlight and ambient after separate sRGB encodes. Match ~4% linear lift, not 20x exposure.
	var rm := String(RenderingServer.call("get_current_rendering_method")) if RenderingServer.has_method("get_current_rendering_method") else ""
	var separate_pass := (rm == "gl_compatibility") or (rm.is_empty() and not uses_forward_plus())
	world_env.environment.ambient_light_energy = energy * 0.05 if separate_pass else energy


func _use_sun_shadows() -> bool:
	# Avoid flickering self-shadows on Android. Keep the ground contact shading.
	return performance_tier == "quality" and not OS.has_feature("android")


func set_performance_tier(tier: String) -> void:
	var clean_t: String = "turbo" if tier.strip_edges().to_lower() == "turbo" else "quality"
	performance_tier = clean_t
	var is_turbo: bool = (clean_t == "turbo")
	if mat_ground_shared != null:
		mat_ground_shared.set_shader_parameter("turbo_mode", is_turbo)
	if catalog != null and catalog.outline_post_mat != null:
		catalog.outline_post_mat.set_shader_parameter("turbo_mode", is_turbo)
		catalog.outline_post_mat.set_shader_parameter("hd2d_enabled", not is_turbo)
	if world_env != null and world_env.environment != null:
		world_env.environment.glow_enabled = (not is_turbo) and uses_forward_plus()
		set_world_ambient_energy(_ambient_energy)
	if sun_light != null:
		sun_light.shadow_enabled = _use_sun_shadows()
	if is_instance_valid(isle_kernel):
		isle_kernel.set_lightweight_visuals(is_turbo)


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
	if sub_viewport == null or desktop_pet_mode_active:
		return
	if get_tree().root.size != _window_physical_size:
		_window_metrics_frame = -1
	_refresh_window_metrics()
	_window_sync_pending = false
	var root_win := _window_physical_size
	if DisplayServer.get_name() == "headless" and root_win.x <= 64 and root_win.y <= 64:
		return
	_sync_root_content_scale()
	var win_sz := _window_logical_size
	if win_sz.x < 16.0 or win_sz.y < 16.0:
		return
	if is_node_ready() and size != win_sz:
		size = win_sz
	if pixelation_enabled:
		var s_i: int = pixel_scale_override if pixel_scale_override > 0 else resolve_pixel_scale_for_zoom(cam_zoom_scale, win_sz, 2, 8)
		s_i = clampi(s_i, 1, 8)
		pixel_scale = s_i
		var phys_scale: int = maxi(1, s_i * _window_int_scale)
		var phys_w: int = root_win.x if (root_win.x > 64 and root_win.y > 64) else maxi(1, int(roundf(win_sz.x)))
		var phys_h: int = root_win.y if (root_win.x > 64 and root_win.y > 64) else maxi(1, int(roundf(win_sz.y)))
		var target_w: int = maxi(96, int(ceilf(float(phys_w) / float(phys_scale))) + 2)
		var target_h: int = maxi(72, int(ceilf(float(phys_h) / float(phys_scale))) + 2)
		var next_sz := Vector2i(target_w, target_h)
		var svp_resized := sub_viewport.size != next_sz
		if svp_resized:
			sub_viewport.size = next_sz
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
		if svp_resized and _modal_3d_paused:
			sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	else:
		var next_hi := Vector2i(maxi(320, int(roundf(win_sz.x))), maxi(200, int(roundf(win_sz.y))))
		if sub_viewport.size != next_hi:
			sub_viewport.size = next_hi
			if _modal_3d_paused:
				sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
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
	if catalog != null and catalog.outline_post_mat != null:
		var view_tgt: Vector3 = inv_b * cam_target_pos
		var zoom_scale_u: float = float(maxi(1, pixel_scale)) / float(maxi(1, get_base_pixel_scale())) if pixelation_enabled else (base_ortho_size / maxf(0.1, pixel_cam.size))
		var px_per_m: float = vp_sz.y / maxf(0.1, pixel_cam.size)
		var pan_px: Vector2 = Vector2(view_tgt.x, -view_tgt.y) * px_per_m
		catalog.outline_post_mat.set_shader_parameter("cam_pan_px", pan_px)
		catalog.outline_post_mat.set_shader_parameter("cam_zoom_scale", zoom_scale_u)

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
	vis_res["solar_hour"] = snappedf(solar_hour, 0.01)
	return vis_res


func set_solar_hour(hour_val: float) -> Dictionary:
	if is_nan(hour_val) or is_inf(hour_val):
		return {
			"ok": false,
			"reason": "invalid_solar_hour",
			"solar_hour": snappedf(solar_hour, 0.01)
		}
	if DisplayServer.get_name() == "headless" or _is_dev_mode_active():
		_dev_solar_pinned = true
	solar_hour = fposmod(hour_val, 24.0)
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
	vis_res["solar_hour"] = snappedf(solar_hour, 0.01)
	vis_res["label"] = phase_zh
	return vis_res


func apply_visual_render_hour(hour_val: float) -> Dictionary:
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
		sun_light.light_color = Color("#FFF3E0") if indoor_ceiling_light_on else Color("#7684A4")
		sun_light.light_energy = 0.90 if indoor_ceiling_light_on else 0.36
		world_env.environment.ambient_light_color = Color("#8A847A") if indoor_ceiling_light_on else Color("#30364D")
		set_world_ambient_energy(0.58 if indoor_ceiling_light_on else 0.34)
	else:
		sun_light.light_color = day_sun_c.lerp(dawn_sun_c, dawn_w).lerp(dusk_sun_c, eve_w).lerp(night_sun_c, night_w)
		sun_light.light_energy = lerpf(lerpf(lerpf(day_sun_e, 0.94, dawn_w), 0.92, eve_w), 0.42 if is_in else 0.40, night_w) * twilight_dip
		world_env.environment.ambient_light_color = day_amb_c.lerp(dawn_amb_c, dawn_w).lerp(dusk_amb_c, eve_w).lerp(night_amb_c, night_w)
		var ambient_energy := lerpf(lerpf(day_amb_e, 0.52, dusk_w), 0.55, night_w)
		if is_in and indoor_lighting_override:
			if indoor_ceiling_light_on:
				sun_light.light_color = sun_light.light_color.lerp(Color("#FFE8C8"), night_w * 0.55)
				sun_light.light_energy = maxf(sun_light.light_energy, lerpf(0.84, 0.72, night_w))
			else:
				sun_light.light_energy *= lerpf(0.76, 0.58, night_w)
				ambient_energy *= lerpf(0.72, 0.56, night_w)
		set_world_ambient_energy(ambient_energy)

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
		s_str = ValleyWeatherModelScript.season_for_month(cur_m, hemi_i)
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
		set_world_ambient_energy(lerpf(lerpf(day_amb_e, 0.52, dusk_w), 0.55, night_w))

	var g_bias: float = lerpf(lerpf(0.30 * cloud_dim if not is_in else 0.0, 0.40, dusk_w), 1.02, night_w)
	var g_day_tint: Color = Color(1.0, 1.0, 1.0).lerp(Color(0.85, 0.92, 0.99), cloud_dim if not is_in else 0.0)
	var g_night_tint: Color = Color(0.68, 0.73, 0.88) if is_in else Color(0.54, 0.65, 0.88)
	var g_tint: Color = g_day_tint.lerp(Color(1.03, 0.94, 0.91), dawn_w).lerp(Color(1.03, 0.89, 0.80), eve_w).lerp(g_night_tint, night_w)

	var sun_up: float = clampf(1.0 - night_w * 1.18, 0.0, 1.0)
	var sun_break: float = clampf(1.0 - live_cover * 0.76 - live_rain * 0.38, 0.06, 1.0)
	var sun_glint: float = 0.0 if is_in else (sun_up * sun_break)
	var s_state: Dictionary = _resolve_visual_season_state(is_in, w_id, b_id)

	if weather_system != null and weather_system.has_method("apply_time_of_day_tint"):
		weather_system.call("apply_time_of_day_tint", night_w, dusk_w)
	if world_env != null and world_env.environment != null:
		var bg_col: Color
		if is_in:
			# Warm charcoal indoor surround (#221A17) synced in lockstep with outline_post.gdshader indoorRoomMask
			bg_col = Color("#221A17").lerp(Color("#201815"), dusk_w).lerp(Color("#1F1716"), night_w)
		else:
			var day_bg := ValleyBlockMaterialBinder.get_biome_bg_color(b_id)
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

	var eff_post_dusk: float = dusk_w
	var eff_post_night: float = night_w
	var out_beam_s: float = lerpf(0.25, 0.38, dusk_w) * (1.0 - night_w) * (1.0 - clampf(maxf(live_cover, live_rain), 0.0, 1.0))
	if is_in and indoor_lighting_override:
		var sun_blocked_in: bool = not indoor_has_open_window
		if sun_blocked_in:
			eff_post_dusk = 0.0
			eff_post_night = 0.0 if indoor_ceiling_light_on else 0.78
			out_beam_s = 0.0
		else:
			eff_post_night = (night_w * 0.35) if indoor_ceiling_light_on else clampf(night_w + 0.28, 0.0, 1.0)
			out_beam_s = 0.0
	if catalog != null and catalog.outline_post_mat != null:
		catalog.outline_post_mat.set_shader_parameter("sunbeam_strength", 0.0 if is_in else out_beam_s)
		catalog.outline_post_mat.set_shader_parameter("indoor_mix", 1.0 if is_in else 0.0)
		catalog.outline_post_mat.set_shader_parameter("rain_mix", 0.0 if is_in else live_rain)
		catalog.outline_post_mat.set_shader_parameter("dusk_mix", eff_post_dusk)
		catalog.outline_post_mat.set_shader_parameter("night_mix", eff_post_night)

	var indoor_sun_vis: float = -1.0
	if is_in:
		if indoor_lighting_override and not indoor_has_open_window:
			indoor_sun_vis = 0.0
		else:
			indoor_sun_vis = clampf(1.0 - night_w * 1.15, 0.0, 1.0) * (1.0 - live_rain * 0.45)
	if catalog != null and absf(indoor_sun_vis - _last_indoor_sun_vis) > 0.002:
		_last_indoor_sun_vis = indoor_sun_vis
		if catalog.has_method("set_indoor_sun_vis"):
			catalog.call("set_indoor_sun_vis", indoor_sun_vis)
		else:
			if catalog.indoor_floor_mat != null:
				catalog.indoor_floor_mat.set_shader_parameter("indoor_sun_vis", indoor_sun_vis)
			for info in catalog._mat_entries:
				var sm: ShaderMaterial = info.get("mat", null) as ShaderMaterial
				if sm != null:
					sm.set_shader_parameter("indoor_sun_vis", indoor_sun_vis)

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


func set_meadow_mouse_world_pos(world_xz: Vector2) -> void:
	if mat_ground_shared != null:
		mat_ground_shared.set_shader_parameter("mouse_world_xz", world_xz)


func _process(delta: float) -> void:
	if OS.has_feature("web") and not _web_island_ready_notified and DisplayServer.get_name() != "headless":
		if isle_kernel != null and is_instance_valid(isle_kernel) \
				and bool(isle_kernel.get("_is_booted")) \
				and not bool(isle_kernel.get("_startup_select_mode")) \
				and not bool(isle_kernel.get("_checkin_vista_active")) \
				and not bool(isle_kernel.call("_is_checkin_vista_open")) \
				and not _startup_3d_paused:
			_web_island_ready_frames += 1
			if _web_island_ready_frames >= 2:
				_web_island_ready_notified = true
				JavaScriptBridge.eval("typeof window._mvNotifyIslandReady === 'function' && window._mvNotifyIslandReady()", true)
		else:
			_web_island_ready_frames = 0
	if not _ambient_bgm_mounted and sub_viewport != null and not _startup_3d_paused and DisplayServer.get_name() != "headless":
		_ambient_bgm_delay_s -= minf(delta, 0.25)
		if _ambient_bgm_delay_s <= 0.0:
			_ensure_ambient_bgm_mounted()
	if desktop_pet_mode_active:
		return
	_refresh_window_metrics()
	if _window_sync_pending:
		sync_viewport_aspect()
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
		if weather_system != null:
			weather_system.set_camera_angles(cam_pitch_deg, cam_yaw_deg)
		cam_dirty = true

	if cam_dirty:
		_snap_camera_to_texel_grid()


func _input(event: InputEvent) -> void:
	if isle_mode_active:
		return
	var focus_ctrl := get_viewport().gui_get_focus_owner() if get_viewport() != null else null
	if focus_ctrl is LineEdit or focus_ctrl is TextEdit:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev: InputEventKey = event as InputEventKey
		if kev.keycode in [KEY_TAB, KEY_B, KEY_I]:
			return


static var _ob_has_wing_xz: int = -1 # -1 unknown, 0 no, 1 yes

static func _compute_wing_world_xz(center_xz: Vector2, rot_y_rad: float, w_local: Vector2, b_axis: Vector2) -> Vector2:
	if _ob_has_wing_xz < 0:
		_ob_has_wing_xz = 0
		var ob_sc: GDScript = OutdoorBuildingBuilderScript
		for md in ob_sc.get_script_method_list():
			if String(md.get("name", "")) == "compute_wing_world_xz":
				_ob_has_wing_xz = 1
				break
	if _ob_has_wing_xz == 1:
		var ob_sc: Script = OutdoorBuildingBuilderScript
		return ob_sc.call("compute_wing_world_xz", center_xz, rot_y_rad, w_local) as Vector2
	return center_xz + b_axis * w_local.x + Vector2(-b_axis.y, b_axis.x) * w_local.y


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
		var rot_y_rad: float = deg_to_rad(float(b_spec.get("rot_y", 0.0)))
		var b_axis := Vector2.RIGHT.rotated(-rot_y_rad)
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
		var w_lay: Dictionary = OutdoorBuildingBuilderScript.compute_wing_layout(b_spec) as Dictionary
		if bool(w_lay.get("active", false)):
			var w_local := Vector2(float(w_lay["cx"]), float(w_lay["cz"]))
			var w_center: Vector2 = _compute_wing_world_xz(center_xz, rot_y_rad, w_local, b_axis)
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
		if not (bid in ValleyBlockMaterialBinder.SOLID_RAIN_CANOPY_BLOCKS):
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
