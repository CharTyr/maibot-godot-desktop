extends RefCounted
## 48 × 46 像素坐标。前发与后发独立分层，全部采用 Nano Banana 四阶色阶像素模板，不绘制嘴部。
const Ink = preload("res://scripts/valley_character_ink.gd")
const HairNB = preload("res://scripts/valley_character_hair_nb.gd")
const TURN := [0, 1, 2, 0, -2, -1, 0]

# 正面、斜面、侧面。逐行标出同一张脸在不同朝向上的左右边界，首行为 y=8。
const JAW := [
	[[18,29],[16,31],[15,32],[14,33],[14,33],[13,34],[13,34],[13,34],[13,34],[13,34],
	 [13,34],[13,34],[13,34],[13,34],[13,34],[13,34],[14,33],[15,32],[16,31],[18,29]],
	[[19,28],[17,30],[16,31],[15,32],[14,32],[14,32],[14,33],[14,33],[14,33],[14,33],
	 [14,33],[14,33],[14,33],[14,33],[15,33],[15,32],[16,32],[17,31],[18,30],[20,28]],
	[[20,27],[19,29],[18,30],[18,31],[18,31],[18,32],[18,32],[18,32],[18,32],[18,32],
	 [18,32],[18,32],[19,32],[19,32],[19,33],[19,33],[19,33],[20,32],[21,31],[22,30]],
]

# 11 款 Q 版像素眼型（0:睫毛深色, 1:虹膜暗部, 2:虹膜主色, 3:虹膜亮泽, 4:纯白高光, 5:柔和眼白, 6:璀璨金芒竖瞳）
# 0 杏眼, 1 圆眼, 2 垂眼, 3 丹凤, 4 猫瞳, 5 星瞳, 6 半眯, 7 月牙, 8 水灵瞳(蓝鲸), 9 琥珀瞳(亚莎), 10 金竖瞳(玛丽娜)
# Six eyelash pixels use palette index 0. Keep the row distinct from a hex color literal.
const FULL_LASH_ROW := "000" + "000"
const EYES := [
	[".00000", "000111", ".05131", "..4232", "...222"],
	["..000.", "001410", ".04121", "..4232", "...422"],
	["...000", ".00111", "004131", "..5232", "...222"],
	["00....", FULL_LASH_ROW, ".04131", "..5232", "...22."],
	["0....0", "000001", ".04201", "..4203", "...202"],
	[".0000.", "001410", ".04442", "..5243", "...233"],
	["......", FULL_LASH_ROW, ".51112", "..4233", "...22."],
	["......", ".0000.", "004220", ".52332", "......"],
	["..000.", "000111", "0.5141", "..4242", "..4222"],
	[".00000", "000111", ".05141", "..4212", "..4232"],
	[".00000", "000161", ".05161", "..4262", "...222"],
]

const PROFILE_EYES := [
	[".0000.", "00011.", ".0413.", "..422.", "...22."],
	["..000.", ".0141.", ".0412.", "..423.", "...22."],
	["..000.", ".0011.", "00413.", "..523.", "...22."],
	["00....", ".0000.", ".0413.", "..523.", "...22."],
	["0...0.", "00001.", ".0420.", "..420.", "...23."],
	[".0000.", "00141.", ".0442.", "..523.", "...23."],
	["......", "00000.", ".5112.", "..423.", "...22."],
	["......", ".0000.", "00422.", ".5233.", "......"],
	["..000.", ".0111.", ".5141.", "..424.", "..422."],
	[".0000.", "00111.", ".5242.", "..412.", "..423."],
	[".0000.", "00016.", ".0416.", "..426.", "...22."],
]

const BROWS := [[".111."], ["11111"], ["11...", "..111"], ["...11", ".11.."], []]

const EARS := [
	[],
	[".......00", "......020", "....00220", "...022320", "..0234420", ".02145420", "022145410", "022115410", "01121110.", "..01110.."],
	["...0000...", "..032220..", ".0322210..", "032222210.", "022112210.", "011022210.", ".0.0212210", "...0212210", "...0122210", "...0122110", "....01110.", ".....000.."],
	[".......00", "......030", ".....0320", "....03210", "..0032210", ".0321110.", "0322210..", "022110...", "0110....."],
]

const BUN := [
	"...000000...", "..02222210..", ".0221223210.", "022213223210", "021232212210", "012322211220",
	"021322121210", "022121222110", ".0122122110.", "..01111110..", "...000000...",
]
const BRAID := [".12210.", "0123210", "0222110", ".012210", "..0110."]
const RIBBON := [".0440.", ".0550.", "022110", "021210", "01210.", ".010..", "..0..."]
const TAIL := [
	"..00000....", ".0222220...", "022332220..", "0122232210.", "0122123220.", "01222122210",
	".0122122210", "..012212210", "..012212210", "...01212210", "...01212210", "...01212210",
	"...0122210.", "..01222210.", ".012212210.", ".022122210.", "012212210..", "011212210..",
	".0102210...", "..012210...", "..01210....", "...0110....", "....010....", ".....0.....",
]
const PONY := [
	"....000000...", "..002222220..", ".02223322220.", "0222322322210", "0123221232210", "0122212122220",
	".012212212210", "..01121212210", "....012212210", "....012212210", ".....01212210", ".....01212210",
	".....0122210.", ".....0122210.", "....01222210.", "...012212210.", "..012212210..", "..022212210..",
	".0122122210..", ".012102210...", "..010.1210...", "...0..0110...", ".......010...", "........0....",
]
const LOOP := [
	"..00000...", ".02333200.", "0221222210", "0210012210", "010..01220", "010...0210",
	"010...0210", "010..01210", "0210012210", "012112210.", ".0122210..", "..01110...", "...000....",
]
const SPROUT := ["..00000.......", ".02333200.....", "02210012200...", "0210..012210..", "010....012210.", ".0......01221.", "..........1122"]

const BACK_PONY := [
	".....000000......", "....02222220.....", "...0223322210....", "...0122222110....",
	"..012233222210...", ".01233222222110..", ".012222122222210.", "0122221222332210.",
	"0122322122223210.", "0123322122222210.", "0122222212222210.", "0122222212222210.",
	"0122212221222210.", "0122212221222210.", ".012221222122210.", ".012221222122210.",
	"..012221221222210", "..012221222122210", "...01222122212210", "...0122212222110.",
	"...012221222210..", "..012222122210...", "..01222122210....", ".012211122210....",
	".01110122210.....", ".000..012210.....", "......012110.....", ".......0110......",
	"........00.......",
]
const BACK_BRAID := [
	"..1..1...", "..12.11..", "..122110.", "..1222210", ".01233210", ".01122110",
	"..011210.", ".0222110.", ".0232210.", ".0122110.", "..011210.", "..0122210",
	"..0123210", "...012110", "..012110.", "..022210.", "..01210..", "...010...",
]


static func contour(pose: int, skin: Array) -> Image:
	var image := Ink.canvas()
	if pose == 3:
		return image
	var rows: Array = JAW[absi(TURN[pose])]
	for i in rows.size():
		var a: int = rows[i][0]
		var b: int = rows[i][1]
		for x in range(a, b + 1):
			var edge := x == a or x == b or i == rows.size() - 1
			var shade := i < 6 or x == a + 1 or x == b - 1
			image.set_pixel(x, 8 + i, skin[0 if edge else (2 if shade else 3)])
	if TURN[pose] < 0:
		image.flip_x()
	return image


static func eye_pins(r: Dictionary, pose: int) -> Array[Vector2i]:
	var y: int = [22,21,20,22,20,21,22][pose] + [0, -1, 1][r.eye_level]
	var gap: int = [0, -1, 1][r.eye_gap]
	match TURN[pose]:
		1: return [Vector2i(21 - gap, y), Vector2i(29 + mini(0, gap), y)]
		-1: return [Vector2i(18 - mini(0, gap), y), Vector2i(26 + gap, y)]
		2: return [Vector2i(29, y)]
		-2: return [Vector2i(18, y)]
	return [Vector2i(19 - gap, y), Vector2i(28 + gap, y)]


static func face_base(r: Dictionary, pose: int, c: Dictionary) -> Image:
	## 仅绘制脸部轮廓、侧耳、眉毛与腮红/雀斑（不绘制嘴部，眼睛独立于 eyes_layer）。
	var image := contour(pose, c.skin)
	if pose == 3:
		return image
	var pins := eye_pins(r, pose)
	var lips := [c.skin[0], c.skin[0].lerp(c.skin[1], 0.6)]
	var is_profile := absi(TURN[pose]) == 2
	var ink := Color("60333c") if c.skin[3].get_luminance() > 0.45 else Color("3d2330")
	for i in pins.size():
		var p: Vector2i = pins[i]
		var left := i == 1 or pose == 4
		var step := -1 if left else 1
		var x := p.x - step * 4
		if is_profile:
			Ink.stamp(image, ["000", "033", "013", "033", ".00"], c.skin, x - 8 * step, 19, step)
		var brow_pat: Array = BROWS[r.brows]
		if is_profile and brow_pat.size() > 0:
			brow_pat = [[".111."], [".1111"], ["11...", "..11."], ["..11.", ".11.."], []][r.brows]
		Ink.stamp(image, brow_pat, [ink, c.skin[0]], x + step, p.y - 5, step)
		var cheek: int = [[16,31], [18,32], [26], [], [21], [15,29], [16,31]][pose][i]
		var cheek_y: int = [25,24,23,0,23,24,25][pose]
		var blush: Array = (["1111", ".11."] if is_profile else ["11111", ".111."]) if r.face == 2 else (["111", ".11"] if is_profile else ["1111", "..11"])
		if r.eye_level == 2:
			blush = ["11..", ".111"] if r.face == 2 else ["1..", ".11"]
		Ink.stamp(image, blush, c.skin, cheek, cheek_y, step)
		if r.face == 1:
			Ink.stamp(image, ["0.0", ".1."], lips, cheek + step, cheek_y, step)
	return image


static func eyes_layer(r: Dictionary, pose: int, c: Dictionary, blink: bool) -> Image:
	## 独立眼睛图层（支持手绘模式直接单独绘制眼睛，并在眨眼时自动闭合）。
	var image := Ink.canvas()
	if pose == 3:
		return image
	var pins := eye_pins(r, pose)
	var is_profile := absi(TURN[pose]) == 2
	var shape_idx := clampi(int(r.get("eye_shape", 0)), 0, EYES.size() - 1)
	for i in pins.size():
		var p: Vector2i = pins[i]
		var left := i == 1 or pose == 4
		var step := -1 if left else 1
		var eye: Array = c.left_eye if left else c.get("right_eye", c.eyes)
		var ink := Color("60333c") if c.skin[3].get_luminance() > 0.45 else Color("3d2330")
		var glint: Color = eye[3]
		if eye[2].get_luminance() < 0.20:
			glint = glint.lerp(Color("fff4ee"), 0.42)
		var colors := [ink, eye[1], eye[2], glint, Color.WHITE, Color("e1dee1"), Color("ebc054")]
		var x := p.x - step * 4
		if blink:
			var blink_pat: Array = [".0...0", "..000."] if is_profile else ["0....0", ".0000."]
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
	var image := Image.create(16, 7, false, Image.FORMAT_RGBA8)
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
	for side in [-1, 1]:
		var turn: int = TURN[pose] * side
		if turn == 2:
			continue
		var reach := (10 if r.ears == 2 else 6) - 3 * maxi(0, turn)
		Ink.stamp(image, EARS[r.ears], colors, 24 + side * reach, 6 if r.ears == 2 else 2, side)


static func _locks(image: Image, locks: int, pose: int, colors: Array) -> void:
	var palette := colors + [Color("8c3440"), Color("ec7c65")]
	if locks == 11:
		var sign_x := -1 if pose in [1,3,4] else 1
		Ink.stamp(image, SPROUT, colors, 9 if sign_x > 0 else 38, 0, sign_x)
		return
	for side in [-1, 1]:
		var turn: int = TURN[pose] * side
		if locks in [6, 9] and side != (1 if pose == 3 else -1):
			continue
		if turn == 2 or (locks == 4 and turn > 0):
			continue
		var reach := 12 - maxi(0, turn) * 3
		var cx := 23 if side == -1 else 24
		match locks:
			1: Ink.stamp(image, BUN, colors, cx + side * (reach - 5), 0, side)
			2, 6:
				if pose == 3:
					Ink.stamp(image, BACK_BRAID, colors, cx + side * 9, 16, side)
					Ink.stamp(image, RIBBON, palette, cx + side * 11, 33, side)
					continue
				var start: int = cx + side * (reach - (1 if turn == -2 else 2))
				Ink.stamp(image, [".00000.", "0223220", "0122120", ".01110."], colors, start, 17, side)
				for n in 4:
					var flip := n % 2 == 1
					Ink.stamp(image, BRAID, colors, start + (6 * side if flip else 0), 20 + 3 * n, -side if flip else side)
				Ink.stamp(image, RIBBON, palette, start, 33, side)
			3, 9: Ink.stamp(image, TAIL, colors, cx + side * reach, 7 if locks == 9 else 11, side)
			5: Ink.stamp(image, BUN, colors, cx + side * (reach - 4), 18, side)
			7:
				Ink.stamp(image, TAIL.slice(0, 7) + ["..01221220.", "..01212210.", "..0102210..", "...001210..", ".....0110..", "......00..."], colors, cx + side * reach, 10, side)
			8: Ink.stamp(image, LOOP, colors, cx + side * (reach - 1), 0, side)
			10: Ink.stamp(image, LOOP, colors, cx + side * (reach + 1), 16, side)
			4:
				if side == 1 and turn == 0:
					continue
				Ink.stamp(image, PONY, colors, cx + side * (11 if turn else 9), 3 if turn else 0, side)


static func fringe(style: int, pose: int, colors: Array) -> Image:
	## 独立前发（刘海 + 脸侧鬓发束），由 Nano Banana 三视图像素原图提取量化。
	var image := Ink.canvas()
	if pose == 3:
		return image
	var turn: int = TURN[pose]
	var f_idx := clampi(style, 0, HairNB.FRONT_HAIRS.size() - 1)
	var key := "side" if absi(turn) == 2 else ("diag" if absi(turn) == 1 else "front")
	HairNB.stamp_encoded(image, HairNB.FRONT_HAIRS[f_idx][key], colors, turn < 0)
	return image


static func _dye(image: Image, recipe: Dictionary, pose: int, c: Dictionary, end_y: int) -> void:
	var bounds := image.get_used_rect()
	var split: int = 24 + TURN[pose] * 3
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var tint: bool = y >= end_y - 8 + posmod(x / 2, 4)
			if recipe.dye == 1:
				tint = x < split if pose == 3 else x >= split
			elif recipe.dye == 2:
				var curve := clampi((y - 4) / 3, 0, 5) - maxi(0, y - 22) / 4
				tint = y >= 5 and (absi(x - split + 4 + curve) <= 1 or absi(x - split - 5 - curve) <= 1)
			if tint:
				var index: int = c.hair.find(image.get_pixel(x, y))
				if index >= 0:
					image.set_pixel(x, y, c.tips[index])


static func hair(r: Dictionary, pose: int, c: Dictionary, include_fringe: bool = true) -> Dictionary:
	## Nano Banana 前发 + 后发双层独立合成：
	##   - back: 后发垂顺体积 + 发束 (locks)
	##   - front: 后发颅顶基底 (crown) + 前发刘海鬓束 (fringe)
	var back := Ink.canvas()
	var front := Ink.canvas()
	var turn: int = TURN[pose]
	var flip := turn < 0
	var h_idx := clampi(int(r.get("hair", 0)), 0, HairNB.BACK_HAIRS.size() - 1)
	var over_lengths: bool = h_idx in [2, 3, 4, 7, 8, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20] and r.locks in [1, 2, 3, 5, 6, 7, 9, 10]
	if pose == 3 and r.locks in [2, 5, 6, 10]:
		over_lengths = true
	if r.locks != 11 and not over_lengths and not (pose == 3 and r.locks == 4):
		_locks(back, r.locks, pose, c.hair)
	var lengths := Ink.canvas()
	if pose == 3:
		HairNB.stamp_encoded(lengths, HairNB.BACK_HAIRS[h_idx]["back"], c.hair, false)
		if r.locks == 4:
			Ink.stamp(lengths, BACK_PONY, c.hair, 15, 4)
		elif r.locks in [3, 7, 9]:
			for side in [-1, 1]:
				if r.locks == 9 and side < 0:
					continue
				var ty: int = {3: 12, 7: 11, 9: 8}[r.locks]
				var tx := 13 if side < 0 else 34
				Ink.stamp(lengths, [".1..00", "..1122", "..1222", ".12211", "1..11.", "...0.."], c.hair, tx, ty, side)
	else:
		var key_b := "side_back" if absi(turn) == 2 else ("diag_back" if absi(turn) == 1 else "front_back")
		var key_c := "side_crown" if absi(turn) == 2 else ("diag_crown" if absi(turn) == 1 else "front_crown")
		HairNB.stamp_encoded(lengths, HairNB.BACK_HAIRS[h_idx][key_b], c.hair, flip)
		HairNB.stamp_encoded(front, HairNB.BACK_HAIRS[h_idx][key_c], c.hair, flip)
	back.blend_rect(lengths, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	if over_lengths:
		_locks(back, r.locks, pose, c.hair)
	if pose != 3 and include_fringe:
		front.blend_rect(fringe(r.bangs, pose, c.hair), Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	if r.locks == 11:
		_locks(front, r.locks, pose, c.hair)
	if r.tips:
		var end_y := maxi(front.get_used_rect().end.y, back.get_used_rect().end.y)
		_dye(back, r, pose, c, end_y)
		_dye(front, r, pose, c, end_y)
	return {"back": back, "front": front}
