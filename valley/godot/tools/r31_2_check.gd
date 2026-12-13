extends SceneTree
## Run with --headless --fixed-fps 30, 60 or 120 after importing the project.
var game
var a: ValleyResidentActor
var b: ValleyResidentActor
var done := {}
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", label)


func _done(cid: String, _at: Vector3, arrived: bool, meta: Dictionary) -> void:
	done[cid] = "arrived" if arrived else meta.get("reason", "failed")


func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


# Minimum separation over each frame, including the line between samples.
func _walk(label: String, start: Vector3, goal: Vector3, second: Vector3,
		end: Vector3, speed: float, speed_b: float, gap: float,
		bridge := false, blocked := false, seated := false) -> void:
	a.stand_up_to(start, true)
	if not seated:
		b.stand_up_to(second, true)
	done.clear()
	a.walk_to_world_pos(goal, speed)
	if speed_b > 0.0:
		b.walk_to_world_pos(end, speed_b)
	var prev_a := a.position
	var prev_b := b.position
	var closest := INF
	var on_deck := true
	var smooth := true
	var elapsed := 0.0
	var wait_time := 0.0
	var path := 0.0
	while elapsed < 10.0:
		await process_frame
		var dt := a.get_process_delta_time()
		elapsed += dt
		var r := _xz(prev_a - prev_b)
		var change := _xz(a.position - b.position) - r
		var t := clampf(-r.dot(change) / maxf(change.length_squared(), 1e-10), 0, 1)
		closest = minf(closest, (r + change * t).length())
		var step := _xz(a.position - prev_a).length()
		path += step
		if step > speed * dt + 0.001 or _xz(b.position - prev_b).length() > speed_b * dt + 0.001:
			smooth = false
		if bridge:
			for pos in [a.position, b.position]:
				if absf(pos.z - 3.0) > 0.96 or absf(pos.y - 0.4) > 0.01:
					on_deck = false
		prev_a = a.position
		prev_b = b.position
		wait_time = maxf(wait_time, maxf(a._passing.waiting, b._passing.waiting if speed_b > 0.0 else 0.0))
		if a.state != a.State.WALKING and b.state != b.State.WALKING:
			break
	_check(closest >= gap, "%s min %.3f m" % [label, closest])
	_check(smooth and path < start.distance_to(goal) * 1.35, label + " bounded steps and detour")
	if absf(second.y - start.y) > 1.0:
		_check(closest < 0.01, "no detour for a different floor")
	if bridge:
		_check(on_deck, label + " on deck")
	if blocked:
		_check(done.get(a.char_id) == "resident_blocked" and wait_time >= 2.39, "%s timeout %.3f s, %s" % [label, wait_time, done.get(a.char_id)])
	else:
		_check(done.get(a.char_id) == "arrived" and a.position.distance_to(goal) < 0.081 and wait_time < 0.6,
			"%s reached in %.2f s" % [label, elapsed])
	if speed_b > 0.0:
		_check(done.get(b.char_id) == "arrived" and b.position.distance_to(end) < 0.081, label + " second reached")
	else:
		_check(b.position.is_equal_approx(second), label + " stationary resident unmoved")


# A temporary obstruction can clear, or an Agent can supersede a walk.
func _resume(p: Vector3, q: Vector3, redirect: bool) -> void:
	a.stand_up_to(p, true)
	b.stand_up_to(q, true)
	done.clear()
	a.walk_to_world_pos(q, 2.65)
	var elapsed := 0.0
	while a.state == a.State.WALKING and a._passing.waiting < 0.3 and elapsed < 6.0:
		await process_frame
		elapsed += a.get_process_delta_time()
	_check(a._passing.waiting >= 0.3 and not a._stride._active, "feet planted while waiting")
	if redirect:
		a.walk_to_world_pos(p, 2.65)
		_check(a._passing.waiting == 0.0 and a._passing.speed_scale == 1.0, "redirect clears wait")
	else:
		b.walk_to_world_pos(q + Vector3.BACK * 2.8, 2.8)
	while (a.state == a.State.WALKING or b.state == b.State.WALKING) and elapsed < 11.0:
		await process_frame
		elapsed += a.get_process_delta_time()
	_check(done.get(a.char_id) == "arrived" and a.position.distance_to(p if redirect else q) < 0.081,
		"redirect reached" if redirect else "resume after obstruction clears")


func _run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(6)
	for i in 8:
		await process_frame
	a = game.autonomy_director._find_actor("marina")
	b = game.autonomy_director._find_actor("whale")
	a.navigation_completed.connect(_done)
	b.navigation_completed.connect(_done)
	var p := Vector3(5.05,0.01,6.65)
	var q := Vector3(12.75,0.01,6.65)
	await _walk("head-on", p, q, q, p, 2.65, 2.65, 1.80)
	var n := Vector3(10.1,0.01,5.05)
	var s := Vector3(10.1,0.01,11.25)
	await _walk("north-south", n, s, s, n, 2.65, 2.65, 1.80)
	await _walk("cross", Vector3(7.7,0.01,4.95), Vector3(12.7,0.01,9.95),
		Vector3(12.7,0.01,4.95), Vector3(7.7,0.01,9.95), 2.8, 2.8, 1.60)
	await _walk("idle", p, q, (p+q)*0.5, q, 2.65, 0.0, 1.4)
	await _walk("follow", p, q, p+Vector3.RIGHT*2, q+Vector3.RIGHT*1.6, 3.9, 1.75, 1.23)
	await _walk("occupied", p, q, q, q, 2.65, 0.0, 0.85, false, true)
	await _walk("other level", p, q, (p+q)*0.5 + Vector3.UP*1.33, q, 2.65, 0.0, 0.0)
	await _resume(p, q, false)
	await _resume(p, q, true)
	var left := Vector3(-6.85,0.4,3)
	var right := Vector3(-3.15,0.4,3)
	await _walk("bridge", left, right, right, left, 1.55, 1.55, 1.30, true)
	await _walk("bridge idle", left, right, Vector3(-5,0.4,3), right, 2.65, 0.0, 0.78, true)
	await _walk("bridge unequal", left, right, right, left, 5.1, 2.3, 1.22, true)
	var loader: ValleySceneLoader = game.scene_loader
	var seat := loader.spawn_block_from_entry({"id":"ugc_cushioned_bench", "inst_uid":"passing_bench",
		"pos":[8.8,0.0,6.0], "ugc_params":{"width_m":1.4}})
	for i in 5:
		await process_frame
	var info := loader.find_nearest_seat_anchor(seat.position, INF, true, b, seat)
	_check(not info.is_empty(), "bench socket")
	if not info.is_empty():
		b.sit_at_socket(info, true)
		var at := b.position
		await _walk("seated", Vector3(p.x,0.01,at.z+1.0), Vector3(q.x,0.01,at.z+1.0), at, at,
			2.65, 0.0, 1.38, false, false, true)
		_check(b.state == b.State.SITTING and b.occupied_socket_uid == info.socket_uid, "seat retained")
	print("R31_2 %d checks, %d failures" % [checks, failures])
	game.queue_free()
	await process_frame
	quit(int(failures > 0))
