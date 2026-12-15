extends SceneTree

var g
var loader
var fails := 0
var checks := 0

func _initialize():
	call_deferred("run")

func rpc(method, params = {}):
	return g.rpc_daemon._execute_method({}, method, params)

func check(value, label):
	checks += 1
	if not value:
		fails += 1
	print("PASS " if value else "FAIL ", label)

func rec(uid):
	return loader.find_record_by_uid(uid)

func load_room(room):
	loader.load_scene_from_dict(room, "user://surface_check.json", -30.0, 0.0)
	g._post_scene_loaded_sync()

func run():
	g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	g.autonomy_director.set_enabled(false)
	g.load_standalone_scene(2)
	loader = g.scene_loader
	load_room({"type":"indoor", "room_spec":{"width_m":10.0,"depth_m":6.0,"wall_height_m":4.0,"theme":"oak_warm","door_x":0.0},"blocks":[],"residents_ref":[]})
	for i in 6: await process_frame
	var tea = "ugc_ceramic_tea_service"
	var host = rpc("asset.spawn", {"id":"ugc_arched_curio_alcove","pos":[-1.6,0,0.6],"ugc_params":{"width_m":2.25,"tiers":4}}).inst_uid
	var args = {"host_uid":host,"block_id":tea,"plane_index":2}
	var first = rpc("asset.place_on_surface",args)
	check(absf(first.world_pos[1]-1.467)<0.001, "immediate " + str(first.world_pos))
	check(rpc("asset.place_on_surface",args).get("reason")=="surface_occupied", "duplicate")
	for invalid in [{"plane_id":"missing"},{"plane_index":4},{"plane_index":-5},{"plane_index":0.5},{"local_x":20}]:
		var bad = invalid.duplicate()
		bad.merge({"host_uid":host,"block_id":tea})
		check(not rpc("asset.place_on_surface",bad).ok, "reject " + str(bad))
	for i in 14: await process_frame
	rpc("asset.remove", {"inst_uid":first.inst_uid})
	var delayed = rpc("asset.place_on_surface",args)
	check(delayed.world_pos==first.world_pos, "settled " + str(delayed.world_pos))
	var child = delayed.inst_uid
	rpc("asset.transform",{"inst_uid":host,"pos":[1.6,0,0.6],"rot_y":90.0})
	check(rec(child).node.position.distance_to(Vector3(1.62,1.467,0.6))<0.001 and rec(child).data.rot_y==90, "follow +90")
	rpc("editor.undo")
	check(rec(child).node.position.distance_to(Vector3(-1.6,1.467,0.62))<0.001, "undo move")
	rpc("editor.redo")
	check(rec(child).node.position.distance_to(Vector3(1.62,1.467,0.6))<0.001, "redo move")
	rpc("asset.transform",{"inst_uid":child,"pos":[1.62,1.467,0.35],"rot_y":120})
	rpc("asset.transform",{"inst_uid":host,"mirror_x":true})
	check(rec(child).data.mirror_x and absf(rec(child).data.rot_y-60)<0.01 and absf(rec(child).node.position.z-0.85)<0.001,"mirror and local rotation")
	rpc("asset.transform",{"inst_uid":child,"pos":[0,0,1]})
	check(not rec(child).data.has("surface_binding"),"detach")
	rpc("editor.undo")
	check(rec(child).data.has("surface_binding"),"undo detach")
	rpc("asset.remove",{"inst_uid":host})
	check(rec(host).is_empty() and rec(child).is_empty(), "cascade")
	rpc("editor.undo")
	check(not rec(child).is_empty() and loader.surface_children(host).size()==1, "undo cascade")
	rpc("editor.redo")
	check(rec(child).is_empty(),"redo cascade")
	rpc("editor.undo")
	for i in 10: await process_frame
	check(rec(child).node.basis.is_equal_approx(ValleySceneLoader.logical_transform(rec(child)).basis), "mirrored visual basis")
	var save = JSON.parse_string(JSON.stringify(loader.serialize_scene_dict()))
	save.blocks.reverse()
	load_room(save)
	rpc("asset.transform",{"inst_uid":host,"pos":[2,0,1]})
	check(not rec(child).is_empty() and rec(child).node.position.distance_to(Vector3(2.02,1.467,1.25))<0.001,"JSON reload child before host")
	var nofx = rpc("asset.spawn",{"id":"ugc_arched_curio_alcove","pos":[-1.6,0,0.6],"pop_tween":false,"ugc_params":{"width_m":2.25,"tiers":4}}).inst_uid
	var off = rpc("asset.place_on_surface",{"host_uid":nofx,"block_id":tea,"plane_index":-2,"pop_tween":false})
	check(off.world_pos==first.world_pos,"no animation " + str(off.world_pos))
	var shelf = rpc("asset.spawn",{"id":"ugc_bookshelf_curio","pos":[0,0,-1],"ugc_params":{"tiers":4}}).inst_uid
	var prop = rpc("asset.place_on_surface",{"host_uid":shelf,"block_id":tea,"plane_id":"tier_2"}).inst_uid
	var old = rec(prop).node.position
	var blocked = rpc("asset.mutate_ugc",{"inst_uid":shelf,"ugc_params":{"tiers":2}})
	check(blocked.get("reason")=="surface_in_use" and rec(prop).node.position==old,"protect occupied shelf")
	var changed = rpc("asset.mutate_ugc",{"inst_uid":shelf,"ugc_params":{"tiers":5}})
	check(changed.ok and absf(rec(prop).node.position.y-old.y)>0.01 and absf(rec(prop).node.position.y-loader.list_world_surface_planes_for_uid(shelf)[2].world_y)<0.001,"rebuild shelf")
	rpc("editor.undo")
	check(rec(prop).node.position.distance_to(old)<0.001,"undo shelf rebuild")
	var wb = g.workbench
	await physics_frame
	var target = wb._world_to_screen(Vector3(-1.25,1.9,0.625))
	var snap = wb._compute_smart_placement(target,tea,false,0.0,0.0,false,false,[] as Array[RID])
	print("WORKBENCH ",snap)
	check(snap.get("surface_binding",{}).get("host_uid","")==nofx, "workbench ray snap")
	var loose = rpc("asset.spawn",{"id":tea,"pos":[-2,0,1.8],"pop_tween":false}).inst_uid
	wb._begin_grab_on_node(rec(loose).node,false)
	wb._update_active_grab_from_mouse(target,false,false)
	wb._commit_or_revert_active_grab()
	check(rec(loose).data.get("surface_binding",{}).get("host_uid","")==nofx,"commit grab")
	var saved_pos = rec(loose).node.position
	wb._begin_grab_on_node(rec(nofx).node,false)
	wb._update_active_grab_from_mouse(wb._world_to_screen(Vector3(-3,0,1)),false,false)
	check(rec(loose).node.position.distance_to(saved_pos)>0.4,"live grab preview")
	wb._cancel_active_grab()
	check(rec(loose).node.position.distance_to(saved_pos)<0.001,"cancel grab")
	var other = rpc("asset.place_on_surface",{"host_uid":nofx,"block_id":tea,"plane_index":-1,"local_x":-0.3})
	var conflict = rpc("asset.transform",{"inst_uid":other.inst_uid,"pos":rec(loose).data.pos})
	check(conflict.get("reason")=="surface_occupied","move into occupied spot")
	check(not rpc("asset.place_on_surface",{"host_uid":nofx,"block_id":tea,"local_x":"bad"}).ok,"invalid coordinate")
	# Regression (Ablation F1/F2/F3): wall surface-host layer_bits (4|8, no floor obstacle 1) & child-footprint overhang shrink guard
	var wall_lay := ValleySceneLoader.collider_layout("test_wall_shelf", {"mount": "wall", "is_surface_host": true, "aabb": {"min": [-0.7, 0.0, 0.0], "max": [0.7, 0.8, 0.35]}})
	check(int(wall_lay.get("layers", 0)) == (4 | 8), "wall surface host uses pickable+wall layers without floor obstacle 1")
	var shelf_bp := {
		"id": "ugc_test_wall_shelf_f1",
		"name": "测试壁挂层板",
		"category": "wall_mount",
		"archetype": "ugc_primitive_assembly",
		"mount": "wall",
		"is_surface_host": true,
		"param_schema": [{"name": "width_m", "type": "float", "min": 1.0, "max": 2.0, "step": 0.2, "default": 2.0}],
		"primitives": [{"id": "board", "shape": "box", "pos": [0.0, 0.16, 0.16], "size": ["$width_m", 0.06, 0.30], "ramp": "wood_oak"}],
		"surface_planes": [{"id": "tier_0", "y": 0.19, "min_x": "-$width_m * 0.5 + 0.09", "max_x": "$width_m * 0.5 - 0.09", "min_z": 0.04, "max_z": 0.28}]
	}
	loader.catalog.register_ugc_blueprint(shelf_bp, false)
	check(loader.catalog.get_block("ugc_test_wall_shelf_f1").get("rotatable", true) == false, "wall blueprint defaults rotatable=false")
	var ws_uid: String = rpc("asset.spawn", {"id": "ugc_test_wall_shelf_f1", "pos": [-2.0, 1.35, -2.8], "ugc_params": {"width_m": 2.0}}).inst_uid
	var edge_cup: Dictionary = rpc("asset.place_on_surface", {"host_uid": ws_uid, "block_id": tea, "plane_index": 0, "local_x": 0.79})
	check(bool(edge_cup.get("ok", false)), "edge tea placed at x=0.79 on 2.0m shelf")
	var overhang_shrink: Dictionary = loader.apply_ugc_state_to_uid(ws_uid, -1, {"width_m": 1.8}, false)
	check(not bool(overhang_shrink.get("ok", true)) and String(overhang_shrink.get("reason", "")) == "surface_in_use", "child footprint overhang blocks 2.0m->1.8m shrink")
	rpc("asset.remove", {"inst_uid": edge_cup.inst_uid})
	var clean_shrink: Dictionary = loader.apply_ugc_state_to_uid(ws_uid, -1, {"width_m": 1.0}, false)
	check(bool(clean_shrink.get("ok", false)) and float(rec(ws_uid).surface_planes[0].max_x) < 0.45, "declarative surface_planes recompute after shrink")
	print("SURFACE checks ",checks," failures ",fails)
	g.queue_free()
	await process_frame
	quit(1 if fails else 0)
