extends Control
class_name ValleyPocketHud
## Pocket Mai v3 · 日常 / 同尺度高分世界气泡 / 测绘级建筑平面图 / 对称三卡串门车票 / 三档变焦拍立得相机
## 第三版全量打磨特性:
##   1. 高分 HUD 同尺度世界聊天气泡 (14px 像素字 + 双层阶梯气泡框 + 防面部遮挡偏移 + 140ms 柔和弹入)。
##   2. 顶栏直觉联动: 左上房间牌可点击直开当前户型图并自动定位；右上动态陈列同屋全部在场居民头像键帽一键切换。
##   3. 建筑测绘级户型图: 自动定位当前建筑与子房间、16px 测绘暗格底纹、琥珀当前房高亮、采光窗洞、真实家具俯视地标与在场居民定位钉。
##   4. 对称三卡串门车票: 离屏快照智能裁去室内四周深色虚空黑边，移除顶栏谜语按钮，右侧常驻虚线邮票「本屋车票收发」交互票槽。
##   5. 三档变焦拍立得相机: 支持滚轮与键帽 1.0x / 1.4x / 1.9x 正交变焦，冲印相纸弹出时自动收起左下取景角标防重叠。

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const Views = preload("res://scripts/valley_pocket_hud_views.gd")
const Studio = preload("res://scripts/valley_character_studio.gd")
const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const BackpackGridView = preload("res://scripts/valley_backpack_grid_view.gd")
const ShopModal = preload("res://scripts/valley_shop_modal.gd")
const CookingModal = preload("res://scripts/valley_cooking_modal.gd")
const EncyclopediaModal = preload("res://scripts/valley_encyclopedia_modal.gd")
const SettingsModal = preload("res://scripts/valley_settings_modal.gd")
const MailboxModal = preload("res://scripts/valley_mailbox_modal.gd")
const IslandLedgerModal = preload("res://scripts/valley_island_ledger_modal.gd")
const OnboardingFlow = preload("res://scripts/valley_onboarding_flow.gd")
const PetPresenter = preload("res://scripts/valley_pet_presenter.gd")
const EDGE_MARGIN: float = 16.0
const COMPACT_MAX_W: float = 760.0
const COMPACT_MAX_H: float = 480.0
const COMPANION_IDLE_DIM_SEC: float = 5.0
const COMPANION_LEAVE_DIM_SEC: float = 1.2

const BUILTIN_CHAR_NAMES_ZH: Dictionary = {
	"marina": "玛丽娜",
	"asya": "阿霞",
	"clover": "四叶",
	"whale": "鲸鲸"
}

const HOME_ORDER: Array[String] = [
	"bldg_main_gable",
	"bldg_east_wing",
	"greenhouse_base_3m",
	"bldg_lavender_patisserie",
	"bldg_bakery_2f",
	"bldg_herbalist_mansard",
	"bldg_stone_annex",
	"bldg_hillside_teahouse",
	"bldg_cliff_cottage",
	"bldg_harbor_guildhall"
]

const CAM_ZOOM_FACTORS: Array[float] = [1.0, 0.72, 0.52]
const CAM_ZOOM_LABELS: Array[String] = ["远", "中", "近"]

var game: Control = null
var scene_loader: ValleySceneLoader = null
var world_topology: ValleyWorldTopology = null
var workbench: SummerhouseWorkbench = null

# --- 小窗陪伴模式与静默柔化状态 ---
var is_compact_companion: bool = false
var is_companion_quiet: bool = false
var _companion_idle_s: float = 0.0
var _companion_outside_s: float = 0.0
var _mouse_outside_window: bool = false
var _last_mouse_pos: Vector2 = Vector2(-999.0, -999.0)
var _companion_tw: Tween = null
var pet_presenter = PetPresenter.new()

# --- 同尺度高分世界气泡层 ---
var world_bubble_overlay: Views.WorldBubbleOverlayControl

# --- 顶层常驻 HUD ---
var top_left_shell: UI.PocketShellPanel
var _clock_icon_rect: TextureRect
var _clock_lbl: Label
var _date_lbl: Label
var _wallet_box: HBoxContainer
var _wallet_lbl: Label
var btn_milestones: UI.PocketKeyButton
var _milestones_dot: ColorRect
var milestones_popover: UI.PocketShellPanel
var _milestones_vbox: VBoxContainer
var _milestones_ledger_btn: UI.PocketKeyButton
var _guest_title_lbl: Label
var guest_camera_btn: UI.PocketKeyButton
var guest_home_btn: UI.PocketKeyButton

var top_right_portraits_box: HBoxContainer
var btn_residents: UI.PocketKeyButton
var btn_settings: UI.PocketKeyButton
var top_right_portrait_btn: UI.PocketKeyButton
var portrait_online_dot: ColorRect
var _portrait_strip_sig: String = ""

var bottom_dock_shell: UI.PocketShellPanel
var btn_dock_bag: UI.PocketKeyButton
var btn_dock_map: UI.PocketKeyButton
var btn_dock_visit: UI.PocketKeyButton
var btn_dock_camera: UI.PocketKeyButton
var btn_dock_encyclopedia: UI.PocketKeyButton
var btn_dock_build: UI.PocketKeyButton

# --- 右侧滑入伙伴卡 (296px, 四页签: 手帐 / 私聊 / 同住 / 口袋) ---
var is_resident_card_open: bool = false
var selected_resident_id: String = ""
var inspected_resident_actor: ValleyResidentActor = null
var active_res_tab: int = 0 # 0: 手帐, 1: 私聊, 2: 同住, 3: 口袋
var resident_card: UI.PocketShellPanel
var res_portrait_rect: TextureRect
var res_name_lbl: Label
var res_state_lbl: Label
var res_seg_rail: Control
var res_seg_pill: Control
var res_tab_btns: Array[Button] = []
var res_lcd_box: UI.PocketLcdPanel
var res_tab_pages: Array[Control] = []
var res_diary_vbox: VBoxContainer
var res_journal_scope: String = "resident" # "resident" | "island" | "favorites"
var btn_journal_res: Button
var btn_journal_island: Button
var btn_journal_fav: Button
var res_chat_status_lbl: Label
var res_chat_vbox: VBoxContainer
var res_chat_input: LineEdit
var res_chat_send_btn: UI.PocketKeyButton
var res_comfort_hbox: HBoxContainer
var res_friends_vbox: VBoxContainer
var res_cohab_actions_hbox: HFlowContainer = null
var res_roster_grid: GridContainer
var res_bag_vbox: VBoxContainer
var _listed_friends: Array[String] = []
var _listed_roster: Array[String] = []
var _res_foot_hbox: HBoxContainer = null
var btn_res_chat: UI.PocketKeyButton
var btn_res_seat: UI.PocketKeyButton
var btn_res_maker: UI.PocketKeyButton
var btn_res_dress: UI.PocketKeyButton
var _resident_tw: Tween = null
var _seg_pill_tw: Tween = null

# --- 模态遮罩与弹窗 (背包 / 地图含本岛+串门 / 商店 / 图鉴 / 设置 / 捏人) ---
var active_modal: String = "" # "" | "backpack" | "map" | "visit" | "shop" | "encyclopedia" | "settings" | "maker"
var map_sub_tab: String = "island" # "island" | "visit"
var studio: Studio
var shop_modal: ShopModal
var cooking_modal: CookingModal
var encyclopedia_modal: EncyclopediaModal
var settings_modal: SettingsModal
var mailbox_modal: MailboxModal
var island_ledger_modal: IslandLedgerModal
var onboarding_card: UI.PocketShellPanel
var onboarding_flow: OnboardingFlow
var _return_to_resident := false
var modal_backdrop: ColorRect
var backpack_modal: UI.PocketShellPanel
var backpack_grid_canvas: Control
var bag_portrait_rect: TextureRect
var bag_title_lbl: Label
var bag_capacity_lbl: Label
var _bag_tab_player: UI.PocketKeyButton = null
var btn_bag_holder_toggle: UI.PocketKeyButton = null
var bag_holder_mode: String = "player"
var btn_bag_sort: UI.PocketKeyButton
var bag_hand_panel: UI.PocketLcdPanel
var bag_hand_vbox: VBoxContainer
var bag_info_vbox: VBoxContainer
var bag_room_vbox: VBoxContainer
var _bag_left_scroll: ScrollContainer = null
var _bag_left_col: VBoxContainer = null
var _bag_head_hbox: HBoxContainer = null
var _bag_face_box: Control = null
var _bag_info_panel: UI.PocketLcdPanel = null
var _bag_room_panel: UI.PocketLcdPanel = null
var _bag_close_btn: UI.PocketKeyButton = null
var _map_nav_scroll: ScrollContainer = null
var _map_close_btn: UI.PocketKeyButton = null
var _res_pages_holder: Control = null
var _milestones_scroll: ScrollContainer = null
var selected_bag_item_id: String = ""
var map_modal: UI.PocketShellPanel
var _map_tab_island_btn: Button
var _map_tab_visit_btn: Button
var _map_island_body: Control
var _map_visit_body: Control
var map_nav_vbox: VBoxContainer
var map_title_lbl: Label
var btn_map_locate: UI.PocketKeyButton
var btn_map_enter: UI.PocketKeyButton
var floorplan_canvas: Views.FloorplanCanvas
var selected_map_home_key: String = "bldg_main_gable" # "__outdoor__" | "__current_room__" | home_key

var visit_modal: UI.PocketShellPanel
var visit_cards_hbox: HBoxContainer
var _visit_scroll: ScrollContainer
var _visit_prev: UI.PocketKeyButton
var _visit_next: UI.PocketKeyButton
var _visit_stub: Views.PostcardActionStubControl
var btn_visit_import: UI.PocketKeyButton
var btn_visit_share: UI.PocketKeyButton
var _modal_tw: Tween = null
var _momo_preview_cache: Texture2D = null

# --- 相机取景器、三档变焦与拍立得显影预览 ---
var is_camera_mode: bool = false
var cam_zoom_idx: int = 0
var _cam_zoom_tw: Tween = null
var _flash_tw: Tween = null
var _is_capturing_photo: bool = false
var _capture_seq: int = 0
var _is_wiping_scene: bool = false
var camera_overlay: Views.CameraViewfinderOverlay
var cam_bar_shell: UI.PocketShellPanel
var btn_cam_zoom: UI.PocketKeyButton
var btn_cam_light: UI.PocketKeyButton
var btn_cam_shutter: UI.PocketKeyButton
var btn_cam_close: UI.PocketKeyButton
var shutter_flash_rect: ColorRect
var polaroid_card: UI.PocketShellPanel
var polaroid_img_rect: TextureRect
var polaroid_veil_rect: ColorRect
var polaroid_caption_lbl: Label
var _polaroid_tw: Tween = null
var _veil_tw: Tween = null

# --- 切房暖墨转场遮罩与轻量短提示 ---
var room_wipe_rect: ColorRect
var _wipe_tw: Tween = null
var hud_toast_shell: UI.PocketShellPanel
var hud_toast_lbl: Label
var _hud_toast_tw: Tween = null

# --- 生活化手帐记录 ---
var diary_entries: Array[Dictionary] = []


func setup(p_game: Control) -> void:
	game = p_game
	scene_loader = p_game.get("scene_loader") as ValleySceneLoader
	world_topology = p_game.get("world_topology") as ValleyWorldTopology
	workbench = p_game.get("workbench") as SummerhouseWorkbench

	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = UI.get_root_theme()

	if scene_loader != null:
		scene_loader.set_hud_bubble_delegate(true)
		if not scene_loader.residents_roster_changed.is_connected(sync_top_bar):
			scene_loader.residents_roster_changed.connect(sync_top_bar)

	world_bubble_overlay = Views.WorldBubbleOverlayControl.new()
	world_bubble_overlay.name = "WorldBubbleOverlay"
	world_bubble_overlay.hud = self
	add_child(world_bubble_overlay)

	diary_entries.clear()
	_build_everyday_bars()
	_build_milestones_popover()
	_build_resident_card()
	_build_modals()

	onboarding_flow = OnboardingFlow.new()
	onboarding_flow.setup(self, p_game)
	add_child(onboarding_flow)
	_build_camera_overlay()
	_build_transition_layers()

	if workbench != null and workbench.thumb_baker != null:
		if not workbench.thumb_baker.thumbnails_ready.is_connected(_on_thumbnails_ready_refresh):
			workbench.thumb_baker.thumbnails_ready.connect(_on_thumbnails_ready_refresh)
		if backpack_grid_canvas != null:
			backpack_grid_canvas.thumb_baker = workbench.thumb_baker

	var dir_node: Node = p_game.get("autonomy_director") as Node
	if dir_node != null:
		if dir_node.has_signal("autonomous_activity_started"):
			dir_node.connect("autonomous_activity_started", _on_autonomous_activity_started)
		if dir_node.has_signal("social_encounter_triggered"):
			dir_node.connect("social_encounter_triggered", _on_social_encounter_triggered)

	var rt: ValleyGameplayRuntime = p_game.get("gameplay_runtime") as ValleyGameplayRuntime
	if rt != null:
		if not rt.private_chat_changed.is_connected(_on_runtime_private_chat_changed):
			rt.private_chat_changed.connect(_on_runtime_private_chat_changed)
		if not rt.pending_gift_changed.is_connected(_on_runtime_pending_gift_changed):
			rt.pending_gift_changed.connect(_on_runtime_pending_gift_changed)
		if not rt.clock_ticked.is_connected(_on_runtime_clock_ticked):
			rt.clock_ticked.connect(_on_runtime_clock_ticked)
		if not rt.mailbox_updated.is_connected(_on_runtime_mailbox_updated):
			rt.mailbox_updated.connect(_on_runtime_mailbox_updated)
		if rt.has_signal("wishes_updated") and not rt.is_connected("wishes_updated", _on_runtime_wishes_updated):
			rt.connect("wishes_updated", _on_runtime_wishes_updated)
		if rt.has_signal("island_projects_updated") and not rt.is_connected("island_projects_updated", _on_runtime_island_projects_updated):
			rt.connect("island_projects_updated", _on_runtime_island_projects_updated)

	if get_viewport() != null and not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)

	_update_compact_mode_state()
	sync_all_state()
	call_deferred("_maybe_show_first_run_island_wizard")


func _get_runtime() -> ValleyGameplayRuntime:
	if game == null:
		return null
	return game.get("gameplay_runtime") as ValleyGameplayRuntime


func _on_runtime_private_chat_changed(cid: String, msg: Dictionary, _unread: int) -> void:
	if String(msg.get("sender", "")) != "player":
		var reply_actor := _find_live_resident_by_cid(cid)
		if reply_actor != null:
			pet_presenter.show_reply(reply_actor, String(msg.get("text", "")))
			wake_companion_hud(false)
	sync_top_bar()
	if is_resident_card_open and active_res_tab == 1:
		_refresh_resident_card_contents()


func _on_runtime_pending_gift_changed(_offers: Array) -> void:
	wake_companion_hud(false)
	sync_top_bar()


func _on_runtime_clock_ticked(_snap: Dictionary) -> void:
	sync_top_bar()


func _on_runtime_mailbox_updated() -> void:
	if active_modal == "mailbox" and mailbox_modal != null and not bool(mailbox_modal.get("_is_refreshing")):
		mailbox_modal.refresh()
	sync_top_bar()


func _on_runtime_wishes_updated() -> void:
	if is_resident_card_open and active_res_tab == 2:
		_refresh_resident_card_contents()


func _on_runtime_island_projects_updated() -> void:
	if active_modal == "island_ledger" and island_ledger_modal != null and not bool(island_ledger_modal.get("_is_refreshing")):
		island_ledger_modal.refresh()
	sync_top_bar()


func _get_active_window_size() -> Vector2:
	if get_tree() != null and get_tree().root != null:
		var rs: Vector2i = get_tree().root.size
		if rs.x > 64 and rs.y > 64:
			var int_scale: int = maxi(1, mini(rs.x / 1320, rs.y / 828))
			return Vector2(floorf(float(rs.x) / float(int_scale)), floorf(float(rs.y) / float(int_scale)))
	return get_viewport_rect().size


func _on_viewport_resized() -> void:
	var win_sz: Vector2 = _get_active_window_size()
	if win_sz.x > 64.0 and win_sz.y > 64.0:
		if is_node_ready() and size != win_sz:
			size = win_sz
		if world_bubble_overlay != null and world_bubble_overlay.is_node_ready() and world_bubble_overlay.size != win_sz:
			world_bubble_overlay.size = win_sz
	_update_compact_mode_state()
	sync_top_bar()
	_reposition_bottom_dock()
	_adapt_modals_to_viewport()
	if onboarding_flow != null:
		onboarding_flow.adapt_to_viewport(win_sz)
	if world_bubble_overlay != null:
		world_bubble_overlay.queue_redraw()


func _update_compact_mode_state() -> void:
	var win_sz: Vector2 = _get_active_window_size()
	if win_sz.x < 64.0 or win_sz.y < 64.0:
		return
	var next_compact: bool = (win_sz.x <= COMPACT_MAX_W) or (win_sz.y <= COMPACT_MAX_H)
	if next_compact != is_compact_companion:
		is_compact_companion = next_compact
		_portrait_strip_sig = ""
		if not is_compact_companion and is_companion_quiet:
			wake_companion_hud(false)
	_apply_compact_bar_geometry()
	_set_compact_modal_chrome_hidden(is_compact_companion and not active_modal.is_empty())


func _apply_compact_bar_geometry() -> void:
	var m_px: float = 8.0 if is_compact_companion else EDGE_MARGIN
	if top_left_shell != null:
		top_left_shell.position = Vector2(m_px, m_px)
	if top_right_portraits_box != null:
		top_right_portraits_box.offset_left = -m_px - (244.0 if is_compact_companion else 340.0)
		top_right_portraits_box.offset_right = -m_px
		top_right_portraits_box.offset_top = m_px
		top_right_portraits_box.offset_bottom = m_px + (38.0 if is_compact_companion else 52.0)
	if btn_residents != null:
		btn_residents.custom_minimum_size = Vector2(68, 32) if is_compact_companion else Vector2(76, 44)
	if btn_settings != null:
		btn_settings.custom_minimum_size = Vector2(32, 32) if is_compact_companion else Vector2(40, 44)
	if btn_milestones != null:
		btn_milestones.custom_minimum_size = Vector2(34, 22) if is_compact_companion else Vector2(46, 24)
		btn_milestones.display_label = "记" if is_compact_companion else "记事"
		btn_milestones.queue_redraw()
		if _milestones_dot != null:
			_milestones_dot.position = Vector2(26, 2) if is_compact_companion else Vector2(38, 2)
	var dock_btn_sz := Vector2(62, 32) if is_compact_companion else Vector2(78, 40)
	for b in [btn_dock_bag, btn_dock_map, btn_dock_camera, btn_dock_encyclopedia, btn_dock_build]:
		if b != null:
			b.custom_minimum_size = dock_btn_sz
			b.queue_redraw()
	if resident_card != null:
		var win_now: Vector2 = _get_active_window_size()
		var cw: float = minf(296.0, win_now.x - 16.0)
		var ch: float = minf(306.0, win_now.y - 48.0) if is_compact_companion else 354.0
		resident_card.offset_left = -m_px - cw
		resident_card.offset_right = -m_px
		resident_card.offset_top = m_px + (32.0 if is_compact_companion else 56.0)
		resident_card.offset_bottom = resident_card.offset_top + ch
	if res_lcd_box != null:
		res_lcd_box.custom_minimum_size = Vector2(240, 138) if is_compact_companion else Vector2(268, 176)
	if _res_pages_holder != null:
		_res_pages_holder.custom_minimum_size = Vector2(224, 130) if is_compact_companion else Vector2(250, 158)
	for rb_ft in [btn_res_chat, btn_res_dress, btn_res_seat]:
		if rb_ft != null:
			rb_ft.custom_minimum_size.y = 26 if is_compact_companion else 34
			rb_ft.queue_redraw()
	if res_roster_grid != null:
		res_roster_grid.add_theme_constant_override("v_separation", 4 if is_compact_companion else 6)
		for rc_b in res_roster_grid.get_children():
			if rc_b is Button:
				(rc_b as Button).custom_minimum_size.y = 24 if is_compact_companion else 30
	if _milestones_scroll != null:
		var m_win: Vector2 = _get_active_window_size()
		_milestones_scroll.custom_minimum_size = Vector2(246, minf(210.0, maxf(140.0, m_win.y - 120.0))) if is_compact_companion else Vector2(260, 290)
	_reposition_bottom_dock()


func _adapt_modals_to_viewport() -> void:
	var win_sz: Vector2 = _get_active_window_size()
	if win_sz.x <= 64.0 or win_sz.y <= 64.0:
		return
	var compact: bool = (win_sz.x <= COMPACT_MAX_W) or (win_sz.y <= COMPACT_MAX_H)
	var max_hw: float = maxf(180.0, floorf((win_sz.x - 16.0) * 0.5))
	var max_hh: float = maxf(120.0, floorf((win_sz.y - 16.0) * 0.5))

	if backpack_modal != null:
		var b_hw: float = minf(262.0 if compact else 346.0, max_hw)
		var b_hh: float = minf(172.0 if compact else 216.0, max_hh)
		backpack_modal.offset_left = -b_hw
		backpack_modal.offset_right = b_hw
		backpack_modal.offset_top = -b_hh
		backpack_modal.offset_bottom = b_hh
		backpack_modal.pivot_offset = Vector2(b_hw, b_hh)
		if backpack_grid_canvas != null and backpack_grid_canvas.has_method("set_slot_metrics"):
			if compact:
				backpack_grid_canvas.call("set_slot_metrics", 46, 4)
			else:
				backpack_grid_canvas.call("set_slot_metrics", 70, 8)
		var lw: float = 194.0 if compact else 252.0
		if _bag_left_scroll != null:
			_bag_left_scroll.custom_minimum_size = Vector2(lw, 0)
		if _bag_left_col != null:
			_bag_left_col.custom_minimum_size = Vector2(lw - 4.0, 0)
		if bag_hand_panel != null:
			bag_hand_panel.custom_minimum_size = Vector2(lw - 4.0, 74 if compact else 86)
		if _bag_info_panel != null:
			_bag_info_panel.custom_minimum_size = Vector2(lw - 4.0, 96 if compact else 116)
		if _bag_room_panel != null:
			_bag_room_panel.custom_minimum_size = Vector2(lw - 4.0, 88 if compact else 118)
		if _bag_head_hbox != null:
			_bag_head_hbox.add_theme_constant_override("separation", 4 if compact else 10)
		if _bag_face_box != null:
			_bag_face_box.visible = not compact
		if bag_title_lbl != null:
			bag_title_lbl.add_theme_font_size_override("font_size", 12 if compact else 24)
		if _bag_tab_player != null:
			_bag_tab_player.custom_minimum_size = Vector2(72, 26) if compact else Vector2(92, 30)
			_bag_tab_player.display_label = "行囊" if compact else "小岛行囊"
			_bag_tab_player.queue_redraw()
		if btn_bag_holder_toggle != null:
			btn_bag_holder_toggle.custom_minimum_size = Vector2(72, 26) if compact else Vector2(96, 30)
			btn_bag_holder_toggle.queue_redraw()
		if btn_bag_sort != null:
			btn_bag_sort.custom_minimum_size = Vector2(72, 26) if compact else Vector2(76, 30)
			btn_bag_sort.queue_redraw()
		if _bag_close_btn != null:
			_bag_close_btn.icon_only = compact
			_bag_close_btn.display_label = "" if compact else "关闭"
			_bag_close_btn.custom_minimum_size = Vector2(30, 26) if compact else Vector2(72, 30)
			_bag_close_btn.queue_redraw()

	if map_modal != null:
		var m_hw: float = minf(262.0 if compact else 370.0, max_hw)
		var m_hh: float = minf(172.0 if compact else 240.0, max_hh)
		map_modal.offset_left = -m_hw
		map_modal.offset_right = m_hw
		map_modal.offset_top = -m_hh
		map_modal.offset_bottom = m_hh
		map_modal.pivot_offset = Vector2(m_hw, m_hh)
		if _map_nav_scroll != null:
			_map_nav_scroll.custom_minimum_size = Vector2(132, 180) if compact else Vector2(190, 362)
		if map_title_lbl != null:
			map_title_lbl.add_theme_font_size_override("font_size", 12 if compact else 24)
		if btn_map_locate != null:
			btn_map_locate.custom_minimum_size = Vector2(64, 28) if compact else Vector2(88, 32)
		if btn_map_enter != null:
			btn_map_enter.custom_minimum_size = Vector2(70, 28) if compact else Vector2(96, 32)
		if _map_close_btn != null:
			_map_close_btn.custom_minimum_size = Vector2(52, 28) if compact else Vector2(68, 32)

	if shop_modal != null:
		shop_modal.adapt_to_viewport(win_sz)
	if cooking_modal != null:
		cooking_modal.adapt_to_viewport(win_sz)
	if encyclopedia_modal != null:
		encyclopedia_modal.adapt_to_viewport(win_sz)
	if settings_modal != null:
		settings_modal.adapt_to_viewport(win_sz)
	if mailbox_modal != null:
		mailbox_modal.adapt_to_viewport(win_sz)
	if island_ledger_modal != null:
		island_ledger_modal.adapt_to_viewport(win_sz)
	if studio != null and studio.has_method("adapt_to_viewport"):
		studio.call("adapt_to_viewport", win_sz)


func _can_companion_auto_dim() -> bool:
	if not is_compact_companion:
		return false
	if not active_modal.is_empty() or is_resident_card_open or is_camera_mode:
		return false
	if workbench != null and workbench.is_open:
		return false
	if milestones_popover != null and milestones_popover.visible:
		return false
	if onboarding_card != null and onboarding_card.visible:
		return false
	if onboarding_flow != null and onboarding_flow.is_active():
		return false
	if game != null:
		var ci: ValleyCommandInput = game.get("command_input") as ValleyCommandInput
		if ci != null and ci.has_blocking_popup():
			return false
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_outside_window = true
		_companion_outside_s = 0.0
	elif what == NOTIFICATION_WM_MOUSE_ENTER:
		_mouse_outside_window = false
		_companion_outside_s = 0.0
		_companion_idle_s = 0.0
		if is_companion_quiet:
			wake_companion_hud(true)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _last_mouse_pos.x < -900.0 or mm.position.distance_to(_last_mouse_pos) > 10.0:
			_last_mouse_pos = mm.position
			_companion_idle_s = 0.0
			_mouse_outside_window = false
			if is_companion_quiet:
				wake_companion_hud(true)
	elif event is InputEventMouseButton and event.pressed:
		_companion_idle_s = 0.0
		_mouse_outside_window = false
		if is_companion_quiet:
			wake_companion_hud(true)


func _process(delta: float) -> void:
	pet_presenter.tick(delta)
	advance_companion_idle(minf(delta, 0.1))


func _exit_tree() -> void:
	if pet_presenter != null:
		pet_presenter.reset()


func advance_companion_idle(dt: float) -> void:
	if dt <= 0.0:
		return
	if not _can_companion_auto_dim():
		_companion_idle_s = 0.0
		_companion_outside_s = 0.0
		if is_companion_quiet:
			wake_companion_hud(false)
		return
	_companion_idle_s += dt
	if _mouse_outside_window:
		_companion_outside_s += dt
	else:
		_companion_outside_s = 0.0
	if not is_companion_quiet and (_companion_idle_s >= COMPANION_IDLE_DIM_SEC or (_mouse_outside_window and _companion_outside_s >= COMPANION_LEAVE_DIM_SEC)):
		_set_companion_quiet(true, true)


func wake_companion_hud(animate: bool = true) -> void:
	_companion_idle_s = 0.0
	_companion_outside_s = 0.0
	if is_companion_quiet:
		_set_companion_quiet(false, animate)


func _set_companion_quiet(quiet: bool, animate: bool) -> void:
	is_companion_quiet = quiet
	if is_instance_valid(_companion_tw):
		_companion_tw.kill()
	var tl_alpha: float = 0.58 if quiet else 1.0
	var bar_alpha: float = 0.0 if quiet else 1.0
	if animate and is_inside_tree():
		var dur: float = 0.24 if quiet else 0.16
		_companion_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		if top_left_shell != null:
			_companion_tw.tween_property(top_left_shell, "modulate:a", tl_alpha, dur)
		if top_right_portraits_box != null:
			_companion_tw.tween_property(top_right_portraits_box, "modulate:a", bar_alpha, dur)
		if bottom_dock_shell != null:
			_companion_tw.tween_property(bottom_dock_shell, "modulate:a", bar_alpha, dur)
	else:
		if top_left_shell != null:
			top_left_shell.modulate.a = tl_alpha
		if top_right_portraits_box != null:
			top_right_portraits_box.modulate.a = bar_alpha
		if bottom_dock_shell != null:
			bottom_dock_shell.modulate.a = bar_alpha
	if is_compact_companion:
		sync_top_bar()
	if world_bubble_overlay != null:
		world_bubble_overlay.queue_redraw()


func _should_skip_onboarding_wizard() -> bool:
	var u_args := OS.get_cmdline_user_args()
	if "--force-onboarding" in u_args:
		return false
	if DisplayServer.get_name() == "headless":
		return true
	var cli := OS.get_cmdline_args()
	for flag in ["--headless", "--script", "-s", "--quit-after"]:
		if flag in cli or flag in u_args:
			return true
	for uflag in ["--volatile-world", "--verify-pipeline", "--rpc-daemon-test"]:
		if uflag in u_args:
			return true
	if not _is_formal_world() or game == null:
		return true
	var ws = game.get("world_session")
	if ws == null or ws.store == null:
		return true
	if ws.settings is Dictionary and bool((ws.settings as Dictionary).get("onboarded", false)):
		return true
	return false


func _maybe_show_first_run_island_wizard() -> void:
	if _should_skip_onboarding_wizard() or onboarding_flow == null:
		return
	var ws = game.get("world_session")
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or ws == null:
		return
	if rt.onboarding != null and rt.onboarding.phase == "settled" and not bool((ws.settings as Dictionary).get("onboarded", false)):
		rt.begin_fresh_wild_arrival()
	onboarding_flow.start_or_resume()
	sync_all_state()


func _is_formal_world() -> bool:
	if game != null and game.has_method("is_formal_world"):
		return bool(game.call("is_formal_world"))
	if scene_loader != null and world_topology != null:
		return world_topology.is_formal_path(scene_loader.current_scene_path)
	return false


func _default_world_resident_id() -> String:
	var reg := scene_loader.character_registry if scene_loader != null else null
	if game != null:
		var ws: Variant = game.get("world_session")
		if ws != null and ws.get("residents") is Dictionary:
			var res_map: Dictionary = ws.get("residents")
			for cid_k in res_map.keys():
				var cid_s := String(cid_k)
				if not cid_s.is_empty() and (reg == null or reg.has_character(cid_s)):
					return cid_s
	return "clover" if _is_formal_world() else "marina"


func _is_guest_scene_active() -> bool:
	if scene_loader == null:
		return false
	if scene_loader.get("is_visiting_guest_bundle") == true:
		return true
	return scene_loader.current_scene_path.begins_with("guest://")


func _resolve_base_ortho_size() -> float:
	if game == null:
		return 17.375
	if game.has_method("effective_ortho_size"):
		return float(game.call("effective_ortho_size", 1.0))
	if game.has_method("_get_effective_ortho_size"):
		return float(game.call("_get_effective_ortho_size"))
	var bs: Variant = game.get("base_ortho_size")
	if (bs is float or bs is int) and float(bs) > 0.1:
		return float(bs)
	return 17.375


func show_toast(msg: String) -> void:
	var clean := msg.strip_edges()
	if clean.is_empty() or hud_toast_shell == null or hud_toast_lbl == null:
		return
	hud_toast_lbl.text = clean
	if is_instance_valid(_hud_toast_tw):
		_hud_toast_tw.kill()
	hud_toast_shell.visible = true
	hud_toast_shell.modulate.a = 1.0
	var min_sz := hud_toast_shell.get_combined_minimum_size()
	hud_toast_shell.offset_left = -roundf(min_sz.x * 0.5)
	hud_toast_shell.offset_right = roundf(min_sz.x * 0.5)
	var whisper_on := false
	if onboarding_flow != null and onboarding_flow.visible:
		var wp_node: Variant = onboarding_flow.get("_whisper_pill")
		if wp_node is Control and (wp_node as Control).visible:
			whisper_on = true
	var toast_top: float = 46.0 if is_compact_companion else (52.0 if whisper_on else (EDGE_MARGIN + 6.0))
	hud_toast_shell.offset_top = toast_top
	hud_toast_shell.offset_bottom = toast_top + 32.0
	if is_inside_tree():
		_hud_toast_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_hud_toast_tw.tween_interval(1.45)
		_hud_toast_tw.tween_property(hud_toast_shell, "modulate:a", 0.0, 0.25)
		_hud_toast_tw.tween_callback(func() -> void:
			if hud_toast_shell != null:
				hud_toast_shell.visible = false
		)


func _show_toast(msg: String) -> void:
	show_toast(msg)


func _format_clock_str(hour_val: float) -> String:
	var h_i := int(floorf(fposmod(hour_val, 24.0)))
	var m_i := int(roundf((fposmod(hour_val, 24.0) - float(h_i)) * 60.0)) % 60
	return "%02d:%02d" % [h_i, m_i]


func _time_icon_for_hour(hour_val: float) -> String:
	var h := fposmod(hour_val, 24.0)
	if h >= 19.2 or h < 5.8:
		return "moon"
	if (h >= 16.0 and h < 19.2) or (h >= 5.8 and h < 7.2):
		return "dusk"
	return "sun"


func _char_display_name(cid: String) -> String:
	var clean := cid.strip_edges().to_lower()
	if clean == "player":
		if game != null and game.get("gameplay_runtime") != null and game.gameplay_runtime.onboarding != null:
			var raw_pn: String = String(game.gameplay_runtime.onboarding.player_name).strip_edges()
			if not raw_pn.is_empty():
				return raw_pn
		return "我"
	if BUILTIN_CHAR_NAMES_ZH.has(clean):
		return String(BUILTIN_CHAR_NAMES_ZH[clean])
	if scene_loader != null and scene_loader.character_registry != null:
		var rec: Dictionary = scene_loader.character_registry.get_character_record(clean, false)
		var sp: Dictionary = rec.get("spec", {}) if rec.get("spec", null) is Dictionary else {}
		var nm := String(sp.get("display_name", sp.get("name", ""))).strip_edges()
		if not nm.is_empty():
			return nm
	return clean.capitalize() if not clean.is_empty() else "旅人"


func _resident_activity_phrase(act: ValleyResidentActor) -> String:
	if act == null or not is_instance_valid(act):
		return "在岛上"
	if game != null and game.get("autonomy_director") != null:
		var dir_n: Node = game.get("autonomy_director") as Node
		if dir_n.get("action_scheduler") != null:
			var sch = dir_n.get("action_scheduler")
			var active_c: Dictionary = sch.get_active_command(act.char_id)
			if not active_c.is_empty():
				var phr: String = String(sch.get_status_phrase(act.char_id))
				if not phr.is_empty():
					return phr
		if dir_n.has_method("get_active_activity_for"):
			var active_a: Dictionary = dir_n.call("get_active_activity_for", act.char_id)
			if String(active_a.get("kind", "")) == "reading":
				var ph := String(active_a.get("phase", ""))
				if ph == "reading":
					return "正在阅读"
				if ph == "putting_away":
					return "正在收书"
				if ph == "fetching_book" or ph == "seeking_seat":
					return "准备看书"
	if act.is_seated_or_seating():
		return "正在小坐"
	if act.state == ValleyResidentActor.State.WALKING:
		return "散步中"
	return "在附近"


static func _is_ascii_snake_token(s: String) -> bool:
	if s.is_empty():
		return false
	for i in range(s.length()):
		var c: int = s.unicode_at(i)
		var ok: bool = (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95
		if not ok:
			return false
	return true


static func sanitize_room_display_title(raw_title: String) -> String:
	var t := raw_title.strip_edges()
	if t.is_empty():
		return "MaiValley"
	# Strip trailing internal theme key annotations such as "(oak_warm)" or "（oak_warm）"
	var open_p := t.rfind("(")
	if open_p > 0 and t.ends_with(")"):
		var inner := t.substr(open_p + 1, t.length() - open_p - 2).strip_edges().to_lower()
		if _is_ascii_snake_token(inner):
			t = t.substr(0, open_p).strip_edges()
	var open_fw := t.rfind("（")
	if open_fw > 0 and t.ends_with("）"):
		var inner_fw := t.substr(open_fw + 1, t.length() - open_fw - 2).strip_edges().to_lower()
		if _is_ascii_snake_token(inner_fw):
			t = t.substr(0, open_fw).strip_edges()
	if t.begins_with("自建室内#"):
		var num_part := t.trim_prefix("自建室内#").strip_edges()
		return ("自建小屋 " + num_part) if not num_part.is_empty() else "自建小屋"
	if "#" in t:
		t = t.replace("#", " ").strip_edges()
	var low := t.to_lower()
	if low.begins_with("ugc_room_"):
		var num_u := low.trim_prefix("ugc_room_").strip_edges()
		return ("自建小屋 " + num_u) if not num_u.is_empty() else "自建小屋"
	if ValleyWorldTopology.has_home_key(low):
		var hi: Dictionary = ValleyWorldTopology.get_home_info(low)
		return String(hi.get("title", "山谷小屋"))
	if ValleyWorldTopology.Rooms.STYLES.has(low):
		var st_arr: Array = ValleyWorldTopology.Rooms.STYLES[low]
		if not st_arr.is_empty():
			return String(st_arr[0])
	for th_d in RoomShellBuilder.ROOM_THEMES:
		if String(th_d.get("id", "")) == low:
			return String(th_d.get("label", "山谷小屋"))
	if _is_ascii_snake_token(low):
		return "山谷小屋"
	return t


func _clean_scene_title(scene_path: String) -> String:
	if scene_path.begins_with("guest://"):
		if scene_loader != null:
			var raw_t := String(scene_loader.raw_scene_header.get("title", "")).strip_edges()
			raw_t = raw_t.trim_prefix("访客串门 · ").trim_prefix("访客串门·").strip_edges()
			if not raw_t.is_empty():
				return sanitize_room_display_title(raw_t)
		return "朋友的小院"
	if scene_path == ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH and game != null:
		var ws_t = game.get("world_session")
		if ws_t != null and not String(ws_t.island_name).strip_edges().is_empty():
			return String(ws_t.island_name).strip_edges()
	if world_topology != null and not scene_path.is_empty():
		var ft := world_topology.get_friendly_title(scene_path)
		if " · " in ft:
			var parts := ft.split(" · ", false)
			ft = parts[parts.size() - 1]
		if _is_ascii_snake_token(ft.to_lower()) and scene_path.begins_with("interior://"):
			var body := scene_path.trim_prefix("interior://")
			var segs := body.split("/", false)
			if segs.size() >= 3 and ValleyWorldTopology.Rooms.STYLES.has(segs[2]):
				var st_a: Array = ValleyWorldTopology.Rooms.STYLES[segs[2]]
				if not st_a.is_empty():
					return String(st_a[0])
			if segs.size() >= 2 and segs[1] == "2":
				return "二楼客厅"
			if segs.size() >= 1 and ValleyWorldTopology.HOMES.has(segs[0]):
				var h_d: Dictionary = ValleyWorldTopology.HOMES[segs[0]]
				return String(h_d.get("title", "山谷小屋"))
		return sanitize_room_display_title(ft)
	return "MaiValley"


# =============================================================================
# 1. 日常顶栏（可点击房间牌 + 同屋多居民头像条）与右下四键实体坞
# =============================================================================
func _build_everyday_bars() -> void:
	top_left_shell = UI.PocketShellPanel.new(false, 12, 8, 5)
	top_left_shell.position = Vector2(EDGE_MARGIN, EDGE_MARGIN)
	top_left_shell.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(top_left_shell)

	var tl_hbox := HBoxContainer.new()
	tl_hbox.add_theme_constant_override("separation", 6)
	tl_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	top_left_shell.add_child(tl_hbox)

	# 非点击实时 HH:MM + 12x12 天气图标 + 日期 + 玩家风铃币 + 轻量记事（放在 clock_box 内以保持顶栏结构稳定）
	var clock_box := HBoxContainer.new()
	clock_box.add_theme_constant_override("separation", 5)
	clock_box.alignment = BoxContainer.ALIGNMENT_CENTER
	clock_box.mouse_filter = Control.MOUSE_FILTER_PASS
	tl_hbox.add_child(clock_box)

	_clock_icon_rect = TextureRect.new()
	_clock_icon_rect.custom_minimum_size = Vector2(12, 12)
	_clock_icon_rect.texture = UI.get_icon("sun", UI.COL_LIGHT_TEXT, 12)
	_clock_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_clock_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock_box.add_child(_clock_icon_rect)

	_clock_lbl = UI.make_label("10:30", UI.COL_LIGHT_TEXT, 12)
	_clock_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock_box.add_child(_clock_lbl)

	_date_lbl = UI.make_label("6月1日", UI.COL_LIGHT_DIM, 12)
	_date_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock_box.add_child(_date_lbl)

	_wallet_box = HBoxContainer.new()
	_wallet_box.add_theme_constant_override("separation", 4)
	_wallet_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_wallet_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var coin_ic := TextureRect.new()
	coin_ic.custom_minimum_size = Vector2(12, 12)
	coin_ic.texture = UI.get_icon("coin", Color("#B97E2E"), 12)
	coin_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	coin_ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wallet_box.add_child(coin_ic)
	_wallet_lbl = UI.make_label("500", UI.COL_LIGHT_TEXT, 12)
	_wallet_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wallet_box.add_child(_wallet_lbl)
	clock_box.add_child(_wallet_box)

	btn_milestones = UI.PocketKeyButton.new("", "岛上小事", false, "normal", Vector2(46, 24), false, "记事")
	btn_milestones.name = "BtnMilestones"
	btn_milestones.pressed.connect(toggle_milestones_popover)
	clock_box.add_child(btn_milestones)

	_milestones_dot = ColorRect.new()
	_milestones_dot.color = UI.COL_CORAL
	_milestones_dot.size = Vector2(6, 6)
	_milestones_dot.position = Vector2(38, 2)
	_milestones_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_milestones_dot.visible = false
	btn_milestones.add_child(_milestones_dot)

	_guest_title_lbl = UI.make_label("", UI.COL_LIGHT_TEXT, 12)
	_guest_title_lbl.visible = false
	_guest_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock_box.add_child(_guest_title_lbl)

	guest_camera_btn = UI.PocketKeyButton.new("camera", "留影", false, "normal", Vector2(36, 30), true)
	guest_camera_btn.visible = false
	guest_camera_btn.pressed.connect(func() -> void: set_camera_mode(true))
	tl_hbox.add_child(guest_camera_btn)

	guest_home_btn = UI.PocketKeyButton.new("logout", "返回本岛", false, "coral", Vector2(72, 30), false, "回家")
	guest_home_btn.visible = false
	guest_home_btn.pressed.connect(_return_home_from_guest)
	tl_hbox.add_child(guest_home_btn)

	# 右上：同屋在场居民正脸像素头像 + 设置齿轮
	top_right_portraits_box = HBoxContainer.new()
	top_right_portraits_box.anchor_left = 1.0
	top_right_portraits_box.anchor_right = 1.0
	top_right_portraits_box.offset_left = -EDGE_MARGIN - 340.0
	top_right_portraits_box.offset_right = -EDGE_MARGIN
	top_right_portraits_box.offset_top = EDGE_MARGIN
	top_right_portraits_box.offset_bottom = EDGE_MARGIN + 52.0
	top_right_portraits_box.alignment = BoxContainer.ALIGNMENT_END
	top_right_portraits_box.add_theme_constant_override("separation", 6)
	top_right_portraits_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_right_portraits_box)

	btn_residents = UI.PocketKeyButton.new("users", "伙伴与手帐", false, "normal", Vector2(76, 44), false, "伙伴")
	btn_residents.pressed.connect(func() -> void: set_resident_card_open(not is_resident_card_open))
	top_right_portraits_box.add_child(btn_residents)

	btn_settings = UI.PocketKeyButton.new("gear", "小岛设置", false, "normal", Vector2(40, 44), true)
	btn_settings.pressed.connect(func() -> void: open_modal("settings" if active_modal != "settings" else ""))
	top_right_portraits_box.add_child(btn_settings)
	_rebuild_top_right_portraits([])

	# 底部坞：全中立燕麦色按钮（日常态零珊瑚色按钮！）
	bottom_dock_shell = UI.PocketShellPanel.new(false, 12, 8, 6)
	bottom_dock_shell.anchor_left = 1.0
	bottom_dock_shell.anchor_right = 1.0
	bottom_dock_shell.anchor_top = 1.0
	bottom_dock_shell.anchor_bottom = 1.0
	add_child(bottom_dock_shell)

	var dock_hbox := HBoxContainer.new()
	dock_hbox.add_theme_constant_override("separation", 6)
	bottom_dock_shell.add_child(dock_hbox)

	btn_dock_bag = UI.PocketKeyButton.new("folder", "随身口袋", false, "normal", Vector2(78, 40), false, "背包")
	btn_dock_bag.pressed.connect(func() -> void: open_modal("backpack" if active_modal != "backpack" else ""))
	dock_hbox.add_child(btn_dock_bag)

	btn_dock_map = UI.PocketKeyButton.new("map", "地图与串门", false, "normal", Vector2(78, 40), false, "地图")
	btn_dock_map.pressed.connect(func() -> void:
		map_sub_tab = "island"
		open_modal("map" if active_modal != "map" else "")
	)
	dock_hbox.add_child(btn_dock_map)
	btn_dock_visit = btn_dock_map

	btn_dock_camera = UI.PocketKeyButton.new("camera", "相机留影", false, "normal", Vector2(78, 40), false, "拍照")
	btn_dock_camera.pressed.connect(func() -> void: set_camera_mode(true))
	dock_hbox.add_child(btn_dock_camera)

	btn_dock_encyclopedia = UI.PocketKeyButton.new("fish", "全岛图鉴", false, "normal", Vector2(78, 40), false, "图鉴")
	btn_dock_encyclopedia.pressed.connect(func() -> void: open_modal("encyclopedia" if active_modal != "encyclopedia" else ""))
	dock_hbox.add_child(btn_dock_encyclopedia)

	btn_dock_build = UI.PocketKeyButton.new("hammer", "布置家园", false, "normal", Vector2(78, 40), false, "装修")
	btn_dock_build.pressed.connect(func() -> void:
		if workbench != null:
			if _is_guest_scene_active():
				workbench.set_workbench_open(true)
				return
			open_modal("")
			set_resident_card_open(false)
			if game != null and game.has_method("_sync_workbench_formal_decor_contract"):
				game.call("_sync_workbench_formal_decor_contract")
			workbench.set_workbench_open(true)
			sync_all_state()
	)
	dock_hbox.add_child(btn_dock_build)

	call_deferred("_reposition_bottom_dock")


func _build_milestones_popover() -> void:
	milestones_popover = UI.PocketShellPanel.new(false, 10, 12, 10)
	milestones_popover.name = "IslandMilestonesPopover"
	milestones_popover.visible = false
	milestones_popover.position = Vector2(EDGE_MARGIN, EDGE_MARGIN + 42.0)
	milestones_popover.custom_minimum_size = Vector2(284, 0)
	add_child(milestones_popover)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	milestones_popover.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(head)

	var t_lbl := UI.make_label("岛上小事", UI.COL_LIGHT_TEXT, 12)
	t_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t_lbl)

	var close_b := UI.PocketKeyButton.new("close", "收起", false, "normal", Vector2(24, 24), true)
	close_b.pressed.connect(func() -> void:
		milestones_popover.visible = false
	)
	head.add_child(close_b)

	_milestones_ledger_btn = UI.PocketKeyButton.new("book", "打开家园事务册共建项目", false, "normal", Vector2(240, 28), false, "家园事务册 (0/4)")
	_milestones_ledger_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_milestones_ledger_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_milestones_ledger_btn.pressed.connect(func() -> void:
		if milestones_popover != null:
			milestones_popover.visible = false
		open_modal("island_ledger")
	)
	v.add_child(_milestones_ledger_btn)

	var lcd := UI.PocketLcdPanel.new(false, 8, 8, 6)
	v.add_child(lcd)

	_milestones_scroll = _resident_scroll()
	_milestones_scroll.custom_minimum_size = Vector2(260, 290)
	_milestones_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lcd.add_child(_milestones_scroll)

	_milestones_vbox = VBoxContainer.new()
	_milestones_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_milestones_vbox.add_theme_constant_override("separation", 6)
	_milestones_scroll.add_child(_milestones_vbox)


func toggle_milestones_popover() -> void:
	if milestones_popover == null:
		return
	UI.play_sfx("tab", self)
	if milestones_popover.visible:
		milestones_popover.visible = false
		return
	if not active_modal.is_empty():
		open_modal("")
	_refresh_milestones_popover()
	milestones_popover.visible = true
	milestones_popover.reset_size()


func _refresh_milestones_popover() -> void:
	if _milestones_vbox == null:
		return
	for ch in _milestones_vbox.get_children():
		_milestones_vbox.remove_child(ch)
		ch.queue_free()
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.milestones == null:
		_milestones_vbox.add_child(UI.make_label("小岛正在记录生活", UI.COL_LIGHT_DIM, 12))
		return
	if _milestones_ledger_btn != null:
		var has_projs: bool = rt.get("island_projects") != null and rt.island_projects.has_method("get_completed_count")
		_milestones_ledger_btn.visible = has_projs
		if has_projs:
			var p_done: int = int(rt.island_projects.get_completed_count())
			_milestones_ledger_btn.display_label = "家园事务册 (%d/4)" % p_done
			_milestones_ledger_btn.queue_redraw()
	var rows: Array[Dictionary] = rt.milestones.list_milestones()
	var used_coral_cta := false
	for r in rows:
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 6)
		hbox.alignment = BoxContainer.ALIGNMENT_CENTER
		var title_s: String = String(r.get("title_zh", ""))
		var st: String = String(r.get("status", "pending"))
		var rew: int = int(r.get("reward", 0))
		var mid: String = String(r.get("id", ""))

		var lbl := UI.make_label(title_s, UI.COL_LIGHT_TEXT if st != "claimed" else UI.COL_LIGHT_DIM, 12)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(lbl)

		var rew_lbl := UI.make_label("%d 币" % rew, UI.COL_LIGHT_DIM, 12)
		hbox.add_child(rew_lbl)

		if st == "completed":
			var cap_mid: String = mid
			var btn_tone: String = "mint" if used_coral_cta else "coral"
			used_coral_cta = true
			var claim_btn := UI.PocketKeyButton.new("", "领取奖励", false, btn_tone, Vector2(54, 24), false, "领取")
			claim_btn.pressed.connect(func() -> void:
				var c_res: Dictionary = rt.claim_island_milestone(cap_mid)
				if bool(c_res.get("ok", false)):
					show_toast("领到 %d 风铃币" % int(c_res.get("reward", rew)))
				_refresh_milestones_popover()
				sync_top_bar()
			)
			hbox.add_child(claim_btn)
		elif st == "claimed":
			var done_lbl := UI.make_label("已领", Color("#4E7859"), 12)
			hbox.add_child(done_lbl)
		else:
			var wait_lbl := UI.make_label("待体验", UI.COL_LIGHT_DIM, 12)
			hbox.add_child(wait_lbl)
		_milestones_vbox.add_child(hbox)


func _make_unread_mint_dot(pos_xy: Vector2) -> ColorRect:
	var dot := ColorRect.new()
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.position = pos_xy
	dot.size = Vector2(6, 6)
	dot.color = UI.COL_MINT
	return dot


func _make_online_led_dot(pos_xy: Vector2) -> ColorRect:
	var dot := ColorRect.new()
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.position = pos_xy
	dot.size = Vector2(10, 10)
	dot.color = Color(0, 0, 0, 0)
	dot.draw.connect(func() -> void:
		dot.draw_rect(Rect2(2, 0, 6, 10), UI.COL_INK, true)
		dot.draw_rect(Rect2(0, 2, 10, 6), UI.COL_INK, true)
		dot.draw_rect(Rect2(2, 2, 6, 6), UI.COL_LED_ONLINE, true)
	)
	return dot


func get_command_resident_id() -> String:
	if game == null:
		return ""
	var cid: Variant = game.get("command_resident_id")
	return String(cid) if cid is String else ""


func _rebuild_top_right_portraits(actors: Array[ValleyResidentActor]) -> void:
	if top_right_portraits_box == null:
		return
	var reg: ValleyCharacterRegistry = scene_loader.character_registry if scene_loader != null else null
	var cmd_cid := get_command_resident_id()
	var all_present: Array[String] = []
	for a in actors:
		if is_instance_valid(a) and not all_present.has(a.char_id):
			all_present.append(a.char_id)
	var cids: Array[String] = all_present.slice(0, 4)
	var pinned_cid := selected_resident_id if is_resident_card_open else cmd_cid
	if not pinned_cid.is_empty() and all_present.has(pinned_cid) and not cids.has(pinned_cid):
		if cids.size() >= 4:
			cids[3] = pinned_cid
		else:
			cids.append(pinned_cid)
	if cids.is_empty():
		var fb_cid := selected_resident_id if (not selected_resident_id.is_empty() and (reg == null or reg.has_character(selected_resident_id))) else _default_world_resident_id()
		cids.append(fb_cid)

	var rt: ValleyGameplayRuntime = _get_runtime()
	var follow_cid: String = String(rt.household.follow_resident_id) if (rt != null and rt.household != null) else ""
	var badge_sig_parts: PackedStringArray = []
	for cid_b in cids:
		var qn: int = rt.get_resident_queue_length(cid_b) if rt != null else 0
		var un: int = (rt.get_unread_chat_count(cid_b) + (1 if rt.has_pending_gift_from(cid_b) else 0)) if rt != null else 0
		badge_sig_parts.append("%s:%d:%d" % [cid_b, qn, un])

	var sig := "%s|sel=%s|cmd=%s|flw=%s|open=%d|live=%d|cmp=%d|b=%s" % [
		",".join(cids), selected_resident_id, cmd_cid, follow_cid,
		1 if is_resident_card_open else 0, actors.size(),
		1 if is_compact_companion else 0, ",".join(badge_sig_parts)
	]
	if sig == _portrait_strip_sig and top_right_portrait_btn != null and is_instance_valid(top_right_portrait_btn):
		return
	_portrait_strip_sig = sig

	btn_residents.set_active_mint(is_resident_card_open)
	btn_residents.tooltip_text = "收起伙伴卡" if is_resident_card_open else "伙伴与手帐"
	for ch in top_right_portraits_box.get_children():
		if ch != btn_residents and ch != btn_settings:
			top_right_portraits_box.remove_child(ch)
			ch.queue_free()

	var btn_sz := Vector2(32, 32) if is_compact_companion else Vector2(44, 44)
	var dot_pos := Vector2(btn_sz.x - 10.0, btn_sz.y - 11.0)
	top_right_portrait_btn = null
	portrait_online_dot = null

	for i in range(cids.size()):
		var cid := cids[i]
		var is_card_focus := is_resident_card_open and ((cid == selected_resident_id) or (selected_resident_id.is_empty() and i == 0))
		var is_cmd_sel := (not is_resident_card_open) and (not cmd_cid.is_empty()) and (cid == cmd_cid)
		var is_highlighted := is_card_focus or is_cmd_sel
		var tone_s := "mint" if is_highlighted else "normal"
		var pbtn := UI.PocketKeyButton.new("users", _char_display_name(cid), false, tone_s, btn_sz, true)
		pbtn.custom_face_tex = UI.get_character_face_icon(reg, cid)
		if not follow_cid.is_empty() and cid.to_lower() == follow_cid.to_lower():
			pbtn.bottom_accent_color = UI.COL_CORAL
		var q_len: int = rt.get_resident_queue_length(cid) if rt != null else 0
		if q_len > 0:
			pbtn.corner_badge = str(q_len)
		var dot := _make_online_led_dot(dot_pos)
		dot.visible = (not actors.is_empty()) or (rt != null and rt.is_agent_online(cid))
		pbtn.add_child(dot)
		var has_unread_or_gift: bool = rt != null and (rt.get_unread_chat_count(cid) > 0 or rt.has_pending_gift_from(cid))
		if has_unread_or_gift:
			pbtn.add_child(_make_unread_mint_dot(Vector2(3.0, 3.0)))

		var cap_cid := cid
		pbtn.pressed.connect(func() -> void:
			_on_top_right_portrait_clicked(cap_cid)
		)
		top_right_portraits_box.add_child(pbtn)
		if is_highlighted or top_right_portrait_btn == null:
			top_right_portrait_btn = pbtn
			portrait_online_dot = dot
	if btn_settings != null and btn_settings.get_parent() == top_right_portraits_box:
		top_right_portraits_box.move_child(btn_settings, top_right_portraits_box.get_child_count() - 1)


func _on_top_right_portrait_clicked(cid: String) -> void:
	var target_act: ValleyResidentActor = null
	if scene_loader != null:
		for act in scene_loader.resident_actors:
			if is_instance_valid(act) and act.char_id == cid:
				target_act = act
				break
	if is_resident_card_open and selected_resident_id == cid:
		set_resident_card_open(false)
		return
	selected_resident_id = cid
	inspected_resident_actor = target_act
	if target_act != null and game != null:
		_pan_camera_safely_toward(target_act.global_position)
	sync_top_bar()
	if is_resident_card_open:
		_refresh_resident_card_contents()
	else:
		set_resident_card_open(true, target_act)


func _pan_camera_safely_toward(world_pos: Vector3) -> void:
	if game == null:
		return
	var home_t: Vector3 = game.get("cam_home_target_pos")
	var lim: Vector2 = game.get("cam_pan_limit_xz")
	var tx := clampf(world_pos.x * 0.55, home_t.x - lim.x, home_t.x + lim.x)
	var tz := clampf(world_pos.z * 0.55, home_t.z - lim.y, home_t.z + lim.y)
	game.set("cam_desired_target_pos", Vector3(tx, home_t.y, tz))


func _reposition_bottom_dock() -> void:
	if bottom_dock_shell == null:
		return
	var m_px: float = 8.0 if is_compact_companion else EDGE_MARGIN
	var min_sz := bottom_dock_shell.get_combined_minimum_size()
	bottom_dock_shell.offset_left = -m_px - min_sz.x
	bottom_dock_shell.offset_right = -m_px
	bottom_dock_shell.offset_top = -m_px - min_sz.y
	bottom_dock_shell.offset_bottom = -m_px


# =============================================================================
# 2. 右侧滑入角色卡 (生活化像素图标手帐 + 底部心境条 + 固定高度点阵屏)
# =============================================================================
func _resident_scroll() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var bar := scroll.get_v_scroll_bar()
	var grip := UI.make_pixel_tile_style(UI.COL_LIGHT_KEY_SIDE, UI.COL_LIGHT_DIM, UI.COL_LIGHT_KEY_HI, 4)
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
		bar.add_theme_stylebox_override(state, grip)
	return scroll


func _build_resident_card() -> void:
	resident_card = UI.PocketShellPanel.new(false, 12, 12, 10)
	resident_card.visible = false
	resident_card.anchor_left = 1.0
	resident_card.anchor_right = 1.0
	resident_card.offset_left = -EDGE_MARGIN - 296.0
	resident_card.offset_right = -EDGE_MARGIN
	resident_card.offset_top = EDGE_MARGIN + 56.0
	resident_card.offset_bottom = EDGE_MARGIN + 410.0
	add_child(resident_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	resident_card.add_child(vbox)

	var head_hbox := HBoxContainer.new()
	head_hbox.add_theme_constant_override("separation", 10)
	head_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(head_hbox)

	var p_frame := UI.PocketLcdPanel.new(false, 8, 4, 4)
	p_frame.custom_minimum_size = Vector2(48, 48)
	head_hbox.add_child(p_frame)

	res_portrait_rect = TextureRect.new()
	res_portrait_rect.custom_minimum_size = Vector2(40, 40)
	res_portrait_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	res_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	res_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	p_frame.add_child(res_portrait_rect)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vbox.add_theme_constant_override("separation", 2)
	head_hbox.add_child(title_vbox)

	res_name_lbl = UI.make_label("玛丽娜", UI.COL_LIGHT_TEXT, 12)
	res_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_vbox.add_child(res_name_lbl)

	res_state_lbl = UI.make_label("安静小坐", UI.COL_LIGHT_DIM, 12)
	res_state_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_vbox.add_child(res_state_lbl)

	btn_res_maker = UI.PocketKeyButton.new("palette", "捏人小屋", false, "normal", Vector2(64, 30), false, "捏人")
	btn_res_maker.pressed.connect(open_modal.bind("maker"))
	head_hbox.add_child(btn_res_maker)

	var btn_close_res := UI.PocketKeyButton.new("close", "收起伙伴卡", false, "normal", Vector2(34, 34), true)
	btn_close_res.pressed.connect(func() -> void: set_resident_card_open(false))
	head_hbox.add_child(btn_close_res)

	res_seg_rail = Views.SteppedRailControl.new()
	res_seg_rail.custom_minimum_size = Vector2(268, 38)
	vbox.add_child(res_seg_rail)

	res_seg_pill = Views.SteppedPillControl.new()
	res_seg_pill.position = Vector2(4, 3)
	res_seg_pill.size = Vector2(65, 32)
	res_seg_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	res_seg_rail.add_child(res_seg_pill)

	var seg_defs: Array[Dictionary] = [
		{"icon": "book", "label": "手帐", "tip": "生活手帐"},
		{"icon": "chat", "label": "私聊", "tip": "双人私聊"},
		{"icon": "users", "label": "同住", "tip": "同住伙伴"},
		{"icon": "folder", "label": "口袋", "tip": "随身物品"}
	]
	res_tab_btns.clear()
	for ti in range(seg_defs.size()):
		var tb := Button.new()
		tb.flat = true
		tb.focus_mode = Control.FOCUS_NONE
		tb.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		tb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tb.tooltip_text = String(seg_defs[ti]["tip"])
		tb.position = Vector2(4.0 + float(ti) * 65.0, 3.0)
		tb.size = res_seg_pill.size
		tb.text = seg_defs[ti].label
		tb.add_theme_constant_override("h_separation", 4)
		for state in ["font_color", "font_hover_color", "font_pressed_color"]:
			tb.add_theme_color_override(state, UI.COL_LIGHT_TEXT)
		tb.icon = UI.get_icon(String(seg_defs[ti]["icon"]), UI.COL_INK_DEEP, 12)
		var empty_s := StyleBoxEmpty.new()
		empty_s.content_margin_left = 10
		tb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tb.add_theme_stylebox_override("normal", empty_s)
		tb.add_theme_stylebox_override("hover", empty_s)
		tb.add_theme_stylebox_override("pressed", empty_s)
		var cap_ti := ti
		tb.pressed.connect(func() -> void: _switch_resident_tab(cap_ti, true))
		res_seg_rail.add_child(tb)
		res_tab_btns.append(tb)

	res_lcd_box = UI.PocketLcdPanel.new(false, 10, 8, 8)
	res_lcd_box.custom_minimum_size = Vector2(268, 176)
	res_lcd_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(res_lcd_box)

	var pages_holder := Control.new()
	pages_holder.custom_minimum_size = Vector2(250, 158)
	res_lcd_box.add_child(pages_holder)
	_res_pages_holder = pages_holder

	res_tab_pages.clear()
	# Tab 0: 手帐 (本角色 / 全岛 / 收藏；零情绪猜测语)
	var page_diary_wrap := VBoxContainer.new()
	page_diary_wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_diary_wrap.add_theme_constant_override("separation", 6)
	pages_holder.add_child(page_diary_wrap)

	var j_scope_row := HBoxContainer.new()
	j_scope_row.add_theme_constant_override("separation", 5)
	page_diary_wrap.add_child(j_scope_row)
	btn_journal_res = _make_bag_action_btn("本角色", func() -> void:
		res_journal_scope = "resident"
		_refresh_resident_card_contents()
	)
	btn_journal_res.custom_minimum_size = Vector2(62, 24)
	btn_journal_island = _make_bag_action_btn("全岛", func() -> void:
		res_journal_scope = "island"
		_refresh_resident_card_contents()
	)
	btn_journal_island.custom_minimum_size = Vector2(54, 24)
	btn_journal_fav = _make_bag_action_btn("收藏", func() -> void:
		res_journal_scope = "favorites"
		_refresh_resident_card_contents()
	)
	btn_journal_fav.custom_minimum_size = Vector2(54, 24)
	j_scope_row.add_child(btn_journal_res)
	j_scope_row.add_child(btn_journal_island)
	j_scope_row.add_child(btn_journal_fav)

	var page_diary := _resident_scroll()
	page_diary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_diary_wrap.add_child(page_diary)

	res_diary_vbox = VBoxContainer.new()
	res_diary_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_diary_vbox.add_theme_constant_override("separation", 6)
	page_diary.add_child(res_diary_vbox)
	res_tab_pages.append(page_diary_wrap)

	# Tab 1: 私聊 (真实 PrivateChatStore，离线如实提示，绝不编造对话)
	var page_chat_wrap := VBoxContainer.new()
	page_chat_wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_chat_wrap.visible = false
	page_chat_wrap.add_theme_constant_override("separation", 6)
	pages_holder.add_child(page_chat_wrap)

	res_chat_status_lbl = UI.make_label("当前离线", UI.COL_LIGHT_DIM, 12)
	page_chat_wrap.add_child(res_chat_status_lbl)

	var page_chat_scroll := _resident_scroll()
	page_chat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_chat_wrap.add_child(page_chat_scroll)

	res_chat_vbox = VBoxContainer.new()
	res_chat_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_chat_vbox.add_theme_constant_override("separation", 5)
	page_chat_scroll.add_child(res_chat_vbox)

	var chat_in_row := HBoxContainer.new()
	chat_in_row.add_theme_constant_override("separation", 5)
	page_chat_wrap.add_child(chat_in_row)

	res_chat_input = LineEdit.new()
	res_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_chat_input.placeholder_text = "留一句话"
	var chat_f: Font = UI.get_pixel_font()
	if chat_f != null:
		res_chat_input.add_theme_font_override("font", chat_f)
	res_chat_input.add_theme_font_size_override("font_size", 12)
	res_chat_input.add_theme_color_override("font_color", UI.COL_LIGHT_TEXT)
	res_chat_input.add_theme_color_override("font_placeholder_color", UI.COL_LIGHT_DIM)
	res_chat_input.add_theme_stylebox_override("normal", UI.make_pixel_tile_style(UI.COL_LIGHT_KEY, UI.COL_LIGHT_LCD_RULE, UI.COL_LIGHT_KEY_HI, 4))
	res_chat_input.text_submitted.connect(func(_t: String) -> void: _on_send_private_chat())
	chat_in_row.add_child(res_chat_input)

	res_chat_send_btn = UI.PocketKeyButton.new("", "发送留言", false, "mint", Vector2(54, 28), false, "发送")
	res_chat_send_btn.pressed.connect(_on_send_private_chat)
	chat_in_row.add_child(res_chat_send_btn)
	res_tab_pages.append(page_chat_wrap)

	# Tab 2: 同住 (0-2 枚舒适度小图标，零好感度数值/进度条，非破坏性邀请)
	var page_cohab := _resident_scroll()
	page_cohab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_cohab.visible = false
	pages_holder.add_child(page_cohab)
	var cohab_col := VBoxContainer.new()
	cohab_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cohab_col.add_theme_constant_override("separation", 6)
	page_cohab.add_child(cohab_col)

	res_comfort_hbox = HBoxContainer.new()
	res_comfort_hbox.add_theme_constant_override("separation", 6)
	res_comfort_hbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	cohab_col.add_child(res_comfort_hbox)

	res_friends_vbox = VBoxContainer.new()
	res_friends_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_friends_vbox.add_theme_constant_override("separation", 5)
	cohab_col.add_child(res_friends_vbox)

	res_cohab_actions_hbox = HFlowContainer.new()
	res_cohab_actions_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_cohab_actions_hbox.add_theme_constant_override("h_separation", 5)
	res_cohab_actions_hbox.add_theme_constant_override("v_separation", 4)
	cohab_col.add_child(res_cohab_actions_hbox)

	res_roster_grid = GridContainer.new()
	res_roster_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_roster_grid.columns = 2
	res_roster_grid.add_theme_constant_override("h_separation", 6)
	res_roster_grid.add_theme_constant_override("v_separation", 6)
	cohab_col.add_child(res_roster_grid)
	res_tab_pages.append(page_cohab)

	# Tab 3: 口袋 (真实 3D 缩略图 + 送礼/借用/展示 + 5x4 随身口袋)
	var page_bag := _resident_scroll()
	page_bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_bag.visible = false
	pages_holder.add_child(page_bag)
	res_bag_vbox = VBoxContainer.new()
	res_bag_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_bag_vbox.add_theme_constant_override("separation", 6)
	page_bag.add_child(res_bag_vbox)
	res_tab_pages.append(page_bag)

	var foot_hbox := HBoxContainer.new()
	foot_hbox.add_theme_constant_override("separation", 8)
	vbox.add_child(foot_hbox)
	_res_foot_hbox = foot_hbox

	btn_res_chat = UI.PocketKeyButton.new("chat", "搭话", false, "normal", Vector2(128, 34), false, "搭话")
	btn_res_chat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_res_chat.pressed.connect(_on_resident_chat_pressed)
	foot_hbox.add_child(btn_res_chat)

	btn_res_dress = UI.PocketKeyButton.new("hanger", "更换穿戴", false, "normal", Vector2(80, 34), false, "换装")
	btn_res_dress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_res_dress.pressed.connect(func() -> void:
		open_modal("maker")
		if active_modal == "maker":
			studio.show_wardrobe()
	)
	foot_hbox.add_child(btn_res_dress)

	btn_res_seat = UI.PocketKeyButton.new("seat", "入座或起身", false, "mint", Vector2(128, 34), false, "小坐")
	btn_res_seat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_res_seat.pressed.connect(_on_resident_seat_pressed)
	foot_hbox.add_child(btn_res_seat)


func _switch_resident_tab(tab_idx: int, animate: bool = true) -> void:
	var clamped := clampi(tab_idx, 0, maxi(0, res_tab_btns.size() - 1))
	var tab_changed := (clamped != active_res_tab)
	if animate and tab_changed:
		UI.play_sfx("tab", self)
	active_res_tab = clamped
	var target_x := res_tab_btns[active_res_tab].position.x
	if is_instance_valid(_seg_pill_tw):
		_seg_pill_tw.kill()
	if animate and res_seg_pill != null:
		_seg_pill_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_seg_pill_tw.tween_property(res_seg_pill, "position:x", target_x, 0.22)
	elif res_seg_pill != null:
		res_seg_pill.position.x = target_x

	for i in range(res_tab_pages.size()):
		var pg := res_tab_pages[i]
		var on := (i == active_res_tab)
		pg.visible = on
		if on and animate and tab_changed:
			pg.modulate.a = 0.0
			var ptw := pg.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			ptw.tween_property(pg, "modulate:a", 1.0, 0.16)
	_refresh_resident_card_contents()


func set_resident_card_open(open_state: bool, focus_actor: ValleyResidentActor = null) -> void:
	if focus_actor != null and is_instance_valid(focus_actor):
		selected_resident_id = focus_actor.char_id
		inspected_resident_actor = focus_actor
	elif not open_state:
		inspected_resident_actor = null
	if open_state and active_modal != "":
		open_modal("")
	if is_resident_card_open == open_state and focus_actor == null:
		return
	is_resident_card_open = open_state
	if open_state:
		wake_companion_hud(false)
		if game != null and game.get("command_input") != null:
			game.get("command_input").clear_transient_fishing_ui(false)
			game.get("command_input").dismiss_popups()
	UI.play_sfx("drawer", self)
	if bottom_dock_shell != null and is_compact_companion:
		var wb_open_rc: bool = workbench != null and workbench.is_open
		var ob_act_rc: bool = onboarding_flow != null and onboarding_flow.is_active()
		var show_ev_rc: bool = (not wb_open_rc) and (not is_camera_mode) and (not _is_capturing_photo) and (not ob_act_rc)
		bottom_dock_shell.visible = show_ev_rc and (not is_resident_card_open)
	sync_top_bar()
	if is_instance_valid(_resident_tw):
		_resident_tw.kill()

	var m_px: float = 8.0 if is_compact_companion else EDGE_MARGIN
	var win_now_rc: Vector2 = _get_active_window_size()
	var cw: float = minf(296.0, win_now_rc.x - 16.0)
	var base_left := -m_px - cw
	var base_right := -m_px
	if is_resident_card_open:
		_refresh_resident_card_contents()
		resident_card.visible = true
		resident_card.modulate.a = 0.0
		var slide_dx: float = 0.0 if is_compact_companion else 18.0
		resident_card.offset_left = base_left + slide_dx
		resident_card.offset_right = base_right + slide_dx
		_resident_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_resident_tw.tween_property(resident_card, "modulate:a", 1.0, 0.20)
		if slide_dx > 0.0:
			_resident_tw.tween_property(resident_card, "offset_left", base_left, 0.22)
			_resident_tw.tween_property(resident_card, "offset_right", base_right, 0.22)
	else:
		_resident_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_resident_tw.tween_property(resident_card, "modulate:a", 0.0, 0.13)
		_resident_tw.tween_property(resident_card, "offset_left", base_left + 14.0, 0.13)
		_resident_tw.tween_property(resident_card, "offset_right", base_right + 14.0, 0.13)
		_resident_tw.set_parallel(false)
		_resident_tw.tween_callback(func() -> void:
			if not is_resident_card_open:
				resident_card.visible = false
		)
	if world_bubble_overlay != null:
		world_bubble_overlay.queue_redraw()


func _find_live_resident_by_cid(cid: String) -> ValleyResidentActor:
	if scene_loader == null or cid.is_empty():
		return null
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and not act.is_queued_for_deletion() and act.char_id == cid:
			return act
	return null


func _validate_or_close_resident_card_on_sync() -> void:
	if game != null and game.has_method("validate_command_resident"):
		game.call("validate_command_resident")
	if scene_loader == null:
		inspected_resident_actor = null
		return
	if (
		inspected_resident_actor != null
		and is_instance_valid(inspected_resident_actor)
		and not inspected_resident_actor.is_queued_for_deletion()
		and scene_loader.resident_actors.has(inspected_resident_actor)
	):
		selected_resident_id = inspected_resident_actor.char_id
		return
	inspected_resident_actor = null
	var rebound := _find_live_resident_by_cid(selected_resident_id)
	if rebound != null:
		inspected_resident_actor = rebound
		return
	if is_resident_card_open:
		if is_instance_valid(_resident_tw):
			_resident_tw.kill()
		is_resident_card_open = false
		if resident_card != null:
			resident_card.visible = false


func _resolve_active_resident() -> ValleyResidentActor:
	if scene_loader == null or scene_loader.resident_actors.is_empty():
		inspected_resident_actor = null
		if scene_loader != null and scene_loader.character_registry != null and not selected_resident_id.is_empty():
			if not scene_loader.character_registry.has_character(selected_resident_id):
				selected_resident_id = _default_world_resident_id()
		return null
	if (
		inspected_resident_actor != null
		and is_instance_valid(inspected_resident_actor)
		and not inspected_resident_actor.is_queued_for_deletion()
		and scene_loader.resident_actors.has(inspected_resident_actor)
		and (selected_resident_id.is_empty() or inspected_resident_actor.char_id == selected_resident_id)
	):
		selected_resident_id = inspected_resident_actor.char_id
		return inspected_resident_actor
	var matched := _find_live_resident_by_cid(selected_resident_id)
	if matched != null:
		inspected_resident_actor = matched
		return matched
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and not act.is_queued_for_deletion():
			selected_resident_id = act.char_id
			inspected_resident_actor = act
			return act
	inspected_resident_actor = null
	return null


func set_companion_dragging(active: bool) -> void:
	var act := _resolve_active_resident()
	pet_presenter.set_dragging(active, act if active else null)


func set_companion_crying(active: bool) -> void:
	var act := _resolve_active_resident()
	pet_presenter.set_crying(active, act if active else null)


func _refresh_resident_card_contents() -> void:
	if scene_loader == null:
		return
	var reg := scene_loader.character_registry
	btn_res_maker.visible = not scene_loader.current_scene_path.begins_with("guest://")
	var act := _resolve_active_resident()
	if _res_foot_hbox != null:
		_res_foot_hbox.visible = (active_res_tab == 0 or active_res_tab == 2)
	btn_res_dress.visible = btn_res_maker.visible and act != null and act.char_id.begins_with("oc_") and act.character_spec.has("appearance")
	for key in [btn_res_chat, btn_res_seat]:
		key.disabled = act == null
		key.custom_minimum_size.x = 80 if btn_res_dress.visible else 128
	if act != null:
		res_portrait_rect.texture = UI.get_character_face_icon(reg, act.char_id)
		res_name_lbl.text = _char_display_name(act.char_id)
		res_state_lbl.text = _resident_activity_phrase(act)
		btn_res_seat.display_label = "起身" if act.is_seated_or_seating() else "小坐"
		btn_res_seat.queue_redraw()
	else:
		var fallback_cid := selected_resident_id if not selected_resident_id.is_empty() else _default_world_resident_id()
		res_portrait_rect.texture = UI.get_character_face_icon(reg, fallback_cid)
		res_name_lbl.text = _char_display_name(fallback_cid)
		res_state_lbl.text = "这里还没有伙伴"
		btn_res_seat.display_label = "小坐"

	var rt: ValleyGameplayRuntime = _get_runtime()
	var target_cid := act.char_id if act != null else (selected_resident_id if not selected_resident_id.is_empty() else _default_world_resident_id())

	# Tab 0: 手帐 (本角色 / 全岛 / 收藏；零情绪猜测语)
	if res_diary_vbox != null:
		refresh_journal_from_session(false)
		if btn_journal_res != null and btn_journal_island != null and btn_journal_fav != null:
			btn_journal_res.modulate = Color.WHITE if res_journal_scope == "resident" else Color(0.82, 0.82, 0.80, 0.92)
			btn_journal_island.modulate = Color.WHITE if res_journal_scope == "island" else Color(0.82, 0.82, 0.80, 0.92)
			btn_journal_fav.modulate = Color.WHITE if res_journal_scope == "favorites" else Color(0.82, 0.82, 0.80, 0.92)
		for c in res_diary_vbox.get_children():
			res_diary_vbox.remove_child(c)
			c.queue_free()
		var visible_entries: Array[Dictionary] = _query_journal_entries_scoped(target_cid)
		if visible_entries.is_empty():
			res_diary_vbox.add_child(UI.make_label("还没有记录", UI.COL_LIGHT_DIM, 12))
		var start_i := maxi(0, visible_entries.size() - 6)
		var first_row := true
		for i in range(visible_entries.size() - 1, start_i - 1, -1):
			if not first_row:
				var dr := Views.PixelDottedRule.new(Color(0.84, 0.81, 0.74, 0.65))
				dr.custom_minimum_size = Vector2(0, 2)
				res_diary_vbox.add_child(dr)
			first_row = false

			var item: Dictionary = visible_entries[i]
			var ic_id := String(item.get("icon", "leaf"))
			var when_s := _format_journal_time_badge(item, i == visible_entries.size() - 1)
			var who_zh := _char_display_name(String(item.get("char_id", "")))
			var text_s := String(item.get("summary", item.get("text", "")))
			var det_d: Dictionary = item.get("detail", {}) as Dictionary if item.get("detail", null) is Dictionary else {}
			if det_d.get("resident_notes", null) is Dictionary:
				var rn_map: Dictionary = det_d["resident_notes"]
				for rn_cid in rn_map.keys():
					var rn_raw: Variant = rn_map[rn_cid]
					var rn_txt: String = String((rn_raw as Dictionary).get("note", "")).strip_edges() if rn_raw is Dictionary else String(rn_raw).strip_edges()
					if not rn_txt.is_empty():
						text_s += "（%s注：%s）" % [_char_display_name(String(rn_cid)), rn_txt]
						break
			var entry_id := String(item.get("entry_id", ""))
			var is_fav := bool(item.get("favorite", item.get("favorited", false)))

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			row.alignment = BoxContainer.ALIGNMENT_CENTER

			var badge := Views.DiaryEventBadge.new(ic_id)
			row.add_child(badge)

			var msg_lbl := UI.make_label("%s · %s" % [who_zh, text_s], UI.COL_LIGHT_TEXT, 12)
			msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			msg_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(msg_lbl)

			if not entry_id.is_empty():
				var fav_btn := Button.new()
				fav_btn.flat = true
				fav_btn.focus_mode = Control.FOCUS_NONE
				fav_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				fav_btn.custom_minimum_size = Vector2(16, 16)
				fav_btn.icon = UI.get_icon("star", UI.COL_CORAL if is_fav else UI.COL_LIGHT_DIM, 12)
				var cap_eid := entry_id
				var cap_next_fav := not is_fav
				fav_btn.pressed.connect(func() -> void:
					var jl = _get_journal_ledger()
					if jl != null and jl.has_method("set_favorite"):
						jl.set_favorite(cap_eid, cap_next_fav)
						_refresh_resident_card_contents()
				)
				row.add_child(fav_btn)

			var w_lbl := UI.make_label(when_s, UI.COL_LIGHT_DIM, 12)
			row.add_child(w_lbl)
			res_diary_vbox.add_child(row)

	# Tab 1: 私聊 (真实 PrivateChatStore，离线如实提示，绝不编造)
	_refresh_resident_chat_tab(target_cid, rt)

	# Tab 2: 同住 (0-2 枚舒适度小图标 + 非破坏性邀请)
	_refresh_resident_cohab_tab(act, target_cid, rt, reg)

	# Tab 3: 口袋 (真实 3D 缩略图 + 送礼 / 借用 / 展示)
	_refresh_resident_bag_tab(act)


func _query_journal_entries_scoped(target_cid: String) -> Array[Dictionary]:
	var jl = _get_journal_ledger()
	if jl != null:
		if res_journal_scope == "favorites" and jl.has_method("query_favorites"):
			return jl.query_favorites("", 24)
		if res_journal_scope == "island":
			return jl.query_entries("", 24)
		return jl.query_entries(target_cid, 24)
	return diary_entries.duplicate(true)


func _refresh_resident_chat_tab(target_cid: String, rt: ValleyGameplayRuntime) -> void:
	if res_chat_vbox == null or res_chat_status_lbl == null:
		return
	var online: bool = rt != null and rt.is_agent_online(target_cid)
	res_chat_status_lbl.text = "%s · 在线" % _char_display_name(target_cid) if online else "%s · 当前离线" % _char_display_name(target_cid)
	if active_res_tab == 1 and rt != null and rt.private_chat != null:
		rt.private_chat.mark_read(target_cid, "player")
	for c in res_chat_vbox.get_children():
		res_chat_vbox.remove_child(c)
		c.queue_free()
	var history: Array[Dictionary] = rt.private_chat.get_history(target_cid, 24) if (rt != null and rt.private_chat != null) else []
	if history.is_empty():
		var empty_s: String = "还没有私聊消息" if online else "对方当前离线，留言会保留"
		res_chat_vbox.add_child(UI.make_label(empty_s, UI.COL_LIGHT_DIM, 12))
		return
	for msg in history:
		var sender: String = String(msg.get("sender", ""))
		var txt: String = String(msg.get("text", "")).strip_edges()
		if txt.is_empty():
			continue
		var who_s: String = "我" if sender == "player" else _char_display_name(target_cid)
		var lb := UI.make_label("%s：%s" % [who_s, txt], UI.COL_LIGHT_TEXT if sender != "player" else UI.COL_LIGHT_DIM, 12)
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		res_chat_vbox.add_child(lb)


func _on_send_private_chat() -> void:
	if res_chat_input == null:
		return
	if _is_guest_scene_active():
		show_toast("做客参观中暂不支持私聊")
		return
	var txt: String = res_chat_input.text.strip_edges()
	if txt.is_empty():
		return
	var act := _resolve_active_resident()
	var target_cid: String = act.char_id if act != null else (selected_resident_id if not selected_resident_id.is_empty() else _default_world_resident_id())
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null:
		return
	var res: Dictionary = rt.push_player_private_chat(target_cid, txt)
	if bool(res.get("ok", false)):
		res_chat_input.text = ""
		UI.play_sfx("press", self)
		if act != null and rt.is_agent_online(target_cid):
			pet_presenter.wait_for_reply(act)
		elif pet_presenter.actor == act:
			pet_presenter.cancel_conversation()
		_refresh_resident_card_contents()
		sync_top_bar()


func _refresh_resident_cohab_tab(act: ValleyResidentActor, target_cid: String, rt: ValleyGameplayRuntime, reg: ValleyCharacterRegistry) -> void:
	if res_comfort_hbox != null:
		for c in res_comfort_hbox.get_children():
			res_comfort_hbox.remove_child(c)
			c.queue_free()
		var icons: Array[Dictionary] = rt.resident_needs.get_comfort_icons(target_cid) if (rt != null and rt.resident_needs != null) else []
		for ci in icons.slice(0, 2):
			var ic_key: String = String(ci.get("kind", ci.get("icon", "sparkle"))).to_lower()
			var icon_name: String = "sparkle"
			if "sleep" in ic_key or "tired" in ic_key:
				icon_name = "sleep"
			elif "hung" in ic_key or "food" in ic_key:
				icon_name = "hunger"
			elif "cold" in ic_key or "hot" in ic_key:
				icon_name = "cold"
			elif "wet" in ic_key:
				icon_name = "water"
			elif "cramp" in ic_key:
				icon_name = "users"
			var chip := HBoxContainer.new()
			chip.add_theme_constant_override("separation", 3)
			var tr := TextureRect.new()
			tr.custom_minimum_size = Vector2(12, 12)
			tr.texture = UI.get_icon(icon_name, UI.COL_LIGHT_TEXT, 12)
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			chip.add_child(tr)
			chip.add_child(UI.make_label(String(ci.get("tip", ci.get("label", ""))), UI.COL_LIGHT_DIM, 12))
			res_comfort_hbox.add_child(chip)
		# Stage 8 Pillar 2: Subtle icon-only wish badges (max 2, zero quest checkboxes or meters)
		if rt != null and rt.get("wishes") != null and rt.wishes.has_method("get_active_wishes"):
			var active_ws: Array[Dictionary] = rt.wishes.get_active_wishes(target_cid)
			for w_it in active_ws.slice(0, 2):
				var w_ic := String(w_it.get("icon_id", "sparkle"))
				var w_tone := String(w_it.get("tone", "serene"))
				var w_pill := PanelContainer.new()
				w_pill.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				var w_bd := Color("#7A5A43") if w_tone == "warm" else Color("#636E5B")
				w_pill.add_theme_stylebox_override(
					"panel",
					UI.make_pixel_tile_style(Color("#FFFDF7"), w_bd, Color("#FFFFFF"), 3)
				)
				var w_tr := TextureRect.new()
				w_tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				w_tr.custom_minimum_size = Vector2(12, 12)
				w_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				w_tr.texture = UI.get_icon(w_ic, Color("#C8842E") if w_tone == "warm" else Color("#5E8266"), 12)
				w_pill.add_child(w_tr)
				res_comfort_hbox.add_child(w_pill)

	var present: Array[String] = []
	for other in scene_loader.resident_actors:
		if is_instance_valid(other):
			present.append(other.char_id)
	if _listed_friends != present or res_friends_vbox.get_child_count() == 0:
		_listed_friends = present
		for c in res_friends_vbox.get_children():
			res_friends_vbox.remove_child(c)
			c.queue_free()
		if present.is_empty():
			res_friends_vbox.add_child(UI.make_label("岛上还没有在场伙伴", UI.COL_LIGHT_DIM, 12))
		for cid in present:
			var row := _resident_choice(true)
			var detail := UI.make_label("", UI.COL_LIGHT_DIM)
			detail.name = "Activity"
			detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			detail.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(detail)
			detail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			detail.offset_right = -32
			detail.offset_left = 110
			var marker := TextureRect.new()
			marker.name = "Marker"
			marker.texture = UI.get_icon("pin", UI.COL_LIGHT_TEXT, 12)
			marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(marker)
			marker.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
			marker.position.x -= 10
			var cap_c := cid
			row.pressed.connect(func() -> void:
				if rt != null and rt.household != null:
					rt.household.set_follow_resident(cap_c)
				_focus_resident(cap_c)
			)
			res_friends_vbox.add_child(row)
	var index := 0
	for other in scene_loader.resident_actors:
		if not is_instance_valid(other):
			continue
		if index < res_friends_vbox.get_child_count():
			var row := res_friends_vbox.get_child(index) as Button
			_update_choice(row, other.char_id, true)
			row.get_node("Activity").text = _resident_activity_phrase(other)
			row.get_node("Marker").texture = UI.get_icon("check" if other == act else "pin", UI.COL_LIGHT_TEXT, 12)
		index += 1

	# 当前同住伙伴快捷操作条（镜头跟随 / 切去所在处 / 暂离小岛，同时保留上方整行按钮点击聚焦）
	if res_cohab_actions_hbox != null:
		for c in res_cohab_actions_hbox.get_children():
			res_cohab_actions_hbox.remove_child(c)
			c.queue_free()
		var ws_co = game.get("world_session") if game != null else null
		if act != null and not _is_guest_scene_active():
			var follow_cid: String = act.char_id
			var flw_btn := _make_bag_action_btn("跟随 %s" % _char_display_name(follow_cid).left(4), func() -> void:
				if rt != null and rt.household != null:
					rt.household.set_follow_resident(follow_cid)
				if game != null:
					game.set("cam_soft_follow_enabled", true)
				_focus_resident(follow_cid)
				show_toast("镜头已跟随 %s" % _char_display_name(follow_cid))
			)
			flw_btn.custom_minimum_size = Vector2(78, 26)
			res_cohab_actions_hbox.add_child(flw_btn)
			var all_hh: Array[String] = rt.household.get_residents_on_island() if (rt != null and rt.household != null) else []
			if all_hh.size() > 1 and rt.household.has_resident(follow_cid):
				var dep_btn := _make_bag_action_btn("暂离", _depart_resident_cleanly.bind(follow_cid))
				dep_btn.custom_minimum_size = Vector2(52, 26)
				res_cohab_actions_hbox.add_child(dep_btn)
		if rt != null and rt.household != null and ws_co != null and not _is_guest_scene_active():
			var cur_sp: String = scene_loader.current_scene_path if scene_loader != null else ""
			for hh_cid in rt.household.get_residents_on_island():
				if present.has(hh_cid):
					continue
				var where_sp: String = String(ws_co.get_resident_scene(hh_cid)) if ws_co.has_method("get_resident_scene") else ""
				if not where_sp.is_empty() and where_sp != cur_sp:
					var cap_sp: String = where_sp
					var cap_hc: String = hh_cid
					var go_btn := _make_bag_action_btn("去找 %s" % _char_display_name(cap_hc).left(4), func() -> void:
						if game != null and game.has_method("load_scene_by_path"):
							selected_resident_id = cap_hc
							set_resident_card_open(false)
							if bool(game.call("load_scene_by_path", cap_sp)):
								_focus_resident(cap_hc)
					)
					go_btn.custom_minimum_size = Vector2(82, 26)
					res_cohab_actions_hbox.add_child(go_btn)

	# 非破坏性邀请同住（绝不静默删旧居民！）
	if res_roster_grid == null or reg == null:
		return
	var uninvited: Array[String] = []
	for cid in reg.list_character_ids():
		var already_on: bool = present.has(cid) or (rt != null and rt.household != null and rt.household.has_resident(cid))
		if not already_on:
			uninvited.append(cid)
	if _listed_roster != uninvited:
		_listed_roster = uninvited
		for c in res_roster_grid.get_children():
			res_roster_grid.remove_child(c)
			c.queue_free()
		for ucid in uninvited:
			var inv_btn := _make_bag_action_btn("邀请 " + _char_display_name(ucid), _invite_resident_non_destructively.bind(ucid))
			inv_btn.custom_minimum_size = Vector2(114, 24 if is_compact_companion else 30)
			res_roster_grid.add_child(inv_btn)


func _find_safe_invite_spawn_pos(base_pos: Vector3) -> Vector3:
	var ng = game.get("nav_graph") if game != null else null
	var existing_cnt: int = scene_loader.resident_actors.size() if scene_loader != null else 0
	var fb_ang: float = float(existing_cnt) * 1.15
	var fallback_p: Vector3 = (Vector3(0.0, 0.0, 1.8) + Vector3(cos(fb_ang) * 0.95, 0.0, sin(fb_ang) * 0.95)) if (scene_loader != null and scene_loader.is_indoor_scene) else (base_pos + Vector3(cos(fb_ang) * 1.35, 0.0, sin(fb_ang) * 1.35))
	var angles: Array[float] = [0.0, 0.78, -0.78, 1.57, -1.57, 2.35, -2.35, 3.14]
	var radii: Array[float] = [1.25, 1.75, 2.25, 2.85]
	for rad in radii:
		for ang in angles:
			var cand: Vector3 = base_pos + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
			if ng != null and bool(ng.get("is_baked")) and ng.has_method("find_nearest_walkable_index"):
				var w_idx: int = int(ng.call("find_nearest_walkable_index", cand, 1.25))
				if w_idx < 0:
					continue
				cand = ng.call("index_to_world", w_idx) as Vector3
				if cand.distance_to(base_pos) < 0.80 or cand.distance_to(base_pos) > 3.45:
					continue
			var clear_ok: bool = true
			if scene_loader != null:
				for rec in scene_loader.spawned_records:
					var rn: Variant = rec.get("node", null)
					if rn is Node3D and is_instance_valid(rn):
						var rp: Vector3 = (rn as Node3D).global_position
						if Vector2(cand.x - rp.x, cand.z - rp.z).length() < 0.68:
							clear_ok = false
							break
				if clear_ok:
					for act_o in scene_loader.resident_actors:
						if is_instance_valid(act_o):
							var ap: Vector3 = act_o.global_position
							if Vector2(cand.x - ap.x, cand.z - ap.z).length() < 0.65:
								clear_ok = false
								break
			if clear_ok:
				return cand
	return fallback_p


func _invite_resident_non_destructively(want_cid: String) -> void:
	if scene_loader == null or game == null or _is_guest_scene_active():
		return
	if scene_loader.character_registry != null and not scene_loader.character_registry.has_character(want_cid):
		show_toast("找不到这位伙伴")
		return
	var rt: ValleyGameplayRuntime = _get_runtime()
	var ws = game.get("world_session")
	if rt != null and rt.household != null and not rt.household.has_resident(want_cid):
		var day_s: int = int(ws.world_clock.day_serial) if (ws != null and ws.world_clock != null) else 1
		var inv_res: Dictionary = rt.household.invite_resident(
			want_cid,
			scene_loader.current_scene_path,
			day_s,
			"player",
			ws,
			scene_loader,
			float(ws.solar_hour) if ws != null else 10.5,
			rt.economy,
			scene_loader.character_registry
		)
		if not bool(inv_res.get("ok", false)):
			show_toast("暂时无法邀请")
			return
	var cur_act := _resolve_active_resident()
	var base_pos := cur_act.last_stand_pos if cur_act != null else Vector3(0.0, 0.0, 1.0)
	var spawn_pos := _find_safe_invite_spawn_pos(base_pos)
	var res := scene_loader.spawn_or_replace_resident(want_cid, spawn_pos, float(game.get("cam_pitch_deg")), float(game.get("cam_yaw_deg")), "")
	if bool(res.get("ok", false)):
		if rt != null and rt.economy != null:
			rt.economy.ensure_wallet(want_cid)
		if rt != null and rt.resident_needs != null:
			rt.resident_needs.ensure_resident(want_cid)
		if ws != null:
			ws.transfer(want_cid, scene_loader.current_scene_path)
		UI.play_sfx("success", self)
		show_toast("已邀请 %s 同住" % _char_display_name(want_cid))
		_portrait_strip_sig = ""
		_listed_roster = []
		sync_top_bar()
		_refresh_resident_card_contents()


func _depart_resident_cleanly(target_cid: String) -> void:
	if scene_loader == null or game == null or _is_guest_scene_active():
		return
	var rt: ValleyGameplayRuntime = _get_runtime()
	var ws = game.get("world_session")
	if rt == null or rt.household == null:
		return
	var rem_res: Dictionary = rt.household.remove_resident(
		target_cid,
		false,
		ws,
		scene_loader,
		float(ws.solar_hour) if ws != null else 10.5,
		ws.item_ledger if ws != null else null,
		rt.economy,
		rt.shared_activity,
		"player"
	)
	if not bool(rem_res.get("ok", false)):
		show_toast("至少需要留下一位伙伴")
		return
	var live_act := _find_live_resident_by_cid(target_cid)
	if live_act != null and is_instance_valid(live_act):
		if scene_loader.has_method("release_seat_for"):
			scene_loader.release_seat_for(live_act)
		scene_loader.resident_actors.erase(live_act)
		live_act.queue_free()
	var next_cid: String = String(rem_res.get("follow_resident_id", ""))
	if not next_cid.is_empty():
		selected_resident_id = next_cid
	inspected_resident_actor = _find_live_resident_by_cid(selected_resident_id)
	_portrait_strip_sig = ""
	_listed_friends = []
	_listed_roster = []
	UI.play_sfx("tab", self)
	show_toast("%s 暂时离开去旅行了" % _char_display_name(target_cid))
	sync_top_bar()
	_refresh_resident_card_contents()


func _get_item_ledger():
	if game == null:
		return null
	var ws: Variant = game.get("world_session")
	if ws != null and ws.get("item_ledger") != null:
		return ws.get("item_ledger")
	return null


func _format_item_summary_label(item: Dictionary) -> String:
	var title_s := String(item.get("title", "物品"))
	if String(item.get("kind", "")) == "book":
		var st: Dictionary = item.get("state", {}) if item.get("state", null) is Dictionary else {}
		var pct := int(roundf(clampf(float(st.get("reading_progress", 0.0)), 0.0, 1.0) * 100.0))
		return "%s · %d%%" % [title_s, pct]
	return title_s


func _make_bag_action_btn(label_s: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.text = label_s
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(60, 30)
	for st in ["normal", "hover", "pressed"]:
		var style := UI.make_pixel_tile_style(UI.COL_LIGHT_KEY, UI.COL_LIGHT_LCD_RULE if st == "normal" else UI.COL_INK, UI.COL_LIGHT_KEY_HI, 4)
		style.content_margin_left = 8
		style.content_margin_right = 8
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		btn.add_theme_stylebox_override(st, style)
		btn.add_theme_color_override("font_color" if st == "normal" else "font_" + st + "_color", UI.COL_LIGHT_TEXT)
	btn.pressed.connect(cb)
	return btn


func _commit_hud_item_op(op: Callable) -> Dictionary:
	if game == null:
		return op.call()
	var ws: Variant = game.get("world_session")
	var res: Dictionary = {}
	if ws != null and ws.has_method("commit_item_op"):
		res = ws.call("commit_item_op", scene_loader, float(game.get("solar_hour")), op)
	else:
		res = op.call()
	if bool(res.get("ok", false)) and game.get("autonomy_director") != null:
		var dir_n: Node = game.get("autonomy_director") as Node
		if dir_n.has_method("notify_item_state_changed"):
			dir_n.call("notify_item_state_changed")
	return res


func _refresh_resident_bag_tab(act: ValleyResidentActor) -> void:
	if res_bag_vbox == null:
		return
	for c in res_bag_vbox.get_children():
		res_bag_vbox.remove_child(c)
		c.queue_free()
	var ledger = _get_item_ledger()
	if ledger == null or scene_loader == null or _is_guest_scene_active():
		res_bag_vbox.add_child(UI.make_label("这里没有可查看的物品", UI.COL_LIGHT_DIM, 12))
		return

	var holder_cid := act.char_id if act != null else _default_world_resident_id()
	var held_item: Dictionary = ledger.get_held_item_for(holder_cid)
	var bag_items: Array[Dictionary] = ledger.get_backpack_items_for(holder_cid)
	var room_items: Array[Dictionary] = ledger.get_surface_items_in_scene(scene_loader.current_scene_path)
	var stats: Dictionary = ledger.get_backpack_occupancy_stats(holder_cid)

	var open_grid_btn := UI.PocketKeyButton.new(
		"folder",
		"打开随身口袋",
		false,
		"mint",
		Vector2(244, 30),
		false,
		"打开随身口袋 (%d/%d)" % [int(stats.get("used_slots", 0)), int(stats.get("total_slots", 20))]
	)
	open_grid_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open_grid_btn.pressed.connect(func() -> void:
		open_modal("backpack")
	)
	res_bag_vbox.add_child(open_grid_btn)

	if held_item.is_empty() and bag_items.is_empty() and room_items.is_empty():
		res_bag_vbox.add_child(UI.make_label("随身与桌上都是空的", UI.COL_LIGHT_DIM, 12))
		return

	if not held_item.is_empty():
		res_bag_vbox.add_child(UI.make_label("手里拿着", UI.COL_LIGHT_DIM, 12))
		var h_row := HBoxContainer.new()
		h_row.add_theme_constant_override("separation", 4)
		h_row.alignment = BoxContainer.ALIGNMENT_CENTER
		var h_lbl := UI.make_label(_format_item_summary_label(held_item), UI.COL_LIGHT_TEXT, 12)
		h_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		h_row.add_child(h_lbl)
		var cap_hid := String(held_item["item_id"])
		var cap_hblk := String(held_item.get("block_id", "prop_book_stack"))
		h_row.add_child(_make_bag_action_btn("收包", func() -> void:
			var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
				return ledger.stow_held_item(scene_loader, holder_cid, cap_hid)
			)
			if not bool(r.get("ok", false)):
				show_toast("暂时无法收包")
			_refresh_resident_card_contents()
		))
		if act != null:
			h_row.add_child(_make_bag_action_btn("放下", func() -> void:
				var spot: Dictionary = ledger.find_available_surface_spot(scene_loader, cap_hblk)
				if spot.is_empty():
					show_toast("附近没有空桌面")
					return
				var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
					return ledger.place_item_on_surface(scene_loader, holder_cid, cap_hid, spot)
				)
				if not bool(r.get("ok", false)):
					show_toast("此处已被占用")
				_refresh_resident_card_contents()
			))
		res_bag_vbox.add_child(h_row)

	if not bag_items.is_empty():
		res_bag_vbox.add_child(UI.make_label("随身口袋", UI.COL_LIGHT_DIM, 12))
		var baker: UgcThumbnailBaker = workbench.thumb_baker if (workbench != null and workbench.get("thumb_baker") != null) else null
		var rt_bag: ValleyGameplayRuntime = _get_runtime()
		for bi in bag_items:
			var b_row := HBoxContainer.new()
			b_row.add_theme_constant_override("separation", 4)
			b_row.alignment = BoxContainer.ALIGNMENT_CENTER
			var art := BackpackGridView.ItemArtPreview.new(Vector2(28, 28))
			art.set_item(bi, baker)
			b_row.add_child(art)
			var b_lbl := UI.make_label(_format_item_summary_label(bi), UI.COL_LIGHT_TEXT, 12)
			b_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			b_row.add_child(b_lbl)
			var cap_bid := String(bi["item_id"])
			b_row.add_child(_make_bag_action_btn("拿出", func() -> void:
				var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
					return ledger.take_from_backpack(scene_loader, holder_cid, cap_bid)
				)
				if not bool(r.get("ok", false)):
					show_toast("暂时无法拿出")
				_refresh_resident_card_contents()
			))
			var gift_target: String = _find_other_resident_id(holder_cid)
			if not gift_target.is_empty() and rt_bag != null:
				b_row.add_child(_make_bag_action_btn("送礼", func() -> void:
					var gr: Dictionary = rt_bag.gift_or_show_item_to_resident(holder_cid, gift_target, cap_bid, "give")
					show_toast("已送礼" if bool(gr.get("ok", false)) else "暂时无法送礼")
					_refresh_resident_card_contents()
				))
				b_row.add_child(_make_bag_action_btn("借用", func() -> void:
					var br: Dictionary = rt_bag.gift_or_show_item_to_resident(holder_cid, gift_target, cap_bid, "borrow")
					show_toast("已借出" if bool(br.get("ok", false)) else "暂时无法借用")
					_refresh_resident_card_contents()
				))
				b_row.add_child(_make_bag_action_btn("展示", func() -> void:
					var sr: Dictionary = rt_bag.gift_or_show_item_to_resident(holder_cid, gift_target, cap_bid, "show")
					show_toast("已展示" if bool(sr.get("ok", false)) else "暂时无法展示")
					_refresh_resident_card_contents()
				))
			res_bag_vbox.add_child(b_row)

	if not room_items.is_empty():
		res_bag_vbox.add_child(UI.make_label("当前房间桌面", UI.COL_LIGHT_DIM, 12))
		for ri in room_items:
			var r_row := HBoxContainer.new()
			r_row.add_theme_constant_override("separation", 4)
			r_row.alignment = BoxContainer.ALIGNMENT_CENTER
			var r_lbl := UI.make_label(_format_item_summary_label(ri), UI.COL_LIGHT_TEXT, 12)
			r_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			r_row.add_child(r_lbl)
			if act != null:
				var cap_rid := String(ri["item_id"])
				r_row.add_child(_make_bag_action_btn("拿起", func() -> void:
					var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
						return ledger.pickup_item(scene_loader, holder_cid, cap_rid, true)
					)
					if not bool(r.get("ok", false)):
						show_toast("暂时无法拿起")
					_refresh_resident_card_contents()
				))
			res_bag_vbox.add_child(r_row)


func _resident_choice(in_room: bool) -> Button:
	var key := Button.new()
	key.focus_mode = Control.FOCUS_NONE
	key.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	key.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	key.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	key.custom_minimum_size = Vector2(240, 38) if in_room else Vector2(56, 62)
	key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key.add_theme_constant_override("icon_max_width", 28 if in_room else 38)
	if in_room:
		key.alignment = HORIZONTAL_ALIGNMENT_LEFT
		key.add_theme_constant_override("h_separation", 8)
	else:
		key.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	return key


func _update_choice(key: Button, cid: String, in_room: bool) -> void:
	var selected := cid == selected_resident_id
	key.text = _char_display_name(cid)
	key.tooltip_text = ("定位" if in_room else "切换到") + key.text
	key.icon = UI.get_character_face_icon(scene_loader.character_registry, cid)
	var fill := Color("d7ebce") if selected else UI.COL_LIGHT_KEY
	var outline := Color("4e7859") if selected else UI.COL_LIGHT_LCD_RULE
	for state in ["normal", "hover", "pressed"]:
		var edge := outline if state == "normal" else UI.COL_INK
		var style := UI.make_pixel_tile_style(fill, edge, UI.COL_LIGHT_KEY_HI, 4)
		if in_room:
			style.content_margin_left = 8
			style.content_margin_right = 126
		key.add_theme_stylebox_override(state, style)
		key.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color", UI.COL_LIGHT_TEXT)


func _focus_resident(cid: String) -> void:
	for actor in scene_loader.resident_actors:
		if is_instance_valid(actor) and actor.char_id == cid:
			selected_resident_id = cid
			inspected_resident_actor = actor
			_pan_camera_safely_toward(actor.global_position)
			sync_top_bar()
			break
	_refresh_resident_card_contents()


func _summon_or_switch_character(want_cid: String) -> void:
	if scene_loader == null or game == null:
		return
	var cur_act := _resolve_active_resident()
	var pos := cur_act.last_stand_pos if cur_act != null else Vector3(0.0, 0.0, 0.8)
	var rep_id := cur_act.char_id if (cur_act != null and not _is_guest_scene_active()) else ""
	if rep_id.is_empty() and cur_act != null:
		var off_idx := maxi(1, scene_loader.resident_actors.size())
		pos = cur_act.last_stand_pos + Vector3(0.92 * (1.0 if off_idx % 2 == 1 else -1.0), 0.0, 0.25)
	for a in scene_loader.resident_actors:
		if is_instance_valid(a) and a.char_id == want_cid:
			_focus_resident(want_cid)
			return
	var res := scene_loader.spawn_or_replace_resident(
		want_cid, pos, float(game.get("cam_pitch_deg")), float(game.get("cam_yaw_deg")), rep_id
	)
	if not res.get("ok", false):
		res_state_lbl.text = "暂时无法切换伙伴"
		return
	if not rep_id.is_empty() and is_instance_valid(cur_act):
		cur_act.clear_pixel_bubble()
		if game != null and game.has_method("replace_command_resident_id"):
			game.call("replace_command_resident_id", rep_id, want_cid)
	if _is_formal_world() and not _is_guest_scene_active() and game != null:
		var ws_sw: Variant = game.get("world_session")
		if ws_sw != null:
			if not rep_id.is_empty() and rep_id != want_cid:
				ws_sw.call("remove_resident_everywhere", rep_id)
				if ws_sw.get("item_ledger") != null:
					ws_sw.get("item_ledger").call("rename_holder", rep_id, want_cid)
				if ws_sw.get("journal_ledger") != null:
					ws_sw.get("journal_ledger").call("rename_resident", rep_id, want_cid)
			ws_sw.call("transfer", want_cid, scene_loader.current_scene_path)
	_focus_resident(want_cid)


func _on_resident_chat_pressed() -> void:
	var act := _resolve_active_resident()
	if act == null:
		return
	if act.state == ValleyResidentActor.State.STANDING:
		act.trigger_greet_hop()
		act.show_pixel_bubble("heart", "", 3.2)
	else:
		act.react_to_light_touch()
	_refresh_resident_card_contents()


func _did_resident_acquire_seat(act: ValleyResidentActor, interact_res: Variant) -> bool:
	if act == null or not is_instance_valid(act):
		return false
	if interact_res is Dictionary:
		if not bool((interact_res as Dictionary).get("ok", false)):
			return false
	if act.is_seated_or_seating():
		return true
	if act.state == ValleyResidentActor.State.WALKING and act.active_nav_meta.has("reserved_socket"):
		return true
	return false


func _find_other_resident_id(exclude_cid: String) -> String:
	if scene_loader != null:
		for a in scene_loader.resident_actors:
			if is_instance_valid(a) and a.char_id.to_lower() != exclude_cid.to_lower():
				return a.char_id
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt != null and rt.household != null:
		for c in rt.household.get_residents_on_island():
			if c.to_lower() != exclude_cid.to_lower():
				return c
	return ""


func _on_resident_seat_pressed() -> void:
	var act := _resolve_active_resident()
	if act == null or scene_loader == null:
		return
	var dir_node: Node = game.get("autonomy_director") as Node if game != null else null
	var was_sitting := act.is_seated_or_seating()
	var cmd_verb := "stand" if was_sitting else "sit"
	var res_d: Dictionary = {}
	if dir_node != null and dir_node.has_method("execute_player_command"):
		res_d = dir_node.call("execute_player_command", act.char_id, {"verb": cmd_verb, "meta": {"instant": false}}, "replace", "player")
	if not bool(res_d.get("ok", false)):
		act.show_pixel_bubble("question", "", 2.0)
		show_toast(String(res_d.get("reason_zh", "附近没有空座")))
	_refresh_resident_card_contents()


func _get_journal_ledger():
	if game != null:
		var ws: Variant = game.get("world_session")
		if ws != null and ws.get("journal_ledger") != null:
			return ws.get("journal_ledger")
	return null


func _query_journal_entries(char_id: String = "") -> Array[Dictionary]:
	var jl = _get_journal_ledger()
	if jl != null:
		return jl.query_entries(char_id, 24)
	return diary_entries.duplicate(true)


func _format_journal_time_badge(item: Dictionary, is_latest: bool) -> String:
	var hr: float = float(item.get("solar_hour", -1.0))
	if hr >= 0.0:
		var tot_m: int = int(roundf(hr * 60.0)) % (24 * 60)
		return "%02d:%02d" % [tot_m / 60, tot_m % 60]
	return "刚刚" if is_latest else String(item.get("when", "片刻前"))


func refresh_journal_from_session(update_card: bool = true) -> void:
	var jl = _get_journal_ledger()
	if jl != null:
		var all_entries: Array[Dictionary] = jl.query_entries("", 64)
		diary_entries.clear()
		for e in all_entries:
			var row: Dictionary = e.duplicate(true)
			row["who"] = _char_display_name(String(e.get("char_id", "")))
			row["text"] = String(e.get("summary", ""))
			diary_entries.append(row)
	if update_card and is_resident_card_open:
		_refresh_resident_card_contents()


func _record_hud_journal_fact(fact: Dictionary) -> void:
	if _is_guest_scene_active() or game == null:
		return
	var ws: Variant = game.get("world_session")
	if ws != null and ws.has_method("record_journal_fact"):
		var f_use := fact.duplicate(true)
		f_use["solar_hour"] = float(game.get("solar_hour"))
		ws.call("record_journal_fact", f_use)
		refresh_journal_from_session(false)


func _append_diary(icon_id: String, who_zh: String, action_zh: String) -> void:
	for idx in range(diary_entries.size()):
		if String(diary_entries[idx].get("when", "")) == "刚刚":
			diary_entries[idx]["when"] = "片刻前"
	diary_entries.append({"icon": icon_id, "when": "刚刚", "who": who_zh, "text": action_zh})
	if diary_entries.size() > 24:
		diary_entries.pop_front()


func _on_autonomous_activity_started(_cid: String, _role_s: String, _uid_s: String, _sum_s: String) -> void:
	# 手帐完全由 world_session.journal_ledger 接收的真实 activity_lifecycle_event 驱动，不再按角色类别套固定文案。
	refresh_journal_from_session(true)


func _on_social_encounter_triggered(_ca: String, _cb: String, _sum_s: String) -> void:
	refresh_journal_from_session(true)


# =============================================================================
# 3. 模态弹窗：建筑测绘级平面户型图 & 对称三卡满幅串门车票（右侧票槽常驻可见）
# =============================================================================
func _build_modals() -> void:
	modal_backdrop = ColorRect.new()
	modal_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_backdrop.color = UI.COL_BACKDROP
	modal_backdrop.visible = false
	modal_backdrop.gui_input.connect(func(ev: InputEvent) -> void:
		if active_modal == "maker":
			return # 画笔拖出面板或点空白处时保留草稿。
		if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			open_modal("")
	)
	add_child(modal_backdrop)
	studio = Studio.new()
	studio.canceled.connect(_leave_maker)
	studio.applied.connect(_apply_appearance)
	studio.applied_cohab.connect(_apply_appearance_cohab)
	add_child(studio)

	shop_modal = ShopModal.new()
	shop_modal.setup(game)
	shop_modal.closed.connect(func() -> void: open_modal(""))
	add_child(shop_modal)

	cooking_modal = CookingModal.new()
	cooking_modal.setup(game)
	cooking_modal.closed.connect(func() -> void: open_modal(""))
	add_child(cooking_modal)

	encyclopedia_modal = EncyclopediaModal.new()
	encyclopedia_modal.setup(game)
	encyclopedia_modal.closed.connect(func() -> void: open_modal(""))
	add_child(encyclopedia_modal)

	settings_modal = SettingsModal.new()
	settings_modal.setup(game)
	settings_modal.closed.connect(func() -> void: open_modal(""))
	settings_modal.settings_changed.connect(func() -> void: sync_top_bar())
	add_child(settings_modal)

	mailbox_modal = MailboxModal.new()
	mailbox_modal.setup(game)
	mailbox_modal.closed.connect(func() -> void: open_modal(""))
	mailbox_modal.mail_claimed.connect(func(_mid: String, _res: Dictionary) -> void:
		sync_top_bar()
		if active_modal == "backpack":
			_rebuild_backpack_modal()
	)
	add_child(mailbox_modal)

	island_ledger_modal = IslandLedgerModal.new()
	island_ledger_modal.setup(game)
	island_ledger_modal.closed.connect(func() -> void: open_modal(""))
	island_ledger_modal.contributed.connect(func(_pid: String, _res: Dictionary) -> void:
		sync_top_bar()
		if active_modal == "backpack":
			_rebuild_backpack_modal()
	)
	add_child(island_ledger_modal)

	# 地图弹窗（内置 [本岛 | 串门] 切换，正式模式无假演示好友）
	map_modal = UI.PocketShellPanel.new(false, 14, 14, 12)
	map_modal.visible = false
	map_modal.anchor_left = 0.5
	map_modal.anchor_right = 0.5
	map_modal.anchor_top = 0.5
	map_modal.anchor_bottom = 0.5
	map_modal.offset_left = -370.0
	map_modal.offset_right = 370.0
	map_modal.offset_top = -240.0
	map_modal.offset_bottom = 240.0
	map_modal.pivot_offset = Vector2(370.0, 240.0)
	add_child(map_modal)

	var map_vbox := VBoxContainer.new()
	map_vbox.add_theme_constant_override("separation", 10)
	map_modal.add_child(map_vbox)

	var map_head := HBoxContainer.new()
	map_head.add_theme_constant_override("separation", 8)
	map_head.alignment = BoxContainer.ALIGNMENT_CENTER
	map_vbox.add_child(map_head)

	var map_ic := TextureRect.new()
	map_ic.custom_minimum_size = Vector2(24, 24)
	map_ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map_ic.texture = UI.get_icon("map", UI.COL_LIGHT_TEXT, 24)
	map_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	map_head.add_child(map_ic)

	map_title_lbl = UI.make_label("小岛地图", UI.COL_LIGHT_TEXT, 24)
	map_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	map_head.add_child(map_title_lbl)

	_map_tab_island_btn = _make_bag_action_btn("本岛", func() -> void:
		map_sub_tab = "island"
		_sync_map_sub_tab()
	)
	_map_tab_visit_btn = _make_bag_action_btn("串门", func() -> void:
		map_sub_tab = "visit"
		_sync_map_sub_tab()
	)
	map_head.add_child(_map_tab_island_btn)
	map_head.add_child(_map_tab_visit_btn)

	btn_map_locate = UI.PocketKeyButton.new("pin", "查看当前位置", false, "normal", Vector2(88, 32), false, "我的位置")
	btn_map_locate.pressed.connect(func() -> void:
		_sync_selected_home_from_current_scene()
		_rebuild_map_modal()
	)
	map_head.add_child(btn_map_locate)
	btn_map_enter = UI.PocketKeyButton.new("home", "前往这栋建筑", false, "coral", Vector2(96, 32), false, "前往这里")
	btn_map_enter.pressed.connect(func() -> void:
		var dest := ValleyWorldTopology.home_path(selected_map_home_key) if ValleyWorldTopology.has_home_key(selected_map_home_key) else selected_map_home_key
		_on_floorplan_room_clicked(dest)
	)
	map_head.add_child(btn_map_enter)
	_map_close_btn = UI.PocketKeyButton.new("close", "关闭地图", false, "normal", Vector2(68, 32), false, "关闭")
	_map_close_btn.pressed.connect(func() -> void: open_modal(""))
	map_head.add_child(_map_close_btn)

	var map_body := HBoxContainer.new()
	map_body.add_theme_constant_override("separation", 10)
	map_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_vbox.add_child(map_body)
	_map_island_body = map_body

	var nav_scroll := ScrollContainer.new()
	nav_scroll.custom_minimum_size = Vector2(190, 362)
	nav_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	nav_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	map_body.add_child(nav_scroll)
	_map_nav_scroll = nav_scroll

	map_nav_vbox = VBoxContainer.new()
	map_nav_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_nav_vbox.add_theme_constant_override("separation", 3)
	nav_scroll.add_child(map_nav_vbox)

	var map_lcd := UI.PocketLcdPanel.new(false, 10, 8, 8)
	map_lcd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_body.add_child(map_lcd)

	floorplan_canvas = Views.FloorplanCanvas.new()
	floorplan_canvas.hud = self
	floorplan_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	floorplan_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	floorplan_canvas.room_clicked.connect(_on_floorplan_room_clicked)
	map_lcd.add_child(floorplan_canvas)

	# 地图内置「串门」视图体
	var vis_lcd := UI.PocketLcdPanel.new(false, 10, 12, 10)
	vis_lcd.visible = false
	vis_lcd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vis_lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_vbox.add_child(vis_lcd)
	_map_visit_body = vis_lcd
	visit_modal = map_modal

	var vis_inner := VBoxContainer.new()
	vis_inner.add_theme_constant_override("separation", 8)
	vis_lcd.add_child(vis_inner)

	var vis_pager := HBoxContainer.new()
	vis_pager.alignment = BoxContainer.ALIGNMENT_END
	vis_pager.add_theme_constant_override("separation", 6)
	vis_inner.add_child(vis_pager)
	_visit_prev = UI.PocketKeyButton.new("chevron_left", "上一张车票", false, "normal", Vector2(34, 28), true)
	_visit_next = UI.PocketKeyButton.new("chevron_right", "下一张车票", false, "normal", Vector2(34, 28), true)
	_visit_prev.pressed.connect(_step_ticket.bind(-1))
	_visit_next.pressed.connect(_step_ticket.bind(1))
	vis_pager.add_child(_visit_prev)
	vis_pager.add_child(_visit_next)

	var tickets := HBoxContainer.new()
	tickets.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tickets.add_theme_constant_override("separation", 14)
	vis_inner.add_child(tickets)
	_visit_scroll = ScrollContainer.new()
	_visit_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_visit_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_visit_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_visit_scroll.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_step_ticket(-1 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			_visit_scroll.accept_event()
	)
	tickets.add_child(_visit_scroll)
	var scroll_bar := _visit_scroll.get_h_scroll_bar()
	scroll_bar.changed.connect(_sync_ticket_arrows)
	scroll_bar.value_changed.connect(func(_v: float) -> void: _sync_ticket_arrows())

	visit_cards_hbox = HBoxContainer.new()
	visit_cards_hbox.add_theme_constant_override("separation", 12)
	visit_cards_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_visit_scroll.add_child(visit_cards_hbox)

	# --- C. 一格一物随身口袋弹窗 (左侧手持/详情/身边桌面 + 右侧 5×4 大格子口袋) ---
	backpack_modal = UI.PocketShellPanel.new(false, 14, 14, 12)
	backpack_modal.visible = false
	backpack_modal.anchor_left = 0.5
	backpack_modal.anchor_right = 0.5
	backpack_modal.anchor_top = 0.5
	backpack_modal.anchor_bottom = 0.5
	backpack_modal.offset_left = -346.0
	backpack_modal.offset_right = 346.0
	backpack_modal.offset_top = -216.0
	backpack_modal.offset_bottom = 216.0
	backpack_modal.pivot_offset = Vector2(346.0, 216.0)
	add_child(backpack_modal)

	var bag_root := VBoxContainer.new()
	bag_root.add_theme_constant_override("separation", 10)
	backpack_modal.add_child(bag_root)

	var bag_head := HBoxContainer.new()
	bag_head.add_theme_constant_override("separation", 10)
	bag_head.alignment = BoxContainer.ALIGNMENT_CENTER
	bag_root.add_child(bag_head)
	_bag_head_hbox = bag_head

	var bag_face_box := UI.PocketLcdPanel.new(false, 8, 3, 3)
	bag_face_box.custom_minimum_size = Vector2(38, 38)
	bag_head.add_child(bag_face_box)
	_bag_face_box = bag_face_box

	bag_portrait_rect = TextureRect.new()
	bag_portrait_rect.custom_minimum_size = Vector2(32, 32)
	bag_portrait_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bag_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bag_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bag_face_box.add_child(bag_portrait_rect)

	var bag_title_col := VBoxContainer.new()
	bag_title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_title_col.add_theme_constant_override("separation", 1)
	bag_head.add_child(bag_title_col)

	bag_title_lbl = UI.make_label("随身口袋", UI.COL_LIGHT_TEXT, 24)
	bag_title_col.add_child(bag_title_lbl)

	bag_capacity_lbl = UI.make_label("已放 0 / 20 格", UI.COL_LIGHT_DIM, 12)
	bag_title_col.add_child(bag_capacity_lbl)

	_bag_tab_player = UI.PocketKeyButton.new("folder", "查看小岛行囊", false, "mint", Vector2(88, 30), false, "小岛行囊")
	_bag_tab_player.pressed.connect(func() -> void:
		if bag_holder_mode != "player":
			UI.play_sfx("tab", self)
			bag_holder_mode = "player"
			selected_bag_item_id = ""
			_rebuild_backpack_modal()
	)
	bag_head.add_child(_bag_tab_player)

	btn_bag_holder_toggle = UI.PocketKeyButton.new("user", "查看伙伴口袋", false, "normal", Vector2(94, 30), false, "伙伴口袋")
	btn_bag_holder_toggle.pressed.connect(func() -> void:
		UI.play_sfx("tab", self)
		bag_holder_mode = "resident" if bag_holder_mode == "player" else "player"
		selected_bag_item_id = ""
		_rebuild_backpack_modal()
	)
	bag_head.add_child(btn_bag_holder_toggle)

	btn_bag_sort = UI.PocketKeyButton.new("sparkle", "整理口袋物品", false, "normal", Vector2(74, 30), false, "整理")
	btn_bag_sort.pressed.connect(_on_backpack_sort_pressed)
	bag_head.add_child(btn_bag_sort)

	_bag_close_btn = UI.PocketKeyButton.new("close", "关闭背包", false, "normal", Vector2(68, 30), false, "关闭")
	_bag_close_btn.pressed.connect(func() -> void: open_modal(""))
	bag_head.add_child(_bag_close_btn)

	var bag_body := HBoxContainer.new()
	bag_body.add_theme_constant_override("separation", 8)
	bag_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_root.add_child(bag_body)

	# 左侧栏（可滚动适配小窗）：手持槽 + 物品详情 + 当前房间桌面
	_bag_left_scroll = _resident_scroll()
	_bag_left_scroll.custom_minimum_size = Vector2(252, 0)
	_bag_left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bag_left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bag_body.add_child(_bag_left_scroll)

	var bag_left := VBoxContainer.new()
	bag_left.custom_minimum_size = Vector2(248, 0)
	bag_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_left.add_theme_constant_override("separation", 8)
	_bag_left_scroll.add_child(bag_left)
	_bag_left_col = bag_left

	bag_hand_panel = UI.PocketLcdPanel.new(false, 10, 8, 7)
	bag_hand_panel.custom_minimum_size = Vector2(248, 86)
	bag_left.add_child(bag_hand_panel)

	bag_hand_vbox = VBoxContainer.new()
	bag_hand_vbox.add_theme_constant_override("separation", 5)
	bag_hand_panel.add_child(bag_hand_vbox)

	var bag_info_panel := UI.PocketLcdPanel.new(false, 10, 8, 7)
	bag_info_panel.custom_minimum_size = Vector2(248, 116)
	bag_left.add_child(bag_info_panel)
	_bag_info_panel = bag_info_panel

	bag_info_vbox = VBoxContainer.new()
	bag_info_vbox.add_theme_constant_override("separation", 5)
	bag_info_panel.add_child(bag_info_vbox)

	var bag_room_panel := UI.PocketLcdPanel.new(false, 10, 8, 7)
	bag_room_panel.custom_minimum_size = Vector2(248, 118)
	bag_room_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_left.add_child(bag_room_panel)
	_bag_room_panel = bag_room_panel

	var bag_room_wrap := VBoxContainer.new()
	bag_room_wrap.add_theme_constant_override("separation", 4)
	bag_room_panel.add_child(bag_room_wrap)
	bag_room_wrap.add_child(UI.make_label("身边桌面", UI.COL_LIGHT_DIM, 12))

	var bag_room_scroll := _resident_scroll()
	bag_room_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_room_wrap.add_child(bag_room_scroll)

	bag_room_vbox = VBoxContainer.new()
	bag_room_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_room_vbox.add_theme_constant_override("separation", 4)
	bag_room_scroll.add_child(bag_room_vbox)

	# 右侧栏：5×4 共 20 枚大格子口袋
	var bag_right := VBoxContainer.new()
	bag_right.add_theme_constant_override("separation", 6)
	bag_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_body.add_child(bag_right)

	var bag_grid_lcd := UI.PocketLcdPanel.new(false, 10, 10, 10)
	bag_grid_lcd.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bag_right.add_child(bag_grid_lcd)

	backpack_grid_canvas = BackpackGridView.new(70, 8)
	backpack_grid_canvas.thumb_baker = workbench.thumb_baker if workbench != null else null
	backpack_grid_canvas.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	backpack_grid_canvas.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	backpack_grid_canvas.hand_drop_zone = bag_hand_panel
	backpack_grid_canvas.item_selected.connect(_on_backpack_item_selected)
	backpack_grid_canvas.slot_drop_requested.connect(_on_backpack_slot_drop)
	backpack_grid_canvas.hand_drop_requested.connect(_on_backpack_hand_drop)
	backpack_grid_canvas.world_drag_moved.connect(_on_backpack_world_drag_moved)
	backpack_grid_canvas.world_drop_requested.connect(_on_backpack_world_drop)
	backpack_grid_canvas.quick_equip_requested.connect(_on_backpack_quick_equip)
	backpack_grid_canvas.drag_state_changed.connect(_on_backpack_drag_state_changed)
	bag_grid_lcd.add_child(backpack_grid_canvas)


func _step_ticket(delta: int) -> void:
	if visit_cards_hbox.get_child_count() > 0:
		var ticket := visit_cards_hbox.get_child(0) as Control
		_visit_scroll.scroll_horizontal += delta * (roundi(ticket.size.x) + visit_cards_hbox.get_theme_constant("separation"))


func _sync_ticket_arrows() -> void:
	var bar := _visit_scroll.get_h_scroll_bar()
	var limit := bar.max_value - bar.page
	_visit_prev.visible = limit > 0
	_visit_next.visible = limit > 0
	_visit_prev.disabled = bar.value <= 0
	_visit_next.disabled = bar.value >= limit


func _leave_maker() -> void:
	var restore_card := _return_to_resident and scene_loader.current_scene_path == studio.source_scene
	open_modal("")
	if onboarding_flow != null and onboarding_flow.is_waiting_for_studio():
		onboarding_flow.on_studio_finished()
		return
	if restore_card:
		set_resident_card_open(true)


func _sync_map_sub_tab() -> void:
	var show_visit: bool = (map_sub_tab == "visit")
	if _map_island_body != null:
		_map_island_body.visible = not show_visit
	if _map_visit_body != null:
		_map_visit_body.visible = show_visit
	if _map_tab_island_btn != null:
		_map_tab_island_btn.modulate = Color.WHITE if not show_visit else Color(0.82, 0.82, 0.80, 0.92)
	if _map_tab_visit_btn != null:
		_map_tab_visit_btn.modulate = Color.WHITE if show_visit else Color(0.82, 0.82, 0.80, 0.92)
	if show_visit:
		if btn_map_locate != null:
			btn_map_locate.visible = false
		if btn_map_enter != null:
			btn_map_enter.visible = false
		if map_title_lbl != null:
			map_title_lbl.text = "串门车票"
		_visit_scroll.scroll_horizontal = 0
		_rebuild_visit_modal()
	else:
		_sync_selected_home_from_current_scene()
		_rebuild_map_modal()


func open_cooking_station(station_uid: String, station_kind: String = "kitchen") -> void:
	if cooking_modal != null:
		cooking_modal.open_for_station(station_uid, station_kind)
	open_modal("cooking")


func open_modal(kind: String) -> void:
	var norm_kind: String = kind
	if norm_kind == "visit":
		map_sub_tab = "visit"
		norm_kind = "map"
	if norm_kind == active_modal:
		if norm_kind == "map":
			_sync_map_sub_tab()
		return
	if norm_kind == "maker":
		if scene_loader == null or scene_loader.current_scene_path.begins_with("guest://"):
			return
		var reg := scene_loader.character_registry
		if reg == null:
			game.call("_notice", "角色素材不完整，暂时无法捏人。", "")
			return
		var act := _resolve_active_resident()
		_return_to_resident = is_resident_card_open
		studio.begin(reg, act.char_id if act != null else "", scene_loader.current_scene_path)
	if not norm_kind.is_empty():
		if milestones_popover != null:
			milestones_popover.visible = false
		wake_companion_hud(false)
		if game != null and game.get("command_input") != null:
			game.get("command_input").clear_transient_fishing_ui(false)
			game.get("command_input").dismiss_popups()
		if is_resident_card_open:
			set_resident_card_open(false)
	if active_modal == "maker":
		_return_to_resident = false
		studio.dismiss_picker()
		studio.name_input.release_focus()
		studio.hide()
	if active_modal == "backpack" and backpack_grid_canvas != null:
		backpack_grid_canvas.cancel_drag()
	active_modal = norm_kind
	UI.play_sfx("drawer", self)
	if btn_dock_bag != null:
		btn_dock_bag.set_active_mint(active_modal == "backpack")
	if btn_dock_map != null:
		btn_dock_map.set_active_mint(active_modal == "map")
	if btn_dock_encyclopedia != null:
		btn_dock_encyclopedia.set_active_mint(active_modal == "encyclopedia")

	if is_instance_valid(_modal_tw):
		_modal_tw.kill()

	var all_modals: Array = [map_modal, backpack_modal, shop_modal, cooking_modal, encyclopedia_modal, settings_modal, mailbox_modal, island_ledger_modal]
	if active_modal.is_empty():
		if is_compact_companion:
			_set_compact_modal_chrome_hidden(false)
		modal_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for m in all_modals:
			if m != null:
				(m as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_modal_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_modal_tw.tween_property(modal_backdrop, "modulate:a", 0.0, 0.13)
		for m in all_modals:
			if m != null and (m as Control).visible:
				_modal_tw.tween_property(m, "modulate:a", 0.0, 0.12)
		_modal_tw.set_parallel(false)
		_modal_tw.tween_callback(func() -> void:
			if active_modal.is_empty():
				modal_backdrop.visible = false
				for m2 in all_modals:
					if m2 != null:
						(m2 as Control).visible = false
		)
		return

	modal_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	for m in all_modals:
		if m != null:
			(m as Control).mouse_filter = Control.MOUSE_FILTER_STOP
	modal_backdrop.visible = true
	modal_backdrop.modulate.a = 0.0
	if is_compact_companion:
		_set_compact_modal_chrome_hidden(true)
	var panels := {
		"backpack": backpack_modal,
		"map": map_modal,
		"shop": shop_modal,
		"cooking": cooking_modal,
		"encyclopedia": encyclopedia_modal,
		"settings": settings_modal,
		"mailbox": mailbox_modal,
		"island_ledger": island_ledger_modal,
		"maker": studio,
	}
	if not panels.has(active_modal):
		active_modal = ""
		modal_backdrop.visible = false
		return
	var target_panel: PanelContainer = panels[active_modal]
	for panel in panels.values():
		if panel != null:
			panel.visible = panel == target_panel
	_adapt_modals_to_viewport()

	if active_modal == "backpack":
		_rebuild_backpack_modal()
	elif active_modal == "map":
		_sync_map_sub_tab()
	elif active_modal == "shop" and shop_modal != null:
		shop_modal.refresh()
	elif active_modal == "cooking" and cooking_modal != null:
		cooking_modal.refresh()
	elif active_modal == "encyclopedia" and encyclopedia_modal != null:
		encyclopedia_modal.refresh()
	elif active_modal == "settings" and settings_modal != null:
		settings_modal.refresh()
	elif active_modal == "mailbox" and mailbox_modal != null:
		mailbox_modal.on_modal_opened()
	elif active_modal == "island_ledger" and island_ledger_modal != null:
		island_ledger_modal.on_modal_opened()

	target_panel.visible = true
	target_panel.modulate.a = 0.0
	target_panel.scale = Vector2.ONE

	_modal_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_modal_tw.tween_property(modal_backdrop, "modulate:a", 1.0, 0.18)
	_modal_tw.tween_property(target_panel, "modulate:a", 1.0, 0.18)


func _apply_appearance_cohab(recipe: Dictionary, display_name: String) -> void:
	if active_modal != "maker" or scene_loader == null or scene_loader.current_scene_path.begins_with("guest://"):
		return
	var reg := scene_loader.character_registry
	var cid := "oc_%x" % randi()
	while reg.has_character(cid):
		cid = "oc_%x" % randi()
	var pack := studio.maker.generate(recipe, cid, display_name)
	if pack.is_empty():
		studio.message.text = "造型不完整，请重新选择"
		return
	var added := reg.register_custom_from_images(pack.spec, pack.images, false, false, false)
	if not added.ok:
		studio.message.text = "造型生成失败，请换个搭配"
		return
	_leave_maker()
	_invite_resident_non_destructively(cid)


func _apply_appearance(recipe: Dictionary, display_name: String, make_copy: bool) -> void:
	if active_modal != "maker" or scene_loader.current_scene_path.begins_with("guest://"):
		return
	var act := _resolve_active_resident()
	var current := act.char_id if act != null else ""
	if studio.source_scene != scene_loader.current_scene_path or current != studio.source_id:
		studio.message.text = "伙伴已离开，请重新选择"
		return
	var reg := scene_loader.character_registry
	var change_existing := studio.editing and not make_copy
	var cid := current
	if not change_existing:
		cid = "oc_%x" % randi()
		while reg.has_character(cid):
			cid = "oc_%x" % randi()
	var pack := studio.maker.generate(recipe, cid, display_name)
	if pack.is_empty():
		studio.message.text = "造型不完整，请重新选择"
		return
	if change_existing:
		var old := reg.get_character_record(current, false)
		if old.get("source") != "user" or Studio.Maker.read_spec(old.spec) != studio.original:
			studio.message.text = "造型已变更，请重新打开"
			return
		pack.spec.persona = old.spec.persona
		pack.spec.anim = old.spec.anim
	# 和切换角色一样，原位更新立绘及座位挂点。角色包随世界保存，临时世界只注册到内存。
	var added := reg.register_custom_from_images(pack.spec, pack.images, false, false, false)
	if not added.ok:
		studio.message.text = "造型生成失败，请换个搭配"
		return
	var result := scene_loader.spawn_or_replace_resident(cid, Vector3(0, 0, 0.8), game.get("cam_pitch_deg"), game.get("cam_yaw_deg"), current)
	if not result.ok:
		studio.message.text = "角色已创建，请在伙伴卡里换人"
		_refresh_resident_card_contents()
		return
	if act != null and not change_existing:
		act.clear_pixel_bubble()
	selected_resident_id = cid
	if game != null and game.has_method("replace_command_resident_id"):
		game.call("replace_command_resident_id", current, cid)
	if _is_formal_world() and not _is_guest_scene_active() and game != null:
		var ws_ap: Variant = game.get("world_session")
		if ws_ap != null:
			if not current.is_empty() and current != cid:
				ws_ap.call("remove_resident_everywhere", current)
				if ws_ap.get("item_ledger") != null:
					ws_ap.get("item_ledger").call("rename_holder", current, cid)
				if ws_ap.get("journal_ledger") != null:
					ws_ap.get("journal_ledger").call("rename_resident", current, cid)
				var rt_ap: ValleyGameplayRuntime = _get_runtime()
				if rt_ap != null and rt_ap.household != null:
					rt_ap.household.replace_resident_id(current, cid, scene_loader.current_scene_path)
			ws_ap.call("transfer", cid, scene_loader.current_scene_path)
	_portrait_strip_sig = ""
	if not _is_formal_world():
		_record_hud_journal_fact({
			"kind": "wardrobe" if change_existing else "arrival",
			"icon": "hanger",
			"char_id": cid,
			"participants": [cid],
			"scene_path": scene_loader.current_scene_path,
			"source": "player",
			"outcome": "done",
			"summary": "换了新造型" if change_existing else "来到了山谷",
		})
	open_modal("")
	if onboarding_flow != null and onboarding_flow.is_waiting_for_studio():
		onboarding_flow.on_studio_finished()
		return
	sync_top_bar()
	var resident := _resolve_active_resident()
	if resident != null:
		_pan_camera_safely_toward(resident.global_position)
	UI.play_sfx("success", self)
	var session = game.get("world_session")
	if session.store != null or not session.load_error.is_empty():
		var saved: Dictionary = game.call("save_world")
		if not saved.ok:
			game.call("_notice", "造型已应用，但世界保存失败。请在退出前重试保存。", "")


func _resolve_home_key_for_scene_path(cur: String) -> String:
	if cur.is_empty() or scene_loader == null or world_topology == null:
		return ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY if _is_formal_world() else "bldg_main_gable"
	if not scene_loader.is_indoor_scene and not cur.begins_with("guest://"):
		return "__outdoor__"
	if world_topology.formal_home_keys.has(cur):
		return String(world_topology.formal_home_keys[cur])
	if world_topology.home_keys.has(cur):
		return String(world_topology.home_keys[cur])
	if world_topology.room_plans.has(cur):
		var rp: Dictionary = world_topology.room_plans[cur]
		var rk := String(rp.get("key", ""))
		if not rk.is_empty() and ValleyWorldTopology.HOMES.has(rk):
			return rk
	for fhk in ValleyWorldTopology.FORMAL_HOME_ORDER:
		var fhp := ValleyWorldTopology.home_path(fhk)
		if cur == fhp or cur.begins_with("interior://" + fhk + "/"):
			return fhk
	if _is_formal_world() and cur == ValleyWorldTopology.FORMAL_STARTER_TENT_PATH:
		return ValleyWorldTopology.FORMAL_STARTER_TENT_KEY
	if not _is_formal_world():
		for hk in HOME_ORDER:
			var hp := ValleyWorldTopology.home_path(hk)
			if cur == hp or cur.begins_with("interior://" + hk + "/"):
				return hk
	return "__current_room__"


func _sync_selected_home_from_current_scene() -> void:
	if scene_loader == null:
		return
	selected_map_home_key = _resolve_home_key_for_scene_path(scene_loader.current_scene_path)


func _collect_live_resident_face_textures() -> Array[Texture2D]:
	var faces: Array[Texture2D] = []
	if scene_loader == null:
		return faces
	var reg := scene_loader.character_registry
	for act in scene_loader.resident_actors:
		if is_instance_valid(act):
			var ftex := UI.get_character_face_icon(reg, act.char_id)
			if ftex != null:
				faces.append(ftex)
	return faces


func _rebuild_map_modal() -> void:
	if map_nav_vbox == null or world_topology == null:
		return
	for c in map_nav_vbox.get_children():
		map_nav_vbox.remove_child(c)
		c.queue_free()

	var cur_path := scene_loader.current_scene_path if scene_loader != null else ""
	var actual_here_key := _resolve_home_key_for_scene_path(cur_path)
	var live_faces := _collect_live_resident_face_textures()

	# 若玩家正处于独立自定义房间或访客小院，目录置顶显示当前房间条目，绝不张冠李戴
	if actual_here_key == "__current_room__":
		var custom_title := _clean_scene_title(cur_path)
		var cur_row := Views.MapDirectoryRow.new(
			"train" if cur_path.begins_with("guest://") else "home",
			custom_title,
			selected_map_home_key == "__current_room__",
			true,
			live_faces
		)
		cur_row.pressed.connect(func() -> void:
			UI.play_sfx("tab", self)
			selected_map_home_key = "__current_room__"
			_rebuild_map_modal()
		)
		map_nav_vbox.add_child(cur_row)

	var is_formal := _is_formal_world()
	var empty_faces: Array[Texture2D] = []
	var out_here := (actual_here_key == "__outdoor__")
	var out_faces: Array[Texture2D] = live_faces if out_here else empty_faces
	var out_label := world_topology.get_friendly_title(ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH) if is_formal else "户外山谷"
	if is_formal and game != null:
		var ws_map = game.get("world_session")
		if ws_map != null and not String(ws_map.island_name).strip_edges().is_empty():
			out_label = String(ws_map.island_name).strip_edges()
	var out_row := Views.MapDirectoryRow.new("tree", out_label, selected_map_home_key == "__outdoor__", out_here, out_faces)
	out_row.pressed.connect(func() -> void:
		UI.play_sfx("tab", self)
		selected_map_home_key = "__outdoor__"
		_rebuild_map_modal()
	)
	map_nav_vbox.add_child(out_row)

	var rule := Views.PixelDottedRule.new(UI.COL_LIGHT_RULE)
	rule.custom_minimum_size = Vector2(0, 4)
	map_nav_vbox.add_child(rule)

	var settlement_stage: String = "cottage"
	var rt_map: ValleyGameplayRuntime = _get_runtime()
	if is_formal and rt_map != null and rt_map.onboarding != null:
		settlement_stage = String(rt_map.onboarding.settlement_stage)

	if is_formal and settlement_stage == "tent":
		var tent_p := ValleyWorldTopology.FORMAL_STARTER_TENT_PATH
		var tent_here := (actual_here_key == ValleyWorldTopology.FORMAL_STARTER_TENT_KEY or cur_path == tent_p)
		var tent_row := Views.MapDirectoryRow.new("home", "露营帐篷", selected_map_home_key == ValleyWorldTopology.FORMAL_STARTER_TENT_KEY or selected_map_home_key == tent_p, tent_here, live_faces if tent_here else empty_faces)
		tent_row.pressed.connect(func() -> void:
			UI.play_sfx("tab", self)
			selected_map_home_key = ValleyWorldTopology.FORMAL_STARTER_TENT_KEY
			_rebuild_map_modal()
		)
		map_nav_vbox.add_child(tent_row)
	elif not (is_formal and settlement_stage == "wild"):
		var active_home_order: Array[String] = ValleyWorldTopology.FORMAL_HOME_ORDER if is_formal else HOME_ORDER
		for hk in active_home_order:
			if not ValleyWorldTopology.has_home_key(hk):
				continue
			var info: Dictionary = ValleyWorldTopology.get_home_info(hk)
			var title_s := String(info.get("title", hk))
			var is_sel := (selected_map_home_key == hk)
			var is_here := (actual_here_key == hk)
			var row_faces: Array[Texture2D] = live_faces if is_here else empty_faces
			var h_row := Views.MapDirectoryRow.new("home", title_s, is_sel, is_here, row_faces)
			var cap_hk := hk
			h_row.pressed.connect(func() -> void:
				UI.play_sfx("tab", self)
				selected_map_home_key = cap_hk
				_rebuild_map_modal()
			)
			map_nav_vbox.add_child(h_row)

	if is_formal:
		for fsd in world_topology.formal_scenes:
			var fp := String(fsd.get("path", ""))
			if fp == ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH or world_topology.formal_home_keys.has(fp):
				continue
			if actual_here_key == "__current_room__" and cur_path == fp:
				continue
			var u_title := sanitize_room_display_title(String(fsd.get("title", "自建小屋")))
			var u_row := Views.MapDirectoryRow.new("home", u_title, selected_map_home_key == fp, cur_path == fp, live_faces if cur_path == fp else empty_faces)
			var cap_fp := fp
			u_row.pressed.connect(func() -> void:
				UI.play_sfx("tab", self)
				selected_map_home_key = cap_fp
				_rebuild_map_modal()
			)
			map_nav_vbox.add_child(u_row)

	btn_map_locate.visible = actual_here_key != selected_map_home_key
	var enter_target := ""
	if ValleyWorldTopology.has_home_key(selected_map_home_key):
		enter_target = ValleyWorldTopology.home_path(selected_map_home_key)
	elif is_formal and selected_map_home_key == ValleyWorldTopology.FORMAL_STARTER_TENT_KEY:
		enter_target = ValleyWorldTopology.FORMAL_STARTER_TENT_PATH
	elif is_formal and world_topology.find_formal_index_by_path(selected_map_home_key) >= 0:
		enter_target = selected_map_home_key
	btn_map_enter.visible = not enter_target.is_empty() and cur_path != enter_target
	if selected_map_home_key == "__outdoor__":
		map_title_lbl.text = out_label if is_formal else "山谷漫游地图"
	elif selected_map_home_key == "__current_room__":
		map_title_lbl.text = "%s · 当前位置" % _clean_scene_title(cur_path)
	elif selected_map_home_key == ValleyWorldTopology.FORMAL_STARTER_TENT_KEY:
		map_title_lbl.text = "露营帐篷 · 当前所在" if actual_here_key == ValleyWorldTopology.FORMAL_STARTER_TENT_KEY else "露营帐篷"
	elif ValleyWorldTopology.has_home_key(selected_map_home_key):
		var h_info: Dictionary = ValleyWorldTopology.get_home_info(selected_map_home_key)
		var base_t := String(h_info.get("title", "建筑户型图"))
		map_title_lbl.text = ("%s · 当前所在" % base_t) if actual_here_key == selected_map_home_key else base_t
	else:
		var custom_t := _clean_scene_title(selected_map_home_key)
		map_title_lbl.text = ("%s · 当前所在" % custom_t) if cur_path == selected_map_home_key else custom_t
	floorplan_canvas.rebuild_layout(selected_map_home_key)


func _on_floorplan_room_clicked(target_path: String) -> void:
	if active_modal != "map" or _is_wiping_scene or target_path.is_empty() or game == null:
		return
	UI.play_sfx("press", self)
	open_modal("")
	if (scene_loader != null and target_path == scene_loader.current_scene_path) or target_path.begins_with("guest://"):
		return
	_transition_to_scene_path(target_path)


func _transition_to_scene_path(target_path: String) -> void:
	if game == null or target_path.is_empty() or target_path.begins_with("guest://"):
		_is_wiping_scene = false
		return
	if is_instance_valid(_wipe_tw):
		_wipe_tw.kill()
	var rt_tr: ValleyGameplayRuntime = _get_runtime()
	if not is_inside_tree() or room_wipe_rect == null:
		_is_wiping_scene = false
		var f_cid0: String = rt_tr.maybe_companion_follow_into_interior(target_path, true) if rt_tr != null else ""
		if bool(game.call("load_scene_by_path", target_path)) and rt_tr != null and not f_cid0.is_empty():
			rt_tr.complete_companion_follow_after_load(f_cid0, target_path)
		sync_all_state()
		return
	_is_wiping_scene = true
	room_wipe_rect.visible = true
	room_wipe_rect.modulate.a = 0.0
	_wipe_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_wipe_tw.tween_property(room_wipe_rect, "modulate:a", 0.88, 0.09)
	_wipe_tw.tween_callback(func() -> void:
		_is_wiping_scene = false
		var f_cid: String = rt_tr.maybe_companion_follow_into_interior(target_path, true) if rt_tr != null else ""
		if bool(game.call("load_scene_by_path", target_path)) and rt_tr != null and not f_cid.is_empty():
			rt_tr.complete_companion_follow_after_load(f_cid, target_path)
		sync_all_state()
	)
	_wipe_tw.tween_property(room_wipe_rect, "modulate:a", 0.0, 0.14)
	_wipe_tw.tween_callback(func() -> void:
		room_wipe_rect.visible = false
		_is_wiping_scene = false
	)


func _return_home_from_guest() -> void:
	if game == null or world_topology == null:
		return
	var ws: Variant = game.get("world_session")
	var back_path := ""
	if ws != null and not String(ws.get("active_scene")).is_empty() and not String(ws.get("active_scene")).begins_with("guest://"):
		back_path = String(ws.get("active_scene"))
	elif _is_formal_world():
		back_path = ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH
	else:
		back_path = world_topology.get_path_at(int(game.get("current_scene_idx")))
	_transition_to_scene_path(back_path)


func _capture_live_room_snapshot_img(out_w: int = 204, out_h: int = 126) -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var sub_vp: SubViewport = game.get("sub_viewport") as SubViewport if game != null else null
	if sub_vp != null and sub_vp.get_texture() != null:
		var raw_img := sub_vp.get_texture().get_image()
		if raw_img != null and not raw_img.is_empty():
			return Views.auto_crop_non_void_room_image(raw_img, out_w, out_h)
	return null


func _decode_bundle_preview_tex(pd: Dictionary) -> Texture2D:
	var b64 := String(pd.get("preview_png_b64", "")).strip_edges()
	if b64.is_empty():
		return null
	var raw_bytes := Marshalls.base64_to_raw(b64)
	if raw_bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(raw_bytes) == OK and not img.is_empty():
		var cropped := Views.auto_crop_non_void_room_image(img, 204, 126)
		return ImageTexture.create_from_image(cropped if cropped != null else img)
	return null


func _rebuild_visit_modal() -> void:
	if visit_cards_hbox == null or game == null:
		return
	for c in visit_cards_hbox.get_children():
		visit_cards_hbox.remove_child(c)
		c.queue_free()


	var reg := scene_loader.character_registry if scene_loader != null else null
	var live_snap_img := _capture_live_room_snapshot_img(204, 126)
	var live_snap_tex: Texture2D = ImageTexture.create_from_image(live_snap_img) if live_snap_img != null else null

	# 正式模式彻底删除假演示好友；仅显式开发演示模式显示演示卡片
	if not _is_formal_world():
		var momo_card := Views.PostcardTicketControl.new(
			"桃桃的手作花房小院",
			"桃桃 · 樱花留声机",
			"clover",
			_momo_preview_cache,
			true,
			reg,
			func() -> void:
				open_modal("")
				_visit_bundle_with_wipe(game.call("_build_visited_atelier_guest_home_bundle"), true),
			"atelier"
		)
		visit_cards_hbox.add_child(momo_card)

	# 扫描本地已保存或收到的真实明信片车票
	var added_saved_cards := 0
	var dir := DirAccess.open("user://home_bundles")
	if dir != null:
		dir.list_dir_begin()
		var fn := dir.get_next()
		var files: Array[String] = []
		while not fn.is_empty():
			if not dir.current_is_dir() and fn.ends_with(".json"):
				files.append(fn)
			fn = dir.get_next()
		dir.list_dir_end()
		files.sort()
		files.reverse()

		for f_item in files:
			var full_p := "user://home_bundles/" + f_item
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(full_p))
			if parsed is Dictionary and (parsed as Dictionary).has("scene"):
				var pd: Dictionary = parsed
				var ow: Dictionary = pd.get("owner", {}) if pd.get("owner", null) is Dictionary else {}
				var h_title := sanitize_room_display_title(String(ow.get("home_title", f_item.get_basename())))
				var raw_author := String(ow.get("author_id", "好友"))
				var a_name := "山谷主人 · 实景留影" if raw_author in ["pocket_host", "山谷主人"] else raw_author
				var snap_tex := _decode_bundle_preview_tex(pd)
				var cap_pd := pd
				var u_card := Views.PostcardTicketControl.new(
					h_title,
					a_name,
					"asya",
					snap_tex,
					false,
					reg,
					func() -> void:
						open_modal("")
						_visit_bundle_with_wipe(cap_pd, false),
					"patisserie"
				)
				visit_cards_hbox.add_child(u_card)
				added_saved_cards += 1

	if added_saved_cards == 0 and _is_formal_world():
		var empty_box := VBoxContainer.new()
		empty_box.custom_minimum_size = Vector2(220, 180)
		empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
		var empty_lbl := UI.make_label("暂无好友车票", UI.COL_LIGHT_DIM, 12)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_box.add_child(empty_lbl)
		visit_cards_hbox.add_child(empty_box)
	elif added_saved_cards == 0 and not _is_formal_world():
		var patisserie_path := ValleyWorldTopology.home_path("bldg_lavender_patisserie")
		var pat_card := Views.PostcardTicketControl.new(
			"薰衣草甜品店",
			"阿霞 · 阳光甜点屋",
			"asya",
			null,
			false,
			reg,
			func() -> void:
				open_modal("")
				_transition_to_scene_path(patisserie_path),
			"patisserie"
		)
		visit_cards_hbox.add_child(pat_card)



	# 3. 右侧常驻虚线邮票交互票槽：无论相册中已存多少张车票，始终固定在右侧可随时寄出/粘贴
	var is_in_guest := _is_guest_scene_active()
	var cur_room_title := _clean_scene_title(scene_loader.current_scene_path if scene_loader != null else "")
	if _visit_stub != null:
		_visit_stub.get_parent().remove_child(_visit_stub)
		_visit_stub.queue_free()
	_visit_stub = Views.PostcardActionStubControl.new(
		cur_room_title,
		live_snap_tex,
		_share_current_home_bundle,
		_import_guest_bundle_from_clipboard_or_disk
	)
	btn_visit_share = _visit_stub.btn_share
	btn_visit_import = _visit_stub.btn_import
	if is_in_guest and btn_visit_share != null:
		btn_visit_share.disabled = true
		btn_visit_share.tone = "normal"
		btn_visit_share.tooltip_text = "回到自己的房间即可复制车票"
		_visit_stub.feedback.text = "回家后可复制本屋车票"
	_visit_scroll.get_parent().add_child(_visit_stub)


func _visit_bundle_with_wipe(bundle: Dictionary, is_momo_featured: bool = false) -> void:
	if is_instance_valid(_wipe_tw):
		_wipe_tw.kill()
	if game == null or bundle.is_empty():
		_is_wiping_scene = false
		if room_wipe_rect != null:
			room_wipe_rect.visible = false
		return
	if not is_inside_tree() or room_wipe_rect == null:
		_is_wiping_scene = false
		var rep_direct: Variant = game.call("visit_home_bundle_dict", bundle, false)
		sync_all_state()
		if rep_direct is Dictionary and not bool((rep_direct as Dictionary).get("ok", false)):
			show_toast("明信片无法打开")
		return
	_is_wiping_scene = true
	room_wipe_rect.visible = true
	room_wipe_rect.modulate.a = 0.0
	_wipe_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_wipe_tw.tween_property(room_wipe_rect, "modulate:a", 0.90, 0.09)
	_wipe_tw.tween_callback(func() -> void:
		_is_wiping_scene = false
		var result: Dictionary = game.call("visit_home_bundle_dict", bundle, false)
		sync_all_state()
		if not result.get("ok", false):
			open_modal("visit")
			if _visit_stub != null and _visit_stub.feedback != null:
				_visit_stub.feedback.text = "车票无法使用，请重新获取"
		elif is_momo_featured:
			call_deferred("_cache_momo_live_preview_later")
	)
	_wipe_tw.tween_property(room_wipe_rect, "modulate:a", 0.0, 0.15)
	_wipe_tw.tween_callback(func() -> void:
		room_wipe_rect.visible = false
		_is_wiping_scene = false
	)


func _await_frame_draw_or_process() -> void:
	if DisplayServer.get_name() == "headless":
		if is_inside_tree():
			await get_tree().process_frame
	else:
		await RenderingServer.frame_post_draw


func _cache_momo_live_preview_later() -> void:
	await _await_frame_draw_or_process()
	await _await_frame_draw_or_process()
	var snap := _capture_live_room_snapshot_img(204, 126)
	if snap != null:
		_momo_preview_cache = ImageTexture.create_from_image(snap)


func _share_current_home_bundle() -> void:
	if scene_loader == null or game == null or _is_guest_scene_active():
		return
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog
	if cat == null:
		return
	var cur_title := _clean_scene_title(scene_loader.current_scene_path)
	var ws_sh: Variant = game.get("world_session") if game != null else null
	var rt_sh: ValleyGameplayRuntime = _get_runtime()
	var author_s := "山谷主人"
	var owner_meta := {"author_id": author_s, "home_title": cur_title}
	if ws_sh != null:
		var st_sh: Dictionary = ws_sh.get("settings") if ws_sh.get("settings") is Dictionary else {}
		var isl_n := String(st_sh.get("island_name", "")).strip_edges()
		if not isl_n.is_empty():
			owner_meta["author_id"] = isl_n
			owner_meta["island_name"] = isl_n
		owner_meta["hemisphere"] = String(st_sh.get("hemisphere", "north"))
		owner_meta["world_seed"] = int(ws_sh.get("world_seed"))
		if ws_sh.get("world_clock") != null:
			owner_meta["fixed_offset_sec"] = int(ws_sh.get("world_clock").get("fixed_offset_sec"))
	if rt_sh != null and rt_sh.fishing != null and not scene_loader.is_indoor_scene:
		owner_meta["stocked_fish"] = rt_sh.fishing.get_stocked_fish_in_scene(scene_loader.current_scene_path)
	var bundle := ValleyHomePackage.export_portable_home_bundle_v2(
		scene_loader,
		cat,
		owner_meta,
		true
	)
	var snap_img := _capture_live_room_snapshot_img(204, 126)
	if snap_img != null:
		bundle["preview_png_b64"] = Marshalls.raw_to_base64(snap_img.save_png_to_buffer())

	var j_str := JSON.stringify(bundle, "  ", false)
	DisplayServer.clipboard_set(j_str)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://home_bundles"))
	var stamp := int(round(Time.get_unix_time_from_system() * 1000.0))
	var saved := ValleySceneLoader.write_json_file("user://home_bundles/room_%d.home.json" % stamp, bundle)
	_rebuild_visit_modal()
	_visit_stub.feedback.text = "车票已复制并保存" if saved else "车票已复制，保存失败"
	btn_visit_share.flash_checkmark(1.3)


func _parse_bundle_dict_candidate(raw_txt: String) -> Dictionary:
	var trimmed := raw_txt.strip_edges()
	if trimmed.is_empty():
		return {}
	var json_src := trimmed
	if not json_src.begins_with("{"):
		var b64_clean := trimmed
		var colon_i := b64_clean.find(":")
		if colon_i > 0 and colon_i < 24 and not b64_clean.begins_with("\""):
			b64_clean = b64_clean.substr(colon_i + 1).strip_edges()
		if b64_clean.length() >= 16:
			var dec := Marshalls.base64_to_utf8(b64_clean).strip_edges()
			if dec.begins_with("{"):
				json_src = dec
	if not json_src.begins_with("{"):
		return {}
	var parsed: Variant = JSON.parse_string(json_src)
	if parsed is Dictionary:
		var pd: Dictionary = parsed
		var raw_sc: Variant = pd.get("scene", pd)
		if (
			raw_sc is Dictionary
			and (raw_sc as Dictionary).get("blocks", null) is Array
			and String((raw_sc as Dictionary).get("type", "outdoor")) in ["indoor", "outdoor"]
		):
			return pd
	return {}


func _import_guest_bundle_from_clipboard_or_disk() -> void:
	var raw := DisplayServer.clipboard_get().strip_edges() if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD) else ""
	if _parse_bundle_dict_candidate(raw).is_empty() and FileAccess.file_exists("user://ugc_agent_bridge.json"):
		raw = FileAccess.get_file_as_string("user://ugc_agent_bridge.json").strip_edges()
	_import_ticket(raw)


func _import_ticket(raw: String) -> void:
	var pd := _parse_bundle_dict_candidate(raw)
	if not pd.is_empty():
		if btn_visit_import != null and is_instance_valid(btn_visit_import):
			btn_visit_import.flash_checkmark(1.1)
		open_modal("")
		_visit_bundle_with_wipe(pd, false)
		return
	if _visit_stub != null and _visit_stub.feedback != null:
		_visit_stub.feedback.text = "剪贴板里没有有效车票"


# =============================================================================
# 4. 三档变焦相机取景器与 -2.4° 微倾角去黑边化学显影拍立得
# =============================================================================
func _build_camera_overlay() -> void:
	camera_overlay = Views.CameraViewfinderOverlay.new()
	camera_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	camera_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	camera_overlay.visible = false
	add_child(camera_overlay)

	cam_bar_shell = UI.PocketShellPanel.new(true, 12, 10, 7)
	cam_bar_shell.visible = false
	cam_bar_shell.anchor_left = 0.5
	cam_bar_shell.anchor_right = 0.5
	cam_bar_shell.anchor_top = 1.0
	cam_bar_shell.anchor_bottom = 1.0
	cam_bar_shell.offset_left = -202.0
	cam_bar_shell.offset_right = 202.0
	cam_bar_shell.offset_top = -EDGE_MARGIN - 56.0
	cam_bar_shell.offset_bottom = -EDGE_MARGIN
	add_child(cam_bar_shell)

	var c_hbox := HBoxContainer.new()
	c_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	c_hbox.add_theme_constant_override("separation", 8)
	cam_bar_shell.add_child(c_hbox)

	btn_cam_zoom = UI.PocketKeyButton.new("zoom_in", "切换景别", true, "normal", Vector2(68, 40), false, "远")
	btn_cam_zoom.pressed.connect(func() -> void: step_camera_zoom(1, true))
	btn_cam_zoom.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				step_camera_zoom(1, false)
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				step_camera_zoom(-1, false)
				accept_event()
	)
	c_hbox.add_child(btn_cam_zoom)

	btn_cam_light = UI.PocketKeyButton.new("sun", "光影预览", true, "normal", Vector2(76, 40), false, "实景")
	btn_cam_light.pressed.connect(func() -> void:
		if game != null:
			if game.has_method("cycle_visual_light_preview"):
				game.call("cycle_visual_light_preview")
			sync_top_bar()
	)
	c_hbox.add_child(btn_cam_light)

	btn_cam_shutter = UI.PocketKeyButton.new("camera", "拍照留影", true, "coral", Vector2(96, 42), false, "拍照")
	btn_cam_shutter.enable_sfx = false
	btn_cam_shutter.pressed.connect(_capture_polaroid_photo)
	c_hbox.add_child(btn_cam_shutter)

	btn_cam_close = UI.PocketKeyButton.new("close", "退出相机", true, "normal", Vector2(84, 40), false, "退出")
	btn_cam_close.pressed.connect(func() -> void: set_camera_mode(false))
	c_hbox.add_child(btn_cam_close)

	# 拍立得左下显影相纸 (-2.4° 实体微倾角 + 暖褐化学显影蒙版)
	polaroid_card = UI.PocketShellPanel.new(false, 10, 9, 8)
	polaroid_card.visible = false
	polaroid_card.anchor_top = 1.0
	polaroid_card.anchor_bottom = 1.0
	polaroid_card.offset_left = EDGE_MARGIN + 6.0
	polaroid_card.offset_right = EDGE_MARGIN + 198.0
	polaroid_card.offset_top = -EDGE_MARGIN - 156.0
	polaroid_card.offset_bottom = -EDGE_MARGIN - 4.0
	polaroid_card.pivot_offset = Vector2(96.0, 76.0)
	polaroid_card.rotation_degrees = -2.4
	polaroid_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(polaroid_card)

	var p_vbox := VBoxContainer.new()
	p_vbox.add_theme_constant_override("separation", 6)
	polaroid_card.add_child(p_vbox)

	var photo_frame := Control.new()
	photo_frame.custom_minimum_size = Vector2(172, 108)
	photo_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p_vbox.add_child(photo_frame)

	polaroid_img_rect = TextureRect.new()
	polaroid_img_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	polaroid_img_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	polaroid_img_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	polaroid_img_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo_frame.add_child(polaroid_img_rect)

	polaroid_veil_rect = ColorRect.new()
	polaroid_veil_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	polaroid_veil_rect.color = Color("#4B3B32")
	polaroid_veil_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	photo_frame.add_child(polaroid_veil_rect)

	polaroid_caption_lbl = UI.make_label("MaiValley · 10:30", UI.COL_LIGHT_TEXT, 12)
	polaroid_caption_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p_vbox.add_child(polaroid_caption_lbl)


func _build_transition_layers() -> void:
	shutter_flash_rect = ColorRect.new()
	shutter_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shutter_flash_rect.color = Color("#FFFDF7")
	shutter_flash_rect.visible = false
	shutter_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shutter_flash_rect)

	room_wipe_rect = ColorRect.new()
	room_wipe_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	room_wipe_rect.color = UI.COL_INK_DEEP
	room_wipe_rect.visible = false
	room_wipe_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(room_wipe_rect)

	hud_toast_shell = UI.PocketShellPanel.new(false, 10, 12, 6)
	hud_toast_shell.visible = false
	hud_toast_shell.anchor_left = 0.5
	hud_toast_shell.anchor_right = 0.5
	hud_toast_shell.anchor_top = 0.0
	hud_toast_shell.anchor_bottom = 0.0
	hud_toast_shell.offset_left = -76.0
	hud_toast_shell.offset_right = 76.0
	hud_toast_shell.offset_top = EDGE_MARGIN + 6.0
	hud_toast_shell.offset_bottom = EDGE_MARGIN + 38.0
	hud_toast_shell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud_toast_shell)

	hud_toast_lbl = UI.make_label("", UI.COL_LIGHT_TEXT, 12)
	hud_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_toast_shell.add_child(hud_toast_lbl)


func _restore_camera_ortho_zoom_immediate() -> void:
	if is_instance_valid(_cam_zoom_tw):
		_cam_zoom_tw.kill()
	_cam_zoom_tw = null
	cam_zoom_idx = 0
	if btn_cam_zoom != null:
		btn_cam_zoom.display_label = CAM_ZOOM_LABELS[0]
		btn_cam_zoom.set_active_mint(false)
		btn_cam_zoom.queue_redraw()
	if camera_overlay != null:
		camera_overlay.zoom_label_str = CAM_ZOOM_LABELS[0]
		camera_overlay.queue_redraw()
	if game == null:
		return
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	if cam == null:
		return
	game.set("cam_zoom_scale", 1.0)
	var target_s := _resolve_base_ortho_size()
	if not is_equal_approx(cam.size, target_s):
		cam.size = target_s
		if game.has_method("_snap_camera_to_texel_grid"):
			game.call("_snap_camera_to_texel_grid")
	if world_bubble_overlay != null:
		world_bubble_overlay.queue_redraw()


func set_camera_zoom_index(new_idx: int, animate: bool = true) -> void:
	cam_zoom_idx = clampi(new_idx, 0, CAM_ZOOM_FACTORS.size() - 1)
	var lbl := CAM_ZOOM_LABELS[cam_zoom_idx]
	if btn_cam_zoom != null:
		btn_cam_zoom.display_label = lbl
		btn_cam_zoom.set_active_mint(cam_zoom_idx > 0)
		btn_cam_zoom.queue_redraw()
	if camera_overlay != null:
		camera_overlay.zoom_label_str = lbl
		camera_overlay.queue_redraw()
	if game == null:
		return
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	if cam == null:
		return
	var zoom_factor := CAM_ZOOM_FACTORS[cam_zoom_idx] if is_camera_mode else 1.0
	game.set("cam_zoom_scale", zoom_factor)
	if bool(game.get("pixelation_enabled")) and game.has_method("resolve_pixel_scale_for_zoom") and game.has_method("set_pixel_scale"):
		if is_instance_valid(_cam_zoom_tw):
			_cam_zoom_tw.kill()
		_cam_zoom_tw = null
		if is_camera_mode:
			var next_s: int = int(game.call("resolve_pixel_scale_for_zoom", zoom_factor))
			game.call("set_pixel_scale", next_s)
		else:
			game.call("set_pixel_scale", 0, true)
		if world_bubble_overlay != null:
			world_bubble_overlay.queue_redraw()
		return
	var target_s := float(game.call("effective_ortho_size", zoom_factor)) if game.has_method("effective_ortho_size") else (float(game.get("base_ortho_size")) * zoom_factor)
	if is_instance_valid(_cam_zoom_tw):
		_cam_zoom_tw.kill()
	_cam_zoom_tw = null
	if animate and is_camera_mode and is_inside_tree():
		var from_s := cam.size
		_cam_zoom_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_cam_zoom_tw.tween_method(func(v: float) -> void:
			cam.size = v
			if game != null and game.has_method("_snap_camera_to_texel_grid"):
				game.call("_snap_camera_to_texel_grid")
			if world_bubble_overlay != null:
				world_bubble_overlay.queue_redraw()
		, from_s, target_s, 0.16)
	else:
		cam.size = target_s
		if game != null and game.has_method("_snap_camera_to_texel_grid"):
			game.call("_snap_camera_to_texel_grid")
		if world_bubble_overlay != null:
			world_bubble_overlay.queue_redraw()


func step_camera_zoom(dir_step: int, wrap_around: bool = false) -> void:
	if not is_camera_mode:
		return
	var next_i := cam_zoom_idx + dir_step
	if wrap_around:
		next_i = posmod(next_i, CAM_ZOOM_FACTORS.size())
	else:
		next_i = clampi(next_i, 0, CAM_ZOOM_FACTORS.size() - 1)
	if next_i != cam_zoom_idx:
		UI.play_sfx("tab", self)
		set_camera_zoom_index(next_i, true)


func _set_polaroid_card_visible(vis: bool) -> void:
	if polaroid_card != null:
		polaroid_card.visible = vis
	if camera_overlay != null:
		camera_overlay.hide_bottom_left_corner = vis
		camera_overlay.queue_redraw()


func set_camera_mode(enable: bool) -> void:
	if game != null and game.has_method("reset_free_cam_zoom"):
		game.call("reset_free_cam_zoom")
	if is_camera_mode == enable:
		if not enable:
			_restore_camera_ortho_zoom_immediate()
		return
	is_camera_mode = enable
	UI.play_sfx("drawer", self)
	if is_camera_mode:
		wake_companion_hud(false)
		open_modal("")
		set_resident_card_open(false)
		set_camera_zoom_index(cam_zoom_idx, false)
	else:
		if game != null and game.has_method("clear_visual_light_preview"):
			game.call("clear_visual_light_preview")
		_capture_seq += 1
		_is_capturing_photo = false
		if is_instance_valid(_flash_tw):
			_flash_tw.kill()
		_flash_tw = null
		if shutter_flash_rect != null:
			shutter_flash_rect.visible = false
		if world_bubble_overlay != null:
			world_bubble_overlay.suppressed_for_capture = false
			world_bubble_overlay.queue_redraw()
		_restore_camera_ortho_zoom_immediate()
		_set_polaroid_card_visible(false)

	camera_overlay.visible = is_camera_mode
	cam_bar_shell.visible = is_camera_mode
	if is_camera_mode:
		camera_overlay.modulate.a = 0.0
		cam_bar_shell.modulate.a = 0.0
		var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(camera_overlay, "modulate:a", 1.0, 0.18)
		tw.tween_property(cam_bar_shell, "modulate:a", 1.0, 0.18)
	sync_all_state()


func _capture_postcard_photo() -> void:
	await _capture_polaroid_photo()


func _capture_polaroid_photo() -> void:
	if game == null or _is_capturing_photo or not is_camera_mode:
		return
	_is_capturing_photo = true
	_capture_seq += 1
	var my_seq := _capture_seq
	UI.play_sfx("shutter", self)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://postcards"))
	camera_overlay.visible = false
	cam_bar_shell.visible = false
	top_left_shell.visible = false
	top_right_portraits_box.visible = false
	bottom_dock_shell.visible = false
	if hud_toast_shell != null:
		hud_toast_shell.visible = false
	_set_polaroid_card_visible(false)
	if world_bubble_overlay != null:
		world_bubble_overlay.suppressed_for_capture = true
		world_bubble_overlay.queue_redraw()

	await _await_frame_draw_or_process()
	await _await_frame_draw_or_process()

	if my_seq != _capture_seq:
		return

	_is_capturing_photo = false
	if world_bubble_overlay != null:
		world_bubble_overlay.suppressed_for_capture = false
		world_bubble_overlay.queue_redraw()

	if not is_camera_mode or (workbench != null and workbench.is_open):
		sync_all_state()
		return

	var shot_img: Image = get_viewport().get_texture().get_image() if DisplayServer.get_name() != "headless" else null
	if shot_img != null and not shot_img.is_empty():
		var stamp := int(round(Time.get_unix_time_from_system() * 1000.0))
		shot_img.save_png("user://postcards/pocket_mai_%d.png" % stamp)

	camera_overlay.visible = true
	cam_bar_shell.visible = true

	if is_instance_valid(_flash_tw):
		_flash_tw.kill()
	shutter_flash_rect.visible = true
	shutter_flash_rect.modulate.a = 0.88
	_flash_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_flash_tw.tween_property(shutter_flash_rect, "modulate:a", 0.0, 0.24)
	_flash_tw.tween_callback(func() -> void: shutter_flash_rect.visible = false)

	# 左下 -2.4° 拍立得相纸上浮（自动收起左下取景角标防撞，并自动裁去室内四周深色虚空黑边!）
	if shot_img != null and not shot_img.is_empty():
		var thumb_img := Views.auto_crop_non_void_room_image(shot_img, 344, 216)
		if thumb_img == null:
			thumb_img = shot_img.duplicate() as Image
			thumb_img.resize(344, 216, Image.INTERPOLATE_NEAREST)
		polaroid_img_rect.texture = ImageTexture.create_from_image(thumb_img)
	var r_title := _clean_scene_title(scene_loader.current_scene_path if scene_loader != null else "")
	var clk := _format_clock_str(float(game.get("solar_hour")))
	polaroid_caption_lbl.text = "%s · %s" % [r_title, clk]

	if is_instance_valid(_polaroid_tw):
		_polaroid_tw.kill()
	if is_instance_valid(_veil_tw):
		_veil_tw.kill()

	_set_polaroid_card_visible(true)
	polaroid_card.modulate.a = 0.0
	polaroid_card.rotation_degrees = -5.0
	polaroid_card.offset_top = -EDGE_MARGIN - 132.0
	polaroid_card.offset_bottom = -EDGE_MARGIN + 20.0

	polaroid_veil_rect.visible = true
	polaroid_veil_rect.color = Color("#4B3B32")
	polaroid_veil_rect.modulate.a = 0.90
	polaroid_img_rect.modulate = Color(1.12, 0.94, 0.80, 1.0)

	_veil_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_veil_tw.tween_property(polaroid_veil_rect, "color", Color("#D8C5AA"), 0.42)
	_veil_tw.tween_property(polaroid_veil_rect, "modulate:a", 0.0, 0.88)
	_veil_tw.tween_property(polaroid_img_rect, "modulate", Color.WHITE, 0.88)

	_polaroid_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_polaroid_tw.set_parallel(true)
	_polaroid_tw.tween_property(polaroid_card, "modulate:a", 1.0, 0.22)
	_polaroid_tw.tween_property(polaroid_card, "rotation_degrees", -2.4, 0.28)
	_polaroid_tw.tween_property(polaroid_card, "offset_top", -EDGE_MARGIN - 156.0, 0.24)
	_polaroid_tw.tween_property(polaroid_card, "offset_bottom", -EDGE_MARGIN - 4.0, 0.24)
	_polaroid_tw.set_parallel(false)
	_polaroid_tw.tween_interval(2.6)
	_polaroid_tw.tween_property(polaroid_card, "modulate:a", 0.0, 0.24)
	_polaroid_tw.tween_callback(func() -> void: _set_polaroid_card_visible(false))


# =============================================================================
# 5. 全局状态同步与键盘返回处理
# =============================================================================
func sync_all_state() -> void:
	_is_wiping_scene = false
	refresh_journal_from_session(false)
	_validate_or_close_resident_card_on_sync()

	var wb_open := workbench != null and workbench.is_open
	if active_modal == "maker" and (wb_open or scene_loader.current_scene_path != studio.source_scene):
		open_modal("")
	if wb_open:
		if game != null and game.has_method("clear_command_resident"):
			game.call("clear_command_resident")
		if not active_modal.is_empty():
			if is_instance_valid(_modal_tw):
				_modal_tw.kill()
			active_modal = ""
			modal_backdrop.visible = false
			for m_wb in [map_modal, backpack_modal, shop_modal, cooking_modal, encyclopedia_modal, settings_modal, mailbox_modal, island_ledger_modal]:
				if m_wb != null:
					(m_wb as Control).visible = false
			if backpack_grid_canvas != null:
				backpack_grid_canvas.cancel_drag()
			if btn_dock_bag != null:
				btn_dock_bag.set_active_mint(false)
			if btn_dock_map != null:
				btn_dock_map.set_active_mint(false)
			if btn_dock_encyclopedia != null:
				btn_dock_encyclopedia.set_active_mint(false)
		if is_resident_card_open:
			if is_instance_valid(_resident_tw):
				_resident_tw.kill()
			is_resident_card_open = false
			inspected_resident_actor = null
			resident_card.visible = false
		if is_camera_mode or _is_capturing_photo or is_instance_valid(_cam_zoom_tw):
			_capture_seq += 1
			_is_capturing_photo = false
			is_camera_mode = false
			if is_instance_valid(_flash_tw):
				_flash_tw.kill()
			_flash_tw = null
			if shutter_flash_rect != null:
				shutter_flash_rect.visible = false
			if world_bubble_overlay != null:
				world_bubble_overlay.suppressed_for_capture = false
			_restore_camera_ortho_zoom_immediate()
			camera_overlay.visible = false
			cam_bar_shell.visible = false
			_set_polaroid_card_visible(false)
	else:
		if is_camera_mode:
			set_camera_zoom_index(cam_zoom_idx, false)
		else:
			_restore_camera_ortho_zoom_immediate()
		if active_modal == "backpack":
			_rebuild_backpack_modal()
		elif active_modal == "map":
			_sync_selected_home_from_current_scene()
			_rebuild_map_modal()
		elif active_modal == "visit":
			_rebuild_visit_modal()

	var onboarding_active: bool = onboarding_flow != null and onboarding_flow.is_active()
	var show_everyday := (not wb_open) and (not is_camera_mode) and (not _is_capturing_photo) and (not onboarding_active)
	top_left_shell.visible = show_everyday
	top_right_portraits_box.visible = show_everyday
	bottom_dock_shell.visible = show_everyday and not (is_compact_companion and is_resident_card_open)
	if not show_everyday and milestones_popover != null:
		milestones_popover.visible = false

	sync_top_bar()
	_reposition_bottom_dock()
	if is_resident_card_open:
		_refresh_resident_card_contents()
	if world_bubble_overlay != null:
		world_bubble_overlay.queue_redraw()


func sync_top_bar() -> void:
	if scene_loader == null or game == null:
		return
	var is_guest := _is_guest_scene_active()
	var rt: ValleyGameplayRuntime = _get_runtime()
	var clk_info: Dictionary = rt.get_clock_display_info() if rt != null else {
		"time_str": _format_clock_str(float(game.get("solar_hour"))),
		"date_str": "",
		"weather_icon": _time_icon_for_hour(float(game.get("solar_hour"))),
		"player_coins": 0,
	}

	var t_icon: String = String(clk_info.get("weather_icon", "sun"))
	if _clock_icon_rect != null:
		_clock_icon_rect.texture = UI.get_icon(t_icon, UI.COL_LIGHT_TEXT, 12)
	if _clock_lbl != null:
		_clock_lbl.text = String(clk_info.get("time_str", "10:30"))
		_clock_lbl.visible = not is_guest
	if _date_lbl != null:
		_date_lbl.text = String(clk_info.get("date_str", ""))
		_date_lbl.visible = (not is_guest) and (not is_compact_companion) and (not _date_lbl.text.is_empty())
	if _wallet_box != null:
		_wallet_box.visible = (not is_guest) and (not is_companion_quiet)
	if _wallet_lbl != null:
		_wallet_lbl.text = str(int(clk_info.get("player_coins", 0)))
	if btn_milestones != null:
		btn_milestones.visible = (not is_guest) and (not is_companion_quiet) and (rt != null and rt.milestones != null)
		if _milestones_dot != null and rt != null and rt.milestones != null:
			_milestones_dot.visible = int(rt.milestones.get_claimable_count()) > 0
	if milestones_popover != null and milestones_popover.visible:
		_refresh_milestones_popover()
	if _guest_title_lbl != null:
		_guest_title_lbl.visible = is_guest
		if is_guest:
			_guest_title_lbl.text = _clean_scene_title(scene_loader.current_scene_path)

	if btn_cam_light != null:
		var preview_lbl: String = ""
		if rt != null and rt.lighting_preview != null and rt.lighting_preview.is_active():
			preview_lbl = String(rt.lighting_preview.get_preset_label())
		btn_cam_light.display_label = preview_lbl if not preview_lbl.is_empty() else "实景"
		var preview_ic: String = t_icon
		if preview_lbl == "夜":
			preview_ic = "moon"
		elif preview_lbl == "昏" or preview_lbl == "晨":
			preview_ic = "dusk"
		elif preview_lbl == "昼":
			preview_ic = "sun"
		btn_cam_light.set_icon_and_tip(preview_ic)

	guest_camera_btn.visible = is_guest
	guest_home_btn.visible = is_guest
	if top_left_shell != null:
		top_left_shell.reset_size()
	if btn_dock_build != null:
		btn_dock_build.visible = not is_guest
	if btn_dock_bag != null:
		btn_dock_bag.visible = not is_guest
	if btn_dock_encyclopedia != null:
		btn_dock_encyclopedia.visible = not is_guest
	_reposition_bottom_dock()

	_resolve_active_resident()
	_rebuild_top_right_portraits(scene_loader.resident_actors)


func handle_escape_shortcut() -> bool:
	if active_modal == "maker":
		if not studio.dismiss_picker():
			_leave_maker()
		return true
	if active_modal == "backpack" and backpack_grid_canvas != null and bool(backpack_grid_canvas.get("is_dragging")):
		backpack_grid_canvas.cancel_drag()
		return true
	if is_camera_mode:
		set_camera_mode(false)
		return true
	if not active_modal.is_empty():
		open_modal("")
		return true
	if milestones_popover != null and milestones_popover.visible:
		milestones_popover.visible = false
		return true
	if is_resident_card_open:
		set_resident_card_open(false)
		return true
	return false


func on_resident_clicked_in_world(act: ValleyResidentActor) -> void:
	if act == null or not is_instance_valid(act):
		return
	sync_top_bar()
	if is_resident_card_open and selected_resident_id == act.char_id:
		_refresh_resident_card_contents()
	if active_modal == "backpack":
		_rebuild_backpack_modal()


# =============================================================================
# 6. 12×12 空间网格背包弹窗构建、拖拽与旋转交互
# =============================================================================
func _set_compact_modal_chrome_hidden(hidden: bool) -> void:
	var vis: bool = not hidden
	if top_left_shell != null:
		top_left_shell.visible = vis
	if top_right_portraits_box != null:
		top_right_portraits_box.visible = vis
	if bottom_dock_shell != null:
		bottom_dock_shell.visible = vis and (not _is_guest_scene_active()) and (not is_camera_mode)


func _on_thumbnails_ready_refresh(_stats: Dictionary) -> void:
	if active_modal == "backpack":
		_rebuild_backpack_modal()
	elif active_modal == "mailbox" and mailbox_modal != null:
		mailbox_modal.refresh()
	elif active_modal == "island_ledger" and island_ledger_modal != null:
		island_ledger_modal.refresh()


func _resolve_companion_holder_id() -> String:
	var act := _resolve_active_resident()
	if act != null:
		return act.char_id
	if not selected_resident_id.is_empty():
		return selected_resident_id
	return _default_world_resident_id()


func _active_backpack_holder_id() -> String:
	if _is_formal_world() and bag_holder_mode == "player":
		return "player"
	return _resolve_companion_holder_id()


func _format_owner_scope_zh(it: Dictionary) -> String:
	var scope := String(it.get("owner_scope", "private"))
	if scope == "public":
		return "全岛公共"
	if scope == "household":
		return "家庭共有"
	var oid := String(it.get("owner_id", "")).strip_edges()
	if oid.to_lower() == "player":
		return "我的物品"
	return ("%s的物品" % _char_display_name(oid)) if not oid.is_empty() else "个人物品"


func _rebuild_backpack_modal() -> void:
	if backpack_modal == null or backpack_grid_canvas == null:
		return
	var ledger = _get_item_ledger()
	var holder_cid := _active_backpack_holder_id()
	var act := _find_live_resident_by_cid(holder_cid)
	var reg: ValleyCharacterRegistry = scene_loader.character_registry if scene_loader != null else null

	var is_formal_bag: bool = _is_formal_world()
	var partner_cid_lbl: String = _resolve_companion_holder_id()
	var partner_tab_txt: String = "伙伴" if is_compact_companion else ("%s口袋" % _char_display_name(partner_cid_lbl).left(3) if not partner_cid_lbl.is_empty() else "伙伴口袋")
	if _bag_tab_player != null:
		_bag_tab_player.visible = is_formal_bag
		_bag_tab_player.display_label = "行囊" if is_compact_companion else "小岛行囊"
		_bag_tab_player.set_active_mint(holder_cid == "player")
		_bag_tab_player.queue_redraw()
	if btn_bag_holder_toggle != null:
		btn_bag_holder_toggle.visible = is_formal_bag
		btn_bag_holder_toggle.display_label = partner_tab_txt
		btn_bag_holder_toggle.text = "   " + partner_tab_txt
		btn_bag_holder_toggle.set_active_mint(holder_cid != "player")
		btn_bag_holder_toggle.queue_redraw()
	if bag_hand_panel != null:
		bag_hand_panel.visible = (holder_cid != "player")
		if backpack_grid_canvas != null:
			backpack_grid_canvas.hand_drop_zone = bag_hand_panel if bag_hand_panel.visible else null
	if bag_portrait_rect != null:
		if holder_cid == "player":
			bag_portrait_rect.texture = UI.get_icon("folder", UI.COL_LIGHT_TEXT, 24)
		else:
			bag_portrait_rect.texture = UI.get_character_face_icon(reg, holder_cid)
	if bag_title_lbl != null:
		if holder_cid == "player":
			bag_title_lbl.text = "小岛行囊"
		else:
			bag_title_lbl.text = "%s的口袋" % _char_display_name(holder_cid)

	if ledger == null or scene_loader == null or _is_guest_scene_active():
		if bag_capacity_lbl != null:
			bag_capacity_lbl.text = "当前场景仅可查看"
		backpack_grid_canvas.set_items([], "")
		return

	var held_item: Dictionary = ledger.get_held_item_for(holder_cid)
	var bag_items: Array[Dictionary] = ledger.get_backpack_items_for(holder_cid)
	var room_items: Array[Dictionary] = ledger.get_surface_items_in_scene(scene_loader.current_scene_path)
	var stats: Dictionary = ledger.get_backpack_occupancy_stats(holder_cid)

	if bag_capacity_lbl != null:
		bag_capacity_lbl.text = "已放 %d / %d 格" % [
			int(stats.get("used_slots", 0)),
			int(stats.get("total_slots", 20)),
		]

	# 若已选物品不存在于当前列表，自动回退到第一件可用物品
	var sel_item: Dictionary = {}
	if not selected_bag_item_id.is_empty():
		sel_item = ledger.get_item(selected_bag_item_id)
	if sel_item.is_empty():
		if not bag_items.is_empty():
			sel_item = bag_items[0]
		elif not held_item.is_empty():
			sel_item = held_item
		elif not room_items.is_empty():
			sel_item = room_items[0]
		selected_bag_item_id = String(sel_item.get("item_id", ""))

	if workbench != null and workbench.thumb_baker != null:
		var baker: UgcThumbnailBaker = workbench.thumb_baker
		backpack_grid_canvas.thumb_baker = baker
		var bake_all: Array = []
		for bi in bag_items:
			bake_all.append(bi)
			if _is_item_container_or_tray(bi):
				var bid_c: String = String(bi.get("item_id", ""))
				for ch_in in ledger.get_container_children(bid_c):
					bake_all.append(ch_in)
				for ch_sf in ledger.get_surface_carried_items(bid_c):
					bake_all.append(ch_sf)
		if not held_item.is_empty():
			bake_all.append(held_item)
		for ri in room_items:
			bake_all.append(ri)
		BackpackGridView.ensure_items_baked(baker, bake_all)
		if baker.has_signal("thumbnails_ready") and not baker.thumbnails_ready.is_connected(_on_backpack_thumbnails_ready):
			baker.thumbnails_ready.connect(_on_backpack_thumbnails_ready)
	if _bag_room_panel != null:
		_bag_room_panel.visible = (not is_compact_companion) or (not room_items.is_empty())
	var decorated_bag_items: Array[Dictionary] = []
	for bi_raw in bag_items:
		var bi_copy: Dictionary = bi_raw.duplicate(true)
		if _is_item_container_or_tray(bi_copy):
			var bi_id: String = String(bi_copy.get("item_id", ""))
			var fill_cnt: int = ledger.get_container_children(bi_id).size() + ledger.get_surface_carried_items(bi_id).size()
			bi_copy["_ui_fill_count"] = fill_cnt
		decorated_bag_items.append(bi_copy)
	backpack_grid_canvas.set_items(decorated_bag_items, selected_bag_item_id)
	if bag_hand_panel != null and bag_hand_panel.visible:
		_rebuild_backpack_hand_slot(ledger, holder_cid, act, held_item)
	_rebuild_backpack_inspector(ledger, holder_cid, act, sel_item)
	_rebuild_backpack_room_list(ledger, holder_cid, act, room_items)


func _redraw_canvas_tree(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is CanvasItem:
		(node as CanvasItem).queue_redraw()
	for ch in node.get_children():
		_redraw_canvas_tree(ch)


func _on_backpack_thumbnails_ready(_stats: Dictionary) -> void:
	if backpack_grid_canvas != null and is_instance_valid(backpack_grid_canvas):
		backpack_grid_canvas.queue_redraw()
	if active_modal == "backpack" and backpack_modal != null:
		_redraw_canvas_tree(backpack_modal)
	if is_resident_card_open and active_res_tab == 3 and resident_card != null:
		_redraw_canvas_tree(resident_card)


func _rebuild_backpack_hand_slot(ledger, holder_cid: String, act: ValleyResidentActor, held_item: Dictionary) -> void:
	if bag_hand_vbox == null:
		return
	for c in bag_hand_vbox.get_children():
		bag_hand_vbox.remove_child(c)
		c.queue_free()

	bag_hand_vbox.add_child(UI.make_label("手里拿着", UI.COL_LIGHT_DIM, 12))
	if held_item.is_empty():
		var empty_lbl := UI.make_label("空手", UI.COL_LIGHT_DIM, 12)
		bag_hand_vbox.add_child(empty_lbl)
		return

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bag_hand_vbox.add_child(row)

	var art_wrap := PanelContainer.new()
	art_wrap.custom_minimum_size = Vector2(48, 48)
	art_wrap.mouse_default_cursor_shape = Control.CURSOR_DRAG
	art_wrap.add_theme_stylebox_override("panel", UI.make_pixel_tile_style(Color("#F6F1E4"), UI.COL_LIGHT_LCD_RULE, UI.COL_LIGHT_KEY_HI, 4))
	var art := BackpackGridView.ItemArtPreview.new(Vector2(40, 40))
	art.set_item(held_item, workbench.thumb_baker if workbench != null else null)
	art_wrap.add_child(art)
	var cap_held := held_item.duplicate(true)
	art_wrap.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			selected_bag_item_id = String(cap_held.get("item_id", ""))
			backpack_grid_canvas.begin_external_drag(cap_held, "held")
			art_wrap.accept_event()
	)
	row.add_child(art_wrap)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)

	var title_lbl := UI.make_label(String(held_item.get("title", "物品")), UI.COL_LIGHT_TEXT, 12)
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(title_lbl)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 4)
	col.add_child(btns)

	var cap_hid := String(held_item["item_id"])
	var cap_hblk := String(held_item.get("block_id", "prop_book_stack"))
	btns.add_child(_make_bag_action_btn("收进背包", func() -> void:
		var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
			return ledger.stow_held_item(scene_loader, holder_cid, cap_hid)
		)
		if not bool(r.get("ok", false)):
			show_toast("背包空间不足")
		_rebuild_backpack_modal()
		if is_resident_card_open:
			_refresh_resident_card_contents()
	))
	if act != null:
		btns.add_child(_make_bag_action_btn("放回桌上", func() -> void:
			var spot: Dictionary = ledger.find_available_surface_spot(scene_loader, cap_hblk)
			if spot.is_empty():
				show_toast("附近没有空桌面")
				return
			var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
				return ledger.place_item_on_surface(scene_loader, holder_cid, cap_hid, spot)
			)
			if not bool(r.get("ok", false)):
				show_toast("此处已被占用")
			_rebuild_backpack_modal()
			if is_resident_card_open:
				_refresh_resident_card_contents()
		))


func open_backpack_on_item(item_id: String) -> void:
	if item_id.strip_edges().is_empty():
		return
	selected_bag_item_id = item_id
	bag_holder_mode = "player"
	open_modal("backpack")


func _is_item_container_or_tray(it: Dictionary) -> bool:
	if it.is_empty():
		return false
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var k: String = String(it.get("kind", "")).to_lower()
	var def_l: String = String(it.get("definition_id", "")).to_lower()
	return bool(it.get("is_container", false)) or bool(it.get("is_tray", false)) or bool(st.get("is_container", false)) or bool(st.get("is_tray", false)) or (k in ["container", "tray", "creel", "basket"]) or (def_l in ["fish_creel", "picnic_basket", "furn_wooden_trunk", "serving_tray_wood"])


func _is_item_tray_only(it: Dictionary) -> bool:
	if it.is_empty():
		return false
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	return bool(it.get("is_tray", false)) or bool(st.get("is_tray", false)) or String(it.get("kind", "")).to_lower() == "tray" or String(it.get("definition_id", "")).to_lower() == "serving_tray_wood"


func _rebuild_backpack_inspector(ledger, holder_cid: String, act: ValleyResidentActor, sel_item: Dictionary) -> void:
	if bag_info_vbox == null:
		return
	for c in bag_info_vbox.get_children():
		bag_info_vbox.remove_child(c)
		c.queue_free()

	bag_info_vbox.add_child(UI.make_label("物品详情", UI.COL_LIGHT_DIM, 12))
	if sel_item.is_empty():
		bag_info_vbox.add_child(UI.make_label("未选中物品", UI.COL_LIGHT_DIM, 12))
		return

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	bag_info_vbox.add_child(top)

	var art_box := PanelContainer.new()
	art_box.custom_minimum_size = Vector2(48, 48)
	art_box.add_theme_stylebox_override("panel", UI.make_pixel_tile_style(Color("#F6F1E4"), UI.COL_LIGHT_LCD_RULE, UI.COL_LIGHT_KEY_HI, 4))
	var art := BackpackGridView.ItemArtPreview.new(Vector2(40, 40))
	art.set_item(sel_item, workbench.thumb_baker if workbench != null else null)
	art_box.add_child(art)
	top.add_child(art_box)

	var meta_col := VBoxContainer.new()
	meta_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta_col.add_theme_constant_override("separation", 2)
	top.add_child(meta_col)

	var name_lbl := UI.make_label(String(sel_item.get("title", "物品")), UI.COL_LIGHT_TEXT, 12)
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta_col.add_child(name_lbl)

	var loc: Dictionary = sel_item.get("location", {})
	var lkind := String(loc.get("kind", ""))
	meta_col.add_child(UI.make_label(_format_owner_scope_zh(sel_item), UI.COL_LIGHT_DIM, 12))

	if String(sel_item.get("kind", "")) == "book":
		var st: Dictionary = sel_item.get("state", {}) if sel_item.get("state", null) is Dictionary else {}
		var prog := clampf(float(st.get("reading_progress", 0.0)), 0.0, 1.0)
		var pct := int(roundf(prog * 100.0))
		var pages_read := int(st.get("pages_read", 0))
		var total_pages := maxi(1, int(st.get("total_pages", 120)))
		bag_info_vbox.add_child(UI.make_label("阅读进度 %d%%（%d / %d 页）" % [pct, pages_read, total_pages], UI.COL_LIGHT_TEXT, 12))

	var cap_id := String(sel_item.get("item_id", ""))
	var cap_blk := String(sel_item.get("block_id", "prop_book_stack"))
	var sel_kind_s: String = String(sel_item.get("kind", "")).to_lower()
	var sel_st_d: Dictionary = sel_item.get("state", {}) if sel_item.get("state", null) is Dictionary else {}
	var dish_servings: int = int(sel_st_d.get("servings_left", sel_st_d.get("servings_remaining", 0)))
	var is_dish_kind: bool = sel_kind_s in ["food", "tea", "dish", "drink"] or dish_servings > 0
	var temp_lbl_s: String = String(sel_st_d.get("temp_label", "")).strip_edges()
	if dish_servings > 0:
		var hint_s: String = temp_lbl_s if not temp_lbl_s.is_empty() else "趁热享用"
		bag_info_vbox.add_child(UI.make_label("余量 %d 份 · %s" % [dish_servings, hint_s], UI.COL_LIGHT_DIM, 12))

	var act_row := HFlowContainer.new()
	act_row.add_theme_constant_override("h_separation", 4)
	act_row.add_theme_constant_override("v_separation", 4)
	bag_info_vbox.add_child(act_row)

	var rt_insp: ValleyGameplayRuntime = _get_runtime()
	var is_player_bag: bool = (holder_cid.to_lower() == "player")
	var can_surface_op: bool = (act != null) or is_player_bag
	if sel_kind_s == "seed":
		act_row.add_child(_make_bag_action_btn("去花圃播种", func() -> void:
			open_modal("")
			show_toast("点击空花圃即可种下这包种子")
		))
	if sel_kind_s == "fish":
		if rt_insp != null and scene_loader != null and not scene_loader.is_indoor_scene and lkind == "backpack":
			act_row.add_child(_make_bag_action_btn("放养进池塘", func() -> void:
				var st_f: Dictionary = rt_insp.stock_caught_fish_to_pond(cap_id)
				if bool(st_f.get("ok", false)):
					show_toast("已放养进岛上池塘")
					selected_bag_item_id = ""
					_rebuild_backpack_modal()
				else:
					show_toast(String(st_f.get("reason_zh", "池塘里已经很热闹了")))
			))
		act_row.add_child(_make_bag_action_btn("查看图鉴", func() -> void:
			open_modal("encyclopedia")
		))
	if is_player_bag and lkind == "backpack" and not _is_item_container_or_tray(sel_item) and act != null and rt_insp != null:
		var gift_target_cid: String = act.char_id
		act_row.add_child(_make_bag_action_btn("转交 %s" % _char_display_name(gift_target_cid).left(3), func() -> void:
			var gr_p: Dictionary = rt_insp.gift_or_show_item_to_resident("player", gift_target_cid, cap_id, "give")
			if bool(gr_p.get("ok", false)):
				UI.play_sfx("success", self)
				show_toast("已交给 %s" % _char_display_name(gift_target_cid))
				selected_bag_item_id = ""
				_rebuild_backpack_modal()
			else:
				show_toast(String(gr_p.get("reason_zh", "对方口袋装不下了")))
		))
	if is_dish_kind or sel_kind_s == "fruit":
		act_row.add_child(_make_bag_action_btn("品尝", func() -> void:
			_taste_selected_bag_item(cap_id)
		))
	if is_dish_kind and dish_servings > 0 and rt_insp != null:
		act_row.add_child(_make_bag_action_btn("摆桌共餐", func() -> void:
			var mr: Dictionary = rt_insp.host_tabletop_shared_meal(cap_id)
			if bool(mr.get("ok", false)):
				open_modal("")
			else:
				show_toast(String(mr.get("reason_zh", "暂时凑不齐餐位")))
		))
		if float(sel_st_d.get("temp_c", 60.0)) < 42.0:
			act_row.add_child(_make_bag_action_btn("温热", func() -> void:
				var rr: Dictionary = rt_insp.reheat_dish_item(cap_id)
				if bool(rr.get("ok", false)):
					show_toast("已重新温热")
					_rebuild_backpack_modal()
				else:
					show_toast(String(rr.get("reason_zh", "靠近灶火就能温热")))
			))
	if lkind == "backpack":
		if not is_player_bag:
			act_row.add_child(_make_bag_action_btn("拿在手上", func() -> void:
				var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
					return ledger.take_from_backpack(scene_loader, holder_cid, cap_id)
				)
				if not bool(r.get("ok", false)):
					show_toast("暂时无法拿出")
				_rebuild_backpack_modal()
				if is_resident_card_open:
					_refresh_resident_card_contents()
			))
		if can_surface_op:
			act_row.add_child(_make_bag_action_btn("摆上桌" if is_dish_kind else "放回桌上", func() -> void:
				var spot: Dictionary = rt_insp._pick_dining_table_spot_for_dish(cap_blk) if (is_dish_kind and rt_insp != null) else ledger.find_available_surface_spot(scene_loader, cap_blk)
				if spot.is_empty():
					show_toast("附近没有空桌面")
					return
				var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
					return ledger.place_item_on_surface(scene_loader, holder_cid, cap_id, spot)
				)
				if not bool(r.get("ok", false)):
					show_toast("此处已被占用")
				_rebuild_backpack_modal()
				if is_resident_card_open:
					_refresh_resident_card_contents()
			))
	elif lkind == "held":
		act_row.add_child(_make_bag_action_btn("收进背包", func() -> void:
			var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
				return ledger.stow_held_item(scene_loader, holder_cid, cap_id)
			)
			if not bool(r.get("ok", false)):
				show_toast("背包空间不足")
			_rebuild_backpack_modal()
			if is_resident_card_open:
				_refresh_resident_card_contents()
		))
		if can_surface_op:
			act_row.add_child(_make_bag_action_btn("摆上桌" if is_dish_kind else "放回桌上", func() -> void:
				var spot: Dictionary = rt_insp._pick_dining_table_spot_for_dish(cap_blk) if (is_dish_kind and rt_insp != null) else ledger.find_available_surface_spot(scene_loader, cap_blk)
				if spot.is_empty():
					show_toast("附近没有空桌面")
					return
				var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
					return ledger.place_item_on_surface(scene_loader, holder_cid, cap_id, spot)
				)
				if not bool(r.get("ok", false)):
					show_toast("此处已被占用")
				_rebuild_backpack_modal()
				if is_resident_card_open:
					_refresh_resident_card_contents()
			))
	elif lkind == "world_surface" and can_surface_op:
		if not is_player_bag and act != null:
			act_row.add_child(_make_bag_action_btn("拿在手上", func() -> void:
				var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
					return ledger.pickup_item(scene_loader, holder_cid, cap_id, true)
				)
				if not bool(r.get("ok", false)):
					show_toast("暂时无法拿起")
				_rebuild_backpack_modal()
				if is_resident_card_open:
					_refresh_resident_card_contents()
			))
		act_row.add_child(_make_bag_action_btn("装进背包", func() -> void:
			var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
				return ledger.pickup_item(scene_loader, holder_cid, cap_id, false)
			)
			if not bool(r.get("ok", false)):
				show_toast("背包空间不足")
			_rebuild_backpack_modal()
			if is_resident_card_open:
				_refresh_resident_card_contents()
		))

	# Inline Level-2 Container / Tray viewer (fish_creel, furn_wooden_trunk, picnic_basket, serving_tray_wood)
	if _is_item_container_or_tray(sel_item) and rt_insp != null:
		var is_tray_sel: bool = _is_item_tray_only(sel_item)
		var cont_children: Array[Dictionary] = ledger.get_container_children(cap_id)
		var surf_children: Array[Dictionary] = ledger.get_surface_carried_items(cap_id)
		var all_inside: Array[Dictionary] = []
		for ch_c in cont_children:
			all_inside.append(ch_c)
		for ch_s in surf_children:
			all_inside.append(ch_s)
		var cap_n: int = maxi(1, int(sel_item.get("container_capacity", sel_st_d.get("container_capacity", sel_item.get("tray_capacity", sel_st_d.get("tray_capacity", 6))))))
		var cap_lbl_s: String = ("托盘已盛 %d / %d" if is_tray_sel else "容器已装 %d / %d") % [all_inside.size(), cap_n]
		bag_info_vbox.add_child(UI.make_label(cap_lbl_s, Color("#4E7859"), 12))

		if is_tray_sel:
			var tray_acts := HFlowContainer.new()
			tray_acts.add_theme_constant_override("h_separation", 4)
			tray_acts.add_theme_constant_override("v_separation", 4)
			bag_info_vbox.add_child(tray_acts)
			if lkind != "world_surface":
				tray_acts.add_child(_make_bag_action_btn("端上餐桌", func() -> void:
					var sr_t: Dictionary = rt_insp.serve_tray_onto_table_op(cap_id, holder_cid)
					if bool(sr_t.get("ok", false)):
						show_toast("已将托盘端上餐桌")
						_rebuild_backpack_modal()
					else:
						show_toast(String(sr_t.get("reason_zh", "附近没有空桌面")))
				))
			else:
				tray_acts.add_child(_make_bag_action_btn("连盘收起", func() -> void:
					var st_t: Dictionary = rt_insp.stow_tray_with_contents_op(cap_id, holder_cid)
					if bool(st_t.get("ok", false)):
						show_toast("已连同茶点一起收进背包")
						_rebuild_backpack_modal()
					else:
						show_toast(String(st_t.get("reason_zh", "背包空间不足")))
				))

		# Quick store 1 eligible non-container item from pocket into this container/tray
		if all_inside.size() < cap_n:
			var is_creel_sel: bool = String(sel_st_d.get("container_role", "")) == "fish_creel" or String(sel_item.get("definition_id", "")) == "fish_creel"
			var storable_items: Array[Dictionary] = []
			for cand_it in ledger.get_backpack_items_for(holder_cid):
				var ciid: String = String(cand_it.get("item_id", ""))
				if ciid == cap_id or _is_item_container_or_tray(cand_it):
					continue
				var ck: String = String(cand_it.get("kind", "")).to_lower()
				if is_creel_sel and ck != "fish":
					continue
				if is_tray_sel and not (ck in ["food", "tea", "dish", "drink", "fruit"]):
					continue
				storable_items.append(cand_it)
			if not storable_items.is_empty():
				var first_store: Dictionary = storable_items[0]
				var store_id: String = String(first_store.get("item_id", ""))
				var store_nm: String = String(first_store.get("title", "物品")).left(6)
				var store_btn_txt: String = ("放上 %s" if is_tray_sel else "存入 %s") % store_nm
				act_row.add_child(_make_bag_action_btn(store_btn_txt, func() -> void:
					var pr: Dictionary = rt_insp.place_item_on_carrier_op(store_id, cap_id, holder_cid) if is_tray_sel else rt_insp.put_item_in_container_op(store_id, cap_id, holder_cid)
					if bool(pr.get("ok", false)):
						UI.play_sfx("tab", self)
						_rebuild_backpack_modal()
					else:
						show_toast(String(pr.get("reason_zh", "暂时放不进去")))
				))

		if all_inside.is_empty():
			bag_info_vbox.add_child(UI.make_label("里面现在空空的", UI.COL_LIGHT_DIM, 12))
		else:
			for ci in all_inside.slice(0, 6):
				var ci_id: String = String(ci.get("item_id", ""))
				var ci_k: String = String(ci.get("kind", "")).to_lower()
				var ci_row := HBoxContainer.new()
				ci_row.add_theme_constant_override("separation", 2 if is_compact_companion else 4)
				ci_row.alignment = BoxContainer.ALIGNMENT_CENTER
				var ci_art := BackpackGridView.ItemArtPreview.new(Vector2(16, 16) if is_compact_companion else Vector2(20, 20))
				ci_art.set_item(ci, workbench.thumb_baker if workbench != null else null)
				ci_row.add_child(ci_art)
				var ci_lbl := UI.make_label(String(ci.get("title", "物品")), UI.COL_LIGHT_TEXT, 12)
				ci_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				ci_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				ci_row.add_child(ci_lbl)
				var cbtn_sz := Vector2(36, 22) if is_compact_companion else Vector2(44, 24)
				if ci_k == "fish" and scene_loader != null and not scene_loader.is_indoor_scene:
					var st_btn := _make_bag_action_btn("放养", func() -> void:
						var tk_r: Dictionary = rt_insp.take_item_from_container_op(ci_id, holder_cid, holder_cid)
						if bool(tk_r.get("ok", false)):
							var st_r: Dictionary = rt_insp.stock_caught_fish_to_pond(ci_id)
							if bool(st_r.get("ok", false)):
								show_toast("已放养进池塘")
							else:
								show_toast(String(st_r.get("reason_zh", "已取出到背包")))
							_rebuild_backpack_modal()
						else:
							show_toast(String(tk_r.get("reason_zh", "背包已满")))
					)
					st_btn.custom_minimum_size = cbtn_sz
					ci_row.add_child(st_btn)
				var tk_btn := _make_bag_action_btn("取出", func() -> void:
					var tk_r2: Dictionary = rt_insp.take_item_from_container_op(ci_id, holder_cid, holder_cid)
					if bool(tk_r2.get("ok", false)):
						UI.play_sfx("tab", self)
						_rebuild_backpack_modal()
					else:
						show_toast(String(tk_r2.get("reason_zh", "背包已满")))
				)
				tk_btn.custom_minimum_size = cbtn_sz
				ci_row.add_child(tk_btn)
				bag_info_vbox.add_child(ci_row)


func _rebuild_backpack_room_list(ledger, holder_cid: String, act: ValleyResidentActor, room_items: Array[Dictionary]) -> void:
	if bag_room_vbox == null:
		return
	for c in bag_room_vbox.get_children():
		bag_room_vbox.remove_child(c)
		c.queue_free()

	if room_items.is_empty():
		bag_room_vbox.add_child(UI.make_label("桌上暂时没有可收起的小物", UI.COL_LIGHT_DIM, 12))
		return

	var can_pick: bool = (act != null) or (holder_cid.to_lower() == "player")
	var rt_rm: ValleyGameplayRuntime = _get_runtime()
	for ri in room_items:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var r_lbl := UI.make_label(_format_item_summary_label(ri), UI.COL_LIGHT_TEXT, 12)
		r_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		r_lbl.mouse_filter = Control.MOUSE_FILTER_STOP
		r_lbl.mouse_default_cursor_shape = Control.CURSOR_DRAG if can_pick else Control.CURSOR_POINTING_HAND
		var cap_ri := ri.duplicate(true)
		var cap_rid := String(ri["item_id"])
		r_lbl.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				selected_bag_item_id = cap_rid
				if can_pick:
					backpack_grid_canvas.begin_external_drag(cap_ri, "world_surface")
				else:
					_rebuild_backpack_modal()
				r_lbl.accept_event()
		)
		row.add_child(r_lbl)
		var ri_st: Dictionary = ri.get("state", {}) if ri.get("state", null) is Dictionary else {}
		var ri_left: int = int(ri_st.get("servings_left", ri_st.get("servings_remaining", 0)))
		if ri_left > 0 and rt_rm != null:
			row.add_child(_make_bag_action_btn("共餐", func() -> void:
				var mr: Dictionary = rt_rm.host_tabletop_shared_meal(cap_rid)
				if bool(mr.get("ok", false)):
					open_modal("")
				else:
					show_toast(String(mr.get("reason_zh", "暂时凑不齐餐位")))
			))
		if can_pick:
			row.add_child(_make_bag_action_btn("装包", func() -> void:
				var r: Dictionary = _commit_hud_item_op(func() -> Dictionary:
					return ledger.pickup_item(scene_loader, holder_cid, cap_rid, false)
				)
				if not bool(r.get("ok", false)):
					show_toast("背包空间不足")
				selected_bag_item_id = cap_rid
				_rebuild_backpack_modal()
				if is_resident_card_open:
					_refresh_resident_card_contents()
			))
		bag_room_vbox.add_child(row)


func _taste_selected_bag_item(item_id: String) -> void:
	var ledger = _get_item_ledger()
	if ledger == null or game == null or item_id.is_empty():
		return
	var it: Dictionary = ledger.get_item(item_id)
	if it.is_empty():
		return
	var rt: ValleyGameplayRuntime = _get_runtime()
	var eater_cid: String = _resolve_companion_holder_id()
	var title_s: String = String(it.get("title", "美食"))
	if rt != null:
		var t_res: Dictionary = rt.taste_dish_item(item_id, eater_cid)
		if bool(t_res.get("ok", false)):
			UI.play_sfx("success", self)
			show_toast("品尝了%s" % title_s)
			_rebuild_backpack_modal()
			if is_resident_card_open:
				_refresh_resident_card_contents()
		else:
			show_toast("暂时无法品尝")


func _on_backpack_item_selected(item_id: String) -> void:
	selected_bag_item_id = item_id
	var ledger = _get_item_ledger()
	if ledger == null:
		return
	var holder_cid := _active_backpack_holder_id()
	var act := _find_live_resident_by_cid(holder_cid)
	_rebuild_backpack_inspector(ledger, holder_cid, act, ledger.get_item(item_id))


func _on_backpack_slot_drop(item_id: String, source_kind: String, target_slot: int) -> void:
	var ledger = _get_item_ledger()
	if ledger == null:
		return
	var holder_cid := _active_backpack_holder_id()
	var res: Dictionary = {"ok": false}
	if source_kind == "backpack":
		res = _commit_hud_item_op(func() -> Dictionary:
			return ledger.move_backpack_item(holder_cid, item_id, target_slot)
		)
	elif source_kind == "held":
		res = _commit_hud_item_op(func() -> Dictionary:
			return ledger.stow_held_item(scene_loader, holder_cid, item_id, target_slot)
		)
	elif source_kind == "world_surface":
		res = _commit_hud_item_op(func() -> Dictionary:
			return ledger.pickup_item(scene_loader, holder_cid, item_id, false, target_slot)
		)
	if bool(res.get("ok", false)):
		UI.play_sfx("press", self)
		selected_bag_item_id = item_id
	else:
		show_toast("这个格子已经有物品了")
	_rebuild_backpack_modal()
	if is_resident_card_open:
		_refresh_resident_card_contents()


func _on_backpack_hand_drop(item_id: String, source_kind: String) -> void:
	var ledger = _get_item_ledger()
	if ledger == null:
		return
	var holder_cid := _active_backpack_holder_id()
	var res: Dictionary = {"ok": false}
	if source_kind == "backpack":
		res = _commit_hud_item_op(func() -> Dictionary:
			return ledger.take_from_backpack(scene_loader, holder_cid, item_id)
		)
	elif source_kind == "world_surface":
		res = _commit_hud_item_op(func() -> Dictionary:
			return ledger.pickup_item(scene_loader, holder_cid, item_id, true)
		)
	else:
		return
	if bool(res.get("ok", false)):
		UI.play_sfx("press", self)
		selected_bag_item_id = item_id
	else:
		show_toast("暂时无法拿到手上")
	_rebuild_backpack_modal()
	if is_resident_card_open:
		_refresh_resident_card_contents()


func _set_backpack_world_peek_fade(faded: bool) -> void:
	if backpack_modal != null:
		backpack_modal.modulate.a = 0.20 if faded else 1.0
	if modal_backdrop != null and active_modal == "backpack":
		modal_backdrop.modulate.a = 0.14 if faded else 1.0


func _on_backpack_world_drag_moved(global_pos: Vector2, is_dragging_now: bool) -> void:
	if game == null:
		return
	var outside_bag: bool = is_dragging_now and backpack_modal != null and backpack_modal.visible and (not backpack_modal.get_global_rect().has_point(global_pos))
	_set_backpack_world_peek_fade(outside_bag)
	var ci: ValleyCommandInput = game.get("command_input") as ValleyCommandInput
	if ci != null:
		ci.update_world_item_drag(global_pos, is_dragging_now)


func _on_backpack_world_drop(item_id: String, _source_kind: String, global_pos: Vector2) -> void:
	_set_backpack_world_peek_fade(false)
	if game == null:
		return
	var ci: ValleyCommandInput = game.get("command_input") as ValleyCommandInput
	var holder_cid := _active_backpack_holder_id()
	if ci != null and ci.finish_world_item_drag(item_id, holder_cid, global_pos):
		_rebuild_backpack_modal()
		if is_resident_card_open:
			_refresh_resident_card_contents()
		return
	UI.play_sfx("close", self)


func _on_backpack_quick_equip(item_id: String) -> void:
	_on_backpack_hand_drop(item_id, "backpack")


func _on_backpack_sort_pressed() -> void:
	var ledger = _get_item_ledger()
	if ledger == null:
		return
	var holder_cid := _active_backpack_holder_id()
	var res: Dictionary = _commit_hud_item_op(func() -> Dictionary:
		return ledger.auto_sort_backpack(holder_cid)
	)
	if bool(res.get("ok", false)):
		UI.play_sfx("tab", self)
	_rebuild_backpack_modal()
	if is_resident_card_open:
		_refresh_resident_card_contents()


func _on_backpack_drag_state_changed(dragging: bool, over_hand: bool) -> void:
	if not dragging:
		_set_backpack_world_peek_fade(false)
	if bag_hand_panel == null:
		return
	if dragging and over_hand:
		bag_hand_panel.modulate = Color("#E8F6EC")
	else:
		bag_hand_panel.modulate = Color.WHITE
