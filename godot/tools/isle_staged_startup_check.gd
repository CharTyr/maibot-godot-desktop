extends SceneTree
## Run in a fresh process so a preloaded kernel cannot conceal eager work.

class StagedHost extends "res://scripts/main_valley_v3.gd":
	var boot_count := 0

	func _read_device_pixel_ratio() -> float:
		return 2.0

	func _use_staged_selector(_args: PackedStringArray) -> bool:
		return true

	func boot_isle_kernel(args: PackedStringArray, custom_root: String = "", startup_ui: CanvasLayer = null) -> Dictionary:
		boot_count += 1
		return super.boot_isle_kernel(args, custom_root, startup_ui)


class StagedTitleHost extends StagedHost:
	func _should_open_startup_title(_args: PackedStringArray) -> bool:
		return true


class FailedHost extends "res://scripts/main_valley_v3.gd":
	var failure := ""
	var scheduled := false

	func boot_isle_kernel(_args: PackedStringArray, _custom_root: String = "", _startup: CanvasLayer = null) -> Dictionary:
		return {"ok": false, "reason": "test_kernel_failure"}

	func _report_boot_failure(result: Dictionary) -> void:
		failure = result.reason

	func _schedule_web_first_frame_notify() -> void:
		scheduled = true


var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(label)


func _wait_for_boot(host: Node) -> bool:
	for frame in 40:
		if host.isle_kernel != null and host.isle_kernel._is_booted:
			return true
		await process_frame
	return false


func _run() -> void:
	var save_root := OS.get_user_data_dir().path_join("staged_%s_%s" % [OS.get_process_id(), Time.get_ticks_usec()])
	var host := StagedHost.new()
	host._isle_custom_save_root = save_root
	var start := Time.get_ticks_usec()
	root.size = Vector2i(2640, 1656)
	root.add_child(host)
	_check(host._window_physical_size == root.size and root.content_scale_factor == 2.0, "High-DPI input and rendering agree before the first selector frame")
	var picker = host._startup_ui.save_manager_modal
	_check(picker.is_open and picker.is_visible_in_tree() and picker.slots.size() == 3, "Selectable slots on first turn")
	_check(host.isle_kernel == null and host.catalog == null and host.sub_viewport == null, "No 3D construction on first turn")
	_check(not ResourceLoader.has_cached("res://scripts/isle/core/isle_kernel.gd"), "No kernel parse before selector")
	var choose := InputEventKey.new()
	choose.keycode = KEY_DOWN
	choose.pressed = true
	root.push_input(choose, true)
	_check(picker.get_selected_slot_id() == "slot_2", "Live keyboard dispatch works before world setup")
	choose.keycode = KEY_ENTER
	root.push_input(choose, true)
	picker._activate_hit("card_2")
	_check(picker._slot_transition_pending and not picker._feedback_text.is_empty() and host.boot_count == 0, "Immediate visible feedback and input lock")
	var picked := Time.get_ticks_usec()
	if not await _wait_for_boot(host):
		push_error("Timed out waiting for the selected slot")
		quit(1)
		return
	print("STAGED_BOOT selector_input_us=%d checkin_us=%d" % [picked - start, Time.get_ticks_usec() - start])
	_check(host.boot_count == 1 and host._startup_ui == null and host.isle_kernel.session.slot_name == "slot_2", "Immediate choice skips preview and boots exactly once")
	_check(host.isle_kernel.ui_root.onboarding_ui.visible and not host.isle_kernel.save_store.slot_exists("slot_3"), "Second request cannot open another slot")
	var store = host.isle_kernel.save_store
	host.free()
	await process_frame

	var fixture := {"world_id": "staged", "world_seed": 20261223, "modules": {
		"onboarding": {"phase": "active", "island_name": "松湖", "hemisphere": "south"},
		"tile_map": {"landmarks": {"region": "lake"}, "island_name": "松湖", "hemisphere": "south"},
	}}
	_check(store.save_slot_atomic("slot_1", fixture, 1, 0).ok, "Seed lake summary")
	host = StagedHost.new()
	host._isle_custom_save_root = save_root
	root.add_child(host)
	picker = host._startup_ui.save_manager_modal
	picker.select_slot_by_id("slot_1")
	picker._activate_hit("open_import")
	var reads: int = picker.get_slot_cache_stats().disk_reads
	_check(await _wait_for_boot(host), "Background preview eventually mounted")
	_check(host.isle_kernel.ui_root.save_manager_modal == picker and picker._sub_mode == "import", "Preserve picker and import state across preview handoff")
	_check(picker.get_slot_cache_stats().disk_reads == reads and picker.save_store == host.isle_kernel.save_store, "No second summary scan")
	_check(host.isle_kernel._startup_select_mode and host.isle_kernel.tile_map.is_lake() and host.isle_kernel._startup_preview_hemi == "south", "Live preview honors selection made during startup")
	_check(host.isle_kernel.world_props != null and host.isle_kernel.terrain_chunks != null and host.isle_kernel.camera_rig != null, "Preview contains the complete outdoor scene")
	# IDs only. Holding the preview resources here would mask an unload/recompile on handoff.
	var water_id: int = host.isle_kernel.terrain_chunks.mat_water.shader.get_instance_id()
	var mist_id: int = host.isle_kernel.terrain_chunks.mat_mist.shader.get_instance_id()
	var water_mat_id: int = host.isle_kernel.terrain_chunks.mat_water.get_instance_id()
	var mist_mat_id: int = host.isle_kernel.terrain_chunks.mat_mist.get_instance_id()
	var flag_id: int = host.isle_kernel.world_props._get_island_flag_shader().get_instance_id()
	var lit_id: int = host.isle_kernel.world_props._get_shared_merged_std_mat(false).get_instance_id()
	var unlit_id: int = host.isle_kernel.world_props._get_shared_merged_std_mat(true).get_instance_id()
	picker._activate_hit("imp_back")
	picker.select_slot_by_id("slot_2")
	picker._activate_hit("primary_cta")
	await process_frame
	_check(host._startup_ui == null and host.boot_count == 2 and host.isle_kernel.session.slot_name == "slot_2", "Preview hands slot dispatch to the kernel once")
	var terrain = host.isle_kernel.terrain_chunks
	var props = host.isle_kernel.world_props
	_check(terrain.mat_water.shader.get_instance_id() == water_id and terrain.mat_mist.shader.get_instance_id() == mist_id
		and props._get_island_flag_shader().get_instance_id() == flag_id, "Slot retains dock water, mist and flag shaders")
	_check(terrain.mat_water.get_instance_id() != water_mat_id and terrain.mat_mist.get_instance_id() != mist_mat_id,
		"Slot owns fresh terrain uniforms and texture bindings")
	_check(lit_id != unlit_id and props._get_shared_merged_std_mat(false).get_instance_id() == lit_id
		and props._get_shared_merged_std_mat(true).get_instance_id() == unlit_id, "Slot reuses both vertex-colored landmark variants")
	host.free()
	await process_frame

	host = StagedHost.new()
	host._isle_custom_save_root = save_root
	root.add_child(host)
	for frame in 40:
		if host.isle_kernel != null and host.isle_kernel.world_props != null:
			break
		await process_frame
	_check(not host.isle_kernel._is_booted and not host.upscaler_rect.visible, "Hide the partial outdoor scene")
	_check(host._startup_3d_paused and host.sub_viewport != null and host.sub_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Pause hidden 3D SubViewport during staged background assembly")
	var old_world: WeakRef = weakref(host.isle_kernel.world_props)
	host._startup_ui.save_manager_modal.select_slot_by_id("slot_2")
	host._startup_ui.save_manager_modal._activate_hit("primary_cta")
	await process_frame
	_check(host.boot_count == 1 and host._startup_ui != null, "Present feedback before the next synchronous load")
	await process_frame
	await process_frame
	_check(host.isle_kernel.session.slot_name == "slot_2" and host.upscaler_rect.visible and not host._startup_3d_paused and host.sub_viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS and old_world.get_ref() == null, "A late choice cancels, unpauses 3D SubViewport and releases partial scenery")
	host.free()
	await process_frame

	host = StagedHost.new()
	host._isle_custom_save_root = save_root
	root.add_child(host)
	host._startup_ui.save_manager_modal._activate_hit("card_2")
	root.remove_child(host)
	await process_frame
	_check(host.boot_count == 0 and not store.slot_exists("slot_3"), "Detached startup never runs its queued choice")
	host.free()

	var failed := FailedHost.new()
	failed._isle_custom_save_root = save_root
	root.add_child(failed)
	_check(failed.failure == "test_kernel_failure" and not failed.scheduled, "Failed boot never schedules first-frame success")
	failed.free()
	_check(store.delete_slot("slot_1").ok and store.delete_slot("slot_2").ok, "Fixture cleanup before title staged tests")
	await process_frame

	# Seed a genuine complete v9 Lake save into slot_1 so clicking '继续家园' passes full world validation!
	var seeder = load("res://scripts/main_valley_v3.gd").new()
	seeder._isle_custom_save_root = save_root
	root.add_child(seeder)
	await process_frame
	seeder.boot_isle_kernel(PackedStringArray(["--isle-slot=slot_1", "--no-startup-save-select", "--no-resident-gateway", "--harbor-offline"]), save_root)
	var sk = seeder.isle_kernel
	sk.ui_root.onboarding_ui.chosen_lake = true
	sk._on_checkin_completed("小满", "clover", "south", 1)
	sk.ui_root.dialogue.close_dialogue()
	_check(sk.tile_map.is_lake() and sk.manual_save_now().ok, "Seed complete v9 Lake save in slot_1 for staged title tests")
	seeder.free()
	await process_frame

	# P1-1: Staged Web cold boot (--isle-title) adopts authoritative save_store even without opening SaveManager,
	# and clicking primary CTA ('继续家园') enters slot_1 cleanly after background preview mounts.
	var thost := StagedTitleHost.new()
	thost._isle_custom_save_root = save_root
	root.add_child(thost)
	var ts_early = thost._startup_ui.title_screen
	_check(ts_early.is_open and not thost._startup_ui.has_modal_built("save_manager_modal"), "P1-1: Staged --isle-title opens TitleScreen without eagerly building SaveManager")
	# P2-3: Opening Settings BEFORE IsleKernel exists keeps startup guards active and hands off quality & kernel!
	var early_chat_fired := [false]
	var early_pet_fired := [false]
	thost._startup_ui.companion_chat_requested.connect(func() -> void: early_chat_fired[0] = true)
	thost._startup_ui.companion_desktop_pet_requested.connect(func() -> void: early_pet_fired[0] = true)
	ts_early._activate_hit("settings")
	var early_setm = thost._startup_ui.settings_modal
	_check(early_setm.is_open and early_setm._is_startup_preview_mode(), "P2-3: Early Settings before kernel mount enforces startup preview mode")
	early_setm.set_active_tab(1)
	early_setm._handle_maibot_tab_click(early_setm._mb_open_chat_rect.get_center())
	early_setm._handle_maibot_tab_click(early_setm._mb_open_pet_rect.get_center())
	_check(not early_chat_fired[0] and not early_pet_fired[0] and "请先进入家园存档" in early_setm._feedback_text, "P2-3: Early Settings Tab 1 blocks chat/pet actions while kernel is null")
	var audio_cfg_path := "user://audio_settings.json"
	var had_audio_cfg := FileAccess.file_exists(audio_cfg_path)
	var orig_audio_bytes: PackedByteArray = FileAccess.get_file_as_bytes(audio_cfg_path) if had_audio_cfg else PackedByteArray()
	var restore_audio_cfg := func() -> bool:
		if had_audio_cfg:
			var wf_s := FileAccess.open(audio_cfg_path, FileAccess.WRITE)
			if wf_s == null:
				return false
			wf_s.store_buffer(orig_audio_bytes)
			wf_s.close()
			return FileAccess.file_exists(audio_cfg_path) and FileAccess.get_file_as_bytes(audio_cfg_path) == orig_audio_bytes
		if FileAccess.file_exists(audio_cfg_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(audio_cfg_path))
		return not FileAccess.file_exists(audio_cfg_path)
	var prev_quality_mode: String = early_setm.quality_mode
	early_setm._set_quality_mode("turbo")
	early_setm.close_modal()
	var thost_booted := await _wait_for_boot(thost)
	_check(thost_booted, "P1-1: Staged --isle-title background preview mounts cleanly")
	if thost_booted and thost.isle_kernel != null:
		_check(thost.isle_kernel.save_store != null and thost.isle_kernel.save_store == thost._startup_ui.get_startup_save_store(), "P1-1: Kernel adopts authoritative startup save_store when SaveManager was never opened")
		_check(thost.performance_tier == "turbo" and thost.sun_light != null and not thost.sun_light.shadow_enabled and early_setm.kernel == thost.isle_kernel, "P2-3: Early quality toggle and Settings kernel setup survive staged handoff")
	early_setm._set_quality_mode(prev_quality_mode if prev_quality_mode in ["quality", "turbo"] else "quality")
	_check(bool(restore_audio_cfg.call()), "P2-3: user://audio_settings.json restored byte-for-byte after staged quality test")
	if thost_booted and thost.isle_kernel != null:
		ts_early._activate_hit("primary")
		await process_frame
		await process_frame
		_check(thost.isle_kernel != null and not thost.isle_kernel._startup_select_mode and thost.isle_kernel.session.slot_name == "slot_1", "P1-1: Clicking '继续家园' after staged preview enters slot_1 without hanging")
	thost.free()
	await process_frame

	# P1-2: Deleting the last save DURING staged boot frames (after boot() snapshotted slot_1, before finish_startup_preview)
	# reconciles terrain & dock residents to 0-save Ocean Island state on handoff!
	var thost2 := StagedTitleHost.new()
	thost2._isle_custom_save_root = save_root
	root.add_child(thost2)
	for _f in range(40):
		if thost2.isle_kernel != null and thost2.isle_kernel.tile_map != null and not thost2.isle_kernel._is_booted:
			break
		await process_frame
	_check(thost2.isle_kernel != null and not thost2.isle_kernel._is_booted and thost2.isle_kernel.tile_map.is_lake(), "P1-2: Mid-boot snapshot captured Lake slot_1 before handoff")
	thost2._startup_ui.title_screen._activate_hit("saves")
	var sm_mid = thost2._startup_ui.save_manager_modal
	sm_mid.select_slot_by_id("slot_1")
	_check(sm_mid.save_store.delete_slot("slot_1").ok, "P1-2: Delete last save mid-handoff")
	sm_mid.refresh_slots("", true)
	sm_mid.close_modal()
	_check(await _wait_for_boot(thost2), "P1-2: Background preview completes after mid-handoff delete")
	_check(not thost2.isle_kernel.tile_map.is_lake() and thost2.isle_kernel.get_startup_dock_preview_actors().is_empty(), "P1-2: Handoff reconciles deleted slot to empty Ocean Island with 0 dock residents")
	_check(String(thost2._startup_ui.title_screen.get_layout_audit().get("primary_label", "")) == "开启新家园", "P1-2: TitleScreen CTA matches empty save state after handoff")
	var dyn_slices: Array[Dictionary] = thost2._collect_startup_shader_slices()
	var saw_water_s := false
	var saw_grass_s := false
	var saw_toon_s := false
	var saw_std_s := false
	var saw_air_s := false
	for sl in dyn_slices:
		var sm: Variant = sl.get("mat", null)
		if sm is StandardMaterial3D:
			saw_std_s = true
		elif sm is ShaderMaterial and (sm as ShaderMaterial).shader != null:
			var rp: String = (sm as ShaderMaterial).shader.resource_path
			if rp.ends_with("acnh_water.gdshader"):
				saw_water_s = true
			elif rp.ends_with("meadow_grass.gdshader"):
				saw_grass_s = true
			elif rp.ends_with("toon_palette_opaque.gdshader"):
				saw_toon_s = true
			elif rp.ends_with("weather_particle.gdshader"):
				saw_air_s = true
	_check(saw_water_s and saw_grass_s and saw_toon_s and saw_std_s and saw_air_s, "Dynamic dock warmup discovers water, grass, toon, buoy StandardMaterial3D and AirWeatherParticles")
	thost2.free()
	await process_frame

	_check(not store.slot_exists("slot_1") and not store.slot_exists("slot_2"), "Final fixture cleanup")

	# Web boot freeze regressions: lazy character_registry, deferred Perch Robin during STAGE_TERMINAL,
	# and monotonic set_staged_boot_progress() while world_vista_ready == false.
	var lazy_cat := ValleyCatalog.new()
	lazy_cat.load_all()
	var lazy_loader := ValleySceneLoader.new()
	lazy_loader.setup(lazy_cat)
	_check(lazy_loader._character_registry == null, "ValleySceneLoader.setup keeps character_registry lazy until first access")
	lazy_loader.free()

	var ts_sc := load("res://scripts/isle/ui/isle_title_screen.gd") as Script
	var ts_prog = ts_sc.new()
	root.add_child(ts_prog)
	ts_prog._perch_robin._allow_headless_scene_for_test = true
	ts_prog.open_title([], "", false, false, true)
	_check(ts_prog.stage == ts_sc.STAGE_TERMINAL and not ts_prog.world_vista_ready, "Staged title starts in STAGE_TERMINAL while world_vista_ready is false")
	_check(ts_prog._perch_robin != null and not ts_prog._perch_robin.has_live_scene(), "Perch Robin 3D viewport stays deferred during STAGE_TERMINAL")
	ts_prog.set_staged_boot_progress(0.45, "初始化家园核心", 1)
	ts_prog.set_staged_boot_progress(0.30, "初始化家园核心", 0)
	ts_prog.set_staged_boot_progress(0.99, "显影像素场景", 3)
	_check(is_equal_approx(float(ts_prog._staged_boot_progress), 0.98) and int(ts_prog._staged_boot_stage) == 3 and String(ts_prog._staged_boot_label) == "显影像素场景", "set_staged_boot_progress advances monotonically, tracks label/stage and caps at 0.98 until vista ready")
	ts_prog.skip_boot_to_settled()
	_check(ts_prog.stage == ts_sc.STAGE_SETTLED and ts_prog._perch_robin.has_live_scene(), "skip_boot_to_settled immediately settles and mounts Perch Robin")
	ts_prog.free()

	await process_frame
	print("ISLE_STAGED_STARTUP checks=%d failed=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
