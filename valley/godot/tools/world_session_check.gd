extends SceneTree
## In-memory state, save failure, undo, and guest isolation. Always use a private slot.
var failures := 0

class FailedStore:
	func save_world(_world: Dictionary, _options: Dictionary = {}) -> Dictionary:
		return {"ok": false, "reason": "test_write_failed"}


func _initialize() -> void:
	call_deferred("_run")


func check(passed: bool, label: String) -> void:
	if not passed:
		failures += 1
	print("PASS " if passed else "FAIL ", label)


func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	game.set("force_legacy_world", true)
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	var loader: ValleySceneLoader = game.scene_loader
	var rpc: ValleyAgentRpcDaemon = game.rpc_daemon
	var session = game.world_session
	var wb: SummerhouseWorkbench = game.workbench
	check(session.store == null, "embedded game starts isolated")
	# Exercise the player's actual physics ray against the outdoor door.
	await physics_frame
	await physics_frame
	var door_id := "door_oak_entry_01"
	var door := loader.find_record_by_uid(door_id)
	var shape: CollisionShape3D = door.node.find_children("*", "CollisionShape3D", true, false)[0]
	var pixel: Vector2 = game.pixel_cam.unproject_position(shape.global_position)
	var screen: Vector2 = pixel * game.get_viewport_rect().size / Vector2(game.VP_W, game.VP_H)
	check(game._raycast_portal(screen) == door.data.portal_to, "player ray hits unlocked door")
	loader.capability_bus.invoke_asset_action(loader, door_id, "toggle_lock")
	check(game._raycast_portal(screen).is_empty(), "player ray blocked by lock")
	loader.capability_bus.invoke_asset_action(loader, door_id, "toggle_lock")
	game.load_standalone_scene(1)
	var room := loader.current_scene_path
	var lamp := "floor_lamp_11"
	var initial := FileAccess.get_sha256(room)
	var guest := {"scene": loader.serialize_scene_dict()}
	loader.capability_bus.invoke_asset_action(loader, lamp, "turn_off")
	var actor: ValleyResidentActor = rpc._find_resident("asya")
	actor.equip_handheld_prop(loader.catalog, "book")
	actor.walk_to_world_pos(Vector3(1.25, 0.0, -1.5), 4.6, true)
	game.load_standalone_scene(6)
	game.load_standalone_scene(1)
	actor = rpc._find_resident("asya")
	check(actor.equipped_prop_id == "book" and actor.current_anchor_pos.distance_to(Vector3(1.25, 0, -1.5)) < 0.1, "standing resident position and prop")
	check(not loader.find_record_by_uid(lamp).capabilities.state.powered, "no undo history needed")
	wb.paint_indoor_floor_zone(-4, -2, 0, 2, "blush_walnut")
	check(not game.load_scene_by_path("res://scenes_data/missing.json"), "reject missing scene")
	check(wb.get_history_counts().undo_count == 1 and loader.current_scene_path == room, "failed switch preserves history")
	check(game.visit_home_bundle_dict(guest).ok, "visit home")
	check(loader.find_record_by_uid(lamp).capabilities.state.powered, "guest state is independent")
	game.load_standalone_scene(1)
	check(not loader.find_record_by_uid(lamp).capabilities.state.powered and wb.perform_undo().ok, "return restores local room and undo")
	var action := {"target_uid": lamp, "action": "toggle_power", "request_id": "retry"}
	session.store = FailedStore.new()
	var failed := rpc._execute_method({}, "asset.invoke_action", action)
	check(not failed.ok and failed.reason == "test_write_failed", "failed commit reported")
	check(not loader.find_record_by_uid(lamp).capabilities.state.powered and session.settlements.is_empty(), "rollback state and receipt")
	wb._save_json_now()
	check(wb.toast_label.text.contains("失败"), "workbench reports failed write")
	session.store = null
	var retry := rpc._execute_method({}, "asset.invoke_action", action)
	check(retry.ok and retry.state.powered and not retry.durable, "retry executes once after failure")
	check(rpc._execute_method({}, "asset.invoke_action", action).replayed, "duplicate returns receipt")

	# Nested commit_gameplay_op + scene reconciler + registered module rollback on save failure
	var econ_mod = preload("res://scripts/valley_economy.gd").new()
	session.register_gameplay_module("economy", econ_mod)
	var recon_log: Array[String] = []
	session.set_scene_reconciler(func(_l: ValleySceneLoader, phase: String) -> void:
		recon_log.append(phase)
	)
	var bal_before: int = econ_mod.get_balance("player")
	var j_before: int = session.journal_ledger.entries.size()
	var lamp_before: bool = bool(loader.find_record_by_uid(lamp).capabilities.state.powered)
	session.store = FailedStore.new()
	var nested_fail: Dictionary = session.commit_gameplay_op(loader, 12.0, func() -> Dictionary:
		econ_mod.credit("player", 250, "nested_test_credit")
		loader.capability_bus.invoke_asset_action(loader, lamp, "toggle_power")
		session.commit_journal_fact(loader, 12.0, {
			"kind": "nested_live_test",
			"char_id": "clover",
			"summary": "嵌套失败测试记录",
			"source": "player",
			"outcome": "completed",
		})
		return {"ok": true}
	)
	check(not bool(nested_fail["ok"]) and bool(nested_fail.get("rolled_back", false)), "nested live commit_gameplay_op fails and rolls back")
	check(bool(loader.find_record_by_uid(lamp).capabilities.state.powered) == lamp_before, "nested rollback restored live lamp state")
	check(econ_mod.get_balance("player") == bal_before, "nested rollback restored registered economy module")
	check(session.journal_ledger.entries.size() == j_before, "nested rollback restored journal ledger")
	check(recon_log.has("commit") and recon_log.has("rollback"), "scene reconciler invoked on commit and rollback")
	session.store = null
	session.set_scene_reconciler(Callable())

	# Real-time clock sovereignty: capture() must not overwrite solar_hour when realtime_clock_enabled=true
	session.set_realtime_clock_enabled(true)
	session.solar_hour = 9.25
	session.capture(loader, 21.5)
	check(is_equal_approx(session.solar_hour, 9.25), "realtime clock prevents capture() from overwriting solar_hour with preview hour")
	session.set_realtime_clock_enabled(false)

	# Deterministic weather exclusivity: nature.advance() must not overwrite deterministic weather values
	var nat = game.nature
	game.load_standalone_scene(6)
	nat.set_deterministic_model_enabled(true)
	nat.rain = 0.72
	nat.wet = 0.85
	nat.cover = 0.64
	nat.wind = 0.51
	nat.advance(120.0)
	check(not nat.automatic and is_equal_approx(nat.rain, 0.72) and is_equal_approx(nat.wet, 0.85), "deterministic_model_enabled prevents legacy timer from overwriting weather")
	nat.set_deterministic_model_enabled(false)
	game.load_standalone_scene(1)
	# The body can be batched, but each hearth owns a separate flame.
	var hearth := loader.find_record_by_uid("hearth_grand_03")
	var second := loader.spawn_block_from_entry({"id": "in_hearth_grand", "inst_uid": "second_hearth",
		"pos": [4, 0, 3], "state": {"active_heat": false}})
	loader.rebuild_multimesh_batches()
	var flame := hearth.node.get_node_or_null("HearthFlame") as MeshInstance3D
	var other_flame := second.get_node_or_null("HearthFlame") as MeshInstance3D
	check(is_instance_valid(flame) and is_instance_valid(other_flame), "fire meshes imported")
	if is_instance_valid(flame) and is_instance_valid(other_flame):
		check(flame.is_visible_in_tree() and not other_flame.is_visible_in_tree(), "independent flames after batching")
		loader.capability_bus.invoke_asset_action(loader, "hearth_grand_03", "deactivate_heat")
		loader.capability_bus.invoke_asset_action(loader, "second_hearth", "activate_heat")
		for i in range(12):
			await process_frame
		loader.rebuild_multimesh_batches()
		check(not flame.is_visible_in_tree() and other_flame.is_visible_in_tree(), "batch rebuild preserves swapped flames")
	check(FileAccess.get_sha256(room) == initial, "template unchanged")
	game.queue_free()
	await process_frame
	print("WORLD_SESSION failures=", failures)
	quit(1 if failures else 0)
