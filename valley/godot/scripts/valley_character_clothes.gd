extends RefCounted
## 衣物、帽饰和眼镜各自生成透明图层。所有套装共用脚位和领口。
const Ink = preload("res://scripts/valley_character_ink.gd")
const Head = preload("res://scripts/valley_character_head.gd")
const RIG := [Vector3i(18,25,41), Vector3i(20,27,41), Vector3i(22,23,41),
	Vector3i(18,25,42), Vector3i(20,21,41), Vector3i(16,23,41)]
const FABRICS := [
	[0x442b30,0x644327,0x8b6a3b,0xb79050], [0x4f303b,0x824865,0x9c668d,0xcb92af],
	[0x513627,0x875d43,0xcfae84,0xe1bd90], [0x373755,0x494879,0x6873aa,0x96aadc],
	[0x715653,0xc9b09c,0xfff4df,0xfffaec],
	[0x2b3e58,0x3c5c82,0x5882b0,0x94c2e4], [0x2c4846,0x3c6c64,0x5e9d89,0xa8d6b8],
	[0x6e5b52,0xc4b09c,0xf6ecdc,0xfffaf0], [0x6a4f58,0xb8969e,0xf4e4df,0xfff6f2],
]
const TRIMS := [
	[0x402932,0x6c3326,0x9d593a,0xd88f55], [0x41313b,0x70694e,0x96916d,0xb9b089],
	[0x5a181b,0x81272a,0xa23842,0xa24848], [0x4f4368,0xa59cbc,0xe0daea,0xfff9f1],
	[0x4b3840,0x756267,0x9c8681,0xc4aaa0],
	[0x5e4a44,0x9e948c,0xe6e0d6,0xfaf6ee], [0x3d5537,0x688c52,0x9ec46a,0xd8e89e],
	[0x564642,0x8e7c74,0xc2b0a4,0xe6d8cc], [0x584048,0x946a76,0xd09aa6,0xf2ccd4],
]
const BOTTOM_COLORS := [[], [0x432e3d,0x5e4152,0x985469,0xd08989], [0x392937,0x434059,0x59607a,0x8590ac], [0x392937,0x434059,0x59607a,0x8590ac]]
const HAT_COLORS := [
	[],
	[0x422a2d,0x6f423c,0x87574b,0xb77566],
	[0x36395d,0x9093b5,0xd6d2e5,0xfffaf4],
	[0x5a3e28,0xc88a34,0xf8d466,0xfff8d4],
	[0x5c2c3a,0xc85474,0xf48aa8,0xffe0ea],
	[0x2e3454,0x424e82,0x5c68a4,0x8a98d0],
	[0x542220,0xb83832,0xe25648,0xf88272],
]
const MOTIFS := [
	[],
	["..00...", ".0110..", "0112100", "0122211", ".012100", ".01010.", "..0.0.."],
	[".00...00.", "011000110", "012111210", "022101220", ".0020200.", "..02.20.."],
	[".....00.", "00..0110", "01100210", "0211020.", ".00120..", "...020..", "....0..."],
	["...0...", "..010..", "0011100", "0112220", ".01220.", ".02020.", ".00.00."],
]
const MOTIF_COLORS := [[], [0xbe7953,0xfff9db,0xffb846], [0x772e49,0xff9390,0xd04459],
	[0x3e5537,0xb6de61,0x6da44d], [0x9e5533,0xfff09e,0xffbb52]]
const FIN := ["....00.....", "...0220..00", "...02310020", "..012222210", ".012221110.", "012211000..", "0110.......", "00........."]
# 以四叶草 46px 原稿对齐身体和脚位。图案从衣领 y=28 开始，不含头和头饰。
# 0..3 外衫，4..7 下装，8..b 肤色，c..f 内衬。靴位以下 0..3 为鞋色。
const FRONT := [
	".......8b8baaaab8b8.......", "....008ab8bbbbbb8ba800....", "....01efdffddddfffde00....",
	"...0220dffffffffffd0220...", "...01220efffddfffd02210...", "..0221220dddddddd0221220..",
	".02221220abbbbbba02212220.", ".012212044444444440212210.", "81122120455455455402122118",
	"8b1102247474774747422011b8", ".880022465545545564220088.", "....001447757757744110....",
	".....008b44444444b800.....", ".......cfffc..cfffc.......", ".......01120..02120.......",
	".......02120..02120.......", ".......02220..02220.......", "........000....000........",
]
const DIAG := [
	".........a98aaaf8a....", "...021111a99bbbf8b1...", "...13231feeffddfffe1..",
	"..0222220affffffff11..", ".0323232311fffeff1121.", "02222211211ddeedd12120",
	"02a23132311bbbbb913030", "1111212221144444412010", "8ba1123238155555613098",
	"8bba12221876577574208.", ".7775032115545544510..", "..476466667657757754..",
	"...4444444444444444...", ".....8bb99a8.8b998....", ".....8fffc8..8ff8.....",
	".....011110..0112.....", ".....011220..01220....", "......00000..00000....",
]
# 侧身从脊背到胸口收窄，近侧袖子叠在腰上。保留侧向鞋尖和手掌的落点。
const SIDE := [
	".....088aa880....", "....032110df0....", "....0232210ff0...",
	"....0223210ff0...", "...0322210dff0...", "...02212101e0....",
	"...01111011d0....", "...08aa804444....", "...8bbb846664....",
	"....888456664....", ".....45666664....", ".....45555554....",
	"......444444.....", "......8aaa98.....", "......cfffc......",
	"......02220......", "......022110.....", "......000000.....",
]
# 鲸尾裙的侧面裙摆从腰线向外打开，尾鳍接在后腰。
const SIDE_DRESS := [
	".....088aa880....", "....0ff2211d0....", "....01221021d0...",
	"...012221021d0...", "...01222100dff0..", "...01111011dff0..",
	"...00fff011dff0..", "...08aa800121df0.", "..008bbb81221df0.",
	".0010888012211df0", "01100001122221df0", "012222222222210d0",
	".0447677677677440", "....008aaa98000..", "......cfffc......",
	"......02220......", "......022110.....", "......000000.....",
]
const BACK := [
	"........07777770........", "....0321221111221230....", "...032323323323323230...",
	"..03230122122122103230..", ".0323202332332332023230.", ".0032021221221221202300.",
	".0302032332332332302030.", "8b02022122122122122020b8", "8ba003220000000003300ab8",
	".88.0002332332323000.88.", "....4760000000000664....", "...476777677776777664...",
	"....4444477777744444....", ".....4aaa444444aaa4.....", "......8bbb8..8bbb8......",
	"......0fff0..0fff0......", "......02220..02220......", ".......000....000.......",
]
const SIT := [
	".......8aaaa8.......", "....121efaaef121....", "...1321cf66fc1231...",
	"..13231f7777f13231..", "..13321ff77ff12331..", "..123131f77f1313231.",
	".1332121ffff1212331.", ".1232311dddd1132321.", ".132323144441323231.",
	"..1323116666113231..", ".12121bb966abb12121.", "12325144466444152321",
	"131664baa44aab466131", "45564abbb88bbba46564", "4464acfffccfffca4744",
	"..444c222cc222c444..", ".....0122002220.....", "......000..000......",
]
const BODY := [FRONT, DIAG, SIDE, BACK, SIDE, DIAG, SIT]
# 空套装槽的单色内搭。躯干模板与外套分开，腿脚复用同朝向的靴位。
const BASIC_FRONT := [
	".......08bbaaaabb80.......", "......01221888812210......", ".....0222222222222220.....",
	"....022222222222222220....", "...02222122222222122220...", "...01111022222222011110...",
	"...8bba801222222108abb8...", "..8bbba801111111108abbb8..", "..8bba84444444444448abb8..",
	"..8bb8.456666666654.8bb8..", "...88..456665566654..88...", ".......455554455554.......",
	".......8bbb8..8bbb8.......",
]
const BASIC_DIAG := [
	".........08aaaa80.....", "......012218882210....", ".....02222222222210...",
	"....022222222222220...", "...02222212222222210..", "...01111102222222210..",
	"..08bbbb801222222108..", "..8bbbba80111111108b8.", "..8bba8444444444448ba8",
	"..8bb845666656666548a8", "...88.4566655666654.8.", "......4555544555554...",
	"......8bbb8..8bbb8....",
]
const BASIC_SIDE := [
	".....08aaaa80....", ".....01221880....", "....0222222210...",
	"....0222212220...", "...01222102220...", "...0111101220....",
	"....8baa80220....", "....8bbb80110....", "...8bbb844444....",
	"...8bb8456654....", "....884566654....", ".....45555554....",
	"......8bbbb8.....",
]
const BASIC_BACK := [
	".......0888888880.......", ".....01222222222210.....", "....0222222222222220....",
	"...022222222222222220...", "..02222122222222122220..", "..01111022222222011110..",
	"..8bba801222222108abb8..", ".8bbba801111111108abbb8.", ".8bba84444444444448abb8.",
	".8bb8.456666666654.8bb8.", "..88..456665566654..88..", "......455554455554......",
	"......8bbb8..8bbb8......", "......8bbb8..8bbb8......",
]
const BASIC_SIT := [
	"......08baab80......", "....012218812210....", "...02222222222220...",
	"..0222222222222220..", "..0222122222212220..", "..0111022222201110..",
	"..8bbb81222218bbb8..", "..8bbb81111118bbb8..", "...8bb84444448bb8...",
	"...48bb866668bb84...", "...458bb966abb854...", "...45655444465554...",
	"....48baa44aab84....", ".....8bbb88bbb8.....", ".....cfffccfffc.....",
	".....c222cc222c.....",
]
# 独立裙摆从腰线外扩。在短袖底装上替换短裤，前景的手臂保留。
const SKIRT := [
	["444444444444", "457767767764", "456657756654", "475675576574", "444444444444"],
	["44444444444", "45776776764", "45665775654", "47567557654", "44444444444"],
	["444444444", "457757674", "456657654", "475675674", "444444444"],
	["444444444444", "457767767764", "456657756654", "475675576574", "444444444444"],
]
const BASIC := [BASIC_FRONT, BASIC_DIAG, BASIC_SIDE, BASIC_BACK, BASIC_SIDE, BASIC_DIAG, BASIC_SIT]
const ORIGIN := [11, 14, 16, 12, 16, 14, 14]
const LINING := [Color("a8a8a8"), Color("cccccc"), Color("e7e7e4"), Color("f6f6f3")]
const SCARF := [".011111111110.", "01222222223220", "01233222222210", ".011122221110.", "...022110.....", "...032210.....", "...022210.....", "...012210.....", "...01010......"]
const SATCHEL := [".00000.", "0223320", "0113310", "0122210", ".00000."]
const SIDE_SATCHEL := [".000.", "02330", "01110", "02210", ".000."]


# 下装占用同一套姿态模板里的布料格，袖口、露出的手和膝盖始终在前景。
static func _skirt_row(row: String, pose: int, y: int) -> String:
	var view: int = [0, 1, 2, 3, 2, 1][pose]
	var start: int = [7, 7, 5, 6][view]
	var hem: String = SKIRT[view][y - 36]
	var flare := (y - 35) / 2
	for x in range(start - flare, start + hem.length() + flare):
		if y < 39 and row[x] in "89ab":
			continue
		var k := x - start
		if k == -flare or k == hem.length() + flare - 1 or y == 40:
			row[x] = "4"
		else:
			row[x] = hem[clampi(k, 1, hem.length() - 2)]
	return row


static func _body(image: Image, r: Dictionary, pose: int, c: Dictionary, bottom: bool) -> void:
	var pattern: Array = BODY[pose]
	var base: Array = BASIC[pose] if r.outfit in [4, 5, 6, 7] else []
	var fabric: Array = c.trim if r.outfit == 1 else c.fabric
	var lower: Array = c.bottom if bottom else (c.fabric if r.outfit in [5, 6] else c.trim)
	var pants: bool = r.bottom in [2, 3] if bottom else r.outfit in [0, 1, 4, 5, 6, 7]
	var boot_y := 42 if pose == 0 else 43
	var turn := absi(Head.TURN[pose])
	# 学院装与自制连衣裙自带裙摆。侧面用同一条腰线切换裤装和裙摆，袖口在裙褶前方。
	var skirt: bool = r.bottom == 1 or (r.bottom == 0 and r.outfit in [2, 8])
	var mid := 24 + turn * 2
	if r.outfit == 3 and turn == 2 and not r.bottom:
		pattern = SIDE_DRESS
	if not bottom and pose == 3:
		# 短发露出后颈，长发在合成时自然盖住它。
		Ink.stamp(image, ["022220", "033330", "033330", ".0000."], c.skin, 21, 25)
	if not bottom and r.outfit == 3:
		var right := turn == 0 and pose != 3
		if turn == 2:
			Ink.stamp(image, ["....00....00....", "...0220000220...", "...02322222110..", "..01232222222100", "0012222212222221", ".012221112222110", "..0011122211100.", "....000111000...", ".......000......"], c.fabric, 6, 35)
		else:
			Ink.stamp(image, FIN, c.fabric, 31 if right else 16, 35, 1 if right else -1)
	for i in pattern.size():
		var y := 28 + i
		var row: String = base[i] if i < base.size() else pattern[i]
		if skirt and (turn == 2 or not base.is_empty()) and pose != 6 and y >= 36 and y <= 40:
			row = _skirt_row(row, pose, y)
		for j in row.length():
			if row[j] == ".":
				continue
			var x: int = ORIGIN[pose] + j
			var mark := row[j].hex_to_int()
			var group := mark / 4
			var shade := mark % 4
			var hem := group == 1 and y >= 35
			if r.bottom == 3 and pose != 6 and y >= 41 and y < boot_y:
				hem = true
				shade = 0 if j == 0 or row[j-1] == "." or j+1 == row.length() or row[j+1] == "." else 2
			if bottom != (hem and r.bottom != 0):
				continue
			var color: Color
			if hem:
				if pants and shade != 0:
					shade = 1 if (turn != 2 and x in [23,24]) or y == 39 else 2
				color = lower[shade]
			elif group == 0:
				if y >= boot_y:
					color = c.boots[shade]
				else:
					if r.outfit in [1,2] and shade == 2 and (x + y / 3) % 4 == 1:
						shade = 3
					if r.outfit == 5 and shade >= 1 and (y % 3) == 0:
						color = c.trim[3]
					elif r.outfit == 6 and shade >= 1 and ((x + y) % 5) == 0:
						color = c.trim[3]
					else:
						if r.outfit in [4, 7] and shade == 3:
							shade = 2
						color = fabric[shade]
			elif group == 1:
				color = c.trim[shade]
			elif group == 2:
				color = c.skin[shade]
			else:
				color = LINING[shade]
			image.set_pixel(x, y, color)
	if not bottom:
		match r.outfit:
			0:
				if turn == 2:
					Ink.stamp(image, ["010...", ".020..", "..020.", "..020.", "...010"], c.trim, 24, 29)
				else:
					for n in 7:
						Ink.stamp(image, ["0210"], c.trim, 18 + turn + n, 29 + n)
			1:
				if turn == 2:
					Ink.stamp(image, ["..011111110.", ".01232222210", ".01222232210", "..011111110.", "........0210", "........0320", "........0220", "........0110"], c.fabric, 19, 28)
				else:
					Ink.stamp(image, SCARF.slice(0, 4) if pose == 3 else SCARF, c.fabric, 17 + turn, 28)
			3:
				if pose != 3 and turn != 2:
					Ink.stamp(image, ["01..10", "122221", "21..12", "..12.."], c.fabric, mid - 3, 30)
	if r.outfit == 0 and pose not in [3, 6]:
		# 斜挎包属于外套，在下装图层为它留出相同的轮廓。
		var tones: Array = [Color.TRANSPARENT, Color.TRANSPARENT, Color.TRANSPARENT, Color.TRANSPARENT] if bottom else c.fabric
		Ink.stamp(image, SIDE_SATCHEL if turn == 2 else SATCHEL, tones, 26 if turn == 2 else 25, 34)
	if Head.TURN[pose] < 0:
		image.flip_x()


# 帽檐沿发际线从左向右压低，侧面以朝向镜像。
const BERET := [
	".........0000000000...........", ".......00222222222200.........", ".....002222222222222200.......",
	"....02222222222222222220......", "...0222222111111122222220.....", "..022221000000000012222220....",
	".0222100..........001222220...", ".02220..............01222220..", "01220................0122220..",
	"0110..................0122210.", "010....................011110.", "00......................011110",
	"........................011110", ".........................01110", ".........................01110", "..........................010.",
]


# 节庆发箍星芒/暖心挂件、跨年星辰丝绸礼帽与祥瑞醒狮头饰 (严守零纯黑暖墨色板)
const BOPPER_STAR := [
	"..0..",
	".020.",
	"02320",
	".010.",
	"0.0.0",
]
const BOPPER_HEART := [
	".0.0.",
	"02320",
	"02210",
	".010.",
	"..0..",
]
const NYE_TOP_FRONT := [
	"....000000000000....",
	"...02233222222110...",
	"...02232222222110...",
	"...02222245222110...",
	"...02222455422110...",
	"...02222245222110...",
	"...04444555544440...",
	".000112222222211000.",
	"01122222222222222110",
	".000000000000000000.",
]
const NYE_TOP_BACK := [
	"....000000000000....",
	"...02222222221110...",
	"...02222222221110...",
	"...02222222221110...",
	"...02222222221110...",
	"...02222222221110...",
	"...04444555544440...",
	".000112222222211000.",
	"01122222222222222110",
	".000000000000000000.",
]
const NYE_TOP_SIDE := [
	"....0000000000...",
	"...022332222110..",
	"...022322222110..",
	"...022222245110..",
	"...022222455410..",
	"...022222245110..",
	"...044445554440..",
	".000112222211000.",
	"01122222222222110",
	".000000000000000.",
]
const LION_HOOD_FRONT := [
	".........00000000.........",
	".....00.0677777760.00.....",
	"....045002333333200540....",
	"...04554222222222245540...",
	"...04522244422444222540...",
	"..0222224585445854222220..",
	"..0222224585225854222220..",
	".022122224449944422221220.",
	".045422222299992222224540.",
	"04555444444444444444455540",
	"04554000000000000000045540",
	"04540................04540",
	".0440................0440.",
	"..00..................00..",
]
const LION_HOOD_BACK := [
	".........00000000.........",
	".....00.0677777760.00.....",
	"....045002333333200540....",
	"...04554222222222245540...",
	"...04522222267222222540...",
	"..0222222226776222222220..",
	"..0221222222662222221220..",
	".022112222222222222211220.",
	".045411222222222222114540.",
	"04555444444444444444455540",
	".045545545545545545545540.",
	"..0044444444444444444400..",
	"....000000000000000000....",
]
const LION_HOOD_SIDE := [
	".......0000000........",
	".....0067777760.......",
	"...0450223333220......",
	"..045542222222220.....",
	"..0452222222444220....",
	".02222222224585420....",
	".022122222245854220...",
	".022112222224449920...",
	".045412222222229940...",
	"04555444444444444540..",
	"0455440000000000000...",
	"04540.................",
	".0440.................",
	"..00..................",
]


static func _draw_bopper_hat(image: Image, star_mode: bool, pose: int, colors: Array) -> void:
	var turn: int = Head.TURN[pose]
	var band_cols := [Color("#422A2D"), Color("#6C5044"), Color("#A89886")]
	var motif := BOPPER_STAR if star_mode else BOPPER_HEART
	if absi(turn) == 2:
		# 侧面弧形发箍 + 双弹簧发光挂件
		Ink.stamp(image, [
			"......000.",
			".....0110.",
			"....0110..",
			"...0110...",
			"..0110....",
			".0110.....",
			"0110......",
			"010.......",
			".0........",
		], band_cols, 18, 4)
		Ink.stamp(image, ["2.", ".2", ".2"], band_cols, 22, 3)
		Ink.stamp(image, ["2", "2"], band_cols, 18, 4)
		Ink.stamp(image, motif, colors, 20, 0)
		Ink.stamp(image, motif, colors, 15, 1)
		if turn < 0:
			image.flip_x()
		return
	var shift := absi(turn)
	for i in range(-11, 12):
		var by := 4 + maxi(0, absi(i) - 5) * maxi(0, absi(i) - 5) / 7
		Ink.stamp(image, ["0", "1", "0"], band_cols, 24 + shift + i, by)
	# 双弹簧支架与发光头饰
	Ink.stamp(image, ["2..", ".2.", "..2"], band_cols, 16 + shift, 3)
	Ink.stamp(image, ["..2", ".2.", "2.."], band_cols, 29 + shift, 3)
	Ink.stamp(image, motif, colors, 13 + shift, 0)
	Ink.stamp(image, motif, colors, 30 + shift, 0)
	if turn < 0:
		image.flip_x()


static func _hat(image: Image, style: int, pose: int, colors: Array) -> void:
	var turn: int = Head.TURN[pose]
	if style == 1:
		Ink.stamp(image, BERET, colors, 10 - absi(turn), 0)
		if turn < 0:
			image.flip_x()
	elif style == 2:
		if absi(turn) == 2:
			# 侧面只看见近侧的发带，从发顶斜向耳后。
			Ink.stamp(image, ["........00000", ".......033320", "......0323320", ".....0332210.", "....0332200..", "...032320....", "..032320.....", ".033220......", ".03210.......", "03210........", "03210........", "0210.........", ".00.........."], colors, 18, 2)
			Ink.stamp(image, [".000.", "03230", "02320", "03230", ".000."], colors, 17, 12)
			if turn < 0:
				image.flip_x()
		else:
			for i in range(-14, 15):
				var y := 3 + maxi(0, absi(i) - 6) * maxi(0, absi(i) - 6) / 9
				Ink.stamp(image, ["0", "3", "2" if i % 3 == 0 else "3", "1", "0"], colors, 24 + i, y)
			for x in [10, 38]:
				Ink.stamp(image, [".000.", "03230", "02320", "03230", ".000."], colors, x - 2, 10)
	elif style == 3 or style == 4:
		_draw_bopper_hat(image, style == 3, pose, colors)
	elif style == 5:
		var top_pal: Array = colors + [Color("#C88E28"), Color("#FFF2B0")]
		if absi(turn) == 2:
			Ink.stamp(image, NYE_TOP_SIDE, top_pal, 16, 0)
		elif pose == 3:
			Ink.stamp(image, NYE_TOP_BACK, top_pal, 14, 0)
		else:
			Ink.stamp(image, NYE_TOP_FRONT, top_pal, 14 + absi(turn), 0)
		if turn < 0:
			image.flip_x()
	elif style == 6:
		# 0..3 主色阶(醒狮红或染色), 4 暖白毛边暗部, 5 暖白毛边亮部, 6 金色头冠暗部, 7 金色高光, 8 暖深墨眼瞳, 9 翠绿鼻球
		var lion_pal: Array = colors + [
			Color("#D8C8AE"), Color("#FAF0DC"),
			Color("#C88E28"), Color("#F8D466"),
			Color("#3A2426"), Color("#60B276"),
		]
		if absi(turn) == 2:
			Ink.stamp(image, LION_HOOD_SIDE, lion_pal, 13, 0)
		elif pose == 3:
			Ink.stamp(image, LION_HOOD_BACK, lion_pal, 11, 0)
		else:
			Ink.stamp(image, LION_HOOD_FRONT, lion_pal, 11 + absi(turn), 0)
		if turn < 0:
			image.flip_x()


static func render(part: String, r: Dictionary, pose: int, c: Dictionary) -> Image:
	var image := Ink.canvas()
	match part:
		"outfit", "bottom": _body(image, r, pose, c, part == "bottom")
		"hat": _hat(image, r.hat, pose, c.hat)
		"clip":
			if pose not in [4, 5]:
				var tones := []
				for hex in MOTIF_COLORS[r.clip]:
					tones.append(Color.hex((hex << 8) | 255))
				if r.clip_color:
					tones = [c.clip[0], c.clip[3], c.clip[2]]
				Ink.stamp(image, MOTIFS[r.clip], tones, [10,14,19,31,0,0,10][pose], 10)
		"glasses":
			if pose != 3:
				var pins := Head.eye_pins(r, pose)
				var frames := [Color("613e46"), Color("ac7765"), Color("ffdbb8")]
				for p in pins:
					Ink.stamp(image, ["..000..", ".2...0.", "1.....0", "0.....0", "0.....1", ".1...1.", "..111.."], frames, p.x - 3, p.y - 3)
				if pins.size() == 2:
					image.fill_rect(Rect2i(pins[0].x+3, pins[0].y, pins[1].x-pins[0].x-5, 1), frames[0])
				else:
					var direction := -1 if pose == 2 else 1
					Ink.stamp(image, ["0001"], frames, pins[0].x + 3 * direction, pins[0].y-1, direction)
	return image
