extends Control
## Player and bound agent edit the same versioned Markdown, separately for each resident.
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Key = preload("res://scripts/isle/ui/isle_millennium_button.gd")

var editor := TextEdit.new()
var cancel := Key.new("chevron_left", "返回", "normal", Vector2(96, 34), false, "返回")
var apply := Key.new("check", "保存", "coral", Vector2(96, 34), false, "保存")
var title := ""
var card := Rect2()
var on_save: Callable


func _init() -> void:
	add_child(editor)
	add_child(cancel)
	add_child(apply)


func _ready() -> void:
	hide()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	cancel.pressed.connect(hide)
	apply.pressed.connect(func() -> void:
		if on_save.call(editor.text):
			hide()
	)
	editor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	editor.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	editor.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	editor.add_theme_font_size_override("font_size", 12)
	editor.add_theme_constant_override("line_spacing", 4)
	editor.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	editor.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	editor.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#F9F6E7"), 10, 8))
	editor.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#F9F6E7"), 10, 8))
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	var sz := (size - Vector2(32, 32)).min(Vector2(560, 450))
	card = Rect2(((size - sz) / 2).round(), sz)
	editor.position = card.position + Vector2(16, 44)
	editor.size = sz - Vector2(32, 106)
	cancel.position = Vector2(card.position.x + 16, card.end.y - 48)
	apply.position = card.end - Vector2(112, 48)
	queue_redraw()


func open(name_text: String, markdown: String, save: Callable) -> void:
	title = name_text + "的档案"
	on_save = save
	editor.text = markdown
	editor.clear_undo_history()
	show()
	_layout()
	editor.grab_focus()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#34283A66"))
	M._draw_round_box(self, card, Color("#EFE5CB"), M.COL_LINE, 2, 16)
	M.draw_text(self, M.get_body_font(), card.position + Vector2(18, 29), title, HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 36, 12)
