extends SceneTree
## Test six simulated seconds per pose. A blink may change the face, never the silhouette.
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	game.force_legacy_world = true
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(0)
	var count := 0
	var failures := 0
	for actor in game.scene_loader.resident_actors:
		actor.set_process(false)
		var origin: Vector3 = actor.current_anchor_pos
		for sitting in [false,true]:
			if sitting:
				actor._enter_sitting_immediate(origin)
			else:
				actor._enter_standing_immediate(origin)
			actor.equip_handheld_prop(game.catalog, "umbrella")
			actor._process(0.0)
			var first: Transform3D = actor.sprite_mi.global_transform
			var prop: Transform3D = actor.prop_socket.global_transform
			var top: Vector3 = Vector3.UP * actor.sprite_mi.mesh.get_aabb().end.y
			var max_drift := 0.0
			var blink := false
			var open := false
			var stable := true
			for f in 360:
				actor._process(1.0/60.0)
				var now: Transform3D = actor.sprite_mi.global_transform
				max_drift = maxf(max_drift,(first*top).distance_to(now*top))
				var prop_ok: bool = (prop.origin.distance_to(actor.prop_socket.global_position) < 0.05) if actor.voxel_rig != null else actor.prop_socket.global_transform.is_equal_approx(prop)
				stable = stable and first.is_equal_approx(now) and actor.position.is_equal_approx(origin) and prop_ok
				var face = actor.sprite_mat.get_shader_parameter("sprite_tex")
				blink = blink or face == (actor.tex_sit_blink if sitting else actor.tex_front_blink)
				open = open or face == (actor.tex_sit if sitting else actor.tex_front)
			count += 1
			if not (blink and open and stable): failures += 1
			print("POSE ",actor.char_id," seated=",sitting," drift=",max_drift," blink=",blink and open)
	print("IDLE ",count," poses, ",failures," failures")
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
