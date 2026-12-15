extends RefCounted
class_name UgcPrefabManager
## Mai Valley v3 (r16) · SUMMERHOUSE 式多积木/整栋建筑框选成组与「组合预制印章 (Composite Prefab Stamp)」管理器
## 核心职责:
##   1. 统一加载 res://assets/ugc_prefabs/builtin_ugc_prefabs.json 与玩家自制 user://ugc_prefabs/*.json
##   2. 将工作台矩形框选的多件积木（保留自由涂装 custom_remap、程序化参数、自定义功能接口 custom_capabilities、台面绑定 surface_binding 及组内跨资产联动连线 internal_links!）及参数化建筑完整打包为印章
##   3. 生成多物件半透明 3D 组合虚影预览，支持 90° 整组旋转（自动同步旋转建筑朝向与外墙吸附面 front/right/back/left!）
##   4. 一键级联弹入盖章 (自动重映射新实例 inst_uid / surface_binding 并克隆组内联动连线，保持物理刚体非奇异缩放与 MultiMesh 检出!) 并返回单步原子化撤销句柄

var prefabs: Dictionary = {}
var prefab_order: Array[String] = []


func load_all() -> void:
	prefabs.clear()
	prefab_order.clear()
	_ingest_file("res://assets/ugc_prefabs/builtin_ugc_prefabs.json")

	var u_dir: DirAccess = DirAccess.open("user://ugc_prefabs")
	if u_dir != null:
		u_dir.list_dir_begin()
		var fn: String = u_dir.get_next()
		while not fn.is_empty():
			if not u_dir.current_is_dir() and fn.ends_with(".json"):
				_ingest_file("user://ugc_prefabs/" + fn)
			fn = u_dir.get_next()
		u_dir.list_dir_end()


func _ingest_file(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var txt: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed
	if d.has("prefabs") and d["prefabs"] is Array:
		for pv in d["prefabs"]:
			if pv is Dictionary:
				register_prefab(pv as Dictionary, false)
	elif d.has("id") and d.has("blocks"):
		register_prefab(d, false)


func register_prefab(pf: Dictionary, persist_to_user: bool = false) -> String:
	var pid: String = String(pf.get("id", "")).strip_edges()
	if pid.is_empty():
		return ""
	var clean: Dictionary = pf.duplicate(true)
	clean["id"] = pid
	if not clean.has("label"):
		clean["label"] = "印章·" + pid
	if not clean.has("buildings"):
		clean["buildings"] = []
	if not clean.has("blocks"):
		clean["blocks"] = []
	prefabs[pid] = clean
	if not prefab_order.has(pid):
		prefab_order.append(pid)

	if persist_to_user:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://ugc_prefabs"))
		var save_p: String = "user://ugc_prefabs/%s.json" % pid
		var f: FileAccess = FileAccess.open(save_p, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(clean, "  ", false) + "\n")
			f.close()
	return pid


func has_prefab(pid: String) -> bool:
	return prefabs.has(pid)


func get_prefab(pid: String) -> Dictionary:
	return prefabs.get(pid, {})


static func _rotate_xz(off: Vector3, yaw_deg: float) -> Vector3:
	var rad: float = deg_to_rad(yaw_deg)
	var c: float = cos(rad)
	var s: float = sin(rad)
	return Vector3(off.x * c + off.z * s, off.y, -off.x * s + off.z * c)


static func _rotate_face_name(face: String, yaw_deg: float) -> String:
	if face.is_empty():
		return ""
	var ring: Array[String] = ["front", "right", "back", "left"]
	var idx: int = ring.find(face)
	if idx < 0:
		return face
	var steps: int = posmod(int(round(yaw_deg / 90.0)), 4)
	return ring[(idx + steps) % 4]


static func _sort_blocks_hosts_first(blks: Array) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var key_to_idx: Dictionary = {}
	for ev in blks:
		if ev is Dictionary:
			var idx: int = items.size()
			var d: Dictionary = ev as Dictionary
			items.append(d)
			var lu: String = String(d.get("local_uid", ""))
			if not lu.is_empty():
				key_to_idx[lu] = idx
			var iu: String = String(d.get("inst_uid", ""))
			if not iu.is_empty():
				key_to_idx[iu] = idx

	var count: int = items.size()
	var state: PackedByteArray = PackedByteArray()
	state.resize(count)
	var ordered: Array[Dictionary] = []
	for i in range(count):
		if state[i] == 0:
			_visit_block_topo(i, items, key_to_idx, state, ordered)
	return ordered


static func _visit_block_topo(
	idx: int,
	items: Array[Dictionary],
	key_to_idx: Dictionary,
	state: PackedByteArray,
	ordered: Array[Dictionary]
) -> void:
	state[idx] = 1
	var d: Dictionary = items[idx]
	if d.get("surface_binding") is Dictionary:
		var sb: Dictionary = d["surface_binding"] as Dictionary
		var host_k: String = String(sb.get("host_local_uid", sb.get("host_uid", "")))
		if not host_k.is_empty() and key_to_idx.has(host_k):
			var h_idx: int = int(key_to_idx[host_k])
			if h_idx != idx and state[h_idx] == 0:
				_visit_block_topo(h_idx, items, key_to_idx, state, ordered)
	state[idx] = 2
	ordered.append(d)


func build_prefab_ghost_node(catalog: ValleyCatalog, pid: String) -> Node3D:
	if not has_prefab(pid):
		return null
	var pf: Dictionary = prefabs[pid]
	var root: Node3D = Node3D.new()
	root.name = "PrefabGhost_" + pid

	var bldgs: Array = pf.get("buildings", [])
	for bv in bldgs:
		if bv is Dictionary:
			var bd: Dictionary = (bv as Dictionary).duplicate(true)
			var off_b: Array = bd.get("offset", [0.0, 0.0, 0.0])
			bd["id"] = String(bd.get("local_id", "ghost_b"))
			bd["pos"] = [float(off_b[0]), float(off_b[1]), float(off_b[2])]
			bd["rot_y"] = float(bd.get("rot_y", 0.0))
			var bn: Node3D = OutdoorBuildingBuilder.build_building_node(bd, catalog, true)
			root.add_child(bn)

	var blks: Array = pf.get("blocks", [])
	for ev in blks:
		if not (ev is Dictionary):
			continue
		var ed: Dictionary = ev
		var bid: String = String(ed.get("id", ""))
		if not catalog.has_block(bid):
			continue
		var b_meta: Dictionary = catalog.get_block(bid)
		var var_name: String = String(ed.get("variant", "default"))
		var custom_rm: Dictionary = ed.get("custom_remap", {}) if ed.get("custom_remap", null) is Dictionary else {}
		var eff_remap: Dictionary = catalog.resolve_effective_remap(bid, var_name, custom_rm)
		var sub_node: Node3D = null

		if catalog.is_ugc_procedural(bid):
			var u_seed: int = int(ed.get("ugc_seed", int(b_meta.get("default_seed", 101))))
			var u_params: Dictionary = ed.get("ugc_params", {}) if ed.get("ugc_params", null) is Dictionary else {}
			var pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, b_meta, u_seed, u_params, eff_remap, true)
			sub_node = pkg["node"]
		elif catalog.is_palette_mesh(bid):
			var pm_mesh: ArrayMesh = catalog.get_palette_array_mesh(bid)
			if pm_mesh != null:
				var g_mode_pm: String = String(b_meta.get("glass_mode", "warm"))
				sub_node = ValleyPaletteMesh.instantiate_palette_mesh_node(catalog, pm_mesh, g_mode_pm, eff_remap, true)
		else:
			var packed: PackedScene = load("res://assets/blocks/%s.glb" % bid)
			if packed != null:
				sub_node = packed.instantiate()
				var g_mode: String = String(b_meta.get("glass_mode", "warm"))
				ValleySceneLoader.bind_block_materials_with_catalog(catalog, sub_node, g_mode, eff_remap, true)

		if sub_node != null:
			var off_a: Array = ed.get("offset", [0.0, 0.0, 0.0])
			sub_node.position = Vector3(float(off_a[0]), float(off_a[1]), float(off_a[2]))
			sub_node.rotation_degrees.y = float(ed.get("rot_y", 0.0))
			if bool(ed.get("mirror_x", false)):
				sub_node.scale.x = -1.0
			root.add_child(sub_node)

	return root


func stamp_prefab_into_scene(
	scene_loader: ValleySceneLoader,
	pid: String,
	world_origin: Vector3,
	stamp_yaw_deg: float,
	play_pop_tween: bool = true
) -> Dictionary:
	if not has_prefab(pid):
		return {}
	var pf: Dictionary = prefabs[pid]
	var spawned_nodes: Array[Node3D] = []
	var spawned_bldg_ids: Array[String] = []
	var bldg_id_map: Dictionary = {}
	var local_uid_map: Dictionary = {}

	if not scene_loader.is_indoor_scene:
		var bldgs: Array = pf.get("buildings", [])
		for bv in bldgs:
			if not (bv is Dictionary):
				continue
			var bd: Dictionary = (bv as Dictionary).duplicate(true)
			var local_id: String = String(bd.get("local_id", "b0"))
			var off_b: Array = bd.get("offset", [0.0, 0.0, 0.0])
			var rot_off_b: Vector3 = _rotate_xz(Vector3(float(off_b[0]), float(off_b[1]), float(off_b[2])), stamp_yaw_deg)
			var new_bid: String = "bldg_stamp_%d_%d" % [Time.get_ticks_msec() % 10000, scene_loader.outdoor_buildings.size() + 1]
			bldg_id_map[local_id] = new_bid

			var new_b_spec: Dictionary = bd.duplicate(true)
			new_b_spec.erase("local_id")
			new_b_spec.erase("offset")
			new_b_spec["id"] = new_bid
			new_b_spec["pos"] = [
				snappedf(world_origin.x + rot_off_b.x, 0.01),
				snappedf(world_origin.y + rot_off_b.y, 0.01),
				snappedf(world_origin.z + rot_off_b.z, 0.01)
			]
			new_b_spec["rot_y"] = fposmod(float(bd.get("rot_y", 0.0)) + stamp_yaw_deg, 360.0)
			if not new_b_spec.has("width_m"):
				new_b_spec["width_m"] = 4.6
			if not new_b_spec.has("depth_m"):
				new_b_spec["depth_m"] = 3.6
			if not new_b_spec.has("floors"):
				new_b_spec["floors"] = 1
			if not new_b_spec.has("floor_height_m"):
				new_b_spec["floor_height_m"] = 3.35
			if not new_b_spec.has("plinth_height_m"):
				new_b_spec["plinth_height_m"] = 0.52
			if not new_b_spec.has("roof_type"):
				new_b_spec["roof_type"] = "gable"
			if not new_b_spec.has("roof_height_m"):
				new_b_spec["roof_height_m"] = 1.95
			if not new_b_spec.has("theme"):
				new_b_spec["theme"] = "timber_cream"
			if not new_b_spec.has("jetty_2f"):
				new_b_spec["jetty_2f"] = false

			scene_loader.outdoor_buildings.append(new_b_spec)
			scene_loader.selected_bldg_id = new_bid
			spawned_bldg_ids.append(new_bid)
		if not spawned_bldg_ids.is_empty():
			scene_loader._rebuild_all_outdoor_buildings()

	var ordered_blks: Array[Dictionary] = _sort_blocks_hosts_first(pf.get("blocks", []))
	var delay_s: float = 0.0
	for ed_src in ordered_blks:
		var ed: Dictionary = ed_src.duplicate(true)
		var local_uid: String = String(ed.get("local_uid", ""))
		var orig_inst_uid: String = String(ed.get("inst_uid", ""))
		var off_a: Array = ed.get("offset", [0.0, 0.0, 0.0])
		var rot_off: Vector3 = _rotate_xz(Vector3(float(off_a[0]), float(off_a[1]), float(off_a[2])), stamp_yaw_deg)
		var entry: Dictionary = ed.duplicate(true)
		entry.erase("offset")
		entry.erase("local_uid")
		entry.erase("inst_uid")
		entry["pos"] = [
			snappedf(world_origin.x + rot_off.x, 0.001),
			snappedf(world_origin.y + rot_off.y, 0.001),
			snappedf(world_origin.z + rot_off.z, 0.001)
		]
		entry["rot_y"] = fposmod(float(ed.get("rot_y", 0.0)) + stamp_yaw_deg, 360.0)
		var orig_ab: String = String(ed.get("attached_bldg", ""))
		if not orig_ab.is_empty() and bldg_id_map.has(orig_ab):
			entry["attached_bldg"] = String(bldg_id_map[orig_ab])
			entry["attached_face"] = _rotate_face_name(String(ed.get("attached_face", "front")), stamp_yaw_deg)
		else:
			entry.erase("attached_bldg")
			entry.erase("attached_face")

		if ed.get("surface_binding") is Dictionary:
			var raw_sb: Dictionary = (ed["surface_binding"] as Dictionary).duplicate(true)
			var ref_host_key: String = String(raw_sb.get("host_local_uid", raw_sb.get("host_uid", "")))
			if not ref_host_key.is_empty() and local_uid_map.has(ref_host_key):
				var new_host_uid: String = String(local_uid_map[ref_host_key])
				raw_sb.erase("host_local_uid")
				raw_sb["host_uid"] = new_host_uid
				entry["surface_binding"] = raw_sb
				var host_rec: Dictionary = scene_loader.find_record_by_uid(new_host_uid)
				if not host_rec.is_empty():
					var pl: Dictionary = scene_loader._bound_plane(host_rec, raw_sb)
					if not pl.is_empty():
						var pose: Dictionary = ValleySceneLoader.surface_pose(host_rec, raw_sb, pl)
						var p_vec: Vector3 = pose["pos"]
						entry["pos"] = [
							snappedf(p_vec.x, 0.001),
							snappedf(p_vec.y, 0.001),
							snappedf(p_vec.z, 0.001)
						]
						entry["rot_y"] = float(pose["rot_y"])
						entry["mirror_x"] = bool(pose["mirror_x"])
			else:
				entry.erase("surface_binding")

		var n: Node3D = scene_loader.spawn_block_from_entry(entry, false)
		if n != null:
			var rec: Dictionary = n.get_meta("record_ref") as Dictionary if n.has_meta("record_ref") else {}
			if not rec.is_empty():
				var new_u: String = String((rec["data"] as Dictionary).get("inst_uid", ""))
				if not new_u.is_empty():
					if not local_uid.is_empty():
						local_uid_map[local_uid] = new_u
					if not orig_inst_uid.is_empty():
						local_uid_map[orig_inst_uid] = new_u
			spawned_nodes.append(n)
			if play_pop_tween and scene_loader.is_inside_tree():
				_play_safe_stamp_pop_in(scene_loader, n, rec, delay_s)
				delay_s += 0.032

	# 3. 同步重映射并克隆该复合预制件内部自带的所有跨资产事件联动边!
	if scene_loader.capability_bus != null and pf.has("internal_links") and pf["internal_links"] is Array:
		for lv in pf["internal_links"]:
			if lv is Dictionary:
				var ld: Dictionary = lv
				var ls: String = String(ld.get("source_local_uid", ""))
				var lt: String = String(ld.get("target_local_uid", ""))
				if local_uid_map.has(ls) and local_uid_map.has(lt):
					scene_loader.capability_bus.asset_links.append({
						"id": "lnk_pf_%d_%d" % [scene_loader.capability_bus.asset_links.size() + 1, Time.get_ticks_msec() % 1000],
						"label": String(ld.get("label", "")),
						"source_uid": String(local_uid_map[ls]),
						"when_signal": String(ld.get("when_signal", "on_interacted")),
						"condition": (ld.get("condition", {}) as Dictionary).duplicate(true),
						"target_uid": String(local_uid_map[lt]),
						"do_action": String(ld.get("do_action", "toggle_power"))
					})

	scene_loader.emit_signal("structure_changed")
	return {
		"op": "stamp_prefab",
		"nodes": spawned_nodes,
		"bldg_ids": spawned_bldg_ids
	}


static func _play_safe_stamp_pop_in(scene_loader: ValleySceneLoader, inst: Node3D, rec: Dictionary, delay_s: float) -> void:
	if not is_instance_valid(inst) or not inst.is_inside_tree():
		return
	if not rec.is_empty():
		scene_loader.checkout_record_from_batch(rec)
		rec["_mm_checked_out"] = true
	var originals: Dictionary = {}
	for child in inst.get_children():
		if child is Node3D and not (child is CollisionObject3D or child is Light3D):
			if child is MeshInstance3D or not child.find_children("*", "MeshInstance3D", true, false).is_empty():
				originals[child] = (child as Node3D).transform
	var start_scale: Vector3 = Vector3.ONE * 0.05
	if not originals.is_empty():
		ValleySceneLoader._settle_visuals(start_scale, originals)
		var tw: Tween = inst.create_tween()
		inst.set_meta("settle_tween", tw)
		inst.set_meta("settle_visuals", originals)
		if delay_s > 0.0:
			tw.tween_interval(delay_s)
		tw.tween_method(ValleySceneLoader._settle_visuals.bind(originals), start_scale, Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var inst_wr: WeakRef = weakref(inst)
		var loader_wr: WeakRef = weakref(scene_loader)
		tw.finished.connect(func() -> void:
			var n_cb: Node3D = inst_wr.get_ref() as Node3D
			var sl_cb: ValleySceneLoader = loader_wr.get_ref() as ValleySceneLoader
			if n_cb != null and is_instance_valid(n_cb):
				ValleySceneLoader._settle_visuals(Vector3.ONE, originals)
				if n_cb.has_meta("settle_tween"):
					n_cb.remove_meta("settle_tween")
				if n_cb.has_meta("settle_visuals"):
					n_cb.remove_meta("settle_visuals")
				if sl_cb != null and is_instance_valid(sl_cb) and n_cb.has_meta("record_ref"):
					sl_cb.checkin_record_to_batch(n_cb.get_meta("record_ref") as Dictionary)
		)
	elif not rec.is_empty():
		scene_loader.checkin_record_to_batch(rec)


func capture_selection_as_prefab(
	scene_loader: ValleySceneLoader,
	selected_nodes: Array[Node3D],
	selected_bldg_ids: Array[String],
	custom_label: String = ""
) -> String:
	if selected_nodes.is_empty() and selected_bldg_ids.is_empty():
		return ""

	var pts: Array[Vector3] = []
	var min_y: float = 9999.0
	for bid in selected_bldg_ids:
		for b_spec in scene_loader.outdoor_buildings:
			if String(b_spec.get("id", "")) == bid:
				var bp: Array = b_spec.get("pos", [0.0, 0.0, 0.0])
				var pv: Vector3 = Vector3(float(bp[0]), float(bp[1]), float(bp[2]))
				pts.append(pv)
				min_y = minf(min_y, pv.y)
	for n in selected_nodes:
		if is_instance_valid(n):
			pts.append(n.position)
			min_y = minf(min_y, n.position.y)

	if pts.is_empty():
		return ""
	var sum_xz: Vector2 = Vector2.ZERO
	for p in pts:
		sum_xz += Vector2(p.x, p.z)
	var center_xz: Vector2 = sum_xz / float(pts.size())
	var anchor: Vector3 = Vector3(snappedf(center_xz.x, 0.05), snappedf(min_y, 0.01), snappedf(center_xz.y, 0.05))

	var bldg_local_map: Dictionary = {}
	var out_bldgs: Array = []
	var b_idx: int = 0
	for bid in selected_bldg_ids:
		for b_spec in scene_loader.outdoor_buildings:
			if String(b_spec.get("id", "")) == bid:
				var loc_id: String = "b%d" % b_idx
				b_idx += 1
				bldg_local_map[bid] = loc_id
				var bc: Dictionary = b_spec.duplicate(true)
				var bp: Array = bc.get("pos", [0.0, 0.0, 0.0])
				bc.erase("id")
				bc.erase("pos")
				bc["local_id"] = loc_id
				bc["rot_y"] = float(b_spec.get("rot_y", 0.0))
				bc["offset"] = [
					snappedf(float(bp[0]) - anchor.x, 0.001),
					snappedf(float(bp[1]) - anchor.y, 0.001),
					snappedf(float(bp[2]) - anchor.z, 0.001)
				]
				out_bldgs.append(bc)

	var valid_records: Array[Dictionary] = []
	var captured_uid_to_local: Dictionary = {}
	var u_seq: int = 0
	for n in selected_nodes:
		if not is_instance_valid(n) or not n.has_meta("record_ref"):
			continue
		var rec: Dictionary = n.get_meta("record_ref") as Dictionary
		var d_orig: Dictionary = rec.get("data", {})
		var orig_uid: String = String(d_orig.get("inst_uid", ""))
		var loc_u: String = "item_%d" % u_seq
		u_seq += 1
		if not orig_uid.is_empty():
			captured_uid_to_local[orig_uid] = loc_u
		valid_records.append({"rec": rec, "local_uid": loc_u})

	var out_blocks: Array = []
	for item_pair in valid_records:
		var rec: Dictionary = item_pair["rec"]
		var loc_u: String = String(item_pair["local_uid"])
		var d: Dictionary = (rec["data"] as Dictionary).duplicate(true)
		var pos_a: Array = d.get("pos", [0.0, 0.0, 0.0])
		d.erase("pos")
		d.erase("portal_to")
		d.erase("inst_uid")
		d["local_uid"] = loc_u
		d["offset"] = [
			snappedf(float(pos_a[0]) - anchor.x, 0.001),
			snappedf(float(pos_a[1]) - anchor.y, 0.001),
			snappedf(float(pos_a[2]) - anchor.z, 0.001)
		]
		var ab: String = String(d.get("attached_bldg", ""))
		if not ab.is_empty() and bldg_local_map.has(ab):
			d["attached_bldg"] = String(bldg_local_map[ab])
		else:
			d.erase("attached_bldg")
			d.erase("attached_face")

		if d.get("surface_binding") is Dictionary:
			var sb: Dictionary = (d["surface_binding"] as Dictionary).duplicate(true)
			var orig_host_uid: String = String(sb.get("host_local_uid", sb.get("host_uid", "")))
			if not orig_host_uid.is_empty() and captured_uid_to_local.has(orig_host_uid):
				sb["host_local_uid"] = String(captured_uid_to_local[orig_host_uid])
				sb.erase("host_uid")
				d["surface_binding"] = sb
			else:
				d.erase("surface_binding")
		out_blocks.append(d)

	var internal_links: Array = []
	if scene_loader.capability_bus != null:
		for lnk in scene_loader.capability_bus.asset_links:
			var su: String = String(lnk.get("source_uid", ""))
			var tu: String = String(lnk.get("target_uid", ""))
			if captured_uid_to_local.has(su) and captured_uid_to_local.has(tu):
				internal_links.append({
					"label": String(lnk.get("label", "")),
					"source_local_uid": String(captured_uid_to_local[su]),
					"when_signal": String(lnk.get("when_signal", "on_interacted")),
					"condition": (lnk.get("condition", {}) as Dictionary).duplicate(true),
					"target_local_uid": String(captured_uid_to_local[tu]),
					"do_action": String(lnk.get("do_action", "toggle_power"))
				})

	var u_idx: int = 1
	while prefabs.has("prefab_user_%d" % u_idx):
		u_idx += 1
	var new_pid: String = "prefab_user_%d" % u_idx
	var lbl: String = custom_label if not custom_label.is_empty() else ("自制印章#%d(%d件)" % [u_idx, out_blocks.size() + out_bldgs.size()])
	var payload: Dictionary = {
		"id": new_pid,
		"label": lbl,
		"env": "indoor" if scene_loader.is_indoor_scene else "outdoor",
		"buildings": out_bldgs,
		"blocks": out_blocks
	}
	if not internal_links.is_empty():
		payload["internal_links"] = internal_links
	return register_prefab(payload, true)
