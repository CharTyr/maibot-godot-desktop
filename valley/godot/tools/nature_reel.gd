extends SceneTree
## Record at 15 FPS with --write-movie. Autonomous residents in the rain, compressed weather and sun.
var game
func _initialize(): call_deferred("run")
func hold(n: int) -> void:
	for f in n:
		await RenderingServer.frame_post_draw
func run():
	game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	print("NATURE Forward+ ",game.uses_forward_plus()," outline ",game.outline_quad.visible)
	assert(game.uses_forward_plus() and game.outline_quad.visible)
	if not Engine.get_write_movie_path().is_empty():
		for player in game.nature.players.values():
			assert(player.playing)
	await hold(65)
	game.load_standalone_scene(5)
	game.set_solar_hour(15.7)
	await hold(54)
	game.load_standalone_scene(7)
	game.set_solar_hour(14.0)
	var n = game.nature
	game.autonomy_director.set_enabled(true)
	for f in 117:
		n.phase = lerpf(0.33,0.62,minf(1.0,float(f)/63))
		await hold(1)
	for actor in game.scene_loader.resident_actors:
		print("RAIN ",actor.char_id," ",actor.equipped_prop_id)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(8)
	await hold(43)
	game.load_standalone_scene(7)
	game.autonomy_director.set_enabled(true)
	for f in 55:
		n.phase = lerpf(0.68,0.97,float(f)/54)
		await hold(1)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(0)
	game.set_solar_hour(17.65)
	await hold(48)
	game.load_standalone_scene(6)
	game.set_solar_hour(21.5)
	await hold(70)
	game.queue_free()
	await process_frame
	quit()
