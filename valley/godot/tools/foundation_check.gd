extends SceneTree

var game
var loader
var wb
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(ok, label):
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", label)

func settle():
	for i in 14:
		await process_frame

func compare_grid(label):
	game.ensure_nav_graph_baked_now()
	var climbs = game.nav_graph.climb_edge_count
	var mask = game.nav_graph.neighbor_mask.duplicate()
	var free = game.nav_graph.walkable.duplicate()
	var heights = game.nav_graph.heights_y.duplicate()
	game.rebake_nav_graph_now()
	var diff = 0
	for i in mask.size():
		if mask[i] != game.nav_graph.neighbor_mask[i] or free[i] != game.nav_graph.walkable[i] or absf(heights[i]-game.nav_graph.heights_y[i]) > 0.001:
			diff += 1
	check(diff == 0 and climbs == game.nav_graph.climb_edge_count, label+" / cells different "+str(diff))

func run():
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(2)
	loader = game.scene_loader
	wb = game.workbench
	loader.load_scene_from_dict({"type":"indoor","room_spec":{"width_m":16.0,"depth_m":10.0,"wall_height_m":4.0,"theme":"oak_warm","door_x":0.0},"blocks":[],"residents_ref":[]},"user://foundation_check.json",-30.0,0.0)
	game._post_scene_loaded_sync()
	await settle()
	game.rebake_nav_graph_now()
	var shelf = loader.spawn_block_from_entry({"id":"ugc_bookshelf_curio","pos":[-4,0,0],"ugc_params":{"width_m":4.8,"tiers":4}},true)
	var body = shelf.get_node("CatalogBody")
	check(body.global_basis.is_equal_approx(Basis.IDENTITY),"spawn keeps collider at design size")
	await settle()
	compare_grid("wide UGC")
	wb._begin_grab_on_node(shelf,false)
	var mouse = wb._world_to_screen(Vector3(4,0,0))
	wb._update_active_grab_from_mouse(mouse,false,false)
	wb._commit_or_revert_active_grab()
	await settle()
	check(shelf.position.x>3.5,"drag crosses room")
	compare_grid("drag clears old location")
	wb.perform_undo()
	await settle()
	compare_grid("undo")
	wb.perform_redo()
	await settle()
	compare_grid("redo")
	loader.remove_block_node(shelf)
	compare_grid("same frame delete")
	await settle()
	compare_grid("after delete")
	var obstacle = loader.spawn_block_from_entry({"id":"ugc_ceramic_tea_service","pos":[0,0,0]})
	await settle()
	check(not wb.check_placement_overlap_world("arch_pergola_trellis_3m",Vector3.ZERO,0),"open arch center")
	obstacle.position = Vector3(1.35,0,0)
	await settle()
	check(wb.check_placement_overlap_world("arch_pergola_trellis_3m",Vector3.ZERO,0),"arch post")
	wb.active_ugc_params = {"width_m":4.8,"tiers":4}
	obstacle.position = Vector3(2.16,0,0)
	await settle()
	check(wb.check_placement_overlap_world("ugc_bookshelf_curio",Vector3.ZERO,0),"custom width end")
	wb.active_ugc_params = {"width_m":1.2}
	obstacle.position = Vector3(1.15,0,0)
	await settle()
	check(not wb.check_placement_overlap_world("ugc_bookshelf_curio",Vector3.ZERO,0),"narrow shelf free space")
	game.load_standalone_scene(9)
	await settle()
	game.rebake_nav_graph_now()
	var start_count = game.nav_graph.climb_edge_count
	var block = loader.spawn_block_from_entry({"id":"ugc_bookshelf_curio","pos":[0.6,2.3,-7.7],"rot_y":32,"mirror_x":true,"ugc_params":{"width_m":4.8}})
	await settle()
	check(start_count != game.nav_graph.climb_edge_count,"stairs update climb count")
	compare_grid("obstructed slope")
	loader.remove_block_node(block)
	await settle()
	compare_grid("cleared slope")
	check(start_count == game.nav_graph.climb_edge_count,"climb count restored")
	print("FOUNDATION ",checks," failures ",failures)
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
