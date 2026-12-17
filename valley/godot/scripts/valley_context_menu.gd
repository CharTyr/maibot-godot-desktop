extends Control
class_name ValleyContextMenu
## Mai Valley · Minimal Warm Stepped-Pixel Right-Click Context Menu
## Concise verb labels (<=4 chars) + optional 2-char item short tag; zero keycap text or pure black.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

signal action_selected(action: Dictionary)
signal menu_closed

var _panel: UI.PocketShellPanel = null
var _list_vbox: VBoxContainer = null
var _actions: Array[Dictionary] = []
var _is_open: bool = false


func _init() -> void:
	name = "ValleyContextMenu"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	visible = false

	_panel = UI.PocketShellPanel.new(false, 10, 6, 6)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	_list_vbox = VBoxContainer.new()
	_list_vbox.add_theme_constant_override("separation", 4)
	_panel.add_child(_list_vbox)


func is_open() -> bool:
	return _is_open and visible


func open_at(screen_pos: Vector2, actions: Array[Dictionary]) -> void:
	if actions.is_empty():
		close_menu()
		return
	_actions = actions.duplicate(true)
	for ch in _list_vbox.get_children():
		_list_vbox.remove_child(ch)
		ch.queue_free()

	for idx in range(_actions.size()):
		var act: Dictionary = _actions[idx]
		var verb_label: String = String(act.get("label", "前往")).strip_edges()
		if verb_label.length() > 6:
			verb_label = verb_label.substr(0, 6)
		var item_short: String = String(act.get("item_short", "")).strip_edges()
		if item_short.length() > 3:
			item_short = item_short.substr(0, 3)
		var icon_id: String = String(act.get("icon", "pin"))
		var text_disp: String = verb_label if item_short.is_empty() else ("%s·%s" % [verb_label, item_short])

		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var px_f: Font = UI.get_pixel_font()
		var text_w: float = float(text_disp.length()) * 13.0 + 36.0
		if px_f != null:
			text_w = px_f.get_string_size(text_disp, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 38.0
		btn.custom_minimum_size = Vector2(maxf(112.0, ceilf(text_w)), 28)
		btn.text = text_disp
		btn.icon = UI.get_icon(icon_id, UI.COL_LIGHT_TEXT, 12)
		btn.add_theme_constant_override("h_separation", 6)
		if px_f != null:
			btn.add_theme_font_override("font", px_f)
		btn.add_theme_font_size_override("font_size", 12)
		for st in ["normal", "hover", "pressed"]:
			var fill_c: Color = UI.COL_LIGHT_KEY_HOVER if st == "hover" else (Color("#DCECD6") if st == "pressed" else UI.COL_LIGHT_KEY)
			var edge_c: Color = UI.COL_INK if st != "normal" else UI.COL_LIGHT_LCD_RULE
			var sb: StyleBox = UI.make_pixel_tile_style(fill_c, edge_c, UI.COL_LIGHT_KEY_HI, 4)
			sb.content_margin_left = 8
			sb.content_margin_right = 8
			sb.content_margin_top = 4
			sb.content_margin_bottom = 4
			btn.add_theme_stylebox_override(st, sb)
			btn.add_theme_color_override("font_color" if st == "normal" else ("font_" + st + "_color"), UI.COL_LIGHT_TEXT)

		var cap_act: Dictionary = act.duplicate(true)
		btn.pressed.connect(func() -> void:
			UI.play_sfx("press", self)
			close_menu()
			action_selected.emit(cap_act)
		)
		_list_vbox.add_child(btn)

	_panel.reset_size()
	var panel_sz: Vector2 = _panel.get_combined_minimum_size()
	var win_sz: Vector2 = get_viewport_rect().size
	if win_sz.x < 64.0:
		win_sz = Vector2(1320.0, 828.0)
	var px: float = roundf(clampf(screen_pos.x + 6.0, 8.0, maxf(8.0, win_sz.x - panel_sz.x - 8.0)))
	var py: float = roundf(clampf(screen_pos.y + 6.0, 8.0, maxf(8.0, win_sz.y - panel_sz.y - 8.0)))
	_panel.position = Vector2(px, py)
	_panel.size = panel_sz
	visible = true
	_is_open = true
	UI.play_sfx("tab", self)


func close_menu() -> void:
	if not _is_open and not visible:
		return
	_is_open = false
	visible = false
	_actions.clear()
	menu_closed.emit()


func get_action_labels() -> PackedStringArray:
	var out := PackedStringArray()
	for a in _actions:
		out.append(String(a.get("label", "")))
	return out


func _input(event: InputEvent) -> void:
	if not _is_open or not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_menu()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if _panel != null and not _panel.get_global_rect().has_point(mb.position):
			close_menu()
			# Only consume click if NOT hovering a HUD button so clicking HUD chrome works in one click
			var hov_c: Control = get_viewport().gui_get_hovered_control()
			var hit_hud_btn: bool = hov_c != null and (hov_c is BaseButton or hov_c is LineEdit)
			if mb.button_index == MOUSE_BUTTON_LEFT and not hit_hud_btn:
				get_viewport().set_input_as_handled()
