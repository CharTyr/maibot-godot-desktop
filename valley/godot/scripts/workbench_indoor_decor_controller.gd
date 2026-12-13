extends RefCounted
class_name WorkbenchIndoorDecorController
## Mai Valley v3 (r23 · B2 + B5) · 室内局部地板/分段护墙混刷与 16 窗动态开窗独立控制器
## 从 SummerhouseWorkbench 抽离室内装修核心逻辑，保证鼠标操作与 JSON-RPC 复用同一套命令与预算校验。

const MAX_INDOOR_WINDOWS: int = 16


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
		wb._show_toast("当前室内没有自定义地板/护墙分区")
		return {"ok": true, "cleared": false}
	scene_loader.update_room_spec(after_rm)
	if record_undo:
		wb._push_history({"op": "arch_spec", "is_indoor": true, "before_room": before_rm, "after_room": after_rm.duplicate(true)})
	wb._rebuild_context_pill()
	wb._refresh_status_text()
	wb._show_toast("已清空自定义地板与护墙分区 (可 Ctrl+Z 撤销)")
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
		var budget_msg: String = "室内动态采光窗已达上限 (%d/%d)，请先拆除旧窗再开新窗" % [existing_wins, MAX_INDOOR_WINDOWS]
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
