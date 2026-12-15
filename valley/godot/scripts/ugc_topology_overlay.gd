extends Control
class_name UgcTopologyOverlay
## Mai Valley v3 (r18) · 工作台 `[~]连线拓扑` 可视化接线图、3D 多层自动寻路网格热力层、复合碰撞体积线框投影、LOS 射线与门洞拓扑检视覆盖层
## 注意: 仅在 Tab 工作台开启且激活 `[~]连线拓扑` 模式时显示，平时浏览态 100% 隐藏零 UI!

var scene_loader: ValleySceneLoader
var capability_bus: ValleyCapabilityBus
var world_topology: ValleyWorldTopology
var nav_graph: ValleyNavGraph3D = null
var pixel_cam: Camera3D
var pixel_font: Font

var pending_source_uid: String = ""
var hovered_uid: String = ""
var cursor_screen_pos: Vector2 = Vector2.ZERO
var show_collision_wireframes: bool = false
var show_nav_graph: bool = false
var debug_los_rays: Array[Dictionary] = []
var debug_nav_paths: Array[Dictionary] = []

const VP_W: float = 442.0
const VP_H: float = 278.0


func setup(
	p_loader: ValleySceneLoader,
	p_bus: ValleyCapabilityBus,
	p_topo: ValleyWorldTopology,
	p_cam: Camera3D,
	p_font: Font
) -> void:
	scene_loader = p_loader
	capability_bus = p_bus
	world_topology = p_topo
	pixel_cam = p_cam
	pixel_font = p_font
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func world_to_screen(world_p: Vector3) -> Vector2:
	if pixel_cam == null:
		return Vector2.ZERO
	var vp_pt: Vector2 = pixel_cam.unproject_position(world_p)
	var wb := get_parent()
	var game := wb.get_parent() if wb != null else null
	if game != null and game.has_method("sub_vp_to_screen"):
		return game.call("sub_vp_to_screen", vp_pt)
	var win_sz: Vector2 = get_viewport_rect().size
	var vp := pixel_cam.get_viewport()
	var vp_sz: Vector2 = Vector2(vp.get_visible_rect().size) if vp != null else Vector2(VP_W, VP_H)
	return Vector2((vp_pt.x / maxf(vp_sz.x, 1.0)) * win_sz.x, (vp_pt.y / maxf(vp_sz.y, 1.0)) * win_sz.y)


func _get_node_screen_anchor(rec: Dictionary) -> Vector2:
	var inst: Node3D = rec.get("node", null)
	if not is_instance_valid(inst):
		return Vector2(-999, -999)
	var bid: String = String((rec["data"] as Dictionary).get("id", ""))
	var top_y: float = 1.35
	if scene_loader != null and scene_loader.catalog != null and scene_loader.catalog.has_block(bid):
		top_y = clampf(float((scene_loader.catalog.get_block(bid).get("aabb", {}) as Dictionary).get("top_y", 1.35)), 0.55, 2.85)
	return world_to_screen(inst.global_position + Vector3(0.0, top_y * 0.72, 0.15))


func _draw_box_shape_3d_wireframe(xf: Transform3D, size: Vector3, col: Color, width: float = 1.6) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var corners_local: Array[Vector3] = [
		Vector3(-hx, -hy, -hz),
		Vector3( hx, -hy, -hz),
		Vector3( hx, -hy,  hz),
		Vector3(-hx, -hy,  hz),
		Vector3(-hx,  hy, -hz),
		Vector3( hx,  hy, -hz),
		Vector3( hx,  hy,  hz),
		Vector3(-hx,  hy,  hz)
	]
	var pts: Array[Vector2] = []
	for c in corners_local:
		pts.append(world_to_screen(xf * c))
	var edges: Array = [
		[0, 1], [1, 2], [2, 3], [3, 0],
		[4, 5], [5, 6], [6, 7], [7, 4],
		[0, 4], [1, 5], [2, 6], [3, 7]
	]
	for e in edges:
		draw_line(pts[int(e[0])], pts[int(e[1])], col, width)


func _draw_sphere_shape_3d_wireframe(center: Vector3, radius: float, col: Color, width: float = 2.2) -> void:
	var segs: int = 28
	for ring_idx in range(3):
		for i in range(0, segs, 2):
			var a0: float = TAU * float(i) / float(segs)
			var a1: float = TAU * float(i + 1) / float(segs)
			var p0: Vector3
			var p1: Vector3
			if ring_idx == 0:
				p0 = center + Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
				p1 = center + Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
			elif ring_idx == 1:
				p0 = center + Vector3(cos(a0) * radius, sin(a0) * radius, 0.0)
				p1 = center + Vector3(cos(a1) * radius, sin(a1) * radius, 0.0)
			else:
				p0 = center + Vector3(0.0, sin(a0) * radius, cos(a0) * radius)
				p1 = center + Vector3(0.0, sin(a1) * radius, cos(a1) * radius)
			draw_line(world_to_screen(p0), world_to_screen(p1), col, width)


func _draw_collision_bodies_recursive(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	if root is StaticBody3D:
		var sb: StaticBody3D = root as StaticBody3D
		var lay: int = sb.collision_layer
		for ch in sb.get_children():
			if ch is CollisionShape3D:
				var cs: CollisionShape3D = ch as CollisionShape3D
				if cs.disabled or cs.shape == null:
					continue
				if cs.shape is SphereShape3D and (lay & ValleyPhysicsContract.LAYER_VISION_OCCLUDER_DYNAMIC) != 0:
					var sph: SphereShape3D = cs.shape as SphereShape3D
					_draw_sphere_shape_3d_wireframe(cs.global_position, sph.radius, Color("#FFB84DF0"), 2.4)
				elif cs.shape is BoxShape3D:
					var bx: BoxShape3D = cs.shape as BoxShape3D
					var col_w: Color = Color("#5CE1E6C8")
					var lw: float = 1.6
					if (lay & ValleyPhysicsContract.LAYER_WALKABLE_SURFACE) != 0 and (lay & ValleyPhysicsContract.LAYER_WORLD_SOLID) != 0:
						col_w = Color("#6FF7A8DD") # 阶梯可攀爬战术掩体 (Layer 1 | 4)
						lw = 1.85
					elif (lay & ValleyPhysicsContract.LAYER_WORLD_SOLID) != 0:
						col_w = Color("#5CE1E6C8") # 实体阻挡/中空拱门翼墙/双扇门页 (Layer 1)
					elif (lay & ValleyPhysicsContract.LAYER_PASSABLE_DECOR) != 0:
						col_w = Color("#B5C4FF80") # 可通行地面包点喷漆/地毯 (Layer 8)
						lw = 1.2
					else:
						continue
					_draw_box_shape_3d_wireframe(cs.global_transform, bx.size, col_w, lw)
	for sub in root.get_children():
		_draw_collision_bodies_recursive(sub)


func _draw_nav_graph_overlay(placed_rects: Array[Rect2]) -> void:
	if nav_graph == null or not nav_graph.is_baked or nav_graph.walkable_count == 0:
		return

	var win_sz: Vector2 = get_viewport_rect().size
	var cols_n: int = nav_graph.cols
	var rows_n: int = nav_graph.rows

	# 1. 绘制分层可行走采样点与跨高差坡道攀爬连边 (高密度下做优雅隔点抽稀让画面通透清爽，跨层攀爬边 100% 绘制!)
	for iz in range(rows_n):
		var row_off: int = iz * cols_n
		for ix in range(cols_n):
			var idx: int = row_off + ix
			if nav_graph.walkable[idx] == 0:
				continue
			var wp: Vector3 = nav_graph.index_to_world(idx) + Vector3(0.0, 0.04, 0.0)
			var sp: Vector2 = world_to_screen(wp)
			if sp.x < -20.0 or sp.x > win_sz.x + 20.0 or sp.y < 60.0 or sp.y > win_sz.y - 80.0:
				continue

			var mask_b: int = nav_graph.neighbor_mask[idx]
			var has_climb_edge: bool = false
			for d_i in [0, 2, 4, 5]:
				if (mask_b & (1 << d_i)) == 0:
					continue
				var dv: Vector2i = ValleyNavGraph3D.DIRS_8[d_i]
				var n_idx: int = (iz + dv.y) * cols_n + (ix + dv.x)
				var dy: float = absf(nav_graph.heights_y[n_idx] - nav_graph.heights_y[idx])
				if dy > 0.09:
					has_climb_edge = true
					var np: Vector3 = nav_graph.index_to_world(n_idx) + Vector3(0.0, 0.04, 0.0)
					draw_line(sp, world_to_screen(np), Color("#FFCF6EE6"), 2.2)
				elif (ix % 2 == 0 and iz % 2 == 0) and (d_i == 0 or d_i == 2):
					var np_flat: Vector3 = nav_graph.index_to_world(n_idx) + Vector3(0.0, 0.04, 0.0)
					draw_line(sp, world_to_screen(np_flat), Color("#68E8C842"), 1.1)

			if has_climb_edge or (ix % 2 == 0 and iz % 2 == 0):
				var y_h: float = nav_graph.heights_y[idx]
				var dot_c: Color = Color("#6CE6C6B0") if y_h < 0.45 else (Color("#FFD67AB8") if y_h < 1.50 else Color("#FF9C7DC4"))
				draw_circle(sp, 2.4 if has_climb_edge else 1.8, dot_c)

	# 2. 绘制所有活跃角色或外部测试注入的 3D A* 寻路轨迹折线与航点菱形标
	var path_entries: Array[Dictionary] = debug_nav_paths.duplicate(true)
	if path_entries.is_empty() and scene_loader != null:
		var palette_cols: Array[Color] = [Color("#7CFC9A"), Color("#FFD275"), Color("#8CE0FF"), Color("#FF9E8A")]
		for ai in range(scene_loader.resident_actors.size()):
			var act: ValleyResidentActor = scene_loader.resident_actors[ai]
			if is_instance_valid(act):
				var poly: Array[Vector3] = act.get_remaining_nav_polyline()
				if poly.size() >= 2:
					path_entries.append({
						"label": "A*路径: " + act.char_id,
						"color": palette_cols[ai % palette_cols.size()],
						"points": poly
					})

	for pe in path_entries:
		var pts_v3: Array = pe.get("points", [])
		if pts_v3.size() < 2:
			continue
		var c_line: Color = pe.get("color", Color("#7CFC9A"))
		var prev_s: Vector2 = world_to_screen((pts_v3[0] as Vector3) + Vector3(0.0, 0.08, 0.0))
		draw_circle(prev_s, 4.5, Color("#FFF8E6"))
		for pi in range(1, pts_v3.size()):
			var cur_v3: Vector3 = (pts_v3[pi] as Vector3) + Vector3(0.0, 0.08, 0.0)
			var cur_s: Vector2 = world_to_screen(cur_v3)
			draw_line(prev_s, cur_s, Color("#261918D8"), 5.0)
			draw_line(prev_s, cur_s, c_line, 2.8)
			draw_circle(cur_s, 3.6, c_line)
			prev_s = cur_s
		var goal_s: Vector2 = prev_s
		draw_arc(goal_s, 8.0, 0.0, TAU, 20, c_line, 2.2)

		var lbl_p: String = String(pe.get("label", ""))
		if not lbl_p.is_empty():
			var mid_v3: Vector3 = pts_v3[mini(pts_v3.size() - 1, maxi(1, pts_v3.size() / 2))]
			var r_nav: Rect2 = _compute_deconflicted_pill_rect(world_to_screen(mid_v3 + Vector3(0.0, 0.35, 0.0)), lbl_p, placed_rects)
			placed_rects.append(r_nav)
			_draw_pill_at_rect(r_nav, lbl_p, Color("#1D352AF2"), c_line, Color("#F4FFF7"))


func _draw() -> void:
	if not visible or scene_loader == null or capability_bus == null:
		return

	var placed_rects: Array[Rect2] = []

	# 0A. 若开启 `[寻路网:开]`，实时投影 3D 多层可行走网格、跨层坡道攀爬边与角色 A* 轨迹!
	if show_nav_graph:
		_draw_nav_graph_overlay(placed_rects)

	# 0B. 若开启 `[碰撞盒:开]` 实时 3D 物理碰撞体积透视层，直接从活跃 World3D 提取所有复合 BoxShape3D / 烟雾 SphereShape3D 投影绘制!
	if show_collision_wireframes:
		if scene_loader.buildings_root != null:
			_draw_collision_bodies_recursive(scene_loader.buildings_root)
		if scene_loader.blocks_root != null:
			_draw_collision_bodies_recursive(scene_loader.blocks_root)
		if capability_bus.fx_root != null:
			_draw_collision_bodies_recursive(capability_bus.fx_root)

		for ray_d in debug_los_rays:
			var rf: Vector3 = ray_d.get("from", Vector3.ZERO)
			var rt: Vector3 = ray_d.get("to", Vector3.ZERO)
			var is_clr: bool = bool(ray_d.get("clear", true))
			var p_f: Vector2 = world_to_screen(rf)
			var p_t: Vector2 = world_to_screen(rt if is_clr else ray_d.get("hit_pos", rt))
			var c_ray: Color = Color("#7CFC9AF2") if is_clr else Color("#FF6B5BF5")
			draw_line(p_f, p_t, c_ray, 2.8)
			draw_circle(p_f, 4.0, Color("#FFF8E6"))
			if is_clr:
				draw_circle(p_t, 4.5, Color("#7CFC9A"))
			else:
				var hp: Vector2 = p_t
				draw_line(hp + Vector2(-7, -7), hp + Vector2(7, 7), Color("#FF5B4D"), 2.8)
				draw_line(hp + Vector2(-7, 7), hp + Vector2(7, -7), Color("#FF5B4D"), 2.8)
				var p_rem: Vector2 = world_to_screen(rt)
				draw_line(hp, p_rem, Color("#FF6B5B55"), 1.6)

	# 1. 绘制高阶核心空间协同场 (器乐共鸣场 / 战术包点警戒场 / 封烟遮蔽场 / Agent 自定义协同场)
	var auras: Array[Dictionary] = capability_bus.get_active_synergy_auras(scene_loader)
	for au in auras:
		var aid: String = String(au["aura_id"])
		if aid == "warm_light_pool":
			continue
		var wp: Vector3 = au["world_pos"]
		var rad: float = clampf(float(au["radius_m"]), 1.5, 3.8)
		var segs: int = 32
		var col_a: Color = Color("#FFE58F99") if aid == "melody_harmony" else (Color("#FF7A5ECC") if aid == "tactical_alert_zone" else (Color("#FF9E7DAA") if aid == "celestial_focus" else Color("#98CFC888")))
		for si in range(0, segs, 2):
			var a0: float = TAU * float(si) / float(segs)
			var a1: float = TAU * float(si + 1) / float(segs)
			var p0: Vector2 = world_to_screen(wp + Vector3(cos(a0) * rad, 0.06, sin(a0) * rad))
			var p1: Vector2 = world_to_screen(wp + Vector3(cos(a1) * rad, 0.06, sin(a1) * rad))
			draw_line(p0, p1, col_a, 2.2)

	# 收集参与连线、门洞、Agent可编程、战术装置或鼠标正悬停的核心节点
	var linked_uids: Dictionary = {}
	for lnk in capability_bus.asset_links:
		linked_uids[String(lnk.get("source_uid", ""))] = true
		linked_uids[String(lnk.get("target_uid", ""))] = true

	var uid_to_pt: Dictionary = {}
	var badge_items: Array[Dictionary] = []

	for rec in scene_loader.spawned_records:
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var d: Dictionary = rec["data"]
		var uid: String = String(d.get("inst_uid", ""))
		if uid.is_empty():
			continue
		var sp: Vector2 = _get_node_screen_anchor(rec)
		uid_to_pt[uid] = sp

		var cap: Dictionary = rec.get("capabilities", {})
		var tags: Array = cap.get("tags", [])
		var portal_to: String = String(d.get("portal_to", ""))
		var is_door: bool = tags.has("portal") or not portal_to.is_empty()
		var show_badge: bool = (
			linked_uids.has(uid)
			or uid == pending_source_uid
			or uid == hovered_uid
			or is_door
			or d.has("custom_capabilities")
			or tags.has("musical")
			or tags.has("tactical_objective")
			or tags.has("vision_occluder")
		)
		if show_badge:
			badge_items.append({"uid": uid, "pt": sp, "rec": rec, "is_door": is_door, "portal_to": portal_to})

	# 2. 先计算并锁定所有核心节点徽章与室内出口门垫徽章的防重叠包围盒，再绘制流向线与规则胶囊!
	if show_collision_wireframes:
		for ray_lbl_d in debug_los_rays:
			var r_lbl: String = String(ray_lbl_d.get("label", ""))
			if not r_lbl.is_empty():
				var anchor_v3: Vector3 = ray_lbl_d.get("hit_pos", ray_lbl_d.get("to", Vector3.ZERO))
				var r_ray: Rect2 = _compute_deconflicted_pill_rect(world_to_screen(anchor_v3) + Vector2(0.0, -18.0), r_lbl, placed_rects)
				placed_rects.append(r_ray)
				var is_c2: bool = bool(ray_lbl_d.get("clear", true))
				_draw_pill_at_rect(
					r_ray,
					r_lbl,
					Color("#1E3B2CF2") if is_c2 else Color("#46201DF2"),
					Color("#7CFC9A") if is_c2 else Color("#FF7A68"),
					Color("#F2FFF5") if is_c2 else Color("#FFF0EC")
				)

	if scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
		var ex_to: String = String(scene_loader.room_spec.get("exit_portal_to", ""))
		for door in RoomShellBuilder.doors(scene_loader.room_spec):
			var pos := RoomShellBuilder.room_door_center(scene_loader.room_spec, door.side)
			var name_s: String = door.get("name", "房间")
			var r := _compute_deconflicted_pill_rect(world_to_screen(pos + Vector3.UP * 3.6), name_s, placed_rects)
			placed_rects.append(r)
			_draw_pill_at_rect(r, name_s, Color("#2A3B4CE8"), Color("#8CE0FF"), Color("#EAF8FF"))
		var stairs = scene_loader.room_spec.get("stairs")
		if stairs is Dictionary and stairs.has("target"):
			var center := RoomShellBuilder.stair_rect(scene_loader.room_spec).get_center()
			var label := "下到一楼" if stairs.get("down", false) else "上到二楼"
			var pt := world_to_screen(Vector3(center.x, 1.1, center.y))
			var stair_rect := _compute_deconflicted_pill_rect(pt, label, placed_rects)
			placed_rects.append(stair_rect)
			_draw_pill_at_rect(stair_rect, label, Color("#2A3B4CE8"), Color("#8CE0FF"), Color("#EAF8FF"))
		if not ex_to.is_empty() and RoomShellBuilder.has_front_exit(scene_loader.room_spec):
			var door_x: float = RoomShellBuilder.entrance_x(scene_loader.room_spec)
			var half_d: float = RoomShellBuilder.front_z(scene_loader.room_spec)
			var ex_pt: Vector2 = world_to_screen(Vector3(door_x, 0.35, half_d + 0.25))
			var t_name: String = world_topology.get_friendly_title(ex_to) if world_topology != null else ex_to.get_file()
			var r_ex: Rect2 = _compute_deconflicted_pill_rect(ex_pt, "出口门垫 => " + t_name, placed_rects)
			placed_rects.append(r_ex)
			_draw_pill_at_rect(r_ex, "出口门垫 => " + t_name, Color("#2A3B4CE8"), Color("#8CE0FF"), Color("#EAF8FF"))

	badge_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: int = (3 if bool(a["is_door"]) else 0) + (2 if linked_uids.has(String(a["uid"])) else 0)
		var pb: int = (3 if bool(b["is_door"]) else 0) + (2 if linked_uids.has(String(b["uid"])) else 0)
		if pa != pb:
			return pa > pb
		return (a["pt"] as Vector2).y < (b["pt"] as Vector2).y
	)

	var prepared_badges: Array[Dictionary] = []
	for item in badge_items:
		var uid2: String = item["uid"]
		var pt2: Vector2 = item["pt"]
		var rec2: Dictionary = item["rec"]
		var cap2: Dictionary = rec2.get("capabilities", {})
		var st2: Dictionary = cap2.get("state", {})
		var is_sel_src: bool = (uid2 == pending_source_uid)
		var is_linked: bool = linked_uids.has(uid2)
		var has_custom_cap: bool = (rec2["data"] as Dictionary).has("custom_capabilities")

		var state_tag: String = _summarize_state_tag(cap2.get("tags", []), st2, bool(item["is_door"]), String(item["portal_to"]), has_custom_cap)
		var txt: String = "%s %s" % [uid2, state_tag]
		var r_b: Rect2 = _compute_deconflicted_pill_rect(pt2 + Vector2(0.0, -20.0), txt, placed_rects)
		placed_rects.append(r_b)
		prepared_badges.append({
			"pt": pt2,
			"rect": r_b,
			"txt": txt,
			"is_sel": is_sel_src,
			"is_linked": is_linked,
			"is_custom": has_custom_cap,
			"is_door": bool(item["is_door"])
		})

	# 3. 绘制所有跨资产事件联动流向线 + 方向箭头 + 防重叠规则胶囊
	for li in range(capability_bus.asset_links.size()):
		var lnk: Dictionary = capability_bus.asset_links[li]
		var s_uid: String = String(lnk.get("source_uid", ""))
		var t_uid: String = String(lnk.get("target_uid", ""))
		if not uid_to_pt.has(s_uid) or not uid_to_pt.has(t_uid):
			continue
		var p_start: Vector2 = uid_to_pt[s_uid]
		var p_end: Vector2 = uid_to_pt[t_uid]
		var lid: String = String(lnk.get("id", ""))
		var is_pulsing: bool = capability_bus.link_pulse_timers.has(lid)
		var sig_s: String = String(lnk.get("when_signal", ""))
		if sig_s == "on_vacated":
			_draw_arched_signal_wire(p_start, p_end, 24.0, Color("#8CC8E888"), false, "", placed_rects)
		else:
			var wire_col: Color = Color("#FFF3A1") if is_pulsing else Color("#FFB957EE")
			var arc_h: float = -40.0 - float(li % 3) * 18.0
			var lbl_w: String = "%s -> %s" % [sig_s.replace("on_", ""), String(lnk.get("do_action", ""))]
			_draw_arched_signal_wire(p_start, p_end, arc_h, wire_col, is_pulsing, lbl_w, placed_rects)

	if not pending_source_uid.is_empty() and uid_to_pt.has(pending_source_uid):
		_draw_arched_signal_wire(uid_to_pt[pending_source_uid], cursor_screen_pos, -30.0, Color("#7CFC9A"), true, "点击目标资产建立联动...", placed_rects)

	# 4. 在最顶层绘制节点锚点圆环与节点徽章
	for pb in prepared_badges:
		var pt_n: Vector2 = pb["pt"]
		var is_sel_n: bool = bool(pb["is_sel"])
		var is_lnk_n: bool = bool(pb["is_linked"])
		var is_cus_n: bool = bool(pb["is_custom"])
		var is_dr_n: bool = bool(pb["is_door"])
		var bg_c: Color = Color("#3D5E3CF2") if is_sel_n else (Color("#4A2F26F2") if is_cus_n else (Color("#382824F2") if is_lnk_n else Color("#261D1CE2")))
		var bd_c: Color = Color("#9EFFA8") if is_sel_n else (Color("#FF9E7D") if is_cus_n else (Color("#FFD275") if is_lnk_n else Color("#7A625B")))
		if is_dr_n:
			bg_c = Color("#243648F2")
			bd_c = Color("#8AD8FF")
		var fg_c: Color = Color("#FFF9E8") if (is_lnk_n or is_sel_n or is_dr_n or is_cus_n) else Color("#DFD3C3")

		draw_circle(pt_n, 5.0, bd_c)
		draw_circle(pt_n, 2.5, Color("#261B1A"))
		_draw_pill_at_rect(pb["rect"], String(pb["txt"]), bg_c, bd_c, fg_c)


func _summarize_state_tag(tags: Array, st: Dictionary, is_door: bool, portal_to: String, is_agent_def: bool) -> String:
	if is_door:
		if portal_to.is_empty():
			return "[门:未绑·按Enter建新房]"
		var t_lbl: String = world_topology.get_friendly_title(portal_to) if world_topology != null else portal_to.get_file()
		return "[门->" + t_lbl + "]"
	if is_agent_def:
		if bool(st.get("resonance_active", false)) or bool(st.get("powered", false)):
			return "[Agent总控:激活]"
		return "[Agent可编程]"
	if st.has("smoke_deployed"):
		return "[封烟:视线阻断]" if bool(st["smoke_deployed"]) else "[烟雾罐:待发]"
	if st.has("armed"):
		return "[信标:脉冲告警!]" if bool(st["armed"]) else "[信标:待命]"
	if st.has("playing"):
		return "[奏乐♪]" if bool(st["playing"]) else "[静音]"
	if st.has("powered"):
		return "[亮灯]" if bool(st["powered"]) else "[熄灭]"
	if st.has("occupied"):
		return ("[入座:" + String(st.get("occupant_id", "")) + "]") if bool(st["occupied"]) else "[空座]"
	if st.has("active_heat"):
		return "[暖雾]" if bool(st["active_heat"]) else "[常温]"
	if tags.has("workstation"):
		return "[工位]"
	return "[可联动]"


func _draw_arched_signal_wire(
	p0: Vector2,
	p1: Vector2,
	arc_offset_y: float,
	col: Color,
	thick_pulse: bool,
	label_txt: String,
	placed_rects: Array[Rect2]
) -> void:
	var mid: Vector2 = (p0 + p1) * 0.5 + Vector2(0.0, arc_offset_y)
	var steps: int = 18
	var prev: Vector2 = p0
	var w: float = 3.2 if thick_pulse else 2.2
	for i in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		var omt: float = 1.0 - t
		var cur: Vector2 = omt * omt * p0 + 2.0 * omt * t * mid + t * t * p1
		if i % 2 == 1 or thick_pulse:
			draw_line(prev, cur, col, w)
		prev = cur

	var t_near: float = 0.88
	var p_near: Vector2 = (1.0 - t_near) * (1.0 - t_near) * p0 + 2.0 * (1.0 - t_near) * t_near * mid + t_near * t_near * p1
	var dir: Vector2 = (p1 - p_near).normalized()
	if dir.length_squared() > 0.1:
		var perp: Vector2 = Vector2(-dir.y, dir.x)
		var tip: Vector2 = p1 - dir * 6.0
		var pts: PackedVector2Array = PackedVector2Array([tip, tip - dir * 10.0 + perp * 5.5, tip - dir * 10.0 - perp * 5.5])
		draw_colored_polygon(pts, col)

	if not label_txt.is_empty():
		var apex: Vector2 = 0.25 * p0 + 0.5 * mid + 0.25 * p1
		var r_w: Rect2 = _compute_deconflicted_pill_rect(apex, label_txt, placed_rects)
		placed_rects.append(r_w)
		_draw_pill_at_rect(r_w, label_txt, Color("#241917F0"), col, Color("#FFF8E6"))


func _compute_deconflicted_pill_rect(center_pt: Vector2, txt: String, placed_rects: Array[Rect2]) -> Rect2:
	if pixel_font == null:
		return Rect2()
	var fsize: int = 12
	var t_sz: Vector2 = pixel_font.get_string_size(txt, HorizontalAlignment.HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var pad: Vector2 = Vector2(6.0, 3.0)
	var box_sz: Vector2 = t_sz + pad * 2.0
	var win_sz: Vector2 = get_viewport_rect().size

	var cand_offsets: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(0.0, -23.0),
		Vector2(0.0, 23.0),
		Vector2(0.0, -46.0),
		Vector2(0.0, 46.0),
		Vector2(-38.0, -23.0),
		Vector2(38.0, -23.0),
		Vector2(0.0, -68.0),
		Vector2(0.0, 68.0)
	]
	var fallback_rect: Rect2 = Rect2(
		Vector2(
			clampf(center_pt.x - box_sz.x * 0.5, 10.0, maxf(12.0, win_sz.x - box_sz.x - 10.0)),
			clampf(center_pt.y - box_sz.y * 0.5, 80.0, maxf(84.0, win_sz.y - box_sz.y - 110.0))
		),
		box_sz
	)
	for off in cand_offsets:
		var pos_c: Vector2 = Vector2(
			clampf(center_pt.x + off.x - box_sz.x * 0.5, 10.0, maxf(12.0, win_sz.x - box_sz.x - 10.0)),
			clampf(center_pt.y + off.y - box_sz.y * 0.5, 80.0, maxf(84.0, win_sz.y - box_sz.y - 110.0))
		)
		var r_try: Rect2 = Rect2(pos_c, box_sz)
		var hit_any: bool = false
		for ex in placed_rects:
			if r_try.grow(3.0).intersects(ex):
				hit_any = true
				break
		if not hit_any:
			return r_try
	return fallback_rect


func _draw_pill_at_rect(rect: Rect2, txt: String, bg: Color, border: Color, fg: Color) -> void:
	if pixel_font == null or rect.size.x <= 0.0:
		return
	var fsize: int = 12
	var pad: Vector2 = Vector2(6.0, 3.0)
	draw_rect(rect, bg, true)
	draw_rect(rect, border, false, 1.5)
	draw_string(pixel_font, Vector2(rect.position.x + pad.x, rect.position.y + pad.y + fsize - 2.0), txt, HorizontalAlignment.HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, fg)
