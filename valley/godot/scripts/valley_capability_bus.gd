extends Node3D
class_name ValleyCapabilityBus
## Mai Valley v3 (r20) · 100% 玩法解耦的声明式资产功能接口契约、跨资产事件联动总线与 Agent 可编程交互内核
## 核心职责:
##   1. 功能接口装配 (Capability Contract): 为场上每一件资产 O(1) 分配稳定 inst_uid，合并默认功能族与自定义功能覆写。
##   2. 跨资产事件联动总线 (Linkage Bus): 执行防死循环声明式规则，衔接角色落座/起身与玩家/Agent 交互触发。
##   3. MultiMesh 硬件批渲染无缝协同: 触发脉冲弹跳动画时 O(1) 检出实例并在动画完成后自动归还 MultiMesh 槽位!

signal linkage_fired(link_id: String, source_uid: String, target_uid: String, signal_name: String, action_id: String)
signal asset_state_mutated(inst_uid: String, block_id: String, new_state: Dictionary)
signal transient_vfx_spawned(vfx_id: String, vfx_kind: String, world_pos: Vector3, radius_m: float)

const MAX_LINK_DEPTH: int = 6

var catalog: ValleyCatalog
var archetype_rules: Array = []
var fallback_rule: Dictionary = {}
var runtime_catalog_overrides: Dictionary = {}
var guest_catalog_overrides: Dictionary = {}

var asset_links: Array[Dictionary] = []
var link_pulse_timers: Dictionary = {}

var fx_root: Node3D
var _fx_bundles: Dictionary = {}
var _transient_vfx: Array[Dictionary] = []
var _uid_counter: int = 1
var _time: float = 0.35

static var _fx_mesh_cache: Dictionary = {}


func setup(p_catalog: ValleyCatalog) -> void:
	catalog = p_catalog
	fx_root = Node3D.new()
	fx_root.name = "FunctionalEffectorsRoot"
	add_child(fx_root)
	_load_capability_defaults()


func _load_capability_defaults() -> void:
	var path: String = "res://assets/catalog/capability_defaults.json"
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		var d: Dictionary = parsed
		archetype_rules = d.get("archetype_rules", [])
		fallback_rule = d.get("fallback_rule", {})


func clear_scene_state() -> void:
	asset_links.clear()
	link_pulse_timers.clear()
	_fx_bundles.clear()
	_transient_vfx.clear()
	_uid_counter = 1
	for c in fx_root.get_children():
		c.queue_free()


func allocate_unique_uid_fast(block_id: String, requested_uid: String, uid_lookup: Dictionary) -> String:
	var clean_req: String = requested_uid.strip_edges()
	if not clean_req.is_empty() and not uid_lookup.has(clean_req):
		return clean_req
	var short_base: String = block_id.replace("in_", "").replace("prop_", "").replace("wall_", "").replace("ugc_", "")
	if short_base.length() > 14:
		short_base = short_base.substr(0, 14)
	while true:
		var cand: String = "%s_%02d" % [short_base, _uid_counter]
		_uid_counter += 1
		if not uid_lookup.has(cand):
			return cand
	return block_id + "_01"


func allocate_unique_uid(block_id: String, requested_uid: String, existing_records: Array[Dictionary]) -> String:
	var used: Dictionary = {}
	for rec in existing_records:
		var d: Dictionary = rec.get("data", {})
		var u: String = String(d.get("inst_uid", ""))
		if not u.is_empty():
			used[u] = true
	return allocate_unique_uid_fast(block_id, requested_uid, used)


func clear_guest_overrides() -> void:
	guest_catalog_overrides.clear()


func resolve_base_capability_spec(block_id: String) -> Dictionary:
	if guest_catalog_overrides.has(block_id):
		return (guest_catalog_overrides[block_id] as Dictionary).duplicate(true)
	if runtime_catalog_overrides.has(block_id):
		return (runtime_catalog_overrides[block_id] as Dictionary).duplicate(true)
	if catalog != null and catalog.has_block(block_id):
		var bm: Dictionary = catalog.get_block(block_id)
		if bm.has("capabilities") and bm["capabilities"] is Dictionary:
			return (bm["capabilities"] as Dictionary).duplicate(true)
	for rv in archetype_rules:
		if rv is Dictionary:
			var rd: Dictionary = rv
			var mids: Array = rd.get("match_ids", [])
			if mids.has(block_id):
				var out: Dictionary = rd.duplicate(true)
				out.erase("match_ids")
				return out
	if catalog != null and catalog.has_block(block_id) and (not block_id.begins_with("window_")) and (not block_id.begins_with("roof_")):
		var bm2: Dictionary = catalog.get_block(block_id)
		var ls: Array = bm2.get("lights", [])
		if not ls.is_empty():
			for rv2 in archetype_rules:
				if rv2 is Dictionary and ((rv2 as Dictionary).get("tags", []) as Array).has("lighting"):
					var out2: Dictionary = (rv2 as Dictionary).duplicate(true)
					out2.erase("match_ids")
					return out2
	return fallback_rule.duplicate(true)


func build_instance_capability_profile(block_id: String, custom_cap: Dictionary, saved_state: Dictionary) -> Dictionary:
	var spec: Dictionary = resolve_base_capability_spec(block_id)
	for k in custom_cap.keys():
		if k == "state" and custom_cap["state"] is Dictionary and spec.get("state", null) is Dictionary:
			var st_m: Dictionary = (spec["state"] as Dictionary).duplicate(true)
			for sk in (custom_cap["state"] as Dictionary).keys():
				st_m[sk] = custom_cap["state"][sk]
			spec["state"] = st_m
		else:
			spec[k] = custom_cap[k]
	var init_state: Dictionary = (spec.get("state", {}) as Dictionary).duplicate(true)
	for sk2 in saved_state.keys():
		init_state[sk2] = saved_state[sk2]
	spec["state"] = init_state
	return spec


func load_links_from_array(raw_links: Array) -> void:
	asset_links.clear()
	var idx: int = 1
	for lv in raw_links:
		if not (lv is Dictionary):
			continue
		var ld: Dictionary = (lv as Dictionary).duplicate(true)
		var lid: String = String(ld.get("id", "lnk_%02d" % idx))
		idx += 1
		ld["id"] = lid
		if not ld.has("when_signal"):
			ld["when_signal"] = "on_interacted"
		if not ld.has("do_action"):
			ld["do_action"] = "toggle_power"
		if not ld.has("condition"):
			ld["condition"] = {}
		asset_links.append(ld)


func serialize_links() -> Array:
	return asset_links.duplicate(true)


func add_or_toggle_smart_link(scene_loader: ValleySceneLoader, source_uid: String, target_uid: String) -> Dictionary:
	if source_uid.is_empty() or target_uid.is_empty() or source_uid == target_uid:
		return {"ok": false, "msg": "请选择两件不同的资产建立功能联动"}
	var src_rec: Dictionary = scene_loader.find_record_by_uid(source_uid)
	var tgt_rec: Dictionary = scene_loader.find_record_by_uid(target_uid)
	if src_rec.is_empty() or tgt_rec.is_empty():
		return {"ok": false, "msg": "未找到目标资产实例"}

	var src_cap: Dictionary = src_rec.get("capabilities", {})
	var tgt_cap: Dictionary = tgt_rec.get("capabilities", {})
	var src_tags: Array = src_cap.get("tags", [])
	var tgt_actions: Array = tgt_cap.get("actions", [])

	var candidate_pairs: Array[Dictionary] = _infer_natural_signal_action_pairs(src_tags, src_cap, tgt_actions)
	for i in range(asset_links.size()):
		var ex: Dictionary = asset_links[i]
		if String(ex.get("source_uid", "")) == source_uid and String(ex.get("target_uid", "")) == target_uid and String(ex.get("when_signal", "")) != "on_vacated":
			var cur_sig: String = String(ex.get("when_signal", ""))
			var cur_act: String = String(ex.get("do_action", ""))
			var found_p: int = -1
			for pi in range(candidate_pairs.size()):
				if String(candidate_pairs[pi]["sig"]) == cur_sig and String(candidate_pairs[pi]["act"]) == cur_act:
					found_p = pi
					break
			if found_p >= 0 and found_p + 1 < candidate_pairs.size():
				var nxt: Dictionary = candidate_pairs[found_p + 1]
				ex["when_signal"] = nxt["sig"]
				ex["do_action"] = nxt["act"]
				ex["label"] = "%s -> %s" % [String(nxt["sig"]), String(nxt["act"])]
				asset_links[i] = ex
				link_pulse_timers[String(ex["id"])] = 1.4
				return {"ok": true, "op": "cycled", "link": ex, "msg": "已切换联动规则: %s [%s] -> %s [%s]" % [source_uid, nxt["sig"], target_uid, nxt["act"]]}
			else:
				var rem_id: String = String(ex.get("id", ""))
				asset_links.remove_at(i)
				for j in range(asset_links.size() - 1, -1, -1):
					if String(asset_links[j].get("id", "")) == rem_id + "_off":
						asset_links.remove_at(j)
				return {"ok": true, "op": "removed", "msg": "已断开联动连线: %s -x-> %s" % [source_uid, target_uid]}

	var chosen: Dictionary = candidate_pairs[0]
	var new_id: String = "lnk_%d_%d" % [asset_links.size() + 1, Time.get_ticks_msec() % 1000]
	var new_lnk: Dictionary = {
		"id": new_id,
		"label": "%s -> %s" % [String(chosen["sig"]), String(chosen["act"])],
		"source_uid": source_uid,
		"when_signal": String(chosen["sig"]),
		"condition": {},
		"target_uid": target_uid,
		"do_action": String(chosen["act"])
	}
	asset_links.append(new_lnk)
	if String(chosen["sig"]) == "on_occupied":
		var off_act: String = _counterpart_off_action(String(chosen["act"]), tgt_actions)
		if not off_act.is_empty():
			asset_links.append({
				"id": new_id + "_off",
				"label": "on_vacated -> " + off_act,
				"source_uid": source_uid,
				"when_signal": "on_vacated",
				"condition": {},
				"target_uid": target_uid,
				"do_action": off_act
			})
	link_pulse_timers[new_id] = 1.6
	return {"ok": true, "op": "added", "link": new_lnk, "msg": "已建立跨资产联动: %s (%s) ==> %s (%s)" % [source_uid, chosen["sig"], target_uid, chosen["act"]]}


func _infer_natural_signal_action_pairs(src_tags: Array, src_cap: Dictionary, tgt_actions: Array) -> Array[Dictionary]:
	var pairs: Array[Dictionary] = []
	var act_ids: Array[String] = []
	for av in tgt_actions:
		if av is Dictionary:
			act_ids.append(String((av as Dictionary).get("id", "")))
	if act_ids.is_empty():
		act_ids.append("inspect_pulse")

	if src_tags.has("seating"):
		var pref_on: String = act_ids[0]
		for cand in ["start_playing", "turn_on", "activate_heat", "toggle_play", "toggle_power", "toggle_heat"]:
			if act_ids.has(cand):
				pref_on = cand
				break
		pairs.append({"sig": "on_occupied", "act": pref_on})
		for aid in act_ids:
			if aid != pref_on:
				pairs.append({"sig": "on_occupied", "act": aid})
	else:
		var sigs: Array = src_cap.get("emitted_signals", ["on_interacted"])
		var primary_sig: String = "on_interacted" if sigs.has("on_interacted") else String(sigs[0])
		for aid2 in act_ids:
			pairs.append({"sig": primary_sig, "act": aid2})
		for sv in sigs:
			var ss: String = String(sv)
			if ss != primary_sig:
				pairs.append({"sig": ss, "act": act_ids[0]})
	return pairs


func _counterpart_off_action(on_act: String, tgt_actions: Array) -> String:
	var map_off: Dictionary = {
		"start_playing": "stop_playing",
		"turn_on": "turn_off",
		"activate_heat": "deactivate_heat"
	}
	if not map_off.has(on_act):
		return ""
	var want: String = String(map_off[on_act])
	for av in tgt_actions:
		if av is Dictionary and String((av as Dictionary).get("id", "")) == want:
			return want
	return ""


func invoke_asset_action(scene_loader: ValleySceneLoader, target_uid: String, action_id: String, payload: Dictionary = {}, depth: int = 0) -> bool:
	if depth > MAX_LINK_DEPTH:
		return false
	if action_id == "interact":
		return not interact_with_asset_uid(scene_loader, target_uid).is_empty()
	var rec: Dictionary = scene_loader.find_record_by_uid(target_uid)
	if rec.is_empty():
		return false
	var cap: Dictionary = rec.get("capabilities", {})
	var st: Dictionary = cap.get("state", {})
	var actions: Array = cap.get("actions", [])
	var matched_act: Dictionary = {}
	for av in actions:
		if av is Dictionary and String((av as Dictionary).get("id", "")) == action_id:
			matched_act = av
			break

	if matched_act.is_empty() and action_id == "set_state":
		for pk in payload.keys():
			st[pk] = payload[pk]
		cap["state"] = st
		_persist_and_apply_effectors(scene_loader, rec, "pulse")
		emit_signal("asset_state_mutated", target_uid, String((rec["data"] as Dictionary).get("id", "")), st)
		emit_asset_signal(scene_loader, target_uid, "on_state_changed", st, depth + 1)
		return true

	if matched_act.is_empty():
		# A4: 仅当 action_id 为空时允许回退默认主动作；任何非空未知动作必须严格拒绝且零副作用
		if not action_id.is_empty():
			return false
		if actions.is_empty():
			return false
		matched_act = actions[0]

	var muts: Dictionary = matched_act.get("mutates", {})
	for mk in muts.keys():
		var rule_v: Variant = muts[mk]
		if rule_v is String and String(rule_v).begins_with("!"):
			var ref_k: String = String(rule_v).substr(1)
			st[mk] = not bool(st.get(ref_k, false))
		else:
			st[mk] = rule_v

	cap["state"] = st
	var fx_kind: String = String(matched_act.get("fx", "pulse"))
	_persist_and_apply_effectors(scene_loader, rec, fx_kind)
	emit_signal("asset_state_mutated", target_uid, String((rec["data"] as Dictionary).get("id", "")), st)

	var out_sig: String = String(matched_act.get("emits", "on_state_changed"))
	if not out_sig.is_empty():
		emit_asset_signal(scene_loader, target_uid, out_sig, st, depth + 1)
	if muts.has("powered"):
		emit_asset_signal(scene_loader, target_uid, "on_power_on" if bool(st.get("powered", false)) else "on_power_off", st, depth + 1)
	if muts.has("playing"):
		emit_asset_signal(scene_loader, target_uid, "on_play_started" if bool(st.get("playing", false)) else "on_play_stopped", st, depth + 1)
	return true


func interact_with_asset_uid(scene_loader: ValleySceneLoader, inst_uid: String) -> String:
	var rec: Dictionary = scene_loader.find_record_by_uid(inst_uid)
	if rec.is_empty():
		return ""
	var cap: Dictionary = rec.get("capabilities", {})
	var actions: Array = cap.get("actions", [])
	var primary_act_id: String = ""
	var primary_lbl: String = "互动"
	if not actions.is_empty() and actions[0] is Dictionary:
		primary_act_id = String((actions[0] as Dictionary).get("id", ""))
		primary_lbl = String((actions[0] as Dictionary).get("label", primary_act_id))
	if not primary_act_id.is_empty():
		invoke_asset_action(scene_loader, inst_uid, primary_act_id, {}, 0)
	emit_asset_signal(scene_loader, inst_uid, "on_interacted", cap.get("state", {}), 0)
	return primary_lbl


func notify_seat_occupancy(scene_loader: ValleySceneLoader, seat_node: Node3D, _is_occupied: bool, char_id: String) -> void:
	if not is_instance_valid(seat_node) or not seat_node.has_meta("record_ref"):
		return
	var rec: Dictionary = seat_node.get_meta("record_ref")
	var uid: String = String((rec["data"] as Dictionary).get("inst_uid", ""))
	if uid.is_empty():
		return
	var cap: Dictionary = rec.get("capabilities", {})
	var st: Dictionary = cap.get("state", {})
	var before := bool(st.get("occupied", false))
	var occupants: Array[String] = []
	for actor in scene_loader.resident_actors:
		if is_instance_valid(actor) and actor.occupied_seat_node == seat_node and actor.is_seated_or_seating():
			occupants.append(actor.char_id)
	st["occupied"] = not occupants.is_empty()
	st["occupant_id"] = occupants[0] if not occupants.is_empty() else ""
	st["occupant_ids"] = occupants
	cap["state"] = st
	(rec["data"] as Dictionary)["state"] = st.duplicate(true)
	emit_signal("asset_state_mutated", uid, String((rec["data"] as Dictionary).get("id", "")), st)
	# Linked lights switch off only after the last resident leaves.
	if before != bool(st.occupied):
		emit_asset_signal(scene_loader, uid, "on_occupied" if st.occupied else "on_vacated", {"char_id": char_id}, 0)


func emit_asset_signal(scene_loader: ValleySceneLoader, source_uid: String, signal_name: String, payload: Dictionary = {}, depth: int = 0) -> void:
	if depth > MAX_LINK_DEPTH:
		return
	for lnk in asset_links:
		if String(lnk.get("source_uid", "")) != source_uid:
			continue
		if String(lnk.get("when_signal", "")) != signal_name:
			continue
		var cond: Dictionary = lnk.get("condition", {}) if lnk.get("condition", null) is Dictionary else {}
		if not cond.is_empty():
			var src_rec: Dictionary = scene_loader.find_record_by_uid(source_uid)
			var src_st: Dictionary = (src_rec.get("capabilities", {}) as Dictionary).get("state", {})
			var ok_c: bool = true
			for ck in cond.keys():
				if src_st.get(ck, null) != cond[ck]:
					ok_c = false
					break
			if not ok_c:
				continue
		var lid: String = String(lnk.get("id", ""))
		var tgt_uid: String = String(lnk.get("target_uid", ""))
		var act_id: String = String(lnk.get("do_action", ""))
		link_pulse_timers[lid] = 1.65
		emit_signal("linkage_fired", lid, source_uid, tgt_uid, signal_name, act_id)
		invoke_asset_action(scene_loader, tgt_uid, act_id, payload, depth + 1)


func sync_all_scene_effectors(scene_loader: ValleySceneLoader) -> void:
	for rec in scene_loader.spawned_records:
		_persist_and_apply_effectors(scene_loader, rec, "none")


func _persist_and_apply_effectors(scene_loader: ValleySceneLoader, rec: Dictionary, pulse_fx: String) -> void:
	var inst: Node3D = rec.get("node", null)
	if not is_instance_valid(inst):
		return
	var data: Dictionary = rec["data"]
	var uid: String = String(data.get("inst_uid", ""))
	var cap: Dictionary = rec.get("capabilities", {})
	var st: Dictionary = cap.get("state", {})
	data["state"] = st.duplicate(true)

	if pulse_fx != "none":
		scene_loader.checkout_record_from_batch(rec)
		var base_sc: Vector3 = Vector3(-1.0 if bool(data.get("mirror_x", false)) else 1.0, 1.0, 1.0)
		inst.scale = base_sc * Vector3(1.07, 0.92, 1.07)
		var tw: Tween = inst.create_tween()
		tw.tween_property(inst, "scale", base_sc, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func() -> void:
			if is_instance_valid(scene_loader) and is_instance_valid(inst):
				scene_loader.checkin_record_to_batch(rec)
		)

	if st.has("powered"):
		var is_on: bool = bool(st.get("powered", true))
		var dim_lv: float = float(st.get("dim_level", 1.0)) if is_on else 0.0
		rec["power_mult"] = dim_lv
		rec["force_day_lit"] = is_on and (dim_lv > 1.02 or pulse_fx == "light")
		scene_loader.refresh_single_record_lights(rec)

	var want_smoke: bool = bool(st.get("smoke_deployed", false))
	var want_beacon: bool = bool(st.get("armed", false))
	var want_notes: bool = bool(st.get("playing", false))
	var want_steam: bool = bool(st.get("active_heat", false)) and _should_show_visible_steam(String(data.get("id", "")), pulse_fx)

	if want_smoke:
		_ensure_fx_bundle(uid, inst, "smoke_screen", float(st.get("radius_m", 2.55)))
	elif want_beacon:
		_ensure_fx_bundle(uid, inst, "beacon_pulse", 1.8)
	elif want_notes:
		_ensure_fx_bundle(uid, inst, "notes", 1.0)
	elif want_steam:
		_ensure_fx_bundle(uid, inst, "steam", 1.0)
	else:
		_remove_fx_bundle(uid)


func _should_show_visible_steam(block_id: String, pulse_fx: String) -> bool:
	if pulse_fx == "steam":
		return true
	return block_id in ["prop_teapot_cups", "prop_espresso_cake_stand", "in_clawfoot_bathtub", "in_stove_castiron"]


func _remove_fx_bundle(uid: String) -> void:
	if _fx_bundles.has(uid):
		var b: Dictionary = _fx_bundles[uid]
		var anc: Node3D = b.get("anchor", null)
		if is_instance_valid(anc):
			anc.queue_free()
		_fx_bundles.erase(uid)


func _build_fx_anchor_tree(tag_uid: String, kind: String, radius_m: float) -> Dictionary:
	var anchor: Node3D = Node3D.new()
	anchor.name = "Fx_" + tag_uid
	fx_root.add_child(anchor)

	var particles: Array[Node3D] = []
	var count: int = 12 if kind == "smoke_screen" else 3
	for i in range(count):
		var fx_m_key: String = "%s|%d|%.2f" % [kind, i, snappedf(radius_m, 0.1)]
		var mesh: ArrayMesh = _fx_mesh_cache.get(fx_m_key, null)
		if mesh == null:
			var ctx: UgcProceduralAssetBuilder.BuildCtx = UgcProceduralAssetBuilder.BuildCtx.new(catalog)

			if kind == "notes":
				var n_rmp: String = "brass_gold" if (i % 2 == 0) else "fabric_coral"
				UgcProceduralAssetBuilder.add_foliage_puff(ctx, Vector3(0.16, 0.12, 0.12), Vector3(-0.05, 0.0, 0.0), n_rmp, "glass", 0, float(i))
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.085, 0.44, 0.085), Vector3(0.07, 0.22, 0.0), n_rmp, 0.01, Vector3.ZERO, "glass", 0)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.09, 0.085), Vector3(0.16, 0.40, 0.0), n_rmp, 0.01, Vector3(0.0, 0.0, -22.0), "glass", 0)
			elif kind == "smoke_screen":
				var sm_rmp: String = "wall_cream" if (i % 3 != 2) else "fabric_cream"
				var pr: float = clampf(radius_m * (0.42 if i == 0 else (0.36 if i < 5 else 0.30)), 0.55, 1.05)
				UgcProceduralAssetBuilder.add_soft_cloud_puff(ctx, Vector3(pr, pr * 0.78, pr), Vector3.ZERO, sm_rmp, "palette", 0, float(i) * 1.63)
			elif kind == "beacon_pulse":
				var bc_rmp: String = "fabric_coral" if (i % 2 == 0) else "brass_gold"
				if i == 0:
					UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.16, 0.16, 0.16), Vector3.ZERO, "fabric_coral", 0.02, Vector3(45.0, 45.0, 0.0), "glass", 0)
				else:
					var ring_r: float = 0.54
					var seg_n: int = 8
					var seg_len: float = 2.0 * ring_r * tan(PI / float(seg_n)) + 0.03
					for si in range(seg_n):
						var ang_r: float = TAU * float(si) / float(seg_n)
						var rp: Vector3 = Vector3(cos(ang_r) * ring_r, 0.0, sin(ang_r) * ring_r)
						var yaw_d: float = -rad_to_deg(ang_r)
						UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.075, 0.055, seg_len), rp, bc_rmp, 0.01, Vector3(0.0, yaw_d, 0.0), "glass", 0)
			else:
				UgcProceduralAssetBuilder.add_soft_cloud_puff(ctx, Vector3(0.17, 0.14, 0.17), Vector3.ZERO, "wall_cream", "palette", 0, float(i) * 1.7)

			mesh = ArrayMesh.new()
			var names: Dictionary = {"palette": "mat_palette", "glass": "mat_glass_emissive", "foliage": "mat_foliage_wind"}
			for sk in ["palette", "glass", "foliage"]:
				if int(ctx.counts[sk]) > 0:
					var st_s: SurfaceTool = ctx.sts[sk]
					var s_i: int = mesh.get_surface_count()
					st_s.commit(mesh)
					var tm: StandardMaterial3D = StandardMaterial3D.new()
					tm.resource_name = String(names[sk])
					mesh.surface_set_material(s_i, tm)
			_fx_mesh_cache[fx_m_key] = mesh

		var p_node: Node3D = Node3D.new()
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p_node.add_child(mi)
		ValleySceneLoader.bind_block_materials_with_catalog(catalog, p_node, "warm", {}, false)
		anchor.add_child(p_node)
		particles.append(p_node)

	if kind == "smoke_screen":
		var occ_sb: StaticBody3D = StaticBody3D.new()
		occ_sb.name = "SmokeVisionOccluder"
		occ_sb.collision_layer = ValleyPhysicsContract.LAYER_VISION_OCCLUDER_DYNAMIC
		occ_sb.collision_mask = 0
		occ_sb.position = Vector3(0.0, 1.05, 0.0)
		occ_sb.set_meta("occluder_id", "smoke_" + tag_uid)
		var cs_o: CollisionShape3D = CollisionShape3D.new()
		var sph_o: SphereShape3D = SphereShape3D.new()
		sph_o.radius = clampf(radius_m, 1.2, 5.0)
		cs_o.shape = sph_o
		occ_sb.add_child(cs_o)
		anchor.add_child(occ_sb)

	return {"anchor": anchor, "nodes": particles, "radius_m": radius_m}


func _ensure_fx_bundle(uid: String, host_inst: Node3D, kind: String, radius_m: float = 2.4) -> void:
	if _fx_bundles.has(uid):
		var cur: Dictionary = _fx_bundles[uid]
		if String(cur.get("kind", "")) == kind and is_instance_valid(cur.get("anchor", null)):
			return
		_remove_fx_bundle(uid)

	var b_id: String = String((host_inst.get_meta("record_ref") as Dictionary)["data"].get("id", ""))
	var top_y: float = 1.15
	if catalog != null and catalog.has_block(b_id):
		top_y = float((catalog.get_block(b_id).get("aabb", {}) as Dictionary).get("top_y", 1.15))

	var built: Dictionary = _build_fx_anchor_tree(uid, kind, radius_m)
	var off_y: float = 0.25 if kind == "smoke_screen" else clampf(top_y + 0.08, 0.38, 2.45)
	var bundle: Dictionary = {
		"kind": kind,
		"anchor": built["anchor"],
		"host": host_inst,
		"base_offset_y": off_y,
		"radius_m": radius_m,
		"nodes": built["nodes"]
	}
	_fx_bundles[uid] = bundle
	_update_single_bundle_transforms(bundle)


func spawn_transient_vfx(vfx_kind: String, world_pos: Vector3, radius_m: float = 2.5, duration_s: float = 10.0, custom_id: String = "") -> Dictionary:
	var vid: String = custom_id if not custom_id.is_empty() else ("vfx_%d_%d" % [_transient_vfx.size() + 1, Time.get_ticks_msec() % 10000])
	for i in range(_transient_vfx.size() - 1, -1, -1):
		if String(_transient_vfx[i].get("id", "")) == vid:
			var old_a: Node3D = _transient_vfx[i].get("anchor", null)
			if is_instance_valid(old_a):
				old_a.queue_free()
			_transient_vfx.remove_at(i)
	var built: Dictionary = _build_fx_anchor_tree(vid, vfx_kind, radius_m)
	var item: Dictionary = {
		"id": vid,
		"kind": vfx_kind,
		"anchor": built["anchor"],
		"world_pos": world_pos,
		"base_offset_y": 0.22 if vfx_kind == "smoke_screen" else 0.45,
		"radius_m": radius_m,
		"ttl": clampf(duration_s, 0.5, 120.0),
		"nodes": built["nodes"]
	}
	_transient_vfx.append(item)
	_update_single_bundle_transforms(item)
	emit_signal("transient_vfx_spawned", vid, vfx_kind, world_pos, radius_m)
	return {"ok": true, "vfx_id": vid, "kind": vfx_kind, "radius_m": radius_m, "ttl": item["ttl"]}


func _update_single_bundle_transforms(b: Dictionary) -> void:
	var anc: Node3D = b.get("anchor", null)
	if not is_instance_valid(anc):
		return
	if b.has("host"):
		var host: Node3D = b.get("host", null)
		if not is_instance_valid(host):
			return
		anc.global_position = host.global_position + Vector3(0.0, float(b["base_offset_y"]), 0.12)
	else:
		var wp: Vector3 = b.get("world_pos", Vector3.ZERO)
		anc.global_position = wp + Vector3(0.0, float(b["base_offset_y"]), 0.0)

	var kind: String = String(b["kind"])
	var ns: Array = b["nodes"]
	if kind == "smoke_screen":
		var rad: float = float(b.get("radius_m", 2.4))
		for i in range(ns.size()):
			var pn_s: Node3D = ns[i]
			if i == 0:
				pn_s.position = Vector3(0.0, 1.18 + sin(_time * 1.3) * 0.07, 0.0)
				pn_s.scale = Vector3.ONE * (1.08 + sin(_time * 1.7) * 0.04)
			elif i < 5:
				var ang_top: float = TAU * float(i - 1) / 4.0 + _time * 0.22 + 0.35
				var r_top: float = rad * 0.30
				pn_s.position = Vector3(cos(ang_top) * r_top, 1.05 + float(i % 2) * 0.22 + sin(_time * 1.6 + float(i)) * 0.06, sin(ang_top) * r_top)
				pn_s.scale = Vector3.ONE * (0.98 + 0.06 * sin(_time * 1.9 + float(i)))
			else:
				var ang_base: float = TAU * float(i - 5) / float(maxi(ns.size() - 5, 1)) - _time * 0.18
				var r_base: float = rad * (0.50 if (i % 2 == 0) else 0.42)
				var py: float = 0.58 + float(i % 3) * 0.16 + sin(_time * 1.8 + float(i)) * 0.06
				pn_s.position = Vector3(cos(ang_base) * r_base, py, sin(ang_base) * r_base)
				pn_s.scale = Vector3.ONE * (0.96 + 0.07 * sin(_time * 2.0 + float(i) * 1.1))
		return

	if kind == "beacon_pulse":
		for i in range(ns.size()):
			var pn_b: Node3D = ns[i]
			if i == 0:
				pn_b.position = Vector3(0.20, 0.32 + sin(_time * 4.8) * 0.05, -0.14)
				pn_b.rotation_degrees.y = fposmod(_time * 110.0, 360.0)
				pn_b.scale = Vector3.ONE * (0.85 + 0.30 * absf(sin(_time * 6.0)))
			else:
				var p_cyc: float = fposmod(_time * 0.78 + float(i) * 0.5, 1.0)
				pn_b.position = Vector3(0.0, -0.52 + p_cyc * 0.12, 0.0)
				var ring_sc: float = lerpf(0.55, 2.15, p_cyc)
				pn_b.scale = Vector3(ring_sc, 1.0, ring_sc)
		return

	for i in range(ns.size()):
		var pn: Node3D = ns[i]
		var cyc: float = fposmod(_time * (0.56 if kind == "notes" else 0.44) + float(i) / float(ns.size()), 1.0)
		var rise_y: float = cyc * (1.35 if kind == "notes" else 0.96)
		var sway_x: float = sin(_time * 2.4 + float(i) * 2.15) * (0.42 if kind == "notes" else 0.22)
		pn.position = Vector3(sway_x, rise_y, sin(cyc * PI) * 0.18)
		var env_sc: float = sin(cyc * PI)
		pn.scale = Vector3.ONE * clampf(env_sc * 1.24, 0.12, 1.06)


func _process(delta: float) -> void:
	if link_pulse_timers.is_empty() and _fx_bundles.is_empty() and _transient_vfx.is_empty():
		return
	_time += delta
	var expired: Array[String] = []
	for lid_k in link_pulse_timers.keys():
		var rem: float = float(link_pulse_timers[lid_k]) - delta
		if rem <= 0.0:
			expired.append(String(lid_k))
		else:
			link_pulse_timers[lid_k] = rem
	for ek in expired:
		link_pulse_timers.erase(ek)

	var dead_uids: Array[String] = []
	for uid_k in _fx_bundles.keys():
		var b: Dictionary = _fx_bundles[uid_k]
		var host: Node3D = b.get("host", null)
		var anc: Node3D = b.get("anchor", null)
		if not is_instance_valid(host) or not is_instance_valid(anc):
			dead_uids.append(String(uid_k))
			continue
		_update_single_bundle_transforms(b)

	for du in dead_uids:
		_remove_fx_bundle(du)

	for ti in range(_transient_vfx.size() - 1, -1, -1):
		var tv: Dictionary = _transient_vfx[ti]
		var rem_t: float = float(tv.get("ttl", 0.0)) - delta
		if rem_t <= 0.0 or not is_instance_valid(tv.get("anchor", null)):
			var ta: Node3D = tv.get("anchor", null)
			if is_instance_valid(ta):
				ta.queue_free()
			_transient_vfx.remove_at(ti)
		else:
			tv["ttl"] = rem_t
			_update_single_bundle_transforms(tv)


func get_active_synergy_auras(scene_loader: ValleySceneLoader) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for rec in scene_loader.spawned_records:
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var uid: String = String((rec["data"] as Dictionary).get("inst_uid", ""))
		var cap: Dictionary = rec.get("capabilities", {})
		var st: Dictionary = cap.get("state", {})
		var auras: Array = cap.get("synergy_auras", [])
		for av in auras:
			if not (av is Dictionary):
				continue
			var ad: Dictionary = av
			var req: Dictionary = ad.get("when_state", {})
			var active_ok: bool = true
			for rk in req.keys():
				if st.get(rk, null) != req[rk]:
					active_ok = false
					break
			if active_ok:
				out.append({
					"source_uid": uid,
					"aura_id": String(ad.get("aura_id", "aura")),
					"label": String(ad.get("label", "协同场")),
					"radius_m": float(ad.get("radius_m", 3.5)),
					"world_pos": inst.global_position
				})
	return out


func export_agent_world_snapshot(scene_loader: ValleySceneLoader, persist_file: bool = true) -> Dictionary:
	var active_auras: Array[Dictionary] = get_active_synergy_auras(scene_loader)
	var assets_out: Array = []
	for rec in scene_loader.spawned_records:
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var d: Dictionary = rec["data"]
		var uid: String = String(d.get("inst_uid", ""))
		var cap: Dictionary = rec.get("capabilities", {})
		var received_auras: Array[String] = []
		for au in active_auras:
			if String(au["source_uid"]) != uid and inst.global_position.distance_to(au["world_pos"]) <= float(au["radius_m"]):
				received_auras.append("%s(from:%s)" % [String(au["aura_id"]), String(au["source_uid"])])
		var bid_cur: String = String(d.get("id", ""))
		var is_ugc_b: bool = scene_loader.catalog != null and scene_loader.catalog.is_ugc_procedural(bid_cur)
		var asset_item: Dictionary = {
			"inst_uid": uid,
			"block_id": bid_cur,
			"is_ugc_procedural": is_ugc_b,
			"pos": [snappedf(inst.global_position.x, 0.01), snappedf(inst.global_position.y, 0.01), snappedf(inst.global_position.z, 0.01)],
			"rot_y": float(d.get("rot_y", 0.0)),
			"aabb": rec.get("aabb", {}),
			"socket_count": (rec.get("dynamic_sockets", []) as Array).size(),
			"collider": rec.get("collider_summary", {}),
			"portal_to": String(d.get("portal_to", "")),
			"tags": cap.get("tags", []),
			"state": cap.get("state", {}),
			"available_actions": cap.get("actions", []),
			"emitted_signals": cap.get("emitted_signals", []),
			"received_synergy_auras": received_auras
		}
		if is_ugc_b:
			asset_item["ugc_seed"] = int(d.get("ugc_seed", 101))
			asset_item["ugc_params"] = (d.get("ugc_params", {}) as Dictionary).duplicate(true) if d.get("ugc_params", null) is Dictionary else {}
		assets_out.append(asset_item)

	var residents_out: Array = []
	for act in scene_loader.resident_actors:
		if is_instance_valid(act):
			residents_out.append({
				"char_id": act.char_id,
				"pos": [snappedf(act.position.x, 0.01), snappedf(act.position.y, 0.01), snappedf(act.position.z, 0.01)],
				"seated": act.is_seated_or_seating(),
				"walking": act.state == ValleyResidentActor.State.WALKING,
				"occupied_socket_uid": act.occupied_socket_uid,
				"equipped_prop": act.equipped_prop_id,
				"active_bubble": act.active_bubble_info.duplicate(true),
				"remaining_waypoints": act.active_nav_waypoints.size()
			})

	var snap: Dictionary = {
		"protocol": "mai_valley_v3_r20_agent_world_snapshot",
		"supported_emotes": ValleyPropForge.list_supported_emotes(),
		"supported_props": ValleyPropForge.list_supported_props(),
		"scene_path": scene_loader.current_scene_path,
		"is_indoor": scene_loader.is_indoor_scene,
		"biome": scene_loader.outdoor_biome,
		"weather": scene_loader.scene_weather,
		"physics_layers": ValleyPhysicsContract.describe_layers(),
		"asset_count": assets_out.size(),
		"resident_count": residents_out.size(),
		"building_count": scene_loader.outdoor_buildings.size(),
		"link_count": asset_links.size(),
		"active_aura_count": active_auras.size(),
		"perf_metrics": scene_loader.get_perf_metrics(),
		"residents": residents_out,
		"buildings": scene_loader.outdoor_buildings.duplicate(true),
		"assets": assets_out,
		"asset_links": asset_links.duplicate(true)
	}
	if persist_file:
		var f: FileAccess = FileAccess.open("user://agent_world_snapshot.json", FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(snap, "  ", false) + "\n")
			f.close()
	return snap


func apply_agent_functional_patch(scene_loader: ValleySceneLoader, patch: Dictionary) -> Dictionary:
	var applied_steps: Array[String] = []

	if patch.get("define_catalog_capabilities", null) is Dictionary:
		var cat_defs: Dictionary = patch["define_catalog_capabilities"]
		for bid_k in cat_defs.keys():
			var bid_s: String = String(bid_k)
			if cat_defs[bid_k] is Dictionary:
				runtime_catalog_overrides[bid_s] = (cat_defs[bid_k] as Dictionary).duplicate(true)
				applied_steps.append("catalog_cap:" + bid_s)

	if patch.get("define_instance_capabilities", null) is Dictionary:
		var inst_defs: Dictionary = patch["define_instance_capabilities"]
		for uid_k in inst_defs.keys():
			var uid_s: String = String(uid_k)
			var rec: Dictionary = scene_loader.find_record_by_uid(uid_s)
			if not rec.is_empty() and inst_defs[uid_k] is Dictionary:
				var c_spec: Dictionary = (inst_defs[uid_k] as Dictionary).duplicate(true)
				(rec["data"] as Dictionary)["custom_capabilities"] = c_spec.duplicate(true)
				var cur_st: Dictionary = ((rec.get("capabilities", {}) as Dictionary).get("state", {}) as Dictionary).duplicate(true)
				rec["capabilities"] = build_instance_capability_profile(String((rec["data"] as Dictionary).get("id", "")), c_spec, cur_st)
				scene_loader.refresh_functional_collider_for_record(rec)
				_persist_and_apply_effectors(scene_loader, rec, "pulse")
				applied_steps.append("inst_cap:" + uid_s)

	if patch.get("add_links", null) is Array:
		var new_ls: Array = patch["add_links"]
		for lv in new_ls:
			if lv is Dictionary:
				var ld: Dictionary = (lv as Dictionary).duplicate(true)
				if not ld.has("id"):
					ld["id"] = "lnk_agent_%d_%d" % [asset_links.size() + 1, Time.get_ticks_msec() % 1000]
				if not ld.has("condition"):
					ld["condition"] = {}
				asset_links.append(ld)
				link_pulse_timers[String(ld["id"])] = 1.8
				applied_steps.append("link:" + String(ld["id"]))

	if patch.get("invoke_actions", null) is Array:
		for iv in patch["invoke_actions"]:
			if iv is Dictionary:
				var idict: Dictionary = iv
				var t_uid: String = String(idict.get("target_uid", ""))
				var act_s: String = String(idict.get("action", ""))
				var args_d: Dictionary = idict.get("args", {}) if idict.get("args", null) is Dictionary else {}
				if invoke_asset_action(scene_loader, t_uid, act_s, args_d, 0):
					applied_steps.append("invoke:%s.%s" % [t_uid, act_s])

	return {
		"ok": true,
		"applied": applied_steps,
		"msg": "Agent 功能与联动热补丁已生效 (%d 项)" % applied_steps.size()
	}
