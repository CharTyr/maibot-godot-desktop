extends RefCounted
## Mai Valley Voxel Character · Layered UV Layout, Hair/Skin/Face/Garment Templates & Presets.
const Wardrobe = preload("res://scripts/voxel_character/voxel_wardrobe.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")
const FACES := ["front","back","left","right","top","bottom"]
static var source: Image = Atlas.build_clover_preset_skin()

const SIZES := {
	"face": Vector2i(32, 18),
	"hat": Vector2i(64, 72),
	"skin": Vector2i(64, 64),
	"hair": Vector2i(64, 24),
	"top": Vector2i(64, 32),
	"bottom": Vector2i(64, 20),
	"shoes": Vector2i(32, 16),
	"back": Vector2i(64, 36)
}
const TITLES := {
	"face": "脸部", "skin": "皮肤", "hair": "发型",
	"top": "上装", "bottom": "下装", "shoes": "鞋子", "hat": "头饰", "back": "背饰"
}
const SIDES := ["正面", "背面", "左面", "右面", "顶面", "底面"]

const BODY := {
	"头部": [0, 0, 16, 16, 16],
	"躯干": [0, 32, 10, 10, 6],
	"右臂": [32, 32, 4, 4, 4],
	"左臂": [48, 32, 4, 4, 4],
	"右手": [32, 40, 4, 4, 4],
	"左手": [48, 40, 4, 4, 4],
	"右腿": [0, 48, 5, 7, 5],
	"左腿": [20, 48, 5, 7, 5]
}

const MAP := {
	"skin": BODY,
	"face": {"睁眼": [0, 0, 16, 16], "闭眼": [16, 0, 16, 16]},
	"hat": {
		"帽身": [0, 0, 16, 4, 16],
		"帽檐": [0, 20, 16, 2, 16],
		"帽顶": [0, 38, 12, 2, 10],
		"帽钮": [44, 38, 2, 2, 2],
		"叶饰": [52, 38, 4, 4, 2],
		"帽带": [0, 52, 12, 2, 12],
		"猫耳": [48, 52, 5, 7, 3],
		"饰件": [44, 44, 4, 4, 2],
		"角饰": [0, 66, 6, 4, 2],
		"内耳": [20, 66, 4, 4, 2],
		"眼罩": [34, 66, 6, 4, 2]
	},
	"hair": {
		"前发": [0, 0, 16, 24],
		"侧发": [16, 0, 16, 24],
		"后发": [32, 0, 16, 24],
		"头顶": [48, 0, 16, 16],
		"发束": [48, 16, 16, 6]
	},
	"top": {
		"衣身": [0, 0, 12, 10, 8],
		"右袖": [0, 19, 4, 2, 4],
		"左袖": [20, 19, 4, 2, 4],
		"右袖口": [40, 0, 4, 2, 4],
		"左袖口": [40, 10, 4, 2, 4],
		"领饰": [40, 18, 6, 4, 4],
		"衣摆": [0, 26, 8, 2, 4]
	},
	"bottom": {
		"下摆": [0, 0, 12, 6, 4],
		"右裤脚": [0, 10, 4, 4, 4],
		"左裤脚": [20, 10, 4, 4, 4],
		"外裙": [36, 0, 8, 6, 4],
		"腰饰": [36, 10, 6, 4, 4]
	},
	"shoes": {
		"右鞋": [0, 0, 3, 4, 3],
		"左鞋": [16, 0, 3, 4, 3],
		"右袜": [0, 8, 3, 4, 3],
		"左袜": [16, 8, 3, 4, 3]
	},
	"back": {
		"主体": [0, 0, 12, 8, 6],
		"尾身": [0, 16, 6, 8, 6],
		"尾尖": [24, 16, 4, 6, 4],
		"副翼": [40, 0, 6, 8, 4],
		"饰结": [40, 16, 4, 6, 4]
	}
}

const RATIOS := [1.00, 1.05, 1.10, 1.15, 1.20, 1.25]

const OPTIONS := {
	"bangs": [
		"麦麦前发","公主切","羽毛碎发","空气刘海","斜分刘海","中分八字","桃心刘海",
		"包脸齐刘海","星月碎盖","修脸长中分","绒羽盖颊","单边遮眼","双侧龙须","潮鲸柔卷发","无前发"
	],
	"sides": [
		"麦麦侧发","长卷侧发","水母侧发","狼尾侧发","利落侧发",
		"贴颊内扣","双缕长鬓","蓬松大卷","垂肩长直","编发绕耳","潮鲸浪卷侧","无侧发"
	],
	"rear": [
		"麦麦短发","柔波大长卷","水母头","层次狼尾","利落短发",
		"齐肩波波","顺滑及腰直","星海大波浪","银瀑层次卷","幽兰披肩卷","飘逸超长直","潮鲸海浪卷","无后发"
	],
	"locks": [
		"无发束","活力双马尾","圆润双丸子","垂肩单麻花","后脑高马尾","螺旋钻头卷","灵动弯呆毛",
		"小花苞呆毛","低垂双马尾","后脑蝴蝶结","半扎公主结","双肩长麻花","潮鲸大呆毛"
	],
	"hat": [
		"无头饰","贝雷帽","鸭舌帽","草帽","基础猫耳",
		"蝴蝶结发箍","针织毛线帽","巫师尖顶帽",
		"星夜猫耳","太阳花发结","圣白龙角","古典发冠","狼耳眼罩",
		"星芒发光箍","暖心发光箍","跨年丝绸帽","祥瑞醒狮帽","蓝鲸蕾丝箍"
	],
	"pin": ["无配饰","四叶草","圆框眼镜","花夹与眼镜"],
	"top": [
		"卡其开衫","条纹短衫","连帽卫衣","翻领外套","甜心连衣裙",
		"无袖背心","长袖圆领衫","水手学院衫","泡泡袖衬衫","宽松风衣","挂脖露肩衫",
		"星夜广袖衫","古典披肩衫","仙女垂袖裙","国风广袖袍","哥特灯笼衫",
		"条纹潜水服","树叶潜水服","蓝鲸女仆衫","日常打底","格纹大衣","无上装"
	],
	"bottom": [
		"百褶短裙","基础短裤","基础长裤",
		"A字及膝裙","蓬蓬蛋糕裙","宽松阔腿裤","素雅曳地裙",
		"星夜飘带裙","宫廷多层裙","高开叉长裙","国风百褶裙","双层燕尾裙","蓝鲸围裙裙","无下装"
	],
	"shoes": [
		"麦麦短靴","帆布运动鞋","凉鞋",
		"玛丽珍单鞋","中筒骑士靴","长袜小皮鞋",
		"泡泡袜厚底","系带马丁靴","踝带细跟鞋","荷叶袜玛丽珍","雨靴","赤脚"
	],
	"back": [
		"无背饰","蓬松猫尾","圣白龙翼","龙翼与龙尾","大毛绒狼尾",
		"后腰蝴蝶结","轻盈短披风","双肩小书包","蓝鲸摆尾"
	],
	"ratio": ["1:1.00","1:1.05","1:1.10","1:1.15","1:1.20","1:1.25"]
}

const DEFAULT := {
	"bangs": 0, "sides": 0, "rear": 0, "locks": 0,
	"hat": 1, "pin": 0, "top": 0, "bottom": 0, "shoes": 0, "back": 0, "ratio": 0
}

const PRESETS := [
	{"name": "原版麦麦", "settings": {"bangs": 0, "sides": 0, "rear": 0, "locks": 0, "hat": 1, "pin": 0, "top": 0, "bottom": 0, "shoes": 0, "back": 0, "ratio": 0}, "dye": "f9a263"},
	{"name": "星夜猫娘", "settings": {"bangs": 8, "sides": 7, "rear": 7, "locks": 7, "hat": 8, "pin": 0, "top": 11, "bottom": 7, "shoes": 6, "back": 1, "ratio": 3}, "dye": "8884f0"},
	{"name": "暖阳学者", "settings": {"bangs": 9, "sides": 6, "rear": 6, "locks": 0, "hat": 9, "pin": 0, "top": 12, "bottom": 8, "shoes": 7, "back": 0, "ratio": 4}, "dye": "d9653b"},
	{"name": "白龙圣女", "settings": {"bangs": 10, "sides": 7, "rear": 8, "locks": 0, "hat": 10, "pin": 0, "top": 13, "bottom": 9, "shoes": 8, "back": 3, "ratio": 5}, "dye": "eceff8"},
	{"name": "星兰广袖", "settings": {"bangs": 7, "sides": 9, "rear": 9, "locks": 3, "hat": 11, "pin": 0, "top": 14, "bottom": 10, "shoes": 3, "back": 5, "ratio": 4}, "dye": "8492e8"},
	{"name": "夜狼学徒", "settings": {"bangs": 7, "sides": 8, "rear": 10, "locks": 0, "hat": 12, "pin": 0, "top": 15, "bottom": 11, "shoes": 7, "back": 4, "ratio": 3}, "dye": "33364a"},
	{"name": "蓝鲸女仆", "settings": {"bangs": 13, "sides": 10, "rear": 11, "locks": 12, "hat": 17, "pin": 0, "top": 18, "bottom": 12, "shoes": 9, "back": 8, "ratio": 3}, "dye": "4a76c6"}
]

const TONES := ["ffdbc0","fff0e3","f4be95","dc9569","b97552","854e3d","573531"]
const DYES := ["f9a263","d9653b","84503c","f08da8","8884f0","5e82c1","4c998c","33364a","eceff8"]
const PARTS := ["前发","侧发","后发","头顶","发束"]
const HAIR_SLOTS := {"bangs": ["前发"], "sides": ["侧发"], "rear": ["后发","头顶"], "locks": ["发束"]}
const MATERIALS := ["hair","top","bottom","shoes","hat","back"]

const FULL_CROWN_HATS := [1, 2, 3, 6, 7, 15, 16]
const FULL_DRESS_TOPS := [4, 16, 17]

const HATS := [
	{},
	{"帽身": "6E4234", "帽檐": "543026", "帽顶": "835241", "帽钮": "47281F", "叶饰": "67D442"},
	{"帽身": "416958", "帽檐": "416958"},
	{"帽身": "F3D69B", "帽檐": "D9AF72", "帽带": "416958"},
	{"猫耳": "F29F67", "内耳": "FAD2CA"},
	{"角饰": "4D3A46", "眼罩": "D85E73", "饰件": "F8D88C"},
	{"帽身": "C75B58", "帽檐": "EDE3D4", "帽钮": "F7F2E8"},
	{"帽身": "3E3959", "帽檐": "34304C", "帽带": "C89E54", "眼罩": "494369"},
	{"猫耳": "7478E0", "内耳": "F5C6DE", "饰件": "8CE0FF", "角饰": "E2B86B"},
	{"饰件": "E0743A", "眼罩": "3B3236", "角饰": "F4EAD8"},
	{"角饰": "EDF0F8", "饰件": "DCE1EE", "眼罩": "C8CFE2"},
	{"帽带": "4B4E82", "饰件": "F2EFEA", "角饰": "A9B2EA", "眼罩": "E4E6F7"},
	{"猫耳": "2F3344", "内耳": "D9DEE8", "眼罩": "2D3040", "帽带": "F4F5F8", "饰件": "C5CEDB", "角饰": "4A72A8"},
	{"角饰": "4C4766", "饰件": "F6D66E", "眼罩": "FFF2A8"},
	{"角饰": "4C4766", "饰件": "E86A88", "眼罩": "FFB5C8"},
	{"帽身": "2D3154", "帽檐": "252845", "帽带": "E5C168", "饰件": "F8EA9C"},
	{"帽身": "C83A3E", "帽檐": "F2CF78", "饰件": "F5EFE2", "眼罩": "3B2A2E", "帽钮": "E8A94A"},
	{"帽带": "F6F8FD", "角饰": "F9FBFF", "猫耳": "2F4474", "内耳": "DCE8F8", "饰件": "6CC0F2", "叶饰": "3D8ED0"}
]


static func body_metrics(ratio_idx: int) -> Dictionary:
	var idx: int = clampi(ratio_idx, 0, RATIOS.size() - 1)
	var r: float = RATIOS[idx]
	var t: float = float(idx) / 5.0
	# Exact 0.5-voxel (1.0-game-pixel) quantized body heights: 16..21 game px across 1:1.00..1:1.25
	var body_hs: Array[float] = [8.0, 8.5, 9.0, 9.5, 10.0, 10.5]
	var leg_hs: Array[float] = [3.5, 3.5, 4.0, 4.5, 5.0, 5.0]
	var body_h: float = body_hs[idx]
	var leg_h: float = leg_hs[idx]
	var torso_h: float = body_h - leg_h
	var leg_s: float = leg_h / 3.5
	var torso_s: float = torso_h / 4.80
	var arm_s: float = lerpf(1.00, 1.20, t)
	return {
		"ratio": r,
		"t": t,
		"body_h": body_h,
		"leg_h": leg_h,
		"torso_h": torso_h,
		"leg_s": leg_s,
		"torso_s": torso_s,
		"arm_s": arm_s,
		"shoulder_y": torso_h * (4.08 / 4.80),
		"upper_arm_h": 1.95 * arm_s,
		"elbow_y": -1.76 * arm_s,
		"lower_arm_h": 2.43 * arm_s,
		"prop_y": -2.29 * arm_s,
		"seat_drop": 1.75 * leg_s
	}


static func hair_slot(part: String) -> String:
	for k: String in HAIR_SLOTS:
		if part in HAIR_SLOTS[k]:
			return k
	return ""


static func enabled(part: String, style: int) -> bool:
	return style > 0 if part == "发束" else style < OPTIONS[hair_slot(part)].size() - 1


static func rect(layer: String, part: String, side: int = 0) -> Rect2i:
	var p: Array = MAP[layer][part]
	var x: int = p[0]
	var y: int = p[1]
	var w: int = p[2]
	var h: int = p[3]
	if layer in ["face", "hair"]:
		return Rect2i(x, y, w, h)
	var d: int = p[4]
	var rects: Array[Rect2i] = [
		Rect2i(x + d, y + d, w, h),
		Rect2i(x + 2 * d + w, y + d, w, h),
		Rect2i(x + d + w, y + d, d, h),
		Rect2i(x, y + d, d, h),
		Rect2i(x + d, y, w, d),
		Rect2i(x + d + w, y, w, d)
	]
	return rects[side]


static func blank(layer: String) -> Image:
	var sz: Vector2i = SIZES[layer]
	var img := Image.create(sz.x, sz.y, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	return img


static func sample(img: Image, r: Rect2i, id: String, s: int, clip: Rect2i = Rect2i()) -> void:
	var crop := source.get_region(Atlas.face_rect(id, FACES[s]))
	if clip.has_area():
		crop = crop.get_region(clip)
	crop.resize(r.size.x, r.size.y, Image.INTERPOLATE_NEAREST)
	img.blend_rect(crop, Rect2i(Vector2i.ZERO, r.size), r.position)


static func bare(tone: Color) -> Image:
	var img := blank("skin")
	for part: String in BODY:
		for s in 6:
			img.fill_rect(rect("skin", part, s), tone)
	return img


static func faces(eye_hex: String = "2b58b6", eye_hi_hex: String = "66c8ff", blush_hex: String = "f9b5a0") -> Image:
	var img := blank("face")
	var lash := Color("422932")
	var white := Color("ffffff")
	var sclera_low := Color("f4f2f8")
	var iris_top := Color(eye_hex)
	var iris_bot := Color(eye_hi_hex)
	var blush := Color(blush_hex)
	img.fill_rect(Rect2i(2, 8, 4, 2), lash)
	img.fill_rect(Rect2i(10, 8, 4, 2), lash)
	img.fill_rect(Rect2i(2, 10, 2, 2), white)
	img.fill_rect(Rect2i(4, 10, 2, 2), iris_top)
	img.fill_rect(Rect2i(10, 10, 2, 2), iris_top)
	img.fill_rect(Rect2i(12, 10, 2, 2), white)
	img.fill_rect(Rect2i(0, 12, 2, 2), blush)
	img.fill_rect(Rect2i(2, 12, 2, 2), sclera_low)
	img.fill_rect(Rect2i(4, 12, 2, 2), iris_bot)
	img.fill_rect(Rect2i(10, 12, 2, 2), iris_bot)
	img.fill_rect(Rect2i(12, 12, 2, 2), sclera_low)
	img.fill_rect(Rect2i(14, 12, 2, 2), blush)
	img.fill_rect(Rect2i(16, 12, 2, 2), blush)
	img.fill_rect(Rect2i(18, 12, 4, 2), lash)
	img.fill_rect(Rect2i(26, 12, 4, 2), lash)
	img.fill_rect(Rect2i(30, 12, 2, 2), blush)
	return img


static func swatch(s: int, tint: Color) -> Color:
	# Pure sRGB palette derivation (voxel_character.gdshader declares source_color so no double-sRGB washout!)
	if tint.to_rgba32() == Color(DYES[0]).to_rgba32():
		if s == 1:
			return Color("d66a3e")
		if s == 4:
			return Color("ffe09c")
		return Color("f9a263")
	if s == 1:
		return Color.hex(tint.darkened(0.24).to_rgba32())
	if s == 4:
		return Color.hex(tint.lightened(0.18).to_rgba32())
	return tint


static func _strand_groove(mid: Color, tip: Color) -> Color:
	return Atlas.sanitize_non_black(mid.lerp(tip, 0.52))


static func _paint_strand_detail(img: Image, r: Rect2i, mid: Color, tip: Color, hi: Color, groove_xs: Array[int], hi_y: int, tip_rows: int) -> void:
	var groove := _strand_groove(mid, tip)
	for x in range(r.position.x, r.end.x):
		var lx := x - r.position.x
		var bot_y := -1
		for y in range(r.end.y - 1, r.position.y - 1, -1):
			if img.get_pixel(x, y).a >= 0.5:
				bot_y = y
				break
		if bot_y < 0:
			continue
		for y in range(r.position.y, bot_y + 1):
			var ly := y - r.position.y
			if img.get_pixel(x, y).a < 0.5:
				continue
			if bot_y - y < tip_rows:
				img.set_pixel(x, y, tip)
			elif lx in groove_xs and ly >= 2 and (ly % 2 == 0 or bot_y - y <= tip_rows + 2):
				img.set_pixel(x, y, groove)
			elif ly == hi_y and lx not in groove_xs and lx >= 1 and lx <= r.size.x - 2:
				img.set_pixel(x, y, hi)


static func hair_rows_rear(style: int) -> int:
	var table: Array[int] = [16, 24, 24, 20, 16, 18, 24, 24, 24, 24, 24, 24]
	return table[clampi(style, 0, table.size() - 1)]


static func hair_rows_side(style: int) -> int:
	var table: Array[int] = [16, 18, 16, 16, 16, 16, 22, 22, 22, 20, 24]
	return table[clampi(style, 0, table.size() - 1)]


static func _whale_ombre_tip(mid: Color) -> Color:
	if mid.b > mid.r + 0.12:
		return Atlas.sanitize_non_black(mid.lerp(Color("84d0f6"), 0.72))
	return Atlas.sanitize_non_black(mid.lightened(0.28))


static func hair_area(img: Image, part: String, style: int, tint: Color, legacy: bool = false) -> void:
	var r := rect("hair", part)
	img.fill_rect(r, Color.TRANSPARENT)
	if not enabled(part, style):
		return
	var mid := swatch(0, tint)
	var tip := swatch(1, tint)
	var hi := swatch(4, tint)
	if legacy and tint.to_html(false) == "f9a263":
		mid = Color("f9a263")
		tip = Color("db724b")
		hi = Color("ffe3aa")
	if part == "发束":
		img.fill_rect(r, mid)
		img.fill_rect(Rect2i(48, 16, 16, 1), hi)
		img.fill_rect(Rect2i(48, 20, 16, 2), tip)
		return
	if part == "头顶":
		var soft_dark := Color.hex(mid.darkened(0.10).to_rgba32())
		var soft_edge := Color.hex(mid.darkened(0.05).to_rgba32())
		var sheen := Color.hex(mid.lightened(0.12).to_rgba32())
		var speck := Color.hex(mid.lightened(0.18).to_rgba32())
		img.fill_rect(r, mid)
		for x in 16:
			var col_shade: Color = soft_edge if (x % 2 == 0) else mid
			img.set_pixel(48 + x, 0, col_shade)
			img.set_pixel(48 + x, 1, col_shade if (x % 3 == 0) else mid)
			img.set_pixel(48 + x, 15, soft_edge if (x % 2 == 1) else mid)
			img.set_pixel(48 + x, 14, soft_edge if (x % 4 == 0) else mid)
		for y in 16:
			img.set_pixel(48, y, soft_edge if (y % 2 == 0) else mid)
			img.set_pixel(63, y, soft_edge if (y % 2 == 1) else mid)
		for x in [2, 5, 10, 13]:
			for y in range(2, 14):
				if (x + y) % 3 == 0:
					img.set_pixel(48 + x, y, soft_edge)
		for x in range(2, 14):
			var dist_mid: int = absi(x * 2 - 15)
			var y_front: int = 3 + (dist_mid / 5)
			var y_rear: int = 11 - (dist_mid / 6)
			if x not in [7, 8]:
				img.set_pixel(48 + x, y_front, sheen)
				if x in [3, 4, 11, 12]:
					img.set_pixel(48 + x, y_front + 1, speck)
				if x % 2 == 0:
					img.set_pixel(48 + x, y_rear, sheen)
		for y in range(5, 11):
			if y % 2 == 1:
				img.set_pixel(48 + 2, y, sheen)
				img.set_pixel(48 + 13, y, sheen)
		for y in range(5, 11):
			img.set_pixel(48 + 7, y, soft_dark)
			if y in [7, 8]:
				img.set_pixel(48 + 8, y, soft_dark)
		img.set_pixel(48 + 6, 7, soft_edge)
		img.set_pixel(48 + 9, 8, soft_edge)
		return
	if part == "前发":
		match style:
			0:
				# Maimai signature cozy, soft, slightly asymmetric brow-grazing anime bangs (matches clover_front.png — NO stiff M-shape!)
				img.fill_rect(Rect2i(0, 0, 16, 6), mid)
				# Row 6: full soft fringe with only two subtle asymmetric 1px air-partings (not symmetric M-arches!)
				for x in [0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15]:
					img.set_pixel(x, 6, mid)
				# Row 7: delicate uneven brow-grazing wisps + warm tip shading
				for x in [0, 1, 2, 5, 6, 8, 9, 12, 13, 14, 15]:
					img.set_pixel(x, 7, tip)
				# Soft cheek-framing side locks (keep eyes at x=2..5, 10..13 completely crisp and unobstructed)
				img.fill_rect(Rect2i(0, 8, 2, 5), mid)
				img.fill_rect(Rect2i(14, 8, 2, 5), mid)
				img.fill_rect(Rect2i(0, 11, 2, 2), tip)
				img.fill_rect(Rect2i(14, 11, 2, 2), tip)
				# Gentle organic strand grooves (subtle & slightly asymmetric) + warm curved highlight halo
				var groove := _strand_groove(mid, tip)
				for gx in [4, 7, 11]:
					for gy in range(3, 6):
						if img.get_pixel(gx, gy).a >= 0.5:
							img.set_pixel(gx, gy, groove)
				for hx in [2, 3, 5, 6, 8, 9, 10, 12, 13]:
					img.set_pixel(hx, 2, hi)
				for hx2 in [5, 6, 8, 9]:
					img.set_pixel(hx2, 3, hi)
				return
			1:
				img.fill_rect(Rect2i(0, 0, 16, 8), mid)
				img.fill_rect(Rect2i(3, 2, 10, 1), hi)
				img.fill_rect(Rect2i(0, 8, 3, 7), mid)
				img.fill_rect(Rect2i(13, 8, 3, 7), mid)
				img.fill_rect(Rect2i(0, 13, 3, 2), tip)
				img.fill_rect(Rect2i(13, 13, 3, 2), tip)
			2:
				img.fill_rect(Rect2i(0, 0, 16, 5), mid)
				for x in [0, 1, 2, 4, 5, 7, 8, 10, 11, 13, 14, 15]:
					img.fill_rect(Rect2i(x, 5, 1, 3 if x in [0, 1, 7, 8, 14, 15] else 2), mid)
				img.fill_rect(Rect2i(0, 8, 2, 3), tip)
				img.fill_rect(Rect2i(14, 8, 2, 3), tip)
			3:
				img.fill_rect(Rect2i(0, 0, 16, 3), mid)
				for x in [0, 1, 3, 4, 7, 8, 11, 12, 14, 15]:
					img.fill_rect(Rect2i(x, 3, 1, 5 if x in [0, 1, 7, 8, 14, 15] else 4), mid)
				img.fill_rect(Rect2i(0, 8, 2, 4), mid)
				img.fill_rect(Rect2i(14, 8, 2, 4), mid)
				img.fill_rect(Rect2i(0, 10, 2, 2), tip)
				img.fill_rect(Rect2i(14, 10, 2, 2), tip)
			4:
				img.fill_rect(Rect2i(0, 0, 16, 5), mid)
				img.fill_rect(Rect2i(0, 5, 11, 3), mid)
				img.fill_rect(Rect2i(11, 5, 5, 2), tip)
				img.fill_rect(Rect2i(0, 8, 3, 6), mid)
				img.fill_rect(Rect2i(0, 12, 3, 2), tip)
				img.fill_rect(Rect2i(14, 7, 2, 5), tip)
			5:
				img.fill_rect(Rect2i(0, 0, 16, 3), mid)
				img.fill_rect(Rect2i(0, 3, 6, 5), mid)
				img.fill_rect(Rect2i(10, 3, 6, 5), mid)
				img.fill_rect(Rect2i(6, 3, 1, 3), mid)
				img.fill_rect(Rect2i(9, 3, 1, 3), mid)
				img.fill_rect(Rect2i(0, 8, 3, 6), mid)
				img.fill_rect(Rect2i(13, 8, 3, 6), mid)
				img.fill_rect(Rect2i(0, 12, 3, 2), tip)
				img.fill_rect(Rect2i(13, 12, 3, 2), tip)
			6:
				img.fill_rect(Rect2i(0, 0, 16, 4), mid)
				img.fill_rect(Rect2i(0, 4, 7, 3), mid)
				img.fill_rect(Rect2i(9, 4, 7, 3), mid)
				img.fill_rect(Rect2i(3, 7, 4, 1), mid)
				img.fill_rect(Rect2i(9, 7, 4, 1), mid)
				img.fill_rect(Rect2i(0, 7, 2, 5), tip)
				img.fill_rect(Rect2i(14, 7, 2, 5), tip)
			7:
				img.fill_rect(Rect2i(0, 0, 16, 8), mid)
				img.fill_rect(Rect2i(2, 3, 12, 1), hi)
				img.fill_rect(Rect2i(0, 8, 3, 8), mid)
				img.fill_rect(Rect2i(13, 8, 3, 8), mid)
				img.fill_rect(Rect2i(0, 13, 3, 3), tip)
				img.fill_rect(Rect2i(13, 13, 3, 3), tip)
			8:
				img.fill_rect(Rect2i(0, 0, 16, 6), mid)
				img.fill_rect(Rect2i(2, 2, 12, 1), hi)
				for x in [0, 1, 2, 3, 6, 7, 8, 9, 12, 13, 14, 15]:
					img.fill_rect(Rect2i(x, 6, 1, 2), mid)
				img.fill_rect(Rect2i(0, 8, 3, 8), mid)
				img.fill_rect(Rect2i(13, 8, 3, 8), mid)
				img.fill_rect(Rect2i(0, 12, 3, 4), tip)
				img.fill_rect(Rect2i(13, 12, 3, 4), tip)
			9:
				img.fill_rect(Rect2i(0, 0, 16, 4), mid)
				img.fill_rect(Rect2i(0, 4, 6, 4), mid)
				img.fill_rect(Rect2i(9, 4, 7, 4), mid)
				img.fill_rect(Rect2i(6, 4, 1, 3), hi)
				img.fill_rect(Rect2i(0, 8, 3, 8), mid)
				img.fill_rect(Rect2i(13, 8, 3, 8), mid)
				img.fill_rect(Rect2i(0, 13, 3, 3), tip)
				img.fill_rect(Rect2i(13, 13, 3, 3), tip)
			10:
				img.fill_rect(Rect2i(0, 0, 16, 5), mid)
				img.fill_rect(Rect2i(3, 2, 10, 1), hi)
				for x in [0, 1, 2, 4, 5, 7, 8, 10, 11, 13, 14, 15]:
					img.fill_rect(Rect2i(x, 5, 1, 3), mid)
				img.fill_rect(Rect2i(0, 8, 3, 7), mid)
				img.fill_rect(Rect2i(13, 8, 3, 7), mid)
				img.fill_rect(Rect2i(0, 12, 3, 3), tip)
				img.fill_rect(Rect2i(13, 12, 3, 3), tip)
			11:
				img.fill_rect(Rect2i(0, 0, 16, 5), mid)
				img.fill_rect(Rect2i(0, 5, 10, 3), mid)
				img.fill_rect(Rect2i(0, 8, 7, 6), mid)
				img.fill_rect(Rect2i(0, 11, 6, 4), tip)
				img.fill_rect(Rect2i(13, 5, 3, 8), mid)
				img.fill_rect(Rect2i(13, 11, 3, 2), tip)
			12:
				img.fill_rect(Rect2i(0, 0, 16, 4), mid)
				for x in [0, 1, 2, 4, 5, 7, 8, 10, 11, 13, 14, 15]:
					img.fill_rect(Rect2i(x, 4, 1, 3), mid)
				img.fill_rect(Rect2i(0, 7, 3, 9), mid)
				img.fill_rect(Rect2i(13, 7, 3, 9), mid)
				img.fill_rect(Rect2i(0, 12, 3, 4), tip)
				img.fill_rect(Rect2i(13, 12, 3, 4), tip)
			13:
				# 潮鲸柔卷发：钴蓝蓬松空气刘海 + 眉间水滴碎发 + 冰青渐变贴颊卷发（完全不遮双眼）
				var ombre := _whale_ombre_tip(mid)
				var aqua_mid := Atlas.sanitize_non_black(mid.lerp(ombre, 0.48))
				var deep_g := Atlas.sanitize_non_black(mid.darkened(0.24))
				img.fill_rect(Rect2i(0, 0, 16, 5), mid)
				for x in [0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15]:
					img.set_pixel(x, 5, mid)
				for x in [0, 1, 2, 6, 7, 8, 9, 13, 14, 15]:
					img.set_pixel(x, 6, mid)
				for x in [0, 1, 7, 8, 14, 15]:
					img.set_pixel(x, 7, aqua_mid)
				# Cheek-framing ocean-blue curls fading into icy-aqua tips
				img.fill_rect(Rect2i(0, 7, 2, 9), mid)
				img.fill_rect(Rect2i(14, 7, 2, 9), mid)
				img.fill_rect(Rect2i(0, 11, 2, 2), aqua_mid)
				img.fill_rect(Rect2i(14, 11, 2, 2), aqua_mid)
				img.fill_rect(Rect2i(0, 13, 2, 3), ombre)
				img.fill_rect(Rect2i(14, 13, 2, 3), ombre)
				for gx in [3, 6, 10, 12]:
					for gy in range(2, 6):
						if img.get_pixel(gx, gy).a >= 0.5:
							img.set_pixel(gx, gy, deep_g)
				for hx in [2, 3, 4, 6, 7, 8, 9, 11, 12, 13]:
					img.set_pixel(hx, 2, hi)
				for hx2 in [5, 6, 9, 10]:
					img.set_pixel(hx2, 3, hi)
				return
		_paint_strand_detail(img, Rect2i(0, 0, 16, 16), mid, tip, hi, [3, 7, 12], 2, 1)
		return
	if part == "侧发":
		var rows := hair_rows_side(style)
		if style == 10:
			# 潮鲸浪卷侧：深海钴蓝自上而下渐变为透亮冰蓝浪卷发尾（补全前两列防止太阳穴斜角透肤）
			var ombre_s := _whale_ombre_tip(mid)
			var aqua_s := Atlas.sanitize_non_black(mid.lerp(ombre_s, 0.48))
			var deep_s := Atlas.sanitize_non_black(mid.darkened(0.24))
			img.fill_rect(Rect2i(16, 0, 16, 11), mid)
			img.fill_rect(Rect2i(16, 11, 16, 5), aqua_s)
			img.fill_rect(Rect2i(16, 16, 14, rows - 16), ombre_s)
			img.fill_rect(Rect2i(17, 2, 13, 2), hi)
			for gx in [3, 7, 11, 14]:
				for gy in range(3, rows - 2):
					if gx < 14 or gy < 16:
						if gy % 2 == 0 or gy >= rows - 7:
							img.set_pixel(16 + gx, gy, deep_s if gy < 13 else mid)
			return
		img.fill_rect(Rect2i(16, 0, 16, 6), mid)
		img.fill_rect(Rect2i(16, 6, 10, 10), tip)
		img.fill_rect(Rect2i(26, 0, 4, 12), mid)
		img.fill_rect(Rect2i(26, 12, 4, 4), tip)
		if rows > 16:
			img.fill_rect(Rect2i(16, 16, 14, rows - 16), tip)
			img.fill_rect(Rect2i(16, 16, 14, mini(3, rows - 16)), mid)
		_paint_strand_detail(img, Rect2i(16, 0, 14, rows), mid, tip, hi, [3, 7, 11], 2, 3)
		return
	if part == "后发":
		var rows := hair_rows_rear(style)
		if style == 11:
			# 潮鲸海浪卷：蓬松水波大长卷 + 发尾透亮天青渐变（中腰收尾露出大鲸鱼摆尾与白围裙结）
			var ombre_r := _whale_ombre_tip(mid)
			var aqua_r := Atlas.sanitize_non_black(mid.lerp(ombre_r, 0.50))
			var deep_r := Atlas.sanitize_non_black(mid.darkened(0.24))
			img.fill_rect(Rect2i(32, 0, 16, 10), mid)
			img.fill_rect(Rect2i(32, 10, 16, 5), aqua_r)
			img.fill_rect(Rect2i(32, 15, 16, rows - 15), ombre_r)
			img.fill_rect(Rect2i(33, 2, 14, 2), hi)
			for gx in [3, 6, 9, 12]:
				for gy in range(3, rows - 1):
					if gy % 2 == 0 or gy >= rows - 6:
						img.set_pixel(32 + gx, gy, deep_r if gy < 12 else mid)
			return
		img.fill_rect(Rect2i(32, 0, 16, rows), tip)
		img.fill_rect(Rect2i(32, 0, 16, mini(12 if style == 0 else 13, rows)), mid)
		img.fill_rect(Rect2i(32, 2, 16, 2), hi)
		_paint_strand_detail(img, Rect2i(32, 0, 16, rows), mid, tip, hi, [3, 6, 9, 12], 2, 4 if style == 0 else 3)


static func _shade_color(c: Color, s: int) -> Color:
	if s == 4:
		return c.lightened(0.1)
	if s == 5:
		return c.darkened(0.16)
	if s != 0:
		return c.darkened(0.07)
	return c


static func _fill_part(img: Image, layer: String, part: String, hex: String, _linear_fix: bool = false) -> void:
	var base := Color(hex)
	for s in 6:
		var r := rect(layer, part, s)
		var c := _shade_color(base, s)
		img.fill_rect(r, Atlas.sanitize_non_black(c))


static func _paint_top_style(img: Image, style: int, regions: Dictionary) -> void:
	match style:
		0:
			# Official Maimai outfit: clean warm khaki oversized open zip jacket + dark cocoa ribbed cuffs/lining + white off-shoulder crop top (crimson straps, choker, green clover pin, subtle midriff peek)
			var khaki := Color("c69f73")
			var khaki_hi := Color("d6b288")
			var khaki_sh := Color("a57e56")
			var cocoa := Color("5a3b2c")
			var cocoa_dk := Color("462d22")
			var zip_c := Color("ebd9bf")
			var white := Color("faf8f4")
			var white_sh := Color("e4e0ea")
			var strap_r := Color("b43433")
			var clover_g := Color("59c747")
			var skin_c := Color("ffdbc0")
			var skin_sh := Color("ebc0a2")
			var gold_c := Color("e6b850")
			for p: String in regions:
				_fill_part(img, "top", p, "c69f73")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "b89066")
				var cr_f := rect("top", "领饰", 0)
				img.fill_rect(Rect2i(cr_f.position.x, cr_f.end.y - 1, cr_f.size.x, 1), cocoa)
			# Back & side jacket soft vertical drape folds + dark cocoa inner hem trim
			for s in [1, 2, 3]:
				var tr := rect("top", "衣身", s)
				var base_k := khaki if s == 1 else khaki_sh
				img.fill_rect(tr, base_k)
				img.fill_rect(Rect2i(tr.position.x, tr.position.y, tr.size.x, 2), khaki_hi if s == 1 else khaki)
				img.fill_rect(Rect2i(tr.position.x, tr.position.y + 2, tr.size.x, 1), khaki_sh)
				for fx in range(2, tr.size.x - 1, 3):
					img.fill_rect(Rect2i(tr.position.x + fx, tr.position.y + 3, 1, tr.size.y - 4), khaki_sh if s == 1 else cocoa)
				img.fill_rect(Rect2i(tr.position.x, tr.end.y - 1, tr.size.x, 1), cocoa)
			# Front (12x10): open khaki lapels + zipper trim + white off-shoulder crop top + red straps + clover + midriff peek
			var tf := rect("top", "衣身", 0)
			var x0 := tf.position.x
			var y0 := tf.position.y
			img.fill_rect(tf, khaki)
			# Open jacket outer lapels (left x=0..1, right x=10..11) + zipper/lining edge (x=2, x=9)
			img.fill_rect(Rect2i(x0, y0, 2, 10), khaki_hi)
			img.fill_rect(Rect2i(x0 + 10, y0, 2, 10), khaki_hi)
			img.fill_rect(Rect2i(x0, y0 + 8, 2, 2), khaki_sh)
			img.fill_rect(Rect2i(x0 + 10, y0 + 8, 2, 2), khaki_sh)
			img.fill_rect(Rect2i(x0 + 2, y0, 1, 10), cocoa)
			img.fill_rect(Rect2i(x0 + 9, y0, 1, 10), cocoa)
			for zy in range(1, 9, 2):
				img.set_pixel(x0 + 2, y0 + zy, zip_c)
				img.set_pixel(x0 + 9, y0 + zy, zip_c)
			# Neckline / collarbone skin + dark choker with gold charm + crimson straps (y=0)
			img.fill_rect(Rect2i(x0 + 3, y0, 6, 1), skin_c)
			img.set_pixel(x0 + 3, y0, strap_r)
			img.set_pixel(x0 + 8, y0, strap_r)
			img.set_pixel(x0 + 5, y0, cocoa_dk)
			img.set_pixel(x0 + 6, y0, gold_c)
			# White off-shoulder crop top (y=1..5) + red shoulder strap tie + bright green clover pin on left chest
			img.fill_rect(Rect2i(x0 + 3, y0 + 1, 6, 4), white)
			img.fill_rect(Rect2i(x0 + 3, y0 + 5, 6, 1), white_sh)
			img.set_pixel(x0 + 3, y0 + 1, strap_r)
			img.set_pixel(x0 + 7, y0 + 1, clover_g)
			img.set_pixel(x0 + 8, y0 + 1, clover_g)
			img.set_pixel(x0 + 8, y0 + 2, clover_g)
			# Subtle midriff waist peek (y=6..8) above burgundy pleated skirt
			img.fill_rect(Rect2i(x0 + 3, y0 + 6, 6, 2), skin_c)
			img.fill_rect(Rect2i(x0 + 3, y0 + 8, 6, 2), skin_sh)
			# Sleeves: clean smooth warm khaki upper sleeves + thick dark cocoa ribbed folded cuffs!
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "c8a276")
					for s in 4:
						var sr_u := rect("top", p, s)
						img.fill_rect(Rect2i(sr_u.position.x, sr_u.end.y - 1, sr_u.size.x, 1), khaki_sh)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "be976c")
					for s in 4:
						var sr_c := rect("top", p, s)
						img.fill_rect(Rect2i(sr_c.position.x, sr_c.end.y - 1, sr_c.size.x, 1), cocoa)
						for rx in range(0, sr_c.size.x, 2):
							img.set_pixel(sr_c.position.x + rx, sr_c.end.y - 1, cocoa_dk)
					img.fill_rect(rect("top", p, 5), cocoa_dk)
		1:
			# 条纹短衫 (tee_stripe): crisp horizontal cream-and-teal nautical stripes + ribbed collar
			_fill_part(img, "top", "衣身", "457f75")
			var st_cream := Color("f7f3ea")
			var st_rib := Color("33635b")
			for s in 4:
				var tr1 := rect("top", "衣身", s)
				img.fill_rect(Rect2i(tr1.position.x, tr1.position.y, tr1.size.x, 1), st_rib)
				for sy in [2, 5, 8]:
					if sy < tr1.size.y:
						img.fill_rect(Rect2i(tr1.position.x, tr1.position.y + sy, tr1.size.x, 1), st_cream)
			for p: String in ["右袖", "左袖"]:
				_fill_part(img, "top", p, "faf8f4")
				for s in 4:
					var srs := rect("top", p, s)
					img.fill_rect(Rect2i(srs.position.x, srs.end.y - 1, srs.size.x, 1), Color("457f75"))
		2:
			for p: String in regions:
				_fill_part(img, "top", p, "426296")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "375382")
		3:
			# 翻领外套 (coat_post): tailored postal jacket with cream pointed collar, center placket & brass buttons
			for p: String in regions:
				_fill_part(img, "top", p, "aa543c")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "f4eee4")
			var tf_p := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf_p.position.x + 5, tf_p.position.y, 2, tf_p.size.y), Color("883f2c"))
			img.set_pixel(tf_p.position.x + 5, tf_p.position.y + 2, Color("f0cb72"))
			img.set_pixel(tf_p.position.x + 5, tf_p.position.y + 5, Color("f0cb72"))
			img.set_pixel(tf_p.position.x + 8, tf_p.position.y + 2, Color("f0cb72"))
		4:
			for p: String in regions:
				_fill_part(img, "top", p, "af4556")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "f9f3ea")
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "993949")
		5:
			_fill_part(img, "top", "衣身", "f4f1ea")
		6:
			for p: String in regions:
				_fill_part(img, "top", p, "d8c8b6")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "c2ae98")
		7:
			for p: String in regions:
				_fill_part(img, "top", p, "f8f7f3")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "344a75")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "344a75")
			var tf := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf.position.x + 5, tf.position.y + 1, 2, 3), Color("c44756"))
		8:
			for p: String in regions:
				_fill_part(img, "top", p, "fbf8f2")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "cf7987")
		9:
			for p: String in regions:
				_fill_part(img, "top", p, "c5a57f")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "ab8963")
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "b99872")
			var tf2 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf2.position.x + 4, tf2.position.y, 4, 10), Color("f4f1eb"))
		10:
			_fill_part(img, "top", "衣身", "7ca0c9")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "5d82ae")
		11:
			_fill_part(img, "top", "衣身", "2d315c")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "8f78db")
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f4f1fa")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "2b2f58")
			var tf3 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf3.position.x + 4, tf3.position.y + 1, 4, 4), Color("f6f4fc"))
			img.fill_rect(Rect2i(tf3.position.x + 5, tf3.position.y + 2, 2, 2), Color("9f8df2"))
			img.fill_rect(Rect2i(tf3.position.x + 2, tf3.end.y - 2, 8, 2), Color("7d6ad6"))
			img.fill_rect(Rect2i(tf3.position.x + 5, tf3.end.y - 2, 2, 2), Color("c8b9ff"))
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					var sr := rect("top", p, 0)
					img.set_pixel(sr.position.x + 1, sr.end.y - 1, Color("d8be7a"))
					img.set_pixel(sr.position.x + 2, sr.end.y - 1, Color("9a86e8"))
		12:
			_fill_part(img, "top", "衣身", "f5efe4")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "efe6d8")
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f6f0e5")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "e8dccb")
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "352d30")
			for s in 4:
				var tr := rect("top", "衣身", s)
				img.fill_rect(Rect2i(tr.position.x, tr.end.y - 3, tr.size.x, 3), Color("332b2f"))
			var tf4 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf4.position.x + 5, tf4.position.y + 2, 2, 4), Color("3a3034"))
			img.fill_rect(Rect2i(tf4.position.x + 5, tf4.position.y + 1, 2, 1), Color("dc7038"))
		13:
			for p: String in regions:
				_fill_part(img, "top", p, "f5f6fb")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "e3e6f2")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "eaedf7")
			var tf5 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf5.position.x + 5, tf5.position.y + 1, 2, 6), Color("d7dced"))
		14:
			_fill_part(img, "top", "衣身", "f3f1f8")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "42447c")
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "474b85")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "393d70")
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "41457d")
			for s in [1, 2, 3]:
				var tr2 := rect("top", "衣身", s)
				img.fill_rect(tr2, Color("434780"))
			var tf6 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf6.position.x, tf6.position.y + 1, 3, 9), Color("434780"))
			img.fill_rect(Rect2i(tf6.end.x - 3, tf6.position.y + 1, 3, 9), Color("434780"))
			img.fill_rect(Rect2i(tf6.position.x + 5, tf6.position.y + 1, 2, 2), Color("d8be82"))
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					for s in 4:
						var sr2 := rect("top", p, s)
						img.fill_rect(Rect2i(sr2.position.x, sr2.end.y - 1, sr2.size.x, 1), Color("d9d2e8"))
		15:
			for p: String in regions:
				_fill_part(img, "top", p, "f6f7fb")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "2c3040")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "313548")
			var tf7 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf7.position.x + 5, tf7.position.y + 1, 2, 4), Color("2d3142"))
			img.fill_rect(Rect2i(tf7.position.x, tf7.end.y - 2, 12, 2), Color("2a2d3b"))
		16: # 条纹潜水服
			for p: String in regions:
				_fill_part(img, "top", p, "326b9c")
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "29567e")
			for s in 4:
				var tr3 := rect("top", "衣身", s)
				for ry in range(1, tr3.size.y, 2):
					img.fill_rect(Rect2i(tr3.position.x, tr3.position.y + ry, tr3.size.x, 1), Color("f2f5fa"))
		17: # 树叶潜水服
			for p: String in regions:
				_fill_part(img, "top", p, "2f6e5e")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "6ec488")
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "25574a")
			var tf8 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf8.position.x + 4, tf8.position.y + 3, 4, 3), Color("6ec488"))
		18: # 蓝鲸女仆衫（深海海军蓝泡泡长袖 + 褶皱白围兜 + 领结蓝宝石 + 双排珍珠腰扣 + 金线蕾丝袖口）
			var navy := Color("283358")
			var navy_hi := Color("3b4b7c")
			var navy_dk := Color("1e2644")
			var white := Color("f7f9fd")
			var white_sh := Color("d3ddee")
			var gem := Color("7cc4f0")
			var gold := Color("d4be92")
			var pearl := Color("eff4fc")
			for p: String in regions:
				_fill_part(img, "top", p, "283358")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "f7f9fd")
				for s in 4:
					var lr := rect("top", "领饰", s)
					for lx in range(0, lr.size.x, 2):
						img.set_pixel(lr.position.x + lx, lr.end.y - 1, white_sh)
			# Back & sides: navy bodice + crisp white collar trim + waist corset + white apron waist tie
			for s in [1, 2, 3]:
				var trw := rect("top", "衣身", s)
				img.fill_rect(trw, navy if s == 1 else navy_dk)
				img.fill_rect(Rect2i(trw.position.x, trw.position.y, trw.size.x, 1), white)
				img.fill_rect(Rect2i(trw.position.x, trw.end.y - 3, trw.size.x, 2), navy_dk)
				img.fill_rect(Rect2i(trw.position.x, trw.end.y - 1, trw.size.x, 1), white_sh)
			# Front bodice (12x10): white pleated bib + dark navy gem bow + double-breasted 4-button corset
			var tfw := rect("top", "衣身", 0)
			var wx0 := tfw.position.x
			var wy0 := tfw.position.y
			img.fill_rect(tfw, navy)
			img.fill_rect(Rect2i(wx0, wy0, 1, 10), navy_dk)
			img.fill_rect(Rect2i(wx0 + 11, wy0, 1, 10), navy_dk)
			# Crisp white pleated bib (x=3..8, y=0..6) framed by ruffled shoulder lace edge (x=2, 9)
			img.fill_rect(Rect2i(wx0 + 3, wy0, 6, 7), white)
			for py in range(0, 7):
				img.set_pixel(wx0 + 4, wy0 + py, white_sh)
				img.set_pixel(wx0 + 7, wy0 + py, white_sh)
				var ruffle_c := white if (py % 2 == 0) else white_sh
				img.set_pixel(wx0 + 2, wy0 + py, ruffle_c)
				img.set_pixel(wx0 + 9, wy0 + py, ruffle_c)
			# Collar dark-navy ribbon bow + icy blue pearl gem center + hanging bow tails
			img.set_pixel(wx0 + 4, wy0, navy_dk)
			img.set_pixel(wx0 + 5, wy0, gem)
			img.set_pixel(wx0 + 6, wy0, gem)
			img.set_pixel(wx0 + 7, wy0, navy_dk)
			img.fill_rect(Rect2i(wx0 + 3, wy0 + 1, 6, 1), navy_dk)
			img.set_pixel(wx0 + 4, wy0 + 1, navy_hi)
			img.set_pixel(wx0 + 7, wy0 + 1, navy_hi)
			img.set_pixel(wx0 + 4, wy0 + 2, navy_dk)
			img.set_pixel(wx0 + 7, wy0 + 2, navy_dk)
			img.set_pixel(wx0 + 4, wy0 + 3, navy_hi)
			img.set_pixel(wx0 + 7, wy0 + 3, navy_hi)
			# High navy corset waistband (y=7..9) + 4 white pearl double-breasted buttons + apron top edge
			img.fill_rect(Rect2i(wx0, wy0 + 7, 12, 3), navy_dk)
			img.fill_rect(Rect2i(wx0 + 1, wy0 + 8, 10, 1), navy)
			img.set_pixel(wx0 + 4, wy0 + 7, pearl)
			img.set_pixel(wx0 + 7, wy0 + 7, pearl)
			img.set_pixel(wx0 + 4, wy0 + 8, pearl)
			img.set_pixel(wx0 + 7, wy0 + 8, pearl)
			img.fill_rect(Rect2i(wx0 + 3, wy0 + 9, 6, 1), white)
			# Puff upper sleeves & tapered cuffs with champagne-gold band + crisp white ruffled lace cuff
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "2a365e")
					for s in 4:
						var sr_u := rect("top", p, s)
						img.fill_rect(Rect2i(sr_u.position.x, sr_u.position.y, sr_u.size.x, 1), navy_hi)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "253054")
					for s in 4:
						var sr_c := rect("top", p, s)
						for rx in range(sr_c.size.x):
							img.set_pixel(sr_c.position.x + rx, sr_c.position.y, gold if (rx % 2 == 1) else navy)
						img.fill_rect(Rect2i(sr_c.position.x, sr_c.end.y - 1, sr_c.size.x, 1), white)
						for rx2 in range(0, sr_c.size.x, 2):
							img.set_pixel(sr_c.position.x + rx2, sr_c.end.y - 1, white_sh)
					img.fill_rect(rect("top", p, 5), white_sh)
		19: # 日常打底 (base_daily / canvas_tee): clean solid plain crewneck short-sleeve tee (no stripes!)
			_fill_part(img, "top", "衣身", "f2ece0")
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "ece5d7")
			var tfd := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tfd.position.x + 3, tfd.position.y, 6, 1), Color("ddd3c2"))
			img.fill_rect(Rect2i(tfd.position.x, tfd.end.y - 1, tfd.size.x, 1), Color("dfd6c6"))
		20: # 格纹大衣 (coat_check): classic double-breasted tartan plaid mid-coat with dark lapel & flared coat hem
			for p: String in regions:
				_fill_part(img, "top", p, "b6784e")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "5e3a2d")
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "a46740")
			var chk_dk := Color("6e3d2b")
			var chk_lt := Color("e5c89e")
			var chk_btn := Color("492b24")
			for part_c: String in ["衣身", "衣摆"]:
				if not regions.has(part_c):
					continue
				for s in 4:
					var cr := rect("top", part_c, s)
					for cy in range(cr.size.y):
						for cx in range(cr.size.x):
							var h_line := (cy % 3 == 1)
							var v_line := (cx % 3 == 1)
							if h_line and v_line:
								img.set_pixel(cr.position.x + cx, cr.position.y + cy, chk_dk)
							elif h_line or v_line:
								img.set_pixel(cr.position.x + cx, cr.position.y + cy, chk_lt if ((cx + cy) % 2 == 0) else chk_dk)
			var tfc := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tfc.position.x + 4, tfc.position.y, 4, 2), Color("f5efe5"))
			img.set_pixel(tfc.position.x + 4, tfc.position.y + 4, chk_btn)
			img.set_pixel(tfc.position.x + 7, tfc.position.y + 4, chk_btn)
			img.set_pixel(tfc.position.x + 4, tfc.position.y + 7, chk_btn)
			img.set_pixel(tfc.position.x + 7, tfc.position.y + 7, chk_btn)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "5e3a2d")


static func _paint_bottom_style(img: Image, style: int, regions: Dictionary) -> void:
	match style:
		0:
			# Official Maimai deep wine-burgundy tartan plaid pleated mini skirt!
			_fill_part(img, "bottom", "下摆", "7c2a30")
			var wine_dk := Color("591c22")
			var plaid_l := Color("b0655e")
			var plaid_m := Color("944848")
			for s in 4:
				var br := rect("bottom", "下摆", s)
				# Dark wine waistband
				img.fill_rect(Rect2i(br.position.x, br.position.y, br.size.x, 1), wine_dk)
				# Subtle tartan horizontal cross-stripe
				if br.size.y >= 4:
					img.fill_rect(Rect2i(br.position.x, br.position.y + 3, br.size.x, 1), plaid_m)
				# Vertical pleat shadows & crisp rose-tan plaid lines
				for px in range(br.size.x):
					if px % 3 == 0:
						for py in range(1, br.size.y):
							img.set_pixel(br.position.x + px, br.position.y + py, wine_dk)
					elif px % 3 == 2:
						for py in range(1, br.size.y):
							img.set_pixel(br.position.x + px, br.position.y + py, plaid_l if py == 3 else plaid_m)
				# Clean dark wine pleated hem shadow
				img.fill_rect(Rect2i(br.position.x, br.end.y - 1, br.size.x, 1), wine_dk)
		1:
			for p: String in regions:
				_fill_part(img, "bottom", p, "5c6c86")
		2:
			for p: String in regions:
				_fill_part(img, "bottom", p, "4c4759")
		3:
			_fill_part(img, "bottom", "下摆", "6c7a89")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "525e6b")
		4:
			_fill_part(img, "bottom", "下摆", "e9c7cf")
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "f8f2f4")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "d69fad")
		5:
			for p: String in regions:
				_fill_part(img, "bottom", p, "b8a68e")
		6:
			_fill_part(img, "bottom", "下摆", "dce0e8")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "9fa8ba")
		7:
			_fill_part(img, "bottom", "下摆", "f4f3fa")
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "2d315e")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "7d6bd6")
			if regions.has("外裙"):
				for s in 4:
					var orr := rect("bottom", "外裙", s)
					img.fill_rect(Rect2i(orr.position.x, orr.end.y - 1, orr.size.x, 1), Color("d6b974"))
		8:
			_fill_part(img, "bottom", "下摆", "f4ecdf")
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "362d31")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "d86934")
			for s in 4:
				var dr := rect("bottom", "下摆", s)
				img.fill_rect(Rect2i(dr.position.x, dr.end.y - 1, dr.size.x, 1), Color("e5d6c3"))
			if regions.has("外裙"):
				for s in 4:
					var or2 := rect("bottom", "外裙", s)
					img.fill_rect(Rect2i(or2.position.x, or2.end.y - 2, or2.size.x, 1), Color("d86934"))
		9:
			_fill_part(img, "bottom", "下摆", "f5f6fb")
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "ebedf6")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "cbd1e6")
		10:
			_fill_part(img, "bottom", "下摆", "ecebf7")
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "5961a8")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "8a92d9")
			if regions.has("外裙"):
				for s in 4:
					var or3 := rect("bottom", "外裙", s)
					img.fill_rect(Rect2i(or3.position.x, or3.end.y - 1, or3.size.x, 1), Color("d5c694"))
		11:
			_fill_part(img, "bottom", "下摆", "f3f4f8")
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "282b38")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "49699e")
			for s in 4:
				var dr2 := rect("bottom", "下摆", s)
				img.fill_rect(Rect2i(dr2.position.x, dr2.end.y - 1, dr2.size.x, 1), Color("3a3f52"))
		12: # 蓝鲸围裙裙（深海海军蓝褶裙 + 香槟金海浪暗纹 + 白色蕾丝衬裙边 + 绣小蓝鲸白色荷叶围裙）
			var navy := Color("283358")
			var navy_dk := Color("1e2644")
			var navy_hi := Color("3b4c80")
			var white := Color("f8faff")
			var white_sh := Color("d5dfef")
			var gold := Color("d2bc90")
			var gold_dk := Color("9d8c70")
			var whale_c := Color("2d4c8c")
			var whale_hi := Color("5688d0")
			var spout_c := Color("7cc8f4")
			_fill_part(img, "bottom", "下摆", "283358")
			for s in 4:
				var br := rect("bottom", "下摆", s)
				img.fill_rect(br, navy)
				# Subtle vertical pleats
				for px in range(0, br.size.x, 3):
					img.fill_rect(Rect2i(br.position.x + px, br.position.y, 1, br.size.y - 1), navy_dk)
				# Champagne-gold filigree wave band + cute mini dark bows near corners on front/back
				if br.size.y >= 5:
					for gx in range(br.size.x):
						img.set_pixel(br.position.x + gx, br.position.y + 3, gold if (gx % 2 == 0) else gold_dk)
					if s == 0 and br.size.x >= 12:
						img.set_pixel(br.position.x + 1, br.position.y + 2, navy_hi)
						img.set_pixel(br.position.x + 2, br.position.y + 2, gold)
						img.set_pixel(br.position.x + 9, br.position.y + 2, gold)
						img.set_pixel(br.position.x + 10, br.position.y + 2, navy_hi)
					img.fill_rect(Rect2i(br.position.x, br.position.y + 4, br.size.x, 1), navy_dk)
				# Crisp white pleated lace petticoat hem along the bottom
				for hx in range(br.size.x):
					img.set_pixel(br.position.x + hx, br.end.y - 1, white if (hx % 2 == 0) else white_sh)
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "f7f9fd")
				for s in 4:
					var wr := rect("bottom", "腰饰", s)
					img.fill_rect(Rect2i(wr.position.x, wr.end.y - 1, wr.size.x, 1), white_sh)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "f8faff")
				var af := rect("bottom", "外裙", 0)
				var ax := af.position.x
				var ay := af.position.y
				# Ruffled scalloped lace border around white front apron + rounded lower corners blending with navy skirt
				for ry in range(af.size.y):
					img.set_pixel(ax, ay + ry, white_sh if (ry % 2 == 0) else white)
					img.set_pixel(ax + af.size.x - 1, ay + ry, white_sh if (ry % 2 == 1) else white)
				for rx in range(af.size.x):
					img.set_pixel(ax + rx, ay + af.size.y - 1, white_sh if (rx % 2 == 0) else white)
				img.set_pixel(ax, ay + af.size.y - 1, navy)
				img.set_pixel(ax + af.size.x - 1, ay + af.size.y - 1, navy)
				# Adorable embroidered dark-blue little whale with tiny aqua water spout on lower-right of apron!
				if af.size.x >= 8 and af.size.y >= 6:
					img.set_pixel(ax + 4, ay + 3, whale_hi)
					img.set_pixel(ax + 5, ay + 3, whale_c)
					img.set_pixel(ax + 6, ay + 3, spout_c)
					img.set_pixel(ax + 4, ay + 4, whale_c)
					img.set_pixel(ax + 5, ay + 4, whale_c)
					img.set_pixel(ax + 6, ay + 4, whale_hi)
					img.set_pixel(ax + 5, ay + 2, spout_c)


static func _paint_shoes_style(img: Image, style: int, regions: Dictionary) -> void:
	match style:
		0:
			# Official Maimai slouchy warm-white ribbed socks + caramel-brown lace-up lug-sole combat boots!
			var boot_c := Color("915228")
			var boot_hi := Color("ac6a39")
			var sole_c := Color("3b2926")
			var sock_c := Color("f6f4ef")
			var sock_rib := Color("dad6e2")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "915228")
					for s in 4:
						var sr := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr.position.x, sr.end.y - 1, sr.size.x, 1), sole_c)
						if s == 0 and sr.size.x >= 3 and sr.size.y >= 3:
							img.set_pixel(sr.position.x + 1, sr.position.y, sole_c)
							img.set_pixel(sr.position.x + 1, sr.position.y + 1, boot_hi)
							img.set_pixel(sr.position.x + 1, sr.position.y + 2, sole_c)
						else:
							img.fill_rect(Rect2i(sr.position.x, sr.position.y, sr.size.x, 1), boot_c.darkened(0.08))
					img.fill_rect(rect("shoes", p, 5), sole_c)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f6f4ef")
					for s in 4:
						var kr := rect("shoes", p, s)
						for ky in range(0, kr.size.y, 2):
							img.fill_rect(Rect2i(kr.position.x, kr.position.y + ky, kr.size.x, 1), sock_rib if ky > 0 else sock_c)
		1:
			for p: String in ["右鞋", "左鞋"]:
				_fill_part(img, "shoes", p, "f8f6f0")
		2:
			for p: String in ["右鞋", "左鞋"]:
				_fill_part(img, "shoes", p, "9b603d")
		3:
			for p: String in ["右鞋", "左鞋"]:
				_fill_part(img, "shoes", p, "3b3c66")
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f4f3f8")
		4:
			for p: String in ["右鞋", "左鞋"]:
				_fill_part(img, "shoes", p, "593a32")
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "6e493e")
		5:
			for p: String in ["右鞋", "左鞋"]:
				_fill_part(img, "shoes", p, "4e3430")
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "353746")
		6:
			for p: String in ["右鞋", "左鞋"]:
				_fill_part(img, "shoes", p, "34366b")
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f5f4fa")
			for p: String in ["右鞋", "左鞋"]:
				for s in 4:
					var sr := rect("shoes", p, s)
					img.fill_rect(Rect2i(sr.position.x, sr.end.y - 1, sr.size.x, 1), Color("9f91e8"))
		7:
			for p: String in ["右鞋", "左鞋"]:
				_fill_part(img, "shoes", p, "35323b")
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f3efe9")
		8:
			for p: String in ["右鞋", "左鞋"]:
				_fill_part(img, "shoes", p, "f3f4fa")
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "cfd5e8")
		9: # 蓝鲸荷叶袜玛丽珍（深海海军蓝亮面搭扣玛丽珍鞋 + 纯白蕾丝荷叶边短袜）
			var shoe_c := Color("263258")
			var shoe_hi := Color("425690")
			var shoe_sole := Color("1c233e")
			var buckle := Color("dfd0a8")
			var sock_c := Color("f8faff")
			var sock_sh := Color("cfd9ec")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "263258")
					for s in 4:
						var sr := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr.position.x, sr.end.y - 1, sr.size.x, 1), shoe_sole)
						if s == 0 and sr.size.x >= 3 and sr.size.y >= 3:
							img.set_pixel(sr.position.x + 1, sr.position.y, sock_c)
							img.set_pixel(sr.position.x + 1, sr.position.y + 1, shoe_hi)
							img.set_pixel(sr.position.x + 2, sr.position.y + 1, buckle)
					var top_r := rect("shoes", p, 4)
					if top_r.size.x >= 3 and top_r.size.y >= 3:
						img.set_pixel(top_r.position.x + 1, top_r.position.y, sock_c)
						img.set_pixel(top_r.position.x + 1, top_r.position.y + 2, shoe_hi)
					img.fill_rect(rect("shoes", p, 5), shoe_sole)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f8faff")
					for s in 4:
						var kr := rect("shoes", p, s)
						for kx in range(0, kr.size.x, 2):
							img.set_pixel(kr.position.x + kx, kr.position.y, sock_sh)
						if kr.size.y >= 3:
							img.fill_rect(Rect2i(kr.position.x, kr.position.y + 1, kr.size.x, 1), sock_c)
		10: # 雨靴 (shoes_rain): sunny amber-ochre waterproof rain boots with cream top cuff & dark tread sole
			var r_sole := Color("3b302d")
			var r_cuff := Color("f7f2e6")
			var r_hi := Color("f8bc6d")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "eb9246")
					for s in 4:
						var sr := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr.position.x, sr.end.y - 1, sr.size.x, 1), r_sole)
						if s == 0 and sr.size.x >= 3:
							img.set_pixel(sr.position.x + 1, sr.position.y + 1, r_hi)
					img.fill_rect(rect("shoes", p, 5), r_sole)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "eb9246")
					for s in 4:
						var kr := rect("shoes", p, s)
						img.fill_rect(Rect2i(kr.position.x, kr.position.y, kr.size.x, 1), r_cuff)


static func _paint_back_style(img: Image, style: int, regions: Dictionary) -> void:
	match style:
		1:
			if regions.has("尾身"):
				_fill_part(img, "back", "尾身", "7484e6")
			if regions.has("尾尖"):
				_fill_part(img, "back", "尾尖", "c790e8")
		2:
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "f2f4fa")
			if regions.has("副翼"):
				_fill_part(img, "back", "副翼", "d8ddef")
		3:
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "f2f4fa")
			if regions.has("副翼"):
				_fill_part(img, "back", "副翼", "d8ddef")
			if regions.has("尾身"):
				_fill_part(img, "back", "尾身", "eef0f8")
			if regions.has("尾尖"):
				_fill_part(img, "back", "尾尖", "d3d8ea")
		4:
			if regions.has("尾身"):
				_fill_part(img, "back", "尾身", "2b2f3f")
			if regions.has("尾尖"):
				_fill_part(img, "back", "尾尖", "f5f6fa")
		5:
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "f0eef8")
			if regions.has("副翼"):
				_fill_part(img, "back", "副翼", "6b74b8")
			if regions.has("饰结"):
				_fill_part(img, "back", "饰结", "d8c084")
		6:
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "a44954")
			if regions.has("饰结"):
				_fill_part(img, "back", "饰结", "d8ba78")
		7:
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "9d6846")
			if regions.has("副翼"):
				_fill_part(img, "back", "副翼", "b9835c")
			if regions.has("饰结"):
				_fill_part(img, "back", "饰结", "e2c57e")
		8: # 蓝鲸摆尾（深海蓝背脊 + 浅雾冰蓝腹面 + 经典双叶分叉鲸鱼尾鳍）
			var belly := Color("8caad8")
			var belly_hi := Color("b0c8ee")
			var fluke_hi := Color("567ac2")
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "8caad8")
				img.fill_rect(rect("back", "主体", 5), belly_hi)
				img.fill_rect(rect("back", "主体", 0), belly_hi)
			if regions.has("尾身"):
				_fill_part(img, "back", "尾身", "38528e")
				img.fill_rect(rect("back", "尾身", 5), belly)
				for s in [0, 1, 2, 3]:
					var tr := rect("back", "尾身", s)
					img.fill_rect(Rect2i(tr.position.x, tr.end.y - 2, tr.size.x, 2), belly)
			if regions.has("尾尖"):
				_fill_part(img, "back", "尾尖", "324982")
				for s in [0, 1, 4]:
					var f1 := rect("back", "尾尖", s)
					img.fill_rect(Rect2i(f1.position.x, f1.position.y, f1.size.x, 1), fluke_hi)
			if regions.has("副翼"):
				_fill_part(img, "back", "副翼", "36508c")
				for s in [0, 1, 4]:
					var f2 := rect("back", "副翼", s)
					img.fill_rect(Rect2i(f2.position.x, f2.position.y, f2.size.x, 1), fluke_hi)


static func _paint_hat_style(img: Image, style: int, regions: Dictionary) -> void:
	if style == 17:
		# Scalloped lace ruffles on headband & crown puffs + subtle whale-fin ventral grooves + sky-blue bow highlight
		var lace_sh := Color("ccd7ec")
		var fin_hi := Color("4966a6")
		var fin_rib := Color("b0c4e2")
		var bow_hi := Color("9ae0ff")
		for part_n: String in ["帽带", "角饰"]:
			if regions.has(part_n):
				for s in 4:
					var hr := rect("hat", part_n, s)
					for hx in range(0, hr.size.x, 2):
						img.set_pixel(hr.position.x + hx, hr.end.y - 1, lace_sh)
		if regions.has("猫耳"):
			for s in [0, 1, 4]:
				var mr := rect("hat", "猫耳", s)
				img.fill_rect(Rect2i(mr.position.x, mr.position.y, mr.size.x, 1), fin_hi)
		if regions.has("内耳"):
			for s in [0, 1, 5]:
				var ir := rect("hat", "内耳", s)
				for ix in range(0, ir.size.x, 2):
					img.set_pixel(ir.position.x + ix, ir.end.y - 1, fin_rib)
		if regions.has("饰件"):
			var br := rect("hat", "饰件", 0)
			img.fill_rect(Rect2i(br.position.x, br.position.y, br.size.x, 1), bow_hi)


static func garment(layer: String, style: int, dye_hex: String = "") -> Image:
	var img := blank(layer)
	var regions: Dictionary = {}
	for item: Array in Wardrobe.pieces(layer, style):
		regions[item[1]] = true
	if regions.is_empty():
		return img
	match layer:
		"hat":
			if style < HATS.size():
				for part: String in regions:
					if HATS[style].has(part):
						var use_hex: String = dye_hex if (not dye_hex.is_empty() and part in ["帽身", "帽檐", "猫耳", "眼罩"]) else String(HATS[style][part])
						_fill_part(img, "hat", part, use_hex, true)
				_paint_hat_style(img, style, regions)
		"top":
			_paint_top_style(img, style, regions)
			if not dye_hex.is_empty() and style not in [0, 11, 12, 13, 14, 15, 18]:
				_tint_garment(img, dye_hex)
		"bottom":
			_paint_bottom_style(img, style, regions)
			if not dye_hex.is_empty() and style not in [0, 7, 8, 9, 10, 11, 12]:
				_tint_garment(img, dye_hex)
		"shoes":
			_paint_shoes_style(img, style, regions)
			if not dye_hex.is_empty() and style not in [0, 6, 9]:
				_tint_garment(img, dye_hex)
		"back":
			_paint_back_style(img, style, regions)
	return img


static func _tint_garment(img: Image, hex_str: String) -> void:
	var target := Color(hex_str)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			var lum := clampf(c.get_luminance(), 0.25, 1.0)
			var blended := c.lerp(Color(target.r * (0.55 + 0.55 * lum), target.g * (0.55 + 0.55 * lum), target.b * (0.55 + 0.55 * lum), 1.0), 0.72)
			img.set_pixel(x, y, Atlas.sanitize_non_black(blended))
