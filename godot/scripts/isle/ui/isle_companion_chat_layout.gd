extends RefCounted
## Shared by one chat surface at a time. Content signals invalidate the snapshot,
## while scrolling and viewport height changes only select visible rows.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const FONT_SIZE := 12

var total_height := 0.0
var line_height: float
var _drawer: bool
var _dirty := true
var _width := 0.0
var _font: Font
var _ready := false
var _blocks: Array[Dictionary] = []
var _bottoms := PackedFloat32Array()
var _measurements: Dictionary = {}


func _init(drawer: bool) -> void:
	_drawer = drawer
	line_height = 14.0 if drawer else 16.0


func invalidate() -> void:
	_dirty = true


func ensure(companion: Variant, font: Font, width: float, ready: bool = false) -> void:
	if font != _font or width != _width or ready != _ready:
		_measurements.clear()
		_font = font
		_width = width
		_ready = ready
	elif not _dirty:
		return
	_dirty = false
	total_height = 0.0
	_blocks.clear()
	_bottoms.clear()
	var messages: Array = companion.call("get_messages") if companion != null else []
	var max_width := maxf(88.0, width * 0.84) if _drawer else minf(width * 0.78, 360.0)
	var next_measurements := {}
	for msg in messages:
		var who := String(msg.get("who", "bot"))
		var text := String(msg.get("text", "")).strip_edges()
		if text.is_empty():
			continue
		var moment := who == "moment"
		var cta_width := 58.0 if moment and ready and not _drawer else 0.0
		var limit := width if _drawer and moment else max_width
		var wrap_width := limit - (28.0 if _drawer else 16.0 + cta_width)
		# Retain measurements only for text still in the bounded conversation.
		var key := [text, wrap_width]
		var measured: Dictionary = _measurements.get(key, {})
		if measured.is_empty():
			var lines := M.wrap_text_px(text.replace("\r\n", "\n").replace("\r", "\n"), wrap_width, FONT_SIZE)
			var longest := 0.0
			for line in lines:
				longest = maxf(longest, M.measure_text_px(line, FONT_SIZE))
			measured = {"lines": lines, "width": longest}
		next_measurements[key] = measured
		var bubble_w := float(measured["width"]) + (24.0 if _drawer else 16.0 + cta_width)
		var bubble_h := 10.0 + line_height * maxi(1, measured["lines"].size())
		if _drawer and moment:
			bubble_h += 18.0
		_blocks.append({
			"who": who, "lines": measured["lines"], "y": total_height,
			"w": clampf(ceilf(bubble_w), 52.0 if _drawer else 48.0, limit), "h": bubble_h,
			"pending": bool(msg.get("pending", false)), "has_cta": cta_width > 0.0,
			"summary": String(msg.get("moment_summary", text)) if moment else "",
		})
		_bottoms.append(total_height + bubble_h)
		total_height += bubble_h + 6.0
	_measurements = next_measurements


func visible_blocks(scroll: float, height: float) -> Array[Dictionary]:
	var visible: Array[Dictionary] = []
	for i in range(_bottoms.bsearch(scroll, false), _blocks.size()):
		if float(_blocks[i]["y"]) >= scroll + height:
			break
		visible.append(_blocks[i])
	return visible


func visible_lines(first_y: float, count: int, view: Rect2) -> Vector2i:
	# Half-open range of complete text lines, including bubbles taller than the viewport.
	return Vector2i(
		clampi(ceili((view.position.y - first_y) / line_height), 0, count),
		clampi(floori((view.end.y - first_y) / line_height), 0, count)
	)
