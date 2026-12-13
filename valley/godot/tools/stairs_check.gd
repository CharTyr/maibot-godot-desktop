extends SceneTree

func _initialize():
	call_deferred("run")

func run():
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(9)
	game.set_solar_hour(10.45)
	for i in 6:
		await physics_frame
	game.ensure_nav_graph_baked_now()
	var actor = game.scene_loader.resident_actors[0]
	var world = game.sub_viewport.find_world_3d()
	var failed := 0
	var capture := "--capture" in OS.get_cmdline_user_args()
	var starts := [Vector3(1,0,5), Vector3(-0.09,1.32,-6.25), Vector3(-0.20,1.32,-6.25), Vector3(0.05,1.32,-6.25)]
	for start in starts:
		var long_walk: bool = start.z > 0
		var landing := Vector3(0.61 if long_walk else start.x,4.586,-9.7)
		actor._enter_standing_immediate(start)
		for goal in [landing,start]:
			var route = game.nav_graph.find_path_world(world,actor.current_anchor_pos,goal,true)
			print("PLAN ",route)
			if not route.ok or route.partial:
				failed += 1
				break
			actor.follow_nav_waypoints(route.waypoints,3.2)
			for i in range(450):
				await process_frame
				if actor.active_nav_waypoints.is_empty():
					break
			print("ARRIVE ",actor.current_anchor_pos," expected ",goal)
			if absf(actor.current_anchor_pos.y-goal.y)>0.10 or actor.current_anchor_pos.distance_to(goal)>0.46 or not actor.active_nav_waypoints.is_empty():
				failed += 1
			if long_walk and capture:
				for i in 4:
					await RenderingServer.frame_post_draw
				var file := "user://landing.png" if goal == landing else "user://market.png"
				print("FRAME ", ProjectSettings.globalize_path(file))
				if root.get_texture().get_image().save_png(file) != OK:
					failed += 1
		if capture:
			break
	print("STAIRS failures ",failed)
	game.queue_free()
	await process_frame
	quit(1 if failed else 0)
