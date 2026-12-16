extends Control
## Mai Valley v3 · Pocket Mai 深色装修工作台 (SUMMERHOUSE × 动森 × 千禧实体键帽)
## 核心特性:
##   1. 近景高柜/屏风/屋檐/前墙 2x2 Bayer 像素镂空透视 (X-Ray Cutaway) + 穿透拾取/穿透磁吸
##   2. 离屏实时烘焙与持久化缓存的 64x64 纯图标等轴像素缩略图抽屉 (零截断文字堆叠，悬停显示清爽名称)
##   3. 深色千禧外壳 (#35312D) + 下沉点阵液晶屏 (#202420) + 图文实体键帽 + 选中目标旁纯图标浮动工具条

signal request_switch_scene(scene_idx: int)
signal request_switch_scene_path(scene_path: String)
signal open_state_changed(is_open_now: bool)
var save_world: Callable
signal request_cycle_biome()
signal request_cycle_weather()
signal request_ensure_terrain_grid()
signal request_peek_step(dir_step: int)
signal request_adjust_solar_hour(delta_hours: float)
signal request_visual_light_preview(preset_name: String, preview_hour: float)

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const OwnedDecorCtrl = preload("res://scripts/valley_owned_decor.gd")
const MAX_HISTORY: int = 64
const VP_W: int = 442
const VP_H: int = 278


class ContextLeaderOverlay extends Control:
	var active: bool = false
	var target_pt: Vector2 = Vector2.ZERO
	var pill_pt: Vector2 = Vector2.ZERO
	var has_floor_quad: bool = false
	var floor_quad: PackedVector2Array = PackedVector2Array()
	var occluder_rects: Array[Rect2] = []
	var accent_col: Color = Color("#94D6A4")
	var ink_col: Color = Color("#422A2D")

	func _is_pt_occluded(pt: Vector2) -> bool:
		for r in occluder_rects:
			if r.has_point(pt):
				return true
		return false

	func _draw() -> void:
		if not active:
			return
		if has_floor_quad and floor_quad.size() == 4:
			var any_occ := false
			for qp in floor_quad:
				if _is_pt_occluded(qp):
					any_occ = true
					break
			if not any_occ:
				var halo_col := Color(accent_col.r, accent_col.g, accent_col.b, 0.11)
				draw_colored_polygon(floor_quad, halo_col)
			for idx in range(4):
				var c_pt: Vector2 = floor_quad[idx].round()
				if _is_pt_occluded(c_pt):
					continue
				var prev_pt: Vector2 = floor_quad[(idx + 3) % 4].round()
				var next_pt: Vector2 = floor_quad[(idx + 1) % 4].round()
				var v_prev: Vector2 = prev_pt - c_pt
				var v_next: Vector2 = next_pt - c_pt
				var len_prev: float = v_prev.length()
				var len_next: float = v_next.length()
				if len_prev > 2.0 and len_next > 2.0:
					var a_prev: Vector2 = (c_pt + (v_prev / len_prev) * clampf(len_prev * 0.30, 8.0, 22.0)).round()
					var a_next: Vector2 = (c_pt + (v_next / len_next) * clampf(len_next * 0.30, 8.0, 22.0)).round()
					if not _is_pt_occluded(a_prev):
						draw_line(c_pt, a_prev, ink_col, 4.0)
						draw_line(c_pt, a_prev, accent_col, 2.0)
					if not _is_pt_occluded(a_next):
						draw_line(c_pt, a_next, ink_col, 4.0)
						draw_line(c_pt, a_next, accent_col, 2.0)
				draw_rect(Rect2(c_pt - Vector2(3, 3), Vector2(6, 6)), ink_col, true)
				draw_rect(Rect2(c_pt - Vector2(2, 2), Vector2(4, 4)), accent_col, true)

		var t: Vector2 = target_pt.round()
		var p: Vector2 = pill_pt.round()
		var elbow: Vector2 = Vector2((t.x + p.x) * 0.5, p.y).round()
		if absf(p.x - t.x) > 24.0:
			elbow = Vector2(t.x + signf(p.x - t.x) * minf(22.0, absf(p.x - t.x) * 0.5), p.y).round()

		draw_line(t, elbow, ink_col, 4.0)
		draw_line(elbow, p, ink_col, 4.0)
		draw_line(t, elbow, accent_col, 2.0)
		draw_line(elbow, p, accent_col, 2.0)

		draw_rect(Rect2(t - Vector2(4, 4), Vector2(8, 8)), ink_col, true)
		draw_rect(Rect2(t - Vector2(2, 2), Vector2(4, 4)), accent_col, true)
		draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), ink_col, true)
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), accent_col, true)


const TERRA_TOOLS: Array[Dictionary] = [
	{"id": "cliff",      "short": "高台升降", "label": "高台升降", "tip": "左键抬高 · 右键降低"},
	{"id": "chamfer",    "short": "圆角崖边", "label": "圆角崖边", "tip": "切换 45° 斜切崖角"},
	{"id": "water",      "short": "溪流瀑布", "label": "溪流瀑布", "tip": "左键开挖水脉 · 右键填平"},
	{"id": "path_stone", "short": "青石板路", "label": "青石板路", "tip": "左键铺设 · 右键还原草坪"},
	{"id": "path_dirt",  "short": "暖土花径", "label": "暖土花径", "tip": "左键铺设 · 右键还原草坪"},
	{"id": "path_brick", "short": "红陶砖地", "label": "红陶砖地", "tip": "左键铺设 · 右键还原草坪"},
	{"id": "ramp",       "short": "石阶坡道", "label": "石阶坡道", "tip": "点击崖脚架设或拆除坡道"}
]

var catalog: ValleyCatalog
var scene_loader: ValleySceneLoader
var world_topology: ValleyWorldTopology
var rpc_daemon: ValleyAgentRpcDaemon = null
var nav_graph: ValleyNavGraph3D = null
var thumb_baker: UgcThumbnailBaker = null
var sub_viewport: SubViewport
var pixel_cam: Camera3D
var terrain_grid: ValleyTerrainGrid
var mat_ground: ShaderMaterial

var pixel_font: Font
var topology_overlay: UgcTopologyOverlay
var context_leader: ContextLeaderOverlay
var is_open: bool = false
var is_terra_mode: bool = false
var is_topology_mode: bool = false
var is_grab_mode: bool = false
var active_terra_tool: String = "cliff"
var hovered_cell: Vector2i = Vector2i(-999, -999)
var hovered_topology_uid: String = ""
var hovered_grab_uid: String = ""
var is_terra_dragging: bool = false
var terra_drag_button: int = 0
var last_terra_drag_cell: Vector2i = Vector2i(-999, -999)
var _terra_stroke_before: Dictionary = {}

# --- r21 · 室内户型局部墙地混刷与全墙位动态开窗状态 ---
var indoor_brush_target: String = "finishes" # "finishes" | "floor" | "wall" | "window"
var indoor_brush_theme: String = "terracotta_bakery"
var indoor_window_style_id: String = "ugc_indoor_daylight_window"
var _indoor_room_stroke_before: Dictionary = {}
var _last_indoor_drag_cell: Vector2i = Vector2i(-9999, -9999)
var _hovered_indoor_floor_rect: Vector4 = Vector4.ZERO
var _hovered_indoor_wall_zone: String = ""

# --- r20 · X-Ray 2x2 Bayer 硬像素棋盘格镂空透视状态 ---
var xray_mode: String = "auto" # "auto" | "front" | "off"
var xray_radius_m: float = 2.48
var _xray_hover_focus_active: bool = false
var _xray_hover_focus_world: Vector3 = Vector3.ZERO
var _xray_locked_focus_active: bool = false
var _xray_locked_focus_world: Vector3 = Vector3.ZERO
var _last_pierced_occluder_id: String = ""

# --- r20 · 选中目标情境浮动小工具条 (Context Inspector Pill) 状态 ---
var inspected_kind: String = "" # "" | "asset" | "building" | "room"
var inspected_id: String = ""
var context_pill: PanelContainer
var context_title_lbl: Label
var context_badge_lbl: Label
var context_actions_box: HBoxContainer

# --- r20 · 抽屉关键词秒筛状态 ---
var drawer_search_query: String = ""
var search_input: LineEdit
var btn_clear_search: Button
var drawer_scroll: ScrollContainer
var _drawer_has_selection := false

# --- 无损拾取拖拽 (Grab-and-Move) 状态 ---
var grabbed_node: Node3D = null
var grabbed_uid: String = ""
var grabbed_block_id: String = ""
var grab_is_clone: bool = false
var grab_start_snap: Dictionary = {}
var grab_saved_record: Dictionary = {}
var grab_rot_y: float = 0.0
var grab_mirror_x: bool = false
var grab_y_nudge: float = 0.0
var grab_exclude_rids: Array[RID] = []
var grab_can_commit: bool = true
var grab_invalid_reason: String = ""

var active_cat_idx: int = 0
var active_block_id: String = "in_armchair_coral"
var active_prefab_id: String = ""
var is_prefab_stamp_mode: bool = false
var active_variant: String = "default"
var active_custom_remap: Dictionary = {}
var active_rot_y: float = 0.0
var active_mirror_x: bool = false
var active_y_nudge: float = 0.0
var active_ugc_seed: int = 101
var active_ugc_params: Dictionary = {}

var is_paint_panel_open: bool = false
var active_paint_slot_idx: int = 0
var paint_panel: PanelContainer
var paint_slots_box: HBoxContainer
var paint_swatches_box: HBoxContainer

var is_marquee_mode: bool = false
var is_marquee_dragging: bool = false
var marquee_start: Vector2 = Vector2.ZERO
var marquee_end: Vector2 = Vector2.ZERO
var marquee_box_panel: Panel
var marquee_selected_nodes: Array[Node3D] = []
var marquee_selected_bldgs: Array[String] = []

var ghost_root: Node3D = null
var ghost_world_pos: Vector3 = Vector3.ZERO
var ghost_effective_rot_y: float = 0.0
var ghost_attached_bldg: String = ""
var ghost_attached_face: String = ""
var ghost_surface_binding: Dictionary = {}
var ghost_snap_mode_label: String = "地面 0.25m"
var ghost_can_commit: bool = true
var ghost_invalid_reason: String = ""
var current_solar_label: String = "10:30"

var history_ctrl: WorkbenchHistoryController = WorkbenchHistoryController.new()
var indoor_decor_ctrl: WorkbenchIndoorDecorController = WorkbenchIndoorDecorController.new()
var owned_decor = null
var is_formal_decor_mode: bool = false
var formal_decor_root: Control = null
var undo_stack: Array[Dictionary] = history_ctrl.undo_stack
var redo_stack: Array[Dictionary] = history_ctrl.redo_stack

var top_bar: PanelContainer
var bottom_panel: PanelContainer
var scene_btns_box: HBoxContainer
var active_scene_btn_idx: int = 0
var status_label: Label
var btn_build_mode: Button
var btn_exit_workbench: Button
var btn_grab_mode: Button
var btn_xray: Button
var btn_solar_prev: Button
var btn_solar_badge: Button
var btn_solar_next: Button
var btn_topology: Button
var btn_marquee: Button
var btn_save_prefab: Button
var btn_arch_inspect: Button
var btn_paint_toggle: Button
var btn_chem_toggle: Button
var btn_undo: Button
var btn_redo: Button
var btn_save_world: Button
var btn_terra: Button
var btn_biome: Button
var btn_weather: Button
var _open_anim_tw: Tween = null

var is_brush_dragging: bool = false
var last_brush_pos: Vector3 = Vector3(9999.0, 0.0, 9999.0)
var brush_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var cat_tabs_box: HBoxContainer
var active_cat_badge_lbl: Label
var drawer_items_box: HBoxContainer
var toast_label: Label
var toast_timer: float = 0.0


func setup(
	p_catalog: ValleyCatalog,
	p_loader: ValleySceneLoader,
	p_vp: SubViewport,
	p_cam: Camera3D,
	p_terrain_grid: ValleyTerrainGrid = null,
	p_mat_ground: ShaderMaterial = null,
	p_world_topology: ValleyWorldTopology = null
) -> void:
	catalog = p_catalog
	scene_loader = p_loader
	world_topology = p_world_topology
	sub_viewport = p_vp
	pixel_cam = p_cam
	terrain_grid = p_terrain_grid
	mat_ground = p_mat_ground
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = UI.get_root_theme()

	pixel_font = UI.get_pixel_font()

	thumb_baker = UgcThumbnailBaker.new()
	thumb_baker.name = "UgcThumbnailBaker"
	add_child(thumb_baker)
	thumb_baker.setup(catalog)
	thumb_baker.thumbnails_ready.connect(func(_st: Dictionary) -> void:
		if is_open:
			if is_formal_decor_mode:
				refresh_formal_shelf()
			elif not is_terra_mode and not is_topology_mode:
				_rebuild_drawer_items()
	)

	_build_ui()
	for i in catalog.categories.size():
		if catalog.categories[i].id == "indoor_furniture":
			active_cat_idx = i
			break
	_select_category(active_cat_idx)
	set_workbench_open(false)
	call_deferred("_kickoff_initial_thumbnail_bake")


func _kickoff_initial_thumbnail_bake() -> void:
	var cli := OS.get_cmdline_args()
	if ("--script" in cli or "-s" in cli) and not is_open:
		return
	if thumb_baker != null and not thumb_baker.is_ready and not thumb_baker.is_baking:
		await thumb_baker.ensure_all_baked_async(false)


func _force_bake_on_open() -> void:
	if thumb_baker != null and not thumb_baker.is_ready and not thumb_baker.is_baking:
		await thumb_baker.ensure_all_baked_async(false)


func ensure_thumbnails_ready(force_rebake: bool = false) -> Dictionary:
	if thumb_baker == null:
		return {"ready": false, "total_icons": 0}
	return await thumb_baker.ensure_all_baked_async(force_rebake)


func get_thumbnails_stats() -> Dictionary:
	if thumb_baker == null:
		return {"ready": false, "total_icons": 0}
	return thumb_baker.get_stats()


func update_solar_badge(hour_val: float, phase_zh: String = "") -> void:
	var h_f := fposmod(hour_val, 24.0)
	var h_i: int = int(floorf(h_f))
	var m_i: int = int(round((h_f - float(h_i)) * 60.0)) % 60
	current_solar_label = "%02d:%02d%s" % [h_i, m_i, ("·" + phase_zh) if not phase_zh.is_empty() else ""]
	if btn_solar_badge != null:
		btn_solar_badge.text = "%02d:%02d" % [h_i, m_i]
		if btn_solar_badge is UI.PocketKeyButton:
			var kb := btn_solar_badge as UI.PocketKeyButton
			var ic := "sun"
			if h_f >= 19.2 or h_f < 5.8:
				ic = "moon"
			elif (h_f >= 16.0 and h_f < 19.2) or (h_f >= 5.8 and h_f < 7.2):
				ic = "dusk"
			kb.icon_name = ic
			kb.display_label = btn_solar_badge.text
			kb.tooltip_text = "切换光线 · 滚轮微调"
			kb.queue_redraw()


func _is_visiting_guest_scene() -> bool:
	if scene_loader == null:
		return false
	if scene_loader.get("is_visiting_guest_bundle") == true:
		return true
	return scene_loader.current_scene_path.begins_with("guest://")


func _clear_and_free_ghost_root() -> void:
	if ghost_root == null:
		return
	if is_instance_valid(ghost_root):
		ghost_root.visible = false
		for ch in ghost_root.get_children():
			ghost_root.remove_child(ch)
			ch.queue_free()
		if ghost_root.get_parent() != null:
			ghost_root.get_parent().remove_child(ghost_root)
		ghost_root.queue_free()
	ghost_root = null


func set_workbench_open(open_state: bool) -> void:
	if open_state and _is_visiting_guest_scene():
		_show_blocker_hint("串门游览中无法装修")
		var p_node: Node = get_parent()
		if p_node != null:
			var hud_v: Variant = p_node.get("pocket_hud")
			if hud_v is Object and is_instance_valid(hud_v as Object) and (hud_v as Object).has_method("show_toast"):
				(hud_v as Object).call("show_toast", "串门游览中无法装修")
		is_open = false
		visible = false
		_clear_and_free_ghost_root()
		return
	if not open_state:
		if grabbed_node != null:
			_cancel_active_grab()
		_finalize_active_paint_or_terra_stroke()
	var changed_open := (is_open != open_state)
	is_open = open_state
	visible = is_open
	if changed_open:
		UI.play_sfx("drawer", self)
	if is_instance_valid(_open_anim_tw):
		_open_anim_tw.kill()
	if not is_open:
		if owned_decor != null:
			owned_decor.on_workbench_closed()
		else:
			emit_signal("request_visual_light_preview", "clear", -1.0)
		if search_input != null and search_input.has_focus():
			search_input.release_focus()
		is_terra_mode = false
		is_topology_mode = false
		is_grab_mode = false
		is_marquee_mode = false
		is_marquee_dragging = false
		is_brush_dragging = false
		is_terra_dragging = false
		is_paint_panel_open = false
		if paint_panel != null:
			paint_panel.visible = false
		_xray_hover_focus_active = false
		_xray_locked_focus_active = false
		_last_pierced_occluder_id = ""
		clear_inspected_target()
		_clear_and_free_ghost_root()
		if catalog != null:
			catalog.update_xray_cutaway(false, Vector3.ZERO, Vector3(0.0, -0.47, -0.88), xray_radius_m, 0.0, false, 999.0)
			_sync_extra_xray_focus_points([] as Array[Vector3])
			catalog.set_indoor_floor_brush_hover(false)
		if topology_overlay != null:
			topology_overlay.visible = false
			topology_overlay.pending_source_uid = ""
			topology_overlay.show_collision_wireframes = false
			topology_overlay.show_nav_graph = false
			topology_overlay.debug_los_rays.clear()
			topology_overlay.debug_nav_paths.clear()
		marquee_selected_nodes.clear()
		marquee_selected_bldgs.clear()
		if marquee_box_panel != null:
			marquee_box_panel.visible = false
	if scene_loader != null:
		scene_loader.set_building_highlight_visible(is_open and (not is_terra_mode) and (not is_topology_mode))
	_sync_grid_overlay_shader()
	_sync_ghost_visibility()
	if topology_overlay != null:
		topology_overlay.visible = is_open and is_topology_mode
	if scene_loader != null:
		scene_loader.set_residents_bubbles_suppressed(is_open and is_topology_mode)
	if is_open:
		if thumb_baker != null and not thumb_baker.is_ready and not thumb_baker.is_baking:
			call_deferred("_force_bake_on_open")
		refresh_scene_buttons(active_scene_btn_idx)
		if is_formal_decor_mode:
			_apply_formal_vs_dev_visibility()
			if owned_decor != null:
				owned_decor.on_workbench_opened()
			if scene_loader != null:
				scene_loader.set_building_highlight_visible(false)
			emit_signal("open_state_changed", is_open)
			return
		_apply_formal_vs_dev_visibility()
		_rebuild_mode_drawer()
		_rebuild_paint_panel()
		_refresh_ghost_mesh()
		_rebuild_context_pill()
		_sync_xray_shader_state()
		_refresh_status_text()
		if DisplayServer.get_name() != "headless" and top_bar != null and bottom_panel != null:
			top_bar.modulate.a = 0.0
			top_bar.offset_top = -34.0
			top_bar.offset_bottom = 14.0
			bottom_panel.modulate.a = 0.0
			bottom_panel.offset_top = -114.0
			bottom_panel.offset_bottom = 22.0
			_open_anim_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			_open_anim_tw.tween_property(top_bar, "modulate:a", 1.0, 0.18)
			_open_anim_tw.tween_property(top_bar, "offset_top", 12.0, 0.21)
			_open_anim_tw.tween_property(top_bar, "offset_bottom", 60.0, 0.21)
			_open_anim_tw.tween_property(bottom_panel, "modulate:a", 1.0, 0.18)
			_open_anim_tw.tween_property(bottom_panel, "offset_top", -148.0, 0.22)
			_open_anim_tw.tween_property(bottom_panel, "offset_bottom", -12.0, 0.22)
	emit_signal("open_state_changed", is_open)


func _can_place_from_drawer() -> bool:
	return drawer_search_query.is_empty() or _drawer_has_selection


func _sync_ghost_visibility() -> void:
	if ghost_root != null:
		ghost_root.visible = (
			is_open
			and (not is_terra_mode)
			and (not is_marquee_mode)
			and (not is_topology_mode)
			and (not is_grab_mode)
			and (grabbed_node == null)
			and _can_place_from_drawer()
		)


func set_xray_mode(mode_id: String, custom_focus: Variant = null, custom_radius: float = -1.0) -> Dictionary:
	var norm_m: String = mode_id.to_lower().strip_edges()
	if norm_m in ["auto", "front", "off"]:
		xray_mode = norm_m
	if custom_radius > 0.5:
		xray_radius_m = clampf(custom_radius, 0.9, 7.5)
	if custom_focus is Vector3:
		_xray_locked_focus_active = (xray_mode != "off")
		_xray_locked_focus_world = custom_focus as Vector3
	elif custom_focus is Array and (custom_focus as Array).size() >= 3:
		var fa: Array = custom_focus
		_xray_locked_focus_active = (xray_mode != "off")
		_xray_locked_focus_world = Vector3(float(fa[0]), float(fa[1]), float(fa[2]))
	elif norm_m == "off":
		_xray_locked_focus_active = false
		_xray_hover_focus_active = false
	_update_xray_button_visual()
	_sync_xray_shader_state()
	_refresh_status_text()
	var out: Dictionary = catalog.get_xray_state() if catalog != null else {}
	out["ok"] = true
	out["mode"] = xray_mode
	return out


func cycle_xray_mode() -> void:
	var ring: Array[String] = ["auto", "front", "off"]
	var idx: int = ring.find(xray_mode)
	var nxt: String = ring[(idx + 1) % ring.size()]
	_xray_locked_focus_active = false
	set_xray_mode(nxt)


func _update_xray_button_visual() -> void:
	if btn_xray == null:
		return
	var txt_map: Dictionary = {"auto": "透视:自动", "front": "透视:前剖", "off": "透视:关"}
	var tip_map: Dictionary = {"auto": "透视：自动", "front": "透视：前剖", "off": "透视：关闭"}
	var lbl_map: Dictionary = {"auto": "透视", "front": "前剖", "off": "透视"}
	btn_xray.text = String(txt_map.get(xray_mode, "透视:自动"))
	btn_xray.tooltip_text = String(tip_map.get(xray_mode, "透视"))
	if btn_xray is UI.PocketKeyButton:
		(btn_xray as UI.PocketKeyButton).display_label = String(lbl_map.get(xray_mode, "透视"))
	_style_button(btn_xray, xray_mode != "off", true, "#386D6C" if xray_mode != "off" else "")


func _sync_xray_shader_state() -> void:
	if catalog == null or pixel_cam == null:
		return
	_sync_extra_xray_focus_points([] as Array[Vector3])
	if not is_open or xray_mode == "off":
		catalog.update_xray_cutaway(false, Vector3.ZERO, Vector3(0.0, -0.47, -0.88), xray_radius_m, 0.0, false, 999.0)
		return

	var cam_fwd: Vector3 = -pixel_cam.global_transform.basis.z.normalized()
	var focus_active: bool = false
	var focus_pt: Vector3 = Vector3.ZERO
	var floor_y: float = 0.0

	if _xray_locked_focus_active:
		focus_active = true
		focus_pt = _xray_locked_focus_world
		floor_y = maxf(0.0, focus_pt.y - 0.55)
	elif grabbed_node != null and is_instance_valid(grabbed_node):
		focus_active = true
		var gh: float = catalog.get_block_size_vec(grabbed_block_id).y if catalog.has_block(grabbed_block_id) else 0.9
		floor_y = grabbed_node.global_position.y
		focus_pt = grabbed_node.global_position + Vector3(0.0, clampf(gh * 0.45, 0.25, 1.05), 0.0)
	elif _xray_hover_focus_active:
		focus_active = true
		focus_pt = _xray_hover_focus_world
		floor_y = maxf(0.0, focus_pt.y - 0.50)
	elif inspected_kind == "asset" and scene_loader != null:
		var irec: Dictionary = scene_loader.find_record_by_uid(inspected_id)
		if not irec.is_empty() and is_instance_valid(irec.get("node", null)):
			var inode: Node3D = irec["node"]
			var ibid: String = String((irec["data"] as Dictionary).get("id", ""))
			var ih: float = catalog.get_block_size_vec(ibid).y if catalog.has_block(ibid) else 0.9
			focus_active = true
			floor_y = inode.global_position.y
			focus_pt = inode.global_position + Vector3(0.0, clampf(ih * 0.45, 0.25, 1.05), 0.0)
	elif ghost_root != null and ghost_root.visible:
		focus_active = true
		var g_h: float = catalog.get_block_size_vec(active_block_id).y if (not is_prefab_stamp_mode and catalog.has_block(active_block_id)) else 1.1
		floor_y = ghost_world_pos.y
		focus_pt = ghost_world_pos + Vector3(0.0, clampf(g_h * 0.45, 0.25, 1.05), 0.0)

	var front_cut: bool = (xray_mode == "front")
	var front_z: float = 999.0
	if front_cut and scene_loader != null:
		if scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
			front_z = RoomShellBuilder.front_z(scene_loader.room_spec) - 2.45
		else:
			var center_ray: Array[Vector3] = _screen_to_ray(get_viewport_rect().size * 0.5)
			if absf(center_ray[1].y) > 0.01:
				var ct: float = -center_ray[0].y / center_ray[1].y
				front_z = (center_ray[0] + center_ray[1] * ct).z + 2.15
			else:
				front_z = 2.5

	catalog.update_xray_cutaway(focus_active, focus_pt, cam_fwd, xray_radius_m, floor_y, front_cut, front_z)


func activate_build_mode() -> void:
	if is_marquee_mode:
		set_marquee_mode(false)
	if grabbed_node != null:
		_commit_or_revert_active_grab()
	_finalize_active_paint_or_terra_stroke()
	is_grab_mode = false
	is_terra_mode = false
	is_topology_mode = false
	is_marquee_mode = false
	if topology_overlay != null:
		topology_overlay.visible = false
		topology_overlay.pending_source_uid = ""
	if marquee_box_panel != null:
		marquee_box_panel.visible = false
	if scene_loader != null:
		scene_loader.set_building_highlight_visible(is_open)
		scene_loader.set_residents_bubbles_suppressed(false)
	_sync_mode_buttons()
	_sync_ghost_visibility()
	_sync_grid_overlay_shader()
	_rebuild_mode_drawer()
	_sync_xray_shader_state()
	_refresh_status_text()


func set_grab_mode(enable_g: bool) -> void:
	if not enable_g and grabbed_node != null:
		_commit_or_revert_active_grab()
	if enable_g:
		_finalize_active_paint_or_terra_stroke()
	is_grab_mode = enable_g
	if is_grab_mode:
		is_terra_mode = false
		is_topology_mode = false
		is_marquee_mode = false
		if topology_overlay != null:
			topology_overlay.visible = false
			topology_overlay.pending_source_uid = ""
		if marquee_box_panel != null:
			marquee_box_panel.visible = false
	_sync_mode_buttons()
	_sync_ghost_visibility()
	_sync_grid_overlay_shader()
	_rebuild_mode_drawer()
	_sync_xray_shader_state()
	_refresh_status_text()


func set_topology_mode(enable_topo: bool) -> void:
	if grabbed_node != null:
		_commit_or_revert_active_grab()
	if enable_topo:
		_finalize_active_paint_or_terra_stroke()
	is_topology_mode = enable_topo
	if is_topology_mode:
		is_grab_mode = false
		is_terra_mode = false
		is_marquee_mode = false
		is_paint_panel_open = false
		clear_inspected_target()
		if paint_panel != null:
			paint_panel.visible = false
		if marquee_box_panel != null:
			marquee_box_panel.visible = false
	else:
		if topology_overlay != null:
			topology_overlay.pending_source_uid = ""
	if topology_overlay != null:
		topology_overlay.visible = is_open and is_topology_mode
	if scene_loader != null:
		scene_loader.set_residents_bubbles_suppressed(is_open and is_topology_mode)
		scene_loader.set_building_highlight_visible(is_open and (not is_terra_mode) and (not is_topology_mode))
	_sync_mode_buttons()
	_sync_ghost_visibility()
	_sync_grid_overlay_shader()
	_rebuild_mode_drawer()
	_sync_xray_shader_state()
	_refresh_status_text()


func set_terra_mode(enable_terra: bool) -> void:
	if grabbed_node != null:
		_commit_or_revert_active_grab()
	if not enable_terra:
		_finalize_active_paint_or_terra_stroke()
	var is_in: bool = (scene_loader != null and scene_loader.is_indoor_scene)
	if not is_in and enable_terra and (terrain_grid == null or not terrain_grid.is_active):
		emit_signal("request_ensure_terrain_grid")
	if not enable_terra and catalog != null:
		catalog.set_indoor_floor_brush_hover(false)
	is_terra_mode = enable_terra
	if is_terra_mode:
		is_grab_mode = false
		is_topology_mode = false
		clear_inspected_target()
		if topology_overlay != null:
			topology_overlay.visible = false
			topology_overlay.pending_source_uid = ""
		is_marquee_mode = false
		is_paint_panel_open = false
		if paint_panel != null:
			paint_panel.visible = false
	if scene_loader != null:
		scene_loader.set_building_highlight_visible(is_open and (not is_terra_mode) and (not is_topology_mode))
	_sync_mode_buttons()
	_sync_ghost_visibility()
	_sync_grid_overlay_shader()
	_rebuild_mode_drawer()
	_sync_xray_shader_state()
	_refresh_status_text()


func set_marquee_mode(enable_m: bool) -> void:
	if grabbed_node != null:
		_commit_or_revert_active_grab()
	if enable_m:
		_finalize_active_paint_or_terra_stroke()
	var was_modal_drawer: bool = is_terra_mode or is_topology_mode
	is_marquee_mode = enable_m
	is_marquee_dragging = false
	if is_marquee_mode:
		is_grab_mode = false
		is_terra_mode = false
		is_topology_mode = false
		is_paint_panel_open = false
		if paint_panel != null:
			paint_panel.visible = false
		if catalog != null:
			catalog.set_indoor_floor_brush_hover(false)
		clear_inspected_target()
		if topology_overlay != null:
			topology_overlay.visible = false
			topology_overlay.pending_source_uid = ""
	else:
		marquee_selected_nodes.clear()
		marquee_selected_bldgs.clear()
		if marquee_box_panel != null:
			marquee_box_panel.visible = false
	if scene_loader != null:
		scene_loader.set_residents_bubbles_suppressed(false)
		scene_loader.set_building_highlight_visible(is_open and (not is_terra_mode) and (not is_topology_mode))
	if was_modal_drawer:
		_rebuild_mode_drawer()
	_sync_mode_buttons()
	_sync_ghost_visibility()
	_sync_grid_overlay_shader()
	_sync_xray_shader_state()
	_refresh_status_text()


func _sync_mode_buttons() -> void:
	var is_build_active: bool = (not is_grab_mode) and (not is_terra_mode) and (not is_topology_mode) and (not is_marquee_mode)
	_style_button(btn_build_mode, is_build_active, true)
	_style_button(btn_grab_mode, is_grab_mode, true)
	_style_button(btn_terra, is_terra_mode, true)
	_style_button(btn_topology, is_topology_mode, true)
	_style_button(btn_marquee, is_marquee_mode, true)
	_update_xray_button_visual()


func toggle_paint_studio(force_state: int = -1) -> void:
	var want_open: bool = (not is_paint_panel_open) if force_state < 0 else (force_state == 1)
	if want_open and is_prefab_stamp_mode:
		return
	if want_open and (is_terra_mode or is_topology_mode or is_marquee_mode):
		activate_build_mode()
	is_paint_panel_open = want_open
	_style_button(btn_paint_toggle, is_paint_panel_open, true)
	_sync_mode_buttons()
	if paint_panel != null:
		paint_panel.visible = is_paint_panel_open
	_rebuild_paint_panel()
	_refresh_status_text()


# =============================================================================
# 选中目标情境浮动小工具条 (Context Inspector Pill)
# =============================================================================
func clear_inspected_target() -> void:
	inspected_kind = ""
	inspected_id = ""
	if context_pill != null:
		context_pill.visible = false
	if context_leader != null:
		context_leader.active = false
		context_leader.has_floor_quad = false
		context_leader.queue_redraw()
	if btn_arch_inspect != null:
		_style_button(btn_arch_inspect, false, true)
	_sync_xray_shader_state()


func select_inspected_target(kind: String, target_id: String = "") -> Dictionary:
	if kind.is_empty() or kind == "none":
		clear_inspected_target()
		return {"ok": true, "inspected_kind": "", "inspected_id": ""}
	if kind == "asset":
		var rec: Dictionary = scene_loader.find_record_by_uid(target_id) if scene_loader != null else {}
		if rec.is_empty():
			return {"ok": false, "msg": "Asset not found: " + target_id}
		inspected_kind = "asset"
		inspected_id = target_id
	elif kind == "building":
		if scene_loader == null or scene_loader.is_indoor_scene:
			return {"ok": false, "msg": "No outdoor building in indoor scene"}
		if not target_id.is_empty():
			scene_loader.select_outdoor_building(target_id)
		var b: Dictionary = scene_loader.get_selected_outdoor_building()
		if b.is_empty():
			return {"ok": false, "msg": "No outdoor building available"}
		inspected_kind = "building"
		inspected_id = String(b.get("id", ""))
	elif kind == "room":
		if scene_loader == null or not scene_loader.is_indoor_scene:
			return {"ok": false, "msg": "Not in indoor scene"}
		inspected_kind = "room"
		inspected_id = "room_shell"
	else:
		return {"ok": false, "msg": "Unknown target kind: " + kind}

	_rebuild_context_pill()
	_sync_xray_shader_state()
	_refresh_status_text()
	return {"ok": true, "inspected_kind": inspected_kind, "inspected_id": inspected_id}


func _toggle_arch_context_inspector() -> void:
	if scene_loader == null:
		return
	if scene_loader.is_indoor_scene:
		if inspected_kind == "room":
			clear_inspected_target()
		else:
			select_inspected_target("room", "room_shell")
	else:
		if inspected_kind == "building":
			var nxt_b: Dictionary = scene_loader.cycle_selected_outdoor_building()
			if not nxt_b.is_empty():
				select_inspected_target("building", String(nxt_b.get("id", "")))
		else:
			var cur_b: Dictionary = scene_loader.get_selected_outdoor_building()
			if cur_b.is_empty():
				cur_b = scene_loader.cycle_selected_outdoor_building()
			if not cur_b.is_empty():
				select_inspected_target("building", String(cur_b.get("id", "")))


func _add_pill_btn(
	label_txt: String,
	tip_txt: String,
	accent: bool,
	cb: Callable,
	icon_id: String = "",
	tone_override: String = ""
) -> Button:
	if not icon_id.is_empty():
		var eff_tone := tone_override if not tone_override.is_empty() else ("mint" if accent else "normal")
		var kb := UI.PocketKeyButton.new(icon_id, tip_txt, true, eff_tone, Vector2(34, 34), true)
		kb.corner_radius = 8
		kb.text = label_txt
		kb.pressed.connect(cb)
		context_actions_box.add_child(kb)
		return kb
	var eff_t2 := tone_override if not tone_override.is_empty() else ("mint" if accent else "normal")
	var kb_txt := UI.PocketKeyButton.new("", tip_txt, true, eff_t2, Vector2(44, 34), false, label_txt)
	kb_txt.corner_radius = 8
	kb_txt.text = label_txt
	kb_txt.pressed.connect(cb)
	context_actions_box.add_child(kb_txt)
	return kb_txt


static func snap_acnh_8dir_yaw(deg_val: float) -> float:
	return fposmod(roundf(deg_val / 45.0) * 45.0, 360.0)


static func step_acnh_8dir_yaw(cur_deg: float, dir_sign: float, step_deg: float = 45.0) -> float:
	var q: float = maxf(step_deg, 15.0)
	var base_aligned: float = roundf(cur_deg / q) * q
	return fposmod(base_aligned + dir_sign * q, 360.0)


static func format_acnh_8dir_badge(deg_val: float) -> String:
	var norm: float = fposmod(deg_val, 360.0)
	var idx8: int = posmod(int(roundf(norm / 45.0)), 8)
	var snapped_deg: float = float(idx8) * 45.0
	if absf(fposmod(norm - snapped_deg + 180.0, 360.0) - 180.0) <= 1.5:
		const COMPASS_8: Array[String] = ["0°南", "45°东南", "90°东", "135°东北", "180°北", "225°西北", "270°西", "315°西南"]
		return COMPASS_8[idx8]
	return "%d°" % int(roundf(norm))


static func format_wall_face_zh(face_id: String, rot_y_deg: float = 0.0) -> String:
	match face_id.to_lower().strip_edges():
		"back":
			return "后墙"
		"left":
			return "左墙"
		"right":
			return "右墙"
		"front":
			return "前墙"
	var norm: float = fposmod(rot_y_deg, 360.0)
	var idx4: int = posmod(int(roundf(norm / 90.0)), 4)
	const CARDINAL_WALL: Array[String] = ["南向墙面", "东向墙面", "北向墙面", "西向墙面"]
	return CARDINAL_WALL[idx4]


func _is_wall_only_block(block_id: String) -> bool:
	return catalog != null and catalog.is_wall_mounted(block_id)


func _block_belongs_to_drawer_tab(bid: String, target_cat_id: String) -> bool:
	if catalog == null or not catalog.has_block(bid):
		return false
	var b_meta: Dictionary = catalog.get_block(bid)
	if bool(b_meta.get("hidden_in_drawer", false)):
		return false
	var is_wall: bool = catalog.is_wall_mounted(bid)
	if target_cat_id == "wall_mount":
		return is_wall
	var b_cat: String = String(b_meta.get("category", ""))
	if target_cat_id == "ugc_procedural":
		return b_cat == "ugc_procedural"
	if is_wall:
		return false
	return b_cat == target_cat_id


static func _wall_drawer_sort_rank(bid: String) -> int:
	if bid.begins_with("window_") or bid.begins_with("in_window_") or bid == "ugc_indoor_daylight_window" or bid == "ugc_shopfront_bay":
		return 0
	if bid.begins_with("lantern_wall") or bid.begins_with("wall_sconce"):
		return 1
	if bid.begins_with("wall_painting") or bid.begins_with("wall_clock") or bid.begins_with("in_wall_shelf") or bid.begins_with("wall_coat_rack") or bid.begins_with("wall_banner"):
		return 2
	if bid.begins_with("awning_") or bid.begins_with("wall_balcony") or bid == "ugc_balcony_railing" or bid.begins_with("wall_shop_"):
		return 3
	return 4


static func _category_tooltip_zh(cat_id: String, fallback_lbl: String) -> String:
	return UI.category_short_tip(cat_id, fallback_lbl)


func _get_active_rotation_step_deg(alt_cardinal_90: bool = false) -> float:
	if is_prefab_stamp_mode and catalog != null and catalog.prefab_mgr != null and catalog.prefab_mgr.has_prefab(active_prefab_id):
		var pf: Dictionary = catalog.prefab_mgr.get_prefab(active_prefab_id)
		var bldgs: Array = pf.get("buildings", [])
		if not bldgs.is_empty():
			return 90.0
	return 90.0 if alt_cardinal_90 else 45.0


func _rebuild_context_pill() -> void:
	if is_instance_valid(context_title_lbl):
		context_title_lbl.tooltip_text = ""
	if context_pill == null or context_actions_box == null:
		return
	for c in context_actions_box.get_children():
		context_actions_box.remove_child(c)
		c.queue_free()

	if not is_open or grabbed_node != null or is_topology_mode or is_terra_mode or inspected_kind.is_empty() or scene_loader == null:
		context_pill.visible = false
		if context_leader != null:
			context_leader.active = false
			context_leader.queue_redraw()
		if btn_arch_inspect != null:
			_style_button(btn_arch_inspect, false, true)
		return

	if inspected_kind == "asset":
		var rec: Dictionary = scene_loader.find_record_by_uid(inspected_id)
		if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
			clear_inspected_target()
			return
		var d: Dictionary = rec["data"]
		var auth_rot_y: float = float(d.get("rot_y", 0.0))
		var bid: String = String(d.get("id", ""))
		var b_meta: Dictionary = catalog.get_block(bid)
		var short_lbl: String = _shorten_card_title(String(b_meta.get("label", bid)), 10)
		var is_wall_only: bool = _is_wall_only_block(bid)
		var dir_tag: String = ("仅墙挂·%s" % format_wall_face_zh(String(d.get("attached_face", "")), auth_rot_y)) if is_wall_only else format_acnh_8dir_badge(auth_rot_y)
		context_title_lbl.text = short_lbl
		context_badge_lbl.text = dir_tag

		var cap_uid: String = inspected_id
		if not is_wall_only:
			_add_pill_btn("↻45°", "旋转（按住 Shift 转 90°）", false, func() -> void:
				var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
				if not r_now.is_empty() and is_instance_valid(r_now["node"]):
					var n_now: Node3D = r_now["node"]
					var d_now: Dictionary = r_now["data"]
					var stp_deg := 90.0 if Input.is_key_pressed(KEY_SHIFT) else 45.0
					execute_nondestructive_transform(cap_uid, n_now.position, step_acnh_8dir_yaw(float(d_now.get("rot_y", 0.0)), 1.0, stp_deg), bool(d_now.get("mirror_x", false)), true)
					_rebuild_context_pill()
			, "rotate_45")
			var hidden_r90 := _add_pill_btn("↻90°", "旋转 90°", false, func() -> void:
				var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
				if not r_now.is_empty() and is_instance_valid(r_now["node"]):
					var n_now: Node3D = r_now["node"]
					var d_now: Dictionary = r_now["data"]
					execute_nondestructive_transform(cap_uid, n_now.position, step_acnh_8dir_yaw(float(d_now.get("rot_y", 0.0)), 1.0, 90.0), bool(d_now.get("mirror_x", false)), true)
					_rebuild_context_pill()
			, "rotate_90")
			hidden_r90.visible = false
		_add_pill_btn("⇄镜像", "镜像翻转", bool(d.get("mirror_x", false)), func() -> void:
			var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
			if not r_now.is_empty() and is_instance_valid(r_now["node"]):
				var n_now: Node3D = r_now["node"]
				var d_now: Dictionary = r_now["data"]
				execute_nondestructive_transform(cap_uid, n_now.position, float(d_now.get("rot_y", 0.0)), not bool(d_now.get("mirror_x", false)), true)
				_rebuild_context_pill()
		, "mirror")
		_add_pill_btn("◈换色", "切换配色", false, func() -> void:
			var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
			if not r_now.is_empty() and is_instance_valid(r_now["node"]):
				if is_paint_panel_open and not active_custom_remap.is_empty():
					_paint_node_with_history(r_now["node"], active_custom_remap)
				else:
					_cycle_variant_with_history(r_now["node"])
				_rebuild_context_pill()
		, "palette")
		_add_pill_btn("⊕克隆", "复制一件", false, func() -> void:
			var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
			if not r_now.is_empty():
				var src_d: Dictionary = (r_now["data"] as Dictionary).duplicate(true)
				src_d.erase("surface_binding")
				src_d.erase("inst_uid")
				src_d.erase("portal_to")
				var p_arr: Array = src_d.get("pos", [0.0, 0.0, 0.0])
				if is_wall_only:
					var wall_tangent: Vector3 = Basis(Vector3.UP, deg_to_rad(float(src_d.get("rot_y", 0.0)))).x.normalized()
					var base_p: Vector3 = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
					var cand_p: Vector3 = base_p + wall_tangent * 0.75
					if scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
						var hx_c: float = float(scene_loader.room_spec.get("width_m", 16.0)) * 0.5 - 0.65
						var hz_c: float = float(scene_loader.room_spec.get("depth_m", 10.5)) * 0.5 - 0.65
						if absf(cand_p.x) > hx_c and absf(wall_tangent.x) > 0.5:
							cand_p = base_p - wall_tangent * 0.75
						elif absf(cand_p.z) > hz_c and absf(wall_tangent.z) > 0.5:
							cand_p = base_p - wall_tangent * 0.75
					src_d["pos"] = [snappedf(cand_p.x, 0.01), snappedf(cand_p.y, 0.01), snappedf(cand_p.z, 0.01)]
				else:
					var was_surf: bool = not ((r_now["data"] as Dictionary).get("surface_binding", {}) as Dictionary).is_empty()
					var cand_y: float = 0.0 if was_surf else float(p_arr[1])
					var cand_f := Vector3(float(p_arr[0]) + 0.50, cand_y, float(p_arr[2]) + 0.25)
					if scene_loader.is_indoor_scene and not scene_loader.contains_floor_point(cand_f):
						cand_f = Vector3(float(p_arr[0]) - 0.50, cand_y, float(p_arr[2]) - 0.25)
						if not scene_loader.contains_floor_point(cand_f):
							cand_f = Vector3(clampf(float(p_arr[0]), -3.0, 3.0), cand_y, clampf(float(p_arr[2]), -2.0, 2.0))
					src_d["pos"] = [snappedf(cand_f.x, 0.01), snappedf(cand_f.y, 0.01), snappedf(cand_f.z, 0.01)]
				var cloned: Node3D = scene_loader.spawn_block_from_entry(src_d, true)
				if cloned != null and cloned.has_meta("record_ref"):
					var crd: Dictionary = (cloned.get_meta("record_ref") as Dictionary)["data"]
					var cuid: String = String(crd.get("inst_uid", ""))
					_push_history({"op": "place", "inst_uid": cuid, "bundle": {"entry": crd.duplicate(true), "detached_links": []}})
					select_inspected_target("asset", cuid)
		, "copy")

		var cap_acts: Array = (rec.get("capabilities", {}) as Dictionary).get("actions", [])
		var has_stateful_mutate: bool = false
		for act_v in cap_acts:
			if act_v is Dictionary and not ((act_v as Dictionary).get("mutates", {}) as Dictionary).is_empty():
				has_stateful_mutate = true
				break
		var has_outgoing_interact_link: bool = false
		if scene_loader.capability_bus != null:
			for lnk in scene_loader.capability_bus.asset_links:
				if String(lnk.get("source_uid", "")) == cap_uid and String(lnk.get("when_signal", "on_interacted")) == "on_interacted":
					has_outgoing_interact_link = true
					break
		if ((has_stateful_mutate and not cap_acts.is_empty()) or has_outgoing_interact_link) and scene_loader.capability_bus != null:
			_add_pill_btn("⚡触发", "互动开关", true, func() -> void:
				scene_loader.capability_bus.interact_with_asset_uid(scene_loader, cap_uid)
				_rebuild_context_pill()
			, "bolt")

		if catalog.is_ugc_procedural(bid):
			_add_pill_btn("❖种子", "换个造型", false, func() -> void:
				var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
				if not r_now.is_empty():
					var cur_sd: int = int((r_now["data"] as Dictionary).get("ugc_seed", int(b_meta.get("default_seed", 101))))
					var nxt_s: int = (cur_sd + 59) % 9973 + 101
					execute_ugc_mutation_with_history(cap_uid, nxt_s, {}, false, true)
			, "dice")
			var editable_specs: Array[Dictionary] = UgcProceduralAssetBuilder.extract_editable_param_specs(b_meta)
			var cur_ugc_p: Dictionary = (d.get("ugc_params", {}) as Dictionary) if d.get("ugc_params", null) is Dictionary else {}
			var bp_p: Dictionary = b_meta.get("params", {}) if b_meta.get("params", null) is Dictionary else {}
			var sec_shown: int = 0
			for sp_d in editable_specs:
				var p_name: String = String(sp_d.get("name", ""))
				if p_name == "width_m":
					var stp_w: float = float(sp_d.get("step", bp_p.get("step_width_m", 0.45)))
					var min_w: float = float(sp_d.get("min", bp_p.get("min_width_m", 0.60)))
					var max_w: float = float(sp_d.get("max", bp_p.get("max_width_m", 5.20)))
					_add_pill_btn("-宽", "收窄", false, func() -> void:
						var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
						if not r_now.is_empty():
							var cp_w: Dictionary = ((r_now["data"] as Dictionary).get("ugc_params", {}) as Dictionary) if (r_now["data"] as Dictionary).get("ugc_params", null) is Dictionary else {}
							var cw: float = float(cp_w.get("width_m", sp_d.get("default", 2.0)))
							var nw: float = snappedf(clampf(cw - stp_w, min_w, max_w), 0.05)
							execute_ugc_mutation_with_history(cap_uid, -1, {"width_m": nw}, false, true)
					, "shrink")
					_add_pill_btn("+宽", "加宽", false, func() -> void:
						var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
						if not r_now.is_empty():
							var cp_w: Dictionary = ((r_now["data"] as Dictionary).get("ugc_params", {}) as Dictionary) if (r_now["data"] as Dictionary).get("ugc_params", null) is Dictionary else {}
							var cw: float = float(cp_w.get("width_m", sp_d.get("default", 2.0)))
							var nw: float = snappedf(clampf(cw + stp_w, min_w, max_w), 0.05)
							execute_ugc_mutation_with_history(cap_uid, -1, {"width_m": nw}, false, true)
					, "expand")
				elif sec_shown < 2:
					sec_shown += 1
					var cap_spec: Dictionary = sp_d.duplicate(true)
					var cur_pv: Variant = cur_ugc_p.get(p_name, cap_spec.get("default"))
					var badge_s: String = UgcProceduralAssetBuilder.format_param_badge(cap_spec, cur_pv)
					var is_on_b: bool = (String(cap_spec.get("type", "")) == "bool" and bool(cur_pv))
					_add_pill_btn(badge_s, badge_s, is_on_b, func() -> void:
						var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
						if not r_now.is_empty():
							var cp_s: Dictionary = ((r_now["data"] as Dictionary).get("ugc_params", {}) as Dictionary) if (r_now["data"] as Dictionary).get("ugc_params", null) is Dictionary else {}
							var cv_now: Variant = cp_s.get(p_name, cap_spec.get("default"))
							var nxt_v: Variant = UgcProceduralAssetBuilder.cycle_param_value(cap_spec, cv_now, 1)
							var patch_d: Dictionary = {p_name: nxt_v}
							if p_name == "tiers" and String(b_meta.get("archetype", "")) == "ugc_bookshelf":
								patch_d["height_m"] = snappedf(1.45 + float(int(nxt_v)) * 0.62, 0.05)
							execute_ugc_mutation_with_history(cap_uid, -1, patch_d, false, true)
					, "sliders")

		_add_pill_btn("✕删", "收起移除", false, func() -> void:
			delete_asset_by_uid_with_history(cap_uid)
			clear_inspected_target()
		, "trash", "danger")

		context_pill.visible = true
		if btn_arch_inspect != null:
			_style_button(btn_arch_inspect, false, true)
		_update_context_pill_screen_position()
		return

	if inspected_kind == "building" and not scene_loader.is_indoor_scene:
		var b_spec: Dictionary = scene_loader.get_selected_outdoor_building()
		if b_spec.is_empty():
			clear_inspected_target()
			return
		inspected_id = String(b_spec.get("id", ""))
		var b_th: Dictionary = OutdoorBuildingBuilder.get_theme_by_id(String(b_spec.get("theme", "timber_cream")))
		var r_lbl: String = OutdoorBuildingBuilder.roof_label_zh(String(b_spec.get("roof_type", "gable")))
		var building_name := str(b_spec.get("display_name", b_th.get("label", "小屋")))
		context_title_lbl.tooltip_text = building_name
		context_title_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		context_title_lbl.text = building_name
		context_badge_lbl.text = "%dF·%s" % [int(b_spec.get("floors", 1)), r_lbl]

		_add_pill_btn("%d层" % int(b_spec.get("floors", 1)), "切换楼层数", true, func() -> void:
			_toggle_building_floors()
			_rebuild_context_pill()
		, "arch")
		_add_pill_btn("屋顶", "切换屋顶：" + r_lbl, false, func() -> void:
			_cycle_building_roof()
			_rebuild_context_pill()
		, "roof")
		_add_pill_btn("外墙", "切换外墙配色", false, func() -> void:
			_cycle_arch_theme()
			_rebuild_context_pill()
		, "palette")
		_add_pill_btn("-宽", "收窄开间", false, func() -> void:
			_resize_active_arch(-0.5, 0.0)
			_rebuild_context_pill()
		, "shrink")
		_add_pill_btn("+宽", "加宽开间", false, func() -> void:
			_resize_active_arch(0.5, 0.0)
			_rebuild_context_pill()
		, "expand")
		var cur_wm: String = String(b_spec.get("wing_mode", "none"))
		_add_pill_btn("侧翼", "切换侧翼结构", cur_wm != "none", func() -> void:
			_cycle_building_wing()
			_rebuild_context_pill()
		, "sliders")
		_add_pill_btn("下一栋", "切换选中建筑", false, func() -> void:
			_cycle_selected_building()
			_rebuild_context_pill()
		, "redo")

		context_pill.visible = true
		if btn_arch_inspect != null:
			_style_button(btn_arch_inspect, true, true)
		_update_context_pill_screen_position()
		return

	if inspected_kind == "room" and scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
		var rs: Dictionary = scene_loader.room_spec
		var th: Dictionary = RoomShellBuilder.get_theme_by_id(String(rs.get("theme", "oak_warm")))
		context_title_lbl.text = "房间格局"
		context_badge_lbl.text = String(th.get("label", ""))

		_add_pill_btn("墙地主题", "切换整屋主题", true, func() -> void:
			_cycle_arch_theme()
			_rebuild_context_pill()
		, "palette")
		_add_pill_btn("刷墙地", "墙地分区与开窗", false, func() -> void:
			set_terra_mode(true)
		, "roller")
		_add_pill_btn("-宽", "收窄开间", false, func() -> void:
			_resize_active_arch(-0.5, 0.0)
			_rebuild_context_pill()
		, "shrink")
		_add_pill_btn("+宽", "加宽开间", false, func() -> void:
			_resize_active_arch(0.5, 0.0)
			_rebuild_context_pill()
		, "expand")
		_add_pill_btn("-深", "收浅进深", false, func() -> void:
			_resize_active_arch(0.0, -0.5)
			_rebuild_context_pill()
		)
		_add_pill_btn("+深", "加深进深", false, func() -> void:
			_resize_active_arch(0.0, 0.5)
			_rebuild_context_pill()
		)

		context_pill.visible = true
		if btn_arch_inspect != null:
			_style_button(btn_arch_inspect, true, true)
		_update_context_pill_screen_position()
		return

	clear_inspected_target()


func _compute_inspected_world_anchor() -> Array:
	if scene_loader == null:
		return [false, Vector3.ZERO]
	if inspected_kind == "asset":
		var rec: Dictionary = scene_loader.find_record_by_uid(inspected_id)
		if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
			return [false, Vector3.ZERO]
		var inst: Node3D = rec["node"]
		var bid: String = String((rec["data"] as Dictionary).get("id", ""))
		var h: float = catalog.get_block_size_vec(bid).y if catalog.has_block(bid) else 0.9
		return [true, inst.global_position + Vector3(0.0, clampf(h * 0.72, 0.42, 1.95), 0.0)]
	elif inspected_kind == "building" and not scene_loader.is_indoor_scene:
		var b_spec: Dictionary = scene_loader.get_selected_outdoor_building()
		if b_spec.is_empty():
			return [false, Vector3.ZERO]
		var bp: Array = b_spec.get("pos", [0.0, 0.0, 0.0])
		var bw: float = float(b_spec.get("width_m", 4.0))
		var fl: int = int(b_spec.get("floors", 1))
		var fh: float = float(b_spec.get("floor_height_m", 3.35))
		return [true, Vector3(float(bp[0]) + bw * 0.36, float(bp[1]) + float(fl) * fh * 0.62 + 0.5, float(bp[2]))]
	elif inspected_kind == "room" and scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
		var rs: Dictionary = scene_loader.room_spec
		var rw: float = float(rs.get("width_m", 16.0))
		var rd: float = float(rs.get("depth_m", 10.5))
		return [true, Vector3(rw * 0.30, 2.35, -rd * 0.35)]
	return [false, Vector3.ZERO]


func _compute_inspected_floor_quad() -> PackedVector2Array:
	var quad := PackedVector2Array()
	if inspected_kind == "asset" and scene_loader != null and catalog != null:
		var rec: Dictionary = scene_loader.find_record_by_uid(inspected_id)
		if not rec.is_empty() and is_instance_valid(rec.get("node", null)):
			var inst: Node3D = rec["node"]
			var bid: String = String((rec["data"] as Dictionary).get("id", ""))
			var sz: Vector3 = catalog.get_block_size_vec(bid) if catalog.has_block(bid) else Vector3(1.0, 1.0, 1.0)
			var hx := maxf(0.28, sz.x * 0.5 + 0.08)
			var hz := maxf(0.28, sz.z * 0.5 + 0.08)
			var xf := inst.global_transform
			var y_pad := 0.03
			quad.append(_world_to_screen(xf * Vector3(-hx, y_pad, -hz)))
			quad.append(_world_to_screen(xf * Vector3(hx, y_pad, -hz)))
			quad.append(_world_to_screen(xf * Vector3(hx, y_pad, hz)))
			quad.append(_world_to_screen(xf * Vector3(-hx, y_pad, hz)))
	return quad


func _compute_inspected_screen_bounds(fallback_sp: Vector2) -> Rect2:
	if inspected_kind == "asset" and scene_loader != null and catalog != null:
		var rec: Dictionary = scene_loader.find_record_by_uid(inspected_id)
		if not rec.is_empty() and is_instance_valid(rec.get("node", null)):
			var inst: Node3D = rec["node"]
			var bid: String = String((rec["data"] as Dictionary).get("id", ""))
			var sz: Vector3 = catalog.get_block_size_vec(bid) if catalog.has_block(bid) else Vector3(1.0, 1.0, 1.0)
			var hx := maxf(0.25, sz.x * 0.5)
			var hy := maxf(0.30, sz.y)
			var hz := maxf(0.25, sz.z * 0.5)
			var xf := inst.global_transform
			var corners: Array[Vector3] = [
				xf * Vector3(-hx, 0.0, -hz), xf * Vector3(hx, 0.0, -hz),
				xf * Vector3(-hx, 0.0, hz),  xf * Vector3(hx, 0.0, hz),
				xf * Vector3(-hx, hy, -hz),  xf * Vector3(hx, hy, -hz),
				xf * Vector3(-hx, hy, hz),   xf * Vector3(hx, hy, hz)
			]
			var min_p := _world_to_screen(corners[0])
			var max_p := min_p
			for ci in range(1, corners.size()):
				var sp := _world_to_screen(corners[ci])
				min_p.x = minf(min_p.x, sp.x)
				min_p.y = minf(min_p.y, sp.y)
				max_p.x = maxf(max_p.x, sp.x)
				max_p.y = maxf(max_p.y, sp.y)
			return Rect2(min_p, (max_p - min_p).max(Vector2(28.0, 28.0)))
	return Rect2(fallback_sp - Vector2(24.0, 24.0), Vector2(48.0, 48.0))


func _update_context_pill_screen_position() -> void:
	if context_pill == null or not context_pill.visible:
		if context_leader != null and context_leader.active:
			context_leader.active = false
			context_leader.queue_redraw()
		return

	var anc: Array = _compute_inspected_world_anchor()
	if not bool(anc[0]):
		clear_inspected_target()
		return

	var center_sp: Vector2 = _world_to_screen(anc[1] as Vector3)
	var obj_rect: Rect2 = _compute_inspected_screen_bounds(center_sp)
	var win_sz: Vector2 = get_viewport_rect().size
	var pill_sz: Vector2 = context_pill.get_combined_minimum_size()
	context_pill.size = pill_sz

	var bot_h: float = 204.0 if is_paint_panel_open else 156.0
	var min_x_p: float = 16.0
	var max_x_p: float = maxf(16.0, win_sz.x - pill_sz.x - 16.0)
	var min_y_p: float = 68.0
	var max_y_p: float = maxf(68.0, win_sz.y - bot_h - pill_sz.y - 10.0)

	var char_rects: Array[Rect2] = []
	var char_body_rects: Array[Rect2] = []
	if scene_loader != null:
		for act in scene_loader.resident_actors:
			if is_instance_valid(act):
				var csp: Vector2 = _world_to_screen(act.global_position + Vector3(0.0, 1.35, 0.0))
				var b_r := Rect2(csp - Vector2(30.0, 46.0), Vector2(60.0, 92.0))
				char_body_rects.append(b_r)
				char_rects.append(Rect2(csp - Vector2(36.0, 48.0), Vector2(72.0, 96.0)))
				if not act.active_bubble_info.is_empty():
					char_rects.append(Rect2(csp - Vector2(96.0, 108.0), Vector2(192.0, 56.0)))

	# 候选方位严格排布在选中家具包围盒外侧 (上方 -> 右侧 -> 左侧 -> 下方)，彻底杜绝工具条盖住选中家具!
	var cands: Array[Vector2] = [
		Vector2(obj_rect.get_center().x - pill_sz.x * 0.5, obj_rect.position.y - pill_sz.y - 16.0),
		Vector2(obj_rect.end.x + 18.0, obj_rect.get_center().y - pill_sz.y * 0.5),
		Vector2(obj_rect.position.x - pill_sz.x - 18.0, obj_rect.get_center().y - pill_sz.y * 0.5),
		Vector2(obj_rect.get_center().x - pill_sz.x * 0.5, obj_rect.end.y + 16.0),
		Vector2(obj_rect.end.x + 16.0, obj_rect.position.y - pill_sz.y - 8.0),
		Vector2(obj_rect.position.x - pill_sz.x - 16.0, obj_rect.position.y - pill_sz.y - 8.0)
	]
	var best_pos: Vector2 = Vector2(clampf(cands[0].x, min_x_p, max_x_p), clampf(cands[0].y, min_y_p, max_y_p))
	var best_penalty: float = 1e9
	var padded_obj := obj_rect.grow(5.0)
	for ci_p in range(cands.size()):
		var raw_c: Vector2 = cands[ci_p]
		var cx_p: float = clampf(raw_c.x, min_x_p, max_x_p)
		var cy_p: float = clampf(raw_c.y, min_y_p, max_y_p)
		var p_rect: Rect2 = Rect2(Vector2(cx_p, cy_p), pill_sz)
		var pen: float = float(ci_p) * 14.0 + absf(raw_c.x - cx_p) * 1.6 + absf(raw_c.y - cy_p) * 1.6
		if p_rect.intersects(padded_obj):
			var io: Rect2 = p_rect.intersection(padded_obj)
			pen += 2400.0 + io.size.x * io.size.y * 0.85
		var cand_center := Vector2(cx_p, cy_p) + pill_sz * 0.5
		var cand_t := Vector2(
			clampf(cand_center.x, obj_rect.position.x + 6.0, obj_rect.end.x - 6.0),
			clampf(cand_center.y, obj_rect.position.y + 6.0, obj_rect.end.y - 6.0)
		)
		var line_box := Rect2(cand_t, Vector2.ZERO).expand(cand_center).grow(4.0)
		for cr in char_rects:
			if p_rect.intersects(cr):
				var inter: Rect2 = p_rect.intersection(cr)
				pen += 1100.0 + inter.size.x * inter.size.y * 0.35
		for cbr in char_body_rects:
			if line_box.intersects(cbr):
				pen += 850.0
		if pen < best_penalty:
			best_penalty = pen
			best_pos = Vector2(cx_p, cy_p)
	context_pill.position = Vector2(roundf(best_pos.x), roundf(best_pos.y))

	# 引线锚点吸附到选中家具包围盒最靠近胶囊的一侧边缘
	var pill_center := context_pill.position + pill_sz * 0.5
	var target_sp := Vector2(
		clampf(pill_center.x, obj_rect.position.x + 6.0, obj_rect.end.x - 6.0),
		clampf(pill_center.y, obj_rect.position.y + 6.0, obj_rect.end.y - 6.0)
	)

	if context_leader != null:
		var fq := _compute_inspected_floor_quad()
		context_leader.has_floor_quad = (fq.size() == 4)
		context_leader.floor_quad = fq
		context_leader.occluder_rects = char_body_rects
		context_leader.active = true
		context_leader.target_pt = target_sp
		var attach_x: float = clampf(target_sp.x, context_pill.position.x + 14.0, context_pill.position.x + pill_sz.x - 14.0)
		var attach_y: float = clampf(target_sp.y, context_pill.position.y + 10.0, context_pill.position.y + pill_sz.y - 10.0)
		if context_pill.position.x > target_sp.x + 6.0:
			attach_x = context_pill.position.x
		elif context_pill.position.x + pill_sz.x < target_sp.x - 6.0:
			attach_x = context_pill.position.x + pill_sz.x
		elif context_pill.position.y > target_sp.y:
			attach_y = context_pill.position.y
		else:
			attach_y = context_pill.position.y + pill_sz.y
		context_leader.pill_pt = Vector2(attach_x, attach_y)
		context_leader.accent_col = UI.COL_TEAL if inspected_kind != "asset" else UI.COL_MINT
		context_leader.queue_redraw()


# =============================================================================
# Demo / 自动化实机验证入口
# =============================================================================
func demo_open_topology_mode(focus_uid: String = "") -> void:
	set_workbench_open(true)
	set_topology_mode(true)
	hovered_topology_uid = focus_uid
	if topology_overlay != null:
		topology_overlay.hovered_uid = focus_uid
		topology_overlay.pending_source_uid = ""
		topology_overlay.queue_redraw()
	_sync_ghost_visibility()
	_refresh_status_text()


func demo_open_topology_and_collision_mode(focus_uid: String = "", los_rays: Array[Dictionary] = [], nav_paths: Array[Dictionary] = [], enable_nav_overlay: bool = false) -> void:
	set_workbench_open(true)
	set_topology_mode(true)
	hovered_topology_uid = focus_uid
	if topology_overlay != null:
		topology_overlay.nav_graph = nav_graph
		topology_overlay.hovered_uid = focus_uid
		topology_overlay.pending_source_uid = ""
		topology_overlay.show_collision_wireframes = true
		topology_overlay.show_nav_graph = enable_nav_overlay
		topology_overlay.debug_los_rays = los_rays.duplicate(true)
		topology_overlay.debug_nav_paths = nav_paths.duplicate(true)
		topology_overlay.queue_redraw()
	_rebuild_mode_drawer()
	_sync_ghost_visibility()
	_refresh_status_text()


func demo_open_grab_and_solar_mode(focus_uid: String = "", preview_block_id: String = "", preview_pos: Vector3 = Vector3.ZERO, preview_snap_lbl: String = "") -> void:
	set_workbench_open(true)
	if not preview_block_id.is_empty() and catalog.has_block(preview_block_id):
		is_grab_mode = false
		var want_cat: String = "wall_mount" if catalog.is_wall_mounted(preview_block_id) else String(catalog.get_block(preview_block_id).get("category", ""))
		for ci in range(catalog.categories.size()):
			if String((catalog.categories[ci] as Dictionary).get("id", "")) == want_cat:
				_select_category(ci)
				break
		_select_block(preview_block_id)
		ghost_world_pos = preview_pos
		ghost_effective_rot_y = 0.0
		if not preview_snap_lbl.is_empty():
			ghost_snap_mode_label = preview_snap_lbl
		catalog.set_ghost_feedback_state("valid")
		if ghost_root != null:
			ghost_root.visible = true
			ghost_root.position = preview_pos
		if not focus_uid.is_empty():
			select_inspected_target("asset", focus_uid)
	else:
		set_grab_mode(true)
		hovered_grab_uid = focus_uid
		if not focus_uid.is_empty():
			select_inspected_target("asset", focus_uid)
	_sync_xray_shader_state()
	_refresh_status_text()


func demo_open_xray_and_inspector_showcase(
	p_cat_idx: int,
	p_inspect_kind: String,
	p_inspect_id: String,
	p_xray_mode: String = "auto",
	p_xray_focus: Variant = null,
	p_xray_radius: float = 2.55,
	p_search_query: String = "",
	p_preview_block_id: String = "",
	p_preview_pos: Vector3 = Vector3.ZERO
) -> void:
	set_workbench_open(true)
	activate_build_mode()
	set_drawer_search_filter(p_search_query)
	if p_search_query.is_empty():
		_select_category(p_cat_idx)
	if not p_preview_block_id.is_empty() and catalog.has_block(p_preview_block_id):
		_select_block(p_preview_block_id)
		ghost_world_pos = p_preview_pos
		ghost_effective_rot_y = 0.0
		ghost_snap_mode_label = "透视磁吸落点"
		catalog.set_ghost_feedback_state("valid")
		if ghost_root != null:
			ghost_root.visible = true
			ghost_root.position = p_preview_pos
	else:
		if ghost_root != null:
			ghost_root.visible = false
	if not p_inspect_kind.is_empty():
		select_inspected_target(p_inspect_kind, p_inspect_id)
	set_xray_mode(p_xray_mode, p_xray_focus, p_xray_radius)
	_update_context_pill_screen_position()
	_refresh_status_text()


func demo_open_category_drawer(cat_idx: int, block_id: String = "") -> void:
	is_terra_mode = false
	is_topology_mode = false
	is_grab_mode = false
	is_marquee_mode = false
	set_workbench_open(true)
	_select_category(cat_idx)
	if not block_id.is_empty() and catalog.has_block(block_id):
		_select_block(block_id)
	if ghost_root != null:
		ghost_root.visible = false


func demo_open_paint_studio(cat_idx: int, block_id: String, slot_idx: int, custom_rm: Dictionary) -> void:
	demo_open_category_drawer(cat_idx, block_id)
	active_custom_remap = custom_rm.duplicate(true)
	active_paint_slot_idx = slot_idx
	toggle_paint_studio(1)
	_refresh_ghost_mesh()
	if ghost_root != null:
		ghost_root.visible = false
	_refresh_status_text()


func demo_open_prefab_marquee_preview(prefab_id: String, box_rect: Rect2) -> void:
	is_terra_mode = false
	is_topology_mode = false
	is_grab_mode = false
	set_workbench_open(true)
	toggle_paint_studio(0)
	var pf_cat_idx: int = catalog.categories.size() - 1
	_select_category(pf_cat_idx)
	if catalog.prefab_mgr != null and catalog.prefab_mgr.has_prefab(prefab_id):
		_select_prefab(prefab_id)
	if ghost_root != null:
		ghost_root.visible = false
	marquee_start = box_rect.position
	marquee_end = box_rect.position + box_rect.size
	_evaluate_marquee_selection(box_rect)
	if marquee_box_panel != null:
		marquee_box_panel.visible = true
		marquee_box_panel.position = box_rect.position
		marquee_box_panel.size = box_rect.size
	_refresh_status_text()


func demo_open_terra_mode(hover_cx: int, hover_cz: int, tool_id: String = "water") -> void:
	set_workbench_open(true)
	active_terra_tool = tool_id
	set_terra_mode(true)
	hovered_cell = Vector2i(hover_cx, hover_cz)
	if terrain_grid != null and terrain_grid.is_active and mat_ground != null:
		var cpos: Vector3 = terrain_grid.cell_center_world(hover_cx, hover_cz)
		mat_ground.set_shader_parameter("hovered_cell_center", Vector2(cpos.x, cpos.z))
	_rebuild_mode_drawer()
	_refresh_status_text()


func _sync_grid_overlay_shader() -> void:
	if catalog != null and (not is_open or not is_terra_mode or scene_loader == null or not scene_loader.is_indoor_scene or indoor_brush_target != "floor"):
		catalog.set_indoor_floor_brush_hover(false)
	if mat_ground == null:
		return
	var show_g: bool = is_open and is_terra_mode and (scene_loader == null or not scene_loader.is_indoor_scene) and (terrain_grid != null and terrain_grid.is_active)
	mat_ground.set_shader_parameter("show_build_grid", show_g)
	if not show_g:
		mat_ground.set_shader_parameter("hovered_cell_center", Vector2(9999.0, 9999.0))


func _make_panel_style(bg_hex: String, border_hex: String = "#422A2D", pad_h: int = 6, pad_v: int = 4, radius: int = 9) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(bg_hex)
	sb.border_color = Color(border_hex)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


func _style_button(btn: Button, active: bool = false, compact: bool = false, custom_active_bg: String = "") -> void:
	if btn == null:
		return
	if btn is UI.PocketKeyButton:
		var kb := btn as UI.PocketKeyButton
		if kb == btn_exit_workbench:
			kb.tone = "coral"
		elif not custom_active_bg.is_empty() and active:
			kb.tone = "teal"
		else:
			kb.tone = "mint" if active else "normal"
		kb.queue_redraw()
		return
	btn.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if pixel_font != null:
		btn.add_theme_font_override("font", pixel_font)
	btn.add_theme_font_size_override("font_size", 12)
	btn.add_theme_color_override("font_color", UI.COL_MINT_INK if active else UI.COL_DARK_TEXT)
	var act_bg: String = custom_active_bg if (active and not custom_active_bg.is_empty()) else "#94D6A4"
	var bg: String = act_bg if active else "#4A453E"
	var bd: String = "#422A2D"
	var ph: int = 8 if compact else 10
	var pv: int = 4 if compact else 6
	var normal_sb: StyleBoxFlat = _make_panel_style(bg, bd, ph, pv, 8)
	var hover_sb: StyleBoxFlat = _make_panel_style("#A4E0B2" if active else "#575149", bd, ph, pv, 8)
	btn.add_theme_stylebox_override("normal", normal_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", hover_sb)
	btn.focus_mode = Control.FOCUS_NONE


func _make_label(txt: String, col_hex: String = "#EFE8D8", fsize: int = 12) -> Label:
	var lb: Label = Label.new()
	lb.text = txt
	lb.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if pixel_font != null:
		lb.add_theme_font_override("font", pixel_font)
	lb.add_theme_font_size_override("font_size", 24 if fsize >= 20 else 12)
	lb.add_theme_color_override("font_color", Color(col_hex))
	return lb


static func _shorten_card_title(raw_label: String, max_chars: int = 6) -> String:
	var clean: String = raw_label.replace("UGC·", "").replace("自制·", "").replace("印章·", "").strip_edges()
	if clean.length() <= max_chars:
		return clean
	return clean.substr(0, max_chars)


static func _sanitize_scene_picker_title(raw_title: String) -> String:
	var s: String = raw_title.strip_edges()
	var p_open: int = s.find("(")
	while p_open >= 0:
		var p_close: int = s.find(")", p_open)
		if p_close < 0:
			break
		var inner: String = s.substr(p_open + 1, p_close - p_open - 1).strip_edges()
		var is_raw_key: bool = ("_" in inner)
		if not is_raw_key and not inner.is_empty():
			var ascii_only: bool = true
			for ci in range(inner.length()):
				var u: int = inner.unicode_at(ci)
				if not ((u >= 97 and u <= 122) or (u >= 48 and u <= 57) or u == 95 or u == 45):
					ascii_only = false
					break
			is_raw_key = ascii_only
		if is_raw_key:
			s = (s.substr(0, p_open).strip_edges() + " " + s.substr(p_close + 1).strip_edges()).strip_edges()
			p_open = s.find("(")
		else:
			p_open = s.find("(", p_close + 1)
	return s if not s.is_empty() else "房间"


var _scene_picker_is_formal: bool = false
var _scene_picker_current_path: String = ""


func set_formal_decor_mode(enabled: bool) -> void:
	is_formal_decor_mode = enabled
	if is_formal_decor_mode:
		if formal_decor_root == null:
			_build_formal_ui()
		is_terra_mode = false
		is_topology_mode = false
		is_grab_mode = false
		is_marquee_mode = false
		is_marquee_dragging = false
		is_paint_panel_open = false
		is_prefab_stamp_mode = false
		clear_inspected_target()
		_clear_and_free_ghost_root()
	else:
		if owned_decor != null:
			owned_decor.clear_selection(true)
			owned_decor.clear_light_preview()
	_apply_formal_vs_dev_visibility()
	if is_formal_decor_mode:
		refresh_formal_shelf()


func _apply_formal_vs_dev_visibility() -> void:
	var show_formal: bool = is_formal_decor_mode and is_open
	var show_dev: bool = (not is_formal_decor_mode) and is_open
	if formal_decor_root != null:
		formal_decor_root.visible = show_formal
	if top_bar != null:
		top_bar.visible = show_dev
	if bottom_panel != null:
		bottom_panel.visible = show_dev
	if paint_panel != null and not show_dev:
		paint_panel.visible = false
	if context_pill != null and not show_dev:
		context_pill.visible = false
	if context_leader != null:
		context_leader.visible = show_dev
	if marquee_box_panel != null and not show_dev:
		marquee_box_panel.visible = false
	if topology_overlay != null and not show_dev:
		topology_overlay.visible = false


func bind_formal_decor_runtime(world_session: Variant, item_policy: Variant, occupied_check_cb: Callable = Callable()) -> void:
	if formal_decor_root == null:
		_build_formal_ui()
	if owned_decor != null:
		owned_decor.bind_runtime(world_session, item_policy, occupied_check_cb)


func refresh_formal_shelf() -> void:
	if owned_decor != null:
		owned_decor.refresh_shelf()


func refresh_scene_buttons(active_idx: int = -1, is_formal: Variant = null, current_path: String = "") -> void:
	var formal_hint_provided: bool = false
	if active_idx >= 0:
		active_scene_btn_idx = active_idx
	if is_formal is bool:
		_scene_picker_is_formal = bool(is_formal)
		formal_hint_provided = true
	elif scene_loader != null and world_topology != null and not scene_loader.current_scene_path.is_empty():
		if not scene_loader.current_scene_path.begins_with("guest://"):
			_scene_picker_is_formal = world_topology.is_formal_path(scene_loader.current_scene_path)
			formal_hint_provided = true
	if formal_hint_provided and _scene_picker_is_formal != is_formal_decor_mode:
		set_formal_decor_mode(_scene_picker_is_formal)
	if not current_path.is_empty():
		_scene_picker_current_path = current_path
	elif scene_loader != null:
		_scene_picker_current_path = scene_loader.current_scene_path
	if scene_btns_box == null:
		return
	for c in scene_btns_box.get_children():
		scene_btns_box.remove_child(c)
		c.queue_free()
	var items: Array[Dictionary] = []
	if world_topology != null:
		items = world_topology.formal_scenes if _scene_picker_is_formal else world_topology.scenes
	else:
		items = ValleyWorldTopology.FORMAL_SCENES if _scene_picker_is_formal else ValleyWorldTopology.BUILTIN_SCENES
	if items.is_empty():
		return
	var cur_i := clampi(active_scene_btn_idx, 0, items.size() - 1)
	if not _scene_picker_current_path.is_empty():
		for ii in range(items.size()):
			if String(items[ii].get("path", "")) == _scene_picker_current_path:
				cur_i = ii
				break
	var cur_title := _sanitize_scene_picker_title(String(items[cur_i].get("title", "房间")))
	if " · " in cur_title:
		var pts := cur_title.split(" · ", false)
		cur_title = pts[pts.size() - 1]

	var picker := MenuButton.new()
	picker.flat = false
	picker.text = " " + cur_title + " ▾ "
	picker.tooltip_text = "切换房间"
	_style_button(picker, false, true)
	var popup := picker.get_popup()
	popup.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	if pixel_font != null:
		popup.add_theme_font_override("font", pixel_font)
	popup.add_theme_font_size_override("font_size", 12)

	if _scene_picker_is_formal:
		for fi in range(items.size()):
			var f_item: Dictionary = items[fi]
			popup.add_radio_check_item(_sanitize_scene_picker_title(String(f_item.get("title", ""))), fi)
			popup.set_item_checked(popup.item_count - 1, fi == cur_i)
		var cap_items: Array[Dictionary] = items.duplicate(true)
		popup.id_pressed.connect(func(idx: int) -> void:
			if idx >= 0 and idx < cap_items.size():
				emit_signal("request_switch_scene_path", String(cap_items[idx].get("path", "")))
		)
		scene_btns_box.add_child(picker)
		return

	var groups := {}
	for si in range(items.size()):
		var item: Dictionary = items[si]
		var home: String = item.get("parent", item.path)
		if world_topology != null:
			home = world_topology.upper_floors.get(home, home)
		if world_topology == null or not world_topology.room_doors.has(home):
			popup.add_radio_check_item(_sanitize_scene_picker_title(String(item.get("title", ""))), si)
			popup.set_item_checked(popup.item_count - 1, si == active_scene_btn_idx)
			continue
		if not groups.has(home):
			var group := PopupMenu.new()
			group.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
			if pixel_font != null:
				group.add_theme_font_override("font", pixel_font)
			group.add_theme_font_size_override("font_size", 12)
			group.id_pressed.connect(func(idx: int) -> void: emit_signal("request_switch_scene", idx))
			popup.add_submenu_node_item(_sanitize_scene_picker_title(world_topology.get_friendly_title(home)), group)
			groups[home] = group
		var menu: PopupMenu = groups[home]
		var name_s: String = _sanitize_scene_picker_title(String(item.title).trim_prefix(world_topology.get_friendly_title(home) + " · ")) if item.has("parent") else "主厅"
		menu.add_radio_check_item(name_s, si)
		menu.set_item_checked(menu.item_count - 1, si == active_scene_btn_idx)
	popup.id_pressed.connect(func(idx: int) -> void: emit_signal("request_switch_scene", idx))
	scene_btns_box.add_child(picker)


func _build_ui() -> void:
	_build_dev_ui()
	_build_formal_ui()
	_apply_formal_vs_dev_visibility()


func _build_formal_ui() -> void:
	if formal_decor_root != null:
		return
	owned_decor = OwnedDecorCtrl.new()
	formal_decor_root = owned_decor.setup(self)
	if formal_decor_root != null:
		add_child(formal_decor_root)


func _build_dev_ui() -> void:
	topology_overlay = UgcTopologyOverlay.new()
	topology_overlay.setup(scene_loader, scene_loader.capability_bus if scene_loader != null else null, world_topology, pixel_cam, pixel_font)
	add_child(topology_overlay)

	context_leader = ContextLeaderOverlay.new()
	context_leader.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	context_leader.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(context_leader)

	marquee_box_panel = Panel.new()
	marquee_box_panel.visible = false
	marquee_box_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mq_sb: StyleBoxFlat = StyleBoxFlat.new()
	mq_sb.bg_color = Color("#94D6A428")
	mq_sb.border_color = UI.COL_MINT
	mq_sb.set_border_width_all(2)
	mq_sb.set_corner_radius_all(6)
	marquee_box_panel.add_theme_stylebox_override("panel", mq_sb)
	add_child(marquee_box_panel)

	# 1. Pocket Mai 深色工作台单行工具栏 (16px 等边距)
	top_bar = UI.PocketShellPanel.new(true, 13, 10, 6)
	top_bar.anchor_left = 0.0
	top_bar.anchor_right = 1.0
	top_bar.anchor_top = 0.0
	top_bar.anchor_bottom = 0.0
	top_bar.offset_left = 16
	top_bar.offset_top = 12
	top_bar.offset_right = -16
	top_bar.offset_bottom = 60
	add_child(top_bar)

	var row1: HBoxContainer = HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	row1.alignment = BoxContainer.ALIGNMENT_CENTER
	top_bar.add_child(row1)

	scene_btns_box = HBoxContainer.new()
	scene_btns_box.add_theme_constant_override("separation", 4)
	row1.add_child(scene_btns_box)
	refresh_scene_buttons(0)

	var div_l := ColorRect.new()
	div_l.custom_minimum_size = Vector2(2, 20)
	div_l.color = UI.COL_DARK_RULE
	row1.add_child(div_l)

	var btn_b := UI.PocketKeyButton.new("cube", "摆放家具", true, "mint", Vector2(74, 36), false, "摆放")
	btn_b.text = "建造"
	btn_b.pressed.connect(activate_build_mode)
	btn_build_mode = btn_b
	row1.add_child(btn_build_mode)

	var btn_g := UI.PocketKeyButton.new("hand", "移动与点选", true, "normal", Vector2(74, 36), false, "移动")
	btn_g.text = "抓手"
	btn_g.pressed.connect(func() -> void: set_grab_mode(not is_grab_mode))
	btn_grab_mode = btn_g
	row1.add_child(btn_grab_mode)

	var btn_tr := UI.PocketKeyButton.new("roller", "墙地装修", true, "normal", Vector2(74, 36), false, "地形")
	btn_tr.text = "装修"
	btn_tr.pressed.connect(func() -> void: set_terra_mode(not is_terra_mode))
	btn_terra = btn_tr
	row1.add_child(btn_terra)

	var btn_ar := UI.PocketKeyButton.new("house_edit", "房间格局", true, "normal", Vector2(74, 36), false, "建筑")
	btn_ar.text = "房壳"
	btn_ar.pressed.connect(_toggle_arch_context_inspector)
	btn_arch_inspect = btn_ar
	row1.add_child(btn_arch_inspect)

	var btn_xr := UI.PocketKeyButton.new("xray", "透视：自动", true, "teal", Vector2(74, 36), false, "透视")
	btn_xr.text = "透视:自动"
	btn_xr.pressed.connect(cycle_xray_mode)
	btn_xray = btn_xr
	row1.add_child(btn_xray)

	var btn_mq := UI.PocketKeyButton.new("marquee", "框选组合", true, "normal", Vector2(74, 36), false, "框选")
	btn_mq.text = "框选"
	btn_mq.pressed.connect(func() -> void: set_marquee_mode(not is_marquee_mode))
	btn_marquee = btn_mq
	row1.add_child(btn_marquee)

	var btn_sp := UI.PocketKeyButton.new("stamp", "保存组合套装", true, "mint", Vector2(86, 36), false, "存组合")
	btn_sp.text = "存印章"
	btn_sp.visible = false
	btn_sp.pressed.connect(_capture_marquee_to_prefab_action)
	btn_save_prefab = btn_sp
	row1.add_child(btn_save_prefab)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(spacer)

	# 保留太阳前后微调引用防空指针，界面收敛为单颗时钟光线键 (支持点击切换与滚轮微调)
	btn_solar_prev = Button.new()
	btn_solar_prev.visible = false
	row1.add_child(btn_solar_prev)

	var btn_sb := UI.PocketKeyButton.new("sun", "切换光线", true, "normal", Vector2(86, 36), false, "10:30")
	btn_sb.text = "10:30"
	btn_sb.pressed.connect(func() -> void: emit_signal("request_adjust_solar_hour", 999.0))
	btn_sb.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			var mb_s := ev as InputEventMouseButton
			if mb_s.button_index == MOUSE_BUTTON_WHEEL_UP:
				emit_signal("request_adjust_solar_hour", 0.75)
				accept_event()
			elif mb_s.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				emit_signal("request_adjust_solar_hour", -0.75)
				accept_event()
	)
	btn_solar_badge = btn_sb
	row1.add_child(btn_solar_badge)

	btn_solar_next = Button.new()
	btn_solar_next.visible = false
	row1.add_child(btn_solar_next)

	var btn_tp := UI.PocketKeyButton.new("link_gear", "机关连线", true, "normal", Vector2(74, 36), false, "连线")
	btn_tp.text = "连线"
	btn_tp.pressed.connect(func() -> void: set_topology_mode(not is_topology_mode))
	btn_topology = btn_tp
	row1.add_child(btn_topology)

	var div_r := ColorRect.new()
	div_r.custom_minimum_size = Vector2(2, 20)
	div_r.color = UI.COL_DARK_RULE
	row1.add_child(div_r)

	var btn_un := UI.PocketKeyButton.new("undo", "撤销", true, "normal", Vector2(74, 36), false, "撤销")
	btn_un.text = "撤"
	btn_un.pressed.connect(perform_undo)
	btn_undo = btn_un
	row1.add_child(btn_undo)

	var btn_rd := UI.PocketKeyButton.new("redo", "重做", true, "normal", Vector2(74, 36), false, "重做")
	btn_rd.text = "重"
	btn_rd.pressed.connect(perform_redo)
	btn_redo = btn_rd
	row1.add_child(btn_redo)

	var btn_sv := UI.PocketKeyButton.new("save", "保存进度", true, "normal", Vector2(74, 36), false, "保存")
	btn_sv.text = "存"
	btn_sv.pressed.connect(_save_json_now)
	btn_save_world = btn_sv
	row1.add_child(btn_save_world)

	var btn_ex := UI.PocketKeyButton.new("check", "完成装修", true, "coral", Vector2(74, 36), false, "完成")
	btn_ex.text = "退出"
	btn_ex.pressed.connect(func() -> void: set_workbench_open(false))
	btn_exit_workbench = btn_ex
	row1.add_child(btn_exit_workbench)

	# 2. 选中目标旁情境浮动小工具条 (Context Inspector Pill)
	context_pill = UI.PocketShellPanel.new(true, 12, 8, 6)
	context_pill.visible = false
	add_child(context_pill)

	var cp_vbox: VBoxContainer = VBoxContainer.new()
	cp_vbox.add_theme_constant_override("separation", 5)
	context_pill.add_child(cp_vbox)

	var cp_head: HBoxContainer = HBoxContainer.new()
	cp_head.add_theme_constant_override("separation", 6)
	cp_head.alignment = BoxContainer.ALIGNMENT_CENTER
	cp_vbox.add_child(cp_head)

	context_title_lbl = _make_label("", "#EFE8D8", 12)
	cp_head.add_child(context_title_lbl)

	context_badge_lbl = _make_label("", "#94D6A4", 12)
	context_badge_lbl.visible = false
	cp_head.add_child(context_badge_lbl)
	var cp_spacer := Control.new()
	cp_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cp_head.add_child(cp_spacer)

	var btn_cp_close := UI.PocketKeyButton.new("close", "收起", true, "normal", Vector2(24, 24), true)
	btn_cp_close.corner_radius = 6
	btn_cp_close.pressed.connect(clear_inspected_target)
	cp_head.add_child(btn_cp_close)

	context_actions_box = HBoxContainer.new()
	context_actions_box.add_theme_constant_override("separation", 4)
	cp_vbox.add_child(context_actions_box)

	# 3. 悬浮色卡涂装工作条 (贴合在缩略图抽屉正上方)
	paint_panel = UI.PocketShellPanel.new(true, 12, 10, 6)
	paint_panel.visible = false
	paint_panel.anchor_left = 0.0
	paint_panel.anchor_right = 1.0
	paint_panel.anchor_top = 1.0
	paint_panel.anchor_bottom = 1.0
	paint_panel.offset_left = 16
	paint_panel.offset_right = -16
	paint_panel.offset_top = -196
	paint_panel.offset_bottom = -152
	add_child(paint_panel)

	var p_hbox: HBoxContainer = HBoxContainer.new()
	p_hbox.add_theme_constant_override("separation", 6)
	p_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	paint_panel.add_child(p_hbox)

	paint_slots_box = HBoxContainer.new()
	paint_slots_box.add_theme_constant_override("separation", 4)
	p_hbox.add_child(paint_slots_box)

	var sw_scroll: ScrollContainer = ScrollContainer.new()
	sw_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sw_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sw_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	sw_scroll.custom_minimum_size = Vector2(0, 28)
	p_hbox.add_child(sw_scroll)

	paint_swatches_box = HBoxContainer.new()
	paint_swatches_box.add_theme_constant_override("separation", 3)
	sw_scroll.add_child(paint_swatches_box)

	var btn_reset_paint := UI.PocketKeyButton.new("undo", "恢复原色", true, "normal", Vector2(30, 28), true)
	btn_reset_paint.corner_radius = 7
	btn_reset_paint.pressed.connect(func() -> void:
		active_custom_remap.clear()
		_rebuild_paint_panel()
		_refresh_ghost_mesh()
		_refresh_status_text()
	)
	p_hbox.add_child(btn_reset_paint)

	# 4. 底部等轴像素缩略图抽屉 (深色外壳 + 下沉点阵液晶屏)
	bottom_panel = UI.PocketShellPanel.new(true, 14, 10, 8)
	bottom_panel.anchor_left = 0.0
	bottom_panel.anchor_right = 1.0
	bottom_panel.anchor_top = 1.0
	bottom_panel.anchor_bottom = 1.0
	bottom_panel.offset_left = 16
	bottom_panel.offset_right = -16
	bottom_panel.offset_top = -148
	bottom_panel.offset_bottom = -12
	add_child(bottom_panel)

	var b_vbox: VBoxContainer = VBoxContainer.new()
	b_vbox.add_theme_constant_override("separation", 6)
	bottom_panel.add_child(b_vbox)

	var header_row: HBoxContainer = HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 5)
	header_row.alignment = BoxContainer.ALIGNMENT_CENTER
	b_vbox.add_child(header_row)

	cat_tabs_box = HBoxContainer.new()
	cat_tabs_box.add_theme_constant_override("separation", 4)
	header_row.add_child(cat_tabs_box)

	active_cat_badge_lbl = _make_label("", "#CFC7B4", 12)
	header_row.add_child(active_cat_badge_lbl)

	var h_spacer := Control.new()
	h_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(h_spacer)

	search_input = LineEdit.new()
	search_input.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	search_input.placeholder_text = "搜索全部家具"
	search_input.tooltip_text = "回车选第一件"
	search_input.custom_minimum_size = Vector2(154, 28)
	search_input.focus_mode = Control.FOCUS_CLICK
	if pixel_font != null:
		search_input.add_theme_font_override("font", pixel_font)
	search_input.add_theme_font_size_override("font_size", 12)
	search_input.add_theme_color_override("font_color", UI.COL_DARK_TEXT)
	search_input.add_theme_color_override("font_placeholder_color", UI.COL_DARK_DIM)
	var le_sb: StyleBoxFlat = _make_panel_style("#282A25", "#3E453E", 8, 3, 8)
	var le_focus: StyleBoxFlat = _make_panel_style("#242924", "#94D6A4", 8, 3, 8)
	search_input.add_theme_stylebox_override("normal", le_sb)
	search_input.add_theme_stylebox_override("focus", le_focus)
	search_input.text_changed.connect(_filter_drawer)
	search_input.text_submitted.connect(_submit_drawer_search)
	header_row.add_child(search_input)

	var btn_cs := UI.PocketKeyButton.new("close", "清空搜索", true, "normal", Vector2(28, 28), true)
	btn_cs.corner_radius = 7
	btn_cs.text = "×"
	btn_cs.visible = false
	btn_cs.pressed.connect(func() -> void:
		if search_input != null and search_input.has_focus():
			search_input.release_focus()
		set_drawer_search_filter("")
	)
	btn_clear_search = btn_cs
	header_row.add_child(btn_clear_search)

	var btn_pt := UI.PocketKeyButton.new("palette", "自由换色", true, "normal", Vector2(60, 30), false, "换色")
	btn_pt.corner_radius = 8
	btn_pt.text = "涂装"
	btn_pt.pressed.connect(func() -> void: toggle_paint_studio(-1))
	btn_paint_toggle = btn_pt
	header_row.add_child(btn_paint_toggle)

	var btn_bm := UI.PocketKeyButton.new("tree", "切换季节", true, "normal", Vector2(60, 30), false, "季节")
	btn_bm.corner_radius = 8
	btn_bm.text = "季节"
	btn_bm.pressed.connect(func() -> void: emit_signal("request_cycle_biome"))
	btn_biome = btn_bm
	header_row.add_child(btn_biome)

	var btn_wt := UI.PocketKeyButton.new("sun", "切换天气", true, "normal", Vector2(60, 30), false, "天气")
	btn_wt.corner_radius = 8
	btn_wt.text = "天气"
	btn_wt.pressed.connect(func() -> void: emit_signal("request_cycle_weather"))
	btn_weather = btn_wt
	header_row.add_child(btn_weather)

	# 保留内部状态节点供自动化测试断言读取，不在玩家视野展示描述性开发文本
	btn_chem_toggle = Button.new()
	btn_chem_toggle.visible = false
	btn_chem_toggle.pressed.connect(_toggle_context_chemistry_action)
	header_row.add_child(btn_chem_toggle)

	status_label = _make_label("", "#A8A090", 12)
	status_label.visible = false
	header_row.add_child(status_label)

	var lcd_strip := UI.PocketLcdPanel.new(true, 10, 6, 5)
	b_vbox.add_child(lcd_strip)

	var strip_hbox := HBoxContainer.new()
	strip_hbox.add_theme_constant_override("separation", 6)
	strip_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	lcd_strip.add_child(strip_hbox)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.custom_minimum_size = Vector2(0, 76)
	scroll.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				scroll.scroll_horizontal = maxi(0, scroll.scroll_horizontal - 96)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				scroll.scroll_horizontal += 96
	)

	drawer_scroll = scroll
	var btn_scr_l := UI.PocketKeyButton.new("chevron_left", "向左翻页", true, "normal", Vector2(24, 68), true)
	btn_scr_l.pressed.connect(func() -> void: scroll.scroll_horizontal = maxi(0, scroll.scroll_horizontal - maxi(80, int(scroll.size.x / 80) * 80)))
	strip_hbox.add_child(btn_scr_l)

	strip_hbox.add_child(scroll)

	var btn_scr_r := UI.PocketKeyButton.new("chevron_right", "向右翻页", true, "normal", Vector2(24, 68), true)
	btn_scr_r.pressed.connect(func() -> void: scroll.scroll_horizontal += maxi(80, int(scroll.size.x / 80) * 80))
	strip_hbox.add_child(btn_scr_r)
	var bar := scroll.get_h_scroll_bar()
	var update_arrows := func(_value: float = 0.0) -> void:
		btn_scr_l.disabled = bar.value <= bar.min_value
		btn_scr_r.disabled = bar.value + bar.page >= bar.max_value
	bar.changed.connect(update_arrows)
	bar.value_changed.connect(update_arrows)
	update_arrows.call()

	drawer_items_box = HBoxContainer.new()
	drawer_items_box.add_theme_constant_override("separation", 6)
	scroll.add_child(drawer_items_box)

	toast_label = _make_label("", "#EFE8D8", 12)
	toast_label.position = Vector2(20, 68)
	add_child(toast_label)


func _refresh_category_tab_tones() -> void:
	if is_terra_mode or is_topology_mode or cat_tabs_box == null or catalog == null:
		return
	var children := cat_tabs_box.get_children()
	if children.size() != catalog.categories.size():
		return
	for i in range(children.size()):
		if children[i] is UI.PocketKeyButton:
			var cid := String((catalog.categories[i] as Dictionary).get("id", ""))
			var on := (not is_grab_mode) and drawer_search_query.is_empty() and (i == active_cat_idx)
			var kb := children[i] as UI.PocketKeyButton
			kb.tone = ("teal" if cid == "wall_mount" else "mint") if on else "normal"
			kb.queue_redraw()


func set_drawer_search_filter(query: String) -> void:
	if search_input != null:
		search_input.text = query.strip_edges()
	_filter_drawer(query)


func _filter_drawer(query: String) -> void:
	drawer_search_query = query.strip_edges()
	drawer_scroll.scroll_horizontal = 0
	if btn_clear_search != null:
		btn_clear_search.visible = not drawer_search_query.is_empty()
	_refresh_category_tab_tones()
	_rebuild_drawer_items()


func _submit_drawer_search(_query: String) -> void:
	if drawer_search_query.is_empty() or drawer_items_box.get_child_count() == 0:
		return
	var first := drawer_items_box.get_child(0) as Button
	if first != null:
		search_input.release_focus()
		first.pressed.emit()


# 同一帧内可能连续切换模式、分类和选中物。立刻移出旧卡片，保证计数与回车选择都指向新结果。
func _clear_drawer_row(row: HBoxContainer) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()


func _make_thumbnail_card(
	item_key: String,
	raw_title: String,
	_badge_txt: String,
	_badge_hex: String,
	_tooltip_s: String,
	is_selected: bool,
	on_click: Callable,
	is_wall_card: bool = false
) -> Button:
	var card: Button = Button.new()
	card.custom_minimum_size = Vector2(74, 74)
	card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var clean_tip := raw_title.replace("UGC·", "").replace("自制·", "").replace("印章·", "").strip_edges()
	card.tooltip_text = (clean_tip + "（贴墙）") if is_wall_card else clean_tip
	card.focus_mode = Control.FOCUS_NONE
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	# 提亮深色木家具衬底对比度 + 2px 阶梯像素倒角底座
	var bg_c := (Color("#375F5B") if is_wall_card else Color("#436148")) if is_selected else Color("#363C35")
	var bd_c := (UI.COL_TEAL if is_wall_card else UI.COL_MINT) if is_selected else Color("#4C544B")
	var hi_c := (UI.COL_TEAL_HI if is_wall_card else UI.COL_MINT_HI) if is_selected else Color("#485047")
	var hv_bg_c := (Color("#406E69") if is_wall_card else Color("#4E7054")) if is_selected else Color("#434A42")
	var hv_bd_c := UI.COL_TEAL if is_wall_card else UI.COL_MINT

	var sb_n := UI.make_pixel_tile_style(bg_c, bd_c, hi_c, 4)
	var sb_h := UI.make_pixel_tile_style(hv_bg_c, hv_bd_c, hi_c, 4)
	card.add_theme_stylebox_override("normal", sb_n)
	card.add_theme_stylebox_override("hover", sb_h)
	card.add_theme_stylebox_override("pressed", sb_h)

	# 暖调受光展示圆盘衬托深色胡桃木/铸铁家具轮廓
	var mat_disc := Control.new()
	mat_disc.position = Vector2(15, 48)
	mat_disc.size = Vector2(44, 14)
	mat_disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var disc_c := Color(0.82, 0.94, 0.85, 0.18) if is_selected else Color(0.92, 0.89, 0.80, 0.12)
	mat_disc.draw.connect(func() -> void:
		mat_disc.draw_rect(Rect2(6, 2, 32, 10), disc_c, true)
		mat_disc.draw_rect(Rect2(2, 4, 40, 6), disc_c, true)
	)
	card.add_child(mat_disc)

	var tex_rect: TextureRect = TextureRect.new()
	tex_rect.position = Vector2(5, 4)
	tex_rect.size = Vector2(64, 64)
	tex_rect.texture = thumb_baker.get_icon_texture(item_key) if thumb_baker != null else null
	tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(tex_rect)

	if is_wall_card:
		var wall_ic := TextureRect.new()
		wall_ic.position = Vector2(56, 5)
		wall_ic.size = Vector2(12, 12)
		wall_ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		wall_ic.texture = UI.get_icon("window", UI.COL_TEAL if not is_selected else Color("#E6FAF8"), 12)
		wall_ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(wall_ic)

	card.mouse_entered.connect(func() -> void:
		UI.play_sfx("hover", card)
		tex_rect.position.y = 2.0
	)
	card.mouse_exited.connect(func() -> void:
		tex_rect.position.y = 4.0
	)
	card.pressed.connect(func() -> void:
		UI.play_sfx("press", card)
		on_click.call()
	)
	return card


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if grabbed_node != null:
			_cancel_active_grab()
		_finalize_active_paint_or_terra_stroke()
		is_brush_dragging = false
		is_terra_dragging = false
		is_marquee_dragging = false
		if marquee_box_panel != null:
			marquee_box_panel.visible = false


func _push_history(cmd: Dictionary) -> void:
	history_ctrl.push_history(cmd)
	_refresh_history_buttons()


func clear_history() -> void:
	history_ctrl.clear_history()
	_refresh_history_buttons()


func get_history_counts() -> Dictionary:
	return history_ctrl.get_history_counts()


func _refresh_history_buttons() -> void:
	if owned_decor != null:
		owned_decor._refresh_undo_button()
	if btn_undo != null:
		btn_undo.text = "撤%d" % undo_stack.size() if not undo_stack.is_empty() else "撤"
		if btn_undo is UI.PocketKeyButton:
			var ku := btn_undo as UI.PocketKeyButton
			ku.corner_badge = str(undo_stack.size()) if not undo_stack.is_empty() else ""
			ku.disabled = undo_stack.is_empty()
			ku.queue_redraw()
	if btn_redo != null:
		btn_redo.text = "重%d" % redo_stack.size() if not redo_stack.is_empty() else "重"
		if btn_redo is UI.PocketKeyButton:
			var kr := btn_redo as UI.PocketKeyButton
			kr.corner_badge = str(redo_stack.size()) if not redo_stack.is_empty() else ""
			kr.disabled = redo_stack.is_empty()
			kr.queue_redraw()


func _count_links_for_uid(uid: String) -> int:
	if uid.is_empty() or scene_loader == null or scene_loader.capability_bus == null:
		return 0
	var cnt: int = 0
	for lnk in scene_loader.capability_bus.asset_links:
		if String(lnk.get("source_uid", "")) == uid or String(lnk.get("target_uid", "")) == uid:
			cnt += 1
	return cnt


func execute_nondestructive_transform(
	inst_uid: String,
	new_pos: Vector3,
	new_rot_y: float,
	new_mirror_x: bool,
	record_undo: bool = true
) -> Dictionary:
	if scene_loader == null:
		return {"ok": false, "msg": "scene_loader missing"}
	var rec: Dictionary = scene_loader.find_record_by_uid(inst_uid)
	if rec.is_empty():
		return {"ok": false, "msg": "Asset not found: " + inst_uid}
	var inst: Node3D = rec.get("node", null)
	if not is_instance_valid(inst):
		return {"ok": false, "msg": "Invalid node for: " + inst_uid}
	var before_snap: Dictionary = ValleySceneLoader.capture_node_transform_snapshot(inst)
	var d: Dictionary = rec.get("data", {})
	var bid_tr: String = String(d.get("id", ""))
	if _is_wall_only_block(bid_tr):
		var cur_rot: float = float(d.get("rot_y", inst.rotation_degrees.y))
		var rot_delta: float = absf(fposmod(new_rot_y - cur_rot + 180.0, 360.0) - 180.0)
		if new_pos.distance_to(inst.position) <= 0.01 and rot_delta > 0.5:
			return {"ok": false, "reason": "wall_mount_auto_oriented", "msg": "墙挂家具自动贴合墙面朝向，无需手动旋转"}
	var res: Dictionary = scene_loader.transform_placed_block(
		inst,
		new_pos,
		new_rot_y,
		new_mirror_x,
		String(d.get("attached_bldg", "")),
		String(d.get("attached_face", "")),
		true,
		true
	)
	if not res.get("ok", false):
		return res
	var after_snap: Dictionary = ValleySceneLoader.capture_node_transform_snapshot(inst)
	if record_undo:
		_push_history({
			"op": "transform",
			"inst_uid": inst_uid,
			"before": before_snap,
			"after": after_snap
		})
	res["preserved_links"] = _count_links_for_uid(inst_uid)
	res["undo_depth"] = undo_stack.size()
	return res


func _rebuild_paint_panel() -> void:
	if paint_slots_box == null or paint_swatches_box == null:
		return
	for c in paint_slots_box.get_children():
		paint_slots_box.remove_child(c)
		c.queue_free()
	for c in paint_swatches_box.get_children():
		paint_swatches_box.remove_child(c)
		c.queue_free()
	if not is_paint_panel_open or is_prefab_stamp_mode or not catalog.has_block(active_block_id):
		return

	var src_ramps: Array[String] = catalog.get_paintable_source_ramps(active_block_id)
	if src_ramps.is_empty():
		paint_slots_box.add_child(_make_label("固定配色", "#A8A090", 12))
		return
	active_paint_slot_idx = clampi(active_paint_slot_idx, 0, src_ramps.size() - 1)
	var cur_src: String = src_ramps[active_paint_slot_idx]
	var cur_dst: String = String(active_custom_remap.get(cur_src, cur_src))

	for si in range(src_ramps.size()):
		var sr: String = src_ramps[si]
		var mapped_r: String = String(active_custom_remap.get(sr, sr))
		var sbtn: Button = Button.new()
		sbtn.text = "部位 %d" % (si + 1)
		_style_button(sbtn, si == active_paint_slot_idx, true)
		var col_preview_c: Color = catalog.ramp_base_colors.get(mapped_r, Color("#E2D6C3"))
		if si != active_paint_slot_idx:
			sbtn.add_theme_color_override("font_color", col_preview_c.lightened(0.28))
		var cap_si: int = si
		sbtn.pressed.connect(func() -> void:
			active_paint_slot_idx = cap_si
			_rebuild_paint_panel()
		)
		paint_slots_box.add_child(sbtn)

	for r_name in catalog.paintable_ramps:
		var sw_btn: Button = Button.new()
		sw_btn.custom_minimum_size = Vector2(22, 22)
		sw_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var sw_col: Color = catalog.ramp_base_colors.get(r_name, Color("#D9CAB4"))
		var is_cur: bool = (r_name == cur_dst)
		var sb_n: StyleBoxFlat = StyleBoxFlat.new()
		sb_n.bg_color = sw_col
		sb_n.border_color = Color("#FFFDF5") if is_cur else Color("#422A2D")
		sb_n.set_border_width_all(3 if is_cur else 1)
		sb_n.set_corner_radius_all(5)
		sw_btn.add_theme_stylebox_override("normal", sb_n)
		sw_btn.add_theme_stylebox_override("hover", sb_n)
		sw_btn.add_theme_stylebox_override("pressed", sb_n)
		sw_btn.focus_mode = Control.FOCUS_NONE
		var cap_dst: String = r_name
		sw_btn.pressed.connect(func() -> void:
			if cap_dst == cur_src:
				active_custom_remap.erase(cur_src)
			else:
				active_custom_remap[cur_src] = cap_dst
			_rebuild_paint_panel()
			_refresh_ghost_mesh()
			_refresh_status_text()
		)
		paint_swatches_box.add_child(sw_btn)


func apply_room_finishes(edits: Dictionary) -> Dictionary:
	return indoor_decor_ctrl.apply_room_finishes(self, scene_loader, edits)


func _refresh_finishes_drawer() -> void:
	if is_open and is_terra_mode and indoor_brush_target == "finishes" and scene_loader.is_indoor_scene:
		_rebuild_mode_drawer()


func _on_finish_choice(index: int, field: String, ids: Array) -> void:
	var edit := {}
	edit[field] = ids[index]
	apply_room_finishes(edit)


func _build_finishes_drawer() -> void:
	var active := RoomShellBuilder.Finishes.read(scene_loader.room_spec)
	for field in RoomShellBuilder.Finishes.LABELS:
		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		var title := _make_label(RoomShellBuilder.Finishes.LABELS[field], "#EFE8D8")
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(title)
		var pick := OptionButton.new()
		pick.name = field
		pick.custom_minimum_size = Vector2(138, 32)
		pick.fit_to_longest_item = false
		_style_button(pick, active.has(field))
		pick.get_popup().canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
		if pixel_font != null:
			pick.get_popup().add_theme_font_override("font", pixel_font)
		pick.get_popup().add_theme_font_size_override("font_size", 12)
		var options := RoomShellBuilder.Finishes.choices(field)
		var ids := [""] + options.keys()
		pick.add_item("跟随主题")
		for key in options:
			if field in ["motif", "laying"]:
				pick.add_item(options[key])
			else:
				var swatch := Image.create(14, 14, false, Image.FORMAT_RGBA8)
				var color: Color = Color(RoomShellBuilder.get_theme_by_id(key).wood_primary) if field == "floor" else catalog.ramp_base_colors.get(key, Color.WHITE)
				swatch.fill(color)
				pick.add_icon_item(ImageTexture.create_from_image(swatch), options[key])
		pick.select(ids.find(active.get(field, "")))
		pick.item_selected.connect(_on_finish_choice.bind(field, ids))
		column.add_child(pick)
		drawer_items_box.add_child(column)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 6)
	var roll := UI.PocketKeyButton.new("dice", "换一套搭配", true, "mint", Vector2(86, 44), false, "换一套")
	roll.pressed.connect(func() -> void:
		var seed_value := int(active.get("seed", scene_loader.current_scene_path.hash() % 100000))
		apply_room_finishes({"seed": (seed_value + 1) % 2147483647})
	)
	actions.add_child(roll)
	var reset := UI.PocketKeyButton.new("undo", "恢复默认主题", true, "normal", Vector2(98, 44), false, "恢复默认")
	reset.pressed.connect(func() -> void: apply_room_finishes({}))
	actions.add_child(reset)
	drawer_items_box.add_child(actions)


func _rebuild_mode_drawer() -> void:
	if search_input != null:
		search_input.visible = (not is_topology_mode) and (not is_terra_mode)
	if btn_clear_search != null:
		btn_clear_search.visible = (not is_topology_mode) and (not is_terra_mode) and (not drawer_search_query.is_empty())

	if is_topology_mode:
		if active_cat_badge_lbl != null:
			var l_cnt: int = scene_loader.capability_bus.asset_links.size() if (scene_loader != null and scene_loader.capability_bus != null) else 0
			active_cat_badge_lbl.text = "  机关连线 · %d" % l_cnt
		_clear_drawer_row(cat_tabs_box)

		var col_on: bool = topology_overlay != null and topology_overlay.show_collision_wireframes
		var col_btn := UI.PocketKeyButton.new("cube", "碰撞框", true, "mint" if col_on else "normal", Vector2(84, 30), false, "碰撞框")
		col_btn.corner_radius = 8
		col_btn.pressed.connect(func() -> void:
			if topology_overlay != null:
				topology_overlay.show_collision_wireframes = not topology_overlay.show_collision_wireframes
				topology_overlay.queue_redraw()
			_rebuild_mode_drawer()
			_refresh_status_text()
		)
		cat_tabs_box.add_child(col_btn)

		var nav_on: bool = topology_overlay != null and topology_overlay.show_nav_graph
		var nav_btn := UI.PocketKeyButton.new("map", "可行走网格", true, "mint" if nav_on else "normal", Vector2(84, 30), false, "寻路网")
		nav_btn.corner_radius = 8
		nav_btn.pressed.connect(func() -> void:
			if topology_overlay != null:
				topology_overlay.nav_graph = nav_graph
				topology_overlay.show_nav_graph = not topology_overlay.show_nav_graph
				topology_overlay.queue_redraw()
			_rebuild_mode_drawer()
			_refresh_status_text()
		)
		cat_tabs_box.add_child(nav_btn)

		var btn_exp := UI.PocketKeyButton.new("share", "导出蓝图至剪贴板", true, "normal", Vector2(32, 30), true)
		btn_exp.corner_radius = 8
		btn_exp.pressed.connect(func() -> void:
			_export_ugc_json_to_bridge()
			btn_exp.flash_checkmark(1.1)
		)
		cat_tabs_box.add_child(btn_exp)

		var btn_imp := UI.PocketKeyButton.new("folder", "从剪贴板读取蓝图", true, "normal", Vector2(32, 30), true)
		btn_imp.corner_radius = 8
		btn_imp.pressed.connect(_import_ugc_json_from_bridge)
		cat_tabs_box.add_child(btn_imp)

		var back_b0 := UI.PocketKeyButton.new("close", "返回家具抽屉", true, "normal", Vector2(32, 30), true)
		back_b0.corner_radius = 8
		back_b0.pressed.connect(func() -> void: set_topology_mode(false))
		cat_tabs_box.add_child(back_b0)

		_clear_drawer_row(drawer_items_box)

		if scene_loader != null and not scene_loader.is_indoor_scene:
			var btn_mk_room := UI.PocketKeyButton.new("home", "为大门创建室内房间", true, "mint", Vector2(146, 66), false, "生成新房间")
			btn_mk_room.pressed.connect(_spawn_linked_interior_for_target_door_action)
			drawer_items_box.add_child(btn_mk_room)

		if scene_loader != null and scene_loader.capability_bus != null:
			for lnk in scene_loader.capability_bus.asset_links:
				if String(lnk.get("when_signal", "")) == "on_vacated":
					continue
				var tu: String = String(lnk.get("target_uid", ""))
				var act_id: String = String(lnk.get("do_action", ""))
				var t_rec: Dictionary = scene_loader.find_record_by_uid(tu)
				var t_bid := String((t_rec.get("data", {}) as Dictionary).get("id", tu))
				var t_lbl := _shorten_card_title(String(catalog.get_block(t_bid).get("label", t_bid)), 6)
				var lbtn := UI.PocketKeyButton.new("bolt", "测试联动", true, "normal", Vector2(118, 66), false, t_lbl)
				lbtn.pressed.connect(func() -> void:
					scene_loader.capability_bus.invoke_asset_action(scene_loader, tu, act_id, {}, 0)
					scene_loader.capability_bus.link_pulse_timers[String(lnk.get("id", ""))] = 1.65
					_refresh_status_text()
				)
				drawer_items_box.add_child(lbtn)
		return

	if is_terra_mode:
		_clear_drawer_row(cat_tabs_box)
		_clear_drawer_row(drawer_items_box)

		if active_cat_badge_lbl != null:
			active_cat_badge_lbl.text = "  墙地装修" if (scene_loader != null and scene_loader.is_indoor_scene) else "  地形改造"
		if scene_loader != null and scene_loader.is_indoor_scene:
			var mode_defs: Array[Dictionary] = [
				{"id": "finishes", "icon": "sliders", "label": "整屋配色"},
				{"id": "floor", "icon": "roller", "label": "地板分区"},
				{"id": "wall", "icon": "arch", "label": "墙纸分区"},
				{"id": "window", "icon": "window", "label": "开窗采光"}
			]
			for md in mode_defs:
				var mid: String = String(md["id"])
				var mbtn := UI.PocketKeyButton.new(
					String(md["icon"]),
					String(md["label"]),
					true,
					"mint" if indoor_brush_target == mid else "normal",
					Vector2(88, 30),
					false,
					String(md["label"])
				)
				mbtn.corner_radius = 8
				var cap_m: String = mid
				mbtn.pressed.connect(func() -> void:
					indoor_brush_target = cap_m
					_sync_grid_overlay_shader()
					_rebuild_mode_drawer()
					_refresh_status_text()
				)
				cat_tabs_box.add_child(mbtn)

			var clr_z_btn := UI.PocketKeyButton.new("trash", "清空分区", true, "normal", Vector2(84, 30), false, "清空分区")
			clr_z_btn.corner_radius = 8
			clr_z_btn.pressed.connect(func() -> void:
				clear_indoor_zones(true)
			)
			cat_tabs_box.add_child(clr_z_btn)

			var back_in_btn := UI.PocketKeyButton.new("chevron_left", "返回家具", true, "normal", Vector2(84, 30), false, "返回家具")
			back_in_btn.corner_radius = 8
			back_in_btn.pressed.connect(func() -> void: set_terra_mode(false))
			cat_tabs_box.add_child(back_in_btn)

			if indoor_brush_target == "finishes":
				_build_finishes_drawer()
			elif indoor_brush_target == "window":
				var win_ids: Array[String] = ["ugc_indoor_daylight_window", "in_window_curtains_large", "window_bay_oriel", "window_round_rose"]
				for wid in win_ids:
					if not catalog.has_block(wid):
						continue
					var wm: Dictionary = catalog.get_block(wid)
					var wlbl: String = String(wm.get("label", wid))
					var cap_wid: String = wid
					var wcard: Button = _make_thumbnail_card(
						wid,
						wlbl,
						"",
						"",
						wlbl,
						indoor_window_style_id == wid,
						func() -> void:
							indoor_window_style_id = cap_wid
							_rebuild_mode_drawer()
							_refresh_status_text()
					)
					drawer_items_box.add_child(wcard)
			else:
				for th_d in RoomShellBuilder.ROOM_THEMES:
					var tid_in: String = String(th_d["id"])
					var t_lbl: String = String(th_d["label"])
					var sw_btn: Button = Button.new()
					sw_btn.custom_minimum_size = Vector2(116, 68)
					sw_btn.text = t_lbl
					sw_btn.tooltip_text = t_lbl
					var sel_th: bool = (indoor_brush_theme == tid_in)
					_style_button(sw_btn, sel_th, false, String(th_d.get("wood_border", "#5E7E62")) if sel_th else "")
					var cap_th: String = tid_in
					sw_btn.pressed.connect(func() -> void:
						indoor_brush_theme = cap_th
						_rebuild_mode_drawer()
						_refresh_status_text()
					)
					drawer_items_box.add_child(sw_btn)
		else:
			var back_btn := UI.PocketKeyButton.new("chevron_left", "返回家具", true, "normal", Vector2(84, 30), false, "返回家具")
			back_btn.corner_radius = 8
			back_btn.pressed.connect(func() -> void: set_terra_mode(false))
			cat_tabs_box.add_child(back_btn)

			for td in TERRA_TOOLS:
				var tid: String = String(td["id"])
				var ibtn: Button = Button.new()
				ibtn.custom_minimum_size = Vector2(108, 68)
				ibtn.text = String(td["short"])
				ibtn.tooltip_text = String(td["tip"])
				_style_button(ibtn, tid == active_terra_tool)
				var cap_tid: String = tid
				ibtn.pressed.connect(func() -> void:
					active_terra_tool = cap_tid
					_rebuild_mode_drawer()
					_refresh_status_text()
				)
				drawer_items_box.add_child(ibtn)
	else:
		_select_category(active_cat_idx)


const CATEGORY_LABELS := {
	"outdoor_arch": "外景", "door_window_roof": "门廊", "wall_mount": "墙挂",
	"indoor_furniture": "起居", "kitchen_study": "餐厨", "wall_surface_prop": "摆件",
	"terrain_flora": "花草", "nature_yard": "庭院", "external_import": "导入",
	"ugc_procedural": "手作", "ugc_prefab": "组合",
}


func _sync_category_for_block(block_id: String) -> void:
	if catalog == null:
		return
	for i in range(catalog.categories.size()):
		var cid: String = String((catalog.categories[i] as Dictionary).get("id", ""))
		if _block_belongs_to_drawer_tab(block_id, cid):
			active_cat_idx = i
			return


func _sync_category_for_prefab() -> void:
	if catalog == null:
		return
	for i in range(catalog.categories.size()):
		if String((catalog.categories[i] as Dictionary).get("id", "")) == "ugc_prefab":
			active_cat_idx = i
			return


func _select_category(cat_idx: int) -> void:
	if catalog.categories.is_empty():
		return
	active_cat_idx = posmod(cat_idx, catalog.categories.size())

	_clear_drawer_row(cat_tabs_box)
	for i in range(catalog.categories.size()):
		var cat_d: Dictionary = catalog.categories[i]
		var cid: String = String(cat_d.get("id", ""))
		var clbl: String = String(cat_d.get("label", "分类"))
		var tab_active: bool = (not is_grab_mode) and drawer_search_query.is_empty() and (i == active_cat_idx)
		var tab_tone := ("teal" if cid == "wall_mount" else "mint") if tab_active else "normal"
		var short_name := String(CATEGORY_LABELS.get(cid, clbl.left(2)))
		var tbtn := UI.PocketKeyButton.new(
			UI.category_icon_name(cid),
			UI.category_short_tip(cid, clbl),
			true,
			tab_tone,
			Vector2(56, 30), false, short_name
		)
		tbtn.corner_radius = 8
		tbtn.text = clbl
		var cap_i: int = i
		tbtn.pressed.connect(func() -> void:
			if search_input != null and search_input.has_focus():
				search_input.release_focus()
			if is_grab_mode or is_marquee_mode:
				activate_build_mode()
			drawer_scroll.scroll_horizontal = 0
			if not drawer_search_query.is_empty():
				drawer_search_query = ""
				if search_input != null:
					search_input.text = ""
				if btn_clear_search != null:
					btn_clear_search.visible = false
			_select_category(cap_i)
		)
		cat_tabs_box.add_child(tbtn)

	_rebuild_drawer_items()


func _matches_drawer_search(id_str: String, label_str: String, q_lower: String) -> bool:
	if q_lower.is_empty():
		return true
	return (q_lower in id_str.to_lower()) or (q_lower in label_str.to_lower())


func _rebuild_drawer_items() -> void:
	if is_terra_mode or is_topology_mode:
		return
	_clear_drawer_row(drawer_items_box)
	if catalog.categories.is_empty():
		return

	_drawer_has_selection = false
	var q_lower: String = drawer_search_query.to_lower()
	var is_global_search: bool = not q_lower.is_empty()
	var target_cat_id: String = String((catalog.categories[active_cat_idx] as Dictionary).get("id", ""))

	# A. 组合预制印章分类 (或全局搜索命中预制件)
	if target_cat_id == "ugc_prefab" or is_global_search:
		if target_cat_id == "ugc_prefab" and not is_global_search:
			if is_paint_panel_open:
				toggle_paint_studio(0)
			is_prefab_stamp_mode = true
		var first_pf: String = ""
		if catalog.prefab_mgr != null:
			for pid in catalog.prefab_mgr.prefab_order:
				var pf: Dictionary = catalog.prefab_mgr.get_prefab(pid)
				var pf_lbl: String = String(pf.get("label", pid))
				if not _matches_drawer_search(pid, pf_lbl, q_lower):
					continue
				if first_pf.is_empty():
					first_pf = pid
				var sel_pf: bool = (not is_grab_mode) and is_prefab_stamp_mode and (pid == active_prefab_id)
				_drawer_has_selection = _drawer_has_selection or sel_pf
				var cap_pid: String = pid
				var pf_card: Button = _make_thumbnail_card(
					UgcThumbnailBaker.make_prefab_key(pid),
					pf_lbl,
					"",
					"",
					pf_lbl,
					sel_pf,
					func() -> void:
						if search_input != null and search_input.has_focus():
							search_input.release_focus()
						if is_grab_mode or is_marquee_mode:
							activate_build_mode()
						if not drawer_search_query.is_empty():
							_sync_category_for_prefab()
						_select_prefab(cap_pid)
				)
				drawer_items_box.add_child(pf_card)

		if target_cat_id == "ugc_prefab" and not is_global_search:
			_sync_ghost_visibility()
			if active_cat_badge_lbl != null:
				active_cat_badge_lbl.text = "  组合印章 · %d" % drawer_items_box.get_child_count()
			if not first_pf.is_empty() and (active_prefab_id.is_empty() or not catalog.prefab_mgr.has_prefab(active_prefab_id)):
				_select_prefab(first_pf)
			else:
				_refresh_ghost_mesh()
				_refresh_status_text()
			return

	# B. 单件 3D 积木与程序化 UGC 蓝图缩略图卡片
	var was_stamp_mode: bool = is_prefab_stamp_mode
	if not is_global_search:
		is_prefab_stamp_mode = false
	var sorted_ids: Array = catalog.blocks.keys()
	if not is_global_search and target_cat_id == "wall_mount":
		sorted_ids.sort_custom(func(a: Variant, b: Variant) -> bool:
			var sa: String = String(a)
			var sb: String = String(b)
			var ra: int = _wall_drawer_sort_rank(sa)
			var rb: int = _wall_drawer_sort_rank(sb)
			if ra != rb:
				return ra < rb
			return sa < sb
		)
	else:
		sorted_ids.sort()

	var first_in_cat: String = ""
	for bid_v in sorted_ids:
		var bid: String = String(bid_v)
		var b_meta: Dictionary = catalog.get_block(bid)
		if bool(b_meta.get("hidden_in_drawer", false)):
			continue
		if not is_global_search and not _block_belongs_to_drawer_tab(bid, target_cat_id):
			continue
		var raw_lbl: String = String(b_meta.get("label", bid))
		if not _matches_drawer_search(bid, raw_lbl, q_lower):
			continue
		if first_in_cat.is_empty():
			first_in_cat = bid

		var is_wall_b: bool = (String(b_meta.get("mount", "ground")) == "wall")
		var is_sel_b: bool = (not is_grab_mode) and (not is_prefab_stamp_mode) and (bid == active_block_id)
		_drawer_has_selection = _drawer_has_selection or is_sel_b
		var cap_bid: String = bid
		var card_b: Button = _make_thumbnail_card(
			bid,
			raw_lbl,
			"",
			"",
			raw_lbl,
			is_sel_b,
			func() -> void:
				if search_input != null and search_input.has_focus():
					search_input.release_focus()
				if is_grab_mode or is_marquee_mode:
					activate_build_mode()
				if not drawer_search_query.is_empty():
					_sync_category_for_block(cap_bid)
				_select_block(cap_bid),
			is_wall_b
		)
		drawer_items_box.add_child(card_b)

	if active_cat_badge_lbl != null:
		if is_global_search:
			active_cat_badge_lbl.text = "  搜索 · %d" % drawer_items_box.get_child_count()
		else:
			var cur_cat_d: Dictionary = catalog.categories[active_cat_idx]
			var cur_tip: String = UI.category_short_tip(target_cat_id, String(cur_cat_d.get("label", "")))
			active_cat_badge_lbl.text = "  %s · %d" % [cur_tip, drawer_items_box.get_child_count()]

	_sync_ghost_visibility()
	if is_global_search and drawer_items_box.get_child_count() == 0:
		drawer_items_box.add_child(_make_label("  无匹配家具", "#A8A090", 12))
	elif not is_global_search and not first_in_cat.is_empty() and not _block_belongs_to_drawer_tab(active_block_id, target_cat_id):
		_select_block(first_in_cat)
	elif not is_global_search and was_stamp_mode:
		_refresh_ghost_mesh()
		_refresh_status_text()


func _select_prefab(pid: String) -> void:
	if is_paint_panel_open:
		toggle_paint_studio(0)
	is_prefab_stamp_mode = true
	active_prefab_id = pid
	active_rot_y = 0.0
	active_y_nudge = 0.0
	if catalog != null and not catalog.categories.is_empty():
		for ci in range(catalog.categories.size()):
			if String((catalog.categories[ci] as Dictionary).get("id", "")) == "ugc_prefab":
				if active_cat_idx != ci:
					active_cat_idx = ci
					_refresh_category_tab_tones()
				break
	_rebuild_drawer_items()
	_refresh_ghost_mesh()
	_sync_xray_shader_state()
	_refresh_status_text()


func _select_block(block_id: String) -> void:
	is_prefab_stamp_mode = false
	active_block_id = block_id
	active_variant = "default"
	active_custom_remap.clear()
	active_paint_slot_idx = 0
	active_y_nudge = 0.0
	active_ugc_params = {}
	var b_meta: Dictionary = catalog.get_block(block_id)
	active_ugc_seed = int(b_meta.get("default_seed", 101))
	if catalog != null and not catalog.categories.is_empty() and catalog.has_block(block_id):
		var safe_ci: int = clampi(active_cat_idx, 0, catalog.categories.size() - 1)
		var cur_cid: String = String((catalog.categories[safe_ci] as Dictionary).get("id", ""))
		if not _block_belongs_to_drawer_tab(block_id, cur_cid):
			for ci in range(catalog.categories.size()):
				var cand_cid: String = String((catalog.categories[ci] as Dictionary).get("id", ""))
				if _block_belongs_to_drawer_tab(block_id, cand_cid):
					active_cat_idx = ci
					_refresh_category_tab_tones()
					break
	if _is_wall_only_block(block_id):
		active_rot_y = 0.0
		ghost_effective_rot_y = 0.0
		ghost_can_commit = false
		ghost_invalid_reason = "wall_required"
		ghost_snap_mode_label = "请瞄准墙面"
		catalog.set_ghost_feedback_state("overlap")
	else:
		ghost_invalid_reason = ""
		catalog.set_ghost_feedback_state("valid")
	_rebuild_drawer_items()
	_rebuild_paint_panel()
	_refresh_ghost_mesh()
	_sync_xray_shader_state()
	_refresh_status_text()


static func _disable_ghost_collisions_recursive(node: Node) -> void:
	if node == null:
		return
	if node is CollisionObject3D:
		var co := node as CollisionObject3D
		co.collision_layer = 0
		co.collision_mask = 0
	elif node is CollisionShape3D:
		(node as CollisionShape3D).disabled = true
	for ch in node.get_children():
		_disable_ghost_collisions_recursive(ch)


func _apply_building_ghost_materials_recursive(node: Node) -> void:
	if node == null or catalog == null:
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = catalog.get_surface_material("palette", "warm", {}, true)
	for ch in node.get_children():
		_apply_building_ghost_materials_recursive(ch)


func _build_prefab_ghost_node_safe(pid: String) -> Node3D:
	if catalog == null or catalog.prefab_mgr == null or not catalog.prefab_mgr.has_prefab(pid):
		return null
	var pf: Dictionary = catalog.prefab_mgr.get_prefab(pid)
	var root := Node3D.new()
	root.name = "PrefabGhost_" + pid

	var bldgs: Array = pf.get("buildings", [])
	for bv in bldgs:
		if bv is Dictionary:
			var ghost_b_spec: Dictionary = (bv as Dictionary).duplicate(true)
			var off_b: Array = ghost_b_spec.get("offset", [0.0, 0.0, 0.0])
			ghost_b_spec["id"] = String(ghost_b_spec.get("local_id", "ghost_b"))
			ghost_b_spec["pos"] = [float(off_b[0]), float(off_b[1]), float(off_b[2])]
			ghost_b_spec["_is_ghost"] = true
			var bn: Node3D = OutdoorBuildingBuilder.build_building_node(ghost_b_spec, catalog, false)
			_apply_building_ghost_materials_recursive(bn)
			_disable_ghost_collisions_recursive(bn)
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
		var g_mode: String = String(b_meta.get("glass_mode", "warm"))
		var sub_node: Node3D = null

		if catalog.is_ugc_procedural(bid):
			var u_seed: int = int(ed.get("ugc_seed", int(b_meta.get("default_seed", 101))))
			var u_params: Dictionary = ed.get("ugc_params", {}) if ed.get("ugc_params", null) is Dictionary else {}
			var pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, b_meta, u_seed, u_params, eff_remap, true)
			sub_node = pkg["node"]
		elif catalog.is_palette_mesh(bid):
			var pm_mesh: ArrayMesh = catalog.get_palette_array_mesh(bid)
			if pm_mesh != null:
				sub_node = ValleyPaletteMesh.instantiate_palette_mesh_node(catalog, pm_mesh, g_mode, eff_remap, true)
		else:
			var packed: PackedScene = catalog.get_cached_glb_scene(bid)
			if packed != null:
				sub_node = packed.instantiate()
				ValleySceneLoader.bind_block_materials_with_catalog(catalog, sub_node, g_mode, eff_remap, true)

		if sub_node != null:
			var off_a: Array = ed.get("offset", [0.0, 0.0, 0.0])
			sub_node.position = Vector3(float(off_a[0]), float(off_a[1]), float(off_a[2]))
			sub_node.rotation_degrees.y = float(ed.get("rot_y", 0.0))
			if bool(ed.get("mirror_x", false)):
				sub_node.scale.x = -1.0
			_disable_ghost_collisions_recursive(sub_node)
			root.add_child(sub_node)

	_disable_ghost_collisions_recursive(root)
	return root


func _refresh_ghost_mesh() -> void:
	_clear_and_free_ghost_root()
	if is_prefab_stamp_mode:
		if catalog != null and catalog.prefab_mgr != null and catalog.prefab_mgr.has_prefab(active_prefab_id):
			ghost_root = _build_prefab_ghost_node_safe(active_prefab_id)
		if ghost_root != null:
			ghost_root.position = ghost_world_pos
			ghost_root.rotation_degrees.y = ghost_effective_rot_y
			sub_viewport.add_child(ghost_root)
		_sync_ghost_visibility()
		return

	if catalog == null or not catalog.has_block(active_block_id):
		return
	var b_meta: Dictionary = catalog.get_block(active_block_id)
	var glass_mode: String = String(b_meta.get("glass_mode", "warm"))
	var remap_d: Dictionary = catalog.resolve_effective_remap(active_block_id, active_variant, active_custom_remap)
	if catalog.is_ugc_procedural(active_block_id):
		var pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, b_meta, active_ugc_seed, active_ugc_params, remap_d, true)
		ghost_root = pkg["node"]
	elif catalog.is_palette_mesh(active_block_id):
		var pm_mesh: ArrayMesh = catalog.get_palette_array_mesh(active_block_id)
		if pm_mesh == null:
			return
		ghost_root = ValleyPaletteMesh.instantiate_palette_mesh_node(catalog, pm_mesh, glass_mode, remap_d, true)
	else:
		var packed: PackedScene = catalog.get_cached_glb_scene(active_block_id)
		if packed == null:
			return
		ghost_root = packed.instantiate()
		ValleySceneLoader.bind_block_materials_with_catalog(catalog, ghost_root, glass_mode, remap_d, true)
	if ghost_root == null:
		return
	_disable_ghost_collisions_recursive(ghost_root)
	ghost_root.position = ghost_world_pos
	ghost_root.basis = Basis(Vector3.UP, deg_to_rad(ghost_effective_rot_y)) * Basis.from_scale(Vector3(-1 if active_mirror_x else 1, 1, 1))
	sub_viewport.add_child(ghost_root)
	_sync_ghost_visibility()


func _refresh_status_text() -> void:
	_refresh_history_buttons()
	var is_in: bool = scene_loader != null and scene_loader.is_indoor_scene

	if btn_terra != null:
		btn_terra.visible = not is_topology_mode
		btn_terra.text = "装修" if is_in else "地形"
		btn_terra.tooltip_text = "墙地装修" if is_in else "地形改造"
		(btn_terra as UI.PocketKeyButton).display_label = "装修" if is_in else "地形"
	if btn_paint_toggle != null:
		btn_paint_toggle.visible = not (is_terra_mode or is_topology_mode or is_prefab_stamp_mode)
	if btn_biome != null:
		btn_biome.visible = (not is_in) and (not is_topology_mode)
	if btn_weather != null:
		btn_weather.visible = (not is_in) and (not is_topology_mode)
	if btn_arch_inspect != null:
		btn_arch_inspect.text = "房壳" if is_in else "选房"
		btn_arch_inspect.tooltip_text = "房间格局" if is_in else "建筑外观"
		(btn_arch_inspect as UI.PocketKeyButton).display_label = "格局" if is_in else "建筑"
		_style_button(btn_arch_inspect, inspected_kind in ["building", "room"], true)

	_sync_mode_buttons()
	_style_button(btn_paint_toggle, is_paint_panel_open, true)

	var valid_mq_nodes: Array[Node3D] = []
	for mn in marquee_selected_nodes:
		if is_instance_valid(mn):
			valid_mq_nodes.append(mn)
	marquee_selected_nodes = valid_mq_nodes
	var mq_cnt: int = marquee_selected_nodes.size() + marquee_selected_bldgs.size()
	if btn_save_prefab != null:
		btn_save_prefab.visible = mq_cnt > 0
		btn_save_prefab.text = "存印章(%d)" % mq_cnt
		if btn_save_prefab is UI.PocketKeyButton:
			var ksp := btn_save_prefab as UI.PocketKeyButton
			ksp.corner_badge = str(mq_cnt) if mq_cnt > 0 else ""
			ksp.queue_redraw()

	if btn_chem_toggle != null and scene_loader != null and scene_loader.chemistry != null:
		var c_on: bool = scene_loader.chemistry.enabled
		btn_chem_toggle.text = ("彩蛋:%d" % scene_loader.chemistry.active_count) if c_on else "彩蛋:关"

	if status_label == null:
		return

	var pierce_badge: String = (" · 透视穿:%s" % _last_pierced_occluder_id) if (not _last_pierced_occluder_id.is_empty() and xray_mode != "off") else ""

	if grabbed_node != null and is_instance_valid(grabbed_node):
		var lnk_cnt: int = _count_links_for_uid(grabbed_uid)
		var lnk_tag: String = ("·保连线×%d" % lnk_cnt) if lnk_cnt > 0 else ""
		if _is_wall_only_block(grabbed_block_id):
			status_label.text = "搬移 #%s (%s%s) | %s | 仅墙挂·免旋转 | 松手落位" % [
				grabbed_uid, grabbed_block_id, lnk_tag, ghost_snap_mode_label
			]
		else:
			status_label.text = "搬移 #%s (%s%s) | %s | 旋:%d° | 松手落位" % [
				grabbed_uid, grabbed_block_id, lnk_tag, ghost_snap_mode_label, int(round(grabbed_node.rotation_degrees.y))
			]
		return

	if is_grab_mode:
		if not hovered_grab_uid.is_empty():
			status_label.text = "抓手 #%s (连线:%d)%s" % [
				hovered_grab_uid, _count_links_for_uid(hovered_grab_uid), pierce_badge
			]
		else:
			status_label.text = "抓手直操态%s" % pierce_badge
		return

	if is_topology_mode and scene_loader != null and scene_loader.capability_bus != null:
		var bus: ValleyCapabilityBus = scene_loader.capability_bus
		if not hovered_topology_uid.is_empty():
			status_label.text = "拓扑 #%s%s (%d)" % [
				hovered_topology_uid, pierce_badge, bus.asset_links.size()
			]
		else:
			status_label.text = "拓扑总线 (%d · %d)" % [
				scene_loader.spawned_records.size(), bus.asset_links.size()
			]
		return

	if is_terra_mode and is_in:
		var th_lbl: String = String(RoomShellBuilder.get_theme_by_id(indoor_brush_theme).get("label", indoor_brush_theme))
		if indoor_brush_target == "finishes":
			status_label.text = "整屋配色"
		elif indoor_brush_target == "floor":
			status_label.text = "地板分区 · %s" % th_lbl
		elif indoor_brush_target == "wall":
			status_label.text = "墙纸分区 · %s" % th_lbl
		else:
			status_label.text = "开窗采光"
		return

	if is_terra_mode and not is_in:
		var cell_info: String = "地形改造"
		if terrain_grid != null and terrain_grid.is_active and terrain_grid.is_in_bounds(hovered_cell.x, hovered_cell.y):
			var lv: int = terrain_grid.get_level(hovered_cell.x, hovered_cell.y)
			cell_info = "地块(%d,%d) L%d" % [hovered_cell.x, hovered_cell.y, lv]
		status_label.text = cell_info
		return

	var rot_badge_8: String = format_acnh_8dir_badge(ghost_effective_rot_y)
	if is_prefab_stamp_mode and catalog.prefab_mgr != null and catalog.prefab_mgr.has_prefab(active_prefab_id):
		var pf: Dictionary = catalog.prefab_mgr.get_prefab(active_prefab_id)
		var p_cnt: int = (pf.get("blocks", []) as Array).size() + (pf.get("buildings", []) as Array).size()
		status_label.text = "%s (%d件印章) · %s" % [
			_shorten_card_title(String(pf.get("label", active_prefab_id)), 8), p_cnt, rot_badge_8
		]
	elif _is_wall_only_block(active_block_id):
		var b_meta_w: Dictionary = catalog.get_block(active_block_id)
		var wall_hint: String = ghost_snap_mode_label if not ghost_snap_mode_label.is_empty() else "请瞄准墙面"
		if catalog.is_ugc_procedural(active_block_id):
			status_label.text = "%s · #%d · 仅墙挂(%s)%s" % [
				_shorten_card_title(String(b_meta_w.get("label", active_block_id)), 7), active_ugc_seed, wall_hint, pierce_badge
			]
		else:
			status_label.text = "%s · 仅墙挂(%s)%s" % [
				_shorten_card_title(String(b_meta_w.get("label", active_block_id)), 7), wall_hint, pierce_badge
			]
	elif catalog.is_ugc_procedural(active_block_id):
		var b_meta_u: Dictionary = catalog.get_block(active_block_id)
		status_label.text = "%s · #%d · %s%s" % [
			_shorten_card_title(String(b_meta_u.get("label", active_block_id)), 7), active_ugc_seed, rot_badge_8, pierce_badge
		]
	else:
		var b_meta: Dictionary = catalog.get_block(active_block_id)
		status_label.text = "%s · %s%s" % [
			_shorten_card_title(String(b_meta.get("label", active_block_id)), 7), rot_badge_8, pierce_badge
		]


func _show_toast(msg: String) -> void:
	# 产品态反开发赘述过滤: 仅放行 <=10 字的纯粹放置阻断短提示，屏蔽一切 #uid / user:// / 快捷键说明长句
	if toast_label == null:
		return
	var clean := msg.strip_edges()
	if (
		clean.is_empty()
		or clean.length() > 12
		or "#" in clean
		or "user://" in clean
		or "->" in clean
		or "→" in clean
		or "[" in clean
		or "Ctrl" in clean
		or "JSON" in clean
		or "SUMMERHOUSE" in clean
	):
		return
	toast_label.text = clean
	toast_timer = 1.5


func _show_blocker_hint(short_msg: String) -> void:
	if toast_label != null:
		toast_label.text = short_msg
	toast_timer = 1.5




# --- Virtual hooks implemented in SummerhouseWorkbench (3D placement & history layer) ---
func _screen_to_ray(_screen_pos: Vector2) -> Array[Vector3]:
	return []

func _world_to_screen(_world_p: Vector3) -> Vector2:
	return Vector2.ZERO

func _evaluate_marquee_selection(_rect: Rect2) -> void:
	pass

func _capture_marquee_to_prefab_action() -> void:
	pass

func _spawn_linked_interior_for_target_door_action() -> void:
	pass

func _cancel_active_grab() -> void:
	pass

func _commit_or_revert_active_grab() -> void:
	pass

func _paint_node_with_history(_target: Node3D, _new_rm: Dictionary) -> void:
	pass

func _cycle_variant_with_history(_target: Node3D) -> void:
	pass

func delete_asset_by_uid_with_history(_inst_uid: String) -> Dictionary:
	return {}

func perform_undo() -> Dictionary:
	return {}

func perform_redo() -> Dictionary:
	return {}

func _cycle_selected_building() -> void:
	pass

func _cycle_building_wing() -> void:
	pass

func _toggle_building_floors() -> void:
	pass

func _cycle_building_roof() -> void:
	pass

func _cycle_arch_theme() -> void:
	pass

func _resize_active_arch(_dw: float, _dd: float) -> void:
	pass

func _save_json_now() -> void:
	pass

func _toggle_context_chemistry_action() -> void:
	pass

func execute_ugc_mutation_with_history(_inst_uid: String, _new_seed: int = -1, _param_patch: Dictionary = {}, _replace_params: bool = false, _record_undo: bool = true) -> Dictionary:
	return {}

func _export_ugc_json_to_bridge() -> void:
	pass

func _import_ugc_json_from_bridge() -> void:
	pass

func clear_indoor_zones(_record_undo: bool = true) -> Dictionary:
	return {}

func _finalize_active_paint_or_terra_stroke() -> void:
	pass

func _sync_extra_xray_focus_points(_extra_pts: Array[Vector3]) -> void:
	pass

