extends SceneTree
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func expect(ok, label):
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ",label)

func run():
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(0)
	var residents = game.scene_loader.resident_actors
	expect(residents.size() == 4, "resident count")
	for actor in residents:
		actor.set_process(false)
		var stride = actor._stride
		var id = actor.char_id
		for direction in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
			stride.reset()
			var source = actor.tex_back if direction==Vector2.UP else actor.tex_front
			var frames = {}
			var left = false
			var right = false
			var rig = stride.RIG[id][int(direction==Vector2.UP)]
			for i in 12:
				stride.advance(direction*stride.STEP_M/6.0,0.0)
				var texture = stride.frame(id,source)
				frames[texture] = true
				var img = texture.get_image()
				var sole = [false,false]
				for x in img.get_width():
					if img.get_pixel(x,45).a > 0.5:
						sole[int(x>=(rig.x+rig.y+5)/2)] = true
				expect(sole[0] or sole[1],id+" grounded")
				left = left or (sole[0] and not sole[1])
				right = right or (sole[1] and not sole[0])
			expect(frames.size()==12,id+" complete cycle")
			if direction.x==0:
				expect(left and right,id+" alternating feet")
			stride.advance(Vector2.ZERO,0.0)
			expect(stride.frame(id,source)==source,id+" blocked")
		for fps in [30,60,120]:
			stride.reset()
			for i in fps: stride.advance(Vector2(0,-2.0/fps),0.0)
			expect(stride.pose_index()==4 and stride._back,id+" consistent across FPS")
		print("STRIDE ",id," four directions and three frame rates")
	game.load_standalone_scene(9)
	for i in 10: await process_frame
	game.ensure_nav_graph_baked_now()
	var a = game.scene_loader.resident_actors[2]
	a.equip_handheld_prop(game.catalog,"umbrella")
	var drift := 0.0
	var regressions := 0
	var floor_error := 0.0
	var roll := 0.0
	for goal in [Vector3(-4.05,0,-1.25),Vector3(-1.8,0,-1.25),Vector3(0.65,0,-1.25),Vector3(0.65,0,3.80)]:
		var route = game.nav_graph.find_path_world(game.sub_viewport.find_world_3d(),a.current_anchor_pos,goal,true)
		expect(route.ok and not route.partial,"route")
		var origin: Vector3 = a.current_anchor_pos
		a.follow_nav_waypoints(route.waypoints,3.05)
		for i in 180:
			await process_frame
			if i == 0 and a.current_anchor_pos.distance_to(goal)>origin.distance_to(goal)+0.001:
				regressions += 1
			floor_error = maxf(floor_error, a.position.distance_to(a.current_anchor_pos))
			roll = maxf(roll,absf(a.sprite_mi.rotation.z))
			drift = maxf(drift,absf(a.shadow_mi.position.y-0.022))
			if a.active_nav_waypoints.is_empty(): break
		expect(a.current_anchor_pos.distance_to(goal)<0.35,"arrival")
		expect(a.equipped_prop_id=="umbrella","umbrella")
	expect(regressions==0,"no first step away from goal on this route")
	expect(floor_error<0.0001 and roll<0.0001 and drift<0.0001,"no roll or vertical drift")
	print("ROUTE initial reverse steps ",regressions," bob ",floor_error," roll ",roll," shadow ",drift)
	print("STRIDE ",checks," failures ",failures)
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
