extends SceneTree
# Optional Forward+ capture. Headless mode verifies the identical navigation route.
var g
var n := 0
var save_frames := false
var errors := 0

func _initialize():
	call_deferred("run")

func frame():
	if save_frames:
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png("user://foundation_reel/%04d.png" % n) != OK:
			errors += 1
	else:
		await process_frame
	n += 1

func hold(frames):
	for i in frames:
		await frame()

func walk(actor,goal):
	var route = g.nav_graph.find_path_world(g.sub_viewport.find_world_3d(),actor.current_anchor_pos,goal,true)
	if not route.get("ok",false) or route.get("partial",true):
		print("NO ROUTE ",goal)
		errors += 1
		return
	actor.follow_nav_waypoints(route.waypoints,3.05)
	for i in 180:
		await frame()
		if actor.active_nav_waypoints.is_empty(): break
	print(n," arrive ",actor.current_anchor_pos," goal ",goal)
	if actor.current_anchor_pos.distance_to(goal)>0.35:
		errors += 1

func run():
	save_frames = "--capture" in OS.get_cmdline_user_args()
	if save_frames:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://foundation_reel"))
	g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	g.autonomy_director.set_enabled(false)
	g.load_standalone_scene(9)
	g.set_solar_hour(10.45)
	g.pixel_cam.size = 12.5
	g.cam_target_pos = Vector3(-2.4,3.05,-1)
	g.cam_desired_target_pos = g.cam_target_pos
	g._snap_camera_to_texel_grid()
	for i in 10: await process_frame
	g.ensure_nav_graph_baked_now()
	var a = g.scene_loader.resident_actors[2]
	await hold(12)
	await walk(a,Vector3(-4.05,0,-1.25))
	await walk(a,Vector3(-1.8,0,-1.25))
	await hold(8)
	await walk(a,Vector3(0.65,0,-1.25))
	await walk(a,Vector3(0.65,0,3.80))
	await hold(16)
	print("REEL ",n," errors ",errors)
	g.queue_free()
	await process_frame
	quit(1 if errors else 0)
