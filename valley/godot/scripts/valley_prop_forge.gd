extends RefCounted
class_name ValleyPropForge
## Mai Valley v3 (r18) · 1:1 原生像素对话/表情气泡合成器与二头身手持 3D 像素微缩道具锻造厂
## 核心职责:
##   1. 同步零延迟合成严格锁定 39×5 调色板与 #422A2D 1px 描边的 3D 像素气泡贴图 (支持 10 种 11×11 手绘像素表情图标 +
##      3882 字 12px Fusion Pixel 中英点阵字形图集，运行于 442×278 视口内 1.0m=16px，绝无抗锯齿灰边与纯黑像素)。
##   2. 运行时按 Godot 4 CW 正面绕序动态生成 11 款手持 3D 像素道具 (含右手系左手伞镜像与内衬伞面)，无缝接入 ValleyCatalog 调色板材质与昼夜光影。

const INK_OUTLINE: Color = Color("#422A2D")

const BUBBLE_STYLES: Dictionary = {
	"cream":    {"bg": Color("#FAF4E6"), "bevel": Color("#EFE4CE"), "accent": Color("#C99862")},
	"tactical": {"bg": Color("#FCF2D2"), "bevel": Color("#F2DFAB"), "accent": Color("#C45C54")},
	"love":     {"bg": Color("#FAE8DF"), "bevel": Color("#EED1C6"), "accent": Color("#E5816E")},
	"mint":     {"bg": Color("#EBF2E2"), "bevel": Color("#D4E0C8"), "accent": Color("#68AEA8")},
	"sky":      {"bg": Color("#EAF3F8"), "bevel": Color("#CFE1EE"), "accent": Color("#5E7EB2")}
}

# 10 款 11×11 手绘像素表情图标 (字符对应 39×5 调色板精确色值，'.' 为透明)
const ICON_PALETTE: Dictionary = {
	"O": Color("#422A2D"), # primary_outline
	"R": Color("#C45C54"), # fabric_coral[2]
	"C": Color("#E5816E"), # fabric_coral[1]
	"P": Color("#F9B7A2"), # fabric_coral[0]
	"G": Color("#EAC465"), # brass_gold[1]
	"Y": Color("#FFF1B5"), # brass_gold[0]
	"D": Color("#C79642"), # brass_gold[2]
	"T": Color("#68AEA8"), # fabric_teal[1]
	"E": Color("#498A89"), # fabric_teal[2]
	"B": Color("#68A4CD"), # sky_water[2]
	"S": Color("#D8F0FA"), # sky_water[0]
	"L": Color("#7E7699"), # roof_lavender[2]
	"V": Color("#DCD3EA"), # wall_lavender[1]
	"M": Color("#6A8F44"), # foliage_meadow[2]
	"A": Color("#C6CC62"), # foliage_meadow[0]
	"W": Color("#FAF4E6"), # wall_cream[0]
	"K": Color("#876652"), # wood_dark[1]
	"N": Color("#C99862"), # wood_oak[1]
	"I": Color("#4D5366")  # iron_dark[2]
}

const EMOTE_ICONS_11X11: Dictionary = {
	"music": [
		".......Y...",
		"....OOOO...",
		"...OCCCO...",
		"...O..CO.G.",
		"...O..CO...",
		"...O..CO...",
		".OOOO.CO...",
		"OPCCOOCO...",
		"OCCO.OPCO..",
		".OO..OCCO..",
		"......OO..."
	],
	"heart": [
		"...........",
		".OOO...OOO.",
		"OPCCO.OCCCO",
		"OPCCCCCCCCO",
		"OCCCCCCCCRO",
		"OCCCCCCCRRO",
		".OCCCCCRRO.",
		"..OCCCRRO..",
		"...OCRRO...",
		"....ORO....",
		".....O....."
	],
	"alert": [
		"....OOO....",
		"...OYYYO...",
		"...OYCCO...",
		"...OCCRO...",
		"...OCCRO...",
		"....OCRO...",
		"....ORO....",
		"...........",
		"....OOO....",
		"...OCCRO...",
		"....OOO...."
	],
	"question": [
		"...OOOOO...",
		"..OTTTTTO..",
		"..OT...EO..",
		"......TEO..",
		".....TEO...",
		"....OEO....",
		"....OO.....",
		"...........",
		"....OOO....",
		"...OTEO....",
		"....OO....."
	],
	"happy": [
		".....O.....",
		"....OYO....",
		"...OYGYO...",
		".OOYGGGYOO.",
		"OYGGGGGGGYO",
		".OYGGGGGYO.",
		"..OGDDDGO..",
		"..OGOOOGO..",
		".OO.....OO.",
		"...........",
		"..........."
	],
	"think": [
		"...........",
		"...........",
		"...........",
		".OO..OO..OO",
		"OVLOOVLOOVL",
		"OLOOOLOOOLO",
		"...........",
		"...........",
		"...........",
		"...........",
		"..........."
	],
	"sweat": [
		".....O.....",
		"....OSO....",
		"...OSSBO...",
		"...OSBBO...",
		"..OSSBBBO..",
		"..OSBBBBO..",
		"..OSBBBBO..",
		"..OBBBBBO..",
		"...OBBBO...",
		"....OOO....",
		"..........."
	],
	"coffee": [
		"...S..S....",
		"..S..S.....",
		".OOOOOOOO..",
		".OWKKKKWO..",
		".OWWWWWWO.O",
		".OWNNNNWOOO",
		".OWNNNNWO.O",
		"..OWNNNWO..",
		"..OOOOOOO..",
		".OOOOOOOOO.",
		"..........."
	],
	"tactical": [
		".....O.....",
		"...OOOOO...",
		"..OI...IO..",
		".OI..R..IO.",
		".O..RCR..O.",
		"OOORCYCROOO",
		".O..RCR..O.",
		".OI..R..IO.",
		"..OI...IO..",
		"...OOOOO...",
		".....O....."
	],
	"check": [
		"...........",
		"........OO.",
		".......OAMO",
		"......OAMMO",
		".OO..OAMMO.",
		"OAMO.OAMO..",
		"OAMMOAMO...",
		".OAMMMO....",
		"..OAMO.....",
		"...OO......",
		"..........."
	],
	"book": [
		"...........",
		".OOO...OOO.",
		"OWWWOOOWWWO",
		"OWNNOWOWNWO",
		"OWWWOWOWWWO",
		"OWNNOWOWNWO",
		"OWWWOWOWWWO",
		"OTTTOTOTTTO",
		".OOEEOEEOO.",
		"....ORO....",
		"..........."
	],
	"leaf": [
		"......OOOO.",
		"....OOAAAMO",
		"...OAAMMMMO",
		"..OAAMAMMMO",
		"..OAMAMMMO.",
		"..OAMMMMO..",
		"..OMMMOO...",
		".OOMO......",
		".OO........",
		"...........",
		"..........."
	],
	"chat": [
		"..OOOOOOO..",
		".OWWWWWWWWO",
		"OWWOOOWWWWO",
		"OWWWWWWWWWO",
		"OWWOOOOOWWO",
		"OWWWWWWWWWO",
		".OWWWWWWWWO",
		"..OOOWOOOO.",
		"..OWWO.....",
		"..OO.......",
		"..........."
	]
}

const SUPPORTED_PROPS: Array[String] = [
	"coffee_cup",
	"soup_bowl",
	"croissant",
	"music_sheet",
	"hand_lantern",
	"wrench_tool",
	"flower_bouquet",
	"tactical_c4",
	"defuse_kit",
	"umbrella",
	"watering_can",
	"paintbrush",
	"fishing_rod",
	"apple_fruit",
	"berry_fruit",
	"carrot_crop",
	"radish_crop",
	"caught_fish"
]

static var _atlas_loaded: bool = false
static var _atlas_img: Image = null
static var _atlas_glyphs: Dictionary = {}
static var _atlas_cell_w: int = 14
static var _atlas_cell_h: int = 15
static var _atlas_cols: int = 64


static func _ensure_glyph_atlas() -> void:
	if _atlas_loaded:
		return
	_atlas_loaded = true
	var json_path: String = "res://assets/fonts/fusion_bubble_atlas_12px.json"
	var png_path: String = "res://assets/fonts/fusion_bubble_atlas_12px.png"
	if FileAccess.file_exists(json_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
		if parsed is Dictionary:
			var d: Dictionary = parsed
			_atlas_cell_w = int(d.get("cell_w", 13))
			_atlas_cell_h = int(d.get("cell_h", 13))
			_atlas_cols = int(d.get("cols", 64))
			_atlas_glyphs = d.get("glyphs", {})

	var abs_png: String = ProjectSettings.globalize_path(png_path)
	if FileAccess.file_exists(abs_png):
		var raw_img: Image = Image.new()
		if raw_img.load(abs_png) == OK:
			_atlas_img = raw_img
			return
	if ResourceLoader.exists(png_path):
		var tex: Texture2D = load(png_path)
		if tex != null:
			_atlas_img = tex.get_image()


static func list_supported_emotes() -> Array[String]:
	var out: Array[String] = []
	for k in EMOTE_ICONS_11X11.keys():
		out.append(String(k))
	return out


static func list_supported_props() -> Array[String]:
	return SUPPORTED_PROPS.duplicate()


static func infer_style_for_emote(emote_id: String, explicit_style: String = "") -> String:
	if not explicit_style.is_empty() and BUBBLE_STYLES.has(explicit_style):
		return explicit_style
	match emote_id:
		"tactical", "alert":
			return "tactical"
		"heart", "music":
			return "love"
		"check":
			return "mint"
		"sweat", "question":
			return "sky"
		_:
			return "cream"


static func build_bubble_texture(emote_id: String, text_str: String, style_tone: String = "") -> Dictionary:
	_ensure_glyph_atlas()
	var clean_emote: String = emote_id.strip_edges().to_lower()
	if clean_emote in ["sparkle", "star", "joy"]:
		clean_emote = "happy"
	elif clean_emote in ["tea", "cup"]:
		clean_emote = "coffee"
	var has_icon: bool = EMOTE_ICONS_11X11.has(clean_emote)
	var clean_text: String = text_str.strip_edges()
	if clean_text.length() > 12:
		clean_text = clean_text.substr(0, 12)

	if not has_icon and clean_text.is_empty():
		clean_emote = "happy"
		has_icon = true

	var chosen_style: String = infer_style_for_emote(clean_emote, style_tone)
	var st_cfg: Dictionary = BUBBLE_STYLES.get(chosen_style, BUBBLE_STYLES["cream"])
	var col_bg: Color = st_cfg["bg"]
	var col_bevel: Color = st_cfg["bevel"]

	# 计算文本像素总宽度
	var text_w: int = 0
	var glyph_runs: Array[Dictionary] = []
	if not clean_text.is_empty() and _atlas_img != null:
		for i in range(clean_text.length()):
			var ch: String = clean_text.substr(i, 1)
			var g_info: Array = _atlas_glyphs.get(ch, _atlas_glyphs.get("?", [0, 0, 7]))
			var adv: int = int(g_info[2])
			glyph_runs.append({
				"idx": int(g_info[0]),
				"ox": int(g_info[1]),
				"adv": adv
			})
			text_w += adv
		if text_w > 0:
			text_w -= 1

	var pad_x: int = 5
	var icon_w: int = 11 if has_icon else 0
	var gap_w: int = 3 if (has_icon and text_w > 0) else 0
	var content_w: int = maxi(icon_w + gap_w + text_w, 11)
	var box_w: int = content_w + pad_x * 2
	if box_w % 2 == 1:
		box_w += 1 # 偶数宽度使底部三角指针严格居中对齐像素格
	var box_h: int = 21
	var tail_h: int = 4
	var total_h: int = box_h + tail_h

	var img: Image = Image.create(box_w, total_h, false, Image.FORMAT_RGBA8)
	img.fill(Color(1.0, 1.0, 1.0, 0.0))

	# 1. 绘制圆角像素气泡框主体 (四角切去 1px 呈现经典圆润像素对话框，外框严格 1px #422A2D)
	for y in range(box_h):
		for x in range(box_w):
			var is_corner_cut: bool = (x == 0 or x == box_w - 1) and (y == 0 or y == box_h - 1)
			if is_corner_cut:
				continue
			var is_border: bool = (
				y == 0 or y == box_h - 1 or x == 0 or x == box_w - 1
				or ((x == 1 or x == box_w - 2) and (y == 1 or y == box_h - 2))
			)
			if is_border:
				img.set_pixel(x, y, INK_OUTLINE)
			elif y == box_h - 2:
				img.set_pixel(x, y, col_bevel)
			else:
				img.set_pixel(x, y, col_bg)

	# 2. 绘制底部居中像素小尖角指针 (打通底边让内部奶油底色自然流入尖角)
	var cx_mid: int = box_w / 2
	img.set_pixel(cx_mid - 1, box_h - 1, col_bevel)
	img.set_pixel(cx_mid, box_h - 1, col_bevel)
	for ty in range(tail_h):
		var y_abs: int = box_h + ty
		var half_span: int = maxi(0, 2 - ty)
		for dx in range(-half_span, half_span + 1):
			var px_t: int = cx_mid + dx - (0 if ty == tail_h - 1 else 0)
			if px_t < 1 or px_t >= box_w - 1:
				continue
			if ty == tail_h - 1 or dx == -half_span or dx == half_span:
				img.set_pixel(px_t, y_abs, INK_OUTLINE)
			else:
				img.set_pixel(px_t, y_abs, col_bevel)

	# 3. 绘制 11×11 调色板像素表情图标
	var cur_x: int = (box_w - content_w) / 2
	if has_icon:
		var rows_arr: Array = EMOTE_ICONS_11X11[clean_emote]
		var icon_y0: int = (box_h - 11) / 2
		for iy in range(mini(11, rows_arr.size())):
			var r_str: String = String(rows_arr[iy])
			for ix in range(mini(11, r_str.length())):
				var sym: String = r_str.substr(ix, 1)
				if sym != "." and ICON_PALETTE.has(sym):
					img.set_pixel(cur_x + ix, icon_y0 + iy, ICON_PALETTE[sym])
		cur_x += icon_w + gap_w

	# 4. 绘制 12px Fusion Pixel 中英点阵字形 (严格二值化着墨 #422A2D，零灰阶抗锯齿，零纯黑)
	if not glyph_runs.is_empty() and _atlas_img != null:
		var text_y0: int = 2
		for gr in glyph_runs:
			var g_idx: int = int(gr["idx"])
			var g_ox: int = int(gr["ox"])
			var g_adv: int = int(gr["adv"])
			var src_x0: int = (g_idx % _atlas_cols) * _atlas_cell_w
			var src_y0: int = (g_idx / _atlas_cols) * _atlas_cell_h
			for gy in range(_atlas_cell_h):
				var dst_y: int = text_y0 + gy
				if dst_y <= 1 or dst_y >= box_h - 1:
					continue
				for gx in range(g_ox, _atlas_cell_w):
					var dst_x: int = cur_x + (gx - g_ox)
					if dst_x <= 1 or dst_x >= box_w - 2:
						continue
					var a_val: float = _atlas_img.get_pixel(src_x0 + gx, src_y0 + gy).a
					if a_val > 0.5:
						img.set_pixel(dst_x, dst_y, INK_OUTLINE)
			cur_x += g_adv

	var tex: ImageTexture = ImageTexture.create_from_image(img)
	return {
		"texture": tex,
		"width_px": box_w,
		"height_px": total_h,
		"emote": clean_emote,
		"text": clean_text,
		"style": chosen_style
	}


static func build_handheld_prop_node(
	catalog: ValleyCatalog,
	prop_id: String,
	umbrella_fabric: String = "fabric_coral",
	hand_side: int = 1
) -> Node3D:
	var clean_id: String = prop_id.strip_edges().to_lower()
	if clean_id.is_empty() or clean_id == "none":
		return null
	if catalog == null:
		return null

	var ctx: UgcProceduralAssetBuilder.BuildCtx = UgcProceduralAssetBuilder.BuildCtx.new(catalog)
	var attach_light: Dictionary = {}

	match clean_id:
		"coffee_cup", "tea_cup":
			# 奶油白瓷碟 + 拿铁马克杯 + 深烘咖啡液面 + 精致杯耳
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.42, 0.07, 0.42), Vector3(0.0, 0.035, 0.0), "wall_cream", 0.02)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.28, 0.30, 0.28), Vector3(0.0, 0.21, 0.0), "fabric_coral" if clean_id == "coffee_cup" else "wall_sage", 0.03)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.05, 0.22), Vector3(0.0, 0.35, 0.0), "wood_dark", 0.01)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.10, 0.18, 0.07), Vector3(0.18, 0.21, 0.0), "wall_cream", 0.015)

		"soup_bowl", "stew_bowl":
			# 暖陶深汤碗 + 金暖浓汤液面 + 小木汤匙
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.44, 0.07, 0.44), Vector3(0.0, 0.035, 0.0), "wood_oak", 0.02)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.36, 0.22, 0.36), Vector3(0.0, 0.17, 0.0), "wall_cream", 0.04)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.28, 0.05, 0.28), Vector3(0.0, 0.27, 0.0), "fabric_ochre", 0.015)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.06, 0.24, 0.05), Vector3(0.14, 0.32, -0.02), "wood_cedar", 0.01, Vector3(0.0, 0.0, -24.0))

		"croissant", "pastry":
			# 甜品街酥皮牛角可颂托盘
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.48, 0.06, 0.38), Vector3(0.0, 0.03, 0.0), "wall_cream", 0.02)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.26, 0.17, 0.18), Vector3(0.0, 0.14, 0.02), "roof_honey_thatch", 0.035)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.14, 0.13, 0.15), Vector3(-0.14, 0.12, -0.04), "wood_oak", 0.025, Vector3(0.0, 26.0, 0.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.14, 0.13, 0.15), Vector3(0.14, 0.12, -0.04), "wood_oak", 0.025, Vector3(0.0, -26.0, 0.0))

		"music_sheet", "book":
			# 展开的象牙白琴谱册 + 珊瑚红书脊丝带
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.26, 0.38, 0.07), Vector3(-0.11, 0.22, 0.03), "fabric_cream", 0.015, Vector3(-14.0, 18.0, 0.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.26, 0.38, 0.07), Vector3(0.11, 0.22, 0.03), "wall_cream", 0.015, Vector3(-14.0, -18.0, 0.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.08, 0.40, 0.09), Vector3(0.0, 0.22, -0.01), "fabric_coral", 0.015, Vector3(-14.0, 0.0, 0.0))

		"hand_lantern", "lantern":
			# 黄铜手提夜巡风灯 (自带微型暖光点光源，黄昏/夜晚照亮角色身侧!)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.28, 0.08, 0.28), Vector3(0.0, 0.04, 0.0), "iron_dark", 0.02)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.26, 0.22), Vector3(0.0, 0.21, 0.0), "window_night", 0.02, Vector3.ZERO, "glass")
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.32, 0.09, 0.32), Vector3(0.0, 0.38, 0.0), "brass_gold", 0.025)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.14, 0.06), Vector3(0.0, 0.49, 0.0), "brass_gold", 0.015)
			attach_light = {"color": Color("#FFCC7A"), "energy": 0.46, "range": 3.4}

		"wrench_tool", "wrench":
			# 手作工坊锻铁开口扳手 (手柄/钳颈/钳口厚度分级递进，彻底消除重叠处 Z 共面闪烁)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.11, 0.34, 0.080), Vector3(0.0, 0.17, 0.0), "wood_cedar", 0.02)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.13, 0.22, 0.092), Vector3(0.0, 0.42, 0.0), "iron_dark", 0.02)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.10, 0.16, 0.104), Vector3(-0.09, 0.56, 0.0), "stone_slate", 0.015)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.10, 0.16, 0.104), Vector3(0.09, 0.56, 0.0), "stone_slate", 0.015)

		"flower_bouquet", "bouquet":
			# 花鸟市集牛皮纸手捧三色鲜花束
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.28, 0.22), Vector3(0.0, 0.15, 0.0), "wood_drift", 0.03)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.26, 0.08, 0.26), Vector3(0.0, 0.26, 0.0), "fabric_coral", 0.015)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.32, 0.16, 0.32), Vector3(0.0, 0.36, 0.0), "foliage_meadow", 0.03)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.15, 0.14, 0.15), Vector3(-0.09, 0.46, 0.06), "foliage_flower", 0.025, Vector3.ZERO, "palette", 0)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.15, 0.14, 0.15), Vector3(0.10, 0.47, 0.04), "foliage_flower", 0.025, Vector3.ZERO, "palette", 1)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.15, 0.14, 0.15), Vector3(0.0, 0.49, -0.08), "foliage_flower", 0.025, Vector3.ZERO, "palette", 2)

		"tactical_c4", "c4", "beacon_pack":
			# 沙城 2 战术信标背包模块 (暖砂外壳 + 暗铁键盘 + 莓红指示灯 + 黄铜短天线)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.42, 0.28, 0.22), Vector3(0.0, 0.16, 0.0), "stone_warm", 0.025)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.44, 0.07, 0.24), Vector3(0.0, 0.16, 0.0), "wood_dark", 0.01)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.20, 0.15, 0.06), Vector3(-0.05, 0.18, 0.11), "iron_dark", 0.012)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.09, 0.09, 0.07), Vector3(0.12, 0.21, 0.11), "roof_berry_red", 0.012)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.06, 0.20, 0.06), Vector3(0.14, 0.36, -0.04), "brass_gold", 0.01)

		"defuse_kit", "toolkit":
			# 海军蓝拆弹/维修钳具腰包
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.38, 0.26, 0.20), Vector3(0.0, 0.15, 0.0), "fabric_navy", 0.025)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.10, 0.09, 0.22), Vector3(-0.10, 0.20, 0.0), "brass_gold", 0.012)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.10, 0.09, 0.22), Vector3(0.10, 0.20, 0.0), "brass_gold", 0.012)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.09, 0.18, 0.08), Vector3(0.05, 0.33, 0.02), "fabric_teal", 0.015, Vector3(0.0, 0.0, -14.0))

		"umbrella", "rain_umbrella":
			_build_rain_parasol(ctx, umbrella_fabric)

		"watering_can":
			# 园艺青绿长嘴洒水壶
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.16, 0.15, Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.34, 0.0), "fabric_teal", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.045, 0.065, Vector3(0.12, 0.14, 0.0), Vector3(0.34, 0.36, 0.0), "fabric_teal", 6)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.08, 0.22, 0.06), Vector3(-0.17, 0.22, 0.0), "iron_dark", 0.015)

		"fishing_rod":
			# 轻木溪畔鱼竿（深橡尾托 + 软木握把 + 黄铜摇臂卷线轮 + 双节竹竿 + 导环与珊瑚竿尖）
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.054, 0.048, Vector3(0.0, -0.06, -0.14), Vector3(0.0, 0.04, 0.04), "wood_dark", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.062, 0.056, Vector3(0.0, 0.03, 0.03), Vector3(0.0, 0.16, 0.26), "wood_oak", 8)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.085, 0.085, 0.065), Vector3(0.0, 0.17, 0.28), "brass_gold", 0.015)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.11, 0.12, 0.13), Vector3(0.0, 0.06, 0.22), "brass_gold", 0.02)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.17, 0.048, 0.048), Vector3(0.075, 0.06, 0.22), "iron_dark", 0.01)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.040, 0.026, Vector3(0.0, 0.17, 0.28), Vector3(0.0, 0.54, 0.90), "roof_honey_thatch", 8)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.062, 0.062, 0.055), Vector3(0.0, 0.36, 0.60), "iron_dark", 0.01)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.056, 0.056, 0.050), Vector3(0.0, 0.68, 1.12), "iron_dark", 0.01)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.025, 0.014, Vector3(0.0, 0.54, 0.90), Vector3(0.0, 0.88, 1.46), "wall_butter", 6)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.052, 0.052, 0.062), Vector3(0.0, 0.88, 1.46), "fabric_coral", 0.012)

		"caught_fish", "caught_fish_gold", "caught_fish_coral", "caught_fish_teal":
			# 钓起渔获欢呼举鱼造型（丰满鱼身 + 奶油鱼腹 + 背鳍胸鳍 + 燕尾 + 深铁像素鱼眼，零纯黑）
			var fish_ramp: String = "fabric_teal"
			if clean_id == "caught_fish_gold":
				fish_ramp = "brass_gold"
			elif clean_id == "caught_fish_coral":
				fish_ramp = "fabric_coral"
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.42, 0.23, 0.15), Vector3(0.0, 0.25, 0.02), fish_ramp, 0.045)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.32, 0.09, 0.155), Vector3(0.02, 0.17, 0.02), "wall_cream", 0.025)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.14, 0.11, 0.045), Vector3(0.02, 0.38, 0.02), fish_ramp, 0.012, Vector3(0.0, 0.0, -14.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.13, 0.13, 0.06), Vector3(-0.24, 0.30, 0.02), fish_ramp, 0.015, Vector3(0.0, 0.0, 28.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.13, 0.13, 0.06), Vector3(-0.24, 0.20, 0.02), fish_ramp, 0.015, Vector3(0.0, 0.0, -28.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.055, 0.055, 0.165), Vector3(0.13, 0.28, 0.02), "iron_dark", 0.01)

		"apple_fruit", "fruit", "apple", "tomato":
			# 手持晴风红苹果 / 樱桃番茄
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.26, 0.24, 0.26), Vector3(0.0, 0.18, 0.0), "fabric_coral" if clean_id == "tomato" else "roof_berry_red", 0.05)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.06, 0.10, 0.06), Vector3(0.0, 0.32, 0.0), "wood_dark", 0.01)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.11, 0.06, 0.08), Vector3(0.07, 0.31, 0.02), "foliage_meadow", 0.015, Vector3(0.0, 22.0, -18.0))

		"berry_fruit", "strawberry":
			# 奶油草莓（莓红锥果 + 翠绿萼叶）
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.13, 0.055, Vector3(0.0, 0.26, 0.0), Vector3(0.0, 0.06, 0.0), "roof_berry_red", 8)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.055, 0.22), Vector3(0.0, 0.28, 0.0), "foliage_meadow", 0.015)

		"carrot_crop", "carrot":
			# 蜜甜胡萝卜（暖橙锥根 + 蓬松青绿叶簇）
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.105, 0.028, Vector3(0.0, 0.30, 0.0), Vector3(0.0, 0.04, 0.0), "roof_terracotta", 8)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.14, 0.13, 0.14), Vector3(0.0, 0.37, 0.0), "foliage_meadow", 0.025)

		"radish_crop", "radish":
			# 樱桃水萝卜（粉红圆润根球 + 奶油白尾尖 + 嫩绿菜叶）
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.23, 0.21, 0.23), Vector3(0.0, 0.19, 0.0), "wall_blush", 0.045)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.055, 0.016, Vector3(0.0, 0.10, 0.0), Vector3(0.0, 0.02, 0.0), "wall_cream", 6)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.14, 0.12, 0.14), Vector3(0.0, 0.34, 0.0), "foliage_meadow", 0.025)

		"paintbrush", "palette_brush":
			# 画室木调色盘与红尖画笔
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.36, 0.05, 0.26), Vector3(-0.04, 0.14, 0.02), "wood_oak", 0.018)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.07, 0.04, 0.07), Vector3(-0.12, 0.17, 0.06), "fabric_coral", 0.01)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.07, 0.04, 0.07), Vector3(0.02, 0.17, 0.08), "fabric_teal", 0.01)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.028, 0.022, Vector3(0.08, 0.06, -0.02), Vector3(0.16, 0.48, 0.06), "wood_dark", 6)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.036, 0.010, Vector3(0.16, 0.48, 0.06), Vector3(0.18, 0.58, 0.08), "roof_berry_red", 6)

		_:
			# 通用精致木礼盒回退，保证任意自定义 prop_id 永不报错
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.34, 0.28, 0.34), Vector3(0.0, 0.14, 0.0), "wood_oak", 0.025)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.36, 0.08, 0.10), Vector3(0.0, 0.28, 0.0), "fabric_coral", 0.015)

	var arr_mesh: ArrayMesh = ArrayMesh.new()
	for slot_k in ["palette", "glass", "foliage"]:
		if int(ctx.counts[slot_k]) > 0:
			var st: SurfaceTool = ctx.sts[slot_k]
			var s_idx: int = arr_mesh.get_surface_count()
			st.commit(arr_mesh)
			var mat: ShaderMaterial = catalog.get_surface_material(slot_k, "warm", {}, false)
			arr_mesh.surface_set_material(s_idx, mat)

	if (clean_id in ["umbrella", "rain_umbrella"]) and hand_side < 0:
		arr_mesh = _mirror_array_mesh_x(arr_mesh)

	var root: Node3D = Node3D.new()
	root.name = "HandheldProp_" + clean_id
	root.scale = Vector3.ONE if clean_id in ["umbrella", "rain_umbrella"] else Vector3.ONE * 1.22
	root.set_meta("prop_id", clean_id)
	root.set_meta("hand_side", -1 if hand_side < 0 else 1)

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = arr_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)

	if clean_id == "fishing_rod":
		var rod_tip := Node3D.new()
		rod_tip.name = "RodTipAnchor"
		rod_tip.position = Vector3(0.0, 0.88, 1.46)
		root.add_child(rod_tip)
		var lure_ctx: UgcProceduralAssetBuilder.BuildCtx = UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		UgcProceduralAssetBuilder.add_tapered_limb(lure_ctx, 0.012, 0.010, Vector3(0.0, 0.88, 1.46), Vector3(0.0, 0.60, 1.46), "wall_cream", 4)
		UgcProceduralAssetBuilder.add_chamfer_box(lure_ctx, Vector3(0.09, 0.10, 0.09), Vector3(0.0, 0.56, 1.46), "fabric_coral", 0.02)
		UgcProceduralAssetBuilder.add_chamfer_box(lure_ctx, Vector3(0.075, 0.07, 0.075), Vector3(0.0, 0.49, 1.46), "wall_cream", 0.015)
		var lure_mesh := ArrayMesh.new()
		if int(lure_ctx.counts["palette"]) > 0:
			var lst: SurfaceTool = lure_ctx.sts["palette"]
			lst.commit(lure_mesh)
			lure_mesh.surface_set_material(0, catalog.get_surface_material("palette", "warm", {}, false))
		var idle_lure := MeshInstance3D.new()
		idle_lure.name = "IdleLure"
		idle_lure.mesh = lure_mesh
		idle_lure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(idle_lure)

	if not attach_light.is_empty():
		var omni: OmniLight3D = OmniLight3D.new()
		omni.light_color = attach_light["color"]
		omni.light_energy = float(attach_light["energy"])
		omni.omni_range = float(attach_light["range"])
		omni.omni_attenuation = 1.45
		omni.position = Vector3(0.0, 0.24, 0.12)
		root.add_child(omni)

	return root


static func _mirror_array_mesh_x(src_mesh: ArrayMesh) -> ArrayMesh:
	## 网格级 X 镜像并反转三角形顶点绕序 (v0, v2, v1) 与法线 X 分量，保持 100% CW 正面朝外与 prop_socket 右手系 (det == +1)
	var dst_mesh: ArrayMesh = ArrayMesh.new()
	for s_idx in range(src_mesh.get_surface_count()):
		var prim: Mesh.PrimitiveType = src_mesh.surface_get_primitive_type(s_idx)
		var arr: Array = src_mesh.surface_get_arrays(s_idx)
		var mat: Material = src_mesh.surface_get_material(s_idx)
		if prim != Mesh.PRIMITIVE_TRIANGLES or arr.is_empty() or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			dst_mesh.add_surface_from_arrays(prim, arr)
			dst_mesh.surface_set_material(s_idx, mat)
			continue
		var verts: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
		for vi in range(verts.size()):
			var pv: Vector3 = verts[vi]
			verts[vi] = Vector3(-pv.x, pv.y, pv.z)
		var has_norms: bool = (arr[Mesh.ARRAY_NORMAL] is PackedVector3Array) and ((arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == verts.size())
		var norms: PackedVector3Array = (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).duplicate() if has_norms else PackedVector3Array()
		if has_norms:
			for ni in range(norms.size()):
				var nv: Vector3 = norms[ni]
				norms[ni] = Vector3(-nv.x, nv.y, nv.z)
		var has_uvs: bool = (arr[Mesh.ARRAY_TEX_UV] is PackedVector2Array) and ((arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array).size() == verts.size())
		var uvs: PackedVector2Array = (arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array).duplicate() if has_uvs else PackedVector2Array()
		var has_idx: bool = (arr[Mesh.ARRAY_INDEX] is PackedInt32Array) and not (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty()
		if has_idx:
			var indices: PackedInt32Array = (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).duplicate()
			var tri_cnt: int = indices.size() / 3
			for ti in range(tri_cnt):
				var i1: int = ti * 3 + 1
				var i2: int = ti * 3 + 2
				var tmp_i: int = indices[i1]
				indices[i1] = indices[i2]
				indices[i2] = tmp_i
			arr[Mesh.ARRAY_INDEX] = indices
		else:
			var tri_cnt_v: int = verts.size() / 3
			for ti in range(tri_cnt_v):
				var k1: int = ti * 3 + 1
				var k2: int = ti * 3 + 2
				var tv: Vector3 = verts[k1]
				verts[k1] = verts[k2]
				verts[k2] = tv
				if has_norms:
					var tn: Vector3 = norms[k1]
					norms[k1] = norms[k2]
					norms[k2] = tn
				if has_uvs:
					var tuv: Vector2 = uvs[k1]
					uvs[k1] = uvs[k2]
					uvs[k2] = tuv
		arr[Mesh.ARRAY_VERTEX] = verts
		if has_norms:
			arr[Mesh.ARRAY_NORMAL] = norms
		if has_uvs:
			arr[Mesh.ARRAY_TEX_UV] = uvs
		dst_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		dst_mesh.surface_set_material(s_idx, mat)
	return dst_mesh


# Camera-relative local frame. The stem recedes behind the head above the grip.
static func _build_rain_parasol(ctx: UgcProceduralAssetBuilder.BuildCtx, cloth: String) -> void:
	# Orthographic camera space: keep the upper canopy in front of scenery
	# behind the actor. Preserve the original projected shaft line at the hair.
	var hub := Vector3(0.36, 4.39, 1.52)
	var grip := Vector3(0.78, 0.75, 0.10)
	var joint := grip.lerp(Vector3(hub.x, hub.y, -0.62), 0.60)
	UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.051, 0.049, grip, joint, "wood_dark", 8)
	UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.049, 0.047, joint, hub, "wood_dark", 8)
	UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.075, 0.071, grip + Vector3(0, -0.24, 0), grip + Vector3(0, 0.19, 0), "brass_gold", 8)
	UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.16, 0.13), grip + Vector3(-0.04, 0.01, 0.1), "skin_light", 0.03)
	var axis := Basis(Vector3.RIGHT, 0.34)
	var rings: Array[Vector2] = [Vector2(0.06, 0), Vector2(0.64, -0.10), Vector2(1.20, -0.34), Vector2(1.56, -0.64), Vector2(1.70, -0.77)]
	var inner_rings: Array[Vector2] = [Vector2(0.09, -0.015), Vector2(0.63, -0.115), Vector2(1.18, -0.355), Vector2(1.53, -0.655), Vector2(1.66, -0.785)]
	for i in range(32):
		var a := TAU * i / 32.0
		var b := TAU * (i + 1) / 32.0
		var na := Vector3(cos(a), 0, sin(a))
		var nb := Vector3(cos(b), 0, sin(b))
		var da := 0.5 * (1.0 - cos(8.0 * a))
		var db := 0.5 * (1.0 - cos(8.0 * b))
		for j in range(4):
			var r: Vector2 = rings[j]
			var t: Vector2 = rings[j + 1]
			var u := hub + axis * (na * r.x + Vector3.UP * (r.y + 0.011 * j * j * da))
			var v := hub + axis * (nb * r.x + Vector3.UP * (r.y + 0.011 * j * j * db))
			var w := hub + axis * (nb * t.x + Vector3.UP * (t.y + 0.011 * (j + 1) * (j + 1) * db))
			var q := hub + axis * (na * t.x + Vector3.UP * (t.y + 0.011 * (j + 1) * (j + 1) * da))
			var normal := (v - u).cross(q - u).normalized()
			var ramp := "fabric_cream" if j == 3 else cloth
			ctx.emit_quad("palette", u, q, w, v, normal, ctx.uv_for(ramp, 1 if (i / 4) % 2 and j != 3 else 2))

			# 内衬暗调底拱 (向内偏移 0.015m 杜绝与外层伞布共面重叠，保持仰视可见且零背面剔除空洞)
			var ri: Vector2 = inner_rings[j]
			var ti: Vector2 = inner_rings[j + 1]
			var ui := hub + axis * (na * ri.x + Vector3.UP * (ri.y + 0.011 * j * j * da))
			var vi := hub + axis * (nb * ri.x + Vector3.UP * (ri.y + 0.011 * j * j * db))
			var wi := hub + axis * (nb * ti.x + Vector3.UP * (ti.y + 0.011 * (j + 1) * (j + 1) * db))
			var qi := hub + axis * (na * ti.x + Vector3.UP * (ti.y + 0.011 * (j + 1) * (j + 1) * da))
			var normal_in := (qi - ui).cross(vi - ui).normalized()
			ctx.emit_quad("palette", ui, vi, wi, qi, normal_in, ctx.uv_for(ramp, 3 if j == 3 else 4))
		if i % 4 == 0:
			var tip := hub + axis * (na * 1.70 + Vector3.UP * (-0.77))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3.ONE * 0.075, tip, "wood_dark", 0.012)
	UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.105, 0.06, hub - Vector3.UP * 0.05, hub + Vector3.UP * 0.15, "brass_gold", 8)
