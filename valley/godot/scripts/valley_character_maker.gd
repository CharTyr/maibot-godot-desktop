extends RefCounted
## 固定画布的 OC 配方。合成只依赖参数和物品数据，无需载入居民立绘。
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Ink = preload("res://scripts/valley_character_ink.gd")
const Head = preload("res://scripts/valley_character_head.gd")
const Clothes = preload("res://scripts/valley_character_clothes.gd")
const POSES := ["front", "diag", "side", "back", "side_left", "diag_left", "sit"]
const HAIR := ["碎短发", "内扣短发", "蓬松卷发", "波浪长发", "及腰直发", "外翘中发",
	"精灵短发", "齐肩直发", "水母头", "层次狼尾", "螺旋卷", "公主切"]
const LOCKS := ["无", "双丸子", "麻花辫", "双马尾", "高马尾", "低双髻",
	"侧麻花", "短双尾", "折耳髻", "侧马尾", "双环辫", "冲天翘"]
const OUTFITS := ["旅行外套", "格纹围巾", "学院套装", "鲸尾裙", "打底装", "条纹潜水服", "树叶潜水服", "自制短衫", "自制连衣裙"]
const FACES := ["自然", "雀斑", "红晕"]
const MOUTHS := ["无", "微笑", "抿嘴", "惊讶", "猫嘴"]
const CLIPS := ["无", "雏菊", "樱结", "嫩芽", "星星"]
const DYES := ["原色", "雪松", "栗棕", "杏糖", "莓果", "藤紫", "海盐", "薄荷", "月白"]
const SKINS := ["原色", "瓷白", "蜜桃", "杏仁", "蜂蜜", "焦糖", "栗子", "可可", "深棕"]
# 每条色阶分别给轮廓、暗面、中间色、高光。第一格使用部件的默认色。
const RAMPS := [
	[],
	[0x302635, 0x413647, 0x54495c, 0x82758a],
	[0x482837, 0x743d37, 0xa45b43, 0xcf8866],
	[0x904236, 0xd47442, 0xf5ac5d, 0xffda96],
	[0x653045, 0x994254, 0xd66a78, 0xf8a995],
	[0x493255, 0x704f84, 0x9d79af, 0xd9b0cf],
	[0x303354, 0x46598d, 0x678ac1, 0xacdaeb],
	[0x28434b, 0x38645e, 0x5e9d89, 0xb2cea1],
	[0x685469, 0xa78d9b, 0xe3cfc6, 0xfff0d8],
]
# 肤色暗线、腮红、阴影、亮面。同一色阶用于脸颊、手指和露出的腿部。
const SKIN_RAMPS := [
	[],
	[0xa6616c, 0xffbcb6, 0xf9c9bf, 0xffede4],
	[0x934f4b, 0xfca07e, 0xeaaa8d, 0xffd9bc],
	[0x90514b, 0xf19276, 0xe49d79, 0xfcc69c],
	[0x824640, 0xe88066, 0xcb805e, 0xf1b178],
	[0x72383a, 0xd26c59, 0xb76952, 0xde945f],
	[0x5a3030, 0xbd5a4b, 0x995043, 0xbb7452],
	[0x4c2830, 0xa74c48, 0x824235, 0xa85e43],
	[0x3d2530, 0x8d4140, 0x673637, 0x88493c],
]
const OPTIONS := {
	"skin": SKINS, "face": FACES,
	"eye_shape": ["杏眼", "圆眼", "垂眼", "细长", "猫瞳"], "eyes": DYES, "left_eye": DYES,
	"eye_gap": ["标准", "靠近", "分开"], "eye_level": ["标准", "偏高", "偏低"],
	"brows": ["自然", "平眉", "挑眉", "八字眉", "无"], "mouth": MOUTHS,
	"hair": HAIR, "bangs": ["碎刘海", "齐刘海", "遮右眼", "遮左眼", "中分", "露额",
		"眉上短刘海", "空气刘海", "桃心刘海", "斜分", "海浪卷", "一绺长刘海"],
	"locks": LOCKS, "hair_color": DYES, "tips": DYES, "dye": ["发尾", "半染", "挑染"],
	"ears": ["无", "猫耳", "垂耳", "弯角"], "ear_color": DYES,
	"outfit": OUTFITS, "fabric": DYES, "trim": DYES, "boots": DYES,
	"bottom": ["原样", "百褶裙", "短裤", "长裤"], "bottom_color": DYES,
	"hat": ["无", "贝雷帽", "蕾丝发带", "星芒发箍", "暖心发箍", "星辰礼帽", "醒狮头饰"], "hat_color": DYES, "glasses": ["无", "圆镜"],
	"clip": CLIPS, "clip_color": DYES,
}
const COLOR_FIELDS := ["hair_color", "eyes", "left_eye", "tips", "skin", "fabric", "trim", "boots", "clip_color", "ear_color", "bottom_color", "hat_color"]


static func new_recipe() -> Dictionary:
	var recipe := {"version": 2, "pixels": {}, "swaps": {}, "styles": {}}
	for field in OPTIONS:
		recipe[field] = 0
	recipe.outfit = Wardrobe.SLOTS.outfit.find("")
	return recipe


# 每种发色的推荐瞳色、衣物主色和点缀色。仅用于随机搭配，编辑器仍可任意组合。
const COLOR_PAIRS := [
	[[0, 7, 6], [7, 6, 2], [6, 5, 4]],
	[[4, 5, 8], [6, 6, 3], [7, 7, 8]],
	[[7, 7, 3], [0, 6, 8], [3, 4, 2]],
	[[7, 7, 2], [6, 6, 3], [0, 5, 8]],
	[[7, 4, 5], [6, 6, 4], [5, 5, 8]],
	[[0, 6, 5], [4, 5, 4], [3, 5, 8]],
	[[3, 2, 8], [0, 6, 8], [5, 5, 6]],
	[[3, 2, 7], [6, 6, 8], [4, 7, 4]],
	[[0, 6, 5], [7, 7, 2], [4, 5, 4]],
]


static func from_seed(value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = value
	var recipe := new_recipe()
	for field in OPTIONS:
		var lim: int = 5 if field == "outfit" else (3 if field == "hat" else OPTIONS[field].size())
		recipe[field] = rng.randi_range(0, lim - 1)
	# 保留参考脸的大眼和低眼位作为主要落点。发色决定随机配色的选择范围。
	for field in ["eyes", "eye_shape", "left_eye", "tips", "ears", "locks", "clip", "face", "mouth", "bottom", "hat", "glasses", "eye_gap", "eye_level", "brows"]:
		if rng.randf() < 0.68:
			recipe[field] = 0
	if recipe.hat:
		recipe.ears = 0
		recipe.locks = 0
	if recipe.ears:
		recipe.locks = 0
	if recipe.hair in [3, 4, 8, 10, 11] and recipe.locks in [2, 3, 5, 6, 7, 9, 10]:
		recipe.locks = 0
	if recipe.glasses:
		recipe.bangs = 4
		recipe.eye_level = 0
		recipe.eye_gap = 0
	if recipe.hat or recipe.ears:
		recipe.clip = 0
	if recipe.bangs in [2, 3]:
		recipe.eye_gap = 0
	if recipe.tips:
		recipe.tips = [3, 5, 3, 8, 8, 4, 8, 6, 5][recipe.hair_color]
	var palette: Array = COLOR_PAIRS[recipe.hair_color][rng.randi_range(0, 2)]
	recipe.eyes = palette[0]
	if recipe.left_eye:
		recipe.left_eye = 0 if rng.randf() < 0.65 else palette[2]
	if recipe.outfit == 4:
		recipe.fabric = 0
		recipe.trim = palette[1]
	else:
		recipe.fabric = palette[1] if rng.randf() < 0.55 else 0
		recipe.trim = 0 if recipe.fabric else palette[2]
	recipe.bottom_color = palette[2] if recipe.bottom else 0
	for field in ["boots", "ear_color", "clip_color", "hat_color"]:
		recipe[field] = 0
	return recipe


static func read_spec(spec: Dictionary) -> Dictionary:
	return read_recipe(Wardrobe.join(spec))


static func read_recipe(raw: Variant) -> Dictionary:
	# JSON 读回的索引是浮点数。未知版本仍可作为普通角色包加载。
	if not raw is Dictionary or not (raw.get("version") is float or raw.get("version") is int) or raw.version not in [1, 1.0, 2, 2.0]:
		return {}
	var pixels: Variant = raw.get("pixels", {})
	if not Ink.valid(pixels, POSES) or not Ink.valid_targets(raw.get("targets", {}), pixels, true):
		return {}
	var swaps: Variant = raw.get("swaps", {})
	var styles: Variant = raw.get("styles", {})
	if not Ink.valid_swaps(swaps) or not styles is Dictionary:
		return {}
	var recipe := {"version": 2, "pixels": pixels.duplicate(true), "swaps": {}, "styles": styles.duplicate(true)}
	if raw.has("targets"):
		recipe["targets"] = raw.targets.duplicate(true)
	if not Wardrobe.normalize_styles(recipe.styles, POSES, DYES.size()):
		return {}
	for key in swaps:
		recipe.swaps[key.to_lower()] = swaps[key].to_lower()
	for field in OPTIONS:
		var value: Variant = raw.get(field)
		if raw.version == 1 and field in ["eye_gap", "eye_level", "brows"]:
			value = 0
		if field in COLOR_FIELDS and Ink.is_rgb(value):
			recipe[field] = value.to_lower()
			continue
		if not (value is int or value is float) or not is_finite(value) or value < 0 or value >= OPTIONS[field].size() or value != int(value):
			return {}
		recipe[field] = int(value)
	# 旧版的第 5 种发束是披肩长发，现在归到后发。原世界中的贴图在确认编辑之前保持原样。
	if raw.version == 1 and recipe.locks == 4:
		recipe.hair = 4
		recipe.locks = 0
	return recipe


static func ramp_for(value: Variant, skin: bool = false) -> Array:
	if not value is String:
		return SKIN_RAMPS[value] if skin else RAMPS[value]
	var base := Ink.color(value)
	var deep := base.lerp(Color("#281a29"), 0.65)
	var shade := base.lerp(Color("#35202e"), 0.33)
	var light := base.lerp(Color("#fff2dc"), 0.42)
	var colors := [deep, base.lerp(Color("#d24552"), 0.42), base.lerp(Color("#8c4145"), 0.30), base] if skin else [deep, shade, base, light]
	var result := []
	for c in colors:
		result.append(c.to_rgba32() >> 8)
	return result


static func _colors(value: Variant, fallback: Array, skin: bool = false) -> Array:
	var ramp := ramp_for(value, skin)
	var colors := []
	for hex in fallback if ramp.is_empty() else ramp:
		colors.append(Color.hex((hex << 8) | 255))
	return colors


static func _palette(r: Dictionary) -> Dictionary:
	var hair := _colors(r.hair_color, [0xb45a39, 0xdb724b, 0xf9a263, 0xffc990])
	var eyes := _colors(r.eyes, [0x60333c, 0x3363b7, 0x3fabed, 0xabe4fc])
	return {
		"skin": _colors(r.skin, [0x964e51, 0xffccbd, 0xf9bdab, 0xffeadb], true),
		"eyes": eyes, "left_eye": _colors(r.left_eye, []) if r.left_eye else eyes,
		"hair": hair, "tips": _colors(r.tips, []), "ears": _colors(r.ear_color, []) if r.ear_color else hair,
		"fabric": _colors(r.fabric, Clothes.FABRICS[r.outfit]), "trim": _colors(r.trim, Clothes.TRIMS[r.outfit]),
		"boots": _colors(r.boots, [0x422a2d, 0x673725, 0x93572d, 0xbe7953]),
		"bottom": _colors(r.bottom_color, Clothes.BOTTOM_COLORS[r.bottom]),
		"hat": _colors(r.hat_color, Clothes.HAT_COLORS[r.hat]), "clip": _colors(r.clip_color, []),
	}


static func _overlay(frame: Image, layer: Image) -> void:
	frame.blend_rect(layer, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)


static func _compose(frame: Image, part: String, image: Image, style: Dictionary, slot: String,
		selection: Ink.Layer, source: Ink.Layer = null, blink: bool = false) -> void:
	var selected := selection != null and selection.part == part
	if selected:
		source = selection
	elif source == null and style.get("targets", {}).has(slot):
		source = Ink.Layer.new(part)
	if source != null:
		source.base = image.duplicate()
	Ink.apply(image, style, slot, source, blink)
	if selected:
		selection.painted = image
		selection.cover = Ink.canvas()
	elif selection != null and selection.painted != null:
		_overlay(selection.cover, image)
	_overlay(frame, image)


static func _frame(r: Dictionary, pose: int, blink: bool, colors: Dictionary, selection: Ink.Layer = null) -> Image:
	var slot: String = POSES[pose]
	var frame := Ink.canvas()
	for part in ["outfit", "bottom"]:
		var id := Wardrobe.item(r, part)
		if id.is_empty():
			continue
		var garment := Clothes.render(part, r, pose, colors)
		_compose(frame, part, garment, r.styles.get(id, {}), slot, selection)
	var layers := Head.hair(r, pose, colors)
	var head: Image = layers.back
	var body: Ink.Layer = selection if selection != null and selection.part.is_empty() else null
	if body == null and r.get("targets", {}).has(slot):
		body = Ink.Layer.new("")
	Head.add_ears(layers.front, r, pose, colors)
	# 背面长发落在衣服上，其余朝向让肩膀和手臂挡住后发。
	if pose != 3:
		for y in range(26, Ink.BOOT_ROW):
			for x in Ink.SIZE.x:
				if frame.get_pixel(x, y).a > 0:
					head.set_pixel(x, y, Color.TRANSPARENT)
		var face := Head.face(r, pose, colors, blink)
		if body != null:
			body.face = face
			body.fringe = layers.front
			body.other_eye_state = Head.face(r, pose, colors, not blink)
		_overlay(head, face)
	_overlay(head, layers.front)
	_compose(frame, "", head, r, slot, selection, body, blink)
	for part in ["glasses", "hat", "clip"]:
		if not r[part]:
			continue
		var layer := Clothes.render(part, r, pose, colors)
		_compose(frame, part, layer, r.styles.get(Wardrobe.item(r, part), {}), slot, selection)
	return frame


func render(recipe: Dictionary, pose: int, blink: bool = false, selection: Ink.Layer = null) -> Image:
	return _frame(recipe, pose, blink, _palette(recipe), selection)


# 取界面色片时也复用渲染色阶，跟随发色、瞳色和当前物品的默认色。
static func swatch(r: Dictionary, field: String) -> Color:
	var c := _palette(r)
	if field == "clip_color" and not r.clip_color:
		return Color.hex((Clothes.MOTIF_COLORS[maxi(1, r.clip)][2] << 8) | 255)
	if field == "hat_color" and not r.hat and not r.hat_color:
		return Color.hex((Clothes.HAT_COLORS[1][2] << 8) | 255)
	if field == "bottom_color" and not r.bottom and not r.bottom_color:
		return Color.hex((Clothes.BOTTOM_COLORS[1 if r.outfit in [2,3] else 3][2] << 8) | 255)
	var key: String = {"hair_color": "hair", "ear_color": "ears", "tips": "tips" if r.tips else "hair"}.get(field, field.trim_suffix("_color"))
	return c[key][3 if field == "skin" else 2]


func back_hair_thumbnail(index: int, look: Dictionary) -> Texture2D:
	# 独立展示后发，避免发束和配饰遮住不同款式的发梢。
	var r := new_recipe()
	r.hair = index
	r.hair_color = look.hair_color
	r.tips = look.tips
	r.dye = look.dye
	return _thumbnail_texture("hair", Head.hair(r, 3, _palette(r)).back)


func thumbnail(field: String, index: int, tint: Variant = 0) -> Texture2D:
	var r := new_recipe()
	r.hair_color = tint
	r[field] = index
	var colors := _palette(r)
	var image := Ink.canvas()
	match field:
		"hair":
			var layers := Head.hair(r, 0, colors)
			image = layers.back
			var face := Head.contour(0, colors.skin)
			for y in 30:
				for x in Ink.SIZE.x:
					if face.get_pixel(x, y).a > 0.5:
						image.set_pixel(x, y, Color.TRANSPARENT)
			_overlay(image, layers.front)
		"bangs": image = Head.fringe(index, 0, colors.hair)
		"locks": Head._locks(image, index, 0, colors.hair)
		"ears": Head.add_ears(image, r, 0, colors)
		_: image = Clothes.render(field, r, 0, colors)
	return _thumbnail_texture(field, image)


static func _thumbnail_texture(field: String, image: Image) -> Texture2D:
	var bounds := image.get_used_rect()
	if not bounds.has_area():
		return null
	var icon := image.get_region(bounds)
	var zoom := 2
	if field in ["clip", "glasses", "bangs", "ears"]:
		zoom = 3
	elif field == "locks" and bounds.size.x > 40:
		# 双侧发束缩略图省略中间的空白，保留两边的像素边缘。
		var pair := Image.create(40, bounds.size.y, false, Image.FORMAT_RGBA8)
		pair.blit_rect(icon, Rect2i(0,0,20,bounds.size.y), Vector2i.ZERO)
		pair.blit_rect(icon, Rect2i(bounds.size.x-20,0,20,bounds.size.y), Vector2i(20,0))
		icon = pair
	icon.resize(icon.get_width() * zoom, icon.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(icon)


func generate(recipe: Dictionary, char_id: String, display_name: String) -> Dictionary:
	var clean := read_recipe(recipe)
	if clean.is_empty():
		return {}
	var colors := _palette(clean)
	var images := {}
	var rig := {}
	for i in POSES.size():
		var slot: String = POSES[i]
		images[slot] = _frame(clean, i, false, colors)
		if slot != "back":
			images[slot + "_blink"] = _frame(clean, i, true, colors)
		if slot != "sit":
			var feet: Vector3i = Clothes.RIG[i]
			rig[slot] = [feet.x, feet.y, feet.z]
	var spec := Wardrobe.split(clean)
	spec.merge({"id": char_id, "name": display_name, "shortLabel": display_name.left(6),
		"rig": rig, "hasTail": clean.outfit == 3, "hand_side": 1, "umbrella_ramp": "fabric_teal",
		"anchors": {"hand_front_m": [0.52, 0.78, 0.28], "hand_side_m": [0.34, 0.78, 0.22],
			"hand_sit_m": [0.48, 0.24, 0.56], "head_top_row": 0, "sit_hip_from_bottom_px": 7.0}})
	return {"spec": spec, "images": images}
