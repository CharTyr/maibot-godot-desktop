extends RefCounted
## 48 × 46 分体四肢、独立鞋履与关节合成器（参照 Nano Banana Q 版二头身正/斜/纯侧及迈步持物原稿）。
## 负责把角色的手臂（远/近侧 + 待机/反相摆臂/前举握持）与下肢（左右腿 + 6 款可穿脱鞋履）
## 从躯干模板中彻底拆出，按物理遮挡层级合成静态帧、12 相位分体步态帧与持物帧。

const Ink = preload("res://scripts/valley_character_ink.gd")
const NBGarments = preload("res://scripts/valley_character_nb_garments.gd")

const SHOES_NAMES := ["经典短靴", "帆布球鞋", "学院搭扣", "晴雨胶靴", "海风凉鞋", "轻盈赤足", "中筒骑士靴", "长袜小皮鞋", "泡泡袜厚底", "系带马丁靴", "踝带细跟鞋", "荷叶袜玛丽珍", "条纹袜白短靴", "双齿木屐", "雪地靴", "毛绒拖鞋", "绑带凉鞋"]
const SHOES_SLOTS := ["", "shoes_canvas", "shoes_maryjane", "shoes_rain", "shoes_sandals", "shoes_barefoot", "shoes_mid_boots", "shoes_knee_socks", "shoes_starcat", "shoes_lace_boots", "shoes_heels", "shoes_whale_maid", "shoes_silver_rose", "shoes_geta", "shoes_snow_boots", "shoes_slippers", "shoes_lace_sandals"]
const BASE_SHOES_ID := "shoes_boots"

enum ArmMode {
	IDLE = 0,
	SWING_FWD = 1,
	SWING_BACK = 2,
	HOLD = 3,
	HOLD_HIGH = 4,
}

# 12 相位步态参数（0..5 左/远腿摆动，6..11 右/近腿摆动；接触脚底行严格锚定 y=45）
const POSES := 12
const TORSO_PRESS := [1, 1, 0, 0, 0, 1]
const HEAD_PRESS := [1, 1, 1, 0, 0, 0]
const BACK_HAIR_PRESS := [0, 1, 1, 1, 0, 0]
const LIFT_FRONT := [0, 1, 2, 3, 2, 1]
const LIFT_PROFILE := [0, 1, 2, 2, 1, 0]
const REACH_PROFILE := [-3, -2, -1, 0, 1, 2, 3, 2, 1, 0, -1, -2]
const REACH_DIAG := [-2, -2, -1, 0, 1, 2, 2, 2, 1, 0, -1, -2]
const ARM_SWING_SIDE := [2, 2, 1, 0, -1, -2, -2, -2, -1, 0, 1, 2]
const ARM_SWING_VERT := [1, 1, 0, -1, -1, 0, -1, -1, 0, 1, 1, 0]

const SOCK_COLORS := [Color("#a8a8a8"), Color("#cccccc"), Color("#e7e7e4"), Color("#f6f6f3")]
const RUBBER_WHITE := [Color("#4A3638"), Color("#B8B2AC"), Color("#E6E2DC"), Color("#FAF8F4")]
# 与 IsleTownHall.FLAG_PALETTE_HEX 严格一一对齐，确保「图案工坊画布 -> 衣装/帽饰 -> 地砖 -> 岛旗」100% 所见即所得!
const UGC_PALETTE_HEX := [
	"#FAF4E6", "#F2DFAB", "#E5816E", "#D26563",
	"#DFB553", "#95B04C", "#68AEA8", "#9CCEE8",
	"#5E7EB2", "#A199B9", "#EED1C6", "#C99862",
	"#876652", "#94A0B0", "#583733", "#422A2D",
]


static func _darken_warm(col: Color, amt: float) -> Color:
	if col.a < 0.5:
		return col
	var d := col.darkened(amt)
	if d.r8 == 0 and d.g8 == 0 and d.b8 == 0:
		return Color(30.0 / 255.0, 20.0 / 255.0, 23.0 / 255.0, col.a)
	return Color(maxf(d.r, 30.0 / 255.0), maxf(d.g, 20.0 / 255.0), maxf(d.b, 23.0 / 255.0), col.a)


static func _darken_palette(pal: Array, amt: float) -> Array:
	var out := []
	for c in pal:
		out.append(_darken_warm(c as Color, amt))
	return out


static func _shift_palette_darker(pal: Array) -> Array:
	if pal.size() >= 4:
		return [pal[0], pal[0], pal[1], pal[2]]
	return _darken_palette(pal, 0.12)


# ==============================================================================
# 1. 独立下肢与鞋履部件（支持单腿独立绘制与步态位移，绝不裁切上衣/裙摆）
# ==============================================================================

static func _stamp_shoe_front_single(
	img: Image,
	x0: int,
	y_ankle: int,
	is_right: bool,
	shoes_style: int,
	boot_pal: Array,
	skin_pal: Array,
	long_pants: bool,
	lower_pal: Array,
	is_back: bool
) -> void:
	# x0 为 5px 靴槽起点 (y_ankle 默认为 41, 底行 y=45)
	var leg_pal: Array = lower_pal if long_pants else skin_pal
	# y=41 大腿/裤脚
	if long_pants:
		Ink.stamp(img, ["02220"], leg_pal, x0, y_ankle)
	else:
		Ink.stamp(img, ["03320" if not is_right else "02330"], skin_pal, x0, y_ankle)

	match shoes_style:
		5: # 轻盈赤足 (裸足)
			if long_pants:
				Ink.stamp(img, ["01210"], lower_pal, x0, y_ankle + 1)
			else:
				Ink.stamp(img, ["03320"], skin_pal, x0, y_ankle + 1)
			Ink.stamp(img, ["03320", "03320", ".000."], skin_pal, x0, y_ankle + 2)
		4: # 海风凉鞋 (露趾凉鞋)
			if long_pants:
				Ink.stamp(img, ["01210"], lower_pal, x0, y_ankle + 1)
			else:
				Ink.stamp(img, ["03320"], skin_pal, x0, y_ankle + 1)
			Ink.stamp(img, ["02210"], boot_pal, x0, y_ankle + 2)
			Ink.stamp(img, ["03230" if not is_back else "02120"], skin_pal if not is_back else boot_pal, x0, y_ankle + 3)
			Ink.stamp(img, [".000."], boot_pal, x0, y_ankle + 4)
		2: # 学院搭扣鞋 (露出白短袜 + 浅口搭扣皮鞋)
			Ink.stamp(img, ["03320" if not long_pants else "01210"], SOCK_COLORS if not long_pants else lower_pal, x0, y_ankle + 1)
			Ink.stamp(img, ["03320"], SOCK_COLORS, x0, y_ankle + 2)
			Ink.stamp(img, ["02120", ".000."], boot_pal, x0, y_ankle + 3)
		1: # 帆布球鞋 (白袜 + 彩色鞋帮 + 奶油白鞋头胶底)
			Ink.stamp(img, ["03320" if not long_pants else "01210"], SOCK_COLORS if not long_pants else lower_pal, x0, y_ankle + 1)
			Ink.stamp(img, ["02320"], boot_pal, x0, y_ankle + 2)
			Ink.stamp(img, ["03320" if not is_back else "02120"], RUBBER_WHITE if not is_back else boot_pal, x0, y_ankle + 3)
			Ink.stamp(img, [".000."], RUBBER_WHITE, x0, y_ankle + 4)
		3: # 晴雨胶靴 (高筒亮面雨靴，筒口高 1px 带亮边)
			Ink.stamp(img, ["03320"], boot_pal, x0, y_ankle + 1)
			Ink.stamp(img, ["02320", "02120", ".000."], boot_pal, x0, y_ankle + 2)
		_: # 0: 经典短靴 (与四叶草正/背面 46px 原稿像素严丝合缝对齐)
			if is_back:
				var back_sock := [boot_pal[0], SOCK_COLORS[1], SOCK_COLORS[2], SOCK_COLORS[3]]
				Ink.stamp(img, ["03330" if not long_pants else "02220"], skin_pal if not long_pants else lower_pal, x0, y_ankle + 1)
				Ink.stamp(img, ["03330" if not long_pants else "01210"], back_sock if not long_pants else lower_pal, x0, y_ankle + 2)
				Ink.stamp(img, ["02220", ".000."], boot_pal, x0, y_ankle + 3)
			else:
				if not long_pants:
					Ink.stamp(img, ["03330"], SOCK_COLORS, x0, y_ankle)
				Ink.stamp(img, ["01120" if not is_right else "02120", "02120", "02220", ".000."], boot_pal, x0, y_ankle + 1)


static func _stamp_shoe_diag_single(
	img: Image,
	x0: int,
	y_ankle: int,
	is_far: bool,
	shoes_style: int,
	boot_pal: Array,
	skin_pal: Array,
	long_pants: bool,
	lower_pal: Array
) -> void:
	# 3/4 斜侧面单腿：近侧腿 5px (x=20..24)，远侧腿透视收窄为 4px (x=26..29)
	var b_pal := _darken_palette(boot_pal, 0.10) if is_far else boot_pal
	var s_pal := _darken_palette(skin_pal, 0.08) if is_far else skin_pal
	var l_pal := _darken_palette(lower_pal, 0.10) if is_far else lower_pal
	var sock_p := _darken_palette(SOCK_COLORS, 0.08) if is_far else SOCK_COLORS
	var rub_p := _darken_palette(RUBBER_WHITE, 0.08) if is_far else RUBBER_WHITE

	if not is_far:
		Ink.stamp(img, ["02220" if long_pants else "03320"], l_pal if long_pants else s_pal, x0, y_ankle)
		match shoes_style:
			5:
				Ink.stamp(img, ["02210" if long_pants else "03320"], l_pal if long_pants else s_pal, x0, y_ankle + 1)
				Ink.stamp(img, ["03320", "03330", ".000."], s_pal, x0, y_ankle + 2)
			4:
				Ink.stamp(img, ["02210" if long_pants else "03320"], l_pal if long_pants else s_pal, x0, y_ankle + 1)
				Ink.stamp(img, ["02210"], b_pal, x0, y_ankle + 2)
				Ink.stamp(img, ["03230"], s_pal, x0, y_ankle + 3)
				Ink.stamp(img, [".000."], b_pal, x0, y_ankle + 4)
			2:
				Ink.stamp(img, ["02210" if long_pants else "03320"], l_pal if long_pants else sock_p, x0, y_ankle + 1)
				Ink.stamp(img, ["03320"], sock_p, x0, y_ankle + 2)
				Ink.stamp(img, ["01220", ".000."], b_pal, x0, y_ankle + 3)
			1:
				Ink.stamp(img, ["02210" if long_pants else "03320"], l_pal if long_pants else sock_p, x0, y_ankle + 1)
				Ink.stamp(img, ["01220"], b_pal, x0, y_ankle + 2)
				Ink.stamp(img, ["02330", ".000."], rub_p, x0, y_ankle + 3)
			3:
				Ink.stamp(img, ["03320", "02320", "01220", ".000."], b_pal, x0, y_ankle + 1)
			_:
				Ink.stamp(img, ["02210" if long_pants else "03320"], l_pal if long_pants else sock_p, x0, y_ankle + 1)
				Ink.stamp(img, ["01120", "01220", ".000."], b_pal, x0, y_ankle + 2)
	else:
		Ink.stamp(img, ["0220" if long_pants else "0320"], l_pal if long_pants else s_pal, x0, y_ankle)
		match shoes_style:
			5:
				Ink.stamp(img, ["0210" if long_pants else "0320"], l_pal if long_pants else s_pal, x0, y_ankle + 1)
				Ink.stamp(img, ["0320", "0330", "000."], s_pal, x0, y_ankle + 2)
			4:
				Ink.stamp(img, ["0210" if long_pants else "0320"], l_pal if long_pants else s_pal, x0, y_ankle + 1)
				Ink.stamp(img, ["0210"], b_pal, x0, y_ankle + 2)
				Ink.stamp(img, ["0320"], s_pal, x0, y_ankle + 3)
				Ink.stamp(img, ["000."], b_pal, x0, y_ankle + 4)
			2:
				Ink.stamp(img, ["0210" if long_pants else "0320"], l_pal if long_pants else sock_p, x0, y_ankle + 1)
				Ink.stamp(img, ["0320"], sock_p, x0, y_ankle + 2)
				Ink.stamp(img, ["0120", "000."], b_pal, x0, y_ankle + 3)
			1:
				Ink.stamp(img, ["0210" if long_pants else "0320"], l_pal if long_pants else sock_p, x0, y_ankle + 1)
				Ink.stamp(img, ["0120"], b_pal, x0, y_ankle + 2)
				Ink.stamp(img, ["0230", "000."], rub_p, x0, y_ankle + 3)
			3:
				Ink.stamp(img, ["0320", "0220", "0120", "000."], b_pal, x0, y_ankle + 1)
			_:
				Ink.stamp(img, ["0210" if long_pants else "0320"], l_pal if long_pants else sock_p, x0, y_ankle + 1)
				Ink.stamp(img, ["0112", "0122", "000."], b_pal, x0, y_ankle + 2)


static func _stamp_shoe_side_single(
	img: Image,
	x0: int,
	y_ankle: int,
	is_far: bool,
	shoes_style: int,
	boot_pal: Array,
	skin_pal: Array,
	long_pants: bool,
	lower_pal: Array
) -> void:
	# 参照 Nano Banana 纯侧面原稿 (朝右 +X)：
	# 近侧主靴 5px (默认 x0=21 -> x=21..25)，远侧错位微露靴 5px (默认 x0=24 -> x=24..28，暗 14% 建立前后双腿体积，总接地宽 8px x=21..28 中心 24.5!)
	var b_pal := _darken_palette(boot_pal, 0.16) if is_far else boot_pal
	var s_pal := _darken_palette(skin_pal, 0.14) if is_far else skin_pal
	var l_pal := _darken_palette(lower_pal, 0.15) if is_far else lower_pal
	var sock_p := _darken_palette(SOCK_COLORS, 0.14) if is_far else SOCK_COLORS
	var rub_p := _darken_palette(RUBBER_WHITE, 0.14) if is_far else RUBBER_WHITE

	# y=40..41 大腿与脚踝连接段（步态摆动时藏在裙摆/裤摆下方，绝不断腿）
	Ink.stamp(img, ["0220." if long_pants else "0320."], l_pal if long_pants else s_pal, x0, y_ankle - 1)
	Ink.stamp(img, ["0220." if long_pants else "0330."], l_pal if long_pants else s_pal, x0, y_ankle)

	match shoes_style:
		5: # 轻盈赤足 (侧视脚背与可爱脚趾朝右)
			Ink.stamp(img, ["0210." if long_pants else "0320."], l_pal if long_pants else s_pal, x0, y_ankle + 1)
			Ink.stamp(img, ["0330.", "03320", "00000"], s_pal, x0, y_ankle + 2)
		4: # 海风凉鞋
			Ink.stamp(img, ["0210." if long_pants else "0320."], l_pal if long_pants else s_pal, x0, y_ankle + 1)
			Ink.stamp(img, ["0210."], b_pal, x0, y_ankle + 2)
			Ink.stamp(img, ["02330"], s_pal, x0, y_ankle + 3)
			Ink.stamp(img, ["00000"], b_pal, x0, y_ankle + 4)
		2: # 学院搭扣鞋
			Ink.stamp(img, ["0210." if long_pants else "0330."], l_pal if long_pants else sock_p, x0, y_ankle + 1)
			Ink.stamp(img, ["0330."], sock_p, x0, y_ankle + 2)
			Ink.stamp(img, ["02120", "00000"], b_pal, x0, y_ankle + 3)
		1: # 帆布球鞋 (白胶头朝右 +X)
			Ink.stamp(img, ["0210." if long_pants else "0330."], l_pal if long_pants else sock_p, x0, y_ankle + 1)
			Ink.stamp(img, ["0221."], b_pal, x0, y_ankle + 2)
			Ink.stamp(img, ["02230"], rub_p, x0, y_ankle + 3)
			Ink.stamp(img, ["00000"], rub_p, x0, y_ankle + 4)
		3: # 晴雨胶靴
			Ink.stamp(img, ["0332."], b_pal, x0, y_ankle + 1)
			Ink.stamp(img, ["0221.", "02210", "00000"], b_pal, x0, y_ankle + 2)
		_: # 0: 经典皮革短靴 (与 Nano Banana 原稿完全一致：白袜口 + 圆头右向皮靴)
			Ink.stamp(img, ["0210." if long_pants else "0330."], l_pal if long_pants else sock_p, x0, y_ankle + 1)
			Ink.stamp(img, ["0221.", "02210", "00000"], b_pal, x0, y_ankle + 2)


static func render_shoes_layer(r: Dictionary, pose: int, c: Dictionary, legs_only: bool = false, shoes_only: bool = false) -> Image:
	## 渲染鞋履或裸腿静态层。shoes_only=true 供 Wardrobe "shoes" 独立手绘/换色图层使用。
	var image := Ink.canvas()
	var shoes_style := int(r.get("shoes", 0))
	var long_pants := int(r.get("bottom", 0)) == 3
	var lower_pal: Array = c.bottom if int(r.get("bottom", 0)) != 0 else (c.fabric if int(r.get("outfit", 4)) in [5, 6] else c.trim)

	if pose == 6: # 坐姿双脚并拢朝前 (包含 y=43 靴口连接行，与 clover_sit.png 零漂移对齐)
		if not legs_only:
			var b_pal: Array = c.boots
			var s_pal: Array = c.skin
			match shoes_style:
				5:
					Ink.stamp(image, [".332..233.", "0332002330", ".000..000."], s_pal, 19, 43)
				4:
					Ink.stamp(image, [".332..233.", "0232002320"], s_pal, 19, 43)
					Ink.stamp(image, [".000..000."], b_pal, 19, 45)
				1:
					Ink.stamp(image, [".222..222."], b_pal, 19, 43)
					Ink.stamp(image, ["0233003320", ".000..000."], RUBBER_WHITE, 19, 44)
				_:
					Ink.stamp(image, [".222..222.", "0122002220", ".000..000."], b_pal, 19, 43)
		return image

	var turn_abs: int = [0, 1, 2, 0, 2, 1, 0][pose]
	var flip: bool = pose in [4, 5]
	var tmp := Ink.canvas()
	if turn_abs == 0:
		var is_back := (pose == 3)
		_stamp_shoe_front_single(tmp, 18, 41, false, shoes_style, c.boots, c.skin, long_pants, lower_pal, is_back)
		_stamp_shoe_front_single(tmp, 25, 41, true, shoes_style, c.boots, c.skin, long_pants, lower_pal, is_back)
	elif turn_abs == 1:
		_stamp_shoe_diag_single(tmp, 25, 41, true, shoes_style, c.boots, c.skin, long_pants, lower_pal)
		_stamp_shoe_diag_single(tmp, 20, 41, false, shoes_style, c.boots, c.skin, long_pants, lower_pal)
	else:
		# 纯侧面：先画远侧前探靴 (x=24..28)，再叠近侧主靴 (x=21..25) -> 稳固 8px 接地基底 (x=21..28, mid=24.5)
		_stamp_shoe_side_single(tmp, 24, 41, true, shoes_style, c.boots, c.skin, long_pants, lower_pal)
		_stamp_shoe_side_single(tmp, 21, 41, false, shoes_style, c.boots, c.skin, long_pants, lower_pal)

	if flip:
		tmp.flip_x()

	var y_min := 40
	var y_max := 45
	if legs_only:
		y_max = 40
	elif shoes_only:
		y_min = 41
	image.blit_rect(tmp, Rect2i(0, y_min, Ink.SIZE.x, y_max - y_min + 1), Vector2i(0, y_min))
	return image


static func build_split_legs(r: Dictionary, pose: int, c: Dictionary) -> Dictionary:
	## 为 12 相位步态动画单独输出互不粘连的 { "left": Image, "right": Image } (侧面/斜侧中 left=far_leg, right=near_leg)。
	var left_img := Ink.canvas()
	var right_img := Ink.canvas()
	if pose == 6:
		return {"left": left_img, "right": right_img}
	var shoes_style := int(r.get("shoes", 0))
	var long_pants := int(r.get("bottom", 0)) == 3
	var lower_pal: Array = c.bottom if int(r.get("bottom", 0)) != 0 else (c.fabric if int(r.get("outfit", 4)) in [5, 6] else c.trim)
	var turn_abs: int = [0, 1, 2, 0, 2, 1, 0][pose]
	var flip: bool = pose in [4, 5]

	if turn_abs == 0:
		var is_back := (pose == 3)
		_stamp_shoe_front_single(left_img, 18, 41, false, shoes_style, c.boots, c.skin, long_pants, lower_pal, is_back)
		_stamp_shoe_front_single(right_img, 25, 41, true, shoes_style, c.boots, c.skin, long_pants, lower_pal, is_back)
	elif turn_abs == 1:
		# left = far leg, right = near leg
		_stamp_shoe_diag_single(left_img, 25, 41, true, shoes_style, c.boots, c.skin, long_pants, lower_pal)
		_stamp_shoe_diag_single(right_img, 20, 41, false, shoes_style, c.boots, c.skin, long_pants, lower_pal)
		if flip:
			left_img.flip_x()
			right_img.flip_x()
	else:
		# 纯侧面迈步时，远/近两腿在基准轴 x=22 (翻转后 x=21) 各自对称前后跨步，避免站姿 +3px 静态错位叠加步幅过度前伸
		_stamp_shoe_side_single(left_img, 22, 41, true, shoes_style, c.boots, c.skin, long_pants, lower_pal)
		_stamp_shoe_side_single(right_img, 22, 41, false, shoes_style, c.boots, c.skin, long_pants, lower_pal)
		if flip:
			left_img.flip_x()
			right_img.flip_x()
	return {"left": left_img, "right": right_img}


# ==============================================================================
# 2. 独立手臂部件（远侧手 + 近侧手，支持待机 / 反相摆臂 / 前举握持道具）
# ==============================================================================

static func _is_long_sleeve_outfit(outfit: int) -> bool:
	return outfit in [0, 1, 2, 3, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 22]


static func _is_fitted_long_sleeve_outfit(outfit: int) -> bool:
	## 合身长袖躯干 (BASIC 窄身躯干 x=19..28，袖根需无缝内收贴合至 x=18/29!)
	return outfit in [8, 9, 10, 11, 12, 14, 16, 17]


static func _sleeve_palette(r: Dictionary, c: Dictionary) -> Array:
	var outfit := int(r.get("outfit", 4))
	return c.trim if outfit in [1, 11, 17, 18, 22] else c.fabric


static func render_split_arms(r: Dictionary, pose: int, c: Dictionary, near_mode: int = ArmMode.IDLE, far_mode: int = ArmMode.IDLE, active_hand_side: int = 1) -> Dictionary:
	## 返回 { "far": Image, "near": Image, "hand_px": Vector2i }。
	## - 正/背面 (pose 0, 3): far 为空，near 同时包含左右双臂（按 active_hand_side 选择哪只手做 HOLD）。
	## - 斜侧/纯侧 (pose 1, 2, 4, 5): far 在躯干后方（迈步向前摆时从胸前微露，完美复刻 Nano Banana Pose 3!），near 在躯干与外套最前方。
	var far_img := Ink.canvas()
	var near_img := Ink.canvas()
	var hand_px := Vector2i(32, 35)
	if pose == 6:
		return {"far": far_img, "near": near_img, "hand_px": Vector2i(28, 38)}

	var outfit := int(r.get("outfit", 4))
	var long_slv := _is_long_sleeve_outfit(outfit)
	var fitted_long := _is_fitted_long_sleeve_outfit(outfit)
	var slv_pal := _sleeve_palette(r, c).duplicate()
	var cuff_pal: Array = [slv_pal[0], c.trim[1], c.trim[2], c.trim[3]] if outfit in [2, 3, 13, 14, 16] else slv_pal
	if outfit == 10:
		cuff_pal = [slv_pal[0], Color("#C88E32"), Color("#F4CC64"), Color("#FFF4C2")]
	elif outfit == 11:
		cuff_pal = [slv_pal[0], Color("#4E3634"), Color("#6C4C48"), Color("#9E6856")]
	var ugc_d := _extract_outfit_ugc(r)
	if not ugc_d.is_empty():
		var derived := _derive_ugc_sleeve_and_cuff(slv_pal, ugc_d)
		slv_pal = derived["sleeve"]
		cuff_pal = derived["cuff"]
	var skin_pal: Array = c.skin
	var turn_abs: int = [0, 1, 2, 0, 2, 1, 0][pose]
	var flip: bool = pose in [4, 5]

	if turn_abs == 0:
		var is_back := (pose == 3)
		var r_mode := near_mode
		var l_mode := far_mode
		if near_mode in [ArmMode.HOLD, ArmMode.HOLD_HIGH]:
			if active_hand_side >= 0:
				r_mode = near_mode
				l_mode = far_mode if far_mode in [ArmMode.SWING_FWD, ArmMode.SWING_BACK] else ArmMode.IDLE
			else:
				l_mode = near_mode
				r_mode = far_mode if far_mode in [ArmMode.SWING_FWD, ArmMode.SWING_BACK] else ArmMode.IDLE

		if NBGarments.NB_OUTFITS.has(outfit):
			var l_hold := l_mode in [ArmMode.HOLD, ArmMode.HOLD_HIGH]
			var r_hold := r_mode in [ArmMode.HOLD, ArmMode.HOLD_HIGH]
			var l_dy := -1 if l_mode == ArmMode.SWING_FWD else (1 if l_mode == ArmMode.SWING_BACK else 0)
			var r_dy := -1 if r_mode == ArmMode.SWING_FWD else (1 if r_mode == ArmMode.SWING_BACK else 0)
			NBGarments.stamp_outfit_front_back_arms(near_img, outfit, r, pose, c, l_dy, r_dy, l_hold, r_hold)
			if l_hold:
				_draw_front_single_arm(near_img, false, l_mode, long_slv, slv_pal, cuff_pal, skin_pal, is_back, fitted_long)
			if r_hold:
				_draw_front_single_arm(near_img, true, r_mode, long_slv, slv_pal, cuff_pal, skin_pal, is_back, fitted_long)
		else:
			_draw_front_single_arm(near_img, false, l_mode, long_slv, slv_pal, cuff_pal, skin_pal, is_back, fitted_long)
			_draw_front_single_arm(near_img, true, r_mode, long_slv, slv_pal, cuff_pal, skin_pal, is_back, fitted_long)
		if active_hand_side >= 0:
			hand_px = Vector2i(35, 34 if r_mode == ArmMode.HOLD_HIGH else 35)
		else:
			hand_px = Vector2i(12, 34 if l_mode == ArmMode.HOLD_HIGH else 35)
		return {"far": far_img, "near": near_img, "hand_px": hand_px}

	if NBGarments.NB_OUTFITS.has(outfit) and near_mode not in [ArmMode.HOLD, ArmMode.HOLD_HIGH]:
		# 10..14 侧/斜侧待机与迈步直接驱动 Nano Banana 3 原生拆分衣袖前后摆动，绝不出现双层叠袖重影!
		var dir_s := -1 if flip else 1
		var swing_dx := (1 if near_mode == ArmMode.SWING_FWD else (-1 if near_mode == ArmMode.SWING_BACK else 0)) * dir_s
		var swing_dy := -1 if near_mode == ArmMode.SWING_FWD else 0
		NBGarments.stamp_outfit_side_arms(near_img, outfit, r, pose, c, swing_dx, swing_dy)
		var h_x := (27 if turn_abs == 1 else 26)
		if flip:
			h_x = Ink.SIZE.x - 1 - h_x
		return {"far": far_img, "near": near_img, "hand_px": Vector2i(h_x + swing_dx, 35 + swing_dy)}

	if turn_abs == 1:
		# 3/4 斜侧：远侧微露袖口与小手保持清晰原色阶，绝不发黑粘连成暗块!
		_draw_diag_far_arm(far_img, far_mode, long_slv, slv_pal, skin_pal)
		hand_px = _draw_diag_near_arm(near_img, near_mode, long_slv, slv_pal, cuff_pal, skin_pal)
		if flip:
			far_img.flip_x()
			near_img.flip_x()
			hand_px.x = Ink.SIZE.x - 1 - hand_px.x
		return {"far": far_img, "near": near_img, "hand_px": hand_px}

	# 纯侧面 (未翻转基准为朝正右 +X，100% 对应 Nano Banana Pose 2 / Pose 3 / Pose 4!)
	_draw_side_far_arm(far_img, far_mode, long_slv, _shift_palette_darker(slv_pal), _shift_palette_darker(skin_pal))
	hand_px = _draw_side_near_arm(near_img, near_mode, long_slv, slv_pal, cuff_pal, skin_pal)
	if flip:
		far_img.flip_x()
		near_img.flip_x()
		hand_px.x = Ink.SIZE.x - 1 - hand_px.x
	return {"far": far_img, "near": near_img, "hand_px": hand_px}


static func _draw_front_single_arm(
	img: Image,
	is_right_screen: bool,
	mode: int,
	long_slv: bool,
	slv_pal: Array,
	cuff_pal: Array,
	skin_pal: Array,
	is_back: bool,
	fitted_long: bool = false
) -> void:
	var tmp := Ink.canvas()
	var dy := 0
	if mode == ArmMode.SWING_FWD:
		dy = 1
	elif mode == ArmMode.SWING_BACK:
		dy = -1

	if mode in [ArmMode.HOLD, ArmMode.HOLD_HIGH]:
		var lift_y := -2 if mode == ArmMode.HOLD_HIGH else -1
		if fitted_long:
			Ink.stamp(tmp, [
				"....0222",
				"...02221",
				"..022210",
				".022110.",
				".01120..",
			], slv_pal, 11, 31 + lift_y)
			Ink.stamp(tmp, ["0210"], cuff_pal, 12, 35 + lift_y)
			Ink.stamp(tmp, [
				"0330...",
				"0320...",
				".00....",
			], skin_pal, 10, 34 + lift_y)
		elif long_slv:
			Ink.stamp(tmp, [
				"...0220",
				"..02210",
				".022120",
				"022120.",
				"01120..",
			], slv_pal, 11, 31 + lift_y)
			Ink.stamp(tmp, [
				"0330...",
				"0320...",
				".00....",
			], skin_pal, 10, 34 + lift_y)
		else:
			Ink.stamp(tmp, [
				"...0220",
				"..02220",
				"..01110",
			], slv_pal, 12, 31 + lift_y)
			Ink.stamp(tmp, [
				".03320.",
				"03330..",
				".000...",
			], skin_pal, 10, 33 + lift_y)
	else:
		if fitted_long:
			# 合身长袖（自制连衣裙 / 自制卫衣）：袖根无缝连接 BASIC 躯干 x=18..19，绝无腋下透明裂缝!
			var sy_arm := 31 + maxi(-1, mini(1, dy))
			if is_back:
				Ink.stamp(tmp, [
					"...0222",
					"..02221",
					".022210",
					".022110",
					".01210.",
					"..000..",
				], slv_pal, 12, sy_arm)
				Ink.stamp(tmp, [".0210."], cuff_pal, 12, sy_arm + 4)
				Ink.stamp(tmp, [
					"03..",
					"032.",
					".00.",
				], skin_pal, 13, 36 + dy)
			else:
				Ink.stamp(tmp, [
					"....0222",
					"...02221",
					"..023210",
					".0222110",
					".012210.",
					".01120..",
					"..000...",
				], slv_pal, 11, sy_arm)
				Ink.stamp(tmp, [".02110.."], cuff_pal, 11, sy_arm + 5)
				Ink.stamp(tmp, [
					"03..",
					"032.",
					".00.",
				], skin_pal, 12, 36 + dy)
		elif long_slv:
			if is_back:
				Ink.stamp(tmp, [
					"..032",
					".0323",
					".0032",
					".0302",
					"..020",
					"...00",
				], slv_pal, 12, 31 + maxi(-1, mini(1, dy)))
				Ink.stamp(tmp, [
					"03...",
					"032..",
					".00..",
				], skin_pal, 12, 35 + dy)
			else:
				Ink.stamp(tmp, [
					"...02",
					"...01",
					"..022",
					".0222",
					".0122",
					".1122",
					"..110",
					"...00",
				], slv_pal, 11, 31 + maxi(-1, mini(1, dy)))
				Ink.stamp(tmp, [
					"0...",
					"03..",
					".00.",
				], skin_pal, 11, 36 + dy)
		else:
			if is_back:
				Ink.stamp(tmp, [
					"..0222",
					".02221",
					".01110",
				], slv_pal, 13, 31)
				Ink.stamp(tmp, [
					".0330",
					"03320",
					"0330.",
					"0320.",
					".00..",
				], skin_pal, 13, 34 + dy)
			else:
				Ink.stamp(tmp, [
					"..0222",
					".02221",
					".01110",
				], slv_pal, 13, 31)
				Ink.stamp(tmp, [
					".0330",
					"03320",
					"0330.",
					"0320.",
					".00..",
				], skin_pal, 13, 34 + dy)

	if is_right_screen:
		tmp.flip_x()
	img.blend_rect(tmp, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)


static func _draw_diag_far_arm(img: Image, mode: int, long_slv: bool, slv_pal: Array, skin_pal: Array) -> void:
	# 3/4 远侧手从右胸腰外缘 (x=29..32, y=32..36) 带圆润弧度微露小手，与加宽后的 Q 版 A 字躯干自然衔接！
	var dx := 1 if mode == ArmMode.SWING_FWD else (0 if mode == ArmMode.IDLE else -1)
	if long_slv:
		Ink.stamp(img, [
			"0220.",
			"02210",
			".1210",
		], slv_pal, 29 + dx, 32)
		Ink.stamp(img, [
			".0330",
			"..00.",
		], skin_pal, 29 + dx, 35)
	else:
		Ink.stamp(img, [
			"0220.",
			"0210.",
		], slv_pal, 28 + dx, 32)
		Ink.stamp(img, [
			".0330",
			".0320",
			"..00.",
		], skin_pal, 28 + dx, 34)


static func _draw_diag_near_arm(img: Image, mode: int, long_slv: bool, slv_pal: Array, cuff_pal: Array, skin_pal: Array) -> Vector2i:
	if mode in [ArmMode.HOLD, ArmMode.HOLD_HIGH]:
		var ly := -1 if mode == ArmMode.HOLD_HIGH else 0
		if long_slv:
			Ink.stamp(img, [
				".02210..",
				"023220..",
				"0122210.",
				".0122110",
			], slv_pal, 18, 31 + ly)
			Ink.stamp(img, ["010", "010"], cuff_pal, 23, 33 + ly)
			Ink.stamp(img, [
				"0330",
				"0320",
				".00.",
			], skin_pal, 25, 33 + ly)
		else:
			Ink.stamp(img, [
				".02210",
				"022210",
				"011110",
			], slv_pal, 18, 31 + ly)
			Ink.stamp(img, [
				"03320.",
				".03330",
				"..000.",
			], skin_pal, 21, 33 + ly)
		return Vector2i(27, 34 + ly)

	var dx := 1 if mode == ArmMode.SWING_FWD else (-1 if mode == ArmMode.SWING_BACK else 0)
	var dy := 0 if mode == ArmMode.IDLE else (-1 if mode == ArmMode.SWING_FWD else 0)
	if long_slv:
		# 对标原版麦麦 clover_diag 手绘工艺：左袖沿 A 字肩线斜垂，内部用柔和衣褶暗色 '1' 融于衣身，小手落于 x=16..19
		Ink.stamp(img, [
			"...122",
			"..0232",
			".02321",
			"022211",
			"01121.",
		], slv_pal, 15 + dx, 30)
		Ink.stamp(img, [
			"0330",
			"0320",
			".00.",
		], skin_pal, 15 + dx, 35 + dy)
	else:
		Ink.stamp(img, [
			"..122.",
			".02221",
			"011110",
		], slv_pal, 16 + maxi(-1, mini(0, dx)), 30)
		Ink.stamp(img, [
			".0320",
			"03320",
			"0330.",
			".00..",
		], skin_pal, 16 + dx, 33 + dy)
	return Vector2i(17 + dx, 36 + dy)


static func _draw_side_far_arm(img: Image, mode: int, long_slv: bool, slv_pal: Array, skin_pal: Array) -> void:
	# 纯侧面迈步向前摆臂 (SWING_FWD)：从躯干前胸内侧 x=27 起笔无缝连接胸线 [21..28]，在 x=29..31 微露前摆小手，彻底杜绝悬空断手！
	if mode != ArmMode.SWING_FWD:
		return
	if long_slv:
		Ink.stamp(img, [
			"0220.",
			"02210",
			".0110",
		], slv_pal, 27, 32)
		Ink.stamp(img, [
			"0320",
			".020",
			"..0.",
		], skin_pal, 29, 34)
	else:
		Ink.stamp(img, [
			"03320",
			".0330",
			"..00.",
		], skin_pal, 27, 33)


static func _draw_side_near_arm(img: Image, mode: int, long_slv: bool, slv_pal: Array, cuff_pal: Array, skin_pal: Array) -> Vector2i:
	# 参照 Nano Banana 纯侧面原稿：
	# - 待机 (Pose 2): 袖子与手掌垂在躯干正中 (x=21..25, 手掌 (22,36) == skin[3] #ffeadb)
	# - 摆臂向后 (Pose 3 SWING_BACK): 袖子与手向后斜摆至 x=17..22
	# - 摆臂向前 (SWING_FWD): 袖子与手向前斜摆至 x=23..28
	# - 持物前举 (Pose 4 HOLD / HOLD_HIGH): 手肘在身侧弯曲，袖口至 x=28..29，手掌前伸至 x=30..33 稳稳握住道具!
	if mode in [ArmMode.HOLD, ArmMode.HOLD_HIGH]:
		var ly := -2 if mode == ArmMode.HOLD_HIGH else 0
		if long_slv:
			Ink.stamp(img, [
				".02210....",
				"0232210...",
				"022222110.",
				".011222110",
				"..0001110.",
			], slv_pal, 20, 30 + maxi(-1, ly))
			Ink.stamp(img, ["010", "020", "000"], cuff_pal, 28, 32 + ly)
			Ink.stamp(img, [
				".030.",
				"03330",
				"03220",
				".000.",
			], skin_pal, 30, 32 + ly)
		else:
			Ink.stamp(img, [
				"02220",
				"02210",
				"01110",
			], slv_pal, 21, 30)
			Ink.stamp(img, [
				"03320....",
				".0333330.",
				"..0123320",
				"...00000.",
			], skin_pal, 23, 32 + ly)
		return Vector2i(32, 34 + ly)

	if mode == ArmMode.SWING_BACK:
		if long_slv:
			Ink.stamp(img, [
				"...0220",
				"..02320",
				".023210",
				"022210.",
				"01110..",
			], slv_pal, 18, 30)
			Ink.stamp(img, [
				"0330",
				"0320",
				".00.",
			], skin_pal, 17, 34)
		else:
			Ink.stamp(img, [
				".0220",
				"02210",
				"01110",
			], slv_pal, 20, 30)
			Ink.stamp(img, [
				".0330",
				"03320",
				"0320.",
				".00..",
			], skin_pal, 18, 33)
		return Vector2i(19, 35)

	if mode == ArmMode.SWING_FWD:
		if long_slv:
			Ink.stamp(img, [
				"0220...",
				"02320..",
				"012320.",
				".012210",
				"..01110",
			], slv_pal, 21, 30)
			Ink.stamp(img, [
				"0330",
				"0320",
				".00.",
			], skin_pal, 25, 34)
		else:
			Ink.stamp(img, [
				"0220.",
				"02210",
				"01110",
			], slv_pal, 21, 30)
			Ink.stamp(img, [
				"0330.",
				".0330",
				".0320",
				"..00.",
			], skin_pal, 23, 33)
		return Vector2i(26, 35)

	# ArmMode.IDLE (灵巧小巧的 Q 版侧垂衣袖与 2px 圆糯小手，内部用柔和衣褶色 '1' 融于衣身，且严格维持 (22, 36) == skin[3]!)
	if long_slv:
		Ink.stamp(img, [
			".121.",
			"12321",
			"12321",
			"12221",
			"11111",
		], slv_pal, 21, 30)
		Ink.stamp(img, [".121."], cuff_pal, 21, 35)
		Ink.stamp(img, [
			"0330",
			".00.",
		], skin_pal, 21, 36)
	else:
		Ink.stamp(img, [
			".121.",
			"12221",
			"01110",
		], slv_pal, 21, 30)
		Ink.stamp(img, [
			".030",
			"0330",
			"0330",
			"0320",
			".00.",
		], skin_pal, 21, 33)
	return Vector2i(22, 36)


# ==============================================================================
# 3. 12 相位分体步态与静态持物合成（供 ResidentStride & ValleyCharacterStudio 实时调用）
# ==============================================================================

static func compose_articulated_walk(
	parts: Dictionary,
	pose_dir: int,
	step_phase: int,
	blink: bool = false,
	hold_mode: int = ArmMode.IDLE,
	active_hand_side: int = 1
) -> Image:
	## 使用预构建的分体部件字典合成第 step_phase (0..11) 帧：
	## 层级：远侧手 -> 摆动腿/支撑腿 -> 无臂无腿躯干(含外套压裙) -> 头部(带1帧相位弹性延迟) -> 近侧手(反相摆臂或稳态持物)!
	var out := Ink.canvas()
	var p := posmod(step_phase, POSES)
	var half := p % 6
	var torso_dy: int = TORSO_PRESS[half]
	var head_dy: int = HEAD_PRESS[half]
	var hair_dy: int = BACK_HAIR_PRESS[half]
	var turn_abs: int = [0, 1, 2, 0, 2, 1, 0][pose_dir]
	var dir_sign: int = -1 if pose_dir in [4, 5] else 1

	var back_hair: Image = parts.get("back_hair", null)
	var torso_core: Image = parts.get("torso", null)
	var head_front: Image = parts.get("head_blink" if blink else "head", null)
	var leg_l: Image = parts.get("leg_left", null)
	var leg_r: Image = parts.get("leg_right", null)

	# 决定本相位的近/远侧手臂姿态（若正在持物，持物手锁定 HOLD/HOLD_HIGH，另一只空闲手继续自然摆臂!）
	var swing_val: int = ARM_SWING_SIDE[p]
	var near_arm_key := "near_idle"
	var far_arm_key := "far_idle"
	if turn_abs == 0:
		if hold_mode in [ArmMode.HOLD, ArmMode.HOLD_HIGH]:
			near_arm_key = ("near_hold_high_" if hold_mode == ArmMode.HOLD_HIGH else "near_hold_") + ("r" if active_hand_side >= 0 else "l")
		else:
			if swing_val > 0:
				near_arm_key = "near_swing_a"
			elif swing_val < 0:
				near_arm_key = "near_swing_b"
	else:
		if swing_val > 0:
			far_arm_key = "far_fwd"
			near_arm_key = "near_back"
		elif swing_val < 0:
			far_arm_key = "far_back"
			near_arm_key = "near_fwd"
		if hold_mode == ArmMode.HOLD_HIGH:
			near_arm_key = "near_hold_high"
		elif hold_mode == ArmMode.HOLD:
			near_arm_key = "near_hold"

	var far_arm: Image = parts.get(far_arm_key, parts.get("far_idle", null))
	var near_arm: Image = parts.get(near_arm_key, parts.get("near_idle", null))
	var arm_bob_y: int = torso_dy if hold_mode in [ArmMode.HOLD, ArmMode.HOLD_HIGH] else clampi(torso_dy + (0 if swing_val == 0 else 0), 0, 2)

	# 1. 背面朝向时后发在最上层；其余朝向后发衬于肩后：头壳段 (y < 26) 与 head_dy 刚体锁死彻底杜绝纯侧后脑 1px 水平裂纹，仅披肩垂发段 (y >= 26) 随 hair_dy 弹性跟随！
	if back_hair != null and pose_dir != 3:
		out.blend_rect(back_hair, Rect2i(0, 0, Ink.SIZE.x, 26), Vector2i(0, head_dy))
		if hair_dy > head_dy:
			out.blend_rect(back_hair, Rect2i(0, 25, Ink.SIZE.x, 1), Vector2i(0, 25 + hair_dy))
		out.blend_rect(back_hair, Rect2i(0, 26, Ink.SIZE.x, Ink.SIZE.y - 26 - hair_dy), Vector2i(0, 26 + hair_dy))

	# 2. 远侧手臂（侧面/斜侧面中在躯干后方，向前摆出时自然探出胸前）
	if far_arm != null:
		out.blend_rect(far_arm, Rect2i(0, 0, Ink.SIZE.x, Ink.SIZE.y - torso_dy), Vector2i(0, torso_dy))

	# 3. 分体双腿交替迈步（支撑脚严格接地 y=45，抬起脚先画，支撑脚后画）
	var swing_leg: int = 0 if p < 6 else 1
	for leg_idx: int in [swing_leg, 1 - swing_leg]:
		var leg_src: Image = leg_l if leg_idx == 0 else leg_r
		if leg_src == null:
			continue
		var is_swing: bool = (leg_idx == swing_leg)
		var lift: int = 0
		var dx: int = 0
		if turn_abs == 0:
			lift = int(LIFT_FRONT[half]) if is_swing else 0
			var splay: int = -1 if leg_idx == 0 else 1
			dx = splay if lift >= 2 else 0
		elif turn_abs == 1:
			lift = int(LIFT_PROFILE[half]) if is_swing else 0
			dx = int(REACH_DIAG[(p + 6 * leg_idx) % POSES]) * dir_sign
		else:
			lift = int(LIFT_PROFILE[half]) if is_swing else 0
			dx = int(REACH_PROFILE[(p + 6 * leg_idx) % POSES]) * dir_sign
		_blend_shifted(out, leg_src, dx, -lift)

	# 4. 无臂无腿躯干与下装/外套（完整保留裙褶、衣摆与鱼尾，绝不出现断口!）
	if torso_core != null:
		var sway_x := 0
		if turn_abs == 0 and half in [2, 3]:
			sway_x = 1 if p < 6 else -1
		# 仅对 y>=38 的自由衣摆末梢施加 1px 轻柔摇曳
		out.blend_rect(torso_core, Rect2i(0, 0, Ink.SIZE.x, 38 - torso_dy), Vector2i(0, torso_dy))
		if torso_dy > head_dy:
			for ny in range(28 + head_dy, 28 + torso_dy):
				out.blend_rect(torso_core, Rect2i(18, 28, 13, 1), Vector2i(18, ny))
		_blend_region_shifted(out, torso_core, Rect2i(0, 38 - torso_dy, Ink.SIZE.x, Ink.SIZE.y - 38), sway_x, torso_dy)

	# 5. 头部、面容与前发/帽饰（背面时颅顶随 head_dy 与帽饰锁死，y>=23 发尾随 hair_dy 弹性摆动；非背面叠在衣领之上带 1 相位滞后）
	if pose_dir == 3:
		if back_hair != null:
			out.blend_rect(back_hair, Rect2i(0, 0, Ink.SIZE.x, 23), Vector2i(0, head_dy))
			if hair_dy > head_dy:
				out.blend_rect(back_hair, Rect2i(0, 22, Ink.SIZE.x, 1), Vector2i(0, 22 + hair_dy))
			out.blend_rect(back_hair, Rect2i(0, 23, Ink.SIZE.x, Ink.SIZE.y - 23 - hair_dy), Vector2i(0, 23 + hair_dy))
		if head_front != null:
			out.blend_rect(head_front, Rect2i(0, 0, Ink.SIZE.x, Ink.SIZE.y - head_dy), Vector2i(0, head_dy))
	elif head_front != null:
		out.blend_rect(head_front, Rect2i(0, 0, Ink.SIZE.x, Ink.SIZE.y - head_dy), Vector2i(0, head_dy))

	# 6. 近侧手臂（在躯干与外套最前方自由摆臂或稳态握持道具）
	if near_arm != null:
		var dy_a := arm_bob_y
		if turn_abs == 0 and hold_mode == ArmMode.IDLE:
			# 正/背面左右手臂反相垂直摆动 ±1px
			var split_x := 24
			var l_dy := clampi(torso_dy + ARM_SWING_VERT[p], 0, 2)
			var r_dy := clampi(torso_dy - ARM_SWING_VERT[p], 0, 2)
			out.blend_rect(near_arm, Rect2i(0, 0, split_x, Ink.SIZE.y - l_dy), Vector2i(0, l_dy))
			out.blend_rect(near_arm, Rect2i(split_x, 0, Ink.SIZE.x - split_x, Ink.SIZE.y - r_dy), Vector2i(split_x, r_dy))
		else:
			out.blend_rect(near_arm, Rect2i(0, 0, Ink.SIZE.x, Ink.SIZE.y - dy_a), Vector2i(0, dy_a))
	return out


static func compose_standing_hold(
	parts: Dictionary,
	pose_dir: int,
	blink: bool,
	hold_mode: int,
	active_hand_side: int = 1
) -> Image:
	## 站立持物帧：躯干/双腿保持静止接地，仅持物手臂切换至前举握持姿态!
	var out := Ink.canvas()
	var turn_abs: int = [0, 1, 2, 0, 2, 1, 0][pose_dir]
	var back_hair: Image = parts.get("back_hair", null)
	var torso_core: Image = parts.get("torso", null)
	var head_front: Image = parts.get("head_blink" if blink else "head", null)
	var legs_static: Image = parts.get("legs_static", null)
	var far_arm: Image = parts.get("far_idle", null)
	var near_key := "near_hold_high" if hold_mode == ArmMode.HOLD_HIGH else "near_hold"
	if turn_abs == 0:
		near_key += ("_r" if active_hand_side >= 0 else "_l")
	var near_arm: Image = parts.get(near_key, parts.get("near_idle", null))

	if back_hair != null and pose_dir != 3:
		out.blend_rect(back_hair, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	if far_arm != null:
		out.blend_rect(far_arm, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	if legs_static != null:
		out.blend_rect(legs_static, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	if torso_core != null:
		out.blend_rect(torso_core, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	if pose_dir == 3 and back_hair != null:
		out.blend_rect(back_hair, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	if head_front != null:
		out.blend_rect(head_front, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	if near_arm != null:
		out.blend_rect(near_arm, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	return out


static func _blend_shifted(dst: Image, src: Image, dx: int, dy: int) -> void:
	var sx0 := maxi(0, -dx)
	var sy0 := maxi(0, -dy)
	var dx0 := maxi(0, dx)
	var dy0 := maxi(0, dy)
	var w := mini(src.get_width() - sx0, dst.get_width() - dx0)
	var h := mini(src.get_height() - sy0, dst.get_height() - dy0)
	if w > 0 and h > 0:
		dst.blend_rect(src, Rect2i(sx0, sy0, w, h), Vector2i(dx0, dy0))


static func _blend_region_shifted(dst: Image, src: Image, rect: Rect2i, dx: int, dy: int) -> void:
	var sx0 := clampi(rect.position.x + maxi(0, -dx), 0, src.get_width())
	var sy0 := clampi(rect.position.y, 0, src.get_height())
	var dx0 := clampi(rect.position.x + dx, 0, dst.get_width())
	var dy0 := clampi(rect.position.y + dy, 0, dst.get_height())
	var w := mini(rect.size.x - absi(dx), mini(src.get_width() - sx0, dst.get_width() - dx0))
	var h := mini(rect.size.y, mini(src.get_height() - sy0, dst.get_height() - dy0))
	if w > 0 and h > 0:
		dst.blend_rect(src, Rect2i(sx0, sy0, w, h), Vector2i(dx0, dy0))


static func _extract_outfit_ugc(r: Dictionary) -> Dictionary:
	var styles_v: Variant = r.get("styles", {})
	if not (styles_v is Dictionary):
		return {}
	const OUT_IDS := [
		"coat_post", "coat_check", "coat_school", "dress_whale", "base_daily",
		"wetsuit_stripe", "wetsuit_leaf", "canvas_tee", "canvas_dress", "canvas_coat",
		"dress_starcat", "dress_scholar", "dress_dragon", "dress_lady", "dress_maid",
		"tee_stripe", "hoodie_casual", "vest_shirt", "dress_sundress",
		"coat_clover", "dress_whale_maid", "coat_asya", "coat_marina",
	]
	var outfit_idx := clampi(int(r.get("outfit", 4)), 0, OUT_IDS.size() - 1)
	var oid: String = OUT_IDS[outfit_idx]
	var st_v: Variant = (styles_v as Dictionary).get(oid, {})
	if st_v is Dictionary and (st_v as Dictionary).has("ugc"):
		var u_v: Variant = (st_v as Dictionary)["ugc"]
		if u_v is Dictionary:
			return u_v as Dictionary
	return {}


static func _derive_ugc_sleeve_palette(base_pal: Array, ugc_d: Dictionary) -> Array:
	return _derive_ugc_sleeve_and_cuff(base_pal, ugc_d)["sleeve"]


static func _derive_ugc_sleeve_and_cuff(base_pal: Array, ugc_d: Dictionary) -> Dictionary:
	## 采样自制服装画布双肩袖区 (u in [0..0.24] U [0.76..1.0], v=0.08..0.44) 生成主袖色阶，
	## 并采样下摆行 (v=0.84..1.0) 生成罗纹袖口点缀色阶，让袖身与下摆滚边自然呼应!
	var px_s := String(ugc_d.get("px", ""))
	var dim := 32 if String(ugc_d.get("kind", "s16")) == "p32" else 16
	if px_s.length() < dim * dim:
		return {"sleeve": base_pal, "cuff": base_pal}
	var counts: Dictionary = {}
	var best_ci := 0
	var best_n := -1
	var y0 := maxi(0, int(dim * 0.08))
	var y1 := maxi(y0 + 1, int(dim * 0.44))
	var x_span := maxi(1, int(dim * 0.24))
	for sy in range(y0, y1):
		for sx in range(dim):
			if sx >= x_span and sx < dim - x_span:
				continue
			var ch := px_s.substr(sy * dim + sx, 1)
			var ci := clampi(("0x" + ch).hex_to_int(), 0, UGC_PALETTE_HEX.size() - 1)
			var n := int(counts.get(ci, 0)) + 1
			counts[ci] = n
			if n > best_n:
				best_n = n
				best_ci = ci
	var cuff_counts: Dictionary = {}
	var cuff_ci := best_ci
	var cuff_n := -1
	var cy0 := maxi(0, dim - maxi(2, dim / 6))
	for sy in range(cy0, dim):
		for sx in range(dim):
			var ch2 := px_s.substr(sy * dim + sx, 1)
			var ci2 := clampi(("0x" + ch2).hex_to_int(), 0, UGC_PALETTE_HEX.size() - 1)
			var n2 := int(cuff_counts.get(ci2, 0)) + 1
			cuff_counts[ci2] = n2
			if n2 > cuff_n:
				cuff_n = n2
				cuff_ci = ci2
	var mid := Color(UGC_PALETTE_HEX[best_ci])
	var shd := _darken_warm(mid, 0.18)
	var hi := mid.lightened(0.10)
	var cmid := Color(UGC_PALETTE_HEX[cuff_ci])
	var cshd := _darken_warm(cmid, 0.18)
	var chi := cmid.lightened(0.10)
	return {
		"sleeve": [base_pal[0], shd, mid, hi],
		"cuff": [base_pal[0], cshd, cmid, chi],
	}
