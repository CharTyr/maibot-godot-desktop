extends SceneTree
## Run after import using --headless --fixed-fps 30, 60 or 120.
var game
var loader: ValleySceneLoader
var life: ValleyAutonomousLifeDirector
var checks := 0
var failures := 0
var completed := {}

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", label)

func _done(cid: String, at: Vector3, arrived: bool, meta: Dictionary) -> void:
	completed[cid] = {"ok": arrived, "at": at, "reason": meta.get("reason", "")}

func _scene(n: int) -> void:
	game.load_scene_by_path(game.world_topology.get_path_at(n - 1), true)
	game.set_solar_hour(15.0)
	for j in 8:
		await process_frame
	game.ensure_nav_graph_baked_now()
	completed.clear()
	for a in loader.resident_actors:
		a.navigation_completed.connect(_done)

func _bench(x: float, width: float = 1.4) -> Node3D:
	await _scene(7)
	game.workbench.active_ugc_params = {"width_m": width}
	_check(not game.workbench.check_placement_overlap_world("ugc_cushioned_bench", Vector3(x, 0.0, 4.6), 0), "clear placement x=%s" % x)
	var node := loader.spawn_block_from_entry({"id":"ugc_cushioned_bench", "inst_uid":"test_bench",
		"pos":[x,0.0,4.6], "ugc_params":{"width_m":width}})
	for j in 5:
		await process_frame
	game.ensure_nav_graph_baked_now()
	return node

func _wait(a: ValleyResidentActor) -> void:
	for tick in range(4800):
		if a.state != ValleyResidentActor.State.WALKING and a.state != ValleyResidentActor.State.HOPPING_TO_SEAT:
			return
		await process_frame
	_check(false, "timed out " + a.char_id)

func _request(cid: String) -> Dictionary:
	completed.erase(cid)
	return game.rpc_daemon._execute_method({}, "resident.navigate_and_interact",
		{"char_id":cid, "target_uid":"test_bench", "action":"sit", "speed_m_s":3.65})

func _routes() -> void:
	for i in [7, 11]:
		await _scene(i)
		var start := Vector3(-0.05, 0.01 if i == 7 else 0.97, -0.05)
		var goal := Vector3(7.95, 1.33, -4.05) if i == 7 else Vector3(11.45, 2.54, -6.05)
		var actor: ValleyResidentActor = loader.resident_actors[0]
		actor.stand_up_to(start, true)
		var r: Dictionary = game.nav_graph.find_path_world(loader.get_world_3d(), start, goal, true)
		_check(r.ok and not r.partial, "%d full route" % i)
		if r.ok and not r.partial:
			actor.follow_nav_waypoints(r.waypoints, 3.2)
			await _wait(actor)
			var d := actor.current_anchor_pos.distance_to(goal)
			_check(completed.get(actor.char_id, {}).get("ok",false) and d < 0.10, "%d reached correct floor, error %.3f m" % [i, d])
		if i == 7:
			for instant in [false, true]:
				var before := actor.current_anchor_pos
				completed.clear()
				actor.walk_to_world_pos(before + Vector3.UP * 1.33, 3.2, instant)
				await _wait(actor)
				_check(completed.get(actor.char_id, {}).get("reason","") == "wrong_level" and actor.current_anchor_pos == before,
					"reject wrong height, instant=%s" % instant)

func _access() -> void:
	for x in [-10.0, 3.0, 5.5]:
		var node := await _bench(x)
		for a in loader.resident_actors:
			var origin := a.last_stand_pos if a.is_seated_or_seating() else a.current_anchor_pos
			var job := _request(a.char_id)
			await _wait(a)
			var anchor := node.to_global(Vector3(0, 0.73, 0.08))
			var ok: bool = job.ok and completed.get(a.char_id, {}).get("ok",false) and a.state == ValleyResidentActor.State.SITTING
			_check(ok and a.occupied_socket_uid == "test_bench:seat_0" and a.current_anchor_pos.distance_to(anchor) < 0.002,
				"from %s x=%s seated at %s" % [a.char_id,x,a.current_anchor_pos])
			if a.is_seated_or_seating():
				loader.interact_with_resident(a, true)
			a.stand_up_to(origin, true)

func _claims() -> void:
	var bench := await _bench(5.5)
	var m := life._find_actor("marina")
	var w := life._find_actor("whale")
	var first := life.trigger_autonomous_step_for("marina", "rest_seat")
	var other := life.trigger_autonomous_step_for("whale", "rest_seat")
	_check(first.ok and first.target_uid == "test_bench" and not other.ok, "one autonomous claim")
	_check(_request("whale").get("reason","") == "seat_unavailable", "RPC respects autonomous claim")
	await _wait(m)
	_check(m.occupied_seat_node == bench and m.state == ValleyResidentActor.State.SITTING and m.reserved_socket_uid().is_empty(), "claim becomes a seat")
	_check(m.current_anchor_pos.distance_to(w.current_anchor_pos) > 1.0, "other resident stays clear")
	_check(_request("whale").get("reason","") == "seat_unavailable", "occupied seat stays unavailable")
	loader.interact_with_resident(m, true)
	m.stand_up_to(Vector3(1.0,0,1.85),true)
	_check(_request("whale").ok and not w.reserved_socket_uid().is_empty(), "RPC claims vacant seat")
	_check(not life.trigger_autonomous_step_for("marina", "rest_seat").ok, "autonomy respects RPC claim")
	bench.position.x += 0.6
	await _wait(w)
	_check(w.reserved_socket_uid().is_empty() and not w.is_seated_or_seating() and completed.get("whale",{}).get("reason","") == "target_moved", "moving furniture cancels walk")
	bench.position.x -= 0.6
	_check(_request("marina").ok, "reclaim after move")
	m._seat_time_left = 0.0
	await _wait(m)
	_check(completed.get("marina",{}).get("reason","") == "reservation_timeout" and m.reserved_socket_uid().is_empty(), "expiry releases seat")
	_check(life.trigger_autonomous_step_for("whale", "rest_seat").ok, "reclaim after expiry")
	life.notify_external_override("whale")
	_check(w.reserved_socket_uid().is_empty() and w.state == ValleyResidentActor.State.STANDING, "override releases seat")
	_check(_request("marina").ok, "reclaim after override")
	loader.remove_block_node(bench)
	for j in 5:
		await process_frame
	_check(m.reserved_socket_uid().is_empty() and not m.is_seated_or_seating() and completed.get("marina",{}).get("reason","") == "target_removed", "delete releases seat")
	bench = await _bench(5.5,2.7)
	m = life._find_actor("marina")
	w = life._find_actor("whale")
	_check(_request("marina").ok and _request("whale").ok and m.reserved_socket_uid() != w.reserved_socket_uid(), "independent slots on long bench")
	await _wait(m)
	await _wait(w)
	_check(m.occupied_seat_node == bench and w.occupied_seat_node == bench and m.occupied_socket_uid != w.occupied_socket_uid, "both seated separately")

func _run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	life = game.autonomy_director
	loader = game.scene_loader
	life.set_enabled(false)
	await _routes()
	await _access()
	await _claims()
	game.queue_free()
	await process_frame
	print("R31_1 ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
