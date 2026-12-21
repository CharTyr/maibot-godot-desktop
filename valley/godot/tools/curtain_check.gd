extends SceneTree
## Exercise the player ray, independent light sources, saved state and UGC rebuilds.

var game
var loader: ValleySceneLoader
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", label)


func settle() -> void:
	for i in range(16):
		await process_frame
		await physics_frame


func click(rec: Dictionary) -> void:
	var pixel: Vector2 = game.pixel_cam.unproject_position(rec.node.global_position)
	var event := InputEventMouseButton.new()
	event.position = pixel * game.get_viewport_rect().size / Vector2(game.VP_W, game.VP_H)
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	check(game._raycast_functional_asset(event.position) == rec.data.inst_uid, "window hit by player ray")
	game._unhandled_input(event)


func _run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	game.force_legacy_world = true
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(1)
	game.set_solar_hour(12.0)
	loader = game.scene_loader
	var bus = loader.capability_bus
	await settle()
	var a := loader.find_record_by_uid("window_curtain_01")
	var b := loader.find_record_by_uid("window_curtain_05")
	check(a.data.state.open and not a.curtains.visible and game.catalog._indoor_win_count == 2, "initially open")
	click(a)
	await settle()
	check(not a.data.state.open and a.curtains.visible and a.curtains._draw == 1.0, "click draws both panels")
	check(a.day_win_light_entries[0].light.light_energy == 0.0 and not a.day_win_light_entries[0].light.visible, "window light goes out")
	check(b.data.state.open and b.day_win_light_entries[0].light.light_energy > 0.0 and game.catalog._indoor_win_count == 1, "second window independent")
	check(bus.invoke_asset_action(loader, b.data.inst_uid, "close_curtains"), "explicit close")
	game.set_solar_hour(21.0)
	loader.rebuild_multimesh_batches()
	await settle()
	check(game.catalog._indoor_win_count == 0 and loader.indoor_window_rig.get_child_count() == 0, "all closed, no phantom light or shafts")
	check(a.day_win_light_entries[0].light.light_energy == 0.0 and b.day_win_light_entries[0].light.light_energy == 0.0, "no nighttime leakage")
	game.load_standalone_scene(2)
	game.load_standalone_scene(1)
	await settle()
	a = loader.find_record_by_uid("window_curtain_01")
	check(a.curtains.visible and a.curtains.closed and game.catalog._indoor_win_count == 0, "room return restores curtains")
	click(a)
	await settle()
	check(a.data.state.open and not a.curtains.visible and game.catalog._indoor_win_count == 1, "second click restores light")
	check(a.day_win_light_entries[0].light.light_energy > 0.0 and loader.indoor_window_rig.get_child_count() == 1, "window light and shaft restored")
	loader.spawn_block_from_entry({"id":"ugc_indoor_daylight_window", "inst_uid":"adjustable", "pos":[-2,3,-5.4], "ugc_params":{"has_curtains":true, "width_m":1.5}})
	var adjustable := loader.find_record_by_uid("adjustable")
	check(bus.invoke_asset_action(loader, "adjustable", "close_curtains"), "UGC close")
	var old_span: float = absf(adjustable.curtains.get_child(0).position.x)
	check(loader.apply_ugc_state_to_uid("adjustable", 42, {"width_m":3.0, "has_curtains":true}, false).ok, "resize")
	adjustable = loader.find_record_by_uid("adjustable")
	check(adjustable.curtains.closed and absf(adjustable.curtains.get_child(0).position.x) > old_span, "resized curtains remain drawn")
	check(bus.invoke_asset_action(loader, "adjustable", "open_curtains"), "UGC open")
	await process_frame
	bus.invoke_asset_action(loader, "adjustable", "toggle_curtains")
	await settle()
	check(adjustable.curtains.closed and adjustable.curtains._draw == 1.0, "rapid reversal settles")
	loader.apply_ugc_state_to_uid("adjustable", 42, {"has_curtains":false}, false)
	adjustable = loader.find_record_by_uid("adjustable")
	check(not adjustable.has("curtains") and not bus.can_invoke_action(loader, "adjustable", "close_curtains"), "bare window has no curtain action")
	check(game.catalog._indoor_win_count == 2, "bare window still admits light")
	print("CURTAIN_CHECK ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
