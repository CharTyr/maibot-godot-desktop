extends SceneTree

var g
var l
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(ok, label):
	print("PASS " if ok else "FAIL ", label)
	checks += 1
	if not ok:
		failures += 1

func room(data):
	l.load_scene_from_dict(data, "user://seat_check.json",-30,0)
	g._post_scene_loaded_sync()
	for i in 8: await process_frame

func bench():
	return l.find_record_by_uid("bench")

func correct():
	var a = l.resident_actors[0]
	var b = l.resident_actors[1]
	if a.occupied_seat_node != bench().node or b.occupied_seat_node != bench().node:
		return false
	if a.occupied_socket_uid != "bench:seat_0" or b.occupied_socket_uid != "bench:seat_1":
		return false
	for i in 2:
		var off = bench().dynamic_sockets[i].offset
		var expected = bench().node.to_global(Vector3(off[0],off[1],off[2]))
		if expected.distance_to(l.resident_actors[i].current_anchor_pos)>0.001:
			return false
	return true

func run():
	g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	g.autonomy_director.set_enabled(false)
	g.load_standalone_scene(2)
	l = g.scene_loader
	await room({"type":"indoor","room_spec":{"width_m":16,"depth_m":10,"wall_height_m":4,"theme":"oak_warm","door_x":0},
		"blocks":[{"id":"ugc_cushioned_bench","inst_uid":"bench","pos":[0,0,0],"ugc_params":{"width_m":2.7}}],
		"residents_ref":[{"sprite":"clover_sit.png","pos":[-0.58,0.73,0.08]},{"sprite":"marina_sit.png","pos":[0.58,0.73,0.08]}]})
	check(correct(),"two original seats")
	g.workbench.execute_nondestructive_transform("bench",Vector3(3,0,1),90,true,true)
	await create_timer(0.32).timeout
	check(correct(),"rotate mirror and move")
	g.workbench.perform_undo()
	await create_timer(0.32).timeout
	check(correct(),"undo")
	g.workbench.perform_redo()
	await create_timer(0.32).timeout
	check(correct(),"redo")
	var result = g.workbench.execute_ugc_mutation_with_history("bench",-1,{"width_m":4.2},false,true)
	await create_timer(0.32).timeout
	check(result.ok and correct(),"expand occupied bench")
	var save = JSON.parse_string(JSON.stringify(l.serialize_scene_dict()))
	await room(save)
	check(correct(),"JSON restores two seats")
	var denied = l.apply_ugc_state_to_uid("bench",-1,{"width_m":1.4},false)
	check(not denied.ok and denied.get("reason")=="seat_in_use" and correct(),"refuse to remove occupied seat")
	var a = l.resident_actors[0]
	var b = l.resident_actors[1]
	l.interact_with_resident(a,true)
	check(bench().capabilities.state.get("occupied",false) and bench().capabilities.state.get("occupant_id","")==b.char_id,"second sitter still counted")
	l.interact_with_resident(b,true)
	check(not bench().capabilities.state.get("occupied",true),"last sitter releases seat")
	var small = l.apply_ugc_state_to_uid("bench",-1,{"width_m":1.4},false)
	check(small.ok,"resize after everyone leaves")
	var expand = g.workbench.execute_ugc_mutation_with_history("bench",-1,{"width_m":2.7},false,true)
	var seat = l.find_nearest_seat_anchor(bench().node.position,INF,true,b,bench().node,"bench:seat_1")
	b.sit_at_socket(seat,true)
	g.scene_loader.capability_bus.notify_seat_occupancy(l,bench().node,true,b.char_id)
	var counts = g.workbench.history_ctrl.get_history_counts()
	var blocked = g.workbench.perform_undo()
	check(expand.ok and not blocked.ok and counts==g.workbench.history_ctrl.get_history_counts(),"blocked undo keeps history")
	l.interact_with_resident(b,true)
	check(g.workbench.perform_undo().ok and bench().dynamic_sockets.size()==1,"retry undo after vacancy")
	print("SEATS ",checks," failures ",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)
