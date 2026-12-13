extends RefCounted
class_name WorkbenchHistoryController
## Mai Valley v3 (r23 · B5) · 工作台 64 步双向命令历史控制器 (Undo / Redo)
## 从 SummerhouseWorkbench 独立解耦，统一承接快捷键、鼠标编辑与 JSON-RPC 的可撤销命令栈。

const MAX_HISTORY: int = 64

var undo_stack: Array[Dictionary] = []
var redo_stack: Array[Dictionary] = []


func push_history(cmd: Dictionary) -> void:
	undo_stack.append(cmd)
	if undo_stack.size() > MAX_HISTORY:
		undo_stack.pop_front()
	redo_stack.clear()


func clear_history() -> void:
	undo_stack.clear()
	redo_stack.clear()


func get_history_counts() -> Dictionary:
	return {"undo_count": undo_stack.size(), "redo_count": redo_stack.size()}


func export_snapshot() -> Dictionary:
	return {
		"undo_stack": undo_stack.duplicate(true),
		"redo_stack": redo_stack.duplicate(true)
	}


func import_snapshot(snap: Dictionary) -> void:
	undo_stack.clear()
	redo_stack.clear()
	for u in snap.get("undo_stack", []):
		if u is Dictionary:
			undo_stack.append((u as Dictionary).duplicate(true))
	for r in snap.get("redo_stack", []):
		if r is Dictionary:
			redo_stack.append((r as Dictionary).duplicate(true))


# Doorways can change between editing a shared room and undoing the edit.
# Replay only the room fields that the command actually changed.
func _restore_room_edit(loader: ValleySceneLoader, act: Dictionary, which: String) -> void:
	var spec := loader.room_spec.duplicate(true)
	var desired: Dictionary = act[which]
	var other: Dictionary = act.after_room if which == "before_room" else act.before_room
	for key in other:
		if not desired.has(key):
			spec.erase(key)
	for key in desired:
		if not other.has(key) or desired[key] != other[key]:
			spec[key] = desired[key]
	loader.update_room_spec(spec)


func perform_undo(wb: Control, scene_loader: ValleySceneLoader) -> Dictionary:
	if undo_stack.is_empty():
		wb._show_toast("没有可撤销的操作")
		return {"ok": false, "reason": "undo_empty"}
	var act: Dictionary = undo_stack.pop_back()
	var op: String = String(act.get("op", ""))
	var msg: String = "已撤销: " + op

	match op:
		"place":
			var uid_p: String = String(act.get("inst_uid", ""))
			var rec_p: Dictionary = scene_loader.find_record_by_uid(uid_p)
			if not rec_p.is_empty() and is_instance_valid(rec_p["node"]):
				if wb.inspected_kind == "asset" and wb.inspected_id == uid_p:
					wb.clear_inspected_target()
				act["bundle"] = scene_loader.remove_block_node_bundle(rec_p["node"])
				msg = "已撤销放置 #%s" % uid_p
		"delete":
			var b_del: Dictionary = act.get("bundle", {})
			var restored: Node3D = scene_loader.restore_block_node_bundle(b_del, true)
			if restored != null:
				var l_cnt: int = (b_del.get("detached_links", []) as Array).size()
				msg = "已恢复被删资产 #%s%s" % [String(act.get("inst_uid", "")), (" 及 %d 条联动边!" % l_cnt) if l_cnt > 0 else ""]
		"transform":
			var uid_t: String = String(act.get("inst_uid", ""))
			var rec_t: Dictionary = scene_loader.find_record_by_uid(uid_t)
			var bf: Dictionary = act.get("before", {})
			if not rec_t.is_empty() and is_instance_valid(rec_t["node"]) and not bf.is_empty():
				scene_loader.transform_placed_block(
					rec_t["node"],
					bf["pos"] as Vector3,
					float(bf["rot_y"]),
					bool(bf["mirror_x"]),
					String(bf.get("attached_bldg", "")),
					String(bf.get("attached_face", "")),
					true,
					true,
					bf.get("surface_binding", {})
				)
				msg = "已撤销搬移 #%s (联动连线保持不断裂)" % uid_t
		"paint":
			var uid_c: String = String(act.get("inst_uid", ""))
			var rec_c: Dictionary = scene_loader.find_record_by_uid(uid_c)
			if not rec_c.is_empty() and is_instance_valid(rec_c["node"]):
				(rec_c["data"] as Dictionary)["variant"] = String(act.get("before_variant", "default"))
				scene_loader.paint_placed_node_custom_remap(rec_c["node"], act.get("before_remap", {}))
				msg = "已撤销涂装修改 #%s" % uid_c
		"stamp_prefab":
			var new_bundles: Array[Dictionary] = []
			for uid_s in act.get("inst_uids", []):
				var rec_s: Dictionary = scene_loader.find_record_by_uid(String(uid_s))
				if not rec_s.is_empty() and is_instance_valid(rec_s["node"]):
					new_bundles.append(scene_loader.remove_block_node_bundle(rec_s["node"]))
			if not new_bundles.is_empty():
				act["bundles"] = new_bundles
			for bs_v in act.get("bldg_specs", []):
				if bs_v is Dictionary:
					scene_loader.remove_outdoor_building_by_id(String((bs_v as Dictionary).get("id", "")))
			msg = "已单步整组撤销复合印章"
		"arch_spec":
			if bool(act.get("is_indoor", false)):
				_restore_room_edit(scene_loader, act, "before_room")
				wb._refresh_finishes_drawer()
			else:
				wb._apply_outdoor_buildings_snapshot(act.get("before_bldgs", []), String(act.get("before_sel", "")))
			msg = "已撤销建筑结构/主题修改"
		"terrain_grid":
			wb._restore_terrain_and_elevation_snapshot(act.get("before", {}))
			msg = "已撤销岛建地形编辑"
		"mutate_ugc":
			var uid_mu: String = String(act.get("inst_uid", ""))
			var mu_res: Dictionary = scene_loader.apply_ugc_state_to_uid(
				uid_mu,
				int(act.get("before_seed", 101)),
				act.get("before_params", {}) as Dictionary,
				true
			)
			if not bool(mu_res.get("ok", false)):
				undo_stack.append(act)
				wb._show_toast(str(mu_res.get("msg", "无法调整参数")))
				return mu_res
			msg = "已撤销程序化参数修改 #%s" % uid_mu

	redo_stack.append(act)
	wb._refresh_history_buttons()
	wb._rebuild_context_pill()
	wb._show_toast(msg)
	wb._refresh_status_text()
	return {"ok": true, "op": op, "msg": msg, "undo_count": undo_stack.size(), "redo_count": redo_stack.size()}


func perform_redo(wb: Control, scene_loader: ValleySceneLoader) -> Dictionary:
	if redo_stack.is_empty():
		wb._show_toast("没有可重做的操作")
		return {"ok": false, "reason": "redo_empty"}
	var act: Dictionary = redo_stack.pop_back()
	var op: String = String(act.get("op", ""))
	var msg: String = "已重做: " + op

	match op:
		"place":
			scene_loader.restore_block_node_bundle(act.get("bundle", {}), true)
			msg = "已重做放置 #%s" % String(act.get("inst_uid", ""))
		"delete":
			var uid_d: String = String(act.get("inst_uid", ""))
			var rec_d: Dictionary = scene_loader.find_record_by_uid(uid_d)
			if not rec_d.is_empty() and is_instance_valid(rec_d["node"]):
				if wb.inspected_kind == "asset" and wb.inspected_id == uid_d:
					wb.clear_inspected_target()
				act["bundle"] = scene_loader.remove_block_node_bundle(rec_d["node"])
				msg = "已重做删除 #%s" % uid_d
		"transform":
			var uid_t: String = String(act.get("inst_uid", ""))
			var rec_t: Dictionary = scene_loader.find_record_by_uid(uid_t)
			var af: Dictionary = act.get("after", {})
			if not rec_t.is_empty() and is_instance_valid(rec_t["node"]) and not af.is_empty():
				scene_loader.transform_placed_block(
					rec_t["node"],
					af["pos"] as Vector3,
					float(af["rot_y"]),
					bool(af["mirror_x"]),
					String(af.get("attached_bldg", "")),
					String(af.get("attached_face", "")),
					true,
					true,
					af.get("surface_binding", {})
				)
				msg = "已重做搬移 #%s" % uid_t
		"paint":
			var uid_c: String = String(act.get("inst_uid", ""))
			var rec_c: Dictionary = scene_loader.find_record_by_uid(uid_c)
			if not rec_c.is_empty() and is_instance_valid(rec_c["node"]):
				(rec_c["data"] as Dictionary)["variant"] = String(act.get("after_variant", "default"))
				scene_loader.paint_placed_node_custom_remap(rec_c["node"], act.get("after_remap", {}))
				msg = "已重做涂装修改 #%s" % uid_c
		"stamp_prefab":
			for bs_v in act.get("bldg_specs", []):
				if bs_v is Dictionary:
					scene_loader.add_outdoor_building_from_spec(bs_v as Dictionary, true)
			for bdl_v in act.get("bundles", []):
				if bdl_v is Dictionary:
					scene_loader.restore_block_node_bundle(bdl_v as Dictionary, true)
			msg = "已整组重做复合印章"
		"arch_spec":
			if bool(act.get("is_indoor", false)):
				_restore_room_edit(scene_loader, act, "after_room")
				wb._refresh_finishes_drawer()
			else:
				wb._apply_outdoor_buildings_snapshot(act.get("after_bldgs", []), String(act.get("after_sel", "")))
			msg = "已重做建筑结构/主题修改"
		"terrain_grid":
			wb._restore_terrain_and_elevation_snapshot(act.get("after", {}))
			msg = "已重做岛建地形编辑"
		"mutate_ugc":
			var uid_mr: String = String(act.get("inst_uid", ""))
			var mr_res: Dictionary = scene_loader.apply_ugc_state_to_uid(
				uid_mr,
				int(act.get("after_seed", 101)),
				act.get("after_params", {}) as Dictionary,
				true
			)
			if not bool(mr_res.get("ok", false)):
				redo_stack.append(act)
				wb._show_toast(str(mr_res.get("msg", "无法调整参数")))
				return mr_res
			msg = "已重做程序化参数修改 #%s" % uid_mr

	undo_stack.append(act)
	wb._refresh_history_buttons()
	wb._rebuild_context_pill()
	wb._show_toast(msg)
	wb._refresh_status_text()
	return {"ok": true, "op": op, "msg": msg, "undo_count": undo_stack.size(), "redo_count": redo_stack.size()}
