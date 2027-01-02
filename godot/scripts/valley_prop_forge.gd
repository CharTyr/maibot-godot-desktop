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
	"vault_pole",
	"ladder",
	"star_wand",
	"spring_lantern_hand",
	"glow_lightstick",
	"pinwheel",
	"uchiwa_fan",
	"gift_sack",
	"apple_fruit",
	"berry_fruit",
	"carrot_crop",
	"radish_crop",
	"caught_fish",
	"acoustic_guitar"
]

const MAX_BUBBLE_TEX_CACHE: int = 64
const MAX_HANDHELD_MESH_CACHE: int = 64

static var _metrics_loaded: bool = false
static var _atlas_img_loaded: bool = false
static var _atlas_img: Image = null
static var _atlas_glyphs: Dictionary = {}
static var _atlas_cell_w: int = 14
static var _atlas_cell_h: int = 15
static var _atlas_cols: int = 64
static var _bubble_tex_cache: Dictionary = {}
static var _handheld_mesh_cache: Dictionary = {}


static func _ensure_glyph_metrics() -> void:
	if _metrics_loaded:
		return
	_metrics_loaded = true
	var json_path: String = "res://assets/fonts/fusion_bubble_atlas_12px.json"
	if FileAccess.file_exists(json_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
		if parsed is Dictionary:
			var d: Dictionary = parsed
			_atlas_cell_w = int(d.get("cell_w", 13))
			_atlas_cell_h = int(d.get("cell_h", 13))
			_atlas_cols = int(d.get("cols", 64))
			_atlas_glyphs = d.get("glyphs", {})


static func _ensure_glyph_atlas_img() -> void:
	if _atlas_img_loaded:
		return
	_atlas_img_loaded = true
	var png_path: String = "res://assets/fonts/fusion_bubble_atlas_12px.png"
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


static func release_glyph_atlas() -> void:
	_atlas_img = null
	_atlas_img_loaded = false
	_bubble_tex_cache.clear()


static func clear_caches() -> void:
	release_glyph_atlas()
	_handheld_mesh_cache.clear()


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


static func _wish_cloud_interior(x: int, y: int, w: int, h: int) -> bool:
	return (
		_wish_cloud_contains(x, y, w, h)
		and _wish_cloud_contains(x - 1, y, w, h)
		and _wish_cloud_contains(x + 1, y, w, h)
		and _wish_cloud_contains(x, y - 1, w, h)
		and _wish_cloud_contains(x, y + 1, w, h)
	)


static func _prepare_bubble_layout(emote_id: String, text_str: String, style_tone: String, load_atlas_img: bool) -> Dictionary:
	var raw_emote: String = emote_id.strip_edges().to_lower()
	var is_wish: bool = raw_emote.begins_with("wish:")
	var clean_emote: String = raw_emote.substr(5).strip_edges() if is_wish else raw_emote
	if clean_emote in ["sparkle", "joy"]:
		clean_emote = "star" if is_wish else "happy"
	elif clean_emote in ["tea", "cup"]:
		clean_emote = "coffee"
	elif clean_emote in ["water", "garden"]:
		clean_emote = "flower"
	var has_icon: bool = EMOTE_ICONS_11X11.has(clean_emote)
	var clean_text: String = text_str.strip_edges()
	if clean_text.length() > 12:
		clean_text = clean_text.substr(0, 12)

	if not has_icon and clean_text.is_empty():
		clean_emote = "star" if is_wish else "happy"
		has_icon = true

	var chosen_style: String = infer_style_for_emote(clean_emote, style_tone)
	var text_w: int = 0
	var glyph_runs: Array[Dictionary] = []
	if not clean_text.is_empty():
		_ensure_glyph_metrics()
		if load_atlas_img:
			_ensure_glyph_atlas_img()
		if (not load_atlas_img) or _atlas_img != null:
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
	return {
		"is_wish": is_wish,
		"clean_emote": clean_emote,
		"has_icon": has_icon,
		"clean_text": clean_text,
		"style": chosen_style,
		"glyph_runs": glyph_runs,
		"icon_w": icon_w,
		"gap_w": gap_w,
		"content_w": content_w,
		"box_w": box_w,
		"box_h": box_h,
		"tail_h": tail_h,
		"total_h": box_h + tail_h,
	}


static func measure_bubble_px(emote_id: String, text_str: String, style_tone: String = "") -> Dictionary:
	## Fast zero-raster measurement for HUD-delegated bubbles (never loads the 5.5–11 MB RGBA8 glyph atlas PNG).
	var lay: Dictionary = _prepare_bubble_layout(emote_id, text_str, style_tone, false)
	return {
		"texture": null,
		"width_px": int(lay["box_w"]),
		"height_px": int(lay["total_h"]),
		"emote": String(lay["clean_emote"]),
		"text": String(lay["clean_text"]),
		"style": String(lay["style"])
	}


static func build_bubble_texture(emote_id: String, text_str: String, style_tone: String = "", skip_raster: bool = false) -> Dictionary:
	if skip_raster:
		return measure_bubble_px(emote_id, text_str, style_tone)
	var lay: Dictionary = _prepare_bubble_layout(emote_id, text_str, style_tone, true)
	var is_wish: bool = bool(lay["is_wish"])
	var clean_emote: String = String(lay["clean_emote"])
	var has_icon: bool = bool(lay["has_icon"])
	var clean_text: String = String(lay["clean_text"])
	var chosen_style: String = String(lay["style"])
	var glyph_runs: Array = lay["glyph_runs"]
	var icon_w: int = int(lay["icon_w"])
	var gap_w: int = int(lay["gap_w"])
	var content_w: int = int(lay["content_w"])
	var box_w: int = int(lay["box_w"])
	var box_h: int = int(lay["box_h"])
	var tail_h: int = int(lay["tail_h"])
	var total_h: int = int(lay["total_h"])

	var cache_key: String = "%s|%s|%s|%s" % ["w" if is_wish else "s", clean_emote, clean_text, chosen_style]
	if _bubble_tex_cache.has(cache_key):
		return {
			"texture": _bubble_tex_cache[cache_key],
			"width_px": box_w,
			"height_px": total_h,
			"emote": clean_emote,
			"text": clean_text,
			"style": chosen_style
		}

	var st_cfg: Dictionary = BUBBLE_STYLES.get(chosen_style, BUBBLE_STYLES["cream"])
	var col_bg: Color = st_cfg["bg"]
	var col_bevel: Color = st_cfg["bevel"]

	var img: Image = Image.create_empty(box_w, total_h, false, Image.FORMAT_RGBA8)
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
				if not _wish_cloud_interior(x, y, box_w, box_h):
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
					if is_wish and not _wish_cloud_interior(dst_x, dst_y, box_w, box_h):
						continue
					var a_val: float = _atlas_img.get_pixel(src_x0 + gx, src_y0 + gy).a
					if a_val > 0.5:
						img.set_pixel(dst_x, dst_y, INK_OUTLINE)
			cur_x += g_adv

	var tex: ImageTexture = ImageTexture.create_from_image(img)
	if _bubble_tex_cache.size() >= MAX_BUBBLE_TEX_CACHE:
		_bubble_tex_cache.clear()
	_bubble_tex_cache[cache_key] = tex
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
	if clean_id == "camp_axe":
		clean_id = "camp_axe_iron"
	elif clean_id == "caught_fish":
		clean_id = "caught_fish_teal"
	# All 26 voxel handhelds (19 tools, 5 festival handhelds & 2 rain umbrellas) render as true 3D voxel models matching VoxelActorRig!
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

	var attach_light: Dictionary = {}
	if clean_id in ["hand_lantern", "lantern"]:
		attach_light = {"color": Color("#FFCC7A"), "energy": 0.46, "range": 3.4}

	var mesh_cache_key: String = "%d|%s" % [catalog.get_instance_id(), clean_id]
	var arr_mesh: ArrayMesh = _handheld_mesh_cache.get(mesh_cache_key, null) as ArrayMesh
	if arr_mesh == null:
		var ctx: UgcProceduralAssetBuilder.BuildCtx = UgcProceduralAssetBuilder.BuildCtx.new(catalog)

		match clean_id:
			"coffee_cup", "tea_cup":
				# 奶油白瓷碟 + 拿铁马克杯 + 深烘咖啡液面 + 精致杯耳
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.42, 0.07, 0.42), Vector3(0.0, 0.035, 0.0), "wall_cream", 0.02)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.28, 0.30, 0.28), Vector3(0.0, 0.21, 0.0), "fabric_coral" if clean_id == "coffee_cup" else "wall_sage", 0.03)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.22, 0.05, 0.22), Vector3(0.0, 0.35, 0.0), "wood_dark", 0.01)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.10, 0.18, 0.07), Vector3(0.18, 0.21, 0.0), "wall_cream", 0.015)

			"cafe_takeout_coffee", "cafe_takeout_tide":
				# 潮音深烘拼配外带杯：象牙纸杯 + 深海蓝隔热杯套 + 深咖防洒饮口盖 + 黄铜杯塞
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.095, 0.132, Vector3(0.0, 0.01, 0.0), Vector3(0.0, 0.35, 0.0), "wall_cream", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.112, 0.125, Vector3(0.0, 0.11, 0.0), Vector3(0.0, 0.25, 0.0), "fabric_navy", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.138, 0.142, Vector3(0.0, 0.34, 0.0), Vector3(0.0, 0.39, 0.0), "wood_dark", 10)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.045, 0.024, 0.032), Vector3(0.05, 0.40, 0.04), "brass_gold", 0.006)

			"cafe_takeout_oat":
				# 海盐燕麦拿铁外带杯：三层分层冰杯（深烘底 + 燕麦奶 + 海盐奶盖）+ 透明拱盖 + 纸吸管
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.092, 0.106, Vector3(0.0, 0.01, 0.0), Vector3(0.0, 0.13, 0.0), "wood_cedar", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.106, 0.122, Vector3(0.0, 0.13, 0.0), Vector3(0.0, 0.26, 0.0), "wood_drift", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.122, 0.132, Vector3(0.0, 0.26, 0.0), Vector3(0.0, 0.33, 0.0), "wall_cream", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.130, 0.072, Vector3(0.0, 0.33, 0.0), Vector3(0.0, 0.42, 0.0), "wall_sky", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.016, 0.016, Vector3(0.01, 0.34, 0.0), Vector3(0.055, 0.56, -0.02), "fabric_ochre", 6)

			"cafe_takeout_citrus":
				# 蜜柑手冲外带杯：琥珀柑橘冷萃杯 + 奶油纸环 + 蜜柑切片装饰 + 青绿吸管
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.096, 0.128, Vector3(0.0, 0.01, 0.0), Vector3(0.0, 0.32, 0.0), "fabric_ochre", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.114, 0.124, Vector3(0.0, 0.12, 0.0), Vector3(0.0, 0.22, 0.0), "wall_cream", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.132, 0.136, Vector3(0.0, 0.32, 0.0), Vector3(0.0, 0.36, 0.0), "fabric_cream", 10)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.11, 0.11, 0.032), Vector3(-0.08, 0.37, 0.05), "roof_terracotta", 0.022, Vector3(14.0, 0.0, -24.0))
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.016, 0.016, Vector3(0.015, 0.33, 0.0), Vector3(0.055, 0.54, -0.02), "foliage_meadow", 6)

			"cafe_takeout_mocha":
				# 蔗香琥珀摩卡外带杯：陶红隔热杯套 + 高耸双层鲜奶油塔 + 肉桂棒
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.094, 0.128, Vector3(0.0, 0.01, 0.0), Vector3(0.0, 0.31, 0.0), "wall_cream", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.112, 0.124, Vector3(0.0, 0.11, 0.0), Vector3(0.0, 0.24, 0.0), "roof_terracotta", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.122, 0.088, Vector3(0.0, 0.31, 0.0), Vector3(0.0, 0.40, 0.0), "fabric_cream", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.082, 0.028, Vector3(0.0, 0.40, 0.0), Vector3(0.0, 0.47, 0.0), "wall_cream", 8)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.018, 0.018, Vector3(0.03, 0.36, 0.02), Vector3(0.095, 0.51, 0.03), "wood_cedar", 6)

			"cafe_blend_tide":
				# 堂食 1：深海蓝骨瓷意式杯碟 + 黄铜杯耳与小勺
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.18, 0.24, Vector3(0.0, 0.01, 0.0), Vector3(0.0, 0.05, 0.0), "wall_cream", 12)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.098, 0.142, Vector3(0.0, 0.05, 0.0), Vector3(0.0, 0.24, 0.0), "fabric_navy", 12)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.124, 0.124, Vector3(0.0, 0.22, 0.0), Vector3(0.0, 0.245, 0.0), "wood_dark", 10)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.08, 0.12, 0.035), Vector3(0.155, 0.15, 0.0), "brass_gold", 0.01)

			"cafe_oat_latte":
				# 堂食 2：软木杯垫上的三层海盐燕麦玻璃高脚拿铁杯 + 焦糖饼干棒
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.16, 0.16, Vector3(0.0, 0.01, 0.0), Vector3(0.0, 0.04, 0.0), "wood_oak", 12)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.10, 0.114, Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.16, 0.0), "wood_cedar", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.114, 0.128, Vector3(0.0, 0.16, 0.0), Vector3(0.0, 0.29, 0.0), "wood_drift", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.128, 0.136, Vector3(0.0, 0.29, 0.0), Vector3(0.0, 0.36, 0.0), "wall_cream", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.018, 0.018, Vector3(0.04, 0.32, 0.0), Vector3(0.095, 0.48, -0.02), "fabric_ochre", 6)

			"cafe_citrus_brew":
				# 堂食 3：橡木方托上的蜜柑琥珀手冲壶杯 + 鲜橙片与薄荷叶
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.32, 0.04, 0.32), Vector3(0.0, 0.02, 0.0), "wood_oak", 0.012)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.15, 0.118, Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.23, 0.0), "fabric_ochre", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.112, 0.138, Vector3(0.0, 0.23, 0.0), Vector3(0.0, 0.30, 0.0), "wall_butter", 10)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.075, 0.13, 0.032), Vector3(0.15, 0.16, 0.0), "wood_dark", 0.01)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.12, 0.12, 0.03), Vector3(-0.095, 0.31, 0.04), "roof_terracotta", 0.022, Vector3(16.0, 0.0, -28.0))
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.08, 0.03, 0.055), Vector3(0.045, 0.31, -0.04), "foliage_meadow", 0.008)

			"cafe_cane_mocha":
				# 堂食 4：圆润红陶马克杯 + 奶油顶 + 可可威化与肉桂棒
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.122, 0.148, Vector3(0.0, 0.02, 0.0), Vector3(0.0, 0.28, 0.0), "roof_terracotta", 12)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.082, 0.135, 0.038), Vector3(0.168, 0.16, 0.0), "roof_terracotta", 0.012)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.134, 0.092, Vector3(0.0, 0.28, 0.0), Vector3(0.0, 0.37, 0.0), "fabric_cream", 10)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.086, 0.03, Vector3(0.0, 0.37, 0.0), Vector3(0.0, 0.44, 0.0), "wall_cream", 8)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.06, 0.07, 0.02), Vector3(-0.05, 0.41, 0.03), "wood_dark", 0.006)
				UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.018, 0.018, Vector3(0.04, 0.34, -0.01), Vector3(0.095, 0.49, -0.02), "wood_cedar", 6)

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

			_:
				# 通用精致木礼盒回退，保证任意自定义 prop_id 永不报错
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.34, 0.28, 0.34), Vector3(0.0, 0.14, 0.0), "wood_oak", 0.025)
				UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.36, 0.08, 0.10), Vector3(0.0, 0.28, 0.0), "fabric_coral", 0.015)

		arr_mesh = ArrayMesh.new()
		for slot_k in ["palette", "glass", "foliage"]:
			if int(ctx.counts[slot_k]) > 0:
				var st: SurfaceTool = ctx.sts[slot_k]
				st.index()
				var s_idx: int = arr_mesh.get_surface_count()
				st.commit(arr_mesh)
				var mat: ShaderMaterial = catalog.get_surface_material(slot_k, "warm", {}, false)
				arr_mesh.surface_set_material(s_idx, mat)

		if _handheld_mesh_cache.size() >= MAX_HANDHELD_MESH_CACHE:
			_handheld_mesh_cache.clear()
		_handheld_mesh_cache[mesh_cache_key] = arr_mesh

	var root: Node3D = Node3D.new()
	root.name = "HandheldProp_" + clean_id
	root.scale = Vector3.ONE * 1.22
	root.set_meta("prop_id", clean_id)
	root.set_meta("hand_side", -1 if hand_side < 0 else 1)

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = arr_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)

	if not attach_light.is_empty():
		var omni: OmniLight3D = OmniLight3D.new()
		omni.light_color = attach_light["color"]
		omni.light_energy = float(attach_light["energy"])
		omni.omni_range = float(attach_light["range"])
		omni.omni_attenuation = 1.45
		omni.position = Vector3(0.0, 0.24, 0.12)
		root.add_child(omni)

	return root
