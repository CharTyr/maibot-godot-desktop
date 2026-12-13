extends SceneTree
var failures := 0
func check(label, passed, detail):
	print("CHECK ", "PASS " if passed else "FAIL ",label," ",detail)
	if not passed: failures += 1
var main
var world
func _initialize(): call_deferred("run")
func settle():
	for i in range(6):
		await physics_frame
		await process_frame
func run():
	for mode in ['guest','same','local','lamp']:
		main=load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		world=main.scene_loader
		var w=main.workbench
		main.autonomy_director.set_enabled(false)
		main.load_standalone_scene(1)
		await settle()
		if mode=='lamp':
			await lamp_route(true)
			await lamp_route(false)
			await lamp_route(false, true)
		else:
			var guest={"scene":world.serialize_scene_dict()}
			var original = world.room_spec.get("floor_zones", []).duplicate(true)
			var expected = RoomShellBuilder.normalize_floor_zones(world.room_spec)
			expected.append({"min_x": -4.0, "max_x": -2.0, "min_z": 0.0, "max_z": 2.0, "theme": "blush_walnut"})
			w.paint_indoor_floor_zone(-4,-2,0,2,"blush_walnut")
			print("QA PRE ",mode," ",w.get_history_counts()," ",world.room_spec.get('floor_zones',[]))
			if mode=='guest': main.visit_home_bundle_dict(guest,false)
			if mode=='local': main.load_standalone_scene(0)
			await settle()
			main.load_standalone_scene(1)
			await settle()
			var zones=world.room_spec.get('floor_zones',[]).duplicate(true)
			var counts=w.get_history_counts()
			var undo=w.perform_undo()
			var restored = world.room_spec.get('floor_zones', []) == original
			var redo=w.perform_redo()
			check(mode+" preserved",zones == expected,zones)
			check(mode+" undo/redo",counts.undo_count==1 and undo.get("ok",false) and restored and redo.get("ok",false) and world.room_spec.get("floor_zones",[])==zones,[counts,undo,redo])
			if mode == "local":
				w.perform_undo()
				main.load_standalone_scene(0)
				await settle()
				main.load_standalone_scene(1)
				await settle()
				check("redo after second return",w.get_history_counts().redo_count==1 and w.perform_redo().ok and world.room_spec.floor_zones==zones,w.get_history_counts())
		main.queue_free()
		await process_frame
	print("REGRESSION FAILURES ",failures)
	quit(1 if failures else 0)
func lamp_route(blocked:bool, move_lamp:bool=false):
	var blocks = [{"id":"in_floor_lamp","inst_uid":"lamp_test","pos":[5,0,0],"rot_y":0,"state":{"powered":false}}]
	for z in [-5,-2.5,0,2.5,5]:
		blocks.append({"id":"ugc_partition_shaker_wall","pos":[0,0,z],"rot_y":90,"ugc_params":{"width_m":2.8}})
	if not blocked:
		blocks.resize(1)
	var room = {"type":"indoor","room_spec":{"width_m":18.6,"depth_m":11.4,"wall_height_m":5.85,"theme":"oak_warm"},"blocks":blocks,"residents_ref":[{"sprite":"asya_front.png","pos":[-5,0,0]}]}
	world.load_scene_from_dict(room,"user://wall_check.json",-30,0)
	main._post_scene_loaded_sync()
	await settle()
	main.ensure_nav_graph_baked_now()
	var a = world.resident_actors[0]
	var lamp = world.find_record_by_uid("lamp_test")
	var point = main.nav_graph.compute_asset_approach_point(world,lamp,a.position)
	if not point.get("ok",false):
		check("approach",false,point)
		return
	var path = main.nav_graph.find_path_world(world.get_world_3d(),a.position,point.approach_pos,true)
	main.set_solar_hour(20.0)
	if move_lamp:
		var job = main.autonomy_director.trigger_autonomous_step_for("asya","lighting_tender",false)
		check("began reachable job",job.get("ok",false),job)
		var before = main.autonomy_director._recent_events.size()
		lamp.node.position.x += 1.0
		for j in range(155): await process_frame
		check("moved lamp rejects stale arrival",not lamp.data.state.powered and main.autonomy_director._recent_events.size()==before,lamp.data.state)
		return
	main.autonomy_director.set_enabled(true)
	for i in range(390): await process_frame
	var dist=a.current_anchor_pos.distance_to(lamp.node.position)
	check("autonomy blocked" if blocked else "autonomy open",(not lamp.data.state.powered and main.autonomy_director._recent_events.is_empty() and path.get("partial",false)) if blocked else (lamp.data.state.powered and dist<2.5),[dist,lamp.data.state])
	print("QA LAMP ",path.get("partial",false)," ",a.current_anchor_pos," ",lamp.data.state," ",main.autonomy_director._recent_events)
	main.autonomy_director.set_enabled(false)
