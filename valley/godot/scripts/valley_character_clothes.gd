extends RefCounted
## 衣物、下装、帽饰和眼镜各自生成透明图层，并与分体四肢 (ValleyCharacterLimbs) 协同工作。
## 物理层级：分体腿脚/鞋履 -> 下装(裙子/短裤/长裤) -> 上装内搭与开衫外套(外套门襟/背摆/围巾/挎包压住下装) -> 头部(帽饰颅顶自动收发) -> 前景手臂。
## 同时内置动森式 PRO Design 全角度 360° 连续柱面 UV 图案与衣褶明暗投影器 (project_ugc_surface)。

const Ink = preload("res://scripts/valley_character_ink.gd")
const Head = preload("res://scripts/valley_character_head.gd")
const Limbs = preload("res://scripts/valley_character_limbs.gd")
const NBGarments = preload("res://scripts/valley_character_nb_garments.gd")

const RIG := [
	Vector3i(18, 25, 41), # 0: front
	Vector3i(20, 24, 41), # 1: diag (近腿 20..24, 远腿 25..28 紧凑对齐 [20..28] 骨盆!)
	Vector3i(21, 24, 41), # 2: side (Nano Banana 双靴错位 8px 稳固基底 x=21..28)
	Vector3i(18, 25, 42), # 3: back
	Vector3i(19, 22, 41), # 4: side_left (镜像双靴基底 x=19..26)
	Vector3i(19, 23, 41), # 5: diag_left (镜像斜侧双靴 x=19..27)
]

const FABRICS := [
	[0x442b30, 0x644327, 0x8b6a3b, 0xb79050], [0x4f303b, 0x824865, 0x9c668d, 0xcb92af],
	[0x513627, 0x875d43, 0xcfae84, 0xe1bd90], [0x373755, 0x494879, 0x6873aa, 0x96aadc],
	[0x715653, 0xc9b09c, 0xfff4df, 0xfffaec],
	[0x2b3e58, 0x3c5c82, 0x5882b0, 0x94c2e4], [0x2c4846, 0x3c6c64, 0x5e9d89, 0xa8d6b8],
	[0x6e5b52, 0xc4b09c, 0xf6ecdc, 0xfffaf0], [0x6a4f58, 0xb8969e, 0xf4e4df, 0xfff6f2],
	[0x584642, 0x9e8476, 0xe6d4c4, 0xfaf0e6], # 9: canvas_coat (织纹卫衣)
	[0x2e2648, 0x3c3868, 0x525694, 0x7a84c8], # 10: dress_starcat (星夜猫偶裙 - 星夜靛蓝)
	[0x4a2e28, 0x9e5030, 0xd87a44, 0xf4a86e], # 11: dress_scholar (暖杏束腰裙 - 暖橘琥珀)
	[0x483e5c, 0xa8a0c4, 0xe4e0f4, 0xfaf8ff], # 12: dress_dragon (银翼白龙裙 - 霜月银白)
	[0x2c2a4e, 0x3c3e72, 0x545a9a, 0x7c86cc], # 13: dress_lady (星盘千金裙 - 皇家午夜蓝)
	[0x262434, 0x38384e, 0x4e506a, 0x6e7290], # 14: dress_maid (夜狐女仆裙 - 墨夜灰蓝)
	[0x2b3550, 0x3d5582, 0x567ab4, 0x8bb4e6], # 15: tee_stripe (条纹短衫 - 海魂靛蓝)
	[0x32423a, 0x4a6b5b, 0x6d967f, 0x9ec4ad], # 16: hoodie_casual (连帽卫衣 - 鼠尾草青)
	[0x4a3228, 0x82563c, 0xb88258, 0xe0ad7e], # 17: vest_shirt (针织背心 - 焦糖驼棕)
	[0x523032, 0x9c4e4a, 0xd4766a, 0xf4a696], # 18: dress_sundress (棉麻短裙 - 暖杏珊瑚)
	[0x513627, 0x875d43, 0xcfae84, 0xe1bd90], # 19: coat_clover (四叶草开衫 - 暖米格纹)
	[0x283054, 0x384a7c, 0x4f6ea8, 0x7ea6dc], # 20: dress_whale_maid (蓝鲸女仆裙 - 深海海军蓝)
	[0x442b30, 0x644327, 0x8b6a3b, 0xb79050], # 21: coat_asya (旅人围巾衫 - 橄榄猎装)
	[0x4f303b, 0x7e4e6c, 0x9c668d, 0xcb92af], # 22: coat_marina (紫巾格风衣 - 烟紫围巾)
	[0x56463e, 0xa89484, 0xd8c8b6, 0xf2e8dc], # 23: top_long_tee (长袖圆领衫)
	[0x28385c, 0x384e78, 0xf6f4ee, 0xfffcf6], # 24: top_sailor (水手学院衫)
	[0x5c4a46, 0xc8b2a8, 0xfbf8f2, 0xfffdf9], # 25: top_puff_blouse (泡泡袖衬衫)
	[0x5a4430, 0x9a7856, 0xc5a57f, 0xe4cca8], # 26: top_trench (宽松风衣)
	[0x344a6c, 0x567aa6, 0x7ca0c9, 0xb0d0f0], # 27: top_halter (挂脖露肩衫)
	[0x292d3e, 0x7b94d8, 0xf7f9fd, 0xfcfdff], # 28: dress_silver_rose (霜蔷旗袍裙)
	[0x6e4e34, 0xab8d6c, 0xd4b896, 0xe6cfb0], # 29: top_poncho (旅人斗篷披肩)
	[0x2a3b56, 0x375073, 0x4e6d96, 0x6a8ab5], # 30: dress_overalls (工装背带长裤)
	[0x6b2830, 0xa83e48, 0xebe1d1, 0xf8f2e6], # 31: top_scarf_knit (暖绒围巾毛衣)
	[0x1e2846, 0x253459, 0x364a78, 0x4f679c], # 32: top_haori (敞襟和风羽织)
	[0x324531, 0x415940, 0x5c7a5b, 0x769674], # 33: top_apron_shirt (工匠围裙衬衫)
	[0x2e3b2c, 0x3b4b38, 0x546850, 0x6f856a], # 34: top_cropped_jacket (短款露腰夹克)
	[0x864c5a, 0xc78898, 0xe8b2be, 0xf7cfd8], # 35: top_off_shoulder (一字露肩荷叶衫)
	[0x3a3758, 0x4f4b73, 0x6d6896, 0x8b86b5], # 36: top_asymmetric (斜肩单袖披衫)
]
const TRIMS := [
	[0x402932, 0x6c3326, 0x9d593a, 0xd88f55], [0x41313b, 0x70694e, 0x96916d, 0xb9b089],
	[0x5a181b, 0x81272a, 0xa23842, 0xa24848], [0x4f4368, 0xa59cbc, 0xe0daea, 0xfff9f1],
	[0x4b3840, 0x756267, 0x9c8681, 0xc4aaa0],
	[0x5e4a44, 0x9e948c, 0xe6e0d6, 0xfaf6ee], [0x3d5537, 0x688c52, 0x9ec46a, 0xd8e89e],
	[0x564642, 0x8e7c74, 0xc2b0a4, 0xe6d8cc], [0x584048, 0x946a76, 0xd09aa6, 0xf2ccd4],
	[0x4c3c38, 0x826c60, 0xbaa496, 0xe4d4c8], # 9: canvas_coat
	[0x483c5e, 0xb0a6c8, 0xe8e4f6, 0xfcfaff], # 10: dress_starcat (珍珠荷叶白裙)
	[0x4e3830, 0xc4aa90, 0xf0e0c8, 0xfff6e8], # 11: dress_scholar (奶油衬衣与裙褶)
	[0x4e4468, 0x948ab8, 0xc8c0e8, 0xf0ecff], # 12: dress_dragon (冰晶淡紫龙翼/纱褶)
	[0x524036, 0xc49c64, 0xead4aa, 0xfff6e2], # 13: dress_lady (香槟奶油金边内裙)
	[0x3c384c, 0xb4b4c8, 0xe6e8f4, 0xfcfdff], # 14: dress_maid (纯白荷叶女仆围裙)
	[0x5c4b46, 0xb8aca0, 0xf2ece0, 0xfffcf4], # 15: tee_stripe (海魂米白条纹)
	[0x4e403c, 0x9c8c80, 0xdcd0c2, 0xf8f2e8], # 16: hoodie_casual (燕麦抽绳罗纹)
	[0x4c4248, 0xa49ca6, 0xe8e6ec, 0xfcfcff], # 17: vest_shirt (牛津白衬衫内搭)
	[0x524440, 0xa8988e, 0xeee4d8, 0xfffaf2], # 18: dress_sundress (棉麻米白内衬短袖)
	[0x5a181b, 0x81272a, 0xa23842, 0xc65458], # 19: coat_clover (四叶草百褶红裙与领结)
	[0x3c445c, 0xb4bed4, 0xe8eef8, 0xfcfdff], # 20: dress_whale_maid (纯白荷叶女仆围裙)
	[0x4a2c24, 0x8e4c30, 0xc47244, 0xeba26c], # 21: coat_asya (赤陶围巾条纹与棕皮挎包)
	[0x41313b, 0x6e7252, 0x969870, 0xbcbe94], # 22: coat_marina (鼠尾草绿格纹风衣)
	[0x52423a, 0x948070, 0xc2ae98, 0xe4d4c0], # 23: top_long_tee
	[0x283454, 0x344a75, 0x4a669a, 0xc44756], # 24: top_sailor
	[0x583a44, 0xa45e6c, 0xcf7987, 0xf2b2bc], # 25: top_puff_blouse
	[0x4e3c2c, 0x8a6c4e, 0xab8963, 0xd4b894], # 26: top_trench
	[0x2c4060, 0x466894, 0x5d82ae, 0x92b8e0], # 27: top_halter
	[0x212536, 0x5a70b4, 0x8c9ece, 0xc2d0f6], # 28: dress_silver_rose
	[0x663026, 0xa84d3c, 0xcf6a52, 0xf7f0e2], # 29: top_poncho
	[0x7a6034, 0xb8964e, 0xe5bd66, 0xf5efe2], # 30: dress_overalls
	[0x561e24, 0x75262e, 0xa83e48, 0xe8c488], # 31: top_scarf_knit
	[0x6b5428, 0xb09044, 0xe2c070, 0xf4efe6], # 32: top_haori
	[0x4e3020, 0x7a4c32, 0xa8704e, 0xf6f1e6], # 33: top_apron_shirt
	[0x544a38, 0x9e9078, 0xf0e6d2, 0xe6c26e], # 34: top_cropped_jacket
	[0x6e3646, 0xa44e62, 0xc46278, 0xfbf5f0], # 35: top_off_shoulder
	[0x585b74, 0x9aa0be, 0xd4d8ec, 0xe2c47c], # 36: top_asymmetric
]
const BOTTOM_COLORS := [
	[],
	[0x432e3d, 0x5e4152, 0x985469, 0xd08989],
	[0x392937, 0x434059, 0x59607a, 0x8590ac],
	[0x392937, 0x434059, 0x59607a, 0x8590ac],
	[0x3a4854, 0x546c7c, 0x728fa0, 0xa4c0d0], # 4: skirt_midi
	[0x5c3e48, 0xb87c8a, 0xe8b4c0, 0xffe4ea], # 5: skirt_cake
	[0x3c404e, 0x5a6070, 0x7c8294, 0xa8b0c2], # 6: pants_wide
	[0x484452, 0x9894a6, 0xe4e0ea, 0xfaf8fc], # 7: skirt_floor
	[0x1e2644, 0x283358, 0x3b4c80, 0xf8faff], # 8: skirt_whale_maid
	[0x212536, 0x2d3144, 0x8c9ece, 0xf7f9fd], # 9: skirt_silver_rose
	[0x2e2648, 0x3c3868, 0x525694, 0xe8e4f6], # 10: skirt_starcat
	[0x4a2e28, 0x9e5030, 0xd87a44, 0xf0e0c8], # 11: skirt_scholar
	[0x483e5c, 0xa8a0c4, 0xe4e0f4, 0xfaf8ff], # 12: skirt_dragon
	[0x2c2a4e, 0x3c3e72, 0x545a9a, 0xead4aa], # 13: skirt_lady
	[0x262434, 0x38384e, 0x4e506a, 0xe6e8f4], # 14: skirt_maid
	[0x323d2c, 0x44523c, 0x5e6e54, 0x788a6c], # 15: pants_cargo
	[0x263850, 0x344d6e, 0x4c6b94, 0x6a8ab5], # 16: pants_flare
	[0x6e3444, 0xa65a38, 0xcf7e56, 0xfbf5ec], # 17: pants_pumpkin
	[0x232a3c, 0x333e54, 0x485570, 0x8092b4], # 18: pants_skort
	[0x1e3c44, 0x284e57, 0x3c6e78, 0x558c96], # 19: skirt_mermaid
	[0x4c1a28, 0x6e2537, 0x9c3c52, 0xf5ede4], # 20: skirt_highlow
]
const HAT_COLORS := [
	[],
	[0x422a2d, 0x6f423c, 0x87574b, 0xb77566],
	[0x36395d, 0x9093b5, 0xd6d2e5, 0xfffaf4],
	[0x5a3e28, 0xc88a34, 0xf8d466, 0xfff8d4],
	[0x5c2c3a, 0xc85474, 0xf48aa8, 0xffe0ea],
	[0x2e3454, 0x424e82, 0x5c68a4, 0x8a98d0],
	[0x542220, 0xb83832, 0xe25648, 0xf88272],
	[0x564642, 0x9c8878, 0xe8dec8, 0xfffaf0], # 7: canvas_cap (织纹便帽)
	[0x363464, 0x4c62a8, 0x6c8ce0, 0xa4c2ff], # 8: hat_starcat (星芒猫耳箍)
	[0x4e2e26, 0xb86228, 0xee9638, 0xffcc68], # 9: hat_sunflower_bow (暖阳花结饰)
	[0x524658, 0x9c8e9c, 0xd8cece, 0xf6f0ee], # 10: hat_dragon_horns (霜月龙角饰)
	[0x2c2a4e, 0x3e4074, 0x585ea2, 0x8892d6], # 11: hat_lady_bonnet (星盘斜礼帽)
	[0x262434, 0x3a3a52, 0x525470, 0x787c9c], # 12: hat_maid_mask (眠狐女仆箍)
	[0x2a3048, 0x3e527e, 0x5c78ad, 0x8eaee0], # 13: cap_casual (日常鸭舌便帽)
	[0x4e282c, 0x8e3c42, 0xc4585c, 0xec8886], # 14: hat_straw (草编遮阳圆帽缎带)
	[0x2c3c68, 0x4672b8, 0x66a4ec, 0xa8dcff], # 15: hat_whale_maid (蓝鲸女仆蕾丝发箍)
	[0x58362a, 0xba7044, 0xf29f67, 0xffcc9e], # 16: hat_cat_basic (基础猫耳)
	[0x522a2a, 0x9a4240, 0xc75b58, 0xec928e], # 17: hat_beanie (针织毛线帽)
	[0x28243c, 0x363250, 0x494369, 0x766ea0], # 18: hat_wizard (巫师尖顶帽)
	[0x2c3044, 0x5a70b4, 0x7b94d8, 0xf3bed0], # 19: hat_silver_rose (霜蔷发花)
	[0x3b5c49, 0x9c8868, 0xe8dac2, 0xf2e6d2], # 20: hat_bucket (垂檐渔夫帽)
	[0x3d4054, 0xb45242, 0xd86854, 0xf4efe6], # 21: hat_headphones (头戴大耳机)
	[0x4c2d1e, 0x7c4b32, 0xe5be64, 0x86c2e4], # 22: hat_aviator (飞行员护目帽)
	[0x5c4b58, 0xc8a8b2, 0xf6f1eb, 0xf4b8c8], # 23: hat_bunny_floppy (垂耳兔耳箍)
	[0x3b4e74, 0x9c7842, 0xd8b874, 0xe4c684], # 24: hat_bamboo_cone (竹编圆锥斗笠)
	[0x6e2434, 0x8c3044, 0xe6ba4e, 0xf2cc64], # 25: hat_crown (迷你小皇冠)
]
const MOTIFS := [
	[],
	["..00...", ".0110..", "0112100", "0122211", ".012100", ".01010.", "..0.0.."],
	[".00...00.", "011000110", "012111210", "022101220", ".0020200.", "..02.20.."],
	[".....00.", "00..0110", "01100210", "0211020.", ".00120..", "...020..", "....0..."],
	["...0...", "..010..", "0011100", "0112220", ".01220.", ".02020.", ".00.00."],
	["12.21", "21012", ".000.", "21022", "12.20"],
]
const MOTIF_COLORS := [
	[],
	[0xbe7953, 0xfff9db, 0xffb846],
	[0x772e49, 0xff9390, 0xd04459],
	[0x3e5537, 0xb6de61, 0x6da44d],
	[0x9e5533, 0xfff09e, 0xffbb52],
	[0x2d6832, 0xa4f476, 0x52bd4a],
]
const FIN := ["....00.....", "...0220..00", "...02310020", "..012222210", ".012221110.", "012211000..", "0110.......", "00........."]

# ==============================================================================
# 无臂无靴躯干模板（y=28 起；手臂与靴子由 ValleyCharacterLimbs 独立合成，不再烤死进躯干!）
# 0..3 外套/外衫主布料，4..7 下装布料，8..b 肤色(锁骨/大腿)，c..f 内搭白衬衫领。
# ==============================================================================
const FRONT_CORE := [
	".......8b8baaaab8b8.......",
	"....008ab8bbbbbb8ba800....",
	"....01efdffddddfffde00....",
	".....020dffffffffffd020.....",
	".....0220efffddfffd0220.....",
	".....01220dddddddd02210.....",
	".....01220abbbbbba02210.....",
	".....012044444444440210.....",
	".....012045545545540210.....",
	".....022474747747474220.....",
	".....022465545545564220.....",
	"....001447757757744110....",
	".....008b44444444b800.....",
]

# 3/4 斜侧面饱满 Q 版 A 字钟形开衫躯干（对标原版麦麦 clover_diag：8px 领口 -> 11px 窄肩 -> 13~14px 柔和 A 字开衫门襟包裹内搭与下装，彻底告别火柴棍瘦干与上胸凸块！）
const DIAG_CORE := [
	"......08aaaa80......",
	".....01a9bbb910.....",
	".....020effdde10....",
	"....0220dfffffd20...",
	"....0220dfffffd20...",
	"....0120eddddde10...",
	"....01214444444210..",
	"....01215665665210..",
	"....02214576765220..",
	"....01104654565110..",
	".....000457675540...",
	"......4445545554....",
	"......4444.4444.....",
]

# 80° 萌系伪正侧 Q 版 A 字梨形开衫躯干（对标原版麦麦 clover_side：上胸平整不外鼓，下摆柔顺舒展至 13px A 字钟形，与错位双靴 [21..28] 共落同一铅锤中轴！）
const SIDE_CORE := [
	".....08aaa80.....",
	"....01210df0.....",
	"....02310dff0....",
	"...012310dff0....",
	"...0122210dff0...",
	"...01222101ef0...",
	"...01222101df0...",
	"..0122221444440..",
	"..0122221566654..",
	"..0112210566654..",
	"..0001104566664..",
	"...444555666554..",
	".....44444444....",
]

const SIDE_DRESS_CORE := [
	".....088aa880....",
	"....0ff2211d0....",
	"....01221021d0...",
	"...012221021d0...",
	"...01222100dff0..",
	"...01122101dff0..",
	"...00fff101dff0..",
	"...0122101221df0.",
	"..00122212221df0.",
	".0011222222211df0",
	"01100011222221df0",
	"012222222222210d0",
	".0447677677677440",
]

const BACK_CORE := [
	"........07777770........",
	"....0321221111221230....",
	"...032323323323323230...",
	".....30122122122103.....",
	".....20233233233202.....",
	".....02122122122120.....",
	".....03233233233230.....",
	".....22122122122122.....",
	".....32200000000033.....",
	"....0002332332323000....",
	"....4760000000000664....",
	"...476777677776777664...",
	"....4444477777744444....",
	".....4aaa444444aaa4.....",
]

# 坐姿保留膝上手臂，仅将 y=44..45 鞋底拆给 Limbs.render_shoes_layer(..., pose=6) 以支持 6 款鞋履换装!
const SIT_CORE := [
	".......8aaaa8.......",
	"....121efaaef121....",
	"...1321cf66fc1231...",
	"..13231f7777f13231..",
	"..13321ff77ff12331..",
	"..123131f77f1313231.",
	".1332121ffff1212331.",
	".1232311dddd1132321.",
	".132323144441323231.",
	"..1323116666113231..",
	".12121bb966abb12121.",
	"12325144466444152321",
	"131664baa44aab466131",
	"45564abbb88bbba46564",
	"4464acfffccfffca4744",
	"..444c222cc222c444..",
]

const BODY := [FRONT_CORE, DIAG_CORE, SIDE_CORE, BACK_CORE, SIDE_CORE, DIAG_CORE, SIT_CORE]

# 短袖打底衫 / 潜水服 / 自制织纹短衫 / 自制织纹连衣裙 无臂无靴核心躯干（自然微松 Q 版 12 -> 11 -> 10px 渐缩体态，消除掐腰断层与侧面火柴棍！）
const BASIC_FRONT_CORE := [
	".......08bbaaaabb80.......",
	"......01221888812210......",
	".....0222222222222220.....",
	".......022222222220.......",
	".......022222222220.......",
	".......022222222220.......",
	".......012222222210.......",
	".......011111111110.......",
	".......445666666544.......",
	".......456666666654.......",
	".......456665566654.......",
	"........4555445554........",
	".......8bbb8..8bbb8.......",
]

const BASIC_DIAG_CORE := [
	"......08aaaa80......",
	".....0122888210.....",
	".....0122222210.....",
	".....02222222210....",
	".....02222222210....",
	".....02222222210....",
	".....01222222110....",
	".....01111111110....",
	".....44566566544....",
	".....45666556654....",
	".....45665545654....",
	"......4555445554....",
	"......8bbb88bbb8....",
]

const BASIC_SIDE_CORE := [
	".....08aaa80.....",
	"....012288110....",
	"....012222210....",
	"....022222220....",
	"....0122222210...",
	"....0122222210...",
	"....0122222210...",
	"...01111111110...",
	"...44566666544...",
	"...45666666654...",
	"...45666666654...",
	"....445555544....",
	".....8bbbbbb8....",
]

const BASIC_BACK_CORE := [
	".......0888888880.......",
	".....01222222222210.....",
	"....0222222222222220....",
	"......222222222222......",
	".......2222222222.......",
	".......0222222220.......",
	".......0122222210.......",
	".......0111111110.......",
	"......444444444444......",
	"......456666666654......",
	"......456665566654......",
	"......455554455554......",
	"......8bbb8..8bbb8......",
	"......8bbb8..8bbb8......",
]

const BASIC_SIT_CORE := [
	"......08baab80......",
	"....012218812210....",
	"...02222222222220...",
	"..0222222222222220..",
	"..0222122222212220..",
	"..0111022222201110..",
	"..8bbb81222218bbb8..",
	"..8bbb81111118bbb8..",
	"...8bb84444448bb8...",
	"...48bb866668bb84...",
	"...458bb966abb854...",
	"...45655444465554...",
	"....48baa44aab84....",
	".....8bbb88bbb8.....",
	".....cfffccfffc.....",
	".....c222cc222c.....",
]

const SKIRT := [
	["444444444444", "457767767764", "456657756654", "475675576574", "444444444444"],
	["44444444444", "45776776774", "45665775664", "47567557654", "44444444444"],
	["4444444444", "4576776764", "4565765654", "4757567574", "4444444444"],
	["444444444444", "457767767764", "456657756654", "475675576574", "444444444444"],
]

const BASIC := [BASIC_FRONT_CORE, BASIC_DIAG_CORE, BASIC_SIDE_CORE, BASIC_BACK_CORE, BASIC_SIDE_CORE, BASIC_DIAG_CORE, BASIC_SIT_CORE]
const ORIGIN := [11, 14, 16, 12, 16, 14, 14]
const LINING := [Color("a8a8a8"), Color("cccccc"), Color("e7e7e4"), Color("f6f6f3")]
const DARK_LINING := [Color("26222c"), Color("34303e"), Color("444052"), Color("565266")]
const SCARF := [".011111111110.", "01222222223220", "01233222222210", ".011122221110.", "...022110.....", "...032210.....", "...022210.....", "...012210.....", "...01010......"]
const SATCHEL := [".00000.", "0223320", "0113310", "0122210", ".00000."]
const SIDE_SATCHEL := [".000.", "02330", "01110", "02210", ".000."]

const OUT_IDS := [
	"coat_post", "coat_check", "coat_school", "dress_whale", "base_daily",
	"wetsuit_stripe", "wetsuit_leaf", "canvas_tee", "canvas_dress", "canvas_coat",
		"dress_starcat", "dress_scholar", "dress_dragon", "dress_lady", "dress_maid",
		"tee_stripe", "hoodie_casual", "vest_shirt", "dress_sundress",
		"coat_clover", "dress_whale_maid", "coat_asya", "coat_marina",
]
const HAT_IDS := [
	"", "beret_clover", "band_lace", "bopper_star", "bopper_heart",
	"nye_silk_top", "lion_dance_hood", "canvas_cap",
	"hat_starcat", "hat_sunflower_bow", "hat_dragon_horns", "hat_lady_bonnet", "hat_maid_mask",
	"cap_casual", "hat_straw", "hat_whale_maid",
]


static func _skirt_row(row: String, pose: int, y: int, preserve_outer_coat: bool) -> String:
	## 独立 A 字百褶裙摆：
	## 若上装为开衫外套 (preserve_outer_coat=true)，绝不覆盖外套门襟与背摆像素 ('0'..'3')，确保外套永远压在裙子之上!
	var view: int = [0, 1, 2, 3, 2, 1][pose]
	var start: int = [7, 5, 4, 6][view]
	var hem: String = SKIRT[view][y - 36]
	var flare := (y - 35) / 2
	for x in range(maxi(0, start - flare), mini(row.length(), start + hem.length() + flare)):
		if y < 39 and row[x] in "89ab":
			continue
		if preserve_outer_coat and row[x] in "0123":
			continue
		var k := x - start
		if k == -flare or k == hem.length() + flare - 1 or y == 40:
			row[x] = "4"
		else:
			row[x] = hem[clampi(k, 1, hem.length() - 2)]
	return row


static func render_torso_core(r: Dictionary, pose: int, c: Dictionary, bottom: bool) -> Image:
	## 仅渲染无臂无腿的躯干或下装图层（供静态合成与 12 相位分体步态共同复用）。
	var image := Ink.canvas()
	var outfit := int(r.get("outfit", 4))
	var bot_idx := int(r.get("bottom", 0))
	var pattern: Array = BODY[pose]
	# 10..12, 14 为一体式定制连衣裙基底，13 (星盘千金裙) 复用开衫斗篷 BODY 外披压在内衬长裙之上!
	var is_basic_base := outfit in [4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 15, 16, 17, 18]
	var base: Array = BASIC[pose] if is_basic_base else []
	var fabric: Array = c.trim if outfit in [1, 11, 22] else c.fabric
	var lower_dark := [Color("24222c"), Color("322e3c"), Color("423e4e"), Color("585466")]
	var lower: Array = c.bottom if bottom else (lower_dark if outfit in [21, 22] else (c.fabric if outfit in [5, 6, 8, 11, 12, 14, 18, 20] else c.trim))
	var pants: bool = bot_idx in [2, 3] if bottom else outfit in [0, 1, 4, 5, 6, 7, 9, 15, 16, 17, 21, 22]
	var boot_y := 42 if pose == 0 else 43
	var turn := absi(Head.TURN[pose])
	var is_outer_coat := outfit in [0, 1, 2, 13, 19, 21, 22]
	var is_onepiece_dress := (not bottom) and (outfit in [8, 10, 11, 12, 13, 14, 18, 19, 20])
	var skirt: bool = is_onepiece_dress or bot_idx == 1 or (bot_idx == 0 and (outfit in [2, 8, 10, 11, 12, 13, 14, 18, 19, 20] or (outfit == 3 and turn == 1)))
	var mid := 24 + turn * 2

	# Nano Banana 3 原生拆分四视图像素服装层（先铺设 7 朝向完整颈部与锁骨底肤，彻底杜绝低领/露肩处头颈漏缝!）
	if not bottom and NBGarments.NB_OUTFITS.has(outfit):
		match pose:
			0, 6:
				Ink.stamp(image, [".02222220.", "0223333220", "0233333320"], c.skin, 19, 27)
			1:
				Ink.stamp(image, [".02222220", "022333320", "023333320"], c.skin, 20, 27)
			5:
				Ink.stamp(image, [".02222220", "022333320", "023333320"], c.skin, 27, 27, -1)
			2:
				Ink.stamp(image, [".0222220", "02233320", "02333320"], c.skin, 21, 27)
			4:
				Ink.stamp(image, [".0222220", "02233320", "02333320"], c.skin, 26, 27, -1)
			3:
				Ink.stamp(image, [".022220.", ".033330.", ".033330.", "02333320", "02333320"], c.skin, 20, 25)
		NBGarments.stamp_outfit_core(image, outfit, r, pose, c)
		return image

	if outfit == 3 and turn == 2 and bot_idx == 0:
		pattern = SIDE_DRESS_CORE

	if not bottom and pose == 3:
		Ink.stamp(image, ["022220", "033330", "033330", ".0000."], c.skin, 21, 25)
	if not bottom and outfit == 3:
		var right := turn == 0 and pose != 3
		if turn == 2:
			Ink.stamp(image, ["....00....00....", "...0220000220...", "...02322222110..", "..01232222222100", "0012222212222221", ".012221112222110", "..0011122211100.", "....000111000...", ".......000......"], c.fabric, 6, 35)
		else:
			Ink.stamp(image, FIN, c.fabric, 31 if right else 16, 35, 1 if right else -1)
	elif not bottom and outfit == 10:
		# 星夜猫偶裙：灵巧渐变猫尾从裙摆后方根部扎实伸出（全朝向与裙身无缝衔接，零悬空）
		var cat_tail_pal := [c.fabric[0], c.fabric[2], Color("#C874C2"), Color("#F29AD8")]
		if turn == 2:
			Ink.stamp(image, ["..000.......", ".02320......", "02320..0000.", "0120..012210", ".0000012210.", "...000000..."], cat_tail_pal, 11, 36)
		else:
			var t_right := (pose != 3)
			Ink.stamp(image, [".....000.", "....02330", "000.02320", "02101210.", "0122210..", ".00000..."], cat_tail_pal, 27 if t_right else 12, 36, 1 if t_right else -1)
	elif not bottom and outfit == 12:
		# 银翼白龙裙：背部双侧冰晶小龙翼 + 银白小龙尾（根部嵌入裙腰，干净二阶色块）
		if turn == 2:
			Ink.stamp(image, ["..0000...", ".0233200.", "023212210", "012001210", ".00..000."], c.trim, 13, 33)
			Ink.stamp(image, ["..00.....", ".0320.000", "023100210", ".0122210.", "...0000.."], c.fabric, 11, 37)
		else:
			for w_side in [-1, 1]:
				if turn == 1 and w_side == 1:
					Ink.stamp(image, [".000.", "02320", "01210", ".000."], c.trim, 29, 31)
				else:
					var wx := 12 if w_side < 0 else 28
					Ink.stamp(image, ["..0000.", ".023320", "0232220", "0110110", ".00..00"], c.trim, wx, 31, w_side)
			var dt_right := (pose != 3)
			Ink.stamp(image, ["....00..", "...0320.", "0002310.", "022210..", ".0000..."], c.fabric, 27 if dt_right else 14, 37, 1 if dt_right else -1)
	elif not bottom and outfit == 14:
		# 夜狐女仆裙：蓬松白尖夜狐尾（根部嵌入裙摆，零断连）
		var fox_pal := [c.fabric[0], c.fabric[1], c.fabric[2], c.trim[3]]
		if turn == 2:
			Ink.stamp(image, ["..0000.....", ".0333200...", "0333221100.", "03322111210", ".001112210.", "...000000.."], fox_pal, 11, 36)
		else:
			var fx_right := (pose != 3)
			Ink.stamp(image, ["....0000.", "...023330", "000122330", "01211230.", "0111110..", ".00000..."], fox_pal, 27 if fx_right else 13, 36, 1 if fx_right else -1)

	# 记录可投影 UGC 图案的布料明暗网格 (-1 非目标布料, 0 暖描边保护, 1 暗褶, 2 中调, 3 亮面)
	var shade_grid := PackedInt32Array()
	shade_grid.resize(Ink.SIZE.x * Ink.SIZE.y)
	shade_grid.fill(-1)

	for i in pattern.size():
		var y := 28 + i
		var row: String = base[i] if i < base.size() else pattern[i]
		if skirt and (turn in [1, 2] or not base.is_empty()) and pose != 6 and y >= 36 and y <= 40:
			# 渲染独立下装层 ("bottom") 时生成完整裙摆，随后上装层 ("outfit") 的开衫外套门襟直接盖在裙摆上方!
			row = _skirt_row(row, pose, y, (not bottom) and is_outer_coat)
		for j in row.length():
			if row[j] == ".":
				continue
			var x: int = ORIGIN[pose] + j
			var mark := row[j].hex_to_int()
			var group := mark / 4
			var shade := mark % 4
			var hem := group == 1 and y >= 35
			if bot_idx == 3 and pose != 6 and y == 41:
				hem = true
				shade = 0 if j == 0 or row[j - 1] == "." or j + 1 == row.length() or row[j + 1] == "." else 2
			if bottom:
				if not (hem and bot_idx != 0):
					continue
			else:
				if hem and bot_idx != 0 and not is_onepiece_dress:
					continue
			var color: Color
			if hem:
				if pants and shade != 0:
					var seam_xs: Array = [24, 25] if turn == 1 else [23, 24]
					shade = 1 if (turn != 2 and x in seam_xs) or y == 39 else 2
				color = lower[shade]
				if not bottom and outfit == 8 and y <= 40:
					shade_grid[y * Ink.SIZE.x + x] = shade
			elif group == 0:
				if y >= boot_y:
					continue
				var eff_shade := shade
				if outfit in [1, 2, 19, 22] and eff_shade == 2 and (x + y / 3) % 4 == 1:
					eff_shade = 3
				elif outfit == 9 and eff_shade >= 1:
					# 织纹卫衣：圆领罗纹亮边 (y=29..30) 与腰部罗纹收口暗褶 (y=35)
					if y == 29 and eff_shade == 2:
						eff_shade = 3
					elif y == 35 and eff_shade == 2:
						eff_shade = 1
				elif outfit in [16, 17] and eff_shade >= 1 and y == 35:
					eff_shade = 1
				if outfit == 5 and eff_shade >= 1 and (y % 3) == 0:
					color = c.trim[3]
				elif outfit == 6 and eff_shade >= 1 and ((x + y) % 5) == 0:
					color = c.trim[3]
				elif outfit == 15 and eff_shade >= 1 and y >= 30 and (y % 2) == 0:
					# 海魂条纹短衫：清爽的米白/辅色横条纹与主色圆领交替
					color = c.trim[mini(3, eff_shade + 1)]
				elif outfit == 18 and eff_shade >= 1 and y <= 30:
					# 棉麻背带短裙：上半肩领露出内搭米白短衫，双肩竖背带在下方 acc 叠画
					color = c.trim[mini(3, eff_shade + 1)]
				else:
					if outfit in [4, 7] and eff_shade == 3:
						eff_shade = 2
					color = fabric[eff_shade]
				shade_grid[y * Ink.SIZE.x + x] = eff_shade
			elif group == 1:
				color = c.trim[shade]
				if outfit == 8:
					shade_grid[y * Ink.SIZE.x + x] = shade
			elif group == 2:
				color = c.skin[shade]
			else:
				color = DARK_LINING[shade] if (outfit in [21, 22] and y <= 38) else LINING[shade]
			image.set_pixel(x, y, color)

	if Head.TURN[pose] < 0:
		image.flip_x()
		_flip_shade_grid_x(shade_grid)

	# 动森式全角度 360° 柱面 UV 自制图案投影（支持短衫/连衣裙及任何绑定了 ugc 图案的上装，保留暖色描边与褶皱光影!）
	if not bottom:
		var ugc_d := _get_style_ugc(r, OUT_IDS[clampi(outfit, 0, OUT_IDS.size() - 1)])
		if not ugc_d.is_empty():
			var is_dress_uv := (outfit in [3, 8]) or (bot_idx == 0 and outfit == 2)
			var y_end_uv := (41 if pose == 6 else 40) if is_dress_uv else (36 if pose == 6 else 35)
			project_ugc_surface(image, shade_grid, ugc_d, pose, 29, y_end_uv)

	# 外套专属胸带、围巾、蝴蝶结与斜挎包（全部压在下装与底衫之上；斜侧左/纯侧左自动对称镜像）
	if not bottom:
		var acc := Ink.canvas()
		match outfit:
			0:
				if turn == 2:
					Ink.stamp(acc, ["010...", ".020..", "..020.", "..020.", "...010"], c.trim, 23, 29)
				else:
					for n in 7:
						Ink.stamp(acc, ["0210"], c.trim, 18 + turn + n, 29 + n)
			1:
				if turn == 2:
					Ink.stamp(acc, [".01111110.", "0123222210", "0122232210", ".01111110.", "......0210", "......0320", "......0220", "......0110"], c.fabric, 20, 28)
				else:
					Ink.stamp(acc, SCARF.slice(0, 4) if pose == 3 else SCARF, c.fabric, 17 + turn, 28)
			3:
				if pose != 3 and turn != 2:
					Ink.stamp(acc, ["01..10", "122221", "21..12", "..12.."], c.fabric, mid - 3, 30)
			10: # 星夜猫偶裙：干净金色星扣领结 + 纯白小猫剪影胸饰（去除单像素杂色点，色块清爽可读）
				var gold_acc := [c.fabric[0], Color("#C88E32"), Color("#F6D26B")]
				var kitty_pal := [c.fabric[0], Color("#D8D4EC"), Color("#FCFBF8")]
				if pose == 3:
					Ink.stamp(acc, [".00.00.", "0221220", ".01.10."], c.trim, 20, 34)
				elif turn == 2:
					Ink.stamp(acc, ["020", ".1."], gold_acc, 24, 30)
					Ink.stamp(acc, ["0.0.", "0220", "0210", ".00."], kitty_pal, 25, 32)
				else:
					Ink.stamp(acc, [".020.", "..1.."], gold_acc, mid - 2, 30)
					Ink.stamp(acc, ["0..0", "0220", "0220", ".00."], kitty_pal, mid - 1, 32)
			11: # 暖杏束腰裙：整洁深可可高腰封 + 琥珀领针（干净水平/垂直面块，零棋盘格噪点）
				var corset_pal := [Color("#3A2422"), Color("#523834"), Color("#6E4E48"), Color("#F4B254")]
				if pose == 3:
					Ink.stamp(acc, ["0122210", "0111110"], corset_pal, 20, 34)
				elif turn == 2:
					Ink.stamp(acc, ["030"], corset_pal, 24, 30)
					Ink.stamp(acc, ["02220", "01110"], corset_pal, 22, 33)
				else:
					Ink.stamp(acc, [".030."], corset_pal, mid - 2, 30)
					Ink.stamp(acc, ["0222220", "0122210", "0111110"], corset_pal, mid - 3, 33)
			12: # 银翼白龙裙：清爽领口冰晶扣 + 简洁斜腰带
				if pose != 3:
					if turn == 2:
						Ink.stamp(acc, ["030"], c.trim, 25, 30)
						Ink.stamp(acc, ["02210"], c.trim, 22, 35)
					else:
						Ink.stamp(acc, [".030."], c.trim, mid - 2, 30)
						Ink.stamp(acc, ["0220...", "..02210"], c.trim, mid - 3, 34)
			13: # 星盘千金裙：干净香槟白前襟领巾 + 金色星盘腰扣
				var astro_gold := [c.fabric[0], Color("#B88434"), Color("#F2CA6E")]
				if pose == 3:
					Ink.stamp(acc, ["022222220"], astro_gold, 19, 38)
				elif turn == 2:
					Ink.stamp(acc, ["030", "030", "020"], c.trim, 25, 30)
					Ink.stamp(acc, ["0220"], astro_gold, 23, 34)
				else:
					Ink.stamp(acc, ["0330", ".33.", ".22."], c.trim, mid - 2, 30)
					Ink.stamp(acc, [".0220."], astro_gold, mid - 3, 34)
			14: # 夜狐女仆裙：纯白整洁女仆围裙 + 领口小蝴蝶结（去除围裙内部杂乱暗格线）
				if pose == 3:
					Ink.stamp(acc, [".00.00.", "0332330", ".02.20."], c.trim, 20, 34)
				elif turn == 2:
					Ink.stamp(acc, ["0330", "0330", "0230", "0220"], c.trim, 24, 34)
				else:
					Ink.stamp(acc, ["03.30", ".030."], c.trim, mid - 2, 30)
					Ink.stamp(acc, ["0333330", "0333330", "0233320", ".02220."], c.trim, mid - 3, 35)
			16: # 连帽卫衣：背部柔软折领连帽 + 正面袋鼠口袋暗缝与燕麦抽绳
				if pose == 3:
					Ink.stamp(acc, [".01111110.", "0123333210", "0122112210", ".00111100."], c.fabric, 19, 29)
				elif turn == 2:
					Ink.stamp(acc, ["3", "2"], c.trim, 26, 30)
					Ink.stamp(acc, ["1331", "1221"], c.fabric, 24, 33)
				else:
					var hx := 22 if turn == 0 else 24
					Ink.stamp(acc, ["3..3", "2..2"], c.trim, hx, 30)
					Ink.stamp(acc, [".133331.", "12222221"], c.fabric, (20 if turn == 0 else 21), 33)
			17: # 针织背心衫：清爽 V 领牛津白衬衫翻领叠穿（3/4 斜侧 V 领尖对准 x=25 鼻梁中线！）
				if pose == 3:
					Ink.stamp(acc, ["0333330"], c.trim, 20, 29)
				elif turn == 2:
					Ink.stamp(acc, ["0330", ".030", "..0."], c.trim, 24, 29)
				elif turn == 1:
					Ink.stamp(acc, ["03230", ".0330", "..00."], c.trim, 23, 29)
				else:
					Ink.stamp(acc, ["032230", ".0330.", "..00.."], c.trim, 21, 29)
			18: # 棉麻日常背带裙：简约双肩背带与木扣 + 坐姿同色铺膝棉麻裙面（3/4 斜侧双背带对准 x=23..27 胸中线！）
				if pose == 3:
					Ink.stamp(acc, ["2....2", "2....2"], c.fabric, 21, 29)
				elif turn == 2:
					Ink.stamp(acc, ["22", "23"], c.fabric, 25, 29)
				elif turn == 1:
					Ink.stamp(acc, ["2...2", "3...3"], c.fabric, 23, 29)
				else:
					Ink.stamp(acc, ["2....2", "3....3"], c.fabric, 21, 29)
					if pose == 6:
						for sy in range(36, 41):
							for sx in range(19, 29):
								if sx == 19 or sx == 28 or sy == 40:
									acc.set_pixel(sx, sy, c.fabric[0])
								else:
									acc.set_pixel(sx, sy, c.fabric[2])
						for hx2 in [19, 26]:
							acc.set_pixel(hx2, 37, c.skin[0]); acc.set_pixel(hx2 + 1, 37, c.skin[3]); acc.set_pixel(hx2 + 2, 37, c.skin[0])
							acc.set_pixel(hx2, 38, c.skin[0]); acc.set_pixel(hx2 + 1, 38, c.skin[3]); acc.set_pixel(hx2 + 2, 38, c.skin[2])
			19: # 四叶草学院开衫 (coat_clover)：正统收瘦开衫版型 + 茜红领结 + 左胸四叶草徽章
				var tie_pal := [Color("#5A181B"), Color("#A6323A"), Color("#DE545C")]
				var clv_pal := [Color("#285228"), Color("#4EB848"), Color("#8EE86C")]
				if pose != 3:
					if turn == 2:
						Ink.stamp(acc, ["12", ".1"], tie_pal, 26, 30)
						Ink.stamp(acc, ["12", "21"], clv_pal, 24, 31)
					elif turn == 1:
						Ink.stamp(acc, ["121", ".1.", "1.1"], tie_pal, 24, 30)
						Ink.stamp(acc, ["12", "21"], clv_pal, 27, 31)
					else:
						Ink.stamp(acc, ["121", ".1.", "1.1"], tie_pal, 23, 30)
						Ink.stamp(acc, ["12", "21"], clv_pal, 26, 31)
			21: # 旅人条纹围巾猎装 (coat_asya)：收瘦猎装版型 + 奶油赤陶横纹围脖（侧/背面带俏皮围巾小尾）+ 棕皮斜挎包
				var sc_pal := [Color("#4A2C24"), c.trim[2], Color("#EFE4D2"), Color("#FFF9EE")]
				if pose == 3:
					Ink.stamp(acc, [".02333320.", "0111111110", ".02333320."], sc_pal, 19, 28)
					for n in 6:
						Ink.stamp(acc, ["0210"], c.trim, 19 + n, 31 + n)
				elif turn == 2:
					Ink.stamp(acc, ["..0233320.", ".021111110", "0310233320", "010.00000."], sc_pal, 18, 28)
					Ink.stamp(acc, ["010..", ".020.", "..020"], c.trim, 23, 31)
				else:
					var sx_a := 19 if turn == 0 else 20
					Ink.stamp(acc, [".023333320.", "02111111120", ".023333320.", "..0000000.."], sc_pal, sx_a, 28)
					for n in 5:
						Ink.stamp(acc, ["0210"], c.trim, 20 + turn + n, 31 + n)
			22: # 紫巾格纹风衣 (coat_marina)：深炭高领暗搭 + 鼠尾草格纹收瘦风衣 + 双垂尾烟紫围巾
				if turn == 2:
					Ink.stamp(acc, [".01111110.", "0123222210", ".011111210", "......0320", "......0220", "......0110"], c.fabric, 20, 28)
				elif pose == 3:
					Ink.stamp(acc, SCARF.slice(0, 4), c.fabric, 17, 28)
				else:
					var mx_s := 18 if turn == 0 else 19
					Ink.stamp(acc, [
						".0111111110.",
						"012332223210",
						".0121111210.",
						"..0210.0210.",
						"..0320.0320.",
						"..0220.0220.",
						"..0110.0110.",
					], c.fabric, mx_s, 28)
		if outfit in [0, 21] and pose not in [3, 6]:
			var bag_pal: Array = c.trim if outfit == 21 else c.fabric
			Ink.stamp(acc, SIDE_SATCHEL if turn == 2 else SATCHEL, bag_pal, 25, 34)
		if Head.TURN[pose] < 0:
			acc.flip_x()
		image.blend_rect(acc, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)

	return image


static func _body(image: Image, r: Dictionary, pose: int, c: Dictionary, bottom: bool) -> void:
	if bottom:
		var bot_core := render_torso_core(r, pose, c, true)
		image.blend_rect(bot_core, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
		return
	var arms := Limbs.render_split_arms(r, pose, c, Limbs.ArmMode.IDLE, Limbs.ArmMode.IDLE, 1)
	var far_arm: Image = arms["far"]
	var near_arm: Image = arms["near"]
	var core := render_torso_core(r, pose, c, false)
	image.blend_rect(far_arm, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	image.blend_rect(core, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)
	image.blend_rect(near_arm, Rect2i(Vector2i.ZERO, Ink.SIZE), Vector2i.ZERO)


# ==============================================================================
# 多角度真 3D 透视转面帽饰模板 + 圆弧颅顶自动收发 (tuck_hair_under_hat)
# ==============================================================================
# 严格复刻原版麦麦 clover_{front,diag,side,back}.png 的蓬松斜戴法式贝雷帽（含帽顶小揪揪与柔和圆润弧度 y=0..15）
const BERET := [
	".........0000000000..........",
	".......00222333222200........",
	".....002223322222222200......",
	"....02223322222222222220.....",
	"...0222222211111112222220....",
	"..022222100000000001222220...",
	".02222100..........00122220..",
	".022210..............0122220.",
	"01220.................012220.",
	"0120...................012210",
	"010.....................01110",
	"00.......................0110",
	".........................0110",
	"..........................010",
	"..........................00.",
]
const BERET_DIAG := [
	".....00...0000000000......",
	".....020002233322222000...",
	".....0202223322222222220..",
	"....020222322222222222220.",
	"...02222222222222222222220",
	"..022222222222222111112210",
	".0222222222211110000000110",
	"0222222222110000........00",
	"02222211000...............",
	"0222210...................",
	"022210....................",
	"012110....................",
	"01110.....................",
	".0110.....................",
	"..00......................",
]
const BERET_SIDE := [
	".....00....000000000......",
	".....02000022333222200....",
	"......02022233222222220...",
	"....00202223222222222220..",
	"...0222222222222222222220.",
	"..02222222222222222100010.",
	".0222222222211111100......",
	".02222222221100000........",
	"022222222210..............",
	"01222222210...............",
	"01122222110...............",
	"0111222110................",
	"011111110.................",
	".0111100..................",
	"..0000....................",
]
const BERET_BACK := [
	"........000000...00........",
	"......0033222200020........",
	"....003222222220200........",
	"...0222222222220120........",
	"..022222222222222220.......",
	"..0222222222222222220......",
	"..01222222222222222220.....",
	"..011222222222222222220....",
	"...011222222222222222220...",
	"....011122222222222222210..",
	"....011112222222222222210..",
	".....01111122222222222110..",
	"......0011111111222211110..",
	"........0011111111111100...",
	"..........000011111100.....",
	"..............000000.......",
]

# 动森式可自绘图案「织纹便帽 / 鸭舌帽」(canvas_cap)：贴合全颅宽圆润帽冠 + 自动配色弧形鸭舌帽檐（零帽檐断缝、零脑后悬浮盔边！）
const CANVAS_CAP_FRONT := [
	".......0000000000.......",
	".....00222333222200.....",
	"...002223322222222200...",
	"..02222222222222222220..",
	".0222222222222222222210.",
	".0122222222222222222210.",
	"011222222222222222222110",
	"011111111111111111111110",
	".0044455555555555544400.",
	"..04444444444444444440..",
	"...000000000000000000...",
]
const CANVAS_CAP_DIAG := [
	".....0000000000.........",
	"...00222333222200.......",
	"..0222332222222220......",
	".022222222222222210.....",
	".0222222222222222210....",
	"01222222222222222210....",
	"011222222222222221100...",
	"0111111100044555555440..",
	".0111111104444455554440.",
	"..00000000.000444444440.",
	"..............00000000..",
]
const CANVAS_CAP_SIDE := [
	".....0000000000.........",
	"...00222333222200.......",
	"..0222332222222220......",
	".022222222222222210.....",
	"0222222222222222210.....",
	"0122222222222222210.....",
	"011222222222222211000...",
	"01111111110004455554400.",
	".01111111110444444444440",
	"..0000000000.0000000000.",
]
const CANVAS_CAP_BACK := [
	".......0000000000.......",
	".....00222222222200.....",
	"...002222222222222200...",
	"..02222222222222222220..",
	".0222222222222222222220.",
	".0122222222222222222210.",
	"011222222100001222222110",
	"011111111044440111111110",
	".0000000000000000000000.",
]

const BOPPER_STAR := ["..0..", ".020.", "02320", ".010.", "0.0.0"]
const BOPPER_STAR_FAR := [".0..", "020.", "0320", "010.", "0.0."]
const BOPPER_HEART := [".0.0.", "02320", "02210", ".010.", "..0.."]
const BOPPER_HEART_FAR := ["0.0.", "0320", "0210", ".00.", "..0."]
const NYE_TOP_FRONT := [
	"....000000000000....", "...02233222222110...", "...02232222222110...", "...02222245222110...",
	"...02222455422110...", "...02222245222110...", "...04444555544440...", ".000112222222211000.",
	"01122222222222222110", ".000000000000000000.",
]
const NYE_TOP_DIAG := [
	"...00000000000....", "..0233222222110...", "..0232222222110...", "..0222222245210...",
	"..0222222455410...", "..0222222245210...", "..0444455554440...", "00011222222211000.",
	"012222222222222110", ".0000000000000000.",
]
const NYE_TOP_BACK := [
	"....000000000000....", "...02222222221110...", "...02222222221110...", "...02222222221110...",
	"...02222222221110...", "...02222222221110...", "...04444555544440...", ".000112222222211000.",
	"01122222222222222110", ".000000000000000000.",
]
const NYE_TOP_SIDE := [
	"....0000000000...", "...022332222110..", "...022322222110..", "...022222245110..",
	"...022222455410..", "...022222245110..", "...044445554440..", ".000112222211000.",
	"01122222222222110", ".000000000000000.",
]
const LION_HOOD_FRONT := [
	".........00000000.........", ".....00.0677777760.00.....", "....045002333333200540....",
	"...04554222222222245540...", "...04522244422444222540...", "..0222224585445854222220..",
	"..0222224585225854222220..", ".022122224449944422221220.", ".045422222299992222224540.",
	"04555444444444444444455540", "04554000000000000000045540", "04540................04540",
	".0440................0440.", "..00..................00..",
]
const LION_HOOD_DIAG := [
	"........00000000.........",
	"..00...0677777760..00....",
	".045002223333332220540...",
	"04554222222222222225540..",
	"04522222224442244422540..",
	"02222222245854458422220..",
	"02212222245852258422220..",
	"02211222224449944422120..",
	"045412222222999922224540.",
	"045554444444444444445540.",
	"045540000000000000000440.",
	"04540................00..",
	".0440....................",
	"..00.....................",
]
const LION_HOOD_BACK := [
	".........00000000.........", ".....00.0677777760.00.....", "....045002333333200540....",
	"...04554222222222245540...", "...04522222267222222540...", "..0222222226776222222220..",
	"..0221222222662222221220..", ".022112222222222222211220.", ".045411222222222222114540.",
	"04555444444444444444455540", ".045545545545545545545540.", "..0044444444444444444400..",
	"....000000000000000000....",
]
const LION_HOOD_SIDE := [
	".......0000000........", ".....0067777760.......", "...0450223333220......",
	"..045542222222220.....", "..0452222222444220....", ".02222222224585420....",
	".022122222245854220...", ".022112222224449920...", ".045412222222229940...",
	"04555444444444444540..", "0455440000000000000...", "04540.................",
	".0440.................", "..00..................",
]


static func _draw_bopper_hat(image: Image, star_mode: bool, pose: int, colors: Array) -> void:
	var turn: int = Head.TURN[pose]
	var band_cols := [Color("#422A2D"), Color("#6C5044"), Color("#A89886")]
	var motif := BOPPER_STAR if star_mode else BOPPER_HEART
	var motif_far := BOPPER_STAR_FAR if star_mode else BOPPER_HEART_FAR
	if absi(turn) == 2:
		# 纯侧面：发箍沿耳前斜跨至头顶 (x=17..26)
		Ink.stamp(image, [
			"......000.", ".....0110.", "....0110..", "...0110...", "..0110....",
			".0110.....", "0110......", "010.......", ".0........",
		], band_cols, 17, 6)
		Ink.stamp(image, [".2", "2.", "2."], band_cols, 19, 4)
		Ink.stamp(image, ["2.", ".2"], band_cols, 24, 4)
		Ink.stamp(image, motif_far, colors, 24, 1)
		Ink.stamp(image, motif, colors, 17, 1)
		if turn < 0:
			image.flip_x()
		return
	if absi(turn) == 1:
		for x in range(14, 32):
			var by := 7
			if x < 19:
				by = 7 + ((19 - x) * (20 - x)) / 8
			elif x > 27:
				by = 7 + ((x - 27) * (x - 26)) / 6
			Ink.stamp(image, ["0", "1", "0"], band_cols, x, by)
		Ink.stamp(image, ["2.", ".2", ".2"], band_cols, 16, 5)
		Ink.stamp(image, [".2", "2.", "2."], band_cols, 27, 5)
		Ink.stamp(image, motif, colors, 14, 2)
		Ink.stamp(image, motif_far, colors, 27, 3)
		if turn < 0:
			image.flip_x()
		return
	for i in range(-10, 11):
		var by := 7 + maxi(0, absi(i) - 4) * maxi(0, absi(i) - 4) / 6
		Ink.stamp(image, ["0", "1", "0"], band_cols, 24 + i, by)
	Ink.stamp(image, ["2..", ".2.", "..2"], band_cols, 16, 5)
	Ink.stamp(image, ["..2", ".2.", "2.."], band_cols, 29, 5)
	Ink.stamp(image, motif, colors, 13, 2)
	Ink.stamp(image, motif, colors, 30, 2)


static func _derive_ugc_visor_colors(base_colors: Array, ugc_d: Dictionary) -> Array:
	## 从玩家自制帽饰图案的下沿主色自动推导协调暖色帽檐明暗阶（让任何自绘图案都有量身定制的同色系鸭舌帽檐!）。
	var px_s := String(ugc_d.get("px", ""))
	var dim := 32 if String(ugc_d.get("kind", "s16")) == "p32" else 16
	if px_s.length() < dim * dim:
		return [Limbs._darken_warm(base_colors[1] as Color, 0.14), base_colors[1] as Color]
	var counts: Dictionary = {}
	var best_ci := 0
	var best_n := -1
	var y0 := maxi(0, dim - maxi(3, dim / 5))
	for sy in range(y0, dim):
		for sx in range(dim):
			var ch := px_s.substr(sy * dim + sx, 1)
			var ci := clampi(("0x" + ch).hex_to_int(), 0, Limbs.UGC_PALETTE_HEX.size() - 1)
			var n := int(counts.get(ci, 0)) + 1
			counts[ci] = n
			if n > best_n:
				best_n = n
				best_ci = ci
	var base_c := Color(Limbs.UGC_PALETTE_HEX[best_ci])
	var visor_mid := Limbs._darken_warm(base_c, 0.15)
	var visor_dark := Limbs._darken_warm(base_c, 0.28)
	return [visor_dark, visor_mid]


static func _stamp_with_shades(image: Image, shade_grid: PackedInt32Array, pattern: Array, pal: Array, x0: int, y0: int, max_uv_mark: int = 3) -> void:
	for py in range(pattern.size()):
		var y := y0 + py
		if y < 0 or y >= Ink.SIZE.y:
			continue
		var line: String = pattern[py]
		for px in range(line.length()):
			var ch := line[px]
			if ch == ".":
				continue
			var x := x0 + px
			if x < 0 or x >= Ink.SIZE.x:
				continue
			var mk := int(ch)
			image.set_pixel(x, y, pal[mk])
			if mk <= max_uv_mark:
				shade_grid[y * Ink.SIZE.x + x] = mk


static func _hat(image: Image, r: Dictionary, pose: int, colors: Array) -> void:
	var style := int(r.get("hat", 0))
	if style <= 0:
		return
	var turn: int = Head.TURN[pose]
	var shade_grid := PackedInt32Array()
	shade_grid.resize(Ink.SIZE.x * Ink.SIZE.y)
	shade_grid.fill(-1)
	var hat_id: String = HAT_IDS[clampi(style, 0, HAT_IDS.size() - 1)]
	var ugc_h := _get_style_ugc(r, hat_id) if style in [1, 7] else {}

	if style == 1: # 麦麦原版蓬松斜戴法式贝雷帽：四朝向专属原画级轮廓 (y=0..15)
		if absi(turn) == 2:
			_stamp_with_shades(image, shade_grid, BERET_SIDE, colors, 10, 0, 3)
		elif absi(turn) == 1:
			_stamp_with_shades(image, shade_grid, BERET_DIAG, colors, 10, 0, 3)
		elif pose == 3:
			_stamp_with_shades(image, shade_grid, BERET_BACK, colors, 13, 0, 3)
		else:
			_stamp_with_shades(image, shade_grid, BERET, colors, 10, 0, 3)
		if turn < 0:
			image.flip_x()
			_flip_shade_grid_x(shade_grid)
	elif style == 2: # 蕾丝发箍：紧贴颅顶曲线无悬浮漏白
		if absi(turn) == 2:
			Ink.stamp(image, ["........00000", ".......033320", "......0323320", ".....0332210.", "....0332200..", "...032320....", "..032320.....", ".033220......", ".03210.......", "03210........", "03210........", "0210.........", ".00.........."], colors, 17, 5)
			Ink.stamp(image, [".000.", "03230", "02320", "03230", ".000."], colors, 16, 13)
			if turn < 0:
				image.flip_x()
		elif absi(turn) == 1:
			for x in range(13, 32):
				var y := 6
				if x < 19:
					y = 6 + ((19 - x) * (20 - x)) / 7
				elif x > 27:
					y = 6 + ((x - 27) * (x - 26)) / 5
				Ink.stamp(image, ["0", "3", "2" if x % 3 == 0 else "3", "1", "0"], colors, x, y)
			Ink.stamp(image, [".000.", "03230", "02320", "03230", ".000."], colors, 11, 11)
			Ink.stamp(image, ["00.", "320", "230", "00."], colors, 31, 10)
			if turn < 0:
				image.flip_x()
		elif pose == 3:
			for i in range(-11, 12):
				var y := 6 + maxi(0, absi(i) - 5) * maxi(0, absi(i) - 5) / 6
				Ink.stamp(image, ["0", "2", "1", "0"], colors, 24 + i, y)
			for x in [13, 35]:
				Ink.stamp(image, [".00.", "0210", "0120", ".00."], colors, x - 2, 11)
		else:
			for i in range(-11, 12):
				var y := 6 + maxi(0, absi(i) - 5) * maxi(0, absi(i) - 5) / 6
				Ink.stamp(image, ["0", "3", "2" if i % 3 == 0 else "3", "1", "0"], colors, 24 + i, y)
			for x in [13, 35]:
				Ink.stamp(image, [".000.", "03230", "02320", "03230", ".000."], colors, x - 2, 11)
	elif style == 3 or style == 4:
		_draw_bopper_hat(image, style == 3, pose, colors)
	elif style == 5: # 星辰丝绒礼帽
		var top_pal: Array = colors + [Color("#C88E28"), Color("#FFF2B0")]
		if absi(turn) == 2:
			Ink.stamp(image, NYE_TOP_SIDE, top_pal, 15, 2)
		elif pose == 3:
			Ink.stamp(image, NYE_TOP_BACK, top_pal, 14, 2)
		elif absi(turn) == 1:
			Ink.stamp(image, NYE_TOP_DIAG, top_pal, 14, 2)
		else:
			Ink.stamp(image, NYE_TOP_FRONT, top_pal, 14, 2)
		if turn < 0:
			image.flip_x()
	elif style == 6: # 醒狮头饰
		var lion_pal: Array = colors + [
			Color("#D8C8AE"), Color("#FAF0DC"),
			Color("#C88E28"), Color("#F8D466"),
			Color("#3A2426"), Color("#60B276"),
		]
		if absi(turn) == 2:
			Ink.stamp(image, LION_HOOD_SIDE, lion_pal, 12, 2)
		elif pose == 3:
			Ink.stamp(image, LION_HOOD_BACK, lion_pal, 11, 2)
		elif absi(turn) == 1:
			Ink.stamp(image, LION_HOOD_DIAG, lion_pal, 11, 2)
		else:
			Ink.stamp(image, LION_HOOD_FRONT, lion_pal, 11, 2)
		if turn < 0:
			image.flip_x()
	elif style == 7: # canvas_cap
		var visor_pair := _derive_ugc_visor_colors(colors, ugc_h) if not ugc_h.is_empty() else [Limbs._darken_warm(colors[1] as Color, 0.14), colors[1] as Color]
		var cap_pal: Array = colors + visor_pair
		if absi(turn) == 2:
			_stamp_with_shades(image, shade_grid, CANVAS_CAP_SIDE, cap_pal, 13, 3, 3)
		elif pose == 3:
			_stamp_with_shades(image, shade_grid, CANVAS_CAP_BACK, cap_pal, 12, 3, 3)
		elif absi(turn) == 1:
			_stamp_with_shades(image, shade_grid, CANVAS_CAP_DIAG, cap_pal, 12, 3, 3)
		else:
			_stamp_with_shades(image, shade_grid, CANVAS_CAP_FRONT, cap_pal, 12, 3, 3)
		if turn < 0:
			image.flip_x()
			_flip_shade_grid_x(shade_grid)
	elif NBGarments.NB_HATS.has(style):
		NBGarments.stamp_hat(image, style, r, pose, colors)
	elif style == 13: # 日常鸭舌便帽：与 canvas_cap 完全同锚点贴合直立颅顶 (x=12/13)，杜绝侧视脑后悬浮与帽檐断缝!
		var visor_c := [Limbs._darken_warm(colors[1] as Color, 0.16), colors[1] as Color]
		var cap_p: Array = colors + visor_c
		if absi(turn) == 2:
			_stamp_with_shades(image, shade_grid, CANVAS_CAP_SIDE, cap_p, 13, 3, 3)
		elif pose == 3:
			_stamp_with_shades(image, shade_grid, CANVAS_CAP_BACK, cap_p, 12, 3, 3)
		elif absi(turn) == 1:
			_stamp_with_shades(image, shade_grid, CANVAS_CAP_DIAG, cap_p, 12, 3, 3)
		else:
			_stamp_with_shades(image, shade_grid, CANVAS_CAP_FRONT, cap_p, 12, 3, 3)
		if turn < 0:
			image.flip_x()
	elif style == 14: # 草编遮阳圆帽：加宽至 22px 贴颅编织帽冠 + 28px 宽遮阳圆檐 + 可染色丝带，配合颅顶收发严丝合缝!
		var straw_p: Array = [
			Color("#4A3426"), Color("#A87E46"), Color("#DEC98C"), Color("#FFF2BE"),
			colors[1], colors[2],
		]
		const STRAW_FRONT := [
			".......000000000000.......",
			".....0022233333322200.....",
			"....022233322222222210....",
			"...02222222222222222210...",
			"...01222222222222222210...",
			"...04455555555555555440...",
			".000112223333333322211000.",
			"02222223333333333332222220",
			".001111222222222222111100.",
			"...00000000000000000000...",
		]
		const STRAW_DIAG := [
			"......000000000000........",
			"....0022233333222200......",
			"...022233322222222210.....",
			"..02222222222222222210....",
			"..01222222222222222210....",
			"..04455555555555555440....",
			"000112223333333322211000..",
			"0222223333333333322222220.",
			".001112222222222222111100.",
			"...00000000000000000000...",
		]
		const STRAW_SIDE := [
			"......00000000000.........",
			"....002223333322200.......",
			"...02223332222222210......",
			"..0222222222222222210.....",
			"..0122222222222222210.....",
			"..0445555555555555440.....",
			"000112223333333222110000..",
			"0222223333333333222222220.",
			".001111222222222222111100.",
			"...00000000000000000000...",
		]
		const STRAW_BACK := [
			".......000000000000.......",
			".....0022233332222200.....",
			"....022222222222222210....",
			"...02222222222222222210...",
			"...01222222222222222210...",
			"...04455555400455555440...",
			".000112222245542222211000.",
			"02222222222400422222222220",
			".001111222222222222111100.",
			"...00000000000000000000...",
		]
		if absi(turn) == 2:
			Ink.stamp(image, STRAW_SIDE, straw_p, 12, 3)
		elif pose == 3:
			Ink.stamp(image, STRAW_BACK, straw_p, 11, 3)
		elif absi(turn) == 1:
			Ink.stamp(image, STRAW_DIAG, straw_p, 11, 3)
		else:
			Ink.stamp(image, STRAW_FRONT, straw_p, 11, 3)
		if turn < 0:
			image.flip_x()

	if style in [1, 7] and not ugc_h.is_empty():
		var y_top_uv := 2 if style == 1 else 3
		var y_bot_uv := 13 if style == 1 else 11
		project_ugc_surface(image, shade_grid, ugc_h, pose, y_top_uv, y_bot_uv)


static func build_hat_occlusion_info(r: Dictionary, pose: int, hat_colors: Array) -> Dictionary:
	## 生成供 HairVolumeBuffer Stage 3 体积空间裁切使用的帽饰遮挡掩码 (cut_mask + cov_mask)。
	## 在延迟统一描边之前裁切发体体积，彻底消灭前/后发交界双黑边与染发描边错色 Bug！
	var style := int(r.get("hat", 0))
	if style not in [1, 5, 6, 7, 11, 13, 14]:
		return {}
	var hat_img := Ink.canvas()
	_hat(hat_img, r, pose, hat_colors)
	var h_bounds := hat_img.get_used_rect()
	if not h_bounds.has_area():
		return {}

	var w := Ink.SIZE.x
	var h := Ink.SIZE.y
	var cov_mask := PackedByteArray(); cov_mask.resize(w * h)
	var cut_mask := PackedByteArray(); cut_mask.resize(w * h)
	var hat_top_y := PackedInt32Array(); hat_top_y.resize(w); hat_top_y.fill(999)
	var hat_bot_y := PackedInt32Array(); hat_bot_y.resize(w); hat_bot_y.fill(-1)
	var hx_min := w
	var hx_max := -1

	for x in range(w):
		for y in range(h):
			if hat_img.get_pixel(x, y).a >= 0.5:
				cov_mask[y * w + x] = 1
				if hat_top_y[x] == 999:
					hat_top_y[x] = y
				hat_bot_y[x] = y
				if x < hx_min:
					hx_min = x
				if x > hx_max:
					hx_max = x
	if hx_max < hx_min:
		return {}

	if style in [5, 11]:
		# HIDE_CROWN (迷你星辰礼帽 / 星盘斜礼帽)：仅隐藏穿出帽顶 (hat_top_y <= 4) 的顶置呆毛/高丸子，保留圆润两侧发顶
		for x in range(hx_min, hx_max + 1):
			var ty := hat_top_y[x]
			if ty <= 4:
				for y in range(0, ty):
					cut_mask[y * w + x] = 1
		return {"cov_mask": cov_mask, "cut_mask": cut_mask}

	var left_anchor_y := clampi(hat_bot_y[hx_min] + 1, 7, 14)
	var right_anchor_y := clampi(hat_bot_y[hx_max] + 1, 7, 14)
	if style in [7, 13] and absi(Head.TURN[pose]) >= 1:
		if Head.TURN[pose] > 0:
			right_anchor_y = clampi(hat_top_y[maxi(hx_min, hx_max - 5)] + 3, 7, 12)
		else:
			left_anchor_y = clampi(hat_top_y[mini(hx_max, hx_min + 5)] + 3, 7, 12)

	var max_tuck_y := 15
	for x in range(w):
		var cut_until_y := -1
		if hat_top_y[x] < 999:
			cut_until_y = hat_top_y[x]
		elif x < hx_min:
			var dx := hx_min - x
			cut_until_y = left_anchor_y + (dx * (dx + 1)) / 2
		elif x > hx_max:
			var dx := x - hx_max
			cut_until_y = right_anchor_y + (dx * (dx + 1)) / 2
		if cut_until_y <= 0:
			continue
		for y in range(0, mini(max_tuck_y, cut_until_y)):
			if cov_mask[y * w + x] == 0:
				cut_mask[y * w + x] = 1
	return {"cov_mask": cov_mask, "cut_mask": cut_mask}


static func tuck_hair_under_hat(front_hair: Image, back_hair: Image, r: Dictionary, pose: int, colors: Dictionary) -> void:
	## 包覆式帽饰颅顶圆弧自动收发：
	## - 迷你星辰礼帽 (style==5) 轻巧戴在圆润发顶之上，仅收纳穿出礼帽顶部的呆毛，绝不挖空帽檐两侧造成尖角!
	## - 包头帽款（贝雷帽 / 醒狮头饰 / 织纹便帽 / 星盘斜礼帽）在帽冠覆盖列仅收纳高于帽顶的发丝，在帽冠下沿外侧按抛物线圆弧顺滑向下过渡!
	var style := int(r.get("hat", 0))
	if style not in [1, 5, 6, 7, 11, 13, 14]:
		return
	var hat_img := Ink.canvas()
	_hat(hat_img, r, pose, colors.hat)
	var h_bounds := hat_img.get_used_rect()
	if not h_bounds.has_area():
		return

	var hat_top_y := PackedInt32Array()
	var hat_bot_y := PackedInt32Array()
	hat_top_y.resize(Ink.SIZE.x)
	hat_bot_y.resize(Ink.SIZE.x)
	hat_top_y.fill(999)
	hat_bot_y.fill(-1)
	var hx_min := Ink.SIZE.x
	var hx_max := -1
	for x in range(Ink.SIZE.x):
		for y in range(Ink.SIZE.y):
			if hat_img.get_pixel(x, y).a >= 0.5:
				if hat_top_y[x] == 999:
					hat_top_y[x] = y
				hat_bot_y[x] = y
				if x < hx_min:
					hx_min = x
				if x > hx_max:
					hx_max = x
	if hx_max < hx_min:
		return

	if style in [5, 11]:
		# 迷你礼帽与千金斜礼帽：仅收纳正上方穿出帽顶 (hat_top_y <= 4) 的高呆毛，完整保留两侧自然圆润发顶弧度!
		for target_img: Image in [front_hair, back_hair]:
			if target_img == null:
				continue
			for x in range(hx_min, hx_max + 1):
				var ty := hat_top_y[x]
				if ty <= 4:
					for y in range(0, ty):
						target_img.set_pixel(x, y, Color.TRANSPARENT)
		return

	# 包头帽左右两侧边缘从帽檐下沿 (+1px) 起按圆润抛物线平滑下弯，绝不在帽带旁留下水平 1px 方角台阶!
	var left_anchor_y := clampi(hat_bot_y[hx_min] + 1, 7, 14)
	var right_anchor_y := clampi(hat_bot_y[hx_max] + 1, 7, 14)
	if style in [7, 13] and absi(Head.TURN[pose]) >= 1:
		if Head.TURN[pose] > 0:
			right_anchor_y = clampi(hat_top_y[maxi(hx_min, hx_max - 5)] + 3, 7, 12)
		else:
			left_anchor_y = clampi(hat_top_y[mini(hx_max, hx_min + 5)] + 3, 7, 12)

	var max_tuck_y := 15
	var hair_outline: Color = colors.hair[0]
	for target_img: Image in [front_hair, back_hair]:
		if target_img == null:
			continue
		var modified_cols := PackedByteArray()
		modified_cols.resize(Ink.SIZE.x)
		for x in range(Ink.SIZE.x):
			var cut_until_y := -1
			if hat_top_y[x] < 999:
				cut_until_y = hat_top_y[x]
			elif x < hx_min:
				var dx := hx_min - x
				cut_until_y = left_anchor_y + (dx * (dx + 1)) / 2
			elif x > hx_max:
				var dx := x - hx_max
				cut_until_y = right_anchor_y + (dx * (dx + 1)) / 2
			if cut_until_y <= 0:
				continue
			for y in range(0, mini(max_tuck_y, cut_until_y)):
				if hat_img.get_pixel(x, y).a < 0.5 and target_img.get_pixel(x, y).a >= 0.5:
					target_img.set_pixel(x, y, Color.TRANSPARENT)
					modified_cols[x] = 1

		# 对帽冠外侧新裁切出的圆弧边缘补齐干净的 1px 四邻域暖发色外描边
		for x in range(1, Ink.SIZE.x - 1):
			if modified_cols[x] == 0 and modified_cols[x - 1] == 0 and modified_cols[x + 1] == 0:
				continue
			for y in range(1, max_tuck_y + 1):
				var cur := target_img.get_pixel(x, y)
				if cur.a < 0.5 or cur == hair_outline or hat_img.get_pixel(x, y).a >= 0.5:
					continue
				if hat_top_y[x] < 999 and y >= hat_top_y[x]:
					continue
				var exposed_up := target_img.get_pixel(x, y - 1).a < 0.5 and hat_img.get_pixel(x, y - 1).a < 0.5
				var exposed_l := (x < hx_min) and target_img.get_pixel(x - 1, y).a < 0.5 and hat_img.get_pixel(x - 1, y).a < 0.5
				var exposed_r := (x > hx_max) and target_img.get_pixel(x + 1, y).a < 0.5 and hat_img.get_pixel(x + 1, y).a < 0.5
				if exposed_up or exposed_l or exposed_r:
					target_img.set_pixel(x, y, hair_outline)


# ==============================================================================
# 动森式 PRO Design 全角度 360° 连续柱面 UV 图案与褶皱光影投影器
# ==============================================================================

static func _get_style_ugc(r: Dictionary, item_id: String) -> Dictionary:
	var styles_v: Variant = r.get("styles", {})
	if not (styles_v is Dictionary):
		return {}
	var st_v: Variant = (styles_v as Dictionary).get(item_id, {})
	if st_v is Dictionary and (st_v as Dictionary).has("ugc"):
		var u_v: Variant = (st_v as Dictionary)["ugc"]
		if u_v is Dictionary:
			return u_v as Dictionary
	return {}


static func _flip_shade_grid_x(grid: PackedInt32Array) -> void:
	var w := Ink.SIZE.x
	for y in range(Ink.SIZE.y):
		var row_off := y * w
		for x in range(w / 2):
			var mx := w - 1 - x
			var tmp := grid[row_off + x]
			grid[row_off + x] = grid[row_off + mx]
			grid[row_off + mx] = tmp


static func project_ugc_surface(
	image: Image,
	shade_grid: PackedInt32Array,
	ugc_d: Dictionary,
	pose: int,
	y_top: int,
	y_bot: int
) -> void:
	## 将玩家绘制的 16x16 或 32x32 像素图案按 3D 圆柱/圆锥曲面方位角 β = γ - α 投影到当前朝向：
	## - 自动处理正面 (0°)、右前/左前 (±45° 透视压缩)、纯右侧/纯左侧 (±90° 侧胸包裹与背缝过渡)、背面 (180°) 与坐姿纵向透视!
	## - 100% 保留 shade == 0 暖色轮廓描边，并将 shade 1/2/3 衣褶与立体阴影自然叠乘到自制图案色彩上!
	var px_s := String(ugc_d.get("px", ""))
	var dim := 32 if String(ugc_d.get("kind", "s16")) == "p32" else 16
	if px_s.length() < dim * dim:
		return

	const POSE_YAW := [0.0, PI * 0.25, PI * 0.5, PI, -PI * 0.5, -PI * 0.25, 0.0]
	var alpha: float = POSE_YAW[clampi(pose, 0, POSE_YAW.size() - 1)]
	var v_span := maxf(1.0, float(y_bot - y_top + 1))

	for y in range(maxi(0, y_top), mini(Ink.SIZE.y, y_bot + 1)):
		var row_off := y * Ink.SIZE.x
		var x_min := Ink.SIZE.x
		var x_max := -1
		for x in range(Ink.SIZE.x):
			if shade_grid[row_off + x] >= 0:
				if x < x_min:
					x_min = x
				if x > x_max:
					x_max = x
		if x_max < x_min:
			continue
		var width_f := maxf(2.0, float(x_max - x_min + 1))
		var v_norm := clampf((float(y - y_top) + 0.5) / v_span, 0.0, 0.999)
		var sy := clampi(int(v_norm * float(dim)), 0, dim - 1)

		for x in range(x_min, x_max + 1):
			var sh := shade_grid[row_off + x]
			if sh <= 0:
				# sh == 0 为暖色外描边/领口描边，严格保留；sh < 0 为皮肤或内衬
				continue
			var nx := clampf(((float(x - x_min) + 0.5) / width_f) * 2.0 - 1.0, -0.96, 0.96)
			var gamma := asin(nx)
			var beta := wrapf(gamma - alpha, -PI, PI)
			var u_norm: float
			if beta >= -PI * 0.5 and beta <= PI * 0.5:
				u_norm = 0.5 + beta / PI
			elif beta > PI * 0.5:
				u_norm = 1.5 - beta / PI
			else:
				u_norm = -0.5 - beta / PI
			u_norm = clampf(u_norm, 0.0, 0.999)
			var sx := clampi(int(u_norm * float(dim)), 0, dim - 1)
			var ch := px_s.substr(sy * dim + sx, 1)
			var ci := clampi(("0x" + ch).hex_to_int(), 0, Limbs.UGC_PALETTE_HEX.size() - 1)
			var col := Color(Limbs.UGC_PALETTE_HEX[ci])
			if sh == 1:
				col = Limbs._darken_warm(col, 0.17)
			elif sh == 3:
				col = col.lightened(0.09)
			image.set_pixel(x, y, col)


static func bake_ugc_pixel_map(r: Dictionary, part: String, ugc_d: Dictionary, colors: Dictionary) -> Dictionary:
	## 将 7 个朝向的 360° 柱面 UV 投影结果同步导出为标准 Ink `styles[id].pixels` 字典 ({ pose: { str(x + y*48): rrggbb } })，
	## 既兼容旧版静态造型码与手绘叠涂检视，又保留完整的衣褶光影与暖色轮廓保护!
	if r.has("voxel") and r["voxel"] is Dictionary and not (r["voxel"] as Dictionary).is_empty():
		return {}
	var pose_names := ["front", "diag", "side", "back", "side_left", "diag_left", "sit"]
	var item_id := ""
	if part == "outfit":
		item_id = OUT_IDS[clampi(int(r.get("outfit", 4)), 0, OUT_IDS.size() - 1)]
	elif part == "hat":
		item_id = HAT_IDS[clampi(int(r.get("hat", 0)), 0, HAT_IDS.size() - 1)]
	if item_id.is_empty():
		return {}
	var r_plain := r.duplicate(true)
	var st_plain: Dictionary = (r_plain.get("styles", {}) as Dictionary).duplicate(true)
	var item_st_p: Dictionary = (st_plain.get(item_id, {}) as Dictionary).duplicate(true)
	item_st_p.erase("ugc")
	st_plain[item_id] = item_st_p
	r_plain["styles"] = st_plain

	var r_ugc := r.duplicate(true)
	var st_ugc: Dictionary = (r_ugc.get("styles", {}) as Dictionary).duplicate(true)
	var item_st_u: Dictionary = (st_ugc.get(item_id, {}) as Dictionary).duplicate(true)
	item_st_u["ugc"] = ugc_d
	st_ugc[item_id] = item_st_u
	r_ugc["styles"] = st_ugc

	var out_map: Dictionary = {}
	for p_i in range(pose_names.size()):
		var im_p := render(part, r_plain, p_i, colors)
		var im_u := render(part, r_ugc, p_i, colors)
		var p_dict: Dictionary = {}
		for y in range(Ink.SIZE.y):
			for x in range(Ink.SIZE.x):
				var cu := im_u.get_pixel(x, y)
				if cu.a >= 0.5 and cu != im_p.get_pixel(x, y):
					var hx := cu.to_html(false).to_lower()
					if cu.r8 == 0 and cu.g8 == 0 and cu.b8 == 0:
						hx = "231918"
					p_dict[str(x + y * Ink.SIZE.x)] = hx
		if not p_dict.is_empty():
			out_map[pose_names[p_i]] = p_dict
	return out_map


static func render(part: String, r: Dictionary, pose: int, c: Dictionary) -> Image:
	var image := Ink.canvas()
	match part:
		"outfit", "bottom":
			_body(image, r, pose, c, part == "bottom")
		"shoes":
			image = Limbs.render_shoes_layer(r, pose, c, false, false)
		"hat":
			_hat(image, r, pose, c.hat)
		"clip":
			if pose not in [4, 5]:
				var tones := []
				for hex in MOTIF_COLORS[r.clip]:
					tones.append(Color.hex((hex << 8) | 255))
				if r.clip_color:
					tones = [c.clip[0], c.clip[3], c.clip[2]]
				var clip_x: int = ([12, 15, 20, 12, 0, 0, 12] if r.clip == 5 else [10, 12, 21, 31, 0, 0, 10])[pose]
				var clip_y: int = ([6, 6, 5, 3, 0, 0, 6][pose] if r.clip == 5 else 10)
				Ink.stamp(image, MOTIFS[r.clip], tones, clip_x, clip_y)
		"glasses":
			if pose != 3:
				var pins := Head.eye_pins(r, pose)
				var frames := [Color("613e46"), Color("ac7765"), Color("ffdbb8")]
				for p in pins:
					Ink.stamp(image, ["..000..", ".2...0.", "1.....0", "0.....0", "0.....1", ".1...1.", "..111.."], frames, p.x - 3, p.y - 3)
				if pins.size() == 2:
					image.fill_rect(Rect2i(pins[0].x + 3, pins[0].y, maxi(1, pins[1].x - pins[0].x - 5), 1), frames[0])
				else:
					var direction := -1 if pose == 2 else 1
					Ink.stamp(image, ["0001"], frames, pins[0].x + 3 * direction, pins[0].y - 1, direction)
	return image
