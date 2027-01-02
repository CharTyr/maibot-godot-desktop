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
		"包脸齐刘海","星月碎盖","修脸长中分","绒羽盖颊","单边遮眼","双侧龙须","潮鲸柔卷发","银羽尖刘海",
		"眉上齐刘海","括号逗号发","清爽大背头","绵羊卷刘海","编发额际线","凌乱翘碎发","无前发"
	],
	"sides": [
		"麦麦侧发","长卷侧发","水母侧发","狼尾侧发","利落侧发",
		"贴颊内扣","双缕长鬓","蓬松大卷","垂肩长直","编发绕耳","潮鲸浪卷侧","银羽锁骨侧",
		"露耳超短鬓","绵羊蓬蓬卷","外翘小鸭尾","垂耳细麻花","螺旋蛋卷侧","无侧发"
	],
	"rear": [
		"麦麦短发","柔波大长卷","水母头","层次狼尾","利落短发",
		"齐肩波波","顺滑及腰直","星海大波浪","银瀑层次卷","幽兰披肩卷","飘逸超长直","潮鲸海浪卷","银羽齐肩卷",
		"外翘小波波","蓬松绵羊卷","精灵超短发","刺猬翘短发","复古水波纹","无后发"
	],
	"locks": [
		"无发束","活力双马尾","圆润双丸子","垂肩单麻花","后脑高马尾","螺旋钻头卷","灵动弯呆毛",
		"小花苞呆毛","低垂双马尾","后脑蝴蝶结","半扎公主结","双肩长麻花","潮鲸大呆毛","呆毛短双尾",
		"高盘大丸子","低挽发髻结","歪扎侧马尾","低扎单马尾","双环麻花辫","双芽小呆毛","头顶小揪揪"
	],
	"hat": [
		"无头饰","贝雷帽","鸭舌帽","草帽","基础猫耳",
		"蝴蝶结发箍","针织毛线帽","巫师尖顶帽",
		"星夜猫耳","太阳花发结","圣白龙角","古典发冠","狼耳眼罩",
		"星芒发光箍","暖心发光箍","跨年丝绸帽","祥瑞醒狮帽","蓝鲸蕾丝箍","霜蔷发花",
		"渔夫帽","头戴耳机","飞行员帽","垂耳兔耳","竹编斗笠","迷你皇冠","织纹便帽"
	],
	"pin": ["无配饰","四叶草","圆框眼镜","花夹与眼镜"],
	"top": [
		"卡其开衫","条纹短衫","连帽卫衣","翻领外套","甜心连衣裙",
		"无袖背心","长袖圆领衫","水手学院衫","泡泡袖衬衫","宽松风衣","挂脖露肩衫",
		"星夜广袖衫","古典披肩衫","仙女垂袖裙","国风广袖袍","哥特灯笼衫",
		"条纹潜水服","树叶潜水服","蓝鲸女仆衫","日常打底","格纹大衣","霜蔷旗袍衫",
		"斗篷披肩","背带长裤","围巾毛衣","和风羽织","围裙衬衫","短款夹克","一字露肩","斜肩单袖",
		"织纹短衫","织纹卫衣","织纹连衣","四叶开衫","旅人猎装","紫巾风衣","鲸浪水手","无上装"
	],
	"bottom": [
		"百褶短裙","基础短裤","基础长裤",
		"A字及膝裙","蓬蓬蛋糕裙","宽松阔腿裤","素雅曳地裙",
		"星夜飘带裙","宫廷多层裙","高开叉长裙","国风百褶裙","双层燕尾裙","蓝鲸围裙裙","霜蔷开衩裙",
		"束脚工装","喇叭长裤","南瓜短裤","斜片裙裤","鱼尾长裙","前短后长","无下装"
	],
	"shoes": [
		"麦麦短靴","帆布运动鞋","凉鞋",
		"玛丽珍单鞋","中筒骑士靴","长袜小皮鞋",
		"泡泡袜厚底","系带马丁靴","踝带细跟鞋","荷叶袜玛丽珍","雨靴","条纹袜白短靴",
		"双齿木屐","雪地靴","毛绒拖鞋","绑带凉鞋","赤脚"
	],
	"back": [
		"无背饰","蓬松猫尾","圣白龙翼","龙翼与龙尾","大毛绒狼尾",
		"后腰蝴蝶结","轻盈短披风","双肩小书包","蓝鲸摆尾",
		"斜挎挎包","人偶发条","斜背吉他","毛绒兔尾"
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
	{"name": "白龙圣女", "settings": {"bangs": 10, "sides": 7, "rear": 8, "locks": 0, "hat": 10, "pin": 0, "top": 13, "bottom": 9, "shoes": 8, "back": 3, "ratio": 5}, "dye": "dce2f2"},
	{"name": "星兰广袖", "settings": {"bangs": 7, "sides": 9, "rear": 9, "locks": 3, "hat": 11, "pin": 0, "top": 14, "bottom": 10, "shoes": 3, "back": 5, "ratio": 4}, "dye": "8492e8"},
	{"name": "夜狼学徒", "settings": {"bangs": 7, "sides": 8, "rear": 10, "locks": 0, "hat": 12, "pin": 0, "top": 15, "bottom": 11, "shoes": 7, "back": 4, "ratio": 3}, "dye": "33364a"},
	{"name": "蓝鲸女仆", "settings": {"bangs": 13, "sides": 10, "rear": 11, "locks": 12, "hat": 17, "pin": 0, "top": 18, "bottom": 12, "shoes": 9, "back": 8, "ratio": 3}, "dye": "4a76c6"},
	{"name": "银蔷少女", "settings": {"bangs": 14, "sides": 11, "rear": 12, "locks": 13, "hat": 18, "pin": 0, "top": 21, "bottom": 13, "shoes": 11, "back": 0, "ratio": 4}, "dye": "edf0f8"}
]

const TONES := ["ffdbc0","fff0e3","f4be95","dc9569","b97552","854e3d","573531"]
const DYES := [
	"f9a263","d9653b","84503c","f08da8","8884f0","5e82c1","4c998c","33364a","eceff8",
	"ebcb7e","c8a98a","8e3b4e","7c9a68","8fa4bc","d2a8dc"
]
const PARTS := ["前发","侧发","后发","头顶","发束"]
const HAIR_SLOTS := {"bangs": ["前发"], "sides": ["侧发"], "rear": ["后发","头顶"], "locks": ["发束"]}
const MATERIALS := ["hair","top","bottom","shoes","hat","back"]

const FULL_CROWN_HATS := [1, 2, 3, 6, 7, 15, 16, 19, 21, 23, 25]
const FULL_DRESS_TOPS := [4, 16, 17, 23, 32]

const HATS := [
	{},
	{"帽身": "6E4234", "帽檐": "543026", "帽顶": "835241", "帽钮": "47281F", "叶饰": "67D442"},
	{"帽身": "416958", "帽檐": "416958", "帽顶": "46715F"},
	{"帽身": "F3D69B", "帽檐": "D9AF72", "帽带": "416958", "饰件": "36594A"},
	{"猫耳": "F29F67", "内耳": "FAD2CA"},
	{"角饰": "4D3A46", "眼罩": "D85E73", "饰件": "F8D88C"},
	{"帽身": "C75B58", "帽檐": "EDE3D4", "帽钮": "F7F2E8"},
	{"帽身": "3E3959", "帽檐": "34304C", "帽带": "C89E54", "眼罩": "494369"},
	{"猫耳": "7478E0", "内耳": "F5C6DE", "饰件": "8CE0FF", "角饰": "E2B86B"},
	{"饰件": "E0743A", "眼罩": "3B3236", "角饰": "F4EAD8"},
	{"角饰": "DCE2F0", "饰件": "C8D0E4", "眼罩": "B2BCD6"},
	{"帽带": "4B4E82", "饰件": "F2EFEA", "角饰": "A9B2EA", "眼罩": "E4E6F7"},
	{"猫耳": "2F3344", "内耳": "D9DEE8", "眼罩": "2D3040", "帽带": "F4F5F8", "饰件": "C5CEDB", "角饰": "4A72A8"},
	{"角饰": "4C4766", "饰件": "F6D66E", "眼罩": "FFF2A8"},
	{"角饰": "4C4766", "饰件": "E86A88", "眼罩": "FFB5C8"},
	{"帽身": "2D3154", "帽檐": "252845", "帽带": "E5C168", "饰件": "F8EA9C"},
	{"帽身": "C83A3E", "帽檐": "F2CF78", "饰件": "F5EFE2", "眼罩": "3B2A2E", "帽钮": "E8A94A"},
	{"帽带": "F6F8FD", "角饰": "F9FBFF", "猫耳": "2F4474", "内耳": "DCE8F8", "饰件": "6CC0F2", "叶饰": "3D8ED0"},
	{"饰件": "7B94D8", "眼罩": "F3BED0", "角饰": "2C3044", "帽带": "EDF1FA", "叶饰": "6076B4"},
	{"帽身": "E4D4B8", "帽檐": "D8C4A0", "帽顶": "F0E2CA", "帽带": "3D634E"},
	{"帽带": "3D4054", "帽身": "F4EFE6", "帽檐": "D86854", "饰件": "9AA4B8"},
	{"帽身": "7C4B32", "帽顶": "8E583D", "帽带": "563324", "猫耳": "74452E", "内耳": "F4EAD8", "饰件": "E5BE64", "眼罩": "86C2E4"},
	{"帽带": "5C4B58", "猫耳": "F6F1EB", "内耳": "F4B8C8", "饰件": "78A8DC"},
	{"帽檐": "CAA662", "帽身": "D8B874", "帽顶": "E4C684", "帽钮": "9C7842", "帽带": "3B4E74"},
	{"帽带": "E6BA4E", "帽顶": "8C3044", "帽钮": "FFF6D8", "角饰": "F2CC64", "饰件": "D4485C"},
	{"帽身": "D8C4A4", "帽檐": "C2AC8A", "帽顶": "E6D6BC", "帽带": "A68B6B", "帽钮": "7A5A3E"}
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
	if style < 0:
		return false
	if part == "发束":
		return style > 0 and style < (OPTIONS["locks"] as Array).size()
	var slot := hair_slot(part)
	if slot.is_empty() or not OPTIONS.has(slot):
		return false
	return style < (OPTIONS[slot] as Array).size() - 1


static func rect(layer: String, part: String, side: int = 0) -> Rect2i:
	var p: Array = MAP[layer][part]
	var x: int = p[0]
	var y: int = p[1]
	var w: int = p[2]
	var h: int = p[3]
	if layer == "face" or layer == "hair":
		return Rect2i(x, y, w, h)
	var d: int = p[4]
	match side:
		0: return Rect2i(x + d, y + d, w, h)
		1: return Rect2i(x + 2 * d + w, y + d, w, h)
		2: return Rect2i(x + d + w, y + d, d, h)
		3: return Rect2i(x, y + d, d, h)
		4: return Rect2i(x + d, y, w, d)
		_: return Rect2i(x + d + w, y, w, d)


static func blank(layer: String) -> Image:
	var sz: Vector2i = SIZES[layer]
	var img := Image.create_empty(sz.x, sz.y, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	return img


static func sample(img: Image, r: Rect2i, id: String, s: int, clip: Rect2i = Rect2i()) -> void:
	var crop := source.get_region(Atlas.face_rect(id, FACES[s]))
	if clip.has_area():
		crop = crop.get_region(clip)
	crop.resize(r.size.x, r.size.y, Image.INTERPOLATE_NEAREST)
	img.blend_rect(crop, Rect2i(Vector2i.ZERO, r.size), r.position)


static func bare(tone: Color) -> Image:
	var safe_tone := Atlas.sanitize_non_black(tone)
	var img := blank("skin")
	for part: String in BODY:
		for s in 6:
			img.fill_rect(rect("skin", part, s), safe_tone)
	return img


static func faces(eye_hex: String = "2b58b6", eye_hi_hex: String = "66c8ff", blush_hex: String = "f9b5a0") -> Image:
	var img := blank("face")
	var lash := Atlas.sanitize_non_black(Color("422932"))
	var white := Color("ffffff")
	var sclera_low := Color("f4f2f8")
	var iris_top := Atlas.sanitize_non_black(Color(eye_hex))
	var iris_bot := Atlas.sanitize_non_black(Color(eye_hi_hex))
	var blush := Atlas.sanitize_non_black(Color(blush_hex))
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
		return Atlas.sanitize_non_black(Color.hex(tint.darkened(0.24).to_rgba32()))
	if s == 4:
		return Atlas.sanitize_non_black(Color.hex(tint.lightened(0.18).to_rgba32()))
	return Atlas.sanitize_non_black(tint)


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
	var table: Array[int] = [16, 24, 24, 20, 16, 18, 24, 24, 24, 24, 24, 24, 19, 18, 20, 11, 16, 22]
	return table[clampi(style, 0, table.size() - 1)]


static func hair_rows_side(style: int) -> int:
	var table: Array[int] = [16, 18, 16, 16, 16, 16, 22, 22, 22, 20, 24, 20, 12, 18, 16, 22, 22]
	return table[clampi(style, 0, table.size() - 1)]


static func _whale_ombre_tip(mid: Color) -> Color:
	if mid.b > mid.r + 0.12:
		return Atlas.sanitize_non_black(mid.lerp(Color("84d0f6"), 0.72))
	return Atlas.sanitize_non_black(mid.lightened(0.28))


static func _silver_cool_shade(mid: Color, fallback: Color) -> Color:
	if mid.r > 0.84 and mid.g > 0.84 and mid.b > 0.88:
		return Atlas.sanitize_non_black(mid.lerp(Color("a4b0cf"), 0.68))
	return fallback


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
		var soft_dark := Atlas.sanitize_non_black(Color.hex(mid.darkened(0.10).to_rgba32()))
		var soft_edge := Atlas.sanitize_non_black(Color.hex(mid.darkened(0.05).to_rgba32()))
		var sheen := Atlas.sanitize_non_black(Color.hex(mid.lightened(0.12).to_rgba32()))
		var speck := Atlas.sanitize_non_black(Color.hex(mid.lightened(0.18).to_rgba32()))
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
			14:
				# 银羽尖刘海：细腻羽毛碎刘海收束为眉间尖V发尖 + 贴颊修长包脸弧发（双眼完全通透清晰）
				var cool_tip := _silver_cool_shade(mid, tip)
				var cool_g := Atlas.sanitize_non_black(mid.lerp(cool_tip, 0.54))
				img.fill_rect(Rect2i(0, 0, 16, 5), mid)
				for x in [0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15]:
					img.set_pixel(x, 5, mid)
				for x in [0, 1, 2, 6, 7, 8, 9, 13, 14, 15]:
					img.set_pixel(x, 6, mid)
				for x in [0, 1, 7, 8, 14, 15]:
					img.set_pixel(x, 7, cool_tip if x in [7, 8] else mid)
				img.set_pixel(7, 8, cool_tip)
				img.set_pixel(8, 8, cool_tip)
				# Long slender cheek-hugging framing strands tapering inward below chin
				img.fill_rect(Rect2i(0, 7, 2, 9), mid)
				img.fill_rect(Rect2i(14, 7, 2, 9), mid)
				img.fill_rect(Rect2i(0, 13, 2, 3), cool_tip)
				img.fill_rect(Rect2i(14, 13, 2, 3), cool_tip)
				for gx in [3, 6, 9, 12]:
					for gy in range(2, 6):
						if img.get_pixel(gx, gy).a >= 0.5:
							img.set_pixel(gx, gy, cool_g)
				for hx in [2, 3, 4, 5, 7, 8, 10, 11, 12, 13]:
					img.set_pixel(hx, 2, hi)
				for hx2 in [4, 5, 10, 11]:
					img.set_pixel(hx2, 3, hi)
				return
			15:
				# 眉上齐刘海：短俏柔和眉上齐刘海（带细腻发缕微缝与柔弧光泽，露出眉眼清爽活泼）
				var micro_g := Atlas.sanitize_non_black(mid.lerp(tip, 0.34))
				var micro_hi := Atlas.sanitize_non_black(mid.lerp(hi, 0.72))
				img.fill_rect(Rect2i(0, 0, 16, 4), mid)
				for x in [0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15]:
					img.set_pixel(x, 4, micro_g if x in [3, 6, 9, 12] else mid)
				for x in [0, 1, 2, 5, 6, 8, 9, 13, 14, 15]:
					img.set_pixel(x, 5, tip if x in [0, 1, 14, 15] else micro_g)
				img.fill_rect(Rect2i(0, 5, 2, 5), mid)
				img.fill_rect(Rect2i(14, 5, 2, 5), mid)
				img.fill_rect(Rect2i(0, 8, 2, 2), tip)
				img.fill_rect(Rect2i(14, 8, 2, 2), tip)
				for gx in [4, 7, 11]:
					img.set_pixel(gx, 3, micro_g)
				for hx in [2, 3, 4, 5, 6, 9, 10, 11, 12, 13]:
					img.set_pixel(hx, 1, micro_hi)
				for hx2 in [5, 6, 9, 10]:
					img.set_pixel(hx2, 2, micro_hi)
				return
			16:
				# 括号逗号发：三七分清爽逗号刘海（左侧饱满C弯弧度，右侧挑高露眉）
				img.fill_rect(Rect2i(0, 0, 16, 3), mid)
				img.fill_rect(Rect2i(0, 3, 9, 3), mid)
				img.fill_rect(Rect2i(4, 6, 4, 2), tip)
				img.fill_rect(Rect2i(0, 6, 2, 5), mid)
				img.fill_rect(Rect2i(0, 10, 2, 2), tip)
				img.fill_rect(Rect2i(12, 3, 4, 2), mid)
				img.fill_rect(Rect2i(14, 5, 2, 5), mid)
				img.fill_rect(Rect2i(14, 9, 2, 2), tip)
				for hx in [2, 3, 4, 5, 6, 7, 12, 13]:
					img.set_pixel(hx, 2, hi)
				return
			17:
				# 清爽大背头：额前利落向后梳拢的顺滑发际线与柔和后梳发丝高光
				var pomp_g := Atlas.sanitize_non_black(mid.lerp(tip, 0.30))
				var pomp_hi := Atlas.sanitize_non_black(mid.lerp(hi, 0.62))
				img.fill_rect(Rect2i(0, 0, 16, 2), mid)
				img.fill_rect(Rect2i(0, 2, 4, 2), mid)
				img.fill_rect(Rect2i(12, 2, 4, 2), mid)
				img.fill_rect(Rect2i(0, 4, 2, 4), tip)
				img.fill_rect(Rect2i(14, 4, 2, 4), tip)
				for hx in [2, 3, 5, 6, 7, 8, 9, 10, 12, 13]:
					img.set_pixel(hx, 0, pomp_hi)
				for gx in [4, 8, 11]:
					img.set_pixel(gx, 1, pomp_g)
				return
			18:
				# 绵羊卷刘海：柔绵云朵小卷刘海（柔弧月牙高光与浅影，零生硬点洞感）
				var wool_hi := Atlas.sanitize_non_black(mid.lerp(hi, 0.56))
				var wool_sh := Atlas.sanitize_non_black(mid.lerp(tip, 0.26))
				img.fill_rect(Rect2i(0, 0, 16, 5), mid)
				for x in [0, 1, 2, 4, 5, 6, 7, 9, 10, 11, 13, 14, 15]:
					img.set_pixel(x, 5, mid)
				for x in [1, 2, 5, 6, 9, 10, 13, 14]:
					img.set_pixel(x, 6, wool_sh)
				img.fill_rect(Rect2i(0, 6, 2, 6), mid)
				img.fill_rect(Rect2i(14, 6, 2, 6), mid)
				img.fill_rect(Rect2i(0, 10, 2, 2), tip)
				img.fill_rect(Rect2i(14, 10, 2, 2), tip)
				for cx in [1, 5, 9, 13]:
					img.set_pixel(cx, 1, wool_hi)
					img.set_pixel(cx + 1, 1, wool_hi)
					img.set_pixel(cx + 1, 2, wool_sh)
				for cx2 in [3, 7, 11]:
					img.set_pixel(cx2, 3, wool_hi)
					img.set_pixel(cx2 + 1, 3, wool_hi)
					img.set_pixel(cx2, 4, wool_sh)
				return
			19:
				# 编发额际线：柔顺连续法式编发发带斜纹（柔光交织，无棋盘锯齿）+ 清透碎发
				var br_hi := Atlas.sanitize_non_black(mid.lerp(hi, 0.52))
				var br_sh := Atlas.sanitize_non_black(mid.lerp(tip, 0.32))
				img.fill_rect(Rect2i(0, 0, 16, 4), mid)
				for bx in range(0, 16, 4):
					img.set_pixel(bx, 1, br_hi)
					img.set_pixel(bx + 1, 1, br_hi)
					img.set_pixel(bx + 3, 1, br_sh)
					img.set_pixel(bx + 1, 2, br_hi)
					img.set_pixel(bx + 2, 2, br_hi)
					img.set_pixel(bx, 2, br_sh)
				img.fill_rect(Rect2i(0, 3, 16, 1), br_sh)
				for wx in [0, 1, 2, 5, 6, 9, 10, 13, 14, 15]:
					img.set_pixel(wx, 4, mid)
				for wx2 in [0, 1, 5, 10, 14, 15]:
					img.set_pixel(wx2, 5, tip)
				img.fill_rect(Rect2i(0, 6, 2, 6), mid)
				img.fill_rect(Rect2i(14, 6, 2, 6), mid)
				img.fill_rect(Rect2i(0, 10, 2, 2), tip)
				img.fill_rect(Rect2i(14, 10, 2, 2), tip)
				return
			20:
				# 凌乱翘碎发：干脆利落的饱满锯齿碎发束（连续色块无零星 alpha 噪点）
				var ts_g := Atlas.sanitize_non_black(mid.lerp(tip, 0.42))
				var ts_hi := Atlas.sanitize_non_black(mid.lerp(hi, 0.68))
				img.fill_rect(Rect2i(0, 0, 16, 5), mid)
				for x in [0, 1, 2, 3, 4, 6, 7, 8, 9, 11, 12, 13, 14, 15]:
					img.set_pixel(x, 5, mid)
				for x in [0, 1, 2, 3, 7, 8, 12, 13, 14, 15]:
					img.set_pixel(x, 6, ts_g)
				for x in [0, 1, 7, 13, 14, 15]:
					img.set_pixel(x, 7, tip)
				img.fill_rect(Rect2i(0, 7, 2, 3), tip)
				img.fill_rect(Rect2i(14, 7, 2, 3), tip)
				for gx in [5, 10]:
					for gy in range(2, 5):
						img.set_pixel(gx, gy, ts_g)
				for hx in [2, 3, 4, 7, 8, 11, 12, 13]:
					img.set_pixel(hx, 2, ts_hi)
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
		if style == 11:
			# 银羽锁骨侧：修长层次锁骨侧发 + 顺滑冷银蓝阴影渐变（补全前16列防止3/4视角太阳穴透肤）
			var cool_s := _silver_cool_shade(mid, tip)
			var soft_s := Atlas.sanitize_non_black(mid.lerp(cool_s, 0.38))
			img.fill_rect(Rect2i(16, 0, 16, 13), mid)
			img.fill_rect(Rect2i(16, 13, 16, 3), soft_s)
			img.fill_rect(Rect2i(16, 16, 14, rows - 16), cool_s)
			img.fill_rect(Rect2i(17, 2, 13, 2), hi)
			for gx in [4, 9]:
				for gy in range(4, rows - 2):
					img.set_pixel(16 + gx, gy, soft_s if gy < 15 else cool_s)
			return
		if style == 12:
			# 露耳超短鬓：清爽短鬓角，太阳穴完全覆盖、下颌耳侧干净利落
			img.fill_rect(Rect2i(16, 0, 16, 7), mid)
			img.fill_rect(Rect2i(16, 7, 12, rows - 7), mid)
			img.fill_rect(Rect2i(16, rows - 2, 12, 2), tip)
			img.fill_rect(Rect2i(17, 2, 13, 1), hi)
			_paint_strand_detail(img, Rect2i(16, 0, 14, rows), mid, tip, hi, [4, 9], 2, 2)
			return
		if style == 13:
			# 绵羊蓬蓬卷侧：柔云错落月牙绒卷质感（柔和层次，零孔洞噪点）
			var ws_hi := Atlas.sanitize_non_black(mid.lerp(hi, 0.56))
			var ws_sh := Atlas.sanitize_non_black(mid.lerp(tip, 0.26))
			var ws_tip := Atlas.sanitize_non_black(mid.lerp(tip, 0.62))
			img.fill_rect(Rect2i(16, 0, 16, 8), mid)
			img.fill_rect(Rect2i(16, 8, 14, rows - 8), mid)
			img.fill_rect(Rect2i(16, rows - 2, 14, 2), ws_tip)
			for row_i in range(0, (rows - 3) / 3):
				var wy := 2 + row_i * 3
				var x_off := 1 if (row_i % 2 == 0) else 3
				for wx in range(x_off, 12, 4):
					img.set_pixel(16 + wx, wy, ws_hi)
					img.set_pixel(16 + wx + 1, wy, ws_hi)
					img.set_pixel(16 + wx + 1, wy + 1, ws_sh)
			return
		var tip_rows := 4 if style == 0 else 3
		var mid_rows := maxi(6, rows - tip_rows)
		img.fill_rect(Rect2i(16, 0, 16, 6), mid)
		img.fill_rect(Rect2i(16, 6, 14, rows - 6), tip)
		img.fill_rect(Rect2i(16, 6, 14, maxi(0, mid_rows - 6)), mid)
		_paint_strand_detail(img, Rect2i(16, 0, 14, rows), mid, tip, hi, [3, 7, 11], 2, tip_rows)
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
		if style == 12:
			# 银羽齐肩卷：丝滑齐肩羽毛层次后发 + 柔冷银紫底尾渐变，露出高立领旗袍背影与双马尾发花
			var cool_r := _silver_cool_shade(mid, tip)
			var soft_r := Atlas.sanitize_non_black(mid.lerp(cool_r, 0.36))
			img.fill_rect(Rect2i(32, 0, 16, 13), mid)
			img.fill_rect(Rect2i(32, 13, 16, 2), soft_r)
			img.fill_rect(Rect2i(32, 15, 16, rows - 15), cool_r)
			img.fill_rect(Rect2i(33, 2, 14, 2), hi)
			for gx in [4, 8, 12]:
				for gy in range(5, rows - 2):
					img.set_pixel(32 + gx, gy, soft_r if gy < 14 else cool_r)
			return
		if style == 14:
			# 蓬松绵羊卷后发：柔和交错云朵月牙绒卷质感（零生硬暗点网格）
			var wr_hi := Atlas.sanitize_non_black(mid.lerp(hi, 0.56))
			var wr_sh := Atlas.sanitize_non_black(mid.lerp(tip, 0.26))
			var wr_tip := Atlas.sanitize_non_black(mid.lerp(tip, 0.62))
			img.fill_rect(Rect2i(32, 0, 16, rows), mid)
			img.fill_rect(Rect2i(32, rows - 2, 16, 2), wr_tip)
			for row_i in range(0, (rows - 3) / 3):
				var wy := 2 + row_i * 3
				var x_off := 1 if (row_i % 2 == 0) else 3
				for wx in range(x_off, 14, 4):
					img.set_pixel(32 + wx, wy, wr_hi)
					img.set_pixel(32 + wx + 1, wy, wr_hi)
					img.set_pixel(32 + wx + 1, wy + 1, wr_sh)
			return
		if style == 15:
			# 精灵超短发后发：清爽羽化收颈短发线（消除硬边深色横条，自然收束贴合后颈）
			var px_g := Atlas.sanitize_non_black(mid.lerp(tip, 0.36))
			var px_tip := Atlas.sanitize_non_black(mid.lerp(tip, 0.58))
			img.fill_rect(Rect2i(32, 0, 16, rows - 2), mid)
			img.fill_rect(Rect2i(33, 2, 14, 1), hi)
			for x in range(16):
				if x in [0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15]:
					img.set_pixel(32 + x, rows - 2, mid if x in [0, 1, 14, 15] else px_g)
				if x in [0, 1, 2, 6, 9, 13, 14, 15]:
					img.set_pixel(32 + x, rows - 1, px_tip)
			for gx in [4, 8, 11]:
				for gy in range(4, rows - 2):
					img.set_pixel(32 + gx, gy, px_g)
			return
		if style == 17:
			# 复古水波纹后发：丝滑柔光 S 形水波光泽（带纵向发束分隔，温润流畅无条纹感）
			var wv_hi := Atlas.sanitize_non_black(mid.lerp(hi, 0.48))
			var wv_sh := Atlas.sanitize_non_black(mid.lerp(tip, 0.30))
			var wv_part := Atlas.sanitize_non_black(mid.lerp(tip, 0.42))
			img.fill_rect(Rect2i(32, 0, 16, rows), mid)
			img.fill_rect(Rect2i(32, rows - 2, 16, 2), tip)
			for wy in range(2, rows - 3, 4):
				for wx in range(1, 15):
					if wx not in [4, 8, 12]:
						img.set_pixel(32 + wx, wy, wv_hi)
					img.set_pixel(32 + wx, wy + 2, wv_sh)
			for px in [4, 8, 12]:
				for py in range(3, rows - 2, 2):
					img.set_pixel(32 + px, py, wv_part)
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
			# 条纹短衫 (tee_stripe): French Riviera breton nautical tee with boatneck collar, chest emblem & banded sleeves
			var st_teal := Color("2e6a6e")
			var st_teal_dk := Color("204d52")
			var st_cream := Color("f6f0e2")
			var st_cream_sh := Color("dfd5c2")
			var st_coral := Color("cc4d48")
			_fill_part(img, "top", "衣身", "f6f0e2")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "2e6a6e")
				for s in 4:
					var cr1 := rect("top", "领饰", s)
					img.fill_rect(Rect2i(cr1.position.x, cr1.position.y, cr1.size.x, 1), st_cream)
			for s in 4:
				var tr1 := rect("top", "衣身", s)
				img.fill_rect(tr1, st_cream if s == 0 else st_cream_sh)
				img.fill_rect(Rect2i(tr1.position.x, tr1.position.y, tr1.size.x, 1), st_teal_dk)
				for sy in [2, 4, 6, 8]:
					if sy < tr1.size.y:
						img.fill_rect(Rect2i(tr1.position.x, tr1.position.y + sy, tr1.size.x, 1), st_teal if s == 0 else st_teal_dk)
				img.fill_rect(Rect2i(tr1.position.x, tr1.end.y - 1, tr1.size.x, 1), st_teal_dk)
			# Subtle boatneck cream collar border + crimson nautical anchor/heart micro-stitch on left chest
			var tf1 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf1.position.x + 3, tf1.position.y, 6, 1), st_teal)
			img.set_pixel(tf1.position.x + 8, tf1.position.y + 3, st_coral)
			img.set_pixel(tf1.position.x + 9, tf1.position.y + 3, st_coral)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f6f0e2")
					for s in 4:
						var srs := rect("top", p, s)
						img.fill_rect(Rect2i(srs.position.x, srs.end.y - 1, srs.size.x, 1), st_teal)
		2:
			# 连帽卫衣 (hoodie_casual): plush slate-indigo pullover hoodie with cream drawstrings, kangaroo pocket & striped ribbed trim
			var hd_mid := Color("496696")
			var hd_hi := Color("6280b2")
			var hd_dk := Color("334a73")
			var hd_rib := Color("27395c")
			var hd_cord := Color("f5efe2")
			var hd_tip := Color("e2bc6d")
			for p: String in regions:
				_fill_part(img, "top", p, "496696")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "3b5480")
				for s in 4:
					var hcr := rect("top", "领饰", s)
					img.fill_rect(Rect2i(hcr.position.x, hcr.position.y, hcr.size.x, 1), hd_hi)
					img.fill_rect(Rect2i(hcr.position.x, hcr.end.y - 1, hcr.size.x, 1), hd_dk)
				var hcf := rect("top", "领饰", 0)
				img.fill_rect(Rect2i(hcf.position.x + 1, hcf.position.y + 1, hcf.size.x - 2, hcf.size.y - 2), hd_cord)
			for s in 4:
				var tr2 := rect("top", "衣身", s)
				img.fill_rect(tr2, hd_mid if s <= 1 else hd_dk)
				img.fill_rect(Rect2i(tr2.position.x, tr2.position.y, tr2.size.x, 2), hd_hi if s <= 1 else hd_mid)
				# Ribbed hem band with subtle cream varsity line
				img.fill_rect(Rect2i(tr2.position.x, tr2.end.y - 2, tr2.size.x, 2), hd_rib)
				for rx in range(0, tr2.size.x, 2):
					img.set_pixel(tr2.position.x + rx, tr2.end.y - 1, hd_dk)
				img.fill_rect(Rect2i(tr2.position.x, tr2.end.y - 2, tr2.size.x, 1), hd_cord)
			var tf2h := rect("top", "衣身", 0)
			# Neck shadow + twin cream hood drawstrings with warm brass aglets!
			img.fill_rect(Rect2i(tf2h.position.x + 3, tf2h.position.y, 6, 1), hd_rib)
			img.fill_rect(Rect2i(tf2h.position.x + 4, tf2h.position.y + 1, 1, 3), hd_cord)
			img.fill_rect(Rect2i(tf2h.position.x + 7, tf2h.position.y + 1, 1, 3), hd_cord)
			img.set_pixel(tf2h.position.x + 4, tf2h.position.y + 4, hd_tip)
			img.set_pixel(tf2h.position.x + 7, tf2h.position.y + 4, hd_tip)
			# Soft fleece chest fold shadow
			img.fill_rect(Rect2i(tf2h.position.x, tf2h.position.y + 1, 1, 7), hd_dk)
			img.fill_rect(Rect2i(tf2h.end.x - 1, tf2h.position.y + 1, 1, 7), hd_dk)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "3f5a87")
				var pkf := rect("top", "衣摆", 0)
				img.fill_rect(Rect2i(pkf.position.x, pkf.position.y, pkf.size.x, 1), hd_hi)
				img.fill_rect(Rect2i(pkf.position.x, pkf.position.y, 1, pkf.size.y), hd_rib)
				img.fill_rect(Rect2i(pkf.end.x - 1, pkf.position.y, 1, pkf.size.y), hd_rib)
				img.fill_rect(Rect2i(pkf.position.x, pkf.end.y - 1, pkf.size.x, 1), hd_dk)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "3b5480")
					for s in 4:
						var scr := rect("top", p, s)
						img.fill_rect(Rect2i(scr.position.x, scr.end.y - 1, scr.size.x, 1), hd_rib)
						img.fill_rect(Rect2i(scr.position.x, scr.position.y, scr.size.x, 1), hd_cord)
		3:
			# 翻领外套 (coat_post): warm terracotta field/postal jacket with corduroy collar, cream inner tee, brass buttons & twin flap pockets
			var cp_mid := Color("ad4e3a")
			var cp_hi := Color("c86750")
			var cp_dk := Color("803627")
			var cp_cream := Color("f5efe3")
			var cp_cord := Color("e6d7be")
			var cp_brass := Color("f0cb72")
			var cp_tie := Color("49322c")
			for p: String in regions:
				_fill_part(img, "top", p, "ad4e3a")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "e6d7be")
				for s in 4:
					var clp := rect("top", "领饰", s)
					img.fill_rect(Rect2i(clp.position.x, clp.end.y - 1, clp.size.x, 1), cp_dk)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "96402e")
				for s in 4:
					var hlp := rect("top", "衣摆", s)
					img.fill_rect(Rect2i(hlp.position.x, hlp.end.y - 1, hlp.size.x, 1), cp_dk)
			for s in [1, 2, 3]:
				var trp := rect("top", "衣身", s)
				img.fill_rect(trp, cp_mid if s == 1 else cp_dk)
				img.fill_rect(Rect2i(trp.position.x, trp.position.y + 2, trp.size.x, 1), cp_dk)
				img.fill_rect(Rect2i(trp.position.x, trp.position.y, trp.size.x, 2), cp_hi if s == 1 else cp_mid)
				if s == 1:
					img.fill_rect(Rect2i(trp.position.x + 3, trp.end.y - 3, 6, 1), cp_cord)
			var tf_p := rect("top", "衣身", 0)
			var px0 := tf_p.position.x
			var py0 := tf_p.position.y
			img.fill_rect(tf_p, cp_mid)
			# Crisp cream V-neck inner shirt + dark neckerchief knot
			img.fill_rect(Rect2i(px0 + 4, py0, 4, 2), cp_cream)
			img.set_pixel(px0 + 5, py0 + 1, cp_tie)
			img.set_pixel(px0 + 6, py0 + 1, cp_tie)
			# Center button placket + 3 brass buttons
			img.fill_rect(Rect2i(px0 + 5, py0 + 2, 2, 8), cp_dk)
			for by in [3, 5, 7]:
				img.set_pixel(px0 + 5, py0 + by, cp_brass)
			# Twin front flap pockets with brass snaps
			for fx_p in [1, 8]:
				img.fill_rect(Rect2i(px0 + fx_p, py0 + 5, 3, 3), cp_dk)
				img.fill_rect(Rect2i(px0 + fx_p, py0 + 5, 3, 1), cp_hi)
				img.set_pixel(px0 + fx_p + 1, py0 + 6, cp_brass)
			# Chest emblem pin on upper right
			img.set_pixel(px0 + 9, py0 + 2, cp_brass)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "e6d7be")
					for s in 4:
						var srp := rect("top", p, s)
						img.fill_rect(Rect2i(srp.position.x, srp.end.y - 1, srp.size.x, 1), cp_dk)
		4:
			# 甜心连衣裙 (dress_sundress): cottagecore berry-rose linen pinafore jumper over cream puff-sleeve blouse with wooden buttons & lace hem
			var sd_rose := Color("bd4a5e")
			var sd_hi := Color("d6697c")
			var sd_dk := Color("8a2f41")
			var sd_cream := Color("f8f1e4")
			var sd_cream_sh := Color("e2d5c1")
			var sd_wood := Color("6e422d")
			var sd_sash := Color("f5e9d6")
			for p: String in regions:
				_fill_part(img, "top", p, "bd4a5e")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "f8f1e4")
				for s in 4:
					var sdc := rect("top", "领饰", s)
					for lx in range(0, sdc.size.x, 2):
						img.set_pixel(sdc.position.x + lx, sdc.end.y - 1, sd_cream_sh)
			# Cream puffed short blouse sleeves with berry-rose elastic cuff trim
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f8f1e4")
					for s in 4:
						var srs := rect("top", p, s)
						img.fill_rect(Rect2i(srs.position.x, srs.end.y - 1, srs.size.x, 1), sd_rose)
			# Back & sides: cream blouse upper + rose pinafore straps + cream waist tie bow
			for s in [1, 2, 3]:
				var tr4 := rect("top", "衣身", s)
				img.fill_rect(tr4, sd_rose if s == 1 else sd_dk)
				img.fill_rect(Rect2i(tr4.position.x, tr4.position.y, tr4.size.x, 3), sd_cream if s == 1 else sd_cream_sh)
				if s == 1:
					img.fill_rect(Rect2i(tr4.position.x + 2, tr4.position.y, 2, 3), sd_rose)
					img.fill_rect(Rect2i(tr4.position.x + 8, tr4.position.y, 2, 3), sd_rose)
					img.fill_rect(Rect2i(tr4.position.x + 4, tr4.end.y - 2, 4, 2), sd_sash)
				img.fill_rect(Rect2i(tr4.position.x, tr4.end.y - 2, tr4.size.x, 1), sd_sash)
			# Front (12x10): cream inner blouse + twin berry pinafore straps + wooden buttons + pleated pinafore bib & cinched waist sash
			var tf4d := rect("top", "衣身", 0)
			var dx0 := tf4d.position.x
			var dy0 := tf4d.position.y
			img.fill_rect(tf4d, sd_rose)
			img.fill_rect(Rect2i(dx0, dy0, 12, 3), sd_cream)
			img.fill_rect(Rect2i(dx0 + 2, dy0, 2, 3), sd_rose)
			img.fill_rect(Rect2i(dx0 + 8, dy0, 2, 3), sd_rose)
			img.fill_rect(Rect2i(dx0 + 1, dy0 + 3, 10, 1), sd_hi)
			img.set_pixel(dx0 + 3, dy0 + 3, sd_wood)
			img.set_pixel(dx0 + 8, dy0 + 3, sd_wood)
			# Subtle linen pinafore pocket & cream waist ribbon
			img.fill_rect(Rect2i(dx0 + 4, dy0 + 5, 4, 2), sd_dk)
			img.fill_rect(Rect2i(dx0 + 4, dy0 + 5, 4, 1), sd_hi)
			img.fill_rect(Rect2i(dx0, dy0 + 8, 12, 1), sd_sash)
			img.fill_rect(Rect2i(dx0, dy0 + 9, 12, 1), sd_dk)
			# Flared pleated pinafore skirt with delicate berry pleat shading & fine scalloped lace dot trim
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "b8455a")
				for s in 4:
					var h4 := rect("top", "衣摆", s)
					img.fill_rect(h4, sd_rose if s <= 1 else sd_dk)
					for px in range(0, h4.size.x, 2):
						img.set_pixel(h4.position.x + px, h4.position.y, sd_dk)
						img.set_pixel(h4.position.x + px, h4.end.y - 1, sd_dk)
					for px2 in range(1, h4.size.x, 4):
						img.set_pixel(h4.position.x + px2, h4.end.y - 1, sd_cream)
		5:
			# 无袖背心 (vest_shirt): preppy academy sage-olive cable-knit vest with cream-and-wine cricket V-neck stripes & crisp white shirt collar
			var vs_mid := Color("698566")
			var vs_hi := Color("82a07e")
			var vs_dk := Color("4c654a")
			var vs_cream := Color("f8f3e8")
			var vs_wine := Color("9c3c4a")
			for p: String in regions:
				_fill_part(img, "top", p, "698566")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "f8f3e8")
				var vcf := rect("top", "领饰", 0)
				img.fill_rect(Rect2i(vcf.position.x + 2, vcf.end.y - 2, 2, 2), vs_wine)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "4c654a")
				for s in 4:
					var vhr := rect("top", "衣摆", s)
					img.fill_rect(Rect2i(vhr.position.x, vhr.position.y, vhr.size.x, 1), vs_cream)
					for rx in range(0, vhr.size.x, 2):
						img.set_pixel(vhr.position.x + rx, vhr.end.y - 1, vs_wine)
			for s in 4:
				var tr5 := rect("top", "衣身", s)
				img.fill_rect(tr5, vs_mid if s <= 1 else vs_dk)
				# Vertical knit ribbing + subtle diamond cable accents
				for kx in range(1, tr5.size.x, 3):
					img.fill_rect(Rect2i(tr5.position.x + kx, tr5.position.y + 1, 1, tr5.size.y - 2), vs_hi if s <= 1 else vs_mid)
				img.fill_rect(Rect2i(tr5.position.x, tr5.end.y - 2, tr5.size.x, 1), vs_cream)
				img.fill_rect(Rect2i(tr5.position.x, tr5.end.y - 1, tr5.size.x, 1), vs_wine)
			# Crisp V-neck white shirt + wine tie + cream cricket V-border on front!
			var tf5v := rect("top", "衣身", 0)
			var vx0 := tf5v.position.x
			var vy0 := tf5v.position.y
			img.fill_rect(Rect2i(vx0 + 3, vy0, 6, 2), vs_cream)
			img.fill_rect(Rect2i(vx0 + 4, vy0 + 2, 4, 1), vs_cream)
			img.fill_rect(Rect2i(vx0 + 5, vy0 + 1, 2, 2), vs_wine)
			# Crisp V-trim outline flanking the white shirt triangle
			img.set_pixel(vx0 + 2, vy0, vs_cream); img.set_pixel(vx0 + 9, vy0, vs_cream)
			img.set_pixel(vx0 + 2, vy0 + 1, vs_wine); img.set_pixel(vx0 + 9, vy0 + 1, vs_wine)
			img.set_pixel(vx0 + 3, vy0 + 2, vs_cream); img.set_pixel(vx0 + 8, vy0 + 2, vs_cream)
			img.set_pixel(vx0 + 4, vy0 + 3, vs_wine); img.set_pixel(vx0 + 7, vy0 + 3, vs_wine)
			img.set_pixel(vx0 + 5, vy0 + 4, vs_cream); img.set_pixel(vx0 + 6, vy0 + 4, vs_cream)
		6:
			# 长袖圆领衫 (top_long_tee): cozy toasted-oatmeal waffle-knit long-sleeve pullover with layered white undershirt hem & chest sprout badge
			var lt_mid := Color("c9b092")
			var lt_hi := Color("dec7aa")
			var lt_dk := Color("9f8568")
			var lt_rib := Color("826a51")
			var lt_white := Color("faf6ee")
			var lt_badge := Color("63a358")
			for p: String in regions:
				_fill_part(img, "top", p, "c9b092")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "9f8568")
				for s in 4:
					var lcr := rect("top", "领饰", s)
					img.fill_rect(Rect2i(lcr.position.x, lcr.position.y, lcr.size.x, 1), lt_white)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "faf6ee")
				for s in 4:
					var lhr := rect("top", "衣摆", s)
					img.fill_rect(Rect2i(lhr.position.x, lhr.end.y - 1, lhr.size.x, 1), Color("dfd7c8"))
			for s in 4:
				var tr6 := rect("top", "衣身", s)
				img.fill_rect(tr6, lt_mid if s <= 1 else lt_dk)
				# Soft subtle knitted vertical ribs (tactile oatmeal sweater, not harsh polka dots!)
				var knit_hi := Color("d5bfa3") if s <= 1 else lt_mid
				var knit_lo := Color("bc9f80") if s <= 1 else lt_rib
				for wx in range(1, tr6.size.x - 1, 3):
					img.fill_rect(Rect2i(tr6.position.x + wx, tr6.position.y + 1, 1, tr6.size.y - 2), knit_hi)
					if wx + 1 < tr6.size.x - 1:
						img.fill_rect(Rect2i(tr6.position.x + wx + 1, tr6.position.y + 2, 1, tr6.size.y - 3), knit_lo)
				img.fill_rect(Rect2i(tr6.position.x, tr6.position.y, tr6.size.x, 1), lt_rib)
				img.fill_rect(Rect2i(tr6.position.x, tr6.end.y - 1, tr6.size.x, 1), lt_rib)
			var tf6l := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf6l.position.x + 3, tf6l.position.y, 6, 1), lt_white)
			# Mini embroidered leaf badge on left chest
			img.set_pixel(tf6l.position.x + 8, tf6l.position.y + 3, lt_badge)
			img.set_pixel(tf6l.position.x + 9, tf6l.position.y + 2, lt_badge)
			img.set_pixel(tf6l.position.x + 9, tf6l.position.y + 3, Color("487d41"))
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "cfb799")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "9f8568")
					for s in 4:
						var scr6 := rect("top", p, s)
						img.fill_rect(Rect2i(scr6.position.x, scr6.end.y - 1, scr6.size.x, 1), lt_rib)
						for rx in range(0, scr6.size.x, 2):
							img.set_pixel(scr6.position.x + rx, scr6.end.y - 1, lt_hi)
		7:
			# 水手学院衫 (top_sailor): crisp ivory sailor blouse with marine-navy double-striped collar/cuffs & crimson knotted sailor bow scarf
			var sl_ivory := Color("f4efe4")
			var sl_sh := Color("d9deeb")
			var sl_navy := Color("2b406e")
			var sl_navy_dk := Color("1f2e52")
			var sl_red := Color("cc3e4f")
			var sl_red_dk := Color("992938")
			for p: String in regions:
				_fill_part(img, "top", p, "f4efe4")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "2b406e")
				for s in 4:
					var scr7 := rect("top", "领饰", s)
					img.fill_rect(scr7, sl_navy if s <= 1 else sl_navy_dk)
					# Iconic twin crisp white sailor collar stripes!
					if scr7.size.y >= 3:
						img.fill_rect(Rect2i(scr7.position.x, scr7.end.y - 2, scr7.size.x, 1), sl_ivory)
						img.fill_rect(Rect2i(scr7.position.x, scr7.position.y + 1, scr7.size.x, 1), sl_ivory)
			if regions.has("衣摆"):
				# 3D sculpted crimson knotted sailor ribbon bow
				_fill_part(img, "top", "衣摆", "cc3e4f")
				var bf7 := rect("top", "衣摆", 0)
				img.fill_rect(Rect2i(bf7.position.x + 2, bf7.position.y, 4, 1), sl_red_dk)
				img.fill_rect(Rect2i(bf7.position.x + 3, bf7.position.y, 2, 2), Color("e65a6a"))
			for s in 4:
				var tr7 := rect("top", "衣身", s)
				img.fill_rect(tr7, sl_ivory if s == 0 else sl_sh)
				img.fill_rect(Rect2i(tr7.position.x, tr7.end.y - 1, tr7.size.x, 1), sl_navy)
				if s == 0:
					# Sailor V-collar lapels + twin white stripes + hanging crimson ribbon tails shifted cleanly below chin!
					img.fill_rect(Rect2i(tr7.position.x + 1, tr7.position.y, 3, 3), sl_navy)
					img.fill_rect(Rect2i(tr7.position.x + 8, tr7.position.y, 3, 3), sl_navy)
					img.fill_rect(Rect2i(tr7.position.x + 2, tr7.position.y + 3, 2, 1), sl_navy)
					img.fill_rect(Rect2i(tr7.position.x + 8, tr7.position.y + 3, 2, 1), sl_navy)
					img.set_pixel(tr7.position.x + 1, tr7.position.y + 2, sl_ivory)
					img.set_pixel(tr7.position.x + 2, tr7.position.y + 2, sl_ivory)
					img.set_pixel(tr7.position.x + 9, tr7.position.y + 2, sl_ivory)
					img.set_pixel(tr7.position.x + 10, tr7.position.y + 2, sl_ivory)
					img.fill_rect(Rect2i(tr7.position.x + 4, tr7.position.y + 4, 2, 4), sl_red)
					img.fill_rect(Rect2i(tr7.position.x + 6, tr7.position.y + 4, 2, 4), sl_red_dk)
					img.set_pixel(tr7.position.x + 5, tr7.position.y + 7, sl_ivory)
					img.fill_rect(Rect2i(tr7.position.x + 1, tr7.position.y + 4, 1, 5), sl_sh)
					img.fill_rect(Rect2i(tr7.position.x + 10, tr7.position.y + 4, 1, 5), sl_sh)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "2b406e")
					for s in 4:
						var s7 := rect("top", p, s)
						img.fill_rect(Rect2i(s7.position.x, s7.position.y, s7.size.x, 1), sl_ivory)
						img.fill_rect(Rect2i(s7.position.x, s7.end.y - 1, s7.size.x, 1), sl_navy_dk)
		8:
			# 泡泡袖衬衫 (top_puff_blouse): vintage warm vanilla-cream lace blouse with dusty-rose bow, pearl buttons & pintuck pleats
			var pb_cr := Color("f3e8d5")
			var pb_sh := Color("d9c8ae")
			var pb_lace := Color("fcf8f0")
			var pb_rose := Color("c96274")
			var pb_rose_dk := Color("9a4153")
			var pb_pearl := Color("fffdf8")
			for p: String in regions:
				_fill_part(img, "top", p, "f3e8d5")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "fcf8f0")
				for s in 4:
					var lcr8 := rect("top", "领饰", s)
					for lx in range(0, lcr8.size.x, 2):
						img.set_pixel(lcr8.position.x + lx, lcr8.end.y - 1, pb_sh)
					img.fill_rect(Rect2i(lcr8.position.x, lcr8.position.y, lcr8.size.x, 1), pb_rose)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "c96274")
				var b8 := rect("top", "衣摆", 0)
				img.fill_rect(Rect2i(b8.position.x + 3, b8.position.y, 2, b8.size.y), pb_rose_dk)
				img.set_pixel(b8.position.x + 3, b8.position.y, pb_pearl)
			for s in 4:
				var tr8 := rect("top", "衣身", s)
				img.fill_rect(tr8, pb_cr if s == 0 else pb_sh)
				# Delicate vertical pintuck pleat lines & warm hem shadow
				for px in [2, 9]:
					if px < tr8.size.x:
						img.fill_rect(Rect2i(tr8.position.x + px, tr8.position.y + 1, 1, tr8.size.y - 2), pb_sh if s == 0 else Color("c7b396"))
				img.fill_rect(Rect2i(tr8.position.x, tr8.end.y - 1, tr8.size.x, 1), pb_sh)
			var tf8p := rect("top", "衣身", 0)
			# Center button placket + pearl buttons + trailing rose bow ribbons
			img.fill_rect(Rect2i(tf8p.position.x + 5, tf8p.position.y, 2, 10), pb_lace)
			img.set_pixel(tf8p.position.x + 4, tf8p.position.y + 2, pb_rose)
			img.set_pixel(tf8p.position.x + 7, tf8p.position.y + 2, pb_rose)
			for by in [4, 6, 8]:
				img.set_pixel(tf8p.position.x + 5, tf8p.position.y + by, pb_pearl)
				img.set_pixel(tf8p.position.x + 6, tf8p.position.y + by, pb_sh)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f7efe0")
					for s in 4:
						var sru8 := rect("top", p, s)
						img.fill_rect(Rect2i(sru8.position.x, sru8.end.y - 1, sru8.size.x, 1), pb_sh)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "ebdcb9")
					for s in 4:
						var src8 := rect("top", p, s)
						img.fill_rect(Rect2i(src8.position.x, src8.position.y, src8.size.x, 1), pb_rose)
						img.fill_rect(Rect2i(src8.position.x, src8.end.y - 1, src8.size.x, 1), pb_lace)
		9:
			# 宽松风衣 (top_trench): classic belted double-breasted khaki trench coat with broad lapel, inner striped knit, horn buttons & brass buckle belt
			var tc_mid := Color("c29c70")
			var tc_hi := Color("d8b68c")
			var tc_dk := Color("96724c")
			var tc_belt := Color("5e3e2c")
			var tc_brass := Color("f0cb72")
			var tc_knit := Color("f5efe3")
			var tc_stripe := Color("6e5548")
			for p: String in regions:
				_fill_part(img, "top", p, "c29c70")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "a8835b")
				for s in 4:
					var tlc := rect("top", "领饰", s)
					img.fill_rect(Rect2i(tlc.position.x, tlc.position.y, tlc.size.x, 1), tc_hi)
					img.fill_rect(Rect2i(tlc.position.x, tlc.end.y - 1, tlc.size.x, 1), tc_belt)
			for s in [1, 2, 3]:
				var tr9 := rect("top", "衣身", s)
				img.fill_rect(tr9, tc_mid if s == 1 else tc_dk)
				# Storm yoke flap & continuous belted waist around back & sides
				img.fill_rect(Rect2i(tr9.position.x, tr9.position.y, tr9.size.x, 3), tc_hi if s == 1 else tc_mid)
				img.fill_rect(Rect2i(tr9.position.x, tr9.position.y + 3, tr9.size.x, 1), tc_dk)
				img.fill_rect(Rect2i(tr9.position.x, tr9.end.y - 3, tr9.size.x, 2), tc_belt)
			var tf9 := rect("top", "衣身", 0)
			var tx0 := tf9.position.x
			var ty0 := tf9.position.y
			img.fill_rect(tf9, tc_mid)
			# Open V-front showing cozy striped cream knit turtleneck inside
			img.fill_rect(Rect2i(tx0 + 4, ty0, 4, 6), tc_knit)
			img.fill_rect(Rect2i(tx0 + 4, ty0 + 1, 4, 1), tc_stripe)
			img.fill_rect(Rect2i(tx0 + 4, ty0 + 3, 4, 1), tc_stripe)
			# Broad trench lapels + double-breasted horn buttons
			img.fill_rect(Rect2i(tx0 + 2, ty0, 2, 7), tc_hi)
			img.fill_rect(Rect2i(tx0 + 8, ty0, 2, 7), tc_hi)
			img.set_pixel(tx0 + 3, ty0 + 3, tc_belt); img.set_pixel(tx0 + 8, ty0 + 3, tc_belt)
			img.set_pixel(tx0 + 3, ty0 + 5, tc_belt); img.set_pixel(tx0 + 8, ty0 + 5, tc_belt)
			# Cinched leather waist belt + shining brass buckle!
			img.fill_rect(Rect2i(tx0, ty0 + 7, 12, 2), tc_belt)
			img.fill_rect(Rect2i(tx0 + 5, ty0 + 7, 2, 2), tc_brass)
			img.fill_rect(Rect2i(tx0 + 4, ty0 + 9, 4, 1), tc_knit)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "b59066")
				for s in 4:
					var h9 := rect("top", "衣摆", s)
					img.fill_rect(h9, tc_mid if s <= 1 else tc_dk)
					if s == 0:
						img.fill_rect(Rect2i(h9.position.x + 3, h9.position.y, 2, h9.size.y), tc_knit)
					img.fill_rect(Rect2i(h9.position.x, h9.end.y - 1, h9.size.x, 1), tc_dk)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "b59066")
					for s in 4:
						var sc9 := rect("top", p, s)
						img.fill_rect(Rect2i(sc9.position.x, sc9.position.y, sc9.size.x, 1), tc_belt)
						img.set_pixel(sc9.position.x + 1, sc9.position.y, tc_brass)
		10:
			# 挂脖露肩衫 (top_halter): coastal sky-blue smocked summer halter top with white scalloped lace trim & ruffled peplum
			var ht_mid := Color("6592c9")
			var ht_hi := Color("88b3e6")
			var ht_dk := Color("4770a6")
			var ht_lace := Color("f8f6f0")
			var ht_gold := Color("f2cf78")
			for p: String in regions:
				_fill_part(img, "top", p, "6592c9")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "4770a6")
				for s in 4:
					var hcr10 := rect("top", "领饰", s)
					img.fill_rect(Rect2i(hcr10.position.x, hcr10.position.y, hcr10.size.x, 1), ht_lace)
				var hcf10 := rect("top", "领饰", 0)
				img.set_pixel(hcf10.position.x + 2, hcf10.position.y + 1, ht_gold)
				img.set_pixel(hcf10.position.x + 3, hcf10.position.y + 1, ht_gold)
			for s in 4:
				var tr10 := rect("top", "衣身", s)
				img.fill_rect(tr10, ht_mid if s <= 1 else ht_dk)
				# White scalloped eyelet neckline shifted cleanly below chin + smocked vertical summer gathers + waist band
				for gx in range(tr10.size.x):
					img.set_pixel(tr10.position.x + gx, tr10.position.y + 1, ht_lace if (gx % 2 == 0) else ht_hi)
				img.fill_rect(Rect2i(tr10.position.x + 4, tr10.position.y + 2, 4, 1), ht_gold if s == 0 else ht_hi)
				for gx2 in range(1, tr10.size.x, 2):
					img.fill_rect(Rect2i(tr10.position.x + gx2, tr10.position.y + 3, 1, tr10.size.y - 5), ht_hi if s == 0 else ht_mid)
				img.fill_rect(Rect2i(tr10.position.x, tr10.end.y - 2, tr10.size.x, 1), ht_lace)
				img.fill_rect(Rect2i(tr10.position.x, tr10.end.y - 1, tr10.size.x, 1), ht_dk)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "709cd1")
				for s in 4:
					var h10 := rect("top", "衣摆", s)
					for lx in range(h10.size.x):
						img.set_pixel(h10.position.x + lx, h10.end.y - 1, ht_lace if (lx % 2 == 0) else ht_hi)
		11: # 星夜广袖衫（星夜猫娘：午夜星蓝束腰上衣 + 淡紫星芒领结 + 金边广袖）
			var sc_dk := Color("202348")
			var sc_hi := Color("434a84")
			var sc_gold := Color("e2c478")
			var sc_lav := Color("9a88eb")
			_fill_part(img, "top", "衣身", "2d315c")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "8f78db")
				var l11 := rect("top", "领饰", 0)
				img.fill_rect(Rect2i(l11.position.x, l11.end.y - 1, l11.size.x, 1), sc_gold)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "ece8f8")
					for s in 4:
						var sru11 := rect("top", p, s)
						img.fill_rect(Rect2i(sru11.position.x, sru11.end.y - 1, sru11.size.x, 1), sc_lav)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "2b2f58")
					for s in 4:
						var sr11 := rect("top", p, s)
						img.fill_rect(Rect2i(sr11.position.x, sr11.end.y - 1, sr11.size.x, 1), sc_gold)
						img.set_pixel(sr11.position.x + 1, sr11.position.y, sc_lav)
			for s in [1, 2, 3]:
				var tr11 := rect("top", "衣身", s)
				img.fill_rect(Rect2i(tr11.position.x, tr11.end.y - 2, tr11.size.x, 2), Color("7d6ad6"))
				img.fill_rect(Rect2i(tr11.position.x, tr11.position.y, tr11.size.x, 1), sc_hi)
			var tf3 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf3.position.x, tf3.position.y, 1, 10), sc_dk)
			img.fill_rect(Rect2i(tf3.end.x - 1, tf3.position.y, 1, 10), sc_dk)
			img.fill_rect(Rect2i(tf3.position.x + 3, tf3.position.y + 1, 6, 5), Color("f2eefc"))
			img.fill_rect(Rect2i(tf3.position.x + 4, tf3.position.y + 2, 4, 2), sc_lav)
			img.fill_rect(Rect2i(tf3.position.x + 5, tf3.position.y + 2, 2, 2), sc_gold)
			img.fill_rect(Rect2i(tf3.position.x + 1, tf3.end.y - 2, 10, 2), Color("7d6ad6"))
			img.fill_rect(Rect2i(tf3.position.x + 5, tf3.end.y - 2, 2, 2), sc_gold)
		12: # 古典披肩衫（暖阳学者：奶油褶皱衬衫 + 暖棕蕾丝披肩 + 琥珀橘领结 + 咖啡束腰）
			var sh_cr := Color("efe5d4")
			var sh_sh := Color("d4c1a5")
			var sh_esp := Color("3b2e30")
			var sh_amb := Color("dc6d34")
			var sh_gold := Color("ecc778")
			_fill_part(img, "top", "衣身", "efe5d4")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "e6d7c0")
				for s in 4:
					var l12 := rect("top", "领饰", s)
					img.fill_rect(Rect2i(l12.position.x, l12.end.y - 1, l12.size.x, 1), sh_esp)
					for lx in range(0, l12.size.x, 2):
						img.set_pixel(l12.position.x + lx, l12.end.y - 2, sh_amb)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f2e7d6")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "e3d3bc")
					for s in 4:
						var s12 := rect("top", p, s)
						img.fill_rect(Rect2i(s12.position.x, s12.end.y - 1, s12.size.x, 1), sh_esp)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "3b2e30")
				for s in 4:
					var h12 := rect("top", "衣摆", s)
					img.fill_rect(Rect2i(h12.position.x, h12.position.y, h12.size.x, 1), sh_amb)
			for s in 4:
				var tr := rect("top", "衣身", s)
				img.fill_rect(tr, sh_cr if s <= 1 else sh_sh)
				img.fill_rect(Rect2i(tr.position.x, tr.end.y - 3, tr.size.x, 3), sh_esp)
				img.fill_rect(Rect2i(tr.position.x, tr.end.y - 3, tr.size.x, 1), sh_amb)
			var tf4 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf4.position.x + 4, tf4.position.y + 2, 4, 2), sh_amb)
			img.fill_rect(Rect2i(tf4.position.x + 5, tf4.position.y + 3, 2, 4), sh_esp)
			img.set_pixel(tf4.position.x + 5, tf4.position.y + 2, sh_gold)
			img.set_pixel(tf4.position.x + 6, tf4.position.y + 2, sh_gold)
			img.set_pixel(tf4.position.x + 4, tf4.end.y - 2, sh_gold)
			img.set_pixel(tf4.position.x + 7, tf4.end.y - 2, sh_gold)
		13: # 仙女垂袖裙（白龙圣女：霜银缎面礼服 + 冰蓝竖向束腰系带 + 淡金龙纹胸饰，保留阳光下清晰赛璐珞阶梯）
			var dr_base := Color("dde3f2")
			var dr_ice := Color("aebce0")
			var dr_deep := Color("7f90c2")
			var dr_gold := Color("dec884")
			for p: String in regions:
				_fill_part(img, "top", p, "dde3f2")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "aebce0")
				for s in 4:
					var l13 := rect("top", "领饰", s)
					img.fill_rect(Rect2i(l13.position.x, l13.end.y - 1, l13.size.x, 1), dr_gold)
			for p: String in ["右袖", "左袖", "右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "d3dbf0")
					for s in 4:
						var s13 := rect("top", p, s)
						img.fill_rect(Rect2i(s13.position.x, s13.end.y - 1, s13.size.x, 1), dr_deep)
						if s13.size.y >= 2:
							img.fill_rect(Rect2i(s13.position.x, s13.end.y - 2, s13.size.x, 1), dr_gold)
			for s in 4:
				var tr13 := rect("top", "衣身", s)
				img.fill_rect(tr13, dr_base if s == 0 else dr_ice)
				img.fill_rect(Rect2i(tr13.position.x, tr13.position.y, 1, tr13.size.y), dr_ice)
				img.fill_rect(Rect2i(tr13.end.x - 1, tr13.position.y, 1, tr13.size.y), dr_ice)
				img.fill_rect(Rect2i(tr13.position.x, tr13.end.y - 2, tr13.size.x, 2), dr_deep)
				img.fill_rect(Rect2i(tr13.position.x, tr13.end.y - 2, tr13.size.x, 1), dr_gold)
			var tf5 := rect("top", "衣身", 0)
			# Ice-blue V-bodice corset + pale gold star gem & lacing visible cleanly below chin!
			img.fill_rect(Rect2i(tf5.position.x + 2, tf5.position.y + 1, 2, 7), dr_ice)
			img.fill_rect(Rect2i(tf5.position.x + 8, tf5.position.y + 1, 2, 7), dr_ice)
			img.fill_rect(Rect2i(tf5.position.x + 4, tf5.position.y + 2, 4, 6), dr_deep)
			img.fill_rect(Rect2i(tf5.position.x + 5, tf5.position.y + 2, 2, 2), dr_gold)
			img.set_pixel(tf5.position.x + 5, tf5.position.y + 5, dr_base)
			img.set_pixel(tf5.position.x + 6, tf5.position.y + 6, dr_base)
			img.fill_rect(Rect2i(tf5.position.x + 5, tf5.end.y - 2, 2, 2), dr_gold)
		14: # 国风广袖袍（星兰广袖：交领右衽汉服短衫 + 皇家靛蓝金纹滚边 + 广袖云纹）
			var or_ind := Color("434780")
			var or_dk := Color("2e3160")
			var or_gold := Color("e2c882")
			var or_mist := Color("d6d8f2")
			_fill_part(img, "top", "衣身", "eeeef8")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "42447c")
				var l14 := rect("top", "领饰", 0)
				img.fill_rect(Rect2i(l14.position.x, l14.end.y - 1, l14.size.x, 1), or_gold)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "474b85")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "393d70")
					for s in 4:
						var sr2 := rect("top", p, s)
						img.fill_rect(Rect2i(sr2.position.x, sr2.end.y - 1, sr2.size.x, 1), or_gold)
						if sr2.size.y >= 2:
							img.fill_rect(Rect2i(sr2.position.x, sr2.end.y - 2, sr2.size.x, 1), or_mist)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "41457d")
				for s in 4:
					var h14 := rect("top", "衣摆", s)
					img.fill_rect(Rect2i(h14.position.x, h14.end.y - 1, h14.size.x, 1), or_gold)
			for s in [1, 2, 3]:
				var tr2 := rect("top", "衣身", s)
				img.fill_rect(tr2, or_ind if s == 1 else or_dk)
				img.fill_rect(Rect2i(tr2.position.x, tr2.end.y - 2, tr2.size.x, 1), or_gold)
			var tf6 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf6.position.x, tf6.position.y + 1, 3, 9), or_ind)
			img.fill_rect(Rect2i(tf6.end.x - 3, tf6.position.y + 1, 3, 9), or_ind)
			# Hanfu crossed lapel lines + jade-gold chest clasp shifted below chin
			img.set_pixel(tf6.position.x + 3, tf6.position.y + 2, or_ind)
			img.set_pixel(tf6.position.x + 4, tf6.position.y + 3, or_ind)
			img.set_pixel(tf6.position.x + 5, tf6.position.y + 4, or_ind)
			img.set_pixel(tf6.position.x + 8, tf6.position.y + 2, or_ind)
			img.set_pixel(tf6.position.x + 7, tf6.position.y + 3, or_ind)
			img.fill_rect(Rect2i(tf6.position.x + 5, tf6.position.y + 2, 2, 2), or_gold)
			img.fill_rect(Rect2i(tf6.position.x + 3, tf6.end.y - 2, 6, 2), Color("7d86d4"))
			img.fill_rect(Rect2i(tf6.position.x + 5, tf6.end.y - 2, 2, 2), or_gold)
		15: # 哥特灯笼衫（夜狼学徒：墨夜哥特束腰衬衫 + 褶皱白领巾 + 灰蓝宝石领结）
			var wk_dk := Color("242736")
			var wk_mid := Color("34394d")
			var wk_sap := Color("4b6fa8")
			var wk_sh := Color("cfd5e6")
			for p: String in regions:
				_fill_part(img, "top", p, "eef0f7")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "2c3040")
				var l15 := rect("top", "领饰", 0)
				img.fill_rect(Rect2i(l15.position.x + 2, l15.position.y + 1, 2, 2), wk_sap)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "2b2f40")
					for s in 4:
						var s15 := rect("top", p, s)
						img.fill_rect(Rect2i(s15.position.x, s15.end.y - 1, s15.size.x, 1), wk_sap)
			for s in 4:
				var tr15 := rect("top", "衣身", s)
				img.fill_rect(tr15, Color("eef0f7") if s == 0 else wk_sh)
				img.fill_rect(Rect2i(tr15.position.x, tr15.end.y - 3, tr15.size.x, 3), wk_dk)
				img.fill_rect(Rect2i(tr15.position.x, tr15.end.y - 3, tr15.size.x, 1), wk_sap)
			var tf7 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf7.position.x, tf7.position.y, 2, 7), wk_mid)
			img.fill_rect(Rect2i(tf7.end.x - 2, tf7.position.y, 2, 7), wk_mid)
			img.fill_rect(Rect2i(tf7.position.x + 4, tf7.position.y + 2, 4, 2), wk_dk)
			img.fill_rect(Rect2i(tf7.position.x + 5, tf7.position.y + 2, 2, 4), wk_sap)
			img.set_pixel(tf7.position.x + 4, tf7.end.y - 2, wk_sh)
			img.set_pixel(tf7.position.x + 7, tf7.end.y - 2, wk_sh)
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
		19: # 日常打底 (base_daily): tailored oatmeal-linen crewneck short-sleeve tee with ribbed trim, chest pocket & micro-button
			var bd_mid := Color("e6d9c5")
			var bd_hi := Color("f3ead9")
			var bd_sh := Color("c8b89f")
			var bd_rib := Color("ab987d")
			var bd_btn := Color("76a868")
			_fill_part(img, "top", "衣身", "e6d9c5")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "c8b89f")
			for s in 4:
				var trd := rect("top", "衣身", s)
				img.fill_rect(trd, bd_mid if s <= 1 else bd_sh)
				img.fill_rect(Rect2i(trd.position.x, trd.position.y, trd.size.x, 1), bd_rib)
				img.fill_rect(Rect2i(trd.position.x, trd.position.y + 1, trd.size.x, 1), bd_hi if s <= 1 else bd_mid)
				# Subtle side seam & double-stitched bottom hem
				img.fill_rect(Rect2i(trd.position.x, trd.position.y + 2, 1, trd.size.y - 3), bd_sh)
				img.fill_rect(Rect2i(trd.end.x - 1, trd.position.y + 2, 1, trd.size.y - 3), bd_sh)
				img.fill_rect(Rect2i(trd.position.x, trd.end.y - 1, trd.size.x, 1), bd_rib)
			var tfd := rect("top", "衣身", 0)
			# Crisp ribbed crewneck + tailored left-chest linen pocket with miniature sprout button
			img.fill_rect(Rect2i(tfd.position.x + 3, tfd.position.y, 6, 1), Color("f7f2e8"))
			img.fill_rect(Rect2i(tfd.position.x + 7, tfd.position.y + 3, 3, 3), bd_sh)
			img.fill_rect(Rect2i(tfd.position.x + 7, tfd.position.y + 3, 3, 1), bd_rib)
			img.set_pixel(tfd.position.x + 8, tfd.position.y + 4, bd_btn)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "e3d5bf")
					for s in 4:
						var srb := rect("top", p, s)
						img.fill_rect(Rect2i(srb.position.x, srb.end.y - 1, srb.size.x, 1), bd_rib)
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
		21: # 霜蔷旗袍衫（雪白立领新中式上装 + 雾蓝中式立领盘扣 + 雾蓝短盖肩袖 + 胸前深灰银珠蝴蝶结飘带 + 露上臂竖条纹长袖套）
			var white := Color("f7f9fd")
			var white_sh := Color("d2d8ea")
			var peri := Color("8c9ece")
			var peri_dk := Color("6376ae")
			var charc := Color("2b2f42")
			var charc_dk := Color("202436")
			var stripe := Color("8d97b6")
			var pearl := Color("eef2fb")
			for p: String in regions:
				_fill_part(img, "top", p, "f7f9fd")
			# Periwinkle-blue Mandarin high collar with dark Chinese frog clasp at front center
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "8c9ece")
				for s in 4:
					var lr := rect("top", "领饰", s)
					img.fill_rect(Rect2i(lr.position.x, lr.position.y, lr.size.x, 1), peri_dk)
					img.fill_rect(Rect2i(lr.position.x, lr.end.y - 1, lr.size.x, 1), charc)
				var lf := rect("top", "领饰", 0)
				if lf.size.x >= 6 and lf.size.y >= 4:
					img.fill_rect(Rect2i(lf.position.x + 2, lf.position.y + 1, 2, 2), charc)
					img.set_pixel(lf.position.x + 1, lf.position.y + 2, charc_dk)
					img.set_pixel(lf.position.x + 4, lf.position.y + 2, charc_dk)
			# Back & sides: tailored snow-white Qipao bodice + periwinkle shoulder yoke + dark piping
			for s in [1, 2, 3]:
				var trs := rect("top", "衣身", s)
				img.fill_rect(trs, white if s == 1 else white_sh)
				img.fill_rect(Rect2i(trs.position.x, trs.position.y, trs.size.x, 2), peri)
				img.fill_rect(Rect2i(trs.position.x, trs.position.y + 2, trs.size.x, 1), charc)
				if s == 1 and trs.size.x >= 12:
					img.fill_rect(Rect2i(trs.position.x + 5, trs.position.y + 3, 2, trs.size.y - 4), white_sh)
				img.fill_rect(Rect2i(trs.position.x, trs.end.y - 1, trs.size.x, 1), white_sh)
			# Front bodice (12x10): periwinkle shoulder edges + crisp white V-lapel + dark charcoal chest bow with silver pearl & hanging tails
			var tfs := rect("top", "衣身", 0)
			var sx0 := tfs.position.x
			var sy0 := tfs.position.y
			img.fill_rect(tfs, white)
			img.fill_rect(Rect2i(sx0, sy0, 1, 10), white_sh)
			img.fill_rect(Rect2i(sx0 + 11, sy0, 1, 10), white_sh)
			# Periwinkle shoulders & Mandarin collar yoke shifted cleanly below chin overhang!
			img.fill_rect(Rect2i(sx0, sy0, 3, 3), peri)
			img.fill_rect(Rect2i(sx0 + 9, sy0, 3, 3), peri)
			img.set_pixel(sx0, sy0 + 3, charc)
			img.set_pixel(sx0 + 1, sy0 + 3, charc)
			img.set_pixel(sx0 + 10, sy0 + 3, charc)
			img.set_pixel(sx0 + 11, sy0 + 3, charc)
			img.fill_rect(Rect2i(sx0 + 3, sy0, 6, 2), peri)
			img.set_pixel(sx0 + 5, sy0 + 1, charc)
			img.set_pixel(sx0 + 6, sy0 + 1, charc)
			img.set_pixel(sx0 + 3, sy0 + 2, charc)
			img.set_pixel(sx0 + 8, sy0 + 2, charc)
			# Dark charcoal chest ribbon bow (y=3..4) + luminous silver-pearl center + twin vertical ribbon tails (y=5..7)
			img.fill_rect(Rect2i(sx0 + 3, sy0 + 3, 6, 1), charc)
			img.set_pixel(sx0 + 5, sy0 + 3, pearl)
			img.set_pixel(sx0 + 6, sy0 + 3, pearl)
			img.set_pixel(sx0 + 3, sy0 + 4, charc_dk)
			img.set_pixel(sx0 + 4, sy0 + 4, charc)
			img.set_pixel(sx0 + 5, sy0 + 4, charc_dk)
			img.set_pixel(sx0 + 6, sy0 + 4, charc_dk)
			img.set_pixel(sx0 + 7, sy0 + 4, charc)
			img.set_pixel(sx0 + 8, sy0 + 4, charc_dk)
			for ty in range(5, 8):
				var tail_c := charc if (ty < 7) else charc_dk
				img.set_pixel(sx0 + 4, sy0 + ty, tail_c)
				img.set_pixel(sx0 + 7, sy0 + ty, tail_c)
			# Subtle tailored bust shading & twin waist-knot anchor dots
			img.fill_rect(Rect2i(sx0 + 1, sy0 + 8, 10, 1), white_sh)
			img.set_pixel(sx0 + 2, sy0 + 9, charc)
			img.set_pixel(sx0 + 9, sy0 + 9, charc)
			# Short periwinkle cap shoulder sleeves with crisp dark charcoal hem trim
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "8c9ece")
					for s in 4:
						var sru := rect("top", p, s)
						img.fill_rect(Rect2i(sru.position.x, sru.end.y - 1, sru.size.x, 1), charc)
			# Detached dark charcoal vertically-pinstriped forearm warmers (with subtle silver chain dot on character's left arm!)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "2b2f42")
					for s in 4:
						var src := rect("top", p, s)
						img.fill_rect(src, charc)
						for rx in range(src.size.x):
							if rx % 2 == 1:
								img.fill_rect(Rect2i(src.position.x + rx, src.position.y, 1, src.size.y), stripe)
						if p == "左袖口" and s in [0, 2] and src.size.x >= 3:
							img.set_pixel(src.position.x + 2, src.position.y, pearl)
					img.fill_rect(rect("top", p, 4), charc_dk)
					img.fill_rect(rect("top", p, 5), charc_dk)
		22: # 旅人斗篷披肩 (top_poncho): refined oatmeal woven folk-art poncho on 12x10 衣身 UV + clean terracotta-fringed V-point drops on 衣摆
			var pn_mid := Color("d8be9c")
			var pn_hi := Color("ebd4b5")
			var pn_dk := Color("b0916d")
			var pn_rust := Color("a84e3d")
			var pn_teal := Color("426b67")
			var pn_cream := Color("f8f1e4")
			for p: String in regions:
				_fill_part(img, "top", p, "d8be9c")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "8c5439")
				for s in 4:
					var cr22 := rect("top", "领饰", s)
					img.fill_rect(Rect2i(cr22.position.x, cr22.position.y, cr22.size.x, 1), pn_hi)
					img.fill_rect(Rect2i(cr22.position.x, cr22.end.y - 1, cr22.size.x, 1), pn_rust)
			for s in 4:
				var tr22 := rect("top", "衣身", s)
				img.fill_rect(tr22, pn_mid if s <= 1 else pn_dk)
				img.fill_rect(Rect2i(tr22.position.x, tr22.position.y, tr22.size.x, 2), pn_hi if s <= 1 else pn_mid)
				# Subtle vertical weave ribs + warm woven chevron/diamond craft band
				for wx in range(1, tr22.size.x, 3):
					img.fill_rect(Rect2i(tr22.position.x + wx, tr22.position.y + 2, 1, 2), pn_hi if s <= 1 else pn_mid)
				img.fill_rect(Rect2i(tr22.position.x, tr22.position.y + 4, tr22.size.x, 1), pn_rust)
				for gx in range(tr22.size.x):
					img.set_pixel(tr22.position.x + gx, tr22.position.y + 5, pn_cream if (gx % 2 == 0) else pn_teal)
				img.fill_rect(Rect2i(tr22.position.x, tr22.position.y + 6, tr22.size.x, 1), pn_rust)
				img.fill_rect(Rect2i(tr22.position.x, tr22.end.y - 2, tr22.size.x, 1), pn_dk)
				for tx in range(tr22.size.x):
					img.set_pixel(tr22.position.x + tx, tr22.end.y - 1, pn_cream if (tx % 2 == 0) else pn_rust)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "d8be9c")
				for s in 4:
					var vp22 := rect("top", "衣摆", s)
					img.fill_rect(vp22, pn_mid if s <= 1 else pn_dk)
					for fx in range(vp22.size.x):
						img.set_pixel(vp22.position.x + fx, vp22.end.y - 1, pn_cream if (fx % 2 == 0) else pn_rust)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "d8be9c")
					for s in 4:
						var sr22 := rect("top", p, s)
						img.fill_rect(Rect2i(sr22.position.x, sr22.end.y - 1, sr22.size.x, 1), pn_rust)
		23: # 工装背带长裤 (dress_overalls): crisp cream tee + washed indigo denim bib, back pockets, brass buckles, stitching & cuffed denim legs
			var ov_tee := Color("f5efe2")
			var ov_tee_sh := Color("dfd5c3")
			var ov_denim := Color("4e6d96")
			var ov_hi := Color("6a8ab5")
			var ov_dk := Color("375073")
			var ov_brass := Color("e5bd66")
			var ov_stitch := Color("d6bd92")
			for p: String in regions:
				_fill_part(img, "top", p, "4e6d96")
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f5efe2")
					for s in 4:
						var sr23 := rect("top", p, s)
						img.fill_rect(Rect2i(sr23.position.x, sr23.end.y - 1, sr23.size.x, 1), ov_tee_sh)
			for s in 4:
				var tr23 := rect("top", "衣身", s)
				img.fill_rect(tr23, ov_tee if s <= 1 else ov_tee_sh)
				# Denim lower waist wrap around torso bottom + stitched back denim pockets!
				img.fill_rect(Rect2i(tr23.position.x, tr23.end.y - 4, tr23.size.x, 4), ov_denim if s <= 1 else ov_dk)
				img.fill_rect(Rect2i(tr23.position.x, tr23.end.y - 4, tr23.size.x, 1), ov_stitch)
				if s == 1 and tr23.size.x >= 12:
					img.fill_rect(Rect2i(tr23.position.x + 2, tr23.end.y - 3, 3, 2), ov_dk)
					img.fill_rect(Rect2i(tr23.end.x - 5, tr23.end.y - 3, 3, 2), ov_dk)
					img.set_pixel(tr23.position.x + 3, tr23.end.y - 3, ov_stitch)
					img.set_pixel(tr23.end.x - 4, tr23.end.y - 3, ov_stitch)
				elif s in [2, 3]:
					img.set_pixel(tr23.position.x + 1, tr23.end.y - 3, ov_brass)
					img.set_pixel(tr23.end.x - 2, tr23.end.y - 3, ov_brass)
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "4e6d96")
				for s in 4:
					var br23 := rect("top", "领饰", s)
					img.fill_rect(br23, ov_denim if s <= 1 else ov_dk)
					img.fill_rect(Rect2i(br23.position.x, br23.position.y, br23.size.x, 1), ov_hi)
					if s == 0 and br23.size.x >= 6 and br23.size.y >= 4:
						img.set_pixel(br23.position.x + 1, br23.position.y + 1, ov_brass)
						img.set_pixel(br23.end.x - 2, br23.position.y + 1, ov_brass)
						img.fill_rect(Rect2i(br23.position.x + 1, br23.end.y - 2, br23.size.x - 2, 1), ov_stitch)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "4e6d96")
				for s in 4:
					var hr23 := rect("top", "衣摆", s)
					img.fill_rect(hr23, ov_denim if s <= 1 else ov_dk)
					img.fill_rect(Rect2i(hr23.position.x, hr23.end.y - 1, hr23.size.x, 1), Color("8ba4c4"))
		24: # 暖绒围巾毛衣 (top_scarf_knit): cable-knit diamond cream sweater + plush burgundy plaid 3D scarf & fringed tips
			var sk_mid := Color("ede3d3")
			var sk_hi := Color("faf4e8")
			var sk_sh := Color("cfc2ae")
			var sc_red := Color("a83e48")
			var sc_hi := Color("c45460")
			var sc_dk := Color("75262e")
			var sc_plaid := Color("ebd098")
			for p: String in regions:
				_fill_part(img, "top", p, "ede3d3")
			for s in 4:
				var tr24 := rect("top", "衣身", s)
				img.fill_rect(tr24, sk_mid if s <= 1 else sk_sh)
				# Tactile vertical cable-knit sweater diamonds & ribbed hem
				for kx in range(1, tr24.size.x, 3):
					img.fill_rect(Rect2i(tr24.position.x + kx, tr24.position.y + 1, 1, tr24.size.y - 2), sk_hi if s <= 1 else sk_mid)
					if kx + 1 < tr24.size.x:
						for ky in range(2, tr24.size.y - 2, 3):
							img.set_pixel(tr24.position.x + kx + 1, tr24.position.y + ky, sk_sh)
				img.fill_rect(Rect2i(tr24.position.x, tr24.end.y - 1, tr24.size.x, 1), sk_sh)
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "a83e48")
				for s in 4:
					var sc24 := rect("top", "领饰", s)
					img.fill_rect(sc24, sc_red if s <= 1 else sc_dk)
					img.fill_rect(Rect2i(sc24.position.x, sc24.position.y, sc24.size.x, 1), sc_hi if s <= 1 else sc_red)
					for cx in range(0, sc24.size.x, 2):
						img.set_pixel(sc24.position.x + cx, sc24.position.y + 1, sc_plaid)
					img.fill_rect(Rect2i(sc24.position.x, sc24.end.y - 1, sc24.size.x, 1), sc_dk)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "a83e48")
				for s in 4:
					var st24 := rect("top", "衣摆", s)
					img.fill_rect(st24, sc_red if s <= 1 else sc_dk)
					if st24.size.x >= 4:
						img.set_pixel(st24.position.x + 2, st24.position.y, sc_hi)
						img.set_pixel(st24.position.x + 5, st24.position.y, sc_hi)
					img.fill_rect(Rect2i(st24.position.x, st24.end.y - 1, st24.size.x, 1), sc_dk)
				img.fill_rect(rect("top", "衣摆", 5), sc_plaid)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "dfd3c0")
					for s in 4:
						var cu24 := rect("top", p, s)
						img.fill_rect(Rect2i(cu24.position.x, cu24.end.y - 1, cu24.size.x, 1), sk_sh)
		25: # 敞襟和风羽织 (top_haori): crisp white juban + dark obi on 领饰 + deep indigo haori with delicate 4-petal blossom kamon on back & cream sleeve lining
			var ha_ind := Color("364a78")
			var ha_hi := Color("4f679c")
			var ha_dk := Color("253459")
			var ha_gold := Color("e6c878")
			var ha_in := Color("f6f1e8")
			var ha_sh := Color("dad2c4")
			var ha_red := Color("c44b52")
			for p: String in regions:
				_fill_part(img, "top", p, "364a78")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "f6f1e8")
				var l25 := rect("top", "领饰", 0)
				img.fill_rect(l25, ha_in)
				if l25.size.x >= 6 and l25.size.y >= 4:
					# Authentic crossed kimono juban V-collar + dark indigo obi sash at lower waist
					img.set_pixel(l25.position.x + 1, l25.position.y, ha_dk)
					img.set_pixel(l25.position.x + 2, l25.position.y + 1, ha_dk)
					img.set_pixel(l25.position.x + 4, l25.position.y, ha_dk)
					img.set_pixel(l25.position.x + 3, l25.position.y + 1, ha_dk)
					img.fill_rect(Rect2i(l25.position.x, l25.end.y - 1, l25.size.x, 1), ha_dk)
					img.set_pixel(l25.position.x + 2, l25.end.y - 1, ha_gold)
					img.set_pixel(l25.position.x + 3, l25.end.y - 1, ha_gold)
			for s in 4:
				var tr25 := rect("top", "衣身", s)
				img.fill_rect(tr25, ha_ind if s <= 1 else ha_dk)
				img.fill_rect(Rect2i(tr25.position.x, tr25.position.y, tr25.size.x, 2), ha_hi if s <= 1 else ha_ind)
				if s == 0 and tr25.size.x >= 10:
					# Dark indigo folded inner haori lapel edges framing open front
					img.fill_rect(Rect2i(tr25.position.x, tr25.position.y, 2, tr25.size.y - 2), ha_dk)
					img.fill_rect(Rect2i(tr25.end.x - 2, tr25.position.y, 2, tr25.size.y - 2), ha_dk)
				img.fill_rect(Rect2i(tr25.position.x, tr25.end.y - 2, tr25.size.x, 1), ha_gold)
				img.fill_rect(Rect2i(tr25.position.x, tr25.end.y - 1, tr25.size.x, 1), ha_dk)
				if s == 1 and tr25.size.x >= 12 and tr25.size.y >= 8:
					# Delicate circular 4-petal blossom kamon (family crest) on center back!
					var cx := tr25.position.x + 5
					var cy := tr25.position.y + 3
					img.set_pixel(cx, cy - 1, ha_gold)
					img.set_pixel(cx + 1, cy - 1, ha_gold)
					img.set_pixel(cx - 1, cy, ha_gold)
					img.set_pixel(cx + 2, cy, ha_gold)
					img.set_pixel(cx - 1, cy + 1, ha_gold)
					img.set_pixel(cx + 2, cy + 1, ha_gold)
					img.set_pixel(cx, cy + 2, ha_gold)
					img.set_pixel(cx + 1, cy + 2, ha_gold)
					img.set_pixel(cx, cy, ha_in)
					img.set_pixel(cx + 1, cy + 1, ha_in)
			if regions.has("衣摆"):
				# Crimson & gold braided haori-himo front clasp
				_fill_part(img, "top", "衣摆", "c44b52")
				var hb25 := rect("top", "衣摆", 0)
				img.fill_rect(Rect2i(hb25.position.x + 3, hb25.position.y, 2, hb25.size.y), ha_gold)
			for p: String in ["右袖", "左袖", "右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "364a78")
					for s in 4:
						var s25 := rect("top", p, s)
						img.fill_rect(Rect2i(s25.position.x, s25.end.y - 1, s25.size.x, 1), ha_gold)
					if p in ["右袖口", "左袖口"]:
						img.fill_rect(rect("top", p, 5), ha_in)
		26: # 工匠围裙衬衫 (top_apron_shirt): crisp warm-white collared shirt on 衣身 + sculpted forest-olive canvas apron bib (领饰) & pocketed lower skirt (衣摆)!
			var ap_shirt := Color("f8f3e8")
			var ap_sh := Color("dcd3c2")
			var ap_green := Color("567554")
			var ap_hi := Color("729470")
			var ap_dk := Color("3d573b")
			var ap_leather := Color("7a4c32")
			var ap_brass := Color("ebc670")
			for p: String in regions:
				_fill_part(img, "top", p, "f8f3e8")
			for s in 4:
				var tr26 := rect("top", "衣身", s)
				img.fill_rect(tr26, ap_shirt if s <= 1 else ap_sh)
				img.fill_rect(Rect2i(tr26.position.x, tr26.end.y - 1, tr26.size.x, 1), ap_sh)
				if s == 0 and tr26.size.x >= 12:
					# Clean buttoned white shirt placket & leather apron neck straps across crisp white shoulders!
					img.fill_rect(Rect2i(tr26.position.x + 5, tr26.position.y, 2, 3), ap_sh)
					img.set_pixel(tr26.position.x + 5, tr26.position.y + 1, ap_brass)
					img.fill_rect(Rect2i(tr26.position.x + 3, tr26.position.y, 1, 3), ap_leather)
					img.fill_rect(Rect2i(tr26.end.x - 4, tr26.position.y, 1, 3), ap_leather)
					img.fill_rect(Rect2i(tr26.position.x, tr26.end.y - 3, tr26.size.x, 1), ap_leather)
				else:
					# Continuous leather apron waist tie around sides & back
					img.fill_rect(Rect2i(tr26.position.x, tr26.end.y - 3, tr26.size.x, 1), ap_leather)
			if regions.has("领饰"):
				# Forest-olive canvas chest apron bib with leather strap tabs, brass rivets & top stitching
				_fill_part(img, "top", "领饰", "567554")
				for s in 4:
					var l26 := rect("top", "领饰", s)
					img.fill_rect(l26, ap_green if s <= 1 else ap_dk)
					img.fill_rect(Rect2i(l26.position.x, l26.position.y, l26.size.x, 1), ap_hi)
					img.fill_rect(Rect2i(l26.position.x, l26.end.y - 1, l26.size.x, 1), ap_dk)
					if s == 0 and l26.size.x >= 6 and l26.size.y >= 4:
						img.set_pixel(l26.position.x + 1, l26.position.y, ap_leather)
						img.set_pixel(l26.end.x - 2, l26.position.y, ap_leather)
						img.set_pixel(l26.position.x + 1, l26.position.y + 1, ap_brass)
						img.set_pixel(l26.end.x - 2, l26.position.y + 1, ap_brass)
			if regions.has("衣摆"):
				# Lower olive canvas apron skirt, front tool pocket & back waist tie bow
				_fill_part(img, "top", "衣摆", "567554")
				for s in 4:
					var ab26 := rect("top", "衣摆", s)
					img.fill_rect(ab26, ap_green if s <= 1 else ap_dk)
					img.fill_rect(Rect2i(ab26.position.x, ab26.position.y, ab26.size.x, 1), ap_hi if s <= 1 else ap_green)
					img.fill_rect(Rect2i(ab26.position.x, ab26.end.y - 1, ab26.size.x, 1), ap_dk)
					if s == 0 and ab26.size.x >= 8:
						img.set_pixel(ab26.position.x + 1, ab26.position.y, ap_brass)
						img.set_pixel(ab26.end.x - 2, ab26.position.y, ap_brass)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "efe7d8")
					for s in 4:
						var c26 := rect("top", p, s)
						img.fill_rect(Rect2i(c26.position.x, c26.end.y - 1, c26.size.x, 1), ap_sh)
		27: # 短款露腰夹克 (top_cropped_jacket): high-waisted sage-olive bomber (衣身) with cream varsity trim layered over crisp warm-white tucked crop tee (衣摆)!
			var cj_mid := Color("50664c")
			var cj_hi := Color("6c8467")
			var cj_dk := Color("374835")
			var cj_rib := Color("f0e6d2")
			var cj_zip := Color("ebc670")
			var cj_tee := Color("f8f4ec")
			var cj_tee_sh := Color("dfd8ca")
			for p: String in regions:
				_fill_part(img, "top", p, "50664c")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "374835")
				for s in 4:
					var cl27 := rect("top", "领饰", s)
					img.fill_rect(Rect2i(cl27.position.x, cl27.position.y, cl27.size.x, 1), cj_rib)
			if regions.has("衣摆"):
				# Crisp warm-white tucked inner tee creating unmistakable cropped jacket layering!
				_fill_part(img, "top", "衣摆", "f8f4ec")
				for s in 4:
					var hm27 := rect("top", "衣摆", s)
					img.fill_rect(hm27, cj_tee if s <= 1 else cj_tee_sh)
					img.fill_rect(Rect2i(hm27.position.x, hm27.end.y - 1, hm27.size.x, 1), cj_tee_sh)
			for s in 4:
				var tr27 := rect("top", "衣身", s)
				img.fill_rect(tr27, cj_mid if s <= 1 else cj_dk)
				img.fill_rect(Rect2i(tr27.position.x, tr27.position.y, tr27.size.x, 2), cj_hi if s <= 1 else cj_mid)
				# Varsity ribbed cropped bomber bottom band (cream line + dark ribbed hem)
				img.fill_rect(Rect2i(tr27.position.x, tr27.end.y - 2, tr27.size.x, 1), cj_rib)
				img.fill_rect(Rect2i(tr27.position.x, tr27.end.y - 1, tr27.size.x, 1), cj_dk)
			var tf27 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf27.position.x + 5, tf27.position.y, 2, tf27.size.y), cj_dk)
			for zy in range(1, tf27.size.y - 1, 2):
				img.set_pixel(tf27.position.x + 5, tf27.position.y + zy, cj_zip)
			img.fill_rect(Rect2i(tf27.position.x + 1, tf27.position.y + 4, 3, 2), cj_dk)
			img.fill_rect(Rect2i(tf27.position.x + 8, tf27.position.y + 4, 3, 2), cj_dk)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "374835")
					for s in 4:
						var s27 := rect("top", p, s)
						img.fill_rect(Rect2i(s27.position.x, s27.position.y, s27.size.x, 1), cj_rib)
		28: # 一字露肩荷叶衫 (top_off_shoulder): blush-petal bardot top with dainty rose ribbon bow & layered cream scalloped lace flounce
			var os_mid := Color("e8b0bd")
			var os_hi := Color("f8d0da")
			var os_dk := Color("c48495")
			var os_lace := Color("fcf7f2")
			var os_rose := Color("c45b74")
			for p: String in regions:
				_fill_part(img, "top", p, "e8b0bd")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "f8d0da")
				for s in 4:
					var rf28 := rect("top", "领饰", s)
					img.fill_rect(Rect2i(rf28.position.x, rf28.position.y, rf28.size.x, 1), os_rose)
					if rf28.size.y >= 3:
						for lx0 in range(0, rf28.size.x, 2):
							img.set_pixel(rf28.position.x + lx0, rf28.position.y + 1, os_lace)
					for lx in range(rf28.size.x):
						img.set_pixel(rf28.position.x + lx, rf28.end.y - 1, os_lace if (lx % 2 == 0) else os_dk)
				var rff28 := rect("top", "领饰", 0)
				if rff28.size.x >= 6 and rff28.size.y >= 3:
					img.fill_rect(Rect2i(rff28.position.x + 2, rff28.position.y + 1, 2, 2), os_rose)
			for s in 4:
				var tr28 := rect("top", "衣身", s)
				img.fill_rect(tr28, os_mid if s <= 1 else os_dk)
				for px in range(2, tr28.size.x - 1, 3):
					img.fill_rect(Rect2i(tr28.position.x + px, tr28.position.y + 1, 1, tr28.size.y - 2), os_hi if s <= 1 else os_mid)
				if s == 0:
					img.fill_rect(Rect2i(tr28.position.x + 4, tr28.position.y + 2, 4, 2), os_rose)
					img.set_pixel(tr28.position.x + 5, tr28.position.y + 2, os_lace)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "fcf7f2")
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f2c2cd")
					for s in 4:
						var s28 := rect("top", p, s)
						img.fill_rect(Rect2i(s28.position.x, s28.end.y - 1, s28.size.x, 1), os_lace)
		29: # 斜肩单袖披衫 (top_asymmetric): misty lavender-slate asymmetric one-shoulder drape top with luminous silver-gold trim & pleated folds
			var as_mid := Color("6a6494")
			var as_hi := Color("8b85b8")
			var as_dk := Color("4c4870")
			var as_silv := Color("dce0f4")
			var as_gold := Color("e6c880")
			for p: String in regions:
				_fill_part(img, "top", p, "6a6494")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "8b85b8")
				for s in 4:
					var cl29 := rect("top", "领饰", s)
					img.fill_rect(Rect2i(cl29.position.x, cl29.position.y, cl29.size.x, 1), as_silv)
					img.fill_rect(Rect2i(cl29.position.x, cl29.end.y - 1, cl29.size.x, 1), as_gold)
			for s in 4:
				var tr29 := rect("top", "衣身", s)
				img.fill_rect(tr29, as_mid if s <= 1 else as_dk)
				if s <= 1:
					# Diagonal pleated drape shading + luminous silver-gold sash across torso
					for di in range(8):
						var dy_d := mini(tr29.size.y - 2, di + 1)
						img.set_pixel(tr29.position.x + 1 + di, tr29.position.y + dy_d, as_silv if s == 0 else as_hi)
						if di + 2 < tr29.size.x:
							img.set_pixel(tr29.position.x + 2 + di, tr29.position.y + dy_d, as_dk)
					if s == 0:
						img.set_pixel(tr29.position.x + 8, tr29.position.y + 2, as_gold)
						img.set_pixel(tr29.position.x + 9, tr29.position.y + 2, as_gold)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "5c5684")
				for s in 4:
					var h29 := rect("top", "衣摆", s)
					img.fill_rect(Rect2i(h29.position.x, h29.position.y, h29.size.x, 1), as_hi)
					img.fill_rect(Rect2i(h29.position.x, h29.end.y - 1, h29.size.x, 1), as_gold)
			for p: String in ["左袖", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "6a6494")
					for s in 4:
						var s29 := rect("top", p, s)
						img.fill_rect(Rect2i(s29.position.x, s29.end.y - 1, s29.size.x, 1), as_silv)
		30: # 自制织纹短衫 (canvas_tee): handwoven bamboo-celadon & warm-ecru slub linen Henley tunic with walnut wooden buttons & woven split-hem trim
			var ct_mid := Color("7ba38e")
			var ct_hi := Color("97bda8")
			var ct_dk := Color("597d6a")
			var ct_ecru := Color("f3e8d3")
			var ct_ecru_sh := Color("d9cab0")
			var ct_wood := Color("744930")
			for p: String in regions:
				_fill_part(img, "top", p, "7ba38e")
			for s in 4:
				var tr30 := rect("top", "衣身", s)
				img.fill_rect(tr30, ct_mid if s <= 1 else ct_dk)
				# Tactile handwoven cross-slub texture (clean flat canvas ideal for custom prints!)
				for wy in range(1, tr30.size.y - 2, 2):
					for wx in range(1, tr30.size.x - 1, 3):
						img.set_pixel(tr30.position.x + wx, tr30.position.y + wy, ct_hi if ((wx + wy) % 2 == 0) else ct_dk)
				img.fill_rect(Rect2i(tr30.position.x, tr30.position.y, tr30.size.x, 1), ct_ecru)
				img.fill_rect(Rect2i(tr30.position.x, tr30.end.y - 2, tr30.size.x, 1), ct_ecru)
				img.fill_rect(Rect2i(tr30.position.x, tr30.end.y - 1, tr30.size.x, 1), ct_dk)
			var tf30 := rect("top", "衣身", 0)
			# Square woven ecru neckline & Henley placket framing
			img.fill_rect(Rect2i(tf30.position.x + 2, tf30.position.y, 8, 1), ct_ecru)
			img.fill_rect(Rect2i(tf30.position.x + 5, tf30.position.y + 1, 2, 4), ct_ecru)
			img.set_pixel(tf30.position.x + 5, tf30.position.y + 2, ct_wood)
			img.set_pixel(tf30.position.x + 5, tf30.position.y + 4, ct_wood)
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "f3e8d3")
				for s in 4:
					var l30 := rect("top", "领饰", s)
					img.fill_rect(l30, ct_ecru if s <= 1 else ct_ecru_sh)
					img.fill_rect(Rect2i(l30.position.x, l30.end.y - 1, l30.size.x, 1), ct_dk)
				var lf30 := rect("top", "领饰", 0)
				if lf30.size.x >= 6 and lf30.size.y >= 4:
					img.set_pixel(lf30.position.x + 2, lf30.position.y + 1, ct_wood)
					img.set_pixel(lf30.position.x + 2, lf30.position.y + 3, ct_wood)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "f3e8d3")
				for s in 4:
					var h30 := rect("top", "衣摆", s)
					img.fill_rect(h30, ct_ecru if s <= 1 else ct_ecru_sh)
					for hx in range(0, h30.size.x, 2):
						img.set_pixel(h30.position.x + hx, h30.end.y - 1, ct_dk)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "7ba38e")
					for s in 4:
						var s30 := rect("top", p, s)
						img.fill_rect(Rect2i(s30.position.x, s30.end.y - 1, s30.size.x, 1), ct_ecru)
		31: # 自制织纹卫衣 (canvas_coat): coarse-spun oat-apricot flax toggle-button open-front hooded cardigan with walnut toggles & ribbed folded cuffs
			var cc_mid := Color("dec5a4")
			var cc_hi := Color("efe0c6")
			var cc_dk := Color("b89872")
			var cc_rib := Color("947452")
			var cc_wood := Color("5d3a26")
			var cc_cord := Color("7e5b42")
			var cc_in := Color("faf4e8")
			for p: String in regions:
				_fill_part(img, "top", p, "dec5a4")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "cfb28e")
				for s in 4:
					var l31 := rect("top", "领饰", s)
					img.fill_rect(l31, cc_mid if s <= 1 else cc_dk)
					img.fill_rect(Rect2i(l31.position.x, l31.position.y, l31.size.x, 1), cc_hi)
					img.fill_rect(Rect2i(l31.position.x, l31.end.y - 1, l31.size.x, 1), cc_rib)
				var lf31 := rect("top", "领饰", 0)
				if lf31.size.x >= 4 and lf31.size.y >= 3:
					img.fill_rect(Rect2i(lf31.position.x + 1, lf31.position.y + 1, lf31.size.x - 2, lf31.size.y - 2), cc_in)
			for s in 4:
				var tr31 := rect("top", "衣身", s)
				img.fill_rect(tr31, cc_mid if s <= 1 else cc_dk)
				# Coarse handspun oat-flax weave texture + ribbed waist hem
				for wy in range(1, tr31.size.y - 2, 2):
					for wx in range(1, tr31.size.x - 1, 3):
						img.set_pixel(tr31.position.x + wx, tr31.position.y + wy, cc_hi if ((wx + wy) % 2 == 0) else cc_dk)
				img.fill_rect(Rect2i(tr31.position.x, tr31.end.y - 2, tr31.size.x, 1), cc_dk)
				img.fill_rect(Rect2i(tr31.position.x, tr31.end.y - 1, tr31.size.x, 1), cc_rib)
			var tf31 := rect("top", "衣身", 0)
			# Center toggle-button open placket with 3 walnut duffle toggles & hemp loops
			img.fill_rect(Rect2i(tf31.position.x + 5, tf31.position.y, 2, 10), cc_rib)
			for ty31 in [2, 5, 8]:
				img.fill_rect(Rect2i(tf31.position.x + 4, tf31.position.y + ty31, 4, 1), cc_cord)
				img.fill_rect(Rect2i(tf31.position.x + 5, tf31.position.y + ty31, 2, 1), cc_wood)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "d4b792")
				for s in 4:
					var h31 := rect("top", "衣摆", s)
					img.fill_rect(h31, cc_mid if s <= 1 else cc_dk)
					img.fill_rect(Rect2i(h31.position.x, h31.end.y - 1, h31.size.x, 1), cc_dk)
					if s == 0 and h31.size.x >= 6:
						img.fill_rect(Rect2i(h31.position.x + 2, h31.position.y, 4, 1), cc_hi)
						img.set_pixel(h31.position.x + 3, h31.position.y + 1, cc_wood)
						img.set_pixel(h31.position.x + 4, h31.position.y + 1, cc_wood)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "b89872")
					for s in 4:
						var s31 := rect("top", p, s)
						img.fill_rect(Rect2i(s31.position.x, s31.position.y, s31.size.x, 1), cc_hi)
						for rx in range(0, s31.size.x, 2):
							img.set_pixel(s31.position.x + rx, s31.end.y - 1, cc_wood)
		32: # 自制织纹连衣裙 (canvas_dress): madder-blush & natural ecru woven brocade square-neck long dress with sage botanical trim & cream waist sash
			var cd_mid := Color("d88a8e")
			var cd_hi := Color("ecaeb2")
			var cd_dk := Color("b06268")
			var cd_ecru := Color("f5ece0")
			var cd_ecru_sh := Color("dcd0be")
			var cd_sage := Color("6f926e")
			for p: String in regions:
				_fill_part(img, "top", p, "d88a8e")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "f5ece0")
				for s in 4:
					var l32 := rect("top", "领饰", s)
					img.fill_rect(l32, cd_ecru if s <= 1 else cd_ecru_sh)
					for lx in range(0, l32.size.x, 2):
						img.set_pixel(l32.position.x + lx, l32.end.y - 1, cd_sage)
			for s in 4:
				var tr32 := rect("top", "衣身", s)
				img.fill_rect(tr32, cd_mid if s <= 1 else cd_dk)
				# Woven linen square-neck yoke & delicate cream brocade tapestry diamonds
				img.fill_rect(Rect2i(tr32.position.x, tr32.position.y, tr32.size.x, 2), cd_ecru if s <= 1 else cd_ecru_sh)
				for bx in range(2, tr32.size.x - 1, 3):
					img.set_pixel(tr32.position.x + bx, tr32.position.y + 4, cd_ecru)
					img.set_pixel(tr32.position.x + bx, tr32.position.y + 6, cd_hi)
				img.fill_rect(Rect2i(tr32.position.x, tr32.end.y - 2, tr32.size.x, 1), cd_ecru)
				img.fill_rect(Rect2i(tr32.position.x, tr32.end.y - 1, tr32.size.x, 1), cd_dk)
			var tf32 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf32.position.x + 3, tf32.position.y + 2, 6, 1), cd_sage)
			img.set_pixel(tf32.position.x + 5, tf32.position.y + 4, cd_ecru)
			img.set_pixel(tf32.position.x + 6, tf32.position.y + 4, cd_ecru)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "d88a8e")
				for s in 4:
					var h32 := rect("top", "衣摆", s)
					img.fill_rect(h32, cd_mid if s <= 1 else cd_dk)
					for hx in range(0, h32.size.x, 3):
						img.set_pixel(h32.position.x + hx, h32.position.y, cd_dk)
					for hx2 in range(h32.size.x):
						if hx2 % 4 == 1:
							img.set_pixel(h32.position.x + hx2, h32.end.y - 1, cd_ecru)
						elif hx2 % 4 == 3:
							img.set_pixel(h32.position.x + hx2, h32.end.y - 1, cd_sage)
						else:
							img.set_pixel(h32.position.x + hx2, h32.end.y - 1, cd_dk)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f5ece0")
					for s in 4:
						var sr32 := rect("top", p, s)
						img.fill_rect(Rect2i(sr32.position.x, sr32.end.y - 1, sr32.size.x, 1), cd_mid)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "ecaeb2")
					for s in 4:
						var sc32 := rect("top", p, s)
						img.fill_rect(Rect2i(sc32.position.x, sc32.end.y - 1, sc32.size.x, 1), cd_ecru)
		33: # 四叶草学院开衫 (coat_clover): warm academy forest-sage knit V-neck cardigan with cream argyle accents, crisp shirt + crimson bow, wooden buttons & bright clover emblem
			var cl_mid := Color("547d5e")
			var cl_hi := Color("6e9c78")
			var cl_dk := Color("3b5c44")
			var cl_cream := Color("f5ecd8")
			var cl_cream_sh := Color("dfd2ba")
			var cl_red := Color("bd424e")
			var cl_wood := Color("7a4d32")
			var cl_leaf := Color("7ce064")
			for p: String in regions:
				_fill_part(img, "top", p, "547d5e")
			if regions.has("领饰"):
				_fill_part(img, "top", "领饰", "486e52")
				for s in 4:
					var l33 := rect("top", "领饰", s)
					img.fill_rect(l33, cl_dk if s > 1 else Color("486e52"))
					img.fill_rect(Rect2i(l33.position.x, l33.position.y, l33.size.x, 1), cl_cream)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "3b5c44")
				for s in 4:
					var h33 := rect("top", "衣摆", s)
					img.fill_rect(h33, cl_dk)
					img.fill_rect(Rect2i(h33.position.x, h33.position.y, h33.size.x, 1), cl_cream)
					for rx in range(0, h33.size.x, 2):
						img.set_pixel(h33.position.x + rx, h33.end.y - 1, cl_hi)
			for s in 4:
				var tr33 := rect("top", "衣身", s)
				img.fill_rect(tr33, cl_mid if s <= 1 else cl_dk)
				# Cozy knit cable ribbing & subtle cream argyle dots
				for kx in range(1, tr33.size.x, 3):
					img.fill_rect(Rect2i(tr33.position.x + kx, tr33.position.y + 1, 1, tr33.size.y - 3), cl_hi if s <= 1 else cl_mid)
				img.fill_rect(Rect2i(tr33.position.x, tr33.end.y - 2, tr33.size.x, 1), cl_cream)
				img.fill_rect(Rect2i(tr33.position.x, tr33.end.y - 1, tr33.size.x, 1), cl_dk)
			var tf33 := rect("top", "衣身", 0)
			var cx33 := tf33.position.x
			var cy33 := tf33.position.y
			# Deep V-neck inner cream academy shirt + crimson ribbon bow + wooden cardigan buttons + bright clover chest badge
			img.fill_rect(Rect2i(cx33 + 3, cy33, 6, 3), cl_cream)
			img.fill_rect(Rect2i(cx33 + 4, cy33 + 3, 4, 1), cl_cream_sh)
			img.fill_rect(Rect2i(cx33 + 4, cy33 + 1, 4, 2), cl_red)
			img.fill_rect(Rect2i(cx33 + 5, cy33 + 4, 2, 5), cl_dk)
			img.set_pixel(cx33 + 5, cy33 + 5, cl_wood)
			img.set_pixel(cx33 + 5, cy33 + 7, cl_wood)
			# Bright four-leaf clover pin on character's left chest (viewer right)
			img.set_pixel(cx33 + 8, cy33 + 4, cl_leaf)
			img.set_pixel(cx33 + 9, cy33 + 4, cl_leaf)
			img.set_pixel(cx33 + 8, cy33 + 5, cl_leaf)
			img.set_pixel(cx33 + 9, cy33 + 5, cl_cream)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "547d5e")
					for s in 4:
						var s33 := rect("top", p, s)
						img.fill_rect(Rect2i(s33.position.x, s33.position.y, s33.size.x, 1), cl_cream)
						img.fill_rect(Rect2i(s33.position.x, s33.end.y - 1, s33.size.x, 1), cl_dk)
		34: # 旅人条纹围巾猎装 (coat_asya): olive-umber safari hunting coat with belted leather waist, brass snaps & terracotta-cream striped 3D scarf
			var as_mid := Color("6e7348")
			var as_hi := Color("8a905e")
			var as_dk := Color("4e5332")
			var as_lth := Color("6b412a")
			var as_brass := Color("efc86c")
			var sc_cr := Color("f4e8d4")
			var sc_rust := Color("c45d3a")
			var sc_och := Color("e6a456")
			var sc_dk := Color("5a3428")
			for p: String in regions:
				_fill_part(img, "top", p, "6e7348")
			if regions.has("领饰"):
				# Bold cream + terracotta-rust + warm-ochre striped traveler scarf across neck ring & hanging tails!
				_fill_part(img, "top", "领饰", "c45d3a")
				for s in 4:
					var l34 := rect("top", "领饰", s)
					img.fill_rect(l34, sc_rust if s <= 1 else sc_dk)
					if l34.size.y >= 4:
						img.fill_rect(Rect2i(l34.position.x, l34.position.y, l34.size.x, 1), sc_cr)
						img.fill_rect(Rect2i(l34.position.x, l34.position.y + 1, l34.size.x, 1), sc_rust)
						img.fill_rect(Rect2i(l34.position.x, l34.position.y + 2, l34.size.x, 1), sc_och)
						img.fill_rect(Rect2i(l34.position.x, l34.position.y + 3, l34.size.x, 1), sc_cr)
					for sx_st in range(0, l34.size.x, 2):
						img.set_pixel(l34.position.x + sx_st, l34.end.y - 1, sc_dk)
				img.fill_rect(rect("top", "领饰", 4), sc_och)
				img.fill_rect(rect("top", "领饰", 5), sc_cr)
			for s in [1, 2, 3]:
				var tr34 := rect("top", "衣身", s)
				img.fill_rect(tr34, as_mid if s == 1 else as_dk)
				img.fill_rect(Rect2i(tr34.position.x, tr34.position.y, tr34.size.x, 2), as_hi if s == 1 else as_mid)
				img.fill_rect(Rect2i(tr34.position.x, tr34.end.y - 3, tr34.size.x, 2), as_lth)
			var tf34 := rect("top", "衣身", 0)
			img.fill_rect(tf34, as_mid)
			img.fill_rect(Rect2i(tf34.position.x + 5, tf34.position.y + 1, 2, 6), as_dk)
			img.set_pixel(tf34.position.x + 5, tf34.position.y + 3, as_brass)
			img.set_pixel(tf34.position.x + 5, tf34.position.y + 5, as_brass)
			img.fill_rect(Rect2i(tf34.position.x, tf34.position.y + 7, 12, 2), as_lth)
			img.fill_rect(Rect2i(tf34.position.x + 5, tf34.position.y + 7, 2, 2), as_brass)
			if regions.has("衣摆"):
				_fill_part(img, "top", "衣摆", "656a42")
				for s in 4:
					var h34 := rect("top", "衣摆", s)
					img.fill_rect(h34, as_mid if s <= 1 else as_dk)
					img.fill_rect(Rect2i(h34.position.x, h34.position.y, h34.size.x, 1), as_hi)
					img.fill_rect(Rect2i(h34.position.x, h34.end.y - 1, h34.size.x, 1), as_dk)
					if s == 0 and h34.size.x >= 6:
						img.set_pixel(h34.position.x + 3, h34.position.y, as_brass)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "5c613b")
					for s in 4:
						var s34 := rect("top", p, s)
						img.fill_rect(Rect2i(s34.position.x, s34.position.y, s34.size.x, 1), as_lth)
						img.set_pixel(s34.position.x + 1, s34.position.y, as_brass)
		35: # 烟紫围巾格纹风衣 (coat_marina): smoky lavender-slate plaid trench coat with 3D storm cape & lush smoky-plum thick scarf
			var mr_mid := Color("766885")
			var mr_hi := Color("9284a3")
			var mr_dk := Color("554965")
			var mr_pl_lt := Color("b9b4cb")
			var mr_pl_dk := Color("433752")
			var mr_belt := Color("3b3148")
			var mr_silv := Color("e2e5f2")
			var ms_mid := Color("9c668d")
			var ms_hi := Color("bc88ad")
			var ms_dk := Color("6f4265")
			var ms_fringe := Color("e0c6d9")
			for p: String in regions:
				_fill_part(img, "top", p, "766885")
			if regions.has("领饰"):
				# Lush smoky-plum scarf with subtle ribbed weave & pale lilac fringe ends
				_fill_part(img, "top", "领饰", "9c668d")
				for s in 4:
					var l35 := rect("top", "领饰", s)
					img.fill_rect(l35, ms_mid if s <= 1 else ms_dk)
					img.fill_rect(Rect2i(l35.position.x, l35.position.y, l35.size.x, 1), ms_hi if s <= 1 else ms_mid)
					for fx in range(0, l35.size.x, 2):
						img.set_pixel(l35.position.x + fx, l35.end.y - 1, ms_fringe)
				img.fill_rect(rect("top", "领饰", 5), ms_fringe)
			# Classic smoky-lavender check plaid across both torso (衣身) and storm-cape + trench skirt (衣摆)!
			for part_m: String in ["衣身", "衣摆"]:
				if not regions.has(part_m):
					continue
				for s in 4:
					var rm := rect("top", part_m, s)
					img.fill_rect(rm, mr_mid if s <= 1 else mr_dk)
					for cy in range(rm.size.y):
						for cx in range(rm.size.x):
							var hl := (cy % 3 == 1)
							var vl := (cx % 3 == 1)
							if hl and vl:
								img.set_pixel(rm.position.x + cx, rm.position.y + cy, mr_pl_dk)
							elif hl or vl:
								img.set_pixel(rm.position.x + cx, rm.position.y + cy, mr_pl_lt if ((cx + cy) % 2 == 0) else mr_pl_dk)
					img.fill_rect(Rect2i(rm.position.x, rm.end.y - 1, rm.size.x, 1), mr_pl_dk)
			for s in [1, 2, 3]:
				var tr35 := rect("top", "衣身", s)
				img.fill_rect(Rect2i(tr35.position.x, tr35.end.y - 3, tr35.size.x, 2), mr_belt)
			var tf35 := rect("top", "衣身", 0)
			img.fill_rect(Rect2i(tf35.position.x + 4, tf35.position.y, 4, 4), Color("343242"))
			img.fill_rect(Rect2i(tf35.position.x, tf35.position.y + 7, 12, 2), mr_belt)
			img.fill_rect(Rect2i(tf35.position.x + 5, tf35.position.y + 7, 2, 2), mr_silv)
			for p: String in ["右袖口", "左袖口"]:
				if regions.has(p):
					_fill_part(img, "top", p, "5e516e")
					for s in 4:
						var s35 := rect("top", p, s)
						img.fill_rect(Rect2i(s35.position.x, s35.position.y, s35.size.x, 1), mr_belt)
						img.set_pixel(s35.position.x + 1, s35.position.y, mr_silv)
		36: # 鲸浪水手女仆衫 (dress_whale): crisp white short-puff-sleeve sailor maid blouse with wide ocean-cerulean sailor shawl collar, whale-tail bow & scalloped wave peplum
			var wh_w := Color("f6f9fd")
			var wh_sh := Color("d6e2f2")
			var wh_sea := Color("3f7fd0")
			var wh_sea_hi := Color("62a4f0")
			var wh_sea_dk := Color("2b5b9c")
			var wh_aqua := Color("9ce0fa")
			var wh_gold := Color("f0ce74")
			for p: String in regions:
				_fill_part(img, "top", p, "f6f9fd")
			if regions.has("领饰"):
				# Wide ocean-cerulean sailor shawl collar & sculpted chest whale-tail bow with twin white stripes!
				_fill_part(img, "top", "领饰", "3f7fd0")
				for s in 4:
					var l36 := rect("top", "领饰", s)
					img.fill_rect(l36, wh_sea if s <= 1 else wh_sea_dk)
					if l36.size.y >= 3:
						img.fill_rect(Rect2i(l36.position.x, l36.position.y + 1, l36.size.x, 1), wh_w)
						img.fill_rect(Rect2i(l36.position.x, l36.end.y - 1, l36.size.x, 1), wh_aqua)
				var lf36 := rect("top", "领饰", 0)
				if lf36.size.x >= 6 and lf36.size.y >= 3:
					img.fill_rect(Rect2i(lf36.position.x + 2, lf36.position.y + 1, 2, 1), wh_gold)
			for s in 4:
				var tr36 := rect("top", "衣身", s)
				img.fill_rect(tr36, wh_w if s <= 1 else wh_sh)
				# Crisp cinched marine-blue sailor waistband + pleated bodice seams
				img.fill_rect(Rect2i(tr36.position.x, tr36.end.y - 2, tr36.size.x, 2), wh_sea if s <= 1 else wh_sea_dk)
				img.fill_rect(Rect2i(tr36.position.x, tr36.end.y - 2, tr36.size.x, 1), wh_aqua)
				if s == 0:
					img.fill_rect(Rect2i(tr36.position.x + 1, tr36.position.y, 2, 3), wh_sea)
					img.fill_rect(Rect2i(tr36.position.x + 9, tr36.position.y, 2, 3), wh_sea)
					img.set_pixel(tr36.position.x + 4, tr36.end.y - 1, wh_gold)
					img.set_pixel(tr36.position.x + 7, tr36.end.y - 1, wh_gold)
					for py36 in range(2, 7):
						img.set_pixel(tr36.position.x + 3, tr36.position.y + py36, wh_sh)
						img.set_pixel(tr36.position.x + 8, tr36.position.y + py36, wh_sh)
			if regions.has("衣摆"):
				# Crisp white ruffled peplum with clean ocean-cerulean hem border
				_fill_part(img, "top", "衣摆", "f6f9fd")
				for s in 4:
					var h36 := rect("top", "衣摆", s)
					img.fill_rect(h36, wh_w if s <= 1 else wh_sh)
					for hx in range(h36.size.x):
						img.set_pixel(h36.position.x + hx, h36.end.y - 1, wh_aqua if (hx % 3 == 1) else wh_sea)
			for p: String in ["右袖", "左袖"]:
				if regions.has(p):
					_fill_part(img, "top", p, "f6f9fd")
					for s in 4:
						var s36 := rect("top", p, s)
						img.fill_rect(Rect2i(s36.position.x, s36.end.y - 1, s36.size.x, 1), wh_sea_hi if s <= 1 else wh_sea)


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
			# 休闲短裤 (pants_short): washed slate-denim/linen shorts with cognac leather belt, brass buckle, pockets & rolled turn-up cuffs
			var ps_mid := Color("556d8c")
			var ps_hi := Color("718bad")
			var ps_dk := Color("3b4f6b")
			var ps_cuff := Color("8ca3bf")
			var ps_belt := Color("7c4c30")
			var ps_brass := Color("f0cb72")
			for p: String in regions:
				_fill_part(img, "bottom", p, "556d8c")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "7c4c30")
				var b1f := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(b1f.position.x + 2, b1f.position.y + 1, 2, 2), ps_brass)
			for s in 4:
				var br1 := rect("bottom", "下摆", s)
				img.fill_rect(br1, ps_mid if s <= 1 else ps_dk)
				img.fill_rect(Rect2i(br1.position.x, br1.position.y, br1.size.x, 1), ps_belt)
				if s == 0:
					img.fill_rect(Rect2i(br1.position.x + 5, br1.position.y + 1, 2, br1.size.y - 2), ps_dk)
					img.set_pixel(br1.position.x + 5, br1.position.y + 1, ps_brass)
					img.fill_rect(Rect2i(br1.position.x + 1, br1.position.y + 2, 2, 2), ps_hi)
					img.fill_rect(Rect2i(br1.end.x - 3, br1.position.y + 2, 2, 2), ps_hi)
				elif s == 1:
					img.fill_rect(Rect2i(br1.position.x + 2, br1.position.y + 2, 3, 2), ps_dk)
					img.fill_rect(Rect2i(br1.end.x - 5, br1.position.y + 2, 3, 2), ps_dk)
			for p: String in ["右裤脚", "左裤脚"]:
				if regions.has(p):
					for s in 4:
						var pr1 := rect("bottom", p, s)
						img.fill_rect(pr1, ps_mid if s <= 1 else ps_dk)
						img.fill_rect(Rect2i(pr1.position.x, pr1.end.y - 1, pr1.size.x, 1), ps_cuff)
		2:
			# 直筒长裤 (pants_long): indigo-charcoal canvas trousers with leather belt, seam highlights & rolled cream-lined ankle cuffs
			var pl_mid := Color("474861")
			var pl_hi := Color("5f6180")
			var pl_dk := Color("313245")
			var pl_belt := Color("78492e")
			var pl_brass := Color("edd080")
			var pl_cuff := Color("c9c2b8")
			for p: String in regions:
				_fill_part(img, "bottom", p, "474861")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "78492e")
				var b2f := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(b2f.position.x + 2, b2f.position.y + 1, 2, 2), pl_brass)
			for s in 4:
				var br2 := rect("bottom", "下摆", s)
				img.fill_rect(br2, pl_mid if s <= 1 else pl_dk)
				img.fill_rect(Rect2i(br2.position.x, br2.position.y, br2.size.x, 1), pl_belt)
				if s == 0:
					img.fill_rect(Rect2i(br2.position.x + 5, br2.position.y + 1, 2, br2.size.y - 1), pl_dk)
					img.set_pixel(br2.position.x + 5, br2.position.y + 1, pl_brass)
			for p: String in ["右裤脚", "左裤脚"]:
				if regions.has(p):
					for s in 4:
						var pr2 := rect("bottom", p, s)
						img.fill_rect(pr2, pl_mid if s <= 1 else pl_dk)
						if s == 0:
							img.fill_rect(Rect2i(pr2.position.x + 1, pr2.position.y, 2, pr2.size.y - 1), pl_hi)
						img.fill_rect(Rect2i(pr2.position.x, pr2.end.y - 1, pr2.size.x, 1), pl_cuff)
		3:
			# 及膝A字裙 (skirt_midi): dusty-slate wool A-line midi skirt with belted brass-buckle waist, front tortoise button placket & stitched cream border
			var sm_mid := Color("5d7388")
			var sm_hi := Color("778fa6")
			var sm_dk := Color("435568")
			var sm_belt := Color("3b4959")
			var sm_btn := Color("57382c")
			var sm_trim := Color("eae3d5")
			var sm_brass := Color("f0cb72")
			_fill_part(img, "bottom", "下摆", "5d7388")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "3b4959")
				var b3f := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(b3f.position.x + 2, b3f.position.y + 1, 2, 2), sm_brass)
			for s in 4:
				var br3 := rect("bottom", "下摆", s)
				img.fill_rect(br3, sm_mid if s <= 1 else sm_dk)
				img.fill_rect(Rect2i(br3.position.x, br3.position.y, br3.size.x, 1), sm_belt)
				for px in range(0, br3.size.x, 3):
					img.fill_rect(Rect2i(br3.position.x + px, br3.position.y + 1, 1, br3.size.y - 2), sm_dk if s <= 1 else sm_belt)
				if s == 0 and br3.size.x >= 10:
					img.fill_rect(Rect2i(br3.position.x + 5, br3.position.y + 1, 2, br3.size.y - 2), sm_hi)
					for by in range(1, br3.size.y - 1, 2):
						img.set_pixel(br3.position.x + 5, br3.position.y + by, sm_btn)
				# Stitched cream embroidered border above hem
				img.fill_rect(Rect2i(br3.position.x, br3.end.y - 2, br3.size.x, 1), sm_trim)
				img.fill_rect(Rect2i(br3.position.x, br3.end.y - 1, br3.size.x, 1), sm_dk)
		4:
			# 蓬蓬蛋糕裙 (skirt_cake): 2-tier strawberry-blush scalloped lace cake skirt with deeper rose satin ribbon waistband & bow
			var ck_rose := Color("e3a4b5")
			var ck_rose_sh := Color("cf879c")
			var ck_cream := Color("f8edf1")
			var ck_cream_sh := Color("ebd4dc")
			var ck_lace := Color("fffaf7")
			var ck_ribbon := Color("c45f7a")
			var ck_ribbon_dk := Color("944158")
			_fill_part(img, "bottom", "下摆", "e3a4b5")
			for s in 4:
				var br4 := rect("bottom", "下摆", s)
				img.fill_rect(br4, ck_rose if s <= 1 else ck_rose_sh)
				for px in range(0, br4.size.x, 3):
					img.fill_rect(Rect2i(br4.position.x + px, br4.position.y, 1, br4.size.y - 1), ck_rose_sh)
				for hx in range(br4.size.x):
					img.set_pixel(br4.position.x + hx, br4.end.y - 1, ck_lace if (hx % 2 == 0) else ck_cream)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "f8edf1")
				for s in 4:
					var or4 := rect("bottom", "外裙", s)
					img.fill_rect(or4, ck_cream if s <= 1 else ck_cream_sh)
					for px in range(0, or4.size.x, 3):
						img.fill_rect(Rect2i(or4.position.x + px, or4.position.y, 1, or4.size.y - 2), ck_cream_sh)
					img.fill_rect(Rect2i(or4.position.x, or4.end.y - 2, or4.size.x, 1), ck_ribbon)
					for hx in range(or4.size.x):
						img.set_pixel(or4.position.x + hx, or4.end.y - 1, ck_lace if (hx % 2 == 0) else ck_cream_sh)
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "c45f7a")
				var wr4 := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(wr4.position.x, wr4.end.y - 1, wr4.size.x, 1), ck_ribbon_dk)
				img.set_pixel(wr4.position.x + 2, wr4.position.y + 1, ck_lace)
				img.set_pixel(wr4.position.x + 3, wr4.position.y + 1, ck_lace)
		5:
			# 宽松阔腿裤 (pants_wide): cafe-au-lait high-waist tailored pleated wide-leg linen trousers with espresso belt & brass buckle
			var pw_mid := Color("b49a7d")
			var pw_hi := Color("ccb59a")
			var pw_dk := Color("8c7359")
			var pw_belt := Color("593b2c")
			var pw_brass := Color("f0cb72")
			for p: String in regions:
				_fill_part(img, "bottom", p, "b49a7d")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "593b2c")
				var b5f := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(b5f.position.x + 2, b5f.position.y + 1, 2, 2), pw_brass)
			for s in 4:
				var br5 := rect("bottom", "下摆", s)
				img.fill_rect(br5, pw_mid if s <= 1 else pw_dk)
				img.fill_rect(Rect2i(br5.position.x, br5.position.y, br5.size.x, 1), pw_belt)
				if s == 0:
					img.fill_rect(Rect2i(br5.position.x + 3, br5.position.y + 1, 1, br5.size.y - 1), pw_dk)
					img.fill_rect(Rect2i(br5.end.x - 4, br5.position.y + 1, 1, br5.size.y - 1), pw_dk)
			for p: String in ["右裤脚", "左裤脚"]:
				if regions.has(p):
					for s in 4:
						var pr5 := rect("bottom", p, s)
						img.fill_rect(pr5, pw_mid if s <= 1 else pw_dk)
						if s == 0:
							img.fill_rect(Rect2i(pr5.position.x + 1, pr5.position.y, 1, pr5.size.y - 1), pw_hi)
							img.fill_rect(Rect2i(pr5.position.x + 2, pr5.position.y, 1, pr5.size.y - 1), pw_dk)
						img.fill_rect(Rect2i(pr5.position.x, pr5.end.y - 1, pr5.size.x, 1), pw_dk)
		6:
			# 曳地长裙 (skirt_floor): dreamy misty-wisteria dove-blue flowing maxi skirt with indigo sash & woven ivory floral border
			var sf_mid := Color("8d9fb8")
			var sf_hi := Color("a2b3cc")
			var sf_dk := Color("7688a3")
			var sf_sash := Color("4b5c7d")
			var sf_lace := Color("f6f3ec")
			var sf_gold := Color("dec385")
			_fill_part(img, "bottom", "下摆", "8d9fb8")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "4b5c7d")
				var wr6 := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(wr6.position.x + 2, wr6.position.y + 1, 2, 2), sf_lace)
			for s in 4:
				var br6 := rect("bottom", "下摆", s)
				img.fill_rect(br6, sf_mid if s <= 1 else sf_dk)
				for px in range(0, br6.size.x, 4):
					img.fill_rect(Rect2i(br6.position.x + px, br6.position.y, 1, br6.size.y - 2), sf_dk)
				for px2 in range(2, br6.size.x, 4):
					img.fill_rect(Rect2i(br6.position.x + px2, br6.position.y + 1, 1, br6.size.y - 3), sf_hi if s <= 1 else sf_mid)
				# Woven ivory-and-gold botanical border band along the flowing hem
				for gx in range(br6.size.x):
					img.set_pixel(br6.position.x + gx, br6.end.y - 2, sf_gold if (gx % 2 == 0) else sf_sash)
					img.set_pixel(br6.position.x + gx, br6.end.y - 1, sf_lace if (gx % 2 == 1) else sf_hi)
		7: # 星夜飘带裙（星夜猫娘：淡紫褶皱星纱里裙 + 金边星芒午夜靛蓝外裙 + 紫金腰封）
			var st_in := Color("e8e4f7")
			var st_pl := Color("b6aedc")
			var st_lace := Color("887cc8")
			var st_out := Color("2a2e5c")
			var st_out_dk := Color("1e2248")
			var st_gold := Color("e2c478")
			var st_star := Color("b6a8ff")
			_fill_part(img, "bottom", "下摆", "e8e4f7")
			for s in 4:
				var br7 := rect("bottom", "下摆", s)
				img.fill_rect(br7, st_in if s <= 1 else st_pl)
				for px in range(0, br7.size.x, 3):
					img.fill_rect(Rect2i(br7.position.x + px, br7.position.y, 1, br7.size.y - 1), st_pl)
				for hx in range(br7.size.x):
					img.set_pixel(br7.position.x + hx, br7.end.y - 1, st_lace if (hx % 2 == 0) else Color("faf8ff"))
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "2a2e5c")
				for s in 4:
					var orr := rect("bottom", "外裙", s)
					img.fill_rect(orr, st_out if s <= 1 else st_out_dk)
					for px in range(0, orr.size.x, 3):
						img.fill_rect(Rect2i(orr.position.x + px, orr.position.y, 1, orr.size.y - 1), st_out_dk)
					img.fill_rect(Rect2i(orr.position.x, orr.end.y - 1, orr.size.x, 1), st_gold)
					if orr.size.x >= 6 and orr.size.y >= 4:
						img.set_pixel(orr.position.x + 2, orr.position.y + 2, st_star)
						img.set_pixel(orr.position.x + 5, orr.position.y + 3, st_gold)
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "7d6bd6")
				var w7 := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(w7.position.x + 2, w7.position.y + 1, 2, 2), st_gold)
		8: # 宫廷多层裙（暖阳学者：暖杏褶皱里裙 + 巧克力棕橘边对开外裙 + 暖橘垂坠前腰带）
			var sc_in := Color("efe2cc")
			var sc_pl := Color("cab392")
			var sc_esp := Color("382d30")
			var sc_esp_dk := Color("281f22")
			var sc_amb := Color("dc6d34")
			var sc_gold := Color("ecc87c")
			_fill_part(img, "bottom", "下摆", "efe2cc")
			for s in 4:
				var dr := rect("bottom", "下摆", s)
				img.fill_rect(dr, sc_in if s <= 1 else sc_pl)
				for px in range(0, dr.size.x, 3):
					img.fill_rect(Rect2i(dr.position.x + px, dr.position.y, 1, dr.size.y - 1), sc_pl)
				img.fill_rect(Rect2i(dr.position.x, dr.end.y - 2, dr.size.x, 1), sc_amb)
				img.fill_rect(Rect2i(dr.position.x, dr.end.y - 1, dr.size.x, 1), sc_esp)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "382d30")
				for s in 4:
					var or2 := rect("bottom", "外裙", s)
					img.fill_rect(or2, sc_esp if s <= 1 else sc_esp_dk)
					for px in range(0, or2.size.x, 3):
						img.fill_rect(Rect2i(or2.position.x + px, or2.position.y, 1, or2.size.y - 2), sc_esp_dk)
					img.fill_rect(Rect2i(or2.position.x, or2.end.y - 2, or2.size.x, 1), sc_amb)
					img.fill_rect(Rect2i(or2.position.x, or2.end.y - 1, or2.size.x, 1), sc_gold)
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "dc6d34")
				for s in 4:
					var w8 := rect("bottom", "腰饰", s)
					img.fill_rect(Rect2i(w8.position.x, w8.end.y - 1, w8.size.x, 1), sc_gold)
				var w8f := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(w8f.position.x + 2, w8f.position.y + 1, 2, 2), sc_gold)
		9: # 高开叉长裙（白龙圣女：霜银冰蓝褶皱礼裙 + 冰紫金线龙纹外摆 + 霜蓝垂坠腰带，保留清晰赛璐珞阶梯）
			var dg_in := Color("dae0f0")
			var dg_pl := Color("a8b6da")
			var dg_ice := Color("7f92c6")
			var dg_out := Color("c4cef0")
			var dg_out_dk := Color("92a3d2")
			var dg_gold := Color("dec884")
			_fill_part(img, "bottom", "下摆", "dae0f0")
			for s in 4:
				var br9 := rect("bottom", "下摆", s)
				img.fill_rect(br9, dg_in if s <= 1 else dg_pl)
				for px in range(0, br9.size.x, 3):
					img.fill_rect(Rect2i(br9.position.x + px, br9.position.y, 1, br9.size.y - 1), dg_pl)
				img.fill_rect(Rect2i(br9.position.x, br9.end.y - 2, br9.size.x, 1), dg_gold)
				img.fill_rect(Rect2i(br9.position.x, br9.end.y - 1, br9.size.x, 1), dg_ice)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "d0d8f0")
				for s in 4:
					var or9 := rect("bottom", "外裙", s)
					img.fill_rect(or9, dg_out if s <= 1 else dg_out_dk)
					img.fill_rect(Rect2i(or9.position.x, or9.position.y, 1, or9.size.y), dg_ice)
					img.fill_rect(Rect2i(or9.end.x - 1, or9.position.y, 1, or9.size.y), dg_ice)
					img.fill_rect(Rect2i(or9.position.x, or9.end.y - 2, or9.size.x, 1), dg_gold)
					img.fill_rect(Rect2i(or9.position.x, or9.end.y - 1, or9.size.x, 1), dg_ice)
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "889acc")
				for s in 4:
					var w9 := rect("bottom", "腰饰", s)
					img.fill_rect(Rect2i(w9.position.x, w9.end.y - 1, w9.size.x, 1), dg_gold)
				var w9f := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(w9f.position.x + 2, w9f.position.y + 1, 2, 2), dg_gold)
		10: # 国风百褶裙（星兰广袖：淡藤紫马面细褶里裙 + 皇家星蓝金纹对开外裙 + 兰紫玉佩垂带）
			var ld_in := Color("e2e3f6")
			var ld_pl := Color("9fa6da")
			var ld_out := Color("495096")
			var ld_out_dk := Color("343972")
			var ld_gold := Color("e2cb88")
			var ld_obi := Color("7d86d4")
			_fill_part(img, "bottom", "下摆", "e2e3f6")
			for s in 4:
				var br10 := rect("bottom", "下摆", s)
				img.fill_rect(br10, ld_in if s <= 1 else ld_pl)
				for px in range(0, br10.size.x, 2):
					img.fill_rect(Rect2i(br10.position.x + px, br10.position.y, 1, br10.size.y - 1), ld_pl)
				for gx in range(br10.size.x):
					img.set_pixel(br10.position.x + gx, br10.end.y - 2, ld_gold if (gx % 2 == 0) else ld_out)
				img.fill_rect(Rect2i(br10.position.x, br10.end.y - 1, br10.size.x, 1), ld_out)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "495096")
				for s in 4:
					var or3 := rect("bottom", "外裙", s)
					img.fill_rect(or3, ld_out if s <= 1 else ld_out_dk)
					for px in range(0, or3.size.x, 3):
						img.fill_rect(Rect2i(or3.position.x + px, or3.position.y, 1, or3.size.y - 2), ld_out_dk)
					img.fill_rect(Rect2i(or3.position.x, or3.end.y - 2, or3.size.x, 1), ld_obi)
					img.fill_rect(Rect2i(or3.position.x, or3.end.y - 1, or3.size.x, 1), ld_gold)
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "7d86d4")
				for s in 4:
					var w10 := rect("bottom", "腰饰", s)
					img.fill_rect(Rect2i(w10.position.x, w10.end.y - 1, w10.size.x, 1), ld_gold)
				var w10f := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(w10f.position.x + 2, w10f.position.y + 1, 2, 2), ld_gold)
		11: # 双层燕尾裙（夜狼学徒：银白荷叶百褶衬裙 + 墨夜炭黑蓝边双开燕尾外裙 + 灰蓝垂坠丝带）
			var md_in := Color("e8ebf4")
			var md_pl := Color("a8b0c8")
			var md_out := Color("272b3a")
			var md_out_dk := Color("1e2130")
			var md_sap := Color("4b6fa8")
			var md_lace := Color("f4f6fc")
			_fill_part(img, "bottom", "下摆", "e8ebf4")
			for s in 4:
				var dr2 := rect("bottom", "下摆", s)
				img.fill_rect(dr2, md_in if s <= 1 else md_pl)
				for px in range(0, dr2.size.x, 3):
					img.fill_rect(Rect2i(dr2.position.x + px, dr2.position.y, 1, dr2.size.y - 1), md_pl)
				for hx in range(dr2.size.x):
					img.set_pixel(dr2.position.x + hx, dr2.end.y - 1, md_out if (hx % 2 == 0) else md_sap)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "272b3a")
				for s in 4:
					var or11 := rect("bottom", "外裙", s)
					img.fill_rect(or11, md_out if s <= 1 else md_out_dk)
					for px in range(0, or11.size.x, 3):
						img.fill_rect(Rect2i(or11.position.x + px, or11.position.y, 1, or11.size.y - 2), md_out_dk)
					img.fill_rect(Rect2i(or11.position.x, or11.end.y - 2, or11.size.x, 1), md_sap)
					for hx2 in range(or11.size.x):
						img.set_pixel(or11.position.x + hx2, or11.end.y - 1, md_lace if (hx2 % 2 == 0) else md_out_dk)
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "4b6fa8")
				for s in 4:
					var w11 := rect("bottom", "腰饰", s)
					img.fill_rect(Rect2i(w11.position.x, w11.end.y - 1, w11.size.x, 1), md_lace)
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
		13: # 霜蔷开衩裙（深灰百褶短裙 + 雾蓝波浪裙边 + 纯白黑边梯形前摆 + 双珍珠流苏结与右下蓝蔷薇刺绣）
			var charc := Color("292d3e")
			var charc_dk := Color("1f2334")
			var charc_hi := Color("3b4058")
			var peri := Color("96a8dc")
			var peri_hi := Color("c2d0fa")
			var rose_dk := Color("566cb6")
			var rose_mid := Color("7c92d6")
			var rose_lt := Color("bcc8ee")
			var white := Color("f7f9fd")
			var white_sh := Color("d4dae9")
			var pearl := Color("eef2fb")
			_fill_part(img, "bottom", "下摆", "292d3e")
			for s in 4:
				var br := rect("bottom", "下摆", s)
				img.fill_rect(br, charc)
				for px in range(0, br.size.x, 2):
					img.fill_rect(Rect2i(br.position.x + px, br.position.y, 1, br.size.y - 1), charc_dk if (px % 4 == 0) else charc_hi)
				# Periwinkle-blue scalloped lower border trim along the pleated skirt hem
				if br.size.y >= 2:
					for hx in range(br.size.x):
						img.set_pixel(br.position.x + hx, br.end.y - 1, peri if (hx % 2 == 0) else peri_hi)
						if br.size.y >= 3 and hx % 2 == 1:
							img.set_pixel(br.position.x + hx, br.end.y - 2, charc_dk)
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "f7f9fd")
				for s in 4:
					var wr := rect("bottom", "腰饰", s)
					img.fill_rect(Rect2i(wr.position.x, wr.end.y - 1, wr.size.x, 1), white_sh)
					if s in [0, 1] and wr.size.x >= 6:
						img.fill_rect(Rect2i(wr.position.x, wr.position.y, 1, wr.size.y), charc)
						img.fill_rect(Rect2i(wr.end.x - 1, wr.position.y, 1, wr.size.y), charc)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "f7f9fd")
				# Front Qipao apron panel (8x6): dark vertical slit borders + twin waist pearl tassels + lower-right blue rose print!
				var af := rect("bottom", "外裙", 0)
				var ax := af.position.x
				var ay := af.position.y
				img.fill_rect(af, white)
				img.fill_rect(Rect2i(ax, ay, 1, af.size.y), charc)
				img.fill_rect(Rect2i(ax + af.size.x - 1, ay, 1, af.size.y), charc)
				img.fill_rect(Rect2i(ax + 1, ay + af.size.y - 1, af.size.x - 2, 1), white_sh)
				if af.size.x >= 8 and af.size.y >= 6:
					# Twin waist butterfly knots + silver pearl + dark hanging tassels
					img.set_pixel(ax + 1, ay, charc_dk)
					img.set_pixel(ax + 6, ay, charc_dk)
					img.set_pixel(ax + 1, ay + 1, pearl)
					img.set_pixel(ax + 6, ay + 1, pearl)
					img.set_pixel(ax + 1, ay + 2, charc)
					img.set_pixel(ax + 6, ay + 2, charc)
					# Delicate periwinkle-blue rose & stem embroidery on lower-right (viewer's right)
					img.set_pixel(ax + 5, ay + 2, rose_lt)
					img.set_pixel(ax + 4, ay + 3, rose_lt)
					img.set_pixel(ax + 5, ay + 3, rose_mid)
					img.set_pixel(ax + 4, ay + 4, rose_mid)
					img.set_pixel(ax + 5, ay + 4, rose_dk)
					img.set_pixel(ax + 6, ay + 4, rose_mid)
					img.set_pixel(ax + 4, ay + 5, rose_lt)
					img.set_pixel(ax + 5, ay + 5, peri)
				# Back Qipao split panel (8x6): clean snow-white with dark slit edges & soft periwinkle bottom trim
				var ab := rect("bottom", "外裙", 1)
				img.fill_rect(ab, white)
				img.fill_rect(Rect2i(ab.position.x, ab.position.y, 1, ab.size.y), charc)
				img.fill_rect(Rect2i(ab.end.x - 1, ab.position.y, 1, ab.size.y), charc)
				img.fill_rect(Rect2i(ab.position.x + 1, ab.end.y - 1, ab.size.x - 2, 1), peri)
				for s_side in [2, 3]:
					img.fill_rect(rect("bottom", "外裙", s_side), charc)
		14: # 束脚工装哈伦裤 (pants_cargo): olive-khaki utility joggers with belt, stitched side cargo pockets & snug ribbed ankle cuffs
			var cg_mid := Color("5e6e54")
			var cg_hi := Color("788a6c")
			var cg_dk := Color("44523c")
			var cg_belt := Color("563a2c")
			var cg_brass := Color("ebc670")
			for p: String in regions:
				_fill_part(img, "bottom", p, "5e6e54")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "563a2c")
				var w14 := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(w14.position.x + 2, w14.position.y + 1, 2, 2), cg_brass)
			if regions.has("外裙"):
				# Sculpted thigh cargo pockets with stitched flap shadow & brass snap
				_fill_part(img, "bottom", "外裙", "4e5e45")
				for s in 4:
					var pk14 := rect("bottom", "外裙", s)
					img.fill_rect(Rect2i(pk14.position.x, pk14.position.y, pk14.size.x, 1), cg_hi)
					img.fill_rect(Rect2i(pk14.position.x, pk14.position.y + 1, pk14.size.x, 1), cg_dk)
					img.fill_rect(Rect2i(pk14.position.x, pk14.end.y - 1, pk14.size.x, 1), cg_dk)
					if pk14.size.x >= 4:
						img.set_pixel(pk14.position.x + pk14.size.x / 2, pk14.position.y + 2, cg_brass)
			for p: String in ["右裤脚", "左裤脚"]:
				if regions.has(p):
					for s in 4:
						var pr14 := rect("bottom", p, s)
						img.fill_rect(pr14, cg_mid if s <= 1 else cg_dk)
						if s == 0:
							img.fill_rect(Rect2i(pr14.position.x + 1, pr14.position.y, 1, pr14.size.y - 1), cg_hi)
						img.fill_rect(Rect2i(pr14.position.x, pr14.end.y - 1, pr14.size.x, 1), cg_belt)
		15: # 微喇喇叭长裤 (pants_flare): vintage washed indigo flare jeans with cognac belt, faded thigh/calf whiskering & golden stitched bell cuffs
			var fl_mid := Color("4c6b94")
			var fl_hi := Color("7496c2")
			var fl_dk := Color("344d6e")
			var fl_belt := Color("7a4b30")
			var fl_stitch := Color("e2c48c")
			for p: String in regions:
				_fill_part(img, "bottom", p, "4c6b94")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "7a4b30")
				var w15 := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(w15.position.x + 2, w15.position.y + 1, 2, 2), fl_stitch)
			for p: String in ["右裤脚", "左裤脚"]:
				if regions.has(p):
					for s in 4:
						var pr15 := rect("bottom", p, s)
						img.fill_rect(pr15, fl_mid if s <= 1 else fl_dk)
						if s == 0:
							img.fill_rect(Rect2i(pr15.position.x + 1, pr15.position.y, 2, pr15.size.y), fl_hi)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "5374a0")
				for s in 4:
					var b15 := rect("bottom", "外裙", s)
					img.fill_rect(b15, fl_mid if s <= 1 else fl_dk)
					if s == 0:
						img.fill_rect(Rect2i(b15.position.x + 2, b15.position.y, 3, b15.size.y - 1), fl_hi)
					img.fill_rect(Rect2i(b15.position.x, b15.end.y - 1, b15.size.x, 1), fl_stitch)
		16: # 蓬蓬南瓜灯笼短裤 (pants_pumpkin): warm cinnamon-apricot pleated pumpkin bloomers with ivory scalloped lace leg cuffs & berry-plum ribbon tie
			var pk_mid := Color("cf7e56")
			var pk_hi := Color("e89c74")
			var pk_sh := Color("a65a38")
			var pk_lace := Color("fbf5ec")
			var pk_bow := Color("6e3444")
			for p: String in regions:
				_fill_part(img, "bottom", p, "cf7e56")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "6e3444")
				var w16 := rect("bottom", "腰饰", 0)
				img.set_pixel(w16.position.x + 2, w16.position.y + 1, pk_lace)
				img.set_pixel(w16.position.x + 3, w16.position.y + 1, pk_lace)
			for s in 4:
				var h16 := rect("bottom", "下摆", s)
				img.fill_rect(h16, pk_mid if s <= 1 else pk_sh)
				for px in range(0, h16.size.x, 3):
					img.fill_rect(Rect2i(h16.position.x + px, h16.position.y, 1, h16.size.y), pk_sh)
				for px2 in range(1, h16.size.x, 3):
					img.fill_rect(Rect2i(h16.position.x + px2, h16.position.y, 1, h16.size.y), pk_hi if s <= 1 else pk_mid)
			for p: String in ["右裤脚", "左裤脚"]:
				if regions.has(p):
					for s in 4:
						var pr16 := rect("bottom", p, s)
						img.fill_rect(pr16, pk_mid if s <= 1 else pk_sh)
						img.fill_rect(Rect2i(pr16.position.x + 1, pr16.position.y, 1, pr16.size.y), pk_hi)
						img.fill_rect(Rect2i(pr16.position.x + 2, pr16.position.y, 1, pr16.size.y), pk_sh)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "fbf5ec")
				for s in 4:
					var cf16 := rect("bottom", "外裙", s)
					for lx in range(cf16.size.x):
						img.set_pixel(cf16.position.x + lx, cf16.end.y - 1, pk_sh if (lx % 2 == 0) else pk_lace)
		17: # 不对称斜片裙裤 (pants_skort): deep navy tailored shorts + slate-blue tartan wrap overskirt with twin gold kilt buckles
			var sk_in := Color("2f384e")
			var sk_mid := Color("485570")
			var sk_dk := Color("333e54")
			var sk_pl := Color("889cc0")
			var sk_gold := Color("ecc878")
			for p: String in regions:
				_fill_part(img, "bottom", p, "2f384e")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "252c3e")
				var w17 := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(w17.position.x + 4, w17.position.y + 1, 2, 2), sk_gold)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "485570")
				for s in 4:
					var o17 := rect("bottom", "外裙", s)
					img.fill_rect(o17, sk_mid if s <= 1 else sk_dk)
					for px in range(0, o17.size.x, 3):
						img.fill_rect(Rect2i(o17.position.x + px, o17.position.y, 1, o17.size.y - 1), sk_pl)
					if o17.size.y >= 4:
						img.fill_rect(Rect2i(o17.position.x, o17.position.y + 3, o17.size.x, 1), sk_pl)
					if s == 0 and o17.size.x >= 6:
						img.set_pixel(o17.position.x + 1, o17.position.y + 1, sk_gold)
						img.set_pixel(o17.position.x + 1, o17.position.y + 3, sk_gold)
					img.fill_rect(Rect2i(o17.position.x, o17.end.y - 1, o17.size.x, 1), sk_gold)
		18: # 鱼尾修身长裙 (skirt_mermaid): peacock-teal slim column skirt with pearl sash & gilded godet-pleated mermaid flounce
			var mr_mid := Color("3c6e78")
			var mr_hi := Color("5e98a4")
			var mr_dk := Color("264b54")
			var mr_pearl := Color("eef2fa")
			var mr_gold := Color("e6cb86")
			_fill_part(img, "bottom", "下摆", "3c6e78")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "eef2fa")
				var w18 := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(w18.position.x + 2, w18.position.y + 1, 2, 2), mr_gold)
			for s in 4:
				var b18 := rect("bottom", "下摆", s)
				img.fill_rect(b18, mr_mid if s <= 1 else mr_dk)
				if s == 0:
					img.fill_rect(Rect2i(b18.position.x + 4, b18.position.y + 1, 4, b18.size.y - 2), mr_hi)
				img.fill_rect(Rect2i(b18.position.x, b18.end.y - 1, b18.size.x, 1), mr_gold)
			if regions.has("外裙"):
				_fill_part(img, "bottom", "外裙", "497d87")
				for s in 4:
					var o18 := rect("bottom", "外裙", s)
					img.fill_rect(o18, mr_hi if s <= 1 else mr_mid)
					for px in range(0, o18.size.x, 2):
						img.fill_rect(Rect2i(o18.position.x + px, o18.position.y, 1, o18.size.y - 2), mr_dk)
					img.fill_rect(Rect2i(o18.position.x, o18.end.y - 2, o18.size.x, 1), mr_gold)
					for gx in range(o18.size.x):
						img.set_pixel(o18.position.x + gx, o18.end.y - 1, mr_pearl if (gx % 2 == 0) else mr_dk)
		19: # 前短后长燕尾裙 (skirt_highlow): rose-burgundy theatrical high-low skirt with ivory ruffled underskirt edge & champagne corset sash
			var hl_mid := Color("9c3c52")
			var hl_hi := Color("c25e74")
			var hl_dk := Color("6c2234")
			var hl_ivory := Color("f7efe6")
			var hl_gold := Color("e6c880")
			_fill_part(img, "bottom", "下摆", "9c3c52")
			if regions.has("腰饰"):
				_fill_part(img, "bottom", "腰饰", "e6c880")
				var w19 := rect("bottom", "腰饰", 0)
				img.fill_rect(Rect2i(w19.position.x, w19.end.y - 1, w19.size.x, 1), hl_dk)
			for part_h: String in ["下摆", "外裙"]:
				if not regions.has(part_h):
					continue
				_fill_part(img, "bottom", part_h, "9c3c52")
				for s in 4:
					var r19 := rect("bottom", part_h, s)
					img.fill_rect(r19, hl_mid if s <= 1 else hl_dk)
					for px in range(0, r19.size.x, 3):
						img.fill_rect(Rect2i(r19.position.x + px, r19.position.y, 1, r19.size.y - 2), hl_hi if s == 0 else hl_dk)
					img.fill_rect(Rect2i(r19.position.x, r19.end.y - 2, r19.size.x, 1), hl_gold)
					for lx in range(r19.size.x):
						img.set_pixel(r19.position.x + lx, r19.end.y - 1, hl_ivory if (lx % 2 == 0) else hl_dk)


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
			# 帆布鞋 (shoes_canvas): sea-breeze teal-navy canvas sneakers with white laces, cream rubber toe-cap, dark foxing sole & striped ankle socks
			var cv_upper := Color("3b687d")
			var cv_hi := Color("55869c")
			var cv_sole := Color("f7f3ea")
			var cv_fox := Color("354352")
			var cv_sock := Color("f5efe4")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "3b687d")
					for s in 4:
						var sr1 := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr1.position.x, sr1.end.y - 1, sr1.size.x, 1), cv_sole)
						if sr1.size.y >= 2:
							img.fill_rect(Rect2i(sr1.position.x, sr1.end.y - 2, sr1.size.x, 1), cv_fox)
						if s == 0 and sr1.size.x >= 3 and sr1.size.y >= 3:
							img.set_pixel(sr1.position.x + 1, sr1.position.y, cv_sole)
							img.set_pixel(sr1.position.x + 1, sr1.position.y + 1, cv_hi)
							img.fill_rect(Rect2i(sr1.position.x, sr1.end.y - 2, sr1.size.x, 2), cv_sole)
							img.set_pixel(sr1.position.x + 1, sr1.end.y - 2, cv_fox)
					var top1 := rect("shoes", p, 4)
					if top1.size.x >= 3 and top1.size.y >= 3:
						img.set_pixel(top1.position.x + 1, top1.position.y + 1, cv_sole)
						img.fill_rect(Rect2i(top1.position.x, top1.end.y - 1, top1.size.x, 1), cv_sole)
					img.fill_rect(rect("shoes", p, 5), cv_fox)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f5efe4")
					for s in 4:
						var kr1 := rect("shoes", p, s)
						img.fill_rect(Rect2i(kr1.position.x, kr1.position.y, kr1.size.x, 1), cv_upper)
						if kr1.size.y >= 2:
							img.fill_rect(Rect2i(kr1.position.x, kr1.position.y + 1, kr1.size.x, 1), cv_sock)
		2:
			# 凉鞋 (shoes_sandals): coastal braided leather sandals with cork footbed, tan straps & brass ankle buckle (real skin shows between straps!)
			var sd_strap := Color("a66039")
			var sd_hi := Color("c78055")
			var sd_cork := Color("593a2b")
			var sd_buckle := Color("f0cb72")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "a66039")
					for s in 4:
						var sr2 := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr2.position.x, sr2.end.y - 1, sr2.size.x, 1), sd_cork)
						if s == 0 and sr2.size.x >= 3:
							img.set_pixel(sr2.position.x + 1, sr2.position.y + 1, sd_hi)
					img.fill_rect(rect("shoes", p, 5), sd_cork)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "8f4f2d")
					for s in [2, 3]:
						var kr2 := rect("shoes", p, s)
						if kr2.size.x >= 2 and kr2.size.y >= 2:
							img.set_pixel(kr2.position.x + 1, kr2.position.y + 1, sd_buckle)
		3:
			for p: String in ["右鞋", "左鞋"]:
				_fill_part(img, "shoes", p, "3b3c66")
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f4f3f8")
		4:
			# 中筒靴 (shoes_mid_boots): rich chestnut leather mid-calf riding boots with dark lugged sole, ankle strap & brass buckle
			var mb_hi := Color("8c5944")
			var mb_sole := Color("36221e")
			var mb_strap := Color("452b24")
			var mb_brass := Color("f0cb72")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "684132")
					for s in 4:
						var sr4 := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr4.position.x, sr4.end.y - 1, sr4.size.x, 1), mb_sole)
						img.fill_rect(Rect2i(sr4.position.x, sr4.position.y, sr4.size.x, 1), mb_strap)
						if s == 0 and sr4.size.x >= 3:
							img.set_pixel(sr4.position.x + 1, sr4.position.y + 1, mb_hi)
							img.set_pixel(sr4.position.x + 2, sr4.position.y, mb_brass)
					img.fill_rect(rect("shoes", p, 5), mb_sole)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "744a3a")
					for s in 4:
						var kr4 := rect("shoes", p, s)
						img.fill_rect(Rect2i(kr4.position.x, kr4.position.y, kr4.size.x, 1), mb_strap)
						if s == 0 and kr4.size.x >= 3 and kr4.size.y >= 3:
							img.set_pixel(kr4.position.x + 1, kr4.position.y + 1, mb_hi)
							img.set_pixel(kr4.position.x + 1, kr4.position.y + 2, mb_hi)
		5:
			# 过膝长袜 (shoes_knee_socks): glossy mahogany academy penny loafers + navy-charcoal ribbed knee-high socks with twin cream stripes
			var ks_hi := Color("7d4b42")
			var ks_sole := Color("332120")
			var ks_penny := Color("e5d5be")
			var ks_stripe := Color("f5efe3")
			var ks_rib := Color("282d40")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "5a3530")
					for s in 4:
						var sr5 := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr5.position.x, sr5.end.y - 1, sr5.size.x, 1), ks_sole)
						if s == 0 and sr5.size.x >= 3:
							img.set_pixel(sr5.position.x + 1, sr5.position.y, ks_penny)
							img.set_pixel(sr5.position.x + 1, sr5.position.y + 1, ks_hi)
					img.fill_rect(rect("shoes", p, 5), ks_sole)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "33394f")
					for s in 4:
						var kr5 := rect("shoes", p, s)
						if kr5.size.y >= 3:
							img.fill_rect(Rect2i(kr5.position.x, kr5.position.y, kr5.size.x, 1), ks_stripe)
							img.fill_rect(Rect2i(kr5.position.x, kr5.position.y + 1, kr5.size.x, 1), ks_rib)
							img.fill_rect(Rect2i(kr5.position.x, kr5.position.y + 2, kr5.size.x, 1), ks_stripe)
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
		11: # 条纹袜白短靴（纯白黑系带蝴蝶结马丁短靴 + 深灰银竖条纹过膝袜与外侧黑结珍珠流苏）
			var boot_w := Color("f6f8fd")
			var boot_sh := Color("d6dceb")
			var sole_lav := Color("919ab8")
			var sole_dk := Color("6e7694")
			var lace_dk := Color("282c3e")
			var lace_mid := Color("3e445c")
			var sock_dk := Color("2c3042")
			var sock_top := Color("202436")
			var stripe_s := Color("8d97b6")
			var pearl_s := Color("eef2fb")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f6f8fd")
					for s in 4:
						var sr := rect("shoes", p, s)
						img.fill_rect(sr, boot_w if s == 0 else boot_sh)
						img.fill_rect(Rect2i(sr.position.x, sr.end.y - 1, sr.size.x, 1), sole_lav)
						if s == 0 and sr.size.x >= 3 and sr.size.y >= 4:
							# Dark charcoal bow across boot top tongue + crisp vertical dark shoelaces
							img.set_pixel(sr.position.x, sr.position.y, lace_mid)
							img.set_pixel(sr.position.x + 1, sr.position.y, lace_dk)
							img.set_pixel(sr.position.x + 2, sr.position.y, lace_mid)
							img.set_pixel(sr.position.x + 1, sr.position.y + 1, lace_dk)
							img.set_pixel(sr.position.x + 1, sr.position.y + 2, lace_mid)
						else:
							img.fill_rect(Rect2i(sr.position.x, sr.position.y, sr.size.x, 1), sole_lav)
					img.fill_rect(rect("shoes", p, 4), sole_lav)
					img.fill_rect(rect("shoes", p, 5), sole_dk)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "2c3042")
					for s in 4:
						var kr := rect("shoes", p, s)
						img.fill_rect(kr, sock_dk)
						if kr.size.x >= 3:
							img.fill_rect(Rect2i(kr.position.x + 1, kr.position.y, 1, kr.size.y), stripe_s)
						img.fill_rect(Rect2i(kr.position.x, kr.position.y, kr.size.x, 1), sock_top)
						if s == 0 and kr.size.y >= 3:
							var outer_x := kr.position.x if p == "右袜" else (kr.end.x - 1)
							img.set_pixel(outer_x, kr.position.y + 1, pearl_s)
		12: # 双齿日式木屐 (shoes_geta): paulownia woodgrain deck, dark lacquered tooth base, crimson hanao strap & crisp white tabi socks
			var gt_wood := Color("d6ac78")
			var gt_hi := Color("e8c494")
			var gt_dk := Color("8c643c")
			var gt_base := Color("593d28")
			var gt_red := Color("c44248")
			var gt_white := Color("f6f4ee")
			var gt_sh := Color("dad6cc")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "d6ac78")
					for s in 4:
						var sr12 := rect("shoes", p, s)
						img.fill_rect(sr12, gt_wood if s <= 1 else gt_dk)
						img.fill_rect(Rect2i(sr12.position.x, sr12.position.y, sr12.size.x, 1), gt_red)
						if sr12.size.y >= 3:
							img.set_pixel(sr12.position.x + 1, sr12.position.y + 1, gt_hi)
						img.fill_rect(Rect2i(sr12.position.x, sr12.end.y - 1, sr12.size.x, 1), gt_base)
					img.fill_rect(rect("shoes", p, 4), gt_red)
					img.fill_rect(rect("shoes", p, 5), gt_base)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f6f4ee")
					for s in 4:
						var kr12 := rect("shoes", p, s)
						img.fill_rect(Rect2i(kr12.position.x, kr12.position.y, kr12.size.x, 1), gt_sh)
		13: # 厚毛领雪地靴 (shoes_snow_boots): caramel suede snow boots with lugged sole, side wooden toggle & fluffy cream shearling fur cuff
			var sb_suede := Color("b88254")
			var sb_hi := Color("d49f70")
			var sb_sole := Color("54382c")
			var sb_fur := Color("f8f1e4")
			var sb_fur_sh := Color("dfd3c0")
			var sb_btn := Color("7d4e32")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "b88254")
					for s in 4:
						var sr13 := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr13.position.x, sr13.end.y - 1, sr13.size.x, 1), sb_sole)
						if s == 0 and sr13.size.x >= 3:
							img.set_pixel(sr13.position.x + 1, sr13.position.y + 1, sb_hi)
						elif s in [2, 3] and sr13.size.x >= 2:
							img.set_pixel(sr13.position.x + 1, sr13.position.y + 1, sb_btn)
					img.fill_rect(rect("shoes", p, 5), sb_sole)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "f8f1e4")
					for s in 4:
						var kr13 := rect("shoes", p, s)
						for fx in range(0, kr13.size.x, 2):
							img.set_pixel(kr13.position.x + fx, kr13.end.y - 1, sb_fur_sh)
							img.set_pixel(kr13.position.x + fx, kr13.position.y, sb_fur)
		14: # 毛绒露跟室内拖 (shoes_slippers): cozy peach-blush plush bear-ear slippers with stitched muzzle accent & cream fleece ears
			var sl_pink := Color("e8a4b0")
			var sl_hi := Color("f8c6d0")
			var sl_sole := Color("967664")
			var sl_cream := Color("faf2e8")
			var sl_nose := Color("784c52")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "e8a4b0")
					for s in 4:
						var sr14 := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr14.position.x, sr14.end.y - 1, sr14.size.x, 1), sl_sole)
						if s == 0 and sr14.size.x >= 3 and sr14.size.y >= 3:
							img.set_pixel(sr14.position.x + 1, sr14.position.y + 1, sl_cream)
							img.set_pixel(sr14.position.x + 1, sr14.position.y + 2, sl_nose)
						elif s == 4:
							img.fill_rect(Rect2i(sr14.position.x, sr14.position.y, sr14.size.x, 1), sl_hi)
					img.fill_rect(rect("shoes", p, 5), sl_sole)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "faf2e8")
					var ef14 := rect("shoes", p, 0)
					if ef14.size.x >= 3 and ef14.size.y >= 3:
						img.set_pixel(ef14.position.x + 1, ef14.position.y + 1, sl_pink)
					img.fill_rect(rect("shoes", p, 4), sl_cream)
		15: # 小腿镂空绑带鞋 (shoes_lace_sandals): caramel leather strapped gladiator/ballet sandals with gleaming gold ankle-tie studs
			var ls_lth := Color("9c5c3a")
			var ls_hi := Color("bd7850")
			var ls_dk := Color("693a24")
			var ls_gold := Color("f0ce74")
			for p: String in ["右鞋", "左鞋"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "9c5c3a")
					for s in 4:
						var sr15 := rect("shoes", p, s)
						img.fill_rect(Rect2i(sr15.position.x, sr15.end.y - 1, sr15.size.x, 1), ls_dk)
						if s == 0 and sr15.size.x >= 3:
							img.set_pixel(sr15.position.x + 1, sr15.position.y + 1, ls_hi)
					img.fill_rect(rect("shoes", p, 5), ls_dk)
			for p: String in ["右袜", "左袜"]:
				if regions.has(p):
					_fill_part(img, "shoes", p, "9c5c3a")
					for s in 4:
						var kr15 := rect("shoes", p, s)
						if s in [0, 2, 3] and kr15.size.x >= 3:
							img.set_pixel(kr15.position.x + 1, kr15.position.y + 1, ls_gold)
						img.fill_rect(Rect2i(kr15.position.x, kr15.end.y - 1, kr15.size.x, 1), ls_dk)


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
		5: # 后腰蝴蝶结 (back_bow): pleated lavender-cream satin wings, indigo-piped tails & golden knot
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "ede9f8")
				for s in 4:
					var bw := rect("back", "主体", s)
					img.fill_rect(Rect2i(bw.position.x, bw.position.y, bw.size.x, 1), Color("fbfaff"))
					img.fill_rect(Rect2i(bw.position.x, bw.end.y - 1, bw.size.x, 1), Color("8890cc"))
			if regions.has("副翼"):
				_fill_part(img, "back", "副翼", "6b74b8")
				for s in 4:
					var bt := rect("back", "副翼", s)
					img.fill_rect(Rect2i(bt.position.x, bt.end.y - 1, bt.size.x, 1), Color("e5cf8e"))
			if regions.has("饰结"):
				_fill_part(img, "back", "饰结", "dec27c")
		6: # 轻盈短披风 (back_cape): deep berry-crimson traveller cape with vertical drape folds, gold clasp & woven gold hem border
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "9e404e")
				for s in 4:
					var cp := rect("back", "主体", s)
					for px in range(0, cp.size.x, 3):
						img.fill_rect(Rect2i(cp.position.x + px, cp.position.y, 1, cp.size.y - 2), Color("752b37"))
					img.fill_rect(Rect2i(cp.position.x, cp.end.y - 2, cp.size.x, 1), Color("e3c57b"))
					img.fill_rect(Rect2i(cp.position.x, cp.end.y - 1, cp.size.x, 1), Color("692631"))
			if regions.has("饰结"):
				_fill_part(img, "back", "饰结", "d8ba78")
				var cl6 := rect("back", "饰结", 0)
				img.fill_rect(Rect2i(cl6.position.x, cl6.end.y - 1, cl6.size.x, 1), Color("8a3442"))
		7: # 双肩小书包 (back_backpack): saddle-leather satchel backpack with twin dark straps, brass buckles & stitched pocket
			var bp_dk := Color("693f28")
			var bp_hi := Color("c99268")
			var bp_brass := Color("f0cb72")
			var bp_stitch := Color("e8d2b0")
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "9d6542")
				for s in 4:
					var bpr := rect("back", "主体", s)
					img.fill_rect(Rect2i(bpr.position.x, bpr.end.y - 1, bpr.size.x, 1), bp_dk)
					if s == 1 and bpr.size.x >= 10:
						# Twin vertical leather straps with brass buckles on backpack face!
						img.fill_rect(Rect2i(bpr.position.x + 2, bpr.position.y, 2, bpr.size.y), bp_dk)
						img.fill_rect(Rect2i(bpr.end.x - 4, bpr.position.y, 2, bpr.size.y), bp_dk)
						img.set_pixel(bpr.position.x + 2, bpr.position.y + 4, bp_brass)
						img.set_pixel(bpr.end.x - 4, bpr.position.y + 4, bp_brass)
			if regions.has("副翼"):
				_fill_part(img, "back", "副翼", "b67c54")
				for s in 4:
					var bfp := rect("back", "副翼", s)
					img.fill_rect(Rect2i(bfp.position.x, bfp.position.y, bfp.size.x, 1), bp_hi)
					img.fill_rect(Rect2i(bfp.position.x, bfp.end.y - 1, bfp.size.x, 1), bp_dk)
					for sx in range(1, bfp.size.x - 1, 2):
						img.set_pixel(bfp.position.x + sx, bfp.end.y - 2, bp_stitch)
			if regions.has("饰结"):
				_fill_part(img, "back", "饰结", "70442c")
				var bks := rect("back", "饰结", 1)
				img.fill_rect(Rect2i(bks.position.x + 1, bks.position.y + 1, maxi(1, bks.size.x - 2), maxi(1, bks.size.y - 2)), bp_brass)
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
		9: # 复古斜挎邮差包 (back_satchel): stitched saddle-leather crossbody messenger bag with flap & twin brass-buckled postman straps
			var st_mid := Color("965c3a")
			var st_flap := Color("b8784e")
			var st_dk := Color("633a24")
			var st_brass := Color("f2cb6e")
			var st_stitch := Color("edd7b6")
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "965c3a")
				for s in 4:
					var mr9 := rect("back", "主体", s)
					img.fill_rect(Rect2i(mr9.position.x, mr9.end.y - 1, mr9.size.x, 1), st_dk)
			if regions.has("副翼"):
				_fill_part(img, "back", "副翼", "b8784e")
				for s in 4:
					var fr9 := rect("back", "副翼", s)
					img.fill_rect(Rect2i(fr9.position.x, fr9.position.y, fr9.size.x, 1), Color("cc8c62"))
					img.fill_rect(Rect2i(fr9.position.x, fr9.end.y - 1, fr9.size.x, 1), st_dk)
					for sx in range(1, fr9.size.x - 1, 2):
						img.set_pixel(fr9.position.x + sx, fr9.end.y - 2, st_stitch)
			if regions.has("饰结"):
				_fill_part(img, "back", "饰结", "75462b")
				for s in 4:
					var sr9 := rect("back", "饰结", s)
					if sr9.size.x >= 3 and sr9.size.y >= 4:
						img.fill_rect(Rect2i(sr9.position.x + 1, sr9.position.y + 3, maxi(1, sr9.size.x - 2), 2), st_brass)
		10: # 童话人偶大发条 (back_windup_key): gleaming antique brass doll wind-up key with bright gold bevels & engraved shadow
			var wk_gold := Color("e4b85a")
			var wk_hi := Color("fce49e")
			var wk_dk := Color("a2782e")
			for part_k: String in ["主体", "副翼", "尾身", "饰结"]:
				if not regions.has(part_k):
					continue
				_fill_part(img, "back", part_k, "e4b85a" if part_k != "饰结" else "c4943c")
				for s in 4:
					var kr11 := rect("back", part_k, s)
					img.fill_rect(Rect2i(kr11.position.x, kr11.position.y, kr11.size.x, 1), wk_hi)
					img.fill_rect(Rect2i(kr11.position.x, kr11.end.y - 1, kr11.size.x, 1), wk_dk)
		11: # 旅人斜背木吉他 (back_guitar): warm spruce acoustic guitar with ivory rosette, soundhole, silver frets & ivory tuning pegs
			var gt_spruce := Color("d69b5e")
			var gt_hi := Color("eab980")
			var gt_rose := Color("563428")
			var gt_hole := Color("332422")
			var gt_cream := Color("f6ede0")
			var gt_silv := Color("dce0ea")
			if regions.has("主体"):
				_fill_part(img, "back", "主体", "d69b5e")
				for s in [0, 1]:
					var gr12 := rect("back", "主体", s)
					img.fill_rect(Rect2i(gr12.position.x, gr12.position.y, gr12.size.x, 1), gt_cream)
					img.fill_rect(Rect2i(gr12.position.x, gr12.end.y - 1, gr12.size.x, 1), gt_cream)
					if gr12.size.x >= 10 and gr12.size.y >= 6:
						# Guitar rosette ring + soundhole + rosewood bridge
						img.fill_rect(Rect2i(gr12.position.x + 3, gr12.position.y + 1, 6, 4), gt_cream)
						img.fill_rect(Rect2i(gr12.position.x + 4, gr12.position.y + 1, 4, 3), gt_hole)
						img.fill_rect(Rect2i(gr12.position.x + 3, gr12.position.y + 5, 6, 1), gt_rose)
			if regions.has("副翼"):
				_fill_part(img, "back", "副翼", "de9f62")
				for s in 4:
					var gu12 := rect("back", "副翼", s)
					img.fill_rect(Rect2i(gu12.position.x, gu12.position.y, gu12.size.x, 1), gt_hi)
			if regions.has("尾身"):
				_fill_part(img, "back", "尾身", "563428")
				for s in [0, 1]:
					var nk12 := rect("back", "尾身", s)
					for fy in range(1, nk12.size.y, 2):
						img.fill_rect(Rect2i(nk12.position.x + 1, nk12.position.y + fy, maxi(1, nk12.size.x - 2), 1), gt_silv)
			if regions.has("尾尖"):
				_fill_part(img, "back", "尾尖", "6e4434")
			if regions.has("饰结"):
				_fill_part(img, "back", "饰结", "7d4c34")
				for s in [0, 1]:
					var pg12 := rect("back", "饰结", s)
					img.fill_rect(Rect2i(pg12.position.x, pg12.position.y, 1, pg12.size.y), gt_cream)
					img.fill_rect(Rect2i(pg12.end.x - 1, pg12.position.y, 1, pg12.size.y), gt_cream)
		12: # 圆球毛绒小兔尾 (back_bunny_tail): soft snow-white fluffy cottontail puff with gentle warm-lilac cloud shading
			var bt_wh := Color("faf6f0")
			var bt_mid := Color("efe8e4")
			var bt_sh := Color("d4ccdc")
			for part_b: String in ["尾身", "尾尖"]:
				if not regions.has(part_b):
					continue
				_fill_part(img, "back", part_b, "f6f2ec")
				for s in 4:
					var tr13 := rect("back", part_b, s)
					img.fill_rect(tr13, bt_wh if s <= 1 else bt_mid)
					img.fill_rect(Rect2i(tr13.position.x, tr13.end.y - 1, tr13.size.x, 1), bt_sh)
					for fx in range(0, tr13.size.x, 2):
						img.set_pixel(tr13.position.x + fx, tr13.position.y, bt_wh)


static func _clean_dye_hex(dye_hex: String) -> String:
	var clean := dye_hex.strip_edges().trim_prefix("#").to_lower()
	if clean.length() == 6 and clean.is_valid_hex_number(false):
		return clean
	return ""


static func _hat_dye_parts(style: int) -> Array[String]:
	match style:
		3:
			return ["帽身", "帽檐", "帽带", "饰件"]
		7, 15, 16:
			return ["帽身", "帽檐", "帽顶", "眼罩"]
		19:
			return ["帽身", "帽檐", "帽顶", "帽带"]
		20:
			return ["帽身", "帽檐"]
		21:
			return ["帽身", "帽顶", "猫耳"]
		22:
			return ["猫耳", "饰件"]
		23:
			return ["帽檐", "帽身", "帽顶", "帽钮"]
		24:
			return ["帽顶", "饰件"]
		25:
			return ["帽身", "帽檐", "帽顶", "帽带", "帽钮"]
		_:
			return ["帽身", "帽檐", "帽顶", "猫耳", "眼罩", "饰件", "角饰", "帽带"]


static func _non_dyeable_rects(layer: String, style: int) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	if layer == "top" and style == 0:
		# Preserve neckline & midriff skin-peek rectangles on Maimai/school open jacket!
		var tf := rect("top", "衣身", 0)
		out.append(Rect2i(tf.position.x + 3, tf.position.y, 6, 1))
		out.append(Rect2i(tf.position.x + 3, tf.position.y + 6, 6, 4))
	elif layer == "top" and style == 23:
		# Preserve crisp white cotton tee sleeves & upper tee torso when dyeing denim overalls!
		for sl_p: String in ["右袖", "左袖"]:
			for s in 6:
				out.append(rect("top", sl_p, s))
		for s_tee in 4:
			var r_tee := rect("top", "衣身", s_tee)
			out.append(Rect2i(r_tee.position.x, r_tee.position.y, r_tee.size.x, maxi(1, r_tee.size.y - 4)))
		out.append(rect("top", "衣身", 4))
	elif layer == "top" and style == 26:
		# Preserve crisp warm-white shirt torso & sleeves when dyeing the forest-olive artisan apron!
		for sl_p2: String in ["衣身", "右袖", "左袖", "右袖口", "左袖口"]:
			for s in 6:
				out.append(rect("top", sl_p2, s))
	elif layer == "top" and style == 27:
		# Preserve crisp warm-white tucked inner tee when dyeing cropped bomber jacket!
		for s in 6:
			out.append(rect("top", "衣摆", s))
	elif layer == "shoes" and style in [0, 6, 9, 12, 13]:
		# Preserve crisp white socks / tabi / cream shearling fur cuff while dyeing shoes cleanly!
		for sock_p: String in ["右袜", "左袜"]:
			for s in 6:
				out.append(rect("shoes", sock_p, s))
	return out


static func _paint_hat_style(img: Image, style: int, regions: Dictionary, dye_hex: String = "") -> void:
	var is_dyed := not dye_hex.is_empty()
	match style:
		2: # 鸭舌帽 (cap_casual): front embroidered cream patch, panel seams & cream visor piping
			if regions.has("帽身"):
				var cf := rect("hat", "帽身", 0)
				var base_c := img.get_pixelv(cf.position)
				var seam_c := Atlas.sanitize_non_black(base_c.darkened(0.22))
				var patch_c := Color("f6efe0")
				var leaf_c := Color("76b865")
				for s in 4:
					var cr := rect("hat", "帽身", s)
					img.fill_rect(Rect2i(cr.position.x + cr.size.x / 2, cr.position.y, 1, cr.size.y), seam_c)
					img.fill_rect(Rect2i(cr.position.x, cr.end.y - 1, cr.size.x, 1), seam_c)
				img.fill_rect(Rect2i(cf.position.x + 6, cf.position.y + 1, 4, 2), patch_c)
				img.set_pixel(cf.position.x + 7, cf.position.y + 1, leaf_c)
				img.set_pixel(cf.position.x + 8, cf.position.y + 2, leaf_c)
			if regions.has("帽檐"):
				var bf := rect("hat", "帽檐", 0)
				var base_b := img.get_pixelv(bf.position)
				img.fill_rect(Rect2i(bf.position.x, bf.end.y - 1, bf.size.x, 1), Color("efe5d1"))
				var bt := rect("hat", "帽檐", 4)
				img.fill_rect(Rect2i(bt.position.x, bt.end.y - 2, bt.size.x, 1), Atlas.sanitize_non_black(base_b.darkened(0.18)))
		3: # 草帽 (hat_straw): woven crosshatch straw texture & shaded ribbon bow band derived from base color
			for part_n: String in ["帽身", "帽檐"]:
				if not regions.has(part_n):
					continue
				var b_st := img.get_pixelv(rect("hat", part_n, 0).position)
				var st_hi := Atlas.sanitize_non_black(b_st.lightened(0.14)) if is_dyed else Color("fae4b0")
				var st_dk := Atlas.sanitize_non_black(b_st.darkened(0.18)) if is_dyed else Color("c29356")
				for s in 5:
					var sr := rect("hat", part_n, s)
					for y in range(sr.size.y):
						for x in range(sr.size.x):
							if (x + y) % 3 == 0:
								img.set_pixel(sr.position.x + x, sr.position.y + y, st_dk)
							elif (x + y) % 3 == 1 and s == 4:
								img.set_pixel(sr.position.x + x, sr.position.y + y, st_hi)
			if regions.has("帽带"):
				var b_band := img.get_pixelv(rect("hat", "帽带", 0).position)
				var band_trim := Atlas.sanitize_non_black(b_band.lightened(0.28)) if is_dyed else Color("f5ead6")
				for s in 4:
					var br := rect("hat", "帽带", s)
					if is_dyed:
						img.fill_rect(br, Atlas.sanitize_non_black(b_band.darkened(0.24)))
					img.fill_rect(Rect2i(br.position.x, br.end.y - 1, br.size.x, 1), band_trim)
			if regions.has("饰件"):
				var bow_r := rect("hat", "饰件", 2)
				var b_bow := img.get_pixelv(bow_r.position)
				var bow_trim := Atlas.sanitize_non_black(b_bow.lightened(0.28)) if is_dyed else Color("f5ead6")
				if is_dyed:
					img.fill_rect(bow_r, Atlas.sanitize_non_black(b_bow.darkened(0.24)))
				img.fill_rect(Rect2i(bow_r.position.x, bow_r.position.y + 1, bow_r.size.x, 1), bow_trim)
		5: # 蝴蝶结发箍 (band_lace): velvet band with ivory lace scallop dots & shaded satin rose bow + pearl knot
			if regions.has("角饰"):
				var b_h5 := img.get_pixelv(rect("hat", "角饰", 0).position)
				var dot_c5 := Atlas.sanitize_non_black(b_h5.lightened(0.32)) if is_dyed else Color("f8f2e8")
				for s in 4:
					var hr := rect("hat", "角饰", s)
					for hx in range(0, hr.size.x, 2):
						img.set_pixel(hr.position.x + hx, hr.position.y, dot_c5)
			if regions.has("眼罩"):
				var bf5 := rect("hat", "眼罩", 0)
				var bc5 := img.get_pixelv(bf5.position)
				img.fill_rect(Rect2i(bf5.position.x, bf5.position.y, bf5.size.x, 1), Atlas.sanitize_non_black(bc5.lightened(0.18)))
				img.fill_rect(Rect2i(bf5.position.x, bf5.end.y - 1, bf5.size.x, 1), Atlas.sanitize_non_black(bc5.darkened(0.22)))
			if regions.has("饰件"):
				var kf5 := rect("hat", "饰件", 0)
				var k_b5 := img.get_pixelv(kf5.position)
				img.fill_rect(Rect2i(kf5.position.x + 1, kf5.position.y + 1, 2, 2), Atlas.sanitize_non_black(k_b5.lightened(0.32)) if is_dyed else Color("fffaf0"))
		6: # 针织毛线帽 (hat_beanie): cozy vertical cable-knit ribs, folded striped cuff & fluffy cream pom-pom
			var c6 := Color("c75b58")
			if regions.has("帽身"):
				var cf6 := rect("hat", "帽身", 0)
				c6 = img.get_pixelv(cf6.position)
				var c6_hi := Atlas.sanitize_non_black(c6.lightened(0.16))
				var c6_dk := Atlas.sanitize_non_black(c6.darkened(0.20))
				for s in 4:
					var cr6 := rect("hat", "帽身", s)
					for kx in range(0, cr6.size.x, 2):
						img.fill_rect(Rect2i(cr6.position.x + kx, cr6.position.y, 1, cr6.size.y), c6_dk)
					for kx2 in range(1, cr6.size.x, 4):
						img.fill_rect(Rect2i(cr6.position.x + kx2, cr6.position.y, 1, cr6.size.y), c6_hi)
			if regions.has("帽檐"):
				var cuff_bg := Atlas.sanitize_non_black(c6.lightened(0.30)) if is_dyed else Color("f0e5d3")
				var cuff_rib := Atlas.sanitize_non_black(c6.darkened(0.08)) if is_dyed else Color("c75b58")
				var cuff_bot := Atlas.sanitize_non_black(c6.lightened(0.14)) if is_dyed else Color("d4c4ac")
				for s in 4:
					var br6 := rect("hat", "帽檐", s)
					img.fill_rect(br6, cuff_bg)
					for kx in range(0, br6.size.x, 2):
						img.set_pixel(br6.position.x + kx, br6.position.y, cuff_rib)
						img.set_pixel(br6.position.x + kx, br6.end.y - 1, cuff_bot)
		17:
			# Scalloped lace ruffles on headband & crown puffs + subtle whale-fin ventral grooves + bow highlight
			for part_n: String in ["帽带", "角饰"]:
				if regions.has(part_n):
					var base_l17 := img.get_pixelv(rect("hat", part_n, 0).position)
					var lace_sh := Atlas.sanitize_non_black(base_l17.darkened(0.18)) if is_dyed else Color("ccd7ec")
					for s in 4:
						var hr := rect("hat", part_n, s)
						for hx in range(0, hr.size.x, 2):
							img.set_pixel(hr.position.x + hx, hr.end.y - 1, lace_sh)
			if regions.has("猫耳"):
				var base_m17 := img.get_pixelv(rect("hat", "猫耳", 0).position)
				var fin_hi := Atlas.sanitize_non_black(base_m17.lightened(0.18)) if is_dyed else Color("4966a6")
				for s in [0, 1, 4]:
					var mr := rect("hat", "猫耳", s)
					img.fill_rect(Rect2i(mr.position.x, mr.position.y, mr.size.x, 1), fin_hi)
			if regions.has("内耳"):
				var fin_rib := Color("b0c4e2")
				for s in [0, 1, 5]:
					var ir := rect("hat", "内耳", s)
					for ix in range(0, ir.size.x, 2):
						img.set_pixel(ir.position.x + ix, ir.end.y - 1, fin_rib)
			if regions.has("饰件"):
				var br := rect("hat", "饰件", 0)
				var base_b17 := img.get_pixelv(br.position)
				var bow_hi := Atlas.sanitize_non_black(base_b17.lightened(0.24)) if is_dyed else Color("9ae0ff")
				img.fill_rect(Rect2i(br.position.x, br.position.y, br.size.x, 1), bow_hi)
		18:
			# Layered rose petals, blossom core, ribbon sheen, and alternating pearl beads derived from base color when dyed!
			if regions.has("饰件"):
				var base_r18 := img.get_pixelv(rect("hat", "饰件", 0).position)
				var rose_dk := Atlas.sanitize_non_black(base_r18.darkened(0.24)) if is_dyed else Color("5369b0")
				var rose_hi := Atlas.sanitize_non_black(base_r18.lightened(0.24)) if is_dyed else Color("c6d4fa")
				for s in [0, 1, 4]:
					var rr := rect("hat", "饰件", s)
					img.fill_rect(Rect2i(rr.position.x, rr.position.y, rr.size.x, 1), rose_hi)
					img.fill_rect(Rect2i(rr.position.x, rr.end.y - 1, rr.size.x, 1), rose_dk)
					if rr.size.x >= 4 and rr.size.y >= 4:
						img.set_pixel(rr.position.x + 1, rr.position.y + 1, rose_dk)
						img.set_pixel(rr.position.x + 2, rr.position.y + 1, rose_hi)
						img.set_pixel(rr.position.x + 1, rr.position.y + 2, rose_hi)
						img.set_pixel(rr.position.x + 2, rr.position.y + 2, rose_dk)
			if regions.has("眼罩"):
				var base_p18 := img.get_pixelv(rect("hat", "眼罩", 0).position)
				var pink_dk := Atlas.sanitize_non_black(base_p18.darkened(0.22)) if is_dyed else Color("d47f9e")
				var pink_hi := Atlas.sanitize_non_black(base_p18.lightened(0.26)) if is_dyed else Color("fde6f0")
				for s in [0, 1, 4]:
					var pr := rect("hat", "眼罩", s)
					img.fill_rect(Rect2i(pr.position.x, pr.position.y, pr.size.x, 1), pink_hi)
					if pr.size.x >= 4 and pr.size.y >= 3:
						img.fill_rect(Rect2i(pr.position.x + 2, pr.position.y + 1, 2, 2), pink_dk)
			if regions.has("角饰"):
				var base_t18 := img.get_pixelv(rect("hat", "角饰", 0).position)
				var rib_hi := Atlas.sanitize_non_black(base_t18.lightened(0.20)) if is_dyed else Color("4b526e")
				for s in [0, 1]:
					var tr := rect("hat", "角饰", s)
					img.fill_rect(Rect2i(tr.position.x + 1, tr.position.y, 1, tr.size.y), rib_hi)
			if regions.has("帽带"):
				var base_d18 := img.get_pixelv(rect("hat", "帽带", 0).position)
				var pearl_sh := Atlas.sanitize_non_black(base_d18.darkened(0.22)) if is_dyed else Color("9aa6c8")
				for s in 4:
					var dr := rect("hat", "帽带", s)
					for py in range(dr.size.y):
						if py % 2 == 1:
							img.fill_rect(Rect2i(dr.position.x, dr.position.y + py, dr.size.x, 1), pearl_sh)
		19: # 垂檐纯棉渔夫帽 (hat_bucket): stitched brim topstitching, embroidered crown leaf patch & contrast forest hatband
			if regions.has("帽身"):
				var cf19 := rect("hat", "帽身", 0)
				var base19 := img.get_pixelv(cf19.position)
				var seam19 := Atlas.sanitize_non_black(base19.darkened(0.16))
				for s in 4:
					var cr19 := rect("hat", "帽身", s)
					img.fill_rect(Rect2i(cr19.position.x + cr19.size.x / 2, cr19.position.y, 1, cr19.size.y), seam19)
				if cf19.size.x >= 12 and cf19.size.y >= 4:
					img.fill_rect(Rect2i(cf19.position.x + 6, cf19.position.y + 1, 4, 2), Color("f7f1e4"))
					img.set_pixel(cf19.position.x + 7, cf19.position.y + 1, Color("568c52"))
					img.set_pixel(cf19.position.x + 8, cf19.position.y + 2, Color("3f6e42"))
			if regions.has("帽檐"):
				var b19 := img.get_pixelv(rect("hat", "帽檐", 0).position)
				var st19 := Atlas.sanitize_non_black(b19.darkened(0.20))
				for s in 5:
					var br19 := rect("hat", "帽檐", s)
					img.fill_rect(Rect2i(br19.position.x, br19.end.y - 1, br19.size.x, 1), st19)
			if regions.has("帽带"):
				var hb19 := img.get_pixelv(rect("hat", "帽带", 0).position)
				var hb_dk := Atlas.sanitize_non_black(hb19.darkened(0.28)) if is_dyed else Color("2f523e")
				var hb_hi := Atlas.sanitize_non_black(hb19.lightened(0.26)) if is_dyed else Color("f2e6d2")
				for s in 4:
					var r19 := rect("hat", "帽带", s)
					if is_dyed:
						img.fill_rect(r19, hb_dk)
					img.fill_rect(Rect2i(r19.position.x, r19.position.y, r19.size.x, 1), hb_hi)
		20: # 头戴大耳罩耳机 (hat_headphones): glossy earcup ring highlight & dark studio cushion shadow
			if regions.has("帽身"):
				var b20 := img.get_pixelv(rect("hat", "帽身", 0).position)
				var hi20 := Atlas.sanitize_non_black(b20.lightened(0.16))
				var dk20 := Atlas.sanitize_non_black(b20.darkened(0.18))
				for s in 4:
					var cr20 := rect("hat", "帽身", s)
					img.fill_rect(Rect2i(cr20.position.x, cr20.position.y, cr20.size.x, 1), hi20)
					img.fill_rect(Rect2i(cr20.position.x, cr20.end.y - 1, cr20.size.x, 1), dk20)
			if regions.has("帽檐"):
				var c20 := img.get_pixelv(rect("hat", "帽檐", 0).position)
				var c20_dk := Atlas.sanitize_non_black(c20.darkened(0.24))
				for s in 4:
					var er20 := rect("hat", "帽檐", s)
					img.fill_rect(Rect2i(er20.position.x, er20.end.y - 1, er20.size.x, 1), c20_dk)
		21: # 护目镜飞行员帽 (hat_aviator): leather panel seams, bright glass lens reflection & fluffy fur trim
			if regions.has("帽身"):
				var b21 := img.get_pixelv(rect("hat", "帽身", 0).position)
				var seam21 := Atlas.sanitize_non_black(b21.darkened(0.22))
				for s in 4:
					var r21 := rect("hat", "帽身", s)
					img.fill_rect(Rect2i(r21.position.x + r21.size.x / 2, r21.position.y, 1, r21.size.y), seam21)
			if regions.has("眼罩"):
				var gl21 := rect("hat", "眼罩", 0)
				img.fill_rect(Rect2i(gl21.position.x + 1, gl21.position.y + 1, 2, 1), Color("dcf2ff"))
				img.fill_rect(Rect2i(gl21.position.x, gl21.end.y - 1, gl21.size.x, 1), Color("588cb0"))
		23: # 竹编旅人圆锥斗笠 (hat_bamboo_cone): radial woven bamboo strips & dark outer edge binding
			for part_c: String in ["帽檐", "帽身", "帽顶"]:
				if not regions.has(part_c):
					continue
				var b23 := img.get_pixelv(rect("hat", part_c, 0).position)
				var dk23 := Atlas.sanitize_non_black(b23.darkened(0.20))
				var hi23 := Atlas.sanitize_non_black(b23.lightened(0.14))
				for s in 5:
					var sr23 := rect("hat", part_c, s)
					for y in range(sr23.size.y):
						for x in range(sr23.size.x):
							if (x + y) % 3 == 0:
								img.set_pixel(sr23.position.x + x, sr23.position.y + y, dk23)
							elif x % 4 == 1 and s == 4:
								img.set_pixel(sr23.position.x + x, sr23.position.y + y, hi23)
					if part_c == "帽檐" and s < 4:
						img.fill_rect(Rect2i(sr23.position.x, sr23.end.y - 1, sr23.size.x, 1), dk23)
		24: # 迷你金丝小皇冠 (hat_crown): gleaming gold circlet highlights & sparkling jewel facet
			if regions.has("帽带"):
				for s in 4:
					var cr24 := rect("hat", "帽带", s)
					img.fill_rect(Rect2i(cr24.position.x, cr24.position.y, cr24.size.x, 1), Color("fff0a8"))
					img.fill_rect(Rect2i(cr24.position.x, cr24.end.y - 1, cr24.size.x, 1), Color("b88932"))
			if regions.has("饰件"):
				var gm24 := rect("hat", "饰件", 0)
				var gbase24 := img.get_pixelv(gm24.position)
				img.set_pixel(gm24.position.x + 1, gm24.position.y + 1, Atlas.sanitize_non_black(gbase24.lightened(0.32)))
		25: # 自制织纹便帽 (canvas_cap): vintage oat-flax diagonal herringbone weave, 8-panel crown seams, rich walnut band & curved peak piping
			for part_n25: String in ["帽身", "帽顶"]:
				if not regions.has(part_n25):
					continue
				var b25 := img.get_pixelv(rect("hat", part_n25, 0).position)
				var tw_hi := Atlas.sanitize_non_black(b25.lightened(0.08))
				var tw_dk := Atlas.sanitize_non_black(b25.darkened(0.11))
				var seam25 := Atlas.sanitize_non_black(b25.darkened(0.18))
				for s in 5:
					var r25 := rect("hat", part_n25, s)
					for y in range(r25.size.y):
						for x in range(r25.size.x):
							if (x + y) % 4 == 0:
								img.set_pixel(r25.position.x + x, r25.position.y + y, tw_dk)
							elif (x + y) % 4 == 2 and s == 4:
								img.set_pixel(r25.position.x + x, r25.position.y + y, tw_hi)
					if s < 4:
						img.fill_rect(Rect2i(r25.position.x + r25.size.x / 2, r25.position.y, 1, r25.size.y), seam25)
			if regions.has("帽带"):
				var bd25 := img.get_pixelv(rect("hat", "帽带", 0).position)
				var bd_dk := Atlas.sanitize_non_black(bd25.darkened(0.24)) if is_dyed else Color("634832")
				var bd_hi := Atlas.sanitize_non_black(bd25.lightened(0.22)) if is_dyed else Color("efe3ce")
				for s in 4:
					var br25 := rect("hat", "帽带", s)
					if is_dyed:
						img.fill_rect(br25, bd_dk)
					img.fill_rect(Rect2i(br25.position.x, br25.position.y, br25.size.x, 1), bd_hi)
			if regions.has("帽檐"):
				var vp25 := img.get_pixelv(rect("hat", "帽檐", 0).position)
				var vp_dk := Atlas.sanitize_non_black(vp25.darkened(0.22))
				for s in 4:
					var vr25 := rect("hat", "帽檐", s)
					if is_dyed:
						img.fill_rect(vr25, vp_dk)
					img.fill_rect(Rect2i(vr25.position.x, vr25.end.y - 1, vr25.size.x, 1), Atlas.sanitize_non_black(vp25.darkened(0.30)))


static func garment(layer: String, style: int, dye_hex: String = "") -> Image:
	var img := blank(layer)
	var regions: Dictionary = {}
	for item: Array in Wardrobe.pieces(layer, style):
		regions[item[1]] = true
	if regions.is_empty():
		return img
	var valid_dye := _clean_dye_hex(dye_hex)
	match layer:
		"hat":
			if style >= 0 and style < HATS.size():
				var dye_parts := _hat_dye_parts(style)
				for part: String in regions:
					if HATS[style].has(part):
						var use_hex: String = valid_dye if (not valid_dye.is_empty() and part in dye_parts) else String(HATS[style][part])
						_fill_part(img, "hat", part, use_hex, true)
				_paint_hat_style(img, style, regions, valid_dye)
		"top":
			_paint_top_style(img, style, regions)
			if not valid_dye.is_empty():
				_tint_garment(img, valid_dye, _non_dyeable_rects("top", style))
		"bottom":
			_paint_bottom_style(img, style, regions)
			if not valid_dye.is_empty():
				_tint_garment(img, valid_dye, _non_dyeable_rects("bottom", style))
		"shoes":
			_paint_shoes_style(img, style, regions)
			if not valid_dye.is_empty():
				_tint_garment(img, valid_dye, _non_dyeable_rects("shoes", style))
		"back":
			_paint_back_style(img, style, regions)
	return img


static func _tint_garment(img: Image, hex_str: String, exclude_rects: Array[Rect2i] = []) -> void:
	var clean_hex := _clean_dye_hex(hex_str)
	if clean_hex.is_empty():
		return
	var target := Color(clean_hex)
	var has_excl := not exclude_rects.is_empty()
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			if has_excl:
				var skip := false
				for er in exclude_rects:
					if er.has_point(Vector2i(x, y)):
						skip = true
						break
				if skip:
					continue
			var lum := clampf(c.get_luminance(), 0.25, 1.0)
			var blended := c.lerp(Color(target.r * (0.55 + 0.55 * lum), target.g * (0.55 + 0.55 * lum), target.b * (0.55 + 0.55 * lum), 1.0), 0.72)
			img.set_pixel(x, y, Atlas.sanitize_non_black(blended))
