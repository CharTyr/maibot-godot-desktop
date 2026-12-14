extends Control
class_name ValleyPocketHud
## Pocket Mai v2 · 日常 / 串门明信片 / 居民手帐卡 / 建筑平面户型图 / 拍立得显影相机
## 第二版精修重点:
##   1. 全像素 9-Slice 阶梯倒角与 12x12 原生像素图标统一颗粒度，配套程序化木质/塑料掌机微音效。
##   2. 串门车票嵌入真实 3D 房间离屏像素快照 + 像素花房插画 + 票根齿孔邮戳，整卡可点且严格收敛单主色按钮。
##   3. 建筑平面户型图绘制双线墙厚、90° 开门弧线、楼梯踏步与庭院树木点缀；左侧改为无框轻盈目录并隐藏滚动条。
##   4. 居民手帐升级为「像素事件小图标 + 生活化短句 + 底部心境条」，拍立得支持 -2.4° 微倾角与暖褐化学显影渐变。

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const EDGE_MARGIN: float = 16.0

const BUILTIN_CHAR_NAMES_ZH: Dictionary = {
	"marina": "玛丽娜",
	"asya": "阿霞",
	"clover": "四叶",
	"whale": "鲸鲸"
}

const GREET_LINES_ZH: Array[String] = [
	"今天风很舒服",
	"茶刚泡好",
	"过来坐会儿吧",
	"阳光落进来了",
	"正想找你聊聊天"
]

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

const OUTDOOR_INDICES: Array[int] = [0, 4, 5, 6, 7, 9]

var game: Control = null
var scene_loader: ValleySceneLoader = null
var world_topology: ValleyWorldTopology = null
var workbench: SummerhouseWorkbench = null

# --- 顶层常驻 HUD ---
var top_left_shell: UI.PocketShellPanel
var place_icon_rect: TextureRect
var place_title_lbl: Label
var time_btn: UI.PocketKeyButton
var guest_camera_btn: UI.PocketKeyButton
var guest_home_btn: UI.PocketKeyButton

var top_right_portrait_btn: UI.PocketKeyButton
var portrait_online_dot: ColorRect

var bottom_dock_shell: UI.PocketShellPanel
var btn_dock_map: UI.PocketKeyButton
var btn_dock_visit: UI.PocketKeyButton
var btn_dock_camera: UI.PocketKeyButton
var btn_dock_build: UI.PocketKeyButton

# --- 右侧滑入角色卡 (296px, 固定高度下沉液晶屏) ---
var is_resident_card_open: bool = false
var selected_resident_id: String = ""
var active_res_tab: int = 0 # 0: 手帐, 1: 朋友, 2: 角色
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
var res_mood_lbl: Label
var res_mood_icon: TextureRect
var res_friends_vbox: VBoxContainer
var res_roster_grid: GridContainer
var btn_res_chat: UI.PocketKeyButton
var btn_res_seat: UI.PocketKeyButton
var _resident_tw: Tween = null
var _seg_pill_tw: Tween = null

# --- 模态遮罩与弹窗 (户型图 / 串门) ---
var active_modal: String = "" # "" | "map" | "visit"
var modal_backdrop: ColorRect
var map_modal: UI.PocketShellPanel
var map_nav_vbox: VBoxContainer
var map_title_lbl: Label
var floorplan_canvas: FloorplanCanvas
var selected_map_home_key: String = "bldg_main_gable" # or "__outdoor__"

var visit_modal: UI.PocketShellPanel
var visit_cards_hbox: HBoxContainer
var btn_visit_import: UI.PocketKeyButton
var btn_visit_share: UI.PocketKeyButton
var _modal_tw: Tween = null
var _momo_preview_cache: Texture2D = null

# --- 相机取景器与拍立得显影预览 ---
var is_camera_mode: bool = false
var camera_overlay: CameraViewfinderOverlay
var cam_bar_shell: UI.PocketShellPanel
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

# --- 切房暖墨转场遮罩 ---
var room_wipe_rect: ColorRect
var _wipe_tw: Tween = null

# --- 生活化手帐记录 ---
var diary_entries: Array[Dictionary] = []
var _greet_idx: int = 0


func setup(p_game: Control) -> void:
	game = p_game
	scene_loader = p_game.get("scene_loader") as ValleySceneLoader
	world_topology = p_game.get("world_topology") as ValleyWorldTopology
	workbench = p_game.get("workbench") as SummerhouseWorkbench

	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = UI.get_root_theme()

	_seed_initial_diary()
	_build_everyday_bars()
	_build_resident_card()
	_build_modals()
	_build_camera_overlay()
	_build_transition_layers()

	var dir_node: Node = p_game.get("autonomy_director") as Node
	if dir_node != null:
		if dir_node.has_signal("autonomous_activity_started"):
			dir_node.connect("autonomous_activity_started", _on_autonomous_activity_started)
		if dir_node.has_signal("social_encounter_triggered"):
			dir_node.connect("social_encounter_triggered", _on_social_encounter_triggered)

	sync_all_state()


func _seed_initial_diary() -> void:
	diary_entries = [
		{"icon": "leaf", "when": "早些时候", "who": "四叶", "text": "给窗台的小盆栽浇了水"},
		{"icon": "book", "when": "上午", "who": "玛丽娜", "text": "在窗边翻看植物图鉴"},
		{"icon": "cup", "when": "片刻前", "who": "阿霞", "text": "把刚泡好的热茶端上木桌"}
	]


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


func _mood_phrase_for_hour(hour_val: float) -> String:
	var h := fposmod(hour_val, 24.0)
	if h >= 19.2 or h < 5.8:
		return "夜色安静 · 屋里灯火温和"
	if h >= 16.0 and h < 19.2:
		return "晚霞斜照 · 微风带着木香"
	return "晴风微暖 · 适合喝茶小坐"


func _char_display_name(cid: String) -> String:
	var clean := cid.strip_edges().to_lower()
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
		return "在房间里"
	if not act.active_bubble_info.is_empty():
		var bt := String(act.active_bubble_info.get("text", "")).strip_edges()
		if not bt.is_empty() and bt.length() <= 10:
			return bt
	if act.is_seated_or_seating():
		return "安静小坐"
	if act.state == ValleyResidentActor.State.WALKING:
		return "散步中"
	if not act.equipped_prop_id.is_empty():
		if "umbrella" in act.equipped_prop_id:
			return "撑伞听雨"
		if "book" in act.equipped_prop_id:
			return "翻阅手帐"
		if "cup" in act.equipped_prop_id or "tea" in act.equipped_prop_id:
			return "捧着热茶"
	return "悠闲驻足"


func _clean_scene_title(scene_path: String) -> String:
	if scene_path.begins_with("guest://"):
		if scene_loader != null:
			var raw_t := String(scene_loader.raw_scene_header.get("title", "")).strip_edges()
			raw_t = raw_t.trim_prefix("访客串门 · ").trim_prefix("访客串门·").strip_edges()
			if not raw_t.is_empty():
				return raw_t
		return "朋友的小院"
	if world_topology != null and not scene_path.is_empty():
		var ft := world_topology.get_friendly_title(scene_path)
		if " · " in ft:
			var parts := ft.split(" · ", false)
			return parts[parts.size() - 1]
		return ft
	return "晴风山谷"


# =============================================================================
# 1. 日常顶栏与右下四键实体坞
# =============================================================================
func _build_everyday_bars() -> void:
	top_left_shell = UI.PocketShellPanel.new(false, 12, 10, 6)
	top_left_shell.position = Vector2(EDGE_MARGIN, EDGE_MARGIN)
	add_child(top_left_shell)

	var tl_hbox := HBoxContainer.new()
	tl_hbox.add_theme_constant_override("separation", 8)
	tl_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	top_left_shell.add_child(tl_hbox)

	place_icon_rect = TextureRect.new()
	place_icon_rect.custom_minimum_size = Vector2(24, 24)
	place_icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	place_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	place_icon_rect.texture = UI.get_icon("home", UI.COL_LIGHT_TEXT, 24)
	place_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_hbox.add_child(place_icon_rect)

	place_title_lbl = UI.make_label("山谷", UI.COL_LIGHT_TEXT, 14)
	tl_hbox.add_child(place_title_lbl)

	var v_rule := ColorRect.new()
	v_rule.custom_minimum_size = Vector2(2, 18)
	v_rule.color = UI.COL_LIGHT_RULE
	v_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_hbox.add_child(v_rule)

	time_btn = UI.PocketKeyButton.new("sun", "切换时段", false, "normal", Vector2(78, 30), false, "10:30")
	time_btn.pressed.connect(func() -> void:
		if game != null and game.has_method("_apply_time_of_day"):
			game.call("_apply_time_of_day", int(game.get("time_preset")) + 1)
			sync_top_bar()
			if is_resident_card_open:
				_refresh_resident_card_contents()
	)
	time_btn.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and game != null:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				game.call("set_solar_hour", float(game.get("solar_hour")) + 0.5)
				sync_top_bar()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				game.call("set_solar_hour", float(game.get("solar_hour")) - 0.5)
				sync_top_bar()
				accept_event()
	)
	tl_hbox.add_child(time_btn)

	guest_camera_btn = UI.PocketKeyButton.new("camera", "留影", false, "normal", Vector2(36, 30), true)
	guest_camera_btn.visible = false
	guest_camera_btn.pressed.connect(func() -> void: set_camera_mode(true))
	tl_hbox.add_child(guest_camera_btn)

	guest_home_btn = UI.PocketKeyButton.new("logout", "返回我的房间", false, "coral", Vector2(72, 30), false, "回家")
	guest_home_btn.visible = false
	guest_home_btn.pressed.connect(_return_home_from_guest)
	tl_hbox.add_child(guest_home_btn)

	# 右上：角色像素头像键帽徽章 + 阶梯像素在场绿灯
	top_right_portrait_btn = UI.PocketKeyButton.new("users", "居民卡片", false, "normal", Vector2(46, 46), true)
	top_right_portrait_btn.anchor_left = 1.0
	top_right_portrait_btn.anchor_right = 1.0
	top_right_portrait_btn.offset_left = -EDGE_MARGIN - 46.0
	top_right_portrait_btn.offset_right = -EDGE_MARGIN
	top_right_portrait_btn.offset_top = EDGE_MARGIN
	top_right_portrait_btn.offset_bottom = EDGE_MARGIN + 46.0
	top_right_portrait_btn.pressed.connect(func() -> void:
		set_resident_card_open(not is_resident_card_open)
	)
	add_child(top_right_portrait_btn)

	portrait_online_dot = ColorRect.new()
	portrait_online_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_online_dot.position = Vector2(34, 32)
	portrait_online_dot.size = Vector2(10, 10)
	portrait_online_dot.color = Color(0, 0, 0, 0)
	portrait_online_dot.draw.connect(func() -> void:
		portrait_online_dot.draw_rect(Rect2(2, 0, 6, 10), UI.COL_INK, true)
		portrait_online_dot.draw_rect(Rect2(0, 2, 10, 6), UI.COL_INK, true)
		portrait_online_dot.draw_rect(Rect2(2, 2, 6, 6), UI.COL_LED_ONLINE, true)
	)
	top_right_portrait_btn.add_child(portrait_online_dot)

	# 右下：四键纯图标实体坞 (地图 / 串门 / 相机 / Coral 装修主按钮)
	bottom_dock_shell = UI.PocketShellPanel.new(false, 12, 8, 6)
	bottom_dock_shell.anchor_left = 1.0
	bottom_dock_shell.anchor_right = 1.0
	bottom_dock_shell.anchor_top = 1.0
	bottom_dock_shell.anchor_bottom = 1.0
	add_child(bottom_dock_shell)

	var dock_hbox := HBoxContainer.new()
	dock_hbox.add_theme_constant_override("separation", 6)
	bottom_dock_shell.add_child(dock_hbox)

	btn_dock_map = UI.PocketKeyButton.new("map", "户型图", false, "normal", Vector2(40, 40), true)
	btn_dock_map.pressed.connect(func() -> void: open_modal("map" if active_modal != "map" else ""))
	dock_hbox.add_child(btn_dock_map)

	btn_dock_visit = UI.PocketKeyButton.new("train", "串门", false, "normal", Vector2(40, 40), true)
	btn_dock_visit.pressed.connect(func() -> void: open_modal("visit" if active_modal != "visit" else ""))
	dock_hbox.add_child(btn_dock_visit)

	btn_dock_camera = UI.PocketKeyButton.new("camera", "相机", false, "normal", Vector2(40, 40), true)
	btn_dock_camera.pressed.connect(func() -> void: set_camera_mode(true))
	dock_hbox.add_child(btn_dock_camera)

	btn_dock_build = UI.PocketKeyButton.new("hammer", "装修房间", false, "coral", Vector2(42, 40), true)
	btn_dock_build.pressed.connect(func() -> void:
		if workbench != null:
			open_modal("")
			set_resident_card_open(false)
			workbench.set_workbench_open(true)
			sync_all_state()
	)
	dock_hbox.add_child(btn_dock_build)

	call_deferred("_reposition_bottom_dock")


func _reposition_bottom_dock() -> void:
	if bottom_dock_shell == null:
		return
	var min_sz := bottom_dock_shell.get_combined_minimum_size()
	bottom_dock_shell.offset_left = -EDGE_MARGIN - min_sz.x
	bottom_dock_shell.offset_right = -EDGE_MARGIN
	bottom_dock_shell.offset_top = -EDGE_MARGIN - min_sz.y
	bottom_dock_shell.offset_bottom = -EDGE_MARGIN


# =============================================================================
# 2. 右侧滑入角色卡 (生活化像素图标手帐 + 底部心境条 + 固定高度点阵屏)
# =============================================================================
func _build_resident_card() -> void:
	resident_card = UI.PocketShellPanel.new(false, 12, 12, 10)
	resident_card.visible = false
	resident_card.anchor_left = 1.0
	resident_card.anchor_right = 1.0
	resident_card.offset_left = -EDGE_MARGIN - 296.0
	resident_card.offset_right = -EDGE_MARGIN
	resident_card.offset_top = EDGE_MARGIN + 56.0
	resident_card.offset_bottom = EDGE_MARGIN + 392.0
	add_child(resident_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	resident_card.add_child(vbox)

	var head_hbox := HBoxContainer.new()
	head_hbox.add_theme_constant_override("separation", 10)
	head_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(head_hbox)

	var p_frame := UI.PocketLcdPanel.new(false, 8, 5, 5)
	p_frame.custom_minimum_size = Vector2(46, 46)
	head_hbox.add_child(p_frame)

	res_portrait_rect = TextureRect.new()
	res_portrait_rect.custom_minimum_size = Vector2(36, 36)
	res_portrait_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	res_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	res_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	p_frame.add_child(res_portrait_rect)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vbox.add_theme_constant_override("separation", 2)
	head_hbox.add_child(title_vbox)

	res_name_lbl = UI.make_label("玛丽娜", UI.COL_LIGHT_TEXT, 14)
	title_vbox.add_child(res_name_lbl)

	res_state_lbl = UI.make_label("安静小坐", UI.COL_LIGHT_DIM, 12)
	title_vbox.add_child(res_state_lbl)

	var btn_close_res := UI.PocketKeyButton.new("close", "收起", false, "normal", Vector2(30, 30), true)
	btn_close_res.pressed.connect(func() -> void: set_resident_card_open(false))
	head_hbox.add_child(btn_close_res)

	# 像素阶梯滑动分段轨道
	res_seg_rail = SteppedRailControl.new()
	res_seg_rail.custom_minimum_size = Vector2(268, 32)
	vbox.add_child(res_seg_rail)

	res_seg_pill = SteppedPillControl.new()
	res_seg_pill.position = Vector2(3, 3)
	res_seg_pill.size = Vector2(87, 26)
	res_seg_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	res_seg_rail.add_child(res_seg_pill)

	var seg_defs: Array[Dictionary] = [
		{"icon": "book", "tip": "生活手帐"},
		{"icon": "users", "tip": "同行伙伴"},
		{"icon": "hanger", "tip": "切换角色"}
	]
	res_tab_btns.clear()
	for ti in range(seg_defs.size()):
		var tb := Button.new()
		tb.flat = true
		tb.focus_mode = Control.FOCUS_NONE
		tb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tb.tooltip_text = String(seg_defs[ti]["tip"])
		tb.position = Vector2(3.0 + float(ti) * 87.0, 3.0)
		tb.size = Vector2(87.0, 26.0)
		tb.icon = UI.get_icon(String(seg_defs[ti]["icon"]), UI.COL_INK_DEEP, 12)
		tb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var empty_s := StyleBoxEmpty.new()
		tb.add_theme_stylebox_override("normal", empty_s)
		tb.add_theme_stylebox_override("hover", empty_s)
		tb.add_theme_stylebox_override("pressed", empty_s)
		var cap_ti := ti
		tb.pressed.connect(func() -> void: _switch_resident_tab(cap_ti, true))
		res_seg_rail.add_child(tb)
		res_tab_btns.append(tb)

	# 固定高度下沉点阵液晶屏
	res_lcd_box = UI.PocketLcdPanel.new(false, 10, 8, 8)
	res_lcd_box.custom_minimum_size = Vector2(268, 176)
	res_lcd_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(res_lcd_box)

	var pages_holder := Control.new()
	pages_holder.custom_minimum_size = Vector2(250, 158)
	res_lcd_box.add_child(pages_holder)

	res_tab_pages.clear()
	# Tab 0: 生活化图标手帐 + 底部心境条
	var page_diary_wrap := VBoxContainer.new()
	page_diary_wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_diary_wrap.add_theme_constant_override("separation", 6)
	pages_holder.add_child(page_diary_wrap)

	var page_diary := ScrollContainer.new()
	page_diary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_diary.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page_diary.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	page_diary_wrap.add_child(page_diary)

	res_diary_vbox = VBoxContainer.new()
	res_diary_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_diary_vbox.add_theme_constant_override("separation", 6)
	page_diary.add_child(res_diary_vbox)

	var mood_rule := PixelDottedRule.new(UI.COL_LIGHT_LCD_RULE)
	mood_rule.custom_minimum_size = Vector2(0, 3)
	page_diary_wrap.add_child(mood_rule)

	var mood_row := HBoxContainer.new()
	mood_row.add_theme_constant_override("separation", 6)
	mood_row.alignment = BoxContainer.ALIGNMENT_CENTER
	res_mood_icon = TextureRect.new()
	res_mood_icon.custom_minimum_size = Vector2(12, 12)
	res_mood_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	res_mood_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	res_mood_icon.texture = UI.get_icon("sun", UI.COL_LIGHT_DIM, 12)
	mood_row.add_child(res_mood_icon)
	res_mood_lbl = UI.make_label("晴风微暖 · 适合喝茶小坐", UI.COL_LIGHT_DIM, 11)
	res_mood_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mood_row.add_child(res_mood_lbl)
	page_diary_wrap.add_child(mood_row)
	res_tab_pages.append(page_diary_wrap)

	# Tab 1: 同行伙伴
	var page_friends := ScrollContainer.new()
	page_friends.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_friends.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page_friends.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	page_friends.visible = false
	pages_holder.add_child(page_friends)
	res_friends_vbox = VBoxContainer.new()
	res_friends_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_friends_vbox.add_theme_constant_override("separation", 6)
	page_friends.add_child(res_friends_vbox)
	res_tab_pages.append(page_friends)

	# Tab 2: 角色头像宫格
	var page_roster := ScrollContainer.new()
	page_roster.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_roster.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page_roster.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	page_roster.visible = false
	pages_holder.add_child(page_roster)
	res_roster_grid = GridContainer.new()
	res_roster_grid.columns = 4
	res_roster_grid.add_theme_constant_override("h_separation", 6)
	res_roster_grid.add_theme_constant_override("v_separation", 6)
	page_roster.add_child(res_roster_grid)
	res_tab_pages.append(page_roster)

	# 底部双图标互动键
	var foot_hbox := HBoxContainer.new()
	foot_hbox.add_theme_constant_override("separation", 8)
	vbox.add_child(foot_hbox)

	btn_res_chat = UI.PocketKeyButton.new("chat", "搭话", false, "normal", Vector2(128, 34), false, "搭话")
	btn_res_chat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_res_chat.pressed.connect(_on_resident_chat_pressed)
	foot_hbox.add_child(btn_res_chat)

	btn_res_seat = UI.PocketKeyButton.new("seat", "入座或起身", false, "mint", Vector2(128, 34), false, "小坐")
	btn_res_seat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_res_seat.pressed.connect(_on_resident_seat_pressed)
	foot_hbox.add_child(btn_res_seat)


func _switch_resident_tab(tab_idx: int, animate: bool = true) -> void:
	var clamped := clampi(tab_idx, 0, 2)
	if animate and clamped != active_res_tab:
		UI.play_sfx("tab", self)
	active_res_tab = clamped
	var target_x := 3.0 + float(active_res_tab) * 87.0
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
		if on and animate:
			pg.modulate.a = 0.0
			var ptw := pg.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			ptw.tween_property(pg, "modulate:a", 1.0, 0.16)
	_refresh_resident_card_contents()


func set_resident_card_open(open_state: bool, focus_actor: ValleyResidentActor = null) -> void:
	if focus_actor != null and is_instance_valid(focus_actor):
		selected_resident_id = focus_actor.char_id
	if open_state and active_modal != "":
		open_modal("")
	if is_resident_card_open == open_state and focus_actor == null:
		return
	is_resident_card_open = open_state
	UI.play_sfx("drawer", self)
	top_right_portrait_btn.set_active_mint(is_resident_card_open)
	if is_instance_valid(_resident_tw):
		_resident_tw.kill()

	var base_left := -EDGE_MARGIN - 296.0
	var base_right := -EDGE_MARGIN
	if is_resident_card_open:
		_refresh_resident_card_contents()
		resident_card.visible = true
		resident_card.modulate.a = 0.0
		resident_card.offset_left = base_left + 18.0
		resident_card.offset_right = base_right + 18.0
		_resident_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_resident_tw.tween_property(resident_card, "modulate:a", 1.0, 0.20)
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


func _resolve_active_resident() -> ValleyResidentActor:
	if scene_loader == null or scene_loader.resident_actors.is_empty():
		return null
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and act.char_id == selected_resident_id:
			return act
	for act in scene_loader.resident_actors:
		if is_instance_valid(act):
			selected_resident_id = act.char_id
			return act
	return null


func _refresh_resident_card_contents() -> void:
	if scene_loader == null:
		return
	var reg := scene_loader.character_registry
	var act := _resolve_active_resident()
	if act != null:
		res_portrait_rect.texture = UI.get_character_face_icon(reg, act.char_id)
		res_name_lbl.text = _char_display_name(act.char_id)
		res_state_lbl.text = _resident_activity_phrase(act)
		btn_res_seat.display_label = "起身" if act.is_seated_or_seating() else "小坐"
		btn_res_seat.queue_redraw()
	else:
		var fallback_cid := selected_resident_id if not selected_resident_id.is_empty() else "marina"
		res_portrait_rect.texture = UI.get_character_face_icon(reg, fallback_cid)
		res_name_lbl.text = _char_display_name(fallback_cid)
		res_state_lbl.text = "在山谷散步"

	var hr_now := float(game.get("solar_hour")) if game != null else 10.5
	if res_mood_lbl != null:
		res_mood_lbl.text = _mood_phrase_for_hour(hr_now)
	if res_mood_icon != null:
		res_mood_icon.texture = UI.get_icon(_time_icon_for_hour(hr_now), UI.COL_LIGHT_DIM, 12)

	# 1. 生活化图标手帐列表
	if res_diary_vbox != null:
		for c in res_diary_vbox.get_children():
			c.queue_free()
		var start_i := maxi(0, diary_entries.size() - 5)
		var first_row := true
		for i in range(diary_entries.size() - 1, start_i - 1, -1):
			if not first_row:
				var dr := PixelDottedRule.new(Color(0.84, 0.81, 0.74, 0.65))
				dr.custom_minimum_size = Vector2(0, 2)
				res_diary_vbox.add_child(dr)
			first_row = false

			var item: Dictionary = diary_entries[i]
			var ic_id := String(item.get("icon", "leaf"))
			var when_s := "刚刚" if i == diary_entries.size() - 1 else String(item.get("when", "片刻前"))

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 7)
			row.alignment = BoxContainer.ALIGNMENT_CENTER

			var badge := DiaryEventBadge.new(ic_id)
			row.add_child(badge)

			var msg_lbl := UI.make_label("%s · %s" % [String(item.get("who", "")), String(item.get("text", ""))], UI.COL_LIGHT_TEXT, 12)
			msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			msg_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(msg_lbl)

			var w_lbl := UI.make_label(when_s, UI.COL_LIGHT_DIM, 10)
			row.add_child(w_lbl)
			res_diary_vbox.add_child(row)

	# 2. 场上伙伴列表
	if res_friends_vbox != null:
		for c in res_friends_vbox.get_children():
			c.queue_free()
		for r_act in scene_loader.resident_actors:
			if not is_instance_valid(r_act):
				continue
			var f_row := HBoxContainer.new()
			f_row.add_theme_constant_override("separation", 8)
			var f_face := TextureRect.new()
			f_face.custom_minimum_size = Vector2(26, 26)
			f_face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			f_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			f_face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			f_face.texture = UI.get_character_face_icon(reg, r_act.char_id)
			f_row.add_child(f_face)

			var f_info := VBoxContainer.new()
			f_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			f_info.add_theme_constant_override("separation", 1)
			f_info.add_child(UI.make_label(_char_display_name(r_act.char_id), UI.COL_LIGHT_TEXT, 12))
			f_info.add_child(UI.make_label(_resident_activity_phrase(r_act), UI.COL_LIGHT_DIM, 11))
			f_row.add_child(f_info)

			var cap_act := r_act
			var btn_focus := UI.PocketKeyButton.new(
				"check" if r_act.char_id == selected_resident_id else "chat",
				"查看",
				false,
				"mint" if r_act.char_id == selected_resident_id else "normal",
				Vector2(30, 30),
				true
			)
			btn_focus.pressed.connect(func() -> void:
				selected_resident_id = cap_act.char_id
				if game != null:
					game.set("cam_desired_target_pos", Vector3(cap_act.global_position.x, (game.get("cam_home_target_pos") as Vector3).y, cap_act.global_position.z))
				sync_top_bar()
				_refresh_resident_card_contents()
			)
			f_row.add_child(btn_focus)
			res_friends_vbox.add_child(f_row)

	# 3. 全角色头像宫格
	if res_roster_grid != null and reg != null:
		for c in res_roster_grid.get_children():
			c.queue_free()
		var all_ids := reg.list_character_ids()
		for cid in all_ids:
			var is_cur := (cid == selected_resident_id)
			var tile := UI.PocketKeyButton.new("users", _char_display_name(cid), false, "mint" if is_cur else "normal", Vector2(56, 54), true)
			tile.custom_face_tex = UI.get_character_face_icon(reg, cid)
			var cap_cid := cid
			tile.pressed.connect(func() -> void: _summon_or_switch_character(cap_cid))
			res_roster_grid.add_child(tile)


func _summon_or_switch_character(want_cid: String) -> void:
	if scene_loader == null or game == null:
		return
	var cur_act := _resolve_active_resident()
	var pos := cur_act.current_anchor_pos if cur_act != null else Vector3(0.0, 0.0, 0.8)
	var rep_id := cur_act.char_id if (cur_act != null and not scene_loader.current_scene_path.begins_with("guest://")) else ""
	var already_here := false
	for a in scene_loader.resident_actors:
		if is_instance_valid(a) and a.char_id == want_cid:
			already_here = true
			selected_resident_id = want_cid
			break
	if not already_here:
		var res := scene_loader.spawn_or_replace_resident(
			want_cid,
			pos,
			float(game.get("cam_pitch_deg")),
			float(game.get("cam_yaw_deg")),
			rep_id
		)
		if bool(res.get("ok", false)):
			selected_resident_id = want_cid
			_append_diary("users", _char_display_name(want_cid), "推门来到了屋里")
	sync_top_bar()
	_refresh_resident_card_contents()


func _on_resident_chat_pressed() -> void:
	var act := _resolve_active_resident()
	if act == null:
		return
	var line := GREET_LINES_ZH[_greet_idx % GREET_LINES_ZH.size()]
	_greet_idx += 1
	act.trigger_greet_hop()
	act.show_pixel_bubble("heart", line, 4.2)
	_append_diary("heart", _char_display_name(act.char_id), "轻声说「%s」" % line)
	_refresh_resident_card_contents()


func _on_resident_seat_pressed() -> void:
	var act := _resolve_active_resident()
	if act == null or scene_loader == null:
		return
	var dir_node: Node = game.get("autonomy_director") as Node if game != null else null
	if dir_node != null and dir_node.has_method("notify_external_override"):
		dir_node.call("notify_external_override", act.char_id, 18.0)
	var was_sitting := act.is_seated_or_seating()
	scene_loader.interact_with_resident(act, false)
	_append_diary("seat", _char_display_name(act.char_id), "起身舒展了一下" if was_sitting else "找了张舒服的椅子坐下")
	_refresh_resident_card_contents()


func _append_diary(icon_id: String, who_zh: String, action_zh: String) -> void:
	for idx in range(diary_entries.size()):
		if String(diary_entries[idx].get("when", "")) == "刚刚":
			diary_entries[idx]["when"] = "片刻前"
	diary_entries.append({"icon": icon_id, "when": "刚刚", "who": who_zh, "text": action_zh})
	if diary_entries.size() > 24:
		diary_entries.pop_front()


func _on_autonomous_activity_started(cid: String, role_s: String, _uid_s: String, _sum_s: String) -> void:
	var phrase := "在屋里慢慢踱步"
	var ic := "leaf"
	match role_s:
		"tea", "drink", "culinary_tea":
			phrase = "去桌边倒了一杯热茶"
			ic = "cup"
		"read", "study":
			phrase = "停在书架前翻看藏书"
			ic = "book"
		"music", "listen":
			phrase = "驻足倾听轻柔的旋律"
			ic = "music"
		"rest", "sit", "rest_seat":
			phrase = "找了个角落安静小坐"
			ic = "seat"
		"flower", "garden":
			phrase = "低头打理窗边花草"
			ic = "leaf"
	_append_diary(ic, _char_display_name(cid), phrase)
	if is_resident_card_open:
		_refresh_resident_card_contents()


func _on_social_encounter_triggered(ca: String, cb: String, _sum_s: String) -> void:
	_append_diary("users", _char_display_name(ca), "和%s聊起了近况" % _char_display_name(cb))
	if is_resident_card_open:
		_refresh_resident_card_contents()


# =============================================================================
# 3. 模态弹窗：建筑平面户型图 (无框目录 + 双线墙厚开门弧线) & 实景明信片串门
# =============================================================================
func _build_modals() -> void:
	modal_backdrop = ColorRect.new()
	modal_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_backdrop.color = UI.COL_BACKDROP
	modal_backdrop.visible = false
	modal_backdrop.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			open_modal("")
	)
	add_child(modal_backdrop)

	# --- A. 建筑平面户型图弹窗 (692x438) ---
	map_modal = UI.PocketShellPanel.new(false, 14, 14, 12)
	map_modal.visible = false
	map_modal.anchor_left = 0.5
	map_modal.anchor_right = 0.5
	map_modal.anchor_top = 0.5
	map_modal.anchor_bottom = 0.5
	map_modal.offset_left = -346.0
	map_modal.offset_right = 346.0
	map_modal.offset_top = -219.0
	map_modal.offset_bottom = 219.0
	map_modal.pivot_offset = Vector2(346.0, 219.0)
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

	map_title_lbl = UI.make_label("山谷户型图", UI.COL_LIGHT_TEXT, 14)
	map_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_head.add_child(map_title_lbl)

	var btn_map_close := UI.PocketKeyButton.new("close", "关闭", false, "normal", Vector2(32, 32), true)
	btn_map_close.pressed.connect(func() -> void: open_modal(""))
	map_head.add_child(btn_map_close)

	var map_body := HBoxContainer.new()
	map_body.add_theme_constant_override("separation", 12)
	map_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_vbox.add_child(map_body)

	# 左侧无框轻盈目录 (隐藏原生灰滚动条，保留滚轮流畅滚动)
	var nav_scroll := ScrollContainer.new()
	nav_scroll.custom_minimum_size = Vector2(146, 358)
	nav_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	nav_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	map_body.add_child(nav_scroll)

	map_nav_vbox = VBoxContainer.new()
	map_nav_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_nav_vbox.add_theme_constant_override("separation", 3)
	nav_scroll.add_child(map_nav_vbox)

	var map_lcd := UI.PocketLcdPanel.new(false, 10, 8, 8)
	map_lcd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_body.add_child(map_lcd)

	floorplan_canvas = FloorplanCanvas.new()
	floorplan_canvas.hud = self
	floorplan_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	floorplan_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	floorplan_canvas.room_clicked.connect(_on_floorplan_room_clicked)
	map_lcd.add_child(floorplan_canvas)

	# --- B. 串门车票明信片弹窗 (616x366) ---
	visit_modal = UI.PocketShellPanel.new(false, 14, 14, 12)
	visit_modal.visible = false
	visit_modal.anchor_left = 0.5
	visit_modal.anchor_right = 0.5
	visit_modal.anchor_top = 0.5
	visit_modal.anchor_bottom = 0.5
	visit_modal.offset_left = -308.0
	visit_modal.offset_right = 308.0
	visit_modal.offset_top = -169.0
	visit_modal.offset_bottom = 169.0
	visit_modal.pivot_offset = Vector2(308.0, 169.0)
	add_child(visit_modal)

	var vis_vbox := VBoxContainer.new()
	vis_vbox.add_theme_constant_override("separation", 10)
	visit_modal.add_child(vis_vbox)

	var vis_head := HBoxContainer.new()
	vis_head.add_theme_constant_override("separation", 8)
	vis_head.alignment = BoxContainer.ALIGNMENT_CENTER
	vis_vbox.add_child(vis_head)

	var vis_ic := TextureRect.new()
	vis_ic.custom_minimum_size = Vector2(24, 24)
	vis_ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	vis_ic.texture = UI.get_icon("train", UI.COL_LIGHT_TEXT, 24)
	vis_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	vis_head.add_child(vis_ic)

	var vis_title := UI.make_label("串门车票", UI.COL_LIGHT_TEXT, 14)
	vis_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vis_head.add_child(vis_title)

	btn_visit_import = UI.PocketKeyButton.new("folder", "从剪贴板导入房间", false, "normal", Vector2(34, 32), true)
	btn_visit_import.pressed.connect(_import_guest_bundle_from_clipboard_or_disk)
	vis_head.add_child(btn_visit_import)

	btn_visit_share = UI.PocketKeyButton.new("share", "生成当前房间车票", false, "normal", Vector2(34, 32), true)
	btn_visit_share.pressed.connect(_share_current_home_bundle)
	vis_head.add_child(btn_visit_share)

	var btn_vis_close := UI.PocketKeyButton.new("close", "关闭", false, "normal", Vector2(32, 32), true)
	btn_vis_close.pressed.connect(func() -> void: open_modal(""))
	vis_head.add_child(btn_vis_close)

	var vis_lcd := UI.PocketLcdPanel.new(false, 10, 12, 10)
	vis_lcd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vis_lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vis_vbox.add_child(vis_lcd)

	var vis_scroll := ScrollContainer.new()
	vis_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vis_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vis_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vis_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	vis_scroll.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				vis_scroll.scroll_horizontal = maxi(0, vis_scroll.scroll_horizontal - 96)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				vis_scroll.scroll_horizontal += 96
	)
	vis_lcd.add_child(vis_scroll)

	visit_cards_hbox = HBoxContainer.new()
	visit_cards_hbox.add_theme_constant_override("separation", 14)
	visit_cards_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vis_scroll.add_child(visit_cards_hbox)


func open_modal(kind: String) -> void:
	if kind == active_modal:
		return
	if not kind.is_empty() and is_resident_card_open:
		set_resident_card_open(false)
	active_modal = kind
	UI.play_sfx("drawer", self)
	btn_dock_map.set_active_mint(active_modal == "map")
	btn_dock_visit.set_active_mint(active_modal == "visit")

	if is_instance_valid(_modal_tw):
		_modal_tw.kill()

	if active_modal.is_empty():
		_modal_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_modal_tw.tween_property(modal_backdrop, "modulate:a", 0.0, 0.13)
		for m in [map_modal, visit_modal]:
			if m.visible:
				_modal_tw.tween_property(m, "modulate:a", 0.0, 0.12)
				_modal_tw.tween_property(m, "scale", Vector2(0.97, 0.97), 0.12)
		_modal_tw.set_parallel(false)
		_modal_tw.tween_callback(func() -> void:
			if active_modal.is_empty():
				modal_backdrop.visible = false
				map_modal.visible = false
				visit_modal.visible = false
		)
		return

	modal_backdrop.visible = true
	modal_backdrop.modulate.a = 0.0
	var target_panel: UI.PocketShellPanel = map_modal if active_modal == "map" else visit_modal
	var other_panel: UI.PocketShellPanel = visit_modal if active_modal == "map" else map_modal
	other_panel.visible = false

	if active_modal == "map":
		_sync_selected_home_from_current_scene()
		_rebuild_map_modal()
	else:
		_rebuild_visit_modal()

	target_panel.visible = true
	target_panel.modulate.a = 0.0
	target_panel.scale = Vector2(0.96, 0.96)

	_modal_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_modal_tw.tween_property(modal_backdrop, "modulate:a", 1.0, 0.18)
	_modal_tw.tween_property(target_panel, "modulate:a", 1.0, 0.21)
	_modal_tw.tween_property(target_panel, "scale", Vector2.ONE, 0.21)


func _sync_selected_home_from_current_scene() -> void:
	if scene_loader == null or world_topology == null:
		return
	var cur := scene_loader.current_scene_path
	if cur.is_empty() or cur.begins_with("guest://"):
		return
	if not scene_loader.is_indoor_scene:
		selected_map_home_key = "__outdoor__"
		return
	for hk in HOME_ORDER:
		var hp := ValleyWorldTopology.home_path(hk)
		if cur == hp or cur.begins_with("interior://" + hk + "/"):
			selected_map_home_key = hk
			return
	if world_topology.home_keys.has(cur):
		selected_map_home_key = String(world_topology.home_keys[cur])


func _rebuild_map_modal() -> void:
	if map_nav_vbox == null or world_topology == null:
		return
	for c in map_nav_vbox.get_children():
		c.queue_free()

	var out_row := MapDirectoryRow.new("tree", "户外山谷", selected_map_home_key == "__outdoor__")
	out_row.pressed.connect(func() -> void:
		UI.play_sfx("tab", self)
		selected_map_home_key = "__outdoor__"
		_rebuild_map_modal()
	)
	map_nav_vbox.add_child(out_row)

	var rule := PixelDottedRule.new(UI.COL_LIGHT_RULE)
	rule.custom_minimum_size = Vector2(0, 4)
	map_nav_vbox.add_child(rule)

	for hk in HOME_ORDER:
		if not ValleyWorldTopology.HOMES.has(hk):
			continue
		var info: Dictionary = ValleyWorldTopology.HOMES[hk]
		var title_s := String(info.get("title", hk))
		var is_sel := (selected_map_home_key == hk)
		var h_row := MapDirectoryRow.new("home", title_s, is_sel)
		var cap_hk := hk
		h_row.pressed.connect(func() -> void:
			UI.play_sfx("tab", self)
			selected_map_home_key = cap_hk
			_rebuild_map_modal()
		)
		map_nav_vbox.add_child(h_row)

	if selected_map_home_key == "__outdoor__":
		map_title_lbl.text = "山谷漫游地图"
	else:
		var h_info: Dictionary = ValleyWorldTopology.HOMES.get(selected_map_home_key, {})
		map_title_lbl.text = String(h_info.get("title", "建筑户型图"))
	floorplan_canvas.rebuild_layout(selected_map_home_key)


func _on_floorplan_room_clicked(target_path: String) -> void:
	if target_path.is_empty() or game == null:
		return
	UI.play_sfx("press", self)
	open_modal("")
	_transition_to_scene_path(target_path)


func _transition_to_scene_path(target_path: String) -> void:
	if game == null:
		return
	if is_instance_valid(_wipe_tw):
		_wipe_tw.kill()
	room_wipe_rect.visible = true
	room_wipe_rect.modulate.a = 0.0
	_wipe_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_wipe_tw.tween_property(room_wipe_rect, "modulate:a", 0.88, 0.09)
	_wipe_tw.tween_callback(func() -> void:
		game.call("load_scene_by_path", target_path)
		sync_all_state()
	)
	_wipe_tw.tween_property(room_wipe_rect, "modulate:a", 0.0, 0.14)
	_wipe_tw.tween_callback(func() -> void:
		room_wipe_rect.visible = false
	)


func _return_home_from_guest() -> void:
	if game == null or world_topology == null:
		return
	var ws: Variant = game.get("world_session")
	var back_path := ""
	if ws != null and not String(ws.get("active_scene")).is_empty() and not String(ws.get("active_scene")).begins_with("guest://"):
		back_path = String(ws.get("active_scene"))
	else:
		back_path = world_topology.get_path_at(int(game.get("current_scene_idx")))
	_transition_to_scene_path(back_path)


func _capture_live_room_snapshot_img() -> Image:
	var sub_vp: SubViewport = game.get("sub_viewport") as SubViewport if game != null else null
	if sub_vp != null and sub_vp.get_texture() != null:
		var raw_img := sub_vp.get_texture().get_image()
		if raw_img != null and not raw_img.is_empty():
			var snap := raw_img.duplicate() as Image
			# Replace any near-black void letterbox around indoor rooms with warm cocoa #332926
			for py in range(snap.get_height()):
				for px in range(snap.get_width()):
					var c := snap.get_pixel(px, py)
					if c.r8 < 26 and c.g8 < 22 and c.b8 < 22:
						snap.set_pixel(px, py, Color("#332926"))
			snap.resize(204, 126, Image.INTERPOLATE_NEAREST)
			return snap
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
		return ImageTexture.create_from_image(img)
	return null


func _rebuild_visit_modal() -> void:
	if visit_cards_hbox == null or game == null:
		return
	for c in visit_cards_hbox.get_children():
		c.queue_free()

	# 1. 精选好友车票 (唯一默认 Coral 主行动点)：桃桃的手作花房小院
	var momo_card := PostcardTicketControl.new(
		"桃桃的手作花房小院",
		"桃桃 · 樱花木桌与留声机",
		"clover",
		_momo_preview_cache,
		true, # is_primary_featured (单主色规则!)
		scene_loader.character_registry if scene_loader != null else null,
		func() -> void:
			open_modal("")
			_visit_bundle_with_wipe(game.call("_build_visited_atelier_guest_home_bundle"), true)
	)
	visit_cards_hbox.add_child(momo_card)

	# 2. 扫描本地保存或收到的 user://home_bundles/*.json 明信片包 (带真实房间微缩像素快照!)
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
				var h_title := String(ow.get("home_title", f_item.get_basename()))
				var raw_author := String(ow.get("author_id", "好友"))
				var a_name := "山谷主人 · 实景留影" if raw_author in ["pocket_host", "山谷主人"] else raw_author
				var snap_tex := _decode_bundle_preview_tex(pd)
				if snap_tex == null:
					var live_snap := _capture_live_room_snapshot_img()
					if live_snap != null:
						snap_tex = ImageTexture.create_from_image(live_snap)
				var cap_pd := pd
				var u_card := PostcardTicketControl.new(
					h_title,
					a_name,
					"asya",
					snap_tex,
					false, # 次要车票默认使用克制浅米色键帽，悬停才浮起响应
					scene_loader.character_registry if scene_loader != null else null,
					func() -> void:
						open_modal("")
						_visit_bundle_with_wipe(cap_pd, false)
				)
				visit_cards_hbox.add_child(u_card)


func _visit_bundle_with_wipe(bundle: Dictionary, is_momo_featured: bool = false) -> void:
	if game == null or bundle.is_empty():
		return
	if is_instance_valid(_wipe_tw):
		_wipe_tw.kill()
	room_wipe_rect.visible = true
	room_wipe_rect.modulate.a = 0.0
	_wipe_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_wipe_tw.tween_property(room_wipe_rect, "modulate:a", 0.90, 0.09)
	_wipe_tw.tween_callback(func() -> void:
		game.call("visit_home_bundle_dict", bundle, false)
		sync_all_state()
		if is_momo_featured:
			call_deferred("_cache_momo_live_preview_later")
	)
	_wipe_tw.tween_property(room_wipe_rect, "modulate:a", 0.0, 0.15)
	_wipe_tw.tween_callback(func() -> void:
		room_wipe_rect.visible = false
	)


func _cache_momo_live_preview_later() -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var snap := _capture_live_room_snapshot_img()
	if snap != null:
		_momo_preview_cache = ImageTexture.create_from_image(snap)


func _share_current_home_bundle() -> void:
	if scene_loader == null or game == null:
		return
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog
	if cat == null:
		return
	var cur_title := _clean_scene_title(scene_loader.current_scene_path)
	var bundle := ValleyHomePackage.export_portable_home_bundle_v2(
		scene_loader,
		cat,
		{"author_id": "山谷主人", "home_title": cur_title},
		true
	)
	# 将真实 3D 房间微缩像素快照直接编码进明信片家园包!
	var snap_img := _capture_live_room_snapshot_img()
	if snap_img != null:
		bundle["preview_png_b64"] = Marshalls.raw_to_base64(snap_img.save_png_to_buffer())

	var j_str := JSON.stringify(bundle, "  ", false)
	DisplayServer.clipboard_set(j_str)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://home_bundles"))
	var stamp := Time.get_unix_time_from_system()
	ValleySceneLoader.write_json_file("user://home_bundles/room_%d.home.json" % stamp, bundle)
	btn_visit_share.flash_checkmark(1.3)
	_rebuild_visit_modal()


func _import_guest_bundle_from_clipboard_or_disk() -> void:
	var raw := DisplayServer.clipboard_get().strip_edges()
	if not raw.begins_with("{") and FileAccess.file_exists("user://ugc_agent_bridge.json"):
		raw = FileAccess.get_file_as_string("user://ugc_agent_bridge.json").strip_edges()
	if not raw.begins_with("{"):
		return
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		var pd: Dictionary = parsed
		if pd.has("scene") or pd.has("blocks"):
			btn_visit_import.flash_checkmark(1.1)
			open_modal("")
			_visit_bundle_with_wipe(pd, false)


# =============================================================================
# 4. 相机取景器与 -2.4° 微倾角化学显影拍立得
# =============================================================================
func _build_camera_overlay() -> void:
	camera_overlay = CameraViewfinderOverlay.new()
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
	cam_bar_shell.offset_left = -88.0
	cam_bar_shell.offset_right = 88.0
	cam_bar_shell.offset_top = -EDGE_MARGIN - 56.0
	cam_bar_shell.offset_bottom = -EDGE_MARGIN
	add_child(cam_bar_shell)

	var c_hbox := HBoxContainer.new()
	c_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	c_hbox.add_theme_constant_override("separation", 10)
	cam_bar_shell.add_child(c_hbox)

	btn_cam_light = UI.PocketKeyButton.new("sun", "切换光线", true, "normal", Vector2(40, 40), true)
	btn_cam_light.pressed.connect(func() -> void:
		if game != null:
			game.call("_apply_time_of_day", int(game.get("time_preset")) + 1)
			sync_top_bar()
	)
	c_hbox.add_child(btn_cam_light)

	btn_cam_shutter = UI.PocketKeyButton.new("camera", "按下快门", true, "coral", Vector2(54, 42), true)
	btn_cam_shutter.enable_sfx = false # 快门由双段机械快门声接管
	btn_cam_shutter.pressed.connect(_capture_polaroid_photo)
	c_hbox.add_child(btn_cam_shutter)

	btn_cam_close = UI.PocketKeyButton.new("close", "退出相机", true, "normal", Vector2(40, 40), true)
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

	polaroid_caption_lbl = UI.make_label("晴风山谷 · 10:30", UI.COL_LIGHT_TEXT, 11)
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


func set_camera_mode(enable: bool) -> void:
	if is_camera_mode == enable:
		return
	is_camera_mode = enable
	UI.play_sfx("drawer", self)
	if is_camera_mode:
		open_modal("")
		set_resident_card_open(false)
	camera_overlay.visible = is_camera_mode
	cam_bar_shell.visible = is_camera_mode
	if is_camera_mode:
		camera_overlay.modulate.a = 0.0
		cam_bar_shell.modulate.a = 0.0
		var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(camera_overlay, "modulate:a", 1.0, 0.18)
		tw.tween_property(cam_bar_shell, "modulate:a", 1.0, 0.18)
	sync_all_state()


func _capture_polaroid_photo() -> void:
	if game == null:
		return
	UI.play_sfx("shutter", self)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://postcards"))
	camera_overlay.visible = false
	cam_bar_shell.visible = false
	top_left_shell.visible = false
	top_right_portrait_btn.visible = false
	bottom_dock_shell.visible = false
	polaroid_card.visible = false

	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	var shot_img := get_viewport().get_texture().get_image()
	var stamp := Time.get_unix_time_from_system()
	shot_img.save_png("user://postcards/pocket_mai_%d.png" % stamp)

	if is_camera_mode:
		camera_overlay.visible = true
		cam_bar_shell.visible = true
	else:
		sync_all_state()

	# 暖白快门闪光
	shutter_flash_rect.visible = true
	shutter_flash_rect.modulate.a = 0.88
	var ftw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	ftw.tween_property(shutter_flash_rect, "modulate:a", 0.0, 0.24)
	ftw.tween_callback(func() -> void: shutter_flash_rect.visible = false)

	# 左下 -2.4° 拍立得相纸上浮 + 暖褐底片化学显影渐变!
	var thumb_img := shot_img.duplicate() as Image
	thumb_img.resize(344, 216, Image.INTERPOLATE_NEAREST)
	polaroid_img_rect.texture = ImageTexture.create_from_image(thumb_img)
	var r_title := _clean_scene_title(scene_loader.current_scene_path if scene_loader != null else "")
	var clk := _format_clock_str(float(game.get("solar_hour")))
	polaroid_caption_lbl.text = "%s · %s" % [r_title, clk]

	if is_instance_valid(_polaroid_tw):
		_polaroid_tw.kill()
	if is_instance_valid(_veil_tw):
		_veil_tw.kill()

	polaroid_card.visible = true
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
	_polaroid_tw.tween_callback(func() -> void: polaroid_card.visible = false)


# =============================================================================
# 5. 全局状态同步与键盘返回处理
# =============================================================================
func sync_all_state() -> void:
	var wb_open := workbench != null and workbench.is_open
	if wb_open:
		if not active_modal.is_empty():
			active_modal = ""
			modal_backdrop.visible = false
			map_modal.visible = false
			visit_modal.visible = false
		if is_resident_card_open:
			is_resident_card_open = false
			resident_card.visible = false
		if is_camera_mode:
			is_camera_mode = false
			camera_overlay.visible = false
			cam_bar_shell.visible = false

	var show_everyday := (not wb_open) and (not is_camera_mode)
	top_left_shell.visible = show_everyday
	top_right_portrait_btn.visible = show_everyday
	bottom_dock_shell.visible = show_everyday

	sync_top_bar()
	_reposition_bottom_dock()
	if is_resident_card_open:
		_refresh_resident_card_contents()


func sync_top_bar() -> void:
	if scene_loader == null or game == null:
		return
	var cur_path := scene_loader.current_scene_path
	var is_guest := cur_path.begins_with("guest://")
	var is_in := scene_loader.is_indoor_scene

	place_icon_rect.texture = UI.get_icon("train" if is_guest else ("home" if is_in else "tree"), UI.COL_LIGHT_TEXT, 24)
	place_title_lbl.text = _clean_scene_title(cur_path)

	var hr := float(game.get("solar_hour"))
	var t_icon := _time_icon_for_hour(hr)
	time_btn.icon_name = t_icon
	time_btn.display_label = _format_clock_str(hr)
	time_btn.queue_redraw()
	if btn_cam_light != null:
		btn_cam_light.set_icon_and_tip(t_icon, "切换光线")

	guest_camera_btn.visible = is_guest
	guest_home_btn.visible = is_guest
	if btn_dock_build != null:
		btn_dock_build.visible = not is_guest

	var act := _resolve_active_resident()
	var face_cid := act.char_id if act != null else "marina"
	top_right_portrait_btn.custom_face_tex = UI.get_character_face_icon(scene_loader.character_registry, face_cid)
	top_right_portrait_btn.tooltip_text = _char_display_name(face_cid)
	top_right_portrait_btn.queue_redraw()
	portrait_online_dot.visible = (act != null)


func handle_escape_shortcut() -> bool:
	if is_camera_mode:
		set_camera_mode(false)
		return true
	if not active_modal.is_empty():
		open_modal("")
		return true
	if is_resident_card_open:
		set_resident_card_open(false)
		return true
	return false


func on_resident_clicked_in_world(act: ValleyResidentActor) -> void:
	if act == null or not is_instance_valid(act):
		return
	selected_resident_id = act.char_id
	sync_top_bar()
	if is_resident_card_open:
		_refresh_resident_card_contents()
	else:
		set_resident_card_open(true, act)


# =============================================================================
# 辅助像素小组件：阶梯胶囊轨道、像素虚线、手帐事件徽章、无框地图目录行
# =============================================================================
class SteppedRailControl extends Control:
	func _draw() -> void:
		var w := roundf(size.x)
		var h := roundf(size.y)
		draw_rect(Rect2(2, 0, w - 4, h), UI.COL_LIGHT_RULE, true)
		draw_rect(Rect2(0, 2, w, h - 4), UI.COL_LIGHT_RULE, true)
		draw_rect(Rect2(2, 2, w - 4, h - 4), Color("#DFD7C4"), true)


class SteppedPillControl extends Control:
	func _draw() -> void:
		var w := roundf(size.x)
		var h := roundf(size.y)
		draw_rect(Rect2(2, 0, w - 4, h), UI.COL_INK, true)
		draw_rect(Rect2(0, 2, w, h - 4), UI.COL_INK, true)
		draw_rect(Rect2(2, 2, w - 4, h - 4), UI.COL_MINT, true)
		draw_rect(Rect2(4, 2, w - 8, 2), UI.COL_MINT_HI, true)


class PixelDottedRule extends Control:
	var rule_col: Color
	func _init(c: Color = Color("#D6D0C0")) -> void:
		rule_col = c
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var x := 2.0
		while x < size.x - 4.0:
			draw_rect(Rect2(x, 1.0, 2.0, 1.0), rule_col, true)
			x += 5.0


class DiaryEventBadge extends Control:
	var icon_id: String
	func _init(p_ic: String) -> void:
		icon_id = p_ic
		custom_minimum_size = Vector2(20, 20)
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var chip_c := Color("#E5EFE3")
		var ink_c := Color("#36593E")
		match icon_id:
			"heart":
				chip_c = Color("#F7E3DA")
				ink_c = Color("#9D4B34")
			"cup":
				chip_c = Color("#F4E9D5")
				ink_c = Color("#7A522C")
			"book":
				chip_c = Color("#E2EAEF")
				ink_c = Color("#365468")
			"users":
				chip_c = Color("#EBE3F2")
				ink_c = Color("#57436B")
		draw_rect(Rect2(2, 0, 16, 20), UI.COL_LIGHT_LCD_RULE, true)
		draw_rect(Rect2(0, 2, 20, 16), UI.COL_LIGHT_LCD_RULE, true)
		draw_rect(Rect2(1, 1, 18, 18), chip_c, true)
		var tex := UI.get_icon(icon_id, ink_c, 12)
		if tex != null:
			draw_texture(tex, Vector2(4, 4))


class MapDirectoryRow extends Button:
	var icon_id: String
	var title_str: String
	var is_current: bool
	var _hovered: bool = false

	func _init(p_icon: String, p_title: String, p_cur: bool) -> void:
		icon_id = p_icon
		title_str = p_title
		is_current = p_cur
		custom_minimum_size = Vector2(138, 28)
		focus_mode = Control.FOCUS_NONE
		flat = true
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var empty_s := StyleBoxEmpty.new()
		for st in ["normal", "hover", "pressed", "focus"]:
			add_theme_stylebox_override(st, empty_s)
		mouse_entered.connect(func() -> void:
			_hovered = true
			if not is_current:
				UI.play_sfx("hover", self)
			queue_redraw()
		)
		mouse_exited.connect(func() -> void:
			_hovered = false
			queue_redraw()
		)

	func _draw() -> void:
		var w := roundf(size.x)
		var h := roundf(size.y)
		if is_current:
			draw_rect(Rect2(2, 0, w - 4, h), UI.COL_INK, true)
			draw_rect(Rect2(0, 2, w, h - 4), UI.COL_INK, true)
			draw_rect(Rect2(2, 2, w - 4, h - 4), UI.COL_MINT, true)
			draw_rect(Rect2(4, 2, w - 8, 2), UI.COL_MINT_HI, true)
		elif _hovered:
			draw_rect(Rect2(2, 1, w - 4, h - 2), Color("#E1D9C6"), true)

		var ic_col := UI.COL_MINT_INK if is_current else (UI.COL_LIGHT_TEXT if _hovered else UI.COL_LIGHT_DIM)
		var ic_tex := UI.get_icon(icon_id, ic_col, 12)
		if ic_tex != null:
			draw_texture(ic_tex, Vector2(8, roundf((h - 12.0) * 0.5)))

		var f := UI.get_pixel_font()
		if f != null:
			var tc := UI.COL_MINT_INK if is_current else UI.COL_LIGHT_TEXT
			var ty := roundf((h + f.get_ascent(12) - f.get_descent(12)) * 0.5)
			draw_string(f, Vector2(26, ty), title_str, HORIZONTAL_ALIGNMENT_LEFT, w - 32.0, 12, tc)


# =============================================================================
# 子组件 A：建筑级平面户型图画布 (双线外墙 + 90° 开门弧线 + 楼梯踏步 + 庭院树景)
# =============================================================================
class FloorplanCanvas extends Control:
	signal room_clicked(target_path: String)

	var hud: Control = null
	var home_key: String = "bldg_main_gable"
	var room_boxes: Array[Dictionary] = []
	var door_segments: Array[Dictionary] = []
	var stair_link: Dictionary = {}
	var hovered_idx: int = -1

	func _init() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		resized.connect(func() -> void: rebuild_layout(home_key))

	func rebuild_layout(p_home_key: String) -> void:
		home_key = p_home_key
		room_boxes.clear()
		door_segments.clear()
		stair_link.clear()
		hovered_idx = -1

		if hud == null or hud.get("world_topology") == null:
			queue_redraw()
			return

		var topo: ValleyWorldTopology = hud.get("world_topology") as ValleyWorldTopology
		var w := maxf(size.x, 470.0)
		var h := maxf(size.y, 338.0)

		if home_key == "__outdoor__":
			var cols := 3
			var cw := roundf((w - 52.0) / float(cols))
			var ch := 98.0
			for i in range(OUTDOOR_INDICES.size()):
				var s_idx := OUTDOOR_INDICES[i]
				if s_idx < 0 or s_idx >= ValleyWorldTopology.BUILTIN_SCENES.size():
					continue
				var sd: Dictionary = ValleyWorldTopology.BUILTIN_SCENES[s_idx]
				var r := i / cols
				var c := i % cols
				var rect := Rect2(Vector2(16.0 + float(c) * (cw + 10.0), 42.0 + float(r) * (ch + 14.0)), Vector2(cw, ch))
				room_boxes.append({
					"path": String(sd["path"]),
					"label": String(sd["title"]),
					"tag": "山谷景点",
					"rect": rect,
					"is_outdoor": true
				})
			_center_floorplan_elements(w, h)
			queue_redraw()
			return

		if not ValleyWorldTopology.HOMES.has(home_key):
			queue_redraw()
			return

		var info: Dictionary = ValleyWorldTopology.HOMES[home_key]
		var main_path := ValleyWorldTopology.home_path(home_key)
		var has_2f := topo.stair_targets.has(main_path)

		# 1F 主厅与侧厢建筑比例平面
		var f1_cx := w * (0.33 if has_2f else 0.50)
		var f1_cy := h * 0.48
		var main_rect := Rect2(Vector2(f1_cx - 84.0, f1_cy - 56.0), Vector2(168.0, 112.0))
		room_boxes.append({
			"path": main_path,
			"label": "主厅",
			"tag": "1F",
			"rect": main_rect,
			"is_outdoor": false
		})

		var doors_1f: Array = topo.room_doors.get(main_path, [])
		for dv in doors_1f:
			if not (dv is Dictionary):
				continue
			var dd: Dictionary = dv
			var side := String(dd.get("side", "right"))
			var r_rect := Rect2()
			var d_p0 := Vector2.ZERO
			var d_p1 := Vector2.ZERO
			if side == "left":
				r_rect = Rect2(Vector2(main_rect.position.x - 122.0, f1_cy - 44.0), Vector2(108.0, 88.0))
				d_p0 = Vector2(r_rect.end.x, f1_cy)
				d_p1 = Vector2(main_rect.position.x, f1_cy)
			elif side == "right":
				r_rect = Rect2(Vector2(main_rect.end.x + 14.0, f1_cy - 44.0), Vector2(108.0, 88.0))
				d_p0 = Vector2(main_rect.end.x, f1_cy)
				d_p1 = Vector2(r_rect.position.x, f1_cy)
			else:
				r_rect = Rect2(Vector2(f1_cx - 60.0, main_rect.position.y - 96.0), Vector2(120.0, 82.0))
				d_p0 = Vector2(f1_cx, r_rect.end.y)
				d_p1 = Vector2(f1_cx, main_rect.position.y)
			room_boxes.append({
				"path": String(dd.get("target", "")),
				"label": String(dd.get("name", "侧室")),
				"tag": "1F",
				"rect": r_rect,
				"is_outdoor": false
			})
			door_segments.append({"p0": d_p0, "p1": d_p1, "orient": "h" if side in ["left", "right"] else "v"})

		# 1F 前门户外庭院出口
		var out_idx := int(info.get("outside", 0))
		if out_idx >= 0 and out_idx < ValleyWorldTopology.BUILTIN_SCENES.size():
			var out_sd: Dictionary = ValleyWorldTopology.BUILTIN_SCENES[out_idx]
			var out_rect := Rect2(Vector2(f1_cx - 78.0, main_rect.end.y + 18.0), Vector2(156.0, 68.0))
			room_boxes.append({
				"path": String(out_sd["path"]),
				"label": String(out_sd["title"]),
				"tag": "前院",
				"rect": out_rect,
				"is_outdoor": true
			})
			door_segments.append({"p0": Vector2(f1_cx, main_rect.end.y), "p1": Vector2(f1_cx, out_rect.position.y), "orient": "v"})

		# 2F 二楼平面区
		if has_2f:
			var upper_path := String(topo.stair_targets[main_path])
			var f2_cx := w * 0.78
			var f2_cy := h * 0.34
			var up_rect := Rect2(Vector2(f2_cx - 68.0, f2_cy - 43.0), Vector2(136.0, 86.0))
			var up_short := String(hud.call("_clean_scene_title", upper_path))
			room_boxes.append({
				"path": upper_path,
				"label": up_short,
				"tag": "2F",
				"rect": up_rect,
				"is_outdoor": false
			})
			stair_link = {
				"p0": Vector2(main_rect.end.x - 10.0, main_rect.position.y + 18.0),
				"p1": Vector2(up_rect.position.x, up_rect.position.y + 26.0)
			}
			var doors_2f: Array = topo.room_doors.get(upper_path, [])
			for idx2 in range(doors_2f.size()):
				var d2: Dictionary = doors_2f[idx2]
				var w2 := 64.0 if doors_2f.size() > 1 else 136.0
				var r2_rect := Rect2(
					Vector2(f2_cx - 68.0 + float(idx2) * 72.0, up_rect.end.y + 16.0),
					Vector2(w2, 68.0)
				)
				room_boxes.append({
					"path": String(d2.get("target", "")),
					"label": String(d2.get("name", "二楼侧室")),
					"tag": "2F",
					"rect": r2_rect,
					"is_outdoor": false
				})
				door_segments.append({
					"p0": Vector2(r2_rect.get_center().x, up_rect.end.y),
					"p1": Vector2(r2_rect.get_center().x, r2_rect.position.y),
					"orient": "v"
				})

		_center_floorplan_elements(w, h)
		queue_redraw()

	func _center_floorplan_elements(w: float, h: float) -> void:
		if room_boxes.is_empty():
			return
		var bounds: Rect2 = room_boxes[0]["rect"]
		for rb_v in room_boxes:
			bounds = bounds.merge(rb_v["rect"] as Rect2)
		var shift := (Vector2(w * 0.5, h * 0.51) - bounds.get_center()).round()
		for i_rb in range(room_boxes.size()):
			var r0: Rect2 = room_boxes[i_rb]["rect"]
			room_boxes[i_rb]["rect"] = Rect2(r0.position + shift, r0.size)
		for i_ds in range(door_segments.size()):
			door_segments[i_ds]["p0"] = (door_segments[i_ds]["p0"] as Vector2) + shift
			door_segments[i_ds]["p1"] = (door_segments[i_ds]["p1"] as Vector2) + shift
		if not stair_link.is_empty():
			stair_link["p0"] = (stair_link["p0"] as Vector2) + shift
			stair_link["p1"] = (stair_link["p1"] as Vector2) + shift

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var mp := (event as InputEventMouseMotion).position
			var hit := -1
			for i in range(room_boxes.size()):
				if (room_boxes[i]["rect"] as Rect2).has_point(mp):
					hit = i
					break
			if hit != hovered_idx:
				hovered_idx = hit
				if hit >= 0 and hud != null:
					UI.play_sfx("hover", hud)
				queue_redraw()
		elif event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mp2 := (event as InputEventMouseButton).position
			for i in range(room_boxes.size()):
				var rb: Dictionary = room_boxes[i]
				if (rb["rect"] as Rect2).has_point(mp2):
					emit_signal("room_clicked", String(rb["path"]))
					accept_event()
					return

	func _draw_architectural_room(box_r: Rect2, is_cur: bool, is_hov: bool, is_out: bool) -> void:
		var x := roundf(box_r.position.x)
		var y := roundf(box_r.position.y)
		var w := roundf(box_r.size.x)
		var h := roundf(box_r.size.y)

		if is_out:
			# 庭院景观区：虚线石围栏 + 草坪淡底 + 小树冠与汀步石
			var lawn_fill := UI.COL_MINT if is_cur else (Color("#EEF4E3") if is_hov else Color("#E5ECD8"))
			draw_rect(Rect2(x + 2, y + 2, w - 4, h - 4), lawn_fill, true)
			draw_rect(Rect2(x, y, w, h), Color("#7D8C70"), false, 2.0)
			# 角落像素小树丛
			var tree_c := Color("#A5C58E") if not is_cur else Color("#6FB382")
			draw_circle(Vector2(x + 14, y + h - 14), 6.0, tree_c)
			draw_circle(Vector2(x + 22, y + h - 11), 4.5, tree_c)
			draw_circle(Vector2(x + w - 15, y + h - 14), 6.0, tree_c)
			# 中轴汀步石点
			for si in range(3):
				draw_rect(Rect2(x + w * 0.5 - 4 + float(si - 1) * 3.0, y + 6 + float(si) * 6.0, 5, 3), Color("#C7BFA9"), true)
			return

		# 室内建筑双线承重墙 (2px 外墨线 + 3px 墙体填充腔 + 1px 内壁线)
		var wall_cavity := Color("#6E9E7A") if is_cur else Color("#CFC5AF")
		var floor_fill := UI.COL_MINT if is_cur else (Color("#FFFDF7") if is_hov else Color("#F4EFE3"))
		var plank_line := Color(0.20, 0.36, 0.24, 0.14) if is_cur else Color(0.45, 0.37, 0.28, 0.11)

		draw_rect(Rect2(x, y, w, h), UI.COL_INK, true)
		draw_rect(Rect2(x + 2, y + 2, w - 4, h - 4), wall_cavity, true)
		draw_rect(Rect2(x + 5, y + 5, w - 10, h - 10), Color("#8D8170") if not is_cur else UI.COL_MINT_INK, true)
		draw_rect(Rect2(x + 6, y + 6, w - 12, h - 12), floor_fill, true)

		# 室内木地板细横纹
		var py := y + 18.0
		while py < y + h - 10.0:
			draw_line(Vector2(x + 8, py), Vector2(x + w - 8, py), plank_line, 1.0)
			py += 12.0

	func _draw_doorway_with_swing(ds: Dictionary) -> void:
		var p0: Vector2 = ds["p0"]
		var p1: Vector2 = ds["p1"]
		var orient := String(ds.get("orient", "h"))
		var mid := ((p0 + p1) * 0.5).round()

		# 走廊门槛底垫 (打断双线墙洞)
		if orient == "h":
			var x_min := minf(p0.x, p1.x) - 6.0
			var span_w := absf(p1.x - p0.x) + 12.0
			draw_rect(Rect2(x_min, mid.y - 8.0, span_w, 16.0), Color("#EFE7D6"), true)
			draw_line(Vector2(x_min, mid.y - 8.0), Vector2(x_min + span_w, mid.y - 8.0), UI.COL_INK, 2.0)
			draw_line(Vector2(x_min, mid.y + 8.0), Vector2(x_min + span_w, mid.y + 8.0), UI.COL_INK, 2.0)
			# 建筑平面 90° 开门扇与扫掠弧线
			var hinge := Vector2(mid.x, mid.y - 7.0)
			draw_line(hinge, hinge + Vector2(0, 14.0), Color("#C9B99F"), 1.0)
			draw_line(hinge, hinge + Vector2(13.0, 0.0), UI.COL_CORAL, 2.0)
			draw_arc(hinge, 13.0, 0.0, PI * 0.5, 10, Color(0.85, 0.48, 0.32, 0.75), 1.5)
		else:
			var y_min := minf(p0.y, p1.y) - 6.0
			var span_h := absf(p1.y - p0.y) + 12.0
			draw_rect(Rect2(mid.x - 9.0, y_min, 18.0, span_h), Color("#EFE7D6"), true)
			draw_line(Vector2(mid.x - 9.0, y_min), Vector2(mid.x - 9.0, y_min + span_h), UI.COL_INK, 2.0)
			draw_line(Vector2(mid.x + 9.0, y_min), Vector2(mid.x + 9.0, y_min + span_h), UI.COL_INK, 2.0)
			var hinge_v := Vector2(mid.x - 8.0, mid.y)
			draw_line(hinge_v, hinge_v + Vector2(16.0, 0.0), Color("#C9B99F"), 1.0)
			draw_line(hinge_v, hinge_v + Vector2(0.0, -14.0), UI.COL_CORAL, 2.0)
			draw_arc(hinge_v, 14.0, -PI * 0.5, 0.0, 10, Color(0.85, 0.48, 0.32, 0.75), 1.5)

	func _draw_staircase_symbol(sp0: Vector2, sp1: Vector2, f: Font) -> void:
		var mid := Vector2(roundf((sp0.x + sp1.x) * 0.5), roundf(sp1.y))
		draw_dashed_line(sp0, Vector2(mid.x - 16.0, sp0.y), UI.COL_LIGHT_DIM, 2.0, 4.0)
		# 绘制建筑楼梯踏步盒 (5 级横阶 + 上楼箭头)
		var st_r := Rect2(Vector2(mid.x - 14.0, minf(sp0.y, sp1.y) - 4.0), Vector2(24.0, 32.0))
		draw_rect(st_r, Color("#EFE8D8"), true)
		draw_rect(st_r, UI.COL_INK, false, 2.0)
		for ti in range(1, 5):
			var ty := st_r.position.y + float(ti) * (st_r.size.y / 5.0)
			draw_line(Vector2(st_r.position.x + 2, ty), Vector2(st_r.end.x - 2, ty), UI.COL_LIGHT_DIM, 1.0)
		draw_line(Vector2(st_r.get_center().x, st_r.end.y - 4), Vector2(st_r.get_center().x, st_r.position.y + 4), UI.COL_CORAL, 1.5)
		draw_dashed_line(Vector2(st_r.end.x, sp1.y), sp1, UI.COL_LIGHT_DIM, 2.0, 4.0)
		if f != null:
			draw_string(f, Vector2(st_r.position.x + 2, st_r.position.y - 4), "楼梯", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UI.COL_LIGHT_DIM)

	func _draw() -> void:
		var f := UI.get_pixel_font()
		if f == null:
			return
		var loader: ValleySceneLoader = hud.get("scene_loader") as ValleySceneLoader if hud != null else null
		var cur_path := loader.current_scene_path if loader != null else ""

		# 右上角建筑指北针标尺
		var cx_n := roundf(size.x - 28.0)
		var cy_n := 22.0
		draw_circle(Vector2(cx_n, cy_n), 11.0, Color(0.85, 0.81, 0.73, 0.45))
		draw_line(Vector2(cx_n, cy_n + 6), Vector2(cx_n, cy_n - 6), UI.COL_INK, 2.0)
		draw_colored_polygon(PackedVector2Array([Vector2(cx_n, cy_n - 8), Vector2(cx_n - 4, cy_n - 2), Vector2(cx_n + 4, cy_n - 2)]), UI.COL_CORAL)
		draw_string(f, Vector2(cx_n - 18, cy_n + 4), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UI.COL_LIGHT_DIM)

		# 1F <-> 2F 建筑楼梯踏步符号
		if not stair_link.is_empty():
			_draw_staircase_symbol(stair_link["p0"], stair_link["p1"], f)

		# 房间建筑双线墙块
		for i in range(room_boxes.size()):
			var rb: Dictionary = room_boxes[i]
			var rect: Rect2 = rb["rect"]
			var r_path := String(rb["path"])
			var is_cur := (r_path == cur_path)
			var is_hov := (i == hovered_idx)
			var is_out := bool(rb.get("is_outdoor", false))

			var draw_r := rect.position + Vector2(0.0, -2.0 if is_hov else 0.0)
			var box_r := Rect2(draw_r, rect.size)
			_draw_architectural_room(box_r, is_cur, is_hov, is_out)

		# 在双线墙体上打通门洞并画 90° 开门弧线
		for ds in door_segments:
			_draw_doorway_with_swing(ds)

		# 房间名称、楼层角标与在场居民像素头像钉
		for i in range(room_boxes.size()):
			var rb: Dictionary = room_boxes[i]
			var rect: Rect2 = rb["rect"]
			var r_path := String(rb["path"])
			var is_cur := (r_path == cur_path)
			var is_hov := (i == hovered_idx)
			var box_r := Rect2(rect.position + Vector2(0.0, -2.0 if is_hov else 0.0), rect.size)

			var tag_s := String(rb.get("tag", ""))
			draw_string(f, box_r.position + Vector2(10, 19), tag_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UI.COL_LIGHT_DIM if not is_cur else UI.COL_MINT_INK)

			var lbl_s := String(rb.get("label", ""))
			var t_col := UI.COL_MINT_INK if is_cur else UI.COL_LIGHT_TEXT
			var t_sz := f.get_string_size(lbl_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var tx := box_r.position.x + maxf(10.0, (box_r.size.x - t_sz.x) * 0.5)
			var ty := box_r.position.y + box_r.size.y * 0.63
			draw_string(f, Vector2(roundf(tx), roundf(ty)), lbl_s, HORIZONTAL_ALIGNMENT_LEFT, box_r.size.x - 16.0, 12, t_col)

			if is_cur and loader != null:
				var reg := loader.character_registry
				var pin_x := box_r.end.x - 28.0
				for act in loader.resident_actors:
					if is_instance_valid(act):
						var f_tex := UI.get_character_face_icon(reg, act.char_id)
						if f_tex != null:
							draw_rect(Rect2(pin_x - 1.0, box_r.position.y + 7.0, 22.0, 22.0), UI.COL_INK, true)
							draw_rect(Rect2(pin_x, box_r.position.y + 8.0, 20.0, 20.0), Color("#FFFDF7"), true)
							draw_texture_rect(f_tex, Rect2(Vector2(pin_x, box_r.position.y + 8.0), Vector2(20, 20)), false)
							pin_x -= 22.0


# =============================================================================
# 子组件 B：实景微缩照 / 像素花房串门车票卡 (整卡可点 + 票根齿孔邮戳 + 单主色收敛)
# =============================================================================
class PostcardTicketControl extends Control:
	var on_visit_cb: Callable
	var is_featured: bool = false
	var _hovered: bool = false
	var _inner_box: VBoxContainer
	var _cta_btn: UI.PocketKeyButton

	func _init(
		home_title: String,
		host_subtitle: String,
		host_char_id: String,
		snapshot_tex: Texture2D,
		p_featured: bool,
		reg: ValleyCharacterRegistry,
		on_visit: Callable
	) -> void:
		on_visit_cb = on_visit
		is_featured = p_featured
		custom_minimum_size = Vector2(226, 232)
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

		_inner_box = VBoxContainer.new()
		_inner_box.position = Vector2(11, 10)
		_inner_box.size = Vector2(204, 212)
		_inner_box.add_theme_constant_override("separation", 8)
		_inner_box.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(_inner_box)

		var art := PostcardPhotoView.new(snapshot_tex)
		art.custom_minimum_size = Vector2(204, 126)
		_inner_box.add_child(art)

		var host_row := HBoxContainer.new()
		host_row.add_theme_constant_override("separation", 8)
		host_row.alignment = BoxContainer.ALIGNMENT_CENTER
		host_row.mouse_filter = Control.MOUSE_FILTER_PASS
		_inner_box.add_child(host_row)

		var face := TextureRect.new()
		face.custom_minimum_size = Vector2(26, 26)
		face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.texture = UI.get_character_face_icon(reg, host_char_id)
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host_row.add_child(face)

		var title_col := VBoxContainer.new()
		title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_col.add_theme_constant_override("separation", 1)
		title_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var t_lbl := UI.make_label(home_title, UI.COL_LIGHT_TEXT, 12)
		t_lbl.clip_text = true
		title_col.add_child(t_lbl)
		var sub_lbl := UI.make_label(host_subtitle, UI.COL_LIGHT_DIM, 10)
		sub_lbl.clip_text = true
		title_col.add_child(sub_lbl)
		host_row.add_child(title_col)

		# 严格单主色收敛: 仅精选首张或悬停时呈现主色，其余保持克制浅米色键帽
		var init_tone := "coral" if is_featured else "normal"
		_cta_btn = UI.PocketKeyButton.new("train", "出发拜访", false, init_tone, Vector2(204, 34), false, "出发拜访" if is_featured else "前往串门")
		_cta_btn.pressed.connect(on_visit_cb)
		_inner_box.add_child(_cta_btn)

		mouse_entered.connect(_on_ticket_hover.bind(true))
		mouse_exited.connect(_on_ticket_hover.bind(false))

	func _on_ticket_hover(state: bool) -> void:
		_hovered = state
		if state:
			UI.play_sfx("hover", self)
		_inner_box.position.y = 8.0 if _hovered else 10.0
		if not is_featured and _cta_btn != null:
			_cta_btn.tone = "mint" if _hovered else "normal"
			_cta_btn.queue_redraw()
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			UI.play_sfx("press", self)
			on_visit_cb.call()
			accept_event()

	func _draw() -> void:
		var y_off := -2.0 if _hovered else 0.0
		var w := roundf(size.x)
		var h := roundf(size.y - 4.0)

		# 暖调阶梯投影
		draw_rect(Rect2(4, 6, w - 8, h - 2), UI.COL_LIGHT_DROP, true)
		# 阶梯像素车票外框
		draw_rect(Rect2(4, y_off, w - 8, h), UI.COL_INK, true)
		draw_rect(Rect2(2, y_off + 2, w - 4, h - 4), UI.COL_INK, true)
		draw_rect(Rect2(0, y_off + 4, w, h - 8), UI.COL_INK, true)

		var card_bg := Color("#F7F2E6") if _hovered else UI.COL_LIGHT_SHELL
		draw_rect(Rect2(4, y_off + 2, w - 8, h - 5), card_bg, true)
		draw_rect(Rect2(2, y_off + 4, w - 4, h - 9), card_bg, true)
		draw_rect(Rect2(4, y_off + 2, w - 8, 2), UI.COL_LIGHT_SHELL_HI, true)

		# 车票腰线像素虚线与左右半圆齿孔缺口!
		var notch_y := roundf(y_off + 148.0)
		var x_dot := 12.0
		while x_dot < w - 12.0:
			draw_rect(Rect2(x_dot, notch_y, 3.0, 1.0), UI.COL_LIGHT_RULE, true)
			x_dot += 6.0

		# 左右票根打孔凹槽 (透出底层 LCD #FAF8F0 底色 + 暖墨描边)
		draw_rect(Rect2(0, notch_y - 5, 5, 10), UI.COL_INK, true)
		draw_rect(Rect2(0, notch_y - 3, 3, 6), UI.COL_LIGHT_LCD, true)
		draw_rect(Rect2(w - 5, notch_y - 5, 5, 10), UI.COL_INK, true)
		draw_rect(Rect2(w - 3, notch_y - 3, 3, 6), UI.COL_LIGHT_LCD, true)


class PostcardPhotoView extends Control:
	var snap_tex: Texture2D = null
	static var _pixel_atelier_tex: ImageTexture = null

	func _init(p_tex: Texture2D) -> void:
		snap_tex = p_tex
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	static func _get_pixel_atelier_illustration() -> ImageTexture:
		if _pixel_atelier_tex != null:
			return _pixel_atelier_tex
		# 102x63 原生像素花房小院插画 (2x 整数放大至 204x126): 樱花树、玻璃木花房、暖窗格、汀步石径与花坛
		var iw := 102
		var ih := 63
		var img := Image.create(iw, ih, false, Image.FORMAT_RGBA8)
		for y in range(ih):
			var sky_c := Color("#F3D5C8").lerp(Color("#FCEEE2"), float(y) / 38.0) if y < 38 else Color("#95C496").lerp(Color("#7EAD83"), float(y - 38) / 25.0)
			for x in range(iw):
				img.set_pixel(x, y, sky_c)

		# 远景暖白太阳与云朵像素块
		for y in range(8, 19):
			for x in range(74, 85):
				if Vector2(x - 79, y - 13).length() <= 5.2:
					img.set_pixel(x, y, Color("#FFF9EA"))
		for cx in range(18, 35):
			img.set_pixel(cx, 13, Color("#FFFDF8"))
			img.set_pixel(cx, 14, Color("#FFFDF8"))
		for cx in range(21, 31):
			img.set_pixel(cx, 11, Color("#FFFDF8"))
			img.set_pixel(cx, 12, Color("#FFFDF8"))

		# 后排木栅栏
		for x in range(6, 96):
			if x % 5 != 0:
				img.set_pixel(x, 35, Color("#D8C3A5"))
				img.set_pixel(x, 36, Color("#C2AA8B"))
				img.set_pixel(x, 37, Color("#D8C3A5"))

		# 左侧盛放樱花树像素树冠
		for y in range(23, 45):
			img.set_pixel(19, y, Color("#6D4C3D"))
			img.set_pixel(20, y, Color("#573B2F"))
		for y in range(14, 32):
			for x in range(8, 32):
				var d := Vector2((x - 20) * 0.85, y - 23).length()
				if d <= 9.2:
					var pk := Color("#F6B8C6") if ((x + y) % 3 != 0) else Color("#FFD7E0")
					if y > 27:
						pk = Color("#E096A8")
					img.set_pixel(x, y, pk)

		# 手作木构玻璃花房小屋 (x: 38..78, y: 18..47)
		for y in range(28, 47):
			for x in range(40, 76):
				var wc := Color("#F7EFE0")
				if x == 40 or x == 75 or y == 28 or y == 46 or x == 58:
					wc = Color("#5A3E36")
				img.set_pixel(x, y, wc)
		# 双坡珊瑚陶瓦屋顶 + 烟囱
		for y in range(20, 27):
			img.set_pixel(67, y, Color("#8D6D61"))
			img.set_pixel(68, y, Color("#73564C"))
		for ry in range(17, 29):
			var half_span := int(float(ry - 16) * 1.75)
			for rx in range(58 - half_span, 58 + half_span + 1):
				if rx >= 36 and rx < 80:
					var rc := Color("#EE895C") if (ry % 2 == 0) else Color("#DC764B")
					if rx == 58 - half_span or rx == 58 + half_span or ry == 28:
						rc = Color("#422A2D")
					img.set_pixel(rx, ry, rc)
		# 暖光十字花房木窗与木门
		for wy in range(32, 41):
			var win_xs: Array[int] = [44, 45, 46, 47, 48, 49, 50, 51, 64, 65, 66, 67, 68, 69, 70, 71]
			for wx in win_xs:
				var gc := Color("#FFE699") if ((wx + wy) % 4 != 0) else Color("#FFF4C8")
				if wx in [47, 67] or wy == 36:
					gc = Color("#6D4C3D")
				img.set_pixel(wx, wy, gc)
		for dy in range(34, 46):
			for dx in range(55, 61):
				img.set_pixel(dx, dy, Color("#B87E56") if dx > 55 and dx < 60 else Color("#422A2D"))

		# 前院青石板汀步与两侧花丛
		for sy in range(47, 60, 4):
			var off := (sy - 47) / 3
			for sx in range(54 - off, 61 - off):
				img.set_pixel(sx, sy, Color("#DCD4C2"))
				img.set_pixel(sx, sy + 1, Color("#C4BBA7"))
		var fl_xs: Array[int] = [35, 38, 42, 66, 70, 74, 80, 84]
		for fx in fl_xs:
			var fy: int = 47 + (fx % 5)
			img.set_pixel(fx, fy, Color("#EE895C") if fx % 2 == 0 else Color("#FFF3A8"))
			img.set_pixel(fx, fy + 1, Color("#5C8E61"))

		_pixel_atelier_tex = ImageTexture.create_from_image(img)
		return _pixel_atelier_tex

	func _draw() -> void:
		var tex := snap_tex if snap_tex != null else _get_pixel_atelier_illustration()
		draw_rect(Rect2(Vector2.ZERO, size), UI.COL_INK, true)
		if tex != null:
			draw_texture_rect(tex, Rect2(Vector2(2, 2), size - Vector2(4, 4)), false)

		# 右上角复古邮戳印记 (Postmark Stamp)
		var sx := size.x - 28.0
		var sy := 8.0
		var stamp_c := Color(0.28, 0.19, 0.18, 0.52) if snap_tex == null else Color(0.98, 0.95, 0.88, 0.72)
		draw_arc(Vector2(sx + 9, sy + 9), 8.5, 0.0, TAU, 16, stamp_c, 1.5)
		draw_arc(Vector2(sx + 9, sy + 9), 5.5, 0.0, TAU, 12, stamp_c, 1.0)
		for wi in range(3):
			var wy := sy + 5.0 + float(wi) * 4.0
			draw_line(Vector2(sx - 12.0, wy), Vector2(sx - 1.0, wy), stamp_c, 1.0)


# =============================================================================
# 子组件 C：相机三分线与像素阶梯取景角标覆盖层
# =============================================================================
class CameraViewfinderOverlay extends Control:
	func _draw() -> void:
		var m := 34.0
		var r := Rect2(Vector2(m, m), size - Vector2(m * 2.0, m * 2.0 + 42.0))
		if r.size.x < 80.0 or r.size.y < 80.0:
			return
		var grid_c := Color(0.98, 0.96, 0.90, 0.18)
		draw_line(Vector2(roundf(r.position.x + r.size.x / 3.0), r.position.y), Vector2(roundf(r.position.x + r.size.x / 3.0), r.end.y), grid_c, 1.0)
		draw_line(Vector2(roundf(r.position.x + r.size.x * 2.0 / 3.0), r.position.y), Vector2(roundf(r.position.x + r.size.x * 2.0 / 3.0), r.end.y), grid_c, 1.0)
		draw_line(Vector2(r.position.x, roundf(r.position.y + r.size.y / 3.0)), Vector2(r.end.x, roundf(r.position.y + r.size.y / 3.0)), grid_c, 1.0)
		draw_line(Vector2(r.position.x, roundf(r.position.y + r.size.y * 2.0 / 3.0)), Vector2(r.end.x, roundf(r.position.y + r.size.y * 2.0 / 3.0)), grid_c, 1.0)

		var br_c := Color("#FAF5E8")
		var L := 22.0
		var w := 3.0
		draw_rect(Rect2(r.position, Vector2(L, w)), br_c, true)
		draw_rect(Rect2(r.position, Vector2(w, L)), br_c, true)
		draw_rect(Rect2(Vector2(r.end.x - L, r.position.y), Vector2(L, w)), br_c, true)
		draw_rect(Rect2(Vector2(r.end.x - w, r.position.y), Vector2(w, L)), br_c, true)
		draw_rect(Rect2(Vector2(r.position.x, r.end.y - w), Vector2(L, w)), br_c, true)
		draw_rect(Rect2(Vector2(r.position.x, r.end.y - L), Vector2(w, L)), br_c, true)
		draw_rect(Rect2(Vector2(r.end.x - L, r.end.y - w), Vector2(L, w)), br_c, true)
		draw_rect(Rect2(Vector2(r.end.x - w, r.end.y - L), Vector2(w, L)), br_c, true)
