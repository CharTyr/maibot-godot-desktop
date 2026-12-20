extends SceneTree
## 3D Voxel Umbrella & Character Hand-Rig Verification Gate:
## Verifies true 3D voxel mesh craft, 1:1 palm-grip locking to VoxelActorRig across facings & camera yaws,
## generous canopy headroom above tall hats/ahoge, zero head/face shaft penetration, 4 distinct canopy palettes,
## clean socket determinant on prop switch/unequip, and automatic rain open/fold behavior.
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func _wait_frames(n: int = 6) -> void:
	for _i in range(n):
		await physics_frame
		await process_frame


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var CatalogScript = load("res://scripts/valley_catalog.gd")
	var ActorScript = load("res://scripts/valley_resident_actor.gd")
	var RegScript = load("res://scripts/valley_character_registry.gd")

	var cat = CatalogScript.new()
	cat.load_all()
	var reg = RegScript.get_shared()

	var stage := Node3D.new()
	root.add_child(stage)

	var actor_ids := ["clover", "whale", "asya", "marina"]
	var actors: Array = []
	for i in range(actor_ids.size()):
		var act = ActorScript.new()
		stage.add_child(act)
		var rec: Dictionary = reg.get_character_record(actor_ids[i], true)
		act.setup_resident_from_record(rec, Vector3(-7.5 + 5.0 * float(i), 0.0, 5.0), {}, -28.5, 0.0, false)
		actors.append(act)

	expect(actors.size() == 4, "four builtin voxel residents")
	var fabrics := {}
	var facings := [
		Vector2(0.0, 1.0),
		Vector2(0.707, 0.707),
		Vector2(1.0, 0.0),
		Vector2(0.0, -1.0),
		Vector2(-1.0, 0.0),
		Vector2(-0.707, 0.707),
	]

	for i in range(actors.size()):
		var a = actors[i]
		for id in ["umbrella", "rain_umbrella"]:
			for hand in [-1, 1]:
				var eq_res: Dictionary = a.equip_handheld_prop(cat, id, hand)
				expect(bool(eq_res.get("ok", false)), "equip " + id + " " + a.char_id)
				expect(a.equipped_prop_node.has_meta("voxel_tool_3d"), "true 3D voxel umbrella meta " + a.char_id)
				var canopy: MeshInstance3D = a.equipped_prop_node.get_child(0) as MeshInstance3D
				var aabb: AABB = canopy.get_aabb()
				expect(aabb.size.x > 2.65 and aabb.size.x < 3.05, "plump voxel canopy width " + a.char_id + " got " + str(aabb.size.x))
				expect(aabb.position.y < -0.20, "curved J-hook extends below palm grip " + a.char_id)
				expect(aabb.end.y > 2.80, "straight shaft & brass finial height " + a.char_id)

				var buffers: Array = canopy.mesh.surface_get_arrays(0)
				var cols: PackedColorArray = buffers[Mesh.ARRAY_COLOR]
				fabrics[a.char_id] = hash(cols)

				for f_dir in facings:
					a.apply_driven_motion(a.current_anchor_pos, f_dir, 0.0, 0.0)
					for yaw in [-18.0, 0.0, 18.0]:
						a.sync_to_camera(-28.5, yaw)
						a._sync_voxel_rig(0.0, true)
						var hand_grip_ws: Vector3 = a.global_transform * a.voxel_rig.get_hand_grip_transform(hand).origin
						var socket_ws: Vector3 = a.prop_socket.global_position
						expect(socket_ws.distance_to(hand_grip_ws) < 0.09, "grip locked to 3D voxel fist " + a.char_id)

						# Verify canopy apex clears head/beret/tall ahoge & shaft stays outside head core!
						var hub_ws: Vector3 = a.prop_socket.global_transform * Vector3(0.0, 44.5 * 0.0625, 0.0)
						var head_top_ws_y: float = a.global_position.y + a.voxel_rig.get_head_top_m()
						expect(hub_ws.y > head_top_ws_y + 0.45, "canopy dome clears head/hat/ahoge " + a.char_id)

						var cheek_sample_ws: Vector3 = a.prop_socket.global_transform * Vector3(0.0, 12.0 * 0.0625, 0.0)
						var cheek_rig_local: Vector3 = a.voxel_rig.global_transform.affine_inverse() * cheek_sample_ws
						var radial_xz := Vector2(cheek_rig_local.x, cheek_rig_local.z).length()
						expect(radial_xz > 0.50, "shaft clears 3D voxel head box " + a.char_id + " r=" + str(radial_xz))

		a.equip_handheld_prop(cat, "watering_can")
		expect(a.prop_socket.basis.determinant() > 0.99, "orthonormal right-handed socket on prop switch")
		a.unequip_handheld_prop()
		expect(a.prop_socket.transform == Transform3D.IDENTITY, "reset socket on unequip")

	var colors := {}
	for value in fabrics.values():
		colors[value] = true
	expect(colors.size() == 4, "four distinct canopy palettes")

	stage.free()
	await _wait_frames(2)

	# Verify live standalone Scene 08 rain auto-open & clear-weather auto-fold when dev runtime is booted
	var game = load("res://scenes/main.tscn").instantiate()
	game.set("_force_dev_showcase", true)
	root.add_child(game)
	await _wait_frames(8)
	if game.get("autonomy_director") != null and game.get("rpc_daemon") != null:
		game.load_standalone_scene(7)
		await _wait_frames(4)
		var scene = game.scene_loader
		game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather": "summer_rain"})
		game.autonomy_director._evaluate_tick()
		var raised := 0
		for a in scene.resident_actors:
			if a.equipped_prop_id == "umbrella":
				raised += 1
				expect((a.equipped_prop_node.get_child(0) as MeshInstance3D).get_aabb().size.x > 2.65, "rain equips 3D voxel canopy")
		expect(raised > 0, "automatic equip in scene 08 summer rain")
		game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather": "clear_pollen"})
		game.autonomy_director._evaluate_tick()
		for a in scene.resident_actors:
			expect(a.equipped_prop_id != "umbrella", "auto-fold when weather clears")
	game.queue_free()
	await _wait_frames(2)

	print("UMBRELLA ", checks, " checks, ", failures, " failures")
	quit(1 if failures > 0 else 0)
