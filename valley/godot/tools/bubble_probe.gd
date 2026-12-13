extends SceneTree
func _initialize():
	call_deferred("run")
func run():
	var game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	var total=0
	if not game.uses_forward_plus():
		push_error("This test needs Forward+ and a graphical display.")
		quit(2)
		return
	print("BACKEND Forward+ ",RenderingServer.get_video_adapter_name())
	for variant in ["duo","four","turn","edge","long"]:
		var n = 2 if variant=="duo" else 0
		var overlaps=0
		game.load_standalone_scene(n)
		for frame in range(12): await RenderingServer.frame_post_draw
		if variant=="turn": game._apply_camera_yaw_immediately(12.0)
		var actors=game.scene_loader.resident_actors
		if actors.size() != (2 if n==2 else 4) or not game.outline_quad.visible:
			total+=1
		for i in range(actors.size()):
			var actor=actors[i]
			var p=Vector3(float(i)*0.45,0,1.0) if n==2 else Vector3(-2.25+i*1.5,0,2.5)
			if variant in ["turn","long"]: p.z=5.75
			if variant=="edge": p=Vector3(-12.7+i*1.5,0,4.5)
			actor._enter_standing_immediate(p)
			if variant=="turn" and i==1: actor.equip_handheld_prop(game.catalog,"umbrella")
			var msg = ("测试%d" % i) if n==2 else ["刚泡了桂花茶","留我一杯呀","翻翻喜欢的书","一起喝杯热茶"][i]
			if variant=="long": msg="刚泡了桂花茶一起喝杯热茶"
			actor.show_pixel_bubble("sparkle",msg,120)
		for a in actors: a._sync_attachments_transform()
		for frame in range(5): await RenderingServer.frame_post_draw
		var boxes=[]
		for a in actors:
			var bubble=a.bubble_mi
			if not bubble.visible or not a.active_bubble_info.get("text",""): total+=1
			var local_size=bubble.mesh.size
			var br=game.pixel_cam.unproject_position(bubble.to_global(Vector3(local_size.x/2,0,0)))
			var tl=game.pixel_cam.unproject_position(bubble.to_global(Vector3(-local_size.x/2,local_size.y,0)))
			var box=Rect2(tl,br-tl)
			if not Rect2(Vector2.ZERO, Vector2(game.sub_viewport.size)).encloses(box):
				print("OUT OF SCREEN ",variant," ",box)
				total+=1
			for b in boxes:
				if box.intersects(b):
					overlaps+=1
					print("INTERSECTION ",n," ",box.intersection(b))
			boxes.append(box)
		print("BOXES ",n," ",boxes)
		print("BUBBLES ",variant," ",actors.size()," overlaps ",overlaps)
		total+=overlaps
		root.get_texture().get_image().save_png("user://bubbles_%s.png" % variant)
	print("OUTPUT ", OS.get_user_data_dir()," failures ",total)
	game.queue_free()
	await process_frame
	quit(1 if total else 0)
