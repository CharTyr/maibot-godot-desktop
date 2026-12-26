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
	picker._activate_hit("imp_back")
	picker.select_slot_by_id("slot_2")
	picker._activate_hit("primary_cta")
	await process_frame
	_check(host._startup_ui == null and host.boot_count == 2 and host.isle_kernel.session.slot_name == "slot_2", "Preview hands slot dispatch to the kernel once")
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
	var old_world: WeakRef = weakref(host.isle_kernel.world_props)
	host._startup_ui.save_manager_modal.select_slot_by_id("slot_2")
	host._startup_ui.save_manager_modal._activate_hit("primary_cta")
	await process_frame
	_check(host.boot_count == 1 and host._startup_ui != null, "Present feedback before the next synchronous load")
	await process_frame
	await process_frame
	_check(host.isle_kernel.session.slot_name == "slot_2" and host.upscaler_rect.visible and old_world.get_ref() == null, "A late choice cancels and releases partial scenery")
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
	_check(store.delete_slot("slot_1").ok and store.delete_slot("slot_2").ok, "Fixture cleanup")
	await process_frame
	print("ISLE_STAGED_STARTUP checks=%d failed=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
