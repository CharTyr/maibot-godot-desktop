extends RefCounted
## Mai Valley · Carbon Warm-Atelier 正式浅色自有物品装修控制器
## 严格约束：
##   1. 暖浅色工作台（is_dark=false, #F4EDE3 壳层底, #FAF8F0 凹槽卡, #CFC8B6 分割线, #422A2D/#231918 墨色，零 #000000）
##   2. 仅允许摆放、移动、旋转与收回玩家真实持有且未借出的 storage/backpack 物品；绝不免费克隆、删除消失或编辑地形/房壳/生态/机关
##   3. 所有摆放、移动与收回经 world_session.commit_item_op + ValleyItemPolicy + ValleyItemLedger 闭环执行，收回保留原 item_id
##   4. 顶部光影预览仅发射 request_visual_light_preview，绝不发射 request_adjust_solar_hour 篡改世界时钟

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const ItemPolicy = preload("res://scripts/valley_item_policy.gd")

const COL_SHELL: Color = Color("#F4EDE3")
const COL_CARD: Color = Color("#FAF8F0")
const COL_RULE: Color = Color("#CFC8B6")
const COL_INK: Color = Color("#422A2D")
const COL_INK_DEEP: Color = Color("#231918")
const COL_MINT: Color = Color("#94D6A4")
const COL_MINT_INK: Color = Color("#253426")
const COL_CORAL: Color = Color("#EE895C")
const COL_CORAL_INK: Color = Color("#2E1E1A")
const COL_DANGER: Color = Color("#D96552")
const COL_DISABLED_BG: Color = Color("#DDD6C8")
const COL_DISABLED_INK: Color = Color("#8C8274")
const COL_SAND_GRID: Color = Color("#C9BA9F")

const GRID_RADIUS_M: float = 2.4
const GRID_STEP_M: float = 0.5
const PREVIEW_ALPHA: float = 0.88

const LIGHT_PRESETS: Array[Dictionary] = [
	{"id": "morning", "icon": "dawn", "label": "晨", "tip": "晨光", "hour": 6.5},
	{"id": "day", "icon": "sun", "label": "昼", "tip": "晴昼", "hour": 10.5},
	{"id": "dusk", "icon": "dusk", "label": "暮", "tip": "暮色", "hour": 17.65},
	{"id": "night", "icon": "moon", "label": "夜", "tip": "夜色", "hour": 21.5},
]

const SHELF_TABS: Array[Dictionary] = [
	{"id": "furniture", "label": "家具"},
	{"id": "decor", "label": "摆件"},
	{"id": "plant", "label": "植物"},
]

const NON_DECOR_KINDS: PackedStringArray = [
	"fish", "seed", "tool", "food", "drink", "dish", "ingredient", "fruit", "crop", "herb", "diary", "letter", "photo",
]


class OwnedDecorOverlay extends Control:
	var wb: Control = null
	var active: bool = false
	var world_center: Vector3 = Vector3.ZERO
	var world_y: float = 0.0
	var floor_quad: PackedVector2Array = PackedVector2Array()
	var is_valid_placement: bool = true
	var shake_timer: float = 0.0
	var shake_offset_x: float = 0.0

	func trigger_conflict_shake() -> void:
		shake_timer = 0.24

	func tick(delta: float) -> void:
		if shake_timer > 0.0:
			shake_timer = maxf(0.0, shake_timer - delta)
			shake_offset_x = roundf(sin(shake_timer * 56.0) * 2.0 * (shake_timer / 0.24))
			queue_redraw()
		elif not is_zero_approx(shake_offset_x):
			shake_offset_x = 0.0
			queue_redraw()

	func _draw() -> void:
		if not active or wb == null:
			return
		# 1. 仅围绕当前物件 2.4m 半径内投射 1px 暖沙地网格刻度
		var step: float = GRID_STEP_M
		var cx: float = snappedf(world_center.x, step)
		var cz: float = snappedf(world_center.z, step)
		var r_m: float = GRID_RADIUS_M
		var r_sq: float = r_m * r_m
		var n_steps: int = int(ceilf(r_m / step))
		var grid_y: float = world_y + 0.02
		for ix in range(-n_steps, n_steps + 1):
			var gx: float = cx + float(ix) * step
			var dx: float = gx - world_center.x
			if dx * dx >= r_sq:
				continue
			var max_dz: float = sqrt(maxf(0.0, r_sq - dx * dx))
			var z0: float = world_center.z - max_dz
			var z1: float = world_center.z + max_dz
			var fade: float = clampf(1.0 - absf(dx) / r_m, 0.15, 0.72)
			var p0: Vector2 = wb._world_to_screen(Vector3(gx, grid_y, z0)).round()
			var p1: Vector2 = wb._world_to_screen(Vector3(gx, grid_y, z1)).round()
			draw_line(p0, p1, Color(COL_SAND_GRID.r, COL_SAND_GRID.g, COL_SAND_GRID.b, fade * 0.65), 1.0)
		for iz in range(-n_steps, n_steps + 1):
			var gz: float = cz + float(iz) * step
			var dz: float = gz - world_center.z
			if dz * dz >= r_sq:
				continue
			var max_dx: float = sqrt(maxf(0.0, r_sq - dz * dz))
			var x0: float = world_center.x - max_dx
			var x1: float = world_center.x + max_dx
			var fade_z: float = clampf(1.0 - absf(dz) / r_m, 0.15, 0.72)
			var q0: Vector2 = wb._world_to_screen(Vector3(x0, grid_y, gz)).round()
			var q1: Vector2 = wb._world_to_screen(Vector3(x1, grid_y, gz)).round()
			draw_line(q0, q1, Color(COL_SAND_GRID.r, COL_SAND_GRID.g, COL_SAND_GRID.b, fade_z * 0.65), 1.0)

		# 2. 2px 梯形占地框（合法 #94D6A4 / 冲突 #D96552 + 2px 水平轻抖）
		if floor_quad.size() == 4:
			var shifted := PackedVector2Array()
			for qp in floor_quad:
				shifted.append(Vector2(roundf(qp.x + shake_offset_x), roundf(qp.y)))
			var frame_col: Color = COL_MINT if is_valid_placement else COL_DANGER
			draw_colored_polygon(shifted, Color(frame_col.r, frame_col.g, frame_col.b, 0.16))
			for idx in range(4):
				var a: Vector2 = shifted[idx]
				var b: Vector2 = shifted[(idx + 1) % 4]
				draw_line(a, b, frame_col, 2.0)


var wb: Control = null
var root_ctrl: Control = null
var overlay: OwnedDecorOverlay = null
var top_bar: PanelContainer = null
var bottom_shelf: PanelContainer = null
var action_capsule: PanelContainer = null

var light_buttons: Dictionary = {} # preset_id -> Button
var btn_undo: Button = null
var btn_done: Button = null
var tab_buttons: Dictionary = {} # tab_id -> Button
var shelf_items_box: HBoxContainer = null
var shelf_scroll: ScrollContainer = null
var empty_lbl: Label = null

var btn_cap_place: Button = null
var btn_cap_rotate: Button = null
var btn_cap_store: Button = null
var conflict_pill: PanelContainer = null
var conflict_lbl: Label = null

var world_session: Variant = null
var item_policy: Variant = null
var occupied_check_cb: Callable = Callable()
var active_owner_id: String = "player"

var active_tab_id: String = "furniture"
var active_light_preset: String = ""
var is_compact_layout: bool = false

# Active interaction state:
# mode = "" | "place_from_shelf" | "selected_placed"
var active_mode: String = ""
var selected_item_id: String = ""
var selected_block_id: String = ""
var selected_variant: String = "default"
var selected_inst_uid: String = ""
var preview_world_pos: Vector3 = Vector3.ZERO
var preview_rot_y: float = 0.0
var preview_mirror_x: bool = false
var preview_attached_bldg: String = ""
var preview_attached_face: String = ""
var preview_surface_binding: Dictionary = {}
var preview_support_rids: Array[RID] = []
var preview_can_commit: bool = true
var preview_invalid_reason: String = ""
var is_dragging_placed: bool = false
var placed_drag_origin: Dictionary = {}
var _last_shelf_groups: Array[Dictionary] = []
var _ghost_mats_cache: Array[ShaderMaterial] = []


func setup(p_wb: Control) -> Control:
	wb = p_wb
	if item_policy == null:
		item_policy = ItemPolicy.new()
	_build_ui()
	return root_ctrl


func bind_runtime(p_world_session: Variant, p_item_policy: Variant = null, p_occupied_check_cb: Callable = Callable()) -> void:
	world_session = p_world_session
	if p_item_policy != null:
		item_policy = p_item_policy
	elif item_policy == null:
		item_policy = ItemPolicy.new()
	occupied_check_cb = p_occupied_check_cb
	refresh_shelf()


func set_active_owner_id(owner_id: String) -> void:
	var clean := owner_id.strip_edges()
	if not clean.is_empty():
		active_owner_id = clean
	refresh_shelf()


func _resolve_world_session() -> Variant:
	if world_session != null:
		return world_session
	if wb != null and wb.get_parent() != null:
		var ws: Variant = wb.get_parent().get("world_session")
		if ws != null:
			world_session = ws
			return world_session
	return null


func _resolve_ledger() -> Variant:
	var ws: Variant = _resolve_world_session()
	if ws is Object:
		return (ws as Object).get("item_ledger")
	return null


func _resolve_solar_hour() -> float:
	var ws: Variant = _resolve_world_session()
	if ws is Object:
		var h: Variant = (ws as Object).get("solar_hour")
		if h is float or h is int:
			return float(h)
	return 10.5


func _make_warm_box(bg_col: Color, bd_col: Color, pad_h: int = 8, pad_v: int = 4, radius: int = 6, bd_w: int = 2) -> StyleBox:
	var sb: StyleBox = UI.make_pixel_tile_style(bg_col, bd_col, UI.COL_LIGHT_KEY_HI, maxi(4, radius))
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


func _style_warm_btn(btn: Button, bg: Color, bd: Color, ink: Color, pad_h: int = 8, pad_v: int = 3, radius: int = 4) -> void:
	if btn == null:
		return
	var pf: Font = UI.get_pixel_font()
	if pf != null:
		btn.add_theme_font_override("font", pf)
	btn.add_theme_font_size_override("font_size", 12)
	btn.add_theme_color_override("font_color", ink)
	btn.add_theme_color_override("font_hover_color", ink)
	btn.add_theme_color_override("font_pressed_color", ink)
	btn.add_theme_color_override("font_disabled_color", COL_DISABLED_INK)
	btn.add_theme_stylebox_override("normal", _make_warm_box(bg, bd, pad_h, pad_v, radius, 2))
	btn.add_theme_stylebox_override("hover", _make_warm_box(bg.lightened(0.05), COL_INK, pad_h, pad_v, radius, 2))
	btn.add_theme_stylebox_override("pressed", _make_warm_box(bg.darkened(0.06), COL_INK, pad_h, pad_v, radius, 2))
	btn.add_theme_stylebox_override("disabled", _make_warm_box(COL_DISABLED_BG, COL_RULE, pad_h, pad_v, radius, 2))
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _build_ui() -> void:
	root_ctrl = Control.new()
	root_ctrl.name = "FormalOwnedDecorRoot"
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctrl.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root_ctrl.visible = false
	root_ctrl.resized.connect(_sync_responsive_layout)

	overlay = OwnedDecorOverlay.new()
	overlay.name = "OwnedDecorOverlay"
	overlay.wb = wb
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctrl.add_child(overlay)

	# 1. 顶部右上角 2px 阶梯像素暖浅色浮条（<= 2 层嵌套）
	top_bar = UI.PocketShellPanel.new(false, 10, 6, 4)
	top_bar.name = "FormalTopBar"
	top_bar.anchor_left = 1.0
	top_bar.anchor_right = 1.0
	top_bar.anchor_top = 0.0
	top_bar.anchor_bottom = 0.0
	top_bar.offset_top = 10
	top_bar.offset_bottom = 48
	top_bar.offset_right = -12
	top_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root_ctrl.add_child(top_bar)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 4)
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_bar.add_child(top_row)

	light_buttons.clear()
	for lp in LIGHT_PRESETS:
		var pid: String = String(lp["id"])
		var btn_lp := UI.PocketKeyButton.new(String(lp["icon"]), String(lp["tip"]), false, "normal", Vector2(26, 26), true)
		btn_lp.name = "BtnLight_" + pid
		btn_lp.corner_radius = 6
		btn_lp.pressed.connect(func() -> void: toggle_light_preview(pid))
		top_row.add_child(btn_lp)
		light_buttons[pid] = btn_lp

	var div_bar := ColorRect.new()
	div_bar.custom_minimum_size = Vector2(1, 18)
	div_bar.color = COL_RULE
	top_row.add_child(div_bar)

	btn_undo = UI.PocketKeyButton.new("undo", "撤销", false, "normal", Vector2(26, 26), true)
	btn_undo.name = "BtnFormalUndo"
	btn_undo.corner_radius = 6
	btn_undo.pressed.connect(func() -> void:
		if wb != null:
			wb.perform_undo()
			refresh_shelf()
			_refresh_undo_button()
	)
	top_row.add_child(btn_undo)

	btn_done = Button.new()
	btn_done.name = "BtnFormalDone"
	btn_done.text = "完成"
	btn_done.custom_minimum_size = Vector2(54, 26)
	_style_warm_btn(btn_done, COL_MINT, COL_INK, COL_MINT_INK, 10, 2, 6)
	btn_done.pressed.connect(func() -> void:
		if wb != null:
			wb.set_workbench_open(false)
	)
	top_row.add_child(btn_done)

	# 2. 占地框下方 10px 浮现的 2px 像素三键胶囊条：放这 / 旋转 / 收回 + 冲突原因轻签
	conflict_pill = PanelContainer.new()
	conflict_pill.name = "FormalConflictPill"
	conflict_pill.visible = false
	conflict_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	conflict_pill.add_theme_stylebox_override("panel", _make_warm_box(COL_CARD, COL_DANGER, 8, 2, 4, 2))
	conflict_lbl = UI.make_label("此处无法摆放", COL_DANGER, 12)
	conflict_pill.add_child(conflict_lbl)
	root_ctrl.add_child(conflict_pill)

	action_capsule = UI.PocketShellPanel.new(false, 8, 6, 4)
	action_capsule.name = "FormalActionCapsule"
	action_capsule.visible = false
	action_capsule.custom_minimum_size = Vector2(174, 30)
	root_ctrl.add_child(action_capsule)

	var cap_row := HBoxContainer.new()
	cap_row.add_theme_constant_override("separation", 4)
	cap_row.alignment = BoxContainer.ALIGNMENT_CENTER
	action_capsule.add_child(cap_row)

	btn_cap_place = Button.new()
	btn_cap_place.name = "BtnFormalPlace"
	btn_cap_place.text = "放这"
	btn_cap_place.custom_minimum_size = Vector2(52, 22)
	_style_warm_btn(btn_cap_place, COL_CORAL, COL_INK, COL_CORAL_INK, 8, 1, 5)
	btn_cap_place.pressed.connect(func() -> void: commit_active_action())
	cap_row.add_child(btn_cap_place)

	btn_cap_rotate = Button.new()
	btn_cap_rotate.name = "BtnFormalRotate"
	btn_cap_rotate.text = "旋转"
	btn_cap_rotate.custom_minimum_size = Vector2(52, 22)
	_style_warm_btn(btn_cap_rotate, COL_CARD, COL_RULE, COL_INK, 8, 1, 5)
	btn_cap_rotate.pressed.connect(func() -> void:
		var stp: float = 90.0 if Input.is_key_pressed(KEY_SHIFT) else 45.0
		rotate_selected(stp)
	)
	cap_row.add_child(btn_cap_rotate)

	btn_cap_store = Button.new()
	btn_cap_store.name = "BtnFormalStore"
	btn_cap_store.text = "收回"
	btn_cap_store.custom_minimum_size = Vector2(52, 22)
	_style_warm_btn(btn_cap_store, COL_CARD, COL_RULE, COL_INK, 8, 1, 5)
	btn_cap_store.pressed.connect(func() -> void: store_or_cancel_selected())
	cap_row.add_child(btn_cap_store)

	# 3. 底部居中自适应 2px 阶梯像素自有货架（告别 83% 空白条）
	bottom_shelf = UI.PocketShellPanel.new(false, 12, 10, 8)
	bottom_shelf.name = "FormalBottomShelf"
	bottom_shelf.anchor_left = 0.5
	bottom_shelf.anchor_right = 0.5
	bottom_shelf.anchor_top = 1.0
	bottom_shelf.anchor_bottom = 1.0
	bottom_shelf.offset_left = -160
	bottom_shelf.offset_right = 160
	bottom_shelf.offset_top = -124
	bottom_shelf.offset_bottom = -10
	root_ctrl.add_child(bottom_shelf)

	var shelf_vbox := VBoxContainer.new()
	shelf_vbox.add_theme_constant_override("separation", 4)
	bottom_shelf.add_child(shelf_vbox)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	shelf_vbox.add_child(tab_row)

	tab_buttons.clear()
	for td in SHELF_TABS:
		var tid: String = String(td["id"])
		var tbtn := Button.new()
		tbtn.name = "TabFormal_" + tid
		tbtn.text = String(td["label"])
		tbtn.custom_minimum_size = Vector2(48, 22)
		tbtn.pressed.connect(func() -> void:
			active_tab_id = tid
			_sync_tab_visuals()
			refresh_shelf()
		)
		tab_row.add_child(tbtn)
		tab_buttons[tid] = tbtn

	var tab_spacer := Control.new()
	tab_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_row.add_child(tab_spacer)

	empty_lbl = Label.new()
	empty_lbl.text = "暂无物品"
	var pf2: Font = UI.get_pixel_font()
	if pf2 != null:
		empty_lbl.add_theme_font_override("font", pf2)
	empty_lbl.add_theme_font_size_override("font_size", 12)
	empty_lbl.add_theme_color_override("font_color", COL_DISABLED_INK)
	empty_lbl.visible = false
	tab_row.add_child(empty_lbl)

	shelf_scroll = ScrollContainer.new()
	shelf_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shelf_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shelf_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	shelf_scroll.custom_minimum_size = Vector2(0, 50)
	shelf_scroll.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				shelf_scroll.scroll_horizontal = maxi(0, shelf_scroll.scroll_horizontal - 56)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				shelf_scroll.scroll_horizontal += 56
	)
	shelf_vbox.add_child(shelf_scroll)

	shelf_items_box = HBoxContainer.new()
	shelf_items_box.name = "FormalShelfItemsBox"
	shelf_items_box.add_theme_constant_override("separation", 6)
	shelf_scroll.add_child(shelf_items_box)

	_sync_tab_visuals()
	_sync_light_buttons()
	_refresh_undo_button()
	_sync_responsive_layout()


func _sync_responsive_layout() -> void:
	if root_ctrl == null or not root_ctrl.is_inside_tree() or bottom_shelf == null or shelf_scroll == null:
		return
	var win_sz: Vector2 = root_ctrl.get_viewport_rect().size
	var want_compact: bool = (win_sz.x <= 760.0 or win_sz.y <= 480.0)
	var shelf_h: float = 104.0 if want_compact else 118.0
	bottom_shelf.offset_top = -(shelf_h + 10.0)
	bottom_shelf.offset_bottom = -10.0
	shelf_scroll.custom_minimum_size = Vector2(0, 66 if want_compact else 76)
	var item_cnt: int = maxi(1, _last_shelf_groups.size())
	var card_w: float = 58.0 if want_compact else 68.0
	var desired_w: float = clampf(float(item_cnt) * (card_w + 6.0) + 36.0, 248.0, minf(680.0, maxf(248.0, win_sz.x - 24.0)))
	var half_w: float = roundf(desired_w * 0.5)
	bottom_shelf.offset_left = -half_w
	bottom_shelf.offset_right = half_w
	if want_compact != is_compact_layout:
		is_compact_layout = want_compact
		refresh_shelf()


func _sync_tab_visuals() -> void:
	for tid in tab_buttons.keys():
		var btn: Button = tab_buttons[tid]
		var on: bool = (String(tid) == active_tab_id)
		_style_warm_btn(btn, COL_MINT if on else COL_CARD, COL_INK if on else COL_RULE, COL_MINT_INK if on else COL_INK, 10, 1, 6)


func _sync_light_buttons() -> void:
	for pid in light_buttons.keys():
		var btn: Button = light_buttons[pid]
		if btn is UI.PocketKeyButton:
			var kb := btn as UI.PocketKeyButton
			kb.tone = "mint" if String(pid) == active_light_preset else "normal"
			kb.queue_redraw()


func _refresh_undo_button() -> void:
	if btn_undo == null or wb == null:
		return
	var empty_u: bool = wb.undo_stack.is_empty()
	btn_undo.disabled = empty_u
	if btn_undo is UI.PocketKeyButton:
		(btn_undo as UI.PocketKeyButton).queue_redraw()


func toggle_light_preview(preset_name: String) -> void:
	var norm: String = preset_name.strip_edges().to_lower()
	if norm.is_empty() or norm == "clear" or norm == active_light_preset:
		clear_light_preview()
		return
	for lp in LIGHT_PRESETS:
		if String(lp["id"]) == norm:
			active_light_preset = norm
			_sync_light_buttons()
			if wb != null:
				wb.emit_signal("request_visual_light_preview", norm, float(lp["hour"]))
			return


func clear_light_preview() -> void:
	active_light_preset = ""
	_sync_light_buttons()
	if wb != null:
		wb.emit_signal("request_visual_light_preview", "clear", -1.0)


func on_workbench_opened() -> void:
	if root_ctrl != null:
		root_ctrl.visible = true
	_sync_responsive_layout()
	clear_selection(true)
	refresh_shelf()
	_refresh_undo_button()


func on_workbench_closed() -> void:
	clear_selection(true)
	clear_light_preview()
	if root_ctrl != null:
		root_ctrl.visible = false


func is_over_ui(screen_pos: Vector2) -> bool:
	if root_ctrl == null or not root_ctrl.visible:
		return false
	if top_bar != null and top_bar.visible and top_bar.get_global_rect().grow(3.0).has_point(screen_pos):
		return true
	if bottom_shelf != null and bottom_shelf.visible and bottom_shelf.get_global_rect().grow(3.0).has_point(screen_pos):
		return true
	if action_capsule != null and action_capsule.visible and action_capsule.get_global_rect().grow(3.0).has_point(screen_pos):
		return true
	return false


func classify_item_tab(it: Dictionary) -> String:
	var kind_s := String(it.get("kind", "")).strip_edges().to_lower()
	if kind_s in NON_DECOR_KINDS:
		return ""
	var bid := String(it.get("block_id", "")).strip_edges()
	if bid.is_empty():
		return ""
	var catalog: ValleyCatalog = wb.catalog if wb != null else null
	if catalog == null or not catalog.has_block(bid):
		return ""
	var b_meta: Dictionary = catalog.get_block(bid)
	var cat_id := String(b_meta.get("category", "")).strip_edges().to_lower()
	var mount_m := String(b_meta.get("mount", "ground")).strip_edges().to_lower()
	if kind_s in ["plant", "flower", "potted_plant"] or cat_id == "terrain_flora" or "planter" in bid or "potted" in bid or "flower" in bid or "herb" in bid or "garden_bed" in bid or "tree_" in bid or "bush" in bid:
		return "plant"
	if kind_s in ["decor", "book", "tray", "container", "lamp"] or cat_id in ["wall_surface_prop", "wall_mount"] or mount_m in ["surface", "wall"] or bid.begins_with("prop_") or bid.begins_with("wall_"):
		if bid in ["prop_tea_table", "prop_garden_bench", "prop_tea_cook_counter"]:
			return "furniture"
		return "decor"
	if kind_s == "furniture" or cat_id in ["indoor_furniture", "kitchen_study", "nature_yard", "outdoor_arch", "ugc_procedural"]:
		return "furniture"
	return "decor"


func _is_item_owned_and_placeable(it: Dictionary) -> bool:
	var ledger: Variant = _resolve_ledger()
	if ledger == null or it.is_empty():
		return false
	var loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
	var lkind := String(loc.get("kind", ""))
	if not (lkind in ["storage", "backpack"]):
		return false
	var want_owner := active_owner_id.strip_edges().to_lower()
	var item_owner := String(it.get("owner_id", "")).strip_edges().to_lower()
	if item_owner.is_empty() or item_owner != want_owner:
		return false
	var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
	if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
		return false
	var item_id := String(it.get("item_id", ""))
	if String(ledger.get_root_holder_id(item_id)).strip_edges().to_lower() != want_owner:
		return false
	if item_policy != null:
		var perm: Dictionary = item_policy.can_use(ledger, active_owner_id, item_id, "redecorate", true)
		if not bool(perm.get("allowed", false)):
			return false
	return not classify_item_tab(it).is_empty()


func collect_shelf_groups(tab_filter: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ledger: Variant = _resolve_ledger()
	if ledger == null:
		return out
	var grouped: Dictionary = {}
	var order: Array[String] = []
	var all_keys: Array = (ledger.items as Dictionary).keys()
	all_keys.sort()
	for k in all_keys:
		var it: Dictionary = ledger.items[k]
		if not _is_item_owned_and_placeable(it):
			continue
		var tab_id := classify_item_tab(it)
		if not tab_filter.is_empty() and tab_id != tab_filter:
			continue
		var bid := String(it.get("block_id", ""))
		var variant := String(it.get("variant", "default"))
		var gkey := "%s|%s" % [bid, variant]
		if not grouped.has(gkey):
			grouped[gkey] = {
				"group_key": gkey,
				"tab_id": tab_id,
				"block_id": bid,
				"variant": variant,
				"title": String(it.get("title", bid)),
				"count": 0,
				"item_ids": [] as Array[String],
				"sample_item": it.duplicate(true),
			}
			order.append(gkey)
		var g: Dictionary = grouped[gkey]
		g["count"] = int(g["count"]) + 1
		(g["item_ids"] as Array[String]).append(String(it.get("item_id", "")))
	for gk in order:
		out.append(grouped[gk])
	return out


func refresh_shelf() -> void:
	if shelf_items_box == null:
		return
	for ch in shelf_items_box.get_children():
		shelf_items_box.remove_child(ch)
		ch.queue_free()
	var groups: Array[Dictionary] = collect_shelf_groups(active_tab_id)
	_last_shelf_groups = groups
	if empty_lbl != null:
		empty_lbl.visible = groups.is_empty()
	var card_w: int = 58 if is_compact_layout else 68
	var card_h: int = 62 if is_compact_layout else 72
	var icon_px: int = 34 if is_compact_layout else 42
	var pf: Font = UI.get_pixel_font()
	var baker: UgcThumbnailBaker = wb.thumb_baker if wb != null else null
	for grp in groups:
		var ids: Array[String] = grp["item_ids"]
		if ids.is_empty():
			continue
		var first_id: String = ids[0]
		var cnt: int = int(grp["count"])
		var sample: Dictionary = grp["sample_item"]
		var is_sel: bool = (active_mode == "place_from_shelf" and ids.has(selected_item_id))

		var card := Button.new()
		card.name = "ShelfCard_" + String(grp["block_id"])
		card.custom_minimum_size = Vector2(card_w, card_h)
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.tooltip_text = String(grp["title"])
		var fill_c: Color = Color("#E8F6EC") if is_sel else COL_CARD
		var bd_c: Color = COL_MINT if is_sel else COL_RULE
		card.add_theme_stylebox_override("normal", _make_warm_box(fill_c, bd_c, 2, 2, 4, 2))
		card.add_theme_stylebox_override("hover", _make_warm_box(fill_c.lightened(0.03), COL_INK, 2, 2, 4, 2))
		card.add_theme_stylebox_override("pressed", _make_warm_box(COL_SHELL, COL_INK, 2, 2, 4, 2))

		var tex_r := TextureRect.new()
		tex_r.position = Vector2(floorf(float(card_w - icon_px) * 0.5), 4.0)
		tex_r.size = Vector2(icon_px, icon_px)
		tex_r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tex_r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if baker != null:
			tex_r.texture = baker.get_icon_for_item(sample)
		card.add_child(tex_r)

		var name_l := Label.new()
		name_l.name = "ItemNameLbl"
		name_l.text = String(grp["title"])
		if pf != null:
			name_l.add_theme_font_override("font", pf)
		name_l.add_theme_font_size_override("font_size", 12)
		name_l.add_theme_color_override("font_color", COL_INK)
		name_l.position = Vector2(4.0, float(card_h - 19))
		name_l.size = Vector2(float(card_w - 8), 15.0)
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(name_l)

		var badge := Label.new()
		badge.name = "CountBadge"
		badge.text = "×%d" % cnt
		if pf != null:
			badge.add_theme_font_override("font", pf)
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_color", COL_INK_DEEP)
		badge.anchor_left = 1.0
		badge.anchor_right = 1.0
		badge.anchor_top = 0.0
		badge.anchor_bottom = 0.0
		badge.offset_left = -28
		badge.offset_right = -4
		badge.offset_top = 2
		badge.offset_bottom = 16
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		badge.visible = cnt > 1
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(badge)

		var cap_id: String = first_id
		card.pressed.connect(func() -> void:
			UI.play_sfx("press", card)
			select_shelf_item(cap_id)
		)
		shelf_items_box.add_child(card)
	_sync_responsive_layout()
	_refresh_undo_button()


func clear_selection(revert_drag: bool = true) -> void:
	if revert_drag and is_dragging_placed:
		_revert_placed_drag()
	is_dragging_placed = false
	placed_drag_origin.clear()
	active_mode = ""
	selected_item_id = ""
	selected_block_id = ""
	selected_variant = "default"
	selected_inst_uid = ""
	preview_surface_binding = {}
	preview_support_rids.clear()
	preview_attached_bldg = ""
	preview_attached_face = ""
	preview_can_commit = true
	preview_invalid_reason = ""
	if wb != null:
		wb._clear_and_free_ghost_root()
	_ghost_mats_cache.clear()
	if overlay != null:
		overlay.active = false
		overlay.floor_quad = PackedVector2Array()
		overlay.queue_redraw()
	if action_capsule != null:
		action_capsule.visible = false
	if conflict_pill != null:
		conflict_pill.visible = false


func select_shelf_item(item_id: String) -> bool:
	var ledger: Variant = _resolve_ledger()
	if ledger == null or not (ledger.items as Dictionary).has(item_id):
		return false
	var it: Dictionary = ledger.items[item_id]
	if not _is_item_owned_and_placeable(it):
		return false
	clear_selection(true)
	active_mode = "place_from_shelf"
	selected_item_id = item_id
	selected_block_id = String(it.get("block_id", ""))
	selected_variant = String(it.get("variant", "default"))
	preview_rot_y = 0.0
	preview_mirror_x = false
	preview_world_pos = _default_preview_world_pos()
	_rebuild_preview_ghost()
	_evaluate_preview_at_world_pos(preview_world_pos)
	refresh_shelf()
	_update_overlay_and_capsule()
	return true


func _default_preview_world_pos() -> Vector3:
	if wb != null and wb.pixel_cam != null:
		var mid: Vector2 = wb.get_viewport_rect().size * 0.5
		var ray: Array[Vector3] = wb._screen_to_ray(mid)
		if ray.size() == 2 and absf(ray[1].y) > 0.001:
			var t: float = -ray[0].y / ray[1].y
			var gp: Vector3 = ray[0] + ray[1] * t
			return Vector3(snappedf(gp.x, 0.25), 0.0, snappedf(gp.z, 0.25))
	return Vector3.ZERO


func _apply_preview_alpha_088(node: Node) -> void:
	if node == null:
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.material_override is ShaderMaterial:
			var dup_o := (mi.material_override as ShaderMaterial).duplicate() as ShaderMaterial
			dup_o.set_shader_parameter("alpha_dither", PREVIEW_ALPHA)
			mi.material_override = dup_o
			_ghost_mats_cache.append(dup_o)
		elif mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var sm := mi.get_surface_override_material(si)
				if sm is ShaderMaterial:
					var dup_s := (sm as ShaderMaterial).duplicate() as ShaderMaterial
					dup_s.set_shader_parameter("alpha_dither", PREVIEW_ALPHA)
					mi.set_surface_override_material(si, dup_s)
					_ghost_mats_cache.append(dup_s)
	for ch in node.get_children():
		_apply_preview_alpha_088(ch)


func _sync_ghost_tint_state(valid: bool) -> void:
	var tint_c: Color = Color(0.72, 0.96, 0.82) if valid else Color(0.95, 0.45, 0.36)
	var mix_v: float = 0.16 if valid else 0.36
	for sm in _ghost_mats_cache:
		if is_instance_valid(sm):
			sm.set_shader_parameter("ghost_tint", tint_c)
			sm.set_shader_parameter("ghost_mix", mix_v)
			sm.set_shader_parameter("alpha_dither", PREVIEW_ALPHA)


func _rebuild_preview_ghost() -> void:
	if wb == null or wb.catalog == null or not wb.catalog.has_block(selected_block_id):
		return
	wb._clear_and_free_ghost_root()
	_ghost_mats_cache.clear()
	var b_meta: Dictionary = wb.catalog.get_block(selected_block_id)
	var glass_mode: String = String(b_meta.get("glass_mode", "warm"))
	var remap_d: Dictionary = wb.catalog.resolve_effective_remap(selected_block_id, selected_variant, {})
	var g_node: Node3D = null
	if wb.catalog.is_ugc_procedural(selected_block_id):
		var pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(wb.catalog, b_meta, int(b_meta.get("default_seed", 101)), {}, remap_d, true)
		g_node = pkg["node"]
	elif wb.catalog.is_palette_mesh(selected_block_id):
		var pm: ArrayMesh = wb.catalog.get_palette_array_mesh(selected_block_id)
		if pm != null:
			g_node = ValleyPaletteMesh.instantiate_palette_mesh_node(wb.catalog, pm, glass_mode, remap_d, true)
	else:
		var packed: PackedScene = wb.catalog.get_cached_glb_scene(selected_block_id)
		if packed != null:
			g_node = packed.instantiate()
			ValleySceneLoader.bind_block_materials_with_catalog(wb.catalog, g_node, glass_mode, remap_d, true)
	if g_node == null:
		return
	wb._disable_ghost_collisions_recursive(g_node)
	_apply_preview_alpha_088(g_node)
	g_node.position = preview_world_pos
	g_node.basis = Basis(Vector3.UP, deg_to_rad(preview_rot_y)) * Basis.from_scale(Vector3(-1.0 if preview_mirror_x else 1.0, 1.0, 1.0))
	g_node.visible = true
	wb.ghost_root = g_node
	if wb.sub_viewport != null:
		wb.sub_viewport.add_child(g_node)


func _collect_active_support_rids(extra_rids: Array[RID] = []) -> Array[RID]:
	var merged: Array[RID] = extra_rids.duplicate()
	for srid in preview_support_rids:
		if srid.is_valid() and not merged.has(srid):
			merged.append(srid)
	if wb != null and wb.scene_loader != null:
		if not preview_surface_binding.is_empty():
			var huid: String = String(preview_surface_binding.get("host_uid", ""))
			if not huid.is_empty():
				var hrec: Dictionary = wb.scene_loader.find_record_by_uid(huid)
				if not hrec.is_empty() and is_instance_valid(hrec.get("node", null)):
					for hrid in ValleySceneLoader.collect_node_collider_rids(hrec["node"] as Node3D):
						if hrid.is_valid() and not merged.has(hrid):
							merged.append(hrid)
		if not preview_attached_bldg.is_empty():
			var brec: Dictionary = wb.scene_loader.find_record_by_uid(preview_attached_bldg)
			if not brec.is_empty() and is_instance_valid(brec.get("node", null)):
				for brid in ValleySceneLoader.collect_node_collider_rids(brec["node"] as Node3D):
					if brid.is_valid() and not merged.has(brid):
						merged.append(brid)
		if not preview_attached_face.is_empty() and wb.scene_loader.get("room_shell_root") != null:
			var rshell: Variant = wb.scene_loader.get("room_shell_root")
			if rshell is Node3D and is_instance_valid(rshell):
				for wrid in ValleySceneLoader.collect_node_collider_rids(rshell as Node3D):
					if wrid.is_valid() and not merged.has(wrid):
						merged.append(wrid)
	return merged


func _evaluate_preview_at_world_pos(w_pos: Vector3, exclude_rids: Array[RID] = []) -> void:
	preview_world_pos = w_pos
	if wb == null or wb.catalog == null or not wb.catalog.has_block(selected_block_id):
		preview_can_commit = false
		preview_invalid_reason = "invalid_block"
		return
	var b_meta: Dictionary = wb.catalog.get_block(selected_block_id)
	var mount_m: String = String(b_meta.get("mount", "ground")).strip_edges().to_lower()
	if preview_surface_binding.is_empty() and (mount_m == "surface" or w_pos.y > 0.12) and wb.scene_loader != null:
		var phit: Dictionary = wb.scene_loader.raycast_multi_surface_planes(Vector3(w_pos.x, maxf(w_pos.y + 1.2, 2.2), w_pos.z), Vector3.DOWN, selected_inst_uid)
		if bool(phit.get("found", false)):
			var php: Vector3 = phit["position"] as Vector3
			w_pos = Vector3(w_pos.x, php.y, w_pos.z)
			preview_world_pos = w_pos
			preview_surface_binding = wb.scene_loader.make_surface_binding(phit, w_pos, preview_rot_y, preview_mirror_x, selected_inst_uid)
	var eff_exclude: Array[RID] = _collect_active_support_rids(exclude_rids)
	var wall_ok: bool = (mount_m != "wall") or (not preview_attached_face.is_empty()) or (not preview_attached_bldg.is_empty())
	var has_ov: bool = false
	if wall_ok:
		has_ov = wb.check_placement_overlap_world(selected_block_id, w_pos, preview_rot_y, eff_exclude, 1 if preview_mirror_x else 0)
	var in_room: bool = true
	if mount_m != "wall" and preview_surface_binding.is_empty() and w_pos.y <= 0.15:
		in_room = wb._is_footprint_inside_room(selected_block_id, w_pos, preview_rot_y, preview_mirror_x)
	preview_can_commit = wall_ok and (not has_ov) and in_room
	preview_invalid_reason = "" if preview_can_commit else ("wall_required" if not wall_ok else ("outside_room" if not in_room else "overlap"))
	if wb.ghost_root != null and is_instance_valid(wb.ghost_root):
		wb.ghost_root.position = preview_world_pos
		wb.ghost_root.basis = Basis(Vector3.UP, deg_to_rad(preview_rot_y)) * Basis.from_scale(Vector3(-1.0 if preview_mirror_x else 1.0, 1.0, 1.0))
		wb.ghost_root.visible = (active_mode == "place_from_shelf")
	_sync_ghost_tint_state(preview_can_commit)


func check_placed_item_occupancy(item_id: String, inst_uid: String, node: Node3D = null) -> Dictionary:
	var loader: ValleySceneLoader = wb.scene_loader if wb != null else null
	var ledger: Variant = _resolve_ledger()
	# 1. 外部注入占用校验回调（兼容 1–3 参回调签名）
	if occupied_check_cb.is_valid():
		var cb_argc: int = occupied_check_cb.get_argument_count()
		var uid_arg: String = inst_uid if not inst_uid.is_empty() else item_id
		var cb_res: Variant = null
		if cb_argc >= 3:
			cb_res = occupied_check_cb.call(item_id, uid_arg, node)
		elif cb_argc == 2:
			cb_res = occupied_check_cb.call(item_id, uid_arg)
		elif cb_argc <= 0:
			cb_res = occupied_check_cb.call()
		else:
			cb_res = occupied_check_cb.call(uid_arg)
		if cb_res is Dictionary:
			var d: Dictionary = cb_res
			if bool(d.get("blocked", false)) or bool(d.get("occupied", false)) or (d.has("ok") and not bool(d["ok"])):
				return {"blocked": true, "reason": String(d.get("reason", "seat_in_use"))}
		elif cb_res is bool and bool(cb_res):
			return {"blocked": true, "reason": "seat_in_use"}
	# 2. 账本表面承载物检查
	if ledger != null and not item_id.is_empty():
		var carried: Array = ledger.get_surface_carried_items(item_id)
		if not carried.is_empty():
			return {"blocked": true, "reason": "surface_not_empty"}
	# 3. 场景表面子物体检查
	if loader != null:
		if not inst_uid.is_empty() and not loader.surface_children(inst_uid).is_empty():
			return {"blocked": true, "reason": "surface_not_empty"}
		if not item_id.is_empty() and item_id != inst_uid and not loader.surface_children(item_id).is_empty():
			return {"blocked": true, "reason": "surface_not_empty"}
		var rec: Dictionary = loader.find_record_by_uid(inst_uid)
		if rec.is_empty() and not item_id.is_empty():
			rec = loader.find_record_by_item_id(item_id)
		if node == null and not rec.is_empty():
			node = rec.get("node", null)
		# 4. 居民占座检查（实时 actor + capability state）
		for act in loader.resident_actors:
			if not is_instance_valid(act):
				continue
			if (node != null and act.occupied_seat_node == node) or (not inst_uid.is_empty() and act.occupied_socket_uid.begins_with(inst_uid + ":")):
				return {"blocked": true, "reason": "seat_in_use"}
		if not rec.is_empty():
			var caps: Dictionary = rec.get("capabilities", {}) if rec.get("capabilities", null) is Dictionary else {}
			var st: Dictionary = caps.get("state", {}) if caps.get("state", null) is Dictionary else {}
			if bool(st.get("occupied", false)):
				return {"blocked": true, "reason": "seat_in_use"}
	return {"blocked": false, "reason": ""}


func select_placed_item(item_id: String) -> Dictionary:
	var loader: ValleySceneLoader = wb.scene_loader if wb != null else null
	var ledger: Variant = _resolve_ledger()
	if loader == null or ledger == null:
		return {"ok": false, "reason": "runtime_not_bound"}
	var rec: Dictionary = loader.find_record_by_item_id(item_id)
	if rec.is_empty():
		rec = loader.find_record_by_uid(item_id)
	if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
		return {"ok": false, "reason": "item_not_found"}
	var d: Dictionary = rec["data"]
	var real_iid: String = String(d.get("item_id", "")).strip_edges()
	var uid: String = String(d.get("inst_uid", "")).strip_edges()
	if real_iid.is_empty() or not (ledger.items as Dictionary).has(real_iid):
		return {"ok": false, "reason": "not_owned_decor_item"}
	if item_policy != null:
		var perm: Dictionary = item_policy.can_use(ledger, active_owner_id, real_iid, "redecorate", true)
		if not bool(perm.get("allowed", false)):
			return {"ok": false, "reason": String(perm.get("reason", "not_owner"))}
	clear_selection(true)
	var inst: Node3D = rec["node"]
	active_mode = "selected_placed"
	selected_item_id = real_iid
	selected_inst_uid = uid
	selected_block_id = String(d.get("id", ""))
	selected_variant = String(d.get("variant", "default"))
	preview_world_pos = inst.position
	preview_rot_y = float(d.get("rot_y", inst.rotation_degrees.y))
	preview_mirror_x = bool(d.get("mirror_x", false))
	preview_attached_bldg = String(d.get("attached_bldg", ""))
	preview_attached_face = String(d.get("attached_face", ""))
	preview_surface_binding = (d.get("surface_binding", {}) as Dictionary).duplicate(true) if d.get("surface_binding", null) is Dictionary else {}
	var occ: Dictionary = check_placed_item_occupancy(real_iid, uid, inst)
	var move_blocked: bool = bool(occ["blocked"]) and String(occ["reason"]) != "surface_not_empty"
	preview_can_commit = not move_blocked
	preview_invalid_reason = String(occ["reason"]) if move_blocked else "" 
	placed_drag_origin = ValleySceneLoader.capture_node_transform_snapshot(inst)
	if bool(occ["blocked"]) and overlay != null:
		overlay.trigger_conflict_shake()
	_update_overlay_and_capsule()
	return {"ok": true, "item_id": real_iid, "inst_uid": uid, "blocked": bool(occ["blocked"]), "reason": preview_invalid_reason}


func place_selected_at(world_pos: Vector3, rot_y: float = -9999.0, mirror_x: bool = false) -> Dictionary:
	if active_mode != "place_from_shelf" or selected_item_id.is_empty():
		return {"ok": false, "reason": "no_shelf_item_selected"}
	var ws: Variant = _resolve_world_session()
	var ledger: Variant = _resolve_ledger()
	var loader: ValleySceneLoader = wb.scene_loader if wb != null else null
	if ws == null or ledger == null or loader == null:
		return {"ok": false, "reason": "runtime_not_bound"}
	if rot_y > -9000.0:
		preview_rot_y = rot_y
	preview_mirror_x = mirror_x
	_evaluate_preview_at_world_pos(world_pos)
	if not preview_can_commit:
		if overlay != null:
			overlay.trigger_conflict_shake()
		_update_overlay_and_capsule()
		return {"ok": false, "reason": preview_invalid_reason if not preview_invalid_reason.is_empty() else "overlap"}

	var item_id_cap: String = selected_item_id
	var pos_arr: Array = [snappedf(preview_world_pos.x, 0.001), snappedf(preview_world_pos.y, 0.001), snappedf(preview_world_pos.z, 0.001)]
	var rot_cap: float = preview_rot_y
	var mir_cap: bool = preview_mirror_x
	var owner_cap: String = active_owner_id
	var surf_cap: Dictionary = preview_surface_binding.duplicate(true)
	var bldg_cap: String = preview_attached_bldg
	var face_cap: String = preview_attached_face

	var txn: Dictionary = ws.commit_item_op(loader, _resolve_solar_hour(), func() -> Dictionary:
		if item_policy != null:
			var perm: Dictionary = item_policy.can_use(ledger, owner_cap, item_id_cap, "redecorate", true)
			if not bool(perm.get("allowed", false)):
				return {"ok": false, "reason": String(perm.get("reason", "not_owner"))}
		var res: Dictionary = ledger.place_item_in_world(loader, owner_cap, item_id_cap, pos_arr, rot_cap, mir_cap)
		if not bool(res.get("ok", false)):
			return res
		if not surf_cap.is_empty() or not bldg_cap.is_empty():
			var placed_rec: Dictionary = loader.find_record_by_item_id(item_id_cap)
			if not placed_rec.is_empty() and is_instance_valid(placed_rec.get("node", null)):
				loader.transform_placed_block(
					placed_rec["node"] as Node3D,
					Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2])),
					rot_cap,
					mir_cap,
					bldg_cap,
					face_cap,
					false,
					true,
					surf_cap
				)
		return res
	)
	if not bool(txn.get("ok", false)):
		if overlay != null:
			overlay.trigger_conflict_shake()
		_update_overlay_and_capsule()
		return txn

	if wb != null:
		wb._push_history({
			"op": "owned_place",
			"item_id": item_id_cap,
			"owner_id": owner_cap,
			"inst_uid": String(txn.get("inst_uid", item_id_cap)),
			"pos": pos_arr,
			"rot_y": rot_cap,
			"mirror_x": mir_cap,
		})
	clear_selection(false)
	refresh_shelf()
	select_placed_item(item_id_cap)
	_refresh_undo_button()
	return txn


func move_or_rotate_selected(new_pos: Vector3, new_rot_y: float = -9999.0) -> Dictionary:
	if active_mode == "place_from_shelf":
		if new_rot_y > -9000.0:
			preview_rot_y = fposmod(new_rot_y, 360.0)
		_evaluate_preview_at_world_pos(new_pos)
		_update_overlay_and_capsule()
		return {"ok": preview_can_commit, "rot_y": preview_rot_y, "reason": preview_invalid_reason}

	if active_mode != "selected_placed" or selected_item_id.is_empty():
		return {"ok": false, "reason": "nothing_selected"}
	var ws: Variant = _resolve_world_session()
	var ledger: Variant = _resolve_ledger()
	var loader: ValleySceneLoader = wb.scene_loader if wb != null else null
	if ws == null or ledger == null or loader == null:
		return {"ok": false, "reason": "runtime_not_bound"}
	var rec: Dictionary = loader.find_record_by_item_id(selected_item_id)
	if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
		clear_selection(false)
		return {"ok": false, "reason": "item_not_found"}
	var inst: Node3D = rec["node"]
	var uid: String = String((rec["data"] as Dictionary).get("inst_uid", selected_inst_uid))
	var occ: Dictionary = check_placed_item_occupancy(selected_item_id, uid, inst)
	if bool(occ["blocked"]) and String(occ["reason"]) != "surface_not_empty":
		preview_can_commit = false
		preview_invalid_reason = String(occ["reason"])
		if overlay != null:
			overlay.trigger_conflict_shake()
		_update_overlay_and_capsule()
		return {"ok": false, "reason": preview_invalid_reason}

	var target_rot: float = fposmod(new_rot_y, 360.0) if new_rot_y > -9000.0 else preview_rot_y
	if wb != null and wb._is_wall_only_block(selected_block_id):
		target_rot = float((rec["data"] as Dictionary).get("rot_y", inst.rotation_degrees.y))
	var ex_rids: Array[RID] = ValleySceneLoader.collect_node_collider_rids(inst)
	for srec in loader.spawned_records:
		var sd: Dictionary = srec.get("data", {}) as Dictionary
		var sb: Variant = sd.get("surface_binding", null)
		if sb is Dictionary and String((sb as Dictionary).get("host_uid", "")) == uid:
			var sn: Node3D = srec.get("node", null) as Node3D
			if sn != null and is_instance_valid(sn):
				for crid in ValleySceneLoader.collect_node_collider_rids(sn):
					if not ex_rids.has(crid):
						ex_rids.append(crid)
	var has_ov: bool = wb.check_placement_overlap_world(selected_block_id, new_pos, target_rot, ex_rids, 1 if preview_mirror_x else 0, rec)
	var in_room: bool = wb._is_footprint_inside_room(selected_block_id, new_pos, target_rot, preview_mirror_x, rec)
	if has_ov or not in_room:
		preview_can_commit = false
		preview_invalid_reason = "outside_room" if not in_room else "overlap"
		if overlay != null:
			overlay.trigger_conflict_shake()
		_update_overlay_and_capsule()
		return {"ok": false, "reason": preview_invalid_reason}

	var before_snap: Dictionary = placed_drag_origin.duplicate(true) if not placed_drag_origin.is_empty() else ValleySceneLoader.capture_node_transform_snapshot(inst)
	var item_id_cap: String = selected_item_id
	var owner_cap: String = active_owner_id
	var pos_clean: Vector3 = Vector3(snappedf(new_pos.x, 0.001), snappedf(new_pos.y, 0.001), snappedf(new_pos.z, 0.001))
	var rot_clean: float = snappedf(target_rot, 0.1)
	var mir_cap: bool = preview_mirror_x
	var bldg_cap: String = preview_attached_bldg
	var face_cap: String = preview_attached_face
	var surf_cap: Dictionary = preview_surface_binding.duplicate(true)

	var txn: Dictionary = ws.commit_item_op(loader, _resolve_solar_hour(), func() -> Dictionary:
		if item_policy != null:
			var perm: Dictionary = item_policy.can_use(ledger, owner_cap, item_id_cap, "redecorate", true)
			if not bool(perm.get("allowed", false)):
				return {"ok": false, "reason": String(perm.get("reason", "not_owner"))}
		var tr_res: Dictionary = loader.transform_placed_block(inst, pos_clean, rot_clean, mir_cap, bldg_cap, face_cap, true, true, surf_cap)
		if not bool(tr_res.get("ok", false)):
			return tr_res
		if (ledger.items as Dictionary).has(item_id_cap):
			var it_d: Dictionary = ledger.items[item_id_cap]
			var loc_d: Dictionary = it_d.get("location", {}) if it_d.get("location", null) is Dictionary else {}
			if String(loc_d.get("kind", "")) == "placed":
				loc_d["pos"] = [pos_clean.x, pos_clean.y, pos_clean.z]
				loc_d["rot_y"] = rot_clean
				loc_d["mirror_x"] = mir_cap
				it_d["location"] = loc_d
				it_d["revision"] = int(it_d.get("revision", 0)) + 1
		return {"ok": true, "item_id": item_id_cap, "pos": [pos_clean.x, pos_clean.y, pos_clean.z], "rot_y": rot_clean}
	)
	if not bool(txn.get("ok", false)):
		return txn

	preview_world_pos = pos_clean
	preview_rot_y = rot_clean
	preview_can_commit = true
	preview_invalid_reason = ""
	var after_snap: Dictionary = ValleySceneLoader.capture_node_transform_snapshot(inst)
	placed_drag_origin = after_snap.duplicate(true)
	is_dragging_placed = false
	if wb != null:
		wb._push_history({
			"op": "owned_move",
			"item_id": item_id_cap,
			"owner_id": owner_cap,
			"inst_uid": uid,
			"before": before_snap,
			"after": after_snap,
		})
	_refresh_undo_button()
	_update_overlay_and_capsule()
	return txn


func rotate_selected(step_deg: float = 45.0) -> Dictionary:
	if active_mode.is_empty():
		return {"ok": false, "reason": "nothing_selected"}
	if wb != null and wb._is_wall_only_block(selected_block_id):
		return {"ok": false, "reason": "wall_mount_auto_oriented"}
	var nxt_rot: float = wb.step_acnh_8dir_yaw(preview_rot_y, 1.0, step_deg)
	if active_mode == "place_from_shelf":
		preview_rot_y = nxt_rot
		_evaluate_preview_at_world_pos(preview_world_pos)
		_update_overlay_and_capsule()
		return {"ok": true, "rot_y": preview_rot_y}
	return move_or_rotate_selected(preview_world_pos, nxt_rot)


func store_or_cancel_selected() -> Dictionary:
	if active_mode == "place_from_shelf":
		clear_selection(false)
		refresh_shelf()
		return {"ok": true, "action": "cancelled"}
	return store_selected_placed()


func store_selected_placed() -> Dictionary:
	if active_mode != "selected_placed" or selected_item_id.is_empty():
		return {"ok": false, "reason": "nothing_selected"}
	var ws: Variant = _resolve_world_session()
	var ledger: Variant = _resolve_ledger()
	var loader: ValleySceneLoader = wb.scene_loader if wb != null else null
	if ws == null or ledger == null or loader == null:
		return {"ok": false, "reason": "runtime_not_bound"}
	var rec: Dictionary = loader.find_record_by_item_id(selected_item_id)
	if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
		clear_selection(false)
		return {"ok": false, "reason": "item_not_found"}
	var inst: Node3D = rec["node"]
	var d: Dictionary = rec["data"]
	var uid: String = String(d.get("inst_uid", selected_inst_uid))
	var occ: Dictionary = check_placed_item_occupancy(selected_item_id, uid, inst)
	if bool(occ["blocked"]):
		preview_can_commit = false
		preview_invalid_reason = String(occ["reason"])
		if overlay != null:
			overlay.trigger_conflict_shake()
		_update_overlay_and_capsule()
		return {"ok": false, "reason": preview_invalid_reason}

	var before_pos: Array = [snappedf(inst.position.x, 0.001), snappedf(inst.position.y, 0.001), snappedf(inst.position.z, 0.001)]
	var before_rot: float = float(d.get("rot_y", inst.rotation_degrees.y))
	var before_mir: bool = bool(d.get("mirror_x", false))
	var item_id_cap: String = selected_item_id
	var owner_cap: String = active_owner_id

	var txn: Dictionary = ws.commit_item_op(loader, _resolve_solar_hour(), func() -> Dictionary:
		if item_policy != null:
			var perm: Dictionary = item_policy.can_use(ledger, owner_cap, item_id_cap, "redecorate", true)
			if not bool(perm.get("allowed", false)):
				return {"ok": false, "reason": String(perm.get("reason", "not_owner"))}
		var it_cur: Dictionary = ledger.get_item(item_id_cap)
		var lkind: String = String((it_cur.get("location", {}) as Dictionary).get("kind", ""))
		if lkind == "placed":
			return ledger.store_placed_item(loader, owner_cap, item_id_cap)
		if lkind == "world_surface":
			if not ledger.get_surface_carried_items(item_id_cap).is_empty() or not loader.surface_children(uid).is_empty():
				return {"ok": false, "reason": "surface_not_empty"}
			loader.remove_block_node(inst)
			var raw_it: Dictionary = ledger.items[item_id_cap]
			raw_it["location"] = {"kind": "storage", "owner_id": String(raw_it.get("owner_id", owner_cap))}
			raw_it["revision"] = int(raw_it.get("revision", 0)) + 1
			return {"ok": true, "item": raw_it.duplicate(true)}
		return {"ok": false, "reason": "item_not_placed"}
	)
	if not bool(txn.get("ok", false)):
		preview_can_commit = false
		preview_invalid_reason = String(txn.get("reason", "store_failed"))
		if overlay != null:
			overlay.trigger_conflict_shake()
		if wb != null:
			wb._show_blocker_hint("台面有物" if preview_invalid_reason == "surface_not_empty" else "无法收回")
		_update_overlay_and_capsule()
		return txn

	if wb != null:
		wb._push_history({
			"op": "owned_store",
			"item_id": item_id_cap,
			"owner_id": owner_cap,
			"inst_uid": uid,
			"pos": before_pos,
			"rot_y": before_rot,
			"mirror_x": before_mir,
		})
	clear_selection(false)
	refresh_shelf()
	_refresh_undo_button()
	return txn


func commit_active_action() -> Dictionary:
	if active_mode == "place_from_shelf":
		return place_selected_at(preview_world_pos, preview_rot_y, preview_mirror_x)
	if active_mode == "selected_placed":
		return move_or_rotate_selected(preview_world_pos, preview_rot_y)
	return {"ok": false, "reason": "nothing_selected"}


func _revert_placed_drag() -> void:
	if not is_dragging_placed or placed_drag_origin.is_empty() or wb == null or wb.scene_loader == null:
		return
	var rec: Dictionary = wb.scene_loader.find_record_by_item_id(selected_item_id)
	if not rec.is_empty() and is_instance_valid(rec.get("node", null)):
		wb.scene_loader.transform_placed_block(
			rec["node"] as Node3D,
			placed_drag_origin.get("pos", preview_world_pos) as Vector3,
			float(placed_drag_origin.get("rot_y", preview_rot_y)),
			bool(placed_drag_origin.get("mirror_x", preview_mirror_x)),
			String(placed_drag_origin.get("attached_bldg", "")),
			String(placed_drag_origin.get("attached_face", "")),
			false,
			true,
			placed_drag_origin.get("surface_binding", {})
		)
	preview_world_pos = placed_drag_origin.get("pos", preview_world_pos) as Vector3
	preview_rot_y = float(placed_drag_origin.get("rot_y", preview_rot_y))
	is_dragging_placed = false


func _compute_active_floor_quad() -> PackedVector2Array:
	var quad := PackedVector2Array()
	if wb == null or wb.catalog == null or not wb.catalog.has_block(selected_block_id):
		return quad
	var sz: Vector3 = wb.catalog.get_block_size_vec(selected_block_id)
	var hx: float = maxf(0.28, sz.x * 0.5 + 0.06)
	var hz: float = maxf(0.28, sz.z * 0.5 + 0.06)
	var basis := Basis(Vector3.UP, deg_to_rad(preview_rot_y)) * Basis.from_scale(Vector3(-1.0 if preview_mirror_x else 1.0, 1.0, 1.0))
	var xf := Transform3D(basis, preview_world_pos)
	var y_pad: float = 0.025
	quad.append(wb._world_to_screen(xf * Vector3(-hx, y_pad, -hz)))
	quad.append(wb._world_to_screen(xf * Vector3(hx, y_pad, -hz)))
	quad.append(wb._world_to_screen(xf * Vector3(hx, y_pad, hz)))
	quad.append(wb._world_to_screen(xf * Vector3(-hx, y_pad, hz)))
	return quad


func _update_overlay_and_capsule() -> void:
	if overlay == null or action_capsule == null:
		return
	if active_mode.is_empty() or wb == null or not wb.is_open:
		overlay.active = false
		overlay.floor_quad = PackedVector2Array()
		overlay.queue_redraw()
		action_capsule.visible = false
		return

	var fq: PackedVector2Array = _compute_active_floor_quad()
	overlay.active = true
	overlay.world_center = preview_world_pos
	overlay.world_y = preview_world_pos.y
	overlay.floor_quad = fq
	overlay.is_valid_placement = preview_can_commit
	overlay.queue_redraw()

	# 占地框下方 10px 浮现 26px 高三键胶囊条：放这 / 旋转 / 收回
	var cap_sz: Vector2 = action_capsule.get_combined_minimum_size()
	action_capsule.size = Vector2(cap_sz.x, 26.0)
	var win_sz: Vector2 = wb.get_viewport_rect().size
	var shelf_top: float = bottom_shelf.position.y if bottom_shelf != null else (win_sz.y - 102.0)
	var cx: float = win_sz.x * 0.5
	var bot_y: float = win_sz.y * 0.5
	if fq.size() == 4:
		var min_x: float = fq[0].x
		var max_x: float = fq[0].x
		var max_y: float = fq[0].y
		for qp in fq:
			min_x = minf(min_x, qp.x)
			max_x = maxf(max_x, qp.x)
			max_y = maxf(max_y, qp.y)
		cx = (min_x + max_x) * 0.5
		bot_y = max_y
	var px: float = clampf(cx - cap_sz.x * 0.5 + overlay.shake_offset_x, 12.0, maxf(12.0, win_sz.x - cap_sz.x - 12.0))
	var py: float = clampf(bot_y + 10.0, 50.0, maxf(50.0, shelf_top - 32.0))
	action_capsule.position = Vector2(roundf(px), roundf(py))
	action_capsule.visible = true

	if btn_cap_place != null:
		btn_cap_place.disabled = not preview_can_commit
	if btn_cap_rotate != null:
		btn_cap_rotate.disabled = (wb != null and wb._is_wall_only_block(selected_block_id))
	if conflict_pill != null and conflict_lbl != null and action_capsule != null:
		if not preview_can_commit and action_capsule.visible:
			var r_zh: String = "此处空间不足"
			match preview_invalid_reason:
				"surface_not_empty": r_zh = "收纳前请先取下台面物品"
				"seat_in_use", "seat_occupied", "occupied": r_zh = "伙伴正在使用中"
				"overlap", "collision": r_zh = "与其他物品重叠"
				"outside_room", "out_of_bounds", "off_floor": r_zh = "超出可摆放区域"
				"wall_required": r_zh = "这件饰品需要挂在墙上"
			conflict_lbl.text = r_zh
			conflict_pill.reset_size()
			var cp_sz: Vector2 = conflict_pill.get_combined_minimum_size()
			var cap_pos: Vector2 = action_capsule.position
			var cap_box_sz: Vector2 = action_capsule.size if action_capsule.size.x > 1.0 else cap_sz
			conflict_pill.position = Vector2(roundf(cap_pos.x + (cap_box_sz.x - cp_sz.x) * 0.5), roundf(maxf(8.0, cap_pos.y - cp_sz.y - 4.0)))
			conflict_pill.visible = true
		else:
			conflict_pill.visible = false


func process_frame_tick(delta: float) -> void:
	if overlay != null:
		overlay.tick(delta)
	if root_ctrl != null and root_ctrl.visible and not active_mode.is_empty():
		_update_overlay_and_capsule()


func handle_input(event: InputEvent) -> bool:
	if wb == null or not wb.is_open or root_ctrl == null or not root_ctrl.visible:
		return false
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_ESCAPE:
				if not active_mode.is_empty():
					clear_selection(true)
					refresh_shelf()
				else:
					wb.set_workbench_open(false)
				return true
			elif kev.keycode == KEY_Z and (kev.ctrl_pressed or kev.meta_pressed):
				wb.perform_undo()
				refresh_shelf()
				_refresh_undo_button()
				return true
			elif kev.keycode == KEY_R and not active_mode.is_empty():
				rotate_selected(90.0 if kev.shift_pressed else 45.0)
				return true
		return false

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if is_over_ui(mm.position):
			return false
		if active_mode == "place_from_shelf":
			var res: Dictionary = wb._compute_smart_placement(mm.position, selected_block_id, false, preview_rot_y, 0.0, Input.is_key_pressed(KEY_SHIFT), false, [] as Array[RID])
			preview_world_pos = res["pos"] as Vector3
			preview_rot_y = float(res["rot_y"])
			preview_attached_bldg = String(res["attached_bldg"])
			preview_attached_face = String(res["attached_face"])
			preview_surface_binding = res.get("surface_binding", {})
			preview_support_rids.clear()
			if res.get("support_rids", null) is Array:
				preview_support_rids.assign(res["support_rids"])
			preview_can_commit = bool(res["can_commit"])
			preview_invalid_reason = String(res.get("invalid_reason", ""))
			if wb.ghost_root != null and is_instance_valid(wb.ghost_root):
				wb.ghost_root.position = preview_world_pos
				wb.ghost_root.basis = Basis(Vector3.UP, deg_to_rad(preview_rot_y)) * Basis.from_scale(Vector3(-1.0 if preview_mirror_x else 1.0, 1.0, 1.0))
			_sync_ghost_tint_state(preview_can_commit)
			_update_overlay_and_capsule()
			return true
		if active_mode == "selected_placed" and is_dragging_placed:
			var rec: Dictionary = wb.scene_loader.find_record_by_item_id(selected_item_id)
			if not rec.is_empty() and is_instance_valid(rec.get("node", null)):
				var inst: Node3D = rec["node"]
				var drag_uid: String = String((rec.get("data", {}) as Dictionary).get("inst_uid", selected_inst_uid))
				var ex_rids: Array[RID] = ValleySceneLoader.collect_node_collider_rids(inst)
				for srec_d in wb.scene_loader.spawned_records:
					var sd_d: Dictionary = srec_d.get("data", {}) as Dictionary
					var sb_d: Variant = sd_d.get("surface_binding", null)
					if sb_d is Dictionary and String((sb_d as Dictionary).get("host_uid", "")) == drag_uid:
						var sn_d: Node3D = srec_d.get("node", null) as Node3D
						if sn_d != null and is_instance_valid(sn_d):
							for crid_d in ValleySceneLoader.collect_node_collider_rids(sn_d):
								if not ex_rids.has(crid_d):
									ex_rids.append(crid_d)
				var res_m: Dictionary = wb._compute_smart_placement(mm.position, selected_block_id, false, preview_rot_y, 0.0, Input.is_key_pressed(KEY_SHIFT), false, ex_rids)
				preview_world_pos = res_m["pos"] as Vector3
				preview_rot_y = float(res_m["rot_y"])
				preview_attached_bldg = String(res_m["attached_bldg"])
				preview_attached_face = String(res_m["attached_face"])
				preview_surface_binding = res_m.get("surface_binding", {})
				preview_can_commit = bool(res_m["can_commit"])
				preview_invalid_reason = String(res_m.get("invalid_reason", ""))
				wb.scene_loader.transform_placed_block(inst, preview_world_pos, preview_rot_y, preview_mirror_x, preview_attached_bldg, preview_attached_face, false, false, preview_surface_binding)
				_update_overlay_and_capsule()
				return true
		return false

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT and is_dragging_placed:
				if preview_can_commit:
					move_or_rotate_selected(preview_world_pos, preview_rot_y)
				else:
					_revert_placed_drag()
					if overlay != null:
						overlay.trigger_conflict_shake()
					_update_overlay_and_capsule()
				return true
			return false
		if is_over_ui(mb.position):
			return false
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and not active_mode.is_empty():
			rotate_selected(90.0 if mb.ctrl_pressed else 45.0)
			return true
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and not active_mode.is_empty():
			rotate_selected(-90.0 if mb.ctrl_pressed else -45.0)
			return true
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if not active_mode.is_empty():
				clear_selection(true)
				refresh_shelf()
				return true
			return false
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if active_mode == "place_from_shelf":
				place_selected_at(preview_world_pos, preview_rot_y, preview_mirror_x)
				return true
			var hit_n: Node3D = wb._raycast_placed_block(mb.position)
			if hit_n != null and hit_n.has_meta("record_ref"):
				var hd: Dictionary = (hit_n.get_meta("record_ref") as Dictionary).get("data", {})
				var hit_iid: String = String(hd.get("item_id", "")).strip_edges()
				if not hit_iid.is_empty():
					var sel_r: Dictionary = select_placed_item(hit_iid)
					if bool(sel_r.get("ok", false)) and not bool(sel_r.get("blocked", false)):
						is_dragging_placed = true
					return true
			clear_selection(true)
			return true
	return false
