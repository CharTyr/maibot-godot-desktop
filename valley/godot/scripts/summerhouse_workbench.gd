extends Control
class_name SummerhouseWorkbench
## Mai Valley v3 (r20) · SUMMERHOUSE × 动森 × 深度 UGC 与 Agent 可编程工作台
## 核心升级 (r20):
##   1. 近景高柜/屏风/屋檐/前墙 2x2 Bayer 硬像素棋盘格镂空透视 (X-Ray Cutaway) + 穿透拾取/穿透磁吸:
##      光标、放置虚影或拖拽/检视目标被前景高大家具或双层屋檐遮挡时，自动开启 75%+50% 双圈 2x2 Bayer 像素透视窗并支持直接穿透抓取/台面吸附!
##   2. 离屏实时烘焙与持久化缓存的 32x32 等轴像素缩略图卡片抽屉 (UgcThumbnailBaker):
##      全部 145+ 件 .glb 积木、程序化 UGC 蓝图与复合预制印章均以 2x 整数倍 (64x64) 锐利像素图标卡片呈现，支持跨分类关键词即时秒筛!
##   3. 极简单行顶栏 + 选中目标旁自适应跟随的「情境浮动小工具条 (Context Inspector Pill)」:
##      告别双排拥挤按钮墙，针对当前选中的已放置资产 (#uid 旋转/镜像/换色/克隆/触发/UGC改参/删除)、室外参数化建筑或室内房壳弹出像素引线锚定胶囊!

signal request_switch_scene(scene_idx: int)
var save_world: Callable
signal request_cycle_biome()
signal request_cycle_weather()
signal request_ensure_terrain_grid()
signal request_peek_step(dir_step: int)
signal request_adjust_solar_hour(delta_hours: float)

const MAX_HISTORY: int = 64
const VP_W: int = 442
const VP_H: int = 278


class ContextLeaderOverlay extends Control:
	var active: bool = false
	var target_pt: Vector2 = Vector2.ZERO
	var pill_pt: Vector2 = Vector2.ZERO
	var accent_col: Color = Color("#FFE58F")
	var ink_col: Color = Color("#422A2D")

	func _draw() -> void:
		if not active:
			return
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
	{"id": "cliff",      "short": "悬崖升降", "label": "铲·悬崖升降 (+1/-1层)", "tip": "左键抬高一层悬崖 (L1->L2->L3) | 右键挖低一层 (上方树木房屋自动跟随升降)"},
	{"id": "chamfer",    "short": "45°削角",  "label": "角·45°削圆崖角",        "tip": "点击高台外凸角格：一键在「45°圆润斜切角」与「90°方角」间切换"},
	{"id": "water",      "short": "河道瀑布", "label": "水·挖河道与像素瀑布",    "tip": "左键/拖拽挖出下沉河床或山泉水潭 (挖到崖边自动生成3D像素瀑布!) | 右键填回陆地"},
	{"id": "path_stone", "short": "青石板街", "label": "路·铺青石板街",          "tip": "左键/拖拽铺设错缝青石板路 | 右键还原风吹草坪"},
	{"id": "path_dirt",  "short": "暖土花径", "label": "径·铺暖土花径",          "tip": "左键/拖拽铺设乡间暖土花径 | 右键还原风吹草坪"},
	{"id": "path_brick", "short": "红陶砖场", "label": "砖·铺红陶广场砖",        "tip": "左键/拖拽铺设红陶砖小广场 | 右键还原风吹草坪"},
	{"id": "ramp",       "short": "跨层阶梯", "label": "坡·架设跨层青石阶梯",    "tip": "点击紧邻高一层悬崖脚下的格子：自动朝崖壁架设6阶青石护栏坡道 | 再点拆除"}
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

var pixel_font: FontFile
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

# --- 无损拾取拖拽 (Grab-and-Move) 状态 ---
var grabbed_node: Node3D = null
var grabbed_uid: String = ""
var grabbed_block_id: String = ""
var grab_is_clone: bool = false
var grab_start_snap: Dictionary = {}
var grab_rot_y: float = 0.0
var grab_mirror_x: bool = false
var grab_y_nudge: float = 0.0
var grab_exclude_rids: Array[RID] = []
var grab_can_commit: bool = true
var grab_invalid_reason: String = ""

var active_cat_idx: int = 2
var active_block_id: String = "window_shutters_flowerbox"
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
var btn_terra: Button
var btn_biome: Button
var btn_weather: Button

var is_brush_dragging: bool = false
var last_brush_pos: Vector3 = Vector3(9999.0, 0.0, 9999.0)
var brush_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var cat_tabs_box: HBoxContainer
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

	pixel_font = load("res://assets/fonts/fusion-pixel-12px-zh_hans.ttf")
	if pixel_font != null:
		pixel_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		pixel_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		pixel_font.hinting = TextServer.HINTING_NONE

	thumb_baker = UgcThumbnailBaker.new()
	thumb_baker.name = "UgcThumbnailBaker"
	add_child(thumb_baker)
	thumb_baker.setup(catalog)
	thumb_baker.thumbnails_ready.connect(func(_st: Dictionary) -> void:
		if is_open and not is_terra_mode and not is_topology_mode:
			_rebuild_drawer_items()
	)

	_build_ui()
	_select_category(active_cat_idx)
	set_workbench_open(false)
	call_deferred("_kickoff_initial_thumbnail_bake")


func _kickoff_initial_thumbnail_bake() -> void:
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
	var h_i: int = int(floorf(fposmod(hour_val, 24.0)))
	var m_i: int = int(round((fposmod(hour_val, 24.0) - float(h_i)) * 60.0)) % 60
	current_solar_label = "%02d:%02d%s" % [h_i, m_i, ("·" + phase_zh) if not phase_zh.is_empty() else ""]
	if btn_solar_badge != null:
		btn_solar_badge.text = "☀" + current_solar_label


func set_workbench_open(open_state: bool) -> void:
	if not open_state and grabbed_node != null:
		_cancel_active_grab()
	is_open = open_state
	visible = is_open
	if not is_open:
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
		if catalog != null:
			catalog.update_xray_cutaway(false, Vector3.ZERO, Vector3(0.0, -0.47, -0.88), xray_radius_m, 0.0, false, 999.0)
			catalog.set_indoor_floor_brush_hover(false)
		if topology_overlay != null:
			topology_overlay.visible = false
			topology_overlay.pending_source_uid = ""
			topology_overlay.show_collision_wireframes = false
			topology_overlay.show_nav_graph = false
			topology_overlay.debug_los_rays.clear()
			topology_overlay.debug_nav_paths.clear()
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
		refresh_scene_buttons(active_scene_btn_idx)
		_rebuild_mode_drawer()
		_rebuild_paint_panel()
		_refresh_ghost_mesh()
		_rebuild_context_pill()
		_sync_xray_shader_state()
		_refresh_status_text()


func _sync_ghost_visibility() -> void:
	if ghost_root != null:
		ghost_root.visible = (
			is_open
			and (not is_terra_mode)
			and (not is_marquee_mode)
			and (not is_topology_mode)
			and (not is_grab_mode)
			and (grabbed_node == null)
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
	var labels: Dictionary = {
		"auto": "智能光标/目标 2x2 Bayer 像素透视窗 (仅镂空阻挡视线的近景高柜/屏风/屋檐 + 支持穿透抓取!)",
		"front": "建筑前剖 + 智能透镜双透视开启 (自动镂空近景前墙/高隔断与视线遮挡物)",
		"off": "已关闭 X-Ray 棋盘镂空透视"
	}
	_show_toast("X-Ray 像素透视 -> " + String(labels.get(nxt, nxt)))


func _update_xray_button_visual() -> void:
	if btn_xray == null:
		return
	var txt_map: Dictionary = {"auto": "[\\]透视:自动", "front": "[\\]透视:前剖", "off": "[\\]透视:关"}
	btn_xray.text = String(txt_map.get(xray_mode, "[\\]透视:自动"))
	_style_button(btn_xray, xray_mode != "off", true, "#386D6C" if xray_mode != "off" else "")


func _sync_xray_shader_state() -> void:
	if catalog == null or pixel_cam == null:
		return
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
	if grabbed_node != null:
		_commit_or_revert_active_grab()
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
		_show_toast("抓手直操 & 透视拾取态：左键点选弹出情境工具条 / 拖拽无损搬移 (100%保连线!) | 支持透过 X-Ray 镂空直接抓取后方摆件!")
	_sync_mode_buttons()
	_sync_ghost_visibility()
	_sync_grid_overlay_shader()
	_rebuild_mode_drawer()
	_sync_xray_shader_state()
	_refresh_status_text()


func set_topology_mode(enable_topo: bool) -> void:
	if grabbed_node != null:
		_commit_or_revert_active_grab()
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
		_show_toast("功能连线与门洞拓扑模式：左键点A再点B自动建立/切换跨资产联动 | 右键当场测试触发 | 瞄准大门按 Enter 一键派生新室内!")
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
	is_marquee_mode = enable_m
	is_marquee_dragging = false
	if is_marquee_mode:
		is_grab_mode = false
		is_terra_mode = false
		is_topology_mode = false
		clear_inspected_target()
		if topology_overlay != null:
			topology_overlay.visible = false
			topology_overlay.pending_source_uid = ""
		_show_toast("框选成组模式：拖出金色框即可将多物件及其内部联动连线一并打包为带 32x32 缩略图的组合印章!")
	else:
		if marquee_box_panel != null:
			marquee_box_panel.visible = false
	_sync_mode_buttons()
	_sync_ghost_visibility()
	_sync_grid_overlay_shader()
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
	if is_prefab_stamp_mode:
		_show_toast("组合印章已内置各子件独立配色，请选单件积木开启 35 色带自由涂装")
		return
	is_paint_panel_open = (not is_paint_panel_open) if force_state < 0 else (force_state == 1)
	if is_paint_panel_open:
		is_terra_mode = false
		is_topology_mode = false
		if topology_overlay != null:
			topology_overlay.visible = false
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
		context_leader.queue_redraw()
	if btn_arch_inspect != null:
		_style_button(btn_arch_inspect, false, true)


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


func _add_pill_btn(label_txt: String, tip_txt: String, accent: bool, cb: Callable) -> Button:
	var b: Button = Button.new()
	b.text = label_txt
	b.tooltip_text = tip_txt
	_style_button(b, accent, true)
	b.pressed.connect(cb)
	context_actions_box.add_child(b)
	return b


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
	match cat_id:
		"outdoor_arch":
			return "外景建筑 · 落地墙体、台阶、地基与花房构件"
		"door_window_roof":
			return "门廊屋顶 · 落地大门、门廊雨棚、屋顶、烟囱与阁楼老虎窗"
		"wall_mount":
			return "墙挂窗饰 · 仅可贴墙放置（窗户、壁灯、挂画、搁架、遮阳篷、阳台与墙蔓），自动贴合墙面朝向，无需手动旋转"
		"indoor_furniture":
			return "起居卧室 · 落地床具、沙发、地毯、壁炉与室内家具"
		"kitchen_study":
			return "餐厨书房 · 料理台、餐桌、书柜与写字台"
		"wall_surface_prop":
			return "桌面摆件 · 可吸附到桌面、层板与窗台的小物件"
		"terrain_flora":
			return "地形花草 · 树木、灌木、草花与水景岩块"
		"nature_yard":
			return "庭院生活 · 路灯、长椅、木桥、围栏与庭院设施"
		"external_import":
			return "外部导入 · 外部 GLB 资产"
		"ugc_procedural":
			return "UGC 造物 · 参数化程序生成蓝图（带「墙·UGC」标记者仅可贴墙）"
		"ugc_prefab":
			return "组合印章 · 多件家具与联动规则一键盖章"
	return fallback_lbl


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
		c.queue_free()

	if not is_open or is_topology_mode or is_terra_mode or inspected_kind.is_empty() or scene_loader == null:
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
		var inst: Node3D = rec["node"]
		var d: Dictionary = rec["data"]
		var bid: String = String(d.get("id", ""))
		var b_meta: Dictionary = catalog.get_block(bid)
		var short_lbl: String = _shorten_card_title(String(b_meta.get("label", bid)), 9)
		var lnk_cnt: int = _count_links_for_uid(inspected_id)
		var is_wall_only: bool = _is_wall_only_block(bid)
		var dir_tag: String = ("仅墙挂·%s" % format_wall_face_zh(String(d.get("attached_face", "")), inst.rotation_degrees.y)) if is_wall_only else format_acnh_8dir_badge(inst.rotation_degrees.y)
		context_title_lbl.text = "◆ #%s · %s" % [inspected_id, short_lbl]
		context_badge_lbl.text = ("%s · ⚡联动×%d" % [dir_tag, lnk_cnt]) if lnk_cnt > 0 else dir_tag

		var cap_uid: String = inspected_id
		if not is_wall_only:
			_add_pill_btn("↻45°", "动森式八向旋转 +45° (四正+四斜八方向，保留 UID 与联动连线)", false, func() -> void:
				var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
				if not r_now.is_empty() and is_instance_valid(r_now["node"]):
					var n_now: Node3D = r_now["node"]
					execute_nondestructive_transform(cap_uid, n_now.position, step_acnh_8dir_yaw(n_now.rotation_degrees.y, 1.0, 45.0), n_now.scale.x < 0.0, true)
					_rebuild_context_pill()
			)
			_add_pill_btn("↻90°", "四正方向快转 +90° (0°/90°/180°/270°)", false, func() -> void:
				var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
				if not r_now.is_empty() and is_instance_valid(r_now["node"]):
					var n_now: Node3D = r_now["node"]
					execute_nondestructive_transform(cap_uid, n_now.position, step_acnh_8dir_yaw(n_now.rotation_degrees.y, 1.0, 90.0), n_now.scale.x < 0.0, true)
					_rebuild_context_pill()
			)
		_add_pill_btn("⇄镜像", "无损水平镜像翻转 (支持 Ctrl+Z 撤销)", bool(d.get("mirror_x", false)), func() -> void:
			var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
			if not r_now.is_empty() and is_instance_valid(r_now["node"]):
				var n_now: Node3D = r_now["node"]
				execute_nondestructive_transform(cap_uid, n_now.position, n_now.rotation_degrees.y, not (n_now.scale.x < 0.0), true)
				_rebuild_context_pill()
		)
		_add_pill_btn("◈换色", "若已开启35色带面板则刷涂当前色卡，否则切换内置配色变体", false, func() -> void:
			var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
			if not r_now.is_empty() and is_instance_valid(r_now["node"]):
				if is_paint_panel_open and not active_custom_remap.is_empty():
					_paint_node_with_history(r_now["node"], active_custom_remap)
				else:
					_cycle_variant_with_history(r_now["node"])
				_rebuild_context_pill()
		)
		_add_pill_btn("⊕克隆", "沿墙面侧移克隆一件同配置副本 (自动入栈 Undo)" if is_wall_only else "在旁边原位克隆一件同配置副本 (自动入栈 Undo)", false, func() -> void:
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
					src_d["pos"] = [float(p_arr[0]) + 0.50, float(p_arr[1]), float(p_arr[2]) + 0.25]
				var cloned: Node3D = scene_loader.spawn_block_from_entry(src_d, true)
				if cloned != null and cloned.has_meta("record_ref"):
					var crd: Dictionary = (cloned.get_meta("record_ref") as Dictionary)["data"]
					var cuid: String = String(crd.get("inst_uid", ""))
					_push_history({"op": "place", "inst_uid": cuid, "bundle": {"entry": crd.duplicate(true), "detached_links": []}})
					select_inspected_target("asset", cuid)
					_show_toast("已克隆新资产 -> #%s" % cuid)
		)

		var cap_acts: Array = (rec.get("capabilities", {}) as Dictionary).get("actions", [])
		if not cap_acts.is_empty() and scene_loader.capability_bus != null:
			_add_pill_btn("⚡触发", "当场测试该资产的功能契约与跨资产联动响应", true, func() -> void:
				var act_lbl: String = scene_loader.capability_bus.interact_with_asset_uid(scene_loader, cap_uid)
				_show_toast("触发 #%s -> [%s]" % [cap_uid, act_lbl])
				_rebuild_context_pill()
			)

		if catalog.is_ugc_procedural(bid):
			_add_pill_btn("❖种子", "原地重混程序化 UGC 造型随机种子 (支持 Ctrl+Z 撤销)", false, func() -> void:
				var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
				if not r_now.is_empty():
					var cur_sd: int = int((r_now["data"] as Dictionary).get("ugc_seed", int(b_meta.get("default_seed", 101))))
					var nxt_s: int = (cur_sd + 59) % 9973 + 101
					execute_ugc_mutation_with_history(cap_uid, nxt_s, {}, false, true)
					_show_toast("已原地重混 #%s 种子 -> #%d" % [cap_uid, nxt_s])
			)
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
					_add_pill_btn("-宽", "无损收缩程序化开间宽度 (支持 Ctrl+Z 撤销)", false, func() -> void:
						var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
						if not r_now.is_empty():
							var cp_w: Dictionary = ((r_now["data"] as Dictionary).get("ugc_params", {}) as Dictionary) if (r_now["data"] as Dictionary).get("ugc_params", null) is Dictionary else {}
							var cw: float = float(cp_w.get("width_m", sp_d.get("default", 2.0)))
							var nw: float = snappedf(clampf(cw - stp_w, min_w, max_w), 0.05)
							execute_ugc_mutation_with_history(cap_uid, -1, {"width_m": nw}, false, true)
					)
					_add_pill_btn("+宽", "无损拉伸程序化开间宽度 (支持 Ctrl+Z 撤销)", false, func() -> void:
						var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
						if not r_now.is_empty():
							var cp_w: Dictionary = ((r_now["data"] as Dictionary).get("ugc_params", {}) as Dictionary) if (r_now["data"] as Dictionary).get("ugc_params", null) is Dictionary else {}
							var cw: float = float(cp_w.get("width_m", sp_d.get("default", 2.0)))
							var nw: float = snappedf(clampf(cw + stp_w, min_w, max_w), 0.05)
							execute_ugc_mutation_with_history(cap_uid, -1, {"width_m": nw}, false, true)
					)
				elif sec_shown < 3:
					sec_shown += 1
					var cap_spec: Dictionary = sp_d.duplicate(true)
					var cur_pv: Variant = cur_ugc_p.get(p_name, cap_spec.get("default"))
					var badge_s: String = UgcProceduralAssetBuilder.format_param_badge(cap_spec, cur_pv)
					var is_on_b: bool = (String(cap_spec.get("type", "")) == "bool" and bool(cur_pv))
					_add_pill_btn(badge_s, "切换程序化二级参数 [%s] (支持 Ctrl+Z 撤销)" % p_name, is_on_b, func() -> void:
						var r_now: Dictionary = scene_loader.find_record_by_uid(cap_uid)
						if not r_now.is_empty():
							var cp_s: Dictionary = ((r_now["data"] as Dictionary).get("ugc_params", {}) as Dictionary) if (r_now["data"] as Dictionary).get("ugc_params", null) is Dictionary else {}
							var cv_now: Variant = cp_s.get(p_name, cap_spec.get("default"))
							var nxt_v: Variant = UgcProceduralAssetBuilder.cycle_param_value(cap_spec, cv_now, 1)
							var patch_d: Dictionary = {p_name: nxt_v}
							if p_name == "tiers" and String(b_meta.get("archetype", "")) == "ugc_bookshelf":
								patch_d["height_m"] = snappedf(1.45 + float(int(nxt_v)) * 0.62, 0.05)
							var result := execute_ugc_mutation_with_history(cap_uid, -1, patch_d, false, true)
							if result.get("ok", false):
								_show_toast("已更新 #%s %s" % [cap_uid, UgcProceduralAssetBuilder.format_param_badge(cap_spec, nxt_v)])
							else:
								_show_toast(str(result.get("msg", "参数未更新")))
					)

		_add_pill_btn("✕删", "移除该资产 (关联联动边自动入栈，按 Ctrl+Z 可完整恢复)", false, func() -> void:
			delete_asset_by_uid_with_history(cap_uid)
			clear_inspected_target()
		)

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
		var building_name := str(b_spec.get("display_name", b_th.get("label", inspected_id)))
		context_title_lbl.tooltip_text = inspected_id
		context_title_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		context_title_lbl.text = "◆ %s (%.1f×%.1fm)" % [building_name, float(b_spec.get("width_m", 4.0)), float(b_spec.get("depth_m", 3.0))]
		context_badge_lbl.text = "%dF·%s·%s" % [int(b_spec.get("floors", 1)), r_lbl, String(b_th.get("label", ""))]

		_add_pill_btn("%d层▸" % int(b_spec.get("floors", 1)), "切换 1层 / 2层 参数化楼高 [L]", true, func() -> void:
			_toggle_building_floors()
			_rebuild_context_pill()
		)
		_add_pill_btn("顶:%s" % r_lbl, "切换双坡/四坡/钟楼悬山屋顶 [K]", false, func() -> void:
			_cycle_building_roof()
			_rebuild_context_pill()
		)
		_add_pill_btn("立面主题", "切换外墙木材/砖石/灰泥配色主题 [G]", false, func() -> void:
			_cycle_arch_theme()
			_rebuild_context_pill()
		)
		_add_pill_btn("-宽", "缩小建筑开间宽度 ([)", false, func() -> void:
			_resize_active_arch(-0.5, 0.0)
			_rebuild_context_pill()
		)
		_add_pill_btn("+宽", "扩大建筑开间宽度 (])", false, func() -> void:
			_resize_active_arch(0.5, 0.0)
			_rebuild_context_pill()
		)
		var cur_wm: String = String(b_spec.get("wing_mode", "none"))
		_add_pill_btn("翼:%s▸" % OutdoorBuildingBuilder.wing_label_zh(cur_wm).replace("副翼", "").replace("附楼", ""), "切换 L型左翼 / L型右翼 / T型后附楼 拓扑结构 (支持 Ctrl+Z)", cur_wm != "none", func() -> void:
			_cycle_building_wing()
			_rebuild_context_pill()
		)
		var cur_st: bool = bool(b_spec.get("has_exterior_stair", false))
		_add_pill_btn("外梯:%s" % ("开" if cur_st else "关"), "开关侧面外挂可攀爬石木楼梯与挑台 (支持 Ctrl+Z)", cur_st, func() -> void:
			_toggle_building_stair()
			_rebuild_context_pill()
		)
		var cur_pc: bool = bool(b_spec.get("recessed_porch", false))
		_add_pill_btn("凹廊:%s" % ("开" if cur_pc else "关"), "开关首层内退遮雨门廊 (支持 Ctrl+Z)", cur_pc, func() -> void:
			_toggle_building_porch()
			_rebuild_context_pill()
		)
		_add_pill_btn("切房", "切换下一栋室外参数化建筑 [B]", false, func() -> void:
			_cycle_selected_building()
			_rebuild_context_pill()
		)
		_add_pill_btn("+新房", "在视野中心新建一栋参数化小屋 [N]", false, func() -> void:
			_spawn_new_building_at_center()
			_rebuild_context_pill()
		)

		context_pill.visible = true
		if btn_arch_inspect != null:
			_style_button(btn_arch_inspect, true, true)
		_update_context_pill_screen_position()
		return

	if inspected_kind == "room" and scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
		var rs: Dictionary = scene_loader.room_spec
		var th: Dictionary = RoomShellBuilder.get_theme_by_id(String(rs.get("theme", "oak_warm")))
		context_title_lbl.text = "◆ 主厅 %.1f×%.1fm" % [float(rs.get("width_m", 16.0)), float(rs.get("depth_m", 10.5))]
		var wing := RoomShellBuilder.front_wing(rs)
		if wing.has_area():
			context_title_lbl.text += " + 前厅 %.1f×%.1fm" % [wing.size.x, wing.size.y]
		context_badge_lbl.text = String(th.get("label", ""))

		_add_pill_btn("墙裙主题", "切换整屋基准护墙板与地板拼花主题 [G]", true, func() -> void:
			_cycle_arch_theme()
			_rebuild_context_pill()
		)
		_add_pill_btn("室内装修[Y]", "整屋装修、局部分区与开窗 [Y]", false, func() -> void:
			set_terra_mode(true)
		)
		_add_pill_btn("-宽", "收缩房间开间宽度 ([)", false, func() -> void:
			_resize_active_arch(-0.5, 0.0)
			_rebuild_context_pill()
		)
		_add_pill_btn("+宽", "扩展房间开间宽度 (])", false, func() -> void:
			_resize_active_arch(0.5, 0.0)
			_rebuild_context_pill()
		)
		_add_pill_btn("-深", "收缩房间进深 (-)", false, func() -> void:
			_resize_active_arch(0.0, -0.5)
			_rebuild_context_pill()
		)
		_add_pill_btn("+深", "扩展房间进深 (=)", false, func() -> void:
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

	var target_sp: Vector2 = _world_to_screen(anc[1] as Vector3)
	var win_sz: Vector2 = get_viewport_rect().size
	var pill_sz: Vector2 = context_pill.get_combined_minimum_size()
	context_pill.size = pill_sz

	var bot_h: float = 180.0 if is_paint_panel_open else 136.0
	var min_x_p: float = 12.0
	var max_x_p: float = maxf(12.0, win_sz.x - pill_sz.x - 12.0)
	var min_y_p: float = 48.0
	var max_y_p: float = maxf(48.0, win_sz.y - bot_h - pill_sz.y - 10.0)

	# 收集在场 OC 角色头脸屏幕矩形，自动择优避让绝不遮挡角色脸部!
	var char_rects: Array[Rect2] = []
	if scene_loader != null:
		for act in scene_loader.resident_actors:
			if is_instance_valid(act):
				var csp: Vector2 = _world_to_screen(act.global_position + Vector3(0.0, 1.35, 0.0))
				char_rects.append(Rect2(csp - Vector2(36.0, 48.0), Vector2(72.0, 96.0)))
				if not act.active_bubble_info.is_empty():
					char_rects.append(Rect2(csp - Vector2(96.0, 108.0), Vector2(192.0, 56.0)))

	var cands: Array[Vector2] = [
		Vector2(target_sp.x + 28.0, target_sp.y - pill_sz.y * 0.55),
		Vector2(target_sp.x - pill_sz.x * 0.5, target_sp.y + 42.0),
		Vector2(target_sp.x + 28.0, target_sp.y + 38.0),
		Vector2(target_sp.x - pill_sz.x - 28.0, target_sp.y - pill_sz.y * 0.55),
		Vector2(target_sp.x - pill_sz.x * 0.5, target_sp.y - pill_sz.y - 54.0)
	]
	var best_pos: Vector2 = Vector2(clampf(cands[0].x, min_x_p, max_x_p), clampf(cands[0].y, min_y_p, max_y_p))
	var best_penalty: float = 1e9
	for ci_p in range(cands.size()):
		var raw_c: Vector2 = cands[ci_p]
		var cx_p: float = clampf(raw_c.x, min_x_p, max_x_p)
		var cy_p: float = clampf(raw_c.y, min_y_p, max_y_p)
		var p_rect: Rect2 = Rect2(Vector2(cx_p, cy_p), pill_sz)
		var pen: float = float(ci_p) * 18.0 + absf(raw_c.x - cx_p) * 1.5 + absf(raw_c.y - cy_p) * 1.5
		if p_rect.grow(6.0).has_point(target_sp):
			pen += 280.0
		for cr in char_rects:
			if p_rect.intersects(cr):
				var inter: Rect2 = p_rect.intersection(cr)
				pen += 900.0 + inter.size.x * inter.size.y * 0.25
		if pen < best_penalty:
			best_penalty = pen
			best_pos = Vector2(cx_p, cy_p)
	context_pill.position = Vector2(round(best_pos.x), round(best_pos.y))

	if context_leader != null:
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
		context_leader.accent_col = Color("#9EE8DF") if inspected_kind != "asset" else Color("#FFE58F")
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


func _make_panel_style(bg_hex: String, border_hex: String = "#422A2D", pad_h: int = 6, pad_v: int = 4) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(bg_hex)
	sb.border_color = Color(border_hex)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


func _style_button(btn: Button, active: bool = false, compact: bool = false, custom_active_bg: String = "") -> void:
	if btn == null:
		return
	if pixel_font != null:
		btn.add_theme_font_override("font", pixel_font)
	btn.add_theme_font_size_override("font_size", 12)
	btn.add_theme_color_override("font_color", Color("#FFF9E8") if active else Color("#E2D6C3"))
	var act_bg: String = custom_active_bg if (active and not custom_active_bg.is_empty()) else "#5E7E62"
	var bg: String = act_bg if active else "#352726"
	var bd: String = ("#9EE8DF" if not custom_active_bg.is_empty() else "#CBE8B8") if active else "#543B3D"
	var ph: int = 5 if compact else 6
	var pv: int = 3 if compact else 4
	var normal_sb: StyleBoxFlat = _make_panel_style(bg, bd, ph, pv)
	var hover_sb: StyleBoxFlat = _make_panel_style("#6F8F72" if active else "#4A3636", "#E6C490", ph, pv)
	btn.add_theme_stylebox_override("normal", normal_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", hover_sb)
	btn.focus_mode = Control.FOCUS_NONE


func _make_label(txt: String, col_hex: String = "#F5ECD8", fsize: int = 12) -> Label:
	var lb: Label = Label.new()
	lb.text = txt
	if pixel_font != null:
		lb.add_theme_font_override("font", pixel_font)
	lb.add_theme_font_size_override("font_size", fsize)
	lb.add_theme_color_override("font_color", Color(col_hex))
	return lb


static func _shorten_card_title(raw_label: String, max_chars: int = 6) -> String:
	var clean: String = raw_label.replace("UGC·", "").replace("自制·", "").replace("印章·", "").strip_edges()
	if clean.length() <= max_chars:
		return clean
	return clean.substr(0, max_chars)


func refresh_scene_buttons(active_idx: int = -1) -> void:
	if active_idx >= 0:
		active_scene_btn_idx = active_idx
	if scene_btns_box == null:
		return
	for c in scene_btns_box.get_children():
		c.queue_free()
	var items: Array[Dictionary] = world_topology.scenes if world_topology != null else ValleyWorldTopology.BUILTIN_SCENES
	var max_show: int = mini(items.size(), ValleyWorldTopology.BUILTIN_SCENES.size())
	for si in range(max_show):
		var sd: Dictionary = items[si]
		var sbtn: Button = Button.new()
		sbtn.text = String(sd.get("short", "[%d]" % (si + 1)))
		sbtn.tooltip_text = String(sd.get("title", ""))
		_style_button(sbtn, si == active_scene_btn_idx, true)
		var cap_si: int = si
		sbtn.pressed.connect(func() -> void: emit_signal("request_switch_scene", cap_si))
		scene_btns_box.add_child(sbtn)
	if items.size() > max_show:
		var more := MenuButton.new()
		more.flat = false
		var selected := active_scene_btn_idx >= max_show and active_scene_btn_idx < items.size()
		more.text = (String(items[active_scene_btn_idx].short) if selected else "房间") + " ▾"
		more.tooltip_text = "其他建筑与自建房间"
		_style_button(more, active_scene_btn_idx >= max_show, true)
		var popup := more.get_popup()
		# Keep the top level short and show each house's connected spaces together.
		var groups := {}
		for si in range(items.size()):
			var item: Dictionary = items[si]
			var home: String = item.get("parent", item.path)
			home = world_topology.upper_floors.get(home, home)
			if not world_topology.room_doors.has(home):
				if si >= max_show:
					popup.add_item(item.title, si)
				continue
			if not groups.has(home):
				var group := PopupMenu.new()
				group.id_pressed.connect(func(idx: int) -> void: emit_signal("request_switch_scene", idx))
				popup.add_submenu_node_item(world_topology.get_friendly_title(home), group)
				groups[home] = group
			var menu: PopupMenu = groups[home]
			var name_s: String = item.title.trim_prefix(world_topology.get_friendly_title(home) + " · ") if item.has("parent") else "主厅"
			menu.add_radio_check_item(name_s, si)
			menu.set_item_checked(menu.item_count - 1, si == active_scene_btn_idx)
		popup.id_pressed.connect(func(idx: int) -> void: emit_signal("request_switch_scene", idx))
		scene_btns_box.add_child(more)


func _build_ui() -> void:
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
	mq_sb.bg_color = Color("#FFE58F26")
	mq_sb.border_color = Color("#FFE58F")
	mq_sb.set_border_width_all(2)
	mq_sb.set_corner_radius_all(3)
	marquee_box_panel.add_theme_stylebox_override("panel", mq_sb)
	add_child(marquee_box_panel)

	# 1. r20 极简单行顶栏 (高度仅 36px，腾出通透 3D 视口!)
	top_bar = PanelContainer.new()
	top_bar.anchor_left = 0.0
	top_bar.anchor_right = 1.0
	top_bar.anchor_top = 0.0
	top_bar.anchor_bottom = 0.0
	top_bar.offset_left = 8
	top_bar.offset_top = 6
	top_bar.offset_right = -8
	top_bar.offset_bottom = 42
	top_bar.add_theme_stylebox_override("panel", _make_panel_style("#261B1AE8", "#422A2D", 6, 4))
	add_child(top_bar)

	var row1: HBoxContainer = HBoxContainer.new()
	row1.add_theme_constant_override("separation", 3)
	top_bar.add_child(row1)

	scene_btns_box = HBoxContainer.new()
	scene_btns_box.add_theme_constant_override("separation", 2)
	row1.add_child(scene_btns_box)
	refresh_scene_buttons(0)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(spacer)

	btn_build_mode = Button.new()
	btn_build_mode.text = "建造"
	btn_build_mode.tooltip_text = "SUMMERHOUSE 积木/蓝图/组合印章建造态（退出请按 Tab / Esc 或点右侧[退出]）"
	_style_button(btn_build_mode, true, true)
	btn_build_mode.pressed.connect(activate_build_mode)
	row1.add_child(btn_build_mode)

	btn_grab_mode = Button.new()
	btn_grab_mode.text = "[Space]抓手"
	btn_grab_mode.tooltip_text = "无损原位拖拽/检视已放置家具 (保留UID与联动连线，支持X-Ray穿透拾取!)"
	_style_button(btn_grab_mode, false, true)
	btn_grab_mode.pressed.connect(func() -> void: set_grab_mode(not is_grab_mode))
	row1.add_child(btn_grab_mode)

	btn_terra = Button.new()
	btn_terra.text = "[Y]地形"
	btn_terra.tooltip_text = "动森式分层悬崖/水脉瀑布/石阶岛建铲"
	_style_button(btn_terra, false, true)
	btn_terra.pressed.connect(func() -> void: set_terra_mode(not is_terra_mode))
	row1.add_child(btn_terra)

	btn_topology = Button.new()
	btn_topology.text = "[~]连线"
	btn_topology.tooltip_text = "跨资产功能连线、3D碰撞盒与寻路拓扑图"
	_style_button(btn_topology, false, true)
	btn_topology.pressed.connect(func() -> void: set_topology_mode(not is_topology_mode))
	row1.add_child(btn_topology)

	btn_xray = Button.new()
	btn_xray.text = "[\\]透视:自动"
	btn_xray.tooltip_text = "切换近景遮挡 2x2 Bayer 硬像素棋盘格镂空透视 (自动透镜 -> 前剖透视 -> 关闭，快捷键 \\)"
	_update_xray_button_visual()
	btn_xray.pressed.connect(cycle_xray_mode)
	row1.add_child(btn_xray)

	btn_solar_prev = Button.new()
	btn_solar_prev.text = "◀"
	btn_solar_prev.tooltip_text = "太阳时刻倒退 45 分钟 (F2)"
	_style_button(btn_solar_prev, false, true)
	btn_solar_prev.pressed.connect(func() -> void: emit_signal("request_adjust_solar_hour", -0.75))
	row1.add_child(btn_solar_prev)

	btn_solar_badge = Button.new()
	btn_solar_badge.text = "☀10:30"
	btn_solar_badge.tooltip_text = "点击切换晴昼 10:30 / 晚霞 17:35 / 星夜 21:30"
	_style_button(btn_solar_badge, false, true)
	btn_solar_badge.pressed.connect(func() -> void: emit_signal("request_adjust_solar_hour", 999.0))
	row1.add_child(btn_solar_badge)

	btn_solar_next = Button.new()
	btn_solar_next.text = "▶"
	btn_solar_next.tooltip_text = "太阳时刻推进 45 分钟 (F3)"
	_style_button(btn_solar_next, false, true)
	btn_solar_next.pressed.connect(func() -> void: emit_signal("request_adjust_solar_hour", 0.75))
	row1.add_child(btn_solar_next)

	btn_arch_inspect = Button.new()
	btn_arch_inspect.text = "建筑"
	btn_arch_inspect.tooltip_text = "在目标建筑或室内房壳旁弹出情境浮动改参胶囊 ([B]选房 / 房壳主题与尺寸)"
	_style_button(btn_arch_inspect, false, true)
	btn_arch_inspect.pressed.connect(_toggle_arch_context_inspector)
	row1.add_child(btn_arch_inspect)

	btn_marquee = Button.new()
	btn_marquee.text = "框选"
	btn_marquee.tooltip_text = "矩形框选多物件与联动边，一键打包为带缩略图的组合印章"
	_style_button(btn_marquee, false, true)
	btn_marquee.pressed.connect(func() -> void: set_marquee_mode(not is_marquee_mode))
	row1.add_child(btn_marquee)

	btn_save_prefab = Button.new()
	btn_save_prefab.text = "存印章"
	_style_button(btn_save_prefab, true, true)
	btn_save_prefab.visible = false
	btn_save_prefab.pressed.connect(_capture_marquee_to_prefab_action)
	row1.add_child(btn_save_prefab)

	btn_undo = Button.new()
	btn_undo.text = "撤"
	btn_undo.tooltip_text = "撤销上一步 (Ctrl+Z，含跨资产联动边恢复)"
	_style_button(btn_undo, false, true)
	btn_undo.pressed.connect(perform_undo)
	row1.add_child(btn_undo)

	btn_redo = Button.new()
	btn_redo.text = "重"
	btn_redo.tooltip_text = "重做下一步 (Ctrl+Y)"
	_style_button(btn_redo, false, true)
	btn_redo.pressed.connect(perform_redo)
	row1.add_child(btn_redo)

	var btn_save: Button = Button.new()
	btn_save.text = "存"
	btn_save.tooltip_text = "保存本地世界进度 (Ctrl+S)"
	_style_button(btn_save, true, true)
	btn_save.pressed.connect(_save_json_now)
	row1.add_child(btn_save)

	btn_exit_workbench = Button.new()
	btn_exit_workbench.text = "退出"
	btn_exit_workbench.tooltip_text = "退出建造模式，返回日常视角 [Tab / Esc]"
	_style_button(btn_exit_workbench, true, true, "#7D3E3B")
	btn_exit_workbench.pressed.connect(func() -> void: set_workbench_open(false))
	row1.add_child(btn_exit_workbench)

	# 2. r20 选中目标旁情境浮动小工具条 (Context Inspector Pill)
	context_pill = PanelContainer.new()
	context_pill.visible = false
	context_pill.add_theme_stylebox_override("panel", _make_panel_style("#281D1CF4", "#E6C490", 7, 5))
	add_child(context_pill)

	var cp_vbox: VBoxContainer = VBoxContainer.new()
	cp_vbox.add_theme_constant_override("separation", 4)
	context_pill.add_child(cp_vbox)

	var cp_head: HBoxContainer = HBoxContainer.new()
	cp_head.add_theme_constant_override("separation", 6)
	cp_vbox.add_child(cp_head)

	context_title_lbl = _make_label("◆ #asset", "#FFE58F", 12)
	cp_head.add_child(context_title_lbl)

	context_badge_lbl = _make_label("", "#9EE8DF", 12)
	context_badge_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cp_head.add_child(context_badge_lbl)

	var btn_cp_close: Button = Button.new()
	btn_cp_close.text = "×"
	btn_cp_close.tooltip_text = "收起情境浮动工具条"
	_style_button(btn_cp_close, false, true)
	btn_cp_close.pressed.connect(clear_inspected_target)
	cp_head.add_child(btn_cp_close)

	context_actions_box = HBoxContainer.new()
	context_actions_box.add_theme_constant_override("separation", 3)
	cp_vbox.add_child(context_actions_box)

	# 3. 悬浮 35 色带自由像素涂装工作条 (贴合在缩略图抽屉正上方)
	paint_panel = PanelContainer.new()
	paint_panel.visible = false
	paint_panel.anchor_left = 0.0
	paint_panel.anchor_right = 1.0
	paint_panel.anchor_top = 1.0
	paint_panel.anchor_bottom = 1.0
	paint_panel.offset_left = 8
	paint_panel.offset_right = -8
	paint_panel.offset_top = -176
	paint_panel.offset_bottom = -135
	paint_panel.add_theme_stylebox_override("panel", _make_panel_style("#2B1E1EF2", "#E6C490", 6, 4))
	add_child(paint_panel)

	var p_hbox: HBoxContainer = HBoxContainer.new()
	p_hbox.add_theme_constant_override("separation", 6)
	paint_panel.add_child(p_hbox)

	p_hbox.add_child(_make_label("35色带涂装:", "#FFE58F", 12))

	paint_slots_box = HBoxContainer.new()
	paint_slots_box.add_theme_constant_override("separation", 4)
	p_hbox.add_child(paint_slots_box)

	var sw_scroll: ScrollContainer = ScrollContainer.new()
	sw_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sw_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sw_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sw_scroll.custom_minimum_size = Vector2(0, 28)
	p_hbox.add_child(sw_scroll)

	paint_swatches_box = HBoxContainer.new()
	paint_swatches_box.add_theme_constant_override("separation", 3)
	sw_scroll.add_child(paint_swatches_box)

	var btn_reset_paint: Button = Button.new()
	btn_reset_paint.text = "[清原色]"
	_style_button(btn_reset_paint, false, true)
	btn_reset_paint.pressed.connect(func() -> void:
		active_custom_remap.clear()
		_rebuild_paint_panel()
		_refresh_ghost_mesh()
		_refresh_status_text()
		_show_toast("已恢复当前积木默认五阶原色")
	)
	p_hbox.add_child(btn_reset_paint)

	# 4. r20 底部 32x32 等轴像素缩略图卡片抽屉 (高度 126px: 24px 分类与搜索头 + 88px 2x整数像素卡片带)
	bottom_panel = PanelContainer.new()
	bottom_panel.anchor_left = 0.0
	bottom_panel.anchor_right = 1.0
	bottom_panel.anchor_top = 1.0
	bottom_panel.anchor_bottom = 1.0
	bottom_panel.offset_left = 8
	bottom_panel.offset_right = -8
	bottom_panel.offset_top = -132
	bottom_panel.offset_bottom = -6
	bottom_panel.add_theme_stylebox_override("panel", _make_panel_style("#261B1AEF", "#422A2D", 6, 4))
	add_child(bottom_panel)

	var b_vbox: VBoxContainer = VBoxContainer.new()
	b_vbox.add_theme_constant_override("separation", 4)
	bottom_panel.add_child(b_vbox)

	var header_row: HBoxContainer = HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 4)
	b_vbox.add_child(header_row)

	cat_tabs_box = HBoxContainer.new()
	cat_tabs_box.add_theme_constant_override("separation", 3)
	header_row.add_child(cat_tabs_box)

	search_input = LineEdit.new()
	search_input.placeholder_text = "搜名称/ID..."
	search_input.custom_minimum_size = Vector2(96, 22)
	search_input.focus_mode = Control.FOCUS_CLICK
	if pixel_font != null:
		search_input.add_theme_font_override("font", pixel_font)
	search_input.add_theme_font_size_override("font_size", 12)
	search_input.add_theme_color_override("font_color", Color("#FFF9E8"))
	search_input.add_theme_color_override("font_placeholder_color", Color("#9E8D7B"))
	var le_sb: StyleBoxFlat = _make_panel_style("#1E1514", "#664B4A", 5, 2)
	var le_focus: StyleBoxFlat = _make_panel_style("#231918", "#FFE58F", 5, 2)
	search_input.add_theme_stylebox_override("normal", le_sb)
	search_input.add_theme_stylebox_override("focus", le_focus)
	search_input.text_changed.connect(func(new_txt: String) -> void:
		drawer_search_query = new_txt.strip_edges()
		if btn_clear_search != null:
			btn_clear_search.visible = not drawer_search_query.is_empty()
		_rebuild_drawer_items()
	)
	header_row.add_child(search_input)

	btn_clear_search = Button.new()
	btn_clear_search.text = "×"
	btn_clear_search.visible = false
	btn_clear_search.tooltip_text = "清空搜索过滤"
	_style_button(btn_clear_search, false, true)
	btn_clear_search.pressed.connect(func() -> void: set_drawer_search_filter(""))
	header_row.add_child(btn_clear_search)

	btn_paint_toggle = Button.new()
	btn_paint_toggle.text = "[I]涂装"
	btn_paint_toggle.tooltip_text = "35 色带自由像素涂装台"
	_style_button(btn_paint_toggle, false, true)
	btn_paint_toggle.pressed.connect(func() -> void: toggle_paint_studio(-1))
	header_row.add_child(btn_paint_toggle)

	btn_chem_toggle = Button.new()
	btn_chem_toggle.text = "[H]彩蛋"
	btn_chem_toggle.tooltip_text = "切换 SUMMERHOUSE 邻域微生态语境彩蛋"
	_style_button(btn_chem_toggle, true, true)
	btn_chem_toggle.pressed.connect(_toggle_context_chemistry_action)
	header_row.add_child(btn_chem_toggle)

	btn_biome = Button.new()
	btn_biome.text = "[M]季"
	btn_biome.tooltip_text = "切换室外四季生态色盘"
	_style_button(btn_biome, false, true)
	btn_biome.pressed.connect(func() -> void: emit_signal("request_cycle_biome"))
	header_row.add_child(btn_biome)

	btn_weather = Button.new()
	btn_weather.text = "[U]气"
	btn_weather.tooltip_text = "切换实时花粉/夏雨/落叶天气"
	_style_button(btn_weather, false, true)
	btn_weather.pressed.connect(func() -> void: emit_signal("request_cycle_weather"))
	header_row.add_child(btn_weather)

	var btn_exp_json: Button = Button.new()
	btn_exp_json.text = "导码"
	btn_exp_json.tooltip_text = "导出当前资产/世界快照 JSON 到剪贴板与桥接文件"
	_style_button(btn_exp_json, false, true)
	btn_exp_json.pressed.connect(_export_ugc_json_to_bridge)
	header_row.add_child(btn_exp_json)

	var btn_imp_json: Button = Button.new()
	btn_imp_json.text = "读码"
	btn_imp_json.tooltip_text = "热加载 Agent / 剪贴板 UGC 蓝图、印章或功能补丁 JSON"
	_style_button(btn_imp_json, false, true)
	btn_imp_json.pressed.connect(_import_ugc_json_from_bridge)
	header_row.add_child(btn_imp_json)

	status_label = _make_label("", "#F6DC8C", 12)
	status_label.horizontal_alignment = HorizontalAlignment.HORIZONTAL_ALIGNMENT_RIGHT
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.clip_text = true
	header_row.add_child(status_label)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.custom_minimum_size = Vector2(0, 88)
	b_vbox.add_child(scroll)

	drawer_items_box = HBoxContainer.new()
	drawer_items_box.add_theme_constant_override("separation", 6)
	scroll.add_child(drawer_items_box)

	toast_label = _make_label("", "#CBE8B8", 12)
	toast_label.position = Vector2(14, 46)
	add_child(toast_label)


func set_drawer_search_filter(query: String) -> void:
	drawer_search_query = query.strip_edges()
	if search_input != null and search_input.text != drawer_search_query:
		search_input.text = drawer_search_query
	if btn_clear_search != null:
		btn_clear_search.visible = not drawer_search_query.is_empty()
	_rebuild_drawer_items()


func _make_thumbnail_card(
	item_key: String,
	raw_title: String,
	badge_txt: String,
	badge_hex: String,
	tooltip_s: String,
	is_selected: bool,
	on_click: Callable,
	is_wall_card: bool = false
) -> Button:
	var card: Button = Button.new()
	card.custom_minimum_size = Vector2(84, 84)
	card.tooltip_text = tooltip_s
	card.focus_mode = Control.FOCUS_NONE

	var bg_hex: String = ("#366865F6" if is_wall_card else "#49694FF6") if is_selected else ("#213337F2" if is_wall_card else "#332423F2")
	var bd_hex: String = "#FFE58F" if is_selected else ("#63B5B0" if is_wall_card else "#593F40")
	var hv_bg_hex: String = ("#437A76F8" if is_wall_card else "#597A5FF8") if is_selected else ("#2D474DF6" if is_wall_card else "#453130F6")
	var sb_n: StyleBoxFlat = _make_panel_style(bg_hex, bd_hex, 3, 2)
	var sb_h: StyleBoxFlat = _make_panel_style(hv_bg_hex, "#FFE58F" if is_selected else "#E6C490", 3, 2)
	card.add_theme_stylebox_override("normal", sb_n)
	card.add_theme_stylebox_override("hover", sb_h)
	card.add_theme_stylebox_override("pressed", sb_h)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = 2
	inner.offset_right = -2
	inner.offset_top = 2
	inner.offset_bottom = -2
	inner.add_theme_constant_override("separation", 1)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(inner)

	var icon_box: Control = Control.new()
	icon_box.custom_minimum_size = Vector2(78, 64)
	icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(icon_box)

	var tex_rect: TextureRect = TextureRect.new()
	tex_rect.position = Vector2(7, 0)
	tex_rect.size = Vector2(64, 64)
	tex_rect.texture = thumb_baker.get_icon_texture(item_key) if thumb_baker != null else null
	tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_box.add_child(tex_rect)

	if not badge_txt.is_empty():
		if is_wall_card:
			var b_pill: PanelContainer = PanelContainer.new()
			b_pill.position = Vector2(0, 0)
			b_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b_pill.add_theme_stylebox_override("panel", _make_panel_style("#143135EE", "#7BE3D8", 3, 0))
			var b_lbl: Label = _make_label(badge_txt, badge_hex, 12)
			b_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b_pill.add_child(b_lbl)
			icon_box.add_child(b_pill)
		else:
			var b_lbl: Label = _make_label(badge_txt, badge_hex, 12)
			b_lbl.position = Vector2(1, -1)
			b_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icon_box.add_child(b_lbl)

	var name_lbl: Label = _make_label(_shorten_card_title(raw_title, 6), "#FFFDF2" if is_selected else "#E6D9C7", 12)
	name_lbl.horizontal_alignment = HorizontalAlignment.HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(name_lbl)

	card.pressed.connect(on_click)
	return card


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if grabbed_node != null:
			_cancel_active_grab()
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
	if btn_undo != null:
		btn_undo.text = "撤%d" % undo_stack.size() if not undo_stack.is_empty() else "撤"
	if btn_redo != null:
		btn_redo.text = "重%d" % redo_stack.size() if not redo_stack.is_empty() else "重"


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
		c.queue_free()
	for c in paint_swatches_box.get_children():
		c.queue_free()
	if not is_paint_panel_open or is_prefab_stamp_mode or not catalog.has_block(active_block_id):
		return

	var src_ramps: Array[String] = catalog.get_paintable_source_ramps(active_block_id)
	if src_ramps.is_empty():
		paint_slots_box.add_child(_make_label("(无涂装槽)", "#B8A894", 12))
		return
	active_paint_slot_idx = clampi(active_paint_slot_idx, 0, src_ramps.size() - 1)
	var cur_src: String = src_ramps[active_paint_slot_idx]
	var cur_dst: String = String(active_custom_remap.get(cur_src, cur_src))

	for si in range(src_ramps.size()):
		var sr: String = src_ramps[si]
		var mapped_r: String = String(active_custom_remap.get(sr, sr))
		var sbtn: Button = Button.new()
		var short_n: String = sr.replace("fabric_", "布:").replace("wood_", "木:").replace("wall_", "墙:").replace("roof_", "瓦:").replace("stone_", "石:").replace("foliage_", "叶:")
		sbtn.text = "槽%d·%s" % [si + 1, short_n]
		_style_button(sbtn, si == active_paint_slot_idx, true)
		var col_preview_c: Color = catalog.ramp_base_colors.get(mapped_r, Color("#E2D6C3"))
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
		sw_btn.tooltip_text = "%s -> %s (Shift+左键或情境胶囊[换色]可直接刷涂场上物件)" % [cur_src, r_name]
		var sw_col: Color = catalog.ramp_base_colors.get(r_name, Color("#D9CAB4"))
		var is_cur: bool = (r_name == cur_dst)
		var sb_n: StyleBoxFlat = StyleBoxFlat.new()
		sb_n.bg_color = sw_col
		sb_n.border_color = Color("#FFFDF5") if is_cur else Color("#422A2D")
		sb_n.set_border_width_all(3 if is_cur else 1)
		sb_n.set_corner_radius_all(3)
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
			_show_toast("自由涂装 [%s -> %s] (Shift+点击场上物件或点情境胶囊[换色]即刻刷色!)" % [cur_src, cap_dst])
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
		var title := _make_label(RoomShellBuilder.Finishes.LABELS[field], "#FFE58F")
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(title)
		var pick := OptionButton.new()
		pick.name = field
		pick.custom_minimum_size = Vector2(143, 32)
		pick.fit_to_longest_item = false
		_style_button(pick, active.has(field))
		if pixel_font != null:
			pick.get_popup().add_theme_font_override("font", pixel_font)
		pick.get_popup().add_theme_font_size_override("font_size", 14)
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
	var actions := VBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	var roll := Button.new()
	roll.text = "换一套"
	roll.custom_minimum_size.x = 104
	_style_button(roll, true)
	roll.pressed.connect(func() -> void:
		var seed_value := int(active.get("seed", scene_loader.current_scene_path.hash() % 100000))
		apply_room_finishes({"seed": (seed_value + 1) % 2147483647})
	)
	actions.add_child(roll)
	var reset := Button.new()
	reset.text = "恢复主题"
	_style_button(reset)
	reset.pressed.connect(func() -> void: apply_room_finishes({}))
	actions.add_child(reset)
	drawer_items_box.add_child(actions)


func _rebuild_mode_drawer() -> void:
	if search_input != null:
		search_input.visible = (not is_topology_mode) and (not is_terra_mode)
	if btn_clear_search != null:
		btn_clear_search.visible = (not is_topology_mode) and (not is_terra_mode) and (not drawer_search_query.is_empty())

	if is_topology_mode:
		for c in cat_tabs_box.get_children():
			c.queue_free()
		var topo_tab: Button = Button.new()
		var rpc_badge: String = (" · RPC:%d" % rpc_daemon.active_port) if (rpc_daemon != null and rpc_daemon.is_listening) else ""
		topo_tab.text = "Agent契约 × 联动总线 × 10层碰撞%s" % rpc_badge
		_style_button(topo_tab, true, true)
		cat_tabs_box.add_child(topo_tab)

		var col_on: bool = topology_overlay != null and topology_overlay.show_collision_wireframes
		var col_btn: Button = Button.new()
		col_btn.text = "[碰撞盒:开]" if col_on else "[碰撞盒:关]"
		_style_button(col_btn, col_on, true)
		col_btn.pressed.connect(func() -> void:
			if topology_overlay != null:
				topology_overlay.show_collision_wireframes = not topology_overlay.show_collision_wireframes
				topology_overlay.queue_redraw()
			_rebuild_mode_drawer()
			_refresh_status_text()
		)
		cat_tabs_box.add_child(col_btn)

		var nav_on: bool = topology_overlay != null and topology_overlay.show_nav_graph
		var nav_btn: Button = Button.new()
		var nav_cnt: int = nav_graph.walkable_count if nav_graph != null else 0
		nav_btn.text = ("[寻路网:开·%d点]" % nav_cnt) if nav_on else "[寻路网:关]"
		_style_button(nav_btn, nav_on, true)
		nav_btn.pressed.connect(func() -> void:
			if topology_overlay != null:
				topology_overlay.nav_graph = nav_graph
				topology_overlay.show_nav_graph = not topology_overlay.show_nav_graph
				topology_overlay.queue_redraw()
			_rebuild_mode_drawer()
			_refresh_status_text()
		)
		cat_tabs_box.add_child(nav_btn)

		var back_b0: Button = Button.new()
		back_b0.text = "返回缩略图抽屉 [~]"
		_style_button(back_b0, false, true)
		back_b0.pressed.connect(func() -> void: set_topology_mode(false))
		cat_tabs_box.add_child(back_b0)

		for c in drawer_items_box.get_children():
			c.queue_free()

		var btn_snap: Button = Button.new()
		btn_snap.text = "导出 Agent 世界功能感知快照 (agent_world_snapshot.json)"
		_style_button(btn_snap, true)
		btn_snap.pressed.connect(_export_ugc_json_to_bridge)
		drawer_items_box.add_child(btn_snap)

		if scene_loader != null and not scene_loader.is_indoor_scene:
			var btn_mk_room: Button = Button.new()
			btn_mk_room.text = "由大门一键派生专属新独立室内房间 [Enter]"
			_style_button(btn_mk_room, true)
			btn_mk_room.pressed.connect(_spawn_linked_interior_for_target_door_action)
			drawer_items_box.add_child(btn_mk_room)

		if scene_loader != null and scene_loader.capability_bus != null:
			for lnk in scene_loader.capability_bus.asset_links:
				if String(lnk.get("when_signal", "")) == "on_vacated":
					continue
				var su: String = String(lnk.get("source_uid", ""))
				var tu: String = String(lnk.get("target_uid", ""))
				var act_id: String = String(lnk.get("do_action", ""))
				var lbtn: Button = Button.new()
				lbtn.text = "试触发: %s -> %s.%s" % [su, tu, act_id]
				_style_button(lbtn, false, true)
				lbtn.pressed.connect(func() -> void:
					scene_loader.capability_bus.invoke_asset_action(scene_loader, tu, act_id, {}, 0)
					scene_loader.capability_bus.link_pulse_timers[String(lnk.get("id", ""))] = 1.65
					_refresh_status_text()
				)
				drawer_items_box.add_child(lbtn)
		return

	if is_terra_mode:
		for c in cat_tabs_box.get_children():
			c.queue_free()
		for c in drawer_items_box.get_children():
			c.queue_free()

		if scene_loader != null and scene_loader.is_indoor_scene:
			var mode_defs: Array[Dictionary] = [
				{"id": "finishes", "label": "整屋装修"},
				{"id": "floor", "label": "局部地板"},
				{"id": "wall", "label": "分段墙纸"},
				{"id": "window", "label": "开窗"}
			]
			for md in mode_defs:
				var mid: String = String(md["id"])
				var mbtn: Button = Button.new()
				mbtn.text = String(md["label"])
				_style_button(mbtn, indoor_brush_target == mid, true)
				var cap_m: String = mid
				mbtn.pressed.connect(func() -> void:
					indoor_brush_target = cap_m
					_sync_grid_overlay_shader()
					_rebuild_mode_drawer()
					_refresh_status_text()
				)
				cat_tabs_box.add_child(mbtn)

			var clr_z_btn: Button = Button.new()
			clr_z_btn.text = "清分区"
			clr_z_btn.tooltip_text = "一键清空所有自定义地板/护墙分区 (可 Ctrl+Z 撤销)"
			_style_button(clr_z_btn, false, true)
			clr_z_btn.pressed.connect(func() -> void:
				clear_indoor_zones(true)
			)
			cat_tabs_box.add_child(clr_z_btn)

			var back_in_btn: Button = Button.new()
			back_in_btn.text = "返回家具 [Y]"
			_style_button(back_in_btn, false, true)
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
						"采光",
						"#FFE58F",
						"左键点击后墙/左墙/右墙任意位置动态开窗并实时重算三维丁达尔光束与四格阳斑 | 右键点击已有窗户移除",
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
					var pat_lbl: String = RoomShellBuilder.floor_pattern_label_zh(int(th_d.get("floor_pattern", 0)))
					var sw_btn: Button = Button.new()
					sw_btn.custom_minimum_size = Vector2(132, 74)
					sw_btn.text = "%s\n[%s]" % [t_lbl, pat_lbl if indoor_brush_target == "floor" else String(th_d["dado"]).replace("_", "·")]
					sw_btn.tooltip_text = "左键/拖拽涂刷 [%s] · 右键还原房间底板/原墙裙 (支持 Ctrl+Z 撤销)" % t_lbl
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
			var t_tab: Button = Button.new()
			t_tab.text = "岛屿创作家 · 2.0m×2.0m 分层网格铲"
			_style_button(t_tab, true, true)
			cat_tabs_box.add_child(t_tab)

			var back_btn: Button = Button.new()
			back_btn.text = "返回缩略图抽屉 [Y]"
			_style_button(back_btn, false, true)
			back_btn.pressed.connect(func() -> void: set_terra_mode(false))
			cat_tabs_box.add_child(back_btn)

			for td in TERRA_TOOLS:
				var tid: String = String(td["id"])
				var ibtn: Button = Button.new()
				ibtn.custom_minimum_size = Vector2(126, 72)
				ibtn.text = String(td["label"])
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


func _select_category(cat_idx: int) -> void:
	if catalog.categories.is_empty():
		return
	active_cat_idx = posmod(cat_idx, catalog.categories.size())

	for c in cat_tabs_box.get_children():
		c.queue_free()
	for i in range(catalog.categories.size()):
		var cat_d: Dictionary = catalog.categories[i]
		var cid: String = String(cat_d.get("id", ""))
		var clbl: String = String(cat_d.get("label", "分类"))
		var tbtn: Button = Button.new()
		tbtn.text = clbl
		tbtn.tooltip_text = _category_tooltip_zh(cid, clbl)
		var tab_active: bool = (not is_grab_mode) and drawer_search_query.is_empty() and (i == active_cat_idx)
		if cid == "wall_mount":
			_style_button(tbtn, tab_active, true, "#3A7470")
			if not tab_active:
				tbtn.add_theme_stylebox_override("normal", _make_panel_style("#213B3E", "#63B5B0", 5, 3))
				tbtn.add_theme_color_override("font_color", Color("#9EE8DF"))
		else:
			_style_button(tbtn, tab_active, true)
		var cap_i: int = i
		tbtn.pressed.connect(func() -> void:
			if is_grab_mode:
				set_grab_mode(false)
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
	for c in drawer_items_box.get_children():
		c.queue_free()
	if catalog.categories.is_empty():
		return

	var q_lower: String = drawer_search_query.to_lower()
	var is_global_search: bool = not q_lower.is_empty()
	var target_cat_id: String = String((catalog.categories[active_cat_idx] as Dictionary).get("id", ""))

	# A. 组合预制印章分类 (或全局搜索命中预制件)
	if target_cat_id == "ugc_prefab" or is_global_search:
		if target_cat_id == "ugc_prefab" and not is_global_search:
			is_prefab_stamp_mode = true
			if is_paint_panel_open:
				toggle_paint_studio(0)
		var first_pf: String = ""
		if catalog.prefab_mgr != null:
			for pid in catalog.prefab_mgr.prefab_order:
				var pf: Dictionary = catalog.prefab_mgr.get_prefab(pid)
				var pf_lbl: String = String(pf.get("label", pid))
				if not _matches_drawer_search(pid, pf_lbl, q_lower):
					continue
				if first_pf.is_empty():
					first_pf = pid
				var cnt_items: int = (pf.get("blocks", []) as Array).size() + (pf.get("buildings", []) as Array).size()
				var tip_pf: String = "%s [%s] · 含 %d 件子资产与内部联动连线 (左键一键级联盖章)" % [pf_lbl, pid, cnt_items]
				var sel_pf: bool = (not is_grab_mode) and is_prefab_stamp_mode and (pid == active_prefab_id)
				var cap_pid: String = pid
				var pf_card: Button = _make_thumbnail_card(
					UgcThumbnailBaker.make_prefab_key(pid),
					pf_lbl,
					"印×%d" % cnt_items,
					"#FFB87A",
					tip_pf,
					sel_pf,
					func() -> void:
						if is_grab_mode:
							set_grab_mode(false)
						_select_prefab(cap_pid)
				)
				drawer_items_box.add_child(pf_card)

		if target_cat_id == "ugc_prefab" and not is_global_search:
			if not first_pf.is_empty() and (active_prefab_id.is_empty() or not catalog.prefab_mgr.has_prefab(active_prefab_id)):
				_select_prefab(first_pf)
			else:
				_refresh_ghost_mesh()
				_refresh_status_text()
			return

	# B. 单件 3D 积木与程序化 UGC 蓝图缩略图卡片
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
	var shown_cnt: int = 0
	for bid_v in sorted_ids:
		var bid: String = String(bid_v)
		var b_meta: Dictionary = catalog.get_block(bid)
		if bool(b_meta.get("hidden_in_drawer", false)):
			continue
		var b_cat: String = String(b_meta.get("category", ""))
		if not is_global_search and not _block_belongs_to_drawer_tab(bid, target_cat_id):
			continue
		var raw_lbl: String = String(b_meta.get("label", bid))
		if not _matches_drawer_search(bid, raw_lbl, q_lower):
			continue
		if first_in_cat.is_empty():
			first_in_cat = bid
		shown_cnt += 1

		var mount_tag: String = String(b_meta.get("mount", "ground"))
		var is_wall_b: bool = (mount_tag == "wall")
		var is_brush: bool = bool(b_meta.get("brushable", false))
		var is_multi_surf: bool = catalog.is_compact_multi_surface_prop(bid)
		var is_ugc_b: bool = catalog.is_ugc_procedural(bid)
		var badge_t: String = ""
		var badge_c: String = "#E6D9C7"
		if is_wall_b:
			badge_t = "墙·UGC" if is_ugc_b else "墙挂"
			badge_c = "#8CF2E8"
		elif is_ugc_b:
			badge_t = "UGC"
			badge_c = "#E5B8FF"
		elif is_brush:
			badge_t = "刷"
			badge_c = "#CBE8B8"
		elif is_multi_surf:
			badge_t = "顶" if b_cat == "door_window_roof" else "桌"
			badge_c = "#F6DC8C"

		var sz_v: Vector3 = catalog.get_block_size_vec(bid)
		var mount_tip: String = ""
		if is_wall_b:
			mount_tip = "\n[仅贴墙] 自动贴合墙面朝向，无需手动旋转"
		elif is_multi_surf:
			mount_tip = "\n[台面/屋顶] 可吸附到桌面、层板或屋顶 · R/滚轮旋转"
		else:
			mount_tip = "\n[落地摆放] R/滚轮旋转 · F 镜像"
		var tip_b: String = "%s [%s] · %.2f×%.2f×%.2fm%s" % [raw_lbl, bid, sz_v.x, sz_v.y, sz_v.z, mount_tip]
		var is_sel_b: bool = (not is_grab_mode) and (not is_prefab_stamp_mode) and (bid == active_block_id)
		var cap_bid: String = bid
		var card_b: Button = _make_thumbnail_card(
			bid,
			raw_lbl,
			badge_t,
			badge_c,
			tip_b,
			is_sel_b,
			func() -> void:
				if is_grab_mode:
					set_grab_mode(false)
				_select_block(cap_bid),
			is_wall_b
		)
		drawer_items_box.add_child(card_b)

	if is_global_search and drawer_items_box.get_child_count() == 0:
		drawer_items_box.add_child(_make_label("  未找到匹配 \"%s\" 的资产或印章" % drawer_search_query, "#D2B8A3", 12))
	elif not is_global_search and not first_in_cat.is_empty() and not _block_belongs_to_drawer_tab(active_block_id, target_cat_id):
		_select_block(first_in_cat)


func _select_prefab(pid: String) -> void:
	is_prefab_stamp_mode = true
	active_prefab_id = pid
	active_rot_y = 0.0
	active_y_nudge = 0.0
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


func _refresh_ghost_mesh() -> void:
	if ghost_root != null:
		ghost_root.queue_free()
		ghost_root = null
	if is_prefab_stamp_mode:
		if catalog.prefab_mgr != null and catalog.prefab_mgr.has_prefab(active_prefab_id):
			ghost_root = catalog.prefab_mgr.build_prefab_ghost_node(catalog, active_prefab_id)
		if ghost_root != null:
			ghost_root.position = ghost_world_pos
			ghost_root.rotation_degrees.y = ghost_effective_rot_y
			sub_viewport.add_child(ghost_root)
		_sync_ghost_visibility()
		return

	if not catalog.has_block(active_block_id):
		return
	var b_meta: Dictionary = catalog.get_block(active_block_id)
	var glass_mode: String = String(b_meta.get("glass_mode", "warm"))
	var remap_d: Dictionary = catalog.resolve_effective_remap(active_block_id, active_variant, active_custom_remap)
	if catalog.is_ugc_procedural(active_block_id):
		var pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, b_meta, active_ugc_seed, active_ugc_params, remap_d, true)
		ghost_root = pkg["node"]
	else:
		var packed: PackedScene = catalog.get_cached_glb_scene(active_block_id)
		if packed == null:
			return
		ghost_root = packed.instantiate()
		ValleySceneLoader.bind_block_materials_with_catalog(catalog, ghost_root, glass_mode, remap_d, true)
	ghost_root.position = ghost_world_pos
	ghost_root.basis = Basis(Vector3.UP, deg_to_rad(ghost_effective_rot_y)) * Basis.from_scale(Vector3(-1 if active_mirror_x else 1, 1, 1))
	sub_viewport.add_child(ghost_root)
	_sync_ghost_visibility()


func _refresh_status_text() -> void:
	_refresh_history_buttons()
	var is_in: bool = scene_loader != null and scene_loader.is_indoor_scene

	if btn_terra != null:
		btn_terra.visible = not is_topology_mode
		btn_terra.text = "[Y]装" if is_in else "[Y]岛"
		btn_terra.tooltip_text = "整屋装修、局部分区与开窗 [Y]" if is_in else "开启 2.0m×2.0m 岛屿悬崖与水脉改造 [Y]"
	if btn_biome != null:
		btn_biome.visible = (not is_in) and (not is_topology_mode)
	if btn_weather != null:
		btn_weather.visible = (not is_in) and (not is_topology_mode)
	if btn_arch_inspect != null:
		btn_arch_inspect.text = "房壳" if is_in else "选房"
		_style_button(btn_arch_inspect, inspected_kind in ["building", "room"], true)

	_sync_mode_buttons()
	_style_button(btn_paint_toggle, is_paint_panel_open, true)

	var mq_cnt: int = marquee_selected_nodes.size() + marquee_selected_bldgs.size()
	if btn_save_prefab != null:
		btn_save_prefab.visible = mq_cnt > 0
		btn_save_prefab.text = "存印章(%d)" % mq_cnt

	if btn_chem_toggle != null and scene_loader != null and scene_loader.chemistry != null:
		var c_on: bool = scene_loader.chemistry.enabled
		btn_chem_toggle.text = ("[H]彩蛋:%d" % scene_loader.chemistry.active_count) if c_on else "[H]彩蛋:关"
		_style_button(btn_chem_toggle, c_on, true)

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
			status_label.text = "抓手 #%s (连线:%d)%s | 左键点选胶囊/拖拽搬移 · 右键删" % [
				hovered_grab_uid, _count_links_for_uid(hovered_grab_uid), pierce_badge
			]
		else:
			status_label.text = "抓手直操态%s | 左键点选弹出情境胶囊或拖拽搬移 · Alt+拖拽克隆" % pierce_badge
		return

	if is_topology_mode and scene_loader != null and scene_loader.capability_bus != null:
		var bus: ValleyCapabilityBus = scene_loader.capability_bus
		if not hovered_topology_uid.is_empty():
			status_label.text = "拓扑 #%s%s | 左键连线 · 右键实测触发 (总联动:%d条)" % [
				hovered_topology_uid, pierce_badge, bus.asset_links.size()
			]
		else:
			status_label.text = "拓扑总线 (%d件资产 · %d条联动) | 左键点A再点B连线 · 右键触发" % [
				scene_loader.spawned_records.size(), bus.asset_links.size()
			]
		return

	if is_terra_mode and is_in:
		var th_lbl: String = String(RoomShellBuilder.get_theme_by_id(indoor_brush_theme).get("label", indoor_brush_theme))
		if indoor_brush_target == "finishes":
			var finish_seed = RoomShellBuilder.Finishes.read(scene_loader.room_spec).get("seed")
			var seed_note := " · 种子 %d" % int(finish_seed) if finish_seed != null else ""
			status_label.text = "整屋装修%s  |  选择即生效，保留局部分区  ·  Ctrl+Z 撤销  ·  Ctrl+Y 重做" % seed_note
		elif indoor_brush_target == "floor":
			var fz_cnt: int = RoomShellBuilder.normalize_floor_zones(scene_loader.room_spec).size()
			status_label.text = "地板分区刷 [%s] (已设%d/6区) | 左键/拖拽涂刷2m块 · 右键擦回底板" % [th_lbl, fz_cnt]
		elif indoor_brush_target == "wall":
			var z_tag: String = (" -> " + _hovered_indoor_wall_zone) if not _hovered_indoor_wall_zone.is_empty() else ""
			status_label.text = "分段护墙壁纸刷 [%s]%s | 左键刷后墙三开间或左右侧墙 · 右键还原" % [th_lbl, z_tag]
		else:
			var w_lbl: String = String(catalog.get_block(indoor_window_style_id).get("label", indoor_window_style_id))
			status_label.text = "动态开窗 [%s] | 左键点后/左/右墙任意位开窗引光 · 右键点窗移除" % w_lbl
		return

	if is_terra_mode and not is_in:
		var cell_info: String = "瞄准地块左键抬升/铺设 · 右键挖低/还原"
		if terrain_grid != null and terrain_grid.is_active and terrain_grid.is_in_bounds(hovered_cell.x, hovered_cell.y):
			var lv: int = terrain_grid.get_level(hovered_cell.x, hovered_cell.y)
			var w_tag: String = "·水脉" if terrain_grid.is_water(hovered_cell.x, hovered_cell.y) else ""
			cell_info = "地块(%d,%d) L%d(%.2fm)%s" % [hovered_cell.x, hovered_cell.y, lv, terrain_grid.tier_y(lv), w_tag]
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
	if toast_label != null:
		toast_label.text = msg
	toast_timer = 3.4


func _process(delta: float) -> void:
	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0 and toast_label != null:
			toast_label.text = ""
	if is_open and context_pill != null and context_pill.visible:
		_update_context_pill_screen_position()


func _screen_to_ray(screen_pos: Vector2) -> Array[Vector3]:
	var win_sz: Vector2 = get_viewport_rect().size
	var vp_pt: Vector2 = Vector2(
		(screen_pos.x / maxf(win_sz.x, 1.0)) * float(VP_W),
		(screen_pos.y / maxf(win_sz.y, 1.0)) * float(VP_H)
	)
	var ro: Vector3 = pixel_cam.project_ray_origin(vp_pt)
	var rd: Vector3 = pixel_cam.project_ray_normal(vp_pt)
	return [ro, rd]


func _world_to_screen(world_p: Vector3) -> Vector2:
	var vp_pt: Vector2 = pixel_cam.unproject_position(world_p)
	var win_sz: Vector2 = get_viewport_rect().size
	return Vector2(
		(vp_pt.x / float(VP_W)) * win_sz.x,
		(vp_pt.y / float(VP_H)) * win_sz.y
	)


func _is_over_ui(screen_pos: Vector2) -> bool:
	var win_sz: Vector2 = get_viewport_rect().size
	var bot_h: float = 180.0 if is_paint_panel_open else 136.0
	if screen_pos.y < 46.0 or screen_pos.y > (win_sz.y - bot_h):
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
		var cnt: int = marquee_selected_nodes.size() + marquee_selected_bldgs.size()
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
		_show_toast("已将框选的 %d 件资产及联动边打包为带 32x32 像素图标的组合印章 [%s]!" % [cnt, new_pid])


func _spawn_linked_interior_for_target_door_action() -> void:
	if world_topology == null or scene_loader == null or scene_loader.is_indoor_scene:
		_show_toast("请在室外场景使用门洞派生新室内功能")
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
		_show_toast("当前室外场景尚无大门积木，请先从【门顶】抽屉吸附安装一扇大门")
		return

	var res: Dictionary = world_topology.spawn_linked_interior_for_door(scene_loader, door_node)
	_show_toast(String(res.get("msg", "")))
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
	terrain_grid.emit_signal("terrain_modified")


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
			_show_toast("地块 (%d,%d) 高度 -> L%d (%.2fm)" % [cx, cz, terrain_grid.get_level(cx, cz), new_y])
	elif active_terra_tool == "chamfer":
		if terrain_grid.edit_toggle_chamfer(cx, cz):
			_show_toast("已切换地块 (%d,%d) 45°削角状态" % [cx, cz])
		else:
			_show_toast("仅 L2/L3 高台悬崖格可削 45° 圆角")
	elif active_terra_tool == "water":
		var make_w: bool = (mouse_btn == MOUSE_BUTTON_LEFT)
		if terrain_grid.edit_set_water(cx, cz, make_w):
			_show_toast("已挖通水脉/瀑布 (%d,%d)" % [cx, cz] if make_w else "已填平水脉 (%d,%d)" % [cx, cz])
	elif active_terra_tool == "path_stone":
		terrain_grid.edit_paint_surface(cx, cz, 1 if mouse_btn == MOUSE_BUTTON_LEFT else 0)
	elif active_terra_tool == "path_dirt":
		terrain_grid.edit_paint_surface(cx, cz, 2 if mouse_btn == MOUSE_BUTTON_LEFT else 0)
	elif active_terra_tool == "path_brick":
		terrain_grid.edit_paint_surface(cx, cz, 3 if mouse_btn == MOUSE_BUTTON_LEFT else 0)
	elif active_terra_tool == "ramp":
		var msg: String = terrain_grid.edit_toggle_ramp(cx, cz)
		if not msg.is_empty():
			_show_toast(msg)
	_refresh_status_text()


func check_placement_overlap_world(
	block_id: String,
	world_pos: Vector3,
	rot_y_deg: float,
	exclude_rids: Array[RID] = []
) -> bool:
	if sub_viewport == null or not catalog.has_block(block_id):
		return false
	var b_meta: Dictionary = catalog.get_block(block_id)
	if bool(b_meta.get("is_flat_floor", false)) or block_id in ["env_wildflower_patch", "env_tall_grass_tuft"]:
		return false
	var boxes: Array
	var mirror := active_mirror_x
	if is_instance_valid(grabbed_node) and grabbed_node.has_meta("record_ref"):
		var rec: Dictionary = grabbed_node.get_meta("record_ref")
		boxes = rec["_placement_boxes"]
		mirror = grab_mirror_x
	else:
		if catalog.is_ugc_procedural(block_id):
			var pkg := UgcProceduralAssetBuilder.build_ugc_package(catalog, b_meta, active_ugc_seed, active_ugc_params)
			b_meta = b_meta.duplicate(false)
			b_meta["aabb"] = pkg.aabb
			b_meta["collider_boxes"] = pkg.get("collider_boxes", [])
		boxes = ValleySceneLoader.collider_layout(block_id, b_meta).boxes
	var space := sub_viewport.find_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = ValleyPhysicsContract.LAYER_WORLD_SOLID
	query.exclude = exclude_rids
	var basis := Basis(Vector3.UP, deg_to_rad(rot_y_deg)) * Basis.from_scale(Vector3(-1 if mirror else 1, 1, 1))
	var xf := Transform3D(basis, world_pos)
	var box := BoxShape3D.new()
	query.shape = box
	for part in boxes:
		# Allow contact within 2 cm. Keep posts and thin partitions testable.
		var size: Vector3 = part.size
		box.size = (size - Vector3.ONE * 0.04).max(size * 0.7)
		var shape_xf: Transform3D = xf * part.transform
		# A reflected box has the same volume after reversing one local axis.
		if shape_xf.basis.determinant() < 0:
			shape_xf.basis.x = -shape_xf.basis.x
		query.transform = shape_xf
		if not space.intersect_shape(query, 1).is_empty():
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

	# 1. 仅贴墙磁吸 (窗户、壁灯、挂画、招牌、搁架、遮阳篷、阳台、墙蔓 — 严格依墙面法线定朝向，禁止落地与手动旋转)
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

	# 2. 多平面智能台面与多层搁板磁吸 (r28 P3: 支持双层茶几/阶梯花架/博古壁龛多层 surface_planes 分层精准落位!)
	if not resolved and multi_surf:
		var s_step: float = 0.0625 if fine_snap else 0.125
		var grabbed_uid: String = ""
		if grabbed_node != null and grabbed_node.has_meta("record_ref"):
			grabbed_uid = String(((grabbed_node.get_meta("record_ref") as Dictionary).get("data", {}) as Dictionary).get("inst_uid", ""))
		var plane_hit: Dictionary = scene_loader.raycast_multi_surface_planes(ro, rd, grabbed_uid)
		if bool(plane_hit.get("found", false)):
			var h_node: Node3D = plane_hit["host_node"]
			support_rids.append_array(ValleySceneLoader.collect_node_collider_rids(h_node))
			var php: Vector3 = plane_hit["position"]
			out_rot_y = base_rot_y
			out_pos = Vector3(snappedf(php.x, s_step), php.y + y_nudge, snappedf(php.z, s_step))
			if is_zero_approx(y_nudge):
				var mirrored := grab_mirror_x if grabbed_node != null else active_mirror_x
				surface_binding = scene_loader.make_surface_binding(plane_hit, out_pos, out_rot_y, mirrored, grabbed_uid)
				if surface_binding.is_empty() or scene_loader.surface_slot_taken(surface_binding, grabbed_uid):
					return {"pos": out_pos, "rot_y": out_rot_y, "attached_bldg": "", "attached_face": "",
						"snap_label": "层板位置无效或已占用", "ghost_state": "overlap", "can_commit": false, "has_overlap": true}
			out_lbl = "分层台面(%s · y=%.2fm)" % [String(plane_hit.get("plane_id", "tier")), php.y]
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
					out_lbl = "台面磁吸(y=%.2fm)" % hps.y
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
			out_lbl = "崖顶/地面(y=%.2fm)" % gy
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

	var g_state: String = "valid"
	var allow_commit: bool = true
	var invalid_reason: String = ""
	if mount_mode == "wall" and not wall_mounted:
		g_state = "overlap"
		out_lbl = "请瞄准墙面(仅限贴墙)"
		allow_commit = false
		invalid_reason = "wall_required"
	elif mount_mode == "ground" and not scene_loader.contains_floor_point(out_pos):
		g_state = "overlap"
		out_lbl = "超出室内地板"
		allow_commit = false
		invalid_reason = "outside_room"
	elif kitbash_alt and has_overlap:
		g_state = "kitbash"
		out_lbl = "Alt自由穿插叠搭"
		allow_commit = true
	elif has_overlap:
		g_state = "overlap"
		out_lbl = "体积干涉(按Alt穿插)"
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
		"wall_mounted": wall_mounted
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

	scene_loader.checkout_node_from_batch(target)
	grabbed_node = target
	grabbed_uid = String(d.get("inst_uid", ""))
	grabbed_block_id = String(d.get("id", ""))
	grab_start_snap = ValleySceneLoader.capture_node_transform_snapshot(target)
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
			_show_toast("墙挂家具仅可贴墙放置，已退回原墙位")
		elif reason_s == "outside_room":
			_show_toast("超出室内地板范围，已退回原位")
		else:
			_show_toast("目标位置存在实体碰撞干涉，已退回原位 (按住 Alt 拖拽即可自由穿插叠搭!)")
		return

	var after_snap: Dictionary = ValleySceneLoader.capture_node_transform_snapshot(grabbed_node)
	var moved_dist: float = (grab_start_snap.get("pos", Vector3.ZERO) as Vector3).distance_to(after_snap["pos"] as Vector3)
	var rot_diff: float = absf(float(grab_start_snap.get("rot_y", 0.0)) - float(after_snap["rot_y"]))
	var mir_diff: bool = bool(grab_start_snap.get("mirror_x", false)) != bool(after_snap["mirror_x"])
	var actually_changed: bool = grab_is_clone or (moved_dist > 0.005) or (rot_diff > 0.1) or mir_diff or grab_start_snap.get("surface_binding") != after_snap.get("surface_binding")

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
	if grab_is_clone:
		var c_rec: Dictionary = grabbed_node.get_meta("record_ref")
		_push_history({
			"op": "place",
			"inst_uid": grabbed_uid,
			"bundle": {"entry": (c_rec["data"] as Dictionary).duplicate(true), "detached_links": []}
		})
		_show_toast("已克隆落位新资产 #%s" % grabbed_uid)
	elif actually_changed:
		_push_history({
			"op": "transform",
			"inst_uid": grabbed_uid,
			"before": grab_start_snap,
			"after": after_snap
		})
		var lnk_c: int = _count_links_for_uid(grabbed_uid)
		var lnk_s: String = (" · %d条联动连线完好无损!" % lnk_c) if lnk_c > 0 else ""
		_show_toast("已无损搬移 #%s%s" % [grabbed_uid, lnk_s])

	grabbed_node = null
	grabbed_uid = ""
	grab_exclude_rids.clear()
	_sync_ghost_visibility()
	if not finished_uid.is_empty():
		select_inspected_target("asset", finished_uid)
	_sync_xray_shader_state()
	_refresh_status_text()


func raycast_placed_block_xray_aware(screen_pos: Vector2, allow_pierce: bool = true) -> Dictionary:
	## r20 X-Ray 穿透射线拾取: 若前景命中的是高柜/屏风/树木或双层参数化房屋 (Layer 32)，自动沿相机射线向后穿透检测被遮挡资产!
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
				_update_ghost_from_mouse(mm.position, Input.is_key_pressed(KEY_SHIFT), Input.is_key_pressed(KEY_ALT))
				if is_brush_dragging and (not is_prefab_stamp_mode) and bool(catalog.get_block(active_block_id).get("brushable", false)):
					if ghost_world_pos.distance_to(last_brush_pos) >= 0.92:
						_place_brush_scatter_instance()
		return false

	if event is InputEventMouseButton and not event.pressed:
		var mb_up: InputEventMouseButton = event as InputEventMouseButton
		if mb_up.button_index == MOUSE_BUTTON_LEFT and grabbed_node != null:
			_commit_or_revert_active_grab()
			return true
		if mb_up.button_index == MOUSE_BUTTON_LEFT and is_marquee_dragging:
			is_marquee_dragging = false
			var cnt_sel: int = marquee_selected_nodes.size() + marquee_selected_bldgs.size()
			if cnt_sel > 0:
				_show_toast("已框选 %d 件资产 -> 点顶栏[存印章]或按 Ctrl+G 即可生成带 32x32 缩略图的组合印章!" % cnt_sel)
			else:
				marquee_box_panel.visible = false
			_refresh_status_text()
			return true
		if mb_up.button_index == MOUSE_BUTTON_LEFT or mb_up.button_index == MOUSE_BUTTON_RIGHT:
			if is_terra_dragging and scene_loader != null and scene_loader.is_indoor_scene and not _indoor_room_stroke_before.is_empty():
				var after_rm: Dictionary = scene_loader.room_spec.duplicate(true)
				if JSON.stringify(_indoor_room_stroke_before) != JSON.stringify(after_rm):
					_push_history({"op": "arch_spec", "is_indoor": true, "before_room": _indoor_room_stroke_before, "after_room": after_rm})
				_indoor_room_stroke_before = {}
			elif is_terra_dragging and not _terra_stroke_before.is_empty():
				var after_t: Dictionary = _capture_terrain_and_elevation_snapshot()
				if JSON.stringify(_terra_stroke_before.get("grid", {})) != JSON.stringify(after_t.get("grid", {})):
					_push_history({"op": "terrain_grid", "before": _terra_stroke_before, "after": after_t})
				_terra_stroke_before = {}
			is_brush_dragging = false
			is_terra_dragging = false
			_last_indoor_drag_cell = Vector2i(-9999, -9999)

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
				_show_toast("已取消本次拖拽搬移")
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
					_show_toast("已选联动信号源 #%s -> 请左键点击另一件目标资产建立/切换联动规则" % hit_uid)
				elif topology_overlay.pending_source_uid == hit_uid:
					topology_overlay.pending_source_uid = ""
					_show_toast("已取消当前连线选择")
				else:
					var res_l: Dictionary = scene_loader.capability_bus.add_or_toggle_smart_link(scene_loader, topology_overlay.pending_source_uid, hit_uid)
					topology_overlay.pending_source_uid = ""
					_rebuild_mode_drawer()
					_show_toast(String(res_l.get("msg", "")))
				_refresh_status_text()
				return true
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				if not topology_overlay.pending_source_uid.is_empty():
					topology_overlay.pending_source_uid = ""
					_show_toast("已取消当前连线预览")
				elif not hit_uid.is_empty():
					var act_lbl: String = scene_loader.capability_bus.interact_with_asset_uid(scene_loader, hit_uid)
					_show_toast("实测触发 #%s -> [%s]" % [hit_uid, act_lbl])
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
						_show_toast("墙挂家具自动贴合墙面朝向，无需手动旋转")
						return true
					var r_uid: String = String(h_data.get("inst_uid", ""))
					var h_step: float = 90.0 if mb.ctrl_pressed else 45.0
					var dir_s: float = 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
					execute_nondestructive_transform(
						r_uid,
						h_target.position,
						step_acnh_8dir_yaw(h_target.rotation_degrees.y, dir_s, h_step),
						h_target.scale.x < 0.0,
						true
					)
					if inspected_kind == "asset" and inspected_id == r_uid:
						_rebuild_context_pill()
					return true

		var rot_step: float = _get_active_rotation_step_deg(mb.ctrl_pressed)
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if is_prefab_stamp_mode or not _is_wall_only_block(active_block_id):
				active_rot_y = step_acnh_8dir_yaw(active_rot_y, 1.0, rot_step)
				_update_ghost_from_mouse(mb.position, mb.shift_pressed, mb.alt_pressed)
			return true
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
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
						_show_toast("已选中参数化建筑并弹出情境工具条: " + bid)
						return true
			elif mb.shift_pressed and is_paint_panel_open and not active_custom_remap.is_empty():
				var paint_target: Node3D = _raycast_placed_block(mb.position)
				if paint_target != null:
					_paint_node_with_history(paint_target, active_custom_remap)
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
					if _is_wall_only_block(grabbed_block_id):
						_show_toast("墙挂家具自动贴合墙面朝向，无需手动旋转")
					else:
						grab_rot_y = step_acnh_8dir_yaw(grab_rot_y, 1.0, r_stp)
						_update_active_grab_from_mouse(get_viewport().get_mouse_position(), kev.shift_pressed, kev.alt_pressed)
				elif is_grab_mode and inspected_kind == "asset" and not inspected_id.is_empty():
					var r_ins: Dictionary = scene_loader.find_record_by_uid(inspected_id)
					if not r_ins.is_empty() and is_instance_valid(r_ins["node"]):
						var ins_bid: String = String((r_ins["data"] as Dictionary).get("id", ""))
						if _is_wall_only_block(ins_bid):
							_show_toast("墙挂家具自动贴合墙面朝向，无需手动旋转")
						else:
							var n_ins: Node3D = r_ins["node"]
							execute_nondestructive_transform(inspected_id, n_ins.position, step_acnh_8dir_yaw(n_ins.rotation_degrees.y, 1.0, r_stp), n_ins.scale.x < 0.0, true)
							_rebuild_context_pill()
				elif not is_prefab_stamp_mode and _is_wall_only_block(active_block_id):
					_show_toast("墙挂家具自动贴合墙面朝向，无需手动旋转")
				else:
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
				_delete_at_mouse(get_viewport().get_mouse_position())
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
	_show_toast("全属性吸管已拾取: %s (含自由涂装与程序化参数)" % active_block_id)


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
	_show_toast("已刷涂 35 色带自由配色 -> #%s (可 Ctrl+Z 撤销)" % uid)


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
	_show_toast("已切换场景物件配色 -> %s" % nv)


func _stamp_current_prefab() -> void:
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
		var cnt: int = uids.size() + b_specs.size()
		_show_toast("已一键盖章落位复合预制件 (%d 件子资产 + 联动边) · Ctrl+Z/Y 可整组撤销重做" % cnt)
		_refresh_status_text()


func _place_current_ghost(kitbash_alt: bool = false) -> void:
	_update_ghost_from_mouse(get_viewport().get_mouse_position(), Input.is_key_pressed(KEY_SHIFT), kitbash_alt)
	if ghost_invalid_reason == "wall_required":
		_show_toast("该家具为墙挂专用，请将光标瞄准建筑外墙或室内墙面放置")
		return
	if ghost_invalid_reason == "outside_room":
		_show_toast("超出室内地板范围，无法放置")
		return
	if not ghost_can_commit and not kitbash_alt:
		_show_toast("该位置与既有家具碰撞重叠 — 按住 [Alt] 左键即可解锁 SUMMERHOUSE 自由穿插叠搭!")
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
	var rec: Dictionary = scene_loader.find_record_by_uid(inst_uid)
	if rec.is_empty():
		return {"ok": false, "msg": "Asset not found: " + inst_uid}
	var target: Node3D = rec.get("node", null)
	if not is_instance_valid(target):
		return {"ok": false}
	if inspected_kind == "asset" and inspected_id == inst_uid:
		clear_inspected_target()
	var bundle: Dictionary = scene_loader.remove_block_node_bundle(target)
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
			var l_cnt: int = (bundle.get("detached_links", []) as Array).size()
			var l_tip: String = (" · 含%d条联动边，按Ctrl+Z可完整恢复!" % l_cnt) if l_cnt > 0 else ""
			_show_toast("已移除: #%s (%s)%s" % [uid, String((bundle["entry"] as Dictionary).get("id", "")), l_tip])
			_refresh_status_text()


func perform_undo() -> Dictionary:
	return history_ctrl.perform_undo(self, scene_loader)


func perform_redo() -> Dictionary:
	return history_ctrl.perform_redo(self, scene_loader)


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
	if not b.is_empty():
		_show_toast("已切换选中建筑 -> " + String(b.get("id", "")))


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
	_show_toast("已新建参数化建筑 -> " + String(created.get("id", "")))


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
	_show_toast("已切换建筑副翼拓扑 -> " + OutdoorBuildingBuilder.wing_label_zh(nxt_w))


func _toggle_building_stair() -> void:
	if scene_loader.is_indoor_scene:
		return
	var b: Dictionary = scene_loader.get_selected_outdoor_building()
	if b.is_empty():
		return
	var nxt_s: bool = not bool(b.get("has_exterior_stair", false))
	patch_outdoor_building_spec_with_history(String(b.get("id", "")), {"has_exterior_stair": nxt_s}, true)
	_show_toast("已%s外挂石木楼梯" % ("开启" if nxt_s else "关闭"))


func _toggle_building_porch() -> void:
	if scene_loader.is_indoor_scene:
		return
	var b: Dictionary = scene_loader.get_selected_outdoor_building()
	if b.is_empty():
		return
	var nxt_p: bool = not bool(b.get("recessed_porch", false))
	patch_outdoor_building_spec_with_history(String(b.get("id", "")), {"recessed_porch": nxt_p}, true)
	_show_toast("已%s首层嵌入式遮雨凹门廊" % ("开启" if nxt_p else "关闭"))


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
	_show_toast("已切换层数 -> %d层" % int(b["floors"]))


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
	_show_toast("已切换屋顶造型 -> " + OutdoorBuildingBuilder.roof_label_zh(next_r))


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
		_show_toast("已切换室内主题 " + next_th)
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
		_show_toast("已切换外立面主题 -> " + next_bth)


func _resize_active_arch(dw: float, dd: float) -> void:
	if scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
		var before_r: Dictionary = scene_loader.room_spec.duplicate(true)
		var rs: Dictionary = scene_loader.room_spec.duplicate(true)
		rs["width_m"] = clampf(float(rs.get("width_m", 16.0)) + dw, 6.0, 28.0)
		rs["depth_m"] = clampf(float(rs.get("depth_m", 10.5)) + dd, 5.0, 20.0)
		var wing := RoomShellBuilder.front_wing(before_r)
		if wing.has_area() and dw != 0.0:
			var ratio := float(rs.width_m) / float(before_r.width_m)
			var span := maxf(4.0, wing.size.x * ratio)
			var hx := float(rs.width_m) * 0.5
			var left := clampf(wing.get_center().x * ratio - span * 0.5, -hx, hx - span)
			rs.front_wing.min_x = left
			rs.front_wing.max_x = left + span
			rs.door_x = clampf(float(rs.get("door_x", 0.0)) * ratio, left + 1.65, left + span - 1.65)
		scene_loader.update_room_spec(rs)
		_push_history({
			"op": "arch_spec",
			"is_indoor": true,
			"before_room": before_r,
			"after_room": scene_loader.room_spec.duplicate(true)
		})
		_refresh_status_text()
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
	if scene_loader.current_scene_path.begins_with("guest://"):
		_show_toast("串门期间请使用明信片导出，返回本地世界后再保存")
		return
	var result: Dictionary = save_world.call()
	if result.ok:
		_show_toast("世界进度已保存 → " + result.path)
	else:
		_show_toast("世界保存失败，当前修改仍保留在内存中（%s）" % result.reason)


func _place_brush_scatter_instance() -> void:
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
	var msg: String = ("已开启 SUMMERHOUSE 语境彩蛋涌现 -> " + scene_loader.chemistry.active_summary) if scene_loader.chemistry.enabled else "已隐藏语境微生态彩蛋"
	_show_toast(msg)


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

	# 利用声明式 Schema 钳位合法边界，避免越界尺寸
	if not target_params.is_empty():
		var resolved_all: Dictionary = UgcProceduralAssetBuilder.DeclarativeV2.resolve_effective_params(b_meta, target_params)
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
	# 优先对当前检视或鼠标悬停的已放置程序化资产执行二级参数切换 (自动入栈 Undo!)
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
				_show_toast("已切换 #%s %s" % [target_uid, UgcProceduralAssetBuilder.format_param_badge(sp, nxt_vt)])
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
			_show_toast("已切换手里造物二级参数 -> " + UgcProceduralAssetBuilder.format_param_badge(sp_g, nxt_vg))
			return

	active_ugc_seed = (active_ugc_seed + 71) % 9973 + 101
	_refresh_ghost_mesh()
	_refresh_status_text()
	_show_toast("已切换衍生造型种子 -> #%d" % active_ugc_seed)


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
				_show_toast("已原地重混场景 UGC 资产 [#%s] 种子 -> #%d (可 Ctrl+Z)" % [uid_s, next_s])
				return
	if catalog.is_ugc_procedural(active_block_id):
		active_ugc_seed = (active_ugc_seed + 59) % 9973 + 101
		_refresh_ghost_mesh()
		_refresh_status_text()
		_show_toast("已切换手里 UGC 资产衍生种子 -> #%d" % active_ugc_seed)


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
					_show_toast("已无损重细分场景 UGC 资产宽度 -> %.2fm (可 Ctrl+Z)" % nw0)
					return
	if not catalog.is_ugc_procedural(active_block_id):
		return
	var b_meta: Dictionary = catalog.get_block(active_block_id)
	var bp_p: Dictionary = b_meta.get("params", {})
	if not bp_p.has("width_m"):
		_show_toast("该蓝图为原语拼装资产，可在 JSON 中扩展 primitives")
		return
	var cur_w: float = float(active_ugc_params.get("width_m", bp_p.get("width_m", 2.4)))
	var step_w: float = float(bp_p.get("step_width_m", 0.45))
	var min_w: float = float(bp_p.get("min_width_m", 1.2))
	var max_w: float = float(bp_p.get("max_width_m", 4.8))
	var next_w: float = snappedf(clampf(cur_w + float(dir_sign) * step_w, min_w, max_w), 0.05)
	active_ugc_params["width_m"] = next_w
	_refresh_ghost_mesh()
	_refresh_status_text()
	_show_toast("SUMMERHOUSE 无损几何细分拉伸 -> 宽 %.2fm" % next_w)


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
		_show_toast("已导出自定义 UGC 蓝图并实时烘焙 32x32 缩略图 -> %s" % new_id)


func _export_ugc_json_to_bridge() -> void:
	if is_topology_mode and scene_loader != null and scene_loader.capability_bus != null:
		var snap: Dictionary = scene_loader.capability_bus.export_agent_world_snapshot(scene_loader, true)
		DisplayServer.clipboard_set(JSON.stringify(snap, "  ", false))
		_show_toast("已导出 Agent 全量世界功能快照 (%d 资产 / %d 联动边) -> user://agent_world_snapshot.json" % [
			int(snap.get("asset_count", 0)),
			int(snap.get("link_count", 0))
		])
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
	_show_toast("已导出 JSON 造物码至剪贴板与 user://ugc_agent_bridge.json")


func _import_ugc_json_from_bridge() -> void:
	var raw_txt: String = DisplayServer.clipboard_get().strip_edges()
	if not raw_txt.begins_with("{") and FileAccess.file_exists("user://ugc_agent_bridge.json"):
		raw_txt = FileAccess.get_file_as_string("user://ugc_agent_bridge.json")
	if raw_txt.is_empty():
		_show_toast("剪贴板或 user://ugc_agent_bridge.json 为空")
		return

	var parsed_p: Variant = JSON.parse_string(raw_txt)
	if parsed_p is Dictionary:
		var pd: Dictionary = parsed_p
		if String(pd.get("schema", "")) == ValleyHomePackage.SCHEMA_ID and get_parent() != null and get_parent().has_method("visit_home_bundle_dict"):
			var v_res: Dictionary = get_parent().call("visit_home_bundle_dict", pd, false)
			_show_toast("已串门加载自包含家园包 (%d 件资产 · 0丢失)" % int(v_res.get("spawned_blocks", 0)))
			return
		if scene_loader != null and scene_loader.capability_bus != null and (
			pd.has("define_catalog_capabilities")
			or pd.has("define_instance_capabilities")
			or pd.has("add_links")
			or pd.has("invoke_actions")
		):
			var p_res: Dictionary = scene_loader.capability_bus.apply_agent_functional_patch(scene_loader, pd)
			if is_topology_mode:
				_rebuild_mode_drawer()
			_rebuild_context_pill()
			_refresh_status_text()
			_show_toast(String(p_res.get("msg", "Agent 功能补丁已应用")))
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
	_show_toast(String(res.get("msg", "")))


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
	var png_ok := get_viewport().get_texture().get_image().save_png(png_p) == OK
	var json_ok := not scene_loader.save_current_scene_json(json_p).is_empty()
	visible = prev_vis
	_sync_ghost_visibility()
	_sync_xray_shader_state()
	if png_ok and json_ok:
		_show_toast("已拍下纯净像素明信片与场景种子卡 -> " + png_p)
	else:
		_show_toast("明信片图片%s，场景文件%s" % ["已保存" if png_ok else "保存失败", "已保存" if json_ok else "保存失败"])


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
			_show_toast("请将光标移至室内后墙或左右剖切侧墙上点击涂刷")
			return
		var z_key: String = String(wh["zone_key"])
		var use_th2: String = indoor_brush_theme if button_idx == MOUSE_BUTTON_LEFT else ""
		paint_indoor_wall_zone(z_key, use_th2, true)
		var th_lbl: String = String(RoomShellBuilder.get_theme_by_id(indoor_brush_theme).get("label", indoor_brush_theme))
		_show_toast(("已涂刷墙段 [%s] -> %s" % [z_key, th_lbl]) if button_idx == MOUSE_BUTTON_LEFT else ("已还原墙段 [%s] 为基准护墙" % z_key))
	else:
		if button_idx == MOUSE_BUTTON_RIGHT:
			var hit_w: Node3D = _raycast_placed_block(screen_pos, false)
			if hit_w != null and hit_w.has_meta("record_ref"):
				var r_w: Dictionary = hit_w.get_meta("record_ref")
				var bid_w: String = String((r_w["data"] as Dictionary).get("id", ""))
				var uid_w: String = String((r_w["data"] as Dictionary).get("inst_uid", ""))
				if RoomShellBuilder.is_indoor_window_block(bid_w):
					delete_asset_by_uid_with_history(uid_w)
					_show_toast("已关闭并移除室内窗 #%s (三维窗影与天光已实时更新)" % uid_w)
					return
			return
		var wh2: Dictionary = _raycast_indoor_shell_wall(screen_pos)
		if not bool(wh2.get("ok", false)):
			_show_toast("请左键点击后墙、左墙或右墙任意位置动态开窗引光")
			return
		var hp2: Vector3 = wh2["pos"]
		var face2: String = String(wh2["wall_face"])
		var off_val: float = hp2.z if (face2 in ["left", "right"]) else hp2.x
		var m_res: Dictionary = mount_dynamic_indoor_window(face2, off_val, hp2.y, indoor_window_style_id, 2.20, "default", true)
		if bool(m_res.get("ok", false)):
			_show_toast("已在 [%s] 动态开窗 #%s · 丁达尔光束与四格窗影已实时投射!" % [face2, String(m_res.get("inst_uid", ""))])


func update_default_view_occluded_resident_xray() -> void:
	## Default View (零 HUD 纯日常态) 下: 仅当室内高隔断墙/屏风从正面遮挡了正在走动或喝茶的 OC 角色时，自动开启轻量 2x2 Bayer 像素跟随窥窗!
	if is_open or catalog == null or pixel_cam == null or scene_loader == null or sub_viewport == null:
		return
	if xray_mode == "off" or not scene_loader.is_indoor_scene or scene_loader.resident_actors.is_empty():
		if catalog._xray_active or catalog._xray_front_cutaway:
			catalog.update_xray_cutaway(false, Vector3.ZERO, Vector3(0.0, -0.47, -0.88), xray_radius_m, 0.0, false, 999.0)
		return

	var w3d: World3D = sub_viewport.find_world_3d()
	if w3d == null:
		return
	var space: PhysicsDirectSpaceState3D = w3d.direct_space_state
	var cam_fwd: Vector3 = -pixel_cam.global_transform.basis.z.normalized()
	var found_occ: bool = false
	var focus_pt: Vector3 = Vector3.ZERO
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
					found_occ = true
					floor_y = maxf(0.0, act.global_position.y)
					focus_pt = chest_p
					break

	if found_occ:
		catalog.update_xray_cutaway(true, focus_pt, cam_fwd, 1.82, floor_y, false, 999.0)
	elif catalog._xray_active or catalog._xray_front_cutaway:
		catalog.update_xray_cutaway(false, Vector3.ZERO, cam_fwd, xray_radius_m, 0.0, false, 999.0)

