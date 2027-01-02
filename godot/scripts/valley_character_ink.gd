extends RefCounted
## 48 × 46 画布。新笔迹可绑定原图部位，旧笔迹保留自由绘制的行为。
const SIZE := Vector2i(48, 46)
const BOOT_ROW := 40
const PREFIX := "MVOC2."
const OLD_PREFIX := "MVOC1."
const MAX_CODE := 6000000
const MAX_SWAPS := 256
const ERASE := "-"


# 在合成时保留当前编辑层的原图、笔迹结果与前景遮挡。即使相邻图层颜色相同也能区分。
class Layer:
	var part: String
	var base: Image
	var painted: Image
	var cover: Image
	var face: Image
	var fringe: Image
	var other_eye_state: Image

	func _init(slot: String) -> void:
		part = slot

	func target(p: Vector2i) -> String:
		if base.get_pixelv(p).a == 0:
			return ""
		if part in ["eye", "front_hair", "back_hair"]:
			return part
		if not part.is_empty():
			return "item"
		if face == null or fringe.get_pixelv(p).a > 0 or face.get_pixelv(p).a == 0:
			return "hair"
		return "eye" if face.get_pixelv(p) != other_eye_state.get_pixelv(p) else "face"

	func visible_at(p: Vector2i) -> bool:
		return cover.get_pixelv(p).a == 0 and painted.get_pixelv(p).a > 0


static func canvas() -> Image:
	return Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)


static func stamp(image: Image, pattern: Array, colors: Array, x0: int, y0: int, step: int = 1) -> void:
	for y in pattern.size():
		for x in pattern[y].length():
			var px: int = x0 + x * step
			var mark: String = pattern[y][x]
			if mark != "." and px >= 0 and px < SIZE.x:
				image.set_pixel(px, y0 + y, colors[int(mark)])


static func is_rgb(value: Variant) -> bool:
	if not value is String or value.length() != 6:
		return false
	for c in value:
		if not c in "0123456789abcdefABCDEF":
			return false
	return true


static func color(value: String) -> Color:
	return Color.html(value) if value.hex_to_int() != 0 else Color("#231918")


static func valid(pixels: Variant, poses: Array) -> bool:
	if not pixels is Dictionary or pixels.size() > poses.size():
		return false
	for slot in pixels:
		if not slot in poses or not pixels[slot] is Dictionary or pixels[slot].size() > SIZE.x * SIZE.y:
			return false
		for key in pixels[slot]:
			if not key is String or not key.is_valid_int() or key.length() > 4 or key != str(int(key)):
				return false
			if int(key) < 0 or int(key) >= SIZE.x * SIZE.y:
				return false
			var value: Variant = pixels[slot][key]
			if not is_rgb(value) and not (value is String and value == ERASE):
				return false
	return true


static func valid_targets(targets: Variant, pixels: Dictionary, body: bool) -> bool:
	if not targets is Dictionary:
		return false
	for slot in targets:
		if not pixels.has(slot) or not targets[slot] is Dictionary:
			return false
		for key in targets[slot]:
			var part: Variant = targets[slot][key]
			if not pixels[slot].has(key) or not part is String:
				return false
			if part not in (["hair", "face", "eye"] if body else ["item"]):
				return false
	return true


static func valid_body_layers(layers: Variant, poses: Array) -> bool:
	if not layers is Dictionary:
		return false
	for sub in layers:
		if not sub is String or sub not in ["eye", "front_hair", "back_hair"] or not layers[sub] is Dictionary:
			return false
		var d: Dictionary = layers[sub]
		for k in d:
			if k not in ["pixels", "targets", "swaps"]:
				return false
		var px: Variant = d.get("pixels", {})
		if not valid(px, poses):
			return false
		if d.has("targets"):
			var tg: Variant = d["targets"]
			if not tg is Dictionary:
				return false
			for slot in tg:
				if not px.has(slot) or not tg[slot] is Dictionary:
					return false
				for key in tg[slot]:
					if not px[slot].has(key) or not (tg[slot][key] is String) or tg[slot][key] != sub:
						return false
		if d.has("swaps") and not valid_swaps(d["swaps"]):
			return false
	return true


static func set_point(data: Dictionary, slot: String, key: String, value: String, target: String) -> void:
	# 清除或改成自由笔迹时也要撤掉原来的绑定。
	for field in ["pixels", "targets"]:
		var entry := value if field == "pixels" else target
		if not entry.is_empty():
			if not data.has(field):
				data[field] = {}
			if not data[field].has(slot):
				data[field][slot] = {}
			data[field][slot][key] = entry
		elif data.get(field, {}).has(slot):
			var points: Dictionary = data[field][slot]
			points.erase(key)
			if points.is_empty():
				data[field].erase(slot)
			if field == "targets" and data[field].is_empty():
				data.erase(field)


static func draw_layer(frame: Image, layer: Dictionary, targets: Dictionary, source: Layer, blink: bool) -> void:
	for key in layer:
		var p := Vector2i(int(key) % SIZE.x, int(key) / SIZE.x)
		var value: String = layer[key]
		if targets.has(key):
			if source == null or source.target(p) != targets[key]:
				continue
			if blink and targets[key] == "eye" and value != ERASE:
				continue
		# 保持步态切片的双脚轮廓，靴子仍可上色。
		if p.y >= BOOT_ROW and (value == ERASE or frame.get_pixelv(p).a == 0):
			continue
		frame.set_pixelv(p, Color.TRANSPARENT if value == ERASE else color(value))


static func valid_swaps(swaps: Variant) -> bool:
	if not swaps is Dictionary or swaps.size() > MAX_SWAPS:
		return false
	for key in swaps:
		if not is_rgb(key) or not is_rgb(swaps[key]):
			return false
	return true


static func apply(frame: Image, style: Dictionary, pose: String, source: Layer, blink: bool) -> void:
	var swaps := {}
	for key in style.get("swaps", {}):
		swaps[key.hex_to_int()] = color(style.swaps[key])
	swap_palette(frame, swaps)
	if style.get("pixels", {}).has(pose):
		draw_layer(frame, style.pixels[pose], style.get("targets", {}).get(pose, {}), source, blink)


static func swap_palette(frame: Image, swaps: Dictionary) -> void:
	if swaps.is_empty():
		return
	for y in frame.get_height():
		for x in frame.get_width():
			var c := frame.get_pixel(x, y)
			if c.a > 0.5:
				var key := c.to_rgba32() >> 8
				if swaps.has(key):
					frame.set_pixel(x, y, swaps[key])


static func swap_color(recipe: Dictionary, src: Color, dest: Color) -> Dictionary:
	var before := src.to_html(false)
	var after := color(dest.to_html(false)).to_html(false)
	if src.a < 0.5 or before == after:
		return recipe
	var next := recipe.duplicate(true)
	var swaps: Dictionary = next.get("swaps", {})
	next["swaps"] = swaps
	# 连续点染同一色时，更新原色的映射，避免多次重放与循环替换。
	for key in swaps.keys():
		if swaps[key] == before:
			if key == after:
				swaps.erase(key)
			else:
				swaps[key] = after
	if not recipe.get("swaps", {}).has(before):
		swaps[before] = after
	if swaps.size() > MAX_SWAPS:
		return {}
	for layer in next.get("pixels", {}).values():
		for key in layer:
			if layer[key] != ERASE and color(layer[key]).to_html(false) == before:
				layer[key] = after
	return next


static func to_code(recipe: Dictionary) -> String:
	return PREFIX + Marshalls.raw_to_base64(JSON.stringify(recipe).to_utf8_buffer())


static func decode(text: String) -> Variant:
	var prefix := OLD_PREFIX if text.begins_with(OLD_PREFIX) else PREFIX
	if text.length() > MAX_CODE or not text.begins_with(prefix):
		return null
	var encoded := text.trim_prefix(prefix)
	if encoded.is_empty() or encoded.length() % 4 != 0:
		return null
	for c in encoded:
		if not c in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=":
			return null
	var raw := Marshalls.base64_to_raw(encoded)
	if raw.is_empty() or raw[0] != "{".unicode_at(0):
		return null
	# 造型码里只有英文键名、数字和十六进制色值。
	for byte in raw:
		if byte > 127:
			return null
	var json := JSON.new()
	return json.data if json.parse(raw.get_string_from_ascii()) == OK else null
