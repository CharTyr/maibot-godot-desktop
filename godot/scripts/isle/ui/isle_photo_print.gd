extends Control
## The HUD's stepped paper and pixel lettering, with long edges drawn at display resolution.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const BirdPhoto = preload("res://scripts/isle/pasture/bird_photo.gd")

var _caption := ""
var _grid: BirdPhoto.TiltedPrint
var _photo: Rect2
var _pose: Transform2D
var _display_scale := 1.0
var _tint: Color
var _veil: Color


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func present(grid: BirdPhoto.TiltedPrint, photo: Rect2, pose: Transform2D, display_scale: float,
		title: String, tint: Color, veil: Color, opacity: float) -> void:
	_display_scale = display_scale
	_grid = grid
	_photo = photo
	_pose = pose
	_tint = tint
	_veil = veil
	position = pose.origin * display_scale
	rotation = pose.get_rotation()
	modulate.a = opacity
	_caption = M.fit_text_px(title, photo.size.x, 12)
	queue_redraw()


func _paper_layer(rect: Rect2, fill: Color) -> void:
	# One HUD pixel per step, including the outline. Stroke the long runs
	# directly in window pixels so the tilt doesn't magnify stair-stepping.
	var s := _display_scale
	var half := rect.size * 0.5 - Vector2.ONE * 0.5
	var points := PackedVector2Array()
	for corner in 4:
		var turn := Transform2D(corner * PI * 0.5, Vector2.ZERO)
		var extent := half if corner % 2 == 0 else Vector2(half.y, half.x)
		for step in [Vector2(0, 3), Vector2(1, 3), Vector2(1, 2), Vector2(2, 2),
				Vector2(2, 1), Vector2(3, 1), Vector2(3, 0)]:
			points.append((rect.get_center() + turn * (extent - step)) * s)
	draw_colored_polygon(points, fill)
	points.append(points[0])
	draw_polyline(points, M.COL_LINE, s, true)


func _draw_caption() -> void:
	# Follow the paper baseline, but keep each 12px glyph on an integer grid.
	var font := M.get_body_font()
	var spacing := M._glyph_spacing_px(font)
	var to_local_space := get_transform().affine_inverse()
	var x := -M.measure_text_px(_caption) * 0.5
	var y := M.text_baseline_y(_photo.end.y, 26)
	for ch in _caption:
		var origin := ((_pose * Vector2(x, y)) * _display_scale).round()
		draw_set_transform(to_local_space * origin, -rotation, Vector2.ONE * _display_scale)
		M.draw_text(self, font, Vector2.ZERO, ch)
		x += M.measure_text_px(ch) + spacing


func _draw() -> void:
	var card := _photo.grow_individual(8, 8, 8, 26)
	_paper_layer(Rect2(card.position + Vector2(0, 2), card.size), M.COL_KEY_SIDE)
	_paper_layer(card, M.COL_SCREEN)
	var inset := Rect2(_photo.position * _display_scale, _photo.size * _display_scale)
	_grid.draw_on(self, _photo, _pose, _tint, _display_scale)
	if _veil.a > 0.008:
		draw_rect(inset, _veil)
	draw_rect(inset, M.COL_LINE, false, _display_scale, true)
	_draw_caption()
