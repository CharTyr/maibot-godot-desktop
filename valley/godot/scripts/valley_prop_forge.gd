extends RefCounted
class_name ValleyPropForge
## Mai Valley v3 (r18) · 1:1 原生像素对话/表情气泡合成器与二头身手持 3D 像素微缩道具锻造厂
## 核心职责:
##   1. 同步零延迟合成严格锁定 39×5 调色板与 #422A2D 1px 描边的 3D 像素气泡贴图 (支持 10 种 11×11 手绘像素表情图标 +
##      3882 字 12px Fusion Pixel 中英点阵字形图集，运行于 442×278 视口内 1.0m=16px，绝无抗锯齿灰边与纯黑像素)。
##   2. 运行时按 Godot 4 CW 正面绕序动态生成 11 款手持 3D 像素道具 (含右手系左手伞镜像与内衬伞面)，无缝接入 ValleyCatalog 调色板材质与昼夜光影。

const INK_OUTLINE: Color = Color("#422A2D")
const IsleCritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
const IsleVoxelToolForgeScript = preload("res://scripts/isle/world/isle_voxel_tool_forge.gd")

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
	"sleep": [
		"....OOO....",
		"..OOYSO....",
		".OYYBO.....",
		".OYBBO...Y.",
		"OYBBBO.....",
		"OYBBBSO....",
		"OYBBBBSOOO.",
		".OYBBBBBBO.",
		".OSYBBBBO..",
		"..OOSSOO...",
		"....OO....."
	],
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
	],
	"lamp": [
		"....OOO....",
		"...OYGYO...",
		"..OYYGGYO..",
		".OYYGGGGYO.",
		".OOOOOOOOO.",
		"....ODO....",
		"....ODO....",
		"...ODGDO...",
		"..OOOOOOO..",
		"...........",
		"..........."
	],
	"soup": [
		"...S..S....",
		"..S..S.....",
		".OOOOOOOOO.",
		"OWGGGGGGGWO",
		"OWGGYYGGGWO",
		"OWWWWWWWWWO",
		".OWWWWWWWO.",
		"..OWWWWWO..",
		"...OOOOO...",
		"..OOOOOOO..",
		"..........."
	],
	"fire": [
		".....O.....",
		"....OCO....",
		"...OCGCO...",
		"..OCGYGCO..",
		".OCGYYYGCO.",
		".OCGYYYGCO.",
		".ORGGYGGR..",
		"..ORGGGRO..",
		"..OOKKKOO..",
		".OKKKKKKKO.",
		"..........."
	],
	"seat": [
		"..OOOOOOO..",
		"..ONNNNNO..",
		"..ONKKKNO..",
		"..ONNNNNO..",
		".OOOOOOOOO.",
		".OTTTTTTTO.",
		".OEEEEEEEO.",
		".OKOOOOOKO.",
		".OKO...OKO.",
		".OO.....OO.",
		"..........."
	],
	"fish": [
		"...........",
		"....OOOO...",
		"..OOSBBBO..",
		".OSBWBBBBO.",
		"OSBBBBBBBOO",
		"OSBBBBBBOEO",
		".OSBBBBBOEO",
		"..OOBBBBOO.",
		"....OOOO...",
		"...........",
		"..........."
	],
	"star": [
		".....O.....",
		"....OYO....",
		"...OYYYO...",
		"OOOYGGGYOOO",
		"OYYGGGGGGYO",
		".OYGGGGGYO.",
		"..OGGGGGO..",
		"..OGDDDGO..",
		".OGDO.ODGO.",
		".OO.....OO.",
		"..........."
	],
	"flower": [
		"....OOO....",
		"...OPPPO...",
		".OOOPCPPOO.",
		"OPPCGYGCPPO",
		".OOOPCPPOO.",
		"...OPMPO...",
		"....OMO....",
		"..OOMMMOO..",
		"..OAAMAAO..",
		"....OMO....",
		"....OOO...."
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
	"watering_can_flimsy",
	"watering_can_golden",
	"paintbrush",
	"fishing_rod",
	"fishing_rod_flimsy",
	"fishing_rod_golden",
	"bug_net",
	"bug_net_flimsy",
	"bug_net_golden",
	"camp_axe",
	"camp_axe_flimsy",
	"camp_axe_stone",
	"camp_axe_iron",
	"camp_axe_golden",
	"shovel",
	"shovel_flimsy",
	"shovel_golden",
	"slingshot",
	"slingshot_golden",
	"vault_pole",
	"ladder",
	"apple_fruit",
	"berry_fruit",
	"carrot_crop",
	"radish_crop",
	"caught_fish",
	"acoustic_guitar"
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


static func _wish_cloud_contains(x: int, y: int, w: int, h: int) -> bool:
	if y < 0 or y >= h or x < 0 or x >= w:
		return false
	var pad := 0
	if y == 0:
		pad = 6
	elif y == 1:
		pad = 4
	elif y == 2 or y == h - 3:
		pad = 3
	elif y == 3 or y == 4 or y == h - 4 or y == h - 5:
		pad = 2
	elif y == 5 or y == 6 or y == h - 6 or y == h - 7:
		pad = 1
	elif y == h - 2:
		pad = 5
	elif y == h - 1:
		pad = 7
	else:
		pad = 0
	return x >= pad and x < (w - pad)


static func build_bubble_texture(emote_id: String, text_str: String, style_tone: String = "") -> Dictionary:
	_ensure_glyph_atlas()
	var raw_emote: String = emote_id.strip_edges().to_lower()
	var is_wish: bool = raw_emote.begins_with("wish:")
	var clean_emote: String = raw_emote.substr(5).strip_edges() if is_wish else raw_emote
	if clean_emote in ["sparkle", "joy"]:
		clean_emote = "star" if is_wish else "happy"
	elif clean_emote in ["tea", "cup"]:
		clean_emote = "coffee"
	elif clean_emote in ["water", "garden"]:
		clean_emote = "flower"
	elif clean_emote == "star" and not is_wish and not EMOTE_ICONS_11X11.has("star"):
		clean_emote = "happy"
	var has_icon: bool = EMOTE_ICONS_11X11.has(clean_emote)
	var clean_text: String = text_str.strip_edges()
	if clean_text.length() > 12:
		clean_text = clean_text.substr(0, 12)

	if not has_icon and clean_text.is_empty():
		clean_emote = "star" if is_wish else "happy"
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

	var pad_x: int = 7 if is_wish else 5
	var icon_w: int = 11 if has_icon else 0
	var gap_w: int = 3 if (has_icon and text_w > 0) else 0
	var content_w: int = maxi(icon_w + gap_w + text_w, 11)
	var box_w: int = maxi(26 if is_wish else 22, content_w + pad_x * 2)
	if box_w % 2 == 1:
		box_w += 1 # 偶数宽度使底部指针或愿望点严格居中对齐像素格
	var box_h: int = 21
	var tail_h: int = 7 if is_wish else 4
	var total_h: int = box_h + tail_h

	var img: Image = Image.create(box_w, total_h, false, Image.FORMAT_RGBA8)
	img.fill(Color(1.0, 1.0, 1.0, 0.0))

	if is_wish:
		# Stage 8 Stepped Daydream Cloud Silhouette (#FFFDF7 body, #7A5A43 warm border, #F6EAD9 bottom cushion)
		# + 2 detached thought-trail dots at the bottom (zero pure black!)
		var col_cloud_body := Color("#FFFDF7")
		var col_cloud_border := Color("#7A5A43")
		var col_cloud_cushion := Color("#F6EAD9")
		for y in range(box_h):
			for x in range(box_w):
				if not _wish_cloud_contains(x, y, box_w, box_h):
					continue
				var on_edge := (
					not _wish_cloud_contains(x - 1, y, box_w, box_h)
					or not _wish_cloud_contains(x + 1, y, box_w, box_h)
					or not _wish_cloud_contains(x, y - 1, box_w, box_h)
					or not _wish_cloud_contains(x, y + 1, box_w, box_h)
				)
				if on_edge:
					img.set_pixel(x, y, col_cloud_border)
				elif y >= box_h - 4 and not _wish_cloud_contains(x, y + 2, box_w, box_h):
					img.set_pixel(x, y, col_cloud_cushion)
				else:
					img.set_pixel(x, y, col_cloud_body)
		# 2 detached thought-trail dots below cloud (y = box_h + 1..box_h + 6, separated by 1px gap at y = box_h)
		var cx_mid: int = box_w / 2
		var d1_x: int = cx_mid - 1
		var d1_y: int = box_h + 1
		for dy in range(4):
			for dx in range(4):
				if (dx == 0 or dx == 3) and (dy == 0 or dy == 3):
					continue
				var is_d1_edge := (dx == 0 or dx == 3 or dy == 0 or dy == 3)
				var px1 := d1_x + dx
				var py1 := d1_y + dy
				if px1 >= 0 and px1 < box_w and py1 >= 0 and py1 < total_h:
					img.set_pixel(px1, py1, col_cloud_border if is_d1_edge else col_cloud_body)
		var d2_x: int = maxi(1, cx_mid - 4)
		var d2_y: int = box_h + 5
		for dy2 in range(2):
			for dx2 in range(2):
				var px2 := d2_x + dx2
				var py2 := d2_y + dy2
				if px2 >= 0 and px2 < box_w and py2 >= 0 and py2 < total_h:
					img.set_pixel(px2, py2, col_cloud_border)
	else:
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
				var px_t: int = cx_mid + dx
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
	hand_side: int = 1,
	paint_ramp: String = ""
) -> Node3D:
	var clean_id: String = prop_id.strip_edges().to_lower()
	if clean_id.is_empty() or clean_id == "none":
		return null
	# All 21 tools, 5 festival handhelds & rain umbrellas render as true 3D voxel models matching VoxelActorRig!
	if IsleVoxelToolForgeScript.has_voxel_tool(clean_id):
		var eff_voxel_ramp: String = paint_ramp.strip_edges()
		if (clean_id in ["umbrella", "rain_umbrella"]) and eff_voxel_ramp.is_empty():
			eff_voxel_ramp = umbrella_fabric
		return IsleVoxelToolForgeScript.build_voxel_tool(clean_id, eff_voxel_ramp, hand_side)
	# Caught fish trophies remain crisp always-2D always-camera-facing pixel sprites!
	if IsleCritterSpriteForgeScript.is_2d_handheld_prop(clean_id):
		return IsleCritterSpriteForgeScript.build_2d_handheld_node(clean_id, paint_ramp, hand_side)
	if catalog == null:
		return null
	var p_ramp: String = paint_ramp.strip_edges()
	if not p_ramp.is_empty() and not catalog.ramp_rows.is_empty() and not catalog.ramp_rows.has(p_ramp):
		p_ramp = ""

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
			# 展开的硬壳书册（暖珊瑚红精装封皮 + 象牙白展开书页 + 核桃木书脊，浅色沙发上高对比易辨认）
			if clean_id == "book":
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.29, 0.41, 0.045), Vector3(-0.12, 0.21, -0.015), "fabric_coral", 0.012, Vector3(-14.0, 18.0, 0.0))
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.29, 0.41, 0.045), Vector3(0.12, 0.21, -0.015), "fabric_coral", 0.012, Vector3(-14.0, -18.0, 0.0))
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.25, 0.36, 0.06), Vector3(-0.11, 0.23, 0.032), "fabric_cream", 0.012, Vector3(-14.0, 18.0, 0.0))
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.25, 0.36, 0.06), Vector3(0.11, 0.23, 0.032), "wall_cream", 0.012, Vector3(-14.0, -18.0, 0.0))
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.09, 0.42, 0.095), Vector3(0.0, 0.21, -0.025), "wood_cedar", 0.015, Vector3(-14.0, 0.0, 0.0))
			else:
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

		"watering_can", "watering_can_flimsy", "watering_can_golden":
			# 园艺长嘴洒水壶（XY平面饱满造型：桶身束腰 + 斜向上长嘴 + 莲蓬花洒头 + 镂空D型拱形提手）
			var can_ramp: String = p_ramp if (not p_ramp.is_empty() and clean_id == "watering_can") else ("wood_oak" if clean_id.ends_with("_flimsy") else ("brass_gold" if clean_id.ends_with("_golden") else "fabric_teal"))
			var rim_ramp: String = "wood_dark" if clean_id.ends_with("_flimsy") else ("wall_butter" if clean_id.ends_with("_golden") else "iron_dark")
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.175, 0.160, Vector3(0.0, 0.02, 0.0), Vector3(0.0, 0.34, 0.0), can_ramp, 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.184, 0.184, Vector3(0.0, 0.02, 0.0), Vector3(0.0, 0.06, 0.0), rim_ramp, 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.170, 0.170, Vector3(0.0, 0.30, 0.0), Vector3(0.0, 0.345, 0.0), rim_ramp, 8)
			# 长嘴与喇叭形花洒莲蓬头
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.052, 0.036, Vector3(0.13, 0.11, 0.0), Vector3(0.37, 0.35, 0.0), can_ramp, 6)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.044, 0.098, Vector3(0.35, 0.33, 0.0), Vector3(0.45, 0.43, 0.0), "brass_gold" if not clean_id.ends_with("_flimsy") else "wood_drift", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.088, 0.088, Vector3(0.44, 0.42, 0.0), Vector3(0.46, 0.44, 0.0), "wall_cream", 8)
			# 清晰镂空的后背+顶弓提手
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.032, 0.032, Vector3(-0.15, 0.10, 0.0), Vector3(-0.24, 0.13, 0.0), rim_ramp, 6)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.032, 0.032, Vector3(-0.24, 0.13, 0.0), Vector3(-0.23, 0.34, 0.0), rim_ramp, 6)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.032, 0.032, Vector3(-0.23, 0.34, 0.0), Vector3(-0.08, 0.42, 0.0), rim_ramp, 6)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.032, 0.032, Vector3(-0.08, 0.42, 0.0), Vector3(0.08, 0.36, 0.0), rim_ramp, 6)

		"fishing_rod", "fishing_rod_flimsy", "fishing_rod_golden":
			# 溪畔弯弓钓竿（+Z朝向水域以配合抛竿动画，缩略图工坊自动侧转76°呈现完整侧面弯弓+纺车轮+垂线红白浮标）
			var is_flimsy_r: bool = clean_id.ends_with("_flimsy")
			var is_gold_r: bool = clean_id.ends_with("_golden")
			var rod_a: String = p_ramp if (not p_ramp.is_empty() and clean_id == "fishing_rod") else ("wood_oak" if is_flimsy_r else ("brass_gold" if is_gold_r else "roof_honey_thatch"))
			var rod_b: String = "wood_drift" if is_flimsy_r else "wall_butter"
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.056, 0.050, Vector3(0.0, -0.06, -0.10), Vector3(0.0, 0.04, 0.04), "wood_dark", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.062, 0.056, Vector3(0.0, 0.04, 0.04), Vector3(0.0, 0.18, 0.24), "wood_cedar" if not is_gold_r else "fabric_coral", 8)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.088, 0.088, 0.070), Vector3(0.0, 0.19, 0.26), "brass_gold", 0.015)
			if not is_flimsy_r:
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.082, 0.082, Vector3(-0.05, 0.06, 0.24), Vector3(0.05, 0.06, 0.24), "brass_gold", 8)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.055, 0.12, 0.055), Vector3(0.0, 0.13, 0.24), "iron_dark", 0.012)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.18, 0.044, 0.044), Vector3(0.075, 0.06, 0.24), "iron_dark", 0.01)
			# 三段自然上扬微弯竿体 + 导环
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.044, 0.032, Vector3(0.0, 0.18, 0.24), Vector3(0.0, 0.56, 0.72), rod_a, 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.032, 0.024, Vector3(0.0, 0.56, 0.72), Vector3(0.0, 0.84, 1.16), rod_a, 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.024, 0.018, Vector3(0.0, 0.84, 1.16), Vector3(0.0, 0.88, 1.46), rod_b, 6)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.068, 0.068, 0.055), Vector3(0.0, 0.42, 0.54), "iron_dark", 0.01)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.060, 0.060, 0.050), Vector3(0.0, 0.74, 1.00), "iron_dark", 0.01)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.056, 0.056, 0.060), Vector3(0.0, 0.88, 1.46), "fabric_coral", 0.012)

		"bug_net", "bug_net_flimsy", "bug_net_golden":
			# 竹节捕虫网（XY平面斜向造型：左下竹柄 + 黄铜套箍 + 宽口连续圆圈 + 蓬松垂坠白纱网袋，手持与图标皆一眼辨认！）
			var shaft_r: String = "brass_gold" if clean_id.ends_with("_golden") else "wood_oak"
			var hoop_r: String = p_ramp if (not p_ramp.is_empty() and clean_id == "bug_net") else ("wood_drift" if clean_id.ends_with("_flimsy") else ("brass_gold" if clean_id.ends_with("_golden") else "foliage_meadow"))
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.046, 0.038, Vector3(-0.40, -0.22, 0.0), Vector3(0.16, 0.34, 0.0), shaft_r, 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.058, 0.058, Vector3(-0.22, -0.04, 0.0), Vector3(-0.18, 0.00, 0.0), "wood_dark", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.054, 0.054, Vector3(-0.02, 0.16, 0.0), Vector3(0.02, 0.20, 0.0), "wood_dark", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.056, 0.052, Vector3(0.12, 0.30, 0.0), Vector3(0.20, 0.38, 0.0), "brass_gold", 8)
			# 12段连续闭合圆捕虫圈（朝镜头微倾展现清晰圆口）
			var h_c := Vector3(0.40, 0.54, 0.0)
			var h_u := Vector3(0.84, 0.44, 0.32).normalized()
			var h_v := Vector3(-0.28, 0.18, 0.94).normalized()
			var h_r := 0.26
			for seg_i in range(12):
				var a0 := float(seg_i) * TAU / 12.0
				var a1 := float((seg_i + 1) % 12) * TAU / 12.0
				var p0 := h_c + (h_u * cos(a0) + h_v * sin(a0)) * h_r
				var p1 := h_c + (h_u * cos(a1) + h_v * sin(a1)) * h_r
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.034, 0.034, p0, p1, hoop_r, 6)
			# 蓬松下垂奶油白网兜（两段弧形收尾，避免死板圆锥）
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.23, 0.18, Vector3(0.40, 0.50, 0.0), Vector3(0.47, 0.24, -0.03), "fabric_cream", 10, "palette", 1)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.18, 0.06, Vector3(0.47, 0.24, -0.03), Vector3(0.54, 0.07, -0.05), "fabric_cream", 10, "palette", 2)

		"camp_axe", "camp_axe_flimsy", "camp_axe_stone", "camp_axe_iron", "camp_axe_golden":
			# 露营斧头（XY平面经典斜柄+向右展开扇形斧刃：微弯硬木柄 + 斧眼套筒 + 宽阔斧面 + 高光锐刃！）
			var is_stone_a: bool = clean_id.ends_with("_flimsy") or clean_id.ends_with("_stone")
			var is_gold_a: bool = clean_id.ends_with("_golden")
			var head_r: String = "stone_field" if is_stone_a else ("brass_gold" if is_gold_a else "iron_dark")
			var edge_r: String = "stone_warm" if is_stone_a else ("wall_butter" if is_gold_a else "stone_slate")
			# 微弯硬木斧柄 + 尾端护托
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.056, 0.048, Vector3(-0.34, -0.22, 0.0), Vector3(-0.08, 0.12, 0.0), "wood_cedar", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.048, 0.046, Vector3(-0.08, 0.12, 0.0), Vector3(0.18, 0.48, 0.0), "wood_cedar", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.066, 0.058, Vector3(-0.37, -0.26, 0.0), Vector3(-0.31, -0.18, 0.0), "wood_dark", 8)
			# 垂直于手柄展开的斧头（绕Z旋转-36°与手柄正交！）
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.18, 0.14, 0.115), Vector3(0.15, 0.44, 0.0), head_r, 0.02, Vector3(0.0, 0.0, -36.0))
			if is_stone_a:
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.20, 0.055, 0.135), Vector3(0.15, 0.44, 0.0), "fabric_ochre", 0.012, Vector3(0.0, 0.0, -36.0))
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.06, 0.17, 0.132), Vector3(0.15, 0.44, 0.0), "fabric_ochre", 0.012, Vector3(0.0, 0.0, -36.0))
			elif not is_gold_a:
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.09, 0.16, 0.105), Vector3(0.22, 0.39, 0.0), "roof_berry_red", 0.015, Vector3(0.0, 0.0, -36.0))
			# 宽大扇形斧颊 + 亮色锋利刃口
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.20, 0.28, 0.086), Vector3(0.30, 0.33, 0.0), head_r, 0.022, Vector3(0.0, 0.0, -36.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.085, 0.35, 0.056), Vector3(0.41, 0.25, 0.0), edge_r, 0.014, Vector3(0.0, 0.0, -36.0), "palette", 0)

		"shovel", "shovel_flimsy", "shovel_golden":
			# 园艺尖头铲（XY平面45°清晰剪影：左下镂空珊瑚D型握把 + 橡木长柄 + 金属踏肩 + 宽阔尖头桃心铲斗！）
			var blade_r: String = "wood_cedar" if clean_id.ends_with("_flimsy") else ("brass_gold" if clean_id.ends_with("_golden") else "iron_dark")
			var grip_r: String = p_ramp if (not p_ramp.is_empty() and clean_id == "shovel") else ("wood_dark" if clean_id.ends_with("_flimsy") else ("brass_gold" if clean_id.ends_with("_golden") else "roof_berry_red"))
			var trim_r: String = "wood_oak" if clean_id.ends_with("_flimsy") else ("wall_butter" if clean_id.ends_with("_golden") else "stone_slate")
			# 镂空D型握把（清晰可见中间空洞）
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.032, 0.032, Vector3(-0.49, -0.31, 0.0), Vector3(-0.31, -0.49, 0.0), grip_r, 6)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.028, 0.028, Vector3(-0.48, -0.32, 0.0), Vector3(-0.35, -0.25, 0.0), grip_r, 6)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.028, 0.028, Vector3(-0.32, -0.48, 0.0), Vector3(-0.25, -0.35, 0.0), grip_r, 6)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.034, 0.034, Vector3(-0.35, -0.25, 0.0), Vector3(-0.25, -0.35, 0.0), grip_r, 6)
			# 主木杆 + 金属套筒
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.044, 0.040, Vector3(-0.30, -0.30, 0.0), Vector3(0.14, 0.14, 0.0), "wood_oak", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.052, 0.052, Vector3(0.06, 0.06, 0.0), Vector3(0.16, 0.16, 0.0), trim_r, 8)
			# 宽大金属踏肩 + 宽阔凹面尖头铲斗（绕Z=-45°使宽铲面正对视角！）
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.32, 0.068, 0.088), Vector3(0.16, 0.16, 0.0), trim_r, 0.015, Vector3(0.0, 0.0, -45.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.28, 0.26, 0.062), Vector3(0.28, 0.28, 0.0), blade_r, 0.022, Vector3(0.0, 0.0, -45.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.20, 0.20, 0.052), Vector3(0.41, 0.41, 0.0), blade_r, 0.016, Vector3(0.0, 0.0, 0.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.06, 0.24, 0.072), Vector3(0.29, 0.29, 0.01), trim_r, 0.012, Vector3(0.0, 0.0, -45.0))

		"slingshot", "slingshot_golden":
			# 树杈弹弓（XY平面饱满对称Y叉 + 青绿缠把 + 紧绷珊瑚红双皮筋 + 皮革弹兜）
			var fork_r: String = "brass_gold" if clean_id.ends_with("_golden") else "wood_cedar"
			var sling_grip: String = p_ramp if (not p_ramp.is_empty() and clean_id == "slingshot") else "fabric_teal"
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.054, 0.048, Vector3(0.0, -0.08, 0.0), Vector3(0.0, 0.22, 0.0), fork_r, 8)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.12, 0.13, 0.12), Vector3(0.0, 0.06, 0.0), sling_grip, 0.018)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.046, 0.038, Vector3(0.0, 0.20, 0.0), Vector3(-0.22, 0.54, 0.0), fork_r, 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.046, 0.038, Vector3(0.0, 0.20, 0.0), Vector3(0.22, 0.54, 0.0), fork_r, 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.022, 0.020, Vector3(-0.21, 0.50, 0.0), Vector3(-0.05, 0.48, -0.07), "fabric_coral", 6)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.022, 0.020, Vector3(0.21, 0.50, 0.0), Vector3(0.05, 0.48, -0.07), "fabric_coral", 6)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.11, 0.09, 0.065), Vector3(0.0, 0.48, -0.07), "wood_dark", 0.014)

		"vault_pole":
			# 跨河竹节撑杆（XY平面45°修长撑杆 + 3道竹节环 + 鲜明珊瑚红握把缠带 + 双端黄铜包头与圆头垫）
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.046, 0.040, Vector3(-0.48, -0.34, 0.0), Vector3(0.50, 0.64, 0.0), "wall_butter", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.060, 0.060, Vector3(-0.10, 0.04, 0.0), Vector3(0.12, 0.26, 0.0), "fabric_coral", 8)
			for t_node in [0.22, 0.76]:
				var pn := Vector3(-0.48, -0.34, 0.0).lerp(Vector3(0.50, 0.64, 0.0), t_node)
				var pd := Vector3(0.028, 0.028, 0.0)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.056, 0.056, pn - pd, pn + pd, "wood_dark", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.062, 0.058, Vector3(-0.52, -0.38, 0.0), Vector3(-0.44, -0.30, 0.0), "brass_gold", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.058, 0.066, Vector3(0.46, 0.60, 0.0), Vector3(0.54, 0.68, 0.0), "brass_gold", 8)

		"ladder":
			# 便携杉木爬梯（XY平面微斜-14°正对镜头：清晰双侧杉木长梁 + 四级厚实橡木扁横档 + 镂空梯格 + 黄铜铆钉！）
			var ang_l := deg_to_rad(-14.0)
			var u_l := Vector3(-sin(ang_l), cos(ang_l), 0.0)
			var v_l := Vector3(cos(ang_l), sin(ang_l), 0.0)
			var lc := Vector3(0.04, 0.38, 0.0)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.082, 1.04, 0.082), lc - v_l * 0.22, "wood_cedar", 0.016, Vector3(0.0, 0.0, -14.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.082, 1.04, 0.082), lc + v_l * 0.22, "wood_cedar", 0.016, Vector3(0.0, 0.0, -14.0))
			for r_i in range(4):
				var t_r := -0.34 + float(r_i) * 0.225
				var rp := lc + u_l * t_r
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.40, 0.072, 0.068), rp, "wood_oak", 0.012, Vector3(0.0, 0.0, -14.0))
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.032, 0.046, 0.046), rp - v_l * 0.26, "brass_gold", 0.008, Vector3(0.0, 0.0, -14.0))
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.032, 0.046, 0.046), rp + v_l * 0.26, "brass_gold", 0.008, Vector3(0.0, 0.0, -14.0))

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
			# 手持红苹果 / 樱桃番茄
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

		"acoustic_guitar":
			# Carbon M6 §1.2 原声云杉木吉他（8字共鸣箱 + 胡桃音孔 + 绯红护板 + 黄铜弦钮 + 奶油琴弦）
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.36, 0.28, 0.11), Vector3(-0.10, 0.16, 0.08), "wood_oak", 0.045, Vector3(0.0, 0.0, -22.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.27, 0.22, 0.105), Vector3(0.08, 0.26, 0.08), "wood_oak", 0.038, Vector3(0.0, 0.0, -22.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.38, 0.29, 0.06), Vector3(-0.10, 0.16, 0.04), "wood_cedar", 0.045, Vector3(0.0, 0.0, -22.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.11, 0.11, 0.12), Vector3(0.01, 0.22, 0.085), "wood_dark", 0.035)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.10, 0.07, 0.118), Vector3(-0.04, 0.15, 0.085), "roof_berry_red", 0.02, Vector3(0.0, 0.0, -22.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.09, 0.035, 0.12), Vector3(-0.14, 0.13, 0.086), "wood_dark", 0.008, Vector3(0.0, 0.0, -22.0))
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.038, 0.032, Vector3(0.16, 0.31, 0.08), Vector3(0.48, 0.49, 0.08), "wood_dark", 6)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.13, 0.07, 0.04), Vector3(0.53, 0.52, 0.08), "wood_cedar", 0.01, Vector3(0.0, 0.0, -22.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.09, 0.02, 0.05), Vector3(0.53, 0.56, 0.08), "brass_gold", 0.004, Vector3(0.0, 0.0, -22.0))
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.012, 0.010, Vector3(-0.12, 0.14, 0.14), Vector3(0.49, 0.50, 0.11), "wall_cream", 4)

		"spring_lantern_hand":
			# 春节红金宫灯提灯（长胡桃提杆向外探出 + 饱满绯红雕花宫灯 + 暖金窗光内芯 + 黄铜上下盖 + 流苏 + 实时暖光源）
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.036, 0.030, Vector3(0.0, 0.02, 0.0), Vector3(0.24, 0.56, 0.44), "wood_dark", 8)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.026, 0.026, Vector3(0.24, 0.56, 0.44), Vector3(0.24, 0.44, 0.44), "brass_gold", 6)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.06, 0.22), Vector3(0.24, 0.42, 0.44), "brass_gold", 0.015)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.32, 0.30, 0.32), Vector3(0.24, 0.25, 0.44), "roof_berry_red", 0.07)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.34, 0.19, 0.19), Vector3(0.24, 0.25, 0.44), "window_night", 0.03)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.19, 0.19, 0.34), Vector3(0.24, 0.25, 0.44), "window_night", 0.03)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.06, 0.22), Vector3(0.24, 0.08, 0.44), "brass_gold", 0.015)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.030, 0.056, Vector3(0.24, 0.06, 0.44), Vector3(0.24, -0.14, 0.44), "brass_gold", 6)
			attach_light = {"color": Color("#FF9458"), "energy": 1.45, "range": 5.8}

		"glow_lightstick":
			# 跨年荧光应援棒（胡桃握柄 + 黄铜护环 + 莹绿发光棒体 + 奶油顶珠 + 实时荧光光源）
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.040, 0.036, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.22, 0.06), "wood_dark", 8)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.12, 0.05, 0.12), Vector3(0.0, 0.23, 0.06), "brass_gold", 0.015)
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.058, 0.054, Vector3(0.0, 0.25, 0.06), Vector3(0.0, 0.62, 0.16), "fabric_teal", 10)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.10, 0.18, 0.10), Vector3(0.0, 0.44, 0.11), "window_night", 0.03)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.08, 0.07, 0.08), Vector3(0.0, 0.64, 0.17), "wall_cream", 0.02)
			attach_light = {"color": Color("#9CF2C4"), "energy": 1.15, "range": 4.5}

		"pinwheel":
			# 仲夏彩绘小风车
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.024, 0.020, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.46, 0.12), "wood_oak", 6)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.36, 0.10, 0.045), Vector3(0.0, 0.48, 0.16), "fabric_coral", 0.015, Vector3(0.0, 0.0, 35.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.10, 0.36, 0.045), Vector3(0.0, 0.48, 0.16), "fabric_teal", 0.015, Vector3(0.0, 0.0, 35.0))
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.08, 0.08, 0.07), Vector3(0.0, 0.48, 0.18), "brass_gold", 0.02)

		"uchiwa_fan":
			# 仲夏竹柄团扇
			UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.028, 0.024, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.24, 0.06), "wood_oak", 6)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.34, 0.32, 0.045), Vector3(0.0, 0.42, 0.10), "fabric_teal", 0.08)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.20, 0.18, 0.055), Vector3(0.0, 0.42, 0.10), "wall_cream", 0.04)

		"gift_sack":
			# 雪铃星夜礼物袋
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.36, 0.34, 0.30), Vector3(0.0, 0.18, 0.12), "roof_berry_red", 0.08)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.24, 0.07, 0.22), Vector3(0.0, 0.34, 0.12), "brass_gold", 0.02)
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.28, 0.10, 0.24), Vector3(0.0, 0.41, 0.12), "wall_cream", 0.03)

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

	if clean_id.begins_with("fishing_rod"):
		var rod_tip := Node3D.new()
		rod_tip.name = "RodTipAnchor"
		rod_tip.position = Vector3(0.0, 0.88, 1.46)
		root.add_child(rod_tip)
		var lure_ctx: UgcProceduralAssetBuilder.BuildCtx = UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		UgcProceduralAssetBuilder.add_tapered_limb(lure_ctx, 0.026, 0.022, Vector3(0.0, 0.88, 1.46), Vector3(0.0, 0.44, 1.46), "iron_dark", 6)
		UgcProceduralAssetBuilder.add_chamfer_box(lure_ctx, Vector3(0.145, 0.115, 0.145), Vector3(0.0, 0.42, 1.46), "fabric_coral", 0.032)
		UgcProceduralAssetBuilder.add_chamfer_box(lure_ctx, Vector3(0.130, 0.095, 0.130), Vector3(0.0, 0.33, 1.46), "wall_cream", 0.028)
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
