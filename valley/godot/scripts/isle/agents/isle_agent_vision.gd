extends RefCounted
## Each capture renders one 3D frame. No desktop, root canvas, UI or arbitrary camera poses.
const Scene = preload("res://scripts/isle/agents/isle_agent_scene.gd")
const SIZE := Vector2i(576, 360)
const CAM_DIST_M := 40.0
var _requests := {}
var _last_ms := {}
var _pool := {} # cid -> {"viewport": SubViewport, "cam": Camera3D}
var _crypto := Crypto.new()


func check_and_mark_cooldown(cid: String, now_ms: int = -1) -> Dictionary:
	var now := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var elapsed := now - int(_last_ms.get(cid, -1000))
	if elapsed < 700:
		return {"ok": false, "reason": "camera_cooling", "retry_ms": 700 - elapsed}
	_last_ms[cid] = now
	return {"ok": true}


func clear(cid: String) -> void:
	var job: Dictionary = _requests.get(cid, {})
	if is_instance_valid(job.get("terrain")):
		job.terrain.cancel_capture(job.ticket)
	if is_instance_valid(job.get("viewport")):
		(job.viewport as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	_requests.erase(cid)


func dispose(cid: String) -> void:
	clear(cid)
	var pooled: Dictionary = _pool.get(cid, {})
	if is_instance_valid(pooled.get("viewport")):
		(pooled["viewport"] as SubViewport).queue_free()
	_pool.erase(cid)


func dispose_all() -> void:
	for k in _pool.keys():
		dispose(String(k))
	for cid in _requests.keys():
		clear(String(cid))


func _ensure_pooled_viewport(k: Node, cid: String, source: Camera3D) -> Dictionary:
	var pooled: Dictionary = _pool.get(cid, {})
	var vp: SubViewport = pooled.get("viewport", null) as SubViewport
	var cam: Camera3D = pooled.get("cam", null) as Camera3D
	if not is_instance_valid(vp) or not is_instance_valid(cam):
		if is_instance_valid(vp):
			vp.queue_free()
		vp = SubViewport.new()
		vp.size = SIZE
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		k.resident_gateway.add_child(vp)
		cam = Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		vp.add_child(cam)
		pooled = {"viewport": vp, "cam": cam}
		_pool[cid] = pooled
	vp.size = SIZE
	vp.world_3d = source.get_world_3d()
	cam.cull_mask = source.cull_mask
	return pooled


func look(k: Node, cid: String, lease: String, params: Dictionary) -> Dictionary:
	if k == null or k.game == null or DisplayServer.get_name() == "headless":
		return {"ok": false, "reason": "render_unavailable"}
	var playable_ok: bool = bool(k.call("is_playable_resident", cid)) if k.has_method("is_playable_resident") else (cid in ["clover", "starter_uchi"])
	if not k.villagers.manager_only or k.onboarding.phase != "active" or not playable_ok:
		return {"ok": false, "reason": "not_resident"}
	var stage = k.interior_stage
	var stage_active: bool = stage != null and stage.is_active
	var on_harbor: bool = k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))
	var away_main: bool = k.mystery_tour.is_active or on_harbor
	var actor: Node3D = k.player_actor if cid == "clover" else (k.world_props.get_npc_actor(cid) if (k.world_props != null and not on_harbor) else null)
	var source: Camera3D = k.game.pixel_cam
	if not is_instance_valid(actor) or not actor.is_visible_in_tree() or not is_instance_valid(source) or (cid != "clover" and (stage_active or away_main)):
		clear(cid)
		var active_site := String(stage.site_id) if stage_active else ("harbor" if on_harbor else ("tour" if k.mystery_tour.is_active else "outdoors"))
		return {"ok": false, "reason": "resident_not_in_scene", "active_site": active_site}
	var site: String = stage.site_id if stage_active else ("harbor" if on_harbor else ("tour" if k.mystery_tour.is_active else "outdoors"))
	var room: String = stage.room_id if stage_active else ""
	var now := Time.get_ticks_msec()
	var job: Dictionary = _requests.get(cid, {})
	if params.has("ticket"):
		if job.is_empty() or job.ticket != params.ticket or job.lease != lease:
			return {"ok": false, "reason": "invalid_ticket"}
		if site != job.site or room != job.room or now - job.started > 4000:
			clear(cid)
			return {"ok": false, "reason": "frame_expired"}
		if job.has("terrain") and (
			not is_instance_valid(job.terrain) or job.terrain != k.terrain_chunks
			or job.terrain.tile_map == null or job.terrain.tile_map.get_instance_id() != job.map_id
			or job.terrain.tile_map.reset_epoch != job.epoch
		):
			clear(cid)
			return {"ok": false, "reason": "frame_expired"}
		if job.has("viewport"):
			if not job.ready:
				return {"ok": false, "reason": "frame_pending", "ticket": job.ticket}
			var vp_done: SubViewport = job.get("viewport", null) as SubViewport
			var tex: ViewportTexture = vp_done.get_texture() if is_instance_valid(vp_done) else null
			var frame: Image = tex.get_image() if tex != null else null
			clear(cid)
			if frame == null or frame.is_empty():
				return {"ok": false, "reason": "render_unavailable"}
			frame.convert(Image.FORMAT_RGB8)
			return {"ok": true, "char_id": cid, "site": site, "room": room, "width": SIZE.x, "height": SIZE.y,
				"markers": job.markers, "mimeType": "image/png", "data": Marshalls.raw_to_base64(frame.save_png_to_buffer())}
	else:
		var cd_chk := check_and_mark_cooldown(cid, now)
		if not bool(cd_chk.get("ok", false)):
			return cd_chk
		clear(cid)
		job = {"ticket": _crypto.generate_random_bytes(12).hex_encode(), "started": now,
			"site": site, "room": room, "lease": lease, "ready": false}
		if not stage_active and k.get("terrain_chunks") != null:
			job.terrain = k.terrain_chunks
			if job.terrain.tile_map == null:
				return {"ok": false, "reason": "render_unavailable"}
			job.map_id = job.terrain.tile_map.get_instance_id()
			job.epoch = job.terrain.tile_map.reset_epoch
		_requests[cid] = job
		k.get_tree().create_timer(4.5).timeout.connect(_expire.bind(cid, job.ticket), CONNECT_ONE_SHOT)
	var focus := actor.global_position + Vector3.UP
	if job.has("terrain") and not job.terrain.show_capture_ground(focus, job.ticket):
		return {"ok": false, "reason": "frame_pending", "ticket": job.ticket}
	var pooled := _ensure_pooled_viewport(k, cid, source)
	var viewport: SubViewport = pooled["viewport"] as SubViewport
	var cam: Camera3D = pooled["cam"] as Camera3D
	cam.size = Scene.VIEW_HEIGHT
	if stage_active:
		var bounds: Rect2 = stage.current_mask_info.bounds_rect
		# Frame the room at the current layout scale and preserve a close view in large shops.
		cam.size = clampf(maxf(bounds.size.x / SIZE.aspect(), bounds.size.y * 0.65 + float(stage.current_spec.get("wall_height_m", 5))), 10.0, 18.0)
	var basis := source.global_basis.orthonormalized()
	var base_yaw_b := Basis(Vector3.UP, basis.get_euler().y)
	if stage_active:
		# Keep the resident visible but give the room more space than the void beyond the wall.
		focus.x -= clampf(focus.x * 0.55, -cam.size * 0.4, cam.size * 0.4)
		focus.z -= clampf(focus.z * 0.55, -cam.size * 0.4, cam.size * 0.4)
	elif not away_main:
		# Probe the full 40m camera ray while preserving camera yaw on pitch tilt.
		for pitch in [-42, -52, -60]:
			if not _blocked(k.world_props, focus, focus + basis.z * CAM_DIST_M):
				break
			basis = base_yaw_b * Basis(Vector3.RIGHT, deg_to_rad(pitch))
	cam.global_transform = Transform3D(basis, focus + basis.z * CAM_DIST_M)
	cam.make_current()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var markers := []
	_mark(cam, markers, actor.global_position + Vector3.UP, cid)
	if stage_active:
		for item in stage.get_room_items():
			var node: Node3D = stage.get_furniture_node(item.uid)
			if is_instance_valid(node) and node.is_visible_in_tree():
				_mark(cam, markers, node.global_position + Vector3.UP * 0.6, item.uid, {"name": Scene.label(k, item)})
	else:
		if not away_main:
			if cid == "clover":
				for target in k.hero_life.targets(k):
					var pos: Vector3 = k.tile_map.cell_center_world(target.x, target.z)
					_mark(cam, markers, pos, target.pid, {"task": target.task})
		if not k.mystery_tour.is_active:
			var fish_tm = k._active_outdoor_map() if (on_harbor and k.has_method("_active_outdoor_map")) else k.tile_map
			for uid in k.fishing.active_shadows:
				var fish: Dictionary = k.fishing.active_shadows[uid]
				var c: Vector2i = fish_tm.world_to_cell(fish.world_pos.x, fish.world_pos.z)
				_mark(cam, markers, fish.world_pos, uid, {"kind": "fish_shadow", "water": [c.x, c.y]})
		if k.world_props != null:
			for other in k.world_props._npc_actors.keys() + ["clover"]:
				var person: Node3D = k.player_actor if other == "clover" else k.world_props.get_npc_actor(other)
				if cid != other and is_instance_valid(person) and person.is_visible_in_tree():
					var other_nm: String = String(k.call("get_resident_display_name", other)) if k.has_method("get_resident_display_name") else (k.onboarding.player_name if other == "clover" else k.db.get_npc_name(other))
					_mark(cam, markers, person.global_position + Vector3.UP, other,
						{"name": other_nm})
	job.viewport = viewport
	job.markers = markers
	RenderingServer.frame_post_draw.connect(func(): job.ready = true, CONNECT_ONE_SHOT)
	return {"ok": false, "reason": "frame_pending", "ticket": job.ticket}


static func _blocked(props: Node, focus: Vector3, eye: Vector3) -> bool:
	if props == null or not is_instance_valid(props):
		return false
	if is_instance_valid(props._landmarks_root) and _hits_mesh(props._landmarks_root, focus, eye):
		return true
	var max_dist_sq := CAM_DIST_M * CAM_DIST_M
	for node in props._prop_nodes.values():
		if is_instance_valid(node) and node.global_position.distance_squared_to(focus) < max_dist_sq and _hits_mesh(node, focus, eye):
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
