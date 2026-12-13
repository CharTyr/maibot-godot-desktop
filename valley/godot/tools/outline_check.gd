extends SceneTree
func _initialize():
	call_deferred("run")
func run():
	var game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	if not game.uses_forward_plus() or not game.outline_quad.visible:
		push_error("Expected Forward+ with the outline enabled.")
		quit(2)
		return
	print("BACKEND Forward+ ", RenderingServer.get_video_adapter_name())
	var failures := 0
	game.autonomy_director.set_enabled(false)
	for n in [1,6,0]:
		game.load_standalone_scene(n)
		for frame in range(9): await RenderingServer.frame_post_draw
		paused=true
		var on: Image
		for flag in [true,false]:
			game.outline_quad.visible=flag
			for frame in range(3): await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			if img.save_png("user://view_%s_%s.png" % [n,flag]) != OK:
				failures += 1
			if flag:
				on = img
			else:
				var changed := 0
				for y in range(0, img.get_height(), 3):
					for x in range(0, img.get_width(), 3):
						var a := on.get_pixel(x,y)
						var b := img.get_pixel(x,y)
						if b.get_luminance() - a.get_luminance() > 0.1:
							changed += 1
				print("DARKENED ", n, " ", changed)
				if changed < 100: failures += 1
			print("FRAME ",n," ",flag)
		game.outline_quad.visible=true
		paused=false
	game.queue_free()
	await process_frame
	print("OUTPUT ", OS.get_user_data_dir(), " failures ", failures)
	quit(1 if failures else 0)
