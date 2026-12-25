extends RefCounted
## 固定画布的 OC 配方。合成只依赖参数和物品数据，无需载入居民立绘。
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Ink = preload("res://scripts/valley_character_ink.gd")
const SHOES_NAMES := ["经典短靴", "帆布球鞋", "学院搭扣", "晴雨胶靴", "海风凉鞋", "轻盈赤足", "中筒骑士靴", "长袜小皮鞋", "泡泡袜厚底", "系带马丁靴", "踝带细跟鞋", "荷叶袜玛丽珍", "条纹袜白短靴", "双齿木屐", "雪地靴", "毛绒拖鞋", "绑带凉鞋"]
static func _head(): return load("res://scripts/valley_character_head.gd")
static func _clothes(): return load("res://scripts/valley_character_clothes.gd")
static func _limbs(): return load("res://scripts/valley_character_limbs.gd")
const VoxelBridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const VoxelBaker = preload("res://scripts/voxel_character/voxel_portrait_baker.gd")
const POSES := ["front", "diag", "side", "back", "side_left", "diag_left", "sit"]
const HAIR := ["碎短发", "内扣短发", "蓬松卷发", "波浪长发", "及腰直发", "外翘中发",
	"精灵短发", "齐肩直发", "水母头", "层次狼尾", "螺旋卷", "缎面长发",
	"双团波浪", "柔波披肩", "呆毛羽长发", "半束编发卷", "挑染层次直",
	"麦麦蓬短卷", "海浪长卷", "碎羽乱短发", "燕尾外翘卷"]
const LOCKS := ["无", "双丸子", "麻花辫", "双马尾", "高马尾", "低双髻",
	"侧麻花", "短双尾", "折耳髻", "侧马尾", "双环辫", "冲天翘"]
const OUTFITS := ["旅行外套", "格纹围巾", "学院西装", "鲸浪女仆衫", "打底装", "条纹潜水服", "树叶潜水服", "自制短衫", "自制连衣裙", "自制卫衣",
	"星夜广袖衫", "暖杏披肩衫", "银翼垂袖衫", "星盘广袖衫", "夜狐灯笼衫",
	"条纹短衫", "连帽卫衣", "针织背心", "棉麻背带裙",
	"四叶草开衫", "蓝鲸女仆衫", "旅人围巾衫", "紫巾格风衣",
	"长袖圆领衫", "水手学院衫", "泡泡袖衬衫", "宽松风衣", "挂脖露肩衫", "霜蔷旗袍衫",
	"斗篷披肩", "背带长裤", "围巾毛衣", "和风羽织", "围裙衬衫", "短款夹克", "一字露肩", "斜肩单袖"]
const FACES := ["自然", "雀斑", "红晕"]
const MOUTHS := ["无", "微笑", "抿嘴", "惊讶", "猫嘴"]
const CLIPS := ["无", "雏菊", "樱结", "嫩芽", "星星", "四叶草"]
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
	"eye_shape": ["杏眼", "圆眼", "垂眼", "丹凤", "猫瞳", "星瞳", "半眯", "月牙", "水灵瞳", "琥珀瞳", "金竖瞳"], "eyes": DYES, "right_eye": DYES, "left_eye": DYES,
	"eye_gap": ["标准", "靠近", "分开"], "eye_level": ["标准", "偏高", "偏低"],
	"brows": ["自然", "平眉", "挑眉", "八字眉", "无"], "mouth": MOUTHS,
	"hair": HAIR, "bangs": ["碎刘海", "齐刘海", "遮右眼", "遮左眼", "中分", "露额",
		"眉上短发", "空气刘海", "桃心刘海", "斜分", "海浪卷", "单绺长发",
		"公主切", "翘卷呆毛", "轻柔分绺", "羽感呆毛", "单侧编发", "齐刘海姬发",
		"蓬松碎卷", "喷泉呆毛", "蓬乱碎刘海", "斜波露眉"],
	"locks": LOCKS, "hair_color": DYES, "tips": DYES, "dye": ["发尾", "半染", "内层染", "挑染"],
	"ears": ["无", "猫耳", "垂耳", "弯角"], "ear_color": DYES,
	"outfit": OUTFITS, "fabric": DYES, "trim": DYES, "shoes": SHOES_NAMES, "boots": DYES,
	"bottom": ["原样", "百褶裙", "短裤", "长裤", "及膝A字裙", "蓬蓬蛋糕裙", "宽松阔腿裤", "素雅曳地裙", "蓝鲸围裙裙", "霜蔷开衩裙", "星夜飘带裙", "暖杏百褶裙", "银翼开叉裙", "星盘百褶裙", "夜狐燕尾裙", "束脚工装", "喇叭长裤", "南瓜短裤", "斜片裙裤", "鱼尾长裙", "前短后长"], "bottom_color": DYES,
	"hat": ["无", "贝雷帽", "蕾丝发带", "星芒发箍", "暖心发箍", "星辰礼帽", "醒狮头饰", "织纹便帽",
		"星芒猫耳箍", "暖阳花结饰", "霜月龙角饰", "星盘斜礼帽", "眠狐女仆箍", "鸭舌便帽", "草编圆帽", "蓝鲸女仆箍",
		"基础猫耳", "针织毛线帽", "巫师尖顶帽", "霜蔷发花",
		"渔夫帽", "头戴耳机", "飞行员帽", "垂耳兔耳", "竹编斗笠", "迷你皇冠"], "hat_color": DYES, "glasses": ["无", "圆镜", "太阳镜", "半框镜", "单片镜"],
	"clip": CLIPS, "clip_color": DYES,
	"back": ["无", "蓬松猫尾", "圣白龙翼", "龙翼与龙尾", "大毛绒狼尾", "后腰蝴蝶结", "轻盈短披风", "双肩小书包", "蓝鲸摆尾",
		"斜挎挎包", "蝴蝶双翼", "人偶发条", "斜背吉他", "毛绒兔尾"],
}
const UMBRELLA_RAMPS_BY_DYE := [
	"fabric_teal", "roof_slate_blue", "wood_cedar", "fabric_ochre", "fabric_coral",
	"roof_lavender", "fabric_navy", "fabric_teal", "wall_sage",
]


static func umbrella_ramp_for_dye(dye_idx: int) -> String:
	return UMBRELLA_RAMPS_BY_DYE[clampi(dye_idx, 0, UMBRELLA_RAMPS_BY_DYE.size() - 1)]

const COLOR_FIELDS := ["hair_color", "eyes", "right_eye", "left_eye", "tips", "skin", "fabric", "trim", "boots", "clip_color", "ear_color", "bottom_color", "hat_color"]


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


static func from_seed(value: int, starter_only: bool = false) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = value
	var recipe := new_recipe()
	for field in OPTIONS:
		if field in ["shoes", "right_eye", "back"]:
			recipe[field] = 0
			continue
		var lim: int = 12 if field in ["hair", "bangs"] else (5 if field == "outfit" else (5 if field == "eye_shape" else (3 if field in ["hat", "dye"] else (4 if field == "bottom" else OPTIONS[field].size()))))
		recipe[field] = rng.randi_range(0, lim - 1)
	# 保留参考脸的大眼和低眼位作为主要落点。发色决定随机配色的选择范围。
	for field in ["eyes", "eye_shape", "left_eye", "tips", "ears", "locks", "clip", "face", "mouth", "bottom", "hat", "glasses", "eye_gap", "eye_level", "brows"]:
		if rng.randf() < 0.68:
			recipe[field] = 0
	if starter_only:
		var st_out := [0, 2, 4, 15, 16, 17, 18]
		recipe["outfit"] = st_out[rng.randi_range(0, st_out.size() - 1)]
		var st_hat := [0, 0, 0, 1, 2, 13, 14]
		recipe["hat"] = st_hat[rng.randi_range(0, st_hat.size() - 1)]
		var st_sh := [0, 1, 4, 5]
		recipe["shoes"] = st_sh[rng.randi_range(0, st_sh.size() - 1)]
		if int(recipe.get("clip", 0)) in [4, 5]:
			recipe["clip"] = 1
		recipe["ears"] = 0
	if recipe.hat:
		recipe.ears = 0
		recipe.locks = 0
	if recipe.ears:
		recipe.locks = 0
	if recipe.hair in [3, 4, 8, 10, 11, 12, 13, 14, 15, 16, 18] and recipe.locks in [2, 3, 5, 6, 7, 9, 10]:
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


const BUILTIN_PRESET_RECIPES := {
	"clover": {
		"hair": 17, "bangs": 18, "hair_color": 0, "eye_shape": 0, "eyes": 0,
		"face": 2, "hat": 1, "clip": 5, "outfit": 19, "shoes": 0,
	},
	"whale": {
		"hair": 18, "bangs": 19, "locks": 11, "hair_color": "4a76c6", "tips": "84ccf2", "dye": 0,
		"eye_shape": 8, "eyes": "3b9df2", "face": 2, "hat": 15, "outfit": 20, "shoes": 11, "back": 8,
	},
	"asya": {
		"hair": 19, "bangs": 20, "hair_color": "8c4e36", "eye_shape": 9, "eyes": "da9a2e",
		"eye_level": 0, "brows": 0, "face": 2, "outfit": 21, "shoes": 0, "boots": "3c2e30",
	},
	"marina": {
		"hair": 20, "bangs": 21, "hair_color": "6d7848", "eye_shape": 10, "eyes": "7c5896",
		"brows": 0, "face": 2, "outfit": 22, "shoes": 0, "boots": "3e3438",
	},
}


static func get_builtin_preset_recipe(char_id: String) -> Dictionary:
	var r := new_recipe()
	if BUILTIN_PRESET_RECIPES.has(char_id):
		r.merge((BUILTIN_PRESET_RECIPES[char_id] as Dictionary).duplicate(true), true)
	return r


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
	var body_layers_raw: Variant = raw.get("body_layers", {})
	if not Ink.valid_swaps(swaps) or not styles is Dictionary or not Ink.valid_body_layers(body_layers_raw, POSES):
		return {}
	var recipe := {"version": 2, "pixels": pixels.duplicate(true), "swaps": {}, "styles": styles.duplicate(true)}
	if raw.has("targets"):
		recipe["targets"] = raw.targets.duplicate(true)
	if not (body_layers_raw as Dictionary).is_empty():
		var clean_bl := {}
		for sub in body_layers_raw:
			var sd: Dictionary = (body_layers_raw[sub] as Dictionary).duplicate(true)
			if sd.has("swaps"):
				var norm_sw := {}
				for ck in sd["swaps"]:
					norm_sw[ck.to_lower()] = sd["swaps"][ck].to_lower()
				sd["swaps"] = norm_sw
			if not sd.is_empty():
				clean_bl[sub] = sd
		if not clean_bl.is_empty():
			recipe["body_layers"] = clean_bl
	if not Wardrobe.normalize_styles(recipe.styles, POSES, DYES.size()):
		return {}
	for key in swaps:
		recipe.swaps[key.to_lower()] = swaps[key].to_lower()
	for field in OPTIONS:
		var value: Variant = raw.get(field)
		if field in ["shoes", "right_eye", "back"] and not raw.has(field):
			value = 0
		if raw.version == 1 and field in ["eye_gap", "eye_level", "brows"]:
			value = 0
		if field in COLOR_FIELDS and Ink.is_rgb(value):
			recipe[field] = value.to_lower()
			continue
		if not (value is int or value is float) or not is_finite(value) or value < 0 or value >= OPTIONS[field].size() or value != int(value):
			return {}
		recipe[field] = int(value)
	if raw.has("voxel"):
		if not VoxelBridge.is_valid_voxel_dict(raw["voxel"]):
			return {}
		recipe["voxel"] = (raw["voxel"] as Dictionary).duplicate(true)
	if raw.has("_voxel_sync") and raw["_voxel_sync"] is Dictionary:
		recipe["_voxel_sync"] = (raw["_voxel_sync"] as Dictionary).duplicate(true)
	if raw.has("ratio"):
		var rv: Variant = raw["ratio"]
		if not (rv is int or rv is float) or not is_finite(rv) or int(rv) < 0 or int(rv) > 5 or rv != int(rv):
			return {}
		recipe["ratio"] = int(rv)
	# 旧版的第 5 种发束是披肩长发，现在归到后发。原世界中的贴图在确认编辑之前保持原样。
	if raw.version == 1 and recipe.locks == 4:
		recipe.hair = 4
		recipe.locks = 0
	return recipe


static func ramp_for(value: Variant, skin: bool = false) -> Array:
	if not value is String:
		return SKIN_RAMPS[value] if skin else RAMPS[value]
	var base := Ink.color(value)
	if skin:
		var deep_s := base.lerp(Color("#281a29"), 0.58)
		var colors_s := [deep_s, base.lerp(Color("#d24552"), 0.42), base.lerp(Color("#8c4145"), 0.30), base]
		var res_s := []
		for cs in colors_s:
			res_s.append(cs.to_rgba32() >> 8)
		return res_s
	# 绘本级高通透色相偏移彩描边 (Chromatic Sel-Out)：暗部微向冷钴蓝/紫红偏转并保持饱和度，彻底消除脏灰黑描边，同时 100% 保持 index 2 == base！
	var h_shift := 0.035 if (base.h >= 0.06 and base.h <= 0.62) else (-0.025 if base.h > 0.62 else 0.02)
	var deep := Color.from_hsv(
		fposmod(base.h + h_shift, 1.0),
		clampf(base.s * 1.18 + (0.14 if base.s > 0.06 else 0.04), 0.10, 0.86),
		clampf(base.v * 0.50, 0.23, 0.50)
	)
	var shade := Color.from_hsv(
		fposmod(base.h + h_shift * 0.55, 1.0),
		clampf(base.s * 1.08 + (0.07 if base.s > 0.06 else 0.02), 0.08, 0.84),
		clampf(base.v * 0.76, 0.33, 0.75)
	)
	var light := Color.from_hsv(
		fposmod(base.h - 0.014, 1.0),
		clampf(base.s * 0.86, 0.04, 0.85),
		clampf(base.v * 1.18 + 0.05, 0.30, 1.0)
	).lerp(Color("#fff6e4"), 0.16)
	var colors := [deep, shade, base, light]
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
		"eyes": eyes,
		"right_eye": _colors(r.get("right_eye", 0), []) if r.get("right_eye", 0) else eyes,
		"left_eye": _colors(r.left_eye, []) if r.left_eye else eyes,
		"hair": hair, "tips": _colors(r.tips, []), "ears": _colors(r.ear_color, []) if r.ear_color else hair,
		"fabric": _colors(r.fabric, _clothes().FABRICS[r.outfit]), "trim": _colors(r.trim, _clothes().TRIMS[r.outfit]),
		"boots": _colors(r.boots, [0x422a2d, 0x673725, 0x93572d, 0xbe7953]),
		"bottom": _colors(r.bottom_color, _clothes().BOTTOM_COLORS[r.bottom]),
		"hat": _colors(r.hat_color, _clothes().HAT_COLORS[r.hat]), "clip": _colors(r.clip_color, []),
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
	# 1. 分体腿脚与独立鞋履槽 ("shoes") -> 2. 下装 ("bottom") -> 3. 上装与外套 ("outfit" 压在下装之上!)
	for part in ["shoes", "bottom", "outfit"]:
		var id := Wardrobe.item(r, part)
		if id.is_empty():
			continue
		var garment = _clothes().render(part, r, pose, colors)
		_compose(frame, part, garment, r.styles.get(id, {}), slot, selection)
	var hat_occ = _clothes().build_hat_occlusion_info(r, pose, colors.hat) if int(r.get("hat", 0)) in [1, 5, 6, 7, 11, 13, 14] else {}
	var layers = _head().hair(r, pose, colors, true, hat_occ)
	var body_layers: Dictionary = r.get("body_layers", {})
	var back_img: Image = layers.back
	_head().add_ears(layers.front, r, pose, colors)
	# 背面长发落在衣服上（银龙礼裙背翼与龙尾从长发两侧及下摆自然舒展而出），其余朝向让肩膀、背翼和手臂挡住后发。
	if pose != 3:
		var occ_y0 := 23 if int(r.get("outfit", 0)) == 12 else 26
		for y in range(occ_y0, Ink.BOOT_ROW):
			for x in Ink.SIZE.x:
				if frame.get_pixel(x, y).a > 0:
					back_img.set_pixel(x, y, Color.TRANSPARENT)
	elif int(r.get("outfit", 0)) == 12:
		for y in range(23, Ink.BOOT_ROW):
			for x in Ink.SIZE.x:
				if ((x <= 17 or x >= 30) and y <= 34) or (y >= 34 and x >= 23):
					if frame.get_pixel(x, y).a > 0:
						back_img.set_pixel(x, y, Color.TRANSPARENT)
	var head := Ink.canvas()
	_compose(head, "back_hair", back_img, body_layers.get("back_hair", {}), slot, selection)
	var body: Ink.Layer = selection if selection != null and selection.part.is_empty() else null
	if body == null and r.get("targets", {}).has(slot):
		body = Ink.Layer.new("")
	if pose != 3:
		var f_base = _head().face_base(r, pose, colors)
		_head().apply_forehead_shadow(f_base, layers.front, pose, colors.skin[2])
		_overlay(head, f_base)
		if selection != null and selection.painted != null:
			_overlay(selection.cover, f_base)
		if blink:
			var e_bl = _head().eyes_layer(r, pose, colors, true)
			_overlay(head, e_bl)
			if selection != null and selection.painted != null:
				_overlay(selection.cover, e_bl)
		else:
			var e_op = _head().eyes_layer(r, pose, colors, false)
			_compose(head, "eye", e_op, body_layers.get("eye", {}), slot, selection, null, false)
		if body != null:
			body.face = _head().face(r, pose, colors, blink)
			body.fringe = layers.front
			body.other_eye_state = _head().face(r, pose, colors, not blink)
	var front_hair_img: Image = layers.front
	_compose(head, "front_hair", front_hair_img, body_layers.get("front_hair", {}), slot, selection)
	_compose(frame, "", head, r, slot, selection, body, blink)
	for part in ["glasses", "hat", "clip"]:
		if not r[part]:
			continue
		var layer = _clothes().render(part, r, pose, colors)
		_compose(frame, part, layer, r.styles.get(Wardrobe.item(r, part), {}), slot, selection)
	return frame


static func build_pose_parts(r: Dictionary, pose: int, p_colors: Dictionary = {}) -> Dictionary:
	## 按需为单个站立/行走朝向 (pose 0..5) 构建分体关节部件表（惰性缓存，零启动开销）。
	var colors := p_colors if not p_colors.is_empty() else _palette(r)
	var slot: String = POSES[pose]
	var torso := Ink.canvas()
	var bot_id := Wardrobe.item(r, "bottom")
	if not bot_id.is_empty():
		var bot_img = _clothes().render_torso_core(r, pose, colors, true)
		Ink.apply(bot_img, r.styles.get(bot_id, {}), slot, null, false)
		_overlay(torso, bot_img)
	var out_id := Wardrobe.item(r, "outfit")
	var out_style: Dictionary = r.styles.get(out_id, {})
	if not out_id.is_empty():
		var out_img = _clothes().render_torso_core(r, pose, colors, false)
		Ink.apply(out_img, out_style, slot, null, false)
		_overlay(torso, out_img)

	var shoes_id := Wardrobe.item(r, "shoes")
	var shoes_style_d: Dictionary = r.styles.get(shoes_id, {})
	var split_legs = _limbs().build_split_legs(r, pose, colors)
	var leg_l: Image = split_legs["left"]
	var leg_r: Image = split_legs["right"]
	var legs_static = _limbs().render_shoes_layer(r, pose, colors, false, false)
	if not shoes_style_d.is_empty():
		Ink.apply(leg_l, shoes_style_d, slot, null, false)
		Ink.apply(leg_r, shoes_style_d, slot, null, false)
		Ink.apply(legs_static, shoes_style_d, slot, null, false)

	var arm_swaps: Dictionary = {"swaps": out_style.get("swaps", {})} if out_style.has("swaps") else {}
	var arms_idle = _limbs().render_split_arms(r, pose, colors, _limbs().ArmMode.IDLE, _limbs().ArmMode.IDLE, 1)
	var arms_fwd = _limbs().render_split_arms(r, pose, colors, _limbs().ArmMode.SWING_FWD, _limbs().ArmMode.SWING_BACK, 1)
	var arms_back = _limbs().render_split_arms(r, pose, colors, _limbs().ArmMode.SWING_BACK, _limbs().ArmMode.SWING_FWD, 1)
	var arms_hold_r = _limbs().render_split_arms(r, pose, colors, _limbs().ArmMode.HOLD, _limbs().ArmMode.IDLE, 1)
	var arms_hold_l = _limbs().render_split_arms(r, pose, colors, _limbs().ArmMode.HOLD, _limbs().ArmMode.IDLE, -1)
	var arms_high_r = _limbs().render_split_arms(r, pose, colors, _limbs().ArmMode.HOLD_HIGH, _limbs().ArmMode.IDLE, 1)
	var arms_high_l = _limbs().render_split_arms(r, pose, colors, _limbs().ArmMode.HOLD_HIGH, _limbs().ArmMode.IDLE, -1)
	for ad: Dictionary in [arms_idle, arms_fwd, arms_back, arms_hold_r, arms_hold_l, arms_high_r, arms_high_l]:
		if not arm_swaps.is_empty():
			Ink.apply(ad["far"], arm_swaps, slot, null, false)
			Ink.apply(ad["near"], arm_swaps, slot, null, false)

	var hat_occ_p = _clothes().build_hat_occlusion_info(r, pose, colors.hat) if int(r.get("hat", 0)) in [1, 5, 6, 7, 11, 13, 14] else {}
	var hair_layers = _head().hair(r, pose, colors, true, hat_occ_p)
	var body_layers_p: Dictionary = r.get("body_layers", {})
	var back_hair: Image = hair_layers.back.duplicate()
	if pose == 3 and int(r.get("outfit", 0)) == 12:
		for y in range(23, Ink.BOOT_ROW):
			for x in Ink.SIZE.x:
				if ((x <= 17 or x >= 30) and y <= 34) or (y >= 34 and x >= 23):
					if torso.get_pixel(x, y).a > 0:
						back_hair.set_pixel(x, y, Color.TRANSPARENT)
	if body_layers_p.has("back_hair"):
		var bh_st: Dictionary = body_layers_p["back_hair"]
		var bh_src: Ink.Layer = null
		if bh_st.get("targets", {}).has(slot):
			bh_src = Ink.Layer.new("back_hair")
			bh_src.base = back_hair.duplicate()
		Ink.apply(back_hair, bh_st, slot, bh_src, false)
	Ink.apply(back_hair, {"swaps": r.get("swaps", {})} if r.has("swaps") else {}, slot, null, false)
	_head().add_ears(hair_layers.front, r, pose, colors)
	var front_hair_p: Image = hair_layers.front.duplicate()
	if body_layers_p.has("front_hair"):
		var fh_st: Dictionary = body_layers_p["front_hair"]
		var fh_src: Ink.Layer = null
		if fh_st.get("targets", {}).has(slot):
			fh_src = Ink.Layer.new("front_hair")
			fh_src.base = front_hair_p.duplicate()
		Ink.apply(front_hair_p, fh_st, slot, fh_src, false)

	var head_open := Ink.canvas()
	var head_blink := Ink.canvas()
	for is_bl in [false, true]:
		var h_img := head_blink if is_bl else head_open
		if pose != 3:
			var fb_p = _head().face_base(r, pose, colors)
			_head().apply_forehead_shadow(fb_p, front_hair_p, pose, colors.skin[2])
			_overlay(h_img, fb_p)
			if is_bl:
				_overlay(h_img, _head().eyes_layer(r, pose, colors, true))
			else:
				var e_img = _head().eyes_layer(r, pose, colors, false)
				if body_layers_p.has("eye"):
					var ey_st: Dictionary = body_layers_p["eye"]
					var ey_src: Ink.Layer = null
					if ey_st.get("targets", {}).has(slot):
						ey_src = Ink.Layer.new("eye")
						ey_src.base = e_img.duplicate()
					Ink.apply(e_img, ey_st, slot, ey_src, false)
				_overlay(h_img, e_img)
		_overlay(h_img, front_hair_p)
		var b_src: Ink.Layer = null
		if r.get("targets", {}).has(slot):
			b_src = Ink.Layer.new("")
			b_src.base = h_img.duplicate()
			if pose != 3:
				b_src.face = _head().face(r, pose, colors, is_bl)
				b_src.fringe = hair_layers.front
				b_src.other_eye_state = _head().face(r, pose, colors, not is_bl)
		Ink.apply(h_img, r, slot, b_src, is_bl)
		for acc_part in ["glasses", "hat", "clip"]:
			if not r[acc_part]:
				continue
			var acc_img = _clothes().render(acc_part, r, pose, colors)
			Ink.apply(acc_img, r.styles.get(Wardrobe.item(r, acc_part), {}), slot, null, is_bl)
			_overlay(h_img, acc_img)

	var turn_abs: int = [0, 1, 2, 0, 2, 1][pose]
	var p_dict := {
		"back_hair": back_hair,
		"torso": torso,
		"leg_left": leg_l,
		"leg_right": leg_r,
		"legs_static": legs_static,
		"head": head_open,
		"head_blink": head_blink,
		"far_idle": arms_idle["far"],
		"near_idle": arms_idle["near"],
		"far_fwd": arms_back["far"],
		"near_back": arms_back["near"],
		"far_back": arms_fwd["far"],
		"near_fwd": arms_fwd["near"],
		"near_hold": arms_hold_r["near"],
		"near_hold_high": arms_high_r["near"],
		"near_hold_r": arms_hold_r["near"],
		"near_hold_l": arms_hold_l["near"],
		"near_hold_high_r": arms_high_r["near"],
		"near_hold_high_l": arms_high_l["near"],
		"hand_px_r": arms_hold_r["hand_px"],
		"hand_px_l": arms_hold_l["hand_px"],
		"hand_px_high_r": arms_high_r["hand_px"],
		"hand_px_high_l": arms_high_l["hand_px"],
	}
	if turn_abs == 0:
		p_dict["near_swing_a"] = arms_fwd["near"]
		p_dict["near_swing_b"] = arms_back["near"]
	return p_dict


static func build_character_parts(r: Dictionary) -> Dictionary:
	var colors := _palette(r)
	var by_pose := {}
	for pose in range(6):
		by_pose[POSES[pose]] = build_pose_parts(r, pose, colors)
	return by_pose


func render(recipe: Dictionary, pose: int, blink: bool = false, selection: Ink.Layer = null) -> Image:
	if selection == null and recipe.has("voxel") and recipe["voxel"] is Dictionary:
		return VoxelBaker.render_recipe_pose(recipe, pose, blink)
	return _frame(recipe, pose, blink, _palette(recipe), selection)


# 取界面色片时也复用渲染色阶，跟随发色、瞳色和当前物品的默认色。
static func swatch(r: Dictionary, field: String) -> Color:
	var c := _palette(r)
	if field == "clip_color" and not r.clip_color:
		return Color.hex((_clothes().MOTIF_COLORS[maxi(1, r.clip)][2] << 8) | 255)
	if field == "hat_color" and not r.hat and not r.hat_color:
		return Color.hex((_clothes().HAT_COLORS[1][2] << 8) | 255)
	if field == "bottom_color" and not r.bottom and not r.bottom_color:
		return Color.hex((_clothes().BOTTOM_COLORS[1 if r.outfit in [2,3] else 3][2] << 8) | 255)
	var key: String = {"hair_color": "hair", "ear_color": "ears", "tips": "tips" if r.tips else "hair"}.get(field, field.trim_suffix("_color"))
	return c[key][3 if field == "skin" else 2]


func back_hair_thumbnail(index: int, look: Dictionary) -> Texture2D:
	# 独立展示后发，避免发束和配饰遮住不同款式的发梢。
	var r := new_recipe()
	r.hair = index
	r.hair_color = look.hair_color
	r.tips = look.tips
	r.dye = look.dye
	return _thumbnail_texture("hair", _head().hair(r, 3, _palette(r)).back)


func thumbnail(field: String, index: int, tint: Variant = 0) -> Texture2D:
	var r := new_recipe()
	if field == "eye_shape":
		if tint is Array and (tint as Array).size() >= 3:
			r.eyes = tint[0]
			r.right_eye = tint[1]
			r.left_eye = tint[2]
		else:
			r.eyes = tint
	else:
		r.hair_color = tint
	r[field] = index
	var colors := _palette(r)
	var image := Ink.canvas()
	match field:
		"hair":
			var layers = _head().hair(r, 0, colors, false)
			image = layers.back
			var face = _head().contour(0, colors.skin)
			for y in 30:
				for x in Ink.SIZE.x:
					if face.get_pixel(x, y).a > 0.5:
						image.set_pixel(x, y, Color.TRANSPARENT)
			_overlay(image, layers.front)
		"bangs": image = _head().fringe(index, 0, colors.hair)
		"locks": _head()._locks(image, index, 0, colors.hair)
		"ears": _head().add_ears(image, r, 0, colors)
		"eye_shape": image = _head().eye_icon(index, colors)
		"shoes": image = _limbs().render_shoes_layer(r, 0, colors, false, true)
		_: image = _clothes().render(field, r, 0, colors)
	return _thumbnail_texture(field, image)


static func _thumbnail_texture(field: String, image: Image) -> Texture2D:
	var bounds := image.get_used_rect()
	if not bounds.has_area():
		return null
	var icon := image.get_region(bounds)
	var zoom := 2
	if field in ["clip", "glasses", "bangs", "ears", "shoes", "eye_shape"]:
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
	var use_voxel := clean.has("voxel") and clean["voxel"] is Dictionary
	var voxel_book: Variant = VoxelBridge.book_from_recipe(clean, char_id) if use_voxel else null
	var colors := {} if use_voxel else _palette(clean)
	var images := {}
	var rig := {}
	for i in POSES.size():
		var slot: String = POSES[i]
		images[slot] = VoxelBaker.render_book_pose(voxel_book, i, false) if use_voxel else _frame(clean, i, false, colors)
		if slot != "back":
			images[slot + "_blink"] = VoxelBaker.render_book_pose(voxel_book, i, true) if use_voxel else _frame(clean, i, true, colors)
		if slot != "sit":
			var feet: Vector3i = _clothes().RIG[i]
			rig[slot] = [feet.x, feet.y, feet.z]
	var spec := Wardrobe.split(clean)
	var has_tail_v: bool = (int(voxel_book.settings.get("back", 0)) in [1, 3, 4, 8]) if use_voxel else ((clean.outfit in [3, 10, 12, 14, 20]) or (int(clean.get("back", 0)) in [1, 3, 4, 8]))
	var umb_ramp_gen: String = umbrella_ramp_for_dye(int(clean.get("fabric", 0)))
	spec.merge({"id": char_id, "name": display_name, "shortLabel": display_name.left(6),
		"rig": rig, "hasTail": has_tail_v, "hand_side": 1, "umbrella_ramp": umb_ramp_gen,
		"anchors": {"hand_front_m": [0.52, 0.78, 0.28], "hand_side_m": [0.46, 0.78, 0.22],
			"hand_sit_m": [0.48, 0.24, 0.56], "head_top_row": 0, "sit_hip_from_bottom_px": 7.0}})
	return {"spec": spec, "images": images, "part_recipe": clean}
