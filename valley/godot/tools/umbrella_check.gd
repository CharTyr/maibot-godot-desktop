extends SceneTree
## Catch the old miniature prop even if its ID, equip event and weather are correct.
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(0)
	var actors = game.scene_loader.resident_actors
	expect(actors.size()==4, "four residents")
	var fabrics := {}
	for i in actors.size():
		var a = actors[i]
		a._enter_standing_immediate(Vector3(-7.5+5*i,0.0,5.0))
		for id in ["umbrella","rain_umbrella"]:
			for hand in [-1,1]:
				a.equip_handheld_prop(game.catalog,id,hand)
				var canopy: MeshInstance3D = a.equipped_prop_node.get_child(0)
				var size: Vector3 = canopy.get_aabb().size
				expect(size.x > 3.35 and size.x < 3.55, "canopy width "+a.char_id)
				var buffers: Array = canopy.mesh.surface_get_arrays(0)
				var uv: PackedVector2Array = buffers[Mesh.ARRAY_TEX_UV]
				var vertices: PackedVector3Array = buffers[Mesh.ARRAY_VERTEX]
				var joint := Vector3.ZERO
				var grip := Vector3.ZERO
				var top := Vector3.ZERO
				# Sample the actual mesh, so moving a socket or replacing a mesh breaks this test.
				for v in vertices:
					if v.y > top.y: top = v
					if absf(v.y-2.93)<0.06: joint = v
					if absf(v.y-0.75)<0.06: grip = v
				fabrics[a.char_id] = hash(uv)
				for yaw in [-18.0,0.0,18.0]:
					game._apply_camera_yaw_immediately(yaw)
					a._sync_attachments_transform()
					var projected: Transform3D = Transform3D(game.pixel_cam.global_basis.inverse(), Vector3.ZERO) * Transform3D(canopy.global_basis,canopy.global_position-a.global_position)
					expect((projected*grip).x*hand>0.62,"correct hand")
					var offset: Vector3 = projected*joint
					expect(offset.z < -0.23 and offset.y>2.85,"shaft behind hair")
					expect((projected*top).z>1.25 and (projected*top).y>4.4, "canopy clears the trellis")
		a.equip_handheld_prop(game.catalog,"watering_can")
		expect(a.prop_socket.basis.determinant()>0.99, "clear mirror before switching props")
		a.unequip_handheld_prop()
		expect(a.prop_socket.transform==Transform3D.IDENTITY,"reset socket")
	var colors := {}
	for value in fabrics.values(): colors[value] = true
	expect(colors.size()==4, "four distinct canopy palettes")
	game.load_standalone_scene(7)
	var scene = game.scene_loader
	game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather":"summer_rain"})
	game.autonomy_director._evaluate_tick()
	var raised := 0
	for a in scene.resident_actors:
		if a.equipped_prop_id=="umbrella":
			raised += 1
			expect(a.equipped_prop_node.get_child(0).get_aabb().size.x>3.35,"rain uses wide canopy")
	expect(raised>0,"automatic equip in scene 08")
	game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather":"clear_pollen"})
	game.autonomy_director._evaluate_tick()
	for a in scene.resident_actors:
		expect(a.equipped_prop_id!="umbrella","close when clear")
	print("UMBRELLA ",checks," checks, ",failures," failures")
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
