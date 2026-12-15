extends RefCounted
class_name WorkbenchIndoorDecorController
## Mai Valley v3 (r23 · B2 + B5) · 室内局部地板/分段护墙混刷与 16 窗动态开窗独立控制器
## 从 SummerhouseWorkbench 抽离室内装修核心逻辑，保证鼠标操作与 JSON-RPC 复用同一套命令与预算校验。

const MAX_INDOOR_WINDOWS: int = 16
const MIN_WINDOW_SEPARATION_M: float = 1.20


static func _infer_indoor_wall_face(
	pos_v: Vector3,
	rot_y_deg: float,
	attached_face: String,
	hx: float,
	hz: float,
	front_z_val: float
) -> String:
	var f: String = attached_face.to_lower().strip_edges()
	if f in ["left", "right", "back", "front"]:
		return f
	var ny: float = fposmod(rot_y_deg, 360.0)
	if absf(pos_v.x - (-hx)) <= 0.72 and absf(fposmod(ny - 90.0 + 180.0, 360.0) - 180.0) <= 35.0:
		return "left"
	if absf(pos_v.x - hx) <= 0.72 and absf(fposmod(ny - 270.0 + 180.0, 360.0) - 180.0) <= 35.0:
		return "right"
	if absf(pos_v.z - (-hz)) <= 0.72 and absf(fposmod(ny - 0.0 + 180.0, 360.0) - 180.0) <= 35.0:
		return "back"
	if absf(pos_v.z - front_z_val) <= 0.72 and absf(fposmod(ny - 180.0 + 180.0, 360.0) - 180.0) <= 35.0:
		return "front"
	return ""


func apply_room_finishes(wb: Control, scene_loader: ValleySceneLoader, edits: Dictionary) -> Dictionary:
	if scene_loader == null or not scene_loader.is_indoor_scene or scene_loader.room_spec.is_empty():
		return {"ok": false, "reason": "indoor_room_required"}
	var before := scene_loader.room_spec.duplicate(true)
	var result := RoomShellBuilder.Finishes.patch(before, edits)
	if not result.ok:
		return result
	if result.spec != before:
		scene_loader.update_room_spec(result.spec)
		wb._push_history({"op": "arch_spec", "is_indoor": true, "before_room": before,
			"after_room": scene_loader.room_spec.duplicate(true)})
		wb._refresh_finishes_drawer()
		wb._refresh_status_text()
	return {"ok": true, "finishes": result.finishes}


func resize_indoor_room(
	wb: Control,
	scene_loader: ValleySceneLoader,
	catalog: ValleyCatalog,
	dw: float,
	dd: float,
	record_undo: bool = true
) -> Dictionary:
	if scene_loader == null or not scene_loader.is_indoor_scene or scene_loader.room_spec.is_empty():
		return {"ok": false, "reason": "indoor_room_required"}
	var before_r: Dictionary = scene_loader.room_spec.duplicate(true)
	var old_w: float = float(before_r.get("width_m", 16.0))
	var old_d: float = float(before_r.get("depth_m", 10.5))
	var new_w: float = clampf(old_w + dw, 6.0, 28.0)
	var new_d: float = clampf(old_d + dd, 5.0, 20.0)
	if is_equal_approx(new_w, old_w) and is_equal_approx(new_d, old_d):
		return {"ok": true, "changed": false, "width_m": new_w, "depth_m": new_d}

	var rs: Dictionary = before_r.duplicate(true)
	rs["width_m"] = new_w
	rs["depth_m"] = new_d
	var wing := RoomShellBuilder.front_wing(before_r)
	if wing.has_area() and dw != 0.0:
		var ratio: float = new_w / maxf(0.1, old_w)
		var span: float = maxf(4.0, wing.size.x * ratio)
		var hx_w: float = new_w * 0.5
		var left: float = clampf(wing.get_center().x * ratio - span * 0.5, -hx_w, hx_w - span)
		rs.front_wing.min_x = left
		rs.front_wing.max_x = left + span
		rs.door_x = clampf(float(rs.get("door_x", 0.0)) * ratio, left + 1.65, left + span - 1.65)

	var old_hx: float = old_w * 0.5
	var old_hz: float = old_d * 0.5
	var old_fz: float = RoomShellBuilder.front_z(before_r)
	var new_hx: float = new_w * 0.5
	var new_hz: float = new_d * 0.5
	var new_fz: float = RoomShellBuilder.front_z(rs)
	var dw_half: float = (new_w - old_w) * 0.5
	var dd_half: float = (new_d - old_d) * 0.5

	var before_wall_pos: Dictionary = {}
	var after_wall_pos: Dictionary = {}
	for rec in scene_loader.spawned_records:
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var d: Dictionary = rec.get("data", {})
		var uid: String = String(d.get("inst_uid", ""))
		var bid: String = String(d.get("id", ""))
		if uid.is_empty():
			continue
		var b_meta: Dictionary = catalog.get_block(bid) if (catalog != null and catalog.has_block(bid)) else {}
		var is_wall_item: bool = (
			(catalog != null and catalog.is_wall_mounted(bid))
			or String(b_meta.get("mount", "")) == "wall"
			or bool(b_meta.get("is_indoor_window", false))
			or RoomShellBuilder.is_indoor_window_block(bid)
			or rec.has("curtains")
		)
		if not is_wall_item:
			continue
		var face_id: String = _infer_indoor_wall_face(
			inst.position,
			float(d.get("rot_y", 0.0)),
			String(d.get("attached_face", "")),
			old_hx,
			old_hz,
			old_fz
		)
		if face_id.is_empty():
			continue
		var new_p: Vector3 = inst.position
		if face_id == "left":
			new_p.x -= dw_half
			new_p.z = clampf(new_p.z, -new_hz + 0.45, new_hz - 0.45)
		elif face_id == "right":
			new_p.x += dw_half
			new_p.z = clampf(new_p.z, -new_hz + 0.45, new_hz - 0.45)
		elif face_id == "back":
			new_p.z -= dd_half
			new_p.x = clampf(new_p.x, -new_hx + 0.45, new_hx - 0.45)
		elif face_id == "front":
			new_p.z += (new_fz - old_fz)
			new_p.x = clampf(new_p.x, -new_hx + 0.45, new_hx - 0.45)
		if new_p.distance_to(inst.position) > 0.0005:
			before_wall_pos[uid] = [
				snappedf(inst.position.x, 0.001),
				snappedf(inst.position.y, 0.001),
				snappedf(inst.position.z, 0.001)
			]
			scene_loader.checkout_record_from_batch(rec)
			inst.position = new_p
			d["pos"] = [snappedf(new_p.x, 0.001), snappedf(new_p.y, 0.001), snappedf(new_p.z, 0.001)]
			var body_n := inst.get_node_or_null("CatalogBody") as StaticBody3D
			if body_n != null:
				body_n.force_update_transform()
			scene_loader._sync_surface_children(rec, true)
			scene_loader._sync_record_lights_world_pos(rec)
			after_wall_pos[uid] = (d["pos"] as Array).duplicate()

	scene_loader.update_room_spec(rs)
	if not after_wall_pos.is_empty():
		scene_loader.rebuild_indoor_window_lighting_rig(scene_loader.last_sun_dir_to_light)
		scene_loader.rebuild_multimesh_batches()

	if record_undo and wb != null:
		var cmd: Dictionary = {
			"op": "arch_spec",
			"is_indoor": true,
			"before_room": before_r,
			"after_room": scene_loader.room_spec.duplicate(true)
		}
		if not after_wall_pos.is_empty():
			cmd["before_wall_pos"] = before_wall_pos
			cmd["after_wall_pos"] = after_wall_pos
		wb._push_history(cmd)
	if wb != null:
		wb._refresh_status_text()
	return {"ok": true, "changed": true, "width_m": new_w, "depth_m": new_d, "shifted_wall_items": after_wall_pos.size()}


func paint_indoor_floor_zone(
	wb: Control,
	scene_loader: ValleySceneLoader,
	min_x: float,
	max_x: float,
	min_z: float,
	max_z: float,
	theme_id: String,
	record_undo: bool = true
) -> Dictionary:
	if scene_loader == null or not scene_loader.is_indoor_scene or scene_loader.room_spec.is_empty():
		return {"ok": false, "msg": "Not in indoor scene"}
	var before_rm: Dictionary = scene_loader.room_spec.duplicate(true)
	var after_rm: Dictionary = RoomShellBuilder.coalesce_and_apply_floor_zone(before_rm, min_x, max_x, min_z, max_z, theme_id)
	scene_loader.update_room_spec(after_rm)
	if record_undo and JSON.stringify(before_rm) != JSON.stringify(after_rm):
		wb._push_history({"op": "arch_spec", "is_indoor": true, "before_room": before_rm, "after_room": after_rm.duplicate(true)})
	wb._rebuild_context_pill()
	wb._refresh_status_text()
	var z_list: Array[Dictionary] = RoomShellBuilder.normalize_floor_zones(scene_loader.room_spec)
	return {"ok": true, "zone_count": z_list.size(), "floor_zones": z_list}


func paint_indoor_wall_zone(
	wb: Control,
	scene_loader: ValleySceneLoader,
	zone_key: String,
	theme_id: String,
	record_undo: bool = true
) -> Dictionary:
	if scene_loader == null or not scene_loader.is_indoor_scene or scene_loader.room_spec.is_empty():
		return {"ok": false, "msg": "Not in indoor scene"}
	if not (zone_key in RoomShellBuilder.WALL_ZONE_KEYS):
		return {"ok": false, "msg": "Invalid wall zone_key: " + zone_key}
	var before_rm: Dictionary = scene_loader.room_spec.duplicate(true)
	var after_rm: Dictionary = RoomShellBuilder.apply_wall_zone_theme(before_rm, zone_key, theme_id)
	scene_loader.update_room_spec(after_rm)
	if record_undo and JSON.stringify(before_rm) != JSON.stringify(after_rm):
		wb._push_history({"op": "arch_spec", "is_indoor": true, "before_room": before_rm, "after_room": after_rm.duplicate(true)})
	wb._rebuild_context_pill()
	wb._refresh_status_text()
	return {"ok": true, "zone_key": zone_key, "wall_zones": scene_loader.room_spec.get("wall_zones", {})}


func clear_indoor_zones(
	wb: Control,
	scene_loader: ValleySceneLoader,
	record_undo: bool = true
) -> Dictionary:
	if scene_loader == null or not scene_loader.is_indoor_scene or scene_loader.room_spec.is_empty():
		return {"ok": false, "msg": "Not in indoor scene"}
	var before_rm: Dictionary = scene_loader.room_spec.duplicate(true)
	var after_rm: Dictionary = before_rm.duplicate(true)
	after_rm.erase("floor_zones")
	after_rm.erase("wall_zones")
	if JSON.stringify(before_rm) == JSON.stringify(after_rm):
		wb._show_toast("暂无分区可清空")
		return {"ok": true, "cleared": false}
	scene_loader.update_room_spec(after_rm)
	if record_undo:
		wb._push_history({"op": "arch_spec", "is_indoor": true, "before_room": before_rm, "after_room": after_rm.duplicate(true)})
	wb._rebuild_context_pill()
	wb._refresh_status_text()
	wb._show_toast("已清空分区")
	return {"ok": true, "cleared": true}


func mount_dynamic_indoor_window(
	wb: Control,
	scene_loader: ValleySceneLoader,
	catalog: ValleyCatalog,
	wall_face: String,
	offset_along_wall: float,
	height_y: float = 2.85,
	window_block_id: String = "ugc_indoor_daylight_window",
	width_m: float = 2.20,
	variant_name: String = "default",
	record_undo: bool = true
) -> Dictionary:
	if scene_loader == null or not scene_loader.is_indoor_scene or scene_loader.room_spec.is_empty():
		return {"ok": false, "msg": "Not in indoor scene"}
	var use_id: String = window_block_id if catalog.has_block(window_block_id) else "ugc_indoor_daylight_window"
	if not catalog.has_block(use_id):
		use_id = "in_window_curtains_large"
	if not catalog.has_block(use_id):
		return {"ok": false, "msg": "Window block not found: " + window_block_id}

	var existing_wins: int = 0
	for rec_e in scene_loader.spawned_records:
		var bid_e: String = String((rec_e.get("data", {}) as Dictionary).get("id", ""))
		if RoomShellBuilder.is_indoor_window_block(bid_e):
			existing_wins += 1
	if existing_wins >= MAX_INDOOR_WINDOWS:
		var budget_msg: String = "采光窗已达上限"
		wb._show_toast(budget_msg)
		return {
			"ok": false,
			"reason": "window_budget_exceeded",
			"msg": budget_msg,
			"active_indoor_windows": catalog._indoor_win_count,
			"window_budget_max": MAX_INDOOR_WINDOWS
		}

	var rs: Dictionary = scene_loader.room_spec
	var rw: float = float(rs.get("width_m", 16.0))
	var rd: float = float(rs.get("depth_m", 10.5))
	var wh: float = float(rs.get("wall_height_m", 5.8))
	var hx: float = rw * 0.5
	var hz: float = rd * 0.5
	var fz: float = RoomShellBuilder.front_z(rs)

	var wpos: Vector3 = Vector3.ZERO
	var wyaw: float = 0.0
	var face_clean: String = wall_face.to_lower().strip_edges()
	var clamped_y: float = clampf(snappedf(height_y, 0.25), 1.85, wh - 1.15)
	if face_clean == "left":
		wyaw = 90.0
		wpos = Vector3(-hx + 0.02, clamped_y, clampf(snappedf(offset_along_wall, 0.25), -hz + 1.35, hz * 0.28))
	elif face_clean == "right":
		wyaw = -90.0
		wpos = Vector3(hx - 0.02, clamped_y, clampf(snappedf(offset_along_wall, 0.25), -hz + 1.35, hz * 0.28))
	else:
		face_clean = "back"
		wyaw = 0.0
		wpos = Vector3(clampf(snappedf(offset_along_wall, 0.25), -hx + 1.35, hx - 1.35), clamped_y, -hz + 0.02)

	for rec_w in scene_loader.spawned_records:
		var d_w: Dictionary = rec_w.get("data", {})
		var bid_w: String = String(d_w.get("id", ""))
		var bm_w: Dictionary = catalog.get_block(bid_w) if catalog.has_block(bid_w) else {}
		if not RoomShellBuilder.is_indoor_window_block(bid_w) and not bool(bm_w.get("is_indoor_window", false)):
			continue
		var inst_w: Node3D = rec_w.get("node", null)
		var ep: Vector3 = inst_w.position if is_instance_valid(inst_w) else Vector3.ZERO
		if not is_instance_valid(inst_w):
			var pa: Variant = d_w.get("pos", [])
			if pa is Array and (pa as Array).size() >= 3:
				ep = Vector3(float((pa as Array)[0]), float((pa as Array)[1]), float((pa as Array)[2]))
		var e_face: String = _infer_indoor_wall_face(
			ep,
			float(d_w.get("rot_y", 0.0)),
			String(d_w.get("attached_face", "")),
			hx,
			hz,
			fz
		)
		if e_face != face_clean:
			continue
		var along_dist: float = absf(ep.z - wpos.z) if (face_clean in ["left", "right"]) else absf(ep.x - wpos.x)
		if along_dist < MIN_WINDOW_SEPARATION_M and absf(ep.y - wpos.y) < 2.20:
			if wb != null:
				wb._show_blocker_hint("此处已有窗户")
			return {
				"ok": false,
				"reason": "window_overlap",
				"msg": "此处已有窗户"
			}

	var entry: Dictionary = {
		"id": use_id,
		"pos": [wpos.x, wpos.y, wpos.z],
		"rot_y": wyaw,
		"variant": variant_name if not variant_name.is_empty() else "default",
		"attached_face": face_clean
	}
	if catalog.is_ugc_procedural(use_id):
		entry["ugc_seed"] = 631 + (scene_loader.spawned_records.size() % 17)
		entry["ugc_params"] = {"width_m": clampf(snappedf(width_m, 0.10), 1.30, 3.90)}

	var inst: Node3D = scene_loader.spawn_block_from_entry(entry, true)
	if inst == null or not inst.has_meta("record_ref"):
		return {"ok": false, "msg": "Failed to spawn window: " + use_id}
	var rd_out: Dictionary = (inst.get_meta("record_ref") as Dictionary)["data"]
	var uid: String = String(rd_out.get("inst_uid", ""))
	if record_undo:
		wb._push_history({"op": "place", "inst_uid": uid, "bundle": {"entry": rd_out.duplicate(true), "detached_links": []}})
	wb._rebuild_context_pill()
	wb._refresh_status_text()
	return {
		"ok": true,
		"inst_uid": uid,
		"window_id": use_id,
		"block_id": use_id,
		"wall_face": face_clean,
		"pos": rd_out["pos"],
		"rot_y": wyaw,
		"active_indoor_windows": catalog._indoor_win_count,
		"window_budget_max": MAX_INDOOR_WINDOWS
	}
