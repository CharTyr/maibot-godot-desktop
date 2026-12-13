extends SceneTree
# Captures two real walks, separated by a pause. The first includes a turn.
var game
var actor
var frame_id := 0
var capture := false
var output := "user://turn_final/"
var failures := 0

func _initialize():
	call_deferred("run")

func frame():
	if capture:
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(output+"%04d.png" % frame_id) != OK:
			failures += 1
	else:
		await process_frame
	frame_id += 1

func hold(n):
	for i in n: await frame()

func walk(destinations):
	var path: Array[Vector3] = []
	var pos = actor.current_anchor_pos
	for dest in destinations:
		var route = game.nav_graph.find_path_world(game.sub_viewport.find_world_3d(),pos,dest,true)
		if not route.get("ok",false) or route.get("partial",true):
			print("NO ROUTE ",dest)
			failures += 1
			return
		path.append_array(route.waypoints)
		pos = path.back()
	print("ROUTE ",path)
	actor.follow_nav_waypoints(path,3.05)
	var first := 0.0
	var peak := 0.0
	var corner := INF
	var last := 0.0
	for i in 1000:
		var start = actor.current_anchor_pos
		await frame()
		var speed: float = start.distance_to(actor.current_anchor_pos) / actor.get_process_delta_time()
		if speed > 0.0001:
			if first == 0.0: first = speed
			peak = maxf(peak, speed)
			last = speed
			if actor.current_anchor_pos.distance_to(destinations.front()) < 0.4:
				corner = minf(corner, speed)
		elif first > 0.0 and not actor.active_nav_waypoints.is_empty():
			failures += 1
		if capture: print("TRACK ",frame_id," ",actor.current_anchor_pos," ",speed)
		if actor.active_nav_waypoints.is_empty(): break
	print("ARRIVED ",frame_id," ",actor.current_anchor_pos)
	print("SPEED first/peak/corner/last ",Vector4(first,peak,corner,last))
	if actor.current_anchor_pos.distance_to(destinations.back()) > 0.09 or not actor.active_nav_waypoints.is_empty():
		failures += 1
	if first <= 0 or first > 1.0 or absf(peak - 3.05) > 0.01 or corner >= 2.6 or last >= 1.8:
		failures += 1
	if actor.sprite_mi.position != Vector3.ZERO: failures += 1

func run():
	capture = "--capture" in OS.get_cmdline_user_args()
	if capture: DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(9)
	game.set_solar_hour(15.5)
	game.pixel_cam.size = 8.4
	game.cam_target_pos = Vector3(-2.65,1.95,3.5)
	game.cam_desired_target_pos = game.cam_target_pos
	game._snap_camera_to_texel_grid()
	for i in 10: await process_frame
	game.ensure_nav_graph_baked_now()
	actor = game.scene_loader.resident_actors[2]
	actor._enter_standing_immediate(Vector3(-6.0,0.01,4.95))
	await hold(9)
	await walk([Vector3(0.85,0,4.95),Vector3(0.85,0,0.55)])
	await hold(12)
	await walk([Vector3(0.85,0,4.95),Vector3(-4.0,0,4.95)])
	await hold(12)
	print("TURN REEL ",frame_id," errors ",failures)
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
