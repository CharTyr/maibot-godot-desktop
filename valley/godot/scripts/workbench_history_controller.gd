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

	var wall_key: String = "before_wall_pos" if which == "before_room" else "after_wall_pos"
	var wall_map_v: Variant = act.get(wall_key, {})
	if wall_map_v is Dictionary and not (wall_map_v as Dictionary).is_empty():
		var wall_map: Dictionary = wall_map_v
		var moved_any: bool = false
		for uid_k in wall_map.keys():
			var rec_w: Dictionary = loader.find_record_by_uid(String(uid_k))
			if rec_w.is_empty() or not is_instance_valid(rec_w.get("node", null)):
				continue
			var p_v: Variant = wall_map[uid_k]
			if not (p_v is Array) or (p_v as Array).size() < 3:
				continue
			var p_arr: Array = p_v
			var inst_w: Node3D = rec_w["node"]
			var d_w: Dictionary = rec_w["data"]
			var wp := Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
			loader.checkout_record_from_batch(rec_w)
			inst_w.position = wp
			d_w["pos"] = [snappedf(wp.x, 0.001), snappedf(wp.y, 0.001), snappedf(wp.z, 0.001)]
			var body_w := inst_w.get_node_or_null("CatalogBody") as StaticBody3D
			if body_w != null:
				body_w.force_update_transform()
			loader._sync_surface_children(rec_w, true)
			loader._sync_record_lights_world_pos(rec_w)
			moved_any = true
		if moved_any:
			loader.rebuild_indoor_window_lighting_rig(loader.last_sun_dir_to_light)
			loader.rebuild_multimesh_batches()


func perform_undo(wb: Control, scene_loader: ValleySceneLoader) -> Dictionary:
	if wb != null:
		if wb.get("grabbed_node") != null:
			wb.call("_cancel_active_grab")
		if wb.has_method("_finalize_active_paint_or_terra_stroke"):
			wb.call("_finalize_active_paint_or_terra_stroke")
	if undo_stack.is_empty():
		if wb != null:
			wb._show_toast("暂无可撤销操作")
		return {"ok": false, "reason": "undo_empty"}
	var act: Dictionary = undo_stack.pop_back()
	var op: String = String(act.get("op", ""))
	var toast_s: String = "已撤销"
	var msg: String = "已撤销"

	match op:
		"place":
			var uid_p: String = String(act.get("inst_uid", ""))
			var rec_p: Dictionary = scene_loader.find_record_by_uid(uid_p)
			if not rec_p.is_empty() and is_instance_valid(rec_p["node"]):
				if wb.inspected_kind == "asset" and wb.inspected_id == uid_p:
					wb.clear_inspected_target()
				act["bundle"] = scene_loader.remove_block_node_bundle(rec_p["node"])
				toast_s = "已撤销摆放"
				msg = toast_s
		"delete":
			var b_del: Dictionary = act.get("bundle", {})
			var restored: Node3D = scene_loader.restore_block_node_bundle(b_del, true)
			if restored != null:
				toast_s = "已恢复物件"
				msg = toast_s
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
				toast_s = "已撤销移动"
				msg = toast_s
		"paint":
			var uid_c: String = String(act.get("inst_uid", ""))
			var rec_c: Dictionary = scene_loader.find_record_by_uid(uid_c)
			if not rec_c.is_empty() and is_instance_valid(rec_c["node"]):
				(rec_c["data"] as Dictionary)["variant"] = String(act.get("before_variant", "default"))
				scene_loader.paint_placed_node_custom_remap(rec_c["node"], act.get("before_remap", {}))
				toast_s = "已撤销换色"
				msg = toast_s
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
			toast_s = "已撤销套装"
			msg = toast_s
		"arch_spec":
			if bool(act.get("is_indoor", false)):
				_restore_room_edit(scene_loader, act, "before_room")
				wb._refresh_finishes_drawer()
			else:
				wb._apply_outdoor_buildings_snapshot(act.get("before_bldgs", []), String(act.get("before_sel", "")))
			toast_s = "已撤销装修"
			msg = toast_s
		"terrain_grid":
			wb._restore_terrain_and_elevation_snapshot(act.get("before", {}))
			if scene_loader != null:
				scene_loader.rebuild_multimesh_batches()
			toast_s = "已撤销地形"
			msg = toast_s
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
				wb._show_toast("无法调整尺寸")
				return mu_res
			toast_s = "已撤销调整"
			msg = toast_s
		"owned_place":
			var od_p: Variant = wb.get("owned_decor") if wb != null else null
			var ws_p: Variant = od_p._resolve_world_session() if (od_p is Object) else null
			var led_p: Variant = od_p._resolve_ledger() if (od_p is Object) else null
			var iid_p: String = String(act.get("item_id", ""))
			var own_p: String = String(act.get("owner_id", "player"))
			var uid_op: String = String(act.get("inst_uid", iid_p))
			if od_p is Object and ws_p != null and led_p != null:
				var occ_p: Dictionary = od_p.check_placed_item_occupancy(iid_p, uid_op)
				if bool(occ_p.get("blocked", false)):
					undo_stack.append(act)
					wb._show_toast("无法撤销")
					return {"ok": false, "reason": String(occ_p.get("reason", "seat_in_use"))}
				var res_op: Dictionary = ws_p.commit_item_op(scene_loader, od_p._resolve_solar_hour(), func() -> Dictionary:
					return led_p.store_placed_item(scene_loader, own_p, iid_p)
				)
				if not bool(res_op.get("ok", false)):
					undo_stack.append(act)
					return res_op
				od_p.clear_selection(false)
				od_p.refresh_shelf()
				toast_s = "已撤销摆放"
				msg = toast_s
		"owned_store":
			var od_s: Variant = wb.get("owned_decor") if wb != null else null
			var ws_s: Variant = od_s._resolve_world_session() if (od_s is Object) else null
			var led_s: Variant = od_s._resolve_ledger() if (od_s is Object) else null
			var iid_s: String = String(act.get("item_id", ""))
			var own_s: String = String(act.get("owner_id", "player"))
			if od_s is Object and ws_s != null and led_s != null:
				var res_os: Dictionary = ws_s.commit_item_op(scene_loader, od_s._resolve_solar_hour(), func() -> Dictionary:
					return led_s.place_item_in_world(scene_loader, own_s, iid_s, act.get("pos", [0.0, 0.0, 0.0]), float(act.get("rot_y", 0.0)), bool(act.get("mirror_x", false)))
				)
				if not bool(res_os.get("ok", false)):
					undo_stack.append(act)
					return res_os
				od_s.clear_selection(false)
				od_s.refresh_shelf()
				toast_s = "已恢复摆放"
				msg = toast_s
		"owned_move":
			var od_m: Variant = wb.get("owned_decor") if wb != null else null
			var ws_m: Variant = od_m._resolve_world_session() if (od_m is Object) else null
			var led_m: Variant = od_m._resolve_ledger() if (od_m is Object) else null
			var iid_m: String = String(act.get("item_id", ""))
			var uid_om: String = String(act.get("inst_uid", iid_m))
			var bf_m: Dictionary = act.get("before", {})
			if od_m is Object and ws_m != null and led_m != null and not bf_m.is_empty():
				var occ_m: Dictionary = od_m.check_placed_item_occupancy(iid_m, uid_om)
				if bool(occ_m.get("blocked", false)):
					undo_stack.append(act)
					wb._show_toast("无法撤销")
					return {"ok": false, "reason": String(occ_m.get("reason", "seat_in_use"))}
				var rec_om: Dictionary = scene_loader.find_record_by_item_id(iid_m)
				if rec_om.is_empty():
					rec_om = scene_loader.find_record_by_uid(uid_om)
				if not rec_om.is_empty() and is_instance_valid(rec_om.get("node", null)):
					var res_om: Dictionary = ws_m.commit_item_op(scene_loader, od_m._resolve_solar_hour(), func() -> Dictionary:
						var bp: Vector3 = bf_m["pos"] as Vector3
						var br: float = float(bf_m["rot_y"])
						var bm: bool = bool(bf_m["mirror_x"])
						var tr_r: Dictionary = scene_loader.transform_placed_block(
							rec_om["node"] as Node3D, bp, br, bm,
							String(bf_m.get("attached_bldg", "")), String(bf_m.get("attached_face", "")),
							true, true, bf_m.get("surface_binding", {})
						)
						if not bool(tr_r.get("ok", false)):
							return tr_r
						if (led_m.items as Dictionary).has(iid_m):
							var it_m: Dictionary = led_m.items[iid_m]
							var lc_m: Dictionary = it_m.get("location", {})
							if String(lc_m.get("kind", "")) == "placed":
								lc_m["pos"] = [snappedf(bp.x, 0.001), snappedf(bp.y, 0.001), snappedf(bp.z, 0.001)]
								lc_m["rot_y"] = snappedf(br, 0.1)
								lc_m["mirror_x"] = bm
								it_m["location"] = lc_m
								it_m["revision"] = int(it_m.get("revision", 0)) + 1
						return {"ok": true}
					)
					if not bool(res_om.get("ok", false)):
						undo_stack.append(act)
						return res_om
				od_m.clear_selection(false)
				toast_s = "已撤销移动"
				msg = toast_s

	redo_stack.append(act)
	wb._refresh_history_buttons()
	wb._rebuild_context_pill()
	wb._show_toast(toast_s)
	wb._refresh_status_text()
	return {"ok": true, "op": op, "msg": msg, "undo_count": undo_stack.size(), "redo_count": redo_stack.size()}


func perform_redo(wb: Control, scene_loader: ValleySceneLoader) -> Dictionary:
	if wb != null:
		if wb.get("grabbed_node") != null:
			wb.call("_cancel_active_grab")
		if wb.has_method("_finalize_active_paint_or_terra_stroke"):
			wb.call("_finalize_active_paint_or_terra_stroke")
	if redo_stack.is_empty():
		if wb != null:
			wb._show_toast("暂无可重做操作")
		return {"ok": false, "reason": "redo_empty"}
	var act: Dictionary = redo_stack.pop_back()
	var op: String = String(act.get("op", ""))
	var toast_s: String = "已重做"
	var msg: String = "已重做"

	match op:
		"place":
			scene_loader.restore_block_node_bundle(act.get("bundle", {}), true)
			toast_s = "已重做摆放"
			msg = toast_s
		"delete":
			var uid_d: String = String(act.get("inst_uid", ""))
			var rec_d: Dictionary = scene_loader.find_record_by_uid(uid_d)
			if not rec_d.is_empty() and is_instance_valid(rec_d["node"]):
				if wb.inspected_kind == "asset" and wb.inspected_id == uid_d:
					wb.clear_inspected_target()
				act["bundle"] = scene_loader.remove_block_node_bundle(rec_d["node"])
				toast_s = "已重做移除"
				msg = toast_s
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
				toast_s = "已重做移动"
				msg = toast_s
		"paint":
			var uid_c: String = String(act.get("inst_uid", ""))
			var rec_c: Dictionary = scene_loader.find_record_by_uid(uid_c)
			if not rec_c.is_empty() and is_instance_valid(rec_c["node"]):
				(rec_c["data"] as Dictionary)["variant"] = String(act.get("after_variant", "default"))
				scene_loader.paint_placed_node_custom_remap(rec_c["node"], act.get("after_remap", {}))
				toast_s = "已重做换色"
				msg = toast_s
		"stamp_prefab":
			for bs_v in act.get("bldg_specs", []):
				if bs_v is Dictionary:
					scene_loader.add_outdoor_building_from_spec(bs_v as Dictionary, true)
			for bdl_v in act.get("bundles", []):
				if bdl_v is Dictionary:
					scene_loader.restore_block_node_bundle(bdl_v as Dictionary, true)
			toast_s = "已重做套装"
			msg = toast_s
		"arch_spec":
			if bool(act.get("is_indoor", false)):
				_restore_room_edit(scene_loader, act, "after_room")
				wb._refresh_finishes_drawer()
			else:
				wb._apply_outdoor_buildings_snapshot(act.get("after_bldgs", []), String(act.get("after_sel", "")))
			toast_s = "已重做装修"
			msg = toast_s
		"terrain_grid":
			wb._restore_terrain_and_elevation_snapshot(act.get("after", {}))
			if scene_loader != null:
				scene_loader.rebuild_multimesh_batches()
			toast_s = "已重做地形"
			msg = toast_s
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
				wb._show_toast("无法调整尺寸")
				return mr_res
			toast_s = "已重做调整"
			msg = toast_s
		"owned_place":
			var od_rp: Variant = wb.get("owned_decor") if wb != null else null
			var ws_rp: Variant = od_rp._resolve_world_session() if (od_rp is Object) else null
			var led_rp: Variant = od_rp._resolve_ledger() if (od_rp is Object) else null
			var iid_rp: String = String(act.get("item_id", ""))
			var own_rp: String = String(act.get("owner_id", "player"))
			if od_rp is Object and ws_rp != null and led_rp != null:
				var res_rp: Dictionary = ws_rp.commit_item_op(scene_loader, od_rp._resolve_solar_hour(), func() -> Dictionary:
					return led_rp.place_item_in_world(scene_loader, own_rp, iid_rp, act.get("pos", [0.0, 0.0, 0.0]), float(act.get("rot_y", 0.0)), bool(act.get("mirror_x", false)))
				)
				if not bool(res_rp.get("ok", false)):
					redo_stack.append(act)
					return res_rp
				od_rp.clear_selection(false)
				od_rp.refresh_shelf()
				toast_s = "已重做摆放"
				msg = toast_s
		"owned_store":
			var od_rs: Variant = wb.get("owned_decor") if wb != null else null
			var ws_rs: Variant = od_rs._resolve_world_session() if (od_rs is Object) else null
			var led_rs: Variant = od_rs._resolve_ledger() if (od_rs is Object) else null
			var iid_rs: String = String(act.get("item_id", ""))
			var own_rs: String = String(act.get("owner_id", "player"))
			if od_rs is Object and ws_rs != null and led_rs != null:
				var res_rs: Dictionary = ws_rs.commit_item_op(scene_loader, od_rs._resolve_solar_hour(), func() -> Dictionary:
					return led_rs.store_placed_item(scene_loader, own_rs, iid_rs)
				)
				if not bool(res_rs.get("ok", false)):
					redo_stack.append(act)
					return res_rs
				od_rs.clear_selection(false)
				od_rs.refresh_shelf()
				toast_s = "已重做收回"
				msg = toast_s
		"owned_move":
			var od_rm: Variant = wb.get("owned_decor") if wb != null else null
			var ws_rm: Variant = od_rm._resolve_world_session() if (od_rm is Object) else null
			var led_rm: Variant = od_rm._resolve_ledger() if (od_rm is Object) else null
			var iid_rm: String = String(act.get("item_id", ""))
			var uid_rm: String = String(act.get("inst_uid", iid_rm))
			var af_rm: Dictionary = act.get("after", {})
			if od_rm is Object and ws_rm != null and led_rm != null and not af_rm.is_empty():
				var rec_rm: Dictionary = scene_loader.find_record_by_item_id(iid_rm)
				if rec_rm.is_empty():
					rec_rm = scene_loader.find_record_by_uid(uid_rm)
				if not rec_rm.is_empty() and is_instance_valid(rec_rm.get("node", null)):
					var res_rm: Dictionary = ws_rm.commit_item_op(scene_loader, od_rm._resolve_solar_hour(), func() -> Dictionary:
						var ap: Vector3 = af_rm["pos"] as Vector3
						var ar: float = float(af_rm["rot_y"])
						var am: bool = bool(af_rm["mirror_x"])
						var tr_r2: Dictionary = scene_loader.transform_placed_block(
							rec_rm["node"] as Node3D, ap, ar, am,
							String(af_rm.get("attached_bldg", "")), String(af_rm.get("attached_face", "")),
							true, true, af_rm.get("surface_binding", {})
						)
						if not bool(tr_r2.get("ok", false)):
							return tr_r2
						if (led_rm.items as Dictionary).has(iid_rm):
							var it_r2: Dictionary = led_rm.items[iid_rm]
							var lc_r2: Dictionary = it_r2.get("location", {})
							if String(lc_r2.get("kind", "")) == "placed":
								lc_r2["pos"] = [snappedf(ap.x, 0.001), snappedf(ap.y, 0.001), snappedf(ap.z, 0.001)]
								lc_r2["rot_y"] = snappedf(ar, 0.1)
								lc_r2["mirror_x"] = am
								it_r2["location"] = lc_r2
								it_r2["revision"] = int(it_r2.get("revision", 0)) + 1
						return {"ok": true}
					)
					if not bool(res_rm.get("ok", false)):
						redo_stack.append(act)
						return res_rm
				od_rm.clear_selection(false)
				toast_s = "已重做移动"
				msg = toast_s

	undo_stack.append(act)
	wb._refresh_history_buttons()
	wb._rebuild_context_pill()
	wb._show_toast(toast_s)
	wb._refresh_status_text()
	return {"ok": true, "op": op, "msg": msg, "undo_count": undo_stack.size(), "redo_count": redo_stack.size()}
