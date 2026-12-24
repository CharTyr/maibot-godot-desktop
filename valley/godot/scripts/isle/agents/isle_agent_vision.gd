extends RefCounted
## Each capture renders one 3D frame. No desktop, root canvas, UI or arbitrary camera poses.
const Scene = preload("res://scripts/isle/agents/isle_agent_scene.gd")
const SIZE := Vector2i(576, 360)
var _requests := {}
var _last_ms := {}


func check_and_mark_cooldown(cid: String, now_ms: int = -1) -> Dictionary:
	var now := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var elapsed := now - int(_last_ms.get(cid, -1000))
	if elapsed < 700:
		return {"ok": false, "reason": "camera_cooling", "retry_ms": 700 - elapsed}
	_last_ms[cid] = now
	return {"ok": true}


func clear(cid: String) -> void:
	var job: Dictionary = _requests.get(cid, {})
	if is_instance_valid(job.get("viewport")):
		job.viewport.queue_free()
	_requests.erase(cid)


func look(k: Node, cid: String, lease: String, params: Dictionary) -> Dictionary:
	if k == null or k.game == null or DisplayServer.get_name() == "headless":
		return {"ok": false, "reason": "render_unavailable"}
	if not k.villagers.manager_only or k.onboarding.phase != "active" or cid not in ["clover", "starter_uchi"]:
		return {"ok": false, "reason": "not_resident"}
	var stage = k.interior_stage
	var actor: Node3D = k.player_actor if cid == "clover" else k.world_props.get_npc_actor(cid)
	var source: Camera3D = k.game.pixel_cam
	if not is_instance_valid(actor) or not actor.is_visible_in_tree() or source == null or (cid != "clover" and (stage.is_active or k.mystery_tour.is_active)):
		clear(cid)
		var active_site := String(stage.site_id) if (stage != null and stage.is_active) else ("tour" if k.mystery_tour.is_active else "outdoors")
		return {"ok": false, "reason": "resident_not_in_scene", "active_site": active_site}
	var site: String = stage.site_id if stage.is_active else ("tour" if k.mystery_tour.is_active else "outdoors")
	var room: String = stage.room_id if stage.is_active else ""
	var now := Time.get_ticks_msec()
	var job: Dictionary = _requests.get(cid, {})
	if params.has("ticket"):
		if job.is_empty() or job.ticket != params.ticket or job.lease != lease:
			return {"ok": false, "reason": "invalid_ticket"}
		if site != job.site or room != job.room or now - job.started > 4000:
			clear(cid)
			return {"ok": false, "reason": "frame_expired"}
		if not job.ready:
			return {"ok": false, "reason": "frame_pending", "ticket": job.ticket}
		var frame: Image = job.viewport.get_texture().get_image()
		clear(cid)
		if frame == null or frame.is_empty():
			return {"ok": false, "reason": "render_unavailable"}
		frame.convert(Image.FORMAT_RGB8)
		return {"ok": true, "char_id": cid, "site": site, "room": room, "width": SIZE.x, "height": SIZE.y,
			"markers": job.markers, "mimeType": "image/png", "data": Marshalls.raw_to_base64(frame.save_png_to_buffer())}
	var elapsed := now - int(_last_ms.get(cid, -1000))
	if elapsed < 700:
		return {"ok": false, "reason": "camera_cooling", "retry_ms": 700 - elapsed}
	_last_ms[cid] = now
	clear(cid)
	var viewport := SubViewport.new()
	viewport.size = SIZE
	viewport.world_3d = source.get_world_3d()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	k.resident_gateway.add_child(viewport)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = Scene.VIEW_HEIGHT
	if stage.is_active:
		var bounds: Rect2 = stage.current_mask_info.bounds_rect
		# Frame the room at the current layout scale and preserve a close view in large shops.
		cam.size = clampf(maxf(bounds.size.x / SIZE.aspect(), bounds.size.y * 0.65 + float(stage.current_spec.get("wall_height_m", 5))), 10.0, 18.0)
	cam.cull_mask = source.cull_mask
	viewport.add_child(cam)
	var basis := source.global_basis.orthonormalized()
	var focus := actor.global_position + Vector3.UP
	if stage.is_active:
		# Keep the resident visible but give the room more space than the void beyond the wall.
		focus.x -= clampf(focus.x * 0.55, -cam.size * 0.4, cam.size * 0.4)
		focus.z -= clampf(focus.z * 0.55, -cam.size * 0.4, cam.size * 0.4)
	elif not k.mystery_tour.is_active:
		# Use rendered bounds, including scaled meshes on the pier. Never fade the player's view.
		for pitch in [-42, -52, -60]:
			if not _blocked(k.world_props, focus, focus + basis.z * cam.size):
				break
			basis = Basis(Vector3.RIGHT, deg_to_rad(pitch))
	cam.global_transform = Transform3D(basis, focus + basis.z * 40.0)
	cam.make_current()
	var markers := []
	_mark(cam, markers, actor.global_position + Vector3.UP, cid)
	if stage.is_active:
		for item in stage.get_room_items():
			var node: Node3D = stage.get_furniture_node(item.uid)
			if is_instance_valid(node) and node.is_visible_in_tree():
				_mark(cam, markers, node.global_position + Vector3.UP * 0.6, item.uid, {"name": Scene.label(k, item)})
	else:
		k.terrain_chunks.show_capture_ground(focus)
		if not k.mystery_tour.is_active:
			if cid == "clover":
				for target in k.hero_life.targets(k):
					var pos: Vector3 = k.tile_map.cell_center_world(target.x, target.z)
					_mark(cam, markers, pos, target.pid, {"task": target.task})
			for uid in k.fishing.active_shadows:
				var fish: Dictionary = k.fishing.active_shadows[uid]
				var c: Vector2i = k.tile_map.world_to_cell(fish.world_pos.x, fish.world_pos.z)
				_mark(cam, markers, fish.world_pos, uid, {"kind": "fish_shadow", "water": [c.x, c.y]})
		for other in k.world_props._npc_actors.keys() + ["clover"]:
			var person: Node3D = k.player_actor if other == "clover" else k.world_props.get_npc_actor(other)
			if cid != other and is_instance_valid(person) and person.is_visible_in_tree():
				_mark(cam, markers, person.global_position + Vector3.UP, other,
					{"name": k.onboarding.player_name if other == "clover" else k.db.get_npc_name(other)})
	job = {"ticket": Crypto.new().generate_random_bytes(12).hex_encode(), "started": now, "viewport": viewport,
		"site": site, "room": room, "lease": lease, "ready": false, "markers": markers}
	_requests[cid] = job
	RenderingServer.frame_post_draw.connect(func(): job.ready = true, CONNECT_ONE_SHOT)
	k.get_tree().create_timer(4.5).timeout.connect(_expire.bind(cid, job.ticket), CONNECT_ONE_SHOT)
	return {"ok": false, "reason": "frame_pending", "ticket": job.ticket}


static func _blocked(props: Node, focus: Vector3, eye: Vector3) -> bool:
	if _hits_mesh(props._landmarks_root, focus, eye):
		return true
	for node in props._prop_nodes.values():
		if is_instance_valid(node) and node.global_position.distance_to(focus) < Scene.VIEW_HEIGHT and _hits_mesh(node, focus, eye):
			return true
	return false


static func _hits_mesh(node: Node, start: Vector3, end: Vector3) -> bool:
	if node is Node3D and not node.is_visible_in_tree():
		return false
	if node is MeshInstance3D and node.mesh != null:
		var box: AABB = node.global_transform * node.get_aabb()
		return box.intersects_segment(start, end) != null
	for child in node.get_children():
		if _hits_mesh(child, start, end):
			return true
	return false


func _expire(cid: String, ticket: String) -> void:
	if _requests.get(cid, {}).get("ticket") == ticket:
		clear(cid)


static func _mark(camera: Camera3D, markers: Array, pos: Vector3, uid: String, details := {}) -> void:
	var pixel := camera.unproject_position(pos).round()
	if Rect2(Vector2.ZERO, Vector2(SIZE)).has_point(pixel):
		markers.append({"uid": uid, "x": int(pixel.x), "y": int(pixel.y)}.merged(details))
