extends "res://scripts/workbench_ui_base.gd"
class_name SummerhouseWorkbench
## Mai Valley v3 · Pocket Mai 深色装修工作台 — 3D 智能落位、抓手拖拽、框选印章与历史执行层

func _process(delta: float) -> void:
	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0 and toast_label != null:
			toast_label.text = ""
	if is_open and is_formal_decor_mode and owned_decor != null:
		owned_decor.process_frame_tick(delta)
		return
	if is_open and context_pill != null and context_pill.visible:
		_update_context_pill_screen_position()


func _screen_to_sub_vp(screen_pos: Vector2) -> Vector2:
	var p := get_parent()
	if p != null and p.has_method("screen_to_sub_vp"):
		return p.call("screen_to_sub_vp", screen_pos)
	var win_sz: Vector2 = get_viewport_rect().size
	var vp_sz: Vector2 = Vector2(sub_viewport.size) if sub_viewport != null else Vector2(VP_W, VP_H)
	return Vector2((screen_pos.x / maxf(win_sz.x, 1.0)) * vp_sz.x, (screen_pos.y / maxf(win_sz.y, 1.0)) * vp_sz.y)


func _screen_to_ray(screen_pos: Vector2) -> Array[Vector3]:
	var vp_pt: Vector2 = _screen_to_sub_vp(screen_pos)
	var ro: Vector3 = pixel_cam.project_ray_origin(vp_pt)
	var rd: Vector3 = pixel_cam.project_ray_normal(vp_pt)
	return [ro, rd]


func _world_to_screen(world_p: Vector3) -> Vector2:
	var vp_pt: Vector2 = pixel_cam.unproject_position(world_p)
	var p := get_parent()
	if p != null and p.has_method("sub_vp_to_screen"):
		return p.call("sub_vp_to_screen", vp_pt)
	var win_sz: Vector2 = get_viewport_rect().size
	var vp_sz: Vector2 = Vector2(sub_viewport.size) if sub_viewport != null else Vector2(VP_W, VP_H)
	return Vector2((vp_pt.x / maxf(vp_sz.x, 1.0)) * win_sz.x, (vp_pt.y / maxf(vp_sz.y, 1.0)) * win_sz.y)


func _is_over_ui(screen_pos: Vector2) -> bool:
	if is_formal_decor_mode and owned_decor != null:
		return owned_decor.is_over_ui(screen_pos)
	var win_sz: Vector2 = get_viewport_rect().size
	var bot_h: float = 200.0 if is_paint_panel_open else 154.0
	if screen_pos.y < 64.0 or screen_pos.y > (win_sz.y - bot_h):
		return true
	if context_pill != null and context_pill.visible:
		if context_pill.get_global_rect().grow(4.0).has_point(screen_pos):
			return true
	return false


func _evaluate_marquee_selection(rect: Rect2) -> void:
	marquee_selected_nodes.clear()
	marquee_selected_bldgs.clear()
	if rect.size.x < 10.0 or rect.size.y < 10.0:
		return
	for rec in scene_loader.spawned_records:
		var inst: Node3D = rec["node"]
		if is_instance_valid(inst):
			var sp: Vector2 = _world_to_screen(inst.position + Vector3(0.0, 0.55, 0.0))
			if rect.has_point(sp):
				marquee_selected_nodes.append(inst)
	if not scene_loader.is_indoor_scene:
		for b_spec in scene_loader.outdoor_buildings:
			var bp: Array = b_spec.get("pos", [0.0, 0.0, 0.0])
			var b_center: Vector3 = Vector3(float(bp[0]), float(bp[1]) + 1.8, float(bp[2]))
			if rect.has_point(_world_to_screen(b_center)):
				marquee_selected_bldgs.append(String(b_spec.get("id", "")))


func _capture_marquee_to_prefab_action() -> void:
	if catalog.prefab_mgr == null:
		return
	var new_pid: String = catalog.prefab_mgr.capture_selection_as_prefab(scene_loader, marquee_selected_nodes, marquee_selected_bldgs)
	if not new_pid.is_empty():
		marquee_selected_nodes.clear()
		marquee_selected_bldgs.clear()
		is_marquee_mode = false
		if marquee_box_panel != null:
			marquee_box_panel.visible = false
		if thumb_baker != null:
			await thumb_baker.bake_single_item_async(UgcThumbnailBaker.make_prefab_key(new_pid))
		var pf_cat_idx: int = catalog.categories.size() - 1
		_select_category(pf_cat_idx)
		_select_prefab(new_pid)


func _spawn_linked_interior_for_target_door_action() -> void:
	if world_topology == null or scene_loader == null or scene_loader.is_indoor_scene:
		return
	var door_node: Node3D = null
	var mp: Vector2 = get_viewport().get_mouse_position()
	if not _is_over_ui(mp):
		var hit_n: Node3D = _raycast_placed_block(mp)
		if hit_n != null and hit_n.has_meta("record_ref"):
			var hd: Dictionary = (hit_n.get_meta("record_ref") as Dictionary)["data"]
			if String(hd.get("id", "")).begins_with("door_"):
				door_node = hit_n
	if door_node == null and topology_overlay != null and not topology_overlay.pending_source_uid.is_empty():
		var p_rec: Dictionary = scene_loader.find_record_by_uid(topology_overlay.pending_source_uid)
		if not p_rec.is_empty() and String((p_rec["data"] as Dictionary).get("id", "")).begins_with("door_"):
			door_node = p_rec.get("node", null)
	if door_node == null:
		var fallback_door: Node3D = null
		for rec in scene_loader.spawned_records:
			var rd: Dictionary = rec["data"]
			if String(rd.get("id", "")).begins_with("door_"):
				if fallback_door == null:
					fallback_door = rec["node"]
				if String(rd.get("portal_to", "")).is_empty():
					door_node = rec["node"]
					break
		if door_node == null:
			door_node = fallback_door

	if door_node == null:
		_show_blocker_hint("请先放置大门")
		return

	var res: Dictionary = world_topology.spawn_linked_interior_for_door(scene_loader, door_node)
	if bool(res.get("ok", false)):
		refresh_scene_buttons(active_scene_btn_idx)
		if topology_overlay != null:
			topology_overlay.queue_redraw()
		_refresh_status_text()


func _raycast_terrain_cell(screen_pos: Vector2) -> Vector2i:
	if terrain_grid == null or not terrain_grid.is_active:
		return Vector2i(-999, -999)
	var ray: Array[Vector3] = _screen_to_ray(screen_pos)
	var space: PhysicsDirectSpaceState3D = sub_viewport.find_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray[0], ray[0] + ray[1] * 140.0, 64)
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		var col: Object = hit["collider"]
		if col is Node and (col as Node).has_meta("grid_cell"):
			var gc: Vector2i = (col as Node).get_meta("grid_cell")
			return gc
		if col is Node and (col as Node).has_meta("is_terrain_grid"):
			var hp_g: Vector3 = (hit["position"] as Vector3) - ray[1] * 0.015
			return terrain_grid.world_to_cell(hp_g.x, hp_g.z)
	if absf(ray[1].y) > 0.001:
		var t: float = -ray[0].y / ray[1].y
		var gp: Vector3 = ray[0] + ray[1] * t
		return terrain_grid.world_to_cell(gp.x, gp.z)
	return Vector2i(-999, -999)


func _capture_terrain_and_elevation_snapshot() -> Dictionary:
	if terrain_grid == null or not terrain_grid.is_active or scene_loader == null:
		return {}
	var block_ys: Dictionary = {}
	for rec in scene_loader.spawned_records:
		var d: Dictionary = rec["data"]
		var uid: String = String(d.get("inst_uid", ""))
		var inst: Node3D = rec["node"]
		if not uid.is_empty() and is_instance_valid(inst):
			block_ys[uid] = inst.position.y
	return {
		"grid": terrain_grid.serialize_to_dict(),
		"bldgs": scene_loader.outdoor_buildings.duplicate(true),
		"block_ys": block_ys
	}


func _restore_terrain_and_elevation_snapshot(snap: Dictionary) -> void:
	if snap.is_empty() or terrain_grid == null or scene_loader == null:
		return
	terrain_grid.load_from_dict((snap["grid"] as Dictionary).duplicate(true))
	scene_loader.has_terrain_grid = true
	scene_loader.terrain_grid_spec = terrain_grid.serialize_to_dict()
	scene_loader.outdoor_buildings.clear()
	for bv in snap.get("bldgs", []):
		if bv is Dictionary:
			scene_loader.outdoor_buildings.append((bv as Dictionary).duplicate(true))
	scene_loader._rebuild_all_outdoor_buildings()
	var bys: Dictionary = snap.get("block_ys", {})
	for uid_k in bys.keys():
		var rec: Dictionary = scene_loader.find_record_by_uid(String(uid_k))
		if not rec.is_empty():
			var inst: Node3D = rec["node"]
			var d: Dictionary = rec["data"]
			if is_instance_valid(inst):
				inst.position.y = float(bys[uid_k])
				d["pos"] = [snappedf(inst.position.x, 0.001), snappedf(inst.position.y, 0.001), snappedf(inst.position.z, 0.001)]
				scene_loader._sync_record_lights_world_pos(rec)
	scene_loader.rebuild_multimesh_batches()
	terrain_grid.emit_signal("terrain_modified")


func _finalize_active_paint_or_terra_stroke() -> void:
	if not _indoor_room_stroke_before.is_empty():
		if scene_loader != null and scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
			var after_rm: Dictionary = scene_loader.room_spec.duplicate(true)
			if JSON.stringify(_indoor_room_stroke_before) != JSON.stringify(after_rm):
				_push_history({"op": "arch_spec", "is_indoor": true, "before_room": _indoor_room_stroke_before, "after_room": after_rm})
		_indoor_room_stroke_before = {}
	if not _terra_stroke_before.is_empty():
		var after_t: Dictionary = _capture_terrain_and_elevation_snapshot()
		if not after_t.is_empty() and JSON.stringify(_terra_stroke_before.get("grid", {})) != JSON.stringify(after_t.get("grid", {})):
			_push_history({"op": "terrain_grid", "before": _terra_stroke_before, "after": after_t})
		_terra_stroke_before = {}
	is_brush_dragging = false
	is_terra_dragging = false
	_last_indoor_drag_cell = Vector2i(-9999, -9999)


func _apply_terra_action_at(cell: Vector2i, mouse_btn: int) -> void:
	if terrain_grid == null or not terrain_grid.is_active or not terrain_grid.is_in_bounds(cell.x, cell.y):
		return
	var cx: int = cell.x
	var cz: int = cell.y

	if active_terra_tool == "cliff":
		var old_y: float = terrain_grid.tier_y(terrain_grid.get_level(cx, cz))
		var delta: int = 1 if mouse_btn == MOUSE_BUTTON_LEFT else -1
		if terrain_grid.edit_cliff_delta(cx, cz, delta):
			var new_y: float = terrain_grid.tier_y(terrain_grid.get_level(cx, cz))
			var x0: float = terrain_grid.origin_x + float(cx) * terrain_grid.cell_size_m
			var z0: float = terrain_grid.origin_z + float(cz) * terrain_grid.cell_size_m
			scene_loader.sync_cell_elevation_to_contents(x0, x0 + terrain_grid.cell_size_m, z0, z0 + terrain_grid.cell_size_m, old_y, new_y)
	elif active_terra_tool == "chamfer":
		terrain_grid.edit_toggle_chamfer(cx, cz)
	elif active_terra_tool == "water":
		var make_w: bool = (mouse_btn == MOUSE_BUTTON_LEFT)
		terrain_grid.edit_set_water(cx, cz, make_w)
	elif active_terra_tool == "path_stone":
		terrain_grid.edit_paint_surface(cx, cz, 1 if mouse_btn == MOUSE_BUTTON_LEFT else 0)
	elif active_terra_tool == "path_dirt":
		terrain_grid.edit_paint_surface(cx, cz, 2 if mouse_btn == MOUSE_BUTTON_LEFT else 0)
	elif active_terra_tool == "path_brick":
		terrain_grid.edit_paint_surface(cx, cz, 3 if mouse_btn == MOUSE_BUTTON_LEFT else 0)
	elif active_terra_tool == "ramp":
		terrain_grid.edit_toggle_ramp(cx, cz)
	_refresh_status_text()


func _resolve_block_placement_boxes(block_id: String, rec_override: Dictionary = {}) -> Array:
	if not rec_override.is_empty() and rec_override.has("_placement_boxes"):
		return rec_override["_placement_boxes"] as Array
	if is_instance_valid(grabbed_node) and grabbed_node.has_meta("record_ref") and block_id == grabbed_block_id:
		var g_rec: Dictionary = grabbed_node.get_meta("record_ref")
		if g_rec.has("_placement_boxes"):
			return g_rec["_placement_boxes"] as Array
	if catalog == null or not catalog.has_block(block_id):
		return []
	var b_meta: Dictionary = catalog.get_block(block_id)
	if catalog.is_ugc_procedural(block_id):
		var pkg := UgcProceduralAssetBuilder.build_ugc_package(catalog, b_meta, active_ugc_seed, active_ugc_params)
		b_meta = b_meta.duplicate(false)
		b_meta["aabb"] = pkg.aabb
		b_meta["collider_boxes"] = pkg.get("collider_boxes", [])
	return ValleySceneLoader.collider_layout(block_id, b_meta).boxes


func _is_footprint_inside_room(
	block_id: String,
	world_pos: Vector3,
	rot_y_deg: float,
	mirror_x: bool,
	rec_override: Dictionary = {}
) -> bool:
	if scene_loader == null or not scene_loader.is_indoor_scene or scene_loader.room_spec.is_empty():
		return true
	if not scene_loader.contains_floor_point(world_pos):
		return false
	if catalog == null or not catalog.has_block(block_id):
		return true
	var boxes: Array = _resolve_block_placement_boxes(block_id, rec_override)
	var basis := Basis(Vector3.UP, deg_to_rad(rot_y_deg)) * Basis.from_scale(Vector3(-1.0 if mirror_x else 1.0, 1.0, 1.0))
	var xf := Transform3D(basis, world_pos)
	if boxes.is_empty():
		var sz_f: Vector3 = catalog.get_block_size_vec(block_id)
		var hxf: float = maxf(0.02, sz_f.x * 0.5 - 0.03)
		var hzf: float = maxf(0.02, sz_f.z * 0.5 - 0.03)
		for c_fb in [Vector3(-hxf, 0.0, -hzf), Vector3(hxf, 0.0, -hzf), Vector3(hxf, 0.0, hzf), Vector3(-hxf, 0.0, hzf)]:
			var wp_fb: Vector3 = xf * c_fb
			if not scene_loader.contains_floor_point(Vector3(wp_fb.x, world_pos.y, wp_fb.z)):
				return false
		return true
	for part in boxes:
		var p_sz: Vector3 = part.size
		var hx_p: float = maxf(0.02, p_sz.x * 0.5 - 0.03)
		var hz_p: float = maxf(0.02, p_sz.z * 0.5 - 0.03)
		var p_xf: Transform3D = xf * (part.transform as Transform3D)
		for c_loc in [Vector3(-hx_p, 0.0, -hz_p), Vector3(hx_p, 0.0, -hz_p), Vector3(hx_p, 0.0, hz_p), Vector3(-hx_p, 0.0, hz_p)]:
			var wp: Vector3 = p_xf * c_loc
			if not scene_loader.contains_floor_point(Vector3(wp.x, world_pos.y, wp.z)):
				return false
	return true


static func _make_world_obb_25d(world_xf: Transform3D, box_size: Vector3) -> Dictionary:
	var shrunk: Vector3 = (box_size - Vector3.ONE * 0.04).max(box_size * 0.7)
	var ax_x3: Vector3 = world_xf.basis.x
	var ax_z3: Vector3 = world_xf.basis.z
	var len_x: float = Vector2(ax_x3.x, ax_x3.z).length()
	var len_z: float = Vector2(ax_z3.x, ax_z3.z).length()
	var u0: Vector2 = Vector2(ax_x3.x, ax_x3.z) / maxf(0.0001, len_x)
	var u1: Vector2 = Vector2(ax_z3.x, ax_z3.z) / maxf(0.0001, len_z)
	var hy: float = shrunk.y * 0.5 * maxf(0.0001, absf(world_xf.basis.y.y))
	return {
		"c": Vector2(world_xf.origin.x, world_xf.origin.z),
		"u0": u0,
		"u1": u1,
		"e0": shrunk.x * 0.5 * len_x,
		"e1": shrunk.z * 0.5 * len_z,
		"ymin": world_xf.origin.y - hy,
		"ymax": world_xf.origin.y + hy
	}


static func _obb_25d_intersects(a: Dictionary, b: Dictionary) -> bool:
	if float(a["ymax"]) <= float(b["ymin"]) or float(b["ymax"]) <= float(a["ymin"]):
		return false
	var d: Vector2 = (b["c"] as Vector2) - (a["c"] as Vector2)
	var a_u0: Vector2 = a["u0"]
	var a_u1: Vector2 = a["u1"]
	var b_u0: Vector2 = b["u0"]
	var b_u1: Vector2 = b["u1"]
	var a_e0: float = float(a["e0"])
	var a_e1: float = float(a["e1"])
	var b_e0: float = float(b["e0"])
	var b_e1: float = float(b["e1"])
	for axis in [a_u0, a_u1, b_u0, b_u1]:
		var pa: float = a_e0 * absf(a_u0.dot(axis)) + a_e1 * absf(a_u1.dot(axis))
		var pb: float = b_e0 * absf(b_u0.dot(axis)) + b_e1 * absf(b_u1.dot(axis))
		if absf(d.dot(axis)) >= (pa + pb):
			return false
	return true


func _has_analytical_solid_record_overlap(
	block_id: String,
	world_pos: Vector3,
	rot_y_deg: float,
	mirror_x: bool,
	exclude_uids: Dictionary,
	rec_override: Dictionary = {}
) -> bool:
	if scene_loader == null or catalog == null or not catalog.has_block(block_id):
		return false
	var b_meta: Dictionary = catalog.get_block(block_id)
	if bool(b_meta.get("is_flat_floor", false)) or block_id in ["env_wildflower_patch", "env_tall_grass_tuft"]:
		return false
	var my_boxes: Array = _resolve_block_placement_boxes(block_id, rec_override)
	if my_boxes.is_empty():
		return false
	var my_basis := Basis(Vector3.UP, deg_to_rad(rot_y_deg)) * Basis.from_scale(Vector3(-1.0 if mirror_x else 1.0, 1.0, 1.0))
	var my_xf := Transform3D(my_basis, world_pos)
	var my_obbs: Array[Dictionary] = []
	for mp in my_boxes:
		my_obbs.append(_make_world_obb_25d(my_xf * (mp.transform as Transform3D), mp.size as Vector3))

	for o_rec in scene_loader.spawned_records:
		var od: Dictionary = o_rec.get("data", {})
		var o_uid: String = String(od.get("inst_uid", ""))
		if exclude_uids.has(o_uid):
			continue
		var o_inst: Node3D = o_rec.get("node", null)
		if not is_instance_valid(o_inst):
			continue
		var o_bid: String = String(od.get("id", ""))
		if not catalog.has_block(o_bid) or o_bid in ["env_wildflower_patch", "env_tall_grass_tuft"]:
			continue
		var o_meta: Dictionary = catalog.get_block(o_bid)
		if bool(o_meta.get("is_flat_floor", false)):
			continue
		var o_lay: Dictionary = ValleySceneLoader.collider_layout(o_bid, o_meta)
		if (int(o_lay.get("layers", 1)) & ValleyPhysicsContract.LAYER_WORLD_SOLID) == 0:
			continue
		var o_boxes: Array = o_rec.get("_placement_boxes", o_lay.get("boxes", []))
		if o_boxes.is_empty():
			continue
		var o_xf: Transform3D = ValleySceneLoader.logical_transform(o_rec)
		for op in o_boxes:
			var o_obb: Dictionary = _make_world_obb_25d(o_xf * (op.transform as Transform3D), op.size as Vector3)
			for m_obb in my_obbs:
				if _obb_25d_intersects(m_obb, o_obb):
					return true
	return false


func check_placement_overlap_world(
	block_id: String,
	world_pos: Vector3,
	rot_y_deg: float,
	exclude_rids: Array[RID] = [],
	mirror_override: int = -1,
	rec_override: Dictionary = {}
) -> bool:
	if sub_viewport == null or not catalog.has_block(block_id):
		return false
	var b_meta: Dictionary = catalog.get_block(block_id)
	if bool(b_meta.get("is_flat_floor", false)) or block_id in ["env_wildflower_patch", "env_tall_grass_tuft"]:
		return false
	var boxes: Array = _resolve_block_placement_boxes(block_id, rec_override)
	var mirror: bool = active_mirror_x
	if mirror_override >= 0:
		mirror = (mirror_override > 0)
	elif is_instance_valid(grabbed_node) and grabbed_node.has_meta("record_ref"):
		mirror = grab_mirror_x
	var space := sub_viewport.find_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = ValleyPhysicsContract.LAYER_WORLD_SOLID
	query.exclude = exclude_rids
	var basis := Basis(Vector3.UP, deg_to_rad(rot_y_deg)) * Basis.from_scale(Vector3(-1 if mirror else 1, 1, 1))
	var xf := Transform3D(basis, world_pos)
	var box := BoxShape3D.new()
	query.shape = box
	for part in boxes:
		var size: Vector3 = part.size
		box.size = (size - Vector3.ONE * 0.04).max(size * 0.7)
		var shape_xf: Transform3D = xf * part.transform
		if shape_xf.basis.determinant() < 0:
			shape_xf.basis.x = -shape_xf.basis.x
		query.transform = shape_xf
		var hits: Array[Dictionary] = space.intersect_shape(query, 8)
		for h_info in hits:
			var col_o: Object = h_info.get("collider", null)
			if col_o is Node:
				var cn: Node = col_o as Node
				if cn.is_queued_for_deletion():
					continue
				if cn.has_meta("block_root"):
					var br_v: Variant = cn.get_meta("block_root")
					if br_v is Node and (br_v as Node).is_queued_for_deletion():
						continue
				var p_cur: Node = cn.get_parent()
				var dying_anc: bool = false
				while p_cur != null:
					if p_cur.is_queued_for_deletion():
						dying_anc = true
						break
					p_cur = p_cur.get_parent()
				if dying_anc:
					continue
			return true
	return false


func _compute_smart_placement(
	screen_pos: Vector2,
	block_id: String,
	is_stamp: bool,
	base_rot_y: float,
	y_nudge: float,
	fine_snap: bool,
	kitbash_alt: bool,
	exclude_rids: Array[RID]
) -> Dictionary:
	var ray: Array[Vector3] = _screen_to_ray(screen_pos)
	var ro: Vector3 = ray[0]
	var rd: Vector3 = ray[1]
	var space: PhysicsDirectSpaceState3D = sub_viewport.find_world_3d().direct_space_state
	var mount_mode: String = "ground"
	var surface_binding: Dictionary = {}
	var multi_surf: bool = false
	if not is_stamp and catalog.has_block(block_id):
		mount_mode = String(catalog.get_block(block_id).get("mount", "ground"))
		multi_surf = catalog.is_compact_multi_surface_prop(block_id)
	var step: float = 0.0625 if fine_snap else 0.25

	var out_pos: Vector3 = Vector3(0.0, y_nudge, 0.0)
	var out_rot_y: float = 0.0 if mount_mode == "wall" else base_rot_y
	var out_bldg: String = ""
	var out_face: String = ""
	var out_lbl: String = "像素微调 1px" if fine_snap else "网格 0.25m"
	var support_rids: Array[RID] = exclude_rids.duplicate()
	var resolved: bool = false
	var wall_mounted: bool = false

	# 1. 仅贴墙磁吸
	if mount_mode == "wall":
		var wall_ro: Vector3 = ro
		for _w_pass in range(3):
			var q_wall: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(wall_ro, ro + rd * 120.0, ValleyPhysicsContract.LAYER_WALL_MOUNT_HOST)
			q_wall.exclude = exclude_rids
			var hit_w: Dictionary = space.intersect_ray(q_wall)
			if hit_w.is_empty():
				break
			var hp: Vector3 = hit_w["position"]
			var hn: Vector3 = hit_w["normal"]
			var col_w: Object = hit_w["collider"]
			if absf(hn.y) >= 0.45:
				wall_ro = hp + rd * 0.03
				continue
			if col_w is CollisionObject3D:
				support_rids.append((col_w as CollisionObject3D).get_rid())
			if col_w is Node:
				var cn_w: Node = col_w as Node
				if cn_w.has_meta("bldg_id"):
					out_bldg = String(cn_w.get_meta("bldg_id"))
					out_face = String(cn_w.get_meta("bldg_face"))
				elif cn_w.has_meta("wall_face"):
					out_face = String(cn_w.get_meta("wall_face"))
			out_rot_y = snappedf(rad_to_deg(atan2(hn.x, hn.z)), 0.1)
			var sx: float = snappedf(hp.x, step) if absf(hn.x) < 0.5 else hp.x + hn.x * 0.02
			var sz: float = snappedf(hp.z, step) if absf(hn.z) < 0.5 else hp.z + hn.z * 0.02
			var sy: float = maxf(0.25, snappedf(hp.y, step) + y_nudge)
			out_pos = Vector3(sx, sy, sz)
			var face_zh: String = format_wall_face_zh(out_face, out_rot_y)
			out_lbl = ("外墙·%s" % face_zh) if not out_bldg.is_empty() else ("内墙·%s" % face_zh)
			wall_mounted = true
			resolved = true
			break

	# 2. 多平面智能台面与多层搁板磁吸
	if not resolved and multi_surf:
		var s_step: float = 0.0625 if fine_snap else 0.125
		var g_uid_cur: String = ""
		if grabbed_node != null and grabbed_node.has_meta("record_ref"):
			g_uid_cur = String(((grabbed_node.get_meta("record_ref") as Dictionary).get("data", {}) as Dictionary).get("inst_uid", ""))
		var plane_hit: Dictionary = scene_loader.raycast_multi_surface_planes(ro, rd, g_uid_cur)
		if bool(plane_hit.get("found", false)):
			var h_node: Node3D = plane_hit["host_node"]
			support_rids.append_array(ValleySceneLoader.collect_node_collider_rids(h_node))
			var php: Vector3 = plane_hit["position"]
			out_rot_y = base_rot_y
			out_pos = Vector3(snappedf(php.x, s_step), php.y + y_nudge, snappedf(php.z, s_step))
			if is_zero_approx(y_nudge):
				var mirrored := grab_mirror_x if grabbed_node != null else active_mirror_x
				surface_binding = scene_loader.make_surface_binding(plane_hit, out_pos, out_rot_y, mirrored, g_uid_cur)
				if surface_binding.is_empty() or scene_loader.surface_slot_taken(surface_binding, g_uid_cur):
					return {"pos": out_pos, "rot_y": out_rot_y, "attached_bldg": "", "attached_face": "",
						"snap_label": "层板位置已占用", "ghost_state": "overlap", "can_commit": false, "has_overlap": true}
			out_lbl = "台面"
			resolved = true
		var surf_ex: Array[RID] = exclude_rids.duplicate()
		if not resolved:
			for _pass_i in range(3):
				var q_surf: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ro, ro + rd * 120.0, 4 | 1)
				q_surf.exclude = surf_ex
				var hit_s: Dictionary = space.intersect_ray(q_surf)
				if hit_s.is_empty():
					break
				var hns: Vector3 = hit_s["normal"]
				var hps: Vector3 = hit_s["position"]
				var col_s: Object = hit_s["collider"]
				var hit_bid: String = String((col_s as Node).get_meta("block_id")) if (col_s is Node and (col_s as Node).has_meta("block_id")) else ""
				var is_tall_non_table: bool = (
					xray_mode != "off"
					and catalog.is_tall_xray_occluder_block(hit_bid)
					and (not bool(catalog.get_block(hit_bid).get("is_surface_host", false)) or hps.y > 1.45)
				)
				if is_tall_non_table and col_s is CollisionObject3D:
					surf_ex.append((col_s as CollisionObject3D).get_rid())
					continue
				if hns.y > 0.72 and hps.y > 0.04 and hps.y <= 2.35:
					if col_s is CollisionObject3D:
						support_rids.append((col_s as CollisionObject3D).get_rid())
					out_rot_y = base_rot_y
					out_pos = Vector3(snappedf(hps.x, s_step), hps.y + y_nudge, snappedf(hps.z, s_step))
					out_lbl = "台面"
					resolved = true
				break

	# 3. 室外分层悬崖地形网格 / 桥梁平台
	if not resolved and not scene_loader.is_indoor_scene and terrain_grid != null and terrain_grid.is_active:
		var q_grid: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ro, ro + rd * 140.0, 64 | 4)
		q_grid.exclude = exclude_rids
		var hit_g: Dictionary = space.intersect_ray(q_grid)
		if not hit_g.is_empty():
			var hpg: Vector3 = hit_g["position"]
			var col_g: Object = hit_g["collider"]
			if col_g is CollisionObject3D:
				support_rids.append((col_g as CollisionObject3D).get_rid())
			var gy: float = terrain_grid.get_surface_height_at(hpg.x, hpg.z)
			if hpg.y > gy + 0.18 and (hit_g["normal"] as Vector3).y > 0.72:
				gy = hpg.y
			out_rot_y = 0.0 if mount_mode == "wall" else base_rot_y
			out_pos = Vector3(snappedf(hpg.x, step), gy + y_nudge, snappedf(hpg.z, step))
			out_lbl = "地面"
			resolved = true

	# 4. 室内外基准地面平面
	if not resolved and absf(rd.y) > 0.001:
		var base_y: float = 0.0
		var t: float = (base_y - ro.y) / rd.y
		var gp: Vector3 = ro + rd * t
		out_rot_y = 0.0 if mount_mode == "wall" else base_rot_y
		out_pos = Vector3(snappedf(gp.x, step), base_y + y_nudge, snappedf(gp.z, step))

	var has_overlap: bool = false
	if not is_stamp and catalog.has_block(block_id):
		if mount_mode != "wall" or wall_mounted:
			has_overlap = check_placement_overlap_world(block_id, out_pos, out_rot_y, support_rids)

	var eff_mirror_sp: bool = grab_mirror_x if is_instance_valid(grabbed_node) else active_mirror_x
	var floor_in_bounds: bool = true
	if not is_stamp and mount_mode != "wall" and surface_binding.is_empty() and out_pos.y <= 0.15:
		floor_in_bounds = _is_footprint_inside_room(block_id, out_pos, out_rot_y, eff_mirror_sp)
	elif is_stamp and scene_loader != null and scene_loader.is_indoor_scene:
		floor_in_bounds = scene_loader.contains_floor_point(out_pos)

	var g_state: String = "valid"
	var allow_commit: bool = true
	var invalid_reason: String = ""
	if mount_mode == "wall" and not wall_mounted:
		g_state = "overlap"
		out_lbl = "请瞄准墙面"
		allow_commit = false
		invalid_reason = "wall_required"
	elif (mount_mode == "ground" or (mount_mode != "wall" and surface_binding.is_empty())) and not floor_in_bounds:
		g_state = "overlap"
		out_lbl = "超出室内地板"
		allow_commit = false
		invalid_reason = "outside_room"
	elif kitbash_alt and has_overlap:
		g_state = "kitbash"
		out_lbl = "自由叠放"
		allow_commit = true
	elif has_overlap:
		g_state = "overlap"
		out_lbl = "位置重叠"
		allow_commit = false
		invalid_reason = "overlap"

	return {
		"pos": out_pos,
		"rot_y": out_rot_y,
		"attached_bldg": out_bldg,
		"attached_face": out_face,
		"snap_label": out_lbl,
		"surface_binding": surface_binding,
		"ghost_state": g_state,
		"has_overlap": has_overlap,
		"can_commit": allow_commit,
		"invalid_reason": invalid_reason,
		"wall_mounted": wall_mounted,
		"support_rids": support_rids
	}


func _update_ghost_from_mouse(screen_pos: Vector2, fine_snap: bool, kitbash_alt: bool = false) -> void:
	if ghost_root == null:
		return
	_xray_locked_focus_active = false
	var empty_rids: Array[RID] = []
	var res: Dictionary = _compute_smart_placement(
		screen_pos,
		active_block_id,
		is_prefab_stamp_mode,
		active_rot_y,
		active_y_nudge,
		fine_snap,
		kitbash_alt,
		empty_rids
	)
	ghost_surface_binding = res.get("surface_binding", {})
	ghost_world_pos = res["pos"]
	ghost_effective_rot_y = float(res["rot_y"])
	ghost_attached_bldg = String(res["attached_bldg"])
	ghost_attached_face = String(res["attached_face"])
	ghost_snap_mode_label = String(res["snap_label"])
	ghost_can_commit = bool(res["can_commit"])
	ghost_invalid_reason = String(res.get("invalid_reason", ""))
	catalog.set_ghost_feedback_state(String(res["ghost_state"]))
	_apply_ghost_transform()
	_sync_xray_shader_state()


func _apply_ghost_transform() -> void:
	if ghost_root != null:
		ghost_root.position = ghost_world_pos
		ghost_root.basis = Basis(Vector3.UP, deg_to_rad(ghost_effective_rot_y))
		if not is_prefab_stamp_mode and active_mirror_x:
			ghost_root.basis.x = -ghost_root.basis.x
	_refresh_status_text()


func _begin_grab_on_node(target: Node3D, clone_copy: bool) -> bool:
	if target == null or not is_instance_valid(target) or not target.has_meta("record_ref"):
		return false
	_xray_locked_focus_active = false
	var rec: Dictionary = target.get_meta("record_ref")
	var d: Dictionary = rec["data"]

	if clone_copy:
		var clone_entry: Dictionary = d.duplicate(true)
		clone_entry.erase("surface_binding")
		clone_entry.erase("inst_uid")
		clone_entry.erase("portal_to")
		var cloned_inst: Node3D = scene_loader.spawn_block_from_entry(clone_entry, false)
		if cloned_inst == null or not cloned_inst.has_meta("record_ref"):
			return false
		target = cloned_inst
		rec = cloned_inst.get_meta("record_ref")
		d = rec["data"]
		grab_is_clone = true
	else:
		grab_is_clone = false

	rec["_is_grabbed"] = true
	scene_loader.checkout_node_from_batch(target)
	grabbed_node = target
	grabbed_uid = String(d.get("inst_uid", ""))
	if context_pill != null:
		context_pill.visible = false
	if context_leader != null:
		context_leader.active = false
		context_leader.queue_redraw()
	grabbed_block_id = String(d.get("id", ""))
	grab_start_snap = ValleySceneLoader.capture_node_transform_snapshot(target)
	grab_saved_record = d.duplicate(true)
	grab_rot_y = float(d.get("rot_y", 0.0))
	grab_mirror_x = bool(d.get("mirror_x", target.scale.x < 0.0))
	grab_y_nudge = 0.0
	grab_exclude_rids = ValleySceneLoader.collect_node_collider_rids(target)
	for child in scene_loader.surface_children(grabbed_uid):
		grab_exclude_rids.append_array(ValleySceneLoader.collect_node_collider_rids(child.node))
	grab_can_commit = true
	grab_invalid_reason = ""
	_sync_ghost_visibility()
	_sync_xray_shader_state()
	_refresh_status_text()
	return true


func _update_active_grab_from_mouse(screen_pos: Vector2, fine_snap: bool, kitbash_alt: bool) -> void:
	if grabbed_node == null or not is_instance_valid(grabbed_node):
		grabbed_node = null
		return
	var res: Dictionary = _compute_smart_placement(
		screen_pos,
		grabbed_block_id,
		false,
		grab_rot_y,
		grab_y_nudge,
		fine_snap,
		kitbash_alt,
		grab_exclude_rids
	)
	ghost_snap_mode_label = String(res["snap_label"])
	grab_can_commit = bool(res["can_commit"])
	grab_invalid_reason = String(res.get("invalid_reason", ""))
	scene_loader.transform_placed_block(
		grabbed_node,
		res["pos"] as Vector3,
		float(res["rot_y"]),
		grab_mirror_x,
		String(res["attached_bldg"]),
		String(res["attached_face"]),
		false,
		false,
		res.get("surface_binding", {})
	)
	_sync_xray_shader_state()
	_refresh_status_text()


func _cancel_active_grab() -> void:
	if grabbed_node == null or not is_instance_valid(grabbed_node):
		grabbed_node = null
		return
	if grabbed_node.has_meta("record_ref"):
		(grabbed_node.get_meta("record_ref") as Dictionary)["_is_grabbed"] = false
	if grab_is_clone:
		scene_loader.remove_block_node(grabbed_node)
	else:
		scene_loader.transform_placed_block(
			grabbed_node,
			grab_start_snap.get("pos", grabbed_node.position) as Vector3,
			float(grab_start_snap.get("rot_y", 0.0)),
			bool(grab_start_snap.get("mirror_x", false)),
			String(grab_start_snap.get("attached_bldg", "")),
			String(grab_start_snap.get("attached_face", "")),
			false,
			true,
			grab_start_snap.get("surface_binding", {})
		)
	grabbed_node = null
	grabbed_uid = ""
	grab_saved_record = {}
	grab_exclude_rids.clear()
	_sync_ghost_visibility()
	_sync_xray_shader_state()
	_refresh_status_text()


func _commit_or_revert_active_grab() -> void:
	if grabbed_node == null or not is_instance_valid(grabbed_node):
		grabbed_node = null
		return
	var finished_uid: String = grabbed_uid
	if not grab_can_commit:
		var reason_s: String = grab_invalid_reason
		_cancel_active_grab()
		if reason_s == "wall_required":
			_show_blocker_hint("需贴墙放置")
		elif reason_s == "outside_room":
			_show_blocker_hint("超出房间范围")
		else:
			_show_blocker_hint("位置已占用")
		return

	var after_snap: Dictionary = ValleySceneLoader.capture_node_transform_snapshot(grabbed_node)
	var moved_dist: float = (grab_start_snap.get("pos", Vector3.ZERO) as Vector3).distance_to(after_snap["pos"] as Vector3)
	var rot_diff: float = absf(float(grab_start_snap.get("rot_y", 0.0)) - float(after_snap["rot_y"]))
	var mir_diff: bool = bool(grab_start_snap.get("mirror_x", false)) != bool(after_snap["mirror_x"])
	var actually_changed: bool = grab_is_clone or (moved_dist > 0.005) or (rot_diff > 0.1) or mir_diff or grab_start_snap.get("surface_binding") != after_snap.get("surface_binding")

	if grabbed_node.has_meta("record_ref"):
		(grabbed_node.get_meta("record_ref") as Dictionary)["_is_grabbed"] = false
	if actually_changed:
		scene_loader.transform_placed_block(
			grabbed_node,
			after_snap["pos"] as Vector3,
			float(after_snap["rot_y"]),
			bool(after_snap["mirror_x"]),
			String(after_snap["attached_bldg"]),
			String(after_snap["attached_face"]),
			true,
			true,
			after_snap.get("surface_binding", {})
		)
	else:
		scene_loader.transform_placed_block(
			grabbed_node,
			grab_start_snap.get("pos", grabbed_node.position) as Vector3,
			float(grab_start_snap.get("rot_y", 0.0)),
			bool(grab_start_snap.get("mirror_x", false)),
			String(grab_start_snap.get("attached_bldg", "")),
			String(grab_start_snap.get("attached_face", "")),
			false,
			true,
			grab_start_snap.get("surface_binding", {})
		)
	if grab_is_clone:
		var c_rec: Dictionary = grabbed_node.get_meta("record_ref")
		_push_history({
			"op": "place",
			"inst_uid": grabbed_uid,
			"bundle": {"entry": (c_rec["data"] as Dictionary).duplicate(true), "detached_links": []}
		})
	elif actually_changed:
		_push_history({
			"op": "transform",
			"inst_uid": grabbed_uid,
			"before": grab_start_snap,
			"after": after_snap
		})

	grabbed_node = null
	grabbed_uid = ""
	grab_saved_record = {}
	grab_exclude_rids.clear()
	_sync_ghost_visibility()
	if not finished_uid.is_empty():
		select_inspected_target("asset", finished_uid)
	_sync_xray_shader_state()
	_refresh_status_text()


func raycast_placed_block_xray_aware(screen_pos: Vector2, allow_pierce: bool = true) -> Dictionary:
	var ray: Array[Vector3] = _screen_to_ray(screen_pos)
	var ro: Vector3 = ray[0]
	var rd: Vector3 = ray[1]
	var space: PhysicsDirectSpaceState3D = sub_viewport.find_world_3d().direct_space_state
	var mask: int = 1 | 2 | 4 | 8 | 16 | 32 | 256
	var q1: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ro, ro + rd * 120.0, mask)
	var hit1: Dictionary = space.intersect_ray(q1)
	if hit1.is_empty():
		return {"node": null, "pierced": false, "occluder_id": ""}

	var col1: Object = hit1["collider"]
	var front_block: Node3D = null
	var front_is_tall_occ: bool = false
	var occ_label: String = ""
	var ex_rids: Array[RID] = []

	if col1 is Node and (col1 as Node).has_meta("bldg_id"):
		front_is_tall_occ = true
		occ_label = String((col1 as Node).get_meta("bldg_id"))
		if col1 is CollisionObject3D:
			ex_rids.append((col1 as CollisionObject3D).get_rid())
	elif col1 is Node and (col1 as Node).has_meta("block_root"):
		front_block = (col1 as Node).get_meta("block_root")
		var bid1: String = String((col1 as Node).get_meta("block_id")) if (col1 as Node).has_meta("block_id") else ""
		if catalog.is_tall_xray_occluder_block(bid1):
			front_is_tall_occ = true
			occ_label = _shorten_card_title(String(catalog.get_block(bid1).get("label", bid1)), 6)
			ex_rids = ValleySceneLoader.collect_node_collider_rids(front_block)

	if allow_pierce and xray_mode != "off" and front_is_tall_occ and not ex_rids.is_empty():
		var dist1: float = ro.distance_to(hit1["position"] as Vector3)
		var deepest_pierced_occ: Node3D = null
		for _step in range(5):
			var q2: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ro, ro + rd * 120.0, 1 | 2 | 4 | 8 | 16 | 256)
			q2.exclude = ex_rids
			var hit2: Dictionary = space.intersect_ray(q2)
			if hit2.is_empty():
				break
			var col2: Object = hit2["collider"]
			if col2 is Node and (col2 as Node).has_meta("block_root"):
				var behind_node: Node3D = (col2 as Node).get_meta("block_root")
				var behind_bid: String = String((col2 as Node).get_meta("block_id")) if (col2 as Node).has_meta("block_id") else ""
				var dist2: float = ro.distance_to(hit2["position"] as Vector3)
				if behind_node != front_block and (dist2 - dist1) > 0.30 and (dist2 - dist1) < 13.5:
					if catalog.is_tall_xray_occluder_block(behind_bid):
						deepest_pierced_occ = behind_node
						occ_label = _shorten_card_title(String(catalog.get_block(behind_bid).get("label", behind_bid)), 6)
						ex_rids.append_array(ValleySceneLoader.collect_node_collider_rids(behind_node))
						continue
					return {
						"node": behind_node,
						"pierced": true,
						"occluder_id": occ_label,
						"behind_pos": behind_node.global_position
					}
			if col2 is CollisionObject3D:
				ex_rids.append((col2 as CollisionObject3D).get_rid())
			else:
				break
		if deepest_pierced_occ != null:
			return {
				"node": deepest_pierced_occ,
				"pierced": true,
				"occluder_id": occ_label,
				"behind_pos": deepest_pierced_occ.global_position
			}

	return {"node": front_block, "pierced": false, "occluder_id": ""}


func _raycast_placed_block(screen_pos: Vector2, allow_pierce: bool = true) -> Node3D:
	var info: Dictionary = raycast_placed_block_xray_aware(screen_pos, allow_pierce and not Input.is_key_pressed(KEY_SHIFT))
	return info.get("node", null)


func _raycast_parametric_building(screen_pos: Vector2) -> String:
	var ray: Array[Vector3] = _screen_to_ray(screen_pos)
	var space: PhysicsDirectSpaceState3D = sub_viewport.find_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray[0], ray[0] + ray[1] * 120.0, 32)
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		var col: Object = hit["collider"]
		if col is Node and (col as Node).has_meta("bldg_id"):
			return String((col as Node).get_meta("bldg_id"))
	return ""


func handle_workbench_input(event: InputEvent) -> bool:
	if not is_open:
		return false
	if is_formal_decor_mode and owned_decor != null:
		return owned_decor.handle_input(event)

	if search_input != null and search_input.has_focus() and event is InputEventKey:
		var sk: InputEventKey = event as InputEventKey
		if sk.pressed and sk.keycode == KEY_ESCAPE:
			search_input.release_focus()
			return true
		return false

	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if topology_overlay != null:
			topology_overlay.cursor_screen_pos = mm.position
		if grabbed_node != null:
			_update_active_grab_from_mouse(mm.position, Input.is_key_pressed(KEY_SHIFT), Input.is_key_pressed(KEY_ALT))
			return true
		if is_marquee_dragging:
			marquee_end = mm.position
			var rx: float = minf(marquee_start.x, marquee_end.x)
			var ry: float = minf(marquee_start.y, marquee_end.y)
			var rw: float = absf(marquee_end.x - marquee_start.x)
			var rh: float = absf(marquee_end.y - marquee_start.y)
			var rect: Rect2 = Rect2(Vector2(rx, ry), Vector2(rw, rh))
			marquee_box_panel.visible = true
			marquee_box_panel.position = rect.position
			marquee_box_panel.size = rect.size
			_evaluate_marquee_selection(rect)
			_refresh_status_text()
			return true

		if not _is_over_ui(mm.position):
			var p_info: Dictionary = raycast_placed_block_xray_aware(mm.position, not Input.is_key_pressed(KEY_SHIFT))
			var hit_p_node: Node3D = p_info.get("node", null)
			_last_pierced_occluder_id = String(p_info.get("occluder_id", "")) if bool(p_info.get("pierced", false)) else ""
			if bool(p_info.get("pierced", false)) and hit_p_node != null:
				_xray_hover_focus_active = true
				_xray_hover_focus_world = hit_p_node.global_position + Vector3(0.0, 0.45, 0.0)
			else:
				_xray_hover_focus_active = false

			if is_topology_mode:
				hovered_topology_uid = ""
				if hit_p_node != null and hit_p_node.has_meta("record_ref"):
					hovered_topology_uid = String(((hit_p_node.get_meta("record_ref") as Dictionary)["data"] as Dictionary).get("inst_uid", ""))
				if topology_overlay != null:
					topology_overlay.hovered_uid = hovered_topology_uid
				_sync_xray_shader_state()
				_refresh_status_text()
			elif is_grab_mode:
				hovered_grab_uid = ""
				if hit_p_node != null and hit_p_node.has_meta("record_ref"):
					hovered_grab_uid = String(((hit_p_node.get_meta("record_ref") as Dictionary)["data"] as Dictionary).get("inst_uid", ""))
				_sync_xray_shader_state()
				_refresh_status_text()
			elif is_terra_mode:
				if scene_loader != null and scene_loader.is_indoor_scene:
					_update_indoor_decor_hover_and_drag(mm.position)
				else:
					hovered_cell = _raycast_terrain_cell(mm.position)
					if terrain_grid != null and terrain_grid.is_active and mat_ground != null:
						if terrain_grid.is_in_bounds(hovered_cell.x, hovered_cell.y):
							var cc: Vector3 = terrain_grid.cell_center_world(hovered_cell.x, hovered_cell.y)
							mat_ground.set_shader_parameter("hovered_cell_center", Vector2(cc.x, cc.z))
						else:
							mat_ground.set_shader_parameter("hovered_cell_center", Vector2(9999.0, 9999.0))
					if is_terra_dragging and hovered_cell != last_terra_drag_cell:
						if active_terra_tool in ["water", "path_stone", "path_dirt", "path_brick"]:
							last_terra_drag_cell = hovered_cell
							_apply_terra_action_at(hovered_cell, terra_drag_button)
				_refresh_status_text()
			elif not is_marquee_mode:
				if _can_place_from_drawer():
					_update_ghost_from_mouse(mm.position, Input.is_key_pressed(KEY_SHIFT), Input.is_key_pressed(KEY_ALT))
					if is_brush_dragging and (not is_prefab_stamp_mode) and bool(catalog.get_block(active_block_id).get("brushable", false)):
						if ghost_world_pos.distance_to(last_brush_pos) >= 0.92:
							_place_brush_scatter_instance()
				else:
					is_brush_dragging = false
					_sync_ghost_visibility()
		return false

	if event is InputEventMouseButton and not event.pressed:
		var mb_up: InputEventMouseButton = event as InputEventMouseButton
		if mb_up.button_index == MOUSE_BUTTON_LEFT and grabbed_node != null:
			_commit_or_revert_active_grab()
			return true
		if mb_up.button_index == MOUSE_BUTTON_LEFT and is_marquee_dragging:
			is_marquee_dragging = false
			var cnt_sel: int = marquee_selected_nodes.size() + marquee_selected_bldgs.size()
			if cnt_sel == 0:
				marquee_box_panel.visible = false
			_refresh_status_text()
			return true
		if mb_up.button_index == MOUSE_BUTTON_LEFT or mb_up.button_index == MOUSE_BUTTON_RIGHT:
			_finalize_active_paint_or_terra_stroke()

	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if search_input != null and search_input.has_focus() and not search_input.get_global_rect().has_point(mb.position):
			search_input.release_focus()
		if _is_over_ui(mb.position):
			return false

		if grabbed_node != null:
			var g_step: float = 90.0 if mb.ctrl_pressed else 45.0
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				if not _is_wall_only_block(grabbed_block_id):
					grab_rot_y = step_acnh_8dir_yaw(grab_rot_y, 1.0, g_step)
					_update_active_grab_from_mouse(mb.position, mb.shift_pressed, mb.alt_pressed)
				return true
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				if not _is_wall_only_block(grabbed_block_id):
					grab_rot_y = step_acnh_8dir_yaw(grab_rot_y, -1.0, g_step)
					_update_active_grab_from_mouse(mb.position, mb.shift_pressed, mb.alt_pressed)
				return true
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_cancel_active_grab()
				return true

		if is_topology_mode and scene_loader != null and scene_loader.capability_bus != null:
			var hit_node: Node3D = _raycast_placed_block(mb.position)
			var hit_uid: String = ""
			if hit_node != null and hit_node.has_meta("record_ref"):
				hit_uid = String(((hit_node.get_meta("record_ref") as Dictionary)["data"] as Dictionary).get("inst_uid", ""))
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if hit_uid.is_empty():
					topology_overlay.pending_source_uid = ""
				elif topology_overlay.pending_source_uid.is_empty():
					topology_overlay.pending_source_uid = hit_uid
				elif topology_overlay.pending_source_uid == hit_uid:
					topology_overlay.pending_source_uid = ""
				else:
					scene_loader.capability_bus.add_or_toggle_smart_link(scene_loader, topology_overlay.pending_source_uid, hit_uid)
					topology_overlay.pending_source_uid = ""
					_rebuild_mode_drawer()
				_refresh_status_text()
				return true
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				if not topology_overlay.pending_source_uid.is_empty():
					topology_overlay.pending_source_uid = ""
				elif not hit_uid.is_empty():
					scene_loader.capability_bus.interact_with_asset_uid(scene_loader, hit_uid)
				_refresh_status_text()
				return true

		if is_marquee_mode and mb.button_index == MOUSE_BUTTON_LEFT:
			is_marquee_dragging = true
			marquee_start = mb.position
			marquee_end = mb.position
			marquee_box_panel.visible = true
			marquee_box_panel.position = mb.position
			marquee_box_panel.size = Vector2.ZERO
			return true

		if is_terra_mode:
			if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
				if scene_loader != null and scene_loader.is_indoor_scene:
					_handle_indoor_decor_click(mb.position, mb.button_index)
					return true
				_terra_stroke_before = _capture_terrain_and_elevation_snapshot()
				hovered_cell = _raycast_terrain_cell(mb.position)
				is_terra_dragging = true
				terra_drag_button = mb.button_index
				last_terra_drag_cell = hovered_cell
				_apply_terra_action_at(hovered_cell, mb.button_index)
				return true

		if is_grab_mode:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				var grab_hit: Node3D = _raycast_placed_block(mb.position)
				if grab_hit != null:
					_begin_grab_on_node(grab_hit, mb.alt_pressed)
					return true
				elif not scene_loader.is_indoor_scene:
					var b_hit: String = _raycast_parametric_building(mb.position)
					if not b_hit.is_empty():
						select_inspected_target("building", b_hit)
						return true
				clear_inspected_target()
				return true
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_delete_at_mouse(mb.position)
				return true
			elif mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				var h_target: Node3D = _raycast_placed_block(mb.position)
				if h_target != null and h_target.has_meta("record_ref"):
					var h_data: Dictionary = (h_target.get_meta("record_ref") as Dictionary)["data"]
					var h_bid: String = String(h_data.get("id", ""))
					if _is_wall_only_block(h_bid):
						return true
					var r_uid: String = String(h_data.get("inst_uid", ""))
					var h_step: float = 90.0 if mb.ctrl_pressed else 45.0
					var dir_s: float = 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
					execute_nondestructive_transform(
						r_uid,
						h_target.position,
						step_acnh_8dir_yaw(float(h_data.get("rot_y", 0.0)), dir_s, h_step),
						bool(h_data.get("mirror_x", false)),
						true
					)
					if inspected_kind == "asset" and inspected_id == r_uid:
						_rebuild_context_pill()
					return true

		var rot_step: float = _get_active_rotation_step_deg(mb.ctrl_pressed)
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if not _can_place_from_drawer():
				return true
			if is_prefab_stamp_mode or not _is_wall_only_block(active_block_id):
				active_rot_y = step_acnh_8dir_yaw(active_rot_y, 1.0, rot_step)
				_update_ghost_from_mouse(mb.position, mb.shift_pressed, mb.alt_pressed)
			return true
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if not _can_place_from_drawer():
				return true
			if is_prefab_stamp_mode or not _is_wall_only_block(active_block_id):
				active_rot_y = step_acnh_8dir_yaw(active_rot_y, -1.0, rot_step)
				_update_ghost_from_mouse(mb.position, mb.shift_pressed, mb.alt_pressed)
			return true
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.ctrl_pressed and mb.shift_pressed:
				var quick_grab: Node3D = _raycast_placed_block(mb.position)
				if quick_grab != null:
					_begin_grab_on_node(quick_grab, false)
					return true
			elif mb.ctrl_pressed and mb.alt_pressed:
				var picked: Node3D = _raycast_placed_block(mb.position)
				if picked != null:
					_eyedropper_pick_node(picked)
				return true
			elif mb.ctrl_pressed:
				var insp_node: Node3D = _raycast_placed_block(mb.position)
				if insp_node != null and insp_node.has_meta("record_ref"):
					var i_uid: String = String(((insp_node.get_meta("record_ref") as Dictionary)["data"] as Dictionary).get("inst_uid", ""))
					select_inspected_target("asset", i_uid)
					return true
				if not scene_loader.is_indoor_scene:
					var bid: String = _raycast_parametric_building(mb.position)
					if not bid.is_empty():
						select_inspected_target("building", bid)
						return true
			elif mb.shift_pressed and is_paint_panel_open and not active_custom_remap.is_empty():
				var paint_target: Node3D = _raycast_placed_block(mb.position)
				if paint_target != null:
					_paint_node_with_history(paint_target, active_custom_remap)
				return true

			if not _can_place_from_drawer():
				var has_cards: bool = drawer_items_box != null and drawer_items_box.get_child_count() > 0 and (drawer_items_box.get_child(0) is Button)
				_show_blocker_hint("请先选择搜索结果" if has_cards else "无匹配家具")
				return true
			if is_prefab_stamp_mode:
				_stamp_current_prefab()
			elif bool(catalog.get_block(active_block_id).get("brushable", false)):
				is_brush_dragging = true
				last_brush_pos = ghost_world_pos
				_place_current_ghost(mb.alt_pressed)
			else:
				_place_current_ghost(mb.alt_pressed)
			return true
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_delete_at_mouse(mb.position)
			return true

	if event is InputEventKey and event.pressed and not event.echo:
		var kev: InputEventKey = event as InputEventKey
		if kev.ctrl_pressed and kev.keycode == KEY_S:
			_save_json_now()
			return true
		if kev.ctrl_pressed and kev.shift_pressed and kev.keycode == KEY_Z:
			perform_redo()
			return true
		if kev.ctrl_pressed and kev.keycode == KEY_Y:
			perform_redo()
			return true
		if kev.ctrl_pressed and kev.keycode == KEY_Z:
			perform_undo()
			return true
		if kev.ctrl_pressed and kev.keycode == KEY_G:
			_capture_marquee_to_prefab_action()
			return true
		if kev.ctrl_pressed and kev.keycode == KEY_F:
			if search_input != null and search_input.visible:
				search_input.grab_focus()
				return true

		match kev.keycode:
			KEY_BACKSLASH:
				cycle_xray_mode()
				return true
			KEY_ESCAPE:
				if search_input != null and search_input.has_focus():
					search_input.release_focus()
				elif grabbed_node != null:
					_cancel_active_grab()
				elif is_marquee_dragging:
					is_marquee_dragging = false
					if marquee_box_panel != null:
						marquee_box_panel.visible = false
				elif not inspected_kind.is_empty():
					clear_inspected_target()
				elif is_paint_panel_open:
					toggle_paint_studio(0)
				elif not drawer_search_query.is_empty() and not is_terra_mode and not is_topology_mode:
					set_drawer_search_filter("")
				elif is_grab_mode:
					set_grab_mode(false)
				elif is_terra_mode:
					set_terra_mode(false)
				elif is_topology_mode:
					set_topology_mode(false)
				elif is_marquee_mode:
					set_marquee_mode(false)
				else:
					set_workbench_open(false)
				return true
			KEY_SPACE:
				if grabbed_node != null:
					_cancel_active_grab()
				else:
					set_grab_mode(not is_grab_mode)
				return true
			KEY_F2:
				emit_signal("request_adjust_solar_hour", -0.75)
				return true
			KEY_F3:
				emit_signal("request_adjust_solar_hour", 0.75)
				return true
			KEY_P:
				var pk: Node3D = _raycast_placed_block(get_viewport().get_mouse_position())
				if pk != null:
					_eyedropper_pick_node(pk)
					return true
			KEY_QUOTELEFT, KEY_ASCIITILDE:
				set_topology_mode(not is_topology_mode)
				return true
			KEY_ENTER, KEY_KP_ENTER:
				if not scene_loader.is_indoor_scene:
					_spawn_linked_interior_for_target_door_action()
					return true
			KEY_F12:
				_capture_postcard_snapshot()
				return true
			KEY_I:
				toggle_paint_studio(-1)
				return true
			KEY_H:
				_toggle_context_chemistry_action()
				return true
			KEY_Y:
				set_terra_mode(not is_terra_mode)
				return true
			KEY_R:
				var r_stp: float = _get_active_rotation_step_deg(kev.alt_pressed)
				if grabbed_node != null:
					if not _is_wall_only_block(grabbed_block_id):
						grab_rot_y = step_acnh_8dir_yaw(grab_rot_y, 1.0, r_stp)
						_update_active_grab_from_mouse(get_viewport().get_mouse_position(), kev.shift_pressed, kev.alt_pressed)
				elif is_grab_mode and inspected_kind == "asset" and not inspected_id.is_empty():
					var r_ins: Dictionary = scene_loader.find_record_by_uid(inspected_id)
					if not r_ins.is_empty() and is_instance_valid(r_ins["node"]):
						var ins_bid: String = String((r_ins["data"] as Dictionary).get("id", ""))
						if not _is_wall_only_block(ins_bid):
							var n_ins: Node3D = r_ins["node"]
							var d_ins: Dictionary = r_ins["data"]
							execute_nondestructive_transform(inspected_id, n_ins.position, step_acnh_8dir_yaw(float(d_ins.get("rot_y", 0.0)), 1.0, r_stp), bool(d_ins.get("mirror_x", false)), true)
							_rebuild_context_pill()
				elif is_prefab_stamp_mode or not _is_wall_only_block(active_block_id):
					active_rot_y = step_acnh_8dir_yaw(active_rot_y, 1.0, r_stp)
					ghost_effective_rot_y = active_rot_y
					_apply_ghost_transform()
					_refresh_status_text()
				return true
			KEY_F:
				if grabbed_node != null:
					grab_mirror_x = not grab_mirror_x
					_update_active_grab_from_mouse(get_viewport().get_mouse_position(), kev.shift_pressed, kev.alt_pressed)
				else:
					active_mirror_x = not active_mirror_x
					_apply_ghost_transform()
				return true
			KEY_V:
				var vnames: Array[String] = catalog.get_variant_names(active_block_id)
				var vi: int = vnames.find(active_variant)
				active_variant = vnames[(vi + 1) % vnames.size()]
				_refresh_ghost_mesh()
				_refresh_status_text()
				return true
			KEY_C:
				var hovered: Node3D = _raycast_placed_block(get_viewport().get_mouse_position())
				if hovered != null:
					if is_paint_panel_open and not active_custom_remap.is_empty():
						_paint_node_with_history(hovered, active_custom_remap)
					else:
						_cycle_variant_with_history(hovered)
				return true
			KEY_Q:
				if grabbed_node != null:
					grab_y_nudge = clampf(grab_y_nudge - 0.125, -2.0, 6.0)
					_update_active_grab_from_mouse(get_viewport().get_mouse_position(), kev.shift_pressed, kev.alt_pressed)
				else:
					active_y_nudge = clampf(active_y_nudge - 0.125, -2.0, 6.0)
					ghost_world_pos.y -= 0.125
					_apply_ghost_transform()
				return true
			KEY_E:
				if grabbed_node != null:
					grab_y_nudge = clampf(grab_y_nudge + 0.125, -2.0, 6.0)
					_update_active_grab_from_mouse(get_viewport().get_mouse_position(), kev.shift_pressed, kev.alt_pressed)
				else:
					active_y_nudge = clampf(active_y_nudge + 0.125, -2.0, 6.0)
					ghost_world_pos.y += 0.125
					_apply_ghost_transform()
				return true
			KEY_X, KEY_DELETE, KEY_BACKSPACE:
				if inspected_kind == "asset" and not inspected_id.is_empty():
					delete_asset_by_uid_with_history(inspected_id)
				else:
					var del_mp := get_viewport().get_mouse_position()
					if not _is_over_ui(del_mp):
						_delete_at_mouse(del_mp)
				return true
			KEY_Z:
				_randomize_ugc_seed_action()
				return true
			KEY_O:
				_cycle_ugc_substyle_action()
				return true
			KEY_SEMICOLON:
				_resize_ugc_width_action(-1)
				return true
			KEY_APOSTROPHE:
				_resize_ugc_width_action(1)
				return true
			KEY_J:
				_save_custom_ugc_blueprint_action()
				return true
			KEY_B:
				_toggle_arch_context_inspector()
				return true
			KEY_N:
				_spawn_new_building_at_center()
				return true
			KEY_L:
				_toggle_building_floors()
				return true
			KEY_K:
				_cycle_building_roof()
				return true
			KEY_G:
				_cycle_arch_theme()
				return true
			KEY_M:
				emit_signal("request_cycle_biome")
				return true
			KEY_U:
				emit_signal("request_cycle_weather")
				return true
			KEY_BRACKETLEFT:
				_resize_active_arch(-0.5, 0.0)
				return true
			KEY_BRACKETRIGHT:
				_resize_active_arch(0.5, 0.0)
				return true
			KEY_MINUS:
				_resize_active_arch(0.0, -0.5)
				return true
			KEY_EQUAL:
				_resize_active_arch(0.0, 0.5)
				return true

	return false


func _eyedropper_pick_node(picked: Node3D) -> void:
	if not picked.has_meta("record_ref"):
		return
	if is_terra_mode or is_topology_mode or is_marquee_mode:
		activate_build_mode()
	var rec: Dictionary = picked.get_meta("record_ref")
	var d: Dictionary = rec["data"]
	is_grab_mode = false
	is_prefab_stamp_mode = false
	active_block_id = String(d["id"])
	active_variant = String(d.get("variant", "default"))
	active_custom_remap = (d.get("custom_remap", {}) as Dictionary).duplicate(true) if d.get("custom_remap", null) is Dictionary else {}
	active_rot_y = 0.0 if _is_wall_only_block(active_block_id) else float(d.get("rot_y", 0.0))
	active_mirror_x = bool(d.get("mirror_x", false))
	active_ugc_seed = int(d.get("ugc_seed", 101))
	active_ugc_params = (d.get("ugc_params", {}) as Dictionary).duplicate(true) if d.get("ugc_params", null) is Dictionary else {}
	var pick_tab_id: String = "wall_mount" if _is_wall_only_block(active_block_id) else String(catalog.get_block(active_block_id).get("category", ""))
	for ci in range(catalog.categories.size()):
		if String((catalog.categories[ci] as Dictionary).get("id", "")) == pick_tab_id:
			active_cat_idx = ci
			break
	if _is_wall_only_block(active_block_id):
		ghost_effective_rot_y = 0.0
		ghost_can_commit = false
		ghost_invalid_reason = "wall_required"
		ghost_snap_mode_label = "请瞄准墙面"
	else:
		ghost_invalid_reason = ""
	_select_category(active_cat_idx)
	_rebuild_paint_panel()
	_refresh_ghost_mesh()


func _paint_node_with_history(target: Node3D, new_rm: Dictionary) -> void:
	if not target.has_meta("record_ref"):
		return
	var rec: Dictionary = target.get_meta("record_ref")
	var d: Dictionary = rec["data"]
	var uid: String = String(d.get("inst_uid", ""))
	var old_rm: Dictionary = (d.get("custom_remap", {}) as Dictionary).duplicate(true) if d.get("custom_remap", null) is Dictionary else {}
	var cur_v: String = String(d.get("variant", "default"))
	scene_loader.paint_placed_node_custom_remap(target, new_rm)
	_push_history({
		"op": "paint",
		"inst_uid": uid,
		"before_remap": old_rm,
		"after_remap": new_rm.duplicate(true),
		"before_variant": cur_v,
		"after_variant": cur_v
	})


func _cycle_variant_with_history(target: Node3D) -> void:
	if not target.has_meta("record_ref"):
		return
	var rec: Dictionary = target.get_meta("record_ref")
	var d: Dictionary = rec["data"]
	var uid: String = String(d.get("inst_uid", ""))
	var old_rm: Dictionary = (d.get("custom_remap", {}) as Dictionary).duplicate(true) if d.get("custom_remap", null) is Dictionary else {}
	var old_v: String = String(d.get("variant", "default"))
	var nv: String = scene_loader.cycle_node_variant(target)
	_push_history({
		"op": "paint",
		"inst_uid": uid,
		"before_remap": old_rm,
		"after_remap": old_rm.duplicate(true),
		"before_variant": old_v,
		"after_variant": nv
	})


func _stamp_current_prefab() -> void:
	if not _can_place_from_drawer():
		return
	if catalog.prefab_mgr == null or not catalog.prefab_mgr.has_prefab(active_prefab_id):
		return
	var undo_rec: Dictionary = catalog.prefab_mgr.stamp_prefab_into_scene(scene_loader, active_prefab_id, ghost_world_pos, ghost_effective_rot_y)
	if not undo_rec.is_empty():
		var uids: Array[String] = []
		var bundles: Array[Dictionary] = []
		for n_v in undo_rec.get("nodes", []):
			if n_v is Node3D and is_instance_valid(n_v) and (n_v as Node3D).has_meta("record_ref"):
				var rd: Dictionary = ((n_v as Node3D).get_meta("record_ref") as Dictionary)["data"]
				uids.append(String(rd.get("inst_uid", "")))
				bundles.append({"entry": rd.duplicate(true), "detached_links": []})
		var b_specs: Array[Dictionary] = []
		for bid_v in undo_rec.get("bldg_ids", []):
			for bs in scene_loader.outdoor_buildings:
				if String(bs.get("id", "")) == String(bid_v):
					b_specs.append(bs.duplicate(true))
		_push_history({
			"op": "stamp_prefab",
			"inst_uids": uids,
			"bundles": bundles,
			"bldg_specs": b_specs
		})
		_refresh_status_text()


func _place_current_ghost(kitbash_alt: bool = false) -> void:
	if not _can_place_from_drawer():
		return
	_update_ghost_from_mouse(get_viewport().get_mouse_position(), Input.is_key_pressed(KEY_SHIFT), kitbash_alt)
	if ghost_invalid_reason == "wall_required":
		_show_blocker_hint("需贴墙放置")
		return
	if ghost_invalid_reason == "outside_room":
		_show_blocker_hint("超出房间范围")
		return
	if not ghost_can_commit and not kitbash_alt:
		_show_blocker_hint("位置已占用")
		return
	var is_ugc: bool = catalog.is_ugc_procedural(active_block_id)
	var entry: Dictionary = {
		"id": active_block_id,
		"pos": [ghost_world_pos.x, ghost_world_pos.y, ghost_world_pos.z],
		"rot_y": ghost_effective_rot_y,
		"mirror_x": active_mirror_x,
		"variant": active_variant,
		"attached_bldg": ghost_attached_bldg,
		"attached_face": ghost_attached_face,
		"surface_binding": ghost_surface_binding
	}
	if not active_custom_remap.is_empty():
		entry["custom_remap"] = active_custom_remap.duplicate(true)
	if is_ugc:
		entry["ugc_seed"] = active_ugc_seed
		if not active_ugc_params.is_empty():
			entry["ugc_params"] = active_ugc_params.duplicate(true)
	var inst: Node3D = scene_loader.spawn_block_from_entry(entry, true)
	if inst != null and inst.has_meta("record_ref"):
		var rd: Dictionary = (inst.get_meta("record_ref") as Dictionary)["data"]
		var uid: String = String(rd.get("inst_uid", ""))
		_push_history({
			"op": "place",
			"inst_uid": uid,
			"bundle": {"entry": rd.duplicate(true), "detached_links": []}
		})
		if is_ugc and not Input.is_key_pressed(KEY_SHIFT):
			active_ugc_seed = (active_ugc_seed + 43) % 9973 + 101
			_refresh_ghost_mesh()
		_refresh_status_text()


func delete_asset_by_uid_with_history(inst_uid: String) -> Dictionary:
	if grabbed_node != null and grabbed_uid == inst_uid:
		_cancel_active_grab()
	var rec: Dictionary = scene_loader.find_record_by_uid(inst_uid)
	if rec.is_empty():
		return {"ok": false, "msg": "Asset not found: " + inst_uid}
	var target: Node3D = rec.get("node", null)
	if not is_instance_valid(target):
		return {"ok": false}
	var bundle: Dictionary = scene_loader.remove_block_node_bundle(target)
	if inspected_kind == "asset" and scene_loader.find_record_by_uid(inspected_id).is_empty():
		clear_inspected_target()
	if not bundle.is_empty():
		_push_history({
			"op": "delete",
			"inst_uid": inst_uid,
			"bundle": bundle
		})
		_refresh_status_text()
		return {
			"ok": true,
			"inst_uid": inst_uid,
			"captured_links": (bundle.get("detached_links", []) as Array).size()
		}
	return {"ok": false}


func _delete_at_mouse(screen_pos: Vector2) -> void:
	var target: Node3D = _raycast_placed_block(screen_pos)
	if target != null and target.has_meta("record_ref"):
		var uid: String = String(((target.get_meta("record_ref") as Dictionary)["data"] as Dictionary).get("inst_uid", ""))
		if inspected_kind == "asset" and inspected_id == uid:
			clear_inspected_target()
		var bundle: Dictionary = scene_loader.remove_block_node_bundle(target)
		if not bundle.is_empty():
			_push_history({"op": "delete", "inst_uid": uid, "bundle": bundle})
			_refresh_status_text()


func perform_undo() -> Dictionary:
	if grabbed_node != null:
		_cancel_active_grab()
	_finalize_active_paint_or_terra_stroke()
	return history_ctrl.perform_undo(self, scene_loader)


func perform_redo() -> Dictionary:
	if grabbed_node != null:
		_cancel_active_grab()
	_finalize_active_paint_or_terra_stroke()
	return history_ctrl.perform_redo(self, scene_loader)


func execute_nondestructive_transform(
	inst_uid: String,
	new_pos: Vector3,
	new_rot_y: float,
	new_mirror_x: bool,
	record_undo: bool = true
) -> Dictionary:
	if scene_loader == null:
		return {"ok": false, "msg": "scene_loader missing"}
	if grabbed_node != null and grabbed_uid == inst_uid:
		_cancel_active_grab()
	var rec: Dictionary = scene_loader.find_record_by_uid(inst_uid)
	if rec.is_empty():
		return {"ok": false, "msg": "Asset not found: " + inst_uid}
	var inst: Node3D = rec.get("node", null)
	if not is_instance_valid(inst):
		return {"ok": false, "msg": "Invalid node for: " + inst_uid}
	var d: Dictionary = rec.get("data", {})
	var bid_tr: String = String(d.get("id", ""))
	var is_wall_b: bool = _is_wall_only_block(bid_tr)
	if is_wall_b:
		var cur_rot: float = float(d.get("rot_y", inst.rotation_degrees.y))
		var rot_delta: float = absf(fposmod(new_rot_y - cur_rot + 180.0, 360.0) - 180.0)
		if new_pos.distance_to(inst.position) <= 0.01 and rot_delta > 0.5:
			return {"ok": false, "reason": "wall_mount_auto_oriented", "msg": "墙挂家具自动贴合墙面朝向，无需手动旋转"}
		if scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty() and new_pos.distance_to(inst.position) > 0.01:
			var rs_w: Dictionary = scene_loader.room_spec
			var hx_w: float = float(rs_w.get("width_m", 16.0)) * 0.5
			var hz_w: float = float(rs_w.get("depth_m", 10.5)) * 0.5
			var wh_w: float = float(rs_w.get("wall_height_m", 5.8))
			var fz_w: float = RoomShellBuilder.front_z(rs_w)
			if absf(new_pos.x) > hx_w + 0.35 or new_pos.z < -hz_w - 0.35 or new_pos.z > fz_w + 0.35 or new_pos.y < 0.05 or new_pos.y > wh_w + 0.25:
				_show_blocker_hint("超出房间范围")
				return {"ok": false, "reason": "outside_room", "msg": "超出房间范围"}
	else:
		var stays_on_surface: bool = false
		if d.has("surface_binding"):
			var cand_sb: Dictionary = scene_loader.make_surface_binding(d["surface_binding"], new_pos, new_rot_y, new_mirror_x, inst_uid)
			stays_on_surface = not cand_sb.is_empty()
		if not stays_on_surface:
			if not _is_footprint_inside_room(bid_tr, new_pos, new_rot_y, new_mirror_x, rec):
				_show_blocker_hint("超出房间范围")
				return {"ok": false, "reason": "outside_room", "msg": "超出房间范围"}
			var ex_rids: Array[RID] = ValleySceneLoader.collect_node_collider_rids(inst)
			var ex_uids: Dictionary = {inst_uid: true}
			for ch_rec in scene_loader.surface_children(inst_uid):
				ex_rids.append_array(ValleySceneLoader.collect_node_collider_rids(ch_rec.node))
				var ch_uid: String = String((ch_rec.get("data", {}) as Dictionary).get("inst_uid", ""))
				if not ch_uid.is_empty():
					ex_uids[ch_uid] = true
			var mir_flag: int = 1 if new_mirror_x else 0
			if check_placement_overlap_world(bid_tr, new_pos, new_rot_y, ex_rids, mir_flag, rec) or _has_analytical_solid_record_overlap(bid_tr, new_pos, new_rot_y, new_mirror_x, ex_uids, rec):
				_show_blocker_hint("位置已占用")
				return {"ok": false, "reason": "overlap", "msg": "位置已占用"}

	return super.execute_nondestructive_transform(inst_uid, new_pos, new_rot_y, new_mirror_x, record_undo)


func _apply_outdoor_buildings_snapshot(bldgs_snap: Array, sel_id: String) -> void:
	scene_loader.outdoor_buildings.clear()
	for bv in bldgs_snap:
		if bv is Dictionary:
			scene_loader.outdoor_buildings.append((bv as Dictionary).duplicate(true))
	scene_loader.selected_bldg_id = sel_id
	scene_loader._rebuild_all_outdoor_buildings()
	scene_loader.emit_signal("structure_changed")


func _cycle_selected_building() -> void:
	if scene_loader.is_indoor_scene:
		return
	var b: Dictionary = scene_loader.cycle_selected_outdoor_building()
	if not b.is_empty() and inspected_kind == "building":
		inspected_id = String(b.get("id", ""))
		_rebuild_context_pill()
	_refresh_status_text()


func _spawn_new_building_at_center() -> void:
	if scene_loader.is_indoor_scene:
		return
	var before_b: Array = scene_loader.outdoor_buildings.duplicate(true)
	var before_s: String = scene_loader.selected_bldg_id
	var ray: Array[Vector3] = _screen_to_ray(get_viewport_rect().size * 0.5)
	var pos: Vector3 = Vector3.ZERO
	if absf(ray[1].y) > 0.001:
		var t: float = -ray[0].y / ray[1].y
		pos = ray[0] + ray[1] * t
	var gy: float = terrain_grid.get_surface_height_at(pos.x, pos.z) if (terrain_grid != null and terrain_grid.is_active) else 0.0
	var created: Dictionary = scene_loader.create_new_outdoor_building(Vector3(pos.x, gy, pos.z))
	_push_history({
		"op": "arch_spec",
		"is_indoor": false,
		"before_bldgs": before_b,
		"before_sel": before_s,
		"after_bldgs": scene_loader.outdoor_buildings.duplicate(true),
		"after_sel": scene_loader.selected_bldg_id
	})
	select_inspected_target("building", String(created.get("id", "")))
	_refresh_status_text()


func patch_outdoor_building_spec_with_history(target_id: String, spec_patch: Dictionary, record_undo: bool = true) -> Dictionary:
	if scene_loader == null or scene_loader.is_indoor_scene:
		return {"ok": false, "msg": "Outdoor scene required"}
	var use_id: String = target_id if not target_id.is_empty() else scene_loader.selected_bldg_id
	var found_b: Dictionary = {}
	for b_item in scene_loader.outdoor_buildings:
		if String(b_item.get("id", "")) == use_id:
			found_b = b_item.duplicate(true)
			break
	if found_b.is_empty():
		return {"ok": false, "msg": "Outdoor building not found: " + use_id}
	var before_b: Array = scene_loader.outdoor_buildings.duplicate(true)
	var before_sel: String = scene_loader.selected_bldg_id
	for k in spec_patch.keys():
		if String(k) != "id":
			found_b[String(k)] = spec_patch[k]
	scene_loader.update_selected_outdoor_building(found_b)
	if record_undo:
		_push_history({
			"op": "arch_spec",
			"is_indoor": false,
			"before_bldgs": before_b,
			"before_sel": before_sel,
			"after_bldgs": scene_loader.outdoor_buildings.duplicate(true),
			"after_sel": scene_loader.selected_bldg_id
		})
	_rebuild_context_pill()
	_refresh_status_text()
	return {"ok": true, "building": found_b, "undo_depth": undo_stack.size()}


func _cycle_building_wing() -> void:
	if scene_loader.is_indoor_scene:
		return
	var b: Dictionary = scene_loader.get_selected_outdoor_building()
	if b.is_empty():
		return
	var nxt_w: String = OutdoorBuildingBuilder.next_wing_mode(String(b.get("wing_mode", "none")))
	patch_outdoor_building_spec_with_history(String(b.get("id", "")), {"wing_mode": nxt_w}, true)


func _toggle_building_stair() -> void:
	if scene_loader.is_indoor_scene:
		return
	var b: Dictionary = scene_loader.get_selected_outdoor_building()
	if b.is_empty():
		return
	var nxt_s: bool = not bool(b.get("has_exterior_stair", false))
	patch_outdoor_building_spec_with_history(String(b.get("id", "")), {"has_exterior_stair": nxt_s}, true)


func _toggle_building_porch() -> void:
	if scene_loader.is_indoor_scene:
		return
	var b: Dictionary = scene_loader.get_selected_outdoor_building()
	if b.is_empty():
		return
	var nxt_p: bool = not bool(b.get("recessed_porch", false))
	patch_outdoor_building_spec_with_history(String(b.get("id", "")), {"recessed_porch": nxt_p}, true)


func _toggle_building_floors() -> void:
	if scene_loader.is_indoor_scene:
		return
	var b: Dictionary = scene_loader.get_selected_outdoor_building().duplicate(true)
	if b.is_empty():
		return
	var before_b: Array = scene_loader.outdoor_buildings.duplicate(true)
	var cur_f: int = int(b.get("floors", 1))
	b["floors"] = 2 if cur_f == 1 else 1
	scene_loader.update_selected_outdoor_building(b)
	_push_history({
		"op": "arch_spec",
		"is_indoor": false,
		"before_bldgs": before_b,
		"before_sel": scene_loader.selected_bldg_id,
		"after_bldgs": scene_loader.outdoor_buildings.duplicate(true),
		"after_sel": scene_loader.selected_bldg_id
	})
	_refresh_status_text()


func _cycle_building_roof() -> void:
	if scene_loader.is_indoor_scene:
		return
	var b: Dictionary = scene_loader.get_selected_outdoor_building().duplicate(true)
	if b.is_empty():
		return
	var before_b: Array = scene_loader.outdoor_buildings.duplicate(true)
	var next_r: String = OutdoorBuildingBuilder.next_roof_type(String(b.get("roof_type", "gable")))
	b["roof_type"] = next_r
	scene_loader.update_selected_outdoor_building(b)
	_push_history({
		"op": "arch_spec",
		"is_indoor": false,
		"before_bldgs": before_b,
		"before_sel": scene_loader.selected_bldg_id,
		"after_bldgs": scene_loader.outdoor_buildings.duplicate(true),
		"after_sel": scene_loader.selected_bldg_id
	})
	_refresh_status_text()


func _cycle_arch_theme() -> void:
	if scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
		var before_r: Dictionary = scene_loader.room_spec.duplicate(true)
		var rs: Dictionary = scene_loader.room_spec.duplicate(true)
		var next_th: String = RoomShellBuilder.next_theme_id(String(rs.get("theme", "oak_warm")))
		rs["theme"] = next_th
		rs.erase("finishes")
		rs.erase("upper_wall_ramp")
		rs.erase("dado_ramp")
		rs.erase("floor_ramp_a")
		rs.erase("floor_ramp_b")
		scene_loader.update_room_spec(rs)
		_push_history({
			"op": "arch_spec",
			"is_indoor": true,
			"before_room": before_r,
			"after_room": scene_loader.room_spec.duplicate(true)
		})
		_refresh_status_text()
		_refresh_finishes_drawer()
	elif not scene_loader.is_indoor_scene:
		var b: Dictionary = scene_loader.get_selected_outdoor_building().duplicate(true)
		if b.is_empty():
			return
		var before_b: Array = scene_loader.outdoor_buildings.duplicate(true)
		var next_bth: String = OutdoorBuildingBuilder.next_theme_id(String(b.get("theme", "timber_cream")))
		b["theme"] = next_bth
		scene_loader.update_selected_outdoor_building(b)
		_push_history({
			"op": "arch_spec",
			"is_indoor": false,
			"before_bldgs": before_b,
			"before_sel": scene_loader.selected_bldg_id,
			"after_bldgs": scene_loader.outdoor_buildings.duplicate(true),
			"after_sel": scene_loader.selected_bldg_id
		})
		_refresh_status_text()


func _resize_active_arch(dw: float, dd: float) -> void:
	if scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
		indoor_decor_ctrl.resize_indoor_room(self, scene_loader, catalog, dw, dd, true)
	elif not scene_loader.is_indoor_scene:
		var b: Dictionary = scene_loader.get_selected_outdoor_building().duplicate(true)
		if b.is_empty():
			return
		var before_b: Array = scene_loader.outdoor_buildings.duplicate(true)
		b["width_m"] = clampf(float(b.get("width_m", 4.0)) + dw, 2.5, 14.0)
		b["depth_m"] = clampf(float(b.get("depth_m", 3.0)) + dd, 2.5, 10.0)
		scene_loader.update_selected_outdoor_building(b)
		_push_history({
			"op": "arch_spec",
			"is_indoor": false,
			"before_bldgs": before_b,
			"before_sel": scene_loader.selected_bldg_id,
			"after_bldgs": scene_loader.outdoor_buildings.duplicate(true),
			"after_sel": scene_loader.selected_bldg_id
		})
		_refresh_status_text()


func _save_json_now() -> void:
	if _is_visiting_guest_scene():
		return
	var result: Dictionary = save_world.call()
	if bool(result.get("ok", false)):
		if btn_save_world is UI.PocketKeyButton:
			(btn_save_world as UI.PocketKeyButton).flash_checkmark(1.3)
	else:
		_show_blocker_hint("保存失败")


func _place_brush_scatter_instance() -> void:
	if not _can_place_from_drawer() or not ghost_can_commit:
		return
	last_brush_pos = ghost_world_pos
	var rand_yaw: float = float(brush_rng.randi_range(0, 7)) * 45.0
	var rand_mirror: bool = brush_rng.randf() > 0.5
	var entry: Dictionary = {
		"id": active_block_id,
		"pos": [ghost_world_pos.x, ghost_world_pos.y, ghost_world_pos.z],
		"rot_y": rand_yaw,
		"mirror_x": rand_mirror,
		"variant": active_variant
	}
	if not active_custom_remap.is_empty():
		entry["custom_remap"] = active_custom_remap.duplicate(true)
	var inst: Node3D = scene_loader.spawn_block_from_entry(entry, true)
	if inst != null and inst.has_meta("record_ref"):
		var rd: Dictionary = (inst.get_meta("record_ref") as Dictionary)["data"]
		_push_history({
			"op": "place",
			"inst_uid": String(rd.get("inst_uid", "")),
			"bundle": {"entry": rd.duplicate(true), "detached_links": []}
		})


func _toggle_context_chemistry_action() -> void:
	if scene_loader == null or scene_loader.chemistry == null:
		return
	scene_loader.chemistry.enabled = not scene_loader.chemistry.enabled
	scene_loader.chemistry.rebuild_for_scene(scene_loader, catalog, true)
	_refresh_status_text()


func execute_ugc_mutation_with_history(
	inst_uid: String,
	new_seed: int = -1,
	param_patch: Dictionary = {},
	replace_params: bool = false,
	record_undo: bool = true
) -> Dictionary:
	if scene_loader == null:
		return {"ok": false, "msg": "scene_loader missing"}
	var rec: Dictionary = scene_loader.find_record_by_uid(inst_uid)
	if rec.is_empty():
		return {"ok": false, "msg": "Asset uid not found: " + inst_uid}
	var d: Dictionary = rec.get("data", {})
	var bid: String = String(d.get("id", ""))
	if not catalog.is_ugc_procedural(bid):
		return {"ok": false, "msg": "Asset is not procedural UGC: " + bid}

	var b_meta: Dictionary = catalog.get_block(bid)
	var before_seed: int = int(d.get("ugc_seed", int(b_meta.get("default_seed", 101))))
	var before_params: Dictionary = (d.get("ugc_params", {}) as Dictionary).duplicate(true) if d.get("ugc_params", null) is Dictionary else {}

	var target_params: Dictionary = {} if replace_params else before_params.duplicate(true)
	for k in param_patch.keys():
		target_params[String(k)] = param_patch[k]

	if not target_params.is_empty():
		var resolved_all: Dictionary = (load("res://scripts/ugc_declarative_v2.gd")).resolve_effective_params(b_meta, target_params)
		for tk in target_params.keys():
			if resolved_all.has(tk):
				target_params[tk] = resolved_all[tk]

	var eff_seed: int = new_seed if new_seed > 0 else before_seed
	var res: Dictionary = scene_loader.apply_ugc_state_to_uid(inst_uid, eff_seed, target_params, true)
	if not bool(res.get("ok", false)):
		return res

	if record_undo and (eff_seed != before_seed or target_params != before_params):
		_push_history({
			"op": "mutate_ugc",
			"inst_uid": inst_uid,
			"before_seed": before_seed,
			"before_params": before_params,
			"after_seed": eff_seed,
			"after_params": target_params.duplicate(true)
		})
	_rebuild_context_pill()
	_refresh_status_text()
	res["preserved_links"] = _count_links_for_uid(inst_uid)
	res["undo_depth"] = undo_stack.size()
	return res


func _cycle_ugc_substyle_action() -> void:
	var target_uid: String = ""
	if inspected_kind == "asset" and not inspected_id.is_empty():
		var r_insp: Dictionary = scene_loader.find_record_by_uid(inspected_id)
		if not r_insp.is_empty() and catalog.is_ugc_procedural(String((r_insp["data"] as Dictionary).get("id", ""))):
			target_uid = inspected_id
	if target_uid.is_empty():
		var mp: Vector2 = get_viewport().get_mouse_position()
		if not _is_over_ui(mp):
			var hit_b: Node3D = _raycast_placed_block(mp)
			if hit_b != null and hit_b.has_meta("record_ref"):
				var hd: Dictionary = (hit_b.get_meta("record_ref") as Dictionary)["data"]
				if catalog.is_ugc_procedural(String(hd.get("id", ""))):
					target_uid = String(hd.get("inst_uid", ""))

	if not target_uid.is_empty():
		var rec_t: Dictionary = scene_loader.find_record_by_uid(target_uid)
		var d_t: Dictionary = rec_t["data"]
		var bm_t: Dictionary = catalog.get_block(String(d_t.get("id", "")))
		var specs_t: Array[Dictionary] = UgcProceduralAssetBuilder.extract_editable_param_specs(bm_t)
		for sp in specs_t:
			var pn: String = String(sp.get("name", ""))
			if pn != "width_m":
				var cur_p_t: Dictionary = (d_t.get("ugc_params", {}) as Dictionary) if d_t.get("ugc_params", null) is Dictionary else {}
				var nxt_vt: Variant = UgcProceduralAssetBuilder.cycle_param_value(sp, cur_p_t.get(pn, sp.get("default")), 1)
				var patch_t: Dictionary = {pn: nxt_vt}
				if pn == "tiers" and String(bm_t.get("archetype", "")) == "ugc_bookshelf":
					patch_t["height_m"] = snappedf(1.45 + float(int(nxt_vt)) * 0.62, 0.05)
				execute_ugc_mutation_with_history(target_uid, -1, patch_t, false, true)
				return

	if not catalog.is_ugc_procedural(active_block_id):
		return
	var b_meta: Dictionary = catalog.get_block(active_block_id)
	var specs_g: Array[Dictionary] = UgcProceduralAssetBuilder.extract_editable_param_specs(b_meta)
	for sp_g in specs_g:
		var pn_g: String = String(sp_g.get("name", ""))
		if pn_g != "width_m":
			var nxt_vg: Variant = UgcProceduralAssetBuilder.cycle_param_value(sp_g, active_ugc_params.get(pn_g, sp_g.get("default")), 1)
			active_ugc_params[pn_g] = nxt_vg
			if pn_g == "tiers" and String(b_meta.get("archetype", "")) == "ugc_bookshelf":
				active_ugc_params["height_m"] = snappedf(1.45 + float(int(nxt_vg)) * 0.62, 0.05)
			_refresh_ghost_mesh()
			_refresh_status_text()
			return

	active_ugc_seed = (active_ugc_seed + 71) % 9973 + 101
	_refresh_ghost_mesh()
	_refresh_status_text()


func _randomize_ugc_seed_action() -> void:
	var mp: Vector2 = get_viewport().get_mouse_position()
	if not _is_over_ui(mp):
		var hit_b: Node3D = _raycast_placed_block(mp)
		if hit_b != null and hit_b.has_meta("record_ref"):
			var rec: Dictionary = hit_b.get_meta("record_ref")
			var d: Dictionary = rec["data"]
			var bid: String = String(d.get("id", ""))
			var uid_s: String = String(d.get("inst_uid", ""))
			if catalog.is_ugc_procedural(bid) and not uid_s.is_empty():
				var next_s: int = (int(d.get("ugc_seed", 101)) + 59) % 9973 + 101
				execute_ugc_mutation_with_history(uid_s, next_s, {}, false, true)
				return
	if catalog.is_ugc_procedural(active_block_id):
		active_ugc_seed = (active_ugc_seed + 59) % 9973 + 101
		_refresh_ghost_mesh()
		_refresh_status_text()


func _resize_ugc_width_action(dir_sign: int) -> void:
	var mp: Vector2 = get_viewport().get_mouse_position()
	if not _is_over_ui(mp):
		var hit_b: Node3D = _raycast_placed_block(mp)
		if hit_b != null and hit_b.has_meta("record_ref"):
			var rec: Dictionary = hit_b.get_meta("record_ref")
			var d: Dictionary = rec["data"]
			var bid: String = String(d.get("id", ""))
			var uid_w: String = String(d.get("inst_uid", ""))
			if catalog.is_ugc_procedural(bid) and not uid_w.is_empty():
				var bm0: Dictionary = catalog.get_block(bid)
				var bp_p0: Dictionary = bm0.get("params", {}) if bm0.get("params", null) is Dictionary else {}
				if bp_p0.has("width_m"):
					var cur_p0: Dictionary = (d.get("ugc_params", {}) as Dictionary) if d.get("ugc_params", null) is Dictionary else {}
					var cw0: float = float(cur_p0.get("width_m", bp_p0.get("width_m", 2.4)))
					var stp0: float = float(bp_p0.get("step_width_m", 0.45)) * float(dir_sign)
					var min0: float = float(bp_p0.get("min_width_m", 0.6))
					var max0: float = float(bp_p0.get("max_width_m", 5.2))
					var nw0: float = snappedf(clampf(cw0 + stp0, min0, max0), 0.05)
					execute_ugc_mutation_with_history(uid_w, -1, {"width_m": nw0}, false, true)
					return
	if not catalog.is_ugc_procedural(active_block_id):
		return
	var b_meta: Dictionary = catalog.get_block(active_block_id)
	var bp_p: Dictionary = b_meta.get("params", {})
	if not bp_p.has("width_m"):
		return
	var cur_w: float = float(active_ugc_params.get("width_m", bp_p.get("width_m", 2.4)))
	var step_w: float = float(bp_p.get("step_width_m", 0.45))
	var min_w: float = float(bp_p.get("min_width_m", 1.2))
	var max_w: float = float(bp_p.get("max_width_m", 4.8))
	var next_w: float = snappedf(clampf(cur_w + float(dir_sign) * step_w, min_w, max_w), 0.05)
	active_ugc_params["width_m"] = next_w
	_refresh_ghost_mesh()
	_refresh_status_text()


func _save_custom_ugc_blueprint_action() -> void:
	if not catalog.is_ugc_procedural(active_block_id):
		return
	var new_id: String = catalog.save_custom_ugc_variant_as_blueprint(active_block_id, active_ugc_seed, active_ugc_params)
	if not new_id.is_empty():
		if thumb_baker != null:
			await thumb_baker.bake_single_item_async(new_id)
		active_block_id = new_id
		_rebuild_drawer_items()
		_refresh_status_text()


func _export_ugc_json_to_bridge() -> void:
	if is_topology_mode and scene_loader != null and scene_loader.capability_bus != null:
		var snap: Dictionary = scene_loader.capability_bus.export_agent_world_snapshot(scene_loader, true)
		DisplayServer.clipboard_set(JSON.stringify(snap, "  ", false))
		return

	var payload: Dictionary = {}
	if is_prefab_stamp_mode and catalog.prefab_mgr != null and catalog.prefab_mgr.has_prefab(active_prefab_id):
		payload = catalog.prefab_mgr.get_prefab(active_prefab_id).duplicate(true)
	elif catalog.has_block(active_block_id):
		payload = catalog.get_block(active_block_id).duplicate(true)
		payload.erase("aabb")
		payload.erase("used_ramps")
		if not active_custom_remap.is_empty():
			payload["custom_remap"] = active_custom_remap.duplicate(true)
		if catalog.is_ugc_procedural(active_block_id):
			payload["default_seed"] = active_ugc_seed
			var mp: Dictionary = (payload.get("params", {}) as Dictionary).duplicate(true)
			for k in active_ugc_params.keys():
				mp[k] = active_ugc_params[k]
			payload["params"] = mp
	var j_txt: String = JSON.stringify(payload, "  ", false)
	DisplayServer.clipboard_set(j_txt)
	var f: FileAccess = FileAccess.open("user://ugc_agent_bridge.json", FileAccess.WRITE)
	if f != null:
		f.store_string(j_txt + "\n")
		f.close()


func _import_ugc_json_from_bridge() -> void:
	var raw_txt: String = DisplayServer.clipboard_get().strip_edges()
	if not raw_txt.begins_with("{") and FileAccess.file_exists("user://ugc_agent_bridge.json"):
		raw_txt = FileAccess.get_file_as_string("user://ugc_agent_bridge.json")
	if raw_txt.is_empty():
		return

	var parsed_p: Variant = JSON.parse_string(raw_txt)
	if parsed_p is Dictionary:
		var pd: Dictionary = parsed_p
		if String(pd.get("schema", "")) in ValleyHomePackage.SUPPORTED_SCHEMAS and get_parent() != null and get_parent().has_method("visit_home_bundle_dict"):
			get_parent().call("visit_home_bundle_dict", pd, false)
			return
		if scene_loader != null and scene_loader.capability_bus != null and (
			pd.has("define_catalog_capabilities")
			or pd.has("define_instance_capabilities")
			or pd.has("add_links")
			or pd.has("invoke_actions")
		):
			scene_loader.capability_bus.apply_agent_functional_patch(scene_loader, pd)
			if is_topology_mode:
				_rebuild_mode_drawer()
			_rebuild_context_pill()
			_refresh_status_text()
			return

	var res: Dictionary = catalog.ingest_agent_or_clipboard_json(raw_txt)
	if bool(res.get("ok", false)):
		var kind: String = String(res.get("kind", "block"))
		var new_id: String = String(res.get("id", ""))
		if kind == "prefab":
			if thumb_baker != null:
				await thumb_baker.bake_single_item_async(UgcThumbnailBaker.make_prefab_key(new_id))
			_select_category(catalog.categories.size() - 1)
			_select_prefab(new_id)
		else:
			if thumb_baker != null:
				await thumb_baker.bake_single_item_async(new_id)
			_select_category(catalog.categories.size() - 2)
			_select_block(new_id)


func _capture_postcard_snapshot() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://snapshots"))
	var prev_vis: bool = visible
	visible = false
	if ghost_root != null:
		ghost_root.visible = false
	if catalog != null:
		catalog.update_xray_cutaway(false, Vector3.ZERO, Vector3(0.0, -0.47, -0.88), xray_radius_m, 0.0, false, 999.0)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var stamp: int = Time.get_unix_time_from_system()
	var png_p: String = "user://snapshots/mai_valley_postcard_%d.png" % stamp
	var json_p: String = "user://snapshots/mai_valley_postcard_%d.ugc.json" % stamp
	get_viewport().get_texture().get_image().save_png(png_p)
	scene_loader.save_current_scene_json(json_p)
	visible = prev_vis
	_sync_ghost_visibility()
	_sync_xray_shader_state()


# =============================================================================
# r21 · 室内户型局部地板/分段护墙壁纸混刷 + 全墙位动态开窗采光 + Default View 角色防遮挡 X-Ray
# =============================================================================
func paint_indoor_floor_zone(
	min_x: float,
	max_x: float,
	min_z: float,
	max_z: float,
	theme_id: String,
	record_undo: bool = true
) -> Dictionary:
	return indoor_decor_ctrl.paint_indoor_floor_zone(self, scene_loader, min_x, max_x, min_z, max_z, theme_id, record_undo)


func paint_indoor_wall_zone(zone_key: String, theme_id: String, record_undo: bool = true) -> Dictionary:
	return indoor_decor_ctrl.paint_indoor_wall_zone(self, scene_loader, zone_key, theme_id, record_undo)


func clear_indoor_zones(record_undo: bool = true) -> Dictionary:
	return indoor_decor_ctrl.clear_indoor_zones(self, scene_loader, record_undo)


func mount_dynamic_indoor_window(
	wall_face: String,
	offset_along_wall: float,
	height_y: float = 2.85,
	window_block_id: String = "ugc_indoor_daylight_window",
	width_m: float = 2.20,
	variant_name: String = "default",
	record_undo: bool = true
) -> Dictionary:
	return indoor_decor_ctrl.mount_dynamic_indoor_window(self, scene_loader, catalog, wall_face, offset_along_wall, height_y, window_block_id, width_m, variant_name, record_undo)


func _compute_indoor_floor_cell_at_screen(screen_pos: Vector2) -> Dictionary:
	if scene_loader == null or not scene_loader.is_indoor_scene or scene_loader.room_spec.is_empty():
		return {"ok": false}
	var ray: Array[Vector3] = _screen_to_ray(screen_pos)
	if absf(ray[1].y) < 0.001:
		return {"ok": false}
	var t: float = -ray[0].y / ray[1].y
	var gp: Vector3 = ray[0] + ray[1] * t
	var rw: float = float(scene_loader.room_spec.get("width_m", 16.0))
	var rd: float = float(scene_loader.room_spec.get("depth_m", 10.5))
	var hx: float = rw * 0.5
	var hz: float = rd * 0.5
	if not scene_loader.contains_floor_point(gp):
		return {"ok": false}
	var wing := RoomShellBuilder.front_wing(scene_loader.room_spec)
	var cell_sz: float = 2.0
	var ix: int = int(floorf((gp.x + hx) / cell_sz))
	var iz: int = int(floorf((gp.z + hz) / cell_sz))
	var x0: float = clampf(-hx + float(ix) * cell_sz, -hx, hx)
	var x1: float = clampf(x0 + cell_sz, -hx, hx)
	var z0: float = clampf(-hz + float(iz) * cell_sz, -hz, hz)
	var z1: float = clampf(z0 + cell_sz, -hz, hz)
	if gp.z > hz:
		z0 = hz + floorf((gp.z - hz) / cell_sz) * cell_sz
		z1 = minf(z0 + cell_sz, wing.end.y)
		x0 = maxf(x0, wing.position.x)
		x1 = minf(x1, wing.end.x)
		iz = ceili(rd / cell_sz) + int(floorf((gp.z - hz) / cell_sz))
	return {
		"ok": true,
		"cell": Vector2i(ix, iz),
		"min_x": x0,
		"max_x": x1,
		"min_z": z0,
		"max_z": z1,
		"rect_vec4": Vector4((x0 + x1) * 0.5, (z0 + z1) * 0.5, (x1 - x0) * 0.5, (z1 - z0) * 0.5)
	}


func _raycast_indoor_shell_wall(screen_pos: Vector2) -> Dictionary:
	if scene_loader == null or not scene_loader.is_indoor_scene or sub_viewport == null:
		return {"ok": false}
	var ray: Array[Vector3] = _screen_to_ray(screen_pos)
	var space: PhysicsDirectSpaceState3D = sub_viewport.find_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray[0], ray[0] + ray[1] * 120.0, 2)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return {"ok": false}
	var col: Object = hit["collider"]
	var hp: Vector3 = hit["position"]
	var hn: Vector3 = hit["normal"]
	var w_face: String = "back"
	if col is Node and (col as Node).has_meta("wall_face"):
		w_face = String((col as Node).get_meta("wall_face"))
	elif absf(hn.x) > 0.6:
		w_face = "left" if hn.x > 0.0 else "right"
	var z_key: String = RoomShellBuilder.resolve_wall_zone_key_at_world(scene_loader.room_spec, hp)
	return {"ok": true, "pos": hp, "normal": hn, "wall_face": w_face, "zone_key": z_key}


func _update_indoor_decor_hover_and_drag(screen_pos: Vector2) -> void:
	if indoor_brush_target == "finishes":
		return
	if indoor_brush_target == "floor":
		var fc: Dictionary = _compute_indoor_floor_cell_at_screen(screen_pos)
		if bool(fc.get("ok", false)):
			_hovered_indoor_floor_rect = fc["rect_vec4"]
			catalog.set_indoor_floor_brush_hover(true, _hovered_indoor_floor_rect)
			var c_ij: Vector2i = fc["cell"]
			if is_terra_dragging and c_ij != _last_indoor_drag_cell:
				_last_indoor_drag_cell = c_ij
				var use_th: String = indoor_brush_theme if terra_drag_button == MOUSE_BUTTON_LEFT else ""
				paint_indoor_floor_zone(float(fc["min_x"]), float(fc["max_x"]), float(fc["min_z"]), float(fc["max_z"]), use_th, false)
		else:
			catalog.set_indoor_floor_brush_hover(false)
	else:
		catalog.set_indoor_floor_brush_hover(false)
		var wh: Dictionary = _raycast_indoor_shell_wall(screen_pos)
		_hovered_indoor_wall_zone = String(wh.get("zone_key", "")) if bool(wh.get("ok", false)) else ""


func _handle_indoor_decor_click(screen_pos: Vector2, button_idx: int) -> void:
	if indoor_brush_target == "finishes":
		return
	if indoor_brush_target == "floor":
		var fc: Dictionary = _compute_indoor_floor_cell_at_screen(screen_pos)
		if not bool(fc.get("ok", false)):
			return
		_indoor_room_stroke_before = scene_loader.room_spec.duplicate(true)
		is_terra_dragging = true
		terra_drag_button = button_idx
		_last_indoor_drag_cell = fc["cell"]
		var use_th: String = indoor_brush_theme if button_idx == MOUSE_BUTTON_LEFT else ""
		paint_indoor_floor_zone(float(fc["min_x"]), float(fc["max_x"]), float(fc["min_z"]), float(fc["max_z"]), use_th, false)
	elif indoor_brush_target == "wall":
		var wh: Dictionary = _raycast_indoor_shell_wall(screen_pos)
		if not bool(wh.get("ok", false)):
			return
		var z_key: String = String(wh["zone_key"])
		var use_th2: String = indoor_brush_theme if button_idx == MOUSE_BUTTON_LEFT else ""
		paint_indoor_wall_zone(z_key, use_th2, true)
	else:
		if button_idx == MOUSE_BUTTON_RIGHT:
			var hit_w: Node3D = _raycast_placed_block(screen_pos, false)
			if hit_w != null and hit_w.has_meta("record_ref"):
				var r_w: Dictionary = hit_w.get_meta("record_ref")
				var bid_w: String = String((r_w["data"] as Dictionary).get("id", ""))
				var uid_w: String = String((r_w["data"] as Dictionary).get("inst_uid", ""))
				if RoomShellBuilder.is_indoor_window_block(bid_w):
					delete_asset_by_uid_with_history(uid_w)
					return
			return
		var wh2: Dictionary = _raycast_indoor_shell_wall(screen_pos)
		if not bool(wh2.get("ok", false)):
			return
		var hp2: Vector3 = wh2["pos"]
		var face2: String = String(wh2["wall_face"])
		var off_val: float = hp2.z if (face2 in ["left", "right"]) else hp2.x
		mount_dynamic_indoor_window(face2, off_val, hp2.y, indoor_window_style_id, 2.20, "default", true)


var _last_extra_xray_cnt: int = 0
var _last_extra_xray_p1: Vector3 = Vector3.ZERO
var _last_extra_xray_p2: Vector3 = Vector3.ZERO
var _last_extra_xray_p3: Vector3 = Vector3.ZERO
var _last_indoor_xray_probe_sig: int = 0

func _sync_extra_xray_focus_points(extra_pts: Array[Vector3]) -> void:
	if catalog == null:
		return
	var extra_cnt: int = mini(3, extra_pts.size())
	var p1: Vector3 = extra_pts[0] if extra_cnt >= 1 else Vector3.ZERO
	var p2: Vector3 = extra_pts[1] if extra_cnt >= 2 else Vector3.ZERO
	var p3: Vector3 = extra_pts[2] if extra_cnt >= 3 else Vector3.ZERO
	if extra_cnt == _last_extra_xray_cnt:
		if extra_cnt == 0:
			return
		if p1.distance_squared_to(_last_extra_xray_p1) < 0.0001 and p2.distance_squared_to(_last_extra_xray_p2) < 0.0001 and p3.distance_squared_to(_last_extra_xray_p3) < 0.0001:
			return
	_last_extra_xray_cnt = extra_cnt
	_last_extra_xray_p1 = p1
	_last_extra_xray_p2 = p2
	_last_extra_xray_p3 = p3
	if catalog.outline_post_mat != null:
		catalog.outline_post_mat.set_shader_parameter("xray_extra_count", extra_cnt)
		catalog.outline_post_mat.set_shader_parameter("xray_focus_world_1", p1)
		catalog.outline_post_mat.set_shader_parameter("xray_focus_world_2", p2)
		catalog.outline_post_mat.set_shader_parameter("xray_focus_world_3", p3)
	for info in catalog._mat_entries:
		var allow_xr: bool = bool(info["allow_xray"])
		var mat: ShaderMaterial = info["mat"]
		if mat != null:
			mat.set_shader_parameter("xray_extra_count", extra_cnt if allow_xr else 0)
			if extra_cnt > 0:
				mat.set_shader_parameter("xray_focus_world_1", p1)
				mat.set_shader_parameter("xray_focus_world_2", p2)
				mat.set_shader_parameter("xray_focus_world_3", p3)


func update_default_view_occluded_resident_xray() -> void:
	if is_open or catalog == null or pixel_cam == null or scene_loader == null or sub_viewport == null:
		_last_indoor_xray_probe_sig = 0
		return
	if xray_mode == "off" or not scene_loader.is_indoor_scene or scene_loader.resident_actors.is_empty():
		_last_indoor_xray_probe_sig = 0
		if catalog._xray_active or catalog._xray_front_cutaway:
			catalog.update_xray_cutaway(false, Vector3.ZERO, Vector3(0.0, -0.47, -0.88), xray_radius_m, 0.0, false, 999.0)
		_sync_extra_xray_focus_points([] as Array[Vector3])
		return
	var probe_h: int = hash(pixel_cam.global_position.snapped(Vector3(0.03, 0.03, 0.03))) ^ hash(pixel_cam.global_rotation.snapped(Vector3(0.01, 0.01, 0.01))) ^ (scene_loader.spawned_records.size() * 7919)
	for act_h in scene_loader.resident_actors:
		if is_instance_valid(act_h):
			probe_h = (probe_h * 16777619) ^ hash(act_h.global_position.snapped(Vector3(0.03, 0.03, 0.03)))
	if probe_h == _last_indoor_xray_probe_sig:
		return
	_last_indoor_xray_probe_sig = probe_h

	var w3d: World3D = sub_viewport.find_world_3d()
	if w3d == null:
		return
	var space: PhysicsDirectSpaceState3D = w3d.direct_space_state
	var cam_fwd: Vector3 = -pixel_cam.global_transform.basis.z.normalized()
	var pts: Array[Vector3] = []
	var floor_y: float = 0.0

	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var chest_p: Vector3 = act.global_position + Vector3(0.0, 1.05, 0.0)
		var ray_from: Vector3 = chest_p - cam_fwd * 28.0
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_from, chest_p - cam_fwd * 0.25, 1)
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			var col: Object = hit["collider"]
			if col is Node and (col as Node).has_meta("block_id"):
				var bid: String = String((col as Node).get_meta("block_id"))
				if bid.begins_with("ugc_partition_") or bid == "in_folding_screen_3panel" or catalog.is_tall_xray_occluder_block(bid):
					if pts.is_empty():
						floor_y = maxf(0.0, act.global_position.y)
					else:
						floor_y = minf(floor_y, maxf(0.0, act.global_position.y))
					pts.append(chest_p)
					if pts.size() >= 4:
						break

	if not pts.is_empty():
		catalog.update_xray_cutaway(true, pts[0], cam_fwd, 1.82, floor_y, false, 999.0)
		var extra_pts: Array[Vector3] = []
		for pi in range(1, pts.size()):
			extra_pts.append(pts[pi])
		_sync_extra_xray_focus_points(extra_pts)
	else:
		_sync_extra_xray_focus_points([] as Array[Vector3])
		if catalog._xray_active or catalog._xray_front_cutaway:
			catalog.update_xray_cutaway(false, Vector3.ZERO, cam_fwd, xray_radius_m, 0.0, false, 999.0)


# =============================================================================
# 正式浅色自有物品装修公共操作入口（供 UI 与自动化测试调用）
# =============================================================================
func get_formal_decor_controller() -> Variant:
	return owned_decor


func formal_select_shelf_item(item_id: String) -> bool:
	if owned_decor == null:
		return false
	return owned_decor.select_shelf_item(item_id)


func formal_select_placed_item(item_id: String) -> Dictionary:
	if owned_decor == null:
		return {"ok": false, "reason": "formal_decor_uninitialized"}
	return owned_decor.select_placed_item(item_id)


func formal_place_selected_at(world_pos: Vector3, rot_y: float = -9999.0, mirror_x: bool = false) -> Dictionary:
	if owned_decor == null:
		return {"ok": false, "reason": "formal_decor_uninitialized"}
	return owned_decor.place_selected_at(world_pos, rot_y, mirror_x)


func formal_rotate_selected(step_deg: float = 45.0) -> Dictionary:
	if owned_decor == null:
		return {"ok": false, "reason": "formal_decor_uninitialized"}
	return owned_decor.rotate_selected(step_deg)


func formal_move_selected(world_pos: Vector3, rot_y: float = -9999.0) -> Dictionary:
	if owned_decor == null:
		return {"ok": false, "reason": "formal_decor_uninitialized"}
	return owned_decor.move_or_rotate_selected(world_pos, rot_y)


func formal_store_selected() -> Dictionary:
	if owned_decor == null:
		return {"ok": false, "reason": "formal_decor_uninitialized"}
	return owned_decor.store_selected_placed()


func formal_set_light_preview(preset_name: String) -> void:
	if owned_decor != null:
		owned_decor.toggle_light_preview(preset_name)
