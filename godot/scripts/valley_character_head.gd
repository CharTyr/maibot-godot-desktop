extends RefCounted
## 48 × 46 像素头部、萌系多朝向五官与 HairVolumeBuffer 延迟统一描边拼发合成器。
## - Phase 1：3/4 近大远小透视眼/远颊 + 80° 萌系伪正侧包子脸曲线 (Mochi Cheek)、前颊亮肤保留、锁高饱满 3px 侧瞳、3×4 软圆小耳。
## - Phase 2：无外框发体体积缓冲 (HairVolumeBuffer) + 延迟统一内蚀式外描边 + 6-Socket 发束表面吸附 + 帽饰体积裁切 + 4 模式语义双色染发。
const Ink = preload("res://scripts/valley_character_ink.gd")
const HairNB = preload("res://scripts/valley_character_hair_nb.gd")
const TURN: Array[int] = [0, 1, 2, 0, -2, -1, 0]
const W := 48
const H := 46

enum LayerTag {
	NONE = 0,
	BACK_LEN = 1,
	BACK_LOCK = 2,
	CROWN = 3,
	FRINGE = 4,
	FRONT_LOCK = 5,
}

# 正面、3/4 斜侧面、80° 萌系伪正侧面（首行为 y=8，末行为 y=27）。
# - JAW[1] (3/4)：y=19..21 远侧眼窝微收 -1px (x=32) -> y=22..24 远侧包子脸颊圆鼓 +1px (x=33) -> 1-1-2 顺滑圆下巴。
# - JAW[2] (80° 伪正侧)：y=19..21 眼窝明确内收 -1px (x=31) -> y=22..24 苹果肌包子脸圆鼓 +1px (x=32) -> 1-1-2 短圆下巴回正铅锤轴。
const JAW := [
	[[18,29],[16,31],[15,32],[14,33],[14,33],[13,34],[13,34],[13,34],[13,34],[13,34],
	 [13,34],[13,34],[13,34],[13,34],[13,34],[13,34],[14,33],[15,32],[16,31],[18,29]],
	[[19,28],[17,30],[16,31],[15,32],[14,32],[14,33],[14,33],[14,33],[14,33],[14,33],
	 [14,33],[14,32],[14,32],[14,32],[15,33],[15,33],[16,33],[17,32],[18,31],[20,29]],
	[[20,27],[19,29],[18,30],[18,31],[18,31],[18,31],[18,31],[18,31],[18,31],[18,31],
	 [18,31],[18,31],[18,31],[18,31],[19,32],[19,32],[19,32],[20,31],[21,30],[22,29]],
]

# 11 款 Q 版像素眼型（0:睫毛深色, 1:虹膜暗部, 2:虹膜主色, 3:虹膜亮泽, 4:纯白高光, 5:柔和眼白, 6:璀璨星芒金点）
# Six eyelash pixels use palette index 0. Keep the row distinct from a hex color literal.
const FULL_LASH_ROW := "000" + "000"
const EYES := [
	[".00000", "000111", ".05131", "..4232", "...222"],
	["..000.", "001410", ".04131", "..5232", "...222"],
	["...000", ".00411", "005131", "..4232", "...222"],
	["00....", FULL_LASH_ROW, ".04131", "..5232", "...22."],
	["0....0", "000401", ".05201", "..4203", "...202"],
	[".0000.", "004140", ".05232", "..4243", "...233"],
	["......", FULL_LASH_ROW, ".54112", "..5233", "...22."],
	["......", ".0000.", "004220", ".52332", "......"],
	[".00000", "004111", ".05131", "..4233", "...233"],
	[".0000.", "004110", ".05121", "..4232", "...233"],
	[".0000.", "004111", ".05261", "..4232", "...232"],
]

# 80° 萌系伪正侧晶莹宝石眼（严格对标原版麦麦 clover_side / 蓝鲸娘 whale_side：前额高光 '4' 朝向视线前方 x=29..30，3px 饱满竖瞳 x=28..30，前留 1px 亮糯脸颊 x=31，彻底根除反向斗鸡眼与肿嘴感！）
const PROFILE_EYES := [
	[".000..", "00114.", ".5132.", "..233.", "..222."],
	["..000.", ".0114.", ".5132.", "..233.", "..222."],
	["..000.", "00114.", ".5132.", "..232.", "..222."],
	["00....", ".0000.", ".5134.", "..233.", "..22.."],
	["0..0..", ".0104.", ".5202.", "..203.", "..202."],
	[".000..", "00414.", ".5234.", "..243.", "..233."],
	["......", ".0000.", ".5134.", "..233.", "..22.."],
	["......", ".000..", "05224.", "..233.", "......"],
	[".000..", "00114.", ".5133.", "..243.", "..233."],
	[".000..", "00114.", ".5122.", "..233.", "..233."],
	[".000..", "00114.", ".5262.", "..233.", "..232."],
]

# 3/4 斜侧面远侧晶莹透视瞳（落于 x=28..31：完整 3px 宽宝石虹膜 x=28..30 与近眼同高同向，左上纯白高光 '4' + 1px 轻巧外睫毛 x=31 稳居 JAW[1] 轮廓之内！）
const DIAG_FAR_EYES := [
	["000.", "4110", "513.", "232.", "222."],
	["000.", "4110", "513.", "233.", "222."],
	[".00.", "4110", "513.", "232.", "222."],
	["0000", "413.", "523.", "22..", "22.."],
	["0..0", "4010", "502.", "203.", "202."],
	["000.", "4140", "523.", "243.", "233."],
	["....", "0000", "412.", "233.", "22.."],
	["....", "000.", "4220", "233.", "...."],
	["000.", "4110", "513.", "233.", "233."],
	["000.", "4110", "512.", "232.", "233."],
	["000.", "4110", "526.", "232.", "232."],
]

const BROWS := [[".111."], ["11111"], ["11...", "..111"], ["...11", ".11.."], []]

const EARS := [
	[],
	[".......00", "......020", "....00220", "...022320", "..0234420", ".02145420", "022145410", "022115410", "01121110.", "..01110.."],
	["...0000...", "..032220..", ".0322210..", "032222210.", "022112210.", "011022210.", ".0.0212210", "...0212210", "...0122210", "...0122110", "....01110.", ".....000.."],
	[".......00", "......030", ".....0320", "....03210", "..0032210", ".0321110.", "0322210..", "022110...", "0110....."],
]

# 无死外框发束体积模板（'1'=暗部, '2'=中调, '3'=高光, '4'=艺术内折暗线；外圈轮廓统一交由 HairVolumeBuffer 延迟生成！）
const BUN_VOL := [
	"...222222...", "..22233221..", ".2233223221.", "223213223211", "221232212211", "212322211221",
	"221322121211", "122121222111", ".1122122111.", "..11111111..", "...114411...",
]
const BRAID_KNOT_VOL := [".22322.", "2233221", "1224211", ".11211."]
const BRAID_SEG_VOL := [".12211.", "2123211", "2224111", ".112211", "..1111."]
const RIBBON := [".0440.", ".0550.", "022110", "021210", "01210.", ".010..", "..0..."]
const TAIL_VOL := [
	"..22222....", ".2223322...", "222332221..", "1122232211.", "1122123221.", "11222122211",
	".1122122211", "..112212211", "..112212211", "...11212211", "...11212211", "...11212211",
	"...1122211.", "..11222211.", ".112212211.", ".122122211.", "112212211..", "111212211..",
	".1142211...", "..112211...", "..11211....", "...1111....", "....111....", ".....1.....",
]
const SHORT_TAIL_VOL := [
	"..22222....", ".2223322...", "222332221..", "1122232211.", "1122123221.", "11222122211",
	".1122122211", "..11221221.", "..11212211.", "..1142211..", "...111211..", ".....1111..", "......11...",
]
const PONY_VOL := [
	"....222222...", "..222233222..", ".22223322221.", "2222322322211", "1123221232211", "1122212122221",
	".112212212211", "..11121212211", "....112212211", "....112212211", ".....11212211", ".....11212211",
	".....1122211.", ".....1122211.", "....11222211.", "...112212211.", "..112212211..", "..122212211..",
	".1122122211..", ".112142211...", "..111.1211...", "...1..1111...", ".......111...", "........1....",
]
const LOOP_VOL := [
	"..22222...", ".22333221.", "2221222211", "2211112211", "111..11221", "111...1211",
	"111...1211", "111..11211", "2211112211", "112112211.", ".1122211..", "..11111...", "...111....",
]
const SPROUT_VOL := [
	"..22222.......", ".22333221.....", "22211112211...", "2211..112211..", "111....112211.", ".1......11221.", "..........1222",
]
const BACK_PONY_VOL := [
	".....222222......", "....22233221.....", "...2223332211....", "...1144442211....",
	"..112233222211...", ".11233322222211..", ".112222422222211.", "1122221222332211.",
	"1122322122223211.", "1123322122222211.", "1122222242222211.", "1122222212222211.",
	"1122212221222211.", "1122212221222211.", ".112221222122211.", ".112221222122211.",
	"..112221221222211", "..112221222122211", "...11222122212211", "...1122212222111.",
	"...112221222211..", "..112222122211...", "..11222122211....", ".112211122211....",
	".11114122211.....", ".111..112211.....", "......112111.....", ".......1111......",
	"........11.......",
]
const BACK_BRAID_VOL := [
	"..1..1...", "..12.11..", "..122111.", "..1222211", ".11233211", ".11422111",
	"..111211.", ".1222111.", ".1233211.", ".1124111.", "..111211.", "..1122211",
	"..1123211", "...112111", "..112111.", "..122211.", "..11211..", "...111...",
]


static func contour(pose: int, skin: Array) -> Image:
	var image := Ink.canvas()
	if pose == 3:
		return image
	var turn_abs := absi(TURN[pose])
	var is_turned := turn_abs >= 1
	var rows: Array = JAW[turn_abs]
	for i in rows.size():
		var a: int = rows[i][0]
		var b: int = rows[i][1]
		for x in range(a, b + 1):
			var edge := x == a or x == b or i == rows.size() - 1
			# 3/4 与 80° 伪正侧在面中苹果肌 (y=19..24) 完整保留亮肤色 skin[3] 撑出软糯光泽，同时在下颌折角处补 1px 蜜桃暖过渡色 skin[2] 消除八边形锯齿！
			var jaw_corner_aa := (not is_turned and i == 18 and (x == a + 2 or x == b - 2)) or (is_turned and ((i == 17 and x == b - 1) or (i == 18 and x >= b - (2 if turn_abs == 1 else 1))))
			var shade := i < 6 or x == a + 1 or (not is_turned and x == b - 1) or jaw_corner_aa
			image.set_pixel(x, 8 + i, skin[0 if edge else (2 if shade else 3)])
	if TURN[pose] < 0:
		image.flip_x()
	return image


static func eye_pins(r: Dictionary, pose: int) -> Array[Vector2i]:
	## 跨全朝向严格水平锁高眼线（正/斜侧/纯侧统一 y=22，零上下跳变；3/4 远侧眼收于 x=27..30 留出充裕远颊亮肤与远侧自然包裹鬓发空间！）。
	var y: int = 22 + [0, -1, 1][r.eye_level]
	var gap: int = [0, -1, 1][r.eye_gap]
	match TURN[pose]:
		1: return [Vector2i(21 - gap, y), Vector2i(28 + mini(0, gap), y)]
		-1: return [Vector2i(19 - mini(0, gap), y), Vector2i(26 + gap, y)]
		2: return [Vector2i(29, y)]
		-2: return [Vector2i(18, y)]
	return [Vector2i(19 - gap, y), Vector2i(28 + gap, y)]


static func face_base(r: Dictionary, pose: int, c: Dictionary) -> Image:
	## 绘制脸部轮廓、3×4 软圆小耳、眉毛与防溢腮红/雀斑（不绘制嘴部，眼睛独立于 eyes_layer）。
	var image := contour(pose, c.skin)
	if pose == 3:
		return image
	var pins := eye_pins(r, pose)
	var lips := [c.skin[0], c.skin[0].lerp(c.skin[1], 0.6)]
	var turn := TURN[pose]
	var is_profile := absi(turn) == 2
	var is_diag := absi(turn) == 1
	var ink := Color("60333c") if c.skin[3].get_luminance() > 0.45 else Color("3d2330")
	for i in pins.size():
		var p: Vector2i = pins[i]
		var left := i == 1 or pose == 4
		var step := -1 if left else 1
		var is_far_diag := is_diag and ((turn == 1 and i == 1) or (turn == -1 and i == 0))
		var x := p.x - step * 4
		if is_profile:
			# 2×3 柔和蜜桃小软耳（对标原版亚莎/玛丽娜侧颜：落于 x=18..19, y=21..23，无粗黑外框方洞，由发丝自然包裹！）
			Ink.stamp(image, ["23", "13", "02"], c.skin, x - 7 * step, 21, step)
		var brow_pat: Array = BROWS[r.brows]
		if (is_profile or is_far_diag) and brow_pat.size() > 0:
			brow_pat = [[".11."], [".111"], ["11..", "..11"], ["..11", ".11."], []][r.brows]
		var brow_step := (1 if turn > 0 else -1) if is_far_diag else step
		var brow_x := p.x if is_far_diag else (x + step)
		Ink.stamp(image, brow_pat, [ink, c.skin[0]], brow_x, p.y - 5, brow_step)
		var cheek: int = [[16, 31], [18, 31], [26], [], [21], [16, 29], [16, 31]][pose][i]
		var cheek_y: int = [25, 25, 25, 0, 25, 25, 25][pose]
		var narrow_blush := is_profile or is_far_diag
		var blush: Array = (["1111", ".11."] if narrow_blush else ["11111", ".111."]) if r.face == 2 else (["111", ".11"] if narrow_blush else ["1111", "..11"])
		if r.eye_level == 2:
			blush = ["11..", ".111"] if r.face == 2 else ["1..", ".11"]
		Ink.stamp(image, blush, c.skin, cheek, cheek_y, step)
		if r.face == 1:
			Ink.stamp(image, ["0.0", ".1."], lips, cheek + (0 if is_far_diag else step), cheek_y, step)
	return image


static func apply_forehead_shadow(face_img: Image, front_hair_img: Image, pose: int, shade_col: Color) -> void:
	## 在刘海下沿压住额头亮肤处（y <= 18）投射 1px 极轻柔半透明蜜桃暖发影，呈现原版麦麦/蓝鲸娘的清透空气感，绝不形成粗黑压额横带！
	if pose == 3 or face_img == null or front_hair_img == null:
		return
	var rows: Array = JAW[absi(TURN[pose])]
	var flip := TURN[pose] < 0
	for y in range(11, 18):
		var ri := y + 1 - 8
		if ri < 0 or ri >= rows.size():
			continue
		var a: int = (47 - int(rows[ri][1])) if flip else int(rows[ri][0])
		var b: int = (47 - int(rows[ri][0])) if flip else int(rows[ri][1])
		for x in range(a + 2, b - 1):
			if front_hair_img.get_pixel(x, y).a >= 0.5 and front_hair_img.get_pixel(x, y + 1).a < 0.5:
				var cur_skin := face_img.get_pixel(x, y + 1)
				if cur_skin.a >= 0.5:
					face_img.set_pixel(x, y + 1, cur_skin.lerp(shade_col, 0.52))


static func eyes_layer(r: Dictionary, pose: int, c: Dictionary, blink: bool) -> Image:
	## 独立眼睛图层：正面双 6px 饱满瞳、3/4 近 6px + 远 4px 透视压缩瞳、80° 纯侧 3px 饱满竖椭圆瞳。
	var image := Ink.canvas()
	if pose == 3:
		return image
	var pins := eye_pins(r, pose)
	var turn := TURN[pose]
	var is_profile := absi(turn) == 2
	var is_diag := absi(turn) == 1
	var shape_idx := clampi(int(r.get("eye_shape", 0)), 0, EYES.size() - 1)
	for i in pins.size():
		var p: Vector2i = pins[i]
		var left := i == 1 or pose == 4
		var step := -1 if left else 1
		var is_far_diag := is_diag and ((turn == 1 and i == 1) or (turn == -1 and i == 0))
		var eye: Array = c.left_eye if left else c.get("right_eye", c.eyes)
		var ink := Color("60333c") if c.skin[3].get_luminance() > 0.45 else Color("3d2330")
		var glint: Color = eye[3]
		if eye[2].get_luminance() < 0.20:
			glint = glint.lerp(Color("fff4ee"), 0.42)
		var colors := [ink, eye[1], eye[2], glint, Color.WHITE, Color("e1dee1"), Color("ebc054")]
		if is_far_diag:
			# 远侧眼落于 x=28..31 (pose=1) / x=19..16 (pose=5)，47-x 严格镜像且与近眼同一视线方向！
			var far_step := 1 if turn > 0 else -1
			var x_far := p.x
			if blink:
				Ink.stamp(image, ["0..0", ".00."], colors, x_far, p.y, far_step)
			else:
				Ink.stamp(image, DIAG_FAR_EYES[shape_idx], colors, x_far, p.y - 2, far_step)
		else:
			var x := p.x - step * 4
			if blink:
				var blink_pat: Array = [".0..0.", "..000."] if is_profile else ["0....0", ".0000."]
				Ink.stamp(image, blink_pat, colors, x, p.y, step)
			else:
				var eye_pattern: Array = PROFILE_EYES[shape_idx] if is_profile else EYES[shape_idx]
				Ink.stamp(image, eye_pattern, colors, x, p.y - 2, step)
	return image


static func face(r: Dictionary, pose: int, c: Dictionary, blink: bool) -> Image:
	var image := face_base(r, pose, c)
	if pose != 3:
		image.blend_rect(eyes_layer(r, pose, c, blink), Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	return image


static func eye_icon(shape: int, c: Dictionary) -> Image:
	## 角色自定义界面「眼型」缩略图（动态跟随当前所选左右瞳色）。
	var image := Image.create_empty(16, 7, false, Image.FORMAT_RGBA8)
	var shape_idx := clampi(shape, 0, EYES.size() - 1)
	var r_eye: Array = c.get("right_eye", c.eyes)
	var l_eye: Array = c.get("left_eye", c.eyes)
	var r_glint: Color = r_eye[3].lerp(Color("fff4ee"), 0.42) if r_eye[2].get_luminance() < 0.20 else r_eye[3]
	var l_glint: Color = l_eye[3].lerp(Color("fff4ee"), 0.42) if l_eye[2].get_luminance() < 0.20 else l_eye[3]
	var r_cols := [Color("60333c"), r_eye[1], r_eye[2], r_glint, Color.WHITE, Color("e1dee1"), Color("ebc054")]
	var l_cols := [Color("60333c"), l_eye[1], l_eye[2], l_glint, Color.WHITE, Color("e1dee1"), Color("ebc054")]
	var pat: Array = EYES[shape_idx]
	for ry in pat.size():
		var row: String = pat[ry]
		for rx in row.length():
			if row[rx] != ".":
				var idx := int(row[rx])
				image.set_pixel(1 + rx, 1 + ry, r_cols[idx])
				image.set_pixel(14 - rx, 1 + ry, l_cols[idx])
	return image


static func add_ears(image: Image, r: Dictionary, pose: int, c: Dictionary) -> void:
	if not r.ears:
		return
	var colors: Array = c.ears + ([c.ears[1], c.ears[2]] if pose == 3 else [Color("f3968d"), Color("ffcbac")])
	for side: int in [-1, 1]:
		var turn: int = TURN[pose] * side
		if turn == 2:
			continue
		var reach := (10 if r.ears == 2 else 6) - 3 * maxi(0, turn)
		Ink.stamp(image, EARS[r.ears], colors, 24 + side * reach, 6 if r.ears == 2 else 2, side)


# ==============================================================================
# HairVolumeBuffer 核心组件：表面吸附 Socket 发束 + 语义染发 + 延迟统一内蚀描边
# ==============================================================================

static func _stamp_ascii_vol(
	tone_buf: PackedByteArray,
	layer_buf: PackedByteArray,
	pat: Array,
	x0: int,
	y0: int,
	step: int,
	layer_tag: int
) -> void:
	for ry in pat.size():
		var py := y0 + ry
		if py < 0 or py >= Ink.BOOT_ROW:
			continue
		var row: String = pat[ry]
		for rx in row.length():
			var ch: String = row[rx]
			if ch == ".":
				continue
			var px := x0 + rx * step
			if px < 0 or px >= W:
				continue
			var idx := py * W + px
			tone_buf[idx] = maxi(1, int(ch))
			layer_buf[idx] = layer_tag


static func _scan_hair_edge_x(tone_buf: PackedByteArray, y_center: int, side: int, fallback_reach: int) -> int:
	## 从头壳中轴向 side (-1=左, +1=右) 扫描当前发体真实边界，使双丸子/双马尾自动贴合瘦发与蓬发，0 悬空 0 陷落！
	var cx := 23 if side < 0 else 24
	var best_edge := -1
	for dy in [-1, 0, 1]:
		var py := clampi(y_center + dy, 6, 38)
		var x := cx
		while x >= 1 and x < W - 1:
			if tone_buf[py * W + x] > 0:
				if best_edge < 0 or (side < 0 and x < best_edge) or (side > 0 and x > best_edge):
					best_edge = x
			x += side
	if best_edge < 0:
		return clampi(cx + side * fallback_reach, 3, W - 4)
	return best_edge


static func _inject_socket_locks(
	tone_buf: PackedByteArray,
	layer_buf: PackedByteArray,
	ribbons_out: Array,
	locks: int,
	pose: int
) -> void:
	if locks <= 0:
		return
	# Socket Apex: 11 冲天翘呆毛
	if locks == 11:
		var sign_x := -1 if pose in [1, 3, 4] else 1
		var tag_s := LayerTag.BACK_LOCK if pose == 3 else LayerTag.FRONT_LOCK
		_stamp_ascii_vol(tone_buf, layer_buf, SPROUT_VOL, 11 if sign_x > 0 else 36, 0, sign_x, tag_s)
		return

	# 后视图专属高马尾 (locks == 4)
	if pose == 3 and locks == 4:
		_stamp_ascii_vol(tone_buf, layer_buf, BACK_PONY_VOL, 15, 4, 1, LayerTag.BACK_LOCK)
		return

	for side: int in [-1, 1]:
		var turn: int = TURN[pose] * side
		if locks in [6, 9] and side != (1 if pose == 3 else -1):
			continue
		if turn == 2 or (locks == 4 and turn > 0):
			continue
		var base_reach := 11 - maxi(0, turn) * 3
		var cx := 23 if side == -1 else 24
		var is_profile_back := (turn == -2) # 纯侧面脑后方向 (pose=2 时 side=-1)
		var is_diag_far := (turn == 1)      # 3/4 斜侧远侧后方 (严禁扫到前额刘海上！必须藏在远侧头壳/脸颊后方透视微露！)

		match locks:
			1: # SOCKET_HIGH_PAIR: 双丸子 (12px 宽 BUN_VOL 严格吸附于两侧颅顶弧线外侧，3/4 远侧团子从远颅角自然微露！)
				var edge1 := _scan_hair_edge_x(tone_buf, 9, side, 9)
				if is_diag_far:
					_stamp_ascii_vol(tone_buf, layer_buf, BUN_VOL, cx + side * 6, 1, side, LayerTag.BACK_LOCK)
				elif is_profile_back:
					_stamp_ascii_vol(tone_buf, layer_buf, BUN_VOL, edge1 - side * 2, 1, side, LayerTag.BACK_LOCK)
				else:
					_stamp_ascii_vol(tone_buf, layer_buf, BUN_VOL, edge1 - side * 1, 0, side, LayerTag.BACK_LOCK)
			2, 6: # SOCKET_BRAID_FRONT: 肩前麻花辫 / 侧麻花
				if pose == 3:
					var bx := cx + side * 9
					_stamp_ascii_vol(tone_buf, layer_buf, BACK_BRAID_VOL, bx, 16, side, LayerTag.BACK_LOCK)
					ribbons_out.append([bx + side * 2, 33, side])
				elif is_diag_far:
					var start_df := cx + side * 6
					for n in 4:
						var fl_d := n % 2 == 1
						_stamp_ascii_vol(tone_buf, layer_buf, BRAID_SEG_VOL, start_df + (5 * side if fl_d else 0), 21 + 3 * n, -side if fl_d else side, LayerTag.BACK_LOCK)
					ribbons_out.append([start_df, 33, side])
				else:
					var start_br: int = (cx + side * 6) if is_profile_back else (cx + side * (base_reach - 1))
					_stamp_ascii_vol(tone_buf, layer_buf, BRAID_KNOT_VOL, start_br, 17, side, LayerTag.FRONT_LOCK)
					for n in 4:
						var fl := n % 2 == 1
						_stamp_ascii_vol(tone_buf, layer_buf, BRAID_SEG_VOL, start_br + (6 * side if fl else 0), 20 + 3 * n, -side if fl else side, LayerTag.FRONT_LOCK)
					ribbons_out.append([start_br, 33, side])
			3, 9: # SOCKET_TWIN_MID: 双马尾 / 侧马尾
				var sy := 8 if locks == 9 else 12
				if is_diag_far:
					_stamp_ascii_vol(tone_buf, layer_buf, TAIL_VOL, cx + side * 8, 13, side, LayerTag.BACK_LOCK)
				elif is_profile_back:
					var edge3_p := _scan_hair_edge_x(tone_buf, sy + 2, side, 9)
					_stamp_ascii_vol(tone_buf, layer_buf, TAIL_VOL, edge3_p - side * 2, sy - 1, side, LayerTag.BACK_LOCK)
				else:
					var edge3 := _scan_hair_edge_x(tone_buf, sy + 2, side, base_reach)
					var start3 := clampi(edge3 - side * 2, 1 if side < 0 else 26, 21 if side < 0 else 46)
					_stamp_ascii_vol(tone_buf, layer_buf, TAIL_VOL, start3, sy - 1, side, LayerTag.BACK_LOCK)
			5: # SOCKET_LOW_PAIR: 低双髻
				var edge5 := _scan_hair_edge_x(tone_buf, 21, side, base_reach)
				if is_diag_far:
					_stamp_ascii_vol(tone_buf, layer_buf, BUN_VOL, cx + side * 4, 19, side, LayerTag.BACK_LOCK)
				elif is_profile_back:
					_stamp_ascii_vol(tone_buf, layer_buf, BUN_VOL, edge5 - side * 2, 18, side, LayerTag.BACK_LOCK)
				else:
					_stamp_ascii_vol(tone_buf, layer_buf, BUN_VOL, edge5 - side * 2, 18, side, LayerTag.BACK_LOCK)
			7: # SOCKET_TWIN_MID: 短双尾
				if is_diag_far:
					_stamp_ascii_vol(tone_buf, layer_buf, SHORT_TAIL_VOL, cx + side * 6, 13, side, LayerTag.BACK_LOCK)
				elif is_profile_back:
					var edge7_p := _scan_hair_edge_x(tone_buf, 13, side, 9)
					_stamp_ascii_vol(tone_buf, layer_buf, SHORT_TAIL_VOL, edge7_p - side * 2, 10, side, LayerTag.BACK_LOCK)
				else:
					var edge7 := _scan_hair_edge_x(tone_buf, 13, side, base_reach)
					var start7 := clampi(edge7 - side * 2, 1 if side < 0 else 26, 21 if side < 0 else 46)
					_stamp_ascii_vol(tone_buf, layer_buf, SHORT_TAIL_VOL, start7, 10, side, LayerTag.BACK_LOCK)
			8: # SOCKET_HIGH_PAIR: 折耳髻
				var edge8 := _scan_hair_edge_x(tone_buf, 9, side, 9)
				if is_diag_far:
					_stamp_ascii_vol(tone_buf, layer_buf, LOOP_VOL, cx + side * 5, 1, side, LayerTag.BACK_LOCK)
				elif is_profile_back:
					_stamp_ascii_vol(tone_buf, layer_buf, LOOP_VOL, edge8 - side * 1, 1, side, LayerTag.BACK_LOCK)
				else:
					_stamp_ascii_vol(tone_buf, layer_buf, LOOP_VOL, edge8 - side * 1, 0, side, LayerTag.BACK_LOCK)
			10: # SOCKET_LOW_PAIR: 双环辫
				var edge10 := _scan_hair_edge_x(tone_buf, 20, side, base_reach)
				if is_diag_far:
					_stamp_ascii_vol(tone_buf, layer_buf, LOOP_VOL, cx + side * 6, 17, side, LayerTag.BACK_LOCK)
				elif is_profile_back:
					_stamp_ascii_vol(tone_buf, layer_buf, LOOP_VOL, edge10 - side * 1, 16, side, LayerTag.BACK_LOCK)
				else:
					_stamp_ascii_vol(tone_buf, layer_buf, LOOP_VOL, edge10 - side * 1, 16, side, LayerTag.BACK_LOCK)
			4: # SOCKET_PONY_HIGH: 高马尾（正面/侧面从后脑侧上方蓬松探出）
				if side == 1 and turn == 0:
					continue
				var edge4 := _scan_hair_edge_x(tone_buf, 11, side, 9)
				_stamp_ascii_vol(tone_buf, layer_buf, PONY_VOL, edge4 - side * 1, 2 if turn else 0, side, LayerTag.BACK_LOCK)


static func _prune_tiny_volume_islands(tone_buf: PackedByteArray, layer_buf: PackedByteArray, min_area: int = 4) -> void:
	var seen := PackedByteArray()
	seen.resize(W * H)
	for y in range(H):
		for x in range(W):
			var root_i := y * W + x
			if seen[root_i] != 0 or tone_buf[root_i] == 0:
				continue
			var comp: Array[int] = [root_i]
			var q: Array[int] = [root_i]
			seen[root_i] = 1
			while not q.is_empty():
				var cur: int = q.pop_back()
				var cy := cur / W
				var cx := cur % W
				for dy: int in [-1, 0, 1]:
					for dx: int in [-1, 0, 1]:
						if dy == 0 and dx == 0:
							continue
						var ny: int = cy + dy
						var nx: int = cx + dx
						if ny >= 0 and ny < H and nx >= 0 and nx < W:
							var ni: int = ny * W + nx
							if seen[ni] == 0 and tone_buf[ni] > 0:
								seen[ni] = 1
								q.append(ni)
								comp.append(ni)
			if comp.size() < min_area:
				for ci in comp:
					tone_buf[ci] = 0
					layer_buf[ci] = 0


static func _build_face_skin_mask(pose: int, ear_mode: int) -> PackedByteArray:
	var mask := PackedByteArray()
	mask.resize(W * H)
	if pose == 3:
		return mask
	var turn_abs := absi(TURN[pose])
	var flip := TURN[pose] < 0
	var rows: Array = JAW[turn_abs]
	for i in rows.size():
		var py := 8 + i
		var a: int = (47 - int(rows[i][1])) if flip else int(rows[i][0])
		var b: int = (47 - int(rows[i][0])) if flip else int(rows[i][1])
		for px in range(a, b + 1):
			mask[py * W + px] = 1
	# 纯侧露耳 (ear_mode != 1) 时把 2×3 蜜桃小软耳纳入前景皮肤掩码
	if turn_abs == 2 and ear_mode != 1:
		for py in range(21, 24):
			for ex in range(18, 20):
				var px := (47 - ex) if flip else ex
				mask[py * W + px] = 2 # 2 = 侧耳像素标记
	return mask


static func _assign_semantic_dye(
	dye_ch: PackedByteArray,
	tone_buf: PackedByteArray,
	layer_buf: PackedByteArray,
	r: Dictionary,
	pose: int,
	back_span: Vector2i,
	front_span: Vector2i
) -> void:
	## 4 模式分部件语义双色染发（描边前分配通道，使双色外描边 100% 自动跟随各自主/副色阶！）：
	##   0 = 发尾渐变 (Local-V Ombre)：后发与外挂长发束独立按局部底部 ~30% 渐变，绝不把齐刘海额前误染花！
	##   1 = 阴阳半染 (Bilateral Split)：按透视中轴切分左右双色。
	##   2 = 内层挑染 (Inner Under-Dye)：表发(头顶+前刘海)主色，颈肩里层后发 + 耳挂内侧细绺副色！
	##   3 = 发束挑染 (Accent Locks)：点亮全部外挂发束（无外挂发束时点亮双侧耳前 2px 挑染束）。
	var mode := int(r.get("dye", 0))
	var split: int = 24 + TURN[pose] * 3
	var has_locks := int(r.get("locks", 0)) > 0
	var b_ymin := mini(back_span.x, 10)
	var b_ymax := maxi(back_span.y, 24)
	var b_h := maxi(1, b_ymax - b_ymin)
	var f_ymin := mini(front_span.x, 8)
	var f_ymax := maxi(front_span.y, 18)
	var f_h := maxi(1, f_ymax - f_ymin)

	for y in range(H):
		for x in range(W):
			var idx := y * W + x
			if tone_buf[idx] == 0:
				continue
			var lyr := layer_buf[idx]
			var dye_state := 0
			match mode:
				0: # Local-V Ombre Tips (3 阶水彩柔化渐变：发梢主副色间带 2px 50% 柔和过渡层 dye_state=2，100% 还原原版蓝鲸娘通透水彩发尾！)
					var ex_o := (47 - x) if (TURN[pose] < 0) else x
					var wave_lut := [0, 0, 1, 1, 2, 1, 0, -1]
					var stagger: int = int(wave_lut[posmod(ex_o, 8)])
					var outer_lift := 1 if absi(ex_o - 24) >= 10 else 0
					if lyr in [LayerTag.BACK_LEN, LayerTag.BACK_LOCK]:
						var thresh_b := maxi(19, b_ymax - maxi(5, int(round(float(b_h) * 0.30)))) + stagger - outer_lift
						if y >= thresh_b + 1:
							dye_state = 1
						elif y >= thresh_b - 1:
							dye_state = 2
					elif lyr == LayerTag.FRONT_LOCK:
						if y >= 27 + stagger:
							dye_state = 1
						elif y >= 25 + stagger:
							dye_state = 2
					elif lyr == LayerTag.FRINGE:
						# 仅垂过肩线的前发长辫（如 Qwen 单侧编发 f_h >= 22, y >= 27）参与发尾渐变，耳颊侧鬓保持纯净主发色（100% 还原原版蓝鲸娘干净侧颜！）
						if f_h >= 22 and y >= 26:
							if y >= 28 + stagger:
								dye_state = 1
							elif y >= 26 + stagger:
								dye_state = 2
				1: # Bilateral Perspective Split
					if ((x < split) if pose == 3 else (x >= split)):
						dye_state = 1
				2: # Anime Inner Under-Dye (耳挂染 / 内层染)
					if pose == 3:
						var stagger_u := posmod(x / 2, 3)
						if y >= b_ymax - 4 + (stagger_u % 2):
							dye_state = 1
					else:
						if lyr == LayerTag.BACK_LEN and y >= 17:
							dye_state = 1
						elif lyr == LayerTag.FRINGE and y >= 18:
							var turn := TURN[pose]
							if (turn == 0 and x in [14, 15, 32, 33]) or (turn == 1 and x in [15, 16]) or (turn == -1 and x in [31, 32]) or (turn == 2 and x in [20, 21]) or (turn == -2 and x in [26, 27]):
								dye_state = 1
				3, _: # Accent Locks / Money-Piece Streaks
					if has_locks:
						if lyr in [LayerTag.BACK_LOCK, LayerTag.FRONT_LOCK]:
							dye_state = 1
					else:
						var curve := clampi((y - 6) / 4, 0, 4)
						if y >= 9 and (absi(x - split + 5 + curve) <= 1 or absi(x - split - 6 - curve) <= 1):
							dye_state = 1
			if dye_state > 0:
				dye_ch[idx] = dye_state


static func _outline_standalone_volume(tone_buf: PackedByteArray, colors: Array) -> Image:
	## 供 UI 缩略图与独立前发/发束检查调用的延迟内蚀式单部件描边渲染。
	var img := Ink.canvas()
	for y in range(H):
		for x in range(W):
			var idx := y * W + x
			var t := tone_buf[idx]
			if t == 0:
				continue
			var touches_air := (
				y == 0 or tone_buf[idx - W] == 0
				or y == H - 1 or tone_buf[idx + W] == 0
				or x == 0 or tone_buf[idx - 1] == 0
				or x == W - 1 or tone_buf[idx + 1] == 0
			)
			var final_t := 0 if touches_air else (1 if t == 4 else clampi(t, 1, 3))
			img.set_pixel(x, y, colors[final_t])
	return img


static func fringe(style: int, pose: int, colors: Array) -> Image:
	## 独立前发渲染（供 UI「前发」缩略图及局部契约检测使用）。
	var image := Ink.canvas()
	if pose == 3:
		return image
	var turn: int = TURN[pose]
	var f_idx := clampi(style, 0, HairNB.FRONT_HAIRS.size() - 1)
	var key := "side" if absi(turn) == 2 else ("diag" if absi(turn) == 1 else "front")
	var tone_buf := PackedByteArray(); tone_buf.resize(W * H)
	var layer_buf := PackedByteArray(); layer_buf.resize(W * H)
	HairNB.stamp_volume_buffer(tone_buf, layer_buf, HairNB.FRONT_HAIRS[f_idx][key], LayerTag.FRINGE, turn < 0, false)
	return _outline_standalone_volume(tone_buf, colors)


static func _locks(image: Image, locks: int, pose: int, colors: Array) -> void:
	## 独立外挂发束渲染（供 UI「发束」缩略图使用）。
	if locks <= 0:
		return
	var tone_buf := PackedByteArray(); tone_buf.resize(W * H)
	var layer_buf := PackedByteArray(); layer_buf.resize(W * H)
	var ribbons: Array = []
	_inject_socket_locks(tone_buf, layer_buf, ribbons, locks, pose)
	var out := _outline_standalone_volume(tone_buf, colors)
	var palette := colors + [Color("8c3440"), Color("ec7c65")]
	for rb in ribbons:
		Ink.stamp(out, RIBBON, palette, int(rb[0]), int(rb[1]), int(rb[2]))
	image.blend_rect(out, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)


static func hair(
	r: Dictionary,
	pose: int,
	c: Dictionary,
	include_fringe: bool = true,
	hat_occ: Dictionary = {}
) -> Dictionary:
	## HairVolumeBuffer 7 阶段无缝融合合成：
	##   1. 注入无外框体积 (BACK_LEN -> CROWN -> FRINGE -> Socket Surface-Snap LOCKS)
	##   2. 跨深度层 1px 柔影 + 纯侧面天使光环连续桥接
	##   3. 帽饰体积裁切与 <=3px 悬浮孤岛消除
	##   4. 4 模式分部件语义双色染发
	##   5. 延迟统一内蚀式外描边（0% 假发套内黑缝，100% 连续外轮廓，刘海压脸柔边）
	##   6-7. 查表上色并回写 back / front 双深度层
	var n := W * H
	var tone_buf := PackedByteArray(); tone_buf.resize(n)
	var layer_buf := PackedByteArray(); layer_buf.resize(n)
	var dye_ch := PackedByteArray(); dye_ch.resize(n)

	var turn: int = TURN[pose]
	var turn_abs := absi(turn)
	var flip := turn < 0
	var h_idx := clampi(int(r.get("hair", 0)), 0, HairNB.BACK_HAIRS.size() - 1)
	var f_idx := clampi(int(r.get("bangs", 0)), 0, HairNB.FRONT_HAIRS.size() - 1)
	var ear_mode: int = HairNB.FRONT_EAR_MODES[f_idx] if include_fringe else 0
	var locks_idx := int(r.get("locks", 0))

	var back_span := Vector2i(46, -1)
	var front_span := Vector2i(46, -1)

	# Stage 1A: 注入后发垂片体积 -> Socket 外挂后发束 -> 标准颅顶基底 -> 前刘海与侧鬓（严格物理前后深度：前发与颅顶自然遮挡远侧后发束根部！）
	if pose == 3:
		back_span = HairNB.stamp_volume_buffer(tone_buf, layer_buf, HairNB.BACK_HAIRS[h_idx]["back"], LayerTag.BACK_LEN, false, false)
	else:
		var key_b := "side_back" if turn_abs == 2 else ("diag_back" if turn_abs == 1 else "front_back")
		back_span = HairNB.stamp_volume_buffer(tone_buf, layer_buf, HairNB.BACK_HAIRS[h_idx][key_b], LayerTag.BACK_LEN, flip, false)

	var ribbons: Array = []
	if locks_idx > 0 and locks_idx != 11:
		_inject_socket_locks(tone_buf, layer_buf, ribbons, locks_idx, pose)

	if pose != 3:
		var key_c := "side_crown" if turn_abs == 2 else ("diag_crown" if turn_abs == 1 else "front_crown")
		var cr_span := HairNB.stamp_volume_buffer(tone_buf, layer_buf, HairNB.BACK_HAIRS[h_idx][key_c], LayerTag.CROWN, flip, false)
		front_span = cr_span
		if include_fringe:
			# 若前后发均自带顶置呆毛 (h in [12,14,18] 且 f in [13,15,19])，自动收起后发 y<=6 顶呆毛，优先展示前发呆毛杜绝双呆毛打架！
			if h_idx in [12, 14, 18] and f_idx in [13, 15, 19]:
				for py_ah in range(0, 7):
					for px_ah in range(W):
						var idx_ah := py_ah * W + px_ah
						if layer_buf[idx_ah] in [LayerTag.BACK_LEN, LayerTag.CROWN]:
							tone_buf[idx_ah] = 0
							layer_buf[idx_ah] = 0
			var key_f := "side" if turn_abs == 2 else ("diag" if turn_abs == 1 else "front")
			var fr_span := HairNB.stamp_volume_buffer(tone_buf, layer_buf, HairNB.FRONT_HAIRS[f_idx][key_f], LayerTag.FRINGE, flip, true)
			front_span = Vector2i(mini(front_span.x, fr_span.x), maxi(front_span.y, fr_span.y))
		# 肩前麻花辫 (locks in [2, 6]) 与顶置冲天翘呆毛 (locks == 11) 属于前景 FRONT_LOCK，叠在刘海/肩前
		if locks_idx in [2, 6]:
			ribbons.clear()
			_inject_socket_locks(tone_buf, layer_buf, ribbons, locks_idx, pose)

	if locks_idx == 11:
		_inject_socket_locks(tone_buf, layer_buf, ribbons, locks_idx, pose)

	if locks_idx > 0:
		for y_lk in range(Ink.BOOT_ROW):
			for x_lk in range(W):
				var l_tag := layer_buf[y_lk * W + x_lk]
				if l_tag == LayerTag.BACK_LOCK:
					back_span = Vector2i(mini(back_span.x, y_lk), maxi(back_span.y, y_lk))
				elif l_tag == LayerTag.FRONT_LOCK:
					front_span = Vector2i(mini(front_span.x, y_lk), maxi(front_span.y, y_lk))

	# Stage 2: 纯侧面颅顶 × 前发交界带（x=17..22, y=11..14）天使光环连续桥接
	if turn_abs == 2 and include_fringe:
		for py in range(12, 15):
			for ex in range(18, 22):
				var px := (47 - ex) if flip else ex
				var idx_r := py * W + px
				if tone_buf[idx_r] == 2:
					var l_px := px - 1
					var r_px := px + 1
					if l_px >= 0 and r_px < W and (tone_buf[py * W + l_px] == 3 or tone_buf[py * W + r_px] == 3):
						if py > 0 and tone_buf[(py - 1) * W + px] > 0 and tone_buf[(py + 1) * W + px] > 0:
							tone_buf[idx_r] = 3

	# Stage 3: 帽饰体积空间裁切 + <=3px 悬浮孤立像素清理
	var hat_cov: PackedByteArray = hat_occ.get("cov_mask", PackedByteArray())
	var hat_cut: PackedByteArray = hat_occ.get("cut_mask", PackedByteArray())
	if hat_cut.size() == n:
		for i in range(n):
			if hat_cut[i] != 0:
				tone_buf[i] = 0
				layer_buf[i] = 0
		_prune_tiny_volume_islands(tone_buf, layer_buf, 4)
	elif turn_abs == 1:
		_prune_tiny_volume_islands(tone_buf, layer_buf, 4)

	# Stage 4: 4 模式语义化双色染发分配
	var has_tips: bool = (c.get("tips", []) as Array).size() >= 4
	if has_tips:
		_assign_semantic_dye(dye_ch, tone_buf, layer_buf, r, pose, back_span, front_span)

	# Stage 5-7: 延迟统一内蚀式外描边 + 查表上色 + 双深度层分流输出
	var face_mask := _build_face_skin_mask(pose, ear_mode)
	var has_hat_cov := (hat_cov.size() == n)
	var back_img := Ink.canvas()
	var front_img := Ink.canvas()

	for y in range(H):
		for x in range(W):
			var idx := y * W + x
			var t := tone_buf[idx]
			if t == 0:
				continue
			var lyr := layer_buf[idx]
			var is_front := lyr >= LayerTag.CROWN

			var up_e := (y == 0) or (tone_buf[idx - W] == 0)
			var dn_e := (y == H - 1) or (tone_buf[idx + W] == 0)
			var lf_e := (x == 0) or (tone_buf[idx - 1] == 0)
			var rt_e := (x == W - 1) or (tone_buf[idx + 1] == 0)
			var touches_air := up_e or dn_e or lf_e or rt_e

			# 同材质内部像素（4-邻域全在联合发体体积内）：严禁写 0！100% 根除假发套分界黑线！
			var final_tone := 1 if t == 4 else clampi(t, 1, 3)

			if touches_air:
				# 检查相邻空像素中是否存在未被帽子实体遮盖的暴露空气或脸部接触边
				var exposed_air := false
				var touches_face_down := false
				var touches_face_side := false
				var touches_ear_only := true

				for off: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
					var nx := x + off.x
					var ny := y + off.y
					if ny < 0 or ny >= H or nx < 0 or nx >= W:
						exposed_air = true
						touches_ear_only = false
						continue
					var ni := ny * W + nx
					if tone_buf[ni] != 0:
						continue
					if has_hat_cov and hat_cov[ni] != 0:
						continue
					var fm := face_mask[ni]
					if fm == 0:
						exposed_air = true
						touches_ear_only = false
					elif fm == 2:
						# 相邻空位是纯侧裸露软耳
						if is_front:
							touches_face_side = true
					else:
						touches_ear_only = false
						if off.y > 0:
							touches_face_down = true
						else:
							touches_face_side = true

				if exposed_air:
					final_tone = 0
				elif is_front and (touches_face_down or touches_face_side):
					# 对标原版麦麦与蓝鲸娘手绘工艺：刘海发梢与脸侧垂鬓接触皮肤的内沿统一使用柔和暖发影 tone 1（绝不画死黑 tone 0 头盔横杠！）
					final_tone = 1
				elif not is_front and turn_abs == 2 and touches_ear_only:
					# 纯侧耳廓正后方后发：退让为柔和 tone 1 暗影，杜绝与软耳外框挤成双黑块！
					final_tone = 1

			var col: Color
			if has_tips and dye_ch[idx] == 1:
				col = c.tips[final_tone]
			elif has_tips and dye_ch[idx] == 2:
				col = (c.hair[final_tone] as Color).lerp(c.tips[final_tone] as Color, 0.52)
			else:
				col = c.hair[final_tone]
			if is_front:
				front_img.set_pixel(x, y, col)
			else:
				back_img.set_pixel(x, y, col)

	# Stage 7B: 麻花辫发尾蝴蝶结盖层（不参与发丝描边融合）
	if not ribbons.is_empty():
		var base_r: Array = c.tips if (has_tips and int(r.get("dye", 0)) == 3) else c.hair
		var rib_pal: Array = base_r + [Color("8c3440"), Color("ec7c65")]
		var target_rib := back_img if pose == 3 else front_img
		for rb in ribbons:
			Ink.stamp(target_rib, RIBBON, rib_pal, int(rb[0]), int(rb[1]), int(rb[2]))

	return {"back": back_img, "front": front_img}
