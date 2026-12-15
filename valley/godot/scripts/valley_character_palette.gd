extends VBoxContainer
## 内嵌的 HSV 调色盘。拖动只预览，结束一次调色才写入历史。
signal previewed(color: Color)
signal finished(keep: bool)

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const Ink = preload("res://scripts/valley_character_ink.gd")
const PICKS := ["ed897e", "f6bb86", "f4da9f", "9cbd83", "5faa99", "77aacc", "888bc0", "b584b0", "e59caf", "65455d"]
var _recent: Array[Color] = []
var _swatches: Array[Button] = []
var _title: Label
var _before: ColorRect
var _after: ColorRect
var _white: GradientTexture2D
var _shade: GradientTexture2D
var _rainbow: GradientTexture2D
var _h := 0.0
var _s := 0.0
var _v := 0.0
var plane: Control
var hue: Control
var hex_input: LineEdit
var cancel: Button
var done: Button


func _init() -> void:
	add_theme_constant_override("separation", 12)
	_white = _gradient([Color.WHITE, Color(1,1,1,0)])
	_shade = _gradient([Color(0,0,0,0), Color("0b080a")], true)
	var spectrum := []
	for i in 7:
		spectrum.append(Color.from_hsv(i / 6.0, 1, 1))
	_rainbow = _gradient(spectrum)
	var head := _row()
	_title = UI.make_label("", UI.COL_LIGHT_TEXT, 24)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	head.add_child(UI.make_label("原色", UI.COL_LIGHT_DIM))
	_before = _sample(head)
	head.add_child(UI.make_label("新色", UI.COL_LIGHT_DIM))
	_after = _sample(head)
	plane = _pad(false)
	plane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	plane.draw.connect(_draw_plane)
	hue = _pad(true)
	hue.draw.connect(_draw_hue)
	var values := _row()
	values.add_child(UI.make_label("色号   #", UI.COL_LIGHT_TEXT, 12))
	hex_input = LineEdit.new()
	hex_input.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	hex_input.custom_minimum_size = Vector2(136,36)
	hex_input.max_length = 7
	hex_input.select_all_on_focus = true
	hex_input.add_theme_stylebox_override("normal", UI.make_lcd_style(false, 8, 10, 4))
	hex_input.add_theme_stylebox_override("focus", UI.make_pixel_tile_style(UI.COL_LIGHT_KEY_HOVER, Color("548064"), UI.COL_LIGHT_KEY_HI, 8))
	hex_input.add_theme_color_override("caret_color", UI.COL_INK)
	hex_input.add_theme_color_override("selection_color", UI.COL_MINT)
	hex_input.add_theme_color_override("font_selected_color", UI.COL_INK)
	hex_input.add_theme_font_size_override("font_size", 12)
	hex_input.text_changed.connect(_read_hex)
	hex_input.text_submitted.connect(func(_text: String) -> void:
		if not done.disabled:
			finished.emit(true)
	)
	values.add_child(hex_input)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	values.add_child(gap)
	var reset := UI.PocketKeyButton.new("undo", "回到原色", false, "normal", Vector2(116, 34), false, "回到原色")
	reset.pressed.connect(func() -> void: _set_color(_before.color))
	values.add_child(reset)
	add_child(UI.make_label("最近用色与推荐色", UI.COL_LIGHT_DIM))
	var picks := _row()
	for i in PICKS.size():
		var key := Button.new()
		key.focus_mode = Control.FOCUS_NONE
		key.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key.custom_minimum_size.y = 34
		key.pressed.connect(func() -> void: _set_color(_choice(i)))
		picks.add_child(key)
		_swatches.append(key)
	var actions := _row()
	cancel = UI.PocketKeyButton.new("", "取消", false, "normal", Vector2(110,40), false, "取消")
	done = UI.PocketKeyButton.new("check", "完成调色", false, "mint", Vector2(160,40), false, "完成调色")
	for button in [cancel, done]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(button)
	cancel.pressed.connect(finished.emit.bind(false))
	done.pressed.connect(finished.emit.bind(true))


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	return row


func _sample(parent: Control) -> ColorRect:
	var sample := ColorRect.new()
	sample.custom_minimum_size = Vector2(66, 32)
	parent.add_child(sample)
	return sample


func _gradient(colors: Array, vertical: bool = false) -> GradientTexture2D:
	var grad := Gradient.new()
	var offsets := PackedFloat32Array()
	for i in colors.size():
		offsets.append(float(i) / (colors.size() - 1))
	grad.offsets = offsets
	grad.colors = PackedColorArray(colors)
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_to = Vector2.DOWN if vertical else Vector2.RIGHT
	tex.width = 2 if vertical else 512
	tex.height = 256 if vertical else 2
	return tex


func _pad(is_hue: bool) -> Control:
	var pad := Control.new()
	pad.mouse_default_cursor_shape = Control.CURSOR_CROSS
	pad.custom_minimum_size.y = 28 if is_hue else 156
	pad.gui_input.connect(_drag.bind(pad, is_hue))
	add_child(pad)
	return pad


func _draw_plane() -> void:
	var rect := Rect2(Vector2.ZERO, plane.size)
	plane.draw_rect(rect, Color.from_hsv(_h, 1, 1))
	plane.draw_texture_rect(_white, rect, false)
	plane.draw_texture_rect(_shade, rect, false)
	var cursor := (Vector2(_s, 1.0 - _v) * (plane.size - Vector2.ONE)).round()
	plane.draw_rect(Rect2(cursor - Vector2(7,7), Vector2(14,14)), UI.COL_INK, false, 4)
	plane.draw_rect(Rect2(cursor - Vector2(7,7), Vector2(14,14)), Color.WHITE, false, 2)


func _draw_hue() -> void:
	hue.draw_texture_rect(_rainbow, Rect2(Vector2.ZERO, hue.size), false)
	var rect := Rect2(roundf(_h * (hue.size.x - 1)) - 4, -2, 8, hue.size.y + 4)
	hue.draw_rect(rect, UI.COL_INK, false, 4)
	hue.draw_rect(rect, Color.WHITE, false, 2)


func _drag(event: InputEvent, pad: Control, is_hue: bool) -> void:
	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
			return
	elif not event is InputEventMouseMotion or not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		return
	hex_input.release_focus()
	var fraction: Vector2 = (event.position / (pad.size - Vector2.ONE)).clamp(Vector2.ZERO, Vector2.ONE)
	if is_hue:
		_h = fraction.x
	else:
		_s = fraction.x
		_v = 1.0 - fraction.y
	_sync(Color.from_hsv(_h, _s, _v), true)
	pad.accept_event()


func _choice(i: int) -> Color:
	return _recent[i] if i < _recent.size() else Color(PICKS[i - _recent.size()])


func begin(label: String, color: Color) -> void:
	_title.text = label + " · 调色"
	_before.color = color
	_set_color(color, false)
	for i in _swatches.size():
		var tint := _choice(i)
		var key := _swatches[i]
		key.tooltip_text = "#" + tint.to_html(false).to_upper()
		key.add_theme_stylebox_override("normal", UI.make_pixel_tile_style(tint, tint.darkened(0.12), tint.lightened(0.18)))
		for state in ["hover", "pressed"]:
			key.add_theme_stylebox_override(state, UI.make_pixel_tile_style(tint, UI.COL_INK, tint.lightened(0.18)))


func remember() -> void:
	var color := _after.color
	_recent.erase(color)
	_recent.push_front(color)
	if _recent.size() > PICKS.size():
		_recent.pop_back()


func _read_hex(value: String) -> void:
	var rgb := value.trim_prefix("#")
	if not Ink.is_rgb(rgb):
		done.disabled = true
		hex_input.add_theme_color_override("font_color", Color("b44843"))
		return
	_set_color(Color.html(rgb), true, false)


func _set_color(color: Color, notify: bool = true, update_text: bool = true) -> void:
	_h = color.h
	_s = color.s
	_v = color.v
	_sync(color, notify, update_text)


func _sync(color: Color, notify: bool, update_text: bool = true) -> void:
	# 与保存贴图一致，将纯黑映射到项目的深色描边。
	color = Ink.color(color.to_html(false))
	_after.color = color
	if update_text:
		hex_input.text = color.to_html(false).to_upper()
	done.disabled = false
	hex_input.add_theme_color_override("font_color", UI.COL_LIGHT_TEXT)
	plane.queue_redraw()
	hue.queue_redraw()
	if notify:
		previewed.emit(color)
