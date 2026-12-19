extends Control
class_name ValleyCommandInput
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
## Mai Valley · Consumer World Command Input, Static Selection Ring, Fishing 4-Beat & Gift Micro-Feedback
## Handles left-click world interactions, RMB peek vs quick-click context menu, Shift+RMB queue append,
## fishing cast/nibble/bite/CatchCard, resident gift bubbles, and backpack-to-resident item drag.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const ContextMenuScript = preload("res://scripts/valley_context_menu.gd")
const BackpackGridView = preload("res://scripts/valley_backpack_grid_view.gd")

const RMB_DRAG_THRESHOLD_PX: float = 6.0
const RMB_CLICK_MAX_MS: int = 300
const FISHING_REEL_WINDOW_SEC: float = 1.48
const FISHING_AUTO_FALLBACK_SEC: float = 1.18
const CATCH_CARD_AUTO_BAG_SEC: float = 6.0
const DRAG_LONG_HOLD_MS: int = 350

var game: Control = null
var scene_loader: ValleySceneLoader = null
var autonomy_director: ValleyAutonomousLifeDirector = null
var runtime: ValleyGameplayRuntime = null
var context_menu: ValleyContextMenu = null

# --- RMB Peek vs Context Click State ---
var _rmb_pressed: bool = false
var _rmb_down_pos: Vector2 = Vector2.ZERO
var _rmb_down_ms: int = 0
var _rmb_is_dragging: bool = false
var _rmb_shift_down: bool = false

# --- Backpack Drag-to-Resident State ---
var _drag_hover_actor: ValleyResidentActor = null
var _drag_hover_start_ms: int = 0

# --- World Hover Hint Pill (unobtrusive, zero keycaps/debug text) ---
var _hover_hint_label: String = ""
var _hover_cursor_pos: Vector2 = Vector2.ZERO
var _hover_hand_active: bool = false

# --- Fishing 4-Beat & Catch Card ---
var _active_player_cast_id: String = ""
var _active_bite_cast_id: String = ""
var _active_bite_actor_id: String = ""
var _bite_elapsed_s: float = 0.0
var _bite_auto_reeled: bool = false
var _water_fx_world_pos: Vector3 = Vector3.ZERO
var _water_fx_kind: String = "" # "" | "ripple" | "nibble"
var _water_fx_timer: float = 0.0
var _last_overlay_draw_sig: int = -1
var _water_ripples_meta: Array[Dictionary] = [] # [{ "pos": Vector2, "start_s": float, "max_r": float }]
var _water_ripples_dirty: bool = false
var _daily_rustle_rewards: Dictionary = {}
var _fruit_pickup_combo: int = 0
var _last_fruit_pickup_ms: int = -9999
var _drawn_waypoint_badges: Array[Dictionary] = [] # "day:uid" -> true

var catch_card: UI.PocketShellPanel = null
var _catch_art: Control = null
var _catch_name_lbl: Label = null
var _catch_meta_lbl: Label = null
var _catch_star_icon: TextureRect = null
var _catch_bag_btn: UI.PocketKeyButton = null
var _catch_stock_btn: UI.PocketKeyButton = null
var _catch_release_btn: UI.PocketKeyButton = null
var _catch_auto_timer: float = 0.0
var _active_catch_data: Dictionary = {}

var dish_ready_card: PanelContainer = null
var _dish_ready_art: Control = null
var _dish_ready_name_lbl: Label = null
var _dish_ready_meta_lbl: Label = null
var _dish_ready_item_id: String = ""
var _dish_ready_auto_timer: float = 0.0

# --- Clickable Resident Gift Bubble ---
var gift_bubble_panel: UI.PocketShellPanel = null
var _gift_art: Control = null
var _gift_accept_btn: Button = null
var _gift_decline_btn: Button = null
var _active_gift_offer: Dictionary = {}
var _bound_baker: UgcThumbnailBaker = null


func setup(p_game: Control, p_loader: ValleySceneLoader, p_autonomy: ValleyAutonomousLifeDirector, p_runtime: ValleyGameplayRuntime) -> void:
	game = p_game
	scene_loader = p_loader
	autonomy_director = p_autonomy
	runtime = p_runtime

	name = "ValleyCommandInput"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	context_menu = ContextMenuScript.new()
	context_menu.action_selected.connect(_on_context_action_selected)
	add_child(context_menu)

	_build_catch_card()
	_build_dish_ready_card()
	_build_gift_bubble()

	if runtime != null:
		if not runtime.fishing_event_emitted.is_connected(_on_fishing_event):
			runtime.fishing_event_emitted.connect(_on_fishing_event)
		if not runtime.pending_gift_changed.is_connected(_on_pending_gift_changed):
			runtime.pending_gift_changed.connect(_on_pending_gift_changed)
		if runtime.has_signal("cooking_completed") and not runtime.cooking_completed.is_connected(_on_cooking_completed):
			runtime.cooking_completed.connect(_on_cooking_completed)


func has_blocking_popup() -> bool:
	if context_menu != null and context_menu.is_open():
		return true
	if catch_card != null and catch_card.visible:
		return true
	if dish_ready_card != null and dish_ready_card.visible:
		return true
	if gift_bubble_panel != null and gift_bubble_panel.visible:
		return true
	return false


func clear_hover_hint() -> void:
	if not _hover_hint_label.is_empty():
		_hover_hint_label = ""
		queue_redraw()
	if _hover_hand_active:
		_hover_hand_active = false
		DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW)


func dismiss_popups() -> bool:
	clear_hover_hint()
	if context_menu != null and context_menu.is_open():
		context_menu.close_menu()
		return true
	if catch_card != null and catch_card.visible:
		_confirm_catch_to_bag()
		return true
	if dish_ready_card != null and dish_ready_card.visible:
		_dismiss_dish_ready_card()
		return true
	return false


func _build_dish_ready_card() -> void:
	dish_ready_card = UI.PocketShellPanel.new(false, 10, 10, 8)
	dish_ready_card.name = "CookingDishReadyCard"
	dish_ready_card.visible = false
	dish_ready_card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dish_ready_card)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	dish_ready_card.add_child(hbox)

	var art_frame := UI.PocketLcdPanel.new(false, 6, 4, 4)
	art_frame.custom_minimum_size = Vector2(56, 56)
	art_frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(art_frame)

	_dish_ready_art = BackpackGridView.ItemArtPreview.new(Vector2(48, 48))
	art_frame.add_child(_dish_ready_art)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 4)
	hbox.add_child(right_col)

	_dish_ready_name_lbl = UI.make_label("刚出锅", UI.COL_LIGHT_TEXT, 12)
	_dish_ready_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	right_col.add_child(_dish_ready_name_lbl)

	_dish_ready_meta_lbl = UI.make_label("趁热端上桌一起享用吧", UI.COL_LIGHT_DIM, 12)
	right_col.add_child(_dish_ready_meta_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	right_col.add_child(btn_row)

	var serve_btn := UI.PocketKeyButton.new("", "立刻摆桌招呼共餐", false, "coral", Vector2(92, 26), false, "端上桌开饭")
	serve_btn.pressed.connect(func() -> void:
		var iid_s: String = _dish_ready_item_id
		_dismiss_dish_ready_card()
		if runtime != null and not iid_s.is_empty():
			var mr: Dictionary = runtime.host_tabletop_shared_meal(iid_s)
			if not bool(mr.get("ok", false)) and game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("show_toast"):
				game.get("pocket_hud").call("show_toast", String(mr.get("reason_zh", "已收进口袋，靠近餐桌就能开饭")))
	)
	btn_row.add_child(serve_btn)

	var keep_btn := UI.PocketKeyButton.new("", "先留在口袋里", false, "normal", Vector2(56, 26), false, "收进包")
	keep_btn.pressed.connect(_dismiss_dish_ready_card)
	btn_row.add_child(keep_btn)


func _dismiss_dish_ready_card() -> void:
	if dish_ready_card != null:
		dish_ready_card.visible = false
	_dish_ready_item_id = ""
	_dish_ready_auto_timer = 0.0


func _on_cooking_completed(fin_res: Dictionary) -> void:
	if dish_ready_card == null or DisplayServer.get_name() == "headless":
		return
	var it: Dictionary = fin_res.get("item", {}) if fin_res.get("item", null) is Dictionary else {}
	if it.is_empty():
		return
	_dish_ready_item_id = String(it.get("item_id", ""))
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var title_s: String = String(it.get("title", "热腾腾料理"))
	var serv_n: int = maxi(1, int(st.get("servings_left", st.get("servings_total", 1))))
	var temp_l: String = String(st.get("temp_label", "热气腾腾"))
	if _dish_ready_name_lbl != null:
		_dish_ready_name_lbl.text = "刚出锅 · %s" % title_s
	if _dish_ready_meta_lbl != null:
		_dish_ready_meta_lbl.text = "%d 份 · %s" % [serv_n, temp_l]
	var wb = game.get("workbench") if game != null else null
	var baker: UgcThumbnailBaker = wb.thumb_baker if (wb != null and wb.get("thumb_baker") != null) else null
	if _dish_ready_art != null:
		BackpackGridView.ensure_items_baked(baker, [it])
		_dish_ready_art.call("set_item", it, baker)
	var win_sz: Vector2 = _active_win_size()
	var card_w: float = minf(268.0, win_sz.x - 16.0)
	var card_h: float = 96.0
	dish_ready_card.size = Vector2(card_w, card_h)
	dish_ready_card.position = Vector2(roundf((win_sz.x - card_w) * 0.5), roundf(clampf(win_sz.y - card_h - 68.0, 44.0, win_sz.y - card_h - 12.0)))
	dish_ready_card.visible = true
	_dish_ready_auto_timer = 8.0


func _build_catch_card() -> void:
	catch_card = UI.PocketShellPanel.new(false, 10, 10, 8)
	catch_card.name = "FishingCatchCard"
	catch_card.visible = false
	catch_card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catch_card)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	catch_card.add_child(hbox)

	var art_frame := UI.PocketLcdPanel.new(false, 6, 4, 4)
	art_frame.custom_minimum_size = Vector2(56, 56)
	art_frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(art_frame)

	_catch_art = BackpackGridView.ItemArtPreview.new(Vector2(48, 48))
	art_frame.add_child(_catch_art)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 4)
	hbox.add_child(right_col)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 4)
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	right_col.add_child(title_row)

	_catch_name_lbl = UI.make_label("溪流鲫鱼", UI.COL_LIGHT_TEXT, 12)
	_catch_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_catch_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_row.add_child(_catch_name_lbl)

	_catch_star_icon = TextureRect.new()
	_catch_star_icon.custom_minimum_size = Vector2(12, 12)
	_catch_star_icon.texture = UI.get_icon("star", UI.COL_CORAL, 12)
	_catch_star_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_catch_star_icon.visible = false
	title_row.add_child(_catch_star_icon)

	_catch_meta_lbl = UI.make_label("24.0 cm · 0.35 kg", UI.COL_LIGHT_DIM, 12)
	right_col.add_child(_catch_meta_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	right_col.add_child(btn_row)

	_catch_bag_btn = UI.PocketKeyButton.new("", "收入随身口袋", false, "coral", Vector2(52, 26), false, "入包")
	_catch_bag_btn.pressed.connect(_confirm_catch_to_bag)
	btn_row.add_child(_catch_bag_btn)

	_catch_stock_btn = UI.PocketKeyButton.new("", "放养进小岛池塘", false, "mint", Vector2(52, 26), false, "放养")
	_catch_stock_btn.pressed.connect(_stock_active_catch_to_pond)
	btn_row.add_child(_catch_stock_btn)

	_catch_release_btn = UI.PocketKeyButton.new("", "放归水域", false, "normal", Vector2(52, 26), false, "放生")
	_catch_release_btn.pressed.connect(_release_active_catch)
	btn_row.add_child(_catch_release_btn)


func _build_gift_bubble() -> void:
	gift_bubble_panel = UI.PocketShellPanel.new(false, 8, 6, 5)
	gift_bubble_panel.name = "WorldGiftBubble"
	gift_bubble_panel.visible = false
	gift_bubble_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	gift_bubble_panel.custom_minimum_size = Vector2(132, 42)
	add_child(gift_bubble_panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	gift_bubble_panel.add_child(hbox)

	_gift_art = BackpackGridView.ItemArtPreview.new(Vector2(28, 28))
	hbox.add_child(_gift_art)

	_gift_accept_btn = _make_small_pill_btn("收下", UI.COL_MINT, UI.COL_MINT_INK, func() -> void:
		_resolve_current_gift(true)
	)
	hbox.add_child(_gift_accept_btn)

	_gift_decline_btn = _make_small_pill_btn("婉拒", UI.COL_LIGHT_KEY, UI.COL_LIGHT_TEXT, func() -> void:
		_resolve_current_gift(false)
	)
	hbox.add_child(_gift_decline_btn)


func _make_small_pill_btn(label_s: String, fill_c: Color, ink_c: Color, cb: Callable) -> Button:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(38, 26)
	btn.text = label_s
	var f: Font = UI.get_pixel_font()
	if f != null:
		btn.add_theme_font_override("font", f)
	btn.add_theme_font_size_override("font_size", 12)
	for st in ["normal", "hover", "pressed"]:
		var bg: Color = fill_c.lightened(0.06) if st == "hover" else fill_c
		var sb: StyleBox = UI.make_pixel_tile_style(bg, UI.COL_INK if st != "normal" else UI.COL_LIGHT_LCD_RULE, UI.COL_LIGHT_KEY_HI, 4)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 3
		sb.content_margin_bottom = 3
		btn.add_theme_stylebox_override(st, sb)
		btn.add_theme_color_override("font_color" if st == "normal" else ("font_" + st + "_color"), ink_c)
	btn.pressed.connect(cb)
	return btn


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.1)
	if _water_fx_timer > 0.0:
		_water_fx_timer = maxf(0.0, _water_fx_timer - dt)
		if _water_fx_timer <= 0.0:
			_water_fx_kind = ""
	if not _water_ripples_meta.is_empty() or _water_ripples_dirty:
		_sync_active_water_ripples()
	if not _active_bite_cast_id.is_empty():
		_bite_elapsed_s += dt
		if not _bite_auto_reeled and _bite_elapsed_s >= FISHING_AUTO_FALLBACK_SEC:
			if runtime != null and runtime.fishing != null:
				var c_d: Dictionary = runtime.fishing.get_cast(_active_bite_cast_id)
				if String(c_d.get("phase", "")) == "biting" and _should_auto_reel_player_cast(c_d):
					_bite_auto_reeled = true
					var auto_r: Dictionary = runtime.fishing.player_reel(_active_bite_cast_id)
					if bool(auto_r.get("ok", false)):
						_notify_actor_fishing_phase(c_d, "reeling")
		if _bite_elapsed_s >= FISHING_REEL_WINDOW_SEC:
			_active_bite_cast_id = ""

	if catch_card != null and catch_card.visible and _catch_auto_timer > 0.0:
		_catch_auto_timer -= dt
		if _catch_auto_timer <= 0.0:
			_confirm_catch_to_bag()

	if dish_ready_card != null and dish_ready_card.visible and _dish_ready_auto_timer > 0.0:
		_dish_ready_auto_timer -= dt
		if _dish_ready_auto_timer <= 0.0:
			_dismiss_dish_ready_card()

	_sync_gift_bubble_position()
	if not _hover_hint_label.is_empty() and game != null:
		var wb_p = game.get("workbench")
		var hud_p = game.get("pocket_hud")
		if has_blocking_popup() or (wb_p != null and bool(wb_p.get("is_open"))) or (hud_p != null and (not String(hud_p.get("active_modal")).is_empty() or bool(hud_p.get("is_resident_card_open")))):
			clear_hover_hint()
	var sel_act: ValleyResidentActor = game.call("get_command_resident") as ValleyResidentActor if (game != null and game.has_method("get_command_resident")) else null
	var sel_sp: Vector2 = _world_to_screen(sel_act.global_position).round() if (sel_act != null and is_instance_valid(sel_act)) else Vector2(-9999.0, -9999.0)
	var drag_sp: Vector2 = _world_to_screen(_drag_hover_actor.global_position).round() if (_drag_hover_actor != null and is_instance_valid(_drag_hover_actor)) else Vector2(-9999.0, -9999.0)
	var q_len_sig: int = runtime.get_resident_queue_length(sel_act.char_id) if (sel_act != null and is_instance_valid(sel_act) and runtime != null) else 0
	if sel_act != null and is_instance_valid(sel_act) and autonomy_director != null and autonomy_director.action_scheduler != null:
		var act_cmd_sig: Dictionary = autonomy_director.action_scheduler.get_active_command(sel_act.char_id)
		if not act_cmd_sig.is_empty() and String(act_cmd_sig.get("source", "")) == "player":
			q_len_sig = (q_len_sig + 1) * 17
	var cook_prog_sig: int = 0
	if runtime != null and runtime.cooking != null and not runtime.cooking.active_dishes.is_empty():
		for dk_s in runtime.cooking.active_dishes.keys():
			var d_s: Dictionary = runtime.cooking.active_dishes[dk_s]
			if String(d_s.get("status", "")) == "cooking":
				cook_prog_sig ^= int(roundf(float(d_s.get("cooking_progress", 0.0)) * 200.0)) + 17
	var overlay_sig: int = hash(sel_sp) ^ (hash(drag_sp) * 31) ^ (hash(_hover_hint_label) * 131) ^ (hash(_hover_cursor_pos.round()) * 997) ^ int(round(_water_fx_timer * 120.0)) ^ (q_len_sig * 4099) ^ (cook_prog_sig * 16381)
	if overlay_sig != _last_overlay_draw_sig or _water_fx_timer > 0.0 or cook_prog_sig != 0:
		_last_overlay_draw_sig = overlay_sig
		queue_redraw()


func _draw() -> void:
	if game == null or scene_loader == null:
		return
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	if cam == null:
		return

	# 1. Static 2px pixel ground selection ring (NO pulsing or scale animation)
	var sel_act: ValleyResidentActor = game.call("get_command_resident") as ValleyResidentActor if game.has_method("get_command_resident") else null
	if sel_act != null and is_instance_valid(sel_act):
		var sp: Vector2 = _world_to_screen(sel_act.global_position)
		_draw_pixel_ground_ring(sp, 18.0, 9.0, Color("#F5EFE0"), UI.COL_CORAL)
		_draw_resident_queue_waypoints(sel_act)

	# 2. White highlight ring when dragging an item from backpack over a resident
	if _drag_hover_actor != null and is_instance_valid(_drag_hover_actor):
		var dsp: Vector2 = _world_to_screen(_drag_hover_actor.global_position)
		_draw_pixel_ground_ring(dsp, 22.0, 11.0, Color("#FFFDF8"), Color("#FFFFFF"))

	# 4. Crisp 2-4 char world hover pill (no keycaps, no debug ids)
	if not _hover_hint_label.is_empty():
		var pf: Font = UI.get_pixel_font()
		var tw: float = float(_hover_hint_label.length()) * 13.0 + 16.0
		if pf != null:
			tw = maxf(36.0, pf.get_string_size(_hover_hint_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14.0)
		var ph: float = 22.0
		var win_sz: Vector2 = _active_win_size()
		var px: float = roundf(clampf(_hover_cursor_pos.x + 12.0, 8.0, maxf(8.0, win_sz.x - tw - 8.0)))
		var py: float = roundf(clampf(_hover_cursor_pos.y + 14.0, 8.0, maxf(8.0, win_sz.y - ph - 8.0)))
		var rect := Rect2(px, py, tw, ph)
		draw_rect(rect, UI.COL_INK, true)
		draw_rect(rect.grow(-2.0), UI.COL_LIGHT_SHELL, true)
		if pf != null:
			draw_string(pf, Vector2(px + 7.0, py + 15.0), _hover_hint_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.COL_LIGHT_TEXT)

	# 3. Fishing cast water ripple / nibble bobber dip
	if not _water_fx_kind.is_empty() and _water_fx_timer > 0.0:
		var wsp: Vector2 = _world_to_screen(_water_fx_world_pos)
		var prog: float = 1.0 - clampf(_water_fx_timer / 0.9, 0.0, 1.0)
		var r_x: float = roundf(lerpf(6.0, 22.0 if _water_fx_kind == "ripple" else 14.0, prog))
		var r_y: float = roundf(r_x * 0.52)
		var col_w: Color = Color("#F5FAFC", clampf(1.0 - prog * 0.85, 0.15, 0.9))
		_draw_pixel_ground_ring(wsp, r_x, r_y, col_w, Color("#8CC4D8", col_w.a))

	# 5. World-space stovetop pixel progress bar over active campfire/stove cooking
	if runtime != null and runtime.cooking != null and not runtime.cooking.active_dishes.is_empty():
		var cur_sc_d: String = scene_loader.current_scene_path
		for dk_d in runtime.cooking.active_dishes.keys():
			var d_d: Dictionary = runtime.cooking.active_dishes[dk_d]
			if String(d_d.get("status", "")) != "cooking" or String(d_d.get("scene_path", "")) != cur_sc_d:
				continue
			var suid_d: String = String(d_d.get("station_uid", ""))
			var st_rec: Dictionary = scene_loader.find_record_by_uid(suid_d)
			if st_rec.is_empty() or not is_instance_valid(st_rec.get("node", null)):
				continue
			var st_wp: Vector3 = (st_rec["node"] as Node3D).global_position + Vector3(0.0, 1.65, 0.0)
			var st_sp: Vector2 = _world_to_screen(st_wp)
			if st_sp.x < -500.0:
				continue
			var bar_w: float = 54.0
			var bar_h: float = 10.0
			var bx: float = roundf(st_sp.x - bar_w * 0.5)
			var by: float = roundf(st_sp.y - 16.0)
			draw_rect(Rect2(bx, by, bar_w, bar_h), UI.COL_INK, true)
			draw_rect(Rect2(bx + 2.0, by + 2.0, bar_w - 4.0, bar_h - 4.0), UI.COL_LIGHT_LCD, true)
			var pct_c: float = clampf(float(d_d.get("cooking_progress", 0.0)), 0.04, 1.0)
			var fill_w: float = roundf((bar_w - 4.0) * pct_c)
			draw_rect(Rect2(bx + 2.0, by + 2.0, fill_w, bar_h - 4.0), UI.COL_CORAL, true)


func _resolve_cmd_world_pos(cmd: Dictionary) -> Vector3:
	if cmd.is_empty():
		return Vector3(9999.0, 0.0, 9999.0)
	var tuid: String = String(cmd.get("target_uid", "")).strip_edges()
	if not tuid.is_empty() and scene_loader != null:
		var rec: Dictionary = scene_loader.find_record_by_uid(tuid)
		if not rec.is_empty() and is_instance_valid(rec.get("node", null)):
			return (rec["node"] as Node3D).global_position
	var tpos: Variant = cmd.get("target_pos", null)
	if tpos is Vector3:
		return tpos as Vector3
	if tpos is Array and (tpos as Array).size() >= 3:
		var arr: Array = tpos as Array
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return Vector3(9999.0, 0.0, 9999.0)


func _draw_resident_queue_waypoints(act: ValleyResidentActor) -> void:
	_drawn_waypoint_badges.clear()
	if autonomy_director == null or autonomy_director.action_scheduler == null:
		return
	var q: Array[Dictionary] = autonomy_director.action_scheduler.get_queue(act.char_id)
	var active_c: Dictionary = autonomy_director.action_scheduler.get_active_command(act.char_id)
	var has_player_active: bool = (not active_c.is_empty() and String(active_c.get("source", "")) == "player")
	if q.is_empty() and not has_player_active:
		return
	var steps: Array[Dictionary] = []
	var prev_pt: Vector2 = _world_to_screen(act.global_position)
	if has_player_active:
		var ap: Vector3 = _resolve_cmd_world_pos(active_c)
		if ap.x < 9000.0:
			var asp: Vector2 = _world_to_screen(ap)
			if asp.x > -900.0:
				steps.append({"pt": asp, "cmd_id": String(active_c.get("cmd_id", "")), "queued": false})
	for qcmd in q:
		var qp: Vector3 = _resolve_cmd_world_pos(qcmd)
		if qp.x < 9000.0:
			var qsp: Vector2 = _world_to_screen(qp)
			if qsp.x > -900.0:
				steps.append({"pt": qsp, "cmd_id": String(qcmd.get("cmd_id", "")), "queued": true})
	if steps.is_empty():
		return
	var pf: Font = UI.get_pixel_font()
	for idx in range(steps.size()):
		var st_d: Dictionary = steps[idx]
		var pt: Vector2 = (st_d["pt"] as Vector2).round()
		var dist_px: float = prev_pt.distance_to(pt)
		if dist_px > 10.0:
			var dot_n: int = clampi(int(dist_px / 10.0), 2, 24)
			for di in range(1, dot_n):
				var dp: Vector2 = prev_pt.lerp(pt, float(di) / float(dot_n)).round()
				draw_rect(Rect2(dp.x - 1.0, dp.y - 1.0, 3.0, 3.0), UI.COL_INK, true)
				draw_rect(Rect2(dp.x, dp.y, 1.0, 1.0), Color("#F5EFE0"), true)
		var badge := Rect2(pt.x - 8.0, pt.y - 8.0, 16.0, 16.0)
		draw_rect(badge, UI.COL_INK, true)
		draw_rect(badge.grow(-2.0), UI.COL_CORAL if idx == 0 else UI.COL_LIGHT_SHELL, true)
		if pf != null:
			var num_s: String = str(idx + 1)
			draw_string(pf, Vector2(pt.x - 3.0, pt.y + 4.0), num_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#FFFBF4") if idx == 0 else UI.COL_LIGHT_TEXT)
		if bool(st_d.get("queued", false)) and not String(st_d.get("cmd_id", "")).is_empty():
			_drawn_waypoint_badges.append({
				"rect": badge.grow(3.0),
				"char_id": act.char_id,
				"cmd_id": String(st_d["cmd_id"]),
			})
		prev_pt = pt


func _draw_pixel_ground_ring(center: Vector2, rx: float, ry: float, outer_c: Color, inner_c: Color) -> void:
	var cx: float = roundf(center.x)
	var cy: float = roundf(center.y)
	var segs: int = 24
	for i in range(segs):
		var a: float = TAU * float(i) / float(segs)
		var px: float = roundf(cx + cos(a) * rx)
		var py: float = roundf(cy + sin(a) * ry)
		draw_rect(Rect2(px, py, 2.0, 2.0), outer_c, true)
		var ix: float = roundf(cx + cos(a) * maxf(2.0, rx - 2.0))
		var iy: float = roundf(cy + sin(a) * maxf(1.0, ry - 1.0))
		draw_rect(Rect2(ix, iy, 2.0, 2.0), inner_c, true)


func _world_to_screen(wp: Vector3) -> Vector2:
	if game != null and game.has_method("_world_to_screen"):
		return game.call("_world_to_screen", wp)
	return Vector2.ZERO


# =============================================================================
# World Mouse & Silent Space Input Dispatch
# =============================================================================
func _should_auto_reel_player_cast(c_d: Dictionary) -> bool:
	if String(c_d.get("controller", "resident")) != "player":
		return true
	var hud = game.get("pocket_hud") if game != null else null
	if hud != null and bool(hud.get("is_companion_quiet")):
		return true
	var win: Window = get_window()
	if win != null and DisplayServer.get_name() != "headless" and not win.has_focus():
		return true
	return false


func _notify_actor_fishing_phase(c_d: Dictionary, phase_name: String, extra: Dictionary = {}) -> void:
	if scene_loader == null or c_d.is_empty():
		return
	var act: ValleyResidentActor = _find_actor_by_id(String(c_d.get("actor_id", "")))
	if act == null:
		return
	var w_pos: Vector3 = Vector3.ZERO
	if runtime != null and runtime.world_visuals != null and runtime.world_visuals.has_method("_resolve_cast_water_pos"):
		w_pos = runtime.world_visuals.call("_resolve_cast_water_pos", c_d)
	var ex: Dictionary = extra.duplicate(false)
	ex["catalog"] = scene_loader.catalog
	act.set_fishing_motion_phase(phase_name, w_pos, ex)


func _try_early_reel_spook() -> bool:
	if runtime == null or runtime.fishing == null or _active_player_cast_id.is_empty():
		return false
	var c_d: Dictionary = runtime.fishing.get_cast(_active_player_cast_id)
	var ph: String = String(c_d.get("phase", ""))
	if not (ph in ["waiting", "nibbling"]):
		return false
	var res: Dictionary = runtime.fishing.player_reel(_active_player_cast_id)
	if String(res.get("result", "")) == "escaped":
		ToyboxSfx.play("water_plop", self, 0.08)
		_notify_actor_fishing_phase(c_d, "escaped", {"show_bubble": true})
		var hud = game.get("pocket_hud") if game != null else null
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "提竿太早，鱼儿受惊游走了")
		return true
	return false


func handle_silent_space() -> bool:
	if not _active_bite_cast_id.is_empty():
		return try_reel_active_fishing()
	if _try_early_reel_spook():
		return true
	return false


func try_reel_active_fishing() -> bool:
	if runtime == null or runtime.fishing == null or _active_bite_cast_id.is_empty():
		return false
	var cast_id: String = _active_bite_cast_id
	runtime.fishing.take_over_cast(cast_id)
	var res: Dictionary = runtime.fishing.player_reel(cast_id)
	_active_bite_cast_id = ""
	if bool(res.get("ok", false)):
		var c_d: Dictionary = res.get("cast", runtime.fishing.get_cast(cast_id)) as Dictionary
		_notify_actor_fishing_phase(c_d, "reeling")
		_clear_bite_alert_bubble(String(c_d.get("actor_id", "")))
		ToyboxSfx.play("water_plop", self, 0.08)
		return true
	return false


func handle_left_click(screen_pos: Vector2) -> bool:
	if game == null or scene_loader == null:
		return false
	if context_menu != null and context_menu.is_open():
		context_menu.close_menu()
	if not _drawn_waypoint_badges.is_empty() and autonomy_director != null and autonomy_director.action_scheduler != null:
		for wb_info in _drawn_waypoint_badges:
			var b_rect: Rect2 = wb_info.get("rect", Rect2()) as Rect2
			if b_rect.has_point(screen_pos):
				var w_cid: String = String(wb_info.get("char_id", ""))
				var w_cmd_id: String = String(wb_info.get("cmd_id", ""))
				if not w_cid.is_empty() and not w_cmd_id.is_empty():
					var c_res: Dictionary = autonomy_director.action_scheduler.cancel_command(w_cid, w_cmd_id)
					if bool(c_res.get("ok", false)):
						UI.play_sfx("tab", self)
						queue_redraw()
						return true
	if not _active_bite_cast_id.is_empty():
		if try_reel_active_fishing():
			return true

	if runtime != null and runtime.onboarding != null:
		var ob_phase: String = String(runtime.onboarding.phase)
		if ob_phase == "pitch_tent":
			var hud_pt = game.get("pocket_hud")
			if hud_pt != null and hud_pt.get("onboarding_flow") != null:
				return bool(hud_pt.get("onboarding_flow").call("handle_world_left_click", screen_pos))
		elif ob_phase in ["ticket", "name_island"]:
			return false

	# 0. Fallen ground fruit priority (never blocked by apple tree trunk collider)
	var direct_fruit_uid: String = _find_fallen_fruit_at_screen_pos(screen_pos, 34.0)
	if not direct_fruit_uid.is_empty():
		if _pickup_fruit_by_uid(direct_fruit_uid):
			clear_hover_hint()
			return true

	# 0b. Tabletop dish priority over resident standing/sitting behind the table
	var pre_hit: Dictionary = _raycast_interactive_collider(screen_pos)
	if not pre_hit.is_empty() and not String(pre_hit.get("inst_uid", "")).is_empty():
		var pre_uid: String = String(pre_hit["inst_uid"])
		var pre_rec: Dictionary = scene_loader.find_record_by_uid(pre_uid)
		if not pre_rec.is_empty() and not _resolve_tabletop_dish_item_for_record(pre_rec.get("data", {}) as Dictionary).is_empty():
			if _try_handle_special_asset_left_click(pre_uid):
				return true

	# 1. Resident light touch + static ground ring selection
	var hit_res: ValleyResidentActor = game.call("_raycast_resident", screen_pos) as ValleyResidentActor
	if hit_res != null:
		game.call("_light_touch_resident", hit_res)
		return true

	# 2. Portal entry/exit
	var portal: Dictionary = game.call("_portal_hit", screen_pos)
	if not portal.is_empty():
		clear_hover_hint()
		var inside: bool = scene_loader.is_indoor_scene
		var dest_p: String = String(portal.get("destination", ""))
		if scene_loader.current_scene_path.begins_with("guest://") and not dest_p.begins_with("guest://"):
			var hud_p: Variant = game.get("pocket_hud") if game != null else null
			if hud_p != null and (hud_p as Object).has_method("show_toast"):
				(hud_p as Object).call("show_toast", "做客参观中暂未开放进入屋内")
			return true
		var follow_cid: String = runtime.maybe_companion_follow_into_interior(dest_p) if runtime != null else ""
		var loaded_ok: bool = bool(game.call("load_scene_by_path", dest_p, false, String(portal.get("uid", ""))))
		if loaded_ok:
			if runtime != null and not follow_cid.is_empty():
				runtime.complete_companion_follow_after_load(follow_cid, dest_p)
			if inside and scene_loader.is_indoor_scene:
				var shade := ColorRect.new()
				shade.color = UI.COL_INK_DEEP
				shade.modulate.a = 0.88
				shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
				game.add_child(shade)
				shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				var tween := shade.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				tween.tween_property(shade, "modulate:a", 0.0, 0.19)
				tween.tween_callback(shade.queue_free)
		return true

	# 3. Direct 3D interactive hits (fallen fruit pickup, fish shadow fishing, apple tree shake, campfire/stove, shop, garden)
	var dev_hit: Dictionary = pre_hit if not pre_hit.is_empty() else _raycast_interactive_collider(screen_pos)
	if not dev_hit.is_empty():
		if not String(dev_hit.get("fallen_fruit_uid", "")).is_empty():
			if _pickup_fruit_by_uid(String(dev_hit["fallen_fruit_uid"])):
				return true
		if dev_hit.get("fish_shadow_cell", null) is Vector2i:
			if not _active_player_cast_id.is_empty() and _try_early_reel_spook():
				return true
			var scell: Vector2i = dev_hit["fish_shadow_cell"] as Vector2i
			if _start_fishing_at_water_cell(scell):
				return true
		var fn_uid: String = String(dev_hit.get("inst_uid", ""))
		if not fn_uid.is_empty():
			if _try_handle_special_asset_left_click(fn_uid):
				return true
			if scene_loader.capability_bus != null:
				scene_loader.capability_bus.interact_with_asset_uid(scene_loader, fn_uid)
				return true

	# 4. Fallen fruit direct pickup or interactive water stone-plop / early-reel spook on outdoor water
	var hit_ground: Dictionary = _raycast_ground_point(screen_pos)
	if bool(hit_ground.get("ok", false)):
		var g_pos: Vector3 = hit_ground["pos"]
		if _try_pickup_nearby_fallen_fruit(g_pos):
			return true
		var w_cell: Vector2i = _find_water_cell_at(g_pos)
		if w_cell.x >= 0:
			if not _active_player_cast_id.is_empty() and _try_early_reel_spook():
				return true
			_trigger_interactive_water_plop(g_pos)
			return true

	# 5. Empty ground deselect & close transient milestones popover
	var hud_emp = game.get("pocket_hud") if game != null else null
	if hud_emp != null and hud_emp.get("milestones_popover") is Control:
		var mp_ctrl: Control = hud_emp.get("milestones_popover") as Control
		if mp_ctrl.visible:
			mp_ctrl.visible = false
	if game.has_method("clear_command_resident"):
		game.call("clear_command_resident")
	return true


func _is_dish_cool_for_reheat(dish_it: Dictionary) -> bool:
	if dish_it.is_empty():
		return false
	var st: Dictionary = dish_it.get("state", {}) if dish_it.get("state", null) is Dictionary else {}
	if not st.has("temp_c"):
		return false
	return float(st.get("temp_c", 60.0)) < 42.0


func _is_dining_table_block(bid: String) -> bool:
	return ("tea_table" in bid) or ("dining_table" in bid) or ("coffee_table" in bid) or ("crate_table" in bid) or ("cafe_bistro" in bid)


func _find_player_cooked_dish_item() -> Dictionary:
	if runtime == null or runtime.world_session == null or runtime.world_session.item_ledger == null:
		return {}
	for holder_id in ["player", String(game.get("command_resident_id"))]:
		if holder_id.is_empty():
			continue
		for it in runtime.world_session.item_ledger.get_backpack_items_for(holder_id):
			var ikind: String = String(it.get("kind", "")).to_lower()
			var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
			var left: int = int(st.get("servings_left", st.get("servings_remaining", 0)))
			if (ikind in ["food", "tea", "dish", "drink"]) and left > 0:
				return it
	return {}


func _resolve_tabletop_dish_item_for_record(rd: Dictionary) -> Dictionary:
	if runtime == null or runtime.world_session == null or runtime.world_session.item_ledger == null:
		return {}
	var iid: String = String(rd.get("item_id", "")).strip_edges()
	if iid.is_empty():
		return {}
	var it: Dictionary = runtime.world_session.item_ledger.get_item(iid)
	if it.is_empty():
		return {}
	var loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
	if String(loc.get("kind", "")) != "world_surface":
		return {}
	var ikind: String = String(it.get("kind", "")).to_lower()
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var left: int = int(st.get("servings_left", st.get("servings_remaining", 0)))
	if (ikind in ["food", "tea", "dish", "drink"]) and left > 0:
		return it
	return {}


func _interact_with_mailbox(_uid: String, rec: Dictionary, _day_s: int) -> bool:
	ToyboxSfx.play("wood_tap", self, 0.04, -1.5)
	var node: Node3D = rec.get("node", null) as Node3D
	if node != null and is_instance_valid(node) and node.is_inside_tree():
		var base_rot: Vector3 = node.rotation_degrees
		var tw := node.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(node, "rotation_degrees:z", base_rot.z + 6.5, 0.07)
		tw.tween_property(node, "rotation_degrees:z", base_rot.z - 4.2, 0.09)
		tw.tween_property(node, "rotation_degrees:z", base_rot.z, 0.09)
	var hud = game.get("pocket_hud") if game != null else null
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "这是主人的木信箱")
		return true
	if hud != null and hud.has_method("open_modal"):
		hud.call("open_modal", "mailbox")
	return true


func _try_handle_special_asset_left_click(uid: String) -> bool:
	var rec: Dictionary = scene_loader.find_record_by_uid(uid)
	var rd: Dictionary = rec.get("data", {}) if not rec.is_empty() else {}
	var bid: String = String(rd.get("id", "")).to_lower()

	var hud = game.get("pocket_hud") if game != null else null
	var day_s: int = int(runtime.world_session.world_clock.day_serial) if (runtime != null and runtime.world_session != null and runtime.world_session.world_clock != null) else 1

	# Apple tree shake -> drop 1 ripe fruit onto grass
	if "tree_apple" in bid and runtime != null and runtime.foraging != null and runtime.world_session != null:
		var sc_path: String = scene_loader.current_scene_path
		var tree_fruits: Array[Dictionary] = runtime.foraging.list_fruits_in_scene(sc_path, "on_tree")
		var dropped_uid := ""
		for tf in tree_fruits:
			if String(tf.get("tree_id", "")) == uid:
				dropped_uid = String(tf.get("fruit_uid", ""))
				break
		if runtime.world_visuals != null:
			runtime.world_visuals.play_tree_shake_fx(uid)
		if not dropped_uid.is_empty():
			var d_res: Dictionary = runtime.world_session.commit_gameplay_op(scene_loader, float(runtime.world_session.solar_hour), func() -> Dictionary:
				return runtime.foraging.drop_fruit_to_ground(dropped_uid, _ground_y_at_tree(uid))
			)
			if bool(d_res.get("ok", false)):
				ToyboxSfx.play("apple_drop", self)
				if runtime.world_visuals != null:
					runtime.world_visuals.sync_fruits()
				return true
		ToyboxSfx.play("tree_rustle", self)
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "果子已经摇落啦")
		return true

	# Wild scenic trees, bushes & waterside reeds -> tactile rustle + daily hidden Windbell Coin surprise!
	if ("tree_" in bid or "bush" in bid or "reeds" in bid) and not ("tree_apple" in bid):
		ToyboxSfx.play("tree_rustle", self)
		if runtime != null and runtime.world_visuals != null:
			runtime.world_visuals.play_tree_shake_fx(uid)
		var r_key: String = "%d:%s" % [day_s, uid]
		if runtime != null and runtime.economy != null and not _daily_rustle_rewards.has(r_key):
			_daily_rustle_rewards[r_key] = true
			if absi(r_key.hash()) % 3 == 0:
				var bonus_c: int = 5 + (absi(uid.hash()) % 6)
				runtime.world_session.commit_gameplay_op(scene_loader, float(runtime.world_session.solar_hour), func() -> Dictionary:
					return runtime.economy.credit("player", bonus_c, "wild_rustle")
				)
				UI.play_sfx("coin", self)
				if hud != null:
					if hud.has_method("show_toast"):
						hud.call("show_toast", "草叶间掉出了 %d 枚风铃币" % bonus_c)
					if hud.has_method("sync_top_bar"):
						hud.call("sync_top_bar")
		return true

	# Tabletop dish/tea -> if cooled and near stove/campfire, reheat first; otherwise summon co-living residents to dine!
	var dish_on_table: Dictionary = _resolve_tabletop_dish_item_for_record(rd)
	if not dish_on_table.is_empty() and runtime != null:
		var d_iid: String = String(dish_on_table.get("item_id", ""))
		if _is_dish_cool_for_reheat(dish_on_table) and runtime.has_nearby_heat_station():
			var rh_res: Dictionary = runtime.reheat_dish_item(d_iid)
			if bool(rh_res.get("ok", false)):
				if hud != null and hud.has_method("show_toast"):
					hud.call("show_toast", "温热好啦，再点一次招呼大家共餐")
				return true
		var meal_res: Dictionary = runtime.host_tabletop_shared_meal(d_iid)
		if not bool(meal_res.get("ok", false)) and hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", String(meal_res.get("reason_zh", "桌旁还没有空椅子，放把椅子就能围坐啦")))
		return true

	# Direct left-click on a dining table while carrying cooked dish/tea -> serve onto this table & invite everyone!
	if _is_dining_table_block(bid) and runtime != null:
		var bag_dish: Dictionary = _find_player_cooked_dish_item()
		if not bag_dish.is_empty():
			var serve_res: Dictionary = runtime.host_tabletop_shared_meal(String(bag_dish.get("item_id", "")), uid)
			if not bool(serve_res.get("ok", false)) and hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", String(serve_res.get("reason_zh", "桌旁还没有空椅子，放把椅子就能围坐啦")))
			return true

	# Cottage wooden mailbox -> tactile wobble + Morning Almanac & Mailbox modal
	if "mailbox" in bid:
		return _interact_with_mailbox(uid, rec, day_s)

	# Seaside bulletin board or cottage writing desk「家园事务册」-> open Island Ledger modal
	if uid == "island_bulletin_board_01" or uid == "cottage_reading_desk":
		if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "这是主人的海边布告栏" if uid == "island_bulletin_board_01" else "这是主人的书桌")
			return true
		ToyboxSfx.play("wood_tap", self, 0.03, -2.0)
		if hud != null and hud.has_method("open_modal"):
			if uid == "island_bulletin_board_01" and hud.get("island_ledger_modal") != null:
				hud.get("island_ledger_modal").select_project("seaside_bulletin_board")
			hud.call("open_modal", "island_ledger")
			return true

	# Placed wooden trunk / picnic basket / fish creel -> open inline container view in backpack
	if ("wooden_trunk" in bid or "fish_creel" in bid or "picnic_basket" in bid) and runtime != null and runtime.world_session != null and runtime.world_session.item_ledger != null:
		var cont_iid: String = String(rd.get("item_id", "")).strip_edges()
		if not cont_iid.is_empty() and not runtime.world_session.item_ledger.get_item(cont_iid).is_empty():
			if hud != null and hud.has_method("open_backpack_on_item"):
				hud.call("open_backpack_on_item", cont_iid)
				return true

	# Market stall -> open Shop modal
	if uid == "starter_shop_01" or "market_stall" in bid or "shop_stall" in bid:
		if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "做客参观中仅可浏览摊位摆设")
			return true
		if hud != null and hud.has_method("open_modal"):
			hud.call("open_modal", "shop")
			return true

	# Campfire / stove / cook counter -> open Cooking modal
	if "campfire" in bid or "cook_counter" in bid or "stove" in bid:
		if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "做客参观中暂不借用主人灶台")
			return true
		if hud != null:
			var skind: String = "campfire" if "campfire" in bid else "kitchen"
			if hud.has_method("open_cooking_station"):
				hud.call("open_cooking_station", uid, skind)
				return true

	# Garden planter / bed -> smart Harvest -> Water (tool-gated!) -> Plant (seed-gated!)
	if runtime != null and runtime.garden != null and not runtime.garden.get_plot(uid).is_empty():
		var plants: Array[Dictionary] = runtime.garden.list_plants_in_plot(uid)
		# 1. Harvest ready crops first
		for pl in plants:
			var pid_h: String = String(pl.get("plant_id", ""))
			if bool(runtime.garden.can_harvest(pid_h, false).get("ok", false)):
				var h_res: Dictionary = runtime.world_session.commit_gameplay_op(scene_loader, float(runtime.world_session.solar_hour), func() -> Dictionary:
					return runtime.garden.harvest_plant(pid_h, "player", false, runtime.world_session.item_ledger, day_s)
				)
				if bool(h_res.get("ok", false)):
					ToyboxSfx.play("crop_pluck", self)
					if runtime.world_visuals != null:
						runtime.world_visuals.sync_garden_plants()
					if hud != null and hud.has_method("show_toast"):
						hud.call("show_toast", "收获了作物")
					return true
				elif hud != null and hud.has_method("show_toast"):
					hud.call("show_toast", "口袋已满")
					return true

		# 2. Water unwatered/wilted plants (STRICT watering_can precondition!)
		var needs_water_ids: Array[String] = []
		for pl2 in plants:
			if int(pl2.get("last_watered_day", -999)) < day_s or bool(pl2.get("wilted", false)):
				needs_water_ids.append(String(pl2.get("plant_id", "")))
		if not needs_water_ids.is_empty():
			var can_chk: Dictionary = runtime.find_accessible_tool("player", "watering_can")
			if not bool(can_chk.get("ok", false)):
				UI.play_sfx("tab", self)
				if hud != null and hud.has_method("show_toast"):
					hud.call("show_toast", String(can_chk.get("reason_zh", "需要洒水壶才能浇水")))
				return true
			var w_res: Dictionary = runtime.world_session.commit_gameplay_op(scene_loader, float(runtime.world_session.solar_hour), func() -> Dictionary:
				var last_w := {"ok": false}
				for wp_id in needs_water_ids:
					last_w = runtime.garden.water_plant(wp_id, day_s, "player")
				return last_w
			)
			if bool(w_res.get("ok", false)):
				ToyboxSfx.play("water_pour", self)
				if runtime.world_visuals != null:
					runtime.world_visuals.sync_garden_plants()
				if hud != null and hud.has_method("show_toast"):
					hud.call("show_toast", "已浇水")
				return true

		# 3. Plant seed into empty slot
		var empty_slot: int = int(runtime.garden.find_empty_slot(uid))
		if empty_slot >= 0:
			var seed_item: Dictionary = _find_player_seed_item()
			if not seed_item.is_empty():
				var seed_st: Dictionary = seed_item.get("state", {}) if seed_item.get("state", null) is Dictionary else {}
				var sp_id: String = String(seed_st.get("plant_species_id", "")).strip_edges()
				if sp_id.is_empty():
					sp_id = runtime.garden.find_species_by_seed_def(String(seed_item.get("definition_id", "")))
				if not sp_id.is_empty():
					var p_res: Dictionary = runtime.world_session.commit_gameplay_op(scene_loader, float(runtime.world_session.solar_hour), func() -> Dictionary:
						return runtime.garden.plant_seed({
							"plot_uid": uid,
							"species_id": sp_id,
							"slot": empty_slot,
							"actor_id": "player",
							"day_serial": day_s,
							"seed_item_id": String(seed_item.get("item_id", "")),
							"item_ledger": runtime.world_session.item_ledger,
						})
					)
					if bool(p_res.get("ok", false)):
						UI.play_sfx("success", self)
						if runtime.world_visuals != null:
							runtime.world_visuals.sync_garden_plants()
						if runtime.has_method("notify_garden_planted"):
							runtime.call("notify_garden_planted")
						if hud != null and hud.has_method("show_toast"):
							hud.call("show_toast", "种下了%s" % String(seed_item.get("title", "种子")).replace("种子包", "").replace("球根", ""))
						return true
			else:
				UI.play_sfx("tab", self)
				if hud != null and hud.has_method("show_toast"):
					hud.call("show_toast", "需要种子才能播种，去杂货摊看看吧")
				return true

		if not plants.is_empty():
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "今天已经照料好啦")
			return true
	return false


func _find_player_seed_item() -> Dictionary:
	if runtime == null or runtime.world_session == null or runtime.world_session.item_ledger == null:
		return {}
	for holder_id in ["player", String(game.get("command_resident_id"))]:
		if holder_id.is_empty():
			continue
		for it in runtime.world_session.item_ledger.get_backpack_items_for(holder_id):
			var def_id: String = String(it.get("definition_id", ""))
			var ikind: String = String(it.get("kind", "")).to_lower()
			if ikind == "seed" or def_id.begins_with("seed_"):
				return it
	return {}


func _pickup_fruit_by_uid(fuid: String) -> bool:
	if runtime == null or runtime.foraging == null or runtime.world_session == null or fuid.is_empty():
		return false
	var day_s: int = int(runtime.world_session.world_clock.day_serial) if runtime.world_session.world_clock != null else 1
	var res: Dictionary = runtime.world_session.commit_item_op(scene_loader, float(runtime.world_session.solar_hour), func() -> Dictionary:
		return runtime.foraging.player_click_fruit(fuid, runtime.world_session.item_ledger, day_s)
	)
	var hud = game.get("pocket_hud") if game != null else null
	if bool(res.get("ok", false)):
		var now_fp: int = Time.get_ticks_msec()
		if now_fp - _last_fruit_pickup_ms <= 2200:
			_fruit_pickup_combo = mini(_fruit_pickup_combo + 1, 7)
		else:
			_fruit_pickup_combo = 0
		_last_fruit_pickup_ms = now_fp
		ToyboxSfx.play("crop_pluck", self, 0.0, 0.5, pow(2.0, float(_fruit_pickup_combo) / 12.0))
		if runtime.world_visuals != null:
			runtime.world_visuals.sync_fruits()
		if runtime.has_method("notify_fruit_picked_up"):
			runtime.call("notify_fruit_picked_up")
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "拾取红苹果")
		return true
	if String(res.get("reason", "")) == "backpack_full" and hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "口袋已满")
		return true
	return false


func _ground_y_at_tree(uid: String) -> float:
	if scene_loader == null:
		return 0.0
	var rec: Dictionary = scene_loader.find_record_by_uid(uid)
	if not rec.is_empty() and is_instance_valid(rec.get("node", null)):
		return (rec["node"] as Node3D).global_position.y
	return 0.0


func _start_fishing_at_water_cell(water_cell: Vector2i) -> bool:
	if runtime == null or runtime.fishing == null or autonomy_director == null:
		return false
	var act: ValleyResidentActor = _resolve_command_target_actor()
	if act == null:
		return false
	var hud = game.get("pocket_hud") if game != null else null
	var rod_chk: Dictionary = runtime.find_accessible_tool(act.char_id, "fishing_rod")
	if not bool(rod_chk.get("ok", false)):
		UI.play_sfx("tab", self)
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", String(rod_chk.get("reason_zh", "需要鱼竿才能钓鱼")))
		return true
	var tg = game.get("terrain_grid") if game != null else null
	var shore_pos: Vector3 = act.current_anchor_pos
	var water_pos: Vector3 = shore_pos
	if tg != null:
		var s_res: Dictionary = runtime.fishing.find_shore_for_water(tg, water_cell)
		if bool(s_res.get("ok", false)):
			shore_pos = s_res["shore_pos"]
			water_pos = s_res.get("water_pos", shore_pos) as Vector3
		else:
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "那处水岸走不到")
			return true
	var ok_disp: bool = _dispatch_fishing_command(act.char_id, water_cell, shore_pos, "replace", water_pos)
	if ok_disp and game != null and game.get("cam_desired_target_pos") is Vector3:
		var cur_des: Vector3 = game.get("cam_desired_target_pos") as Vector3
		var home_p: Vector3 = game.get("cam_home_target_pos") as Vector3 if game.get("cam_home_target_pos") is Vector3 else cur_des
		var lim_xz: Vector2 = game.get("cam_pan_limit_xz") as Vector2 if game.get("cam_pan_limit_xz") is Vector2 else Vector2(10.5, 6.2)
		var focus_p: Vector3 = shore_pos.lerp(water_pos, 0.40)
		var next_cam := Vector3(
			clampf(focus_p.x, home_p.x - lim_xz.x, home_p.x + lim_xz.x),
			cur_des.y,
			clampf(focus_p.z, home_p.z - lim_xz.y, home_p.z + lim_xz.y)
		)
		game.set("cam_desired_target_pos", next_cam)
	return ok_disp


func _dispatch_fishing_command(cid: String, water_cell: Vector2i, shore_pos: Vector3, mode_s: String, water_pos: Vector3 = Vector3.ZERO) -> bool:
	var hud = game.get("pocket_hud") if game != null else null
	var rod_chk: Dictionary = runtime.find_accessible_tool(cid, "fishing_rod")
	if not bool(rod_chk.get("ok", false)):
		UI.play_sfx("tab", self)
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", String(rod_chk.get("reason_zh", "需要鱼竿才能钓鱼")))
		return false
	var res: Dictionary = autonomy_director.execute_player_command(cid, {
		"verb": "fish",
		"target_pos": [shore_pos.x, shore_pos.y, shore_pos.z],
		"meta": {"water_cell": water_cell},
	}, mode_s, "player")
	if not bool(res.get("ok", false)):
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", String(res.get("reason_zh", "暂时不能去钓鱼")))
		return false
	var disp: Dictionary = res.get("dispatch", {}) as Dictionary if res.get("dispatch", null) is Dictionary else {}
	if not bool(res.get("queued", false)) and not disp.is_empty() and not bool(disp.get("ok", true)):
		return false
	if not bool(res.get("queued", false)) and runtime != null and runtime.fishing != null:
		var active_c: Dictionary = runtime.fishing.get_active_cast_for(cid)
		if not active_c.is_empty():
			_active_player_cast_id = String(active_c.get("cast_id", ""))
			_water_fx_world_pos = water_pos if water_pos != Vector3.ZERO else shore_pos
			_water_fx_kind = "ripple"
			_water_fx_timer = 0.9
			ToyboxSfx.play("water_plop", self, 0.04, -2.5)
	if hud != null and hud.has_method("sync_top_bar"):
		hud.call("sync_top_bar")
	return true


func _try_pickup_nearby_fallen_fruit(ground_pos: Vector3) -> bool:
	if runtime == null or runtime.foraging == null or runtime.world_session == null:
		return false
	var sc_path: String = scene_loader.current_scene_path
	if sc_path.begins_with("guest://"):
		return false
	var fallen: Array[Dictionary] = runtime.foraging.list_fruits_in_scene(sc_path, "fallen")
	if fallen.is_empty():
		fallen = runtime.foraging.list_fruits_in_scene(sc_path, "world_ground")
	for f in fallen:
		var fp_v: Variant = f.get("pos", Vector3.ZERO)
		var fp: Vector3 = fp_v if fp_v is Vector3 else Vector3.ZERO
		if fp_v is Array and (fp_v as Array).size() >= 3:
			var fp_arr: Array = fp_v as Array
			fp = Vector3(float(fp_arr[0]), float(fp_arr[1]), float(fp_arr[2]))
		if Vector2(fp.x - ground_pos.x, fp.z - ground_pos.z).length() <= 1.35:
			return _pickup_fruit_by_uid(String(f.get("fruit_uid", "")))
	return false


func handle_right_button(ev: InputEventMouseButton) -> bool:
	if ev.pressed:
		_rmb_pressed = true
		_rmb_down_pos = ev.position
		_rmb_down_ms = Time.get_ticks_msec()
		_rmb_is_dragging = false
		_rmb_shift_down = ev.shift_pressed
		return true

	if not _rmb_pressed:
		return false
	_rmb_pressed = false
	var elapsed_ms: int = Time.get_ticks_msec() - _rmb_down_ms
	var dist_px: float = ev.position.distance_to(_rmb_down_pos)
	var was_drag: bool = _rmb_is_dragging or dist_px > RMB_DRAG_THRESHOLD_PX
	_rmb_is_dragging = false

	if was_drag:
		if game != null:
			game.set("is_mouse_peeking", false)
			if ev.shift_pressed:
				var latched: float = float(game.get("cam_latched_yaw_offset_deg"))
				var drag_o: float = float(game.get("cam_drag_yaw_offset_deg"))
				var max_y: float = float(game.get("cam_max_peek_yaw_deg"))
				game.set("cam_latched_yaw_offset_deg", clampf(latched + drag_o, -max_y, max_y))
				game.set("cam_drag_yaw_offset_deg", 0.0)
		return true

	if dist_px <= RMB_DRAG_THRESHOLD_PX:
		return trigger_right_click_at(ev.position, ev.shift_pressed or _rmb_shift_down)
	return true


func handle_mouse_motion_for_rmb(ev: InputEventMouseMotion) -> bool:
	if not _rmb_pressed:
		return false
	if not _rmb_is_dragging and ev.position.distance_to(_rmb_down_pos) > RMB_DRAG_THRESHOLD_PX:
		_rmb_is_dragging = true
		if context_menu != null and context_menu.is_open():
			context_menu.close_menu()
		if game != null:
			game.set("is_mouse_peeking", true)
			game.set("mouse_peek_button", MOUSE_BUTTON_RIGHT)
	if _rmb_is_dragging and game != null:
		var latched: float = float(game.get("cam_latched_yaw_offset_deg"))
		var drag_o: float = float(game.get("cam_drag_yaw_offset_deg"))
		var max_y: float = float(game.get("cam_max_peek_yaw_deg"))
		var edge_ratio: float = absf(latched + drag_o) / maxf(max_y, 1.0)
		var soft_gain: float = lerpf(0.11, 0.035, clampf(edge_ratio, 0.0, 1.0))
		game.set("cam_drag_yaw_offset_deg", clampf(drag_o - ev.relative.x * soft_gain, -max_y - latched, max_y - latched))
		return true
	return false


func _resolve_command_target_actor() -> ValleyResidentActor:
	if game == null or scene_loader == null or scene_loader.current_scene_path.begins_with("guest://"):
		return null
	var act: ValleyResidentActor = game.call("get_command_resident") as ValleyResidentActor if game.has_method("get_command_resident") else null
	if act != null and is_instance_valid(act):
		return act
	for cand in scene_loader.resident_actors:
		if is_instance_valid(cand) and not cand.is_queued_for_deletion():
			game.call("select_command_resident", cand)
			return cand
	return null


func build_context_actions_at(screen_pos: Vector2) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	var act: ValleyResidentActor = _resolve_command_target_actor()
	if act == null:
		return actions
	var cid: String = act.char_id

	# 1. Portal target -> go inside / outside
	var portal: Dictionary = game.call("_portal_hit", screen_pos)
	if not portal.is_empty():
		var dest: String = String(portal.get("destination", ""))
		var dest_in: bool = not scene_loader.is_indoor_scene
		actions.append({
			"label": "去屋内" if dest_in else "去屋外",
			"item_short": "木门",
			"icon": "home",
			"char_id": cid,
			"cmd": {"verb": "walk", "target_scene": dest, "target_uid": String(portal.get("uid", ""))},
		})
		return actions

	# 2. Functional asset target
	var uid: String = String(game.call("_raycast_functional_asset", screen_pos))
	if not uid.is_empty():
		var rec: Dictionary = scene_loader.find_record_by_uid(uid)
		var rd: Dictionary = rec.get("data", {}) if not rec.is_empty() else {}
		var bid: String = String(rd.get("id", "")).to_lower()
		var meta: Dictionary = scene_loader.catalog.get_block(bid) if scene_loader.catalog != null else {}
		var tags: Array = meta.get("tags", []) as Array if meta.get("tags", null) is Array else []
		var item_short: String = _short_item_tag(bid, String(meta.get("label", "")))
		var dish_ctx_it: Dictionary = _resolve_tabletop_dish_item_for_record(rd)
		if not dish_ctx_it.is_empty():
			if _is_dish_cool_for_reheat(dish_ctx_it) and runtime != null and runtime.has_nearby_heat_station():
				actions.append({
					"kind": "reheat_dish",
					"label": "端去复热",
					"item_short": "料理",
					"icon": "tea",
					"dish_item_id": String(dish_ctx_it.get("item_id", "")),
				})
			actions.append({
				"kind": "host_shared_meal",
				"label": "招呼共餐",
				"item_short": "料理",
				"icon": "tea",
				"dish_item_id": String(dish_ctx_it.get("item_id", "")),
			})
		elif _is_dining_table_block(bid):
			var carried_dish: Dictionary = _find_player_cooked_dish_item()
			if not carried_dish.is_empty():
				actions.append({
					"kind": "host_shared_meal",
					"label": "摆菜共餐",
					"item_short": "餐桌",
					"icon": "tea",
					"dish_item_id": String(carried_dish.get("item_id", "")),
					"table_uid": uid,
				})
		if "mailbox" in bid:
			actions.append({
				"kind": "check_mailbox",
				"label": "看信箱",
				"item_short": "信箱",
				"icon": "home",
				"inst_uid": uid,
			})

		if uid == "starter_shop_01" or "market_stall" in bid or "shop" in bid:
			actions.append({
				"label": "去逛摊位",
				"item_short": "小摊",
				"icon": "shop",
				"char_id": cid,
				"cmd": {"verb": "walk", "target_uid": uid},
			})
		if "seat" in bid or "chair" in bid or "bench" in bid or "sofa" in bid or "bed" in bid or tags.has("seating"):
			actions.append({
				"label": "坐这里",
				"item_short": item_short,
				"icon": "seat",
				"char_id": cid,
				"cmd": {"verb": "sit", "target_uid": uid},
			})
		if "book" in bid or "desk" in bid or "bookcase" in bid:
			actions.append({
				"label": "看书",
				"item_short": "书本",
				"icon": "book",
				"char_id": cid,
				"cmd": {"verb": "read", "target_uid": uid},
			})
		if "tea" in bid or "coffee" in bid or "table" in bid:
			actions.append({
				"label": "喝茶",
				"item_short": "茶具",
				"icon": "tea",
				"char_id": cid,
				"cmd": {"verb": "tea", "target_uid": uid},
			})
		if "lamp" in bid or "lantern" in bid or "sconce" in bid or tags.has("lighting"):
			actions.append({
				"label": "开关灯",
				"item_short": "灯具",
				"icon": "lamp",
				"char_id": cid,
				"cmd": {"verb": "light", "target_uid": uid},
			})
		if "planter" in bid or "flower" in bid or "garden" in bid or "pot" in bid:
			actions.append({
				"label": "照料花圃",
				"item_short": "花盆",
				"icon": "water",
				"char_id": cid,
				"cmd": {"verb": "water", "target_uid": uid},
			})
			if runtime != null and runtime.garden != null and not scene_loader.current_scene_path.begins_with("guest://"):
				if not runtime.garden.list_plants_in_plot(uid).is_empty():
					actions.append({
						"kind": "clear_garden_plot",
						"label": "清理花圃",
						"item_short": "花盆",
						"icon": "leaf",
						"plot_uid": uid,
					})
		if "tree_apple" in bid:
			actions.append({
				"label": "采果子",
				"item_short": "果树",
				"icon": "leaf",
				"char_id": cid,
				"cmd": {"verb": "forage", "target_uid": uid},
			})
		if "stove" in bid or "kitchen" in bid or "counter" in bid:
			actions.append({
				"label": "做饭",
				"item_short": "灶台",
				"icon": "tea",
				"char_id": cid,
				"cmd": {"verb": "cook", "target_uid": uid},
			})
		if actions.is_empty():
			actions.append({
				"label": "过去看看",
				"item_short": item_short,
				"icon": "pin",
				"char_id": cid,
				"cmd": {"verb": "walk", "target_uid": uid},
			})
		return actions

	# 3. Ground or water cell target (check both y=-0.20 water surface and y=0.0 ground)
	var g_hit: Dictionary = _raycast_ground_point(screen_pos)
	var w_hit: Dictionary = _raycast_ground_point(screen_pos, -ValleyTerrainGrid.WATER_DROP)
	var water_cell := Vector2i(-999, -999)
	if bool(w_hit.get("ok", false)):
		water_cell = _find_water_cell_at(w_hit["pos"])
	if water_cell == Vector2i(-999, -999) and bool(g_hit.get("ok", false)):
		water_cell = _find_water_cell_at(g_hit["pos"])
	if water_cell != Vector2i(-999, -999):
		var fish_shore: Vector3 = g_hit.get("pos", Vector3.ZERO) if bool(g_hit.get("ok", false)) else Vector3.ZERO
		if runtime != null and runtime.fishing != null and game != null and game.get("terrain_grid") != null:
			var sr: Dictionary = runtime.fishing.find_shore_for_water(game.get("terrain_grid"), water_cell)
			if bool(sr.get("ok", false)):
				fish_shore = sr["shore_pos"]
		actions.append({
			"label": "去钓鱼",
			"item_short": "水岸",
			"icon": "fish",
			"char_id": cid,
			"water_cell": water_cell,
			"cmd": {"verb": "fish", "target_pos": [fish_shore.x, fish_shore.y, fish_shore.z], "meta": {"water_cell": water_cell}},
		})
		if runtime != null and runtime.fishing != null and not scene_loader.current_scene_path.begins_with("guest://"):
			if not runtime.fishing.get_stocked_fish_in_scene(scene_loader.current_scene_path).is_empty():
				actions.append({
					"kind": "scoop_stocked_fish",
					"label": "捞回放养鱼",
					"item_short": "池塘",
					"icon": "fish",
					"water_cell": water_cell,
				})
	if bool(g_hit.get("ok", false)):
		var gpos: Vector3 = g_hit["pos"]
		actions.append({
			"label": "过来",
			"item_short": "",
			"icon": "pin",
			"char_id": cid,
			"cmd": {"verb": "walk", "target_pos": [gpos.x, gpos.y, gpos.z]},
		})
		if act.is_seated_or_seating():
			actions.append({
				"label": "起身",
				"item_short": "",
				"icon": "seat",
				"char_id": cid,
				"cmd": {"verb": "stand"},
			})
	return actions


func trigger_right_click_at(screen_pos: Vector2, append_mode: bool = false) -> bool:
	if runtime != null and runtime.onboarding != null and runtime.onboarding.phase in ["ticket", "pitch_tent", "name_island"]:
		return false
	var actions: Array[Dictionary] = build_context_actions_at(screen_pos)
	if actions.is_empty():
		return false
	if append_mode:
		var primary: Dictionary = actions[0].duplicate(true)
		primary["mode"] = "append"
		_execute_context_action(primary)
		return true
	if context_menu != null:
		context_menu.open_at(screen_pos, actions)
	return true


func _on_context_action_selected(act: Dictionary) -> void:
	_execute_context_action(act)


func _execute_context_action(act: Dictionary) -> void:
	var kind: String = String(act.get("kind", "command"))
	if kind == "reheat_dish":
		if runtime != null:
			var rh: Dictionary = runtime.reheat_dish_item(String(act.get("dish_item_id", "")))
			var hud_r = game.get("pocket_hud") if game != null else null
			if hud_r != null and hud_r.has_method("show_toast"):
				hud_r.call("show_toast", "已经重新温热好啦" if bool(rh.get("ok", false)) else String(rh.get("reason_zh", "靠近篝火或灶台就能温热啦")))
		return
	if kind == "host_shared_meal":
		if runtime != null:
			var mr: Dictionary = runtime.host_tabletop_shared_meal(String(act.get("dish_item_id", "")), String(act.get("table_uid", "")))
			var hud_m = game.get("pocket_hud") if game != null else null
			if not bool(mr.get("ok", false)) and hud_m != null and hud_m.has_method("show_toast"):
				hud_m.call("show_toast", String(mr.get("reason_zh", "桌旁还没有空椅子，放把椅子就能围坐啦")))
		return
	if kind == "scoop_stocked_fish":
		if runtime != null and runtime.has_method("scoop_nearest_stocked_fish_to_bag"):
			var sc_r: Dictionary = runtime.scoop_nearest_stocked_fish_to_bag(act.get("water_cell", Vector2i(-999, -999)))
			var hud_sc = game.get("pocket_hud") if game != null else null
			if hud_sc != null and hud_sc.has_method("show_toast"):
				hud_sc.call("show_toast", ("已将%s捞回行囊" % String(sc_r.get("title", "小鱼"))) if bool(sc_r.get("ok", false)) else String(sc_r.get("reason_zh", "暂时没捞到")))
		return
	if kind == "clear_garden_plot":
		var puid_c: String = String(act.get("plot_uid", ""))
		if runtime != null and runtime.garden != null and runtime.world_session != null and not puid_c.is_empty():
			var clr_r: Dictionary = runtime.world_session.commit_gameplay_op(scene_loader, float(runtime.world_session.solar_hour), func() -> Dictionary:
				return runtime.garden.clear_plot_plants(puid_c)
			)
			var hud_cl = game.get("pocket_hud") if game != null else null
			if bool(clr_r.get("ok", false)):
				ToyboxSfx.play("crop_pluck", self, 0.04, -1.5)
				if runtime.world_visuals != null:
					runtime.world_visuals.sync_garden_plants()
				if hud_cl != null and hud_cl.has_method("show_toast"):
					hud_cl.call("show_toast", "已清理出空花圃，可以重新播种啦")
			elif hud_cl != null and hud_cl.has_method("show_toast"):
				hud_cl.call("show_toast", "这里已经是空花圃啦")
		return
	if kind == "check_mailbox":
		var mb_uid: String = String(act.get("inst_uid", ""))
		var mb_rec: Dictionary = scene_loader.find_record_by_uid(mb_uid) if scene_loader != null else {}
		var day_m: int = int(runtime.world_session.world_clock.day_serial) if (runtime != null and runtime.world_session != null and runtime.world_session.world_clock != null) else 1
		_interact_with_mailbox(mb_uid, mb_rec, day_m)
		return
	if kind == "gift_choice":
		var mode: String = String(act.get("gift_mode", "give"))
		if runtime != null:
			var g_res: Dictionary = runtime.gift_or_show_item_to_resident(
				String(act.get("from_id", "player")),
				String(act.get("to_cid", "")),
				String(act.get("item_id", "")),
				mode
			)
			var hud = game.get("pocket_hud")
			if hud != null:
				if bool(g_res.get("ok", false)):
					hud.call("show_toast", "已送出" if mode == "give" else "已展示")
				else:
					hud.call("show_toast", "暂时无法转交")
				if hud.has_method("_rebuild_backpack_modal") and String(hud.get("active_modal")) == "backpack":
					hud.call("_rebuild_backpack_modal")
		return

	if autonomy_director == null:
		return
	var cid: String = String(act.get("char_id", ""))
	var cmd: Dictionary = (act.get("cmd", {}) as Dictionary).duplicate(true)
	var mode_s: String = String(act.get("mode", "replace"))
	var cmd_verb: String = String(cmd.get("verb", "")).strip_edges().to_lower()
	if cmd_verb == "fish":
		var wcell: Vector2i = act.get("water_cell", Vector2i.ZERO)
		var shore_pos: Vector3 = Vector3.ZERO
		var tpos: Variant = cmd.get("target_pos", null)
		if tpos is Array and (tpos as Array).size() >= 3:
			shore_pos = Vector3(float(tpos[0]), float(tpos[1]), float(tpos[2]))
		_dispatch_fishing_command(cid, wcell, shore_pos, mode_s)
		return

	var res: Dictionary = autonomy_director.execute_player_command(cid, cmd, mode_s, "player")
	if not bool(res.get("ok", false)):
		var hud_e = game.get("pocket_hud")
		if hud_e != null and hud_e.has_method("show_toast"):
			hud_e.call("show_toast", String(res.get("reason_zh", "暂时做不到")))
	else:
		var hud_ok = game.get("pocket_hud")
		if hud_ok != null and hud_ok.has_method("sync_top_bar"):
			hud_ok.call("sync_top_bar")


func _short_item_tag(bid: String, label: String) -> String:
	if "chair" in bid or "bench" in bid or "sofa" in bid:
		return "座椅"
	if "book" in bid:
		return "书本"
	if "desk" in bid:
		return "书桌"
	if "table" in bid:
		return "小桌"
	if "lamp" in bid or "lantern" in bid:
		return "灯具"
	if "planter" in bid or "flower" in bid:
		return "花圃"
	if "tree" in bid:
		return "果树"
	if "stall" in bid or "shop" in bid:
		return "小摊"
	var clean: String = label.strip_edges()
	return clean.substr(0, 2) if clean.length() >= 2 else clean


func _raycast_interactive_collider(screen_pos: Vector2) -> Dictionary:
	if game == null:
		return {}
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	var vp: SubViewport = game.get("sub_viewport") as SubViewport
	if cam == null or vp == null:
		return {}
	var vp_pt: Vector2 = game.call("screen_to_sub_vp", screen_pos)
	var ro: Vector3 = cam.project_ray_origin(vp_pt)
	var rd: Vector3 = cam.project_ray_normal(vp_pt)
	var space: PhysicsDirectSpaceState3D = vp.find_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ro, ro + rd * 120.0, ValleyPhysicsContract.LAYER_INTERACTIVE_DEVICE)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return {}
	var col: Object = hit.get("collider", null)
	if not (col is Node):
		return {}
	var cn: Node = col as Node
	var out: Dictionary = {}
	if cn.has_meta("fallen_fruit_uid"):
		out["fallen_fruit_uid"] = String(cn.get_meta("fallen_fruit_uid"))
	if cn.has_meta("fish_shadow_cell"):
		out["fish_shadow_cell"] = cn.get_meta("fish_shadow_cell")
	if cn.has_meta("inst_uid") and not String(cn.get_meta("inst_uid")).begins_with("fallen_fruit::"):
		out["inst_uid"] = String(cn.get_meta("inst_uid"))
	return out


func _find_fallen_fruit_at_screen_pos(screen_pos: Vector2, max_px: float = 34.0) -> String:
	if runtime == null or runtime.foraging == null or scene_loader == null or scene_loader.is_indoor_scene:
		return ""
	var ground_fruits: Array[Dictionary] = runtime.foraging.list_fruits_in_scene(scene_loader.current_scene_path, "world_ground")
	var best_uid: String = ""
	var best_d: float = max_px
	for gf in ground_fruits:
		var fp: Variant = gf.get("pos", null)
		if fp is Vector3:
			var sp: Vector2 = _world_to_screen((fp as Vector3) + Vector3(0.0, 0.16, 0.0))
			if sp.x > -900.0:
				var d: float = sp.distance_to(screen_pos)
				if d <= best_d:
					best_d = d
					best_uid = String(gf.get("fruit_uid", ""))
	return best_uid


func _update_world_hover_hint(screen_pos: Vector2) -> void:
	_hover_cursor_pos = screen_pos
	var next_label: String = ""
	var hud = game.get("pocket_hud") if game != null else null
	var wb = game.get("workbench") if game != null else null
	var ob_block: bool = runtime != null and runtime.onboarding != null and runtime.onboarding.phase in ["ticket", "pitch_tent", "name_island"]
	var blocked: bool = ob_block or has_blocking_popup() or (wb != null and bool(wb.get("is_open"))) or (hud != null and (not String(hud.get("active_modal")).is_empty() or bool(hud.get("is_resident_card_open"))))
	if not blocked and game != null and scene_loader != null and not scene_loader.is_indoor_scene:
		if not _find_fallen_fruit_at_screen_pos(screen_pos, 34.0).is_empty():
			next_label = "拾取苹果"
		elif game.call("_raycast_resident", screen_pos) != null:
			next_label = ""
		else:
			var portal: Dictionary = game.call("_portal_hit", screen_pos)
			if not portal.is_empty():
				next_label = "进帐篷" if "03_starter_tent" in String(portal.get("destination", "")) else "进小屋"
			else:
				var dev_hit: Dictionary = _raycast_interactive_collider(screen_pos)
				if not String(dev_hit.get("fallen_fruit_uid", "")).is_empty():
					next_label = "拾取苹果"
				elif dev_hit.get("fish_shadow_cell", null) is Vector2i:
					next_label = "钓鱼"
				elif not String(dev_hit.get("inst_uid", "")).is_empty():
					var uid: String = String(dev_hit["inst_uid"])
					var rec: Dictionary = scene_loader.find_record_by_uid(uid)
					var rd_h: Dictionary = rec.get("data", {}) as Dictionary
					var bid: String = String(rd_h.get("id", "")).to_lower()
					var hov_dish: Dictionary = _resolve_tabletop_dish_item_for_record(rd_h)
					if not hov_dish.is_empty():
						next_label = "温热料理" if (_is_dish_cool_for_reheat(hov_dish) and runtime != null and runtime.has_nearby_heat_station()) else "招呼共餐"
					elif _is_dining_table_block(bid) and not _find_player_cooked_dish_item().is_empty():
						next_label = "摆菜共餐"
					elif "mailbox" in bid:
						next_label = "看信箱"
					elif "tree_apple" in bid:
						next_label = "摇果树"
					elif uid == "starter_shop_01" or "market_stall" in bid:
						next_label = "逛杂货摊"
					elif "wooden_trunk" in bid and not String(rd_h.get("item_id", "")).is_empty():
						next_label = "打开储物箱"
					elif "campfire" in bid or "cook_counter" in bid or "stove" in bid:
						next_label = "生火做饭"
					elif runtime != null and runtime.garden != null and not runtime.garden.get_plot(uid).is_empty():
						var plants: Array[Dictionary] = runtime.garden.list_plants_in_plot(uid)
						var day_hv: int = int(runtime.world_session.world_clock.day_serial) if (runtime.world_session != null and runtime.world_session.world_clock != null) else 1
						var ready_name := ""
						var dry_cnt: int = 0
						var prog_str := ""
						for pl in plants:
							var pid_hv: String = String(pl.get("plant_id", ""))
							var sp_d: Dictionary = runtime.garden.get_species(String(pl.get("species_id", "")))
							var sp_zh: String = String(sp_d.get("harvest_title_zh", sp_d.get("name_zh", "作物")))
							if bool(runtime.garden.can_harvest(pid_hv, false).get("ok", false)):
								ready_name = sp_zh
								break
							if int(pl.get("last_watered_day", -999)) < day_hv:
								dry_cnt += 1
							if prog_str.is_empty():
								var req_d: int = maxi(1, int(sp_d.get("growth_days", 3)))
								prog_str = "%s %d/%d天" % [sp_zh, mini(req_d, int(pl.get("growth_days", 0))), req_d]
						if not ready_name.is_empty():
							next_label = "可收获 · %s" % ready_name
						elif not plants.is_empty():
							next_label = ("待浇水 · %s" if dry_cnt > 0 else "已浇水 · %s") % prog_str
						else:
							next_label = "点击播种"
	elif not blocked and game != null and scene_loader != null and scene_loader.is_indoor_scene:
		var portal_in: Dictionary = game.call("_portal_hit", screen_pos)
		if not portal_in.is_empty():
			next_label = "出去"
		else:
			var dev_in: Dictionary = _raycast_interactive_collider(screen_pos)
			if not String(dev_in.get("inst_uid", "")).is_empty():
				var uid_i: String = String(dev_in["inst_uid"])
				var rec_i: Dictionary = scene_loader.find_record_by_uid(uid_i)
				var rd_i: Dictionary = rec_i.get("data", {}) as Dictionary
				var bid_i: String = String(rd_i.get("id", "")).to_lower()
				var hov_dish_i: Dictionary = _resolve_tabletop_dish_item_for_record(rd_i)
				if not hov_dish_i.is_empty():
					next_label = "温热料理" if (_is_dish_cool_for_reheat(hov_dish_i) and runtime != null and runtime.has_nearby_heat_station()) else "招呼共餐"
				elif _is_dining_table_block(bid_i) and not _find_player_cooked_dish_item().is_empty():
					next_label = "摆菜共餐"
				elif "wooden_trunk" in bid_i and not String(rd_i.get("item_id", "")).is_empty():
					next_label = "打开储物箱"
				elif "cook_counter" in bid_i or "stove" in bid_i:
					next_label = "生火做饭"

	if next_label != _hover_hint_label:
		_hover_hint_label = next_label
		var want_hand: bool = not _hover_hint_label.is_empty()
		if want_hand != _hover_hand_active:
			_hover_hand_active = want_hand
			DisplayServer.cursor_set_shape(DisplayServer.CURSOR_POINTING_HAND if want_hand else DisplayServer.CURSOR_ARROW)


func _raycast_ground_point(screen_pos: Vector2, plane_y: float = 0.0) -> Dictionary:
	if game == null:
		return {"ok": false}
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	if cam == null:
		return {"ok": false}
	var vp_pt: Vector2 = game.call("screen_to_sub_vp", screen_pos)
	var ro: Vector3 = cam.project_ray_origin(vp_pt)
	var rd: Vector3 = cam.project_ray_normal(vp_pt)
	if absf(rd.y) < 0.001:
		return {"ok": false}
	var t_val: float = (plane_y - ro.y) / rd.y
	if t_val <= 0.0 or t_val > 160.0:
		return {"ok": false}
	return {"ok": true, "pos": ro + rd * t_val}


func _trigger_interactive_water_plop(world_pos: Vector3) -> void:
	ToyboxSfx.play("water_plop", self, 0.08)
	_water_fx_world_pos = Vector3(world_pos.x, -0.18, world_pos.z)
	_water_fx_kind = "ripple"
	_water_fx_timer = 0.90
	var now_t: float = float(Time.get_ticks_msec()) * 0.001
	_water_ripples_meta.append({"pos": Vector2(world_pos.x, world_pos.z), "start_s": now_t, "max_r": 0.95})
	while _water_ripples_meta.size() > 4:
		_water_ripples_meta.pop_front()
	_water_ripples_dirty = true
	_sync_active_water_ripples()
	if game != null and game.has_method("request_3d_frame"):
		game.call("request_3d_frame", 6)
	queue_redraw()


func _sync_active_water_ripples() -> void:
	var tg = game.get("terrain_grid") if game != null else null
	if tg == null or tg.get("mat_water") == null:
		_water_ripples_meta.clear()
		_water_ripples_dirty = false
		return
	var now_t: float = float(Time.get_ticks_msec()) * 0.001
	var kept: Array[Dictionary] = []
	var packed := PackedVector4Array()
	for entry in _water_ripples_meta:
		var ph: float = (now_t - float(entry.get("start_s", now_t))) / 1.15
		if ph >= 0.0 and ph < 1.0:
			kept.append(entry)
			var p2: Vector2 = entry["pos"] as Vector2
			packed.append(Vector4(p2.x, p2.y, clampf(ph, 0.0, 0.999), float(entry.get("max_r", 0.95))))
	_water_ripples_meta = kept
	var cnt: int = packed.size()
	while packed.size() < 4:
		packed.append(Vector4(0.0, 0.0, 1.0, 0.5))
	var wm: ShaderMaterial = tg.mat_water as ShaderMaterial
	wm.set_shader_parameter("player_ripple_count", cnt)
	wm.set_shader_parameter("player_ripples", packed)
	_water_ripples_dirty = false


func _find_water_cell_at(world_pos: Vector3) -> Vector2i:
	if game == null or scene_loader == null or scene_loader.is_indoor_scene:
		return Vector2i(-999, -999)
	var tg = game.get("terrain_grid")
	if tg == null or not bool(tg.get("is_active")):
		return Vector2i(-999, -999)
	var c_sz: float = maxf(0.1, float(tg.get("cell_size_m")))
	var ox: float = float(tg.get("origin_x"))
	var oz: float = float(tg.get("origin_z"))
	var cols: int = int(tg.get("cols"))
	var rows: int = int(tg.get("rows"))
	var gc: int = int(floorf((world_pos.x - ox) / c_sz))
	var gr: int = int(floorf((world_pos.z - oz) / c_sz))
	if gc < 0 or gc >= cols or gr < 0 or gr >= rows:
		return Vector2i(-999, -999)
	if tg.is_water(gc, gr):
		return Vector2i(gc, gr)
	return Vector2i(-999, -999)


# =============================================================================
# Fishing 4-Beat Event Handling & CatchCard
# =============================================================================
func _clear_bite_alert_bubble(actor_id: String = "") -> void:
	var target_id: String = actor_id if not actor_id.is_empty() else _active_bite_actor_id
	if not target_id.is_empty():
		var act: ValleyResidentActor = _find_actor_by_id(target_id)
		if act != null:
			var b_info: Dictionary = act.active_bubble_info
			if String(b_info.get("text", "")) == "!" or String(b_info.get("emote", "")) == "alert":
				act.clear_pixel_bubble()
	elif scene_loader != null:
		for act2 in scene_loader.resident_actors:
			if is_instance_valid(act2):
				var b_info2: Dictionary = act2.active_bubble_info
				if String(b_info2.get("text", "")) == "!" or String(b_info2.get("emote", "")) == "alert":
					act2.clear_pixel_bubble()
	if actor_id.is_empty() or actor_id == _active_bite_actor_id:
		_active_bite_actor_id = ""


func clear_transient_fishing_ui(clear_catch_card: bool = false) -> void:
	_active_player_cast_id = ""
	_active_bite_cast_id = ""
	_bite_elapsed_s = 0.0
	_bite_auto_reeled = false
	_clear_bite_alert_bubble("")
	if clear_catch_card:
		_confirm_catch_to_bag()


func _bind_baker(baker: UgcThumbnailBaker) -> void:
	if baker == null or baker == _bound_baker:
		return
	_bound_baker = baker
	if baker.has_signal("thumbnails_ready") and not baker.thumbnails_ready.is_connected(_on_thumbnails_ready):
		baker.thumbnails_ready.connect(_on_thumbnails_ready)


func _on_thumbnails_ready(_stats: Dictionary) -> void:
	if _catch_art != null and is_instance_valid(_catch_art):
		_catch_art.queue_redraw()
	if _gift_art != null and is_instance_valid(_gift_art):
		_gift_art.queue_redraw()


func _active_win_size() -> Vector2:
	if game != null and game.has_method("_get_active_window_size"):
		return game.call("_get_active_window_size") as Vector2
	return get_viewport_rect().size


func _on_fishing_event(ev: Dictionary) -> void:
	var kind: String = String(ev.get("event", ""))
	var cast_id: String = String(ev.get("cast_id", ""))
	var ev_actor_id: String = String(ev.get("actor_id", ""))
	if not cast_id.is_empty() and runtime != null and runtime.fishing != null:
		var cast_chk: Dictionary = runtime.fishing.get_cast(cast_id)
		if String(cast_chk.get("controller", "")) == "player":
			_active_player_cast_id = cast_id
	if kind == "phase_changed":
		var ph: String = String(ev.get("phase", ""))
		if ph == "waiting":
			_water_fx_kind = "ripple"
			_water_fx_timer = 0.9
		elif ph == "nibbling":
			_water_fx_kind = "nibble"
			_water_fx_timer = 0.65
			ToyboxSfx.play("water_plop", self, 0.05, -5.0)
		elif ph in ["reeling", "done", "cancelled", "escaped", "missed"]:
			_clear_bite_alert_bubble(ev_actor_id)
	elif kind == "nibble":
		_water_fx_kind = "nibble"
		_water_fx_timer = 0.45
		ToyboxSfx.play("water_plop", self, 0.05, -5.0)
	elif kind == "bite_started":
		_active_bite_cast_id = cast_id
		_bite_elapsed_s = 0.0
		_bite_auto_reeled = false
		UI.play_sfx("bite", self)
		ToyboxSfx.play("water_plop", self, 0.16)
		if runtime != null and runtime.fishing != null:
			var c_d: Dictionary = runtime.fishing.get_cast(cast_id)
			var cid: String = String(c_d.get("actor_id", ev_actor_id))
			_active_bite_actor_id = cid
			var act: ValleyResidentActor = _find_actor_by_id(cid)
			if act != null:
				act.show_pixel_bubble("alert", "!", 1.35)
	elif kind == "landed" or kind == "caught":
		_active_bite_cast_id = ""
		_clear_bite_alert_bubble(ev_actor_id)
		ToyboxSfx.play("cook_chime", self)
		show_catch_card(ev)
	elif kind == "fishing_ended":
		if cast_id == _active_player_cast_id:
			_active_player_cast_id = ""
		_active_bite_cast_id = ""
		_clear_bite_alert_bubble(ev_actor_id)
	elif kind in ["missed", "escaped", "cancelled"]:
		if kind == "cancelled" and cast_id == _active_player_cast_id:
			_active_player_cast_id = ""
		_active_bite_cast_id = ""
		_clear_bite_alert_bubble(ev_actor_id)


func show_catch_card(ev: Dictionary) -> void:
	var catch_d: Dictionary = ev.get("catch", ev) as Dictionary if ev.get("catch", null) is Dictionary else ev
	_active_catch_data = catch_d.duplicate(true)
	var spec: Dictionary = catch_d.get("specimen", {}) as Dictionary
	var enc_d: Dictionary = catch_d.get("encyclopedia", {}) as Dictionary
	var fish_name: String = String(spec.get("species_name", spec.get("name_zh", "溪鱼")))
	var sp_id: String = String(spec.get("species_id", ""))
	var p_var: String = String(spec.get("pattern_variant", "default"))
	var len_cm: float = float(spec.get("length_mm", 220)) / 10.0
	var weight_kg: float = maxf(0.05, snappedf((len_cm * len_cm * len_cm) / 145000.0, 0.01))
	var is_new_rec: bool = bool(enc_d.get("is_new_record", catch_d.get("is_new_record", false)))

	_catch_name_lbl.text = fish_name
	_catch_meta_lbl.text = "%.1f cm · %.2f kg" % [len_cm, weight_kg]
	_catch_star_icon.visible = is_new_rec

	var wb = game.get("workbench") if game != null else null
	var baker: UgcThumbnailBaker = wb.thumb_baker if (wb != null and wb.get("thumb_baker") != null) else null
	_bind_baker(baker)
	var def_id: String = ("fish_" + sp_id) if (not sp_id.is_empty() and not sp_id.begins_with("fish_")) else sp_id
	var item_preview: Dictionary = {
		"title": fish_name,
		"definition_id": def_id,
		"kind": "fish",
		"block_id": def_id if not def_id.is_empty() else String(spec.get("block_id", "prop_fish_trophy")),
		"variant": p_var,
		"state": {"species_id": sp_id, "pattern_variant": p_var},
	}
	BackpackGridView.ensure_items_baked(baker, [item_preview])
	if _catch_art != null and _catch_art.has_method("set_item"):
		_catch_art.call("set_item", item_preview, baker)

	var can_stock_here: bool = scene_loader != null and not scene_loader.is_indoor_scene and not scene_loader.current_scene_path.begins_with("guest://")
	if _catch_stock_btn != null:
		_catch_stock_btn.visible = can_stock_here
	var win_sz: Vector2 = _active_win_size()
	var is_compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	var card_w: float = (218.0 if can_stock_here else 184.0) if is_compact else (246.0 if can_stock_here else 212.0)
	var card_sz: Vector2 = Vector2(card_w, 92.0 if is_compact else 104.0)
	catch_card.custom_minimum_size = card_sz
	catch_card.size = card_sz
	catch_card.position = Vector2(
		roundf((win_sz.x - card_sz.x) * 0.5),
		roundf(maxf(48.0, win_sz.y - card_sz.y - (52.0 if is_compact else 76.0)))
	)
	if game != null and game.get("pocket_hud") != null:
		var hud_cc = game.get("pocket_hud")
		if hud_cc.get("milestones_popover") is Control:
			(hud_cc.get("milestones_popover") as Control).visible = false
	catch_card.visible = true
	_catch_auto_timer = CATCH_CARD_AUTO_BAG_SEC
	UI.play_sfx("success", self)


func _confirm_catch_to_bag() -> void:
	if catch_card != null:
		catch_card.visible = false
	_catch_auto_timer = 0.0
	_active_catch_data.clear()


func _stock_active_catch_to_pond() -> void:
	var item_id: String = String(_active_catch_data.get("item_id", ""))
	var hud = game.get("pocket_hud") if game != null else null
	if not item_id.is_empty() and runtime != null:
		var st_res: Dictionary = runtime.stock_caught_fish_to_pond(item_id)
		if bool(st_res.get("ok", false)):
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "已放养进岛上池塘")
		elif hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", String(st_res.get("reason_zh", "暂时无法放养")))
	if catch_card != null:
		catch_card.visible = false
	_catch_auto_timer = 0.0
	_active_catch_data.clear()


func _release_active_catch() -> void:
	var item_id: String = String(_active_catch_data.get("item_id", ""))
	if not item_id.is_empty() and runtime != null and runtime.world_session != null and runtime.world_session.item_ledger != null:
		runtime.world_session.commit_item_op(scene_loader, float(runtime.world_session.solar_hour), func() -> Dictionary:
			return runtime.world_session.item_ledger.consume_item(item_id, "")
		)
	if catch_card != null:
		catch_card.visible = false
	_catch_auto_timer = 0.0
	_active_catch_data.clear()
	UI.play_sfx("tab", self)


# =============================================================================
# Resident Gift Bubble & Backpack Drag-to-Resident
# =============================================================================
func _on_pending_gift_changed(offers: Array) -> void:
	_active_gift_offer = {}
	for o in offers:
		if o is Dictionary and String((o as Dictionary).get("status", "pending")) == "pending":
			_active_gift_offer = (o as Dictionary).duplicate(true)
			break
	if _active_gift_offer.is_empty():
		if gift_bubble_panel != null:
			gift_bubble_panel.visible = false
		return

	var item_id: String = String(_active_gift_offer.get("item_id", ""))
	var item_d: Dictionary = runtime.world_session.item_ledger.get_item(item_id) if (runtime != null and runtime.world_session != null and runtime.world_session.item_ledger != null) else {}
	var wb = game.get("workbench") if game != null else null
	var baker: UgcThumbnailBaker = wb.thumb_baker if (wb != null and wb.get("thumb_baker") != null) else null
	_bind_baker(baker)
	BackpackGridView.ensure_items_baked(baker, [item_d])
	if _gift_art != null and _gift_art.has_method("set_item"):
		_gift_art.call("set_item", item_d, baker)
	gift_bubble_panel.visible = true
	_sync_gift_bubble_position()
	if not _hover_hint_label.is_empty() and game != null:
		var wb_p = game.get("workbench")
		var hud_p = game.get("pocket_hud")
		if has_blocking_popup() or (wb_p != null and bool(wb_p.get("is_open"))) or (hud_p != null and (not String(hud_p.get("active_modal")).is_empty() or bool(hud_p.get("is_resident_card_open")))):
			clear_hover_hint()


func _sync_gift_bubble_position() -> void:
	if gift_bubble_panel == null or not gift_bubble_panel.visible or _active_gift_offer.is_empty():
		return
	var from_cid: String = String(_active_gift_offer.get("from_id", ""))
	var act: ValleyResidentActor = _find_actor_by_id(from_cid)
	var win_sz: Vector2 = _active_win_size()
	var bsz: Vector2 = gift_bubble_panel.get_combined_minimum_size()
	bsz.x = maxf(bsz.x, 116.0)
	bsz.y = maxf(bsz.y, 40.0)
	if act != null:
		var head_sp: Vector2 = _world_to_screen(act.global_position + Vector3(0.0, 2.5, 0.0))
		var px: float = roundf(clampf(head_sp.x - bsz.x * 0.5, 10.0, maxf(10.0, win_sz.x - bsz.x - 10.0)))
		var py: float = roundf(clampf(head_sp.y - bsz.y - 12.0, 44.0, maxf(44.0, win_sz.y - bsz.y - 54.0)))
		gift_bubble_panel.position = Vector2(px, py)
	else:
		gift_bubble_panel.position = Vector2(roundf((win_sz.x - bsz.x) * 0.5), 54.0)


func _resolve_current_gift(accept: bool) -> void:
	if _active_gift_offer.is_empty() or runtime == null:
		return
	var oid: String = String(_active_gift_offer.get("offer_id", ""))
	var res: Dictionary = runtime.resolve_resident_gift_offer(oid, accept)
	if bool(res.get("ok", false)):
		UI.play_sfx("success" if accept else "tab", self)
		var hud = game.get("pocket_hud")
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "已收下礼物" if accept else "已婉拒")
	else:
		gift_bubble_panel.visible = false


func update_world_item_drag(screen_pos: Vector2, active: bool) -> ValleyResidentActor:
	if not active or game == null:
		_drag_hover_actor = null
		_drag_hover_start_ms = 0
		return null
	var hit: ValleyResidentActor = game.call("_raycast_resident", screen_pos) as ValleyResidentActor
	if hit != _drag_hover_actor:
		_drag_hover_actor = hit
		_drag_hover_start_ms = Time.get_ticks_msec() if hit != null else 0
	return _drag_hover_actor


func finish_world_item_drag(item_id: String, from_id: String, screen_pos: Vector2) -> bool:
	var target: ValleyResidentActor = _drag_hover_actor
	var hold_ms: int = (Time.get_ticks_msec() - _drag_hover_start_ms) if (_drag_hover_actor != null and _drag_hover_start_ms > 0) else 0
	_drag_hover_actor = null
	_drag_hover_start_ms = 0
	if runtime == null or runtime.world_session == null or runtime.world_session.item_ledger == null:
		return false
	if target == null or not is_instance_valid(target):
		return _try_finish_world_object_drop(item_id, from_id, screen_pos)
	if hold_ms >= DRAG_LONG_HOLD_MS and context_menu != null:
		context_menu.open_at(screen_pos, [
			{"kind": "gift_choice", "gift_mode": "give", "label": "送礼", "item_short": "", "icon": "gift", "from_id": from_id, "to_cid": target.char_id, "item_id": item_id},
			{"kind": "gift_choice", "gift_mode": "show", "label": "展示", "item_short": "", "icon": "sparkle", "from_id": from_id, "to_cid": target.char_id, "item_id": item_id},
		])
		return true
	var res: Dictionary = runtime.gift_or_show_item_to_resident(from_id, target.char_id, item_id, "give")
	var hud = game.get("pocket_hud")
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "已送出" if bool(res.get("ok", false)) else "暂时无法送出")
	return bool(res.get("ok", false))


func _try_finish_world_object_drop(item_id: String, from_id: String, screen_pos: Vector2) -> bool:
	if game == null or scene_loader == null or scene_loader.current_scene_path.begins_with("guest://"):
		return false
	var ledger = runtime.world_session.item_ledger
	var it: Dictionary = ledger.get_item(item_id)
	if it.is_empty():
		return false
	var ikind: String = String(it.get("kind", "")).to_lower()
	var def_id: String = String(it.get("definition_id", "")).to_lower()
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var hud = game.get("pocket_hud")
	var uid: String = String(game.call("_raycast_functional_asset", screen_pos))
	if not uid.is_empty():
		var rec: Dictionary = scene_loader.find_record_by_uid(uid)
		var rd: Dictionary = rec.get("data", {}) as Dictionary
		var bid: String = String(rd.get("id", "")).to_lower()
		# 1. Drop cooked dish/tea or serving tray onto dining table
		if _is_dining_table_block(bid):
			if (ikind in ["food", "tea", "dish", "drink"]) and int(st.get("servings_left", st.get("servings_remaining", 0))) > 0:
				var mr: Dictionary = runtime.host_tabletop_shared_meal(item_id, uid)
				if bool(mr.get("ok", false)):
					if hud != null and hud.has_method("open_modal"):
						hud.call("open_modal", "")
					return true
				elif hud != null and hud.has_method("show_toast"):
					hud.call("show_toast", String(mr.get("reason_zh", "桌旁还没有空椅子")))
				return false
			if ikind == "tray" or bool(it.get("is_tray", false)) or def_id == "serving_tray_wood":
				var tr: Dictionary = runtime.serve_tray_onto_table_op(item_id, from_id, uid)
				if bool(tr.get("ok", false)):
					if hud != null and hud.has_method("show_toast"):
						hud.call("show_toast", "已将托盘端上桌面")
					return true
		# 2. Drop seed packet onto garden plot
		if runtime.garden != null and not runtime.garden.get_plot(uid).is_empty() and (ikind == "seed" or def_id.begins_with("seed_")):
			var empty_slot: int = int(runtime.garden.find_empty_slot(uid))
			var sp_id: String = String(st.get("plant_species_id", "")).strip_edges()
			if sp_id.is_empty():
				sp_id = runtime.garden.find_species_by_seed_def(def_id)
			if empty_slot >= 0 and not sp_id.is_empty():
				var day_s: int = int(runtime.world_session.world_clock.day_serial) if runtime.world_session.world_clock != null else 1
				var p_res: Dictionary = runtime.world_session.commit_gameplay_op(scene_loader, float(runtime.world_session.solar_hour), func() -> Dictionary:
					return runtime.garden.plant_seed({
						"plot_uid": uid,
						"species_id": sp_id,
						"slot": empty_slot,
						"actor_id": from_id if not from_id.is_empty() else "player",
						"day_serial": day_s,
						"seed_item_id": item_id,
						"item_ledger": ledger,
					})
				)
				if bool(p_res.get("ok", false)):
					UI.play_sfx("success", self)
					if runtime.world_visuals != null:
						runtime.world_visuals.sync_garden_plants()
					if hud != null and hud.has_method("show_toast"):
						hud.call("show_toast", "种下了%s" % String(it.get("title", "种子")).replace("种子包", "").replace("花种包", ""))
					return true
	# 3. Drop caught fish into outdoor pond water
	if ikind == "fish" and not scene_loader.is_indoor_scene:
		var w_hit: Dictionary = _raycast_ground_point(screen_pos, -ValleyTerrainGrid.WATER_DROP)
		var g_hit: Dictionary = _raycast_ground_point(screen_pos)
		var wcell := Vector2i(-999, -999)
		if bool(w_hit.get("ok", false)):
			wcell = _find_water_cell_at(w_hit["pos"])
		if wcell == Vector2i(-999, -999) and bool(g_hit.get("ok", false)):
			wcell = _find_water_cell_at(g_hit["pos"])
		if wcell != Vector2i(-999, -999):
			var st_f: Dictionary = runtime.stock_caught_fish_to_pond(item_id)
			if bool(st_f.get("ok", false)):
				ToyboxSfx.play("water_plop", self, 0.04, 0.0)
				if hud != null and hud.has_method("show_toast"):
					hud.call("show_toast", "已放养进岛上池塘")
				return true
			elif hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", String(st_f.get("reason_zh", "暂时无法放养")))
	return false


func _find_actor_by_id(cid: String) -> ValleyResidentActor:
	if scene_loader == null or cid.is_empty():
		return null
	var low: String = cid.strip_edges().to_lower()
	for a in scene_loader.resident_actors:
		if is_instance_valid(a) and a.char_id.to_lower() == low:
			return a
	return null
