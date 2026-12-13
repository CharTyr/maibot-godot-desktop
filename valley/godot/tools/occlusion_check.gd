extends SceneTree
var g
var failures := 0

func _initialize():
	call_deferred("run")

func compare(actor, pos, label, hidden):
	actor._enter_standing_immediate(pos)
	for i in 6: await process_frame
	paused = true
	var prior: Image
	for enabled in [false,true]:
		actor.set_occlusion_hint(enabled)
		for i in 3: await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_png("user://%s_%s.png" % [label, enabled])
		if not enabled:
			prior = img
		else:
			var changed := 0
			# Animated water and distant vegetation continue to move on GPU time.
			var center: Vector2 = g.workbench._world_to_screen(pos + Vector3.UP * 1.65)
			for y in range(maxi(0,int(center.y)-56),mini(img.get_height(),int(center.y)+56),2):
				for x in range(maxi(0,int(center.x)-44),mini(img.get_width(),int(center.x)+44),2):
					var delta := absf(img.get_pixel(x,y).get_luminance()-prior.get_pixel(x,y).get_luminance())
					if delta > 0.05: changed += 1
			print(label," changed samples ",changed)
			if (hidden and changed < 50) or (not hidden and changed > 0):
				failures += 1
	paused = false

func run():
	g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	g.autonomy_director.set_enabled(false)
	g.load_standalone_scene(9)
	g.set_solar_hour(10.45)
	for i in 10: await process_frame
	var actor = g.scene_loader.resident_actors[2]
	await compare(actor,Vector3(-0.2,4.586,-9.7),"roof",true)
	await compare(actor,Vector3(-1.8,0,-0.8),"stall",true)
	await compare(actor,Vector3(-4.4,1.32,-11.5),"building",true)
	await compare(actor,Vector3(0.65,0,2.95),"clear",false)
	g.workbench.set_xray_mode("off")
	for i in 3: await process_frame
	if actor.sprite_mi.material_overlay != null: failures += 1
	print("OCCLUSION failures ",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)
